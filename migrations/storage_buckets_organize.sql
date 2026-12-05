-- ==============================================================================
-- TEZ RIDER — STORAGE ORGANISED BY DOCUMENT TYPE + CATEGORY IMAGES
-- ------------------------------------------------------------------------------
-- 1. New PRIVATE bucket "rider-documents" for the rider's driving licence and
--    vehicle registration papers (they were stored with the CNIC images in
--    "cnic-documents"). Same rules as before: the rider uploads only into
--    user_<id>/, and only the rider himself and admins can open the files.
--    Files already uploaded stay where they are and still open (the app and
--    the admin portal look in both buckets).
-- 2. Category images: after uploading the folder storage_upload/categories/
--    into the public "categories" bucket, every category of the app points to
--    its own picture there (only set when the file really exists).
--
-- Run in Supabase -> SQL Editor (role postgres / without RLS). Safe to re-run.
-- ==============================================================================

-- 1. rider-documents ------------------------------------------------------------
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES ('rider-documents', 'rider-documents', FALSE, 5242880,
        ARRAY['image/jpeg', 'image/png', 'image/webp', 'application/pdf'])
ON CONFLICT (id) DO UPDATE SET public = FALSE;

-- A user's own files = the ones their profile points to (licence included).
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
       AND p_name IN (COALESCE(to_jsonb(r) ->> 'vehicle_doc_path', ''),
                      COALESCE(to_jsonb(r) ->> 'licence_doc_path', ''))
  ) OR EXISTS (
    SELECT 1 FROM public.vendors v
     WHERE v.user_id::TEXT IN (SELECT x::TEXT FROM public.tez_app_user_ids() x)
       AND COALESCE(to_jsonb(v) ->> 'business_doc_path', '') = p_name
  )
$$;
REVOKE ALL ON FUNCTION public.tez_owns_document(TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.tez_owns_document(TEXT) TO authenticated;

DROP POLICY IF EXISTS tez_rider_docs_insert_own ON storage.objects;
CREATE POLICY tez_rider_docs_insert_own ON storage.objects FOR INSERT TO authenticated
  WITH CHECK (bucket_id = 'rider-documents'
              AND split_part(name, '/', 1) IN (SELECT 'user_' || id::TEXT FROM public.tez_app_user_ids() AS t(id)));

DROP POLICY IF EXISTS tez_rider_docs_read ON storage.objects;
CREATE POLICY tez_rider_docs_read ON storage.objects FOR SELECT TO authenticated
  USING (bucket_id = 'rider-documents'
         AND (public.tez_is_admin()
              OR split_part(name, '/', 1) IN (SELECT 'user_' || id::TEXT FROM public.tez_app_user_ids() AS t(id))
              OR public.tez_owns_document(name)));

-- Restrictive guard: nobody else can read the bucket, whatever other policies say.
DROP POLICY IF EXISTS tez_rider_docs_guard_read ON storage.objects;
CREATE POLICY tez_rider_docs_guard_read ON storage.objects AS RESTRICTIVE FOR SELECT
  USING (bucket_id <> 'rider-documents'
         OR public.tez_is_admin()
         OR split_part(name, '/', 1) IN (SELECT 'user_' || id::TEXT FROM public.tez_app_user_ids() AS t(id))
         OR public.tez_owns_document(name));

-- 2. Category images ------------------------------------------------------------
-- folder in the bucket per category of the app
UPDATE public.categories c
   SET image_url = 'https://arrqsvejrfdbacfwtpcc.supabase.co/storage/v1/object/public/categories/' || o.name
  FROM storage.objects o
 WHERE o.bucket_id = 'categories'
   AND o.name = CASE lower(btrim(c.name))
                  WHEN 'food'             THEN 'food/food.webp'
                  WHEN 'grocery'          THEN 'grocery/grocery.jpg'
                  WHEN 'pharmacy'         THEN 'pharmacy/pharmacy.webp'
                  WHEN 'electronics'      THEN 'electronics/electronics.jpg'
                  WHEN 'shopping'         THEN 'shopping/shopping.jpg'
                  WHEN 'thrift'           THEN 'thrift/thrift.jpg'
                  WHEN 'preloved'         THEN 'preloved/preloved.webp'
                  WHEN 'personal errands' THEN 'personal-errands/personal-errands.jpg'
                  WHEN 'ice cream'        THEN 'ice-cream/ice-cream.webp'
                END;

-- Result
SELECT 'bucket' AS item, id AS name, CASE WHEN public THEN 'public' ELSE 'private' END AS info
  FROM storage.buckets WHERE id IN ('cnic-documents', 'rider-documents', 'categories')
UNION ALL
SELECT 'category', name, image_url FROM public.categories
ORDER BY 1, 2;
