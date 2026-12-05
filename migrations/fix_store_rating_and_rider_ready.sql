-- ==============================================================================
-- TEZ RIDER — STORE RATING FROM PRODUCT REVIEWS + DEMO RIDER FULLY VERIFIED
-- ------------------------------------------------------------------------------
-- 1. Store rating: no row was ever saved in the "reviews" table for a store,
--    but customers' product reviews exist. The store rating / store reviews
--    now count BOTH: store reviews and the reviews of the store's products.
-- 2. Demo rider (c_rider_email): the "Complete Your Profile" banner listed
--      CNIC expiry date, Payout account, Driving licence waiting for Admin.
--    This fills the CNIC expiry from the uploaded card, approves the
--    submitted documents, and verifies (or adds) the payout account.
--
-- Run in Supabase -> SQL Editor. Safe to run again. The last table shows the
-- result (store ratings + what, if anything, the rider still misses).
-- ==============================================================================

-- ---------------------------------------------------------------------------
-- 1. STORE RATING = store reviews + product reviews of the store
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.tez_store_review_rows(p_vendor_id BIGINT)
RETURNS TABLE (rating INT, comment TEXT, created_at TIMESTAMPTZ, reviewer_name TEXT)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  -- Store reviews (reviews table; reviewee = vendor users.id or auth uuid)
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
  UNION ALL
  -- Reviews of this store's products
  SELECT pr.rating::INT, pr.comment::TEXT, COALESCE(pr.updated_at, pr.created_at)::TIMESTAMPTZ,
         COALESCE(NULLIF(split_part(btrim(COALESCE(u.name, '')), ' ', 1), ''), 'Customer')
    FROM public.product_reviews pr
    JOIN public.products p ON p.id = pr.product_id
    LEFT JOIN public.users u ON u.id = pr.user_id
   WHERE p.vendor_id::TEXT = p_vendor_id::TEXT
     AND pr.rating BETWEEN 1 AND 5
$$;
REVOKE ALL ON FUNCTION public.tez_store_review_rows(BIGINT) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.get_store_rating(p_vendor_id BIGINT)
RETURNS JSONB
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT jsonb_build_object(
    'average', COALESCE(round(avg(x.rating)::NUMERIC, 1), 0),
    'count',   count(x.rating))
    FROM public.tez_store_review_rows(p_vendor_id) x
$$;

CREATE OR REPLACE FUNCTION public.get_store_reviews(p_vendor_id BIGINT, p_limit INT DEFAULT 50)
RETURNS TABLE (rating INT, comment TEXT, created_at TIMESTAMPTZ, reviewer_name TEXT)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT x.rating, x.comment, x.created_at, x.reviewer_name
    FROM public.tez_store_review_rows(p_vendor_id) x
   ORDER BY x.created_at DESC NULLS LAST
   LIMIT LEAST(GREATEST(COALESCE(p_limit, 50), 1), 200)
$$;

