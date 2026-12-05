-- ==============================================================================
-- TEZ RIDER — BROADCAST OFFERS, AUTOMATIC NEAREST-RIDER ASSIGNMENT,
--             ARRIVAL-AT-CUSTOMER (50 m) + OTP ON ARRIVAL
-- ------------------------------------------------------------------------------
-- Replaces the v3 "one rider at a time" dispatcher with:
--   1. Broadcast: the ready order is offered to EVERY eligible online rider
--      within 5 km (then 10 km) at once. First to accept wins; the other
--      offers are withdrawn immediately.
--   2. Nobody accepted before rider_offer_timeout_seconds → the NEAREST
--      eligible rider is assigned automatically (status 'auto_assigned') and
--      must confirm within rider_ack_timeout_seconds.
--   3. Not confirmed / declined → the next nearest eligible rider.
--   4. Nobody eligible within 10 km → Admin alerted and customer told the
--      assignment is delayed; dispatch keeps retrying (rider heartbeats,
--      customer tracking, pg_cron if enabled).
-- Every step locks the order row (SELECT … FOR UPDATE), and unique indexes
-- allow exactly one accepted / auto-assigned rider per order, so a manual
-- accept and an automatic assignment can never both win.
--
-- Delivery completion (single path for all apps):
--   rider_assigned → (confirm if auto) → rider_at_vendor → picked_up/on_the_way
--   → arrived_at_customer (server checks ≤ customer_arrival_radius_m, 50 m)
--   → OTP generated + sent → photo proof + OTP → verify_order_delivery_otp
--   → delivered. A database guard refuses "delivered" before arrival.
--
-- Run AFTER order_workflow_v3, personal_errands_v2 and
-- rider_payout_and_vehicle_rules migrations. Safe to run more than once.
-- ==============================================================================

-- ------------------------------------------------------------------------------
-- 0. Settings, columns, indexes, realtime
-- ------------------------------------------------------------------------------
INSERT INTO public.app_settings (setting_key, setting_value) VALUES
  ('rider_ack_timeout_seconds', '60'),
  ('customer_arrival_radius_m', '50')
ON CONFLICT (setting_key) DO NOTHING;

ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS rider_arrived_customer_at TIMESTAMPTZ;
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS auto_assigned BOOLEAN NOT NULL DEFAULT FALSE;
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS assignment_delay_notified_at TIMESTAMPTZ;

-- Broadcast: many open offers per order (one per rider) instead of one.
DROP INDEX IF EXISTS public.uq_rider_assignments_open_offer_order;
CREATE UNIQUE INDEX IF NOT EXISTS uq_rider_assignments_offer_order_rider
  ON public.rider_assignments (orderid, riderid) WHERE status = 'offered' AND orderid IS NOT NULL;
-- Exactly one rider holds an order (accepted OR auto-assigned awaiting confirmation).
DROP INDEX IF EXISTS public.uq_rider_assignments_accepted_order;
CREATE UNIQUE INDEX IF NOT EXISTS uq_rider_assignments_holder_order
  ON public.rider_assignments (orderid) WHERE status IN ('accepted', 'auto_assigned') AND orderid IS NOT NULL;

-- Riders' dashboards update instantly (the app streams its own assignments).
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_publication_tables
                  WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = 'rider_assignments') THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.rider_assignments;
  END IF;
EXCEPTION WHEN OTHERS THEN NULL;
END $$;

-- Orders already on the way whose OTP was issued at acceptance (old flow) keep
-- working: treat them as arrived so their existing OTP can be verified.
UPDATE public.orders o
   SET rider_arrived_customer_at = COALESCE(o.in_transit_at, o.picked_up_at, NOW())
 WHERE o.rider_arrived_customer_at IS NULL
   AND public.tez_norm_status(o.order_status) IN ('picked_up', 'on_the_way')
   AND EXISTS (SELECT 1 FROM public.delivery_otps d WHERE d.order_id = o.id AND d.used_at IS NULL);

