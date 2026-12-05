-- ==============================================================================
-- TEZ RIDER — AUTOMATED EMAILS FOR VENDORS AND RIDERS
-- ------------------------------------------------------------------------------
-- Reuses the existing email pipeline:
--   database row in public.email_outbox  →  Database Webhook  →
--   Edge Function "send-emails" (Gmail SMTP; password only in function
--   secrets, retries up to 5×, daily cap, claim-before-send = no doubles).
--
-- This migration only QUEUES emails, from AFTER triggers on the real tables,
-- so an email is created only when the change itself succeeded and is part of
-- the same transaction. Every trigger swallows its own errors: an email
-- problem can never block an order, a product or an admin review.
-- A unique dedupe_key stops the same event being emailed twice.
-- Emails never contain customer phone numbers or addresses.
--
-- Run AFTER order_workflow_v3, profile_verification and order_experience
-- migrations. Safe to run more than once.
-- ==============================================================================

-- 0. Outbox columns used here (idempotent).
ALTER TABLE public.email_outbox ADD COLUMN IF NOT EXISTS body_html TEXT;
ALTER TABLE public.email_outbox ADD COLUMN IF NOT EXISTS order_id BIGINT;
ALTER TABLE public.email_outbox ADD COLUMN IF NOT EXISTS dedupe_key TEXT;
CREATE UNIQUE INDEX IF NOT EXISTS email_outbox_dedupe_key_uidx
  ON public.email_outbox (dedupe_key) WHERE dedupe_key IS NOT NULL;

-- ------------------------------------------------------------------------------
-- 1. Helpers: escaping, branded template, queueing
-- ------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.tez_html_esc(p TEXT)
RETURNS TEXT
LANGUAGE sql IMMUTABLE
AS $$
  SELECT replace(replace(replace(replace(COALESCE(p, ''), '&', '&amp;'), '<', '&lt;'), '>', '&gt;'), '"', '&quot;')
$$;

-- Branded, mobile-friendly email. p_rows: [{"k":"Order","v":"#123"}, …]
CREATE OR REPLACE FUNCTION public.tez_email_html(
  p_heading TEXT, p_greeting TEXT, p_intro TEXT, p_rows JSONB, p_next TEXT, p_tone TEXT DEFAULT 'info'
) RETURNS TEXT
LANGUAGE plpgsql IMMUTABLE
AS $$
DECLARE
  v_color TEXT := CASE p_tone WHEN 'good' THEN '#1b5e20' WHEN 'bad' THEN '#b71c1c' WHEN 'warn' THEN '#e65100' ELSE '#1b5e20' END;
  v_rows TEXT := '';
  r JSONB;
