-- ==============================================================================
-- TEZ RIDER — FOOD FLAG ON SHOP CATEGORIES
-- ------------------------------------------------------------------------------
-- Food-only store collections ("Main Menu", "Express Picks", "Chef's Specials")
-- are shown only for categories marked is_food = TRUE. New categories default to
-- FALSE, so Fashion, Electronics, Pharmacy, Mart, Gifts, Flowers, Ice Cream …
-- never inherit food labels. An admin can opt a category in later with:
--   UPDATE public.categories SET is_food = TRUE WHERE name = '<Category>';
-- Additive & idempotent; no rows are removed.
-- ==============================================================================

ALTER TABLE public.categories
  ADD COLUMN IF NOT EXISTS is_food BOOLEAN NOT NULL DEFAULT FALSE;

-- The existing Food category is the only food category today.
UPDATE public.categories
   SET is_food = TRUE
 WHERE lower(btrim(name)) = 'food'
   AND is_food = FALSE;
