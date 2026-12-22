-- ============================================================================
-- Migration 046: Auto-Urgent Lead Work Items, Real Work KPIs/Charts,
-- Consistent Deletes, & Strict Organization-Only Work Assignment Users
-- ============================================================================

-- 1. Purge leftover synthetic CI test users from platform_users / profiles
DO $$
BEGIN
    DELETE FROM public.platform_user_roles
    WHERE platform_user_id IN (
        SELECT id FROM public.platform_users
        WHERE LOWER(email) LIKE 'ci-e2e-%@shamiit.test'
           OR LOWER(email) LIKE '%@example.%'
    );

    DELETE FROM public.platform_users
    WHERE (LOWER(email) LIKE 'ci-e2e-%@shamiit.test' OR LOWER(email) LIKE '%@example.%')
      AND is_platform_owner = FALSE;

    -- Also handle any synthetic non-owner test accounts marked owner=true
    UPDATE public.platform_users
    SET is_platform_owner = FALSE
    WHERE LOWER(email) LIKE 'ci-e2e-%@shamiit.test';

    DELETE FROM public.platform_users
    WHERE LOWER(email) LIKE 'ci-e2e-%@shamiit.test';
EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'Skipping optional synthetic user cleanup: %', SQLERRM;
END $$;

-- 2. Allow native 'urgent' priority alongside 'low','medium','high','critical'
ALTER TABLE public.platform_work_items
    DROP CONSTRAINT IF EXISTS platform_work_items_priority_check;

ALTER TABLE public.platform_work_items
    ADD CONSTRAINT platform_work_items_priority_check
    CHECK (priority = ANY (ARRAY['low'::text, 'medium'::text, 'high'::text, 'urgent'::text, 'critical'::text]));

-- 3. Update fn_platform_compat_msg_users_search: ONLY active, non-deleted
--    organization users with real roles & departments (no synthetic test users).
CREATE OR REPLACE FUNCTION public.fn_platform_compat_msg_users_search(
    p_query text DEFAULT ''::text,
    p_exclude_id uuid DEFAULT NULL::uuid
)
RETURNS jsonb
LANGUAGE plpgsql
AS $function$
DECLARE
    v_items JSONB;
BEGIN
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', u.id,
        'user_id', u.id,
        'full_name', u.full_name,
        'email', u.email,
        'phone', u.phone,
        'avatar_url', u.avatar_url,
        'department', COALESCE(NULLIF(TRIM(u.department), ''), 'Platform Operations'),
        'designation', COALESCE(NULLIF(TRIM(u.designation), ''), 'Platform Staff'),
        'role', COALESCE(
            (
                SELECT r.display_name
                FROM public.platform_user_roles pur
                JOIN public.platform_roles r ON r.id = pur.role_id AND r.is_active = TRUE
                WHERE pur.platform_user_id = u.id AND pur.is_active = TRUE
                ORDER BY r.hierarchy_level ASC
                LIMIT 1
            ),
            NULLIF(TRIM(u.designation), ''),
            CASE WHEN u.is_platform_owner THEN 'Platform Owner' ELSE 'Platform Staff' END
        )
    ) ORDER BY u.full_name), '[]'::jsonb)
    INTO v_items
    FROM public.platform_users u
    WHERE u.deleted_at IS NULL
      AND u.status = 'active'
      AND LOWER(u.email) NOT LIKE 'ci-e2e-%@shamiit.test'
      AND LOWER(u.email) NOT LIKE '%@shamiit.test'
      AND LOWER(u.email) NOT LIKE '%@example.%'
      AND (p_exclude_id IS NULL OR u.id <> p_exclude_id)
      AND (
          NULLIF(TRIM(p_query), '') IS NULL
          OR u.full_name ILIKE '%' || TRIM(p_query) || '%'
          OR u.email ILIKE '%' || TRIM(p_query) || '%'
          OR COALESCE(u.department, '') ILIKE '%' || TRIM(p_query) || '%'
      );

    RETURN v_items;
END;
$function$;

-- 4. Update fn_platform_compat_work_upsert_item so URGENT stays 'urgent'
--    and assignee resolution strictly checks active platform_users.
CREATE OR REPLACE FUNCTION public.fn_platform_compat_work_upsert_item(
    p_item_id uuid DEFAULT NULL::uuid,
    p_payload jsonb DEFAULT '{}'::jsonb,
    p_actor_id uuid DEFAULT NULL::uuid
)
RETURNS jsonb
LANGUAGE plpgsql
AS $function$
DECLARE
    v_id UUID := p_item_id;
    v_code TEXT;
    v_default_board UUID;
    v_default_sprint UUID;
    v_actor_plat UUID := public.fn_resolve_platform_user_id(p_actor_id);
    v_board_id UUID;
    v_sprint_id UUID;
    v_team_id UUID;
    v_parent_id UUID;
    v_assignee_id UUID;
    v_assignee_ids UUID[] := ARRAY[]::UUID[];
    v_resolved UUID;
    v_elem TEXT;
    v_raw_status TEXT := UPPER(REPLACE(TRIM(COALESCE(p_payload->>'status', '')), ' ', '_'));
    v_raw_type TEXT := UPPER(TRIM(COALESCE(NULLIF(p_payload->>'work_type',''), p_payload->>'item_type', '')));
    v_raw_prio TEXT := UPPER(TRIM(COALESCE(p_payload->>'priority', '')));
    v_status TEXT;
    v_type TEXT;
    v_prio TEXT;
    v_team_name TEXT := NULLIF(TRIM(COALESCE(p_payload->>'team_name', '')), '');
