-- ==============================================================================
-- TEZ RIDER — ORDER-TO-DELIVERY WORKFLOW (v3)
-- ------------------------------------------------------------------------------
-- Customer → Vendor → automatic nearest Rider → Customer, enforced on the server.
--
--  * 100% additive & idempotent: no tables/columns/rows are dropped, existing
--    data is untouched. Safe to re-run.
--  * Run the whole file in the Supabase SQL Editor (it runs as one transaction).
--  * No service-role key is needed by the app: every privileged step runs in
--    SECURITY DEFINER functions with explicit caller checks.
--
-- Status lifecycle stored in orders.order_status (lower-case, legacy compatible):
--   pending → accepted → preparing → ready_for_pickup → waiting_for_rider
--   → rider_assigned → rider_at_vendor → picked_up → on_the_way (in transit)
--   → delivered
--   Side exits: rejected (vendor), cancelled, delivery_exception.
--   Legacy values still understood: placed (=pending), confirmed (=accepted),
--   ready (=ready_for_pickup), in_transit (=on_the_way).
-- ==============================================================================

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- ------------------------------------------------------------------------------
-- 1. ADDITIVE COLUMNS
-- ------------------------------------------------------------------------------

-- The checkout already writes these two columns; they were missing in the live
-- database, which made every checkout insert fail.
ALTER TABLE public.orders
  ADD COLUMN IF NOT EXISTS delivery_rider_count INT DEFAULT 1,
  ADD COLUMN IF NOT EXISTS delivery_vendor_count INT DEFAULT 1,
  ADD COLUMN IF NOT EXISTS rejection_reason TEXT,
  ADD COLUMN IF NOT EXISTS cancellation_reason TEXT,
  ADD COLUMN IF NOT EXISTS accepted_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS preparing_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS ready_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS rider_search_started_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS rider_assigned_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS rider_arrived_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS picked_up_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS in_transit_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS delivered_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS cancelled_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS status_updated_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS pickup_lat DOUBLE PRECISION,
  ADD COLUMN IF NOT EXISTS pickup_lng DOUBLE PRECISION,
  ADD COLUMN IF NOT EXISTS assignment_attempts INT NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS last_assignment_attempt_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS no_rider_alerted_at TIMESTAMPTZ;

ALTER TABLE public.vendor_orders
  ADD COLUMN IF NOT EXISTS accepted_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS preparing_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS ready_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS picked_up_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS rejection_reason TEXT;

ALTER TABLE public.riders
  ADD COLUMN IF NOT EXISTS is_online BOOLEAN NOT NULL DEFAULT FALSE,
  ADD COLUMN IF NOT EXISTS location_updated_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS location_accuracy DOUBLE PRECISION,
  ADD COLUMN IF NOT EXISTS heading DOUBLE PRECISION,
  ADD COLUMN IF NOT EXISTS speed DOUBLE PRECISION,
  ADD COLUMN IF NOT EXISTS last_seen_at TIMESTAMPTZ;

-- rider_assignments (existing table) is reused as the rider ↔ order assignment
-- record AND assignment history: one row per offer made to a rider.
-- status: offered | accepted | rejected | expired | cancelled | completed
ALTER TABLE public.rider_assignments
  ADD COLUMN IF NOT EXISTS distance_km DOUBLE PRECISION,
  ADD COLUMN IF NOT EXISTS score DOUBLE PRECISION,
  ADD COLUMN IF NOT EXISTS search_radius_km DOUBLE PRECISION,
  ADD COLUMN IF NOT EXISTS offered_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS expires_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS responded_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS response_reason TEXT,
  ADD COLUMN IF NOT EXISTS created_at TIMESTAMPTZ DEFAULT NOW();

ALTER TABLE public.delivery_otps
  ADD COLUMN IF NOT EXISTS used_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS last_resend_at TIMESTAMPTZ;

CREATE INDEX IF NOT EXISTS idx_riders_userid ON public.riders(userid);
CREATE INDEX IF NOT EXISTS idx_orders_rider_status ON public.orders(rider_id, order_status);
CREATE INDEX IF NOT EXISTS idx_orders_status ON public.orders(order_status);
CREATE INDEX IF NOT EXISTS idx_vendor_orders_order ON public.vendor_orders(order_id);
CREATE INDEX IF NOT EXISTS idx_vendor_orders_vendor ON public.vendor_orders(vendor_id);
CREATE INDEX IF NOT EXISTS idx_rider_assignments_order ON public.rider_assignments(orderid);
CREATE INDEX IF NOT EXISTS idx_rider_assignments_rider ON public.rider_assignments(riderid, status);

-- Concurrency guarantees (enforced by the database, not the app):
--   * at most ONE open offer per order
--   * at most ONE open offer per rider
--   * at most ONE accepted assignment per order
DO $$
BEGIN
  CREATE UNIQUE INDEX IF NOT EXISTS uq_rider_assignments_open_offer_order
    ON public.rider_assignments(orderid) WHERE status = 'offered';
  CREATE UNIQUE INDEX IF NOT EXISTS uq_rider_assignments_open_offer_rider
    ON public.rider_assignments(riderid) WHERE status = 'offered';
  CREATE UNIQUE INDEX IF NOT EXISTS uq_rider_assignments_accepted_order
    ON public.rider_assignments(orderid) WHERE status = 'accepted';
EXCEPTION WHEN unique_violation THEN
  RAISE NOTICE 'Legacy rider_assignments rows conflict with the new unique indexes; '
               'clean them up and re-run this migration.';
END $$;

-- ------------------------------------------------------------------------------
-- 2. NEW TABLES
-- ------------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS public.order_status_history (
  id BIGINT GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
  order_id BIGINT NOT NULL REFERENCES public.orders(id) ON DELETE CASCADE,
  from_status TEXT,
  to_status TEXT NOT NULL,
  changed_by BIGINT REFERENCES public.users(id) ON DELETE SET NULL,
  actor_role TEXT,
  note TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_order_status_history_order
  ON public.order_status_history(order_id, created_at);

CREATE TABLE IF NOT EXISTS public.rider_location_history (
  id BIGINT GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
  rider_id BIGINT NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  order_id BIGINT REFERENCES public.orders(id) ON DELETE CASCADE,
  latitude DOUBLE PRECISION NOT NULL,
  longitude DOUBLE PRECISION NOT NULL,
  accuracy DOUBLE PRECISION,
  heading DOUBLE PRECISION,
  speed DOUBLE PRECISION,
  recorded_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_rider_location_history_rider
  ON public.rider_location_history(rider_id, recorded_at DESC);
CREATE INDEX IF NOT EXISTS idx_rider_location_history_order
  ON public.rider_location_history(order_id, recorded_at DESC);

-- ------------------------------------------------------------------------------
-- 3. HELPERS
-- ------------------------------------------------------------------------------

-- Configurable workflow settings (stored in the existing app_settings table).
-- Keys: rider_search_radius_km (5), rider_search_max_radius_km (10),
--       rider_offer_timeout_seconds (60), rider_location_max_age_minutes (10),
--       rider_max_active_orders (1), pickup_arrival_radius_km (1, 0 = off)
CREATE OR REPLACE FUNCTION public.tez_setting_num(p_key TEXT, p_default NUMERIC)
RETURNS NUMERIC
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v TEXT;
BEGIN
  SELECT btrim(setting_value::TEXT, ' "') INTO v
  FROM public.app_settings WHERE setting_key = p_key LIMIT 1;
  RETURN COALESCE(NULLIF(v, '')::NUMERIC, p_default);
EXCEPTION WHEN OTHERS THEN
  RETURN p_default;
END;
$$;

CREATE OR REPLACE FUNCTION public.tez_norm_status(s TEXT)
RETURNS TEXT
LANGUAGE sql IMMUTABLE
AS $$
  SELECT CASE lower(btrim(COALESCE(s, '')))
    WHEN '' THEN 'pending'
    WHEN 'placed' THEN 'pending'
    WHEN 'searching' THEN 'pending'
    WHEN 'confirmed' THEN 'accepted'
    WHEN 'ready' THEN 'ready_for_pickup'
    WHEN 'in_transit' THEN 'on_the_way'
    WHEN 'canceled' THEN 'cancelled'
    ELSE lower(btrim(s))
  END
$$;

CREATE OR REPLACE FUNCTION public.tez_norm_vendor_status(s TEXT)
RETURNS TEXT
LANGUAGE sql IMMUTABLE
AS $$
  SELECT CASE lower(btrim(COALESCE(s, '')))
    WHEN '' THEN 'pending'
    WHEN 'placed' THEN 'pending'
    WHEN 'pending_prescription' THEN 'pending'
    WHEN 'confirmed' THEN 'accepted'
    WHEN 'ready_for_pickup' THEN 'ready'
    WHEN 'rejected' THEN 'cancelled'
    WHEN 'prescription_rejected' THEN 'cancelled'
    WHEN 'on_the_way' THEN 'picked_up'
    ELSE lower(btrim(s))
  END
$$;

CREATE OR REPLACE FUNCTION public.tez_haversine_km(
  lat1 DOUBLE PRECISION, lng1 DOUBLE PRECISION,
  lat2 DOUBLE PRECISION, lng2 DOUBLE PRECISION
) RETURNS DOUBLE PRECISION
LANGUAGE sql IMMUTABLE
AS $$
  SELECT CASE
    WHEN lat1 IS NULL OR lng1 IS NULL OR lat2 IS NULL OR lng2 IS NULL THEN NULL
    ELSE 2 * 6371.0 * asin(LEAST(1.0, sqrt(
      power(sin(radians(lat2 - lat1) / 2), 2) +
      cos(radians(lat1)) * cos(radians(lat2)) * power(sin(radians(lng2 - lng1) / 2), 2)
    )))
  END
$$;

-- Identity: the app keys users by email (public.users.id is a BIGINT, not the
-- auth UUID). These helpers resolve the signed-in caller.
CREATE OR REPLACE FUNCTION public.tez_app_user_ids()
RETURNS SETOF BIGINT
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT id FROM public.users
  WHERE lower(email) = lower(COALESCE(auth.jwt() ->> 'email', ''))
    AND COALESCE(auth.jwt() ->> 'email', '') <> ''
$$;

CREATE OR REPLACE FUNCTION public.tez_app_user_id(p_role TEXT DEFAULT NULL)
RETURNS BIGINT
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT id FROM public.users
  WHERE lower(email) = lower(COALESCE(auth.jwt() ->> 'email', ''))
    AND COALESCE(auth.jwt() ->> 'email', '') <> ''
    AND (p_role IS NULL OR lower(COALESCE(role, '')) = lower(p_role))
  ORDER BY id
  LIMIT 1
$$;

CREATE OR REPLACE FUNCTION public.tez_is_admin()
RETURNS BOOLEAN
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.users
    WHERE lower(email) = lower(COALESCE(auth.jwt() ->> 'email', ''))
      AND COALESCE(auth.jwt() ->> 'email', '') <> ''
      AND lower(COALESCE(role, '')) = 'admin'
  )
$$;

CREATE OR REPLACE FUNCTION public.tez_is_order_vendor(p_order_id BIGINT)
RETURNS BOOLEAN
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT EXISTS (
      SELECT 1 FROM public.vendor_orders vo
      WHERE vo.order_id = p_order_id
        AND vo.vendor_id IN (SELECT public.tez_app_user_ids())
    ) OR EXISTS (
      SELECT 1 FROM public.orders o
      WHERE o.id = p_order_id
        AND o.vendor_id IN (SELECT public.tez_app_user_ids())
    )
$$;

CREATE OR REPLACE FUNCTION public.tez_has_open_offer(p_order_id BIGINT)
RETURNS BOOLEAN
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.rider_assignments ra
    WHERE ra.orderid = p_order_id
      AND ra.status = 'offered'
      AND ra.riderid IN (SELECT public.tez_app_user_ids())
  )
$$;

CREATE OR REPLACE FUNCTION public.tez_can_view_order(p_order_id BIGINT)
RETURNS BOOLEAN
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT public.tez_is_admin()
      OR EXISTS (
        SELECT 1 FROM public.orders o
        WHERE o.id = p_order_id
          AND (o.user_id IN (SELECT public.tez_app_user_ids())
               OR o.rider_id IN (SELECT public.tez_app_user_ids()))
      )
      OR public.tez_is_order_vendor(p_order_id)
      OR public.tez_has_open_offer(p_order_id)
$$;

CREATE OR REPLACE FUNCTION public.tez_order_vendor_ids(
  p_order_id BIGINT,
  p_include_cancelled BOOLEAN DEFAULT FALSE
) RETURNS SETOF BIGINT
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT vo.vendor_id FROM public.vendor_orders vo
  WHERE vo.order_id = p_order_id
    AND vo.vendor_id IS NOT NULL
    AND (p_include_cancelled OR public.tez_norm_vendor_status(vo.status) <> 'cancelled')
  UNION
  SELECT o.vendor_id FROM public.orders o
  WHERE o.id = p_order_id AND o.vendor_id IS NOT NULL
$$;

CREATE OR REPLACE FUNCTION public.tez_rider_is_busy(p_rider BIGINT)
RETURNS BOOLEAN
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_busy BOOLEAN;
BEGIN
  SELECT EXISTS (
    SELECT 1 FROM public.orders o
    WHERE o.rider_id = p_rider
      AND public.tez_norm_status(o.order_status)
          IN ('rider_assigned', 'rider_at_vendor', 'picked_up', 'on_the_way')
  ) INTO v_busy;
  IF v_busy THEN RETURN TRUE; END IF;

  BEGIN
    SELECT EXISTS (
      SELECT 1 FROM public.personal_errands e
      WHERE e.rider_id::TEXT = p_rider::TEXT
        AND upper(COALESCE(e.status, '')) NOT IN ('REQUESTED', 'COMPLETED', 'CANCELLED')
    ) INTO v_busy;
  EXCEPTION WHEN OTHERS THEN
    v_busy := FALSE;
  END;
  RETURN COALESCE(v_busy, FALSE);
