-- =============================================================================
-- Migration 105: Persist Partner Onboarding Contact Details & Sync to Edge
-- -----------------------------------------------------------------------------
-- Ensures every partner onboarded via Master Application (apply-partner flow
-- or Platform Partner Registration) stores complete contact_email, contact_phone,
-- address, city, state, country, and pincode on `master_partners` & `branding_json`
-- and exposes them via `fn_public_resolve_domain_tenant` so Partner public sites
-- receive personalized seed data immediately upon onboarding.
-- =============================================================================

BEGIN;

ALTER TABLE public.master_partners
    ADD COLUMN IF NOT EXISTS contact_email TEXT NOT NULL DEFAULT '',
    ADD COLUMN IF NOT EXISTS contact_phone TEXT NOT NULL DEFAULT '',
    ADD COLUMN IF NOT EXISTS address TEXT NOT NULL DEFAULT '',
    ADD COLUMN IF NOT EXISTS city TEXT NOT NULL DEFAULT '',
    ADD COLUMN IF NOT EXISTS state TEXT NOT NULL DEFAULT '',
    ADD COLUMN IF NOT EXISTS country TEXT NOT NULL DEFAULT 'India',
    ADD COLUMN IF NOT EXISTS pincode TEXT NOT NULL DEFAULT '';

-- Backfill existing master_partners rows from partner_applications + institutes + system_configurations
WITH src AS (
    SELECT DISTINCT ON (mp2.id)
        mp2.id AS target_id,
        COALESCE(
            NULLIF(BTRIM(mp2.contact_email), ''),
            NULLIF(BTRIM(sc.contact_email), ''),
            NULLIF(BTRIM(i.institute_email), ''),
            NULLIF(BTRIM(pa.email), ''),
            NULLIF(BTRIM(mp2.owner_email), ''),
            ''
        ) AS eff_contact_email,
        COALESCE(
            NULLIF(BTRIM(mp2.contact_phone), ''),
            NULLIF(BTRIM(sc.contact_phone), ''),
            NULLIF(BTRIM(i.phone), ''),
            NULLIF(BTRIM(pa.phone), ''),
            NULLIF(BTRIM(mp2.owner_phone), ''),
            ''
        ) AS eff_contact_phone,
        COALESCE(
            NULLIF(BTRIM(mp2.owner_phone), ''),
            NULLIF(BTRIM(pa.phone), ''),
            NULLIF(BTRIM(i.phone), ''),
            ''
        ) AS eff_owner_phone,
        COALESCE(
            NULLIF(BTRIM(mp2.address), ''),
            NULLIF(BTRIM(i.address), ''),
            NULLIF(BTRIM(sc.contact_address), ''),
            NULLIF(BTRIM(pa.address), ''),
            ''
        ) AS eff_address,
        COALESCE(NULLIF(BTRIM(mp2.city), ''), NULLIF(BTRIM(pa.city), ''), NULLIF(BTRIM(pa.zone_city), ''), '') AS eff_city,
        COALESCE(NULLIF(BTRIM(mp2.state), ''), NULLIF(BTRIM(pa.state), ''), NULLIF(BTRIM(pa.zone_state), ''), NULLIF(BTRIM(mp2.region), ''), '') AS eff_state,
        COALESCE(NULLIF(BTRIM(mp2.country), ''), NULLIF(BTRIM(pa.country), ''), NULLIF(BTRIM(pa.zone_country), ''), 'India') AS eff_country,
        COALESCE(NULLIF(BTRIM(mp2.pincode), ''), NULLIF(BTRIM(pa.pincode), ''), NULLIF(BTRIM(pa.zone_pincode), ''), '') AS eff_pincode
    FROM public.master_partners mp2
    LEFT JOIN public.institutes i ON i.id = mp2.id
    LEFT JOIN public.system_configurations sc ON sc.institute_id = i.id
    LEFT JOIN public.partner_applications pa ON pa.partner_id = mp2.id AND pa.deleted_at IS NULL
    WHERE mp2.deleted_at IS NULL
    ORDER BY mp2.id, pa.activated_at DESC NULLS LAST, pa.updated_at DESC
)
UPDATE public.master_partners mp
SET contact_email = src.eff_contact_email,
    contact_phone = src.eff_contact_phone,
    owner_phone = src.eff_owner_phone,
    address = src.eff_address,
    city = src.eff_city,
    state = src.eff_state,
    country = src.eff_country,
    pincode = src.eff_pincode,
    branding_json = COALESCE(mp.branding_json, '{}'::jsonb) || jsonb_strip_nulls(jsonb_build_object(
        'contact_email', NULLIF(src.eff_contact_email, ''),
        'contact_phone', NULLIF(src.eff_contact_phone, ''),
        'address', NULLIF(src.eff_address, ''),
        'city', NULLIF(src.eff_city, ''),
        'state', NULLIF(src.eff_state, ''),
        'country', NULLIF(src.eff_country, ''),
        'pincode', NULLIF(src.eff_pincode, '')
    )),
    updated_at = NOW()
