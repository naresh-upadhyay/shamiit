-- 017_domain_reclaim_and_soft_delete.sql
-- Release and reclaim custom domains when organizations are soft-deleted or
-- when previous domain bindings are deactivated/removed, without hardcoding.

-- 1. Clean up stale domain locks left behind by already soft-deleted / terminated orgs
DELETE FROM public.institute_domains d
WHERE NOT EXISTS (
    SELECT 1 FROM public.institutes s
    WHERE s.id = d.institute_id
      AND s.deleted_at IS NULL
      AND LOWER(COALESCE(s.subscription_status, 'active')) NOT IN ('terminated', 'cancelled', 'archived')
);

DELETE FROM public.partner_domains pd
WHERE NOT EXISTS (
    SELECT 1 FROM public.institutes s
    WHERE s.id = pd.partner_id
      AND s.deleted_at IS NULL
      AND LOWER(COALESCE(s.subscription_status, 'active')) NOT IN ('terminated', 'cancelled', 'archived')
);

UPDATE public.institutes
SET custom_domain = NULL, updated_at = NOW()
WHERE deleted_at IS NOT NULL AND custom_domain IS NOT NULL;

UPDATE public.master_partners mp
SET primary_domain = '',
    deleted_at = COALESCE(mp.deleted_at, s.deleted_at),
    updated_at = NOW()
FROM public.institutes s
WHERE mp.id = s.id
  AND s.deleted_at IS NOT NULL
  AND (mp.primary_domain <> '' OR mp.deleted_at IS NULL);

-- 2. Soft-delete must release custom domains immediately from both tables
CREATE OR REPLACE FUNCTION public.fn_platform_soft_delete_institute(
    p_institute_id uuid,
    p_actor_id uuid DEFAULT NULL::uuid
) RETURNS jsonb
    LANGUAGE plpgsql
AS $$
DECLARE
    v_hq_id UUID := '00000000-0000-0000-0000-000000000001'::uuid;
    v_name TEXT;
BEGIN
    IF p_institute_id IS NULL OR p_institute_id = v_hq_id THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Cannot delete SHAMIIT Corporate HQ');
    END IF;

    SELECT company_name INTO v_name
    FROM public.master_partners
    WHERE id = p_institute_id AND deleted_at IS NULL;

    IF v_name IS NULL THEN
        SELECT name INTO v_name
        FROM public.institutes
        WHERE id = p_institute_id AND deleted_at IS NULL;
    END IF;

    IF v_name IS NULL THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Partner not found');
    END IF;

    UPDATE public.institutes
    SET deleted_at = NOW(),
        subscription_status = 'cancelled',
        custom_domain = NULL,
        updated_at = NOW()
    WHERE id = p_institute_id;

    UPDATE public.master_partners
    SET status = 'terminated',
        primary_domain = '',
        deleted_at = COALESCE(deleted_at, NOW()),
        updated_at = NOW()
    WHERE id = p_institute_id;

    DELETE FROM public.institute_domains
    WHERE institute_id = p_institute_id;

    DELETE FROM public.partner_domains
    WHERE partner_id = p_institute_id;

    RETURN jsonb_build_object('success', TRUE, 'id', p_institute_id, 'name', v_name);
END;
$$;

-- 3. Allow binding any domain that is not actively claimed by another live non-deleted Partner
CREATE OR REPLACE FUNCTION public.fn_platform_domain_upsert(
    p_institute_id uuid,
    p_domain text,
    p_portal_type text DEFAULT 'partner'::text,
    p_is_primary boolean DEFAULT true,
    p_enforce_https boolean DEFAULT true,
    p_is_active boolean DEFAULT true,
    p_actor_id uuid DEFAULT NULL::uuid,
    p_domain_id uuid DEFAULT NULL::uuid
) RETURNS jsonb
    LANGUAGE plpgsql
AS $_$
DECLARE
    v_domain TEXT;
    v_portal TEXT;
    v_existing_id UUID;
    v_existing_institute UUID;
    v_existing_active BOOLEAN;
    v_owner_deleted TIMESTAMPTZ;
    v_owner_status TEXT;
    v_row JSONB;
    v_institute RECORD;
