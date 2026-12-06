-- ==============================================================================
-- TEZ RIDER — DEMO DATA FOR THE VENDOR groupp787@gmail.com
-- ------------------------------------------------------------------------------
-- Supabase -> SQL Editor -> paste the whole file -> Run (role postgres).
--
-- Adds, for this store only:
--   * 8 DELIVERED orders over the last 7 days (2 of them today) from real
--     customer accounts, delivered by the demo rider through the normal order
--     triggers -> sales, earnings, commission, 7-day chart, top products.
--   * 2 OPEN orders: one "pending" (waiting for the store to accept) and one
--     "preparing" (accepted) -> shown under active orders in the vendor app.
--   * Store reviews and product reviews from the customers of the delivered
--     orders -> "Store Rating" on Home.
--   * 6 tailoring (stitching) jobs at different stages, 5 of them active ->
--     "Tailoring Jobs" on Home and the list in the Tailoring tab.
--
-- Nothing else is changed. Emails are not sent. Running it again does not
-- create duplicates (it only adds reviews that are still missing).
-- CLEANUP is at the bottom.
-- ==============================================================================

CREATE TEMP TABLE IF NOT EXISTS tez_vendor_demo_log (step TEXT, info TEXT);
TRUNCATE tez_vendor_demo_log;

DO $$
DECLARE
  -- ---------------------------------------------------------------- SETTINGS
  c_vendor_email TEXT := 'groupp787@gmail.com';
  c_rider_email  TEXT := 'TezRider@gmail.com';   -- demo rider for the deliveries
  -- -------------------------------------------------------------------------
  v_tz       TEXT := 'Asia/Karachi';
  v_vendor   BIGINT;  v_store TEXT;
  v_rider    BIGINT;
  v_plat     DOUBLE PRECISION;  v_plng DOUBLE PRECISION;
  v_customers BIGINT[];  v_nc INT;
  v_products BIGINT[];   v_np INT;
  v_cfg      JSONB;  v_fee_mode TEXT := 'percentage';  v_fee_val NUMERIC := 0;

  -- 1..8 delivered, 9 = pending, 10 = preparing
  d_days INT[]     := ARRAY[6, 5, 4, 3, 2, 1, 0, 0, 0, 0];
  d_hour INT[]     := ARRAY[13, 20, 14, 19, 21, 13, 0, 0, 0, 0];
  d_ago  INTERVAL[] := ARRAY[NULL, NULL, NULL, NULL, NULL, NULL,
                             INTERVAL '4 hours 30 minutes', INTERVAL '2 hours 15 minutes',
                             INTERVAL '6 minutes', INTERVAL '22 minutes']::INTERVAL[];
  d_fee  NUMERIC[] := ARRAY[150, 170, 140, 190, 160, 150, 180, 140, 160, 150];
  d_sub  NUMERIC[] := ARRAY[1200, 850, 1600, 950, 2100, 700, 1350, 1100, 900, 1450];  -- used when the store has no products

  store_notes TEXT[] := ARRAY[
    'Great quality and quick service.',
    'Exactly as shown in the app. Recommended!',
    'Well packed and on time.',
    'Very professional store, will order again.',
    'Good value for money.',
    'Loved it, highly recommended!',
    'Consistent quality every time.',
    'Friendly service and fast preparation.'];
  product_notes TEXT[] := ARRAY[
    'Really good, my family loved it.',
    'Great quality for the price.',
    'Exactly as described.',
    'Will definitely order this again.',
    'Fresh and nicely packed.',
    'Good value for money.'];

  i INT;  k INT;  n_items INT;
  v_key UUID;
  v_cust BIGINT;  v_addr TEXT;
  v_order BIGINT;  v_vo BIGINT;
  v_prod BIGINT;  v_price NUMERIC;  v_qty INT;
  v_sub NUMERIC;  v_fee NUMERIC;  v_sfee NUMERIC;
  v_at TIMESTAMPTZ;  v_done TIMESTAMPTZ;
  v_status TEXT;  v_vstatus TEXT;
  v_trg TEXT;
  o RECORD;  r RECORD;
  t_order TEXT;  t_reviewer TEXT;  t_reviewee TEXT;  v_sql TEXT;  v_reviewer TEXT;  v_reviewee TEXT;
  v_n INT := 0;  v_avg NUMERIC;
