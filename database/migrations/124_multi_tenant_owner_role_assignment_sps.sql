-- =============================================================================
-- Migration 123: Multi-Tenant Owner Role Assignment & Role Versions SPs
-- =============================================================================
-- 1. Adds source_template_role_id + fn_rbac_ensure_institute_editable_role so
--    institute owners/admins can customize & publish non-root role permissions
--    cleanly via copy-on-write without touching global templates.
-- 2. Adds fn_rbac_list_role_versions SP (replaces inline SQL in superadmin.py).
-- 3. Enhances fn_rbac_list_roles_scoped & fn_rbac_get_effective_permissions
--    with owner/institute_owner normalization and override shadowing.
-- =============================================================================

ALTER TABLE public.app_roles
    ADD COLUMN IF NOT EXISTS source_template_role_id UUID NULL REFERENCES public.app_roles(id) ON DELETE SET NULL;

CREATE INDEX IF NOT EXISTS idx_app_roles_source_template
    ON public.app_roles(source_template_role_id)
    WHERE source_template_role_id IS NOT NULL;

CREATE OR REPLACE FUNCTION public.fn_rbac_ensure_institute_editable_role(
    p_role_id UUID,
    p_institute_id UUID DEFAULT NULL::UUID,
    p_actor_id UUID DEFAULT NULL::UUID
)
RETURNS JSONB
LANGUAGE plpgsql
AS $$
DECLARE
    v_role RECORD;
    v_existing_id UUID;
    v_new_id UUID;
    v_safe_actor_id UUID;
    v_eff_parent_id UUID;
