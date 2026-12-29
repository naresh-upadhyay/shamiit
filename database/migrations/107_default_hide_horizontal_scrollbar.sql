-- =============================================================================
-- Migration 107: Default-hide horizontal scrollbars globally (Master App)
-- Horizontal scrollbars are hidden by default across the application and only
-- appear when a user explicitly enables "Show Horizontal Scrollbars".
-- =============================================================================

BEGIN;

-- 1. Flip column defaults to TRUE (hidden by default)
ALTER TABLE public.master_users
    ALTER COLUMN preferred_hide_horizontal_scrollbar SET DEFAULT TRUE;

ALTER TABLE public.platform_users
    ALTER COLUMN preferred_hide_horizontal_scrollbar SET DEFAULT TRUE;

ALTER TABLE public.profiles
    ALTER COLUMN preferred_hide_horizontal_scrollbar SET DEFAULT TRUE;

-- 2. Apply new global default to existing rows
UPDATE public.master_users
SET preferred_hide_horizontal_scrollbar = TRUE
WHERE preferred_hide_horizontal_scrollbar IS DISTINCT FROM TRUE;

UPDATE public.platform_users
SET preferred_hide_horizontal_scrollbar = TRUE
WHERE preferred_hide_horizontal_scrollbar IS DISTINCT FROM TRUE;

UPDATE public.profiles
SET preferred_hide_horizontal_scrollbar = TRUE
WHERE preferred_hide_horizontal_scrollbar IS DISTINCT FROM TRUE;