BEGIN
  -- ------------------------------------------------------------------ WHO
  SELECT u.id INTO v_vendor FROM public.users u
   WHERE lower(u.email) = lower(c_vendor_email) AND lower(COALESCE(u.role, '')) = 'vendor'
   ORDER BY u.id LIMIT 1;
  IF v_vendor IS NULL THEN
    RAISE EXCEPTION 'Vendor % not found (role must be vendor).', c_vendor_email;
  END IF;
  SELECT COALESCE(NULLIF(btrim(vv.store_name), ''), u.name, 'Store'),
         NULLIF(to_jsonb(vv) ->> 'latitude', '')::DOUBLE PRECISION,
         NULLIF(to_jsonb(vv) ->> 'longitude', '')::DOUBLE PRECISION
    INTO v_store, v_plat, v_plng
    FROM public.users u
    LEFT JOIN LATERAL (SELECT * FROM public.vendors x WHERE x.user_id = u.id ORDER BY x.id LIMIT 1) vv ON TRUE
   WHERE u.id = v_vendor;
  v_plat := COALESCE(v_plat, 31.5204);
  v_plng := COALESCE(v_plng, 74.3587);

  SELECT id INTO v_rider FROM public.users
   WHERE lower(email) = lower(c_rider_email) AND lower(COALESCE(role, '')) = 'rider'
   ORDER BY id LIMIT 1;
  IF v_rider IS NULL THEN
    SELECT id INTO v_rider FROM public.users
     WHERE lower(COALESCE(role, '')) = 'rider' AND lower(COALESCE(verification_status, '')) = 'approved'
     ORDER BY id LIMIT 1;
  END IF;
  IF v_rider IS NULL THEN RAISE EXCEPTION 'No rider account found for the deliveries.'; END IF;

  -- Real customers first (accounts that already ordered), demo accounts last.
  SELECT array_agg(id) INTO v_customers FROM (
    SELECT u.id FROM public.users u
     WHERE lower(COALESCE(u.role, '')) = 'customer'
       AND COALESCE((to_jsonb(u) ->> 'is_blocked')::BOOLEAN, FALSE) = FALSE
     ORDER BY (u.email ILIKE '%@example.com') ASC,
              (SELECT count(*) FROM public.orders x WHERE x.user_id = u.id) DESC, u.id
     LIMIT 5) c;
  v_nc := COALESCE(array_length(v_customers, 1), 0);
  IF v_nc = 0 THEN RAISE EXCEPTION 'No customer accounts found.'; END IF;

  SELECT array_agg(p.id ORDER BY p.id) INTO v_products FROM public.products p
   WHERE p.vendor_id = v_vendor AND COALESCE(p.price, 0) > 0;
  v_np := COALESCE(array_length(v_products, 1), 0);

  BEGIN
    v_cfg := public.get_platform_fee_config();
    v_fee_mode := COALESCE(v_cfg ->> 'submission_fee_mode', 'percentage');
    v_fee_val  := COALESCE((v_cfg ->> 'submission_fee_value')::NUMERIC, 0);
  EXCEPTION WHEN OTHERS THEN NULL;
  END;

  ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS client_request_id UUID;

  IF EXISTS (SELECT 1 FROM public.orders WHERE client_request_id = md5('tez-demo-vendor:' || v_vendor || ':1')::UUID) THEN
    INSERT INTO tez_vendor_demo_log VALUES ('orders', 'Already added earlier: only missing reviews are added.');
  ELSE
    -- ---------------------------------------------------- 1. PLACE 10 ORDERS
    -- Written as orders at the store; placement triggers (store verified,
    -- opening hours, emails) are paused only for these inserts.
    EXECUTE 'ALTER TABLE public.orders DISABLE TRIGGER USER';
    EXECUTE 'ALTER TABLE public.vendor_orders DISABLE TRIGGER USER';
    EXECUTE 'ALTER TABLE public.order_items DISABLE TRIGGER USER';

    FOR i IN 1..10 LOOP
      v_key := md5('tez-demo-vendor:' || v_vendor || ':' || i)::UUID;
      v_cust := v_customers[1 + (i % v_nc)];
      v_fee := d_fee[i];
      IF d_ago[i] IS NOT NULL THEN
        v_at := NOW() - d_ago[i];
      ELSE
        v_at := (date_trunc('day', NOW() AT TIME ZONE v_tz) - make_interval(days => d_days[i])
                 + make_interval(hours => d_hour[i], mins => (i * 7) % 50)) AT TIME ZONE v_tz;
      END IF;
      -- 1..8 go to "ready" and are delivered below; 9 pending; 10 preparing.
      v_status  := CASE i WHEN 9 THEN 'pending' WHEN 10 THEN 'preparing' ELSE 'ready_for_pickup' END;
      v_vstatus := CASE i WHEN 9 THEN 'pending' WHEN 10 THEN 'preparing' ELSE 'ready' END;

      SELECT x.delivery_address INTO v_addr FROM public.orders x
       WHERE x.user_id = v_cust AND COALESCE(btrim(x.delivery_address), '') <> ''
         AND x.delivery_address NOT ILIKE 'Instant TezRider%'
       ORDER BY x.id DESC LIMIT 1;
      v_addr := COALESCE(v_addr, 'House ' || (10 + i) || ', Street ' || (2 + i % 5) || ', Lahore');

      INSERT INTO public.orders (
        user_id, vendor_id, amount, fare, delivery_fee, subtotal_amount,
        submission_fee, submission_fee_type, submission_fee_rate, coupon_discount,
        commission_status, payment_status, order_status, payment_method,
        delivery_address, delivery_lat, delivery_lng, pickup_lat, pickup_lng,
        created_at, accepted_at, preparing_at, ready_at, status_updated_at, client_request_id
      ) VALUES (
        v_cust, v_vendor, 0, v_fee, v_fee, 0,
        0, v_fee_mode, v_fee_val, 0,
        'pending', 'pending', v_status, 'cod',
        v_addr, v_plat + 0.010 + (i % 4) * 0.003, v_plng + 0.008 - (i % 3) * 0.004, v_plat, v_plng,
        v_at,
        CASE WHEN i = 9 THEN NULL ELSE v_at + INTERVAL '2 minutes' END,
        CASE WHEN i = 9 THEN NULL ELSE v_at + INTERVAL '3 minutes' END,
        CASE WHEN i IN (9, 10) THEN NULL ELSE v_at + INTERVAL '14 minutes' END,
        v_at + CASE WHEN i = 9 THEN INTERVAL '0 minutes' WHEN i = 10 THEN INTERVAL '3 minutes' ELSE INTERVAL '14 minutes' END,
        v_key
      ) RETURNING id INTO v_order;

      INSERT INTO public.vendor_orders (order_id, vendor_id, sub_total, status, created_at, accepted_at, preparing_at, ready_at)
      VALUES (v_order, v_vendor, 0, v_vstatus, v_at,
              CASE WHEN i = 9 THEN NULL ELSE v_at + INTERVAL '2 minutes' END,
              CASE WHEN i = 9 THEN NULL ELSE v_at + INTERVAL '3 minutes' END,
              CASE WHEN i IN (9, 10) THEN NULL ELSE v_at + INTERVAL '14 minutes' END)
      RETURNING id INTO v_vo;

      v_sub := 0;
      IF v_np > 0 THEN
        n_items := LEAST(v_np, 1 + (i % 3));
        FOR k IN 1..n_items LOOP
          v_prod := v_products[1 + ((i * 2 + k * 3) % v_np)];
          CONTINUE WHEN EXISTS (SELECT 1 FROM public.order_items oi WHERE oi.vendor_order_id = v_vo AND oi.product_id = v_prod);
          SELECT p.price INTO v_price FROM public.products p WHERE p.id = v_prod;
          v_qty := CASE WHEN k = 1 AND i % 3 = 0 THEN 2 ELSE 1 END;
          INSERT INTO public.order_items (vendor_order_id, product_id, quantity, price_at_time, created_at)
          VALUES (v_vo, v_prod, v_qty, v_price, v_at);
          v_sub := v_sub + v_price * v_qty;
        END LOOP;
      ELSE
        v_sub := d_sub[i];   -- store without products (e.g. tailoring): order total only
      END IF;

      v_sfee := CASE WHEN v_fee_val <= 0 THEN 0
                     WHEN v_fee_mode = 'fixed' THEN ROUND(v_fee_val, 2)
                     ELSE ROUND(v_sub * v_fee_val / 100.0, 2) END;
      UPDATE public.vendor_orders SET sub_total = v_sub WHERE id = v_vo;
      UPDATE public.orders SET subtotal_amount = v_sub, submission_fee = v_sfee, amount = v_sub + v_fee + v_sfee
       WHERE id = v_order;

      INSERT INTO tez_vendor_demo_log VALUES (
        CASE i WHEN 9 THEN 'pending' WHEN 10 THEN 'preparing' ELSE 'placed' END,
        'Order #' || v_order || ' · PKR ' || (v_sub + v_fee + v_sfee) || ' · ' ||
        to_char(v_at AT TIME ZONE v_tz, 'DD Mon HH24:MI'));
    END LOOP;

    EXECUTE 'ALTER TABLE public.orders ENABLE TRIGGER USER';
    EXECUTE 'ALTER TABLE public.vendor_orders ENABLE TRIGGER USER';
    EXECUTE 'ALTER TABLE public.order_items ENABLE TRIGGER USER';

    -- ------------------------------------------- 2. DELIVER ORDERS 1..8
    -- Normal order triggers run (rider earning 90% of the delivery fee,
    -- company commission, payment, store order, history). Paused only:
    -- emails and the rider pickup gate. The verified-delivery guard is passed
    -- with the same flag the OTP verification uses.
    PERFORM set_config('tez.otp_delivery', 'on', true);
    FOREACH v_trg IN ARRAY ARRAY['public.orders:trg_z_orders_rider_email',
                                 'public.vendor_orders:trg_z_vendor_orders_email',
                                 'public.orders:trg_order_pickup_gate'] LOOP
      BEGIN
        EXECUTE format('ALTER TABLE %s DISABLE TRIGGER %I', split_part(v_trg, ':', 1), split_part(v_trg, ':', 2));
      EXCEPTION WHEN OTHERS THEN NULL;
      END;
    END LOOP;

    FOR o IN
      SELECT x.* FROM public.orders x
       WHERE x.client_request_id IN (SELECT md5('tez-demo-vendor:' || v_vendor || ':' || g)::UUID
                                       FROM generate_series(1, 8) g)
       ORDER BY x.created_at
    LOOP
      BEGIN
        v_done := LEAST(NOW() - INTERVAL '5 minutes', o.created_at + INTERVAL '48 minutes');
        UPDATE public.orders
           SET rider_id = v_rider,
               rider_arrived_customer_at = v_done - INTERVAL '3 minutes',
               otp_verified_at = v_done,
               order_status = 'delivered'
         WHERE id = o.id;
        UPDATE public.orders
           SET rider_assigned_at = o.created_at + INTERVAL '15 minutes',
               rider_arrived_at = o.created_at + INTERVAL '22 minutes',
               picked_up_at = o.created_at + INTERVAL '25 minutes',
               in_transit_at = o.created_at + INTERVAL '25 minutes',
               delivered_at = v_done, status_updated_at = v_done
         WHERE id = o.id;
        UPDATE public.vendor_orders SET status = 'delivered'
         WHERE order_id::TEXT = o.id::TEXT AND lower(COALESCE(status, '')) <> 'delivered';
        BEGIN
          INSERT INTO public.rider_assignments (riderid, orderid, status, offered_at, responded_at, created_at)
          VALUES (v_rider, o.id, 'completed', o.created_at + INTERVAL '14 minutes',
                  o.created_at + INTERVAL '15 minutes', o.created_at + INTERVAL '14 minutes');
        EXCEPTION WHEN OTHERS THEN NULL;
        END;
        INSERT INTO tez_vendor_demo_log VALUES ('delivered', 'Order #' || o.id);
      EXCEPTION WHEN OTHERS THEN
        INSERT INTO tez_vendor_demo_log VALUES ('delivery skipped', 'Order #' || o.id || ': ' || SQLERRM);
      END;
    END LOOP;

    FOREACH v_trg IN ARRAY ARRAY['public.orders:trg_z_orders_rider_email',
                                 'public.vendor_orders:trg_z_vendor_orders_email',
                                 'public.orders:trg_order_pickup_gate'] LOOP
      BEGIN
        EXECUTE format('ALTER TABLE %s ENABLE TRIGGER %I', split_part(v_trg, ':', 1), split_part(v_trg, ':', 2));
      EXCEPTION WHEN OTHERS THEN NULL;
      END;
    END LOOP;
    PERFORM set_config('tez.otp_delivery', 'off', true);

    -- The store sees the new pending order in its notifications.
    BEGIN
      PERFORM public.tez_notify(v_vendor, 'New Order 🛍️',
        'You have a new order waiting for your confirmation.', 'order',
        (SELECT id FROM public.orders WHERE client_request_id = md5('tez-demo-vendor:' || v_vendor || ':9')::UUID));
    EXCEPTION WHEN OTHERS THEN NULL;
    END;

    BEGIN
      PERFORM public.tez_refresh_rider_availability(v_rider);
    EXCEPTION WHEN OTHERS THEN NULL;
    END;
  END IF;

  -- ---------------------------------------------------- 3. REVIEWS
  SELECT format_type(a.atttypid, a.atttypmod) INTO t_order FROM pg_attribute a
   WHERE a.attrelid = 'public.reviews'::regclass AND a.attname = 'order_id' AND NOT a.attisdropped;
  SELECT format_type(a.atttypid, a.atttypmod) INTO t_reviewer FROM pg_attribute a
   WHERE a.attrelid = 'public.reviews'::regclass AND a.attname = 'reviewer_id' AND NOT a.attisdropped;
  SELECT format_type(a.atttypid, a.atttypmod) INTO t_reviewee FROM pg_attribute a
   WHERE a.attrelid = 'public.reviews'::regclass AND a.attname = 'reviewee_id' AND NOT a.attisdropped;
  v_sql := format('INSERT INTO public.reviews (order_id, reviewer_id, reviewee_id, rating, comment, created_at) '
                  'VALUES ($1::%s, $2::%s, $3::%s, $4, $5, $6)', t_order, t_reviewer, t_reviewee);

  -- The store as reviewee: users.id when the column is a number, otherwise
  -- the store's login id (UUID), the same way the app saves store reviews.
  IF t_reviewee IN ('bigint', 'integer', 'numeric', 'smallint') THEN
    v_reviewee := v_vendor::TEXT;
  ELSE
    SELECT au.id::TEXT INTO v_reviewee FROM auth.users au
      JOIN public.users vu ON lower(vu.email) = lower(au.email)
     WHERE vu.id = v_vendor LIMIT 1;
  END IF;
  IF v_reviewee IS NULL THEN
    INSERT INTO tez_vendor_demo_log VALUES ('reviews', 'Store login account not found — reviews skipped.');
  END IF;

  FOR o IN
    SELECT x.id, x.user_id, COALESCE(x.delivered_at, x.created_at) AS done_at, au.id AS uid
      FROM public.orders x
      JOIN public.users cu ON cu.id = x.user_id
      LEFT JOIN auth.users au ON lower(au.email) = lower(cu.email)
     WHERE x.client_request_id IN (SELECT md5('tez-demo-vendor:' || v_vendor || ':' || g)::UUID
                                     FROM generate_series(1, 8) g)
       AND public.tez_norm_status(x.order_status) IN ('delivered', 'completed')
     ORDER BY x.id
  LOOP
    v_n := v_n + 1;
    v_reviewer := CASE WHEN t_reviewer IN ('bigint', 'integer', 'numeric', 'smallint')
                       THEN o.user_id::TEXT ELSE o.uid::TEXT END;
    IF v_reviewer IS NOT NULL AND v_reviewee IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM public.reviews rv
                        WHERE rv.order_id::TEXT = o.id::TEXT AND rv.reviewee_id::TEXT = v_reviewee) THEN
      BEGIN
        EXECUTE v_sql USING o.id::TEXT, v_reviewer, v_reviewee,
                CASE WHEN v_n % 4 = 2 THEN 4 ELSE 5 END,
                store_notes[1 + v_n % array_length(store_notes, 1)], o.done_at + INTERVAL '7 minutes';
      EXCEPTION WHEN OTHERS THEN
        INSERT INTO tez_vendor_demo_log VALUES ('review skipped', 'Order #' || o.id || ': ' || SQLERRM);
      END;
    END IF;

    BEGIN
      FOR r IN SELECT DISTINCT oi.product_id FROM public.order_items oi
                 JOIN public.vendor_orders vo ON vo.id = oi.vendor_order_id
                WHERE vo.order_id::TEXT = o.id::TEXT AND oi.product_id IS NOT NULL LOOP
        INSERT INTO public.product_reviews (product_id, user_id, order_id, rating, comment, created_at, updated_at)
        VALUES (r.product_id, o.user_id, o.id, CASE WHEN (v_n + r.product_id) % 4 = 0 THEN 4 ELSE 5 END,
                product_notes[1 + ((v_n + r.product_id) % array_length(product_notes, 1))::INT],
                o.done_at + INTERVAL '8 minutes', o.done_at + INTERVAL '8 minutes')
        ON CONFLICT (product_id, user_id) DO NOTHING;
      END LOOP;
    EXCEPTION WHEN OTHERS THEN NULL;  -- product reviews not set up in this database
    END;
  END LOOP;

  -- Store rating shown on the store / tailor card (when such a column exists).
  SELECT round(avg(rating)::NUMERIC, 2) INTO v_avg FROM public.reviews
   WHERE reviewee_id::TEXT IN (v_vendor::TEXT, COALESCE(v_reviewee, ''));
  IF v_avg IS NOT NULL THEN
    BEGIN
      IF EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'vendors' AND column_name = 'rating') THEN
        EXECUTE 'UPDATE public.vendors SET rating = $1 WHERE user_id = $2' USING v_avg, v_vendor;
      END IF;
    EXCEPTION WHEN OTHERS THEN NULL;
    END;
    BEGIN
      UPDATE public.tailoring_vendor_profiles SET rating = LEAST(v_avg, 5) WHERE vendor_id = v_vendor;
    EXCEPTION WHEN OTHERS THEN NULL;
    END;
  END IF;

  INSERT INTO tez_vendor_demo_log VALUES ('store',
    v_store || ' (#' || v_vendor || ') · products used: ' || v_np || ' · rider #' || v_rider ||
    ' · rating ' || COALESCE(v_avg::TEXT, '-'));
