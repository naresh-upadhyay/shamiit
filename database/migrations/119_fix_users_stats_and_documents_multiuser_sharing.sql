-- ============================================================================
-- Migration 116: User Stats/List Consistency + Multi-User Document Uploads,
--               User Directory Search, Multi-Role/Department Sharing & Corporate Options
-- Fixes:
--   1. fn_platform_compat_users_stats & fn_platform_compat_users_list filter
--      deleted_at IS NULL consistently (eliminating ghost Total/Inactive counts).
--      Also fn_platform_compat_users_list_v2 & fn_platform_compat_users_list
--      treat status IN ('inactive','disabled') consistently with stats.
--   2. fn_resolve_doc_actor_profile_id bridges any platform_users / master_users /
--      central_identities user into public.profiles for the active org so FK-backed
--      document uploads, folder creation, versions, shares, favorites, approvals,
--      requests, and activity logs never fail with ForeignKeyViolation.
--   3. fn_doc_search_share_users returns ALL active users across profiles,
--      platform_users, master_users, and central_identity_memberships for the org.
--   4. fn_doc_get_meta_options returns dynamic corporate/school flags, roles,
--      departments, and categories (zero Class/Section or school clutter on HQ/Partner).
--   5. fn_doc_user_effective_identity + updated fn_user_accessible_documents,
--      fn_user_accessible_folders, fn_document_user_access, fn_folder_user_access,
--      and fn_doc_share_matches_user resolve multi-ID ownership and User/Role/Dept sharing.
-- ============================================================================

BEGIN;

-- ============================================================================
-- PART 1: USER MANAGEMENT STATS & DIRECTORY CONSISTENCY
-- ============================================================================

CREATE OR REPLACE FUNCTION public.fn_platform_compat_users_stats()
RETURNS jsonb
LANGUAGE plpgsql
AS $$
DECLARE
    v_total INT := 0;
    v_active INT := 0;
    v_inactive INT := 0;
    v_locked INT := 0;
    v_month INT := 0;
    v_logins_today INT := 0;
    v_regs_today INT := 0;
    v_roles JSONB := '{}'::jsonb;
BEGIN
    SELECT
        COUNT(*),
        COUNT(*) FILTER (WHERE LOWER(COALESCE(status, 'active')) = 'active'),
        COUNT(*) FILTER (WHERE LOWER(COALESCE(status, '')) IN ('inactive', 'disabled')),
        COUNT(*) FILTER (WHERE LOWER(COALESCE(status, '')) IN ('locked', 'suspended') OR (locked_until IS NOT NULL AND locked_until > NOW())),
        COUNT(*) FILTER (WHERE created_at >= date_trunc('month', NOW())),
        COUNT(*) FILTER (WHERE created_at::date = CURRENT_DATE)
    INTO v_total, v_active, v_inactive, v_locked, v_month, v_regs_today
    FROM public.platform_users
    WHERE deleted_at IS NULL;

    SELECT COUNT(*) INTO v_logins_today
    FROM public.platform_login_history
    WHERE created_at::date = CURRENT_DATE AND status = 'success';

    SELECT COALESCE(jsonb_object_agg(role_name, cnt), '{}'::jsonb)
    INTO v_roles
    FROM (
        SELECT COALESCE(r_top.name, 'platform_support') AS role_name, COUNT(*)::int AS cnt
        FROM public.platform_users pu
        LEFT JOIN LATERAL (
            SELECT r.name
            FROM public.platform_user_roles pur
            JOIN public.platform_roles r ON r.id = pur.role_id
            WHERE pur.platform_user_id = pu.id
              AND COALESCE(pur.is_active, TRUE) = TRUE
            ORDER BY r.hierarchy_level ASC
            LIMIT 1
        ) r_top ON TRUE
        WHERE pu.deleted_at IS NULL
        GROUP BY COALESCE(r_top.name, 'platform_support')
    ) t;

    RETURN jsonb_build_object(
        'total_users', v_total,
        'active_users', v_active,
        'inactive_users', v_inactive,
        'locked_users', v_locked,
        'new_this_month', v_month,
        'role_breakdown', v_roles,
        'activity_summary', jsonb_build_object(
            'logins_today', v_logins_today,
            'new_registrations_today', v_regs_today
        )
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_platform_compat_users_list(
    p_q text DEFAULT NULL::text,
    p_role text DEFAULT NULL::text,
    p_status text DEFAULT NULL::text,
    p_department text DEFAULT NULL::text,
    p_limit integer DEFAULT 200,
    p_offset integer DEFAULT 0
)
RETURNS jsonb
LANGUAGE plpgsql
AS $$
DECLARE
    v_items JSONB;
BEGIN
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', pu.id,
        'full_name', pu.full_name,
        'email', pu.email,
        'phone', COALESCE(pu.phone, ''),
        'avatar_url', pu.avatar_url,
        'role', COALESCE(r_top.name, 'platform_support'),
        'role_display', COALESCE(r_top.display_name, 'Platform Support'),
        'department', COALESCE(pu.department, 'Platform Administration'),
        'designation', COALESCE(pu.designation, 'Platform Staff'),
        'status', CASE WHEN LOWER(pu.status) = 'active' THEN 'Active' WHEN LOWER(pu.status) IN ('locked', 'suspended') THEN 'Locked' ELSE 'Inactive' END,
        'is_active', (LOWER(pu.status) = 'active'),
        'institute_id', '',
        'institute_name', 'SHAMIIT Cloud',
        'mfa_enabled', COALESCE(pu.mfa_enabled, FALSE),
        'last_login_at', pu.last_login_at,
        'created_at', pu.created_at
    ) ORDER BY pu.created_at DESC), '[]'::jsonb)
    INTO v_items
    FROM public.platform_users pu
    LEFT JOIN LATERAL (
        SELECT r.id, r.name, r.display_name
        FROM public.platform_user_roles pur
        JOIN public.platform_roles r ON r.id = pur.role_id
        WHERE pur.platform_user_id = pu.id
          AND COALESCE(pur.is_active, TRUE) = TRUE
        ORDER BY r.hierarchy_level ASC
        LIMIT 1
    ) r_top ON TRUE
    WHERE pu.deleted_at IS NULL
      AND (NULLIF(TRIM(p_q), '') IS NULL OR pu.full_name ILIKE '%' || p_q || '%' OR pu.email ILIKE '%' || p_q || '%' OR COALESCE(pu.department,'') ILIKE '%' || p_q || '%')
      AND (NULLIF(TRIM(p_role), '') IS NULL OR LOWER(p_role) = 'all' OR LOWER(COALESCE(r_top.name, '')) = LOWER(p_role))
      AND (
          NULLIF(TRIM(p_status), '') IS NULL
          OR LOWER(p_status) = 'all'
          OR (LOWER(p_status) = 'inactive' AND LOWER(COALESCE(pu.status, '')) IN ('inactive', 'disabled'))
          OR (LOWER(p_status) IN ('locked', 'suspended') AND LOWER(COALESCE(pu.status, '')) IN ('locked', 'suspended'))
          OR LOWER(pu.status) = LOWER(p_status)
      )
      AND (NULLIF(TRIM(p_department), '') IS NULL OR LOWER(p_department) = 'all' OR LOWER(COALESCE(pu.department, '')) = LOWER(p_department))
    LIMIT COALESCE(p_limit, 200) OFFSET COALESCE(p_offset, 0);

    RETURN v_items;
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_platform_compat_users_list_v2(
    p_q text DEFAULT NULL::text,
    p_role text DEFAULT NULL::text,
    p_status text DEFAULT NULL::text,
    p_department text DEFAULT NULL::text,
    p_sort_by text DEFAULT 'created_at'::text,
    p_sort_dir text DEFAULT 'DESC'::text,
    p_limit integer DEFAULT 200,
    p_offset integer DEFAULT 0
)
RETURNS jsonb
LANGUAGE plpgsql
AS $$
DECLARE
    v_sort_col TEXT := LOWER(COALESCE(NULLIF(TRIM(p_sort_by), ''), 'created_at'));
    v_dir TEXT := CASE WHEN UPPER(COALESCE(p_sort_dir, 'DESC')) = 'ASC' THEN 'ASC' ELSE 'DESC' END;
    v_items JSONB := '[]'::jsonb;
    v_total BIGINT := 0;
