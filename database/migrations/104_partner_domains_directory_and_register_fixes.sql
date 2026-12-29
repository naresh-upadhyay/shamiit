-- ============================================================================
-- Migration 104: Partner Subdomain Normalization (*.shamiit.com, NO .saas./partner.),
-- Explicit Domain Owner Conflict Reporting, and Complete Public Partner Directory Sync
-- ============================================================================

BEGIN;

-- ----------------------------------------------------------------------------
-- 1. Strip wrong '.saas.' prefix from existing partner/institute domains -> *.shamiit.com
-- ----------------------------------------------------------------------------
UPDATE public.master_partners
SET primary_domain = REGEXP_REPLACE(LOWER(BTRIM(primary_domain)), '\.saas\.shamiit\.com$', '.shamiit.com'),
    updated_at = NOW()
WHERE LOWER(COALESCE(primary_domain, '')) ~ '\.saas\.shamiit\.com$';

UPDATE public.institutes
SET custom_domain = REGEXP_REPLACE(LOWER(BTRIM(custom_domain)), '\.saas\.shamiit\.com$', '.shamiit.com'),
    updated_at = NOW()
WHERE LOWER(COALESCE(custom_domain, '')) ~ '\.saas\.shamiit\.com$';

DO $$
DECLARE
    v_pd RECORD;
    v_target TEXT;
BEGIN
    FOR v_pd IN
        SELECT id, partner_id, domain
        FROM public.partner_domains
        WHERE LOWER(domain) ~ '\.saas\.shamiit\.com$'
    LOOP
        v_target := REGEXP_REPLACE(LOWER(BTRIM(v_pd.domain)), '\.saas\.shamiit\.com$', '.shamiit.com');
        IF NOT EXISTS (
            SELECT 1 FROM public.partner_domains
            WHERE LOWER(BTRIM(domain)) = v_target AND id <> v_pd.id
        ) THEN
            UPDATE public.partner_domains
            SET domain = v_target
            WHERE id = v_pd.id;
        END IF;
    END LOOP;
END $$;

DO $$
DECLARE
    v_id RECORD;
    v_target TEXT;
BEGIN
    FOR v_id IN
        SELECT id, institute_id, domain
        FROM public.institute_domains
        WHERE LOWER(domain) ~ '\.saas\.shamiit\.com$'
    LOOP
        v_target := REGEXP_REPLACE(LOWER(BTRIM(v_id.domain)), '\.saas\.shamiit\.com$', '.shamiit.com');
        IF NOT EXISTS (
            SELECT 1 FROM public.institute_domains
            WHERE LOWER(BTRIM(domain)) = v_target AND id <> v_id.id
        ) THEN
            UPDATE public.institute_domains
            SET domain = v_target, updated_at = NOW()
            WHERE id = v_id.id;
        END IF;
    END LOOP;
END $$;

DO $$
DECLARE
    v_cod RECORD;
    v_target TEXT;
BEGIN
    IF to_regclass('public.central_organizations') IS NOT NULL THEN
        UPDATE public.central_organizations
        SET primary_domain = REGEXP_REPLACE(LOWER(BTRIM(primary_domain)), '\.saas\.shamiit\.com$', '.shamiit.com'),
            updated_at = NOW()
        WHERE LOWER(COALESCE(primary_domain, '')) ~ '\.saas\.shamiit\.com$';
    END IF;
    IF to_regclass('public.central_organization_domains') IS NOT NULL THEN
        FOR v_cod IN
            SELECT id, domain
            FROM public.central_organization_domains
            WHERE LOWER(domain) ~ '\.saas\.shamiit\.com$'
        LOOP
            v_target := REGEXP_REPLACE(LOWER(BTRIM(v_cod.domain)), '\.saas\.shamiit\.com$', '.shamiit.com');
            IF NOT EXISTS (
                SELECT 1 FROM public.central_organization_domains
                WHERE LOWER(BTRIM(domain)) = v_target AND id <> v_cod.id
            ) THEN
                UPDATE public.central_organization_domains
                SET domain = v_target
                WHERE id = v_cod.id;
            END IF;
        END LOOP;
    END IF;
END $$;

-- ----------------------------------------------------------------------------
-- 2. fn_assert_master_domain_available: explicit conflict organization name + gateway check
-- ----------------------------------------------------------------------------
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
        RETURN jsonb_build_object('available', FALSE, 'error', 'Enter a valid domain (e.g. zenith-campus.shamiit.com)');
    END IF;

    -- Prune orphaned domain rows for already-deleted/archived entities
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

    IF to_regclass('public.central_organization_domains') IS NOT NULL THEN
        DELETE FROM public.central_organization_domains cod
        WHERE LOWER(TRIM(cod.domain)) = v_domain
          AND NOT EXISTS (
              SELECT 1 FROM public.central_organizations co
              WHERE co.id = cod.org_id
                AND co.deleted_at IS NULL
                AND LOWER(COALESCE(co.status, 'active')) NOT IN ('terminated', 'cancelled', 'archived')
          );
    END IF;

    -- Check active/non-deleted institute_domains
    SELECT s.id, COALESCE(NULLIF(BTRIM(mp.company_name), ''), s.name), 'partner'
    INTO v_conflict_id, v_conflict_name, v_conflict_kind
    FROM public.institute_domains d
    JOIN public.institutes s ON s.id = d.institute_id
    LEFT JOIN public.master_partners mp ON mp.id = s.id AND mp.deleted_at IS NULL
    WHERE LOWER(TRIM(d.domain)) = v_domain
      AND s.deleted_at IS NULL
      AND LOWER(COALESCE(s.subscription_status, 'active')) <> 'archived'
      AND (p_exclude_org_id IS NULL OR s.id <> p_exclude_org_id)
    LIMIT 1;

    IF v_conflict_id IS NOT NULL THEN
        RETURN jsonb_build_object(
            'available', FALSE,
            'conflict_id', v_conflict_id,
            'conflict_name', v_conflict_name,
            'conflict_kind', v_conflict_kind,
            'domain', v_domain,
            'error', format('Domain "%s" is already assigned to "%s".', v_domain, COALESCE(v_conflict_name, 'another organization'))
        );
    END IF;

    -- Check master_partners / partner_domains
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
            'error', format('Domain "%s" is already assigned to Partner "%s".', v_domain, COALESCE(v_conflict_name, 'another partner'))
        );
    END IF;

    -- Check institutes.custom_domain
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
            'error', format('Domain "%s" is already assigned to "%s".', v_domain, COALESCE(v_conflict_name, 'another organization'))
        );
    END IF;

    -- Check central_organization_domains
    IF to_regclass('public.central_organization_domains') IS NOT NULL THEN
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
                'error', format('Domain "%s" is already assigned to "%s".', v_domain, COALESCE(v_conflict_name, 'another organization'))
            );
        END IF;
    END IF;

    RETURN jsonb_build_object('available', TRUE, 'domain', v_domain);