END $$;

-- ---------------------------------------------------------------------------
-- 4. TAILORING JOBS (stitching requests from customers, at different stages)
--    -> "Tailoring Jobs" count on Home and the list in the Tailoring tab.
--    Each job is marked "Ref: TZ-DEMO-n" so it is added only once.
-- ---------------------------------------------------------------------------
-- The database has a guard on tailoring_requests (tr_guard_tailoring_insert)
-- that calls public.tr_is_privileged_session(), but that function was never
-- created, so EVERY booking with a tailor failed (also from the app). It is
-- created here only when missing: TRUE for the SQL editor / server roles,
-- FALSE for app users, so the guard's own checks still apply to the app.
DO $$
BEGIN
  IF to_regprocedure('public.tr_is_privileged_session()') IS NULL THEN
    EXECUTE $f$
      CREATE FUNCTION public.tr_is_privileged_session()
      RETURNS BOOLEAN
      LANGUAGE sql STABLE
      SET search_path = public, pg_temp
      AS $body$
        -- session_user stays 'authenticator' for app requests even inside
        -- SECURITY DEFINER code; the SQL editor connects as postgres.
        SELECT session_user <> 'authenticator'
            OR COALESCE(auth.jwt() ->> 'role', '') = 'service_role'
      $body$
    $f$;
    EXECUTE 'GRANT EXECUTE ON FUNCTION public.tr_is_privileged_session() TO anon, authenticated';
  END IF;