BEGIN
    SELECT id INTO v_default_board FROM public.platform_work_boards WHERE is_active = TRUE ORDER BY created_at ASC LIMIT 1;
    SELECT id INTO v_default_sprint FROM public.platform_work_sprints WHERE LOWER(status) = 'active' ORDER BY start_date DESC NULLS LAST LIMIT 1;

    v_board_id := public.fn_safe_uuid(p_payload->>'board_id');
    IF v_board_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.platform_work_boards WHERE id = v_board_id) THEN
        v_board_id := NULL;
    END IF;
    IF p_item_id IS NULL THEN
        v_board_id := COALESCE(v_board_id, v_default_board);
    END IF;

    v_sprint_id := public.fn_safe_uuid(p_payload->>'sprint_id');
    IF v_sprint_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.platform_work_sprints WHERE id = v_sprint_id) THEN
        v_sprint_id := NULL;
    END IF;
    IF p_item_id IS NULL AND v_sprint_id IS NULL THEN
        v_sprint_id := v_default_sprint;
    END IF;

    v_team_id := public.fn_safe_uuid(p_payload->>'team_id');
    IF v_team_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.platform_work_teams WHERE id = v_team_id) THEN
        v_team_id := NULL;
    END IF;
    IF v_team_id IS NULL AND v_team_name IS NOT NULL THEN
        SELECT id INTO v_team_id FROM public.platform_work_teams WHERE LOWER(name) = LOWER(v_team_name) LIMIT 1;
        IF v_team_id IS NULL THEN
            INSERT INTO public.platform_work_teams (id, name, description, team_type, is_active)
            VALUES (gen_random_uuid(), v_team_name, 'Auto-created corporate team', 'CORPORATE', TRUE)
            ON CONFLICT (name) DO UPDATE SET is_active = TRUE
            RETURNING id INTO v_team_id;
        END IF;
    END IF;

    v_parent_id := public.fn_safe_uuid(p_payload->>'parent_id');
    IF v_parent_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.platform_work_items WHERE id = v_parent_id) THEN
        v_parent_id := NULL;
    END IF;

    IF jsonb_typeof(p_payload->'assignee_ids') = 'array' THEN
        FOR v_elem IN SELECT jsonb_array_elements_text(p_payload->'assignee_ids') LOOP
            v_resolved := public.fn_resolve_platform_user_id(public.fn_safe_uuid(v_elem));
            IF v_resolved IS NOT NULL AND EXISTS (
                SELECT 1 FROM public.platform_users pu
                WHERE pu.id = v_resolved AND pu.deleted_at IS NULL AND pu.status = 'active'
            ) AND NOT (v_resolved = ANY(v_assignee_ids)) THEN
                v_assignee_ids := array_append(v_assignee_ids, v_resolved);
            END IF;
        END LOOP;
    END IF;
    v_resolved := public.fn_resolve_platform_user_id(public.fn_safe_uuid(p_payload->>'assignee_id'));
    IF v_resolved IS NOT NULL AND EXISTS (
        SELECT 1 FROM public.platform_users pu
        WHERE pu.id = v_resolved AND pu.deleted_at IS NULL AND pu.status = 'active'
    ) AND NOT (v_resolved = ANY(v_assignee_ids)) THEN
        v_assignee_ids := array_prepend(v_resolved, v_assignee_ids);
    END IF;
    IF COALESCE(array_length(v_assignee_ids, 1), 0) > 0 THEN
        v_assignee_id := v_assignee_ids[1];
    END IF;

    v_status := CASE v_raw_status
        WHEN 'BACKLOG' THEN 'backlog'
        WHEN 'NEW' THEN 'todo'
        WHEN 'TODO' THEN 'todo'
        WHEN 'TO_DO' THEN 'todo'
        WHEN 'OPEN' THEN 'todo'
        WHEN 'ACTIVE' THEN 'in_progress'
        WHEN 'IN_PROGRESS' THEN 'in_progress'
        WHEN 'WORKING' THEN 'in_progress'
        WHEN 'RESOLVED' THEN 'in_review'
        WHEN 'REVIEW' THEN 'in_review'
        WHEN 'IN_REVIEW' THEN 'in_review'
        WHEN 'COMPLETED' THEN 'done'
        WHEN 'DONE' THEN 'done'
        WHEN 'CLOSED' THEN 'done'
        WHEN 'BLOCKED' THEN 'blocked'
        ELSE 'todo'
    END;
    v_type := CASE v_raw_type
        WHEN 'EPIC' THEN 'epic'
        WHEN 'STORY' THEN 'story'
        WHEN 'FEATURE' THEN 'story'
        WHEN 'BUG' THEN 'bug'
        WHEN 'ISSUE' THEN 'incident'
        WHEN 'INCIDENT' THEN 'incident'
        ELSE 'task'
    END;
    v_prio := CASE v_raw_prio
        WHEN 'LOW' THEN 'low'
        WHEN 'HIGH' THEN 'high'
        WHEN 'URGENT' THEN 'urgent'
        WHEN 'CRITICAL' THEN 'critical'
        ELSE 'medium'
    END;

    IF v_id IS NULL THEN
        v_id := gen_random_uuid();
        v_code := 'PLAT-' || LPAD(((EXTRACT(EPOCH FROM NOW())::BIGINT % 90000) + floor(random() * 99)::INT)::TEXT, 5, '0');
        INSERT INTO public.platform_work_items (
            id, item_code, title, description, item_type, status, priority, category, severity,
            board_id, sprint_id, team_id, parent_id, assignee_id, assignee_ids, reporter_id,
            story_points, estimated_hours, remaining_hours, progress_percentage, start_date, due_date, tags
        ) VALUES (
            v_id, v_code,
            COALESCE(NULLIF(TRIM(p_payload->>'title'),''), 'Untitled Task'),
            COALESCE(p_payload->>'description',''),
            v_type,
            v_status,
            v_prio,
            COALESCE(NULLIF(TRIM(p_payload->>'category'),''), 'General'),
            COALESCE(NULLIF(TRIM(p_payload->>'severity'),''), 'Medium'),
            v_board_id,
            v_sprint_id,
            v_team_id,
            v_parent_id,
            v_assignee_id,
            v_assignee_ids,
            v_actor_plat,
            GREATEST(0, COALESCE((NULLIF(TRIM(p_payload->>'story_points'),''))::NUMERIC, 2)::INT),
            GREATEST(0, COALESCE((NULLIF(TRIM(p_payload->>'estimated_hours'),''))::DOUBLE PRECISION, 0)),
            GREATEST(0, COALESCE((NULLIF(TRIM(p_payload->>'remaining_hours'),''))::DOUBLE PRECISION, 0)),
            LEAST(100, GREATEST(0, COALESCE((NULLIF(TRIM(p_payload->>'progress_percentage'),''))::INT, 0))),
            NULLIF(TRIM(COALESCE(p_payload->>'start_date','')), '')::TIMESTAMPTZ,
            NULLIF(TRIM(COALESCE(p_payload->>'due_date','')), '')::TIMESTAMPTZ,
            CASE WHEN jsonb_typeof(p_payload->'labels') = 'array'
                THEN ARRAY(SELECT jsonb_array_elements_text(p_payload->'labels'))
                ELSE '{}'::text[]
            END
        );
    ELSE
        UPDATE public.platform_work_items SET
            title = COALESCE(NULLIF(TRIM(p_payload->>'title'),''), title),
            description = COALESCE(p_payload->>'description', description),
            item_type = CASE WHEN v_raw_type <> '' THEN v_type ELSE item_type END,
            status = CASE WHEN v_raw_status <> '' THEN v_status ELSE status END,
            priority = CASE WHEN v_raw_prio <> '' THEN v_prio ELSE priority END,
            category = COALESCE(NULLIF(TRIM(p_payload->>'category'),''), category),
            severity = COALESCE(NULLIF(TRIM(p_payload->>'severity'),''), severity),
            board_id = CASE WHEN p_payload ? 'board_id' THEN COALESCE(v_board_id, board_id) ELSE board_id END,
            sprint_id = CASE WHEN p_payload ? 'sprint_id' THEN v_sprint_id ELSE sprint_id END,
            team_id = CASE WHEN (p_payload ? 'team_id' OR p_payload ? 'team_name') THEN COALESCE(v_team_id, team_id) ELSE team_id END,
            parent_id = CASE WHEN p_payload ? 'parent_id' THEN v_parent_id ELSE parent_id END,
            assignee_id = CASE WHEN (p_payload ? 'assignee_id' OR p_payload ? 'assignee_ids') THEN v_assignee_id ELSE assignee_id END,
            assignee_ids = CASE WHEN (p_payload ? 'assignee_id' OR p_payload ? 'assignee_ids') THEN v_assignee_ids ELSE assignee_ids END,
            progress_percentage = COALESCE((NULLIF(TRIM(p_payload->>'progress_percentage'),''))::INT, progress_percentage),
            story_points = COALESCE((NULLIF(TRIM(p_payload->>'story_points'),''))::NUMERIC::INT, story_points),
            estimated_hours = COALESCE((NULLIF(TRIM(p_payload->>'estimated_hours'),''))::DOUBLE PRECISION, estimated_hours),
            remaining_hours = COALESCE((NULLIF(TRIM(p_payload->>'remaining_hours'),''))::DOUBLE PRECISION, remaining_hours),
            actual_hours = COALESCE((NULLIF(TRIM(p_payload->>'actual_hours'),''))::DOUBLE PRECISION, actual_hours),
            due_date = COALESCE(NULLIF(TRIM(COALESCE(p_payload->>'due_date','')),'')::TIMESTAMPTZ, due_date),
            tags = CASE WHEN jsonb_typeof(p_payload->'labels') = 'array'
                THEN ARRAY(SELECT jsonb_array_elements_text(p_payload->'labels'))
                ELSE tags
            END,
            updated_at = NOW()
        WHERE id = v_id AND deleted_at IS NULL;
    END IF;
    RETURN jsonb_build_object('success', TRUE, 'id', v_id);
