-- =============================================================================
-- Migration 125: Guard unassigned v_role RECORD in fn_rbac_get_effective_permissions
-- Fixes PL/pgSQL runtime error:
--   record "v_role" is not assigned yet
--   CONTEXT: SQL expression "v_role_found AND v_role.institute_id IS NULL ..."
-- when p_role_id and profile.role_id are NULL (PL/pgSQL evaluates full boolean IF).
-- =============================================================================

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
    v_role public.app_roles%ROWTYPE;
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

    IF v_role_found THEN
        IF v_role.institute_id IS NULL AND v_eff_institute IS NOT NULL AND p_role_id IS NULL THEN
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
