-- ==============================================================================
-- TEZ RIDER — PERSONAL ERRANDS: TAILOR CHOICE (OWN TAILOR / REGISTERED TAILOR)
-- ------------------------------------------------------------------------------
-- A "Tailor" personal errand now records which tailor the rider goes to:
--   * own        — the customer's own tailor (any shop, not registered):
--                  name / phone optional, full address + map point required.
--   * registered — a Tez Rider tailor shop chosen from the available list.
--                  The server fills the shop's real name, phone, address and
--                  location (client values are not trusted) and re-checks
--                  availability at submit time under a lock (no double booking).
-- tailor_leg says whether the tailor is the pickup ("collect from tailor") or
-- the drop-off ("take clothes to tailor"); that leg's address/point/contact
-- is filled from the tailor, so the rider's existing navigation and call
-- buttons work unchanged. The existing errand rider workflow is not changed.
--
-- Availability of a registered tailor on a date (tez_tailor_status):
--   active + approved + not suspended, open that day (working days, holiday /
--   closure dates), and fewer active bookings than its daily capacity
--   (tailoring_requests + tailor errands that are not cancelled/completed).
--   It updates automatically as bookings are created, cancelled or completed.
--
-- Security: errands keep their existing RLS (customer: own rows; rider: only
-- errands offered/assigned to them; updates through RPCs/admin only).
-- get_available_tailors returns only public shop details of approved tailors.
-- Additive, existing errands unaffected (all new columns are nullable).
-- Run AFTER personal_errands_v2 and enhancement_features migrations.
-- ==============================================================================

-- 1. Errand columns ------------------------------------------------------------
ALTER TABLE public.personal_errands ADD COLUMN IF NOT EXISTS tailor_source TEXT;
ALTER TABLE public.personal_errands ADD COLUMN IF NOT EXISTS tailor_leg TEXT;
ALTER TABLE public.personal_errands ADD COLUMN IF NOT EXISTS tailor_vendor_id BIGINT;
ALTER TABLE public.personal_errands ADD COLUMN IF NOT EXISTS tailor_name TEXT;
ALTER TABLE public.personal_errands ADD COLUMN IF NOT EXISTS tailor_phone TEXT;
ALTER TABLE public.personal_errands ADD COLUMN IF NOT EXISTS tailor_address TEXT;
ALTER TABLE public.personal_errands ADD COLUMN IF NOT EXISTS tailor_lat DOUBLE PRECISION;
ALTER TABLE public.personal_errands ADD COLUMN IF NOT EXISTS tailor_lng DOUBLE PRECISION;
ALTER TABLE public.personal_errands ADD COLUMN IF NOT EXISTS tailor_instructions TEXT;
ALTER TABLE public.personal_errands ADD COLUMN IF NOT EXISTS tailor_booking_date DATE;

DO $$ BEGIN
  ALTER TABLE public.personal_errands
    ADD CONSTRAINT personal_errands_tailor_source_chk CHECK (tailor_source IS NULL OR tailor_source IN ('own', 'registered'));
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN
  ALTER TABLE public.personal_errands
    ADD CONSTRAINT personal_errands_tailor_leg_chk CHECK (tailor_leg IS NULL OR tailor_leg IN ('pickup', 'dropoff'));
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN
  ALTER TABLE public.personal_errands
    ADD CONSTRAINT personal_errands_tailor_vendor_fk FOREIGN KEY (tailor_vendor_id)
    REFERENCES public.users(id) ON DELETE SET NULL;
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

CREATE INDEX IF NOT EXISTS personal_errands_tailor_booking_idx
  ON public.personal_errands (tailor_vendor_id, tailor_booking_date) WHERE tailor_vendor_id IS NOT NULL;

