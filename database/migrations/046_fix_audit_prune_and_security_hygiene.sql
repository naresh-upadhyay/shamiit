-- ============================================================================
-- Migration 046: Fix fn_prune_audit_logs immutable trigger conflict & search_path
-- ============================================================================

CREATE OR REPLACE FUNCTION public.fn_prune_audit_logs(p_days_keep INT DEFAULT 90)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_days INT := GREATEST(14, COALESCE(p_days_keep, 90));
    v_cutoff TIMESTAMPTZ := NOW() - make_interval(days => v_days);
    v_plat BIGINT := 0;
    v_audit BIGINT := 0;
    v_master BIGINT := 0;
BEGIN
    -- platform_audit_logs is protected by trg_immutable_platform_audit_logs (append-only compliance log).
    -- Prune mutable operational audit tables safely without triggering compliance errors.
    IF to_regclass('public.audit_logs') IS NOT NULL THEN
        DELETE FROM public.audit_logs WHERE created_at < v_cutoff;
        GET DIAGNOSTICS v_audit = ROW_COUNT;
    END IF;

    IF to_regclass('public.master_audit_logs') IS NOT NULL THEN
        DELETE FROM public.master_audit_logs WHERE created_at < v_cutoff;
        GET DIAGNOSTICS v_master = ROW_COUNT;
    END IF;

    RETURN jsonb_build_object(
        'success', TRUE,
        'days_keep', v_days,
        'deleted_platform_audit_logs', v_plat,
        'deleted_audit_logs', v_audit,
        'deleted_master_audit_logs', v_master,
        'note', 'platform_audit_logs retained per immutability policy'
    );
END;
$$;

DO $$
DECLARE
    r RECORD;
BEGIN
    FOR r IN
        SELECT p.oid, n.nspname, p.proname, pg_get_function_identity_arguments(p.oid) AS args
        FROM pg_proc p
        JOIN pg_namespace n ON n.oid = p.pronamespace
        WHERE n.nspname = 'public'
          AND p.proname IN ('fn_prune_api_request_logs', 'fn_prune_audit_logs')
          AND (p.proconfig IS NULL OR NOT EXISTS (
              SELECT 1 FROM unnest(p.proconfig) cfg WHERE cfg LIKE 'search_path=%'
          ))
    LOOP
        EXECUTE format('ALTER FUNCTION %I.%I(%s) SET search_path = public, pg_temp;', r.nspname, r.proname, r.args);
    END LOOP;
END $$;
