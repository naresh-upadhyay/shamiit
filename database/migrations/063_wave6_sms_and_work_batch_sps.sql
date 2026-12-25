-- Migration 063: Wave 6 Stored Procedures & N+1 Elimination (Master Backend)
-- 1. SMS Gateway batch event ingest (up to 8N DB calls -> 1 atomic DB round-trip)
-- 2. Work Management bulk assignee setter (N*M nested loop -> 1 set-based statement)

CREATE OR REPLACE FUNCTION public.fn_sms_gateway_ingest_events_batch(
    p_institute_id UUID,
    p_device_id TEXT,
    p_events JSONB
)
RETURNS JSONB
LANGUAGE plpgsql
AS $$
DECLARE
    v_ev JSONB;
    v_etype TEXT;
    v_msg_uuid TEXT;
    v_sim_slot INT;
    v_sub_id INT;
    v_carrier TEXT;
    v_parts JSONB;
    v_reason TEXT;
    v_retry INT;
    v_title TEXT;
    v_desc TEXT;
    v_ev_uuid TEXT;
    v_ev_ts TEXT;
    v_mq_res JSONB;
    v_msg_row RECORD;
    v_processed INT := 0;
    v_mq_broadcasts JSONB := '[]'::jsonb;
    v_webhooks JSONB := '[]'::jsonb;