BEGIN
  FOR r IN SELECT * FROM jsonb_array_elements(COALESCE(p_rows, '[]'::JSONB)) LOOP
    v_rows := v_rows ||
      '<tr><td style="padding:8px 0;color:#6b6b6b;font-size:13px;width:42%;vertical-align:top">' || public.tez_html_esc(r ->> 'k') ||
      '</td><td style="padding:8px 0;color:#1d1d1d;font-size:14px;font-weight:bold">' || public.tez_html_esc(r ->> 'v') || '</td></tr>';
  END LOOP;
  RETURN
    '<!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1"></head>' ||
    '<body style="margin:0;background:#f4f1ea;font-family:Arial,Helvetica,sans-serif">' ||
    '<table width="100%" cellpadding="0" cellspacing="0"><tr><td align="center" style="padding:20px 12px">' ||
    '<table width="100%" cellpadding="0" cellspacing="0" style="max-width:560px;background:#ffffff;border-radius:16px;overflow:hidden">' ||
    '<tr><td style="background:#1b5e20;color:#ffffff;padding:18px 24px;font-size:20px;font-weight:bold">Tez Rider</td></tr>' ||
    '<tr><td style="padding:24px">' ||
      '<h2 style="margin:0 0 14px;font-size:19px;color:' || v_color || '">' || public.tez_html_esc(p_heading) || '</h2>' ||
      '<p style="margin:0 0 10px;color:#1d1d1d;font-size:15px">' || public.tez_html_esc(p_greeting) || '</p>' ||
      '<p style="margin:0 0 16px;color:#333333;font-size:15px;line-height:1.6">' || public.tez_html_esc(p_intro) || '</p>' ||
      CASE WHEN v_rows <> '' THEN
        '<table width="100%" cellpadding="0" cellspacing="0" style="border-top:1px solid #eeeeee;border-bottom:1px solid #eeeeee;margin:0 0 16px">' || v_rows || '</table>'
      ELSE '' END ||
      CASE WHEN COALESCE(p_next, '') <> '' THEN
        '<p style="margin:0;padding:12px 14px;background:#f1f8f1;border-radius:10px;color:#1b5e20;font-size:14px;line-height:1.5"><b>Next step:</b> ' || public.tez_html_esc(p_next) || '</p>'
      ELSE '' END ||
    '</td></tr>' ||
    '<tr><td style="padding:14px 24px;background:#fafafa;color:#888888;font-size:12px;line-height:1.5">' ||
      'Sent ' || to_char(NOW() AT TIME ZONE 'Asia/Karachi', 'DD Mon YYYY, HH12:MI AM') || ' (PKT). ' ||
      'This is an automated message from Tez Rider — please do not reply.</td></tr>' ||
    '</table></td></tr></table></body></html>';
END;
$$;

-- Queues one email to an app user. Never raises: failures are only logged.
CREATE OR REPLACE FUNCTION public.tez_queue_user_email(
  p_user BIGINT,
  p_dedupe TEXT,
  p_template TEXT,
  p_subject TEXT,
  p_heading TEXT,
  p_intro TEXT,
  p_rows JSONB,
  p_next TEXT,
  p_tone TEXT DEFAULT 'info',
  p_order BIGINT DEFAULT NULL
) RETURNS VOID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_email TEXT;
  v_name TEXT;
  v_greeting TEXT;
  v_text TEXT;
  r JSONB;
BEGIN
  SELECT email, NULLIF(btrim(name), '') INTO v_email, v_name FROM public.users WHERE id = p_user;
  IF COALESCE(btrim(v_email), '') = '' THEN RETURN; END IF;
  v_greeting := 'Hi ' || COALESCE(v_name, 'there') || ',';

  v_text := v_greeting || E'\n\n' || p_intro || E'\n';
  FOR r IN SELECT * FROM jsonb_array_elements(COALESCE(p_rows, '[]'::JSONB)) LOOP
    v_text := v_text || E'\n' || (r ->> 'k') || ': ' || (r ->> 'v');
  END LOOP;
  IF COALESCE(p_next, '') <> '' THEN v_text := v_text || E'\n\nNext step: ' || p_next; END IF;
  v_text := v_text || E'\n\n— Tez Rider';

  INSERT INTO public.email_outbox (to_email, subject, body_text, body_html, template, status, order_id, dedupe_key)
  VALUES (v_email, 'Tez Rider — ' || p_subject, v_text,
          public.tez_email_html(p_heading, v_greeting, p_intro, p_rows, p_next, p_tone),
          p_template, 'pending', p_order, p_dedupe)
  ON CONFLICT (dedupe_key) WHERE dedupe_key IS NOT NULL DO NOTHING;
EXCEPTION WHEN OTHERS THEN
  RAISE WARNING 'tez_queue_user_email(%): %', p_dedupe, SQLERRM;  -- never block the caller
END;
$$;

-- Only triggers (owner) may queue emails: clients cannot email arbitrary users.
REVOKE ALL ON FUNCTION public.tez_queue_user_email(BIGINT, TEXT, TEXT, TEXT, TEXT, TEXT, JSONB, TEXT, TEXT, BIGINT) FROM PUBLIC;
DO $$ BEGIN
  EXECUTE 'REVOKE ALL ON FUNCTION public.tez_queue_user_email(BIGINT, TEXT, TEXT, TEXT, TEXT, TEXT, JSONB, TEXT, TEXT, BIGINT) FROM anon, authenticated';