END;
$$;

CREATE OR REPLACE FUNCTION public.tez_ensure_rider_row(p_rider BIGINT)
RETURNS VOID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.riders WHERE userid = p_rider) THEN
    INSERT INTO public.riders (userid, is_available, isavailable, is_online)
    VALUES (p_rider, FALSE, FALSE, FALSE);
  END IF;
END;
$$;

-- Marks the rider available again only if they are online and have no live job.
CREATE OR REPLACE FUNCTION public.tez_refresh_rider_availability(p_rider BIGINT)
RETURNS VOID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_free BOOLEAN := NOT public.tez_rider_is_busy(p_rider);
BEGIN
  IF p_rider IS NULL THEN RETURN; END IF;
  UPDATE public.riders
     SET is_available = (COALESCE(is_online, FALSE) AND v_free),
         isavailable  = (COALESCE(is_online, FALSE) AND v_free)
   WHERE userid = p_rider;
END;
$$;

-- Pickup point: first active vendor's saved store location. For instant rider
-- requests (no vendor) the pickup is the customer's own location.
-- Never invents coordinates: returns NULLs when nothing real is stored.
CREATE OR REPLACE FUNCTION public.tez_resolve_pickup(
  p_order_id BIGINT,
  OUT lat DOUBLE PRECISION,
  OUT lng DOUBLE PRECISION,
  OUT vendor_user_id BIGINT
)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_o RECORD;
BEGIN
  SELECT o.vendor_id, o.delivery_lat, o.delivery_lng INTO v_o
  FROM public.orders o WHERE o.id = p_order_id;
  IF NOT FOUND THEN RETURN; END IF;

  SELECT vo.vendor_id INTO vendor_user_id
  FROM public.vendor_orders vo
  WHERE vo.order_id = p_order_id
    AND public.tez_norm_vendor_status(vo.status) <> 'cancelled'
  ORDER BY vo.id
  LIMIT 1;
  vendor_user_id := COALESCE(vendor_user_id, v_o.vendor_id);

  IF vendor_user_id IS NOT NULL THEN
    SELECT v.latitude::DOUBLE PRECISION, v.longitude::DOUBLE PRECISION INTO lat, lng
    FROM public.vendors v
    WHERE v.user_id = vendor_user_id
      AND v.latitude IS NOT NULL AND v.longitude IS NOT NULL
      AND NOT (v.latitude = 0 AND v.longitude = 0)
    ORDER BY v.id
    LIMIT 1;

    IF lat IS NULL THEN
      SELECT s.latitude::DOUBLE PRECISION, s.longitude::DOUBLE PRECISION INTO lat, lng
      FROM public.stores s
      WHERE s.vendor_id = vendor_user_id
        AND s.latitude IS NOT NULL AND s.longitude IS NOT NULL
        AND NOT (s.latitude = 0 AND s.longitude = 0)
      ORDER BY s.id
      LIMIT 1;
    END IF;
    RETURN;
  END IF;

  IF v_o.delivery_lat IS NOT NULL AND v_o.delivery_lng IS NOT NULL
     AND NOT (v_o.delivery_lat = 0 AND v_o.delivery_lng = 0) THEN
    lat := v_o.delivery_lat::DOUBLE PRECISION;
    lng := v_o.delivery_lng::DOUBLE PRECISION;
  END IF;
END;
$$;

-- ------------------------------------------------------------------------------
-- 4. NOTIFICATIONS (stored in the existing notifications table)
-- ------------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.tez_notify(
  p_user BIGINT,
  p_title TEXT,
  p_message TEXT,
  p_type TEXT DEFAULT 'order',
  p_order BIGINT DEFAULT NULL
) RETURNS VOID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF p_user IS NULL THEN RETURN; END IF;
  BEGIN
    INSERT INTO public.notifications (user_id, title, message, type, related_order_id)
    VALUES (p_user, p_title, p_message, COALESCE(p_type, 'order'), p_order);
  EXCEPTION WHEN OTHERS THEN
    BEGIN
      INSERT INTO public.notifications (user_id, title, message, type)
      VALUES (p_user, p_title, p_message, COALESCE(p_type, 'order'));
    EXCEPTION WHEN OTHERS THEN
      NULL; -- a notification failure must never block an order transition
    END;
  END;
END;
$$;

CREATE OR REPLACE FUNCTION public.tez_notify_admins(
  p_title TEXT, p_message TEXT, p_order BIGINT DEFAULT NULL
) RETURNS VOID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_admin RECORD;
BEGIN
  FOR v_admin IN SELECT id FROM public.users WHERE lower(COALESCE(role, '')) = 'admin' LOOP
    PERFORM public.tez_notify(v_admin.id, p_title, p_message, 'system', p_order);
  END LOOP;
END;
$$;

-- ------------------------------------------------------------------------------
-- 5. DELIVERY OTP (hash stored server-side; plain code only sent to customer)
-- ------------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.tez_issue_delivery_otp(
  p_order_id BIGINT,
  p_is_resend BOOLEAN DEFAULT FALSE
) RETURNS VOID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
DECLARE
  v_user BIGINT;
  v_bytes BYTEA;
  v_num BIGINT;
  v_plain TEXT;
  v_email TEXT;
  v_name TEXT;
BEGIN
  SELECT user_id INTO v_user FROM public.orders WHERE id = p_order_id;

  v_bytes := gen_random_bytes(4);
  v_num := ((get_byte(v_bytes, 0)::BIGINT << 24) |
            (get_byte(v_bytes, 1)::BIGINT << 16) |
            (get_byte(v_bytes, 2)::BIGINT << 8) |
             get_byte(v_bytes, 3)::BIGINT) % 900000;
  v_plain := (100000 + v_num)::TEXT;

  INSERT INTO public.delivery_otps
    (order_id, otp_hash, expires_at, attempts, max_attempts, used_at, last_resend_at, created_at)
  VALUES
    (p_order_id, encode(digest(v_plain, 'sha256'), 'hex'),
     NOW() + INTERVAL '24 hours', 0, 5, NULL, NOW(), NOW())
  ON CONFLICT (order_id) DO UPDATE
    SET otp_hash = EXCLUDED.otp_hash,
        expires_at = EXCLUDED.expires_at,
        attempts = 0,
        max_attempts = 5,
        used_at = NULL,
        last_resend_at = NOW();

  -- Never keep a readable OTP on the order row (riders can read their order).
  UPDATE public.orders SET delivery_otp = NULL WHERE id = p_order_id AND delivery_otp IS NOT NULL;

  -- The OTP is the first 6-digit number in the message (the app extracts it).
  PERFORM public.tez_notify(
    v_user,
    CASE WHEN p_is_resend THEN 'New Delivery OTP' ELSE 'Delivery OTP' END,
    'Your delivery OTP is ' || v_plain || ' for order #' || p_order_id ||
      '. Share it with your rider only when they reach your doorstep.',
    'order',
    p_order_id
  );

  BEGIN
    SELECT email, name INTO v_email, v_name FROM public.users WHERE id = v_user;
    IF COALESCE(btrim(v_email), '') <> '' THEN
      INSERT INTO public.email_outbox (to_email, subject, body_text, template, status)
      VALUES (
        v_email,
        'Tez Rider Delivery OTP for Order #' || p_order_id,
        'Hi ' || COALESCE(NULLIF(btrim(v_name), ''), 'Customer') || E',\n\n' ||
        'Your 6-digit delivery OTP is: ' || v_plain || E'\n\n' ||
        E'Share it with your rider only when they reach your doorstep.\n\n' ||
        'Thank you for choosing Tez Rider!',
        'otp',
        'pending'
      );
    END IF;
  EXCEPTION WHEN OTHERS THEN
    NULL; -- email is best-effort; the in-app notification is authoritative
  END;
END;
$$;

-- ------------------------------------------------------------------------------
-- 6. AUTOMATIC NEAREST-RIDER ASSIGNMENT (concurrency safe)
-- ------------------------------------------------------------------------------
-- Locks the order row, expires timed-out offers, then offers the order to the
-- best eligible rider: online, approved, not blocked, available, fresh GPS,
-- below the active-order limit, not previously declined/expired for this order
-- and without another open offer. Ranked by: inside 5 km first (then up to
-- 10 km), distance weighted by active load, small bonus for rating.
CREATE OR REPLACE FUNCTION public.tez_assign_nearest_rider(p_order_id BIGINT)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_order public.orders%ROWTYPE;
  v_status TEXT;
  v_lat DOUBLE PRECISION;
  v_lng DOUBLE PRECISION;
  v_vendor BIGINT;
  v_radius DOUBLE PRECISION := public.tez_setting_num('rider_search_radius_km', 5);
  v_max_radius DOUBLE PRECISION := public.tez_setting_num('rider_search_max_radius_km', 10);
  v_timeout INT := public.tez_setting_num('rider_offer_timeout_seconds', 60)::INT;
  v_max_age INT := public.tez_setting_num('rider_location_max_age_minutes', 10)::INT;
  v_max_active INT := public.tez_setting_num('rider_max_active_orders', 1)::INT;
  v_open RECORD;
  v_cand RECORD;
  v_expired RECORD;
  v_assignment_id BIGINT;
  v_expires TIMESTAMPTZ;
BEGIN
  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'offered', false, 'message', 'Order not found.');
  END IF;
  v_status := public.tez_norm_status(v_order.order_status);

  -- 1) expire offers that ran past their response window
  FOR v_expired IN
    UPDATE public.rider_assignments
       SET status = 'expired', responded_at = NOW(),
           response_reason = 'No response within the time limit'
     WHERE orderid = p_order_id AND status = 'offered' AND expires_at <= NOW()
     RETURNING riderid
  LOOP
    PERFORM public.tez_notify(v_expired.riderid, 'Delivery Request Expired',
      'The request for order #' || p_order_id || ' expired and was offered to another rider.',
      'delivery_request', p_order_id);
  END LOOP;

  -- 2) nothing to do unless the order is waiting for a rider
  IF v_order.rider_id IS NOT NULL OR v_status NOT IN ('ready_for_pickup', 'waiting_for_rider') THEN
    UPDATE public.rider_assignments
       SET status = 'cancelled', responded_at = NOW(),
           response_reason = 'Order no longer awaiting a rider'
     WHERE orderid = p_order_id AND status = 'offered';
    RETURN jsonb_build_object('success', true, 'offered', false,
      'assigned', v_order.rider_id IS NOT NULL, 'status', v_status,
      'message', 'Order is not awaiting a rider.');
  END IF;

  -- 3) an offer is already pending: never offer the same order twice at once
  SELECT id, expires_at INTO v_open
  FROM public.rider_assignments
  WHERE orderid = p_order_id AND status = 'offered'
  LIMIT 1;
  IF FOUND THEN
    RETURN jsonb_build_object('success', true, 'offered', true,
      'assignment_id', v_open.id, 'expires_at', v_open.expires_at,
      'message', 'Waiting for the offered rider to respond.');
  END IF;

  -- 4) pickup location (real data only)
  SELECT r.lat, r.lng, r.vendor_user_id INTO v_lat, v_lng, v_vendor
  FROM public.tez_resolve_pickup(p_order_id) r;

  UPDATE public.orders
     SET order_status = CASE WHEN v_status = 'ready_for_pickup' THEN 'waiting_for_rider' ELSE order_status END,
         pickup_lat = COALESCE(v_lat, pickup_lat),
         pickup_lng = COALESCE(v_lng, pickup_lng),
         assignment_attempts = COALESCE(assignment_attempts, 0) + 1,
         last_assignment_attempt_at = NOW()
   WHERE id = p_order_id;

  IF v_lat IS NULL OR v_lng IS NULL THEN
    IF v_order.no_rider_alerted_at IS NULL THEN
      PERFORM public.tez_notify_admins('Pickup Location Missing',
        'Order #' || p_order_id || ' is ready but the store has no saved location, so riders cannot be matched.',
        p_order_id);
      IF v_vendor IS NOT NULL THEN
        PERFORM public.tez_notify(v_vendor, 'Set Your Store Location 📍',
          'Order #' || p_order_id || ' is waiting for a rider, but your store location is not saved. ' ||
          'Open Store Settings and save your location.', 'order', p_order_id);
      END IF;
      UPDATE public.orders SET no_rider_alerted_at = NOW() WHERE id = p_order_id;
    END IF;
    RETURN jsonb_build_object('success', false, 'offered', false,
      'message', 'The store pickup location is not saved, so riders cannot be matched yet.');
  END IF;

  -- 5) pick the best eligible rider
  FOR v_cand IN
    WITH riders_latest AS (
      SELECT DISTINCT ON (r.userid)
             r.id AS rider_row_id,
             r.userid AS rider_id,
             r.latitude::DOUBLE PRECISION AS lat,
             r.longitude::DOUBLE PRECISION AS lng
      FROM public.riders r
      JOIN public.users u ON u.id = r.userid
      WHERE r.userid IS NOT NULL
        AND lower(COALESCE(u.role, '')) = 'rider'
        AND COALESCE(u.is_blocked, FALSE) = FALSE
        AND lower(COALESCE(u.verification_status, 'approved')) IN ('approved', 'verified', 'active')
        AND COALESCE(r.is_online, FALSE) = TRUE
        AND COALESCE(r.is_available, r.isavailable, TRUE) = TRUE
        AND r.latitude IS NOT NULL AND r.longitude IS NOT NULL
        AND NOT (r.latitude = 0 AND r.longitude = 0)
        AND r.location_updated_at >= NOW() - make_interval(mins => v_max_age)
      ORDER BY r.userid, r.location_updated_at DESC NULLS LAST
    ),
    scored AS (
      SELECT rl.*,
             public.tez_haversine_km(v_lat, v_lng, rl.lat, rl.lng) AS dist_km,
             (SELECT count(*) FROM public.orders o
               WHERE o.rider_id = rl.rider_id
                 AND public.tez_norm_status(o.order_status)
                     IN ('rider_assigned', 'rider_at_vendor', 'picked_up', 'on_the_way'))::INT AS active_load,
             COALESCE((SELECT avg(rv.rating)::DOUBLE PRECISION
                         FROM public.reviews rv
                         JOIN public.orders o2 ON o2.id::TEXT = rv.order_id::TEXT
                        WHERE o2.rider_id = rl.rider_id), 4.0) AS rating
      FROM riders_latest rl
      WHERE NOT EXISTS (
              SELECT 1 FROM public.rider_assignments ra
              WHERE ra.orderid = p_order_id AND ra.riderid = rl.rider_id
                AND ra.status IN ('rejected', 'expired', 'cancelled'))
        AND NOT EXISTS (
              SELECT 1 FROM public.rider_assignments ra
              WHERE ra.riderid = rl.rider_id AND ra.status = 'offered')
    )
    SELECT * FROM scored
    WHERE dist_km <= v_max_radius AND active_load < v_max_active
    ORDER BY (dist_km > v_radius),
             dist_km * (1 + 0.5 * active_load) - (rating - 4.0) * 0.3,
             dist_km
    LIMIT 10
  LOOP
    BEGIN
      -- skip riders currently being offered another order by a parallel call
      PERFORM 1 FROM public.riders WHERE id = v_cand.rider_row_id FOR UPDATE SKIP LOCKED;
      IF NOT FOUND THEN
        CONTINUE;
      END IF;

      v_expires := NOW() + make_interval(secs => v_timeout);
      INSERT INTO public.rider_assignments
        (riderid, orderid, status, distance_km, score, search_radius_km,
         offered_at, expires_at, created_at)
      VALUES
        (v_cand.rider_id, p_order_id, 'offered',
         round(v_cand.dist_km::NUMERIC, 2),
         round((v_cand.dist_km * (1 + 0.5 * v_cand.active_load) - (v_cand.rating - 4.0) * 0.3)::NUMERIC, 3),
         CASE WHEN v_cand.dist_km <= v_radius THEN v_radius ELSE v_max_radius END,
         NOW(), v_expires, NOW())
      RETURNING id INTO v_assignment_id;
    EXCEPTION WHEN unique_violation THEN
      CONTINUE; -- rider just got another offer, or order got one concurrently
    END;

    PERFORM public.tez_notify(v_cand.rider_id, 'New Delivery Request 🛎️',
      'Pickup for order #' || p_order_id || ' is ' || round(v_cand.dist_km::NUMERIC, 1) ||
      ' km away. Accept within ' || v_timeout || ' seconds.',
      'delivery_request', p_order_id);

    RETURN jsonb_build_object('success', true, 'offered', true,
      'assignment_id', v_assignment_id, 'rider_id', v_cand.rider_id,
      'distance_km', round(v_cand.dist_km::NUMERIC, 2), 'expires_at', v_expires,
      'message', 'Delivery request sent to the nearest available rider.');
  END LOOP;

  -- 6) nobody eligible: stay in waiting_for_rider; retried automatically
  IF v_order.no_rider_alerted_at IS NULL THEN
    PERFORM public.tez_notify_admins('No Rider Available',
      'Order #' || p_order_id || ' has no eligible online rider within ' || v_max_radius ||
      ' km. The system keeps retrying automatically.', p_order_id);
    UPDATE public.orders SET no_rider_alerted_at = NOW() WHERE id = p_order_id;
  END IF;
  RETURN jsonb_build_object('success', true, 'offered', false,
    'message', 'No rider is available nearby yet. We will keep searching automatically.');