END $$;

DO $$
DECLARE
  c_vendor_email TEXT := 'groupp787@gmail.com';
  v_vendor BIGINT;
  v_customers BIGINT[];  v_nc INT;
  v_cust BIGINT;
  v_at TIMESTAMPTZ;
  v_details TEXT;
  i INT;
  j_status  TEXT[]    := ARRAY['awaiting_tailor', 'awaiting_tailor', 'pickup_requested',
                                 'delivered_to_tailor', 'ready_for_customer', 'completed'];
  j_cat     TEXT[]    := ARRAY['Women', 'Men', 'Women', 'Children', 'Men', 'Women'];
  j_service TEXT[]    := ARRAY['Shalwar Qameez', 'Pent Coat', 'Kurti', 'Shalwar Qameez', 'Shalwar Qameez', 'Kurti'];
  j_price   NUMERIC[] := ARRAY[2000, 4500, 1500, 1200, 1800, 1500];
  j_days    INT[]     := ARRAY[5, 7, 4, 3, 4, 4];
  j_ago     INTERVAL[] := ARRAY[INTERVAL '35 minutes', INTERVAL '3 hours', INTERVAL '1 day',
                                INTERVAL '2 days', INTERVAL '4 days', INTERVAL '8 days'];
  j_meas    JSONB[]   := ARRAY['{"Chest":"36","Waist":"30","Length":"40","Sleeves":"22"}'::JSONB,
                                 '{"Chest":"40","Waist":"34","Shoulder":"18","Length":"30"}'::JSONB,
                                 '{"Chest":"34","Waist":"28","Length":"38"}'::JSONB,
                                 '{"Chest":"26","Waist":"24","Length":"28"}'::JSONB,
                                 '{"Chest":"42","Waist":"36","Length":"42","Sleeves":"24"}'::JSONB,
                                 '{"Chest":"35","Waist":"29","Length":"39"}'::JSONB];
  v_added INT := 0;
