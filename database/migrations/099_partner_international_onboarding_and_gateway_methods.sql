-- ============================================================================
-- Migration 099: International Partner Onboarding, Dynamic Banks & Portal-Only
-- Gateway Enforcement + Dynamic Gateway QR/Method Tracking
-- ============================================================================
BEGIN;

-- 1. Expand PARTNER_COUNTRY lookup with rich global countries (+ dial/ISO metadata)
--    and seed dynamic NETBANKING_BANK + INTERNATIONAL_ID_TYPE lookups
DO $$
DECLARE
    r RECORD;
    v_key_id UUID;
    v_inst RECORD;
    v_inst_key_id UUID;
BEGIN
    FOR r IN
        SELECT * FROM (VALUES
            -- Global Countries (sort_order puts India first, major markets next, then alphabetical)
            ('PARTNER_COUNTRY', 'Partner Territory Country', 'Countries supported for partner onboarding and territory selection.', 'public_outlined', 'India', 'India', 10, '+91 | IN'),
            ('PARTNER_COUNTRY', 'Partner Territory Country', 'Countries supported for partner onboarding and territory selection.', 'public_outlined', 'United States', 'United States', 20, '+1 | US'),
            ('PARTNER_COUNTRY', 'Partner Territory Country', 'Countries supported for partner onboarding and territory selection.', 'public_outlined', 'United Kingdom', 'United Kingdom', 30, '+44 | GB'),
            ('PARTNER_COUNTRY', 'Partner Territory Country', 'Countries supported for partner onboarding and territory selection.', 'public_outlined', 'United Arab Emirates', 'United Arab Emirates', 40, '+971 | AE'),
            ('PARTNER_COUNTRY', 'Partner Territory Country', 'Countries supported for partner onboarding and territory selection.', 'public_outlined', 'Singapore', 'Singapore', 50, '+65 | SG'),
            ('PARTNER_COUNTRY', 'Partner Territory Country', 'Countries supported for partner onboarding and territory selection.', 'public_outlined', 'Canada', 'Canada', 60, '+1 | CA'),
            ('PARTNER_COUNTRY', 'Partner Territory Country', 'Countries supported for partner onboarding and territory selection.', 'public_outlined', 'Australia', 'Australia', 70, '+61 | AU'),
            ('PARTNER_COUNTRY', 'Partner Territory Country', 'Countries supported for partner onboarding and territory selection.', 'public_outlined', 'Germany', 'Germany', 80, '+49 | DE'),
            ('PARTNER_COUNTRY', 'Partner Territory Country', 'Countries supported for partner onboarding and territory selection.', 'public_outlined', 'Saudi Arabia', 'Saudi Arabia', 90, '+966 | SA'),
            ('PARTNER_COUNTRY', 'Partner Territory Country', 'Countries supported for partner onboarding and territory selection.', 'public_outlined', 'Qatar', 'Qatar', 100, '+974 | QA'),
            ('PARTNER_COUNTRY', 'Partner Territory Country', 'Countries supported for partner onboarding and territory selection.', 'public_outlined', 'Oman', 'Oman', 110, '+968 | OM'),
            ('PARTNER_COUNTRY', 'Partner Territory Country', 'Countries supported for partner onboarding and territory selection.', 'public_outlined', 'Kuwait', 'Kuwait', 120, '+965 | KW'),
            ('PARTNER_COUNTRY', 'Partner Territory Country', 'Countries supported for partner onboarding and territory selection.', 'public_outlined', 'Bahrain', 'Bahrain', 130, '+973 | BH'),
            ('PARTNER_COUNTRY', 'Partner Territory Country', 'Countries supported for partner onboarding and territory selection.', 'public_outlined', 'Malaysia', 'Malaysia', 140, '+60 | MY'),
            ('PARTNER_COUNTRY', 'Partner Territory Country', 'Countries supported for partner onboarding and territory selection.', 'public_outlined', 'Indonesia', 'Indonesia', 150, '+62 | ID'),
            ('PARTNER_COUNTRY', 'Partner Territory Country', 'Countries supported for partner onboarding and territory selection.', 'public_outlined', 'Thailand', 'Thailand', 160, '+66 | TH'),
            ('PARTNER_COUNTRY', 'Partner Territory Country', 'Countries supported for partner onboarding and territory selection.', 'public_outlined', 'Philippines', 'Philippines', 170, '+63 | PH'),
            ('PARTNER_COUNTRY', 'Partner Territory Country', 'Countries supported for partner onboarding and territory selection.', 'public_outlined', 'Vietnam', 'Vietnam', 180, '+84 | VN'),
            ('PARTNER_COUNTRY', 'Partner Territory Country', 'Countries supported for partner onboarding and territory selection.', 'public_outlined', 'Japan', 'Japan', 190, '+81 | JP'),
            ('PARTNER_COUNTRY', 'Partner Territory Country', 'Countries supported for partner onboarding and territory selection.', 'public_outlined', 'South Korea', 'South Korea', 200, '+82 | KR'),
            ('PARTNER_COUNTRY', 'Partner Territory Country', 'Countries supported for partner onboarding and territory selection.', 'public_outlined', 'New Zealand', 'New Zealand', 210, '+64 | NZ'),
            ('PARTNER_COUNTRY', 'Partner Territory Country', 'Countries supported for partner onboarding and territory selection.', 'public_outlined', 'France', 'France', 220, '+33 | FR'),
            ('PARTNER_COUNTRY', 'Partner Territory Country', 'Countries supported for partner onboarding and territory selection.', 'public_outlined', 'Netherlands', 'Netherlands', 230, '+31 | NL'),
            ('PARTNER_COUNTRY', 'Partner Territory Country', 'Countries supported for partner onboarding and territory selection.', 'public_outlined', 'Ireland', 'Ireland', 240, '+353 | IE'),
            ('PARTNER_COUNTRY', 'Partner Territory Country', 'Countries supported for partner onboarding and territory selection.', 'public_outlined', 'Switzerland', 'Switzerland', 250, '+41 | CH'),
            ('PARTNER_COUNTRY', 'Partner Territory Country', 'Countries supported for partner onboarding and territory selection.', 'public_outlined', 'Spain', 'Spain', 260, '+34 | ES'),
            ('PARTNER_COUNTRY', 'Partner Territory Country', 'Countries supported for partner onboarding and territory selection.', 'public_outlined', 'Italy', 'Italy', 270, '+39 | IT'),
            ('PARTNER_COUNTRY', 'Partner Territory Country', 'Countries supported for partner onboarding and territory selection.', 'public_outlined', 'Sweden', 'Sweden', 280, '+46 | SE'),
            ('PARTNER_COUNTRY', 'Partner Territory Country', 'Countries supported for partner onboarding and territory selection.', 'public_outlined', 'Norway', 'Norway', 290, '+47 | NO'),
            ('PARTNER_COUNTRY', 'Partner Territory Country', 'Countries supported for partner onboarding and territory selection.', 'public_outlined', 'South Africa', 'South Africa', 300, '+27 | ZA'),
            ('PARTNER_COUNTRY', 'Partner Territory Country', 'Countries supported for partner onboarding and territory selection.', 'public_outlined', 'Nigeria', 'Nigeria', 310, '+234 | NG'),
            ('PARTNER_COUNTRY', 'Partner Territory Country', 'Countries supported for partner onboarding and territory selection.', 'public_outlined', 'Kenya', 'Kenya', 320, '+254 | KE'),
            ('PARTNER_COUNTRY', 'Partner Territory Country', 'Countries supported for partner onboarding and territory selection.', 'public_outlined', 'Egypt', 'Egypt', 330, '+20 | EG'),
            ('PARTNER_COUNTRY', 'Partner Territory Country', 'Countries supported for partner onboarding and territory selection.', 'public_outlined', 'Bangladesh', 'Bangladesh', 340, '+880 | BD'),
            ('PARTNER_COUNTRY', 'Partner Territory Country', 'Countries supported for partner onboarding and territory selection.', 'public_outlined', 'Nepal', 'Nepal', 350, '+977 | NP'),
            ('PARTNER_COUNTRY', 'Partner Territory Country', 'Countries supported for partner onboarding and territory selection.', 'public_outlined', 'Sri Lanka', 'Sri Lanka', 360, '+94 | LK'),
            ('PARTNER_COUNTRY', 'Partner Territory Country', 'Countries supported for partner onboarding and territory selection.', 'public_outlined', 'Mauritius', 'Mauritius', 370, '+230 | MU'),
            ('PARTNER_COUNTRY', 'Partner Territory Country', 'Countries supported for partner onboarding and territory selection.', 'public_outlined', 'Brazil', 'Brazil', 380, '+55 | BR'),
            ('PARTNER_COUNTRY', 'Partner Territory Country', 'Countries supported for partner onboarding and territory selection.', 'public_outlined', 'Mexico', 'Mexico', 390, '+52 | MX'),

            -- Net Banking Supported Banks (canonical IFSC/Razorpay bank codes)
            ('NETBANKING_BANK', 'Net Banking Supported Banks', 'Banks available for online Net Banking checkout.', 'account_balance_rounded', 'HDFC', 'HDFC Bank', 10, 'HDFC Retail & Corporate NetBanking'),
            ('NETBANKING_BANK', 'Net Banking Supported Banks', 'Banks available for online Net Banking checkout.', 'account_balance_rounded', 'ICIC', 'ICICI Bank', 20, 'ICICI NetBanking'),
            ('NETBANKING_BANK', 'Net Banking Supported Banks', 'Banks available for online Net Banking checkout.', 'account_balance_rounded', 'SBIN', 'State Bank of India', 30, 'SBI Online'),
            ('NETBANKING_BANK', 'Net Banking Supported Banks', 'Banks available for online Net Banking checkout.', 'account_balance_rounded', 'UTIB', 'Axis Bank', 40, 'Axis NetBanking'),
            ('NETBANKING_BANK', 'Net Banking Supported Banks', 'Banks available for online Net Banking checkout.', 'account_balance_rounded', 'KKBK', 'Kotak Mahindra Bank', 50, 'Kotak NetBanking'),
            ('NETBANKING_BANK', 'Net Banking Supported Banks', 'Banks available for online Net Banking checkout.', 'account_balance_rounded', 'YESB', 'Yes Bank', 60, 'Yes Bank NetBanking'),
            ('NETBANKING_BANK', 'Net Banking Supported Banks', 'Banks available for online Net Banking checkout.', 'account_balance_rounded', 'IDFB', 'IDFC FIRST Bank', 70, 'IDFC FIRST NetBanking'),
            ('NETBANKING_BANK', 'Net Banking Supported Banks', 'Banks available for online Net Banking checkout.', 'account_balance_rounded', 'INDB', 'IndusInd Bank', 80, 'IndusInd NetBanking'),
            ('NETBANKING_BANK', 'Net Banking Supported Banks', 'Banks available for online Net Banking checkout.', 'account_balance_rounded', 'PUNB', 'Punjab National Bank', 90, 'PNB Retail NetBanking'),
            ('NETBANKING_BANK', 'Net Banking Supported Banks', 'Banks available for online Net Banking checkout.', 'account_balance_rounded', 'BARB', 'Bank of Baroda', 100, 'BoB Connect NetBanking'),
            ('NETBANKING_BANK', 'Net Banking Supported Banks', 'Banks available for online Net Banking checkout.', 'account_balance_rounded', 'CNRB', 'Canara Bank', 110, 'Canara NetBanking'),
            ('NETBANKING_BANK', 'Net Banking Supported Banks', 'Banks available for online Net Banking checkout.', 'account_balance_rounded', 'FDRL', 'Federal Bank', 120, 'FedNet Banking'),
            ('NETBANKING_BANK', 'Net Banking Supported Banks', 'Banks available for online Net Banking checkout.', 'account_balance_rounded', 'UBIN', 'Union Bank of India', 130, 'Union Bank NetBanking'),
            ('NETBANKING_BANK', 'Net Banking Supported Banks', 'Banks available for online Net Banking checkout.', 'account_balance_rounded', 'SCBL', 'Standard Chartered Bank', 140, 'Standard Chartered Online'),
            ('NETBANKING_BANK', 'Net Banking Supported Banks', 'Banks available for online Net Banking checkout.', 'account_balance_rounded', 'HSBC', 'HSBC Bank', 150, 'HSBC Personal Internet Banking'),

            -- International Identity Proof Types
            ('INTERNATIONAL_ID_TYPE', 'International ID Document Type', 'Accepted government identity documents for non-India partners.', 'badge_outlined', 'Passport', 'Passport Number', 10, 'Valid International Passport'),
            ('INTERNATIONAL_ID_TYPE', 'International ID Document Type', 'Accepted government identity documents for non-India partners.', 'badge_outlined', 'National ID', 'National ID / SSN / Emirates ID', 20, 'Government-issued National Identity Card'),
            ('INTERNATIONAL_ID_TYPE', 'International ID Document Type', 'Accepted government identity documents for non-India partners.', 'badge_outlined', 'Driving License', 'Driver License', 30, 'Government-issued Driver License'),
            ('INTERNATIONAL_ID_TYPE', 'International ID Document Type', 'Accepted government identity documents for non-India partners.', 'badge_outlined', 'Resident Permit', 'Resident / Work Permit', 40, 'Official Residency Permit')
        ) AS t(key_code, key_name, key_desc, icon, value_code, value_name, sort_order, val_desc)
    LOOP
        SELECT k.id INTO v_key_id
        FROM public.platform_lookup_keys k
        WHERE UPPER(k.key_code) = UPPER(r.key_code) AND k.deleted_at IS NULL
        LIMIT 1;

        IF v_key_id IS NULL THEN
            INSERT INTO public.platform_lookup_keys (key_code, key_name, description, icon, is_system, key_type, status)
            VALUES (r.key_code, r.key_name, r.key_desc, r.icon, TRUE, 'SYSTEM', 'ACTIVE')
            RETURNING id INTO v_key_id;
        END IF;

        UPDATE public.platform_lookup_values
        SET description = COALESCE(NULLIF(r.val_desc, ''), description),
            sort_order = r.sort_order,
            updated_at = NOW()
        WHERE lookup_key_id = v_key_id
          AND deleted_at IS NULL
          AND UPPER(value_code) = UPPER(r.value_code);

        INSERT INTO public.platform_lookup_values (lookup_key_id, value_code, value_name, description, sort_order, status)
        SELECT v_key_id, r.value_code, r.value_name, r.val_desc, r.sort_order, 'ACTIVE'
        WHERE NOT EXISTS (
            SELECT 1 FROM public.platform_lookup_values lv
            WHERE lv.lookup_key_id = v_key_id
              AND lv.status = 'ACTIVE'
              AND lv.deleted_at IS NULL
              AND (UPPER(lv.value_code) = UPPER(r.value_code)
                   OR UPPER(TRIM(lv.value_name)) = UPPER(TRIM(r.value_name)))
        )
        ON CONFLICT DO NOTHING;

        FOR v_inst IN SELECT id FROM public.institutes WHERE deleted_at IS NULL LOOP
            SELECT k.id INTO v_inst_key_id
            FROM public.lookup_keys k
            WHERE k.institute_id = v_inst.id
              AND UPPER(k.key_code) = UPPER(r.key_code)
              AND k.deleted_at IS NULL
            LIMIT 1;

            IF v_inst_key_id IS NULL THEN
                INSERT INTO public.lookup_keys (institute_id, key_code, key_name, description, key_type, icon, status)
                VALUES (v_inst.id, r.key_code, r.key_name, r.key_desc, 'SYSTEM', r.icon, 'ACTIVE')
                RETURNING id INTO v_inst_key_id;
            END IF;

            INSERT INTO public.lookup_values (lookup_key_id, institute_id, value_code, value_name, description, sort_order, status)
            SELECT v_inst_key_id, v_inst.id, r.value_code, r.value_name, r.val_desc, r.sort_order, 'ACTIVE'
            WHERE NOT EXISTS (
                SELECT 1 FROM public.lookup_values lv
                WHERE lv.lookup_key_id = v_inst_key_id
                  AND lv.status = 'ACTIVE'
                  AND lv.deleted_at IS NULL
                  AND (UPPER(lv.value_code) = UPPER(r.value_code)
                       OR UPPER(TRIM(lv.value_name)) = UPPER(TRIM(r.value_name)))
            )
            ON CONFLICT DO NOTHING;
        END LOOP;
    END LOOP;
