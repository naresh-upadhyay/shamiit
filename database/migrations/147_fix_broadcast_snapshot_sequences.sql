-- =============================================================================
-- Migration 144: Attach missing auto-increment sequences on broadcast analytics
-- and health snapshot tables in Master baseline schema.
-- =============================================================================

DO $$
DECLARE
    v_tbl text;
    v_seq text;
    v_max bigint;
BEGIN
    FOREACH v_tbl IN ARRAY ARRAY[
        'broadcast_analytics_snapshots',
        'broadcast_health_snapshots',
        'broadcast_settings',
        'broadcast_platform_accounts',
        'broadcast_destinations',
        'live_broadcasts'
    ] LOOP
        IF to_regclass('public.' || v_tbl) IS NOT NULL
           AND pg_get_serial_sequence('public.' || v_tbl, 'id') IS NULL THEN
            v_seq := 'public.' || v_tbl || '_id_seq';
            EXECUTE format('CREATE SEQUENCE IF NOT EXISTS %s;', v_seq);
            EXECUTE format('SELECT COALESCE(MAX(id), 0) FROM public.%I;', v_tbl) INTO v_max;
            EXECUTE format('SELECT setval(%L, %s, %s);', v_seq, GREATEST(v_max, 1), CASE WHEN v_max > 0 THEN 'true' ELSE 'false' END);
            EXECUTE format('ALTER TABLE public.%I ALTER COLUMN id SET DEFAULT nextval(%L);', v_tbl, v_seq);
            EXECUTE format('ALTER SEQUENCE %s OWNED BY public.%I.id;', v_seq, v_tbl);
        END IF;
    END LOOP;
END $$;
