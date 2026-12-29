BEGIN;

-- ============================================================================
-- Migration 108: Centralized Identity Multi-Org Reconciliation & Stored Procs
-- Fixes:
--   1. Newly onboarded partners/clients/institutes appearing unlinked on Global
--      Login (/api/identity/*) by reconciling central_organizations,
--      central_organization_domains, central_identities, and
--      central_identity_memberships via PostgreSQL stored procedures.
--   2. Supporting 1 email -> N organizations seamlessly without clobbering
--      existing primary memberships or losing multi-org access.
--   3. Backfilling all existing unlinked partners, institutes, domains & users.
-- ============================================================================

-- 1. Helpful case-insensitive lookup indexes for fast on-demand reconciliation
CREATE INDEX IF NOT EXISTS idx_master_partners_owner_email_lower
    ON public.master_partners (LOWER(TRIM(owner_email)))
    WHERE deleted_at IS NULL;

CREATE INDEX IF NOT EXISTS idx_institutes_owner_email_lower
    ON public.institutes (LOWER(TRIM(owner_email)))
    WHERE deleted_at IS NULL;

CREATE INDEX IF NOT EXISTS idx_institutes_inst_email_lower
    ON public.institutes (LOWER(TRIM(institute_email)))
    WHERE deleted_at IS NULL;

CREATE INDEX IF NOT EXISTS idx_profiles_email_lower
    ON public.profiles (LOWER(TRIM(email)))
    WHERE email IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_partner_invitations_email_lower
    ON public.partner_invitations (LOWER(TRIM(email)));

CREATE INDEX IF NOT EXISTS idx_inst_admin_invitations_email_lower
    ON public.institute_admin_invitations (LOWER(TRIM(email)));

CREATE INDEX IF NOT EXISTS idx_master_users_email_lower
    ON public.master_users (LOWER(TRIM(email)))
    WHERE deleted_at IS NULL;

CREATE INDEX IF NOT EXISTS idx_platform_users_email_lower
    ON public.platform_users (LOWER(TRIM(email)))
    WHERE deleted_at IS NULL;

CREATE INDEX IF NOT EXISTS idx_partner_apps_email_lower
    ON public.partner_applications (LOWER(TRIM(email)))
    WHERE deleted_at IS NULL;


-- 2. Safe multi-org membership upsert helper (never clobbers existing primaries or suspended statuses)
CREATE OR REPLACE FUNCTION public.fn_central_upsert_membership_safe(
    p_identity_id UUID,
    p_org_id UUID,
    p_external_user_id UUID DEFAULT NULL,
    p_role_code TEXT DEFAULT 'admin',
    p_portal_scope TEXT DEFAULT 'admin',
    p_app_code TEXT DEFAULT 'edushamiit_admin',
    p_department TEXT DEFAULT '',
    p_designation TEXT DEFAULT '',
    p_prefer_primary BOOLEAN DEFAULT TRUE,
    p_metadata JSONB DEFAULT '{}'::jsonb
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_membership_id UUID;
    v_has_other_primary BOOLEAN := FALSE;
    v_scope TEXT := LOWER(COALESCE(NULLIF(TRIM(p_portal_scope), ''), 'admin'));
    v_role TEXT := LOWER(COALESCE(NULLIF(TRIM(p_role_code), ''), 'admin'));
    v_app TEXT := LOWER(COALESCE(NULLIF(TRIM(p_app_code), ''), 'edushamiit_admin'));
BEGIN
    IF p_identity_id IS NULL OR p_org_id IS NULL THEN
        RETURN NULL;
    END IF;

    SELECT EXISTS (
        SELECT 1
        FROM public.central_identity_memberships m
        WHERE m.identity_id = p_identity_id
          AND LOWER(m.status) = 'active'
          AND m.is_primary = TRUE
          AND NOT (m.org_id = p_org_id AND LOWER(m.portal_scope) = v_scope)
    ) INTO v_has_other_primary;

    INSERT INTO public.central_identity_memberships (
        identity_id,
        org_id,
        external_user_id,
        role_code,
        portal_scope,
        app_code,
        department,
        designation,
        is_primary,
        status,
        metadata_json,
        updated_at
    ) VALUES (
        p_identity_id,
        p_org_id,
        p_external_user_id,
        v_role,
        v_scope,
        v_app,
        COALESCE(TRIM(p_department), ''),
        COALESCE(TRIM(p_designation), ''),
        (COALESCE(p_prefer_primary, TRUE) AND NOT v_has_other_primary),
        'active',
        COALESCE(p_metadata, '{}'::jsonb),
        NOW()
    )
    ON CONFLICT (identity_id, org_id, portal_scope) DO UPDATE SET
        external_user_id = COALESCE(EXCLUDED.external_user_id, public.central_identity_memberships.external_user_id),
        role_code = COALESCE(NULLIF(public.central_identity_memberships.role_code, ''), EXCLUDED.role_code),
        app_code = COALESCE(NULLIF(EXCLUDED.app_code, ''), public.central_identity_memberships.app_code),
        department = COALESCE(NULLIF(EXCLUDED.department, ''), public.central_identity_memberships.department),
        designation = COALESCE(NULLIF(EXCLUDED.designation, ''), public.central_identity_memberships.designation),
        metadata_json = COALESCE(public.central_identity_memberships.metadata_json, '{}'::jsonb) || COALESCE(EXCLUDED.metadata_json, '{}'::jsonb),
        updated_at = NOW()
    RETURNING id INTO v_membership_id;

    RETURN v_membership_id;
END;
$$;


-- 3. Stored procedure: Sync one organization + domains + owner identity from master_partners / institutes
CREATE OR REPLACE FUNCTION public.fn_central_sync_org_from_source(p_org_id UUID)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_hq_id UUID := '00000000-0000-0000-0000-000000000001'::uuid;
    v_mp public.master_partners%ROWTYPE;
    v_inst public.institutes%ROWTYPE;
    v_has_mp BOOLEAN := FALSE;
    v_has_inst BOOLEAN := FALSE;
    v_org_type TEXT;
    v_app_code TEXT;
    v_portal_scope TEXT;
    v_name TEXT;
    v_code TEXT;
    v_status TEXT;
    v_owner_email TEXT;
    v_owner_name TEXT;
    v_owner_phone TEXT;
    v_primary_domain TEXT := '';
    v_logo_url TEXT;
    v_dom_rec RECORD;
    v_identity_id UUID;
    v_auth_uid UUID;
    v_pw_hash TEXT;
BEGIN
    IF p_org_id IS NULL THEN
        RETURN FALSE;
    END IF;

    -- Ensure HQ root org exists
    INSERT INTO public.central_organizations (
        id, parent_org_id, org_type, app_code, name, code, status, primary_domain, owner_email, owner_name
    ) VALUES (
        v_hq_id, NULL, 'COMPANY_HQ', 'master',
        'Shami Innovation & Technologies LLP', 'SHAMIIT-HQ', 'active',
        'shamiit.com', 'owner@shamiit.com', 'Company Owner'
    )
    ON CONFLICT (id) DO NOTHING;

    SELECT * INTO v_mp FROM public.master_partners WHERE id = p_org_id AND deleted_at IS NULL LIMIT 1;
    v_has_mp := FOUND;

    SELECT * INTO v_inst FROM public.institutes WHERE id = p_org_id AND deleted_at IS NULL LIMIT 1;
    v_has_inst := FOUND;

    IF NOT v_has_mp AND NOT v_has_inst THEN
        -- Soft-delete or deactivate orphan central org if source was removed/archived
        UPDATE public.central_organizations
        SET status = 'archived',
            deleted_at = COALESCE(deleted_at, NOW()),
            updated_at = NOW()
        WHERE id = p_org_id
          AND id <> v_hq_id
          AND deleted_at IS NULL;

        UPDATE public.central_organization_domains
        SET is_active = FALSE, updated_at = NOW()
        WHERE org_id = p_org_id AND is_active = TRUE;

        RETURN FALSE;
    END IF;

    v_status := LOWER(COALESCE(
        NULLIF(TRIM(v_mp.status), ''),
        NULLIF(TRIM(v_inst.subscription_status), ''),
        'active'
    ));

    IF v_status IN ('archived', 'deleted', 'terminated', 'cancelled') THEN
        UPDATE public.central_organizations
        SET status = v_status,
            deleted_at = COALESCE(deleted_at, NOW()),
            updated_at = NOW()
        WHERE id = p_org_id AND id <> v_hq_id;

        UPDATE public.central_organization_domains
        SET is_active = FALSE, updated_at = NOW()
        WHERE org_id = p_org_id AND is_active = TRUE;

        RETURN FALSE;
    END IF;

    IF p_org_id = v_hq_id THEN
        v_org_type := 'COMPANY_HQ';
        v_app_code := 'master';
        v_portal_scope := 'master';
    ELSIF v_has_mp THEN
        v_org_type := 'PARTNER';
        v_app_code := 'edushamiit_partners';
        v_portal_scope := 'partner';
    ELSE
        v_org_type := 'INSTITUTE';
        v_app_code := 'edushamiit_admin';
        v_portal_scope := 'admin';
    END IF;

    v_name := COALESCE(
        NULLIF(TRIM(v_mp.company_name), ''),
        NULLIF(TRIM(v_inst.name), ''),
        'SHAMIIT Organization'
    );
    v_code := COALESCE(
        NULLIF(TRIM(v_mp.partner_code), ''),
        NULLIF(TRIM(v_inst.institute_code), ''),
        UPPER(SUBSTRING(REPLACE(p_org_id::text, '-', '') FROM 1 FOR 8))
    );
    v_owner_email := LOWER(TRIM(COALESCE(
        NULLIF(TRIM(v_mp.owner_email), ''),
        NULLIF(TRIM(v_inst.owner_email), ''),
        NULLIF(TRIM(v_inst.institute_email), ''),
        ''
    )));
    v_owner_name := COALESCE(
        NULLIF(TRIM(v_mp.owner_name), ''),
        NULLIF(TRIM(v_inst.owner_name), ''),
        v_name
    );
    v_owner_phone := COALESCE(
        NULLIF(TRIM(v_mp.owner_phone), ''),
        NULLIF(TRIM(v_inst.phone), ''),
        ''
    );
    v_logo_url := COALESCE(
        NULLIF(TRIM(v_inst.logo_url), ''),
        NULLIF(TRIM(v_mp.branding_json->>'logo_url'), '')
    );

    -- Pick primary domain across partner_domains -> institute_domains -> master_partners -> institutes
    SELECT LOWER(TRIM(pd.domain)) INTO v_primary_domain
    FROM public.partner_domains pd
    WHERE pd.partner_id = p_org_id AND pd.is_active = TRUE
    ORDER BY pd.is_primary DESC, pd.verified_at DESC NULLS LAST, pd.created_at ASC
    LIMIT 1;

    IF COALESCE(v_primary_domain, '') = '' THEN
        SELECT LOWER(TRIM(id2.domain)) INTO v_primary_domain
        FROM public.institute_domains id2
        WHERE id2.institute_id = p_org_id AND id2.is_active = TRUE
        ORDER BY id2.is_primary DESC, id2.verified_at DESC NULLS LAST, id2.created_at ASC
        LIMIT 1;
    END IF;

    IF COALESCE(v_primary_domain, '') = '' THEN
        v_primary_domain := LOWER(TRIM(COALESCE(
            NULLIF(TRIM(v_mp.primary_domain), ''),
            NULLIF(TRIM(v_inst.custom_domain), ''),
            ''
        )));
    END IF;

    -- Clean up legacy .saas.shamiit.com suffix if any persisted
    IF v_primary_domain LIKE '%.saas.shamiit.com' THEN
        v_primary_domain := regexp_replace(v_primary_domain, '\.saas\.shamiit\.com$', '.shamiit.com');
    END IF;

    IF v_org_type <> 'COMPANY_HQ' AND v_primary_domain IN ('shamiit.com', 'www.shamiit.com', 'master.shamiit.com', 'api.shamiit.com', 'eduapi.shamiit.com', 'localhost', '127.0.0.1') THEN
        v_primary_domain := '';
    END IF;

    INSERT INTO public.central_organizations (
        id,
        parent_org_id,
        root_partner_id,
        external_org_id,
        org_type,
        app_code,
        name,
        code,
        status,
        primary_domain,
        logo_url,
        owner_email,
        owner_name,
        deleted_at,
        updated_at
    ) VALUES (
        p_org_id,
        CASE WHEN p_org_id = v_hq_id THEN NULL ELSE v_hq_id END,
        CASE WHEN v_org_type = 'PARTNER' THEN p_org_id ELSE NULL END,
        p_org_id,
        v_org_type,
        v_app_code,
        v_name,
        v_code,
        v_status,
        COALESCE(v_primary_domain, ''),
        v_logo_url,
        v_owner_email,
        v_owner_name,
        NULL,
        NOW()
    )
    ON CONFLICT (id) DO UPDATE SET
        org_type = EXCLUDED.org_type,
        app_code = COALESCE(NULLIF(EXCLUDED.app_code, ''), public.central_organizations.app_code),
        name = COALESCE(NULLIF(EXCLUDED.name, ''), public.central_organizations.name),
        code = COALESCE(NULLIF(EXCLUDED.code, ''), public.central_organizations.code),
        status = EXCLUDED.status,
        primary_domain = COALESCE(NULLIF(EXCLUDED.primary_domain, ''), public.central_organizations.primary_domain),
        logo_url = COALESCE(EXCLUDED.logo_url, public.central_organizations.logo_url),
        owner_email = COALESCE(NULLIF(EXCLUDED.owner_email, ''), public.central_organizations.owner_email),
        owner_name = COALESCE(NULLIF(EXCLUDED.owner_name, ''), public.central_organizations.owner_name),
        deleted_at = NULL,
        updated_at = NOW();

    -- Sync partner_domains into central_organization_domains
    FOR v_dom_rec IN
        SELECT DISTINCT ON (LOWER(TRIM(domain)))
               LOWER(TRIM(domain)) AS domain,
               portal_type,
               is_primary,
               is_active,
               enforce_https,
               dns_status,
               tls_status
        FROM (
            SELECT pd.domain, 'partner'::text AS portal_type, pd.is_primary, pd.is_active, pd.enforce_https, pd.dns_status, pd.tls_status
            FROM public.partner_domains pd
            WHERE pd.partner_id = p_org_id
            UNION ALL
            SELECT id3.domain, COALESCE(NULLIF(id3.portal_type, ''), v_portal_scope) AS portal_type, id3.is_primary, id3.is_active, id3.enforce_https, id3.dns_status, id3.tls_status
            FROM public.institute_domains id3
            WHERE id3.institute_id = p_org_id
        ) sub
        WHERE NULLIF(TRIM(domain), '') IS NOT NULL
          AND TRIM(domain) LIKE '%.%'
        ORDER BY LOWER(TRIM(domain)), is_primary DESC
    LOOP
        CONTINUE WHEN v_org_type <> 'COMPANY_HQ' AND v_dom_rec.domain IN ('shamiit.com', 'www.shamiit.com', 'master.shamiit.com', 'api.shamiit.com', 'eduapi.shamiit.com', 'localhost', '127.0.0.1');
        INSERT INTO public.central_organization_domains (
            org_id, domain, portal_type, app_code, is_primary, is_active, enforce_https, dns_status, tls_status, updated_at
        ) VALUES (
            p_org_id,
            v_dom_rec.domain,
            v_dom_rec.portal_type,
            v_app_code,
            COALESCE(v_dom_rec.is_primary, TRUE),
            COALESCE(v_dom_rec.is_active, TRUE),
            COALESCE(v_dom_rec.enforce_https, TRUE),
            COALESCE(NULLIF(v_dom_rec.dns_status, ''), 'pending'),
            COALESCE(NULLIF(v_dom_rec.tls_status, ''), 'pending'),
            NOW()
        )
        ON CONFLICT (domain) DO UPDATE SET
            portal_type = EXCLUDED.portal_type,
            app_code = EXCLUDED.app_code,
            is_primary = EXCLUDED.is_primary,
            is_active = EXCLUDED.is_active,
            enforce_https = EXCLUDED.enforce_https,
            dns_status = EXCLUDED.dns_status,
            tls_status = EXCLUDED.tls_status,
            updated_at = NOW()
        WHERE public.central_organization_domains.org_id = EXCLUDED.org_id;
    END LOOP;

    -- Also ensure v_primary_domain is present in central_organization_domains if no table entry covered it
    IF COALESCE(v_primary_domain, '') <> '' AND v_primary_domain LIKE '%.%' THEN
        INSERT INTO public.central_organization_domains (
            org_id, domain, portal_type, app_code, is_primary, is_active, enforce_https, updated_at
        ) VALUES (
            p_org_id, v_primary_domain, v_portal_scope, v_app_code, TRUE, TRUE, TRUE, NOW()
        )
        ON CONFLICT (domain) DO UPDATE SET
            is_primary = TRUE,
            is_active = TRUE,
            updated_at = NOW()
        WHERE public.central_organization_domains.org_id = EXCLUDED.org_id;
    END IF;

    -- Link owner identity if valid email and org is not suspended/inactive
    IF v_owner_email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'
       AND v_status NOT IN ('suspended', 'inactive') THEN
        SELECT au.id, au.encrypted_password
        INTO v_auth_uid, v_pw_hash
        FROM auth.users au
        WHERE LOWER(TRIM(au.email)) = v_owner_email
        LIMIT 1;

        IF v_pw_hash IS NULL THEN
            SELECT mu.password_hash
            INTO v_pw_hash
            FROM public.master_users mu
            WHERE LOWER(TRIM(mu.email)) = v_owner_email AND mu.deleted_at IS NULL
            LIMIT 1;
        END IF;

        SELECT id INTO v_identity_id
        FROM public.central_identities
        WHERE LOWER(email) = v_owner_email AND deleted_at IS NULL
        LIMIT 1;

        IF v_identity_id IS NULL THEN
            INSERT INTO public.central_identities (
                auth_user_id, email, phone, full_name, password_hash, source_stack, status
            ) VALUES (
                v_auth_uid, v_owner_email, v_owner_phone, v_owner_name, v_pw_hash, v_app_code, 'active'
            )
            RETURNING id INTO v_identity_id;
        ELSE
            UPDATE public.central_identities
            SET auth_user_id = COALESCE(auth_user_id, v_auth_uid),
                password_hash = COALESCE(password_hash, v_pw_hash),
                full_name = COALESCE(NULLIF(full_name, ''), v_owner_name),
                phone = COALESCE(NULLIF(phone, ''), v_owner_phone),
                updated_at = NOW()
            WHERE id = v_identity_id;
        END IF;

        PERFORM public.fn_central_upsert_membership_safe(
            v_identity_id,
            p_org_id,
            v_identity_id,
            CASE WHEN v_org_type = 'COMPANY_HQ' THEN 'company_owner'
                 WHEN v_org_type = 'PARTNER' THEN 'platform_owner'
                 ELSE 'admin' END,
            v_portal_scope,
            v_app_code,
            CASE WHEN v_org_type = 'PARTNER' THEN 'B2B Partner'
                 WHEN v_org_type = 'INSTITUTE' THEN 'Administration'
                 ELSE 'Executive' END,
            CASE WHEN v_org_type = 'PARTNER' THEN 'Partner Owner'
                 WHEN v_org_type = 'INSTITUTE' THEN 'Principal / Admin'
                 ELSE 'Company Owner' END,
            TRUE,
            jsonb_build_object('synced_from', 'fn_central_sync_org_from_source')
        );
    END IF;

    RETURN TRUE;
END;
$$;


-- 4. Stored procedure: On-demand reconciliation for ANY email across ALL org sources (1 email -> N orgs)
CREATE OR REPLACE FUNCTION public.fn_central_reconcile_identity_for_email(p_email TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_email TEXT := LOWER(TRIM(COALESCE(p_email, '')));
    v_hq_id UUID := '00000000-0000-0000-0000-000000000001'::uuid;
    v_identity_id UUID;
    v_auth_uid UUID;
    v_pw_hash TEXT;
    v_best_name TEXT := '';
    v_best_phone TEXT := '';
    v_ident_status TEXT := 'active';
    v_link RECORD;
    v_linked_count INT := 0;
    v_is_partner_tagged BOOLEAN := FALSE;
    v_pu RECORD;
    v_mu RECORD;
BEGIN
    IF v_email = '' OR v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' THEN
        RETURN jsonb_build_object('success', FALSE, 'linked_orgs', 0);
    END IF;

    -- Pull auth_user_id & fallback credentials from auth.users and master_users
    SELECT au.id, au.encrypted_password
    INTO v_auth_uid, v_pw_hash
    FROM auth.users au
    WHERE LOWER(TRIM(au.email)) = v_email
    LIMIT 1;

    SELECT mu.id, mu.password_hash, mu.full_name, mu.phone, mu.status, mu.is_company_owner,
           mu.department, mu.designation, COALESCE(LOWER(r.code), '') AS role_code
    INTO v_mu
    FROM public.master_users mu
    LEFT JOIN public.master_roles r ON r.id = mu.role_id
    WHERE LOWER(TRIM(mu.email)) = v_email
      AND mu.deleted_at IS NULL
    LIMIT 1;

    IF v_mu.id IS NOT NULL THEN
        IF v_pw_hash IS NULL THEN
            v_pw_hash := v_mu.password_hash;
        END IF;
        v_best_name := COALESCE(NULLIF(TRIM(v_mu.full_name), ''), v_best_name);
        v_best_phone := COALESCE(NULLIF(TRIM(v_mu.phone), ''), v_best_phone);
    END IF;

    -- Resolve best display name & phone across source tables
    IF v_best_name = '' THEN
        SELECT COALESCE(NULLIF(TRIM(full_name), ''), ''), COALESCE(NULLIF(TRIM(phone), ''), '')
        INTO v_best_name, v_best_phone
        FROM (
            SELECT pu.full_name, pu.phone, 1 AS prio FROM public.platform_users pu WHERE LOWER(TRIM(pu.email)) = v_email AND pu.deleted_at IS NULL
            UNION ALL
            SELECT mp.owner_name, mp.owner_phone, 2 AS prio FROM public.master_partners mp WHERE LOWER(TRIM(mp.owner_email)) = v_email AND mp.deleted_at IS NULL
            UNION ALL
            SELECT i.owner_name, i.phone, 3 AS prio FROM public.institutes i WHERE (LOWER(TRIM(i.owner_email)) = v_email OR LOWER(TRIM(i.institute_email)) = v_email) AND i.deleted_at IS NULL
            UNION ALL
            SELECT pr.full_name, pr.phone, 4 AS prio FROM public.profiles pr WHERE LOWER(TRIM(pr.email)) = v_email
            UNION ALL
            SELECT pi.full_name, pi.phone, 5 AS prio FROM public.partner_invitations pi WHERE LOWER(TRIM(pi.email)) = v_email
            UNION ALL
            SELECT iai.full_name, iai.phone, 6 AS prio FROM public.institute_admin_invitations iai WHERE LOWER(TRIM(iai.email)) = v_email
        ) c
        ORDER BY prio ASC
        LIMIT 1;
    END IF;

    SELECT id, status INTO v_identity_id, v_ident_status
    FROM public.central_identities
    WHERE LOWER(email) = v_email AND deleted_at IS NULL
    LIMIT 1;

    -- Check if email belongs to ANY active source organization before creating central_identities row
    FOR v_link IN
        WITH all_links AS (
            -- 1. Active HQ staff / owners in master_users (excluding legacy partner-tagged rows)
            SELECT
                v_hq_id AS org_id,
                mu.id AS ext_uid,
                CASE WHEN mu.is_company_owner THEN 'company_owner'
                     WHEN NULLIF(LOWER(TRIM(r.code)), '') IS NOT NULL THEN LOWER(TRIM(r.code))
                     ELSE 'staff' END AS role_code,
                'master'::text AS portal_scope,
                'master'::text AS app_code,
                COALESCE(mu.department, 'Executive') AS department,
                COALESCE(mu.designation, 'Company Staff') AS designation,
                TRUE AS prefer_primary,
                1 AS source_prio
            FROM public.master_users mu
            LEFT JOIN public.master_roles r ON r.id = mu.role_id
            WHERE LOWER(TRIM(mu.email)) = v_email
              AND mu.deleted_at IS NULL
              AND LOWER(COALESCE(mu.status, 'active')) = 'active'
              AND NOT (
                  NOT mu.is_company_owner
                  AND (
                      LOWER(TRIM(COALESCE(mu.department, ''))) = 'b2b partner'
                      OR LOWER(TRIM(COALESCE(mu.designation, ''))) IN ('partner owner', 'partner admin', 'partner staff')
                  )
              )

            UNION ALL

            -- 2. Active HQ platform_users
            SELECT
                v_hq_id AS org_id,
                pu.id AS ext_uid,
                CASE WHEN pu.is_platform_owner THEN 'company_owner'
                     ELSE COALESCE((
                         SELECT LOWER(pr.code)
                         FROM public.platform_user_roles pur
                         JOIN public.platform_roles pr ON pr.id = pur.role_id
                         WHERE pur.platform_user_id = pu.id AND COALESCE(pur.is_active, TRUE) = TRUE
                         LIMIT 1
                     ), 'platform_staff') END AS role_code,
                'master'::text AS portal_scope,
                'master'::text AS app_code,
                COALESCE(pu.department, 'Platform Operations') AS department,
                COALESCE(pu.designation, 'Platform Staff') AS designation,
                TRUE AS prefer_primary,
                2 AS source_prio
            FROM public.platform_users pu
            WHERE LOWER(TRIM(pu.email)) = v_email
              AND pu.deleted_at IS NULL
              AND LOWER(COALESCE(pu.status, 'active')) = 'active'
              AND (pu.is_platform_owner = TRUE OR pu.all_institutes_scope = TRUE)
              AND NOT (
                  NOT pu.is_platform_owner
                  AND (
                      LOWER(TRIM(COALESCE(pu.department, ''))) = 'b2b partner'
                      OR LOWER(TRIM(COALESCE(pu.designation, ''))) IN ('partner owner', 'partner admin', 'partner staff')
                  )
              )

            UNION ALL

            -- 3. platform_users scoped to specific organizations
            SELECT
                s.institute_id AS org_id,
                pu.id AS ext_uid,
                COALESCE((
                    SELECT LOWER(pr.code)
                    FROM public.platform_user_roles pur
                    JOIN public.platform_roles pr ON pr.id = pur.role_id
                    WHERE pur.platform_user_id = pu.id AND COALESCE(pur.is_active, TRUE) = TRUE
                    LIMIT 1
                ), 'partner_admin') AS role_code,
                CASE WHEN EXISTS (SELECT 1 FROM public.master_partners mp WHERE mp.id = s.institute_id AND mp.deleted_at IS NULL)
                     THEN 'partner' ELSE 'admin' END AS portal_scope,
                CASE WHEN EXISTS (SELECT 1 FROM public.master_partners mp WHERE mp.id = s.institute_id AND mp.deleted_at IS NULL)
                     THEN 'edushamiit_partners' ELSE 'edushamiit_admin' END AS app_code,
                COALESCE(pu.department, '') AS department,
                COALESCE(pu.designation, '') AS designation,
                FALSE AS prefer_primary,
                3 AS source_prio
            FROM public.platform_user_institute_scopes s
            JOIN public.platform_users pu ON pu.id = s.platform_user_id AND pu.deleted_at IS NULL
            JOIN public.institutes i ON i.id = s.institute_id AND i.deleted_at IS NULL
            WHERE LOWER(TRIM(pu.email)) = v_email
              AND LOWER(COALESCE(pu.status, 'active')) = 'active'
              AND LOWER(COALESCE(i.subscription_status, 'active')) NOT IN ('suspended', 'archived', 'deleted', 'terminated', 'cancelled', 'inactive')

            UNION ALL

            -- 4. Master Partners (owner_email)
            SELECT
                mp.id AS org_id,
                NULL::uuid AS ext_uid,
                'platform_owner'::text AS role_code,
                'partner'::text AS portal_scope,
                'edushamiit_partners'::text AS app_code,
                'B2B Partner'::text AS department,
                'Partner Owner'::text AS designation,
                FALSE AS prefer_primary,
                4 AS source_prio
            FROM public.master_partners mp
            WHERE LOWER(TRIM(mp.owner_email)) = v_email
              AND mp.deleted_at IS NULL
              AND LOWER(COALESCE(mp.status, 'active')) NOT IN ('suspended', 'archived', 'deleted', 'terminated', 'cancelled', 'inactive')

            UNION ALL

            -- 5. Institutes (owner_email or institute_email)
            SELECT
                i.id AS org_id,
                NULL::uuid AS ext_uid,
                CASE WHEN EXISTS (SELECT 1 FROM public.master_partners mp WHERE mp.id = i.id AND mp.deleted_at IS NULL)
                     THEN 'platform_owner' ELSE 'admin' END AS role_code,
                CASE WHEN i.id = v_hq_id THEN 'master'
                     WHEN EXISTS (SELECT 1 FROM public.master_partners mp WHERE mp.id = i.id AND mp.deleted_at IS NULL) THEN 'partner'
                     ELSE 'admin' END AS portal_scope,
                CASE WHEN i.id = v_hq_id THEN 'master'
                     WHEN EXISTS (SELECT 1 FROM public.master_partners mp WHERE mp.id = i.id AND mp.deleted_at IS NULL) THEN 'edushamiit_partners'
                     ELSE 'edushamiit_admin' END AS app_code,
                CASE WHEN EXISTS (SELECT 1 FROM public.master_partners mp WHERE mp.id = i.id AND mp.deleted_at IS NULL)
                     THEN 'B2B Partner' ELSE 'Administration' END AS department,
                CASE WHEN EXISTS (SELECT 1 FROM public.master_partners mp WHERE mp.id = i.id AND mp.deleted_at IS NULL)
                     THEN 'Partner Owner' ELSE 'Principal / Admin' END AS designation,
                FALSE AS prefer_primary,
                5 AS source_prio
            FROM public.institutes i
            WHERE (LOWER(TRIM(COALESCE(i.owner_email, ''))) = v_email OR LOWER(TRIM(COALESCE(i.institute_email, ''))) = v_email)
              AND i.deleted_at IS NULL
              AND LOWER(COALESCE(i.subscription_status, 'active')) NOT IN ('suspended', 'archived', 'deleted', 'terminated', 'cancelled', 'inactive')

            UNION ALL

            -- 6. Institute / Partner / HQ profiles
            SELECT
                pr.institute_id AS org_id,
                pr.id AS ext_uid,
                COALESCE(NULLIF(LOWER(TRIM(pr.role)), ''), 'admin') AS role_code,
                CASE WHEN pr.institute_id = v_hq_id THEN 'master'
                     WHEN EXISTS (SELECT 1 FROM public.master_partners mp WHERE mp.id = pr.institute_id AND mp.deleted_at IS NULL) THEN 'partner'
                     ELSE 'admin' END AS portal_scope,
                CASE WHEN pr.institute_id = v_hq_id THEN 'master'
                     WHEN EXISTS (SELECT 1 FROM public.master_partners mp WHERE mp.id = pr.institute_id AND mp.deleted_at IS NULL) THEN 'edushamiit_partners'
                     ELSE 'edushamiit_admin' END AS app_code,
                COALESCE(pr.department, '') AS department,
                COALESCE(pr.designation, '') AS designation,
                FALSE AS prefer_primary,
                6 AS source_prio
            FROM public.profiles pr
            JOIN public.institutes i ON i.id = pr.institute_id AND i.deleted_at IS NULL
            WHERE LOWER(TRIM(COALESCE(pr.email, ''))) = v_email
              AND LOWER(COALESCE(pr.status, 'active')) IN ('active', 'trial', 'invited', 'pending', 'pending_activation')
              AND LOWER(COALESCE(i.subscription_status, 'active')) NOT IN ('suspended', 'archived', 'deleted', 'terminated', 'cancelled', 'inactive')

            UNION ALL

            -- 7. Partner Invitations (linked org before/during activation)
            SELECT
                pi.partner_id AS org_id,
                NULL::uuid AS ext_uid,
                'partner_owner'::text AS role_code,
                'partner'::text AS portal_scope,
                'edushamiit_partners'::text AS app_code,
                'B2B Partner'::text AS department,
                'Partner Owner'::text AS designation,
                FALSE AS prefer_primary,
                7 AS source_prio
            FROM public.partner_invitations pi
            JOIN public.master_partners mp ON mp.id = pi.partner_id AND mp.deleted_at IS NULL
            WHERE LOWER(TRIM(pi.email)) = v_email
              AND LOWER(COALESCE(mp.status, 'active')) NOT IN ('suspended', 'archived', 'deleted', 'terminated', 'cancelled', 'inactive')

            UNION ALL

            -- 8. Institute Admin Invitations
            SELECT
                iai.institute_id AS org_id,
                NULL::uuid AS ext_uid,
                COALESCE(NULLIF(LOWER(TRIM(iai.role_name)), ''), 'admin') AS role_code,
                CASE WHEN EXISTS (SELECT 1 FROM public.master_partners mp WHERE mp.id = iai.institute_id AND mp.deleted_at IS NULL)
                     THEN 'partner' ELSE 'admin' END AS portal_scope,
                CASE WHEN EXISTS (SELECT 1 FROM public.master_partners mp WHERE mp.id = iai.institute_id AND mp.deleted_at IS NULL)
                     THEN 'edushamiit_partners' ELSE 'edushamiit_admin' END AS app_code,
                ''::text AS department,
                ''::text AS designation,
                FALSE AS prefer_primary,
                8 AS source_prio
            FROM public.institute_admin_invitations iai
            JOIN public.institutes i ON i.id = iai.institute_id AND i.deleted_at IS NULL
            WHERE LOWER(TRIM(iai.email)) = v_email
              AND LOWER(COALESCE(iai.status, 'pending')) NOT IN ('revoked', 'cancelled')
              AND LOWER(COALESCE(i.subscription_status, 'active')) NOT IN ('suspended', 'archived', 'deleted', 'terminated', 'cancelled', 'inactive')

            UNION ALL

            -- 9. Activated Partner Applications linked to a partner_id
            SELECT
                pa.partner_id AS org_id,
                NULL::uuid AS ext_uid,
                'platform_owner'::text AS role_code,
                'partner'::text AS portal_scope,
                'edushamiit_partners'::text AS app_code,
                'B2B Partner'::text AS department,
                'Partner Owner'::text AS designation,
                FALSE AS prefer_primary,
                9 AS source_prio
            FROM public.partner_applications pa
            JOIN public.master_partners mp ON mp.id = pa.partner_id AND mp.deleted_at IS NULL
            WHERE LOWER(TRIM(COALESCE(pa.email, ''))) = v_email
              AND pa.deleted_at IS NULL
              AND LOWER(COALESCE(mp.status, 'active')) NOT IN ('suspended', 'archived', 'deleted', 'terminated', 'cancelled', 'inactive')
        )
        SELECT DISTINCT ON (org_id, portal_scope)
               org_id, ext_uid, role_code, portal_scope, app_code, department, designation, prefer_primary, source_prio
        FROM all_links
        WHERE org_id IS NOT NULL
        ORDER BY org_id, portal_scope, source_prio ASC
    LOOP
        IF v_identity_id IS NULL THEN
            INSERT INTO public.central_identities (
                auth_user_id, email, phone, full_name, password_hash, source_stack, status
            ) VALUES (
                v_auth_uid,
                v_email,
                COALESCE(v_best_phone, ''),
                COALESCE(NULLIF(v_best_name, ''), split_part(v_email, '@', 1)),
                v_pw_hash,
                COALESCE(v_link.app_code, 'master'),
                'active'
            )
            RETURNING id INTO v_identity_id;
        ELSIF v_linked_count = 0 THEN
            UPDATE public.central_identities
            SET auth_user_id = COALESCE(auth_user_id, v_auth_uid),
                password_hash = COALESCE(password_hash, v_pw_hash),
                full_name = COALESCE(NULLIF(full_name, ''), COALESCE(NULLIF(v_best_name, ''), full_name)),
                phone = COALESCE(NULLIF(phone, ''), COALESCE(v_best_phone, '')),
                updated_at = NOW()
            WHERE id = v_identity_id;
        END IF;

        -- Make sure central_organizations & central_organization_domains exist for this org
        PERFORM public.fn_central_sync_org_from_source(v_link.org_id);

        -- Ensure membership exists (preserves multi-org without clobbering sibling orgs)
        PERFORM public.fn_central_upsert_membership_safe(
            v_identity_id,
            v_link.org_id,
            COALESCE(v_link.ext_uid, v_identity_id),
            v_link.role_code,
            v_link.portal_scope,
            v_link.app_code,
            v_link.department,
            v_link.designation,
            (v_link.prefer_primary OR v_link.org_id = v_hq_id),
            jsonb_build_object('reconciled', TRUE)
        );
        v_linked_count := v_linked_count + 1;
    END LOOP;

    RETURN jsonb_build_object(
        'success', v_identity_id IS NOT NULL,
        'email', v_email,
        'identity_id', v_identity_id,
        'linked_orgs', v_linked_count
    );
END;
$$;


-- 5. Bulk backfill SP for existing unlinked organizations & multi-org user emails
CREATE OR REPLACE FUNCTION public.fn_central_backfill_all_orgs_and_identities()
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_org_id UUID;
    v_email TEXT;
    v_orgs INT := 0;
    v_users INT := 0;
BEGIN
    FOR v_org_id IN
        SELECT id FROM public.master_partners WHERE deleted_at IS NULL
        UNION
        SELECT id FROM public.institutes WHERE deleted_at IS NULL
    LOOP
        IF public.fn_central_sync_org_from_source(v_org_id) THEN
            v_orgs := v_orgs + 1;
        END IF;
    END LOOP;

    FOR v_email IN
        SELECT DISTINCT LOWER(TRIM(e)) AS email
        FROM (
            SELECT email AS e FROM public.master_users WHERE deleted_at IS NULL
            UNION ALL
            SELECT email AS e FROM public.platform_users WHERE deleted_at IS NULL
            UNION ALL
            SELECT owner_email AS e FROM public.master_partners WHERE deleted_at IS NULL
            UNION ALL
            SELECT owner_email AS e FROM public.institutes WHERE deleted_at IS NULL
            UNION ALL
            SELECT institute_email AS e FROM public.institutes WHERE deleted_at IS NULL
            UNION ALL
            SELECT email AS e FROM public.profiles WHERE email IS NOT NULL
            UNION ALL
            SELECT email AS e FROM public.partner_invitations
            UNION ALL
            SELECT email AS e FROM public.institute_admin_invitations
            UNION ALL
            SELECT email AS e FROM public.partner_applications WHERE deleted_at IS NULL AND partner_id IS NOT NULL
        ) all_emails
        WHERE NULLIF(TRIM(e), '') IS NOT NULL
          AND TRIM(e) ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'
          AND LOWER(TRIM(e)) NOT LIKE 'org+%@shamiit.com'
    LOOP
        PERFORM public.fn_central_reconcile_identity_for_email(v_email);
        v_users := v_users + 1;
    END LOOP;

    RETURN jsonb_build_object('success', TRUE, 'orgs_synced', v_orgs, 'emails_reconciled', v_users);
END;
$$;


-- 6. Safe lightweight triggers so new partners/domains/profiles automatically stay linked
CREATE OR REPLACE FUNCTION public.fn_trg_central_sync_from_org()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
BEGIN
    PERFORM public.fn_central_sync_org_from_source(NEW.id);
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_master_partner_central_sync ON public.master_partners;
CREATE TRIGGER trg_master_partner_central_sync
    AFTER INSERT OR UPDATE OF company_name, owner_email, owner_name, primary_domain, status, deleted_at
    ON public.master_partners
    FOR EACH ROW
    EXECUTE FUNCTION public.fn_trg_central_sync_from_org();

CREATE OR REPLACE FUNCTION public.fn_trg_central_sync_from_domain()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_oid UUID;
BEGIN
    IF TG_TABLE_NAME = 'partner_domains' THEN
        v_oid := NEW.partner_id;
    ELSE
        v_oid := NEW.institute_id;
    END IF;
    IF v_oid IS NOT NULL THEN
        PERFORM public.fn_central_sync_org_from_source(v_oid);
    END IF;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_partner_domains_central_sync ON public.partner_domains;
CREATE TRIGGER trg_partner_domains_central_sync
    AFTER INSERT OR UPDATE OF domain, is_primary, is_active, dns_status, tls_status
    ON public.partner_domains
    FOR EACH ROW
    EXECUTE FUNCTION public.fn_trg_central_sync_from_domain();

DROP TRIGGER IF EXISTS trg_institute_domains_central_sync ON public.institute_domains;
CREATE TRIGGER trg_institute_domains_central_sync
    AFTER INSERT OR UPDATE OF domain, portal_type, is_primary, is_active, dns_status, tls_status
    ON public.institute_domains
    FOR EACH ROW
    EXECUTE FUNCTION public.fn_trg_central_sync_from_domain();

CREATE OR REPLACE FUNCTION public.fn_trg_central_sync_from_profile()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_email TEXT := LOWER(TRIM(COALESCE(NEW.email, '')));
BEGIN
    IF v_email <> '' AND v_email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' THEN
        PERFORM public.fn_central_reconcile_identity_for_email(v_email);
    END IF;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_profiles_central_sync ON public.profiles;
CREATE TRIGGER trg_profiles_central_sync
    AFTER INSERT OR UPDATE OF email, role, institute_id, status
    ON public.profiles
    FOR EACH ROW
    EXECUTE FUNCTION public.fn_trg_central_sync_from_profile();


-- 7. Permissions lockdown
REVOKE ALL ON FUNCTION public.fn_central_upsert_membership_safe(UUID, UUID, UUID, TEXT, TEXT, TEXT, TEXT, TEXT, BOOLEAN, JSONB) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_central_sync_org_from_source(UUID) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_central_reconcile_identity_for_email(TEXT) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_central_backfill_all_orgs_and_identities() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_trg_central_sync_from_org() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_trg_central_sync_from_domain() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_trg_central_sync_from_profile() FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION public.fn_central_upsert_membership_safe(UUID, UUID, UUID, TEXT, TEXT, TEXT, TEXT, TEXT, BOOLEAN, JSONB) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_central_sync_org_from_source(UUID) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_central_reconcile_identity_for_email(TEXT) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_central_backfill_all_orgs_and_identities() TO postgres, service_role;

-- 8. Run idempotent backfill immediately for all existing organizations & users
SELECT public.fn_central_backfill_all_orgs_and_identities();

COMMIT;