-- ------------------------------------------------------------------------------
-- 1. Eligible riders for an order, nearest first (real GPS, Haversine)
-- ------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.tez_rider_candidates(
  p_order_id BIGINT,
  p_lat DOUBLE PRECISION,
  p_lng DOUBLE PRECISION,
  p_radius_km DOUBLE PRECISION
) RETURNS TABLE (rider_row_id BIGINT, rider_id BIGINT, dist_km DOUBLE PRECISION, active_load INT, rating DOUBLE PRECISION)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  WITH riders_latest AS (
    SELECT DISTINCT ON (r.userid)
           r.id AS rider_row_id, r.userid AS rider_id,
           r.latitude::DOUBLE PRECISION AS lat, r.longitude::DOUBLE PRECISION AS lng
    FROM public.riders r
    JOIN public.users u ON u.id = r.userid
    WHERE r.userid IS NOT NULL
      AND lower(COALESCE(u.role, '')) = 'rider'
      AND COALESCE(u.is_blocked, FALSE) = FALSE                                   -- not suspended
      AND lower(COALESCE(u.verification_status, 'approved')) IN ('approved', 'verified', 'active')
      AND COALESCE(r.is_online, FALSE) = TRUE                                     -- online only
      AND COALESCE(r.is_available, r.isavailable, TRUE) = TRUE
      AND r.latitude IS NOT NULL AND r.longitude IS NOT NULL                      -- location enabled
      AND NOT (r.latitude = 0 AND r.longitude = 0)
      AND r.location_updated_at >= NOW() - make_interval(
            mins => public.tez_setting_num('rider_location_max_age_minutes', 10)::INT)  -- fresh GPS
    ORDER BY r.userid, r.location_updated_at DESC NULLS LAST
  ),
  scored AS (
    SELECT rl.rider_row_id, rl.rider_id,
           public.tez_haversine_km(p_lat, p_lng, rl.lat, rl.lng) AS dist_km,
           (SELECT count(*) FROM public.orders o
             WHERE o.rider_id = rl.rider_id
               AND public.tez_norm_status(o.order_status)
                   IN ('rider_assigned', 'rider_at_vendor', 'picked_up', 'on_the_way'))::INT AS active_load,
           COALESCE((SELECT avg(rv.rating)::DOUBLE PRECISION
                       FROM public.reviews rv
                       JOIN public.orders o2 ON o2.id::TEXT = rv.order_id::TEXT
                      WHERE o2.rider_id = rl.rider_id), 4.0) AS rating
    FROM riders_latest rl
    WHERE NOT EXISTS (  -- declined, did not confirm, or dropped this order before
            SELECT 1 FROM public.rider_assignments ra
             WHERE ra.orderid = p_order_id AND ra.riderid = rl.rider_id
               AND ra.status IN ('rejected', 'ack_expired', 'released'))
      AND NOT EXISTS (  -- already holding another open request (order or errand)
            SELECT 1 FROM public.rider_assignments ra
             WHERE ra.riderid = rl.rider_id AND ra.status IN ('offered', 'auto_assigned'))
      AND NOT public.tez_rider_is_busy(rl.rider_id)
  )
  SELECT s.rider_row_id, s.rider_id, s.dist_km, s.active_load, s.rating
    FROM scored s
   WHERE s.dist_km <= p_radius_km
     AND s.active_load < public.tez_setting_num('rider_max_active_orders', 1)::INT
   ORDER BY s.dist_km,                                              -- nearest first
            s.dist_km * (1 + 0.5 * s.active_load) - (s.rating - 4.0) * 0.3   -- existing load/rating tie-break
$$;
REVOKE ALL ON FUNCTION public.tez_rider_candidates(BIGINT, DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION) FROM PUBLIC;

-- ------------------------------------------------------------------------------
-- 2. Dispatcher (same name/signature: every existing caller uses it)
-- ------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.tez_assign_nearest_rider(p_order_id BIGINT)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_order public.orders%ROWTYPE;
  v_status TEXT;
  v_lat DOUBLE PRECISION;
  v_lng DOUBLE PRECISION;
  v_vendor BIGINT;
  v_radius DOUBLE PRECISION := public.tez_setting_num('rider_search_radius_km', 5);
  v_max_radius DOUBLE PRECISION := public.tez_setting_num('rider_search_max_radius_km', 10);
  v_timeout INT := public.tez_setting_num('rider_offer_timeout_seconds', 60)::INT;
  v_ack INT := public.tez_setting_num('rider_ack_timeout_seconds', 60)::INT;
  v_rad DOUBLE PRECISION;
  v_cand RECORD;
  v_rec RECORD;
  v_offered INT := 0;
  v_round_done BOOLEAN;
  v_assignment_id BIGINT;
  v_cur_rider BIGINT;
