-- ==============================================================================
-- TEZ RIDER — FIX: "Orders can only be completed through verified delivery
-- (photo proof + OTP)" (42501) raised even when the rider verifies with photo + OTP.
--
-- The live database has a guard trigger that blocks orders → delivered unless it
-- comes from the verified-delivery path, but verify_order_delivery_otp (the
-- verified path itself) is not recognised by it.
--
-- Fix (guard stays in place for everyone else):
--   1. verify_order_delivery_otp sets a transaction-local flag
--      tez.otp_delivery = 'on' and runs as SECURITY DEFINER.
--   2. Every guard trigger with that message lets the change through only
--      while that flag is on. Clients cannot set the flag: set_config is local
--      to the RPC's own transaction.
--
-- Run in Supabase SQL Editor (without RLS / as postgres). Safe to run again.
-- ==============================================================================

CREATE TEMP TABLE IF NOT EXISTS tez_fix_log (step TEXT, info TEXT);
TRUNCATE tez_fix_log;

-- 1. Guard triggers: allow the verified path ----------------------------------
DO $$
DECLARE
  r RECORD;
  v_def TEXT;
  v_new TEXT;
BEGIN
  FOR r IN
    SELECT p.oid, p.proname
      FROM pg_proc p
      JOIN pg_namespace n ON n.oid = p.pronamespace
      JOIN pg_language l ON l.oid = p.prolang
     WHERE n.nspname = 'public'
       AND l.lanname = 'plpgsql'
       AND p.prorettype = 'trigger'::regtype
       AND p.prosrc ILIKE '%through verified delivery%'
  LOOP
    v_def := pg_get_functiondef(r.oid);
    IF v_def ILIKE '%tez.otp_delivery%' THEN
      INSERT INTO tez_fix_log VALUES ('guard', r.proname || ' already allows the verified path');
      CONTINUE;
    END IF;
    -- insert the bypass right after the first BEGIN of the body
    v_new := regexp_replace(v_def, '\mBEGIN\M',
      E'BEGIN\n  IF current_setting(''tez.otp_delivery'', true) = ''on'' THEN\n    RETURN COALESCE(NEW, OLD);\n  END IF;', 'i');
    EXECUTE v_new;
    INSERT INTO tez_fix_log VALUES ('guard', r.proname || ' patched');
  END LOOP;

  IF NOT EXISTS (SELECT 1 FROM tez_fix_log WHERE step = 'guard') THEN
    INSERT INTO tez_fix_log VALUES ('guard', 'no trigger function with that message found (see list below)');
  END IF;
END $$;

-- 2. verify_order_delivery_otp: set the flag + run as SECURITY DEFINER ---------
DO $$
DECLARE
  r RECORD;
  v_def TEXT;
  v_new TEXT;
BEGIN
  FOR r IN
    SELECT p.oid, p.oid::regprocedure::TEXT AS sig
      FROM pg_proc p
      JOIN pg_namespace n ON n.oid = p.pronamespace
     WHERE n.nspname = 'public' AND p.proname = 'verify_order_delivery_otp'
  LOOP
    v_def := pg_get_functiondef(r.oid);
    IF v_def NOT ILIKE '%tez.otp_delivery%' THEN
      v_new := regexp_replace(v_def, '\mBEGIN\M',
        E'BEGIN\n  PERFORM set_config(''tez.otp_delivery'', ''on'', true);', 'i');
      EXECUTE v_new;
      INSERT INTO tez_fix_log VALUES ('verify', r.sig || ' sets the verified flag');
    ELSE
      INSERT INTO tez_fix_log VALUES ('verify', r.sig || ' already sets the verified flag');
    END IF;
    EXECUTE format('ALTER FUNCTION %s SECURITY DEFINER', r.sig);
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated', r.sig);
  END LOOP;
END $$;

-- 3. Result -------------------------------------------------------------------
SELECT step, info FROM tez_fix_log
UNION ALL
SELECT 'trigger on orders', t.tgname || ' → ' || p.proname
  FROM pg_trigger t
  JOIN pg_proc p ON p.oid = t.tgfoid
 WHERE t.tgrelid = 'public.orders'::regclass AND NOT t.tgisinternal
   AND p.prosrc ILIKE '%verified delivery%';