END;
$function$;

-- 5. Fix fn_platform_compat_work_items: return full accurate status KPIs
--    alongside items and clean org-filtered assignees.
CREATE OR REPLACE FUNCTION public.fn_platform_compat_work_items(
    p_board_id uuid DEFAULT NULL::uuid,
    p_sprint_id uuid DEFAULT NULL::uuid,
    p_search text DEFAULT NULL::text,
    p_status text DEFAULT NULL::text,
    p_work_type text DEFAULT NULL::text,
    p_priority text DEFAULT NULL::text,
    p_limit integer DEFAULT 100,
    p_offset integer DEFAULT 0
)
RETURNS jsonb
LANGUAGE plpgsql
AS $function$
DECLARE
    v_items JSONB;
    v_total INT := 0;
    v_new INT := 0;
    v_act INT := 0;
    v_rev INT := 0;
    v_done INT := 0;
    v_ovd INT := 0;
BEGIN
    SELECT
        COUNT(*),
        COUNT(*) FILTER (WHERE UPPER(w.status) IN ('NEW', 'BACKLOG', 'TODO')),
        COUNT(*) FILTER (WHERE UPPER(w.status) IN ('ACTIVE', 'IN_PROGRESS', 'WORKING')),
        COUNT(*) FILTER (WHERE UPPER(w.status) IN ('REVIEW', 'IN_REVIEW', 'RESOLVED')),
        COUNT(*) FILTER (WHERE UPPER(w.status) IN ('DONE', 'COMPLETED', 'CLOSED')),
        COUNT(*) FILTER (WHERE w.due_date IS NOT NULL AND w.due_date < NOW() AND UPPER(w.status) NOT IN ('DONE', 'COMPLETED', 'CLOSED'))
    INTO v_total, v_new, v_act, v_rev, v_done, v_ovd
    FROM public.platform_work_items w
    WHERE w.deleted_at IS NULL
      AND (p_board_id IS NULL OR w.board_id = p_board_id)
      AND (p_sprint_id IS NULL OR w.sprint_id = p_sprint_id)
      AND (NULLIF(TRIM(p_search), '') IS NULL OR w.title ILIKE '%' || p_search || '%' OR w.item_code ILIKE '%' || p_search || '%')
      AND (NULLIF(TRIM(p_status), '') IS NULL OR LOWER(p_status) = 'all' OR LOWER(w.status) = LOWER(p_status)
           OR (UPPER(p_status) = 'NEW' AND UPPER(w.status) IN ('NEW', 'BACKLOG', 'TODO'))
           OR (UPPER(p_status) = 'ACTIVE' AND UPPER(w.status) IN ('ACTIVE', 'IN_PROGRESS', 'WORKING'))
           OR (UPPER(p_status) = 'RESOLVED' AND UPPER(w.status) IN ('REVIEW', 'IN_REVIEW', 'RESOLVED'))
           OR (UPPER(p_status) = 'COMPLETED' AND UPPER(w.status) IN ('DONE', 'COMPLETED', 'CLOSED')))
      AND (NULLIF(TRIM(p_work_type), '') IS NULL OR LOWER(p_work_type) = 'all' OR LOWER(w.item_type) = LOWER(p_work_type))
      AND (NULLIF(TRIM(p_priority), '') IS NULL OR LOWER(p_priority) = 'all' OR LOWER(w.priority) = LOWER(p_priority));

    SELECT COALESCE(jsonb_agg(item_obj), '[]'::jsonb)
    INTO v_items
    FROM (
        SELECT jsonb_build_object(
            'id', w.id,
            'item_number', w.item_code,
            'title', w.title,
            'description', COALESCE(w.description, ''),
            'work_type', UPPER(COALESCE(w.item_type, 'TASK')),
            'priority', UPPER(COALESCE(w.priority, 'MEDIUM')),
            'status', CASE UPPER(COALESCE(w.status, 'TODO'))
                WHEN 'TODO' THEN 'NEW'
                WHEN 'BACKLOG' THEN 'NEW'
                WHEN 'IN_PROGRESS' THEN 'ACTIVE'
                WHEN 'IN_REVIEW' THEN 'RESOLVED'
                WHEN 'REVIEW' THEN 'RESOLVED'
                WHEN 'DONE' THEN 'COMPLETED'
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
            'start_date', w.start_date,
            'due_date', w.due_date,
            'is_overdue', (w.due_date IS NOT NULL AND w.due_date < NOW() AND UPPER(w.status) NOT IN ('DONE', 'COMPLETED', 'CLOSED')),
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
        ) AS item_obj
        FROM public.platform_work_items w
        LEFT JOIN public.platform_work_boards b ON b.id = w.board_id
        LEFT JOIN public.platform_work_teams t ON t.id = w.team_id
        LEFT JOIN public.platform_users ua ON ua.id = w.assignee_id
        LEFT JOIN public.platform_users ur ON ur.id = w.reporter_id
        WHERE w.deleted_at IS NULL
          AND (p_board_id IS NULL OR w.board_id = p_board_id)
          AND (p_sprint_id IS NULL OR w.sprint_id = p_sprint_id)
          AND (NULLIF(TRIM(p_search), '') IS NULL OR w.title ILIKE '%' || p_search || '%' OR w.item_code ILIKE '%' || p_search || '%')
          AND (NULLIF(TRIM(p_status), '') IS NULL OR LOWER(p_status) = 'all' OR LOWER(w.status) = LOWER(p_status)
               OR (UPPER(p_status) = 'NEW' AND UPPER(w.status) IN ('NEW', 'BACKLOG', 'TODO'))
               OR (UPPER(p_status) = 'ACTIVE' AND UPPER(w.status) IN ('ACTIVE', 'IN_PROGRESS', 'WORKING'))
               OR (UPPER(p_status) = 'RESOLVED' AND UPPER(w.status) IN ('REVIEW', 'IN_REVIEW', 'RESOLVED'))
               OR (UPPER(p_status) = 'COMPLETED' AND UPPER(w.status) IN ('DONE', 'COMPLETED', 'CLOSED')))
          AND (NULLIF(TRIM(p_work_type), '') IS NULL OR LOWER(p_work_type) = 'all' OR LOWER(w.item_type) = LOWER(p_work_type))
          AND (NULLIF(TRIM(p_priority), '') IS NULL OR LOWER(p_priority) = 'all' OR LOWER(w.priority) = LOWER(p_priority))
        ORDER BY w.updated_at DESC, w.created_at DESC
        LIMIT p_limit OFFSET p_offset
    ) sub;

    RETURN jsonb_build_object(
        'success', TRUE,
        'items', v_items,
        'total', v_total,
        'kpis', jsonb_build_object(
            'total', v_total,
            'new', v_new,
            'new_count', v_new,
            'active', v_act,
            'active_count', v_act,
            'resolved', v_rev,
            'resolved_count', v_rev,
            'completed', v_done,
            'completed_count', v_done,
            'overdue', v_ovd,
            'overdue_count', v_ovd,
            'open', v_new + v_act + v_rev
        )
    );