END;
$$;

-- ----------------------------------------------------------------------------
-- 3. fn_platform_check_institute_availability: *.shamiit.com auto-slug & org conflict info
-- ----------------------------------------------------------------------------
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
    v_sug_dom TEXT;
    v_try INT := 0;
    v_dom_check JSONB := jsonb_build_object('available', TRUE);
    v_name_conflict TEXT;
    v_code_conflict TEXT;
BEGIN
    v_slug := REGEXP_REPLACE(LOWER(COALESCE(v_clean_name, 'new-domain')), '[^a-z0-9]+', '-', 'g');
    v_slug := TRIM(BOTH '-' FROM v_slug);
    IF v_slug = '' THEN v_slug := 'new-domain'; END IF;
    IF v_slug IN ('www', 'api', 'admin', 'master', 'platform', 'eduapi', 'panel', 'mail', 'cdn', 'static', 'edu', 'academic', 'partners') THEN
        v_slug := v_slug || '-org';
    END IF;

    v_code_sug := COALESCE(
        v_clean_code,
        'PRT-' || UPPER(SUBSTRING(REGEXP_REPLACE(COALESCE(v_clean_name, 'PARTNER'), '[^A-Za-z0-9]', '', 'g') FROM 1 FOR 6))
    );

    -- Pick first available <slug>.shamiit.com candidate cleanly (no partner. or .saas. prefix)
    v_sug_dom := v_slug || '.shamiit.com';
    WHILE v_try < 10 LOOP
        v_sug_dom := CASE WHEN v_try = 0 THEN v_slug || '.shamiit.com' ELSE v_slug || '-' || v_try::text || '.shamiit.com' END;
        IF COALESCE((public.fn_assert_master_domain_available(v_sug_dom, NULL)->>'available')::boolean, FALSE) IS TRUE THEN
            EXIT;
        END IF;
        v_try := v_try + 1;
    END LOOP;

    IF v_clean_dom IS NOT NULL THEN
        v_dom_check := public.fn_assert_master_domain_available(v_clean_dom, NULL);
    END IF;

    IF v_clean_name IS NOT NULL THEN
        SELECT COALESCE(NULLIF(BTRIM(mp.company_name), ''), s.name) INTO v_name_conflict
        FROM public.institutes s
        LEFT JOIN public.master_partners mp ON mp.id = s.id AND mp.deleted_at IS NULL
        WHERE LOWER(TRIM(COALESCE(mp.company_name, s.name))) = LOWER(v_clean_name) AND s.deleted_at IS NULL
        LIMIT 1;
    END IF;

    IF v_clean_code IS NOT NULL THEN
        SELECT COALESCE(NULLIF(BTRIM(mp.company_name), ''), s.name) INTO v_code_conflict
        FROM public.institutes s
        LEFT JOIN public.master_partners mp ON mp.id = s.id AND mp.deleted_at IS NULL
        WHERE UPPER(TRIM(COALESCE(mp.partner_code, s.institute_code))) = v_clean_code AND s.deleted_at IS NULL
        LIMIT 1;
    END IF;

    RETURN jsonb_build_object(
        'name_available', (v_name_conflict IS NULL),
        'name_conflict_name', v_name_conflict,
        'code_available', (v_code_conflict IS NULL),
        'code_conflict_name', v_code_conflict,
        'domain_available', COALESCE((v_dom_check->>'available')::boolean, TRUE),
        'domain_conflict_name', v_dom_check->>'conflict_name',
        'domain_conflict_message', v_dom_check->>'error',
        'suggested_code', v_code_sug,
        'suggested_domain', v_sug_dom
    );
END;
$$;

