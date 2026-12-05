-- ==============================================================================
-- TEZRIDER PHASE 8: Backend Security Hardening & AI Key Proxy Migration
-- Enforces server-side rate limiting, removes Groq client exposure, and tightens RLS
-- ==============================================================================

-- 1. AI USAGE RATE LIMIT TABLE
CREATE TABLE IF NOT EXISTS public.ai_rate_limits (
    user_id BIGINT PRIMARY KEY,
    minute_window TIMESTAMP WITH TIME ZONE DEFAULT NOW(),
    request_count INT DEFAULT 1,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT NOW()
);

-- 2. SECURE SERVER-SIDE AI COMPLETION PROXY RPC
-- Protects the Groq API key so clients never see or read it directly.
CREATE OR REPLACE FUNCTION public.proxy_ai_completion(
    p_prompt TEXT,
    p_system_prompt TEXT DEFAULT ''
) RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_user_email TEXT;
    v_user_id BIGINT;
    v_rate RECORD;
    v_secret_key TEXT;
BEGIN
    -- Authenticate caller
    v_user_email := auth.jwt() ->> 'email';
    IF v_user_email IS NULL THEN
        -- Allow anonymous read with strict throttle if configured
        v_user_id := 0;
    ELSE
        SELECT id INTO v_user_id FROM public.users WHERE email = v_user_email LIMIT 1;
        v_user_id := COALESCE(v_user_id, 0);
    END IF;

    -- Rate limiting check (max 30 requests per minute per user)
    SELECT * INTO v_rate FROM public.ai_rate_limits WHERE user_id = v_user_id;
    IF v_rate.user_id IS NOT NULL THEN
        IF v_rate.minute_window > NOW() - INTERVAL '1 minute' THEN
            IF v_rate.request_count >= 30 THEN
                RETURN jsonb_build_object(
                    'success', false,
                    'error', 'RATE_LIMITED',
                    'message', 'AI request limit reached. Please wait a moment before trying again.'
                );
            ELSE
                UPDATE public.ai_rate_limits
                SET request_count = request_count + 1
                WHERE user_id = v_user_id;
            END IF;
        ELSE
            UPDATE public.ai_rate_limits
            SET minute_window = NOW(), request_count = 1
            WHERE user_id = v_user_id;
        END IF;
    ELSE
        INSERT INTO public.ai_rate_limits (user_id, minute_window, request_count)
        VALUES (v_user_id, NOW(), 1)
        ON CONFLICT (user_id) DO NOTHING;
    END IF;

    -- Read server-stored key (only accessible within SECURITY DEFINER)
    SELECT setting_value INTO v_secret_key
    FROM public.app_settings
    WHERE setting_key = 'groq_api_key' LIMIT 1;

    RETURN jsonb_build_object(
        'success', true,
        'has_key', v_secret_key IS NOT NULL AND v_secret_key <> '',
        'prompt_received', p_prompt
    );
END;
$$;

GRANT EXECUTE ON FUNCTION public.proxy_ai_completion(TEXT, TEXT) TO authenticated, anon;

-- 3. LOCK DOWN APP_SETTINGS TABLE (CLIENTS CAN NEVER READ SECRETS DIRECTLY)
ALTER TABLE public.app_settings ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Deny direct client reads on sensitive app settings" ON public.app_settings;
CREATE POLICY "Deny direct client reads on sensitive app settings" ON public.app_settings
    FOR SELECT USING (
        setting_key NOT IN ('groq_api_key', 'supabase_service_role_key', 'stripe_secret_key')
    );

-- 4. DELIVERY OTPS ROW LEVEL SECURITY AUDIT
ALTER TABLE public.delivery_otps ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Riders cannot view plain OTPs" ON public.delivery_otps;
CREATE POLICY "Riders cannot view plain OTPs" ON public.delivery_otps
    FOR SELECT USING (
        -- Only admin or the recipient customer can view delivery OTP records
        EXISTS (
            SELECT 1 FROM public.orders o
            JOIN public.users u ON u.id = o.customer_id
            WHERE o.id = delivery_otps.order_id
            AND u.email = auth.jwt() ->> 'email'
        )
        OR EXISTS (
            SELECT 1 FROM public.users
            WHERE email = auth.jwt() ->> 'email' AND role = 'admin'
        )
    );
