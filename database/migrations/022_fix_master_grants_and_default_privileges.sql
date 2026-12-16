-- ============================================================================
-- Migration 022: Ensure postgres & service_role privileges on all public
-- tables, sequences, views, and functions created by supabase_admin, and set
-- ALTER DEFAULT PRIVILEGES so future CI/CD migrations never cause 500
-- InsufficientPrivilege errors on live VPS containers.
-- ============================================================================

DO $$
DECLARE
    obj record;
BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'postgres') THEN
        BEGIN
            EXECUTE 'GRANT USAGE ON SCHEMA public TO postgres';
            FOR obj IN
                SELECT c.relkind, c.relname
                FROM pg_class c
                JOIN pg_namespace n ON n.oid = c.relnamespace
                WHERE n.nspname = 'public' AND c.relkind IN ('r','p','v','m','S')
            LOOP
                BEGIN
                    IF obj.relkind = 'S' THEN
                        EXECUTE format('GRANT USAGE, SELECT, UPDATE ON SEQUENCE public.%I TO postgres', obj.relname);
                    ELSE
                        EXECUTE format('GRANT ALL PRIVILEGES ON TABLE public.%I TO postgres', obj.relname);
                    END IF;
                EXCEPTION WHEN insufficient_privilege THEN NULL;
                END;
            END LOOP;
            BEGIN
                EXECUTE 'GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA public TO postgres';
            EXCEPTION WHEN insufficient_privilege THEN NULL;
            END;
        EXCEPTION WHEN insufficient_privilege THEN NULL;
        END;
    END IF;

    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN
        BEGIN
            EXECUTE 'GRANT USAGE ON SCHEMA public TO service_role';
            FOR obj IN
                SELECT c.relkind, c.relname
                FROM pg_class c
                JOIN pg_namespace n ON n.oid = c.relnamespace
                WHERE n.nspname = 'public' AND c.relkind IN ('r','p','v','m','S')
            LOOP
                BEGIN
                    IF obj.relkind = 'S' THEN
                        EXECUTE format('GRANT USAGE, SELECT, UPDATE ON SEQUENCE public.%I TO service_role', obj.relname);
                    ELSE
                        EXECUTE format('GRANT ALL PRIVILEGES ON TABLE public.%I TO service_role', obj.relname);
                    END IF;
                EXCEPTION WHEN insufficient_privilege THEN NULL;
                END;
            END LOOP;
            BEGIN
                EXECUTE 'GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA public TO service_role';
            EXCEPTION WHEN insufficient_privilege THEN NULL;
            END;
        EXCEPTION WHEN insufficient_privilege THEN NULL;
        END;
    END IF;

    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
        BEGIN
            IF to_regclass('public.broadcast_settings_id_seq') IS NOT NULL THEN
                EXECUTE 'GRANT USAGE, SELECT ON SEQUENCE public.broadcast_settings_id_seq TO authenticated';
            END IF;
            IF to_regclass('public.seq_live_chat_ref') IS NOT NULL THEN
                EXECUTE 'GRANT USAGE, SELECT ON SEQUENCE public.seq_live_chat_ref TO authenticated';
            END IF;
        EXCEPTION WHEN insufficient_privilege THEN NULL;
        END;
    END IF;

    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'supabase_admin')
       AND pg_has_role(current_user, 'supabase_admin', 'MEMBER') THEN
        IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'postgres') THEN
            EXECUTE 'ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT ALL ON TABLES TO postgres';
            EXECUTE 'ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT ALL ON SEQUENCES TO postgres';
            EXECUTE 'ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT EXECUTE ON FUNCTIONS TO postgres';
        END IF;
        IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN
            EXECUTE 'ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT ALL ON TABLES TO service_role';
            EXECUTE 'ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT ALL ON SEQUENCES TO service_role';
            EXECUTE 'ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT EXECUTE ON FUNCTIONS TO service_role';
        END IF;
    END IF;
END $$;
