-- ==============================================================================
-- TEZ RIDER — DEMO: TODAY'S TRIPS + A PHARMACY ORDER WITH A PRESCRIPTION
-- ------------------------------------------------------------------------------
-- After this, the demo rider shows 3 trips (and their earnings) under
-- "Today's Earnings" / "Trips Today":
--   * 1 new pharmacy order WITH an approved prescription photo, delivered
--     today by the rider (customer -> pharmacy -> rider, with proof photo)
--   * 2 of the rider's earlier delivered orders moved to today (their whole
--     timeline, store order, reviews and proof move with them — amounts,
--     totals and the 7-day charts stay consistent)
--
-- STEP 1 (once): Supabase -> Storage -> bucket "prescriptions" (PRIVATE) ->
--   create folder "demo" -> upload  demo_private/prescription_1.png  from the
--   project folder with exactly this name. (That folder is not pushed to
--   GitHub: it holds a personal medical document.)
-- STEP 2: run this file in the SQL Editor (role postgres / without RLS),
--   after demo_seed_orders.sql. Best run after ~05:00 (Pakistan time) so the
--   3 trips fit in "today". Safe to run again.
-- ==============================================================================

CREATE TEMP TABLE IF NOT EXISTS tez_today_log (step TEXT, info TEXT);
TRUNCATE tez_today_log;

DO $$
DECLARE
  -- ---------------------------------------------------------------- SETTINGS
  c_rider_email    TEXT := 'TezRider@gmail.com';
  c_customer_email TEXT := 'Yui@gmail.com';   -- used if no customer named below exists
  c_customer_name  TEXT := 'Arooba';          -- the patient on the prescription
  c_rx_path        TEXT := 'demo/prescription_1.png';
  c_proof_url      TEXT := 'https://arrqsvejrfdbacfwtpcc.supabase.co/storage/v1/object/public/delivery_proofs/demo/proof_2.png';
  c_today_trips    INT  := 3;
  -- -------------------------------------------------------------------------
  v_tz       TEXT := 'Asia/Karachi';
  v_midnight TIMESTAMPTZ := date_trunc('day', NOW() AT TIME ZONE 'Asia/Karachi') AT TIME ZONE 'Asia/Karachi';
  v_rider    BIGINT;
  v_customer BIGINT;
  v_vendor   BIGINT;  v_store TEXT;
  v_plat     DOUBLE PRECISION;  v_plng DOUBLE PRECISION;
  v_addr     TEXT;
  v_key      UUID;
  v_order    BIGINT;  v_vo BIGINT;  v_rx BIGINT;
  v_prod     RECORD;
  v_sub      NUMERIC := 0;  v_fee NUMERIC := 160;
  v_at       TIMESTAMPTZ;  v_done TIMESTAMPTZ;
  v_have     INT;  v_need INT;  v_k INT := 0;
  v_slots    INTERVAL[] := ARRAY[INTERVAL '5 hours 20 minutes', INTERVAL '3 hours 35 minutes', INTERVAL '1 hour 50 minutes'];
  v_delta    INTERVAL;
  o          RECORD;
  t          RECORD;
  v_set      TEXT;
  v_trg      TEXT;
