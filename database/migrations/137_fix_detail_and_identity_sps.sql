-- ============================================================================
-- Migration 137: Fix fn_platform_get_institute_detail (Master table schema) &
--                fn_identity_admin_list_orgs (NULL p_status boolean guard)
-- ============================================================================

CREATE OR REPLACE FUNCTION public.fn_platform_get_institute_detail(p_institute_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
AS $function$
DECLARE
    v_hq_id UUID := '00000000-0000-0000-0000-000000000001'::uuid;
    v_institute JSONB;
    v_partner JSONB;
    v_sub JSONB;
    v_usage JSONB;
    v_features JSONB;
    v_config JSONB;
    v_tickets JSONB;
    v_access_history JSONB;
    v_agreements JSONB;
    v_data_mgmt JSONB;
    v_invitations JSONB;
    v_invoices JSONB;
    v_payments JSONB;
    v_sub_events JSONB;
    v_audit_logs JSONB;
    v_dpdp_summary JSONB;
    v_onboarding JSONB;
    v_domains JSONB;
    v_telemetry JSONB;
    v_owned_institutes JSONB := '[]'::jsonb;
    v_owner_partner JSONB := '{}'::jsonb;
    v_tagged_people JSONB := '[]'::jsonb;
    v_tagged_people_count INT := 0;
    v_network_tagged_people_count INT := 0;
    v_owned_cnt INT := 0;
    v_students_cnt INT := 0;
    v_teachers_cnt INT := 0;
    v_parents_cnt INT := 0;
    v_staff_cnt INT := 0;
    v_has_admin_active BOOLEAN := FALSE;
    v_has_domain BOOLEAN := FALSE;
    v_has_agreements BOOLEAN := FALSE;
    v_has_active_plan BOOLEAN := FALSE;
    v_has_users BOOLEAN := FALSE;
    v_health_score INT := 0;
    v_is_archived BOOLEAN := FALSE;
    v_is_partner BOOLEAN := FALSE;
    v_owner_partner_id UUID := NULL;
    v_institute_rec RECORD;
    v_partner_rec RECORD;
    v_co_rec RECORD;
BEGIN
    SELECT * INTO v_partner_rec FROM public.master_partners WHERE id = p_institute_id;
    SELECT * INTO v_institute_rec FROM public.institutes WHERE id = p_institute_id;
    SELECT * INTO v_co_rec FROM public.central_organizations WHERE id = p_institute_id;

    IF v_institute_rec.id IS NULL AND v_partner_rec.id IS NULL THEN
        RETURN jsonb_build_object('found', FALSE);
    END IF;

    v_is_partner := (v_partner_rec.id IS NOT NULL);
    v_is_archived := (
        (v_institute_rec.id IS NOT NULL AND v_institute_rec.deleted_at IS NOT NULL)
        OR (v_partner_rec.id IS NOT NULL AND v_partner_rec.deleted_at IS NOT NULL)
    );

    IF NOT v_is_partner THEN
        v_owner_partner_id := COALESCE(
            v_institute_rec.partner_id,
            v_co_rec.root_partner_id,
            CASE WHEN v_co_rec.parent_org_id IS NOT NULL AND v_co_rec.parent_org_id <> v_hq_id THEN v_co_rec.parent_org_id ELSE NULL END
        );
        IF v_owner_partner_id IS NOT NULL THEN
            SELECT COALESCE((
                SELECT jsonb_build_object(
                    'id', mp.id,
                    'company_name', mp.company_name,
                    'partner_code', mp.partner_code,
                    'owner_name', mp.owner_name,
                    'owner_email', mp.owner_email,
                    'primary_domain', mp.primary_domain,
                    'status', mp.status
                )
                FROM public.master_partners mp
                WHERE mp.id = v_owner_partner_id
                LIMIT 1
            ), (
                SELECT jsonb_build_object(
                    'id', co.id,
                    'company_name', co.name,
                    'partner_code', co.code,
                    'owner_name', co.owner_name,
                    'owner_email', co.owner_email,
                    'primary_domain', co.primary_domain,
                    'status', co.status
                )
                FROM public.central_organizations co
                WHERE co.id = v_owner_partner_id
                LIMIT 1
            ), '{}'::jsonb) INTO v_owner_partner;
        END IF;
    ELSE
        SELECT COUNT(*) INTO v_owned_cnt
        FROM public.institutes ci
        LEFT JOIN public.central_organizations co2 ON co2.id = ci.id
        WHERE ci.deleted_at IS NULL
          AND NOT EXISTS (SELECT 1 FROM public.master_partners mp2 WHERE mp2.id = ci.id)
          AND COALESCE(ci.partner_id, co2.root_partner_id, CASE WHEN co2.parent_org_id <> v_hq_id THEN co2.parent_org_id END) = p_institute_id;

        SELECT COALESCE(jsonb_agg(row_to_json(oi) ORDER BY oi.is_archived ASC, oi.created_at DESC), '[]'::jsonb)
        INTO v_owned_institutes
        FROM (
            SELECT
                ci.id,
                ci.name,
                ci.institute_code,
                ci.custom_domain AS primary_domain,
                ci.owner_name,
                ci.owner_email,
                CASE WHEN ci.deleted_at IS NOT NULL THEN 'archived' ELSE LOWER(COALESCE(ci.subscription_status, co2.status, 'active')) END AS status,
                (ci.deleted_at IS NOT NULL) AS is_archived,
                ci.deleted_at,
                ci.created_at,
                (SELECT COUNT(DISTINCT m.identity_id) FROM public.central_identity_memberships m WHERE m.org_id = ci.id AND (ci.deleted_at IS NOT NULL OR LOWER(COALESCE(m.status, 'active')) = 'active')) AS tagged_people_count
            FROM public.institutes ci
            LEFT JOIN public.central_organizations co2 ON co2.id = ci.id
            WHERE ci.id <> p_institute_id
              AND NOT EXISTS (SELECT 1 FROM public.master_partners mp2 WHERE mp2.id = ci.id)
              AND COALESCE(ci.partner_id, co2.root_partner_id, CASE WHEN co2.parent_org_id <> v_hq_id THEN co2.parent_org_id END) = p_institute_id
        ) oi;
    END IF;

    SELECT COUNT(DISTINCT m.identity_id) INTO v_tagged_people_count
    FROM public.central_identity_memberships m
    WHERE m.org_id = p_institute_id
      AND (v_is_archived OR LOWER(COALESCE(m.status, 'active')) = 'active');

    IF v_is_partner THEN
        SELECT COUNT(DISTINCT m.identity_id) INTO v_network_tagged_people_count
        FROM public.central_identity_memberships m
        LEFT JOIN public.institutes ci ON ci.id = m.org_id
        LEFT JOIN public.central_organizations co2 ON co2.id = m.org_id
        WHERE (
            m.org_id = p_institute_id
            OR COALESCE(ci.partner_id, co2.root_partner_id, CASE WHEN co2.parent_org_id <> v_hq_id THEN co2.parent_org_id END) = p_institute_id
        )
        AND (v_is_archived OR LOWER(COALESCE(m.status, 'active')) = 'active');
    ELSE
        v_network_tagged_people_count := v_tagged_people_count;
    END IF;

    SELECT COALESCE(jsonb_agg(row_to_json(tp)), '[]'::jsonb)
    INTO v_tagged_people
    FROM (
        SELECT
            ci.id::text AS identity_id,
            ci.full_name,
            ci.email,
            ci.phone,
            ci.status AS identity_status,
            m.org_id::text AS org_id,
            co3.name AS org_name,
            co3.org_type AS org_type,
            m.role_code,
            m.portal_scope,
            m.app_code,
            m.department,
            m.designation,
            m.status AS membership_status,
            ci.last_login_at
        FROM public.central_identity_memberships m
        JOIN public.central_identities ci ON ci.id = m.identity_id AND ci.deleted_at IS NULL
        LEFT JOIN public.central_organizations co3 ON co3.id = m.org_id
        WHERE (
            m.org_id = p_institute_id
            OR (v_is_partner AND co3.root_partner_id = p_institute_id)
            OR (v_is_partner AND co3.parent_org_id = p_institute_id)
        )
        ORDER BY (m.org_id = p_institute_id) DESC, m.is_primary DESC, LOWER(COALESCE(ci.full_name, ci.email)) ASC
        LIMIT 150
    ) tp;

    v_partner := CASE WHEN v_partner_rec.id IS NOT NULL THEN row_to_json(v_partner_rec)::jsonb ELSE '{}'::jsonb END;
    v_institute := CASE
        WHEN v_institute_rec.id IS NOT NULL THEN row_to_json(v_institute_rec)::jsonb
        ELSE jsonb_build_object(
            'id', v_partner_rec.id,
            'name', v_partner_rec.company_name,
            'institute_code', v_partner_rec.partner_code,
            'institute_email', v_partner_rec.owner_email,
            'phone', v_partner_rec.owner_phone,
            'board', v_partner_rec.region,
            'owner_name', v_partner_rec.owner_name,
            'owner_email', v_partner_rec.owner_email,
            'custom_domain', v_partner_rec.primary_domain,
            'subscription_status', UPPER(COALESCE(v_partner_rec.status, 'ACTIVE')),
            'subscription_tier', v_partner_rec.plan_code,
            'max_students', v_partner_rec.max_students_quota,
            'branding', COALESCE(v_partner_rec.branding_json, '{}'::jsonb),
            'created_at', v_partner_rec.created_at
        )
    END || jsonb_build_object(
        'entity_type', CASE WHEN v_is_partner THEN 'PARTNER' ELSE 'INSTITUTE' END,
        'is_partner', v_is_partner,
        'owner_partner_id', v_owner_partner_id,
        'owner_partner_name', v_owner_partner->>'company_name',
        'owner_partner_code', v_owner_partner->>'partner_code',
        'is_archived', v_is_archived,
        'archived_domain', COALESCE(NULLIF(v_partner_rec.archived_primary_domain, ''), v_institute_rec.archived_custom_domain),
        'tagged_people_count', v_tagged_people_count,
        'network_tagged_people_count', v_network_tagged_people_count
    ) || CASE WHEN v_partner_rec.id IS NOT NULL THEN jsonb_build_object(
        'partner_code', v_partner_rec.partner_code,
        'company_name', v_partner_rec.company_name,
        'legal_name', v_partner_rec.legal_name,
        'gst_number', v_partner_rec.gst_number,
        'region', v_partner_rec.region,
        'country', v_partner_rec.country,
        'website', v_partner_rec.website,
        'primary_domain', COALESCE(NULLIF(BTRIM(v_partner_rec.primary_domain), ''), v_institute_rec.custom_domain),
        'api_endpoint_url', v_partner_rec.api_endpoint_url,
        'api_key_prefix', v_partner_rec.api_key_prefix,
        'max_institutes_quota', v_partner_rec.max_institutes_quota,
        'max_students_quota', v_partner_rec.max_students_quota,
        'revenue_share_pct', v_partner_rec.revenue_share_pct,
        'monthly_base_fee', v_partner_rec.monthly_base_fee,
        'institutes_count_reported', GREATEST(COALESCE(v_partner_rec.institutes_count_reported, 0), v_owned_cnt),
        'students_count_reported', v_partner_rec.students_count_reported,
        'active_users_reported', GREATEST(COALESCE(v_partner_rec.active_users_reported, 0), v_network_tagged_people_count),
        'health_score', v_partner_rec.health_score,
        'last_heartbeat_at', v_partner_rec.last_heartbeat_at
    ) ELSE '{}'::jsonb END;

    SELECT jsonb_build_object(
        'subscription', row_to_json(ss),
        'plan', row_to_json(sp)::jsonb
    ) INTO v_sub
    FROM public.institute_subscriptions ss
    LEFT JOIN public.subscription_plans sp ON sp.id = ss.plan_id OR LOWER(sp.code) = LOWER(ss.plan_code)
    WHERE ss.institute_id = p_institute_id
    ORDER BY ss.created_at DESC
    LIMIT 1;

    v_students_cnt := COALESCE(v_partner_rec.students_count_reported, 0);
    v_teachers_cnt := GREATEST(COALESCE(v_partner_rec.institutes_count_reported, 0), v_owned_cnt);
    v_parents_cnt := COALESCE(v_partner_rec.max_institutes_quota, 25);
    v_staff_cnt := GREATEST(COALESCE(v_partner_rec.active_users_reported, 0), v_network_tagged_people_count);

    SELECT jsonb_build_object(
        'students', v_students_cnt,
        'teachers', v_teachers_cnt,
        'institutes_managed', v_teachers_cnt,
        'max_institutes_quota', v_parents_cnt,
        'parents', v_parents_cnt,
        'staff', v_staff_cnt,
        'tagged_people_count', v_tagged_people_count,
        'network_tagged_people_count', v_network_tagged_people_count,
        'total_users', GREATEST(v_students_cnt + v_staff_cnt, v_network_tagged_people_count),
        'storage_mb', COALESCE((SELECT file_storage_mb + db_size_mb FROM public.institute_storage_usage WHERE institute_id = p_institute_id LIMIT 1), 0),
        'api_calls_30d', 0,
        'active_courses', 0
    ) INTO v_usage;

    SELECT COALESCE((
        SELECT jsonb_agg(row_to_json(dm) ORDER BY dm.is_primary DESC, dm.created_at DESC)
        FROM (SELECT * FROM public.partner_domains WHERE partner_id = p_institute_id LIMIT 20) dm
    ), '[]'::jsonb) INTO v_domains;

    SELECT COALESCE((
        SELECT jsonb_agg(row_to_json(tm) ORDER BY tm.recorded_at DESC)
        FROM (SELECT * FROM public.partner_telemetry_logs WHERE partner_id = p_institute_id ORDER BY recorded_at DESC LIMIT 20) tm
    ), '[]'::jsonb) INTO v_telemetry;

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'feature_key', sf.feature_key,
        'feature_name', sf.feature_name,
        'category', sf.category,
        'value_type', sf.value_type,
        'plan_enabled', COALESCE(spf.is_enabled, FALSE),
        'plan_limit', spf.limit_value,
        'override_enabled', sfo.is_enabled,
        'override_limit', sfo.limit_override,
        'is_overridden', (sfo.id IS NOT NULL),
        'effective_enabled', COALESCE(sfo.is_enabled, spf.is_enabled, FALSE),
        'effective_limit', COALESCE(sfo.limit_override, spf.limit_value, sf.default_limit),
        'override_reason', sfo.reason,
        'override_expires_at', sfo.expires_at
    ) ORDER BY sf.display_order), '[]'::jsonb)
    INTO v_features
    FROM public.subscription_features sf
    LEFT JOIN public.institute_subscriptions ss ON ss.institute_id = p_institute_id
    LEFT JOIN public.subscription_plan_features spf ON spf.plan_id = ss.plan_id AND spf.feature_key = sf.feature_key
    LEFT JOIN public.institute_feature_overrides sfo ON sfo.institute_id = p_institute_id AND sfo.feature_key = sf.feature_key
        AND (sfo.expires_at IS NULL OR sfo.expires_at > NOW());

    SELECT COALESCE((SELECT row_to_json(sc)::jsonb FROM public.system_configurations sc WHERE sc.institute_id = p_institute_id LIMIT 1), '{}'::jsonb) INTO v_config;

    SELECT COALESCE((
        SELECT jsonb_agg(row_to_json(t) ORDER BY t.created_at DESC)
        FROM (SELECT id, ticket_code, subject, category, priority, status, escalation_level, created_at, updated_at FROM public.it_support_tickets WHERE institute_id = p_institute_id ORDER BY created_at DESC LIMIT 50) t
    ), '[]'::jsonb) INTO v_tickets;

    SELECT COALESCE((
        SELECT jsonb_agg(jsonb_build_object(
            'id', ssess.id,
            'session_code', ssess.session_code,
            'actor_name', pu.full_name,
            'actor_email', pu.email,
            'reason', ssess.reason,
            'status', ssess.status,
            'started_at', ssess.started_at,
            'expires_at', ssess.expires_at,
            'ended_at', ssess.ended_at
        ) ORDER BY ssess.created_at DESC)
        FROM public.support_sessions ssess
        JOIN public.platform_users pu ON pu.id = ssess.platform_user_id
        WHERE ssess.institute_id = p_institute_id
        LIMIT 30
    ), '[]'::jsonb) INTO v_access_history;

    SELECT COALESCE((
        SELECT jsonb_agg(jsonb_build_object(
            'agreement_id', sa.id,
            'agreement_code', sa.code,
            'title', sa.title,
            'agreement_type', sa.agreement_type,
            'is_mandatory', sa.is_mandatory,
            'version_id', av.id,
            'current_version', av.version_number,
            'accepted', (aa.id IS NOT NULL),
            'accepted_at', aa.accepted_at,
            'accepted_by_name', aa.accepted_by_name,
            'accepted_by_email', aa.accepted_by_email,
            'accepted_by_role', aa.accepted_by_role,
            'ip_address', aa.ip_address
        ) ORDER BY sa.is_mandatory DESC, sa.title)
        FROM public.institute_agreements sa
        LEFT JOIN public.agreement_versions av ON av.agreement_id = sa.id AND av.is_current = TRUE
        LEFT JOIN public.agreement_acceptances aa ON aa.institute_id = p_institute_id AND aa.agreement_id = sa.id AND aa.version_id = av.id
        WHERE sa.status = 'active'
    ), '[]'::jsonb) INTO v_agreements;

    SELECT jsonb_build_object(
        'storage', COALESCE((SELECT row_to_json(su)::jsonb FROM public.institute_storage_usage su WHERE su.institute_id = p_institute_id), '{}'::jsonb),
        'backups', COALESCE((SELECT jsonb_agg(row_to_json(b)) FROM (SELECT * FROM public.backup_records WHERE institute_id = p_institute_id OR scope = 'full_platform' ORDER BY created_at DESC LIMIT 15) b), '[]'::jsonb),
        'deletion_requests', COALESCE((SELECT jsonb_agg(row_to_json(dr)) FROM (SELECT * FROM public.data_deletion_requests WHERE institute_id = p_institute_id ORDER BY created_at DESC LIMIT 15) dr), '[]'::jsonb),
        'access_requests', COALESCE((SELECT jsonb_agg(row_to_json(ar)) FROM (SELECT * FROM public.data_access_requests WHERE institute_id = p_institute_id ORDER BY created_at DESC LIMIT 15) ar), '[]'::jsonb)
    ) INTO v_data_mgmt;

    SELECT COALESCE((
        SELECT jsonb_agg(row_to_json(inv) ORDER BY inv.created_at DESC)
        FROM (
            SELECT id, email, full_name, phone, role_name, status, expires_at, accepted_at, created_at
            FROM public.institute_admin_invitations WHERE institute_id = p_institute_id
            UNION ALL
            SELECT pi.id, pi.email, pi.full_name, pi.phone, 'admin' AS role_name,
                   CASE WHEN pi.accepted_at IS NOT NULL THEN 'accepted' ELSE 'pending' END AS status,
                   pi.expires_at, pi.accepted_at, pi.created_at
            FROM public.partner_invitations pi
            WHERE pi.partner_id = p_institute_id
              AND NOT EXISTS (SELECT 1 FROM public.institute_admin_invitations iai WHERE iai.institute_id = p_institute_id AND LOWER(iai.email) = LOWER(pi.email))
            LIMIT 20
        ) inv
    ), '[]'::jsonb) INTO v_invitations;

    SELECT COALESCE((
        SELECT jsonb_agg(row_to_json(si) ORDER BY si.created_at DESC)
        FROM (SELECT * FROM public.subscription_invoices WHERE institute_id = p_institute_id LIMIT 30) si
    ), '[]'::jsonb) INTO v_invoices;

    SELECT COALESCE((
        SELECT jsonb_agg(row_to_json(spay) ORDER BY spay.created_at DESC)
        FROM (
            SELECT id, amount, currency, gateway AS payment_method, gateway AS provider,
                   COALESCE(NULLIF(gateway_payment_id, ''), idempotency_key) AS provider_payment_id,
                   gateway_order_id, gateway_payment_id, status, webhook_verified, created_at
            FROM public.subscription_payments WHERE institute_id = p_institute_id
            UNION ALL
            SELECT pp.id, pp.total_amount AS amount, pp.currency, pp.payment_method,
                   COALESCE(NULLIF(pp.gateway_provider, ''), pp.gateway_name) AS provider,
                   COALESCE(NULLIF(pp.gateway_payment_id, ''), pp.transaction_ref) AS provider_payment_id,
                   pp.gateway_order_id, pp.gateway_payment_id, pp.status, TRUE AS webhook_verified,
                   COALESCE(pp.paid_at, pp.created_at) AS created_at
            FROM public.partner_payments pp
            WHERE pp.partner_id = p_institute_id
              AND NOT EXISTS (
                  SELECT 1 FROM public.subscription_payments sp2
                  WHERE sp2.institute_id = p_institute_id
                    AND sp2.idempotency_key = 'partner-pay:' || pp.id::text
              )
            LIMIT 30
        ) spay
    ), '[]'::jsonb) INTO v_payments;

    SELECT COALESCE((
        SELECT jsonb_agg(row_to_json(se) ORDER BY se.created_at DESC)
        FROM (SELECT * FROM public.subscription_events WHERE institute_id = p_institute_id ORDER BY created_at DESC LIMIT 25) se
    ), '[]'::jsonb) INTO v_sub_events;

    SELECT COALESCE((
        SELECT jsonb_agg(row_to_json(al) ORDER BY al.created_at DESC)
        FROM (
            SELECT id, user_email AS actor_email, event_type, module, action, resource, status, created_at
            FROM public.audit_logs
            WHERE institute_id = p_institute_id
            ORDER BY created_at DESC
            LIMIT 30
        ) al
    ), '[]'::jsonb) INTO v_audit_logs;

    SELECT jsonb_build_object(
        'open_dsar', (SELECT COUNT(*) FROM public.data_access_requests WHERE institute_id = p_institute_id AND status NOT IN ('completed', 'rejected')),
        'overdue_dsar', (SELECT COUNT(*) FROM public.data_access_requests WHERE institute_id = p_institute_id AND status NOT IN ('completed', 'rejected') AND due_at < NOW()),
        'mandatory_signed', (
            SELECT COUNT(DISTINCT sa.id) FROM public.institute_agreements sa
            JOIN public.agreement_versions av ON av.agreement_id = sa.id AND av.is_current = TRUE
            JOIN public.agreement_acceptances aa ON aa.institute_id = p_institute_id AND aa.agreement_id = sa.id AND aa.version_id = av.id
            WHERE sa.is_mandatory = TRUE AND sa.status = 'active'
        ),
        'mandatory_total', (SELECT COUNT(*) FROM public.institute_agreements WHERE is_mandatory = TRUE AND status = 'active')
    ) INTO v_dpdp_summary;

    v_has_domain := jsonb_array_length(v_domains) > 0
        OR NULLIF(TRIM(COALESCE(v_partner_rec.primary_domain, '')), '') IS NOT NULL
        OR NULLIF(TRIM(COALESCE(v_institute_rec.custom_domain, '')), '') IS NOT NULL;
    v_has_admin_active := COALESCE(v_partner_rec.status, '') IN ('active', 'trial') OR EXISTS (
        SELECT 1 FROM public.institute_admin_invitations inv WHERE inv.institute_id = p_institute_id AND inv.status = 'accepted'
    ) OR EXISTS (
        SELECT 1 FROM public.central_identity_memberships m WHERE m.org_id = p_institute_id
    );
    v_has_agreements := NOT EXISTS (
        SELECT 1 FROM public.institute_agreements sa
        JOIN public.agreement_versions av ON av.agreement_id = sa.id AND av.is_current = TRUE
        WHERE sa.is_mandatory = TRUE AND sa.status = 'active'
          AND NOT EXISTS (SELECT 1 FROM public.agreement_acceptances aa WHERE aa.institute_id = p_institute_id AND aa.agreement_id = sa.id AND aa.version_id = av.id)
    ) OR EXISTS (SELECT 1 FROM public.partner_agreements pa WHERE pa.partner_id = p_institute_id AND pa.status = 'signed');
    v_has_active_plan := LOWER(COALESCE(v_partner_rec.status, v_institute_rec.subscription_status, '')) IN ('active', 'trial');
    v_has_users := (v_teachers_cnt + v_students_cnt + v_network_tagged_people_count) > 0 OR EXISTS (
        SELECT 1 FROM public.profiles p WHERE p.institute_id = p_institute_id
    );

    v_health_score := COALESCE(v_partner_rec.health_score, LEAST(100, (
        (CASE WHEN v_has_active_plan THEN 30 ELSE 0 END)
        + (CASE WHEN v_has_admin_active THEN 25 ELSE 10 END)
        + (CASE WHEN v_has_agreements THEN 20 ELSE 10 END)
        + (CASE WHEN v_has_users THEN 15 ELSE 5 END)
        + (CASE WHEN v_has_domain THEN 10 ELSE 0 END)
    )));

    v_onboarding := jsonb_build_object(
        'health_score', LEAST(100, v_health_score),
        'domain_configured', v_has_domain,
        'admin_activated', v_has_admin_active,
        'mandatory_agreements_signed', v_has_agreements,
        'plan_active', v_has_active_plan,
        'users_seeded', v_has_users
    );

    RETURN jsonb_build_object(
        'found', TRUE,
        'entity_type', CASE WHEN v_is_partner THEN 'PARTNER' ELSE 'INSTITUTE' END,
        'is_partner', v_is_partner,
        'is_archived', v_is_archived,
        'institute', v_institute,
        'partner', v_partner,
        'owner_partner', v_owner_partner,
        'owned_institutes', v_owned_institutes,
        'tagged_people', v_tagged_people,
        'tagged_people_count', v_tagged_people_count,
        'network_tagged_people_count', v_network_tagged_people_count,
        'domains', v_domains,
        'telemetry_logs', v_telemetry,
        'subscription_bundle', COALESCE(v_sub, '{}'::jsonb),
        'usage', v_usage,
        'features', v_features,
        'configuration', v_config,
        'tickets', v_tickets,
        'access_history', v_access_history,
        'agreements', v_agreements,
        'data_management', v_data_mgmt,
        'invitations', v_invitations,
        'invoices', v_invoices,
        'payments', v_payments,
        'subscription_events', v_sub_events,
        'audit_logs', v_audit_logs,
        'dpdp_summary', v_dpdp_summary,
        'onboarding_summary', v_onboarding
    );
