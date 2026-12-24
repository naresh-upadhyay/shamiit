-- 053_soft_delete_archive_restore_and_domain_isolation.sql
-- Purpose:
--   1. True soft-delete / archive + full restore/recovery for Partners & Institutes (zero hard deletion).
--   2. Strict 1:1 custom domain exclusivity across all non-deleted organizations, partners, and central domains.
--   3. Automatic domain release on archive (with historical preservation for safe recovery when unclaimed).

BEGIN;

-- 1. Columns for non-destructive archive & recovery
ALTER TABLE public.institutes
    ADD COLUMN IF NOT EXISTS archived_custom_domain TEXT,
    ADD COLUMN IF NOT EXISTS archived_status TEXT,
    ADD COLUMN IF NOT EXISTS deleted_by UUID;

ALTER TABLE public.master_partners
    ADD COLUMN IF NOT EXISTS archived_primary_domain TEXT,
    ADD COLUMN IF NOT EXISTS archived_status TEXT,
    ADD COLUMN IF NOT EXISTS deleted_by UUID;

ALTER TABLE public.central_organizations
    ADD COLUMN IF NOT EXISTS archived_status TEXT,
    ADD COLUMN IF NOT EXISTS deleted_by UUID;

-- 2. Allow 'archived' in status check constraints
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'master_partners_status_check') THEN
        ALTER TABLE public.master_partners DROP CONSTRAINT master_partners_status_check;
    END IF;
    ALTER TABLE public.master_partners
        ADD CONSTRAINT master_partners_status_check
        CHECK (status = ANY (ARRAY['pending_activation'::text, 'trial'::text, 'active'::text, 'suspended'::text, 'terminated'::text, 'archived'::text]));

    IF EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'partner_subscriptions_status_check') THEN
        ALTER TABLE public.partner_subscriptions DROP CONSTRAINT partner_subscriptions_status_check;
    END IF;
    ALTER TABLE public.partner_subscriptions
        ADD CONSTRAINT partner_subscriptions_status_check
        CHECK (status = ANY (ARRAY['trial'::text, 'active'::text, 'past_due'::text, 'cancelled'::text, 'suspended'::text, 'archived'::text]));

    IF EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'institute_subscriptions_status_check') THEN
        ALTER TABLE public.institute_subscriptions DROP CONSTRAINT institute_subscriptions_status_check;
    END IF;
    ALTER TABLE public.institute_subscriptions
        ADD CONSTRAINT institute_subscriptions_status_check
        CHECK (status = ANY (ARRAY['trial'::text, 'active'::text, 'grace_period'::text, 'expired'::text, 'suspended'::text, 'cancelled'::text, 'archived'::text]));
END $$;

