-- ==============================================================================
-- TEZ RIDER — TEMPORARY: let the category images be uploaded automatically
--
-- The app's public key may not upload to storage. This allows ONLY these 9
-- exact files to be ADDED to the "categories" bucket (no overwrite, no delete,
-- no other bucket, no other file name). Remove it right after the upload with
-- the DROP POLICY line at the bottom.
--
-- Run in Supabase SQL Editor (without RLS / as postgres).
-- ==============================================================================

DROP POLICY IF EXISTS tez_tmp_categories_upload ON storage.objects;
CREATE POLICY tez_tmp_categories_upload ON storage.objects
  FOR INSERT TO anon, authenticated
  WITH CHECK (
    bucket_id = 'categories'
    AND name IN (
      'food/food.webp',
      'grocery/grocery.jpg',
      'pharmacy/pharmacy.webp',
      'electronics/electronics.jpg',
      'shopping/shopping.jpg',
      'thrift/thrift.jpg',
      'preloved/preloved.webp',
      'ice-cream/ice-cream.webp',
      'personal-errands/personal-errands.jpg'
    )
  );

-- ------------------------------------------------------------------------------
-- AFTER the upload is done, run only this line to remove the permission again:
-- DROP POLICY IF EXISTS tez_tmp_categories_upload ON storage.objects;
-- ------------------------------------------------------------------------------