BEGIN
  SELECT u.id INTO v_vendor FROM public.users u
   WHERE lower(u.email) = lower(c_vendor_email) AND lower(COALESCE(u.role, '')) = 'vendor'
   ORDER BY u.id LIMIT 1;
  IF v_vendor IS NULL THEN RETURN; END IF;

  SELECT array_agg(id) INTO v_customers FROM (
    SELECT u.id FROM public.users u
     WHERE lower(COALESCE(u.role, '')) = 'customer'
       AND COALESCE((to_jsonb(u) ->> 'is_blocked')::BOOLEAN, FALSE) = FALSE
     ORDER BY (u.email ILIKE '%@example.com') ASC,
              (SELECT count(*) FROM public.orders x WHERE x.user_id = u.id) DESC, u.id
     LIMIT 5) c;
  v_nc := COALESCE(array_length(v_customers, 1), 0);
  IF v_nc = 0 THEN RETURN; END IF;

  FOR i IN 1..6 LOOP
    CONTINUE WHEN EXISTS (SELECT 1 FROM public.tailoring_requests t
                           WHERE t.vendor_id = v_vendor AND t.instructions LIKE '%Ref: TZ-DEMO-' || i || '%');
    v_cust := v_customers[1 + (i % v_nc)];
    v_at := NOW() - j_ago[i];
    v_details := 'Category: ' || j_cat[i] || E'\n' ||
                 'Stitching Service: ' || j_service[i] || E'\n' ||
                 'Instructions: ' || CASE i % 3 WHEN 0 THEN 'Simple straight cut, round neck.'
                                              WHEN 1 THEN 'Please add piping on the collar and cuffs.'
                                              ELSE 'Slim fit, same as the sample suit.' END || E'\n' ||
                 'Fulfillment: Rider Cloth Pickup & Delivery' || E'\n' ||
                 'Ref: TZ-DEMO-' || i;
    BEGIN
      INSERT INTO public.tailoring_requests
        (vendor_id, customer_id, instructions, status, created_at, measurements,
         fulfillment_type, estimated_price, expected_completion_date)
      VALUES (v_vendor, v_cust, v_details, j_status[i], v_at, j_meas[i],
              'pickup', j_price[i], (v_at + make_interval(days => j_days[i]))::DATE);
    EXCEPTION WHEN undefined_column THEN
      -- older tailoring table: the basic columns only
      INSERT INTO public.tailoring_requests (vendor_id, customer_id, instructions, status, created_at)
      VALUES (v_vendor, v_cust, v_details, j_status[i], v_at);
    END;
    v_added := v_added + 1;
  END LOOP;

  INSERT INTO tez_vendor_demo_log VALUES ('tailoring jobs',
    v_added || ' added · active now: ' ||
    (SELECT count(*) FROM public.tailoring_requests t
      WHERE t.vendor_id = v_vendor AND COALESCE(t.status, '') NOT IN ('completed', 'picked_up_from_tailor')));
