-- ============================================================================
-- Migration 127: Fix Live Meeting Recording RBAC (Host & Co-Host Only),
-- Co-Host Role Persistence, Question Upvote Session Context,
-- Actor Profile Resolution (No Super-Admin Fallback), & Corporate Share
-- ============================================================================

CREATE OR REPLACE FUNCTION public.fn_resolve_meeting_actor_profile_id(
    p_user_id uuid,
    p_institute_id uuid DEFAULT NULL::uuid
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, vault, storage, extensions, pg_catalog
AS $$
DECLARE
    v_inst UUID := public.fn_resolve_valid_meeting_institute_id(p_institute_id);
    v_hq UUID := public.fn_get_company_hq_org_id();
    v_prof_id UUID;
    v_pu RECORD;
    v_mu RECORD;
    v_ci RECORD;
BEGIN
    IF v_inst IS NULL THEN
        RETURN NULL;
    END IF;

    IF p_user_id IS NOT NULL THEN
        SELECT id INTO v_prof_id
        FROM public.profiles
        WHERE (id = p_user_id OR user_id = p_user_id::TEXT)
          AND institute_id = v_inst
        LIMIT 1;
        IF v_prof_id IS NOT NULL THEN
            RETURN v_prof_id;
        END IF;

        -- Resolve via master_users -> email -> platform_users/profiles
        SELECT id, email
        INTO v_mu
        FROM public.master_users
        WHERE id = p_user_id
        LIMIT 1;
        IF v_mu.id IS NOT NULL AND COALESCE(TRIM(v_mu.email), '') <> '' THEN
            SELECT id INTO v_prof_id
            FROM public.profiles
            WHERE LOWER(email) = LOWER(TRIM(v_mu.email))
              AND institute_id = v_inst
            ORDER BY created_at ASC
            LIMIT 1;
            IF v_prof_id IS NOT NULL THEN
                RETURN v_prof_id;
            END IF;
        END IF;

        IF v_hq IS NOT NULL AND v_inst = v_hq THEN
            SELECT id, email, full_name, phone, department, designation, is_platform_owner
            INTO v_pu
            FROM public.platform_users
            WHERE id = p_user_id
               OR (v_mu.id IS NOT NULL AND LOWER(email) = LOWER(TRIM(v_mu.email)))
            LIMIT 1;

            IF v_pu.id IS NOT NULL THEN
                IF COALESCE(TRIM(v_pu.email), '') <> '' THEN
                    SELECT id INTO v_prof_id
                    FROM public.profiles
                    WHERE LOWER(email) = LOWER(TRIM(v_pu.email))
                      AND institute_id = v_inst
                    ORDER BY created_at ASC
                    LIMIT 1;
                END IF;
                IF v_prof_id IS NOT NULL THEN
                    RETURN v_prof_id;
                END IF;

                INSERT INTO public.profiles (
                    id, user_id, institute_id, full_name, email, phone,
                    department, designation, role, status
                ) VALUES (
                    v_pu.id,
                    v_pu.id,
                    v_inst,
                    COALESCE(NULLIF(TRIM(v_pu.full_name), ''), NULLIF(TRIM(v_pu.email), ''), 'Platform User'),
                    NULLIF(TRIM(v_pu.email), ''),
                    NULLIF(TRIM(v_pu.phone), ''),
                    COALESCE(NULLIF(TRIM(v_pu.department), ''), 'Operations & Strategy'),
                    COALESCE(NULLIF(TRIM(v_pu.designation), ''), CASE WHEN v_pu.is_platform_owner THEN 'Platform Owner' ELSE 'Team Member' END),
                    CASE WHEN v_pu.is_platform_owner THEN 'super_admin' ELSE 'admin' END,
                    'Active'
                )
                ON CONFLICT (id) DO NOTHING
                RETURNING id INTO v_prof_id;

                IF v_prof_id IS NOT NULL THEN
                    RETURN v_prof_id;
                END IF;
            END IF;
        END IF;

        SELECT ci.id, ci.email, ci.full_name, ci.phone
        INTO v_ci
        FROM public.central_identities ci
        WHERE ci.id = p_user_id OR ci.auth_user_id = p_user_id
        LIMIT 1;

        IF v_ci.id IS NOT NULL AND COALESCE(TRIM(v_ci.email), '') <> '' THEN
            SELECT id INTO v_prof_id
            FROM public.profiles
            WHERE LOWER(email) = LOWER(TRIM(v_ci.email))
              AND institute_id = v_inst
            ORDER BY created_at ASC
            LIMIT 1;
            IF v_prof_id IS NOT NULL THEN
                RETURN v_prof_id;
            END IF;

            IF EXISTS (
                SELECT 1 FROM public.central_identity_memberships m
                WHERE m.identity_id = v_ci.id
                  AND m.org_id = v_inst
                  AND UPPER(COALESCE(m.status, 'ACTIVE')) = 'ACTIVE'
            ) THEN
                INSERT INTO public.profiles (
                    id, user_id, institute_id, full_name, email, phone,
                    department, designation, role, status
                ) VALUES (
                    gen_random_uuid(),
                    p_user_id,
                    v_inst,
                    COALESCE(NULLIF(TRIM(v_ci.full_name), ''), NULLIF(TRIM(v_ci.email), ''), 'Organization Member'),
                    NULLIF(TRIM(v_ci.email), ''),
                    NULLIF(TRIM(v_ci.phone), ''),
                    'Operations & Strategy',
                    'Organizer',
                    'admin',
                    'Active'
                )
                ON CONFLICT DO NOTHING
                RETURNING id INTO v_prof_id;

                IF v_prof_id IS NOT NULL THEN
                    RETURN v_prof_id;
                END IF;
            END IF;
        END IF;

        SELECT id INTO v_prof_id FROM public.profiles WHERE id = p_user_id LIMIT 1;
        IF v_prof_id IS NOT NULL THEN
            RETURN v_prof_id;
        END IF;
        RETURN p_user_id;
    END IF;

    RETURN NULL;
END;
$$;


CREATE OR REPLACE FUNCTION public.sp_check_live_class_host_or_cohost(
    p_live_class_id uuid,
    p_user_id uuid,
    p_institute_id uuid DEFAULT NULL::uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, vault, storage, extensions, pg_catalog
AS $$
DECLARE
    v_lc RECORD;
    v_actor_prof UUID;
    v_is_host BOOLEAN := FALSE;
    v_is_co_host BOOLEAN := FALSE;
    v_started_by TEXT := 'Host';
BEGIN
    SELECT id, institute_id, teacher_id, co_host_id, created_by,
           COALESCE(recording_status, 'IDLE') AS recording_status,
           actual_start_at, updated_at
    INTO v_lc
    FROM public.live_classes
    WHERE id = p_live_class_id
    LIMIT 1;

    IF v_lc.id IS NULL THEN
        RETURN jsonb_build_object(
            'exists', FALSE,
            'authorized', FALSE,
            'is_host', FALSE,
            'is_co_host', FALSE,
            'can_record', FALSE
        );
    END IF;

    IF p_institute_id IS NOT NULL AND v_lc.institute_id IS DISTINCT FROM p_institute_id THEN
        RETURN jsonb_build_object(
            'exists', TRUE,
            'institute_match', FALSE,
            'authorized', FALSE,
            'is_host', FALSE,
            'is_co_host', FALSE,
            'can_record', FALSE
        );
    END IF;

    v_actor_prof := public.fn_resolve_meeting_actor_profile_id(p_user_id, v_lc.institute_id);

    SELECT COALESCE(
        (SELECT NULLIF(TRIM(pu.full_name), '') FROM public.platform_users pu WHERE pu.id IN (p_user_id, v_actor_prof) LIMIT 1),
        (SELECT NULLIF(TRIM(pr.full_name), '') FROM public.profiles pr WHERE pr.id IN (p_user_id, v_actor_prof) LIMIT 1),
        'Host'
    ) INTO v_started_by;

    IF (v_lc.teacher_id IS NOT NULL AND v_lc.teacher_id IN (p_user_id, v_actor_prof))
       OR (v_lc.created_by IS NOT NULL AND v_lc.created_by IN (p_user_id, v_actor_prof)) THEN
        v_is_host := TRUE;
    END IF;

    IF (v_lc.co_host_id IS NOT NULL AND v_lc.co_host_id IN (p_user_id, v_actor_prof)) THEN
        v_is_co_host := TRUE;
    END IF;

    IF EXISTS (
        SELECT 1
        FROM public.live_class_participants lcp
        WHERE lcp.live_class_id = p_live_class_id
          AND lcp.leave_time IS NULL
          AND lcp.user_id IN (p_user_id, v_actor_prof)
          AND LOWER(TRIM(COALESCE(NULLIF(lcp.participant_role, ''), lcp.role, ''))) = 'host'
    ) THEN
        v_is_host := TRUE;
    END IF;

    IF EXISTS (
        SELECT 1
        FROM public.live_class_participants lcp
        WHERE lcp.live_class_id = p_live_class_id
          AND lcp.leave_time IS NULL
          AND lcp.user_id IN (p_user_id, v_actor_prof)
          AND LOWER(TRIM(COALESCE(NULLIF(lcp.participant_role, ''), lcp.role, ''))) IN ('co_host', 'co-host', 'cohost')
    ) THEN
        v_is_co_host := TRUE;
    END IF;

    RETURN jsonb_build_object(
        'exists', TRUE,
        'institute_match', TRUE,
        'authorized', (v_is_host OR v_is_co_host),
        'is_host', v_is_host,
        'is_co_host', v_is_co_host,
        'can_record', (v_is_host OR v_is_co_host),
        'recording_status', v_lc.recording_status,
        'actual_start_at', v_lc.actual_start_at,
        'updated_at', v_lc.updated_at,
        'started_by', v_started_by,
        'resolved_user_id', COALESCE(v_actor_prof, p_user_id)
    );
END;
$$;


CREATE OR REPLACE FUNCTION public.sp_toggle_live_class_recording(
    p_session_id uuid,
    p_institute_id uuid,
    p_user_id uuid,
    p_action text DEFAULT NULL::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, vault, storage, extensions, pg_catalog
AS $$
DECLARE
    v_chk JSONB;
    v_curr_status TEXT;
    v_req_action TEXT := LOWER(TRIM(COALESCE(p_action, '')));
    v_want_stop BOOLEAN := FALSE;
    v_new_status TEXT;
    v_elapsed_sec INT := 60;
    v_start_ts TIMESTAMPTZ;
BEGIN
    v_chk := public.sp_check_live_class_host_or_cohost(p_session_id, p_user_id, p_institute_id);

    IF NOT COALESCE((v_chk->>'exists')::BOOLEAN, FALSE) OR NOT COALESCE((v_chk->>'institute_match')::BOOLEAN, TRUE) THEN
        RETURN jsonb_build_object('success', FALSE, 'http_status', 404, 'error', 'Session not found');
    END IF;

    IF NOT COALESCE((v_chk->>'can_record')::BOOLEAN, FALSE) THEN
        RETURN jsonb_build_object(
            'success', FALSE,
            'http_status', 403,
            'error', 'Only the meeting host or co-host can start or stop recording.'
        );
    END IF;

    v_curr_status := UPPER(TRIM(COALESCE(v_chk->>'recording_status', 'IDLE')));
    IF v_req_action = 'start' THEN
        v_want_stop := FALSE;
    ELSIF v_req_action = 'stop' THEN
        v_want_stop := TRUE;
    ELSE
        v_want_stop := v_curr_status IN ('RECORDING', 'ACTIVE');
    END IF;

    IF v_want_stop THEN
        v_new_status := 'COMPLETED';
        v_start_ts := COALESCE((v_chk->>'updated_at')::TIMESTAMPTZ, (v_chk->>'actual_start_at')::TIMESTAMPTZ);
        IF v_start_ts IS NOT NULL THEN
            v_elapsed_sec := GREATEST(60, FLOOR(EXTRACT(EPOCH FROM (NOW() - v_start_ts)))::INT);
        END IF;

        UPDATE public.live_classes
        SET recording_status = 'COMPLETED',
            updated_at = NOW()
        WHERE id = p_session_id AND institute_id = p_institute_id;
    ELSE
        v_new_status := 'RECORDING';
        UPDATE public.live_classes
        SET recording_status = 'RECORDING',
            recording_enabled = TRUE,
            updated_at = NOW()
        WHERE id = p_session_id AND institute_id = p_institute_id;
    END IF;

    RETURN jsonb_build_object(
        'success', TRUE,
        'http_status', 200,
        'previous_status', v_curr_status,
        'recording_status', v_new_status,
        'is_recording', (v_new_status = 'RECORDING'),
        'elapsed_seconds', v_elapsed_sec,
        'started_by', COALESCE(v_chk->>'started_by', 'Host'),
        'started_by_id', COALESCE(p_user_id::TEXT, '')
    );
END;
$$;


CREATE OR REPLACE FUNCTION public.sp_reassign_live_class_host(
    p_institute_id uuid,
    p_user_id uuid,
    p_session_id uuid,
    p_target_user_id uuid,
    p_role character varying DEFAULT 'host'::character varying
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, vault, storage, extensions, pg_catalog
AS $$
DECLARE
    v_role TEXT := LOWER(TRIM(COALESCE(p_role, 'host')));
    v_target_prof UUID := COALESCE(public.fn_resolve_meeting_actor_profile_id(p_target_user_id, p_institute_id), p_target_user_id);
    v_is_corp BOOLEAN := public.fn_is_corporate_org(p_institute_id);
BEGIN
    IF v_role IN ('co_host', 'co-host', 'cohost') THEN
        v_role := 'co_host';
        UPDATE public.live_classes
        SET co_host_id = v_target_prof, updated_at = NOW()
        WHERE id = p_session_id AND institute_id = p_institute_id;
    ELSIF v_role IN ('revoke', 'student', 'participant', 'attendee') THEN
        v_role := CASE WHEN v_is_corp THEN 'participant' ELSE 'student' END;
        UPDATE public.live_classes
        SET co_host_id = CASE WHEN co_host_id IN (p_target_user_id, v_target_prof) THEN NULL ELSE co_host_id END,
            updated_at = NOW()
        WHERE id = p_session_id AND institute_id = p_institute_id;
    ELSE
        v_role := 'host';
        UPDATE public.live_classes
        SET teacher_id = v_target_prof, updated_at = NOW()
        WHERE id = p_session_id AND institute_id = p_institute_id;
    END IF;

    UPDATE public.live_class_participants
    SET participant_role = v_role,
        role = v_role,
        updated_at = NOW()
    WHERE live_class_id = p_session_id
      AND user_id IN (p_target_user_id, v_target_prof)
      AND leave_time IS NULL;

    RETURN jsonb_build_object(
        'success', TRUE,
        'role', v_role,
        'target_user_id', v_target_prof,
        'message', 'Host role updated successfully'
    );
END;
$$;


CREATE OR REPLACE FUNCTION public.sp_register_live_class_participant(
    p_live_class_id uuid,
    p_user_id uuid,
    p_institute_id uuid DEFAULT NULL::uuid,
    p_role text DEFAULT 'student'::text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, vault, storage, extensions, pg_catalog
AS $$
DECLARE
    v_teacher_id UUID;
    v_co_host_id UUID;
    v_institute_id UUID;
    v_part_role TEXT;
    v_existing_id UUID;
    v_existing_role TEXT;
BEGIN
    SELECT teacher_id, co_host_id, institute_id
    INTO v_teacher_id, v_co_host_id, v_institute_id
    FROM public.live_classes
    WHERE id = p_live_class_id
    LIMIT 1;

    IF v_institute_id IS NULL THEN
        v_institute_id := p_institute_id;
    END IF;

    SELECT id, LOWER(TRIM(COALESCE(NULLIF(participant_role, ''), role, '')))
    INTO v_existing_id, v_existing_role
    FROM public.live_class_participants
    WHERE live_class_id = p_live_class_id
      AND user_id = p_user_id
      AND leave_time IS NULL
    ORDER BY join_time DESC NULLS LAST
    LIMIT 1;

    IF p_user_id = v_teacher_id THEN
        v_part_role := 'host';
    ELSIF p_user_id = v_co_host_id OR v_existing_role IN ('host', 'co_host', 'co-host') THEN
        v_part_role := CASE WHEN v_existing_role = 'host' THEN 'host' ELSE 'co_host' END;
    ELSE
        v_part_role := COALESCE(NULLIF(LOWER(TRIM(p_role)), ''), 'student');
    END IF;

    IF v_existing_id IS NOT NULL THEN
        UPDATE public.live_class_participants
        SET participant_role = v_part_role,
            role = v_part_role,
            attendance_status = 'Present',
            updated_at = NOW()
        WHERE id = v_existing_id;
    ELSE
        INSERT INTO public.live_class_participants (
            live_class_id, user_id, institute_id, participant_role, role,
            join_time, first_join_at, attendance_status,
            is_hand_raised, is_mic_muted, is_cam_off, connection_quality,
            created_by, updated_by
        ) VALUES (
            p_live_class_id, p_user_id, v_institute_id, v_part_role, v_part_role,
            NOW(), NOW(), 'Present',
            FALSE, TRUE, TRUE, 'excellent',
            p_user_id, p_user_id
        );
    END IF;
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
BEGIN
    SELECT session_id INTO v_session_id
    FROM public.live_class_questions
    WHERE id = p_question_id
    LIMIT 1;

    IF EXISTS (
        SELECT 1 FROM public.live_class_question_votes
        WHERE question_id = p_question_id AND user_id = p_user_id
    ) THEN
        DELETE FROM public.live_class_question_votes
        WHERE question_id = p_question_id AND user_id = p_user_id;
        v_has_voted := FALSE;
    ELSE
        INSERT INTO public.live_class_question_votes (question_id, user_id, created_at)
        VALUES (p_question_id, p_user_id, NOW())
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


-- Enable screen share by default for existing corporate live meetings
UPDATE public.live_classes lc
SET allow_student_share = TRUE
WHERE public.fn_is_corporate_org(lc.institute_id)
  AND COALESCE(lc.allow_student_share, FALSE) = FALSE;


CREATE OR REPLACE FUNCTION public.sp_authorize_meeting_join(
    p_institute_id uuid,
    p_user_id uuid,
    p_user_role text,
    p_meeting_ref text,
    p_start_if_host boolean DEFAULT false
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, vault, storage, extensions, pg_catalog
AS $$
DECLARE
    v_ref TEXT := public.fn_extract_meeting_ref(p_meeting_ref);
    v_lc RECORD;
    v_role TEXT := LOWER(TRIM(COALESCE(p_user_role, 'participant')));
    v_authorized BOOLEAN := FALSE;
    v_is_host BOOLEAN := FALSE;
    v_is_co_host BOOLEAN := FALSE;
    v_curr_status TEXT;
    v_is_live BOOLEAN;
    v_room_code TEXT;
    v_meeting_link TEXT;
    v_vis TEXT := '';
    v_active_count INT := 0;
    v_sched RECORD;
    v_pce RECORD;
    v_actor_prof UUID := public.fn_resolve_meeting_actor_profile_id(p_user_id, p_institute_id);
    v_is_corp BOOLEAN := public.fn_is_corporate_org(p_institute_id);
    v_allow_share BOOLEAN;
BEGIN
    IF p_user_id IS NULL OR p_institute_id IS NULL THEN
        RETURN jsonb_build_object('authorized', FALSE, 'http_status', 401, 'error', 'Authentication and organization context required.');
    END IF;

    IF v_ref = '' THEN
        RETURN jsonb_build_object('authorized', FALSE, 'http_status', 404, 'error', 'Invalid meeting link or code.');
    END IF;

    SELECT
        lc.*,
        COALESCE(s.name, CASE WHEN v_is_corp THEN 'General Sync' ELSE 'General' END) AS subject_name,
        COALESCE(s.icon, CASE WHEN v_is_corp THEN '💼' ELSE '📚' END) AS subject_icon,
        COALESCE(ac.name, '') AS class_name,
        COALESCE(sec.name, '') AS section_name,
        COALESCE(NULLIF(TRIM(CONCAT_WS(' - ', ac.name, NULLIF(sec.name, ''))), ''), NULLIF(TRIM(lc.target_class), ''), CASE WHEN v_is_corp THEN 'Operations & Strategy' ELSE 'General Class' END) AS resolved_class_section,
        COALESCE(NULLIF(TRIM(pu.full_name), ''), p.full_name, CASE WHEN v_is_corp THEN 'Meeting Host' ELSE 'Instructor' END) AS teacher_name,
        COALESCE(NULLIF(TRIM(pu.designation), ''), p.role, CASE WHEN v_is_corp THEN 'Organizer' ELSE 'teacher' END) AS teacher_role
    INTO v_lc
    FROM public.live_classes lc
    LEFT JOIN public.subjects s ON s.id = lc.subject_id
    LEFT JOIN public.academic_classes ac ON ac.id = lc.class_id
    LEFT JOIN public.academic_sections sec ON sec.id = lc.section_id
    LEFT JOIN public.profiles p ON p.id = lc.teacher_id
    LEFT JOIN public.platform_users pu ON (pu.id = lc.teacher_id OR (p.email IS NOT NULL AND LOWER(pu.email) = LOWER(p.email)))
    WHERE (
        (v_ref ~ '^[0-9a-fA-F-]{36}$' AND lc.id = v_ref::UUID)
        OR LOWER(COALESCE(lc.room_code, '')) = LOWER(v_ref)
        OR LOWER(public.fn_extract_meeting_ref(lc.meeting_link)) = LOWER(v_ref)
    )
    ORDER BY (lc.institute_id = p_institute_id) DESC, lc.updated_at DESC NULLS LAST
    LIMIT 1;

    IF v_lc.id IS NOT NULL AND v_lc.institute_id IS DISTINCT FROM p_institute_id THEN
        RETURN jsonb_build_object('authorized', FALSE, 'http_status', 403, 'error', 'Access denied: Outside organization users cannot join this meeting.');
    END IF;

    IF v_lc.id IS NULL THEN
        SELECT sch.* INTO v_sched
        FROM public.schedules sch
        WHERE sch.deleted_at IS NULL
          AND (LOWER(COALESCE(public.fn_extract_meeting_ref(sch.virtual_meeting_url), '')) = LOWER(v_ref)
               OR (v_ref ~ '^[0-9a-fA-F-]{36}$' AND sch.id = v_ref::UUID))
        ORDER BY (sch.institute_id = p_institute_id) DESC, sch.updated_at DESC NULLS LAST
        LIMIT 1;

        IF v_sched.id IS NOT NULL THEN
            IF v_sched.institute_id IS DISTINCT FROM p_institute_id THEN
                RETURN jsonb_build_object('authorized', FALSE, 'http_status', 403, 'error', 'Access denied: Outside organization users cannot join this meeting.');
            END IF;
            PERFORM public.sp_sync_schedule_to_live_class(v_sched.id, p_institute_id, p_user_id);
        ELSE
            SELECT e.* INTO v_pce
            FROM public.platform_calendar_events e
            WHERE e.deleted_at IS NULL
              AND (LOWER(COALESCE(public.fn_extract_meeting_ref(e.meeting_url), '')) = LOWER(v_ref)
                   OR (v_ref ~ '^[0-9a-fA-F-]{36}$' AND e.id = v_ref::UUID))
            ORDER BY (e.target_institute_id = p_institute_id) DESC, e.updated_at DESC NULLS LAST
            LIMIT 1;

            IF v_pce.id IS NULL THEN
                RETURN jsonb_build_object('authorized', FALSE, 'http_status', 404, 'error', 'Meeting not found.');
            END IF;
            IF v_pce.target_institute_id IS DISTINCT FROM p_institute_id THEN
                RETURN jsonb_build_object('authorized', FALSE, 'http_status', 403, 'error', 'Access denied: Outside organization users cannot join this meeting.');
            END IF;
            PERFORM public.sp_sync_schedule_to_live_class(v_pce.id, p_institute_id, p_user_id);
        END IF;

        SELECT
            lc.*,
            COALESCE(s.name, CASE WHEN v_is_corp THEN 'General Sync' ELSE 'General' END) AS subject_name,
            COALESCE(s.icon, CASE WHEN v_is_corp THEN '💼' ELSE '📚' END) AS subject_icon,
            COALESCE(ac.name, '') AS class_name,
            COALESCE(sec.name, '') AS section_name,
            COALESCE(NULLIF(TRIM(CONCAT_WS(' - ', ac.name, NULLIF(sec.name, ''))), ''), NULLIF(TRIM(lc.target_class), ''), CASE WHEN v_is_corp THEN 'Operations & Strategy' ELSE 'General Class' END) AS resolved_class_section,
            COALESCE(NULLIF(TRIM(pu.full_name), ''), p.full_name, 'Organizer') AS teacher_name,
            COALESCE(NULLIF(TRIM(pu.designation), ''), p.role, CASE WHEN v_is_corp THEN 'Organizer' ELSE 'teacher' END) AS teacher_role
        INTO v_lc
        FROM public.live_classes lc
        LEFT JOIN public.subjects s ON s.id = lc.subject_id
        LEFT JOIN public.academic_classes ac ON ac.id = lc.class_id
        LEFT JOIN public.academic_sections sec ON sec.id = lc.section_id
        LEFT JOIN public.profiles p ON p.id = lc.teacher_id
        LEFT JOIN public.platform_users pu ON (pu.id = lc.teacher_id OR (p.email IS NOT NULL AND LOWER(pu.email) = LOWER(p.email)))
        WHERE lc.schedule_id = COALESCE(v_sched.id, v_pce.id)
        LIMIT 1;
    END IF;

    IF v_lc.id IS NULL THEN
        RETURN jsonb_build_object('authorized', FALSE, 'http_status', 404, 'error', 'Meeting not found.');
    END IF;

    IF v_lc.institute_id IS DISTINCT FROM p_institute_id THEN
        RETURN jsonb_build_object('authorized', FALSE, 'http_status', 403, 'error', 'Access denied: Outside organization users cannot join this meeting.');
    END IF;

    IF v_lc.schedule_id IS NOT NULL AND (
        EXISTS (SELECT 1 FROM public.schedules sch_del WHERE sch_del.id = v_lc.schedule_id AND sch_del.deleted_at IS NOT NULL)
        OR EXISTS (SELECT 1 FROM public.platform_calendar_events pce_del WHERE pce_del.id = v_lc.schedule_id AND pce_del.deleted_at IS NOT NULL)
    ) THEN
        RETURN jsonb_build_object('authorized', FALSE, 'http_status', 404, 'error', 'This meeting has been deleted.');
    END IF;

    IF LOWER(COALESCE(v_lc.status, '')) = 'cancelled' THEN
        RETURN jsonb_build_object('authorized', FALSE, 'http_status', 403, 'error', 'This meeting has been cancelled.');
    END IF;

    IF v_lc.schedule_id IS NOT NULL THEN
        SELECT COALESCE(
            (SELECT LOWER(COALESCE(sch.visibility, '')) FROM public.schedules sch WHERE sch.id = v_lc.schedule_id AND sch.deleted_at IS NULL LIMIT 1),
            (SELECT LOWER(COALESCE(e.visibility, '')) FROM public.platform_calendar_events e WHERE e.id = v_lc.schedule_id AND e.deleted_at IS NULL LIMIT 1),
            ''
        ) INTO v_vis;
    END IF;

    v_is_host := (v_lc.teacher_id IS NOT NULL AND v_lc.teacher_id IN (p_user_id, v_actor_prof))
                 OR (v_lc.created_by IS NOT NULL AND v_lc.created_by IN (p_user_id, v_actor_prof));
    v_is_co_host := (v_lc.co_host_id IS NOT NULL AND v_lc.co_host_id IN (p_user_id, v_actor_prof));

    IF NOT v_is_co_host AND EXISTS (
        SELECT 1 FROM public.live_class_participants lcp
        WHERE lcp.live_class_id = v_lc.id
          AND lcp.leave_time IS NULL
          AND lcp.user_id IN (p_user_id, v_actor_prof)
          AND LOWER(TRIM(COALESCE(NULLIF(lcp.participant_role, ''), lcp.role, ''))) IN ('co_host', 'co-host', 'cohost')
    ) THEN
        v_is_co_host := TRUE;
    END IF;

    IF NOT v_is_host AND EXISTS (
        SELECT 1 FROM public.live_class_participants lcp
        WHERE lcp.live_class_id = v_lc.id
          AND lcp.leave_time IS NULL
          AND lcp.user_id IN (p_user_id, v_actor_prof)
          AND LOWER(TRIM(COALESCE(NULLIF(lcp.participant_role, ''), lcp.role, ''))) = 'host'
    ) THEN
        v_is_host := TRUE;
    END IF;

    IF v_role IN ('admin', 'super_admin', 'superadmin', 'owner', 'company_owner', 'platform_owner', 'director', 'principal', 'academic_admin', 'teacher_admin', 'partner_owner', 'partner_admin') THEN
        v_authorized := TRUE;
        v_is_host := v_is_host OR (p_start_if_host AND (v_lc.teacher_id IS NULL OR v_lc.teacher_id IN (p_user_id, v_actor_prof)));
    ELSIF v_role IN ('teacher', 'staff', 'manager', 'organizer') THEN
        IF p_start_if_host AND (v_is_host OR v_is_co_host) THEN
            v_is_host := TRUE;
        END IF;
        IF v_vis != 'private' OR v_is_host OR v_is_co_host THEN
            v_authorized := TRUE;
        ELSIF v_lc.schedule_id IS NOT NULL AND public.fn_is_user_invited_to_meeting('schedules', v_lc.schedule_id, p_user_id, v_lc.teacher_id, v_lc.co_host_id, v_lc.created_by) THEN
            v_authorized := TRUE;
        END IF;
    ELSE
        IF v_vis != 'private' OR v_is_host OR v_is_co_host THEN
            v_authorized := TRUE;
        ELSIF v_lc.schedule_id IS NOT NULL AND public.fn_is_user_invited_to_meeting('schedules', v_lc.schedule_id, p_user_id, v_lc.teacher_id, v_lc.co_host_id, v_lc.created_by) THEN
            v_authorized := TRUE;
        END IF;
    END IF;

    IF NOT v_authorized THEN
        RETURN jsonb_build_object('authorized', FALSE, 'http_status', 403, 'error', 'Access denied: This meeting is private and restricted to invited participants.');
    END IF;

    v_curr_status := LOWER(TRIM(COALESCE(v_lc.status, 'scheduled')));
    v_is_live := COALESCE(v_lc.is_live, FALSE) OR (v_curr_status = 'live');

    IF p_start_if_host AND (v_is_host OR v_is_co_host) AND v_curr_status IN ('scheduled', 'upcoming', 'recorded', 'completed') THEN
        UPDATE public.live_classes
        SET status = 'live',
            is_live = TRUE,
            actual_start_at = COALESCE(actual_start_at, NOW()),
            actual_end_at = NULL,
            updated_at = NOW()
        WHERE id = v_lc.id AND institute_id = p_institute_id;
        v_curr_status := 'live';
        v_is_live := TRUE;
    END IF;

    IF v_is_corp AND COALESCE(v_lc.allow_student_share, FALSE) = FALSE THEN
        UPDATE public.live_classes SET allow_student_share = TRUE WHERE id = v_lc.id;
        v_allow_share := TRUE;
    ELSE
        v_allow_share := COALESCE(v_lc.allow_student_share, v_is_corp);
    END IF;

    IF v_actor_prof IS NOT NULL THEN
        PERFORM public.sp_register_live_class_participant(
            v_lc.id,
            v_actor_prof,
            p_institute_id,
            CASE WHEN v_is_host THEN 'host' WHEN v_is_co_host THEN 'co_host' ELSE v_role END
        );
    END IF;

    SELECT COUNT(*) INTO v_active_count
    FROM public.live_class_participants
    WHERE live_class_id = v_lc.id AND leave_time IS NULL;

    UPDATE public.live_classes
    SET viewer_count = GREATEST(v_active_count, 1),
        updated_at = NOW()
    WHERE id = v_lc.id;

    v_room_code := NULLIF(TRIM(COALESCE(v_lc.room_code, '')), '');
    IF v_room_code IS NULL THEN
        v_room_code := public.fn_generate_unique_meet_code();
        UPDATE public.live_classes SET room_code = v_room_code, updated_at = NOW() WHERE id = v_lc.id;
    END IF;

    v_meeting_link := NULLIF(TRIM(COALESCE(v_lc.meeting_link, '')), '');
    IF v_meeting_link IS NULL OR LOWER(v_meeting_link) LIKE '%meet.edushamiit.com%' THEN
        v_meeting_link := '/meet/' || v_room_code;
    END IF;

    RETURN jsonb_build_object(
        'authorized', TRUE,
        'http_status', 200,
        'is_host', v_is_host,
        'is_co_host', v_is_co_host,
        'can_record', (v_is_host OR v_is_co_host),
        'live_class_id', v_lc.id,
        'room_code', v_room_code,
        'session', jsonb_build_object(
            'id', v_lc.id,
            'title', COALESCE(v_lc.title, CASE WHEN v_is_corp THEN 'Team Meeting' ELSE 'Live Class Session' END),
            'description', COALESCE(v_lc.description, ''),
            'subject', COALESCE(v_lc.subject_name, 'General Sync'),
            'subject_icon', COALESCE(v_lc.subject_icon, CASE WHEN v_is_corp THEN '💼' ELSE '📚' END),
            'class_name', COALESCE(v_lc.class_name, ''),
            'section_name', COALESCE(v_lc.section_name, ''),
            'class_section', COALESCE(v_lc.resolved_class_section, CASE WHEN v_is_corp THEN 'Operations & Strategy' ELSE 'General Class' END),
            'teacher_id', v_lc.teacher_id,
            'co_host_id', v_lc.co_host_id,
            'teacher_name', COALESCE(v_lc.teacher_name, CASE WHEN v_is_corp THEN 'Meeting Host' ELSE 'Instructor' END),
            'teacher_role', COALESCE(v_lc.teacher_role, CASE WHEN v_is_corp THEN 'Organizer' ELSE 'teacher' END),
            'duration_minutes', COALESCE(v_lc.duration_minutes, 45),
            'status', CASE WHEN v_is_live THEN 'Live' ELSE INITCAP(v_curr_status) END,
            'is_live', v_is_live,
            'recording_status', COALESCE(v_lc.recording_status, 'IDLE'),
            'recording_enabled', COALESCE(v_lc.recording_enabled, TRUE),
            'room_code', v_room_code,
            'meeting_link', v_meeting_link,
            'viewer_count', GREATEST(v_active_count, COALESCE(v_lc.viewer_count, 0), 1),
            'max_participants', COALESCE(v_lc.max_participants, 1),
            'allow_student_mic', COALESCE(v_lc.allow_student_mic, TRUE),
            'allow_student_cam', COALESCE(v_lc.allow_student_cam, TRUE),
            'allow_student_share', v_allow_share,
            'allow_chat', COALESCE(v_lc.allow_chat, TRUE),
            'allow_reactions', COALESCE(v_lc.allow_reactions, TRUE),
            'waiting_room_enabled', COALESCE(v_lc.waiting_room_enabled, FALSE)
        )
    );
END;
$$;
