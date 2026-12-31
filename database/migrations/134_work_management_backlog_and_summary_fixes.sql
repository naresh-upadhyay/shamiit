-- ============================================================================
-- Migration 134: Work Management Backlog Hierarchy, Type KPIs, Summary & Filters
-- ============================================================================

BEGIN;

-- 1. Upgrade fn_platform_compat_work_items to expose parent_id, parent_code,
--    parent_title, and reporter_id so Backlog nesting & "Created by Me" work 1:1.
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
            'parent_id', w.parent_id,
            'parent_code', pw.item_code,
            'parent_title', pw.title,
            'reporter_id', w.reporter_id,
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
        LEFT JOIN public.platform_work_items pw ON pw.id = w.parent_id AND pw.deleted_at IS NULL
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


-- 2. Dedicated SP for Platform Backlog Tree: returns true per-type KPIs, real
--    epics with accurate stable descendant counts, and nested children cleanly.
CREATE OR REPLACE FUNCTION public.fn_platform_compat_work_backlog(
    p_board_id uuid DEFAULT NULL::uuid,
    p_epic_id uuid DEFAULT NULL::uuid,
    p_search text DEFAULT NULL::text,
    p_type text DEFAULT NULL::text,
    p_page integer DEFAULT 1,
    p_page_size integer DEFAULT 500
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_epics JSONB := '[]'::jsonb;
    v_stories JSONB := '[]'::jsonb;
    v_kpis JSONB;
    v_selected_epic JSONB := NULL;
    v_clean_type TEXT := UPPER(TRIM(COALESCE(p_type, '')));
    v_eff_type TEXT := CASE WHEN v_clean_type IN ('', 'ALL') THEN NULL ELSE LOWER(v_clean_type) END;
BEGIN
    -- KPIs reflect full board scope across all real work types (excluding removed ISSUE/IMPROVEMENT).
    SELECT jsonb_build_object(
        'total_backlog', COUNT(*),
        'total_items', COUNT(*),
        'epics', COUNT(*) FILTER (WHERE LOWER(item_type) = 'epic'),
        'total_epics', COUNT(*) FILTER (WHERE LOWER(item_type) = 'epic'),
        'stories', COUNT(*) FILTER (WHERE LOWER(item_type) = 'story'),
        'tasks', COUNT(*) FILTER (WHERE LOWER(item_type) = 'task'),
        'bugs', COUNT(*) FILTER (WHERE LOWER(item_type) = 'bug')
    )
    INTO v_kpis
    FROM public.platform_work_items w
    WHERE w.deleted_at IS NULL
      AND (p_board_id IS NULL OR w.board_id = p_board_id);

    -- Epics list with stable descendant counts (direct children + grandchildren under stories)
    SELECT COALESCE(jsonb_agg(epic_obj ORDER BY epic_rank ASC, epic_code ASC), '[]'::jsonb)
    INTO v_epics
    FROM (
        SELECT
            e.rank AS epic_rank,
            e.item_code AS epic_code,
            jsonb_build_object(
                'id', e.id,
                'item_number', e.item_code,
                'title', e.title,
                'description', COALESCE(e.description, ''),
                'category', COALESCE(NULLIF(TRIM(e.category), ''), 'General'),
                'priority', UPPER(COALESCE(e.priority, 'MEDIUM')),
                'status', CASE UPPER(COALESCE(e.status, 'TODO'))
                    WHEN 'TODO' THEN 'NEW'
                    WHEN 'BACKLOG' THEN 'NEW'
                    WHEN 'IN_PROGRESS' THEN 'ACTIVE'
                    WHEN 'IN_REVIEW' THEN 'RESOLVED'
                    WHEN 'REVIEW' THEN 'RESOLVED'
                    WHEN 'DONE' THEN 'COMPLETED'
                    ELSE UPPER(COALESCE(e.status, 'NEW'))
                END,
                'rank', COALESCE(e.rank, 100.0),
                'estimated_hours', COALESCE(e.estimated_hours, 0),
                'story_points', COALESCE(e.story_points, 0),
                'start_date', e.start_date,
                'due_date', e.due_date,
                'items_count', (
                    SELECT COUNT(*) FROM public.platform_work_items d
                    WHERE d.deleted_at IS NULL
                      AND LOWER(d.item_type) <> 'epic'
                      AND (
                          d.parent_id = e.id
                          OR d.parent_id IN (
                              SELECT s2.id FROM public.platform_work_items s2
                              WHERE s2.parent_id = e.id AND s2.deleted_at IS NULL
                          )
                      )
                      AND (p_board_id IS NULL OR d.board_id = p_board_id)
                )
            ) AS epic_obj
        FROM public.platform_work_items e
        WHERE e.deleted_at IS NULL
          AND LOWER(e.item_type) = 'epic'
          AND (p_board_id IS NULL OR e.board_id = p_board_id)
    ) sub;

    IF p_epic_id IS NOT NULL THEN
        SELECT elem INTO v_selected_epic
        FROM jsonb_array_elements(v_epics) elem
        WHERE elem->>'id' = p_epic_id::text
        LIMIT 1;
    END IF;

    -- Non-epic top-level backlog items (scoped to selected epic if one was requested) with nested children
    SELECT COALESCE(jsonb_agg(item_obj), '[]'::jsonb)
    INTO v_stories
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
            'board_id', w.board_id,
            'board_name', COALESCE(b.name, 'Institute Work Board'),
            'sprint_id', w.sprint_id,
            'team_id', w.team_id,
            'team_name', t.name,
            'parent_id', w.parent_id,
            'parent_code', pw.item_code,
            'parent_title', pw.title,
            'reporter_id', w.reporter_id,
            'reporter_name', COALESCE(ur.full_name, 'Platform Owner'),
            'start_date', w.start_date,
            'due_date', w.due_date,
            'is_overdue', (w.due_date IS NOT NULL AND w.due_date < NOW() AND UPPER(w.status) NOT IN ('DONE', 'COMPLETED', 'CLOSED')),
            'labels', COALESCE(to_jsonb(w.tags), '[]'::jsonb),
            'assignees', COALESCE(
                CASE
                    WHEN COALESCE(array_length(w.assignee_ids, 1), 0) > 0 THEN (
                        SELECT jsonb_agg(jsonb_build_object(
                            'user_id', u2.id, 'id', u2.id,
                            'full_name', COALESCE(u2.full_name, 'Staff'),
                            'email', u2.email, 'avatar_url', u2.avatar_url,
                            'department', COALESCE(u2.department, 'Platform Operations'),
                            'role', COALESCE(NULLIF(TRIM(u2.designation), ''), 'Platform Staff')
                        ))
                        FROM public.platform_users u2
                        WHERE u2.id = ANY(w.assignee_ids) AND u2.deleted_at IS NULL AND u2.status = 'active'
                    )
                    WHEN w.assignee_id IS NOT NULL AND ua.id IS NOT NULL AND ua.deleted_at IS NULL AND ua.status = 'active' THEN jsonb_build_array(jsonb_build_object(
                        'user_id', ua.id, 'id', ua.id,
                        'full_name', COALESCE(ua.full_name, 'Staff'),
                        'email', ua.email, 'avatar_url', ua.avatar_url,
                        'department', COALESCE(ua.department, 'Platform Operations'),
                        'role', COALESCE(NULLIF(TRIM(ua.designation), ''), 'Platform Staff')
                    ))
                    ELSE '[]'::jsonb
                END,
                '[]'::jsonb
            ),
            'children', COALESCE((
                SELECT jsonb_agg(jsonb_build_object(
                    'id', c.id,
                    'item_number', c.item_code,
                    'title', c.title,
                    'description', COALESCE(c.description, ''),
                    'work_type', UPPER(COALESCE(c.item_type, 'TASK')),
                    'priority', UPPER(COALESCE(c.priority, 'MEDIUM')),
                    'status', CASE UPPER(COALESCE(c.status, 'TODO'))
                        WHEN 'TODO' THEN 'NEW'
                        WHEN 'BACKLOG' THEN 'NEW'
                        WHEN 'IN_PROGRESS' THEN 'ACTIVE'
                        WHEN 'IN_REVIEW' THEN 'RESOLVED'
                        WHEN 'REVIEW' THEN 'RESOLVED'
                        WHEN 'DONE' THEN 'COMPLETED'
                        ELSE UPPER(COALESCE(c.status, 'NEW'))
                    END,
                    'category', COALESCE(NULLIF(TRIM(c.category), ''), 'General'),
                    'progress_percentage', COALESCE(c.progress_percentage, 0),
                    'rank', COALESCE(c.rank, 1000.0),
                    'estimated_hours', COALESCE(c.estimated_hours, 0),
                    'story_points', COALESCE(c.story_points, 2),
                    'board_id', c.board_id,
                    'sprint_id', c.sprint_id,
                    'team_id', c.team_id,
                    'parent_id', c.parent_id,
                    'reporter_id', c.reporter_id,
                    'due_date', c.due_date,
                    'is_overdue', (c.due_date IS NOT NULL AND c.due_date < NOW() AND UPPER(c.status) NOT IN ('DONE', 'COMPLETED', 'CLOSED')),
                    'labels', COALESCE(to_jsonb(c.tags), '[]'::jsonb)
                ) ORDER BY c.rank ASC, c.item_code ASC)
                FROM public.platform_work_items c
                WHERE c.parent_id = w.id AND c.deleted_at IS NULL
            ), '[]'::jsonb),
            'created_at', w.created_at,
            'updated_at', w.updated_at
        ) AS item_obj
        FROM public.platform_work_items w
        LEFT JOIN public.platform_work_boards b ON b.id = w.board_id
        LEFT JOIN public.platform_work_teams t ON t.id = w.team_id
        LEFT JOIN public.platform_work_items pw ON pw.id = w.parent_id AND pw.deleted_at IS NULL
        LEFT JOIN public.platform_users ua ON ua.id = w.assignee_id
        LEFT JOIN public.platform_users ur ON ur.id = w.reporter_id
        WHERE w.deleted_at IS NULL
          AND LOWER(w.item_type) <> 'epic'
          AND (p_board_id IS NULL OR w.board_id = p_board_id)
          AND (
              p_epic_id IS NULL
              OR w.parent_id = p_epic_id
              OR pw.parent_id = p_epic_id
          )
          AND (
              w.parent_id IS NULL
              OR pw.id IS NULL
              OR LOWER(pw.item_type) = 'epic'
          )
          AND (v_eff_type IS NULL OR LOWER(w.item_type) = v_eff_type OR EXISTS (
              SELECT 1 FROM public.platform_work_items c2
              WHERE c2.parent_id = w.id AND c2.deleted_at IS NULL AND LOWER(c2.item_type) = v_eff_type
          ))
          AND (
              NULLIF(TRIM(p_search), '') IS NULL
              OR w.title ILIKE '%' || p_search || '%'
              OR w.item_code ILIKE '%' || p_search || '%'
          )
        ORDER BY w.rank ASC, w.updated_at DESC
        LIMIT GREATEST(COALESCE(p_page_size, 500), 1)
        OFFSET (GREATEST(COALESCE(p_page, 1), 1) - 1) * GREATEST(COALESCE(p_page_size, 500), 1)
    ) sub;

    RETURN jsonb_build_object(
        'success', TRUE,
        'kpis', v_kpis,
        'epics', v_epics,
        'selected_epic', v_selected_epic,
        'stories', v_stories,
        'items', v_stories,
        'total_items', COALESCE((v_kpis->>'total_backlog')::INT, jsonb_array_length(v_stories))
    );
END;
$function$;

GRANT EXECUTE ON FUNCTION public.fn_platform_compat_work_items(UUID, UUID, TEXT, TEXT, TEXT, TEXT, INTEGER, INTEGER) TO service_role;
GRANT EXECUTE ON FUNCTION public.fn_platform_compat_work_backlog(UUID, UUID, TEXT, TEXT, INTEGER, INTEGER) TO service_role;

-- 3. Deactivate removed work item types (IMPROVEMENT, ISSUE) in lookups
UPDATE public.lookup_values lv
SET status = 'INACTIVE', updated_at = NOW()
FROM public.lookup_keys lk
WHERE lv.lookup_key_id = lk.id
  AND lk.key_code IN ('WORK_ITEM_TYPE', 'WORK_TYPE')
  AND UPPER(lv.value_code) IN ('IMPROVEMENT', 'ISSUE');

UPDATE public.platform_lookup_values plv
SET status = 'INACTIVE', updated_at = NOW()
FROM public.platform_lookup_keys plk
WHERE plv.lookup_key_id = plk.id
  AND plk.key_code IN ('WORK_ITEM_TYPE', 'WORK_TYPE')
  AND UPPER(plv.value_code) IN ('IMPROVEMENT', 'ISSUE');

COMMIT;
