-- ============================================================================
-- Migration 115: Platform RBAC Critic Audit Fixes & Notification Inbox SPs
-- 1. Seeds missing catalog permissions (`platform.ai.crud.update`,
--    `platform.feature.switch_institution`) and grants them to system owner.
-- 2. Bridges `fn_master_resolve_role_permissions` to live
--    `fn_platform_get_effective_permissions` so shared company endpoints
--    (`/api/finance`, `/api/hr/*`, `/api/lms`, `/api/campus`, `/api/live-chat`,
--     `/api/contact`, `/api/documents`, `/api/xp`, etc.) always enforce live
--    platform roles & per-user overrides.
-- 3. Adds stored procedures for platform inbox notification mutations so
--    `api/app/platform/operations.py` uses SPs instead of inline SQL.
-- ============================================================================

-- 1. Missing permission catalog keys used in runtime code
INSERT INTO public.platform_permissions (
    permission_key, module_key, module_name, portal, pillar,
    screen_key, tab_key, feature_key, resource_type, action,
    route_pattern, label, description, is_sensitive, display_order
)
VALUES
    (
        'platform.ai.crud.update',
        'ai',
        'AI Intelligence Chat',
        'ADMIN',
        'Company Command',
        'ai_chat',
        NULL,
        NULL,
        'CRUD',
        'update',
        '/platform/ai-chat',
        'Update AI Sessions & Prompts',
        'Modify Antigravity / AI session state, feedback, and configuration.',
        FALSE,
        925
    ),
    (
        'platform.feature.switch_institution',
        'institutes',
        'Partner Accounts',
        'ADMIN',
        'Partners & Ecosystem',
        'institutes',
        NULL,
        'switch_institution',
        'FEATURE',
        'execute',
        '/platform/institutes',
        'Switch Organization / Cross-Tenant Context',
        'Allows switching active organization/partner context via X-Institute-Id.',
        TRUE,
        926
    )
ON CONFLICT (permission_key) DO UPDATE SET
    module_key    = EXCLUDED.module_key,
    module_name   = EXCLUDED.module_name,
    portal        = EXCLUDED.portal,
    pillar        = EXCLUDED.pillar,
    screen_key    = EXCLUDED.screen_key,
    feature_key   = EXCLUDED.feature_key,
    resource_type = EXCLUDED.resource_type,
    action        = EXCLUDED.action,
    route_pattern = EXCLUDED.route_pattern,
    label         = EXCLUDED.label,
    description   = EXCLUDED.description,
    is_sensitive  = EXCLUDED.is_sensitive,
    display_order = EXCLUDED.display_order;

INSERT INTO public.platform_role_permissions (
    role_id, permission_key, effect, scope_level, updated_at
)
SELECT
    r.id,
    k.permission_key,
    'allow',
    'PLATFORM',
    NOW()
FROM public.platform_roles r
CROSS JOIN (
    VALUES ('platform.ai.crud.update'), ('platform.feature.switch_institution')
) AS k(permission_key)
WHERE r.is_system_owner = TRUE
ON CONFLICT (role_id, permission_key) DO NOTHING;

