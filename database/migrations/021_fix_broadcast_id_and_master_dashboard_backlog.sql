-- Migration 021: Fix broadcast_settings.id sequence default, dashboard summary hostel guard, and backlog ROWTYPE

CREATE SEQUENCE IF NOT EXISTS public.broadcast_settings_id_seq;
ALTER TABLE public.broadcast_settings ALTER COLUMN id SET DEFAULT nextval('public.broadcast_settings_id_seq');
SELECT setval('public.broadcast_settings_id_seq', COALESCE((SELECT MAX(id) FROM public.broadcast_settings), 0) + 1, false);

CREATE OR REPLACE FUNCTION public.fn_get_institute_dashboard_summary(p_institute_id uuid DEFAULT NULL::uuid, p_days_count integer DEFAULT 7, p_user_days_count integer DEFAULT 7, p_rev_days_count integer DEFAULT 7)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
AS $function$
DECLARE
    v_now TIMESTAMPTZ := NOW();
    v_range_start TIMESTAMPTZ := v_now - make_interval(days => GREATEST(COALESCE(p_days_count, 7), 1));
    v_rev_start TIMESTAMPTZ := v_now - make_interval(days => GREATEST(COALESCE(p_rev_days_count, 7), 1));
    v_30d TIMESTAMPTZ := v_now - INTERVAL '30 days';
    v_60d TIMESTAMPTZ := v_now - INTERVAL '60 days';

    v_institute JSONB := NULL;
    v_institutes_list JSONB := '[]'::jsonb;
    v_inst_overview JSONB := jsonb_build_object('active', 0, 'inactive', 0, 'pending', 0, 'suspended', 0);

    v_total_institutions BIGINT := 0;
    v_institutions_this_week BIGINT := 0;
    v_total_users BIGINT := 0;
    v_users_this_week BIGINT := 0;
    v_total_students BIGINT := 0;
    v_students_this_week BIGINT := 0;
    v_total_staff BIGINT := 0;
    v_staff_this_week BIGINT := 0;

    v_total_revenue NUMERIC := 0;
    v_pending_collections NUMERIC := 0;
    v_refunds NUMERIC := 0;
    v_rev_last_30 NUMERIC := 0;
    v_rev_prev_30 NUMERIC := 0;

    v_pending_institutes_count BIGINT := 0;
    v_inactive_staff_count BIGINT := 0;
    v_suspended_institutes_count BIGINT := 0;
    v_last_backup_at TIMESTAMPTZ := NULL;
    v_recent_activities JSONB := '[]'::jsonb;
    v_active_sessions BIGINT := 0;
    v_db_size_bytes BIGINT := 0;

    v_att_present BIGINT := 0;
    v_att_total BIGINT := 0;

    v_total_fleet BIGINT := 0;
    v_active_fleet BIGINT := 0;
    v_total_routes BIGINT := 0;
    v_total_distance_km NUMERIC := 0;

    v_total_hostel_beds BIGINT := 0;
    v_occupied_hostel_beds BIGINT := 0;
    v_active_hostellers BIGINT := 0;
    v_hostel_out_count BIGINT := 0;
    v_hostel_overdue_curfew BIGINT := 0;
    v_hostel_complaints_count BIGINT := 0;
    v_hostel_urgent_complaints BIGINT := 0;

    v_active_job_openings BIGINT := 0;
    v_applications_count BIGINT := 0;
    v_interviews_scheduled BIGINT := 0;

    v_visitors_today BIGINT := 0;
    v_visitors_on_campus BIGINT := 0;
    v_visitors_checked_out BIGINT := 0;

    v_user_overview_chart JSONB := '[]'::jsonb;
    v_campuses_count BIGINT := 0;
    v_day_names TEXT[] := ARRAY['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    v_month_names TEXT[] := ARRAY['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    v_i INT;
    v_start_day TIMESTAMPTZ;
    v_end_day TIMESTAMPTZ;
    v_added BIGINT;
    v_active BIGINT;
    v_label TEXT;
BEGIN
    -- Institute metadata when scoped to an institute
    IF p_institute_id IS NOT NULL THEN
        SELECT COUNT(*) INTO v_campuses_count
        FROM public.campuses
        WHERE institute_id = p_institute_id;

        SELECT jsonb_build_object(
            'id', s.id,
            'name', s.name,
            'address', s.address,
            'phone', s.phone,
            'board', s.board,
            'logo_url', s.logo_url,
            'owner_name', s.owner_name,
            'owner_email', s.owner_email,
            'subscription_status', s.subscription_status,
            'subscription_tier', s.subscription_tier,
            'subscription_start_date', s.subscription_start_date,
            'subscription_end_date', s.subscription_end_date,
            'pricing_model', s.pricing_model,
            'pricing_rate', s.pricing_rate,
            'max_students', s.max_students,
            'module_toggles', COALESCE(s.module_toggles, '{}'::jsonb),
            'campuses_count', v_campuses_count,
            'created_at', s.created_at
        )
        INTO v_institute
        FROM public.institutes s
        WHERE s.id = p_institute_id
        LIMIT 1;
    END IF;

    -- 1. Institutions
    SELECT
        COUNT(*),
        COUNT(*) FILTER (WHERE created_at >= v_range_start),
        COUNT(*) FILTER (WHERE LOWER(COALESCE(subscription_status, '')) = 'new'),
        COUNT(*) FILTER (WHERE LOWER(COALESCE(subscription_status, '')) IN ('suspended', 'expired'))
    INTO v_total_institutions, v_institutions_this_week, v_pending_institutes_count, v_suspended_institutes_count
    FROM public.institutes
    WHERE (p_institute_id IS NULL OR id = p_institute_id);

    SELECT jsonb_build_object(
        'active', COUNT(*) FILTER (WHERE LOWER(COALESCE(subscription_status, '')) = 'active'),
        'inactive', COUNT(*) FILTER (WHERE LOWER(COALESCE(subscription_status, '')) NOT IN ('active', 'new', 'pending_approval', 'suspended', 'expired')),
        'pending', COUNT(*) FILTER (WHERE LOWER(COALESCE(subscription_status, '')) IN ('new', 'pending_approval')),
        'suspended', COUNT(*) FILTER (WHERE LOWER(COALESCE(subscription_status, '')) IN ('suspended', 'expired'))
    )
    INTO v_inst_overview
    FROM public.institutes
    WHERE (p_institute_id IS NULL OR id = p_institute_id);

    IF p_institute_id IS NOT NULL THEN
        SELECT COALESCE(
            jsonb_agg(jsonb_build_object('id', id::text, 'name', name)),
            '[]'::jsonb
        )
        INTO v_institutes_list
        FROM public.institutes
        WHERE id = p_institute_id;
    ELSE
        SELECT jsonb_build_array(jsonb_build_object('id', 'all', 'name', 'All Campuses (Enterprise)'))
               || COALESCE(
                   (SELECT jsonb_agg(jsonb_build_object('id', t.id::text, 'name', t.name))
                    FROM (SELECT id, name FROM public.institutes ORDER BY name LIMIT 50) t),
                   '[]'::jsonb
               )
        INTO v_institutes_list;
    END IF;

    -- 2. Users / Students / Staff
    SELECT
        COUNT(*),
        COUNT(*) FILTER (WHERE created_at >= v_range_start),
        COUNT(*) FILTER (WHERE role = 'student'),
        COUNT(*) FILTER (WHERE role = 'student' AND created_at >= v_range_start),
        COUNT(*) FILTER (WHERE role NOT IN ('student', 'parent', 'super_admin')),
        COUNT(*) FILTER (WHERE role NOT IN ('student', 'parent', 'super_admin') AND created_at >= v_range_start),
        COUNT(*) FILTER (WHERE role NOT IN ('student', 'parent', 'super_admin') AND LOWER(COALESCE(status, 'active')) = 'inactive')
    INTO
        v_total_users, v_users_this_week,
        v_total_students, v_students_this_week,
        v_total_staff, v_staff_this_week,
        v_inactive_staff_count
    FROM public.profiles
    WHERE (p_institute_id IS NULL OR institute_id = p_institute_id);

    IF v_institute IS NOT NULL THEN
        v_institute := v_institute || jsonb_build_object(
            'existing_users', v_total_users,
            'students_count', v_total_students,
            'staff_count', v_total_staff
        );
    END IF;

    -- 3. Revenue & Payments
    SELECT
        COALESCE(SUM(amount) FILTER (WHERE status = 'success' AND COALESCE(paid_at, created_at) >= v_rev_start), 0),
        COALESCE(SUM(amount) FILTER (WHERE status = 'pending' AND created_at >= v_rev_start), 0),
        COALESCE(SUM(refund_amount) FILTER (WHERE COALESCE(refund_status, 'none') <> 'none' AND created_at >= v_rev_start), 0),
        COALESCE(SUM(amount) FILTER (WHERE status = 'success' AND COALESCE(paid_at, created_at) >= v_30d), 0),
        COALESCE(SUM(amount) FILTER (WHERE status = 'success' AND COALESCE(paid_at, created_at) >= v_60d AND COALESCE(paid_at, created_at) < v_30d), 0)
    INTO v_total_revenue, v_pending_collections, v_refunds, v_rev_last_30, v_rev_prev_30
    FROM public.payments
    WHERE (p_institute_id IS NULL OR institute_id = p_institute_id);

    -- 4. User Overview Chart
    IF COALESCE(p_user_days_count, 7) <= 7 THEN
        FOR v_i IN 0..6 LOOP
            v_start_day := date_trunc('day', v_now) - make_interval(days => (6 - v_i));
            v_end_day := v_start_day + INTERVAL '1 day' - INTERVAL '1 microsecond';
            SELECT COUNT(*) INTO v_added
            FROM public.profiles
            WHERE (p_institute_id IS NULL OR institute_id = p_institute_id)
              AND created_at >= v_start_day AND created_at <= v_end_day;

            SELECT COUNT(DISTINCT uas.user_id) INTO v_active
            FROM public.user_active_sessions uas
            LEFT JOIN public.profiles p ON p.id = uas.user_id
            WHERE (p_institute_id IS NULL OR p.institute_id = p_institute_id)
              AND uas.created_at >= v_start_day AND uas.created_at <= v_end_day;

            v_label := v_day_names[EXTRACT(ISODOW FROM v_start_day)::INT];
            v_user_overview_chart := v_user_overview_chart || jsonb_build_object(
                'day', v_label, 'label', v_label, 'added', v_added, 'active', v_active
            );
        END LOOP;
    ELSIF p_user_days_count <= 31 THEN
        FOR v_i IN 0..3 LOOP
            v_start_day := v_now - make_interval(days => (28 - v_i * 7));
            v_end_day := v_now - make_interval(days => (28 - (v_i + 1) * 7));
            SELECT COUNT(*) INTO v_added
            FROM public.profiles
            WHERE (p_institute_id IS NULL OR institute_id = p_institute_id)
              AND created_at >= v_start_day AND created_at <= v_end_day;

            SELECT COUNT(DISTINCT uas.user_id) INTO v_active
            FROM public.user_active_sessions uas
            LEFT JOIN public.profiles p ON p.id = uas.user_id
            WHERE (p_institute_id IS NULL OR p.institute_id = p_institute_id)
              AND uas.created_at >= v_start_day AND uas.created_at <= v_end_day;

            v_label := 'Wk ' || (v_i + 1)::TEXT;
            v_user_overview_chart := v_user_overview_chart || jsonb_build_object(
                'day', v_label, 'label', v_label, 'added', v_added, 'active', v_active
            );
        END LOOP;
    ELSE
        FOR v_i IN 0..11 LOOP
            v_start_day := date_trunc('month', v_now) - make_interval(months => (11 - v_i));
            v_end_day := v_start_day + INTERVAL '1 month' - INTERVAL '1 microsecond';
            SELECT COUNT(*) INTO v_added
            FROM public.profiles
            WHERE (p_institute_id IS NULL OR institute_id = p_institute_id)
              AND created_at >= v_start_day AND created_at <= v_end_day;

            SELECT COUNT(DISTINCT uas.user_id) INTO v_active
            FROM public.user_active_sessions uas
            LEFT JOIN public.profiles p ON p.id = uas.user_id
            WHERE (p_institute_id IS NULL OR p.institute_id = p_institute_id)
              AND uas.created_at >= v_start_day AND uas.created_at <= v_end_day;

            v_label := v_month_names[EXTRACT(MONTH FROM v_start_day)::INT];
            v_user_overview_chart := v_user_overview_chart || jsonb_build_object(
                'day', v_label, 'label', v_label, 'added', v_added, 'active', v_active
            );
        END LOOP;
    END IF;

    -- 5. Recent Audit Activities & Backup Timestamp
    SELECT created_at INTO v_last_backup_at
    FROM public.audit_logs
    WHERE (p_institute_id IS NULL OR institute_id = p_institute_id)
      AND (module ILIKE '%backup%' OR action ILIKE '%backup%' OR event_type ILIKE '%backup%')
    ORDER BY created_at DESC
    LIMIT 1;

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'status', status,
        'event_type', event_type,
        'created_at', created_at,
        'user_email', user_email,
        'action', action,
        'resource', resource,
        'module', module
    )), '[]'::jsonb)
    INTO v_recent_activities
    FROM (
        SELECT status, event_type, created_at, user_email, action, resource, module
        FROM public.audit_logs
        WHERE (p_institute_id IS NULL OR institute_id = p_institute_id)
        ORDER BY created_at DESC
        LIMIT 6
    ) a;

    -- 6. Active sessions & DB size
    IF p_institute_id IS NOT NULL THEN
        SELECT COUNT(*) INTO v_active_sessions
        FROM public.user_active_sessions uas
        JOIN public.profiles p ON p.id = uas.user_id
        WHERE p.institute_id = p_institute_id AND uas.expires_at > v_now;
    ELSE
        SELECT COUNT(*) INTO v_active_sessions FROM auth.sessions;
    END IF;
    SELECT pg_database_size(current_database()) INTO v_db_size_bytes;

    -- 7. Attendance
    SELECT
        COALESCE(COUNT(*) FILTER (WHERE status = 'present'), 0),
        COALESCE(COUNT(*), 0)
    INTO v_att_present, v_att_total
    FROM public.attendance_daily_records
    WHERE (p_institute_id IS NULL OR institute_id = p_institute_id)
      AND attendance_date = CURRENT_DATE;

    -- 8. Transport & Fleet
    SELECT COUNT(*), COUNT(*) FILTER (WHERE status = 'active')
    INTO v_total_fleet, v_active_fleet
    FROM public.vehicles
    WHERE (p_institute_id IS NULL OR institute_id = p_institute_id);

    SELECT COUNT(*), COALESCE(SUM(distance_km), 0)
    INTO v_total_routes, v_total_distance_km
    FROM public.transport_routes
    WHERE (p_institute_id IS NULL OR institute_id = p_institute_id);

    -- 9. Hostel (only if academic hostel tables exist)
    IF to_regclass('public.hostel_beds') IS NOT NULL THEN
    SELECT COUNT(*), COUNT(*) FILTER (WHERE status = 'occupied')
    INTO v_total_hostel_beds, v_occupied_hostel_beds
    FROM public.hostel_beds
    WHERE (p_institute_id IS NULL OR institute_id = p_institute_id);

    SELECT COUNT(*)
    INTO v_active_hostellers
    FROM public.hostel_allocations
    WHERE (p_institute_id IS NULL OR institute_id = p_institute_id)
      AND allocation_status IN ('allocated', 'active');

    SELECT
        COUNT(*) FILTER (WHERE used_exit_at IS NOT NULL AND used_return_at IS NULL),
        COUNT(*) FILTER (WHERE used_exit_at IS NOT NULL AND used_return_at IS NULL AND valid_until < v_now)
    INTO v_hostel_out_count, v_hostel_overdue_curfew
    FROM public.hostel_gate_passes
    WHERE (p_institute_id IS NULL OR institute_id = p_institute_id);

    SELECT
        COUNT(*) FILTER (WHERE status NOT IN ('resolved', 'closed', 'canceled')),
        COUNT(*) FILTER (WHERE status NOT IN ('resolved', 'closed', 'canceled') AND priority IN ('Urgent', 'High'))
    INTO v_hostel_complaints_count, v_hostel_urgent_complaints
    FROM public.hostel_complaints
    WHERE (p_institute_id IS NULL OR institute_id = p_institute_id);

    END IF;

    -- 10. Recruitment
    SELECT COUNT(*) INTO v_active_job_openings
    FROM public.recruitment_jobs
    WHERE (p_institute_id IS NULL OR institute_id = p_institute_id)
      AND is_deleted = FALSE
      AND (p_institute_id IS NULL OR publishing_status = 'published');

    SELECT COUNT(*) INTO v_applications_count
    FROM public.recruitment_applications
    WHERE (p_institute_id IS NULL OR institute_id = p_institute_id)
      AND is_deleted = FALSE;

    SELECT COUNT(*) INTO v_interviews_scheduled
    FROM public.recruitment_interviews
    WHERE (p_institute_id IS NULL OR institute_id = p_institute_id)
      AND status = 'Scheduled';

    -- 11. Visitors
    SELECT
        COUNT(*),
        COUNT(*) FILTER (WHERE check_in_at IS NOT NULL AND actual_check_out_at IS NULL),
        COUNT(*) FILTER (WHERE actual_check_out_at IS NOT NULL)
    INTO v_visitors_today, v_visitors_on_campus, v_visitors_checked_out
    FROM public.visitor_visits
    WHERE (p_institute_id IS NULL OR institute_id = p_institute_id);

    RETURN jsonb_build_object(
        'institute', v_institute,
        'institutes_list', v_institutes_list,
        'total_institutions', v_total_institutions,
        'institutions_this_week', v_institutions_this_week,
        'institutions_overview', v_inst_overview,
        'total_users', v_total_users,
        'users_this_week', v_users_this_week,
        'total_students', v_total_students,
        'students_this_week', v_students_this_week,
        'total_staff', v_total_staff,
        'staff_this_week', v_staff_this_week,
        'total_revenue', v_total_revenue,
        'pending_collections', v_pending_collections,
        'refunds', v_refunds,
        'rev_last_30', v_rev_last_30,
        'rev_prev_30', v_rev_prev_30,
        'user_overview_chart', v_user_overview_chart,
        'pending_institutes_count', v_pending_institutes_count,
        'inactive_staff_count', v_inactive_staff_count,
        'suspended_institutes_count', v_suspended_institutes_count,
        'last_backup_at', v_last_backup_at,
        'recent_activities', v_recent_activities,
        'active_sessions', v_active_sessions,
        'db_size_bytes', v_db_size_bytes,
        'att_present', v_att_present,
        'att_total', v_att_total,
        'total_fleet', v_total_fleet,
        'active_fleet', v_active_fleet,
        'total_routes', v_total_routes,
        'total_distance_km', v_total_distance_km,
        'total_hostel_beds', v_total_hostel_beds,
        'occupied_hostel_beds', v_occupied_hostel_beds,
        'active_hostellers', v_active_hostellers,
        'hostel_out_count', v_hostel_out_count,
        'hostel_overdue_curfew', v_hostel_overdue_curfew,
        'hostel_complaints_count', v_hostel_complaints_count,
        'hostel_urgent_complaints', v_hostel_urgent_complaints,
        'active_job_openings', v_active_job_openings,
        'applications_count', v_applications_count,
        'interviews_scheduled', v_interviews_scheduled,
        'visitors_today', v_visitors_today,
        'visitors_on_campus', v_visitors_on_campus,
        'visitors_checked_out', v_visitors_checked_out
    );