END;
$$;

-- Re-offers orders whose offer timed out (locks each order before touching it).
CREATE OR REPLACE FUNCTION public.tez_expire_stale_offers()
RETURNS INT
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_rec RECORD;
  v_n INT := 0;
BEGIN
  FOR v_rec IN
    SELECT DISTINCT orderid FROM public.rider_assignments
    WHERE status = 'offered' AND expires_at <= NOW()
  LOOP
    PERFORM public.tez_assign_nearest_rider(v_rec.orderid);
    v_n := v_n + 1;
  END LOOP;
  RETURN v_n;
END;
$$;

-- Retries orders still waiting for a rider (throttled per order to 10 s).
CREATE OR REPLACE FUNCTION public.tez_dispatch_waiting_orders(p_limit INT DEFAULT 10)
RETURNS INT
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_rec RECORD;
  v_n INT := 0;
BEGIN
  PERFORM public.tez_expire_stale_offers();
  FOR v_rec IN
    SELECT o.id FROM public.orders o
    WHERE o.rider_id IS NULL
      AND lower(COALESCE(o.order_status, '')) IN ('ready_for_pickup', 'ready', 'waiting_for_rider')
      AND (o.last_assignment_attempt_at IS NULL
           OR o.last_assignment_attempt_at < NOW() - INTERVAL '10 seconds')
      AND NOT EXISTS (SELECT 1 FROM public.rider_assignments ra
                      WHERE ra.orderid = o.id AND ra.status = 'offered')
    ORDER BY COALESCE(o.ready_at, o.created_at)
    LIMIT GREATEST(COALESCE(p_limit, 10), 1)
  LOOP
    PERFORM public.tez_assign_nearest_rider(v_rec.id);
    v_n := v_n + 1;
  END LOOP;
  RETURN v_n;
END;
$$;

-- ------------------------------------------------------------------------------
-- 7. TRIGGERS: transition guard, timestamps, history, notifications
-- ------------------------------------------------------------------------------

-- SECURITY INVOKER on purpose: current_user tells us whether the change comes
-- straight from a client ('authenticated'/'anon') or from a trusted
-- SECURITY DEFINER workflow function (which validates on its own).
CREATE OR REPLACE FUNCTION public.tez_orders_workflow_guard()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = public, pg_temp
AS $$
DECLARE
  v_from TEXT;
  v_to TEXT;
  v_untrusted BOOLEAN := current_user IN ('authenticated', 'anon');
  v_admin BOOLEAN;
  v_is_vendor BOOLEAN;
  v_is_customer BOOLEAN;
BEGIN
  IF TG_OP = 'INSERT' THEN
    NEW.status_updated_at := NOW();
    IF v_untrusted AND NOT public.tez_is_admin() THEN
      -- every new client order starts as pending with no rider
      NEW.order_status := 'pending';
      NEW.rider_id := NULL;
    END IF;
    RETURN NEW;
  END IF;

  IF NEW.order_status IS NOT DISTINCT FROM OLD.order_status
     AND NEW.rider_id IS NOT DISTINCT FROM OLD.rider_id THEN
    RETURN NEW;
  END IF;

  v_from := public.tez_norm_status(OLD.order_status);
  v_to := public.tez_norm_status(NEW.order_status);

  IF v_untrusted THEN
    v_admin := public.tez_is_admin();
    IF NOT v_admin THEN
      IF NEW.rider_id IS DISTINCT FROM OLD.rider_id THEN
        RAISE EXCEPTION 'Rider assignment is managed by the Tez Rider dispatch service.'
          USING ERRCODE = '42501';
      END IF;

      IF v_from <> v_to THEN
        v_is_vendor := public.tez_is_order_vendor(OLD.id);
        v_is_customer := OLD.user_id IN (SELECT public.tez_app_user_ids());

        IF v_is_vendor AND (
             (v_from = 'pending'   AND v_to IN ('accepted', 'rejected', 'cancelled')) OR
             (v_from = 'accepted'  AND v_to IN ('preparing', 'ready_for_pickup', 'cancelled', 'rejected')) OR
             (v_from = 'preparing' AND v_to IN ('ready_for_pickup', 'cancelled', 'rejected'))
           ) THEN
          IF v_to = 'ready_for_pickup'
             AND COALESCE(NEW.has_prescription_items, FALSE)
             AND COALESCE(NEW.prescription_status, 'none') <> 'approved' THEN
            RAISE EXCEPTION 'The prescription must be approved before this order can be marked ready.'
              USING ERRCODE = 'P0001';
          END IF;
        ELSIF v_is_customer AND v_from = 'pending' AND v_to = 'cancelled' THEN
          NULL;
        ELSE
          RAISE EXCEPTION 'Order status change from "%" to "%" is not allowed for your account.', v_from, v_to
            USING ERRCODE = '42501';
        END IF;
      END IF;
    END IF;
  END IF;

  IF v_from IS DISTINCT FROM v_to THEN
    NEW.status_updated_at := NOW();
    IF v_to = 'accepted' THEN
      NEW.accepted_at := COALESCE(NEW.accepted_at, NOW());
    ELSIF v_to = 'preparing' THEN
      NEW.accepted_at := COALESCE(NEW.accepted_at, NOW());
      NEW.preparing_at := COALESCE(NEW.preparing_at, NOW());
    ELSIF v_to = 'ready_for_pickup' THEN
      NEW.accepted_at := COALESCE(NEW.accepted_at, NOW());
      NEW.ready_at := NOW();
    ELSIF v_to = 'waiting_for_rider' THEN
      NEW.ready_at := COALESCE(NEW.ready_at, NOW());
      NEW.rider_search_started_at := COALESCE(NEW.rider_search_started_at, NOW());
    ELSIF v_to = 'rider_assigned' THEN
      NEW.rider_assigned_at := NOW();
      NEW.rider_arrived_at := NULL;
    ELSIF v_to = 'rider_at_vendor' THEN
      NEW.rider_arrived_at := NOW();
    ELSIF v_to = 'picked_up' THEN
      NEW.picked_up_at := NOW();
    ELSIF v_to = 'on_the_way' THEN
      NEW.picked_up_at := COALESCE(NEW.picked_up_at, NOW());
      NEW.in_transit_at := NOW();
    ELSIF v_to = 'delivered' THEN
      NEW.delivered_at := NOW();
    ELSIF v_to IN ('cancelled', 'rejected') THEN
      NEW.cancelled_at := NOW();
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_a_orders_workflow_guard ON public.orders;
CREATE TRIGGER trg_a_orders_workflow_guard
  BEFORE INSERT OR UPDATE ON public.orders
  FOR EACH ROW EXECUTE FUNCTION public.tez_orders_workflow_guard();

CREATE OR REPLACE FUNCTION public.tez_orders_workflow_after()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_from TEXT;
  v_to TEXT;
  v_actor BIGINT;
  v_role TEXT;
  v_note TEXT;
  v_ref TEXT;
  v_rider_name TEXT;
  v_vendor BIGINT;
  v_offer RECORD;
  v_is_instant BOOLEAN;