END;
$function$;

CREATE OR REPLACE FUNCTION public.fn_identity_admin_list_orgs(
    p_org_type text DEFAULT NULL::text,
    p_app_code text DEFAULT NULL::text,
    p_status text DEFAULT NULL::text,
    p_has_domain text DEFAULT NULL::text,
    p_parent_org_id uuid DEFAULT NULL::uuid,
    p_search text DEFAULT NULL::text,
    p_sort_by text DEFAULT 'default'::text,
    p_sort_dir text DEFAULT 'ASC'::text,
    p_limit integer DEFAULT 25,
    p_offset integer DEFAULT 0
)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
AS $function$
DECLARE
    v_sb TEXT := COALESCE(NULLIF(LOWER(TRIM(COALESCE(p_sort_by, ''))), ''), 'default');
    v_sd TEXT := CASE WHEN UPPER(TRIM(COALESCE(p_sort_dir, 'ASC'))) = 'DESC' THEN 'DESC' ELSE 'ASC' END;
    v_type TEXT := NULLIF(UPPER(TRIM(COALESCE(p_org_type, ''))), '');
    v_app TEXT := NULLIF(LOWER(TRIM(COALESCE(p_app_code, ''))), '');
    v_status TEXT := NULLIF(LOWER(TRIM(COALESCE(p_status, ''))), '');
    v_only_archived BOOLEAN := COALESCE(v_status = 'archived', FALSE);
    v_incl_archived BOOLEAN := COALESCE(v_status IN ('all_incl_archived', 'all_with_archived'), FALSE);
    v_dom TEXT := NULLIF(LOWER(TRIM(COALESCE(p_has_domain, ''))), '');
    v_search TEXT := NULLIF(LOWER(TRIM(COALESCE(p_search, ''))), '');
    v_lim INT := GREATEST(1, LEAST(COALESCE(p_limit, 25), 500));
    v_off INT := GREATEST(0, COALESCE(p_offset, 0));
    v_items JSONB := '[]'::jsonb;
    v_total BIGINT := 0;
    v_archived_count BIGINT := 0;
