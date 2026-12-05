-- ==============================================================================
-- TEZ RIDER — DELIVERY PROOF PHOTOS FOR THE RIDER'S DELIVERED ORDERS
-- ------------------------------------------------------------------------------
-- STEP 1 (once): Supabase -> Storage -> bucket "delivery_proofs" -> create a
--   folder "demo" -> upload the 3 photos from the project folder
--   demo_delivery_proofs/ with these exact names:
--       proof_1.png   proof_2.png   proof_3.png
--   (The bucket must be Public, like the app uses it.)
--
-- STEP 2: run this file in the SQL Editor (after demo_seed_orders.sql).
--
-- Every DELIVERED order of the rider below that has no proof yet gets one of
-- the 3 photos (in turn), with the delivery GPS point, capture time = delivery
-- time and "OTP verified". Shown to the customer (order history -> proof),
-- admin and the rider. Orders that already have a real proof are not touched.
-- Safe to run again.
-- ==============================================================================

DO $$
DECLARE
  c_rider_email TEXT := 'TezRider@gmail.com';
  c_base_url    TEXT := 'https://arrqsvejrfdbacfwtpcc.supabase.co/storage/v1/object/public/delivery_proofs/demo/';

  v_rider BIGINT;
  o       RECORD;
  v_url   TEXT;
  v_at    TIMESTAMPTZ;
  v_lat   DOUBLE PRECISION;
  v_lng   DOUBLE PRECISION;
  v_i     INT := 0;
  v_cols  TEXT[];
BEGIN
  SELECT u.id INTO v_rider FROM public.users u
   WHERE lower(u.email) = lower(c_rider_email) ORDER BY u.id LIMIT 1;
  IF v_rider IS NULL THEN
    RAISE EXCEPTION 'Rider % not found.', c_rider_email;
  END IF;

  SELECT array_agg(column_name::TEXT) INTO v_cols
    FROM information_schema.columns
   WHERE table_schema = 'public' AND table_name = 'delivery_proof';

  FOR o IN
    SELECT x.* FROM public.orders x
     WHERE x.rider_id = v_rider
       AND public.tez_norm_status(x.order_status) = 'delivered'
       AND COALESCE(btrim(x.delivery_proof_url), '') = ''
     ORDER BY COALESCE(x.delivered_at, x.created_at)
  LOOP
    v_i := v_i + 1;
    v_url := c_base_url || 'proof_' || (1 + (v_i - 1) % 3) || '.png';
    v_at  := COALESCE(o.delivered_at, o.created_at + INTERVAL '45 minutes');
    v_lat := COALESCE(o.delivery_lat::DOUBLE PRECISION, 31.5204);
    v_lng := COALESCE(o.delivery_lng::DOUBLE PRECISION, 74.3587);

    -- Status does not change, so no workflow / notification trigger fires.
    UPDATE public.orders
       SET delivery_proof_url = v_url,
           delivery_proof_lat = v_lat,
           delivery_proof_lng = v_lng,
           delivery_proof_timestamp = v_at - INTERVAL '1 minute',
           delivery_proof_accuracy = 8,
           delivery_is_mocked = FALSE,
           otp_verified_at = COALESCE(otp_verified_at, v_at)
     WHERE id = o.id;

    -- Audit row (columns differ between older and newer databases).
    IF v_cols IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.delivery_proof dp WHERE dp.order_id = o.id) THEN
      BEGIN
        IF 'image_url' = ANY (v_cols) THEN
          INSERT INTO public.delivery_proof (order_id, rider_id, customer_id, image_url, latitude, longitude,
                                             location, captured_at, verified_at, otp_verified)
          VALUES (o.id, v_rider, o.user_id, v_url, v_lat, v_lng,
                  'Customer Verified Doorstep', v_at - INTERVAL '1 minute', v_at, TRUE);
        ELSE
          INSERT INTO public.delivery_proof (order_id, rider_id, photo_url, captured_at, latitude, longitude, otp_verified_at)
          VALUES (o.id, v_rider, v_url, v_at - INTERVAL '1 minute', v_lat, v_lng, v_at);
        END IF;
      EXCEPTION WHEN OTHERS THEN
        RAISE NOTICE 'Order %: proof audit row skipped (%).', o.id, SQLERRM;
      END;
    END IF;
  END LOOP;

  RAISE NOTICE 'Delivery proof added to % delivered orders of %.', v_i, c_rider_email;
END $$;

SELECT o.id AS order_id, o.order_status, o.delivered_at, o.delivery_proof_url
  FROM public.orders o
  JOIN public.users u ON u.id = o.rider_id
 WHERE lower(u.email) = lower('TezRider@gmail.com')
   AND o.delivery_proof_url LIKE '%/delivery_proofs/demo/%'
 ORDER BY o.delivered_at;