BEGIN
  v_to := public.tez_norm_status(NEW.order_status);
  IF TG_OP = 'UPDATE' THEN
    v_from := public.tez_norm_status(OLD.order_status);
    IF v_from = v_to THEN RETURN NULL; END IF;
  END IF;

  v_actor := public.tez_app_user_id();
  v_role := COALESCE(
    NULLIF(current_setting('tez.actor_role', true), ''),
    (SELECT lower(role) FROM public.users WHERE id = v_actor),
    'system');
  v_note := NULLIF(current_setting('tez.status_note', true), '');

  INSERT INTO public.order_status_history (order_id, from_status, to_status, changed_by, actor_role, note)
  VALUES (NEW.id, v_from, v_to, v_actor, v_role, v_note);

  v_ref := '#' || NEW.id;

  IF TG_OP = 'INSERT' THEN
    v_is_instant := NEW.vendor_id IS NULL
      AND COALESCE(NEW.delivery_address, '') ILIKE 'Instant TezRider%';
    PERFORM public.tez_notify(NEW.user_id, 'Order Placed 🎉',
      CASE WHEN v_is_instant
        THEN 'Your TezRider request ' || v_ref || ' has been placed. We are finding the nearest rider.'
        ELSE 'Your order has been placed. Waiting for vendor confirmation.'
      END, 'order', NEW.id);
    RETURN NULL;
  END IF;

  IF NEW.rider_id IS NOT NULL THEN
    SELECT NULLIF(btrim(name), '') INTO v_rider_name FROM public.users WHERE id = NEW.rider_id;
  END IF;
  v_rider_name := COALESCE(v_rider_name, 'Your rider');

  IF v_to = 'accepted' THEN
    PERFORM public.tez_notify(NEW.user_id, 'Order Accepted ✅',
      'Your order has been accepted by the vendor. Your order is now being prepared.', 'order', NEW.id);
    FOR v_vendor IN SELECT * FROM public.tez_order_vendor_ids(NEW.id) LOOP
      PERFORM public.tez_notify(v_vendor, 'Order ' || v_ref || ' Accepted',
        'Order ' || v_ref || ' is confirmed. Start preparing it and mark it ready when done.', 'order', NEW.id);
    END LOOP;

  ELSIF v_to = 'rejected' THEN
    PERFORM public.tez_notify(NEW.user_id, 'Order Rejected',
      'Sorry, your order ' || v_ref || ' was rejected by the vendor. Reason: ' ||
      COALESCE(NULLIF(btrim(NEW.rejection_reason), ''), 'The store is unable to fulfil this order right now.'),
      'order', NEW.id);
    FOR v_vendor IN SELECT * FROM public.tez_order_vendor_ids(NEW.id, TRUE) LOOP
      PERFORM public.tez_notify(v_vendor, 'Order ' || v_ref || ' Rejected',
        'You rejected order ' || v_ref || '. The customer has been informed.', 'order', NEW.id);
    END LOOP;

  ELSIF v_to = 'preparing' THEN
    PERFORM public.tez_notify(NEW.user_id, 'Preparing Your Order 🍳',
      'Your order is being prepared.', 'order', NEW.id);

  ELSIF v_to = 'ready_for_pickup' THEN
    v_is_instant := NEW.vendor_id IS NULL
      AND NOT EXISTS (SELECT 1 FROM public.vendor_orders WHERE order_id = NEW.id);
    IF NOT v_is_instant THEN
      PERFORM public.tez_notify(NEW.user_id, 'Order Ready 📦',
        'Your order is ready! We are now finding the nearest available rider to deliver your order.',
        'order', NEW.id);
    END IF;
    -- automatic rider assignment starts immediately
    PERFORM public.tez_assign_nearest_rider(NEW.id);

  ELSIF v_to = 'waiting_for_rider' THEN
    IF v_from IN ('rider_assigned', 'rider_at_vendor') THEN
      PERFORM public.tez_notify(NEW.user_id, 'Finding a New Rider',
        'Your previous rider is no longer available. We are finding the next nearest rider.', 'order', NEW.id);
      FOR v_vendor IN SELECT * FROM public.tez_order_vendor_ids(NEW.id) LOOP
        PERFORM public.tez_notify(v_vendor, 'Rider Reassignment',
          'The rider for order ' || v_ref || ' cancelled. A new rider is being assigned.', 'order', NEW.id);
      END LOOP;
    END IF;

  ELSIF v_to = 'rider_assigned' THEN
    PERFORM public.tez_notify(NEW.user_id, 'Rider Assigned 🏍️',
      'Your rider has been assigned! ' || v_rider_name || ' will pick up your order shortly.', 'order', NEW.id);
    FOR v_vendor IN SELECT * FROM public.tez_order_vendor_ids(NEW.id) LOOP
      PERFORM public.tez_notify(v_vendor, 'Rider Assigned',
        v_rider_name || ' has been assigned to order ' || v_ref || ' and is heading to your store.', 'order', NEW.id);
    END LOOP;
    PERFORM public.tez_notify(NEW.rider_id, 'Delivery Accepted',
      'You accepted order ' || v_ref || '. Head to the pickup location.', 'delivery', NEW.id);

  ELSIF v_to = 'rider_at_vendor' THEN
    PERFORM public.tez_notify(NEW.user_id, 'Rider at the Store',
      v_rider_name || ' has reached the store to collect your order.', 'order', NEW.id);
    FOR v_vendor IN SELECT * FROM public.tez_order_vendor_ids(NEW.id) LOOP
      PERFORM public.tez_notify(v_vendor, 'Rider Arrived 📍',
        v_rider_name || ' has arrived to collect order ' || v_ref || '.', 'order', NEW.id);
    END LOOP;

  ELSIF v_to = 'picked_up' THEN
    PERFORM public.tez_notify(NEW.user_id, 'Order Picked Up 🛵',
      'Your order has been picked up by your rider and is on its way!', 'order', NEW.id);
    FOR v_vendor IN SELECT * FROM public.tez_order_vendor_ids(NEW.id) LOOP
      PERFORM public.tez_notify(v_vendor, 'Order Collected ✅',
        'Order ' || v_ref || ' has been collected by ' || v_rider_name || '.', 'order', NEW.id);
    END LOOP;

  ELSIF v_to = 'on_the_way' THEN
    IF v_from <> 'picked_up' THEN
      PERFORM public.tez_notify(NEW.user_id, 'On the Way 🛵',
        'Your order is on its way!', 'order', NEW.id);
    END IF;

  ELSIF v_to = 'delivered' THEN
    PERFORM public.tez_notify(NEW.user_id, 'Order Delivered ✅',
      'Your order has been successfully delivered. Thank you for choosing Tez Rider!', 'order', NEW.id);
    FOR v_vendor IN SELECT * FROM public.tez_order_vendor_ids(NEW.id, TRUE) LOOP
      PERFORM public.tez_notify(v_vendor, 'Order ' || v_ref || ' Delivered',
        'Order ' || v_ref || ' was delivered to the customer.', 'order', NEW.id);
    END LOOP;
    PERFORM public.tez_notify(NEW.rider_id, 'Delivery Completed ✅',
      'Order ' || v_ref || ' was delivered and verified. Great job!', 'delivery', NEW.id);

  ELSIF v_to = 'cancelled' THEN
    PERFORM public.tez_notify(NEW.user_id, 'Order Cancelled',
      'Your order ' || v_ref || ' has been cancelled.' ||
      COALESCE(' Reason: ' || NULLIF(btrim(NEW.cancellation_reason), ''), ''), 'order', NEW.id);
    FOR v_vendor IN SELECT * FROM public.tez_order_vendor_ids(NEW.id, TRUE) LOOP
      PERFORM public.tez_notify(v_vendor, 'Order ' || v_ref || ' Cancelled',
        'Order ' || v_ref || ' was cancelled.', 'order', NEW.id);
    END LOOP;
    -- withdraw open offers and release an assigned rider
    FOR v_offer IN
      UPDATE public.rider_assignments
         SET status = 'cancelled', responded_at = NOW(), response_reason = 'Order cancelled'
       WHERE orderid = NEW.id AND status IN ('offered', 'accepted')
       RETURNING riderid
    LOOP
      PERFORM public.tez_notify(v_offer.riderid, 'Assignment Cancelled',
        'Order ' || v_ref || ' was cancelled. You no longer need to deliver it.', 'delivery', NEW.id);
      PERFORM public.tez_refresh_rider_availability(v_offer.riderid);
    END LOOP;

  ELSIF v_to = 'delivery_exception' THEN
    PERFORM public.tez_notify(NEW.user_id, 'Delivery Issue ⚠️',
      'There was an issue delivering your order ' || v_ref || '. Our support team is reviewing it.',
      'order', NEW.id);
    PERFORM public.tez_notify_admins('Delivery Exception',
      'Order ' || v_ref || ' needs review: ' || COALESCE(NEW.delivery_exception_reason, 'reported by rider') || '.',
      NEW.id);
  END IF;

  RETURN NULL;
END;
$$;

DROP TRIGGER IF EXISTS trg_orders_workflow_after_insert ON public.orders;
CREATE TRIGGER trg_orders_workflow_after_insert
  AFTER INSERT ON public.orders
  FOR EACH ROW EXECUTE FUNCTION public.tez_orders_workflow_after();

DROP TRIGGER IF EXISTS trg_orders_workflow_after_update ON public.orders;
CREATE TRIGGER trg_orders_workflow_after_update
  AFTER UPDATE OF order_status ON public.orders
  FOR EACH ROW EXECUTE FUNCTION public.tez_orders_workflow_after();

-- New vendor order → link vendor on the master order + notify the vendor.
CREATE OR REPLACE FUNCTION public.tez_vendor_orders_after_insert()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  UPDATE public.orders SET vendor_id = NEW.vendor_id
   WHERE id = NEW.order_id AND vendor_id IS NULL;

  PERFORM public.tez_notify(NEW.vendor_id,
    'New Order #' || NEW.order_id || ' Received 🛎️',
    'A customer placed an order worth PKR ' || COALESCE(round(NEW.sub_total)::TEXT, '0') ||
      '. Please review it and accept or reject.',
    'order', NEW.order_id);
  RETURN NULL;
END;
$$;

DROP TRIGGER IF EXISTS trg_vendor_orders_after_insert ON public.vendor_orders;
CREATE TRIGGER trg_vendor_orders_after_insert
  AFTER INSERT ON public.vendor_orders
  FOR EACH ROW EXECUTE FUNCTION public.tez_vendor_orders_after_insert();

-- ------------------------------------------------------------------------------
-- 8. CLIENT RPCs
-- ------------------------------------------------------------------------------

-- 8.1 Vendor: accept / reject / preparing / ready
CREATE OR REPLACE FUNCTION public.vendor_update_order_status(
  p_order_id BIGINT,
  p_action TEXT,
  p_reason TEXT DEFAULT NULL,
  p_lat DOUBLE PRECISION DEFAULT NULL,
  p_lng DOUBLE PRECISION DEFAULT NULL
) RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_order public.orders%ROWTYPE;
  v_vo RECORD;
  v_has_vo BOOLEAN;
  v_vendor BIGINT;
  v_action TEXT := lower(btrim(COALESCE(p_action, '')));
  v_master TEXT;
  v_vs TEXT;
  v_needs_rx BOOLEAN;
  v_reason TEXT;
  v_plat DOUBLE PRECISION;
  v_plng DOUBLE PRECISION;
  v_active INT;
  v_all_ready BOOLEAN;
  v_all_acc BOOLEAN;
  v_any_prep BOOLEAN;
  v_target TEXT;
  v_new_status TEXT;
  v_msg TEXT;
BEGIN
  PERFORM set_config('tez.actor_role', 'vendor', true);

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'message', 'Order not found.');
  END IF;

  SELECT vo.id, vo.vendor_id, vo.status, vo.requires_prescription INTO v_vo
  FROM public.vendor_orders vo
  WHERE vo.order_id = p_order_id
    AND vo.vendor_id IN (SELECT public.tez_app_user_ids())
  ORDER BY vo.id
  LIMIT 1
  FOR UPDATE;
  v_has_vo := FOUND;

  IF v_has_vo THEN
    v_vendor := v_vo.vendor_id;
  ELSIF v_order.vendor_id IN (SELECT public.tez_app_user_ids()) THEN
    v_vendor := v_order.vendor_id;
  ELSE
    RETURN jsonb_build_object('success', false, 'message', 'This order does not belong to your store.');
  END IF;

  v_master := public.tez_norm_status(v_order.order_status);
  IF v_master NOT IN ('pending', 'accepted', 'preparing') THEN
    RETURN jsonb_build_object('success', false, 'status', v_master,
      'message', 'This order is already ' || replace(v_master, '_', ' ') || '.');
  END IF;

  v_vs := CASE WHEN v_has_vo THEN public.tez_norm_vendor_status(v_vo.status) ELSE v_master END;
  v_needs_rx := CASE WHEN v_has_vo THEN COALESCE(v_vo.requires_prescription, FALSE)
                     ELSE COALESCE(v_order.has_prescription_items, FALSE) END;

  IF v_action = 'accept' THEN
    IF v_vs <> 'pending' THEN
      RETURN jsonb_build_object('success', false, 'message', 'This order has already been accepted.');
    END IF;
    IF v_needs_rx AND COALESCE(v_order.prescription_status, 'none') <> 'approved' THEN
      RETURN jsonb_build_object('success', false,
        'message', 'Review and approve the prescription before accepting this order.');
    END IF;
    IF v_has_vo THEN
      UPDATE public.vendor_orders SET status = 'accepted', accepted_at = NOW() WHERE id = v_vo.id;
    END IF;
    v_msg := 'Order accepted. The customer has been notified.';

  ELSIF v_action = 'reject' THEN
    IF v_vs NOT IN ('pending', 'accepted', 'preparing') THEN
      RETURN jsonb_build_object('success', false, 'message', 'This order can no longer be rejected.');
    END IF;
    v_reason := COALESCE(NULLIF(btrim(p_reason), ''), 'The store is unable to fulfil this order right now.');
    IF v_has_vo THEN
      UPDATE public.vendor_orders SET status = 'cancelled', rejection_reason = v_reason WHERE id = v_vo.id;
    END IF;
    v_msg := 'Order rejected. The customer has been notified.';

  ELSIF v_action = 'preparing' THEN
    IF v_vs = 'pending' THEN
      RETURN jsonb_build_object('success', false, 'message', 'Accept the order before starting preparation.');
    END IF;
    IF v_vs <> 'accepted' THEN
      RETURN jsonb_build_object('success', false, 'message', 'This order is already ' || replace(v_vs, '_', ' ') || '.');
    END IF;
    IF v_has_vo THEN
      UPDATE public.vendor_orders SET status = 'preparing', preparing_at = NOW() WHERE id = v_vo.id;
    END IF;
    v_msg := 'Order marked as preparing.';

  ELSIF v_action = 'ready' THEN
    IF v_vs = 'pending' THEN
      RETURN jsonb_build_object('success', false, 'message', 'You must accept the order before marking it ready.');
    END IF;
    IF v_vs NOT IN ('accepted', 'preparing') THEN
      RETURN jsonb_build_object('success', false, 'message', 'This order is already marked ready.');
    END IF;
    IF v_needs_rx AND COALESCE(v_order.prescription_status, 'none') <> 'approved' THEN
      RETURN jsonb_build_object('success', false,
        'message', 'The prescription must be approved before this order can be marked ready.');
    END IF;

    -- Save the store location from the vendor's real device GPS if missing.
    IF p_lat IS NOT NULL AND p_lng IS NOT NULL
       AND p_lat BETWEEN -90 AND 90 AND p_lng BETWEEN -180 AND 180
       AND NOT (p_lat = 0 AND p_lng = 0) THEN
      IF EXISTS (SELECT 1 FROM public.vendors WHERE user_id = v_vendor) THEN
        UPDATE public.vendors SET latitude = p_lat, longitude = p_lng
         WHERE user_id = v_vendor AND (latitude IS NULL OR longitude IS NULL);
      ELSE
        BEGIN
          INSERT INTO public.vendors (user_id, store_name, latitude, longitude)
          SELECT v_vendor, COALESCE(NULLIF(btrim(u.business_name), ''), NULLIF(btrim(u.name), ''), 'Store'), p_lat, p_lng
          FROM public.users u WHERE u.id = v_vendor;
        EXCEPTION WHEN OTHERS THEN NULL;
        END;
      END IF;
    END IF;

    SELECT r.lat, r.lng INTO v_plat, v_plng FROM public.tez_resolve_pickup(p_order_id) r;
    IF v_plat IS NULL OR v_plng IS NULL THEN
      RETURN jsonb_build_object('success', false, 'needs_location', true,
        'message', 'Your store location is not saved. Allow location access or save it in Store Settings so riders can find you.');
    END IF;

    IF v_has_vo THEN
      UPDATE public.vendor_orders SET status = 'ready', ready_at = NOW() WHERE id = v_vo.id;
    END IF;
    v_msg := 'Order marked ready. Finding the nearest rider…';

  ELSE
    RETURN jsonb_build_object('success', false, 'message', 'Unknown action: ' || COALESCE(p_action, ''));
  END IF;

  -- Recompute the master order status from all vendor parts.
  IF v_has_vo THEN
    SELECT count(*) FILTER (WHERE s <> 'cancelled'),
           bool_and(s = 'ready') FILTER (WHERE s <> 'cancelled'),
           bool_and(s IN ('accepted', 'preparing', 'ready')) FILTER (WHERE s <> 'cancelled'),
           bool_or(s IN ('preparing', 'ready')) FILTER (WHERE s <> 'cancelled')
      INTO v_active, v_all_ready, v_all_acc, v_any_prep
    FROM (SELECT public.tez_norm_vendor_status(status) AS s
            FROM public.vendor_orders WHERE order_id = p_order_id) x;

    IF COALESCE(v_active, 0) = 0 THEN
      v_target := 'rejected';
    ELSIF v_all_ready THEN
      v_target := 'ready_for_pickup';
    ELSIF v_all_acc THEN
      v_target := CASE WHEN v_any_prep THEN 'preparing' ELSE 'accepted' END;
    ELSE
      v_target := 'pending';
    END IF;
  ELSE
    v_target := CASE v_action
      WHEN 'accept' THEN 'accepted'
      WHEN 'reject' THEN 'rejected'
      WHEN 'preparing' THEN 'preparing'
      WHEN 'ready' THEN 'ready_for_pickup'
    END;
  END IF;

  IF v_target = 'rejected' THEN
    UPDATE public.orders SET rejection_reason = v_reason, order_status = 'rejected' WHERE id = p_order_id;
  ELSIF (CASE v_target WHEN 'pending' THEN 0 WHEN 'accepted' THEN 1 WHEN 'preparing' THEN 2 ELSE 3 END)
      > (CASE v_master WHEN 'pending' THEN 0 WHEN 'accepted' THEN 1 WHEN 'preparing' THEN 2 ELSE 3 END) THEN
    UPDATE public.orders SET order_status = v_target WHERE id = p_order_id;
  ELSIF v_action = 'reject' THEN
    -- partial rejection in a multi-store order
    PERFORM public.tez_notify(v_order.user_id, 'Part of Your Order Was Rejected',
      'One store could not fulfil its part of order #' || p_order_id || '. Reason: ' || v_reason,
      'order', p_order_id);
  END IF;

  SELECT order_status INTO v_new_status FROM public.orders WHERE id = p_order_id;
  IF v_action = 'ready' AND public.tez_norm_status(v_new_status) = 'waiting_for_rider' THEN
    IF EXISTS (SELECT 1 FROM public.rider_assignments WHERE orderid = p_order_id AND status = 'offered') THEN
      v_msg := 'Order marked ready. A delivery request was sent to the nearest rider.';
    ELSE
      v_msg := 'Order marked ready. No rider is free nearby yet — we will keep searching automatically.';
    END IF;
  ELSIF v_action = 'ready' AND public.tez_norm_status(v_new_status) <> 'ready_for_pickup' THEN
    v_msg := 'Your part is ready. Waiting for the other store(s) in this order.';
  END IF;

  RETURN jsonb_build_object('success', true, 'status', v_new_status, 'message', v_msg);