BEGIN
  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'offered', false, 'message', 'Order not found.');
  END IF;
  v_status := public.tez_norm_status(v_order.order_status);
  v_cur_rider := v_order.rider_id;

  -- A) automatic assignment not confirmed in time → release and move on
  FOR v_rec IN
    UPDATE public.rider_assignments
       SET status = 'ack_expired', responded_at = NOW(), response_reason = 'Assignment not confirmed in time'
     WHERE orderid = p_order_id AND status = 'auto_assigned' AND expires_at <= NOW()
     RETURNING riderid
  LOOP
    IF v_cur_rider = v_rec.riderid AND v_status = 'rider_assigned' THEN
      UPDATE public.orders SET rider_id = NULL, order_status = 'waiting_for_rider', auto_assigned = FALSE
       WHERE id = p_order_id;
      PERFORM public.tez_refresh_rider_availability(v_rec.riderid);
      v_cur_rider := NULL;
      v_status := 'waiting_for_rider';
    END IF;
    PERFORM public.tez_notify(v_rec.riderid, 'Assignment Released',
      'You did not confirm order #' || p_order_id || ' in time, so it was given to another rider.',
      'delivery_request', p_order_id);
  END LOOP;

  -- B) broadcast window over → those offers expire
  UPDATE public.rider_assignments
     SET status = 'expired', responded_at = NOW(), response_reason = 'No response within the time limit'
   WHERE orderid = p_order_id AND status = 'offered' AND expires_at <= NOW();

  -- C) only orders waiting for a rider
  IF v_cur_rider IS NOT NULL OR v_status NOT IN ('ready_for_pickup', 'waiting_for_rider') THEN
    UPDATE public.rider_assignments
       SET status = 'cancelled', responded_at = NOW(), response_reason = 'Order no longer awaiting a rider'
     WHERE orderid = p_order_id AND status = 'offered';
    RETURN jsonb_build_object('success', true, 'offered', false,
      'assigned', v_cur_rider IS NOT NULL, 'status', v_status,
      'message', 'Order is not awaiting a rider.');
  END IF;

  -- D) broadcast still running: wait for a rider to accept
  IF EXISTS (SELECT 1 FROM public.rider_assignments WHERE orderid = p_order_id AND status = 'offered') THEN
    RETURN jsonb_build_object('success', true, 'offered', true, 'mode', 'broadcast',
      'message', 'Waiting for a nearby rider to accept.');
  END IF;

  -- E) pickup location (real data only)
  SELECT r.lat, r.lng, r.vendor_user_id INTO v_lat, v_lng, v_vendor FROM public.tez_resolve_pickup(p_order_id) r;
  UPDATE public.orders
     SET order_status = CASE WHEN v_status = 'ready_for_pickup' THEN 'waiting_for_rider' ELSE order_status END,
         pickup_lat = COALESCE(v_lat, pickup_lat),
         pickup_lng = COALESCE(v_lng, pickup_lng),
         assignment_attempts = COALESCE(assignment_attempts, 0) + 1,
         last_assignment_attempt_at = NOW()
   WHERE id = p_order_id;
  IF v_lat IS NULL OR v_lng IS NULL THEN
    IF v_order.no_rider_alerted_at IS NULL THEN
      PERFORM public.tez_notify_admins('Pickup Location Missing',
        'Order #' || p_order_id || ' is ready but the store has no saved location, so riders cannot be matched.', p_order_id);
      IF v_vendor IS NOT NULL THEN
        PERFORM public.tez_notify(v_vendor, 'Set Your Store Location 📍',
          'Order #' || p_order_id || ' is waiting for a rider, but your store location is not saved. ' ||
          'Open Store Settings and save your location.', 'order', p_order_id);
      END IF;
      UPDATE public.orders SET no_rider_alerted_at = NOW() WHERE id = p_order_id;
    END IF;
    RETURN jsonb_build_object('success', false, 'offered', false,
      'message', 'The store pickup location is not saved, so riders cannot be matched yet.');
  END IF;

  -- A broadcast round already happened for this order (nobody took it).
  v_round_done := EXISTS (SELECT 1 FROM public.rider_assignments
                           WHERE orderid = p_order_id AND status IN ('expired', 'rejected', 'ack_expired', 'released'));

  IF NOT v_round_done THEN
    -- F) 1st attempt: offer to every eligible rider within 5 km, else 10 km
    FOREACH v_rad IN ARRAY ARRAY[v_radius, v_max_radius] LOOP
      FOR v_cand IN SELECT * FROM public.tez_rider_candidates(p_order_id, v_lat, v_lng, v_rad) LOOP
        BEGIN
          INSERT INTO public.rider_assignments
            (riderid, orderid, status, distance_km, score, search_radius_km, offered_at, expires_at, created_at)
          VALUES (v_cand.rider_id, p_order_id, 'offered', round(v_cand.dist_km::NUMERIC, 2),
                  round((v_cand.dist_km * (1 + 0.5 * v_cand.active_load) - (v_cand.rating - 4.0) * 0.3)::NUMERIC, 3),
                  v_rad, NOW(), NOW() + make_interval(secs => v_timeout), NOW());
          v_offered := v_offered + 1;
          PERFORM public.tez_notify(v_cand.rider_id, 'New Delivery Request 🛎️',
            'Pickup for order #' || p_order_id || ' is ' || round(v_cand.dist_km::NUMERIC, 1) ||
            ' km away. Accept within ' || v_timeout || ' seconds.', 'delivery_request', p_order_id);
        EXCEPTION WHEN unique_violation THEN
          CONTINUE; -- rider just received another request
        END;
      END LOOP;
      EXIT WHEN v_offered > 0;
    END LOOP;
    IF v_offered > 0 THEN
      RETURN jsonb_build_object('success', true, 'offered', true, 'mode', 'broadcast', 'riders', v_offered,
        'message', 'Delivery request sent to ' || v_offered || ' nearby rider(s).');
    END IF;
  ELSE
    -- G) 2nd/3rd attempt: nobody accepted → assign the nearest eligible rider (5 km, then 10 km)
    FOREACH v_rad IN ARRAY ARRAY[v_radius, v_max_radius] LOOP
      FOR v_cand IN SELECT * FROM public.tez_rider_candidates(p_order_id, v_lat, v_lng, v_rad) LOOP
        PERFORM 1 FROM public.riders WHERE id = v_cand.rider_row_id FOR UPDATE SKIP LOCKED;
        IF NOT FOUND THEN CONTINUE; END IF; -- being assigned elsewhere right now
        BEGIN
          INSERT INTO public.rider_assignments
            (riderid, orderid, status, distance_km, score, search_radius_km, offered_at, expires_at, created_at)
          VALUES (v_cand.rider_id, p_order_id, 'auto_assigned', round(v_cand.dist_km::NUMERIC, 2),
                  round((v_cand.dist_km * (1 + 0.5 * v_cand.active_load) - (v_cand.rating - 4.0) * 0.3)::NUMERIC, 3),
                  v_rad, NOW(), NOW() + make_interval(secs => v_ack), NOW())
          RETURNING id INTO v_assignment_id;
        EXCEPTION WHEN unique_violation THEN
          CONTINUE;
        END;
        UPDATE public.orders
           SET rider_id = v_cand.rider_id, order_status = 'rider_assigned', auto_assigned = TRUE
         WHERE id = p_order_id;
        UPDATE public.riders SET is_available = FALSE, isavailable = FALSE WHERE userid = v_cand.rider_id;
        PERFORM public.tez_notify(v_cand.rider_id, 'Order Assigned To You 🛵',
          'Order #' || p_order_id || ' (pickup ' || round(v_cand.dist_km::NUMERIC, 1) ||
          ' km away) was assigned to you automatically. Confirm within ' || v_ack || ' seconds.',
          'delivery_request', p_order_id);
        PERFORM public.tez_notify(v_order.user_id, 'Rider Assigned 🛵',
          'Your order has been automatically assigned to the nearest available Rider.', 'order', p_order_id);
        RETURN jsonb_build_object('success', true, 'offered', false, 'assigned', true, 'mode', 'auto',
          'assignment_id', v_assignment_id, 'rider_id', v_cand.rider_id,
          'distance_km', round(v_cand.dist_km::NUMERIC, 2),
          'message', 'Your order has been automatically assigned to the nearest available Rider.');
      END LOOP;
    END LOOP;
  END IF;

  -- H) 4th: nobody eligible within the maximum radius → escalate once
  IF v_order.no_rider_alerted_at IS NULL THEN
    PERFORM public.tez_notify_admins('No Rider Available',
      'Order #' || p_order_id || ' has no eligible online rider within ' || v_max_radius ||
      ' km. The system keeps retrying automatically.', p_order_id);
    UPDATE public.orders SET no_rider_alerted_at = NOW() WHERE id = p_order_id;
  END IF;
  IF v_order.assignment_delay_notified_at IS NULL THEN
    PERFORM public.tez_notify(v_order.user_id, 'Rider Assignment Delayed ⏳',
      'All nearby riders are busy right now, so assigning a rider to your order is taking longer than usual. ' ||
      'We keep searching automatically.', 'order', p_order_id);
    UPDATE public.orders SET assignment_delay_notified_at = NOW() WHERE id = p_order_id;
  END IF;
  RETURN jsonb_build_object('success', true, 'offered', false,
    'message', 'No rider is available nearby yet. We will keep searching automatically.');
