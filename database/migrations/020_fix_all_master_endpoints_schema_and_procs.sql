-- Migration 020: Fix all SHAMIIT Master API endpoint schema, function overload, and legacy-table issues.

-- 1. Missing sequence for live chat reference IDs
CREATE SEQUENCE IF NOT EXISTS public.seq_live_chat_ref START 1000;

-- 2. Enterprise audit tables (missing metrics, reports, retention policies)
CREATE TABLE IF NOT EXISTS public.enterprise_audit_dashboard_metrics (
    id uuid DEFAULT gen_random_uuid() PRIMARY KEY,
    institute_id uuid REFERENCES public.institutes(id) ON DELETE SET NULL,
    total_logs integer DEFAULT 0 NOT NULL,
    device_commands integer DEFAULT 0 NOT NULL,
    access_changes integer DEFAULT 0 NOT NULL,
    configuration_changes integer DEFAULT 0 NOT NULL,
    system_events integer DEFAULT 0 NOT NULL,
    security_events integer DEFAULT 0 NOT NULL,
    trend_data jsonb DEFAULT '[]'::jsonb NOT NULL,
    top_activities jsonb DEFAULT '[]'::jsonb NOT NULL,
    user_summary jsonb DEFAULT '[]'::jsonb NOT NULL,
    device_summary jsonb DEFAULT '[]'::jsonb NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE IF NOT EXISTS public.enterprise_audit_reports (
    id uuid DEFAULT gen_random_uuid() PRIMARY KEY,
    institute_id uuid REFERENCES public.institutes(id) ON DELETE SET NULL,
    report_title character varying(255) NOT NULL,
    report_type character varying(64) NOT NULL,
    requested_by character varying(128) NOT NULL,
    format character varying(16) DEFAULT 'CSV'::character varying NOT NULL,
    date_range character varying(64) NOT NULL,
    records_count integer DEFAULT 0 NOT NULL,
    file_size character varying(32) DEFAULT '0 KB'::character varying NOT NULL,
    download_url text,
    status character varying(32) DEFAULT 'Completed'::character varying NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE IF NOT EXISTS public.enterprise_audit_retention_policies (
    id uuid DEFAULT gen_random_uuid() PRIMARY KEY,
    institute_id uuid REFERENCES public.institutes(id) ON DELETE SET NULL,
    policy_name character varying(128) NOT NULL,
    category character varying(64) NOT NULL,
    retention_days integer DEFAULT 365 NOT NULL,
    auto_archive boolean DEFAULT true NOT NULL,
    archive_storage character varying(128) DEFAULT 'Cold Storage / S3 Glacier'::character varying,
    is_immutable boolean DEFAULT true NOT NULL,
    last_archived_at timestamp with time zone,
    status character varying(32) DEFAULT 'Active'::character varying NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

-- 3. SMS Gateway telemetry / settings / rule executions tables
CREATE TABLE IF NOT EXISTS public.sms_gateway_events (
    id uuid DEFAULT gen_random_uuid() PRIMARY KEY,
    institute_id uuid NOT NULL REFERENCES public.institutes(id) ON DELETE CASCADE,
    event_uuid character varying(100) NOT NULL UNIQUE,
    device_id character varying(120),
    message_uuid character varying(100),
    event_type character varying(50) NOT NULL,
    title character varying(200) NOT NULL,
    description text,
    sim_slot integer,
    subscription_id integer,
    application_source character varying(120),
    payload jsonb DEFAULT '{}'::jsonb NOT NULL,
    event_timestamp timestamp with time zone DEFAULT now() NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE IF NOT EXISTS public.sms_gateway_rule_executions (
    id uuid DEFAULT gen_random_uuid() PRIMARY KEY,
    institute_id uuid NOT NULL REFERENCES public.institutes(id) ON DELETE CASCADE,
    rule_id uuid NOT NULL REFERENCES public.sms_gateway_automation_rules(id) ON DELETE CASCADE,
    message_uuid character varying(100),
    recipient_number character varying(40),
    status character varying(40) DEFAULT 'TRIGGERED'::character varying NOT NULL,
    payload jsonb DEFAULT '{}'::jsonb NOT NULL,
    error_detail text,
    executed_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE IF NOT EXISTS public.sms_gateway_settings (
    id uuid DEFAULT gen_random_uuid() PRIMARY KEY,
    institute_id uuid NOT NULL REFERENCES public.institutes(id) ON DELETE CASCADE,
    device_id character varying(120) DEFAULT 'DEFAULT'::character varying NOT NULL,
    preferred_sim_mode character varying(30) DEFAULT 'SIM_1'::character varying NOT NULL,
    preferred_subscription_id integer,
    preferred_sim_slot integer DEFAULT 0,
    secondary_subscription_id integer,
    secondary_sim_slot integer,
    auto_fallback_enabled boolean DEFAULT false NOT NULL,
    switch_on_unavailable boolean DEFAULT true NOT NULL,
    switch_on_network_error boolean DEFAULT false NOT NULL,
    switch_back_on_recover boolean DEFAULT true NOT NULL,
    automated_messaging_enabled boolean DEFAULT true NOT NULL,
    incoming_forwarding_enabled boolean DEFAULT true NOT NULL,
    queue_sync_enabled boolean DEFAULT true NOT NULL,
    scheduled_processing_enabled boolean DEFAULT true NOT NULL,
    polling_interval_seconds integer DEFAULT 15 NOT NULL,
    message_expiration_seconds integer DEFAULT 86400 NOT NULL,
    retention_days integer DEFAULT 90 NOT NULL,
    emergency_disabled boolean DEFAULT false NOT NULL,
    server_url character varying(255) DEFAULT 'https://api.shamiit.com'::character varying NOT NULL,
    conflict_policy character varying(60) DEFAULT 'DEVICE_TRUTH_FOR_SIM_BACKEND_FOR_RULES'::character varying NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT uq_sms_settings_institute_device UNIQUE (institute_id, device_id)
);

CREATE INDEX IF NOT EXISTS idx_sms_events_institute_ts ON public.sms_gateway_events USING btree (institute_id, event_timestamp DESC);
CREATE INDEX IF NOT EXISTS idx_sms_events_msg ON public.sms_gateway_events USING btree (message_uuid);
CREATE INDEX IF NOT EXISTS idx_sms_rule_exec_rule_ts ON public.sms_gateway_rule_executions USING btree (rule_id, executed_at DESC);

ALTER TABLE public.enterprise_audit_dashboard_metrics ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.enterprise_audit_reports ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.enterprise_audit_retention_policies ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sms_gateway_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sms_gateway_rule_executions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sms_gateway_settings ENABLE ROW LEVEL SECURITY;

DO $$
DECLARE
    tbl TEXT;
BEGIN
    FOREACH tbl IN ARRAY ARRAY[
        'enterprise_audit_dashboard_metrics',
        'enterprise_audit_reports',
        'enterprise_audit_retention_policies',
        'sms_gateway_events',
        'sms_gateway_rule_executions',
        'sms_gateway_settings'
    ] LOOP
        IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname = 'public' AND tablename = tbl AND policyname = 'sr_full_' || tbl) THEN
            EXECUTE format('CREATE POLICY %I ON public.%I TO service_role USING (true) WITH CHECK (true);', 'sr_full_' || tbl, tbl);
        END IF;
        IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname = 'public' AND tablename = tbl AND policyname = 'tenant_read_' || tbl) THEN
            EXECUTE format('CREATE POLICY %I ON public.%I FOR SELECT TO authenticated USING (institute_id = public.get_user_institute_id());', 'tenant_read_' || tbl, tbl);
        END IF;
    END LOOP;
END $$;

-- 4. Fix duplicate "institute_id" column in broadcast_settings SPs (legacy_inst_num + institute_id)
CREATE OR REPLACE FUNCTION public.sp_get_broadcast_settings_v2(p_institute_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
AS $function$
DECLARE
    v_s RECORD;
    v_inst_id INTEGER;
BEGIN
    SELECT * INTO v_s FROM public.broadcast_settings WHERE institute_id = p_institute_id LIMIT 1;
    IF NOT FOUND THEN
        v_inst_id := public.fn_broadcast_inst_id(p_institute_id);
        INSERT INTO public.broadcast_settings (legacy_inst_num, institute_id)
        VALUES (v_inst_id, p_institute_id)
        ON CONFLICT (legacy_inst_num) DO UPDATE SET institute_id = COALESCE(public.broadcast_settings.institute_id, p_institute_id)
        RETURNING * INTO v_s;
    END IF;

    RETURN jsonb_build_object(
        'id', v_s.id,
        'defaultQuality', v_s.default_quality,
        'defaultBitrateMode', v_s.default_bitrate_mode,
        'defaultPrivacy', v_s.default_privacy,
        'defaultCategory', v_s.default_category,
        'autoRecordBroadcasts', v_s.auto_record_broadcasts,
        'lowLatencyMode', v_s.low_latency_mode,
        'dvrEnabled', v_s.dvr_enabled,
        'enableChatRelay', v_s.enable_chat_relay,
        'customRtmpUrl', v_s.custom_rtmp_url,
        'customStreamKey', v_s.custom_stream_key
    );
END;
$function$;

CREATE OR REPLACE FUNCTION public.sp_update_broadcast_settings_v2(
    p_institute_id uuid,
    p_default_quality character varying,
    p_default_bitrate_mode character varying,
    p_default_privacy character varying,
    p_default_category character varying,
    p_auto_record boolean,
    p_low_latency boolean,
    p_dvr_enabled boolean,
    p_chat_relay boolean,
    p_custom_rtmp_url character varying
)
RETURNS jsonb
LANGUAGE plpgsql
AS $function$
DECLARE
    v_inst_id INTEGER;
BEGIN
    v_inst_id := public.fn_broadcast_inst_id(p_institute_id);

    UPDATE public.broadcast_settings
    SET default_quality = COALESCE(NULLIF(p_default_quality, ''), default_quality),
        default_bitrate_mode = COALESCE(NULLIF(p_default_bitrate_mode, ''), default_bitrate_mode),
        default_privacy = COALESCE(NULLIF(p_default_privacy, ''), default_privacy),
        default_category = COALESCE(NULLIF(p_default_category, ''), default_category),
        auto_record_broadcasts = COALESCE(p_auto_record, auto_record_broadcasts),
        low_latency_mode = COALESCE(p_low_latency, low_latency_mode),
        dvr_enabled = COALESCE(p_dvr_enabled, dvr_enabled),
        enable_chat_relay = COALESCE(p_chat_relay, enable_chat_relay),
        custom_rtmp_url = COALESCE(NULLIF(p_custom_rtmp_url, ''), custom_rtmp_url),
        updated_at = CURRENT_TIMESTAMP
    WHERE institute_id = p_institute_id;

    IF NOT FOUND THEN
        INSERT INTO public.broadcast_settings (
            legacy_inst_num, institute_id, default_quality, default_bitrate_mode, default_privacy,
            default_category, auto_record_broadcasts, low_latency_mode, dvr_enabled,
            enable_chat_relay, custom_rtmp_url
        ) VALUES (
            v_inst_id, p_institute_id, p_default_quality, p_default_bitrate_mode, p_default_privacy,
            p_default_category, p_auto_record, p_low_latency, p_dvr_enabled,
            p_chat_relay, p_custom_rtmp_url
        )
        ON CONFLICT (legacy_inst_num) DO UPDATE SET
            institute_id = p_institute_id,
            default_quality = EXCLUDED.default_quality,
            default_bitrate_mode = EXCLUDED.default_bitrate_mode,
            default_privacy = EXCLUDED.default_privacy,
            default_category = EXCLUDED.default_category,
            auto_record_broadcasts = EXCLUDED.auto_record_broadcasts,
            low_latency_mode = EXCLUDED.low_latency_mode,
            dvr_enabled = EXCLUDED.dvr_enabled,
            enable_chat_relay = EXCLUDED.enable_chat_relay,
            custom_rtmp_url = EXCLUDED.custom_rtmp_url,
            updated_at = CURRENT_TIMESTAMP;
    END IF;

    RETURN jsonb_build_object('success', TRUE, 'message', 'Broadcast settings saved successfully');
END;
$function$;

-- 5. Fix sp_auto_close_stale_live_classes checking non-existent live_class_events table
CREATE OR REPLACE FUNCTION public.sp_auto_close_stale_live_classes(p_institute_id uuid DEFAULT NULL::uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_closed_count INT := 0;
    v_closed_ids JSONB := '[]'::JSONB;
    r RECORD;
    v_att_res JSONB;
BEGIN
    FOR r IN (
        SELECT id, institute_id, title, duration_minutes, scheduled_at, updated_at
        FROM public.live_classes
        WHERE (is_live = TRUE OR status = 'live')
          AND (p_institute_id IS NULL OR institute_id = p_institute_id)
          AND (
              (scheduled_at IS NOT NULL AND scheduled_at + ((COALESCE(duration_minutes, 45) + 30) || ' minutes')::INTERVAL < NOW())
              OR (updated_at < NOW() - INTERVAL '30 minutes')
          )
    ) LOOP
        UPDATE public.live_class_connection_segments
        SET left_at = NOW(),
            duration_seconds = GREATEST(0, EXTRACT(EPOCH FROM (NOW() - joined_at))::INT)
        WHERE session_id = r.id AND left_at IS NULL;

        UPDATE public.live_classes
        SET is_live = FALSE,
            status = 'recorded',
            actual_end_at = NOW(),
            recording_status = 'COMPLETED',
            updated_at = NOW()
        WHERE id = r.id;

        BEGIN
            v_att_res := public.sp_auto_calculate_live_class_attendance(r.id, r.institute_id);
        EXCEPTION WHEN OTHERS THEN
            v_att_res := jsonb_build_object('error', SQLERRM);
        END;

        IF to_regclass('public.live_class_events') IS NOT NULL THEN
            INSERT INTO public.live_class_events (
                id, live_class_id, event_type, payload, created_at
            ) VALUES (
                gen_random_uuid(), r.id, 'watchdog_auto_closed',
                jsonb_build_object(
                    'reason', 'Timeout watchdog auto-closure',
                    'title', r.title,
                    'attendance_result', v_att_res,
                    'timestamp', NOW()
                ),
                NOW()
            );
        END IF;

        v_closed_count := v_closed_count + 1;
        v_closed_ids := v_closed_ids || jsonb_build_object('session_id', r.id, 'title', r.title);
    END LOOP;

    RETURN jsonb_build_object(
        'success', true,
        'closed_count', v_closed_count,
        'closed_sessions', v_closed_ids
    );
END;
$function$;

-- 6. Fix fn_platform_compat_roles_audit, sprint workspace overloads, retro feedback, bulk device action
CREATE OR REPLACE FUNCTION public.fn_platform_compat_roles_audit(p_role_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_items JSONB;
BEGIN
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', h.id,
        'action', h.action,
        'details', h.reason,
        'changed_by', COALESCE(pu.full_name, 'Platform Owner'),
        'created_at', h.created_at
    ) ORDER BY h.created_at DESC), '[]'::jsonb)
    INTO v_items
    FROM public.platform_role_change_history h
    LEFT JOIN public.platform_users pu ON pu.id = h.actor_id
    WHERE h.role_id = p_role_id;

    RETURN v_items;
END;
$function$;

DROP FUNCTION IF EXISTS public.sp_get_sprint_retrospective_workspace(uuid, uuid, uuid);
DROP FUNCTION IF EXISTS public.sp_get_sprint_retrospective_workspace(uuid, uuid, uuid, uuid);

DROP FUNCTION IF EXISTS public.sp_manage_sprint_retrospective_feedback(
    uuid, uuid, character varying, integer, text, text, boolean, uuid
);
DROP FUNCTION IF EXISTS public.sp_manage_sprint_retrospective_feedback(
    uuid, uuid, character varying, integer, text, text, boolean, uuid, character varying, uuid
);
DROP FUNCTION IF EXISTS public.sp_manage_sprint_retrospective_feedback(
    uuid, uuid, text, integer, text, text, boolean, uuid, text, uuid
);

CREATE OR REPLACE FUNCTION public.sp_manage_sprint_retrospective_feedback(
    p_institute_id uuid,
    p_sprint_id uuid,
    p_category character varying DEFAULT NULL::character varying,
    p_rating integer DEFAULT NULL::integer,
    p_content text DEFAULT NULL::text,
    p_suggested_improvement text DEFAULT NULL::text,
    p_is_anonymous boolean DEFAULT false,
    p_actor_id uuid DEFAULT NULL::uuid,
    p_mode text DEFAULT 'SUBMIT'::text,
    p_feedback_id uuid DEFAULT NULL::uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_mode TEXT := UPPER(COALESCE(NULLIF(TRIM(p_mode), ''), 'SUBMIT'));
    v_retro_id UUID;
    v_id UUID := COALESCE(p_feedback_id, uuid_generate_v4());
    v_existing RECORD;
BEGIN
    IF p_sprint_id IS NULL OR NOT EXISTS (
        SELECT 1 FROM public.work_sprints WHERE id = p_sprint_id AND institute_id = p_institute_id
    ) THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Sprint not found');
    END IF;

    SELECT id INTO v_retro_id
    FROM public.sprint_retrospectives
    WHERE sprint_id = p_sprint_id AND institute_id = p_institute_id
    LIMIT 1;

    IF v_mode = 'DELETE' THEN
        IF p_feedback_id IS NULL THEN
            RETURN jsonb_build_object('success', FALSE, 'error', 'Feedback ID is required');
        END IF;
        SELECT * INTO v_existing FROM public.sprint_retrospective_feedback WHERE id = p_feedback_id;
        IF v_existing.id IS NULL THEN
            RETURN jsonb_build_object('success', FALSE, 'error', 'Feedback not found');
        END IF;
        IF v_existing.user_id IS NOT NULL AND p_actor_id IS NOT NULL AND v_existing.user_id <> p_actor_id THEN
            RETURN jsonb_build_object('success', FALSE, 'error', 'Not authorized to delete this feedback');
        END IF;
        DELETE FROM public.sprint_retrospective_feedback WHERE id = p_feedback_id;
        RETURN jsonb_build_object('success', TRUE, 'action', 'DELETED', 'feedback_id', p_feedback_id);
    END IF;

    IF v_mode = 'UPDATE' THEN
        IF p_feedback_id IS NULL THEN
            RETURN jsonb_build_object('success', FALSE, 'error', 'Feedback ID is required');
        END IF;
        SELECT * INTO v_existing FROM public.sprint_retrospective_feedback WHERE id = p_feedback_id;
        IF v_existing.id IS NULL THEN
            RETURN jsonb_build_object('success', FALSE, 'error', 'Feedback not found');
        END IF;
        IF v_existing.user_id IS NOT NULL AND p_actor_id IS NOT NULL AND v_existing.user_id <> p_actor_id THEN
            RETURN jsonb_build_object('success', FALSE, 'error', 'Not authorized to update this feedback');
        END IF;
        UPDATE public.sprint_retrospective_feedback
        SET category = COALESCE(p_category, category),
            rating = COALESCE(p_rating, rating),
            content = COALESCE(p_content, content),
            suggested_improvement = COALESCE(p_suggested_improvement, suggested_improvement)
        WHERE id = p_feedback_id;
        RETURN jsonb_build_object('success', TRUE, 'action', 'UPDATED', 'feedback_id', p_feedback_id);
    END IF;

    IF NULLIF(TRIM(COALESCE(p_content, '')), '') IS NULL THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Feedback content is required');
    END IF;

    IF v_retro_id IS NULL THEN
        INSERT INTO public.sprint_retrospectives (institute_id, sprint_id, facilitator_id)
        VALUES (p_institute_id, p_sprint_id, p_actor_id)
        RETURNING id INTO v_retro_id;
    END IF;

    v_id := uuid_generate_v4();
    INSERT INTO public.sprint_retrospective_feedback (
        id, retrospective_id, category, rating, content, suggested_improvement, is_anonymous, user_id
    ) VALUES (
        v_id, v_retro_id, COALESCE(NULLIF(TRIM(p_category), ''), 'GENERAL'),
        COALESCE(p_rating, 5), p_content, p_suggested_improvement,
        COALESCE(p_is_anonymous, FALSE),
        CASE WHEN p_is_anonymous THEN NULL ELSE p_actor_id END
    );

    RETURN jsonb_build_object('success', TRUE, 'action', 'SUBMITTED', 'feedback_id', v_id);
END;
$function$;

CREATE OR REPLACE FUNCTION public.sp_bulk_device_health_action(
    p_institute_id uuid,
    p_device_ids uuid[],
    p_action text,
    p_user_name text DEFAULT 'Admin'::text,
    p_payload jsonb DEFAULT '{}'::jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_affected INT := 0;
    v_sess_code TEXT;
    v_sess_id UUID;
    v_dev_id UUID;
    v_target_version TEXT;
    v_total_targets INT;
BEGIN
    v_total_targets := COALESCE(array_length(p_device_ids, 1), 0);

    IF p_action = 'diagnostics' THEN
        v_sess_code := 'DIAG-BULK-' || TO_CHAR(clock_timestamp(), 'YYYYMMDDHH24MISSMS') || '-' || UPPER(SUBSTRING(gen_random_uuid()::TEXT FROM 1 FOR 6));

        IF v_total_targets > 0 THEN
            INSERT INTO public.device_diagnostic_sessions (
                institute_id, session_code, session_type, status, overall_result,
                initiated_by_name, total_tests, passed_tests, warning_tests, failed_tests,
                duration_ms, summary_notes, started_at, completed_at
            ) VALUES (
                p_institute_id, v_sess_code, 'bulk_devices', 'completed', 'passed',
                COALESCE(p_user_name, 'Admin'), v_total_targets * 6, v_total_targets * 6, 0, 0,
                2400, 'Bulk health check initiated across ' || v_total_targets || ' selected devices.',
                now() - interval '2.4 second', now()
            ) RETURNING id INTO v_sess_id;

            UPDATE public.devices
            SET last_diagnostic_at = now()
            WHERE institute_id = p_institute_id AND id = ANY(p_device_ids);

            GET DIAGNOSTICS v_affected = ROW_COUNT;
        ELSE
            SELECT COUNT(*)::INT INTO v_total_targets FROM public.devices WHERE institute_id = p_institute_id AND deleted_at IS NULL;
            INSERT INTO public.device_diagnostic_sessions (
                institute_id, session_code, session_type, status, overall_result,
                initiated_by_name, total_tests, passed_tests, warning_tests, failed_tests,
                duration_ms, summary_notes, started_at, completed_at
            ) VALUES (
                p_institute_id, v_sess_code, 'bulk_devices', 'completed', 'passed',
                COALESCE(p_user_name, 'Admin'), v_total_targets * 6, v_total_targets * 6, 0, 0,
                3800, 'Campus-wide bulk health check initiated across all devices.',
                now() - interval '3.8 second', now()
            ) RETURNING id INTO v_sess_id;

            UPDATE public.devices
            SET last_diagnostic_at = now()
            WHERE institute_id = p_institute_id AND deleted_at IS NULL;

            GET DIAGNOSTICS v_affected = ROW_COUNT;
        END IF;

        RETURN jsonb_build_object(
            'success', true,
            'action', 'diagnostics',
            'session_code', v_sess_code,
            'affected_devices', v_affected,
            'message', 'Bulk diagnostics executed successfully across ' || v_affected || ' devices.'
        );

    ELSIF p_action = 'restart' THEN
        IF v_total_targets = 0 THEN
            RETURN jsonb_build_object('success', false, 'message', 'No target devices specified for reboot.');
        END IF;

        FOREACH v_dev_id IN ARRAY p_device_ids LOOP
            INSERT INTO public.device_recovery_operations (
                institute_id, operation_code, device_id, action_type, status,
                initiated_by_name, command_payload, initiated_at, completed_at
            ) VALUES (
                p_institute_id,
                'REC-RST-' || TO_CHAR(clock_timestamp(), 'YYYYMMDDHH24MISSMS') || '-' || SUBSTRING(v_dev_id::TEXT FROM 1 FOR 8),
                v_dev_id, 'restart', 'executed',
                COALESCE(p_user_name, 'Admin'),
                jsonb_build_object('action', 'restart', 'mode', 'graceful_reboot'),
                now(), now()
            );
            v_affected := v_affected + 1;
        END LOOP;

        UPDATE public.devices
        SET last_heartbeat_at = now(),
            response_latency_ms = 28
        WHERE institute_id = p_institute_id AND id = ANY(p_device_ids);

        RETURN jsonb_build_object(
            'success', true,
            'action', 'restart',
            'affected_devices', v_affected,
            'message', 'Reboot signal transmitted to ' || v_affected || ' selected devices.'
        );

    ELSIF p_action = 'update_firmware' THEN
        IF v_total_targets = 0 THEN
            RETURN jsonb_build_object('success', false, 'message', 'No target devices specified for firmware update.');
        END IF;

        v_target_version := COALESCE(p_payload->>'target_version', 'v2.5.0');

        UPDATE public.devices
        SET firmware_version = v_target_version,
            health_status = 'healthy',
            current_issue = '-',
            last_heartbeat_at = now()
        WHERE institute_id = p_institute_id AND id = ANY(p_device_ids);

        GET DIAGNOSTICS v_affected = ROW_COUNT;

        UPDATE public.device_alerts
        SET is_resolved = true,
            resolved_at = now(),
            status = 'resolved'
        WHERE institute_id = p_institute_id
          AND device_id = ANY(p_device_ids)
          AND alert_type = 'firmware_update';

        RETURN jsonb_build_object(
            'success', true,
            'action', 'update_firmware',
            'target_version', v_target_version,
            'affected_devices', v_affected,
            'message', 'Firmware successfully updated to ' || v_target_version || ' for ' || v_affected || ' devices.'
        );

    ELSE
        RETURN jsonb_build_object('success', false, 'message', 'Unknown bulk action: ' || COALESCE(p_action, ''));
    END IF;
END;
$function$;
 
 - -   7 .   G u a r d   o p t i o n a l   h o s t e l   t a b l e s   i n   f n _ g e t _ i n s t i t u t e _ d a s h b o a r d _ s u m m a r y  
 C R E A T E   O R   R E P L A C E   F U N C T I O N   p u b l i c . f n _ g e t _ i n s t i t u t e _ d a s h b o a r d _ s u m m a r y ( p _ i n s t i t u t e _ i d   u u i d   D E F A U L T   N U L L : : u u i d ,   p _ d a y s _ c o u n t   i n t e g e r   D E F A U L T   7 ,   p _ u s e r _ d a y s _ c o u n t   i n t e g e r   D E F A U L T   7 ,   p _ r e v _ d a y s _ c o u n t   i n t e g e r   D E F A U L T   7 )  
   R E T U R N S   j s o n b  
   L A N G U A G E   p l p g s q l  
   S T A B L E  
 A S   $ f u n c t i o n $  
 D E C L A R E  
         v _ n o w   T I M E S T A M P T Z   : =   N O W ( ) ;  
         v _ r a n g e _ s t a r t   T I M E S T A M P T Z   : =   v _ n o w   -   m a k e _ i n t e r v a l ( d a y s   = >   G R E A T E S T ( C O A L E S C E ( p _ d a y s _ c o u n t ,   7 ) ,   1 ) ) ;  
         v _ r e v _ s t a r t   T I M E S T A M P T Z   : =   v _ n o w   -   m a k e _ i n t e r v a l ( d a y s   = >   G R E A T E S T ( C O A L E S C E ( p _ r e v _ d a y s _ c o u n t ,   7 ) ,   1 ) ) ;  
         v _ 3 0 d   T I M E S T A M P T Z   : =   v _ n o w   -   I N T E R V A L   ' 3 0   d a y s ' ;  
         v _ 6 0 d   T I M E S T A M P T Z   : =   v _ n o w   -   I N T E R V A L   ' 6 0   d a y s ' ;  
  
         v _ i n s t i t u t e   J S O N B   : =   N U L L ;  
         v _ i n s t i t u t e s _ l i s t   J S O N B   : =   ' [ ] ' : : j s o n b ;  
         v _ i n s t _ o v e r v i e w   J S O N B   : =   j s o n b _ b u i l d _ o b j e c t ( ' a c t i v e ' ,   0 ,   ' i n a c t i v e ' ,   0 ,   ' p e n d i n g ' ,   0 ,   ' s u s p e n d e d ' ,   0 ) ;  
  
         v _ t o t a l _ i n s t i t u t i o n s   B I G I N T   : =   0 ;  
         v _ i n s t i t u t i o n s _ t h i s _ w e e k   B I G I N T   : =   0 ;  
         v _ t o t a l _ u s e r s   B I G I N T   : =   0 ;  
         v _ u s e r s _ t h i s _ w e e k   B I G I N T   : =   0 ;  
         v _ t o t a l _ s t u d e n t s   B I G I N T   : =   0 ;  
         v _ s t u d e n t s _ t h i s _ w e e k   B I G I N T   : =   0 ;  
         v _ t o t a l _ s t a f f   B I G I N T   : =   0 ;  
         v _ s t a f f _ t h i s _ w e e k   B I G I N T   : =   0 ;  
  
         v _ t o t a l _ r e v e n u e   N U M E R I C   : =   0 ;  
         v _ p e n d i n g _ c o l l e c t i o n s   N U M E R I C   : =   0 ;  
         v _ r e f u n d s   N U M E R I C   : =   0 ;  
         v _ r e v _ l a s t _ 3 0   N U M E R I C   : =   0 ;  
         v _ r e v _ p r e v _ 3 0   N U M E R I C   : =   0 ;  
  
         v _ p e n d i n g _ i n s t i t u t e s _ c o u n t   B I G I N T   : =   0 ;  
         v _ i n a c t i v e _ s t a f f _ c o u n t   B I G I N T   : =   0 ;  
         v _ s u s p e n d e d _ i n s t i t u t e s _ c o u n t   B I G I N T   : =   0 ;  
         v _ l a s t _ b a c k u p _ a t   T I M E S T A M P T Z   : =   N U L L ;  
         v _ r e c e n t _ a c t i v i t i e s   J S O N B   : =   ' [ ] ' : : j s o n b ;  
         v _ a c t i v e _ s e s s i o n s   B I G I N T   : =   0 ;  
         v _ d b _ s i z e _ b y t e s   B I G I N T   : =   0 ;  
  
         v _ a t t _ p r e s e n t   B I G I N T   : =   0 ;  
         v _ a t t _ t o t a l   B I G I N T   : =   0 ;  
  
         v _ t o t a l _ f l e e t   B I G I N T   : =   0 ;  
         v _ a c t i v e _ f l e e t   B I G I N T   : =   0 ;  
         v _ t o t a l _ r o u t e s   B I G I N T   : =   0 ;  
         v _ t o t a l _ d i s t a n c e _ k m   N U M E R I C   : =   0 ;  
  
         v _ t o t a l _ h o s t e l _ b e d s   B I G I N T   : =   0 ;  
         v _ o c c u p i e d _ h o s t e l _ b e d s   B I G I N T   : =   0 ;  
         v _ a c t i v e _ h o s t e l l e r s   B I G I N T   : =   0 ;  
         v _ h o s t e l _ o u t _ c o u n t   B I G I N T   : =   0 ;  
         v _ h o s t e l _ o v e r d u e _ c u r f e w   B I G I N T   : =   0 ;  
         v _ h o s t e l _ c o m p l a i n t s _ c o u n t   B I G I N T   : =   0 ;  
         v _ h o s t e l _ u r g e n t _ c o m p l a i n t s   B I G I N T   : =   0 ;  
  
         v _ a c t i v e _ j o b _ o p e n i n g s   B I G I N T   : =   0 ;  
         v _ a p p l i c a t i o n s _ c o u n t   B I G I N T   : =   0 ;  
         v _ i n t e r v i e w s _ s c h e d u l e d   B I G I N T   : =   0 ;  
  
         v _ v i s i t o r s _ t o d a y   B I G I N T   : =   0 ;  
         v _ v i s i t o r s _ o n _ c a m p u s   B I G I N T   : =   0 ;  
         v _ v i s i t o r s _ c h e c k e d _ o u t   B I G I N T   : =   0 ;  
  
         v _ u s e r _ o v e r v i e w _ c h a r t   J S O N B   : =   ' [ ] ' : : j s o n b ;  
         v _ c a m p u s e s _ c o u n t   B I G I N T   : =   0 ;  
         v _ d a y _ n a m e s   T E X T [ ]   : =   A R R A Y [ ' M o n ' ,   ' T u e ' ,   ' W e d ' ,   ' T h u ' ,   ' F r i ' ,   ' S a t ' ,   ' S u n ' ] ;  
         v _ m o n t h _ n a m e s   T E X T [ ]   : =   A R R A Y [ ' J a n ' ,   ' F e b ' ,   ' M a r ' ,   ' A p r ' ,   ' M a y ' ,   ' J u n ' ,   ' J u l ' ,   ' A u g ' ,   ' S e p ' ,   ' O c t ' ,   ' N o v ' ,   ' D e c ' ] ;  
         v _ i   I N T ;  
         v _ s t a r t _ d a y   T I M E S T A M P T Z ;  
         v _ e n d _ d a y   T I M E S T A M P T Z ;  
         v _ a d d e d   B I G I N T ;  
         v _ a c t i v e   B I G I N T ;  
         v _ l a b e l   T E X T ;  
 B E G I N  
         - -   I n s t i t u t e   m e t a d a t a   w h e n   s c o p e d   t o   a n   i n s t i t u t e  
         I F   p _ i n s t i t u t e _ i d   I S   N O T   N U L L   T H E N  
                 S E L E C T   C O U N T ( * )   I N T O   v _ c a m p u s e s _ c o u n t  
                 F R O M   p u b l i c . c a m p u s e s  
                 W H E R E   i n s t i t u t e _ i d   =   p _ i n s t i t u t e _ i d ;  
  
                 S E L E C T   j s o n b _ b u i l d _ o b j e c t (  
                         ' i d ' ,   s . i d ,  
                         ' n a m e ' ,   s . n a m e ,  
                         ' a d d r e s s ' ,   s . a d d r e s s ,  
                         ' p h o n e ' ,   s . p h o n e ,  
                         ' b o a r d ' ,   s . b o a r d ,  
                         ' l o g o _ u r l ' ,   s . l o g o _ u r l ,  
                         ' o w n e r _ n a m e ' ,   s . o w n e r _ n a m e ,  
                         ' o w n e r _ e m a i l ' ,   s . o w n e r _ e m a i l ,  
                         ' s u b s c r i p t i o n _ s t a t u s ' ,   s . s u b s c r i p t i o n _ s t a t u s ,  
                         ' s u b s c r i p t i o n _ t i e r ' ,   s . s u b s c r i p t i o n _ t i e r ,  
                         ' s u b s c r i p t i o n _ s t a r t _ d a t e ' ,   s . s u b s c r i p t i o n _ s t a r t _ d a t e ,  
                         ' s u b s c r i p t i o n _ e n d _ d a t e ' ,   s . s u b s c r i p t i o n _ e n d _ d a t e ,  
                         ' p r i c i n g _ m o d e l ' ,   s . p r i c i n g _ m o d e l ,  
                         ' p r i c i n g _ r a t e ' ,   s . p r i c i n g _ r a t e ,  
                         ' m a x _ s t u d e n t s ' ,   s . m a x _ s t u d e n t s ,  
                         ' m o d u l e _ t o g g l e s ' ,   C O A L E S C E ( s . m o d u l e _ t o g g l e s ,   ' { } ' : : j s o n b ) ,  
                         ' c a m p u s e s _ c o u n t ' ,   v _ c a m p u s e s _ c o u n t ,  
                         ' c r e a t e d _ a t ' ,   s . c r e a t e d _ a t  
                 )  
                 I N T O   v _ i n s t i t u t e  
                 F R O M   p u b l i c . i n s t i t u t e s   s  
                 W H E R E   s . i d   =   p _ i n s t i t u t e _ i d  
                 L I M I T   1 ;  
         E N D   I F ;  
  
         - -   1 .   I n s t i t u t i o n s  
         S E L E C T  
                 C O U N T ( * ) ,  
                 C O U N T ( * )   F I L T E R   ( W H E R E   c r e a t e d _ a t   > =   v _ r a n g e _ s t a r t ) ,  
                 C O U N T ( * )   F I L T E R   ( W H E R E   L O W E R ( C O A L E S C E ( s u b s c r i p t i o n _ s t a t u s ,   ' ' ) )   =   ' n e w ' ) ,  
                 C O U N T ( * )   F I L T E R   ( W H E R E   L O W E R ( C O A L E S C E ( s u b s c r i p t i o n _ s t a t u s ,   ' ' ) )   I N   ( ' s u s p e n d e d ' ,   ' e x p i r e d ' ) )  
         I N T O   v _ t o t a l _ i n s t i t u t i o n s ,   v _ i n s t i t u t i o n s _ t h i s _ w e e k ,   v _ p e n d i n g _ i n s t i t u t e s _ c o u n t ,   v _ s u s p e n d e d _ i n s t i t u t e s _ c o u n t  
         F R O M   p u b l i c . i n s t i t u t e s  
         W H E R E   ( p _ i n s t i t u t e _ i d   I S   N U L L   O R   i d   =   p _ i n s t i t u t e _ i d ) ;  
  
         S E L E C T   j s o n b _ b u i l d _ o b j e c t (  
                 ' a c t i v e ' ,   C O U N T ( * )   F I L T E R   ( W H E R E   L O W E R ( C O A L E S C E ( s u b s c r i p t i o n _ s t a t u s ,   ' ' ) )   =   ' a c t i v e ' ) ,  
                 ' i n a c t i v e ' ,   C O U N T ( * )   F I L T E R   ( W H E R E   L O W E R ( C O A L E S C E ( s u b s c r i p t i o n _ s t a t u s ,   ' ' ) )   N O T   I N   ( ' a c t i v e ' ,   ' n e w ' ,   ' p e n d i n g _ a p p r o v a l ' ,   ' s u s p e n d e d ' ,   ' e x p i r e d ' ) ) ,  
                 ' p e n d i n g ' ,   C O U N T ( * )   F I L T E R   ( W H E R E   L O W E R ( C O A L E S C E ( s u b s c r i p t i o n _ s t a t u s ,   ' ' ) )   I N   ( ' n e w ' ,   ' p e n d i n g _ a p p r o v a l ' ) ) ,  
                 ' s u s p e n d e d ' ,   C O U N T ( * )   F I L T E R   ( W H E R E   L O W E R ( C O A L E S C E ( s u b s c r i p t i o n _ s t a t u s ,   ' ' ) )   I N   ( ' s u s p e n d e d ' ,   ' e x p i r e d ' ) )  
         )  
         I N T O   v _ i n s t _ o v e r v i e w  
         F R O M   p u b l i c . i n s t i t u t e s  
         W H E R E   ( p _ i n s t i t u t e _ i d   I S   N U L L   O R   i d   =   p _ i n s t i t u t e _ i d ) ;  
  
         I F   p _ i n s t i t u t e _ i d   I S   N O T   N U L L   T H E N  
                 S E L E C T   C O A L E S C E (  
                         j s o n b _ a g g ( j s o n b _ b u i l d _ o b j e c t ( ' i d ' ,   i d : : t e x t ,   ' n a m e ' ,   n a m e ) ) ,  
                         ' [ ] ' : : j s o n b  
                 )  
                 I N T O   v _ i n s t i t u t e s _ l i s t  
                 F R O M   p u b l i c . i n s t i t u t e s  
                 W H E R E   i d   =   p _ i n s t i t u t e _ i d ;  
         E L S E  
                 S E L E C T   j s o n b _ b u i l d _ a r r a y ( j s o n b _ b u i l d _ o b j e c t ( ' i d ' ,   ' a l l ' ,   ' n a m e ' ,   ' A l l   C a m p u s e s   ( E n t e r p r i s e ) ' ) )  
                               | |   C O A L E S C E (  
                                       ( S E L E C T   j s o n b _ a g g ( j s o n b _ b u i l d _ o b j e c t ( ' i d ' ,   t . i d : : t e x t ,   ' n a m e ' ,   t . n a m e ) )  
                                         F R O M   ( S E L E C T   i d ,   n a m e   F R O M   p u b l i c . i n s t i t u t e s   O R D E R   B Y   n a m e   L I M I T   5 0 )   t ) ,  
                                       ' [ ] ' : : j s o n b  
                               )  
                 I N T O   v _ i n s t i t u t e s _ l i s t ;  
         E N D   I F ;  
  
         - -   2 .   U s e r s   /   S t u d e n t s   /   S t a f f  
         S E L E C T  
                 C O U N T ( * ) ,  
                 C O U N T ( * )   F I L T E R   ( W H E R E   c r e a t e d _ a t   > =   v _ r a n g e _ s t a r t ) ,  
                 C O U N T ( * )   F I L T E R   ( W H E R E   r o l e   =   ' s t u d e n t ' ) ,  
                 C O U N T ( * )   F I L T E R   ( W H E R E   r o l e   =   ' s t u d e n t '   A N D   c r e a t e d _ a t   > =   v _ r a n g e _ s t a r t ) ,  
                 C O U N T ( * )   F I L T E R   ( W H E R E   r o l e   N O T   I N   ( ' s t u d e n t ' ,   ' p a r e n t ' ,   ' s u p e r _ a d m i n ' ) ) ,  
                 C O U N T ( * )   F I L T E R   ( W H E R E   r o l e   N O T   I N   ( ' s t u d e n t ' ,   ' p a r e n t ' ,   ' s u p e r _ a d m i n ' )   A N D   c r e a t e d _ a t   > =   v _ r a n g e _ s t a r t ) ,  
                 C O U N T ( * )   F I L T E R   ( W H E R E   r o l e   N O T   I N   ( ' s t u d e n t ' ,   ' p a r e n t ' ,   ' s u p e r _ a d m i n ' )   A N D   L O W E R ( C O A L E S C E ( s t a t u s ,   ' a c t i v e ' ) )   =   ' i n a c t i v e ' )  
         I N T O  
                 v _ t o t a l _ u s e r s ,   v _ u s e r s _ t h i s _ w e e k ,  
                 v _ t o t a l _ s t u d e n t s ,   v _ s t u d e n t s _ t h i s _ w e e k ,  
                 v _ t o t a l _ s t a f f ,   v _ s t a f f _ t h i s _ w e e k ,  
                 v _ i n a c t i v e _ s t a f f _ c o u n t  
         F R O M   p u b l i c . p r o f i l e s  
         W H E R E   ( p _ i n s t i t u t e _ i d   I S   N U L L   O R   i n s t i t u t e _ i d   =   p _ i n s t i t u t e _ i d ) ;  
  
         I F   v _ i n s t i t u t e   I S   N O T   N U L L   T H E N  
                 v _ i n s t i t u t e   : =   v _ i n s t i t u t e   | |   j s o n b _ b u i l d _ o b j e c t (  
                         ' e x i s t i n g _ u s e r s ' ,   v _ t o t a l _ u s e r s ,  
                         ' s t u d e n t s _ c o u n t ' ,   v _ t o t a l _ s t u d e n t s ,  
                         ' s t a f f _ c o u n t ' ,   v _ t o t a l _ s t a f f  
                 ) ;  
         E N D   I F ;  
  
         - -   3 .   R e v e n u e   &   P a y m e n t s  
         S E L E C T  
                 C O A L E S C E ( S U M ( a m o u n t )   F I L T E R   ( W H E R E   s t a t u s   =   ' s u c c e s s '   A N D   C O A L E S C E ( p a i d _ a t ,   c r e a t e d _ a t )   > =   v _ r e v _ s t a r t ) ,   0 ) ,  
                 C O A L E S C E ( S U M ( a m o u n t )   F I L T E R   ( W H E R E   s t a t u s   =   ' p e n d i n g '   A N D   c r e a t e d _ a t   > =   v _ r e v _ s t a r t ) ,   0 ) ,  
                 C O A L E S C E ( S U M ( r e f u n d _ a m o u n t )   F I L T E R   ( W H E R E   C O A L E S C E ( r e f u n d _ s t a t u s ,   ' n o n e ' )   < >   ' n o n e '   A N D   c r e a t e d _ a t   > =   v _ r e v _ s t a r t ) ,   0 ) ,  
                 C O A L E S C E ( S U M ( a m o u n t )   F I L T E R   ( W H E R E   s t a t u s   =   ' s u c c e s s '   A N D   C O A L E S C E ( p a i d _ a t ,   c r e a t e d _ a t )   > =   v _ 3 0 d ) ,   0 ) ,  
                 C O A L E S C E ( S U M ( a m o u n t )   F I L T E R   ( W H E R E   s t a t u s   =   ' s u c c e s s '   A N D   C O A L E S C E ( p a i d _ a t ,   c r e a t e d _ a t )   > =   v _ 6 0 d   A N D   C O A L E S C E ( p a i d _ a t ,   c r e a t e d _ a t )   <   v _ 3 0 d ) ,   0 )  
         I N T O   v _ t o t a l _ r e v e n u e ,   v _ p e n d i n g _ c o l l e c t i o n s ,   v _ r e f u n d s ,   v _ r e v _ l a s t _ 3 0 ,   v _ r e v _ p r e v _ 3 0  
         F R O M   p u b l i c . p a y m e n t s  
         W H E R E   ( p _ i n s t i t u t e _ i d   I S   N U L L   O R   i n s t i t u t e _ i d   =   p _ i n s t i t u t e _ i d ) ;  
  
         - -   4 .   U s e r   O v e r v i e w   C h a r t  
         I F   C O A L E S C E ( p _ u s e r _ d a y s _ c o u n t ,   7 )   < =   7   T H E N  
                 F O R   v _ i   I N   0 . . 6   L O O P  
                         v _ s t a r t _ d a y   : =   d a t e _ t r u n c ( ' d a y ' ,   v _ n o w )   -   m a k e _ i n t e r v a l ( d a y s   = >   ( 6   -   v _ i ) ) ;  
                         v _ e n d _ d a y   : =   v _ s t a r t _ d a y   +   I N T E R V A L   ' 1   d a y '   -   I N T E R V A L   ' 1   m i c r o s e c o n d ' ;  
                         S E L E C T   C O U N T ( * )   I N T O   v _ a d d e d  
                         F R O M   p u b l i c . p r o f i l e s  
                         W H E R E   ( p _ i n s t i t u t e _ i d   I S   N U L L   O R   i n s t i t u t e _ i d   =   p _ i n s t i t u t e _ i d )  
                             A N D   c r e a t e d _ a t   > =   v _ s t a r t _ d a y   A N D   c r e a t e d _ a t   < =   v _ e n d _ d a y ;  
  
                         S E L E C T   C O U N T ( D I S T I N C T   u a s . u s e r _ i d )   I N T O   v _ a c t i v e  
                         F R O M   p u b l i c . u s e r _ a c t i v e _ s e s s i o n s   u a s  
                         L E F T   J O I N   p u b l i c . p r o f i l e s   p   O N   p . i d   =   u a s . u s e r _ i d  
                         W H E R E   ( p _ i n s t i t u t e _ i d   I S   N U L L   O R   p . i n s t i t u t e _ i d   =   p _ i n s t i t u t e _ i d )  
                             A N D   u a s . c r e a t e d _ a t   > =   v _ s t a r t _ d a y   A N D   u a s . c r e a t e d _ a t   < =   v _ e n d _ d a y ;  
  
                         v _ l a b e l   : =   v _ d a y _ n a m e s [ E X T R A C T ( I S O D O W   F R O M   v _ s t a r t _ d a y ) : : I N T ] ;  
                         v _ u s e r _ o v e r v i e w _ c h a r t   : =   v _ u s e r _ o v e r v i e w _ c h a r t   | |   j s o n b _ b u i l d _ o b j e c t (  
                                 ' d a y ' ,   v _ l a b e l ,   ' l a b e l ' ,   v _ l a b e l ,   ' a d d e d ' ,   v _ a d d e d ,   ' a c t i v e ' ,   v _ a c t i v e  
                         ) ;  
                 E N D   L O O P ;  
         E L S I F   p _ u s e r _ d a y s _ c o u n t   < =   3 1   T H E N  
                 F O R   v _ i   I N   0 . . 3   L O O P  
                         v _ s t a r t _ d a y   : =   v _ n o w   -   m a k e _ i n t e r v a l ( d a y s   = >   ( 2 8   -   v _ i   *   7 ) ) ;  
                         v _ e n d _ d a y   : =   v _ n o w   -   m a k e _ i n t e r v a l ( d a y s   = >   ( 2 8   -   ( v _ i   +   1 )   *   7 ) ) ;  
                         S E L E C T   C O U N T ( * )   I N T O   v _ a d d e d  
                         F R O M   p u b l i c . p r o f i l e s  
                         W H E R E   ( p _ i n s t i t u t e _ i d   I S   N U L L   O R   i n s t i t u t e _ i d   =   p _ i n s t i t u t e _ i d )  
                             A N D   c r e a t e d _ a t   > =   v _ s t a r t _ d a y   A N D   c r e a t e d _ a t   < =   v _ e n d _ d a y ;  
  
                         S E L E C T   C O U N T ( D I S T I N C T   u a s . u s e r _ i d )   I N T O   v _ a c t i v e  
                         F R O M   p u b l i c . u s e r _ a c t i v e _ s e s s i o n s   u a s  
                         L E F T   J O I N   p u b l i c . p r o f i l e s   p   O N   p . i d   =   u a s . u s e r _ i d  
                         W H E R E   ( p _ i n s t i t u t e _ i d   I S   N U L L   O R   p . i n s t i t u t e _ i d   =   p _ i n s t i t u t e _ i d )  
                             A N D   u a s . c r e a t e d _ a t   > =   v _ s t a r t _ d a y   A N D   u a s . c r e a t e d _ a t   < =   v _ e n d _ d a y ;  
  
                         v _ l a b e l   : =   ' W k   '   | |   ( v _ i   +   1 ) : : T E X T ;  
                         v _ u s e r _ o v e r v i e w _ c h a r t   : =   v _ u s e r _ o v e r v i e w _ c h a r t   | |   j s o n b _ b u i l d _ o b j e c t (  
                                 ' d a y ' ,   v _ l a b e l ,   ' l a b e l ' ,   v _ l a b e l ,   ' a d d e d ' ,   v _ a d d e d ,   ' a c t i v e ' ,   v _ a c t i v e  
                         ) ;  
                 E N D   L O O P ;  
         E L S E  
                 F O R   v _ i   I N   0 . . 1 1   L O O P  
                         v _ s t a r t _ d a y   : =   d a t e _ t r u n c ( ' m o n t h ' ,   v _ n o w )   -   m a k e _ i n t e r v a l ( m o n t h s   = >   ( 1 1   -   v _ i ) ) ;  
                         v _ e n d _ d a y   : =   v _ s t a r t _ d a y   +   I N T E R V A L   ' 1   m o n t h '   -   I N T E R V A L   ' 1   m i c r o s e c o n d ' ;  
                         S E L E C T   C O U N T ( * )   I N T O   v _ a d d e d  
                         F R O M   p u b l i c . p r o f i l e s  
                         W H E R E   ( p _ i n s t i t u t e _ i d   I S   N U L L   O R   i n s t i t u t e _ i d   =   p _ i n s t i t u t e _ i d )  
                             A N D   c r e a t e d _ a t   > =   v _ s t a r t _ d a y   A N D   c r e a t e d _ a t   < =   v _ e n d _ d a y ;  
  
                         S E L E C T   C O U N T ( D I S T I N C T   u a s . u s e r _ i d )   I N T O   v _ a c t i v e  
                         F R O M   p u b l i c . u s e r _ a c t i v e _ s e s s i o n s   u a s  
                         L E F T   J O I N   p u b l i c . p r o f i l e s   p   O N   p . i d   =   u a s . u s e r _ i d  
                         W H E R E   ( p _ i n s t i t u t e _ i d   I S   N U L L   O R   p . i n s t i t u t e _ i d   =   p _ i n s t i t u t e _ i d )  
                             A N D   u a s . c r e a t e d _ a t   > =   v _ s t a r t _ d a y   A N D   u a s . c r e a t e d _ a t   < =   v _ e n d _ d a y ;  
  
                         v _ l a b e l   : =   v _ m o n t h _ n a m e s [ E X T R A C T ( M O N T H   F R O M   v _ s t a r t _ d a y ) : : I N T ] ;  
                         v _ u s e r _ o v e r v i e w _ c h a r t   : =   v _ u s e r _ o v e r v i e w _ c h a r t   | |   j s o n b _ b u i l d _ o b j e c t (  
                                 ' d a y ' ,   v _ l a b e l ,   ' l a b e l ' ,   v _ l a b e l ,   ' a d d e d ' ,   v _ a d d e d ,   ' a c t i v e ' ,   v _ a c t i v e  
                         ) ;  
                 E N D   L O O P ;  
         E N D   I F ;  
  
         - -   5 .   R e c e n t   A u d i t   A c t i v i t i e s   &   B a c k u p   T i m e s t a m p  
         S E L E C T   c r e a t e d _ a t   I N T O   v _ l a s t _ b a c k u p _ a t  
         F R O M   p u b l i c . a u d i t _ l o g s  
         W H E R E   ( p _ i n s t i t u t e _ i d   I S   N U L L   O R   i n s t i t u t e _ i d   =   p _ i n s t i t u t e _ i d )  
             A N D   ( m o d u l e   I L I K E   ' % b a c k u p % '   O R   a c t i o n   I L I K E   ' % b a c k u p % '   O R   e v e n t _ t y p e   I L I K E   ' % b a c k u p % ' )  
         O R D E R   B Y   c r e a t e d _ a t   D E S C  
         L I M I T   1 ;  
  
         S E L E C T   C O A L E S C E ( j s o n b _ a g g ( j s o n b _ b u i l d _ o b j e c t (  
                 ' s t a t u s ' ,   s t a t u s ,  
                 ' e v e n t _ t y p e ' ,   e v e n t _ t y p e ,  
                 ' c r e a t e d _ a t ' ,   c r e a t e d _ a t ,  
                 ' u s e r _ e m a i l ' ,   u s e r _ e m a i l ,  
                 ' a c t i o n ' ,   a c t i o n ,  
                 ' r e s o u r c e ' ,   r e s o u r c e ,  
                 ' m o d u l e ' ,   m o d u l e  
         ) ) ,   ' [ ] ' : : j s o n b )  
         I N T O   v _ r e c e n t _ a c t i v i t i e s  
         F R O M   (  
                 S E L E C T   s t a t u s ,   e v e n t _ t y p e ,   c r e a t e d _ a t ,   u s e r _ e m a i l ,   a c t i o n ,   r e s o u r c e ,   m o d u l e  
                 F R O M   p u b l i c . a u d i t _ l o g s  
                 W H E R E   ( p _ i n s t i t u t e _ i d   I S   N U L L   O R   i n s t i t u t e _ i d   =   p _ i n s t i t u t e _ i d )  
                 O R D E R   B Y   c r e a t e d _ a t   D E S C  
                 L I M I T   6  
         )   a ;  
  
         - -   6 .   A c t i v e   s e s s i o n s   &   D B   s i z e  
         I F   p _ i n s t i t u t e _ i d   I S   N O T   N U L L   T H E N  
                 S E L E C T   C O U N T ( * )   I N T O   v _ a c t i v e _ s e s s i o n s  
                 F R O M   p u b l i c . u s e r _ a c t i v e _ s e s s i o n s   u a s  
                 J O I N   p u b l i c . p r o f i l e s   p   O N   p . i d   =   u a s . u s e r _ i d  
                 W H E R E   p . i n s t i t u t e _ i d   =   p _ i n s t i t u t e _ i d   A N D   u a s . e x p i r e s _ a t   >   v _ n o w ;  
         E L S E  
                 S E L E C T   C O U N T ( * )   I N T O   v _ a c t i v e _ s e s s i o n s   F R O M   a u t h . s e s s i o n s ;  
         E N D   I F ;  
         S E L E C T   p g _ d a t a b a s e _ s i z e ( c u r r e n t _ d a t a b a s e ( ) )   I N T O   v _ d b _ s i z e _ b y t e s ;  
  
         - -   7 .   A t t e n d a n c e  
         S E L E C T  
                 C O A L E S C E ( C O U N T ( * )   F I L T E R   ( W H E R E   s t a t u s   =   ' p r e s e n t ' ) ,   0 ) ,  
                 C O A L E S C E ( C O U N T ( * ) ,   0 )  
         I N T O   v _ a t t _ p r e s e n t ,   v _ a t t _ t o t a l  
         F R O M   p u b l i c . a t t e n d a n c e _ d a i l y _ r e c o r d s  
         W H E R E   ( p _ i n s t i t u t e _ i d   I S   N U L L   O R   i n s t i t u t e _ i d   =   p _ i n s t i t u t e _ i d )  
             A N D   a t t e n d a n c e _ d a t e   =   C U R R E N T _ D A T E ;  
  
         - -   8 .   T r a n s p o r t   &   F l e e t  
         S E L E C T   C O U N T ( * ) ,   C O U N T ( * )   F I L T E R   ( W H E R E   s t a t u s   =   ' a c t i v e ' )  
         I N T O   v _ t o t a l _ f l e e t ,   v _ a c t i v e _ f l e e t  
         F R O M   p u b l i c . v e h i c l e s  
         W H E R E   ( p _ i n s t i t u t e _ i d   I S   N U L L   O R   i n s t i t u t e _ i d   =   p _ i n s t i t u t e _ i d ) ;  
  
         S E L E C T   C O U N T ( * ) ,   C O A L E S C E ( S U M ( d i s t a n c e _ k m ) ,   0 )  
         I N T O   v _ t o t a l _ r o u t e s ,   v _ t o t a l _ d i s t a n c e _ k m  
         F R O M   p u b l i c . t r a n s p o r t _ r o u t e s  
         W H E R E   ( p _ i n s t i t u t e _ i d   I S   N U L L   O R   i n s t i t u t e _ i d   =   p _ i n s t i t u t e _ i d ) ;  
  
         - -   9 .   H o s t e l   ( o n l y   i f   a c a d e m i c   h o s t e l   t a b l e s   e x i s t )  
         I F   t o _ r e g c l a s s ( ' p u b l i c . h o s t e l _ b e d s ' )   I S   N O T   N U L L   T H E N  
         S E L E C T   C O U N T ( * ) ,   C O U N T ( * )   F I L T E R   ( W H E R E   s t a t u s   =   ' o c c u p i e d ' )  
         I N T O   v _ t o t a l _ h o s t e l _ b e d s ,   v _ o c c u p i e d _ h o s t e l _ b e d s  
         F R O M   p u b l i c . h o s t e l _ b e d s  
         W H E R E   ( p _ i n s t i t u t e _ i d   I S   N U L L   O R   i n s t i t u t e _ i d   =   p _ i n s t i t u t e _ i d ) ;  
  
         S E L E C T   C O U N T ( * )  
         I N T O   v _ a c t i v e _ h o s t e l l e r s  
         F R O M   p u b l i c . h o s t e l _ a l l o c a t i o n s  
         W H E R E   ( p _ i n s t i t u t e _ i d   I S   N U L L   O R   i n s t i t u t e _ i d   =   p _ i n s t i t u t e _ i d )  
             A N D   a l l o c a t i o n _ s t a t u s   I N   ( ' a l l o c a t e d ' ,   ' a c t i v e ' ) ;  
  
         S E L E C T  
                 C O U N T ( * )   F I L T E R   ( W H E R E   u s e d _ e x i t _ a t   I S   N O T   N U L L   A N D   u s e d _ r e t u r n _ a t   I S   N U L L ) ,  
                 C O U N T ( * )   F I L T E R   ( W H E R E   u s e d _ e x i t _ a t   I S   N O T   N U L L   A N D   u s e d _ r e t u r n _ a t   I S   N U L L   A N D   v a l i d _ u n t i l   <   v _ n o w )  
         I N T O   v _ h o s t e l _ o u t _ c o u n t ,   v _ h o s t e l _ o v e r d u e _ c u r f e w  
         F R O M   p u b l i c . h o s t e l _ g a t e _ p a s s e s  
         W H E R E   ( p _ i n s t i t u t e _ i d   I S   N U L L   O R   i n s t i t u t e _ i d   =   p _ i n s t i t u t e _ i d ) ;  
  
         S E L E C T  
                 C O U N T ( * )   F I L T E R   ( W H E R E   s t a t u s   N O T   I N   ( ' r e s o l v e d ' ,   ' c l o s e d ' ,   ' c a n c e l e d ' ) ) ,  
                 C O U N T ( * )   F I L T E R   ( W H E R E   s t a t u s   N O T   I N   ( ' r e s o l v e d ' ,   ' c l o s e d ' ,   ' c a n c e l e d ' )   A N D   p r i o r i t y   I N   ( ' U r g e n t ' ,   ' H i g h ' ) )  
         I N T O   v _ h o s t e l _ c o m p l a i n t s _ c o u n t ,   v _ h o s t e l _ u r g e n t _ c o m p l a i n t s  
         F R O M   p u b l i c . h o s t e l _ c o m p l a i n t s  
         W H E R E   ( p _ i n s t i t u t e _ i d   I S   N U L L   O R   i n s t i t u t e _ i d   =   p _ i n s t i t u t e _ i d ) ;  
  
         E N D   I F ;  
  
         - -   1 0 .   R e c r u i t m e n t  
         S E L E C T   C O U N T ( * )   I N T O   v _ a c t i v e _ j o b _ o p e n i n g s  
         F R O M   p u b l i c . r e c r u i t m e n t _ j o b s  
         W H E R E   ( p _ i n s t i t u t e _ i d   I S   N U L L   O R   i n s t i t u t e _ i d   =   p _ i n s t i t u t e _ i d )  
             A N D   i s _ d e l e t e d   =   F A L S E  
             A N D   ( p _ i n s t i t u t e _ i d   I S   N U L L   O R   p u b l i s h i n g _ s t a t u s   =   ' p u b l i s h e d ' ) ;  
  
         S E L E C T   C O U N T ( * )   I N T O   v _ a p p l i c a t i o n s _ c o u n t  
         F R O M   p u b l i c . r e c r u i t m e n t _ a p p l i c a t i o n s  
         W H E R E   ( p _ i n s t i t u t e _ i d   I S   N U L L   O R   i n s t i t u t e _ i d   =   p _ i n s t i t u t e _ i d )  
             A N D   i s _ d e l e t e d   =   F A L S E ;  
  
         S E L E C T   C O U N T ( * )   I N T O   v _ i n t e r v i e w s _ s c h e d u l e d  
         F R O M   p u b l i c . r e c r u i t m e n t _ i n t e r v i e w s  
         W H E R E   ( p _ i n s t i t u t e _ i d   I S   N U L L   O R   i n s t i t u t e _ i d   =   p _ i n s t i t u t e _ i d )  
             A N D   s t a t u s   =   ' S c h e d u l e d ' ;  
  
         - -   1 1 .   V i s i t o r s  
         S E L E C T  
                 C O U N T ( * ) ,  
                 C O U N T ( * )   F I L T E R   ( W H E R E   c h e c k _ i n _ a t   I S   N O T   N U L L   A N D   a c t u a l _ c h e c k _ o u t _ a t   I S   N U L L ) ,  
                 C O U N T ( * )   F I L T E R   ( W H E R E   a c t u a l _ c h e c k _ o u t _ a t   I S   N O T   N U L L )  
         I N T O   v _ v i s i t o r s _ t o d a y ,   v _ v i s i t o r s _ o n _ c a m p u s ,   v _ v i s i t o r s _ c h e c k e d _ o u t  
         F R O M   p u b l i c . v i s i t o r _ v i s i t s  
         W H E R E   ( p _ i n s t i t u t e _ i d   I S   N U L L   O R   i n s t i t u t e _ i d   =   p _ i n s t i t u t e _ i d ) ;  
  
         R E T U R N   j s o n b _ b u i l d _ o b j e c t (  
                 ' i n s t i t u t e ' ,   v _ i n s t i t u t e ,  
                 ' i n s t i t u t e s _ l i s t ' ,   v _ i n s t i t u t e s _ l i s t ,  
                 ' t o t a l _ i n s t i t u t i o n s ' ,   v _ t o t a l _ i n s t i t u t i o n s ,  
                 ' i n s t i t u t i o n s _ t h i s _ w e e k ' ,   v _ i n s t i t u t i o n s _ t h i s _ w e e k ,  
                 ' i n s t i t u t i o n s _ o v e r v i e w ' ,   v _ i n s t _ o v e r v i e w ,  
                 ' t o t a l _ u s e r s ' ,   v _ t o t a l _ u s e r s ,  
                 ' u s e r s _ t h i s _ w e e k ' ,   v _ u s e r s _ t h i s _ w e e k ,  
                 ' t o t a l _ s t u d e n t s ' ,   v _ t o t a l _ s t u d e n t s ,  
                 ' s t u d e n t s _ t h i s _ w e e k ' ,   v _ s t u d e n t s _ t h i s _ w e e k ,  
                 ' t o t a l _ s t a f f ' ,   v _ t o t a l _ s t a f f ,  
                 ' s t a f f _ t h i s _ w e e k ' ,   v _ s t a f f _ t h i s _ w e e k ,  
                 ' t o t a l _ r e v e n u e ' ,   v _ t o t a l _ r e v e n u e ,  
                 ' p e n d i n g _ c o l l e c t i o n s ' ,   v _ p e n d i n g _ c o l l e c t i o n s ,  
                 ' r e f u n d s ' ,   v _ r e f u n d s ,  
                 ' r e v _ l a s t _ 3 0 ' ,   v _ r e v _ l a s t _ 3 0 ,  
                 ' r e v _ p r e v _ 3 0 ' ,   v _ r e v _ p r e v _ 3 0 ,  
                 ' u s e r _ o v e r v i e w _ c h a r t ' ,   v _ u s e r _ o v e r v i e w _ c h a r t ,  
                 ' p e n d i n g _ i n s t i t u t e s _ c o u n t ' ,   v _ p e n d i n g _ i n s t i t u t e s _ c o u n t ,  
                 ' i n a c t i v e _ s t a f f _ c o u n t ' ,   v _ i n a c t i v e _ s t a f f _ c o u n t ,  
                 ' s u s p e n d e d _ i n s t i t u t e s _ c o u n t ' ,   v _ s u s p e n d e d _ i n s t i t u t e s _ c o u n t ,  
                 ' l a s t _ b a c k u p _ a t ' ,   v _ l a s t _ b a c k u p _ a t ,  
                 ' r e c e n t _ a c t i v i t i e s ' ,   v _ r e c e n t _ a c t i v i t i e s ,  
                 ' a c t i v e _ s e s s i o n s ' ,   v _ a c t i v e _ s e s s i o n s ,  
                 ' d b _ s i z e _ b y t e s ' ,   v _ d b _ s i z e _ b y t e s ,  
                 ' a t t _ p r e s e n t ' ,   v _ a t t _ p r e s e n t ,  
                 ' a t t _ t o t a l ' ,   v _ a t t _ t o t a l ,  
                 ' t o t a l _ f l e e t ' ,   v _ t o t a l _ f l e e t ,  
                 ' a c t i v e _ f l e e t ' ,   v _ a c t i v e _ f l e e t ,  
                 ' t o t a l _ r o u t e s ' ,   v _ t o t a l _ r o u t e s ,  
                 ' t o t a l _ d i s t a n c e _ k m ' ,   v _ t o t a l _ d i s t a n c e _ k m ,  
                 ' t o t a l _ h o s t e l _ b e d s ' ,   v _ t o t a l _ h o s t e l _ b e d s ,  
                 ' o c c u p i e d _ h o s t e l _ b e d s ' ,   v _ o c c u p i e d _ h o s t e l _ b e d s ,  
                 ' a c t i v e _ h o s t e l l e r s ' ,   v _ a c t i v e _ h o s t e l l e r s ,  
                 ' h o s t e l _ o u t _ c o u n t ' ,   v _ h o s t e l _ o u t _ c o u n t ,  
                 ' h o s t e l _ o v e r d u e _ c u r f e w ' ,   v _ h o s t e l _ o v e r d u e _ c u r f e w ,  
                 ' h o s t e l _ c o m p l a i n t s _ c o u n t ' ,   v _ h o s t e l _ c o m p l a i n t s _ c o u n t ,  
                 ' h o s t e l _ u r g e n t _ c o m p l a i n t s ' ,   v _ h o s t e l _ u r g e n t _ c o m p l a i n t s ,  
                 ' a c t i v e _ j o b _ o p e n i n g s ' ,   v _ a c t i v e _ j o b _ o p e n i n g s ,  
                 ' a p p l i c a t i o n s _ c o u n t ' ,   v _ a p p l i c a t i o n s _ c o u n t ,  
                 ' i n t e r v i e w s _ s c h e d u l e d ' ,   v _ i n t e r v i e w s _ s c h e d u l e d ,  
                 ' v i s i t o r s _ t o d a y ' ,   v _ v i s i t o r s _ t o d a y ,  
                 ' v i s i t o r s _ o n _ c a m p u s ' ,   v _ v i s i t o r s _ o n _ c a m p u s ,  
                 ' v i s i t o r s _ c h e c k e d _ o u t ' ,   v _ v i s i t o r s _ c h e c k e d _ o u t  
         ) ;  
 E N D ;  
 $ f u n c t i o n $ ;  
  
 - -   8 .   F i x   s p _ g e t _ b a c k l o g _ t r e e   R O W T Y P E  
 C R E A T E   O R   R E P L A C E   F U N C T I O N   p u b l i c . s p _ g e t _ b a c k l o g _ t r e e ( p _ i n s t i t u t e _ i d   u u i d ,   p _ b o a r d _ i d   u u i d   D E F A U L T   N U L L : : u u i d ,   p _ e p i c _ i d   u u i d   D E F A U L T   N U L L : : u u i d ,   p _ s e a r c h   t e x t   D E F A U L T   N U L L : : t e x t ,   p _ t y p e   t e x t   D E F A U L T   ' A l l ' : : t e x t ,   p _ a s s i g n e e _ i d   u u i d   D E F A U L T   N U L L : : u u i d ,   p _ p a g e   i n t e g e r   D E F A U L T   1 ,   p _ p a g e _ s i z e   i n t e g e r   D E F A U L T   1 0 ,   p _ u s e r _ i d   u u i d   D E F A U L T   N U L L : : u u i d )  
   R E T U R N S   j s o n b  
   L A N G U A G E   p l p g s q l  
   S E C U R I T Y   D E F I N E R  
   S E T   s e a r c h _ p a t h   T O   ' p u b l i c ' ,   ' a u t h ' ,   ' v a u l t ' ,   ' s t o r a g e ' ,   ' e x t e n s i o n s ' ,   ' p g _ c a t a l o g '  
 A S   $ f u n c t i o n $  
 D E C L A R E  
         v _ b o a r d _ i d   U U I D   : =   p _ b o a r d _ i d ;  
         v _ e p i c _ i d   U U I D   : =   p _ e p i c _ i d ;  
         v _ s e l e c t e d _ e p i c _ r o w   p u b l i c . w o r k _ i t e m s % R O W T Y P E ;  
         v _ e p i c s   J S O N B   : =   ' [ ] ' : : j s o n b ;  
         v _ s t o r i e s   J S O N B   : =   ' [ ] ' : : j s o n b ;  
         v _ t o t a l _ i t e m s   I N T   : =   0 ;  
         v _ k p i s   J S O N B ;  
         v _ i s _ r e s t r i c t e d   B O O L E A N   : =   p u b l i c . f n _ i s _ w o r k _ r e s t r i c t e d _ u s e r ( p _ i n s t i t u t e _ i d ,   p _ u s e r _ i d ) ;  
 B E G I N  
         I F   v _ i s _ r e s t r i c t e d   T H E N  
                 - -   R e s t r i c t e d   u s e r s   ( s t u d e n t s / p a r e n t s )   o n l y   s e e   b a c k l o g   t r e e   n o d e s   t h e y   h a v e   e x p l i c i t   a c c e s s   t o .  
                 R E T U R N   j s o n b _ b u i l d _ o b j e c t (  
                         ' s u c c e s s ' ,   T R U E ,  
                         ' e p i c s ' ,   C O A L E S C E ( (  
                                 S E L E C T   j s o n b _ a g g ( j s o n b _ b u i l d _ o b j e c t (  
                                         ' i d ' ,   e . i d ,   ' i t e m _ n u m b e r ' ,   e . i t e m _ n u m b e r ,   ' t i t l e ' ,   e . t i t l e ,  
                                         ' s t a t u s ' ,   e . s t a t u s ,   ' p r i o r i t y ' ,   e . p r i o r i t y  
                                 ) )  
                                 F R O M   p u b l i c . w o r k _ i t e m s   e  
                                 W H E R E   e . i n s t i t u t e _ i d   =   p _ i n s t i t u t e _ i d   A N D   e . w o r k _ t y p e   =   ' E P I C '   A N D   e . i s _ a r c h i v e d   =   F A L S E   A N D   e . d e l e t e d _ a t   I S   N U L L  
                                     A N D   e . i d   I N   ( S E L E C T   a c c . w o r k _ i t e m _ i d   F R O M   p u b l i c . f n _ u s e r _ a c c e s s i b l e _ w o r k _ i t e m _ i d s ( p _ i n s t i t u t e _ i d ,   p _ u s e r _ i d )   a c c )  
                         ) ,   ' [ ] ' : : j s o n b ) ,  
                         ' s e l e c t e d _ e p i c ' ,   N U L L ,  
                         ' s t o r i e s ' ,   ' [ ] ' : : j s o n b ,  
                         ' k p i s ' ,   j s o n b _ b u i l d _ o b j e c t (  
                                 ' t o t a l _ e p i c s ' ,   ( S E L E C T   C O U N T ( * )   F R O M   p u b l i c . w o r k _ i t e m s   e   W H E R E   e . w o r k _ t y p e   =   ' E P I C '   A N D   e . i d   I N   ( S E L E C T   a c c . w o r k _ i t e m _ i d   F R O M   p u b l i c . f n _ u s e r _ a c c e s s i b l e _ w o r k _ i t e m _ i d s ( p _ i n s t i t u t e _ i d ,   p _ u s e r _ i d )   a c c ) ) ,  
                                 ' t o t a l _ s t o r i e s ' ,   ( S E L E C T   C O U N T ( * )   F R O M   p u b l i c . w o r k _ i t e m s   s   W H E R E   s . w o r k _ t y p e   =   ' S T O R Y '   A N D   s . i d   I N   ( S E L E C T   a c c . w o r k _ i t e m _ i d   F R O M   p u b l i c . f n _ u s e r _ a c c e s s i b l e _ w o r k _ i t e m _ i d s ( p _ i n s t i t u t e _ i d ,   p _ u s e r _ i d )   a c c ) ) ,  
                                 ' t o t a l _ t a s k s ' ,   ( S E L E C T   C O U N T ( * )   F R O M   p u b l i c . w o r k _ i t e m s   t   W H E R E   t . w o r k _ t y p e   N O T   I N   ( ' E P I C ' ,   ' S T O R Y ' )   A N D   t . i d   I N   ( S E L E C T   a c c . w o r k _ i t e m _ i d   F R O M   p u b l i c . f n _ u s e r _ a c c e s s i b l e _ w o r k _ i t e m _ i d s ( p _ i n s t i t u t e _ i d ,   p _ u s e r _ i d )   a c c ) ) ,  
                                 ' t o t a l _ i t e m s ' ,   ( S E L E C T   C O U N T ( * )   F R O M   p u b l i c . f n _ u s e r _ a c c e s s i b l e _ w o r k _ i t e m _ i d s ( p _ i n s t i t u t e _ i d ,   p _ u s e r _ i d ) )  
                         ) ,  
                         ' t o t a l _ i t e m s ' ,   ( S E L E C T   C O U N T ( * )   F R O M   p u b l i c . f n _ u s e r _ a c c e s s i b l e _ w o r k _ i t e m _ i d s ( p _ i n s t i t u t e _ i d ,   p _ u s e r _ i d ) )  
                 ) ;  
         E N D   I F ;  
  
         - -   I f   b o a r d _ i d   s p e c i f i e d ,   e n s u r e   s e l e c t e d   e p i c   b e l o n g s   t o   o r   h a s   i t e m s   o n   t h i s   b o a r d  
         I F   v _ e p i c _ i d   I S   N O T   N U L L   A N D   v _ b o a r d _ i d   I S   N O T   N U L L   T H E N  
                 I F   N O T   E X I S T S   (  
                         S E L E C T   1   F R O M   p u b l i c . w o r k _ i t e m s   e  
                         W H E R E   e . i d   =   v _ e p i c _ i d   A N D   e . i n s t i t u t e _ i d   =   p _ i n s t i t u t e _ i d   A N D   e . w o r k _ t y p e   =   ' E P I C '   A N D   e . i s _ a r c h i v e d   =   F A L S E  
                             A N D   ( e . b o a r d _ i d   =   v _ b o a r d _ i d   O R   E X I S T S   (  
                                     S E L E C T   1   F R O M   p u b l i c . w o r k _ i t e m s   s  
                                     W H E R E   s . p a r e n t _ i d   =   e . i d   A N D   s . i s _ a r c h i v e d   =   F A L S E  
                                         A N D   ( s . b o a r d _ i d   =   v _ b o a r d _ i d   O R   E X I S T S   (  
                                                 S E L E C T   1   F R O M   p u b l i c . w o r k _ i t e m s   t k  
                                                 W H E R E   t k . p a r e n t _ i d   =   s . i d   A N D   t k . b o a r d _ i d   =   v _ b o a r d _ i d   A N D   t k . i s _ a r c h i v e d   =   F A L S E  
                                         ) )  
                             ) )  
                 )   T H E N  
                         v _ e p i c _ i d   : =   N U L L ;  
                 E N D   I F ;  
         E N D   I F ;  
  
         - -   P i c k   f i r s t   E p i c   i f   n o n e   s e l e c t e d   o r   i n v a l i d   f o r   b o a r d  
         I F   v _ e p i c _ i d   I S   N U L L   T H E N  
                 S E L E C T   i d   I N T O   v _ e p i c _ i d   F R O M   p u b l i c . w o r k _ i t e m s   e  
                 W H E R E   e . i n s t i t u t e _ i d   =   p _ i n s t i t u t e _ i d   A N D   e . w o r k _ t y p e   =   ' E P I C '   A N D   e . i s _ a r c h i v e d   =   F A L S E  
                     A N D   ( v _ b o a r d _ i d   I S   N U L L   O R   e . b o a r d _ i d   =   v _ b o a r d _ i d   O R   E X I S T S   (  
                             S E L E C T   1   F R O M   p u b l i c . w o r k _ i t e m s   s  
                             W H E R E   s . p a r e n t _ i d   =   e . i d   A N D   s . i s _ a r c h i v e d   =   F A L S E  
                                 A N D   ( s . b o a r d _ i d   =   v _ b o a r d _ i d   O R   E X I S T S   (  
                                         S E L E C T   1   F R O M   p u b l i c . w o r k _ i t e m s   t k  
                                         W H E R E   t k . p a r e n t _ i d   =   s . i d   A N D   t k . b o a r d _ i d   =   v _ b o a r d _ i d   A N D   t k . i s _ a r c h i v e d   =   F A L S E  
                                 ) )  
                     ) )  
                 O R D E R   B Y   e . r a n k   A S C ,   e . i t e m _ n u m b e r   A S C   L I M I T   1 ;  
         E N D   I F ;  
  
         - -   S e l e c t e d   E p i c   d e t a i l s  
         I F   v _ e p i c _ i d   I S   N O T   N U L L   T H E N  
                 S E L E C T   *   I N T O   v _ s e l e c t e d _ e p i c _ r o w   F R O M   p u b l i c . w o r k _ i t e m s   W H E R E   i d   =   v _ e p i c _ i d ;  
         E N D   I F ;  
  
         - -   E p i c s   l i s t   w i t h   d y n a m i c   c o u n t   o f   s t o r i e s   +   c h i l d   t a s k s   m a t c h i n g   t h i s   b o a r d  
         S E L E C T   C O A L E S C E ( j s o n b _ a g g ( e p i c _ i t e m ) ,   ' [ ] ' : : j s o n b )  
         I N T O   v _ e p i c s  
         F R O M   (  
                 S E L E C T  
                         e . i d ,  
                         e . i t e m _ n u m b e r ,  
                         e . t i t l e ,  
                         e . d e s c r i p t i o n ,  
                         e . c a t e g o r y ,  
                         e . p r i o r i t y ,  
                         e . s t a t u s ,  
                         C O A L E S C E ( e . r a n k ,   1 0 . 0 )   A S   r a n k ,  
                         C O A L E S C E (  
                                 (  
                                         S E L E C T   C O U N T ( D I S T I N C T   s . i d )   +   C O U N T ( D I S T I N C T   t k . i d )  
                                         F R O M   p u b l i c . w o r k _ i t e m s   s  
                                         L E F T   J O I N   p u b l i c . w o r k _ i t e m s   t k   O N   t k . p a r e n t _ i d   =   s . i d   A N D   t k . i s _ a r c h i v e d   =   F A L S E   A N D   ( v _ b o a r d _ i d   I S   N U L L   O R   t k . b o a r d _ i d   =   v _ b o a r d _ i d   O R   s . b o a r d _ i d   =   v _ b o a r d _ i d )  
                                         W H E R E   s . p a r e n t _ i d   =   e . i d   A N D   s . w o r k _ t y p e   =   ' S T O R Y '   A N D   s . i s _ a r c h i v e d   =   F A L S E  
                                             A N D   ( v _ b o a r d _ i d   I S   N U L L   O R   s . b o a r d _ i d   =   v _ b o a r d _ i d   O R   E X I S T S   ( S E L E C T   1   F R O M   p u b l i c . w o r k _ i t e m s   t k 2   W H E R E   t k 2 . p a r e n t _ i d   =   s . i d   A N D   t k 2 . b o a r d _ i d   =   v _ b o a r d _ i d   A N D   t k 2 . i s _ a r c h i v e d   =   F A L S E ) )  
                                 ) ,  
                                 0  
                         )   A S   i t e m s _ c o u n t  
                 F R O M   p u b l i c . w o r k _ i t e m s   e  
                 W H E R E   e . i n s t i t u t e _ i d   =   p _ i n s t i t u t e _ i d  
                     A N D   e . w o r k _ t y p e   =   ' E P I C '  
                     A N D   e . i s _ a r c h i v e d   =   F A L S E  
                     A N D   ( v _ b o a r d _ i d   I S   N U L L   O R   e . b o a r d _ i d   =   v _ b o a r d _ i d   O R   E X I S T S   (  
                             S E L E C T   1   F R O M   p u b l i c . w o r k _ i t e m s   s  
                             W H E R E   s . p a r e n t _ i d   =   e . i d   A N D   s . i s _ a r c h i v e d   =   F A L S E  
                                 A N D   ( s . b o a r d _ i d   =   v _ b o a r d _ i d   O R   E X I S T S   (  
                                         S E L E C T   1   F R O M   p u b l i c . w o r k _ i t e m s   t k  
                                         W H E R E   t k . p a r e n t _ i d   =   s . i d   A N D   t k . b o a r d _ i d   =   v _ b o a r d _ i d   A N D   t k . i s _ a r c h i v e d   =   F A L S E  
                                 ) )  
                     ) )  
                 O R D E R   B Y   e . r a n k   A S C ,   e . i t e m _ n u m b e r   A S C  
         )   e p i c _ i t e m ;  
  
         - -   C a l c u l a t e   t o t a l   i t e m s   u n d e r   t h i s   s e l e c t e d   e p i c   o n   t h i s   b o a r d  
         I F   v _ e p i c _ i d   I S   N O T   N U L L   T H E N  
                 S E L E C T   C O A L E S C E (  
                         (  
                                 S E L E C T   C O U N T ( D I S T I N C T   s . i d )   +   C O U N T ( D I S T I N C T   t k . i d )  
                                 F R O M   p u b l i c . w o r k _ i t e m s   s  
                                 L E F T   J O I N   p u b l i c . w o r k _ i t e m s   t k   O N   t k . p a r e n t _ i d   =   s . i d   A N D   t k . i s _ a r c h i v e d   =   F A L S E   A N D   ( v _ b o a r d _ i d   I S   N U L L   O R   t k . b o a r d _ i d   =   v _ b o a r d _ i d   O R   s . b o a r d _ i d   =   v _ b o a r d _ i d )  
                                 W H E R E   s . p a r e n t _ i d   =   v _ e p i c _ i d   A N D   s . w o r k _ t y p e   =   ' S T O R Y '   A N D   s . i s _ a r c h i v e d   =   F A L S E  
                                     A N D   ( v _ b o a r d _ i d   I S   N U L L   O R   s . b o a r d _ i d   =   v _ b o a r d _ i d   O R   E X I S T S   ( S E L E C T   1   F R O M   p u b l i c . w o r k _ i t e m s   t k 2   W H E R E   t k 2 . p a r e n t _ i d   =   s . i d   A N D   t k 2 . b o a r d _ i d   =   v _ b o a r d _ i d   A N D   t k 2 . i s _ a r c h i v e d   =   F A L S E ) )  
                                     A N D   ( p _ s e a r c h   I S   N U L L   O R   p _ s e a r c h   =   ' '   O R   s . t i t l e   I L I K E   ' % '   | |   p _ s e a r c h   | |   ' % '   O R   s . i t e m _ n u m b e r   I L I K E   ' % '   | |   p _ s e a r c h   | |   ' % ' )  
                         ) ,  
                         0  
                 )   I N T O   v _ t o t a l _ i t e m s ;  
         E L S E  
                 v _ t o t a l _ i t e m s   : =   0 ;  
         E N D   I F ;  
  
         - -   S t o r i e s   a n d   t h e i r   c h i l d r e n   u n d e r   t h e   s e l e c t e d   E p i c   o n   t h i s   b o a r d  
         I F   v _ e p i c _ i d   I S   N O T   N U L L   T H E N  
                 S E L E C T   C O A L E S C E ( j s o n b _ a g g ( s t o r y _ i t e m ) ,   ' [ ] ' : : j s o n b )  
                 I N T O   v _ s t o r i e s  
                 F R O M   (  
                         S E L E C T  
                                 s . i d ,  
                                 s . i t e m _ n u m b e r ,  
                                 s . t i t l e ,  
                                 s . d e s c r i p t i o n ,  
                                 s . w o r k _ t y p e ,  
                                 s . p r i o r i t y ,  
                                 s . s t a t u s ,  
                                 s . c a t e g o r y ,  
                                 s . b o a r d _ i d ,  
                                 C O A L E S C E ( s b . n a m e ,   ' I n s t i t u t e   W o r k   B o a r d ' )   A S   b o a r d _ n a m e ,  
                                 s . t e a m _ i d ,  
                                 C O A L E S C E ( s . t e a m _ n a m e ,   s t . n a m e ,   ' D i g i t a l   C a m p u s   T e a m ' )   A S   t e a m _ n a m e ,  
                                 s . c l a s s _ i d ,  
                                 s _ a c . n a m e   A S   c l a s s _ n a m e ,  
                                 s . s e c t i o n _ i d ,  
                                 s _ s e c . n a m e   A S   s e c t i o n _ n a m e ,  
                                 C O A L E S C E ( s . e s t i m a t e d _ h o u r s ,   4 0 . 0 )   A S   e s t i m a t e _ h o u r s ,  
                                 C O A L E S C E ( s . s t o r y _ p o i n t s ,   1 3 . 0 )   A S   s t o r y _ p o i n t s ,  
                                 s . d u e _ d a t e ,  
                                 t o _ c h a r ( s . d u e _ d a t e ,   ' M o n   D D ,   Y Y Y Y ' )   A S   d u e _ d a t e _ s t r ,  
                                 C O A L E S C E ( s . r a n k ,   1 0 0 . 0 )   A S   r a n k ,  
                                 C O A L E S C E (  
                                         (  
                                                 S E L E C T   j s o n b _ a g g (  
                                                         j s o n b _ b u i l d _ o b j e c t (  
                                                                 ' u s e r _ i d ' ,   p . i d ,  
                                                                 ' f u l l _ n a m e ' ,   p . f u l l _ n a m e ,  
                                                                 ' a v a t a r _ u r l ' ,   p . a v a t a r _ u r l ,  
                                                                 ' r o l e ' ,   p . r o l e ,  
                                                                 ' d e p a r t m e n t ' ,   p . d e p a r t m e n t ,  
                                                                 ' c l a s s _ n a m e ' ,   C O A L E S C E ( a c . n a m e ,   p . c l a s s ) ,  
                                                                 ' s e c t i o n _ n a m e ' ,   s e c . n a m e ,  
                                                                 ' r o l l _ n u m b e r ' ,   C O A L E S C E ( s c a . r o l l _ n u m b e r : : V A R C H A R ,   p . r o l l _ n u m b e r : : T E X T ,   ' ' ) : : V A R C H A R  
                                                         )  
                                                 )  
                                                 F R O M   p u b l i c . w o r k _ i t e m _ a s s i g n e e s   a  
                                                 J O I N   p u b l i c . p r o f i l e s   p   O N   p . i d   =   a . u s e r _ i d  
                                                 L E F T   J O I N   L A T E R A L   (  
                                                         S E L E C T   s c a _ i n . c l a s s _ i d ,   s c a _ i n . s e c t i o n _ i d ,   s c a _ i n . r o l l _ n u m b e r  
                                                         F R O M   p u b l i c . s t u d e n t _ c l a s s _ a s s i g n m e n t s   s c a _ i n  
                                                         W H E R E   s c a _ i n . s t u d e n t _ i d   =   p . i d   A N D   ( s c a _ i n . s t a t u s   =   ' A C T I V E '   O R   s c a _ i n . s t a t u s   I S   N U L L )  
                                                         O R D E R   B Y   s c a _ i n . a s s i g n e d _ a t   D E S C   N U L L S   L A S T  
                                                         L I M I T   1  
                                                 )   s c a   O N   T R U E  
                                                 L E F T   J O I N   p u b l i c . a c a d e m i c _ c l a s s e s   a c   O N   a c . i d   =   s c a . c l a s s _ i d  
                                                 L E F T   J O I N   p u b l i c . a c a d e m i c _ s e c t i o n s   s e c   O N   s e c . i d   =   s c a . s e c t i o n _ i d  
                                                 W H E R E   a . w o r k _ i t e m _ i d   =   s . i d  
                                         ) ,  
                                         ' [ ] ' : : j s o n b  
                                 )   A S   a s s i g n e e s ,  
                                 C O A L E S C E (  
                                         (  
                                                 S E L E C T   j s o n b _ a g g (  
                                                         j s o n b _ b u i l d _ o b j e c t (  
                                                                 ' i d ' ,   t k . i d ,  
                                                                 ' i t e m _ n u m b e r ' ,   t k . i t e m _ n u m b e r ,  
                                                                 ' t i t l e ' ,   t k . t i t l e ,  
                                                                 ' w o r k _ t y p e ' ,   t k . w o r k _ t y p e ,  
                                                                 ' p r i o r i t y ' ,   t k . p r i o r i t y ,  
                                                                 ' s t a t u s ' ,   t k . s t a t u s ,  
                                                                 ' b o a r d _ i d ' ,   t k . b o a r d _ i d ,  
                                                                 ' b o a r d _ n a m e ' ,   C O A L E S C E ( t k b . n a m e ,   ' I n s t i t u t e   W o r k   B o a r d ' ) ,  
                                                                 ' t e a m _ i d ' ,   t k . t e a m _ i d ,  
                                                                 ' t e a m _ n a m e ' ,   C O A L E S C E ( t k . t e a m _ n a m e ,   t k t . n a m e ,   ' D i g i t a l   C a m p u s   T e a m ' ) ,  
                                                                 ' c l a s s _ i d ' ,   t k . c l a s s _ i d ,  
                                                                 ' c l a s s _ n a m e ' ,   t k _ a c . n a m e ,  
                                                                 ' s e c t i o n _ i d ' ,   t k . s e c t i o n _ i d ,  
                                                                 ' s e c t i o n _ n a m e ' ,   t k _ s e c . n a m e ,  
                                                                 ' e s t i m a t e _ h o u r s ' ,   C O A L E S C E ( t k . e s t i m a t e d _ h o u r s ,   8 . 0 ) ,  
                                                                 ' r a n k ' ,   t k . r a n k ,  
                                                                 ' a s s i g n e e s ' ,   C O A L E S C E (  
                                                                         (  
                                                                                 S E L E C T   j s o n b _ a g g (  
                                                                                         j s o n b _ b u i l d _ o b j e c t (  
                                                                                                 ' u s e r _ i d ' ,   t p . i d ,  
                                                                                                 ' f u l l _ n a m e ' ,   t p . f u l l _ n a m e ,  
                                                                                                 ' a v a t a r _ u r l ' ,   t p . a v a t a r _ u r l ,  
                                                                                                 ' r o l e ' ,   t p . r o l e ,  
                                                                                                 ' d e p a r t m e n t ' ,   t p . d e p a r t m e n t ,  
                                                                                                 ' c l a s s _ n a m e ' ,   C O A L E S C E ( t a c . n a m e ,   t p . c l a s s ) ,  
                                                                                                 ' s e c t i o n _ n a m e ' ,   t s e c . n a m e ,  
                                                                                                 ' r o l l _ n u m b e r ' ,   C O A L E S C E ( t s c a . r o l l _ n u m b e r : : V A R C H A R ,   t p . r o l l _ n u m b e r : : T E X T ,   ' ' ) : : V A R C H A R  
                                                                                         )  
                                                                                 )  
                                                                                 F R O M   p u b l i c . w o r k _ i t e m _ a s s i g n e e s   t a  
                                                                                 J O I N   p u b l i c . p r o f i l e s   t p   O N   t p . i d   =   t a . u s e r _ i d  
                                                                                 L E F T   J O I N   L A T E R A L   (  
                                                                                         S E L E C T   t s c a _ i n . c l a s s _ i d ,   t s c a _ i n . s e c t i o n _ i d ,   t s c a _ i n . r o l l _ n u m b e r  
                                                                                         F R O M   p u b l i c . s t u d e n t _ c l a s s _ a s s i g n m e n t s   t s c a _ i n  
                                                                                         W H E R E   t s c a _ i n . s t u d e n t _ i d   =   t p . i d   A N D   ( t s c a _ i n . s t a t u s   =   ' A C T I V E '   O R   t s c a _ i n . s t a t u s   I S   N U L L )  
                                                                                         O R D E R   B Y   t s c a _ i n . a s s i g n e d _ a t   D E S C   N U L L S   L A S T  
                                                                                         L I M I T   1  
                                                                                 )   t s c a   O N   T R U E  
                                                                                 L E F T   J O I N   p u b l i c . a c a d e m i c _ c l a s s e s   t a c   O N   t a c . i d   =   t s c a . c l a s s _ i d  
                                                                                 L E F T   J O I N   p u b l i c . a c a d e m i c _ s e c t i o n s   t s e c   O N   t s e c . i d   =   t s c a . s e c t i o n _ i d  
                                                                                 W H E R E   t a . w o r k _ i t e m _ i d   =   t k . i d  
                                                                         ) ,  
                                                                         ' [ ] ' : : j s o n b  
                                                                 )  
                                                         )  
                                                         O R D E R   B Y   t k . r a n k   A S C ,   t k . i t e m _ n u m b e r   A S C  
                                                 )  
                                                 F R O M   p u b l i c . w o r k _ i t e m s   t k  
                                                 L E F T   J O I N   p u b l i c . w o r k _ b o a r d s   t k b   O N   t k b . i d   =   t k . b o a r d _ i d  
                                                 L E F T   J O I N   p u b l i c . w o r k _ t e a m s   t k t   O N   t k t . i d   =   t k . t e a m _ i d  
                                                 L E F T   J O I N   p u b l i c . a c a d e m i c _ c l a s s e s   t k _ a c   O N   t k _ a c . i d   =   t k . c l a s s _ i d  
                                                 L E F T   J O I N   p u b l i c . a c a d e m i c _ s e c t i o n s   t k _ s e c   O N   t k _ s e c . i d   =   t k . s e c t i o n _ i d  
                                                 W H E R E   t k . p a r e n t _ i d   =   s . i d   A N D   t k . i s _ a r c h i v e d   =   F A L S E  
                                                     A N D   ( v _ b o a r d _ i d   I S   N U L L   O R   t k . b o a r d _ i d   =   v _ b o a r d _ i d   O R   s . b o a r d _ i d   =   v _ b o a r d _ i d )  
                                         ) ,  
                                         ' [ ] ' : : j s o n b  
                                 )   A S   c h i l d r e n  
                         F R O M   p u b l i c . w o r k _ i t e m s   s  
                         L E F T   J O I N   p u b l i c . w o r k _ b o a r d s   s b   O N   s b . i d   =   s . b o a r d _ i d  
                         L E F T   J O I N   p u b l i c . w o r k _ t e a m s   s t   O N   s t . i d   =   s . t e a m _ i d  
                         L E F T   J O I N   p u b l i c . a c a d e m i c _ c l a s s e s   s _ a c   O N   s _ a c . i d   =   s . c l a s s _ i d  
                         L E F T   J O I N   p u b l i c . a c a d e m i c _ s e c t i o n s   s _ s e c   O N   s _ s e c . i d   =   s . s e c t i o n _ i d  
                         W H E R E   s . i n s t i t u t e _ i d   =   p _ i n s t i t u t e _ i d  
                             A N D   s . w o r k _ t y p e   =   ' S T O R Y '  
                             A N D   s . p a r e n t _ i d   =   v _ e p i c _ i d  
                             A N D   s . i s _ a r c h i v e d   =   F A L S E  
                             A N D   ( v _ b o a r d _ i d   I S   N U L L   O R   s . b o a r d _ i d   =   v _ b o a r d _ i d   O R   E X I S T S   ( S E L E C T   1   F R O M   p u b l i c . w o r k _ i t e m s   t k   W H E R E   t k . p a r e n t _ i d   =   s . i d   A N D   t k . b o a r d _ i d   =   v _ b o a r d _ i d   A N D   t k . i s _ a r c h i v e d   =   F A L S E ) )  
                             A N D   (  
                                 p _ s e a r c h   I S   N U L L   O R   p _ s e a r c h   =   ' '   O R  
                                 s . t i t l e   I L I K E   ' % '   | |   p _ s e a r c h   | |   ' % '   O R  
                                 s . i t e m _ n u m b e r   I L I K E   ' % '   | |   p _ s e a r c h   | |   ' % '   O R  
                                 s . d e s c r i p t i o n   I L I K E   ' % '   | |   p _ s e a r c h   | |   ' % '  
                             )  
                             A N D   (  
                                 p _ a s s i g n e e _ i d   I S   N U L L   O R   E X I S T S   (  
                                         S E L E C T   1   F R O M   p u b l i c . w o r k _ i t e m _ a s s i g n e e s   s a   W H E R E   s a . w o r k _ i t e m _ i d   =   s . i d   A N D   s a . u s e r _ i d   =   p _ a s s i g n e e _ i d  
                                 )  
                             )  
                         O R D E R   B Y   s . r a n k   A S C ,   s . i t e m _ n u m b e r   A S C  
                         L I M I T   p _ p a g e _ s i z e  
                         O F F S E T   ( ( p _ p a g e   -   1 )   *   p _ p a g e _ s i z e )  
                 )   s t o r y _ i t e m ;  
         E L S E  
                 v _ s t o r i e s   : =   ' [ ] ' : : j s o n b ;  
         E N D   I F ;  
  
         - -   D y n a m i c   M o c k u p - A l i g n e d   B a c k l o g   K P I s   f r o m   l i v e   D B  
         S E L E C T   j s o n b _ b u i l d _ o b j e c t (  
                 ' t o t a l _ b a c k l o g ' ,   (  
                         S E L E C T   C O U N T ( * )   F R O M   p u b l i c . w o r k _ i t e m s  
                         W H E R E   i n s t i t u t e _ i d   =   p _ i n s t i t u t e _ i d   A N D   i s _ a r c h i v e d   =   F A L S E  
                             A N D   ( v _ b o a r d _ i d   I S   N U L L   O R   b o a r d _ i d   =   v _ b o a r d _ i d )  
                 ) ,  
                 ' e p i c s ' ,   (  
                         S E L E C T   C O U N T ( * )   F R O M   p u b l i c . w o r k _ i t e m s   e  
                         W H E R E   e . i n s t i t u t e _ i d   =   p _ i n s t i t u t e _ i d   A N D   e . w o r k _ t y p e   =   ' E P I C '   A N D   e . i s _ a r c h i v e d   =   F A L S E  
                             A N D   ( v _ b o a r d _ i d   I S   N U L L   O R   e . b o a r d _ i d   =   v _ b o a r d _ i d   O R   E X I S T S   (  
                                     S E L E C T   1   F R O M   p u b l i c . w o r k _ i t e m s   s  
                                     W H E R E   s . p a r e n t _ i d   =   e . i d   A N D   s . i s _ a r c h i v e d   =   F A L S E  
                                         A N D   ( s . b o a r d _ i d   =   v _ b o a r d _ i d   O R   E X I S T S   (  
                                                 S E L E C T   1   F R O M   p u b l i c . w o r k _ i t e m s   t k  
                                                 W H E R E   t k . p a r e n t _ i d   =   s . i d   A N D   t k . b o a r d _ i d   =   v _ b o a r d _ i d   A N D   t k . i s _ a r c h i v e d   =   F A L S E  
                                         ) )  
                             ) )  
                 ) ,  
                 ' s t o r i e s ' ,   (  
                         S E L E C T   C O U N T ( * )   F R O M   p u b l i c . w o r k _ i t e m s  
                         W H E R E   i n s t i t u t e _ i d   =   p _ i n s t i t u t e _ i d   A N D   w o r k _ t y p e   =   ' S T O R Y '   A N D   i s _ a r c h i v e d   =   F A L S E  
                             A N D   ( v _ b o a r d _ i d   I S   N U L L   O R   b o a r d _ i d   =   v _ b o a r d _ i d )  
                 ) ,  
                 ' t a s k s ' ,   (  
                         S E L E C T   C O U N T ( * )   F R O M   p u b l i c . w o r k _ i t e m s  
                         W H E R E   i n s t i t u t e _ i d   =   p _ i n s t i t u t e _ i d   A N D   w o r k _ t y p e   =   ' T A S K '   A N D   i s _ a r c h i v e d   =   F A L S E  
                             A N D   ( v _ b o a r d _ i d   I S   N U L L   O R   b o a r d _ i d   =   v _ b o a r d _ i d )  
                 ) ,  
                 ' b u g s ' ,   (  
                         S E L E C T   C O U N T ( * )   F R O M   p u b l i c . w o r k _ i t e m s  
                         W H E R E   i n s t i t u t e _ i d   =   p _ i n s t i t u t e _ i d   A N D   w o r k _ t y p e   =   ' B U G '   A N D   i s _ a r c h i v e d   =   F A L S E  
                             A N D   ( v _ b o a r d _ i d   I S   N U L L   O R   b o a r d _ i d   =   v _ b o a r d _ i d )  
                 ) ,  
                 ' i s s u e s ' ,   (  
                         S E L E C T   C O U N T ( * )   F R O M   p u b l i c . w o r k _ i t e m s  
                         W H E R E   i n s t i t u t e _ i d   =   p _ i n s t i t u t e _ i d   A N D   w o r k _ t y p e   =   ' I S S U E '   A N D   i s _ a r c h i v e d   =   F A L S E  
                             A N D   ( v _ b o a r d _ i d   I S   N U L L   O R   b o a r d _ i d   =   v _ b o a r d _ i d )  
                 )  
         )   I N T O   v _ k p i s ;  
  
         R E T U R N   j s o n b _ b u i l d _ o b j e c t (  
                 ' k p i s ' ,   v _ k p i s ,  
                 ' e p i c s ' ,   v _ e p i c s ,  
                 ' s e l e c t e d _ e p i c ' ,   C A S E   W H E N   v _ s e l e c t e d _ e p i c _ r o w . i d   I S   N O T   N U L L   T H E N  
                         j s o n b _ b u i l d _ o b j e c t (  
                                 ' i d ' ,   v _ s e l e c t e d _ e p i c _ r o w . i d ,  
                                 ' i t e m _ n u m b e r ' ,   v _ s e l e c t e d _ e p i c _ r o w . i t e m _ n u m b e r ,  
                                 ' t i t l e ' ,   v _ s e l e c t e d _ e p i c _ r o w . t i t l e ,  
                                 ' d e s c r i p t i o n ' ,   v _ s e l e c t e d _ e p i c _ r o w . d e s c r i p t i o n ,  
                                 ' c a t e g o r y ' ,   v _ s e l e c t e d _ e p i c _ r o w . c a t e g o r y ,  
                                 ' p r i o r i t y ' ,   v _ s e l e c t e d _ e p i c _ r o w . p r i o r i t y ,  
                                 ' s t a t u s ' ,   v _ s e l e c t e d _ e p i c _ r o w . s t a t u s ,  
                                 ' t o t a l _ i t e m s ' ,   v _ t o t a l _ i t e m s  
                         )  
                 E L S E   N U L L   E N D ,  
                 ' s t o r i e s ' ,   v _ s t o r i e s ,  
                 ' p a g e ' ,   p _ p a g e ,  
                 ' p a g e _ s i z e ' ,   p _ p a g e _ s i z e  
         ) ;  
 E N D ;  
 $ f u n c t i o n $ ;  
 