-- 3. Normalized domain helper & strict 1:1 Master domain conflict check
CREATE OR REPLACE FUNCTION public.fn_assert_master_domain_available(
    p_domain TEXT,
    p_exclude_org_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
AS $$
DECLARE
    v_domain TEXT;
    v_conflict_name TEXT;
    v_conflict_id UUID;
    v_conflict_kind TEXT;
BEGIN
    v_domain := LOWER(TRIM(COALESCE(p_domain, '')));
    v_domain := REGEXP_REPLACE(v_domain, '^https?://', '', 'i');
    v_domain := SPLIT_PART(v_domain, '/', 1);
    v_domain := SPLIT_PART(v_domain, '?', 1);
    v_domain := REGEXP_REPLACE(v_domain, ':\d+$', '');
    v_domain := REGEXP_REPLACE(v_domain, '\.+$', '');

    IF v_domain = '' THEN
        RETURN jsonb_build_object('available', FALSE, 'error', 'Domain cannot be empty');
    END IF;

    IF v_domain !~ '^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?(\.[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?)+$' THEN
        RETURN jsonb_build_object('available', FALSE, 'error', 'Enter a valid domain (e.g. partners.acme.com)');
    END IF;

    -- Clean up orphaned/archived domain rows that belonged to already-deleted/archived entities
    DELETE FROM public.institute_domains d
    WHERE LOWER(TRIM(d.domain)) = v_domain
      AND (p_exclude_org_id IS NULL OR d.institute_id <> p_exclude_org_id)
      AND NOT EXISTS (
          SELECT 1 FROM public.institutes s
          WHERE s.id = d.institute_id
            AND s.deleted_at IS NULL
            AND LOWER(COALESCE(s.subscription_status, 'active')) NOT IN ('terminated', 'cancelled', 'archived')
      );

    DELETE FROM public.partner_domains pd
    WHERE LOWER(TRIM(pd.domain)) = v_domain
      AND (p_exclude_org_id IS NULL OR pd.partner_id <> p_exclude_org_id)
      AND NOT EXISTS (
          SELECT 1 FROM public.master_partners mp
          WHERE mp.id = pd.partner_id
            AND mp.deleted_at IS NULL
            AND LOWER(COALESCE(mp.status, 'active')) NOT IN ('terminated', 'cancelled', 'archived')
      );

    DELETE FROM public.central_organization_domains cod
    WHERE LOWER(TRIM(cod.domain)) = v_domain
      AND NOT EXISTS (
          SELECT 1 FROM public.central_organizations co
          WHERE co.id = cod.org_id
            AND co.deleted_at IS NULL
            AND LOWER(COALESCE(co.status, 'active')) NOT IN ('terminated', 'cancelled', 'archived')
      );

    -- 3a. Check active/non-deleted institute_domains (even if is_active=FALSE or org is suspended)
    SELECT s.id, COALESCE(mp.company_name, s.name), 'partner'
    INTO v_conflict_id, v_conflict_name, v_conflict_kind
    FROM public.institute_domains d
    JOIN public.institutes s ON s.id = d.institute_id
    LEFT JOIN public.master_partners mp ON mp.id = s.id AND mp.deleted_at IS NULL
    WHERE LOWER(TRIM(d.domain)) = v_domain
      AND s.deleted_at IS NULL
      AND LOWER(COALESCE(s.subscription_status, 'active')) NOT IN ('archived')
      AND (p_exclude_org_id IS NULL OR s.id <> p_exclude_org_id)
    LIMIT 1;

    IF v_conflict_id IS NOT NULL THEN
        RETURN jsonb_build_object(
            'available', FALSE,
            'conflict_id', v_conflict_id,
            'conflict_name', v_conflict_name,
            'conflict_kind', v_conflict_kind,
            'domain', v_domain,
            'error', format('Domain "%s" is already assigned to "%s"', v_domain, COALESCE(v_conflict_name, 'another organization'))
        );
    END IF;

    -- 3b. Check partner_domains / master_partners.primary_domain / institutes.custom_domain
    SELECT mp.id, mp.company_name, 'partner'
    INTO v_conflict_id, v_conflict_name, v_conflict_kind
    FROM public.master_partners mp
    LEFT JOIN public.partner_domains pd ON pd.partner_id = mp.id
    WHERE mp.deleted_at IS NULL
      AND LOWER(COALESCE(mp.status, 'active')) <> 'archived'
      AND (p_exclude_org_id IS NULL OR mp.id <> p_exclude_org_id)
      AND (
          LOWER(TRIM(COALESCE(mp.primary_domain, ''))) = v_domain
          OR LOWER(TRIM(COALESCE(pd.domain, ''))) = v_domain
      )
    LIMIT 1;

    IF v_conflict_id IS NOT NULL THEN
        RETURN jsonb_build_object(
            'available', FALSE,
            'conflict_id', v_conflict_id,
            'conflict_name', v_conflict_name,
            'conflict_kind', v_conflict_kind,
            'domain', v_domain,
            'error', format('Domain "%s" is already assigned to Partner "%s"', v_domain, COALESCE(v_conflict_name, 'another partner'))
        );
    END IF;

    SELECT s.id, s.name, 'institute'
    INTO v_conflict_id, v_conflict_name, v_conflict_kind
    FROM public.institutes s
    WHERE s.deleted_at IS NULL
      AND LOWER(COALESCE(s.subscription_status, 'active')) <> 'archived'
      AND (p_exclude_org_id IS NULL OR s.id <> p_exclude_org_id)
      AND LOWER(TRIM(COALESCE(s.custom_domain, ''))) = v_domain
    LIMIT 1;

    IF v_conflict_id IS NOT NULL THEN
        RETURN jsonb_build_object(
            'available', FALSE,
            'conflict_id', v_conflict_id,
            'conflict_name', v_conflict_name,
            'conflict_kind', v_conflict_kind,
            'domain', v_domain,
            'error', format('Domain "%s" is already assigned to "%s"', v_domain, COALESCE(v_conflict_name, 'another organization'))
        );
    END IF;

    -- 3c. Check central_organization_domains (including federated EduSHAMIIT institutes registered in Central Hub)
    SELECT co.id, co.name, LOWER(COALESCE(co.org_type, 'organization'))
    INTO v_conflict_id, v_conflict_name, v_conflict_kind
    FROM public.central_organization_domains cod
    JOIN public.central_organizations co ON co.id = cod.org_id
    WHERE LOWER(TRIM(cod.domain)) = v_domain
      AND co.deleted_at IS NULL
      AND LOWER(COALESCE(co.status, 'active')) <> 'archived'
      AND (
          p_exclude_org_id IS NULL
          OR (co.id <> p_exclude_org_id AND COALESCE(co.external_org_id, '00000000-0000-0000-0000-000000000000'::uuid) <> p_exclude_org_id)
      )
    LIMIT 1;

    IF v_conflict_id IS NOT NULL THEN
        RETURN jsonb_build_object(
            'available', FALSE,
            'conflict_id', v_conflict_id,
            'conflict_name', v_conflict_name,
            'conflict_kind', v_conflict_kind,
            'domain', v_domain,
            'error', format('Domain "%s" is already assigned in the identity directory to "%s"', v_domain, COALESCE(v_conflict_name, 'another organization'))
        );
    END IF;

    RETURN jsonb_build_object('available', TRUE, 'domain', v_domain);
END;
$$;

-- 4. Availability check updates
CREATE OR REPLACE FUNCTION public.fn_platform_check_institute_availability(
    p_name TEXT DEFAULT NULL::TEXT,
    p_institute_code TEXT DEFAULT NULL::TEXT,
    p_custom_domain TEXT DEFAULT NULL::TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
AS $$
DECLARE
    v_clean_name TEXT := NULLIF(TRIM(COALESCE(p_name, '')), '');
    v_clean_code TEXT := NULLIF(UPPER(TRIM(COALESCE(p_institute_code, ''))), '');
    v_clean_dom TEXT := NULLIF(LOWER(TRIM(COALESCE(p_custom_domain, ''))), '');
    v_slug TEXT;
    v_code_sug TEXT;
    v_dom_check JSONB := jsonb_build_object('available', TRUE);
BEGIN
    v_slug := REGEXP_REPLACE(LOWER(COALESCE(v_clean_name, 'new-campus')), '[^a-z0-9]+', '-', 'g');
    v_slug := TRIM(BOTH '-' FROM v_slug);
    IF v_slug = '' THEN v_slug := 'new-campus'; END IF;

    v_code_sug := COALESCE(
        v_clean_code,
        'SCH-' || UPPER(SUBSTRING(REGEXP_REPLACE(COALESCE(v_clean_name, 'CAMPUS'), '[^A-Za-z0-9]', '', 'g') FROM 1 FOR 6))
    );

    IF v_clean_dom IS NOT NULL THEN
        v_dom_check := public.fn_assert_master_domain_available(v_clean_dom, NULL);
    END IF;

    RETURN jsonb_build_object(
        'name_available', CASE WHEN v_clean_name IS NULL THEN TRUE ELSE NOT EXISTS (
            SELECT 1 FROM public.institutes WHERE LOWER(TRIM(name)) = LOWER(v_clean_name) AND deleted_at IS NULL
        ) END,
        'code_available', CASE WHEN v_clean_code IS NULL THEN TRUE ELSE NOT EXISTS (
            SELECT 1 FROM public.institutes WHERE UPPER(TRIM(institute_code)) = v_clean_code AND deleted_at IS NULL
        ) END,
        'domain_available', COALESCE((v_dom_check->>'available')::boolean, TRUE),
        'domain_conflict_message', v_dom_check->>'error',
        'suggested_code', v_code_sug,
        'suggested_domain', v_slug || '.shamiit.com'
    );
END;
$$;

-- 5. Strict 1:1 domain upsert
CREATE OR REPLACE FUNCTION public.fn_platform_domain_upsert(
    p_institute_id UUID,
    p_domain TEXT,
    p_portal_type TEXT DEFAULT 'partner'::TEXT,
    p_is_primary BOOLEAN DEFAULT TRUE,
    p_enforce_https BOOLEAN DEFAULT TRUE,
    p_is_active BOOLEAN DEFAULT TRUE,
    p_actor_id UUID DEFAULT NULL::UUID,
    p_domain_id UUID DEFAULT NULL::UUID
)
RETURNS JSONB
LANGUAGE plpgsql
AS $$
DECLARE
    v_domain TEXT;
    v_portal TEXT;
    v_existing_id UUID;
    v_dom_check JSONB;
    v_row JSONB;
    v_institute RECORD;
    v_profile_id UUID;
BEGIN
    SELECT id INTO v_profile_id FROM public.profiles WHERE id = p_actor_id OR user_id = p_actor_id::text LIMIT 1;
    IF p_institute_id = '00000000-0000-0000-0000-000000000001'::uuid THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Cannot bind a partner custom domain to Corporate HQ');
    END IF;

    SELECT id, name, institute_code, subscription_status
    INTO v_institute
    FROM public.institutes
    WHERE id = p_institute_id AND deleted_at IS NULL;

    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Partner tenant not found or is archived');
    END IF;

    v_dom_check := public.fn_assert_master_domain_available(p_domain, p_institute_id);
    IF COALESCE((v_dom_check->>'available')::boolean, FALSE) IS FALSE THEN
        RETURN jsonb_build_object(
            'success', FALSE,
            'status_code', CASE WHEN (v_dom_check->>'conflict_id') IS NOT NULL THEN 409 ELSE 400 END,
            'error', COALESCE(v_dom_check->>'error', 'Domain is unavailable')
        );
    END IF;
    v_domain := v_dom_check->>'domain';

    v_portal := LOWER(TRIM(COALESCE(p_portal_type, 'partner')));
    IF v_portal IN ('partners_console', '') THEN
        v_portal := 'partner';
    END IF;
    IF v_portal NOT IN ('partner', 'admin', 'academic') THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'portal_type must be partner, admin, or academic');
    END IF;

    SELECT id INTO v_existing_id
    FROM public.institute_domains
    WHERE LOWER(TRIM(domain)) = v_domain AND institute_id = p_institute_id
    LIMIT 1;

    IF p_domain_id IS NOT NULL AND v_existing_id IS NOT NULL AND v_existing_id <> p_domain_id THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 409, 'error', format('Domain "%s" already exists', v_domain));
    END IF;

    IF COALESCE(p_is_primary, TRUE) THEN
        UPDATE public.institute_domains
        SET is_primary = FALSE,
            updated_by = v_profile_id,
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
            dns_status = CASE WHEN LOWER(TRIM(domain)) <> v_domain THEN 'pending' ELSE dns_status END,
            tls_status = CASE WHEN LOWER(TRIM(domain)) <> v_domain THEN 'pending' ELSE tls_status END,
            last_error = CASE WHEN LOWER(TRIM(domain)) <> v_domain THEN NULL ELSE last_error END,
            verified_at = CASE WHEN LOWER(TRIM(domain)) <> v_domain THEN NULL ELSE verified_at END,
            last_checked_at = CASE WHEN LOWER(TRIM(domain)) <> v_domain THEN NULL ELSE last_checked_at END,
            last_resolved_ips = CASE WHEN LOWER(TRIM(domain)) <> v_domain THEN '[]'::jsonb ELSE last_resolved_ips END,
            last_resolved_cname = CASE WHEN LOWER(TRIM(domain)) <> v_domain THEN NULL ELSE last_resolved_cname END,
            updated_by = v_profile_id,
            updated_at = NOW()
        WHERE id = p_domain_id AND institute_id = p_institute_id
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
            updated_by = v_profile_id,
            updated_at = NOW()
        WHERE id = v_existing_id
        RETURNING to_jsonb(institute_domains.*) INTO v_row;
    ELSE
        INSERT INTO public.institute_domains (
            institute_id, domain, portal_type, is_primary, enforce_https, is_active, created_by, updated_by
        )
        VALUES (
            p_institute_id, v_domain, v_portal, COALESCE(p_is_primary, TRUE), COALESCE(p_enforce_https, TRUE), COALESCE(p_is_active, TRUE), v_profile_id, v_profile_id
        )
        RETURNING to_jsonb(institute_domains.*) INTO v_row;
    END IF;

    IF COALESCE(p_is_primary, TRUE) THEN
        UPDATE public.institutes SET custom_domain = v_domain, archived_custom_domain = v_domain, updated_at = NOW() WHERE id = p_institute_id;
        UPDATE public.master_partners SET primary_domain = v_domain, archived_primary_domain = v_domain, updated_at = NOW() WHERE id = p_institute_id;
    END IF;

    RETURN jsonb_build_object('success', TRUE, 'data', v_row);
