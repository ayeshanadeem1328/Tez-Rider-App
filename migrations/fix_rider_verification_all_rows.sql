-- ==============================================================================
-- TEZ RIDER — FIX: profile shows "Verification Rejected" for the demo rider
--
-- The e-mail TezRider@gmail.com has more than one row in public.users.
-- fix_store_rating_and_rider_ready.sql approved only the first (lowest id);
-- the profile showed another row (e.g. TR-195) that is still "rejected".
--
-- This shows every row for the e-mail (with the old rejection reason), then
-- approves every RIDER row and its submitted documents, like an admin would.
-- Nothing is deleted.
--
-- Run in Supabase SQL Editor (without RLS / as postgres). Safe to run again.
-- ==============================================================================

CREATE TEMP TABLE IF NOT EXISTS tez_fix_log (step TEXT, info TEXT);
TRUNCATE tez_fix_log;

DO $$
DECLARE
  c_rider_email TEXT := 'TezRider@gmail.com';
  c_cnic_expiry DATE := DATE '2035-01-24';
  v_admin BIGINT;
  u RECORD;
BEGIN
  SELECT id INTO v_admin FROM public.users WHERE lower(COALESCE(role, '')) = 'admin' ORDER BY id LIMIT 1;

  FOR u IN
    SELECT * FROM public.users
     WHERE lower(email) = lower(c_rider_email) ORDER BY id
  LOOP
    INSERT INTO tez_fix_log VALUES ('before #' || u.id,
      'email ' || u.email || ' · role ' || COALESCE(u.role, '-') ||
      ' · status ' || COALESCE(u.verification_status, '-') ||
      ' · orders ' || (SELECT count(*) FROM public.orders o WHERE o.rider_id = u.id) ||
      COALESCE(' · reason: ' || NULLIF(to_jsonb(u) ->> 'rejection_reason', ''), ''));

    CONTINUE WHEN lower(COALESCE(u.role, '')) <> 'rider';

    BEGIN
      IF u.cnic_expiry IS NULL THEN
        UPDATE public.users SET cnic_expiry = c_cnic_expiry WHERE id = u.id;
      END IF;

      UPDATE public.users SET verification_status = 'approved'
       WHERE id = u.id AND lower(COALESCE(verification_status, '')) NOT IN ('approved', 'verified', 'active');
      BEGIN
        EXECUTE 'UPDATE public.users SET rejection_reason = NULL WHERE id = $1' USING u.id;
      EXCEPTION WHEN undefined_column THEN NULL;
      END;

      INSERT INTO public.account_documents (user_id, doc_type, status, submitted_at)
      SELECT u.id, d.t, 'pending', NOW()
        FROM (VALUES
          ('profile_photo', COALESCE(btrim(u.profile_image), '') <> ''),
          ('cnic', COALESCE(u.cnic_front_path, '') <> '' AND COALESCE(u.cnic_back_path, '') <> ''),
          ('driving_licence', EXISTS (SELECT 1 FROM public.riders r WHERE r.userid = u.id
                                        AND COALESCE(r.licence_doc_path, '') <> '')),
          ('vehicle_registration', EXISTS (SELECT 1 FROM public.riders r WHERE r.userid = u.id
                                             AND COALESCE(r.vehicle_doc_path, '') <> ''))) AS d(t, present)
       WHERE d.present
      ON CONFLICT (user_id, doc_type) DO NOTHING;

      UPDATE public.account_documents
         SET status = 'approved', rejection_reason = NULL, reviewed_at = NOW(), reviewed_by = v_admin,
             expires_on = CASE WHEN doc_type = 'cnic' THEN COALESCE(expires_on, c_cnic_expiry) ELSE expires_on END
       WHERE user_id = u.id AND status <> 'approved';

      UPDATE public.rider_payout_accounts
         SET verification_status = 'verified', rejection_reason = NULL, verified_at = NOW(), verified_by = v_admin
       WHERE rider_user_id = u.id AND verification_status <> 'verified';

      INSERT INTO tez_fix_log VALUES ('after #' || u.id,
        'status ' || (SELECT verification_status FROM public.users WHERE id = u.id) ||
        ' · still missing: ' ||
        COALESCE(NULLIF(array_to_string(public.tez_verification_missing(u.id), ', '), ''), 'nothing') ||
        ' · ready: ' || public.tez_rider_ready(u.id)::TEXT);
    EXCEPTION WHEN OTHERS THEN
      INSERT INTO tez_fix_log VALUES ('error #' || u.id, SQLERRM);
    END;
  END LOOP;

  IF NOT EXISTS (SELECT 1 FROM tez_fix_log) THEN
    INSERT INTO tez_fix_log VALUES ('rider', 'No users row for ' || c_rider_email);
  END IF;
END $$;

SELECT step, info FROM tez_fix_log ORDER BY step DESC;