BEGIN
    IF v_sort_col NOT IN ('full_name', 'email', 'role', 'department', 'status', 'last_login_at', 'created_at') THEN
        v_sort_col := 'created_at';
    END IF;

    WITH filtered AS (
        SELECT
            pu.id,
            pu.full_name,
            pu.email,
            COALESCE(pu.phone, '') AS phone,
            pu.avatar_url,
            COALESCE(r_top.name, 'platform_support') AS role,
            COALESCE(r_top.display_name, 'Platform Support') AS role_display,
            COALESCE(pu.department, 'Platform Administration') AS department,
            COALESCE(pu.designation, 'Platform Staff') AS designation,
            CASE
                WHEN LOWER(pu.status) = 'active' THEN 'Active'
                WHEN LOWER(pu.status) IN ('locked', 'suspended') THEN 'Locked'
                ELSE 'Inactive'
            END AS status,
            (LOWER(pu.status) = 'active') AS is_active,
            COALESCE(pu.is_platform_owner, FALSE) AS is_platform_owner,
            ''::TEXT AS institute_id,
            'SHAMIIT Cloud'::TEXT AS institute_name,
            COALESCE(pu.mfa_enabled, FALSE) AS mfa_enabled,
            pu.last_login_at,
            pu.created_at
        FROM public.platform_users pu
        LEFT JOIN LATERAL (
            SELECT r.id, r.name, r.display_name
            FROM public.platform_user_roles pur
            JOIN public.platform_roles r ON r.id = pur.role_id
            WHERE pur.platform_user_id = pu.id
              AND COALESCE(pur.is_active, TRUE) = TRUE
            ORDER BY r.hierarchy_level ASC
            LIMIT 1
        ) r_top ON TRUE
        WHERE pu.deleted_at IS NULL
          AND (NULLIF(TRIM(p_q), '') IS NULL OR pu.full_name ILIKE '%' || p_q || '%' OR pu.email ILIKE '%' || p_q || '%' OR COALESCE(pu.department,'') ILIKE '%' || p_q || '%')
          AND (NULLIF(TRIM(p_role), '') IS NULL OR LOWER(p_role) = 'all' OR LOWER(COALESCE(r_top.name, '')) = LOWER(p_role))
          AND (
              NULLIF(TRIM(p_status), '') IS NULL
              OR LOWER(p_status) = 'all'
              OR (LOWER(p_status) = 'inactive' AND LOWER(COALESCE(pu.status, '')) IN ('inactive', 'disabled'))
              OR (LOWER(p_status) IN ('locked', 'suspended') AND LOWER(COALESCE(pu.status, '')) IN ('locked', 'suspended'))
              OR LOWER(pu.status) = LOWER(p_status)
          )
          AND (NULLIF(TRIM(p_department), '') IS NULL OR LOWER(p_department) = 'all' OR LOWER(COALESCE(pu.department, '')) = LOWER(p_department))
    ),
    counted AS (
        SELECT *, COUNT(*) OVER() AS total_cnt
        FROM filtered
    ),
    paged AS (
        SELECT *
        FROM counted
        ORDER BY
            CASE WHEN v_sort_col = 'full_name' AND v_dir = 'ASC' THEN LOWER(full_name) END ASC NULLS LAST,
            CASE WHEN v_sort_col = 'full_name' AND v_dir = 'DESC' THEN LOWER(full_name) END DESC NULLS LAST,
            CASE WHEN v_sort_col = 'email' AND v_dir = 'ASC' THEN LOWER(email) END ASC NULLS LAST,
            CASE WHEN v_sort_col = 'email' AND v_dir = 'DESC' THEN LOWER(email) END DESC NULLS LAST,
            CASE WHEN v_sort_col = 'role' AND v_dir = 'ASC' THEN LOWER(role) END ASC NULLS LAST,
            CASE WHEN v_sort_col = 'role' AND v_dir = 'DESC' THEN LOWER(role) END DESC NULLS LAST,
            CASE WHEN v_sort_col = 'department' AND v_dir = 'ASC' THEN LOWER(department) END ASC NULLS LAST,
            CASE WHEN v_sort_col = 'department' AND v_dir = 'DESC' THEN LOWER(department) END DESC NULLS LAST,
            CASE WHEN v_sort_col = 'status' AND v_dir = 'ASC' THEN LOWER(status) END ASC NULLS LAST,
            CASE WHEN v_sort_col = 'status' AND v_dir = 'DESC' THEN LOWER(status) END DESC NULLS LAST,
            CASE WHEN v_sort_col = 'last_login_at' AND v_dir = 'ASC' THEN last_login_at END ASC NULLS LAST,
            CASE WHEN v_sort_col = 'last_login_at' AND v_dir = 'DESC' THEN last_login_at END DESC NULLS LAST,
            CASE WHEN v_sort_col = 'created_at' AND v_dir = 'ASC' THEN created_at END ASC NULLS LAST,
            CASE WHEN v_sort_col = 'created_at' AND v_dir = 'DESC' THEN created_at END DESC NULLS LAST,
            created_at DESC
        LIMIT GREATEST(1, LEAST(COALESCE(p_limit, 200), 2000))
        OFFSET GREATEST(0, COALESCE(p_offset, 0))
    )
    SELECT
        COALESCE(MAX(total_cnt), 0),
        COALESCE(jsonb_agg(to_jsonb(paged) - 'total_cnt'), '[]'::jsonb)
    INTO v_total, v_items
    FROM paged;

    RETURN jsonb_build_object('items', v_items, 'total', v_total);
END;
$$;

-- ============================================================================
-- PART 2: MULTI-USER DOCUMENT ACTOR BRIDGE, SHARING & CORPORATE OPTIONS
-- ============================================================================