END;
$function$;

-- 6. Fix fn_platform_compat_work_overview: accurate KPIs, real board/sprint
--    filtered work_by_type, work_by_category, and real recent_activity from DB.
CREATE OR REPLACE FUNCTION public.fn_platform_compat_work_overview(
    p_user_id uuid,
    p_board_id uuid DEFAULT NULL::uuid,
    p_sprint_id uuid DEFAULT NULL::uuid
)
RETURNS jsonb
LANGUAGE plpgsql
AS $function$
DECLARE
    v_tot INT := 0; v_new INT := 0; v_act INT := 0; v_rev INT := 0; v_done INT := 0; v_ovd INT := 0;
    v_mine INT := 0; v_created INT := 0; v_week INT := 0;
    v_by_type JSONB; v_by_cat JSONB; v_recent JSONB;
BEGIN
    SELECT
        COUNT(*),
        COUNT(*) FILTER (WHERE UPPER(status) IN ('NEW', 'BACKLOG', 'TODO')),
        COUNT(*) FILTER (WHERE UPPER(status) IN ('ACTIVE', 'IN_PROGRESS', 'WORKING')),
        COUNT(*) FILTER (WHERE UPPER(status) IN ('REVIEW', 'IN_REVIEW', 'RESOLVED')),
        COUNT(*) FILTER (WHERE UPPER(status) IN ('DONE', 'COMPLETED', 'CLOSED')),
        COUNT(*) FILTER (WHERE due_date IS NOT NULL AND due_date < NOW() AND UPPER(status) NOT IN ('DONE', 'COMPLETED', 'CLOSED')),
        COUNT(*) FILTER (WHERE assignee_id = p_user_id OR p_user_id = ANY(assignee_ids)),
        COUNT(*) FILTER (WHERE reporter_id = p_user_id),
        COUNT(*) FILTER (WHERE due_date IS NOT NULL AND due_date >= NOW() AND due_date <= NOW() + INTERVAL '7 days' AND UPPER(status) NOT IN ('DONE', 'COMPLETED', 'CLOSED'))
    INTO v_tot, v_new, v_act, v_rev, v_done, v_ovd, v_mine, v_created, v_week
    FROM public.platform_work_items
    WHERE deleted_at IS NULL
      AND (p_board_id IS NULL OR board_id = p_board_id)
      AND (p_sprint_id IS NULL OR sprint_id = p_sprint_id);

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'type', INITCAP(s.item_type),
        'name', UPPER(s.item_type),
        'count', s.cnt,
        'percentage', CASE WHEN v_tot > 0 THEN ROUND((s.cnt::numeric / v_tot::numeric) * 100) ELSE 0 END,
        'color', CASE LOWER(s.item_type)
            WHEN 'task' THEN '#3B82F6'
            WHEN 'story' THEN '#38BDF8'
            WHEN 'bug' THEN '#EF4444'
            WHEN 'epic' THEN '#8B5CF6'
            ELSE '#94A3B8'
        END
    ) ORDER BY s.cnt DESC), '[]'::jsonb)
    INTO v_by_type
    FROM (
        SELECT LOWER(COALESCE(NULLIF(TRIM(item_type), ''), 'task')) AS item_type, COUNT(*) AS cnt
        FROM public.platform_work_items
        WHERE deleted_at IS NULL
          AND (p_board_id IS NULL OR board_id = p_board_id)
          AND (p_sprint_id IS NULL OR sprint_id = p_sprint_id)
        GROUP BY LOWER(COALESCE(NULLIF(TRIM(item_type), ''), 'task'))
    ) s;

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'category', c.category_name,
        'name', c.category_name,
        'count', c.cnt
    ) ORDER BY c.cnt DESC), '[]'::jsonb)
    INTO v_by_cat
    FROM (
        SELECT COALESCE(NULLIF(TRIM(category), ''), 'General') AS category_name, COUNT(*) AS cnt
        FROM public.platform_work_items
        WHERE deleted_at IS NULL
          AND (p_board_id IS NULL OR board_id = p_board_id)
          AND (p_sprint_id IS NULL OR sprint_id = p_sprint_id)
        GROUP BY COALESCE(NULLIF(TRIM(category), ''), 'General')
    ) c;

    SELECT COALESCE(jsonb_agg(act_obj), '[]'::jsonb)
    INTO v_recent
    FROM (
        SELECT jsonb_build_object(
            'actor_name', sub.actor_name,
            'action', sub.action_text,
            'time_ago', CASE
                WHEN EXTRACT(EPOCH FROM (NOW() - sub.ts)) < 60 THEN 'just now'
                WHEN EXTRACT(EPOCH FROM (NOW() - sub.ts)) < 3600 THEN FLOOR(EXTRACT(EPOCH FROM (NOW() - sub.ts)) / 60)::INT || ' min ago'
                WHEN EXTRACT(EPOCH FROM (NOW() - sub.ts)) < 86400 THEN FLOOR(EXTRACT(EPOCH FROM (NOW() - sub.ts)) / 3600)::INT || ' hr ago'
                ELSE FLOOR(EXTRACT(EPOCH FROM (NOW() - sub.ts)) / 86400)::INT || 'd ago'
            END,
            'avatar', COALESCE(sub.avatar_url, ''),
            'created_at', sub.ts
        ) AS act_obj
        FROM (
            -- Recent comments
            SELECT
                COALESCE(pu.full_name, 'Platform Staff') AS actor_name,
                'commented on ' || w.item_code || ': "' || LEFT(c.comment, 70) || '"' AS action_text,
                c.created_at AS ts,
                COALESCE(pu.avatar_url, '') AS avatar_url
            FROM public.platform_work_comments c
            JOIN public.platform_work_items w ON w.id = c.work_item_id AND w.deleted_at IS NULL
            LEFT JOIN public.platform_users pu ON pu.id = c.author_id
            WHERE (p_board_id IS NULL OR w.board_id = p_board_id)
              AND (p_sprint_id IS NULL OR w.sprint_id = p_sprint_id)

            UNION ALL

            -- Recent work item creations & updates
            SELECT
                COALESCE(pu.full_name, 'System') AS actor_name,
                CASE
                    WHEN w.updated_at > w.created_at + INTERVAL '5 seconds'
                        THEN 'updated ' || w.item_code || ' (' || UPPER(REPLACE(w.status, '_', ' ')) || ')'
                    ELSE 'created ' || w.item_code || ' - ' || LEFT(w.title, 65)
                END AS action_text,
                w.updated_at AS ts,
                COALESCE(pu.avatar_url, '') AS avatar_url
            FROM public.platform_work_items w
            LEFT JOIN public.platform_users pu ON pu.id = COALESCE(w.assignee_id, w.reporter_id)
            WHERE w.deleted_at IS NULL
              AND (p_board_id IS NULL OR w.board_id = p_board_id)
              AND (p_sprint_id IS NULL OR w.sprint_id = p_sprint_id)
        ) sub
        ORDER BY sub.ts DESC
        LIMIT 8
    ) ordered_acts;

    RETURN jsonb_build_object(
        'kpis', jsonb_build_object(
            'total', v_tot,
            'new', v_new,
            'new_count', v_new,
            'active', v_act,
            'active_count', v_act,
            'resolved', v_rev,
            'resolved_count', v_rev,
            'completed', v_done,
            'completed_count', v_done,
            'overdue', v_ovd,
            'overdue_count', v_ovd
        ),
        'overall_progress', jsonb_build_object(
            'total', v_tot,
            'completed', v_done,
            'percentage', CASE WHEN v_tot > 0 THEN ROUND((v_done::numeric / v_tot::numeric) * 100) ELSE 0 END
        ),
        'my_work_summary', jsonb_build_object(
            'assigned_to_me', v_mine,
            'created_by_me', v_created,
            'overdue', v_ovd,
            'due_this_week', v_week
        ),
        'work_by_type', v_by_type,
        'work_by_category', v_by_cat,
        'recent_activity', v_recent
    );