-- 2. Bridge fn_master_resolve_role_permissions to live platform RBAC
CREATE OR REPLACE FUNCTION public.fn_master_resolve_role_permissions(p_master_user_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'pg_catalog'
AS $$
DECLARE
    v_user          RECORD;
    v_platform_uid  UUID;
    v_platform_own  BOOLEAN := FALSE;
    v_eff           JSONB;
    v_allowed       TEXT[] := ARRAY[]::TEXT[];
    v_denied        TEXT[] := ARRAY[]::TEXT[];
    v_plat_allowed  TEXT[] := ARRAY[]::TEXT[];
    v_plat_denied   TEXT[] := ARRAY[]::TEXT[];
BEGIN
    SELECT u.id, u.auth_user_id, u.email, u.is_company_owner, u.role_id,
           COALESCE(LOWER(r.code), '') AS role_code
    INTO v_user
    FROM public.master_users u
    LEFT JOIN public.master_roles r ON r.id = u.role_id
    WHERE (u.id = p_master_user_id OR u.auth_user_id = p_master_user_id)
      AND u.deleted_at IS NULL
    LIMIT 1;

    -- Resolve matching platform_users row (handles both master_users & direct platform_users UUIDs)
    SELECT pu.id, COALESCE(pu.is_platform_owner, FALSE)
    INTO v_platform_uid, v_platform_own
    FROM public.platform_users pu
    WHERE pu.deleted_at IS NULL
      AND (
          pu.id = p_master_user_id
          OR (v_user.id IS NOT NULL AND pu.id = v_user.id)
          OR (v_user.auth_user_id IS NOT NULL AND pu.id = v_user.auth_user_id)
          OR (NULLIF(TRIM(COALESCE(v_user.email, '')), '') IS NOT NULL AND LOWER(TRIM(pu.email)) = LOWER(TRIM(v_user.email)))
      )
      AND LOWER(COALESCE(pu.status, 'active')) = 'active'
    ORDER BY (pu.id = p_master_user_id) DESC
    LIMIT 1;

    IF v_user.id IS NULL AND v_platform_uid IS NULL THEN
        RETURN jsonb_build_object('found', FALSE, 'allowed', '[]'::jsonb, 'denied', '[]'::jsonb);
    END IF;

    IF COALESCE(v_user.is_company_owner, FALSE) OR COALESCE(v_platform_own, FALSE) THEN
        RETURN jsonb_build_object(
            'found', TRUE,
            'is_company_owner', TRUE,
            'role_code', COALESCE(NULLIF(v_user.role_code, ''), 'platform_owner'),
            'allowed', '["*"]'::jsonb,
            'denied', '[]'::jsonb
        );
    END IF;

    IF v_user.id IS NOT NULL THEN
        SELECT COALESCE(array_agg(DISTINCT mrp.permission_key), ARRAY[]::TEXT[])
        INTO v_allowed
        FROM public.master_role_permissions mrp
        WHERE mrp.role_id = v_user.role_id;

        SELECT COALESCE(array_agg(DISTINCT o.permission_key), ARRAY[]::TEXT[])
        INTO v_denied
        FROM public.master_user_permission_overrides o
        WHERE o.user_id = v_user.id AND o.effect = 'deny';

        v_allowed := v_allowed || COALESCE((
            SELECT array_agg(DISTINCT o.permission_key)
            FROM public.master_user_permission_overrides o
            WHERE o.user_id = v_user.id AND o.effect = 'allow'
        ), ARRAY[]::TEXT[]);
    END IF;

    IF v_platform_uid IS NOT NULL THEN
        v_eff := public.fn_platform_get_effective_permissions(v_platform_uid, NULL);
        IF jsonb_typeof(v_eff->'allowed_keys') = 'array' THEN
            SELECT COALESCE(array_agg(x), ARRAY[]::TEXT[])
            INTO v_plat_allowed
            FROM jsonb_array_elements_text(v_eff->'allowed_keys') AS x;
        END IF;
        IF jsonb_typeof(v_eff->'denied_keys') = 'array' THEN
            SELECT COALESCE(array_agg(x), ARRAY[]::TEXT[])
            INTO v_plat_denied
            FROM jsonb_array_elements_text(v_eff->'denied_keys') AS x;
        END IF;
        v_allowed := ARRAY(
            SELECT DISTINCT k FROM unnest(v_allowed || v_plat_allowed) AS k
            WHERE k IS NOT NULL AND k <> ''
        );
        v_denied := ARRAY(
            SELECT DISTINCT k FROM unnest(v_denied || v_plat_denied) AS k
            WHERE k IS NOT NULL AND k <> ''
        );
    END IF;

    -- Explicit deny always wins
    v_allowed := ARRAY(
        SELECT DISTINCT k FROM unnest(v_allowed) AS k
        WHERE NOT (k = ANY(v_denied))
    );

    RETURN jsonb_build_object(
        'found', TRUE,
        'is_company_owner', FALSE,
        'role_code', COALESCE(NULLIF(v_user.role_code, ''), NULLIF(v_eff->>'role_code', ''), 'platform_staff'),
        'allowed', to_jsonb(COALESCE(v_allowed, ARRAY[]::TEXT[])),
        'denied', to_jsonb(COALESCE(v_denied, ARRAY[]::TEXT[]))
    );
END;
$$;

-- 3. Stored procedures for Platform Notification Inbox mutations
CREATE OR REPLACE FUNCTION public.fn_platform_inbox_create(
    p_actor_id UUID,
    p_title TEXT,
    p_description TEXT,
    p_category TEXT DEFAULT 'Platform',
    p_priority TEXT DEFAULT 'normal',
    p_status TEXT DEFAULT 'New',
    p_action_url TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_catalog'
AS $$
DECLARE
    v_title TEXT := NULLIF(TRIM(COALESCE(p_title, '')), '');
    v_desc TEXT;
    v_cat TEXT := COALESCE(NULLIF(TRIM(COALESCE(p_category, '')), ''), 'Platform');
    v_prio TEXT := LOWER(COALESCE(NULLIF(TRIM(COALESCE(p_priority, '')), ''), 'normal'));
    v_status TEXT := COALESCE(NULLIF(TRIM(COALESCE(p_status, '')), ''), 'New');
    v_is_read BOOLEAN := (LOWER(v_status) = 'resolved');
    v_row JSONB;
BEGIN
    IF v_title IS NULL THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Alert title is required');
    END IF;
    v_desc := COALESCE(NULLIF(TRIM(COALESCE(p_description, '')), ''), v_title);
    IF v_prio NOT IN ('critical', 'high', 'warning') THEN
        v_prio := 'normal';
    END IF;

    INSERT INTO public.notifications (
        user_id, title, message, body, type, category, priority,
        status, is_read, action_url, portal_scope, created_by, created_at
    )
    VALUES (
        NULL, v_title, v_desc, v_desc, v_cat, v_cat, v_prio,
        v_status, v_is_read, NULLIF(TRIM(COALESCE(p_action_url, '')), ''), 'platform', p_actor_id, NOW()
    )
    RETURNING to_jsonb(notifications.*) || jsonb_build_object('id', id::text) INTO v_row;

    RETURN jsonb_build_object('success', TRUE, 'data', COALESCE(v_row, '{}'::jsonb));
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_platform_inbox_update(
    p_actor_id UUID,
    p_notification_id UUID,
    p_payload JSONB,
    p_can_manage BOOLEAN DEFAULT FALSE
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_catalog'
AS $$
DECLARE
    v_has_content_edit BOOLEAN;
    v_prio TEXT;
    v_status TEXT;
    v_is_read BOOLEAN;
    v_row JSONB;
    v_owner_uid UUID;
BEGIN
    v_has_content_edit := (
        (p_payload ? 'title' AND NULLIF(TRIM(COALESCE(p_payload->>'title', '')), '') IS NOT NULL) OR
        (p_payload ? 'description' AND p_payload->'description' <> 'null'::jsonb) OR
        (p_payload ? 'priority' AND p_payload->'priority' <> 'null'::jsonb) OR
        (p_payload ? 'category' AND p_payload->'category' <> 'null'::jsonb) OR
        (p_payload ? 'action_url' AND p_payload->'action_url' <> 'null'::jsonb)
    );

    IF v_has_content_edit THEN
        IF NOT COALESCE(p_can_manage, FALSE) THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 403, 'error', 'Platform notification manage permission required');
        END IF;

        IF p_payload ? 'priority' AND p_payload->'priority' <> 'null'::jsonb THEN
            v_prio := LOWER(TRIM(COALESCE(p_payload->>'priority', 'normal')));
            IF v_prio NOT IN ('critical', 'high', 'warning') THEN
                v_prio := 'normal';
            END IF;
        END IF;

        IF p_payload ? 'status' AND p_payload->'status' <> 'null'::jsonb THEN
            v_status := TRIM(COALESCE(p_payload->>'status', ''));
        END IF;

        UPDATE public.notifications n
        SET updated_at = NOW(),
            updated_by = p_actor_id,
            title = CASE WHEN p_payload ? 'title' AND p_payload->'title' <> 'null'::jsonb THEN TRIM(p_payload->>'title') ELSE n.title END,
            message = CASE WHEN p_payload ? 'description' AND p_payload->'description' <> 'null'::jsonb THEN TRIM(p_payload->>'description') ELSE n.message END,
            body = CASE WHEN p_payload ? 'description' AND p_payload->'description' <> 'null'::jsonb THEN TRIM(p_payload->>'description') ELSE n.body END,
            category = CASE WHEN p_payload ? 'category' AND p_payload->'category' <> 'null'::jsonb THEN TRIM(p_payload->>'category') ELSE n.category END,
            priority = COALESCE(v_prio, n.priority),
            action_url = CASE WHEN p_payload ? 'action_url' AND p_payload->'action_url' <> 'null'::jsonb THEN NULLIF(TRIM(p_payload->>'action_url'), '') ELSE n.action_url END,
            status = COALESCE(NULLIF(v_status, ''), n.status),
            is_read = CASE
                WHEN p_payload ? 'is_read' AND p_payload->'is_read' <> 'null'::jsonb THEN (p_payload->>'is_read')::boolean
                WHEN LOWER(COALESCE(v_status, '')) = 'resolved' THEN TRUE
                WHEN LOWER(COALESCE(v_status, '')) = 'new' THEN FALSE
                ELSE n.is_read
            END
        WHERE n.id = p_notification_id
        RETURNING to_jsonb(n.*) || jsonb_build_object('id', n.id::text) INTO v_row;

        IF v_row IS NULL THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Notification not found');
        END IF;
        RETURN jsonb_build_object('success', TRUE, 'data', v_row, 'updated', TRUE);
    END IF;

    v_is_read := COALESCE((p_payload->>'is_read')::boolean, TRUE);
    v_status := NULLIF(TRIM(COALESCE(p_payload->>'status', '')), '');

    SELECT user_id INTO v_owner_uid FROM public.notifications WHERE id = p_notification_id LIMIT 1;
    IF v_owner_uid IS NULL THEN
        INSERT INTO public.notification_read_receipts (notification_id, user_id, is_read, status, read_at)
        VALUES (
            p_notification_id, p_actor_id, v_is_read,
            COALESCE(v_status, CASE WHEN v_is_read THEN 'Resolved' ELSE 'New' END),
            NOW()
        )
        ON CONFLICT (notification_id, user_id) DO UPDATE SET
            is_read = EXCLUDED.is_read,
            status = COALESCE(NULLIF(v_status, ''), public.notification_read_receipts.status),
            read_at = CASE WHEN EXCLUDED.is_read THEN NOW() ELSE public.notification_read_receipts.read_at END,
            updated_at = NOW();
    ELSE
        UPDATE public.notifications
        SET is_read = v_is_read,
            status = COALESCE(v_status, status),
            read_at = CASE WHEN v_is_read THEN COALESCE(read_at, NOW()) ELSE read_at END,
            updated_at = NOW()
        WHERE id = p_notification_id AND user_id = p_actor_id;
    END IF;

    RETURN jsonb_build_object('success', TRUE, 'updated', TRUE);
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_platform_inbox_bulk_update(
    p_actor_id UUID,
    p_ids UUID[],
    p_action TEXT DEFAULT 'read'
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_catalog'
AS $$
DECLARE
    v_act TEXT := LOWER(COALESCE(NULLIF(TRIM(p_action), ''), 'read'));
BEGIN
    IF p_ids IS NULL OR COALESCE(array_length(p_ids, 1), 0) = 0 THEN
        RETURN jsonb_build_object('success', TRUE);
    END IF;

    IF v_act = 'delete' THEN
        DELETE FROM public.notifications WHERE id = ANY(p_ids) AND user_id = p_actor_id;
        INSERT INTO public.notification_read_receipts (notification_id, user_id, is_read, is_dismissed, read_at)
        SELECT n.id, p_actor_id, TRUE, TRUE, NOW()
        FROM public.notifications n
        WHERE n.id = ANY(p_ids) AND n.user_id IS NULL
        ON CONFLICT (notification_id, user_id) DO UPDATE
        SET is_dismissed = TRUE, is_read = TRUE, updated_at = NOW();
    ELSIF v_act IN ('read', 'resolve') THEN
        UPDATE public.notifications
        SET is_read = TRUE,
            read_at = COALESCE(read_at, NOW()),
            status = CASE WHEN v_act = 'resolve' THEN 'Resolved' ELSE status END,
            updated_at = NOW()
        WHERE id = ANY(p_ids) AND user_id = p_actor_id;

        INSERT INTO public.notification_read_receipts (notification_id, user_id, is_read, status, read_at)
        SELECT n.id, p_actor_id, TRUE,
               CASE WHEN v_act = 'resolve' THEN 'Resolved' ELSE NULL END,
               NOW()
        FROM public.notifications n
        WHERE n.id = ANY(p_ids) AND n.user_id IS NULL
        ON CONFLICT (notification_id, user_id) DO UPDATE
        SET is_read = TRUE,
            status = COALESCE(EXCLUDED.status, public.notification_read_receipts.status),
            read_at = COALESCE(public.notification_read_receipts.read_at, NOW()),
            updated_at = NOW();
    ELSIF v_act = 'unread' THEN
        UPDATE public.notifications
        SET is_read = FALSE, updated_at = NOW()
        WHERE id = ANY(p_ids) AND user_id = p_actor_id;
        DELETE FROM public.notification_read_receipts
        WHERE notification_id = ANY(p_ids) AND user_id = p_actor_id;
    END IF;

    RETURN jsonb_build_object('success', TRUE);
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_platform_inbox_dismiss(
    p_actor_id UUID,
    p_notification_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_catalog'
AS $$
DECLARE
    v_owner_uid UUID;
    v_found BOOLEAN := FALSE;
BEGIN
    SELECT TRUE, user_id INTO v_found, v_owner_uid
    FROM public.notifications WHERE id = p_notification_id LIMIT 1;

    IF v_found AND v_owner_uid IS NULL THEN
        INSERT INTO public.notification_read_receipts (notification_id, user_id, is_read, is_dismissed, read_at)
        VALUES (p_notification_id, p_actor_id, TRUE, TRUE, NOW())
        ON CONFLICT (notification_id, user_id) DO UPDATE
        SET is_dismissed = TRUE, is_read = TRUE, updated_at = NOW();
    ELSE
        DELETE FROM public.notifications WHERE id = p_notification_id AND user_id = p_actor_id;
    END IF;
    RETURN jsonb_build_object('success', TRUE);
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_platform_inbox_mark_all_read(
    p_actor_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_catalog'
AS $$
DECLARE
    v_marked INT := 0;
    v_cnt INT := 0;
BEGIN
    UPDATE public.platform_notification_deliveries
    SET delivery_status = 'read',
        read_at = COALESCE(read_at, NOW())
    WHERE delivery_status IN ('queued', 'sent', 'delivered');
    GET DIAGNOSTICS v_cnt = ROW_COUNT;
    v_marked := v_marked + COALESCE(v_cnt, 0);

    IF p_actor_id IS NOT NULL THEN
        UPDATE public.notifications
        SET is_read = TRUE, read_at = COALESCE(read_at, NOW()), updated_at = NOW()
        WHERE user_id = p_actor_id AND COALESCE(is_read, FALSE) = FALSE;
        GET DIAGNOSTICS v_cnt = ROW_COUNT;
        v_marked := v_marked + COALESCE(v_cnt, 0);

        INSERT INTO public.notification_read_receipts (notification_id, user_id, is_read, read_at)
        SELECT n.id, p_actor_id, TRUE, NOW()
        FROM public.notifications n
        WHERE n.user_id IS NULL
          AND COALESCE(n.portal_scope, 'all') IN ('all', 'platform')
        ON CONFLICT (notification_id, user_id) DO UPDATE
        SET is_read = TRUE,
            read_at = COALESCE(public.notification_read_receipts.read_at, NOW()),
            updated_at = NOW();
        GET DIAGNOSTICS v_cnt = ROW_COUNT;
        v_marked := v_marked + COALESCE(v_cnt, 0);
    END IF;

    RETURN jsonb_build_object('success', TRUE, 'marked', v_marked);
END;
$$;
