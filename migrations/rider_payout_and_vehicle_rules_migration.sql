-- ==============================================================================
-- TEZ RIDER — RIDER VEHICLE RULES, DELIVERY GATE, PAYOUT ACCOUNT & COD SETTLEMENT
-- ------------------------------------------------------------------------------
-- Run AFTER migrations/order_workflow_v3_migration.sql,
--           migrations/personal_errands_v2_migration.sql and
--           migrations/profile_verification_migration.sql.
-- Additive & idempotent: no data is removed.
--
-- 1. Vehicle type, model, colour and a valid number plate are mandatory for
--    every rider (tez_verification_missing → submit_verification blocks).
-- 2. Riders with an incomplete profile or without approval cannot ACCEPT an
--    offer or PICK UP an order — enforced by triggers, whatever client calls.
-- 3. Submitted vehicle details are locked: while pending/approved a rider may
--    only fill empty fields, never replace them. An admin "Reject (with
--    reason)" in the review screen reopens editing (correction requested).
-- 4. rider_payout_accounts: where Tez Rider pays the rider (bonuses,
--    adjustments, non-COD). Visible only to that rider and admins.
-- 5. rider_cod_settlements: cash a rider handed over to Tez Rider, recorded by
--    admins only (admin_record_cod_settlement). Outstanding =
--    (COD cash collected − rider earnings) − settlements.
-- ==============================================================================

BEGIN;

DO $$
BEGIN
  IF to_regprocedure('public.tez_verification_missing(bigint)') IS NULL
     OR to_regprocedure('public.tez_account_active(bigint)') IS NULL THEN
    RAISE EXCEPTION 'Run migrations/profile_verification_migration.sql before this migration.';
  END IF;
END $$;

ALTER TABLE public.riders ADD COLUMN IF NOT EXISTS vehicle_color TEXT;

-- ------------------------------------------------------------------------------
-- 1. MANDATORY VEHICLE DETAILS (all vehicle types)
-- ------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.tez_valid_plate(p TEXT)
RETURNS BOOLEAN LANGUAGE sql IMMUTABLE AS $$
  SELECT upper(regexp_replace(COALESCE(p, ''), '\s', '', 'g')) ~ '^[A-Z0-9-]{4,12}$'
     AND COALESCE(p, '') ~ '[A-Za-z]'
     AND COALESCE(p, '') ~ '[0-9]'
$$;

CREATE OR REPLACE FUNCTION public.tez_verification_missing(p_user BIGINT)
RETURNS TEXT[]
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  u RECORD;
  r RECORD;
  rj JSONB;
  v RECORD;
  m TEXT[] := ARRAY[]::TEXT[];
