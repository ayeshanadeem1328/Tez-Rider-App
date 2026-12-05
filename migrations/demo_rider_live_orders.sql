-- ==============================================================================
-- TEZ RIDER — DEMO: LIVE WORK FOR THE RIDER (deliver with photo + OTP, accept)
-- ------------------------------------------------------------------------------
-- The app lets a rider do ONE job at a time (a new request can only be
-- accepted when no delivery is in progress). This sets the demo up in that
-- order:
--
--   * 1 delivery IN PROGRESS, the rider already AT THE CUSTOMER'S DOOR.
--     Rider app -> Home -> Pending Load (or the map tab) -> the order with
--     "Take Delivery Photo & Verify OTP" -> live photo + GPS -> enter the OTP.
--     The OTP is in the result table (the customer also got it as a
--     notification, exactly like in the real app).
--   * 1 request under "Available Requests" from Biya's Kitchen with Accept /
--     Decline (a rider can hold only one open request; an older one is
--     replaced). Decline works at once; Accept works after the delivery above
--     is completed (one job at a time). It stays open for 7 days.
--   * Any further in-progress orders of the rider are completed (delivered,
--     with proof photo) so exactly 1 remains — they count in today's trips.
--
-- Run in Supabase -> SQL Editor (role postgres / without RLS). Safe to re-run.
-- ==============================================================================

CREATE TEMP TABLE IF NOT EXISTS tez_live_log (order_id BIGINT, state TEXT, store TEXT, amount NUMERIC, note TEXT);
TRUNCATE tez_live_log;

DO $$
DECLARE
  -- ---------------------------------------------------------------- SETTINGS
  c_rider_email    TEXT   := 'TezRider@gmail.com';
  c_customer_email TEXT   := 'Yui@gmail.com';
  c_active_store   TEXT   := 'aroobaahsan06@gmail.com';   -- store of new in-progress orders (vendor email)
  c_request_stores TEXT[] := ARRAY['Biya''s Kitchen'];      -- one open request from each
  c_in_progress    INT    := 1;
  c_proof_url      TEXT   := 'https://arrqsvejrfdbacfwtpcc.supabase.co/storage/v1/object/public/delivery_proofs/demo/proof_3.png';
  -- -------------------------------------------------------------------------
  v_rider BIGINT;  v_customer BIGINT;
  v_rlat DOUBLE PRECISION;  v_rlng DOUBLE PRECISION;
  v_addr TEXT;
  v_cfg JSONB;  v_fee_mode TEXT := 'percentage';  v_fee_val NUMERIC := 0;
  v_store_name TEXT;
  v_vendor BIGINT;  v_store TEXT;
  v_plat DOUBLE PRECISION;  v_plng DOUBLE PRECISION;
  v_products BIGINT[];  v_np INT;
  v_have INT;  v_n INT := 0;
  i INT;  k INT;
  v_order BIGINT;  v_vo BIGINT;  v_prod BIGINT;  v_price NUMERIC;
  v_sub NUMERIC;  v_fee NUMERIC;  v_sfee NUMERIC;
  v_at TIMESTAMPTZ;  v_done TIMESTAMPTZ;
  v_trg TEXT;
  v_otp TEXT;
  o RECORD;
