-- ==============================================================================
-- TEZ RIDER — SAUCES & RAITA ADD-ONS, PAIRED WITH THE RIGHT ITEMS
-- ------------------------------------------------------------------------------
-- Real, vendor-owned add-on groups (vendor can change prices, switch items
-- off, detach or delete, under Add-ons & Suggestions):
--   * "Sauces"  — White Sauce          → attached ONLY to fries items
--   * "Raita"   — Raita                → attached ONLY to biryani items
--   * Drinks (addon_drinks_pack_migration.sql) stay on food items.
--
-- New products are paired automatically when the vendor adds them:
--   fries → Sauces, biryani → Raita, any food item → the vendor's drinks.
--
-- Run AFTER addon_drinks_pack_migration.sql. Idempotent: a vendor that
-- already has a group with the same name is skipped; existing links are kept.
-- Default prices (PKR): White Sauce 60, Raita 80. (Ketchup was removed.)
-- Pictures for White Sauce and Raita are bundled in the app.
-- ==============================================================================

-- Which side pack belongs to this product? 'fries' | 'biryani' | NULL
CREATE OR REPLACE FUNCTION public.tez_side_pairing(p_name TEXT)
RETURNS TEXT
LANGUAGE sql IMMUTABLE
AS $$
  SELECT CASE
    WHEN lower(COALESCE(p_name, '')) ~ '\mfries\M' THEN 'fries'
    WHEN lower(COALESCE(p_name, '')) ~ '\m(biryani|biriyani|briyani|biryaani)\M' THEN 'biryani'
    ELSE NULL END
$$;

-- Internal: create Sauces + Raita for one vendor and attach them.
CREATE OR REPLACE FUNCTION public.tez_seed_sides_pack(p_vendor_id BIGINT)
RETURNS INTEGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_pack JSONB;
  g JSONB;
  o JSONB;
  v_group BIGINT;
  v_created INTEGER := 0;
BEGIN
  IF p_vendor_id IS NULL THEN RETURN 0; END IF;

  v_pack := jsonb_build_array(
    jsonb_build_object('name', 'Sauces', 'description', 'Dips for your fries', 'max', 2, 'pair', 'fries',
      'priority', 10,
      'options', jsonb_build_array(
        jsonb_build_object('name', 'White Sauce', 'price', 60))),
    jsonb_build_object('name', 'Raita', 'description', 'Fresh raita with your biryani', 'max', 2, 'pair', 'biryani',
      'priority', 10,
      'options', jsonb_build_array(
        jsonb_build_object('name', 'Raita', 'price', 80)))
  );

  FOR g IN SELECT * FROM jsonb_array_elements(v_pack) LOOP
    -- Only for vendors that actually sell the matching item.
    PERFORM 1 FROM public.products p
      WHERE p.vendor_id = p_vendor_id AND public.tez_side_pairing(p.name) = g ->> 'pair';
    IF NOT FOUND THEN CONTINUE; END IF;

    -- Vendor already has this group: leave it exactly as they set it up.
    PERFORM 1 FROM public.addon_groups
      WHERE vendor_id = p_vendor_id AND lower(btrim(name)) = lower(g ->> 'name');
    IF FOUND THEN CONTINUE; END IF;

    INSERT INTO public.addon_groups
      (vendor_id, name, description, is_required, min_selections, max_selections, is_active)
    VALUES
      (p_vendor_id, g ->> 'name', g ->> 'description', FALSE, 0, (g ->> 'max')::INT, TRUE)
    RETURNING id INTO v_group;
    v_created := v_created + 1;

    FOR o IN SELECT * FROM jsonb_array_elements(g -> 'options') LOOP
      INSERT INTO public.addon_options (group_id, name, price, is_available, image_url)
      VALUES (v_group, o ->> 'name', (o ->> 'price')::NUMERIC, TRUE, NULL);
    END LOOP;

    -- Sides come before the drinks (drinks use priority 100+).
    INSERT INTO public.product_addon_groups (product_id, group_id, priority)
    SELECT p.id, v_group, (g ->> 'priority')::INT
      FROM public.products p
     WHERE p.vendor_id = p_vendor_id
       AND public.tez_side_pairing(p.name) = g ->> 'pair'
    ON CONFLICT (product_id, group_id) DO NOTHING;
  END LOOP;

  RETURN v_created;
