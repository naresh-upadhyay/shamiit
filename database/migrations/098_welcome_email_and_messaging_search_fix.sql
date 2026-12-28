-- =============================================================================
-- Migration 097: Master Welcome Email Context + Sync Company Users &
-- Complete Messaging User Search SPs (Master + Platform + Institute)
-- =============================================================================

BEGIN;

-- -----------------------------------------------------------------------------
-- 1. Dynamic Organization Context for Welcome Emails (SHAMIIT / Partner / Platform)
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_master_welcome_email_context(
    p_scope TEXT DEFAULT 'master',
    p_partner_id UUID DEFAULT NULL,
    p_request_host TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
AS $fn$
DECLARE
    v_scope TEXT := LOWER(COALESCE(NULLIF(BTRIM(p_scope), ''), 'master'));
    v_partner RECORD;
    v_dom_domain TEXT := NULL;
    v_enforce_https BOOLEAN := TRUE;
    v_org_name TEXT := 'SHAMIIT Cloud';
    v_org_code TEXT := 'SHAMIIT';
    v_logo_url TEXT := '';
    v_brand_color TEXT := '#4F46E5';
    v_support_email TEXT := 'support@shamiit.com';
    v_support_phone TEXT := '';
    v_tagline TEXT := 'Master Control Plane • Enterprise Cloud ERP';
    v_host TEXT := '';
    v_scheme TEXT := 'https';
    v_base_url TEXT := '';
    v_login_path TEXT := '/login';
    v_reset_path TEXT := '/reset-password';
BEGIN
    IF p_partner_id IS NOT NULL THEN
        SELECT id, partner_code, company_name, owner_email, owner_phone, primary_domain, branding_json
        INTO v_partner
        FROM public.master_partners
        WHERE id = p_partner_id AND deleted_at IS NULL
        LIMIT 1;

        SELECT domain, COALESCE(enforce_https, TRUE)
        INTO v_dom_domain, v_enforce_https
        FROM public.partner_domains
        WHERE partner_id = p_partner_id
          AND is_active = TRUE
        ORDER BY is_primary DESC, verified_at DESC NULLS LAST, created_at ASC
        LIMIT 1;

        IF v_partner.id IS NOT NULL THEN
            v_org_name := COALESCE(NULLIF(BTRIM(v_partner.company_name), ''), 'SHAMIIT Partner');
            v_org_code := COALESCE(NULLIF(BTRIM(v_partner.partner_code), ''), '');
            v_support_email := COALESCE(NULLIF(BTRIM(v_partner.owner_email), ''), 'support@shamiit.com');
            v_support_phone := COALESCE(NULLIF(BTRIM(v_partner.owner_phone), ''), '');
            v_logo_url := COALESCE(NULLIF(BTRIM(v_partner.branding_json ->> 'logo_url'), ''), '');
            v_brand_color := COALESCE(NULLIF(BTRIM(v_partner.branding_json ->> 'primary_color'), ''), '#4F46E5');
            v_tagline := COALESCE(NULLIF(BTRIM(v_partner.branding_json ->> 'tagline'), ''), 'SaaS Partner Control Plane');
            v_host := COALESCE(
                NULLIF(BTRIM(v_dom_domain), ''),
                NULLIF(BTRIM(v_partner.primary_domain), ''),
                NULLIF(BTRIM(p_request_host), ''),
                'shamiit.com'
            );
        END IF;
    ELSE
        v_host := COALESCE(NULLIF(BTRIM(p_request_host), ''), 'shamiit.com');
        IF v_scope = 'platform' THEN
            v_tagline := 'Platform Operations Control Plane';
            v_login_path := '/platform/login';
            v_reset_path := '/platform/reset-password';
        ELSE
            v_tagline := 'Master Control Plane • Company Owner Portal';
            v_login_path := '/login';
            v_reset_path := '/reset-password';
        END IF;
    END IF;

    IF v_enforce_https IS FALSE OR v_host LIKE 'localhost%' OR v_host LIKE '127.0.0.1%' THEN
        v_scheme := 'http';
    END IF;

    IF v_host ~* '^https?://' THEN
        v_base_url := REGEXP_REPLACE(v_host, '/+$', '');
    ELSE
        v_base_url := v_scheme || '://' || REGEXP_REPLACE(v_host, '/+$', '');
    END IF;

    RETURN jsonb_build_object(
        'org_type', v_scope,
        'org_name', v_org_name,
        'org_code', v_org_code,
        'logo_url', v_logo_url,
        'brand_color', v_brand_color,
        'support_email', v_support_email,
        'support_phone', v_support_phone,
        'tagline', v_tagline,
        'portal_base_url', v_base_url,
        'login_url', v_base_url || v_login_path,
        'reset_password_url', v_base_url || v_reset_path
    );
END;
$fn$;

-- -----------------------------------------------------------------------------
-- 2. Sync Master Company Users into Platform Messaging Directory Safely
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_master_sync_company_user_to_platform(
    p_master_user_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $fn$
DECLARE
    v_mu RECORD;
    v_pu_id UUID;
BEGIN
    SELECT id, COALESCE(auth_user_id, id) AS target_id, email, full_name, phone, department, designation, status, COALESCE(is_company_owner, FALSE) AS is_owner
    INTO v_mu
    FROM public.master_users
    WHERE id = p_master_user_id AND deleted_at IS NULL
    LIMIT 1;

    IF v_mu.id IS NULL THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Master user not found');
    END IF;

    SELECT id INTO v_pu_id
    FROM public.platform_users
    WHERE LOWER(email) = LOWER(v_mu.email) AND deleted_at IS NULL
    LIMIT 1;

    IF v_pu_id IS NULL THEN
        v_pu_id := v_mu.target_id;
        INSERT INTO public.platform_users (
            id, email, full_name, phone, department, designation, status, is_platform_owner, all_institutes_scope
        ) VALUES (
            v_pu_id, LOWER(BTRIM(v_mu.email)), v_mu.full_name, v_mu.phone, v_mu.department, v_mu.designation, COALESCE(NULLIF(v_mu.status, ''), 'active'), v_mu.is_owner, TRUE
        )
        ON CONFLICT (id) DO UPDATE SET
            full_name = EXCLUDED.full_name,
            phone = COALESCE(EXCLUDED.phone, public.platform_users.phone),
            department = COALESCE(EXCLUDED.department, public.platform_users.department),
            designation = COALESCE(EXCLUDED.designation, public.platform_users.designation),
            updated_at = NOW();
    END IF;

    RETURN jsonb_build_object('success', TRUE, 'platform_user_id', v_pu_id::text);
END;
$fn$;

-- -----------------------------------------------------------------------------
-- 3. Upgrade Messaging User Search SP (Platform Users + Master Company Users)
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_platform_compat_msg_users_search(
    p_query TEXT DEFAULT '',
    p_exclude_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
AS $fn$
DECLARE
    v_items JSONB;
    v_q TEXT := NULLIF(BTRIM(COALESCE(p_query, '')), '');
BEGIN
    WITH unified AS (
        SELECT DISTINCT ON (LOWER(BTRIM(email)))
            id,
            full_name,
            email,
            phone,
            avatar_url,
            department,
            designation,
            role,
            status
        FROM (
            SELECT
                u.id,
                u.full_name,
                LOWER(BTRIM(u.email)) AS email,
                COALESCE(u.phone, '') AS phone,
                u.avatar_url,
                COALESCE(NULLIF(BTRIM(u.department), ''), 'Platform Operations') AS department,
                COALESCE(NULLIF(BTRIM(u.designation), ''), 'Platform Staff') AS designation,
                COALESCE(
                    (
                        SELECT r.display_name
                        FROM public.platform_user_roles pur
                        JOIN public.platform_roles r ON r.id = pur.role_id AND r.is_active = TRUE
                        WHERE pur.platform_user_id = u.id AND pur.is_active = TRUE
                        ORDER BY r.hierarchy_level ASC
                        LIMIT 1
                    ),
                    NULLIF(BTRIM(u.designation), ''),
                    CASE WHEN u.is_platform_owner THEN 'Platform Owner' ELSE 'Platform Staff' END
                ) AS role,
                COALESCE(u.status, 'active') AS status,
                1 AS prio
            FROM public.platform_users u
            WHERE u.deleted_at IS NULL
              AND LOWER(COALESCE(u.status, 'active')) NOT IN ('disabled', 'suspended', 'inactive', 'deleted')

            UNION ALL

            SELECT
                COALESCE(mu.auth_user_id, mu.id) AS id,
                mu.full_name,
                LOWER(BTRIM(mu.email)) AS email,
                COALESCE(mu.phone, '') AS phone,
                mu.avatar_url,
                COALESCE(NULLIF(BTRIM(mu.department), ''), 'SHAMIIT HQ') AS department,
                COALESCE(NULLIF(BTRIM(mu.designation), ''), 'Company Staff') AS designation,
                COALESCE(
                    (SELECT mr.name FROM public.master_roles mr WHERE mr.id = mu.role_id LIMIT 1),
                    NULLIF(BTRIM(mu.designation), ''),
                    CASE WHEN COALESCE(mu.is_company_owner, FALSE) THEN 'Company Owner' ELSE 'Company Staff' END
                ) AS role,
                COALESCE(mu.status, 'active') AS status,
                2 AS prio
            FROM public.master_users mu
            WHERE mu.deleted_at IS NULL
              AND LOWER(COALESCE(mu.status, 'active')) NOT IN ('disabled', 'suspended', 'inactive', 'deleted')
        ) src
        WHERE LOWER(email) NOT LIKE 'ci-e2e-%@shamiit.test'
          AND LOWER(email) NOT LIKE '%@shamiit.test'
          AND LOWER(email) NOT LIKE '%@example.%'
        ORDER BY LOWER(BTRIM(email)), prio ASC
    )
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', id,
        'user_id', id,
        'full_name', full_name,
        'email', email,
        'phone', phone,
        'avatar_url', avatar_url,
        'department', department,
        'designation', designation,
        'role', role,
        'status', status
    ) ORDER BY full_name), '[]'::jsonb)
    INTO v_items
    FROM unified
    WHERE (p_exclude_id IS NULL OR id <> p_exclude_id)
      AND NOT EXISTS (
          SELECT 1 FROM public.master_users mx
          WHERE mx.auth_user_id = p_exclude_id AND COALESCE(mx.auth_user_id, mx.id) = unified.id
      )
      AND (
          v_q IS NULL
          OR full_name ILIKE '%' || v_q || '%'
          OR email ILIKE '%' || v_q || '%'
          OR phone ILIKE '%' || v_q || '%'
          OR department ILIKE '%' || v_q || '%'
          OR designation ILIKE '%' || v_q || '%'
          OR role ILIKE '%' || v_q || '%'
      );

    RETURN v_items;
