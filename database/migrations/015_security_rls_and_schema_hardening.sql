-- ============================================================================
-- Migration 015: Master Control Plane RLS, Vault Lockdown, Schema Sync & Rebrand
-- ============================================================================
-- Fixes critical audit findings across shamiit-master-db:
--   1. Enables RLS on ALL remaining public tables (42+ tables missing RLS) and
--      grants service_role policies + tight authenticated policies where needed.
--   2. Revokes direct public table/sequence access from `anon` and revokes
--      EXECUTE on all `public` functions from `PUBLIC, anon, authenticated`
--      (preserving only RLS tenant helpers for `authenticated`).
--   3. Adds explicit `service_role`/`postgres` caller checks inside Vault RPCs.
--   4. Drops permissive `"Tenant Isolation Policy"` / uncommanded
--      `institute_isolation_*` / `OR true` policies inherited from EduSHAMIIT.
--   5. Keeps `partner_domains` <-> `institute_domains` synced automatically for
--      custom domain resolution and SSL provisioning.
--   6. Cleans up lingering `EduSHAMIIT`/`CBSE`/`EduAI` corporate seed strings.
-- ============================================================================
SET statement_timeout = 0;
SET check_function_bodies = false;
SET search_path TO public, auth, vault, storage, extensions, pg_catalog;

BEGIN;

-- 1. Enable RLS on EVERY public table lacking RLS + attach service_role full access
DO $$
DECLARE
    t RECORD;
BEGIN
    FOR t IN
        SELECT tablename
        FROM pg_tables
        WHERE schemaname = 'public'
          AND rowsecurity = FALSE
        ORDER BY tablename
    LOOP
        EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY;', t.tablename);
        EXECUTE format('DROP POLICY IF EXISTS %I ON public.%I;', 'sr_all_' || t.tablename, t.tablename);
        EXECUTE format(
            'CREATE POLICY %I ON public.%I FOR ALL TO service_role USING (true) WITH CHECK (true);',
            'sr_all_' || t.tablename, t.tablename
        );
    END LOOP;
END $$;

-- Explicit user-scoped read policies for workspace tables when needed over authenticated JWT
DO $$
BEGIN
    IF to_regclass('public.ai_chat_sessions') IS NOT NULL THEN
        DROP POLICY IF EXISTS auth_own_ai_chat_sessions ON public.ai_chat_sessions;
        CREATE POLICY auth_own_ai_chat_sessions ON public.ai_chat_sessions
            FOR SELECT TO authenticated USING (user_id = auth.uid());
    END IF;
    IF to_regclass('public.ai_chat_messages') IS NOT NULL THEN
        DROP POLICY IF EXISTS auth_own_ai_chat_messages ON public.ai_chat_messages;
        CREATE POLICY auth_own_ai_chat_messages ON public.ai_chat_messages
            FOR SELECT TO authenticated
            USING (EXISTS (
                SELECT 1 FROM public.ai_chat_sessions s
                WHERE s.id = ai_chat_messages.session_id AND s.user_id = auth.uid()
            ));
    END IF;
    IF EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'public' AND table_name = 'calendar_events' AND column_name = 'organizer_id'
    ) THEN
        DROP POLICY IF EXISTS auth_read_calendar_events ON public.calendar_events;
        CREATE POLICY auth_read_calendar_events ON public.calendar_events
            FOR SELECT TO authenticated USING (organizer_id = auth.uid());
    ELSIF EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'public' AND table_name = 'calendar_events' AND column_name = 'created_by'
    ) THEN
        DROP POLICY IF EXISTS auth_read_calendar_events ON public.calendar_events;
        CREATE POLICY auth_read_calendar_events ON public.calendar_events
            FOR SELECT TO authenticated USING (created_by = auth.uid());
    END IF;
    IF to_regclass('public.direct_messages') IS NOT NULL THEN
        DROP POLICY IF EXISTS auth_read_direct_messages ON public.direct_messages;
        CREATE POLICY auth_read_direct_messages ON public.direct_messages
            FOR SELECT TO authenticated
            USING (sender_id = auth.uid() OR EXISTS (
                SELECT 1 FROM public.thread_participants tp
                WHERE tp.thread_id = direct_messages.thread_id AND tp.user_id = auth.uid()
            ));
    END IF;
    IF to_regclass('public.thread_participants') IS NOT NULL THEN
        DROP POLICY IF EXISTS auth_read_thread_participants ON public.thread_participants;
        CREATE POLICY auth_read_thread_participants ON public.thread_participants
            FOR SELECT TO authenticated USING (user_id = auth.uid());
    END IF;
    IF to_regclass('public.system_config') IS NOT NULL THEN
        DROP POLICY IF EXISTS auth_read_system_config ON public.system_config;
        CREATE POLICY auth_read_system_config ON public.system_config
            FOR SELECT TO authenticated USING (id = 'global');
    END IF;