BEGIN
    SELECT * INTO v_role FROM public.app_roles WHERE id = p_role_id LIMIT 1;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Role not found');
    END IF;

    IF COALESCE(v_role.is_system_root, FALSE) OR LOWER(TRIM(v_role.name)) IN ('super_admin', 'platform_owner') THEN
        RETURN jsonb_build_object(
            'success', FALSE,
            'error', 'System Root retains unconditional wildcard access and cannot be restricted'
        );
    END IF;

    IF v_role.institute_id IS NOT NULL AND p_institute_id IS NOT NULL AND v_role.institute_id <> p_institute_id THEN
        RETURN jsonb_build_object(
            'success', FALSE,
            'error', 'Access denied: Role belongs to another organization'
        );
    END IF;

    IF v_role.institute_id IS NOT NULL OR p_institute_id IS NULL THEN
        RETURN jsonb_build_object(
            'success', TRUE,
            'resolved_role_id', v_role.id,
            'forked', FALSE
        );
    END IF;

    SELECT id INTO v_existing_id
    FROM public.app_roles
    WHERE institute_id = p_institute_id
      AND (
          source_template_role_id = v_role.id
          OR LOWER(TRIM(name)) = LOWER(TRIM(v_role.name))
          OR LOWER(TRIM(code)) = LOWER(TRIM(v_role.code))
      )
    ORDER BY (source_template_role_id = v_role.id) DESC, created_at ASC
    LIMIT 1;

    IF v_existing_id IS NOT NULL THEN
        RETURN jsonb_build_object(
            'success', TRUE,
            'resolved_role_id', v_existing_id,
            'forked', FALSE
        );
    END IF;

    SELECT id INTO v_safe_actor_id FROM public.profiles WHERE id = p_actor_id LIMIT 1;

    v_eff_parent_id := v_role.parent_role_id;
    IF v_eff_parent_id IS NOT NULL THEN
        SELECT COALESCE((
            SELECT id FROM public.app_roles
            WHERE institute_id = p_institute_id AND source_template_role_id = v_role.parent_role_id
            LIMIT 1
        ), v_role.parent_role_id)
        INTO v_eff_parent_id;
    END IF;

    INSERT INTO public.app_roles (
        name,
        display_name,
        code,
        description,
        permissions,
        draft_permissions,
        is_custom,
        status,
        parent_role_id,
        level,
        role_type,
        inherit_permissions,
        institute_id,
        source_template_role_id,
        display_order,
        is_system_root,
        portal_access,
        default_scope,
        perm_version,
        created_by,
        updated_by
    ) VALUES (
        v_role.name,
        COALESCE(v_role.display_name, INITCAP(REPLACE(v_role.name, '_', ' '))),
        v_role.code,
        v_role.description,
        COALESCE(v_role.permissions, ARRAY[]::text[]),
        COALESCE(v_role.draft_permissions, v_role.permissions, ARRAY[]::text[]),
        COALESCE(v_role.is_custom, FALSE),
        COALESCE(v_role.status, 'Active'),
        v_eff_parent_id,
        COALESCE(v_role.level, 1),
        COALESCE(v_role.role_type, 'SYSTEM'),
        COALESCE(v_role.inherit_permissions, TRUE),
        p_institute_id,
        v_role.id,
        COALESCE(v_role.display_order, 0),
        FALSE,
        COALESCE(v_role.portal_access, ARRAY['ADMIN']::text[]),
        COALESCE(v_role.default_scope, 'INSTITUTE'),
        COALESCE(v_role.perm_version, 1),
        v_safe_actor_id,
        v_safe_actor_id
    )
    RETURNING id INTO v_new_id;

    INSERT INTO public.rbac_role_permissions (
        role_id, permission_key, effect, scope_level, is_draft, conditions, updated_by, updated_at
    )
    SELECT
        v_new_id, permission_key, effect, scope_level, is_draft, conditions, v_safe_actor_id, NOW()
    FROM public.rbac_role_permissions
    WHERE role_id = v_role.id
    ON CONFLICT (role_id, permission_key, is_draft) DO NOTHING;

    INSERT INTO public.rbac_role_versions (role_id, institute_id, version_num, snapshot, published_by, note, created_at)
    SELECT v_new_id, p_institute_id, version_num, snapshot, v_safe_actor_id, note, created_at
    FROM public.rbac_role_versions
    WHERE role_id = v_role.id;

    UPDATE public.profiles
    SET role_id = v_new_id,
        updated_at = NOW()
    WHERE institute_id = p_institute_id
      AND (
          role_id = v_role.id
          OR (role_id IS NULL AND LOWER(BTRIM(role)) = LOWER(BTRIM(v_role.name)))
      );

    UPDATE public.app_roles
    SET parent_role_id = v_new_id,
        updated_at = NOW()
    WHERE institute_id = p_institute_id
      AND parent_role_id = v_role.id;

    RETURN jsonb_build_object(
        'success', TRUE,
        'resolved_role_id', v_new_id,
        'forked', TRUE
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_rbac_list_role_versions(p_role_id UUID)
RETURNS JSONB
LANGUAGE sql
STABLE
AS $$
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', v.id,
        'version_num', v.version_num,
        'note', v.note,
        'created_at', v.created_at,
        'published_by_name', COALESCE(p.full_name, 'System Admin'),
        'permissions_count', COALESCE(jsonb_array_length(v.snapshot), 0)
    ) ORDER BY v.version_num DESC), '[]'::jsonb)
    FROM (
        SELECT id, version_num, note, created_at, published_by, snapshot
        FROM public.rbac_role_versions
        WHERE role_id = p_role_id
        ORDER BY version_num DESC
        LIMIT 25
    ) v
    LEFT JOIN public.profiles p ON p.id = v.published_by;
$$;

