-- ============================================================================
-- Migration 011: Corporate LMS Context Defaults (Removes Legacy Grade VIII Copy)
-- ============================================================================

CREATE OR REPLACE FUNCTION public.fn_lms_get_student_context(
    p_institute_id uuid,
    p_user_id uuid,
    p_role text DEFAULT 'staff'::text
) RETURNS jsonb
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_profile RECORD;
    v_sca RECORD;
    v_class_id UUID;
    v_class_name TEXT;
    v_section_id UUID;
    v_section_name TEXT;
    v_academic_session TEXT := '2026-27';
    v_wallet RECORD;
    v_cur_lvl RECORD;
    v_next_lvl RECORD;
    v_total_xp INT := 0;
    v_xp_week INT := 0;
    v_xp_today INT := 0;
    v_lessons_today INT := 0;
    v_daily_goal INT := 1;
    v_in_progress INT := 0;
    v_completed INT := 0;
    v_total_available INT := 0;
    v_overall_pct INT := 0;
    v_weak_topics JSONB := '[]'::jsonb;
BEGIN
    SELECT id, full_name, role, class, xp_points, learning_streak, best_streak, avatar_url, department
    INTO v_profile
    FROM public.profiles
    WHERE id = p_user_id
    LIMIT 1;

    SELECT sca.class_id, sca.section_id, ac.name AS cls_name, sec.name AS sec_name, ac.academic_year
    INTO v_sca
    FROM public.student_class_assignments sca
    JOIN public.academic_classes ac ON ac.id = sca.class_id
    LEFT JOIN public.academic_sections sec ON sec.id = sca.section_id
    WHERE sca.student_id = p_user_id
      AND sca.institute_id = p_institute_id
      AND UPPER(COALESCE(sca.status, 'ACTIVE')) = 'ACTIVE'
    ORDER BY sca.assigned_at DESC NULLS LAST
    LIMIT 1;

    IF v_sca.class_id IS NOT NULL THEN
        v_class_id := v_sca.class_id;
        v_class_name := v_sca.cls_name;
        v_section_id := v_sca.section_id;
        v_section_name := v_sca.sec_name;
        v_academic_session := COALESCE(v_sca.academic_year, '2026-27');
    ELSIF NULLIF(TRIM(COALESCE(v_profile.department, '')), '') IS NOT NULL THEN
        v_class_name := v_profile.department;
    ELSIF v_profile.class IS NOT NULL THEN
        SELECT id, name, academic_year INTO v_class_id, v_class_name, v_academic_session
        FROM public.academic_classes
        WHERE institute_id = p_institute_id
          AND (LOWER(name) = LOWER(TRIM(v_profile.class)) OR LOWER(code) = LOWER(TRIM(v_profile.class)))
          AND deleted_at IS NULL
        LIMIT 1;
        IF v_class_name IS NULL THEN
            v_class_name := v_profile.class;
        END IF;
    END IF;

    SELECT available_xp, lifetime_xp, current_level_number, current_level_name
    INTO v_wallet
    FROM public.recipient_xp_wallets
    WHERE institute_id = p_institute_id AND recipient_id = p_user_id
    ORDER BY (recipient_type_code = 'COMPANY_STAFF') DESC
    LIMIT 1;

    v_total_xp := COALESCE(v_wallet.lifetime_xp, v_profile.xp_points, 0);

    SELECT level_number, level_name, min_xp, max_xp, badge_icon, badge_color
    INTO v_cur_lvl
    FROM public.xp_levels
    WHERE institute_id = p_institute_id
      AND is_active = TRUE
      AND min_xp <= v_total_xp
      AND (max_xp IS NULL OR max_xp >= v_total_xp)
    ORDER BY level_number DESC
    LIMIT 1;

    SELECT level_number, level_name, min_xp
    INTO v_next_lvl
    FROM public.xp_levels
    WHERE institute_id = p_institute_id
      AND is_active = TRUE
      AND min_xp > v_total_xp
    ORDER BY min_xp ASC
    LIMIT 1;

    SELECT
        COALESCE(SUM(amount) FILTER (WHERE created_at >= DATE_TRUNC('week', NOW())), 0)::INT,
        COALESCE(SUM(amount) FILTER (WHERE created_at >= DATE_TRUNC('day', NOW())), 0)::INT
    INTO v_xp_week, v_xp_today
    FROM public.xp_transactions
    WHERE institute_id = p_institute_id
      AND student_id = p_user_id
      AND approval_status = 'APPROVED'
      AND is_reversed = FALSE;

    SELECT COALESCE(daily_lesson_goal, 1) INTO v_daily_goal
    FROM public.lms_student_preferences
    WHERE institute_id = p_institute_id AND student_id = p_user_id;

    SELECT COUNT(*)::INT INTO v_lessons_today
    FROM public.student_topic_progress
    WHERE institute_id = p_institute_id
      AND student_id = p_user_id
      AND completed = TRUE
      AND COALESCE(completed_at, updated_at) >= DATE_TRUNC('day', NOW());

    SELECT
        COUNT(*) FILTER (WHERE e.completion_pct > 0 AND e.completion_pct < 100)::INT,
        COUNT(*) FILTER (WHERE e.completion_pct >= 100)::INT
    INTO v_in_progress, v_completed
    FROM public.lms_course_enrollments e
    JOIN public.courses c ON c.id = e.course_id
    WHERE e.institute_id = p_institute_id
      AND e.student_id = p_user_id
      AND c.deleted_at IS NULL
      AND LOWER(COALESCE(c.publication_status, 'published')) = 'published';

    SELECT COUNT(*)::INT INTO v_total_available
    FROM public.courses c
    WHERE c.institute_id = p_institute_id
      AND c.deleted_at IS NULL
      AND LOWER(COALESCE(c.publication_status, 'published')) = 'published';

    SELECT COALESCE(ROUND(AVG(e.completion_pct))::INT, 0)
    INTO v_overall_pct
    FROM public.lms_course_enrollments e
    WHERE e.institute_id = p_institute_id AND e.student_id = p_user_id;

    SELECT COALESCE(jsonb_agg(DISTINCT t_row.topic), '[]'::jsonb)
    INTO v_weak_topics
    FROM (
        SELECT NULLIF(TRIM(eq.topic), '') AS topic
        FROM public.exam_submissions es
        JOIN public.exam_questions eq ON eq.exam_id = es.exam_id
        WHERE es.institute_id = p_institute_id
          AND es.student_id = p_user_id
          AND COALESCE(es.is_pass, FALSE) = FALSE
          AND NULLIF(TRIM(eq.topic), '') IS NOT NULL
        LIMIT 6
    ) t_row;

    RETURN jsonb_build_object(
        'user_id', p_user_id,
        'full_name', COALESCE(v_profile.full_name, 'Team Member'),
        'role', COALESCE(v_profile.role, p_role, 'staff'),
        'avatar_url', v_profile.avatar_url,
        'class_id', v_class_id,
        'class_name', COALESCE(v_class_name, 'Operations'),
        'section_id', v_section_id,
        'section_name', COALESCE(v_section_name, 'Core'),
        'academic_session', v_academic_session,
        'xp', jsonb_build_object(
            'current_xp', v_total_xp,
            'available_xp', COALESCE(v_wallet.available_xp, v_total_xp),
            'level_number', COALESCE(v_cur_lvl.level_number, v_wallet.current_level_number, 1),
            'level_name', COALESCE(v_cur_lvl.level_name, v_wallet.current_level_name, 'Starter'),
            'level_min_xp', COALESCE(v_cur_lvl.min_xp, 0),
            'next_level_xp', COALESCE(v_next_lvl.min_xp, GREATEST(v_total_xp + 500, 1000)),
            'next_level_name', v_next_lvl.level_name,
            'xp_this_week', v_xp_week,
            'xp_today', v_xp_today,
            'learning_streak', COALESCE(v_profile.learning_streak, 0),
            'best_streak', COALESCE(v_profile.best_streak, 0)
        ),
        'learning_progress', jsonb_build_object(
            'overall_pct', v_overall_pct,
            'in_progress_count', v_in_progress,
            'completed_count', v_completed,
            'total_available', v_total_available,
            'daily_goal_target', COALESCE(v_daily_goal, 1),
            'daily_goal_done', v_lessons_today
        ),
        'weak_topics', v_weak_topics
    );
END;
$$;
