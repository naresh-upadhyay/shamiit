-- ============================================================================
-- Migration 016: Strict Dynamic Multi-Tenant Domain Lifecycle (No Stale Hosts)
-- ============================================================================
CREATE OR REPLACE FUNCTION public.fn_platform_domain_delete(p_domain_id uuid, p_actor_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
AS $function$
DECLARE
    v_deleted RECORD;
    v_next_domain TEXT;
BEGIN
    DELETE FROM public.institute_domains
    WHERE id = p_domain_id
    RETURNING id, institute_id, domain INTO v_deleted;

    IF NOT FOUND THEN
        DELETE FROM public.partner_domains
        WHERE id = p_domain_id
        RETURNING id, partner_id AS institute_id, domain INTO v_deleted;
        IF NOT FOUND THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Domain record not found');
        END IF;
    END IF;

    DELETE FROM public.partner_domains
    WHERE id = p_domain_id OR (partner_id = v_deleted.institute_id AND LOWER(TRIM(domain)) = LOWER(TRIM(v_deleted.domain)));

    DELETE FROM public.institute_domains
    WHERE institute_id = v_deleted.institute_id AND LOWER(TRIM(domain)) = LOWER(TRIM(v_deleted.domain));

    SELECT domain
    INTO v_next_domain
    FROM public.institute_domains
    WHERE institute_id = v_deleted.institute_id AND is_active = TRUE
    ORDER BY (CASE WHEN portal_type IN ('partner', 'admin') THEN 0 ELSE 1 END), is_primary DESC, created_at ASC
    LIMIT 1;

    UPDATE public.institutes
    SET custom_domain = v_next_domain,
        updated_at = NOW()
    WHERE id = v_deleted.institute_id;

    UPDATE public.master_partners
    SET primary_domain = COALESCE(v_next_domain, ''),
        updated_at = NOW()
    WHERE id = v_deleted.institute_id;

    RETURN jsonb_build_object(
        'success', TRUE,
        'deleted_id', v_deleted.id,
        'institute_id', v_deleted.institute_id,
        'domain', v_deleted.domain,
        'next_domain', v_next_domain
    );
END;
$function$;

CREATE OR REPLACE FUNCTION public.fn_public_resolve_domain_tenant(p_host text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
AS $function$
DECLARE
    v_host TEXT;
    v_rec RECORD;
    v_cfg JSONB;
BEGIN
    v_host := LOWER(TRIM(COALESCE(p_host, '')));
    v_host := REGEXP_REPLACE(v_host, '^https?://', '', 'i');
    v_host := SPLIT_PART(v_host, '/', 1);
    v_host := REGEXP_REPLACE(v_host, ':\d+$', '');
    v_host := REGEXP_REPLACE(v_host, '\.+$', '');

    IF v_host = '' THEN
        RETURN jsonb_build_object('matched', FALSE);
    END IF;

    SELECT
        d.id AS domain_id,
        d.domain,
        COALESCE(NULLIF(d.portal_type, ''), 'partner') AS portal_type,
        d.enforce_https,
        d.is_active,
        d.dns_status,
        d.tls_status,
        s.id AS institute_id,
        COALESCE(mp.id, s.id) AS partner_id,
        COALESCE(mp.company_name, s.name) AS company_name,
        COALESCE(mp.company_name, s.name) AS institute_name,
        COALESCE(mp.partner_code, s.institute_code) AS partner_code,
        COALESCE(mp.partner_code, s.institute_code) AS institute_code,
        s.logo_url,
        s.address,
        COALESCE(mp.owner_phone, s.phone) AS phone,
        COALESCE(mp.owner_email, s.institute_email) AS institute_email,
        COALESCE(mp.status, s.subscription_status) AS subscription_status,
        COALESCE(mp.branding_json, s.branding, '{}'::jsonb) AS branding,
        mp.max_institutes_quota,
        mp.max_students_quota,
        mp.revenue_share_pct,
        mp.region,
        (mp.id IS NOT NULL) AS is_partner
    INTO v_rec
    FROM public.institute_domains d
    JOIN public.institutes s ON s.id = d.institute_id
    LEFT JOIN public.master_partners mp ON mp.id = d.institute_id
    WHERE LOWER(TRIM(d.domain)) = v_host
      AND d.is_active = TRUE
      AND s.deleted_at IS NULL
      AND (mp.id IS NULL OR (mp.deleted_at IS NULL AND LOWER(COALESCE(mp.status, 'active')) NOT IN ('terminated', 'cancelled', 'archived', 'suspended')))
      AND LOWER(COALESCE(s.subscription_status, 'active')) NOT IN ('terminated', 'cancelled', 'archived', 'suspended')
      AND s.id <> '00000000-0000-0000-0000-000000000001'::uuid
    LIMIT 1;

    IF NOT FOUND THEN
        SELECT
            pd.id AS domain_id,
            pd.domain,
            'partner'::text AS portal_type,
            pd.enforce_https,
            pd.is_active,
            pd.dns_status,
            pd.tls_status,
            mp.id AS institute_id,
            mp.id AS partner_id,
            mp.company_name,
            mp.company_name AS institute_name,
            mp.partner_code,
            mp.partner_code AS institute_code,
            NULL::text AS logo_url,
            NULL::text AS address,
            mp.owner_phone AS phone,
            mp.owner_email AS institute_email,
            mp.status AS subscription_status,
            COALESCE(mp.branding_json, '{}'::jsonb) AS branding,
            mp.max_institutes_quota,
            mp.max_students_quota,
            mp.revenue_share_pct,
            mp.region,
            TRUE AS is_partner
        INTO v_rec
        FROM public.partner_domains pd
        JOIN public.master_partners mp ON mp.id = pd.partner_id AND mp.deleted_at IS NULL
        LEFT JOIN public.institutes s ON s.id = pd.partner_id
        WHERE LOWER(TRIM(pd.domain)) = v_host
          AND pd.is_active = TRUE
          AND LOWER(COALESCE(mp.status, 'active')) NOT IN ('terminated', 'cancelled', 'archived', 'suspended')
          AND (s.id IS NULL OR s.deleted_at IS NULL)
        LIMIT 1;
    END IF;

    IF NOT FOUND THEN
        RETURN jsonb_build_object('matched', FALSE);
    END IF;

    SELECT row_to_json(sc)::jsonb
    INTO v_cfg
    FROM public.system_configurations sc
    WHERE sc.institute_id = v_rec.institute_id
    LIMIT 1;

    RETURN jsonb_build_object(
        'matched', TRUE,
        'is_partner_domain', v_rec.is_partner,
        'domain_id', v_rec.domain_id,
        'domain', v_rec.domain,
        'portal_type', CASE WHEN v_rec.is_partner OR v_rec.portal_type IN ('partner', 'partners_console') THEN 'partner' ELSE v_rec.portal_type END,
        'enforce_https', v_rec.enforce_https,
        'is_active', v_rec.is_active,
        'dns_status', v_rec.dns_status,
        'tls_status', v_rec.tls_status,
        'partner_id', v_rec.partner_id,
        'partner_code', v_rec.partner_code,
        'company_name', v_rec.company_name,
        'max_institutes_quota', v_rec.max_institutes_quota,
        'max_students_quota', v_rec.max_students_quota,
        'revenue_share_pct', v_rec.revenue_share_pct,
        'region', v_rec.region,
        'institute_id', v_rec.institute_id,
        'institute_name', v_rec.institute_name,
        'institute_code', v_rec.institute_code,
        'logo_url', v_rec.logo_url,
        'address', v_rec.address,
        'phone', v_rec.phone,
        'institute_email', v_rec.institute_email,
        'subscription_status', v_rec.subscription_status,
        'branding', COALESCE(v_rec.branding, '{}'::jsonb),
        'system_config', COALESCE(v_cfg, '{}'::jsonb)
    );
END;
$function$;
