-- ==============================================================================
-- TEZ RIDER — DOCUMENT VERIFICATION, EXPIRY, PAYOUT PRIVACY & COD LEDGER
-- ------------------------------------------------------------------------------
-- Extends the existing verification system (profile_verification +
-- rider_payout_and_vehicle_rules migrations) — nothing is duplicated:
--   * account_documents: one review row per required document
--       rider : profile_photo, cnic, driving_licence, vehicle_registration
--       vendor: profile_photo, cnic
--     status pending | approved | rejected | expired (+ reason, expiry date)
--   * new rider fields: driving licence number / image / expiry
--   * a verified, unexpired CNIC / licence cannot be replaced by the user;
--     after expiry (or with admin authorisation) a renewal is uploaded and
--     goes back to "pending" (no orders until re-approved)
--   * daily expiry monitor: warning N days before, "expired" on the day
--   * one central readiness rule (tez_rider_ready / tez_vendor_ready) used by
--     every order gate: online, offers, accept, pickup, auto-assignment and
--     new store orders
--   * payout accounts for riders AND vendors with admin verification; bank
--     details are readable only by the owner and admins (RLS)
--   * admin COD ledger per order + deposit / payout statuses
--
-- Existing accounts: approved accounts keep their already-reviewed documents
-- (backfilled as approved); anything missing (e.g. driving licence, payout
-- account) makes them "incomplete" until submitted and approved — they are
-- notified once. No account, order or document is deleted.
--
-- Run AFTER: profile_verification, rider_payout_and_vehicle_rules,
-- company_finance, rider_auto_assignment migrations. Safe to run again.
-- ==============================================================================

-- 0. Settings ---------------------------------------------------------------------
INSERT INTO public.app_settings (setting_key, setting_value) VALUES
  ('document_expiry_warning_days', '30'),
  ('rider_require_verified_payout', 'true'),
  ('vendor_require_verified_payout', 'true'),
  ('rider_settlement_frequency', 'weekly'),
  ('vendor_payout_frequency', 'weekly')
ON CONFLICT (setting_key) DO NOTHING;

-- 1. New document fields ------------------------------------------------------------
ALTER TABLE public.riders ADD COLUMN IF NOT EXISTS licence_number TEXT;
ALTER TABLE public.riders ADD COLUMN IF NOT EXISTS licence_doc_path TEXT;
ALTER TABLE public.riders ADD COLUMN IF NOT EXISTS licence_expiry DATE;

-- 2. Per-document review --------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.account_documents (
  user_id                    BIGINT NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  doc_type                   TEXT NOT NULL CHECK (doc_type IN
                               ('profile_photo', 'cnic', 'driving_licence', 'vehicle_registration')),
  status                     TEXT NOT NULL DEFAULT 'pending'
                               CHECK (status IN ('pending', 'approved', 'rejected', 'expired')),
  rejection_reason           TEXT,
  expires_on                 DATE,
  submitted_at               TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  reviewed_at                TIMESTAMPTZ,
  reviewed_by                BIGINT REFERENCES public.users(id),
  replacement_allowed_until  TIMESTAMPTZ,
  replacement_requested_at   TIMESTAMPTZ,
  expiry_warned_at           TIMESTAMPTZ,
  expired_notified_at        TIMESTAMPTZ,
  PRIMARY KEY (user_id, doc_type)
);
ALTER TABLE public.account_documents ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS account_documents_select ON public.account_documents;
CREATE POLICY account_documents_select ON public.account_documents FOR SELECT TO authenticated
  USING (user_id IN (SELECT public.tez_app_user_ids()) OR public.tez_is_admin());
-- No client write policies: rows change only through triggers and admin RPCs.

CREATE OR REPLACE FUNCTION public.tez_required_documents(p_role TEXT)
RETURNS TEXT[]
LANGUAGE sql IMMUTABLE
AS $$
  SELECT CASE lower(COALESCE(p_role, ''))
    WHEN 'rider'  THEN ARRAY['profile_photo', 'cnic', 'driving_licence', 'vehicle_registration']
    WHEN 'vendor' THEN ARRAY['profile_photo', 'cnic']
    ELSE ARRAY[]::TEXT[] END
$$;

-- A document was (re)submitted: it goes back to review.
CREATE OR REPLACE FUNCTION public.tez_document_submitted(p_user BIGINT, p_type TEXT, p_expires DATE)
RETURNS VOID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  INSERT INTO public.account_documents (user_id, doc_type, status, expires_on, submitted_at)
  VALUES (p_user, p_type, 'pending', p_expires, NOW())
  ON CONFLICT (user_id, doc_type) DO UPDATE
    SET status = 'pending', rejection_reason = NULL, expires_on = EXCLUDED.expires_on,
        submitted_at = NOW(), reviewed_at = NULL, reviewed_by = NULL,
        replacement_allowed_until = NULL, expiry_warned_at = NULL, expired_notified_at = NULL;
  -- (riders are taken offline by tez_enforce_rider_offline once it exists)
  BEGIN
    PERFORM public.tez_enforce_rider_offline(p_user);
  EXCEPTION WHEN undefined_function THEN NULL;
  END;
END;
$$;
REVOKE ALL ON FUNCTION public.tez_document_submitted(BIGINT, TEXT, DATE) FROM PUBLIC;

-- Backfill: documents already on approved accounts were reviewed with the
-- account; files present on other accounts are pending review.
INSERT INTO public.account_documents (user_id, doc_type, status, expires_on, reviewed_at)
SELECT u.id, d.doc_type,
       CASE WHEN lower(COALESCE(u.verification_status, '')) IN ('approved', 'verified', 'active') THEN 'approved' ELSE 'pending' END,
       CASE WHEN d.doc_type = 'cnic' THEN u.cnic_expiry END,
       CASE WHEN lower(COALESCE(u.verification_status, '')) IN ('approved', 'verified', 'active') THEN COALESCE(u.reviewed_at, NOW()) END
  FROM public.users u
 CROSS JOIN LATERAL (VALUES ('profile_photo', COALESCE(btrim(u.profile_image), '') <> ''),
                            ('cnic', COALESCE(u.cnic_front_path, '') <> '' AND COALESCE(u.cnic_back_path, '') <> '')) AS d(doc_type, present)
 WHERE lower(COALESCE(u.role, '')) IN ('rider', 'vendor') AND d.present
ON CONFLICT (user_id, doc_type) DO NOTHING;

INSERT INTO public.account_documents (user_id, doc_type, status, reviewed_at)
SELECT u.id, 'vehicle_registration',
       CASE WHEN lower(COALESCE(u.verification_status, '')) IN ('approved', 'verified', 'active') THEN 'approved' ELSE 'pending' END,
       CASE WHEN lower(COALESCE(u.verification_status, '')) IN ('approved', 'verified', 'active') THEN COALESCE(u.reviewed_at, NOW()) END
  FROM public.users u
  JOIN LATERAL (SELECT * FROM public.riders r WHERE r.userid = u.id ORDER BY r.id LIMIT 1) r ON TRUE
 WHERE lower(COALESCE(u.role, '')) = 'rider' AND COALESCE(r.vehicle_doc_path, '') <> ''
