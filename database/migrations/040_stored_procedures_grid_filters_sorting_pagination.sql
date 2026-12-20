-- ============================================================================
-- Migration 040: Stored Functions for Dynamic DB Filtering, Multi-Column
-- Sorting, and Server-Side Pagination across Platform & Hub Grids
-- ============================================================================

-- 1. CENTRAL IDENTITY & ORGANIZATION HUB STORED FUNCTIONS
CREATE OR REPLACE FUNCTION public.fn_identity_admin_overview()
RETURNS jsonb
LANGUAGE sql
STABLE
AS $function$
    SELECT jsonb_build_object(
        'total_orgs', (SELECT COUNT(*) FROM public.central_organizations WHERE deleted_at IS NULL),
        'partner_orgs', (SELECT COUNT(*) FROM public.central_organizations WHERE deleted_at IS NULL AND org_type = 'PARTNER'),
        'institute_and_client_orgs', (SELECT COUNT(*) FROM public.central_organizations WHERE deleted_at IS NULL AND org_type IN ('INSTITUTE', 'SUB_ORGANIZATION', 'EXTERNAL_CLIENT')),
        'active_domains', (SELECT COUNT(*) FROM public.central_organization_domains WHERE is_active = TRUE),
        'active_identities', (SELECT COUNT(*) FROM public.central_identities WHERE deleted_at IS NULL AND status = 'active'),
        'active_sso_sessions', (SELECT COUNT(*) FROM public.central_sessions WHERE is_revoked = FALSE AND expires_at > NOW()),
        'active_clients', (SELECT COUNT(*) FROM public.central_service_clients WHERE is_active = TRUE),
        'delivered_webhooks', (SELECT COUNT(*) FROM public.central_webhook_outbox WHERE status = 'DELIVERED'),
        'pending_or_failed_webhooks', (SELECT COUNT(*) FROM public.central_webhook_outbox WHERE status IN ('PENDING', 'RETRYING', 'DEAD_LETTER'))
    );
$function$;

CREATE OR REPLACE FUNCTION public.fn_identity_admin_list_orgs(
    p_org_type TEXT DEFAULT NULL,
    p_app_code TEXT DEFAULT NULL,
    p_status TEXT DEFAULT NULL,
    p_has_domain TEXT DEFAULT NULL,
    p_parent_org_id UUID DEFAULT NULL,
    p_search TEXT DEFAULT NULL,
    p_sort_by TEXT DEFAULT 'default',
    p_sort_dir TEXT DEFAULT 'ASC',
    p_limit INT DEFAULT 25,
    p_offset INT DEFAULT 0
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
    v_dom TEXT := NULLIF(LOWER(TRIM(COALESCE(p_has_domain, ''))), '');
    v_search TEXT := NULLIF(LOWER(TRIM(COALESCE(p_search, ''))), '');
    v_lim INT := GREATEST(1, LEAST(COALESCE(p_limit, 25), 500));
    v_off INT := GREATEST(0, COALESCE(p_offset, 0));
    v_items JSONB := '[]'::jsonb;
    v_total BIGINT := 0;
BEGIN
    SELECT COUNT(*)
    INTO v_total
    FROM public.central_organizations o
    LEFT JOIN public.central_organizations p ON p.id = o.parent_org_id
    WHERE o.deleted_at IS NULL
      AND (v_type IS NULL OR v_type = 'ALL' OR UPPER(o.org_type) = v_type)
      AND (v_app IS NULL OR v_app = 'all' OR LOWER(o.app_code) = v_app)
      AND (v_status IS NULL OR v_status = 'all' OR LOWER(o.status) = v_status)
      AND (v_dom IS NULL OR v_dom = 'all'
           OR (v_dom = 'bound' AND NULLIF(TRIM(COALESCE(o.primary_domain, '')), '') IS NOT NULL)
           OR (v_dom = 'unbound' AND NULLIF(TRIM(COALESCE(o.primary_domain, '')), '') IS NULL))
      AND (p_parent_org_id IS NULL OR o.parent_org_id = p_parent_org_id)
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
            o.org_type,
            o.app_code,
            o.name,
            o.code,
            o.status,
            o.primary_domain,
            o.owner_email,
            o.owner_name,
            o.webhook_url,
            o.product_api_base_url,
            o.allow_shared_sms_relay,
            o.created_at,
            o.updated_at,
            (SELECT COUNT(*) FROM public.central_organization_domains d WHERE d.org_id = o.id AND d.is_active = TRUE) AS domain_count,
            (SELECT COUNT(*) FROM public.central_identity_memberships m WHERE m.org_id = o.id AND LOWER(m.status) = 'active') AS member_count,
            (SELECT COUNT(*) FROM public.payment_bridge_devices pb WHERE COALESCE(pb.org_id, pb.institute_id) = o.id) AS payment_terminal_count,
            (SELECT COUNT(*) FROM public.sms_gateway_devices sg WHERE COALESCE(sg.org_id, sg.institute_id) = o.id) AS sms_gateway_count
        FROM public.central_organizations o
        LEFT JOIN public.central_organizations p ON p.id = o.parent_org_id
        WHERE o.deleted_at IS NULL
          AND (v_type IS NULL OR v_type = 'ALL' OR UPPER(o.org_type) = v_type)
          AND (v_app IS NULL OR v_app = 'all' OR LOWER(o.app_code) = v_app)
          AND (v_status IS NULL OR v_status = 'all' OR LOWER(o.status) = v_status)
          AND (v_dom IS NULL OR v_dom = 'all'
               OR (v_dom = 'bound' AND NULLIF(TRIM(COALESCE(o.primary_domain, '')), '') IS NOT NULL)
               OR (v_dom = 'unbound' AND NULLIF(TRIM(COALESCE(o.primary_domain, '')), '') IS NULL))
          AND (p_parent_org_id IS NULL OR o.parent_org_id = p_parent_org_id)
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
                + (SELECT COUNT(*) FROM public.central_identity_memberships m WHERE m.org_id = o.id AND LOWER(m.status) = 'active')
                + (SELECT COUNT(*) FROM public.payment_bridge_devices pb WHERE COALESCE(pb.org_id, pb.institute_id) = o.id)
                + (SELECT COUNT(*) FROM public.sms_gateway_devices sg WHERE COALESCE(sg.org_id, sg.institute_id) = o.id)
            END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb IN ('assets', 'domain_count') THEN
                (SELECT COUNT(*) FROM public.central_organization_domains d WHERE d.org_id = o.id AND d.is_active = TRUE)
                + (SELECT COUNT(*) FROM public.central_identity_memberships m WHERE m.org_id = o.id AND LOWER(m.status) = 'active')
                + (SELECT COUNT(*) FROM public.payment_bridge_devices pb WHERE COALESCE(pb.org_id, pb.institute_id) = o.id)
                + (SELECT COUNT(*) FROM public.sms_gateway_devices sg WHERE COALESCE(sg.org_id, sg.institute_id) = o.id)
            END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'created_at' THEN o.created_at END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'created_at' THEN o.created_at END DESC NULLS LAST,
            CASE o.org_type WHEN 'COMPANY_HQ' THEN 0 WHEN 'PARTNER' THEN 1 WHEN 'INSTITUTE' THEN 2 ELSE 3 END,
            LOWER(COALESCE(o.name, '')) ASC
        LIMIT v_lim OFFSET v_off
    ) t;

    RETURN jsonb_build_object('items', v_items, 'total', v_total);
END;
$function$;

