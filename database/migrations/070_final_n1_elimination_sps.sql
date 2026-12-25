-- Migration 070: Final Batch N+1 Elimination Stored Procedures (Master Backend)
-- Covers: platform plans bulk, subscriptions bulk, support sessions bulk,
--         work team add members batch, and salary bulk notification queue.

CREATE OR REPLACE FUNCTION public.fn_platform_bulk_action_plans(
    p_plan_ids UUID[],
    p_action TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
AS $$
DECLARE
    v_pid UUID;
    v_res JSONB;
    v_results JSONB := '[]'::jsonb;
BEGIN
    FOREACH v_pid IN ARRAY COALESCE(p_plan_ids, ARRAY[]::UUID[]) LOOP
        IF p_action IN ('activate', 'deactivate') THEN
            v_res := COALESCE(public.fn_platform_toggle_plan_status(v_pid, (p_action = 'activate')), '{}'::jsonb);
        ELSE
            v_res := COALESCE(public.fn_platform_delete_plan(v_pid), '{}'::jsonb);
        END IF;
        v_results := v_results || jsonb_build_array(jsonb_build_object('plan_id', v_pid::text) || v_res);
    END LOOP;
    RETURN jsonb_build_object('results', v_results);
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_platform_bulk_action_subscriptions(
    p_institute_ids UUID[],
    p_action TEXT,
    p_reason TEXT,
    p_actor_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql
AS $$
DECLARE
    v_sid UUID;
    v_res JSONB;
    v_results JSONB := '[]'::jsonb;
BEGIN
    FOREACH v_sid IN ARRAY COALESCE(p_institute_ids, ARRAY[]::UUID[]) LOOP
        IF p_action = 'extend_trial' THEN
            v_res := COALESCE(public.fn_platform_extend_institute_trial(v_sid, 14, p_reason, p_actor_id), '{}'::jsonb);
        ELSE
            v_res := COALESCE(public.fn_platform_change_institute_subscription(v_sid, p_action, NULL, NULL, p_reason, p_actor_id), '{}'::jsonb);
        END IF;
        v_results := v_results || jsonb_build_array(jsonb_build_object('institute_id', v_sid::text) || v_res);
    END LOOP;
    RETURN jsonb_build_object('results', v_results);
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_platform_bulk_action_support_sessions(
    p_session_ids UUID[],
    p_action TEXT,
    p_note TEXT,
    p_actor_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql
AS $$
DECLARE
    v_sid UUID;
    v_res JSONB;
    v_results JSONB := '[]'::jsonb;
BEGIN
    FOREACH v_sid IN ARRAY COALESCE(p_session_ids, ARRAY[]::UUID[]) LOOP
        IF p_action IN ('approve', 'reject') THEN
            v_res := COALESCE(public.fn_platform_decide_support_session(v_sid, p_actor_id, p_action, p_note), '{}'::jsonb);
        ELSE
            v_res := COALESCE(public.fn_platform_end_support_session(v_sid, p_actor_id, p_action, COALESCE(p_note, 'Bulk ' || p_action)), '{}'::jsonb);
        END IF;
        v_results := v_results || jsonb_build_array(jsonb_build_object('session_id', v_sid::text) || v_res);
    END LOOP;
    RETURN jsonb_build_object('results', v_results, 'processed', jsonb_array_length(v_results));
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_work_team_add_members_batch(
    p_team_id UUID,
    p_user_ids UUID[],
    p_role TEXT DEFAULT NULL,
    p_capacity_hours NUMERIC DEFAULT 40.0,
    p_daily_hours NUMERIC DEFAULT 8.0,
    p_is_lead BOOLEAN DEFAULT FALSE,
    p_actor_name TEXT DEFAULT 'Administrator'
)
RETURNS JSONB
LANGUAGE plpgsql
AS $$
DECLARE
    v_team_sid UUID;
    v_names JSONB := '[]'::jsonb;
    v_count INT := 0;
    v_desc TEXT;
BEGIN
    SELECT institute_id INTO v_team_sid FROM public.work_teams WHERE id = p_team_id LIMIT 1;
    IF v_team_sid IS NULL THEN
        RETURN jsonb_build_object('found', FALSE);
    END IF;

    WITH src AS (
        SELECT DISTINCT ON (u.uid)
            u.uid,
            COALESCE(NULLIF(p_role, ''), NULLIF(p.designation, ''), NULLIF(p.role, ''), 'Member') AS member_role,
            COALESCE(NULLIF(p.full_name, ''), 'Member') AS uname
        FROM unnest(COALESCE(p_user_ids, ARRAY[]::UUID[])) AS u(uid)
        LEFT JOIN public.profiles p ON p.id = u.uid
    ), upserted AS (
        INSERT INTO public.work_team_members (
            institute_id, team_id, user_id, role, capacity_hours, daily_hours, is_lead
        )
        SELECT v_team_sid, p_team_id, s.uid, s.member_role,
               COALESCE(p_capacity_hours, 40.0), COALESCE(p_daily_hours, 8.0), COALESCE(p_is_lead, FALSE)
        FROM src s
        ON CONFLICT (team_id, user_id) DO UPDATE SET
            role = COALESCE(EXCLUDED.role, work_team_members.role),
            capacity_hours = COALESCE(EXCLUDED.capacity_hours, work_team_members.capacity_hours),
            daily_hours = COALESCE(EXCLUDED.daily_hours, work_team_members.daily_hours),
            is_lead = COALESCE(EXCLUDED.is_lead, work_team_members.is_lead),
            updated_at = NOW()
        RETURNING user_id
    )
    SELECT COALESCE(jsonb_agg(s.uname), '[]'::jsonb), COUNT(*)::int
    INTO v_names, v_count
    FROM src s JOIN upserted u ON u.user_id = s.uid;

    SELECT 'Added ' || v_count || ' member(s): ' ||
           COALESCE(string_agg(val, ', '), '') ||
           CASE WHEN v_count > 3 THEN '...' ELSE '' END
    INTO v_desc
    FROM (SELECT val FROM jsonb_array_elements_text(v_names) AS val LIMIT 3) t;

    INSERT INTO public.work_team_activities (institute_id, team_id, activity_type, description, actor_name)
    VALUES (v_team_sid, p_team_id, 'MEMBER_ADDED', v_desc, COALESCE(NULLIF(p_actor_name, ''), 'Administrator'));

    RETURN jsonb_build_object(
        'found', TRUE,
        'added_count', v_count,
        'members', v_names
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_salary_bulk_queue_notifications(
    p_institute_id UUID,
    p_actor_id UUID,
    p_staff_ids UUID[],
    p_month_str TEXT,
    p_channels TEXT[],
    p_custom_message TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
AS $$
DECLARE
    v_sid UUID;
    v_res JSONB;
    v_queued INT := 0;
BEGIN
    FOREACH v_sid IN ARRAY COALESCE(p_staff_ids, ARRAY[]::UUID[]) LOOP
        BEGIN
            v_res := public.fn_mq_enqueue_salary_notification(
                p_institute_id, p_actor_id, NULL, v_sid, p_month_str, p_channels, p_custom_message, NULL, NULL
            );
            v_queued := v_queued + COALESCE((v_res->>'queued_count')::int, 0);
        EXCEPTION WHEN OTHERS THEN NULL;
        END;
    END LOOP;
    RETURN jsonb_build_object('queued_total', v_queued);
END;
$$;
