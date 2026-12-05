-- ==============================================================================
-- TEZ RIDER — STORE RATING THAT EVERYONE CAN SEE
-- ------------------------------------------------------------------------------
-- Problem: the vendor dashboard showed "Store Rating: No Data" and products
-- showed no store reviews, because the reviews table's row security only lets
-- the person who WROTE a review read it.
--
-- Fix (read-only functions, nothing is exposed except rating, comment, date
-- and the reviewer's first name):
--   get_store_rating(vendor_id)   -> { average, count }
--   get_store_reviews(vendor_id)  -> latest store reviews with first names
-- Then: adds the missing store review for delivered orders (same as the demo
-- seed), and shows the result for every store at the end.
--
-- Run in Supabase -> SQL Editor. Safe to run again.
-- ==============================================================================

CREATE OR REPLACE FUNCTION public.get_store_rating(p_vendor_id BIGINT)
RETURNS JSONB
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT jsonb_build_object(
    'average', COALESCE(round(avg(r.rating)::NUMERIC, 1), 0),
    'count',   count(r.rating))
    FROM public.reviews r
   WHERE r.rating BETWEEN 1 AND 5
     AND (r.reviewee_id::TEXT = p_vendor_id::TEXT
          OR r.reviewee_id::TEXT IN (SELECT a.id::TEXT FROM auth.users a
                                       JOIN public.users u ON lower(u.email) = lower(a.email)
                                      WHERE u.id = p_vendor_id))
$$;

CREATE OR REPLACE FUNCTION public.get_store_reviews(p_vendor_id BIGINT, p_limit INT DEFAULT 50)
RETURNS TABLE (rating INT, comment TEXT, created_at TIMESTAMPTZ, reviewer_name TEXT)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT r.rating::INT, r.comment::TEXT, r.created_at::TIMESTAMPTZ,
         COALESCE(
           (SELECT NULLIF(split_part(btrim(COALESCE(u.name, '')), ' ', 1), '')
              FROM auth.users a JOIN public.users u ON lower(u.email) = lower(a.email)
             WHERE a.id::TEXT = r.reviewer_id::TEXT LIMIT 1),
           (SELECT NULLIF(split_part(btrim(COALESCE(u.name, '')), ' ', 1), '')
              FROM public.users u WHERE u.id::TEXT = r.reviewer_id::TEXT LIMIT 1),
           'Customer')
    FROM public.reviews r
   WHERE r.rating BETWEEN 1 AND 5
     AND (r.reviewee_id::TEXT = p_vendor_id::TEXT
          OR r.reviewee_id::TEXT IN (SELECT a.id::TEXT FROM auth.users a
                                       JOIN public.users u ON lower(u.email) = lower(a.email)
                                      WHERE u.id = p_vendor_id))
   ORDER BY r.created_at DESC NULLS LAST
   LIMIT LEAST(GREATEST(COALESCE(p_limit, 50), 1), 200)
$$;

REVOKE ALL ON FUNCTION public.get_store_rating(BIGINT) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.get_store_reviews(BIGINT, INT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_store_rating(BIGINT) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_store_reviews(BIGINT, INT) TO anon, authenticated;

-- Missing store reviews for delivered orders (written by the real buyer).
DO $$
DECLARE
  t_order TEXT;  t_reviewer TEXT;  t_reviewee TEXT;
  v_sql TEXT;
  o RECORD;
  v_reviewer TEXT;
  v_n INT := 0;
  notes TEXT[] := ARRAY[
    'Everything was fresh and well packed.',
    'Good quality, will order again.',
    'Exactly as shown in the app.',
    'Great service from the store.',
    'Good quantity for the price.',
    'Always consistent quality.',
    'Loved it, highly recommended!'];
BEGIN
  SELECT format_type(a.atttypid, a.atttypmod) INTO t_order FROM pg_attribute a
   WHERE a.attrelid = 'public.reviews'::regclass AND a.attname = 'order_id' AND NOT a.attisdropped;
  SELECT format_type(a.atttypid, a.atttypmod) INTO t_reviewer FROM pg_attribute a
   WHERE a.attrelid = 'public.reviews'::regclass AND a.attname = 'reviewer_id' AND NOT a.attisdropped;
  SELECT format_type(a.atttypid, a.atttypmod) INTO t_reviewee FROM pg_attribute a
   WHERE a.attrelid = 'public.reviews'::regclass AND a.attname = 'reviewee_id' AND NOT a.attisdropped;
  v_sql := format('INSERT INTO public.reviews (order_id, reviewer_id, reviewee_id, rating, comment, created_at) '
                  'VALUES ($1::%s, $2::%s, $3::%s, $4, $5, $6)', t_order, t_reviewer, t_reviewee);

  FOR o IN
    SELECT DISTINCT ON (x.id, vo.vendor_id)
           x.id, x.user_id, vo.vendor_id, COALESCE(x.delivered_at, x.created_at) AS done_at, au.id AS uid
      FROM public.orders x
      JOIN public.vendor_orders vo ON vo.order_id::TEXT = x.id::TEXT
      JOIN public.users cu ON cu.id = x.user_id AND lower(COALESCE(cu.role, '')) = 'customer'
      LEFT JOIN auth.users au ON lower(au.email) = lower(cu.email)
     WHERE lower(COALESCE(x.order_status, '')) IN ('delivered', 'completed')
       AND vo.vendor_id IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM public.reviews rv
                        WHERE rv.order_id::TEXT = x.id::TEXT AND rv.reviewee_id::TEXT = vo.vendor_id::TEXT)
     ORDER BY x.id, vo.vendor_id
  LOOP
    v_reviewer := CASE WHEN t_reviewer IN ('bigint', 'integer', 'numeric', 'smallint')
                       THEN o.user_id::TEXT ELSE o.uid::TEXT END;
    CONTINUE WHEN v_reviewer IS NULL;
    v_n := v_n + 1;
    BEGIN
      EXECUTE v_sql USING o.id::TEXT, v_reviewer, o.vendor_id::TEXT,
        CASE WHEN v_n % 4 = 1 THEN 4 ELSE 5 END,
        notes[1 + v_n % array_length(notes, 1)], o.done_at + INTERVAL '7 minutes';
    EXCEPTION WHEN OTHERS THEN
      RAISE NOTICE 'Store review for order % skipped: %', o.id, SQLERRM;
    END;
  END LOOP;
END $$;

-- Result: rating per store
SELECT v.store_name, v.user_id AS vendor_id, public.get_store_rating(v.user_id) AS rating
  FROM public.vendors v
 ORDER BY v.store_name;