END;
$$;

REVOKE ALL ON FUNCTION public.tez_seed_sides_pack(BIGINT) FROM PUBLIC, anon, authenticated;

-- App entry point: the signed-in vendor adds Sauces / Raita to their store.
CREATE OR REPLACE FUNCTION public.add_sides_pack()
RETURNS INTEGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_vendor BIGINT;
BEGIN
  SELECT u.id INTO v_vendor
    FROM public.users u
   WHERE u.id IN (SELECT public.tez_app_user_ids())
     AND u.role = 'vendor'
   ORDER BY u.id
   LIMIT 1;
  IF v_vendor IS NULL THEN
    RAISE EXCEPTION 'Only a vendor account can add sauces and raita.';
  END IF;
  RETURN public.tez_seed_sides_pack(v_vendor);
END;
$$;

REVOKE ALL ON FUNCTION public.add_sides_pack() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.add_sides_pack() TO authenticated;

-- New product → pair it with the vendor's existing groups automatically.
-- Never blocks saving the product.
CREATE OR REPLACE FUNCTION public.tez_auto_pair_addons()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_pair TEXT;
BEGIN
  BEGIN
    IF NEW.vendor_id IS NULL THEN RETURN NULL; END IF;
    v_pair := public.tez_side_pairing(NEW.name);

    IF v_pair = 'fries' THEN
      INSERT INTO public.product_addon_groups (product_id, group_id, priority)
      SELECT NEW.id, ag.id, 10 FROM public.addon_groups ag
       WHERE ag.vendor_id = NEW.vendor_id AND lower(btrim(ag.name)) = 'sauces'
      ON CONFLICT (product_id, group_id) DO NOTHING;
    ELSIF v_pair = 'biryani' THEN
      INSERT INTO public.product_addon_groups (product_id, group_id, priority)
      SELECT NEW.id, ag.id, 10 FROM public.addon_groups ag
       WHERE ag.vendor_id = NEW.vendor_id AND lower(btrim(ag.name)) = 'raita'
      ON CONFLICT (product_id, group_id) DO NOTHING;
    END IF;

    IF public.tez_is_food_category(NEW.category) THEN
      INSERT INTO public.product_addon_groups (product_id, group_id, priority)
      SELECT NEW.id, ag.id, 100 + row_number() OVER (ORDER BY ag.id)
        FROM public.addon_groups ag
       WHERE ag.vendor_id = NEW.vendor_id
         AND lower(ag.name) LIKE 'soft drinks%'
      ON CONFLICT (product_id, group_id) DO NOTHING;
    END IF;
  EXCEPTION WHEN OTHERS THEN
    NULL; -- pairing is a convenience; the product is always saved
  END;
  RETURN NULL;
END;
$$;

DROP TRIGGER IF EXISTS trg_z_products_auto_pair_addons ON public.products;
CREATE TRIGGER trg_z_products_auto_pair_addons
  AFTER INSERT ON public.products
  FOR EACH ROW EXECUTE FUNCTION public.tez_auto_pair_addons();

-- One-off: every vendor that sells fries / biryani gets Sauces / Raita.
DO $$
DECLARE
  r RECORD;
BEGIN
  FOR r IN
    SELECT DISTINCT p.vendor_id
      FROM public.products p
     WHERE p.vendor_id IS NOT NULL
       AND public.tez_side_pairing(p.name) IS NOT NULL
  LOOP
    PERFORM public.tez_seed_sides_pack(r.vendor_id);
  END LOOP;
END;
$$;

-- If an older version of this file already created "Sauces" with Ketchup /
-- Mayo: remove Ketchup and rename Mayo to White Sauce.
DELETE FROM public.addon_options o
 USING public.addon_groups g
 WHERE o.group_id = g.id AND lower(btrim(g.name)) = 'sauces' AND lower(btrim(o.name)) = 'ketchup';
UPDATE public.addon_options o
   SET name = 'White Sauce'
  FROM public.addon_groups g
 WHERE o.group_id = g.id AND lower(btrim(g.name)) = 'sauces' AND lower(btrim(o.name)) = 'mayo';
