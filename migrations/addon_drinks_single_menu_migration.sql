-- ==============================================================================
-- TEZ RIDER — ONE SIMPLE DRINKS MENU
-- ------------------------------------------------------------------------------
-- Replaces the 6-group drinks pack with ONE group, "Soft Drinks (345ml)",
-- holding exactly four drinks (pictures are bundled in the app):
--   Coca-Cola 345ml, Mirinda 345ml, 7Up 345ml — PKR 100
--   Mineral Water Regular                     — PKR 60
-- Removed: Pepsi, Sprite, Fanta, Mountain Dew, Soft Drinks 500ml / 1 Litre /
--          1.5 Litre, Fresh Drinks, the separate Mineral Water group.
--
-- Past orders are not affected (they keep their own copy of the add-ons).
-- Only the ready-made pack groups are changed; groups a vendor created with
-- other names are left alone.
--
-- Run AFTER addon_drinks_pack_migration.sql. Safe to run again.
-- ==============================================================================

-- 1. Existing vendors -------------------------------------------------------------
DO $$
DECLARE
  r RECORD;
  v_group BIGINT;
BEGIN
  FOR r IN
    SELECT DISTINCT vendor_id FROM public.addon_groups
     WHERE lower(btrim(name)) IN ('soft drinks — regular', 'soft drinks (345ml)', 'soft drinks — 500ml',
                                  'soft drinks — 1 litre', 'soft drinks — 1.5 litre', 'fresh drinks', 'mineral water')
  LOOP
    -- The one group we keep: the old "Regular" group (renamed) or the new one.
    SELECT id INTO v_group FROM public.addon_groups
     WHERE vendor_id = r.vendor_id
       AND lower(btrim(name)) IN ('soft drinks (345ml)', 'soft drinks — regular')
     ORDER BY CASE WHEN lower(btrim(name)) = 'soft drinks (345ml)' THEN 0 ELSE 1 END, id
     LIMIT 1;

    IF v_group IS NULL THEN
      INSERT INTO public.addon_groups
        (vendor_id, name, description, is_required, min_selections, max_selections, is_active)
      VALUES (r.vendor_id, 'Soft Drinks (345ml)', 'Chilled 345ml bottle', FALSE, 0, 5, TRUE)
      RETURNING id INTO v_group;

      -- Same food items the old drinks were attached to.
      INSERT INTO public.product_addon_groups (product_id, group_id, priority)
      SELECT DISTINCT pag.product_id, v_group, 101
        FROM public.product_addon_groups pag
        JOIN public.addon_groups ag ON ag.id = pag.group_id
       WHERE ag.vendor_id = r.vendor_id
         AND lower(btrim(ag.name)) IN ('soft drinks — 500ml', 'soft drinks — 1 litre',
                                       'soft drinks — 1.5 litre', 'fresh drinks', 'mineral water')
      ON CONFLICT (product_id, group_id) DO NOTHING;
    ELSE
      UPDATE public.addon_groups
         SET name = 'Soft Drinks (345ml)', description = 'Chilled 345ml bottle', is_active = TRUE
       WHERE id = v_group;
    END IF;

    -- Exactly four drinks, in this order (anything else in the group is removed):
    -- Coca-Cola, Mirinda, 7Up — PKR 100; Mineral Water Regular — PKR 60.
    DELETE FROM public.addon_options WHERE group_id = v_group;
    INSERT INTO public.addon_options (group_id, name, price, is_available, image_url)
    VALUES (v_group, 'Coca-Cola 345ml', 100, TRUE, NULL),
           (v_group, 'Mirinda 345ml', 100, TRUE, NULL),
           (v_group, '7Up 345ml', 100, TRUE, NULL),
           (v_group, 'Mineral Water Regular', 60, TRUE, NULL);

    -- Remove the other pack groups (their options and product links go with them).
    DELETE FROM public.addon_groups
     WHERE vendor_id = r.vendor_id
       AND id <> v_group
       AND lower(btrim(name)) IN ('soft drinks — regular', 'soft drinks — 500ml', 'soft drinks — 1 litre',
                                  'soft drinks — 1.5 litre', 'fresh drinks', 'mineral water');
  END LOOP;
END;
$$;

-- 2. New vendors ("Add drinks menu" button) get the same single group -------------
CREATE OR REPLACE FUNCTION public.tez_seed_drinks_pack(p_vendor_id BIGINT)
RETURNS INTEGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_group BIGINT;
BEGIN
  IF p_vendor_id IS NULL THEN RETURN 0; END IF;

  -- Vendor already has the drinks group: leave it exactly as they set it up.
  PERFORM 1 FROM public.addon_groups
    WHERE vendor_id = p_vendor_id
      AND lower(btrim(name)) IN ('soft drinks (345ml)', 'soft drinks — regular');
  IF FOUND THEN RETURN 0; END IF;

  INSERT INTO public.addon_groups
    (vendor_id, name, description, is_required, min_selections, max_selections, is_active)
  VALUES (p_vendor_id, 'Soft Drinks (345ml)', 'Chilled 345ml bottle', FALSE, 0, 5, TRUE)
  RETURNING id INTO v_group;

  INSERT INTO public.addon_options (group_id, name, price, is_available, image_url)
  VALUES (v_group, 'Coca-Cola 345ml', 100, TRUE, NULL),
         (v_group, 'Mirinda 345ml', 100, TRUE, NULL),
         (v_group, '7Up 345ml', 100, TRUE, NULL),
         (v_group, 'Mineral Water Regular', 60, TRUE, NULL);

  -- Attach to the vendor's food items, after their own groups.
  INSERT INTO public.product_addon_groups (product_id, group_id, priority)
  SELECT p.id, v_group, 101
    FROM public.products p
   WHERE p.vendor_id = p_vendor_id
     AND public.tez_is_food_category(p.category)
  ON CONFLICT (product_id, group_id) DO NOTHING;

  RETURN 1;
END;
$$;

REVOKE ALL ON FUNCTION public.tez_seed_drinks_pack(BIGINT) FROM PUBLIC, anon, authenticated;
