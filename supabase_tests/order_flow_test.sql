-- ==============================================================================
-- TEZ RIDER — REAL ORDER FLOW TEST  (Customer → Vendor → Rider → Customer)
-- ------------------------------------------------------------------------------
-- Runs the real workflow against YOUR Supabase database, using the same
-- tables, triggers, RLS and RPCs the app uses, acting as three existing
-- accounts (by email). NOTHING IS SAVED: the whole run is rolled back at the
-- end — no order, notification, OTP e-mail, offer or location change remains.
--
-- HOW TO RUN
--   1. Fill in the three e-mails below (existing accounts: a customer, an
--      APPROVED vendor with a saved store location and at least one product,
--      and an APPROVED rider with a complete profile and vehicle).
--   2. Paste the whole file in Supabase → SQL Editor → Run.
--   3. The result is shown as an "ERROR" box on purpose: raising it is what
--      rolls everything back. Read the report inside it (PASS / FAIL lines).
--
-- What it checks
--   1  customer places an order (as the signed-in customer, RLS applies)
--   2  vendor accepts → preparing → ready for pickup
--   3  rider goes online and shares a location near the store
--   4  the order is offered automatically to that rider (nearest-rider logic)
--   5  rider sees the offer (get_rider_offers) and accepts it
--   6  customer receives the delivery OTP; tracking shows the rider
--   7  rider arrives at store, picks up (on the way); live location updates
--   8  wrong OTP is rejected, correct OTP completes delivery
--   9  order ends delivered with payment / commission recorded
--  10  privacy: another account cannot use the vendor or rider actions
--
-- Other online riders are set offline INSIDE this test only (rolled back), so
-- the offer goes to the test rider deterministically.
-- ==============================================================================

DO $$
DECLARE
  -- ▼▼▼ FILL THESE IN ▼▼▼
  c_customer_email TEXT := 'customer@example.com';
  c_vendor_email   TEXT := 'vendor@example.com';
  c_rider_email    TEXT := 'rider@example.com';
  -- ▲▲▲ ------------- ▲▲▲

  v_log   TEXT := '';
  v_pass  INT  := 0;
  v_fail  INT  := 0;

  v_customer BIGINT;  v_vendor BIGINT;  v_rider BIGINT;
  v_cust_uid UUID;    v_vend_uid UUID;  v_rider_uid UUID;
  v_prod_id public.products.id%TYPE;
  v_price   public.products.price%TYPE;
  v_pick_lat DOUBLE PRECISION;  v_pick_lng DOUBLE PRECISION;
  v_drop_lat DOUBLE PRECISION;  v_drop_lng DOUBLE PRECISION;
  v_order BIGINT;  v_vorder BIGINT;
  v_res JSONB;     v_offers JSONB;   v_track JSONB;
  v_assignment BIGINT;
  v_status TEXT;   v_otp TEXT;  v_txt TEXT;  v_n INT;