FROM src
WHERE mp.id = src.target_id;

-- Update fn_activate_partner_from_application to persist complete contact fields on master_partners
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
    v_city TEXT;
    v_state TEXT;
    v_country TEXT;
    v_pincode TEXT;
    v_phone TEXT;
    v_email TEXT;
BEGIN
    SELECT * INTO v_app FROM public.partner_applications WHERE id = p_app_id AND deleted_at IS NULL FOR UPDATE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Partner application not found');
    END IF;

    SELECT config_value INTO v_prereq FROM public.partner_onboarding_configs WHERE config_key = 'activation_prerequisites' LIMIT 1;
    SELECT * INTO v_kyc FROM public.partner_kyc_records WHERE application_id = p_app_id LIMIT 1;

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
    v_company := COALESCE(NULLIF(BTRIM(v_app.legal_business_name), ''), NULLIF(BTRIM(v_app.full_name), ''), 'Partner Portal');
    v_owner := COALESCE(NULLIF(BTRIM(v_app.authorized_representative), ''), NULLIF(BTRIM(v_app.full_name), ''), v_company);
    v_city := COALESCE(NULLIF(BTRIM(v_app.city), ''), NULLIF(BTRIM(v_app.district), ''), NULLIF(BTRIM(v_app.zone_city), ''), '');
    v_state := COALESCE(NULLIF(BTRIM(v_app.state), ''), NULLIF(BTRIM(v_app.zone_state), ''), '');
    v_country := COALESCE(NULLIF(BTRIM(v_app.country), ''), NULLIF(BTRIM(v_app.zone_country), ''), 'India');
    v_pincode := COALESCE(NULLIF(BTRIM(v_app.pincode), ''), NULLIF(BTRIM(v_app.zone_pincode), ''), '');
    v_region := COALESCE(NULLIF(BTRIM(v_state), ''), 'IN-NORTH');
    v_phone := COALESCE(NULLIF(BTRIM(v_app.phone), ''), '');
    v_email := LOWER(BTRIM(COALESCE(v_app.email, '')));
    v_full_address := CONCAT_WS(', ',
        NULLIF(BTRIM(v_app.address), ''),
        NULLIF(v_city, ''),
        NULLIF(v_state, ''),
        NULLIF(v_country, ''),
        NULLIF(v_pincode, '')
    );

    SELECT id, partner_code INTO v_partner_id, v_partner_code
    FROM public.master_partners
    WHERE LOWER(owner_email) = v_email AND deleted_at IS NULL
    LIMIT 1;

    IF v_partner_id IS NULL THEN
        v_partner_code := COALESCE(
            NULLIF(v_app.partner_code, ''),
            'ESH-PART-' || to_char(NOW(), 'YYYY') || '-' || LPAD(((floor(random() * 9000) + 1000))::text, 4, '0')
        );
        INSERT INTO public.master_partners (
            partner_code, company_name, legal_name, owner_name, owner_email, owner_phone,
            contact_email, contact_phone, address, city, state, country, pincode,
            status, plan_code, billing_cycle, max_institutes_quota, max_students_quota,
            revenue_share_pct, monthly_base_fee, region, gst_number,
            branding_json, created_by
        ) VALUES (
            v_partner_code,
            v_company,
            v_company,
            v_owner,
            v_email,
            v_phone,
            v_email,
            v_phone,
            COALESCE(NULLIF(v_full_address, ''), v_country),
            v_city,
            v_state,
            v_country,
            v_pincode,
            'active',
            COALESCE(v_plan.code, v_app.plan_code, 'edushamiit_premium'),
            CASE WHEN v_plan.billing_model = 'monthly' THEN 'monthly' ELSE 'annual' END,
            COALESCE(v_plan.max_institutes, 25),
            COALESCE(v_plan.max_students, 15000),
            COALESCE(v_plan.default_revenue_share_pct, 20.00),
            COALESCE(v_plan.monthly_fee, 4999.00),
            v_region,
            BTRIM(v_app.gstin),
            jsonb_strip_nulls(jsonb_build_object(
                'partner_tier', COALESCE(v_plan.plan_tier, 'premium'),
                'primary_color', '#4F46E5',
                'zone_summary', v_app.zone_summary,
                'application_code', v_app.application_code,
                'contact_email', NULLIF(v_email, ''),
                'contact_phone', NULLIF(v_phone, ''),
                'address', NULLIF(v_full_address, ''),
                'city', NULLIF(v_city, ''),
                'state', NULLIF(v_state, ''),
                'country', NULLIF(v_country, ''),
                'pincode', NULLIF(v_pincode, '')
            )),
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
            owner_phone = COALESCE(NULLIF(owner_phone, ''), v_phone),
            contact_email = COALESCE(NULLIF(contact_email, ''), v_email),
            contact_phone = COALESCE(NULLIF(contact_phone, ''), v_phone),
            address = COALESCE(NULLIF(address, ''), v_full_address),
            city = COALESCE(NULLIF(city, ''), v_city),
            state = COALESCE(NULLIF(state, ''), v_state),
            country = COALESCE(NULLIF(country, ''), v_country),
            pincode = COALESCE(NULLIF(pincode, ''), v_pincode),
            branding_json = COALESCE(branding_json, '{}'::jsonb) || jsonb_strip_nulls(jsonb_build_object(
                'contact_email', NULLIF(v_email, ''),
                'contact_phone', NULLIF(v_phone, ''),
                'address', NULLIF(v_full_address, ''),
                'city', NULLIF(v_city, ''),
                'state', NULLIF(v_state, ''),
                'country', NULLIF(v_country, ''),
                'pincode', NULLIF(v_pincode, '')
            )),
            updated_at = NOW()
        WHERE id = v_partner_id;
    END IF;

    INSERT INTO public.institutes (
        id, name, institute_code, address, phone, institute_email,
        owner_name, owner_email, board, subscription_status, branding,
        academic_config, activated_at, created_by
    ) VALUES (
        v_partner_id, v_company, v_partner_code, v_full_address, v_phone, v_email,
        v_owner, v_email, v_region, 'active',
        jsonb_strip_nulls(jsonb_build_object(
            'primary_color', '#4F46E5',
            'partner_tier', COALESCE(v_plan.plan_tier, 'premium'),
            'application_code', v_app.application_code,
            'contact_email', NULLIF(v_email, ''),
            'contact_phone', NULLIF(v_phone, ''),
            'address', NULLIF(v_full_address, '')
        )),
        jsonb_build_object(
            'legal_name', v_company,
            'gst_number', BTRIM(v_app.gstin),
            'udise_affiliation', BTRIM(v_app.gstin),
            'billing_email', v_email,
            'country', v_country,
            'region', v_region,
            'zone_summary', v_app.zone_summary,
            'max_institutes_quota', COALESCE(v_plan.max_institutes, 25),
            'max_students_quota', COALESCE(v_plan.max_students, 15000),
            'revenue_share_pct', COALESCE(v_plan.default_revenue_share_pct, 20.00),
            'academic_year', to_char(NOW(), 'YYYY') || '-' || LPAD(((EXTRACT(YEAR FROM NOW())::int + 1) % 100)::text, 2, '0')
        ),
        NOW(), v_created_by_master
    )
    ON CONFLICT (id) DO UPDATE SET
        address = COALESCE(NULLIF(BTRIM(public.institutes.address), ''), v_full_address),
        phone = COALESCE(NULLIF(BTRIM(public.institutes.phone), ''), v_phone),
        institute_email = COALESCE(NULLIF(BTRIM(public.institutes.institute_email), ''), v_email),
        board = COALESCE(NULLIF(BTRIM(public.institutes.board), ''), v_region),
        branding = COALESCE(public.institutes.branding, '{}'::jsonb) || EXCLUDED.branding,
        academic_config = COALESCE(public.institutes.academic_config, '{}'::jsonb) || EXCLUDED.academic_config,
        activated_at = COALESCE(public.institutes.activated_at, NOW()),
        updated_at = NOW();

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

    INSERT INTO public.institute_storage_usage (institute_id, file_storage_mb, db_size_mb, quota_mb)
    VALUES (v_partner_id, 0, 0, 25600)
    ON CONFLICT (institute_id) DO NOTHING;

    INSERT INTO public.system_configurations (institute_id, system_name, system_title, contact_email, contact_phone, contact_address)
    VALUES (
        v_partner_id,
        v_company,
        'Smart Management. Better Education.',
        NULLIF(v_email, ''),
        NULLIF(v_phone, ''),
        COALESCE(NULLIF(v_full_address, ''), v_country)
    )
    ON CONFLICT (institute_id) WHERE (institute_id IS NOT NULL) DO UPDATE SET
        contact_email = COALESCE(NULLIF(public.system_configurations.contact_email, ''), EXCLUDED.contact_email),
        contact_phone = COALESCE(NULLIF(public.system_configurations.contact_phone, ''), EXCLUDED.contact_phone),
        contact_address = COALESCE(NULLIF(public.system_configurations.contact_address, ''), EXCLUDED.contact_address),
        updated_at = NOW();

    INSERT INTO public.partner_module_entitlements (partner_id, module_key, enabled, max_seats)
    SELECT v_partner_id, m.val::text, TRUE, COALESCE(v_plan.max_students, 15000)
    FROM jsonb_array_elements_text(COALESCE(v_plan.product_access, '["edushamiit_erp"]'::jsonb)) AS m(val)
    ON CONFLICT (partner_id, module_key) DO UPDATE SET enabled = TRUE, updated_at = NOW();

    INSERT INTO public.partner_agreements (partner_id, document_type, version, status, signed_by_name, signed_by_email, signed_at)
    VALUES (v_partner_id, 'EduSHAMIIT Authorized Partner Agreement', 'v2.0', 'signed', v_owner, v_email, COALESCE(v_app.consent_timestamp, NOW()));

    IF v_app.terms_accepted AND v_app.declarations_accepted THEN
        INSERT INTO public.agreement_acceptances (
            institute_id, agreement_id, version_id, accepted_by_name, accepted_by_email, accepted_by_role, accepted_at
        )
        SELECT v_partner_id, sa.id, av.id, v_owner, v_email, 'partner_owner', COALESCE(v_app.consent_timestamp, NOW())
        FROM public.institute_agreements sa
        JOIN public.agreement_versions av ON av.agreement_id = sa.id AND av.is_current = TRUE
        WHERE sa.status = 'active' AND sa.is_mandatory = TRUE
        ON CONFLICT DO NOTHING;
    END IF;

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
            SET assigned_partner_id = v_partner_id,
                assigned_application_id = p_app_id,
                availability_status = 'assigned',
                updated_at = NOW()
            WHERE id = v_zone_id;
        END IF;
    END IF;

    UPDATE public.partner_applications
    SET status = 'ACTIVE',
        partner_id = v_partner_id,
        partner_code = v_partner_code,
        zone_id = COALESCE(v_zone_id, zone_id),
        submitted_at = COALESCE(submitted_at, NOW()),
        activated_at = COALESCE(activated_at, NOW()),
        updated_at = NOW()
    WHERE id = p_app_id;

    RETURN jsonb_build_object(
        'success', TRUE,
        'idempotent', FALSE,
        'partner_id', v_partner_id,
        'partner_code', v_partner_code,
        'license_key', v_license_key,
        'company_name', v_company,
        'owner_email', v_email,
        'owner_phone', v_phone,
        'address', v_full_address,
        'city', v_city,
        'state', v_state,
        'country', v_country,
        'pincode', v_pincode,
        'status', 'ACTIVE'
    );
END;
$$;

-- Update Master DB domain resolver to return complete address/contact details from master_partners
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
        COALESCE(NULLIF(BTRIM(mp.address), ''), NULLIF(BTRIM(s.address), '')) AS address,
        COALESCE(NULLIF(BTRIM(mp.city), ''), '') AS city,
        COALESCE(NULLIF(BTRIM(mp.state), ''), '') AS state,
        COALESCE(NULLIF(BTRIM(mp.country), ''), 'India') AS country,
        COALESCE(NULLIF(BTRIM(mp.pincode), ''), '') AS pincode,
        COALESCE(NULLIF(BTRIM(mp.contact_phone), ''), NULLIF(BTRIM(mp.owner_phone), ''), NULLIF(BTRIM(s.phone), '')) AS phone,
        COALESCE(NULLIF(BTRIM(mp.contact_email), ''), NULLIF(BTRIM(mp.owner_email), ''), NULLIF(BTRIM(s.institute_email), '')) AS institute_email,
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
        RETURN jsonb_build_object('matched', FALSE);
    END IF;

    SELECT row_to_json(sc)::jsonb
    INTO v_cfg
    FROM public.system_configurations sc
    WHERE sc.institute_id = v_rec.institute_id
    LIMIT 1;

    RETURN jsonb_build_object(
        'matched', TRUE,
        'domain_id', v_rec.domain_id,
        'domain', v_rec.domain,
        'portal_type', v_rec.portal_type,
        'is_partner_domain', v_rec.is_partner,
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
        'city', v_rec.city,
        'state', v_rec.state,
        'country', v_rec.country,
        'pincode', v_rec.pincode,
        'phone', v_rec.phone,
        'institute_email', v_rec.institute_email,
        'subscription_status', v_rec.subscription_status,
        'branding', COALESCE(v_rec.branding, '{}'::jsonb),
        'system_config', v_cfg
    );
END;
$function$;

COMMIT;
