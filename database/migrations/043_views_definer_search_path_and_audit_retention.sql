-- 043: Harden public views (security_invoker), SECURITY DEFINER search_path, and audit log retention SP

-- 1. Enforce security_invoker = true on all public views so caller RLS applies
DO $$
DECLARE
    v_name TEXT;
BEGIN
    FOR v_name IN
        SELECT c.relname
        FROM pg_class c
        JOIN pg_namespace n ON n.oid = c.relnamespace
        WHERE n.nspname = 'public'
          AND c.relkind = 'v'
          AND coalesce((SELECT option_value FROM pg_options_to_table(c.reloptions) WHERE option_name = 'security_invoker'), 'false') <> 'true'
    LOOP
        EXECUTE format('ALTER VIEW public.%I SET (security_invoker = true);', v_name);
    END LOOP;
END $$;

-- 2. Pin search_path = public, pg_temp on every public SECURITY DEFINER function missing it
DO $$
DECLARE
    fn RECORD;
BEGIN
    FOR fn IN
        SELECT p.oid::regprocedure AS fn_sig
        FROM pg_proc p
        JOIN pg_namespace n ON n.oid = p.pronamespace
        WHERE n.nspname = 'public'
          AND p.prosecdef
          AND (p.proconfig IS NULL OR NOT array_to_string(p.proconfig, ',') ~ 'search_path')
    LOOP
        EXECUTE format('ALTER ROUTINE %s SET search_path = public, pg_temp;', fn.fn_sig);
    END LOOP;
END $$;

-- 3. Add indexes + automated retention pruning for high-volume audit log tables
CREATE INDEX IF NOT EXISTS idx_platform_audit_logs_created_at
    ON public.platform_audit_logs (created_at);

CREATE INDEX IF NOT EXISTS idx_audit_logs_created_at
    ON public.audit_logs (created_at);

CREATE INDEX IF NOT EXISTS idx_master_audit_logs_created_at
    ON public.master_audit_logs (created_at);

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
    DELETE FROM public.platform_audit_logs WHERE created_at < v_cutoff;
    GET DIAGNOSTICS v_plat = ROW_COUNT;

    DELETE FROM public.audit_logs WHERE created_at < v_cutoff;
    GET DIAGNOSTICS v_audit = ROW_COUNT;

    DELETE FROM public.master_audit_logs WHERE created_at < v_cutoff;
    GET DIAGNOSTICS v_master = ROW_COUNT;

    RETURN jsonb_build_object(
        'success', TRUE,
        'days_keep', v_days,
        'deleted_platform_audit_logs', v_plat,
        'deleted_audit_logs', v_audit,
        'deleted_master_audit_logs', v_master
    );
END;
$$;