CREATE OR REPLACE FUNCTION public.fn_resolve_doc_actor_profile_id(
    p_user_id uuid,
    p_institute_id text,
    p_email text DEFAULT NULL::text,
    p_full_name text DEFAULT NULL::text,
    p_role text DEFAULT NULL::text,
    p_department text DEFAULT NULL::text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
    v_inst_uuid UUID := public.fn_safe_uuid(p_institute_id);
    v_valid_inst UUID;
    v_hq UUID := public.fn_get_company_hq_org_id();
    v_prof_id UUID;
    v_email TEXT := LOWER(TRIM(COALESCE(p_email, '')));
    v_name TEXT := NULLIF(TRIM(COALESCE(p_full_name, '')), '');
    v_role TEXT := NULLIF(TRIM(COALESCE(p_role, '')), '');
    v_dept TEXT := NULLIF(TRIM(COALESCE(p_department, '')), '');
    v_phone TEXT;
    v_desig TEXT;
    v_target_id UUID;
BEGIN
    IF p_user_id IS NULL THEN
        RETURN NULL;
    END IF;

    IF v_inst_uuid IS NOT NULL THEN
        v_valid_inst := public.fn_resolve_valid_meeting_institute_id(v_inst_uuid);
    END IF;
    v_valid_inst := COALESCE(v_valid_inst, v_inst_uuid, v_hq);

    IF v_valid_inst IS NULL THEN
        RETURN NULL;
    END IF;

    -- 1. Direct match by profile id in this institute
    SELECT id INTO v_prof_id
    FROM public.profiles
    WHERE id = p_user_id AND institute_id = v_valid_inst
    LIMIT 1;
    IF v_prof_id IS NOT NULL THEN
        RETURN v_prof_id;
    END IF;

    -- 2. Direct match by user_id reference in this institute
    SELECT id INTO v_prof_id
    FROM public.profiles
    WHERE user_id = p_user_id::text AND institute_id = v_valid_inst
    ORDER BY created_at ASC
    LIMIT 1;
    IF v_prof_id IS NOT NULL THEN
        RETURN v_prof_id;
    END IF;

    -- 3. Pull canonical identity metadata from platform_users / master_users / central_identities
    IF v_hq IS NOT NULL AND v_valid_inst = v_hq THEN
        SELECT
            COALESCE(NULLIF(v_email, ''), LOWER(TRIM(pu.email))),
            COALESCE(v_name, NULLIF(TRIM(pu.full_name), '')),
            pu.phone,
            COALESCE(v_dept, NULLIF(TRIM(pu.department), '')),
            NULLIF(TRIM(pu.designation), ''),
            COALESCE(
                NULLIF(v_role, ''),
                (
                    SELECT COALESCE(NULLIF(TRIM(r.name), ''), r.code)
                    FROM public.platform_user_roles pur
                    JOIN public.platform_roles r ON r.id = pur.role_id
                    WHERE pur.platform_user_id = pu.id AND COALESCE(pur.is_active, TRUE) = TRUE
                    ORDER BY r.hierarchy_level ASC
                    LIMIT 1
                ),
                CASE WHEN COALESCE(pu.is_platform_owner, FALSE) THEN 'super_admin' ELSE 'admin' END
            )
        INTO v_email, v_name, v_phone, v_dept, v_desig, v_role
        FROM public.platform_users pu
        WHERE pu.id = p_user_id
           OR (v_email <> '' AND LOWER(TRIM(pu.email)) = v_email)
        LIMIT 1;
    END IF;

    IF COALESCE(v_email, '') = '' OR v_name IS NULL THEN
        SELECT
            COALESCE(NULLIF(v_email, ''), LOWER(TRIM(ci.email))),
            COALESCE(v_name, NULLIF(TRIM(ci.full_name), '')),
            COALESCE(v_phone, NULLIF(TRIM(ci.phone), '')),
            COALESCE(v_dept, NULLIF(TRIM(m.department), '')),
            COALESCE(v_desig, NULLIF(TRIM(m.designation), '')),
            COALESCE(v_role, NULLIF(TRIM(m.role_code), ''))
        INTO v_email, v_name, v_phone, v_dept, v_desig, v_role
        FROM public.central_identities ci
        LEFT JOIN public.central_identity_memberships m
          ON m.identity_id = ci.id AND m.org_id = v_valid_inst
        WHERE ci.id = p_user_id OR ci.auth_user_id = p_user_id
           OR (v_email <> '' AND LOWER(TRIM(ci.email)) = v_email)
        ORDER BY (m.org_id = v_valid_inst) DESC NULLS LAST
        LIMIT 1;
    END IF;

    -- 4. Reuse existing same-email profile in this institute (prevents duplicate emails / preserves ownership)
    IF COALESCE(v_email, '') <> '' THEN
        SELECT id INTO v_prof_id
        FROM public.profiles
        WHERE LOWER(TRIM(email)) = LOWER(TRIM(v_email))
          AND institute_id = v_valid_inst
        ORDER BY created_at ASC
        LIMIT 1;
        IF v_prof_id IS NOT NULL THEN
            RETURN v_prof_id;
        END IF;
    END IF;

    -- 5. Reuse id = p_user_id only if not taken by a different institute; otherwise mint new UUID
    IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = p_user_id) THEN
        v_target_id := p_user_id;
    ELSE
        v_target_id := gen_random_uuid();
    END IF;

    INSERT INTO public.profiles (
        id, user_id, institute_id, full_name, email, phone,
        department, designation, role, status
    ) VALUES (
        v_target_id,
        p_user_id::text,
        v_valid_inst,
        COALESCE(v_name, NULLIF(v_email, ''), 'Team Member'),
        NULLIF(v_email, ''),
        NULLIF(v_phone, ''),
        COALESCE(v_dept, 'Platform Operations'),
        COALESCE(v_desig, 'Team Member'),
        COALESCE(v_role, 'staff'),
        'Active'
    )
    ON CONFLICT (id) DO NOTHING
    RETURNING id INTO v_prof_id;

    IF v_prof_id IS NOT NULL THEN
        RETURN v_prof_id;
    END IF;

    SELECT id INTO v_prof_id
    FROM public.profiles
    WHERE (id = v_target_id OR (COALESCE(v_email, '') <> '' AND LOWER(TRIM(email)) = LOWER(TRIM(v_email))))
      AND institute_id = v_valid_inst
    LIMIT 1;

    RETURN COALESCE(v_prof_id, p_user_id);
END;
$$;