CREATE OR REPLACE FUNCTION public.fn_rbac_list_roles_scoped(
    p_institute_id uuid DEFAULT NULL::uuid,
    p_include_global boolean DEFAULT true
)
RETURNS jsonb
LANGUAGE sql
STABLE
AS $$
    WITH user_counts AS (
        SELECT
            COALESCE(p.role_id::text, LOWER(p.role)) AS key_match,
            p.role_id,
            LOWER(p.role) AS role_lower,
            COUNT(*)::INT AS cnt
        FROM public.profiles p
        WHERE p_institute_id IS NULL OR p.institute_id = p_institute_id
        GROUP BY 1, 2, 3
    ),
    perm_stats AS (
        SELECT
            rp.role_id,
            COUNT(*) FILTER (WHERE rp.is_draft = FALSE AND rp.effect = 'allow')::INT AS published_allow_count,
            COUNT(*) FILTER (WHERE rp.is_draft = TRUE AND rp.effect = 'allow')::INT AS draft_allow_count
        FROM public.rbac_role_permissions rp
        GROUP BY rp.role_id
    ),
    pending_diffs AS (
        SELECT
            r.id AS role_id,
            EXISTS (
                SELECT 1
                FROM (
                    SELECT permission_key, effect, scope_level FROM public.rbac_role_permissions WHERE role_id = r.id AND is_draft = FALSE
                ) pub
                FULL OUTER JOIN (
                    SELECT permission_key, effect, scope_level FROM public.rbac_role_permissions WHERE role_id = r.id AND is_draft = TRUE
                ) drf ON pub.permission_key = drf.permission_key
                WHERE COALESCE(pub.effect, '') IS DISTINCT FROM COALESCE(drf.effect, '')
                   OR COALESCE(pub.scope_level, '') IS DISTINCT FROM COALESCE(drf.scope_level, '')
            ) AS has_pending
        FROM public.app_roles r
    ),
    child_counts AS (
        SELECT parent_role_id, COUNT(*)::INT AS cnt
        FROM public.app_roles
        WHERE parent_role_id IS NOT NULL
          AND (p_institute_id IS NULL OR institute_id = p_institute_id OR institute_id IS NULL)
        GROUP BY parent_role_id
    )
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', r.id,
        'name', r.name,
        'display_name', COALESCE(r.display_name, INITCAP(REPLACE(r.name, '_', ' '))),
        'code', r.code,
        'description', r.description,
        'status', COALESCE(r.status, 'Active'),
        'role_type', COALESCE(r.role_type, CASE WHEN r.is_custom THEN 'CUSTOM' ELSE 'SYSTEM' END),
        'is_custom', r.is_custom,
        'is_system_root', COALESCE(r.is_system_root, FALSE),
        'is_editable', NOT (COALESCE(r.is_system_root, FALSE) OR LOWER(TRIM(r.name)) IN ('super_admin', 'platform_owner')),
        'level', COALESCE(r.level, 1),
        'parent_role_id', r.parent_role_id,
        'parent_role_name', pr.name,
        'parent_role_display_name', COALESCE(pr.display_name, INITCAP(REPLACE(pr.name, '_', ' ')), '—'),
        'parent_role_code', pr.code,
        'inherit_permissions', COALESCE(r.inherit_permissions, TRUE),
        'institute_id', r.institute_id,
        'institute_name', s.name,
        'source_template_role_id', r.source_template_role_id,
        'portal_access', to_jsonb(COALESCE(r.portal_access, ARRAY['ADMIN']::text[])),
        'default_scope', COALESCE(r.default_scope, 'INSTITUTE'),
        'perm_version', COALESCE(r.perm_version, 1),
        'user_count', COALESCE((SELECT SUM(uc.cnt) FROM user_counts uc WHERE uc.role_id = r.id OR (uc.role_id IS NULL AND uc.role_lower = LOWER(r.name))), 0),
        'child_roles_count', COALESCE(cc.cnt, 0),
        'direct_permissions_count', COALESCE(ps.published_allow_count, 0),
        'effective_permissions_count', CASE WHEN COALESCE(r.is_system_root, FALSE) THEN (SELECT COUNT(*)::INT FROM public.rbac_permission_catalog) ELSE COALESCE(ps.published_allow_count, 0) END,
        'has_pending_publish', COALESCE(pd.has_pending, FALSE),
        'permissions', to_jsonb(COALESCE(r.permissions, ARRAY[]::text[])),
        'draft_permissions', to_jsonb(COALESCE(r.draft_permissions, ARRAY[]::text[])),
        'created_at', r.created_at,
        'updated_at', r.updated_at
    ) ORDER BY COALESCE(r.level, 1), r.name), '[]'::jsonb)
    FROM public.app_roles r
    LEFT JOIN public.app_roles pr ON pr.id = r.parent_role_id
    LEFT JOIN public.institutes s ON s.id = r.institute_id
    LEFT JOIN perm_stats ps ON ps.role_id = r.id
    LEFT JOIN pending_diffs pd ON pd.role_id = r.id
    LEFT JOIN child_counts cc ON cc.parent_role_id = r.id
    WHERE (
        p_institute_id IS NULL
        OR r.institute_id = p_institute_id
        OR (
            p_include_global
            AND r.institute_id IS NULL
            AND NOT EXISTS (
                SELECT 1 FROM public.app_roles ir
                WHERE ir.institute_id = p_institute_id
                  AND (
                      ir.source_template_role_id = r.id
                      OR LOWER(TRIM(ir.name)) = LOWER(TRIM(r.name))
                      OR LOWER(TRIM(ir.code)) = LOWER(TRIM(r.code))
                  )
            )
        )
    );
