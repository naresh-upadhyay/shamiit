-- ============================================================================
-- Migration 073: Company User Notification Topics, Role/Process Routing,
-- Dependency Chain Alerts & Cross-ID Platform Inbox Parity
-- ============================================================================
BEGIN;

-- 1. Topic preference columns on platform_users & master_users
ALTER TABLE public.platform_users
    ADD COLUMN IF NOT EXISTS notification_topics JSONB NOT NULL DEFAULT '{
        "server_health_alerts": null,
        "partner_lifecycle_approvals": true,
        "work_and_dependencies": true,
        "billing_and_revenue": null,
        "support_and_leads": true,
        "hr_and_approvals": true,
        "security_and_compliance": null
    }'::jsonb;

ALTER TABLE public.master_users
    ADD COLUMN IF NOT EXISTS notification_topics JSONB NOT NULL DEFAULT '{
        "server_health_alerts": null,
        "partner_lifecycle_approvals": true,
        "work_and_dependencies": true,
        "billing_and_revenue": null,
        "support_and_leads": true,
        "hr_and_approvals": true,
        "security_and_compliance": null
    }'::jsonb;

-- 2. Include notification_topics in fn_platform_resolve_identity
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
        'preferred_hide_horizontal_scrollbar', COALESCE(v_user.preferred_hide_horizontal_scrollbar, FALSE),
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