-- Helper returning effective user attributes & ALL linked UUIDs for document ACL matching
CREATE OR REPLACE FUNCTION public.fn_doc_user_effective_context(
    p_institute_id text,
    p_user_id uuid
)
RETURNS TABLE(
    actor_ids uuid[],
    email text,
    roles text[],
    department text,
    class_name text
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
AS $$
DECLARE
    v_inst UUID := public.fn_safe_uuid(p_institute_id);
    v_hq UUID := public.fn_get_company_hq_org_id();
    v_email TEXT;
    v_dept TEXT;
    v_class TEXT;
    v_ids UUID[] := ARRAY[]::uuid[];
    v_roles TEXT[] := ARRAY[]::text[];
BEGIN
    IF p_user_id IS NULL THEN
        RETURN;
    END IF;

    v_ids := ARRAY[p_user_id];

    -- Collect from profiles matching id or user_id
    SELECT
        COALESCE(p.email, ''),
        NULLIF(TRIM(p.department), ''),
        NULLIF(TRIM(p.class), '')
    INTO v_email, v_dept, v_class
    FROM public.profiles p
    WHERE (p.id = p_user_id OR p.user_id = p_user_id::text)
      AND (v_inst IS NULL OR p.institute_id = v_inst)
    ORDER BY (p.id = p_user_id) DESC
    LIMIT 1;

    -- Collect from platform_users when HQ
    IF v_hq IS NOT NULL AND (v_inst IS NULL OR v_inst = v_hq) THEN
        SELECT
            COALESCE(NULLIF(TRIM(v_email), ''), TRIM(pu.email)),
            COALESCE(v_dept, NULLIF(TRIM(pu.department), ''))
        INTO v_email, v_dept
        FROM public.platform_users pu
        WHERE pu.deleted_at IS NULL
          AND (pu.id = p_user_id OR (COALESCE(v_email, '') <> '' AND LOWER(TRIM(pu.email)) = LOWER(TRIM(v_email))))
        LIMIT 1;
    END IF;

    -- Collect from central_identities / central_identity_memberships
    SELECT
        COALESCE(NULLIF(TRIM(v_email), ''), TRIM(ci.email)),
        COALESCE(v_dept, NULLIF(TRIM(m.department), ''))
    INTO v_email, v_dept
    FROM public.central_identities ci
    LEFT JOIN public.central_identity_memberships m
      ON m.identity_id = ci.id AND (v_inst IS NULL OR m.org_id = v_inst)
    WHERE ci.deleted_at IS NULL
      AND (ci.id = p_user_id OR ci.auth_user_id = p_user_id
           OR (COALESCE(v_email, '') <> '' AND LOWER(TRIM(ci.email)) = LOWER(TRIM(v_email))))
    ORDER BY (m.org_id = v_inst) DESC NULLS LAST
    LIMIT 1;

    -- Gather ALL linked UUIDs sharing this user / email within org
    SELECT COALESCE(ARRAY_AGG(DISTINCT x), ARRAY[p_user_id])
    INTO v_ids
    FROM (
        SELECT p_user_id AS x
        UNION ALL
        SELECT p.id FROM public.profiles p
        WHERE (v_inst IS NULL OR p.institute_id = v_inst)
          AND (p.user_id = p_user_id::text OR (COALESCE(v_email, '') <> '' AND LOWER(TRIM(p.email)) = LOWER(TRIM(v_email))))
        UNION ALL
        SELECT pu.id FROM public.platform_users pu
        WHERE v_hq IS NOT NULL AND (v_inst IS NULL OR v_inst = v_hq)
          AND pu.deleted_at IS NULL
          AND COALESCE(v_email, '') <> '' AND LOWER(TRIM(pu.email)) = LOWER(TRIM(v_email))
        UNION ALL
        SELECT mu.id FROM public.master_users mu
        WHERE v_hq IS NOT NULL AND (v_inst IS NULL OR v_inst = v_hq)
          AND mu.deleted_at IS NULL
          AND COALESCE(v_email, '') <> '' AND LOWER(TRIM(mu.email)) = LOWER(TRIM(v_email))
        UNION ALL
        SELECT ci.id FROM public.central_identities ci
        WHERE ci.deleted_at IS NULL
          AND COALESCE(v_email, '') <> '' AND LOWER(TRIM(ci.email)) = LOWER(TRIM(v_email))
    ) all_ids
    WHERE x IS NOT NULL;

    -- Gather ALL role codes/names/display_names for flexible By Role matching
    SELECT COALESCE(ARRAY_AGG(DISTINCT r_val), ARRAY[]::text[])
    INTO v_roles
    FROM (
        SELECT NULLIF(TRIM(p.role), '') AS r_val
        FROM public.profiles p
        WHERE p.id = ANY(v_ids) OR p.user_id = p_user_id::text
        UNION ALL
        SELECT NULLIF(TRIM(r.code), '') FROM public.platform_user_roles pur
        JOIN public.platform_roles r ON r.id = pur.role_id
        WHERE pur.platform_user_id = ANY(v_ids) AND COALESCE(pur.is_active, TRUE) = TRUE
        UNION ALL
        SELECT NULLIF(TRIM(r.name), '') FROM public.platform_user_roles pur
        JOIN public.platform_roles r ON r.id = pur.role_id
        WHERE pur.platform_user_id = ANY(v_ids) AND COALESCE(pur.is_active, TRUE) = TRUE
        UNION ALL
        SELECT NULLIF(TRIM(r.display_name), '') FROM public.platform_user_roles pur
        JOIN public.platform_roles r ON r.id = pur.role_id
        WHERE pur.platform_user_id = ANY(v_ids) AND COALESCE(pur.is_active, TRUE) = TRUE
        UNION ALL
        SELECT NULLIF(TRIM(m.role_code), '') FROM public.central_identity_memberships m
        WHERE m.identity_id = ANY(v_ids) AND (v_inst IS NULL OR m.org_id = v_inst)
          AND UPPER(COALESCE(m.status, 'ACTIVE')) = 'ACTIVE'
    ) all_roles
    WHERE r_val IS NOT NULL;

    RETURN QUERY SELECT v_ids, COALESCE(v_email, ''), v_roles, COALESCE(v_dept, ''), COALESCE(v_class, '');
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_doc_share_matches_user(
    p_share_type text,
    p_target_id text,
    p_target_name text,
    p_user_id uuid,
    p_email text,
    p_role text,
    p_department text,
    p_class text
)
RETURNS boolean
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_type TEXT := LOWER(COALESCE(p_share_type, ''));
    v_tid TEXT := BTRIM(COALESCE(p_target_id, ''));
    v_tname TEXT := BTRIM(COALESCE(p_target_name, ''));
    v_email TEXT := BTRIM(COALESCE(p_email, ''));
    v_role TEXT := BTRIM(COALESCE(p_role, ''));
    v_dept TEXT := BTRIM(COALESCE(p_department, ''));
    v_class TEXT := BTRIM(COALESCE(p_class, ''));
    v_norm_tid TEXT := REGEXP_REPLACE(LOWER(v_tid), '[^a-z0-9]+', '_', 'g');
    v_norm_tname TEXT := REGEXP_REPLACE(LOWER(v_tname), '[^a-z0-9]+', '_', 'g');
BEGIN
    IF v_type = 'user' THEN
        RETURN (
            (p_user_id IS NOT NULL AND v_tid = p_user_id::text)
            OR (v_email != '' AND (LOWER(v_tid) = LOWER(v_email) OR LOWER(v_tname) = LOWER(v_email)))
        );
    ELSIF v_type = 'role' THEN
        RETURN v_role != '' AND (v_tid != '' OR v_tname != '') AND (
            LOWER(v_tid) = LOWER(v_role)
            OR LOWER(v_tname) = LOWER(v_role)
            OR (v_norm_tid != '' AND v_norm_tid = REGEXP_REPLACE(LOWER(v_role), '[^a-z0-9]+', '_', 'g'))
            OR (v_norm_tname != '' AND v_norm_tname = REGEXP_REPLACE(LOWER(v_role), '[^a-z0-9]+', '_', 'g'))
        );
    ELSIF v_type = 'department' THEN
        RETURN v_dept != '' AND v_tid != '' AND (
            LOWER(v_tid) = LOWER(v_dept)
            OR LOWER(v_tname) = LOWER(v_dept)
            OR LOWER(v_tid) IN ('all', 'all departments')
        );
    ELSIF v_type = 'class' THEN
        RETURN v_class != '' AND v_tid != '' AND (
            LOWER(v_tid) = LOWER(v_class)
            OR LOWER(v_tid) = 'all classes'
            OR REPLACE(LOWER(v_tid), 'class ', '') = REPLACE(LOWER(v_class), 'class ', '')
        );
    END IF;
    RETURN FALSE;
END;
$$;

-- Helper matching arrays of actor IDs & roles smoothly
CREATE OR REPLACE FUNCTION public.fn_doc_share_matches_ctx(
    p_share_type text,
    p_target_id text,
    p_target_name text,
    p_actor_ids uuid[],
    p_email text,
    p_roles text[],
    p_department text,
    p_class text
)
RETURNS boolean
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_type TEXT := LOWER(COALESCE(p_share_type, ''));
    v_uid UUID;
    v_r TEXT;
BEGIN
    IF v_type = 'user' THEN
        FOREACH v_uid IN ARRAY COALESCE(p_actor_ids, ARRAY[]::uuid[]) LOOP
            IF public.fn_doc_share_matches_user(p_share_type, p_target_id, p_target_name, v_uid, p_email, NULL, p_department, p_class) THEN
                RETURN TRUE;
            END IF;
        END LOOP;
        RETURN public.fn_doc_share_matches_user(p_share_type, p_target_id, p_target_name, NULL, p_email, NULL, p_department, p_class);
    ELSIF v_type = 'role' THEN
        FOREACH v_r IN ARRAY COALESCE(p_roles, ARRAY[]::text[]) LOOP
            IF public.fn_doc_share_matches_user(p_share_type, p_target_id, p_target_name, NULL, p_email, v_r, p_department, p_class) THEN
                RETURN TRUE;
            END IF;
        END LOOP;
        RETURN FALSE;
    ELSE
        RETURN public.fn_doc_share_matches_user(p_share_type, p_target_id, p_target_name, NULL, p_email, NULL, p_department, p_class);
    END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_user_accessible_folders(p_institute_id text, p_user_id uuid)
RETURNS TABLE(
    id uuid,
    institute_id text,
    parent_id uuid,
    name text,
    description text,
    category text,
    color text,
    icon text,
    owner_id uuid,
    owner_name text,
    is_system boolean,
    is_deleted boolean,
    created_at timestamp with time zone,
    updated_at timestamp with time zone,
    current_user_permission text,
    is_owner boolean,
    is_shared_with_me boolean,
    is_shared boolean,
    allow_download boolean,
    allow_print boolean,
    shares_count bigint,
    document_count bigint
)
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_ids UUID[];
    v_email TEXT;
    v_roles TEXT[];
    v_dept TEXT;
    v_class TEXT;
BEGIN
    IF p_user_id IS NULL THEN
        RETURN;
    END IF;

    SELECT ctx.actor_ids, ctx.email, ctx.roles, ctx.department, ctx.class_name
    INTO v_ids, v_email, v_roles, v_dept, v_class
    FROM public.fn_doc_user_effective_context(p_institute_id, p_user_id) ctx;

    v_ids := COALESCE(v_ids, ARRAY[p_user_id]);

    RETURN QUERY
    WITH RECURSIVE direct_folder_grants AS (
        SELECT
            f.id AS folder_id,
            4 AS rnk,
            'Manager'::TEXT AS perm,
            TRUE AS owned_here,
            FALSE AS shared_here,
            TRUE AS dl,
            TRUE AS pr
        FROM public.document_folders f
        WHERE f.institute_id = p_institute_id
          AND COALESCE(f.is_deleted, FALSE) = FALSE
          AND f.owner_id = ANY(v_ids)

        UNION ALL

        SELECT
            s.folder_id,
            public.fn_doc_perm_rank(s.permission_level) AS rnk,
            s.permission_level AS perm,
            FALSE AS owned_here,
            TRUE AS shared_here,
            COALESCE(s.allow_download, TRUE) AS dl,
            COALESCE(s.allow_print, TRUE) AS pr
        FROM public.document_shares s
        JOIN public.document_folders f ON f.id = s.folder_id
        WHERE s.folder_id IS NOT NULL
          AND s.institute_id = p_institute_id
          AND f.institute_id = p_institute_id
          AND COALESCE(f.is_deleted, FALSE) = FALSE
          AND (s.expiry_date IS NULL OR s.expiry_date > NOW())
          AND public.fn_doc_share_matches_ctx(
              s.share_type, s.target_id, s.target_name,
              v_ids, v_email, v_roles, v_dept, v_class
          )
    ),
    tree_grants AS (
        SELECT folder_id, rnk, perm, owned_here, shared_here, dl, pr, 0 AS depth
        FROM direct_folder_grants
        UNION ALL
        SELECT ch.id AS folder_id, tg.rnk, tg.perm, tg.owned_here, tg.shared_here, tg.dl, tg.pr, tg.depth + 1
        FROM public.document_folders ch
        JOIN tree_grants tg ON ch.parent_id = tg.folder_id
        WHERE ch.institute_id = p_institute_id
          AND COALESCE(ch.is_deleted, FALSE) = FALSE
          AND tg.depth < 25
    ),
    agg_folders AS (
        SELECT
            tg.folder_id,
            MAX(tg.rnk) AS max_rnk,
            BOOL_OR(tg.owned_here) AS any_owned,
            BOOL_OR(tg.shared_here) AS any_shared_to_me,
            BOOL_OR(tg.dl) AS any_dl,
            BOOL_OR(tg.pr) AS any_pr
        FROM tree_grants tg
        GROUP BY tg.folder_id
    ),
    folder_share_counts AS (
        SELECT s.folder_id, COUNT(*) AS cnt
        FROM public.document_shares s
        WHERE s.folder_id IS NOT NULL
          AND s.institute_id = p_institute_id
          AND (s.expiry_date IS NULL OR s.expiry_date > NOW())
        GROUP BY s.folder_id
    ),
    folder_doc_counts AS (
        SELECT d.folder_id, COUNT(*) AS cnt
        FROM public.user_documents d
        JOIN agg_folders af ON af.folder_id = d.folder_id
        WHERE d.institute_id = p_institute_id
          AND COALESCE(d.is_deleted, FALSE) = FALSE
        GROUP BY d.folder_id
    )
    SELECT
        f.id,
        f.institute_id,
        f.parent_id,
        f.name,
        f.description,
        f.category,
        f.color,
        f.icon,
        f.owner_id,
        COALESCE(op.full_name, opu.full_name, oci.full_name, 'Team Member') AS owner_name,
        COALESCE(f.is_system, FALSE) AS is_system,
        COALESCE(f.is_deleted, FALSE) AS is_deleted,
        f.created_at,
        f.updated_at,
        CASE af.max_rnk
            WHEN 4 THEN 'Manager'::TEXT
            WHEN 3 THEN 'Editor'::TEXT
            WHEN 2 THEN 'Commenter'::TEXT
            ELSE 'Viewer'::TEXT
        END AS current_user_permission,
        (f.owner_id = ANY(v_ids) OR af.any_owned) AS is_owner,
        (NOT (f.owner_id = ANY(v_ids) OR af.any_owned) AND af.any_shared_to_me) AS is_shared_with_me,
        (COALESCE(fsc.cnt, 0) > 0) AS is_shared,
        (f.owner_id = ANY(v_ids) OR af.any_owned OR af.any_dl) AS allow_download,
        (f.owner_id = ANY(v_ids) OR af.any_owned OR af.any_pr) AS allow_print,
        COALESCE(fsc.cnt, 0) AS shares_count,
        COALESCE(fdc.cnt, 0) AS document_count
    FROM agg_folders af
    JOIN public.document_folders f ON f.id = af.folder_id
    LEFT JOIN public.profiles op ON op.id = f.owner_id
    LEFT JOIN public.platform_users opu ON opu.id = f.owner_id
    LEFT JOIN public.central_identities oci ON oci.id = f.owner_id
    LEFT JOIN folder_share_counts fsc ON fsc.folder_id = f.id
    LEFT JOIN folder_doc_counts fdc ON fdc.folder_id = f.id
    ORDER BY COALESCE(f.is_system, FALSE) DESC, f.name ASC;
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_user_accessible_documents(
    p_institute_id text,
    p_user_id uuid,
    p_include_deleted boolean DEFAULT false
)
RETURNS TABLE(
    document_id uuid,
    permission_level text,
    allow_download boolean,
    allow_print boolean,
    is_owner boolean,
    is_shared_with_me boolean
)
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_ids UUID[];
    v_email TEXT;
    v_roles TEXT[];
    v_dept TEXT;
    v_class TEXT;
BEGIN
    IF p_user_id IS NULL THEN
        RETURN;
    END IF;

    SELECT ctx.actor_ids, ctx.email, ctx.roles, ctx.department, ctx.class_name
    INTO v_ids, v_email, v_roles, v_dept, v_class
    FROM public.fn_doc_user_effective_context(p_institute_id, p_user_id) ctx;

    v_ids := COALESCE(v_ids, ARRAY[p_user_id]);

    RETURN QUERY
    WITH
    accessible_folders AS (
        SELECT
            af.id AS folder_id,
            public.fn_doc_perm_rank(af.current_user_permission) AS rnk,
            af.is_owner AS f_is_owner,
            af.is_shared_with_me AS f_is_shared_with_me,
            af.allow_download AS f_dl,
            af.allow_print AS f_pr
        FROM public.fn_user_accessible_folders(p_institute_id, p_user_id) af
    ),
    grants AS (
        SELECT
            d.id AS doc_id,
            4 AS rnk,
            TRUE AS dl,
            TRUE AS pr,
            TRUE AS own,
            FALSE AS swm
        FROM public.user_documents d
        WHERE d.institute_id = p_institute_id
          AND (p_include_deleted OR COALESCE(d.is_deleted, FALSE) = FALSE)
          AND (d.owner_id = ANY(v_ids) OR d.created_by = ANY(v_ids))

        UNION ALL

        SELECT
            d.id AS doc_id,
            4 AS rnk,
            TRUE AS dl,
            TRUE AS pr,
            FALSE AS own,
            FALSE AS swm
        FROM public.user_documents d
        WHERE p_include_deleted = TRUE
          AND d.institute_id = p_institute_id
          AND COALESCE(d.is_deleted, FALSE) = TRUE
          AND d.deleted_by_id = ANY(v_ids)

        UNION ALL

        SELECT
            s.document_id AS doc_id,
            public.fn_doc_perm_rank(s.permission_level) AS rnk,
            COALESCE(s.allow_download, TRUE) AS dl,
            COALESCE(s.allow_print, TRUE) AS pr,
            FALSE AS own,
            TRUE AS swm
        FROM public.document_shares s
        JOIN public.user_documents d ON d.id = s.document_id
        WHERE s.document_id IS NOT NULL
          AND s.institute_id = p_institute_id
          AND d.institute_id = p_institute_id
          AND COALESCE(d.is_deleted, FALSE) = FALSE
          AND (s.expiry_date IS NULL OR s.expiry_date > NOW())
          AND public.fn_doc_share_matches_ctx(
              s.share_type, s.target_id, s.target_name,
              v_ids, v_email, v_roles, v_dept, v_class
          )

        UNION ALL

        SELECT
            d.id AS doc_id,
            CASE WHEN LOWER(COALESCE(d.access_type, '')) IN ('edit', 'editor', 'write') THEN 3 ELSE 1 END AS rnk,
            TRUE AS dl,
            TRUE AS pr,
            FALSE AS own,
            TRUE AS swm
        FROM public.user_documents d
        WHERE d.institute_id = p_institute_id
          AND COALESCE(d.is_deleted, FALSE) = FALSE
          AND d.shared_with_id = ANY(v_ids)

        UNION ALL

        SELECT
            d.id AS doc_id,
            af.rnk AS rnk,
            af.f_dl AS dl,
            af.f_pr AS pr,
            af.f_is_owner AS own,
            af.f_is_shared_with_me AS swm
        FROM public.user_documents d
        JOIN accessible_folders af ON af.folder_id = d.folder_id
        WHERE d.institute_id = p_institute_id
          AND COALESCE(d.is_deleted, FALSE) = FALSE
    )
    SELECT
        g.doc_id AS document_id,
        CASE MAX(g.rnk)
            WHEN 4 THEN 'Manager'::TEXT
            WHEN 3 THEN 'Editor'::TEXT
            WHEN 2 THEN 'Commenter'::TEXT
            ELSE 'Viewer'::TEXT
        END AS permission_level,
        BOOL_OR(g.dl) AS allow_download,
        BOOL_OR(g.pr) AS allow_print,
        BOOL_OR(g.own) AS is_owner,
        (NOT BOOL_OR(g.own) AND BOOL_OR(g.swm)) AS is_shared_with_me
    FROM grants g
    GROUP BY g.doc_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_folder_user_access(
    p_institute_id text,
    p_folder_id uuid,
    p_user_id uuid
)
RETURNS TABLE(
    can_access boolean,
    permission_level text,
    allow_download boolean,
    allow_print boolean,
    is_owner boolean,
    is_shared_with_me boolean
)
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_ids UUID[];
    v_email TEXT;
    v_roles TEXT[];
    v_dept TEXT;
    v_class TEXT;
    v_direct_owner BOOLEAN := FALSE;
    v_anc_owner BOOLEAN := FALSE;
    v_best_perm TEXT := NULL;
    v_allow_dl BOOLEAN := FALSE;
    v_allow_pr BOOLEAN := FALSE;
BEGIN
    IF p_folder_id IS NULL OR p_user_id IS NULL THEN
        RETURN QUERY SELECT FALSE, NULL::TEXT, FALSE, FALSE, FALSE, FALSE;
        RETURN;
    END IF;

    SELECT ctx.actor_ids, ctx.email, ctx.roles, ctx.department, ctx.class_name
    INTO v_ids, v_email, v_roles, v_dept, v_class
    FROM public.fn_doc_user_effective_context(p_institute_id, p_user_id) ctx;
    v_ids := COALESCE(v_ids, ARRAY[p_user_id]);

    WITH RECURSIVE anc AS (
        SELECT f.id, f.parent_id, f.owner_id, 0 AS depth
        FROM public.document_folders f
        WHERE f.id = p_folder_id
          AND f.institute_id = p_institute_id
          AND COALESCE(f.is_deleted, FALSE) = FALSE
        UNION ALL
        SELECT pf.id, pf.parent_id, pf.owner_id, anc.depth + 1
        FROM public.document_folders pf
        JOIN anc ON pf.id = anc.parent_id
        WHERE pf.institute_id = p_institute_id
          AND COALESCE(pf.is_deleted, FALSE) = FALSE
          AND anc.depth < 25
    )
    SELECT
        COALESCE(BOOL_OR(anc.depth = 0 AND anc.owner_id = ANY(v_ids)), FALSE),
        COALESCE(BOOL_OR(anc.owner_id = ANY(v_ids)), FALSE)
    INTO v_direct_owner, v_anc_owner
    FROM anc;

    WITH RECURSIVE anc AS (
        SELECT f.id, f.parent_id, 0 AS depth
        FROM public.document_folders f
        WHERE f.id = p_folder_id
          AND f.institute_id = p_institute_id
          AND COALESCE(f.is_deleted, FALSE) = FALSE
        UNION ALL
        SELECT pf.id, pf.parent_id, anc.depth + 1
        FROM public.document_folders pf
        JOIN anc ON pf.id = anc.parent_id
        WHERE pf.institute_id = p_institute_id
          AND COALESCE(pf.is_deleted, FALSE) = FALSE
          AND anc.depth < 25
    ),
    matched_shares AS (
        SELECT
            s.permission_level,
            COALESCE(s.allow_download, TRUE) AS allow_download,
            COALESCE(s.allow_print, TRUE) AS allow_print,
            public.fn_doc_perm_rank(s.permission_level) AS rnk
        FROM public.document_shares s
        JOIN anc ON s.folder_id = anc.id
        WHERE s.institute_id = p_institute_id
          AND (s.expiry_date IS NULL OR s.expiry_date > NOW())
          AND public.fn_doc_share_matches_ctx(
              s.share_type, s.target_id, s.target_name,
              v_ids, v_email, v_roles, v_dept, v_class
          )
    )
    SELECT
        (SELECT ms.permission_level FROM matched_shares ms ORDER BY ms.rnk DESC LIMIT 1),
        COALESCE((SELECT BOOL_OR(ms.allow_download) FROM matched_shares ms), FALSE),
        COALESCE((SELECT BOOL_OR(ms.allow_print) FROM matched_shares ms), FALSE)
    INTO v_best_perm, v_allow_dl, v_allow_pr;

    IF v_anc_owner THEN
        RETURN QUERY SELECT TRUE, 'Manager'::TEXT, TRUE, TRUE, v_direct_owner, FALSE;
        RETURN;
    END IF;

    IF v_best_perm IS NOT NULL THEN
        RETURN QUERY SELECT TRUE, v_best_perm, v_allow_dl, v_allow_pr, FALSE, TRUE;
        RETURN;
    END IF;

    RETURN QUERY SELECT FALSE, NULL::TEXT, FALSE, FALSE, FALSE, FALSE;
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_document_user_access(
    p_institute_id text,
    p_doc_id uuid,
    p_user_id uuid
)
RETURNS TABLE(
    can_access boolean,
    permission_level text,
    allow_download boolean,
    allow_print boolean,
    is_owner boolean,
    access_source text
)
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_doc RECORD;
    v_ids UUID[];
    v_email TEXT;
    v_roles TEXT[];
    v_dept TEXT;
    v_class TEXT;
    v_doc_perm TEXT := NULL;
    v_doc_dl BOOLEAN := FALSE;
    v_doc_pr BOOLEAN := FALSE;
    v_folder_access RECORD;
    v_best_perm TEXT := NULL;
    v_best_dl BOOLEAN := FALSE;
    v_best_pr BOOLEAN := FALSE;
    v_source TEXT := 'none';
BEGIN
    IF p_doc_id IS NULL OR p_user_id IS NULL THEN
        RETURN QUERY SELECT FALSE, NULL::TEXT, FALSE, FALSE, FALSE, 'none'::TEXT;
        RETURN;
    END IF;

    SELECT ctx.actor_ids, ctx.email, ctx.roles, ctx.department, ctx.class_name
    INTO v_ids, v_email, v_roles, v_dept, v_class
    FROM public.fn_doc_user_effective_context(p_institute_id, p_user_id) ctx;
    v_ids := COALESCE(v_ids, ARRAY[p_user_id]);

    SELECT d.*
    INTO v_doc
    FROM public.user_documents d
    WHERE d.id = p_doc_id
      AND d.institute_id = p_institute_id;

    IF NOT FOUND THEN
        RETURN QUERY SELECT FALSE, NULL::TEXT, FALSE, FALSE, FALSE, 'not_found'::TEXT;
        RETURN;
    END IF;

    IF v_doc.owner_id = ANY(v_ids) OR v_doc.created_by = ANY(v_ids) THEN
        RETURN QUERY SELECT TRUE, 'Manager'::TEXT, TRUE, TRUE, TRUE, 'owner'::TEXT;
        RETURN;
    END IF;

    IF COALESCE(v_doc.is_deleted, FALSE) = TRUE THEN
        IF v_doc.deleted_by_id = ANY(v_ids) THEN
            RETURN QUERY SELECT TRUE, 'Manager'::TEXT, TRUE, TRUE, FALSE, 'deleter'::TEXT;
        ELSE
            RETURN QUERY SELECT FALSE, NULL::TEXT, FALSE, FALSE, FALSE, 'trashed'::TEXT;
        END IF;
        RETURN;
    END IF;

    WITH matched AS (
        SELECT
            s.permission_level,
            COALESCE(s.allow_download, TRUE) AS allow_download,
            COALESCE(s.allow_print, TRUE) AS allow_print,
            public.fn_doc_perm_rank(s.permission_level) AS rnk
        FROM public.document_shares s
        WHERE s.document_id = p_doc_id
          AND s.institute_id = p_institute_id
          AND (s.expiry_date IS NULL OR s.expiry_date > NOW())
          AND public.fn_doc_share_matches_ctx(
              s.share_type, s.target_id, s.target_name,
              v_ids, v_email, v_roles, v_dept, v_class
          )
    )
    SELECT
        (SELECT m.permission_level FROM matched m ORDER BY m.rnk DESC LIMIT 1),
        COALESCE((SELECT BOOL_OR(m.allow_download) FROM matched m), FALSE),
        COALESCE((SELECT BOOL_OR(m.allow_print) FROM matched m), FALSE)
    INTO v_doc_perm, v_doc_dl, v_doc_pr;

    IF v_doc_perm IS NOT NULL THEN
        v_best_perm := v_doc_perm;
        v_best_dl := v_doc_dl;
        v_best_pr := v_doc_pr;
        v_source := 'direct_share';
    END IF;

    IF v_doc.shared_with_id = ANY(v_ids) THEN
        DECLARE
            v_leg_perm TEXT := CASE
                WHEN LOWER(COALESCE(v_doc.access_type, '')) IN ('edit', 'editor', 'write') THEN 'Editor'
                ELSE 'Viewer'
            END;
        BEGIN
            IF v_best_perm IS NULL OR public.fn_doc_perm_rank(v_leg_perm) > public.fn_doc_perm_rank(v_best_perm) THEN
                v_best_perm := v_leg_perm;
                v_best_dl := TRUE;
                v_best_pr := TRUE;
                v_source := 'legacy_shared_with';
            END IF;
        END;
    END IF;

    IF v_doc.folder_id IS NOT NULL THEN
        SELECT fa.can_access, fa.permission_level, fa.allow_download, fa.allow_print, fa.is_owner
        INTO v_folder_access
        FROM public.fn_folder_user_access(p_institute_id, v_doc.folder_id, p_user_id) fa;

        IF v_folder_access.can_access THEN
            IF v_folder_access.is_owner THEN
                RETURN QUERY SELECT TRUE, 'Manager'::TEXT, TRUE, TRUE, TRUE, 'folder_owner'::TEXT;
                RETURN;
            END IF;
            IF v_best_perm IS NULL OR public.fn_doc_perm_rank(v_folder_access.permission_level) > public.fn_doc_perm_rank(v_best_perm) THEN
                v_best_perm := v_folder_access.permission_level;
                v_best_dl := v_folder_access.allow_download;
                v_best_pr := v_folder_access.allow_print;
                v_source := 'folder_share';
            END IF;
        END IF;
    END IF;

    IF v_best_perm IS NOT NULL THEN
        RETURN QUERY SELECT TRUE, v_best_perm, v_best_dl, v_best_pr, FALSE, v_source;
        RETURN;
    END IF;

    RETURN QUERY SELECT FALSE, NULL::TEXT, FALSE, FALSE, FALSE, 'denied'::TEXT;
END;
$$;

-- ============================================================================
-- PART 3: STORED PROCEDURES FOR USER SEARCH & DYNAMIC DOCUMENT OPTIONS
-- ============================================================================

CREATE OR REPLACE FUNCTION public.fn_doc_search_share_users(
    p_institute_id text,
    p_query text DEFAULT ''::text
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
AS $$
DECLARE
    v_inst_uuid UUID := public.fn_safe_uuid(p_institute_id);
    v_hq UUID := public.fn_get_company_hq_org_id();
    v_q TEXT := LOWER(TRIM(COALESCE(p_query, '')));
    v_items JSONB := '[]'::jsonb;
BEGIN
    IF v_inst_uuid IS NULL THEN
        RETURN '[]'::jsonb;
    END IF;

    WITH raw_candidates AS (
        -- 1. Profiles in this org (priority 1 so canonical profile_id is kept)
        SELECT
            1 AS src_prio,
            p.id,
            COALESCE(NULLIF(TRIM(p.full_name), ''), p.email, 'User') AS full_name,
            COALESCE(NULLIF(TRIM(p.email), ''), '') AS email,
            COALESCE(NULLIF(TRIM(p.role), ''), 'User') AS role,
            p.avatar_url,
            COALESCE(p.phone, '') AS phone,
            COALESCE(NULLIF(TRIM(p.department), ''), '') AS department
        FROM public.profiles p
        WHERE p.institute_id = v_inst_uuid
          AND UPPER(COALESCE(p.status, 'Active')) NOT IN ('DELETED', 'TERMINATED')

        UNION ALL

        -- 2. Platform users when Company HQ (includes Vinay, Saksham & all active team users)
        SELECT
            2 AS src_prio,
            pu.id,
            COALESCE(NULLIF(TRIM(pu.full_name), ''), pu.email, 'Team Member') AS full_name,
            COALESCE(NULLIF(TRIM(pu.email), ''), '') AS email,
            COALESCE(r_top.display_name, r_top.name, CASE WHEN COALESCE(pu.is_platform_owner, FALSE) THEN 'Platform Owner' ELSE 'Platform Support' END) AS role,
            pu.avatar_url,
            COALESCE(pu.phone, '') AS phone,
            COALESCE(NULLIF(TRIM(pu.department), ''), 'Platform Operations') AS department
        FROM public.platform_users pu
        LEFT JOIN LATERAL (
            SELECT r.name, r.display_name
            FROM public.platform_user_roles pur
            JOIN public.platform_roles r ON r.id = pur.role_id
            WHERE pur.platform_user_id = pu.id AND COALESCE(pur.is_active, TRUE) = TRUE
            ORDER BY r.hierarchy_level ASC
            LIMIT 1
        ) r_top ON TRUE
        WHERE v_hq IS NOT NULL
          AND v_inst_uuid = v_hq
          AND pu.deleted_at IS NULL
          AND LOWER(COALESCE(pu.status, 'active')) IN ('active', 'invited')

        UNION ALL

        -- 3. Master users when Company HQ
        SELECT
            3 AS src_prio,
            mu.id,
            COALESCE(NULLIF(TRIM(mu.full_name), ''), mu.email, 'Team Member') AS full_name,
            COALESCE(NULLIF(TRIM(mu.email), ''), '') AS email,
            COALESCE(NULLIF(TRIM(mr.name), ''), CASE WHEN COALESCE(mu.is_company_owner, FALSE) THEN 'Platform Owner' ELSE 'Staff' END) AS role,
            mu.avatar_url,
            COALESCE(mu.phone, '') AS phone,
            COALESCE(NULLIF(TRIM(mu.department), ''), '') AS department
        FROM public.master_users mu
        LEFT JOIN public.master_roles mr ON mr.id = mu.role_id
        WHERE v_hq IS NOT NULL
          AND v_inst_uuid = v_hq
          AND mu.deleted_at IS NULL
          AND LOWER(COALESCE(mu.status, 'active')) = 'active'

        UNION ALL

        -- 4. Central identity memberships for this org (works cleanly for HQ & Partner orgs)
        SELECT
            4 AS src_prio,
            ci.id,
            COALESCE(NULLIF(TRIM(ci.full_name), ''), ci.email, 'Organization User') AS full_name,
            COALESCE(NULLIF(TRIM(ci.email), ''), '') AS email,
            COALESCE(NULLIF(TRIM(m.designation), ''), NULLIF(TRIM(m.role_code), ''), 'Member') AS role,
            ci.avatar_url,
            COALESCE(ci.phone, '') AS phone,
            COALESCE(NULLIF(TRIM(m.department), ''), '') AS department
        FROM public.central_identity_memberships m
        JOIN public.central_identities ci ON ci.id = m.identity_id
        WHERE m.org_id = v_inst_uuid
          AND UPPER(COALESCE(m.status, 'ACTIVE')) = 'ACTIVE'
          AND ci.deleted_at IS NULL
    ),
    deduped AS (
        SELECT DISTINCT ON (COALESCE(NULLIF(LOWER(TRIM(email)), ''), id::text))
            id, full_name, email, role, avatar_url, phone, department
        FROM raw_candidates
        ORDER BY COALESCE(NULLIF(LOWER(TRIM(email)), ''), id::text), src_prio ASC
    ),
    filtered AS (
        SELECT *
        FROM deduped
        WHERE v_q = ''
           OR LOWER(full_name) LIKE '%' || v_q || '%'
           OR LOWER(email) LIKE '%' || v_q || '%'
           OR LOWER(role) LIKE '%' || v_q || '%'
           OR LOWER(department) LIKE '%' || v_q || '%'
        ORDER BY LOWER(full_name) ASC
        LIMIT 100
    )
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', id::text,
        'full_name', full_name,
        'email', email,
        'role', role,
        'avatar_url', avatar_url,
        'phone', phone,
        'department', department
    )), '[]'::jsonb)
    INTO v_items
    FROM filtered;

    RETURN v_items;
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_doc_get_meta_options(p_institute_id text)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
AS $$
DECLARE
    v_inst_uuid UUID := public.fn_safe_uuid(p_institute_id);
    v_hq UUID := public.fn_get_company_hq_org_id();
    v_is_corp BOOLEAN := public.fn_is_corporate_org(v_inst_uuid);
    v_roles JSONB := '[]'::jsonb;
    v_depts JSONB := '[]'::jsonb;
    v_cats JSONB := '[]'::jsonb;
