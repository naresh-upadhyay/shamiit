-- Migration 066: Wave 9 Stored Procedures & N+1 Elimination (Master Backend)
-- Consolidates build_exam_review_payload's 10 sequential queries into 1 atomic DB round-trip.

CREATE OR REPLACE FUNCTION public.fn_exam_review_fetch_bundle(
    p_exam_id UUID,
    p_institute_id UUID,
    p_actor_id UUID,
    p_actor_role TEXT,
    p_target_student_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
AS $$
DECLARE
    v_exam JSONB;
    v_role_lower TEXT := LOWER(COALESCE(p_actor_role, 'student'));
    v_is_staff BOOLEAN;
    v_student_id UUID := p_actor_id;
    v_ward_id UUID;
    v_candidates JSONB := '[]'::jsonb;
    v_own_match BOOLEAN := FALSE;
    v_first_cand UUID;
    v_prof JSONB;
    v_mon JSONB := NULL;
    v_sub JSONB := NULL;
    v_sess JSONB := NULL;
    v_questions JSONB := '[]'::jsonb;
    v_bookmarks JSONB := '[]'::jsonb;
    v_notes JSONB := '[]'::jsonb;
BEGIN
    SELECT to_jsonb(e) || jsonb_build_object(
        'resolved_subject_name',
        COALESCE(NULLIF(BTRIM(e.subject_name), ''), s.name, asub.name, 'General')
    )
    INTO v_exam
    FROM public.exams e
    LEFT JOIN public.subjects s ON s.id = e.subject_id
    LEFT JOIN public.academic_subjects asub ON asub.id = e.subject_id
    WHERE e.id = p_exam_id AND e.institute_id = p_institute_id
    LIMIT 1;

    IF v_exam IS NULL THEN
        RETURN jsonb_build_object('error', 'not_found', 'message', 'Examination not found');
    END IF;

    v_is_staff := v_role_lower NOT IN ('student', 'parent', 'candidate', 'guest', 'applicant');

    IF v_role_lower = 'parent' THEN
        IF p_target_student_id IS NULL THEN
            SELECT ward_student_id INTO v_ward_id
            FROM public.profiles WHERE id = p_actor_id LIMIT 1;
            IF v_ward_id IS NULL THEN
                RETURN jsonb_build_object('error', 'permission', 'message', 'No linked ward student found for parent account');
            END IF;
            v_student_id := v_ward_id;
        ELSE
            IF NOT EXISTS (
                SELECT 1 FROM public.profiles
                WHERE id = p_actor_id AND ward_student_id = p_target_student_id
            ) THEN
                RETURN jsonb_build_object('error', 'permission', 'message', 'Parent is not authorized to view this student''s exam review');
            END IF;
            v_student_id := p_target_student_id;
        END IF;
    ELSIF v_is_staff AND p_target_student_id IS NOT NULL THEN
        v_student_id := p_target_student_id;
    ELSIF NOT v_is_staff AND p_target_student_id IS NOT NULL AND p_target_student_id <> p_actor_id THEN
        RETURN jsonb_build_object('error', 'permission', 'message', 'Students cannot access another student''s exam review');
    END IF;

    IF v_is_staff THEN
        SELECT COALESCE(jsonb_agg(x), '[]'::jsonb) INTO v_candidates
        FROM (
            SELECT jsonb_build_object(
                'student_id', sub.student_id,
                'status', sub.status,
                'score', sub.score,
                'submitted_at', sub.submitted_at,
                'full_name', COALESCE(p.full_name, p.email, 'Student'),
                'class_name', p.class,
                'roll_number', p.roll_number,
                'avatar_url', p.avatar_url
            ) AS x
            FROM public.exam_submissions sub
            LEFT JOIN public.profiles p ON p.id = sub.student_id
            WHERE sub.exam_id = p_exam_id AND sub.institute_id = p_institute_id
            ORDER BY sub.submitted_at DESC NULLS LAST, sub.created_at DESC
            LIMIT 100
        ) t;

        IF p_target_student_id IS NULL AND jsonb_array_length(v_candidates) > 0 THEN
            SELECT EXISTS (
                SELECT 1 FROM jsonb_array_elements(v_candidates) c
                WHERE (c->>'student_id') = p_actor_id::text
            ) INTO v_own_match;
            IF v_own_match THEN
                v_student_id := p_actor_id;
            ELSE
                SELECT NULLIF(v_candidates->0->>'student_id', '')::uuid INTO v_first_cand;
                IF v_first_cand IS NOT NULL THEN
                    v_student_id := v_first_cand;
                END IF;
            END IF;
        END IF;
    END IF;

    SELECT jsonb_build_object(
        'id', id,
        'full_name', full_name,
        'email', email,
        'class_name', class,
        'roll_number', roll_number,
        'avatar_url', avatar_url
    ) INTO v_prof
    FROM public.profiles
    WHERE id = v_student_id
    LIMIT 1;
    IF v_prof IS NULL THEN
        v_prof := jsonb_build_object('id', v_student_id::text, 'full_name', 'Student', 'class_name', '');
    END IF;

    BEGIN
        SELECT to_jsonb(m) INTO v_mon
        FROM public.exam_monitoring_sessions m
        WHERE m.exam_id = p_exam_id
        LIMIT 1;
    EXCEPTION WHEN OTHERS THEN
        v_mon := NULL;
    END;

    SELECT to_jsonb(sub) INTO v_sub
    FROM public.exam_submissions sub
    WHERE sub.exam_id = p_exam_id AND sub.student_id = v_student_id AND sub.institute_id = p_institute_id
    ORDER BY sub.submitted_at DESC NULLS LAST, sub.created_at DESC
    LIMIT 1;

    BEGIN
        SELECT to_jsonb(sess) INTO v_sess
        FROM public.exam_sessions sess
        WHERE sess.exam_id = p_exam_id AND sess.student_id = v_student_id AND sess.institute_id = p_institute_id
        ORDER BY sess.started_at DESC NULLS LAST, sess.created_at DESC
        LIMIT 1;
    EXCEPTION WHEN OTHERS THEN
        v_sess := NULL;
    END;

    SELECT COALESCE(jsonb_agg(x), '[]'::jsonb) INTO v_questions
    FROM (
        SELECT to_jsonb(eq) || jsonb_build_object(
            'qb_topic', qb.topic,
            'qb_explanation', qb.explanation,
            'qb_model_answer', qb.model_answer,
            'qb_attachments', qb.attachments,
            'qb_tags', qb.tags
        ) AS x
        FROM public.exam_questions eq
        LEFT JOIN public.question_bank qb ON qb.id = eq.question_bank_id
        WHERE eq.exam_id = p_exam_id
        ORDER BY eq.order_number ASC, eq.created_at ASC
    ) t;

    BEGIN
        SELECT COALESCE(jsonb_agg(jsonb_build_object(
            'id', id, 'item_type', item_type, 'item_id', item_id, 'title', title
        )), '[]'::jsonb) INTO v_bookmarks
        FROM public.student_learning_bookmarks
        WHERE institute_id = p_institute_id AND student_id = v_student_id;
    EXCEPTION WHEN OTHERS THEN
        v_bookmarks := '[]'::jsonb;
    END;

    BEGIN
        SELECT COALESCE(jsonb_agg(x), '[]'::jsonb) INTO v_notes
        FROM (
            SELECT jsonb_build_object(
                'id', id,
                'question_id', question_id,
                'topic_name', topic_name,
                'resource_id', resource_id,
                'title', title,
                'note_text', note_text,
                'collection_name', collection_name,
                'updated_at', updated_at
            ) AS x
            FROM public.student_learning_notes
            WHERE institute_id = p_institute_id
              AND student_id = v_student_id
              AND exam_id = p_exam_id
              AND deleted_at IS NULL
            ORDER BY updated_at DESC
        ) t;
    EXCEPTION WHEN OTHERS THEN
        v_notes := '[]'::jsonb;
    END;

    RETURN jsonb_build_object(
        'ok', TRUE,
        'exam', v_exam,
        'student_id', v_student_id::text,
        'candidates_list', v_candidates,
        'student_profile', v_prof,
        'mon_session', v_mon,
        'submission', v_sub,
        'session', v_sess,
        'questions', v_questions,
        'bookmarks', v_bookmarks,
        'notes', v_notes
    );
END;
$$;
