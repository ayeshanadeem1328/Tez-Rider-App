-- Hotfix: "new row violates row-level security policy tez_errands_guard_select"
-- when a customer confirms a personal errand.
--
-- The app inserts with RETURNING (insert().select()), so Postgres applies the
-- SELECT policy to the new row. The old policy called tez_can_view_errand(id),
-- which looks the errand up again in a separate query; that query cannot see
-- the row being inserted, so the check failed. This version checks the row's
-- own columns. Who can see what is unchanged.
--
-- Run once in the Supabase SQL Editor.

BEGIN;

DROP POLICY IF EXISTS tez_errands_guard_select ON public.personal_errands;
CREATE POLICY tez_errands_guard_select ON public.personal_errands AS RESTRICTIVE FOR SELECT TO authenticated
  USING (
    customer_id IN (SELECT public.tez_app_user_ids())
    OR rider_id IN (SELECT public.tez_app_user_ids())
    OR public.tez_is_admin()
    OR public.tez_errand_has_open_offer(id)
  );

COMMIT;