-- ----------------------------------------------------------------------------
-- 4. Sync partner invitations into institute_admin_invitations for Partner 360 visibility
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_partner_create_invitation(
    p_partner_id UUID,
    p_email TEXT,
    p_full_name TEXT,
    p_phone TEXT,
    p_token_hash TEXT
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_id UUID;
    v_clean_email TEXT := LOWER(BTRIM(p_email));
    v_clean_name TEXT := BTRIM(p_full_name);
    v_clean_phone TEXT := BTRIM(COALESCE(p_phone, ''));
BEGIN
    INSERT INTO public.partner_invitations (
        partner_id, email, full_name, phone, token_hash, expires_at
    ) VALUES (
        p_partner_id, v_clean_email, v_clean_name, v_clean_phone, p_token_hash, NOW() + INTERVAL '7 days'
    )
    RETURNING id INTO v_id;

    IF EXISTS (SELECT 1 FROM public.institutes WHERE id = p_partner_id) THEN
        INSERT INTO public.institute_admin_invitations (
            institute_id, email, full_name, phone, role_name, invitation_token_hash, status, expires_at
        ) VALUES (
            p_partner_id, v_clean_email, v_clean_name, v_clean_phone, 'admin', p_token_hash, 'pending', NOW() + INTERVAL '7 days'
        )
        ON CONFLICT DO NOTHING;
    END IF;

    RETURN v_id;
END;
$$;

-- ----------------------------------------------------------------------------
-- 5. Complete Partner Activation -> Partner Directory + Partner 360 Sync
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_activate_partner_from_application(
    p_app_id UUID,
    p_actor_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_app public.partner_applications%ROWTYPE;
    v_plan public.partner_plans%ROWTYPE;
    v_sub_plan public.subscription_plans%ROWTYPE;
    v_kyc public.partner_kyc_records%ROWTYPE;
    v_prereq JSONB := '{}'::jsonb;
    v_partner_id UUID;
    v_partner_code TEXT;
    v_license_key TEXT;
    v_company TEXT;
    v_owner TEXT;
    v_zone_id UUID;
    v_existing_paid BOOLEAN := FALSE;
    v_loan_approved BOOLEAN := FALSE;
    v_created_by_master UUID;
    v_full_address TEXT;
    v_sub_plan_code TEXT;
    v_sub_id UUID;
    v_unit_price NUMERIC(12,2);
    v_pay_rec public.partner_payments%ROWTYPE;
    v_region TEXT;
BEGIN
    SELECT * INTO v_app FROM public.partner_applications WHERE id = p_app_id AND deleted_at IS NULL FOR UPDATE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Partner application not found');
    END IF;

    SELECT config_value INTO v_prereq FROM public.partner_onboarding_configs WHERE config_key = 'activation_prerequisites' LIMIT 1;
    SELECT * INTO v_kyc FROM public.partner_kyc_records WHERE application_id = p_app_id LIMIT 1;

    -- Idempotency: if already activated and partner exists, return existing record cleanly
    IF v_app.status = 'ACTIVE' AND v_app.partner_id IS NOT NULL THEN
        SELECT license_key INTO v_license_key FROM public.partner_licenses WHERE partner_id = v_app.partner_id LIMIT 1;
        RETURN jsonb_build_object(
            'success', TRUE,
            'idempotent', TRUE,
            'partner_id', v_app.partner_id,
            'partner_code', v_app.partner_code,
            'license_key', COALESCE(v_license_key, ''),
            'status', 'ACTIVE',
            'activated_at', v_app.activated_at
        );
    END IF;

    IF COALESCE((v_prereq ->> 'require_email_verified')::boolean, TRUE) AND NOT v_app.email_verified THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Email verification prerequisite not completed');
    END IF;
    IF COALESCE((v_prereq ->> 'require_mobile_verified')::boolean, FALSE) AND NOT v_app.phone_verified THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Mobile OTP verification prerequisite not completed');
    END IF;
    IF COALESCE((v_prereq ->> 'require_agreement_accepted')::boolean, TRUE) AND (NOT v_app.terms_accepted OR NOT v_app.declarations_accepted) THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Partner terms and declarations not accepted');
    END IF;

    SELECT EXISTS (
        SELECT 1 FROM public.partner_payments
        WHERE application_id = p_app_id AND status = 'successful'
    ) INTO v_existing_paid;

    SELECT EXISTS (
        SELECT 1 FROM public.partner_loan_applications
        WHERE application_id = p_app_id AND status = 'APPROVED'
    ) INTO v_loan_approved;

    IF v_app.funding_type = 'self_funded' AND NOT v_existing_paid THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Verified self-funded payment is required before partner activation');
    END IF;
    IF v_app.funding_type = 'loan' AND NOT v_loan_approved AND NOT v_existing_paid THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Loan financing approval is required before partner activation');
    END IF;

    SELECT * INTO v_plan FROM public.partner_plans WHERE LOWER(code) = LOWER(v_app.plan_code) LIMIT 1;
    SELECT id INTO v_created_by_master FROM public.master_users WHERE id = p_actor_id LIMIT 1;
    v_company := COALESCE(NULLIF(BTRIM(v_app.legal_business_name), ''), NULLIF(BTRIM(v_app.full_name), ''), 'EduSHAMIIT Partner');
    v_owner := COALESCE(NULLIF(BTRIM(v_app.authorized_representative), ''), NULLIF(BTRIM(v_app.full_name), ''), v_company);
    v_region := COALESCE(NULLIF(BTRIM(v_app.zone_state), ''), NULLIF(BTRIM(v_app.state), ''), 'IN-NORTH');
    v_full_address := CONCAT_WS(', ',
        NULLIF(BTRIM(v_app.address), ''),
        NULLIF(BTRIM(COALESCE(NULLIF(v_app.city, ''), v_app.district)), ''),
        NULLIF(BTRIM(v_app.state), ''),
        NULLIF(BTRIM(v_app.country), ''),
        NULLIF(BTRIM(v_app.pincode), '')
    );

    -- Check if master_partners already exists for same owner email to keep idempotency
    SELECT id, partner_code INTO v_partner_id, v_partner_code
    FROM public.master_partners
    WHERE LOWER(owner_email) = LOWER(v_app.email) AND deleted_at IS NULL
    LIMIT 1;

    IF v_partner_id IS NULL THEN
        v_partner_code := COALESCE(
            NULLIF(v_app.partner_code, ''),
            'ESH-PART-' || to_char(NOW(), 'YYYY') || '-' || LPAD(((floor(random() * 9000) + 1000))::text, 4, '0')
        );
        INSERT INTO public.master_partners (
            partner_code, company_name, legal_name, owner_name, owner_email, owner_phone,
            status, plan_code, billing_cycle, max_institutes_quota, max_students_quota,
            revenue_share_pct, monthly_base_fee, region, country, gst_number,
            branding_json, created_by
        ) VALUES (
            v_partner_code,
            v_company,
            v_company,
            v_owner,
            LOWER(BTRIM(v_app.email)),
            BTRIM(v_app.phone),
            'active',
            COALESCE(v_plan.code, v_app.plan_code, 'edushamiit_premium'),
            CASE WHEN v_plan.billing_model = 'monthly' THEN 'monthly' ELSE 'annual' END,
            COALESCE(v_plan.max_institutes, 25),
            COALESCE(v_plan.max_students, 15000),
            COALESCE(v_plan.default_revenue_share_pct, 20.00),
            COALESCE(v_plan.monthly_fee, 4999.00),
            v_region,
            COALESCE(NULLIF(BTRIM(v_app.zone_country), ''), NULLIF(BTRIM(v_app.country), ''), 'India'),
            BTRIM(v_app.gstin),
            jsonb_build_object(
                'partner_tier', COALESCE(v_plan.plan_tier, 'premium'),
                'primary_color', '#7C3AED',
                'zone_summary', v_app.zone_summary,
                'application_code', v_app.application_code
            ),
            v_created_by_master
        )
        RETURNING id INTO v_partner_id;
    ELSE
        UPDATE public.master_partners
        SET status = 'active',
            plan_code = COALESCE(v_plan.code, plan_code),
            max_institutes_quota = GREATEST(max_institutes_quota, COALESCE(v_plan.max_institutes, 25)),
            max_students_quota = GREATEST(max_students_quota, COALESCE(v_plan.max_students, 15000)),
            region = COALESCE(NULLIF(region, ''), v_region),
            updated_at = NOW()
        WHERE id = v_partner_id;
    END IF;

    -- Enrich mirrored institutes row so Partner Directory & Partner 360 have complete metadata
    UPDATE public.institutes
    SET address = COALESCE(NULLIF(BTRIM(address), ''), v_full_address),
        phone = COALESCE(NULLIF(BTRIM(phone), ''), BTRIM(v_app.phone)),
        institute_email = COALESCE(NULLIF(BTRIM(institute_email), ''), LOWER(BTRIM(v_app.email))),
        board = COALESCE(NULLIF(BTRIM(board), ''), v_region),
        branding = COALESCE(branding, '{}'::jsonb) || jsonb_build_object(
            'primary_color', '#7C3AED',
            'partner_tier', COALESCE(v_plan.plan_tier, 'premium'),
            'application_code', v_app.application_code
        ),
        academic_config = COALESCE(academic_config, '{}'::jsonb) || jsonb_build_object(
            'legal_name', v_company,
            'gst_number', BTRIM(v_app.gstin),
            'udise_affiliation', BTRIM(v_app.gstin),
            'billing_email', LOWER(BTRIM(v_app.email)),
            'country', COALESCE(NULLIF(BTRIM(v_app.country), ''), 'India'),
            'region', v_region,
            'zone_summary', v_app.zone_summary,
            'max_institutes_quota', COALESCE(v_plan.max_institutes, 25),
            'max_students_quota', COALESCE(v_plan.max_students, 15000),
            'revenue_share_pct', COALESCE(v_plan.default_revenue_share_pct, 20.00),
            'academic_year', to_char(NOW(), 'YYYY') || '-' || LPAD(((EXTRACT(YEAR FROM NOW())::int + 1) % 100)::text, 2, '0')
        ),
        activated_at = COALESCE(activated_at, NOW()),
        updated_at = NOW()
    WHERE id = v_partner_id;

    -- Partner subscription + entitlements
    IF NOT EXISTS (SELECT 1 FROM public.partner_subscriptions WHERE partner_id = v_partner_id) THEN
        INSERT INTO public.partner_subscriptions (partner_id, plan_code, status, monthly_fee, revenue_share_pct, current_period_end)
        VALUES (
            v_partner_id,
            COALESCE(v_plan.code, 'edushamiit_premium'),
            'active',
            COALESCE(v_plan.monthly_fee, 0),
            COALESCE(v_plan.default_revenue_share_pct, 20.00),
            NOW() + INTERVAL '365 days'
        );
    END IF;

    -- Sync institute_subscriptions row for Partner 360 Subscription tab & KPIs
    v_sub_plan_code := CASE LOWER(COALESCE(v_plan.code, v_app.plan_code, ''))
        WHEN 'edushamiit_starter' THEN 'starter_partner'
        WHEN 'edushamiit_premium' THEN 'growth_partner'
        WHEN 'edushamiit_advance' THEN 'enterprise_partner'
        ELSE COALESCE(v_plan.code, v_app.plan_code, 'growth_partner')
    END;
    SELECT * INTO v_sub_plan FROM public.subscription_plans WHERE LOWER(code) = LOWER(v_sub_plan_code) LIMIT 1;
    IF NOT FOUND THEN
        SELECT * INTO v_sub_plan FROM public.subscription_plans WHERE is_active = TRUE ORDER BY sort_order ASC LIMIT 1;
    END IF;
    v_unit_price := COALESCE(v_plan.one_time_fee, v_plan.annual_fee, v_plan.monthly_fee, v_sub_plan.price_per_year, 0);

    INSERT INTO public.institute_subscriptions (
        institute_id, plan_id, plan_code, billing_cycle, status,
        current_period_start, current_period_end, grace_period_days, unit_price
    ) VALUES (
        v_partner_id, v_sub_plan.id, COALESCE(v_sub_plan.code, v_sub_plan_code),
        CASE WHEN v_plan.billing_model = 'monthly' THEN 'monthly' ELSE 'yearly' END,
        'active', NOW(), NOW() + INTERVAL '365 days', 7, v_unit_price
    )
    ON CONFLICT (institute_id) DO UPDATE SET
        plan_id = COALESCE(EXCLUDED.plan_id, public.institute_subscriptions.plan_id),
        plan_code = EXCLUDED.plan_code,
        status = 'active',
        unit_price = EXCLUDED.unit_price,
        updated_at = NOW()
    RETURNING id INTO v_sub_id;

    -- Ensure storage quota & default portal configuration rows exist
    INSERT INTO public.institute_storage_usage (institute_id, file_storage_mb, db_size_mb, quota_mb)
    VALUES (v_partner_id, 0, 0, 25600)
    ON CONFLICT (institute_id) DO NOTHING;

    INSERT INTO public.system_configurations (institute_id, system_name, system_title, contact_email, contact_phone, contact_address)
    VALUES (
        v_partner_id,
        v_company || ' Partner Portal',
        COALESCE(v_plan.name, 'EduSHAMIIT Partner Portal'),
        LOWER(BTRIM(v_app.email)),
        COALESCE(NULLIF(BTRIM(v_app.phone), ''), '+91 98765 43210'),
        COALESCE(NULLIF(v_full_address, ''), 'India')
    )
    ON CONFLICT DO NOTHING;

    INSERT INTO public.partner_module_entitlements (partner_id, module_key, enabled, max_seats)
    SELECT v_partner_id, m.val::text, TRUE, COALESCE(v_plan.max_students, 15000)
    FROM jsonb_array_elements_text(COALESCE(v_plan.product_access, '["edushamiit_erp"]'::jsonb)) AS m(val)
    ON CONFLICT (partner_id, module_key) DO UPDATE SET enabled = TRUE, updated_at = NOW();

    -- Signed Partner Agreement record + mandatory DPDP acceptances for Partner 360 Compliance tab
    INSERT INTO public.partner_agreements (partner_id, document_type, version, status, signed_by_name, signed_by_email, signed_at)
    VALUES (v_partner_id, 'EduSHAMIIT Authorized Partner Agreement', 'v2.0', 'signed', v_owner, LOWER(BTRIM(v_app.email)), COALESCE(v_app.consent_timestamp, NOW()));

    IF v_app.terms_accepted AND v_app.declarations_accepted THEN
        INSERT INTO public.agreement_acceptances (
            institute_id, agreement_id, version_id, accepted_by_name, accepted_by_email, accepted_by_role, accepted_at
        )
        SELECT v_partner_id, sa.id, av.id, v_owner, LOWER(BTRIM(v_app.email)), 'partner_owner', COALESCE(v_app.consent_timestamp, NOW())
        FROM public.institute_agreements sa
        JOIN public.agreement_versions av ON av.agreement_id = sa.id AND av.is_current = TRUE
        WHERE sa.status = 'active' AND sa.is_mandatory = TRUE
        ON CONFLICT DO NOTHING;
    END IF;

    -- Record onboarding payment in subscription_payments for Partner 360 billing view
    SELECT * INTO v_pay_rec
    FROM public.partner_payments
    WHERE application_id = p_app_id AND status = 'successful'
    ORDER BY COALESCE(paid_at, created_at) DESC
    LIMIT 1;
    IF v_pay_rec.id IS NOT NULL THEN
        INSERT INTO public.subscription_payments (
            institute_id, gateway, gateway_order_id, gateway_payment_id,
            idempotency_key, amount, currency, status, webhook_verified, created_at
        ) VALUES (
            v_partner_id,
            CASE LOWER(COALESCE(v_pay_rec.gateway_provider, v_pay_rec.gateway_name, 'razorpay'))
                WHEN 'zoho_payments' THEN 'zoho_payments'
                WHEN 'zoho' THEN 'zoho_payments'
                WHEN 'razorpay_smart_collect' THEN 'razorpay_smart_collect'
                WHEN 'smart_collect' THEN 'razorpay_smart_collect'
                WHEN 'upi' THEN 'upi'
                WHEN 'bank_transfer' THEN 'bank_transfer'
                ELSE 'razorpay'
            END,
            COALESCE(NULLIF(v_pay_rec.gateway_order_id, ''), v_pay_rec.transaction_ref),
            COALESCE(NULLIF(v_pay_rec.gateway_payment_id, ''), v_pay_rec.transaction_ref),
            'partner-pay:' || v_pay_rec.id::text,
            v_pay_rec.total_amount,
            COALESCE(NULLIF(v_pay_rec.currency, ''), 'INR'),
            'captured',
            TRUE,
            COALESCE(v_pay_rec.paid_at, v_pay_rec.created_at, NOW())
        )
        ON CONFLICT (idempotency_key) DO NOTHING;
    END IF;

    -- Partner License Key
    SELECT license_key INTO v_license_key FROM public.partner_licenses WHERE partner_id = v_partner_id LIMIT 1;
    IF v_license_key IS NULL THEN
        v_license_key := 'LIC-ESH-' || upper(substr(md5(v_partner_id::text || NOW()::text), 1, 10));
        INSERT INTO public.partner_licenses (license_key, partner_id, application_id, plan_code, plan_version, entitlements, status, expires_at)
        VALUES (
            v_license_key,
            v_partner_id,
            p_app_id,
            COALESCE(v_plan.code, v_app.plan_code, 'edushamiit_premium'),
            COALESCE(v_app.plan_version, 1),
            COALESCE(v_plan.limits_json, '{}'::jsonb) || jsonb_build_object('product_access', COALESCE(v_plan.product_access, '[]'::jsonb)),
            'active',
            NOW() + INTERVAL '365 days'
        );
    END IF;

    -- Assign Territory Zone if requested
    IF v_app.wants_dedicated_zone THEN
        v_zone_id := v_app.zone_id;
        IF v_zone_id IS NULL THEN
            INSERT INTO public.partner_zones (
                zone_code, zone_name, zone_type, country, state, district, city, pincode,
                coverage_radius_km, is_exclusive, availability_status, zone_surcharge,
                assigned_partner_id, assigned_application_id, created_by
            ) VALUES (
                'ZONE-' || upper(substr(md5(p_app_id::text), 1, 8)),
                COALESCE(NULLIF(v_app.zone_summary, ''), v_app.zone_state || ' ' || v_app.zone_pincode),
                v_app.zone_type,
                COALESCE(NULLIF(v_app.zone_country, ''), 'India'),
                COALESCE(v_app.zone_state, ''),
                COALESCE(v_app.zone_district, ''),
                COALESCE(v_app.zone_city, ''),
                COALESCE(v_app.zone_pincode, ''),
                COALESCE(v_app.coverage_radius_km, 50),
                COALESCE(v_plan.exclusive_zone_eligible, TRUE),
                'assigned',
                COALESCE(v_app.zone_surcharge, 0),
                v_partner_id,
                p_app_id,
                p_actor_id
            )
            ON CONFLICT (zone_code) DO UPDATE SET
                assigned_partner_id = v_partner_id,
                assigned_application_id = p_app_id,
                availability_status = 'assigned',
                updated_at = NOW()
            RETURNING id INTO v_zone_id;
        ELSE
            UPDATE public.partner_zones
            SET availability_status = 'assigned',
                assigned_partner_id = v_partner_id,
                assigned_application_id = p_app_id,
                updated_at = NOW()
            WHERE id = v_zone_id;
        END IF;

        IF NOT EXISTS (SELECT 1 FROM public.partner_zone_assignments WHERE zone_id = v_zone_id AND partner_id = v_partner_id AND status = 'active') THEN
            INSERT INTO public.partner_zone_assignments (zone_id, partner_id, application_id, is_exclusive, status, assigned_by)
            VALUES (v_zone_id, v_partner_id, p_app_id, COALESCE(v_plan.exclusive_zone_eligible, TRUE), 'active', p_actor_id);
        END IF;
    END IF;

    -- Link application & records
    UPDATE public.partner_kyc_records SET partner_id = v_partner_id, updated_at = NOW() WHERE application_id = p_app_id;
    UPDATE public.partner_documents SET partner_id = v_partner_id WHERE application_id = p_app_id;
    UPDATE public.partner_payments SET partner_id = v_partner_id, updated_at = NOW() WHERE application_id = p_app_id;
    UPDATE public.partner_loan_applications SET partner_id = v_partner_id, updated_at = NOW() WHERE application_id = p_app_id;

    UPDATE public.partner_applications
    SET status = 'ACTIVE',
        current_step = 5,
        partner_id = v_partner_id,
        partner_code = v_partner_code,
        activated_at = COALESCE(activated_at, NOW()),
        updated_at = NOW()
    WHERE id = p_app_id;

    INSERT INTO public.partner_status_history (application_id, previous_status, new_status, actor_id, actor_email, actor_role, reason, is_public)
    VALUES (p_app_id, v_app.status, 'ACTIVE', p_actor_id, 'system', 'activation_engine', 'Partner account, license & territory activated idempotently.', TRUE);

    RETURN jsonb_build_object(
        'success', TRUE,
        'idempotent', FALSE,
        'partner_id', v_partner_id,
        'partner_code', v_partner_code,
        'license_key', v_license_key,
        'status', 'ACTIVE',
        'activated_at', NOW()
    );
END;
$$;

-- ----------------------------------------------------------------------------
-- 6. fn_platform_get_institute_detail: Partner 360 resilient fallback for public-onboarded partners
-- ----------------------------------------------------------------------------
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
    SELECT * INTO v_partner_rec FROM public.master_partners WHERE id = p_institute_id;
    SELECT * INTO v_institute_rec FROM public.institutes WHERE id = p_institute_id;
    IF NOT FOUND AND v_partner_rec.id IS NULL THEN
        RETURN jsonb_build_object('found', FALSE);
    END IF;

    v_is_archived := (
        (v_institute_rec.id IS NOT NULL AND v_institute_rec.deleted_at IS NOT NULL)
        OR (v_partner_rec.id IS NOT NULL AND v_partner_rec.deleted_at IS NOT NULL)
    );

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
        'primary_domain', COALESCE(NULLIF(BTRIM(v_partner_rec.primary_domain), ''), v_institute_rec.custom_domain),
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

    -- Subscription bundle: institute_subscriptions first, else partner_subscriptions + partner_plans
    SELECT jsonb_build_object(
        'subscription', row_to_json(ss),
        'plan', COALESCE(row_to_json(sp)::jsonb, row_to_json(pp)::jsonb)
    ) INTO v_sub
    FROM public.institute_subscriptions ss
    LEFT JOIN public.subscription_plans sp ON sp.id = ss.plan_id OR LOWER(sp.code) = LOWER(ss.plan_code)
    LEFT JOIN public.partner_plans pp ON LOWER(pp.code) = LOWER(ss.plan_code)
    WHERE ss.institute_id = p_institute_id
    LIMIT 1;

    IF v_sub IS NULL AND v_partner_rec.id IS NOT NULL THEN
        SELECT jsonb_build_object(
            'subscription', jsonb_build_object(
                'id', ps.id,
                'institute_id', ps.partner_id,
                'plan_code', ps.plan_code,
                'billing_cycle', COALESCE(NULLIF(v_partner_rec.billing_cycle, ''), 'annual'),
                'status', ps.status,
                'unit_price', COALESCE(pp.one_time_fee, pp.annual_fee, ps.monthly_fee, 0),
                'current_period_start', ps.current_period_start,
                'current_period_end', ps.current_period_end
            ),
            'plan', CASE WHEN pp.id IS NOT NULL THEN row_to_json(pp)::jsonb ELSE jsonb_build_object('code', ps.plan_code, 'name', INITCAP(REPLACE(ps.plan_code, '_', ' ')), 'max_institutes', v_partner_rec.max_institutes_quota, 'max_students', v_partner_rec.max_students_quota) END
        ) INTO v_sub
        FROM public.partner_subscriptions ps
        LEFT JOIN public.partner_plans pp ON LOWER(pp.code) = LOWER(ps.plan_code)
        WHERE ps.partner_id = p_institute_id
        ORDER BY ps.created_at DESC
        LIMIT 1;
    END IF;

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
        FROM (
            SELECT id, institute_id, domain, portal_type, is_primary, enforce_https, is_active, dns_status, tls_status, verification_token, verified_at, created_at
            FROM public.institute_domains WHERE institute_id = p_institute_id
            UNION
            SELECT pd.id, pd.partner_id AS institute_id, pd.domain, 'partner' AS portal_type, pd.is_primary, pd.enforce_https, pd.is_active, pd.dns_status, pd.tls_status, pd.verification_token, pd.verified_at, pd.created_at
            FROM public.partner_domains pd
            WHERE pd.partner_id = p_institute_id
              AND NOT EXISTS (SELECT 1 FROM public.institute_domains id2 WHERE id2.institute_id = p_institute_id AND LOWER(BTRIM(id2.domain)) = LOWER(BTRIM(pd.domain)))
        ) d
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
        FROM (
            SELECT id, email, full_name, phone, role_name, status, expires_at, accepted_at, created_at
            FROM public.institute_admin_invitations WHERE institute_id = p_institute_id
            UNION ALL
            SELECT pi.id, pi.email, pi.full_name, pi.phone, 'admin' AS role_name,
                   CASE WHEN pi.accepted_at IS NOT NULL THEN 'accepted' ELSE 'pending' END AS status,
                   pi.expires_at, pi.accepted_at, pi.created_at
            FROM public.partner_invitations pi
            WHERE pi.partner_id = p_institute_id
              AND NOT EXISTS (SELECT 1 FROM public.institute_admin_invitations iai WHERE iai.institute_id = p_institute_id AND LOWER(iai.email) = LOWER(pi.email))
            LIMIT 20
        ) inv
    ), '[]'::jsonb) INTO v_invitations;

    SELECT COALESCE((
        SELECT jsonb_agg(row_to_json(si) ORDER BY si.created_at DESC)
        FROM (SELECT * FROM public.subscription_invoices WHERE institute_id = p_institute_id LIMIT 30) si
    ), '[]'::jsonb) INTO v_invoices;

    SELECT COALESCE((
        SELECT jsonb_agg(row_to_json(spay) ORDER BY spay.created_at DESC)
        FROM (
            SELECT id, amount, currency, gateway AS payment_method, gateway AS provider,
                   COALESCE(NULLIF(gateway_payment_id, ''), idempotency_key) AS provider_payment_id,
                   gateway_order_id, gateway_payment_id, status, webhook_verified, created_at
            FROM public.subscription_payments WHERE institute_id = p_institute_id
            UNION ALL
            SELECT pp.id, pp.total_amount AS amount, pp.currency, pp.payment_method,
                   COALESCE(NULLIF(pp.gateway_provider, ''), pp.gateway_name) AS provider,
                   COALESCE(NULLIF(pp.gateway_payment_id, ''), pp.transaction_ref) AS provider_payment_id,
                   pp.gateway_order_id, pp.gateway_payment_id, pp.status, TRUE AS webhook_verified,
                   COALESCE(pp.paid_at, pp.created_at) AS created_at
            FROM public.partner_payments pp
            WHERE pp.partner_id = p_institute_id
              AND NOT EXISTS (
                  SELECT 1 FROM public.subscription_payments sp2
                  WHERE sp2.institute_id = p_institute_id
                    AND sp2.idempotency_key = 'partner-pay:' || pp.id::text
              )
            LIMIT 30
        ) spay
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

    v_has_domain := jsonb_array_length(v_domains) > 0
        OR NULLIF(TRIM(COALESCE(v_partner_rec.primary_domain, '')), '') IS NOT NULL
        OR NULLIF(TRIM(COALESCE(v_institute_rec.custom_domain, '')), '') IS NOT NULL;
    v_has_admin_active := COALESCE(v_partner_rec.status, '') IN ('active', 'trial') OR EXISTS (
        SELECT 1 FROM public.institute_admin_invitations inv WHERE inv.institute_id = p_institute_id AND inv.status = 'accepted'
    );
    v_has_agreements := NOT EXISTS (
        SELECT 1 FROM public.institute_agreements sa
        JOIN public.agreement_versions av ON av.agreement_id = sa.id AND av.is_current = TRUE
        WHERE sa.is_mandatory = TRUE AND sa.status = 'active'
          AND NOT EXISTS (SELECT 1 FROM public.agreement_acceptances aa WHERE aa.institute_id = p_institute_id AND aa.agreement_id = sa.id AND aa.version_id = av.id)
    ) OR EXISTS (SELECT 1 FROM public.partner_agreements pa WHERE pa.partner_id = p_institute_id AND pa.status = 'signed');
    v_has_active_plan := LOWER(COALESCE(v_partner_rec.status, v_institute_rec.subscription_status, '')) IN ('active', 'trial');
    v_has_users := (v_teachers_cnt + v_students_cnt) > 0 OR EXISTS (
        SELECT 1 FROM public.profiles p WHERE p.institute_id = p_institute_id
    );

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

-- ----------------------------------------------------------------------------
-- 7. Backfill missing institutes / subscription / domain / agreement / config data for
--    already-activated public partners (idempotent)
-- ----------------------------------------------------------------------------
DO $$
DECLARE
    v_mp RECORD;
    v_app public.partner_applications%ROWTYPE;
    v_slug TEXT;
    v_cand TEXT;
    v_try INT;
    v_sub_plan public.subscription_plans%ROWTYPE;
    v_full_address TEXT;
BEGIN
    FOR v_mp IN
        SELECT * FROM public.master_partners WHERE deleted_at IS NULL
    LOOP
        -- Ensure active partners have a valid *.shamiit.com primary_domain if blank
        IF COALESCE(NULLIF(BTRIM(v_mp.primary_domain), ''), '') = '' THEN
            v_slug := REGEXP_REPLACE(LOWER(COALESCE(v_mp.company_name, 'partner')), '[^a-z0-9]+', '-', 'g');
            v_slug := TRIM(BOTH '-' FROM v_slug);
            IF LENGTH(v_slug) < 3 THEN
                v_slug := LOWER(REGEXP_REPLACE(COALESCE(v_mp.partner_code, 'partner'), '[^a-z0-9]+', '-', 'g'));
            END IF;
            v_try := 0;
            LOOP
                v_cand := CASE WHEN v_try = 0 THEN v_slug || '.shamiit.com' ELSE v_slug || '-' || v_try::text || '.shamiit.com' END;
                EXIT WHEN COALESCE((public.fn_assert_master_domain_available(v_cand, v_mp.id)->>'available')::boolean, FALSE) IS TRUE OR v_try >= 8;
                v_try := v_try + 1;
            END LOOP;
            IF v_cand IS NOT NULL AND v_cand <> '' THEN
                UPDATE public.master_partners SET primary_domain = v_cand, updated_at = NOW() WHERE id = v_mp.id;
                UPDATE public.institutes SET custom_domain = v_cand, updated_at = NOW() WHERE id = v_mp.id;
                INSERT INTO public.partner_domains (partner_id, domain, is_primary, is_active, enforce_https, dns_status, tls_status, verified_at, verification_token)
                VALUES (v_mp.id, v_cand, TRUE, TRUE, TRUE, 'verified', 'active', NOW(), 'shamiit-master-verify=' || substr(md5(v_mp.id::text), 1, 16))
                ON CONFLICT (domain) DO NOTHING;
            END IF;
        END IF;

        -- Sync linked application details into institutes
        SELECT * INTO v_app FROM public.partner_applications WHERE partner_id = v_mp.id AND deleted_at IS NULL LIMIT 1;
        IF v_app.id IS NOT NULL THEN
            v_full_address := CONCAT_WS(', ',
                NULLIF(BTRIM(v_app.address), ''),
                NULLIF(BTRIM(COALESCE(NULLIF(v_app.city, ''), v_app.district)), ''),
                NULLIF(BTRIM(v_app.state), ''),
                NULLIF(BTRIM(v_app.country), ''),
                NULLIF(BTRIM(v_app.pincode), '')
            );
            UPDATE public.institutes
            SET address = COALESCE(NULLIF(BTRIM(address), ''), v_full_address),
                institute_email = COALESCE(NULLIF(BTRIM(institute_email), ''), LOWER(BTRIM(v_mp.owner_email))),
                board = COALESCE(NULLIF(BTRIM(board), ''), v_mp.region),
                activated_at = COALESCE(activated_at, v_mp.created_at)
            WHERE id = v_mp.id;
        END IF;

        -- Backfill institute_subscriptions if missing
        IF NOT EXISTS (SELECT 1 FROM public.institute_subscriptions WHERE institute_id = v_mp.id)
           AND EXISTS (SELECT 1 FROM public.institutes WHERE id = v_mp.id) THEN
            SELECT * INTO v_sub_plan
            FROM public.subscription_plans
            WHERE LOWER(code) = CASE LOWER(COALESCE(v_mp.plan_code, ''))
                WHEN 'edushamiit_starter' THEN 'starter_partner'
                WHEN 'edushamiit_premium' THEN 'growth_partner'
                WHEN 'edushamiit_advance' THEN 'enterprise_partner'
                ELSE LOWER(COALESCE(v_mp.plan_code, 'growth_partner'))
            END
            LIMIT 1;
            IF NOT FOUND THEN
                SELECT * INTO v_sub_plan FROM public.subscription_plans WHERE is_active = TRUE ORDER BY sort_order ASC LIMIT 1;
            END IF;
            INSERT INTO public.institute_subscriptions (
                institute_id, plan_id, plan_code, billing_cycle, status,
                current_period_start, current_period_end, grace_period_days, unit_price
            ) VALUES (
                v_mp.id, v_sub_plan.id, COALESCE(v_sub_plan.code, 'growth_partner'),
                CASE WHEN LOWER(COALESCE(v_mp.billing_cycle, '')) = 'monthly' THEN 'monthly' ELSE 'yearly' END,
                CASE WHEN LOWER(COALESCE(v_mp.status, '')) IN ('active', 'trial', 'suspended', 'inactive') THEN LOWER(v_mp.status) ELSE 'active' END,
                v_mp.created_at, v_mp.created_at + INTERVAL '365 days', 7,
                COALESCE(v_mp.monthly_base_fee, v_sub_plan.price_per_year, 0)
            )
            ON CONFLICT (institute_id) DO NOTHING;
        END IF;

        INSERT INTO public.institute_storage_usage (institute_id, file_storage_mb, db_size_mb, quota_mb)
        SELECT id, 0, 0, 25600 FROM public.institutes WHERE id = v_mp.id
        ON CONFLICT (institute_id) DO NOTHING;

        INSERT INTO public.system_configurations (institute_id, system_name, contact_email, contact_phone)
        SELECT id, v_mp.company_name || ' Partner Portal', v_mp.owner_email, COALESCE(NULLIF(v_mp.owner_phone, ''), '+91 98765 43210')
        FROM public.institutes WHERE id = v_mp.id
        ON CONFLICT DO NOTHING;

        INSERT INTO public.institute_admin_invitations (
            institute_id, email, full_name, phone, role_name, invitation_token_hash, status, expires_at, accepted_at, created_at
        )
        SELECT v_mp.id, pi.email, pi.full_name, pi.phone, 'admin', pi.token_hash,
               CASE WHEN pi.accepted_at IS NOT NULL THEN 'accepted' ELSE 'pending' END,
               pi.expires_at, pi.accepted_at, pi.created_at
        FROM public.partner_invitations pi
        WHERE pi.partner_id = v_mp.id
          AND EXISTS (SELECT 1 FROM public.institutes WHERE id = v_mp.id)
          AND NOT EXISTS (SELECT 1 FROM public.institute_admin_invitations iai WHERE iai.institute_id = v_mp.id AND LOWER(iai.email) = LOWER(pi.email));
    END LOOP;
END $$;

COMMIT;
