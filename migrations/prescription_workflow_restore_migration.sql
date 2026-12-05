-- ==============================================================================
-- TEZ RIDER — RESTORE PRESCRIPTION UPLOAD + PHARMACY REVIEW
-- ------------------------------------------------------------------------------
-- Re-enables the prescription workflow for products marked
-- requires_prescription = TRUE. Medicines without that flag keep using the
-- customer responsibility declaration only.
--
--   customer  : uploads a photo to the PRIVATE `prescriptions` bucket under
--               <auth uid>/..., then calls attach_prescription() per store order
--   vendor    : sees the order as `pending_prescription`, views the photo via a
--               short-lived signed URL, calls review_prescription()
--
-- Additive and safe to run more than once: no table, row or file is deleted,
-- and no existing policy is dropped except the ones this file (re)creates.
-- Requires public.tez_app_user_ids() from order_workflow_v3_migration.sql.
-- ==============================================================================

-- 1. Columns the app reads/writes (no-ops when they already exist).
ALTER TABLE public.prescriptions ADD COLUMN IF NOT EXISTS vendor_id BIGINT;
ALTER TABLE public.vendor_orders ADD COLUMN IF NOT EXISTS requires_prescription BOOLEAN DEFAULT FALSE;
ALTER TABLE public.vendor_orders ADD COLUMN IF NOT EXISTS prescription_id BIGINT;
CREATE INDEX IF NOT EXISTS idx_prescriptions_vendor_status ON public.prescriptions (vendor_id, status);

-- 2. Private storage bucket for prescription photos.
INSERT INTO storage.buckets (id, name, public)
VALUES ('prescriptions', 'prescriptions', FALSE)
ON CONFLICT (id) DO UPDATE SET public = FALSE;

DROP POLICY IF EXISTS "tez_rx_customer_upload" ON storage.objects;
CREATE POLICY "tez_rx_customer_upload" ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (bucket_id = 'prescriptions'
              AND (storage.foldername(name))[1] = auth.uid()::text);

DROP POLICY IF EXISTS "tez_rx_read" ON storage.objects;
CREATE POLICY "tez_rx_read" ON storage.objects
  FOR SELECT TO authenticated
  USING (bucket_id = 'prescriptions'
         AND ((storage.foldername(name))[1] = auth.uid()::text
              OR EXISTS (SELECT 1 FROM public.prescriptions p
                         WHERE p.prescription_image_url = storage.objects.name
                           AND p.vendor_id IN (SELECT public.tez_app_user_ids()))
              OR public.tez_is_admin()));

-- 3. Row-level security on prescriptions: read-only for the customer and the
--    vendor involved; all writes go through the functions below.
ALTER TABLE public.prescriptions ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "tez_rx_select" ON public.prescriptions;
CREATE POLICY "tez_rx_select" ON public.prescriptions
  FOR SELECT TO authenticated
  USING (customer_id IN (SELECT public.tez_app_user_ids())
         OR vendor_id IN (SELECT public.tez_app_user_ids())
         OR public.tez_is_admin());

-- 4. Customer attaches an uploaded photo to one of their own store orders.
CREATE OR REPLACE FUNCTION public.attach_prescription(p_vendor_order_id BIGINT, p_image_path TEXT)
RETURNS BIGINT
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_vo  RECORD;
  v_id  BIGINT;
BEGIN
  IF COALESCE(p_image_path, '') = '' OR split_part(p_image_path, '/', 1) <> auth.uid()::text THEN
    RAISE EXCEPTION 'INVALID_IMAGE_PATH';
  END IF;

  SELECT vo.id, vo.vendor_id, o.user_id
    INTO v_vo
    FROM public.vendor_orders vo
    JOIN public.orders o ON o.id = vo.order_id
   WHERE vo.id = p_vendor_order_id;

  IF NOT FOUND OR v_vo.user_id NOT IN (SELECT public.tez_app_user_ids()) THEN
    RAISE EXCEPTION 'NOT_YOUR_ORDER';
  END IF;

  INSERT INTO public.prescriptions (vendor_order_id, customer_id, vendor_id, prescription_image_url, status, uploaded_at)
  VALUES (v_vo.id, v_vo.user_id, v_vo.vendor_id, p_image_path, 'pending', NOW())
  RETURNING id INTO v_id;

  UPDATE public.vendor_orders
     SET prescription_id = v_id,
         requires_prescription = TRUE,
         status = CASE WHEN lower(COALESCE(status, '')) IN ('', 'pending', 'placed')
                       THEN 'pending_prescription' ELSE status END
   WHERE id = v_vo.id;

  RETURN v_id;
END;
$$;

-- 5. Vendor approves or rejects a prescription for their own store order.
CREATE OR REPLACE FUNCTION public.review_prescription(p_prescription_id BIGINT, p_approve BOOLEAN, p_notes TEXT DEFAULT NULL)
RETURNS BOOLEAN
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_rx RECORD;
  v_order_id BIGINT;
BEGIN
  SELECT * INTO v_rx FROM public.prescriptions WHERE id = p_prescription_id;
  IF NOT FOUND OR v_rx.vendor_id NOT IN (SELECT public.tez_app_user_ids()) THEN
    RAISE EXCEPTION 'NOT_YOUR_PRESCRIPTION';
  END IF;
  IF NOT p_approve AND COALESCE(trim(p_notes), '') = '' THEN
    RAISE EXCEPTION 'REASON_REQUIRED';
  END IF;

  UPDATE public.prescriptions
     SET status = CASE WHEN p_approve THEN 'approved' ELSE 'rejected' END,
         vendor_notes = p_notes,
         reviewed_at = NOW(),
         reviewed_by = v_rx.vendor_id
   WHERE id = p_prescription_id;

  UPDATE public.vendor_orders
     SET status = CASE WHEN p_approve THEN 'pending' ELSE 'prescription_rejected' END
   WHERE id = v_rx.vendor_order_id
     AND lower(COALESCE(status, '')) = 'pending_prescription'
  RETURNING order_id INTO v_order_id;

  IF v_order_id IS NOT NULL THEN
    UPDATE public.orders
       SET prescription_status = CASE WHEN p_approve THEN 'approved' ELSE 'rejected' END
     WHERE id = v_order_id;
  END IF;

  INSERT INTO public.notifications (user_id, title, message, type)
  VALUES (
    v_rx.customer_id,
    CASE WHEN p_approve THEN 'Prescription approved 🩺' ELSE 'Prescription rejected' END,
    CASE WHEN p_approve
         THEN 'The pharmacy approved your prescription. Your order is now waiting for the store to accept it.'
         ELSE 'The pharmacy could not accept your prescription. Reason: ' || p_notes END,
    'order');

  RETURN TRUE;
END;
$$;

REVOKE ALL ON FUNCTION public.attach_prescription(BIGINT, TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.review_prescription(BIGINT, BOOLEAN, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.attach_prescription(BIGINT, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.review_prescription(BIGINT, BOOLEAN, TEXT) TO authenticated;