BEGIN
    IF v_is_corp THEN
        -- Dynamic active platform/partner roles
        IF v_hq IS NOT NULL AND v_inst_uuid = v_hq THEN
            SELECT COALESCE(jsonb_agg(jsonb_build_object(
                'code', r.code,
                'name', r.name,
                'label', COALESCE(NULLIF(TRIM(CASE WHEN r.display_name LIKE 'scan_display_name_%' THEN NULL ELSE r.display_name END), ''), INITCAP(REPLACE(r.name, '_', ' ')))
            ) ORDER BY r.hierarchy_level ASC), '[]'::jsonb)
            INTO v_roles
            FROM public.platform_roles r
            WHERE COALESCE(r.is_active, TRUE) = TRUE;
        END IF;

        IF jsonb_array_length(v_roles) = 0 THEN
            SELECT COALESCE(jsonb_agg(jsonb_build_object('code', code, 'name', name, 'label', label)), '[]'::jsonb)
            INTO v_roles
            FROM (
                SELECT DISTINCT role_code AS code, LOWER(role_code) AS name, INITCAP(REPLACE(role_code, '_', ' ')) AS label
                FROM public.central_identity_memberships
                WHERE org_id = v_inst_uuid AND NULLIF(TRIM(role_code), '') IS NOT NULL
                UNION
                SELECT r.code, r.name, INITCAP(REPLACE(r.name, '_', ' ')) AS label
                FROM public.platform_roles r
                WHERE COALESCE(r.is_active, TRUE) = TRUE
            ) pr;
        END IF;

        -- Dynamic corporate departments (lookup + users + sensible corporate defaults; NEVER Hostel/Transport/Examination)
        SELECT COALESCE(jsonb_agg(d ORDER BY d ASC), '[]'::jsonb)
        INTO v_depts
        FROM (
            SELECT DISTINCT dept AS d
            FROM (
                SELECT NULLIF(TRIM(department), '') AS dept FROM public.platform_users WHERE v_hq IS NOT NULL AND v_inst_uuid = v_hq AND deleted_at IS NULL
                UNION
                SELECT NULLIF(TRIM(department), '') FROM public.master_users WHERE v_hq IS NOT NULL AND v_inst_uuid = v_hq AND deleted_at IS NULL
                UNION
                SELECT NULLIF(TRIM(department), '') FROM public.profiles WHERE institute_id = v_inst_uuid
                UNION
                SELECT NULLIF(TRIM(department), '') FROM public.central_identity_memberships WHERE org_id = v_inst_uuid
                UNION
                SELECT lv.value_name FROM public.lookup_values lv
                JOIN public.lookup_keys lk ON lk.id = lv.lookup_key_id
                WHERE UPPER(lk.key_code) IN ('DEPARTMENT', 'PLATFORM_DEPARTMENT')
                  AND lk.deleted_at IS NULL AND lv.deleted_at IS NULL
                  AND UPPER(COALESCE(lv.status, 'ACTIVE')) = 'ACTIVE'
                  AND (lk.institute_id IS NULL OR lk.institute_id = v_inst_uuid)
                UNION
                SELECT unnest(ARRAY[
                    'Executive Leadership',
                    'Platform Operations',
                    'Partner Success',
                    'Engineering',
                    'Finance & Billing',
                    'Legal & Compliance',
                    'HR & People',
                    'Administration'
                ])
            ) s
            WHERE dept IS NOT NULL
              AND LOWER(dept) NOT IN ('all', 'academics', 'examination', 'hostel', 'transport', 'library', 'sports', 'maintenance & facilities')
              AND dept !~ '^CRUD_'
        ) x;

        v_cats := jsonb_build_array(
            jsonb_build_object('value', 'my_uploads', 'label', 'My Uploads'),
            jsonb_build_object('value', 'administrative', 'label', 'Administration'),
            jsonb_build_object('value', 'finance', 'label', 'Finance & Billing'),
            jsonb_build_object('value', 'human_resources', 'label', 'HR & People'),
            jsonb_build_object('value', 'compliance', 'label', 'Legal & Compliance'),
            jsonb_build_object('value', 'policies', 'label', 'Company Policies'),
            jsonb_build_object('value', 'templates', 'label', 'Templates'),
            jsonb_build_object('value', 'others', 'label', 'Others')
        );
    ELSE
        v_roles := jsonb_build_array(
            jsonb_build_object('code', 'teacher', 'name', 'teacher', 'label', 'Teacher'),
            jsonb_build_object('code', 'student', 'name', 'student', 'label', 'Student'),
            jsonb_build_object('code', 'parent', 'name', 'parent', 'label', 'Parent'),
            jsonb_build_object('code', 'staff', 'name', 'staff', 'label', 'Staff'),
            jsonb_build_object('code', 'admin', 'name', 'admin', 'label', 'Admin'),
            jsonb_build_object('code', 'principal', 'name', 'principal', 'label', 'Principal')
        );
        v_depts := jsonb_build_array('Academics', 'Administration', 'Finance', 'Examination', 'HR Management', 'Hostel', 'Transport', 'Library');
        v_cats := jsonb_build_array(
            jsonb_build_object('value', 'academic', 'label', 'Academic'),
            jsonb_build_object('value', 'administration', 'label', 'Administration'),
            jsonb_build_object('value', 'student_records', 'label', 'Student Related'),
            jsonb_build_object('value', 'finance', 'label', 'Fee & Accounts'),
            jsonb_build_object('value', 'policies', 'label', 'Policies'),
            jsonb_build_object('value', 'others', 'label', 'Others')
        );
    END IF;

    RETURN jsonb_build_object(
        'is_corporate', v_is_corp,
        'allow_class_share', (NOT v_is_corp),
        'roles', v_roles,
        'departments', v_depts,
        'categories', v_cats
    );
