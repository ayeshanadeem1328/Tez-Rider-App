-- 1) Tailor "Busy / No more bookings" is stored on the server and respected:
--    busy shops are hidden from the tailor list and their bookings are refused.
-- 2) Store open/closed switch and opening hours are respected at checkout:
--    no order can be placed with a closed store.
-- Only app requests (signed-in users) are checked, so SQL-editor demo scripts
-- keep working. Safe to run more than once.

-- ---------------------------------------------------------------------------
-- 1. Tailor busy status
-- ---------------------------------------------------------------------------
ALTER TABLE public.tailoring_vendor_profiles ADD COLUMN IF NOT EXISTS busy_until  DATE;
ALTER TABLE public.tailoring_vendor_profiles ADD COLUMN IF NOT EXISTS busy_reason TEXT;
ALTER TABLE public.tailoring_vendor_profiles ADD COLUMN IF NOT EXISTS avg_days    INTEGER;

-- Same as errand_tailor_selection_migration.sql, plus the 'busy' check.
-- 'available' | 'inactive' | 'closed' | 'busy' | 'full' | 'not_found' for a date.
CREATE OR REPLACE FUNCTION public.tez_tailor_status(p_vendor BIGINT, p_date DATE)
RETURNS TEXT
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_user RECORD;
  v_shop RECORD;
  v_booked INT := 0;
  v_n INT := 0;
BEGIN
  SELECT * INTO v_shop FROM public.tez_tailor_shops() s WHERE s.vendor_id = p_vendor;
  IF NOT FOUND THEN RETURN 'not_found'; END IF;

  SELECT is_blocked, verification_status INTO v_user FROM public.users WHERE id = p_vendor;
  IF COALESCE(v_user.is_blocked, FALSE)
     OR lower(COALESCE(v_user.verification_status, 'approved')) NOT IN ('approved', 'verified', 'active')
     OR NOT v_shop.profile_active THEN
    RETURN 'inactive';
  END IF;

  -- Busy / Eid rush: no bookings up to and including busy_until.
  IF EXISTS (SELECT 1 FROM public.tailoring_vendor_profiles p
              WHERE p.vendor_id = p_vendor AND p.busy_until IS NOT NULL AND p.busy_until >= p_date) THEN
    RETURN 'busy';
  END IF;

  -- Holidays / closures, and working days when the shop set them.
  IF EXISTS (SELECT 1 FROM jsonb_array_elements_text(
               CASE WHEN jsonb_typeof(v_shop.holidays) = 'array' THEN v_shop.holidays ELSE '[]'::JSONB END) d
              WHERE d = p_date::TEXT)
     OR EXISTS (SELECT 1 FROM jsonb_array_elements_text(
               CASE WHEN jsonb_typeof(v_shop.closures) = 'array' THEN v_shop.closures ELSE '[]'::JSONB END) d
              WHERE d = p_date::TEXT) THEN
    RETURN 'closed';
  END IF;
  IF jsonb_typeof(v_shop.working_days) = 'array' AND jsonb_array_length(v_shop.working_days) > 0
     AND NOT EXISTS (SELECT 1 FROM jsonb_array_elements_text(v_shop.working_days) d
                      WHERE lower(left(btrim(d), 3)) = lower(to_char(p_date, 'Dy'))) THEN
    RETURN 'closed';
  END IF;

  -- Active bookings that day: stitching bookings + tailor errands.
  BEGIN
    SELECT count(*) INTO v_n FROM public.tailoring_requests t
     WHERE t.vendor_id = p_vendor AND t.booking_date = p_date
       AND upper(COALESCE(t.status, '')) NOT IN ('REJECTED', 'CANCELLED', 'COMPLETED', 'DELIVERED');
    v_booked := v_booked + COALESCE(v_n, 0);
  EXCEPTION WHEN OTHERS THEN NULL; -- tailoring module not migrated
  END;
  SELECT count(*) INTO v_n FROM public.personal_errands e
   WHERE e.tailor_vendor_id = p_vendor AND e.tailor_booking_date = p_date
     AND upper(COALESCE(e.status, '')) NOT IN ('CANCELLED', 'COMPLETED');
  v_booked := v_booked + COALESCE(v_n, 0);

  IF v_booked >= GREATEST(COALESCE(v_shop.capacity, 10), 0) THEN RETURN 'full'; END IF;
  RETURN 'available';
END;
$$;
REVOKE ALL ON FUNCTION public.tez_tailor_status(BIGINT, DATE) FROM PUBLIC;

