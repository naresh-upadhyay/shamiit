-- ============================================================================
-- Migration 029: SHAMIIT (SHAMI Innovation & Technologies LLP) Branding Cleanup
-- ============================================================================
-- Replaces legacy EduSHAMIIT / instituteerp.com organization, email, default,
-- and legal strings with SHAMIIT (SHAMI Innovation & Technologies LLP / shamiit.com)
-- while preserving internal compatibility identifiers (vault key, 'edushamiit'
-- virtual_meeting_provider code, and legacy '%meet.edushamiit.com%' matcher).
-- ============================================================================

-- 1. Update schema column defaults to SHAMIIT defaults
ALTER TABLE IF EXISTS public.system_configurations
    ALTER COLUMN contact_email SET DEFAULT 'support@shamiit.com',
    ALTER COLUMN contact_address SET DEFAULT 'SHAMI Innovation & Technologies LLP, Plot No. 123, Tech Park, Sector 62, Noida, Uttar Pradesh - 201309, India';

ALTER TABLE IF EXISTS public.sms_gateway_templates
    ALTER COLUMN application_name SET DEFAULT 'SHAMIIT';

ALTER TABLE IF EXISTS public.live_classes
    ALTER COLUMN platform SET DEFAULT 'SHAMIIT';

ALTER TABLE IF EXISTS public.broadcast_settings
    ALTER COLUMN custom_rtmp_url SET DEFAULT 'rtmp://live.shamiit.internal/stream';

ALTER TABLE IF EXISTS public.payment_bridge_settings
    ALTER COLUMN server_url SET DEFAULT 'https://shamiit.com/api/v1/payments';

ALTER TABLE IF EXISTS public.payment_intents
    ALTER COLUMN upi_vpa SET DEFAULT 'shamiit@ybl';

-- 2. Update live metadata/configuration rows to SHAMIIT (SHAMI Innovation & Technologies LLP)
UPDATE public.system_configurations
SET contact_email = 'support@shamiit.com',
    contact_address = CASE
        WHEN contact_address ILIKE '%Institute ERP Solutions%' THEN 'SHAMI Innovation & Technologies LLP, Plot No. 123, Tech Park, Sector 62, Noida, Uttar Pradesh - 201309, India'
        ELSE contact_address
    END
WHERE contact_email = 'support@instituteerp.com'
   OR contact_address ILIKE '%Institute ERP Solutions%';

UPDATE public.master_roles
SET description = REPLACE(description, 'EduSHAMIIT B2B Partners', 'SHAMIIT B2B Partners')
WHERE description ILIKE '%EduSHAMIIT%';

UPDATE public.leaderboard_badges
SET description = REPLACE(description, 'EduSHAMIIT Partner', 'SHAMIIT Partner')
WHERE description ILIKE '%EduSHAMIIT%';

UPDATE public.sms_gateway_templates
SET application_name = 'SHAMIIT'
WHERE application_name ILIKE '%EduSHAMIIT%';

UPDATE public.agreement_versions
SET approved_by_legal = CASE
        WHEN approved_by_legal ILIKE '%EduSHAMIIT%' THEN 'Office of Legal Counsel - SHAMI Innovation & Technologies LLP'
        ELSE approved_by_legal
    END,
    content_markdown = CASE
        WHEN content_markdown ILIKE '%EduSHAMIIT%' THEN REPLACE(content_markdown, 'EduSHAMIIT', 'SHAMIIT')
        ELSE content_markdown
    END
WHERE approved_by_legal ILIKE '%EduSHAMIIT%'
   OR content_markdown ILIKE '%EduSHAMIIT%';

UPDATE public.broadcast_settings
SET custom_rtmp_url = REPLACE(custom_rtmp_url, 'live.edushamiit.internal', 'live.shamiit.internal')
WHERE custom_rtmp_url ILIKE '%edushamiit%';

UPDATE public.audit_logs
SET user_email = 'system@shamiit.com'
WHERE user_email = 'system@instituteerp.com';

UPDATE public.institutes
SET name = 'SHAMIIT India Hub'
WHERE name = 'EduSHAMIIT India Hub';

DO $$
BEGIN
    IF to_regclass('public.contact_page_configs') IS NOT NULL THEN
        UPDATE public.contact_page_configs
        SET draft_config = REPLACE(
                REPLACE(draft_config::text, 'support@instituteerp.com', 'support@shamiit.com'),
                'Institute ERP Solutions Pvt. Ltd.', 'SHAMI Innovation & Technologies LLP'
            )::jsonb,
            published_config = REPLACE(
                REPLACE(published_config::text, 'support@instituteerp.com', 'support@shamiit.com'),
                'Institute ERP Solutions Pvt. Ltd.', 'SHAMI Innovation & Technologies LLP'
            )::jsonb
        WHERE draft_config::text ~* 'instituteerp|Institute ERP Solutions'
           OR published_config::text ~* 'instituteerp|Institute ERP Solutions';
    END IF;
END $$;

-- 3. Update stored procedures & functions

CREATE OR REPLACE FUNCTION public.fn_get_gateway_profile(p_institute_id uuid, p_gateway_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $function$
DECLARE
  v_gw RECORD;
  v_ops JSONB;
  v_logs JSONB;
  v_result JSONB;
BEGIN
  SELECT *
  INTO v_gw
  FROM public.campus_iot_gateways
  WHERE id = p_gateway_id AND institute_id = p_institute_id;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'error', 'Gateway not found');
  END IF;

  -- Operations Log
  SELECT COALESCE(jsonb_agg(
    jsonb_build_object(
      'id', op.id,
      'operation_type', op.operation_type,
      'initiated_by', op.initiated_by,
      'status', op.status,
      'details', op.details,
      'timestamp', TO_CHAR(op.created_at, 'DD Mon YYYY, HH:MI AM')
    ) ORDER BY op.created_at DESC
  ), '[]'::jsonb)
  INTO v_ops
  FROM public.iot_gateway_operations op
  WHERE op.gateway_id = p_gateway_id AND op.institute_id = p_institute_id;

  -- Integration Logs for this Gateway
  SELECT COALESCE(jsonb_agg(
    jsonb_build_object(
      'id', l.id,
      'source', l.source,
      'severity', l.severity,
      'protocol', l.protocol,
      'event', l.event,
      'message', l.message,
      'correlation_id', l.correlation_id,
      'timestamp', TO_CHAR(l.created_at, 'DD Mon YYYY, HH:MI AM')
    ) ORDER BY l.created_at DESC
  ), '[]'::jsonb)
  INTO v_logs
  FROM public.iot_integration_logs l
  WHERE l.gateway_id = p_gateway_id AND l.institute_id = p_institute_id;

  v_result := jsonb_build_object(
    'success', true,
    'gateway', jsonb_build_object(
      'id', v_gw.id,
      'gateway_code', v_gw.gateway_code,
      'gateway_name', v_gw.gateway_name,
      'gateway_type', v_gw.gateway_type,
      'ip_address', v_gw.ip_address,
      'mac_address', v_gw.mac_address,
      'protocols', COALESCE(v_gw.protocols, v_gw.protocol, 'MQTT, Modbus'),
      'location_path', COALESCE(v_gw.location_path, 'Main Block'),
      'status', COALESCE(v_gw.status, CASE WHEN v_gw.is_online THEN 'online' ELSE 'offline' END),
      'is_online', COALESCE(v_gw.is_online, true),
      'connected_devices_count', COALESCE(v_gw.connected_devices_count, 0),
      'cpu_usage_pct', COALESCE(v_gw.cpu_usage_pct, 18.5),
      'memory_usage_pct', COALESCE(v_gw.memory_usage_pct, 42.0),
      'temperature_celsius', COALESCE(v_gw.temperature_celsius, 38.2),
      'uptime_display', COALESCE(v_gw.uptime_display, '15 days, 08:36:21 (99.6%)'),
      'firmware_version', COALESCE(v_gw.firmware_version, 'v2.4.0'),
      'firmware_update_available', v_gw.firmware_update_available,
      'serial_number', COALESCE(v_gw.serial_number, 'SN-GW-2025-' || SUBSTRING(v_gw.gateway_code FROM 4)),
      'model', COALESCE(v_gw.model, 'EdgeRouter IoT X-400'),
      'manufacturer', COALESCE(v_gw.manufacturer, 'SHAMIIT Embedded'),
      'hardware_version', COALESCE(v_gw.hardware_version, 'HW-Rev3'),
      'last_heartbeat', TO_CHAR(COALESCE(v_gw.last_heartbeat_at, NOW()), 'DD Mon YYYY, HH:MI AM')
    ),
    'operations', v_ops,
    'logs', v_logs
  );

  RETURN v_result;
END;
$function$
;