ON CONFLICT (user_id, doc_type) DO NOTHING;

-- 3. Submissions + replacement lock ---------------------------------------------------
-- A verified document that has not expired cannot be replaced by the user
-- (admins can authorise an exceptional replacement for lost/damaged cards).
CREATE OR REPLACE FUNCTION public.tez_document_change_allowed(p_user BIGINT, p_type TEXT)
RETURNS BOOLEAN
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT NOT EXISTS (
    SELECT 1 FROM public.account_documents d
     WHERE d.user_id = p_user AND d.doc_type = p_type
       AND d.status = 'approved'
       AND (d.expires_on IS NULL OR d.expires_on >= CURRENT_DATE)
       AND (d.replacement_allowed_until IS NULL OR d.replacement_allowed_until < NOW())
  )
$$;

CREATE OR REPLACE FUNCTION public.tez_users_documents_guard()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = public, pg_temp
AS $$
BEGIN
  IF current_user IN ('authenticated', 'anon') AND NOT public.tez_is_admin()
     AND (NEW.cnic IS DISTINCT FROM OLD.cnic OR NEW.cnic_front_path IS DISTINCT FROM OLD.cnic_front_path
          OR NEW.cnic_back_path IS DISTINCT FROM OLD.cnic_back_path OR NEW.cnic_expiry IS DISTINCT FROM OLD.cnic_expiry)
     AND NOT public.tez_document_change_allowed(OLD.id, 'cnic') THEN
    RAISE EXCEPTION 'Your verified CNIC cannot be replaced. A renewal can be uploaded after it expires, or request a replacement from support if it was lost or damaged.'
      USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS trg_0_users_documents_guard ON public.users;
CREATE TRIGGER trg_0_users_documents_guard
  BEFORE UPDATE ON public.users
  FOR EACH ROW EXECUTE FUNCTION public.tez_users_documents_guard();

CREATE OR REPLACE FUNCTION public.tez_riders_documents_guard()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = public, pg_temp
AS $$
BEGIN
  IF current_user IN ('authenticated', 'anon') AND NOT public.tez_is_admin()
     AND (NEW.licence_number IS DISTINCT FROM OLD.licence_number
          OR NEW.licence_doc_path IS DISTINCT FROM OLD.licence_doc_path
          OR NEW.licence_expiry IS DISTINCT FROM OLD.licence_expiry)
     AND NOT public.tez_document_change_allowed(OLD.userid, 'driving_licence') THEN
    RAISE EXCEPTION 'Your verified driving licence cannot be replaced until it expires (or with admin approval).'
      USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS trg_0_riders_documents_guard ON public.riders;
CREATE TRIGGER trg_0_riders_documents_guard
  BEFORE UPDATE ON public.riders
  FOR EACH ROW EXECUTE FUNCTION public.tez_riders_documents_guard();

-- Uploads → document back to review (AFTER triggers: other table only).
CREATE OR REPLACE FUNCTION public.tez_users_documents_submitted()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF lower(COALESCE(NEW.role, '')) NOT IN ('rider', 'vendor') THEN RETURN NULL; END IF;
  IF COALESCE(btrim(NEW.profile_image), '') <> ''
     AND (TG_OP = 'INSERT' OR NEW.profile_image IS DISTINCT FROM OLD.profile_image) THEN
    PERFORM public.tez_document_submitted(NEW.id, 'profile_photo', NULL);
  END IF;
  IF COALESCE(NEW.cnic_front_path, '') <> '' AND COALESCE(NEW.cnic_back_path, '') <> ''
     AND (TG_OP = 'INSERT' OR NEW.cnic_front_path IS DISTINCT FROM OLD.cnic_front_path
          OR NEW.cnic_back_path IS DISTINCT FROM OLD.cnic_back_path OR NEW.cnic IS DISTINCT FROM OLD.cnic) THEN
    PERFORM public.tez_document_submitted(NEW.id, 'cnic', NEW.cnic_expiry);
  ELSIF TG_OP = 'UPDATE' AND NEW.cnic_expiry IS DISTINCT FROM OLD.cnic_expiry THEN
    UPDATE public.account_documents SET expires_on = NEW.cnic_expiry
     WHERE user_id = NEW.id AND doc_type = 'cnic' AND status <> 'approved';
  END IF;
  RETURN NULL;
END;
$$;
DROP TRIGGER IF EXISTS trg_z_users_documents_submitted ON public.users;
CREATE TRIGGER trg_z_users_documents_submitted
  AFTER INSERT OR UPDATE OF profile_image, cnic, cnic_front_path, cnic_back_path, cnic_expiry ON public.users
  FOR EACH ROW EXECUTE FUNCTION public.tez_users_documents_submitted();

CREATE OR REPLACE FUNCTION public.tez_riders_documents_submitted()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF NEW.userid IS NULL THEN RETURN NULL; END IF;
  IF COALESCE(NEW.licence_doc_path, '') <> ''
     AND (TG_OP = 'INSERT' OR NEW.licence_doc_path IS DISTINCT FROM OLD.licence_doc_path
          OR NEW.licence_number IS DISTINCT FROM OLD.licence_number) THEN
    PERFORM public.tez_document_submitted(NEW.userid, 'driving_licence', NEW.licence_expiry);
  ELSIF TG_OP = 'UPDATE' AND NEW.licence_expiry IS DISTINCT FROM OLD.licence_expiry THEN
    UPDATE public.account_documents SET expires_on = NEW.licence_expiry
     WHERE user_id = NEW.userid AND doc_type = 'driving_licence' AND status <> 'approved';
  END IF;
  IF COALESCE(NEW.vehicle_doc_path, '') <> ''
     AND (TG_OP = 'INSERT' OR NEW.vehicle_doc_path IS DISTINCT FROM OLD.vehicle_doc_path) THEN
    PERFORM public.tez_document_submitted(NEW.userid, 'vehicle_registration', NULL);
  END IF;
  RETURN NULL;
END;
$$;
DROP TRIGGER IF EXISTS trg_z_riders_documents_submitted ON public.riders;
CREATE TRIGGER trg_z_riders_documents_submitted
  AFTER INSERT OR UPDATE OF licence_number, licence_doc_path, licence_expiry, vehicle_doc_path ON public.riders
  FOR EACH ROW EXECUTE FUNCTION public.tez_riders_documents_submitted();

