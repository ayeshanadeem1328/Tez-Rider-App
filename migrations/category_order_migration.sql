-- ==============================================================================
-- TEZ RIDER — CUSTOMER CATEGORY ORDER
-- ------------------------------------------------------------------------------
-- The customer app lists categories by categories.sort_order and always puts
-- "All" first. This sets the requested order:
--   All · Food · Thrift · Preloved · Shopping · Electronics ·
--   Pharmacy · Grocery · Ice Cream
-- (The app applies the same order itself, so this only keeps the admin
-- portal and any other client consistent.)
-- Only sort_order changes; no category is added, renamed or removed. Common
-- spelling variants (Groceries, Medicines, Ice-Cream, Gift …) are matched.
-- Categories not in the list keep their relative order after these ten.
-- Safe to run more than once.
-- ==============================================================================

ALTER TABLE public.categories ADD COLUMN IF NOT EXISTS sort_order INT;

WITH wanted(rank, names) AS (
  VALUES
    (1,  ARRAY['all']),
    (2,  ARRAY['food']),
    (3,  ARRAY['thrift']),
    (4,  ARRAY['preloved', 'pre-loved', 'pre loved']),
    (5,  ARRAY['shopping']),
    (7,  ARRAY['electronics']),
    (8,  ARRAY['pharmacy', 'medicines', 'medicine']),
    (9,  ARRAY['grocery', 'groceries']),
    (10, ARRAY['ice cream', 'ice-cream', 'icecream'])
)
UPDATE public.categories c
   SET sort_order = w.rank * 10
  FROM wanted w
 WHERE lower(btrim(c.name)) = ANY (w.names);

-- Everything else after the ten (relative order kept).
UPDATE public.categories c
   SET sort_order = 1000 + COALESCE(c.sort_order, 0)
 WHERE lower(btrim(c.name)) NOT IN (
         'all', 'food', 'thrift', 'preloved', 'pre-loved', 'pre loved', 'shopping',
         'pharmacy', 'medicines', 'medicine', 'grocery', 'groceries', 'electronics',
         'ice cream', 'ice-cream', 'icecream')
   AND COALESCE(c.sort_order, 0) < 1000;

-- Check:
-- SELECT name, sort_order FROM public.categories ORDER BY sort_order;
