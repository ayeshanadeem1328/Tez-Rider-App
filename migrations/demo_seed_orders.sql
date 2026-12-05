-- ==============================================================================
-- TEZ RIDER — REAL-LOOKING DATA FROM YOUR OWN ACCOUNTS
-- ------------------------------------------------------------------------------
-- What this does (Supabase -> SQL Editor -> paste the whole file -> Run):
--
--  1. The customer's EXISTING open orders ("Awaiting Confirmation" etc.) are
--     completed through the normal order triggers, exactly like the app does:
--     rider assigned, delivered, store order delivered, rider earning (90% of
--     the delivery fee), company commission (10%), payment marked paid,
--     "Order Delivered" notifications, status history.
--  2. 9 new orders for the store "Icecles" over the last 7 days, using its real
--     products and prices, completed the same way -> vendor earnings, 7-day
--     chart, top products, admin stats.
--  3. The 2 newest open orders stay "On the way" with the rider ALREADY AT THE
--     CUSTOMER -> rider app shows "Take Delivery Photo & Verify OTP".
--     The OTPs are in the customer's Notifications and in the result table.
--  4. Reviews from the real customers who received the orders: rider rating,
--     store rating and product reviews -> shown under each product
--     ("Customer Reviews" / "Store Reviews") with the customer's name.
--
-- Accounts are picked automatically (customer with the most orders, store
-- "Icecles", an approved rider). To choose them yourself fill the SETTINGS.
-- Emails to users are not sent for these changes (only in-app notifications).
--
-- Running it again does not create duplicates (it only adds missing reviews).
-- CLEANUP for the 9 new Icecles orders is at the bottom.
-- ==============================================================================

-- Reviewer names for "Store Reviews" (reviews keep the login id). First name
-- only, same as product reviews.
CREATE OR REPLACE FUNCTION public.tez_reviewer_names(p_ids TEXT[])
RETURNS TABLE (reviewer_id TEXT, name TEXT)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT a.id::TEXT,
         COALESCE(NULLIF(split_part(btrim(COALESCE(u.name, '')), ' ', 1), ''), 'Customer')
    FROM auth.users a
    JOIN public.users u ON lower(u.email) = lower(a.email)
   WHERE a.id::TEXT = ANY (COALESCE(p_ids, ARRAY[]::TEXT[]))
  UNION ALL
  -- databases where reviews.reviewer_id holds users.id
  SELECT u.id::TEXT,
         COALESCE(NULLIF(split_part(btrim(COALESCE(u.name, '')), ' ', 1), ''), 'Customer')
    FROM public.users u
   WHERE u.id::TEXT = ANY (COALESCE(p_ids, ARRAY[]::TEXT[]))
