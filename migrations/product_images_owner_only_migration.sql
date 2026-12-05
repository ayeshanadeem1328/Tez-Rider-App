-- ==============================================================================
-- TEZ RIDER — PRODUCT IMAGES: ONLY THE UPLOADER (OR AN ADMIN) MAY REPLACE/DELETE
-- ------------------------------------------------------------------------------
-- Found 2026-12-03: any signed-in account could overwrite any object in the
-- `product-images` bucket (one vendor account replaced every vendor's photos),
-- so a vendor could change or delete a competitor's product images.
--
-- These are RESTRICTIVE policies: they are AND-ed with whatever permissive
-- policies already exist, so no existing policy needs to be found or dropped.
-- Uploading new images (INSERT) and public reading are unchanged; the app
-- always uploads a product image to a new, timestamped path.
-- Safe to run more than once.
-- ==============================================================================

DROP POLICY IF EXISTS "tez_product_images_owner_update" ON storage.objects;
CREATE POLICY "tez_product_images_owner_update" ON storage.objects
  AS RESTRICTIVE
  FOR UPDATE TO authenticated
  USING (bucket_id <> 'product-images' OR owner = auth.uid() OR public.tez_is_admin())
  WITH CHECK (bucket_id <> 'product-images' OR owner = auth.uid() OR public.tez_is_admin());

DROP POLICY IF EXISTS "tez_product_images_owner_delete" ON storage.objects;
CREATE POLICY "tez_product_images_owner_delete" ON storage.objects
  AS RESTRICTIVE
  FOR DELETE TO authenticated
  USING (bucket_id <> 'product-images' OR owner = auth.uid() OR public.tez_is_admin());