-- Stitching bookings: refuse a shop that switched off bookings or is busy/closed.
CREATE OR REPLACE FUNCTION public.tez_tailoring_requests_busy_guard()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_date DATE := COALESCE(NEW.booking_date, (NOW() AT TIME ZONE 'Asia/Karachi')::DATE);
  v_status TEXT;
BEGIN
  IF auth.uid() IS NULL OR NEW.vendor_id IS NULL THEN RETURN NEW; END IF;
  IF EXISTS (SELECT 1 FROM public.tailoring_vendor_profiles p
              WHERE p.vendor_id = NEW.vendor_id AND p.is_active = FALSE) THEN
    RAISE EXCEPTION 'This tailor is not taking bookings right now.' USING ERRCODE = 'P0001';
  END IF;
  v_status := public.tez_tailor_status(NEW.vendor_id, v_date);
  IF v_status IN ('busy', 'closed') THEN
    RAISE EXCEPTION 'This tailor is not taking bookings right now.' USING ERRCODE = 'P0001';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS tez_tailoring_requests_busy_guard ON public.tailoring_requests;
CREATE TRIGGER tez_tailoring_requests_busy_guard
  BEFORE INSERT ON public.tailoring_requests
  FOR EACH ROW EXECUTE FUNCTION public.tez_tailoring_requests_busy_guard();

-- ---------------------------------------------------------------------------
-- 2. Store open / closed and opening hours (Pakistan time)
-- ---------------------------------------------------------------------------
-- TRUE when the store is switched on and the time now is inside its hours.
-- Hours that are missing, unreadable or equal (e.g. 00:00-00:00) mean 24 hours.
-- Closing before opening (e.g. 18:00-02:00) means open overnight.
CREATE OR REPLACE FUNCTION public.tez_store_is_open(p_vendor BIGINT)
RETURNS BOOLEAN
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_open_flag BOOLEAN;
  v_open_txt TEXT;
  v_close_txt TEXT;
  v_open TIME;
  v_close TIME;
  v_now TIME := (NOW() AT TIME ZONE 'Asia/Karachi')::TIME;
BEGIN
  SELECT is_store_open, opening_time, closing_time
    INTO v_open_flag, v_open_txt, v_close_txt
    FROM public.users WHERE id = p_vendor;
  IF NOT FOUND THEN RETURN TRUE; END IF;
  IF v_open_flag = FALSE THEN RETURN FALSE; END IF;

  BEGIN
    v_open := NULLIF(btrim(v_open_txt), '')::TIME;
    v_close := NULLIF(btrim(v_close_txt), '')::TIME;
  EXCEPTION WHEN OTHERS THEN
    RETURN TRUE;
  END;
  IF v_open IS NULL OR v_close IS NULL OR v_open = v_close THEN RETURN TRUE; END IF;
  IF v_open < v_close THEN
    RETURN v_now >= v_open AND v_now < v_close;
  END IF;
  RETURN v_now >= v_open OR v_now < v_close;
END;
$$;
REVOKE ALL ON FUNCTION public.tez_store_is_open(BIGINT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.tez_store_is_open(BIGINT) TO authenticated;

-- Checkout: which of these stores are closed right now.
CREATE OR REPLACE FUNCTION public.tez_closed_vendors(p_vendor_ids BIGINT[])
RETURNS JSONB
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'vendor_id', u.id,
           'name', COALESCE(NULLIF(btrim((SELECT v.store_name FROM public.vendors v
                                           WHERE v.user_id = u.id ORDER BY v.id LIMIT 1)), ''), u.name),
           'is_store_open', COALESCE(u.is_store_open, TRUE),
           'opening_time', u.opening_time,
           'closing_time', u.closing_time)), '[]'::JSONB)
    FROM public.users u
   WHERE u.id = ANY(p_vendor_ids)
     AND NOT public.tez_store_is_open(u.id);
$$;
REVOKE ALL ON FUNCTION public.tez_closed_vendors(BIGINT[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.tez_closed_vendors(BIGINT[]) TO authenticated;

-- Server-side guard: an app user cannot send an order to a closed store.
CREATE OR REPLACE FUNCTION public.tez_vendor_orders_store_open_guard()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF auth.uid() IS NULL OR NEW.vendor_id IS NULL THEN RETURN NEW; END IF;
  IF NOT public.tez_store_is_open(NEW.vendor_id) THEN
    RAISE EXCEPTION 'This store is closed right now.' USING ERRCODE = 'P0001';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS tez_vendor_orders_store_open_guard ON public.vendor_orders;
CREATE TRIGGER tez_vendor_orders_store_open_guard
  BEFORE INSERT ON public.vendor_orders
  FOR EACH ROW EXECUTE FUNCTION public.tez_vendor_orders_store_open_guard();
