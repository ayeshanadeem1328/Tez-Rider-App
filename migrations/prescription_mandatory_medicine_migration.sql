-- ==============================================================================
-- TEZ RIDER — PRESCRIPTION FOR MEDICINES (NOT FOR MASKS / BANDAGES)
-- ------------------------------------------------------------------------------
-- Run AFTER prescription_workflow_restore_migration.sql (do NOT run
-- pharmacy_prescription_cleanup_migration.sql again: it switches this off).
-- Replaces the earlier version of this file; safe whether or not that ran.
--
--  1. Pharmacy / Medicine products need a prescription, EXCEPT everyday items
--     (masks, bandages, sanitizer, cotton, gloves ...). The vendor can change
--     it per product with the "Prescription required" switch.
--  2. When a product that needs one is ordered, its store order waits in
--     `pending_prescription` — even if an old app version did not flag it.
--  3. That store order cannot be accepted until THAT store has approved its
--     own prescription (in a 2-pharmacy order, one approval no longer
--     unlocks the other store).
--
-- Step 1's UPDATE resets existing products to the automatic choice: run this
-- file once; re-running overrides switches vendors changed afterwards.
-- ==============================================================================

CREATE OR REPLACE FUNCTION public.tez_is_medicine_category(p TEXT)
RETURNS BOOLEAN
LANGUAGE sql IMMUTABLE
AS $$
  SELECT lower(COALESCE(p, '')) LIKE '%medic%' OR lower(COALESCE(p, '')) LIKE '%pharma%'
$$;

-- Everyday pharmacy items. Keep in step with lib/utils/otc_items.dart.
CREATE OR REPLACE FUNCTION public.tez_is_otc_name(p TEXT)
RETURNS BOOLEAN
LANGUAGE sql IMMUTABLE
AS $$
  SELECT lower(COALESCE(p, '')) ~ (
    'mask|bandage|band-aid|band aid|plaster|gauze|cotton|crepe|sanitizer|sanitiser|hand ?wash|soap|'
    'dettol|savlon|antiseptic|glove|thermometer|tissue|wipes|diaper|pampers|sanitary|\mpad\M|shampoo|'
    'lotion|moisturi|sunblock|sunscreen|lip balm|vaseline|toothpaste|toothbrush|mouthwash|condom|'
    'syringe|bp monitor|glucometer|test strip|\mors\M|vitamin')
$$;

-- 1. Products. The earlier version forced every medicine on; remove that.
DROP TRIGGER IF EXISTS trg_products_force_rx ON public.products;
DROP FUNCTION IF EXISTS public.tez_products_force_rx();

UPDATE public.products
   SET requires_prescription = NOT public.tez_is_otc_name(name)
 WHERE public.tez_is_medicine_category(category);

-- New products from older app versions (no value sent): automatic choice.
CREATE OR REPLACE FUNCTION public.tez_products_default_rx()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  IF NEW.requires_prescription IS NULL THEN
    NEW.requires_prescription := public.tez_is_medicine_category(NEW.category)
                                 AND NOT public.tez_is_otc_name(NEW.name);
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_products_default_rx ON public.products;
CREATE TRIGGER trg_products_default_rx
  BEFORE INSERT ON public.products
  FOR EACH ROW EXECUTE FUNCTION public.tez_products_default_rx();

-- 2. A line that needs a prescription puts its store order into review.
CREATE OR REPLACE FUNCTION public.tez_order_item_flag_rx()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_order_id BIGINT;
BEGIN
  IF NEW.vendor_order_id IS NULL OR NOT EXISTS (
       SELECT 1 FROM public.products p
        WHERE p.id::TEXT = NEW.product_id::TEXT
          AND COALESCE(p.requires_prescription,
                       public.tez_is_medicine_category(p.category) AND NOT public.tez_is_otc_name(p.name))) THEN
    RETURN NEW;
  END IF;

  UPDATE public.vendor_orders vo
     SET requires_prescription = TRUE,
         status = CASE WHEN lower(COALESCE(vo.status, '')) IN ('', 'pending', 'placed')
                        AND NOT EXISTS (SELECT 1 FROM public.prescriptions rx
                                         WHERE rx.vendor_order_id = vo.id AND rx.status = 'approved')
                       THEN 'pending_prescription' ELSE vo.status END
   WHERE vo.id = NEW.vendor_order_id
  RETURNING vo.order_id INTO v_order_id;

  IF v_order_id IS NOT NULL THEN
    UPDATE public.orders
       SET has_prescription_items = TRUE,
           prescription_status = CASE WHEN COALESCE(prescription_status, 'none') = 'none'
                                      THEN 'pending' ELSE prescription_status END
     WHERE id = v_order_id;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_order_item_flag_rx ON public.order_items;
CREATE TRIGGER trg_order_item_flag_rx
  AFTER INSERT ON public.order_items
  FOR EACH ROW EXECUTE FUNCTION public.tez_order_item_flag_rx();

-- 3. No accept (or any later step) without this store's approved prescription.
CREATE OR REPLACE FUNCTION public.tez_vendor_order_rx_guard()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF COALESCE(NEW.requires_prescription, FALSE)
     AND public.tez_norm_vendor_status(OLD.status) = 'pending'
     AND public.tez_norm_vendor_status(NEW.status) NOT IN ('pending', 'cancelled')
     AND NOT public.tez_is_admin()
     AND NOT EXISTS (SELECT 1 FROM public.prescriptions rx
                      WHERE rx.vendor_order_id = NEW.id AND rx.status = 'approved') THEN
    RAISE EXCEPTION 'Review and approve the prescription before accepting this order.'
      USING ERRCODE = 'P0001';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_vendor_order_rx_guard ON public.vendor_orders;
CREATE TRIGGER trg_vendor_order_rx_guard
  BEFORE UPDATE OF status ON public.vendor_orders
  FOR EACH ROW EXECUTE FUNCTION public.tez_vendor_order_rx_guard();