EXCEPTION WHEN OTHERS THEN NULL; END $$;

CREATE OR REPLACE FUNCTION public.tez_role_word(p_role TEXT)
RETURNS TEXT LANGUAGE sql IMMUTABLE AS $$
  SELECT CASE lower(COALESCE(p_role, '')) WHEN 'rider' THEN 'Rider' WHEN 'vendor' THEN 'Vendor' ELSE 'Tez Rider' END
$$;

-- ------------------------------------------------------------------------------
-- 2. Account emails (users): registration, verification submitted,
--    approved, rejected, suspended / reactivated
-- ------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.tez_email_on_user_change()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_role TEXT := lower(COALESCE(NEW.role, ''));
  v_word TEXT := public.tez_role_word(NEW.role);
  v_new TEXT := lower(COALESCE(NEW.verification_status, ''));
  v_old TEXT;
  v_tx TEXT := txid_current()::TEXT;
BEGIN
  IF v_role NOT IN ('rider', 'vendor') THEN RETURN NEW; END IF;

  IF TG_OP = 'INSERT' THEN
    PERFORM public.tez_queue_user_email(NEW.id, 'acct:registered:' || NEW.id, 'account_registered',
      'Your ' || v_word || ' account was created',
      'Registration received',
      'Thank you for registering as a Tez Rider ' || lower(v_word) || '. Your account has been submitted and is awaiting Admin verification. ' ||
      CASE WHEN v_role = 'rider'
           THEN 'Until it is approved you cannot go online or receive delivery requests.'
           ELSE 'Until it is approved you cannot receive orders or manage your store.' END,
      jsonb_build_array(jsonb_build_object('k', 'Account type', 'v', v_word),
                        jsonb_build_object('k', 'Status', 'v', 'Awaiting Admin verification')),
      'Complete your verification details in the app (CNIC' ||
        CASE WHEN v_role = 'rider' THEN ', vehicle' ELSE ', store' END ||
        ' information). We will email you as soon as the Admin reviews your account.',
      'info');
    RETURN NEW;
  END IF;

  v_old := lower(COALESCE(OLD.verification_status, ''));

  -- Verification details submitted (re-submitted after a rejection, too).
  IF NEW.verification_submitted_at IS NOT NULL
     AND NEW.verification_submitted_at IS DISTINCT FROM OLD.verification_submitted_at
     AND v_new = 'pending' THEN
    PERFORM public.tez_queue_user_email(NEW.id, 'acct:submitted:' || NEW.id || ':' || v_tx, 'verification_submitted',
      'Verification details received',
      'Verification submitted',
      'We received your verification details. The Admin will review them shortly.',
      jsonb_build_array(jsonb_build_object('k', 'Account type', 'v', v_word),
                        jsonb_build_object('k', 'Status', 'v', 'Under review')),
      'No action is needed now. You will get an email when your account is approved or if something needs correcting.',
      'info');
  END IF;

  IF v_new IS DISTINCT FROM v_old THEN
    IF v_new IN ('approved', 'verified', 'active') THEN
      PERFORM public.tez_queue_user_email(NEW.id, 'acct:approved:' || NEW.id || ':' || v_tx, 'account_approved',
        'Your account has been approved',
        'Congratulations! Your account is approved',
        'Your Tez Rider account has been approved by the Admin. Your account is now verified and you can access the available ' ||
        CASE WHEN v_role = 'rider' THEN 'rider features.' ELSE 'vendor features.' END,
        jsonb_build_array(jsonb_build_object('k', 'Account type', 'v', v_word),
                          jsonb_build_object('k', 'Status', 'v', 'Approved')),
        CASE WHEN v_role = 'rider'
             THEN 'Sign in, make sure your vehicle details are complete, then go online to start receiving delivery requests.'
             ELSE 'Sign in, save your store location and add your products to start receiving orders.' END,
        'good');
    ELSIF v_new = 'rejected' THEN
      PERFORM public.tez_queue_user_email(NEW.id, 'acct:rejected:' || NEW.id || ':' || v_tx, 'account_rejected',
        'Your account application needs changes',
        'Application not approved',
        'The Admin could not approve your Tez Rider ' || lower(v_word) || ' account at this time.',
        jsonb_build_array(jsonb_build_object('k', 'Account type', 'v', v_word),
                          jsonb_build_object('k', 'Status', 'v', 'Rejected'),
                          jsonb_build_object('k', 'Reason', 'v', COALESCE(NULLIF(btrim(NEW.rejection_reason), ''), 'Not specified'))),
        'You can correct the information mentioned above in the app and submit your verification again. The Admin will review it once more.',
        'bad');
    END IF;
  END IF;

  -- Suspension / reactivation by Admin.
  IF COALESCE(NEW.is_blocked, FALSE) IS DISTINCT FROM COALESCE(OLD.is_blocked, FALSE) THEN
    PERFORM public.tez_queue_user_email(NEW.id,
      'acct:' || CASE WHEN NEW.is_blocked THEN 'suspended' ELSE 'reactivated' END || ':' || NEW.id || ':' || v_tx,
      'account_status',
      CASE WHEN NEW.is_blocked THEN 'Your account has been suspended' ELSE 'Your account is active again' END,
      CASE WHEN NEW.is_blocked THEN 'Account suspended' ELSE 'Account reactivated' END,
      CASE WHEN NEW.is_blocked
           THEN 'Your Tez Rider account has been suspended by the Admin.'
           ELSE 'The Admin has reactivated your Tez Rider account. You can sign in again.' END,
      CASE WHEN NEW.is_blocked AND COALESCE(btrim(NEW.blocked_reason), '') <> ''
           THEN jsonb_build_array(jsonb_build_object('k', 'Reason', 'v', NEW.blocked_reason))
           ELSE '[]'::JSONB END,
      CASE WHEN NEW.is_blocked THEN 'Contact Tez Rider support if you believe this is a mistake.' ELSE '' END,
      CASE WHEN NEW.is_blocked THEN 'bad' ELSE 'good' END);
  END IF;
  RETURN NEW;
