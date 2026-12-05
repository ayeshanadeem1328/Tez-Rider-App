-- ==============================================================================
-- TEZ RIDER — DRINKS ADD-ON PACK (real, vendor-owned add-ons)
-- ------------------------------------------------------------------------------
-- Until now the app showed hard-coded "Cold Drink (500ml) / Mineral Water /
-- Fresh Mint Lemonade" extras on every food item. They were not in the
-- database: the vendor could not see, price or switch them off, and orders
-- carried extras the vendor never offered. The app no longer shows them.
--
-- This migration gives every vendor that sells food a real drinks menu:
--   * Soft Drinks — Regular / 500ml / 1 Litre / 1.5 Litre
--     (Coca-Cola, Pepsi, Sprite, 7Up, Fanta, Mirinda, Mountain Dew)
--   * Mineral Water — Small (500ml) / Large (1.5L)
--   * Fresh Drinks — Fresh Lime, Fresh Lemonade, Mint Margarita
-- Each pack is attached to the vendor's food items. Vendors see it under
-- Add-ons & Suggestions, where they can change prices, add photos, switch
-- options off, detach or delete groups. Prices below are defaults.
--
-- Vendors who join later get the same pack with one tap
-- ("Add drinks menu" -> public.add_drinks_pack()).
--
-- Idempotent: a vendor that already has a group with the same name is skipped,
-- and a group is only auto-attached when it is created here, so re-running
-- never re-attaches a group the vendor removed.
-- ==============================================================================

-- Is this product a food item? (keyword categories + categories.is_food)
CREATE OR REPLACE FUNCTION public.tez_is_food_category(p_category TEXT)
RETURNS BOOLEAN
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT lower(btrim(COALESCE(p_category, ''))) IN
           ('food', 'restaurant', 'fast food', 'bakery', 'cafe', 'meal', 'meals')
      OR EXISTS (
           SELECT 1 FROM public.categories c
            WHERE lower(btrim(c.name)) = lower(btrim(COALESCE(p_category, '')))
              AND COALESCE((to_jsonb(c) ->> 'is_food')::BOOLEAN, FALSE));
$$;

-- Internal: create the pack for one vendor. Not callable by app users.
CREATE OR REPLACE FUNCTION public.tez_seed_drinks_pack(p_vendor_id BIGINT)
RETURNS INTEGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_flavours TEXT[] := ARRAY['Coca-Cola', 'Pepsi', 'Sprite', '7Up', 'Fanta', 'Mirinda', 'Mountain Dew'];
  v_pack JSONB;
  g JSONB;
  o JSONB;
  v_group BIGINT;
  v_created INTEGER := 0;
  v_priority INTEGER := 0;
BEGIN
  IF p_vendor_id IS NULL THEN RETURN 0; END IF;

  v_pack := jsonb_build_array(
    jsonb_build_object('name', 'Soft Drinks — Regular', 'description', 'Chilled regular bottle (345ml)',
      'max', 5, 'options', (SELECT jsonb_agg(jsonb_build_object('name', f || ' Regular', 'price', 100)) FROM unnest(v_flavours) f)),
    jsonb_build_object('name', 'Soft Drinks — 500ml', 'description', 'Chilled 500ml bottle',
      'max', 5, 'options', (SELECT jsonb_agg(jsonb_build_object('name', f || ' 500ml', 'price', 130)) FROM unnest(v_flavours) f)),
    jsonb_build_object('name', 'Soft Drinks — 1 Litre', 'description', 'Chilled 1 litre bottle',
      'max', 5, 'options', (SELECT jsonb_agg(jsonb_build_object('name', f || ' 1 Litre', 'price', 200)) FROM unnest(v_flavours) f)),
    jsonb_build_object('name', 'Soft Drinks — 1.5 Litre', 'description', 'Chilled 1.5 litre bottle — great for sharing',
      'max', 5, 'options', (SELECT jsonb_agg(jsonb_build_object('name', f || ' 1.5 Litre', 'price', 260)) FROM unnest(v_flavours) f)),
    jsonb_build_object('name', 'Mineral Water', 'description', 'Sealed mineral water',
      'max', 5, 'options', jsonb_build_array(
        jsonb_build_object('name', 'Mineral Water Small (500ml)', 'price', 60),
        jsonb_build_object('name', 'Mineral Water Large (1.5L)', 'price', 120))),
    jsonb_build_object('name', 'Fresh Drinks', 'description', 'Freshly made',
      'max', 3, 'options', jsonb_build_array(
        jsonb_build_object('name', 'Fresh Lime', 'price', 150),
        jsonb_build_object('name', 'Fresh Lemonade', 'price', 150),
        jsonb_build_object('name', 'Mint Margarita', 'price', 250)))
  );

  FOR g IN SELECT * FROM jsonb_array_elements(v_pack) LOOP
    v_priority := v_priority + 1;
    v_group := NULL;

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

    -- Attach the new group to the vendor's food items, after their own groups.
    INSERT INTO public.product_addon_groups (product_id, group_id, priority)
    SELECT p.id, v_group, 100 + v_priority
      FROM public.products p
     WHERE p.vendor_id = p_vendor_id
       AND public.tez_is_food_category(p.category)
    ON CONFLICT (product_id, group_id) DO NOTHING;
  END LOOP;

  RETURN v_created;
END;
$$;

REVOKE ALL ON FUNCTION public.tez_seed_drinks_pack(BIGINT) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.tez_is_food_category(TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.tez_is_food_category(TEXT) TO authenticated;

-- App entry point: the signed-in vendor adds the pack to their own store.
CREATE OR REPLACE FUNCTION public.add_drinks_pack()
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
    RAISE EXCEPTION 'Only a vendor account can add the drinks menu.';
  END IF;
  RETURN public.tez_seed_drinks_pack(v_vendor);
END;
$$;

REVOKE ALL ON FUNCTION public.add_drinks_pack() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.add_drinks_pack() TO authenticated;

-- One-off: give every vendor that already sells food the drinks menu.
DO $$
DECLARE
  r RECORD;
BEGIN
  FOR r IN
    SELECT DISTINCT p.vendor_id
      FROM public.products p
     WHERE p.vendor_id IS NOT NULL
       AND public.tez_is_food_category(p.category)
  LOOP
    PERFORM public.tez_seed_drinks_pack(r.vendor_id);
  END LOOP;
END;
$$;