BEGIN
  -- ------------------------------------------------------------------ WHO
  SELECT id INTO v_rider FROM public.users WHERE lower(email) = lower(c_rider_email) ORDER BY id LIMIT 1;
  IF v_rider IS NULL THEN RAISE EXCEPTION 'Rider % not found.', c_rider_email; END IF;

  SELECT u.id INTO v_customer FROM public.users u
   WHERE lower(COALESCE(u.role, '')) = 'customer'
     AND (u.name ILIKE c_customer_name || '%' OR lower(u.email) = lower(c_customer_email))
   ORDER BY (u.name ILIKE c_customer_name || '%') DESC, u.id LIMIT 1;
  IF v_customer IS NULL THEN RAISE EXCEPTION 'Customer not found (%).', c_customer_email; END IF;

  -- A pharmacy with a prescription medicine (falls back to any pharmacy product)
  SELECT vv.user_id, vv.store_name,
         NULLIF(to_jsonb(vv) ->> 'latitude', '')::DOUBLE PRECISION,
         NULLIF(to_jsonb(vv) ->> 'longitude', '')::DOUBLE PRECISION
    INTO v_vendor, v_store, v_plat, v_plng
    FROM public.vendors vv
   WHERE (vv.store_name ILIKE '%pharm%' OR COALESCE(to_jsonb(vv) ->> 'category', '') ILIKE '%pharm%'
          OR COALESCE(to_jsonb(vv) ->> 'category', '') ILIKE '%medic%')
     AND EXISTS (SELECT 1 FROM public.products p WHERE p.vendor_id = vv.user_id AND COALESCE(p.price, 0) > 0)
   ORDER BY EXISTS (SELECT 1 FROM public.products p WHERE p.vendor_id = vv.user_id
                     AND COALESCE((to_jsonb(p) ->> 'requires_prescription')::BOOLEAN, FALSE)) DESC,
            vv.id
   LIMIT 1;
  v_plat := COALESCE(v_plat, 31.5204);
  v_plng := COALESCE(v_plng, 74.3587);

  -- ------------------------------------------- 1. PHARMACY ORDER WITH PRESCRIPTION
  v_key := md5('tez-demo-rx:' || v_customer)::UUID;
  IF v_vendor IS NULL THEN
    INSERT INTO tez_today_log VALUES ('prescription', 'No pharmacy store with products found — skipped.');
  ELSIF EXISTS (SELECT 1 FROM public.orders WHERE client_request_id = v_key) THEN
    INSERT INTO tez_today_log VALUES ('prescription', 'Already added earlier.');
  ELSE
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
    v_at := GREATEST(NOW() - v_slots[3], v_midnight + INTERVAL '10 minutes');

    EXECUTE 'ALTER TABLE public.orders DISABLE TRIGGER USER';
    EXECUTE 'ALTER TABLE public.vendor_orders DISABLE TRIGGER USER';
    EXECUTE 'ALTER TABLE public.order_items DISABLE TRIGGER USER';

    INSERT INTO public.orders (
      user_id, vendor_id, amount, fare, delivery_fee, subtotal_amount,
      submission_fee, coupon_discount, commission_status, payment_status, order_status, payment_method,
      prescription_status, delivery_address, delivery_lat, delivery_lng, pickup_lat, pickup_lng,
      created_at, accepted_at, preparing_at, ready_at, status_updated_at, client_request_id
    ) VALUES (
      v_customer, v_vendor, 0, v_fee, v_fee, 0,
      0, 0, 'pending', 'pending', 'ready_for_pickup', 'cod',
      'approved', v_addr, v_plat + 0.012, v_plng + 0.008, v_plat, v_plng,
      v_at, v_at + INTERVAL '6 minutes', v_at + INTERVAL '7 minutes', v_at + INTERVAL '14 minutes',
      v_at + INTERVAL '14 minutes', v_key
    ) RETURNING id INTO v_order;

    INSERT INTO public.vendor_orders (order_id, vendor_id, sub_total, status, created_at, accepted_at, preparing_at, ready_at)
    VALUES (v_order, v_vendor, 0, 'ready', v_at, v_at + INTERVAL '6 minutes', v_at + INTERVAL '7 minutes', v_at + INTERVAL '14 minutes')
    RETURNING id INTO v_vo;

    FOR v_prod IN
      SELECT p.id, p.price FROM public.products p
       WHERE p.vendor_id = v_vendor AND COALESCE(p.price, 0) > 0
       ORDER BY COALESCE((to_jsonb(p) ->> 'requires_prescription')::BOOLEAN, FALSE) DESC, p.id
       LIMIT 2
    LOOP
      INSERT INTO public.order_items (vendor_order_id, product_id, quantity, price_at_time, created_at)
      VALUES (v_vo, v_prod.id, 1, v_prod.price, v_at);
      v_sub := v_sub + v_prod.price;
    END LOOP;

    -- The customer's prescription, approved by the pharmacy before preparing.
    INSERT INTO public.prescriptions (vendor_order_id, customer_id, vendor_id, prescription_image_url,
                                      status, uploaded_at, vendor_notes, reviewed_at, reviewed_by)
    VALUES (v_vo, v_customer, v_vendor, c_rx_path, 'approved', v_at - INTERVAL '1 minute',
            'Prescription checked and approved.', v_at + INTERVAL '5 minutes', v_vendor)
    RETURNING id INTO v_rx;

    UPDATE public.vendor_orders SET sub_total = v_sub, prescription_id = v_rx, requires_prescription = TRUE WHERE id = v_vo;
    UPDATE public.orders SET subtotal_amount = v_sub, amount = v_sub + v_fee WHERE id = v_order;

    EXECUTE 'ALTER TABLE public.orders ENABLE TRIGGER USER';
    EXECUTE 'ALTER TABLE public.vendor_orders ENABLE TRIGGER USER';
    EXECUTE 'ALTER TABLE public.order_items ENABLE TRIGGER USER';

    -- Delivered by the rider through the normal triggers (money, store order,
    -- history); only emails and the pickup gate are paused, as in the seed.
    FOREACH v_trg IN ARRAY ARRAY['public.orders:trg_z_orders_rider_email',
                                 'public.vendor_orders:trg_z_vendor_orders_email',
                                 'public.orders:trg_order_pickup_gate'] LOOP
      BEGIN
        EXECUTE format('ALTER TABLE %s DISABLE TRIGGER %I', split_part(v_trg, ':', 1), split_part(v_trg, ':', 2));
      EXCEPTION WHEN OTHERS THEN NULL;
      END;
    END LOOP;

    v_done := v_at + INTERVAL '48 minutes';
    UPDATE public.orders
       SET rider_id = v_rider, rider_arrived_customer_at = v_done - INTERVAL '3 minutes', order_status = 'delivered'
     WHERE id = v_order;
    UPDATE public.orders
       SET rider_assigned_at = v_at + INTERVAL '15 minutes', rider_arrived_at = v_at + INTERVAL '24 minutes',
           picked_up_at = v_at + INTERVAL '27 minutes', in_transit_at = v_at + INTERVAL '27 minutes',
           delivered_at = v_done, status_updated_at = v_done, otp_verified_at = v_done,
           delivery_proof_url = c_proof_url, delivery_proof_lat = v_plat + 0.012, delivery_proof_lng = v_plng + 0.008,
           delivery_proof_timestamp = v_done - INTERVAL '1 minute', delivery_proof_accuracy = 8, delivery_is_mocked = FALSE
     WHERE id = v_order;
    UPDATE public.vendor_orders SET status = 'delivered'
     WHERE id = v_vo AND lower(COALESCE(status, '')) <> 'delivered';
    BEGIN
      INSERT INTO public.rider_assignments (riderid, orderid, status, offered_at, responded_at, created_at)
      VALUES (v_rider, v_order, 'completed', v_at + INTERVAL '14 minutes', v_at + INTERVAL '15 minutes', v_at + INTERVAL '14 minutes');
    EXCEPTION WHEN OTHERS THEN NULL;
    END;

    FOREACH v_trg IN ARRAY ARRAY['public.orders:trg_z_orders_rider_email',
                                 'public.vendor_orders:trg_z_vendor_orders_email',
                                 'public.orders:trg_order_pickup_gate'] LOOP
      BEGIN
        EXECUTE format('ALTER TABLE %s ENABLE TRIGGER %I', split_part(v_trg, ':', 1), split_part(v_trg, ':', 2));
      EXCEPTION WHEN OTHERS THEN NULL;
      END;
    END LOOP;

    INSERT INTO tez_today_log VALUES ('prescription',
      'Order #' || v_order || ' at ' || v_store || ', prescription #' || v_rx || ' approved, delivered today');
  END IF;

  -- ---------------------------------------- 2. MOVE EARLIER TRIPS TO TODAY
  SELECT count(*) INTO v_have FROM public.orders
   WHERE rider_id = v_rider AND public.tez_norm_status(order_status) = 'delivered' AND created_at >= v_midnight;
  v_need := GREATEST(c_today_trips - v_have, 0);

  IF v_need > 0 THEN
    EXECUTE 'ALTER TABLE public.orders DISABLE TRIGGER USER';
    EXECUTE 'ALTER TABLE public.vendor_orders DISABLE TRIGGER USER';
    FOR o IN
      SELECT x.id, x.created_at FROM public.orders x
       WHERE x.rider_id = v_rider AND public.tez_norm_status(x.order_status) = 'delivered'
         AND x.created_at < v_midnight
       ORDER BY x.created_at DESC
       LIMIT v_need
    LOOP
      v_k := v_k + 1;
      v_delta := GREATEST(NOW() - v_slots[v_k], v_midnight + make_interval(mins => 5 * v_k)) - o.created_at;

      -- every timestamp of the order and the rows that belong to it
      FOR t IN SELECT * FROM (VALUES
          ('orders',            'id::TEXT = $2'),
          ('vendor_orders',     'order_id::TEXT = $2'),
          ('order_items',       'vendor_order_id IN (SELECT vo.id FROM public.vendor_orders vo WHERE vo.order_id::TEXT = $2)'),
          ('delivery_proof',    'order_id::TEXT = $2'),
          ('delivery_otps',     'order_id::TEXT = $2'),
          ('rider_assignments', 'orderid::TEXT = $2'),
          ('reviews',           'order_id::TEXT = $2'),
          ('product_reviews',   'order_id::TEXT = $2')) AS s(tbl, cond)
      LOOP
        SELECT string_agg(format('%I = %I + $1', c.column_name, c.column_name), ', ') INTO v_set
          FROM information_schema.columns c
         WHERE c.table_schema = 'public' AND c.table_name = t.tbl
           AND c.data_type IN ('timestamp with time zone', 'timestamp without time zone');
        CONTINUE WHEN v_set IS NULL;
        BEGIN
          EXECUTE format('UPDATE public.%I SET %s WHERE %s', t.tbl, v_set, t.cond) USING v_delta, o.id::TEXT;
        EXCEPTION WHEN OTHERS THEN
          INSERT INTO tez_today_log VALUES ('move #' || o.id, t.tbl || ' skipped: ' || SQLERRM);
        END;
      END LOOP;
      INSERT INTO tez_today_log VALUES ('moved to today', 'Order #' || o.id);
    END LOOP;
    EXECUTE 'ALTER TABLE public.orders ENABLE TRIGGER USER';
    EXECUTE 'ALTER TABLE public.vendor_orders ENABLE TRIGGER USER';
  END IF;
END $$;

-- ---------------------------------------------------------------------------
-- RESULT: the rider's trips today
-- ---------------------------------------------------------------------------
SELECT step, info FROM tez_today_log
UNION ALL
SELECT 'today trip', 'Order #' || o.id || ' · ' || to_char(o.created_at AT TIME ZONE 'Asia/Karachi', 'HH24:MI')
       || ' · rider earning PKR ' || COALESCE(o.rider_earning::TEXT, '?')
  FROM public.orders o
  JOIN public.users u ON u.id = o.rider_id
 WHERE lower(u.email) = lower('TezRider@gmail.com')
   AND public.tez_norm_status(o.order_status) = 'delivered'
   AND o.created_at >= date_trunc('day', NOW() AT TIME ZONE 'Asia/Karachi') AT TIME ZONE 'Asia/Karachi';