BEGIN
  SELECT * INTO u FROM public.users WHERE id = p_user;
  IF NOT FOUND THEN RETURN ARRAY['account']; END IF;
  IF lower(COALESCE(u.role, '')) NOT IN ('rider', 'vendor') THEN RETURN m; END IF;

  IF COALESCE(btrim(u.name), '') = '' THEN m := array_append(m, 'full_name'); END IF;
  IF COALESCE(btrim(u.phone), '') = '' THEN m := array_append(m, 'phone'); END IF;
  IF COALESCE(btrim(u.profile_image), '') = '' THEN m := array_append(m, 'profile_picture'); END IF;
  IF regexp_replace(COALESCE(u.cnic, ''), '\D', '', 'g') !~ '^[0-9]{13}$' THEN m := array_append(m, 'cnic_number'); END IF;
  IF u.cnic_expiry IS NOT NULL AND u.cnic_expiry < CURRENT_DATE THEN m := array_append(m, 'cnic_expired'); END IF;

  IF lower(u.role) = 'rider' THEN
    IF COALESCE(u.cnic_front_path, '') = '' THEN m := array_append(m, 'cnic_front'); END IF;
    IF COALESCE(u.cnic_back_path, '') = '' THEN m := array_append(m, 'cnic_back'); END IF;
    IF COALESCE(btrim(u.residential_address), '') = '' THEN m := array_append(m, 'residential_address'); END IF;
    IF COALESCE(btrim(u.emergency_contact), '') = '' THEN m := array_append(m, 'emergency_contact'); END IF;
    SELECT * INTO r FROM public.riders WHERE userid = p_user ORDER BY id LIMIT 1;
    rj := CASE WHEN r IS NULL THEN '{}'::JSONB ELSE to_jsonb(r) END;
    -- Every vehicle type needs type, model, colour and a number plate.
    IF COALESCE(btrim(rj ->> 'vehicle_type'), '') = '' THEN m := array_append(m, 'vehicle_type'); END IF;
    IF COALESCE(btrim(rj ->> 'vehicle_model'), '') = '' THEN m := array_append(m, 'vehicle_model'); END IF;
    IF COALESCE(btrim(rj ->> 'vehicle_color'), '') = '' THEN m := array_append(m, 'vehicle_color'); END IF;
    IF NOT public.tez_valid_plate(rj ->> 'vehicle_registration') THEN m := array_append(m, 'vehicle_registration'); END IF;
  ELSE
    SELECT * INTO v FROM public.vendors WHERE user_id = p_user ORDER BY id LIMIT 1;
    IF NOT FOUND OR COALESCE(btrim(v.store_name), '') = '' THEN m := array_append(m, 'store_name'); END IF;
    IF NOT FOUND OR COALESCE(btrim(v.address), '') = '' THEN m := array_append(m, 'store_address'); END IF;
    IF NOT FOUND OR v.latitude IS NULL OR v.longitude IS NULL THEN m := array_append(m, 'store_location'); END IF;
    IF (COALESCE(u.cnic_front_path, '') = '' OR COALESCE(u.cnic_back_path, '') = '')
       AND (NOT FOUND OR COALESCE(v.business_doc_path, '') = '') THEN
      m := array_append(m, 'verification_documents');
    END IF;
  END IF;
  RETURN m;
END;
$$;

-- ------------------------------------------------------------------------------
-- 2. DELIVERY GATE: complete + approved riders only
-- ------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.tez_rider_ready(p_user BIGINT)
RETURNS BOOLEAN
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT public.tez_account_active(p_user)
     AND cardinality(public.tez_verification_missing(p_user)) = 0
$$;

CREATE OR REPLACE FUNCTION public.tez_rider_gate_message(p_user BIGINT)
RETURNS TEXT
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT CASE
    WHEN NOT public.tez_account_active(p_user)
      THEN 'Your rider account is not approved yet. You can accept deliveries after approval.'
    ELSE 'Complete your rider profile before accepting or picking up deliveries. Missing: '
         || array_to_string(public.tez_verification_missing(p_user), ', ')
  END
$$;

-- Accepting an order / errand offer.
CREATE OR REPLACE FUNCTION public.tez_assignment_accept_gate()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF NEW.status::TEXT = 'accepted' AND OLD.status::TEXT IS DISTINCT FROM 'accepted'
     AND NEW.riderid IS NOT NULL
     AND NOT public.tez_is_admin()
     AND NOT public.tez_rider_ready(NEW.riderid::TEXT::BIGINT) THEN
    RAISE EXCEPTION '%', public.tez_rider_gate_message(NEW.riderid::TEXT::BIGINT) USING ERRCODE = 'P0001';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_assignment_accept_gate ON public.rider_assignments;
CREATE TRIGGER trg_assignment_accept_gate
  BEFORE UPDATE OF status ON public.rider_assignments
  FOR EACH ROW EXECUTE FUNCTION public.tez_assignment_accept_gate();

-- Starting the delivery (arriving / picking up / on the way).
CREATE OR REPLACE FUNCTION public.tez_order_pickup_gate()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF NEW.rider_id IS NOT NULL
     AND lower(COALESCE(NEW.order_status, '')) IN ('rider_at_vendor', 'picked_up', 'on_the_way')
     AND lower(COALESCE(OLD.order_status, '')) IS DISTINCT FROM lower(COALESCE(NEW.order_status, ''))
     AND NOT public.tez_is_admin()
     AND NOT public.tez_rider_ready(NEW.rider_id::TEXT::BIGINT) THEN
    RAISE EXCEPTION '%', public.tez_rider_gate_message(NEW.rider_id::TEXT::BIGINT) USING ERRCODE = 'P0001';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_order_pickup_gate ON public.orders;
CREATE TRIGGER trg_order_pickup_gate
  BEFORE UPDATE OF order_status ON public.orders
  FOR EACH ROW EXECUTE FUNCTION public.tez_order_pickup_gate();

