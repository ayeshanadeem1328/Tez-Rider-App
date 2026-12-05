-- Dynamic vendor/store favorites for TezRider customers
-- Run once in Supabase SQL Editor after the existing schema migrations.

ALTER TABLE public.favourite
  ADD COLUMN IF NOT EXISTS vendor_id BIGINT REFERENCES public.users(id) ON DELETE CASCADE;

-- Allow either a product favorite or a vendor/store favorite.
ALTER TABLE public.favourite
  ALTER COLUMN product_id DROP NOT NULL;

-- One vendor favorite per customer.
CREATE UNIQUE INDEX IF NOT EXISTS uq_favourite_customer_vendor
  ON public.favourite(user_id, vendor_id)
  WHERE vendor_id IS NOT NULL;

ALTER TABLE public.favourite ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS fav_read ON public.favourite;
DROP POLICY IF EXISTS fav_insert ON public.favourite;
DROP POLICY IF EXISTS fav_delete ON public.favourite;
DROP POLICY IF EXISTS fav_update ON public.favourite;

CREATE POLICY fav_read ON public.favourite
  FOR SELECT TO authenticated
  USING (
    user_id IN (
      SELECT id FROM public.users
      WHERE lower(email) = lower(COALESCE(auth.jwt() ->> 'email', ''))
    )
  );

CREATE POLICY fav_insert ON public.favourite
  FOR INSERT TO authenticated
  WITH CHECK (
    user_id IN (
      SELECT id FROM public.users
      WHERE lower(email) = lower(COALESCE(auth.jwt() ->> 'email', ''))
    )
  );

CREATE POLICY fav_delete ON public.favourite
  FOR DELETE TO authenticated
  USING (
    user_id IN (
      SELECT id FROM public.users
      WHERE lower(email) = lower(COALESCE(auth.jwt() ->> 'email', ''))
    )
  );
