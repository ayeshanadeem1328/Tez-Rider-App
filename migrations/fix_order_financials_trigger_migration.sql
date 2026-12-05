-- ==============================================================================
-- TEZ RIDER — FIX: "tuple to be updated was already modified by an operation
--                   triggered by the current command" (SQLSTATE 27000)
-- ------------------------------------------------------------------------------
-- Cause: sync_order_financials() (commission_fees_stats_migration.sql) runs
-- BEFORE every UPDATE on public.orders and, for accepted / on_the_way /
-- delivered / cancelled orders, also ran "UPDATE public.vendor_orders …" from
-- inside that BEFORE trigger. That cascade can touch the same orders row the
-- outer statement is updating, which PostgreSQL rejects (it even hints:
-- "use an AFTER trigger instead of a BEFORE trigger").
--
-- Fix (same business rules, nothing removed):
--   * sync_order_financials stays a BEFORE trigger but only sets the order's
--     own money fields (commission, rider earning, service fee, payment
--     status) — identical calculations.
--   * the vendor_orders status sync moves to a new AFTER trigger and runs only
--     when order_status really changed (it used to re-run on every update).
--
-- Run this FIRST, then re-run the migration that failed (they are all safe to
-- run more than once). Safe to run more than once itself.
-- ==============================================================================

-- 1. Money fields only (BEFORE INSERT OR UPDATE, unchanged calculations)
CREATE OR REPLACE FUNCTION public.sync_order_financials()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_cfg JSONB := public.get_platform_fee_config();
  v_company_pct NUMERIC := COALESCE((v_cfg ->> 'company_commission_percent')::NUMERIC, 10);
  v_rider_pct   NUMERIC := COALESCE((v_cfg ->> 'rider_share_percent')::NUMERIC, 90);
  v_fee_mode    TEXT    := COALESCE(v_cfg ->> 'submission_fee_mode', 'percentage');
  v_fee_val     NUMERIC := COALESCE((v_cfg ->> 'submission_fee_value')::NUMERIC, 0);
  v_delivery    NUMERIC := 0;
  v_status      TEXT    := lower(COALESCE(NEW.order_status, 'placed'));
  v_pay         TEXT    := lower(COALESCE(NEW.payment_status, 'pending'));
  v_sub         NUMERIC := 0;
  v_calc_fee    NUMERIC := 0;
BEGIN
  v_delivery := COALESCE(NULLIF(NEW.fare, 0), NULLIF(NEW.delivery_fee, 0), 0);
  IF COALESCE(NEW.delivery_fee, 0) = 0 AND v_delivery > 0 THEN
    NEW.delivery_fee := v_delivery;
  END IF;
  IF COALESCE(NEW.fare, 0) = 0 AND v_delivery > 0 THEN
    NEW.fare := v_delivery;
  END IF;

  IF TG_OP = 'INSERT' THEN
    v_sub := GREATEST(COALESCE(NEW.subtotal_amount, 0), 0);
    IF v_sub > 0 AND COALESCE(NEW.submission_fee, 0) = 0 AND v_fee_val > 0 THEN
      IF v_fee_mode = 'fixed' THEN
        v_calc_fee := ROUND(v_fee_val, 2);
      ELSE
        v_calc_fee := ROUND((v_sub * v_fee_val / 100.0), 2);
      END IF;
      NEW.submission_fee := v_calc_fee;
      NEW.submission_fee_type := v_fee_mode;
      NEW.submission_fee_rate := v_fee_val;
    END IF;
    IF COALESCE(NEW.commission_rate_company, 0) = 0 AND COALESCE(NEW.commission_rate_rider, 0) = 0 THEN
      NEW.commission_rate_company := v_company_pct;
      NEW.commission_rate_rider := v_rider_pct;
    END IF;
  END IF;

  IF v_status IN ('cancelled', 'refunded', 'failed', 'payment_failed')
     OR v_pay IN ('failed', 'refunded') THEN
    NEW.company_commission := 0;
    NEW.rider_earning := 0;
    NEW.commission_calculated_at := NULL;
    IF v_status = 'refunded' OR v_pay = 'refunded' THEN
      NEW.commission_status := 'refunded';
      NEW.payment_status := 'refunded';
    ELSIF v_status IN ('failed', 'payment_failed') OR v_pay = 'failed' THEN
      NEW.commission_status := 'failed';
      NEW.payment_status := 'failed';
    ELSE
      NEW.commission_status := 'voided';
    END IF;
    RETURN NEW;
  END IF;

  IF v_status = 'delivered' THEN
    IF COALESCE(NEW.commission_status, 'pending') <> 'calculated'
       OR NEW.commission_calculated_at IS NULL THEN
      NEW.commission_rate_company := v_company_pct;
      NEW.commission_rate_rider := v_rider_pct;
      NEW.company_commission := ROUND((v_delivery * v_company_pct / 100.0), 2);
      NEW.rider_earning := ROUND((v_delivery - NEW.company_commission), 2);
      NEW.commission_status := 'calculated';
      NEW.commission_calculated_at := NOW();
    END IF;
    IF v_pay = 'pending' THEN
      NEW.payment_status := 'paid';
    END IF;
  ELSE
    IF COALESCE(NEW.commission_status, '') NOT IN ('pending', 'calculated') THEN
      NEW.commission_status := 'pending';
    END IF;
  END IF;

  -- (vendor_orders status sync moved to trg_z_sync_vendor_orders_status)
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_sync_order_financials ON public.orders;
CREATE TRIGGER trg_sync_order_financials
  BEFORE INSERT OR UPDATE ON public.orders
  FOR EACH ROW
  EXECUTE FUNCTION public.sync_order_financials();

-- 2. Store-order status sync, AFTER the order row is saved
CREATE OR REPLACE FUNCTION public.tez_sync_vendor_orders_status()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_status TEXT := lower(COALESCE(NEW.order_status, 'placed'));
BEGIN
  IF v_status IS NOT DISTINCT FROM lower(COALESCE(OLD.order_status, 'placed')) THEN
    RETURN NULL; -- only when the order status really changed
  END IF;
  IF v_status IN ('accepted', 'on_the_way', 'delivered', 'cancelled') THEN
    BEGIN
      UPDATE public.vendor_orders
         SET status = v_status
       WHERE order_id = NEW.id
         AND lower(COALESCE(status, '')) NOT IN ('delivered', 'cancelled', 'prescription_rejected')
         AND lower(COALESCE(status, '')) <> v_status;
    EXCEPTION WHEN undefined_table THEN NULL;
    END;
  END IF;
  RETURN NULL;
END;
$$;
REVOKE ALL ON FUNCTION public.tez_sync_vendor_orders_status() FROM PUBLIC;

DROP TRIGGER IF EXISTS trg_z_sync_vendor_orders_status ON public.orders;
CREATE TRIGGER trg_z_sync_vendor_orders_status
  AFTER UPDATE OF order_status ON public.orders
  FOR EACH ROW
  EXECUTE FUNCTION public.tez_sync_vendor_orders_status();
