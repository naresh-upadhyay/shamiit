-- ============================================================================
-- Migration 091: Remaining Partner Onboarding Read/Auth Stored Procedures
-- Eliminates inline SQL in partner_onboarding.py completely.
-- ============================================================================
BEGIN;

CREATE OR REPLACE FUNCTION public.fn_partner_get_config(p_config_key TEXT)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
    SELECT COALESCE(
        (SELECT config_value FROM public.partner_onboarding_configs WHERE config_key = BTRIM(p_config_key) LIMIT 1),
        '{}'::jsonb
    );
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_get_public_program_bundle()
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
    SELECT jsonb_build_object(
        'plans', public.fn_partner_list_public_plans(),
        'zones', public.fn_partner_list_public_zones(NULL, NULL, NULL),
        'program_content', public.fn_partner_get_config('program_content'),
        'financial_criteria', public.fn_partner_get_config('financial_criteria'),
        'activation_prerequisites', public.fn_partner_get_config('activation_prerequisites'),
        'lookups', (
            SELECT COALESCE(jsonb_object_agg(grp.key_code, grp.items), '{}'::jsonb)
            FROM (
                SELECT UPPER(k.key_code) AS key_code,
                       jsonb_agg(jsonb_build_object(
                           'id', v.id::text,
                           'code', v.value_code,
                           'label', v.value_name,
                           'description', COALESCE(v.description, ''),
                           'sort_order', COALESCE(v.sort_order, 10)
                       ) ORDER BY COALESCE(v.sort_order, 10) ASC, v.value_name ASC) AS items
                FROM public.platform_lookup_keys k
                JOIN public.platform_lookup_values v ON v.lookup_key_id = k.id
                WHERE UPPER(k.key_code) = ANY(ARRAY[
                    'GENDER',
                    'PARTNER_BUSINESS_TYPE',
                    'INDIA_STATE',
                    'PARTNER_COUNTRY',
                    'PARTNER_SALARY_RANGE',
                    'PARTNER_TURNOVER_RANGE',
                    'PARTNER_INVESTMENT_BUDGET',
                    'PARTNER_BUSINESS_CATEGORY',
                    'PARTNER_EXPERIENCE',
                    'PARTNER_COVERAGE_RADIUS',
                    'PARTNER_REG_TYPE',
                    'PARTNER_FUNDING_TYPE',
                    'PARTNER_ZONE_TYPE'
                ])
                  AND k.deleted_at IS NULL
                  AND v.deleted_at IS NULL
                  AND UPPER(COALESCE(k.status, 'ACTIVE')) = 'ACTIVE'
                  AND UPPER(COALESCE(v.status, 'ACTIVE')) = 'ACTIVE'
                GROUP BY UPPER(k.key_code)
            ) grp
        )
    );
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_get_pricing_context(
    p_plan_code TEXT,
    p_zone_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
    SELECT jsonb_build_object(
        'plan', (
            SELECT jsonb_build_object(
                'id', id::text,
                'code', code,
                'name', name,
                'description', description,
                'plan_tier', plan_tier,
                'price', COALESCE(NULLIF(one_time_fee, 0), annual_fee, monthly_fee)::float8,
                'tax_rate_pct', COALESCE(tax_rate_pct, 18.0)::float8,
                'revenue_share_pct', COALESCE(default_revenue_share_pct, 15.0)::float8,
                'max_institutes', max_institutes,
                'max_students', max_students,
                'supports_dedicated_zone', supports_dedicated_zone,
                'exclusive_zone_eligible', exclusive_zone_eligible,
                'benefits', benefits,
                'limits_json', limits_json,
                'version_number', version_number,
                'support_level', support_level,
                'training_entitlement', training_entitlement
            )
            FROM public.partner_plans
            WHERE LOWER(code) = LOWER(BTRIM(COALESCE(p_plan_code, '')))
              AND is_active = TRUE
            LIMIT 1
        ),
        'zone_surcharge', COALESCE(
            (SELECT COALESCE(zone_surcharge, 0)::float8 FROM public.partner_zones WHERE id = p_zone_id LIMIT 1),
            0.0
        ),
        'prereq', public.fn_partner_get_config('activation_prerequisites')
    );
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_authorize_access(p_app_id UUID)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
    SELECT to_jsonb(a) || jsonb_build_object(
        'id', a.id::text,
        'id_str', a.id::text,
        'zone_id', a.zone_id::text,
        'zone_id_str', a.zone_id::text,
        'plan_id', a.plan_id::text,
        'plan_id_str', a.plan_id::text,
        'partner_id', a.partner_id::text,
        'partner_id_str', a.partner_id::text
    )
    FROM public.partner_applications a
    WHERE a.id = p_app_id AND a.deleted_at IS NULL
    LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_tracking_verify_token(
    p_lookup_ref TEXT,
    p_token_hash TEXT
)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
    SELECT EXISTS(
        SELECT 1
        FROM public.partner_applications a
        LEFT JOIN public.partner_loan_applications l ON l.application_id = a.id
        WHERE a.deleted_at IS NULL
          AND (
              UPPER(a.application_code) = UPPER(BTRIM(COALESCE(p_lookup_ref, '')))
              OR UPPER(COALESCE(l.loan_reference, '')) = UPPER(BTRIM(COALESCE(p_lookup_ref, '')))
              OR a.id::text = BTRIM(COALESCE(p_lookup_ref, ''))
          )
          AND NULLIF(COALESCE(a.resume_token_hash, ''), '') IS NOT NULL
          AND a.resume_token_hash = p_token_hash
    );
$$;

GRANT EXECUTE ON FUNCTION public.fn_partner_get_config(TEXT) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_get_public_program_bundle() TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_get_pricing_context(TEXT, UUID) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_authorize_access(UUID) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_tracking_verify_token(TEXT, TEXT) TO postgres, service_role;

COMMIT;
