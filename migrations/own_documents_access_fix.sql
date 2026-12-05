-- ==============================================================================
-- TEZ RIDER — LET RIDERS / VENDORS VIEW THEIR OWN VERIFICATION DOCUMENTS
-- ------------------------------------------------------------------------------
-- Root cause: CNIC photos taken during sign-up are stored under
-- "signup_<timestamp>/…" (the account id does not exist yet), but the read
-- policies of the private cnic-documents bucket only allowed "user_<id>/…".
-- So a rider could not open their own CNIC (the app showed a lock), while
-- admins could. This adds: the signed-in user may read the exact files that
-- their own profile points to. Nobody else gains access; the bucket stays
-- private and customers still cannot see any document.
-- Run AFTER migrations/profile_verification_migration.sql. Idempotent.
-- ==============================================================================

BEGIN;

CREATE OR REPLACE FUNCTION public.tez_owns_document(p_name TEXT)
RETURNS BOOLEAN
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.users u
     WHERE u.id::TEXT IN (SELECT x::TEXT FROM public.tez_app_user_ids() x)
       AND p_name IN (COALESCE(u.cnic_front_path, ''), COALESCE(u.cnic_back_path, ''))
  ) OR EXISTS (
    SELECT 1 FROM public.riders r
     WHERE r.userid::TEXT IN (SELECT x::TEXT FROM public.tez_app_user_ids() x)
       AND COALESCE(to_jsonb(r) ->> 'vehicle_doc_path', '') = p_name
  ) OR EXISTS (
    SELECT 1 FROM public.vendors v
     WHERE v.user_id::TEXT IN (SELECT x::TEXT FROM public.tez_app_user_ids() x)
       AND COALESCE(to_jsonb(v) ->> 'business_doc_path', '') = p_name
  )
$$;
REVOKE ALL ON FUNCTION public.tez_owns_document(TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.tez_owns_document(TEXT) TO authenticated;

-- Permissive read: admins, the owner's folder, or the owner's own files.
DROP POLICY IF EXISTS tez_docs_read_admin_or_own ON storage.objects;
CREATE POLICY tez_docs_read_admin_or_own ON storage.objects FOR SELECT TO authenticated
  USING (bucket_id = 'cnic-documents'
         AND (public.tez_is_admin()
              OR split_part(name, '/', 1) IN (SELECT 'user_' || id::TEXT FROM public.tez_app_user_ids() AS t(id))
              OR public.tez_owns_document(name)));

-- Restrictive guard keeps everyone else out of the bucket.
DROP POLICY IF EXISTS tez_docs_guard_read ON storage.objects;
CREATE POLICY tez_docs_guard_read ON storage.objects AS RESTRICTIVE FOR SELECT
  USING (bucket_id <> 'cnic-documents'
         OR public.tez_is_admin()
         OR split_part(name, '/', 1) IN (SELECT 'user_' || id::TEXT FROM public.tez_app_user_ids() AS t(id))
         OR public.tez_owns_document(name));

COMMIT;