END;
$$;

-- 6. Registration SP with strict domain check (including central & partner domains)
CREATE OR REPLACE FUNCTION public.fn_platform_register_institute_and_invite(
    p_name TEXT,
    p_institute_code TEXT,
    p_address TEXT,
    p_phone TEXT,
    p_institute_email TEXT,
    p_board TEXT,
    p_admin_name TEXT,
    p_admin_email TEXT,
    p_admin_phone TEXT,
    p_plan_code TEXT,
    p_billing_cycle TEXT,
    p_custom_domain TEXT,
    p_branding JSONB,
    p_academic_config JSONB,
    p_feature_overrides JSONB,
    p_invitation_token_hash TEXT,
    p_actor_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql
AS $$
DECLARE
    v_institute_id UUID := gen_random_uuid();
    v_plan RECORD;
    v_sub_id UUID;
    v_status TEXT;
    v_partner_status TEXT;
    v_period_end TIMESTAMPTZ;
    v_trial_end TIMESTAMPTZ := NULL;
    v_inv_id UUID;
    v_clean_code TEXT;
    v_clean_domain TEXT;
    v_clean_owner_email TEXT;
    v_dom_check JSONB;
    v_domain_res JSONB;
    v_ov JSONB;
    v_institutes_quota INT;
    v_students_quota INT;
    v_rev_share NUMERIC(5,2);
    v_monthly_fee NUMERIC(12,2);
    v_region TEXT;
    v_profile_id UUID;
BEGIN
    SELECT id INTO v_profile_id FROM public.profiles WHERE id = p_actor_id OR user_id = p_actor_id::text LIMIT 1;

    IF NULLIF(TRIM(p_name), '') IS NULL THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Partner company name is required');
    END IF;
    IF EXISTS (SELECT 1 FROM public.master_partners WHERE LOWER(TRIM(company_name)) = LOWER(TRIM(p_name)) AND deleted_at IS NULL) THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 409, 'error', 'A partner with this organization name already exists');
    END IF;

    v_clean_owner_email := LOWER(TRIM(COALESCE(p_admin_email, '')));
    IF v_clean_owner_email = '' OR v_clean_owner_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'A valid Partner Owner email address is required');
    END IF;

    v_clean_code := COALESCE(NULLIF(UPPER(TRIM(p_institute_code)), ''), 'PRT-' || UPPER(SUBSTRING(REPLACE(v_institute_id::text, '-', '') FROM 1 FOR 4)));
    IF EXISTS (SELECT 1 FROM public.master_partners WHERE UPPER(TRIM(partner_code)) = v_clean_code AND deleted_at IS NULL) THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 409, 'error', 'Partner code already exists');
    END IF;

    v_clean_domain := NULLIF(TRIM(COALESCE(p_custom_domain, '')), '');
    IF v_clean_domain IS NOT NULL THEN
        v_dom_check := public.fn_assert_master_domain_available(v_clean_domain, NULL);
        IF COALESCE((v_dom_check->>'available')::boolean, FALSE) IS FALSE THEN
            RETURN jsonb_build_object(
                'success', FALSE,
                'status_code', CASE WHEN (v_dom_check->>'conflict_id') IS NOT NULL THEN 409 ELSE 400 END,
                'error', COALESCE(v_dom_check->>'error', 'Domain is unavailable')
            );
        END IF;
        v_clean_domain := v_dom_check->>'domain';
    END IF;

    SELECT * INTO v_plan FROM public.subscription_plans WHERE LOWER(code) = LOWER(COALESCE(p_plan_code, 'growth_partner')) LIMIT 1;
    IF NOT FOUND THEN
        SELECT * INTO v_plan FROM public.subscription_plans WHERE COALESCE(plan_type, 'erp') = 'erp' AND is_active = TRUE ORDER BY sort_order LIMIT 1;
    END IF;

    IF LOWER(COALESCE(p_billing_cycle, 'trial')) = 'trial' THEN
        v_status := 'trial';
        v_partner_status := 'trial';
        v_trial_end := NOW() + make_interval(days => GREATEST(COALESCE(v_plan.trial_days, 14), 1));
        v_period_end := v_trial_end;
    ELSIF LOWER(p_billing_cycle) = 'monthly' THEN
        v_status := 'active';
        v_partner_status := 'active';
        v_period_end := NOW() + INTERVAL '30 days';
    ELSE
        v_status := 'active';
        v_partner_status := 'active';
        v_period_end := NOW() + INTERVAL '365 days';
    END IF;

    v_institutes_quota := GREATEST(COALESCE(NULLIF((p_academic_config->>'max_institutes_quota'), '')::int, v_plan.max_institutes, 25), 1);
    v_students_quota := GREATEST(COALESCE(NULLIF((p_academic_config->>'max_students_quota'), '')::int, v_plan.max_students, 15000), 100);
    v_rev_share := COALESCE(NULLIF((p_academic_config->>'revenue_share_pct'), '')::numeric, v_plan.default_revenue_share_pct, 15.0);
    v_monthly_fee := COALESCE(v_plan.price_per_month, 14999.0);
    v_region := COALESCE(NULLIF(TRIM(p_board), ''), 'IN-NORTH');

    INSERT INTO public.master_partners (
        id, partner_code, company_name, legal_name, owner_name, owner_email, owner_phone,
        primary_domain, archived_primary_domain, status, plan_code, billing_cycle,
        max_institutes_quota, max_students_quota, revenue_share_pct, monthly_base_fee,
        region, country, gst_number, branding_json, api_key_prefix
    ) VALUES (
        v_institute_id,
        v_clean_code,
        TRIM(p_name),
        COALESCE(NULLIF(TRIM(p_academic_config->>'legal_name'), ''), TRIM(p_name)),
        TRIM(p_admin_name),
        v_clean_owner_email,
        COALESCE(p_admin_phone, p_phone, ''),
        COALESCE(v_clean_domain, ''),
        v_clean_domain,
        v_partner_status,
        COALESCE(v_plan.code, 'growth_partner'),
        CASE WHEN LOWER(COALESCE(p_billing_cycle, 'trial')) = 'yearly' THEN 'annual' WHEN LOWER(COALESCE(p_billing_cycle, 'trial')) = 'trial' THEN 'trial' ELSE 'monthly' END,
        v_institutes_quota,
        v_students_quota,
        v_rev_share,
        v_monthly_fee,
        v_region,
        COALESCE(NULLIF(TRIM(p_academic_config->>'country'), ''), 'India'),
        COALESCE(TRIM(p_academic_config->>'gst_number'), ''),
        COALESCE(p_branding, '{}'::jsonb),
        'shmp_' || LOWER(SUBSTRING(REPLACE(v_institute_id::text, '-', '') FROM 1 FOR 8))
    )
    ON CONFLICT (id) DO NOTHING;

    UPDATE public.institutes
    SET address = p_address,
        phone = p_phone,
        board = v_region,
        institute_email = COALESCE(NULLIF(TRIM(p_institute_email), ''), v_clean_owner_email),
        custom_domain = v_clean_domain,
        archived_custom_domain = v_clean_domain,
        branding = COALESCE(p_branding, '{}'::jsonb),
        academic_config = COALESCE(p_academic_config, '{}'::jsonb),
        created_by = v_profile_id,
        activated_at = NOW()
    WHERE id = v_institute_id;

    INSERT INTO public.partner_subscriptions (
        partner_id, plan_code, status, monthly_fee, revenue_share_pct, current_period_start, current_period_end
    ) VALUES (
        v_institute_id, COALESCE(v_plan.code, 'growth_partner'), v_partner_status, v_monthly_fee, v_rev_share, NOW(), v_period_end
    );

    INSERT INTO public.institute_subscriptions (
        institute_id, plan_id, plan_code, billing_cycle, status,
        trial_starts_at, trial_ends_at, current_period_start, current_period_end,
        grace_period_days, unit_price, created_by
    )
    VALUES (
        v_institute_id, v_plan.id, COALESCE(v_plan.code, 'growth_partner'),
        COALESCE(LOWER(p_billing_cycle), 'trial'), v_status,
        CASE WHEN v_status = 'trial' THEN NOW() ELSE NULL END, v_trial_end,
        NOW(), v_period_end, COALESCE(v_plan.grace_period_days, 7),
        CASE WHEN LOWER(p_billing_cycle) = 'monthly' THEN COALESCE(v_plan.price_per_month, 0) ELSE COALESCE(v_plan.price_per_year, 0) END,
        p_actor_id
    )
    ON CONFLICT (institute_id) DO UPDATE SET plan_code = EXCLUDED.plan_code, status = EXCLUDED.status
    RETURNING id INTO v_sub_id;

    IF v_clean_domain IS NOT NULL THEN
        v_domain_res := public.fn_platform_domain_upsert(
            v_institute_id,
            v_clean_domain,
            'partner',
            TRUE,
            TRUE,
            TRUE,
            COALESCE(v_profile_id, p_actor_id),
            NULL
        );
        IF COALESCE((v_domain_res->>'success')::BOOLEAN, FALSE) IS FALSE THEN
            RETURN v_domain_res;
        END IF;
    END IF;

    INSERT INTO public.institute_storage_usage (institute_id, quota_mb)
    VALUES (v_institute_id, COALESCE(v_plan.max_storage_mb, 25600))
    ON CONFLICT (institute_id) DO NOTHING;

    IF p_feature_overrides IS NOT NULL AND jsonb_typeof(p_feature_overrides) = 'array' THEN
        FOR v_ov IN SELECT * FROM jsonb_array_elements(p_feature_overrides) LOOP
            INSERT INTO public.institute_feature_overrides (institute_id, feature_key, is_enabled, limit_override, reason, updated_by)
            VALUES (
                v_institute_id,
                v_ov->>'feature_key',
                (v_ov->>'is_enabled')::boolean,
                NULLIF(v_ov->>'limit_override', '')::int,
                COALESCE(v_ov->>'reason', 'Initial partner onboarding configuration'),
                p_actor_id
            )
            ON CONFLICT (institute_id, feature_key) DO UPDATE SET
                is_enabled = EXCLUDED.is_enabled,
                limit_override = EXCLUDED.limit_override;
        END LOOP;
    END IF;

    INSERT INTO public.partner_invitations (partner_id, email, full_name, phone, token_hash, expires_at)
    VALUES (v_institute_id, v_clean_owner_email, TRIM(p_admin_name), COALESCE(p_admin_phone, ''), p_invitation_token_hash, NOW() + INTERVAL '72 hours');

    INSERT INTO public.institute_admin_invitations (
        institute_id, email, full_name, phone, role_name, invitation_token_hash, expires_at, invited_by
    )
    VALUES (
        v_institute_id, v_clean_owner_email, TRIM(p_admin_name), p_admin_phone, 'partner_owner',
        p_invitation_token_hash, NOW() + INTERVAL '72 hours', p_actor_id
    )
    RETURNING id INTO v_inv_id;

    INSERT INTO public.subscription_events (institute_id, subscription_id, event_type, new_plan, new_status, actor_id, reason)
    VALUES (v_institute_id, v_sub_id, 'created', COALESCE(v_plan.code, 'growth_partner'), v_status, p_actor_id, 'Partner onboarded via SHAMIIT Master Control Plane');

    RETURN jsonb_build_object(
        'success', TRUE,
        'institute_id', v_institute_id,
        'partner_id', v_institute_id,
        'institute_code', v_clean_code,
        'partner_code', v_clean_code,
        'subscription_id', v_sub_id,
        'invitation_id', v_inv_id,
        'status', v_status
    );