BEGIN
    IF p_institute_id = '00000000-0000-0000-0000-000000000001'::uuid THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Cannot bind a partner custom domain to Corporate HQ');
    END IF;

    SELECT id, name, institute_code, subscription_status
    INTO v_institute
    FROM public.institutes
    WHERE id = p_institute_id AND deleted_at IS NULL;

    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Partner tenant not found');
    END IF;

    v_domain := LOWER(TRIM(COALESCE(p_domain, '')));
    v_domain := REGEXP_REPLACE(v_domain, '^https?://', '', 'i');
    v_domain := SPLIT_PART(v_domain, '/', 1);
    v_domain := SPLIT_PART(v_domain, '?', 1);
    v_domain := REGEXP_REPLACE(v_domain, ':\d+$', '');
    v_domain := REGEXP_REPLACE(v_domain, '\.+$', '');

    IF v_domain = '' OR v_domain !~ '^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?(\.[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?)+$' THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Enter a valid domain (e.g. partners.acme.com)');
    END IF;

    v_portal := LOWER(TRIM(COALESCE(p_portal_type, 'partner')));
    IF v_portal IN ('partners_console', '') THEN
        v_portal := 'partner';
    END IF;
    IF v_portal NOT IN ('partner', 'admin', 'academic') THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'portal_type must be partner, admin, or academic');
    END IF;

    SELECT d.id, d.institute_id, d.is_active, s.deleted_at, LOWER(COALESCE(s.subscription_status, 'active'))
    INTO v_existing_id, v_existing_institute, v_existing_active, v_owner_deleted, v_owner_status
    FROM public.institute_domains d
    LEFT JOIN public.institutes s ON s.id = d.institute_id
    WHERE LOWER(TRIM(d.domain)) = v_domain
    LIMIT 1;

    IF v_existing_id IS NOT NULL AND v_existing_institute <> p_institute_id THEN
        IF COALESCE(v_existing_active, FALSE) IS TRUE
           AND v_owner_deleted IS NULL
           AND COALESCE(v_owner_status, 'active') NOT IN ('terminated', 'cancelled', 'archived') THEN
            RETURN jsonb_build_object(
                'success', FALSE,
                'status_code', 409,
                'error', format('Domain "%s" is already bound to another active Partner', v_domain)
            );
        END IF;

        -- Reclaim domain from soft-deleted, terminated, or deactivated previous owner
        DELETE FROM public.institute_domains WHERE id = v_existing_id;
        DELETE FROM public.partner_domains
        WHERE LOWER(TRIM(domain)) = v_domain AND partner_id <> p_institute_id;
        UPDATE public.institutes
        SET custom_domain = NULL, updated_at = NOW()
        WHERE id = v_existing_institute AND LOWER(TRIM(COALESCE(custom_domain, ''))) = v_domain;
        UPDATE public.master_partners
        SET primary_domain = '', updated_at = NOW()
        WHERE id = v_existing_institute AND LOWER(TRIM(COALESCE(primary_domain, ''))) = v_domain;
        v_existing_id := NULL;
        v_existing_institute := NULL;
    END IF;

    IF p_domain_id IS NOT NULL AND v_existing_id IS NOT NULL AND v_existing_id <> p_domain_id THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 409, 'error', format('Domain "%s" already exists', v_domain));
    END IF;

    IF COALESCE(p_is_primary, TRUE) THEN
        UPDATE public.institute_domains
        SET is_primary = FALSE,
            updated_by = p_actor_id,
            updated_at = NOW()
        WHERE institute_id = p_institute_id
          AND portal_type = v_portal
          AND is_primary = TRUE
          AND (p_domain_id IS NULL OR id <> p_domain_id)
          AND LOWER(TRIM(domain)) <> v_domain;
    END IF;

    IF p_domain_id IS NOT NULL THEN
        UPDATE public.institute_domains
        SET institute_id = p_institute_id,
            domain = v_domain,
            portal_type = v_portal,
            is_primary = COALESCE(p_is_primary, is_primary),
            enforce_https = COALESCE(p_enforce_https, enforce_https),
            is_active = COALESCE(p_is_active, is_active),
            dns_status = CASE WHEN domain <> v_domain THEN 'pending' ELSE dns_status END,
            tls_status = CASE WHEN domain <> v_domain THEN 'pending' ELSE tls_status END,
            updated_by = p_actor_id,
            updated_at = NOW()
        WHERE id = p_domain_id
        RETURNING to_jsonb(institute_domains.*) INTO v_row;

        IF v_row IS NULL THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Domain record not found');
        END IF;
    ELSIF v_existing_id IS NOT NULL THEN
        UPDATE public.institute_domains
        SET portal_type = v_portal,
            is_primary = COALESCE(p_is_primary, is_primary),
            enforce_https = COALESCE(p_enforce_https, enforce_https),
            is_active = COALESCE(p_is_active, is_active),
            updated_by = p_actor_id,
            updated_at = NOW()
        WHERE id = v_existing_id
        RETURNING to_jsonb(institute_domains.*) INTO v_row;
    ELSE
        INSERT INTO public.institute_domains (
            institute_id, domain, portal_type, is_primary, enforce_https, is_active, created_by, updated_by
        )
        VALUES (
            p_institute_id, v_domain, v_portal, COALESCE(p_is_primary, TRUE), COALESCE(p_enforce_https, TRUE), COALESCE(p_is_active, TRUE), p_actor_id, p_actor_id
        )
        RETURNING to_jsonb(institute_domains.*) INTO v_row;
    END IF;

    IF COALESCE(p_is_primary, TRUE) THEN
        UPDATE public.institutes SET custom_domain = v_domain, updated_at = NOW() WHERE id = p_institute_id;
        UPDATE public.master_partners SET primary_domain = v_domain, updated_at = NOW() WHERE id = p_institute_id;
    END IF;

    RETURN jsonb_build_object('success', TRUE, 'data', v_row);