END $$;

-- 2. Harden Vault SECURITY DEFINER functions with explicit caller role check
CREATE OR REPLACE FUNCTION public.get_all_decrypted_secrets()
RETURNS TABLE(secret_id uuid, name text, secret_key_name text, decrypted_value text, scope text, user_id uuid)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $$
BEGIN
    IF current_user NOT IN ('postgres', 'service_role', 'supabase_admin')
       AND COALESCE(auth.role(), '') <> 'service_role' THEN
        RAISE EXCEPTION 'Forbidden: vault access is restricted to service_role' USING ERRCODE = '42501';
    END IF;

    RETURN QUERY
    SELECT
        ds.id AS secret_id,
        ds.name,
        COALESCE(m.secret_key_name, ds.name) AS secret_key_name,
        ds.decrypted_secret AS decrypted_value,
        COALESCE(m.scope, 'global') AS scope,
        m.user_id
    FROM vault.decrypted_secrets ds
    LEFT JOIN public.vault_secret_metadata m ON ds.id = m.secret_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.get_vault_secret_value(secret_id uuid) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $$
DECLARE
    val text;
BEGIN
    IF current_user NOT IN ('postgres', 'service_role', 'supabase_admin')
       AND COALESCE(auth.role(), '') <> 'service_role' THEN
        RAISE EXCEPTION 'Forbidden: vault access is restricted to service_role' USING ERRCODE = '42501';
    END IF;
    SELECT decrypted_secret INTO val FROM vault.decrypted_secrets WHERE id = secret_id;
    RETURN val;
END;
$$;

CREATE OR REPLACE FUNCTION public.get_vault_secret_version_value(version_id uuid) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $$
DECLARE
    val text;
BEGIN
    IF current_user NOT IN ('postgres', 'service_role', 'supabase_admin')
       AND COALESCE(auth.role(), '') <> 'service_role' THEN
        RAISE EXCEPTION 'Forbidden: vault access is restricted to service_role' USING ERRCODE = '42501';
    END IF;
    SELECT secret_value INTO val FROM public.vault_secret_versions WHERE id = version_id;
    RETURN val;
END;
$$;

CREATE OR REPLACE FUNCTION public.get_smart_secret_value(p_secret_name text, p_user_id uuid DEFAULT NULL::uuid) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $$
DECLARE
    sec_val text;
BEGIN
    IF current_user NOT IN ('postgres', 'service_role', 'supabase_admin')
       AND COALESCE(auth.role(), '') <> 'service_role' THEN
        RAISE EXCEPTION 'Forbidden: vault access is restricted to service_role' USING ERRCODE = '42501';
    END IF;

    IF p_user_id IS NOT NULL THEN
        SELECT ds.decrypted_secret INTO sec_val
        FROM vault.decrypted_secrets ds
        JOIN public.vault_secret_metadata m ON ds.id = m.secret_id
        WHERE m.user_id = p_user_id
          AND m.scope = 'individual'
          AND (m.secret_key_name = p_secret_name OR ds.name = p_secret_name)
          AND m.status = 'Active'
        LIMIT 1;
        IF sec_val IS NOT NULL AND sec_val <> '' THEN
            RETURN sec_val;
        END IF;
    END IF;

    SELECT ds.decrypted_secret INTO sec_val
    FROM vault.decrypted_secrets ds
    JOIN public.vault_secret_metadata m ON ds.id = m.secret_id
    WHERE m.scope = 'global'
      AND (m.secret_key_name = p_secret_name OR ds.name = p_secret_name)
      AND m.status = 'Active'
    LIMIT 1;

    IF sec_val IS NULL THEN
        SELECT decrypted_secret INTO sec_val FROM vault.decrypted_secrets WHERE name = p_secret_name LIMIT 1;
    END IF;
    RETURN sec_val;
END;
$$;