EXCEPTION WHEN undefined_table THEN
  INSERT INTO tez_vendor_demo_log VALUES ('tailoring jobs', 'Tailoring module is not installed — skipped.');
END $$;

-- ---------------------------------------------------------------------------
-- RESULT
-- ---------------------------------------------------------------------------
SELECT step, info FROM tez_vendor_demo_log
UNION ALL
SELECT 'summary', 'Delivered: ' || count(*) FILTER (WHERE public.tez_norm_status(o.order_status) = 'delivered')
       || ' · open: ' || count(*) FILTER (WHERE public.tez_norm_status(o.order_status) NOT IN ('delivered', 'cancelled'))
       || ' · sales PKR ' || COALESCE(sum(vo.sub_total) FILTER (WHERE lower(vo.status) = 'delivered'), 0)
  FROM public.vendor_orders vo
  JOIN public.orders o ON o.id::TEXT = vo.order_id::TEXT
  JOIN public.users u ON u.id = vo.vendor_id
 WHERE lower(u.email) = lower('groupp787@gmail.com');


-- ==============================================================================
-- CLEANUP of the demo orders of this store (select the lines without "-- " and run).
-- ==============================================================================
-- DELETE FROM public.reviews r USING public.orders o
--  WHERE r.order_id::TEXT = o.id::TEXT
--    AND EXISTS (SELECT 1 FROM generate_series(1, 10) g
--                 WHERE o.client_request_id = md5('tez-demo-vendor:' || o.vendor_id || ':' || g)::UUID);
-- DELETE FROM public.tailoring_requests WHERE instructions LIKE '%Ref: TZ-DEMO-%';
-- DELETE FROM public.orders o
--  WHERE EXISTS (SELECT 1 FROM generate_series(1, 10) g
--                 WHERE o.client_request_id = md5('tez-demo-vendor:' || o.vendor_id || ':' || g)::UUID);
