-- Migration 150: Event-Driven Notification Push Trigger, Dedupe Tracking, Slow Route & Gateway SP Optimization, and FK 500 Fixes

-- 1. Partial & covering indexes for high-frequency endpoints
CREATE INDEX IF NOT EXISTS idx_notifications_dedupe_lookup
    ON public.notifications (user_id, dedupe_key, created_at DESC)
    WHERE dedupe_key IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_user_documents_active_id
    ON public.user_documents (id, institute_id)
    WHERE COALESCE(is_deleted, FALSE) = FALSE;

CREATE INDEX IF NOT EXISTS idx_document_shares_doc_token
    ON public.document_shares (document_id, access_token);

DO $$
BEGIN
    IF to_regclass('public.platform_work_items') IS NOT NULL THEN
        EXECUTE 'CREATE INDEX IF NOT EXISTS idx_platform_work_items_active_board_sprint ON public.platform_work_items (board_id, sprint_id, updated_at DESC) WHERE deleted_at IS NULL';
    END IF;
END $$;

-- 2. Tracked notification emitter: distinguishes newly inserted notifications (was_created=TRUE)
-- from dedupe-updated existing rows (was_created=FALSE) so ReminderWorker / hubs NEVER broadcast
-- redundant WebSocket events or trigger client inbox pulls every 60s.
CREATE OR REPLACE FUNCTION public.fn_emit_notification_tracked(
    p_institute_id uuid,
    p_user_id uuid,
    p_title text,
    p_message text,
    p_type text,
    p_category text DEFAULT 'General'::text,
    p_priority text DEFAULT 'normal'::text,
    p_reference_id uuid DEFAULT NULL::uuid,
    p_reference_type text DEFAULT NULL::text,
    p_action_url text DEFAULT NULL::text,
    p_portal_scope text DEFAULT 'all'::text,
    p_actor_id uuid DEFAULT NULL::uuid,
    p_actor_name text DEFAULT NULL::text,
    p_partner_id uuid DEFAULT NULL::uuid,
    p_metadata jsonb DEFAULT '{}'::jsonb,
    p_dedupe_key text DEFAULT NULL::text
)
RETURNS TABLE(notification_id uuid, was_created boolean)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_existing_id UUID;
    v_new_id UUID;
    v_body TEXT := COALESCE(NULLIF(BTRIM(p_message), ''), NULLIF(BTRIM(p_title), ''), 'Notification');
    v_meta JSONB := COALESCE(p_metadata, '{}'::jsonb);
    v_is_sre BOOLEAN := COALESCE(p_dedupe_key, '') LIKE 'rem:sre:%';
BEGIN
    IF NULLIF(BTRIM(COALESCE(p_title, '')), '') IS NULL THEN
        RETURN;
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
            RETURN QUERY SELECT v_existing_id, FALSE;
            RETURN;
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
        'Unread',
        NOW()
    );

    RETURN QUERY SELECT v_new_id, TRUE;
END;
$function$;