BEGIN
  SELECT id INTO v_rider FROM public.users WHERE lower(email) = lower(c_rider_email) ORDER BY id LIMIT 1;
  SELECT id INTO v_customer FROM public.users WHERE lower(email) = lower(c_customer_email) ORDER BY id LIMIT 1;
  IF v_rider IS NULL OR v_customer IS NULL THEN
    RAISE EXCEPTION 'Rider / customer not found — check the emails at the top.';
  END IF;

  -- Rider's last GPS point (the drop-off is placed ~20–30 m from it)
  SELECT NULLIF(to_jsonb(r) ->> 'lat', '')::DOUBLE PRECISION, NULLIF(to_jsonb(r) ->> 'lng', '')::DOUBLE PRECISION
    INTO v_rlat, v_rlng FROM public.riders r WHERE r.userid = v_rider ORDER BY r.id LIMIT 1;
  v_rlat := COALESCE(v_rlat, 33.69244);
  v_rlng := COALESCE(v_rlng, 73.05171);

  BEGIN
    SELECT a.address INTO v_addr FROM public.addresses a WHERE a.user_id = v_customer ORDER BY a.id LIMIT 1;
  EXCEPTION WHEN OTHERS THEN v_addr := NULL;
  END;
  v_addr := COALESCE(NULLIF(btrim(v_addr), ''),
                     (SELECT x.delivery_address FROM public.orders x
                       WHERE x.user_id = v_customer AND COALESCE(btrim(x.delivery_address), '') <> ''
                         AND x.delivery_address NOT ILIKE 'Instant TezRider%'
                       ORDER BY x.id DESC LIMIT 1),
                     'House 21, Street 4');

  BEGIN
    v_cfg := public.get_platform_fee_config();
    v_fee_mode := COALESCE(v_cfg ->> 'submission_fee_mode', 'percentage');
    v_fee_val  := COALESCE((v_cfg ->> 'submission_fee_value')::NUMERIC, 0);
  EXCEPTION WHEN OTHERS THEN NULL;
  END;

  -- Emails and the pickup gate are paused while the demo states are written.
  FOREACH v_trg IN ARRAY ARRAY['public.orders:trg_z_orders_rider_email',
                               'public.vendor_orders:trg_z_vendor_orders_email',
                               'public.orders:trg_order_pickup_gate'] LOOP
    BEGIN
      EXECUTE format('ALTER TABLE %s DISABLE TRIGGER %I', split_part(v_trg, ':', 1), split_part(v_trg, ':', 2));
    EXCEPTION WHEN OTHERS THEN NULL;
    END;
  END LOOP;

  -- ----------------------------------- 1. keep 2 in progress, complete the rest
  FOR o IN
    SELECT x.* FROM public.orders x
     WHERE x.rider_id = v_rider
       AND public.tez_norm_status(x.order_status) NOT IN
           ('delivered', 'completed', 'cancelled', 'rejected', 'refunded', 'failed', 'payment_failed')
     ORDER BY x.created_at DESC
  LOOP
    v_n := v_n + 1;
    BEGIN
      v_fee := COALESCE(NULLIF(o.fare, 0), NULLIF(o.delivery_fee, 0), 150);
      IF v_n <= c_in_progress THEN
        -- On the way, drop-off next to the rider (arrival + OTP set at the end).
        UPDATE public.orders
           SET fare = v_fee, delivery_fee = v_fee,
               delivery_lat = v_rlat + 0.00018 * v_n, delivery_lng = v_rlng + 0.00010,
               pickup_lat = COALESCE(pickup_lat, v_rlat + 0.01), pickup_lng = COALESCE(pickup_lng, v_rlng + 0.01),
               accepted_at = COALESCE(accepted_at, NOW() - INTERVAL '40 minutes'),
               ready_at = COALESCE(ready_at, NOW() - INTERVAL '30 minutes'),
               rider_assigned_at = COALESCE(rider_assigned_at, NOW() - INTERVAL '28 minutes'),
               rider_arrived_at = COALESCE(rider_arrived_at, NOW() - INTERVAL '22 minutes'),
               picked_up_at = COALESCE(picked_up_at, NOW() - INTERVAL '20 minutes'),
               rider_arrived_customer_at = NULL,
               order_status = 'on_the_way'
         WHERE id = o.id;
        UPDATE public.vendor_orders SET status = 'picked_up'
         WHERE order_id::TEXT = o.id::TEXT
           AND lower(COALESCE(status, '')) NOT IN ('picked_up', 'delivered', 'cancelled', 'rejected', 'prescription_rejected');
      ELSE
        -- Completed like a real delivery (proof photo, OTP verified).
        v_done := NOW() - make_interval(mins => 10 * v_n);
        UPDATE public.orders
           SET fare = v_fee, delivery_fee = v_fee,
               pickup_lat = COALESCE(pickup_lat, delivery_lat), pickup_lng = COALESCE(pickup_lng, delivery_lng),
               rider_arrived_customer_at = COALESCE(rider_arrived_customer_at, v_done - INTERVAL '3 minutes'),
               order_status = 'delivered'
         WHERE id = o.id;
        UPDATE public.orders
           SET delivered_at = v_done, status_updated_at = v_done, otp_verified_at = v_done,
               picked_up_at = COALESCE(picked_up_at, v_done - INTERVAL '25 minutes'),
               delivery_proof_url = COALESCE(NULLIF(btrim(delivery_proof_url), ''), c_proof_url),
               delivery_proof_lat = COALESCE(delivery_proof_lat, delivery_lat),
               delivery_proof_lng = COALESCE(delivery_proof_lng, delivery_lng),
               delivery_proof_timestamp = COALESCE(delivery_proof_timestamp, v_done - INTERVAL '1 minute'),
               delivery_proof_accuracy = COALESCE(delivery_proof_accuracy, 8),
               delivery_is_mocked = FALSE
         WHERE id = o.id;
        UPDATE public.vendor_orders SET status = 'delivered'
         WHERE order_id::TEXT = o.id::TEXT
           AND lower(COALESCE(status, '')) NOT IN ('delivered', 'cancelled', 'rejected', 'prescription_rejected');
        UPDATE public.delivery_otps SET used_at = COALESCE(used_at, v_done) WHERE order_id = o.id;
        INSERT INTO tez_live_log VALUES (o.id, 'delivered', NULL, o.amount, 'Completed (extra in-progress order)');
      END IF;
    EXCEPTION WHEN OTHERS THEN
      INSERT INTO tez_live_log VALUES (o.id, o.order_status, NULL, o.amount, 'Skipped: ' || SQLERRM);
    END;
  END LOOP;
  v_have := LEAST(v_n, c_in_progress);

  FOREACH v_trg IN ARRAY ARRAY['public.orders:trg_z_orders_rider_email',
                               'public.vendor_orders:trg_z_vendor_orders_email',
                               'public.orders:trg_order_pickup_gate'] LOOP
    BEGIN
      EXECUTE format('ALTER TABLE %s ENABLE TRIGGER %I', split_part(v_trg, ':', 1), split_part(v_trg, ':', 2));
    EXCEPTION WHEN OTHERS THEN NULL;
    END;
  END LOOP;

  -- ----------------------------------- 2. new orders: missing in-progress + requests
  -- kind 'active' = Icecles order already with the rider; kind 'request' = offer.
  FOR o IN
    SELECT 'active'::TEXT AS kind, c_active_store AS store_key, g AS n
      FROM generate_series(1, GREATEST(c_in_progress - v_have, 0)) g
    UNION ALL
    SELECT 'request', s, 1 FROM unnest(c_request_stores) s
  LOOP
    -- the store
    v_vendor := NULL;
    SELECT vv.user_id, vv.store_name,
           NULLIF(to_jsonb(vv) ->> 'latitude', '')::DOUBLE PRECISION,
           NULLIF(to_jsonb(vv) ->> 'longitude', '')::DOUBLE PRECISION
      INTO v_vendor, v_store, v_plat, v_plng
      FROM public.vendors vv JOIN public.users vu ON vu.id = vv.user_id
     WHERE lower(vu.email) = lower(o.store_key) OR vv.store_name ILIKE o.store_key || '%'
     ORDER BY vv.id LIMIT 1;
    IF v_vendor IS NULL THEN
      INSERT INTO tez_live_log VALUES (NULL, 'skipped', o.store_key, NULL, 'Store not found');
      CONTINUE;
    END IF;
    -- an open request from this store already there?
    IF o.kind = 'request' AND EXISTS (
         SELECT 1 FROM public.rider_assignments ra JOIN public.orders x ON x.id = ra.orderid
          WHERE ra.riderid = v_rider AND ra.status IN ('offered', 'auto_assigned') AND ra.expires_at > NOW()
            AND x.vendor_id = v_vendor) THEN
      INSERT INTO tez_live_log VALUES (NULL, 'request', v_store, NULL, 'Already open');
      CONTINUE;
    END IF;
    SELECT array_agg(p.id ORDER BY p.id) INTO v_products FROM public.products p
     WHERE p.vendor_id = v_vendor AND COALESCE(p.is_available, TRUE) AND COALESCE(p.price, 0) > 0;
    v_np := COALESCE(array_length(v_products, 1), 0);
    IF v_np = 0 THEN
      INSERT INTO tez_live_log VALUES (NULL, 'skipped', v_store, NULL, 'Store has no products with a price');
      CONTINUE;
    END IF;
    v_plat := COALESCE(v_plat, v_rlat + 0.012);
    v_plng := COALESCE(v_plng, v_rlng + 0.010);

    EXECUTE 'ALTER TABLE public.orders DISABLE TRIGGER USER';
    EXECUTE 'ALTER TABLE public.vendor_orders DISABLE TRIGGER USER';
    EXECUTE 'ALTER TABLE public.order_items DISABLE TRIGGER USER';

    v_fee := (ARRAY[150, 170, 140, 160])[1 + o.n % 4];
    v_at  := NOW() - make_interval(mins => 25 + o.n * 6);
    INSERT INTO public.orders (
      user_id, vendor_id, amount, fare, delivery_fee, subtotal_amount,
      submission_fee, submission_fee_type, submission_fee_rate, coupon_discount,
      commission_status, payment_status, order_status, payment_method,
      delivery_address, delivery_lat, delivery_lng, pickup_lat, pickup_lng,
      created_at, accepted_at, preparing_at, ready_at, status_updated_at, client_request_id
    ) VALUES (
      v_customer, v_vendor, 0, v_fee, v_fee, 0,
      0, v_fee_mode, v_fee_val, 0,
      'pending', 'pending', 'ready_for_pickup', 'cod',
      v_addr, v_rlat + 0.00018 * (o.n + 1), v_rlng + 0.00010, v_plat, v_plng,
      v_at, v_at + INTERVAL '2 minutes', v_at + INTERVAL '3 minutes', v_at + INTERVAL '12 minutes',
      v_at + INTERVAL '12 minutes', gen_random_uuid()
    ) RETURNING id INTO v_order;

    INSERT INTO public.vendor_orders (order_id, vendor_id, sub_total, status, created_at, accepted_at, preparing_at, ready_at)
    VALUES (v_order, v_vendor, 0, 'ready', v_at, v_at + INTERVAL '2 minutes', v_at + INTERVAL '3 minutes', v_at + INTERVAL '12 minutes')
    RETURNING id INTO v_vo;

    v_sub := 0;
    FOR k IN 1 .. LEAST(v_np, 2) LOOP
      v_prod := v_products[1 + ((o.n * 3 + k * 2) % v_np)];
      CONTINUE WHEN EXISTS (SELECT 1 FROM public.order_items oi WHERE oi.vendor_order_id = v_vo AND oi.product_id = v_prod);
      SELECT p.price INTO v_price FROM public.products p WHERE p.id = v_prod;
      INSERT INTO public.order_items (vendor_order_id, product_id, quantity, price_at_time, created_at)
      VALUES (v_vo, v_prod, 1, v_price, v_at);
      v_sub := v_sub + v_price;
    END LOOP;
    v_sfee := CASE WHEN v_fee_val <= 0 THEN 0
                   WHEN v_fee_mode = 'fixed' THEN ROUND(v_fee_val, 2)
                   ELSE ROUND(v_sub * v_fee_val / 100.0, 2) END;
    UPDATE public.vendor_orders SET sub_total = v_sub WHERE id = v_vo;
    UPDATE public.orders SET subtotal_amount = v_sub, submission_fee = v_sfee, amount = v_sub + v_fee + v_sfee
     WHERE id = v_order;

    EXECUTE 'ALTER TABLE public.orders ENABLE TRIGGER USER';
    EXECUTE 'ALTER TABLE public.vendor_orders ENABLE TRIGGER USER';
    EXECUTE 'ALTER TABLE public.order_items ENABLE TRIGGER USER';

    IF o.kind = 'request' THEN
      -- A rider can hold only ONE open request (database rule): an open one
      -- from another store is moved to this order instead of adding a second.
      UPDATE public.rider_assignments
         SET orderid = v_order, offered_at = NOW(), expires_at = NOW() + INTERVAL '7 days', distance_km = 1.6
       WHERE riderid = v_rider AND status = 'offered';
      IF NOT FOUND THEN
        INSERT INTO public.rider_assignments (riderid, orderid, status, offered_at, expires_at, distance_km, created_at)
        VALUES (v_rider, v_order, 'offered', NOW(), NOW() + INTERVAL '7 days', 1.6, NOW());
      END IF;
      PERFORM public.tez_notify(v_rider, 'New Delivery Request',
        'A new delivery from ' || v_store || ' is waiting for you. Open the app to accept it.', 'order', v_order);
      INSERT INTO tez_live_log VALUES (v_order, 'request', v_store, v_sub + v_fee + v_sfee,
        'Available Requests -> Accept (after the 2 deliveries)');
    ELSE
      -- picked up by the rider, on the way, not yet arrived
      FOREACH v_trg IN ARRAY ARRAY['public.orders:trg_z_orders_rider_email', 'public.orders:trg_order_pickup_gate',
                                   'public.vendor_orders:trg_z_vendor_orders_email'] LOOP
        BEGIN
          EXECUTE format('ALTER TABLE %s DISABLE TRIGGER %I', split_part(v_trg, ':', 1), split_part(v_trg, ':', 2));
        EXCEPTION WHEN OTHERS THEN NULL;
        END;
      END LOOP;
      UPDATE public.orders
         SET rider_id = v_rider, rider_assigned_at = NOW() - INTERVAL '18 minutes',
             rider_arrived_at = NOW() - INTERVAL '12 minutes', picked_up_at = NOW() - INTERVAL '10 minutes',
             rider_arrived_customer_at = NULL, order_status = 'on_the_way'
       WHERE id = v_order;
      UPDATE public.vendor_orders SET status = 'picked_up' WHERE id = v_vo;
      BEGIN
        INSERT INTO public.rider_assignments (riderid, orderid, status, offered_at, responded_at, created_at)
        VALUES (v_rider, v_order, 'accepted', NOW() - INTERVAL '19 minutes', NOW() - INTERVAL '18 minutes', NOW() - INTERVAL '19 minutes');
      EXCEPTION WHEN OTHERS THEN NULL;
      END;
      FOREACH v_trg IN ARRAY ARRAY['public.orders:trg_z_orders_rider_email', 'public.orders:trg_order_pickup_gate',
                                   'public.vendor_orders:trg_z_vendor_orders_email'] LOOP
        BEGIN
          EXECUTE format('ALTER TABLE %s ENABLE TRIGGER %I', split_part(v_trg, ':', 1), split_part(v_trg, ':', 2));
        EXCEPTION WHEN OTHERS THEN NULL;
        END;
      END LOOP;
    END IF;
  END LOOP;

  -- ----------------------------------- 3. the delivery: rider at the door + OTP
  FOREACH v_trg IN ARRAY ARRAY['public.orders:trg_z_orders_rider_email', 'public.orders:trg_order_pickup_gate',
                               'public.vendor_orders:trg_z_vendor_orders_email'] LOOP
    BEGIN
      EXECUTE format('ALTER TABLE %s DISABLE TRIGGER %I', split_part(v_trg, ':', 1), split_part(v_trg, ':', 2));
    EXCEPTION WHEN OTHERS THEN NULL;
    END;
  END LOOP;
  FOR o IN
    SELECT x.* FROM public.orders x
     WHERE x.rider_id = v_rider
       AND public.tez_norm_status(x.order_status) NOT IN
           ('delivered', 'completed', 'cancelled', 'rejected', 'refunded', 'failed', 'payment_failed')
  LOOP
    UPDATE public.orders
       SET order_status = 'on_the_way', rider_arrived_customer_at = COALESCE(rider_arrived_customer_at, NOW())
     WHERE id = o.id;
    v_otp := (100000 + floor(random() * 900000))::INT::TEXT;
    INSERT INTO public.delivery_otps (order_id, otp_hash, expires_at, attempts, max_attempts, used_at, last_resend_at, created_at)
    VALUES (o.id, encode(sha256(convert_to(v_otp, 'UTF8')), 'hex'), NOW() + INTERVAL '7 days', 0, 5, NULL, NOW(), NOW())
    ON CONFLICT (order_id) DO UPDATE
      SET otp_hash = EXCLUDED.otp_hash, expires_at = EXCLUDED.expires_at, attempts = 0, max_attempts = 5,
          used_at = NULL, last_resend_at = NOW();
    PERFORM public.tez_notify(o.user_id, 'Delivery OTP',
      'Your delivery OTP is ' || v_otp || ' for order #' || o.id ||
      '. Share it with your rider only when they reach your doorstep.', 'order', o.id);
    INSERT INTO tez_live_log SELECT o.id, 'in progress (at customer)',
        (SELECT vv.store_name FROM public.vendor_orders vo JOIN public.vendors vv ON vv.user_id = vo.vendor_id
          WHERE vo.order_id::TEXT = o.id::TEXT LIMIT 1),
        o.amount, 'OTP ' || v_otp || ' — Take Delivery Photo & Verify OTP';
  END LOOP;
  FOREACH v_trg IN ARRAY ARRAY['public.orders:trg_z_orders_rider_email', 'public.orders:trg_order_pickup_gate',
                               'public.vendor_orders:trg_z_vendor_orders_email'] LOOP
    BEGIN
      EXECUTE format('ALTER TABLE %s ENABLE TRIGGER %I', split_part(v_trg, ':', 1), split_part(v_trg, ':', 2));
    EXCEPTION WHEN OTHERS THEN NULL;
    END;
  END LOOP;
END $$;

SELECT * FROM tez_live_log ORDER BY state, order_id;

-- ==============================================================================
-- Lost the result table? The latest OTPs the customer received
-- (select only these lines, remove the "-- " and press Run).
-- ==============================================================================
-- SELECT n.related_order_id AS order_id, substring(n.message FROM '\d{6}') AS otp, n.created_at
--   FROM public.notifications n
--   JOIN public.users u ON u.id = n.user_id
--  WHERE lower(u.email) = lower('Yui@gmail.com')
--    AND n.title IN ('Delivery OTP', 'New Delivery OTP')
--  ORDER BY n.created_at DESC
--  LIMIT 5;
