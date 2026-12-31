-- ============================================================================
-- Migration 128: Resolve Master/Platform Actor Profile IDs across all
-- interactive live meeting SPs (Chat, Q&A Ask/Answer/Upvote, Poll Create/Vote)
-- Fixes 404 ForeignKeyViolation when master_users / platform_users participate.
-- ============================================================================

CREATE OR REPLACE FUNCTION public.sp_save_live_class_chat_message(
    p_live_class_id uuid,
    p_sender_id uuid,
    p_message text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, vault, storage, extensions, pg_catalog
AS $$
DECLARE
    v_id UUID;
    v_created_at TIMESTAMPTZ;
    v_sender_name TEXT;
    v_sender_role TEXT;
    v_inst UUID;
    v_actor_id UUID;
BEGIN
    SELECT institute_id INTO v_inst
    FROM public.live_classes
    WHERE id = p_live_class_id
    LIMIT 1;

    v_actor_id := COALESCE(
        public.fn_resolve_meeting_actor_profile_id(p_sender_id, v_inst),
        p_sender_id
    );

    INSERT INTO public.live_class_chats (live_class_id, sender_id, institute_id, created_by, message)
    VALUES (p_live_class_id, v_actor_id, v_inst, v_actor_id, p_message)
    RETURNING id, created_at INTO v_id, v_created_at;

    SELECT COALESCE(NULLIF(TRIM(full_name), ''), 'User'), COALESCE(NULLIF(TRIM(role), ''), 'student')
    INTO v_sender_name, v_sender_role
    FROM public.profiles
    WHERE id = v_actor_id
    LIMIT 1;

    RETURN jsonb_build_object(
        'id', v_id,
        'live_class_id', p_live_class_id,
        'sender_id', v_actor_id,
        'raw_sender_id', p_sender_id,
        'sender_name', COALESCE(v_sender_name, 'User'),
        'sender_role', COALESCE(v_sender_role, 'student'),
        'text', p_message,
        'message', p_message,
        'time', v_created_at,
        'created_at', v_created_at
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.sp_submit_live_class_question(
    p_session_id uuid,
    p_institute_id uuid,
    p_author_id uuid,
    p_author_name text,
    p_author_role text,
    p_question text,
    p_is_anonymous boolean DEFAULT false
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, vault, storage, extensions, pg_catalog
AS $$
DECLARE
    v_new_id UUID;
    v_result JSONB;
    v_pr RECORD;
    v_clean_name TEXT;
    v_clean_role TEXT;
    v_clean_email TEXT;
    v_clean_phone TEXT;
    v_inst UUID := p_institute_id;
    v_actor_id UUID;
BEGIN
    SELECT institute_id INTO v_inst
    FROM public.live_classes
    WHERE id = p_session_id
    LIMIT 1;
    v_inst := COALESCE(v_inst, p_institute_id);

    v_actor_id := COALESCE(
        public.fn_resolve_meeting_actor_profile_id(p_author_id, v_inst),
        p_author_id
    );

    SELECT full_name, role, email, phone INTO v_pr
    FROM public.profiles
    WHERE id = v_actor_id;

    v_clean_name := COALESCE(NULLIF(v_pr.full_name, ''), NULLIF(p_author_name, ''), 'Student');
    IF v_clean_name IN ('Student', 'User', 'You') AND v_pr.full_name IS NOT NULL AND v_pr.full_name != '' THEN
        v_clean_name := v_pr.full_name;
    END IF;

    v_clean_role := COALESCE(NULLIF(v_pr.role, ''), NULLIF(p_author_role, ''), 'student');
    v_clean_email := v_pr.email;
    v_clean_phone := v_pr.phone;

    INSERT INTO public.live_class_questions (
        session_id, institute_id, author_id, author_name, author_role,
        question, is_anonymous, status, upvotes_count, answers
    ) VALUES (
        p_session_id, v_inst, v_actor_id, v_clean_name, v_clean_role,
        p_question, p_is_anonymous, 'NEW', 0, '[]'::jsonb
    )
    RETURNING id INTO v_new_id;

    SELECT jsonb_build_object(
        'id', q.id,
        'session_id', q.session_id,
        'author_id', q.author_id,
        'author', CASE WHEN q.is_anonymous THEN 'Anonymous Student' ELSE q.author_name END,
        'author_role', q.author_role,
        'author_email', v_clean_email,
        'author_phone', v_clean_phone,
        'question', q.question,
        'upvotes', q.upvotes_count,
        'has_upvoted', FALSE,
        'status', q.status,
        'answered', FALSE,
        'answer', NULL,
        'answers', '[]'::jsonb,
        'is_pinned', FALSE,
        'created_at', q.created_at
    ) INTO v_result
    FROM public.live_class_questions q
    WHERE q.id = v_new_id;

    RETURN v_result;
END;
$$;

CREATE OR REPLACE FUNCTION public.sp_answer_live_class_question(
    p_question_id uuid,
    p_user_id uuid,
    p_answer text,
    p_author_name text DEFAULT NULL::text,
    p_author_role text DEFAULT NULL::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, vault, storage, extensions, pg_catalog
AS $$
DECLARE
    v_pr RECORD;
    v_clean_name TEXT;
    v_clean_role TEXT;
    v_clean_email TEXT;
    v_clean_phone TEXT;
    v_new_reply JSONB;
    v_updated_answers JSONB;
    v_inst UUID;
    v_actor_id UUID;
BEGIN
    SELECT institute_id INTO v_inst
    FROM public.live_class_questions
    WHERE id = p_question_id
    LIMIT 1;

    v_actor_id := COALESCE(
        public.fn_resolve_meeting_actor_profile_id(p_user_id, v_inst),
        p_user_id
    );

    SELECT full_name, role, email, phone INTO v_pr
    FROM public.profiles
    WHERE id = v_actor_id;

    v_clean_name := COALESCE(v_pr.full_name, p_author_name, 'Instructor');
    v_clean_role := COALESCE(v_pr.role, p_author_role, 'Teacher');
    v_clean_email := v_pr.email;
    v_clean_phone := v_pr.phone;

    v_new_reply := jsonb_build_object(
        'id', gen_random_uuid(),
        'author_id', v_actor_id,
        'author_name', v_clean_name,
        'author_role', v_clean_role,
        'author_email', v_clean_email,
        'author_phone', v_clean_phone,
        'answer', TRIM(p_answer),
        'created_at', NOW()
    );

    UPDATE public.live_class_questions
    SET status = 'ANSWERED',
        answer = TRIM(p_answer),
        answered_by = v_actor_id,
        answered_at = NOW(),
        answers = COALESCE(answers, '[]'::jsonb) || jsonb_build_array(v_new_reply),
        updated_at = NOW()
    WHERE id = p_question_id
    RETURNING answers INTO v_updated_answers;

    RETURN jsonb_build_object(
        'success', TRUE,
        'question_id', p_question_id,
        'status', 'ANSWERED',
        'answer', TRIM(p_answer),
        'reply', v_new_reply,
        'answers', v_updated_answers
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.sp_upvote_live_class_question(
    p_question_id uuid,
    p_user_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, vault, storage, extensions, pg_catalog
AS $$
DECLARE
    v_new_votes INT;
    v_has_voted BOOLEAN;
    v_session_id UUID;
    v_inst UUID;
    v_actor_id UUID;
BEGIN
    SELECT session_id, institute_id INTO v_session_id, v_inst
    FROM public.live_class_questions
    WHERE id = p_question_id
    LIMIT 1;

    v_actor_id := COALESCE(
        public.fn_resolve_meeting_actor_profile_id(p_user_id, v_inst),
        p_user_id
    );

    IF EXISTS (
        SELECT 1 FROM public.live_class_question_votes
        WHERE question_id = p_question_id AND user_id = v_actor_id
    ) THEN
        DELETE FROM public.live_class_question_votes
        WHERE question_id = p_question_id AND user_id = v_actor_id;
        v_has_voted := FALSE;
    ELSE
        INSERT INTO public.live_class_question_votes (question_id, user_id, created_at)
        VALUES (p_question_id, v_actor_id, NOW())
        ON CONFLICT (question_id, user_id) DO NOTHING;
        v_has_voted := TRUE;
    END IF;

    SELECT COUNT(*) INTO v_new_votes
    FROM public.live_class_question_votes
    WHERE question_id = p_question_id;

    UPDATE public.live_class_questions
    SET upvotes_count = v_new_votes, updated_at = NOW()
    WHERE id = p_question_id;

    RETURN jsonb_build_object(
        'success', TRUE,
        'question_id', p_question_id,
        'session_id', v_session_id,
        'upvotes', v_new_votes,
        'has_upvoted', v_has_voted
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.sp_create_and_launch_poll(
    p_session_id uuid,
    p_institute_id uuid,
    p_teacher_id uuid,
    p_title text,
    p_question text,
    p_options jsonb,
    p_correct_option text DEFAULT NULL::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, vault, storage, extensions, pg_catalog
AS $$
DECLARE
    v_existing_poll_id UUID;
    v_new_poll_id UUID := gen_random_uuid();
    v_formatted_options JSONB := '[]'::jsonb;
    v_opt JSONB;
    v_result JSONB;
    v_clean_question TEXT := TRIM(COALESCE(p_question, ''));
    v_clean_title TEXT := TRIM(COALESCE(p_title, 'Quick Concept Poll'));
    v_target_institute_id UUID := p_institute_id;
    v_target_teacher_id UUID := p_teacher_id;
BEGIN
    IF v_clean_question = '' THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Poll question cannot be empty');
    END IF;

    SELECT institute_id, teacher_id INTO v_target_institute_id, v_target_teacher_id
    FROM public.live_classes
    WHERE id = p_session_id;

    v_target_institute_id := COALESCE(v_target_institute_id, p_institute_id);
    v_target_teacher_id := COALESCE(
        public.fn_resolve_meeting_actor_profile_id(COALESCE(v_target_teacher_id, p_teacher_id), v_target_institute_id),
        v_target_teacher_id,
        p_teacher_id
    );

    PERFORM pg_advisory_xact_lock(hashtext('poll_launch_' || p_session_id::TEXT));

    SELECT id INTO v_existing_poll_id
    FROM public.live_class_polls
    WHERE session_id = p_session_id
      AND LOWER(TRIM(question)) = LOWER(v_clean_question)
      AND (
          status = 'ACTIVE'
          OR created_at >= (NOW() - INTERVAL '4 seconds')
      )
    ORDER BY created_at DESC
    LIMIT 1;

    IF v_existing_poll_id IS NOT NULL THEN
        SELECT jsonb_build_object(
            'id', p.id,
            'session_id', p.session_id,
            'title', p.title,
            'question', p.question,
            'poll_type', p.poll_type,
            'status', p.status,
            'options', p.options,
            'total_votes', p.total_votes,
            'correct_option_id', p.correct_option_id,
            'created_at', p.created_at,
            'is_duplicate_suppressed', TRUE
        ) INTO v_result
        FROM public.live_class_polls p
        WHERE p.id = v_existing_poll_id;

        RETURN v_result;
    END IF;

    UPDATE public.live_class_polls
    SET status = 'CLOSED', updated_at = NOW()
    WHERE session_id = p_session_id AND status = 'ACTIVE';

    FOR v_opt IN SELECT * FROM jsonb_array_elements(p_options) LOOP
        v_formatted_options := v_formatted_options || jsonb_build_array(
            jsonb_build_object(
                'id', COALESCE(v_opt->>'id', 'opt_' || gen_random_uuid()::TEXT),
                'text', COALESCE(v_opt->>'text', v_opt->>'label', ''),
                'votes', COALESCE((v_opt->>'votes')::INT, 0),
                'percentage', 0
            )
        );
    END LOOP;

    INSERT INTO public.live_class_polls (
        id, session_id, institute_id, creator_id, title, question,
        poll_type, status, options, total_votes, correct_option_id,
        created_at, updated_at
    ) VALUES (
        v_new_poll_id, p_session_id, v_target_institute_id, v_target_teacher_id,
        v_clean_title,
        v_clean_question,
        'single_choice',
        'ACTIVE',
        v_formatted_options,
        0,
        p_correct_option,
        NOW(),
        NOW()
    );

    SELECT jsonb_build_object(
        'id', p.id,
        'session_id', p.session_id,
        'title', p.title,
        'question', p.question,
        'poll_type', p.poll_type,
        'status', p.status,
        'options', p.options,
        'total_votes', p.total_votes,
        'correct_option_id', p.correct_option_id,
        'created_at', p.created_at,
        'is_duplicate_suppressed', FALSE
    ) INTO v_result
    FROM public.live_class_polls p
    WHERE p.id = v_new_poll_id;

    RETURN v_result;
END;
$$;

CREATE OR REPLACE FUNCTION public.sp_respond_to_poll(
    p_poll_id uuid,
    p_session_id uuid,
    p_user_id uuid,
    p_option_id text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, vault, storage, extensions, pg_catalog
AS $$
DECLARE
    v_poll_options JSONB;
    v_updated_options JSONB := '[]'::jsonb;
    v_item JSONB;
    v_total_votes INT := 0;
    v_inst UUID;
    v_actor_id UUID;
BEGIN
    SELECT institute_id INTO v_inst
    FROM public.live_class_polls
    WHERE id = p_poll_id
    LIMIT 1;
    IF v_inst IS NULL THEN
        SELECT institute_id INTO v_inst
        FROM public.live_classes
        WHERE id = p_session_id
        LIMIT 1;
    END IF;

    v_actor_id := COALESCE(
        public.fn_resolve_meeting_actor_profile_id(p_user_id, v_inst),
        p_user_id
    );

    INSERT INTO public.live_class_poll_responses (poll_id, session_id, user_id, selected_option_id)
    VALUES (p_poll_id, p_session_id, v_actor_id, p_option_id)
    ON CONFLICT (poll_id, user_id) DO UPDATE
    SET selected_option_id = EXCLUDED.selected_option_id;

    SELECT options INTO v_poll_options
    FROM public.live_class_polls
    WHERE id = p_poll_id;

    FOR v_item IN SELECT * FROM jsonb_array_elements(v_poll_options) LOOP
        DECLARE
            v_curr_id TEXT := v_item->>'id';
            v_curr_count INT;
        BEGIN
            SELECT COUNT(*) INTO v_curr_count
            FROM public.live_class_poll_responses
            WHERE poll_id = p_poll_id AND selected_option_id = v_curr_id;

            v_total_votes := v_total_votes + v_curr_count;
            v_updated_options := v_updated_options || jsonb_build_array(
                v_item || jsonb_build_object('votes', v_curr_count)
            );
        END;
    END LOOP;

    UPDATE public.live_class_polls
    SET options = v_updated_options, total_votes = v_total_votes, updated_at = NOW()
    WHERE id = p_poll_id;

    RETURN jsonb_build_object(
        'success', TRUE,
        'poll_id', p_poll_id,
        'total_votes', v_total_votes,
        'options', v_updated_options
    );
END;
$$;
