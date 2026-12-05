-- ==============================================================================
-- TEZ RIDER — CUSTOMER RATES THE RIDER OF A COMPLETED PERSONAL ERRAND
-- ------------------------------------------------------------------------------
-- Same rules as submit_rider_rating() for orders:
--   * only the errand's customer, only after the errand is COMPLETED,
--     only once per errand, 1–5 stars + optional comment (max 500 chars)
--   * stored in public.reviews with order_id = 'errand:<id>' so it can never
--     collide with a store order id; reviewee_id = rider's users.id
--   * the rider's average (riders.rating) includes errand ratings
--
-- Run AFTER personal_errands_v2_migration.sql and order_experience_migration.sql.
-- Additive only (new functions). Safe to run again.
-- ==============================================================================

CREATE OR REPLACE FUNCTION public.get_errand_rider_rating(p_errand_id BIGINT)
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  e         public.personal_errands%ROWTYPE;
  v_rating  INT;
  v_comment TEXT;
  v_at      TIMESTAMPTZ;
BEGIN
  SELECT * INTO e FROM public.personal_errands WHERE id = p_errand_id;
  IF NOT FOUND OR e.customer_id NOT IN (SELECT public.tez_app_user_ids()) THEN
    RETURN jsonb_build_object('success', false, 'message', 'Errand not found.');
  END IF;

  IF e.rider_id IS NOT NULL THEN
    SELECT rating, comment, created_at INTO v_rating, v_comment, v_at FROM public.reviews
     WHERE order_id = 'errand:' || p_errand_id AND reviewee_id = e.rider_id::TEXT
     ORDER BY created_at LIMIT 1;
  END IF;

  RETURN jsonb_build_object(
    'success', true,
    'rider_id', e.rider_id,
    'rated', v_rating IS NOT NULL,
    'rating', v_rating,
    'comment', v_comment,
    'rated_at', v_at,
    'can_rate', e.rider_id IS NOT NULL AND v_rating IS NULL AND e.status = 'COMPLETED'
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.submit_errand_rider_rating(
  p_errand_id BIGINT,
  p_rating INT,
  p_comment TEXT DEFAULT NULL
) RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  e         public.personal_errands%ROWTYPE;
  v_uid     UUID := auth.uid();
  v_comment TEXT;
  v_avg     NUMERIC;
  v_cnt     INT;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('success', false, 'message', 'Please sign in again.');
  END IF;

  -- Row lock serialises two quick taps / two devices.
  SELECT * INTO e FROM public.personal_errands WHERE id = p_errand_id FOR UPDATE;
  IF NOT FOUND OR e.customer_id NOT IN (SELECT public.tez_app_user_ids()) THEN
    RETURN jsonb_build_object('success', false, 'message', 'Errand not found.');
  END IF;
  IF e.status <> 'COMPLETED' THEN
    RETURN jsonb_build_object('success', false, 'message', 'You can rate your rider after the errand is completed.');
  END IF;
  IF e.rider_id IS NULL THEN
    RETURN jsonb_build_object('success', false, 'message', 'No rider was assigned to this errand.');
  END IF;
  IF p_rating IS NULL OR p_rating < 1 OR p_rating > 5 THEN
    RETURN jsonb_build_object('success', false, 'message', 'Please choose between 1 and 5 stars.');
  END IF;
  IF EXISTS (SELECT 1 FROM public.reviews
              WHERE order_id = 'errand:' || p_errand_id AND reviewee_id = e.rider_id::TEXT) THEN
    RETURN jsonb_build_object('success', false, 'already_rated', true,
                              'message', 'You have already rated the rider for this errand.');
  END IF;

  v_comment := NULLIF(left(btrim(COALESCE(p_comment, '')), 500), '');

  INSERT INTO public.reviews (order_id, reviewer_id, reviewee_id, rating, comment)
  VALUES ('errand:' || p_errand_id, v_uid, e.rider_id::TEXT, p_rating, v_comment);

  SELECT round(avg(rating)::NUMERIC, 2), count(*) INTO v_avg, v_cnt
    FROM public.reviews WHERE reviewee_id = e.rider_id::TEXT;

  -- Keep riders.rating (used for rider ranking) equal to the real average.
  BEGIN
    IF EXISTS (SELECT 1 FROM information_schema.columns
                WHERE table_schema = 'public' AND table_name = 'riders' AND column_name = 'rating') THEN
      EXECUTE 'UPDATE public.riders SET rating = $1 WHERE userid = $2' USING v_avg, e.rider_id;
    END IF;
  EXCEPTION WHEN OTHERS THEN
    NULL; -- never lose the review because of a legacy column type
  END;

  BEGIN
    PERFORM public.tez_notify(e.rider_id, 'New Rating Received',
      'A customer rated your errand #' || p_errand_id || ': ' || p_rating || '/5.',
      'account', NULL);
    IF p_rating <= 2 AND v_cnt >= 2 AND v_avg < 3 THEN
      PERFORM public.tez_notify_admins('Low Rider Rating Alert',
        'Rider #' || e.rider_id || ' now averages ' || round(v_avg, 1) || '★ over ' || v_cnt || ' ratings.',
        NULL);
    END IF;
  EXCEPTION WHEN OTHERS THEN
    NULL; -- a notification problem must not undo the rating
  END;

  RETURN jsonb_build_object('success', true, 'rating', p_rating, 'comment', v_comment,
                            'message', 'Thank you for rating your rider!');
END;
$$;

DO $$
DECLARE f TEXT;
BEGIN
  FOREACH f IN ARRAY ARRAY[
    'public.get_errand_rider_rating(bigint)',
    'public.submit_errand_rider_rating(bigint, integer, text)'
  ] LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon', f);
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated', f);
  END LOOP;
END $$;
