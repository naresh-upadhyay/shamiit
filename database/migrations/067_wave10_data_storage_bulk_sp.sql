-- Migration 067: Wave 10 Stored Procedures & N+1 Elimination (Master Backend)
-- Atomic bulk data-storage action SP (N sequential SP/DELETE calls -> 1 DB round-trip).

CREATE OR REPLACE FUNCTION public.fn_platform_bulk_data_storage_action(
    p_action TEXT,
    p_ids UUID[],
    p_actor_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql
AS $$
DECLARE
    v_act TEXT := LOWER(TRIM(COALESCE(p_action, '')));
    v_id UUID;
    v_res JSONB;
    v_results JSONB := '[]'::jsonb;
    v_hold BOOLEAN;
    v_proc_act TEXT;
BEGIN
    IF p_ids IS NULL OR array_length(p_ids, 1) IS NULL THEN
        RETURN jsonb_build_object('invalid_ids', TRUE, 'results', '[]'::jsonb, 'processed', 0);
    END IF;

    IF v_act = 'backup' THEN
        FOREACH v_id IN ARRAY p_ids LOOP
            v_res := COALESCE(public.fn_platform_create_backup(
                'single_institute', v_id, 'manual_bulk', 30, 'Bulk backup snapshot', p_actor_id
            ), '{}'::jsonb);
            v_results := v_results || jsonb_build_array(jsonb_build_object('id', v_id::text) || v_res);
        END LOOP;
    ELSIF v_act = 'recalculate' THEN
        v_res := COALESCE(public.fn_platform_recalculate_storage(p_actor_id), '{}'::jsonb);
        v_results := v_results || jsonb_build_array(v_res);
    ELSIF v_act IN ('verify', 'drill') THEN
        FOREACH v_id IN ARRAY p_ids LOOP
            v_res := COALESCE(public.fn_platform_verify_or_drill_backup(v_id, v_act, p_actor_id), '{}'::jsonb);
            v_results := v_results || jsonb_build_array(jsonb_build_object('id', v_id::text) || v_res);
        END LOOP;
    ELSIF v_act = 'delete_backups' THEN
        DELETE FROM public.backup_records WHERE id = ANY(p_ids);
        SELECT COALESCE(jsonb_agg(jsonb_build_object('id', x::text, 'success', TRUE)), '[]'::jsonb)
        INTO v_results FROM unnest(p_ids) AS x;
    ELSIF v_act IN ('legal_hold', 'release_hold', 'reject', 'check_dependencies') THEN
        v_hold := (v_act = 'legal_hold');
        v_proc_act := CASE WHEN v_act IN ('legal_hold', 'release_hold') THEN 'toggle_hold' ELSE v_act END;
        FOREACH v_id IN ARRAY p_ids LOOP
            v_res := COALESCE(public.fn_platform_process_deletion_request(
                v_id, v_proc_act, v_hold, 'Bulk ' || v_act, p_actor_id
            ), '{}'::jsonb);
            v_results := v_results || jsonb_build_array(jsonb_build_object('id', v_id::text) || v_res);
        END LOOP;
    ELSE
        RETURN jsonb_build_object('unsupported', TRUE, 'results', '[]'::jsonb, 'processed', 0);
    END IF;

    RETURN jsonb_build_object(
        'results', v_results,
        'processed', COALESCE(array_length(p_ids, 1), 0)
    );
END;
$$;