$$;

CREATE OR REPLACE FUNCTION public.fn_rbac_get_effective_permissions(
    p_user_id uuid DEFAULT NULL::uuid,
    p_institute_id uuid DEFAULT NULL::uuid,
    p_role_name text DEFAULT NULL::text,
    p_role_id uuid DEFAULT NULL::uuid,
    p_use_draft boolean DEFAULT false
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_prof_role TEXT := NULL;
    v_prof_role_id UUID := NULL;
    v_prof_institute_id UUID := NULL;
    v_raw_role TEXT := NULL;
    v_norm_role TEXT := NULL;
    v_role RECORD;
    v_eff_institute UUID := p_institute_id;
    v_institute_toggles JSONB := '{}'::jsonb;
    v_is_root BOOLEAN := FALSE;
    v_allowed TEXT[] := ARRAY[]::text[];
    v_denied TEXT[] := ARRAY[]::text[];
    v_scopes JSONB := '{}'::jsonb;
    v_screens TEXT[] := ARRAY[]::text[];
    v_tabs TEXT[] := ARRAY[]::text[];
    v_features TEXT[] := ARRAY[]::text[];
    v_routes TEXT[] := ARRAY[]::text[];
    v_crud JSONB := '{}'::jsonb;
    v_perm_version INT := 1;
    v_role_found BOOLEAN := FALSE;
BEGIN
    IF p_user_id IS NOT NULL THEN
        SELECT institute_id, role, role_id
        INTO v_prof_institute_id, v_prof_role, v_prof_role_id
        FROM public.profiles
        WHERE id = p_user_id
        LIMIT 1;
        v_eff_institute := COALESCE(p_institute_id, v_prof_institute_id);
    END IF;

    IF p_role_id IS NOT NULL THEN
        SELECT * INTO v_role FROM public.app_roles WHERE id = p_role_id LIMIT 1;
        v_role_found := FOUND;
    ELSIF v_prof_role_id IS NOT NULL THEN
        SELECT * INTO v_role FROM public.app_roles WHERE id = v_prof_role_id LIMIT 1;
        v_role_found := FOUND;
    END IF;

    v_raw_role := LOWER(BTRIM(COALESCE(p_role_name, v_prof_role, '')));
    v_norm_role := CASE v_raw_role
        WHEN 'owner' THEN 'admin'
        WHEN 'institute_owner' THEN 'admin'
        WHEN 'school_owner' THEN 'admin'
        WHEN 'institute_admin' THEN 'admin'
        WHEN 'institution_admin' THEN 'admin'
        WHEN 'school_admin' THEN 'admin'
        WHEN 'superadmin' THEN 'super_admin'
        ELSE v_raw_role
    END;

    IF v_role_found AND v_role.institute_id IS NULL AND v_eff_institute IS NOT NULL AND p_role_id IS NULL THEN
        SELECT r.* INTO v_role
        FROM public.app_roles r
        WHERE r.institute_id = v_eff_institute
          AND (
              r.source_template_role_id = v_role.id
              OR LOWER(TRIM(r.name)) = LOWER(TRIM(v_role.name))
              OR LOWER(TRIM(r.code)) = LOWER(TRIM(v_role.code))
          )
        ORDER BY (r.source_template_role_id = v_role.id) DESC
        LIMIT 1;
        IF NOT FOUND THEN
            SELECT * INTO v_role FROM public.app_roles WHERE id = v_prof_role_id LIMIT 1;
        END IF;
    END IF;

    IF NOT v_role_found AND v_raw_role <> '' THEN
        SELECT * INTO v_role
        FROM public.app_roles r
        WHERE (
            LOWER(r.name) = v_norm_role
            OR LOWER(r.code) = v_raw_role
            OR LOWER(r.code) = v_norm_role
        )
          AND (r.institute_id = v_eff_institute OR r.institute_id IS NULL)
        ORDER BY (r.institute_id IS NOT NULL) DESC, (LOWER(r.name) = v_norm_role) DESC
        LIMIT 1;
        v_role_found := FOUND;
    END IF;

    IF NOT v_role_found THEN
        RETURN jsonb_build_object(
            'role_id', NULL,
            'role_name', COALESCE(p_role_name, v_prof_role, 'unknown'),
            'is_system_root', FALSE,
            'portal_access', ARRAY['ADMIN']::text[],
            'default_scope', 'SELF',
            'perm_version', 1,
            'allowed_keys', '[]'::jsonb,
            'denied_keys', '[]'::jsonb,
            'scopes_by_key', '{}'::jsonb,
            'screens', '[]'::jsonb,
            'tabs', '[]'::jsonb,
            'features', '[]'::jsonb,
            'routes', '[]'::jsonb,
            'crud', '{}'::jsonb
        );
    END IF;

    v_is_root := COALESCE(v_role.is_system_root, FALSE) OR LOWER(v_role.name) = 'super_admin';
    v_perm_version := COALESCE(v_role.perm_version, 1);

    IF v_eff_institute IS NOT NULL THEN
        SELECT COALESCE(module_toggles, '{}'::jsonb)
        INTO v_institute_toggles
        FROM public.institutes
        WHERE id = v_eff_institute
        LIMIT 1;
    END IF;

    WITH RECURSIVE role_chain AS (
        SELECT r.id, r.parent_role_id, r.inherit_permissions, 0 AS depth, ARRAY[r.id] AS visited
        FROM public.app_roles r
        WHERE r.id = v_role.id
        UNION ALL
        SELECT p.id, p.parent_role_id, p.inherit_permissions, rc.depth + 1, rc.visited || p.id
        FROM public.app_roles p
        JOIN role_chain rc ON p.id = rc.parent_role_id
        WHERE COALESCE(rc.inherit_permissions, TRUE) = TRUE
          AND COALESCE(p.is_system_root, FALSE) = FALSE
          AND p.status = 'Active'
          AND NOT (p.id = ANY(rc.visited))
          AND rc.depth < 12
    ),
    role_entries AS (
        SELECT
            rp.permission_key,
            rp.effect,
            rp.scope_level,
            rc.depth
        FROM role_chain rc
        JOIN public.rbac_role_permissions rp
          ON rp.role_id = rc.id
         AND rp.is_draft = p_use_draft
    ),
    direct_or_inherited AS (
        SELECT DISTINCT ON (re.permission_key)
            re.permission_key,
            re.effect,
            re.scope_level
        FROM role_entries re
        ORDER BY
            re.permission_key,
            (re.depth = 0) DESC,
            (re.effect = 'deny') DESC,
            re.depth ASC
    ),
    user_ovr AS (
        SELECT
            uo.permission_key,
            uo.effect,
            COALESCE(uo.scope_level, 'INSTITUTE') AS scope_level
        FROM public.rbac_user_overrides uo
        WHERE p_user_id IS NOT NULL
          AND uo.user_id = p_user_id
          AND (uo.institute_id IS NULL OR uo.institute_id = v_eff_institute)
          AND (uo.expires_at IS NULL OR uo.expires_at > NOW())
    ),
    merged AS (
        SELECT
            c.permission_key,
            c.module_id,
            c.resource_type,
            c.screen_key,
            c.action,
            c.route_pattern,
            COALESCE(uo.effect, CASE WHEN v_is_root THEN 'allow' ELSE doi.effect END) AS final_effect,
            COALESCE(uo.scope_level, doi.scope_level, v_role.default_scope, 'INSTITUTE') AS final_scope
        FROM public.rbac_permission_catalog c
        LEFT JOIN direct_or_inherited doi ON doi.permission_key = c.permission_key
        LEFT JOIN user_ovr uo ON uo.permission_key = c.permission_key
        LEFT JOIN public.modules m ON m.id = c.module_id
        WHERE (v_is_root OR doi.effect IS NOT NULL OR uo.effect IS NOT NULL)
          AND (
              v_is_root
              OR c.module_id IN ('dashboard', 'roles_permissions', 'platform', 'my_profile')
              OR (
                  COALESCE(m.is_enabled, TRUE) = TRUE
                  AND COALESCE((v_institute_toggles ->> c.module_id)::boolean, TRUE) = TRUE
              )
          )
    )
    SELECT
        COALESCE(ARRAY_AGG(permission_key) FILTER (WHERE final_effect = 'allow'), ARRAY[]::text[]),
        COALESCE(ARRAY_AGG(permission_key) FILTER (WHERE final_effect = 'deny'), ARRAY[]::text[]),
        COALESCE(jsonb_object_agg(permission_key, final_scope) FILTER (WHERE final_effect = 'allow'), '{}'::jsonb),
        COALESCE(ARRAY_AGG(permission_key) FILTER (WHERE final_effect = 'allow' AND resource_type = 'SCREEN'), ARRAY[]::text[]),
        COALESCE(ARRAY_AGG(permission_key) FILTER (WHERE final_effect = 'allow' AND resource_type = 'TAB'), ARRAY[]::text[]),
        COALESCE(ARRAY_AGG(permission_key) FILTER (WHERE final_effect = 'allow' AND resource_type = 'FEATURE'), ARRAY[]::text[]),
        COALESCE(ARRAY_AGG(DISTINCT route_pattern) FILTER (WHERE final_effect = 'allow' AND resource_type = 'SCREEN' AND route_pattern IS NOT NULL), ARRAY[]::text[])
    INTO v_allowed, v_denied, v_scopes, v_screens, v_tabs, v_features, v_routes
    FROM merged;

    SELECT COALESCE(jsonb_object_agg(grp_key, actions_arr), '{}'::jsonb)
    INTO v_crud
    FROM (
        SELECT
            c.module_id || '.' || c.screen_key AS grp_key,
            jsonb_agg(c.action ORDER BY c.action) AS actions_arr
        FROM public.rbac_permission_catalog c
        WHERE c.resource_type = 'CRUD'
          AND c.permission_key = ANY(v_allowed)
        GROUP BY 1
    ) t;

    RETURN jsonb_build_object(
        'role_id', v_role.id,
        'role_name', v_role.name,
        'role_code', v_role.code,
        'display_name', COALESCE(v_role.display_name, v_role.name),
        'is_system_root', v_is_root,
        'inherit_permissions', COALESCE(v_role.inherit_permissions, TRUE),
        'portal_access', to_jsonb(COALESCE(v_role.portal_access, ARRAY['ADMIN']::text[])),
        'default_scope', COALESCE(v_role.default_scope, 'INSTITUTE'),
        'perm_version', v_perm_version,
        'allowed_keys', to_jsonb(v_allowed),
        'denied_keys', to_jsonb(v_denied),
        'scopes_by_key', v_scopes,
        'screens', to_jsonb(v_screens),
        'tabs', to_jsonb(v_tabs),
        'features', to_jsonb(v_features),
        'routes', to_jsonb(v_routes),
        'crud', v_crud
    );
END;
$$;
