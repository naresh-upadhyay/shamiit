-- ============================================================================
-- Migration 023: Fix Master OpenAPI valid-payload & DELETE scan bugs
--   1. Create missing sequence public.seq_comm_batch_code
--   2. Create missing table public.sms_gateway_device_heartbeats (+ RLS)
--   3. Fix fn_platform_check_institute_entitlement (%ROWTYPE v_plan/v_sub guard)
--   4. Drop legacy 12-arg sp_manage_member_capacity overload
--   5. Grant postgres & service_role privileges on new objects
-- ============================================================================

CREATE SEQUENCE IF NOT EXISTS public.seq_comm_batch_code START 1001;

CREATE TABLE IF NOT EXISTS public.sms_gateway_device_heartbeats (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    device_pk uuid NOT NULL REFERENCES public.sms_gateway_devices(id) ON DELETE CASCADE,
    institute_id uuid NOT NULL REFERENCES public.institutes(id) ON DELETE CASCADE,
    is_online boolean NOT NULL DEFAULT true,
    battery_level integer DEFAULT 100,
    is_charging boolean NOT NULL DEFAULT false,
    battery_optimization_disabled boolean NOT NULL DEFAULT false,
    network_type character varying(60) DEFAULT 'UNKNOWN'::character varying,
    queue_size integer NOT NULL DEFAULT 0,
    uptime_seconds bigint NOT NULL DEFAULT 0,
    active_sim_slot integer,
    active_subscription_id integer,
    api_latency_ms integer,
    ip_address character varying(100),
    heartbeat_timestamp timestamp with time zone NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_sms_heartbeats_device_ts
    ON public.sms_gateway_device_heartbeats (device_pk, heartbeat_timestamp DESC);

ALTER TABLE public.sms_gateway_device_heartbeats ENABLE ROW LEVEL SECURITY;

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN
        DROP POLICY IF EXISTS sr_full_sms_gateway_device_heartbeats ON public.sms_gateway_device_heartbeats;
        CREATE POLICY sr_full_sms_gateway_device_heartbeats
            ON public.sms_gateway_device_heartbeats
            TO service_role
            USING (true) WITH CHECK (true);
    END IF;
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
        DROP POLICY IF EXISTS tenant_read_sms_gateway_device_heartbeats ON public.sms_gateway_device_heartbeats;
        CREATE POLICY tenant_read_sms_gateway_device_heartbeats
            ON public.sms_gateway_device_heartbeats
            FOR SELECT TO authenticated
            USING (institute_id = get_user_institute_id());
    END IF;
END $$;

CREATE OR REPLACE FUNCTION public.fn_platform_check_institute_entitlement(
    p_institute_id uuid,
    p_feature_key text DEFAULT NULL::text
)
 RETURNS jsonb
 LANGUAGE plpgsql
AS $function$
DECLARE
    v_institute public.institutes%ROWTYPE;
    v_sub public.institute_subscriptions%ROWTYPE;
    v_plan public.subscription_plans%ROWTYPE;
    v_effective_status TEXT;
    v_in_grace BOOLEAN := FALSE;
    v_students_count INT := 0;
    v_teachers_count INT := 0;
    v_users_count INT := 0;
    v_storage_mb NUMERIC := 0;
    v_features JSONB := '{}'::jsonb;
    v_requested JSONB := NULL;
BEGIN
    SELECT * INTO v_institute FROM public.institutes WHERE id = p_institute_id AND deleted_at IS NULL;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('allowed', FALSE, 'reason', 'Institute not found');
    END IF;

    SELECT * INTO v_sub FROM public.institute_subscriptions WHERE institute_id = p_institute_id;
    IF v_sub.plan_id IS NOT NULL THEN
        SELECT * INTO v_plan FROM public.subscription_plans WHERE id = v_sub.plan_id;
    ELSIF NULLIF(TRIM(COALESCE(v_institute.subscription_tier, '')), '') IS NOT NULL THEN
        SELECT * INTO v_plan
        FROM public.subscription_plans
        WHERE LOWER(code) = LOWER(TRIM(v_institute.subscription_tier))
        LIMIT 1;
    END IF;

    v_effective_status := LOWER(COALESCE(v_sub.status, v_institute.subscription_status, 'active'));

    IF v_effective_status = 'trial' AND v_sub.trial_ends_at IS NOT NULL AND v_sub.trial_ends_at < NOW() THEN
        IF v_sub.grace_period_ends_at IS NOT NULL AND v_sub.grace_period_ends_at >= NOW() THEN
            v_effective_status := 'grace_period';
            v_in_grace := TRUE;
        ELSE
            v_effective_status := 'expired';
        END IF;
    ELSIF v_effective_status = 'active' AND v_sub.current_period_end IS NOT NULL AND v_sub.current_period_end < NOW() THEN
        IF v_sub.grace_period_ends_at IS NOT NULL AND v_sub.grace_period_ends_at >= NOW() THEN
            v_effective_status := 'grace_period';
            v_in_grace := TRUE;
        ELSIF NOW() <= v_sub.current_period_end + make_interval(days => COALESCE(v_sub.grace_period_days, 7)) THEN
            v_effective_status := 'grace_period';
            v_in_grace := TRUE;
        ELSE
            v_effective_status := 'expired';
        END IF;
    ELSIF v_effective_status = 'grace_period' THEN
        v_in_grace := TRUE;
    END IF;

    SELECT
        COUNT(*) FILTER (WHERE LOWER(role) = 'student'),
        COUNT(*) FILTER (WHERE LOWER(role) = 'teacher'),
        COUNT(*)
    INTO v_students_count, v_teachers_count, v_users_count
    FROM public.profiles p
    WHERE p.institute_id = p_institute_id
      AND NOT EXISTS (SELECT 1 FROM public.platform_users pu WHERE pu.id = p.id);

    SELECT COALESCE(file_storage_mb + db_size_mb, 0) INTO v_storage_mb
    FROM public.institute_storage_usage WHERE institute_id = p_institute_id;

    SELECT COALESCE(jsonb_object_agg(
        sf.feature_key,
        jsonb_build_object(
            'enabled', COALESCE(sfo.is_enabled, spf.is_enabled, (v_sub.plan_id IS NULL AND v_plan.id IS NULL)),
            'limit', COALESCE(
                sfo.limit_override,
                spf.limit_value,
                CASE sf.feature_key
                    WHEN 'limit.max_students' THEN COALESCE(v_plan.max_students, v_institute.max_students)
                    WHEN 'limit.max_teachers' THEN v_plan.max_teachers
                    WHEN 'limit.max_users' THEN v_plan.max_users
                    WHEN 'limit.max_storage_mb' THEN v_plan.max_storage_mb
                    ELSE NULL
                END,
                sf.default_limit
            )
        )
    ), '{}'::jsonb)
    INTO v_features
    FROM public.subscription_features sf
    LEFT JOIN public.subscription_plan_features spf
        ON spf.plan_id = COALESCE(v_sub.plan_id, v_plan.id)
       AND spf.feature_key = sf.feature_key
    LEFT JOIN public.institute_feature_overrides sfo
        ON sfo.institute_id = p_institute_id
       AND sfo.feature_key = sf.feature_key
       AND (sfo.expires_at IS NULL OR sfo.expires_at > NOW());

    IF p_feature_key IS NOT NULL THEN
        v_requested := v_features -> p_feature_key;
    END IF;

    RETURN jsonb_build_object(
        'allowed', (v_effective_status IN ('active', 'trial', 'grace_period')),
        'status', v_effective_status,
        'in_grace_period', v_in_grace,
        'plan_code', COALESCE(v_sub.plan_code, v_plan.code, v_institute.subscription_tier, 'premium'),
        'usage', jsonb_build_object(
            'students', v_students_count,
            'teachers', v_teachers_count,
            'users', v_users_count,
            'storage_mb', ROUND(COALESCE(v_storage_mb, 0), 2)
        ),
        'features', v_features,
        'requested_feature', v_requested
    );
END;
$function$;

DROP FUNCTION IF EXISTS public.sp_manage_member_capacity(
    uuid, uuid, uuid, character varying, character varying,
    numeric, numeric, integer, numeric, text, text, character varying
);

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'postgres') THEN
        BEGIN
            EXECUTE 'GRANT USAGE, SELECT, UPDATE ON SEQUENCE public.seq_comm_batch_code TO postgres';
            EXECUTE 'GRANT ALL PRIVILEGES ON TABLE public.sms_gateway_device_heartbeats TO postgres';
        EXCEPTION WHEN insufficient_privilege THEN NULL;
        END;
    END IF;
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN
        BEGIN
            EXECUTE 'GRANT USAGE, SELECT, UPDATE ON SEQUENCE public.seq_comm_batch_code TO service_role';
            EXECUTE 'GRANT ALL PRIVILEGES ON TABLE public.sms_gateway_device_heartbeats TO service_role';
        EXCEPTION WHEN insufficient_privilege THEN NULL;
        END;
    END IF;
END $$;
