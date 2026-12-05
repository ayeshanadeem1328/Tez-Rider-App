-- ==============================================================================
-- TEZ RIDER — ONE "APPROVE" VERIFIES EVERYTHING THE USER SUBMITTED
-- ------------------------------------------------------------------------------
-- Problem: Admin approved a vendor / rider, but their profile photo, CNIC and
-- payout account stayed "waiting for Admin verification", so the store could
-- not receive orders and the rider could not take deliveries.
--
-- Fix:
--   1. admin_review_account(approve = true) now also approves every required
--      document that is SUBMITTED and still pending (not expired, not
--      rejected) and a submitted payout account, then approves the account.
--      Missing items still block approval, exactly as before.
--   2. One-off: accounts Admin ALREADY approved get their pending documents /
--      payout account approved now (with the usual notification).
--
-- Run AFTER verification_documents_and_settlement_migration.sql and
-- vendor_cnic_required_migration.sql. Safe to run again.
-- ==============================================================================

-- Approve what the user submitted (pending only). Returns how many items.
CREATE OR REPLACE FUNCTION public.tez_approve_submitted_items(p_user_id BIGINT, p_admin BIGINT)
RETURNS INT
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  d RECORD;
  v_n INT := 0;
  v_rows INT := 0;
BEGIN
  FOR d IN
    SELECT ad.doc_type
      FROM public.users u
     CROSS JOIN LATERAL unnest(public.tez_required_documents(u.role)) AS req(t)
      JOIN public.account_documents ad ON ad.user_id = u.id AND ad.doc_type = req.t
     WHERE u.id = p_user_id
       AND ad.status = 'pending'
       AND (ad.expires_on IS NULL OR ad.expires_on >= CURRENT_DATE)
  LOOP
    UPDATE public.account_documents
       SET status = 'approved', rejection_reason = NULL, reviewed_at = NOW(), reviewed_by = p_admin,
           replacement_allowed_until = NULL, replacement_requested_at = NULL,
           expiry_warned_at = NULL, expired_notified_at = NULL
     WHERE user_id = p_user_id AND doc_type = d.doc_type;
    PERFORM public.tez_log_verification(p_user_id, 'DOC_APPROVED', 'pending', 'approved', d.doc_type);
    v_n := v_n + 1;
  END LOOP;

  BEGIN
    UPDATE public.rider_payout_accounts
       SET verification_status = 'verified', rejection_reason = NULL, verified_at = NOW(), verified_by = p_admin
     WHERE rider_user_id = p_user_id AND lower(COALESCE(verification_status, 'pending')) = 'pending';
    GET DIAGNOSTICS v_rows = ROW_COUNT;
    v_n := v_n + v_rows;
  EXCEPTION WHEN undefined_table OR undefined_column THEN NULL;
  END;
  BEGIN
    UPDATE public.vendor_payout_accounts
       SET verification_status = 'verified', rejection_reason = NULL, verified_at = NOW(), verified_by = p_admin
     WHERE vendor_user_id = p_user_id AND lower(COALESCE(verification_status, 'pending')) = 'pending';
    GET DIAGNOSTICS v_rows = ROW_COUNT;
    v_n := v_n + v_rows;
  EXCEPTION WHEN undefined_table OR undefined_column THEN NULL;
  END;

  RETURN v_n;
END;
$$;
REVOKE ALL ON FUNCTION public.tez_approve_submitted_items(BIGINT, BIGINT) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.admin_review_account(p_user_id BIGINT, p_approve BOOLEAN, p_reason TEXT DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  u RECORD;
  v_missing TEXT[];
  v_docs TEXT[];
  v_to TEXT;
  v_reason TEXT := NULLIF(btrim(COALESCE(p_reason, '')), '');
BEGIN
  IF NOT public.tez_is_admin() THEN
    RETURN jsonb_build_object('success', false, 'message', 'Admin access required.');
  END IF;
  SELECT * INTO u FROM public.users WHERE id = p_user_id FOR UPDATE;
  IF NOT FOUND OR lower(COALESCE(u.role, '')) NOT IN ('rider', 'vendor') THEN
    RETURN jsonb_build_object('success', false, 'message', 'Rider or vendor account not found.');
  END IF;
  IF NOT COALESCE(p_approve, FALSE) AND v_reason IS NULL THEN
    RETURN jsonb_build_object('success', false, 'message', 'A rejection reason is required.');
  END IF;
  IF COALESCE(p_approve, FALSE) THEN
    v_missing := public.tez_verification_missing(u.id);
    IF cardinality(v_missing) > 0 THEN
      RETURN jsonb_build_object('success', false, 'missing', to_jsonb(v_missing),
        'message', 'Cannot approve: required items are missing (' || array_to_string(v_missing, ', ') || ').');
    END IF;
    -- Admin reviewed the submission: approve the submitted documents + payout.
    PERFORM public.tez_approve_submitted_items(u.id, public.tez_app_user_id('admin'));
    v_docs := public.tez_documents_pending(u.id);
    IF cardinality(v_docs) > 0 THEN
      RETURN jsonb_build_object('success', false, 'documents_pending', to_jsonb(v_docs),
        'message', 'Cannot approve: these documents are not submitted, rejected or expired (' || array_to_string(v_docs, ', ') || ').');
    END IF;
  END IF;

  v_to := CASE WHEN p_approve THEN 'approved' ELSE 'rejected' END;
  UPDATE public.users
     SET verification_status = v_to,
         rejection_reason = CASE WHEN p_approve THEN NULL ELSE v_reason END,
         reviewed_at = NOW(),
         reviewed_by = public.tez_app_user_id('admin')
   WHERE id = u.id;
  PERFORM public.tez_log_verification(u.id, CASE WHEN p_approve THEN 'APPROVED' ELSE 'REJECTED' END,
                                      u.verification_status, v_to, v_reason);
  PERFORM public.tez_enforce_rider_offline(u.id);
  PERFORM public.tez_notify(u.id,
    CASE WHEN p_approve THEN 'Profile Verified ✅' ELSE 'Verification Not Approved' END,
    CASE WHEN p_approve
      THEN 'Your ' || u.role || ' account has been approved. Sign in to start using Tez Rider.'
      ELSE 'Your verification was not approved. Reason: ' || v_reason || '. Please correct it and resubmit.'
    END, 'account', NULL);
  RETURN jsonb_build_object('success', true, 'status', v_to, 'message', 'Account ' || v_to || '.');
END;
$$;
GRANT EXECUTE ON FUNCTION public.admin_review_account(BIGINT, BOOLEAN, TEXT) TO authenticated;

-- One-off: accounts Admin already approved, whose items are still pending.
DO $$
DECLARE
  r RECORD;
BEGIN
  FOR r IN
    SELECT u.id, u.role FROM public.users u
     WHERE lower(COALESCE(u.role, '')) IN ('rider', 'vendor')
       AND lower(COALESCE(u.verification_status, '')) IN ('approved', 'verified', 'active')
  LOOP
    IF public.tez_approve_submitted_items(r.id, NULL) > 0 THEN
      PERFORM public.tez_notify(r.id, 'Profile Verified ✅',
        'Your documents have been verified by Admin. Your ' || r.role || ' account is ready.', 'account', NULL);
    END IF;
  END LOOP;
END $$;