END;
$$;

-- Orders whose broadcast window or confirmation window ran out.
CREATE OR REPLACE FUNCTION public.tez_expire_stale_offers()
RETURNS INT
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_rec RECORD;
  v_n INT := 0;
BEGIN
  FOR v_rec IN
    SELECT DISTINCT orderid FROM public.rider_assignments
     WHERE status IN ('offered', 'auto_assigned') AND expires_at <= NOW() AND orderid IS NOT NULL
  LOOP
    PERFORM public.tez_assign_nearest_rider(v_rec.orderid);
    v_n := v_n + 1;
  END LOOP;
  v_n := v_n + public.tez_expire_errand_offers();
  RETURN v_n;
END;
$$;

-- ------------------------------------------------------------------------------
-- 3. Rider: accept / decline a broadcast request, or confirm / decline an
--    automatic assignment (errands keep their own handler)
-- ------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.rider_respond_to_offer(
  p_assignment_id BIGINT,
  p_accept BOOLEAN,
  p_reason TEXT DEFAULT NULL
) RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_rider BIGINT := public.tez_app_user_id('rider');
  v_a RECORD;
  v_errand BIGINT;
  v_order public.orders%ROWTYPE;
  v_max_active INT := public.tez_setting_num('rider_max_active_orders', 1)::INT;
  v_load INT;
  v_other RECORD;
BEGIN
  SELECT errandid INTO v_errand FROM public.rider_assignments WHERE id = p_assignment_id;
  IF v_errand IS NOT NULL THEN
    RETURN public.tez_errand_respond(p_assignment_id, p_accept, p_reason);
  END IF;

  IF v_rider IS NULL THEN
    RETURN jsonb_build_object('success', false, 'message', 'Only rider accounts can respond to delivery requests.');
  END IF;
  PERFORM set_config('tez.actor_role', 'rider', true);

  SELECT orderid, riderid INTO v_a FROM public.rider_assignments WHERE id = p_assignment_id;
  IF NOT FOUND OR v_a.riderid IS DISTINCT FROM v_rider OR v_a.orderid IS NULL THEN
    RETURN jsonb_build_object('success', false, 'message', 'Delivery request not found.');
  END IF;

  -- Order first, then the assignment: same lock order as the dispatcher, so a
  -- simultaneous automatic assignment waits and then sees this result.
  SELECT * INTO v_order FROM public.orders WHERE id = v_a.orderid FOR UPDATE;
  SELECT * INTO v_a FROM public.rider_assignments WHERE id = p_assignment_id FOR UPDATE;

  -- ----- automatic assignment awaiting this rider's confirmation -----
  IF v_a.status = 'auto_assigned' THEN
    IF v_a.expires_at <= NOW() THEN
      PERFORM public.tez_assign_nearest_rider(v_order.id); -- releases it, picks the next nearest
      RETURN jsonb_build_object('success', false, 'message', 'The confirmation time ran out. The order was reassigned.');
    END IF;
    IF COALESCE(p_accept, FALSE) THEN
      UPDATE public.rider_assignments SET status = 'accepted', responded_at = NOW() WHERE id = p_assignment_id;
      RETURN jsonb_build_object('success', true, 'accepted', true, 'order_id', v_order.id,
        'message', 'Assignment confirmed. Head to the pickup location.');
    END IF;
    UPDATE public.rider_assignments
       SET status = 'rejected', responded_at = NOW(),
           response_reason = COALESCE(NULLIF(btrim(p_reason), ''), 'Declined by rider')
     WHERE id = p_assignment_id;
    UPDATE public.orders SET rider_id = NULL, order_status = 'waiting_for_rider', auto_assigned = FALSE
     WHERE id = v_order.id;
    PERFORM public.tez_refresh_rider_availability(v_rider);
    PERFORM public.tez_assign_nearest_rider(v_order.id);
    RETURN jsonb_build_object('success', true, 'accepted', false,
      'message', 'Assignment declined. The next nearest rider will be assigned.');
  END IF;

  -- ----- broadcast request -----
  IF v_a.status <> 'offered' THEN
    RETURN jsonb_build_object('success', false, 'message', 'This delivery request is no longer available.');
  END IF;
  IF v_a.expires_at <= NOW() THEN
    PERFORM public.tez_assign_nearest_rider(v_order.id);
    RETURN jsonb_build_object('success', false, 'message', 'This delivery request has expired.');
  END IF;

  IF NOT COALESCE(p_accept, FALSE) THEN
    UPDATE public.rider_assignments
       SET status = 'rejected', responded_at = NOW(),
           response_reason = COALESCE(NULLIF(btrim(p_reason), ''), 'Declined by rider')
     WHERE id = p_assignment_id;
    PERFORM public.tez_assign_nearest_rider(v_order.id); -- if everyone declined, moves on
    RETURN jsonb_build_object('success', true, 'accepted', false, 'message', 'Request declined.');
  END IF;

  IF v_order.rider_id IS NOT NULL
     OR public.tez_norm_status(v_order.order_status) NOT IN ('waiting_for_rider', 'ready_for_pickup') THEN
    UPDATE public.rider_assignments
       SET status = 'cancelled', responded_at = NOW(), response_reason = 'Order no longer available'
     WHERE id = p_assignment_id;
    RETURN jsonb_build_object('success', false, 'message', 'Another rider already took this order.');
  END IF;

  SELECT count(*) INTO v_load FROM public.orders
   WHERE rider_id = v_rider
     AND public.tez_norm_status(order_status) IN ('rider_assigned', 'rider_at_vendor', 'picked_up', 'on_the_way');
  IF v_load >= v_max_active OR public.tez_rider_is_busy(v_rider) THEN
    RETURN jsonb_build_object('success', false, 'message', 'Complete your current job before accepting another.');
  END IF;

  UPDATE public.rider_assignments SET status = 'accepted', responded_at = NOW() WHERE id = p_assignment_id;
  UPDATE public.orders SET rider_id = v_rider, order_status = 'rider_assigned', auto_assigned = FALSE
   WHERE id = v_order.id;
  UPDATE public.riders SET is_available = FALSE, isavailable = FALSE WHERE userid = v_rider;

  -- Withdraw the request from every other rider's dashboard.
  FOR v_other IN
    UPDATE public.rider_assignments
       SET status = 'cancelled', responded_at = NOW(), response_reason = 'Accepted by another rider'
     WHERE orderid = v_order.id AND status = 'offered' AND id <> p_assignment_id
     RETURNING riderid
  LOOP
    PERFORM public.tez_notify(v_other.riderid, 'Request Taken',
      'Order #' || v_order.id || ' was accepted by another rider.', 'delivery_request', v_order.id);
  END LOOP;
  -- (The delivery OTP is created only when the rider reaches the customer.)

  RETURN jsonb_build_object('success', true, 'accepted', true, 'order_id', v_order.id,
    'message', 'Delivery accepted. Head to the pickup location.');