END;
$function$;

CREATE OR REPLACE FUNCTION public.sp_get_backlog_tree(p_institute_id uuid, p_board_id uuid DEFAULT NULL::uuid, p_epic_id uuid DEFAULT NULL::uuid, p_search text DEFAULT NULL::text, p_type text DEFAULT 'All'::text, p_assignee_id uuid DEFAULT NULL::uuid, p_page integer DEFAULT 1, p_page_size integer DEFAULT 10, p_user_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_board_id UUID := p_board_id;
    v_epic_id UUID := p_epic_id;
    v_selected_epic_row public.work_items%ROWTYPE;
    v_epics JSONB := '[]'::jsonb;
    v_stories JSONB := '[]'::jsonb;
    v_total_items INT := 0;
    v_kpis JSONB;
    v_is_restricted BOOLEAN := public.fn_is_work_restricted_user(p_institute_id, p_user_id);
BEGIN
    IF v_is_restricted THEN
        -- Restricted users (students/parents) only see backlog tree nodes they have explicit access to.
        RETURN jsonb_build_object(
            'success', TRUE,
            'epics', COALESCE((
                SELECT jsonb_agg(jsonb_build_object(
                    'id', e.id, 'item_number', e.item_number, 'title', e.title,
                    'status', e.status, 'priority', e.priority
                ))
                FROM public.work_items e
                WHERE e.institute_id = p_institute_id AND e.work_type = 'EPIC' AND e.is_archived = FALSE AND e.deleted_at IS NULL
                  AND e.id IN (SELECT acc.work_item_id FROM public.fn_user_accessible_work_item_ids(p_institute_id, p_user_id) acc)
            ), '[]'::jsonb),
            'selected_epic', NULL,
            'stories', '[]'::jsonb,
            'kpis', jsonb_build_object(
                'total_epics', (SELECT COUNT(*) FROM public.work_items e WHERE e.work_type = 'EPIC' AND e.id IN (SELECT acc.work_item_id FROM public.fn_user_accessible_work_item_ids(p_institute_id, p_user_id) acc)),
                'total_stories', (SELECT COUNT(*) FROM public.work_items s WHERE s.work_type = 'STORY' AND s.id IN (SELECT acc.work_item_id FROM public.fn_user_accessible_work_item_ids(p_institute_id, p_user_id) acc)),
                'total_tasks', (SELECT COUNT(*) FROM public.work_items t WHERE t.work_type NOT IN ('EPIC', 'STORY') AND t.id IN (SELECT acc.work_item_id FROM public.fn_user_accessible_work_item_ids(p_institute_id, p_user_id) acc)),
                'total_items', (SELECT COUNT(*) FROM public.fn_user_accessible_work_item_ids(p_institute_id, p_user_id))
            ),
            'total_items', (SELECT COUNT(*) FROM public.fn_user_accessible_work_item_ids(p_institute_id, p_user_id))
        );
    END IF;

    -- If board_id specified, ensure selected epic belongs to or has items on this board
    IF v_epic_id IS NOT NULL AND v_board_id IS NOT NULL THEN
        IF NOT EXISTS (
            SELECT 1 FROM public.work_items e
            WHERE e.id = v_epic_id AND e.institute_id = p_institute_id AND e.work_type = 'EPIC' AND e.is_archived = FALSE
              AND (e.board_id = v_board_id OR EXISTS (
                  SELECT 1 FROM public.work_items s
                  WHERE s.parent_id = e.id AND s.is_archived = FALSE
                    AND (s.board_id = v_board_id OR EXISTS (
                        SELECT 1 FROM public.work_items tk
                        WHERE tk.parent_id = s.id AND tk.board_id = v_board_id AND tk.is_archived = FALSE
                    ))
              ))
        ) THEN
            v_epic_id := NULL;
        END IF;
    END IF;

    -- Pick first Epic if none selected or invalid for board
    IF v_epic_id IS NULL THEN
        SELECT id INTO v_epic_id FROM public.work_items e
        WHERE e.institute_id = p_institute_id AND e.work_type = 'EPIC' AND e.is_archived = FALSE
          AND (v_board_id IS NULL OR e.board_id = v_board_id OR EXISTS (
              SELECT 1 FROM public.work_items s
              WHERE s.parent_id = e.id AND s.is_archived = FALSE
                AND (s.board_id = v_board_id OR EXISTS (
                    SELECT 1 FROM public.work_items tk
                    WHERE tk.parent_id = s.id AND tk.board_id = v_board_id AND tk.is_archived = FALSE
                ))
          ))
        ORDER BY e.rank ASC, e.item_number ASC LIMIT 1;
    END IF;

    -- Selected Epic details
    IF v_epic_id IS NOT NULL THEN
        SELECT * INTO v_selected_epic_row FROM public.work_items WHERE id = v_epic_id;
    END IF;

    -- Epics list with dynamic count of stories + child tasks matching this board
    SELECT COALESCE(jsonb_agg(epic_item), '[]'::jsonb)
    INTO v_epics
    FROM (
        SELECT
            e.id,
            e.item_number,
            e.title,
            e.description,
            e.category,
            e.priority,
            e.status,
            COALESCE(e.rank, 10.0) AS rank,
            COALESCE(
                (
                    SELECT COUNT(DISTINCT s.id) + COUNT(DISTINCT tk.id)
                    FROM public.work_items s
                    LEFT JOIN public.work_items tk ON tk.parent_id = s.id AND tk.is_archived = FALSE AND (v_board_id IS NULL OR tk.board_id = v_board_id OR s.board_id = v_board_id)
                    WHERE s.parent_id = e.id AND s.work_type = 'STORY' AND s.is_archived = FALSE
                      AND (v_board_id IS NULL OR s.board_id = v_board_id OR EXISTS (SELECT 1 FROM public.work_items tk2 WHERE tk2.parent_id = s.id AND tk2.board_id = v_board_id AND tk2.is_archived = FALSE))
                ),
                0
            ) AS items_count
        FROM public.work_items e
        WHERE e.institute_id = p_institute_id
          AND e.work_type = 'EPIC'
          AND e.is_archived = FALSE
          AND (v_board_id IS NULL OR e.board_id = v_board_id OR EXISTS (
              SELECT 1 FROM public.work_items s
              WHERE s.parent_id = e.id AND s.is_archived = FALSE
                AND (s.board_id = v_board_id OR EXISTS (
                    SELECT 1 FROM public.work_items tk
                    WHERE tk.parent_id = s.id AND tk.board_id = v_board_id AND tk.is_archived = FALSE
                ))
          ))
        ORDER BY e.rank ASC, e.item_number ASC
    ) epic_item;

    -- Calculate total items under this selected epic on this board
    IF v_epic_id IS NOT NULL THEN
        SELECT COALESCE(
            (
                SELECT COUNT(DISTINCT s.id) + COUNT(DISTINCT tk.id)
                FROM public.work_items s
                LEFT JOIN public.work_items tk ON tk.parent_id = s.id AND tk.is_archived = FALSE AND (v_board_id IS NULL OR tk.board_id = v_board_id OR s.board_id = v_board_id)
                WHERE s.parent_id = v_epic_id AND s.work_type = 'STORY' AND s.is_archived = FALSE
                  AND (v_board_id IS NULL OR s.board_id = v_board_id OR EXISTS (SELECT 1 FROM public.work_items tk2 WHERE tk2.parent_id = s.id AND tk2.board_id = v_board_id AND tk2.is_archived = FALSE))
                  AND (p_search IS NULL OR p_search = '' OR s.title ILIKE '%' || p_search || '%' OR s.item_number ILIKE '%' || p_search || '%')
            ),
            0
        ) INTO v_total_items;
    ELSE
        v_total_items := 0;
    END IF;

    -- Stories and their children under the selected Epic on this board
    IF v_epic_id IS NOT NULL THEN
        SELECT COALESCE(jsonb_agg(story_item), '[]'::jsonb)
        INTO v_stories
        FROM (
            SELECT
                s.id,
                s.item_number,
                s.title,
                s.description,
                s.work_type,
                s.priority,
                s.status,
                s.category,
                s.board_id,
                COALESCE(sb.name, 'Institute Work Board') AS board_name,
                s.team_id,
                COALESCE(s.team_name, st.name, 'Digital Campus Team') AS team_name,
                s.class_id,
                s_ac.name AS class_name,
                s.section_id,
                s_sec.name AS section_name,
                COALESCE(s.estimated_hours, 40.0) AS estimate_hours,
                COALESCE(s.story_points, 13.0) AS story_points,
                s.due_date,
                to_char(s.due_date, 'Mon DD, YYYY') AS due_date_str,
                COALESCE(s.rank, 100.0) AS rank,
                COALESCE(
                    (
                        SELECT jsonb_agg(
                            jsonb_build_object(
                                'user_id', p.id,
                                'full_name', p.full_name,
                                'avatar_url', p.avatar_url,
                                'role', p.role,
                                'department', p.department,
                                'class_name', COALESCE(ac.name, p.class),
                                'section_name', sec.name,
                                'roll_number', COALESCE(sca.roll_number::VARCHAR, p.roll_number::TEXT, '')::VARCHAR
                            )
                        )
                        FROM public.work_item_assignees a
                        JOIN public.profiles p ON p.id = a.user_id
                        LEFT JOIN LATERAL (
                            SELECT sca_in.class_id, sca_in.section_id, sca_in.roll_number
                            FROM public.student_class_assignments sca_in
                            WHERE sca_in.student_id = p.id AND (sca_in.status = 'ACTIVE' OR sca_in.status IS NULL)
                            ORDER BY sca_in.assigned_at DESC NULLS LAST
                            LIMIT 1
                        ) sca ON TRUE
                        LEFT JOIN public.academic_classes ac ON ac.id = sca.class_id
                        LEFT JOIN public.academic_sections sec ON sec.id = sca.section_id
                        WHERE a.work_item_id = s.id
                    ),
                    '[]'::jsonb
                ) AS assignees,
                COALESCE(
                    (
                        SELECT jsonb_agg(
                            jsonb_build_object(
                                'id', tk.id,
                                'item_number', tk.item_number,
                                'title', tk.title,
                                'work_type', tk.work_type,
                                'priority', tk.priority,
                                'status', tk.status,
                                'board_id', tk.board_id,
                                'board_name', COALESCE(tkb.name, 'Institute Work Board'),
                                'team_id', tk.team_id,
                                'team_name', COALESCE(tk.team_name, tkt.name, 'Digital Campus Team'),
                                'class_id', tk.class_id,
                                'class_name', tk_ac.name,
                                'section_id', tk.section_id,
                                'section_name', tk_sec.name,
                                'estimate_hours', COALESCE(tk.estimated_hours, 8.0),
                                'rank', tk.rank,
                                'assignees', COALESCE(
                                    (
                                        SELECT jsonb_agg(
                                            jsonb_build_object(
                                                'user_id', tp.id,
                                                'full_name', tp.full_name,
                                                'avatar_url', tp.avatar_url,
                                                'role', tp.role,
                                                'department', tp.department,
                                                'class_name', COALESCE(tac.name, tp.class),
                                                'section_name', tsec.name,
                                                'roll_number', COALESCE(tsca.roll_number::VARCHAR, tp.roll_number::TEXT, '')::VARCHAR
                                            )
                                        )
                                        FROM public.work_item_assignees ta
                                        JOIN public.profiles tp ON tp.id = ta.user_id
                                        LEFT JOIN LATERAL (
                                            SELECT tsca_in.class_id, tsca_in.section_id, tsca_in.roll_number
                                            FROM public.student_class_assignments tsca_in
                                            WHERE tsca_in.student_id = tp.id AND (tsca_in.status = 'ACTIVE' OR tsca_in.status IS NULL)
                                            ORDER BY tsca_in.assigned_at DESC NULLS LAST
                                            LIMIT 1
                                        ) tsca ON TRUE
                                        LEFT JOIN public.academic_classes tac ON tac.id = tsca.class_id
                                        LEFT JOIN public.academic_sections tsec ON tsec.id = tsca.section_id
                                        WHERE ta.work_item_id = tk.id
                                    ),
                                    '[]'::jsonb
                                )
                            )
                            ORDER BY tk.rank ASC, tk.item_number ASC
                        )
                        FROM public.work_items tk
                        LEFT JOIN public.work_boards tkb ON tkb.id = tk.board_id
                        LEFT JOIN public.work_teams tkt ON tkt.id = tk.team_id
                        LEFT JOIN public.academic_classes tk_ac ON tk_ac.id = tk.class_id
                        LEFT JOIN public.academic_sections tk_sec ON tk_sec.id = tk.section_id
                        WHERE tk.parent_id = s.id AND tk.is_archived = FALSE
                          AND (v_board_id IS NULL OR tk.board_id = v_board_id OR s.board_id = v_board_id)
                    ),
                    '[]'::jsonb
                ) AS children
            FROM public.work_items s
            LEFT JOIN public.work_boards sb ON sb.id = s.board_id
            LEFT JOIN public.work_teams st ON st.id = s.team_id
            LEFT JOIN public.academic_classes s_ac ON s_ac.id = s.class_id
            LEFT JOIN public.academic_sections s_sec ON s_sec.id = s.section_id
            WHERE s.institute_id = p_institute_id
              AND s.work_type = 'STORY'
              AND s.parent_id = v_epic_id
              AND s.is_archived = FALSE
              AND (v_board_id IS NULL OR s.board_id = v_board_id OR EXISTS (SELECT 1 FROM public.work_items tk WHERE tk.parent_id = s.id AND tk.board_id = v_board_id AND tk.is_archived = FALSE))
              AND (
                p_search IS NULL OR p_search = '' OR
                s.title ILIKE '%' || p_search || '%' OR
                s.item_number ILIKE '%' || p_search || '%' OR
                s.description ILIKE '%' || p_search || '%'
              )
              AND (
                p_assignee_id IS NULL OR EXISTS (
                    SELECT 1 FROM public.work_item_assignees sa WHERE sa.work_item_id = s.id AND sa.user_id = p_assignee_id
                )
              )
            ORDER BY s.rank ASC, s.item_number ASC
            LIMIT p_page_size
            OFFSET ((p_page - 1) * p_page_size)
        ) story_item;
    ELSE
        v_stories := '[]'::jsonb;
    END IF;

    -- Dynamic Mockup-Aligned Backlog KPIs from live DB
    SELECT jsonb_build_object(
        'total_backlog', (
            SELECT COUNT(*) FROM public.work_items
            WHERE institute_id = p_institute_id AND is_archived = FALSE
              AND (v_board_id IS NULL OR board_id = v_board_id)
        ),
        'epics', (
            SELECT COUNT(*) FROM public.work_items e
            WHERE e.institute_id = p_institute_id AND e.work_type = 'EPIC' AND e.is_archived = FALSE
              AND (v_board_id IS NULL OR e.board_id = v_board_id OR EXISTS (
                  SELECT 1 FROM public.work_items s
                  WHERE s.parent_id = e.id AND s.is_archived = FALSE
                    AND (s.board_id = v_board_id OR EXISTS (
                        SELECT 1 FROM public.work_items tk
                        WHERE tk.parent_id = s.id AND tk.board_id = v_board_id AND tk.is_archived = FALSE
                    ))
              ))
        ),
        'stories', (
            SELECT COUNT(*) FROM public.work_items
            WHERE institute_id = p_institute_id AND work_type = 'STORY' AND is_archived = FALSE
              AND (v_board_id IS NULL OR board_id = v_board_id)
        ),
        'tasks', (
            SELECT COUNT(*) FROM public.work_items
            WHERE institute_id = p_institute_id AND work_type = 'TASK' AND is_archived = FALSE
              AND (v_board_id IS NULL OR board_id = v_board_id)
        ),
        'bugs', (
            SELECT COUNT(*) FROM public.work_items
            WHERE institute_id = p_institute_id AND work_type = 'BUG' AND is_archived = FALSE
              AND (v_board_id IS NULL OR board_id = v_board_id)
        ),
        'issues', (
            SELECT COUNT(*) FROM public.work_items
            WHERE institute_id = p_institute_id AND work_type = 'ISSUE' AND is_archived = FALSE
              AND (v_board_id IS NULL OR board_id = v_board_id)
        )
    ) INTO v_kpis;

    RETURN jsonb_build_object(
        'kpis', v_kpis,
        'epics', v_epics,
        'selected_epic', CASE WHEN v_selected_epic_row.id IS NOT NULL THEN
            jsonb_build_object(
                'id', v_selected_epic_row.id,
                'item_number', v_selected_epic_row.item_number,
                'title', v_selected_epic_row.title,
                'description', v_selected_epic_row.description,
                'category', v_selected_epic_row.category,
                'priority', v_selected_epic_row.priority,
                'status', v_selected_epic_row.status,
                'total_items', v_total_items
            )
        ELSE NULL END,
        'stories', v_stories,
        'page', p_page,
        'page_size', p_page_size
    );
END;
$function$;