END;
$$;

-- 8.2 Customer: cancel before the vendor accepts
CREATE OR REPLACE FUNCTION public.customer_cancel_order(p_order_id BIGINT, p_reason TEXT DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_order public.orders%ROWTYPE;
BEGIN
  PERFORM set_config('tez.actor_role', 'customer', true);
  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR v_order.user_id NOT IN (SELECT public.tez_app_user_ids()) THEN
    RETURN jsonb_build_object('success', false, 'message', 'Order not found.');
  END IF;
  IF public.tez_norm_status(v_order.order_status) <> 'pending' THEN
    RETURN jsonb_build_object('success', false,
      'message', 'The vendor has already accepted this order, so it can no longer be cancelled in the app. Please contact support.');
  END IF;
  UPDATE public.orders
     SET cancellation_reason = COALESCE(NULLIF(btrim(p_reason), ''), 'Cancelled by customer'),
         order_status = 'cancelled'
   WHERE id = p_order_id;
  RETURN jsonb_build_object('success', true, 'message', 'Your order has been cancelled.');
END;
$$;

-- 8.3 Customer: instant rider request (no store involved; pickup = customer)
CREATE OR REPLACE FUNCTION public.customer_request_instant_rider(p_order_id BIGINT)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_order public.orders%ROWTYPE;
BEGIN
  PERFORM set_config('tez.actor_role', 'customer', true);
  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR v_order.user_id NOT IN (SELECT public.tez_app_user_ids()) THEN
    RETURN jsonb_build_object('success', false, 'message', 'Order not found.');
  END IF;
  IF v_order.vendor_id IS NOT NULL
     OR EXISTS (SELECT 1 FROM public.vendor_orders WHERE order_id = p_order_id) THEN
    RETURN jsonb_build_object('success', false, 'message', 'Store orders are dispatched when the store marks them ready.');
  END IF;
  IF public.tez_norm_status(v_order.order_status) <> 'pending' THEN
    RETURN jsonb_build_object('success', true, 'status', v_order.order_status, 'message', 'Request already in progress.');
  END IF;
  IF v_order.delivery_lat IS NULL OR v_order.delivery_lng IS NULL
     OR (v_order.delivery_lat = 0 AND v_order.delivery_lng = 0) THEN
    RETURN jsonb_build_object('success', false, 'message', 'Your location is required to find a rider.');
  END IF;

  UPDATE public.orders
     SET pickup_lat = delivery_lat, pickup_lng = delivery_lng, order_status = 'ready_for_pickup'
   WHERE id = p_order_id;

  RETURN jsonb_build_object('success', true,
    'offered', EXISTS (SELECT 1 FROM public.rider_assignments WHERE orderid = p_order_id AND status = 'offered'),
    'message', CASE WHEN EXISTS (SELECT 1 FROM public.rider_assignments WHERE orderid = p_order_id AND status = 'offered')
                    THEN 'Request sent to the nearest available rider.'
                    ELSE 'No rider is free nearby yet. We will keep searching automatically.' END);
END;
$$;

-- 8.4 Rider: online / offline
CREATE OR REPLACE FUNCTION public.rider_set_online(p_online BOOLEAN)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_rider BIGINT := public.tez_app_user_id('rider');
  v_rec RECORD;
BEGIN
  IF v_rider IS NULL THEN
    RETURN jsonb_build_object('success', false, 'message', 'Only rider accounts can go online.');
  END IF;
  PERFORM set_config('tez.actor_role', 'rider', true);
  PERFORM public.tez_ensure_rider_row(v_rider);

  UPDATE public.riders SET is_online = COALESCE(p_online, FALSE), last_seen_at = NOW()
   WHERE userid = v_rider;
  PERFORM public.tez_refresh_rider_availability(v_rider);

  IF NOT COALESCE(p_online, FALSE) THEN
    -- hand any pending request to the next rider
    FOR v_rec IN SELECT orderid FROM public.rider_assignments
                 WHERE riderid = v_rider AND status = 'offered' LOOP
      PERFORM 1 FROM public.orders WHERE id = v_rec.orderid FOR UPDATE;
      UPDATE public.rider_assignments
         SET status = 'cancelled', responded_at = NOW(), response_reason = 'Rider went offline'
       WHERE orderid = v_rec.orderid AND riderid = v_rider AND status = 'offered';
      PERFORM public.tez_assign_nearest_rider(v_rec.orderid);
    END LOOP;
  ELSE
    PERFORM public.tez_dispatch_waiting_orders(5);
  END IF;

  RETURN jsonb_build_object('success', true, 'is_online', COALESCE(p_online, FALSE));
END;
$$;

-- 8.5 Rider: live GPS (also feeds customer tracking)
CREATE OR REPLACE FUNCTION public.rider_update_location(
  p_lat DOUBLE PRECISION,
  p_lng DOUBLE PRECISION,
  p_accuracy DOUBLE PRECISION DEFAULT NULL,
  p_heading DOUBLE PRECISION DEFAULT NULL,
  p_speed DOUBLE PRECISION DEFAULT NULL,
  p_is_mocked BOOLEAN DEFAULT FALSE
) RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_rider BIGINT := public.tez_app_user_id('rider');
  v_active BIGINT;
  v_online BOOLEAN;
BEGIN
  IF v_rider IS NULL THEN
    RETURN jsonb_build_object('success', false, 'message', 'Only rider accounts can share delivery location.');
  END IF;
  IF p_lat IS NULL OR p_lng IS NULL OR p_lat NOT BETWEEN -90 AND 90 OR p_lng NOT BETWEEN -180 AND 180
     OR (p_lat = 0 AND p_lng = 0) THEN
    RETURN jsonb_build_object('success', false, 'message', 'Invalid GPS coordinates.');
  END IF;
  IF COALESCE(p_is_mocked, FALSE) THEN
    RETURN jsonb_build_object('success', false, 'message', 'Mock location detected. Disable fake GPS apps to receive orders.');
  END IF;

  PERFORM public.tez_ensure_rider_row(v_rider);
  UPDATE public.riders
     SET latitude = p_lat, longitude = p_lng,
         location_updated_at = NOW(), last_seen_at = NOW(),
         location_accuracy = p_accuracy, heading = p_heading, speed = p_speed
   WHERE userid = v_rider;
  -- (no RETURNING INTO: legacy data may hold more than one riders row per user)
  SELECT bool_or(COALESCE(is_online, FALSE)) INTO v_online FROM public.riders WHERE userid = v_rider;

  -- Latest position for live customer tracking (works with or without a
  -- unique index on gps_locations.rider_id).
  BEGIN
    UPDATE public.gps_locations
       SET latitude = p_lat, longitude = p_lng, updated_at = NOW()
     WHERE rider_id = v_rider::TEXT;
    IF NOT FOUND THEN
      INSERT INTO public.gps_locations (rider_id, latitude, longitude, updated_at)
      VALUES (v_rider::TEXT, p_lat, p_lng, NOW());
    END IF;
  EXCEPTION WHEN OTHERS THEN
    NULL;
  END;

  SELECT id INTO v_active FROM public.orders
  WHERE rider_id = v_rider
    AND public.tez_norm_status(order_status) IN ('rider_assigned', 'rider_at_vendor', 'picked_up', 'on_the_way')
  ORDER BY rider_assigned_at DESC NULLS LAST
  LIMIT 1;

  IF v_active IS NOT NULL THEN
    IF NOT EXISTS (SELECT 1 FROM public.rider_location_history
                   WHERE rider_id = v_rider AND recorded_at > NOW() - INTERVAL '10 seconds') THEN
      INSERT INTO public.rider_location_history (rider_id, order_id, latitude, longitude, accuracy, heading, speed)
      VALUES (v_rider, v_active, p_lat, p_lng, p_accuracy, p_heading, p_speed);
    END IF;
  ELSIF COALESCE(v_online, FALSE) THEN
    PERFORM public.tez_dispatch_waiting_orders(3);
  END IF;

  RETURN jsonb_build_object('success', true, 'active_order_id', v_active);
END;
$$;

-- 8.6 Rider: open delivery requests offered to me
CREATE OR REPLACE FUNCTION public.get_rider_offers()
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_rider BIGINT := public.tez_app_user_id('rider');
  v_rec RECORD;
BEGIN
  IF v_rider IS NULL THEN RETURN '[]'::JSONB; END IF;

  FOR v_rec IN SELECT DISTINCT orderid FROM public.rider_assignments
               WHERE riderid = v_rider AND status = 'offered' AND expires_at <= NOW() LOOP
    PERFORM public.tez_assign_nearest_rider(v_rec.orderid);
  END LOOP;

  RETURN COALESCE((
    SELECT jsonb_agg(jsonb_build_object(
      'assignment_id', ra.id,
      'order_id', o.id,
      'offered_at', ra.offered_at,
      'expires_at', ra.expires_at,
      'server_time', NOW(),
      'distance_km', ra.distance_km,
      'pickup_lat', o.pickup_lat,
      'pickup_lng', o.pickup_lng,
      'pickup_name', COALESCE(
        (SELECT COALESCE(NULLIF(btrim(vv.store_name), ''), NULLIF(btrim(u.business_name), ''), u.name)
           FROM public.users u LEFT JOIN public.vendors vv ON vv.user_id = u.id
          WHERE u.id = (SELECT p.vendor_user_id FROM public.tez_resolve_pickup(o.id) p)
          LIMIT 1), 'Customer pickup'),
      'pickup_address', (SELECT u.business_address FROM public.users u
                          WHERE u.id = (SELECT p.vendor_user_id FROM public.tez_resolve_pickup(o.id) p)),
      'dropoff_address', o.delivery_address,
      'dropoff_lat', o.delivery_lat,
      'dropoff_lng', o.delivery_lng,
      'trip_km', round(public.tez_haversine_km(o.pickup_lat, o.pickup_lng,
                   o.delivery_lat::DOUBLE PRECISION, o.delivery_lng::DOUBLE PRECISION)::NUMERIC, 2),
      'delivery_fee', COALESCE(NULLIF(o.fare, 0), o.delivery_fee, 0),
      'estimated_earning', round(COALESCE(NULLIF(o.fare, 0), o.delivery_fee, 0)
                                 * COALESCE(NULLIF(o.commission_rate_rider, 0), 90) / 100.0),
      'cash_to_collect', CASE WHEN lower(COALESCE(o.payment_method, 'cod')) = 'cod' THEN o.amount ELSE 0 END,
      'payment_method', o.payment_method,
      'delivery_speed', o.delivery_speed,
      'stores_count', (SELECT count(*) FROM public.vendor_orders vo
                        WHERE vo.order_id = o.id AND public.tez_norm_vendor_status(vo.status) <> 'cancelled'),
      'items_count', (SELECT COALESCE(sum(oi.quantity), 0) FROM public.order_items oi
                        JOIN public.vendor_orders vo ON vo.id = oi.vendor_order_id
                       WHERE vo.order_id = o.id)
    ) ORDER BY ra.offered_at)
    FROM public.rider_assignments ra
    JOIN public.orders o ON o.id = ra.orderid
    WHERE ra.riderid = v_rider AND ra.status = 'offered' AND ra.expires_at > NOW()
  ), '[]'::JSONB);
END;
$$;

-- 8.7 Rider: accept or decline a delivery request
CREATE OR REPLACE FUNCTION public.rider_respond_to_offer(
  p_assignment_id BIGINT,
  p_accept BOOLEAN,
  p_reason TEXT DEFAULT NULL
) RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_rider BIGINT := public.tez_app_user_id('rider');
  v_a RECORD;
  v_order public.orders%ROWTYPE;
  v_max_active INT := public.tez_setting_num('rider_max_active_orders', 1)::INT;
  v_load INT;
BEGIN
  IF v_rider IS NULL THEN
    RETURN jsonb_build_object('success', false, 'message', 'Only rider accounts can respond to delivery requests.');
  END IF;
  PERFORM set_config('tez.actor_role', 'rider', true);

  SELECT orderid, riderid INTO v_a FROM public.rider_assignments WHERE id = p_assignment_id;
  IF NOT FOUND OR v_a.riderid IS DISTINCT FROM v_rider THEN
    RETURN jsonb_build_object('success', false, 'message', 'Delivery request not found.');
  END IF;

  -- Lock order first, then the assignment (same order as the dispatcher).
  SELECT * INTO v_order FROM public.orders WHERE id = v_a.orderid FOR UPDATE;
  SELECT * INTO v_a FROM public.rider_assignments WHERE id = p_assignment_id FOR UPDATE;

  IF v_a.status <> 'offered' THEN
    RETURN jsonb_build_object('success', false, 'message', 'This delivery request is no longer available.');
  END IF;

  IF v_a.expires_at <= NOW() THEN
    PERFORM public.tez_assign_nearest_rider(v_order.id); -- expires it and re-offers
    RETURN jsonb_build_object('success', false, 'message', 'This delivery request has expired.');
  END IF;

  IF NOT COALESCE(p_accept, FALSE) THEN
    UPDATE public.rider_assignments
       SET status = 'rejected', responded_at = NOW(),
           response_reason = COALESCE(NULLIF(btrim(p_reason), ''), 'Declined by rider')
     WHERE id = p_assignment_id;
    PERFORM public.tez_assign_nearest_rider(v_order.id);
    RETURN jsonb_build_object('success', true, 'accepted', false,
      'message', 'Request declined. It will be offered to another rider.');
  END IF;

  IF v_order.rider_id IS NOT NULL
     OR public.tez_norm_status(v_order.order_status) NOT IN ('waiting_for_rider', 'ready_for_pickup') THEN
    UPDATE public.rider_assignments
       SET status = 'cancelled', responded_at = NOW(), response_reason = 'Order no longer available'
     WHERE id = p_assignment_id;
    RETURN jsonb_build_object('success', false, 'message', 'This order is no longer awaiting a rider.');
  END IF;

  SELECT count(*) INTO v_load FROM public.orders
  WHERE rider_id = v_rider
    AND public.tez_norm_status(order_status) IN ('rider_assigned', 'rider_at_vendor', 'picked_up', 'on_the_way');
  IF v_load >= v_max_active THEN
    RETURN jsonb_build_object('success', false, 'message', 'Complete your current delivery before accepting another.');
  END IF;

  UPDATE public.rider_assignments
     SET status = 'accepted', responded_at = NOW()
   WHERE id = p_assignment_id;

  UPDATE public.orders
     SET rider_id = v_rider, order_status = 'rider_assigned'
   WHERE id = v_order.id;

  UPDATE public.riders SET is_available = FALSE, isavailable = FALSE WHERE userid = v_rider;

  PERFORM public.tez_issue_delivery_otp(v_order.id, FALSE);

  RETURN jsonb_build_object('success', true, 'accepted', true, 'order_id', v_order.id,
    'message', 'Delivery accepted. Head to the pickup location.');
END;
$$;

-- 8.8 Rider: arrived at store / picked up
CREATE OR REPLACE FUNCTION public.rider_update_delivery_stage(p_order_id BIGINT, p_stage TEXT)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_rider BIGINT := public.tez_app_user_id('rider');
  v_order public.orders%ROWTYPE;
  v_status TEXT;
  v_stage TEXT := lower(btrim(COALESCE(p_stage, '')));
  v_radius DOUBLE PRECISION := public.tez_setting_num('pickup_arrival_radius_km', 1);
  v_r RECORD;
  v_dist DOUBLE PRECISION;
BEGIN
  IF v_rider IS NULL THEN
    RETURN jsonb_build_object('success', false, 'message', 'Only rider accounts can update deliveries.');
  END IF;
  PERFORM set_config('tez.actor_role', 'rider', true);

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR v_order.rider_id IS DISTINCT FROM v_rider THEN
    RETURN jsonb_build_object('success', false, 'message', 'You are not assigned to this order.');
  END IF;
  v_status := public.tez_norm_status(v_order.order_status);

  IF v_stage = 'arrived_at_vendor' THEN
    IF v_status <> 'rider_assigned' THEN
      RETURN jsonb_build_object('success', false, 'message', 'This order is not waiting for you at the pickup.');
    END IF;
    IF v_radius > 0 AND v_order.pickup_lat IS NOT NULL THEN
      SELECT latitude::DOUBLE PRECISION AS lat, longitude::DOUBLE PRECISION AS lng, location_updated_at
        INTO v_r FROM public.riders WHERE userid = v_rider
       ORDER BY location_updated_at DESC NULLS LAST LIMIT 1;
      IF v_r.lat IS NOT NULL AND v_r.location_updated_at > NOW() - INTERVAL '5 minutes' THEN
        v_dist := public.tez_haversine_km(v_r.lat, v_r.lng, v_order.pickup_lat, v_order.pickup_lng);
        IF v_dist > v_radius THEN
          RETURN jsonb_build_object('success', false,
            'message', 'You appear to be ' || round(v_dist::NUMERIC, 1) ||
                       ' km from the pickup location. Move closer and try again.');
        END IF;
      END IF;
    END IF;
    UPDATE public.orders SET order_status = 'rider_at_vendor' WHERE id = p_order_id;
    RETURN jsonb_build_object('success', true, 'status', 'rider_at_vendor',
      'message', 'Store notified that you have arrived.');

  ELSIF v_stage = 'picked_up' THEN
    IF v_status NOT IN ('rider_assigned', 'rider_at_vendor') THEN
      RETURN jsonb_build_object('success', false, 'message', 'This order cannot be picked up in its current state.');
    END IF;
    UPDATE public.orders SET order_status = 'picked_up' WHERE id = p_order_id;
    UPDATE public.vendor_orders SET picked_up_at = NOW()
     WHERE order_id = p_order_id AND public.tez_norm_vendor_status(status) <> 'cancelled';
    UPDATE public.orders SET order_status = 'on_the_way' WHERE id = p_order_id;
    RETURN jsonb_build_object('success', true, 'status', 'on_the_way',
      'message', 'Pickup confirmed. Deliver to the customer and collect their OTP.');
  END IF;

  RETURN jsonb_build_object('success', false, 'message', 'Unknown stage: ' || COALESCE(p_stage, ''));
END;
$$;

-- 8.9 Rider: give up an accepted delivery before pickup (auto-reassigns)
CREATE OR REPLACE FUNCTION public.rider_cancel_assignment(p_order_id BIGINT, p_reason TEXT DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_rider BIGINT := public.tez_app_user_id('rider');
  v_order public.orders%ROWTYPE;
BEGIN
  IF v_rider IS NULL THEN
    RETURN jsonb_build_object('success', false, 'message', 'Only rider accounts can do this.');
  END IF;
  PERFORM set_config('tez.actor_role', 'rider', true);

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR v_order.rider_id IS DISTINCT FROM v_rider THEN
    RETURN jsonb_build_object('success', false, 'message', 'You are not assigned to this order.');
  END IF;
  IF public.tez_norm_status(v_order.order_status) NOT IN ('rider_assigned', 'rider_at_vendor') THEN
    RETURN jsonb_build_object('success', false,
      'message', 'Orders that are already picked up cannot be dropped. Report a delivery issue instead.');
  END IF;

  UPDATE public.rider_assignments
     SET status = 'cancelled', responded_at = NOW(),
         response_reason = COALESCE(NULLIF(btrim(p_reason), ''), 'Cancelled by rider')
   WHERE orderid = p_order_id AND riderid = v_rider AND status = 'accepted';

  UPDATE public.orders SET rider_id = NULL, order_status = 'waiting_for_rider' WHERE id = p_order_id;
  PERFORM public.tez_refresh_rider_availability(v_rider);
  PERFORM public.tez_assign_nearest_rider(p_order_id);

  RETURN jsonb_build_object('success', true, 'message', 'Assignment released. The order is being reassigned.');
END;
$$;

-- 8.10 Any party: retry assignment / expire stale offers for one order
CREATE OR REPLACE FUNCTION public.refresh_order_assignment(p_order_id BIGINT)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_last TIMESTAMPTZ;
BEGIN
  IF NOT public.tez_can_view_order(p_order_id) THEN
    RETURN jsonb_build_object('success', false, 'message', 'Order not found.');
  END IF;
  SELECT last_assignment_attempt_at INTO v_last FROM public.orders WHERE id = p_order_id;
  IF v_last IS NOT NULL AND v_last > NOW() - INTERVAL '5 seconds'
     AND NOT EXISTS (SELECT 1 FROM public.rider_assignments
                     WHERE orderid = p_order_id AND status = 'offered' AND expires_at <= NOW()) THEN
    RETURN jsonb_build_object('success', true, 'throttled', true);
  END IF;
  RETURN public.tez_assign_nearest_rider(p_order_id);
END;
$$;

-- 8.11 Live tracking payload (customer, vendor, assigned rider, admin)
CREATE OR REPLACE FUNCTION public.get_order_tracking(p_order_id BIGINT)
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_order public.orders%ROWTYPE;
  v_admin BOOLEAN := public.tez_is_admin();
  v_is_customer BOOLEAN;
  v_is_rider BOOLEAN;
  v_vendor_only BOOLEAN;
  v_rider JSONB;
  v_vendors JSONB;
  v_customer JSONB;
  v_history JSONB;
  v_offer JSONB;
BEGIN
  IF NOT public.tez_can_view_order(p_order_id) THEN
    RETURN jsonb_build_object('success', false, 'message', 'Order not found.');
  END IF;
  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id;

  v_is_customer := v_order.user_id IN (SELECT public.tez_app_user_ids());
  v_is_rider := v_order.rider_id IN (SELECT public.tez_app_user_ids());
  v_vendor_only := NOT v_admin AND NOT v_is_customer AND NOT v_is_rider;

  IF v_order.rider_id IS NOT NULL THEN
    SELECT jsonb_build_object(
      'id', u.id, 'name', u.name, 'phone', u.phone, 'profile_image', u.profile_image,
      'latitude', r.latitude, 'longitude', r.longitude,
      'location_updated_at', r.location_updated_at, 'heading', r.heading, 'speed', r.speed,
      'rating', (SELECT round(avg(rv.rating)::NUMERIC, 1) FROM public.reviews rv
                   JOIN public.orders o2 ON o2.id::TEXT = rv.order_id::TEXT
                  WHERE o2.rider_id = u.id),
      'deliveries', (SELECT count(*) FROM public.orders o3
                      WHERE o3.rider_id = u.id AND o3.order_status = 'delivered'))
      INTO v_rider
      FROM public.users u
      LEFT JOIN LATERAL (
        SELECT * FROM public.riders rr WHERE rr.userid = u.id
        ORDER BY rr.location_updated_at DESC NULLS LAST LIMIT 1) r ON TRUE
     WHERE u.id = v_order.rider_id;
  END IF;

  SELECT COALESCE(jsonb_agg(jsonb_build_object(
      'vendor_order_id', vo.id,
      'vendor_id', vo.vendor_id,
      'status', vo.status,
      'sub_total', vo.sub_total,
      'rejection_reason', vo.rejection_reason,
      'name', COALESCE(NULLIF(btrim(v.store_name), ''), NULLIF(btrim(u.business_name), ''), u.name, 'Store'),
      'phone', u.phone,
      'address', COALESCE(NULLIF(btrim(u.business_address), ''), s.address),
      'latitude', COALESCE(v.latitude, s.latitude),
      'longitude', COALESCE(v.longitude, s.longitude),
      'items', (SELECT COALESCE(jsonb_agg(jsonb_build_object(
                    'name', COALESCE(p.name, 'Item'),
                    'quantity', oi.quantity,
                    'price', oi.price_at_time)), '[]'::JSONB)
                  FROM public.order_items oi
                  LEFT JOIN public.products p ON p.id = oi.product_id
                 WHERE oi.vendor_order_id = vo.id)
    ) ORDER BY vo.id), '[]'::JSONB)
    INTO v_vendors
    FROM public.vendor_orders vo
    LEFT JOIN public.users u ON u.id = vo.vendor_id
    LEFT JOIN LATERAL (SELECT * FROM public.vendors vv WHERE vv.user_id = vo.vendor_id ORDER BY vv.id LIMIT 1) v ON TRUE
    LEFT JOIN LATERAL (SELECT * FROM public.stores ss WHERE ss.vendor_id = vo.vendor_id ORDER BY ss.id LIMIT 1) s ON TRUE
   WHERE vo.order_id = p_order_id
     AND (NOT v_vendor_only OR vo.vendor_id IN (SELECT public.tez_app_user_ids()));

  SELECT jsonb_build_object('id', u.id, 'name', COALESCE(v_order.recipient_name, u.name),
                            'phone', COALESCE(v_order.recipient_phone, u.phone))
    INTO v_customer FROM public.users u WHERE u.id = v_order.user_id;

  SELECT COALESCE(jsonb_agg(jsonb_build_object(
      'from_status', h.from_status, 'to_status', h.to_status,
      'actor_role', h.actor_role, 'note', h.note, 'created_at', h.created_at)
      ORDER BY h.created_at, h.id), '[]'::JSONB)
    INTO v_history FROM public.order_status_history h WHERE h.order_id = p_order_id;

  SELECT jsonb_build_object('offered_at', ra.offered_at, 'expires_at', ra.expires_at,
                            'distance_km', ra.distance_km)
    INTO v_offer FROM public.rider_assignments ra
   WHERE ra.orderid = p_order_id AND ra.status = 'offered'
   LIMIT 1;

  RETURN jsonb_build_object(
    'success', true,
    'server_time', NOW(),
    'order', to_jsonb(v_order) - 'delivery_otp',
    'rider', v_rider,
    'vendors', v_vendors,
    'customer', v_customer,
    'history', v_history,
    'active_offer', v_offer,
    'viewer', CASE WHEN v_admin THEN 'admin' WHEN v_is_customer THEN 'customer'
                   WHEN v_is_rider THEN 'rider' ELSE 'vendor' END
  );
END;
$$;

-- 8.12 Delivery OTP verification (replaces the 10-argument version).
-- Now also verifies the CALLER is the assigned rider and that pickup happened.
CREATE OR REPLACE FUNCTION public.verify_order_delivery_otp(
  p_order_id BIGINT,
  p_entered_otp TEXT,
  p_rider_id BIGINT,
  p_image_url TEXT,
  p_lat DOUBLE PRECISION,
  p_lng DOUBLE PRECISION,
  p_location TEXT,
  p_captured_at TIMESTAMP WITH TIME ZONE,
  p_accuracy DOUBLE PRECISION DEFAULT 0,
  p_is_mocked BOOLEAN DEFAULT FALSE
) RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
DECLARE
  v_order public.orders%ROWTYPE;
  v_otp RECORD;
  v_hash TEXT;
  v_verified_at TIMESTAMPTZ := NOW();
  v_caller BIGINT := public.tez_app_user_id('rider');
BEGIN
  PERFORM set_config('tez.actor_role', 'rider', true);

  IF NOT public.tez_is_admin() AND (v_caller IS NULL OR v_caller IS DISTINCT FROM p_rider_id) THEN
    RETURN jsonb_build_object('success', false, 'message', 'You are not the rider assigned to this order.');
  END IF;
  IF COALESCE(btrim(p_image_url), '') = '' THEN
    RETURN jsonb_build_object('success', false, 'message', 'Live camera delivery photo proof is required.');
  END IF;
  IF p_lat IS NULL OR p_lng IS NULL OR (p_lat = 0 AND p_lng = 0) THEN
    RETURN jsonb_build_object('success', false, 'message', 'Actual device GPS location is required.');
  END IF;
  IF p_captured_at IS NULL THEN
    RETURN jsonb_build_object('success', false, 'message', 'Photo capture timestamp is required.');
  END IF;
  IF p_captured_at < (NOW() - INTERVAL '30 minutes') THEN
    RETURN jsonb_build_object('success', false, 'message', 'Photo is older than 30 minutes. Please capture a fresh photo.');
  END IF;
  IF COALESCE(p_is_mocked, FALSE) THEN
    RETURN jsonb_build_object('success', false, 'message', 'Mock / fake GPS detected. Disable mock locations.');
  END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'message', 'Order not found.');
  END IF;
  IF v_order.rider_id IS DISTINCT FROM p_rider_id THEN
    RETURN jsonb_build_object('success', false, 'message', 'This rider is not assigned to the order.');
  END IF;
  IF public.tez_norm_status(v_order.order_status) = 'delivered' THEN
    RETURN jsonb_build_object('success', false, 'message', 'Order has already been delivered.');
  END IF;
  IF public.tez_norm_status(v_order.order_status) NOT IN ('picked_up', 'on_the_way') THEN
    RETURN jsonb_build_object('success', false, 'message', 'Confirm pickup from the store before completing delivery.');
  END IF;

  SELECT * INTO v_otp FROM public.delivery_otps WHERE order_id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'message', 'Delivery OTP has not been generated for this order.');
  END IF;
  IF v_otp.used_at IS NOT NULL THEN
    RETURN jsonb_build_object('success', false, 'message', 'Delivery OTP has already been used.');
  END IF;
  IF v_otp.expires_at <= NOW() THEN
    RETURN jsonb_build_object('success', false, 'message', 'Delivery OTP has expired. Please tap Resend OTP.');
  END IF;
  IF v_otp.attempts >= v_otp.max_attempts THEN
    RETURN jsonb_build_object('success', false, 'message', 'Maximum OTP attempts reached. Please request a new OTP.');
  END IF;

  v_hash := encode(digest(btrim(COALESCE(p_entered_otp, '')), 'sha256'), 'hex');
  IF v_hash <> v_otp.otp_hash THEN
    UPDATE public.delivery_otps SET attempts = attempts + 1 WHERE order_id = p_order_id;
    RETURN jsonb_build_object('success', false,
      'message', 'Incorrect OTP. ' || GREATEST(v_otp.max_attempts - v_otp.attempts - 1, 0)::TEXT || ' attempts remaining.',
      'attempts_remaining', GREATEST(v_otp.max_attempts - v_otp.attempts - 1, 0));
  END IF;

  INSERT INTO public.delivery_proof (
    order_id, rider_id, customer_id, image_url, latitude, longitude,
    accuracy, is_mocked, location, captured_at, verified_at, otp_verified
  ) VALUES (
    p_order_id, p_rider_id, v_order.user_id, p_image_url, p_lat, p_lng,
    COALESCE(p_accuracy, 0), COALESCE(p_is_mocked, FALSE),
    COALESCE(NULLIF(p_location, ''), 'Customer Verified Doorstep'),
    p_captured_at, v_verified_at, TRUE
  );

  UPDATE public.orders
     SET order_status = 'delivered',
         otp_verified_at = v_verified_at,
         delivery_proof_url = p_image_url,
         delivery_proof_lat = p_lat,
         delivery_proof_lng = p_lng,
         delivery_proof_timestamp = p_captured_at,
         delivery_proof_accuracy = p_accuracy,
         delivery_is_mocked = COALESCE(p_is_mocked, FALSE)
   WHERE id = p_order_id;

  UPDATE public.delivery_otps SET used_at = v_verified_at, attempts = attempts + 1 WHERE order_id = p_order_id;

  UPDATE public.rider_assignments SET status = 'completed', responded_at = COALESCE(responded_at, NOW())
   WHERE orderid = p_order_id AND riderid = p_rider_id AND status = 'accepted';

  PERFORM public.tez_refresh_rider_availability(p_rider_id);

  RETURN jsonb_build_object('success', true,
    'message', 'Delivery verified and completed successfully.', 'verified_at', v_verified_at);