-- 4. Payout accounts (riders AND vendors), admin-verified, private ---------------------
ALTER TABLE public.rider_payout_accounts ADD COLUMN IF NOT EXISTS verification_status TEXT NOT NULL DEFAULT 'pending';
ALTER TABLE public.rider_payout_accounts ADD COLUMN IF NOT EXISTS rejection_reason TEXT;
ALTER TABLE public.rider_payout_accounts ADD COLUMN IF NOT EXISTS verified_at TIMESTAMPTZ;
ALTER TABLE public.rider_payout_accounts ADD COLUMN IF NOT EXISTS verified_by BIGINT;
DO $$ BEGIN
  ALTER TABLE public.rider_payout_accounts ADD CONSTRAINT rider_payout_verification_chk
    CHECK (verification_status IN ('pending', 'verified', 'rejected'));
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

CREATE TABLE IF NOT EXISTS public.vendor_payout_accounts (
  vendor_user_id      BIGINT PRIMARY KEY REFERENCES public.users(id) ON DELETE CASCADE,
  method              TEXT NOT NULL CHECK (method IN ('jazzcash', 'easypaisa', 'bank')),
  account_title       TEXT NOT NULL CHECK (length(btrim(account_title)) BETWEEN 3 AND 80),
  account_number      TEXT NOT NULL CHECK (length(btrim(account_number)) BETWEEN 6 AND 34),
  bank_name           TEXT,
  verification_status TEXT NOT NULL DEFAULT 'pending' CHECK (verification_status IN ('pending', 'verified', 'rejected')),
  rejection_reason    TEXT,
  verified_at         TIMESTAMPTZ,
  verified_by         BIGINT,
  updated_at          TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
ALTER TABLE public.vendor_payout_accounts ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS vendor_payout_select ON public.vendor_payout_accounts;
CREATE POLICY vendor_payout_select ON public.vendor_payout_accounts FOR SELECT TO authenticated
  USING (vendor_user_id IN (SELECT public.tez_app_user_ids()) OR public.tez_is_admin());
DROP POLICY IF EXISTS vendor_payout_insert ON public.vendor_payout_accounts;
CREATE POLICY vendor_payout_insert ON public.vendor_payout_accounts FOR INSERT TO authenticated
  WITH CHECK (vendor_user_id IN (SELECT public.tez_app_user_ids()));
DROP POLICY IF EXISTS vendor_payout_update ON public.vendor_payout_accounts;
CREATE POLICY vendor_payout_update ON public.vendor_payout_accounts FOR UPDATE TO authenticated
  USING (vendor_user_id IN (SELECT public.tez_app_user_ids()))
  WITH CHECK (vendor_user_id IN (SELECT public.tez_app_user_ids()));
-- Never readable or writable without a signed-in owner / admin.
DROP POLICY IF EXISTS vendor_payout_no_anon ON public.vendor_payout_accounts;
CREATE POLICY vendor_payout_no_anon ON public.vendor_payout_accounts AS RESTRICTIVE FOR ALL TO anon USING (FALSE) WITH CHECK (FALSE);
DROP POLICY IF EXISTS rider_payout_no_anon ON public.rider_payout_accounts;
CREATE POLICY rider_payout_no_anon ON public.rider_payout_accounts AS RESTRICTIVE FOR ALL TO anon USING (FALSE) WITH CHECK (FALSE);

-- Owners cannot mark their own account verified; changing details → re-verify.
CREATE OR REPLACE FUNCTION public.tez_payout_account_guard()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = public, pg_temp
AS $$
BEGIN
  IF current_user IN ('authenticated', 'anon') AND NOT public.tez_is_admin() THEN
    IF TG_OP = 'INSERT'
       OR NEW.method IS DISTINCT FROM OLD.method OR NEW.account_title IS DISTINCT FROM OLD.account_title
       OR NEW.account_number IS DISTINCT FROM OLD.account_number OR NEW.bank_name IS DISTINCT FROM OLD.bank_name THEN
      NEW.verification_status := 'pending';
      NEW.rejection_reason := NULL;
      NEW.verified_at := NULL;
      NEW.verified_by := NULL;
    ELSE
      NEW.verification_status := OLD.verification_status;
      NEW.rejection_reason := OLD.rejection_reason;
      NEW.verified_at := OLD.verified_at;
      NEW.verified_by := OLD.verified_by;
    END IF;
  END IF;
  NEW.updated_at := NOW();
  RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS trg_rider_payout_guard ON public.rider_payout_accounts;
CREATE TRIGGER trg_rider_payout_guard BEFORE INSERT OR UPDATE ON public.rider_payout_accounts
  FOR EACH ROW EXECUTE FUNCTION public.tez_payout_account_guard();
DROP TRIGGER IF EXISTS trg_vendor_payout_guard ON public.vendor_payout_accounts;
CREATE TRIGGER trg_vendor_payout_guard BEFORE INSERT OR UPDATE ON public.vendor_payout_accounts
  FOR EACH ROW EXECUTE FUNCTION public.tez_payout_account_guard();

CREATE OR REPLACE FUNCTION public.tez_payout_status(p_user BIGINT)
RETURNS TEXT
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT COALESCE(
    (SELECT verification_status FROM public.rider_payout_accounts WHERE rider_user_id = p_user),
    (SELECT verification_status FROM public.vendor_payout_accounts WHERE vendor_user_id = p_user),
    'missing')
$$;

-- 5. Central readiness ----------------------------------------------------------------
-- Mandatory fields / files that are missing (existing function, extended).
CREATE OR REPLACE FUNCTION public.tez_verification_missing(p_user BIGINT)
RETURNS TEXT[]
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  u RECORD;
  rj JSONB;
  vj JSONB;
  m TEXT[] := ARRAY[]::TEXT[];
BEGIN
  SELECT * INTO u FROM public.users WHERE id = p_user;
  IF NOT FOUND THEN RETURN ARRAY['account']; END IF;
  IF lower(COALESCE(u.role, '')) NOT IN ('rider', 'vendor') THEN RETURN m; END IF;

  IF COALESCE(btrim(u.name), '') = '' THEN m := array_append(m, 'full_name'); END IF;
  IF COALESCE(btrim(u.phone), '') = '' THEN m := array_append(m, 'phone'); END IF;
  IF COALESCE(btrim(u.profile_image), '') = '' THEN m := array_append(m, 'profile_picture'); END IF;
  IF regexp_replace(COALESCE(u.cnic, ''), '\D', '', 'g') !~ '^[0-9]{13}$' THEN m := array_append(m, 'cnic_number'); END IF;
  IF COALESCE(u.cnic_front_path, '') = '' THEN m := array_append(m, 'cnic_front'); END IF;
  IF COALESCE(u.cnic_back_path, '') = '' THEN m := array_append(m, 'cnic_back'); END IF;
  IF u.cnic_expiry IS NULL THEN m := array_append(m, 'cnic_expiry');
  ELSIF u.cnic_expiry < CURRENT_DATE THEN m := array_append(m, 'cnic_expired'); END IF;

  IF lower(u.role) = 'rider' THEN
    IF COALESCE(btrim(u.residential_address), '') = '' THEN m := array_append(m, 'residential_address'); END IF;
    IF COALESCE(btrim(u.emergency_contact), '') = '' THEN m := array_append(m, 'emergency_contact'); END IF;
    SELECT to_jsonb(r) INTO rj FROM public.riders r WHERE r.userid = p_user ORDER BY r.id LIMIT 1;
    rj := COALESCE(rj, '{}'::JSONB);
    IF COALESCE(btrim(rj ->> 'vehicle_type'), '') = '' THEN m := array_append(m, 'vehicle_type'); END IF;
    IF COALESCE(btrim(rj ->> 'vehicle_model'), '') = '' THEN m := array_append(m, 'vehicle_model'); END IF;
    IF COALESCE(btrim(rj ->> 'vehicle_color'), '') = '' THEN m := array_append(m, 'vehicle_color'); END IF;
    IF NOT public.tez_valid_plate(rj ->> 'vehicle_registration') THEN m := array_append(m, 'vehicle_registration'); END IF;
    IF COALESCE(rj ->> 'vehicle_doc_path', '') = '' THEN m := array_append(m, 'vehicle_registration_document'); END IF;
    IF COALESCE(btrim(rj ->> 'licence_number'), '') = '' THEN m := array_append(m, 'driving_licence_number'); END IF;
    IF COALESCE(rj ->> 'licence_doc_path', '') = '' THEN m := array_append(m, 'driving_licence_image'); END IF;
    IF NULLIF(rj ->> 'licence_expiry', '')::DATE < CURRENT_DATE THEN m := array_append(m, 'driving_licence_expired'); END IF;
  ELSE
    SELECT to_jsonb(v) INTO vj FROM public.vendors v WHERE v.user_id = p_user ORDER BY v.id LIMIT 1;
    vj := COALESCE(vj, '{}'::JSONB);
    IF COALESCE(btrim(vj ->> 'store_name'), '') = '' THEN m := array_append(m, 'store_name'); END IF;
    IF COALESCE(btrim(vj ->> 'address'), '') = '' THEN m := array_append(m, 'store_address'); END IF;
    IF vj ->> 'latitude' IS NULL OR vj ->> 'longitude' IS NULL THEN m := array_append(m, 'store_location'); END IF;
    IF COALESCE(btrim(vj ->> 'category'), '') = '' THEN m := array_append(m, 'business_category'); END IF;
    IF COALESCE(btrim(vj ->> 'business_contact'), '') = '' AND COALESCE(btrim(u.phone), '') = '' THEN
      m := array_append(m, 'business_contact');
    END IF;
  END IF;

  IF public.tez_payout_status(p_user) = 'missing' THEN m := array_append(m, 'payout_account'); END IF;
  RETURN m;
END;
$$;

-- Required documents that are not approved and valid (empty = all good).
CREATE OR REPLACE FUNCTION public.tez_documents_pending(p_user BIGINT)
RETURNS TEXT[]
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT COALESCE(array_agg(req.t ORDER BY req.t), ARRAY[]::TEXT[])
    FROM public.users u
   CROSS JOIN LATERAL unnest(public.tez_required_documents(u.role)) AS req(t)
    LEFT JOIN public.account_documents d ON d.user_id = u.id AND d.doc_type = req.t
   WHERE u.id = p_user
     AND (d.user_id IS NULL OR d.status <> 'approved'
          OR (d.expires_on IS NOT NULL AND d.expires_on < CURRENT_DATE))
$$;

CREATE OR REPLACE FUNCTION public.tez_payout_ok(p_user BIGINT, p_role TEXT)
RETURNS BOOLEAN
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  -- '<role>_require_verified_payout' = false → submitted is enough; default: verified.
  SELECT CASE
    WHEN lower(COALESCE((SELECT btrim(setting_value::TEXT, ' "') FROM public.app_settings
                          WHERE setting_key = lower(COALESCE(p_role, '')) || '_require_verified_payout'
                          LIMIT 1), 'true')) IN ('false', '0', 'no')
      THEN public.tez_payout_status(p_user) <> 'missing'
    ELSE public.tez_payout_status(p_user) = 'verified' END
$$;

-- THE single eligibility rule for riders (every gate calls this).
CREATE OR REPLACE FUNCTION public.tez_rider_ready(p_user BIGINT)
RETURNS BOOLEAN
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT public.tez_account_active(p_user)
     AND cardinality(public.tez_verification_missing(p_user)) = 0
     AND cardinality(public.tez_documents_pending(p_user)) = 0
     AND public.tez_payout_ok(p_user, 'rider')
$$;

CREATE OR REPLACE FUNCTION public.tez_vendor_ready(p_user BIGINT)
RETURNS BOOLEAN
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT public.tez_account_active(p_user)
     AND cardinality(public.tez_verification_missing(p_user)) = 0
     AND cardinality(public.tez_documents_pending(p_user)) = 0
     AND public.tez_payout_ok(p_user, 'vendor')
$$;

CREATE OR REPLACE FUNCTION public.tez_rider_gate_message(p_user BIGINT)
RETURNS TEXT
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_missing TEXT[] := public.tez_verification_missing(p_user);
  v_docs TEXT[] := public.tez_documents_pending(p_user);
BEGIN
  IF NOT public.tez_account_active(p_user) THEN
    RETURN 'Your rider account is not approved (or is suspended). You can take deliveries after Admin approval.';
  ELSIF cardinality(v_missing) > 0 THEN
    RETURN 'Complete your profile before taking deliveries. Missing: ' || array_to_string(v_missing, ', ');
  ELSIF cardinality(v_docs) > 0 THEN
    RETURN 'These documents are waiting for Admin verification or have expired: ' || array_to_string(v_docs, ', ');
  ELSIF NOT public.tez_payout_ok(p_user, 'rider') THEN
    RETURN 'Your payout account is waiting for Admin verification.';
  END IF;
  RETURN 'Your rider account is ready.';
END;
$$;

-- Store orders only for ready vendors (existing trigger function, stricter).
CREATE OR REPLACE FUNCTION public.tez_vendor_orders_require_active_store()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF NEW.vendor_id IS NOT NULL AND NOT public.tez_vendor_ready(NEW.vendor_id::TEXT::BIGINT) THEN
    RAISE EXCEPTION 'This store is not accepting orders right now.' USING ERRCODE = 'P0001';
  END IF;
  RETURN NEW;
END;
$$;

-- A rider who stops being eligible (document rejected / resubmitted /
-- expired, payout rejected, account rejected) is taken offline at once, so no
-- new offers or automatic assignments reach them. Gates still re-check.
CREATE OR REPLACE FUNCTION public.tez_enforce_rider_offline(p_user BIGINT)
RETURNS VOID
LANGUAGE sql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  UPDATE public.riders SET is_online = FALSE
   WHERE userid = p_user AND COALESCE(is_online, FALSE) AND NOT public.tez_rider_ready(p_user)
$$;
REVOKE ALL ON FUNCTION public.tez_enforce_rider_offline(BIGINT) FROM PUBLIC;

-- Riders online right now who are no longer eligible go offline.
UPDATE public.riders r SET is_online = FALSE
 WHERE COALESCE(r.is_online, FALSE) AND r.userid IS NOT NULL AND NOT public.tez_rider_ready(r.userid);

-- 6. Expiry monitor (daily) ---------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.tez_check_document_expiry()
RETURNS INT
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_days INT := public.tez_setting_num('document_expiry_warning_days', 30)::INT;
  d RECORD;
  v_n INT := 0;
  v_label TEXT;
BEGIN
  FOR d IN SELECT * FROM public.account_documents WHERE expires_on IS NOT NULL FOR UPDATE LOOP
    v_label := CASE d.doc_type WHEN 'cnic' THEN 'CNIC' WHEN 'driving_licence' THEN 'driving licence'
                               ELSE replace(d.doc_type, '_', ' ') END;
    IF d.expires_on < CURRENT_DATE AND d.expired_notified_at IS NULL THEN
      UPDATE public.account_documents
         SET status = 'expired', expired_notified_at = NOW(), replacement_allowed_until = NULL
       WHERE user_id = d.user_id AND doc_type = d.doc_type;
      PERFORM public.tez_notify(d.user_id, 'Document Expired ⚠️',
        'Your ' || v_label || ' expired on ' || to_char(d.expires_on, 'DD Mon YYYY') ||
        '. Upload the renewed ' || v_label || ' in your profile. You cannot receive new orders until it is verified.',
        'account', NULL);
      UPDATE public.riders SET is_online = FALSE WHERE userid = d.user_id AND COALESCE(is_online, FALSE);
      v_n := v_n + 1;
    ELSIF d.expires_on >= CURRENT_DATE AND d.expires_on <= CURRENT_DATE + v_days
          AND d.expiry_warned_at IS NULL AND d.status = 'approved' THEN
      UPDATE public.account_documents SET expiry_warned_at = NOW()
       WHERE user_id = d.user_id AND doc_type = d.doc_type;
      PERFORM public.tez_notify(d.user_id, 'Document Expiring Soon',
        'Your ' || v_label || ' expires on ' || to_char(d.expires_on, 'DD Mon YYYY') ||
        '. Upload the renewed ' || v_label || ' after it expires to keep receiving orders.', 'account', NULL);
      v_n := v_n + 1;
    END IF;
  END LOOP;
  RETURN v_n;
END;
$$;
REVOKE ALL ON FUNCTION public.tez_check_document_expiry() FROM PUBLIC;

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
    PERFORM cron.unschedule(jobid) FROM cron.job WHERE jobname = 'tez_document_expiry';
    PERFORM cron.schedule('tez_document_expiry', '15 2 * * *', 'SELECT public.tez_check_document_expiry()');
  END IF;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'pg_cron not available: expiry is still enforced on every order gate; notifications need the job.';
END $$;
SELECT public.tez_check_document_expiry();

-- 7. User-facing status (existing RPC, extended) ---------------------------------------
CREATE OR REPLACE FUNCTION public.get_my_verification()
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_id BIGINT;
  u RECORD;
  v_missing TEXT[];
  v_docs TEXT[];
  v_status TEXT;
BEGIN
  SELECT id INTO v_id FROM public.users
   WHERE id IN (SELECT public.tez_app_user_ids())
   ORDER BY CASE WHEN lower(role) IN ('rider', 'vendor') THEN 0 ELSE 1 END, id
   LIMIT 1;
  IF v_id IS NULL THEN
    RETURN jsonb_build_object('success', false, 'message', 'Account not found.');
  END IF;
  SELECT * INTO u FROM public.users WHERE id = v_id;
  v_missing := public.tez_verification_missing(u.id);
  v_docs := public.tez_documents_pending(u.id);
  v_status := CASE
    WHEN COALESCE(u.is_blocked, FALSE) THEN 'suspended'
    WHEN lower(COALESCE(u.role, '')) NOT IN ('rider', 'vendor') THEN 'approved'
    WHEN cardinality(v_missing) > 0 THEN 'incomplete'
    WHEN EXISTS (SELECT 1 FROM public.account_documents d WHERE d.user_id = u.id
                  AND (d.status = 'expired' OR (d.expires_on IS NOT NULL AND d.expires_on < CURRENT_DATE))) THEN 'expired'
    WHEN lower(COALESCE(u.verification_status, '')) = 'rejected'
         OR EXISTS (SELECT 1 FROM public.account_documents d WHERE d.user_id = u.id AND d.status = 'rejected') THEN 'rejected'
    WHEN cardinality(v_docs) > 0 OR NOT public.tez_payout_ok(u.id, u.role)
         OR lower(COALESCE(u.verification_status, '')) NOT IN ('approved', 'verified', 'active') THEN 'pending_verification'
    ELSE 'approved' END;

  RETURN jsonb_build_object(
    'success', true,
    'user_id', u.id,
    'role', u.role,
    'status', v_status,
    'account_status', lower(COALESCE(u.verification_status, '')),
    'rejection_reason', u.rejection_reason,
    'blocked_reason', u.blocked_reason,
    'submitted_at', u.verification_submitted_at,
    'reviewed_at', u.reviewed_at,
    'missing', to_jsonb(v_missing),
    'documents_pending', to_jsonb(v_docs),
    'documents', COALESCE((SELECT jsonb_agg(jsonb_build_object(
        'doc_type', req.t,
        'status', CASE WHEN d.user_id IS NULL THEN 'missing'
                       WHEN d.expires_on IS NOT NULL AND d.expires_on < CURRENT_DATE THEN 'expired'
                       ELSE d.status END,
        'rejection_reason', d.rejection_reason,
        'expires_on', d.expires_on,
        'can_replace', public.tez_document_change_allowed(u.id, req.t),
        'replacement_requested_at', d.replacement_requested_at) ORDER BY req.ord)
      FROM unnest(public.tez_required_documents(u.role)) WITH ORDINALITY AS req(t, ord)
      LEFT JOIN public.account_documents d ON d.user_id = u.id AND d.doc_type = req.t), '[]'::JSONB),
    'payout_status', public.tez_payout_status(u.id),
    'ready', CASE lower(COALESCE(u.role, '')) WHEN 'rider' THEN public.tez_rider_ready(u.id)
                                              WHEN 'vendor' THEN public.tez_vendor_ready(u.id) ELSE TRUE END,
    'history', COALESCE((SELECT jsonb_agg(jsonb_build_object('action', h.action, 'reason', h.reason,
                                                              'created_at', h.created_at) ORDER BY h.created_at DESC)
                           FROM (SELECT * FROM public.verification_history
                                  WHERE user_id = u.id ORDER BY created_at DESC LIMIT 20) h), '[]'::JSONB)
  );
END;
$$;

-- Exceptional replacement (lost / damaged / legally replaced): ask Admin.
CREATE OR REPLACE FUNCTION public.request_document_replacement(p_doc_type TEXT, p_reason TEXT)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_user BIGINT;
  v_reason TEXT := NULLIF(left(btrim(COALESCE(p_reason, '')), 300), '');
BEGIN
  SELECT id INTO v_user FROM public.users
   WHERE id IN (SELECT public.tez_app_user_ids()) AND lower(role) IN ('rider', 'vendor') ORDER BY id LIMIT 1;
  IF v_user IS NULL OR p_doc_type NOT IN ('cnic', 'driving_licence') THEN
    RETURN jsonb_build_object('success', false, 'message', 'Request not allowed.');
  END IF;
  IF v_reason IS NULL OR length(v_reason) < 5 THEN
    RETURN jsonb_build_object('success', false, 'message', 'Please explain why the document must be replaced.');
  END IF;
  UPDATE public.account_documents SET replacement_requested_at = NOW()
   WHERE user_id = v_user AND doc_type = p_doc_type;
  PERFORM public.tez_notify_admins('Document Replacement Request',
    'User #' || v_user || ' asks to replace their ' || replace(p_doc_type, '_', ' ') || ': ' || v_reason, NULL);
  PERFORM public.tez_log_verification(v_user, 'REPLACEMENT_REQUESTED', NULL, NULL, p_doc_type || ': ' || v_reason);
  RETURN jsonb_build_object('success', true, 'message', 'Request sent to Admin. You will be notified when you can upload the new document.');
END;
$$;
GRANT EXECUTE ON FUNCTION public.request_document_replacement(TEXT, TEXT) TO authenticated;

-- 8. Admin review RPCs --------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.admin_review_document(p_user_id BIGINT, p_doc_type TEXT, p_approve BOOLEAN, p_reason TEXT DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_reason TEXT := NULLIF(btrim(COALESCE(p_reason, '')), '');
  d RECORD;
  v_label TEXT := replace(p_doc_type, '_', ' ');
BEGIN
  IF NOT public.tez_is_admin() THEN
    RETURN jsonb_build_object('success', false, 'message', 'Admin access required.');
  END IF;
  SELECT * INTO d FROM public.account_documents WHERE user_id = p_user_id AND doc_type = p_doc_type FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'message', 'This document has not been submitted yet.');
  END IF;
  IF NOT COALESCE(p_approve, FALSE) AND v_reason IS NULL THEN
    RETURN jsonb_build_object('success', false, 'message', 'A rejection reason is required.');
  END IF;
  IF COALESCE(p_approve, FALSE) AND d.expires_on IS NOT NULL AND d.expires_on < CURRENT_DATE THEN
    RETURN jsonb_build_object('success', false, 'message', 'This document has expired and cannot be approved.');
  END IF;
  UPDATE public.account_documents
     SET status = CASE WHEN p_approve THEN 'approved' ELSE 'rejected' END,
         rejection_reason = CASE WHEN p_approve THEN NULL ELSE v_reason END,
         reviewed_at = NOW(), reviewed_by = public.tez_app_user_id('admin'),
         replacement_allowed_until = NULL, replacement_requested_at = NULL,
         expiry_warned_at = NULL, expired_notified_at = NULL
   WHERE user_id = p_user_id AND doc_type = p_doc_type;
  PERFORM public.tez_log_verification(p_user_id, CASE WHEN p_approve THEN 'DOC_APPROVED' ELSE 'DOC_REJECTED' END,
                                      d.status, CASE WHEN p_approve THEN 'approved' ELSE 'rejected' END,
                                      p_doc_type || COALESCE(': ' || v_reason, ''));
  PERFORM public.tez_enforce_rider_offline(p_user_id);
  PERFORM public.tez_notify(p_user_id,
    CASE WHEN p_approve THEN 'Document Approved ✅' ELSE 'Document Rejected' END,
    CASE WHEN p_approve THEN 'Your ' || v_label || ' has been verified.'
         ELSE 'Your ' || v_label || ' was rejected: ' || v_reason || '. Please upload a correct one in your profile.' END,
    'account', NULL);
  RETURN jsonb_build_object('success', true, 'message', 'Document ' || CASE WHEN p_approve THEN 'approved.' ELSE 'rejected.' END);
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_allow_document_replacement(p_user_id BIGINT, p_doc_type TEXT, p_hours INT DEFAULT 48)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF NOT public.tez_is_admin() THEN
    RETURN jsonb_build_object('success', false, 'message', 'Admin access required.');
  END IF;
  UPDATE public.account_documents
     SET replacement_allowed_until = NOW() + make_interval(hours => GREATEST(LEAST(COALESCE(p_hours, 48), 168), 1))
   WHERE user_id = p_user_id AND doc_type = p_doc_type;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'message', 'Document not found.');
  END IF;
  PERFORM public.tez_log_verification(p_user_id, 'REPLACEMENT_ALLOWED', NULL, NULL, p_doc_type);
  PERFORM public.tez_notify(p_user_id, 'Document Replacement Allowed',
    'You can now upload a new ' || replace(p_doc_type, '_', ' ') || ' in your profile. It will be verified again.', 'account', NULL);
  RETURN jsonb_build_object('success', true, 'message', 'Replacement allowed for ' || COALESCE(p_hours, 48) || ' hours.');
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_review_payout_account(p_user_id BIGINT, p_approve BOOLEAN, p_reason TEXT DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_reason TEXT := NULLIF(btrim(COALESCE(p_reason, '')), '');
  v_status TEXT := CASE WHEN p_approve THEN 'verified' ELSE 'rejected' END;
  v_admin BIGINT := public.tez_app_user_id('admin');
  v_n INT := 0;
BEGIN
  IF NOT public.tez_is_admin() THEN
    RETURN jsonb_build_object('success', false, 'message', 'Admin access required.');
  END IF;
  IF NOT COALESCE(p_approve, FALSE) AND v_reason IS NULL THEN
    RETURN jsonb_build_object('success', false, 'message', 'A rejection reason is required.');
  END IF;
  UPDATE public.rider_payout_accounts
     SET verification_status = v_status, rejection_reason = CASE WHEN p_approve THEN NULL ELSE v_reason END,
         verified_at = CASE WHEN p_approve THEN NOW() END, verified_by = v_admin
   WHERE rider_user_id = p_user_id;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  IF v_n = 0 THEN
    UPDATE public.vendor_payout_accounts
       SET verification_status = v_status, rejection_reason = CASE WHEN p_approve THEN NULL ELSE v_reason END,
           verified_at = CASE WHEN p_approve THEN NOW() END, verified_by = v_admin
     WHERE vendor_user_id = p_user_id;
    GET DIAGNOSTICS v_n = ROW_COUNT;
  END IF;
  IF v_n = 0 THEN
    RETURN jsonb_build_object('success', false, 'message', 'No payout account submitted.');
  END IF;
  PERFORM public.tez_log_verification(p_user_id, CASE WHEN p_approve THEN 'PAYOUT_VERIFIED' ELSE 'PAYOUT_REJECTED' END,
                                      NULL, v_status, v_reason);
  PERFORM public.tez_enforce_rider_offline(p_user_id);
  -- No account details in the notification.
  PERFORM public.tez_notify(p_user_id,
    CASE WHEN p_approve THEN 'Payout Account Verified ✅' ELSE 'Payout Account Rejected' END,
    CASE WHEN p_approve THEN 'Your payout account has been verified.'
         ELSE 'Your payout account was not verified: ' || v_reason || '. Please update it in your profile.' END,
    'account', NULL);
  RETURN jsonb_build_object('success', true, 'message', 'Payout account ' || v_status || '.');
END;
$$;

-- Account approval needs every mandatory document approved (existing RPC).
CREATE OR REPLACE FUNCTION public.admin_review_account(p_user_id BIGINT, p_approve BOOLEAN, p_reason TEXT DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  u RECORD;
  v_missing TEXT[];
  v_docs TEXT[];
  v_to TEXT;
  v_reason TEXT := NULLIF(btrim(COALESCE(p_reason, '')), '');
BEGIN
  IF NOT public.tez_is_admin() THEN
    RETURN jsonb_build_object('success', false, 'message', 'Admin access required.');
  END IF;
  SELECT * INTO u FROM public.users WHERE id = p_user_id FOR UPDATE;
  IF NOT FOUND OR lower(COALESCE(u.role, '')) NOT IN ('rider', 'vendor') THEN
    RETURN jsonb_build_object('success', false, 'message', 'Rider or vendor account not found.');
  END IF;
  IF NOT COALESCE(p_approve, FALSE) AND v_reason IS NULL THEN
    RETURN jsonb_build_object('success', false, 'message', 'A rejection reason is required.');
  END IF;
  IF COALESCE(p_approve, FALSE) THEN
    v_missing := public.tez_verification_missing(u.id);
    IF cardinality(v_missing) > 0 THEN
      RETURN jsonb_build_object('success', false, 'missing', to_jsonb(v_missing),
        'message', 'Cannot approve: required items are missing (' || array_to_string(v_missing, ', ') || ').');
    END IF;
    v_docs := public.tez_documents_pending(u.id);
    IF cardinality(v_docs) > 0 THEN
      RETURN jsonb_build_object('success', false, 'documents_pending', to_jsonb(v_docs),
        'message', 'Cannot approve: approve each document first (' || array_to_string(v_docs, ', ') || ').');
    END IF;
  END IF;

  v_to := CASE WHEN p_approve THEN 'approved' ELSE 'rejected' END;
  UPDATE public.users
     SET verification_status = v_to,
         rejection_reason = CASE WHEN p_approve THEN NULL ELSE v_reason END,
         reviewed_at = NOW(),
         reviewed_by = public.tez_app_user_id('admin')
   WHERE id = u.id;
  PERFORM public.tez_log_verification(u.id, CASE WHEN p_approve THEN 'APPROVED' ELSE 'REJECTED' END,
                                      u.verification_status, v_to, v_reason);
  PERFORM public.tez_enforce_rider_offline(u.id);
  PERFORM public.tez_notify(u.id,
    CASE WHEN p_approve THEN 'Profile Verified ✅' ELSE 'Verification Not Approved' END,
    CASE WHEN p_approve
      THEN 'Your ' || u.role || ' account has been approved. Sign in to start using Tez Rider.'
      ELSE 'Your verification was not approved. Reason: ' || v_reason || '. Please correct it and resubmit.'
    END, 'account', NULL);
  RETURN jsonb_build_object('success', true, 'status', v_to, 'message', 'Account ' || v_to || '.');
END;
$$;

-- Admin detail view (existing RPC, extended with documents + payout + licence).
CREATE OR REPLACE FUNCTION public.admin_get_verification_details(p_user_id BIGINT)
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  u RECORD;
BEGIN
  IF NOT public.tez_is_admin() THEN
    RETURN jsonb_build_object('success', false, 'message', 'Admin access required.');
  END IF;
  SELECT * INTO u FROM public.users WHERE id = p_user_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'message', 'Account not found.');
  END IF;
  RETURN jsonb_build_object(
    'success', true,
    'user', jsonb_build_object(
      'id', u.id, 'name', u.name, 'email', u.email, 'phone', u.phone, 'role', u.role,
      'profile_image', u.profile_image, 'cnic', u.cnic, 'cnic_expiry', u.cnic_expiry,
      'cnic_front_path', u.cnic_front_path, 'cnic_back_path', u.cnic_back_path,
      'residential_address', u.residential_address, 'emergency_contact', u.emergency_contact,
      'verification_status', u.verification_status, 'is_blocked', u.is_blocked,
      'blocked_reason', u.blocked_reason, 'rejection_reason', u.rejection_reason,
      'submitted_at', u.verification_submitted_at, 'reviewed_at', u.reviewed_at,
      'business_name', u.business_name),
    'rider', (SELECT to_jsonb(r) FROM (SELECT vehicle_type, vehicle_registration, vehicle_model, vehicle_doc_path,
                                              licence_number, licence_doc_path, licence_expiry
                                         FROM public.riders WHERE userid = u.id ORDER BY id LIMIT 1) r),
    'vendor', (SELECT to_jsonb(v) FROM (SELECT store_name, description, category, address, latitude, longitude,
                                               logo_url, business_contact, business_doc_path, operating_days
                                          FROM public.vendors WHERE user_id = u.id ORDER BY id LIMIT 1) v),
    'documents', COALESCE((SELECT jsonb_agg(jsonb_build_object(
        'doc_type', req.t, 'status', COALESCE(d.status, 'missing'), 'rejection_reason', d.rejection_reason,
        'expires_on', d.expires_on, 'submitted_at', d.submitted_at, 'reviewed_at', d.reviewed_at,
        'replacement_requested_at', d.replacement_requested_at,
        'replacement_allowed_until', d.replacement_allowed_until) ORDER BY req.ord)
      FROM unnest(public.tez_required_documents(u.role)) WITH ORDINALITY AS req(t, ord)
      LEFT JOIN public.account_documents d ON d.user_id = u.id AND d.doc_type = req.t), '[]'::JSONB),
    'payout', COALESCE(
      (SELECT to_jsonb(p) - 'verified_by' FROM public.rider_payout_accounts p WHERE p.rider_user_id = u.id),
      (SELECT to_jsonb(p) - 'verified_by' FROM public.vendor_payout_accounts p WHERE p.vendor_user_id = u.id)),
    'missing', to_jsonb(public.tez_verification_missing(u.id)),
    'documents_pending', to_jsonb(public.tez_documents_pending(u.id)),
    'history', COALESCE((SELECT jsonb_agg(jsonb_build_object('action', h.action, 'reason', h.reason,
                           'from', h.from_status, 'to', h.to_status, 'created_at', h.created_at,
                           'actor', (SELECT email FROM public.users a WHERE a.id = h.actor_id))
                           ORDER BY h.created_at DESC)
                           FROM public.verification_history h WHERE h.user_id = u.id), '[]'::JSONB)
  );
END;
$$;

-- 9. COD ledger + settlement statuses ----------------------------------------------------
ALTER TABLE public.rider_cod_settlements ADD COLUMN IF NOT EXISTS status TEXT NOT NULL DEFAULT 'verified';
ALTER TABLE public.rider_cod_settlements ADD COLUMN IF NOT EXISTS status_note TEXT;
DO $$ BEGIN
  ALTER TABLE public.rider_cod_settlements ADD CONSTRAINT rider_cod_settlement_status_chk
    CHECK (status IN ('pending', 'verified', 'failed', 'disputed'));
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
ALTER TABLE public.vendor_payouts ADD COLUMN IF NOT EXISTS status TEXT NOT NULL DEFAULT 'paid';
ALTER TABLE public.vendor_payouts ADD COLUMN IF NOT EXISTS status_note TEXT;
DO $$ BEGIN
  ALTER TABLE public.vendor_payouts ADD CONSTRAINT vendor_payouts_status_chk
    CHECK (status IN ('pending', 'paid', 'failed', 'disputed'));
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

-- Mark a deposit / payout failed or disputed (only 'verified'/'paid' count as settled).
CREATE OR REPLACE FUNCTION public.admin_set_settlement_status(p_kind TEXT, p_id BIGINT, p_status TEXT, p_note TEXT DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_user BIGINT;
BEGIN
  IF NOT public.tez_is_admin() THEN
    RETURN jsonb_build_object('success', false, 'message', 'Admin access required.');
  END IF;
  IF p_kind = 'rider_deposit' AND p_status IN ('pending', 'verified', 'failed', 'disputed') THEN
    UPDATE public.rider_cod_settlements SET status = p_status, status_note = NULLIF(btrim(p_note), '')
     WHERE id = p_id RETURNING rider_user_id INTO v_user;
  ELSIF p_kind = 'vendor_payout' AND p_status IN ('pending', 'paid', 'failed', 'disputed') THEN
    UPDATE public.vendor_payouts SET status = p_status, status_note = NULLIF(btrim(p_note), '')
     WHERE id = p_id RETURNING vendor_user_id INTO v_user;
  ELSE
    RETURN jsonb_build_object('success', false, 'message', 'Unknown record or status.');
  END IF;
  IF v_user IS NULL THEN
    RETURN jsonb_build_object('success', false, 'message', 'Record not found.');
  END IF;
  PERFORM public.tez_notify(v_user, 'Settlement Update',
    CASE p_kind WHEN 'rider_deposit' THEN 'Your cash deposit #' ELSE 'Your payout #' END || p_id ||
    ' is now ' || p_status || '.', 'account', NULL);
  RETURN jsonb_build_object('success', true, 'message', 'Status updated.');
END;
$$;

-- Order-wise COD reconciliation (admin only). Rider keeps 90% of the delivery
-- charge; Tez Rider 10% of the delivery charge + service fee; vendors receive
-- their full product amount; coupon discounts are absorbed by Tez Rider.
CREATE OR REPLACE FUNCTION public.admin_cod_ledger(p_from DATE DEFAULT NULL, p_to DATE DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF NOT public.tez_is_admin() THEN
    RETURN jsonb_build_object('success', false, 'message', 'Admin access required.');
  END IF;
  RETURN jsonb_build_object('success', true, 'orders', COALESCE((
    SELECT jsonb_agg(row_to_json(x) ORDER BY x.delivered_at DESC)
      FROM (
        SELECT o.id AS order_id, o.rider_id, o.delivered_at,
               COALESCE(o.amount, 0) AS cod_collected,
               COALESCE((SELECT sum(vo.sub_total) FROM public.vendor_orders vo
                          WHERE vo.order_id = o.id AND public.tez_norm_vendor_status(vo.status) <> 'cancelled'), 0) AS vendor_payable,
               COALESCE(NULLIF(o.fare, 0), o.delivery_fee, 0) AS delivery_charge,
               COALESCE(o.rider_earning, 0) AS rider_earning,
               COALESCE(o.company_commission, 0) AS company_commission,
               COALESCE(o.submission_fee, 0) AS service_fee,
               COALESCE(o.coupon_discount, 0) AS coupon_discount,
               COALESCE(o.amount, 0) - COALESCE(o.rider_earning, 0) AS rider_owes_company
          FROM public.orders o
         WHERE public.tez_norm_status(o.order_status) = 'delivered'
           AND lower(COALESCE(o.payment_method, 'cod')) = 'cod'
           AND (p_from IS NULL OR o.delivered_at::DATE >= p_from)
           AND (p_to IS NULL OR o.delivered_at::DATE <= p_to)
         LIMIT 2000) x), '[]'::JSONB));
END;
$$;

-- 10. Grants --------------------------------------------------------------------------
DO $$
DECLARE f TEXT;
BEGIN
  FOREACH f IN ARRAY ARRAY[
    'public.admin_review_document(bigint, text, boolean, text)',
    'public.admin_allow_document_replacement(bigint, text, integer)',
    'public.admin_review_payout_account(bigint, boolean, text)',
    'public.admin_set_settlement_status(text, bigint, text, text)',
    'public.admin_cod_ledger(date, date)',
    'public.get_my_verification()'
  ] LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon', f);
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated', f);
  END LOOP;
END $$;

-- 11. Tell existing incomplete riders / vendors once --------------------------------------
INSERT INTO public.notifications (user_id, title, message, type)
SELECT u.id, 'Complete Your Profile to Continue',
       'Your profile is incomplete. Please update your profile and submit all required information and documents. '
       || 'You will be able to use your account features once your profile is completed and verified by Admin.',
       'account'
  FROM public.users u
 WHERE lower(COALESCE(u.role, '')) IN ('rider', 'vendor')
   AND COALESCE(u.is_blocked, FALSE) = FALSE
   AND (cardinality(public.tez_verification_missing(u.id)) > 0 OR cardinality(public.tez_documents_pending(u.id)) > 0)
   AND NOT EXISTS (SELECT 1 FROM public.notifications n
                    WHERE n.user_id = u.id AND n.title = 'Complete Your Profile to Continue'
                      AND n.created_at > NOW() - INTERVAL '7 days');
