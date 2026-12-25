-- Migration 061: Wave 4 Stored Procedures & N+1 Elimination (Master Backend)
-- Collapses compliance bulk loops, onboarding dashboard (8 queries), and
-- recruitment candidate 360 (12 queries + interview feedback N+1 loop).

-- 1. Atomic Compliance Bulk Action (6 loop N+1s -> 1 DB round-trip)
CREATE OR REPLACE FUNCTION public.fn_platform_bulk_action_compliance(
    p_entity TEXT,
    p_action TEXT,
    p_ids UUID[],
    p_actor_id UUID,
    p_agreement_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
AS $$
DECLARE
    v_id UUID;
    v_res JSONB;
    v_results JSONB := '[]'::jsonb;
BEGIN
    FOREACH v_id IN ARRAY p_ids LOOP
        IF p_entity = 'dpdp_requests' AND p_action = 'delete' THEN
            v_res := COALESCE(public.fn_platform_delete_dpdp_request(v_id), '{}'::jsonb);
        ELSIF p_entity = 'breach_incidents' AND p_action = 'delete' THEN
            v_res := COALESCE(public.fn_platform_delete_breach_incident(v_id), '{}'::jsonb);
        ELSIF p_entity = 'agreements' AND p_action = 'delete' THEN
            v_res := COALESCE(public.fn_platform_delete_agreement(v_id), '{}'::jsonb);
        ELSIF p_entity = 'retention_policies' AND p_action = 'delete' THEN
            v_res := COALESCE(public.fn_platform_delete_retention_policy(v_id), '{}'::jsonb);
        ELSIF p_entity = 'subprocessors' AND p_action = 'delete' THEN
            v_res := COALESCE(public.fn_platform_delete_subprocessor(v_id), '{}'::jsonb);
        ELSIF p_entity = 'acceptances' AND p_action = 'remind' THEN
            v_res := COALESCE(public.fn_platform_remind_institute_acceptance(v_id, p_agreement_id, p_actor_id), '{}'::jsonb);
        ELSE
            RAISE EXCEPTION 'UNSUPPORTED_BULK_ACTION:%:%', p_entity, p_action;
        END IF;
        v_results := v_results || jsonb_build_array(v_res);
    END LOOP;
    RETURN jsonb_build_object('results', v_results, 'processed', COALESCE(array_length(p_ids, 1), 0));
END;
$$;

-- 2. Onboarding Dashboard (8 sequential queries -> 1 DB round-trip)
CREATE OR REPLACE FUNCTION public.fn_onboarding_get_dashboard(p_institute_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_kpi JSONB;
    v_pending_docs INT := 0;
    v_cands_pending INT := 0;
    v_stage_map JSONB := '{}'::jsonb;
    v_total INT := 0;
    v_completed INT := 0;
    v_avg_days INT := 0;
    v_depts JSONB := '[]'::jsonb;
    v_tasks JSONB := '[]'::jsonb;
    v_docs JSONB := '[]'::jsonb;
    v_activities JSONB := '[]'::jsonb;
    v_pipeline JSONB;
BEGIN
    SELECT jsonb_build_object(
        'total_onboardings', COUNT(*)::int,
        'in_progress', COUNT(*) FILTER (WHERE status = 'In Progress')::int,
        'completed', COUNT(*) FILTER (WHERE status = 'Completed')::int,
        'pending', COUNT(*) FILTER (WHERE status = 'Pending')::int,
        'joining_this_week', COUNT(*) FILTER (WHERE expected_joining_date BETWEEN CURRENT_DATE AND (CURRENT_DATE + INTERVAL '7 days'))::int,
        'ready_to_join', COUNT(*) FILTER (WHERE joining_status = 'Expected')::int,
        'joined', COUNT(*) FILTER (WHERE joining_status = 'Joined')::int,
        'no_show', COUNT(*) FILTER (WHERE joining_status = 'No Show')::int
    ),
    COUNT(*)::int,
    COUNT(*) FILTER (WHERE status = 'Completed')::int,
    COALESCE(ROUND(AVG(DATE_PART('day', updated_at - created_at)) FILTER (WHERE status = 'Completed')), 0)::int
    INTO v_kpi, v_total, v_completed, v_avg_days
    FROM public.employee_onboarding
    WHERE institute_id = p_institute_id AND is_deleted = FALSE;

    SELECT COUNT(*)::int, COUNT(DISTINCT d.onboarding_id)::int
    INTO v_pending_docs, v_cands_pending
    FROM public.onboarding_documents d
    JOIN public.employee_onboarding o ON d.onboarding_id = o.id
    WHERE d.institute_id = p_institute_id AND o.is_deleted = FALSE AND d.status = 'Pending';

    SELECT COALESCE(jsonb_object_agg(stage, cnt), '{}'::jsonb) INTO v_stage_map
    FROM (
        SELECT stage, COUNT(*)::int AS cnt
        FROM public.employee_onboarding
        WHERE institute_id = p_institute_id AND is_deleted = FALSE AND stage IS NOT NULL
        GROUP BY stage
    ) s;

    v_pipeline := jsonb_build_array(
        jsonb_build_object('stage', 'Offer Accepted', 'count', COALESCE((v_stage_map->>'Offer Accepted')::int, 0), 'percentage', CASE WHEN v_total > 0 THEN ROUND(COALESCE((v_stage_map->>'Offer Accepted')::numeric, 0) / v_total * 100, 1) ELSE 0.0 END, 'icon', 'handshake'),
        jsonb_build_object('stage', 'Document Collection', 'count', COALESCE((v_stage_map->>'Document Collection')::int, 0), 'percentage', CASE WHEN v_total > 0 THEN ROUND(COALESCE((v_stage_map->>'Document Collection')::numeric, 0) / v_total * 100, 1) ELSE 0.0 END, 'icon', 'description'),
        jsonb_build_object('stage', 'Orientation', 'count', COALESCE((v_stage_map->>'Orientation')::int, 0), 'percentage', CASE WHEN v_total > 0 THEN ROUND(COALESCE((v_stage_map->>'Orientation')::numeric, 0) / v_total * 100, 1) ELSE 0.0 END, 'icon', 'how_to_reg'),
        jsonb_build_object('stage', 'IT Setup', 'count', COALESCE((v_stage_map->>'IT Setup')::int, 0), 'percentage', CASE WHEN v_total > 0 THEN ROUND(COALESCE((v_stage_map->>'IT Setup')::numeric, 0) / v_total * 100, 1) ELSE 0.0 END, 'icon', 'devices'),
        jsonb_build_object('stage', 'Training', 'count', COALESCE((v_stage_map->>'Training')::int, 0), 'percentage', CASE WHEN v_total > 0 THEN ROUND(COALESCE((v_stage_map->>'Training')::numeric, 0) / v_total * 100, 1) ELSE 0.0 END, 'icon', 'institute'),
        jsonb_build_object('stage', 'Completed', 'count', COALESCE((v_stage_map->>'Completed')::int, 0), 'percentage', CASE WHEN v_total > 0 THEN ROUND(COALESCE((v_stage_map->>'Completed')::numeric, 0) / v_total * 100, 1) ELSE 0.0 END, 'icon', 'verified')
    );

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'department', d.department,
        'count', d.cnt,
        'percentage', CASE WHEN v_total > 0 THEN ROUND(d.cnt::numeric / v_total * 100, 1) ELSE 0.0 END
    ) ORDER BY d.cnt DESC), '[]'::jsonb) INTO v_depts
    FROM (
        SELECT department, COUNT(*)::int AS cnt
        FROM public.employee_onboarding
        WHERE institute_id = p_institute_id AND is_deleted = FALSE
        GROUP BY department
    ) d;

    SELECT COALESCE(jsonb_agg(to_jsonb(t)), '[]'::jsonb) INTO v_tasks
    FROM (
        SELECT t.id::text, t.title, t.category, t.assigned_team, t.due_date, t.priority, t.status,
               o.onboarding_code, c.full_name AS candidate_name
        FROM public.onboarding_tasks t
        JOIN public.employee_onboarding o ON t.onboarding_id = o.id
        LEFT JOIN public.recruitment_candidates c ON o.candidate_id = c.id
        WHERE t.institute_id = p_institute_id AND o.is_deleted = FALSE
        ORDER BY
            CASE WHEN t.status = 'Overdue' THEN 1
                 WHEN t.status = 'In Progress' THEN 2
                 WHEN t.status = 'Pending' THEN 3
                 ELSE 4 END,
            t.due_date ASC
        LIMIT 5
    ) t;

    SELECT COALESCE(jsonb_agg(to_jsonb(d)), '[]'::jsonb) INTO v_docs
    FROM (
        SELECT d.id::text, d.document_name, d.required_for, d.status, d.uploaded_at,
               o.onboarding_code, c.full_name AS candidate_name
        FROM public.onboarding_documents d
        JOIN public.employee_onboarding o ON d.onboarding_id = o.id
        LEFT JOIN public.recruitment_candidates c ON o.candidate_id = c.id
        WHERE d.institute_id = p_institute_id AND o.is_deleted = FALSE
        ORDER BY d.created_at DESC
        LIMIT 5
    ) d;

    SELECT COALESCE(jsonb_agg(to_jsonb(a)), '[]'::jsonb) INTO v_activities
    FROM (
        SELECT a.id::text, a.action, a.description, a.created_at,
               p.full_name AS user_name
        FROM public.onboarding_activities a
        LEFT JOIN public.profiles p ON a.user_id = p.id
        WHERE a.institute_id = p_institute_id
        ORDER BY a.created_at DESC
        LIMIT 6
    ) a;

    RETURN jsonb_build_object(
        'metrics', jsonb_build_object(
            'total_onboardings', v_total,
            'in_progress', COALESCE((v_kpi->>'in_progress')::int, 0),
            'pending_documents', v_pending_docs,
            'candidates_with_pending_docs', v_cands_pending,
            'document_collection_candidates', COALESCE((v_stage_map->>'Document Collection')::int, 0),
            'completed', v_completed,
            'avg_time_days', v_avg_days,
            'satisfaction_rate', 0.0,
            'joining_this_week', COALESCE((v_kpi->>'joining_this_week')::int, 0),
            'ready_to_join', COALESCE((v_kpi->>'ready_to_join')::int, 0),
            'joined', COALESCE(NULLIF((v_kpi->>'joined')::int, 0), v_completed),
            'no_show', COALESCE((v_kpi->>'no_show')::int, 0)
        ),
        'pipeline', v_pipeline,
        'department_breakdown', v_depts,
        'recent_tasks', v_tasks,
        'recent_documents', v_docs,
        'recent_activities', v_activities
    );