BEGIN
    SELECT COUNT(*)
    INTO v_archived_count
    FROM public.central_organizations o
    WHERE (o.deleted_at IS NOT NULL OR LOWER(COALESCE(o.status, '')) = 'archived');

    SELECT COUNT(*)
    INTO v_total
    FROM public.central_organizations o
    LEFT JOIN public.central_organizations p ON p.id = o.parent_org_id
    WHERE (
          v_incl_archived = TRUE
          OR (v_only_archived = TRUE AND (o.deleted_at IS NOT NULL OR LOWER(COALESCE(o.status, '')) = 'archived'))
          OR (v_only_archived = FALSE AND o.deleted_at IS NULL AND LOWER(COALESCE(o.status, '')) <> 'archived')
      )
      AND (v_type IS NULL OR v_type = 'ALL' OR UPPER(o.org_type) = v_type)
      AND (v_app IS NULL OR v_app = 'all' OR LOWER(o.app_code) = v_app)
      AND (
          v_only_archived = TRUE
          OR v_incl_archived = TRUE
          OR v_status IS NULL
          OR v_status = 'all'
          OR LOWER(o.status) = v_status
      )
      AND (v_dom IS NULL OR v_dom = 'all'
           OR (v_dom = 'bound' AND NULLIF(TRIM(COALESCE(o.primary_domain, '')), '') IS NOT NULL)
           OR (v_dom = 'unbound' AND NULLIF(TRIM(COALESCE(o.primary_domain, '')), '') IS NULL))
      AND (p_parent_org_id IS NULL OR o.parent_org_id = p_parent_org_id OR o.root_partner_id = p_parent_org_id)
      AND (v_search IS NULL
           OR LOWER(COALESCE(o.name, '')) LIKE '%' || v_search || '%'
           OR LOWER(COALESCE(o.code, '')) LIKE '%' || v_search || '%'
           OR LOWER(COALESCE(o.primary_domain, '')) LIKE '%' || v_search || '%'
           OR LOWER(COALESCE(o.owner_email, '')) LIKE '%' || v_search || '%'
           OR LOWER(COALESCE(p.name, '')) LIKE '%' || v_search || '%');

    SELECT COALESCE(jsonb_agg(row_to_json(t)::jsonb), '[]'::jsonb)
    INTO v_items
    FROM (
        SELECT
            o.id::text AS id,
            o.parent_org_id::text AS parent_org_id,
            p.name AS parent_org_name,
            o.root_partner_id::text AS root_partner_id,
            rp.name AS root_partner_name,
            o.org_type,
            o.app_code,
            o.name,
            o.code,
            CASE WHEN o.deleted_at IS NOT NULL THEN 'archived' ELSE LOWER(COALESCE(o.status, 'active')) END AS status,
            (o.deleted_at IS NOT NULL OR LOWER(COALESCE(o.status, '')) = 'archived') AS is_archived,
            o.deleted_at,
            o.primary_domain,
            o.owner_email,
            o.owner_name,
            o.webhook_url,
            o.product_api_base_url,
            o.allow_shared_sms_relay,
            o.created_at,
            o.updated_at,
            (SELECT COUNT(*) FROM public.central_organization_domains d WHERE d.org_id = o.id AND d.is_active = TRUE) AS domain_count,
            (SELECT COUNT(DISTINCT m.identity_id) FROM public.central_identity_memberships m WHERE m.org_id = o.id AND (o.deleted_at IS NOT NULL OR LOWER(m.status) = 'active')) AS member_count,
            (SELECT COUNT(DISTINCT m.identity_id) FROM public.central_identity_memberships m WHERE m.org_id = o.id AND (o.deleted_at IS NOT NULL OR LOWER(m.status) = 'active')) AS tagged_people_count,
            CASE
                WHEN UPPER(o.org_type) = 'PARTNER' THEN (
                    SELECT COUNT(*) FROM public.central_organizations ch
                    WHERE ch.deleted_at IS NULL AND UPPER(ch.org_type) = 'INSTITUTE'
                      AND (ch.root_partner_id = o.id OR ch.parent_org_id = o.id)
                )
                ELSE 0
            END AS owned_institutes_count,
            (SELECT COUNT(*) FROM public.payment_bridge_devices pb WHERE COALESCE(pb.org_id, pb.institute_id) = o.id) AS payment_terminal_count,
            (SELECT COUNT(*) FROM public.sms_gateway_devices sg WHERE COALESCE(sg.org_id, sg.institute_id) = o.id) AS sms_gateway_count
        FROM public.central_organizations o
        LEFT JOIN public.central_organizations p ON p.id = o.parent_org_id
        LEFT JOIN public.central_organizations rp ON rp.id = o.root_partner_id
        WHERE (
              v_incl_archived = TRUE
              OR (v_only_archived = TRUE AND (o.deleted_at IS NOT NULL OR LOWER(COALESCE(o.status, '')) = 'archived'))
              OR (v_only_archived = FALSE AND o.deleted_at IS NULL AND LOWER(COALESCE(o.status, '')) <> 'archived')
          )
          AND (v_type IS NULL OR v_type = 'ALL' OR UPPER(o.org_type) = v_type)
          AND (v_app IS NULL OR v_app = 'all' OR LOWER(o.app_code) = v_app)
          AND (
              v_only_archived = TRUE
              OR v_incl_archived = TRUE
              OR v_status IS NULL
              OR v_status = 'all'
              OR LOWER(o.status) = v_status
          )
          AND (v_dom IS NULL OR v_dom = 'all'
               OR (v_dom = 'bound' AND NULLIF(TRIM(COALESCE(o.primary_domain, '')), '') IS NOT NULL)
               OR (v_dom = 'unbound' AND NULLIF(TRIM(COALESCE(o.primary_domain, '')), '') IS NULL))
          AND (p_parent_org_id IS NULL OR o.parent_org_id = p_parent_org_id OR o.root_partner_id = p_parent_org_id)
          AND (v_search IS NULL
               OR LOWER(COALESCE(o.name, '')) LIKE '%' || v_search || '%'
               OR LOWER(COALESCE(o.code, '')) LIKE '%' || v_search || '%'
               OR LOWER(COALESCE(o.primary_domain, '')) LIKE '%' || v_search || '%'
               OR LOWER(COALESCE(o.owner_email, '')) LIKE '%' || v_search || '%'
               OR LOWER(COALESCE(p.name, '')) LIKE '%' || v_search || '%')
        ORDER BY
            CASE WHEN v_sd = 'ASC' AND v_sb = 'name' THEN LOWER(COALESCE(o.name, '')) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'name' THEN LOWER(COALESCE(o.name, '')) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'org_type' THEN LOWER(COALESCE(o.org_type, '')) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'org_type' THEN LOWER(COALESCE(o.org_type, '')) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'app_code' THEN LOWER(COALESCE(o.app_code, '')) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'app_code' THEN LOWER(COALESCE(o.app_code, '')) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'primary_domain' THEN LOWER(COALESCE(NULLIF(o.primary_domain, ''), o.owner_email, '')) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'primary_domain' THEN LOWER(COALESCE(NULLIF(o.primary_domain, ''), o.owner_email, '')) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'status' THEN LOWER(COALESCE(o.status, '')) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'status' THEN LOWER(COALESCE(o.status, '')) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb IN ('assets', 'domain_count') THEN
                (SELECT COUNT(*) FROM public.central_organization_domains d WHERE d.org_id = o.id AND d.is_active = TRUE)
                + (SELECT COUNT(DISTINCT m.identity_id) FROM public.central_identity_memberships m WHERE m.org_id = o.id AND LOWER(m.status) = 'active')
                + (SELECT COUNT(*) FROM public.payment_bridge_devices pb WHERE COALESCE(pb.org_id, pb.institute_id) = o.id)
                + (SELECT COUNT(*) FROM public.sms_gateway_devices sg WHERE COALESCE(sg.org_id, sg.institute_id) = o.id)
            END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb IN ('assets', 'domain_count') THEN
                (SELECT COUNT(*) FROM public.central_organization_domains d WHERE d.org_id = o.id AND d.is_active = TRUE)
                + (SELECT COUNT(DISTINCT m.identity_id) FROM public.central_identity_memberships m WHERE m.org_id = o.id AND LOWER(m.status) = 'active')
                + (SELECT COUNT(*) FROM public.payment_bridge_devices pb WHERE COALESCE(pb.org_id, pb.institute_id) = o.id)
                + (SELECT COUNT(*) FROM public.sms_gateway_devices sg WHERE COALESCE(sg.org_id, sg.institute_id) = o.id)
            END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'created_at' THEN o.created_at END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'created_at' THEN o.created_at END DESC NULLS LAST,
            CASE o.org_type WHEN 'COMPANY_HQ' THEN 0 WHEN 'PARTNER' THEN 1 WHEN 'INSTITUTE' THEN 2 ELSE 3 END,
            LOWER(COALESCE(o.name, '')) ASC
        LIMIT v_lim OFFSET v_off
    ) t;

    RETURN jsonb_build_object('items', v_items, 'total', v_total, 'archived_count', v_archived_count);
END;
$function$;
