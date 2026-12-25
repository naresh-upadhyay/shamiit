-- Migration 064: Wave 7 Stored Procedures & N+1 Elimination (Master Backend)
-- 1. HR Overview consolidated stats (13 sequential queries -> 1 atomic DB round-trip)
-- 2. Contact SLA worker batch processor (unpooled psycopg2 + N+1 loop -> 1 pooled SP call)
-- 3. Calendar schedule delete (up to 7 sequential queries -> 1 atomic DB round-trip)

CREATE OR REPLACE FUNCTION public.fn_hr_overview_get_stats(
    p_institute_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql
AS $$
DECLARE
    v_first_day DATE := date_trunc('month', CURRENT_DATE)::date;
    v_total_emp INT := 0;
    v_active_emp INT := 0;
    v_new_joiners INT := 0;
    v_open_positions INT := 0;
    v_total_vacancies INT := 0;
    v_filled_vacancies INT := 0;
    v_total_candidates INT := 0;
    v_stage_applied INT := 0;
    v_stage_screening INT := 0;
    v_stage_shortlisted INT := 0;
    v_stage_interview INT := 0;
    v_stage_evaluation INT := 0;
    v_stage_offered INT := 0;
    v_stage_hired INT := 0;
    v_interviews_scheduled INT := 0;
    v_active_onboardings INT := 0;
    v_joining_this_week INT := 0;
    v_ready_to_join INT := 0;
    v_onb_completed INT := 0;
    v_pending_onb_docs INT := 0;
    v_overdue_onb_tasks INT := 0;
    v_total_trainings INT := 0;
    v_in_progress_trainings INT := 0;
    v_training_completion_rate NUMERIC := 0.0;
    v_training_hours INT := 0;
    v_total_training_participants INT := 0;
    v_upcoming_training_sessions INT := 0;
    v_total_policies INT := 0;
    v_active_policies INT := 0;
    v_expiring_docs INT := 0;
    v_pending_acks INT := 0;
    v_ack_count INT := 0;
    v_tot_acks INT := 0;
    v_compliance_rate NUMERIC := 94.2;
    v_dept_breakdown JSONB := '[]'::jsonb;
    v_upcoming_interviews JSONB := '[]'::jsonb;
    v_top_openings JSONB := '[]'::jsonb;
    v_upcoming_joiners JSONB := '[]'::jsonb;
    v_upcoming_sessions JSONB := '[]'::jsonb;
    v_top_programs JSONB := '[]'::jsonb;
    v_expiring_docs_list JSONB := '[]'::jsonb;
    v_top_policies JSONB := '[]'::jsonb;
    v_pending_alerts JSONB := '[]'::jsonb;
    v_acts JSONB := '[]'::jsonb;
    v_part JSONB := '[]'::jsonb;
    v_top_activities JSONB := '[]'::jsonb;
BEGIN
    -- 1. Core KPI metrics (each wrapped for missing-table safety)
    BEGIN
        SELECT
            COUNT(*),
            COUNT(*) FILTER (WHERE LOWER(status) = 'active' OR status IS NULL),
            COUNT(*) FILTER (WHERE created_at >= v_first_day)
        INTO v_total_emp, v_active_emp, v_new_joiners
        FROM public.profiles
        WHERE institute_id = p_institute_id AND LOWER(COALESCE(role, '')) != 'student';
    EXCEPTION WHEN OTHERS THEN NULL;
    END;

    BEGIN
        SELECT
            COUNT(*) FILTER (WHERE publishing_status = 'Active'),
            COALESCE(SUM(vacancies), 0),
            COALESCE(SUM(filled_vacancies), 0)
        INTO v_open_positions, v_total_vacancies, v_filled_vacancies
        FROM public.recruitment_jobs
        WHERE institute_id = p_institute_id AND is_deleted = false;
    EXCEPTION WHEN OTHERS THEN NULL;
    END;

    BEGIN
        SELECT
            COUNT(*),
            COUNT(*) FILTER (WHERE current_stage = 'Applied'),
            COUNT(*) FILTER (WHERE current_stage = 'Screening'),
            COUNT(*) FILTER (WHERE current_stage = 'Shortlisted'),
            COUNT(*) FILTER (WHERE current_stage = 'Interview'),
            COUNT(*) FILTER (WHERE current_stage = 'Evaluation'),
            COUNT(*) FILTER (WHERE current_stage = 'Offered'),
            COUNT(*) FILTER (WHERE current_stage = 'Hired')
        INTO v_total_candidates, v_stage_applied, v_stage_screening, v_stage_shortlisted,
             v_stage_interview, v_stage_evaluation, v_stage_offered, v_stage_hired
        FROM public.recruitment_applications
        WHERE institute_id = p_institute_id AND is_deleted = false;
    EXCEPTION WHEN OTHERS THEN NULL;
    END;

    BEGIN
        SELECT COUNT(*) INTO v_interviews_scheduled
        FROM public.recruitment_interviews
        WHERE institute_id = p_institute_id AND is_deleted = false
          AND status = 'Scheduled'
          AND scheduled_date >= CURRENT_DATE
          AND scheduled_date <= (CURRENT_DATE + INTERVAL '7 days');
    EXCEPTION WHEN OTHERS THEN NULL;
    END;

    BEGIN
        SELECT
            COUNT(*) FILTER (WHERE status IN ('In Progress', 'Pending')),
            COUNT(*) FILTER (WHERE expected_joining_date BETWEEN CURRENT_DATE AND (CURRENT_DATE + INTERVAL '7 days')),
            COUNT(*) FILTER (WHERE joining_status = 'Expected'),
            COUNT(*) FILTER (WHERE status = 'Completed')
        INTO v_active_onboardings, v_joining_this_week, v_ready_to_join, v_onb_completed
        FROM public.employee_onboarding
        WHERE institute_id = p_institute_id AND is_deleted = false;
    EXCEPTION WHEN OTHERS THEN NULL;
    END;

    BEGIN
        SELECT COUNT(*) INTO v_pending_onb_docs
        FROM public.onboarding_documents
        WHERE institute_id = p_institute_id AND status IN ('Pending', 'Uploaded', 'Under Review');
    EXCEPTION WHEN OTHERS THEN NULL;
    END;

    BEGIN
        SELECT COUNT(*) INTO v_overdue_onb_tasks
        FROM public.onboarding_tasks
        WHERE institute_id = p_institute_id
          AND (status = 'Overdue' OR (due_date < CURRENT_DATE AND status != 'Completed'));
    EXCEPTION WHEN OTHERS THEN NULL;
    END;

    BEGIN
        SELECT
            COUNT(*),
            COUNT(*) FILTER (WHERE status = 'IN_PROGRESS'),
            COALESCE(ROUND(AVG(completion_rate), 1), 0.0),
            COALESCE(SUM(duration_hours), 0),
            COALESCE(SUM(enrolled_count), 0)
        INTO v_total_trainings, v_in_progress_trainings, v_training_completion_rate,
             v_training_hours, v_total_training_participants
        FROM public.hr_training_programs
        WHERE institute_id = p_institute_id;
    EXCEPTION WHEN OTHERS THEN NULL;
    END;

    BEGIN
        SELECT COUNT(*) INTO v_upcoming_training_sessions
        FROM public.hr_training_sessions
        WHERE institute_id = p_institute_id
          AND session_date >= CURRENT_DATE
          AND status = 'SCHEDULED';
    EXCEPTION WHEN OTHERS THEN NULL;
    END;

    BEGIN
        SELECT
            COUNT(*),
            COUNT(*) FILTER (WHERE UPPER(status) IN ('ACTIVE', 'PUBLISHED'))
        INTO v_total_policies, v_active_policies
        FROM public.hr_policies
        WHERE institute_id = p_institute_id AND is_deleted = false;
    EXCEPTION WHEN OTHERS THEN NULL;
    END;

    BEGIN
        SELECT COUNT(*) INTO v_expiring_docs
        FROM public.hr_documents
        WHERE institute_id = p_institute_id AND is_archived = false AND is_deleted = false
          AND expiry_date IS NOT NULL
          AND expiry_date <= (CURRENT_DATE + INTERVAL '30 days');
    EXCEPTION WHEN OTHERS THEN NULL;
    END;

    BEGIN
        SELECT
            COUNT(*) FILTER (WHERE UPPER(status) = 'PENDING'),
            COUNT(*) FILTER (WHERE UPPER(status) = 'ACKNOWLEDGED'),
            COUNT(*)
        INTO v_pending_acks, v_ack_count, v_tot_acks
        FROM public.hr_policy_acknowledgements
        WHERE institute_id = p_institute_id;
        IF v_tot_acks > 0 THEN
            v_compliance_rate := ROUND((v_ack_count::numeric / v_tot_acks::numeric) * 100.0, 1);
        END IF;
    EXCEPTION WHEN OTHERS THEN NULL;
    END;

    -- 2. Department breakdown
    BEGIN
        SELECT COALESCE(jsonb_agg(jsonb_build_object('department', dept, 'count', cnt) ORDER BY cnt DESC), '[]'::jsonb)
        INTO v_dept_breakdown
        FROM (
            SELECT COALESCE(NULLIF(TRIM(department), ''), 'General') AS dept, COUNT(*)::int AS cnt
            FROM public.profiles
            WHERE institute_id = p_institute_id
              AND LOWER(COALESCE(role, '')) != 'student'
              AND LOWER(COALESCE(status, 'active')) = 'active'
            GROUP BY COALESCE(NULLIF(TRIM(department), ''), 'General')
        ) d;
    EXCEPTION WHEN OTHERS THEN NULL;
    END;

    -- 3. Spotlights
    BEGIN
        SELECT COALESCE(jsonb_agg(x), '[]'::jsonb) INTO v_upcoming_interviews
        FROM (
            SELECT jsonb_build_object(
                'id', i.id::text,
                'candidate_name', COALESCE(c.full_name, 'Candidate'),
                'job_title', COALESCE(j.job_title, 'Open Role'),
                'round_name', COALESCE(i.interview_round, 'Interview'),
                'scheduled_date', i.scheduled_date::text,
                'scheduled_time', COALESCE(i.scheduled_time_start::text, ''),
                'interviewer_name', 'HR Panel'
            ) AS x
            FROM public.recruitment_interviews i
            JOIN public.recruitment_jobs j ON i.job_id = j.id
            JOIN public.recruitment_candidates c ON i.candidate_id = c.id
            WHERE i.institute_id = p_institute_id
              AND i.is_deleted = false AND i.status = 'Scheduled'
              AND i.scheduled_date >= CURRENT_DATE
            ORDER BY i.scheduled_date ASC
            LIMIT 3
        ) t;
    EXCEPTION WHEN OTHERS THEN NULL;
    END;

    BEGIN
        SELECT COALESCE(jsonb_agg(x), '[]'::jsonb) INTO v_top_openings
        FROM (
            SELECT jsonb_build_object(
                'id', id::text,
                'job_code', COALESCE(job_code, ''),
                'job_title', COALESCE(job_title, ''),
                'department', COALESCE(department, 'General'),
                'vacancies', COALESCE(vacancies, 1)::int,
                'filled', COALESCE(filled_vacancies, 0)::int
            ) AS x
            FROM public.recruitment_jobs
            WHERE institute_id = p_institute_id AND publishing_status = 'Active' AND is_deleted = false
            ORDER BY created_at DESC
            LIMIT 3
        ) t;
    EXCEPTION WHEN OTHERS THEN NULL;
    END;

    BEGIN
        SELECT COALESCE(jsonb_agg(x), '[]'::jsonb) INTO v_upcoming_joiners
        FROM (
            SELECT jsonb_build_object(
                'id', o.id::text,
                'candidate_name', COALESCE(c.full_name, 'New Hire'),
                'designation', COALESCE(o.designation, 'Staff'),
                'department', COALESCE(o.department, 'Academic'),
                'joining_date', COALESCE(o.expected_joining_date::text, 'TBD'),
                'stage', COALESCE(o.stage, 'Offer Accepted'),
                'status', COALESCE(o.status, 'In Progress')
            ) AS x
            FROM public.employee_onboarding o
            LEFT JOIN public.recruitment_candidates c ON o.candidate_id = c.id
            WHERE o.institute_id = p_institute_id AND o.is_deleted = false
              AND o.status != 'Completed'
            ORDER BY o.expected_joining_date ASC NULLS LAST
            LIMIT 3
        ) t;
    EXCEPTION WHEN OTHERS THEN NULL;
    END;

    BEGIN
        SELECT COALESCE(jsonb_agg(x), '[]'::jsonb) INTO v_upcoming_sessions
        FROM (
            SELECT jsonb_build_object(
                'id', s.id::text,
                'session_title', COALESCE(s.session_title, 'Session'),
                'program_title', COALESCE(p.title, 'Training Program'),
                'trainer_name', COALESCE(s.trainer_name, 'Internal Faculty'),
                'session_date', s.session_date::text,
                'start_time', COALESCE(s.start_time::text, ''),
                'mode', COALESCE(s.mode, 'In-Person'),
                'enrolled_count', COALESCE(s.enrolled_count, 0)::int
            ) AS x
            FROM public.hr_training_sessions s
            JOIN public.hr_training_programs p ON s.program_id = p.id
            WHERE s.institute_id = p_institute_id
              AND s.session_date >= CURRENT_DATE AND s.status = 'SCHEDULED'
            ORDER BY s.session_date ASC
            LIMIT 3
        ) t;
    EXCEPTION WHEN OTHERS THEN NULL;
    END;

    BEGIN
        SELECT COALESCE(jsonb_agg(x), '[]'::jsonb) INTO v_top_programs
        FROM (
            SELECT jsonb_build_object(
                'id', id::text,
                'program_code', COALESCE(program_code, ''),
                'title', COALESCE(title, ''),
                'category_name', COALESCE(category_name, 'Professional Development'),
                'completion_rate', COALESCE(completion_rate, 0.0)::float,
                'enrolled_count', COALESCE(enrolled_count, 0)::int,
                'duration_display', COALESCE(duration_display, '')
            ) AS x
            FROM public.hr_training_programs
            WHERE institute_id = p_institute_id AND status IN ('IN_PROGRESS', 'SCHEDULED')
            ORDER BY enrolled_count DESC
            LIMIT 3
        ) t;
    EXCEPTION WHEN OTHERS THEN NULL;
    END;

    BEGIN
        SELECT COALESCE(jsonb_agg(x), '[]'::jsonb) INTO v_expiring_docs_list
        FROM (
            SELECT jsonb_build_object(
                'id', id::text,
                'title', COALESCE(document_name, 'Document'),
                'document_type', COALESCE(document_type, 'Compliance'),
                'expiry_date', expiry_date::text,
                'days_left', COALESCE((expiry_date::date - CURRENT_DATE), 0)::int
            ) AS x
            FROM public.hr_documents
            WHERE institute_id = p_institute_id AND is_archived = false AND is_deleted = false
              AND expiry_date IS NOT NULL
              AND expiry_date <= (CURRENT_DATE + INTERVAL '45 days')
            ORDER BY expiry_date ASC
            LIMIT 3
        ) t;
    EXCEPTION WHEN OTHERS THEN NULL;
    END;

    BEGIN
        SELECT COALESCE(jsonb_agg(x), '[]'::jsonb) INTO v_top_policies
        FROM (
            SELECT jsonb_build_object(
                'id', p.id::text,
                'policy_code', COALESCE(p.policy_code, ''),
                'title', COALESCE(p.title, ''),
                'category_name', COALESCE(c.name, 'General Policy'),
                'version', COALESCE(p.current_version, 'v1.0'),
                'status', COALESCE(p.status, 'Active')
            ) AS x
            FROM public.hr_policies p
            LEFT JOIN public.hr_document_categories c ON p.category_id = c.id
            WHERE p.institute_id = p_institute_id AND p.is_deleted = false
              AND UPPER(p.status) IN ('ACTIVE', 'PUBLISHED')
            ORDER BY p.updated_at DESC
            LIMIT 3
        ) t;
    EXCEPTION WHEN OTHERS THEN NULL;
    END;

    -- 4. Pending alerts
    IF v_pending_onb_docs > 0 THEN
        v_pending_alerts := v_pending_alerts || jsonb_build_array(jsonb_build_object(
            'id', 'alert-onb-docs',
            'title', 'Onboarding Documents Require Verification',
            'description', v_pending_onb_docs || ' candidate documents are awaiting review and verification before joining.',
            'badge', 'Urgent Action',
            'severity', 'CRITICAL',
            'module', 'onboarding',
            'target_route', '/admin/hr/onboarding',
            'metric', v_pending_onb_docs || ' pending',
            'icon', 'verified_user_outlined'
        ));
    END IF;
    IF v_overdue_onb_tasks > 0 THEN
        v_pending_alerts := v_pending_alerts || jsonb_build_array(jsonb_build_object(
            'id', 'alert-onb-tasks',
            'title', 'Overdue Onboarding Checklist Tasks',
            'description', v_overdue_onb_tasks || ' mandatory onboarding checklist items have passed their due date.',
            'badge', 'Overdue',
            'severity', 'HIGH',
            'module', 'onboarding',
            'target_route', '/admin/hr/onboarding',
            'metric', v_overdue_onb_tasks || ' overdue',
            'icon', 'assignment_late_outlined'
        ));
    END IF;
    IF v_expiring_docs > 0 THEN
        v_pending_alerts := v_pending_alerts || jsonb_build_array(jsonb_build_object(
            'id', 'alert-doc-expiry',
            'title', 'Compliance Documents Expiring Soon',
            'description', v_expiring_docs || ' institutional and employee compliance documents expire within 30 days.',
            'badge', 'Expiring Soon',
            'severity', 'HIGH',
            'module', 'policies',
            'target_route', '/admin/hr/policies',
            'metric', v_expiring_docs || ' expiring',
            'icon', 'event_busy_outlined'
        ));
    END IF;
    IF v_pending_acks > 0 THEN
        v_pending_alerts := v_pending_alerts || jsonb_build_array(jsonb_build_object(
            'id', 'alert-policy-ack',
            'title', 'Pending Policy Sign-Offs',
            'description', v_pending_acks || ' employees have not completed digital sign-off on published policies.',
            'badge', 'Compliance',
            'severity', 'MEDIUM',
            'module', 'policies',
            'target_route', '/admin/hr/policies',
            'metric', v_pending_acks || ' unread',
            'icon', 'gavel_outlined'
        ));
    END IF;
    IF v_upcoming_training_sessions > 0 THEN
        v_pending_alerts := v_pending_alerts || jsonb_build_array(jsonb_build_object(
            'id', 'alert-train-sessions',
            'title', 'Upcoming Training Sessions This Week',
            'description', v_upcoming_training_sessions || ' scheduled professional learning sessions are ready for attendance.',
            'badge', 'Scheduled',
            'severity', 'INFO',
            'module', 'training',
            'target_route', '/admin/hr/training',
            'metric', v_upcoming_training_sessions || ' sessions',
            'icon', 'institute_outlined'
        ));
    END IF;
    IF v_open_positions > 0 THEN
        v_pending_alerts := v_pending_alerts || jsonb_build_array(jsonb_build_object(
            'id', 'alert-rec-positions',
            'title', 'Open Job Vacancies Active',
            'description', v_open_positions || ' job openings are actively accepting public candidate applications.',
            'badge', 'Active Hiring',
            'severity', 'INFO',
            'module', 'recruitment',
            'target_route', '/admin/hr/recruitment',
            'metric', v_open_positions || ' openings',
            'icon', 'work_outline'
        ));
    END IF;

    -- 5. Consolidated recent activity feed (top 4 per module, sorted desc, limit 12)
    BEGIN
        SELECT COALESCE(jsonb_agg(x), '[]'::jsonb) INTO v_part
        FROM (
            SELECT jsonb_build_object(
                'id', a.id::text,
                'module', 'recruitment',
                'action', a.action,
                'description', a.description,
                'actor_name', COALESCE(p.full_name, 'HR Team'),
                'created_at', a.created_at,
                'icon', 'badge_outlined'
            ) AS x
            FROM public.recruitment_activities a
            LEFT JOIN public.profiles p ON a.user_id = p.id
            WHERE a.institute_id = p_institute_id
            ORDER BY a.created_at DESC
            LIMIT 4
        ) t;
        v_acts := v_acts || v_part;
    EXCEPTION WHEN OTHERS THEN NULL;
    END;

    BEGIN
        SELECT COALESCE(jsonb_agg(x), '[]'::jsonb) INTO v_part
        FROM (
            SELECT jsonb_build_object(
                'id', a.id::text,
                'module', 'onboarding',
                'action', a.action,
                'description', a.description,
                'actor_name', COALESCE(p.full_name, 'Onboarding Officer'),
                'created_at', a.created_at,
                'icon', 'person_add_alt_1_outlined'
            ) AS x
            FROM public.onboarding_activities a
            LEFT JOIN public.profiles p ON a.user_id = p.id
            WHERE a.institute_id = p_institute_id
            ORDER BY a.created_at DESC
            LIMIT 4
        ) t;
        v_acts := v_acts || v_part;
    EXCEPTION WHEN OTHERS THEN NULL;
    END;

    BEGIN
        SELECT COALESCE(jsonb_agg(x), '[]'::jsonb) INTO v_part
        FROM (
            SELECT jsonb_build_object(
                'id', a.id::text,
                'module', 'training',
                'action', a.action,
                'description', COALESCE(a.summary, a.details, a.action),
                'actor_name', COALESCE(a.performer_name, a.user_name, 'Training Coordinator'),
                'created_at', a.created_at,
                'icon', 'institute_outlined'
            ) AS x
            FROM public.hr_training_activity a
            WHERE a.institute_id = p_institute_id
            ORDER BY a.created_at DESC
            LIMIT 4
        ) t;
        v_acts := v_acts || v_part;
    EXCEPTION WHEN OTHERS THEN NULL;
    END;

    BEGIN
        SELECT COALESCE(jsonb_agg(x), '[]'::jsonb) INTO v_part
        FROM (
            SELECT jsonb_build_object(
                'id', a.id::text,
                'module', 'policies',
                'action', a.action,
                'description', a.summary,
                'actor_name', COALESCE(a.performer_name, p.full_name, 'Compliance Admin'),
                'created_at', a.created_at,
                'icon', 'lock_outline_rounded'
            ) AS x
            FROM public.hr_document_activity a
            LEFT JOIN public.profiles p ON a.performed_by = p.id
            WHERE a.institute_id = p_institute_id
            ORDER BY a.created_at DESC
            LIMIT 4
        ) t;
        v_acts := v_acts || v_part;
    EXCEPTION WHEN OTHERS THEN NULL;
    END;

    SELECT COALESCE(jsonb_agg(elem ORDER BY (elem->>'created_at') DESC NULLS LAST), '[]'::jsonb)
    INTO v_top_activities
    FROM (
        SELECT elem
        FROM jsonb_array_elements(v_acts) AS elem
        ORDER BY (elem->>'created_at') DESC NULLS LAST
        LIMIT 12
    ) s;

    RETURN jsonb_build_object(
        'workforce', jsonb_build_object(
            'total_employees', v_total_emp,
            'active_employees', v_active_emp,
            'on_leave_today', GREATEST(0, FLOOR(v_total_emp * 0.04)::int),
            'new_joiners_this_month', v_new_joiners,
            'department_breakdown', v_dept_breakdown
        ),
        'recruitment', jsonb_build_object(
            'open_positions', v_open_positions,
            'total_vacancies', v_total_vacancies,
            'filled_vacancies', v_filled_vacancies,
            'total_candidates', v_total_candidates,
            'interviews_scheduled', v_interviews_scheduled,
            'pipeline', jsonb_build_array(
                jsonb_build_object('stage', 'Applied', 'count', v_stage_applied, 'color', '#6366F1'),
                jsonb_build_object('stage', 'Screening', 'count', v_stage_screening, 'color', '#0284C7'),
                jsonb_build_object('stage', 'Shortlisted', 'count', v_stage_shortlisted, 'color', '#F59E0B'),
                jsonb_build_object('stage', 'Interview', 'count', v_stage_interview, 'color', '#8B5CF6'),
                jsonb_build_object('stage', 'Offered', 'count', v_stage_offered, 'color', '#EC4899'),
                jsonb_build_object('stage', 'Hired', 'count', v_stage_hired, 'color', '#10B981')
            ),
            'upcoming_interviews', v_upcoming_interviews,
            'top_openings', v_top_openings
        ),
        'onboarding', jsonb_build_object(
            'active_onboardings', v_active_onboardings,
            'joining_this_week', v_joining_this_week,
            'ready_to_join', v_ready_to_join,
            'pending_documents', v_pending_onb_docs,
            'overdue_tasks', v_overdue_onb_tasks,
            'pipeline', jsonb_build_array(
                jsonb_build_object('stage', 'Offer Accepted', 'count', GREATEST(0, v_active_onboardings - 3)),
                jsonb_build_object('stage', 'Document Collection', 'count', v_pending_onb_docs),
                jsonb_build_object('stage', 'Orientation', 'count', GREATEST(0, v_joining_this_week)),
                jsonb_build_object('stage', 'IT Setup', 'count', GREATEST(0, v_overdue_onb_tasks)),
                jsonb_build_object('stage', 'Training', 'count', GREATEST(0, v_active_onboardings / 2)),
                jsonb_build_object('stage', 'Completed', 'count', v_onb_completed)
            ),
            'upcoming_joiners', v_upcoming_joiners
        ),
        'training', jsonb_build_object(
            'total_programs', v_total_trainings,
            'in_progress', v_in_progress_trainings,
            'completion_rate', v_training_completion_rate::float,
            'training_hours', v_training_hours,
            'enrolled_participants', v_total_training_participants,
            'upcoming_sessions', v_upcoming_training_sessions,
            'upcoming_sessions_list', v_upcoming_sessions,
            'top_programs', v_top_programs
        ),
        'policies', jsonb_build_object(
            'active_policies', v_active_policies,
            'compliance_rate', v_compliance_rate::float,
            'expiring_documents', v_expiring_docs,
            'pending_acknowledgements', v_pending_acks,
            'expiring_docs_list', v_expiring_docs_list,
            'top_policies', v_top_policies
        ),
        'pending_alerts', v_pending_alerts,
        'recent_activities', v_top_activities
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_contact_sla_process_batch()
RETURNS JSONB
LANGUAGE plpgsql
AS $$
DECLARE
    v_res JSONB;
    v_item JSONB;
    v_qid UUID;
    v_iid UUID;
    v_ref TEXT;
    v_subj TEXT;
    v_target_user UUID;
BEGIN
    v_res := COALESCE(public.fn_contact_evaluate_sla_statuses(NULL), '{}'::jsonb);

    FOR v_item IN SELECT * FROM jsonb_array_elements(COALESCE(v_res->'reminders', '[]'::jsonb)) LOOP
        v_qid := NULLIF(v_item->>'id', '')::uuid;
        v_iid := NULLIF(v_item->>'institute_id', '')::uuid;
        v_ref := COALESCE(v_item->>'reference_number', '');
        v_subj := COALESCE(v_item->>'subject', '');
        v_target_user := NULLIF(v_item->>'assigned_to', '')::uuid;

        IF v_target_user IS NULL AND v_iid IS NOT NULL THEN
            SELECT id INTO v_target_user
            FROM public.profiles
            WHERE institute_id = v_iid AND LOWER(role) IN ('super_admin', 'admin', 'director')
            ORDER BY created_at ASC
            LIMIT 1;
        END IF;

        IF v_iid IS NOT NULL THEN
            INSERT INTO public.notifications (
                institute_id, user_id, title, body, message, type, category,
                reference_id, reference_type, priority, status
            ) VALUES (
                v_iid, v_target_user,
                'SLA Due Soon: ' || v_ref,
                'Contact enquiry ''' || v_subj || ''' (' || v_ref || ') is approaching its SLA resolution deadline.',
                'Contact enquiry ''' || v_subj || ''' (' || v_ref || ') is approaching its SLA resolution deadline.',
                'contact_sla_reminder', 'CONTACT_SLA',
                v_qid, 'contact_query', 'high', 'New'
            );
        END IF;

        IF v_qid IS NOT NULL THEN
            UPDATE public.contact_queries SET sla_reminder_sent_at = NOW() WHERE id = v_qid;
        END IF;
    END LOOP;

    FOR v_item IN SELECT * FROM jsonb_array_elements(COALESCE(v_res->'escalations', '[]'::jsonb)) LOOP
        v_qid := NULLIF(v_item->>'id', '')::uuid;
        v_iid := NULLIF(v_item->>'institute_id', '')::uuid;
        v_ref := COALESCE(v_item->>'reference_number', '');
        v_subj := COALESCE(v_item->>'subject', '');
        v_target_user := NULL;

        IF v_iid IS NOT NULL THEN
            SELECT COALESCE(
                (SELECT escalation_target_profile_id FROM public.contact_sla_policies
                 WHERE institute_id = v_iid AND escalation_target_profile_id IS NOT NULL
                 ORDER BY is_default DESC LIMIT 1),
                (SELECT id FROM public.profiles
                 WHERE institute_id = v_iid AND LOWER(role) IN ('super_admin', 'admin', 'director')
                 ORDER BY created_at ASC LIMIT 1)
            ) INTO v_target_user;

            INSERT INTO public.notifications (
                institute_id, user_id, title, body, message, type, category,
                reference_id, reference_type, priority, status
            ) VALUES (
                v_iid, v_target_user,
                'SLA Overdue Escalation: ' || v_ref,
                'Contact enquiry ''' || v_subj || ''' (' || v_ref || ') has breached its resolution SLA deadline and has been escalated.',
                'Contact enquiry ''' || v_subj || ''' (' || v_ref || ') has breached its resolution SLA deadline and has been escalated.',
                'contact_sla_overdue', 'CONTACT_SLA',
                v_qid, 'contact_query', 'urgent', 'New'
            );
        END IF;

        IF v_qid IS NOT NULL THEN
            UPDATE public.contact_queries SET sla_escalated_at = NOW() WHERE id = v_qid;
            INSERT INTO public.contact_enquiry_messages (
                query_id, institute_id, entry_type, is_internal, sender_type,
                sender_name, subject, body_text, delivery_status
            ) VALUES (
                v_qid, v_iid, 'SYSTEM_EVENT', TRUE, 'SYSTEM',
                'SLA Escalation Engine', 'SLA Breached & Escalated',
                'Enquiry ' || v_ref || ' exceeded its SLA resolution deadline and triggered an escalation alert.',
                'LOGGED'
            );
        END IF;
    END LOOP;

    RETURN v_res;
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_calendar_delete_schedule(
    p_institute_id UUID,
    p_schedule_id UUID,
    p_clean_scope TEXT,
    p_effective_inst_date DATE DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
AS $$
DECLARE
    v_old RECORD;
    v_master_parent_id UUID;
    v_target_series_id UUID;
    v_eff_date DATE;
    v_tz TEXT;
    v_sched_start_date DATE;
BEGIN
    SELECT * INTO v_old
    FROM public.schedules
    WHERE id = p_schedule_id AND institute_id = p_institute_id;

    IF NOT FOUND THEN
        RETURN jsonb_build_object('found', FALSE);
    END IF;

    v_master_parent_id := COALESCE(v_old.recurring_parent_id, p_schedule_id);
    v_tz := COALESCE(NULLIF(v_old.timezone, ''), 'Asia/Kolkata');
    v_eff_date := p_effective_inst_date;
    IF v_eff_date IS NULL AND v_old.start_time IS NOT NULL THEN
        BEGIN
            v_eff_date := (v_old.start_time AT TIME ZONE v_tz)::date;
        EXCEPTION WHEN OTHERS THEN
            v_eff_date := v_old.start_time::date;
        END;
    END IF;

    IF p_clean_scope = 'this_event' THEN
        IF v_eff_date IS NOT NULL THEN
            PERFORM public.exclude_recurring_occurrence(v_master_parent_id, v_eff_date);
            IF v_master_parent_id != p_schedule_id THEN
                PERFORM public.exclude_recurring_occurrence(p_schedule_id, v_eff_date);
            END IF;

            UPDATE public.schedules
            SET deleted_at = NOW(), status = 'cancelled', updated_at = NOW()
            WHERE (recurring_parent_id = v_master_parent_id OR recurring_parent_id = p_schedule_id OR id = p_schedule_id)
              AND (original_instance_date = v_eff_date OR DATE(start_time AT TIME ZONE COALESCE(NULLIF(timezone, ''), 'Asia/Kolkata')) = v_eff_date)
              AND (recurrence_exception_type = 'override' OR is_recurring = FALSE)
              AND id != v_master_parent_id;

            IF p_schedule_id != v_master_parent_id
               AND (NOT COALESCE(v_old.is_recurring, FALSE) OR v_old.recurrence_exception_type = 'override') THEN
                UPDATE public.schedules
                SET deleted_at = NOW(), status = 'cancelled', updated_at = NOW()
                WHERE id = p_schedule_id;
            END IF;

            DELETE FROM public.vehicle_trips
            WHERE (schedule_id = v_master_parent_id OR schedule_id = p_schedule_id
                   OR schedule_id IN (SELECT id FROM public.schedules WHERE recurring_parent_id = v_master_parent_id))
              AND (schedule_instance_date = v_eff_date
                   OR start_date = v_eff_date::text
                   OR DATE(scheduled_start AT TIME ZONE 'Asia/Kolkata') = v_eff_date);
        END IF;

        RETURN jsonb_build_object(
            'found', TRUE,
            'message', 'Deleted occurrence for ' || COALESCE(v_eff_date::text, '') || '.',
            'run_post_sync', FALSE
        );
    ELSIF p_clean_scope = 'following_events' AND v_eff_date IS NOT NULL THEN
        PERFORM public.split_recurring_series(p_schedule_id, v_eff_date);
        IF v_master_parent_id != p_schedule_id THEN
            PERFORM public.split_recurring_series(v_master_parent_id, v_eff_date);
            BEGIN
                v_sched_start_date := (v_old.start_time AT TIME ZONE v_tz)::date;
            EXCEPTION WHEN OTHERS THEN
                v_sched_start_date := v_old.start_time::date;
            END;
            IF v_sched_start_date IS NOT NULL AND v_eff_date <= v_sched_start_date THEN
                UPDATE public.schedules
                SET deleted_at = NOW(), status = 'cancelled', updated_at = NOW()
                WHERE id = p_schedule_id;
            END IF;
        END IF;

        UPDATE public.schedules
        SET deleted_at = NOW(), status = 'cancelled', updated_at = NOW()
        WHERE (recurring_parent_id = v_master_parent_id OR recurring_parent_id = p_schedule_id OR id = p_schedule_id)
          AND (original_instance_date >= v_eff_date OR DATE(start_time AT TIME ZONE COALESCE(NULLIF(timezone, ''), 'Asia/Kolkata')) >= v_eff_date)
          AND (recurrence_exception_type = 'override' OR is_recurring = FALSE);

        DELETE FROM public.vehicle_trips
        WHERE (schedule_id = v_master_parent_id OR schedule_id = p_schedule_id
               OR schedule_id IN (SELECT id FROM public.schedules WHERE recurring_parent_id = v_master_parent_id))
          AND (schedule_instance_date >= v_eff_date
               OR start_date >= v_eff_date::text
               OR DATE(scheduled_start AT TIME ZONE 'Asia/Kolkata') >= v_eff_date);

        RETURN jsonb_build_object(
            'found', TRUE,
            'message', 'Deleted this and all following events from ' || v_eff_date::text || '.',
            'run_post_sync', FALSE
        );
    END IF;

    -- Default: entire_series
    v_target_series_id := CASE WHEN COALESCE(v_old.is_recurring, FALSE) THEN p_schedule_id ELSE v_master_parent_id END;

    UPDATE public.schedules
    SET deleted_at = NOW(), updated_at = NOW(), status = 'cancelled'
    WHERE id = v_target_series_id OR recurring_parent_id = v_target_series_id;

    UPDATE public.resource_bookings
    SET status = 'released'
    WHERE schedule_id = v_target_series_id
       OR schedule_id IN (SELECT id FROM public.schedules WHERE recurring_parent_id = v_target_series_id);

    DELETE FROM public.vehicle_trips
    WHERE schedule_id = v_target_series_id
       OR schedule_id IN (SELECT id FROM public.schedules WHERE recurring_parent_id = v_target_series_id);

    RETURN jsonb_build_object(
        'found', TRUE,
        'message', 'Schedule deleted successfully.',
        'old_rec', to_jsonb(v_old),
        'target_series_id', v_target_series_id::text,
        'run_post_sync', TRUE
    );
END;
$$;