END;
$$;

GRANT EXECUTE ON FUNCTION public.fn_platform_compat_users_stats() TO PUBLIC;
GRANT EXECUTE ON FUNCTION public.fn_platform_compat_users_list(text, text, text, text, integer, integer) TO PUBLIC;
GRANT EXECUTE ON FUNCTION public.fn_platform_compat_users_list_v2(text, text, text, text, text, text, integer, integer) TO PUBLIC;
GRANT EXECUTE ON FUNCTION public.fn_resolve_doc_actor_profile_id(uuid, text, text, text, text, text) TO PUBLIC;
GRANT EXECUTE ON FUNCTION public.fn_doc_user_effective_context(text, uuid) TO PUBLIC;
GRANT EXECUTE ON FUNCTION public.fn_doc_share_matches_user(text, text, text, uuid, text, text, text, text) TO PUBLIC;
GRANT EXECUTE ON FUNCTION public.fn_doc_share_matches_ctx(text, text, text, uuid[], text, text[], text, text) TO PUBLIC;
GRANT EXECUTE ON FUNCTION public.fn_user_accessible_folders(text, uuid) TO PUBLIC;
GRANT EXECUTE ON FUNCTION public.fn_user_accessible_documents(text, uuid, boolean) TO PUBLIC;
GRANT EXECUTE ON FUNCTION public.fn_folder_user_access(text, uuid, uuid) TO PUBLIC;
GRANT EXECUTE ON FUNCTION public.fn_document_user_access(text, uuid, uuid) TO PUBLIC;
GRANT EXECUTE ON FUNCTION public.fn_doc_search_share_users(text, text) TO PUBLIC;
GRANT EXECUTE ON FUNCTION public.fn_doc_get_meta_options(text) TO PUBLIC;

