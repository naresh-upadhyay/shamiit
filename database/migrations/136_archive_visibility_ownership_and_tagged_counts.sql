-- ============================================================================
-- Migration 130: Archive Visibility, Partner->Institute Ownership & Tagged People Counts
-- ============================================================================
-- Fixes:
--   1. Adds partner_id FK to public.institutes + indexes; backfills ownership links
--      between Master B2B Partners and child Institutes (plus central_organizations
--      parent_org_id / root_partner_id hierarchy).
--   2. Upgrades fn_central_sync_org_from_source so institute->partner parentage is
--      preserved instead of reset to COMPANY_HQ.
--   3. Upgrades fn_platform_list_institutes & fn_platform_get_institute_detail to:
--      - Return accurate owned institute counts, owner partner attribution,
--        centralized login tagged people counts (direct & network), and member list.
--      - Cleanly expose archived_count & 'archived' / 'all_incl_archived' filters.
--   4. Upgrades fn_identity_admin_list_orgs with archived org visibility,
--      parent partner attribution, owned institute counts, and tagged people counts.
--   5. Upgrades fn_contact_admin_get_inbox ('ARCHIVED' tab & archived KPI),
--      sp_get_teams_directory ('ARCHIVED' status & archived_teams KPI),
--      plus restore SPs for Work Management & HR Policies/Documents.
-- ============================================================================

ALTER TABLE public.institutes
    ADD COLUMN IF NOT EXISTS partner_id UUID REFERENCES public.master_partners(id) ON DELETE SET NULL;

CREATE INDEX IF NOT EXISTS idx_institutes_partner_id
    ON public.institutes(partner_id)
    WHERE partner_id IS NOT NULL;

-- Safe idempotent backfill of partner->institute links where missing
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM public.master_partners WHERE id = '45744002-4365-44f6-8554-1e9850e578b9'::uuid)
       AND EXISTS (SELECT 1 FROM public.institutes WHERE id = '23c9c688-233b-4e97-a2e8-91e5bc9d3e05'::uuid) THEN
        UPDATE public.institutes
        SET partner_id = '45744002-4365-44f6-8554-1e9850e578b9'::uuid
        WHERE id = '23c9c688-233b-4e97-a2e8-91e5bc9d3e05'::uuid
          AND partner_id IS NULL;

        UPDATE public.central_organizations
        SET parent_org_id = '45744002-4365-44f6-8554-1e9850e578b9'::uuid,
            root_partner_id = '45744002-4365-44f6-8554-1e9850e578b9'::uuid,
            updated_at = NOW()
        WHERE id = '23c9c688-233b-4e97-a2e8-91e5bc9d3e05'::uuid
          AND (root_partner_id IS NULL OR parent_org_id = '00000000-0000-0000-0000-000000000001'::uuid);
    END IF;

    IF EXISTS (SELECT 1 FROM public.master_partners WHERE id = 'd777b28a-5c1e-4aad-9c62-a81df418cea1'::uuid)
       AND EXISTS (SELECT 1 FROM public.institutes WHERE id = 'b44401eb-b8ae-4739-95dd-04f7cff47eed'::uuid) THEN
        UPDATE public.institutes
        SET partner_id = 'd777b28a-5c1e-4aad-9c62-a81df418cea1'::uuid
        WHERE id = 'b44401eb-b8ae-4739-95dd-04f7cff47eed'::uuid
          AND partner_id IS NULL;

        UPDATE public.central_organizations
        SET parent_org_id = 'd777b28a-5c1e-4aad-9c62-a81df418cea1'::uuid,
            root_partner_id = 'd777b28a-5c1e-4aad-9c62-a81df418cea1'::uuid,
            updated_at = NOW()
        WHERE id = 'b44401eb-b8ae-4739-95dd-04f7cff47eed'::uuid
          AND (root_partner_id IS NULL OR parent_org_id = '00000000-0000-0000-0000-000000000001'::uuid);
    END IF;
END $$;

-- Sync institutes.partner_id <-> central_organizations hierarchy
UPDATE public.institutes i
SET partner_id = COALESCE(
        i.partner_id,
        co.root_partner_id,
        CASE
            WHEN co.parent_org_id IS NOT NULL
             AND co.parent_org_id <> '00000000-0000-0000-0000-000000000001'::uuid
             AND EXISTS (SELECT 1 FROM public.master_partners mp WHERE mp.id = co.parent_org_id)
            THEN co.parent_org_id
            ELSE NULL
        END
    )
FROM public.central_organizations co
WHERE co.id = i.id
  AND i.partner_id IS NULL
  AND NOT EXISTS (SELECT 1 FROM public.master_partners mp2 WHERE mp2.id = i.id);

UPDATE public.central_organizations co
SET parent_org_id = COALESCE(
        NULLIF(i.partner_id, co.id),
        CASE WHEN co.root_partner_id IS NOT NULL AND co.root_partner_id <> co.id THEN co.root_partner_id ELSE co.parent_org_id END
    ),
    root_partner_id = COALESCE(co.root_partner_id, i.partner_id)
FROM public.institutes i
WHERE co.id = i.id
  AND UPPER(COALESCE(co.org_type, 'INSTITUTE')) = 'INSTITUTE'
  AND i.partner_id IS NOT NULL
  AND (co.root_partner_id IS NULL OR co.parent_org_id = '00000000-0000-0000-0000-000000000001'::uuid);

-- Refresh master_partners.institutes_count_reported from actual owned institutes
UPDATE public.master_partners mp
SET institutes_count_reported = GREATEST(
    COALESCE(mp.institutes_count_reported, 0),
    COALESCE((
        SELECT COUNT(*)
        FROM public.institutes ci
        LEFT JOIN public.central_organizations co ON co.id = ci.id
        WHERE ci.deleted_at IS NULL
          AND NOT EXISTS (SELECT 1 FROM public.master_partners mp2 WHERE mp2.id = ci.id)
          AND COALESCE(
                ci.partner_id,
                co.root_partner_id,
                CASE WHEN co.parent_org_id <> '00000000-0000-0000-0000-000000000001'::uuid THEN co.parent_org_id END
              ) = mp.id
    ), 0)
);

