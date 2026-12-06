-- When Admin approves a rider / vendor account, the documents and payout account
-- that are still "pending" are approved with it. Before this, the app tried to
-- approve them with separate RPCs; when those were refused the account was
-- approved but the banner kept saying "waiting for Admin verification" and the
-- store / rider never became ready.
--
-- Safe: tez_users_guard (profile_verification_migration.sql) reverts any change
-- of verification_status that does not come from Admin, so this trigger only
-- runs for a real Admin approval. Rejected or expired documents are NOT touched.
-- Safe to run more than once.

CREATE OR REPLACE FUNCTION public.tez_approve_pending_items(p_user BIGINT)
RETURNS VOID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  BEGIN
    UPDATE public.account_documents
       SET status = 'approved', rejection_reason = NULL, reviewed_at = NOW(),
           replacement_allowed_until = NULL, replacement_requested_at = NULL
     WHERE user_id = p_user
       AND status = 'pending'
       AND (expires_on IS NULL OR expires_on >= CURRENT_DATE);
  EXCEPTION WHEN undefined_table OR undefined_column THEN NULL;
  END;
  BEGIN
    UPDATE public.rider_payout_accounts
       SET verification_status = 'verified', rejection_reason = NULL, verified_at = NOW()
     WHERE rider_user_id = p_user AND verification_status = 'pending';
  EXCEPTION WHEN undefined_table OR undefined_column THEN NULL;
  END;
  BEGIN
    UPDATE public.vendor_payout_accounts
       SET verification_status = 'verified', rejection_reason = NULL, verified_at = NOW()
     WHERE vendor_user_id = p_user AND verification_status = 'pending';
  EXCEPTION WHEN undefined_table OR undefined_column THEN NULL;
  END;
END;
$$;
REVOKE ALL ON FUNCTION public.tez_approve_pending_items(BIGINT) FROM PUBLIC;

CREATE OR REPLACE FUNCTION public.tez_users_approval_cascade()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF lower(COALESCE(NEW.role, '')) IN ('rider', 'vendor')
     AND lower(COALESCE(NEW.verification_status, '')) = 'approved'
     AND lower(COALESCE(OLD.verification_status, '')) IS DISTINCT FROM 'approved' THEN
    PERFORM public.tez_approve_pending_items(NEW.id);
  END IF;
  RETURN NULL;
END;
$$;

DROP TRIGGER IF EXISTS trg_z_users_approval_cascade ON public.users;
CREATE TRIGGER trg_z_users_approval_cascade
  AFTER UPDATE OF verification_status ON public.users
  FOR EACH ROW EXECUTE FUNCTION public.tez_users_approval_cascade();

-- Accounts Admin already approved, whose items are still pending (fixes them now).
SELECT public.tez_approve_pending_items(u.id)
  FROM public.users u
 WHERE lower(COALESCE(u.role, '')) IN ('rider', 'vendor')
   AND lower(COALESCE(u.verification_status, '')) = 'approved';

-- Check: every rider / vendor that is still not ready, and why.
-- An empty result means everyone approved by Admin is ready.
SELECT u.id, u.email, u.role, u.verification_status,
       public.tez_payout_status(u.id) AS payout_status,
       (SELECT string_agg(d.doc_type || '=' || d.status, ', ')
          FROM public.account_documents d WHERE d.user_id = u.id) AS documents,
       public.tez_verification_missing(u.id) AS missing
  FROM public.users u
 WHERE lower(COALESCE(u.role, '')) IN ('rider', 'vendor')
   AND NOT CASE lower(u.role) WHEN 'rider' THEN public.tez_rider_ready(u.id)
                              ELSE public.tez_vendor_ready(u.id) END
 ORDER BY u.id;