-- 3. Tracked role notification emitter returning strictly count of NEW inserts
CREATE OR REPLACE FUNCTION public.fn_emit_platform_role_notifications_tracked(
    p_topic text,
    p_role_codes text[],
    p_permission_keys text[],
    p_title text,
    p_message text,
    p_type text,
    p_category text DEFAULT 'Platform'::text,
    p_priority text DEFAULT 'normal'::text,
    p_reference_id uuid DEFAULT NULL::uuid,
    p_reference_type text DEFAULT NULL::text,
    p_action_url text DEFAULT NULL::text,
    p_institute_id uuid DEFAULT NULL::uuid,
    p_exclude_user_id uuid DEFAULT NULL::uuid,
    p_metadata jsonb DEFAULT '{}'::jsonb,
    p_dedupe_prefix text DEFAULT NULL::text
)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_uid UUID;
    v_count INT := 0;
    v_exclude_email TEXT;
    v_dedupe TEXT;
    v_res_id UUID;
    v_created BOOLEAN;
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
          AND COALESCE(
              LOWER(NULLIF(BTRIM(CASE WHEN p_topic IS NOT NULL THEN pu.notification_topics ->> p_topic ELSE NULL END), '')),
              'auto'
          ) <> 'false'
          AND (
              LOWER(COALESCE(CASE WHEN p_topic IS NOT NULL THEN pu.notification_topics ->> p_topic ELSE NULL END, '')) = 'true'
              OR COALESCE(pu.is_platform_owner, FALSE) = TRUE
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
        v_dedupe := CASE WHEN NULLIF(BTRIM(COALESCE(p_dedupe_prefix, '')), '') IS NOT NULL
                         THEN p_dedupe_prefix || ':' || v_uid::TEXT
                         ELSE NULL END;
        SELECT notification_id, was_created INTO v_res_id, v_created
        FROM public.fn_emit_notification_tracked(
            p_institute_id, v_uid, p_title, p_message, p_type, p_category, p_priority,
            p_reference_id, p_reference_type, p_action_url, 'platform', NULL, NULL, NULL,
            p_metadata, v_dedupe
        );
        IF COALESCE(v_created, FALSE) THEN
            v_count := v_count + 1;
        END IF;
    END LOOP;

    RETURN v_count;
END;
$function$;

-- 4. True DB Event-Queue Publisher: emit pg_notify ONLY on actual INSERT into public.notifications
CREATE OR REPLACE FUNCTION public.fn_notify_notification_insert_trigger()
RETURNS trigger
LANGUAGE plpgsql
AS $function$
DECLARE
    v_payload JSONB;
BEGIN
    v_payload := jsonb_build_object(
        'id', NEW.id::text,
        'institute_id', NEW.institute_id::text,
        'user_id', NEW.user_id::text,
        'partner_id', NEW.partner_id::text,
        'title', LEFT(COALESCE(NEW.title, ''), 240),
        'message', LEFT(COALESCE(NEW.message, NEW.body, ''), 500),
        'notif_type', COALESCE(NEW.type, 'general'),
        'category', COALESCE(NEW.category, 'General'),
        'priority', COALESCE(NEW.priority, 'normal'),
        'reference_id', NEW.reference_id::text,
        'reference_type', NEW.reference_type,
        'action_url', NEW.action_url,
        'portal_scope', COALESCE(NEW.portal_scope, 'all'),
        'is_read', COALESCE(NEW.is_read, FALSE),
        'status', COALESCE(NEW.status, 'Unread'),
        'created_at', NEW.created_at
    );
    PERFORM pg_notify('notification_created', v_payload::text);
    RETURN NEW;
EXCEPTION WHEN OTHERS THEN
    RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_notifications_pg_notify ON public.notifications;
CREATE TRIGGER trg_notifications_pg_notify
    AFTER INSERT ON public.notifications
    FOR EACH ROW
    EXECUTE FUNCTION public.fn_notify_notification_insert_trigger();

-- 5. Optimize fn_platform_get_api_gateway_overview (bound scan to last 7 days via idx_api_request_logs_created_at_desc)
CREATE OR REPLACE FUNCTION public.fn_platform_get_api_gateway_overview(
    p_search text DEFAULT NULL::text,
    p_category text DEFAULT NULL::text,
    p_status text DEFAULT NULL::text,
    p_page integer DEFAULT 1,
    p_page_size integer DEFAULT 15,
    p_sort_by text DEFAULT 'requests'::text,
    p_sort_dir text DEFAULT 'DESC'::text
)
RETURNS jsonb
LANGUAGE plpgsql
AS $function$
DECLARE
    v_sb TEXT := COALESCE(NULLIF(LOWER(TRIM(COALESCE(p_sort_by, ''))), ''), 'requests');
    v_sd TEXT := CASE WHEN UPPER(TRIM(COALESCE(p_sort_dir, 'DESC'))) = 'ASC' THEN 'ASC' ELSE 'DESC' END;
    v_total INT := 0;
    v_items JSONB;
    v_daily JSONB;
    v_cat_summary JSONB;
    v_total_req BIGINT := 0;
    v_success_req BIGINT := 0;
    v_rate_hits BIGINT := 0;
    v_avg_ms NUMERIC := 0;
    v_total_apis INT := 0;
BEGIN
    CREATE TEMP TABLE IF NOT EXISTS _tmp_gw_path_stats (
        path TEXT,
        total_requests BIGINT,
        success_requests BIGINT,
        avg_response_time DOUBLE PRECISION,
        rate_limit_hits BIGINT
    ) ON COMMIT DROP;
    TRUNCATE _tmp_gw_path_stats;

    INSERT INTO _tmp_gw_path_stats
    SELECT
        l.path,
        COUNT(*)::bigint AS total_requests,
        COUNT(*) FILTER (WHERE l.status_code < 400)::bigint AS success_requests,
        COALESCE(AVG(l.response_time_ms), 0)::double precision AS avg_response_time,
        COUNT(*) FILTER (WHERE l.status_code = 429)::bigint AS rate_limit_hits
    FROM public.api_request_logs l
    WHERE l.created_at >= NOW() - INTERVAL '7 days'
    GROUP BY l.path;

    SELECT
        COALESCE(SUM(total_requests), 0),
        COALESCE(SUM(success_requests), 0),
        COALESCE(SUM(rate_limit_hits), 0),
        CASE WHEN COALESCE(SUM(total_requests), 0) > 0
             THEN ROUND((SUM(avg_response_time * total_requests) / SUM(total_requests))::numeric, 1)
             ELSE 142.0 END
    INTO v_total_req, v_success_req, v_rate_hits, v_avg_ms
    FROM _tmp_gw_path_stats;

    SELECT COUNT(*)::int INTO v_total_apis FROM public.api_gateway_configs;

    WITH agg AS (
        SELECT
            c.path_prefix,
            c.api_name,
            c.category,
            c.version,
            c.is_active,
            c.updated_at,
            COALESCE(SUM(p.total_requests), 0)::bigint AS requests,
            COALESCE(SUM(p.success_requests), 0)::bigint AS success_requests,
            COALESCE(AVG(p.avg_response_time), 0)::double precision AS avg_response_time,
            COALESCE(SUM(p.rate_limit_hits), 0)::bigint AS rate_limit_hits
        FROM public.api_gateway_configs c
        LEFT JOIN _tmp_gw_path_stats p ON p.path LIKE c.path_prefix || '%'
        GROUP BY c.path_prefix, c.api_name, c.category, c.version, c.is_active, c.updated_at
    ), filtered AS (
        SELECT
            path_prefix, api_name, category, version, is_active, updated_at,
            requests,
            CASE WHEN requests > 0 THEN ROUND((success_requests::numeric / requests::numeric) * 100, 2) ELSE 100.0 END AS success_rate,
            ROUND(avg_response_time::numeric, 1) AS avg_response_ms,
            rate_limit_hits
        FROM agg
        WHERE (p_search IS NULL OR api_name ILIKE '%' || p_search || '%' OR path_prefix ILIKE '%' || p_search || '%')
          AND (p_category IS NULL OR LOWER(p_category) = 'all' OR LOWER(category) = LOWER(p_category))
          AND (p_status IS NULL OR LOWER(p_status) = 'all' OR (LOWER(p_status) = 'active' AND is_active) OR (LOWER(p_status) = 'disabled' AND NOT is_active))
    )
    SELECT
        (SELECT COUNT(*)::int FROM filtered),
        COALESCE((SELECT jsonb_agg(row_to_json(t)) FROM (
            SELECT * FROM filtered
            ORDER BY
                CASE WHEN v_sd = 'ASC' AND v_sb = 'api_name' THEN LOWER(COALESCE(api_name, '')) END ASC NULLS LAST,
                CASE WHEN v_sd = 'DESC' AND v_sb = 'api_name' THEN LOWER(COALESCE(api_name, '')) END DESC NULLS LAST,
                CASE WHEN v_sd = 'ASC' AND v_sb = 'path_prefix' THEN LOWER(COALESCE(path_prefix, '')) END ASC NULLS LAST,
                CASE WHEN v_sd = 'DESC' AND v_sb = 'path_prefix' THEN LOWER(COALESCE(path_prefix, '')) END DESC NULLS LAST,
                CASE WHEN v_sd = 'ASC' AND v_sb = 'category' THEN LOWER(COALESCE(category, '')) END ASC NULLS LAST,
                CASE WHEN v_sd = 'DESC' AND v_sb = 'category' THEN LOWER(COALESCE(category, '')) END DESC NULLS LAST,
                CASE WHEN v_sd = 'ASC' AND v_sb = 'is_active' THEN (CASE WHEN is_active THEN 1 ELSE 0 END) END ASC NULLS LAST,
                CASE WHEN v_sd = 'DESC' AND v_sb = 'is_active' THEN (CASE WHEN is_active THEN 1 ELSE 0 END) END DESC NULLS LAST,
                CASE WHEN v_sd = 'ASC' AND v_sb = 'requests' THEN requests END ASC NULLS LAST,
                CASE WHEN v_sd = 'DESC' AND v_sb = 'requests' THEN requests END DESC NULLS LAST,
                CASE WHEN v_sd = 'ASC' AND v_sb = 'success_rate' THEN success_rate END ASC NULLS LAST,
                CASE WHEN v_sd = 'DESC' AND v_sb = 'success_rate' THEN success_rate END DESC NULLS LAST,
                CASE WHEN v_sd = 'ASC' AND v_sb = 'avg_response_ms' THEN avg_response_ms END ASC NULLS LAST,
                CASE WHEN v_sd = 'DESC' AND v_sb = 'avg_response_ms' THEN avg_response_ms END DESC NULLS LAST,
                CASE WHEN v_sd = 'ASC' AND v_sb = 'rate_limit_hits' THEN rate_limit_hits END ASC NULLS LAST,
                CASE WHEN v_sd = 'DESC' AND v_sb = 'rate_limit_hits' THEN rate_limit_hits END DESC NULLS LAST,
                requests DESC, api_name ASC
            LIMIT p_page_size OFFSET GREATEST(p_page - 1, 0) * p_page_size
        ) t), '[]'::jsonb),
        COALESCE((SELECT jsonb_agg(jsonb_build_object(
            'category', cat.category, 'count', cat.cnt, 'requests', cat.reqs
        ) ORDER BY cat.reqs DESC) FROM (
            SELECT category, COUNT(*)::int AS cnt, COALESCE(SUM(requests), 0)::bigint AS reqs
            FROM agg GROUP BY category
        ) cat), '[]'::jsonb)
    INTO v_total, v_items, v_cat_summary;

    WITH day_agg AS (
        SELECT
            l.created_at::date AS log_date,
            COUNT(*)::int AS total_requests,
            COUNT(*) FILTER (WHERE l.status_code < 400)::int AS success_requests,
            COUNT(*) FILTER (WHERE l.status_code >= 400)::int AS failed_requests
        FROM public.api_request_logs l
        WHERE l.created_at >= NOW()::date - INTERVAL '6 days'
        GROUP BY l.created_at::date
    )
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'date', d::date,
        'label', to_char(d, 'Mon DD'),
        'requests', COALESCE(ds.total_requests, 0),
        'successful', COALESCE(ds.success_requests, 0),
        'failed', COALESCE(ds.failed_requests, 0)
    ) ORDER BY d), '[]'::jsonb)
    INTO v_daily
    FROM generate_series(NOW()::date - INTERVAL '6 days', NOW()::date, INTERVAL '1 day') AS d
    LEFT JOIN day_agg ds ON ds.log_date = d::date;

    RETURN jsonb_build_object(
        'metrics', jsonb_build_object(
            'total_apis', v_total_apis,
            'total_requests', v_total_req,
            'success_rate', CASE WHEN v_total_req > 0 THEN ROUND((v_success_req::numeric / v_total_req::numeric) * 100, 2) ELSE 99.6 END,
            'avg_response_ms', v_avg_ms,
            'rate_limit_hits', v_rate_hits
        ),
        'items', v_items,
        'total', v_total,
        'page', p_page,
        'page_size', p_page_size,
        'daily_traffic', v_daily,
        'category_breakdown', v_cat_summary
    );