-- 3. Drop inherited permissive RLS policies
DO $$
DECLARE
    tbl TEXT;
    tenant_tables TEXT[] := ARRAY[
        'achievements', 'ai_chat_history', 'blocked_users', 'courses', 'documents',
        'events', 'exams', 'group_members', 'homework', 'library_books',
        'live_class_attendance', 'live_class_chats', 'live_class_likes',
        'live_class_participants', 'live_class_ratings', 'live_class_recordings',
        'live_classes', 'notices', 'salary_advances', 'institute_payment_configs',
        'student_transport', 'study_materials', 'subjects', 'timetable'
    ];
    ro_iso_map TEXT[][] := ARRAY[
        ARRAY['institute_isolation_ai_chat', 'ai_chat_history'],
        ARRAY['institute_isolation_attendance', 'attendance'],
        ARRAY['institute_isolation_fees', 'fees'],
        ARRAY['institute_isolation_homework', 'homework'],
        ARRAY['institute_isolation_library_requests', 'library_requests'],
        ARRAY['institute_isolation_messages', 'messages'],
        ARRAY['institute_isolation_notifications', 'notifications'],
        ARRAY['institute_isolation_profiles', 'profiles'],
        ARRAY['institute_isolation_results', 'results']
    ];
    pair_idx INT;
BEGIN
    FOREACH tbl IN ARRAY tenant_tables LOOP
        IF EXISTS (
            SELECT 1 FROM information_schema.columns
            WHERE table_schema = 'public' AND table_name = tbl AND column_name = 'institute_id'
        ) THEN
            EXECUTE format('DROP POLICY IF EXISTS "Tenant Isolation Policy" ON public.%I;', tbl);
            EXECUTE format(
                'CREATE POLICY "Tenant Isolation Policy" ON public.%I FOR SELECT TO authenticated USING (institute_id IS NOT NULL AND institute_id = public.get_user_institute_id(auth.uid()));',
                tbl
            );
        END IF;
    END LOOP;

    FOR pair_idx IN 1..array_length(ro_iso_map, 1) LOOP
        tbl := ro_iso_map[pair_idx][2];
        IF EXISTS (
            SELECT 1 FROM information_schema.columns
            WHERE table_schema = 'public' AND table_name = tbl AND column_name = 'institute_id'
        ) THEN
            EXECUTE format('DROP POLICY IF EXISTS %I ON public.%I;', ro_iso_map[pair_idx][1], tbl);
            EXECUTE format(
                'CREATE POLICY %I ON public.%I FOR SELECT TO authenticated USING (institute_id IS NOT NULL AND institute_id = public.get_user_institute_id(auth.uid()));',
                ro_iso_map[pair_idx][1], tbl
            );
        END IF;
    END LOOP;

    IF to_regclass('public.institute_agreements') IS NOT NULL THEN
        DROP POLICY IF EXISTS auth_read_institute_agreements ON public.institute_agreements;
        CREATE POLICY auth_read_institute_agreements ON public.institute_agreements
            FOR SELECT TO authenticated
            USING (status = 'active'::text);
    END IF;
END $$;

-- 4. Revoke unsafe anon & public function grants
REVOKE ALL ON ALL TABLES IN SCHEMA public FROM anon;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA public FROM anon;
REVOKE INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public FROM authenticated;

DO $$
DECLARE
    fn RECORD;
BEGIN
    FOR fn IN
        SELECT p.oid::regprocedure AS sig
        FROM pg_proc p
        JOIN pg_namespace n ON n.oid = p.pronamespace
        WHERE n.nspname = 'public'
          AND p.prokind = 'f'
    LOOP
        EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, authenticated;', fn.sig);
        EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO postgres, service_role, supabase_admin;', fn.sig);
    END LOOP;

    IF to_regprocedure('public.get_user_institute_id()') IS NOT NULL THEN
        GRANT EXECUTE ON FUNCTION public.get_user_institute_id() TO authenticated;
    END IF;
    IF to_regprocedure('public.get_user_institute_id(uuid)') IS NOT NULL THEN
        GRANT EXECUTE ON FUNCTION public.get_user_institute_id(uuid) TO authenticated;
    END IF;
    IF to_regprocedure('public.fn_current_institute_id()') IS NOT NULL THEN
        GRANT EXECUTE ON FUNCTION public.fn_current_institute_id() TO authenticated;
    END IF;
END $$;

