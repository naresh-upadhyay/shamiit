-- ============================================================================
-- Migration 120: Fix Notification Read Receipt NOT NULL status/read_at +
--               Restrict Default Infra Permissions to SRE / Technical Roles
-- ============================================================================

BEGIN;

-- 1. Ensure fn_platform_inbox_update never inserts NULL into NOT NULL columns
--    notification_read_receipts.status / read_at when marking broadcasts read.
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

GRANT EXECUTE ON FUNCTION public.fn_platform_inbox_update(UUID, UUID, JSONB, BOOLEAN) TO PUBLIC;

-- 1b. Fix text = uuid type mismatch in fn_resolve_platform_user_id when
--     resolving public.profiles.user_id (TEXT) against p_user_id (UUID).
CREATE OR REPLACE FUNCTION public.fn_resolve_platform_user_id(p_user_id UUID)
RETURNS UUID
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_uid UUID;
    v_email TEXT;
BEGIN
    IF p_user_id IS NULL THEN
        RETURN NULL;
    END IF;

    SELECT id INTO v_uid FROM public.platform_users WHERE id = p_user_id AND deleted_at IS NULL LIMIT 1;
    IF v_uid IS NOT NULL THEN
        RETURN v_uid;
    END IF;

    SELECT email INTO v_email FROM public.master_users WHERE (id = p_user_id OR auth_user_id = p_user_id) AND deleted_at IS NULL LIMIT 1;
    IF v_email IS NULL THEN
        SELECT email INTO v_email FROM public.profiles WHERE id = p_user_id OR user_id = p_user_id::text LIMIT 1;
    END IF;

    IF v_email IS NOT NULL THEN
        SELECT id INTO v_uid FROM public.platform_users WHERE LOWER(email) = LOWER(v_email) AND deleted_at IS NULL LIMIT 1;
        IF v_uid IS NOT NULL THEN
            RETURN v_uid;
        END IF;
    END IF;

    RETURN NULL;
END;
$$;

GRANT EXECUTE ON FUNCTION public.fn_resolve_platform_user_id(UUID) TO PUBLIC;

-- 2. Strip over-broad server infrastructure (`infra`) permissions mistakenly
--    backfilled onto non-technical seeded system roles (`PLATFORM_SUPPORT`,
--    `BILLING_MANAGER`, `AUDITOR`) via platform.dashboard.read parity in migration 114.
DELETE FROM public.platform_role_permissions rp
USING public.platform_roles r, public.platform_permissions p
WHERE rp.role_id = r.id
  AND rp.permission_id = p.id
  AND p.module_key = 'infra'
  AND UPPER(COALESCE(r.code, '')) IN ('PLATFORM_SUPPORT', 'BILLING_MANAGER', 'AUDITOR');

-- Ensure technical / owner / super-admin roles still hold infra read access.
INSERT INTO public.platform_role_permissions (role_id, permission_id, permission_key, effect, scope_level)
SELECT r.id, p.id, p.permission_key, 'allow', 'PLATFORM'
FROM public.platform_roles r
JOIN public.platform_permissions p ON p.module_key = 'infra'
WHERE UPPER(COALESCE(r.code, '')) IN ('TECHNICAL_ADMIN', 'PLATFORM_SUPER_ADMIN', 'PLATFORM_OWNER')
  AND (p.resource_type IN ('SCREEN', 'TAB') OR (p.resource_type = 'CRUD' AND p.action = 'read'))
ON CONFLICT (role_id, permission_key) DO NOTHING;

COMMIT;
