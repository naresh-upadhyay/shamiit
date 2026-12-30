-- Migration 124: Fix fn_platform_list_subscriptions_v2 price_per_month regression & add document_requests targeting
BEGIN;

CREATE OR REPLACE FUNCTION public.fn_platform_list_subscriptions_v2(
    p_search TEXT DEFAULT NULL,
    p_status TEXT DEFAULT NULL,
    p_plan_code TEXT DEFAULT NULL,
    p_cycle TEXT DEFAULT NULL,
    p_sort_by TEXT DEFAULT 'current_period_end',
    p_sort_dir TEXT DEFAULT 'ASC'
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_sb TEXT := COALESCE(NULLIF(LOWER(TRIM(COALESCE(p_sort_by, ''))), ''), 'current_period_end');
    v_sd TEXT := CASE WHEN UPPER(TRIM(COALESCE(p_sort_dir, 'ASC'))) = 'DESC' THEN 'DESC' ELSE 'ASC' END;
    v_arr NUMERIC := 0;
    v_active_cnt INT := 0;
    v_trial_cnt INT := 0;
    v_grace_cnt INT := 0;
    v_expiring_7d INT := 0;
    v_total_subs INT := 0;
    v_plan_bundle JSONB;
BEGIN
    v_plan_bundle := public.fn_platform_list_plans(TRUE);

    SELECT
        COUNT(*),
        COUNT(*) FILTER (WHERE LOWER(ss.status) = 'active'),
        COUNT(*) FILTER (WHERE LOWER(ss.status) = 'trial'),
        COUNT(*) FILTER (WHERE LOWER(ss.status) = 'grace_period'),
        COUNT(*) FILTER (WHERE LOWER(ss.status) = 'trial' AND ss.trial_ends_at IS NOT NULL AND ss.trial_ends_at <= NOW() + INTERVAL '7 days'),
        COALESCE(ROUND(SUM(
            CASE
                WHEN LOWER(ss.status) = 'active'
                    THEN COALESCE(NULLIF(ss.unit_price, 0), sp.current_price_inr, sp.price_per_year, 0)
                ELSE 0
            END
        ), 2), 0)
    INTO v_total_subs, v_active_cnt, v_trial_cnt, v_grace_cnt, v_expiring_7d, v_arr
    FROM public.institute_subscriptions ss
    JOIN public.institutes s ON s.id = ss.institute_id AND s.deleted_at IS NULL
    LEFT JOIN public.master_partners mp ON mp.id = s.id AND mp.deleted_at IS NULL
    LEFT JOIN LATERAL (
        SELECT * FROM public.subscription_plans p
        WHERE p.id = ss.plan_id OR LOWER(p.code) = LOWER(ss.plan_code)
        ORDER BY (p.id = ss.plan_id) DESC
        LIMIT 1
    ) sp ON TRUE
    WHERE s.id <> '00000000-0000-0000-0000-000000000001'::uuid;

    RETURN jsonb_build_object(
        'kpis', jsonb_build_object(
            'arr_inr', v_arr,
            'mrr_inr', ROUND(v_arr / 12.0, 2),
            'total_subscriptions', v_total_subs,
            'active_count', v_active_cnt,
            'trial_count', v_trial_cnt,
            'grace_period_count', v_grace_cnt,
            'trials_expiring_7d', v_expiring_7d,
            'active_plans_count', (SELECT COUNT(*) FROM public.subscription_plans WHERE is_active = TRUE AND (expires_at IS NULL OR expires_at > NOW()) AND COALESCE(plan_type, 'erp') <> 'legacy_institute'),
            'active_coupons_count', (SELECT COUNT(*) FROM public.subscription_coupons WHERE is_active = TRUE AND (valid_until IS NULL OR valid_until > NOW()))
        ),
        'subscriptions', COALESCE((
            SELECT jsonb_agg(jsonb_build_object(
                'id', ss.id::text,
                'institute_id', s.id::text,
                'partner_id', s.id::text,
                'institute_name', COALESCE(mp.company_name, s.name),
                'partner_name', COALESCE(mp.company_name, s.name),
                'institute_code', COALESCE(mp.partner_code, s.institute_code),
                'partner_code', COALESCE(mp.partner_code, s.institute_code),
                'owner_email', COALESCE(mp.owner_email, s.owner_email),
                'plan_id', COALESCE(ss.plan_id::text, sp.id::text),
                'plan_code', COALESCE(sp.code, ss.plan_code),
                'plan_name', COALESCE(sp.name, INITCAP(REPLACE(ss.plan_code, '_', ' '))),
                'plan_is_active', COALESCE(sp.is_active AND (sp.expires_at IS NULL OR sp.expires_at > NOW()), FALSE),
                'student_tier_code', COALESCE(ss.student_tier_code, CASE WHEN COALESCE(sp.is_unlimited_students, FALSE) OR sp.max_students IS NULL THEN 'students_unlimited' ELSE 'students_' || sp.max_students::text END),
                'billing_cycle', CASE WHEN LOWER(ss.billing_cycle) = 'trial' THEN 'trial' ELSE 'yearly' END,
                'status', ss.status,
                'unit_price', COALESCE(NULLIF(ss.unit_price, 0), sp.current_price_inr, sp.price_per_year, 0)::float8,
                'revenue_share_pct', COALESCE(mp.revenue_share_pct, sp.default_revenue_share_pct)::float8,
                'currency', COALESCE(NULLIF(ss.currency, ''), sp.currency, 'INR'),
                'region_market', COALESCE(NULLIF(ss.region_market, ''), sp.market_region, 'india'),
                'trial_ends_at', ss.trial_ends_at,
                'current_period_start', ss.current_period_start,
                'current_period_end', ss.current_period_end,
                'grace_period_days', ss.grace_period_days,
                'grace_period_ends_at', ss.grace_period_ends_at,
                'auto_renew', ss.auto_renew,
                'max_institutes_quota', COALESCE(mp.max_institutes_quota, sp.max_institutes, 25),
                'institutes_count_reported', COALESCE(mp.institutes_count_reported, 0),
                'max_students', COALESCE(ss.max_students_quota, mp.max_students_quota, sp.max_students),
                'is_unlimited_students', COALESCE(sp.is_unlimited_students, FALSE) OR (ss.max_students_quota IS NULL AND mp.max_students_quota IS NULL AND sp.max_students IS NULL),
                'max_teachers', COALESCE(sp.max_teachers, 50),
                'students_count', COALESCE(mp.students_count_reported, 0),
                'open_invoices_count', (SELECT COUNT(*) FROM public.subscription_invoices si WHERE si.institute_id = s.id AND LOWER(si.status) IN ('issued', 'overdue')),
                'updated_at', ss.updated_at
            ) ORDER BY
                CASE WHEN v_sd = 'ASC' AND v_sb IN ('institute_name', 'partner_name') THEN LOWER(COALESCE(mp.company_name, s.name, '')) END ASC NULLS LAST,
                CASE WHEN v_sd = 'DESC' AND v_sb IN ('institute_name', 'partner_name') THEN LOWER(COALESCE(mp.company_name, s.name, '')) END DESC NULLS LAST,
                CASE WHEN v_sd = 'ASC' AND v_sb IN ('plan_name', 'plan_code') THEN LOWER(COALESCE(sp.name, ss.plan_code, '')) END ASC NULLS LAST,
                CASE WHEN v_sd = 'DESC' AND v_sb IN ('plan_name', 'plan_code') THEN LOWER(COALESCE(sp.name, ss.plan_code, '')) END DESC NULLS LAST,
                CASE WHEN v_sd = 'ASC' AND v_sb = 'billing_cycle' THEN LOWER(COALESCE(ss.billing_cycle, '')) END ASC NULLS LAST,
                CASE WHEN v_sd = 'DESC' AND v_sb = 'billing_cycle' THEN LOWER(COALESCE(ss.billing_cycle, '')) END DESC NULLS LAST,
                CASE WHEN v_sd = 'ASC' AND v_sb = 'status' THEN LOWER(COALESCE(ss.status, '')) END ASC NULLS LAST,
                CASE WHEN v_sd = 'DESC' AND v_sb = 'status' THEN LOWER(COALESCE(ss.status, '')) END DESC NULLS LAST,
                CASE WHEN v_sd = 'ASC' AND v_sb = 'students_count' THEN COALESCE(mp.students_count_reported, 0) END ASC NULLS LAST,
                CASE WHEN v_sd = 'DESC' AND v_sb = 'students_count' THEN COALESCE(mp.students_count_reported, 0) END DESC NULLS LAST,
                CASE WHEN v_sd = 'ASC' AND v_sb = 'current_period_end' THEN ss.current_period_end END ASC NULLS LAST,
                CASE WHEN v_sd = 'DESC' AND v_sb = 'current_period_end' THEN ss.current_period_end END DESC NULLS LAST,
                ss.updated_at DESC
            )
            FROM public.institute_subscriptions ss
            JOIN public.institutes s ON s.id = ss.institute_id AND s.deleted_at IS NULL
            LEFT JOIN public.master_partners mp ON mp.id = s.id AND mp.deleted_at IS NULL
            LEFT JOIN LATERAL (
                SELECT * FROM public.subscription_plans p
                WHERE p.id = ss.plan_id OR LOWER(p.code) = LOWER(ss.plan_code)
                ORDER BY (p.id = ss.plan_id) DESC
                LIMIT 1
            ) sp ON TRUE
            WHERE s.id <> '00000000-0000-0000-0000-000000000001'::uuid
              AND (NULLIF(BTRIM(COALESCE(p_search, '')), '') IS NULL OR COALESCE(mp.company_name, s.name) ILIKE '%' || BTRIM(p_search) || '%' OR COALESCE(mp.partner_code, s.institute_code, '') ILIKE '%' || BTRIM(p_search) || '%' OR COALESCE(mp.owner_email, s.owner_email) ILIKE '%' || BTRIM(p_search) || '%' OR ss.plan_code ILIKE '%' || BTRIM(p_search) || '%')
              AND (NULLIF(LOWER(BTRIM(COALESCE(p_status, ''))), '') IS NULL OR LOWER(BTRIM(p_status)) = 'all' OR LOWER(ss.status) = LOWER(BTRIM(p_status)))
              AND (NULLIF(LOWER(BTRIM(COALESCE(p_plan_code, ''))), '') IS NULL OR LOWER(BTRIM(p_plan_code)) = 'all' OR LOWER(COALESCE(sp.code, ss.plan_code)) = LOWER(BTRIM(p_plan_code)))
              AND (NULLIF(LOWER(BTRIM(COALESCE(p_cycle, ''))), '') IS NULL OR LOWER(BTRIM(p_cycle)) = 'all' OR LOWER(ss.billing_cycle) = LOWER(BTRIM(p_cycle)))
        ), '[]'::jsonb),
        'plans', COALESCE(v_plan_bundle -> 'plans', '[]'::jsonb),
        'fx_rates', COALESCE(v_plan_bundle -> 'fx_rates', '[]'::jsonb),
        'versions', COALESCE(v_plan_bundle -> 'versions', '[]'::jsonb),
        'coupons', COALESCE(v_plan_bundle -> 'coupons', '[]'::jsonb),
        'features_catalog', COALESCE(v_plan_bundle -> 'features_catalog', '[]'::jsonb)
    );
END;
$$;

REVOKE ALL ON FUNCTION public.fn_platform_list_subscriptions_v2(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.fn_platform_list_subscriptions_v2(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT) TO service_role;

ALTER TABLE public.document_requests
    ADD COLUMN IF NOT EXISTS target_type TEXT NOT NULL DEFAULT 'general',
    ADD COLUMN IF NOT EXISTS target_roles TEXT[] NOT NULL DEFAULT '{}'::TEXT[],
    ADD COLUMN IF NOT EXISTS target_departments TEXT[] NOT NULL DEFAULT '{}'::TEXT[],
    ADD COLUMN IF NOT EXISTS target_user_ids UUID[] NOT NULL DEFAULT '{}'::UUID[];

CREATE INDEX IF NOT EXISTS idx_document_requests_target_user_ids
    ON public.document_requests USING GIN (target_user_ids);

COMMIT;
