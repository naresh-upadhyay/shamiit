-- =============================================================================
-- Migration 045: Full Multi-Column Sorting & Server-Side Region Filter for Grids
-- =============================================================================
-- 1. Updates fn_platform_list_institutes to support sorting on ALL columns
--    (name, partner_code, status, plan_name/plan_code, institutes_managed,
--    students_count, owner_email, monthly_base_fee, storage_used_mb, region,
--    created_at) and optional server-side p_region filtering.
-- 2. Updates fn_platform_get_dashboard_summary so 'students' sorts by students
--    distinctly from 'institutes_managed'.
-- 3. Updates fn_platform_list_billing so payments also sort by
--    'gateway_payment_id' and 'webhook_verified'.
-- 4. Updates fn_platform_list_subscriptions_v2 so 'students_count' sorts by
--    students_count_reported distinctly from 'institutes_count_reported'.
-- =============================================================================

BEGIN;

DROP FUNCTION IF EXISTS public.fn_platform_list_institutes(
    text, text, text, text, timestamptz, timestamptz, text, text, int, int, uuid
);

CREATE OR REPLACE FUNCTION public.fn_platform_list_institutes(
    p_search text DEFAULT NULL::text,
    p_status text DEFAULT NULL::text,
    p_subscription_status text DEFAULT NULL::text,
    p_plan_code text DEFAULT NULL::text,
    p_reg_from timestamp with time zone DEFAULT NULL::timestamp with time zone,
    p_reg_to timestamp with time zone DEFAULT NULL::timestamp with time zone,
    p_sort_by text DEFAULT 'created_at'::text,
    p_sort_dir text DEFAULT 'desc'::text,
    p_page integer DEFAULT 1,
    p_page_size integer DEFAULT 20,
    p_actor_id uuid DEFAULT NULL::uuid,
    p_region text DEFAULT NULL::text
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SET search_path = public
AS $function$
DECLARE
    v_all_institutes BOOLEAN := FALSE;
    v_offset INT := GREATEST(COALESCE(p_page, 1) - 1, 0) * GREATEST(COALESCE(p_page_size, 20), 1);
    v_limit INT := LEAST(GREATEST(COALESCE(p_page_size, 20), 1), 200);
    v_sb TEXT := COALESCE(NULLIF(LOWER(TRIM(COALESCE(p_sort_by, ''))), ''), 'created_at');
    v_sd TEXT := CASE WHEN LOWER(TRIM(COALESCE(p_sort_dir, 'desc'))) = 'asc' THEN 'asc' ELSE 'desc' END;
    v_total BIGINT := 0;
    v_items JSONB := '[]'::jsonb;
BEGIN
    IF p_actor_id IS NOT NULL THEN
        SELECT COALESCE(all_institutes_scope, FALSE) INTO v_all_institutes
        FROM public.platform_users WHERE id = p_actor_id LIMIT 1;
    END IF;

    WITH scoped AS (
        SELECT
            s.id,
            COALESCE(mp.company_name, s.name) AS name,
            COALESCE(mp.company_name, s.name) AS company_name,
            COALESCE(mp.legal_name, '') AS legal_name,
            COALESCE(mp.partner_code, s.institute_code) AS partner_code,
            COALESCE(mp.partner_code, s.institute_code) AS institute_code,
            COALESCE(mp.owner_email, s.institute_email) AS institute_email,
            COALESCE(mp.owner_phone, s.phone) AS phone,
            s.address,
            COALESCE(mp.region, s.board, 'IN-NORTH') AS region,
            COALESCE(mp.region, s.board, 'IN-NORTH') AS board,
            COALESCE(mp.country, 'India') AS country,
            COALESCE(mp.gst_number, '') AS gst_number,
            COALESCE(mp.website, '') AS website,
            s.logo_url,
            COALESCE(NULLIF(mp.primary_domain, ''), s.custom_domain) AS primary_domain,
            COALESCE(NULLIF(mp.primary_domain, ''), s.custom_domain) AS custom_domain,
            COALESCE(mp.owner_name, s.owner_name) AS owner_name,
            COALESCE(mp.owner_email, s.owner_email) AS owner_email,
            COALESCE(mp.status, ss.status, s.subscription_status, 'active') AS status,
            COALESCE(mp.plan_code, ss.plan_code, s.subscription_tier, 'growth_partner') AS plan_code,
            COALESCE(sp.name, INITCAP(REPLACE(COALESCE(mp.plan_code, ss.plan_code, s.subscription_tier, 'Growth Partner'), '_', ' '))) AS plan_name,
            COALESCE(mp.billing_cycle, ss.billing_cycle, 'monthly') AS billing_cycle,
            ss.current_period_start,
            ss.current_period_end,
            ss.grace_period_ends_at,
            COALESCE(mp.max_institutes_quota, sp.max_institutes, 25) AS max_institutes_quota,
            COALESCE(mp.max_students_quota, s.max_students, 15000) AS max_students,
            COALESCE(mp.max_students_quota, s.max_students, 15000) AS max_students_quota,
            COALESCE(mp.institutes_count_reported, 0) AS institutes_managed,
            COALESCE(mp.institutes_count_reported, 0) AS institutes_count_reported,
            COALESCE(mp.students_count_reported, 0) AS students_count_reported,
            GREATEST(
                COALESCE(mp.students_count_reported, 0),
                (SELECT COUNT(*) FROM public.profiles p WHERE p.institute_id = s.id AND LOWER(p.role) = 'student' AND NOT EXISTS (SELECT 1 FROM public.platform_users pu WHERE pu.id = p.id))
            ) AS students_count,
            GREATEST(
                COALESCE(mp.institutes_count_reported, 0),
                (SELECT COUNT(*) FROM public.profiles p WHERE p.institute_id = s.id AND LOWER(p.role) = 'teacher' AND NOT EXISTS (SELECT 1 FROM public.platform_users pu WHERE pu.id = p.id))
            ) AS teachers_count,
            GREATEST(
                COALESCE(mp.active_users_reported, 0),
                (SELECT COUNT(*) FROM public.profiles p WHERE p.institute_id = s.id AND NOT EXISTS (SELECT 1 FROM public.platform_users pu WHERE pu.id = p.id))
            ) AS total_users_count,
            COALESCE(mp.monthly_base_fee, ss.unit_price, sp.price_per_month, 0) AS monthly_base_fee,
            COALESCE(mp.revenue_share_pct, sp.default_revenue_share_pct, 15.0) AS revenue_share_pct,
            COALESCE(mp.health_score, 100) AS health_score,
            mp.last_heartbeat_at,
            COALESCE(mp.api_key_prefix, '') AS api_key_prefix,
            s.suspended_reason,
            s.suspended_at,
            COALESCE(mp.created_at, s.created_at) AS created_at,
            (SELECT COUNT(*) FROM public.institute_domains sd WHERE sd.institute_id = s.id AND sd.dns_status = 'verified') AS verified_domains_count,
            (SELECT COUNT(*) FROM public.institute_domains sd WHERE sd.institute_id = s.id) AS total_domains_count,
            COALESCE(su.file_storage_mb + su.db_size_mb, 0) AS storage_used_mb
        FROM public.institutes s
        LEFT JOIN public.master_partners mp ON mp.id = s.id AND mp.deleted_at IS NULL
        LEFT JOIN public.institute_subscriptions ss ON ss.institute_id = s.id
        LEFT JOIN public.subscription_plans sp
            ON (ss.plan_id IS NOT NULL AND sp.id = ss.plan_id)
            OR (ss.plan_id IS NULL AND sp.code = COALESCE(mp.plan_code, ss.plan_code))
        LEFT JOIN public.institute_storage_usage su ON su.institute_id = s.id
        WHERE s.deleted_at IS NULL
          AND s.id <> '00000000-0000-0000-0000-000000000001'::uuid
          AND (
              v_all_institutes = TRUE
              OR p_actor_id IS NULL
              OR EXISTS (
                  SELECT 1 FROM public.platform_user_institute_scopes uss
                  WHERE uss.platform_user_id = p_actor_id AND uss.institute_id = s.id
              )
          )
          AND (
              NULLIF(TRIM(p_search), '') IS NULL
              OR COALESCE(mp.company_name, s.name) ILIKE '%' || TRIM(p_search) || '%'
              OR COALESCE(mp.partner_code, s.institute_code, '') ILIKE '%' || TRIM(p_search) || '%'
              OR COALESCE(mp.owner_email, s.owner_email, '') ILIKE '%' || TRIM(p_search) || '%'
              OR COALESCE(mp.primary_domain, s.custom_domain, '') ILIKE '%' || TRIM(p_search) || '%'
          )
          AND (NULLIF(TRIM(p_status), '') IS NULL OR LOWER(p_status) = 'all' OR LOWER(COALESCE(mp.status, ss.status, s.subscription_status, 'active')) = LOWER(p_status))
          AND (NULLIF(TRIM(p_subscription_status), '') IS NULL OR LOWER(p_subscription_status) = 'all' OR LOWER(COALESCE(mp.status, ss.status, s.subscription_status, 'active')) = LOWER(p_subscription_status))
          AND (NULLIF(TRIM(p_plan_code), '') IS NULL OR LOWER(p_plan_code) = 'all' OR LOWER(COALESCE(mp.plan_code, ss.plan_code, s.subscription_tier, '')) = LOWER(p_plan_code))
          AND (NULLIF(TRIM(p_region), '') IS NULL OR LOWER(p_region) = 'all' OR LOWER(COALESCE(mp.region, s.board, 'IN-NORTH')) = LOWER(TRIM(p_region)))
          AND (p_reg_from IS NULL OR s.created_at >= p_reg_from)
          AND (p_reg_to IS NULL OR s.created_at <= p_reg_to)
    )
    SELECT
        (SELECT COUNT(*) FROM scoped),
        COALESCE((
            SELECT jsonb_agg(row_to_json(paged))
            FROM (
                SELECT *
                FROM scoped
                ORDER BY
                    CASE WHEN v_sd = 'asc' AND v_sb IN ('name', 'company_name') THEN LOWER(COALESCE(name, '')) END ASC NULLS LAST,
                    CASE WHEN v_sd = 'desc' AND v_sb IN ('name', 'company_name') THEN LOWER(COALESCE(name, '')) END DESC NULLS LAST,
                    CASE WHEN v_sd = 'asc' AND v_sb IN ('partner_code', 'institute_code') THEN LOWER(COALESCE(partner_code, '')) END ASC NULLS LAST,
                    CASE WHEN v_sd = 'desc' AND v_sb IN ('partner_code', 'institute_code') THEN LOWER(COALESCE(partner_code, '')) END DESC NULLS LAST,
                    CASE WHEN v_sd = 'asc' AND v_sb IN ('status', 'subscription_status') THEN LOWER(COALESCE(status, '')) END ASC NULLS LAST,
                    CASE WHEN v_sd = 'desc' AND v_sb IN ('status', 'subscription_status') THEN LOWER(COALESCE(status, '')) END DESC NULLS LAST,
                    CASE WHEN v_sd = 'asc' AND v_sb IN ('plan_name', 'plan_code', 'subscription_tier') THEN LOWER(COALESCE(plan_name, plan_code, '')) END ASC NULLS LAST,
                    CASE WHEN v_sd = 'desc' AND v_sb IN ('plan_name', 'plan_code', 'subscription_tier') THEN LOWER(COALESCE(plan_name, plan_code, '')) END DESC NULLS LAST,
                    CASE WHEN v_sd = 'asc' AND v_sb IN ('institutes_managed', 'institutes_count_reported') THEN COALESCE(institutes_managed, 0) END ASC NULLS LAST,
                    CASE WHEN v_sd = 'desc' AND v_sb IN ('institutes_managed', 'institutes_count_reported') THEN COALESCE(institutes_managed, 0) END DESC NULLS LAST,
                    CASE WHEN v_sd = 'asc' AND v_sb IN ('students_count', 'students', 'students_count_reported') THEN COALESCE(students_count, 0) END ASC NULLS LAST,
                    CASE WHEN v_sd = 'desc' AND v_sb IN ('students_count', 'students', 'students_count_reported') THEN COALESCE(students_count, 0) END DESC NULLS LAST,
                    CASE WHEN v_sd = 'asc' AND v_sb IN ('owner_email', 'owner_name') THEN LOWER(COALESCE(NULLIF(TRIM(owner_email), ''), owner_name, '')) END ASC NULLS LAST,
                    CASE WHEN v_sd = 'desc' AND v_sb IN ('owner_email', 'owner_name') THEN LOWER(COALESCE(NULLIF(TRIM(owner_email), ''), owner_name, '')) END DESC NULLS LAST,
                    CASE WHEN v_sd = 'asc' AND v_sb = 'monthly_base_fee' THEN COALESCE(monthly_base_fee, 0) END ASC NULLS LAST,
                    CASE WHEN v_sd = 'desc' AND v_sb = 'monthly_base_fee' THEN COALESCE(monthly_base_fee, 0) END DESC NULLS LAST,
                    CASE WHEN v_sd = 'asc' AND v_sb IN ('storage_mb', 'storage_used_mb') THEN COALESCE(storage_used_mb, 0) END ASC NULLS LAST,
                    CASE WHEN v_sd = 'desc' AND v_sb IN ('storage_mb', 'storage_used_mb') THEN COALESCE(storage_used_mb, 0) END DESC NULLS LAST,
                    CASE WHEN v_sd = 'asc' AND v_sb = 'region' THEN LOWER(COALESCE(region, '')) END ASC NULLS LAST,
                    CASE WHEN v_sd = 'desc' AND v_sb = 'region' THEN LOWER(COALESCE(region, '')) END DESC NULLS LAST,
                    CASE WHEN v_sd = 'asc' THEN created_at END ASC NULLS LAST,
                    created_at DESC
                LIMIT v_limit OFFSET v_offset
            ) paged
        ), '[]'::jsonb)
    INTO v_total, v_items;

    RETURN jsonb_build_object(
        'items', v_items,
        'total', v_total,
        'page', GREATEST(COALESCE(p_page, 1), 1),
        'page_size', v_limit
    );
END;
$function$;

CREATE OR REPLACE FUNCTION public.fn_platform_get_dashboard_summary(
    p_days integer DEFAULT 30,
    p_start_date timestamp with time zone DEFAULT NULL::timestamp with time zone,
    p_end_date timestamp with time zone DEFAULT NULL::timestamp with time zone,
    p_sort_by text DEFAULT 'students'::text,
    p_sort_order text DEFAULT 'DESC'::text
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SET search_path = public
AS $function$
DECLARE
    v_start TIMESTAMPTZ := COALESCE(p_start_date, NOW() - make_interval(days => GREATEST(COALESCE(p_days, 30), 1)));
    v_end TIMESTAMPTZ := COALESCE(p_end_date, NOW());
    v_sb TEXT := COALESCE(NULLIF(LOWER(TRIM(COALESCE(p_sort_by, ''))), ''), 'institutes_managed');
    v_sd TEXT := CASE WHEN UPPER(TRIM(COALESCE(p_sort_order, 'DESC'))) = 'ASC' THEN 'ASC' ELSE 'DESC' END;
    v_total_partners INT := 0;
    v_active_partners INT := 0;
    v_trial_partners INT := 0;
    v_suspended_partners INT := 0;
    v_inactive_partners INT := 0;
    v_grace_partners INT := 0;
    v_total_institutes_managed INT := 0;
    v_total_institutes_quota INT := 0;
    v_total_students_managed INT := 0;
    v_total_active_seats INT := 0;
    v_verified_domains INT := 0;
    v_avg_health NUMERIC := 100.0;
    v_active_subs INT := 0;
    v_expiring_subs INT := 0;
    v_mrr NUMERIC := 0;
    v_arr NUMERIC := 0;
    v_collected_rev NUMERIC := 0;
    v_pending_payments NUMERIC := 0;
    v_failed_payments NUMERIC := 0;
    v_pending_payments_count INT := 0;
    v_failed_payments_count INT := 0;
    v_storage_used_mb NUMERIC := 0;
    v_storage_quota_mb NUMERIC := 0;
    v_api_calls_period BIGINT := 0;
    v_api_errors_period BIGINT := 0;
    v_active_support_sessions INT := 0;
    v_open_tickets INT := 0;
    v_company_ops JSONB := '{}'::jsonb;
    v_recent_registrations JSONB := '[]'::jsonb;
    v_recent_activity JSONB := '[]'::jsonb;
    v_growth_chart JSONB := '[]'::jsonb;
    v_revenue_chart JSONB := '[]'::jsonb;
    v_sub_breakdown JSONB := '[]'::jsonb;
    v_institute_comparison JSONB := '[]'::jsonb;
    v_system_health JSONB := '[]'::jsonb;
BEGIN
    SELECT
        COUNT(*) FILTER (WHERE deleted_at IS NULL),
        COUNT(*) FILTER (WHERE deleted_at IS NULL AND LOWER(status) = 'active'),
        COUNT(*) FILTER (WHERE deleted_at IS NULL AND LOWER(status) IN ('trial', 'pending_activation')),
        COUNT(*) FILTER (WHERE deleted_at IS NULL AND LOWER(status) = 'suspended'),
        COUNT(*) FILTER (WHERE deleted_at IS NULL AND LOWER(status) IN ('terminated', 'inactive')),
        COUNT(*) FILTER (WHERE deleted_at IS NULL AND LOWER(status) = 'grace_period'),
        COALESCE(SUM(institutes_count_reported) FILTER (WHERE deleted_at IS NULL), 0),
        COALESCE(SUM(max_institutes_quota) FILTER (WHERE deleted_at IS NULL), 0),
        COALESCE(SUM(students_count_reported) FILTER (WHERE deleted_at IS NULL), 0),
        COALESCE(SUM(active_users_reported) FILTER (WHERE deleted_at IS NULL), 0),
        COALESCE(ROUND(AVG(health_score) FILTER (WHERE deleted_at IS NULL), 1), 100.0),
        COALESCE(SUM(monthly_base_fee) FILTER (WHERE deleted_at IS NULL AND LOWER(status) IN ('active')), 0)
    INTO
        v_total_partners, v_active_partners, v_trial_partners, v_suspended_partners,
        v_inactive_partners, v_grace_partners, v_total_institutes_managed, v_total_institutes_quota,
        v_total_students_managed, v_total_active_seats, v_avg_health, v_mrr
    FROM public.master_partners;

    v_arr := ROUND(v_mrr * 12.0, 2);

    SELECT COUNT(*) INTO v_verified_domains
    FROM public.institute_domains sd
    JOIN public.institutes s ON s.id = sd.institute_id AND s.deleted_at IS NULL
    WHERE sd.dns_status = 'verified' AND s.id <> '00000000-0000-0000-0000-000000000001'::uuid;

    SELECT
        COUNT(*) FILTER (WHERE ss.status = 'active'),
        COUNT(*) FILTER (WHERE ss.status IN ('active', 'trial', 'grace_period') AND ss.current_period_end BETWEEN NOW() AND NOW() + INTERVAL '30 days')
    INTO v_active_subs, v_expiring_subs
    FROM public.institute_subscriptions ss
    JOIN public.institutes s ON s.id = ss.institute_id AND s.deleted_at IS NULL
    WHERE s.id <> '00000000-0000-0000-0000-000000000001'::uuid;

    SELECT
        COALESCE(SUM(total_amount) FILTER (WHERE status = 'paid'), 0),
        COALESCE(SUM(total_amount) FILTER (WHERE status IN ('issued', 'overdue')), 0),
        COUNT(*) FILTER (WHERE status IN ('issued', 'overdue'))
    INTO v_collected_rev, v_pending_payments, v_pending_payments_count
    FROM public.subscription_invoices;

    SELECT
        COALESCE(SUM(amount) FILTER (WHERE status = 'failed'), 0),
        COUNT(*) FILTER (WHERE status = 'failed')
    INTO v_failed_payments, v_failed_payments_count
    FROM public.subscription_payments;

    SELECT
        COALESCE(SUM(file_storage_mb + db_size_mb), 0),
        GREATEST(COALESCE(SUM(quota_mb), 0), 1)
    INTO v_storage_used_mb, v_storage_quota_mb
    FROM public.institute_storage_usage
    WHERE institute_id <> '00000000-0000-0000-0000-000000000001'::uuid;

    SELECT COUNT(*), COUNT(*) FILTER (WHERE status_code >= 500)
    INTO v_api_calls_period, v_api_errors_period
    FROM public.api_request_logs
    WHERE created_at BETWEEN v_start AND v_end;

    SELECT COUNT(*) INTO v_active_support_sessions
    FROM public.support_sessions
    WHERE status = 'active' AND (expires_at IS NULL OR expires_at > NOW());

    SELECT COUNT(*) INTO v_open_tickets
    FROM public.it_support_tickets
    WHERE status NOT IN ('Resolved', 'Closed');

    SELECT jsonb_build_object(
        'company_name', 'Shami Innovation and Technologies LLP',
        'team_users_count', (SELECT COUNT(*) FROM public.platform_users WHERE status = 'active'),
        'hr_employees_count', (SELECT COUNT(*) FROM public.hr_employees),
        'open_jobs_count', (SELECT COUNT(*) FROM public.hr_recruitment_jobs WHERE LOWER(COALESCE(status, 'open')) IN ('open', 'active', 'published')),
        'work_items_open', (SELECT COUNT(*) FROM public.work_items WHERE LOWER(COALESCE(status, 'todo')) NOT IN ('done', 'closed', 'completed')),
        'work_items_done', (SELECT COUNT(*) FROM public.work_items WHERE LOWER(COALESCE(status, 'todo')) IN ('done', 'closed', 'completed')),
        'active_sprints_count', (SELECT COUNT(*) FROM public.work_sprints WHERE LOWER(COALESCE(status, 'active')) IN ('active', 'planned')),
        'website_inquiries_open', (SELECT COUNT(*) FROM public.contact_queries WHERE LOWER(COALESCE(status, 'open')) NOT IN ('resolved', 'closed', 'spam')),
        'website_inquiries_total', (SELECT COUNT(*) FROM public.contact_queries),
        'live_chats_active', (SELECT COUNT(*) FROM public.live_chat_conversations WHERE LOWER(COALESCE(status, 'open')) IN ('open', 'active', 'waiting')),
        'vault_secrets_count', (SELECT COUNT(*) FROM public.platform_vault_secrets),
        'active_modules_count', (SELECT COUNT(*) FROM public.modules WHERE COALESCE(is_enabled, TRUE) = TRUE),
        'active_api_routes_count', (SELECT COUNT(*) FROM public.api_gateway_configs WHERE COALESCE(is_active, TRUE) = TRUE),
        'audit_events_24h', (SELECT COUNT(*) FROM public.platform_audit_logs WHERE created_at >= NOW() - INTERVAL '24 hours')
    ) INTO v_company_ops;

    SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb) INTO v_recent_registrations
    FROM (
        SELECT
            mp.id,
            mp.company_name AS name,
            mp.company_name,
            mp.partner_code AS institute_code,
            mp.partner_code,
            mp.status AS subscription_status,
            mp.plan_code AS subscription_tier,
            mp.owner_email,
            mp.primary_domain,
            mp.institutes_count_reported,
            mp.max_institutes_quota,
            mp.students_count_reported AS students_count,
            mp.monthly_base_fee,
            mp.revenue_share_pct,
            mp.health_score,
            mp.created_at
        FROM public.master_partners mp
        WHERE mp.deleted_at IS NULL
        ORDER BY mp.created_at DESC
        LIMIT 8
    ) t;

    SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb) INTO v_recent_activity
    FROM (
        SELECT id, actor_email, actor_name, actor_type, action, resource, resource_id, target_institute_id, status, created_at
        FROM public.platform_audit_logs
        ORDER BY created_at DESC
        LIMIT 12
    ) t;

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'month', TO_CHAR(m.month_dt, 'Mon YY'),
        'partners', (SELECT COUNT(*) FROM public.master_partners p WHERE p.deleted_at IS NULL AND p.created_at <= m.month_dt + INTERVAL '1 month' - INTERVAL '1 second'),
        'institutes', (SELECT COALESCE(SUM(p.institutes_count_reported), 0) FROM public.master_partners p WHERE p.deleted_at IS NULL AND p.created_at <= m.month_dt + INTERVAL '1 month' - INTERVAL '1 second'),
        'new_institutes', (SELECT COUNT(*) FROM public.master_partners p WHERE p.deleted_at IS NULL AND date_trunc('month', p.created_at) = m.month_dt),
        'students', (SELECT COALESCE(SUM(p.students_count_reported), 0) FROM public.master_partners p WHERE p.deleted_at IS NULL AND p.created_at <= m.month_dt + INTERVAL '1 month' - INTERVAL '1 second')
    ) ORDER BY m.month_dt), '[]'::jsonb)
    INTO v_growth_chart
    FROM generate_series(
        date_trunc('month', NOW()) - INTERVAL '5 months',
        date_trunc('month', NOW()),
        INTERVAL '1 month'
    ) AS m(month_dt);

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'month', TO_CHAR(m.month_dt, 'Mon YY'),
        'revenue', COALESCE((
            SELECT SUM(si.total_amount)
            FROM public.subscription_invoices si
            WHERE si.status = 'paid' AND date_trunc('month', COALESCE(si.paid_at, si.created_at)) = m.month_dt
        ), 0),
        'invoiced', COALESCE((
            SELECT SUM(si.total_amount)
            FROM public.subscription_invoices si
            WHERE si.status <> 'void' AND date_trunc('month', si.created_at) = m.month_dt
        ), 0)
    ) ORDER BY m.month_dt), '[]'::jsonb)
    INTO v_revenue_chart
    FROM generate_series(
        date_trunc('month', NOW()) - INTERVAL '5 months',
        date_trunc('month', NOW()),
        INTERVAL '1 month'
    ) AS m(month_dt);

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'plan_code', COALESCE(mp.plan_code, 'unassigned'),
        'plan_name', COALESCE(sp.name, INITCAP(REPLACE(COALESCE(mp.plan_code, 'Custom'), '_', ' '))),
        'count', cnt,
        'active_count', active_cnt
    )), '[]'::jsonb)
    INTO v_sub_breakdown
    FROM (
        SELECT plan_code, COUNT(*) AS cnt, COUNT(*) FILTER (WHERE LOWER(status) = 'active') AS active_cnt
        FROM public.master_partners
        WHERE deleted_at IS NULL
        GROUP BY plan_code
    ) mp
    LEFT JOIN public.subscription_plans sp ON sp.code = mp.plan_code;

    WITH comp AS (
        SELECT
            mp.id,
            mp.company_name AS name,
            mp.company_name,
            mp.partner_code AS institute_code,
            mp.partner_code,
            mp.status AS subscription_status,
            mp.plan_code AS subscription_tier,
            mp.primary_domain,
            mp.region,
            mp.institutes_count_reported AS institutes_managed,
            mp.max_institutes_quota,
            mp.students_count_reported AS students,
            mp.institutes_count_reported AS teachers,
            mp.active_users_reported AS parents,
            mp.monthly_base_fee,
            mp.revenue_share_pct,
            mp.health_score,
            COALESCE(su.file_storage_mb + su.db_size_mb, 0) AS storage_mb
        FROM public.master_partners mp
        LEFT JOIN public.institute_storage_usage su ON su.institute_id = mp.id
        WHERE mp.deleted_at IS NULL
    )
    SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb) INTO v_institute_comparison
    FROM (
        SELECT * FROM comp
        ORDER BY
            CASE WHEN v_sd = 'ASC' AND v_sb = 'name' THEN LOWER(COALESCE(name, '')) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'name' THEN LOWER(COALESCE(name, '')) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb IN ('institute_code', 'partner_code') THEN LOWER(COALESCE(institute_code, '')) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb IN ('institute_code', 'partner_code') THEN LOWER(COALESCE(institute_code, '')) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb IN ('status', 'subscription_status') THEN LOWER(COALESCE(subscription_status, '')) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb IN ('status', 'subscription_status') THEN LOWER(COALESCE(subscription_status, '')) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb IN ('plan', 'subscription_tier') THEN LOWER(COALESCE(subscription_tier, '')) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb IN ('plan', 'subscription_tier') THEN LOWER(COALESCE(subscription_tier, '')) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'institutes_managed' THEN institutes_managed END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'institutes_managed' THEN institutes_managed END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb IN ('students', 'students_count') THEN students END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb IN ('students', 'students_count') THEN students END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'monthly_base_fee' THEN monthly_base_fee END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'monthly_base_fee' THEN monthly_base_fee END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'storage_mb' THEN storage_mb END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'storage_mb' THEN storage_mb END DESC NULLS LAST,
            institutes_managed DESC, monthly_base_fee DESC, name ASC
        LIMIT 10
    ) t;

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'service_name', isv.name,
        'status', isv.status,
        'uptime_percent', isv.uptime_percentage,
        'last_checked', isv.updated_at
    ) ORDER BY isv.name), '[]'::jsonb)
    INTO v_system_health
    FROM public.infra_services isv;

    RETURN jsonb_build_object(
        'kpis', jsonb_build_object(
            'total_partners', v_total_partners,
            'active_partners', v_active_partners,
            'trial_partners', v_trial_partners,
            'suspended_partners', v_suspended_partners,
            'total_institutes_managed', v_total_institutes_managed,
            'total_institutes_quota', v_total_institutes_quota,
            'total_students_managed', v_total_students_managed,
            'total_active_seats', v_total_active_seats,
            'verified_domains_count', v_verified_domains,
            'avg_partner_health', v_avg_health,
            'collected_revenue', ROUND(v_collected_rev, 2),
            'total_institutes', v_total_partners,
            'active_institutes', v_active_partners,
            'trial_institutes', v_trial_partners,
            'suspended_institutes', v_suspended_partners,
            'inactive_institutes', v_inactive_partners,
            'grace_institutes', v_grace_partners,
            'total_students', v_total_students_managed,
            'total_teachers', v_total_institutes_managed,
            'total_parents', v_total_institutes_quota,
            'active_subscriptions', v_active_subs,
            'expiring_subscriptions', v_expiring_subs,
            'mrr', ROUND(v_mrr, 2),
            'arr', ROUND(v_arr, 2),
            'pending_payments_amount', ROUND(v_pending_payments, 2),
            'pending_payments_count', v_pending_payments_count,
            'failed_payments_amount', ROUND(v_failed_payments, 2),
            'failed_payments_count', v_failed_payments_count,
            'storage_used_mb', ROUND(v_storage_used_mb, 2),
            'storage_quota_mb', ROUND(v_storage_quota_mb, 2),
            'storage_utilization_pct', ROUND((v_storage_used_mb / v_storage_quota_mb) * 100.0, 1),
            'api_calls_period', v_api_calls_period,
            'api_errors_period', v_api_errors_period,
            'active_support_sessions', v_active_support_sessions,
            'open_tickets', v_open_tickets
        ),
        'company_ops', v_company_ops,
        'recent_registrations', v_recent_registrations,
        'recent_activity', v_recent_activity,
        'growth_chart', v_growth_chart,
        'revenue_chart', v_revenue_chart,
        'subscription_breakdown', v_sub_breakdown,
        'institute_comparison', v_institute_comparison,
        'partner_comparison', v_institute_comparison,
        'system_health', v_system_health,
        'filter_window', jsonb_build_object('start_date', v_start, 'end_date', v_end)
    );
