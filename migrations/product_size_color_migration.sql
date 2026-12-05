-- ==============================================================================
-- TEZ RIDER — PRODUCT SIZES & COLOURS (clothes, shoes, etc.)
-- ------------------------------------------------------------------------------
-- Vendors can list the sizes (S / M / L ...) and colours a product comes in.
-- The customer picks one of each on the product page; the choice is saved on
-- the order line so the vendor knows exactly what to pack.
-- Additive & idempotent — safe to run more than once.
-- ==============================================================================

ALTER TABLE public.products
    ADD COLUMN IF NOT EXISTS sizes  TEXT[] NOT NULL DEFAULT '{}',
    ADD COLUMN IF NOT EXISTS colors TEXT[] NOT NULL DEFAULT '{}';

ALTER TABLE public.order_items
    ADD COLUMN IF NOT EXISTS selected_size  TEXT,
    ADD COLUMN IF NOT EXISTS selected_color TEXT;

-- ------------------------------------------------------------------------------
-- Order lines with size / colour / extras, for the rider's package check (and
-- anyone else allowed to see the order). Same access rule as get_order_tracking:
-- admin, the customer and the assigned rider see every line; a vendor sees
-- only its own lines.
-- ------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.get_order_item_variants(p_order_id BIGINT)
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_order public.orders%ROWTYPE;
  v_vendor_only BOOLEAN;
  v_items JSONB;
BEGIN
  IF NOT public.tez_can_view_order(p_order_id) THEN
    RETURN '[]'::JSONB;
  END IF;
  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id;

  v_vendor_only := NOT public.tez_is_admin()
    AND NOT COALESCE(v_order.user_id  IN (SELECT public.tez_app_user_ids()), FALSE)
    AND NOT COALESCE(v_order.rider_id IN (SELECT public.tez_app_user_ids()), FALSE);

  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'vendor_order_id', vo.id,
           'name',            COALESCE(p.name, 'Item'),
           'quantity',        oi.quantity,
           'selected_size',   oi.selected_size,
           'selected_color',  oi.selected_color,
           'selected_addons', COALESCE(oi.selected_addons, '[]'::JSONB))
         ORDER BY vo.id, oi.id), '[]'::JSONB)
    INTO v_items
    FROM public.vendor_orders vo
    JOIN public.order_items oi ON oi.vendor_order_id = vo.id
    LEFT JOIN public.products p ON p.id = oi.product_id
   WHERE vo.order_id = p_order_id
     AND COALESCE(vo.status, '') NOT IN ('cancelled', 'rejected')
     AND (NOT v_vendor_only OR vo.vendor_id IN (SELECT public.tez_app_user_ids()));

  RETURN v_items;
END;
$$;

REVOKE ALL ON FUNCTION public.get_order_item_variants(BIGINT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_order_item_variants(BIGINT) TO authenticated;