END;
$_$;

-- 4. Availability check considers only active non-deleted domain bindings
CREATE OR REPLACE FUNCTION public.fn_platform_check_institute_availability(
    p_name text DEFAULT NULL::text,
    p_institute_code text DEFAULT NULL::text,
    p_custom_domain text DEFAULT NULL::text
) RETURNS jsonb
    LANGUAGE plpgsql STABLE
AS $$
DECLARE
    v_clean_name TEXT := NULLIF(TRIM(COALESCE(p_name, '')), '');
    v_clean_code TEXT := NULLIF(UPPER(TRIM(COALESCE(p_institute_code, ''))), '');
    v_clean_dom TEXT := NULLIF(LOWER(TRIM(COALESCE(p_custom_domain, ''))), '');
    v_slug TEXT;
    v_code_sug TEXT;
BEGIN
    v_slug := REGEXP_REPLACE(LOWER(COALESCE(v_clean_name, 'new-campus')), '[^a-z0-9]+', '-', 'g');
    v_slug := TRIM(BOTH '-' FROM v_slug);
    IF v_slug = '' THEN v_slug := 'new-campus'; END IF;

    v_code_sug := COALESCE(
        v_clean_code,
        'SCH-' || UPPER(SUBSTRING(REGEXP_REPLACE(COALESCE(v_clean_name, 'CAMPUS'), '[^A-Za-z0-9]', '', 'g') FROM 1 FOR 6))
    );

    RETURN jsonb_build_object(
        'name_available', CASE WHEN v_clean_name IS NULL THEN TRUE ELSE NOT EXISTS (
            SELECT 1 FROM public.institutes WHERE LOWER(TRIM(name)) = LOWER(v_clean_name) AND deleted_at IS NULL
        ) END,
        'code_available', CASE WHEN v_clean_code IS NULL THEN TRUE ELSE NOT EXISTS (
            SELECT 1 FROM public.institutes WHERE UPPER(TRIM(institute_code)) = v_clean_code AND deleted_at IS NULL
        ) END,
        'domain_available', CASE WHEN v_clean_dom IS NULL THEN TRUE ELSE NOT EXISTS (
            SELECT 1
            FROM public.institute_domains d
            JOIN public.institutes s ON s.id = d.institute_id
            WHERE LOWER(TRIM(d.domain)) = v_clean_dom
              AND d.is_active = TRUE
              AND s.deleted_at IS NULL
              AND LOWER(COALESCE(s.subscription_status, 'active')) NOT IN ('terminated', 'cancelled', 'archived')
        ) END,
        'suggested_code', v_code_sug,
        'suggested_domain', v_slug || '.edushamiit.in'
    );
END;
$$;

GRANT EXECUTE ON FUNCTION public.fn_platform_soft_delete_institute(uuid, uuid) TO postgres, service_role, authenticated, anon;
GRANT EXECUTE ON FUNCTION public.fn_platform_domain_upsert(uuid, text, text, boolean, boolean, boolean, uuid, uuid) TO postgres, service_role, authenticated, anon;
GRANT EXECUTE ON FUNCTION public.fn_platform_check_institute_availability(text, text, text) TO postgres, service_role, authenticated, anon;