BEGIN
  BEGIN  -- inner block: any failure jumps to the report
    ---------------------------------------------------------------- accounts
    SELECT id INTO v_customer FROM public.users WHERE lower(email) = lower(c_customer_email) ORDER BY id LIMIT 1;
    SELECT id INTO v_vendor   FROM public.users WHERE lower(email) = lower(c_vendor_email)   AND lower(role) = 'vendor' ORDER BY id LIMIT 1;
    SELECT id INTO v_rider    FROM public.users WHERE lower(email) = lower(c_rider_email)    AND lower(role) = 'rider'  ORDER BY id LIMIT 1;
    SELECT id INTO v_cust_uid  FROM auth.users WHERE lower(email) = lower(c_customer_email);
    SELECT id INTO v_vend_uid  FROM auth.users WHERE lower(email) = lower(c_vendor_email);
    SELECT id INTO v_rider_uid FROM auth.users WHERE lower(email) = lower(c_rider_email);
    IF v_customer IS NULL OR v_vendor IS NULL OR v_rider IS NULL THEN
      v_log := v_log || E'\nFAIL  0 accounts — customer=' || COALESCE(v_customer::TEXT, 'not found') ||
               ', vendor=' || COALESCE(v_vendor::TEXT, 'not found (or role is not vendor)') ||
               ', rider='  || COALESCE(v_rider::TEXT,  'not found (or role is not rider)');
      v_fail := v_fail + 1;  RAISE EXCEPTION 'tez_stop';
    END IF;
    v_log := v_log || format(E'\nPASS  0 accounts — customer #%s, vendor #%s, rider #%s', v_customer, v_vendor, v_rider);
    v_pass := v_pass + 1;

    ---------------------------------------------------------------- store + product
    SELECT r.lat, r.lng INTO v_pick_lat, v_pick_lng
      FROM (SELECT v.latitude::DOUBLE PRECISION AS lat, v.longitude::DOUBLE PRECISION AS lng
              FROM public.vendors v
             WHERE v.user_id::TEXT = v_vendor::TEXT AND v.latitude IS NOT NULL
               AND NOT (v.latitude = 0 AND v.longitude = 0)
             LIMIT 1) r;
    IF v_pick_lat IS NULL THEN
      v_log := v_log || E'\nFAIL  0 store location — the vendor has no saved store location (Store Settings → location). Riders can never be matched without it.';
      v_fail := v_fail + 1;  RAISE EXCEPTION 'tez_stop';
    END IF;
    SELECT p.id, p.price INTO v_prod_id, v_price FROM public.products p
     WHERE p.vendor_id::TEXT = v_vendor::TEXT AND COALESCE(p.is_available, TRUE)
     ORDER BY p.id LIMIT 1;
    IF v_prod_id IS NULL THEN
      v_log := v_log || E'\nFAIL  0 product — the vendor has no available product.';
      v_fail := v_fail + 1;  RAISE EXCEPTION 'tez_stop';
    END IF;
    -- deliver ~1.5 km from the store
    v_drop_lat := v_pick_lat + 0.0135;  v_drop_lng := v_pick_lng;

    ---------------------------------------------------------------- 1 customer order
    PERFORM set_config('request.jwt.claims',
      json_build_object('sub', v_cust_uid, 'email', c_customer_email, 'role', 'authenticated')::TEXT, true);
    EXECUTE 'SET LOCAL ROLE authenticated';
    -- same core fields the checkout screen always sends
    INSERT INTO public.orders (user_id, amount, fare, delivery_speed,
                               delivery_address, delivery_lat, delivery_lng, order_status,
                               payment_method, delivery_rider_count, delivery_vendor_count)
    VALUES (v_customer, COALESCE(v_price, 0) + 150, 150, 'standard',
            'TEST ORDER (rolled back)', v_drop_lat, v_drop_lng, 'pending', 'cod', 1, 1)
    RETURNING id INTO v_order;
    INSERT INTO public.vendor_orders (order_id, vendor_id, sub_total, status, requires_prescription)
    VALUES (v_order, v_vendor, v_price, 'pending', FALSE)
    RETURNING id INTO v_vorder;
    INSERT INTO public.order_items (vendor_order_id, product_id, quantity, price_at_time)
    VALUES (v_vorder, v_prod_id, 1, v_price);
    EXECUTE 'RESET ROLE';
    v_log := v_log || format(E'\nPASS  1 customer placed order #%s (as the customer, RLS applied)', v_order);
    v_pass := v_pass + 1;

    SELECT count(*) INTO v_n FROM public.notifications
     WHERE user_id::TEXT = v_vendor::TEXT AND message ILIKE '%' || v_order || '%';
    v_log := v_log || CASE WHEN v_n > 0 THEN E'\nPASS  1b vendor got a "new order" notification'
                           ELSE E'\nFAIL  1b vendor did not get a "new order" notification' END;
    IF v_n > 0 THEN v_pass := v_pass + 1; ELSE v_fail := v_fail + 1; END IF;

    ---------------------------------------------------------------- 10a privacy
    PERFORM set_config('request.jwt.claims',
      json_build_object('sub', v_rider_uid, 'email', c_rider_email, 'role', 'authenticated')::TEXT, true);
    EXECUTE 'SET LOCAL ROLE authenticated';
    v_res := public.vendor_update_order_status(v_order, 'accept');
    EXECUTE 'RESET ROLE';
    IF COALESCE((v_res->>'success')::BOOLEAN, FALSE) THEN
      v_log := v_log || E'\nFAIL  10a a rider account was able to accept a store''s order!';  v_fail := v_fail + 1;
    ELSE
      v_log := v_log || E'\nPASS  10a another account cannot accept the store''s order ("' || COALESCE(v_res->>'message', '') || '")';
      v_pass := v_pass + 1;
    END IF;

    ---------------------------------------------------------------- 3 rider online + location
    UPDATE public.riders SET is_online = FALSE
     WHERE userid::TEXT <> v_rider::TEXT AND COALESCE(is_online, FALSE);   -- test only, rolled back
    PERFORM set_config('request.jwt.claims',
      json_build_object('sub', v_rider_uid, 'email', c_rider_email, 'role', 'authenticated')::TEXT, true);
    EXECUTE 'SET LOCAL ROLE authenticated';
    v_res := public.rider_set_online(TRUE);
    EXECUTE 'RESET ROLE';
    IF NOT COALESCE((v_res->>'success')::BOOLEAN, FALSE) THEN
      v_log := v_log || E'\nFAIL  3 rider cannot go online: ' || COALESCE(v_res->>'message', v_res::TEXT);
      v_fail := v_fail + 1;  RAISE EXCEPTION 'tez_stop';
    END IF;
    EXECUTE 'SET LOCAL ROLE authenticated';
    v_res := public.rider_update_location(v_pick_lat + 0.0027, v_pick_lng, 8, 0, 0, FALSE);  -- ~300 m from store
    EXECUTE 'RESET ROLE';
    IF NOT COALESCE((v_res->>'success')::BOOLEAN, FALSE) THEN
      v_log := v_log || E'\nFAIL  3 rider location rejected: ' || COALESCE(v_res->>'message', v_res::TEXT);
      v_fail := v_fail + 1;  RAISE EXCEPTION 'tez_stop';
    END IF;
    v_log := v_log || E'\nPASS  3 rider is online and the server stored a location ~300 m from the store';
    v_pass := v_pass + 1;

    ---------------------------------------------------------------- 2 vendor accept → ready
    PERFORM set_config('request.jwt.claims',
      json_build_object('sub', v_vend_uid, 'email', c_vendor_email, 'role', 'authenticated')::TEXT, true);
    EXECUTE 'SET LOCAL ROLE authenticated';
    FOREACH v_txt IN ARRAY ARRAY['accept', 'preparing', 'ready'] LOOP
      v_res := public.vendor_update_order_status(v_order, v_txt);
      IF NOT COALESCE((v_res->>'success')::BOOLEAN, FALSE) THEN
        EXECUTE 'RESET ROLE';
        v_log := v_log || format(E'\nFAIL  2 vendor "%s": %s', v_txt, COALESCE(v_res->>'message', v_res::TEXT));
        v_fail := v_fail + 1;  RAISE EXCEPTION 'tez_stop';
      END IF;
    END LOOP;
    EXECUTE 'RESET ROLE';
    SELECT order_status INTO v_status FROM public.orders WHERE id = v_order;
    v_log := v_log || E'\nPASS  2 vendor accepted, prepared and marked ready (order status: ' || v_status || ')';
    v_pass := v_pass + 1;

    ---------------------------------------------------------------- 4 automatic offer
    SELECT id INTO v_assignment FROM public.rider_assignments
     WHERE orderid::TEXT = v_order::TEXT AND riderid::TEXT = v_rider::TEXT AND status = 'offered'
     ORDER BY id DESC LIMIT 1;
    IF v_assignment IS NULL THEN
      SELECT string_agg(riderid || ':' || status, ', ') INTO v_txt FROM public.rider_assignments
       WHERE orderid::TEXT = v_order::TEXT;
      SELECT string_agg(title || ' — ' || message, ' | ') INTO v_status FROM public.notifications
       WHERE message ILIKE '%' || v_order || '%' AND user_id::TEXT <> v_customer::TEXT;
      v_log := v_log || E'\nFAIL  4 the ready order was NOT offered to the rider. Offers: ' ||
               COALESCE(v_txt, 'none') || '. Server notes: ' || COALESCE(v_status, 'none') ||
               E'\n      (check: rider approved + profile complete, not busy with another order, store within 10 km)';
      v_fail := v_fail + 1;  RAISE EXCEPTION 'tez_stop';
    END IF;
    v_log := v_log || format(E'\nPASS  4 order offered automatically to the rider (offer #%s)', v_assignment);
    v_pass := v_pass + 1;

    ---------------------------------------------------------------- 5 rider sees + accepts
    PERFORM set_config('request.jwt.claims',
      json_build_object('sub', v_rider_uid, 'email', c_rider_email, 'role', 'authenticated')::TEXT, true);
    EXECUTE 'SET LOCAL ROLE authenticated';
    v_offers := public.get_rider_offers();
    v_res := public.rider_respond_to_offer(v_assignment, TRUE);
    EXECUTE 'RESET ROLE';
    IF v_offers::TEXT NOT LIKE '%"order_id": ' || v_order || '%' AND v_offers::TEXT NOT LIKE '%"order_id":' || v_order || '%' THEN
      v_log := v_log || E'\nFAIL  5a the rider''s offer list (get_rider_offers) does not show the order';
      v_fail := v_fail + 1;
    ELSE
      v_log := v_log || E'\nPASS  5a the rider app''s offer list shows the order';  v_pass := v_pass + 1;
    END IF;
    IF NOT COALESCE((v_res->>'success')::BOOLEAN, FALSE) THEN
      v_log := v_log || E'\nFAIL  5b rider could not accept: ' || COALESCE(v_res->>'message', v_res::TEXT);
      v_fail := v_fail + 1;  RAISE EXCEPTION 'tez_stop';
    END IF;
    SELECT order_status INTO v_status FROM public.orders WHERE id = v_order AND rider_id::TEXT = v_rider::TEXT;
    v_log := v_log || E'\nPASS  5b rider accepted; order assigned (status: ' || COALESCE(v_status, '?') || ')';
    v_pass := v_pass + 1;

    ---------------------------------------------------------------- 6 OTP + tracking
    SELECT substring(message FROM '([0-9]{6})') INTO v_otp FROM public.notifications
     WHERE user_id::TEXT = v_customer::TEXT AND message ILIKE '%OTP%' AND message ILIKE '%#' || v_order || '%'
     ORDER BY id DESC LIMIT 1;
    IF v_otp IS NULL THEN
      v_log := v_log || E'\nFAIL  6a customer did not receive a delivery OTP';  v_fail := v_fail + 1;
      RAISE EXCEPTION 'tez_stop';
    END IF;
    v_log := v_log || E'\nPASS  6a customer received the delivery OTP (in-app' ||
             CASE WHEN EXISTS (SELECT 1 FROM public.email_outbox WHERE subject ILIKE '%' || v_order || '%')
                  THEN ' + e-mail queued)' ELSE ', no e-mail: customer has no address?)' END;
    v_pass := v_pass + 1;
    IF EXISTS (SELECT 1 FROM public.orders WHERE id = v_order AND delivery_otp IS NOT NULL) THEN
      v_log := v_log || E'\nFAIL  10b the OTP is readable on the order row (riders could see it)';  v_fail := v_fail + 1;
    ELSE
      v_log := v_log || E'\nPASS  10b the OTP is not stored readable on the order';  v_pass := v_pass + 1;
    END IF;

    PERFORM set_config('request.jwt.claims',
      json_build_object('sub', v_cust_uid, 'email', c_customer_email, 'role', 'authenticated')::TEXT, true);
    EXECUTE 'SET LOCAL ROLE authenticated';
    v_track := public.get_order_tracking(v_order);
    EXECUTE 'RESET ROLE';
    IF COALESCE((v_track->>'success')::BOOLEAN, FALSE) AND jsonb_typeof(v_track->'rider') = 'object' THEN
      v_log := v_log || E'\nPASS  6b customer tracking shows the assigned rider';  v_pass := v_pass + 1;
      IF v_track::TEXT ILIKE '%cnic%' THEN
        v_log := v_log || E'\nFAIL  10c customer tracking contains CNIC data';  v_fail := v_fail + 1;
      ELSE
        v_log := v_log || E'\nPASS  10c no CNIC data in customer tracking';  v_pass := v_pass + 1;
      END IF;
    ELSE
      v_log := v_log || E'\nFAIL  6b customer tracking: ' || COALESCE(v_track->>'message', left(v_track::TEXT, 200));
      v_fail := v_fail + 1;
    END IF;

    ---------------------------------------------------------------- 7 pickup + live location
    PERFORM set_config('request.jwt.claims',
      json_build_object('sub', v_rider_uid, 'email', c_rider_email, 'role', 'authenticated')::TEXT, true);
    EXECUTE 'SET LOCAL ROLE authenticated';
    v_res := public.rider_update_delivery_stage(v_order, 'arrived_at_vendor');
    IF NOT COALESCE((v_res->>'success')::BOOLEAN, FALSE) THEN
      EXECUTE 'RESET ROLE';
      v_log := v_log || E'\nFAIL  7a arrived at store: ' || COALESCE(v_res->>'message', v_res::TEXT);
      v_fail := v_fail + 1;  RAISE EXCEPTION 'tez_stop';
    END IF;
    v_res := public.rider_update_delivery_stage(v_order, 'picked_up');
    IF NOT COALESCE((v_res->>'success')::BOOLEAN, FALSE) THEN
      EXECUTE 'RESET ROLE';
      v_log := v_log || E'\nFAIL  7b pickup: ' || COALESCE(v_res->>'message', v_res::TEXT);
      v_fail := v_fail + 1;  RAISE EXCEPTION 'tez_stop';
    END IF;
    v_res := public.rider_update_location(v_drop_lat - 0.0005, v_drop_lng, 8, 0, 4, FALSE);  -- near customer
    EXECUTE 'RESET ROLE';
    SELECT order_status INTO v_status FROM public.orders WHERE id = v_order;
    v_log := v_log || E'\nPASS  7a/7b rider arrived, picked up (status: ' || v_status || ')';  v_pass := v_pass + 1;
    SELECT count(*) INTO v_n FROM public.riders
     WHERE userid::TEXT = v_rider::TEXT AND abs(latitude::DOUBLE PRECISION - (v_drop_lat - 0.0005)) < 0.00001;
    IF v_n > 0 THEN
      v_log := v_log || E'\nPASS  7c live rider location updated for tracking';  v_pass := v_pass + 1;
    ELSE
      v_log := v_log || E'\nFAIL  7c rider location did not update: ' || COALESCE(v_res->>'message', v_res::TEXT);
      v_fail := v_fail + 1;
    END IF;

    ---------------------------------------------------------------- 8 OTP check + delivery
    EXECUTE 'SET LOCAL ROLE authenticated';
    v_res := public.verify_order_delivery_otp(v_order, CASE WHEN v_otp = '000000' THEN '111111' ELSE '000000' END,
               v_rider, 'test://delivery-proof.jpg', v_drop_lat, v_drop_lng, 'TEST', NOW(), 8, FALSE);
    EXECUTE 'RESET ROLE';
    IF COALESCE((v_res->>'success')::BOOLEAN, FALSE) THEN
      v_log := v_log || E'\nFAIL  8a a WRONG OTP completed the delivery!';  v_fail := v_fail + 1;
    ELSE
      v_log := v_log || E'\nPASS  8a wrong OTP rejected ("' || COALESCE(v_res->>'message', '') || '")';  v_pass := v_pass + 1;
    END IF;
    EXECUTE 'SET LOCAL ROLE authenticated';
    v_res := public.verify_order_delivery_otp(v_order, v_otp, v_rider, 'test://delivery-proof.jpg',
               v_drop_lat, v_drop_lng, 'TEST', NOW(), 8, FALSE);
    EXECUTE 'RESET ROLE';
    IF NOT COALESCE((v_res->>'success')::BOOLEAN, FALSE) THEN
      v_log := v_log || E'\nFAIL  8b correct OTP: ' || COALESCE(v_res->>'message', v_res::TEXT);
      v_fail := v_fail + 1;  RAISE EXCEPTION 'tez_stop';
    END IF;
    v_log := v_log || E'\nPASS  8b correct OTP completed the delivery';  v_pass := v_pass + 1;

    ---------------------------------------------------------------- 9 final state
    SELECT order_status || ' / payment ' || COALESCE(payment_status, '?') INTO v_status FROM public.orders WHERE id = v_order;
    IF public.tez_norm_status(split_part(v_status, ' /', 1)) = 'delivered' THEN
      v_log := v_log || E'\nPASS  9a order finished: ' || v_status;  v_pass := v_pass + 1;
    ELSE
      v_log := v_log || E'\nFAIL  9a order did not end delivered: ' || v_status;  v_fail := v_fail + 1;
    END IF;
    SELECT count(*) INTO v_n FROM public.notifications
     WHERE user_id::TEXT = v_customer::TEXT AND message ILIKE '%' || v_order || '%';
    v_log := v_log || format(E'\nINFO  customer received %s notifications for this order', v_n);

  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'tez_stop' THEN
      v_log := v_log || E'\nFAIL  unexpected database error: ' || SQLERRM || ' [' || SQLSTATE || ']';
      v_fail := v_fail + 1;
    END IF;
  END;

  -- Always abort: this rolls back EVERYTHING the test did.
  RAISE EXCEPTION '%', E'TEZ RIDER ORDER FLOW TEST — ' ||
    CASE WHEN v_fail = 0 THEN 'ALL ' || v_pass || ' CHECKS PASSED' ELSE v_fail || ' FAILED, ' || v_pass || ' passed' END ||
    v_log || E'\n\n(Shown as an error on purpose: all test data was rolled back, nothing was saved.)';
END $$;
