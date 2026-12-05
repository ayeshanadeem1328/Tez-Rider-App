-- ==============================================================================
-- TEZ RIDER — PICKUP PROOF PHOTOS FOR THE RIDER'S PERSONAL ERRANDS
-- ------------------------------------------------------------------------------
-- STEP 1 (once): Supabase -> Storage -> bucket "errand-images" (PRIVATE) ->
--   create folder "demo" -> upload from the project folder
--   demo_delivery_proofs/ with exactly these names:
--       errand_pickup_1.png   errand_pickup_2.png
-- STEP 2: run this file in the SQL Editor (role postgres / without RLS).
--
-- Every errand of the rider below that was picked up (in progress or
-- completed) and has no pickup photo yet gets one of the 2 photos (in turn),
-- timed at the pickup. They show as "Pickup proof" to the customer, the rider
-- and admin, exactly like a photo taken in the app. Safe to run again.
-- ==============================================================================

-- Shared photos (outside the "<errand id>/" folders) may be opened by whoever
-- may see an errand that uses them — nobody else.
DROP POLICY IF EXISTS tez_errand_images_read_linked ON storage.objects;
CREATE POLICY tez_errand_images_read_linked ON storage.objects FOR SELECT TO authenticated
  USING (bucket_id = 'errand-images'
         AND EXISTS (SELECT 1 FROM public.personal_errand_images i
                      WHERE i.storage_path = storage.objects.name
                        AND public.tez_can_view_errand(i.errand_id)));

CREATE TEMP TABLE IF NOT EXISTS tez_errand_proof_log (errand_id BIGINT, status TEXT, photo TEXT, taken_at TIMESTAMPTZ);
TRUNCATE tez_errand_proof_log;

DO $$
DECLARE
  c_rider_email TEXT := 'TezRider@gmail.com';
  v_rider BIGINT;
  e       RECORD;
  v_i     INT := 0;
  v_path  TEXT;
  v_at    TIMESTAMPTZ;
BEGIN
  SELECT id INTO v_rider FROM public.users WHERE lower(email) = lower(c_rider_email) ORDER BY id LIMIT 1;
  IF v_rider IS NULL THEN RAISE EXCEPTION 'Rider % not found.', c_rider_email; END IF;

  FOR e IN
    SELECT x.* FROM public.personal_errands x
     WHERE x.rider_id = v_rider
       AND upper(x.status::TEXT) NOT IN ('REQUESTED', 'AWAITING_RIDER_ACCEPTANCE', 'ACCEPTED',
                                         'ON_THE_WAY_TO_PICKUP', 'CANCELLED')
       AND NOT EXISTS (SELECT 1 FROM public.personal_errand_images i
                        WHERE i.errand_id = x.id AND i.kind = 'pickup_proof')
     ORDER BY x.created_at
  LOOP
    v_i := v_i + 1;
    v_path := 'demo/errand_pickup_' || (1 + (v_i - 1) % 2) || '.png';
    v_at := COALESCE((to_jsonb(e) ->> 'picked_up_at')::TIMESTAMPTZ,
                     (to_jsonb(e) ->> 'rider_assigned_at')::TIMESTAMPTZ + INTERVAL '15 minutes',
                     e.created_at + INTERVAL '30 minutes');
    INSERT INTO public.personal_errand_images (errand_id, kind, storage_path, uploaded_by, created_at)
    VALUES (e.id, 'pickup_proof', v_path, v_rider, v_at);
    INSERT INTO tez_errand_proof_log VALUES (e.id, e.status::TEXT, v_path, v_at);
  END LOOP;

  IF v_i = 0 THEN
    INSERT INTO tez_errand_proof_log VALUES (NULL, 'No picked-up errand without a pickup photo for ' || c_rider_email, NULL, NULL);
  END IF;
END $$;

SELECT * FROM tez_errand_proof_log ORDER BY taken_at NULLS FIRST;