END;
$$;

-- Rider drops an order before pickup → 'released' (never re-offered to them).
CREATE OR REPLACE FUNCTION public.rider_cancel_assignment(p_order_id BIGINT, p_reason TEXT DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_rider BIGINT := public.tez_app_user_id('rider');
  v_order public.orders%ROWTYPE;
BEGIN
  IF v_rider IS NULL THEN
    RETURN jsonb_build_object('success', false, 'message', 'Only rider accounts can do this.');
  END IF;
  PERFORM set_config('tez.actor_role', 'rider', true);

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR v_order.rider_id IS DISTINCT FROM v_rider THEN
    RETURN jsonb_build_object('success', false, 'message', 'You are not assigned to this order.');
  END IF;
  IF public.tez_norm_status(v_order.order_status) NOT IN ('rider_assigned', 'rider_at_vendor') THEN
    RETURN jsonb_build_object('success', false,
      'message', 'Orders that are already picked up cannot be dropped. Report a delivery issue instead.');
  END IF;

  UPDATE public.rider_assignments
     SET status = 'released', responded_at = NOW(),
         response_reason = COALESCE(NULLIF(btrim(p_reason), ''), 'Released by rider')
   WHERE orderid = p_order_id AND riderid = v_rider AND status IN ('accepted', 'auto_assigned');

  UPDATE public.orders SET rider_id = NULL, order_status = 'waiting_for_rider', auto_assigned = FALSE
   WHERE id = p_order_id;
  PERFORM public.tez_refresh_rider_availability(v_rider);
  PERFORM public.tez_assign_nearest_rider(p_order_id);

  RETURN jsonb_build_object('success', true, 'message', 'Assignment released. The order is being reassigned.');
END;
$$;

-- ------------------------------------------------------------------------------
-- 4. Rider offers list: broadcast requests + automatic assignments to confirm
-- ------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.get_rider_offers()
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_rider BIGINT := public.tez_app_user_id('rider');
  v_rec RECORD;
  v_orders JSONB;
  v_errands JSONB;
BEGIN
  IF v_rider IS NULL THEN RETURN '[]'::JSONB; END IF;

  FOR v_rec IN SELECT DISTINCT orderid FROM public.rider_assignments
               WHERE riderid = v_rider AND status IN ('offered', 'auto_assigned') AND expires_at <= NOW()
                 AND orderid IS NOT NULL LOOP
    PERFORM public.tez_assign_nearest_rider(v_rec.orderid);
  END LOOP;
  PERFORM public.tez_expire_errand_offers();

  SELECT COALESCE(jsonb_agg(jsonb_build_object(
      'kind', 'order',
      'auto_assigned', ra.status = 'auto_assigned',
      'assignment_id', ra.id,
      'order_id', o.id,
      'offered_at', ra.offered_at,
      'expires_at', ra.expires_at,
      'server_time', NOW(),
      'distance_km', ra.distance_km,
      'pickup_lat', o.pickup_lat,
      'pickup_lng', o.pickup_lng,
      'pickup_name', COALESCE(
        (SELECT COALESCE(NULLIF(btrim(vv.store_name), ''), NULLIF(btrim(u.business_name), ''), u.name)
           FROM public.users u LEFT JOIN public.vendors vv ON vv.user_id = u.id
          WHERE u.id = (SELECT p.vendor_user_id FROM public.tez_resolve_pickup(o.id) p)
          LIMIT 1), 'Customer pickup'),
      'pickup_address', (SELECT u.business_address FROM public.users u
                          WHERE u.id = (SELECT p.vendor_user_id FROM public.tez_resolve_pickup(o.id) p)),
      'dropoff_address', o.delivery_address,
      'dropoff_lat', o.delivery_lat,
      'dropoff_lng', o.delivery_lng,
      'trip_km', round(public.tez_haversine_km(o.pickup_lat, o.pickup_lng,
                   o.delivery_lat::DOUBLE PRECISION, o.delivery_lng::DOUBLE PRECISION)::NUMERIC, 2),
      'delivery_fee', COALESCE(NULLIF(o.fare, 0), o.delivery_fee, 0),
      'estimated_earning', round(COALESCE(NULLIF(o.fare, 0), o.delivery_fee, 0)
                                 * COALESCE(NULLIF(o.commission_rate_rider, 0), 90) / 100.0),
      'cash_to_collect', CASE WHEN lower(COALESCE(o.payment_method, 'cod')) = 'cod' THEN o.amount ELSE 0 END,
      'payment_method', o.payment_method,
      'delivery_speed', o.delivery_speed,
      'stores_count', (SELECT count(*) FROM public.vendor_orders vo
                        WHERE vo.order_id = o.id AND public.tez_norm_vendor_status(vo.status) <> 'cancelled'),
      'items_count', (SELECT COALESCE(sum(oi.quantity), 0) FROM public.order_items oi
                        JOIN public.vendor_orders vo ON vo.id = oi.vendor_order_id
                       WHERE vo.order_id = o.id)
    ) ORDER BY ra.offered_at), '[]'::JSONB)
    INTO v_orders
    FROM public.rider_assignments ra
    JOIN public.orders o ON o.id = ra.orderid
   WHERE ra.riderid = v_rider AND ra.status IN ('offered', 'auto_assigned') AND ra.expires_at > NOW();

  SELECT COALESCE(jsonb_agg(jsonb_build_object(
      'kind', 'errand',
      'assignment_id', ra.id,
      'errand_id', e.id,
      'offered_at', ra.offered_at,
      'expires_at', ra.expires_at,
      'server_time', NOW(),
      'distance_km', ra.distance_km,
      'errand', to_jsonb(e),
      'image_paths', (SELECT COALESCE(jsonb_agg(i.storage_path ORDER BY i.id), '[]'::JSONB)
                        FROM public.personal_errand_images i
                       WHERE i.errand_id = e.id AND i.kind = 'reference')
    ) ORDER BY ra.offered_at), '[]'::JSONB)
    INTO v_errands
    FROM public.rider_assignments ra
    JOIN public.personal_errands e ON e.id = ra.errandid
   WHERE ra.riderid = v_rider AND ra.status = 'offered' AND ra.expires_at > NOW();

  RETURN v_orders || v_errands;
END;
$$;

-- ------------------------------------------------------------------------------
-- 5. Delivery stages (single state machine for every app)
-- ------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.rider_update_delivery_stage(p_order_id BIGINT, p_stage TEXT)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_rider BIGINT := public.tez_app_user_id('rider');
  v_order public.orders%ROWTYPE;
  v_status TEXT;
  v_stage TEXT := lower(btrim(COALESCE(p_stage, '')));
  v_radius DOUBLE PRECISION := public.tez_setting_num('pickup_arrival_radius_km', 1);
  v_customer_m DOUBLE PRECISION := public.tez_setting_num('customer_arrival_radius_m', 50);
  v_r RECORD;
  v_dist DOUBLE PRECISION;
BEGIN
  IF v_rider IS NULL THEN
    RETURN jsonb_build_object('success', false, 'message', 'Only rider accounts can update deliveries.');
  END IF;
  PERFORM set_config('tez.actor_role', 'rider', true);

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR v_order.rider_id IS DISTINCT FROM v_rider THEN
    RETURN jsonb_build_object('success', false, 'message', 'You are not assigned to this order.');
  END IF;
  v_status := public.tez_norm_status(v_order.order_status);

  IF EXISTS (SELECT 1 FROM public.rider_assignments
              WHERE orderid = p_order_id AND riderid = v_rider AND status = 'auto_assigned') THEN
    RETURN jsonb_build_object('success', false, 'message', 'Confirm the assignment first.');
  END IF;

  -- Rider's latest live position (for the arrival checks).
  SELECT latitude::DOUBLE PRECISION AS lat, longitude::DOUBLE PRECISION AS lng, location_updated_at
    INTO v_r FROM public.riders WHERE userid = v_rider
   ORDER BY location_updated_at DESC NULLS LAST LIMIT 1;

  IF v_stage = 'arrived_at_vendor' THEN
    IF v_status <> 'rider_assigned' THEN
      RETURN jsonb_build_object('success', false, 'message', 'This order is not waiting for you at the pickup.');
    END IF;
    IF v_radius > 0 AND v_order.pickup_lat IS NOT NULL
       AND v_r.lat IS NOT NULL AND v_r.location_updated_at > NOW() - INTERVAL '5 minutes' THEN
      v_dist := public.tez_haversine_km(v_r.lat, v_r.lng, v_order.pickup_lat, v_order.pickup_lng);
      IF v_dist > v_radius THEN
        RETURN jsonb_build_object('success', false,
          'message', 'You appear to be ' || round(v_dist::NUMERIC, 1) || ' km from the pickup location. Move closer and try again.');
      END IF;
    END IF;
    UPDATE public.orders SET order_status = 'rider_at_vendor' WHERE id = p_order_id;
    RETURN jsonb_build_object('success', true, 'status', 'rider_at_vendor', 'message', 'Store notified that you have arrived.');

  ELSIF v_stage = 'picked_up' THEN
    IF v_status NOT IN ('rider_assigned', 'rider_at_vendor') THEN
      RETURN jsonb_build_object('success', false, 'message', 'This order cannot be picked up in its current state.');
    END IF;
    UPDATE public.orders SET order_status = 'picked_up' WHERE id = p_order_id;
    UPDATE public.vendor_orders SET picked_up_at = NOW()
     WHERE order_id = p_order_id AND public.tez_norm_vendor_status(status) <> 'cancelled';
    UPDATE public.orders SET order_status = 'on_the_way' WHERE id = p_order_id;
    RETURN jsonb_build_object('success', true, 'status', 'on_the_way',
      'message', 'Pickup confirmed. Delivery started — share your live location until you reach the customer.');

  ELSIF v_stage = 'arrived_at_customer' THEN
    IF v_status NOT IN ('picked_up', 'on_the_way') THEN
      RETURN jsonb_build_object('success', false, 'message', 'Confirm pickup before arriving at the customer.');
    END IF;
    IF v_order.rider_arrived_customer_at IS NOT NULL THEN
      RETURN jsonb_build_object('success', true, 'status', 'arrived_at_customer',
        'message', 'Already marked as arrived. Ask the customer for their OTP.');
    END IF;
    IF v_order.delivery_lat IS NULL OR v_order.delivery_lng IS NULL THEN
      RETURN jsonb_build_object('success', false, 'message', 'The delivery location is missing. Contact support.');
    END IF;
    IF v_r.lat IS NULL OR v_r.location_updated_at < NOW() - INTERVAL '2 minutes' THEN
      RETURN jsonb_build_object('success', false, 'message', 'Your live location is not updating. Turn on GPS and try again.');
    END IF;
    v_dist := public.tez_haversine_km(v_r.lat, v_r.lng,
                v_order.delivery_lat::DOUBLE PRECISION, v_order.delivery_lng::DOUBLE PRECISION) * 1000;
    IF v_dist > v_customer_m THEN
      RETURN jsonb_build_object('success', false, 'distance_m', round(v_dist::NUMERIC),
        'message', 'You are ' || round(v_dist::NUMERIC) || ' m from the customer. Come within ' ||
                   round(v_customer_m::NUMERIC) || ' m to continue.');
    END IF;
    UPDATE public.orders SET rider_arrived_customer_at = NOW() WHERE id = p_order_id;
    PERFORM public.tez_issue_delivery_otp(p_order_id, FALSE);
    PERFORM public.tez_notify(v_order.user_id, 'Your Rider Has Arrived 📍',
      'Your rider is at your location. Share the 6-digit delivery OTP only after you receive your order.',
      'order', p_order_id);
    RETURN jsonb_build_object('success', true, 'status', 'arrived_at_customer',
      'message', 'Arrival confirmed. The customer received their OTP — take the delivery photo and enter it.');
  END IF;

  RETURN jsonb_build_object('success', false, 'message', 'Unknown stage: ' || COALESCE(p_stage, ''));
END;
$$;

-- ------------------------------------------------------------------------------
-- 6. OTP only after arrival at the customer
-- ------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.tez_issue_delivery_otp(
  p_order_id BIGINT,
  p_is_resend BOOLEAN DEFAULT FALSE
) RETURNS VOID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
DECLARE
  v_user BIGINT;
  v_arrived TIMESTAMPTZ;
  v_bytes BYTEA;
  v_num BIGINT;
  v_plain TEXT;
  v_email TEXT;
  v_name TEXT;
BEGIN
  SELECT user_id, rider_arrived_customer_at INTO v_user, v_arrived FROM public.orders WHERE id = p_order_id;
  -- The OTP is created when the rider reaches the customer (≤ 50 m), never earlier.
  IF v_arrived IS NULL THEN RETURN; END IF;

  v_bytes := gen_random_bytes(4);
  v_num := ((get_byte(v_bytes, 0)::BIGINT << 24) |
            (get_byte(v_bytes, 1)::BIGINT << 16) |
            (get_byte(v_bytes, 2)::BIGINT << 8) |
             get_byte(v_bytes, 3)::BIGINT) % 900000;
  v_plain := (100000 + v_num)::TEXT;

  INSERT INTO public.delivery_otps
    (order_id, otp_hash, expires_at, attempts, max_attempts, used_at, last_resend_at, created_at)
  VALUES
    (p_order_id, encode(digest(v_plain, 'sha256'), 'hex'), NOW() + INTERVAL '24 hours', 0, 5, NULL, NOW(), NOW())
  ON CONFLICT (order_id) DO UPDATE
    SET otp_hash = EXCLUDED.otp_hash, expires_at = EXCLUDED.expires_at, attempts = 0,
        max_attempts = 5, used_at = NULL, last_resend_at = NOW();

  UPDATE public.orders SET delivery_otp = NULL WHERE id = p_order_id AND delivery_otp IS NOT NULL;

  PERFORM public.tez_notify(v_user,
    CASE WHEN p_is_resend THEN 'New Delivery OTP' ELSE 'Delivery OTP' END,
    'Your delivery OTP is ' || v_plain || ' for order #' || p_order_id ||
      '. Share it with your rider only when they reach your doorstep.',
    'order', p_order_id);

  BEGIN
    SELECT email, name INTO v_email, v_name FROM public.users WHERE id = v_user;
    IF COALESCE(btrim(v_email), '') <> '' THEN
      INSERT INTO public.email_outbox (to_email, subject, body_text, template, status)
      VALUES (v_email, 'Tez Rider Delivery OTP for Order #' || p_order_id,
        'Hi ' || COALESCE(NULLIF(btrim(v_name), ''), 'Customer') || E',\n\n' ||
        'Your 6-digit delivery OTP is: ' || v_plain || E'\n\n' ||
        E'Share it with your rider only when they reach your doorstep.\n\nThank you for choosing Tez Rider!',
        'otp', 'pending');
    END IF;
  EXCEPTION WHEN OTHERS THEN
    NULL; -- email is best-effort; the in-app notification is authoritative
  END;
END;
$$;

CREATE OR REPLACE FUNCTION public.resend_delivery_otp(p_order_id BIGINT, p_user_id BIGINT)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
DECLARE
  v_order public.orders%ROWTYPE;
  v_otp RECORD;
BEGIN
  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR NOT (
       v_order.rider_id IN (SELECT public.tez_app_user_ids())
       OR v_order.user_id IN (SELECT public.tez_app_user_ids())
       OR public.tez_is_admin()) THEN
    RETURN jsonb_build_object('success', false, 'message', 'Order not found.');
  END IF;
  IF public.tez_norm_status(v_order.order_status) NOT IN ('picked_up', 'on_the_way') THEN
    RETURN jsonb_build_object('success', false, 'message', 'No delivery in progress for this order.');
  END IF;
  IF v_order.rider_arrived_customer_at IS NULL THEN
    RETURN jsonb_build_object('success', false,
      'message', 'The OTP is sent when the rider reaches the customer (within 50 m).');
  END IF;

  SELECT * INTO v_otp FROM public.delivery_otps WHERE order_id = p_order_id;
  IF FOUND AND v_otp.used_at IS NOT NULL THEN
    RETURN jsonb_build_object('success', false, 'message', 'This order has already been delivered.');
  END IF;
  IF FOUND AND v_otp.last_resend_at IS NOT NULL AND v_otp.last_resend_at > NOW() - INTERVAL '60 seconds' THEN
    RETURN jsonb_build_object('success', false,
      'message', 'Please wait ' ||
        CEIL(EXTRACT(EPOCH FROM (v_otp.last_resend_at + INTERVAL '60 seconds' - NOW())))::INT ||
        's before requesting a new OTP.');
  END IF;

  PERFORM public.tez_issue_delivery_otp(p_order_id, TRUE);
  RETURN jsonb_build_object('success', true, 'message', 'A new OTP was sent to the customer.');
END;
$$;

-- ------------------------------------------------------------------------------
-- 7. Guards (defence in depth; no other completion path can bypass them)
-- ------------------------------------------------------------------------------
-- "Delivered" only after the arrival check (verify_order_delivery_otp also
-- requires the photo, GPS and the OTP that exists only after arrival).
CREATE OR REPLACE FUNCTION public.tez_delivered_requires_arrival()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = public, pg_temp
AS $$
BEGIN
  IF public.tez_norm_status(NEW.order_status) = 'delivered'
     AND public.tez_norm_status(OLD.order_status) IS DISTINCT FROM 'delivered'
     AND NEW.rider_id IS NOT NULL
     AND NEW.rider_arrived_customer_at IS NULL
     AND NOT public.tez_is_admin() THEN
    RAISE EXCEPTION 'Reach the customer (within 50 m) and verify their OTP before completing the delivery.'
      USING ERRCODE = 'P0001';
  END IF;
  RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS trg_b_delivered_requires_arrival ON public.orders;
CREATE TRIGGER trg_b_delivered_requires_arrival
  BEFORE UPDATE OF order_status ON public.orders
  FOR EACH ROW EXECUTE FUNCTION public.tez_delivered_requires_arrival();

-- Cancelled order: withdraw automatic assignments too (v3 already withdraws
-- 'offered' and 'accepted').
CREATE OR REPLACE FUNCTION public.tez_cancel_auto_assignments()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_rec RECORD;
BEGIN
  IF public.tez_norm_status(NEW.order_status) IN ('cancelled', 'rejected')
     AND public.tez_norm_status(OLD.order_status) NOT IN ('cancelled', 'rejected') THEN
    FOR v_rec IN
      UPDATE public.rider_assignments
         SET status = 'cancelled', responded_at = NOW(), response_reason = 'Order cancelled'
       WHERE orderid = NEW.id AND status = 'auto_assigned'
       RETURNING riderid
    LOOP
      PERFORM public.tez_refresh_rider_availability(v_rec.riderid);
    END LOOP;
  END IF;
  RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS trg_z_cancel_auto_assignments ON public.orders;
CREATE TRIGGER trg_z_cancel_auto_assignments
  AFTER UPDATE OF order_status ON public.orders
  FOR EACH ROW EXECUTE FUNCTION public.tez_cancel_auto_assignments();

-- Old helper that let any rider claim an order directly is retired: every
-- assignment now goes through broadcast / automatic assignment.
DO $$ BEGIN
  EXECUTE 'REVOKE ALL ON FUNCTION public.accept_order_for_delivery(BIGINT, BIGINT) FROM PUBLIC, anon, authenticated';
EXCEPTION WHEN OTHERS THEN NULL; END $$;

DO $$
DECLARE f TEXT;
BEGIN
  FOREACH f IN ARRAY ARRAY['tez_delivered_requires_arrival()', 'tez_cancel_auto_assignments()'] LOOP
    EXECUTE 'REVOKE ALL ON FUNCTION public.' || f || ' FROM PUBLIC';
  END LOOP;
END $$;