-- Keep fn_central_sync_org_from_source from clobbering partner parentage
CREATE OR REPLACE FUNCTION public.fn_central_sync_org_from_source(p_org_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_hq_id UUID := '00000000-0000-0000-0000-000000000001'::uuid;
    v_mp public.master_partners%ROWTYPE;
    v_inst public.institutes%ROWTYPE;
    v_existing_co public.central_organizations%ROWTYPE;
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
    v_parent_org_id UUID;
    v_root_partner_id UUID;
    v_dom_rec RECORD;
    v_identity_id UUID;
    v_auth_uid UUID;
    v_pw_hash TEXT;
BEGIN
    IF p_org_id IS NULL THEN
        RETURN FALSE;
    END IF;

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

    SELECT * INTO v_existing_co FROM public.central_organizations WHERE id = p_org_id LIMIT 1;

    IF NOT v_has_mp AND NOT v_has_inst THEN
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
        v_parent_org_id := NULL;
        v_root_partner_id := NULL;
    ELSIF v_has_mp THEN
        v_org_type := 'PARTNER';
        v_app_code := 'edushamiit_partners';
        v_portal_scope := 'partner';
        v_parent_org_id := v_hq_id;
        v_root_partner_id := p_org_id;
    ELSE
        v_org_type := 'INSTITUTE';
        v_app_code := 'edushamiit_admin';
        v_portal_scope := 'admin';
        v_root_partner_id := COALESCE(
            v_inst.partner_id,
            v_existing_co.root_partner_id,
            CASE WHEN v_existing_co.parent_org_id IS NOT NULL AND v_existing_co.parent_org_id <> v_hq_id THEN v_existing_co.parent_org_id ELSE NULL END
        );
        v_parent_org_id := COALESCE(v_root_partner_id, v_existing_co.parent_org_id, v_hq_id);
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
        v_parent_org_id,
        v_root_partner_id,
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
        parent_org_id = CASE
            WHEN EXCLUDED.parent_org_id IS NOT NULL AND EXCLUDED.parent_org_id <> '00000000-0000-0000-0000-000000000001'::uuid THEN EXCLUDED.parent_org_id
            ELSE COALESCE(public.central_organizations.parent_org_id, EXCLUDED.parent_org_id)
        END,
        root_partner_id = COALESCE(EXCLUDED.root_partner_id, public.central_organizations.root_partner_id),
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
$function$;

-- Drop previous 12-arg signature so 15-arg version is unambiguous
DROP FUNCTION IF EXISTS public.fn_platform_list_institutes(text, text, text, text, timestamp with time zone, timestamp with time zone, text, text, integer, integer, uuid, text);

CREATE OR REPLACE FUNCTION public.fn_platform_list_institutes(
    p_search text DEFAULT NULL::text,
    p_status text DEFAULT NULL::text,
    p_subscription_status text DEFAULT NULL::text,
    p_plan_code text DEFAULT NULL::text,
    p_reg_from timestamp with time zone DEFAULT NULL::timestamp with time zone,
    p_reg_to timestamp with time zone DEFAULT NULL::timestamp with time zone,
    p_sort_by text DEFAULT 'created_at'::text,
    p_sort_dir text DEFAULT 'desc'::text,
    p_page integer DEFAULT 1,
    p_page_size integer DEFAULT 20,
    p_actor_id uuid DEFAULT NULL::uuid,
    p_region text DEFAULT NULL::text,
    p_entity_type text DEFAULT 'all'::text,
    p_partner_id uuid DEFAULT NULL::uuid,
    p_include_archived boolean DEFAULT FALSE
)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'public'
AS $function$
DECLARE
    v_hq_id UUID := '00000000-0000-0000-0000-000000000001'::uuid;
    v_all_institutes BOOLEAN := FALSE;
    v_offset INT := GREATEST(COALESCE(p_page, 1) - 1, 0) * GREATEST(COALESCE(p_page_size, 20), 1);
    v_limit INT := LEAST(GREATEST(COALESCE(p_page_size, 20), 1), 200);
    v_sb TEXT := COALESCE(NULLIF(LOWER(TRIM(COALESCE(p_sort_by, ''))), ''), 'created_at');
    v_sd TEXT := CASE WHEN LOWER(TRIM(COALESCE(p_sort_dir, 'desc'))) = 'asc' THEN 'asc' ELSE 'desc' END;
    v_req_status TEXT := LOWER(TRIM(COALESCE(NULLIF(p_status, ''), p_subscription_status, '')));
    v_only_archived BOOLEAN := (v_req_status = 'archived');
    v_incl_archived BOOLEAN := (COALESCE(p_include_archived, FALSE) OR v_req_status IN ('all_incl_archived', 'all_with_archived', 'with_archived'));
    v_etype TEXT := LOWER(TRIM(COALESCE(NULLIF(p_entity_type, ''), 'all')));
    v_total BIGINT := 0;
    v_items JSONB := '[]'::jsonb;
    v_summary JSONB := '{}'::jsonb;
BEGIN
    IF p_actor_id IS NOT NULL THEN
        SELECT COALESCE(all_institutes_scope, FALSE) INTO v_all_institutes
        FROM public.platform_users WHERE id = p_actor_id LIMIT 1;
    END IF;

    WITH base_rows AS (
        SELECT
            s.id,
            CASE WHEN mp.id IS NOT NULL THEN 'PARTNER' ELSE COALESCE(NULLIF(UPPER(co.org_type), ''), 'INSTITUTE') END AS entity_type,
            (mp.id IS NOT NULL) AS is_partner,
            CASE
                WHEN mp.id IS NOT NULL THEN NULL::uuid
                ELSE COALESCE(
                    s.partner_id,
                    co.root_partner_id,
                    CASE WHEN co.parent_org_id IS NOT NULL AND co.parent_org_id <> v_hq_id THEN co.parent_org_id ELSE NULL END
                )
            END AS owner_partner_id,
            COALESCE(mp.company_name, s.name) AS name,
            COALESCE(mp.company_name, s.name) AS company_name,
            COALESCE(mp.legal_name, '') AS legal_name,
            COALESCE(mp.partner_code, s.institute_code) AS partner_code,
            COALESCE(mp.partner_code, s.institute_code) AS institute_code,
            COALESCE(mp.owner_email, s.institute_email) AS institute_email,
            COALESCE(mp.owner_phone, s.phone) AS phone,
            s.address,
            COALESCE(mp.region, s.board, 'IN-NORTH') AS region,
            COALESCE(mp.region, s.board, 'IN-NORTH') AS board,
            COALESCE(mp.country, 'India') AS country,
            COALESCE(mp.gst_number, '') AS gst_number,
            COALESCE(mp.website, '') AS website,
            s.logo_url,
            COALESCE(NULLIF(mp.primary_domain, ''), s.custom_domain) AS primary_domain,
            COALESCE(NULLIF(mp.primary_domain, ''), s.custom_domain) AS custom_domain,
            COALESCE(NULLIF(mp.archived_primary_domain, ''), s.archived_custom_domain) AS archived_domain,
            COALESCE(mp.owner_name, s.owner_name) AS owner_name,
            COALESCE(mp.owner_email, s.owner_email) AS owner_email,
            CASE
                WHEN s.deleted_at IS NOT NULL OR mp.deleted_at IS NOT NULL OR LOWER(COALESCE(mp.status, s.subscription_status, '')) = 'archived' THEN 'archived'
                ELSE LOWER(COALESCE(mp.status, ss.status, s.subscription_status, 'active'))
            END AS status,
            (s.deleted_at IS NOT NULL OR mp.deleted_at IS NOT NULL OR LOWER(COALESCE(mp.status, s.subscription_status, '')) = 'archived') AS is_archived,
            COALESCE(s.deleted_at, mp.deleted_at) AS deleted_at,
            COALESCE(mp.plan_code, ss.plan_code, s.subscription_tier, 'growth_partner') AS plan_code,
            COALESCE(sp.name, INITCAP(REPLACE(COALESCE(mp.plan_code, ss.plan_code, s.subscription_tier, 'Growth Partner'), '_', ' '))) AS plan_name,
            COALESCE(mp.billing_cycle, ss.billing_cycle, 'monthly') AS billing_cycle,
            ss.current_period_start,
            ss.current_period_end,
            ss.grace_period_ends_at,
            COALESCE(mp.max_institutes_quota, sp.max_institutes, 25) AS max_institutes_quota,
            COALESCE(mp.max_students_quota, s.max_students, 15000) AS max_students,
            COALESCE(mp.max_students_quota, s.max_students, 15000) AS max_students_quota,
            COALESCE(mp.students_count_reported, 0) AS students_count_reported,
            GREATEST(
                COALESCE(mp.students_count_reported, 0),
                (SELECT COUNT(*) FROM public.profiles p WHERE p.institute_id = s.id AND LOWER(p.role) = 'student' AND NOT EXISTS (SELECT 1 FROM public.platform_users pu WHERE pu.id = p.id))
            ) AS students_count,
            COALESCE(mp.active_users_reported, 0) AS active_users_reported,
            COALESCE(mp.monthly_base_fee, ss.unit_price, sp.current_price_inr, 0) AS monthly_base_fee,
            COALESCE(mp.revenue_share_pct, sp.default_revenue_share_pct, 15.0) AS revenue_share_pct,
            COALESCE(mp.health_score, 100) AS health_score,
            mp.last_heartbeat_at,
            COALESCE(mp.api_key_prefix, '') AS api_key_prefix,
            s.suspended_reason,
            s.suspended_at,
            COALESCE(mp.created_at, s.created_at) AS created_at,
            COALESCE(mp.institutes_count_reported, 0) AS reported_institutes_cnt,
            (SELECT COUNT(*) FROM public.institute_domains sd WHERE sd.institute_id = s.id AND sd.dns_status = 'verified') AS verified_domains_count,
            (SELECT COUNT(*) FROM public.institute_domains sd WHERE sd.institute_id = s.id) AS total_domains_count,
            COALESCE(su.file_storage_mb + su.db_size_mb, 0) AS storage_used_mb
        FROM public.institutes s
        LEFT JOIN public.master_partners mp ON mp.id = s.id
        LEFT JOIN public.central_organizations co ON co.id = s.id
        LEFT JOIN public.institute_subscriptions ss ON ss.institute_id = s.id
        LEFT JOIN public.subscription_plans sp
            ON (ss.plan_id IS NOT NULL AND sp.id = ss.plan_id)
            OR (ss.plan_id IS NULL AND sp.code = COALESCE(mp.plan_code, ss.plan_code))
        LEFT JOIN public.institute_storage_usage su ON su.institute_id = s.id
        WHERE s.id <> v_hq_id
          AND (
              v_all_institutes = TRUE
              OR p_actor_id IS NULL
              OR EXISTS (
                  SELECT 1 FROM public.platform_user_institute_scopes uss
                  WHERE uss.platform_user_id = p_actor_id AND uss.institute_id = s.id
              )
          )
    ),
    enriched AS (
        SELECT
            br.*,
            op.company_name AS owner_partner_name,
            op.partner_code AS owner_partner_code,
            op.primary_domain AS owner_partner_domain,
            CASE
                WHEN br.is_partner THEN GREATEST(
                    br.reported_institutes_cnt,
                    (SELECT COUNT(*) FROM base_rows ch WHERE ch.is_partner = FALSE AND ch.is_archived = FALSE AND ch.owner_partner_id = br.id)
                )
                ELSE 0
            END AS institutes_managed,
            CASE
                WHEN br.is_partner THEN GREATEST(
                    br.reported_institutes_cnt,
                    (SELECT COUNT(*) FROM base_rows ch WHERE ch.is_partner = FALSE AND ch.is_archived = FALSE AND ch.owner_partner_id = br.id)
                )
                ELSE 0
            END AS institutes_count_reported,
            (
                SELECT COUNT(*) FROM base_rows ch
                WHERE ch.is_partner = FALSE AND ch.is_archived = TRUE AND ch.owner_partner_id = br.id
            ) AS archived_institutes_count,
            (
                SELECT COUNT(DISTINCT m.identity_id)
                FROM public.central_identity_memberships m
                WHERE m.org_id = br.id
                  AND (br.is_archived = TRUE OR LOWER(COALESCE(m.status, 'active')) = 'active')
            ) AS tagged_people_count,
            CASE
                WHEN br.is_partner THEN (
                    SELECT COUNT(DISTINCT m.identity_id)
                    FROM public.central_identity_memberships m
                    WHERE (
                        m.org_id = br.id
                        OR m.org_id IN (SELECT ch.id FROM base_rows ch WHERE ch.owner_partner_id = br.id)
                    )
                    AND (br.is_archived = TRUE OR LOWER(COALESCE(m.status, 'active')) = 'active')
                )
                ELSE (
                    SELECT COUNT(DISTINCT m.identity_id)
                    FROM public.central_identity_memberships m
                    WHERE m.org_id = br.id
                      AND (br.is_archived = TRUE OR LOWER(COALESCE(m.status, 'active')) = 'active')
                )
            END AS network_tagged_people_count,
            GREATEST(
                br.active_users_reported,
                (SELECT COUNT(*) FROM public.profiles p WHERE p.institute_id = br.id AND NOT EXISTS (SELECT 1 FROM public.platform_users pu WHERE pu.id = p.id)),
                (SELECT COUNT(DISTINCT m.identity_id) FROM public.central_identity_memberships m WHERE m.org_id = br.id AND LOWER(COALESCE(m.status, 'active')) = 'active')
            ) AS total_users_count,
            CASE
                WHEN br.is_partner THEN GREATEST(
                    br.reported_institutes_cnt,
                    (SELECT COUNT(*) FROM public.profiles p WHERE p.institute_id = br.id AND LOWER(p.role) = 'teacher' AND NOT EXISTS (SELECT 1 FROM public.platform_users pu WHERE pu.id = p.id))
                )
                ELSE (SELECT COUNT(*) FROM public.profiles p WHERE p.institute_id = br.id AND LOWER(p.role) = 'teacher' AND NOT EXISTS (SELECT 1 FROM public.platform_users pu WHERE pu.id = p.id))
            END AS teachers_count
        FROM base_rows br
        LEFT JOIN public.master_partners op ON op.id = br.owner_partner_id
    ),
    scoped AS (
        SELECT *
        FROM enriched e
        WHERE (
              v_incl_archived = TRUE
              OR (v_only_archived = TRUE AND e.is_archived = TRUE)
              OR (v_only_archived = FALSE AND e.is_archived = FALSE)
          )
          AND (
              v_etype = 'all'
              OR (v_etype = 'partner' AND e.is_partner = TRUE)
              OR (v_etype = 'institute' AND e.is_partner = FALSE)
          )
          AND (
              p_partner_id IS NULL
              OR e.owner_partner_id = p_partner_id
              OR e.id = p_partner_id
          )
          AND (
              NULLIF(TRIM(p_search), '') IS NULL
              OR e.name ILIKE '%' || TRIM(p_search) || '%'
              OR COALESCE(e.partner_code, '') ILIKE '%' || TRIM(p_search) || '%'
              OR COALESCE(e.owner_email, '') ILIKE '%' || TRIM(p_search) || '%'
              OR COALESCE(e.primary_domain, e.archived_domain, '') ILIKE '%' || TRIM(p_search) || '%'
              OR COALESCE(e.owner_partner_name, '') ILIKE '%' || TRIM(p_search) || '%'
          )
          AND (
              v_only_archived = TRUE
              OR v_incl_archived = TRUE
              OR NULLIF(TRIM(p_status), '') IS NULL
              OR LOWER(p_status) = 'all'
              OR LOWER(e.status) = LOWER(p_status)
          )
          AND (
              v_only_archived = TRUE
              OR v_incl_archived = TRUE
              OR NULLIF(TRIM(p_subscription_status), '') IS NULL
              OR LOWER(p_subscription_status) = 'all'
              OR LOWER(e.status) = LOWER(p_subscription_status)
          )
          AND (NULLIF(TRIM(p_plan_code), '') IS NULL OR LOWER(p_plan_code) = 'all' OR LOWER(e.plan_code) = LOWER(p_plan_code))
          AND (NULLIF(TRIM(p_region), '') IS NULL OR LOWER(p_region) = 'all' OR LOWER(e.region) = LOWER(TRIM(p_region)))
          AND (p_reg_from IS NULL OR e.created_at >= p_reg_from)
          AND (p_reg_to IS NULL OR e.created_at <= p_reg_to)
    )
    SELECT
        jsonb_build_object(
            'active_total', (SELECT COUNT(*) FROM enriched WHERE is_archived = FALSE),
            'partners_count', (SELECT COUNT(*) FROM enriched WHERE is_partner = TRUE AND is_archived = FALSE),
            'institutes_count', (SELECT COUNT(*) FROM enriched WHERE is_partner = FALSE AND is_archived = FALSE),
            'archived_count', (SELECT COUNT(*) FROM enriched WHERE is_archived = TRUE),
            'archived_partners_count', (SELECT COUNT(*) FROM enriched WHERE is_partner = TRUE AND is_archived = TRUE),
            'archived_institutes_count', (SELECT COUNT(*) FROM enriched WHERE is_partner = FALSE AND is_archived = TRUE),
            'total_tagged_people', (SELECT COUNT(DISTINCT m.identity_id) FROM public.central_identity_memberships m WHERE LOWER(COALESCE(m.status, 'active')) = 'active')
        ),
        (SELECT COUNT(*) FROM scoped),
        COALESCE((
            SELECT jsonb_agg(row_to_json(paged))
            FROM (
                SELECT *
                FROM scoped
                ORDER BY
                    CASE WHEN v_sd = 'asc' AND v_sb IN ('name', 'company_name') THEN LOWER(COALESCE(name, '')) END ASC NULLS LAST,
                    CASE WHEN v_sd = 'desc' AND v_sb IN ('name', 'company_name') THEN LOWER(COALESCE(name, '')) END DESC NULLS LAST,
                    CASE WHEN v_sd = 'asc' AND v_sb IN ('partner_code', 'institute_code') THEN LOWER(COALESCE(partner_code, '')) END ASC NULLS LAST,
                    CASE WHEN v_sd = 'desc' AND v_sb IN ('partner_code', 'institute_code') THEN LOWER(COALESCE(partner_code, '')) END DESC NULLS LAST,
                    CASE WHEN v_sd = 'asc' AND v_sb IN ('status', 'subscription_status') THEN LOWER(COALESCE(status, '')) END ASC NULLS LAST,
                    CASE WHEN v_sd = 'desc' AND v_sb IN ('status', 'subscription_status') THEN LOWER(COALESCE(status, '')) END DESC NULLS LAST,
                    CASE WHEN v_sd = 'asc' AND v_sb IN ('plan_name', 'plan_code', 'subscription_tier') THEN LOWER(COALESCE(plan_name, plan_code, '')) END ASC NULLS LAST,
                    CASE WHEN v_sd = 'desc' AND v_sb IN ('plan_name', 'plan_code', 'subscription_tier') THEN LOWER(COALESCE(plan_name, plan_code, '')) END DESC NULLS LAST,
                    CASE WHEN v_sd = 'asc' AND v_sb IN ('institutes_managed', 'institutes_count_reported') THEN COALESCE(institutes_managed, 0) END ASC NULLS LAST,
                    CASE WHEN v_sd = 'desc' AND v_sb IN ('institutes_managed', 'institutes_count_reported') THEN COALESCE(institutes_managed, 0) END DESC NULLS LAST,
                    CASE WHEN v_sd = 'asc' AND v_sb = 'tagged_people_count' THEN COALESCE(network_tagged_people_count, 0) END ASC NULLS LAST,
                    CASE WHEN v_sd = 'desc' AND v_sb = 'tagged_people_count' THEN COALESCE(network_tagged_people_count, 0) END DESC NULLS LAST,
                    CASE WHEN v_sd = 'asc' AND v_sb IN ('students_count', 'students', 'students_count_reported') THEN COALESCE(students_count, 0) END ASC NULLS LAST,
                    CASE WHEN v_sd = 'desc' AND v_sb IN ('students_count', 'students', 'students_count_reported') THEN COALESCE(students_count, 0) END DESC NULLS LAST,
                    CASE WHEN v_sd = 'asc' AND v_sb IN ('owner_email', 'owner_name') THEN LOWER(COALESCE(NULLIF(TRIM(owner_email), ''), owner_name, '')) END ASC NULLS LAST,
                    CASE WHEN v_sd = 'desc' AND v_sb IN ('owner_email', 'owner_name') THEN LOWER(COALESCE(NULLIF(TRIM(owner_email), ''), owner_name, '')) END DESC NULLS LAST,
                    CASE WHEN v_sd = 'asc' AND v_sb = 'owner_partner_name' THEN LOWER(COALESCE(owner_partner_name, '')) END ASC NULLS LAST,
                    CASE WHEN v_sd = 'desc' AND v_sb = 'owner_partner_name' THEN LOWER(COALESCE(owner_partner_name, '')) END DESC NULLS LAST,
                    CASE WHEN v_sd = 'asc' AND v_sb = 'monthly_base_fee' THEN COALESCE(monthly_base_fee, 0) END ASC NULLS LAST,
                    CASE WHEN v_sd = 'desc' AND v_sb = 'monthly_base_fee' THEN COALESCE(monthly_base_fee, 0) END DESC NULLS LAST,
                    CASE WHEN v_sd = 'asc' AND v_sb IN ('storage_mb', 'storage_used_mb') THEN COALESCE(storage_used_mb, 0) END ASC NULLS LAST,
                    CASE WHEN v_sd = 'desc' AND v_sb IN ('storage_mb', 'storage_used_mb') THEN COALESCE(storage_used_mb, 0) END DESC NULLS LAST,
                    CASE WHEN v_sd = 'asc' AND v_sb = 'region' THEN LOWER(COALESCE(region, '')) END ASC NULLS LAST,
                    CASE WHEN v_sd = 'desc' AND v_sb = 'region' THEN LOWER(COALESCE(region, '')) END DESC NULLS LAST,
                    CASE WHEN v_sd = 'asc' THEN created_at END ASC NULLS LAST,
                    created_at DESC
                LIMIT v_limit OFFSET v_offset
            ) paged
        ), '[]'::jsonb)
    INTO v_summary, v_total, v_items;

    RETURN jsonb_build_object(
        'items', v_items,
        'total', v_total,
        'page', GREATEST(COALESCE(p_page, 1), 1),
        'page_size', v_limit,
        'summary', v_summary
    );
END;
$function$;

-- Upgrade fn_platform_get_institute_detail to also return owned_institutes, owner_partner, & tagged_people
CREATE OR REPLACE FUNCTION public.fn_platform_get_institute_detail(p_institute_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
AS $function$
DECLARE
    v_hq_id UUID := '00000000-0000-0000-0000-000000000001'::uuid;
    v_institute JSONB;
    v_partner JSONB;
    v_sub JSONB;
    v_usage JSONB;
    v_features JSONB;
    v_config JSONB;
    v_tickets JSONB;
    v_access_history JSONB;
    v_agreements JSONB;
    v_data_mgmt JSONB;
    v_invitations JSONB;
    v_invoices JSONB;
    v_payments JSONB;
    v_sub_events JSONB;
    v_audit_logs JSONB;
    v_dpdp_summary JSONB;
    v_onboarding JSONB;
    v_domains JSONB;
    v_telemetry JSONB;
    v_owned_institutes JSONB := '[]'::jsonb;
    v_owner_partner JSONB := '{}'::jsonb;
    v_tagged_people JSONB := '[]'::jsonb;
    v_tagged_people_count INT := 0;
    v_network_tagged_people_count INT := 0;
    v_owned_cnt INT := 0;
    v_students_cnt INT := 0;
    v_teachers_cnt INT := 0;
    v_parents_cnt INT := 0;
    v_staff_cnt INT := 0;
    v_has_admin_active BOOLEAN := FALSE;
    v_has_domain BOOLEAN := FALSE;
    v_has_agreements BOOLEAN := FALSE;
    v_has_active_plan BOOLEAN := FALSE;
    v_has_users BOOLEAN := FALSE;
    v_health_score INT := 0;
    v_is_archived BOOLEAN := FALSE;
    v_is_partner BOOLEAN := FALSE;
    v_owner_partner_id UUID := NULL;
    v_institute_rec RECORD;
    v_partner_rec RECORD;
    v_co_rec RECORD;
BEGIN
    SELECT * INTO v_partner_rec FROM public.master_partners WHERE id = p_institute_id;
    SELECT * INTO v_institute_rec FROM public.institutes WHERE id = p_institute_id;
    SELECT * INTO v_co_rec FROM public.central_organizations WHERE id = p_institute_id;

    IF v_institute_rec.id IS NULL AND v_partner_rec.id IS NULL THEN
        RETURN jsonb_build_object('found', FALSE);
    END IF;

    v_is_partner := (v_partner_rec.id IS NOT NULL);
    v_is_archived := (
        (v_institute_rec.id IS NOT NULL AND v_institute_rec.deleted_at IS NOT NULL)
        OR (v_partner_rec.id IS NOT NULL AND v_partner_rec.deleted_at IS NOT NULL)
    );

    IF NOT v_is_partner THEN
        v_owner_partner_id := COALESCE(
            v_institute_rec.partner_id,
            v_co_rec.root_partner_id,
            CASE WHEN v_co_rec.parent_org_id IS NOT NULL AND v_co_rec.parent_org_id <> v_hq_id THEN v_co_rec.parent_org_id ELSE NULL END
        );
        IF v_owner_partner_id IS NOT NULL THEN
            SELECT COALESCE((
                SELECT jsonb_build_object(
                    'id', mp.id,
                    'company_name', mp.company_name,
                    'partner_code', mp.partner_code,
                    'owner_name', mp.owner_name,
                    'owner_email', mp.owner_email,
                    'primary_domain', mp.primary_domain,
                    'status', mp.status
                )
                FROM public.master_partners mp
                WHERE mp.id = v_owner_partner_id
                LIMIT 1
            ), (
                SELECT jsonb_build_object(
                    'id', co.id,
                    'company_name', co.name,
                    'partner_code', co.code,
                    'owner_name', co.owner_name,
                    'owner_email', co.owner_email,
                    'primary_domain', co.primary_domain,
                    'status', co.status
                )
                FROM public.central_organizations co
                WHERE co.id = v_owner_partner_id
                LIMIT 1
            ), '{}'::jsonb) INTO v_owner_partner;
        END IF;
    ELSE
        SELECT COUNT(*) INTO v_owned_cnt
        FROM public.institutes ci
        LEFT JOIN public.central_organizations co2 ON co2.id = ci.id
        WHERE ci.deleted_at IS NULL
          AND NOT EXISTS (SELECT 1 FROM public.master_partners mp2 WHERE mp2.id = ci.id)
          AND COALESCE(ci.partner_id, co2.root_partner_id, CASE WHEN co2.parent_org_id <> v_hq_id THEN co2.parent_org_id END) = p_institute_id;

        SELECT COALESCE(jsonb_agg(row_to_json(oi) ORDER BY oi.is_archived ASC, oi.created_at DESC), '[]'::jsonb)
        INTO v_owned_institutes
        FROM (
            SELECT
                ci.id,
                ci.name,
                ci.institute_code,
                ci.custom_domain AS primary_domain,
                ci.owner_name,
                ci.owner_email,
                CASE WHEN ci.deleted_at IS NOT NULL THEN 'archived' ELSE LOWER(COALESCE(ci.subscription_status, co2.status, 'active')) END AS status,
                (ci.deleted_at IS NOT NULL) AS is_archived,
                ci.deleted_at,
                ci.created_at,
                (SELECT COUNT(DISTINCT m.identity_id) FROM public.central_identity_memberships m WHERE m.org_id = ci.id AND (ci.deleted_at IS NOT NULL OR LOWER(COALESCE(m.status, 'active')) = 'active')) AS tagged_people_count
            FROM public.institutes ci
            LEFT JOIN public.central_organizations co2 ON co2.id = ci.id
            WHERE ci.id <> p_institute_id
              AND NOT EXISTS (SELECT 1 FROM public.master_partners mp2 WHERE mp2.id = ci.id)
              AND COALESCE(ci.partner_id, co2.root_partner_id, CASE WHEN co2.parent_org_id <> v_hq_id THEN co2.parent_org_id END) = p_institute_id
        ) oi;
    END IF;

    SELECT COUNT(DISTINCT m.identity_id) INTO v_tagged_people_count
    FROM public.central_identity_memberships m
    WHERE m.org_id = p_institute_id
      AND (v_is_archived OR LOWER(COALESCE(m.status, 'active')) = 'active');

    IF v_is_partner THEN
        SELECT COUNT(DISTINCT m.identity_id) INTO v_network_tagged_people_count
        FROM public.central_identity_memberships m
        LEFT JOIN public.institutes ci ON ci.id = m.org_id
        LEFT JOIN public.central_organizations co2 ON co2.id = m.org_id
        WHERE (
            m.org_id = p_institute_id
            OR COALESCE(ci.partner_id, co2.root_partner_id, CASE WHEN co2.parent_org_id <> v_hq_id THEN co2.parent_org_id END) = p_institute_id
        )
        AND (v_is_archived OR LOWER(COALESCE(m.status, 'active')) = 'active');
    ELSE
        v_network_tagged_people_count := v_tagged_people_count;
    END IF;

    SELECT COALESCE(jsonb_agg(row_to_json(tp)), '[]'::jsonb)
    INTO v_tagged_people
    FROM (
        SELECT
            ci.id::text AS identity_id,
            ci.full_name,
            ci.email,
            ci.phone,
            ci.status AS identity_status,
            m.org_id::text AS org_id,
            co3.name AS org_name,
            co3.org_type AS org_type,
            m.role_code,
            m.portal_scope,
            m.app_code,
            m.department,
            m.designation,
            m.status AS membership_status,
            ci.last_login_at
        FROM public.central_identity_memberships m
        JOIN public.central_identities ci ON ci.id = m.identity_id AND ci.deleted_at IS NULL
        LEFT JOIN public.central_organizations co3 ON co3.id = m.org_id
        WHERE (
            m.org_id = p_institute_id
            OR (v_is_partner AND co3.root_partner_id = p_institute_id)
            OR (v_is_partner AND co3.parent_org_id = p_institute_id)
        )
        ORDER BY (m.org_id = p_institute_id) DESC, m.is_primary DESC, LOWER(COALESCE(ci.full_name, ci.email)) ASC
        LIMIT 150
    ) tp;

    v_partner := CASE WHEN v_partner_rec.id IS NOT NULL THEN row_to_json(v_partner_rec)::jsonb ELSE '{}'::jsonb END;
    v_institute := CASE
        WHEN v_institute_rec.id IS NOT NULL THEN row_to_json(v_institute_rec)::jsonb
        ELSE jsonb_build_object(
            'id', v_partner_rec.id,
            'name', v_partner_rec.company_name,
            'institute_code', v_partner_rec.partner_code,
            'institute_email', v_partner_rec.owner_email,
            'phone', v_partner_rec.owner_phone,
            'board', v_partner_rec.region,
            'owner_name', v_partner_rec.owner_name,
            'owner_email', v_partner_rec.owner_email,
            'custom_domain', v_partner_rec.primary_domain,
            'subscription_status', UPPER(COALESCE(v_partner_rec.status, 'ACTIVE')),
            'subscription_tier', v_partner_rec.plan_code,
            'max_students', v_partner_rec.max_students_quota,
            'branding', COALESCE(v_partner_rec.branding_json, '{}'::jsonb),
            'created_at', v_partner_rec.created_at
        )
    END || jsonb_build_object(
        'entity_type', CASE WHEN v_is_partner THEN 'PARTNER' ELSE 'INSTITUTE' END,
        'is_partner', v_is_partner,
        'owner_partner_id', v_owner_partner_id,
        'owner_partner_name', v_owner_partner->>'company_name',
        'owner_partner_code', v_owner_partner->>'partner_code',
        'is_archived', v_is_archived,
        'archived_domain', COALESCE(NULLIF(v_partner_rec.archived_primary_domain, ''), v_institute_rec.archived_custom_domain),
        'tagged_people_count', v_tagged_people_count,
        'network_tagged_people_count', v_network_tagged_people_count
    ) || CASE WHEN v_partner_rec.id IS NOT NULL THEN jsonb_build_object(
        'partner_code', v_partner_rec.partner_code,
        'company_name', v_partner_rec.company_name,
        'legal_name', v_partner_rec.legal_name,
        'gst_number', v_partner_rec.gst_number,
        'region', v_partner_rec.region,
        'country', v_partner_rec.country,
        'website', v_partner_rec.website,
        'primary_domain', COALESCE(NULLIF(BTRIM(v_partner_rec.primary_domain), ''), v_institute_rec.custom_domain),
        'api_endpoint_url', v_partner_rec.api_endpoint_url,
        'api_key_prefix', v_partner_rec.api_key_prefix,
        'max_institutes_quota', v_partner_rec.max_institutes_quota,
        'max_students_quota', v_partner_rec.max_students_quota,
        'revenue_share_pct', v_partner_rec.revenue_share_pct,
        'monthly_base_fee', v_partner_rec.monthly_base_fee,
        'institutes_count_reported', GREATEST(COALESCE(v_partner_rec.institutes_count_reported, 0), v_owned_cnt),
        'students_count_reported', v_partner_rec.students_count_reported,
        'active_users_reported', GREATEST(COALESCE(v_partner_rec.active_users_reported, 0), v_network_tagged_people_count),
        'health_score', v_partner_rec.health_score,
        'last_heartbeat_at', v_partner_rec.last_heartbeat_at
    ) ELSE '{}'::jsonb END;

    SELECT jsonb_build_object(
        'subscription', row_to_json(ss),
        'plan', row_to_json(sp)::jsonb
    ) INTO v_sub
    FROM public.institute_subscriptions ss
    LEFT JOIN public.subscription_plans sp ON sp.id = ss.plan_id OR LOWER(sp.code) = LOWER(ss.plan_code)
    WHERE ss.institute_id = p_institute_id
    ORDER BY ss.created_at DESC
    LIMIT 1;

    v_students_cnt := COALESCE(v_partner_rec.students_count_reported, 0);
    v_teachers_cnt := GREATEST(COALESCE(v_partner_rec.institutes_count_reported, 0), v_owned_cnt);
    v_parents_cnt := COALESCE(v_partner_rec.max_institutes_quota, 25);
    v_staff_cnt := GREATEST(COALESCE(v_partner_rec.active_users_reported, 0), v_network_tagged_people_count);

    SELECT jsonb_build_object(
        'students', v_students_cnt,
        'teachers', v_teachers_cnt,
        'institutes_managed', v_teachers_cnt,
        'max_institutes_quota', v_parents_cnt,
        'parents', v_parents_cnt,
        'staff', v_staff_cnt,
        'tagged_people_count', v_tagged_people_count,
        'network_tagged_people_count', v_network_tagged_people_count,
        'total_users', GREATEST(v_students_cnt + v_staff_cnt, v_network_tagged_people_count),
        'storage_mb', COALESCE((SELECT file_storage_mb + db_size_mb FROM public.institute_storage_usage WHERE institute_id = p_institute_id LIMIT 1), 0),
        'api_calls_30d', 0,
        'active_courses', 0
    ) INTO v_usage;

    SELECT COALESCE((
        SELECT jsonb_agg(row_to_json(fr) ORDER BY fr.category, fr.feature_name)
        FROM (SELECT * FROM public.institute_features WHERE institute_id = p_institute_id) fr
    ), '[]'::jsonb) INTO v_features;

    SELECT COALESCE(row_to_json(cfg)::jsonb, '{}'::jsonb) INTO v_config
    FROM public.system_configurations cfg
    WHERE cfg.institute_id = p_institute_id
    LIMIT 1;

    SELECT COALESCE((
        SELECT jsonb_agg(row_to_json(tk) ORDER BY tk.created_at DESC)
        FROM (SELECT * FROM public.support_tickets WHERE institute_id = p_institute_id OR partner_id = p_institute_id ORDER BY created_at DESC LIMIT 20) tk
    ), '[]'::jsonb) INTO v_tickets;

    SELECT COALESCE((
        SELECT jsonb_agg(row_to_json(ah) ORDER BY ah.started_at DESC)
        FROM (
            SELECT pss.*, pu.full_name AS actor_name, pu.email AS actor_email
            FROM public.partner_support_sessions pss
            LEFT JOIN public.platform_users pu ON pu.id = pss.platform_user_id
            WHERE pss.partner_id = p_institute_id
            ORDER BY pss.started_at DESC LIMIT 20
        ) ah
    ), '[]'::jsonb) INTO v_access_history;

    SELECT COALESCE((
        SELECT jsonb_agg(row_to_json(ag))
        FROM (
            SELECT sa.id AS agreement_id, sa.code, sa.title, sa.is_mandatory, sa.status AS agreement_status,
                   av.id AS version_id, av.version_label, av.content_markdown,
                   aa.id AS acceptance_id, aa.accepted_by_name, aa.accepted_by_email, aa.accepted_at, aa.acceptance_channel
            FROM public.institute_agreements sa
            LEFT JOIN public.agreement_versions av ON av.agreement_id = sa.id AND av.is_current = TRUE
            LEFT JOIN public.agreement_acceptances aa ON aa.agreement_id = sa.id AND aa.institute_id = p_institute_id AND aa.version_id = av.id
            WHERE sa.status = 'active'
            ORDER BY sa.is_mandatory DESC, sa.title ASC
        ) ag
    ), '[]'::jsonb) INTO v_agreements;

    SELECT jsonb_build_object(
        'backups', COALESCE((SELECT jsonb_agg(row_to_json(b)) FROM (SELECT * FROM public.institute_backups WHERE institute_id = p_institute_id ORDER BY created_at DESC LIMIT 15) b), '[]'::jsonb),
        'deletion_requests', COALESCE((SELECT jsonb_agg(row_to_json(ar)) FROM (SELECT * FROM public.data_access_requests WHERE institute_id = p_institute_id ORDER BY created_at DESC LIMIT 15) ar), '[]'::jsonb)
    ) INTO v_data_mgmt;

    SELECT COALESCE((
        SELECT jsonb_agg(row_to_json(inv) ORDER BY inv.created_at DESC)
        FROM (
            SELECT id, email, full_name, phone, 'Partner Owner'::text AS role_name,
                   CASE WHEN accepted_at IS NOT NULL THEN 'accepted' ELSE 'pending' END AS status,
                   expires_at, accepted_at, created_at
            FROM public.partner_invitations
            WHERE partner_id = p_institute_id
            UNION ALL
            SELECT id, email, full_name, phone, role_name, status, expires_at, accepted_at, created_at
            FROM public.institute_admin_invitations
            WHERE institute_id = p_institute_id
            ORDER BY created_at DESC
            LIMIT 25
        ) inv
    ), '[]'::jsonb) INTO v_invitations;

    SELECT COALESCE((
        SELECT jsonb_agg(row_to_json(iv) ORDER BY iv.created_at DESC)
        FROM (SELECT * FROM public.partner_invoices WHERE partner_id = p_institute_id ORDER BY created_at DESC LIMIT 30) iv
    ), '[]'::jsonb) INTO v_invoices;

    SELECT COALESCE((
        SELECT jsonb_agg(row_to_json(py) ORDER BY py.created_at DESC)
        FROM (SELECT * FROM public.partner_payments WHERE partner_id = p_institute_id ORDER BY created_at DESC LIMIT 30) py
    ), '[]'::jsonb) INTO v_payments;

    SELECT COALESCE((
        SELECT jsonb_agg(row_to_json(se) ORDER BY se.created_at DESC)
        FROM (SELECT * FROM public.subscription_events WHERE institute_id = p_institute_id ORDER BY created_at DESC LIMIT 25) se
    ), '[]'::jsonb) INTO v_sub_events;

    SELECT COALESCE((
        SELECT jsonb_agg(row_to_json(al) ORDER BY al.created_at DESC)
        FROM (
            SELECT id, actor_email, action, resource_type, resource_id, severity, created_at
            FROM public.master_audit_logs
            WHERE resource_id = p_institute_id::text
            ORDER BY created_at DESC LIMIT 30
        ) al
    ), '[]'::jsonb) INTO v_audit_logs;

    SELECT jsonb_build_object(
        'open_dsar', (SELECT COUNT(*) FROM public.data_access_requests WHERE institute_id = p_institute_id AND status NOT IN ('completed', 'rejected')),
        'overdue_dsar', (SELECT COUNT(*) FROM public.data_access_requests WHERE institute_id = p_institute_id AND status NOT IN ('completed', 'rejected') AND due_at < NOW()),
        'mandatory_signed', (
            SELECT COUNT(DISTINCT sa.id) FROM public.institute_agreements sa
            JOIN public.agreement_versions av ON av.agreement_id = sa.id AND av.is_current = TRUE
            JOIN public.agreement_acceptances aa ON aa.institute_id = p_institute_id AND aa.agreement_id = sa.id AND aa.version_id = av.id
            WHERE sa.is_mandatory = TRUE AND sa.status = 'active'
        ),
        'mandatory_total', (SELECT COUNT(*) FROM public.institute_agreements WHERE is_mandatory = TRUE AND status = 'active')
    ) INTO v_dpdp_summary;

    SELECT COALESCE((
        SELECT jsonb_agg(row_to_json(dm) ORDER BY dm.is_primary DESC, dm.created_at DESC)
        FROM (SELECT * FROM public.partner_domains WHERE partner_id = p_institute_id LIMIT 20) dm
    ), '[]'::jsonb) INTO v_domains;

    SELECT COALESCE((
        SELECT jsonb_agg(row_to_json(tm) ORDER BY tm.recorded_at DESC)
        FROM (SELECT * FROM public.partner_telemetry_logs WHERE partner_id = p_institute_id ORDER BY recorded_at DESC LIMIT 20) tm
    ), '[]'::jsonb) INTO v_telemetry;

    v_has_domain := (
        NULLIF(TRIM(COALESCE(v_partner_rec.primary_domain, v_institute_rec.custom_domain, '')), '') IS NOT NULL
        OR EXISTS (SELECT 1 FROM public.partner_domains pd WHERE pd.partner_id = p_institute_id AND pd.is_active = TRUE)
    );
    v_has_admin_active := EXISTS (
        SELECT 1 FROM public.partner_invitations inv WHERE inv.partner_id = p_institute_id AND inv.accepted_at IS NOT NULL
    ) OR EXISTS (
        SELECT 1 FROM public.central_identity_memberships m WHERE m.org_id = p_institute_id
    );
    v_has_agreements := NOT EXISTS (
        SELECT 1 FROM public.institute_agreements sa
        JOIN public.agreement_versions av ON av.agreement_id = sa.id AND av.is_current = TRUE
        WHERE sa.is_mandatory = TRUE AND sa.status = 'active'
          AND NOT EXISTS (SELECT 1 FROM public.agreement_acceptances aa WHERE aa.institute_id = p_institute_id AND aa.agreement_id = sa.id AND aa.version_id = av.id)
    );
    v_has_active_plan := LOWER(COALESCE(v_partner_rec.status, v_institute_rec.subscription_status, '')) IN ('active', 'trial');
    v_has_users := (v_students_cnt + v_staff_cnt) > 0;

    v_health_score := COALESCE(
        v_partner_rec.health_score,
        LEAST(100,
            (CASE WHEN v_has_active_plan THEN 30 ELSE 0 END)
            + (CASE WHEN v_has_admin_active THEN 20 ELSE 5 END)
            + (CASE WHEN v_has_agreements THEN 25 ELSE 10 END)
            + (CASE WHEN v_has_users THEN 15 ELSE 0 END)
            + (CASE WHEN v_has_domain THEN 10 ELSE 5 END)
        )
    );

    v_onboarding := jsonb_build_object(
        'health_score', LEAST(100, v_health_score),
        'domain_configured', v_has_domain,
        'admin_activated', v_has_admin_active,
        'mandatory_agreements_signed', v_has_agreements,
        'plan_active', v_has_active_plan,
        'users_seeded', v_has_users
    );

    RETURN jsonb_build_object(
        'found', TRUE,
        'entity_type', CASE WHEN v_is_partner THEN 'PARTNER' ELSE 'INSTITUTE' END,
        'is_partner', v_is_partner,
        'is_archived', v_is_archived,
        'institute', v_institute,
        'partner', v_partner,
        'owner_partner', v_owner_partner,
        'owned_institutes', v_owned_institutes,
        'tagged_people', v_tagged_people,
        'tagged_people_count', v_tagged_people_count,
        'network_tagged_people_count', v_network_tagged_people_count,
        'subscription_bundle', COALESCE(v_sub, '{}'::jsonb),
        'usage', v_usage,
        'features', v_features,
        'configuration', v_config,
        'tickets', v_tickets,
        'access_history', v_access_history,
        'agreements', v_agreements,
        'data_management', v_data_mgmt,
        'invitations', v_invitations,
        'invoices', v_invoices,
        'payments', v_payments,
        'subscription_events', v_sub_events,
        'audit_logs', v_audit_logs,
        'dpdp_summary', v_dpdp_summary,
        'onboarding_summary', v_onboarding,
        'domains', v_domains,
        'telemetry_logs', v_telemetry
    );
END;
$function$;

-- Upgrade fn_identity_admin_list_orgs for Archived Orgs, Parent Partner & Tagged People Count
CREATE OR REPLACE FUNCTION public.fn_identity_admin_list_orgs(
    p_org_type text DEFAULT NULL::text,
    p_app_code text DEFAULT NULL::text,
    p_status text DEFAULT NULL::text,
    p_has_domain text DEFAULT NULL::text,
    p_parent_org_id uuid DEFAULT NULL::uuid,
    p_search text DEFAULT NULL::text,
    p_sort_by text DEFAULT 'default'::text,
    p_sort_dir text DEFAULT 'ASC'::text,
    p_limit integer DEFAULT 25,
    p_offset integer DEFAULT 0
)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
AS $function$
DECLARE
    v_sb TEXT := COALESCE(NULLIF(LOWER(TRIM(COALESCE(p_sort_by, ''))), ''), 'default');
    v_sd TEXT := CASE WHEN UPPER(TRIM(COALESCE(p_sort_dir, 'ASC'))) = 'DESC' THEN 'DESC' ELSE 'ASC' END;
    v_type TEXT := NULLIF(UPPER(TRIM(COALESCE(p_org_type, ''))), '');
    v_app TEXT := NULLIF(LOWER(TRIM(COALESCE(p_app_code, ''))), '');
    v_status TEXT := NULLIF(LOWER(TRIM(COALESCE(p_status, ''))), '');
    v_only_archived BOOLEAN := (v_status = 'archived');
    v_incl_archived BOOLEAN := (v_status IN ('all_incl_archived', 'all_with_archived'));
    v_dom TEXT := NULLIF(LOWER(TRIM(COALESCE(p_has_domain, ''))), '');
    v_search TEXT := NULLIF(LOWER(TRIM(COALESCE(p_search, ''))), '');
    v_lim INT := GREATEST(1, LEAST(COALESCE(p_limit, 25), 500));
    v_off INT := GREATEST(0, COALESCE(p_offset, 0));
    v_items JSONB := '[]'::jsonb;
    v_total BIGINT := 0;
    v_archived_count BIGINT := 0;
BEGIN
    SELECT COUNT(*)
    INTO v_archived_count
    FROM public.central_organizations o
    WHERE (o.deleted_at IS NOT NULL OR LOWER(COALESCE(o.status, '')) = 'archived');

    SELECT COUNT(*)
    INTO v_total
    FROM public.central_organizations o
    LEFT JOIN public.central_organizations p ON p.id = o.parent_org_id
    WHERE (
          v_incl_archived = TRUE
          OR (v_only_archived = TRUE AND (o.deleted_at IS NOT NULL OR LOWER(COALESCE(o.status, '')) = 'archived'))
          OR (v_only_archived = FALSE AND o.deleted_at IS NULL AND LOWER(COALESCE(o.status, '')) <> 'archived')
      )
      AND (v_type IS NULL OR v_type = 'ALL' OR UPPER(o.org_type) = v_type)
      AND (v_app IS NULL OR v_app = 'all' OR LOWER(o.app_code) = v_app)
      AND (
          v_only_archived = TRUE
          OR v_incl_archived = TRUE
          OR v_status IS NULL
          OR v_status = 'all'
          OR LOWER(o.status) = v_status
      )
      AND (v_dom IS NULL OR v_dom = 'all'
           OR (v_dom = 'bound' AND NULLIF(TRIM(COALESCE(o.primary_domain, '')), '') IS NOT NULL)
           OR (v_dom = 'unbound' AND NULLIF(TRIM(COALESCE(o.primary_domain, '')), '') IS NULL))
      AND (p_parent_org_id IS NULL OR o.parent_org_id = p_parent_org_id OR o.root_partner_id = p_parent_org_id)
      AND (v_search IS NULL
           OR LOWER(COALESCE(o.name, '')) LIKE '%' || v_search || '%'
           OR LOWER(COALESCE(o.code, '')) LIKE '%' || v_search || '%'
           OR LOWER(COALESCE(o.primary_domain, '')) LIKE '%' || v_search || '%'
           OR LOWER(COALESCE(o.owner_email, '')) LIKE '%' || v_search || '%'
           OR LOWER(COALESCE(p.name, '')) LIKE '%' || v_search || '%');

    SELECT COALESCE(jsonb_agg(row_to_json(t)::jsonb), '[]'::jsonb)
    INTO v_items
    FROM (
        SELECT
            o.id::text AS id,
            o.parent_org_id::text AS parent_org_id,
            p.name AS parent_org_name,
            o.root_partner_id::text AS root_partner_id,
            rp.name AS root_partner_name,
            o.org_type,
            o.app_code,
            o.name,
            o.code,
            CASE WHEN o.deleted_at IS NOT NULL THEN 'archived' ELSE LOWER(COALESCE(o.status, 'active')) END AS status,
            (o.deleted_at IS NOT NULL OR LOWER(COALESCE(o.status, '')) = 'archived') AS is_archived,
            o.deleted_at,
            o.primary_domain,
            o.owner_email,
            o.owner_name,
            o.webhook_url,
            o.product_api_base_url,
            o.allow_shared_sms_relay,
            o.created_at,
            o.updated_at,
            (SELECT COUNT(*) FROM public.central_organization_domains d WHERE d.org_id = o.id AND d.is_active = TRUE) AS domain_count,
            (SELECT COUNT(DISTINCT m.identity_id) FROM public.central_identity_memberships m WHERE m.org_id = o.id AND (o.deleted_at IS NOT NULL OR LOWER(m.status) = 'active')) AS member_count,
            (SELECT COUNT(DISTINCT m.identity_id) FROM public.central_identity_memberships m WHERE m.org_id = o.id AND (o.deleted_at IS NOT NULL OR LOWER(m.status) = 'active')) AS tagged_people_count,
            CASE
                WHEN UPPER(o.org_type) = 'PARTNER' THEN (
                    SELECT COUNT(*) FROM public.central_organizations ch
                    WHERE ch.deleted_at IS NULL AND UPPER(ch.org_type) = 'INSTITUTE'
                      AND (ch.root_partner_id = o.id OR ch.parent_org_id = o.id)
                )
                ELSE 0
            END AS owned_institutes_count,
            (SELECT COUNT(*) FROM public.payment_bridge_devices pb WHERE COALESCE(pb.org_id, pb.institute_id) = o.id) AS payment_terminal_count,
            (SELECT COUNT(*) FROM public.sms_gateway_devices sg WHERE COALESCE(sg.org_id, sg.institute_id) = o.id) AS sms_gateway_count
        FROM public.central_organizations o
        LEFT JOIN public.central_organizations p ON p.id = o.parent_org_id
        LEFT JOIN public.central_organizations rp ON rp.id = o.root_partner_id
        WHERE (
              v_incl_archived = TRUE
              OR (v_only_archived = TRUE AND (o.deleted_at IS NOT NULL OR LOWER(COALESCE(o.status, '')) = 'archived'))
              OR (v_only_archived = FALSE AND o.deleted_at IS NULL AND LOWER(COALESCE(o.status, '')) <> 'archived')
          )
          AND (v_type IS NULL OR v_type = 'ALL' OR UPPER(o.org_type) = v_type)
          AND (v_app IS NULL OR v_app = 'all' OR LOWER(o.app_code) = v_app)
          AND (
              v_only_archived = TRUE
              OR v_incl_archived = TRUE
              OR v_status IS NULL
              OR v_status = 'all'
              OR LOWER(o.status) = v_status
          )
          AND (v_dom IS NULL OR v_dom = 'all'
               OR (v_dom = 'bound' AND NULLIF(TRIM(COALESCE(o.primary_domain, '')), '') IS NOT NULL)
               OR (v_dom = 'unbound' AND NULLIF(TRIM(COALESCE(o.primary_domain, '')), '') IS NULL))
          AND (p_parent_org_id IS NULL OR o.parent_org_id = p_parent_org_id OR o.root_partner_id = p_parent_org_id)
          AND (v_search IS NULL
               OR LOWER(COALESCE(o.name, '')) LIKE '%' || v_search || '%'
               OR LOWER(COALESCE(o.code, '')) LIKE '%' || v_search || '%'
               OR LOWER(COALESCE(o.primary_domain, '')) LIKE '%' || v_search || '%'
               OR LOWER(COALESCE(o.owner_email, '')) LIKE '%' || v_search || '%'
               OR LOWER(COALESCE(p.name, '')) LIKE '%' || v_search || '%')
        ORDER BY
            CASE WHEN v_sd = 'ASC' AND v_sb = 'name' THEN LOWER(COALESCE(o.name, '')) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'name' THEN LOWER(COALESCE(o.name, '')) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'org_type' THEN LOWER(COALESCE(o.org_type, '')) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'org_type' THEN LOWER(COALESCE(o.org_type, '')) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'app_code' THEN LOWER(COALESCE(o.app_code, '')) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'app_code' THEN LOWER(COALESCE(o.app_code, '')) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'primary_domain' THEN LOWER(COALESCE(NULLIF(o.primary_domain, ''), o.owner_email, '')) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'primary_domain' THEN LOWER(COALESCE(NULLIF(o.primary_domain, ''), o.owner_email, '')) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'status' THEN LOWER(COALESCE(o.status, '')) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'status' THEN LOWER(COALESCE(o.status, '')) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb IN ('assets', 'domain_count') THEN
                (SELECT COUNT(*) FROM public.central_organization_domains d WHERE d.org_id = o.id AND d.is_active = TRUE)
                + (SELECT COUNT(DISTINCT m.identity_id) FROM public.central_identity_memberships m WHERE m.org_id = o.id AND LOWER(m.status) = 'active')
                + (SELECT COUNT(*) FROM public.payment_bridge_devices pb WHERE COALESCE(pb.org_id, pb.institute_id) = o.id)
                + (SELECT COUNT(*) FROM public.sms_gateway_devices sg WHERE COALESCE(sg.org_id, sg.institute_id) = o.id)
            END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb IN ('assets', 'domain_count') THEN
                (SELECT COUNT(*) FROM public.central_organization_domains d WHERE d.org_id = o.id AND d.is_active = TRUE)
                + (SELECT COUNT(DISTINCT m.identity_id) FROM public.central_identity_memberships m WHERE m.org_id = o.id AND LOWER(m.status) = 'active')
                + (SELECT COUNT(*) FROM public.payment_bridge_devices pb WHERE COALESCE(pb.org_id, pb.institute_id) = o.id)
                + (SELECT COUNT(*) FROM public.sms_gateway_devices sg WHERE COALESCE(sg.org_id, sg.institute_id) = o.id)
            END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'created_at' THEN o.created_at END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'created_at' THEN o.created_at END DESC NULLS LAST,
            CASE o.org_type WHEN 'COMPANY_HQ' THEN 0 WHEN 'PARTNER' THEN 1 WHEN 'INSTITUTE' THEN 2 ELSE 3 END,
            LOWER(COALESCE(o.name, '')) ASC
        LIMIT v_lim OFFSET v_off
    ) t;

    RETURN jsonb_build_object('items', v_items, 'total', v_total, 'archived_count', v_archived_count);
END;
$function$;

-- Upgrade fn_contact_admin_get_inbox so ARCHIVED tab & KPI exist
CREATE OR REPLACE FUNCTION public.fn_contact_admin_get_inbox(p_institute_id uuid, p_actor_id uuid, p_actor_role text, p_filters jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
AS $function$
DECLARE
    v_role TEXT := LOWER(COALESCE(p_actor_role, ''));
    v_view_all BOOLEAN := v_role IN ('super_admin', 'admin', 'director', 'principal', 'platform_owner', 'platform_super_admin');
    v_tab TEXT := UPPER(COALESCE(NULLIF(p_filters->>'tab', ''), 'ALL'));
    v_status TEXT := NULLIF(TRIM(COALESCE(p_filters->>'status', '')), '');
    v_priority TEXT := NULLIF(TRIM(COALESCE(p_filters->>'priority', '')), '');
    v_category TEXT := NULLIF(UPPER(TRIM(COALESCE(p_filters->>'category_code', ''))), '');
    v_dept TEXT := NULLIF(UPPER(TRIM(COALESCE(p_filters->>'department_code', ''))), '');
    v_campus_id UUID := NULLIF(p_filters->>'campus_id', '')::UUID;
    v_channel TEXT := NULLIF(TRIM(COALESCE(p_filters->>'source_channel', '')), '');
    v_sla_status TEXT := NULLIF(TRIM(COALESCE(p_filters->>'sla_status', '')), '');
    v_assigned_to TEXT := NULLIF(TRIM(COALESCE(p_filters->>'assigned_to', '')), '');
    v_search TEXT := NULLIF(TRIM(COALESCE(p_filters->>'search', '')), '');
    v_date_from TIMESTAMPTZ := NULLIF(p_filters->>'date_from', '')::TIMESTAMPTZ;
    v_date_to TIMESTAMPTZ := NULLIF(p_filters->>'date_to', '')::TIMESTAMPTZ;
    v_include_archived BOOLEAN := COALESCE((p_filters->>'include_archived')::BOOLEAN, FALSE) OR v_tab = 'ARCHIVED';
    v_sort_by TEXT := LOWER(COALESCE(NULLIF(p_filters->>'sort_by', ''), 'created_at'));
    v_sort_order TEXT := LOWER(COALESCE(NULLIF(p_filters->>'sort_order', ''), 'desc'));
    v_page INTEGER := GREATEST(COALESCE((p_filters->>'page')::INTEGER, 1), 1);
    v_page_size INTEGER := LEAST(GREATEST(COALESCE((p_filters->>'page_size')::INTEGER, 10), 1), 100);
    v_offset INTEGER := (v_page - 1) * v_page_size;
    v_kpis JSONB;
    v_rows JSONB := '[]'::jsonb;
    v_total BIGINT := 0;
BEGIN
    SELECT jsonb_build_object(
        'total', COUNT(*) FILTER (WHERE NOT cq.is_archived AND NOT cq.is_spam),
        'new_count', COUNT(*) FILTER (WHERE NOT cq.is_archived AND NOT cq.is_spam AND cq.status IN ('New', 'Pending')),
        'assigned_to_me', COUNT(*) FILTER (WHERE NOT cq.is_archived AND NOT cq.is_spam AND cq.assigned_to = p_actor_id),
        'in_progress', COUNT(*) FILTER (WHERE NOT cq.is_archived AND NOT cq.is_spam AND cq.status IN ('Assigned', 'In Progress', 'Reopened')),
        'waiting_for_response', COUNT(*) FILTER (WHERE NOT cq.is_archived AND NOT cq.is_spam AND cq.status = 'Waiting for Response'),
        'resolved', COUNT(*) FILTER (WHERE NOT cq.is_archived AND cq.status IN ('Resolved', 'Closed')),
        'spam', COUNT(*) FILTER (WHERE NOT cq.is_archived AND (cq.is_spam OR cq.status = 'Spam')),
        'archived', COUNT(*) FILTER (WHERE cq.is_archived),
        'unassigned', COUNT(*) FILTER (WHERE NOT cq.is_archived AND NOT cq.is_spam AND cq.assigned_to IS NULL AND cq.status NOT IN ('Resolved', 'Closed')),
        'overdue', COUNT(*) FILTER (WHERE NOT cq.is_archived AND NOT cq.is_spam AND cq.status NOT IN ('Resolved', 'Closed') AND cq.resolution_due_at < NOW())
    )
    INTO v_kpis
    FROM public.contact_queries cq
    WHERE (p_institute_id IS NULL OR cq.institute_id = p_institute_id)
      AND (v_view_all OR cq.assigned_to = p_actor_id);

    WITH filtered AS (
        SELECT
            cq.*,
            COALESCE(ap.full_name, NULLIF(cq.assigned_team, '')) AS assignee_display,
            ap.avatar_url AS assignee_avatar,
            c.name AS campus_name,
            COALESCE(cat_lv.value_name, cq.category_code) AS category_label,
            COALESCE(dept_lv.value_name, cq.department_code) AS department_label,
            (SELECT COUNT(*) FROM public.contact_enquiry_attachments a WHERE a.query_id = cq.id) AS attachment_count,
            CASE
                WHEN cq.status IN ('Resolved', 'Closed') THEN 'Met'
                WHEN cq.resolution_due_at IS NOT NULL AND cq.resolution_due_at < NOW() THEN 'Overdue'
                WHEN cq.resolution_due_at IS NOT NULL AND cq.resolution_due_at <= (NOW() + INTERVAL '4 hours') THEN 'Due Soon'
                ELSE COALESCE(cq.sla_status, 'On Track')
            END AS computed_sla_status
        FROM public.contact_queries cq
        LEFT JOIN public.profiles ap ON ap.id = cq.assigned_to
        LEFT JOIN public.campuses c ON c.id = cq.campus_id
        LEFT JOIN public.lookup_keys cat_lk ON cat_lk.institute_id = cq.institute_id AND cat_lk.key_code = 'CONTACT_ENQUIRY_CATEGORY' AND cat_lk.deleted_at IS NULL
        LEFT JOIN public.lookup_values cat_lv ON cat_lv.lookup_key_id = cat_lk.id AND UPPER(cat_lv.value_code) = UPPER(COALESCE(cq.category_code, '')) AND cat_lv.deleted_at IS NULL
        LEFT JOIN public.lookup_keys dept_lk ON dept_lk.institute_id = cq.institute_id AND dept_lk.key_code = 'DEPARTMENT' AND dept_lk.deleted_at IS NULL
        LEFT JOIN public.lookup_values dept_lv ON dept_lv.lookup_key_id = dept_lk.id AND UPPER(dept_lv.value_code) = UPPER(COALESCE(cq.department_code, '')) AND dept_lv.deleted_at IS NULL
        WHERE (p_institute_id IS NULL OR cq.institute_id = p_institute_id)
          AND (v_view_all OR cq.assigned_to = p_actor_id)
          AND (
              (v_tab = 'ARCHIVED' AND cq.is_archived = TRUE)
              OR (v_tab <> 'ARCHIVED' AND (v_include_archived OR cq.is_archived = FALSE))
          )
          AND (
              v_tab = 'ARCHIVED'
              OR v_tab = 'ALL' AND NOT cq.is_spam AND cq.status <> 'Spam'
              OR v_tab = 'NEW' AND NOT cq.is_spam AND cq.status IN ('New', 'Pending')
              OR v_tab = 'ASSIGNED_TO_ME' AND NOT cq.is_spam AND cq.assigned_to = p_actor_id
              OR v_tab = 'IN_PROGRESS' AND NOT cq.is_spam AND cq.status IN ('Assigned', 'In Progress', 'Reopened')
              OR v_tab = 'WAITING' AND NOT cq.is_spam AND cq.status = 'Waiting for Response'
              OR v_tab = 'RESOLVED' AND cq.status IN ('Resolved', 'Closed')
              OR v_tab = 'SPAM' AND (cq.is_spam OR cq.status = 'Spam')
              OR v_tab = 'OVERDUE' AND NOT cq.is_spam AND cq.status NOT IN ('Resolved', 'Closed') AND cq.resolution_due_at < NOW()
              OR v_tab = 'UNASSIGNED' AND NOT cq.is_spam AND cq.assigned_to IS NULL AND cq.status NOT IN ('Resolved', 'Closed')
          )
          AND (v_status IS NULL OR LOWER(cq.status) = LOWER(v_status))
          AND (v_priority IS NULL OR LOWER(cq.priority) = LOWER(v_priority))
          AND (v_category IS NULL OR UPPER(COALESCE(cq.category_code, '')) = v_category)
          AND (v_dept IS NULL OR UPPER(COALESCE(cq.department_code, '')) = v_dept)
          AND (v_campus_id IS NULL OR cq.campus_id = v_campus_id)
          AND (v_channel IS NULL OR LOWER(COALESCE(cq.source_channel, '')) = LOWER(v_channel))
          AND (v_assigned_to IS NULL OR (
                (v_assigned_to = 'UNASSIGNED' AND cq.assigned_to IS NULL)
                OR (v_assigned_to = 'ME' AND cq.assigned_to = p_actor_id)
                OR (cq.assigned_to::TEXT = v_assigned_to)
          ))
          AND (v_date_from IS NULL OR cq.created_at >= v_date_from)
          AND (v_date_to IS NULL OR cq.created_at <= v_date_to)
          AND (v_search IS NULL OR (
                cq.full_name ILIKE ('%' || v_search || '%')
                OR cq.email ILIKE ('%' || v_search || '%')
                OR COALESCE(cq.mobile_number, '') ILIKE ('%' || v_search || '%')
                OR COALESCE(cq.reference_number, '') ILIKE ('%' || v_search || '%')
                OR cq.subject ILIKE ('%' || v_search || '%')
                OR cq.message ILIKE ('%' || v_search || '%')
          ))
    ),
    sla_filtered AS (
        SELECT * FROM filtered
        WHERE (v_sla_status IS NULL OR LOWER(computed_sla_status) = LOWER(v_sla_status))
    ),
    numbered AS (
        SELECT *, COUNT(*) OVER() AS total_cnt
        FROM sla_filtered
        ORDER BY
            CASE WHEN v_sort_by = 'full_name' AND v_sort_order = 'asc' THEN LOWER(COALESCE(full_name, '')) END ASC NULLS LAST,
            CASE WHEN v_sort_by = 'full_name' AND v_sort_order = 'desc' THEN LOWER(COALESCE(full_name, '')) END DESC NULLS LAST,
            CASE WHEN v_sort_by = 'subject' AND v_sort_order = 'asc' THEN LOWER(COALESCE(subject, '')) END ASC NULLS LAST,
            CASE WHEN v_sort_by = 'subject' AND v_sort_order = 'desc' THEN LOWER(COALESCE(subject, '')) END DESC NULLS LAST,
            CASE WHEN v_sort_by IN ('department', 'department_code', 'department_label') AND v_sort_order = 'asc' THEN LOWER(COALESCE(department_label, department_code, '')) END ASC NULLS LAST,
            CASE WHEN v_sort_by IN ('department', 'department_code', 'department_label') AND v_sort_order = 'desc' THEN LOWER(COALESCE(department_label, department_code, '')) END DESC NULLS LAST,
            CASE WHEN v_sort_by IN ('assigned_to', 'assignee', 'assignee_display') AND v_sort_order = 'asc' THEN LOWER(COALESCE(assignee_display, '')) END ASC NULLS LAST,
            CASE WHEN v_sort_by IN ('assigned_to', 'assignee', 'assignee_display') AND v_sort_order = 'desc' THEN LOWER(COALESCE(assignee_display, '')) END DESC NULLS LAST,
            CASE WHEN v_sort_by = 'priority' AND v_sort_order = 'asc' THEN (CASE priority WHEN 'Urgent' THEN 4 WHEN 'High' THEN 3 WHEN 'Medium' THEN 2 ELSE 1 END) END ASC NULLS LAST,
            CASE WHEN v_sort_by = 'priority' AND v_sort_order = 'desc' THEN (CASE priority WHEN 'Urgent' THEN 4 WHEN 'High' THEN 3 WHEN 'Medium' THEN 2 ELSE 1 END) END DESC NULLS LAST,
            CASE WHEN v_sort_by = 'status' AND v_sort_order = 'asc' THEN LOWER(COALESCE(status, '')) END ASC NULLS LAST,
            CASE WHEN v_sort_by = 'status' AND v_sort_order = 'desc' THEN LOWER(COALESCE(status, '')) END DESC NULLS LAST,
            CASE WHEN v_sort_by IN ('sla', 'sla_status') AND v_sort_order = 'asc' THEN LOWER(COALESCE(computed_sla_status, '')) END ASC NULLS LAST,
            CASE WHEN v_sort_by IN ('sla', 'sla_status') AND v_sort_order = 'desc' THEN LOWER(COALESCE(computed_sla_status, '')) END DESC NULLS LAST,
            CASE WHEN v_sort_by IN ('channel', 'source_channel') AND v_sort_order = 'asc' THEN LOWER(COALESCE(source_channel, '')) END ASC NULLS LAST,
            CASE WHEN v_sort_by IN ('channel', 'source_channel') AND v_sort_order = 'desc' THEN LOWER(COALESCE(source_channel, '')) END DESC NULLS LAST,
            CASE WHEN v_sort_by IN ('updated_at', 'last_updated') AND v_sort_order = 'asc' THEN COALESCE(updated_at, created_at) END ASC NULLS LAST,
            CASE WHEN v_sort_by IN ('updated_at', 'last_updated') AND v_sort_order = 'desc' THEN COALESCE(updated_at, created_at) END DESC NULLS LAST,
            CASE WHEN v_sort_by = 'created_at' AND v_sort_order = 'asc' THEN created_at END ASC,
            created_at DESC
        LIMIT v_page_size OFFSET v_offset
    )
    SELECT
        COALESCE(MAX(total_cnt), 0),
        COALESCE(jsonb_agg(row_to_json(numbered)), '[]'::jsonb)
    INTO v_total, v_rows
    FROM numbered;

    RETURN jsonb_build_object(
        'success', TRUE,
        'kpis', v_kpis,
        'data', v_rows,
        'total', v_total,
        'page', v_page,
        'page_size', v_page_size
    );
END;
$function$;

-- Upgrade sp_get_teams_directory so ARCHIVED teams can be listed and counted
CREATE OR REPLACE FUNCTION public.sp_get_teams_directory(p_institute_id uuid, p_sprint_id uuid DEFAULT NULL::uuid, p_status character varying DEFAULT 'ALL'::character varying, p_department character varying DEFAULT 'ALL'::character varying, p_search character varying DEFAULT NULL::character varying, p_sort_by character varying DEFAULT 'NAME_ASC'::character varying, p_limit integer DEFAULT 10, p_offset integer DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_sprint UUID := p_sprint_id;
    v_sprint_row RECORD;
    v_sprint_days INT := 14;
    v_working_days INT := 10;
    v_total_teams INT := 0;
    v_total_members INT := 0;
    v_total_capacity NUMERIC(10,2) := 0.0;
    v_total_allocated NUMERIC(10,2) := 0.0;
    v_avg_utilization NUMERIC(5,2) := 0.0;
    v_active_teams INT := 0;
    v_inactive_teams INT := 0;
    v_archived_teams INT := 0;
    v_teams_json JSONB := '[]'::jsonb;
    v_kpis_json JSONB;
    v_total_filtered INT := 0;
    v_status_up TEXT := UPPER(COALESCE(NULLIF(TRIM(p_status), ''), 'ALL'));
BEGIN
    IF v_sprint IS NULL THEN
        SELECT id INTO v_sprint FROM public.work_sprints
        WHERE institute_id = p_institute_id AND status = 'ACTIVE' AND COALESCE(is_archived, FALSE) = FALSE
        ORDER BY start_date DESC LIMIT 1;

        IF v_sprint IS NULL THEN
            SELECT id INTO v_sprint FROM public.work_sprints
            WHERE institute_id = p_institute_id AND COALESCE(is_archived, FALSE) = FALSE
            ORDER BY start_date DESC LIMIT 1;
        END IF;
    END IF;

    SELECT s.*,
           COALESCE(GREATEST(1, (s.end_date - s.start_date + 1)), 14) AS calc_duration_days
    INTO v_sprint_row
    FROM public.work_sprints s
    WHERE s.id = v_sprint;

    IF v_sprint_row.calc_duration_days IS NOT NULL THEN
        v_sprint_days := v_sprint_row.calc_duration_days;
        v_working_days := GREATEST(1, ROUND(v_sprint_days * 5.0 / 7.0)::INT);
    END IF;

    SELECT
        COUNT(t.id) FILTER (WHERE COALESCE(t.status, 'ACTIVE') <> 'ARCHIVED'),
        COALESCE(COUNT(t.id) FILTER (WHERE t.is_active = TRUE AND t.status = 'ACTIVE'), 0),
        COALESCE(COUNT(t.id) FILTER (WHERE (t.is_active = FALSE OR t.status <> 'ACTIVE') AND COALESCE(t.status, 'ACTIVE') <> 'ARCHIVED'), 0),
        COALESCE(COUNT(t.id) FILTER (WHERE t.status = 'ARCHIVED'), 0)
    INTO v_total_teams, v_active_teams, v_inactive_teams, v_archived_teams
    FROM public.work_teams t
    WHERE t.institute_id = p_institute_id;

    SELECT COUNT(wtm.id) INTO v_total_members
    FROM public.work_team_members wtm
    JOIN public.work_teams t ON t.id = wtm.team_id
    WHERE t.institute_id = p_institute_id AND t.status <> 'ARCHIVED';

    WITH team_calc AS (
        SELECT
            t.id AS team_id,
            COALESCE(SUM(
                COALESCE(
                    smc.override_value,
                    smc.available_hours,
                    GREATEST(0.0, (COALESCE(smc.working_days, v_working_days) - COALESCE(smc.days_off, 0.0)) * COALESCE(smc.daily_working_hours, wtm.daily_hours, 8.0)),
                    wtm.capacity_hours,
                    80.0
                )
            ), t.default_capacity_hours, 0.0) AS team_cap,
            COALESCE((
                SELECT SUM(COALESCE(wi.estimated_hours, 0.0))
                FROM public.work_items wi
                JOIN public.work_item_assignees wia ON wia.work_item_id = wi.id
                JOIN public.work_team_members wtm2 ON wtm2.user_id = wia.user_id AND wtm2.team_id = t.id
                WHERE wi.sprint_id = v_sprint
                  AND COALESCE(wi.is_archived, FALSE) = FALSE
            ), 0.0) AS team_plan
        FROM public.work_teams t
        LEFT JOIN public.work_team_members wtm ON wtm.team_id = t.id
        LEFT JOIN public.sprint_member_capacities smc
               ON smc.sprint_id = v_sprint
              AND (smc.team_id = t.id OR smc.team_id IS NULL)
              AND smc.user_id = wtm.user_id
        WHERE t.institute_id = p_institute_id AND t.is_active = TRUE AND t.status = 'ACTIVE'
        GROUP BY t.id, t.default_capacity_hours
    )
    SELECT COALESCE(SUM(team_cap), 0.0), COALESCE(SUM(team_plan), 0.0)
    INTO v_total_capacity, v_total_allocated
    FROM team_calc;

    IF v_total_capacity > 0 THEN
        v_avg_utilization := ROUND((v_total_allocated / v_total_capacity) * 100.0, 1);
    ELSE
        v_avg_utilization := 0.0;
    END IF;

    v_kpis_json := jsonb_build_object(
        'total_teams', v_total_teams,
        'total_members', v_total_members,
        'total_capacity_hours', v_total_capacity,
        'allocated_work_hours', v_total_allocated,
        'capacity_utilization_pct', v_avg_utilization,
        'active_teams', v_active_teams,
        'inactive_teams', v_inactive_teams,
        'archived_teams', v_archived_teams
    );

    SELECT COUNT(*) INTO v_total_filtered
    FROM public.work_teams t
    LEFT JOIN public.profiles p ON p.id = t.lead_id
    WHERE t.institute_id = p_institute_id
      AND (
          (v_status_up = 'ARCHIVED' AND t.status = 'ARCHIVED')
          OR (v_status_up = 'ALL_INCL_ARCHIVED')
          OR (v_status_up NOT IN ('ARCHIVED', 'ALL_INCL_ARCHIVED') AND COALESCE(t.status, 'ACTIVE') <> 'ARCHIVED'
              AND (v_status_up = 'ALL' OR (v_status_up = 'ACTIVE' AND t.is_active = TRUE AND t.status = 'ACTIVE') OR (v_status_up = 'INACTIVE' AND (t.is_active = FALSE OR t.status = 'INACTIVE'))))
      )
      AND (p_department IS NULL OR p_department = 'ALL' OR t.department ILIKE '%' || p_department || '%')
      AND (p_search IS NULL OR p_search = '' OR (
          t.name ILIKE '%' || p_search || '%' OR
          t.team_key ILIKE '%' || p_search || '%' OR
          t.department ILIKE '%' || p_search || '%' OR
          p.full_name ILIKE '%' || p_search || '%' OR
          p.email ILIKE '%' || p_search || '%'
      ));

    WITH filtered_teams AS (
        SELECT
            t.id,
            t.name,
            t.team_key,
            t.department,
            t.description,
            t.icon,
            t.color,
            t.is_active,
            t.status,
            t.tags,
            t.goal,
            t.created_at,
            t.updated_at,
            p.id AS lead_id,
            p.full_name AS lead_name,
            p.email AS lead_email,
            p.avatar_url AS lead_avatar,
            COALESCE(SUM(
                COALESCE(
                    smc.override_value,
                    smc.available_hours,
                    GREATEST(0.0, (COALESCE(smc.working_days, v_working_days) - COALESCE(smc.days_off, 0.0)) * COALESCE(smc.daily_working_hours, wtm.daily_hours, 8.0)),
                    wtm.capacity_hours,
                    80.0
                )
            ), t.default_capacity_hours, 0.0) AS capacity_hours,
            COALESCE((
                SELECT SUM(COALESCE(wi.estimated_hours, 0.0))
                FROM public.work_items wi
                JOIN public.work_item_assignees wia ON wia.work_item_id = wi.id
                JOIN public.work_team_members wtm2 ON wtm2.user_id = wia.user_id AND wtm2.team_id = t.id
                WHERE wi.sprint_id = v_sprint
                  AND COALESCE(wi.is_archived, FALSE) = FALSE
            ), 0.0) AS planned_hours,
            COUNT(wtm.id) AS member_count,
            (
                SELECT jsonb_agg(
                    jsonb_build_object(
                        'id', mem_p.id,
                        'name', mem_p.full_name,
                        'email', mem_p.email,
                        'avatar_url', mem_p.avatar_url,
                        'role', COALESCE(mem_m.role, mem_p.role, 'Member'),
                        'is_lead', COALESCE(mem_m.is_lead, FALSE)
                    ) ORDER BY mem_m.is_lead DESC, mem_p.full_name ASC
                )
                FROM public.work_team_members mem_m
                JOIN public.profiles mem_p ON mem_p.id = mem_m.user_id
                WHERE mem_m.team_id = t.id
            ) AS members_json
        FROM public.work_teams t
        LEFT JOIN public.profiles p ON p.id = t.lead_id
        LEFT JOIN public.work_team_members wtm ON wtm.team_id = t.id
        LEFT JOIN public.sprint_member_capacities smc
               ON smc.sprint_id = v_sprint
              AND (smc.team_id = t.id OR smc.team_id IS NULL)
              AND smc.user_id = wtm.user_id
        WHERE t.institute_id = p_institute_id
          AND (
              (v_status_up = 'ARCHIVED' AND t.status = 'ARCHIVED')
              OR (v_status_up = 'ALL_INCL_ARCHIVED')
              OR (v_status_up NOT IN ('ARCHIVED', 'ALL_INCL_ARCHIVED') AND COALESCE(t.status, 'ACTIVE') <> 'ARCHIVED'
                  AND (v_status_up = 'ALL' OR (v_status_up = 'ACTIVE' AND t.is_active = TRUE AND t.status = 'ACTIVE') OR (v_status_up = 'INACTIVE' AND (t.is_active = FALSE OR t.status = 'INACTIVE'))))
          )
          AND (p_department IS NULL OR p_department = 'ALL' OR t.department ILIKE '%' || p_department || '%')
          AND (p_search IS NULL OR p_search = '' OR (
              t.name ILIKE '%' || p_search || '%' OR
              t.team_key ILIKE '%' || p_search || '%' OR
              t.department ILIKE '%' || p_search || '%' OR
              p.full_name ILIKE '%' || p_search || '%' OR
              p.email ILIKE '%' || p_search || '%'
          ))
        GROUP BY t.id, p.id, p.full_name, p.email, p.avatar_url
        ORDER BY
            CASE WHEN p_sort_by = 'NAME_ASC' THEN LOWER(t.name) END ASC,
            CASE WHEN p_sort_by = 'NAME_DESC' THEN LOWER(t.name) END DESC,
            CASE WHEN p_sort_by = 'CODE_ASC' THEN LOWER(COALESCE(t.team_key, '')) END ASC,
            CASE WHEN p_sort_by = 'CODE_DESC' THEN LOWER(COALESCE(t.team_key, '')) END DESC,
            CASE WHEN p_sort_by = 'DEPT_ASC' THEN LOWER(COALESCE(t.department, '')) END ASC,
            CASE WHEN p_sort_by = 'DEPT_DESC' THEN LOWER(COALESCE(t.department, '')) END DESC,
            CASE WHEN p_sort_by = 'MEMBERS_ASC' THEN COUNT(wtm.id) END ASC,
            CASE WHEN p_sort_by = 'MEMBERS_DESC' THEN COUNT(wtm.id) END DESC,
            CASE WHEN p_sort_by = 'STATUS_ASC' THEN LOWER(COALESCE(t.status, 'ACTIVE')) END ASC,
            CASE WHEN p_sort_by = 'STATUS_DESC' THEN LOWER(COALESCE(t.status, 'ACTIVE')) END DESC,
            CASE WHEN p_sort_by = 'CREATED_DESC' THEN t.created_at END DESC,
            t.created_at DESC, t.id ASC
        LIMIT p_limit OFFSET p_offset
    )
    SELECT COALESCE(jsonb_agg(
        jsonb_build_object(
            'id', ft.id,
            'name', ft.name,
            'team_key', ft.team_key,
            'department', ft.department,
            'description', ft.description,
            'icon', ft.icon,
            'color', ft.color,
            'is_active', ft.is_active,
            'status', ft.status,
            'tags', COALESCE(ft.tags, ARRAY[]::TEXT[]),
            'goal', COALESCE(ft.goal, ''),
            'created_at', ft.created_at,
            'updated_at', ft.updated_at,
            'lead', jsonb_build_object(
                'id', ft.lead_id,
                'name', COALESCE(ft.lead_name, 'Unassigned'),
                'email', ft.lead_email,
                'avatar_url', ft.lead_avatar
            ),
            'member_count', ft.member_count,
            'members', COALESCE(ft.members_json, '[]'::jsonb),
            'capacity_hours', ft.capacity_hours,
            'planned_hours', ft.planned_hours,
            'remaining_hours', GREATEST(0.0, ft.capacity_hours - ft.planned_hours),
            'utilization_pct', CASE WHEN ft.capacity_hours > 0 THEN ROUND((ft.planned_hours / ft.capacity_hours) * 100.0, 1) ELSE 0.0 END
        )
    ), '[]'::jsonb) INTO v_teams_json
    FROM filtered_teams ft;

    RETURN jsonb_build_object(
        'success', TRUE,
        'sprint_id', v_sprint,
        'sprint_name', v_sprint_row.name,
        'kpis', v_kpis_json,
        'total_count', v_total_filtered,
        'teams', v_teams_json
    );
END;
$function$;

-- Restore stored procedures for Work Management Teams & Sprints and HR Policies/Documents
CREATE OR REPLACE FUNCTION public.fn_work_restore_team(p_institute_id uuid, p_team_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
    v_name TEXT;
BEGIN
    UPDATE public.work_teams
    SET is_active = TRUE,
        status = 'ACTIVE',
        updated_at = NOW()
    WHERE id = p_team_id AND institute_id = p_institute_id
    RETURNING name INTO v_name;

    IF v_name IS NULL THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Archived team not found');
    END IF;
    RETURN jsonb_build_object('success', TRUE, 'id', p_team_id, 'name', v_name, 'status', 'ACTIVE');
END;
$function$;

CREATE OR REPLACE FUNCTION public.fn_work_restore_sprint(p_institute_id uuid, p_sprint_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
    v_name TEXT;
    v_status TEXT;
BEGIN
    UPDATE public.work_sprints
    SET is_archived = FALSE,
        deleted_at = NULL,
        status = CASE WHEN UPPER(COALESCE(status, '')) = 'ARCHIVED' THEN 'PLANNING' ELSE COALESCE(status, 'PLANNING') END,
        updated_at = NOW()
    WHERE id = p_sprint_id AND institute_id = p_institute_id
    RETURNING name, status INTO v_name, v_status;

    IF v_name IS NULL THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Archived sprint not found');
    END IF;
    RETURN jsonb_build_object('success', TRUE, 'id', p_sprint_id, 'name', v_name, 'status', v_status);
END;
$function$;

CREATE OR REPLACE FUNCTION public.fn_hr_restore_policy(p_institute_id uuid, p_policy_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
    v_title TEXT;
BEGIN
    UPDATE public.hr_policies
    SET is_deleted = FALSE,
        deleted_at = NULL,
        status = 'DRAFT',
        updated_at = NOW()
    WHERE id = p_policy_id AND institute_id = p_institute_id
    RETURNING title INTO v_title;

    IF v_title IS NULL THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Policy not found');
    END IF;
    RETURN jsonb_build_object('success', TRUE, 'id', p_policy_id, 'title', v_title, 'status', 'DRAFT');
END;
$function$;

CREATE OR REPLACE FUNCTION public.fn_hr_restore_document(p_institute_id uuid, p_document_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
    v_name TEXT;
BEGIN
    UPDATE public.hr_documents
    SET is_deleted = FALSE,
        is_archived = FALSE,
        deleted_at = NULL,
        status = 'ACTIVE',
        updated_at = NOW()
    WHERE id = p_document_id AND institute_id = p_institute_id
    RETURNING document_name INTO v_name;

    IF v_name IS NULL THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Document not found');
    END IF;
    RETURN jsonb_build_object('success', TRUE, 'id', p_document_id, 'document_name', v_name, 'status', 'ACTIVE');
END;
$function$;
