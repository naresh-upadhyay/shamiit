-- ============================================================================
-- Migration 129: Security Hardening, Vault session_user Guard, Missing RLS,
-- SECURITY DEFINER search_path Enforcement, Guest Secret Verification,
-- Meeting Lock / Waiting-Room Enforcement & Real Engagement Telemetry
-- ============================================================================

-- 1. Schema migrations checksum tracking support
ALTER TABLE public.schema_migrations
    ADD COLUMN IF NOT EXISTS checksum TEXT;

-- 2. Fix Vault SECURITY DEFINER RPCs: check session_user (caller) rather than current_user (owner)
CREATE OR REPLACE FUNCTION public.get_all_decrypted_secrets()
RETURNS TABLE(
    secret_id uuid,
    name text,
    secret_key_name text,
    decrypted_value text,
    scope text,
    user_id uuid
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $$
BEGIN
    IF session_user NOT IN ('postgres', 'service_role', 'supabase_admin')
       AND COALESCE(auth.role(), '') <> 'service_role' THEN
        RAISE EXCEPTION 'Forbidden: vault access is restricted to service_role' USING ERRCODE = '42501';
    END IF;

    RETURN QUERY
    SELECT
        ds.id AS secret_id,
        ds.name,
        COALESCE(m.secret_key_name, ds.name) AS secret_key_name,
        ds.decrypted_secret AS decrypted_value,
        COALESCE(m.scope, 'global') AS scope,
        m.user_id
    FROM vault.decrypted_secrets ds
    LEFT JOIN public.vault_secret_metadata m ON ds.id = m.secret_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.get_vault_secret_value(secret_id uuid)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $$
DECLARE
    val text;
BEGIN
    IF session_user NOT IN ('postgres', 'service_role', 'supabase_admin')
       AND COALESCE(auth.role(), '') <> 'service_role' THEN
        RAISE EXCEPTION 'Forbidden: vault access is restricted to service_role' USING ERRCODE = '42501';
    END IF;
    SELECT decrypted_secret INTO val FROM vault.decrypted_secrets WHERE id = secret_id;
    RETURN val;
END;
$$;

CREATE OR REPLACE FUNCTION public.get_vault_secret_version_value(version_id uuid)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $$
DECLARE
    val text;
BEGIN
    IF session_user NOT IN ('postgres', 'service_role', 'supabase_admin')
       AND COALESCE(auth.role(), '') <> 'service_role' THEN
        RAISE EXCEPTION 'Forbidden: vault access is restricted to service_role' USING ERRCODE = '42501';
    END IF;
    SELECT secret_value INTO val FROM public.vault_secret_versions WHERE id = version_id;
    RETURN val;
END;
$$;

CREATE OR REPLACE FUNCTION public.get_smart_secret_value(
    p_secret_name text,
    p_user_id uuid DEFAULT NULL::uuid
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $$
DECLARE
    sec_val text;
BEGIN
    IF session_user NOT IN ('postgres', 'service_role', 'supabase_admin')
       AND COALESCE(auth.role(), '') <> 'service_role' THEN
        RAISE EXCEPTION 'Forbidden: vault access is restricted to service_role' USING ERRCODE = '42501';
    END IF;

    IF p_user_id IS NOT NULL THEN
        SELECT ds.decrypted_secret INTO sec_val
        FROM vault.decrypted_secrets ds
        JOIN public.vault_secret_metadata m ON ds.id = m.secret_id
        WHERE m.user_id = p_user_id
          AND m.scope = 'individual'
          AND (m.secret_key_name = p_secret_name OR ds.name = p_secret_name)
          AND m.status = 'Active'
        LIMIT 1;
        IF sec_val IS NOT NULL AND sec_val <> '' THEN
            RETURN sec_val;
        END IF;
    END IF;

    SELECT ds.decrypted_secret INTO sec_val
    FROM vault.decrypted_secrets ds
    JOIN public.vault_secret_metadata m ON ds.id = m.secret_id
    WHERE m.scope = 'global'
      AND (m.secret_key_name = p_secret_name OR ds.name = p_secret_name)
      AND m.status = 'Active'
    LIMIT 1;

    IF sec_val IS NULL THEN
        SELECT decrypted_secret INTO sec_val FROM vault.decrypted_secrets WHERE name = p_secret_name LIMIT 1;
    END IF;
    RETURN sec_val;
END;
$$;

REVOKE ALL ON FUNCTION public.get_all_decrypted_secrets() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.get_vault_secret_value(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.get_vault_secret_version_value(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.get_smart_secret_value(text, uuid) FROM PUBLIC, anon, authenticated;

-- 3. Enable RLS + service_role policies (and tenant SELECT where applicable) on all remaining uncovered public tables
DO $$
DECLARE
    tbl TEXT;
    target_tables TEXT[] := ARRAY[
        'document_comments',
        'notification_read_receipts',
        'platform_calendar_revisions',
        'subscription_coupon_redemptions',
        'subscription_coupons',
        'subscription_plan_student_tiers',
        'docker_container_resource_configs',
        'public_website_configs'
    ];
    has_inst BOOLEAN;
BEGIN
    FOREACH tbl IN ARRAY target_tables LOOP
        IF to_regclass(format('public.%I', tbl)) IS NOT NULL THEN
            EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY;', tbl);
            EXECUTE format('DROP POLICY IF EXISTS %I ON public.%I;', 'sr_full_' || tbl, tbl);
            EXECUTE format(
                'CREATE POLICY %I ON public.%I FOR ALL TO service_role USING (true) WITH CHECK (true);',
                'sr_full_' || tbl,
                tbl
            );
            SELECT EXISTS (
                SELECT 1 FROM information_schema.columns
                WHERE table_schema = 'public' AND table_name = tbl AND column_name = 'institute_id'
            ) INTO has_inst;
            IF has_inst THEN
                EXECUTE format('DROP POLICY IF EXISTS %I ON public.%I;', 'tenant_read_' || tbl, tbl);
                EXECUTE format(
                    'CREATE POLICY %I ON public.%I FOR SELECT TO authenticated USING (institute_id IS NOT NULL AND institute_id::text = public.get_user_institute_id(auth.uid())::text);',
                    'tenant_read_' || tbl,
                    tbl
                );
            END IF;
        END IF;
    END LOOP;
END $$;

-- 4. Guest secret hash verification + Waiting-room/Approval tracking columns
ALTER TABLE public.live_class_guest_requests
    ADD COLUMN IF NOT EXISTS guest_secret_hash TEXT;

ALTER TABLE public.live_class_participants
    ADD COLUMN IF NOT EXISTS approval_status VARCHAR(50) DEFAULT 'APPROVED';

CREATE OR REPLACE FUNCTION public.sp_set_guest_request_secret_hash(
    p_request_id uuid,
    p_secret_hash text
)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $$
BEGIN
    UPDATE public.live_class_guest_requests
    SET guest_secret_hash = NULLIF(TRIM(p_secret_hash), '')
    WHERE id = p_request_id;
    RETURN FOUND;
END;
$$;

-- 5. Compute real live engagement metrics from DB interactions (replaces hardcoded 90/85/60)
CREATE OR REPLACE FUNCTION public.fn_compute_live_class_engagement(
    p_session_id uuid,
    p_viewer_count integer,
    p_max_participants integer,
    p_q_count integer,
    p_is_live boolean
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $$
DECLARE
    v_chat_users INT := 0;
    v_q_users INT := 0;
    v_poll_voters INT := 0;
    v_poll_total_votes INT := 0;
    v_unmuted_or_cam INT := 0;
    v_wb_users INT := 0;
    v_denom INT := GREATEST(COALESCE(p_viewer_count, 0), 1);
    v_max INT := GREATEST(COALESCE(p_max_participants, 1), 1);
    v_att_pct INT := 0;
    v_interaction_pct INT := 0;
    v_poll_pct INT := 0;
    v_focus_pct INT := 0;
    v_overall INT := 0;
BEGIN
    IF p_session_id IS NULL OR NOT COALESCE(p_is_live, FALSE) OR COALESCE(p_viewer_count, 0) <= 0 THEN
        RETURN jsonb_build_object(
            'overall_score', 0,
            'active_participants_pct', 0,
            'interaction_pct', 0,
            'poll_response_pct', 0,
            'content_focus_pct', 0,
            'attendance_rate', 0,
            'attention_score', 0,
            'poll_participation', 0,
            'questions_count', COALESCE(p_q_count, 0)
        );
    END IF;

    SELECT COUNT(DISTINCT sender_id) INTO v_chat_users
    FROM public.live_class_chats
    WHERE live_class_id = p_session_id;

    SELECT COUNT(DISTINCT author_id) INTO v_q_users
    FROM public.live_class_questions
    WHERE session_id = p_session_id AND author_id IS NOT NULL;

    SELECT COUNT(DISTINCT pr.user_id) INTO v_poll_voters
    FROM public.live_class_poll_responses pr
    JOIN public.live_class_polls pl ON pl.id = pr.poll_id
    WHERE pl.session_id = p_session_id;

    SELECT COALESCE(SUM(total_votes), 0) INTO v_poll_total_votes
    FROM public.live_class_polls
    WHERE session_id = p_session_id;

    SELECT COUNT(*) INTO v_unmuted_or_cam
    FROM public.live_class_participants
    WHERE live_class_id = p_session_id
      AND leave_time IS NULL
      AND (COALESCE(is_mic_muted, TRUE) = FALSE OR COALESCE(is_cam_off, TRUE) = FALSE OR COALESCE(is_hand_raised, FALSE) = TRUE);

    v_att_pct := LEAST(100, ROUND((p_viewer_count::NUMERIC / v_max::NUMERIC) * 100)::INT);
    v_interaction_pct := LEAST(100, ROUND((GREATEST(v_chat_users + v_q_users, 0)::NUMERIC / v_denom::NUMERIC) * 100)::INT);
    v_poll_pct := CASE
        WHEN v_poll_total_votes > 0 THEN LEAST(100, ROUND((GREATEST(v_poll_voters, 1)::NUMERIC / v_denom::NUMERIC) * 100)::INT)
        ELSE 0
    END;
    v_focus_pct := LEAST(100, ROUND((GREATEST(v_unmuted_or_cam, CASE WHEN (v_chat_users + v_q_users + v_poll_voters) > 0 THEN 1 ELSE 0 END)::NUMERIC / v_denom::NUMERIC) * 100)::INT);
    v_overall := LEAST(100, ROUND(((v_att_pct * 0.4) + (v_interaction_pct * 0.3) + (v_focus_pct * 0.2) + (v_poll_pct * 0.1)))::INT);

    RETURN jsonb_build_object(
        'overall_score', v_overall,
        'active_participants_pct', v_att_pct,
        'interaction_pct', v_interaction_pct,
        'poll_response_pct', v_poll_pct,
        'content_focus_pct', v_focus_pct,
        'attendance_rate', v_att_pct,
        'attention_score', v_focus_pct,
        'poll_participation', v_poll_pct,
        'questions_count', COALESCE(p_q_count, 0)
    );
END;
$$;

-- 6. Update sp_get_live_class_conduct_session to use fn_compute_live_class_engagement & resolve actor votes
CREATE OR REPLACE FUNCTION public.sp_get_live_class_conduct_session(
    p_institute_id uuid,
    p_user_id uuid,
    p_session_id uuid DEFAULT NULL::uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $$
DECLARE
    v_session_id UUID := p_session_id;
    v_active_session JSONB;
    v_participants JSONB := '[]'::jsonb;
    v_upcoming_classes JSONB := '[]'::jsonb;
    v_questions JSONB := '[]'::jsonb;
    v_active_poll JSONB;
    v_poll_history JSONB := '[]'::jsonb;
    v_whiteboard JSONB;
    v_breakout_rooms JSONB := '[]'::jsonb;
    v_stats JSONB;
    v_engagement JSONB;
    v_waiting_room JSONB := '[]'::jsonb;
    v_live_now INT := 0;
    v_todays_classes INT := 0;
    v_total_live_participants INT := 0;
    v_recording_in_progress INT := 0;
    v_avg_duration INT := 0;
    v_viewer_count INT := 0;
    v_max_participants INT := 1;
    v_today_ist DATE := (NOW() AT TIME ZONE 'Asia/Kolkata')::DATE;
    v_is_session_live BOOLEAN := FALSE;
    v_q_count INT := 0;
    v_is_corp BOOLEAN := public.fn_is_corporate_org(p_institute_id);
    v_actor_prof UUID := public.fn_resolve_meeting_actor_profile_id(p_user_id, p_institute_id);
BEGIN
    IF p_institute_id IS NULL THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Organization context required');
    END IF;

    IF v_session_id IS NULL THEN
        SELECT id INTO v_session_id
        FROM public.live_classes
        WHERE (institute_id = p_institute_id)
          AND (LOWER(COALESCE(status, '')) IN ('live', 'ongoing') OR COALESCE(is_live, FALSE) = TRUE)
        ORDER BY scheduled_at ASC, created_at DESC LIMIT 1;
    END IF;

    IF v_session_id IS NOT NULL THEN
        SELECT (COALESCE(c.is_live, FALSE) OR LOWER(COALESCE(c.status, '')) IN ('live', 'ongoing'))
        INTO v_is_session_live
        FROM public.live_classes c
        WHERE c.id = v_session_id AND (c.institute_id = p_institute_id);

        v_is_session_live := COALESCE(v_is_session_live, FALSE);

        SELECT COALESCE(jsonb_agg(
            jsonb_build_object(
                'id', p.user_id,
                'name', COALESCE(NULLIF(TRIM(pu.full_name), ''), pr.full_name, 'Participant'),
                'role', COALESCE(p.participant_role, NULLIF(TRIM(pu.designation), ''), pr.role, CASE WHEN v_is_corp THEN 'participant' ELSE 'student' END),
                'email', COALESCE(pu.email, pr.email, ''),
                'phone', COALESCE(pu.phone, pr.phone, ''),
                'is_muted', COALESCE(p.is_mic_muted, TRUE),
                'is_video_on', COALESCE(NOT p.is_cam_off, FALSE),
                'is_hand_raised', COALESCE(p.is_hand_raised, FALSE),
                'is_spotlight', COALESCE(p.is_spotlight, FALSE),
                'connection_quality', COALESCE(p.connection_quality, 'excellent'),
                'device_type', 'desktop'
            ) ORDER BY
                CASE WHEN LOWER(COALESCE(p.participant_role, '')) IN ('host', 'super_admin', 'admin', 'teacher', 'platform_owner') THEN 1 WHEN LOWER(COALESCE(p.participant_role, '')) = 'co_host' THEN 2 ELSE 3 END,
                p.join_time ASC
        ), '[]'::jsonb) INTO v_participants
        FROM public.live_class_participants p
        LEFT JOIN public.profiles pr ON pr.id = p.user_id
        LEFT JOIN public.platform_users pu ON (pu.id = p.user_id OR (pr.email IS NOT NULL AND LOWER(pu.email) = LOWER(pr.email)))
        WHERE p.live_class_id = v_session_id AND p.leave_time IS NULL AND COALESCE(p.approval_status, 'APPROVED') = 'APPROVED';

        v_viewer_count := COALESCE(jsonb_array_length(v_participants), 0);

        SELECT CASE
            WHEN c.schedule_id IS NOT NULL AND EXISTS (
                SELECT 1 FROM public.schedule_participants sp WHERE sp.schedule_id = c.schedule_id AND sp.user_id IS NOT NULL
            ) THEN (
                SELECT COUNT(DISTINCT sp.user_id)
                FROM public.schedule_participants sp
                WHERE sp.schedule_id = c.schedule_id AND sp.user_id IS NOT NULL
            )
            WHEN c.max_participants IS NOT NULL AND c.max_participants > 0 THEN c.max_participants
            ELSE public.fn_compute_live_class_targeted_count(c.institute_id, c.schedule_id, c.class_id, c.section_id, c.teacher_id)
        END INTO v_max_participants
        FROM public.live_classes c
        WHERE c.id = v_session_id AND (c.institute_id = p_institute_id);

        v_max_participants := GREATEST(COALESCE(v_max_participants, 1), 1);

        SELECT jsonb_build_object(
            'id', c.id,
            'title', COALESCE(NULLIF(TRIM(c.title), ''), CASE WHEN v_is_corp THEN 'Team Meeting' ELSE 'Class Session' END),
            'description', COALESCE(c.description, ''),
            'subject', COALESCE(NULLIF(TRIM(s.name), ''), NULLIF(TRIM(pce.category), ''), NULLIF(TRIM(sch.category), ''), NULLIF(TRIM(c.title), ''), 'General Sync'),
            'subject_icon', COALESCE(s.icon, CASE WHEN v_is_corp THEN '💼' ELSE '📚' END),
            'class_name', COALESCE(ac.name, CASE WHEN v_is_corp AND LOWER(COALESCE(c.target_class, '')) IN ('general class', 'class 10 - a') THEN pu.department ELSE c.target_class END, ''),
            'section_name', COALESCE(sec.name, ''),
            'class_section', COALESCE(
                NULLIF(TRIM(CONCAT_WS(' - ', ac.name, sec.name)), ''),
                CASE WHEN v_is_corp AND LOWER(COALESCE(c.target_class, '')) IN ('general class', 'class 10 - a') THEN NULL ELSE NULLIF(TRIM(c.target_class), '') END,
                NULLIF(TRIM(pu.department), ''),
                NULLIF(TRIM(p.department), ''),
                CASE WHEN v_is_corp THEN 'Operations & Strategy' ELSE 'General Class' END
            ),
            'teacher_id', c.teacher_id,
            'co_host_id', c.co_host_id,
            'teacher_name', COALESCE(NULLIF(TRIM(pu.full_name), ''), p.full_name, CASE WHEN v_is_corp THEN 'Meeting Host' ELSE 'Instructor' END),
            'teacher_role', CASE WHEN v_is_corp THEN COALESCE(NULLIF(TRIM(pu.designation), ''), 'Host') ELSE COALESCE(p.role, 'teacher') END,
            'scheduled_at', c.scheduled_at,
            'duration_minutes', COALESCE(c.duration_minutes, 0),
            'status', COALESCE(c.status, 'scheduled'),
            'is_live', v_is_session_live,
            'recording_status', COALESCE(c.recording_status, 'IDLE'),
            'recording_enabled', COALESCE(c.recording_enabled, FALSE),
            'room_code', COALESCE(c.room_code, ''),
            'meeting_link', COALESCE(c.meeting_link, ''),
            'viewer_count', v_viewer_count,
            'max_participants', v_max_participants,
            'allow_student_share', COALESCE(c.allow_student_share, FALSE),
            'allow_student_mic', COALESCE(c.allow_student_mic, TRUE),
            'allow_student_cam', COALESCE(c.allow_student_cam, TRUE),
            'allow_chat', COALESCE(c.allow_chat, TRUE),
            'allow_reactions', COALESCE(c.allow_reactions, TRUE),
            'waiting_room_enabled', COALESCE(c.waiting_room_enabled, FALSE),
            'is_locked', COALESCE(c.is_locked, FALSE)
        ) INTO v_active_session
        FROM public.live_classes c
        LEFT JOIN public.academic_classes ac ON ac.id = c.class_id
        LEFT JOIN public.academic_sections sec ON sec.id = c.section_id
        LEFT JOIN public.subjects s ON s.id = c.subject_id
        LEFT JOIN public.schedules sch ON sch.id = c.schedule_id
        LEFT JOIN public.platform_calendar_events pce ON pce.id = c.schedule_id
        LEFT JOIN public.profiles p ON p.id = c.teacher_id
        LEFT JOIN public.platform_users pu ON (pu.id = c.teacher_id OR (p.email IS NOT NULL AND LOWER(pu.email) = LOWER(p.email)))
        WHERE c.id = v_session_id AND (c.institute_id = p_institute_id);
    END IF;

    SELECT COUNT(*) INTO v_live_now
    FROM public.live_classes
    WHERE (institute_id = p_institute_id)
      AND (LOWER(COALESCE(status, '')) IN ('live', 'ongoing') OR COALESCE(is_live, FALSE) = TRUE);

    SELECT COUNT(*) INTO v_todays_classes
    FROM public.live_classes c
    WHERE (c.institute_id = p_institute_id)
      AND COALESCE(LOWER(c.status), 'scheduled') != 'cancelled'
      AND ((c.scheduled_at AT TIME ZONE 'Asia/Kolkata')::DATE = v_today_ist OR (c.created_at AT TIME ZONE 'Asia/Kolkata')::DATE = v_today_ist);

    SELECT COALESCE(COUNT(DISTINCT p.user_id), 0) INTO v_total_live_participants
    FROM public.live_class_participants p
    JOIN public.live_classes c ON c.id = p.live_class_id
    WHERE (c.institute_id = p_institute_id)
      AND (LOWER(COALESCE(c.status, '')) IN ('live', 'ongoing') OR COALESCE(c.is_live, FALSE) = TRUE)
      AND p.leave_time IS NULL;

    SELECT COUNT(*) INTO v_recording_in_progress
    FROM public.live_classes
    WHERE (institute_id = p_institute_id)
      AND (LOWER(COALESCE(status, '')) IN ('live', 'ongoing') OR COALESCE(is_live, FALSE) = TRUE)
      AND (recording_enabled = TRUE OR recording_status IN ('RECORDING', 'ACTIVE'));

    IF COALESCE(v_live_now, 0) > 0 OR COALESCE(v_todays_classes, 0) > 0 THEN
        SELECT COALESCE(ROUND(AVG(duration_minutes)), 0) INTO v_avg_duration
        FROM public.live_classes
        WHERE (institute_id = p_institute_id)
          AND duration_minutes > 0
          AND ((scheduled_at AT TIME ZONE 'Asia/Kolkata')::DATE = v_today_ist OR LOWER(COALESCE(status, '')) IN ('live', 'ongoing') OR COALESCE(is_live, FALSE) = TRUE);
    END IF;

    v_stats := jsonb_build_object(
        'live_now', COALESCE(v_live_now, 0),
        'todays_classes', COALESCE(v_todays_classes, 0),
        'total_live_participants', COALESCE(v_total_live_participants, 0),
        'recording_in_progress', COALESCE(v_recording_in_progress, 0),
        'avg_class_duration_mins', COALESCE(v_avg_duration, 0),
        'class_quality_label', CASE WHEN COALESCE(v_live_now, 0) > 0 THEN 'SFU Active' ELSE 'Standby' END,
        'system_status_label', 'Online'
    );

    SELECT COALESCE(jsonb_agg(
        jsonb_build_object(
            'id', c.id,
            'subject', COALESCE(NULLIF(TRIM(s.name), ''), NULLIF(TRIM(pce.category), ''), NULLIF(TRIM(sch.category), ''), c.title),
            'class_section', COALESCE(
                NULLIF(TRIM(CONCAT_WS(' - ', ac.name, sec.name)), ''),
                CASE WHEN v_is_corp AND LOWER(COALESCE(c.target_class, '')) IN ('general class', 'class 10 - a') THEN NULL ELSE NULLIF(TRIM(c.target_class), '') END,
                CASE WHEN v_is_corp THEN 'Operations & Strategy' ELSE 'General Class' END
            ),
            'time_range', TO_CHAR(c.scheduled_at AT TIME ZONE 'Asia/Kolkata', 'HH12:MI AM') || ' - ' || TO_CHAR((c.scheduled_at + (COALESCE(c.duration_minutes, 45) || ' minutes')::INTERVAL) AT TIME ZONE 'Asia/Kolkata', 'HH12:MI AM'),
            'status', COALESCE(c.status, 'upcoming'),
            'action_label', CASE WHEN LOWER(COALESCE(c.status, '')) IN ('live', 'ongoing') OR c.is_live = TRUE THEN 'Join' ELSE 'Scheduled' END,
            'title', c.title
        ) ORDER BY c.scheduled_at ASC
    ), '[]'::jsonb) INTO v_upcoming_classes
    FROM public.live_classes c
    LEFT JOIN public.academic_classes ac ON ac.id = c.class_id
    LEFT JOIN public.academic_sections sec ON sec.id = c.section_id
    LEFT JOIN public.subjects s ON s.id = c.subject_id
    LEFT JOIN public.schedules sch ON sch.id = c.schedule_id
    LEFT JOIN public.platform_calendar_events pce ON pce.id = c.schedule_id
    WHERE (c.institute_id = p_institute_id)
      AND LOWER(COALESCE(c.status, 'upcoming')) NOT IN ('completed', 'recorded', 'cancelled')
      AND ((c.scheduled_at AT TIME ZONE 'Asia/Kolkata')::DATE >= v_today_ist OR LOWER(COALESCE(c.status, '')) IN ('live', 'ongoing') OR COALESCE(c.is_live, FALSE) = TRUE)
    LIMIT 6;

    IF v_session_id IS NOT NULL THEN
        SELECT COALESCE(jsonb_agg(
            jsonb_build_object(
                'id', q.id,
                'author_id', q.author_id,
                'author', CASE
                    WHEN q.is_anonymous THEN 'Anonymous Participant'
                    WHEN pr.full_name IS NOT NULL AND pr.full_name <> '' THEN pr.full_name
                    WHEN q.author_name IS NOT NULL AND q.author_name <> '' AND q.author_name <> 'Student' THEN q.author_name
                    ELSE 'Participant'
                END,
                'author_role', COALESCE(pr.role, q.author_role, CASE WHEN v_is_corp THEN 'participant' ELSE 'student' END),
                'author_email', COALESCE(pr.email, ''),
                'author_phone', COALESCE(pr.phone, ''),
                'question', q.question,
                'upvotes', q.upvotes_count,
                'has_upvoted', EXISTS(SELECT 1 FROM public.live_class_question_votes v WHERE v.question_id = q.id AND v.user_id IN (p_user_id, v_actor_prof)),
                'status', q.status,
                'answered', (q.status = 'ANSWERED' OR jsonb_array_length(COALESCE(q.answers, '[]'::jsonb)) > 0),
                'answer', q.answer,
                'answers', CASE
                    WHEN q.answers IS NOT NULL AND jsonb_array_length(q.answers) > 0 THEN q.answers
                    WHEN q.answer IS NOT NULL THEN jsonb_build_array(jsonb_build_object(
                        'id', 'legacy_' || q.id::TEXT,
                        'author_id', q.answered_by::TEXT,
                        'author_name', COALESCE(ans_pr.full_name, CASE WHEN v_is_corp THEN 'Host' ELSE 'Teacher' END),
                        'author_role', COALESCE(ans_pr.role, CASE WHEN v_is_corp THEN 'Host' ELSE 'Teacher' END),
                        'author_email', ans_pr.email,
                        'author_phone', ans_pr.phone,
                        'answer', q.answer,
                        'created_at', q.answered_at
                    ))
                    ELSE '[]'::jsonb
                END,
                'answered_at', q.answered_at,
                'is_pinned', q.is_pinned,
                'created_at', q.created_at
            ) ORDER BY q.is_pinned DESC, q.upvotes_count DESC, q.created_at DESC
        ), '[]'::jsonb) INTO v_questions
        FROM public.live_class_questions q
        LEFT JOIN public.profiles pr ON pr.id = q.author_id
        LEFT JOIN public.profiles ans_pr ON ans_pr.id = q.answered_by
        WHERE q.session_id = v_session_id;

        SELECT jsonb_build_object(
            'id', p.id,
            'title', p.title,
            'question', p.question,
            'poll_type', p.poll_type,
            'status', p.status,
            'options', p.options,
            'total_votes', p.total_votes,
            'correct_option_id', p.correct_option_id,
            'created_at', p.created_at
        ) INTO v_active_poll
        FROM public.live_class_polls p
        WHERE p.session_id = v_session_id AND p.status IN ('ACTIVE', 'PAUSED')
        ORDER BY p.created_at DESC LIMIT 1;

        SELECT COALESCE(jsonb_agg(
            jsonb_build_object(
                'id', p.id,
                'title', p.title,
                'question', p.question,
                'poll_type', p.poll_type,
                'status', p.status,
                'options', p.options,
                'total_votes', p.total_votes,
                'correct_option_id', p.correct_option_id,
                'created_at', p.created_at
            ) ORDER BY p.created_at DESC
        ), '[]'::jsonb) INTO v_poll_history
        FROM public.live_class_polls p
        WHERE p.session_id = v_session_id;

        SELECT jsonb_build_object(
            'id', wb.id,
            'canvas_data', wb.canvas_data,
            'teacher_only_mode', wb.teacher_only_mode
        ) INTO v_whiteboard
        FROM public.live_class_whiteboards wb
        WHERE wb.session_id = v_session_id
        ORDER BY wb.updated_at DESC LIMIT 1;

        SELECT COALESCE(jsonb_agg(
            jsonb_build_object(
                'id', br.id,
                'name', br.room_name,
                'participant_count', COALESCE(jsonb_array_length(br.assigned_participants), 0),
                'max_participants', br.capacity,
                'status', br.status,
                'duration_minutes', br.duration_minutes
            ) ORDER BY br.room_name ASC
        ), '[]'::jsonb) INTO v_breakout_rooms
        FROM public.live_class_breakout_rooms br
        WHERE br.session_id = v_session_id AND br.status = 'READY';

        SELECT COALESCE(jsonb_agg(
            jsonb_build_object(
                'request_id', gr.id,
                'guest_id', gp.id,
                'name', gp.display_name,
                'email', COALESCE(gp.email, ''),
                'organization', COALESCE(gp.organization, 'External Guest'),
                'purpose', COALESCE(gp.purpose, 'Guest Speaker'),
                'request_status', gr.request_status,
                'requested_at', gr.requested_at
            ) ORDER BY gr.requested_at ASC
        ), '[]'::jsonb) INTO v_waiting_room
        FROM public.live_class_guest_requests gr
        JOIN public.live_class_guest_participants gp ON gp.id = gr.guest_id
        WHERE gr.session_id = v_session_id AND UPPER(gr.request_status) = 'PENDING';
    END IF;

    v_q_count := COALESCE(jsonb_array_length(v_questions), 0);
    v_engagement := public.fn_compute_live_class_engagement(
        v_session_id, v_viewer_count, v_max_participants, v_q_count, v_is_session_live
    );

    RETURN jsonb_build_object(
        'active_session', v_active_session,
        'stats', v_stats,
        'participants', v_participants,
        'upcoming_classes', v_upcoming_classes,
        'questions', v_questions,
        'active_poll', v_active_poll,
        'poll_history', v_poll_history,
        'whiteboard', v_whiteboard,
        'breakout_rooms', v_breakout_rooms,
        'engagement', v_engagement,
        'waiting_room', v_waiting_room
    );
END;
$$;

-- 7. Enforce meeting is_locked & waiting_room_enabled in sp_authorize_meeting_join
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
SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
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
    v_already_active BOOLEAN := FALSE;
    v_existing_approval TEXT;
    v_waiting_required BOOLEAN := FALSE;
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

    SELECT TRUE, COALESCE(lcp.approval_status, 'APPROVED')
    INTO v_already_active, v_existing_approval
    FROM public.live_class_participants lcp
    WHERE lcp.live_class_id = v_lc.id
      AND lcp.user_id IN (p_user_id, v_actor_prof)
      AND lcp.leave_time IS NULL
    ORDER BY lcp.updated_at DESC NULLS LAST
    LIMIT 1;

    -- Reject if explicitly kicked/removed unless host
    IF NOT (v_is_host OR v_is_co_host) AND UPPER(COALESCE(v_existing_approval, '')) = 'REMOVED' THEN
        RETURN jsonb_build_object('authorized', FALSE, 'http_status', 403, 'error', 'Access denied: You were removed from this meeting by the host.');
    END IF;

    -- Enforce is_locked for new entrants
    IF COALESCE(v_lc.is_locked, FALSE) AND NOT (v_is_host OR v_is_co_host) AND NOT COALESCE(v_already_active, FALSE) THEN
        RETURN jsonb_build_object('authorized', FALSE, 'http_status', 403, 'error', 'This meeting has been locked by the host.');
    END IF;

    -- Enforce waiting_room_enabled for non-host new entrants unless already approved
    IF COALESCE(v_lc.waiting_room_enabled, FALSE) AND NOT (v_is_host OR v_is_co_host) THEN
        IF UPPER(COALESCE(v_existing_approval, '')) = 'APPROVED' AND COALESCE(v_already_active, FALSE) THEN
            v_waiting_required := FALSE;
        ELSE
            v_waiting_required := TRUE;
            IF v_actor_prof IS NOT NULL THEN
                UPDATE public.live_class_participants
                SET approval_status = 'PENDING', leave_time = NULL, updated_at = NOW()
                WHERE live_class_id = v_lc.id AND user_id = v_actor_prof;
                IF NOT FOUND THEN
                    INSERT INTO public.live_class_participants (
                        live_class_id, user_id, institute_id, participant_role, role, attendance_status, approval_status
                    ) VALUES (
                        v_lc.id, v_actor_prof, p_institute_id, v_role, v_role, 'Waiting', 'PENDING'
                    )
                    ON CONFLICT DO NOTHING;
                END IF;
            END IF;
        END IF;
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

    IF v_actor_prof IS NOT NULL AND NOT v_waiting_required THEN
        PERFORM public.sp_register_live_class_participant(
            v_lc.id,
            v_actor_prof,
            p_institute_id,
            CASE WHEN v_is_host THEN 'host' WHEN v_is_co_host THEN 'co_host' ELSE v_role END
        );
        UPDATE public.live_class_participants
        SET approval_status = 'APPROVED'
        WHERE live_class_id = v_lc.id AND user_id = v_actor_prof;
    END IF;

    SELECT COUNT(*) INTO v_active_count
    FROM public.live_class_participants
    WHERE live_class_id = v_lc.id AND leave_time IS NULL AND COALESCE(approval_status, 'APPROVED') = 'APPROVED';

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
        'waiting_room_required', v_waiting_required,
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
            'waiting_room_enabled', COALESCE(v_lc.waiting_room_enabled, FALSE),
            'is_locked', COALESCE(v_lc.is_locked, FALSE)
        )
    );
END;
$$;

-- 8. Ensure every SECURITY DEFINER function in public sets an explicit search_path
DO $$
DECLARE
    rec RECORD;
BEGIN
    FOR rec IN
        SELECT p.oid::regprocedure::text AS sig
        FROM pg_proc p
        JOIN pg_namespace n ON n.oid = p.pronamespace
        WHERE n.nspname = 'public'
          AND p.prosecdef
          AND (
              p.proconfig IS NULL
              OR NOT EXISTS (
                  SELECT 1 FROM unnest(p.proconfig) cfg WHERE cfg LIKE 'search_path=%'
              )
          )
    LOOP
        BEGIN
            EXECUTE format(
                'ALTER FUNCTION %s SET search_path = public, auth, vault, storage, extensions, pg_catalog;',
                rec.sig
            );
        EXCEPTION WHEN OTHERS THEN
            RAISE NOTICE 'Skipped ALTER FUNCTION %: %', rec.sig, SQLERRM;
        END;
    END LOOP;
END $$;
