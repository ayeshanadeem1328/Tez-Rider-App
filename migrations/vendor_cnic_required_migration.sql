-- Vendors must provide the owner's CNIC again (number, front/back photos,
-- expiry) — admin requirement. Reverses the CNIC part of
-- vendor_no_cnic_migration.sql. Business registration is still NOT required.
--
-- Run AFTER verification_documents_and_settlement_migration.sql and
-- vendor_no_cnic_migration.sql. Safe to re-run.
--
-- Applies to EXISTING vendors too: an approved vendor without a CNIC becomes
-- "incomplete" (no new store orders) until they upload it and an admin
-- approves it. They are notified once (step 3).

-- 1. Required documents: vendor -> profile photo + CNIC.
CREATE OR REPLACE FUNCTION public.tez_required_documents(p_role TEXT)
RETURNS TEXT[]
LANGUAGE sql IMMUTABLE
AS $$
  SELECT CASE lower(COALESCE(p_role, ''))
    WHEN 'rider'  THEN ARRAY['profile_photo', 'cnic', 'driving_licence', 'vehicle_registration']
    WHEN 'vendor' THEN ARRAY['profile_photo', 'cnic']
    ELSE ARRAY[]::TEXT[] END
$$;

-- 2. Missing fields: CNIC checks apply to riders AND vendors.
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

  -- CNIC (riders and vendors)
  IF regexp_replace(COALESCE(u.cnic, ''), '\D', '', 'g') !~ '^[0-9]{13}$' THEN m := array_append(m, 'cnic_number'); END IF;
  IF COALESCE(u.cnic_front_path, '') = '' THEN m := array_append(m, 'cnic_front'); END IF;
  IF COALESCE(u.cnic_back_path, '') = '' THEN m := array_append(m, 'cnic_back'); END IF;
  IF u.cnic_expiry IS NOT NULL AND u.cnic_expiry < CURRENT_DATE THEN m := array_append(m, 'cnic_expired'); END IF;

  IF lower(u.role) = 'rider' THEN
    IF u.cnic_expiry IS NULL THEN m := array_append(m, 'cnic_expiry'); END IF;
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
GRANT EXECUTE ON FUNCTION public.tez_verification_missing(BIGINT) TO authenticated;

-- 3. Tell existing vendors without a CNIC (once per 7 days if re-run).
INSERT INTO public.notifications (user_id, title, message, type)
SELECT u.id, 'CNIC Required',
       'Tez Rider now requires the store owner''s CNIC. Please open your profile and upload your CNIC number '
       || 'and front/back photos. You will not receive new orders until it is submitted and verified by Admin.',
       'account'
  FROM public.users u
 WHERE lower(COALESCE(u.role, '')) = 'vendor'
   AND COALESCE(u.is_blocked, FALSE) = FALSE
   AND (regexp_replace(COALESCE(u.cnic, ''), '\D', '', 'g') !~ '^[0-9]{13}$'
        OR COALESCE(u.cnic_front_path, '') = ''
        OR COALESCE(u.cnic_back_path, '') = '')
   AND NOT EXISTS (SELECT 1 FROM public.notifications n
                    WHERE n.user_id = u.id AND n.title = 'CNIC Required'
                      AND n.created_at > NOW() - INTERVAL '7 days');