END;
$$;

-- The older 8-argument overload skipped the caller check; remove that bypass.
DROP FUNCTION IF EXISTS public.verify_order_delivery_otp(
  BIGINT, TEXT, BIGINT, TEXT, DOUBLE PRECISION, DOUBLE PRECISION, TEXT, TIMESTAMP WITH TIME ZONE);

-- 8.13 Resend OTP (assigned rider or the customer; 60 s rate limit)
CREATE OR REPLACE FUNCTION public.resend_delivery_otp(p_order_id BIGINT, p_user_id BIGINT)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
DECLARE
  v_order public.orders%ROWTYPE;
  v_otp RECORD;
BEGIN
  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR NOT (
       v_order.rider_id IN (SELECT public.tez_app_user_ids())
       OR v_order.user_id IN (SELECT public.tez_app_user_ids())
       OR public.tez_is_admin()) THEN
    RETURN jsonb_build_object('success', false, 'message', 'Order not found.');
  END IF;
  IF public.tez_norm_status(v_order.order_status) NOT IN ('rider_assigned', 'rider_at_vendor', 'picked_up', 'on_the_way') THEN
    RETURN jsonb_build_object('success', false, 'message', 'No active delivery for this order.');
  END IF;

  SELECT * INTO v_otp FROM public.delivery_otps WHERE order_id = p_order_id;
  IF FOUND AND v_otp.used_at IS NOT NULL THEN
    RETURN jsonb_build_object('success', false, 'message', 'This order has already been delivered.');
  END IF;
  IF FOUND AND v_otp.last_resend_at IS NOT NULL AND v_otp.last_resend_at > NOW() - INTERVAL '60 seconds' THEN
    RETURN jsonb_build_object('success', false,
      'message', 'Please wait ' ||
        CEIL(EXTRACT(EPOCH FROM (v_otp.last_resend_at + INTERVAL '60 seconds' - NOW())))::INT ||
        's before requesting a new OTP.');
  END IF;

  PERFORM public.tez_issue_delivery_otp(p_order_id, TRUE);
  RETURN jsonb_build_object('success', true, 'message', 'A new OTP was sent to the customer.');
