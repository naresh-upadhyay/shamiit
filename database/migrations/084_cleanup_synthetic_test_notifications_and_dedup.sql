-- =============================================================================
-- Migration 084: Purge Leaked Synthetic Test Notifications, Deduplicate SRE
-- Infrastructure Alerts, & Isolate TESTING=1 Sessions from Live Notification Feeds
-- =============================================================================

BEGIN;

-- 1. Remove any read receipts belonging to synthetic / leaked E2E test alerts or
--    stale CI-triggered container memory alerts on shamiit-master-api
DELETE FROM public.notification_read_receipts nrr
WHERE nrr.notification_id IN (
    SELECT n.id
    FROM public.notifications n
    WHERE COALESCE((n.metadata ->> '_e2e_test')::boolean, FALSE) = TRUE
       OR COALESCE(n.title, '') ~* '^(scan_|CRUD_|E2E |Sweep )'
       OR COALESCE(n.message, '') ~* '(RegTicket|Reg Inc |RegPlan|bot-qa\.test|shamiit-qa\.local|@bot\.local|@shamiit\.test|@example\.)'
       OR COALESCE(n.title, '') = 'Platform Calendar Event: Platform Schedule'
       OR COALESCE(n.message, '') ~* '^Platform Schedule \('
       OR (
           COALESCE(n.title, '') ~* '^High Container Memory.*: shamiit-master-api'
           AND (
               COALESCE(n.is_read, FALSE) = TRUE
               OR LOWER(COALESCE(n.status, '')) = 'resolved'
               OR n.created_at < NOW() - INTERVAL '1 hour'
           )
       )
       OR (COALESCE(n.reference_type, '') = 'it_support_ticket' AND n.reference_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.it_support_tickets t WHERE t.id = n.reference_id))
       OR (COALESCE(n.reference_type, '') = 'breach_incident' AND n.reference_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.data_breach_incidents b WHERE b.id = n.reference_id))
       OR (COALESCE(n.reference_type, '') = 'platform_calendar_event' AND n.reference_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.platform_calendar_events e WHERE e.id = n.reference_id))
       OR (COALESCE(n.reference_type, '') = 'platform_work_item' AND n.reference_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.platform_work_items w WHERE w.id = n.reference_id))
       OR (COALESCE(n.reference_type, '') = 'work_item' AND n.reference_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.work_items w WHERE w.id = n.reference_id))
);

-- 2. Purge leaked synthetic CI/E2E notifications & repetitive resolved shamiit-master-api
--    CI-triggered container memory spam from public.notifications
DELETE FROM public.notifications n
WHERE COALESCE((n.metadata ->> '_e2e_test')::boolean, FALSE) = TRUE
   OR COALESCE(n.title, '') ~* '^(scan_|CRUD_|E2E |Sweep )'
   OR COALESCE(n.message, '') ~* '(RegTicket|Reg Inc |RegPlan|bot-qa\.test|shamiit-qa\.local|@bot\.local|@shamiit\.test|@example\.)'
   OR COALESCE(n.title, '') = 'Platform Calendar Event: Platform Schedule'
   OR COALESCE(n.message, '') ~* '^Platform Schedule \('
   OR (
       COALESCE(n.title, '') ~* '^High Container Memory.*: shamiit-master-api'
       AND (
           COALESCE(n.is_read, FALSE) = TRUE
           OR LOWER(COALESCE(n.status, '')) = 'resolved'
           OR n.created_at < NOW() - INTERVAL '1 hour'
       )
   )
   OR (COALESCE(n.reference_type, '') = 'it_support_ticket' AND n.reference_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.it_support_tickets t WHERE t.id = n.reference_id))
   OR (COALESCE(n.reference_type, '') = 'breach_incident' AND n.reference_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.data_breach_incidents b WHERE b.id = n.reference_id))
   OR (COALESCE(n.reference_type, '') = 'platform_calendar_event' AND n.reference_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.platform_calendar_events e WHERE e.id = n.reference_id))
   OR (COALESCE(n.reference_type, '') = 'platform_work_item' AND n.reference_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.platform_work_items w WHERE w.id = n.reference_id))
   OR (COALESCE(n.reference_type, '') = 'work_item' AND n.reference_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.work_items w WHERE w.id = n.reference_id))
   OR to_jsonb(n)::text ~* '(RegTicket|Reg Inc |@bot-qa\.test|@shamiit-qa\.local|@shamiit\.test)';