-- 2. Registered tailor shops (real data only) -----------------------------------
-- A vendor is a tailor when it has a tailoring profile or its store category
-- says tailor / stitching. Columns are read through to_jsonb so projects with
-- slightly different vendor schemas still work.
CREATE OR REPLACE FUNCTION public.tez_tailor_shops()
RETURNS TABLE (
  vendor_id BIGINT, shop_name TEXT, address TEXT, phone TEXT,
  lat DOUBLE PRECISION, lng DOUBLE PRECISION, rating NUMERIC,
  capacity INT, profile_active BOOLEAN, working_days JSONB, holidays JSONB, closures JSONB
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT u.id,
         COALESCE(NULLIF(btrim(p.shop_name), ''), NULLIF(btrim(to_jsonb(v) ->> 'store_name'), ''),
                  NULLIF(btrim(to_jsonb(u) ->> 'business_name'), ''), u.name),
         COALESCE(NULLIF(btrim(p.address), ''), NULLIF(btrim(to_jsonb(v) ->> 'address'), ''),
                  NULLIF(btrim(to_jsonb(u) ->> 'business_address'), '')),
         COALESCE(NULLIF(btrim(to_jsonb(v) ->> 'business_contact'), ''), NULLIF(btrim(u.phone), '')),
         COALESCE(p.latitude::DOUBLE PRECISION, NULLIF(to_jsonb(v) ->> 'latitude', '')::DOUBLE PRECISION),
         COALESCE(p.longitude::DOUBLE PRECISION, NULLIF(to_jsonb(v) ->> 'longitude', '')::DOUBLE PRECISION),
         NULLIF(p.rating, 0),
         COALESCE(p.daily_booking_capacity, 10),
         COALESCE(p.is_active, TRUE),
         COALESCE(p.working_days, '[]'::JSONB),
         COALESCE(p.holiday_dates, '[]'::JSONB),
         COALESCE(p.closure_dates, '[]'::JSONB)
    FROM public.users u
    LEFT JOIN public.tailoring_vendor_profiles p ON p.vendor_id = u.id
    LEFT JOIN LATERAL (SELECT * FROM public.vendors vv WHERE vv.user_id = u.id ORDER BY vv.id LIMIT 1) v ON TRUE
   WHERE lower(COALESCE(u.role, '')) = 'vendor'
     AND (p.vendor_id IS NOT NULL
          OR lower(COALESCE(to_jsonb(v) ->> 'category', '') || ' ' || COALESCE(to_jsonb(u) ->> 'category', ''))
             ~ '(tailor|stitch)')
$$;
REVOKE ALL ON FUNCTION public.tez_tailor_shops() FROM PUBLIC;

-- 'available' | 'inactive' | 'closed' | 'full' | 'not_found' for a date.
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

-- 3. Customer list: available registered tailors for a date ---------------------
CREATE OR REPLACE FUNCTION public.get_available_tailors(p_date DATE DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_date DATE := COALESCE(p_date, (NOW() AT TIME ZONE 'Asia/Karachi')::DATE);
BEGIN
  IF auth.uid() IS NULL THEN RETURN '[]'::JSONB; END IF;
  RETURN COALESCE((
    SELECT jsonb_agg(jsonb_build_object(
             'vendor_id', s.vendor_id,
             'shop_name', s.shop_name,
             'address', s.address,
             'phone', s.phone,
             'lat', s.lat,
             'lng', s.lng,
             'rating', s.rating,
             'services', COALESCE((SELECT jsonb_agg(ts.name ORDER BY ts.name)
                                     FROM public.tailoring_services ts
                                    WHERE ts.vendor_id = s.vendor_id AND ts.is_active), '[]'::JSONB),
             'status', 'available',
             'booking_date', v_date)
           ORDER BY s.rating DESC NULLS LAST, s.shop_name)
      FROM public.tez_tailor_shops() s
     WHERE s.lat IS NOT NULL AND s.lng IS NOT NULL AND NOT (s.lat = 0 AND s.lng = 0)
       AND COALESCE(btrim(s.address), '') <> ''
       AND public.tez_tailor_status(s.vendor_id, v_date) = 'available'
  ), '[]'::JSONB);
END;
$$;
REVOKE ALL ON FUNCTION public.get_available_tailors(DATE) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_available_tailors(DATE) TO authenticated;

-- 4. Validation on submit (runs before the pricing trigger trg_a_…) ---------------
CREATE OR REPLACE FUNCTION public.tez_errands_tailor_before_insert()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_shop RECORD;
  v_status TEXT;
BEGIN
  IF NEW.tailor_source IS NULL THEN
    RETURN NEW; -- not a tailor-choice errand: unchanged behaviour
  END IF;
  NEW.tailor_leg := COALESCE(NULLIF(NEW.tailor_leg, ''), 'dropoff');
  NEW.tailor_booking_date := COALESCE(
    (NEW.scheduled_for AT TIME ZONE 'Asia/Karachi')::DATE, (NOW() AT TIME ZONE 'Asia/Karachi')::DATE);
  NEW.tailor_instructions := NULLIF(left(btrim(COALESCE(NEW.tailor_instructions, '')), 500), '');

  IF NEW.tailor_source = 'registered' THEN
    IF NEW.tailor_vendor_id IS NULL THEN
      RAISE EXCEPTION 'TAILOR_REQUIRED: Please choose a tailor from the list.' USING ERRCODE = 'P0001';
    END IF;
    -- One booking decision at a time per tailor and day (no double booking).
    PERFORM pg_advisory_xact_lock(hashtext('tez_tailor:' || NEW.tailor_vendor_id || ':' || NEW.tailor_booking_date));
    v_status := public.tez_tailor_status(NEW.tailor_vendor_id, NEW.tailor_booking_date);
    IF v_status <> 'available' THEN
      RAISE EXCEPTION 'TAILOR_UNAVAILABLE: This tailor is % on %. Please choose another tailor or enter your own tailor''s address.',
        CASE v_status WHEN 'full' THEN 'fully booked' WHEN 'closed' THEN 'closed'
                      ELSE 'not available' END, to_char(NEW.tailor_booking_date, 'DD Mon')
        USING ERRCODE = 'P0001';
    END IF;
    SELECT * INTO v_shop FROM public.tez_tailor_shops() s WHERE s.vendor_id = NEW.tailor_vendor_id;
    IF v_shop.lat IS NULL OR v_shop.lng IS NULL OR COALESCE(btrim(v_shop.address), '') = '' THEN
      RAISE EXCEPTION 'TAILOR_UNAVAILABLE: This tailor has not saved a shop location yet. Please choose another tailor.'
        USING ERRCODE = 'P0001';
    END IF;
    -- Real shop details from the database (client values are not trusted).
    NEW.tailor_name := v_shop.shop_name;
    NEW.tailor_phone := v_shop.phone;
    NEW.tailor_address := v_shop.address;
    NEW.tailor_lat := v_shop.lat;
    NEW.tailor_lng := v_shop.lng;
  ELSE
    NEW.tailor_vendor_id := NULL;
    NEW.tailor_name := NULLIF(left(btrim(COALESCE(NEW.tailor_name, '')), 120), '');
    NEW.tailor_phone := NULLIF(left(btrim(COALESCE(NEW.tailor_phone, '')), 20), '');
    IF length(btrim(COALESCE(NEW.tailor_address, ''))) < 8 THEN
      RAISE EXCEPTION 'TAILOR_ADDRESS_REQUIRED: Please enter the complete tailor shop address.' USING ERRCODE = 'P0001';
    END IF;
    IF NEW.tailor_lat IS NULL OR NEW.tailor_lng IS NULL OR (NEW.tailor_lat = 0 AND NEW.tailor_lng = 0)
       OR NEW.tailor_lat NOT BETWEEN -90 AND 90 OR NEW.tailor_lng NOT BETWEEN -180 AND 180 THEN
      RAISE EXCEPTION 'TAILOR_ADDRESS_REQUIRED: Please pin the tailor shop on the map.' USING ERRCODE = 'P0001';
    END IF;
    NEW.tailor_address := btrim(NEW.tailor_address);
  END IF;

  -- The tailor is this leg of the trip (rider navigation + call use it).
  IF NEW.tailor_leg = 'pickup' THEN
    NEW.pickup_address := NEW.tailor_address;
    NEW.pickup_lat := NEW.tailor_lat;
    NEW.pickup_lng := NEW.tailor_lng;
    NEW.pickup_contact_name := COALESCE(NEW.tailor_name, NEW.pickup_contact_name);
    NEW.pickup_contact_phone := COALESCE(NEW.tailor_phone, NEW.pickup_contact_phone);
  ELSE
    NEW.dropoff_address := NEW.tailor_address;
    NEW.dropoff_lat := NEW.tailor_lat;
    NEW.dropoff_lng := NEW.tailor_lng;
    NEW.dropoff_contact_name := COALESCE(NEW.tailor_name, NEW.dropoff_contact_name);
    NEW.dropoff_contact_phone := COALESCE(NEW.tailor_phone, NEW.dropoff_contact_phone);
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.tez_errands_tailor_before_insert() FROM PUBLIC;

-- "0" sorts before "a": runs before trg_a_errands_before_insert (pricing), so
-- the price uses the tailor's real location.
DROP TRIGGER IF EXISTS trg_0_errands_tailor ON public.personal_errands;
CREATE TRIGGER trg_0_errands_tailor
  BEFORE INSERT ON public.personal_errands
  FOR EACH ROW EXECUTE FUNCTION public.tez_errands_tailor_before_insert();

-- Tailor details cannot be changed after the request is created (except admin).
CREATE OR REPLACE FUNCTION public.tez_errands_tailor_lock()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = public, pg_temp
AS $$
BEGIN
  IF current_user IN ('authenticated', 'anon') AND NOT public.tez_is_admin()
     AND (NEW.tailor_source, NEW.tailor_leg, NEW.tailor_vendor_id, NEW.tailor_address, NEW.tailor_lat, NEW.tailor_lng)
         IS DISTINCT FROM
         (OLD.tailor_source, OLD.tailor_leg, OLD.tailor_vendor_id, OLD.tailor_address, OLD.tailor_lat, OLD.tailor_lng) THEN
    RAISE EXCEPTION 'The tailor of this request cannot be changed. Cancel it and create a new request.'
      USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS trg_0_errands_tailor_lock ON public.personal_errands;
CREATE TRIGGER trg_0_errands_tailor_lock
  BEFORE UPDATE ON public.personal_errands
  FOR EACH ROW EXECUTE FUNCTION public.tez_errands_tailor_lock();

-- 5. Tell the registered tailor a rider is coming --------------------------------
CREATE OR REPLACE FUNCTION public.tez_errands_tailor_notify()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF NEW.tailor_source = 'registered' AND NEW.tailor_vendor_id IS NOT NULL THEN
    PERFORM public.tez_notify(NEW.tailor_vendor_id, 'Rider Coming To Your Shop ✂️',
      'A Tez Rider customer booked a rider to ' ||
      CASE WHEN NEW.tailor_leg = 'pickup' THEN 'collect clothes from' ELSE 'bring clothes to' END ||
      ' your shop on ' || to_char(NEW.tailor_booking_date, 'DD Mon YYYY') || ' (errand #' || NEW.id || ').',
      'tailoring', NULL);
  END IF;
  RETURN NEW;
EXCEPTION WHEN OTHERS THEN
  RETURN NEW; -- a notification problem never blocks the request
END;
$$;
REVOKE ALL ON FUNCTION public.tez_errands_tailor_notify() FROM PUBLIC;
DROP TRIGGER IF EXISTS trg_z_errands_tailor_notify ON public.personal_errands;
CREATE TRIGGER trg_z_errands_tailor_notify
  AFTER INSERT ON public.personal_errands
  FOR EACH ROW EXECUTE FUNCTION public.tez_errands_tailor_notify();