END;
$function$;

-- 7. Fix fn_platform_compat_work_teams: real team members (active org users only)
CREATE OR REPLACE FUNCTION public.fn_platform_compat_work_teams()
RETURNS jsonb
LANGUAGE plpgsql
AS $function$
DECLARE
    v_items JSONB;
BEGIN
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', t.id,
        'name', t.name,
        'team_key', UPPER(LEFT(REGEXP_REPLACE(t.name, '[^A-Za-z0-9]', '', 'g'), 3)),
        'department', COALESCE(NULLIF(TRIM(t.team_type), ''), 'Platform Operations'),
        'description', COALESCE(t.description, ''),
        'team_type', COALESCE(t.team_type, 'CORPORATE'),
        'status', CASE WHEN t.is_active THEN 'ACTIVE' ELSE 'INACTIVE' END,
        'is_active', t.is_active,
        'created_at', t.created_at,
        'lead', CASE
            WHEN l.id IS NOT NULL AND l.deleted_at IS NULL AND l.status = 'active'
            THEN jsonb_build_object('id', l.id, 'name', l.full_name, 'email', l.email, 'avatar_url', l.avatar_url)
            ELSE jsonb_build_object('name', 'Unassigned')
        END,
        'member_count', (
            SELECT COUNT(*)
            FROM public.platform_work_team_members tm
            JOIN public.platform_users pu ON pu.id = tm.user_id
            WHERE tm.team_id = t.id
              AND pu.deleted_at IS NULL
              AND pu.status = 'active'
              AND LOWER(pu.email) NOT LIKE '%@shamiit.test'
        ),
        'members', COALESCE((
            SELECT jsonb_agg(jsonb_build_object(
                'id', tm.id,
                'user_id', pu.id,
                'name', pu.full_name,
                'email', pu.email,
                'role', COALESCE(NULLIF(TRIM(tm.role), ''), NULLIF(TRIM(pu.designation), ''), 'Member'),
                'designation', pu.designation,
                'avatar_url', pu.avatar_url,
                'capacity_hours', COALESCE(tm.capacity_hours_per_day, 8) * 5,
                'daily_hours', COALESCE(tm.capacity_hours_per_day, 8),
                'is_lead', (t.lead_id = pu.id),
                'joined_at', tm.created_at
            ) ORDER BY pu.full_name ASC)
            FROM public.platform_work_team_members tm
            JOIN public.platform_users pu ON pu.id = tm.user_id
            WHERE tm.team_id = t.id
              AND pu.deleted_at IS NULL
              AND pu.status = 'active'
              AND LOWER(pu.email) NOT LIKE '%@shamiit.test'
        ), '[]'::jsonb),
        'capacity_hours', COALESCE((
            SELECT SUM(COALESCE(tm.capacity_hours_per_day, 8) * 5)
            FROM public.platform_work_team_members tm
            JOIN public.platform_users pu ON pu.id = tm.user_id
            WHERE tm.team_id = t.id AND pu.deleted_at IS NULL AND pu.status = 'active'
        ), 0),
        'planned_hours', COALESCE((
            SELECT SUM(COALESCE(w.estimated_hours, 0))
            FROM public.platform_work_items w
            WHERE w.team_id = t.id AND w.deleted_at IS NULL
        ), 0),
        'remaining_hours', GREATEST(0, COALESCE((
            SELECT SUM(COALESCE(tm.capacity_hours_per_day, 8) * 5)
            FROM public.platform_work_team_members tm
            JOIN public.platform_users pu ON pu.id = tm.user_id
            WHERE tm.team_id = t.id AND pu.deleted_at IS NULL AND pu.status = 'active'
        ), 0) - COALESCE((
            SELECT SUM(COALESCE(w.estimated_hours, 0))
            FROM public.platform_work_items w
            WHERE w.team_id = t.id AND w.deleted_at IS NULL
        ), 0)),
        'utilization_pct', 0
    ) ORDER BY t.name), '[]'::jsonb)
    INTO v_items
    FROM public.platform_work_teams t
    LEFT JOIN public.platform_users l ON l.id = t.lead_id
    WHERE t.is_active = TRUE;

    RETURN v_items;
