-- ==============================================================================
-- TEZ RIDER — STORE RATING FOR "Icecles"
-- ------------------------------------------------------------------------------
-- Supabase -> SQL Editor -> paste the whole file -> Run (role postgres).
--
-- Adds a store review (4-5 stars, with a comment) from the customer of every
-- DELIVERED order of the store that has no store review yet -> "Store Rating"
-- on the vendor Home and "Store Reviews" in the app.
-- The reviewee is the store's login id (UUID) when reviews.reviewee_id is a
-- UUID — the same way the app saves store reviews (earlier demo files used the
-- numeric id, so those reviews were skipped).
-- Nothing else is changed. Running it again adds nothing twice.
-- ==============================================================================

CREATE TEMP TABLE IF NOT EXISTS tez_rating_log (step TEXT, info TEXT);
TRUNCATE tez_rating_log;

DO $$
DECLARE
  -- ---------------------------------------------------------------- SETTINGS
  c_vendor_email TEXT := 'aroobaahsan06@gmail.com';  -- Icecles login
  c_store_name   TEXT := 'Icecles';                  -- used if the email is not found
  -- -------------------------------------------------------------------------
  v_vendor BIGINT;  v_store TEXT;
  t_order TEXT;  t_reviewer TEXT;  t_reviewee TEXT;
  v_sql TEXT;  v_reviewer TEXT;  v_reviewee TEXT;
  v_n INT := 0;  v_added INT := 0;  v_avg NUMERIC;  v_count INT;
  o RECORD;
  notes TEXT[] := ARRAY[
    'Delicious ice cream, perfectly frozen on arrival.',
    'Great flavours and quick service.',
    'Well packed, nothing melted. Loved it!',
    'Kids loved it, will order again.',
    'Fresh and creamy, highly recommended.',
    'Good quantity for the price.',
    'Exactly as shown in the app.',
    'Always consistent quality from Icecles.'];
BEGIN
  -- ------------------------------------------------------------------ STORE
  SELECT vv.user_id, vv.store_name INTO v_vendor, v_store
    FROM public.vendors vv
    JOIN public.users vu ON vu.id = vv.user_id
   WHERE lower(vu.email) = lower(c_vendor_email)
      OR vv.store_name ILIKE '%' || c_store_name || '%'
   ORDER BY (lower(vu.email) = lower(c_vendor_email)) DESC, vv.id
   LIMIT 1;
  IF v_vendor IS NULL THEN
    SELECT u.id, u.name INTO v_vendor, v_store FROM public.users u
     WHERE lower(u.email) = lower(c_vendor_email) AND lower(COALESCE(u.role, '')) = 'vendor'
     ORDER BY u.id LIMIT 1;
  END IF;
  IF v_vendor IS NULL THEN
    RAISE EXCEPTION 'Store "%" / % not found.', c_store_name, c_vendor_email;
  END IF;

  -- ------------------------------------------------------- COLUMN TYPES
  SELECT format_type(a.atttypid, a.atttypmod) INTO t_order FROM pg_attribute a
   WHERE a.attrelid = 'public.reviews'::regclass AND a.attname = 'order_id' AND NOT a.attisdropped;
  SELECT format_type(a.atttypid, a.atttypmod) INTO t_reviewer FROM pg_attribute a
   WHERE a.attrelid = 'public.reviews'::regclass AND a.attname = 'reviewer_id' AND NOT a.attisdropped;
  SELECT format_type(a.atttypid, a.atttypmod) INTO t_reviewee FROM pg_attribute a
   WHERE a.attrelid = 'public.reviews'::regclass AND a.attname = 'reviewee_id' AND NOT a.attisdropped;
  v_sql := format('INSERT INTO public.reviews (order_id, reviewer_id, reviewee_id, rating, comment, created_at) '
                  'VALUES ($1::%s, $2::%s, $3::%s, $4, $5, $6)', t_order, t_reviewer, t_reviewee);

  IF t_reviewee IN ('bigint', 'integer', 'numeric', 'smallint') THEN
    v_reviewee := v_vendor::TEXT;
  ELSE
    SELECT au.id::TEXT INTO v_reviewee FROM auth.users au
      JOIN public.users vu ON lower(vu.email) = lower(au.email)
     WHERE vu.id = v_vendor LIMIT 1;
  END IF;
  IF v_reviewee IS NULL THEN
    RAISE EXCEPTION 'The login account of store #% was not found.', v_vendor;
  END IF;

  -- ------------------------------------------------- DELIVERED ORDERS
  FOR o IN
    SELECT DISTINCT ON (x.id) x.id, x.user_id,
           COALESCE(x.delivered_at, x.created_at) AS done_at, au.id AS uid
      FROM public.vendor_orders vo
      JOIN public.orders x ON x.id::TEXT = vo.order_id::TEXT
      JOIN public.users cu ON cu.id = x.user_id AND lower(COALESCE(cu.role, '')) = 'customer'
      LEFT JOIN auth.users au ON lower(au.email) = lower(cu.email)
     WHERE vo.vendor_id = v_vendor
       AND lower(COALESCE(vo.status, '')) = 'delivered'
     ORDER BY x.id
  LOOP
    v_n := v_n + 1;
    v_reviewer := CASE WHEN t_reviewer IN ('bigint', 'integer', 'numeric', 'smallint')
                       THEN o.user_id::TEXT ELSE o.uid::TEXT END;
    CONTINUE WHEN v_reviewer IS NULL;
    CONTINUE WHEN EXISTS (SELECT 1 FROM public.reviews rv
                           WHERE rv.order_id::TEXT = o.id::TEXT
                             AND rv.reviewee_id::TEXT IN (v_reviewee, v_vendor::TEXT));
    BEGIN
      EXECUTE v_sql USING o.id::TEXT, v_reviewer, v_reviewee,
              CASE WHEN v_n % 5 = 3 THEN 4 ELSE 5 END,
              notes[1 + v_n % array_length(notes, 1)], o.done_at + INTERVAL '7 minutes';
      v_added := v_added + 1;
    EXCEPTION WHEN OTHERS THEN
      INSERT INTO tez_rating_log VALUES ('review skipped', 'Order #' || o.id || ': ' || SQLERRM);
    END;
  END LOOP;

  -- ----------------------------------------------------- STORE RATING
  SELECT round(avg(rating)::NUMERIC, 2), count(*) INTO v_avg, v_count FROM public.reviews
   WHERE reviewee_id::TEXT IN (v_reviewee, v_vendor::TEXT);
  IF v_avg IS NOT NULL THEN
    BEGIN
      IF EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'vendors' AND column_name = 'rating') THEN
        EXECUTE 'UPDATE public.vendors SET rating = $1 WHERE user_id = $2' USING v_avg, v_vendor;
      END IF;
    EXCEPTION WHEN OTHERS THEN NULL;
    END;
  END IF;

  INSERT INTO tez_rating_log VALUES ('store',
    COALESCE(v_store, 'Store') || ' (#' || v_vendor || ') · delivered orders: ' || v_n ||
    ' · reviews added now: ' || v_added || ' · total reviews: ' || COALESCE(v_count, 0) ||
    ' · rating ' || COALESCE(v_avg::TEXT, '-'));
  IF v_n = 0 THEN
    INSERT INTO tez_rating_log VALUES ('note',
      'This store has no delivered orders yet. Run demo_seed_orders.sql first, then this file again.');
  END IF;
END $$;

SELECT step, info FROM tez_rating_log;