-- 3. Purge any leaked synthetic rows from platform_system_alerts
DELETE FROM public.platform_system_alerts
WHERE (title = 'Platform Alert' AND COALESCE(message, '') = '' AND COALESCE(body, '') = '')
   OR COALESCE(title, '') ~* '^(scan_|CRUD_|E2E|Sweep|Reg Inc |New (Low|High|Medium|Critical|Urgent|Support) Ticket: .*RegTicket)'
   OR COALESCE(message, '') ~* '(RegTicket|Reg Inc |Platform Schedule \()';

-- 4. Upgrade fn_emit_notification:
--    a) Auto-stamp {"_e2e_test": true} whenever session GUC app.is_testing = '1'
--       (guarantees DB triggers inside TESTING=1 suites can never pollute live prod feeds).
--    b) Deduplicate rem:sre:% infrastructure alerts across ALL statuses within 60 minutes
--       so reading or resolving an alert does not cause immediate duplicate spam.
CREATE OR REPLACE FUNCTION public.fn_emit_notification(
    p_institute_id UUID,
    p_user_id UUID,
    p_title TEXT,
    p_message TEXT,
    p_type TEXT,
    p_category TEXT DEFAULT 'General',
    p_priority TEXT DEFAULT 'normal',
    p_reference_id UUID DEFAULT NULL,
    p_reference_type TEXT DEFAULT NULL,
    p_action_url TEXT DEFAULT NULL,
    p_portal_scope TEXT DEFAULT 'all',
    p_actor_id UUID DEFAULT NULL,
    p_actor_name TEXT DEFAULT NULL,
    p_partner_id UUID DEFAULT NULL,
    p_metadata JSONB DEFAULT '{}'::jsonb,
    p_dedupe_key TEXT DEFAULT NULL
) RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_existing_id UUID;
    v_new_id UUID;
    v_body TEXT := COALESCE(NULLIF(BTRIM(p_message), ''), NULLIF(BTRIM(p_title), ''), 'Notification');
    v_meta JSONB := COALESCE(p_metadata, '{}'::jsonb);
    v_is_sre BOOLEAN := COALESCE(p_dedupe_key, '') LIKE 'rem:sre:%';
BEGIN
    IF NULLIF(BTRIM(COALESCE(p_title, '')), '') IS NULL THEN
        RETURN NULL;
    END IF;

    IF COALESCE(current_setting('app.is_testing', true), '0') = '1' THEN
        v_meta := v_meta || '{"_e2e_test": true}'::jsonb;
    END IF;

    IF p_dedupe_key IS NOT NULL AND p_user_id IS NOT NULL THEN
        IF v_is_sre THEN
            SELECT id INTO v_existing_id
            FROM public.notifications
            WHERE user_id = p_user_id
              AND dedupe_key = p_dedupe_key
              AND created_at > NOW() - INTERVAL '60 minutes'
            ORDER BY created_at DESC
            LIMIT 1;
        ELSE
            SELECT id INTO v_existing_id
            FROM public.notifications
            WHERE user_id = p_user_id
              AND dedupe_key = p_dedupe_key
              AND COALESCE(is_read, FALSE) = FALSE
              AND created_at > NOW() - INTERVAL '12 hours'
            ORDER BY created_at DESC
            LIMIT 1;
        END IF;

        IF v_existing_id IS NOT NULL THEN
            UPDATE public.notifications
            SET title = BTRIM(p_title),
                body = v_body,
                message = v_body,
                priority = COALESCE(NULLIF(BTRIM(p_priority), ''), priority),
                action_url = COALESCE(NULLIF(BTRIM(p_action_url), ''), action_url),
                metadata = COALESCE(metadata, '{}'::jsonb) || v_meta,
                updated_at = NOW()
            WHERE id = v_existing_id;
            RETURN v_existing_id;
        END IF;
    END IF;

    v_new_id := gen_random_uuid();
    INSERT INTO public.notifications (
        id, institute_id, user_id, title, body, message, type, category,
        priority, reference_id, reference_type, action_url, portal_scope,
        actor_id, actor_name, partner_id, metadata, dedupe_key, is_read, status, created_at
    ) VALUES (
        v_new_id,
        p_institute_id,
        p_user_id,
        BTRIM(p_title),
        v_body,
        v_body,
        COALESCE(NULLIF(BTRIM(p_type), ''), 'general'),
        COALESCE(NULLIF(BTRIM(p_category), ''), 'General'),
        COALESCE(NULLIF(BTRIM(p_priority), ''), 'normal'),
        p_reference_id,
        p_reference_type,
        p_action_url,
        COALESCE(NULLIF(BTRIM(p_portal_scope), ''), 'all'),
        p_actor_id,
        p_actor_name,
        p_partner_id,
        v_meta,
        p_dedupe_key,
        FALSE,
        'New',
        NOW()
    );
    RETURN v_new_id;
