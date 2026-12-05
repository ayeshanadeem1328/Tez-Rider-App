-- Gift orders: store the recipient's details and email the delivery OTP to the
-- recipient when the rider arrives (within 50 m). The sender still gets the
-- in-app notification and email exactly as before. Safe to run more than once.

ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS is_gift         BOOLEAN DEFAULT FALSE;
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS recipient_name  TEXT;
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS recipient_phone TEXT;
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS recipient_email TEXT;
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS gift_message    TEXT;

CREATE OR REPLACE FUNCTION public.tez_issue_delivery_otp(
  p_order_id BIGINT,
  p_is_resend BOOLEAN DEFAULT FALSE
) RETURNS VOID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
DECLARE
  v_user BIGINT;
  v_arrived TIMESTAMPTZ;
  v_bytes BYTEA;
  v_num BIGINT;
  v_plain TEXT;
  v_email TEXT;
  v_name TEXT;
  v_is_gift BOOLEAN;
  v_rec_name TEXT;
  v_rec_email TEXT;
BEGIN
  SELECT user_id, rider_arrived_customer_at, COALESCE(is_gift, FALSE), recipient_name, recipient_email
    INTO v_user, v_arrived, v_is_gift, v_rec_name, v_rec_email
    FROM public.orders WHERE id = p_order_id;
  -- The OTP is created when the rider reaches the customer (≤ 50 m), never earlier.
  IF v_arrived IS NULL THEN RETURN; END IF;

  v_bytes := gen_random_bytes(4);
  v_num := ((get_byte(v_bytes, 0)::BIGINT << 24) |
            (get_byte(v_bytes, 1)::BIGINT << 16) |
            (get_byte(v_bytes, 2)::BIGINT << 8) |
             get_byte(v_bytes, 3)::BIGINT) % 900000;
  v_plain := (100000 + v_num)::TEXT;

  INSERT INTO public.delivery_otps
    (order_id, otp_hash, expires_at, attempts, max_attempts, used_at, last_resend_at, created_at)
  VALUES
    (p_order_id, encode(digest(v_plain, 'sha256'), 'hex'), NOW() + INTERVAL '24 hours', 0, 5, NULL, NOW(), NOW())
  ON CONFLICT (order_id) DO UPDATE
    SET otp_hash = EXCLUDED.otp_hash, expires_at = EXCLUDED.expires_at, attempts = 0,
        max_attempts = 5, used_at = NULL, last_resend_at = NOW();

  UPDATE public.orders SET delivery_otp = NULL WHERE id = p_order_id AND delivery_otp IS NOT NULL;

  PERFORM public.tez_notify(v_user,
    CASE WHEN p_is_resend THEN 'New Delivery OTP' ELSE 'Delivery OTP' END,
    'Your delivery OTP is ' || v_plain || ' for order #' || p_order_id ||
      CASE WHEN v_is_gift AND COALESCE(btrim(v_rec_email), '') <> ''
           THEN '. It has also been emailed to the gift recipient.'
           ELSE '. Share it with your rider only when they reach your doorstep.' END,
    'order', p_order_id);

  BEGIN
    SELECT email, name INTO v_email, v_name FROM public.users WHERE id = v_user;
    IF COALESCE(btrim(v_email), '') <> '' THEN
      INSERT INTO public.email_outbox (to_email, subject, body_text, template, status)
      VALUES (v_email, 'Tez Rider Delivery OTP for Order #' || p_order_id,
        'Hi ' || COALESCE(NULLIF(btrim(v_name), ''), 'Customer') || E',\n\n' ||
        'Your 6-digit delivery OTP is: ' || v_plain || E'\n\n' ||
        E'Share it with your rider only when they reach your doorstep.\n\nThank you for choosing Tez Rider!',
        'otp', 'pending');
    END IF;

    -- Gift order: the recipient is the one at the door, so they get the OTP too.
    IF v_is_gift AND COALESCE(btrim(v_rec_email), '') <> ''
       AND lower(btrim(v_rec_email)) <> lower(COALESCE(btrim(v_email), '')) THEN
      INSERT INTO public.email_outbox (to_email, subject, body_text, template, status)
      VALUES (lower(btrim(v_rec_email)), 'Tez Rider Delivery OTP for your gift - Order #' || p_order_id,
        'Hi ' || COALESCE(NULLIF(btrim(v_rec_name), ''), 'there') || E',\n\n' ||
        'A gift from ' || COALESCE(NULLIF(btrim(v_name), ''), 'someone special') ||
        E' has arrived at your door with your Tez Rider.\n\n' ||
        'Your 6-digit delivery OTP is: ' || v_plain || E'\n\n' ||
        E'Share it with the rider only when you receive the parcel.\n\nThank you for choosing Tez Rider!',
        'otp', 'pending');
    END IF;
  EXCEPTION WHEN OTHERS THEN
    NULL; -- email is best-effort; the in-app notification is authoritative
  END;
END;
$$;