$$;
REVOKE ALL ON FUNCTION public.tez_reviewer_names(TEXT[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.tez_reviewer_names(TEXT[]) TO anon, authenticated;

-- Marks the generated Icecles orders (normally added by order_experience_migration.sql).
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS client_request_id UUID;

DROP TABLE IF EXISTS tez_demo_seed_result;
CREATE TEMP TABLE tez_demo_seed_result (
  order_id  BIGINT,
  status    TEXT,
  placed_at TIMESTAMPTZ,
  total_pkr NUMERIC,
  rider_pkr NUMERIC,
  otp       TEXT,
  note      TEXT
);

DO $$
DECLARE
  -- ---------------------------------------------------------------- SETTINGS
  c_customer_email TEXT := 'Yui@gmail.com';            -- customer ('' = auto)
  c_vendor_email   TEXT := 'aroobaahsan06@gmail.com';  -- vendor login for the 9 new orders
  c_vendor_store   TEXT := 'Icecles';                  -- used only if the email is not found ('' = skip)
  c_rider_email    TEXT := 'TezRider@gmail.com';       -- rider ('' = auto)
  c_keep_on_the_way INT := 2;          -- open orders left for the photo + OTP test
  -- -------------------------------------------------------------------------

  v_tz        TEXT := 'Asia/Karachi';
  v_customer  BIGINT;  v_customer_name TEXT;
  v_vendor    BIGINT;  v_store TEXT;
  v_rider     BIGINT;  v_rider_name TEXT;
  v_plat      DOUBLE PRECISION;  v_plng DOUBLE PRECISION;
  v_addr      TEXT;
  v_products  BIGINT[];  v_np INT := 0;
  v_seeded    BOOLEAN;

  d_days INT[]     := ARRAY[6, 5, 4, 3, 3, 2, 1, 1, 0];
  d_hour INT[]     := ARRAY[14, 20, 13, 16, 21, 19, 13, 20, 0];
  d_fee  NUMERIC[] := ARRAY[150, 180, 120, 200, 150, 170, 140, 160, 190];

  rider_notes TEXT[] := ARRAY[
    'Very polite rider, delivered on time.',
    'Fast delivery, items were well packed.',
    'Good service, called before arriving.',
    'Excellent! Came in less than 25 minutes.',
    'Rider was friendly and careful.',
    'Quick and smooth delivery.',
    'Great rider, highly recommended.'];
  store_notes TEXT[] := ARRAY[
    'Everything was fresh and well packed.',
    'Good quality, will order again.',
    'Exactly as shown in the app.',
    'Great service from the store.',
    'Good quantity for the price.',
    'Always consistent quality.',
    'Loved it, highly recommended!'];
  product_notes TEXT[] := ARRAY[
    'Really good, my family loved it.',
    'Great quality for the price.',
    'Exactly as described. Recommended.',
    'Will definitely order this again.',
    'Fresh and nicely packed.',
    'Good value for money.'];

  i INT;  k INT;  n_items INT;
  v_order BIGINT;  v_vo BIGINT;
  v_prod  BIGINT;  v_price NUMERIC;  v_qty INT;
  v_addons JSONB;  v_addons_total NUMERIC;
  v_sub   NUMERIC;  v_fee NUMERIC;  v_sfee NUMERIC;
  v_at    TIMESTAMPTZ;  v_done TIMESTAMPTZ;
  v_cfg   JSONB;  v_fee_mode TEXT := 'percentage';  v_fee_val NUMERIC := 0;
  v_otp   TEXT;
  v_left  INT;
  v_ok    BOOLEAN;
  o       RECORD;
  r       RECORD;
  v_uid   UUID;
  v_n     INT := 0;
  v_rating INT;
  v_avg   NUMERIC;
  v_trg   TEXT;
  t_order TEXT;  t_reviewer TEXT;  t_reviewee TEXT;
  v_sql   TEXT;
  v_reviewer TEXT;
BEGIN
  -- ------------------------------------------------------------------ WHO
  SELECT u.id, u.name INTO v_customer, v_customer_name
    FROM public.users u
   WHERE lower(COALESCE(u.role, '')) = 'customer'
     AND COALESCE((to_jsonb(u) ->> 'is_blocked')::BOOLEAN, FALSE) = FALSE
     AND (c_customer_email = '' OR lower(u.email) = lower(c_customer_email))
   ORDER BY (SELECT count(*) FROM public.orders x WHERE x.user_id = u.id) DESC, u.id DESC
   LIMIT 1;
  IF v_customer IS NULL THEN
    RAISE EXCEPTION 'No customer account found. Put the customer email in c_customer_email.';
  END IF;

  SELECT u.id, u.name INTO v_rider, v_rider_name
    FROM public.users u
   WHERE lower(COALESCE(u.role, '')) = 'rider'
     AND COALESCE((to_jsonb(u) ->> 'is_blocked')::BOOLEAN, FALSE) = FALSE
     AND (c_rider_email = '' OR lower(u.email) = lower(c_rider_email))
   ORDER BY (lower(COALESCE(u.verification_status, '')) = 'approved') DESC,
            EXISTS (SELECT 1 FROM public.riders rr WHERE rr.userid = u.id) DESC,
            u.id DESC
   LIMIT 1;
  IF v_rider IS NULL THEN
    RAISE EXCEPTION 'No rider account found. Put the rider email in c_rider_email.';
  END IF;

  IF c_vendor_store <> '' OR c_vendor_email <> '' THEN
    SELECT vv.user_id, vv.store_name,
           NULLIF(to_jsonb(vv) ->> 'latitude', '')::DOUBLE PRECISION,
           NULLIF(to_jsonb(vv) ->> 'longitude', '')::DOUBLE PRECISION
      INTO v_vendor, v_store, v_plat, v_plng
      FROM public.vendors vv
      JOIN public.users vu ON vu.id = vv.user_id
     WHERE (c_vendor_email <> '' AND lower(vu.email) = lower(c_vendor_email))
        OR (c_vendor_store <> '' AND vv.store_name ILIKE '%' || c_vendor_store || '%')
     ORDER BY (c_vendor_email <> '' AND lower(vu.email) = lower(c_vendor_email)) DESC, vv.id LIMIT 1;
    IF v_vendor IS NULL THEN
      RAISE EXCEPTION 'Vendor % / store "%" not found. Check c_vendor_email.', c_vendor_email, c_vendor_store;
    END IF;
    SELECT array_agg(p.id ORDER BY p.id) INTO v_products
      FROM public.products p
     WHERE p.vendor_id = v_vendor AND COALESCE(p.is_available, TRUE) AND COALESCE(p.price, 0) > 0;
    v_np := COALESCE(array_length(v_products, 1), 0);
    IF v_np = 0 THEN
      RAISE EXCEPTION 'Store "%" has no available products with a price. Add products first.', v_store;
    END IF;
  END IF;
  v_plat := COALESCE(v_plat, 31.5204);
  v_plng := COALESCE(v_plng, 74.3587);

  v_seeded := EXISTS (SELECT 1 FROM public.orders x
                       WHERE x.client_request_id = md5('tez-demo-seed:' || v_customer || ':1')::UUID);

  BEGIN
    v_cfg := public.get_platform_fee_config();
    v_fee_mode := COALESCE(v_cfg ->> 'submission_fee_mode', 'percentage');
    v_fee_val  := COALESCE((v_cfg ->> 'submission_fee_value')::NUMERIC, 0);
  EXCEPTION WHEN OTHERS THEN NULL;
  END;

  IF NOT v_seeded THEN
    -- ------------------------------------------- 2. NEW ICECLES ORDERS (placed)
    IF v_np > 0 THEN
      BEGIN
        SELECT a.address INTO v_addr FROM public.addresses a WHERE a.user_id = v_customer ORDER BY a.id LIMIT 1;
      EXCEPTION WHEN OTHERS THEN v_addr := NULL;
      END;
      v_addr := COALESCE(NULLIF(btrim(v_addr), ''),
                         (SELECT x.delivery_address FROM public.orders x
                           WHERE x.user_id = v_customer AND COALESCE(x.delivery_address, '') NOT ILIKE 'Instant TezRider%'
                             AND COALESCE(btrim(x.delivery_address), '') <> ''
                           ORDER BY x.id DESC LIMIT 1),
                         'House 21, Street 4');

      -- Written as orders that are ready at the store; the "store must be
      -- verified" / placement triggers are paused only for these inserts.
      EXECUTE 'ALTER TABLE public.orders DISABLE TRIGGER USER';
      EXECUTE 'ALTER TABLE public.vendor_orders DISABLE TRIGGER USER';
      EXECUTE 'ALTER TABLE public.order_items DISABLE TRIGGER USER';

      FOR i IN 1..9 LOOP
        v_fee := d_fee[i];
        IF d_days[i] = 0 THEN
          v_at := NOW() - INTERVAL '3 hours 10 minutes';
        ELSE
          v_at := (date_trunc('day', NOW() AT TIME ZONE v_tz) - make_interval(days => d_days[i])
                   + make_interval(hours => d_hour[i], mins => (i * 7) % 50)) AT TIME ZONE v_tz;
        END IF;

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
          v_addr, v_plat + 0.011 + (i % 4) * 0.003, v_plng + 0.009 - (i % 3) * 0.004, v_plat, v_plng,
          v_at, v_at + INTERVAL '2 minutes', v_at + INTERVAL '3 minutes', v_at + INTERVAL '12 minutes',
          v_at + INTERVAL '12 minutes', md5('tez-demo-seed:' || v_customer || ':' || i)::UUID
        ) RETURNING id INTO v_order;

        INSERT INTO public.vendor_orders (order_id, vendor_id, sub_total, status, created_at, accepted_at, preparing_at, ready_at)
        VALUES (v_order, v_vendor, 0, 'ready', v_at, v_at + INTERVAL '2 minutes',
                v_at + INTERVAL '3 minutes', v_at + INTERVAL '12 minutes')
        RETURNING id INTO v_vo;

        n_items := LEAST(v_np, 1 + (i % 3));
        v_sub := 0;
        FOR k IN 1..n_items LOOP
          v_prod := v_products[1 + ((i * 2 + k * 3) % v_np)];
          CONTINUE WHEN EXISTS (SELECT 1 FROM public.order_items oi WHERE oi.vendor_order_id = v_vo AND oi.product_id = v_prod);
          SELECT p.price INTO v_price FROM public.products p WHERE p.id = v_prod;
          v_qty := CASE WHEN k = 1 AND i % 3 = 0 THEN 2 ELSE 1 END;
          v_addons := '[]'::JSONB;  v_addons_total := 0;
          IF i % 2 = 0 THEN
            BEGIN
              SELECT jsonb_build_array(jsonb_build_object('option_id', ao.id, 'group_id', ag.id, 'group_name', ag.name,
                                                          'name', ao.name, 'price', ao.price, 'qty', 1)), ao.price
                INTO v_addons, v_addons_total
                FROM public.product_addon_groups pag
                JOIN public.addon_groups ag ON ag.id = pag.group_id AND COALESCE(ag.is_active, TRUE)
                JOIN public.addon_options ao ON ao.group_id = ag.id AND COALESCE(ao.is_available, TRUE)
               WHERE pag.product_id = v_prod
               ORDER BY pag.priority, ao.id LIMIT 1;
            EXCEPTION WHEN OTHERS THEN NULL;
            END;
            v_addons := COALESCE(v_addons, '[]'::JSONB);
            v_addons_total := COALESCE(v_addons_total, 0);
          END IF;
          INSERT INTO public.order_items (vendor_order_id, product_id, quantity, price_at_time, selected_addons, addons_total, created_at)
          VALUES (v_vo, v_prod, v_qty, v_price, v_addons, v_addons_total, v_at);
          v_sub := v_sub + v_price * v_qty + v_addons_total;
        END LOOP;

        v_sfee := CASE WHEN v_fee_val <= 0 THEN 0
                       WHEN v_fee_mode = 'fixed' THEN ROUND(v_fee_val, 2)
                       ELSE ROUND(v_sub * v_fee_val / 100.0, 2) END;
        UPDATE public.vendor_orders SET sub_total = v_sub WHERE id = v_vo;
        UPDATE public.orders SET subtotal_amount = v_sub, submission_fee = v_sfee, amount = v_sub + v_fee + v_sfee
         WHERE id = v_order;
      END LOOP;

      EXECUTE 'ALTER TABLE public.orders ENABLE TRIGGER USER';
      EXECUTE 'ALTER TABLE public.vendor_orders ENABLE TRIGGER USER';
      EXECUTE 'ALTER TABLE public.order_items ENABLE TRIGGER USER';
    END IF;

    -- ---------------------------------- 1 + 3. COMPLETE THE CUSTOMER'S ORDERS
    -- Normal order triggers run (money, store status, notifications,
    -- history). Paused only: emails, and the "rider profile complete" gate
    -- so the test rider can hold the two open deliveries.
    FOREACH v_trg IN ARRAY ARRAY['public.orders:trg_z_orders_rider_email',
                                 'public.vendor_orders:trg_z_vendor_orders_email',
                                 'public.orders:trg_order_pickup_gate'] LOOP
      BEGIN
        EXECUTE format('ALTER TABLE %s DISABLE TRIGGER %I', split_part(v_trg, ':', 1), split_part(v_trg, ':', 2));
      EXCEPTION WHEN OTHERS THEN NULL;  -- trigger not in this database
      END;
    END LOOP;

    v_left := GREATEST(c_keep_on_the_way, 0);
    FOR o IN
      SELECT x.* FROM public.orders x
       WHERE x.user_id = v_customer
         AND public.tez_norm_status(x.order_status) NOT IN
             ('delivered', 'completed', 'cancelled', 'rejected', 'refunded', 'failed', 'payment_failed')
       ORDER BY x.created_at DESC
    LOOP
      v_ok := TRUE;
      v_fee := COALESCE(NULLIF(o.fare, 0), NULLIF(o.delivery_fee, 0), 150);
      BEGIN
        -- pickup point = the store of this order (when known)
        SELECT NULLIF(to_jsonb(vv) ->> 'latitude', '')::DOUBLE PRECISION,
               NULLIF(to_jsonb(vv) ->> 'longitude', '')::DOUBLE PRECISION
          INTO v_plat, v_plng
          FROM public.vendor_orders vo JOIN public.vendors vv ON vv.user_id = vo.vendor_id
         WHERE vo.order_id::TEXT = o.id::TEXT ORDER BY vo.id LIMIT 1;

        IF v_left > 0 THEN
          -- 3. Left with the rider, standing at the customer's door.
          UPDATE public.orders
             SET rider_id = v_rider, fare = v_fee, delivery_fee = v_fee,
                 pickup_lat = COALESCE(pickup_lat, v_plat, delivery_lat),
                 pickup_lng = COALESCE(pickup_lng, v_plng, delivery_lng),
                 accepted_at = COALESCE(accepted_at, NOW() - INTERVAL '40 minutes'),
                 ready_at = COALESCE(ready_at, NOW() - INTERVAL '30 minutes'),
                 rider_assigned_at = NOW() - make_interval(mins => 28 + v_left),
                 rider_arrived_at = NOW() - INTERVAL '22 minutes',
                 picked_up_at = NOW() - INTERVAL '20 minutes',
                 rider_arrived_customer_at = NOW(),
                 order_status = 'on_the_way'
           WHERE id = o.id;
          UPDATE public.vendor_orders SET status = 'picked_up'
           WHERE order_id::TEXT = o.id::TEXT AND lower(COALESCE(status, '')) NOT IN ('cancelled', 'rejected', 'prescription_rejected');

          v_otp := (100000 + floor(random() * 900000))::INT::TEXT;
          INSERT INTO public.delivery_otps (order_id, otp_hash, expires_at, attempts, max_attempts, used_at, last_resend_at, created_at)
          VALUES (o.id, encode(sha256(convert_to(v_otp, 'UTF8')), 'hex'), NOW() + INTERVAL '24 hours', 0, 5, NULL, NOW(), NOW())
          ON CONFLICT (order_id) DO UPDATE
            SET otp_hash = EXCLUDED.otp_hash, expires_at = EXCLUDED.expires_at, attempts = 0, used_at = NULL, last_resend_at = NOW();
          PERFORM public.tez_notify(o.user_id, 'Delivery OTP',
            'Your delivery OTP is ' || v_otp || ' for order #' || o.id ||
            '. Share it with your rider only when they reach your doorstep.', 'order', o.id);
          BEGIN
            INSERT INTO public.rider_assignments (riderid, orderid, status, offered_at, responded_at, created_at)
            VALUES (v_rider, o.id, 'accepted', NOW() - INTERVAL '30 minutes', NOW() - INTERVAL '29 minutes', NOW() - INTERVAL '30 minutes');
          EXCEPTION WHEN OTHERS THEN NULL;
          END;
          INSERT INTO tez_demo_seed_result VALUES (o.id, 'on_the_way', o.created_at, o.amount, NULL, v_otp,
            'Rider is at the customer: rider app -> Take Delivery Photo & Verify OTP');
          v_left := v_left - 1;
        ELSE
          -- 1/2. Delivered (store order follows automatically).
          v_done := LEAST(NOW() - INTERVAL '5 minutes', o.created_at + INTERVAL '45 minutes');
          UPDATE public.orders
             SET rider_id = v_rider, fare = v_fee, delivery_fee = v_fee,
                 pickup_lat = COALESCE(pickup_lat, v_plat, delivery_lat),
                 pickup_lng = COALESCE(pickup_lng, v_plng, delivery_lng),
                 rider_arrived_customer_at = v_done - INTERVAL '3 minutes',
                 order_status = 'delivered'
           WHERE id = o.id;
          -- Real timeline instead of "now" for the stamps the triggers set.
          UPDATE public.orders
             SET accepted_at = COALESCE(accepted_at, o.created_at + INTERVAL '2 minutes'),
                 ready_at = COALESCE(ready_at, o.created_at + INTERVAL '12 minutes'),
                 rider_assigned_at = o.created_at + INTERVAL '13 minutes',
                 rider_arrived_at = o.created_at + INTERVAL '18 minutes',
                 picked_up_at = o.created_at + INTERVAL '20 minutes',
                 in_transit_at = o.created_at + INTERVAL '20 minutes',
                 delivered_at = v_done, status_updated_at = v_done
           WHERE id = o.id;
          UPDATE public.vendor_orders SET status = 'delivered'
           WHERE order_id::TEXT = o.id::TEXT AND lower(COALESCE(status, '')) NOT IN ('delivered', 'cancelled', 'rejected', 'prescription_rejected');
          BEGIN
            INSERT INTO public.rider_assignments (riderid, orderid, status, offered_at, responded_at, created_at)
            VALUES (v_rider, o.id, 'completed', o.created_at + INTERVAL '12 minutes',
                    o.created_at + INTERVAL '13 minutes', o.created_at + INTERVAL '12 minutes');
          EXCEPTION WHEN OTHERS THEN NULL;
          END;
          INSERT INTO tez_demo_seed_result
          SELECT x.id, 'delivered', x.created_at, x.amount, x.rider_earning, NULL,
                 CASE WHEN x.client_request_id IS NOT NULL THEN 'New ' || COALESCE(v_store, '') || ' order' ELSE 'Existing order completed' END
            FROM public.orders x WHERE x.id = o.id;
        END IF;
      EXCEPTION WHEN OTHERS THEN
        INSERT INTO tez_demo_seed_result (order_id, status, placed_at, note)
        VALUES (o.id, o.order_status, o.created_at, 'Skipped: ' || SQLERRM);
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

    BEGIN
      PERFORM public.tez_refresh_rider_availability(v_rider);
    EXCEPTION WHEN OTHERS THEN NULL;
    END;
  ELSE
    INSERT INTO tez_demo_seed_result (note)
    VALUES ('Orders were already generated earlier: only missing reviews were added.');
  END IF;

  -- ------------------------------------------------ 4. REVIEWS (real buyers)
  -- Column types of public.reviews differ between databases (TEXT / BIGINT /
  -- UUID), so values are passed as text and cast to the real column type.
  SELECT format_type(a.atttypid, a.atttypmod) INTO t_order FROM pg_attribute a
   WHERE a.attrelid = 'public.reviews'::regclass AND a.attname = 'order_id' AND NOT a.attisdropped;
  SELECT format_type(a.atttypid, a.atttypmod) INTO t_reviewer FROM pg_attribute a
   WHERE a.attrelid = 'public.reviews'::regclass AND a.attname = 'reviewer_id' AND NOT a.attisdropped;
  SELECT format_type(a.atttypid, a.atttypmod) INTO t_reviewee FROM pg_attribute a
   WHERE a.attrelid = 'public.reviews'::regclass AND a.attname = 'reviewee_id' AND NOT a.attisdropped;
  v_sql := format('INSERT INTO public.reviews (order_id, reviewer_id, reviewee_id, rating, comment, created_at) '
                  'VALUES ($1::%s, $2::%s, $3::%s, $4, $5, $6)', t_order, t_reviewer, t_reviewee);

  -- Every delivered order of every customer that has no review yet.
  FOR o IN
    SELECT x.id, x.user_id, x.rider_id, COALESCE(x.delivered_at, x.created_at) AS done_at, au.id AS uid
      FROM public.orders x
      JOIN public.users cu ON cu.id = x.user_id AND lower(COALESCE(cu.role, '')) = 'customer'
      LEFT JOIN auth.users au ON lower(au.email) = lower(cu.email)
     WHERE public.tez_norm_status(x.order_status) IN ('delivered', 'completed')
     ORDER BY x.id
  LOOP
    v_n := v_n + 1;
    v_rating := CASE WHEN v_n % 5 = 3 THEN 4 ELSE 5 END;
    -- Login id (UUID) when the column holds UUID/text, otherwise users.id.
    v_reviewer := CASE WHEN t_reviewer IN ('bigint', 'integer', 'numeric', 'smallint')
                       THEN o.user_id::TEXT ELSE o.uid::TEXT END;

    IF v_reviewer IS NOT NULL AND o.rider_id IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM public.reviews rv
                        WHERE rv.order_id::TEXT = o.id::TEXT AND rv.reviewee_id::TEXT = o.rider_id::TEXT) THEN
      BEGIN
        EXECUTE v_sql USING o.id::TEXT, v_reviewer, o.rider_id::TEXT, v_rating,
                rider_notes[1 + v_n % array_length(rider_notes, 1)], o.done_at + INTERVAL '6 minutes';
      EXCEPTION WHEN OTHERS THEN RAISE NOTICE 'Rider review for order % skipped: %', o.id, SQLERRM;
      END;
    END IF;

    IF v_reviewer IS NOT NULL THEN
      FOR r IN SELECT DISTINCT vo.vendor_id FROM public.vendor_orders vo
                WHERE vo.order_id::TEXT = o.id::TEXT AND vo.vendor_id IS NOT NULL
                  AND lower(COALESCE(vo.status, '')) = 'delivered' LOOP
        IF NOT EXISTS (SELECT 1 FROM public.reviews rv
                        WHERE rv.order_id::TEXT = o.id::TEXT AND rv.reviewee_id::TEXT = r.vendor_id::TEXT) THEN
          BEGIN
            EXECUTE v_sql USING o.id::TEXT, v_reviewer, r.vendor_id::TEXT, CASE WHEN v_n % 4 = 1 THEN 4 ELSE 5 END,
                    store_notes[1 + v_n % array_length(store_notes, 1)], o.done_at + INTERVAL '7 minutes';
          EXCEPTION WHEN OTHERS THEN RAISE NOTICE 'Store review for order % skipped: %', o.id, SQLERRM;
          END;
        END IF;
      END LOOP;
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

  -- Riders' average rating (ranking + profile)
  BEGIN
    IF EXISTS (SELECT 1 FROM information_schema.columns
                WHERE table_schema = 'public' AND table_name = 'riders' AND column_name = 'rating') THEN
      FOR r IN SELECT DISTINCT x.rider_id FROM public.orders x WHERE x.rider_id IS NOT NULL LOOP
        SELECT round(avg(rating)::NUMERIC, 2) INTO v_avg FROM public.reviews WHERE reviewee_id::TEXT = r.rider_id::TEXT;
        IF v_avg IS NOT NULL THEN
          EXECUTE 'UPDATE public.riders SET rating = $1 WHERE userid = $2' USING v_avg, r.rider_id;
        END IF;
      END LOOP;
    END IF;
  EXCEPTION WHEN OTHERS THEN NULL;
  END;

  INSERT INTO tez_demo_seed_result (note) VALUES (
    'Customer: ' || COALESCE(v_customer_name, '') || ' (#' || v_customer || ')  |  Rider: ' ||
    COALESCE(v_rider_name, '') || ' (#' || v_rider || ')' ||
    COALESCE('  |  Store: ' || v_store || ' (#' || v_vendor || ')', ''));
END;
$$;

SELECT * FROM tez_demo_seed_result ORDER BY order_id NULLS LAST;


-- ==============================================================================
-- CLEANUP of the 9 generated Icecles orders (completed existing orders and
-- reviews are kept). Select the lines below without "-- " and run them.
-- ==============================================================================
-- DELETE FROM public.reviews r USING public.orders o
--  WHERE r.order_id::TEXT = o.id::TEXT
--    AND EXISTS (SELECT 1 FROM generate_series(1, 9) g
--                 WHERE o.client_request_id = md5('tez-demo-seed:' || o.user_id || ':' || g)::UUID);
-- DELETE FROM public.orders o
--  WHERE EXISTS (SELECT 1 FROM generate_series(1, 9) g
--                 WHERE o.client_request_id = md5('tez-demo-seed:' || o.user_id || ':' || g)::UUID);