-- 3. Update fn_platform_compat_my_profile fallback from FALSE -> TRUE
CREATE OR REPLACE FUNCTION public.fn_platform_compat_my_profile(p_user_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
AS $function$
DECLARE
    v_user RECORD;
    v_sessions JSONB;
    v_logs JSONB;
    v_docs JSONB;
    v_profile JSONB;
BEGIN
    SELECT * INTO v_user FROM public.platform_users WHERE id = p_user_id;
    IF NOT FOUND THEN RETURN jsonb_build_object('success', FALSE, 'error', 'User not found'); END IF;

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', s.id,
        'device_name', COALESCE(s.device_name, 'Web Browser'),
        'browser_name', COALESCE(s.browser_name, 'Chrome'),
        'ip_address', COALESCE(s.ip_address, '127.0.0.1'),
        'is_current', TRUE,
        'last_active_at', COALESCE(s.last_seen_at, s.created_at),
        'created_at', s.created_at
    ) ORDER BY s.created_at DESC), '[]'::jsonb)
    INTO v_sessions
    FROM public.platform_admin_sessions s
    WHERE s.platform_user_id = p_user_id AND s.revoked_at IS NULL AND s.expires_at > NOW();

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', l.id,
        'action', l.action,
        'resource', l.resource,
        'status', l.status,
        'ip_address', l.ip_address,
        'created_at', l.created_at
    ) ORDER BY l.created_at DESC), '[]'::jsonb)
    INTO v_logs
    FROM (SELECT * FROM public.platform_audit_logs WHERE actor_id = p_user_id ORDER BY created_at DESC LIMIT 20) l;

    SELECT COALESCE(jsonb_agg(row_to_json(d) ORDER BY d.created_at DESC), '[]'::jsonb)
    INTO v_docs
    FROM public.platform_user_documents d WHERE d.platform_user_id = p_user_id;

    v_profile := jsonb_build_object(
        'id', v_user.id,
        'email', v_user.email,
        'full_name', v_user.full_name,
        'phone', COALESCE(v_user.phone, ''),
        'avatar_url', v_user.avatar_url,
        'role', CASE WHEN COALESCE(v_user.is_platform_owner, FALSE) THEN 'platform_owner' ELSE 'platform_staff' END,
        'is_platform_user', TRUE,
        'is_platform_owner', COALESCE(v_user.is_platform_owner, FALSE),
        'all_institutes_scope', COALESCE(v_user.all_institutes_scope, TRUE),
        'department', COALESCE(v_user.department, 'Platform Administration'),
        'designation', COALESCE(v_user.designation, 'Platform Owner'),
        'bio', COALESCE(v_user.bio, ''),
        'date_of_birth', COALESCE(v_user.date_of_birth, '01/01/1990'),
        'gender', COALESCE(v_user.gender, 'Prefer not to say'),
        'blood_group', COALESCE(v_user.blood_group, 'O+'),
        'nationality', COALESCE(v_user.nationality, 'Indian'),
        'religion', COALESCE(v_user.religion, ''),
        'category', COALESCE(v_user.category, 'General'),
        'preferred_language', COALESCE(v_user.language, 'English (US)'),
        'timezone', COALESCE(v_user.timezone, '(GMT +05:30) Asia/Kolkata'),
        'preferred_theme', COALESCE(v_user.preferred_theme, 'Light'),
        'preferred_primary_color', COALESCE(v_user.preferred_primary_color, '#10B981'),
        'preferred_zoom_scale', COALESCE(v_user.preferred_zoom_scale, 1.00),
        'preferred_hide_horizontal_scrollbar', COALESCE(v_user.preferred_hide_horizontal_scrollbar, TRUE),
        'address', COALESCE(v_user.address, ''),
        'address_line1', COALESCE(v_user.address_line1, v_user.address, ''),
        'address_line2', COALESCE(v_user.address_line2, ''),
        'city', COALESCE(v_user.city, ''),
        'state', COALESCE(v_user.state, ''),
        'pincode', COALESCE(v_user.pincode, ''),
        'country', COALESCE(v_user.country, 'India'),
        'alternative_email', COALESCE(v_user.alternative_email, ''),
        'alternative_phone', COALESCE(v_user.alternative_phone, ''),
        'emergency_contact_name', COALESCE(v_user.emergency_contact_name, ''),
        'emergency_contact_relation', COALESCE(v_user.emergency_contact_relation, ''),
        'emergency_contact_phone', COALESCE(v_user.emergency_contact_phone, ''),
        'email_notifications', COALESCE(v_user.email_notifications, TRUE),
        'sms_alerts', COALESCE(v_user.sms_alerts, FALSE),
        'push_notifications', COALESCE(v_user.push_notifications, TRUE),
        'weekly_reports', COALESCE(v_user.weekly_reports, TRUE),
        'notification_topics', COALESCE(v_user.notification_topics, '{}'::jsonb),
        'two_factor_enabled', COALESCE(v_user.mfa_enabled, FALSE),
        'has_2fa_secret', (v_user.mfa_secret_enc IS NOT NULL),
        'documents', v_docs
    );

    RETURN jsonb_build_object(
        'success', TRUE,
        'profile', v_profile,
        'sessions', v_sessions,
        'audit_logs', v_logs
    );
END;
$function$;