END $$;

-- 2. Extend partner onboarding & payment tables for international KYC + gateway QR/bank metadata
ALTER TABLE public.partner_applications
    ADD COLUMN IF NOT EXISTS country_code TEXT NOT NULL DEFAULT 'IN',
    ADD COLUMN IF NOT EXISTS id_proof_type TEXT NOT NULL DEFAULT 'Aadhaar',
    ADD COLUMN IF NOT EXISTS tax_id_masked TEXT NOT NULL DEFAULT '';

ALTER TABLE public.partner_kyc_records
    ADD COLUMN IF NOT EXISTS country TEXT NOT NULL DEFAULT 'India',
    ADD COLUMN IF NOT EXISTS id_proof_type TEXT NOT NULL DEFAULT 'Aadhaar',
    ADD COLUMN IF NOT EXISTS tax_id_masked TEXT NOT NULL DEFAULT '';

ALTER TABLE public.partner_payments
    ADD COLUMN IF NOT EXISTS bank_code TEXT NULL,
    ADD COLUMN IF NOT EXISTS gateway_qr_id TEXT NULL,
    ADD COLUMN IF NOT EXISTS gateway_qr_image_url TEXT NULL,
    ADD COLUMN IF NOT EXISTS method_details JSONB NOT NULL DEFAULT '{}'::jsonb;