END;
$$;

-- 7. Soft-Delete -> Archive (preserves all records & previous domain, releases live domain binding cleanly)
CREATE OR REPLACE FUNCTION public.fn_platform_soft_delete_institute(
    p_institute_id UUID,
    p_actor_id UUID DEFAULT NULL::UUID
)
RETURNS JSONB
LANGUAGE plpgsql
AS $$
DECLARE
    v_hq_id UUID := '00000000-0000-0000-0000-000000000001'::uuid;
    v_name TEXT;
    v_cur_inst_status TEXT;
    v_cur_mp_status TEXT;
    v_prev_domain TEXT;
    v_released_domains TEXT[];
    v_profile_id UUID;
BEGIN
    IF p_institute_id IS NULL OR p_institute_id = v_hq_id THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Cannot archive SHAMIIT Corporate HQ');
    END IF;
    SELECT id INTO v_profile_id FROM public.profiles WHERE id = p_actor_id OR user_id = p_actor_id::text LIMIT 1;

    SELECT
        COALESCE(mp.company_name, s.name),
        NULLIF(LOWER(TRIM(COALESCE(s.subscription_status, ''))), ''),
        NULLIF(LOWER(TRIM(COALESCE(mp.status, ''))), ''),
        COALESCE(
            NULLIF(TRIM(mp.primary_domain), ''),
            NULLIF(TRIM(s.custom_domain), ''),
            (SELECT d.domain FROM public.institute_domains d WHERE d.institute_id = p_institute_id ORDER BY d.is_primary DESC, d.created_at ASC LIMIT 1),
            (SELECT pd.domain FROM public.partner_domains pd WHERE pd.partner_id = p_institute_id ORDER BY pd.is_primary DESC, pd.created_at ASC LIMIT 1)
        )
    INTO v_name, v_cur_inst_status, v_cur_mp_status, v_prev_domain
    FROM public.institutes s
    FULL OUTER JOIN public.master_partners mp ON mp.id = s.id
    WHERE COALESCE(s.id, mp.id) = p_institute_id
      AND (s.deleted_at IS NULL OR mp.deleted_at IS NULL);

    IF v_name IS NULL THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Partner not found or already archived');
    END IF;

    SELECT COALESCE(array_agg(DISTINCT dom), ARRAY[]::TEXT[]) INTO v_released_domains
    FROM (
        SELECT domain AS dom FROM public.institute_domains WHERE institute_id = p_institute_id
        UNION ALL
        SELECT domain AS dom FROM public.partner_domains WHERE partner_id = p_institute_id
        UNION ALL
        SELECT custom_domain AS dom FROM public.institutes WHERE id = p_institute_id AND NULLIF(TRIM(custom_domain), '') IS NOT NULL
        UNION ALL
        SELECT primary_domain AS dom FROM public.master_partners WHERE id = p_institute_id AND NULLIF(TRIM(primary_domain), '') IS NOT NULL
    ) q
    WHERE NULLIF(TRIM(dom), '') IS NOT NULL;

    UPDATE public.institutes
    SET deleted_at = NOW(),
        deleted_by = p_actor_id,
        archived_status = COALESCE(NULLIF(v_cur_inst_status, 'archived'), archived_status, 'active'),
        archived_custom_domain = COALESCE(v_prev_domain, archived_custom_domain),
        subscription_status = 'archived',
        custom_domain = NULL,
        updated_by = v_profile_id,
        updated_at = NOW()
    WHERE id = p_institute_id;

    UPDATE public.master_partners
    SET status = 'archived',
        archived_status = COALESCE(NULLIF(v_cur_mp_status, 'archived'), archived_status, 'active'),
        archived_primary_domain = COALESCE(v_prev_domain, archived_primary_domain),
        primary_domain = '',
        deleted_at = NOW(),
        deleted_by = p_actor_id,
        updated_at = NOW()
    WHERE id = p_institute_id;

    UPDATE public.partner_subscriptions
    SET status = 'archived', updated_at = NOW()
    WHERE partner_id = p_institute_id AND LOWER(COALESCE(status, '')) <> 'archived';

    UPDATE public.institute_subscriptions
    SET status = 'archived', updated_at = NOW()
    WHERE institute_id = p_institute_id AND LOWER(COALESCE(status, '')) <> 'archived';

    UPDATE public.partner_invitations
    SET expires_at = LEAST(expires_at, NOW())
    WHERE partner_id = p_institute_id AND accepted_at IS NULL;

    UPDATE public.institute_admin_invitations
    SET status = 'revoked'
    WHERE institute_id = p_institute_id AND status = 'pending';

    UPDATE public.central_organizations
    SET deleted_at = NOW(),
        deleted_by = p_actor_id,
        archived_status = COALESCE(NULLIF(LOWER(status), 'archived'), archived_status, 'active'),
        status = 'archived',
        updated_at = NOW()
    WHERE id = p_institute_id OR external_org_id = p_institute_id;

    DELETE FROM public.central_organization_domains
    WHERE org_id IN (
        SELECT id FROM public.central_organizations
        WHERE id = p_institute_id OR external_org_id = p_institute_id
    );

    UPDATE public.central_identity_memberships
    SET status = 'suspended', updated_at = NOW()
    WHERE org_id IN (
        SELECT id FROM public.central_organizations
        WHERE id = p_institute_id OR external_org_id = p_institute_id
    );

    DELETE FROM public.central_sessions
    WHERE active_org_id IN (
        SELECT id FROM public.central_organizations
        WHERE id = p_institute_id OR external_org_id = p_institute_id
    );

    DELETE FROM public.institute_domains WHERE institute_id = p_institute_id;
    DELETE FROM public.partner_domains WHERE partner_id = p_institute_id;

    DELETE FROM public.user_active_sessions
    WHERE user_id IN (
        SELECT p.id FROM public.profiles p
        WHERE p.institute_id = p_institute_id
          AND NOT EXISTS (SELECT 1 FROM public.platform_users pu WHERE pu.id = p.id)
    );

    UPDATE public.profiles p
    SET status = 'Inactive', updated_at = NOW()
    WHERE p.institute_id = p_institute_id
      AND NOT EXISTS (SELECT 1 FROM public.platform_users pu WHERE pu.id = p.id);

    INSERT INTO public.subscription_events (institute_id, event_type, new_status, actor_id, reason)
    VALUES (p_institute_id, 'archived', 'archived', p_actor_id, 'Soft-deleted / archived via SHAMIIT Master Control Plane');

    RETURN jsonb_build_object(
        'success', TRUE,
        'id', p_institute_id,
        'name', v_name,
        'archived_domain', v_prev_domain,
        'released_domains', to_jsonb(v_released_domains)
    );