-- Going online (= becoming eligible for new offers). Incomplete / unapproved
-- riders stay offline so the nearest-rider search never offers them an order
-- they are not allowed to accept. (Fresh GPS is already required by
-- tez_assign_nearest_rider: no valid, recent location = no offers.)
CREATE OR REPLACE FUNCTION public.tez_rider_online_gate()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF COALESCE(NEW.is_online, FALSE) AND NOT COALESCE(OLD.is_online, FALSE)
     AND NEW.userid IS NOT NULL
     AND NOT public.tez_is_admin()
     AND NOT public.tez_rider_ready(NEW.userid::TEXT::BIGINT) THEN
    RAISE EXCEPTION '%', public.tez_rider_gate_message(NEW.userid::TEXT::BIGINT) USING ERRCODE = 'P0001';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_rider_online_gate ON public.riders;
CREATE TRIGGER trg_rider_online_gate
  BEFORE UPDATE OF is_online ON public.riders
  FOR EACH ROW EXECUTE FUNCTION public.tez_rider_online_gate();

-- Riders already online but not ready stop receiving new offers now.
UPDATE public.riders r
   SET is_online = FALSE
 WHERE COALESCE(r.is_online, FALSE) = TRUE
   AND r.userid IS NOT NULL
   AND NOT public.tez_rider_ready(r.userid::TEXT::BIGINT);

-- ------------------------------------------------------------------------------
-- 3. LOCK SUBMITTED VEHICLE DETAILS (rider-side replacement blocked)
-- ------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.tez_rider_vehicle_lock()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = public, pg_temp
AS $$
DECLARE
  v_status TEXT;
  o JSONB := to_jsonb(OLD);
  n JSONB := to_jsonb(NEW);
  k TEXT;
BEGIN
  -- Only direct app (client) writes are restricted; admins and server
  -- functions are not.
  IF current_user NOT IN ('authenticated', 'anon') OR public.tez_is_admin() THEN
    RETURN NEW;
  END IF;
  SELECT lower(COALESCE(verification_status, '')) INTO v_status FROM public.users WHERE id::TEXT = NEW.userid::TEXT;
  IF v_status NOT IN ('pending', 'approved', 'verified', 'active') THEN
    RETURN NEW; -- incomplete / rejected (correction requested): editable
  END IF;
  FOREACH k IN ARRAY ARRAY['vehicle_type', 'vehicle_model', 'vehicle_color', 'vehicle_registration', 'vehicle_doc_path'] LOOP
    IF COALESCE(btrim(o ->> k), '') <> ''
       AND upper(btrim(COALESCE(n ->> k, ''))) IS DISTINCT FROM upper(btrim(o ->> k)) THEN
      RAISE EXCEPTION 'Vehicle details are locked after submission. Ask the Tez Rider admin to request a correction.'
        USING ERRCODE = 'P0001';
    END IF;
  END LOOP;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_rider_vehicle_lock ON public.riders;
CREATE TRIGGER trg_rider_vehicle_lock
  BEFORE UPDATE ON public.riders
  FOR EACH ROW EXECUTE FUNCTION public.tez_rider_vehicle_lock();