END;
$function$;

-- 6. Prevent FK 500 crashes when Platform / Master staff invoke Live Chat config SPs
CREATE OR REPLACE FUNCTION public.fn_lc_admin_save_config_draft(
    p_institute_id uuid,
    p_actor_id uuid,
    p_draft_config jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
AS $function$
DECLARE
    v_draft JSONB;
    v_pub JSONB;
    v_actor_profile UUID;
BEGIN
    SELECT id INTO v_actor_profile FROM public.profiles WHERE id = p_actor_id LIMIT 1;

    INSERT INTO public.live_chat_configs (institute_id, draft_config, updated_by)
    VALUES (p_institute_id, p_draft_config, v_actor_profile)
    ON CONFLICT (institute_id) DO UPDATE SET
        draft_config = EXCLUDED.draft_config,
        updated_by = COALESCE(v_actor_profile, public.live_chat_configs.updated_by),
        updated_at = NOW()
    RETURNING draft_config, published_config
    INTO v_draft, v_pub;

    RETURN jsonb_build_object(
        'success', TRUE,
        'draft_config', COALESCE(v_draft, '{}'::jsonb),
        'has_unpublished_changes', (COALESCE(v_draft, '{}'::jsonb) IS DISTINCT FROM COALESCE(v_pub, '{}'::jsonb))
    );
END;
$function$;

CREATE OR REPLACE FUNCTION public.fn_lc_admin_publish_config(
    p_institute_id uuid,
    p_actor_id uuid,
    p_actor_name text
)
RETURNS jsonb
LANGUAGE plpgsql
AS $function$
DECLARE
    v_pub JSONB := '{}'::jsonb;
    v_actor_profile UUID;
BEGIN
    SELECT id INTO v_actor_profile FROM public.profiles WHERE id = p_actor_id LIMIT 1;

    UPDATE public.live_chat_configs
    SET published_config = draft_config,
        prompt_history = COALESCE(prompt_history, '[]'::jsonb) || jsonb_build_array(
            jsonb_build_object(
                'published_at', NOW(),
                'published_by', COALESCE(NULLIF(TRIM(p_actor_name), ''), 'Admin'),
                'system_prompt', draft_config->'ai'->>'system_prompt'
            )
        ),
        published_at = NOW(),
        published_by = v_actor_profile,
        updated_at = NOW()
    WHERE institute_id = p_institute_id
    RETURNING published_config
    INTO v_pub;

    RETURN jsonb_build_object(
        'success', TRUE,
        'published_config', COALESCE(v_pub, '{}'::jsonb)
    );
END;
$function$;

-- 7. Single-pass Work Item Detail SP (replaces fetching 500 items + 4 serial SQL queries)
CREATE OR REPLACE FUNCTION public.fn_platform_compat_work_item_detail(p_item_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
AS $function$
DECLARE
    v_item JSONB;
    v_comments JSONB;
    v_checklists JSONB;
    v_attachments JSONB;
BEGIN
    SELECT jsonb_build_object(
        'id', w.id,
        'item_number', w.item_code,
        'title', w.title,
        'description', COALESCE(w.description, ''),
        'work_type', UPPER(COALESCE(w.item_type, 'TASK')),
        'priority', UPPER(COALESCE(w.priority, 'MEDIUM')),
        'status', CASE UPPER(REPLACE(TRIM(COALESCE(w.status, 'TODO')), ' ', '_'))
            WHEN 'TODO' THEN 'NEW'
            WHEN 'BACKLOG' THEN 'NEW'
            WHEN 'OPEN' THEN 'NEW'
            WHEN 'PLANNED' THEN 'NEW'
            WHEN 'IN_PROGRESS' THEN 'ACTIVE'
            WHEN 'WORKING' THEN 'ACTIVE'
            WHEN 'DOING' THEN 'ACTIVE'
            WHEN 'IN_REVIEW' THEN 'RESOLVED'
            WHEN 'REVIEW' THEN 'RESOLVED'
            WHEN 'DONE' THEN 'COMPLETED'
            WHEN 'CLOSED' THEN 'COMPLETED'
            ELSE UPPER(COALESCE(w.status, 'NEW'))
        END,
        'category', COALESCE(NULLIF(TRIM(w.category), ''), 'General'),
        'progress_percentage', COALESCE(w.progress_percentage, 0),
        'rank', COALESCE(w.rank, 1000.0),
        'estimated_hours', COALESCE(w.estimated_hours, 0),
        'remaining_hours', COALESCE(w.remaining_hours, 0),
        'actual_hours', COALESCE(w.actual_hours, 0),
        'story_points', COALESCE(w.story_points, 2),
        'severity', COALESCE(w.severity, 'Medium'),
        'board_id', w.board_id,
        'board_name', COALESCE(b.name, 'Institute Work Board'),
        'sprint_id', w.sprint_id,
        'team_id', w.team_id,
        'team_name', t.name,
        'parent_id', w.parent_id,
        'parent_code', pw.item_code,
        'parent_title', pw.title,
        'reporter_id', w.reporter_id,
        'start_date', w.start_date,
        'due_date', w.due_date,
        'is_overdue', public.fn_is_work_item_overdue(w.due_date, w.status),
        'reporter_name', COALESCE(ur.full_name, 'Platform Owner'),
        'assignees', COALESCE(
            CASE
                WHEN COALESCE(array_length(w.assignee_ids, 1), 0) > 0 THEN (
                    SELECT jsonb_agg(jsonb_build_object(
                        'user_id', u2.id,
                        'id', u2.id,
                        'full_name', COALESCE(u2.full_name, 'Staff'),
                        'email', u2.email,
                        'avatar_url', u2.avatar_url,
                        'department', COALESCE(u2.department, 'Platform Operations'),
                        'role', COALESCE(NULLIF(TRIM(u2.designation), ''), 'Platform Staff')
                    ))
                    FROM public.platform_users u2
                    WHERE u2.id = ANY(w.assignee_ids)
                      AND u2.deleted_at IS NULL
                      AND u2.status = 'active'
                )
                WHEN w.assignee_id IS NOT NULL AND ua.id IS NOT NULL AND ua.deleted_at IS NULL AND ua.status = 'active' THEN jsonb_build_array(jsonb_build_object(
                    'user_id', ua.id,
                    'id', ua.id,
                    'full_name', COALESCE(ua.full_name, 'Staff'),
                    'email', ua.email,
                    'avatar_url', ua.avatar_url,
                    'department', COALESCE(ua.department, 'Platform Operations'),
                    'role', COALESCE(NULLIF(TRIM(ua.designation), ''), 'Platform Staff')
                ))
                ELSE '[]'::jsonb
            END,
            '[]'::jsonb
        ),
        'comments_count', (SELECT COUNT(*) FROM public.platform_work_comments c WHERE c.work_item_id = w.id),
        'checklist_total', (SELECT COUNT(*) FROM public.platform_work_checklists ch WHERE ch.work_item_id = w.id),
        'checklist_completed', (SELECT COUNT(*) FROM public.platform_work_checklists ch WHERE ch.work_item_id = w.id AND ch.is_completed),
        'labels', COALESCE(to_jsonb(w.tags), '[]'::jsonb),
        'created_at', w.created_at,
        'updated_at', w.updated_at
    )
    INTO v_item
    FROM public.platform_work_items w
    LEFT JOIN public.platform_work_boards b ON b.id = w.board_id
    LEFT JOIN public.platform_work_teams t ON t.id = w.team_id
    LEFT JOIN public.platform_work_items pw ON pw.id = w.parent_id
    LEFT JOIN public.platform_users ur ON ur.id = w.reporter_id
    LEFT JOIN public.platform_users ua ON ua.id = w.assignee_id
    WHERE w.id = p_item_id
      AND w.deleted_at IS NULL
    LIMIT 1;

    IF v_item IS NULL THEN
        RETURN NULL;
    END IF;

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', c.id,
        'work_item_id', c.work_item_id,
        'author_id', c.author_id,
        'comment_text', c.comment,
        'content', c.comment,
        'comment', c.comment,
        'created_at', c.created_at,
        'author_name', COALESCE(NULLIF(TRIM(u.full_name), ''), NULLIF(TRIM(u.email), ''), 'Team Member'),
        'author_avatar', u.avatar_url
    ) ORDER BY c.created_at ASC), '[]'::jsonb)
    INTO v_comments
    FROM public.platform_work_comments c
    LEFT JOIN public.platform_users u ON u.id = c.author_id
    WHERE c.work_item_id = p_item_id;

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', ch.id,
        'work_item_id', ch.work_item_id,
        'title', ch.title,
        'is_completed', ch.is_completed,
        'sort_order', ch.sort_order,
        'created_at', ch.created_at
    ) ORDER BY ch.sort_order ASC, ch.created_at ASC), '[]'::jsonb)
    INTO v_checklists
    FROM public.platform_work_checklists ch
    WHERE ch.work_item_id = p_item_id;

    v_attachments := COALESCE(public.fn_platform_compat_work_attachments_list(p_item_id), '[]'::jsonb);

    RETURN v_item || jsonb_build_object(
        'comments', v_comments,
        'checklists', v_checklists,
        'attachments', v_attachments,
        'attachments_count', CASE WHEN jsonb_typeof(v_attachments) = 'array' THEN jsonb_array_length(v_attachments) ELSE 0 END,
        'activity', '[]'::jsonb,
        'activity_logs', '[]'::jsonb,
        'children', '[]'::jsonb,
        'dependencies', '[]'::jsonb
    );