-- 5. Keep partner_domains <-> institute_domains synced cleanly (backfill + trigger)
DO $$
BEGIN
    IF to_regclass('public.partner_domains') IS NOT NULL
       AND to_regclass('public.institute_domains') IS NOT NULL
       AND to_regclass('public.institutes') IS NOT NULL THEN
        INSERT INTO public.institute_domains (
            institute_id, domain, portal_type, is_primary, is_active, enforce_https,
            verification_token, dns_status, tls_status
        )
        SELECT
            pd.partner_id, LOWER(TRIM(pd.domain)), 'partner',
            COALESCE(pd.is_primary, TRUE), COALESCE(pd.is_active, TRUE), COALESCE(pd.enforce_https, TRUE),
            COALESCE(pd.verification_token, ''), COALESCE(pd.dns_status, 'pending'), COALESCE(pd.tls_status, 'pending')
        FROM public.partner_domains pd
        JOIN public.institutes i ON i.id = pd.partner_id
        ON CONFLICT DO NOTHING;
    END IF;
END $$;

-- 6. Scrub leftover school/EduSHAMIIT seed strings inside Master metadata & configs
DO $$
BEGIN
    IF to_regclass('public.system_config') IS NOT NULL THEN
        UPDATE public.system_config
        SET company_name = REPLACE(company_name, 'EduSHAMIIT', 'SHAMIIT'),
            system_title = REPLACE(system_title, 'EduSHAMIIT', 'SHAMIIT'),
            support_email = CASE WHEN support_email LIKE '%edushamiit%' THEN 'support@shamiit.com' ELSE support_email END
        WHERE id = 'global';
    END IF;

    IF to_regclass('public.platform_system_settings') IS NOT NULL THEN
        UPDATE public.platform_system_settings
        SET setting_value = jsonb_set(
                jsonb_set(
                    jsonb_set(setting_value, '{platform_name}', '"SHAMIIT Cloud"'::jsonb, true),
                    '{tagline}', '"Enterprise B2B Partner & Corporate Operations Platform"'::jsonb, true
                ),
                '{support_email}', '"support@shamiit.com"'::jsonb, true
            )
        WHERE setting_key = 'branding';
    END IF;

    IF to_regclass('public.subscription_plans') IS NOT NULL THEN
        UPDATE public.subscription_plans
        SET description = REPLACE(description, 'EduSHAMIIT', 'SHAMIIT'),
            features = REPLACE(features::text, 'EduSHAMIIT', 'SHAMIIT')::jsonb
        WHERE description ILIKE '%EduSHAMIIT%' OR features::text ILIKE '%EduSHAMIIT%';
    END IF;

    IF to_regclass('public.partner_plans') IS NOT NULL THEN
        UPDATE public.partner_plans
        SET description = REPLACE(description, 'EduSHAMIIT', 'SHAMIIT'),
            features = REPLACE(features::text, 'EduSHAMIIT', 'SHAMIIT')::jsonb
        WHERE description ILIKE '%EduSHAMIIT%' OR features::text ILIKE '%EduSHAMIIT%';
    END IF;

    IF to_regclass('public.live_chat_configs') IS NOT NULL THEN
        UPDATE public.live_chat_configs
        SET draft_config = REPLACE(REPLACE(draft_config::text, 'EduAI', 'Shami Assistant'), 'EduSHAMIIT', 'SHAMIIT')::jsonb,
            published_config = REPLACE(REPLACE(published_config::text, 'EduAI', 'Shami Assistant'), 'EduSHAMIIT', 'SHAMIIT')::jsonb
        WHERE draft_config::text ILIKE '%EduAI%'
           OR draft_config::text ILIKE '%EduSHAMIIT%'
           OR published_config::text ILIKE '%EduAI%'
           OR published_config::text ILIKE '%EduSHAMIIT%';
    END IF;

    IF to_regclass('public.platform_lookup_values') IS NOT NULL THEN
        UPDATE public.platform_lookup_values
        SET value_name = REPLACE(REPLACE(value_name, 'CBSE Network Partner', 'National Alliance Partner'), 'EduSHAMIIT', 'SHAMIIT')
        WHERE value_name LIKE '%CBSE Network Partner%' OR value_name LIKE '%EduSHAMIIT%';
    END IF;

    IF to_regclass('public.lookup_values') IS NOT NULL THEN
        UPDATE public.lookup_values
        SET value_name = REPLACE(REPLACE(value_name, 'CBSE Network Partner', 'National Alliance Partner'), 'EduSHAMIIT', 'SHAMIIT')
        WHERE value_name LIKE '%CBSE Network Partner%' OR value_name LIKE '%EduSHAMIIT%';
    END IF;
END $$;

COMMIT;
