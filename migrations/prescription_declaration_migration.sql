-- ==============================================================================
-- TEZ RIDER — PRESCRIPTION: PHOTO *OR* CUSTOMER DECLARATION
-- ------------------------------------------------------------------------------
-- Run AFTER prescription_workflow_restore_migration.sql and
-- prescription_mandatory_medicine_migration.sql. Safe to run more than once.
--
-- Rule at checkout (app): for medicines the customer must EITHER attach a
-- photo of the prescription OR tick the responsibility declaration.
--
-- Before this file, a prescription medicine ordered without a photo left the
-- store order in `pending_prescription` with nothing for the pharmacy to
-- review: it could only be rejected. Now the app calls
-- attach_prescription_declaration(), which creates the same review record
-- WITHOUT a photo (prescription_image_url = '') and with the declaration.
-- The pharmacy sees "no photo – customer declared responsibility" and
-- approves or rejects with review_prescription(), exactly as for photos.
-- ==============================================================================

ALTER TABLE public.prescriptions ADD COLUMN IF NOT EXISTS customer_declaration_accepted BOOLEAN DEFAULT FALSE;
ALTER TABLE public.prescriptions ADD COLUMN IF NOT EXISTS declaration_timestamp TIMESTAMPTZ;

CREATE OR REPLACE FUNCTION public.attach_prescription_declaration(p_vendor_order_id BIGINT)
RETURNS BIGINT
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_vo RECORD;
  v_id BIGINT;
BEGIN
  SELECT vo.id, vo.vendor_id, o.user_id
    INTO v_vo
    FROM public.vendor_orders vo
    JOIN public.orders o ON o.id = vo.order_id
   WHERE vo.id = p_vendor_order_id;

  IF NOT FOUND OR v_vo.user_id NOT IN (SELECT public.tez_app_user_ids()) THEN
    RAISE EXCEPTION 'NOT_YOUR_ORDER';
  END IF;

  -- One review record per store order: reuse a pending one if it exists.
  SELECT id INTO v_id
    FROM public.prescriptions
   WHERE vendor_order_id = v_vo.id AND status = 'pending'
   ORDER BY uploaded_at DESC
   LIMIT 1;

  IF v_id IS NULL THEN
    INSERT INTO public.prescriptions (
      vendor_order_id, customer_id, vendor_id, prescription_image_url, status, uploaded_at,
      customer_declaration_accepted, declaration_timestamp)
    VALUES (v_vo.id, v_vo.user_id, v_vo.vendor_id, '', 'pending', NOW(), TRUE, NOW())
    RETURNING id INTO v_id;
  ELSE
    UPDATE public.prescriptions
       SET customer_declaration_accepted = TRUE,
           declaration_timestamp = COALESCE(declaration_timestamp, NOW())
     WHERE id = v_id;
  END IF;

  UPDATE public.vendor_orders
     SET prescription_id = v_id,
         requires_prescription = TRUE,
         customer_declaration_accepted = TRUE,
         status = CASE WHEN lower(COALESCE(status, '')) IN ('', 'pending', 'placed')
                       THEN 'pending_prescription' ELSE status END
   WHERE id = v_vo.id;

  RETURN v_id;
END;
$$;

REVOKE ALL ON FUNCTION public.attach_prescription_declaration(BIGINT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.attach_prescription_declaration(BIGINT) TO authenticated;

-- Photo uploads also record whether the declaration was ticked.
CREATE OR REPLACE FUNCTION public.tez_rx_mark_declaration()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF NEW.customer_declaration_accepted IS DISTINCT FROM TRUE AND EXISTS (
       SELECT 1 FROM public.vendor_orders vo
        WHERE vo.id = NEW.vendor_order_id AND vo.customer_declaration_accepted = TRUE) THEN
    NEW.customer_declaration_accepted := TRUE;
    NEW.declaration_timestamp := COALESCE(NEW.declaration_timestamp, NOW());
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_rx_mark_declaration ON public.prescriptions;
CREATE TRIGGER trg_rx_mark_declaration
  BEFORE INSERT ON public.prescriptions
  FOR EACH ROW EXECUTE FUNCTION public.tez_rx_mark_declaration();