END;
$function$;

CREATE OR REPLACE FUNCTION public.fn_platform_list_billing(
    p_institute_id uuid DEFAULT NULL::uuid,
    p_status text DEFAULT NULL::text,
    p_inv_sort_by text DEFAULT 'created_at'::text,
    p_inv_sort_dir text DEFAULT 'DESC'::text,
    p_pay_sort_by text DEFAULT 'created_at'::text,
    p_pay_sort_dir text DEFAULT 'DESC'::text
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SET search_path = public
AS $function$
DECLARE
    v_isb TEXT := COALESCE(NULLIF(LOWER(TRIM(COALESCE(p_inv_sort_by, ''))), ''), 'created_at');
    v_isd TEXT := CASE WHEN UPPER(TRIM(COALESCE(p_inv_sort_dir, 'DESC'))) = 'ASC' THEN 'ASC' ELSE 'DESC' END;
    v_psb TEXT := COALESCE(NULLIF(LOWER(TRIM(COALESCE(p_pay_sort_by, ''))), ''), 'created_at');
    v_psd TEXT := CASE WHEN UPPER(TRIM(COALESCE(p_pay_sort_dir, 'DESC'))) = 'ASC' THEN 'ASC' ELSE 'DESC' END;
BEGIN
    RETURN jsonb_build_object(
        'kpis', jsonb_build_object(
            'collected_inr', COALESCE((SELECT SUM(total_amount) FROM public.subscription_invoices WHERE LOWER(status) = 'paid' AND (p_institute_id IS NULL OR institute_id = p_institute_id)), 0),
            'outstanding_inr', COALESCE((SELECT SUM(total_amount) FROM public.subscription_invoices WHERE LOWER(status) IN ('issued', 'overdue') AND (p_institute_id IS NULL OR institute_id = p_institute_id)), 0),
            'overdue_inr', COALESCE((SELECT SUM(total_amount) FROM public.subscription_invoices WHERE LOWER(status) = 'overdue' AND (p_institute_id IS NULL OR institute_id = p_institute_id)), 0),
            'paid_count', (SELECT COUNT(*) FROM public.subscription_invoices WHERE LOWER(status) = 'paid' AND (p_institute_id IS NULL OR institute_id = p_institute_id)),
            'issued_count', (SELECT COUNT(*) FROM public.subscription_invoices WHERE LOWER(status) = 'issued' AND (p_institute_id IS NULL OR institute_id = p_institute_id)),
            'overdue_count', (SELECT COUNT(*) FROM public.subscription_invoices WHERE LOWER(status) = 'overdue' AND (p_institute_id IS NULL OR institute_id = p_institute_id)),
            'failed_payments_count', (SELECT COUNT(*) FROM public.subscription_payments WHERE LOWER(status) = 'failed' AND (p_institute_id IS NULL OR institute_id = p_institute_id))
        ),
        'invoices', COALESCE((
            SELECT jsonb_agg(jsonb_build_object(
                'id', si.id,
                'invoice_number', si.invoice_number,
                'institute_id', si.institute_id,
                'institute_name', s.name,
                'institute_code', s.institute_code,
                'plan_name', sp.name,
                'billing_cycle', si.billing_cycle,
                'subtotal', si.subtotal,
                'tax_amount', si.tax_amount,
                'discount_amount', si.discount_amount,
                'total_amount', si.total_amount,
                'currency', si.currency,
                'status', si.status,
                'due_date', si.due_date,
                'paid_at', si.paid_at,
                'notes', si.notes,
                'created_at', si.created_at
            ) ORDER BY
                CASE WHEN v_isd = 'ASC' AND v_isb = 'invoice_number' THEN LOWER(COALESCE(si.invoice_number, '')) END ASC NULLS LAST,
                CASE WHEN v_isd = 'DESC' AND v_isb = 'invoice_number' THEN LOWER(COALESCE(si.invoice_number, '')) END DESC NULLS LAST,
                CASE WHEN v_isd = 'ASC' AND v_isb = 'institute_name' THEN LOWER(COALESCE(s.name, '')) END ASC NULLS LAST,
                CASE WHEN v_isd = 'DESC' AND v_isb = 'institute_name' THEN LOWER(COALESCE(s.name, '')) END DESC NULLS LAST,
                CASE WHEN v_isd = 'ASC' AND v_isb = 'billing_cycle' THEN LOWER(COALESCE(si.billing_cycle, '')) END ASC NULLS LAST,
                CASE WHEN v_isd = 'DESC' AND v_isb = 'billing_cycle' THEN LOWER(COALESCE(si.billing_cycle, '')) END DESC NULLS LAST,
                CASE WHEN v_isd = 'ASC' AND v_isb = 'status' THEN LOWER(COALESCE(si.status, '')) END ASC NULLS LAST,
                CASE WHEN v_isd = 'DESC' AND v_isb = 'status' THEN LOWER(COALESCE(si.status, '')) END DESC NULLS LAST,
                CASE WHEN v_isd = 'ASC' AND v_isb = 'total_amount' THEN COALESCE(si.total_amount, 0) END ASC NULLS LAST,
                CASE WHEN v_isd = 'DESC' AND v_isb = 'total_amount' THEN COALESCE(si.total_amount, 0) END DESC NULLS LAST,
                CASE WHEN v_isd = 'ASC' AND v_isb = 'due_date' THEN si.due_date END ASC NULLS LAST,
                CASE WHEN v_isd = 'DESC' AND v_isb = 'due_date' THEN si.due_date END DESC NULLS LAST,
                CASE WHEN v_isd = 'ASC' AND v_isb = 'created_at' THEN si.created_at END ASC NULLS LAST,
                CASE WHEN v_isd = 'DESC' AND v_isb = 'created_at' THEN si.created_at END DESC NULLS LAST,
                si.created_at DESC
            )
            FROM public.subscription_invoices si
            JOIN public.institutes s ON s.id = si.institute_id
            LEFT JOIN public.subscription_plans sp ON sp.id = si.plan_id
            WHERE (p_institute_id IS NULL OR si.institute_id = p_institute_id)
              AND (NULLIF(TRIM(p_status), '') IS NULL OR LOWER(p_status) = 'all' OR LOWER(si.status) = LOWER(p_status))
        ), '[]'::jsonb),
        'payments', COALESCE((
            SELECT jsonb_agg(item)
            FROM (
                SELECT jsonb_build_object(
                    'id', spay.id,
                    'invoice_id', spay.invoice_id,
                    'institute_id', spay.institute_id,
                    'institute_name', s.name,
                    'gateway', spay.gateway,
                    'gateway_order_id', spay.gateway_order_id,
                    'gateway_payment_id', spay.gateway_payment_id,
                    'idempotency_key', spay.idempotency_key,
                    'amount', spay.amount,
                    'currency', spay.currency,
                    'status', spay.status,
                    'webhook_verified', spay.webhook_verified,
                    'failure_reason', spay.failure_reason,
                    'created_at', spay.created_at
                ) AS item
                FROM public.subscription_payments spay
                JOIN public.institutes s ON s.id = spay.institute_id
                WHERE (p_institute_id IS NULL OR spay.institute_id = p_institute_id)
                ORDER BY
                    CASE WHEN v_psd = 'ASC' AND v_psb = 'institute_name' THEN LOWER(COALESCE(s.name, '')) END ASC NULLS LAST,
                    CASE WHEN v_psd = 'DESC' AND v_psb = 'institute_name' THEN LOWER(COALESCE(s.name, '')) END DESC NULLS LAST,
                    CASE WHEN v_psd = 'ASC' AND v_psb = 'gateway' THEN LOWER(COALESCE(spay.gateway, '')) END ASC NULLS LAST,
                    CASE WHEN v_psd = 'DESC' AND v_psb = 'gateway' THEN LOWER(COALESCE(spay.gateway, '')) END DESC NULLS LAST,
                    CASE WHEN v_psd = 'ASC' AND v_psb = 'gateway_payment_id' THEN LOWER(COALESCE(NULLIF(spay.gateway_payment_id, ''), spay.idempotency_key, '')) END ASC NULLS LAST,
                    CASE WHEN v_psd = 'DESC' AND v_psb = 'gateway_payment_id' THEN LOWER(COALESCE(NULLIF(spay.gateway_payment_id, ''), spay.idempotency_key, '')) END DESC NULLS LAST,
                    CASE WHEN v_psd = 'ASC' AND v_psb = 'webhook_verified' THEN COALESCE(spay.webhook_verified, FALSE)::int END ASC NULLS LAST,
                    CASE WHEN v_psd = 'DESC' AND v_psb = 'webhook_verified' THEN COALESCE(spay.webhook_verified, FALSE)::int END DESC NULLS LAST,
                    CASE WHEN v_psd = 'ASC' AND v_psb = 'status' THEN LOWER(COALESCE(spay.status, '')) END ASC NULLS LAST,
                    CASE WHEN v_psd = 'DESC' AND v_psb = 'status' THEN LOWER(COALESCE(spay.status, '')) END DESC NULLS LAST,
                    CASE WHEN v_psd = 'ASC' AND v_psb = 'amount' THEN COALESCE(spay.amount, 0) END ASC NULLS LAST,
                    CASE WHEN v_psd = 'DESC' AND v_psb = 'amount' THEN COALESCE(spay.amount, 0) END DESC NULLS LAST,
                    CASE WHEN v_psd = 'ASC' AND v_psb = 'created_at' THEN spay.created_at END ASC NULLS LAST,
                    CASE WHEN v_psd = 'DESC' AND v_psb = 'created_at' THEN spay.created_at END DESC NULLS LAST,
                    spay.created_at DESC
                LIMIT 100
            ) sub
        ), '[]'::jsonb)
    );
END;
$function$;

CREATE OR REPLACE FUNCTION public.fn_platform_list_subscriptions_v2(
    p_search text DEFAULT NULL,
    p_status text DEFAULT NULL,
    p_plan_code text DEFAULT NULL,
    p_cycle text DEFAULT NULL,
    p_sort_by text DEFAULT 'current_period_end',
    p_sort_dir text DEFAULT 'ASC'
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SET search_path = public
AS $function$
DECLARE
    v_sb TEXT := COALESCE(NULLIF(LOWER(TRIM(COALESCE(p_sort_by, ''))), ''), 'current_period_end');
    v_sd TEXT := CASE WHEN UPPER(TRIM(COALESCE(p_sort_dir, 'ASC'))) = 'DESC' THEN 'DESC' ELSE 'ASC' END;
    v_mrr NUMERIC := 0;
    v_active_cnt INT := 0;
    v_trial_cnt INT := 0;
    v_grace_cnt INT := 0;
    v_expiring_7d INT := 0;
    v_total_subs INT := 0;
BEGIN
    SELECT
        COUNT(*),
        COUNT(*) FILTER (WHERE LOWER(ss.status) = 'active'),
        COUNT(*) FILTER (WHERE LOWER(ss.status) = 'trial'),
        COUNT(*) FILTER (WHERE LOWER(ss.status) = 'grace_period'),
        COUNT(*) FILTER (WHERE LOWER(ss.status) = 'trial' AND ss.trial_ends_at IS NOT NULL AND ss.trial_ends_at <= NOW() + INTERVAL '7 days'),
        COALESCE(ROUND(SUM(
            CASE
                WHEN LOWER(ss.status) = 'active' AND LOWER(ss.billing_cycle) IN ('yearly', 'annual') THEN COALESCE(NULLIF(ss.unit_price, 0), sp.price_per_year, 0) / 12.0
                WHEN LOWER(ss.status) = 'active' THEN COALESCE(NULLIF(mp.monthly_base_fee, 0), NULLIF(ss.unit_price, 0), sp.price_per_month, 0)
                ELSE 0
            END
        ), 2), 0)
    INTO v_total_subs, v_active_cnt, v_trial_cnt, v_grace_cnt, v_expiring_7d, v_mrr
    FROM public.institute_subscriptions ss
    JOIN public.institutes s ON s.id = ss.institute_id AND s.deleted_at IS NULL
    LEFT JOIN public.master_partners mp ON mp.id = s.id AND mp.deleted_at IS NULL
    LEFT JOIN public.subscription_plans sp ON sp.id = ss.plan_id OR sp.code = ss.plan_code
    WHERE s.id <> '00000000-0000-0000-0000-000000000001'::uuid;

    RETURN jsonb_build_object(
        'kpis', jsonb_build_object(
            'mrr_inr', v_mrr,
            'arr_inr', ROUND(v_mrr * 12, 2),
            'total_subscriptions', v_total_subs,
            'active_count', v_active_cnt,
            'trial_count', v_trial_cnt,
            'grace_period_count', v_grace_cnt,
            'trials_expiring_7d', v_expiring_7d,
            'active_plans_count', (SELECT COUNT(*) FROM public.subscription_plans WHERE is_active = TRUE AND COALESCE(plan_type, 'erp') <> 'legacy_institute')
        ),
        'subscriptions', COALESCE((
            SELECT jsonb_agg(jsonb_build_object(
                'id', ss.id,
                'institute_id', s.id,
                'partner_id', s.id,
                'institute_name', COALESCE(mp.company_name, s.name),
                'partner_name', COALESCE(mp.company_name, s.name),
                'institute_code', COALESCE(mp.partner_code, s.institute_code),
                'partner_code', COALESCE(mp.partner_code, s.institute_code),
                'owner_email', COALESCE(mp.owner_email, s.owner_email),
                'plan_id', ss.plan_id,
                'plan_code', ss.plan_code,
                'plan_name', COALESCE(sp.name, INITCAP(REPLACE(ss.plan_code, '_', ' '))),
                'billing_cycle', ss.billing_cycle,
                'status', ss.status,
                'unit_price', COALESCE(NULLIF(mp.monthly_base_fee, 0), ss.unit_price, 0),
                'revenue_share_pct', COALESCE(mp.revenue_share_pct, sp.default_revenue_share_pct, 15.0),
                'currency', ss.currency,
                'trial_ends_at', ss.trial_ends_at,
                'current_period_start', ss.current_period_start,
                'current_period_end', ss.current_period_end,
                'grace_period_days', ss.grace_period_days,
                'grace_period_ends_at', ss.grace_period_ends_at,
                'auto_renew', ss.auto_renew,
                'max_institutes_quota', COALESCE(mp.max_institutes_quota, sp.max_institutes, 25),
                'institutes_count_reported', COALESCE(mp.institutes_count_reported, 0),
                'max_students', COALESCE(mp.max_students_quota, sp.max_students, 15000),
                'max_teachers', COALESCE(sp.max_teachers, 50),
                'students_count', COALESCE(mp.students_count_reported, 0),
                'open_invoices_count', (SELECT COUNT(*) FROM public.subscription_invoices si WHERE si.institute_id = s.id AND LOWER(si.status) IN ('issued', 'overdue')),
                'updated_at', ss.updated_at
            ) ORDER BY
                CASE WHEN v_sd = 'ASC' AND v_sb = 'institute_name' THEN LOWER(COALESCE(mp.company_name, s.name, '')) END ASC NULLS LAST,
                CASE WHEN v_sd = 'DESC' AND v_sb = 'institute_name' THEN LOWER(COALESCE(mp.company_name, s.name, '')) END DESC NULLS LAST,
                CASE WHEN v_sd = 'ASC' AND v_sb IN ('plan_name', 'plan_code') THEN LOWER(COALESCE(sp.name, ss.plan_code, '')) END ASC NULLS LAST,
                CASE WHEN v_sd = 'DESC' AND v_sb IN ('plan_name', 'plan_code') THEN LOWER(COALESCE(sp.name, ss.plan_code, '')) END DESC NULLS LAST,
                CASE WHEN v_sd = 'ASC' AND v_sb = 'billing_cycle' THEN LOWER(COALESCE(ss.billing_cycle, '')) END ASC NULLS LAST,
                CASE WHEN v_sd = 'DESC' AND v_sb = 'billing_cycle' THEN LOWER(COALESCE(ss.billing_cycle, '')) END DESC NULLS LAST,
                CASE WHEN v_sd = 'ASC' AND v_sb = 'status' THEN LOWER(COALESCE(ss.status, '')) END ASC NULLS LAST,
                CASE WHEN v_sd = 'DESC' AND v_sb = 'status' THEN LOWER(COALESCE(ss.status, '')) END DESC NULLS LAST,
                CASE WHEN v_sd = 'ASC' AND v_sb = 'institutes_count_reported' THEN COALESCE(mp.institutes_count_reported, 0) END ASC NULLS LAST,
                CASE WHEN v_sd = 'DESC' AND v_sb = 'institutes_count_reported' THEN COALESCE(mp.institutes_count_reported, 0) END DESC NULLS LAST,
                CASE WHEN v_sd = 'ASC' AND v_sb IN ('students_count', 'students') THEN COALESCE(mp.students_count_reported, 0) END ASC NULLS LAST,
                CASE WHEN v_sd = 'DESC' AND v_sb IN ('students_count', 'students') THEN COALESCE(mp.students_count_reported, 0) END DESC NULLS LAST,
                CASE WHEN v_sd = 'ASC' AND v_sb = 'unit_price' THEN COALESCE(mp.monthly_base_fee, ss.unit_price, 0) END ASC NULLS LAST,
                CASE WHEN v_sd = 'DESC' AND v_sb = 'unit_price' THEN COALESCE(mp.monthly_base_fee, ss.unit_price, 0) END DESC NULLS LAST,
                CASE WHEN v_sd = 'ASC' AND v_sb = 'current_period_end' THEN ss.current_period_end END ASC NULLS LAST,
                CASE WHEN v_sd = 'DESC' AND v_sb = 'current_period_end' THEN ss.current_period_end END DESC NULLS LAST,
                ss.current_period_end ASC NULLS LAST
            )
            FROM public.institute_subscriptions ss
            JOIN public.institutes s ON s.id = ss.institute_id AND s.deleted_at IS NULL
            LEFT JOIN public.master_partners mp ON mp.id = s.id AND mp.deleted_at IS NULL
            LEFT JOIN public.subscription_plans sp ON sp.id = ss.plan_id OR sp.code = ss.plan_code
            WHERE s.id <> '00000000-0000-0000-0000-000000000001'::uuid
              AND (NULLIF(TRIM(p_search), '') IS NULL
                   OR COALESCE(mp.company_name, s.name) ILIKE '%' || TRIM(p_search) || '%'
                   OR COALESCE(mp.partner_code, s.institute_code, '') ILIKE '%' || TRIM(p_search) || '%'
                   OR COALESCE(mp.owner_email, s.owner_email, '') ILIKE '%' || TRIM(p_search) || '%')
              AND (NULLIF(TRIM(p_status), '') IS NULL OR LOWER(p_status) = 'all' OR LOWER(ss.status) = LOWER(p_status))
              AND (NULLIF(TRIM(p_plan_code), '') IS NULL OR LOWER(p_plan_code) = 'all' OR LOWER(ss.plan_code) = LOWER(p_plan_code))
              AND (NULLIF(TRIM(p_cycle), '') IS NULL OR LOWER(p_cycle) = 'all' OR LOWER(ss.billing_cycle) = LOWER(p_cycle))
        ), '[]'::jsonb),
        'plans', COALESCE((
            SELECT jsonb_agg(jsonb_build_object(
                'id', sp.id,
                'name', sp.name,
                'code', sp.code,
                'plan_type', sp.plan_type,
                'description', sp.description,
                'price_per_month', sp.price_per_month,
                'price_per_year', sp.price_per_year,
                'discount_percent', sp.discount_percent,
                'offer_text', sp.offer_text,
                'trial_days', sp.trial_days,
                'grace_period_days', sp.grace_period_days,
                'max_institutes', sp.max_institutes,
                'default_revenue_share_pct', sp.default_revenue_share_pct,
                'max_students', sp.max_students,
                'max_teachers', sp.max_teachers,
                'max_users', sp.max_users,
                'max_storage_mb', sp.max_storage_mb,
                'is_active', sp.is_active,
                'features', sp.features,
                'institutes_count', (SELECT COUNT(*) FROM public.institute_subscriptions ss JOIN public.institutes s ON s.id = ss.institute_id AND s.deleted_at IS NULL WHERE s.id <> '00000000-0000-0000-0000-000000000001'::uuid AND (ss.plan_id = sp.id OR ss.plan_code = sp.code)),
                'plan_features', COALESCE((
                    SELECT jsonb_agg(jsonb_build_object(
                        'feature_key', sf.feature_key,
                        'feature_name', sf.feature_name,
                        'category', sf.category,
                        'value_type', sf.value_type,
                        'is_enabled', COALESCE(spf.is_enabled, FALSE),
                        'limit_value', spf.limit_value
                    ) ORDER BY sf.display_order)
                    FROM public.subscription_features sf
                    LEFT JOIN public.subscription_plan_features spf ON spf.plan_id = sp.id AND spf.feature_key = sf.feature_key
                ), '[]'::jsonb)
            ) ORDER BY sp.sort_order, sp.price_per_month)
            FROM public.subscription_plans sp
            WHERE COALESCE(sp.plan_type, 'erp') <> 'legacy_institute'
        ), '[]'::jsonb),
        'features_catalog', COALESCE((
            SELECT jsonb_agg(row_to_json(sf) ORDER BY sf.display_order)
            FROM public.subscription_features sf
        ), '[]'::jsonb)
    );
END;
$function$;

REVOKE ALL ON FUNCTION public.fn_platform_list_institutes(text, text, text, text, timestamptz, timestamptz, text, text, int, int, uuid, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.fn_platform_list_institutes(text, text, text, text, timestamptz, timestamptz, text, text, int, int, uuid, text) TO service_role;

REVOKE ALL ON FUNCTION public.fn_platform_get_dashboard_summary(integer, timestamptz, timestamptz, text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.fn_platform_get_dashboard_summary(integer, timestamptz, timestamptz, text, text) TO service_role;

REVOKE ALL ON FUNCTION public.fn_platform_list_billing(uuid, text, text, text, text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.fn_platform_list_billing(uuid, text, text, text, text, text) TO service_role;

REVOKE ALL ON FUNCTION public.fn_platform_list_subscriptions_v2(text, text, text, text, text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.fn_platform_list_subscriptions_v2(text, text, text, text, text, text) TO service_role;

COMMIT;