END;
$function$;

-- 8. Consolidated Work Management Bootstrap SP (combines boards, sprints, teams, users, roles, lookups, academic options)
CREATE OR REPLACE FUNCTION public.fn_platform_compat_work_bootstrap(p_institute_id uuid DEFAULT NULL::uuid)
RETURNS jsonb
LANGUAGE plpgsql
AS $function$
DECLARE
    v_boards JSONB := COALESCE(public.fn_platform_compat_work_boards(), '[]'::jsonb);
    v_sprints JSONB := COALESCE(public.fn_platform_compat_work_sprints(NULL), '[]'::jsonb);
    v_teams JSONB := COALESCE(public.fn_platform_compat_work_teams(), '[]'::jsonb);
    v_users JSONB := COALESCE(public.fn_platform_compat_msg_users_search('', NULL), '[]'::jsonb);
    v_roles JSONB := COALESCE(public.fn_platform_list_roles(), '[]'::jsonb);
    v_lookups JSONB := COALESCE((public.fn_platform_get_lookups(NULL, FALSE))->'keys', '[]'::jsonb);
    v_acad JSONB := COALESCE(public.fn_get_work_academic_options(COALESCE(p_institute_id, public.fn_get_company_hq_org_id())), '{"classes":[],"sections":[],"subjects":[]}'::jsonb);
BEGIN
    RETURN jsonb_build_object(
        'boards', v_boards,
        'sprints', v_sprints,
        'teams', v_teams,
        'users', v_users,
        'roles', v_roles,
        'lookups', v_lookups,
        'academic_options', v_acad
    );
END;
$function$;

NOTIFY pgrst, 'reload schema';