CREATE OR REPLACE FUNCTION public.fn_list_campus_gateways(p_institute_id uuid, p_search text DEFAULT NULL::text, p_status text DEFAULT NULL::text, p_protocol text DEFAULT NULL::text, p_gateway_type text DEFAULT NULL::text, p_location text DEFAULT NULL::text, p_building_id uuid DEFAULT NULL::uuid, p_floor_id uuid DEFAULT NULL::uuid, p_sort_by text DEFAULT 'gateway_name'::text, p_sort_dir text DEFAULT 'ASC'::text, p_limit integer DEFAULT 10, p_offset integer DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $function$
DECLARE
  v_total INT := 0;
  v_gateways JSONB := '[]'::jsonb;
  v_result JSONB;
BEGIN
  SELECT COUNT(*)
  INTO v_total
  FROM public.campus_iot_gateways gw
  WHERE gw.institute_id = p_institute_id
    AND (p_search IS NULL OR p_search = '' OR
         gw.gateway_name ILIKE '%' || p_search || '%' OR
         gw.gateway_code ILIKE '%' || p_search || '%' OR
         gw.ip_address ILIKE '%' || p_search || '%' OR
         gw.location_path ILIKE '%' || p_search || '%')
    AND (p_status IS NULL OR p_status = 'All Status' OR gw.status = LOWER(p_status) OR (LOWER(p_status) = 'online' AND gw.is_online = true) OR (LOWER(p_status) = 'offline' AND gw.is_online = false))
    AND (p_protocol IS NULL OR p_protocol = 'All Protocols' OR gw.protocols ILIKE '%' || p_protocol || '%' OR gw.protocol ILIKE '%' || p_protocol || '%')
    AND (p_gateway_type IS NULL OR p_gateway_type = 'All Types' OR gw.gateway_type = p_gateway_type)
    AND (p_location IS NULL OR p_location = 'All Locations' OR gw.location_path ILIKE '%' || p_location || '%')
    AND (p_building_id IS NULL OR gw.building_id = p_building_id)
    AND (p_floor_id IS NULL OR gw.floor_id = p_floor_id);

  SELECT COALESCE(jsonb_agg(gw_row), '[]'::jsonb)
  INTO v_gateways
  FROM (
    SELECT
      gw.id,
      gw.gateway_code,
      gw.gateway_name,
      gw.gateway_type,
      gw.ip_address,
      gw.mac_address,
      COALESCE(gw.protocols, gw.protocol, 'MQTT, Modbus') AS protocols,
      COALESCE(gw.location_path, 'Main Block') AS location_path,
      gw.building_id,
      gw.floor_id,
      gw.room_id,
      COALESCE(gw.status, CASE WHEN gw.is_online THEN 'online' ELSE 'offline' END) AS status,
      COALESCE(gw.is_online, true) AS is_online,
      COALESCE(gw.connected_devices_count, 0) AS connected_devices_count,
      COALESCE(gw.cpu_usage_pct, 18.5) AS cpu_usage_pct,
      COALESCE(gw.memory_usage_pct, 42.0) AS memory_usage_pct,
      COALESCE(gw.temperature_celsius, 38.2) AS temperature_celsius,
      COALESCE(gw.uptime_display, '15 days, 08:36:21 (99.6%)') AS uptime_display,
      COALESCE(gw.firmware_version, 'v2.4.0') AS firmware_version,
      gw.firmware_update_available,
      COALESCE(gw.serial_number, 'SN-GW-2025-' || SUBSTRING(gw.gateway_code FROM 4)) AS serial_number,
      COALESCE(gw.model, 'EdgeRouter IoT X-400') AS model,
      COALESCE(gw.manufacturer, 'SHAMIIT Embedded') AS manufacturer,
      COALESCE(gw.hardware_version, 'HW-Rev3') AS hardware_version,
      TO_CHAR(COALESCE(gw.last_heartbeat_at, NOW()), 'DD Mon YYYY, HH:MI AM') AS last_heartbeat,
      gw.created_at
    FROM public.campus_iot_gateways gw
    WHERE gw.institute_id = p_institute_id
      AND (p_search IS NULL OR p_search = '' OR
           gw.gateway_name ILIKE '%' || p_search || '%' OR
           gw.gateway_code ILIKE '%' || p_search || '%' OR
           gw.ip_address ILIKE '%' || p_search || '%' OR
           gw.location_path ILIKE '%' || p_search || '%')
      AND (p_status IS NULL OR p_status = 'All Status' OR gw.status = LOWER(p_status) OR (LOWER(p_status) = 'online' AND gw.is_online = true) OR (LOWER(p_status) = 'offline' AND gw.is_online = false))
      AND (p_protocol IS NULL OR p_protocol = 'All Protocols' OR gw.protocols ILIKE '%' || p_protocol || '%' OR gw.protocol ILIKE '%' || p_protocol || '%')
      AND (p_gateway_type IS NULL OR p_gateway_type = 'All Types' OR gw.gateway_type = p_gateway_type)
      AND (p_location IS NULL OR p_location = 'All Locations' OR gw.location_path ILIKE '%' || p_location || '%')
      AND (p_building_id IS NULL OR gw.building_id = p_building_id)
      AND (p_floor_id IS NULL OR gw.floor_id = p_floor_id)
    ORDER BY
      CASE WHEN LOWER(COALESCE(p_sort_by, 'gateway_name')) = 'gateway_name' AND LOWER(COALESCE(p_sort_dir, 'asc')) = 'desc' THEN LOWER(gw.gateway_name) END DESC NULLS LAST,
      CASE WHEN LOWER(COALESCE(p_sort_by, 'gateway_name')) = 'gateway_name' AND LOWER(COALESCE(p_sort_dir, 'asc')) <> 'desc' THEN LOWER(gw.gateway_name) END ASC NULLS LAST,
      CASE WHEN LOWER(p_sort_by) = 'gateway_code' AND LOWER(COALESCE(p_sort_dir, 'asc')) = 'desc' THEN LOWER(COALESCE(gw.gateway_code, '')) END DESC NULLS LAST,
      CASE WHEN LOWER(p_sort_by) = 'gateway_code' AND LOWER(COALESCE(p_sort_dir, 'asc')) <> 'desc' THEN LOWER(COALESCE(gw.gateway_code, '')) END ASC NULLS LAST,
      CASE WHEN LOWER(p_sort_by) = 'location_path' AND LOWER(COALESCE(p_sort_dir, 'asc')) = 'desc' THEN LOWER(COALESCE(gw.location_path, '')) END DESC NULLS LAST,
      CASE WHEN LOWER(p_sort_by) = 'location_path' AND LOWER(COALESCE(p_sort_dir, 'asc')) <> 'desc' THEN LOWER(COALESCE(gw.location_path, '')) END ASC NULLS LAST,
      CASE WHEN LOWER(p_sort_by) = 'protocols' AND LOWER(COALESCE(p_sort_dir, 'asc')) = 'desc' THEN LOWER(COALESCE(gw.protocols, gw.protocol, '')) END DESC NULLS LAST,
      CASE WHEN LOWER(p_sort_by) = 'protocols' AND LOWER(COALESCE(p_sort_dir, 'asc')) <> 'desc' THEN LOWER(COALESCE(gw.protocols, gw.protocol, '')) END ASC NULLS LAST,
      CASE WHEN LOWER(p_sort_by) = 'status' AND LOWER(COALESCE(p_sort_dir, 'asc')) = 'desc' THEN LOWER(COALESCE(gw.status, CASE WHEN gw.is_online THEN 'online' ELSE 'offline' END)) END DESC NULLS LAST,
      CASE WHEN LOWER(p_sort_by) = 'status' AND LOWER(COALESCE(p_sort_dir, 'asc')) <> 'desc' THEN LOWER(COALESCE(gw.status, CASE WHEN gw.is_online THEN 'online' ELSE 'offline' END)) END ASC NULLS LAST,
      CASE WHEN LOWER(p_sort_by) = 'connected_devices_count' AND LOWER(COALESCE(p_sort_dir, 'asc')) = 'desc' THEN COALESCE(gw.connected_devices_count, 0) END DESC NULLS LAST,
      CASE WHEN LOWER(p_sort_by) = 'connected_devices_count' AND LOWER(COALESCE(p_sort_dir, 'asc')) <> 'desc' THEN COALESCE(gw.connected_devices_count, 0) END ASC NULLS LAST,
      CASE WHEN LOWER(p_sort_by) IN ('last_heartbeat', 'last_heartbeat_at') AND LOWER(COALESCE(p_sort_dir, 'asc')) = 'desc' THEN COALESCE(gw.last_heartbeat_at, gw.created_at) END DESC NULLS LAST,
      CASE WHEN LOWER(p_sort_by) IN ('last_heartbeat', 'last_heartbeat_at') AND LOWER(COALESCE(p_sort_dir, 'asc')) <> 'desc' THEN COALESCE(gw.last_heartbeat_at, gw.created_at) END ASC NULLS LAST,
      LOWER(gw.gateway_name) ASC, gw.id ASC
    LIMIT p_limit OFFSET p_offset
  ) gw_row;

  v_result := jsonb_build_object(
    'success', true,
    'total', v_total,
    'gateways', v_gateways
  );

  RETURN v_result;
END;
$function$
;

CREATE OR REPLACE FUNCTION public.fn_lms_get_certificate_pdf_data(p_institute_id uuid, p_actor_id uuid, p_actor_role text, p_cert_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
AS $function$
DECLARE
    v_is_staff BOOLEAN := public.fn_lms_is_teaching_staff(p_actor_role);
    v_row JSONB;
BEGIN
    SELECT row_to_json(d)::jsonb INTO v_row
    FROM (
        SELECT cert.id, cert.student_id, cert.certificate_number, cert.certificate_title,
               cert.verification_token, cert.issued_at, cert.completion_pct, cert.final_score_pct,
               cert.xp_earned, cert.status,
               COALESCE(p.full_name, 'Student') AS student_name,
               COALESCE(c.title, 'Course') AS course_title,
               COALESCE(s.name, 'SHAMIIT') AS institute_name
        FROM public.lms_certificates cert
        JOIN public.profiles p ON p.id = cert.student_id
        JOIN public.courses c ON c.id = cert.course_id
        JOIN public.institutes s ON s.id = cert.institute_id
        WHERE cert.id = p_cert_id
          AND cert.institute_id = p_institute_id
          AND cert.deleted_at IS NULL
        LIMIT 1
    ) d;

    IF v_row IS NULL THEN
        RAISE EXCEPTION 'NOT_FOUND: Certificate not found';
    END IF;

    IF NOT v_is_staff AND (v_row->>'student_id')::UUID <> p_actor_id THEN
        RAISE EXCEPTION 'ACCESS_DENIED: You may only download your own certificate';
    END IF;

    RETURN v_row;
END;
$function$
;

CREATE OR REPLACE FUNCTION public.fn_mq_enqueue_messages(p_institute_id uuid, p_created_by uuid, p_payload jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
AS $function$
DECLARE
    v_channel TEXT := UPPER(TRIM(COALESCE(p_payload->>'channel', 'EMAIL')));
    v_msg_type TEXT := UPPER(TRIM(COALESCE(p_payload->>'message_type', 'GENERAL_BROADCAST')));
    v_title TEXT := COALESCE(NULLIF(TRIM(p_payload->>'message_title'), ''), 'Notification');
    v_subject TEXT := COALESCE(NULLIF(TRIM(p_payload->>'email_subject'), ''), v_title);
    v_body TEXT := COALESCE(p_payload->>'message_body', '');
    v_html_body TEXT := NULLIF(p_payload->>'html_body', '');
    v_priority TEXT := UPPER(TRIM(COALESCE(p_payload->>'priority', 'NORMAL')));
    v_schedule_mode TEXT := UPPER(TRIM(COALESCE(p_payload->>'schedule_mode', 'INSTANT')));
    v_frequency TEXT := UPPER(TRIM(COALESCE(p_payload->>'frequency', 'ONE_TIME')));
    v_status_req TEXT := UPPER(TRIM(COALESCE(p_payload->>'status', '')));
    v_scheduled_at TIMESTAMPTZ := COALESCE(NULLIF(p_payload->>'scheduled_at', '')::TIMESTAMPTZ, NOW());
    v_source_module TEXT := UPPER(TRIM(COALESCE(p_payload->>'source_module', 'ANNOUNCEMENTS')));
    v_source_entity_id UUID := NULLIF(p_payload->>'source_entity_id', '')::UUID;
    v_campus_id UUID := NULLIF(p_payload->>'campus_id', '')::UUID;
    v_template_id UUID := NULLIF(p_payload->>'template_id', '')::UUID;
    v_schedule_id UUID := NULLIF(p_payload->>'schedule_id', '')::UUID;
    v_attachments JSONB := COALESCE(p_payload->'attachments', '[]'::JSONB);
    v_extra_vars JSONB := COALESCE(p_payload->'dynamic_variables', '{}'::JSONB);
    v_metadata JSONB := COALESCE(p_payload->'metadata', '{}'::JSONB);
    v_deep_link TEXT := NULLIF(p_payload->>'deep_link', '');
    v_institute_name TEXT;
    v_chan_cfg JSONB;
    v_rule RECORD;
    v_sender TEXT;
    v_provider TEXT;
    v_cost_per_unit NUMERIC(10,4) := 0;
    v_max_retries INT := 3;
    v_retry_delay INT := 60;
    v_batch_id UUID;
    v_batch_code TEXT;
    v_recipients JSONB := COALESCE(p_payload->'recipients', '[]'::JSONB);
    v_rec JSONB;
    v_total INT := 0;
    v_queued INT := 0;
    v_suppressed INT := 0;
    v_duplicates INT := 0;
    v_created_ids UUID[] := ARRAY[]::UUID[];
    v_qid UUID;
    v_qcode TEXT;
    v_user_id UUID;
    v_rec_name TEXT;
    v_rec_type TEXT;
    v_contact TEXT;
    v_opt_in BOOLEAN;
    v_suppression TEXT;
    v_final_status TEXT;
    v_vars JSONB;
    v_ren_title JSONB;
    v_ren_subj JSONB;
    v_ren_body JSONB;
    v_ren_html JSONB;
    v_idem_key TEXT;
    v_prof RECORD;
BEGIN
    IF TRIM(v_body) = '' THEN
        RETURN jsonb_build_object('success', false, 'error', 'Message body cannot be empty');
    END IF;

    SELECT name INTO v_institute_name FROM public.institutes WHERE id = p_institute_id;
    v_chan_cfg := public.fn_mq_resolve_channel_config(p_institute_id, v_channel);
    v_provider := COALESCE(v_chan_cfg->>'provider_name', v_channel);
    v_cost_per_unit := COALESCE((v_chan_cfg->>'cost_per_unit')::NUMERIC, 0);

    SELECT * INTO v_rule
    FROM public.communication_delivery_rules
    WHERE institute_id = p_institute_id
      AND message_type IN (v_msg_type, 'DEFAULT')
      AND channel IN (v_channel, 'ALL')
      AND is_active = TRUE
    ORDER BY (message_type = v_msg_type) DESC, (channel = v_channel) DESC
    LIMIT 1;

    IF v_rule.id IS NOT NULL THEN
        v_max_retries := COALESCE(v_rule.max_retries, 3);
        v_retry_delay := COALESCE(v_rule.retry_delay_seconds, 60);
        v_sender := COALESCE(NULLIF(p_payload->>'sender_identity', ''), NULLIF(v_rule.sender_override, ''), NULLIF(v_chan_cfg->>'sender_identity', ''));
        IF v_status_req = '' AND v_schedule_mode = 'INSTANT' AND v_rule.delivery_mode = 'SCHEDULED' AND NULLIF(p_payload->>'scheduled_at', '') IS NULL THEN
            v_schedule_mode := 'SCHEDULED';
        END IF;
    ELSE
        v_sender := COALESCE(NULLIF(p_payload->>'sender_identity', ''), NULLIF(v_chan_cfg->>'sender_identity', ''));
    END IF;

    -- Resolve recipients from audience_filter if explicit recipients array is empty
    IF jsonb_array_length(v_recipients) = 0 AND p_payload ? 'audience_type' THEN
        SELECT (public.fn_mq_resolve_recipients(
            p_institute_id,
            p_payload->>'audience_type',
            v_channel,
            CASE WHEN p_payload ? 'target_user_ids' THEN ARRAY(SELECT jsonb_array_elements_text(p_payload->'target_user_ids'))::UUID[] ELSE NULL END,
            p_payload->>'target_class',
            p_payload->>'target_section',
            p_payload->>'target_department',
            v_campus_id,
            NULL,
            2000
        ))->'recipients' INTO v_recipients;
    END IF;

    v_total := jsonb_array_length(v_recipients);
    IF v_total = 0 THEN
        RETURN jsonb_build_object('success', false, 'error', 'No target recipients resolved for message');
    END IF;

    -- Create batch header
    v_batch_code := 'BATCH-' || LPAD(nextval('public.seq_comm_batch_code')::TEXT, 5, '0');
    INSERT INTO public.communication_queue_batches (
        batch_code, institute_id, campus_id, message_type, channel, title,
        audience_type, audience_summary, total_recipients, created_by
    ) VALUES (
        v_batch_code, p_institute_id, v_campus_id, v_msg_type, v_channel, v_title,
        COALESCE(p_payload->>'audience_type', 'CUSTOM'),
        COALESCE(p_payload->>'audience_summary', v_total || ' recipient(s)'),
        v_total, p_created_by
    ) RETURNING id INTO v_batch_id;

    FOR v_rec IN SELECT * FROM jsonb_array_elements(v_recipients)
    LOOP
        v_user_id := NULLIF(v_rec->>'user_id', '')::UUID;
        v_rec_name := COALESCE(NULLIF(v_rec->>'full_name', ''), NULLIF(v_rec->>'recipient_name', ''), 'Recipient');
        v_rec_type := UPPER(COALESCE(NULLIF(v_rec->>'recipient_type', ''), 'USER'));
        v_opt_in := COALESCE((v_rec->>'opt_in')::BOOLEAN, TRUE);
        v_suppression := NULL;

        IF v_user_id IS NOT NULL THEN
            SELECT p.*, w.full_name AS ward_name
            INTO v_prof
            FROM public.profiles p
            LEFT JOIN public.profiles w ON w.id = p.ward_student_id
            WHERE p.id = v_user_id AND p.institute_id = p_institute_id;

            IF v_prof.id IS NOT NULL THEN
                v_rec_name := COALESCE(NULLIF(v_rec_name, 'Recipient'), v_prof.full_name);
                IF v_channel = 'EMAIL' THEN
                    v_contact := COALESCE(NULLIF(v_rec->>'recipient_contact', ''), NULLIF(v_rec->>'email', ''), NULLIF(v_prof.email, ''), NULLIF(v_prof.guardian_email, ''));
                    v_opt_in := v_opt_in AND COALESCE(v_prof.email_notifications, TRUE);
                ELSIF v_channel IN ('SMS', 'WHATSAPP') THEN
                    v_contact := public.fn_comm_normalize_phone(COALESCE(NULLIF(v_rec->>'recipient_contact', ''), NULLIF(v_rec->>'phone', ''), NULLIF(v_prof.phone, ''), NULLIF(v_prof.father_phone, ''), NULLIF(v_prof.mother_phone, ''), NULLIF(v_prof.guardian_phone, '')));
                    v_opt_in := v_opt_in AND COALESCE(v_prof.sms_alerts, TRUE);
                ELSIF v_channel = 'PUSH' THEN
                    v_contact := COALESCE(NULLIF(v_rec->>'recipient_contact', ''), v_prof.id::TEXT);
                    v_opt_in := v_opt_in AND COALESCE(v_prof.push_notifications, TRUE);
                ELSE
                    v_contact := COALESCE(NULLIF(v_rec->>'recipient_contact', ''), v_prof.id::TEXT);
                END IF;
            END IF;
        ELSE
            IF v_channel = 'EMAIL' THEN
                v_contact := NULLIF(TRIM(COALESCE(v_rec->>'recipient_contact', v_rec->>'email', '')), '');
            ELSIF v_channel IN ('SMS', 'WHATSAPP') THEN
                v_contact := public.fn_comm_normalize_phone(COALESCE(v_rec->>'recipient_contact', v_rec->>'phone', ''));
            ELSE
                v_contact := COALESCE(NULLIF(v_rec->>'recipient_contact', ''), v_rec_name);
            END IF;
        END IF;

        -- Build merged dynamic variables
        v_vars := jsonb_build_object(
            'institution_name', COALESCE(v_institute_name, 'SHAMIIT'),
            'student_name', COALESCE(v_rec->>'student_name', v_rec_name),
            'parent_name', COALESCE(v_rec->>'parent_name', v_rec_name),
            'teacher_name', COALESCE(v_rec->>'teacher_name', v_rec_name),
            'class_name', COALESCE(v_rec->>'class_name', ''),
            'section_name', COALESCE(v_rec->>'section_name', ''),
            'admission_number', COALESCE(v_rec->>'admission_number', ''),
            'academic_year', COALESCE(v_rec->>'academic_year', '2026-2027')
        ) || v_extra_vars || COALESCE(v_rec->'variables', '{}'::JSONB);

        v_ren_title := public.fn_comm_render_variables(v_title, v_vars);
        v_ren_subj := public.fn_comm_render_variables(v_subject, v_vars);
        v_ren_body := public.fn_comm_render_variables(v_body, v_vars);
        v_ren_html := CASE WHEN v_html_body IS NOT NULL THEN public.fn_comm_render_variables(v_html_body, v_vars) ELSE jsonb_build_object('rendered', NULL, 'valid', TRUE, 'unresolved', '[]'::JSONB) END;

        IF NOT (v_ren_body->>'valid')::BOOLEAN THEN
            RETURN jsonb_build_object(
                'success', false,
                'error', 'Unresolved dynamic variables: ' || (v_ren_body->'unresolved')::TEXT
            );
        END IF;

        -- Validate contact & opt-in safeguards
        IF NOT v_opt_in THEN
            v_suppression := 'Recipient opted out of ' || v_channel || ' notifications';
        ELSIF v_channel = 'EMAIL' AND (v_contact IS NULL OR v_contact !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$') THEN
            v_suppression := 'Missing or invalid email address';
        ELSIF v_channel IN ('SMS', 'WHATSAPP') AND (v_contact IS NULL OR v_contact !~ '^(\+?[1-9]\d{6,14})$') THEN
            v_suppression := 'Missing or invalid mobile phone number';
        END IF;

        IF v_suppression IS NOT NULL THEN
            v_final_status := 'SUPPRESSED';
        ELSIF v_status_req IN ('DRAFT', 'AWAITING_APPROVAL') THEN
            v_final_status := v_status_req;
        ELSIF v_schedule_mode IN ('SCHEDULED', 'RECURRING') OR v_scheduled_at > NOW() + INTERVAL '5 seconds' THEN
            v_final_status := 'SCHEDULED';
        ELSE
            v_final_status := 'QUEUED';
        END IF;

        v_idem_key := NULLIF(TRIM(COALESCE(v_rec->>'idempotency_key', '')), '');
        IF v_idem_key IS NULL AND NULLIF(TRIM(COALESCE(p_payload->>'idempotency_prefix', '')), '') IS NOT NULL THEN
            v_idem_key := (p_payload->>'idempotency_prefix') || ':' || v_channel || ':' || COALESCE(v_user_id::TEXT, v_contact, v_rec_name);
        END IF;

        BEGIN
            INSERT INTO public.communication_message_queue (
                institute_id, campus_id, batch_id, schedule_id, source_module, source_entity_id,
                message_type, channel, sender_identity,
                recipient_user_id, recipient_name, recipient_type, recipient_contact,
                recipient_class, recipient_section, recipient_department,
                message_title, email_subject, message_body, html_body,
                template_id, dynamic_variables, attachments, deep_link, metadata,
                schedule_mode, scheduled_at, next_attempt_at, frequency, priority, status,
                suppression_reason, max_attempts, retry_delay_seconds, idempotency_key,
                provider_name, estimated_cost, created_by
            ) VALUES (
                p_institute_id, v_campus_id, v_batch_id, v_schedule_id, v_source_module, v_source_entity_id,
                v_msg_type, v_channel, v_sender,
                v_user_id, v_rec_name, v_rec_type, v_contact,
                NULLIF(v_rec->>'class_name', ''), NULLIF(v_rec->>'section_name', ''), NULLIF(v_rec->>'department', ''),
                v_ren_title->>'rendered', v_ren_subj->>'rendered', v_ren_body->>'rendered', v_ren_html->>'rendered',
                v_template_id, v_vars, v_attachments, v_deep_link, v_metadata,
                v_schedule_mode, v_scheduled_at, v_scheduled_at, v_frequency, v_priority, v_final_status,
                v_suppression, v_max_retries, v_retry_delay, v_idem_key,
                v_provider, v_cost_per_unit, p_created_by
            )
            RETURNING id, queue_code INTO v_qid, v_qcode;

            v_created_ids := array_append(v_created_ids, v_qid);
            IF v_final_status = 'SUPPRESSED' THEN
                v_suppressed := v_suppressed + 1;
                INSERT INTO public.communication_delivery_events (queue_id, institute_id, event_type, title, description, actor_id)
                VALUES (v_qid, p_institute_id, 'SUPPRESSED', 'Message Suppressed', v_suppression, p_created_by);
            ELSE
                v_queued := v_queued + 1;
                INSERT INTO public.communication_delivery_events (queue_id, institute_id, event_type, title, description, actor_id)
                VALUES (
                    v_qid, p_institute_id, v_final_status,
                    CASE v_final_status
                        WHEN 'DRAFT' THEN 'Saved as Draft'
                        WHEN 'AWAITING_APPROVAL' THEN 'Submitted for Approval'
                        WHEN 'SCHEDULED' THEN 'Scheduled for Delivery'
                        ELSE 'Added to Message Queue'
                    END,
                    'Channel: ' || v_channel || ' | Type: ' || v_msg_type || ' | Sender: ' || COALESCE(v_sender, 'System Default'),
                    p_created_by
                );
            END IF;
        EXCEPTION WHEN unique_violation THEN
            v_duplicates := v_duplicates + 1;
        END;
    END LOOP;

    UPDATE public.communication_queue_batches
    SET queued_count = v_queued, suppressed_count = v_suppressed
    WHERE id = v_batch_id;

    RETURN jsonb_build_object(
        'success', true,
        'batch_id', v_batch_id,
        'batch_code', v_batch_code,
        'total_recipients', v_total,
        'queued_count', v_queued,
        'suppressed_count', v_suppressed,
        'duplicate_skipped', v_duplicates,
        'queue_ids', to_jsonb(v_created_ids)
    );
END;
$function$
;

CREATE OR REPLACE FUNCTION public.fn_mq_enqueue_salary_notification(p_institute_id uuid, p_actor_id uuid, p_payout_id uuid DEFAULT NULL::uuid, p_staff_id uuid DEFAULT NULL::uuid, p_month_str text DEFAULT NULL::text, p_channels text[] DEFAULT ARRAY['EMAIL'::text, 'SMS'::text], p_custom_message text DEFAULT NULL::text, p_schedule_at timestamp with time zone DEFAULT NULL::timestamp with time zone, p_html_override text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
AS $function$
DECLARE
    v_pay RECORD;
    v_staff RECORD;
    v_institute_name TEXT;
    v_ch TEXT;
    v_results JSONB := '[]'::JSONB;
    v_total_queued INT := 0;
    v_title TEXT;
    v_subj TEXT;
    v_body TEXT;
    v_vars JSONB;
    v_enq JSONB;
    v_net_amt NUMERIC := 0;
    v_ps_num TEXT := '';
    v_mstr TEXT := COALESCE(NULLIF(p_month_str, ''), to_char(CURRENT_DATE, 'YYYY-MM'));
BEGIN
    SELECT name INTO v_institute_name FROM public.institutes WHERE id = p_institute_id;

    IF p_payout_id IS NOT NULL THEN
        SELECT * INTO v_pay FROM public.staff_salary_payouts WHERE id = p_payout_id AND institute_id = p_institute_id;
        IF v_pay.id IS NOT NULL AND p_staff_id IS NULL THEN
            p_staff_id := v_pay.staff_id;
        END IF;
    ELSIF p_staff_id IS NOT NULL THEN
        SELECT * INTO v_pay
        FROM public.staff_salary_payouts
        WHERE staff_id = p_staff_id AND institute_id = p_institute_id
          AND (p_month_str IS NULL OR month_str = p_month_str)
        ORDER BY created_at DESC
        LIMIT 1;
    END IF;

    SELECT * INTO v_staff FROM public.profiles WHERE id = p_staff_id AND institute_id = p_institute_id;
    IF v_staff.id IS NULL THEN
        RETURN jsonb_build_object('success', false, 'error', 'Staff profile not found');
    END IF;

    v_net_amt := COALESCE(v_pay.net_pay, 0);
    v_ps_num := COALESCE(v_pay.payslip_number, 'PS-' || v_mstr);
    v_mstr := COALESCE(v_pay.month_str, v_mstr);

    v_title := 'Salary Payslip ' || v_ps_num || ' (' || v_mstr || ') - ' || v_staff.full_name;
    v_subj := '[' || COALESCE(v_institute_name, 'SHAMIIT') || '] Salary Advice ' || v_mstr || ' - ' || v_ps_num;
    v_body := COALESCE(NULLIF(TRIM(p_custom_message), ''),
        'Dear {{teacher_name}}, your salary payslip ' || v_ps_num || ' for ' || v_mstr ||
        ' (Net Pay: Rs. {{fee_amount}}, Status: ' || COALESCE(v_pay.payment_status, 'Processed') ||
        ') has been processed. - {{institution_name}}');

    v_vars := jsonb_build_object(
        'teacher_name', v_staff.full_name,
        'fee_amount', TO_CHAR(v_net_amt, 'FM99,99,990.00'),
        'due_date', v_mstr,
        'academic_year', v_mstr,
        'payslip_number', v_ps_num,
        'institution_name', COALESCE(v_institute_name, 'SHAMIIT')
    );

    FOREACH v_ch IN ARRAY COALESCE(p_channels, ARRAY['EMAIL', 'SMS'])
    LOOP
        v_ch := UPPER(TRIM(v_ch));
        v_enq := public.fn_mq_enqueue_messages(
            p_institute_id,
            p_actor_id,
            jsonb_build_object(
                'channel', v_ch,
                'message_type', 'SALARY_NOTIFICATION',
                'source_module', 'STAFF_SALARY',
                'source_entity_id', COALESCE(v_pay.id, v_staff.id),
                'message_title', v_title,
                'email_subject', v_subj,
                'message_body', v_body,
                'html_body', CASE WHEN v_ch = 'EMAIL' THEN p_html_override ELSE NULL END,
                'schedule_mode', CASE WHEN p_schedule_at IS NOT NULL AND p_schedule_at > NOW() THEN 'SCHEDULED' ELSE 'INSTANT' END,
                'scheduled_at', p_schedule_at,
                'priority', 'HIGH',
                'dynamic_variables', v_vars,
                'metadata', jsonb_build_object('staff_id', v_staff.id, 'payout_id', v_pay.id, 'payslip_number', v_ps_num, 'month_str', v_mstr),
                'recipients', jsonb_build_array(jsonb_build_object(
                    'user_id', v_staff.id,
                    'full_name', v_staff.full_name,
                    'recipient_type', UPPER(COALESCE(v_staff.role, 'STAFF')),
                    'email', v_staff.email,
                    'phone', COALESCE(NULLIF(v_staff.phone, ''), NULLIF(v_staff.emergency_contact_phone, '')),
                    'department', COALESCE(v_staff.department, ''),
                    'teacher_name', v_staff.full_name
                ))
            )
        );
        v_total_queued := v_total_queued + COALESCE((v_enq->>'queued_count')::INT, 0);
        v_results := v_results || jsonb_build_object('channel', v_ch, 'result', v_enq);
    END LOOP;

    RETURN jsonb_build_object(
        'success', true,
        'queued_count', v_total_queued,
        'channels', v_results
    );
END;
$function$
;

CREATE OR REPLACE FUNCTION public.fn_mq_resolve_channel_config(p_institute_id uuid, p_channel text)
 RETURNS jsonb
 LANGUAGE plpgsql
AS $function$
DECLARE
    v_cfg RECORD;
    v_sys JSONB;
    v_ch TEXT := UPPER(TRIM(COALESCE(p_channel, 'EMAIL')));
    v_sender TEXT;
    v_provider TEXT;
    v_is_configured BOOLEAN := FALSE;
    v_is_enabled BOOLEAN := TRUE;
BEGIN
    SELECT * INTO v_cfg
    FROM public.communication_channel_configs
    WHERE channel = v_ch AND (institute_id = p_institute_id OR institute_id IS NULL)
    ORDER BY (institute_id IS NOT NULL) DESC
    LIMIT 1;

    SELECT email_sms_settings INTO v_sys
    FROM public.system_configurations
    WHERE institute_id = p_institute_id OR institute_id IS NULL
    ORDER BY (institute_id IS NOT NULL) DESC
    LIMIT 1;

    IF v_cfg.id IS NOT NULL THEN
        v_is_enabled := v_cfg.is_enabled;
        v_is_configured := v_cfg.is_configured;
        v_provider := v_cfg.provider_name;
        IF v_ch = 'EMAIL' THEN
            v_sender := COALESCE(NULLIF(v_cfg.sender_email, ''), NULLIF(v_cfg.smtp_user, ''), NULLIF(v_sys->>'sender_email', ''), NULLIF(v_sys->>'smtp_user', ''));
            IF v_sender IS NOT NULL OR NULLIF(COALESCE(v_cfg.smtp_host, v_sys->>'smtp_host'), '') IS NOT NULL THEN
                v_is_configured := TRUE;
            END IF;
        ELSIF v_ch = 'SMS' THEN
            v_sender := COALESCE(NULLIF(v_cfg.sms_sender_number, ''), NULLIF(v_sys->>'sms_sender_number', ''), NULLIF(v_sys->>'twilio_sender', ''));
        ELSIF v_ch = 'WHATSAPP' THEN
            v_sender := COALESCE(NULLIF(v_cfg.whatsapp_sender_number, ''), NULLIF(v_sys->>'whatsapp_sender_number', ''));
        ELSIF v_ch = 'IN_APP' THEN
            v_sender := 'SHAMIIT System';
            v_is_configured := TRUE;
        ELSE
            v_sender := COALESCE(NULLIF(v_cfg.sender_name, ''), 'SHAMIIT');
        END IF;
    ELSE
        v_provider := v_ch;
        v_sender := CASE
            WHEN v_ch = 'EMAIL' THEN COALESCE(v_sys->>'sender_email', v_sys->>'smtp_user')
            WHEN v_ch = 'SMS' THEN COALESCE(v_sys->>'sms_sender_number', v_sys->>'twilio_sender')
            WHEN v_ch = 'IN_APP' THEN 'SHAMIIT System'
            ELSE 'SHAMIIT'
        END;
        v_is_configured := (v_ch IN ('EMAIL', 'IN_APP'));
    END IF;

    RETURN jsonb_build_object(
        'channel', v_ch,
        'provider_code', COALESCE(v_cfg.provider_code, v_ch),
        'provider_name', COALESCE(v_provider, v_ch),
        'sender_identity', v_sender,
        'is_enabled', v_is_enabled,
        'is_configured', v_is_configured,
        'connection_status', COALESCE(v_cfg.connection_status, CASE WHEN v_is_configured THEN 'CONNECTED' ELSE 'NOT_CONFIGURED' END),
        'rate_limit_count', COALESCE(v_cfg.rate_limit_count, 60),
        'rate_limit_interval', COALESCE(v_cfg.rate_limit_interval, 'MINUTE'),
        'daily_quota', COALESCE(v_cfg.daily_quota, 5000),
        'monthly_quota', COALESCE(v_cfg.monthly_quota, 100000),
        'daily_budget', COALESCE(v_cfg.daily_budget, 500),
        'monthly_budget', COALESCE(v_cfg.monthly_budget, 10000),
        'cost_per_unit', COALESCE(v_cfg.cost_per_unit, 0),
        'sms_gateway_device_id', v_cfg.sms_gateway_device_id,
        'sms_gateway_subscription_id', v_cfg.sms_gateway_subscription_id,
        'smtp_host', COALESCE(NULLIF(v_cfg.smtp_host, ''), v_sys->>'smtp_host'),
        'smtp_port', COALESCE(v_cfg.smtp_port, NULLIF(v_sys->>'smtp_port', '')::INT, 587),
        'smtp_encryption', COALESCE(NULLIF(v_cfg.smtp_encryption, ''), v_sys->>'smtp_encryption', 'STARTTLS'),
        'smtp_user', COALESCE(NULLIF(v_cfg.smtp_user, ''), v_sys->>'smtp_user'),
        'sender_name', COALESCE(NULLIF(v_cfg.sender_name, ''), v_sys->>'sender_name', 'SHAMIIT ERP'),
        'reply_to_email', COALESCE(NULLIF(v_cfg.reply_to_email, ''), v_sys->>'reply_to_email')
    );
END;
$function$
;

CREATE OR REPLACE FUNCTION public.fn_platform_check_institute_availability(p_name text DEFAULT NULL::text, p_institute_code text DEFAULT NULL::text, p_custom_domain text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
AS $function$
DECLARE
    v_clean_name TEXT := NULLIF(TRIM(COALESCE(p_name, '')), '');
    v_clean_code TEXT := NULLIF(UPPER(TRIM(COALESCE(p_institute_code, ''))), '');
    v_clean_dom TEXT := NULLIF(LOWER(TRIM(COALESCE(p_custom_domain, ''))), '');
    v_slug TEXT;
    v_code_sug TEXT;
BEGIN
    v_slug := REGEXP_REPLACE(LOWER(COALESCE(v_clean_name, 'new-campus')), '[^a-z0-9]+', '-', 'g');
    v_slug := TRIM(BOTH '-' FROM v_slug);
    IF v_slug = '' THEN v_slug := 'new-campus'; END IF;

    v_code_sug := COALESCE(
        v_clean_code,
        'SCH-' || UPPER(SUBSTRING(REGEXP_REPLACE(COALESCE(v_clean_name, 'CAMPUS'), '[^A-Za-z0-9]', '', 'g') FROM 1 FOR 6))
    );

    RETURN jsonb_build_object(
        'name_available', CASE WHEN v_clean_name IS NULL THEN TRUE ELSE NOT EXISTS (
            SELECT 1 FROM public.institutes WHERE LOWER(TRIM(name)) = LOWER(v_clean_name) AND deleted_at IS NULL
        ) END,
        'code_available', CASE WHEN v_clean_code IS NULL THEN TRUE ELSE NOT EXISTS (
            SELECT 1 FROM public.institutes WHERE UPPER(TRIM(institute_code)) = v_clean_code AND deleted_at IS NULL
        ) END,
        'domain_available', CASE WHEN v_clean_dom IS NULL THEN TRUE ELSE NOT EXISTS (
            SELECT 1
            FROM public.institute_domains d
            JOIN public.institutes s ON s.id = d.institute_id
            WHERE LOWER(TRIM(d.domain)) = v_clean_dom
              AND d.is_active = TRUE
              AND s.deleted_at IS NULL
              AND LOWER(COALESCE(s.subscription_status, 'active')) NOT IN ('terminated', 'cancelled', 'archived')
        ) END,
        'suggested_code', v_code_sug,
        'suggested_domain', v_slug || '.shamiit.com'
    );
END;
$function$
;

CREATE OR REPLACE FUNCTION public.fn_platform_compat_audit_list(p_search text DEFAULT NULL::text, p_event_type text DEFAULT NULL::text, p_module text DEFAULT NULL::text, p_status text DEFAULT NULL::text, p_start_date date DEFAULT NULL::date, p_end_date date DEFAULT NULL::date, p_sort_by text DEFAULT 'created_at'::text, p_sort_order text DEFAULT 'desc'::text, p_page integer DEFAULT 1, p_page_size integer DEFAULT 10)
 RETURNS jsonb
 LANGUAGE plpgsql
AS $function$
DECLARE
    v_total INT := 0;
    v_grand INT := 0;
    v_curr_total INT := 0;
    v_curr_failed INT := 0;
    v_curr_critical INT := 0;
    v_curr_users INT := 0;
    v_curr_changes INT := 0;
    v_items JSONB;
BEGIN
    SELECT COUNT(*) INTO v_grand FROM public.platform_audit_logs;

    SELECT
        COUNT(*),
        COUNT(*) FILTER (WHERE LOWER(status) IN ('failed', 'denied')),
        COUNT(*) FILTER (WHERE LOWER(status) IN ('failed', 'denied') OR action ILIKE '%ROLE%' OR action ILIKE '%PERMISSION%' OR action ILIKE '%SUPPORT%'),
        COUNT(DISTINCT actor_email) FILTER (WHERE actor_email IS NOT NULL),
        COUNT(*) FILTER (WHERE action ILIKE '%CREATE%' OR action ILIKE '%UPDATE%' OR action ILIKE '%DELETE%' OR action ILIKE '%SAVE%' OR action ILIKE '%UPSERT%')
    INTO v_curr_total, v_curr_failed, v_curr_critical, v_curr_users, v_curr_changes
    FROM public.platform_audit_logs
    WHERE created_at >= NOW() - INTERVAL '7 days';

    SELECT COUNT(*) INTO v_total
    FROM public.platform_audit_logs l
    WHERE (NULLIF(TRIM(p_search), '') IS NULL OR COALESCE(l.actor_name,'') ILIKE '%' || p_search || '%' OR COALESCE(l.actor_email,'') ILIKE '%' || p_search || '%' OR l.action ILIKE '%' || p_search || '%' OR l.resource ILIKE '%' || p_search || '%' OR COALESCE(l.ip_address,'') ILIKE '%' || p_search || '%')
      AND (NULLIF(TRIM(p_event_type), '') IS NULL OR p_event_type = 'All Event Types' OR l.action ILIKE '%' || REPLACE(p_event_type, ' ', '_') || '%')
      AND (NULLIF(TRIM(p_module), '') IS NULL OR p_module = 'All Modules' OR l.resource ILIKE '%' || p_module || '%')
      AND (NULLIF(TRIM(p_status), '') IS NULL OR p_status = 'All Status' OR LOWER(l.status) = LOWER(p_status))
      AND (p_start_date IS NULL OR l.created_at::date >= p_start_date)
      AND (p_end_date IS NULL OR l.created_at::date <= p_end_date);

    SELECT COALESCE(jsonb_agg(row_obj), '[]'::jsonb)
    INTO v_items
    FROM (
        SELECT jsonb_build_object(
            'id', l.id,
            'institute_id', l.target_institute_id,
            'user_id', l.actor_id,
            'user_name', COALESCE(l.actor_name, 'Platform System'),
            'user_email', COALESCE(l.actor_email, 'system@shamiit.com'),
            'user_role', l.actor_type,
            'event_type', INITCAP(REPLACE(split_part(l.action, '_', 1), '_', ' ')),
            'module', INITCAP(REPLACE(l.resource, '_', ' ')),
            'action', l.action,
            'resource', l.resource,
            'resource_type', l.resource,
            'ip_address', COALESCE(l.ip_address, '127.0.0.1'),
            'status', INITCAP(l.status),
            'changes', COALESCE(l.metadata, '{}'::jsonb),
            'session_id', COALESCE(l.support_session_id::text, ''),
            'user_agent', COALESCE(l.user_agent, ''),
            'created_at', l.created_at
        ) AS row_obj
        FROM public.platform_audit_logs l
        WHERE (NULLIF(TRIM(p_search), '') IS NULL OR COALESCE(l.actor_name,'') ILIKE '%' || p_search || '%' OR COALESCE(l.actor_email,'') ILIKE '%' || p_search || '%' OR l.action ILIKE '%' || p_search || '%' OR l.resource ILIKE '%' || p_search || '%' OR COALESCE(l.ip_address,'') ILIKE '%' || p_search || '%')
          AND (NULLIF(TRIM(p_event_type), '') IS NULL OR p_event_type = 'All Event Types' OR l.action ILIKE '%' || REPLACE(p_event_type, ' ', '_') || '%')
          AND (NULLIF(TRIM(p_module), '') IS NULL OR p_module = 'All Modules' OR l.resource ILIKE '%' || p_module || '%')
          AND (NULLIF(TRIM(p_status), '') IS NULL OR p_status = 'All Status' OR LOWER(l.status) = LOWER(p_status))
          AND (p_start_date IS NULL OR l.created_at::date >= p_start_date)
          AND (p_end_date IS NULL OR l.created_at::date <= p_end_date)
        ORDER BY
            CASE WHEN LOWER(p_sort_order) = 'asc' AND LOWER(p_sort_by) IN ('user', 'user_name') THEN COALESCE(l.actor_name,'') END ASC,
            CASE WHEN LOWER(p_sort_order) <> 'asc' AND LOWER(p_sort_by) IN ('user', 'user_name') THEN COALESCE(l.actor_name,'') END DESC,
            CASE WHEN LOWER(p_sort_order) = 'asc' AND LOWER(p_sort_by) IN ('created_at', 'time') THEN l.created_at END ASC,
            l.created_at DESC
        LIMIT GREATEST(p_page_size, 1) OFFSET GREATEST(p_page - 1, 0) * GREATEST(p_page_size, 1)
    ) s;

    RETURN jsonb_build_object(
        'logs', v_items,
        'total', v_total,
        'stats', jsonb_build_object(
            'total_events', jsonb_build_object('value', v_grand, 'change', 0.0, 'is_increase', TRUE),
            'critical_events', jsonb_build_object('value', v_curr_critical, 'change', 0.0, 'is_increase', TRUE),
            'users_involved', jsonb_build_object('value', v_curr_users, 'change', 0.0, 'is_increase', TRUE),
            'failed_attempts', jsonb_build_object('value', v_curr_failed, 'change', 0.0, 'is_increase', FALSE),
            'data_changes', jsonb_build_object('value', v_curr_changes, 'change', 0.0, 'is_increase', TRUE)
        )
    );
END;
$function$
;

CREATE OR REPLACE FUNCTION public.fn_platform_compat_users_list(p_q text DEFAULT NULL::text, p_role text DEFAULT NULL::text, p_status text DEFAULT NULL::text, p_department text DEFAULT NULL::text, p_limit integer DEFAULT 200, p_offset integer DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
AS $function$
DECLARE
    v_items JSONB;
BEGIN
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', pu.id,
        'full_name', pu.full_name,
        'email', pu.email,
        'phone', COALESCE(pu.phone, ''),
        'avatar_url', pu.avatar_url,
        'role', COALESCE(r_top.name, 'platform_support'),
        'role_display', COALESCE(r_top.display_name, 'Platform Support'),
        'department', COALESCE(pu.department, 'Platform Administration'),
        'designation', COALESCE(pu.designation, 'Platform Staff'),
        'status', CASE WHEN LOWER(pu.status) = 'active' THEN 'Active' WHEN LOWER(pu.status) = 'locked' THEN 'Locked' ELSE 'Inactive' END,
        'is_active', (LOWER(pu.status) = 'active'),
        'institute_id', '',
        'institute_name', 'SHAMIIT Cloud',
        'mfa_enabled', COALESCE(pu.mfa_enabled, FALSE),
        'last_login_at', pu.last_login_at,
        'created_at', pu.created_at
    ) ORDER BY pu.created_at DESC), '[]'::jsonb)
    INTO v_items
    FROM public.platform_users pu
    LEFT JOIN LATERAL (
        SELECT r.id, r.name, r.display_name
        FROM public.platform_user_roles pur
        JOIN public.platform_roles r ON r.id = pur.role_id
        WHERE pur.platform_user_id = pu.id
        ORDER BY r.hierarchy_level ASC
        LIMIT 1
    ) r_top ON TRUE
    WHERE (NULLIF(TRIM(p_q), '') IS NULL OR pu.full_name ILIKE '%' || p_q || '%' OR pu.email ILIKE '%' || p_q || '%' OR COALESCE(pu.department,'') ILIKE '%' || p_q || '%')
      AND (NULLIF(TRIM(p_role), '') IS NULL OR LOWER(p_role) = 'all' OR LOWER(COALESCE(r_top.name, '')) = LOWER(p_role))
      AND (NULLIF(TRIM(p_status), '') IS NULL OR LOWER(p_status) = 'all' OR LOWER(pu.status) = LOWER(p_status))
      AND (NULLIF(TRIM(p_department), '') IS NULL OR LOWER(p_department) = 'all' OR LOWER(COALESCE(pu.department, '')) = LOWER(p_department))
    LIMIT COALESCE(p_limit, 200) OFFSET COALESCE(p_offset, 0);

    RETURN v_items;
END;
$function$
;

CREATE OR REPLACE FUNCTION public.fn_platform_notify_subprocessor_change(p_subprocessor_id uuid, p_actor_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
AS $function$
DECLARE
    v_sp RECORD;
BEGIN
    SELECT * INTO v_sp FROM public.platform_compliance_subprocessors WHERE id = p_subprocessor_id;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Sub-processor not found');
    END IF;

    UPDATE public.platform_compliance_subprocessors
    SET last_notice_sent_at = NOW(), updated_at = NOW()
    WHERE id = p_subprocessor_id;

    INSERT INTO public.platform_notifications (title, message, category, severity, target_scope, channels, status, sent_at, created_by)
    VALUES (
        format('%s-Day Sub-processor Registry Notice: %s', v_sp.notice_period_days, v_sp.vendor_name),
        format('DPDP DPA Section 8 Notice: SHAMI Innovation & Technologies LLP (SHAMIIT) has scheduled a sub-processor update for %s (%s) hosted in %s. Objection window: %s days.', v_sp.vendor_name, v_sp.service_purpose, v_sp.data_region, v_sp.notice_period_days),
        'security',
        'info',
        'all_institutes',
        ARRAY['in_app', 'email'],
        'sent',
        NOW(),
        p_actor_id
    );

    RETURN jsonb_build_object('success', TRUE, 'id', p_subprocessor_id, 'vendor_name', v_sp.vendor_name, 'notified_at', NOW());
END;
$function$
;

CREATE OR REPLACE FUNCTION public.fn_ra_build_default_document_schema(p_style_key text DEFAULT 'CBSE_CLASSIC_GRAPH'::text, p_primary_color text DEFAULT '#1D4ED8'::text, p_accent_color text DEFAULT '#0EA5E9'::text, p_layout text DEFAULT 'Portrait'::text, p_paper_size text DEFAULT 'A4'::text, p_content_options jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 IMMUTABLE
AS $function$
DECLARE
    v_is_land BOOLEAN := (upper(COALESCE(p_layout,'Portrait')) = 'LANDSCAPE');
    v_is_univ BOOLEAN := (upper(COALESCE(p_style_key,'')) = 'UNIVERSITY_CBCS_TRANSCRIPT');
    v_w NUMERIC := CASE WHEN upper(COALESCE(p_paper_size,'A4')) = 'A3' THEN (CASE WHEN v_is_land THEN 1587 ELSE 1123 END)
                        ELSE (CASE WHEN v_is_land THEN 1123 ELSE 794 END) END;
    v_h NUMERIC := CASE WHEN upper(COALESCE(p_paper_size,'A4')) = 'A3' THEN (CASE WHEN v_is_land THEN 1123 ELSE 1587 END)
                        ELSE (CASE WHEN v_is_land THEN 794 ELSE 1123 END) END;
    v_cw NUMERIC := v_w - 48;
    v_banner_h NUMERIC := 124;
    v_photo_y NUMERIC := 156;
    v_stu_x NUMERIC := CASE WHEN COALESCE((p_content_options ->> 'include_photo')::BOOLEAN, NOT v_is_univ) THEN 156 ELSE 24 END;
    v_stu_w NUMERIC := CASE WHEN COALESCE((p_content_options ->> 'include_photo')::BOOLEAN, NOT v_is_univ) THEN v_cw - 132 ELSE v_cw END;
    v_tbl_y NUMERIC := 284;
    v_tbl_h NUMERIC := CASE WHEN v_is_land THEN 240 ELSE 310 END;
    v_kpi_y NUMERIC := v_tbl_y + v_tbl_h + 16;
    v_kpi_w NUMERIC := (v_cw - 36) / 4.0;
    v_rem_y NUMERIC := v_kpi_y + 92;
    v_sig_y NUMERIC := v_h - 140;
    v_p1_components JSONB;
    v_pages JSONB;
BEGIN
    v_p1_components := jsonb_build_array(
        jsonb_build_object(
            'id', 'cmp_header_banner', 'type', 'institution_banner', 'category', 'Institution & Branding',
            'title', 'Institution Header Banner', 'x', 24, 'y', 20, 'w', v_cw, 'h', v_banner_h, 'z_index', 1,
            'locked', FALSE, 'visible', TRUE,
            'style', jsonb_build_object('background_color', p_primary_color, 'accent_color', p_accent_color, 'text_color', '#FFFFFF', 'font_family', 'Poppins', 'font_size', 18, 'font_weight', 'bold', 'border_radius', 8, 'wave_banner', TRUE, 'align', 'center', 'padding', 10),
            'props', jsonb_build_object('report_heading', CASE WHEN v_is_univ THEN 'SEMESTER GRADE TRANSCRIPT (CBCS)' ELSE 'REPORT CARD' END, 'show_logo', TRUE, 'show_affiliation', TRUE, 'show_qr', COALESCE((p_content_options ->> 'include_qr')::BOOLEAN, TRUE)),
            'data_binding', jsonb_build_object('field', 'institution.name', 'fallback', 'SHAMIIT', 'formatter', 'uppercase'),
            'conditions', jsonb_build_object('logic', 'AND', 'rules', '[]'::jsonb),
            'advanced', jsonb_build_object('keep_together', TRUE, 'print_visible', TRUE, 'screen_visible', TRUE)
        ),
        jsonb_build_object(
            'id', 'cmp_student_photo', 'type', 'student_photo', 'category', 'Student Information',
            'title', 'Student Photograph', 'x', 24, 'y', v_photo_y, 'w', 114, 'h', 116, 'z_index', 2,
            'locked', FALSE, 'visible', COALESCE((p_content_options ->> 'include_photo')::BOOLEAN, NOT v_is_univ),
            'style', jsonb_build_object('background_color', '#F8FAFC', 'border_color', '#CBD5E1', 'border_width', 1.5, 'border_radius', 8, 'image_fit', 'cover'),
            'props', jsonb_build_object('shape', 'rounded'),
            'data_binding', jsonb_build_object('field', 'student.photo', 'fallback', ''),
            'conditions', jsonb_build_object('logic', 'AND', 'rules', '[]'::jsonb),
            'advanced', jsonb_build_object('keep_together', TRUE, 'print_visible', TRUE, 'screen_visible', TRUE)
        ),
        jsonb_build_object(
            'id', 'cmp_student_info', 'type', 'student_info', 'category', 'Student Information',
            'title', 'Student Profile Card', 'x', v_stu_x, 'y', v_photo_y, 'w', v_stu_w, 'h', 116, 'z_index', 3,
            'locked', FALSE, 'visible', TRUE,
            'style', jsonb_build_object('background_color', '#F8FAFC', 'border_color', '#CBD5E1', 'border_width', 1, 'border_radius', 8, 'text_color', '#0F172A', 'font_family', 'Inter', 'font_size', 11, 'padding', 10),
            'props', jsonb_build_object('columns', 2, 'fields', jsonb_build_array('student.name','student.roll_number','student.admission_number','student.gender','student.class_section','examination.programme','student.dob','attendance.summary')),
            'data_binding', jsonb_build_object('field', 'student.name', 'fallback', 'Student Name'),
            'conditions', jsonb_build_object('logic', 'AND', 'rules', '[]'::jsonb),
            'advanced', jsonb_build_object('keep_together', TRUE, 'print_visible', TRUE, 'screen_visible', TRUE)
        ),
        jsonb_build_object(
            'id', 'cmp_subject_table', 'type', 'subject_table', 'category', 'Marks & Academic Results',
            'title', 'Subject Table', 'x', 24, 'y', v_tbl_y, 'w', v_cw, 'h', v_tbl_h, 'z_index', 4,
            'locked', FALSE, 'visible', TRUE,
            'style', jsonb_build_object('header_color', p_primary_color, 'row_color', '#FFFFFF', 'alt_row_color', '#F8FAFC', 'border_color', '#CBD5E1', 'border_style', 'all', 'row_height', 'medium', 'font_family', 'Inter', 'font_size', 11, 'cell_padding', 6),
            'props', jsonb_build_object(
                'section_title', CASE WHEN v_is_univ THEN 'Course Credits & Component Statement' ELSE 'Subject-wise Marks' END,
                'table_style', 'Modern (Striped)',
                'show_total_row', TRUE,
                'auto_calculate_total', TRUE,
                'show_percentage', TRUE,
                'show_grade', COALESCE((p_content_options ->> 'include_grades')::BOOLEAN, TRUE),
                'show_grade_point', TRUE,
                'show_grace_if_given', TRUE,
                'show_credits', v_is_univ OR COALESCE((p_content_options ->> 'show_credits_sgpa')::BOOLEAN, FALSE),
                'repeat_header', TRUE,
                'columns', jsonb_build_array(
                    jsonb_build_object('key', 'sno', 'label', 'S.No.', 'visible', TRUE, 'width', 44),
                    jsonb_build_object('key', 'subject', 'label', CASE WHEN v_is_univ THEN 'Course / Subject' ELSE 'Subject' END, 'visible', TRUE, 'width', 180),
                    jsonb_build_object('key', 'credits', 'label', 'Credits', 'visible', v_is_univ, 'width', 64),
                    jsonb_build_object('key', 'max_marks', 'label', 'Max Marks', 'visible', TRUE, 'width', 84),
                    jsonb_build_object('key', 'obtained_marks', 'label', 'Obtained Marks', 'visible', TRUE, 'width', 96),
                    jsonb_build_object('key', 'grace', 'label', 'Grace', 'visible', TRUE, 'width', 64),
                    jsonb_build_object('key', 'grade', 'label', 'Grade', 'visible', TRUE, 'width', 64),
                    jsonb_build_object('key', 'grade_point', 'label', 'Grade Point', 'visible', TRUE, 'width', 80),
                    jsonb_build_object('key', 'remarks', 'label', 'Remarks', 'visible', FALSE, 'width', 110)
                )
            ),
            'data_binding', jsonb_build_object('field', 'results.subjects', 'sort_by', 'subject_name', 'sort_order', 'asc'),
            'conditions', jsonb_build_object('logic', 'AND', 'rules', '[]'::jsonb),
            'advanced', jsonb_build_object('keep_together', FALSE, 'repeat_header_on_page', TRUE, 'print_visible', TRUE, 'screen_visible', TRUE)
        ),
        jsonb_build_object(
            'id', 'cmp_kpi_pct', 'type', 'summary_percentage', 'category', 'Summary Components',
            'title', 'Percentage Card', 'x', 24, 'y', v_kpi_y, 'w', v_kpi_w, 'h', 74, 'z_index', 5,
            'locked', FALSE, 'visible', TRUE,
            'style', jsonb_build_object('background_color', '#F5F3FF', 'border_color', '#DDD6FE', 'border_width', 1, 'border_radius', 8, 'accent_color', '#7C3AED', 'text_color', '#0F172A', 'font_size', 16),
            'props', jsonb_build_object('label', 'Percentage', 'icon', 'percent'),
            'data_binding', jsonb_build_object('field', 'results.percentage', 'decimals', 2, 'unit', '%', 'fallback', '0.00%'),
            'conditions', jsonb_build_object('logic', 'AND', 'rules', '[]'::jsonb),
            'advanced', jsonb_build_object('keep_together', TRUE, 'print_visible', TRUE, 'screen_visible', TRUE)
        ),
        jsonb_build_object(
            'id', 'cmp_kpi_gpa', 'type', 'summary_gpa', 'category', 'Summary Components',
            'title', 'GPA / CGPA Card', 'x', 24 + v_kpi_w + 12, 'y', v_kpi_y, 'w', v_kpi_w, 'h', 74, 'z_index', 6,
            'locked', FALSE, 'visible', TRUE,
            'style', jsonb_build_object('background_color', '#FEFCE8', 'border_color', '#FDE68A', 'border_width', 1, 'border_radius', 8, 'accent_color', '#D97706', 'text_color', '#0F172A', 'font_size', 16),
            'props', jsonb_build_object('label', CASE WHEN v_is_univ THEN 'SGPA / CGPA' ELSE 'GPA' END, 'icon', 'gpa'),
            'data_binding', jsonb_build_object('field', 'results.cgpa', 'decimals', 2, 'fallback', '0.00'),
            'conditions', jsonb_build_object('logic', 'AND', 'rules', '[]'::jsonb),
            'advanced', jsonb_build_object('keep_together', TRUE, 'print_visible', TRUE, 'screen_visible', TRUE)
        ),
        jsonb_build_object(
            'id', 'cmp_kpi_status', 'type', 'summary_result_status', 'category', 'Summary Components',
            'title', 'Result Status Card', 'x', 24 + (v_kpi_w + 12) * 2, 'y', v_kpi_y, 'w', v_kpi_w, 'h', 74, 'z_index', 7,
            'locked', FALSE, 'visible', TRUE,
            'style', jsonb_build_object('background_color', '#ECFDF5', 'border_color', '#A7F3D0', 'border_width', 1, 'border_radius', 8, 'accent_color', '#059669', 'text_color', '#065F46', 'font_size', 16),
            'props', jsonb_build_object('label', 'Result', 'icon', 'result'),
            'data_binding', jsonb_build_object('field', 'results.status', 'fallback', 'PASS'),
            'conditions', jsonb_build_object('logic', 'AND', 'rules', '[]'::jsonb),
            'advanced', jsonb_build_object('keep_together', TRUE, 'print_visible', TRUE, 'screen_visible', TRUE)
        ),
        jsonb_build_object(
            'id', 'cmp_kpi_rank', 'type', 'summary_rank', 'category', 'Summary Components',
            'title', 'Class Rank Card', 'x', 24 + (v_kpi_w + 12) * 3, 'y', v_kpi_y, 'w', v_kpi_w, 'h', 74, 'z_index', 8,
            'locked', FALSE, 'visible', COALESCE((p_content_options ->> 'class_rank')::BOOLEAN, NOT v_is_univ),
            'style', jsonb_build_object('background_color', '#FFF7ED', 'border_color', '#FED7AA', 'border_width', 1, 'border_radius', 8, 'accent_color', '#EA580C', 'text_color', '#0F172A', 'font_size', 16),
            'props', jsonb_build_object('label', 'Rank', 'icon', 'rank'),
            'data_binding', jsonb_build_object('field', 'results.rank_display', 'fallback', '-'),
            'conditions', jsonb_build_object('logic', 'AND', 'rules', jsonb_build_array(jsonb_build_object('field', 'results.rank', 'operator', 'is_not_empty', 'value', ''))),
            'advanced', jsonb_build_object('keep_together', TRUE, 'print_visible', TRUE, 'screen_visible', TRUE)
        ),
        jsonb_build_object(
            'id', 'cmp_teacher_remarks', 'type', 'teacher_remarks', 'category', 'Remarks & Recommendations',
            'title', 'Class Teacher Remarks', 'x', 24, 'y', v_rem_y, 'w', (v_cw - 14) / 2.0, 'h', 78, 'z_index', 9,
            'locked', FALSE, 'visible', COALESCE((p_content_options ->> 'include_remarks')::BOOLEAN, TRUE),
            'style', jsonb_build_object('background_color', '#EFF6FF', 'border_color', '#BFDBFE', 'border_width', 1, 'border_radius', 8, 'text_color', '#1E293B', 'font_size', 10.5, 'padding', 10),
            'props', jsonb_build_object('heading', 'Teacher''s Remarks'),
            'data_binding', jsonb_build_object('field', 'results.teacher_remarks', 'fallback', 'Shows consistent academic dedication and positive participation.'),
            'conditions', jsonb_build_object('logic', 'AND', 'rules', '[]'::jsonb),
            'advanced', jsonb_build_object('keep_together', TRUE, 'print_visible', TRUE, 'screen_visible', TRUE)
        ),
        jsonb_build_object(
            'id', 'cmp_principal_remarks', 'type', 'principal_remarks', 'category', 'Remarks & Recommendations',
            'title', 'Principal Remarks', 'x', 24 + ((v_cw - 14) / 2.0) + 14, 'y', v_rem_y, 'w', (v_cw - 14) / 2.0, 'h', 78, 'z_index', 10,
            'locked', FALSE, 'visible', COALESCE((p_content_options ->> 'include_remarks')::BOOLEAN, TRUE),
            'style', jsonb_build_object('background_color', '#F5F3FF', 'border_color', '#DDD6FE', 'border_width', 1, 'border_radius', 8, 'text_color', '#1E293B', 'font_size', 10.5, 'padding', 10),
            'props', jsonb_build_object('heading', CASE WHEN v_is_univ THEN 'Dean / Controller Remarks' ELSE 'Principal''s Remarks' END),
            'data_binding', jsonb_build_object('field', 'results.principal_remarks', 'fallback', 'Commendable performance. Keep up the excellence!'),
            'conditions', jsonb_build_object('logic', 'AND', 'rules', '[]'::jsonb),
            'advanced', jsonb_build_object('keep_together', TRUE, 'print_visible', TRUE, 'screen_visible', TRUE)
        ),
        jsonb_build_object(
            'id', 'cmp_signatures', 'type', 'signature_block', 'category', 'Signature & Authentication',
            'title', 'Signatures & Official Seal', 'x', 24, 'y', v_sig_y, 'w', v_cw, 'h', 108, 'z_index', 11,
            'locked', FALSE, 'visible', COALESCE((p_content_options ->> 'include_signature')::BOOLEAN, TRUE),
            'style', jsonb_build_object('text_color', '#0F172A', 'border_color', '#64748B', 'accent_color', p_primary_color, 'font_size', 10.5),
            'props', jsonb_build_object('left_label', CASE WHEN v_is_univ THEN 'HOD / Advisor' ELSE 'Class Teacher' END, 'center_seal', TRUE, 'right_label', CASE WHEN v_is_univ THEN 'Controller of Examinations' ELSE 'Principal' END),
            'data_binding', jsonb_build_object('field', 'institution.name', 'fallback', 'Institution Seal'),
            'conditions', jsonb_build_object('logic', 'AND', 'rules', '[]'::jsonb),
            'advanced', jsonb_build_object('keep_together', TRUE, 'prevent_split', TRUE, 'print_visible', TRUE, 'screen_visible', TRUE)
        )
    );

    v_pages := jsonb_build_array(
        jsonb_build_object(
            'id', 'page_1',
            'name', 'Page 1 - Main Report Card',
            'background', '#FFFFFF',
            'watermark_text', '',
            'watermark_opacity', 0.08,
            'show_header', TRUE,
            'show_footer', TRUE,
            'components', v_p1_components
        )
    );

    -- If performance graph or co-scholastic enabled on Portrait, add intelligent Page 2
    IF COALESCE((p_content_options ->> 'performance_graph')::BOOLEAN, FALSE) AND NOT v_is_land THEN
        v_pages := v_pages || jsonb_build_array(
            jsonb_build_object(
                'id', 'page_2',
                'name', 'Page 2 - Analytics & Co-Scholastic',
                'background', '#FFFFFF',
                'watermark_text', '',
                'watermark_opacity', 0.08,
                'show_header', TRUE,
                'show_footer', TRUE,
                'components', jsonb_build_array(
                    jsonb_build_object(
                        'id', 'cmp_p2_chart', 'type', 'chart_subject_bar', 'category', 'Charts & Visualizations',
                        'title', 'Subject Performance Chart', 'x', 24, 'y', 36, 'w', v_cw, 'h', 280, 'z_index', 1,
                        'locked', FALSE, 'visible', TRUE,
                        'style', jsonb_build_object('primary_color', p_primary_color, 'accent_color', p_accent_color, 'border_color', '#CBD5E1', 'border_width', 1, 'border_radius', 8, 'background_color', '#FFFFFF'),
                        'props', jsonb_build_object('chart_title', 'Class Highest vs Average vs Student Obtained (%)'),
                        'data_binding', jsonb_build_object('field', 'results.subjects'),
                        'conditions', jsonb_build_object('logic', 'AND', 'rules', '[]'::jsonb),
                        'advanced', jsonb_build_object('keep_together', TRUE, 'print_visible', TRUE, 'screen_visible', TRUE)
                    ),
                    jsonb_build_object(
                        'id', 'cmp_p2_coscholastic', 'type', 'co_scholastic_table', 'category', 'Marks & Academic Results',
                        'title', 'Co-Scholastic & Discipline Matrix', 'x', 24, 'y', 340, 'w', v_cw, 'h', 210, 'z_index', 2,
                        'locked', FALSE, 'visible', COALESCE((p_content_options ->> 'co_scholastic')::BOOLEAN, TRUE),
                        'style', jsonb_build_object('header_color', p_primary_color, 'border_color', '#CBD5E1', 'border_width', 1, 'border_radius', 8, 'background_color', '#FFFFFF'),
                        'props', jsonb_build_object('heading', 'Co-Scholastic & Behavioural Traits'),
                        'data_binding', jsonb_build_object('field', 'results.co_scholastic'),
                        'conditions', jsonb_build_object('logic', 'AND', 'rules', '[]'::jsonb),
                        'advanced', jsonb_build_object('keep_together', TRUE, 'print_visible', TRUE, 'screen_visible', TRUE)
                    )
                )
            )
        );
    END IF;

    RETURN jsonb_build_object(
        'schema_version', 1,
        'paper_size', COALESCE(NULLIF(upper(p_paper_size),''), 'A4'),
        'orientation', COALESCE(NULLIF(p_layout,''), 'Portrait'),
        'width_px', v_w,
        'height_px', v_h,
        'margins', jsonb_build_object('top', 24, 'right', 24, 'bottom', 24, 'left', 24),
        'header', jsonb_build_object('enabled', TRUE, 'height', 42, 'text', '', 'show_on_first', FALSE, 'show_on_subsequent', TRUE),
        'footer', jsonb_build_object('enabled', TRUE, 'height', 30, 'text', 'Verified Academic Document', 'show_page_numbers', TRUE),
        'theme_key', 'OCEAN_BLUE',
        'pages', v_pages
    );
END;
$function$
;

CREATE OR REPLACE FUNCTION public.sp_add_broadcast_destination_v2(p_institute_id uuid, p_broadcast_id integer, p_platform_key character varying, p_name character varying, p_rtmp_url character varying, p_stream_key character varying)
 RETURNS jsonb
 LANGUAGE plpgsql
AS $function$
DECLARE
    v_new_id INTEGER;
    v_ok BOOLEAN;
BEGIN
    SELECT EXISTS(SELECT 1 FROM public.live_broadcasts WHERE id = p_broadcast_id AND institute_id = p_institute_id) INTO v_ok;
    IF NOT v_ok THEN
        RETURN jsonb_build_object('success', FALSE, 'message', 'Broadcast not found');
    END IF;

    INSERT INTO public.broadcast_destinations (
        broadcast_id, platform_key, destination_name, rtmp_url, stream_key, is_active, is_connected, sync_status
    ) VALUES (
        p_broadcast_id,
        COALESCE(NULLIF(p_platform_key, ''), 'custom_rtmp'),
        COALESCE(NULLIF(p_name, ''), 'Custom Stream Destination'),
        COALESCE(NULLIF(p_rtmp_url, ''), 'rtmp://live.shamiit.internal/stream'),
        COALESCE(p_stream_key, ''),
        TRUE,
        (COALESCE(p_rtmp_url, '') ~* '^rtmps?://' AND COALESCE(LENGTH(TRIM(p_stream_key)), 0) >= 4),
        'ready'
    ) RETURNING id INTO v_new_id;

    RETURN jsonb_build_object('success', TRUE, 'destinationId', v_new_id, 'message', 'Destination added successfully');
END;
$function$
;

CREATE OR REPLACE FUNCTION public.sp_authorize_meeting_join(p_institute_id uuid, p_user_id uuid, p_user_role text, p_meeting_ref text, p_start_if_host boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_ref TEXT := public.fn_extract_meeting_ref(p_meeting_ref);
    v_lc RECORD;
    v_role TEXT := LOWER(TRIM(COALESCE(p_user_role, 'student')));
    v_authorized BOOLEAN := FALSE;
    v_is_host BOOLEAN := FALSE;
    v_curr_status TEXT;
    v_is_live BOOLEAN;
    v_room_code TEXT;
    v_meeting_link TEXT;
    v_vis TEXT := '';
    v_active_count INT := 0;
    v_sched RECORD;
BEGIN
    IF p_user_id IS NULL OR p_institute_id IS NULL THEN
        RETURN jsonb_build_object(
            'authorized', FALSE,
            'http_status', 401,
            'error', 'Authentication and organization context required.'
        );
    END IF;

    IF v_ref = '' THEN
        RETURN jsonb_build_object(
            'authorized', FALSE,
            'http_status', 404,
            'error', 'Invalid meeting link or code.'
        );
    END IF;

    SELECT
        lc.*,
        COALESCE(s.name, 'General') AS subject_name,
        COALESCE(s.icon, '📚') AS subject_icon,
        COALESCE(ac.name, '') AS class_name,
        COALESCE(sec.name, '') AS section_name,
        COALESCE(NULLIF(TRIM(CONCAT_WS(' - ', ac.name, NULLIF(sec.name, ''))), ''), lc.target_class, 'General Class') AS resolved_class_section,
        COALESCE(p.full_name, 'Instructor') AS teacher_name,
        COALESCE(p.role, 'teacher') AS teacher_role
    INTO v_lc
    FROM public.live_classes lc
    LEFT JOIN public.subjects s ON s.id = lc.subject_id
    LEFT JOIN public.academic_classes ac ON ac.id = lc.class_id
    LEFT JOIN public.academic_sections sec ON sec.id = lc.section_id
    LEFT JOIN public.profiles p ON p.id = lc.teacher_id
    WHERE (
        (v_ref ~ '^[0-9a-fA-F-]{36}$' AND lc.id = v_ref::UUID)
        OR LOWER(COALESCE(lc.room_code, '')) = LOWER(v_ref)
        OR LOWER(public.fn_extract_meeting_ref(lc.meeting_link)) = LOWER(v_ref)
    )
    ORDER BY (lc.institute_id = p_institute_id) DESC, lc.updated_at DESC NULLS LAST
    LIMIT 1;

    IF v_lc.id IS NULL THEN
        -- Fallback: resolve any Calendar schedule (Meeting, Training, Event, Class, etc.) using this /meet/<ref> Auto Link
        SELECT sch.*
        INTO v_sched
        FROM public.schedules sch
        WHERE sch.deleted_at IS NULL
          AND (
              LOWER(COALESCE(public.fn_extract_meeting_ref(sch.virtual_meeting_url), '')) = LOWER(v_ref)
              OR (v_ref ~ '^[0-9a-fA-F-]{36}$' AND sch.id = v_ref::UUID)
          )
        ORDER BY (sch.institute_id = p_institute_id) DESC, sch.updated_at DESC NULLS LAST
        LIMIT 1;

        IF v_sched.id IS NULL THEN
            RETURN jsonb_build_object(
                'authorized', FALSE,
                'http_status', 404,
                'error', 'Meeting not found.'
            );
        END IF;

        IF v_sched.institute_id IS DISTINCT FROM p_institute_id THEN
            RETURN jsonb_build_object(
                'authorized', FALSE,
                'http_status', 403,
                'error', 'Access denied: Outside organization users cannot join this meeting.'
            );
        END IF;

        -- Provision runtime live_classes session linked 1-to-1 to this Calendar schedule
        INSERT INTO public.live_classes (
            institute_id, schedule_id, title, description,
            teacher_id, scheduled_at, duration_minutes,
            status, is_live, room_code, meeting_link,
            created_by, updated_by, created_at, updated_at
        ) VALUES (
            v_sched.institute_id, v_sched.id, v_sched.title, COALESCE(v_sched.description, ''),
            COALESCE(v_sched.organizer_id, v_sched.created_by, p_user_id),
            v_sched.start_time,
            GREATEST(COALESCE(EXTRACT(EPOCH FROM (v_sched.end_time - v_sched.start_time))::INT / 60, 45), 5),
            CASE WHEN LOWER(COALESCE(v_sched.status, '')) = 'cancelled' THEN 'cancelled' ELSE 'scheduled' END,
            FALSE, v_ref, COALESCE(NULLIF(TRIM(v_sched.virtual_meeting_url), ''), '/meet/' || v_ref),
            COALESCE(v_sched.created_by, p_user_id), p_user_id, NOW(), NOW()
        )
        ON CONFLICT (schedule_id) WHERE schedule_id IS NOT NULL DO UPDATE
        SET room_code = COALESCE(NULLIF(TRIM(public.live_classes.room_code), ''), EXCLUDED.room_code),
            meeting_link = COALESCE(NULLIF(TRIM(public.live_classes.meeting_link), ''), EXCLUDED.meeting_link),
            updated_at = NOW();

        SELECT
            lc.*,
            COALESCE(s.name, INITCAP(COALESCE(v_sched.schedule_type, 'Meeting'))) AS subject_name,
            COALESCE(s.icon, '📚') AS subject_icon,
            COALESCE(ac.name, '') AS class_name,
            COALESCE(sec.name, '') AS section_name,
            COALESCE(NULLIF(TRIM(CONCAT_WS(' - ', ac.name, NULLIF(sec.name, ''))), ''), lc.target_class, INITCAP(COALESCE(v_sched.schedule_type, 'Meeting'))) AS resolved_class_section,
            COALESCE(p.full_name, 'Organizer') AS teacher_name,
            COALESCE(p.role, 'teacher') AS teacher_role
        INTO v_lc
        FROM public.live_classes lc
        LEFT JOIN public.subjects s ON s.id = lc.subject_id
        LEFT JOIN public.academic_classes ac ON ac.id = lc.class_id
        LEFT JOIN public.academic_sections sec ON sec.id = lc.section_id
        LEFT JOIN public.profiles p ON p.id = lc.teacher_id
        WHERE lc.schedule_id = v_sched.id
        LIMIT 1;
    END IF;

    IF v_lc.institute_id IS DISTINCT FROM p_institute_id THEN
        RETURN jsonb_build_object(
            'authorized', FALSE,
            'http_status', 403,
            'error', 'Access denied: Outside organization users cannot join this meeting.'
        );
    END IF;

    IF v_lc.schedule_id IS NOT NULL AND EXISTS (
        SELECT 1 FROM public.schedules sch_del
        WHERE sch_del.id = v_lc.schedule_id AND sch_del.deleted_at IS NOT NULL
    ) THEN
        RETURN jsonb_build_object(
            'authorized', FALSE,
            'http_status', 404,
            'error', 'This meeting has been deleted.'
        );
    END IF;

    IF LOWER(COALESCE(v_lc.status, '')) = 'cancelled' THEN
        RETURN jsonb_build_object(
            'authorized', FALSE,
            'http_status', 403,
            'error', 'This meeting has been cancelled.'
        );
    END IF;

    IF v_lc.schedule_id IS NOT NULL THEN
        SELECT LOWER(COALESCE(sch.visibility, '')) INTO v_vis
        FROM public.schedules sch
        WHERE sch.id = v_lc.schedule_id AND sch.institute_id = p_institute_id AND sch.deleted_at IS NULL
        LIMIT 1;
    END IF;

    IF v_role IN ('admin', 'super_admin', 'superadmin', 'owner', 'director', 'principal', 'academic_admin', 'teacher_admin') THEN
        v_authorized := TRUE;
        v_is_host := (p_user_id = v_lc.teacher_id) OR p_start_if_host;
    ELSIF v_role = 'teacher' THEN
        v_is_host := (p_user_id = v_lc.teacher_id) OR (p_start_if_host AND p_user_id IN (v_lc.teacher_id, v_lc.co_host_id, v_lc.created_by));
        IF v_vis != 'private' OR p_user_id IN (v_lc.teacher_id, v_lc.co_host_id, v_lc.created_by) THEN
            v_authorized := TRUE;
        ELSIF v_lc.schedule_id IS NOT NULL AND public.fn_is_user_invited_to_class_schedule(v_lc.schedule_id, p_user_id, v_lc.teacher_id, v_lc.co_host_id) THEN
            v_authorized := TRUE;
        END IF;
    ELSE
        -- Any authenticated user in the same organization can join via meeting link (unless visibility is 'private')
        IF v_vis != 'private' THEN
            v_authorized := TRUE;
        ELSIF v_lc.schedule_id IS NOT NULL AND public.fn_is_user_invited_to_class_schedule(v_lc.schedule_id, p_user_id, v_lc.teacher_id, v_lc.co_host_id) THEN
            v_authorized := TRUE;
        END IF;
    END IF;

    IF NOT v_authorized THEN
        RETURN jsonb_build_object(
            'authorized', FALSE,
            'http_status', 403,
            'error', 'Access denied: This meeting is private and restricted to invited participants.'
        );
    END IF;

    v_curr_status := LOWER(TRIM(COALESCE(v_lc.status, 'scheduled')));
    v_is_live := COALESCE(v_lc.is_live, FALSE) OR (v_curr_status = 'live');

    IF p_start_if_host AND v_is_host AND v_curr_status IN ('scheduled', 'upcoming', 'recorded', 'completed') THEN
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

    -- Register/refresh joining user in live_class_participants so ALL users see consistent participant list
    PERFORM public.sp_register_live_class_participant(v_lc.id, p_user_id, p_institute_id, v_role);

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
        'live_class_id', v_lc.id,
        'room_code', v_room_code,
        'session', jsonb_build_object(
            'id', v_lc.id,
            'title', COALESCE(v_lc.title, 'Live Class Session'),
            'description', COALESCE(v_lc.description, ''),
            'subject', COALESCE(v_lc.subject_name, 'General'),
            'subject_icon', COALESCE(v_lc.subject_icon, '📚'),
            'class_name', COALESCE(v_lc.class_name, ''),
            'section_name', COALESCE(v_lc.section_name, ''),
            'class_section', COALESCE(v_lc.resolved_class_section, 'General Class'),
            'teacher_id', v_lc.teacher_id,
            'teacher_name', COALESCE(v_lc.teacher_name, 'Instructor'),
            'teacher_role', COALESCE(v_lc.teacher_role, 'teacher'),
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
            'allow_student_share', COALESCE(v_lc.allow_student_share, FALSE),
            'allow_chat', COALESCE(v_lc.allow_chat, TRUE),
            'allow_reactions', COALESCE(v_lc.allow_reactions, TRUE),
            'waiting_room_enabled', COALESCE(v_lc.waiting_room_enabled, FALSE)
        )
    );
END;
$function$
;

CREATE OR REPLACE FUNCTION public.sp_create_instant_live_class(p_institute_id uuid, p_user_id uuid, p_payload jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_class_id UUID := NULL;
    v_section_id UUID := NULL;
    v_subject_id UUID := NULL;
    v_teacher_id UUID := NULL;
    v_schedule_id UUID := NULL;
    v_title TEXT := COALESCE(p_payload->>'title', 'Live Class Session');
    v_description TEXT := COALESCE(p_payload->>'description', '');
    v_duration_min INT := COALESCE((p_payload->>'duration_minutes')::INT, (p_payload->>'meeting_duration')::INT, 45);
    v_scheduled_at TIMESTAMPTZ := COALESCE((p_payload->>'scheduled_at')::TIMESTAMPTZ, (p_payload->>'start_time')::TIMESTAMPTZ, NOW());
    v_status TEXT := COALESCE(LOWER(p_payload->>'status'), 'scheduled');
    v_is_live BOOLEAN := COALESCE((p_payload->>'is_live')::BOOLEAN, (p_payload->>'start_immediately')::BOOLEAN, (v_status = 'live'), FALSE);
    v_recording_enabled BOOLEAN := COALESCE((p_payload->>'recording_enabled')::BOOLEAN, (p_payload->>'enable_recording')::BOOLEAN, TRUE);
    v_waiting_room BOOLEAN := COALESCE((p_payload->>'waiting_room_enabled')::BOOLEAN, FALSE);
    v_allow_share BOOLEAN := COALESCE((p_payload->>'allow_student_share')::BOOLEAN, FALSE);
    v_allow_mic BOOLEAN := COALESCE((p_payload->>'allow_student_mic')::BOOLEAN, TRUE);
    v_allow_cam BOOLEAN := COALESCE((p_payload->>'allow_student_cam')::BOOLEAN, TRUE);
    v_allow_chat BOOLEAN := COALESCE((p_payload->>'allow_chat')::BOOLEAN, TRUE);
    v_allow_reactions BOOLEAN := COALESCE((p_payload->>'allow_reactions')::BOOLEAN, TRUE);
    v_targeted_count INT := 1;
    v_max_participants INT;
    v_room_code VARCHAR(32);
    v_meeting_link TEXT;
    v_new_id UUID;
    v_result JSONB;
BEGIN
    IF (p_payload->>'schedule_id') IS NOT NULL AND (p_payload->>'schedule_id') ~ '^[0-9a-fA-F-]{36}$' THEN
        v_schedule_id := (p_payload->>'schedule_id')::UUID;
    END IF;

    IF (p_payload->>'class_id') IS NOT NULL AND (p_payload->>'class_id') ~ '^[0-9a-fA-F-]{36}$' THEN
        v_class_id := (p_payload->>'class_id')::UUID;
    END IF;

    IF (p_payload->>'section_id') IS NOT NULL AND (p_payload->>'section_id') ~ '^[0-9a-fA-F-]{36}$' THEN
        v_section_id := (p_payload->>'section_id')::UUID;
    END IF;

    IF (p_payload->>'subject_id') IS NOT NULL AND (p_payload->>'subject_id') ~ '^[0-9a-fA-F-]{36}$' THEN
        v_subject_id := (p_payload->>'subject_id')::UUID;
    END IF;

    IF (p_payload->>'teacher_id') IS NOT NULL AND (p_payload->>'teacher_id') ~ '^[0-9a-fA-F-]{36}$' THEN
        v_teacher_id := (p_payload->>'teacher_id')::UUID;
    ELSE
        v_teacher_id := p_user_id;
    END IF;

    -- Resolve class & section by name if IDs not provided
    IF v_class_id IS NULL AND (p_payload->>'class_name') IS NOT NULL THEN
        SELECT id INTO v_class_id
        FROM public.academic_classes
        WHERE institute_id = p_institute_id AND LOWER(name) = LOWER(TRIM(p_payload->>'class_name'))
        LIMIT 1;
    END IF;

    IF v_section_id IS NULL AND (p_payload->>'section_name') IS NOT NULL AND v_class_id IS NOT NULL THEN
        SELECT id INTO v_section_id
        FROM public.academic_sections
        WHERE institute_id = p_institute_id AND class_id = v_class_id AND LOWER(name) = LOWER(TRIM(p_payload->>'section_name'))
        LIMIT 1;
    END IF;

    IF v_subject_id IS NULL AND (p_payload->>'subject_name') IS NOT NULL THEN
        SELECT id INTO v_subject_id
        FROM public.academic_subjects
        WHERE institute_id = p_institute_id AND LOWER(name) = LOWER(TRIM(p_payload->>'subject_name'))
        LIMIT 1;
    END IF;

    -- Compute exact targeted participants count from DB
    v_targeted_count := public.fn_compute_live_class_targeted_count(
        p_institute_id,
        v_schedule_id,
        v_class_id,
        v_section_id,
        v_teacher_id,
        p_payload->'target_roles',
        p_payload->'target_class_sections',
        p_payload->'target_user_ids',
        p_payload->>'visibility'
    );

    v_max_participants := COALESCE((p_payload->>'max_participants')::INT, v_targeted_count);
    IF v_max_participants IS NULL OR v_max_participants <= 0 THEN
        v_max_participants := GREATEST(v_targeted_count, 1);
    END IF;

    IF v_is_live THEN
        v_status := 'live';
    ELSE
        IF v_status = 'live' THEN
            v_is_live := TRUE;
        ELSE
            v_status := 'scheduled';
            v_is_live := FALSE;
        END IF;
    END IF;

    v_room_code := UPPER(SUBSTRING(MD5(RANDOM()::TEXT || NOW()::TEXT), 1, 8));
    v_meeting_link := COALESCE(
        p_payload->>'meeting_link',
        p_payload->>'virtual_meeting_url',
        '/meet/' || LOWER(v_room_code)
    );

    v_new_id := gen_random_uuid();

    INSERT INTO public.live_classes (
        id, institute_id, schedule_id, class_id, section_id, subject_id, teacher_id,
        title, description, duration_minutes, scheduled_at,
        platform, is_live, status, viewer_count, max_participants, room_code,
        meeting_link, recording_enabled, waiting_room_enabled,
        allow_student_share, allow_student_mic, allow_student_cam,
        allow_chat, allow_reactions, created_by, updated_by, created_at, updated_at
    ) VALUES (
        v_new_id, p_institute_id, v_schedule_id, v_class_id, v_section_id, v_subject_id, v_teacher_id,
        v_title, v_description, v_duration_min, v_scheduled_at,
        'In-App', v_is_live, v_status, 0, v_max_participants, v_room_code,
        v_meeting_link,
        v_recording_enabled, v_waiting_room,
        v_allow_share, v_allow_mic, v_allow_cam,
        v_allow_chat, v_allow_reactions, p_user_id, p_user_id, NOW(), NOW()
    );

    SELECT jsonb_build_object(
        'id', c.id,
        'session_id', c.id,
        'schedule_id', c.schedule_id,
        'title', c.title,
        'description', c.description,
        'class_id', c.class_id,
        'section_id', c.section_id,
        'subject_id', c.subject_id,
        'teacher_id', c.teacher_id,
        'room_code', c.room_code,
        'meeting_link', c.meeting_link,
        'status', c.status,
        'is_live', c.is_live,
        'duration_minutes', c.duration_minutes,
        'scheduled_at', c.scheduled_at,
        'viewer_count', c.viewer_count,
        'max_participants', c.max_participants,
        'recording_enabled', c.recording_enabled,
        'created_at', c.created_at
    ) INTO v_result
    FROM public.live_classes c
    WHERE c.id = v_new_id;

    RETURN v_result;
END;
$function$
;

CREATE OR REPLACE FUNCTION public.sp_create_whiteboard(p_institute_id uuid, p_session_id uuid, p_user_id uuid, p_title text, p_template_type text DEFAULT 'blank'::text, p_collaboration_enabled boolean DEFAULT true, p_description text DEFAULT ''::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_wb_id UUID := gen_random_uuid();
    v_page_id UUID := gen_random_uuid();
    v_snap_id UUID := gen_random_uuid();
    v_bg_type TEXT := 'plain';
    v_page_title TEXT := 'Page 1';
    v_user_name TEXT;
    v_norm_template TEXT := LOWER(TRIM(COALESCE(p_template_type, 'blank')));
    v_page_objects JSONB := '[]'::jsonb;
BEGIN
    SELECT full_name INTO v_user_name FROM public.profiles WHERE id = p_user_id LIMIT 1;

    -- Determine Background Type and Page Title based on template
    IF v_norm_template IN ('mind_map', 'mindmap', 'concept_map') THEN
        v_bg_type := 'dotted';
        v_page_title := '1. Concept Mind Map';
    ELSIF v_norm_template IN ('flowchart', 'flow_chart', 'process') THEN
        v_bg_type := 'light_grid';
        v_page_title := '1. Process Flowchart';
    ELSIF v_norm_template IN ('math', 'mathematics') THEN
        v_bg_type := 'light_grid';
        v_page_title := '1. Concept & Equations';
    ELSIF v_norm_template IN ('physics', 'mechanics') THEN
        v_bg_type := 'engineering';
        v_page_title := '1. Free Body Diagram & Kinematics';
    ELSIF v_norm_template IN ('chemistry', 'chemical') THEN
        v_bg_type := 'dotted';
        v_page_title := '1. Reactions & Molecular Lab';
    ELSIF v_norm_template IN ('biology', 'cell') THEN
        v_bg_type := 'plain';
        v_page_title := '1. Cell Structure & Life Sciences';
    ELSIF v_norm_template IN ('geography', 'maps') THEN
        v_bg_type := 'light_grid';
        v_page_title := '1. Cartography & Map Grid';
    ELSIF v_norm_template = 'engineering' THEN
        v_bg_type := 'engineering';
        v_page_title := '1. Engineering Blueprint';
    ELSIF v_norm_template IN ('graph', 'graph_paper') THEN
        v_bg_type := 'graph';
        v_page_title := '1. Cartesian Plot';
    ELSIF v_norm_template IN ('general_teaching', 'ruled', 'lecture', 'notebook') THEN
        v_bg_type := 'ruled';
        v_page_title := '1. Lecture Notes';
    ELSIF v_norm_template = 'music' THEN
        v_bg_type := 'music';
        v_page_title := '1. Music Staff';
    ELSE
        v_bg_type := 'plain';
        v_page_title := '1. Drawing Canvas';
    END IF;

    -- Create Whiteboard Record
    INSERT INTO public.live_class_whiteboards (
        id, session_id, institute_id, title, description,
        created_by, current_revision, teacher_only_mode,
        collaboration_enabled, presentation_mode, template_type,
        default_permissions
    ) VALUES (
        v_wb_id, p_session_id, p_institute_id, p_title, p_description,
        p_user_id, 1, FALSE,
        p_collaboration_enabled, FALSE, v_norm_template,
        jsonb_build_object('can_edit', p_collaboration_enabled, 'role_defaults', jsonb_build_object('teacher', 'EDITOR', 'student', CASE WHEN p_collaboration_enabled THEN 'EDITOR' ELSE 'VIEWER' END))
    );

    -- Create Initial Page
    INSERT INTO public.whiteboard_pages (
        id, whiteboard_id, institute_id, title, page_order, background_type, created_by
    ) VALUES (
        v_page_id, v_wb_id, p_institute_id, v_page_title, 1, v_bg_type, p_user_id
    );

    -- Assign Owner Permissions
    INSERT INTO public.whiteboard_permissions (
        whiteboard_id, institute_id, user_id, permission_type, granted_by
    ) VALUES (
        v_wb_id, p_institute_id, p_user_id, 'OWNER', p_user_id
    ) ON CONFLICT DO NOTHING;

    -- =========================================================================
    -- POPULATE RICH TEMPLATE OBJECTS
    -- =========================================================================

    IF v_norm_template IN ('mind_map', 'mindmap', 'concept_map') THEN
        -- 1. Central Topic Hub
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'hub_' || substr(gen_random_uuid()::text, 1, 8), 'rectangle',
            jsonb_build_object(
                'x', 420, 'y', 270, 'width', 260, 'height', 95,
                'color', '#1E3A8A', 'bgColor', '#3B82F6', 'textColor', '#FFFFFF',
                'text', '🧠 Core Concept' || E'\n' || '[Central Theme]',
                'fontSize', 16, 'bold', true, 'rounded', true, 'strokeWidth', 3
            ), 1, p_user_id);

        -- 2. Branch 1 (North-West)
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'br1_' || substr(gen_random_uuid()::text, 1, 8), 'rectangle',
            jsonb_build_object(
                'x', 120, 'y', 120, 'width', 220, 'height', 75,
                'color', '#0369A1', 'bgColor', '#0EA5E9', 'textColor', '#FFFFFF',
                'text', '1. Core Foundations' || E'\n' || '& Principles',
                'fontSize', 13, 'bold', true, 'rounded', true, 'strokeWidth', 2
            ), 2, p_user_id);

        -- Connector 1
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'con1_' || substr(gen_random_uuid()::text, 1, 8), 'connector',
            jsonb_build_object('x1', 420, 'y1', 300, 'x2', 340, 'y2', 170, 'color', '#0EA5E9', 'strokeWidth', 3, 'label', 'leads to'), 3, p_user_id);

        -- 3. Branch 2 (North-East)
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'br2_' || substr(gen_random_uuid()::text, 1, 8), 'rectangle',
            jsonb_build_object(
                'x', 760, 'y', 120, 'width', 220, 'height', 75,
                'color', '#047857', 'bgColor', '#10B981', 'textColor', '#FFFFFF',
                'text', '2. Real-World' || E'\n' || 'Applications',
                'fontSize', 13, 'bold', true, 'rounded', true, 'strokeWidth', 2
            ), 4, p_user_id);

        -- Connector 2
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'con2_' || substr(gen_random_uuid()::text, 1, 8), 'connector',
            jsonb_build_object('x1', 680, 'y1', 300, 'x2', 760, 'y2', 170, 'color', '#10B981', 'strokeWidth', 3, 'label', 'applies to'), 5, p_user_id);

        -- 4. Branch 3 (South-West)
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'br3_' || substr(gen_random_uuid()::text, 1, 8), 'rectangle',
            jsonb_build_object(
                'x', 120, 'y', 440, 'width', 220, 'height', 75,
                'color', '#B45309', 'bgColor', '#F59E0B', 'textColor', '#FFFFFF',
                'text', '3. Methodology &' || E'\n' || 'Experimental Data',
                'fontSize', 13, 'bold', true, 'rounded', true, 'strokeWidth', 2
            ), 6, p_user_id);

        -- Connector 3
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'con3_' || substr(gen_random_uuid()::text, 1, 8), 'connector',
            jsonb_build_object('x1', 420, 'y1', 340, 'x2', 340, 'y2', 460, 'color', '#F59E0B', 'strokeWidth', 3, 'label', 'tested by'), 7, p_user_id);

        -- 5. Branch 4 (South-East)
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'br4_' || substr(gen_random_uuid()::text, 1, 8), 'rectangle',
            jsonb_build_object(
                'x', 760, 'y', 440, 'width', 220, 'height', 75,
                'color', '#6D28D9', 'bgColor', '#8B5CF6', 'textColor', '#FFFFFF',
                'text', '4. Quantitative' || E'\n' || 'Outcomes & Results',
                'fontSize', 13, 'bold', true, 'rounded', true, 'strokeWidth', 2
            ), 8, p_user_id);

        -- Connector 4
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'con4_' || substr(gen_random_uuid()::text, 1, 8), 'connector',
            jsonb_build_object('x1', 680, 'y1', 340, 'x2', 760, 'y2', 460, 'color', '#8B5CF6', 'strokeWidth', 3, 'label', 'yields'), 9, p_user_id);

        -- Sticky Note 1
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'nt1_' || substr(gen_random_uuid()::text, 1, 8), 'sticky_note',
            jsonb_build_object(
                'x', 120, 'y', 230, 'width', 200, 'height', 110,
                'text', '💡 Brainstorming Note:' || E'\n' || '• Key variables identified' || E'\n' || '• Working hypotheses',
                'bgColor', '#FEF3C7', 'color', '#0F172A', 'fontSize', 13
            ), 10, p_user_id);

        -- Sticky Note 2
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'nt2_' || substr(gen_random_uuid()::text, 1, 8), 'sticky_note',
            jsonb_build_object(
                'x', 760, 'y', 230, 'width', 200, 'height', 110,
                'text', '🎯 Action Items:' || E'\n' || '• Assign subgroup topics' || E'\n' || '• Review live feedback',
                'bgColor', '#DCFCE7', 'color', '#0F172A', 'fontSize', 13
            ), 11, p_user_id);

    ELSIF v_norm_template IN ('flowchart', 'flow_chart', 'process') THEN
        -- 1. Start Terminator
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'fc_start_' || substr(gen_random_uuid()::text, 1, 8), 'rectangle',
            jsonb_build_object('x', 440, 'y', 60, 'width', 200, 'height', 55, 'color', '#047857', 'bgColor', '#10B981', 'textColor', '#FFFFFF', 'text', 'START PROCESS', 'bold', true, 'rounded', true, 'strokeWidth', 2.5), 1, p_user_id);

        -- Arrow 1
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'fc_a1_' || substr(gen_random_uuid()::text, 1, 8), 'arrow',
            jsonb_build_object('x1', 540, 'y1', 115, 'x2', 540, 'y2', 165, 'color', '#0F172A', 'strokeWidth', 2.5), 2, p_user_id);

        -- Step 1 Process Block
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'fc_p1_' || substr(gen_random_uuid()::text, 1, 8), 'rectangle',
            jsonb_build_object('x', 410, 'y', 165, 'width', 260, 'height', 65, 'color', '#1D4ED8', 'bgColor', '#3B82F6', 'textColor', '#FFFFFF', 'text', '1. Capture Input & Validate', 'bold', true, 'rounded', false, 'strokeWidth', 2), 3, p_user_id);

        -- Arrow 2
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'fc_a2_' || substr(gen_random_uuid()::text, 1, 8), 'arrow',
            jsonb_build_object('x1', 540, 'y1', 230, 'x2', 540, 'y2', 285, 'color', '#0F172A', 'strokeWidth', 2.5), 4, p_user_id);

        -- Decision Block (Diamond)
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'fc_dec_' || substr(gen_random_uuid()::text, 1, 8), 'diamond',
            jsonb_build_object('x', 430, 'y', 285, 'width', 220, 'height', 95, 'color', '#B45309', 'bgColor', '#F59E0B', 'textColor', '#FFFFFF', 'text', 'Parameters Valid?', 'bold', true, 'strokeWidth', 2.5), 5, p_user_id);

        -- Yes Arrow
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'fc_ayes_' || substr(gen_random_uuid()::text, 1, 8), 'arrow',
            jsonb_build_object('x1', 540, 'y1', 380, 'x2', 540, 'y2', 440, 'color', '#059669', 'strokeWidth', 2.5, 'label', 'YES'), 6, p_user_id);

        -- Step 2 Process Block
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'fc_p2_' || substr(gen_random_uuid()::text, 1, 8), 'rectangle',
            jsonb_build_object('x', 410, 'y', 440, 'width', 260, 'height', 65, 'color', '#6D28D9', 'bgColor', '#8B5CF6', 'textColor', '#FFFFFF', 'text', '2. Execute Workflow / Compute', 'bold', true, 'rounded', false, 'strokeWidth', 2), 7, p_user_id);

        -- No Arrow
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'fc_ano_' || substr(gen_random_uuid()::text, 1, 8), 'arrow',
            jsonb_build_object('x1', 650, 'y1', 332, 'x2', 780, 'y2', 332, 'color', '#DC2626', 'strokeWidth', 2.5, 'label', 'NO'), 8, p_user_id);

        -- Error Handling Block
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'fc_err_' || substr(gen_random_uuid()::text, 1, 8), 'rectangle',
            jsonb_build_object('x', 780, 'y', 300, 'width', 200, 'height', 65, 'color', '#B91C1C', 'bgColor', '#EF4444', 'textColor', '#FFFFFF', 'text', 'Log Error & Notify', 'bold', true, 'rounded', true, 'strokeWidth', 2), 9, p_user_id);

        -- Loopback Arrow
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'fc_loop_' || substr(gen_random_uuid()::text, 1, 8), 'curved_line',
            jsonb_build_object('x1', 880, 'y1', 300, 'x2', 670, 'y2', 195, 'color', '#DC2626', 'strokeWidth', 2, 'label', 'retry'), 10, p_user_id);

        -- Arrow 3
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'fc_a3_' || substr(gen_random_uuid()::text, 1, 8), 'arrow',
            jsonb_build_object('x1', 540, 'y1', 505, 'x2', 540, 'y2', 565, 'color', '#0F172A', 'strokeWidth', 2.5), 11, p_user_id);

        -- End Terminator
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'fc_end_' || substr(gen_random_uuid()::text, 1, 8), 'rectangle',
            jsonb_build_object('x', 440, 'y', 565, 'width', 200, 'height', 55, 'color', '#334155', 'bgColor', '#64748B', 'textColor', '#FFFFFF', 'text', 'END PROCESS', 'bold', true, 'rounded', true, 'strokeWidth', 2.5), 12, p_user_id);

    ELSIF v_norm_template IN ('math', 'mathematics') THEN
        -- Coordinate X Axis
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'math_x_' || substr(gen_random_uuid()::text, 1, 8), 'arrow',
            jsonb_build_object('x1', 100, 'y1', 420, 'x2', 640, 'y2', 420, 'color', '#0F172A', 'strokeWidth', 3, 'label', 'X-Axis'), 1, p_user_id);

        -- Coordinate Y Axis
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'math_y_' || substr(gen_random_uuid()::text, 1, 8), 'arrow',
            jsonb_build_object('x1', 370, 'y1', 680, 'x2', 370, 'y2', 120, 'color', '#0F172A', 'strokeWidth', 3, 'label', 'Y-Axis'), 2, p_user_id);

        -- Origin Circle
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'math_orig_' || substr(gen_random_uuid()::text, 1, 8), 'circle',
            jsonb_build_object('x', 366, 'y', 416, 'width', 8, 'height', 8, 'color', '#DC2626', 'bgColor', '#DC2626', 'strokeWidth', 1), 3, p_user_id);

        -- Parabola Curve
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'math_curve_' || substr(gen_random_uuid()::text, 1, 8), 'curved_line',
            jsonb_build_object('x1', 170, 'y1', 200, 'x2', 570, 'y2', 200, 'color', '#2563EB', 'strokeWidth', 3.5, 'label', 'y = x² - 4'), 4, p_user_id);

        -- Vertex Text
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'math_vtxt_' || substr(gen_random_uuid()::text, 1, 8), 'text',
            jsonb_build_object('x', 380, 'y', 430, 'width', 120, 'height', 40, 'text', 'Vertex (0, -4)', 'fontSize', 13, 'bold', true, 'color', '#2563EB'), 5, p_user_id);

        -- Quadratic Standard Form Equation
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'math_eq1_' || substr(gen_random_uuid()::text, 1, 8), 'equation',
            jsonb_build_object('x', 720, 'y', 120, 'width', 340, 'height', 75, 'latex', 'f(x) = ax^2 + bx + c = 0', 'display', 'f(x) = ax² + bx + c = 0', 'color', '#1E3A8A', 'bgColor', '#EFF6FF', 'borderColor', '#3B82F6'), 6, p_user_id);

        -- Quadratic Roots Formula
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'math_eq2_' || substr(gen_random_uuid()::text, 1, 8), 'equation',
            jsonb_build_object('x', 720, 'y', 220, 'width', 340, 'height', 85, 'latex', 'x = \frac{-b \pm \sqrt{b^2 - 4ac}}{2a}', 'display', 'x = (-b ± √(b² - 4ac)) / 2a', 'color', '#065F46', 'bgColor', '#F0FDF4', 'borderColor', '#10B981'), 7, p_user_id);

        -- Discriminant Sticky Note
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'math_disc_' || substr(gen_random_uuid()::text, 1, 8), 'sticky_note',
            jsonb_build_object(
                'x', 720, 'y', 330, 'width', 340, 'height', 160,
                'text', 'Discriminant Rules (Δ = b² - 4ac):' || E'\n' || '• Δ > 0  ⟶  Two real, distinct roots' || E'\n' || '• Δ = 0  ⟶  One real root (repeated)' || E'\n' || '• Δ < 0  ⟶  Two complex conjugate roots' || E'\n\n' || 'Vertex: (-b/2a, -Δ/4a)',
                'bgColor', '#FEF3C7', 'color', '#0F172A', 'fontSize', 13
            ), 8, p_user_id);

        -- Student Practice Zone
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'math_sz_' || substr(gen_random_uuid()::text, 1, 8), 'student_zone',
            jsonb_build_object('x', 720, 'y', 520, 'width', 340, 'height', 150, 'label', 'Student Practice Zone: Solve 2x² - 5x + 2 = 0', 'color', '#2563EB', 'bgColor', '#EFF6FF'), 9, p_user_id);

    ELSIF v_norm_template IN ('physics', 'mechanics') THEN
        -- Surface line
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'phy_line_' || substr(gen_random_uuid()::text, 1, 8), 'line',
            jsonb_build_object('x1', 140, 'y1', 440, 'x2', 600, 'y2', 440, 'color', '#334155', 'strokeWidth', 4), 1, p_user_id);

        -- Mass Block
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'phy_blk_' || substr(gen_random_uuid()::text, 1, 8), 'rectangle',
            jsonb_build_object('x', 310, 'y', 340, 'width', 120, 'height', 100, 'color', '#1D4ED8', 'bgColor', '#DBEAFE', 'textColor', '#1E3A8A', 'text', 'Mass M' || E'\n' || '[5.0 kg]', 'bold', true, 'rounded', false, 'strokeWidth', 2.5), 2, p_user_id);

        -- Normal Force
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'phy_fn_' || substr(gen_random_uuid()::text, 1, 8), 'arrow',
            jsonb_build_object('x1', 370, 'y1', 340, 'x2', 370, 'y2', 190, 'color', '#059669', 'strokeWidth', 3.5, 'label', 'F_N = mg = 49 N'), 3, p_user_id);

        -- Gravity Force
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'phy_fg_' || substr(gen_random_uuid()::text, 1, 8), 'arrow',
            jsonb_build_object('x1', 370, 'y1', 440, 'x2', 370, 'y2', 590, 'color', '#DC2626', 'strokeWidth', 3.5, 'label', 'F_g = mg = 49 N'), 4, p_user_id);

        -- Applied Force
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'phy_fa_' || substr(gen_random_uuid()::text, 1, 8), 'arrow',
            jsonb_build_object('x1', 430, 'y1', 390, 'x2', 580, 'y2', 390, 'color', '#2563EB', 'strokeWidth', 3.5, 'label', 'F_applied = 25 N'), 5, p_user_id);

        -- Friction Force
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'phy_fk_' || substr(gen_random_uuid()::text, 1, 8), 'arrow',
            jsonb_build_object('x1', 310, 'y1', 390, 'x2', 180, 'y2', 390, 'color', '#D97706', 'strokeWidth', 3.5, 'label', 'f_k = μ_k · F_N'), 6, p_user_id);

        -- Newton's Second Law
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'phy_newt_' || substr(gen_random_uuid()::text, 1, 8), 'equation',
            jsonb_build_object('x', 680, 'y', 130, 'width', 340, 'height', 75, 'latex', '\Sigma \vec{F} = m \cdot \vec{a}', 'display', 'ΣF = m · a', 'color', '#1E3A8A', 'bgColor', '#EFF6FF', 'borderColor', '#3B82F6'), 7, p_user_id);

        -- Kinematics Equation
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'phy_kin_' || substr(gen_random_uuid()::text, 1, 8), 'equation',
            jsonb_build_object('x', 680, 'y', 230, 'width', 340, 'height', 75, 'latex', 'v_f^2 = v_i^2 + 2 a \Delta x', 'display', 'vf² = vi² + 2a·Δx', 'color', '#065F46', 'bgColor', '#F0FDF4', 'borderColor', '#10B981'), 8, p_user_id);

        -- Physics Sticky Note
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'phy_sum_' || substr(gen_random_uuid()::text, 1, 8), 'sticky_note',
            jsonb_build_object(
                'x', 680, 'y', 330, 'width', 340, 'height', 160,
                'text', 'Mechanics Key Principles:' || E'\n' || '• Equilibrium holds when ΣF = 0' || E'\n' || '• Work-Energy: W = ∫ F·dx = ΔKE' || E'\n' || '• Maximum static friction: f_s(max) ≥ f_k' || E'\n' || '• Net Acceleration: a = (F_app - f_k) / m',
                'bgColor', '#FEF3C7', 'color', '#0F172A', 'fontSize', 13
            ), 9, p_user_id);

    ELSIF v_norm_template IN ('chemistry', 'chemical') THEN
        -- Benzene Hexagon
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'chem_hex_' || substr(gen_random_uuid()::text, 1, 8), 'polygon',
            jsonb_build_object('x', 180, 'y', 240, 'width', 140, 'height', 140, 'color', '#0F172A', 'bgColor', '#F8FAFC', 'strokeWidth', 3.5), 1, p_user_id);

        -- Inner Ring
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'chem_ring_' || substr(gen_random_uuid()::text, 1, 8), 'circle',
            jsonb_build_object('x', 215, 'y', 275, 'width', 70, 'height', 70, 'color', '#0F172A', 'strokeWidth', 2), 2, p_user_id);

        -- Substituent Bond
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'chem_bond_' || substr(gen_random_uuid()::text, 1, 8), 'line',
            jsonb_build_object('x1', 250, 'y1', 240, 'x2', 250, 'y2', 180, 'color', '#0F172A', 'strokeWidth', 3), 3, p_user_id);

        -- OH Functional Group Text
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'chem_oh_' || substr(gen_random_uuid()::text, 1, 8), 'text',
            jsonb_build_object('x', 230, 'y', 140, 'width', 80, 'height', 40, 'text', 'OH', 'fontSize', 20, 'bold', true, 'color', '#DC2626'), 4, p_user_id);

        -- Molecule Name Tag
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'chem_tag_' || substr(gen_random_uuid()::text, 1, 8), 'rectangle',
            jsonb_build_object('x', 175, 'y', 400, 'width', 150, 'height', 40, 'color', '#3B82F6', 'bgColor', '#EFF6FF', 'textColor', '#1D4ED8', 'text', 'Phenol (C₆H₅OH)', 'bold', true, 'rounded', true, 'strokeWidth', 1.5), 5, p_user_id);

        -- Reaction Arrow
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'chem_arr_' || substr(gen_random_uuid()::text, 1, 8), 'arrow',
            jsonb_build_object('x1', 380, 'y1', 300, 'x2', 520, 'y2', 300, 'color', '#0F172A', 'strokeWidth', 3, 'label', '+ 3 Br₂ (aq)'), 6, p_user_id);

        -- Reaction Product Card
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'chem_prod_' || substr(gen_random_uuid()::text, 1, 8), 'rectangle',
            jsonb_build_object('x', 550, 'y', 240, 'width', 200, 'height', 120, 'color', '#059669', 'bgColor', '#ECFDF5', 'textColor', '#065F46', 'text', '2,4,6-Tribromophenol' || E'\n' || '(White Precipitate ↓)' || E'\n' || '+ 3 HBr', 'bold', true, 'rounded', true, 'strokeWidth', 2), 7, p_user_id);

        -- Arrhenius Equation
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'chem_arrh_' || substr(gen_random_uuid()::text, 1, 8), 'equation',
            jsonb_build_object('x', 680, 'y', 90, 'width', 340, 'height', 75, 'latex', 'k = A \cdot e^{-\frac{E_a}{R T}}', 'display', 'k = A · e^(-Ea / RT)', 'color', '#1E3A8A', 'bgColor', '#EFF6FF', 'borderColor', '#3B82F6'), 8, p_user_id);

        -- Lab Sticky Note
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'chem_lab_' || substr(gen_random_uuid()::text, 1, 8), 'sticky_note',
            jsonb_build_object(
                'x', 780, 'y', 200, 'width', 300, 'height', 180,
                'text', '🧪 Laboratory Protocol:' || E'\n' || '• Bromine water decolourizes instantly' || E'\n' || '• White solid separates from solution' || E'\n' || '• Diagnostic test for active phenolic -OH' || E'\n' || '• Always wear safety goggles & nitrile gloves!',
                'bgColor', '#FEF3C7', 'color', '#0F172A', 'fontSize', 13
            ), 9, p_user_id);

    ELSIF v_norm_template IN ('biology', 'cell') THEN
        -- Cell Membrane Boundary
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'bio_cell_' || substr(gen_random_uuid()::text, 1, 8), 'ellipse',
            jsonb_build_object('x', 120, 'y', 150, 'width', 480, 'height', 380, 'color', '#059669', 'bgColor', '#ECFDF5', 'strokeWidth', 3.5), 1, p_user_id);

        -- Nucleus
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'bio_nuc_' || substr(gen_random_uuid()::text, 1, 8), 'circle',
            jsonb_build_object('x', 260, 'y', 270, 'width', 140, 'height', 140, 'color', '#D97706', 'bgColor', '#FEF3C7', 'strokeWidth', 3), 2, p_user_id);

        -- Nucleolus
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'bio_nucl_' || substr(gen_random_uuid()::text, 1, 8), 'circle',
            jsonb_build_object('x', 310, 'y', 320, 'width', 45, 'height', 45, 'color', '#B45309', 'bgColor', '#F59E0B', 'strokeWidth', 2), 3, p_user_id);

        -- Mitochondria 1 & 2
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'bio_mito1_' || substr(gen_random_uuid()::text, 1, 8), 'ellipse',
            jsonb_build_object('x', 180, 'y', 230, 'width', 70, 'height', 38, 'color', '#DC2626', 'bgColor', '#FEE2E2', 'strokeWidth', 2), 4, p_user_id);

        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'bio_mito2_' || substr(gen_random_uuid()::text, 1, 8), 'ellipse',
            jsonb_build_object('x', 440, 'y', 390, 'width', 70, 'height', 38, 'color', '#DC2626', 'bgColor', '#FEE2E2', 'strokeWidth', 2), 5, p_user_id);

        -- Pointer Arrows
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'bio_pnuc_' || substr(gen_random_uuid()::text, 1, 8), 'arrow',
            jsonb_build_object('x1', 680, 'y1', 290, 'x2', 400, 'y2', 320, 'color', '#D97706', 'strokeWidth', 2.5, 'label', 'Nucleus (DNA)'), 6, p_user_id);

        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'bio_pmit_' || substr(gen_random_uuid()::text, 1, 8), 'arrow',
            jsonb_build_object('x1', 680, 'y1', 390, 'x2', 510, 'y2', 405, 'color', '#DC2626', 'strokeWidth', 2.5, 'label', 'Mitochondria (ATP)'), 7, p_user_id);

        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'bio_pmem_' || substr(gen_random_uuid()::text, 1, 8), 'arrow',
            jsonb_build_object('x1', 680, 'y1', 190, 'x2', 560, 'y2', 210, 'color', '#059669', 'strokeWidth', 2.5, 'label', 'Plasma Membrane'), 8, p_user_id);

        -- Biology Sticky Note
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'bio_nt_' || substr(gen_random_uuid()::text, 1, 8), 'sticky_note',
            jsonb_build_object(
                'x', 680, 'y', 440, 'width', 340, 'height', 170,
                'text', '🧬 Cell Structure Key Points:' || E'\n' || '• Nucleus: Double membrane, chromatin' || E'\n' || '• Mitochondria: Cristae, oxidative phosphorylation' || E'\n' || '• Phospholipid Bilayer: Selective transport' || E'\n' || '• Ribosomes: Translation & peptide synthesis',
                'bgColor', '#FEF3C7', 'color', '#0F172A', 'fontSize', 13
            ), 9, p_user_id);

    ELSIF v_norm_template IN ('geography', 'maps') THEN
        -- Map Outer Border
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'geo_bd_' || substr(gen_random_uuid()::text, 1, 8), 'rectangle',
            jsonb_build_object('x', 120, 'y', 100, 'width', 800, 'height', 500, 'color', '#334155', 'strokeWidth', 3.5, 'rounded', false), 1, p_user_id);

        -- Equator Line
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'geo_eq_' || substr(gen_random_uuid()::text, 1, 8), 'line',
            jsonb_build_object('x1', 120, 'y1', 350, 'x2', 920, 'y2', 350, 'color', '#DC2626', 'strokeWidth', 2, 'label', 'Equator (0° Latitude)'), 2, p_user_id);

        -- Prime Meridian Line
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'geo_pm_' || substr(gen_random_uuid()::text, 1, 8), 'line',
            jsonb_build_object('x1', 520, 'y1', 100, 'x2', 520, 'y2', 600, 'color', '#2563EB', 'strokeWidth', 2, 'label', 'Prime Meridian (0° Longitude)'), 3, p_user_id);

        -- Compass Star & North Arrow
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'geo_star_' || substr(gen_random_uuid()::text, 1, 8), 'star',
            jsonb_build_object('x', 840, 'y', 130, 'width', 50, 'height', 50, 'color', '#0F172A', 'bgColor', '#0F172A'), 4, p_user_id);

        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'geo_narr_' || substr(gen_random_uuid()::text, 1, 8), 'arrow',
            jsonb_build_object('x1', 865, 'y1', 200, 'x2', 865, 'y2', 120, 'color', '#DC2626', 'strokeWidth', 3, 'label', 'NORTH'), 5, p_user_id);

        -- Map Legend Box
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'geo_leg_' || substr(gen_random_uuid()::text, 1, 8), 'sticky_note',
            jsonb_build_object(
                'x', 140, 'y', 440, 'width', 220, 'height', 140,
                'text', '🗺️ Map Legend:' || E'\n' || '• Scale: 1 cm = 250 km' || E'\n' || '★ Capital City' || E'\n' || '▲ Mountain Peak' || E'\n' || '── River & Coastal Contour',
                'bgColor', '#FEF3C7', 'fontSize', 12
            ), 6, p_user_id);

    ELSIF v_norm_template = 'engineering' THEN
        -- Outer Drawing Border
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'eng_out_' || substr(gen_random_uuid()::text, 1, 8), 'rectangle',
            jsonb_build_object('x', 80, 'y', 60, 'width', 960, 'height', 600, 'color', '#1E3A8A', 'strokeWidth', 3, 'rounded', false), 1, p_user_id);

        -- Inner Drawing Border
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'eng_in_' || substr(gen_random_uuid()::text, 1, 8), 'rectangle',
            jsonb_build_object('x', 92, 'y', 72, 'width', 936, 'height', 576, 'color', '#3B82F6', 'strokeWidth', 1.5, 'rounded', false), 2, p_user_id);

        -- Title Block (Bottom-Right)
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'eng_tblk_' || substr(gen_random_uuid()::text, 1, 8), 'rectangle',
            jsonb_build_object('x', 650, 'y', 510, 'width', 375, 'height', 135, 'color', '#1E3A8A', 'bgColor', '#EFF6FF', 'textColor', '#1E3A8A', 'text', 'PROJECT: CAD-ENG TECHNICAL DRAWING' || E'\n' || 'SCALE: 1:25 | REV: A.02 | SHEET: 1 OF 1' || E'\n' || 'APPROVED: SENIOR DESIGN ENGINEER' || E'\n' || 'DATE: 20-NOV-2026 | SHAMIIT CAD', 'bold', true, 'rounded', false, 'strokeWidth', 2), 3, p_user_id);

        -- Front Elevation Component
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'eng_fe_' || substr(gen_random_uuid()::text, 1, 8), 'rectangle',
            jsonb_build_object('x', 160, 'y', 160, 'width', 200, 'height', 130, 'color', '#2563EB', 'bgColor', '#DBEAFE', 'textColor', '#1E3A8A', 'text', 'FRONT ELEVATION' || E'\n' || '[View A-A]', 'bold', true, 'rounded', false, 'strokeWidth', 2), 4, p_user_id);

        -- Plan View Component
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'eng_pv_' || substr(gen_random_uuid()::text, 1, 8), 'rectangle',
            jsonb_build_object('x', 160, 'y', 340, 'width', 200, 'height', 130, 'color', '#2563EB', 'bgColor', '#DBEAFE', 'textColor', '#1E3A8A', 'text', 'PLAN VIEW' || E'\n' || '[Top Projection]', 'bold', true, 'rounded', false, 'strokeWidth', 2), 5, p_user_id);

        -- Dimension Measurement X
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'eng_dimx_' || substr(gen_random_uuid()::text, 1, 8), 'measurement',
            jsonb_build_object('x1', 160, 'y1', 135, 'x2', 360, 'y2', 135, 'color', '#1E3A8A', 'strokeWidth', 1.5), 6, p_user_id);

        -- Dimension Measurement Y
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'eng_dimy_' || substr(gen_random_uuid()::text, 1, 8), 'measurement',
            jsonb_build_object('x1', 135, 'y1', 160, 'x2', 135, 'y2', 290, 'color', '#1E3A8A', 'strokeWidth', 1.5), 7, p_user_id);

    ELSIF v_norm_template IN ('graph', 'graph_paper') THEN
        -- Primary X Axis
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'grp_x_' || substr(gen_random_uuid()::text, 1, 8), 'arrow',
            jsonb_build_object('x1', 100, 'y1', 380, 'x2', 880, 'y2', 380, 'color', '#0F172A', 'strokeWidth', 3, 'label', 'X (Independent Variable)'), 1, p_user_id);

        -- Primary Y Axis
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'grp_y_' || substr(gen_random_uuid()::text, 1, 8), 'arrow',
            jsonb_build_object('x1', 490, 'y1', 650, 'x2', 490, 'y2', 90, 'color', '#0F172A', 'strokeWidth', 3, 'label', 'Y (Dependent Variable)'), 2, p_user_id);

        -- Linear Regression Line
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'grp_reg_' || substr(gen_random_uuid()::text, 1, 8), 'line',
            jsonb_build_object('x1', 180, 'y1', 540, 'x2', 800, 'y2', 180, 'color', '#2563EB', 'strokeWidth', 3.5, 'label', 'y = 0.58x + 12'), 3, p_user_id);

        -- Points
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'grp_p1_' || substr(gen_random_uuid()::text, 1, 8), 'circle',
            jsonb_build_object('x', 280, 'y', 480, 'width', 10, 'height', 10, 'color', '#DC2626', 'bgColor', '#DC2626', 'strokeWidth', 1), 4, p_user_id);

        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'grp_p2_' || substr(gen_random_uuid()::text, 1, 8), 'circle',
            jsonb_build_object('x', 490, 'y', 360, 'width', 10, 'height', 10, 'color', '#DC2626', 'bgColor', '#DC2626', 'strokeWidth', 1), 5, p_user_id);

        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'grp_p3_' || substr(gen_random_uuid()::text, 1, 8), 'circle',
            jsonb_build_object('x', 700, 'y', 240, 'width', 10, 'height', 10, 'color', '#DC2626', 'bgColor', '#DC2626', 'strokeWidth', 1), 6, p_user_id);

        -- Equation Card
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'grp_eq_' || substr(gen_random_uuid()::text, 1, 8), 'equation',
            jsonb_build_object('x', 620, 'y', 110, 'width', 320, 'height', 75, 'latex', 'y = m \cdot x + c', 'display', 'y = m·x + c', 'color', '#1E3A8A', 'bgColor', '#EFF6FF', 'borderColor', '#3B82F6'), 7, p_user_id);

        -- Plot Info Sticky Note
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'grp_nt_' || substr(gen_random_uuid()::text, 1, 8), 'sticky_note',
            jsonb_build_object(
                'x', 140, 'y', 120, 'width', 260, 'height', 130,
                'text', '📈 Plot Details:' || E'\n' || '• Slope (m) = Δy / Δx = 0.58' || E'\n' || '• Y-Intercept (c) = (0, 12)' || E'\n' || '• Correlation: R² = 0.98',
                'bgColor', '#FEF3C7', 'fontSize', 13
            ), 8, p_user_id);

    ELSIF v_norm_template IN ('general_teaching', 'ruled', 'lecture', 'notebook') THEN
        -- Lecture Header
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'lec_hdr_' || substr(gen_random_uuid()::text, 1, 8), 'text',
            jsonb_build_object('x', 100, 'y', 55, 'width', 620, 'height', 45, 'text', 'Class 12 - Chemistry | Chapter 5: Chemical Kinetics', 'fontSize', 18, 'bold', true, 'color', '#0F172A'), 1, p_user_id);

        -- Date & Period Pill
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'lec_pill_' || substr(gen_random_uuid()::text, 1, 8), 'rectangle',
            jsonb_build_object('x', 740, 'y', 50, 'width', 260, 'height', 35, 'color', '#2563EB', 'bgColor', '#EFF6FF', 'textColor', '#1D4ED8', 'text', 'DATE: 20-NOV-2026 | PERIOD: 2', 'bold', true, 'rounded', true, 'strokeWidth', 1.5), 2, p_user_id);

        -- Lecture Objectives Sticky Note
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'lec_obj_' || substr(gen_random_uuid()::text, 1, 8), 'sticky_note',
            jsonb_build_object(
                'x', 100, 'y', 120, 'width', 440, 'height', 200,
                'text', '📝 Today''s Key Learning Objectives:' || E'\n' || '1. Rate law expressions & order of reaction' || E'\n' || '2. Differential vs integrated rate equations' || E'\n' || '3. Half-life calculations for 1st order reactions' || E'\n' || '4. Temperature dependence: Arrhenius Equation',
                'bgColor', '#FEF3C7', 'color', '#0F172A', 'fontSize', 14
            ), 3, p_user_id);

        -- Rate Law Equation
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'lec_eq1_' || substr(gen_random_uuid()::text, 1, 8), 'equation',
            jsonb_build_object('x', 570, 'y', 120, 'width', 380, 'height', 80, 'latex', '-\frac{d[R]}{dt} = k \cdot [A]^x [B]^y', 'display', '-d[R]/dt = k·[A]^x [B]^y', 'color', '#1E3A8A', 'bgColor', '#EFF6FF', 'borderColor', '#3B82F6'), 4, p_user_id);

        -- Half Life Equation
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'lec_eq2_' || substr(gen_random_uuid()::text, 1, 8), 'equation',
            jsonb_build_object('x', 570, 'y', 220, 'width', 380, 'height', 80, 'latex', 't_{1/2} = \frac{\ln(2)}{k} = \frac{0.693}{k}', 'display', 't½ = ln(2)/k = 0.693 / k', 'color', '#065F46', 'bgColor', '#F0FDF4', 'borderColor', '#10B981'), 5, p_user_id);

        -- Student Interactive Workspace
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'lec_sz_' || substr(gen_random_uuid()::text, 1, 8), 'student_zone',
            jsonb_build_object('x', 100, 'y', 350, 'width', 850, 'height', 260, 'label', 'Student Working Space: Solve Example 5.1 (Integrated Rate Law)', 'color', '#2563EB', 'bgColor', '#F8FAFC'), 6, p_user_id);

    ELSE
        -- Blank Canvas: Welcome Instructional Sticky Note
        INSERT INTO public.whiteboard_objects (whiteboard_id, page_id, institute_id, object_id, object_type, object_data, z_index, created_by)
        VALUES (v_wb_id, v_page_id, p_institute_id, 'blank_tip_' || substr(gen_random_uuid()::text, 1, 8), 'sticky_note',
            jsonb_build_object(
                'x', 100, 'y', 100, 'width', 300, 'height', 140,
                'text', '✏️ Interactive Whiteboard Canvas' || E'\n\n' || '• Use pen, shapes, sticky notes & formulas' || E'\n' || '• Click ''+ New Board'' anytime for templates!' || E'\n' || '• Team collaboration is live and synchronized.',
                'bgColor', '#FEF3C7', 'color', '#0F172A', 'fontSize', 13
            ), 1, p_user_id);
    END IF;

    -- Collect all created objects for page 1 snapshot
    SELECT COALESCE(jsonb_agg(
        jsonb_build_object(
            'id', wo.object_id,
            'db_id', wo.id,
            'page_id', wo.page_id,
            'type', wo.object_type,
            'data', wo.object_data,
            'z_index', wo.z_index,
            'is_locked', wo.is_locked,
            'created_by', wo.created_by,
            'updated_at', wo.updated_at
        ) ORDER BY wo.z_index ASC, wo.created_at ASC
    ), '[]'::jsonb) INTO v_page_objects
    FROM public.whiteboard_objects wo
    WHERE wo.page_id = v_page_id AND wo.deleted_at IS NULL;

    -- Save Initial Snapshot with Real Objects
    INSERT INTO public.whiteboard_snapshots (
        id, whiteboard_id, institute_id, revision, snapshot_data, created_by
    ) VALUES (
        v_snap_id, v_wb_id, p_institute_id, 1,
        jsonb_build_object(
            'pages', jsonb_build_array(
                jsonb_build_object(
                    'id', v_page_id,
                    'title', v_page_title,
                    'page_order', 1,
                    'background_type', v_bg_type,
                    'objects', v_page_objects
                )
            )
        ),
        p_user_id
    );

    -- Create Version Checkpoint
    INSERT INTO public.whiteboard_versions (
        whiteboard_id, institute_id, revision, version_name, is_checkpoint, snapshot_id, created_by, created_by_name
    ) VALUES (
        v_wb_id, p_institute_id, 1, 'Initial ' || v_page_title, TRUE, v_snap_id, p_user_id, COALESCE(v_user_name, 'Host')
    );

    -- Log Whiteboard Created Audit
    PERFORM public.sp_log_whiteboard_audit(v_wb_id, p_institute_id, p_user_id, 'whiteboard.created', jsonb_build_object('title', p_title, 'template', p_template_type, 'objects_count', jsonb_array_length(v_page_objects)));

    -- Return Full Whiteboard Document (with all pages & objects populated)
    RETURN public.sp_get_whiteboard_full(v_wb_id, p_institute_id, p_user_id);