END;
$$;

-- 8. Full Restore / Recovery for accidentally deleted Partners & Institutes
CREATE OR REPLACE FUNCTION public.fn_platform_restore_institute(
    p_institute_id UUID,
    p_actor_id UUID DEFAULT NULL::UUID
)
RETURNS JSONB
LANGUAGE plpgsql
AS $$
DECLARE
    v_hq_id UUID := '00000000-0000-0000-0000-000000000001'::uuid;
    v_inst RECORD;
    v_mp RECORD;
    v_name TEXT;
    v_restore_status TEXT;
    v_prev_domain TEXT;
    v_restored_domain TEXT := NULL;
    v_domain_conflict BOOLEAN := FALSE;
    v_domain_conflict_error TEXT := NULL;
    v_dom_check JSONB;
    v_upsert_res JSONB;
    v_profile_id UUID;
BEGIN
    IF p_institute_id IS NULL OR p_institute_id = v_hq_id THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Cannot restore Corporate HQ');
    END IF;
    SELECT id INTO v_profile_id FROM public.profiles WHERE id = p_actor_id OR user_id = p_actor_id::text LIMIT 1;

    SELECT * INTO v_inst FROM public.institutes WHERE id = p_institute_id;
    SELECT * INTO v_mp FROM public.master_partners WHERE id = p_institute_id;

    IF v_inst.id IS NULL AND v_mp.id IS NULL THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Archived partner record not found');
    END IF;

    IF COALESCE(v_inst.deleted_at IS NULL AND LOWER(COALESCE(v_inst.subscription_status, '')) NOT IN ('archived', 'cancelled'), FALSE)
       AND COALESCE(v_mp.deleted_at IS NULL AND LOWER(COALESCE(v_mp.status, '')) NOT IN ('archived', 'terminated'), FALSE) THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 409, 'error', 'Partner is already active');
    END IF;

    v_name := COALESCE(v_mp.company_name, v_inst.name);
    v_restore_status := LOWER(COALESCE(
        NULLIF(v_mp.archived_status, ''),
        NULLIF(v_inst.archived_status, ''),
        'active'
    ));
    IF v_restore_status NOT IN ('active', 'trial', 'suspended') THEN
        v_restore_status := 'active';
    END IF;

    v_prev_domain := NULLIF(TRIM(COALESCE(
        NULLIF(v_mp.archived_primary_domain, ''),
        NULLIF(v_inst.archived_custom_domain, ''),
        NULLIF(v_mp.primary_domain, ''),
        NULLIF(v_inst.custom_domain, '')
    )), '');

    UPDATE public.institutes
    SET deleted_at = NULL,
        deleted_by = NULL,
        subscription_status = v_restore_status,
        custom_domain = NULL,
        updated_by = v_profile_id,
        updated_at = NOW()
    WHERE id = p_institute_id;

    UPDATE public.master_partners
    SET deleted_at = NULL,
        deleted_by = NULL,
        status = v_restore_status,
        primary_domain = '',
        updated_at = NOW()
    WHERE id = p_institute_id;

    UPDATE public.partner_subscriptions
    SET status = CASE WHEN v_restore_status = 'trial' THEN 'trial' ELSE 'active' END,
        updated_at = NOW()
    WHERE partner_id = p_institute_id;

    UPDATE public.institute_subscriptions
    SET status = CASE WHEN v_restore_status = 'trial' THEN 'trial' ELSE 'active' END,
        updated_at = NOW()
    WHERE institute_id = p_institute_id;

    UPDATE public.central_organizations
    SET deleted_at = NULL,
        deleted_by = NULL,
        status = v_restore_status,
        updated_at = NOW()
    WHERE id = p_institute_id OR external_org_id = p_institute_id;

    UPDATE public.central_identity_memberships
    SET status = 'active', updated_at = NOW()
    WHERE org_id IN (
        SELECT id FROM public.central_organizations
        WHERE id = p_institute_id OR external_org_id = p_institute_id
    )
      AND status = 'suspended';

    UPDATE public.profiles p
    SET status = 'Active', updated_at = NOW()
    WHERE p.institute_id = p_institute_id
      AND NOT EXISTS (SELECT 1 FROM public.platform_users pu WHERE pu.id = p.id);

    -- Safely re-attach previous domain ONLY if not claimed by another active org while archived
    IF v_prev_domain IS NOT NULL THEN
        v_dom_check := public.fn_assert_master_domain_available(v_prev_domain, p_institute_id);
        IF COALESCE((v_dom_check->>'available')::boolean, FALSE) IS TRUE THEN
            v_upsert_res := public.fn_platform_domain_upsert(
                p_institute_id,
                v_prev_domain,
                'partner',
                TRUE,
                TRUE,
                TRUE,
                p_actor_id,
                NULL
            );
            IF COALESCE((v_upsert_res->>'success')::boolean, FALSE) IS TRUE THEN
                v_restored_domain := v_dom_check->>'domain';
            ELSE
                v_domain_conflict := TRUE;
                v_domain_conflict_error := v_upsert_res->>'error';
            END IF;
        ELSE
            v_domain_conflict := TRUE;
            v_domain_conflict_error := v_dom_check->>'error';
        END IF;
    END IF;

    INSERT INTO public.subscription_events (institute_id, event_type, new_status, actor_id, reason)
    VALUES (
        p_institute_id,
        'restored',
        v_restore_status,
        p_actor_id,
        CASE
            WHEN v_domain_conflict THEN 'Restored from archive without previous domain (already reassigned elsewhere)'
            ELSE 'Restored from archive'
        END
    );

    RETURN jsonb_build_object(
        'success', TRUE,
        'id', p_institute_id,
        'partner_id', p_institute_id,
        'name', v_name,
        'status', v_restore_status,
        'restored_domain', v_restored_domain,
        'previous_domain', v_prev_domain,
        'domain_conflict_skipped', v_domain_conflict,
        'domain_conflict_reason', v_domain_conflict_error
    );
