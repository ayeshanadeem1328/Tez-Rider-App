-- ==============================================================================
-- TEZRIDER MASTER V2 DATABASE ROLLBACK SCRIPT
-- Safe rollback procedures. (Note: Production data preservation is recommended;
-- drop only if full reset of v2 features is desired).
-- ==============================================================================

-- 1. ROLLBACK AI RATE LIMITS & SECURITY
DROP TABLE IF EXISTS public.ai_rate_limits CASCADE;

-- 2. ROLLBACK ADMIN AUDIT LOGS
DROP TABLE IF EXISTS public.admin_audit_logs CASCADE;

-- 3. ROLLBACK DELIVERY PROOF & OTPS
DROP TABLE IF EXISTS public.delivery_proof CASCADE;
DROP TABLE IF EXISTS public.delivery_otps CASCADE;

-- 4. ROLLBACK ADDONS & MEAL SUGGESTIONS
DROP TABLE IF EXISTS public.product_suggested_items CASCADE;
DROP TABLE IF EXISTS public.product_addon_groups CASCADE;
DROP TABLE IF EXISTS public.addon_options CASCADE;
DROP TABLE IF EXISTS public.addon_groups CASCADE;

-- NOTE: Added columns on public.orders, public.users, and public.products
-- are backwards-compatible (nullable / defaulted). Dropping them is optional
-- and generally discouraged in live environments to prevent data loss.