END;
$function$;

-- 8. Auto-create URGENT NEW Work Item helper for Book a Meeting & Start a Project
CREATE OR REPLACE FUNCTION public.fn_platform_create_lead_work_item(
    p_source TEXT,
    p_ref_no TEXT,
    p_title TEXT,
    p_description TEXT,
    p_category TEXT DEFAULT 'Onboarding',
    p_labels TEXT[] DEFAULT '{}'::TEXT[],
    p_due_date TIMESTAMPTZ DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
AS $function$
DECLARE
    v_existing_id UUID;
    v_existing_code TEXT;
    v_id UUID;
    v_code TEXT;
    v_board_id UUID;
    v_sprint_id UUID;
    v_reporter_id UUID;
    v_tags TEXT[];
BEGIN
    IF NULLIF(TRIM(p_ref_no), '') IS NOT NULL THEN
        SELECT id, item_code INTO v_existing_id, v_existing_code
        FROM public.platform_work_items
        WHERE p_ref_no = ANY(tags)
          AND deleted_at IS NULL
        LIMIT 1;
        IF v_existing_id IS NOT NULL THEN
            RETURN jsonb_build_object(
                'success', TRUE,
                'id', v_existing_id,
                'item_code', v_existing_code,
                'deduplicated', TRUE
            );
        END IF;
    END IF;

    SELECT id INTO v_board_id
    FROM public.platform_work_boards
    WHERE is_active = TRUE
    ORDER BY created_at ASC
    LIMIT 1;

    SELECT id INTO v_sprint_id
    FROM public.platform_work_sprints
    WHERE LOWER(status) = 'active'
    ORDER BY start_date DESC NULLS LAST, created_at DESC
    LIMIT 1;

    SELECT id INTO v_reporter_id
    FROM public.platform_users
    WHERE deleted_at IS NULL
      AND status = 'active'
      AND LOWER(email) NOT LIKE '%@shamiit.test'
    ORDER BY is_platform_owner DESC, created_at ASC
    LIMIT 1;

    v_id := gen_random_uuid();
    LOOP
        v_code := 'PLAT-' || LPAD((floor(random() * 90000) + 10000)::INT::TEXT, 5, '0');
        EXIT WHEN NOT EXISTS (SELECT 1 FROM public.platform_work_items WHERE item_code = v_code);
    END LOOP;
    v_tags := ARRAY_REMOVE(
        ARRAY[NULLIF(TRIM(p_ref_no), ''), NULLIF(TRIM(p_source), ''), 'urgent-lead'] || COALESCE(p_labels, '{}'::TEXT[]),
        NULL
    );

    INSERT INTO public.platform_work_items (
        id, item_code, title, description, item_type, status, priority, category, severity,
        board_id, sprint_id, reporter_id, story_points, estimated_hours, remaining_hours,
        progress_percentage, start_date, due_date, tags
    ) VALUES (
        v_id,
        v_code,
        COALESCE(NULLIF(TRIM(p_title), ''), 'Urgent Customer Request'),
        COALESCE(p_description, ''),
        'task',
        'todo',
        'urgent',
        COALESCE(NULLIF(TRIM(p_category), ''), 'Onboarding'),
        'Critical',
        v_board_id,
        v_sprint_id,
        v_reporter_id,
        2,
        1.0,
        1.0,
        0,
        NOW(),
        COALESCE(p_due_date, NOW() + INTERVAL '24 hours'),
        v_tags
    );

    RETURN jsonb_build_object(
        'success', TRUE,
        'id', v_id,
        'item_code', v_code,
        'status', 'NEW',
        'priority', 'URGENT'
    );
END;
$function$;
