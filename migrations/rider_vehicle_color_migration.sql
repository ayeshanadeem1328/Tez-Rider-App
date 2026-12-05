-- ==============================================================================
-- TEZ RIDER — RIDER VEHICLE COLOUR
-- ------------------------------------------------------------------------------
-- Adds the one missing vehicle field. Type, model and number plate already
-- live in public.riders (vehicle_type, vehicle_model, vehicle_registration,
-- added by profile_verification_migration.sql). Additive & idempotent.
--
-- Customers see these fields (never CNIC data) only for the rider assigned to
-- their own order, through get_order_tracking
-- (migrations/order_experience_migration.sql).
-- ==============================================================================

ALTER TABLE public.riders ADD COLUMN IF NOT EXISTS vehicle_color TEXT;
