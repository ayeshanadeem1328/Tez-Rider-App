-- Removes the "Gifts" category everywhere it is listed (customer home,
-- search, vendor product form, AI assistant all read public.categories).
-- Products / vendors are NOT deleted: anything still tagged "Gifts" keeps
-- its data. The SELECTs at the bottom show those rows so you can re-tag them.
-- Safe to run more than once.

DELETE FROM public.categories
 WHERE lower(btrim(name)) IN ('gift', 'gifts');

-- Optional check: anything still tagged Gifts.
-- SELECT id, name, category FROM public.products WHERE lower(btrim(category)) IN ('gift', 'gifts');
-- SELECT id, store_name, category FROM public.vendors WHERE lower(btrim(category)) IN ('gift', 'gifts');