CREATE OR REPLACE FUNCTION public.fn_platform_compat_users_bulk(
    p_actor_id uuid,
    p_user_ids uuid[],
    p_status text DEFAULT NULL::text,
    p_department text DEFAULT NULL::text,
    p_role text DEFAULT NULL::text,
    p_delete boolean DEFAULT false
)
RETURNS jsonb
LANGUAGE plpgsql
AS $$
DECLARE
    v_role_id UUID;
    v_uid UUID;
BEGIN
    IF p_user_ids IS NULL OR array_length(p_user_ids, 1) IS NULL THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'No users specified');
    END IF;

    IF p_delete THEN
        UPDATE public.platform_users
        SET status = 'inactive', deleted_at = NOW(), updated_by = p_actor_id, updated_at = NOW()
        WHERE id = ANY(p_user_ids)
          AND id <> p_actor_id
          AND COALESCE(is_platform_owner, FALSE) = FALSE;
        RETURN jsonb_build_object('success', TRUE);
    END IF;

    IF NULLIF(TRIM(p_status), '') IS NOT NULL THEN
        UPDATE public.platform_users
        SET status = CASE
                WHEN LOWER(TRIM(p_status)) = 'active' THEN 'active'
                WHEN LOWER(TRIM(p_status)) IN ('locked', 'suspended') THEN 'suspended'
                ELSE 'inactive'
            END,
            updated_by = p_actor_id,
            updated_at = NOW()
        WHERE id = ANY(p_user_ids);
    END IF;

    IF NULLIF(TRIM(p_department), '') IS NOT NULL THEN
        UPDATE public.platform_users SET department = p_department, updated_by = p_actor_id, updated_at = NOW()
        WHERE id = ANY(p_user_ids);
    END IF;

    IF NULLIF(TRIM(p_role), '') IS NOT NULL THEN
        SELECT id INTO v_role_id FROM public.platform_roles
        WHERE LOWER(name) = LOWER(p_role) OR LOWER(code) = LOWER(p_role)
        LIMIT 1;
        IF v_role_id IS NOT NULL THEN
            FOREACH v_uid IN ARRAY p_user_ids LOOP
                DELETE FROM public.platform_user_roles WHERE platform_user_id = v_uid;
                INSERT INTO public.platform_user_roles (platform_user_id, role_id, assigned_by)
                VALUES (v_uid, v_role_id, p_actor_id)
                ON CONFLICT DO NOTHING;
            END LOOP;
        END IF;
    END IF;

    RETURN jsonb_build_object('success', TRUE);
END;
$$;

GRANT EXECUTE ON FUNCTION public.fn_platform_compat_users_bulk(uuid, uuid[], text, text, text, boolean) TO PUBLIC;

COMMIT;