END;
$fn$;

-- Ensure message send & thread creation auto-mirror master_users participants into platform_users
CREATE OR REPLACE FUNCTION public.fn_platform_compat_msg_send(
    p_sender_id UUID,
    p_chat_id UUID,
    p_content TEXT,
    p_msg_type TEXT DEFAULT 'text'::text
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $fn$
DECLARE
    v_tid UUID := p_chat_id;
    v_mid UUID := gen_random_uuid();
    v_sender_id UUID := p_sender_id;
    v_target_id UUID := p_chat_id;
    v_mu RECORD;
    v_existing_pu_id UUID;
BEGIN
    IF NOT EXISTS (SELECT 1 FROM public.platform_users WHERE id = v_sender_id) THEN
        SELECT id, email, full_name, phone, department, designation, COALESCE(is_company_owner, FALSE) AS is_owner
        INTO v_mu FROM public.master_users
        WHERE (id = v_sender_id OR auth_user_id = v_sender_id) AND deleted_at IS NULL LIMIT 1;
        IF v_mu.id IS NOT NULL THEN
            SELECT id INTO v_existing_pu_id FROM public.platform_users WHERE LOWER(email) = LOWER(BTRIM(v_mu.email)) AND deleted_at IS NULL LIMIT 1;
            IF v_existing_pu_id IS NOT NULL THEN
                v_sender_id := v_existing_pu_id;
            ELSE
                INSERT INTO public.platform_users (id, email, full_name, phone, department, designation, status, is_platform_owner, all_institutes_scope)
                VALUES (v_sender_id, LOWER(BTRIM(v_mu.email)), v_mu.full_name, v_mu.phone, v_mu.department, v_mu.designation, 'active', v_mu.is_owner, TRUE)
                ON CONFLICT (id) DO NOTHING;
            END IF;
        END IF;
    END IF;

    IF NOT EXISTS (SELECT 1 FROM public.platform_message_threads WHERE id = p_chat_id) THEN
        IF NOT EXISTS (SELECT 1 FROM public.platform_users WHERE id = v_target_id) THEN
            SELECT id, email, full_name, phone, department, designation, COALESCE(is_company_owner, FALSE) AS is_owner
            INTO v_mu FROM public.master_users
            WHERE (id = v_target_id OR auth_user_id = v_target_id) AND deleted_at IS NULL LIMIT 1;
            IF v_mu.id IS NOT NULL THEN
                SELECT id INTO v_existing_pu_id FROM public.platform_users WHERE LOWER(email) = LOWER(BTRIM(v_mu.email)) AND deleted_at IS NULL LIMIT 1;
                IF v_existing_pu_id IS NOT NULL THEN
                    v_target_id := v_existing_pu_id;
                ELSE
                    INSERT INTO public.platform_users (id, email, full_name, phone, department, designation, status, is_platform_owner, all_institutes_scope)
                    VALUES (v_target_id, LOWER(BTRIM(v_mu.email)), v_mu.full_name, v_mu.phone, v_mu.department, v_mu.designation, 'active', v_mu.is_owner, TRUE)
                    ON CONFLICT (id) DO NOTHING;
                END IF;
            END IF;
        END IF;

        IF EXISTS (SELECT 1 FROM public.platform_users WHERE id = v_target_id) THEN
            SELECT t.id INTO v_tid
            FROM public.platform_message_threads t
            WHERE t.is_group = FALSE
              AND EXISTS (SELECT 1 FROM public.platform_message_participants mp1 WHERE mp1.thread_id = t.id AND mp1.platform_user_id = v_sender_id)
              AND EXISTS (SELECT 1 FROM public.platform_message_participants mp2 WHERE mp2.thread_id = t.id AND mp2.platform_user_id = v_target_id)
            LIMIT 1;
            IF v_tid IS NULL THEN
                v_tid := gen_random_uuid();
                INSERT INTO public.platform_message_threads (id, is_group, created_by) VALUES (v_tid, FALSE, v_sender_id);
                INSERT INTO public.platform_message_participants (thread_id, platform_user_id) VALUES (v_tid, v_sender_id), (v_tid, v_target_id) ON CONFLICT DO NOTHING;
            END IF;
        ELSE
            RETURN jsonb_build_object('success', FALSE, 'error', 'Chat thread or target user not found');
        END IF;
    END IF;

    INSERT INTO public.platform_messages (id, thread_id, sender_id, content, message_type)
    VALUES (v_mid, v_tid, v_sender_id, p_content, COALESCE(NULLIF(p_msg_type, ''), 'text'));

    UPDATE public.platform_message_threads SET last_message_at = NOW() WHERE id = v_tid;
    RETURN jsonb_build_object('success', TRUE, 'id', v_mid, 'thread_id', v_tid);
END;
$fn$;

CREATE OR REPLACE FUNCTION public.fn_platform_create_message_thread(
    p_creator_id UUID,
    p_participant_ids UUID[],
    p_title TEXT DEFAULT NULL,
    p_initial_message TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $fn$
DECLARE
    v_tid UUID := gen_random_uuid();
    v_uid UUID;
    v_mu RECORD;
BEGIN
    IF NOT EXISTS (SELECT 1 FROM public.platform_users WHERE id = p_creator_id) THEN
        SELECT id, email, full_name, phone, department, designation, COALESCE(is_company_owner, FALSE) AS is_owner
        INTO v_mu FROM public.master_users
        WHERE (id = p_creator_id OR auth_user_id = p_creator_id) AND deleted_at IS NULL LIMIT 1;
        IF v_mu.id IS NOT NULL THEN
            INSERT INTO public.platform_users (id, email, full_name, phone, department, designation, status, is_platform_owner, all_institutes_scope)
            VALUES (p_creator_id, LOWER(BTRIM(v_mu.email)), v_mu.full_name, v_mu.phone, v_mu.department, v_mu.designation, 'active', v_mu.is_owner, TRUE)
            ON CONFLICT (id) DO NOTHING;
        END IF;
    END IF;

    INSERT INTO public.platform_message_threads (id, title, is_group, created_by)
    VALUES (v_tid, p_title, COALESCE(array_length(p_participant_ids, 1), 0) > 1, p_creator_id);

    INSERT INTO public.platform_message_participants (thread_id, platform_user_id)
    VALUES (v_tid, p_creator_id) ON CONFLICT DO NOTHING;

    IF p_participant_ids IS NOT NULL THEN
        FOREACH v_uid IN ARRAY p_participant_ids LOOP
            IF NOT EXISTS (SELECT 1 FROM public.platform_users WHERE id = v_uid) THEN
                SELECT id, email, full_name, phone, department, designation, COALESCE(is_company_owner, FALSE) AS is_owner
                INTO v_mu FROM public.master_users
                WHERE (id = v_uid OR auth_user_id = v_uid) AND deleted_at IS NULL LIMIT 1;
                IF v_mu.id IS NOT NULL THEN
                    INSERT INTO public.platform_users (id, email, full_name, phone, department, designation, status, is_platform_owner, all_institutes_scope)
                    VALUES (v_uid, LOWER(BTRIM(v_mu.email)), v_mu.full_name, v_mu.phone, v_mu.department, v_mu.designation, 'active', v_mu.is_owner, TRUE)
                    ON CONFLICT (id) DO NOTHING;
                END IF;
            END IF;
            INSERT INTO public.platform_message_participants (thread_id, platform_user_id)
            VALUES (v_tid, v_uid) ON CONFLICT DO NOTHING;
        END LOOP;
    END IF;

    IF NULLIF(TRIM(p_initial_message), '') IS NOT NULL THEN
        INSERT INTO public.platform_messages (thread_id, sender_id, content)
        VALUES (v_tid, p_creator_id, TRIM(p_initial_message));
    END IF;

    RETURN jsonb_build_object('success', TRUE, 'thread_id', v_tid);
END;
$fn$;

-- -----------------------------------------------------------------------------
-- 4. Institute Directory Search SP for Master Backend /api/users/search
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_institute_search_users(
    p_institute_id UUID,
    p_exclude_id UUID DEFAULT NULL,
    p_query TEXT DEFAULT '',
    p_limit INT DEFAULT 250
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
AS $fn$
DECLARE
    v_items JSONB;
    v_q TEXT := NULLIF(BTRIM(COALESCE(p_query, '')), '');
    v_lim INT := LEAST(GREATEST(COALESCE(p_limit, 250), 1), 500);
BEGIN
    SELECT COALESCE(jsonb_agg(sub ORDER BY sub.full_name), '[]'::jsonb)
    INTO v_items
    FROM (
        SELECT
            p.id::TEXT AS id,
            p.user_id,
            p.full_name,
            p.avatar_url,
            p.role,
            p.class,
            p.department,
            p.phone,
            p.email,
            COALESCE(p.status, 'Active') AS status
        FROM public.profiles p
        WHERE p.institute_id = p_institute_id
          AND (p_exclude_id IS NULL OR p.id <> p_exclude_id)
          AND LOWER(COALESCE(p.status, 'active')) NOT IN ('inactive', 'disabled', 'suspended', 'deleted')
          AND NOT EXISTS (
              SELECT 1 FROM public.blocked_users b
              WHERE (b.blocker_id = p_exclude_id AND b.blocked_id = p.id)
                 OR (b.blocker_id = p.id AND b.blocked_id = p_exclude_id)
          )
          AND (
              v_q IS NULL
              OR p.full_name ILIKE '%' || v_q || '%'
              OR COALESCE(p.email, '') ILIKE '%' || v_q || '%'
              OR COALESCE(p.user_id, '') ILIKE '%' || v_q || '%'
              OR COALESCE(p.role, '') ILIKE '%' || v_q || '%'
              OR COALESCE(p.department, '') ILIKE '%' || v_q || '%'
              OR COALESCE(p.class, '') ILIKE '%' || v_q || '%'
              OR COALESCE(p.phone, '') ILIKE '%' || v_q || '%'
          )
        ORDER BY p.full_name ASC NULLS LAST
        LIMIT v_lim
    ) sub;

    RETURN v_items;
END;
$fn$;

COMMIT;