REVOKE ALL ON FUNCTION public.get_store_rating(BIGINT) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.get_store_reviews(BIGINT, INT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_store_rating(BIGINT) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_store_reviews(BIGINT, INT) TO anon, authenticated;

-- ---------------------------------------------------------------------------
-- 2. DEMO RIDER READY
-- ---------------------------------------------------------------------------
CREATE TEMP TABLE IF NOT EXISTS tez_fix_log (step TEXT, info TEXT);
TRUNCATE tez_fix_log;

DO $$
DECLARE
  c_rider_email TEXT := 'TezRider@gmail.com';
  c_cnic_expiry DATE := DATE '2035-01-24';   -- "Date of Expiry" printed on the uploaded CNIC
  v_user  public.users%ROWTYPE;
  v_admin BIGINT;
  v_phone TEXT;
BEGIN
  SELECT * INTO v_user FROM public.users
   WHERE lower(email) = lower(c_rider_email) ORDER BY id LIMIT 1;
  IF NOT FOUND THEN
    INSERT INTO tez_fix_log VALUES ('rider', 'Not found: ' || c_rider_email);
    RETURN;
  END IF;
  SELECT id INTO v_admin FROM public.users WHERE lower(COALESCE(role, '')) = 'admin' ORDER BY id LIMIT 1;

  -- CNIC expiry (only when empty)
  IF v_user.cnic_expiry IS NULL THEN
    UPDATE public.users SET cnic_expiry = c_cnic_expiry WHERE id = v_user.id;
    INSERT INTO tez_fix_log VALUES ('cnic_expiry', 'set to ' || c_cnic_expiry);
  END IF;

  -- Account approved
  UPDATE public.users SET verification_status = 'approved'
   WHERE id = v_user.id AND lower(COALESCE(verification_status, '')) NOT IN ('approved', 'verified', 'active');

  -- Submitted documents approved (and rows for files that are on the profile)
  INSERT INTO public.account_documents (user_id, doc_type, status, submitted_at)
  SELECT v_user.id, d.t, 'pending', NOW()
    FROM (VALUES
      ('profile_photo', COALESCE(btrim(v_user.profile_image), '') <> ''),
      ('cnic', COALESCE(v_user.cnic_front_path, '') <> '' AND COALESCE(v_user.cnic_back_path, '') <> ''),
      ('driving_licence', EXISTS (SELECT 1 FROM public.riders r WHERE r.userid = v_user.id
                                    AND COALESCE(r.licence_doc_path, '') <> '')),
      ('vehicle_registration', EXISTS (SELECT 1 FROM public.riders r WHERE r.userid = v_user.id
                                         AND COALESCE(r.vehicle_doc_path, '') <> ''))) AS d(t, present)
   WHERE d.present
  ON CONFLICT (user_id, doc_type) DO NOTHING;

  UPDATE public.account_documents
     SET status = 'approved', rejection_reason = NULL, reviewed_at = NOW(), reviewed_by = v_admin,
         expires_on = CASE WHEN doc_type = 'cnic' THEN COALESCE(expires_on, c_cnic_expiry) ELSE expires_on END
   WHERE user_id = v_user.id AND status <> 'approved';
  -- An approved CNIC row without an expiry date gets the card's date as well.
  UPDATE public.account_documents SET expires_on = c_cnic_expiry
   WHERE user_id = v_user.id AND doc_type = 'cnic' AND expires_on IS NULL;
  INSERT INTO tez_fix_log VALUES ('documents', 'all submitted documents approved');

  -- Payout account: verify the one entered in the app; add a JazzCash
  -- account on the rider's own name + phone only if none exists.
  IF EXISTS (SELECT 1 FROM public.rider_payout_accounts WHERE rider_user_id = v_user.id) THEN
    UPDATE public.rider_payout_accounts
       SET verification_status = 'verified', rejection_reason = NULL, verified_at = NOW(), verified_by = v_admin
     WHERE rider_user_id = v_user.id;
    INSERT INTO tez_fix_log VALUES ('payout', 'existing account verified');
  ELSE
    v_phone := regexp_replace(COALESCE(v_user.phone, ''), '\D', '', 'g');
    IF length(v_phone) BETWEEN 6 AND 34 THEN
      INSERT INTO public.rider_payout_accounts
             (rider_user_id, method, account_title, account_number, verification_status, verified_at, verified_by)
      VALUES (v_user.id, 'jazzcash', left(COALESCE(NULLIF(btrim(v_user.name), ''), 'Tez Rider'), 80),
              v_phone, 'verified', NOW(), v_admin);
      INSERT INTO tez_fix_log VALUES ('payout', 'JazzCash ' || v_phone || ' added and verified');
    ELSE
      INSERT INTO tez_fix_log VALUES ('payout', 'no phone number — add the payout account in the app');
    END IF;
  END IF;

  -- Tell the rider's app (the banner refreshes on a new notification)
  BEGIN
    PERFORM public.tez_notify(v_user.id, 'Account Verified',
      'Your documents and payout account are verified. You can now take deliveries.', 'account', NULL::BIGINT);
  EXCEPTION WHEN OTHERS THEN
    BEGIN
      INSERT INTO public.notifications (user_id, title, message)
      VALUES (v_user.id, 'Account Verified',
              'Your documents and payout account are verified. You can now take deliveries.');
    EXCEPTION WHEN OTHERS THEN NULL;  -- the banner also refreshes every 30 s
    END;
  END;

  INSERT INTO tez_fix_log VALUES ('rider still missing',
    COALESCE(NULLIF(array_to_string(public.tez_verification_missing(v_user.id), ', '), ''), 'nothing'));
  INSERT INTO tez_fix_log VALUES ('documents not approved',
    COALESCE(NULLIF(array_to_string(public.tez_documents_pending(v_user.id), ', '), ''), 'none'));
  INSERT INTO tez_fix_log VALUES ('rider ready', public.tez_rider_ready(v_user.id)::TEXT);
EXCEPTION WHEN OTHERS THEN
  INSERT INTO tez_fix_log VALUES ('rider error', SQLERRM);
END $$;

-- ---------------------------------------------------------------------------
-- RESULT
-- ---------------------------------------------------------------------------
SELECT step, info FROM tez_fix_log
UNION ALL
SELECT 'store rating: ' || v.store_name, public.get_store_rating(v.user_id)::TEXT
  FROM public.vendors v
 WHERE (public.get_store_rating(v.user_id) ->> 'count')::INT > 0;