EXCEPTION WHEN OTHERS THEN
  RAISE WARNING 'tez_email_on_user_change: %', SQLERRM;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_z_users_email ON public.users;
CREATE TRIGGER trg_z_users_email
  AFTER INSERT OR UPDATE OF verification_status, verification_submitted_at, is_blocked ON public.users
  FOR EACH ROW EXECUTE FUNCTION public.tez_email_on_user_change();

-- ------------------------------------------------------------------------------
-- 3. Vendor product emails (added / updated). Products go live directly —
--    there is no admin product moderation in Tez Rider.
-- ------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.tez_email_on_product_change()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_vendor BIGINT;
  v_rows JSONB;
BEGIN
  v_vendor := NULLIF(NEW.vendor_id::TEXT, '')::BIGINT;
  IF v_vendor IS NULL THEN RETURN NEW; END IF;
  v_rows := jsonb_build_array(
    jsonb_build_object('k', 'Product', 'v', COALESCE(NEW.name, '—')),
    jsonb_build_object('k', 'Price', 'v', 'PKR ' || COALESCE(round(NEW.price::NUMERIC)::TEXT, '—')),
    jsonb_build_object('k', 'Category', 'v', COALESCE(NEW.category, '—')),
    jsonb_build_object('k', 'Visible to customers', 'v',
      CASE WHEN COALESCE(NEW.is_available, TRUE) THEN 'Yes' ELSE 'No (marked unavailable)' END));

  IF TG_OP = 'INSERT' THEN
    PERFORM public.tez_queue_user_email(v_vendor, 'prod:added:' || NEW.id, 'product_added',
      'New product added: ' || COALESCE(NEW.name, ''),
      'Product added to your store',
      'Your new product was saved successfully and is now part of your store menu.',
      v_rows, 'Check the product picture and price in your store menu.', 'good');
  ELSIF NEW.name IS DISTINCT FROM OLD.name OR NEW.price IS DISTINCT FROM OLD.price
     OR NEW.category IS DISTINCT FROM OLD.category OR NEW.is_available IS DISTINCT FROM OLD.is_available THEN
    PERFORM public.tez_queue_user_email(v_vendor, 'prod:updated:' || NEW.id || ':' || txid_current(), 'product_updated',
      'Product updated: ' || COALESCE(NEW.name, ''),
      'Product updated',
      'Changes to one of your products were saved.',
      v_rows || CASE WHEN NEW.price IS DISTINCT FROM OLD.price
                     THEN jsonb_build_array(jsonb_build_object('k', 'Previous price', 'v', 'PKR ' || COALESCE(round(OLD.price::NUMERIC)::TEXT, '—')))
                     ELSE '[]'::JSONB END,
      '', 'info');
  END IF;
  RETURN NEW;
