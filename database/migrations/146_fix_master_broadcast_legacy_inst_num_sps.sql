-- =============================================================================
-- Migration 143: Fix Master broadcast SP column references where legacy_inst_num
-- was duplicated as institute_id during branding cleanup.
-- =============================================================================

CREATE OR REPLACE FUNCTION public.sp_create_broadcast(
    p_institute_id uuid,
    p_title character varying,
    p_description text,
    p_category character varying,
    p_privacy character varying,
    p_stream_quality character varying,
    p_bitrate_mode character varying,
    p_session_id uuid DEFAULT NULL::uuid,
    p_host_name character varying DEFAULT NULL::character varying,
    p_meeting_mode character varying DEFAULT NULL::character varying,
    p_source_mode character varying DEFAULT 'camera'::character varying
) RETURNS jsonb
    LANGUAGE plpgsql
AS $$
DECLARE
    v_code varchar(50);
    v_new_id integer;
    v_inst_id integer;
    v_res varchar(50);
    v_kbps integer;
    v_mode varchar(32);
    v_src varchar(32);
    v_room text;
BEGIN
    v_inst_id := public.fn_broadcast_inst_id(p_institute_id);
    v_code := 'BC-' || to_char(CURRENT_TIMESTAMP, 'YYYYMMDD-HH24MISS') || '-' || LPAD((FLOOR(RANDOM() * 1000))::INT::TEXT, 3, '0');
    v_res := CASE
        WHEN p_stream_quality ILIKE '%4K%' THEN '2160p'
        WHEN p_stream_quality ILIKE '%720%' THEN '720p'
        WHEN p_stream_quality ILIKE '%480%' THEN '480p'
        ELSE '1080p'
    END;
    v_kbps := CASE
        WHEN p_bitrate_mode ILIKE '%6000%' THEN 6000
        WHEN p_bitrate_mode ILIKE '%3500%' THEN 3500
        WHEN p_bitrate_mode ILIKE '%1500%' THEN 1500
        WHEN v_res = '2160p' THEN 8000
        WHEN v_res = '720p' THEN 2500
        ELSE 4500
    END;
    v_mode := COALESCE(NULLIF(LOWER(TRIM(p_meeting_mode)), ''), CASE WHEN p_session_id IS NOT NULL THEN 'online' ELSE 'offline' END);
    IF v_mode NOT IN ('online', 'offline') THEN
        v_mode := CASE WHEN p_session_id IS NOT NULL THEN 'online' ELSE 'offline' END;
    END IF;
    v_src := COALESCE(NULLIF(LOWER(TRIM(p_source_mode)), ''), 'camera');
    IF v_src NOT IN ('camera', 'screen', 'whiteboard', 'camera_whiteboard', 'screen_camera') THEN
        v_src := 'camera';
    END IF;

    INSERT INTO public.live_broadcasts (
        broadcast_code, legacy_inst_num, institute_id, session_id, host_name,
        title, description, category, privacy,
        stream_quality, bitrate_mode, resolution, target_bitrate_kbps, actual_bitrate_kbps,
        status, meeting_mode, source_mode,
        is_whiteboard_active
    ) VALUES (
        v_code, v_inst_id, p_institute_id, p_session_id, p_host_name,
        COALESCE(NULLIF(TRIM(p_title), ''), 'Untitled Live Stream'),
        COALESCE(p_description, ''),
        COALESCE(NULLIF(p_category, ''), 'Education'),
        COALESCE(NULLIF(p_privacy, ''), 'Public'),
        COALESCE(NULLIF(p_stream_quality, ''), '1080p (Full HD)'),
        COALESCE(NULLIF(p_bitrate_mode, ''), 'Auto (Recommended)'),
        v_res, v_kbps, v_kbps,
        'draft', v_mode, v_src,
        v_src IN ('whiteboard', 'camera_whiteboard')
    ) RETURNING id INTO v_new_id;

    v_room := COALESCE(p_session_id::text, 'studio-' || REPLACE(p_institute_id::text, '-', '') || '-bc-' || v_new_id::text);
    UPDATE public.live_broadcasts SET livekit_room_name = v_room WHERE id = v_new_id;

    PERFORM public.sp_seed_broadcast_destinations_if_empty(v_new_id, p_institute_id);

    RETURN jsonb_build_object(
        'success', TRUE,
        'broadcastId', v_new_id,
        'broadcastCode', v_code,
        'livekitRoomName', v_room,
        'meetingMode', v_mode,
        'sourceMode', v_src,
        'message', 'Broadcast created successfully'
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.sp_schedule_broadcast_v2(
    p_institute_id uuid,
    p_title character varying,
    p_description text,
    p_class_subject character varying,
    p_scheduled_time timestamp with time zone,
    p_platform character varying,
    p_privacy character varying,
    p_quality character varying,
    p_session_id uuid DEFAULT NULL::uuid
) RETURNS jsonb
    LANGUAGE plpgsql
AS $$
DECLARE
    v_code varchar(50);
    v_new_id integer;
    v_inst_id integer;
BEGIN
    v_inst_id := public.fn_broadcast_inst_id(p_institute_id);
    v_code := 'SCHED-' || to_char(CURRENT_TIMESTAMP, 'YYYYMMDD-HH24MISS') || '-' || LPAD((FLOOR(RANDOM() * 1000))::INT::TEXT, 3, '0');

    INSERT INTO public.live_broadcasts (
        broadcast_code, legacy_inst_num, institute_id, session_id, title, description,
        class_subject_label, scheduled_start_time, privacy, stream_quality, status, metadata
    ) VALUES (
        v_code, v_inst_id, p_institute_id, p_session_id,
        COALESCE(NULLIF(TRIM(p_title), ''), 'Scheduled Live Broadcast'),
        COALESCE(p_description, ''),
        COALESCE(NULLIF(TRIM(p_class_subject), ''), p_title),
        p_scheduled_time,
        COALESCE(NULLIF(p_privacy, ''), 'Public'),
        COALESCE(NULLIF(p_quality, ''), '1080p (Full HD)'),
        'scheduled',
        jsonb_build_object('primary_platform', COALESCE(NULLIF(p_platform, ''), 'youtube'))
    ) RETURNING id INTO v_new_id;

    PERFORM public.sp_seed_broadcast_destinations_if_empty(v_new_id, p_institute_id);

    RETURN jsonb_build_object('success', TRUE, 'broadcastId', v_new_id, 'broadcastCode', v_code, 'message', 'Broadcast scheduled successfully');
END;
$$;

CREATE OR REPLACE FUNCTION public.sp_get_broadcast_settings_v2(p_institute_id uuid) RETURNS jsonb
    LANGUAGE plpgsql
AS $$
DECLARE
    v_s public.broadcast_settings%ROWTYPE;
    v_inst_id integer;
BEGIN
    SELECT * INTO v_s FROM public.broadcast_settings WHERE institute_id = p_institute_id LIMIT 1;
    IF NOT FOUND THEN
        v_inst_id := public.fn_broadcast_inst_id(p_institute_id);
        INSERT INTO public.broadcast_settings (legacy_inst_num, institute_id)
        VALUES (v_inst_id, p_institute_id)
        ON CONFLICT (institute_id) WHERE institute_id IS NOT NULL
        DO UPDATE SET updated_at = CURRENT_TIMESTAMP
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
$$;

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
) RETURNS jsonb
    LANGUAGE plpgsql
AS $$
DECLARE
    v_inst_id integer;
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
        ON CONFLICT (institute_id) WHERE institute_id IS NOT NULL DO UPDATE SET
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
$$;