-- ------------------------------------------------------------------------------
-- 4. RIDER PAYOUT ACCOUNT (private: rider + admins)
-- ------------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.rider_payout_accounts (
  rider_user_id  BIGINT PRIMARY KEY REFERENCES public.users(id) ON DELETE CASCADE,
  method         TEXT NOT NULL CHECK (method IN ('jazzcash', 'easypaisa', 'bank')),
  account_title  TEXT NOT NULL CHECK (length(btrim(account_title)) BETWEEN 3 AND 80),
  account_number TEXT NOT NULL CHECK (length(btrim(account_number)) BETWEEN 6 AND 34),
  bank_name      TEXT,
  updated_at     TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
ALTER TABLE public.rider_payout_accounts ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS payout_select ON public.rider_payout_accounts;
CREATE POLICY payout_select ON public.rider_payout_accounts FOR SELECT TO authenticated
  USING (rider_user_id IN (SELECT public.tez_app_user_ids()) OR public.tez_is_admin());
DROP POLICY IF EXISTS payout_insert ON public.rider_payout_accounts;
CREATE POLICY payout_insert ON public.rider_payout_accounts FOR INSERT TO authenticated
  WITH CHECK (rider_user_id IN (SELECT public.tez_app_user_ids()));
DROP POLICY IF EXISTS payout_update ON public.rider_payout_accounts;
CREATE POLICY payout_update ON public.rider_payout_accounts FOR UPDATE TO authenticated
  USING (rider_user_id IN (SELECT public.tez_app_user_ids()))
  WITH CHECK (rider_user_id IN (SELECT public.tez_app_user_ids()));

-- ------------------------------------------------------------------------------
-- 5. COD SETTLEMENTS (cash handed over by riders; admin-recorded)
-- ------------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.rider_cod_settlements (
  id            BIGINT GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
  rider_user_id BIGINT NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  amount        NUMERIC(12,2) NOT NULL CHECK (amount > 0),
  method        TEXT NOT NULL DEFAULT 'cash',
  reference     TEXT,
  note          TEXT,
  recorded_by   BIGINT REFERENCES public.users(id),
  created_at    TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_cod_settlements_rider ON public.rider_cod_settlements(rider_user_id);
ALTER TABLE public.rider_cod_settlements ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS cod_settlement_select ON public.rider_cod_settlements;
CREATE POLICY cod_settlement_select ON public.rider_cod_settlements FOR SELECT TO authenticated
  USING (rider_user_id IN (SELECT public.tez_app_user_ids()) OR public.tez_is_admin());
-- No client insert/update/delete policies: only the admin RPC below writes.

CREATE OR REPLACE FUNCTION public.admin_record_cod_settlement(
  p_rider_id BIGINT,
  p_amount NUMERIC,
  p_method TEXT DEFAULT 'cash',
  p_reference TEXT DEFAULT NULL,
  p_note TEXT DEFAULT NULL
) RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_admin BIGINT := public.tez_app_user_id();
  v_name TEXT;
  v_id BIGINT;
BEGIN
  IF NOT public.tez_is_admin() THEN
    RETURN jsonb_build_object('success', false, 'message', 'Admin access required.');
  END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN
    RETURN jsonb_build_object('success', false, 'message', 'Enter an amount greater than zero.');
  END IF;
  SELECT name INTO v_name FROM public.users WHERE id = p_rider_id AND lower(role) = 'rider';
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'message', 'Rider not found.');
  END IF;

  INSERT INTO public.rider_cod_settlements (rider_user_id, amount, method, reference, note, recorded_by)
  VALUES (p_rider_id, round(p_amount, 2), COALESCE(NULLIF(btrim(p_method), ''), 'cash'),
          NULLIF(btrim(p_reference), ''), NULLIF(btrim(p_note), ''), v_admin)
  RETURNING id INTO v_id;

  BEGIN
    INSERT INTO public.admin_audit_logs (admin_id, admin_email, action, target_type, target_id, target_name, reason, details)
    VALUES (v_admin, COALESCE(auth.jwt() ->> 'email', 'admin'), 'COD_SETTLEMENT_RECORDED', 'RIDER',
            p_rider_id::TEXT, v_name, p_note,
            jsonb_build_object('amount', round(p_amount, 2), 'method', p_method, 'reference', p_reference, 'settlement_id', v_id));
  EXCEPTION WHEN OTHERS THEN NULL;
  END;

  PERFORM public.tez_notify(p_rider_id, 'Cash Settlement Recorded',
    'Tez Rider recorded PKR ' || round(p_amount, 0) || ' received from you.', 'order', NULL);

  RETURN jsonb_build_object('success', true, 'id', v_id, 'message', 'Settlement recorded.');
END;
$$;

-- ------------------------------------------------------------------------------
-- GRANTS
-- ------------------------------------------------------------------------------
REVOKE ALL ON FUNCTION public.admin_record_cod_settlement(bigint, numeric, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_record_cod_settlement(bigint, numeric, text, text, text) TO authenticated;
-- Used inside invoker triggers / policies.
GRANT EXECUTE ON FUNCTION public.tez_valid_plate(text) TO authenticated;
REVOKE ALL ON FUNCTION public.tez_rider_ready(bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.tez_rider_ready(bigint) TO authenticated;
REVOKE ALL ON FUNCTION public.tez_rider_gate_message(bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.tez_rider_gate_message(bigint) TO authenticated;

COMMIT;