-- 4. Update fn_platform_resolve_identity fallback from FALSE -> TRUE
CREATE OR REPLACE FUNCTION public.fn_platform_resolve_identity(p_user_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
AS $function$
DECLARE
    v_user RECORD;
    v_roles JSONB := '[]'::jsonb;
    v_perms TEXT[] := ARRAY[]::text[];
    v_scopes UUID[] := ARRAY[]::uuid[];
    v_is_owner BOOLEAN := FALSE;
BEGIN
    SELECT * INTO v_user
    FROM public.platform_users
    WHERE id = p_user_id AND deleted_at IS NULL
    LIMIT 1;

    IF NOT FOUND THEN
        RETURN jsonb_build_object('is_platform_user', FALSE);
    END IF;

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', r.id,
        'code', r.code,
        'name', r.name,
        'display_name', r.display_name,
        'hierarchy_level', r.hierarchy_level,
        'is_system_owner', r.is_system_owner
    ) ORDER BY r.hierarchy_level, r.code), '[]'::jsonb)
    INTO v_roles
    FROM public.platform_user_roles pur
    JOIN public.platform_roles r ON r.id = pur.role_id
    WHERE pur.platform_user_id = p_user_id
      AND pur.is_active = TRUE
      AND r.is_active = TRUE;

    v_is_owner := COALESCE(v_user.is_platform_owner, FALSE) OR EXISTS (
        SELECT 1
        FROM public.platform_user_roles pur
        JOIN public.platform_roles r ON r.id = pur.role_id
        WHERE pur.platform_user_id = p_user_id
          AND pur.is_active = TRUE
          AND r.is_active = TRUE
          AND r.is_system_owner = TRUE
    );

    IF v_is_owner THEN
        SELECT COALESCE(ARRAY_AGG(permission_key ORDER BY display_order), ARRAY[]::text[])
        INTO v_perms
        FROM public.platform_permissions;
    ELSE
        SELECT COALESCE(ARRAY_AGG(DISTINCT rp.permission_key), ARRAY[]::text[])
        INTO v_perms
        FROM public.platform_user_roles pur
        JOIN public.platform_roles r ON r.id = pur.role_id AND r.is_active = TRUE
        JOIN public.platform_role_permissions rp ON rp.role_id = r.id AND rp.effect = 'allow'
        WHERE pur.platform_user_id = p_user_id
          AND pur.is_active = TRUE
          AND NOT EXISTS (
              SELECT 1
              FROM public.platform_user_roles pur2
              JOIN public.platform_role_permissions rp2 ON rp2.role_id = pur2.role_id
              WHERE pur2.platform_user_id = p_user_id
                AND pur2.is_active = TRUE
                AND rp2.permission_key = rp.permission_key
                AND rp2.effect = 'deny'
          );
    END IF;

    SELECT COALESCE(ARRAY_AGG(institute_id), ARRAY[]::uuid[])
    INTO v_scopes
    FROM public.platform_user_institute_scopes
    WHERE platform_user_id = p_user_id;

    RETURN jsonb_build_object(
        'is_platform_user', TRUE,
        'id', v_user.id,
        'email', v_user.email,
        'full_name', v_user.full_name,
        'phone', v_user.phone,
        'avatar_url', v_user.avatar_url,
        'department', v_user.department,
        'designation', v_user.designation,
        'bio', v_user.bio,
        'timezone', COALESCE(v_user.timezone, 'Asia/Kolkata'),
        'language', COALESCE(v_user.language, 'English (US)'),
        'preferred_theme', COALESCE(v_user.preferred_theme, 'Light'),
        'preferred_primary_color', COALESCE(v_user.preferred_primary_color, '#10B981'),
        'preferred_zoom_scale', COALESCE(v_user.preferred_zoom_scale, 1.00),
        'preferred_hide_horizontal_scrollbar', COALESCE(v_user.preferred_hide_horizontal_scrollbar, TRUE),
        'email_notifications', COALESCE(v_user.email_notifications, TRUE),
        'sms_alerts', COALESCE(v_user.sms_alerts, FALSE),
        'push_notifications', COALESCE(v_user.push_notifications, TRUE),
        'weekly_reports', COALESCE(v_user.weekly_reports, TRUE),
        'system_alert_sounds', COALESCE(v_user.system_alert_sounds, TRUE),
        'notification_topics', COALESCE(v_user.notification_topics, '{}'::jsonb),
        'status', v_user.status,
        'is_platform_owner', v_is_owner,
        'mfa_enabled', v_user.mfa_enabled,
        'mfa_enforced', v_user.mfa_enforced,
        'all_institutes_scope', v_user.all_institutes_scope,
        'scoped_institute_ids', to_jsonb(v_scopes),
        'roles', v_roles,
        'permissions', to_jsonb(v_perms),
        'last_login_at', v_user.last_login_at
    );
END;
$function$;

COMMIT;