CREATE INDEX IF NOT EXISTS idx_partner_payments_qr_id
    ON public.partner_payments (gateway_qr_id)
    WHERE gateway_qr_id IS NOT NULL;

-- 3. Disable customer-side payment gateway override so Portal strictly controls active provider
UPDATE public.platform_settings
SET value_json = COALESCE(value_json, '{}'::jsonb)
    || jsonb_build_object('allow_customer_gateway_choice', FALSE),
    updated_at = NOW()
WHERE setting_key = 'payment_gateway';

-- Keep mobile OTP optional all the way through final partner activation (email OTP remains required)
UPDATE public.partner_onboarding_configs
SET config_value = COALESCE(config_value, '{}'::jsonb)
    || jsonb_build_object('require_mobile_verified', FALSE),
    updated_at = NOW()
WHERE config_key = 'activation_prerequisites';

-- 4. Update stored procedures to serve & persist new columns cleanly
CREATE OR REPLACE FUNCTION public.fn_partner_get_public_program_bundle()
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
    SELECT jsonb_build_object(
        'plans', public.fn_partner_list_public_plans(),
        'zones', public.fn_partner_list_public_zones(NULL, NULL, NULL),
        'program_content', public.fn_partner_get_config('program_content'),
        'financial_criteria', public.fn_partner_get_config('financial_criteria'),
        'activation_prerequisites', public.fn_partner_get_config('activation_prerequisites'),
        'lookups', (
            SELECT COALESCE(jsonb_object_agg(grp.key_code, grp.items), '{}'::jsonb)
            FROM (
                SELECT UPPER(k.key_code) AS key_code,
                       jsonb_agg(jsonb_build_object(
                           'id', v.id::text,
                           'code', v.value_code,
                           'label', v.value_name,
                           'description', COALESCE(v.description, ''),
                           'sort_order', COALESCE(v.sort_order, 10)
                       ) ORDER BY COALESCE(v.sort_order, 10) ASC, v.value_name ASC) AS items
                FROM public.platform_lookup_keys k
                JOIN public.platform_lookup_values v ON v.lookup_key_id = k.id
                WHERE UPPER(k.key_code) = ANY(ARRAY[
                    'GENDER',
                    'PARTNER_BUSINESS_TYPE',
                    'INDIA_STATE',
                    'PARTNER_COUNTRY',
                    'INTERNATIONAL_ID_TYPE',
                    'NETBANKING_BANK',
                    'PARTNER_SALARY_RANGE',
                    'PARTNER_TURNOVER_RANGE',
                    'PARTNER_INVESTMENT_BUDGET',
                    'PARTNER_BUSINESS_CATEGORY',
                    'PARTNER_EXPERIENCE',
                    'PARTNER_COVERAGE_RADIUS',
                    'PARTNER_REG_TYPE',
                    'PARTNER_FUNDING_TYPE',
                    'PARTNER_ZONE_TYPE'
                ])
                  AND k.deleted_at IS NULL
                  AND v.deleted_at IS NULL
                  AND UPPER(COALESCE(k.status, 'ACTIVE')) = 'ACTIVE'
                  AND UPPER(COALESCE(v.status, 'ACTIVE')) = 'ACTIVE'
                GROUP BY UPPER(k.key_code)
            ) grp
        )
    );
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_app_get_bundle(
    p_app_id UUID,
    p_include_internal BOOLEAN DEFAULT FALSE
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_app JSONB;
    v_kyc JSONB;
    v_docs JSONB;
    v_loan JSONB;
    v_payments JSONB;
    v_latest_pay JSONB;
    v_history JSONB;
BEGIN
    SELECT to_jsonb(a) || jsonb_build_object(
        'id', a.id::text,
        'id_str', a.id::text,
        'zone_id', a.zone_id::text,
        'zone_id_str', a.zone_id::text,
        'plan_id', a.plan_id::text,
        'plan_id_str', a.plan_id::text,
        'partner_id', a.partner_id::text,
        'partner_id_str', a.partner_id::text,
        'assigned_reviewer_id', a.assigned_reviewer_id::text,
        'base_amount', a.base_amount::float8,
        'zone_surcharge', a.zone_surcharge::float8,
        'discount_amount', a.discount_amount::float8,
        'tax_amount', a.tax_amount::float8,
        'total_payable', a.total_payable::float8
    ) INTO v_app
    FROM public.partner_applications a
    WHERE a.id = p_app_id AND a.deleted_at IS NULL;

    IF v_app IS NULL THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Partner application not found');
    END IF;

    IF NOT COALESCE(p_include_internal, FALSE) THEN
        v_app := v_app - 'internal_notes' - 'resume_token_hash';
    END IF;

    SELECT jsonb_build_object(
        'id', k.id::text,
        'country', k.country,
        'id_proof_type', k.id_proof_type,
        'pan_masked', k.pan_masked,
        'tax_id_masked', k.tax_id_masked,
        'pan_verified', k.pan_verified,
        'aadhaar_last4', k.aadhaar_last4,
        'aadhaar_token_ref', CASE WHEN COALESCE(p_include_internal, FALSE) THEN k.aadhaar_token_ref ELSE NULL END,
        'aadhaar_verified', k.aadhaar_verified,
        'gstin', k.gstin,
        'gst_verified', k.gst_verified,
        'business_reg_number', k.business_reg_number,
        'verification_status', k.verification_status,
        'reviewer_notes', CASE WHEN COALESCE(p_include_internal, FALSE) THEN k.reviewer_notes ELSE NULL END,
        'public_notes', k.public_notes,
        'verified_at', k.verified_at
    ) INTO v_kyc
    FROM public.partner_kyc_records k
    WHERE k.application_id = p_app_id;

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', d.id::text,
        'document_type', d.document_type,
        'file_name', d.file_name,
        'mime_type', d.mime_type,
        'file_size_bytes', d.file_size_bytes,
        'review_status', d.review_status,
        'reviewer_notes', d.reviewer_notes,
        'created_at', d.created_at
    ) ORDER BY d.created_at DESC), '[]'::jsonb)
    INTO v_docs
    FROM public.partner_documents d
    WHERE d.application_id = p_app_id;

    SELECT to_jsonb(l) || jsonb_build_object(
        'id', l.id::text,
        'application_id', l.application_id::text,
        'assigned_finance_reviewer_id', l.assigned_finance_reviewer_id::text,
        'requested_financing_amount', l.requested_financing_amount::float8
    ) INTO v_loan
    FROM public.partner_loan_applications l
    WHERE l.application_id = p_app_id;

    IF v_loan IS NOT NULL AND NOT COALESCE(p_include_internal, FALSE) THEN
        v_loan := v_loan - 'internal_comments' - 'assigned_finance_reviewer_id';
    END IF;

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', p.id::text,
        'transaction_ref', p.transaction_ref,
        'total_amount', p.total_amount::float8,
        'payment_method', p.payment_method,
        'gateway_name', p.gateway_name,
        'gateway_provider', p.gateway_provider,
        'gateway_order_id', p.gateway_order_id,
        'gateway_session_id', p.gateway_session_id,
        'gateway_payment_id', p.gateway_payment_id,
        'gateway_qr_id', p.gateway_qr_id,
        'gateway_qr_image_url', p.gateway_qr_image_url,
        'bank_code', p.bank_code,
        'method_details', p.method_details,
        'status', p.status,
        'paid_at', p.paid_at,
        'created_at', p.created_at
    ) ORDER BY p.created_at DESC), '[]'::jsonb)
    INTO v_payments
    FROM public.partner_payments p
    WHERE p.application_id = p_app_id;

    v_latest_pay := CASE WHEN jsonb_array_length(v_payments) > 0 THEN v_payments -> 0 ELSE NULL END;

    SELECT COALESCE(jsonb_agg(q ORDER BY q.created_at DESC), '[]'::jsonb)
    INTO v_history
    FROM (
        SELECT h.previous_status, h.new_status,
               CASE WHEN COALESCE(p_include_internal, FALSE) THEN h.actor_email ELSE NULL END AS actor_email,
               CASE WHEN COALESCE(p_include_internal, FALSE) THEN h.actor_role ELSE NULL END AS actor_role,
               h.reason, h.is_public, h.created_at
        FROM public.partner_status_history h
        WHERE h.application_id = p_app_id
          AND (COALESCE(p_include_internal, FALSE) OR h.is_public = TRUE)
        ORDER BY h.created_at DESC
        LIMIT 30
    ) q;

    RETURN jsonb_build_object(
        'success', TRUE,
        'data', jsonb_build_object(
            'application', v_app,
            'kyc', v_kyc,
            'documents', v_docs,
            'loan', v_loan,
            'latest_payment', v_latest_pay,
            'payments', v_payments,
            'history', v_history
        )
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_app_save_personal_kyc(
    p_app_id UUID,
    p_payload JSONB
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_curr public.partner_applications%ROWTYPE;
    v_reg_type TEXT := COALESCE(p_payload ->> 'registration_type', 'individual');
    v_country TEXT := COALESCE(NULLIF(BTRIM(p_payload ->> 'country'), ''), 'India');
    v_country_code TEXT := COALESCE(NULLIF(BTRIM(p_payload ->> 'country_code'), ''), 'IN');
    v_id_proof_type TEXT := COALESCE(NULLIF(BTRIM(p_payload ->> 'id_proof_type'), ''), CASE WHEN LOWER(v_country) = 'india' THEN 'Aadhaar' ELSE 'Passport' END);
    v_email TEXT := COALESCE(p_payload ->> 'email', '');
    v_phone TEXT := COALESCE(p_payload ->> 'phone', '');
    v_email_ver BOOLEAN := COALESCE((p_payload ->> 'email_verified')::boolean, FALSE);
    v_phone_ver BOOLEAN := COALESCE((p_payload ->> 'phone_verified')::boolean, FALSE);
    v_pan_masked TEXT := COALESCE(p_payload ->> 'pan_masked', '');
    v_tax_id_masked TEXT := COALESCE(p_payload ->> 'tax_id_masked', '');
    v_pan_hash TEXT := COALESCE(p_payload ->> 'pan_hash', '');
    v_adh_last4 TEXT := COALESCE(p_payload ->> 'aadhaar_last4', '');
    v_adh_hash TEXT := COALESCE(p_payload ->> 'aadhaar_hash', '');
    v_adh_tok TEXT := COALESCE(p_payload ->> 'aadhaar_token_ref', '');
    v_gstin TEXT := COALESCE(p_payload ->> 'gstin', '');
    v_bus_reg TEXT := COALESCE(p_payload ->> 'business_registration_number', '');
    v_kyc_ok BOOLEAN := COALESCE((p_payload ->> 'kyc_ok')::boolean, FALSE);
    v_consent_ok BOOLEAN := COALESCE((p_payload ->> 'consent_ok')::boolean, FALSE);
    v_target_step INTEGER := GREATEST(COALESCE((p_payload ->> 'target_step')::int, 1), 1);
    v_next_status TEXT := COALESCE(p_payload ->> 'next_status', 'DRAFT');
    v_draft_save BOOLEAN := COALESCE((p_payload ->> 'draft_save')::boolean, FALSE);
    v_updated public.partner_applications%ROWTYPE;
BEGIN
    SELECT * INTO v_curr FROM public.partner_applications WHERE id = p_app_id AND deleted_at IS NULL FOR UPDATE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Partner application not found');
    END IF;

    UPDATE public.partner_applications
    SET registration_type = v_reg_type,
        full_name = COALESCE(p_payload ->> 'full_name', ''),
        date_of_birth = COALESCE(p_payload ->> 'date_of_birth', ''),
        gender = COALESCE(p_payload ->> 'gender', ''),
        father_or_spouse_name = COALESCE(p_payload ->> 'father_or_spouse_name', ''),
        legal_business_name = COALESCE(p_payload ->> 'legal_business_name', ''),
        business_type = COALESCE(p_payload ->> 'business_type', ''),
        authorized_representative = COALESCE(p_payload ->> 'authorized_representative', ''),
        business_registration_number = v_bus_reg,
        gstin = v_gstin,
        email = COALESCE(NULLIF(v_email, ''), email),
        phone = COALESCE(NULLIF(v_phone, ''), phone),
        email_verified = v_email_ver,
        phone_verified = v_phone_ver,
        address = COALESCE(p_payload ->> 'address', ''),
        country = v_country,
        country_code = v_country_code,
        id_proof_type = v_id_proof_type,
        state = COALESCE(p_payload ->> 'state', ''),
        district = COALESCE(p_payload ->> 'district', ''),
        city = COALESCE(p_payload ->> 'city', ''),
        pincode = COALESCE(p_payload ->> 'pincode', ''),
        pan_masked = COALESCE(NULLIF(v_pan_masked, ''), NULLIF(v_tax_id_masked, ''), pan_masked),
        tax_id_masked = COALESCE(NULLIF(v_tax_id_masked, ''), NULLIF(v_pan_masked, ''), tax_id_masked),
        aadhaar_last4 = COALESCE(NULLIF(v_adh_last4, ''), aadhaar_last4),
        declarations_accepted = COALESCE((p_payload ->> 'declarations_accepted')::boolean, FALSE),
        terms_accepted = COALESCE((p_payload ->> 'terms_accepted')::boolean, FALSE),
        consent_timestamp = CASE WHEN v_consent_ok THEN COALESCE(consent_timestamp, NOW()) ELSE consent_timestamp END,
        current_step = GREATEST(COALESCE(current_step, 1), v_target_step),
        updated_at = NOW()
    WHERE id = p_app_id
    RETURNING * INTO v_updated;

    IF v_pan_masked <> '' OR v_tax_id_masked <> '' OR v_adh_last4 <> '' OR v_gstin <> '' OR v_bus_reg <> '' THEN
        INSERT INTO public.partner_kyc_records (
            application_id, registration_type, country, id_proof_type,
            pan_masked, tax_id_masked, pan_hash, pan_verified,
            aadhaar_last4, aadhaar_hash, aadhaar_token_ref, aadhaar_verified,
            gstin, gst_verified, business_reg_number, verification_status
        ) VALUES (
            p_app_id, v_reg_type, v_country, v_id_proof_type,
            COALESCE(NULLIF(v_pan_masked, ''), v_tax_id_masked),
            COALESCE(NULLIF(v_tax_id_masked, ''), v_pan_masked),
            v_pan_hash, (v_pan_masked <> '' OR v_tax_id_masked <> ''),
            v_adh_last4, COALESCE(NULLIF(v_adh_hash, ''), ''), v_adh_tok, (v_adh_last4 <> ''),
            v_gstin, (v_gstin <> ''), v_bus_reg, CASE WHEN v_kyc_ok THEN 'under_review' ELSE 'pending' END
        )
        ON CONFLICT (application_id) DO UPDATE SET
            registration_type = EXCLUDED.registration_type,
            country = EXCLUDED.country,
            id_proof_type = EXCLUDED.id_proof_type,
            pan_masked = COALESCE(NULLIF(EXCLUDED.pan_masked, ''), public.partner_kyc_records.pan_masked),
            tax_id_masked = COALESCE(NULLIF(EXCLUDED.tax_id_masked, ''), public.partner_kyc_records.tax_id_masked),
            pan_hash = COALESCE(NULLIF(EXCLUDED.pan_hash, ''), public.partner_kyc_records.pan_hash),
            pan_verified = (COALESCE(NULLIF(EXCLUDED.pan_masked, ''), NULLIF(EXCLUDED.tax_id_masked, ''), public.partner_kyc_records.pan_masked) <> ''),
            aadhaar_last4 = COALESCE(NULLIF(EXCLUDED.aadhaar_last4, ''), public.partner_kyc_records.aadhaar_last4),
            aadhaar_hash = COALESCE(NULLIF(EXCLUDED.aadhaar_hash, ''), public.partner_kyc_records.aadhaar_hash),
            gstin = EXCLUDED.gstin,
            gst_verified = EXCLUDED.gst_verified,
            business_reg_number = EXCLUDED.business_reg_number,
            verification_status = CASE WHEN v_kyc_ok THEN 'under_review' ELSE public.partner_kyc_records.verification_status END,
            updated_at = NOW();
    END IF;

    IF v_curr.status IN ('DRAFT', 'EMAIL_VERIFICATION_PENDING', 'PHONE_VERIFICATION_PENDING', 'KYC_PENDING', 'KYC_DOCUMENTS_REQUIRED', 'KYC_REJECTED')
       AND v_next_status <> v_curr.status THEN
        PERFORM public.fn_partner_transition_app_status(
            p_app_id,
            v_next_status,
            NULL,
            COALESCE(NULLIF(v_email, ''), NULLIF(v_curr.email, ''), 'applicant'),
            'applicant',
            CASE WHEN v_draft_save THEN 'Partial onboarding draft saved.' ELSE 'Personal/Business and tokenized KYC details saved.' END,
            TRUE,
            '{}'::jsonb,
            '{}'::jsonb
        );
        SELECT * INTO v_updated FROM public.partner_applications WHERE id = p_app_id;
    END IF;

    RETURN jsonb_build_object(
        'success', TRUE,
        'application', to_jsonb(v_updated) || jsonb_build_object(
            'id', v_updated.id::text,
            'id_str', v_updated.id::text,
            'zone_id', v_updated.zone_id::text,
            'plan_id', v_updated.plan_id::text,
            'partner_id', v_updated.partner_id::text
        )
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_payment_initiate(
    p_app_id UUID,
    p_payload JSONB
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_curr public.partner_applications%ROWTYPE;
    v_pay RECORD;
BEGIN
    SELECT * INTO v_curr FROM public.partner_applications WHERE id = p_app_id AND deleted_at IS NULL FOR UPDATE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Partner application not found');
    END IF;

    INSERT INTO public.partner_payments (
        transaction_ref, application_id, plan_code, base_amount, zone_surcharge,
        tax_amount, discount_amount, total_amount, payment_method, gateway_name, gateway_provider,
        gateway_order_id, gateway_session_id, gateway_virtual_account_id, virtual_account_json,
        upi_qr_data, gateway_qr_id, gateway_qr_image_url, bank_code, method_details,
        idempotency_key, status
    ) VALUES (
        p_payload ->> 'transaction_ref',
        p_app_id,
        COALESCE(p_payload ->> 'plan_code', ''),
        COALESCE((p_payload ->> 'base_amount')::numeric, 0),
        COALESCE((p_payload ->> 'zone_surcharge')::numeric, 0),
        COALESCE((p_payload ->> 'tax_amount')::numeric, 0),
        COALESCE((p_payload ->> 'discount_amount')::numeric, 0),
        COALESCE((p_payload ->> 'total_amount')::numeric, 0),
        COALESCE(p_payload ->> 'payment_method', 'upi'),
        COALESCE(p_payload ->> 'gateway_name', 'upi_direct'),
        COALESCE(p_payload ->> 'gateway_provider', 'UPI_DIRECT'),
        p_payload ->> 'gateway_order_id',
        NULLIF(p_payload ->> 'gateway_session_id', ''),
        NULLIF(p_payload ->> 'gateway_virtual_account_id', ''),
        COALESCE(p_payload -> 'virtual_account_json', '{}'::jsonb),
        p_payload ->> 'upi_qr_data',
        NULLIF(p_payload ->> 'gateway_qr_id', ''),
        NULLIF(p_payload ->> 'gateway_qr_image_url', ''),
        NULLIF(p_payload ->> 'bank_code', ''),
        COALESCE(p_payload -> 'method_details', '{}'::jsonb),
        p_payload ->> 'idempotency_key',
        'pending'
    )
    RETURNING id::text AS id, transaction_ref, total_amount::float8 AS total_amount,
              payment_method, gateway_name, gateway_provider, gateway_order_id,
              gateway_session_id, gateway_virtual_account_id, virtual_account_json,
              upi_qr_data, gateway_qr_id, gateway_qr_image_url, bank_code, method_details,
              status, created_at
    INTO v_pay;

    IF v_curr.status IN ('PLAN_SELECTION_PENDING', 'PAYMENT_PENDING') THEN
        PERFORM public.fn_partner_transition_app_status(
            p_app_id, 'PAYMENT_VERIFICATION_PENDING', NULL,
            COALESCE(NULLIF(v_curr.email, ''), 'applicant'), 'applicant',
            format('Payment order %s initiated (%s / %s).', p_payload ->> 'transaction_ref', UPPER(COALESCE(p_payload ->> 'payment_method', 'upi')), COALESCE(p_payload ->> 'gateway_provider', 'UPI_DIRECT')),
            TRUE, '{}'::jsonb, '{}'::jsonb
        );
    END IF;

    RETURN jsonb_build_object(
        'success', TRUE,
        'payment', jsonb_build_object(
            'id', v_pay.id,
            'transaction_ref', v_pay.transaction_ref,
            'total_amount', v_pay.total_amount,
            'payment_method', v_pay.payment_method,
            'gateway_name', v_pay.gateway_name,
            'gateway_provider', v_pay.gateway_provider,
            'gateway_order_id', v_pay.gateway_order_id,
            'gateway_session_id', v_pay.gateway_session_id,
            'gateway_virtual_account_id', v_pay.gateway_virtual_account_id,
            'virtual_account_json', v_pay.virtual_account_json,
            'upi_qr_data', v_pay.upi_qr_data,
            'gateway_qr_id', v_pay.gateway_qr_id,
            'gateway_qr_image_url', v_pay.gateway_qr_image_url,
            'bank_code', v_pay.bank_code,
            'method_details', v_pay.method_details,
            'status', v_pay.status,
            'created_at', v_pay.created_at
        )
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_payment_find_for_verify(
    p_payment_id UUID,
    p_app_id UUID
)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
    SELECT jsonb_build_object(
        'id', id::text,
        'application_id', application_id::text,
        'partner_id', partner_id::text,
        'transaction_ref', transaction_ref,
        'plan_code', plan_code,
        'base_amount', base_amount::float8,
        'zone_surcharge', zone_surcharge::float8,
        'tax_amount', tax_amount::float8,
        'total_amount', total_amount::float8,
        'payment_method', payment_method,
        'gateway_name', gateway_name,
        'gateway_provider', gateway_provider,
        'gateway_order_id', gateway_order_id,
        'gateway_session_id', gateway_session_id,
        'gateway_payment_id', gateway_payment_id,
        'gateway_qr_id', gateway_qr_id,
        'gateway_qr_image_url', gateway_qr_image_url,
        'bank_code', bank_code,
        'method_details', method_details,
        'status', status,
        'paid_at', paid_at
    )
    FROM public.partner_payments
    WHERE id = p_payment_id AND application_id = p_app_id
    LIMIT 1;
$$;

DROP FUNCTION IF EXISTS public.fn_partner_payment_find_for_webhook(TEXT, TEXT, TEXT, TEXT);

CREATE OR REPLACE FUNCTION public.fn_partner_payment_find_for_webhook(
    p_gateway_va_id TEXT DEFAULT NULL,
    p_gateway_order_id TEXT DEFAULT NULL,
    p_gateway_session_id TEXT DEFAULT NULL,
    p_transaction_ref TEXT DEFAULT NULL,
    p_gateway_qr_id TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
    SELECT jsonb_build_object(
        'id', id::text,
        'application_id', application_id::text,
        'partner_id', partner_id::text,
        'transaction_ref', transaction_ref,
        'plan_code', plan_code,
        'base_amount', base_amount::float8,
        'zone_surcharge', zone_surcharge::float8,
        'tax_amount', tax_amount::float8,
        'total_amount', total_amount::float8,
        'gateway_name', gateway_name,
        'gateway_provider', gateway_provider,
        'gateway_qr_id', gateway_qr_id,
        'status', status
    )
    FROM public.partner_payments
    WHERE (NULLIF(p_gateway_va_id, '') IS NOT NULL AND gateway_virtual_account_id = p_gateway_va_id)
       OR (NULLIF(p_gateway_order_id, '') IS NOT NULL AND gateway_order_id = p_gateway_order_id)
       OR (NULLIF(p_gateway_session_id, '') IS NOT NULL AND gateway_session_id = p_gateway_session_id)
       OR (NULLIF(p_transaction_ref, '') IS NOT NULL AND transaction_ref = p_transaction_ref)
       OR (NULLIF(p_gateway_qr_id, '') IS NOT NULL AND gateway_qr_id = p_gateway_qr_id)
    LIMIT 1;
$$;

GRANT EXECUTE ON FUNCTION public.fn_partner_get_public_program_bundle() TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_app_get_bundle(UUID, BOOLEAN) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_app_save_personal_kyc(UUID, JSONB) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_payment_initiate(UUID, JSONB) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_payment_find_for_verify(UUID, UUID) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_payment_find_for_webhook(TEXT, TEXT, TEXT, TEXT, TEXT) TO postgres, service_role;

COMMIT;
