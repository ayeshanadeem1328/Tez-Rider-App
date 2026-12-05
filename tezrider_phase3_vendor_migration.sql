-- ==============================================================================
-- TEZRIDER PHASE 6 / VENDOR PORTAL MIGRATION
-- Additive: Soft delete, store open/closed status, business hours, and vendor analytics
-- ==============================================================================

-- 1. ADD SOFT DELETE & STOCK COLUMNS TO PRODUCTS
ALTER TABLE public.products
    ADD COLUMN IF NOT EXISTS is_deleted BOOLEAN DEFAULT FALSE,
    ADD COLUMN IF NOT EXISTS is_available BOOLEAN DEFAULT TRUE,
    ADD COLUMN IF NOT EXISTS preparation_time_minutes INT DEFAULT 20;

CREATE INDEX IF NOT EXISTS idx_products_vendor_active
    ON public.products(vendor_id)
    WHERE is_deleted IS NOT TRUE;

-- 2. ADD STORE OPERATIONAL COLUMNS TO USERS (FOR VENDORS)
ALTER TABLE public.users
    ADD COLUMN IF NOT EXISTS is_store_open BOOLEAN DEFAULT TRUE,
    ADD COLUMN IF NOT EXISTS opening_time TEXT DEFAULT '09:00',
    ADD COLUMN IF NOT EXISTS closing_time TEXT DEFAULT '23:00',
    ADD COLUMN IF NOT EXISTS delivery_radius_km NUMERIC DEFAULT 10.0;

-- 3. RPC: VENDOR SALES REPORT & ANALYTICS
CREATE OR REPLACE FUNCTION public.get_vendor_analytics(
    p_vendor_id BIGINT
) RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_total_sales NUMERIC := 0;
    v_total_orders BIGINT := 0;
    v_delivered_orders BIGINT := 0;
    v_cancelled_orders BIGINT := 0;
    v_popular_items JSONB;
BEGIN
    SELECT
        COALESCE(SUM(amount), 0),
        COUNT(*),
        COUNT(*) FILTER (WHERE order_status = 'delivered'),
        COUNT(*) FILTER (WHERE order_status = 'cancelled')
    INTO
        v_total_sales,
        v_total_orders,
        v_delivered_orders,
        v_cancelled_orders
    FROM public.orders
    WHERE vendor_id = p_vendor_id;

    -- Aggregate top selling items
    SELECT jsonb_agg(item_row)
    INTO v_popular_items
    FROM (
        SELECT
            oi.product_id,
            COALESCE(p.name, 'Product #' || oi.product_id) as product_name,
            SUM(oi.quantity) as total_quantity_sold,
            SUM(oi.quantity * oi.price) as gross_revenue
        FROM public.order_items oi
        JOIN public.orders o ON o.id = oi.order_id
        LEFT JOIN public.products p ON p.id = oi.product_id
        WHERE o.vendor_id = p_vendor_id AND o.order_status = 'delivered'
        GROUP BY oi.product_id, p.name
        ORDER BY total_quantity_sold DESC
        LIMIT 5
    ) item_row;

    RETURN jsonb_build_object(
        'total_sales', v_total_sales,
        'total_orders', v_total_orders,
        'delivered_orders', v_delivered_orders,
        'cancelled_orders', v_cancelled_orders,
        'top_selling_items', COALESCE(v_popular_items, '[]'::jsonb)
    );
END;
$$;

GRANT EXECUTE ON FUNCTION public.get_vendor_analytics(BIGINT) TO authenticated;