BEGIN
    FOR v_ev IN SELECT * FROM jsonb_array_elements(COALESCE(p_events, '[]'::jsonb)) LOOP
        v_processed := v_processed + 1;
        v_etype := UPPER(COALESCE(v_ev->>'event_type', ''));
        v_msg_uuid := NULLIF(v_ev->>'message_uuid', '');
        v_sim_slot := NULLIF(v_ev->>'sim_slot', '')::INT;
        v_sub_id := NULLIF(v_ev->>'subscription_id', '')::INT;
        v_carrier := v_ev->>'carrier_name';
        v_parts := CASE WHEN jsonb_typeof(v_ev->'part_statuses') = 'null' OR v_ev->'part_statuses' IS NULL
                        THEN NULL ELSE v_ev->'part_statuses' END;
        v_reason := COALESCE(NULLIF(v_ev->>'failure_reason', ''), v_ev->>'description');
        v_retry := NULLIF(v_ev->>'retry_count', '')::INT;
        v_title := LEFT(COALESCE(NULLIF(v_ev->>'title', ''), v_etype || ' (' || COALESCE(v_msg_uuid, p_device_id) || ')'), 200);
        v_desc := COALESCE(NULLIF(v_ev->>'description', ''), v_ev->>'failure_reason');
        v_ev_uuid := LEFT(NULLIF(v_ev->>'event_uuid', ''), 100);
        v_ev_ts := NULLIF(v_ev->>'event_timestamp', '');

        IF v_msg_uuid IS NOT NULL THEN
            IF v_etype = 'SMS_SUBMITTED' THEN
                UPDATE public.sms_gateway_messages
                SET status = CASE WHEN status IN ('SENT', 'DELIVERED') THEN status ELSE 'SENDING' END,
                    submitted_at = COALESCE(submitted_at, NOW()),
                    sending_sim_slot = COALESCE(v_sim_slot, sending_sim_slot),
                    sending_subscription_id = COALESCE(v_sub_id, sending_subscription_id),
                    carrier_name = COALESCE(v_carrier, carrier_name),
                    part_statuses = COALESCE(v_parts, part_statuses),
                    updated_at = NOW()
                WHERE message_uuid = v_msg_uuid;
            ELSIF v_etype = 'SMS_SENT' THEN
                UPDATE public.sms_gateway_messages
                SET status = CASE WHEN status = 'DELIVERED' THEN 'DELIVERED' ELSE 'SENT' END,
                    submitted_at = COALESCE(submitted_at, NOW()),
                    sending_sim_slot = COALESCE(v_sim_slot, sending_sim_slot),
                    sending_subscription_id = COALESCE(v_sub_id, sending_subscription_id),
                    carrier_name = COALESCE(v_carrier, carrier_name),
                    part_statuses = COALESCE(v_parts, part_statuses),
                    updated_at = NOW()
                WHERE message_uuid = v_msg_uuid;
                IF v_sub_id IS NOT NULL THEN
                    UPDATE public.sms_gateway_sims
                    SET sent_count = sent_count + 1
                    WHERE device_id = p_device_id AND subscription_id = v_sub_id;
                END IF;
            ELSIF v_etype = 'SMS_DELIVERED' THEN
                UPDATE public.sms_gateway_messages
                SET status = 'DELIVERED',
                    delivered_at = NOW(),
                    part_statuses = COALESCE(v_parts, part_statuses),
                    updated_at = NOW()
                WHERE message_uuid = v_msg_uuid;
            ELSIF v_etype = 'SMS_FAILED' THEN
                UPDATE public.sms_gateway_messages
                SET status = 'FAILED',
                    failure_reason = COALESCE(v_reason, failure_reason),
                    retry_count = COALESCE(v_retry, retry_count + 1),
                    part_statuses = COALESCE(v_parts, part_statuses),
                    updated_at = NOW()
                WHERE message_uuid = v_msg_uuid;
                IF v_sub_id IS NOT NULL THEN
                    UPDATE public.sms_gateway_sims
                    SET failed_count = failed_count + 1
                    WHERE device_id = p_device_id AND subscription_id = v_sub_id;
                END IF;
            END IF;
        END IF;

        BEGIN
            INSERT INTO public.sms_gateway_events (
                institute_id, event_uuid, event_type, title, description,
                device_id, message_uuid, sim_slot, subscription_id, event_timestamp
            ) VALUES (
                p_institute_id, COALESCE(v_ev_uuid, gen_random_uuid()::text), v_etype, v_title, v_desc,
                p_device_id, v_msg_uuid, v_sim_slot, v_sub_id, COALESCE(v_ev_ts::timestamptz, NOW())
            )
            ON CONFLICT DO NOTHING;
        EXCEPTION WHEN OTHERS THEN
            -- Keep batch moving if an individual event row has malformed timestamp/uuid
            NULL;
        END;

        IF v_msg_uuid IS NOT NULL AND v_etype IN ('SMS_SUBMITTED', 'SMS_SENT', 'SMS_DELIVERED', 'SMS_FAILED') THEN
            BEGIN
                SELECT public.fn_mq_sync_sms_gateway_event(
                    v_msg_uuid, v_etype, p_device_id, v_sim_slot, v_sub_id, v_carrier, v_reason,
                    jsonb_build_object('part_statuses', COALESCE(v_parts, '[]'::jsonb), 'event_timestamp', v_ev_ts)
                ) INTO v_mq_res;
                IF jsonb_typeof(v_mq_res) = 'object' AND COALESCE((v_mq_res->>'matched')::boolean, FALSE) THEN
                    v_mq_broadcasts := v_mq_broadcasts || jsonb_build_array(jsonb_build_object(
                        'institute_id', COALESCE(v_mq_res->>'institute_id', p_institute_id::text),
                        'queue_id', v_mq_res->>'queue_id',
                        'queue_code', v_mq_res->>'queue_code',
                        'status', v_mq_res->>'status',
                        'gateway_event', v_etype
                    ));
                END IF;
            EXCEPTION WHEN OTHERS THEN
                NULL;
            END;

            SELECT external_queue_id::text AS external_queue_id, source_app, callback_url,
                   COALESCE(org_id, institute_id)::text AS org_id, reference_id, recipient_number
            INTO v_msg_row
            FROM public.sms_gateway_messages
            WHERE message_uuid = v_msg_uuid
            LIMIT 1;

            IF FOUND AND (
                COALESCE(TRIM(v_msg_row.callback_url), '') <> ''
                OR v_msg_row.external_queue_id IS NOT NULL
                OR LOWER(COALESCE(v_msg_row.source_app, '')) IN ('edushamiit', 'edushamiit_admin', 'edushamiit_partners')
            ) THEN
                v_webhooks := v_webhooks || jsonb_build_array(jsonb_build_object(
                    'org_id', COALESCE(v_msg_row.org_id, p_institute_id::text),
                    'target_url', NULLIF(TRIM(v_msg_row.callback_url), ''),
                    'payload', jsonb_build_object(
                        'event', 'SMS_DELIVERY_EVENT',
                        'message_uuid', v_msg_uuid,
                        'external_queue_id', v_msg_row.external_queue_id,
                        'reference_id', v_msg_row.reference_id,
                        'recipient_number', v_msg_row.recipient_number,
                        'event_type', v_etype,
                        'device_id', p_device_id,
                        'sim_slot', v_sim_slot,
                        'subscription_id', v_sub_id,
                        'carrier_name', v_carrier,
                        'failure_reason', v_reason,
                        'part_statuses', COALESCE(v_parts, '[]'::jsonb),
                        'event_timestamp', v_ev_ts
                    )
                ));
            END IF;
        END IF;
    END LOOP;

    RETURN jsonb_build_object(
        'processed', v_processed,
        'mq_broadcasts', v_mq_broadcasts,
        'webhooks', v_webhooks
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_work_bulk_set_assignees(
    p_item_ids UUID[],
    p_assignee_ids UUID[],
    p_mode TEXT DEFAULT 'replace'
)
RETURNS JSONB
LANGUAGE plpgsql
AS $$
BEGIN
    IF p_item_ids IS NULL OR array_length(p_item_ids, 1) IS NULL THEN
        RETURN jsonb_build_object('updated', 0);
    END IF;

    IF p_mode = 'clear' THEN
        DELETE FROM public.work_item_assignees WHERE work_item_id = ANY(p_item_ids);
    ELSIF p_mode = 'add' THEN
        IF p_assignee_ids IS NOT NULL AND array_length(p_assignee_ids, 1) IS NOT NULL THEN
            INSERT INTO public.work_item_assignees (work_item_id, user_id, role_type)
            SELECT wi, uid, 'PRIMARY'
            FROM unnest(p_item_ids) AS wi
            CROSS JOIN unnest(p_assignee_ids) AS uid
            ON CONFLICT (work_item_id, user_id, role_type) DO NOTHING;
        END IF;
    ELSE
        -- replace
        DELETE FROM public.work_item_assignees WHERE work_item_id = ANY(p_item_ids);
        IF p_assignee_ids IS NOT NULL AND array_length(p_assignee_ids, 1) IS NOT NULL THEN
            INSERT INTO public.work_item_assignees (work_item_id, user_id, role_type)
            SELECT wi, uid, 'PRIMARY'
            FROM unnest(p_item_ids) AS wi
            CROSS JOIN unnest(p_assignee_ids) AS uid
            ON CONFLICT (work_item_id, user_id, role_type) DO NOTHING;
        END IF;
    END IF;

    UPDATE public.work_items SET updated_at = NOW() WHERE id = ANY(p_item_ids);
    RETURN jsonb_build_object('updated', COALESCE(array_length(p_item_ids, 1), 0));
END;
$$;