END;
$$;

-- 8.14 Delivery exception (now checks the caller is the assigned rider)
CREATE OR REPLACE FUNCTION public.report_delivery_exception(
  p_order_id BIGINT,
  p_rider_id BIGINT,
  p_reason TEXT,
  p_image_url TEXT,
  p_lat DOUBLE PRECISION,
  p_lng DOUBLE PRECISION,
  p_notes TEXT DEFAULT ''
) RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_order public.orders%ROWTYPE;
  v_caller BIGINT := public.tez_app_user_id('rider');
BEGIN
  PERFORM set_config('tez.actor_role', 'rider', true);
  IF NOT public.tez_is_admin() AND (v_caller IS NULL OR v_caller IS DISTINCT FROM p_rider_id) THEN
    RETURN jsonb_build_object('success', false, 'message', 'You are not the rider assigned to this order.');
  END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'message', 'Order not found.');
  END IF;
  IF v_order.rider_id IS DISTINCT FROM p_rider_id THEN
    RETURN jsonb_build_object('success', false, 'message', 'This rider is not assigned to the order.');
  END IF;
  IF public.tez_norm_status(v_order.order_status) NOT IN ('picked_up', 'on_the_way') THEN
    RETURN jsonb_build_object('success', false, 'message', 'Delivery issues can be reported after pickup.');
  END IF;

  INSERT INTO public.delivery_proof (
    order_id, rider_id, customer_id, image_url, latitude, longitude,
    location, captured_at, verified_at, otp_verified, is_exception, exception_reason
  ) VALUES (
    p_order_id, p_rider_id, v_order.user_id, COALESCE(p_image_url, ''), p_lat, p_lng,
    COALESCE(NULLIF(p_notes, ''), 'Exception at customer location'),
    NOW(), NOW(), FALSE, TRUE, p_reason
  );

  UPDATE public.orders
     SET delivery_exception_reason = p_reason,
         delivery_proof_url = p_image_url,
         delivery_proof_lat = p_lat,
         delivery_proof_lng = p_lng,
         delivery_proof_timestamp = NOW(),
         order_status = 'delivery_exception'
   WHERE id = p_order_id;

  BEGIN
    INSERT INTO public.disputes (type, "by", status)
    VALUES ('Delivery Exception: ' || p_reason || ' (Order #' || p_order_id || ')',
            'Rider ID ' || p_rider_id, 'Pending Admin Review');
  EXCEPTION WHEN OTHERS THEN NULL;
  END;

  RETURN jsonb_build_object('success', true, 'message', 'Delivery exception submitted for admin review.');
END;
$$;

-- 8.15 Legacy RPC kept for old app builds: now only accepts an order that was
-- actually offered to the calling rider (no more self-assignment).
CREATE OR REPLACE FUNCTION public.accept_order_for_delivery(p_order_id BIGINT, p_rider_id BIGINT)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_assignment BIGINT;
BEGIN
  SELECT id INTO v_assignment FROM public.rider_assignments
  WHERE orderid = p_order_id AND status = 'offered'
    AND riderid IN (SELECT public.tez_app_user_ids())
  LIMIT 1;
  IF v_assignment IS NULL THEN
    RETURN jsonb_build_object('success', false,
      'message', 'This order has not been offered to you. Orders are assigned automatically to the nearest rider.');
  END IF;
  RETURN public.rider_respond_to_offer(v_assignment, TRUE, NULL);
END;
$$;

-- ------------------------------------------------------------------------------
-- 9. ROW LEVEL SECURITY
-- ------------------------------------------------------------------------------
-- Permissive policies grant access; RESTRICTIVE policies make sure any older,
-- broader policy can no longer widen access. Existing policies are not dropped.

-- orders ------------------------------------------------------------------------
ALTER TABLE public.orders ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS tez_orders_select ON public.orders;
CREATE POLICY tez_orders_select ON public.orders FOR SELECT TO authenticated
  USING (user_id IN (SELECT public.tez_app_user_ids())
         OR rider_id IN (SELECT public.tez_app_user_ids())
         OR public.tez_is_admin()
         OR public.tez_is_order_vendor(id)
         OR public.tez_has_open_offer(id));