EXCEPTION WHEN OTHERS THEN
  RAISE WARNING 'tez_email_on_product_change: %', SQLERRM;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_z_products_email ON public.products;
CREATE TRIGGER trg_z_products_email
  AFTER INSERT OR UPDATE OF name, price, category, is_available ON public.products
  FOR EACH ROW EXECUTE FUNCTION public.tez_email_on_product_change();

-- ------------------------------------------------------------------------------
-- 4. Vendor order emails: new order, accepted, rejected, preparing, ready,
--    handed to rider (vendor's part completed)
-- ------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.tez_email_on_vendor_order()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_vendor BIGINT := NULLIF(NEW.vendor_id::TEXT, '')::BIGINT;
  v_order BIGINT := NULLIF(NEW.order_id::TEXT, '')::BIGINT;
  v_new TEXT := public.tez_norm_vendor_status(NEW.status);
  v_ref TEXT := COALESCE(NULLIF(NEW.order_id::TEXT, ''), NEW.id::TEXT);
  v_items INT := 0;
  v_rows JSONB;
BEGIN
  IF v_vendor IS NULL THEN RETURN NEW; END IF;
  SELECT COALESCE(sum(oi.quantity), 0)::INT INTO v_items
    FROM public.order_items oi WHERE oi.vendor_order_id::TEXT = NEW.id::TEXT;
  v_rows := jsonb_build_array(
    jsonb_build_object('k', 'Order', 'v', '#' || v_ref),
    jsonb_build_object('k', 'Items', 'v', CASE WHEN v_items > 0 THEN v_items::TEXT ELSE 'See the app' END),
    jsonb_build_object('k', 'Order value', 'v', 'PKR ' || COALESCE(round(NEW.sub_total::NUMERIC)::TEXT, '—')));

  IF TG_OP = 'INSERT' THEN
    PERFORM public.tez_queue_user_email(v_vendor, 'vo:new:' || NEW.id, 'vendor_new_order',
      'New order #' || v_ref,
      'You have a new order',
      'A customer has placed an order with your store.',
      v_rows || jsonb_build_array(jsonb_build_object('k', 'Status', 'v', 'Waiting for you to accept')),
      'Open Tez Rider and accept or reject the order as soon as possible.', 'good', v_order);
    RETURN NEW;
  END IF;

  IF v_new IS NOT DISTINCT FROM public.tez_norm_vendor_status(OLD.status) THEN RETURN NEW; END IF;

  PERFORM public.tez_queue_user_email(v_vendor, 'vo:' || NEW.id || ':' || v_new, 'vendor_order_status',
    CASE v_new
      WHEN 'accepted'  THEN 'Order #' || v_ref || ' accepted'
      WHEN 'cancelled' THEN 'Order #' || v_ref || ' rejected / cancelled'
      WHEN 'preparing' THEN 'Order #' || v_ref || ' is being prepared'
      WHEN 'ready'     THEN 'Order #' || v_ref || ' is ready for pickup'
      WHEN 'picked_up' THEN 'Order #' || v_ref || ' handed to the rider'
      ELSE 'Order #' || v_ref || ' updated' END,
    CASE v_new
      WHEN 'accepted'  THEN 'Order accepted'
      WHEN 'cancelled' THEN 'Order not fulfilled'
      WHEN 'preparing' THEN 'Preparation started'
      WHEN 'ready'     THEN 'Ready for pickup'
      WHEN 'picked_up' THEN 'Your part is complete'
      ELSE 'Order updated' END,
    CASE v_new
      WHEN 'accepted'  THEN 'You accepted this order. The customer has been notified.'
      WHEN 'cancelled' THEN 'This order was rejected or cancelled and will not be delivered.'
      WHEN 'preparing' THEN 'You started preparing this order.'
      WHEN 'ready'     THEN 'You marked this order ready. A nearby rider is being assigned to collect it.'
      WHEN 'picked_up' THEN 'The rider collected this order from your store. Your responsibilities for this order are complete.'
      ELSE 'The status of this order changed.' END,
    v_rows || jsonb_build_array(jsonb_build_object('k', 'Status', 'v', initcap(replace(v_new, '_', ' ')))) ||
      CASE WHEN v_new = 'cancelled' AND COALESCE(btrim(NEW.rejection_reason), '') <> ''
           THEN jsonb_build_array(jsonb_build_object('k', 'Reason', 'v', NEW.rejection_reason)) ELSE '[]'::JSONB END,
    CASE v_new
      WHEN 'accepted'  THEN 'Start preparing the order and mark it ready when it is packed.'
      WHEN 'preparing' THEN 'Mark the order ready in the app when it is packed.'
      WHEN 'ready'     THEN 'Keep the order at the counter for the rider.'
      ELSE '' END,
    CASE v_new WHEN 'cancelled' THEN 'bad' WHEN 'picked_up' THEN 'good' ELSE 'info' END,
    v_order);
  RETURN NEW;
EXCEPTION WHEN OTHERS THEN
  RAISE WARNING 'tez_email_on_vendor_order: %', SQLERRM;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_z_vendor_orders_email ON public.vendor_orders;
CREATE TRIGGER trg_z_vendor_orders_email
  AFTER INSERT OR UPDATE OF status ON public.vendor_orders
  FOR EACH ROW EXECUTE FUNCTION public.tez_email_on_vendor_order();

-- ------------------------------------------------------------------------------
-- 5. Rider delivery emails: accepted, picked up / started, delivered,
--    cancelled. No customer name, phone or address is included.
-- ------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.tez_email_on_order_rider()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_rider BIGINT := NULLIF(NEW.rider_id::TEXT, '')::BIGINT;
  v_new TEXT := public.tez_norm_status(NEW.order_status);
  v_old TEXT := public.tez_norm_status(OLD.order_status);
  v_stores TEXT;
  v_rows JSONB;
  v_key TEXT;
BEGIN
  IF v_rider IS NULL THEN RETURN NEW; END IF;
  SELECT string_agg(DISTINCT COALESCE(NULLIF(btrim(v.store_name), ''), 'Store'), ', ') INTO v_stores
    FROM public.vendor_orders vo
    LEFT JOIN public.vendors v ON v.user_id::TEXT = vo.vendor_id::TEXT
   WHERE vo.order_id::TEXT = NEW.id::TEXT;
  v_rows := jsonb_build_array(
    jsonb_build_object('k', 'Delivery', 'v', 'Order #' || NEW.id),
    jsonb_build_object('k', 'Pickup from', 'v', COALESCE(v_stores, 'See the app')),
    jsonb_build_object('k', 'Payment', 'v', CASE WHEN lower(COALESCE(NEW.payment_method, 'cod')) = 'cod'
                                                 THEN 'Cash on Delivery — collect PKR ' || COALESCE(round(NEW.amount::NUMERIC)::TEXT, '—')
                                                 ELSE 'Paid' END));

  -- Accepted or automatically assigned: the rider was just put on this order.
  -- (orders.auto_assigned comes from rider_auto_assignment_migration.sql.)
  IF NEW.rider_id IS DISTINCT FROM OLD.rider_id THEN
    PERFORM public.tez_queue_user_email(v_rider, 'ord:' || NEW.id || ':' || v_rider || ':accepted', 'rider_delivery',
      'Delivery assigned — order #' || NEW.id,
      CASE WHEN COALESCE(NEW.auto_assigned, FALSE) THEN 'Delivery assigned to you automatically' ELSE 'Delivery request accepted' END,
      CASE WHEN COALESCE(NEW.auto_assigned, FALSE)
           THEN 'You were the nearest available rider, so this delivery was assigned to you. Confirm it in the app, then head to the store.'
           ELSE 'You accepted a delivery. Head to the store to collect the order.' END,
      v_rows, 'Tap "Arrived at store" in the app when you reach the pickup point.', 'good', NEW.id);
  END IF;

  IF v_new IS DISTINCT FROM v_old THEN
    v_key := CASE WHEN v_new IN ('picked_up', 'on_the_way') THEN 'started' ELSE v_new END;
    IF v_key IN ('started', 'delivered', 'cancelled') THEN
      PERFORM public.tez_queue_user_email(v_rider, 'ord:' || NEW.id || ':' || v_rider || ':' || v_key, 'rider_delivery',
        CASE v_key
          WHEN 'started'   THEN 'Order #' || NEW.id || ' picked up — delivery started'
          WHEN 'delivered' THEN 'Delivery completed — order #' || NEW.id
          ELSE 'Delivery cancelled — order #' || NEW.id END,
        CASE v_key
          WHEN 'started'   THEN 'Picked up, delivery started'
          WHEN 'delivered' THEN 'Delivery completed'
          ELSE 'Delivery cancelled' END,
        CASE v_key
          WHEN 'started'   THEN 'You picked up the order and the delivery is on its way to the customer.'
          WHEN 'delivered' THEN 'Great job! The customer confirmed the delivery with their OTP.'
          ELSE 'This delivery was cancelled. You do not need to continue it.' END,
        v_rows,
        CASE v_key
          WHEN 'started'   THEN 'Ask the customer for their delivery OTP when you arrive.'
          WHEN 'delivered' THEN 'Your earnings for this delivery are shown in the app.'
          ELSE '' END,
        CASE v_key WHEN 'cancelled' THEN 'warn' ELSE 'good' END,
        NEW.id);
    END IF;
  END IF;
  RETURN NEW;
EXCEPTION WHEN OTHERS THEN
  RAISE WARNING 'tez_email_on_order_rider: %', SQLERRM;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_z_orders_rider_email ON public.orders;
CREATE TRIGGER trg_z_orders_rider_email
  AFTER UPDATE OF rider_id, order_status ON public.orders
  FOR EACH ROW EXECUTE FUNCTION public.tez_email_on_order_rider();

-- Trigger functions are not callable by clients.
DO $$
DECLARE f TEXT;
BEGIN
  FOREACH f IN ARRAY ARRAY['tez_email_on_user_change()', 'tez_email_on_product_change()',
                           'tez_email_on_vendor_order()', 'tez_email_on_order_rider()'] LOOP
    EXECUTE 'REVOKE ALL ON FUNCTION public.' || f || ' FROM PUBLIC';
  END LOOP;
END $$;

-- Check what was queued:
-- SELECT created_at, template, to_email, subject, status, attempts, last_error
--   FROM public.email_outbox ORDER BY id DESC LIMIT 20;