CREATE OR REPLACE FUNCTION public.fn_identity_admin_list_users(
    p_org_id UUID DEFAULT NULL,
    p_status TEXT DEFAULT NULL,
    p_mfa_filter TEXT DEFAULT NULL,
    p_session_filter TEXT DEFAULT NULL,
    p_search TEXT DEFAULT NULL,
    p_sort_by TEXT DEFAULT 'last_login_at',
    p_sort_dir TEXT DEFAULT 'DESC',
    p_limit INT DEFAULT 25,
    p_offset INT DEFAULT 0
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
AS $function$
DECLARE
    v_sb TEXT := COALESCE(NULLIF(LOWER(TRIM(COALESCE(p_sort_by, ''))), ''), 'last_login_at');
    v_sd TEXT := CASE WHEN UPPER(TRIM(COALESCE(p_sort_dir, 'DESC'))) = 'ASC' THEN 'ASC' ELSE 'DESC' END;
    v_status TEXT := NULLIF(LOWER(TRIM(COALESCE(p_status, ''))), '');
    v_mfa TEXT := NULLIF(LOWER(TRIM(COALESCE(p_mfa_filter, ''))), '');
    v_sess TEXT := NULLIF(LOWER(TRIM(COALESCE(p_session_filter, ''))), '');
    v_search TEXT := NULLIF(LOWER(TRIM(COALESCE(p_search, ''))), '');
    v_lim INT := GREATEST(1, LEAST(COALESCE(p_limit, 25), 500));
    v_off INT := GREATEST(0, COALESCE(p_offset, 0));
    v_items JSONB := '[]'::jsonb;
    v_total BIGINT := 0;
BEGIN
    SELECT COUNT(*)
    INTO v_total
    FROM public.central_identities ci
    WHERE ci.deleted_at IS NULL
      AND (p_org_id IS NULL OR EXISTS (
          SELECT 1 FROM public.central_identity_memberships m2
          WHERE m2.identity_id = ci.id AND m2.org_id = p_org_id
      ))
      AND (v_status IS NULL OR v_status = 'all' OR LOWER(ci.status) = v_status)
      AND (v_mfa IS NULL OR v_mfa = 'all'
           OR (v_mfa = 'enabled' AND ci.mfa_enabled = TRUE)
           OR (v_mfa = 'disabled' AND ci.mfa_enabled = FALSE))
      AND (v_sess IS NULL OR v_sess = 'all'
           OR (v_sess = 'active_only' AND EXISTS (
               SELECT 1 FROM public.central_sessions s
               WHERE s.identity_id = ci.id AND s.is_revoked = FALSE AND s.expires_at > NOW()
           ))
           OR (v_sess = 'none' AND NOT EXISTS (
               SELECT 1 FROM public.central_sessions s
               WHERE s.identity_id = ci.id AND s.is_revoked = FALSE AND s.expires_at > NOW()
           )))
      AND (v_search IS NULL
           OR LOWER(COALESCE(ci.email, '')) LIKE '%' || v_search || '%'
           OR LOWER(COALESCE(ci.full_name, '')) LIKE '%' || v_search || '%'
           OR LOWER(COALESCE(ci.phone, '')) LIKE '%' || v_search || '%');

    SELECT COALESCE(jsonb_agg(row_to_json(t)::jsonb), '[]'::jsonb)
    INTO v_items
    FROM (
        SELECT
            ci.id::text AS id,
            ci.email,
            ci.full_name,
            ci.phone,
            ci.mfa_enabled,
            ci.source_stack,
            ci.status,
            ci.last_login_at,
            ci.created_at,
            COALESCE((
                SELECT jsonb_agg(jsonb_build_object(
                    'org_id', o.id::text,
                    'org_name', o.name,
                    'org_type', o.org_type,
                    'org_domain', o.primary_domain,
                    'role_code', m.role_code,
                    'portal_scope', m.portal_scope,
                    'app_code', m.app_code
                ))
                FROM public.central_identity_memberships m
                JOIN public.central_organizations o ON o.id = m.org_id
                WHERE m.identity_id = ci.id AND o.deleted_at IS NULL
            ), '[]'::jsonb) AS memberships,
            (SELECT COUNT(*) FROM public.central_identity_memberships m3
             JOIN public.central_organizations o3 ON o3.id = m3.org_id
             WHERE m3.identity_id = ci.id AND o3.deleted_at IS NULL) AS membership_count,
            (SELECT COUNT(*) FROM public.central_sessions s
             WHERE s.identity_id = ci.id AND s.is_revoked = FALSE AND s.expires_at > NOW()) AS active_sessions
        FROM public.central_identities ci
        WHERE ci.deleted_at IS NULL
          AND (p_org_id IS NULL OR EXISTS (
              SELECT 1 FROM public.central_identity_memberships m2
              WHERE m2.identity_id = ci.id AND m2.org_id = p_org_id
          ))
          AND (v_status IS NULL OR v_status = 'all' OR LOWER(ci.status) = v_status)
          AND (v_mfa IS NULL OR v_mfa = 'all'
               OR (v_mfa = 'enabled' AND ci.mfa_enabled = TRUE)
               OR (v_mfa = 'disabled' AND ci.mfa_enabled = FALSE))
          AND (v_sess IS NULL OR v_sess = 'all'
               OR (v_sess = 'active_only' AND EXISTS (
                   SELECT 1 FROM public.central_sessions s
                   WHERE s.identity_id = ci.id AND s.is_revoked = FALSE AND s.expires_at > NOW()
               ))
               OR (v_sess = 'none' AND NOT EXISTS (
                   SELECT 1 FROM public.central_sessions s
                   WHERE s.identity_id = ci.id AND s.is_revoked = FALSE AND s.expires_at > NOW()
               )))
          AND (v_search IS NULL
               OR LOWER(COALESCE(ci.email, '')) LIKE '%' || v_search || '%'
               OR LOWER(COALESCE(ci.full_name, '')) LIKE '%' || v_search || '%'
               OR LOWER(COALESCE(ci.phone, '')) LIKE '%' || v_search || '%')
        ORDER BY
            CASE WHEN v_sd = 'ASC' AND v_sb = 'full_name' THEN LOWER(COALESCE(ci.full_name, ci.email, '')) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'full_name' THEN LOWER(COALESCE(ci.full_name, ci.email, '')) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'email' THEN LOWER(COALESCE(ci.email, '')) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'email' THEN LOWER(COALESCE(ci.email, '')) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'membership_count' THEN
                (SELECT COUNT(*) FROM public.central_identity_memberships m3
                 JOIN public.central_organizations o3 ON o3.id = m3.org_id
                 WHERE m3.identity_id = ci.id AND o3.deleted_at IS NULL) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'membership_count' THEN
                (SELECT COUNT(*) FROM public.central_identity_memberships m3
                 JOIN public.central_organizations o3 ON o3.id = m3.org_id
                 WHERE m3.identity_id = ci.id AND o3.deleted_at IS NULL) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'mfa_enabled' THEN ci.mfa_enabled::int END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'mfa_enabled' THEN ci.mfa_enabled::int END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'status' THEN LOWER(COALESCE(ci.status, '')) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'status' THEN LOWER(COALESCE(ci.status, '')) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'active_sessions' THEN
                (SELECT COUNT(*) FROM public.central_sessions s
                 WHERE s.identity_id = ci.id AND s.is_revoked = FALSE AND s.expires_at > NOW()) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'active_sessions' THEN
                (SELECT COUNT(*) FROM public.central_sessions s
                 WHERE s.identity_id = ci.id AND s.is_revoked = FALSE AND s.expires_at > NOW()) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'last_login_at' THEN ci.last_login_at END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'last_login_at' THEN ci.last_login_at END DESC NULLS LAST,
            ci.last_login_at DESC NULLS LAST, ci.created_at DESC
        LIMIT v_lim OFFSET v_off
    ) t;

    RETURN jsonb_build_object('items', v_items, 'total', v_total);
END;
$function$;

CREATE OR REPLACE FUNCTION public.fn_identity_admin_list_service_clients(
    p_app_type TEXT DEFAULT NULL,
    p_is_active TEXT DEFAULT NULL,
    p_search TEXT DEFAULT NULL,
    p_sort_by TEXT DEFAULT 'name',
    p_sort_dir TEXT DEFAULT 'ASC',
    p_limit INT DEFAULT 25,
    p_offset INT DEFAULT 0
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
AS $function$
DECLARE
    v_sb TEXT := COALESCE(NULLIF(LOWER(TRIM(COALESCE(p_sort_by, ''))), ''), 'name');
    v_sd TEXT := CASE WHEN UPPER(TRIM(COALESCE(p_sort_dir, 'ASC'))) = 'DESC' THEN 'DESC' ELSE 'ASC' END;
    v_app TEXT := NULLIF(LOWER(TRIM(COALESCE(p_app_type, ''))), '');
    v_act TEXT := NULLIF(LOWER(TRIM(COALESCE(p_is_active, ''))), '');
    v_search TEXT := NULLIF(LOWER(TRIM(COALESCE(p_search, ''))), '');
    v_lim INT := GREATEST(1, LEAST(COALESCE(p_limit, 25), 500));
    v_off INT := GREATEST(0, COALESCE(p_offset, 0));
    v_items JSONB := '[]'::jsonb;
    v_total BIGINT := 0;
BEGIN
    SELECT COUNT(*) INTO v_total
    FROM public.central_service_clients c
    WHERE (v_app IS NULL OR v_app = 'all' OR LOWER(c.app_type) = v_app)
      AND (v_act IS NULL OR v_act = 'all'
           OR (v_act IN ('active', 'true') AND c.is_active = TRUE)
           OR (v_act IN ('inactive', 'false') AND c.is_active = FALSE))
      AND (v_search IS NULL
           OR LOWER(c.client_code) LIKE '%' || v_search || '%'
           OR LOWER(c.name) LIKE '%' || v_search || '%'
           OR LOWER(COALESCE(c.base_url, '')) LIKE '%' || v_search || '%');

    SELECT COALESCE(jsonb_agg(row_to_json(t)::jsonb), '[]'::jsonb)
    INTO v_items
    FROM (
        SELECT c.id::text AS id, c.client_code, c.name, c.app_type, c.base_url, c.webhook_url, c.is_active, c.allowed_scopes, c.created_at
        FROM public.central_service_clients c
        WHERE (v_app IS NULL OR v_app = 'all' OR LOWER(c.app_type) = v_app)
          AND (v_act IS NULL OR v_act = 'all'
               OR (v_act IN ('active', 'true') AND c.is_active = TRUE)
               OR (v_act IN ('inactive', 'false') AND c.is_active = FALSE))
          AND (v_search IS NULL
               OR LOWER(c.client_code) LIKE '%' || v_search || '%'
               OR LOWER(c.name) LIKE '%' || v_search || '%'
               OR LOWER(COALESCE(c.base_url, '')) LIKE '%' || v_search || '%')
        ORDER BY
            CASE WHEN v_sd = 'ASC' AND v_sb = 'name' THEN LOWER(c.name) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'name' THEN LOWER(c.name) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'client_code' THEN LOWER(c.client_code) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'client_code' THEN LOWER(c.client_code) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'app_type' THEN LOWER(c.app_type) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'app_type' THEN LOWER(c.app_type) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'is_active' THEN c.is_active::int END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'is_active' THEN c.is_active::int END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'created_at' THEN c.created_at END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'created_at' THEN c.created_at END DESC NULLS LAST,
            c.app_type ASC, c.name ASC
        LIMIT v_lim OFFSET v_off
    ) t;

    RETURN jsonb_build_object('items', v_items, 'total', v_total);
END;
$function$;

CREATE OR REPLACE FUNCTION public.fn_identity_admin_list_webhook_outbox(
    p_org_id UUID DEFAULT NULL,
    p_status TEXT DEFAULT NULL,
    p_event_type TEXT DEFAULT NULL,
    p_target_service TEXT DEFAULT NULL,
    p_event_prefix TEXT DEFAULT NULL,
    p_search TEXT DEFAULT NULL,
    p_sort_by TEXT DEFAULT 'created_at',
    p_sort_dir TEXT DEFAULT 'DESC',
    p_limit INT DEFAULT 25,
    p_offset INT DEFAULT 0
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
AS $function$
DECLARE
    v_sb TEXT := COALESCE(NULLIF(LOWER(TRIM(COALESCE(p_sort_by, ''))), ''), 'created_at');
    v_sd TEXT := CASE WHEN UPPER(TRIM(COALESCE(p_sort_dir, 'DESC'))) = 'ASC' THEN 'ASC' ELSE 'DESC' END;
    v_status TEXT := NULLIF(UPPER(TRIM(COALESCE(p_status, ''))), '');
    v_evt TEXT := NULLIF(LOWER(TRIM(COALESCE(p_event_type, ''))), '');
    v_svc TEXT := NULLIF(LOWER(TRIM(COALESCE(p_target_service, ''))), '');
    v_pref TEXT := NULLIF(UPPER(TRIM(COALESCE(p_event_prefix, ''))), '');
    v_search TEXT := NULLIF(LOWER(TRIM(COALESCE(p_search, ''))), '');
    v_lim INT := GREATEST(1, LEAST(COALESCE(p_limit, 25), 500));
    v_off INT := GREATEST(0, COALESCE(p_offset, 0));
    v_items JSONB := '[]'::jsonb;
    v_total BIGINT := 0;
BEGIN
    SELECT COUNT(*) INTO v_total
    FROM public.central_webhook_outbox w
    LEFT JOIN public.central_organizations o ON o.id = w.org_id
    WHERE (p_org_id IS NULL OR w.org_id = p_org_id)
      AND (v_status IS NULL OR v_status = 'ALL' OR UPPER(w.status) = v_status)
      AND (v_pref IS NULL OR UPPER(w.event_type) LIKE v_pref || '%')
      AND (v_evt IS NULL OR v_evt = 'all' OR LOWER(w.event_type) LIKE '%' || v_evt || '%')
      AND (v_svc IS NULL OR v_svc = 'all' OR LOWER(w.target_service) = v_svc)
      AND (v_search IS NULL
           OR LOWER(w.event_type) LIKE '%' || v_search || '%'
           OR LOWER(COALESCE(w.target_url, '')) LIKE '%' || v_search || '%'
           OR LOWER(COALESCE(o.name, '')) LIKE '%' || v_search || '%'
           OR LOWER(COALESCE(w.target_service, '')) LIKE '%' || v_search || '%');

    SELECT COALESCE(jsonb_agg(row_to_json(t)::jsonb), '[]'::jsonb)
    INTO v_items
    FROM (
        SELECT w.id::text AS id, w.org_id::text AS org_id, o.name AS org_name,
               w.target_service, w.event_type, w.target_url, w.status,
               w.attempts, w.max_attempts, w.last_http_status, w.last_error,
               w.next_retry_at, w.delivered_at, w.created_at
        FROM public.central_webhook_outbox w
        LEFT JOIN public.central_organizations o ON o.id = w.org_id
        WHERE (p_org_id IS NULL OR w.org_id = p_org_id)
          AND (v_status IS NULL OR v_status = 'ALL' OR UPPER(w.status) = v_status)
          AND (v_pref IS NULL OR UPPER(w.event_type) LIKE v_pref || '%')
          AND (v_evt IS NULL OR v_evt = 'all' OR LOWER(w.event_type) LIKE '%' || v_evt || '%')
          AND (v_svc IS NULL OR v_svc = 'all' OR LOWER(w.target_service) = v_svc)
          AND (v_search IS NULL
               OR LOWER(w.event_type) LIKE '%' || v_search || '%'
               OR LOWER(COALESCE(w.target_url, '')) LIKE '%' || v_search || '%'
               OR LOWER(COALESCE(o.name, '')) LIKE '%' || v_search || '%'
               OR LOWER(COALESCE(w.target_service, '')) LIKE '%' || v_search || '%')
        ORDER BY
            CASE WHEN v_sd = 'ASC' AND v_sb = 'event_type' THEN LOWER(w.event_type) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'event_type' THEN LOWER(w.event_type) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'org_name' THEN LOWER(COALESCE(o.name, '')) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'org_name' THEN LOWER(COALESCE(o.name, '')) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'target_service' THEN LOWER(COALESCE(w.target_service, '')) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'target_service' THEN LOWER(COALESCE(w.target_service, '')) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'status' THEN LOWER(w.status) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'status' THEN LOWER(w.status) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'attempts' THEN w.attempts END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'attempts' THEN w.attempts END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'created_at' THEN w.created_at END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'created_at' THEN w.created_at END DESC NULLS LAST,
            w.created_at DESC
        LIMIT v_lim OFFSET v_off
    ) t;

    RETURN jsonb_build_object('items', v_items, 'total', v_total);
END;
$function$;

-- 2. PAYMENT BRIDGE HUB STORED FUNCTIONS
CREATE OR REPLACE FUNCTION public.fn_master_pb_overview(p_org_id UUID DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
AS $function$
DECLARE
    v_devs JSONB;
    v_notifs JSONB;
    v_intents JSONB;
    v_wh JSONB;
BEGIN
    SELECT jsonb_build_object(
        'total_devices', COUNT(*),
        'online_devices', COUNT(*) FILTER (WHERE is_online = TRUE AND status = 'ACTIVE'),
        'permission_ready_devices', COUNT(*) FILTER (WHERE notification_access_granted = TRUE)
    ) INTO v_devs
    FROM public.payment_bridge_devices
    WHERE p_org_id IS NULL OR COALESCE(org_id, institute_id) = p_org_id;

    SELECT jsonb_build_object(
        'total_notifications', COUNT(*),
        'notifications_24h', COUNT(*) FILTER (WHERE created_at >= NOW() - INTERVAL '24 hours'),
        'matched_count', COUNT(*) FILTER (WHERE candidate_match_status = 'MATCHED_CANDIDATE'),
        'review_required_count', COUNT(*) FILTER (WHERE candidate_match_status = 'REVIEW_REQUIRED'),
        'unmatched_count', COUNT(*) FILTER (WHERE candidate_match_status = 'UNMATCHED')
    ) INTO v_notifs
    FROM public.payment_notification_events
    WHERE p_org_id IS NULL OR COALESCE(org_id, institute_id) = p_org_id;

    SELECT jsonb_build_object(
        'total_intents', COUNT(*),
        'pending_intents', COUNT(*) FILTER (WHERE status = 'PENDING'),
        'settled_intents', COUNT(*) FILTER (WHERE status = 'VERIFIED_SUCCESS'),
        'settled_paise', COALESCE(SUM(total_amount_paise) FILTER (WHERE status = 'VERIFIED_SUCCESS'), 0)
    ) INTO v_intents
    FROM public.payment_intents
    WHERE p_org_id IS NULL OR COALESCE(org_id, institute_id) = p_org_id;

    SELECT jsonb_build_object(
        'delivered', COUNT(*) FILTER (WHERE event_type LIKE 'PAYMENT_%' AND status = 'DELIVERED'),
        'pending_or_failed', COUNT(*) FILTER (WHERE event_type LIKE 'PAYMENT_%' AND status IN ('PENDING', 'RETRYING', 'DEAD_LETTER'))
    ) INTO v_wh
    FROM public.central_webhook_outbox
    WHERE p_org_id IS NULL OR org_id = p_org_id;

    RETURN jsonb_build_object(
        'devices', COALESCE(v_devs, '{}'::jsonb),
        'notifications', COALESCE(v_notifs, '{}'::jsonb),
        'intents', COALESCE(v_intents, '{}'::jsonb),
        'webhooks', COALESCE(v_wh, '{}'::jsonb)
    );
END;
$function$;

CREATE OR REPLACE FUNCTION public.fn_master_pb_list_devices(
    p_org_id UUID DEFAULT NULL,
    p_status TEXT DEFAULT NULL,
    p_access_granted TEXT DEFAULT NULL,
    p_search TEXT DEFAULT NULL,
    p_sort_by TEXT DEFAULT 'is_online',
    p_sort_dir TEXT DEFAULT 'DESC',
    p_limit INT DEFAULT 25,
    p_offset INT DEFAULT 0
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
AS $function$
DECLARE
    v_sb TEXT := COALESCE(NULLIF(LOWER(TRIM(COALESCE(p_sort_by, ''))), ''), 'is_online');
    v_sd TEXT := CASE WHEN UPPER(TRIM(COALESCE(p_sort_dir, 'DESC'))) = 'ASC' THEN 'ASC' ELSE 'DESC' END;
    v_status TEXT := NULLIF(UPPER(TRIM(COALESCE(p_status, ''))), '');
    v_acc TEXT := NULLIF(LOWER(TRIM(COALESCE(p_access_granted, ''))), '');
    v_search TEXT := NULLIF(LOWER(TRIM(COALESCE(p_search, ''))), '');
    v_lim INT := GREATEST(1, LEAST(COALESCE(p_limit, 25), 500));
    v_off INT := GREATEST(0, COALESCE(p_offset, 0));
    v_items JSONB := '[]'::jsonb;
    v_total BIGINT := 0;
BEGIN
    SELECT COUNT(*) INTO v_total
    FROM public.payment_bridge_devices d
    LEFT JOIN public.central_organizations co ON co.id = COALESCE(d.org_id, d.institute_id)
    LEFT JOIN public.institutes s ON s.id = d.institute_id
    WHERE (p_org_id IS NULL OR COALESCE(d.org_id, d.institute_id) = p_org_id)
      AND (v_status IS NULL OR v_status = 'ALL'
           OR (v_status = 'ONLINE' AND d.is_online = TRUE)
           OR (v_status = 'OFFLINE' AND d.is_online = FALSE)
           OR (v_status NOT IN ('ONLINE', 'OFFLINE') AND UPPER(d.status) = v_status))
      AND (v_acc IS NULL OR v_acc = 'all'
           OR (v_acc IN ('granted', 'ok', 'true') AND d.notification_access_granted = TRUE)
           OR (v_acc IN ('missing', 'false') AND d.notification_access_granted = FALSE))
      AND (v_search IS NULL
           OR LOWER(d.device_id) LIKE '%' || v_search || '%'
           OR LOWER(d.device_name) LIKE '%' || v_search || '%'
           OR LOWER(COALESCE(d.model, '')) LIKE '%' || v_search || '%'
           OR LOWER(COALESCE(co.name, s.name, '')) LIKE '%' || v_search || '%');

    SELECT COALESCE(jsonb_agg(row_to_json(t)::jsonb), '[]'::jsonb)
    INTO v_items
    FROM (
        SELECT d.id::text AS id, d.device_id, d.device_name, d.model, d.android_version, d.app_version,
               d.status, d.is_online, d.battery_level, d.listener_service_running,
               d.notification_access_granted, d.last_heartbeat_at, d.last_sync_at, d.created_at,
               COALESCE(d.org_id, d.institute_id)::text AS org_id,
               COALESCE(co.name, s.name, 'Organization') AS org_name,
               COALESCE(co.org_type, 'INSTITUTE') AS org_type
        FROM public.payment_bridge_devices d
        LEFT JOIN public.central_organizations co ON co.id = COALESCE(d.org_id, d.institute_id)
        LEFT JOIN public.institutes s ON s.id = d.institute_id
        WHERE (p_org_id IS NULL OR COALESCE(d.org_id, d.institute_id) = p_org_id)
          AND (v_status IS NULL OR v_status = 'ALL'
               OR (v_status = 'ONLINE' AND d.is_online = TRUE)
               OR (v_status = 'OFFLINE' AND d.is_online = FALSE)
               OR (v_status NOT IN ('ONLINE', 'OFFLINE') AND UPPER(d.status) = v_status))
          AND (v_acc IS NULL OR v_acc = 'all'
               OR (v_acc IN ('granted', 'ok', 'true') AND d.notification_access_granted = TRUE)
               OR (v_acc IN ('missing', 'false') AND d.notification_access_granted = FALSE))
          AND (v_search IS NULL
               OR LOWER(d.device_id) LIKE '%' || v_search || '%'
               OR LOWER(d.device_name) LIKE '%' || v_search || '%'
               OR LOWER(COALESCE(d.model, '')) LIKE '%' || v_search || '%'
               OR LOWER(COALESCE(co.name, s.name, '')) LIKE '%' || v_search || '%')
        ORDER BY
            CASE WHEN v_sd = 'ASC' AND v_sb = 'device_name' THEN LOWER(d.device_name) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'device_name' THEN LOWER(d.device_name) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'org_name' THEN LOWER(COALESCE(co.name, s.name, '')) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'org_name' THEN LOWER(COALESCE(co.name, s.name, '')) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'is_online' THEN d.is_online::int END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'is_online' THEN d.is_online::int END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'battery_level' THEN COALESCE(d.battery_level, 0) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'battery_level' THEN COALESCE(d.battery_level, 0) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'last_heartbeat_at' THEN d.last_heartbeat_at END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'last_heartbeat_at' THEN d.last_heartbeat_at END DESC NULLS LAST,
            d.is_online DESC, d.last_heartbeat_at DESC NULLS LAST, d.created_at DESC
        LIMIT v_lim OFFSET v_off
    ) t;

    RETURN jsonb_build_object('items', v_items, 'total', v_total);
END;
$function$;

CREATE OR REPLACE FUNCTION public.fn_master_pb_list_notifications(
    p_org_id UUID DEFAULT NULL,
    p_match_status TEXT DEFAULT NULL,
    p_source_app TEXT DEFAULT NULL,
    p_search TEXT DEFAULT NULL,
    p_sort_by TEXT DEFAULT 'created_at',
    p_sort_dir TEXT DEFAULT 'DESC',
    p_limit INT DEFAULT 25,
    p_offset INT DEFAULT 0
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
AS $function$
DECLARE
    v_sb TEXT := COALESCE(NULLIF(LOWER(TRIM(COALESCE(p_sort_by, ''))), ''), 'created_at');
    v_sd TEXT := CASE WHEN UPPER(TRIM(COALESCE(p_sort_dir, 'DESC'))) = 'ASC' THEN 'ASC' ELSE 'DESC' END;
    v_ms TEXT := NULLIF(UPPER(TRIM(COALESCE(p_match_status, ''))), '');
    v_src TEXT := NULLIF(LOWER(TRIM(COALESCE(p_source_app, ''))), '');
    v_search TEXT := NULLIF(LOWER(TRIM(COALESCE(p_search, ''))), '');
    v_lim INT := GREATEST(1, LEAST(COALESCE(p_limit, 25), 500));
    v_off INT := GREATEST(0, COALESCE(p_offset, 0));
    v_items JSONB := '[]'::jsonb;
    v_total BIGINT := 0;
BEGIN
    SELECT COUNT(*) INTO v_total
    FROM public.payment_notification_events e
    LEFT JOIN public.central_organizations co ON co.id = COALESCE(e.org_id, e.institute_id)
    LEFT JOIN public.institutes s ON s.id = e.institute_id
    LEFT JOIN public.payment_intents pi ON pi.id = e.matched_intent_id
    WHERE (p_org_id IS NULL OR COALESCE(e.org_id, e.institute_id) = p_org_id)
      AND (v_ms IS NULL OR v_ms = 'ALL' OR UPPER(e.candidate_match_status) = v_ms)
      AND (v_src IS NULL OR v_src = 'all' OR LOWER(e.source_app) LIKE '%' || v_src || '%')
      AND (v_search IS NULL
           OR LOWER(COALESCE(e.sender_name, '')) LIKE '%' || v_search || '%'
           OR LOWER(COALESCE(e.transaction_reference, '')) LIKE '%' || v_search || '%'
           OR LOWER(COALESCE(e.source_app, '')) LIKE '%' || v_search || '%'
           OR LOWER(COALESCE(co.name, s.name, '')) LIKE '%' || v_search || '%'
           OR LOWER(COALESCE(pi.receipt_number, pi.intent_reference, '')) LIKE '%' || v_search || '%');

    SELECT COALESCE(jsonb_agg(row_to_json(t)::jsonb), '[]'::jsonb)
    INTO v_items
    FROM (
        SELECT e.id::text AS id, e.event_uuid, e.source_app, e.event_type, e.amount_paise,
               e.sender_name, e.masked_sender_identifier, e.transaction_reference,
               e.candidate_match_status, e.parsing_status, e.notification_timestamp, e.created_at,
               COALESCE(e.org_id, e.institute_id)::text AS org_id,
               COALESCE(co.name, s.name, 'Organization') AS org_name,
               pi.intent_reference, pi.status AS intent_status, pi.receipt_number
        FROM public.payment_notification_events e
        LEFT JOIN public.central_organizations co ON co.id = COALESCE(e.org_id, e.institute_id)
        LEFT JOIN public.institutes s ON s.id = e.institute_id
        LEFT JOIN public.payment_intents pi ON pi.id = e.matched_intent_id
        WHERE (p_org_id IS NULL OR COALESCE(e.org_id, e.institute_id) = p_org_id)
          AND (v_ms IS NULL OR v_ms = 'ALL' OR UPPER(e.candidate_match_status) = v_ms)
          AND (v_src IS NULL OR v_src = 'all' OR LOWER(e.source_app) LIKE '%' || v_src || '%')
          AND (v_search IS NULL
               OR LOWER(COALESCE(e.sender_name, '')) LIKE '%' || v_search || '%'
               OR LOWER(COALESCE(e.transaction_reference, '')) LIKE '%' || v_search || '%'
               OR LOWER(COALESCE(e.source_app, '')) LIKE '%' || v_search || '%'
               OR LOWER(COALESCE(co.name, s.name, '')) LIKE '%' || v_search || '%'
               OR LOWER(COALESCE(pi.receipt_number, pi.intent_reference, '')) LIKE '%' || v_search || '%')
        ORDER BY
            CASE WHEN v_sd = 'ASC' AND v_sb = 'amount_paise' THEN e.amount_paise END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'amount_paise' THEN e.amount_paise END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'org_name' THEN LOWER(COALESCE(co.name, s.name, '')) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'org_name' THEN LOWER(COALESCE(co.name, s.name, '')) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'transaction_reference' THEN LOWER(COALESCE(e.transaction_reference, '')) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'transaction_reference' THEN LOWER(COALESCE(e.transaction_reference, '')) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'candidate_match_status' THEN LOWER(e.candidate_match_status) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'candidate_match_status' THEN LOWER(e.candidate_match_status) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'created_at' THEN e.created_at END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'created_at' THEN e.created_at END DESC NULLS LAST,
            e.created_at DESC
        LIMIT v_lim OFFSET v_off
    ) t;

    RETURN jsonb_build_object('items', v_items, 'total', v_total);
END;
$function$;

CREATE OR REPLACE FUNCTION public.fn_master_pb_list_intents(
    p_org_id UUID DEFAULT NULL,
    p_status TEXT DEFAULT NULL,
    p_entity_type TEXT DEFAULT NULL,
    p_source_app TEXT DEFAULT NULL,
    p_search TEXT DEFAULT NULL,
    p_sort_by TEXT DEFAULT 'created_at',
    p_sort_dir TEXT DEFAULT 'DESC',
    p_limit INT DEFAULT 25,
    p_offset INT DEFAULT 0
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
AS $function$
DECLARE
    v_sb TEXT := COALESCE(NULLIF(LOWER(TRIM(COALESCE(p_sort_by, ''))), ''), 'created_at');
    v_sd TEXT := CASE WHEN UPPER(TRIM(COALESCE(p_sort_dir, 'DESC'))) = 'ASC' THEN 'ASC' ELSE 'DESC' END;
    v_st TEXT := NULLIF(UPPER(TRIM(COALESCE(p_status, ''))), '');
    v_et TEXT := NULLIF(LOWER(TRIM(COALESCE(p_entity_type, ''))), '');
    v_src TEXT := NULLIF(LOWER(TRIM(COALESCE(p_source_app, ''))), '');
    v_search TEXT := NULLIF(LOWER(TRIM(COALESCE(p_search, ''))), '');
    v_lim INT := GREATEST(1, LEAST(COALESCE(p_limit, 25), 500));
    v_off INT := GREATEST(0, COALESCE(p_offset, 0));
    v_items JSONB := '[]'::jsonb;
    v_total BIGINT := 0;
BEGIN
    SELECT COUNT(*) INTO v_total
    FROM public.payment_intents pi
    LEFT JOIN public.central_organizations co ON co.id = COALESCE(pi.org_id, pi.institute_id)
    LEFT JOIN public.institutes s ON s.id = pi.institute_id
    WHERE (p_org_id IS NULL OR COALESCE(pi.org_id, pi.institute_id) = p_org_id)
      AND (v_st IS NULL OR v_st = 'ALL' OR UPPER(pi.status) = v_st)
      AND (v_et IS NULL OR v_et = 'all' OR LOWER(COALESCE(pi.entity_type, '')) = v_et)
      AND (v_src IS NULL OR v_src = 'all' OR LOWER(COALESCE(pi.source_app, '')) = v_src)
      AND (v_search IS NULL
           OR LOWER(pi.intent_reference) LIKE '%' || v_search || '%'
           OR LOWER(COALESCE(co.name, s.name, '')) LIKE '%' || v_search || '%'
           OR LOWER(COALESCE(pi.payer_name, '')) LIKE '%' || v_search || '%'
           OR LOWER(COALESCE(pi.entity_id, '')) LIKE '%' || v_search || '%'
           OR LOWER(COALESCE(pi.receipt_number, '')) LIKE '%' || v_search || '%');

    SELECT COALESCE(jsonb_agg(row_to_json(t)::jsonb), '[]'::jsonb)
    INTO v_items
    FROM (
        SELECT pi.id::text AS id, COALESCE(pi.org_id, pi.institute_id)::text AS org_id,
               COALESCE(co.name, s.name, 'Organization') AS org_name,
               pi.intent_reference, pi.base_amount_paise, pi.total_amount_paise, pi.unique_paise,
               pi.upi_vpa, pi.status, pi.utr_number, pi.receipt_number,
               pi.source_app, pi.entity_type, pi.entity_id, pi.payer_name,
               pi.paid_at, pi.grace_expires_at, pi.created_at
        FROM public.payment_intents pi
        LEFT JOIN public.central_organizations co ON co.id = COALESCE(pi.org_id, pi.institute_id)
        LEFT JOIN public.institutes s ON s.id = pi.institute_id
        WHERE (p_org_id IS NULL OR COALESCE(pi.org_id, pi.institute_id) = p_org_id)
          AND (v_st IS NULL OR v_st = 'ALL' OR UPPER(pi.status) = v_st)
          AND (v_et IS NULL OR v_et = 'all' OR LOWER(COALESCE(pi.entity_type, '')) = v_et)
          AND (v_src IS NULL OR v_src = 'all' OR LOWER(COALESCE(pi.source_app, '')) = v_src)
          AND (v_search IS NULL
               OR LOWER(pi.intent_reference) LIKE '%' || v_search || '%'
               OR LOWER(COALESCE(co.name, s.name, '')) LIKE '%' || v_search || '%'
               OR LOWER(COALESCE(pi.payer_name, '')) LIKE '%' || v_search || '%'
               OR LOWER(COALESCE(pi.entity_id, '')) LIKE '%' || v_search || '%'
               OR LOWER(COALESCE(pi.receipt_number, '')) LIKE '%' || v_search || '%')
        ORDER BY
            CASE WHEN v_sd = 'ASC' AND v_sb = 'intent_reference' THEN LOWER(pi.intent_reference) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'intent_reference' THEN LOWER(pi.intent_reference) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'org_name' THEN LOWER(COALESCE(co.name, s.name, '')) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'org_name' THEN LOWER(COALESCE(co.name, s.name, '')) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'total_amount_paise' THEN pi.total_amount_paise END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'total_amount_paise' THEN pi.total_amount_paise END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'status' THEN LOWER(pi.status) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'status' THEN LOWER(pi.status) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'created_at' THEN pi.created_at END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'created_at' THEN pi.created_at END DESC NULLS LAST,
            pi.created_at DESC
        LIMIT v_lim OFFSET v_off
    ) t;

    RETURN jsonb_build_object('items', v_items, 'total', v_total);
END;
$function$;

-- 3. SMS GATEWAY HUB STORED FUNCTIONS
CREATE OR REPLACE FUNCTION public.fn_master_sms_overview(p_org_id UUID DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
AS $function$
DECLARE
    v_devs JSONB;
    v_sims JSONB;
    v_msgs JSONB;
    v_wh JSONB;
BEGIN
    SELECT jsonb_build_object(
        'total_devices', COUNT(*),
        'online_devices', COUNT(*) FILTER (WHERE is_online = TRUE AND status = 'ACTIVE'),
        'shared_relay_devices', COUNT(*) FILTER (WHERE allow_shared_relay = TRUE)
    ) INTO v_devs
    FROM public.sms_gateway_devices
    WHERE p_org_id IS NULL OR COALESCE(org_id, institute_id) = p_org_id;

    SELECT jsonb_build_object(
        'total_sims', COUNT(*),
        'active_send_sims', COUNT(*) FILTER (WHERE is_active = TRUE AND usage_mode <> 'RECEIVE_ONLY'),
        'total_sent', COALESCE(SUM(sent_count), 0),
        'total_received', COALESCE(SUM(received_count), 0),
        'total_failed', COALESCE(SUM(failed_count), 0)
    ) INTO v_sims
    FROM public.sms_gateway_sims
    WHERE p_org_id IS NULL OR COALESCE(org_id, institute_id) = p_org_id;

    SELECT jsonb_build_object(
        'total_messages', COUNT(*),
        'queued_or_active', COUNT(*) FILTER (WHERE status IN ('QUEUED', 'SCHEDULED', 'LEASED', 'SENDING')),
        'delivered_messages', COUNT(*) FILTER (WHERE status IN ('SENT', 'DELIVERED')),
        'failed_messages', COUNT(*) FILTER (WHERE status = 'FAILED')
    ) INTO v_msgs
    FROM public.sms_gateway_messages
    WHERE p_org_id IS NULL OR COALESCE(org_id, institute_id) = p_org_id;

    SELECT jsonb_build_object(
        'delivered', COUNT(*) FILTER (WHERE event_type LIKE 'SMS_%' AND status = 'DELIVERED'),
        'pending_or_failed', COUNT(*) FILTER (WHERE event_type LIKE 'SMS_%' AND status IN ('PENDING', 'RETRYING', 'DEAD_LETTER'))
    ) INTO v_wh
    FROM public.central_webhook_outbox
    WHERE p_org_id IS NULL OR org_id = p_org_id;

    RETURN jsonb_build_object(
        'devices', COALESCE(v_devs, '{}'::jsonb),
        'sims', COALESCE(v_sims, '{}'::jsonb),
        'messages', COALESCE(v_msgs, '{}'::jsonb),
        'webhooks', COALESCE(v_wh, '{}'::jsonb)
    );
END;
$function$;

CREATE OR REPLACE FUNCTION public.fn_master_sms_list_devices(
    p_org_id UUID DEFAULT NULL,
    p_online TEXT DEFAULT NULL,
    p_shared_relay TEXT DEFAULT NULL,
    p_search TEXT DEFAULT NULL,
    p_sort_by TEXT DEFAULT 'is_online',
    p_sort_dir TEXT DEFAULT 'DESC',
    p_limit INT DEFAULT 25,
    p_offset INT DEFAULT 0
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
AS $function$
DECLARE
    v_sb TEXT := COALESCE(NULLIF(LOWER(TRIM(COALESCE(p_sort_by, ''))), ''), 'is_online');
    v_sd TEXT := CASE WHEN UPPER(TRIM(COALESCE(p_sort_dir, 'DESC'))) = 'ASC' THEN 'ASC' ELSE 'DESC' END;
    v_on TEXT := NULLIF(LOWER(TRIM(COALESCE(p_online, ''))), '');
    v_sr TEXT := NULLIF(LOWER(TRIM(COALESCE(p_shared_relay, ''))), '');
    v_search TEXT := NULLIF(LOWER(TRIM(COALESCE(p_search, ''))), '');
    v_lim INT := GREATEST(1, LEAST(COALESCE(p_limit, 25), 500));
    v_off INT := GREATEST(0, COALESCE(p_offset, 0));
    v_items JSONB := '[]'::jsonb;
    v_total BIGINT := 0;
BEGIN
    SELECT COUNT(*) INTO v_total
    FROM public.sms_gateway_devices d
    LEFT JOIN public.central_organizations co ON co.id = COALESCE(d.org_id, d.institute_id)
    LEFT JOIN public.institutes s ON s.id = d.institute_id
    WHERE (p_org_id IS NULL OR COALESCE(d.org_id, d.institute_id) = p_org_id)
      AND (v_on IS NULL OR v_on = 'all'
           OR (v_on = 'online' AND d.is_online = TRUE)
           OR (v_on = 'offline' AND d.is_online = FALSE))
      AND (v_sr IS NULL OR v_sr = 'all'
           OR (v_sr IN ('enabled', 'true') AND d.allow_shared_relay = TRUE)
           OR (v_sr IN ('disabled', 'false') AND d.allow_shared_relay = FALSE))
      AND (v_search IS NULL
           OR LOWER(d.device_id) LIKE '%' || v_search || '%'
           OR LOWER(d.device_name) LIKE '%' || v_search || '%'
           OR LOWER(COALESCE(d.model, '')) LIKE '%' || v_search || '%'
           OR LOWER(COALESCE(co.name, s.name, '')) LIKE '%' || v_search || '%');

    SELECT COALESCE(jsonb_agg(row_to_json(t)::jsonb), '[]'::jsonb)
    INTO v_items
    FROM (
        SELECT d.id::text AS id, d.device_id, d.device_name, d.model, d.android_version, d.app_version,
               d.status, d.is_online, d.battery_level, d.network_type, d.allow_shared_relay,
               d.last_heartbeat_at, d.last_sync_at, d.created_at,
               COALESCE(d.org_id, d.institute_id)::text AS org_id,
               COALESCE(co.name, s.name, 'Organization') AS org_name,
               COALESCE(co.org_type, 'INSTITUTE') AS org_type,
               (SELECT COUNT(*) FROM public.sms_gateway_sims sm WHERE sm.device_id = d.device_id AND sm.is_active = TRUE) AS active_sims
        FROM public.sms_gateway_devices d
        LEFT JOIN public.central_organizations co ON co.id = COALESCE(d.org_id, d.institute_id)
        LEFT JOIN public.institutes s ON s.id = d.institute_id
        WHERE (p_org_id IS NULL OR COALESCE(d.org_id, d.institute_id) = p_org_id)
          AND (v_on IS NULL OR v_on = 'all'
               OR (v_on = 'online' AND d.is_online = TRUE)
               OR (v_on = 'offline' AND d.is_online = FALSE))
          AND (v_sr IS NULL OR v_sr = 'all'
               OR (v_sr IN ('enabled', 'true') AND d.allow_shared_relay = TRUE)
               OR (v_sr IN ('disabled', 'false') AND d.allow_shared_relay = FALSE))
          AND (v_search IS NULL
               OR LOWER(d.device_id) LIKE '%' || v_search || '%'
               OR LOWER(d.device_name) LIKE '%' || v_search || '%'
               OR LOWER(COALESCE(d.model, '')) LIKE '%' || v_search || '%'
               OR LOWER(COALESCE(co.name, s.name, '')) LIKE '%' || v_search || '%')
        ORDER BY
            CASE WHEN v_sd = 'ASC' AND v_sb = 'device_name' THEN LOWER(d.device_name) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'device_name' THEN LOWER(d.device_name) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'org_name' THEN LOWER(COALESCE(co.name, s.name, '')) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'org_name' THEN LOWER(COALESCE(co.name, s.name, '')) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'is_online' THEN d.is_online::int END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'is_online' THEN d.is_online::int END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'allow_shared_relay' THEN d.allow_shared_relay::int END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'allow_shared_relay' THEN d.allow_shared_relay::int END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'last_heartbeat_at' THEN d.last_heartbeat_at END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'last_heartbeat_at' THEN d.last_heartbeat_at END DESC NULLS LAST,
            d.is_online DESC, d.last_heartbeat_at DESC NULLS LAST
        LIMIT v_lim OFFSET v_off
    ) t;

    RETURN jsonb_build_object('items', v_items, 'total', v_total);
END;
$function$;

CREATE OR REPLACE FUNCTION public.fn_master_sms_list_sims(
    p_org_id UUID DEFAULT NULL,
    p_usage_mode TEXT DEFAULT NULL,
    p_is_active TEXT DEFAULT NULL,
    p_search TEXT DEFAULT NULL,
    p_sort_by TEXT DEFAULT 'is_active',
    p_sort_dir TEXT DEFAULT 'DESC',
    p_limit INT DEFAULT 25,
    p_offset INT DEFAULT 0
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
AS $function$
DECLARE
    v_sb TEXT := COALESCE(NULLIF(LOWER(TRIM(COALESCE(p_sort_by, ''))), ''), 'is_active');
    v_sd TEXT := CASE WHEN UPPER(TRIM(COALESCE(p_sort_dir, 'DESC'))) = 'ASC' THEN 'ASC' ELSE 'DESC' END;
    v_um TEXT := NULLIF(UPPER(TRIM(COALESCE(p_usage_mode, ''))), '');
    v_act TEXT := NULLIF(LOWER(TRIM(COALESCE(p_is_active, ''))), '');
    v_search TEXT := NULLIF(LOWER(TRIM(COALESCE(p_search, ''))), '');
    v_lim INT := GREATEST(1, LEAST(COALESCE(p_limit, 25), 500));
    v_off INT := GREATEST(0, COALESCE(p_offset, 0));
    v_items JSONB := '[]'::jsonb;
    v_total BIGINT := 0;
BEGIN
    SELECT COUNT(*) INTO v_total
    FROM public.sms_gateway_sims sm
    LEFT JOIN public.sms_gateway_devices d ON d.device_id = sm.device_id
    LEFT JOIN public.central_organizations co ON co.id = COALESCE(sm.org_id, sm.institute_id)
    LEFT JOIN public.institutes s ON s.id = sm.institute_id
    WHERE (p_org_id IS NULL OR COALESCE(sm.org_id, sm.institute_id) = p_org_id)
      AND (v_um IS NULL OR v_um = 'ALL' OR UPPER(sm.usage_mode) = v_um)
      AND (v_act IS NULL OR v_act = 'all'
           OR (v_act IN ('active', 'true') AND sm.is_active = TRUE)
           OR (v_act IN ('inactive', 'false') AND sm.is_active = FALSE))
      AND (v_search IS NULL
           OR LOWER(COALESCE(sm.phone_number, '')) LIKE '%' || v_search || '%'
           OR LOWER(COALESCE(sm.carrier_name, '')) LIKE '%' || v_search || '%'
           OR LOWER(COALESCE(d.device_name, '')) LIKE '%' || v_search || '%'
           OR LOWER(COALESCE(co.name, s.name, '')) LIKE '%' || v_search || '%');

    SELECT COALESCE(jsonb_agg(row_to_json(t)::jsonb), '[]'::jsonb)
    INTO v_items
    FROM (
        SELECT sm.id::text AS id, sm.device_id, d.device_name, d.is_online AS device_online,
               sm.subscription_id, sm.sim_slot_index, sm.carrier_name, sm.display_name,
               sm.phone_number, sm.sim_state, sm.is_active, sm.usage_mode,
               sm.signal_level, sm.sent_count, sm.received_count, sm.failed_count, sm.last_seen_at,
               COALESCE(sm.org_id, sm.institute_id)::text AS org_id,
               COALESCE(co.name, s.name, 'Organization') AS org_name
        FROM public.sms_gateway_sims sm
        LEFT JOIN public.sms_gateway_devices d ON d.device_id = sm.device_id
        LEFT JOIN public.central_organizations co ON co.id = COALESCE(sm.org_id, sm.institute_id)
        LEFT JOIN public.institutes s ON s.id = sm.institute_id
        WHERE (p_org_id IS NULL OR COALESCE(sm.org_id, sm.institute_id) = p_org_id)
          AND (v_um IS NULL OR v_um = 'ALL' OR UPPER(sm.usage_mode) = v_um)
          AND (v_act IS NULL OR v_act = 'all'
               OR (v_act IN ('active', 'true') AND sm.is_active = TRUE)
               OR (v_act IN ('inactive', 'false') AND sm.is_active = FALSE))
          AND (v_search IS NULL
               OR LOWER(COALESCE(sm.phone_number, '')) LIKE '%' || v_search || '%'
               OR LOWER(COALESCE(sm.carrier_name, '')) LIKE '%' || v_search || '%'
               OR LOWER(COALESCE(d.device_name, '')) LIKE '%' || v_search || '%'
               OR LOWER(COALESCE(co.name, s.name, '')) LIKE '%' || v_search || '%')
        ORDER BY
            CASE WHEN v_sd = 'ASC' AND v_sb = 'phone_number' THEN LOWER(COALESCE(sm.phone_number, '')) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'phone_number' THEN LOWER(COALESCE(sm.phone_number, '')) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'org_name' THEN LOWER(COALESCE(co.name, s.name, '')) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'org_name' THEN LOWER(COALESCE(co.name, s.name, '')) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'usage_mode' THEN LOWER(sm.usage_mode) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'usage_mode' THEN LOWER(sm.usage_mode) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'sent_count' THEN sm.sent_count END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'sent_count' THEN sm.sent_count END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'is_active' THEN sm.is_active::int END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'is_active' THEN sm.is_active::int END DESC NULLS LAST,
            sm.is_active DESC, sm.last_seen_at DESC
        LIMIT v_lim OFFSET v_off
    ) t;

    RETURN jsonb_build_object('items', v_items, 'total', v_total);
END;
$function$;

CREATE OR REPLACE FUNCTION public.fn_master_sms_list_messages(
    p_org_id UUID DEFAULT NULL,
    p_status TEXT DEFAULT NULL,
    p_direction TEXT DEFAULT NULL,
    p_priority TEXT DEFAULT NULL,
    p_search TEXT DEFAULT NULL,
    p_sort_by TEXT DEFAULT 'created_at',
    p_sort_dir TEXT DEFAULT 'DESC',
    p_limit INT DEFAULT 25,
    p_offset INT DEFAULT 0
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
AS $function$
DECLARE
    v_sb TEXT := COALESCE(NULLIF(LOWER(TRIM(COALESCE(p_sort_by, ''))), ''), 'created_at');
    v_sd TEXT := CASE WHEN UPPER(TRIM(COALESCE(p_sort_dir, 'DESC'))) = 'ASC' THEN 'ASC' ELSE 'DESC' END;
    v_st TEXT := NULLIF(UPPER(TRIM(COALESCE(p_status, ''))), '');
    v_dir TEXT := NULLIF(UPPER(TRIM(COALESCE(p_direction, ''))), '');
    v_pri TEXT := NULLIF(UPPER(TRIM(COALESCE(p_priority, ''))), '');
    v_search TEXT := NULLIF(LOWER(TRIM(COALESCE(p_search, ''))), '');
    v_lim INT := GREATEST(1, LEAST(COALESCE(p_limit, 25), 500));
    v_off INT := GREATEST(0, COALESCE(p_offset, 0));
    v_items JSONB := '[]'::jsonb;
    v_total BIGINT := 0;
BEGIN
    SELECT COUNT(*) INTO v_total
    FROM public.sms_gateway_messages m
    LEFT JOIN public.central_organizations co ON co.id = COALESCE(m.org_id, m.institute_id)
    LEFT JOIN public.institutes s ON s.id = m.institute_id
    WHERE (p_org_id IS NULL OR COALESCE(m.org_id, m.institute_id) = p_org_id)
      AND (v_st IS NULL OR v_st = 'ALL' OR UPPER(m.status) = v_st)
      AND (v_dir IS NULL OR v_dir = 'ALL' OR UPPER(m.direction) = v_dir)
      AND (v_pri IS NULL OR v_pri = 'ALL' OR UPPER(m.priority) = v_pri)
      AND (v_search IS NULL
           OR LOWER(m.recipient_number) LIKE '%' || v_search || '%'
           OR LOWER(m.message_body) LIKE '%' || v_search || '%'
           OR LOWER(COALESCE(co.name, s.name, '')) LIKE '%' || v_search || '%'
           OR LOWER(COALESCE(m.source_app, '')) LIKE '%' || v_search || '%');

    SELECT COALESCE(jsonb_agg(row_to_json(t)::jsonb), '[]'::jsonb)
    INTO v_items
    FROM (
        SELECT m.id::text AS id, m.message_uuid, m.device_id, m.direction, m.sender_number,
               m.recipient_number, m.message_body, m.encoding, m.segment_count,
               m.priority, m.status, m.source_app, m.external_queue_id::text AS external_queue_id,
               m.failure_reason, m.created_at, m.submitted_at, m.delivered_at,
               COALESCE(m.org_id, m.institute_id)::text AS org_id,
               COALESCE(co.name, s.name, 'Organization') AS org_name
        FROM public.sms_gateway_messages m
        LEFT JOIN public.central_organizations co ON co.id = COALESCE(m.org_id, m.institute_id)
        LEFT JOIN public.institutes s ON s.id = m.institute_id
        WHERE (p_org_id IS NULL OR COALESCE(m.org_id, m.institute_id) = p_org_id)
          AND (v_st IS NULL OR v_st = 'ALL' OR UPPER(m.status) = v_st)
          AND (v_dir IS NULL OR v_dir = 'ALL' OR UPPER(m.direction) = v_dir)
          AND (v_pri IS NULL OR v_pri = 'ALL' OR UPPER(m.priority) = v_pri)
          AND (v_search IS NULL
               OR LOWER(m.recipient_number) LIKE '%' || v_search || '%'
               OR LOWER(m.message_body) LIKE '%' || v_search || '%'
               OR LOWER(COALESCE(co.name, s.name, '')) LIKE '%' || v_search || '%'
               OR LOWER(COALESCE(m.source_app, '')) LIKE '%' || v_search || '%')
        ORDER BY
            CASE WHEN v_sd = 'ASC' AND v_sb = 'recipient_number' THEN LOWER(m.recipient_number) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'recipient_number' THEN LOWER(m.recipient_number) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'org_name' THEN LOWER(COALESCE(co.name, s.name, '')) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'org_name' THEN LOWER(COALESCE(co.name, s.name, '')) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'status' THEN LOWER(m.status) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'status' THEN LOWER(m.status) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'priority' THEN LOWER(m.priority) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'priority' THEN LOWER(m.priority) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'created_at' THEN m.created_at END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'created_at' THEN m.created_at END DESC NULLS LAST,
            m.created_at DESC
        LIMIT v_lim OFFSET v_off
    ) t;

    RETURN jsonb_build_object('items', v_items, 'total', v_total);
END;
$function$;

-- 4. VERSIONED PLATFORM STORED FUNCTIONS WITH COMPLETE SORT KEYS & PAGINATION
-- (_v2 functions avoid ownership conflicts when migrations run as non-superuser `postgres`)
CREATE OR REPLACE FUNCTION public.fn_platform_domains_list_v2(
    p_institute_id uuid DEFAULT NULL,
    p_search text DEFAULT NULL,
    p_status text DEFAULT NULL,
    p_portal_type text DEFAULT NULL,
    p_tls_status text DEFAULT NULL,
    p_sort_by text DEFAULT 'default',
    p_sort_dir text DEFAULT 'DESC',
    p_limit int DEFAULT 50,
    p_offset int DEFAULT 0
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
AS $function$
DECLARE
    v_domains JSONB;
    v_partners JSONB;
    v_stats JSONB;
    v_search TEXT := NULLIF(LOWER(TRIM(COALESCE(p_search, ''))), '');
    v_status TEXT := NULLIF(LOWER(TRIM(COALESCE(p_status, ''))), '');
    v_portal TEXT := NULLIF(LOWER(TRIM(COALESCE(p_portal_type, ''))), '');
    v_tls TEXT := NULLIF(LOWER(TRIM(COALESCE(p_tls_status, ''))), '');
    v_sb TEXT := COALESCE(NULLIF(LOWER(TRIM(COALESCE(p_sort_by, ''))), ''), 'default');
    v_sd TEXT := CASE WHEN UPPER(TRIM(COALESCE(p_sort_dir, 'DESC'))) = 'ASC' THEN 'ASC' ELSE 'DESC' END;
    v_lim INT := GREATEST(1, LEAST(COALESCE(p_limit, 50), 500));
    v_off INT := GREATEST(0, COALESCE(p_offset, 0));
    v_total BIGINT := 0;
BEGIN
    SELECT COUNT(*)
    INTO v_total
    FROM public.institute_domains d
    JOIN public.institutes s ON s.id = d.institute_id
    LEFT JOIN public.master_partners mp ON mp.id = d.institute_id AND mp.deleted_at IS NULL
    WHERE s.deleted_at IS NULL
      AND s.id <> '00000000-0000-0000-0000-000000000001'::uuid
      AND (p_institute_id IS NULL OR d.institute_id = p_institute_id)
      AND (v_search IS NULL
           OR LOWER(d.domain) LIKE '%' || v_search || '%'
           OR LOWER(COALESCE(mp.company_name, s.name)) LIKE '%' || v_search || '%'
           OR LOWER(COALESCE(mp.partner_code, s.institute_code, '')) LIKE '%' || v_search || '%')
      AND (v_status IS NULL OR v_status = 'all' OR LOWER(d.dns_status) = v_status)
      AND (v_portal IS NULL OR v_portal = 'all'
           OR (v_portal = 'partner' AND d.portal_type IN ('partner', 'partners_console'))
           OR LOWER(d.portal_type) = v_portal)
      AND (v_tls IS NULL OR v_tls = 'all' OR LOWER(COALESCE(d.tls_status, 'pending')) = v_tls);

    SELECT COALESCE(jsonb_agg(row_to_json(t)::jsonb), '[]'::jsonb)
    INTO v_domains
    FROM (
        SELECT
            d.id,
            d.institute_id,
            d.institute_id AS partner_id,
            COALESCE(mp.company_name, s.name) AS company_name,
            COALESCE(mp.company_name, s.name) AS institute_name,
            COALESCE(mp.partner_code, s.institute_code) AS partner_code,
            COALESCE(mp.partner_code, s.institute_code) AS institute_code,
            s.logo_url AS institute_logo_url,
            COALESCE(mp.status, s.subscription_status) AS subscription_status,
            COALESCE(mp.plan_code, s.subscription_tier) AS plan_code,
            COALESCE(mp.max_institutes_quota, 25) AS max_institutes_quota,
            COALESCE(mp.institutes_count_reported, 0) AS institutes_count_reported,
            d.domain,
            CASE WHEN d.portal_type = 'partners_console' THEN 'partner' ELSE d.portal_type END AS portal_type,
            d.is_primary,
            d.enforce_https,
            d.is_active,
            d.verification_token,
            d.dns_status,
            d.tls_status,
            d.last_checked_at,
            d.last_resolved_ips,
            d.last_resolved_cname,
            d.last_error,
            d.verified_at,
            d.created_at,
            d.updated_at
        FROM public.institute_domains d
        JOIN public.institutes s ON s.id = d.institute_id
        LEFT JOIN public.master_partners mp ON mp.id = d.institute_id AND mp.deleted_at IS NULL
        WHERE s.deleted_at IS NULL
          AND s.id <> '00000000-0000-0000-0000-000000000001'::uuid
          AND (p_institute_id IS NULL OR d.institute_id = p_institute_id)
          AND (v_search IS NULL
               OR LOWER(d.domain) LIKE '%' || v_search || '%'
               OR LOWER(COALESCE(mp.company_name, s.name)) LIKE '%' || v_search || '%'
               OR LOWER(COALESCE(mp.partner_code, s.institute_code, '')) LIKE '%' || v_search || '%')
          AND (v_status IS NULL OR v_status = 'all' OR LOWER(d.dns_status) = v_status)
          AND (v_portal IS NULL OR v_portal = 'all'
               OR (v_portal = 'partner' AND d.portal_type IN ('partner', 'partners_console'))
               OR LOWER(d.portal_type) = v_portal)
          AND (v_tls IS NULL OR v_tls = 'all' OR LOWER(COALESCE(d.tls_status, 'pending')) = v_tls)
        ORDER BY
            CASE WHEN v_sd = 'ASC' AND v_sb = 'domain' THEN LOWER(d.domain) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'domain' THEN LOWER(d.domain) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'portal_type' THEN LOWER(d.portal_type) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'portal_type' THEN LOWER(d.portal_type) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'dns_status' THEN LOWER(d.dns_status) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'dns_status' THEN LOWER(d.dns_status) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'tls_status' THEN LOWER(COALESCE(d.tls_status, 'pending')) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'tls_status' THEN LOWER(COALESCE(d.tls_status, 'pending')) END DESC NULLS LAST,
            d.is_primary DESC, d.created_at DESC
        LIMIT v_lim OFFSET v_off
    ) t;

    SELECT jsonb_build_object(
        'total', COUNT(*),
        'verified', COUNT(*) FILTER (WHERE d.dns_status = 'verified'),
        'pending', COUNT(*) FILTER (WHERE d.dns_status = 'pending'),
        'error', COUNT(*) FILTER (WHERE d.dns_status IN ('error', 'failed')),
        'https_active', COUNT(*) FILTER (WHERE d.tls_status = 'active'),
        'institutes_with_domains', COUNT(DISTINCT d.institute_id),
        'partners_with_domains', COUNT(DISTINCT d.institute_id)
    )
    INTO v_stats
    FROM public.institute_domains d
    JOIN public.institutes s ON s.id = d.institute_id
    WHERE s.deleted_at IS NULL
      AND s.id <> '00000000-0000-0000-0000-000000000001'::uuid;

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', COALESCE(mp.id, s.id),
        'name', COALESCE(mp.company_name, s.name),
        'company_name', COALESCE(mp.company_name, s.name),
        'institute_code', COALESCE(mp.partner_code, s.institute_code),
        'partner_code', COALESCE(mp.partner_code, s.institute_code),
        'subscription_status', COALESCE(mp.status, s.subscription_status),
        'plan_code', COALESCE(mp.plan_code, s.subscription_tier),
        'custom_domain', COALESCE(NULLIF(mp.primary_domain, ''), s.custom_domain),
        'logo_url', s.logo_url
    ) ORDER BY COALESCE(mp.company_name, s.name) ASC), '[]'::jsonb)
    INTO v_partners
    FROM public.institutes s
    LEFT JOIN public.master_partners mp ON mp.id = s.id AND mp.deleted_at IS NULL
    WHERE s.deleted_at IS NULL
      AND s.id <> '00000000-0000-0000-0000-000000000001'::uuid;

    RETURN jsonb_build_object(
        'domains', v_domains,
        'total', v_total,
        'institutes', v_partners,
        'partners', v_partners,
        'stats', v_stats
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
                CASE WHEN v_sd = 'ASC' AND v_sb IN ('students_count', 'institutes_count_reported') THEN COALESCE(mp.institutes_count_reported, 0) END ASC NULLS LAST,
                CASE WHEN v_sd = 'DESC' AND v_sb IN ('students_count', 'institutes_count_reported') THEN COALESCE(mp.institutes_count_reported, 0) END DESC NULLS LAST,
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

CREATE OR REPLACE FUNCTION public.fn_platform_list_support_sessions_v2(
    p_institute_id uuid DEFAULT NULL,
    p_status text DEFAULT NULL,
    p_actor_id uuid DEFAULT NULL,
    p_search text DEFAULT NULL,
    p_sort_by text DEFAULT 'created_at',
    p_sort_dir text DEFAULT 'DESC'
)
RETURNS jsonb
LANGUAGE plpgsql
AS $function$
DECLARE
    v_sb TEXT := COALESCE(NULLIF(LOWER(TRIM(COALESCE(p_sort_by, ''))), ''), 'created_at');
    v_sd TEXT := CASE WHEN UPPER(TRIM(COALESCE(p_sort_dir, 'DESC'))) = 'ASC' THEN 'ASC' ELSE 'DESC' END;
    v_search TEXT := NULLIF(LOWER(TRIM(COALESCE(p_search, ''))), '');
BEGIN
    UPDATE public.support_sessions
    SET status = 'expired', ended_at = expires_at, updated_at = NOW()
    WHERE status = 'active' AND expires_at IS NOT NULL AND expires_at <= NOW();

    RETURN jsonb_build_object(
        'sessions', COALESCE((
            SELECT jsonb_agg(jsonb_build_object(
                'id', ss.id,
                'session_code', ss.session_code,
                'institute_id', ss.institute_id,
                'institute_name', s.name,
                'institute_code', s.institute_code,
                'platform_user_id', ss.platform_user_id,
                'actor_name', pu.full_name,
                'actor_email', pu.email,
                'reason', ss.reason,
                'status', ss.status,
                'requires_approval', ss.requires_approval,
                'duration_minutes', ss.duration_minutes,
                'started_at', ss.started_at,
                'expires_at', ss.expires_at,
                'ended_at', ss.ended_at,
                'created_at', ss.created_at,
                'permissions', COALESCE((
                    SELECT jsonb_agg(ssp.permission_key)
                    FROM public.support_session_permissions ssp
                    WHERE ssp.session_id = ss.id AND ssp.granted = TRUE
                ), '[]'::jsonb),
                'events_count', (SELECT COUNT(*) FROM public.support_session_events se WHERE se.session_id = ss.id)
            ) ORDER BY
                CASE WHEN v_sd = 'ASC' AND v_sb = 'session_code' THEN LOWER(COALESCE(ss.session_code, '')) END ASC NULLS LAST,
                CASE WHEN v_sd = 'DESC' AND v_sb = 'session_code' THEN LOWER(COALESCE(ss.session_code, '')) END DESC NULLS LAST,
                CASE WHEN v_sd = 'ASC' AND v_sb = 'institute_name' THEN LOWER(COALESCE(s.name, '')) END ASC NULLS LAST,
                CASE WHEN v_sd = 'DESC' AND v_sb = 'institute_name' THEN LOWER(COALESCE(s.name, '')) END DESC NULLS LAST,
                CASE WHEN v_sd = 'ASC' AND v_sb = 'actor_name' THEN LOWER(COALESCE(pu.full_name, '')) END ASC NULLS LAST,
                CASE WHEN v_sd = 'DESC' AND v_sb = 'actor_name' THEN LOWER(COALESCE(pu.full_name, '')) END DESC NULLS LAST,
                CASE WHEN v_sd = 'ASC' AND v_sb = 'reason' THEN LOWER(COALESCE(ss.reason, '')) END ASC NULLS LAST,
                CASE WHEN v_sd = 'DESC' AND v_sb = 'reason' THEN LOWER(COALESCE(ss.reason, '')) END DESC NULLS LAST,
                CASE WHEN v_sd = 'ASC' AND v_sb = 'status' THEN LOWER(COALESCE(ss.status, '')) END ASC NULLS LAST,
                CASE WHEN v_sd = 'DESC' AND v_sb = 'status' THEN LOWER(COALESCE(ss.status, '')) END DESC NULLS LAST,
                CASE WHEN v_sd = 'ASC' AND v_sb = 'events_count' THEN (SELECT COUNT(*) FROM public.support_session_events se WHERE se.session_id = ss.id) END ASC NULLS LAST,
                CASE WHEN v_sd = 'DESC' AND v_sb = 'events_count' THEN (SELECT COUNT(*) FROM public.support_session_events se WHERE se.session_id = ss.id) END DESC NULLS LAST,
                CASE WHEN v_sd = 'ASC' AND v_sb = 'duration_minutes' THEN COALESCE(ss.duration_minutes, 0) END ASC NULLS LAST,
                CASE WHEN v_sd = 'DESC' AND v_sb = 'duration_minutes' THEN COALESCE(ss.duration_minutes, 0) END DESC NULLS LAST,
                CASE WHEN v_sd = 'ASC' AND v_sb = 'created_at' THEN ss.created_at END ASC NULLS LAST,
                CASE WHEN v_sd = 'DESC' AND v_sb = 'created_at' THEN ss.created_at END DESC NULLS LAST,
                ss.created_at DESC
            )
            FROM public.support_sessions ss
            JOIN public.institutes s ON s.id = ss.institute_id
            JOIN public.platform_users pu ON pu.id = ss.platform_user_id
            WHERE (p_institute_id IS NULL OR ss.institute_id = p_institute_id)
              AND (NULLIF(TRIM(p_status), '') IS NULL OR LOWER(p_status) = 'all' OR LOWER(ss.status) = LOWER(p_status))
              AND (p_actor_id IS NULL OR ss.platform_user_id = p_actor_id)
              AND (v_search IS NULL
                   OR LOWER(COALESCE(ss.session_code, '')) LIKE '%' || v_search || '%'
                   OR LOWER(COALESCE(s.name, '')) LIKE '%' || v_search || '%'
                   OR LOWER(COALESCE(pu.full_name, '')) LIKE '%' || v_search || '%'
                   OR LOWER(COALESCE(ss.reason, '')) LIKE '%' || v_search || '%')
        ), '[]'::jsonb),
        'permission_definitions', COALESCE((
            SELECT jsonb_agg(row_to_json(d) ORDER BY d.display_order)
            FROM public.support_permission_definitions d
        ), '[]'::jsonb)
    );
END;
$function$;

CREATE OR REPLACE FUNCTION public.fn_platform_list_users_v2(
    p_search text DEFAULT NULL,
    p_status text DEFAULT NULL,
    p_role_code text DEFAULT NULL,
    p_mfa_filter text DEFAULT NULL,
    p_scope_filter text DEFAULT NULL,
    p_sort_by text DEFAULT 'created_at',
    p_sort_dir text DEFAULT 'DESC'
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
AS $function$
DECLARE
    v_sb TEXT := COALESCE(NULLIF(LOWER(TRIM(COALESCE(p_sort_by, ''))), ''), 'created_at');
    v_sd TEXT := CASE WHEN UPPER(TRIM(COALESCE(p_sort_dir, 'DESC'))) = 'ASC' THEN 'ASC' ELSE 'DESC' END;
    v_mfa TEXT := NULLIF(LOWER(TRIM(COALESCE(p_mfa_filter, ''))), '');
    v_scope TEXT := NULLIF(LOWER(TRIM(COALESCE(p_scope_filter, ''))), '');
    v_res JSONB := '[]'::jsonb;
BEGIN
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', pu.id,
        'email', pu.email,
        'full_name', pu.full_name,
        'phone', pu.phone,
        'department', pu.department,
        'designation', pu.designation,
        'status', pu.status,
        'is_platform_owner', pu.is_platform_owner,
        'mfa_enabled', pu.mfa_enabled,
        'mfa_enforced', pu.mfa_enforced,
        'all_institutes_scope', pu.all_institutes_scope,
        'last_login_at', pu.last_login_at,
        'last_login_ip', pu.last_login_ip,
        'created_at', pu.created_at,
        'roles', COALESCE((
            SELECT jsonb_agg(jsonb_build_object('id', r.id, 'code', r.code, 'display_name', r.display_name, 'is_system_owner', r.is_system_owner))
            FROM public.platform_user_roles pur
            JOIN public.platform_roles r ON r.id = pur.role_id
            WHERE pur.platform_user_id = pu.id AND pur.is_active = TRUE
        ), '[]'::jsonb),
        'scoped_institutes', COALESCE((
            SELECT jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'institute_code', s.institute_code))
            FROM public.platform_user_institute_scopes uss
            JOIN public.institutes s ON s.id = uss.institute_id
            WHERE uss.platform_user_id = pu.id
        ), '[]'::jsonb),
        'active_sessions_count', (
            SELECT COUNT(*) FROM public.platform_admin_sessions pas
            WHERE pas.platform_user_id = pu.id AND pas.is_active = TRUE AND pas.expires_at > NOW()
        )
    ) ORDER BY
        CASE WHEN v_sd = 'ASC' AND v_sb = 'full_name' THEN LOWER(COALESCE(pu.full_name, '')) END ASC NULLS LAST,
        CASE WHEN v_sd = 'DESC' AND v_sb = 'full_name' THEN LOWER(COALESCE(pu.full_name, '')) END DESC NULLS LAST,
        CASE WHEN v_sd = 'ASC' AND v_sb = 'email' THEN LOWER(COALESCE(pu.email, '')) END ASC NULLS LAST,
        CASE WHEN v_sd = 'DESC' AND v_sb = 'email' THEN LOWER(COALESCE(pu.email, '')) END DESC NULLS LAST,
        CASE WHEN v_sd = 'ASC' AND v_sb = 'department' THEN LOWER(COALESCE(pu.department, '')) END ASC NULLS LAST,
        CASE WHEN v_sd = 'DESC' AND v_sb = 'department' THEN LOWER(COALESCE(pu.department, '')) END DESC NULLS LAST,
        CASE WHEN v_sd = 'ASC' AND v_sb = 'all_institutes_scope' THEN pu.all_institutes_scope::int END ASC NULLS LAST,
        CASE WHEN v_sd = 'DESC' AND v_sb = 'all_institutes_scope' THEN pu.all_institutes_scope::int END DESC NULLS LAST,
        CASE WHEN v_sd = 'ASC' AND v_sb = 'mfa_enabled' THEN pu.mfa_enabled::int END ASC NULLS LAST,
        CASE WHEN v_sd = 'DESC' AND v_sb = 'mfa_enabled' THEN pu.mfa_enabled::int END DESC NULLS LAST,
        CASE WHEN v_sd = 'ASC' AND v_sb = 'active_sessions_count' THEN (
            SELECT COUNT(*) FROM public.platform_admin_sessions pas
            WHERE pas.platform_user_id = pu.id AND pas.is_active = TRUE AND pas.expires_at > NOW()
        ) END ASC NULLS LAST,
        CASE WHEN v_sd = 'DESC' AND v_sb = 'active_sessions_count' THEN (
            SELECT COUNT(*) FROM public.platform_admin_sessions pas
            WHERE pas.platform_user_id = pu.id AND pas.is_active = TRUE AND pas.expires_at > NOW()
        ) END DESC NULLS LAST,
        CASE WHEN v_sd = 'ASC' AND v_sb = 'status' THEN LOWER(COALESCE(pu.status, '')) END ASC NULLS LAST,
        CASE WHEN v_sd = 'DESC' AND v_sb = 'status' THEN LOWER(COALESCE(pu.status, '')) END DESC NULLS LAST,
        CASE WHEN v_sd = 'ASC' AND v_sb = 'last_login_at' THEN pu.last_login_at END ASC NULLS LAST,
        CASE WHEN v_sd = 'DESC' AND v_sb = 'last_login_at' THEN pu.last_login_at END DESC NULLS LAST,
        CASE WHEN v_sd = 'ASC' AND v_sb = 'created_at' THEN pu.created_at END ASC NULLS LAST,
        CASE WHEN v_sd = 'DESC' AND v_sb = 'created_at' THEN pu.created_at END DESC NULLS LAST,
        pu.is_platform_owner DESC, pu.created_at DESC
    ), '[]'::jsonb)
    INTO v_res
    FROM public.platform_users pu
    WHERE pu.deleted_at IS NULL
      AND (
          NULLIF(TRIM(p_search), '') IS NULL
          OR pu.full_name ILIKE '%' || TRIM(p_search) || '%'
          OR pu.email ILIKE '%' || TRIM(p_search) || '%'
      )
      AND (NULLIF(TRIM(p_status), '') IS NULL OR LOWER(p_status) = 'all' OR LOWER(pu.status) = LOWER(p_status))
      AND (
          NULLIF(TRIM(p_role_code), '') IS NULL
          OR LOWER(p_role_code) = 'all'
          OR EXISTS (
              SELECT 1 FROM public.platform_user_roles pur
              JOIN public.platform_roles r ON r.id = pur.role_id
              WHERE pur.platform_user_id = pu.id AND pur.is_active = TRUE AND UPPER(r.code) = UPPER(p_role_code)
          )
      )
      AND (v_mfa IS NULL OR v_mfa = 'all'
           OR (v_mfa = 'enabled' AND pu.mfa_enabled = TRUE)
           OR (v_mfa = 'enforced' AND pu.mfa_enforced = TRUE AND pu.mfa_enabled = FALSE)
           OR (v_mfa = 'optional' AND pu.mfa_enabled = FALSE AND pu.mfa_enforced = FALSE))
      AND (v_scope IS NULL OR v_scope = 'all'
           OR (v_scope = 'all_institutes' AND pu.all_institutes_scope = TRUE)
           OR (v_scope = 'scoped' AND pu.all_institutes_scope = FALSE));
    RETURN v_res;
END;
$function$;