DROP POLICY IF EXISTS tez_orders_insert ON public.orders;
CREATE POLICY tez_orders_insert ON public.orders FOR INSERT TO authenticated
  WITH CHECK (user_id IN (SELECT public.tez_app_user_ids()) OR public.tez_is_admin());

DROP POLICY IF EXISTS tez_orders_update ON public.orders;
CREATE POLICY tez_orders_update ON public.orders FOR UPDATE TO authenticated
  USING (user_id IN (SELECT public.tez_app_user_ids())
         OR public.tez_is_order_vendor(id)
         OR public.tez_is_admin())
  WITH CHECK (user_id IN (SELECT public.tez_app_user_ids())
              OR public.tez_is_order_vendor(id)
              OR public.tez_is_admin());

DROP POLICY IF EXISTS tez_orders_delete ON public.orders;
CREATE POLICY tez_orders_delete ON public.orders FOR DELETE TO authenticated
  USING (public.tez_is_admin());

DROP POLICY IF EXISTS tez_orders_guard_select ON public.orders;
CREATE POLICY tez_orders_guard_select ON public.orders AS RESTRICTIVE FOR SELECT TO authenticated
  USING (user_id IN (SELECT public.tez_app_user_ids())
         OR rider_id IN (SELECT public.tez_app_user_ids())
         OR public.tez_is_admin()
         OR public.tez_is_order_vendor(id)
         OR public.tez_has_open_offer(id));

DROP POLICY IF EXISTS tez_orders_guard_insert ON public.orders;
CREATE POLICY tez_orders_guard_insert ON public.orders AS RESTRICTIVE FOR INSERT TO authenticated
  WITH CHECK (user_id IN (SELECT public.tez_app_user_ids()) OR public.tez_is_admin());

DROP POLICY IF EXISTS tez_orders_guard_update ON public.orders;
CREATE POLICY tez_orders_guard_update ON public.orders AS RESTRICTIVE FOR UPDATE TO authenticated
  USING (user_id IN (SELECT public.tez_app_user_ids())
         OR public.tez_is_order_vendor(id)
         OR public.tez_is_admin());

DROP POLICY IF EXISTS tez_orders_guard_delete ON public.orders;
CREATE POLICY tez_orders_guard_delete ON public.orders AS RESTRICTIVE FOR DELETE TO authenticated
  USING (public.tez_is_admin());

DROP POLICY IF EXISTS tez_orders_guard_anon ON public.orders;
CREATE POLICY tez_orders_guard_anon ON public.orders AS RESTRICTIVE FOR ALL TO anon
  USING (FALSE) WITH CHECK (FALSE);

-- vendor_orders -----------------------------------------------------------------
ALTER TABLE public.vendor_orders ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS tez_vendor_orders_select ON public.vendor_orders;
CREATE POLICY tez_vendor_orders_select ON public.vendor_orders FOR SELECT TO authenticated
  USING (vendor_id IN (SELECT public.tez_app_user_ids())
         OR public.tez_is_admin()
         OR public.tez_can_view_order(order_id));

DROP POLICY IF EXISTS tez_vendor_orders_insert ON public.vendor_orders;
CREATE POLICY tez_vendor_orders_insert ON public.vendor_orders FOR INSERT TO authenticated
  WITH CHECK (public.tez_is_admin() OR EXISTS (
    SELECT 1 FROM public.orders o
    WHERE o.id = order_id AND o.user_id IN (SELECT public.tez_app_user_ids())));

DROP POLICY IF EXISTS tez_vendor_orders_update ON public.vendor_orders;
CREATE POLICY tez_vendor_orders_update ON public.vendor_orders FOR UPDATE TO authenticated
  USING (vendor_id IN (SELECT public.tez_app_user_ids()) OR public.tez_is_admin())
  WITH CHECK (vendor_id IN (SELECT public.tez_app_user_ids()) OR public.tez_is_admin());

DROP POLICY IF EXISTS tez_vendor_orders_guard_select ON public.vendor_orders;
CREATE POLICY tez_vendor_orders_guard_select ON public.vendor_orders AS RESTRICTIVE FOR SELECT TO authenticated
  USING (vendor_id IN (SELECT public.tez_app_user_ids())
         OR public.tez_is_admin()
         OR public.tez_can_view_order(order_id));

DROP POLICY IF EXISTS tez_vendor_orders_guard_update ON public.vendor_orders;
CREATE POLICY tez_vendor_orders_guard_update ON public.vendor_orders AS RESTRICTIVE FOR UPDATE TO authenticated
  USING (vendor_id IN (SELECT public.tez_app_user_ids()) OR public.tez_is_admin());

DROP POLICY IF EXISTS tez_vendor_orders_guard_delete ON public.vendor_orders;
CREATE POLICY tez_vendor_orders_guard_delete ON public.vendor_orders AS RESTRICTIVE FOR DELETE TO authenticated
  USING (public.tez_is_admin());

DROP POLICY IF EXISTS tez_vendor_orders_guard_anon ON public.vendor_orders;
CREATE POLICY tez_vendor_orders_guard_anon ON public.vendor_orders AS RESTRICTIVE FOR ALL TO anon
  USING (FALSE) WITH CHECK (FALSE);

-- rider_assignments: read own offers/history; all writes go through RPCs ----------
ALTER TABLE public.rider_assignments ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS tez_rider_assignments_select ON public.rider_assignments;
CREATE POLICY tez_rider_assignments_select ON public.rider_assignments FOR SELECT TO authenticated
  USING (riderid IN (SELECT public.tez_app_user_ids()) OR public.tez_is_admin());

DROP POLICY IF EXISTS tez_rider_assignments_admin_write ON public.rider_assignments;
CREATE POLICY tez_rider_assignments_admin_write ON public.rider_assignments FOR ALL TO authenticated
  USING (public.tez_is_admin()) WITH CHECK (public.tez_is_admin());

DROP POLICY IF EXISTS tez_rider_assignments_guard_select ON public.rider_assignments;
CREATE POLICY tez_rider_assignments_guard_select ON public.rider_assignments AS RESTRICTIVE FOR SELECT TO authenticated
  USING (riderid IN (SELECT public.tez_app_user_ids()) OR public.tez_is_admin());

DROP POLICY IF EXISTS tez_rider_assignments_guard_insert ON public.rider_assignments;
CREATE POLICY tez_rider_assignments_guard_insert ON public.rider_assignments AS RESTRICTIVE FOR INSERT TO authenticated
  WITH CHECK (public.tez_is_admin());

DROP POLICY IF EXISTS tez_rider_assignments_guard_update ON public.rider_assignments;
CREATE POLICY tez_rider_assignments_guard_update ON public.rider_assignments AS RESTRICTIVE FOR UPDATE TO authenticated
  USING (public.tez_is_admin());

DROP POLICY IF EXISTS tez_rider_assignments_guard_delete ON public.rider_assignments;
CREATE POLICY tez_rider_assignments_guard_delete ON public.rider_assignments AS RESTRICTIVE FOR DELETE TO authenticated
  USING (public.tez_is_admin());

DROP POLICY IF EXISTS tez_rider_assignments_guard_anon ON public.rider_assignments;
CREATE POLICY tez_rider_assignments_guard_anon ON public.rider_assignments AS RESTRICTIVE FOR ALL TO anon
  USING (FALSE) WITH CHECK (FALSE);

-- order_status_history: read-only for parties of the order ------------------------
ALTER TABLE public.order_status_history ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS tez_order_status_history_select ON public.order_status_history;
CREATE POLICY tez_order_status_history_select ON public.order_status_history FOR SELECT TO authenticated
  USING (public.tez_can_view_order(order_id));

-- rider_location_history: rider, the customer of that order, admin ---------------
ALTER TABLE public.rider_location_history ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS tez_rider_location_history_select ON public.rider_location_history;
CREATE POLICY tez_rider_location_history_select ON public.rider_location_history FOR SELECT TO authenticated
  USING (rider_id IN (SELECT public.tez_app_user_ids())
         OR public.tez_is_admin()
         OR (order_id IS NOT NULL AND public.tez_can_view_order(order_id)));

-- gps_locations: keep existing reads; writes only through rider_update_location --
DROP POLICY IF EXISTS tez_gps_locations_guard_insert ON public.gps_locations;
DROP POLICY IF EXISTS tez_gps_locations_guard_update ON public.gps_locations;
DROP POLICY IF EXISTS tez_gps_locations_guard_delete ON public.gps_locations;
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
             WHERE n.nspname = 'public' AND c.relname = 'gps_locations' AND c.relrowsecurity) THEN
    CREATE POLICY tez_gps_locations_guard_insert ON public.gps_locations AS RESTRICTIVE
      FOR INSERT TO authenticated WITH CHECK (public.tez_is_admin());
    CREATE POLICY tez_gps_locations_guard_update ON public.gps_locations AS RESTRICTIVE
      FOR UPDATE TO authenticated USING (public.tez_is_admin());
    CREATE POLICY tez_gps_locations_guard_delete ON public.gps_locations AS RESTRICTIVE
      FOR DELETE TO authenticated USING (public.tez_is_admin());
  ELSE
    RAISE NOTICE 'gps_locations has RLS disabled; left unchanged so existing map reads keep working.';
  END IF;
END $$;

-- ------------------------------------------------------------------------------
-- 10. GRANTS
-- ------------------------------------------------------------------------------
GRANT SELECT ON public.order_status_history TO authenticated;
GRANT SELECT ON public.rider_location_history TO authenticated;

-- Internal workflow functions: never callable directly from the app.
DO $$
DECLARE
  f TEXT;
BEGIN
  FOREACH f IN ARRAY ARRAY[
    'public.tez_assign_nearest_rider(bigint)',
    'public.tez_expire_stale_offers()',
    'public.tez_dispatch_waiting_orders(integer)',
    'public.tez_issue_delivery_otp(bigint, boolean)',
    'public.tez_notify(bigint, text, text, text, bigint)',
    'public.tez_notify_admins(text, text, bigint)',
    'public.tez_ensure_rider_row(bigint)',
    'public.tez_refresh_rider_availability(bigint)',
    'public.tez_resolve_pickup(bigint)',
    'public.tez_order_vendor_ids(bigint, boolean)',
    'public.tez_rider_is_busy(bigint)',
    'public.tez_orders_workflow_after()',
    'public.tez_vendor_orders_after_insert()'
  ] LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, authenticated', f);
  END LOOP;
END $$;

-- Helpers used inside RLS policies must stay executable by signed-in users.
GRANT EXECUTE ON FUNCTION public.tez_app_user_ids() TO authenticated;
GRANT EXECUTE ON FUNCTION public.tez_app_user_id(TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.tez_is_admin() TO authenticated;
GRANT EXECUTE ON FUNCTION public.tez_is_order_vendor(BIGINT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.tez_has_open_offer(BIGINT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.tez_can_view_order(BIGINT) TO authenticated;

-- Client RPCs (each validates its caller).
DO $$
DECLARE
  f TEXT;
BEGIN
  FOREACH f IN ARRAY ARRAY[
    'public.vendor_update_order_status(bigint, text, text, double precision, double precision)',
    'public.customer_cancel_order(bigint, text)',
    'public.customer_request_instant_rider(bigint)',
    'public.rider_set_online(boolean)',
    'public.rider_update_location(double precision, double precision, double precision, double precision, double precision, boolean)',
    'public.get_rider_offers()',
    'public.rider_respond_to_offer(bigint, boolean, text)',
    'public.rider_update_delivery_stage(bigint, text)',
    'public.rider_cancel_assignment(bigint, text)',
    'public.refresh_order_assignment(bigint)',
    'public.get_order_tracking(bigint)',
    'public.verify_order_delivery_otp(bigint, text, bigint, text, double precision, double precision, text, timestamp with time zone, double precision, boolean)',
    'public.resend_delivery_otp(bigint, bigint)',
    'public.report_delivery_exception(bigint, bigint, text, text, double precision, double precision, text)',
    'public.accept_order_for_delivery(bigint, bigint)'
  ] LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon', f);
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated', f);
  END LOOP;
END $$;

-- ------------------------------------------------------------------------------
-- 11. REALTIME (live status, offers and rider GPS without refreshing)
-- ------------------------------------------------------------------------------
DO $$
DECLARE
  t TEXT;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime') THEN
    RAISE NOTICE 'supabase_realtime publication not found; skipping realtime setup.';
    RETURN;
  END IF;
  FOREACH t IN ARRAY ARRAY['orders', 'vendor_orders', 'rider_assignments', 'gps_locations',
                           'notifications', 'order_status_history'] LOOP
    IF NOT EXISTS (SELECT 1 FROM pg_publication_tables
                   WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = t) THEN
      EXECUTE format('ALTER PUBLICATION supabase_realtime ADD TABLE public.%I', t);
    END IF;
  END LOOP;
END $$;

-- ------------------------------------------------------------------------------
-- 12. OPTIONAL BACKGROUND SWEEPER (only if pg_cron is enabled in the project)
-- ------------------------------------------------------------------------------
-- Without pg_cron the workflow still self-heals: rider heartbeats, riders going
-- online, and open customer/vendor tracking screens all trigger retries.
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
    PERFORM cron.schedule('tez-rider-assignment-sweeper', '* * * * *',
                          'SELECT public.tez_dispatch_waiting_orders(25)');
  ELSE
    RAISE NOTICE 'pg_cron not enabled; skipping the 1-minute assignment sweeper.';
  END IF;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'Could not schedule assignment sweeper: %', SQLERRM;
END $$;

COMMIT;