END;
$$;

-- 9. Update listing & detail SPs to expose Archived partners cleanly
CREATE OR REPLACE FUNCTION public.fn_platform_list_institutes(
    p_search TEXT DEFAULT NULL::TEXT,
    p_status TEXT DEFAULT NULL::TEXT,
    p_subscription_status TEXT DEFAULT NULL::TEXT,
    p_plan_code TEXT DEFAULT NULL::TEXT,
    p_reg_from TIMESTAMPTZ DEFAULT NULL::TIMESTAMPTZ,
    p_reg_to TIMESTAMPTZ DEFAULT NULL::TIMESTAMPTZ,
    p_sort_by TEXT DEFAULT 'created_at'::TEXT,
    p_sort_dir TEXT DEFAULT 'desc'::TEXT,
    p_page INTEGER DEFAULT 1,
    p_page_size INTEGER DEFAULT 20,
    p_actor_id UUID DEFAULT NULL::UUID,
    p_region TEXT DEFAULT NULL::TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SET search_path TO 'public'
AS $$
DECLARE
    v_all_institutes BOOLEAN := FALSE;
    v_offset INT := GREATEST(COALESCE(p_page, 1) - 1, 0) * GREATEST(COALESCE(p_page_size, 20), 1);
    v_limit INT := LEAST(GREATEST(COALESCE(p_page_size, 20), 1), 200);
    v_sb TEXT := COALESCE(NULLIF(LOWER(TRIM(COALESCE(p_sort_by, ''))), ''), 'created_at');
    v_sd TEXT := CASE WHEN LOWER(TRIM(COALESCE(p_sort_dir, 'desc'))) = 'asc' THEN 'asc' ELSE 'desc' END;
    v_req_status TEXT := LOWER(TRIM(COALESCE(NULLIF(p_status, ''), p_subscription_status, '')));
    v_want_archived BOOLEAN := (LOWER(TRIM(COALESCE(p_status, ''))) = 'archived' OR LOWER(TRIM(COALESCE(p_subscription_status, ''))) = 'archived');
    v_total BIGINT := 0;
    v_items JSONB := '[]'::jsonb;
BEGIN
    IF p_actor_id IS NOT NULL THEN
        SELECT COALESCE(all_institutes_scope, FALSE) INTO v_all_institutes
        FROM public.platform_users WHERE id = p_actor_id LIMIT 1;
    END IF;

    WITH scoped AS (
        SELECT
            s.id,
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
                WHEN s.deleted_at IS NOT NULL OR mp.deleted_at IS NOT NULL THEN 'archived'
                ELSE COALESCE(mp.status, ss.status, s.subscription_status, 'active')
            END AS status,
            (s.deleted_at IS NOT NULL OR mp.deleted_at IS NOT NULL) AS is_archived,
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
            COALESCE(mp.institutes_count_reported, 0) AS institutes_managed,
            COALESCE(mp.institutes_count_reported, 0) AS institutes_count_reported,
            COALESCE(mp.students_count_reported, 0) AS students_count_reported,
            GREATEST(
                COALESCE(mp.students_count_reported, 0),
                (SELECT COUNT(*) FROM public.profiles p WHERE p.institute_id = s.id AND LOWER(p.role) = 'student' AND NOT EXISTS (SELECT 1 FROM public.platform_users pu WHERE pu.id = p.id))
            ) AS students_count,
            GREATEST(
                COALESCE(mp.institutes_count_reported, 0),
                (SELECT COUNT(*) FROM public.profiles p WHERE p.institute_id = s.id AND LOWER(p.role) = 'teacher' AND NOT EXISTS (SELECT 1 FROM public.platform_users pu WHERE pu.id = p.id))
            ) AS teachers_count,
            GREATEST(
                COALESCE(mp.active_users_reported, 0),
                (SELECT COUNT(*) FROM public.profiles p WHERE p.institute_id = s.id AND NOT EXISTS (SELECT 1 FROM public.platform_users pu WHERE pu.id = p.id))
            ) AS total_users_count,
            COALESCE(mp.monthly_base_fee, ss.unit_price, sp.price_per_month, 0) AS monthly_base_fee,
            COALESCE(mp.revenue_share_pct, sp.default_revenue_share_pct, 15.0) AS revenue_share_pct,
            COALESCE(mp.health_score, 100) AS health_score,
            mp.last_heartbeat_at,
            COALESCE(mp.api_key_prefix, '') AS api_key_prefix,
            s.suspended_reason,
            s.suspended_at,
            COALESCE(mp.created_at, s.created_at) AS created_at,
            (SELECT COUNT(*) FROM public.institute_domains sd WHERE sd.institute_id = s.id AND sd.dns_status = 'verified') AS verified_domains_count,
            (SELECT COUNT(*) FROM public.institute_domains sd WHERE sd.institute_id = s.id) AS total_domains_count,
            COALESCE(su.file_storage_mb + su.db_size_mb, 0) AS storage_used_mb
        FROM public.institutes s
        LEFT JOIN public.master_partners mp ON mp.id = s.id
        LEFT JOIN public.institute_subscriptions ss ON ss.institute_id = s.id
        LEFT JOIN public.subscription_plans sp
            ON (ss.plan_id IS NOT NULL AND sp.id = ss.plan_id)
            OR (ss.plan_id IS NULL AND sp.code = COALESCE(mp.plan_code, ss.plan_code))
        LEFT JOIN public.institute_storage_usage su ON su.institute_id = s.id
        WHERE s.id <> '00000000-0000-0000-0000-000000000001'::uuid
          AND (
              (v_want_archived = TRUE AND (s.deleted_at IS NOT NULL OR mp.deleted_at IS NOT NULL OR LOWER(COALESCE(mp.status, s.subscription_status, '')) = 'archived'))
              OR (v_want_archived = FALSE AND s.deleted_at IS NULL AND (mp.id IS NULL OR mp.deleted_at IS NULL))
          )
          AND (
              v_all_institutes = TRUE
              OR p_actor_id IS NULL
              OR EXISTS (
                  SELECT 1 FROM public.platform_user_institute_scopes uss
                  WHERE uss.platform_user_id = p_actor_id AND uss.institute_id = s.id
              )
          )
          AND (
              NULLIF(TRIM(p_search), '') IS NULL
              OR COALESCE(mp.company_name, s.name) ILIKE '%' || TRIM(p_search) || '%'
              OR COALESCE(mp.partner_code, s.institute_code, '') ILIKE '%' || TRIM(p_search) || '%'
              OR COALESCE(mp.owner_email, s.owner_email, '') ILIKE '%' || TRIM(p_search) || '%'
              OR COALESCE(mp.primary_domain, s.custom_domain, mp.archived_primary_domain, s.archived_custom_domain, '') ILIKE '%' || TRIM(p_search) || '%'
          )
          AND (
              v_want_archived = TRUE
              OR NULLIF(TRIM(p_status), '') IS NULL
              OR LOWER(p_status) = 'all'
              OR LOWER(COALESCE(mp.status, ss.status, s.subscription_status, 'active')) = LOWER(p_status)
          )
          AND (
              v_want_archived = TRUE
              OR NULLIF(TRIM(p_subscription_status), '') IS NULL
              OR LOWER(p_subscription_status) = 'all'
              OR LOWER(COALESCE(mp.status, ss.status, s.subscription_status, 'active')) = LOWER(p_subscription_status)
          )
          AND (NULLIF(TRIM(p_plan_code), '') IS NULL OR LOWER(p_plan_code) = 'all' OR LOWER(COALESCE(mp.plan_code, ss.plan_code, s.subscription_tier, '')) = LOWER(p_plan_code))
          AND (NULLIF(TRIM(p_region), '') IS NULL OR LOWER(p_region) = 'all' OR LOWER(COALESCE(mp.region, s.board, 'IN-NORTH')) = LOWER(TRIM(p_region)))
          AND (p_reg_from IS NULL OR s.created_at >= p_reg_from)
          AND (p_reg_to IS NULL OR s.created_at <= p_reg_to)
    )
    SELECT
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
                    CASE WHEN v_sd = 'asc' AND v_sb IN ('students_count', 'students', 'students_count_reported') THEN COALESCE(students_count, 0) END ASC NULLS LAST,
                    CASE WHEN v_sd = 'desc' AND v_sb IN ('students_count', 'students', 'students_count_reported') THEN COALESCE(students_count, 0) END DESC NULLS LAST,
                    CASE WHEN v_sd = 'asc' AND v_sb IN ('owner_email', 'owner_name') THEN LOWER(COALESCE(NULLIF(TRIM(owner_email), ''), owner_name, '')) END ASC NULLS LAST,
                    CASE WHEN v_sd = 'desc' AND v_sb IN ('owner_email', 'owner_name') THEN LOWER(COALESCE(NULLIF(TRIM(owner_email), ''), owner_name, '')) END DESC NULLS LAST,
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
    INTO v_total, v_items;

    RETURN jsonb_build_object(
        'items', v_items,
        'total', v_total,
        'page', GREATEST(COALESCE(p_page, 1), 1),
        'page_size', v_limit
    );
END;
$$;

-- Also allow fn_platform_get_institute_detail to view archived partners & surface archived fields
CREATE OR REPLACE FUNCTION public.fn_platform_get_institute_detail(p_institute_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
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
    v_institute_rec RECORD;
    v_partner_rec RECORD;
BEGIN
    SELECT * INTO v_institute_rec FROM public.institutes WHERE id = p_institute_id;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('found', FALSE);
    END IF;
    SELECT * INTO v_partner_rec FROM public.master_partners WHERE id = p_institute_id;

    v_is_archived := (v_institute_rec.deleted_at IS NOT NULL OR (v_partner_rec.id IS NOT NULL AND v_partner_rec.deleted_at IS NOT NULL));

    v_partner := CASE WHEN v_partner_rec.id IS NOT NULL THEN row_to_json(v_partner_rec)::jsonb ELSE '{}'::jsonb END;
    v_institute := row_to_json(v_institute_rec)::jsonb || jsonb_build_object(
        'is_archived', v_is_archived,
        'archived_domain', COALESCE(NULLIF(v_partner_rec.archived_primary_domain, ''), v_institute_rec.archived_custom_domain)
    ) || CASE WHEN v_partner_rec.id IS NOT NULL THEN jsonb_build_object(
        'partner_code', v_partner_rec.partner_code,
        'company_name', v_partner_rec.company_name,
        'legal_name', v_partner_rec.legal_name,
        'gst_number', v_partner_rec.gst_number,
        'region', v_partner_rec.region,
        'country', v_partner_rec.country,
        'website', v_partner_rec.website,
        'primary_domain', v_partner_rec.primary_domain,
        'api_endpoint_url', v_partner_rec.api_endpoint_url,
        'api_key_prefix', v_partner_rec.api_key_prefix,
        'max_institutes_quota', v_partner_rec.max_institutes_quota,
        'max_students_quota', v_partner_rec.max_students_quota,
        'revenue_share_pct', v_partner_rec.revenue_share_pct,
        'monthly_base_fee', v_partner_rec.monthly_base_fee,
        'institutes_count_reported', v_partner_rec.institutes_count_reported,
        'students_count_reported', v_partner_rec.students_count_reported,
        'active_users_reported', v_partner_rec.active_users_reported,
        'health_score', v_partner_rec.health_score,
        'last_heartbeat_at', v_partner_rec.last_heartbeat_at
    ) ELSE '{}'::jsonb END;

    SELECT jsonb_build_object(
        'subscription', row_to_json(ss),
        'plan', row_to_json(sp)
    ) INTO v_sub
    FROM public.institute_subscriptions ss
    LEFT JOIN public.subscription_plans sp ON sp.id = ss.plan_id OR sp.code = ss.plan_code
    WHERE ss.institute_id = p_institute_id;

    v_students_cnt := COALESCE(v_partner_rec.students_count_reported, 0);
    v_teachers_cnt := COALESCE(v_partner_rec.institutes_count_reported, 0);
    v_parents_cnt := COALESCE(v_partner_rec.max_institutes_quota, 25);
    v_staff_cnt := COALESCE(v_partner_rec.active_users_reported, 0);

    SELECT jsonb_build_object(
        'students', v_students_cnt,
        'teachers', v_teachers_cnt,
        'institutes_managed', v_teachers_cnt,
        'max_institutes_quota', v_parents_cnt,
        'parents', v_parents_cnt,
        'staff', v_staff_cnt,
        'storage', COALESCE((SELECT row_to_json(su)::jsonb FROM public.institute_storage_usage su WHERE su.institute_id = p_institute_id), jsonb_build_object('file_storage_mb', 0, 'db_size_mb', 0, 'quota_mb', 25600)),
        'daily_metrics', COALESCE((
            SELECT jsonb_agg(row_to_json(m) ORDER BY m.metric_date DESC)
            FROM (SELECT * FROM public.institute_usage_metrics WHERE institute_id = p_institute_id ORDER BY metric_date DESC LIMIT 30) m
        ), '[]'::jsonb)
    ) INTO v_usage;

    SELECT COALESCE((
        SELECT jsonb_agg(row_to_json(d) ORDER BY d.is_primary DESC, d.created_at DESC)
        FROM (SELECT * FROM public.institute_domains WHERE institute_id = p_institute_id) d
    ), '[]'::jsonb) INTO v_domains;

    SELECT COALESCE((
        SELECT jsonb_agg(row_to_json(tl) ORDER BY tl.created_at DESC)
        FROM (SELECT * FROM public.partner_telemetry_logs WHERE partner_id = p_institute_id ORDER BY created_at DESC LIMIT 20) tl
    ), '[]'::jsonb) INTO v_telemetry;

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'feature_key', sf.feature_key,
        'feature_name', sf.feature_name,
        'category', sf.category,
        'value_type', sf.value_type,
        'plan_enabled', COALESCE(spf.is_enabled, FALSE),
        'plan_limit', spf.limit_value,
        'override_enabled', sfo.is_enabled,
        'override_limit', sfo.limit_override,
        'is_overridden', (sfo.id IS NOT NULL),
        'effective_enabled', COALESCE(sfo.is_enabled, spf.is_enabled, FALSE),
        'effective_limit', COALESCE(sfo.limit_override, spf.limit_value, sf.default_limit),
        'override_reason', sfo.reason,
        'override_expires_at', sfo.expires_at
    ) ORDER BY sf.display_order), '[]'::jsonb)
    INTO v_features
    FROM public.subscription_features sf
    LEFT JOIN public.institute_subscriptions ss ON ss.institute_id = p_institute_id
    LEFT JOIN public.subscription_plan_features spf ON spf.plan_id = ss.plan_id AND spf.feature_key = sf.feature_key
    LEFT JOIN public.institute_feature_overrides sfo ON sfo.institute_id = p_institute_id AND sfo.feature_key = sf.feature_key
        AND (sfo.expires_at IS NULL OR sfo.expires_at > NOW());

    SELECT COALESCE((SELECT row_to_json(sc)::jsonb FROM public.system_configurations sc WHERE sc.institute_id = p_institute_id LIMIT 1), '{}'::jsonb) INTO v_config;

    SELECT COALESCE((
        SELECT jsonb_agg(row_to_json(t) ORDER BY t.created_at DESC)
        FROM (SELECT id, ticket_code, subject, category, priority, status, escalation_level, created_at, updated_at FROM public.it_support_tickets WHERE institute_id = p_institute_id ORDER BY created_at DESC LIMIT 50) t
    ), '[]'::jsonb) INTO v_tickets;

    SELECT COALESCE((
        SELECT jsonb_agg(jsonb_build_object(
            'id', ssess.id,
            'session_code', ssess.session_code,
            'actor_name', pu.full_name,
            'actor_email', pu.email,
            'reason', ssess.reason,
            'status', ssess.status,
            'started_at', ssess.started_at,
            'expires_at', ssess.expires_at,
            'ended_at', ssess.ended_at
        ) ORDER BY ssess.created_at DESC)
        FROM public.support_sessions ssess
        JOIN public.platform_users pu ON pu.id = ssess.platform_user_id
        WHERE ssess.institute_id = p_institute_id
        LIMIT 30
    ), '[]'::jsonb) INTO v_access_history;

    SELECT COALESCE((
        SELECT jsonb_agg(jsonb_build_object(
            'agreement_id', sa.id,
            'agreement_code', sa.code,
            'title', sa.title,
            'agreement_type', sa.agreement_type,
            'is_mandatory', sa.is_mandatory,
            'version_id', av.id,
            'current_version', av.version_number,
            'accepted', (aa.id IS NOT NULL),
            'accepted_at', aa.accepted_at,
            'accepted_by_name', aa.accepted_by_name,
            'accepted_by_email', aa.accepted_by_email,
            'accepted_by_role', aa.accepted_by_role,
            'ip_address', aa.ip_address
        ) ORDER BY sa.is_mandatory DESC, sa.title)
        FROM public.institute_agreements sa
        LEFT JOIN public.agreement_versions av ON av.agreement_id = sa.id AND av.is_current = TRUE
        LEFT JOIN public.agreement_acceptances aa ON aa.institute_id = p_institute_id AND aa.agreement_id = sa.id AND aa.version_id = av.id
        WHERE sa.status = 'active'
    ), '[]'::jsonb) INTO v_agreements;

    SELECT jsonb_build_object(
        'storage', COALESCE((SELECT row_to_json(su)::jsonb FROM public.institute_storage_usage su WHERE su.institute_id = p_institute_id), '{}'::jsonb),
        'backups', COALESCE((SELECT jsonb_agg(row_to_json(b)) FROM (SELECT * FROM public.backup_records WHERE institute_id = p_institute_id OR scope = 'full_platform' ORDER BY created_at DESC LIMIT 15) b), '[]'::jsonb),
        'deletion_requests', COALESCE((SELECT jsonb_agg(row_to_json(dr)) FROM (SELECT * FROM public.data_deletion_requests WHERE institute_id = p_institute_id ORDER BY created_at DESC LIMIT 15) dr), '[]'::jsonb),
        'access_requests', COALESCE((SELECT jsonb_agg(row_to_json(ar)) FROM (SELECT * FROM public.data_access_requests WHERE institute_id = p_institute_id ORDER BY created_at DESC LIMIT 15) ar), '[]'::jsonb)
    ) INTO v_data_mgmt;

    SELECT COALESCE((
        SELECT jsonb_agg(row_to_json(inv) ORDER BY inv.created_at DESC)
        FROM (SELECT id, email, full_name, phone, role_name, status, expires_at, accepted_at, created_at FROM public.institute_admin_invitations WHERE institute_id = p_institute_id LIMIT 20) inv
    ), '[]'::jsonb) INTO v_invitations;

    SELECT COALESCE((
        SELECT jsonb_agg(row_to_json(si) ORDER BY si.created_at DESC)
        FROM (SELECT * FROM public.subscription_invoices WHERE institute_id = p_institute_id LIMIT 30) si
    ), '[]'::jsonb) INTO v_invoices;

    SELECT COALESCE((
        SELECT jsonb_agg(row_to_json(spay) ORDER BY spay.created_at DESC)
        FROM (SELECT * FROM public.subscription_payments WHERE institute_id = p_institute_id LIMIT 30) spay
    ), '[]'::jsonb) INTO v_payments;

    SELECT COALESCE((
        SELECT jsonb_agg(row_to_json(se) ORDER BY se.created_at DESC)
        FROM (SELECT * FROM public.subscription_events WHERE institute_id = p_institute_id ORDER BY created_at DESC LIMIT 25) se
    ), '[]'::jsonb) INTO v_sub_events;

    SELECT COALESCE((
        SELECT jsonb_agg(row_to_json(al) ORDER BY al.created_at DESC)
        FROM (
            SELECT id, user_email AS actor_email, event_type, module, action, resource, status, created_at
            FROM public.audit_logs
            WHERE institute_id = p_institute_id
            ORDER BY created_at DESC
            LIMIT 30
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

    v_has_domain := jsonb_array_length(v_domains) > 0 OR NULLIF(TRIM(COALESCE(v_institute_rec.custom_domain, '')), '') IS NOT NULL;
    v_has_admin_active := COALESCE(v_partner_rec.status, '') IN ('active', 'trial') OR EXISTS (
        SELECT 1 FROM public.institute_admin_invitations inv WHERE inv.institute_id = p_institute_id AND inv.status = 'accepted'
    );
    v_has_agreements := NOT EXISTS (
        SELECT 1 FROM public.institute_agreements sa
        JOIN public.agreement_versions av ON av.agreement_id = sa.id AND av.is_current = TRUE
        WHERE sa.is_mandatory = TRUE AND sa.status = 'active'
          AND NOT EXISTS (SELECT 1 FROM public.agreement_acceptances aa WHERE aa.institute_id = p_institute_id AND aa.agreement_id = sa.id AND aa.version_id = av.id)
    );
    v_has_active_plan := LOWER(COALESCE(v_institute_rec.subscription_status, '')) IN ('active', 'trial');
    v_has_users := (v_teachers_cnt + v_students_cnt) > 0;

    v_health_score := COALESCE(v_partner_rec.health_score, (
        (CASE WHEN v_has_active_plan THEN 30 ELSE 0 END)
        + (CASE WHEN v_has_admin_active THEN 25 ELSE 10 END)
        + (CASE WHEN v_has_agreements THEN 20 ELSE 10 END)
        + (CASE WHEN v_has_users THEN 15 ELSE 5 END)
        + (CASE WHEN v_has_domain THEN 10 ELSE 0 END)
    ));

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
        'is_archived', v_is_archived,
        'institute', v_institute,
        'partner', v_partner,
        'domains', v_domains,
        'telemetry_logs', v_telemetry,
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
        'onboarding_summary', v_onboarding
    );
END;
$$;

COMMIT;