END;
$$;

-- 5. Upgrade fn_platform_inbox_notifications:
--    Hide any `_e2e_test = true` rows from live user queries even while CI tests are executing,
--    while remaining visible inside TESTING=1 sessions where app.is_testing = '1'.
CREATE OR REPLACE FUNCTION public.fn_platform_inbox_notifications(
    p_user_id UUID,
    p_page INT DEFAULT 1,
    p_page_size INT DEFAULT 20,
    p_search TEXT DEFAULT NULL,
    p_category TEXT DEFAULT NULL,
    p_priority TEXT DEFAULT NULL,
    p_status TEXT DEFAULT NULL,
    p_sort_by TEXT DEFAULT 'created_at',
    p_sort_dir TEXT DEFAULT 'DESC'
) RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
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
    v_show_e2e BOOLEAN := (COALESCE(current_setting('app.is_testing', true), '0') = '1');
    v_total INT := 0;
    v_items JSONB := '[]'::jsonb;
    v_stats JSONB;
BEGIN
    SELECT COALESCE(is_platform_owner, FALSE), COALESCE(all_institutes_scope, TRUE), email
    INTO v_is_owner, v_all_scope, v_email
    FROM public.platform_users WHERE id = p_user_id LIMIT 1;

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
          AND (v_show_e2e OR COALESCE((n.metadata ->> '_e2e_test')::boolean, FALSE) = FALSE)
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
        WHERE (v_search IS NULL
               OR LOWER(s.title) LIKE '%' || v_search || '%'
               OR LOWER(s.message) LIKE '%' || v_search || '%'
               OR LOWER(COALESCE(s.action_url, '')) LIKE '%' || v_search || '%')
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
          AND (v_show_e2e OR COALESCE((n.metadata ->> '_e2e_test')::boolean, FALSE) = FALSE)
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
        WHERE (v_search IS NULL
               OR LOWER(s.title) LIKE '%' || v_search || '%'
               OR LOWER(s.message) LIKE '%' || v_search || '%'
               OR LOWER(COALESCE(s.action_url, '')) LIKE '%' || v_search || '%')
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
            CASE WHEN LOWER(COALESCE(p_sort_by, 'created_at')) = 'action_url' AND UPPER(COALESCE(p_sort_dir, 'DESC')) = 'ASC' THEN s.action_url END ASC,
            CASE WHEN LOWER(COALESCE(p_sort_by, 'created_at')) = 'action_url' AND UPPER(COALESCE(p_sort_dir, 'DESC')) <> 'ASC' THEN s.action_url END DESC,
            CASE WHEN LOWER(COALESCE(p_sort_by, 'created_at')) = 'priority' AND UPPER(COALESCE(p_sort_dir, 'DESC')) = 'ASC' THEN s.priority END ASC,
            CASE WHEN LOWER(COALESCE(p_sort_by, 'created_at')) = 'priority' AND UPPER(COALESCE(p_sort_dir, 'DESC')) <> 'ASC' THEN s.priority END DESC,
            CASE WHEN LOWER(COALESCE(p_sort_by, 'created_at')) = 'status' AND UPPER(COALESCE(p_sort_dir, 'DESC')) = 'ASC' THEN s.status END ASC,
            CASE WHEN LOWER(COALESCE(p_sort_by, 'created_at')) = 'status' AND UPPER(COALESCE(p_sort_dir, 'DESC')) <> 'ASC' THEN s.status END DESC,
            CASE WHEN LOWER(COALESCE(p_sort_by, 'created_at')) NOT IN ('title', 'category', 'action_url', 'priority', 'status') AND UPPER(COALESCE(p_sort_dir, 'DESC')) = 'ASC' THEN s.created_at END ASC,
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
$$;

COMMIT;