END;
$$;

-- 3. Recruitment Candidate 360 Profile (12 sequential queries + feedback N+1 -> 1 DB round-trip)
CREATE OR REPLACE FUNCTION public.fn_recruitment_get_candidate_360(
    p_candidate_id UUID,
    p_institute_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_cand JSONB;
    v_cand_email TEXT;
    v_apps JSONB := '[]'::jsonb;
    v_history JSONB := '[]'::jsonb;
    v_interviews JSONB := '[]'::jsonb;
    v_assessments JSONB := '[]'::jsonb;
    v_offers JSONB := '[]'::jsonb;
    v_docs JSONB := '[]'::jsonb;
    v_notes JSONB := '[]'::jsonb;
    v_timeline JSONB := '[]'::jsonb;
    v_emp JSONB := NULL;
    v_onboarding JSONB := NULL;
BEGIN
    SELECT to_jsonb(c), c.email INTO v_cand, v_cand_email
    FROM public.recruitment_candidates c
    WHERE c.id = p_candidate_id AND c.institute_id = p_institute_id AND c.is_deleted = FALSE
    LIMIT 1;

    IF v_cand IS NULL THEN
        RETURN NULL;
    END IF;

    SELECT COALESCE(jsonb_agg(to_jsonb(t)), '[]'::jsonb) INTO v_apps
    FROM (
        SELECT a.*, j.job_title, j.job_code, j.department
        FROM public.recruitment_applications a
        JOIN public.recruitment_jobs j ON a.job_id = j.id
        WHERE a.candidate_id = p_candidate_id AND a.institute_id = p_institute_id AND a.is_deleted = FALSE
        ORDER BY a.applied_date DESC
    ) t;

    SELECT COALESCE(jsonb_agg(to_jsonb(t)), '[]'::jsonb) INTO v_history
    FROM (
        SELECT h.*, p.full_name AS changed_by_name
        FROM public.recruitment_stage_history h
        LEFT JOIN public.profiles p ON h.changed_by = p.id
        WHERE h.candidate_id = p_candidate_id AND h.institute_id = p_institute_id
        ORDER BY h.created_at DESC
    ) t;

    SELECT COALESCE(jsonb_agg(to_jsonb(i) || jsonb_build_object('feedbacks', COALESCE(fb.feedbacks, '[]'::jsonb))), '[]'::jsonb)
    INTO v_interviews
    FROM (
        SELECT iv.*, j.job_title
        FROM public.recruitment_interviews iv
        JOIN public.recruitment_jobs j ON iv.job_id = j.id
        WHERE iv.candidate_id = p_candidate_id AND iv.institute_id = p_institute_id AND iv.is_deleted = FALSE
        ORDER BY iv.scheduled_date DESC
    ) i
    LEFT JOIN (
        SELECT f.interview_id,
               jsonb_agg(to_jsonb(f) || jsonb_build_object('interviewer_name', p.full_name)) AS feedbacks
        FROM public.recruitment_interview_feedback f
        JOIN public.profiles p ON f.interviewer_id = p.id
        GROUP BY f.interview_id
    ) fb ON fb.interview_id = i.id;

    SELECT COALESCE(jsonb_agg(to_jsonb(t)), '[]'::jsonb) INTO v_assessments
    FROM (
        SELECT ass.*, p.full_name AS evaluator_name
        FROM public.recruitment_assessments ass
        LEFT JOIN public.profiles p ON ass.evaluator_id = p.id
        WHERE ass.candidate_id = p_candidate_id AND ass.institute_id = p_institute_id
        ORDER BY ass.assessment_date DESC
    ) t;

    SELECT COALESCE(jsonb_agg(to_jsonb(t)), '[]'::jsonb) INTO v_offers
    FROM (
        SELECT o.*, j.job_title, p.full_name AS manager_name
        FROM public.recruitment_offers o
        JOIN public.recruitment_jobs j ON o.job_id = j.id
        LEFT JOIN public.profiles p ON o.reporting_manager_id = p.id
        WHERE o.candidate_id = p_candidate_id AND o.institute_id = p_institute_id
        ORDER BY o.created_at DESC
    ) t;

    SELECT COALESCE(jsonb_agg(to_jsonb(t)), '[]'::jsonb) INTO v_docs
    FROM (
        SELECT DISTINCT ON (COALESCE(NULLIF(LOWER(TRIM(file_url)), ''), id::text)) *
        FROM public.recruitment_candidate_documents
        WHERE candidate_id = p_candidate_id AND institute_id = p_institute_id
        ORDER BY COALESCE(NULLIF(LOWER(TRIM(file_url)), ''), id::text), uploaded_at DESC
    ) t;

    SELECT COALESCE(jsonb_agg(to_jsonb(t)), '[]'::jsonb) INTO v_notes
    FROM (
        SELECT n.*, p.full_name AS author_name
        FROM public.recruitment_notes n
        LEFT JOIN public.profiles p ON n.author_id = p.id
        WHERE n.candidate_id = p_candidate_id AND n.institute_id = p_institute_id
        ORDER BY n.created_at DESC
    ) t;

    SELECT COALESCE(jsonb_agg(to_jsonb(t)), '[]'::jsonb) INTO v_timeline
    FROM (
        SELECT a.*, p.full_name AS user_name
        FROM public.recruitment_activities a
        LEFT JOIN public.profiles p ON a.user_id = p.id
        WHERE a.candidate_id = p_candidate_id AND a.institute_id = p_institute_id
        ORDER BY a.created_at DESC
    ) t;

    IF jsonb_array_length(v_apps) > 0 AND (v_apps->0->>'current_stage') = 'Hired' THEN
        SELECT to_jsonb(ep) INTO v_emp
        FROM (
            SELECT id, employee_id, full_name, role, department, designation, email, phone
            FROM public.profiles
            WHERE institute_id = p_institute_id AND email = v_cand_email
            LIMIT 1
        ) ep;

        SELECT to_jsonb(ob) INTO v_onboarding
        FROM (
            SELECT id, onboarding_code, stage, status, joining_date, joining_status
            FROM public.employee_onboarding
            WHERE institute_id = p_institute_id AND candidate_id = p_candidate_id
            ORDER BY created_at DESC
            LIMIT 1
        ) ob;
    END IF;

    RETURN v_cand || jsonb_build_object(
        'applications', v_apps,
        'current_application', CASE WHEN jsonb_array_length(v_apps) > 0 THEN v_apps->0 ELSE NULL END,
        'stage_history', v_history,
        'interviews', v_interviews,
        'assessments', v_assessments,
        'offers', v_offers,
        'documents', v_docs,
        'notes', v_notes,
        'timeline', v_timeline,
        'employee_profile', v_emp,
        'onboarding', v_onboarding
    );
END;
$$;