END;
$function$
;

CREATE OR REPLACE FUNCTION public.sp_duplicate_live_class_session(p_institute_id uuid, p_session_id uuid, p_user_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_orig RECORD;
    v_new_id UUID := gen_random_uuid();
    v_new_scheduled_at TIMESTAMPTZ;
BEGIN
    SELECT * INTO v_orig FROM public.live_classes WHERE id = p_session_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Session not found';
    END IF;

    -- Schedule for +7 days at same hour
    v_new_scheduled_at := COALESCE(v_orig.scheduled_at, NOW()) + INTERVAL '7 days';

    INSERT INTO public.live_classes (
        id, institute_id, class_id, section_id, subject_id, teacher_id, co_host_id,
        title, description, scheduled_at, duration_minutes, target_class,
        status, is_live, viewer_count, max_participants, room_code,
        meeting_link, recording_enabled, created_by, created_at, updated_at
    ) VALUES (
        v_new_id, p_institute_id, v_orig.class_id, v_orig.section_id, v_orig.subject_id,
        v_orig.teacher_id, v_orig.co_host_id,
        v_orig.title || ' (Next Session)', v_orig.description,
        v_new_scheduled_at, v_orig.duration_minutes, v_orig.target_class,
        'scheduled', FALSE, 0, v_orig.max_participants,
        UPPER(SUBSTRING(MD5(RANDOM()::TEXT), 1, 8)),
        '/meet/' || LOWER(SUBSTRING(MD5(RANDOM()::TEXT), 1, 8)),
        v_orig.recording_enabled, p_user_id, NOW(), NOW()
    );

    RETURN jsonb_build_object(
        'success', TRUE,
        'message', 'Session duplicated successfully for next week.',
        'new_session_id', v_new_id,
        'scheduled_at', v_new_scheduled_at
    );
END;
$function$
;

CREATE OR REPLACE FUNCTION public.sp_get_live_class_session_details(p_institute_id uuid, p_session_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_details JSONB;
    v_viewer_count INT := 0;
    v_max_participants INT := 1;
BEGIN
    SELECT
        CASE WHEN c.status = 'live' OR c.is_live = TRUE THEN
            COALESCE((SELECT COUNT(DISTINCT lcp.user_id) FROM public.live_class_participants lcp WHERE lcp.live_class_id = c.id AND lcp.leave_time IS NULL), c.viewer_count, 0)
        ELSE
            COALESCE(c.viewer_count, 0)
        END,
        CASE
            WHEN c.schedule_id IS NOT NULL AND EXISTS (
                SELECT 1 FROM public.schedule_participants sp WHERE sp.schedule_id = c.schedule_id AND sp.user_id IS NOT NULL
            ) THEN (
                SELECT COUNT(DISTINCT sp.user_id)
                FROM public.schedule_participants sp
                WHERE sp.schedule_id = c.schedule_id AND sp.user_id IS NOT NULL
            )
            WHEN c.max_participants IS NOT NULL AND c.max_participants > 0 THEN c.max_participants
            ELSE public.fn_compute_live_class_targeted_count(c.institute_id, c.schedule_id, c.class_id, c.section_id, c.teacher_id)
        END
    INTO v_viewer_count, v_max_participants
    FROM public.live_classes c
    WHERE c.id = p_session_id AND (p_institute_id IS NULL OR c.institute_id = p_institute_id);

    v_max_participants := GREATEST(COALESCE(v_max_participants, 1), 1);

    SELECT jsonb_build_object(
        'id', c.id,
        'class_section', COALESCE(ac.name || ' - ' || sec.name, c.target_class, 'Class 10 - A'),
        'subject', COALESCE(s.name, 'Mathematics'),
        'subject_icon', COALESCE(s.icon, '📐'),
        'topic', COALESCE(c.title, 'Live Class Session'),
        'description', COALESCE(c.description, ''),
        'date_str', TO_CHAR(COALESCE(c.scheduled_at, NOW()), 'Dy, DD Mon YYYY'),
        'time_str', TO_CHAR(COALESCE(c.scheduled_at, NOW()), 'HH12:MI AM') || ' - ' ||
                   TO_CHAR(COALESCE(c.scheduled_at + (COALESCE(c.duration_minutes, 45) || ' minutes')::INTERVAL, NOW() + INTERVAL '45 minutes'), 'HH12:MI AM') ||
                   ' (' || COALESCE(c.duration_minutes, 45) || ' min)',
        'duration_minutes', COALESCE(c.duration_minutes, 45),
        'students_count_str', v_viewer_count::TEXT || ' / ' || v_max_participants::TEXT ||
                              CASE WHEN v_max_participants > 0 THEN ' (' || ROUND((v_viewer_count::NUMERIC / v_max_participants::NUMERIC) * 100)::TEXT || '%)' ELSE '' END,
        'viewer_count', v_viewer_count,
        'max_participants', v_max_participants,
        'meeting_code', COALESCE(c.room_code, '10A-MATH'),
        'meeting_link', COALESCE(c.meeting_link, '/meet/' || LOWER(COALESCE(c.room_code, 'live'))),
        'host_name', COALESCE(p.full_name, 'Instructor'),
        'host_role', COALESCE(p.role, 'Teacher'),
        'host_avatar', COALESCE(p.avatar_url, ''),
        'co_host_name', COALESCE(co.full_name, 'None'),
        'status', CASE
            WHEN c.status = 'live' OR c.is_live = TRUE THEN 'Live'
            WHEN c.status = 'upcoming' THEN 'Upcoming'
            WHEN c.status = 'completed' OR c.status = 'recorded' THEN 'Completed'
            ELSE 'Scheduled'
        END,
        'is_live', COALESCE(c.is_live, c.status = 'live'),
        'is_recording', COALESCE(c.recording_status = 'RECORDING' OR c.recording_enabled = TRUE, FALSE),
        'recording_status', COALESCE(c.recording_status, 'IDLE'),
        'attendance_status', COALESCE(c.attendance_status, 'PENDING_REVIEW')
    ) INTO v_details
    FROM public.live_classes c
    LEFT JOIN public.academic_classes ac ON ac.id = c.class_id
    LEFT JOIN public.academic_sections sec ON sec.id = c.section_id
    LEFT JOIN public.subjects s ON s.id = c.subject_id
    LEFT JOIN public.profiles p ON p.id = c.teacher_id
    LEFT JOIN public.profiles co ON co.id = c.co_host_id
    WHERE c.id = p_session_id AND (p_institute_id IS NULL OR c.institute_id = p_institute_id);

    RETURN v_details;
END;
$function$
;

CREATE OR REPLACE FUNCTION public.sp_manage_live_class_crud(p_institute_id uuid, p_user_id uuid, p_action text, p_class_id uuid DEFAULT NULL::uuid, p_payload jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_new_id UUID;
    v_room_code VARCHAR(32);
    v_target_id UUID;
    v_item_id JSONB;
    v_ids JSONB;
    v_deleted_count INT := 0;
    v_cancelled_count INT := 0;
BEGIN
    v_target_id := COALESCE(p_class_id, (p_payload->>'session_id')::UUID, (p_payload->>'id')::UUID);

    IF UPPER(p_action) = 'CREATE' THEN
        v_new_id := gen_random_uuid();
        v_room_code := UPPER(SUBSTRING(MD5(v_new_id::TEXT || NOW()::TEXT) FROM 1 FOR 8));

        INSERT INTO public.live_classes (
            id, institute_id, title, description, class_id, section_id, subject_id, teacher_id,
            scheduled_at, duration_minutes, max_participants, is_live, status,
            room_code, meeting_link, recording_enabled, waiting_room_enabled,
            allow_student_share, allow_student_mic, allow_student_cam,
            allow_chat, allow_reactions, created_by, updated_by, created_at, updated_at
        ) VALUES (
            v_new_id,
            p_institute_id,
            COALESCE(p_payload->>'title', 'Live Class Session'),
            COALESCE(p_payload->>'description', ''),
            (p_payload->>'class_id')::UUID,
            (p_payload->>'section_id')::UUID,
            (p_payload->>'subject_id')::UUID,
            COALESCE((p_payload->>'teacher_id')::UUID, p_user_id),
            COALESCE((p_payload->>'scheduled_at')::TIMESTAMPTZ, NOW()),
            COALESCE((p_payload->>'duration_minutes')::INT, 45),
            COALESCE((p_payload->>'max_participants')::INT, 50),
            COALESCE(LOWER(p_payload->>'status') = 'live', FALSE),
            COALESCE(LOWER(p_payload->>'status'), 'scheduled'),
            v_room_code,
            '/meet/' || LOWER(v_room_code),
            COALESCE((p_payload->>'recording_enabled')::BOOLEAN, TRUE),
            COALESCE((p_payload->>'waiting_room_enabled')::BOOLEAN, FALSE),
            COALESCE((p_payload->>'allow_student_share')::BOOLEAN, FALSE),
            COALESCE((p_payload->>'allow_student_mic')::BOOLEAN, TRUE),
            COALESCE((p_payload->>'allow_student_cam')::BOOLEAN, TRUE),
            COALESCE((p_payload->>'allow_chat')::BOOLEAN, TRUE),
            COALESCE((p_payload->>'allow_reactions')::BOOLEAN, TRUE),
            p_user_id,
            p_user_id,
            NOW(),
            NOW()
        );

        RETURN jsonb_build_object(
            'success', TRUE,
            'message', 'Live class created successfully',
            'id', v_new_id,
            'session_id', v_new_id,
            'room_code', v_room_code
        );

    ELSIF UPPER(p_action) = 'UPDATE' THEN
        IF v_target_id IS NULL THEN
            RETURN jsonb_build_object('success', FALSE, 'error', 'Class ID is required for update');
        END IF;

        UPDATE public.live_classes
        SET title = COALESCE(p_payload->>'title', title),
            description = COALESCE(p_payload->>'description', description),
            class_id = COALESCE((p_payload->>'class_id')::UUID, class_id),
            section_id = COALESCE((p_payload->>'section_id')::UUID, section_id),
            subject_id = COALESCE((p_payload->>'subject_id')::UUID, subject_id),
            teacher_id = COALESCE((p_payload->>'teacher_id')::UUID, teacher_id),
            scheduled_at = COALESCE((p_payload->>'scheduled_at')::TIMESTAMPTZ, scheduled_at),
            duration_minutes = COALESCE((p_payload->>'duration_minutes')::INT, duration_minutes),
            max_participants = COALESCE((p_payload->>'max_participants')::INT, max_participants),
            status = COALESCE(LOWER(p_payload->>'status'), status),
            recording_enabled = COALESCE((p_payload->>'recording_enabled')::BOOLEAN, recording_enabled),
            updated_by = p_user_id,
            updated_at = NOW()
        WHERE id = v_target_id AND institute_id = p_institute_id;

        RETURN jsonb_build_object('success', TRUE, 'message', 'Live class updated successfully', 'id', v_target_id);

    ELSIF UPPER(p_action) = 'CANCEL' THEN
        IF v_target_id IS NULL THEN
            RETURN jsonb_build_object('success', FALSE, 'error', 'Class ID is required for cancel');
        END IF;

        UPDATE public.live_classes
        SET status = 'cancelled',
            is_live = FALSE,
            description = CASE 
                WHEN p_payload->>'reason' IS NOT NULL 
                THEN description || ' [Cancelled: ' || (p_payload->>'reason') || ']' 
                ELSE description 
            END,
            updated_by = p_user_id,
            updated_at = NOW()
        WHERE id = v_target_id AND institute_id = p_institute_id;

        RETURN jsonb_build_object('success', TRUE, 'message', 'Live class cancelled successfully');

    ELSIF UPPER(p_action) = 'DELETE' THEN
        IF v_target_id IS NULL THEN
            RETURN jsonb_build_object('success', FALSE, 'error', 'Class ID is required for delete');
        END IF;

        DELETE FROM public.live_class_participants WHERE live_class_id = v_target_id;
        DELETE FROM public.live_class_attendance WHERE live_class_id = v_target_id;
        DELETE FROM public.live_class_chats WHERE live_class_id = v_target_id;
        DELETE FROM public.live_class_polls WHERE session_id = v_target_id;
        DELETE FROM public.live_class_questions WHERE session_id = v_target_id;
        DELETE FROM public.live_class_breakout_rooms WHERE session_id = v_target_id;
        DELETE FROM public.live_classes WHERE id = v_target_id AND institute_id = p_institute_id;

        RETURN jsonb_build_object('success', TRUE, 'message', 'Live class deleted successfully');

    ELSIF UPPER(p_action) = 'BULK_CANCEL' THEN
        v_ids := COALESCE(p_payload->'session_ids', p_payload->'class_ids');
        IF v_ids IS NULL OR jsonb_array_length(v_ids) = 0 THEN
            RETURN jsonb_build_object('success', FALSE, 'error', 'No class IDs provided for bulk cancel');
        END IF;

        UPDATE public.live_classes
        SET status = 'cancelled',
            is_live = FALSE,
            description = CASE 
                WHEN p_payload->>'reason' IS NOT NULL 
                THEN description || ' [Bulk Cancelled: ' || (p_payload->>'reason') || ']' 
                ELSE description 
            END,
            updated_by = p_user_id,
            updated_at = NOW()
        WHERE id IN (
            SELECT (jsonb_array_elements_text(v_ids))::UUID
        ) AND institute_id = p_institute_id;

        GET DIAGNOSTICS v_cancelled_count = ROW_COUNT;

        RETURN jsonb_build_object(
            'success', TRUE,
            'message', 'Selected live classes cancelled successfully',
            'cancelled_count', v_cancelled_count
        );

    ELSIF UPPER(p_action) = 'BULK_DELETE' THEN
        v_ids := COALESCE(p_payload->'session_ids', p_payload->'class_ids');
        IF v_ids IS NULL OR jsonb_array_length(v_ids) = 0 THEN
            RETURN jsonb_build_object('success', FALSE, 'error', 'No class IDs provided for bulk delete');
        END IF;

        FOR v_item_id IN SELECT jsonb_array_elements(v_ids) LOOP
            v_target_id := (v_item_id#>>'{}')::UUID;
            DELETE FROM public.live_class_participants WHERE live_class_id = v_target_id;
            DELETE FROM public.live_class_attendance WHERE live_class_id = v_target_id;
            DELETE FROM public.live_class_chats WHERE live_class_id = v_target_id;
            DELETE FROM public.live_class_polls WHERE session_id = v_target_id;
            DELETE FROM public.live_class_questions WHERE session_id = v_target_id;
            DELETE FROM public.live_class_breakout_rooms WHERE session_id = v_target_id;
            DELETE FROM public.live_classes WHERE id = v_target_id AND institute_id = p_institute_id;
            v_deleted_count := v_deleted_count + 1;
        END LOOP;

        RETURN jsonb_build_object(
            'success', TRUE,
            'message', 'Selected live classes deleted successfully',
            'deleted_count', v_deleted_count
        );

    ELSE
        RETURN jsonb_build_object('success', FALSE, 'error', 'Unsupported action: ' || p_action);
    END IF;
END;
$function$
;

CREATE OR REPLACE FUNCTION public.sp_register_campus_gateway(p_institute_id uuid, p_gateway_name text, p_gateway_type text, p_ip_address text, p_mac_address text, p_protocols text, p_building_id uuid, p_floor_id uuid, p_room_id uuid, p_location_path text, p_metadata jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $function$
DECLARE
  v_new_id UUID := gen_random_uuid();
  v_gw_code TEXT;
  v_next_num INT;
  v_created JSONB;
BEGIN
  -- Generate next gateway code
  SELECT COALESCE(MAX(SUBSTRING(gateway_code FROM 4)::int), 0) + 1
  INTO v_next_num
  FROM public.campus_iot_gateways
  WHERE institute_id = p_institute_id AND gateway_code ~ '^GW-[0-9]+$';

  v_gw_code := 'GW-' || LPAD(COALESCE(v_next_num, 1)::text, 4, '0');

  INSERT INTO public.campus_iot_gateways (
    id, institute_id, gateway_code, gateway_name, gateway_type,
    ip_address, mac_address, protocols, protocol,
    building_id, floor_id, room_id, location_path,
    status, is_online, connected_devices_count,
    cpu_usage_pct, memory_usage_pct, temperature_celsius,
    uptime_seconds, uptime_display, firmware_version,
    serial_number, model, manufacturer, hardware_version,
    last_heartbeat_at, created_at, updated_at
  ) VALUES (
    v_new_id, p_institute_id, v_gw_code, p_gateway_name, COALESCE(p_gateway_type, 'edge_router'),
    p_ip_address, p_mac_address, COALESCE(p_protocols, 'MQTT, Modbus'), COALESCE(p_protocols, 'MQTT'),
    p_building_id, p_floor_id, p_room_id, COALESCE(p_location_path, 'Main Block'),
    'online', true, 0,
    14.2, 35.0, 36.5,
    3600, '0 days, 01:00:00 (100.0%)', 'v2.4.0',
    'SN-GW-2025-' || v_gw_code, 'EdgeRouter IoT X-400', 'SHAMIIT Embedded', 'HW-Rev3',
    NOW(), NOW(), NOW()
  );

  -- Log operation
  INSERT INTO public.iot_gateway_operations (
    institute_id, gateway_id, operation_type, initiated_by, status, details, created_at
  ) VALUES (
    p_institute_id, v_new_id, 'register', 'IoT System Administrator', 'success',
    jsonb_build_object('gateway_code', v_gw_code, 'gateway_name', p_gateway_name), NOW()
  );

  -- Return created gateway
  SELECT jsonb_build_object(
    'id', id,
    'gateway_code', gateway_code,
    'gateway_name', gateway_name,
    'gateway_type', gateway_type,
    'ip_address', ip_address,
    'location_path', location_path,
    'status', status,
    'is_online', is_online
  ) INTO v_created
  FROM public.campus_iot_gateways
  WHERE id = v_new_id;

  RETURN jsonb_build_object(
    'success', true,
    'gateway', v_created,
    'message', 'Gateway ' || p_gateway_name || ' (' || v_gw_code || ') registered successfully.'
  );
END;
$function$
;

CREATE OR REPLACE FUNCTION public.sp_seed_broadcast_destinations_if_empty(p_broadcast_id integer, p_institute_id uuid)
 RETURNS void
 LANGUAGE plpgsql
AS $function$
DECLARE
    v_cnt INTEGER;
BEGIN
    SELECT COUNT(*) INTO v_cnt FROM public.broadcast_destinations WHERE broadcast_id = p_broadcast_id;
    IF v_cnt > 0 THEN
        RETURN;
    END IF;

    INSERT INTO public.broadcast_destinations (
        broadcast_id, platform_key, destination_name, rtmp_url, stream_key, is_active, is_connected, sync_status
    )
    SELECT
        p_broadcast_id,
        a.platform_key,
        a.platform_name,
        COALESCE(NULLIF(a.server_url, ''), 'rtmp://live.shamiit.internal/stream'),
        COALESCE(a.stream_key, ''),
        COALESCE(a.is_enabled, FALSE),
        COALESCE(a.is_connected, FALSE),
        'ready'
    FROM public.broadcast_platform_accounts a
    WHERE a.institute_id = p_institute_id;

    IF NOT FOUND THEN
        INSERT INTO public.broadcast_destinations (
            broadcast_id, platform_key, destination_name, rtmp_url, stream_key, is_active, is_connected, sync_status
        ) VALUES
            (p_broadcast_id, 'youtube', 'YouTube Live', 'rtmp://a.rtmp.youtube.com/live2', '', FALSE, FALSE, 'ready'),
            (p_broadcast_id, 'facebook', 'Facebook Live', 'rtmps://live-api-s.facebook.com:443/rtmp/', '', FALSE, FALSE, 'ready'),
            (p_broadcast_id, 'custom_rtmp', 'Custom RTMP', 'rtmp://live.shamiit.internal/stream', '', FALSE, TRUE, 'ready');
    END IF;
END;
$function$
;

CREATE OR REPLACE FUNCTION public.sp_validate_live_class_code(p_institute_id uuid, p_user_id uuid, p_code character varying)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_clean_code VARCHAR(32);
    v_session RECORD;
    v_teacher RECORD;
    v_class_sec RECORD;
    v_can_join BOOLEAN := FALSE;
    v_waiting_required BOOLEAN := FALSE;
BEGIN
    v_clean_code := UPPER(TRIM(p_code));

    -- Lookup session by room_code or id
    SELECT lc.*
    INTO v_session
    FROM public.live_classes lc
    WHERE lc.institute_id = p_institute_id
      AND (UPPER(TRIM(lc.room_code)) = v_clean_code OR lc.id::text = p_code)
      AND lc.status != 'cancelled'
    ORDER BY lc.created_at DESC
    LIMIT 1;

    IF NOT FOUND THEN
        RETURN jsonb_build_object(
            'success', FALSE,
            'status_code', 'NOT_FOUND',
            'message', 'Meeting code not found or session has been cancelled'
        );
    END IF;

    -- Check if meeting locked
    IF COALESCE(v_session.is_locked, FALSE) THEN
        RETURN jsonb_build_object(
            'success', FALSE,
            'status_code', 'LOCKED',
            'message', 'This live class has been locked by the host'
        );
    END IF;

    -- Check meeting status
    IF v_session.status = 'completed' THEN
        RETURN jsonb_build_object(
            'success', FALSE,
            'status_code', 'ENDED',
            'message', 'This live class has already ended',
            'session_id', v_session.id
        );
    END IF;

    -- Get Teacher / Host Profile
    SELECT id, full_name, role, avatar_url
    INTO v_teacher
    FROM public.profiles
    WHERE id = v_session.teacher_id;

    -- Get Class & Section Names
    SELECT
        ac.name AS class_name,
        asec.name AS section_name,
        s.name AS subject_name,
        COALESCE(s.icon, '📚') AS subject_icon
    INTO v_class_sec
    FROM public.live_classes lc
    LEFT JOIN public.academic_classes ac ON ac.id = lc.class_id
    LEFT JOIN public.academic_sections asec ON asec.id = lc.section_id
    LEFT JOIN public.subjects s ON s.id = lc.subject_id
    WHERE lc.id = v_session.id;

    -- Determine join eligibility
    IF v_session.status IN ('live', 'scheduled', 'upcoming', 'waiting') THEN
        v_can_join := TRUE;
    END IF;

    IF COALESCE(v_session.waiting_room_enabled, FALSE) AND v_session.teacher_id != p_user_id THEN
        v_waiting_required := TRUE;
    END IF;

    -- Automatically save/update in recent codes table for the authenticated user
    IF p_user_id IS NOT NULL THEN
        INSERT INTO public.live_class_recent_codes (
            user_id,
            session_id,
            meeting_code,
            class_subject,
            teacher_name,
            last_joined_at
        ) VALUES (
            p_user_id,
            v_session.id,
            v_clean_code,
            COALESCE(v_class_sec.class_name || ' - ' || v_class_sec.section_name, v_session.target_class, 'Class 10 - A'),
            COALESCE(v_teacher.full_name, 'R. Kumar (Teacher)'),
            NOW()
        )
        ON CONFLICT (user_id, meeting_code)
        DO UPDATE SET
            session_id = EXCLUDED.session_id,
            class_subject = EXCLUDED.class_subject,
            teacher_name = EXCLUDED.teacher_name,
            last_joined_at = NOW();
    END IF;

    RETURN jsonb_build_object(
        'success', TRUE,
        'status_code', 'CAN_JOIN',
        'message', 'Meeting code verified successfully',
        'session', jsonb_build_object(
            'id', v_session.id,
            'title', v_session.title,
            'room_code', v_session.room_code,
            'class_section', COALESCE(v_class_sec.class_name || ' - ' || v_class_sec.section_name, v_session.target_class, 'Class 10 - A'),
            'subject', COALESCE(v_class_sec.subject_name, 'Mathematics'),
            'subject_icon', COALESCE(v_class_sec.subject_icon, '📐'),
            'topic', v_session.title,
            'description', v_session.description,
            'status', v_session.status,
            'is_live', (v_session.status = 'live'),
            'waiting_room_enabled', COALESCE(v_session.waiting_room_enabled, FALSE),
            'waiting_required', v_waiting_required,
            'recording_enabled', COALESCE(v_session.recording_enabled, TRUE),
            'scheduled_date', TO_CHAR(COALESCE(v_session.scheduled_at, NOW()), 'Dy, DD Mon YYYY'),
            'scheduled_time', TO_CHAR(COALESCE(v_session.scheduled_at, NOW()), 'HH12:MI AM') || ' - ' ||
                              TO_CHAR(COALESCE(v_session.scheduled_at, NOW()) + (COALESCE(v_session.duration_minutes, 45) || ' minutes')::interval, 'HH12:MI AM'),
            'duration_minutes', COALESCE(v_session.duration_minutes, 45),
            'meeting_link', COALESCE(v_session.meeting_link, '/meet/' || LOWER(v_session.room_code)),
            'host_name', COALESCE(v_teacher.full_name, 'R. Kumar (Teacher)'),
            'host_role', COALESCE(v_teacher.role, 'Teacher')
        )
    );
END;
$function$
;

CREATE OR REPLACE FUNCTION public.fn_lc_get_public_bootstrap(p_institute_id uuid DEFAULT NULL::uuid, p_session_token text DEFAULT NULL::text, p_source_page text DEFAULT '/'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
AS $function$
DECLARE
    v_institute_id UUID := p_institute_id;
    v_institute RECORD;
    v_cfg JSONB := '{}'::jsonb;
    v_sys RECORD;
    v_visitor RECORD;
    v_visitor_json JSONB := NULL;
    v_convs JSONB := '[]'::jsonb;
    v_cats JSONB := '[]'::jsonb;
    v_online_agents INTEGER := 0;
BEGIN
    IF v_institute_id IS NULL THEN
        SELECT id INTO v_institute_id FROM public.institutes ORDER BY created_at ASC LIMIT 1;
    END IF;

    SELECT id, name, logo_url, phone, owner_email INTO v_institute FROM public.institutes WHERE id = v_institute_id LIMIT 1;
    SELECT contact_email, contact_phone INTO v_sys FROM public.system_configurations WHERE institute_id = v_institute_id LIMIT 1;

    SELECT COALESCE(published_config, draft_config, '{}'::jsonb)
    INTO v_cfg
    FROM public.live_chat_configs
    WHERE institute_id = v_institute_id
    LIMIT 1;

    SELECT COUNT(*) INTO v_online_agents
    FROM public.live_chat_agent_profiles
    WHERE institute_id = v_institute_id
      AND is_enabled = TRUE
      AND availability = 'Available';

    SELECT COALESCE((public.fn_get_lookup_by_code(v_institute_id, 'CONTACT_ENQUIRY_CATEGORY', FALSE)->'values'), '[]'::jsonb)
    INTO v_cats;

    IF NULLIF(TRIM(COALESCE(p_session_token, '')), '') IS NOT NULL THEN
        SELECT * INTO v_visitor
        FROM public.live_chat_visitors
        WHERE session_token = TRIM(p_session_token)
          AND institute_id = v_institute_id
        LIMIT 1;

        IF v_visitor.id IS NOT NULL THEN
            UPDATE public.live_chat_visitors
            SET is_online = TRUE,
                current_page = COALESCE(NULLIF(TRIM(p_source_page), ''), current_page),
                last_seen_at = NOW(),
                updated_at = NOW()
            WHERE id = v_visitor.id;

            SELECT COALESCE(jsonb_agg(
                jsonb_build_object(
                    'id', c.id,
                    'reference_number', c.reference_number,
                    'mode', c.mode,
                    'status', c.status,
                    'handover_status', c.handover_status,
                    'category_code', c.category_code,
                    'last_message_preview', c.last_message_preview,
                    'last_activity_at', c.last_activity_at,
                    'unread_visitor_count', c.unread_visitor_count,
                    'created_at', c.created_at
                ) ORDER BY c.last_activity_at DESC
            ), '[]'::jsonb)
            INTO v_convs
            FROM public.live_chat_conversations c
            WHERE c.visitor_id = v_visitor.id;

            v_visitor_json := jsonb_build_object(
                'id', v_visitor.id,
                'anonymous_code', v_visitor.anonymous_code,
                'full_name', v_visitor.full_name,
                'email', v_visitor.email,
                'mobile_number', v_visitor.mobile_number,
                'is_blocked', v_visitor.is_blocked
            );
        END IF;
    END IF;

    RETURN jsonb_build_object(
        'success', TRUE,
        'institute_id', v_institute_id,
        'institution', jsonb_build_object(
            'id', v_institute.id,
            'name', COALESCE(v_institute.name, 'Institute ERP'),
            'logo_url', v_institute.logo_url,
            'support_email', COALESCE(v_sys.contact_email, v_institute.owner_email, 'support@shamiit.com'),
            'support_phone', COALESCE(v_sys.contact_phone, v_institute.phone, '+91 98765 43210')
        ),
        'config', jsonb_build_object(
            'widget', COALESCE(v_cfg->'widget', '{}'::jsonb),
            'ai', jsonb_build_object(
                'enabled', COALESCE((v_cfg->'ai'->>'enabled')::BOOLEAN, TRUE),
                'maintenance_mode', COALESCE((v_cfg->'ai'->>'maintenance_mode')::BOOLEAN, FALSE),
                'fallback_message', v_cfg->'ai'->>'fallback_message',
                'assistant_name', COALESCE(v_cfg->'ai'->>'assistant_name', 'EduAI'),
                'supported_languages', COALESCE(v_cfg->'ai'->'supported_languages', '["English"]'::jsonb)
            ),
            'operations', jsonb_build_object(
                'live_chat_online', COALESCE((v_cfg->'operations'->>'live_chat_online')::BOOLEAN, TRUE) AND (v_online_agents > 0),
                'available_agents_count', v_online_agents,
                'max_attachment_mb', COALESCE((v_cfg->'operations'->>'max_attachment_mb')::INTEGER, 5),
                'allowed_extensions', COALESCE(v_cfg->'operations'->'allowed_extensions', '["pdf","jpg","jpeg","png","doc","docx"]'::jsonb)
            )
        ),
        'visitor', v_visitor_json,
        'previous_conversations', v_convs,
        'categories', v_cats
    );
END;
$function$
;

CREATE OR REPLACE FUNCTION public.fn_record_lookup_audit(p_institute_id uuid, p_user_id uuid, p_event_type text, p_action text, p_resource text, p_resource_type text, p_lookup_key_id uuid, p_details jsonb DEFAULT '{}'::jsonb, p_before_state jsonb DEFAULT NULL::jsonb, p_after_state jsonb DEFAULT NULL::jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_user_email TEXT;
    v_user_name TEXT;
    v_user_role TEXT;
BEGIN
    IF p_user_id IS NOT NULL THEN
        SELECT email, full_name, role 
        INTO v_user_email, v_user_name, v_user_role 
        FROM public.profiles 
        WHERE id = p_user_id;
    END IF;

    INSERT INTO public.audit_logs (
        institute_id,
        user_id,
        user_email,
        user_name,
        user_role,
        event_type,
        module,
        action,
        resource,
        resource_type,
        status,
        changes,
        created_at
    ) VALUES (
        p_institute_id,
        p_user_id,
        COALESCE(v_user_email, 'system@shamiit.com'),
        COALESCE(v_user_name, 'System User'),
        COALESCE(v_user_role, 'staff'),
        p_event_type,
        'Lookup Management',
        p_action,
        p_resource,
        p_resource_type,
        'Success',
        jsonb_build_object(
            'lookup_key_id', p_lookup_key_id,
            'details', COALESCE(p_details, '{}'::JSONB),
            'before_state', p_before_state,
            'after_state', p_after_state
        ),
        NOW()
    );
EXCEPTION WHEN OTHERS THEN
    NULL;
END;
$function$
;

CREATE OR REPLACE FUNCTION public.proc_capture_table_audit_event()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $function$
DECLARE
  v_user_id UUID;
  v_institute_id UUID;
  v_user_name TEXT := 'System';
  v_user_email TEXT := 'system@shamiit.com';
  v_user_role TEXT := 'System';
  v_action TEXT;
  v_event_type TEXT;
  v_changes JSONB := '{}'::jsonb;
  v_resource TEXT := '-';
BEGIN
  -- Determine user_id from NEW/OLD audit columns or auth.uid()
  IF (TG_OP = 'DELETE') THEN
    v_user_id := COALESCE(OLD.updated_by, OLD.created_by, auth.uid());
    v_institute_id := OLD.institute_id;
    v_event_type := 'Delete';
    v_action := 'Deleted Record in ' || TG_TABLE_NAME;
    v_changes := jsonb_build_object('old_data', to_jsonb(OLD));
    v_resource := COALESCE(OLD.id::text, '-');
  ELSIF (TG_OP = 'UPDATE') THEN
    v_user_id := COALESCE(NEW.updated_by, NEW.created_by, auth.uid());
    v_institute_id := NEW.institute_id;
    v_event_type := 'Update';
    v_action := 'Updated Record in ' || TG_TABLE_NAME;
    v_changes := jsonb_build_object('old_data', to_jsonb(OLD), 'new_data', to_jsonb(NEW));
    v_resource := COALESCE(NEW.id::text, '-');
  ELSE -- INSERT
    v_user_id := COALESCE(NEW.created_by, NEW.updated_by, auth.uid());
    v_institute_id := NEW.institute_id;
    v_event_type := 'Create';
    v_action := 'Created Record in ' || TG_TABLE_NAME;
    v_changes := jsonb_build_object('new_data', to_jsonb(NEW));
    v_resource := COALESCE(NEW.id::text, '-');
  END IF;

  -- Lookup User Profile Details if user_id is present
  IF v_user_id IS NOT NULL THEN
    SELECT full_name, email, role, COALESCE(v_institute_id, institute_id)
    INTO v_user_name, v_user_email, v_user_role, v_institute_id
    FROM public.profiles
    WHERE id = v_user_id LIMIT 1;
  END IF;

  -- Insert Audit Record asynchronously inside DB engine
  INSERT INTO public.audit_logs (
    institute_id,
    user_id,
    user_email,
    user_name,
    user_role,
    event_type,
    module,
    action,
    resource,
    resource_type,
    status,
    changes,
    created_at
  )
  VALUES (
    v_institute_id,
    v_user_id,
    COALESCE(v_user_email, 'system@shamiit.com'),
    COALESCE(v_user_name, 'System User'),
    COALESCE(v_user_role, 'User'),
    v_event_type,
    INITCAP(REPLACE(TG_TABLE_NAME, '_', ' ')),
    v_action,
    v_resource,
    TG_TABLE_NAME,
    'Success',
    v_changes,
    NOW()
  );

  IF (TG_OP = 'DELETE') THEN
    RETURN OLD;
  END IF;
  RETURN NEW;
END;
$function$
;