-- 3. Update notification topic preferences SP (mirrors between platform_users & master_users)
CREATE OR REPLACE FUNCTION public.fn_update_platform_notification_topics(
    p_user_id UUID,
    p_topics JSONB
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_merged JSONB;
    v_email TEXT;
BEGIN
    UPDATE public.platform_users
    SET notification_topics = COALESCE(notification_topics, '{}'::jsonb) || COALESCE(p_topics, '{}'::jsonb),
        updated_at = NOW()
    WHERE id = p_user_id AND deleted_at IS NULL
    RETURNING notification_topics, email INTO v_merged, v_email;

    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Platform user not found');
    END IF;

    UPDATE public.master_users
    SET notification_topics = v_merged,
        updated_at = NOW()
    WHERE id = p_user_id
       OR auth_user_id = p_user_id
       OR (v_email IS NOT NULL AND LOWER(email) = LOWER(v_email));

    RETURN jsonb_build_object('success', TRUE, 'notification_topics', v_merged);
END;
$function$;

-- 4. Update fn_resolve_notification_action_url with company infra/domain/billing/compliance/dependency routes
CREATE OR REPLACE FUNCTION public.fn_resolve_notification_action_url(
    p_reference_type text,
    p_reference_id uuid DEFAULT NULL::uuid,
    p_type text DEFAULT NULL::text,
    p_category text DEFAULT NULL::text,
    p_portal_scope text DEFAULT 'all'::text,
    p_metadata jsonb DEFAULT '{}'::jsonb
)
RETURNS text
LANGUAGE plpgsql
STABLE
AS $function$
DECLARE
    v_ref_type TEXT := LOWER(TRIM(COALESCE(p_reference_type, '')));
    v_type TEXT := LOWER(TRIM(COALESCE(p_type, '')));
    v_cat TEXT := LOWER(TRIM(COALESCE(p_category, '')));
    v_scope TEXT := LOWER(TRIM(COALESCE(p_portal_scope, 'all')));
    v_ref TEXT := COALESCE(p_reference_id::text, NULLIF(TRIM(COALESCE(p_metadata->>'entity_id', '')), ''));
    v_tab TEXT := NULLIF(TRIM(COALESCE(p_metadata->>'tab', '')), '');
BEGIN
    IF NULLIF(TRIM(COALESCE(p_metadata->>'action_url', '')), '') IS NOT NULL THEN
        RETURN p_metadata->>'action_url';
    END IF;

    IF v_scope = 'platform' THEN
        IF v_ref_type IN ('platform_work_item', 'platform_work_comment', 'work_item', 'work_dependency', 'work_blocker', 'work_unblocked')
           OR v_type IN ('work_assigned', 'work_updated', 'work_comment', 'work_approval', 'work_dependency', 'work_blocker', 'work_unblocked') THEN
            RETURN '/platform/work/board' || CASE WHEN v_ref IS NOT NULL THEN '?item_id=' || v_ref ELSE '' END;
        ELSIF v_ref_type IN ('infra_alert', 'server_health', 'infra_container')
           OR v_type IN ('infra_alert', 'server_health')
           OR v_cat IN ('infrastructure', 'infra') THEN
            RETURN '/platform/infra';
        ELSIF v_ref_type IN ('partner_domain', 'institute_domain', 'domain_ssl')
           OR v_type IN ('domain_verified', 'domain_ssl') THEN
            RETURN '/platform/domains';
        ELSIF v_ref_type IN ('partner_invoice', 'subscription_invoice', 'billing_invoice')
           OR v_type IN ('partner_invoice', 'billing_overdue', 'invoice_paid') THEN
            RETURN '/platform/subscriptions' || CASE WHEN v_ref IS NOT NULL THEN '?invoice_id=' || v_ref ELSE '' END;
        ELSIF v_ref_type IN ('breach_incident', 'compliance_agreement', 'retention_policy', 'subprocessor')
           OR v_type IN ('breach_incident', 'compliance_alert')
           OR v_cat = 'compliance' THEN
            RETURN '/platform/compliance';
        ELSIF v_ref_type IN ('backup_record', 'data_deletion_request', 'storage_quota')
           OR v_type IN ('backup_failed', 'data_deletion') THEN
            RETURN '/platform/data-backups';
        ELSIF v_ref_type IN ('platform_vault_secret', 'vault_secret') OR v_type = 'vault_secret' THEN
            RETURN '/platform/vault';
        ELSIF v_ref_type IN ('platform_calendar_event', 'platform_calendar_rsvp', 'schedule', 'calendar_event')
           OR v_type IN ('calendar_schedule', 'calendar_invite', 'calendar_rsvp') THEN
            RETURN '/platform/calendar' || CASE WHEN v_ref IS NOT NULL THEN '?event_id=' || v_ref ELSE '' END;
        ELSIF v_ref_type IN ('platform_message_thread', 'platform_message', 'message')
           OR v_type IN ('platform_message', 'message', 'direct_message') THEN
            RETURN '/platform/messages' || CASE WHEN v_ref IS NOT NULL THEN '?chat_id=' || v_ref ELSE '' END;
        ELSIF v_ref_type IN ('it_support_ticket', 'ticket', 'support_ticket')
           OR v_type IN ('ticket', 'support_ticket') THEN
            RETURN '/platform/tickets' || CASE WHEN v_ref IS NOT NULL THEN '?ticket_id=' || v_ref ELSE '' END;
        ELSIF v_ref_type IN ('support_session', 'support_access_approval') THEN
            RETURN '/platform/support-sessions' || CASE WHEN v_ref IS NOT NULL THEN '/' || v_ref ELSE '' END;
        ELSIF v_ref_type IN ('contact_query', 'website_enquiry', 'project_enquiry') THEN
            RETURN '/platform/contact-queries' || CASE WHEN v_ref IS NOT NULL THEN '?query_id=' || v_ref ELSE '' END;
        ELSIF v_ref_type IN ('website_meeting_booking', 'meeting_booking') THEN
            RETURN '/platform/meetings';
        ELSIF v_ref_type IN ('institute', 'partner')
           OR v_type IN ('partner_onboarded', 'partner_status_updated', 'partner_activated', 'partner_trial_extended') THEN
            RETURN '/platform/institutes' || CASE WHEN v_ref IS NOT NULL THEN '/' || v_ref ELSE '' END;
        ELSIF v_ref_type IN ('platform_announcement', 'announcement') OR v_cat = 'announcement' THEN
            RETURN '/platform/announcements';
        ELSIF v_ref_type IN ('leave_application', 'leave') THEN
            RETURN '/platform/hr/attendance?tab=1' || CASE WHEN v_ref IS NOT NULL THEN '&leave_id=' || v_ref ELSE '' END;
        ELSIF v_ref_type IN ('hr_policy', 'hr_document', 'document_approval') THEN
            RETURN '/platform/hr/policies';
        ELSIF v_ref_type IN ('recruitment', 'candidate', 'job_application') THEN
            RETURN '/platform/hr/recruitment';
        END IF;
        RETURN '/platform/notifications';
    END IF;

    IF v_ref_type IN ('group_message', 'direct_message', 'message') OR v_type IN ('message', 'direct_message', 'group_message') THEN
        RETURN '/admin/messaging' || CASE WHEN v_ref IS NOT NULL THEN '?chat_id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('live_chat', 'live_chat_conversation') OR v_type = 'live_chat' THEN
        RETURN '/admin/live-chat' || CASE WHEN v_ref IS NOT NULL THEN '?conv_id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('work_item', 'work_item_comment', 'work_approval', 'homework', 'work_dependency', 'work_blocker', 'work_unblocked')
       OR v_type IN ('work_assigned', 'work_updated', 'work_comment', 'work_approval', 'homework', 'work_dependency', 'work_blocker', 'work_unblocked') THEN
        RETURN '/admin/work' || CASE WHEN v_ref IS NOT NULL THEN '?item_id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('schedule', 'calendar_event', 'schedule_participant') OR v_type IN ('calendar_schedule', 'calendar_invite', 'calendar_rsvp') THEN
        RETURN '/admin/calendar' || CASE WHEN v_ref IS NOT NULL THEN '?event_id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('leave_application', 'leave') OR v_type IN ('leave_request', 'leave_decision') THEN
        RETURN '/admin/attendance?tab=1' || CASE WHEN v_ref IS NOT NULL THEN '&leave_id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('document_approval', 'user_document') THEN
        RETURN '/admin/documents' || CASE WHEN v_ref IS NOT NULL THEN '?doc_id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('hr_document', 'hr_policy', 'hr_acknowledgement') OR v_cat = 'hr' THEN
        RETURN '/admin/hr/policies' || CASE WHEN v_ref IS NOT NULL THEN '?policy_id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('recruitment', 'candidate', 'interview', 'onboarding') THEN
        RETURN '/admin/hr/recruitment' || CASE WHEN v_ref IS NOT NULL THEN '?id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('space_booking', 'booking') THEN
        RETURN '/admin/space-booking' || CASE WHEN v_ref IS NOT NULL THEN '?booking_id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('maintenance_request') THEN
        RETURN '/admin/maintenance' || CASE WHEN v_ref IS NOT NULL THEN '?request_id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('notice', 'announcement') OR v_cat IN ('announcement', 'notice') OR v_type IN ('announcement', 'notice', 'notice_approval') THEN
        RETURN '/admin/notices' || CASE WHEN v_ref IS NOT NULL THEN '?notice_id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('student_fee_invoice', 'payment_intent', 'fee', 'voucher', 'budget')
       OR v_cat IN ('payments', 'finance')
       OR v_type IN ('fee_pending', 'fee_overdue', 'payment_received', 'payment_verification', 'voucher_approval') THEN
        RETURN '/admin/fees' || CASE WHEN v_tab IS NOT NULL THEN '?tab=' || v_tab ELSE '' END || CASE WHEN v_ref IS NOT NULL THEN (CASE WHEN v_tab IS NOT NULL THEN '&id=' ELSE '?id=' END) || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('it_support_ticket', 'ticket') OR v_type IN ('ticket', 'support_ticket') THEN
        RETURN '/admin/tickets' || CASE WHEN v_ref IS NOT NULL THEN '?ticket_id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('contact_query', 'website_enquiry') OR v_type IN ('contact_query', 'inquiry') THEN
        RETURN '/admin/parent-requests' || CASE WHEN v_ref IS NOT NULL THEN '?query_id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('support_access_approval', 'support_session') THEN
        RETURN '/admin/alerts-notifications';
    END IF;

    RETURN '/admin/alerts-notifications';
END;
$function$;

-- 5. Company Role & Topic Notification Fanout SP (strictly internal company platform_users)
CREATE OR REPLACE FUNCTION public.fn_emit_platform_role_notifications(
    p_topic TEXT,
    p_role_codes TEXT[],
    p_permission_keys TEXT[],
    p_title TEXT,
    p_message TEXT,
    p_type TEXT,
    p_category TEXT DEFAULT 'Platform',
    p_priority TEXT DEFAULT 'normal',
    p_reference_id UUID DEFAULT NULL,
    p_reference_type TEXT DEFAULT NULL,
    p_action_url TEXT DEFAULT NULL,
    p_institute_id UUID DEFAULT NULL,
    p_exclude_user_id UUID DEFAULT NULL,
    p_metadata JSONB DEFAULT '{}'::JSONB,
    p_dedupe_prefix TEXT DEFAULT NULL
)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_uid UUID;
    v_count INT := 0;
    v_exclude_email TEXT;
    v_dedupe TEXT;
BEGIN
    IF NULLIF(BTRIM(COALESCE(p_title, '')), '') IS NULL THEN
        RETURN 0;
    END IF;

    IF p_exclude_user_id IS NOT NULL THEN
        SELECT LOWER(email) INTO v_exclude_email
        FROM (
            SELECT email FROM public.platform_users WHERE id = p_exclude_user_id
            UNION ALL
            SELECT email FROM public.master_users WHERE id = p_exclude_user_id
        ) ex
        WHERE email IS NOT NULL
        LIMIT 1;
    END IF;

    FOR v_uid IN
        SELECT pu.id
        FROM public.platform_users pu
        WHERE pu.deleted_at IS NULL
          AND LOWER(COALESCE(pu.status, 'active')) = 'active'
          AND COALESCE(pu.all_institutes_scope, TRUE) = TRUE
          AND (p_exclude_user_id IS NULL OR pu.id <> p_exclude_user_id)
          AND (v_exclude_email IS NULL OR LOWER(pu.email) <> v_exclude_email)
          -- Topic mute check takes highest precedence
          AND COALESCE(
              LOWER(NULLIF(BTRIM(CASE WHEN p_topic IS NOT NULL THEN pu.notification_topics ->> p_topic ELSE NULL END), '')),
              'auto'
          ) <> 'false'
          AND (
              -- Explicit user opt-in to this topic
              LOWER(COALESCE(CASE WHEN p_topic IS NOT NULL THEN pu.notification_topics ->> p_topic ELSE NULL END, '')) = 'true'
              -- Platform owner or system owner role
              OR COALESCE(pu.is_platform_owner, FALSE) = TRUE
              -- Explicit role match
              OR EXISTS (
                  SELECT 1
                  FROM public.platform_user_roles pur
                  JOIN public.platform_roles r ON r.id = pur.role_id
                  WHERE pur.platform_user_id = pu.id
                    AND pur.is_active = TRUE
                    AND r.is_active = TRUE
                    AND (
                        COALESCE(r.is_system_owner, FALSE) = TRUE
                        OR (
                            p_role_codes IS NOT NULL
                            AND CARDINALITY(p_role_codes) > 0
                            AND UPPER(r.code) = ANY(SELECT UPPER(x) FROM UNNEST(p_role_codes) x)
                        )
                    )
              )
              -- Permission key match (excluding explicit deny)
              OR (
                  p_permission_keys IS NOT NULL
                  AND CARDINALITY(p_permission_keys) > 0
                  AND EXISTS (
                      SELECT 1
                      FROM public.platform_user_roles pur
                      JOIN public.platform_roles r ON r.id = pur.role_id AND r.is_active = TRUE
                      JOIN public.platform_role_permissions rp ON rp.role_id = r.id AND rp.effect = 'allow'
                      WHERE pur.platform_user_id = pu.id
                        AND pur.is_active = TRUE
                        AND rp.permission_key = ANY(p_permission_keys)
                        AND NOT EXISTS (
                            SELECT 1
                            FROM public.platform_user_roles pur2
                            JOIN public.platform_role_permissions rp2 ON rp2.role_id = pur2.role_id
                            WHERE pur2.platform_user_id = pu.id
                              AND pur2.is_active = TRUE
                              AND rp2.permission_key = rp.permission_key
                              AND rp2.effect = 'deny'
                        )
                  )
              )
          )
    LOOP
        v_dedupe := CASE
            WHEN NULLIF(BTRIM(COALESCE(p_dedupe_prefix, '')), '') IS NOT NULL
            THEN p_dedupe_prefix || ':' || v_uid::text
            ELSE NULL
        END;

        IF public.fn_emit_notification(
            p_institute_id,
            v_uid,
            p_title,
            p_message,
            p_type,
            p_category,
            p_priority,
            p_reference_id,
            p_reference_type,
            p_action_url,
            'platform',
            p_exclude_user_id,
            NULL,
            NULL,
            COALESCE(p_metadata, '{}'::jsonb) || CASE WHEN p_topic IS NOT NULL THEN jsonb_build_object('topic', p_topic) ELSE '{}'::jsonb END,
            v_dedupe
        ) IS NOT NULL THEN
            v_count := v_count + 1;
        END IF;
    END LOOP;

    RETURN v_count;
END;
$function$;

-- 6. Cross-ID & Tenant-Isolated Platform Inbox Reader & Mark-Read Helper
CREATE OR REPLACE FUNCTION public.fn_platform_inbox_notifications(
    p_user_id uuid,
    p_page integer DEFAULT 1,
    p_page_size integer DEFAULT 20,
    p_search text DEFAULT NULL::text,
    p_category text DEFAULT NULL::text,
    p_priority text DEFAULT NULL::text,
    p_status text DEFAULT NULL::text,
    p_sort_by text DEFAULT 'created_at'::text,
    p_sort_dir text DEFAULT 'DESC'::text
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_offset INT := GREATEST(0, (COALESCE(p_page, 1) - 1) * LEAST(GREATEST(COALESCE(p_page_size, 20), 1), 100));
    v_limit INT := LEAST(GREATEST(COALESCE(p_page_size, 20), 1), 100);
    v_search TEXT := LOWER(NULLIF(BTRIM(COALESCE(p_search, '')), ''));
    v_cat TEXT := LOWER(NULLIF(BTRIM(COALESCE(p_category, '')), ''));
    v_prio TEXT := LOWER(NULLIF(BTRIM(COALESCE(p_priority, '')), ''));
    v_stat TEXT := LOWER(NULLIF(BTRIM(COALESCE(p_status, '')), ''));
    v_is_owner BOOLEAN := FALSE;
    v_all_scope BOOLEAN := TRUE;
    v_email TEXT;
    v_user_ids UUID[] := ARRAY[p_user_id];
    v_total INT := 0;
    v_items JSONB := '[]'::jsonb;
    v_stats JSONB;
BEGIN
    SELECT COALESCE(is_platform_owner, FALSE), COALESCE(all_institutes_scope, TRUE), email
    INTO v_is_owner, v_all_scope, v_email
    FROM public.platform_users WHERE id = p_user_id LIMIT 1;

    -- For internal company users, include notifications targeting their linked master_users UUID too
    IF v_all_scope AND v_email IS NOT NULL THEN
        SELECT ARRAY(
            SELECT DISTINCT u FROM (
                SELECT p_user_id AS u
                UNION ALL
                SELECT id AS u FROM public.master_users WHERE LOWER(email) = LOWER(v_email) AND deleted_at IS NULL
            ) t WHERE u IS NOT NULL
        ) INTO v_user_ids;
    END IF;

    WITH scoped AS (
        SELECT
            n.id,
            n.institute_id,
            n.user_id,
            n.title,
            COALESCE(NULLIF(BTRIM(n.message), ''), n.body, n.title) AS message,
            COALESCE(NULLIF(BTRIM(n.body), ''), n.message, n.title) AS description,
            n.type,
            COALESCE(NULLIF(BTRIM(n.category), ''), 'Platform') AS category,
            COALESCE(NULLIF(BTRIM(n.priority), ''), 'normal') AS priority,
            CASE
                WHEN n.user_id IS NULL THEN COALESCE(nrr.status, COALESCE(n.status, 'New'))
                ELSE COALESCE(n.status, CASE WHEN COALESCE(n.is_read, FALSE) THEN 'Resolved' ELSE 'New' END)
            END AS status,
            CASE
                WHEN n.user_id IS NULL THEN COALESCE(nrr.is_read, FALSE)
                ELSE COALESCE(n.is_read, FALSE)
            END AS is_read,
            n.reference_id,
            n.reference_type,
            COALESCE(NULLIF(BTRIM(n.action_url), ''), public.fn_resolve_notification_action_url(n.reference_type, n.reference_id, n.type, n.category, n.portal_scope, n.metadata)) AS action_url,
            COALESCE(n.metadata, '{}'::jsonb) AS metadata,
            n.actor_name,
            n.portal_scope,
            n.created_at,
            n.updated_at
        FROM public.notifications n
        LEFT JOIN public.notification_read_receipts nrr
            ON nrr.notification_id = n.id AND nrr.user_id = p_user_id
        WHERE COALESCE(nrr.is_dismissed, FALSE) = FALSE
          AND (
              n.user_id = ANY(v_user_ids)
              OR (
                  n.user_id IS NULL
                  AND v_all_scope = TRUE
                  AND (
                      LOWER(COALESCE(n.portal_scope, '')) = 'platform'
                      OR (v_is_owner AND LOWER(COALESCE(n.category, '')) = 'system_alert')
                  )
              )
          )
    ),
    filtered AS (
        SELECT * FROM scoped s
        WHERE (v_search IS NULL OR LOWER(s.title) LIKE '%' || v_search || '%' OR LOWER(s.message) LIKE '%' || v_search || '%')
          AND (v_cat IS NULL OR v_cat = 'all categories' OR LOWER(s.category) LIKE '%' || v_cat || '%')
          AND (
              v_prio IS NULL OR v_prio IN ('all priorities', 'all alerts')
              OR (v_prio = 'unread' AND NOT s.is_read)
              OR (v_prio = 'resolved' AND LOWER(s.status) LIKE '%resolved%')
              OR (v_prio = 'info' AND LOWER(s.priority) IN ('info', 'normal', 'low'))
              OR (v_prio NOT IN ('unread', 'resolved', 'info') AND LOWER(s.priority) LIKE '%' || v_prio || '%')
          )
          AND (v_stat IS NULL OR v_stat = 'all status' OR LOWER(s.status) LIKE '%' || v_stat || '%')
    )
    SELECT COUNT(*) INTO v_total FROM filtered;

    WITH scoped AS (
        SELECT
            n.id,
            n.institute_id,
            n.user_id,
            n.title,
            COALESCE(NULLIF(BTRIM(n.message), ''), n.body, n.title) AS message,
            COALESCE(NULLIF(BTRIM(n.body), ''), n.message, n.title) AS description,
            n.type,
            COALESCE(NULLIF(BTRIM(n.category), ''), 'Platform') AS category,
            COALESCE(NULLIF(BTRIM(n.priority), ''), 'normal') AS priority,
            CASE
                WHEN n.user_id IS NULL THEN COALESCE(nrr.status, COALESCE(n.status, 'New'))
                ELSE COALESCE(n.status, CASE WHEN COALESCE(n.is_read, FALSE) THEN 'Resolved' ELSE 'New' END)
            END AS status,
            CASE
                WHEN n.user_id IS NULL THEN COALESCE(nrr.is_read, FALSE)
                ELSE COALESCE(n.is_read, FALSE)
            END AS is_read,
            n.reference_id,
            n.reference_type,
            COALESCE(NULLIF(BTRIM(n.action_url), ''), public.fn_resolve_notification_action_url(n.reference_type, n.reference_id, n.type, n.category, n.portal_scope, n.metadata)) AS action_url,
            COALESCE(n.metadata, '{}'::jsonb) AS metadata,
            n.actor_name,
            n.portal_scope,
            n.created_at,
            n.updated_at
        FROM public.notifications n
        LEFT JOIN public.notification_read_receipts nrr
            ON nrr.notification_id = n.id AND nrr.user_id = p_user_id
        WHERE COALESCE(nrr.is_dismissed, FALSE) = FALSE
          AND (
              n.user_id = ANY(v_user_ids)
              OR (
                  n.user_id IS NULL
                  AND v_all_scope = TRUE
                  AND (
                      LOWER(COALESCE(n.portal_scope, '')) = 'platform'
                      OR (v_is_owner AND LOWER(COALESCE(n.category, '')) = 'system_alert')
                  )
              )
          )
    ),
    stats_cte AS (
        SELECT
            COUNT(*)::int AS total_alerts,
            COUNT(*) FILTER (WHERE NOT is_read)::int AS unread_alerts,
            COUNT(*) FILTER (WHERE LOWER(priority) = 'critical')::int AS critical_alerts,
            COUNT(*) FILTER (WHERE LOWER(priority) = 'high')::int AS high_alerts,
            COUNT(*) FILTER (WHERE LOWER(priority) = 'warning')::int AS warning_alerts,
            COUNT(*) FILTER (WHERE LOWER(priority) IN ('info', 'normal', 'low'))::int AS info_alerts,
            COUNT(*) FILTER (WHERE LOWER(status) = 'resolved')::int AS resolved_alerts,
            COUNT(*) FILTER (WHERE LOWER(status) IN ('in progress', 'in_progress'))::int AS in_progress_alerts,
            COUNT(*) FILTER (WHERE LOWER(status) = 'resolved' AND COALESCE(updated_at, created_at)::date = CURRENT_DATE)::int AS resolved_today_alerts
        FROM scoped
    ),
    filtered AS (
        SELECT * FROM scoped s
        WHERE (v_search IS NULL OR LOWER(s.title) LIKE '%' || v_search || '%' OR LOWER(s.message) LIKE '%' || v_search || '%')
          AND (v_cat IS NULL OR v_cat = 'all categories' OR LOWER(s.category) LIKE '%' || v_cat || '%')
          AND (
              v_prio IS NULL OR v_prio IN ('all priorities', 'all alerts')
              OR (v_prio = 'unread' AND NOT s.is_read)
              OR (v_prio = 'resolved' AND LOWER(s.status) LIKE '%resolved%')
              OR (v_prio = 'info' AND LOWER(s.priority) IN ('info', 'normal', 'low'))
              OR (v_prio NOT IN ('unread', 'resolved', 'info') AND LOWER(s.priority) LIKE '%' || v_prio || '%')
          )
          AND (v_stat IS NULL OR v_stat = 'all status' OR LOWER(s.status) LIKE '%' || v_stat || '%')
        ORDER BY
            CASE WHEN LOWER(COALESCE(p_sort_by, 'created_at')) = 'title' AND UPPER(COALESCE(p_sort_dir, 'DESC')) = 'ASC' THEN s.title END ASC,
            CASE WHEN LOWER(COALESCE(p_sort_by, 'created_at')) = 'title' AND UPPER(COALESCE(p_sort_dir, 'DESC')) <> 'ASC' THEN s.title END DESC,
            CASE WHEN LOWER(COALESCE(p_sort_by, 'created_at')) = 'category' AND UPPER(COALESCE(p_sort_dir, 'DESC')) = 'ASC' THEN s.category END ASC,
            CASE WHEN LOWER(COALESCE(p_sort_by, 'created_at')) = 'category' AND UPPER(COALESCE(p_sort_dir, 'DESC')) <> 'ASC' THEN s.category END DESC,
            CASE WHEN LOWER(COALESCE(p_sort_by, 'created_at')) = 'priority' AND UPPER(COALESCE(p_sort_dir, 'DESC')) = 'ASC' THEN s.priority END ASC,
            CASE WHEN LOWER(COALESCE(p_sort_by, 'created_at')) = 'priority' AND UPPER(COALESCE(p_sort_dir, 'DESC')) <> 'ASC' THEN s.priority END DESC,
            CASE WHEN LOWER(COALESCE(p_sort_by, 'created_at')) = 'status' AND UPPER(COALESCE(p_sort_dir, 'DESC')) = 'ASC' THEN s.status END ASC,
            CASE WHEN LOWER(COALESCE(p_sort_by, 'created_at')) = 'status' AND UPPER(COALESCE(p_sort_dir, 'DESC')) <> 'ASC' THEN s.status END DESC,
            CASE WHEN LOWER(COALESCE(p_sort_by, 'created_at')) NOT IN ('title', 'category', 'priority', 'status') AND UPPER(COALESCE(p_sort_dir, 'DESC')) = 'ASC' THEN s.created_at END ASC,
            s.created_at DESC
        LIMIT v_limit OFFSET v_offset
    )
    SELECT
        COALESCE((SELECT jsonb_agg(row_to_json(f)) FROM filtered f), '[]'::jsonb),
        (SELECT row_to_json(st)::jsonb FROM stats_cte st)
    INTO v_items, v_stats;

    RETURN jsonb_build_object(
        'alerts', COALESCE(v_items, '[]'::jsonb),
        'total', COALESCE(v_total, 0),
        'stats', COALESCE(v_stats, jsonb_build_object('total_alerts', 0, 'unread_alerts', 0, 'critical_alerts', 0, 'high_alerts', 0, 'warning_alerts', 0, 'info_alerts', 0, 'resolved_alerts', 0, 'in_progress_alerts', 0, 'resolved_today_alerts', 0)),
        'breakdown', jsonb_build_object(
            'critical', COALESCE((v_stats->>'critical_alerts')::int, 0),
            'high', COALESCE((v_stats->>'high_alerts')::int, 0),
            'warning', COALESCE((v_stats->>'warning_alerts')::int, 0),
            'info', COALESCE((v_stats->>'info_alerts')::int, 0)
        )
    );
END;
$function$;

CREATE OR REPLACE FUNCTION public.fn_mark_notification_read_for_user(
    p_notification_id uuid,
    p_user_id uuid,
    p_is_read boolean DEFAULT true,
    p_status text DEFAULT NULL::text
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_notif RECORD;
    v_email TEXT;
    v_all_scope BOOLEAN := TRUE;
    v_user_ids UUID[] := ARRAY[p_user_id];
BEGIN
    SELECT id, user_id INTO v_notif FROM public.notifications WHERE id = p_notification_id LIMIT 1;
    IF v_notif.id IS NULL THEN
        RETURN FALSE;
    END IF;

    SELECT email, COALESCE(all_institutes_scope, TRUE) INTO v_email, v_all_scope
    FROM public.platform_users WHERE id = p_user_id LIMIT 1;

    IF v_email IS NOT NULL AND v_all_scope THEN
        SELECT ARRAY(
            SELECT DISTINCT u FROM (
                SELECT p_user_id AS u
                UNION ALL
                SELECT id AS u FROM public.master_users WHERE LOWER(email) = LOWER(v_email) AND deleted_at IS NULL
            ) t WHERE u IS NOT NULL
        ) INTO v_user_ids;
    END IF;

    IF v_notif.user_id = ANY(v_user_ids) THEN
        UPDATE public.notifications
        SET is_read = p_is_read,
            read_at = CASE WHEN p_is_read THEN COALESCE(read_at, NOW()) ELSE NULL END,
            status = COALESCE(NULLIF(BTRIM(p_status), ''), CASE WHEN p_is_read THEN 'Resolved' ELSE 'New' END),
            updated_at = NOW()
        WHERE id = p_notification_id;
        RETURN TRUE;
    ELSIF v_notif.user_id IS NULL THEN
        INSERT INTO public.notification_read_receipts (notification_id, user_id, is_read, status, read_at, updated_at)
        VALUES (
            p_notification_id,
            p_user_id,
            p_is_read,
            COALESCE(NULLIF(BTRIM(p_status), ''), CASE WHEN p_is_read THEN 'Resolved' ELSE 'New' END),
            NOW(),
            NOW()
        )
        ON CONFLICT (notification_id, user_id) DO UPDATE
        SET is_read = EXCLUDED.is_read,
            status = EXCLUDED.status,
            read_at = CASE WHEN EXCLUDED.is_read THEN NOW() ELSE notification_read_receipts.read_at END,
            updated_at = NOW();
        RETURN TRUE;
    END IF;
    RETURN FALSE;
END;
$function$;

-- 7. Enhance Platform Work Item Trigger & Add Dependency / Blocker / Unblocked Triggers
CREATE OR REPLACE FUNCTION public.fn_trg_notif_platform_work_item()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_url TEXT := '/platform/work/board?item_id=' || NEW.id::text;
    v_uid UUID;
    v_dep RECORD;
BEGIN
    -- Primary assignee + assignee_ids fanout
    FOR v_uid IN
        SELECT DISTINCT u_id FROM (
            SELECT CASE WHEN NEW.assignee_id IS NOT NULL AND (TG_OP = 'INSERT' OR NEW.assignee_id IS DISTINCT FROM OLD.assignee_id)
                        THEN NEW.assignee_id ELSE NULL END AS u_id
            UNION ALL
            SELECT x AS u_id
            FROM UNNEST(COALESCE(NEW.assignee_ids, ARRAY[]::uuid[])) x
            WHERE TG_OP = 'INSERT' OR NOT (x = ANY(COALESCE(OLD.assignee_ids, ARRAY[]::uuid[])))
        ) a WHERE u_id IS NOT NULL
    LOOP
        PERFORM public.fn_emit_notification(
            NEW.target_institute_id,
            v_uid,
            'Platform Work Assigned: ' || COALESCE(NEW.item_code || ' ', '') || LEFT(NEW.title, 75),
            'You have been assigned platform task "' || NEW.title || '".',
            'work_assigned',
            'Work Management',
            LOWER(COALESCE(NEW.priority, 'normal')),
            NEW.id,
            'platform_work_item',
            v_url,
            'platform',
            NEW.reporter_id,
            NULL,
            NULL,
            jsonb_build_object('item_id', NEW.id, 'item_code', NEW.item_code, 'topic', 'work_and_dependencies'),
            'pwork_assign:' || NEW.id::text || ':' || v_uid::text
        );
    END LOOP;

    -- Reporter / stakeholders on review, done, or blocked
    IF TG_OP = 'UPDATE' AND NEW.status IS DISTINCT FROM OLD.status
       AND LOWER(COALESCE(NEW.status, '')) IN ('in_review', 'done', 'completed', 'blocked') THEN
        IF NEW.reporter_id IS NOT NULL AND (NEW.assignee_id IS NULL OR NEW.reporter_id <> NEW.assignee_id) THEN
            PERFORM public.fn_emit_notification(
                NEW.target_institute_id,
                NEW.reporter_id,
                'Platform Work ' || INITCAP(REPLACE(NEW.status, '_', ' ')) || ': ' || COALESCE(NEW.item_code || ' ', '') || LEFT(NEW.title, 70),
                'Platform work item "' || NEW.title || '" moved to ' || NEW.status || '.',
                CASE WHEN LOWER(NEW.status) = 'blocked' THEN 'work_blocker' ELSE 'work_updated' END,
                'Work Management',
                CASE WHEN LOWER(NEW.status) = 'blocked' THEN 'high' ELSE 'normal' END,
                NEW.id,
                'platform_work_item',
                v_url,
                'platform',
                NEW.assignee_id,
                NULL,
                NULL,
                jsonb_build_object('item_id', NEW.id, 'status', NEW.status, 'topic', 'work_and_dependencies'),
                NULL
            );
        END IF;

        -- If blocked, also notify company work leads
        IF LOWER(COALESCE(NEW.status, '')) = 'blocked' THEN
            PERFORM public.fn_emit_platform_role_notifications(
                'work_and_dependencies',
                ARRAY['PLATFORM_OWNER', 'PLATFORM_SUPER_ADMIN', 'TECHNICAL_ADMIN'],
                ARRAY['platform.dashboard.read'],
                'Platform Task Blocked: ' || COALESCE(NEW.item_code || ' ', '') || LEFT(NEW.title, 70),
                'Work item "' || NEW.title || '" is now BLOCKED and requires attention to unblock downstream execution.',
                'work_blocker',
                'Work Management',
                'high',
                NEW.id,
                'platform_work_item',
                v_url,
                NEW.target_institute_id,
                NEW.assignee_id,
                jsonb_build_object('item_id', NEW.id, 'item_code', NEW.item_code, 'status', NEW.status),
                NULL
            );
        END IF;

        -- If completed, notify downstream dependent items waiting on this prerequisite
        IF LOWER(COALESCE(NEW.status, '')) IN ('done', 'completed') THEN
            FOR v_dep IN
                SELECT DISTINCT wi.id, wi.item_code, wi.title, wi.assignee_id, wi.assignee_ids, wi.reporter_id, wi.target_institute_id
                FROM public.platform_work_item_links l
                JOIN public.platform_work_items wi
                  ON wi.id = CASE
                      WHEN l.source_item_id = NEW.id AND LOWER(l.link_type) IN ('blocks', 'prerequisite_for') THEN l.target_item_id
                      WHEN l.target_item_id = NEW.id AND LOWER(l.link_type) IN ('blocked_by', 'depends_on') THEN l.source_item_id
                      ELSE NULL
                  END
                WHERE wi.deleted_at IS NULL
                  AND LOWER(COALESCE(wi.status, '')) NOT IN ('done', 'completed')
            LOOP
                FOR v_uid IN
                    SELECT DISTINCT u_id FROM (
                        SELECT v_dep.assignee_id AS u_id
                        UNION ALL SELECT x AS u_id FROM UNNEST(COALESCE(v_dep.assignee_ids, ARRAY[]::uuid[])) x
                        UNION ALL SELECT v_dep.reporter_id AS u_id
                    ) t WHERE u_id IS NOT NULL AND u_id IS DISTINCT FROM NEW.assignee_id
                LOOP
                    PERFORM public.fn_emit_notification(
                        v_dep.target_institute_id,
                        v_uid,
                        'Unblocked: ' || COALESCE(v_dep.item_code || ' ', '') || LEFT(v_dep.title, 70),
                        'Prerequisite "' || COALESCE(NEW.item_code || ' ', '') || NEW.title || '" has completed. Dependent work "' || v_dep.title || '" can now proceed.',
                        'work_unblocked',
                        'Work Management',
                        'high',
                        v_dep.id,
                        'platform_work_item',
                        '/platform/work/board?item_id=' || v_dep.id::text,
                        'platform',
                        NEW.assignee_id,
                        NULL,
                        NULL,
                        jsonb_build_object('item_id', v_dep.id, 'unblocked_by', NEW.id, 'topic', 'work_and_dependencies'),
                        'pwork_unblock:' || NEW.id::text || ':' || v_dep.id::text || ':' || v_uid::text
                    );
                END LOOP;
            END LOOP;
        END IF;
    END IF;
    RETURN NEW;
END;
$function$;

-- Trigger when a platform work dependency link is added
CREATE OR REPLACE FUNCTION public.fn_trg_notif_platform_work_link()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_blocker_id UUID;
    v_blocked_id UUID;
    v_blocker RECORD;
    v_blocked RECORD;
    v_uid UUID;
BEGIN
    IF LOWER(COALESCE(NEW.link_type, '')) IN ('blocks', 'prerequisite_for') THEN
        v_blocker_id := NEW.source_item_id;
        v_blocked_id := NEW.target_item_id;
    ELSIF LOWER(COALESCE(NEW.link_type, '')) IN ('blocked_by', 'depends_on') THEN
        v_blocker_id := NEW.target_item_id;
        v_blocked_id := NEW.source_item_id;
    ELSE
        RETURN NEW;
    END IF;

    SELECT id, item_code, title, status INTO v_blocker
    FROM public.platform_work_items WHERE id = v_blocker_id AND deleted_at IS NULL LIMIT 1;

    SELECT id, item_code, title, assignee_id, assignee_ids, reporter_id, target_institute_id INTO v_blocked
    FROM public.platform_work_items WHERE id = v_blocked_id AND deleted_at IS NULL LIMIT 1;

    IF v_blocker.id IS NULL OR v_blocked.id IS NULL THEN
        RETURN NEW;
    END IF;

    IF LOWER(COALESCE(v_blocker.status, '')) IN ('done', 'completed') THEN
        RETURN NEW;
    END IF;

    FOR v_uid IN
        SELECT DISTINCT u_id FROM (
            SELECT v_blocked.assignee_id AS u_id
            UNION ALL SELECT x AS u_id FROM UNNEST(COALESCE(v_blocked.assignee_ids, ARRAY[]::uuid[])) x
            UNION ALL SELECT v_blocked.reporter_id AS u_id
        ) t WHERE u_id IS NOT NULL AND (NEW.created_by IS NULL OR u_id <> NEW.created_by)
    LOOP
        PERFORM public.fn_emit_notification(
            v_blocked.target_institute_id,
            v_uid,
            'Dependency Added: ' || COALESCE(v_blocked.item_code || ' ', '') || LEFT(v_blocked.title, 65),
            '"' || v_blocked.title || '" depends on "' || COALESCE(v_blocker.item_code || ' ', '') || v_blocker.title || '" (' || COALESCE(v_blocker.status, 'todo') || ').',
            'work_dependency',
            'Work Management',
            'normal',
            v_blocked.id,
            'platform_work_item',
            '/platform/work/board?item_id=' || v_blocked.id::text,
            'platform',
            NEW.created_by,
            NULL,
            NULL,
            jsonb_build_object('item_id', v_blocked.id, 'depends_on_id', v_blocker.id, 'link_type', NEW.link_type, 'topic', 'work_and_dependencies'),
            'pwork_dep:' || NEW.id::text || ':' || v_uid::text
        );
    END LOOP;

    RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_notif_platform_work_link ON public.platform_work_item_links;
CREATE TRIGGER trg_notif_platform_work_link
AFTER INSERT ON public.platform_work_item_links
FOR EACH ROW EXECUTE FUNCTION public.fn_trg_notif_platform_work_link();

-- 8. Workspace work_item_dependencies & downstream unblock lifecycle trigger
CREATE OR REPLACE FUNCTION public.fn_trg_notif_work_dependency()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_blocker_id UUID;
    v_blocked_id UUID;
    v_blocker RECORD;
    v_blocked RECORD;
    v_uid UUID;
BEGIN
    IF UPPER(COALESCE(NEW.dependency_type, 'BLOCKS')) IN ('BLOCKS', 'DEPENDS_ON', 'BLOCKED_BY') THEN
        IF UPPER(COALESCE(NEW.dependency_type, 'BLOCKS')) IN ('BLOCKS', 'PREREQUISITE_FOR') THEN
            -- work_item_id is blocked by depends_on_item_id (standard in routers/workspace.py)
            v_blocked_id := NEW.work_item_id;
            v_blocker_id := NEW.depends_on_item_id;
        ELSE
            v_blocked_id := NEW.work_item_id;
            v_blocker_id := NEW.depends_on_item_id;
        END IF;
    ELSE
        RETURN NEW;
    END IF;

    SELECT id, item_number, title, status INTO v_blocker
    FROM public.work_items WHERE id = v_blocker_id AND COALESCE(is_archived, FALSE) = FALSE LIMIT 1;

    SELECT id, institute_id, item_number, title, reporter_id, approver_id INTO v_blocked
    FROM public.work_items WHERE id = v_blocked_id AND COALESCE(is_archived, FALSE) = FALSE LIMIT 1;

    IF v_blocker.id IS NULL OR v_blocked.id IS NULL THEN
        RETURN NEW;
    END IF;
    IF UPPER(COALESCE(v_blocker.status, '')) IN ('DONE', 'COMPLETED', 'RESOLVED') THEN
        RETURN NEW;
    END IF;

    FOR v_uid IN
        SELECT DISTINCT u_id FROM (
            SELECT user_id AS u_id FROM public.work_item_assignees WHERE work_item_id = v_blocked.id
            UNION ALL SELECT v_blocked.reporter_id AS u_id
            UNION ALL SELECT v_blocked.approver_id AS u_id
        ) t WHERE u_id IS NOT NULL
    LOOP
        PERFORM public.fn_emit_notification(
            v_blocked.institute_id,
            v_uid,
            'Dependency Linked: ' || COALESCE(v_blocked.item_number || ' ', '') || LEFT(v_blocked.title, 65),
            'Work item "' || v_blocked.title || '" is waiting on "' || COALESCE(v_blocker.item_number || ' ', '') || v_blocker.title || '" (' || COALESCE(v_blocker.status, 'NEW') || ').',
            'work_dependency',
            'Work Management',
            'normal',
            v_blocked.id,
            'work_item',
            '/admin/work?item_id=' || v_blocked.id::text,
            'all',
            NULL,
            NULL,
            NULL,
            jsonb_build_object('item_id', v_blocked.id, 'depends_on_item_id', v_blocker.id, 'topic', 'work_and_dependencies'),
            'wdep:' || NEW.id::text || ':' || v_uid::text
        );
    END LOOP;

    RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_notif_work_dependency ON public.work_item_dependencies;
CREATE TRIGGER trg_notif_work_dependency
AFTER INSERT ON public.work_item_dependencies
FOR EACH ROW EXECUTE FUNCTION public.fn_trg_notif_work_dependency();

-- Enhance work_items lifecycle trigger to unblock downstream dependent items
CREATE OR REPLACE FUNCTION public.fn_trg_notif_work_item_lifecycle()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_url TEXT := '/admin/work?item_id=' || NEW.id::text;
    v_dep RECORD;
    v_target_uid UUID;
BEGIN
    IF NEW.approver_id IS NOT NULL
       AND (TG_OP = 'INSERT' OR NEW.approver_id IS DISTINCT FROM OLD.approver_id)
       AND (NEW.updated_by IS NULL OR NEW.approver_id <> NEW.updated_by) THEN
        PERFORM public.fn_emit_notification(
            NEW.institute_id,
            NEW.approver_id,
            'Approval Requested: ' || COALESCE(NEW.item_number || ' ', '') || LEFT(NEW.title, 75),
            'You are assigned as the approver for "' || NEW.title || '". Click to review & decide.',
            'work_approval',
            'Approvals',
            CASE WHEN UPPER(COALESCE(NEW.priority, '')) IN ('CRITICAL', 'URGENT') THEN 'high' ELSE 'normal' END,
            NEW.id,
            'work_item',
            v_url,
            'all',
            COALESCE(NEW.updated_by, NEW.created_by),
            NULL,
            NULL,
            jsonb_build_object('item_id', NEW.id, 'item_number', NEW.item_number, 'approval_status', NEW.approval_status, 'topic', 'work_and_dependencies'),
            'work_approver:' || NEW.id::text
        );
    END IF;

    IF TG_OP = 'UPDATE' THEN
        IF NEW.approval_status IS DISTINCT FROM OLD.approval_status
           AND UPPER(COALESCE(NEW.approval_status, '')) IN ('APPROVED', 'REJECTED', 'CHANGES_REQUESTED') THEN
            FOR v_target_uid IN
                SELECT DISTINCT u_id FROM (
                    SELECT NEW.reporter_id AS u_id
                    UNION SELECT NEW.created_by AS u_id
                    UNION SELECT user_id AS u_id FROM public.work_item_assignees WHERE work_item_id = NEW.id
                ) t WHERE u_id IS NOT NULL AND (NEW.updated_by IS NULL OR u_id <> NEW.updated_by)
            LOOP
                PERFORM public.fn_emit_notification(
                    NEW.institute_id,
                    v_target_uid,
                    'Work ' || INITCAP(REPLACE(NEW.approval_status, '_', ' ')) || ': ' || COALESCE(NEW.item_number || ' ', '') || LEFT(NEW.title, 70),
                    'Work item "' || NEW.title || '" approval status changed to ' || NEW.approval_status || '.',
                    'work_approval',
                    'Approvals',
                    CASE WHEN UPPER(NEW.approval_status) = 'REJECTED' THEN 'high' ELSE 'normal' END,
                    NEW.id,
                    'work_item',
                    v_url,
                    'all',
                    NEW.updated_by,
                    NULL,
                    NULL,
                    jsonb_build_object('item_id', NEW.id, 'approval_status', NEW.approval_status, 'topic', 'work_and_dependencies'),
                    NULL
                );
            END LOOP;
        END IF;

        IF NEW.status IS DISTINCT FROM OLD.status
           AND UPPER(COALESCE(NEW.status, '')) IN ('IN_REVIEW', 'IN REVIEW', 'DONE', 'COMPLETED', 'RESOLVED', 'BLOCKED') THEN
            FOR v_target_uid IN
                SELECT DISTINCT u_id FROM (
                    SELECT NEW.reporter_id AS u_id
                    UNION SELECT NEW.approver_id AS u_id
                ) t WHERE u_id IS NOT NULL AND (NEW.updated_by IS NULL OR u_id <> NEW.updated_by)
            LOOP
                PERFORM public.fn_emit_notification(
                    NEW.institute_id,
                    v_target_uid,
                    'Task ' || INITCAP(REPLACE(NEW.status, '_', ' ')) || ': ' || COALESCE(NEW.item_number || ' ', '') || LEFT(NEW.title, 70),
                    'Work item "' || NEW.title || '" is now ' || NEW.status || '.',
                    CASE WHEN UPPER(NEW.status) = 'BLOCKED' THEN 'work_blocker' ELSE 'work_updated' END,
                    'Work Management',
                    CASE WHEN UPPER(NEW.status) = 'BLOCKED' THEN 'high' ELSE 'normal' END,
                    NEW.id,
                    'work_item',
                    v_url,
                    'all',
                    NEW.updated_by,
                    NULL,
                    NULL,
                    jsonb_build_object('item_id', NEW.id, 'status', NEW.status, 'topic', 'work_and_dependencies'),
                    NULL
                );
            END LOOP;
        END IF;

        -- Downstream dependent work unblocked when prerequisite finishes
        IF NEW.status IS DISTINCT FROM OLD.status
           AND UPPER(COALESCE(NEW.status, '')) IN ('DONE', 'COMPLETED', 'RESOLVED') THEN
            FOR v_dep IN
                SELECT DISTINCT wi.id, wi.institute_id, wi.item_number, wi.title, wi.reporter_id, wi.approver_id
                FROM public.work_item_dependencies d
                JOIN public.work_items wi ON wi.id = d.work_item_id
                WHERE d.depends_on_item_id = NEW.id
                  AND COALESCE(wi.is_archived, FALSE) = FALSE
                  AND UPPER(COALESCE(wi.status, '')) NOT IN ('DONE', 'COMPLETED', 'RESOLVED', 'CANCELLED')
            LOOP
                FOR v_target_uid IN
                    SELECT DISTINCT u_id FROM (
                        SELECT user_id AS u_id FROM public.work_item_assignees WHERE work_item_id = v_dep.id
                        UNION ALL SELECT v_dep.reporter_id AS u_id
                        UNION ALL SELECT v_dep.approver_id AS u_id
                    ) t WHERE u_id IS NOT NULL AND (NEW.updated_by IS NULL OR u_id <> NEW.updated_by)
                LOOP
                    PERFORM public.fn_emit_notification(
                        v_dep.institute_id,
                        v_target_uid,
                        'Unblocked: ' || COALESCE(v_dep.item_number || ' ', '') || LEFT(v_dep.title, 70),
                        'Blocking task "' || COALESCE(NEW.item_number || ' ', '') || NEW.title || '" completed. "' || v_dep.title || '" is ready to advance.',
                        'work_unblocked',
                        'Work Management',
                        'high',
                        v_dep.id,
                        'work_item',
                        '/admin/work?item_id=' || v_dep.id::text,
                        'all',
                        NEW.updated_by,
                        NULL,
                        NULL,
                        jsonb_build_object('item_id', v_dep.id, 'unblocked_by', NEW.id, 'topic', 'work_and_dependencies'),
                        'wunblock:' || NEW.id::text || ':' || v_dep.id::text || ':' || v_target_uid::text
                    );
                END LOOP;
            END LOOP;
        END IF;
    END IF;
    RETURN NEW;
END;
$function$;

INSERT INTO public.schema_migrations (version)
VALUES ('073_company_user_notification_topics_and_routing.sql')
ON CONFLICT (version) DO NOTHING;

-- 9. Extend MyProfileScreen compat SPs with notification_topics & scope flags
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
        'preferred_hide_horizontal_scrollbar', COALESCE(v_user.preferred_hide_horizontal_scrollbar, FALSE),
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

CREATE OR REPLACE FUNCTION public.fn_platform_compat_update_my_profile(p_user_id uuid, p_payload jsonb)
RETURNS jsonb
LANGUAGE plpgsql
AS $function$
DECLARE
    v_full_name TEXT := NULLIF(COALESCE(p_payload->>'full_name', p_payload->>'fullName', ''), '');
    v_phone TEXT := COALESCE(p_payload->>'phone', NULL);
    v_avatar TEXT := NULLIF(COALESCE(p_payload->>'avatar_url', p_payload->>'avatarUrl', ''), '');
    v_bio TEXT := p_payload->>'bio';
    v_dob TEXT := COALESCE(p_payload->>'date_of_birth', p_payload->>'dateOfBirth');
    v_gender TEXT := p_payload->>'gender';
    v_blood TEXT := COALESCE(p_payload->>'blood_group', p_payload->>'bloodGroup');
    v_nat TEXT := p_payload->>'nationality';
    v_rel TEXT := p_payload->>'religion';
    v_cat TEXT := p_payload->>'category';
    v_lang TEXT := COALESCE(p_payload->>'preferred_language', p_payload->>'preferredLanguage', p_payload->>'language');
    v_tz TEXT := p_payload->>'timezone';
    v_theme TEXT := NULLIF(TRIM(COALESCE(p_payload->>'preferred_theme', p_payload->>'preferredTheme', '')), '');
    v_color TEXT := NULLIF(TRIM(COALESCE(p_payload->>'preferred_primary_color', p_payload->>'preferredPrimaryColor', '')), '');
    v_raw_zoom TEXT := NULLIF(TRIM(COALESCE(p_payload->>'preferred_zoom_scale', p_payload->>'preferredZoomScale', '')), '');
    v_zoom NUMERIC(4,2) := CASE
        WHEN v_raw_zoom IS NOT NULL AND v_raw_zoom ~ '^[0-9]+(\.[0-9]+)?$'
        THEN LEAST(1.50, GREATEST(0.50, ROUND(v_raw_zoom::NUMERIC, 2)))
        ELSE NULL
    END;
    v_raw_hide_hbar TEXT := LOWER(NULLIF(TRIM(COALESCE(p_payload->>'preferred_hide_horizontal_scrollbar', p_payload->>'preferredHideHorizontalScrollbar', '')), ''));
    v_hide_hbar BOOLEAN := CASE
        WHEN v_raw_hide_hbar IN ('true', '1', 'yes') THEN TRUE
        WHEN v_raw_hide_hbar IN ('false', '0', 'no') THEN FALSE
        ELSE NULL
    END;
    v_addr TEXT := p_payload->>'address';
    v_addr1 TEXT := COALESCE(p_payload->>'address_line1', p_payload->>'addressLine1');
    v_addr2 TEXT := COALESCE(p_payload->>'address_line2', p_payload->>'addressLine2');
    v_city TEXT := p_payload->>'city';
    v_state TEXT := p_payload->>'state';
    v_pin TEXT := p_payload->>'pincode';
    v_country TEXT := p_payload->>'country';
    v_alt_email TEXT := COALESCE(p_payload->>'alternative_email', p_payload->>'alternativeEmail');
    v_alt_phone TEXT := COALESCE(p_payload->>'alternative_phone', p_payload->>'alternativePhone');
    v_em_name TEXT := COALESCE(p_payload->>'emergency_contact_name', p_payload->>'emergencyContactName');
    v_em_rel TEXT := COALESCE(p_payload->>'emergency_contact_relation', p_payload->>'emergencyContactRelation');
    v_em_phone TEXT := COALESCE(p_payload->>'emergency_contact_phone', p_payload->>'emergencyContactPhone');
    v_em_notif BOOLEAN := COALESCE((p_payload->>'email_notifications')::BOOLEAN, (p_payload->>'emailNotifications')::BOOLEAN);
    v_sms BOOLEAN := COALESCE((p_payload->>'sms_alerts')::BOOLEAN, (p_payload->>'smsAlerts')::BOOLEAN);
    v_push BOOLEAN := COALESCE((p_payload->>'push_notifications')::BOOLEAN, (p_payload->>'pushNotifications')::BOOLEAN);
    v_weekly BOOLEAN := COALESCE((p_payload->>'weekly_reports')::BOOLEAN, (p_payload->>'weeklyReports')::BOOLEAN);
    v_topics JSONB := COALESCE(p_payload->'notification_topics', p_payload->'notificationTopics');
    v_email TEXT;
BEGIN
    UPDATE public.platform_users SET
        full_name = COALESCE(v_full_name, full_name),
        phone = COALESCE(v_phone, phone),
        avatar_url = COALESCE(v_avatar, avatar_url),
        bio = COALESCE(v_bio, bio),
        date_of_birth = COALESCE(v_dob, date_of_birth),
        gender = COALESCE(v_gender, gender),
        blood_group = COALESCE(v_blood, blood_group),
        nationality = COALESCE(v_nat, nationality),
        religion = COALESCE(v_rel, religion),
        category = COALESCE(v_cat, category),
        language = COALESCE(v_lang, language),
        timezone = COALESCE(v_tz, timezone),
        preferred_theme = COALESCE(v_theme, preferred_theme),
        preferred_primary_color = COALESCE(v_color, preferred_primary_color),
        preferred_zoom_scale = COALESCE(v_zoom, preferred_zoom_scale),
        preferred_hide_horizontal_scrollbar = COALESCE(v_hide_hbar, preferred_hide_horizontal_scrollbar),
        address = COALESCE(v_addr, address),
        address_line1 = COALESCE(v_addr1, address_line1),
        address_line2 = COALESCE(v_addr2, address_line2),
        city = COALESCE(v_city, city),
        state = COALESCE(v_state, state),
        pincode = COALESCE(v_pin, pincode),
        country = COALESCE(v_country, country),
        alternative_email = COALESCE(v_alt_email, alternative_email),
        alternative_phone = COALESCE(v_alt_phone, alternative_phone),
        emergency_contact_name = COALESCE(v_em_name, emergency_contact_name),
        emergency_contact_relation = COALESCE(v_em_rel, emergency_contact_relation),
        emergency_contact_phone = COALESCE(v_em_phone, emergency_contact_phone),
        email_notifications = COALESCE(v_em_notif, email_notifications),
        sms_alerts = COALESCE(v_sms, sms_alerts),
        push_notifications = COALESCE(v_push, push_notifications),
        weekly_reports = COALESCE(v_weekly, weekly_reports),
        notification_topics = CASE WHEN v_topics IS NOT NULL THEN COALESCE(notification_topics, '{}'::jsonb) || v_topics ELSE notification_topics END,
        updated_at = NOW()
    WHERE id = p_user_id
    RETURNING email INTO v_email;

    IF v_theme IS NOT NULL OR v_color IS NOT NULL OR v_zoom IS NOT NULL OR v_hide_hbar IS NOT NULL OR v_topics IS NOT NULL THEN
        UPDATE public.master_users
        SET preferred_theme = COALESCE(v_theme, preferred_theme),
            preferred_primary_color = COALESCE(v_color, preferred_primary_color),
            preferred_zoom_scale = COALESCE(v_zoom, preferred_zoom_scale),
            preferred_hide_horizontal_scrollbar = COALESCE(v_hide_hbar, preferred_hide_horizontal_scrollbar),
            notification_topics = CASE WHEN v_topics IS NOT NULL THEN COALESCE(notification_topics, '{}'::jsonb) || v_topics ELSE notification_topics END,
            updated_at = NOW()
        WHERE auth_user_id = p_user_id
           OR id = p_user_id
           OR (v_email IS NOT NULL AND LOWER(email) = LOWER(v_email));

        UPDATE public.profiles
        SET preferred_theme = COALESCE(v_theme, preferred_theme),
            preferred_primary_color = COALESCE(v_color, preferred_primary_color),
            preferred_zoom_scale = COALESCE(v_zoom, preferred_zoom_scale),
            preferred_hide_horizontal_scrollbar = COALESCE(v_hide_hbar, preferred_hide_horizontal_scrollbar),
            updated_at = NOW()
        WHERE id = p_user_id
           OR (v_email IS NOT NULL AND LOWER(email) = LOWER(v_email));
    END IF;

    RETURN public.fn_platform_compat_my_profile(p_user_id);
END;
$function$;

COMMIT;
