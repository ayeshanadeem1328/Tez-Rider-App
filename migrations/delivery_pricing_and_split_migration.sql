-- ==============================================================================
-- TEZ RIDER — PER-KM DELIVERY PRICING, TWO-RIDER SPLIT, RIDER AVAILABILITY
-- ------------------------------------------------------------------------------
-- 1. Delivery prices become Admin settings in the existing app_settings table
--    (seeded with the values the app already used: base PKR 120, PKR 18/km,
--    minimum PKR 120, express +PKR 90). Admins change them from the web portal;
--    old orders keep the charges stored on them.
-- 2. Each order stores the route distance, the rate used and how the distance
--    was measured, so historical financial records never change.
-- 3. "Two riders" = two linked orders (same delivery_group_id), each with its
--    own stores, rider, tracking, OTP and COD — reusing the existing single-
--    rider workflow (no second assignment system).
-- 4. count_available_riders_near(): how many eligible riders could take a
--    delivery (a number only — no rider names or locations are exposed).
-- Additive and idempotent.
-- ==============================================================================

-- 1. Pricing settings (existing values; ON CONFLICT keeps admin changes).
INSERT INTO public.app_settings (setting_key, setting_value) VALUES
  ('delivery_base_fare', '120'),
  ('delivery_rate_per_km', '18'),
  ('delivery_minimum_fare', '120'),
  ('delivery_express_surcharge', '90')
ON CONFLICT (setting_key) DO NOTHING;

CREATE OR REPLACE FUNCTION public.get_delivery_pricing()
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  RETURN jsonb_build_object(
    'base_fare',         public.tez_setting_num('delivery_base_fare', NULL),
    'rate_per_km',       public.tez_setting_num('delivery_rate_per_km', NULL),
    'minimum_fare',      public.tez_setting_num('delivery_minimum_fare', NULL),
    'express_surcharge', public.tez_setting_num('delivery_express_surcharge', NULL)
  );
END;
$$;
REVOKE ALL ON FUNCTION public.get_delivery_pricing() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_delivery_pricing() TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_update_delivery_pricing(
  p_base_fare NUMERIC,
  p_rate_per_km NUMERIC,
  p_minimum_fare NUMERIC,
  p_express_surcharge NUMERIC
) RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF NOT public.tez_is_admin() THEN
    RETURN jsonb_build_object('success', false, 'message', 'Only admins can change delivery pricing.');
  END IF;
  IF p_rate_per_km IS NULL OR p_rate_per_km <= 0 OR p_rate_per_km > 1000 THEN
    RETURN jsonb_build_object('success', false, 'message', 'Rate per km must be between 1 and 1000 PKR.');
  END IF;
  IF COALESCE(p_base_fare, 0) < 0 OR COALESCE(p_minimum_fare, 0) < 0 OR COALESCE(p_express_surcharge, 0) < 0 THEN
    RETURN jsonb_build_object('success', false, 'message', 'Fees cannot be negative.');
  END IF;

  INSERT INTO public.app_settings (setting_key, setting_value) VALUES
    ('delivery_base_fare', COALESCE(p_base_fare, 0)::TEXT),
    ('delivery_rate_per_km', p_rate_per_km::TEXT),
    ('delivery_minimum_fare', COALESCE(p_minimum_fare, 0)::TEXT),
    ('delivery_express_surcharge', COALESCE(p_express_surcharge, 0)::TEXT)
  ON CONFLICT (setting_key) DO UPDATE SET setting_value = EXCLUDED.setting_value;

  BEGIN
    INSERT INTO public.admin_audit_log (target_type, target_id, action, new_value, admin_email)
    VALUES ('settings', 'delivery_pricing', 'update_delivery_pricing',
            jsonb_build_object('base_fare', p_base_fare, 'rate_per_km', p_rate_per_km,
                               'minimum_fare', p_minimum_fare, 'express_surcharge', p_express_surcharge)::TEXT,
            auth.jwt() ->> 'email');
  EXCEPTION WHEN OTHERS THEN NULL;  -- audit table shape differs: pricing still saved
  END;

  RETURN jsonb_build_object('success', true, 'message', 'Delivery pricing updated for new orders.');
END;
$$;
REVOKE ALL ON FUNCTION public.admin_update_delivery_pricing(NUMERIC, NUMERIC, NUMERIC, NUMERIC) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_update_delivery_pricing(NUMERIC, NUMERIC, NUMERIC, NUMERIC) TO authenticated;

-- 2. Delivery details stored per order (historical accuracy).
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS delivery_distance_km NUMERIC(10,2);
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS delivery_rate_per_km NUMERIC(10,2);
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS delivery_route_source TEXT;   -- 'road' | 'straight_line'
-- 3. Two-rider deliveries: the two orders share one group id.
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS delivery_group_id TEXT;
CREATE INDEX IF NOT EXISTS orders_delivery_group_idx ON public.orders (delivery_group_id)
  WHERE delivery_group_id IS NOT NULL;

-- 4. Eligible riders near a point (same rules as tez_assign_nearest_rider).
CREATE OR REPLACE FUNCTION public.count_available_riders_near(
  p_lat DOUBLE PRECISION,
  p_lng DOUBLE PRECISION
) RETURNS INT
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_max_age    INT     := public.tez_setting_num('rider_location_max_age_minutes', 10)::INT;
  v_max_radius NUMERIC := public.tez_setting_num('rider_search_max_radius_km', 10);
  v_max_active INT     := public.tez_setting_num('rider_max_active_orders', 1)::INT;
  v_count INT;
BEGIN
  IF auth.uid() IS NULL OR p_lat IS NULL OR p_lng IS NULL THEN
    RETURN 0;
  END IF;
  WITH riders_latest AS (
    SELECT DISTINCT ON (r.userid)
           r.userid AS rider_id,
           r.latitude::DOUBLE PRECISION AS lat,
           r.longitude::DOUBLE PRECISION AS lng
    FROM public.riders r
    JOIN public.users u ON u.id = r.userid
    WHERE r.userid IS NOT NULL
      AND lower(COALESCE(u.role, '')) = 'rider'
      AND COALESCE(u.is_blocked, FALSE) = FALSE
      AND lower(COALESCE(u.verification_status, 'approved')) IN ('approved', 'verified', 'active')
      AND COALESCE(r.is_online, FALSE) = TRUE
      AND COALESCE(r.is_available, r.isavailable, TRUE) = TRUE
      AND r.latitude IS NOT NULL AND r.longitude IS NOT NULL
      AND NOT (r.latitude = 0 AND r.longitude = 0)
      AND r.location_updated_at >= NOW() - make_interval(mins => v_max_age)
    ORDER BY r.userid, r.location_updated_at DESC NULLS LAST
  )
  SELECT count(*) INTO v_count
  FROM riders_latest rl
  WHERE public.tez_haversine_km(p_lat, p_lng, rl.lat, rl.lng) <= v_max_radius
    AND (SELECT count(*) FROM public.orders o
          WHERE o.rider_id = rl.rider_id
            AND public.tez_norm_status(o.order_status)
                IN ('rider_assigned', 'rider_at_vendor', 'picked_up', 'on_the_way')) < v_max_active;
  RETURN COALESCE(v_count, 0);
END;
$$;
REVOKE ALL ON FUNCTION public.count_available_riders_near(DOUBLE PRECISION, DOUBLE PRECISION) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.count_available_riders_near(DOUBLE PRECISION, DOUBLE PRECISION) TO authenticated;
