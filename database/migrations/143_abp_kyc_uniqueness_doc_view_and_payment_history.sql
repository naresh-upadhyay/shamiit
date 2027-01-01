-- ============================================================================
-- Migration 143: ABP KYC Uniqueness, Loan Document Preview/Download & Payment History
-- Fixes Defect 1 (ABP Aadhaar & PAN saving + cross-user uniqueness),
--       Defect 2 (Loan / Onboarding uploaded documents viewable & downloadable),
--       Defect 8 (Partner Subscription tab Invoices & Payment History).
-- ============================================================================

BEGIN;

-- ----------------------------------------------------------------------------
-- 1. Persist KYC identity hashes & masked values on master_partners & kyc records
-- ----------------------------------------------------------------------------
ALTER TABLE IF EXISTS public.master_partners
    ADD COLUMN IF NOT EXISTS pan_masked TEXT DEFAULT '' NOT NULL,
    ADD COLUMN IF NOT EXISTS pan_hash TEXT DEFAULT '' NOT NULL,
    ADD COLUMN IF NOT EXISTS aadhaar_last4 TEXT DEFAULT '' NOT NULL,
    ADD COLUMN IF NOT EXISTS aadhaar_hash TEXT DEFAULT '' NOT NULL,
    ADD COLUMN IF NOT EXISTS owner_pan_masked TEXT DEFAULT '' NOT NULL,
    ADD COLUMN IF NOT EXISTS owner_pan_hash TEXT DEFAULT '' NOT NULL,
    ADD COLUMN IF NOT EXISTS owner_aadhaar_last4 TEXT DEFAULT '' NOT NULL,
    ADD COLUMN IF NOT EXISTS owner_aadhaar_hash TEXT DEFAULT '' NOT NULL,
    ADD COLUMN IF NOT EXISTS msme_number TEXT DEFAULT '' NOT NULL;

ALTER TABLE IF EXISTS public.partner_kyc_records
    ADD COLUMN IF NOT EXISTS owner_pan_hash TEXT DEFAULT '' NOT NULL,
    ADD COLUMN IF NOT EXISTS owner_aadhaar_hash TEXT DEFAULT '' NOT NULL;

CREATE INDEX IF NOT EXISTS idx_master_partners_pan_hash ON public.master_partners(pan_hash) WHERE COALESCE(pan_hash, '') <> '' AND deleted_at IS NULL;
CREATE INDEX IF NOT EXISTS idx_master_partners_aadhaar_hash ON public.master_partners(aadhaar_hash) WHERE COALESCE(aadhaar_hash, '') <> '' AND deleted_at IS NULL;
CREATE INDEX IF NOT EXISTS idx_master_partners_owner_pan_hash ON public.master_partners(owner_pan_hash) WHERE COALESCE(owner_pan_hash, '') <> '' AND deleted_at IS NULL;
CREATE INDEX IF NOT EXISTS idx_master_partners_owner_aadhaar_hash ON public.master_partners(owner_aadhaar_hash) WHERE COALESCE(owner_aadhaar_hash, '') <> '' AND deleted_at IS NULL;
CREATE INDEX IF NOT EXISTS idx_partner_kyc_owner_pan_hash ON public.partner_kyc_records(owner_pan_hash) WHERE COALESCE(owner_pan_hash, '') <> '';
CREATE INDEX IF NOT EXISTS idx_partner_kyc_owner_aadhaar_hash ON public.partner_kyc_records(owner_aadhaar_hash) WHERE COALESCE(owner_aadhaar_hash, '') <> '';

-- ----------------------------------------------------------------------------
-- 2. Backfill existing partners, KYC linkage, documents & payment history
-- ----------------------------------------------------------------------------
UPDATE public.partner_kyc_records k
SET partner_id = pa.partner_id,
    updated_at = NOW()
FROM public.partner_applications pa
WHERE k.application_id = pa.id
  AND k.partner_id IS NULL
  AND pa.partner_id IS NOT NULL;

UPDATE public.partner_documents d
SET partner_id = pa.partner_id
FROM public.partner_applications pa
WHERE d.application_id = pa.id
  AND d.partner_id IS NULL
  AND pa.partner_id IS NOT NULL;

UPDATE public.partner_payments pp
SET partner_id = pa.partner_id
FROM public.partner_applications pa
WHERE pp.application_id = pa.id
  AND pp.partner_id IS NULL
  AND pa.partner_id IS NOT NULL;

WITH latest_kyc AS (
    SELECT DISTINCT ON (COALESCE(k.partner_id, pa.partner_id))
        COALESCE(k.partner_id, pa.partner_id) AS pid,
        COALESCE(NULLIF(k.pan_masked, ''), NULLIF(k.tax_id_masked, ''), NULLIF(pa.pan_masked, ''), '') AS pan_masked,
        COALESCE(NULLIF(k.pan_hash, ''), '') AS pan_hash,
        COALESCE(NULLIF(k.aadhaar_last4, ''), NULLIF(pa.aadhaar_last4, ''), '') AS aadhaar_last4,
        COALESCE(NULLIF(k.aadhaar_hash, ''), '') AS aadhaar_hash,
        COALESCE(NULLIF(k.owner_pan_masked, ''), NULLIF(pa.owner_pan_masked, ''), '') AS owner_pan_masked,
        COALESCE(NULLIF(k.owner_pan_hash, ''), '') AS owner_pan_hash,
        COALESCE(NULLIF(k.owner_aadhaar_last4, ''), NULLIF(pa.owner_aadhaar_last4, ''), '') AS owner_aadhaar_last4,
        COALESCE(NULLIF(k.owner_aadhaar_hash, ''), '') AS owner_aadhaar_hash,
        COALESCE(NULLIF(k.gstin, ''), NULLIF(pa.gstin, ''), '') AS gstin,
        COALESCE(NULLIF(k.msme_number, ''), NULLIF(pa.msme_number, ''), '') AS msme_number
    FROM public.partner_applications pa
    LEFT JOIN public.partner_kyc_records k ON k.application_id = pa.id
    WHERE COALESCE(k.partner_id, pa.partner_id) IS NOT NULL
    ORDER BY COALESCE(k.partner_id, pa.partner_id), pa.activated_at DESC NULLS LAST, pa.created_at DESC
)
UPDATE public.master_partners mp
SET pan_masked = COALESCE(NULLIF(mp.pan_masked, ''), lk.pan_masked, ''),
    pan_hash = COALESCE(NULLIF(mp.pan_hash, ''), lk.pan_hash, ''),
    aadhaar_last4 = COALESCE(NULLIF(mp.aadhaar_last4, ''), lk.aadhaar_last4, ''),
    aadhaar_hash = COALESCE(NULLIF(mp.aadhaar_hash, ''), lk.aadhaar_hash, ''),
    owner_pan_masked = COALESCE(NULLIF(mp.owner_pan_masked, ''), lk.owner_pan_masked, ''),
    owner_pan_hash = COALESCE(NULLIF(mp.owner_pan_hash, ''), lk.owner_pan_hash, ''),
    owner_aadhaar_last4 = COALESCE(NULLIF(mp.owner_aadhaar_last4, ''), lk.owner_aadhaar_last4, ''),
    owner_aadhaar_hash = COALESCE(NULLIF(mp.owner_aadhaar_hash, ''), lk.owner_aadhaar_hash, ''),
    gst_number = COALESCE(NULLIF(mp.gst_number, ''), lk.gstin, ''),
    msme_number = COALESCE(NULLIF(mp.msme_number, ''), lk.msme_number, ''),
    updated_at = NOW()
FROM latest_kyc lk
WHERE mp.id = lk.pid;

-- Backfill subscription_payments & paid subscription_invoices from existing successful partner_payments
INSERT INTO public.subscription_invoices (
    id, invoice_number, institute_id, plan_id, billing_cycle, subtotal, tax_amount,
    discount_amount, total_amount, currency, status, due_date, paid_at,
    billing_period_start, billing_period_end, notes, coupon_code
)
SELECT
    pp.id,
    'INV-' || COALESCE(NULLIF(BTRIM(pp.transaction_ref), ''), UPPER(SUBSTRING(REPLACE(pp.id::text, '-', '') FROM 1 FOR 10))),
    COALESCE(pp.partner_id, pa.partner_id),
    pa.plan_id,
    'yearly',
    COALESCE(pp.base_amount, pp.total_amount, 0),
    COALESCE(pp.tax_amount, 0),
    COALESCE(pp.discount_amount, 0),
    COALESCE(pp.total_amount, 0),
    COALESCE(NULLIF(BTRIM(pp.currency), ''), 'INR'),
    'paid',
    COALESCE(pp.paid_at, pp.created_at),
    COALESCE(pp.paid_at, pp.created_at),
    COALESCE(pp.paid_at, pp.created_at),
    COALESCE(pp.paid_at, pp.created_at) + INTERVAL '365 days',
    'Partner Onboarding Payment (' || COALESCE(pp.payment_method, 'gateway') || ')',
    pa.coupon_code
FROM public.partner_payments pp
JOIN public.partner_applications pa ON pa.id = pp.application_id
WHERE LOWER(COALESCE(pp.status, '')) = 'successful'
  AND COALESCE(pp.partner_id, pa.partner_id) IS NOT NULL
  AND EXISTS (SELECT 1 FROM public.institutes ins WHERE ins.id = COALESCE(pp.partner_id, pa.partner_id))
  AND NOT EXISTS (
      SELECT 1 FROM public.subscription_invoices si
      WHERE si.id = pp.id OR si.invoice_number = 'INV-' || COALESCE(NULLIF(BTRIM(pp.transaction_ref), ''), UPPER(SUBSTRING(REPLACE(pp.id::text, '-', '') FROM 1 FOR 10)))
  );

INSERT INTO public.subscription_payments (
    invoice_id, institute_id, gateway, gateway_order_id, gateway_payment_id,
    idempotency_key, amount, currency, status, webhook_verified, raw_event
)
SELECT
    si.id,
    COALESCE(pp.partner_id, pa.partner_id),
    CASE LOWER(COALESCE(NULLIF(BTRIM(pp.gateway_provider), ''), NULLIF(BTRIM(pp.gateway_name), ''), NULLIF(BTRIM(pp.payment_method), ''), 'razorpay'))
        WHEN 'razorpay' THEN 'razorpay'
        WHEN 'zoho_payments' THEN 'zoho_payments'
        WHEN 'zoho' THEN 'zoho_payments'
        WHEN 'razorpay_smart_collect' THEN 'razorpay_smart_collect'
        WHEN 'smart_collect' THEN 'razorpay_smart_collect'
        WHEN 'stripe' THEN 'stripe'
        WHEN 'cashfree' THEN 'cashfree'
        WHEN 'upi' THEN 'upi'
        WHEN 'bank_transfer' THEN 'bank_transfer'
        WHEN 'netbanking' THEN 'bank_transfer'
        ELSE 'manual'
    END,
    pp.gateway_order_id,
    COALESCE(NULLIF(BTRIM(pp.gateway_payment_id), ''), pp.transaction_ref),
    'partner-pay:' || pp.id::text,
    COALESCE(pp.total_amount, 0),
    COALESCE(NULLIF(BTRIM(pp.currency), ''), 'INR'),
    'captured',
    TRUE,
    jsonb_build_object('source', 'partner_payments', 'partner_payment_id', pp.id::text, 'transaction_ref', pp.transaction_ref, 'payment_method', pp.payment_method)
FROM public.partner_payments pp
JOIN public.partner_applications pa ON pa.id = pp.application_id
LEFT JOIN public.subscription_invoices si
    ON si.id = pp.id OR si.invoice_number = 'INV-' || COALESCE(NULLIF(BTRIM(pp.transaction_ref), ''), UPPER(SUBSTRING(REPLACE(pp.id::text, '-', '') FROM 1 FOR 10)))
WHERE LOWER(COALESCE(pp.status, '')) = 'successful'
  AND COALESCE(pp.partner_id, pa.partner_id) IS NOT NULL
  AND EXISTS (SELECT 1 FROM public.institutes ins WHERE ins.id = COALESCE(pp.partner_id, pa.partner_id))
  AND NOT EXISTS (
      SELECT 1 FROM public.subscription_payments sp
      WHERE sp.idempotency_key = 'partner-pay:' || pp.id::text
  );

-- ----------------------------------------------------------------------------
-- 3. Single-Source KYC Document Uniqueness Guard SP
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_partner_assert_unique_kyc(
    p_exclude_app_id UUID DEFAULT NULL,
    p_exclude_partner_id UUID DEFAULT NULL,
    p_owner_email TEXT DEFAULT NULL,
    p_pan_hash TEXT DEFAULT NULL,
    p_aadhaar_hash TEXT DEFAULT NULL,
    p_owner_pan_hash TEXT DEFAULT NULL,
    p_owner_aadhaar_hash TEXT DEFAULT NULL,
    p_gstin TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_email TEXT := LOWER(BTRIM(COALESCE(p_owner_email, '')));
    v_pan_h TEXT := BTRIM(COALESCE(p_pan_hash, ''));
    v_adh_h TEXT := BTRIM(COALESCE(p_aadhaar_hash, ''));
    v_opan_h TEXT := BTRIM(COALESCE(p_owner_pan_hash, ''));
    v_oadh_h TEXT := BTRIM(COALESCE(p_owner_aadhaar_hash, ''));
    v_gst TEXT := UPPER(BTRIM(COALESCE(p_gstin, '')));
    v_conflict_name TEXT;
BEGIN
    -- Check active partners in master_partners first
    IF v_pan_h <> '' THEN
        SELECT mp.company_name INTO v_conflict_name
        FROM public.master_partners mp
        WHERE mp.deleted_at IS NULL
          AND LOWER(COALESCE(mp.status, '')) NOT IN ('archived', 'terminated')
          AND (p_exclude_partner_id IS NULL OR mp.id <> p_exclude_partner_id)
          AND (v_email = '' OR LOWER(COALESCE(mp.owner_email, '')) <> v_email)
          AND (mp.pan_hash = v_pan_h OR mp.owner_pan_hash = v_pan_h)
        LIMIT 1;
        IF v_conflict_name IS NOT NULL THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 409, 'error', 'This PAN number is already registered with another partner (' || v_conflict_name || '). Duplicate PAN across two partner accounts is not allowed.');
        END IF;
    END IF;

    IF v_opan_h <> '' THEN
        SELECT mp.company_name INTO v_conflict_name
        FROM public.master_partners mp
        WHERE mp.deleted_at IS NULL
          AND LOWER(COALESCE(mp.status, '')) NOT IN ('archived', 'terminated')
          AND (p_exclude_partner_id IS NULL OR mp.id <> p_exclude_partner_id)
          AND (v_email = '' OR LOWER(COALESCE(mp.owner_email, '')) <> v_email)
          AND (mp.pan_hash = v_opan_h OR mp.owner_pan_hash = v_opan_h)
        LIMIT 1;
        IF v_conflict_name IS NOT NULL THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 409, 'error', 'This Owner/Partner PAN number is already registered with another partner (' || v_conflict_name || ').');
        END IF;
    END IF;

    IF v_adh_h <> '' THEN
        SELECT mp.company_name INTO v_conflict_name
        FROM public.master_partners mp
        WHERE mp.deleted_at IS NULL
          AND LOWER(COALESCE(mp.status, '')) NOT IN ('archived', 'terminated')
          AND (p_exclude_partner_id IS NULL OR mp.id <> p_exclude_partner_id)
          AND (v_email = '' OR LOWER(COALESCE(mp.owner_email, '')) <> v_email)
          AND (mp.aadhaar_hash = v_adh_h OR mp.owner_aadhaar_hash = v_adh_h)
        LIMIT 1;
        IF v_conflict_name IS NOT NULL THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 409, 'error', 'This Aadhaar / National ID number is already registered with another partner (' || v_conflict_name || '). Two partner users cannot share the same Aadhaar.');
        END IF;
    END IF;

    IF v_oadh_h <> '' THEN
        SELECT mp.company_name INTO v_conflict_name
        FROM public.master_partners mp
        WHERE mp.deleted_at IS NULL
          AND LOWER(COALESCE(mp.status, '')) NOT IN ('archived', 'terminated')
          AND (p_exclude_partner_id IS NULL OR mp.id <> p_exclude_partner_id)
          AND (v_email = '' OR LOWER(COALESCE(mp.owner_email, '')) <> v_email)
          AND (mp.aadhaar_hash = v_oadh_h OR mp.owner_aadhaar_hash = v_oadh_h)
        LIMIT 1;
        IF v_conflict_name IS NOT NULL THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 409, 'error', 'This Owner/Partner Aadhaar number is already registered with another partner (' || v_conflict_name || ').');
        END IF;
    END IF;

    IF v_gst <> '' THEN
        SELECT mp.company_name INTO v_conflict_name
        FROM public.master_partners mp
        WHERE mp.deleted_at IS NULL
          AND LOWER(COALESCE(mp.status, '')) NOT IN ('archived', 'terminated')
          AND (p_exclude_partner_id IS NULL OR mp.id <> p_exclude_partner_id)
          AND (v_email = '' OR LOWER(COALESCE(mp.owner_email, '')) <> v_email)
          AND UPPER(COALESCE(mp.gst_number, '')) = v_gst
        LIMIT 1;
        IF v_conflict_name IS NOT NULL THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 409, 'error', 'This GSTIN is already registered with another partner (' || v_conflict_name || ').');
        END IF;
    END IF;

    -- Also check active/in-progress partner applications & KYC records belonging to another applicant
    IF v_pan_h <> '' THEN
        SELECT COALESCE(NULLIF(pa.legal_business_name, ''), NULLIF(pa.full_name, ''), pa.application_code) INTO v_conflict_name
        FROM public.partner_kyc_records k
        JOIN public.partner_applications pa ON pa.id = k.application_id
        WHERE pa.deleted_at IS NULL
          AND UPPER(COALESCE(pa.status, '')) NOT IN ('REJECTED', 'CANCELLED', 'ARCHIVED', 'PAYMENT_EXPIRED')
          AND (p_exclude_app_id IS NULL OR pa.id <> p_exclude_app_id)
          AND (p_exclude_partner_id IS NULL OR pa.partner_id IS DISTINCT FROM p_exclude_partner_id)
          AND (v_email = '' OR LOWER(COALESCE(pa.email, '')) <> v_email)
          AND (k.pan_hash = v_pan_h OR k.owner_pan_hash = v_pan_h)
        LIMIT 1;
        IF v_conflict_name IS NOT NULL THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 409, 'error', 'This PAN number is already linked to another active partner application (' || v_conflict_name || ').');
        END IF;
    END IF;

    IF v_adh_h <> '' THEN
        SELECT COALESCE(NULLIF(pa.legal_business_name, ''), NULLIF(pa.full_name, ''), pa.application_code) INTO v_conflict_name
        FROM public.partner_kyc_records k
        JOIN public.partner_applications pa ON pa.id = k.application_id
        WHERE pa.deleted_at IS NULL
          AND UPPER(COALESCE(pa.status, '')) NOT IN ('REJECTED', 'CANCELLED', 'ARCHIVED', 'PAYMENT_EXPIRED')
          AND (p_exclude_app_id IS NULL OR pa.id <> p_exclude_app_id)
          AND (p_exclude_partner_id IS NULL OR pa.partner_id IS DISTINCT FROM p_exclude_partner_id)
          AND (v_email = '' OR LOWER(COALESCE(pa.email, '')) <> v_email)
          AND (k.aadhaar_hash = v_adh_h OR k.owner_aadhaar_hash = v_adh_h)
        LIMIT 1;
        IF v_conflict_name IS NOT NULL THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 409, 'error', 'This Aadhaar / National ID number is already linked to another active partner application (' || v_conflict_name || ').');
        END IF;
    END IF;

    IF v_gst <> '' THEN
        SELECT COALESCE(NULLIF(pa.legal_business_name, ''), NULLIF(pa.full_name, ''), pa.application_code) INTO v_conflict_name
        FROM public.partner_kyc_records k
        JOIN public.partner_applications pa ON pa.id = k.application_id
        WHERE pa.deleted_at IS NULL
          AND UPPER(COALESCE(pa.status, '')) NOT IN ('REJECTED', 'CANCELLED', 'ARCHIVED', 'PAYMENT_EXPIRED')
          AND (p_exclude_app_id IS NULL OR pa.id <> p_exclude_app_id)
          AND (p_exclude_partner_id IS NULL OR pa.partner_id IS DISTINCT FROM p_exclude_partner_id)
          AND (v_email = '' OR LOWER(COALESCE(pa.email, '')) <> v_email)
          AND UPPER(COALESCE(k.gstin, '')) = v_gst
        LIMIT 1;
        IF v_conflict_name IS NOT NULL THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 409, 'error', 'This GSTIN is already linked to another active partner application (' || v_conflict_name || ').');
        END IF;
    END IF;

    RETURN jsonb_build_object('success', TRUE);
END;
$$;

-- ----------------------------------------------------------------------------
-- 4. Upgrade fn_partner_app_save_personal_kyc with uniqueness guard & owner hashes
-- ----------------------------------------------------------------------------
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
    v_msme TEXT := COALESCE(p_payload ->> 'msme_number', '');
    v_owner_pan_masked TEXT := COALESCE(NULLIF(p_payload ->> 'owner_pan_masked', ''), v_pan_masked);
    v_owner_pan_hash TEXT := COALESCE(NULLIF(p_payload ->> 'owner_pan_hash', ''), v_pan_hash);
    v_owner_adh_last4 TEXT := COALESCE(NULLIF(p_payload ->> 'owner_aadhaar_last4', ''), v_adh_last4);
    v_owner_adh_hash TEXT := COALESCE(NULLIF(p_payload ->> 'owner_aadhaar_hash', ''), v_adh_hash);
    v_kyc_ok BOOLEAN := COALESCE((p_payload ->> 'kyc_ok')::boolean, FALSE);
    v_consent_ok BOOLEAN := COALESCE((p_payload ->> 'consent_ok')::boolean, FALSE);
    v_target_step INTEGER := GREATEST(COALESCE((p_payload ->> 'target_step')::int, 1), 1);
    v_next_status TEXT := COALESCE(p_payload ->> 'next_status', 'DRAFT');
    v_draft_save BOOLEAN := COALESCE((p_payload ->> 'draft_save')::boolean, FALSE);
    v_uniq JSONB;
    v_updated public.partner_applications%ROWTYPE;
BEGIN
    SELECT * INTO v_curr FROM public.partner_applications WHERE id = p_app_id AND deleted_at IS NULL FOR UPDATE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Partner application not found');
    END IF;

    v_uniq := public.fn_partner_assert_unique_kyc(
        p_app_id,
        v_curr.partner_id,
        COALESCE(NULLIF(v_email, ''), v_curr.email),
        v_pan_hash,
        v_adh_hash,
        v_owner_pan_hash,
        v_owner_adh_hash,
        v_gstin
    );
    IF COALESCE((v_uniq ->> 'success')::boolean, TRUE) IS FALSE THEN
        RETURN v_uniq;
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
        msme_number = COALESCE(NULLIF(v_msme, ''), msme_number),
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
        owner_pan_masked = COALESCE(NULLIF(v_owner_pan_masked, ''), owner_pan_masked),
        owner_aadhaar_last4 = COALESCE(NULLIF(v_owner_adh_last4, ''), owner_aadhaar_last4),
        declarations_accepted = COALESCE((p_payload ->> 'declarations_accepted')::boolean, FALSE),
        terms_accepted = COALESCE((p_payload ->> 'terms_accepted')::boolean, FALSE),
        consent_timestamp = CASE WHEN v_consent_ok THEN COALESCE(consent_timestamp, NOW()) ELSE consent_timestamp END,
        current_step = GREATEST(COALESCE(current_step, 1), v_target_step),
        updated_at = NOW()
    WHERE id = p_app_id
    RETURNING * INTO v_updated;

    IF v_pan_masked <> '' OR v_tax_id_masked <> '' OR v_adh_last4 <> '' OR v_gstin <> '' OR v_bus_reg <> '' OR v_msme <> '' OR v_owner_pan_masked <> '' OR v_owner_adh_last4 <> '' THEN
        INSERT INTO public.partner_kyc_records (
            application_id, partner_id, registration_type, country, id_proof_type,
            pan_masked, tax_id_masked, pan_hash, pan_verified,
            aadhaar_last4, aadhaar_hash, aadhaar_token_ref, aadhaar_verified,
            gstin, gst_verified, business_reg_number, msme_number,
            owner_pan_masked, owner_pan_hash, owner_aadhaar_last4, owner_aadhaar_hash, verification_status
        ) VALUES (
            p_app_id, v_curr.partner_id, v_reg_type, v_country, v_id_proof_type,
            COALESCE(NULLIF(v_pan_masked, ''), v_tax_id_masked),
            COALESCE(NULLIF(v_tax_id_masked, ''), v_pan_masked),
            v_pan_hash, (v_pan_masked <> '' OR v_tax_id_masked <> ''),
            v_adh_last4, COALESCE(NULLIF(v_adh_hash, ''), ''), v_adh_tok, (v_adh_last4 <> ''),
            v_gstin, (v_gstin <> ''), v_bus_reg, v_msme,
            v_owner_pan_masked, COALESCE(NULLIF(v_owner_pan_hash, ''), ''),
            v_owner_adh_last4, COALESCE(NULLIF(v_owner_adh_hash, ''), ''),
            CASE WHEN v_kyc_ok THEN 'under_review' ELSE 'pending' END
        )
        ON CONFLICT (application_id) DO UPDATE SET
            partner_id = COALESCE(public.partner_kyc_records.partner_id, EXCLUDED.partner_id),
            registration_type = EXCLUDED.registration_type,
            country = EXCLUDED.country,
            id_proof_type = EXCLUDED.id_proof_type,
            pan_masked = COALESCE(NULLIF(EXCLUDED.pan_masked, ''), public.partner_kyc_records.pan_masked),
            tax_id_masked = COALESCE(NULLIF(EXCLUDED.tax_id_masked, ''), public.partner_kyc_records.tax_id_masked),
            pan_hash = COALESCE(NULLIF(EXCLUDED.pan_hash, ''), public.partner_kyc_records.pan_hash),
            pan_verified = (COALESCE(NULLIF(EXCLUDED.pan_masked, ''), NULLIF(EXCLUDED.tax_id_masked, ''), public.partner_kyc_records.pan_masked) <> ''),
            aadhaar_last4 = COALESCE(NULLIF(EXCLUDED.aadhaar_last4, ''), public.partner_kyc_records.aadhaar_last4),
            aadhaar_hash = COALESCE(NULLIF(EXCLUDED.aadhaar_hash, ''), public.partner_kyc_records.aadhaar_hash),
            gstin = COALESCE(NULLIF(EXCLUDED.gstin, ''), public.partner_kyc_records.gstin),
            gst_verified = (COALESCE(NULLIF(EXCLUDED.gstin, ''), public.partner_kyc_records.gstin) <> ''),
            business_reg_number = COALESCE(NULLIF(EXCLUDED.business_reg_number, ''), public.partner_kyc_records.business_reg_number),
            msme_number = COALESCE(NULLIF(EXCLUDED.msme_number, ''), public.partner_kyc_records.msme_number),
            owner_pan_masked = COALESCE(NULLIF(EXCLUDED.owner_pan_masked, ''), public.partner_kyc_records.owner_pan_masked),
            owner_pan_hash = COALESCE(NULLIF(EXCLUDED.owner_pan_hash, ''), public.partner_kyc_records.owner_pan_hash),
            owner_aadhaar_last4 = COALESCE(NULLIF(EXCLUDED.owner_aadhaar_last4, ''), public.partner_kyc_records.owner_aadhaar_last4),
            owner_aadhaar_hash = COALESCE(NULLIF(EXCLUDED.owner_aadhaar_hash, ''), public.partner_kyc_records.owner_aadhaar_hash),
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

-- ----------------------------------------------------------------------------
-- 5. Update fn_activate_partner_from_application: copy KYC + link payments/invoices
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
    v_plan public.subscription_plans%ROWTYPE;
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
    v_max_students INT;
    v_inv_id UUID;
BEGIN
    SELECT * INTO v_app FROM public.partner_applications WHERE id = p_app_id AND deleted_at IS NULL FOR UPDATE;
    IF NOT FOUND THEN RETURN jsonb_build_object('success', FALSE, 'error', 'Partner application not found'); END IF;

    SELECT config_value INTO v_prereq FROM public.partner_onboarding_configs WHERE config_key = 'activation_prerequisites' LIMIT 1;
    SELECT * INTO v_kyc FROM public.partner_kyc_records WHERE application_id = p_app_id LIMIT 1;

    IF v_app.status = 'ACTIVE' AND v_app.partner_id IS NOT NULL THEN
        SELECT license_key INTO v_license_key FROM public.partner_licenses WHERE partner_id = v_app.partner_id LIMIT 1;
        RETURN jsonb_build_object('success', TRUE, 'idempotent', TRUE, 'partner_id', v_app.partner_id,
            'partner_code', v_app.partner_code, 'license_key', COALESCE(v_license_key, ''), 'status', 'ACTIVE', 'activated_at', v_app.activated_at);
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

    SELECT EXISTS (SELECT 1 FROM public.partner_payments WHERE application_id = p_app_id AND status = 'successful') INTO v_existing_paid;
    SELECT EXISTS (SELECT 1 FROM public.partner_loan_applications WHERE application_id = p_app_id AND status = 'APPROVED') INTO v_loan_approved;

    IF v_app.funding_type = 'self_funded' AND NOT v_existing_paid THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Verified self-funded payment is required before partner activation');
    END IF;
    IF v_app.funding_type = 'loan' AND NOT v_loan_approved AND NOT v_existing_paid THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Loan financing approval is required before partner activation');
    END IF;

    SELECT * INTO v_plan FROM public.subscription_plans WHERE LOWER(code) = LOWER(v_app.plan_code) LIMIT 1;
    IF NOT FOUND THEN
        SELECT * INTO v_plan FROM public.subscription_plans WHERE is_active = TRUE ORDER BY sort_order ASC LIMIT 1;
    END IF;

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
    v_full_address := CONCAT_WS(', ', NULLIF(BTRIM(v_app.address), ''), NULLIF(v_city, ''), NULLIF(v_state, ''), NULLIF(v_country, ''), NULLIF(v_pincode, ''));
    v_max_students := COALESCE(v_app.max_students_selected, v_plan.max_students, 5000);
    v_unit_price := COALESCE(NULLIF(v_app.base_amount, 0), v_plan.current_price_inr, v_plan.price_per_year, 0);

    IF v_app.partner_id IS NOT NULL THEN
        v_partner_id := v_app.partner_id;
        SELECT partner_code INTO v_partner_code FROM public.master_partners WHERE id = v_partner_id;
    ELSE
        v_partner_code := 'PRT-' || UPPER(SUBSTRING(REPLACE(gen_random_uuid()::text, '-', '') FROM 1 FOR 6));
        INSERT INTO public.master_partners (
            partner_code, company_name, legal_name, owner_name, owner_email, owner_phone,
            status, plan_code, billing_cycle, max_institutes_quota, max_students_quota,
            revenue_share_pct, monthly_base_fee, region, country, gst_number,
            pan_masked, pan_hash, aadhaar_last4, aadhaar_hash,
            owner_pan_masked, owner_pan_hash, owner_aadhaar_last4, owner_aadhaar_hash, msme_number,
            contact_email, contact_phone, address, city, state, pincode,
            created_by
        ) VALUES (
            v_partner_code, v_company, v_company, v_owner, v_email, v_phone,
            'active', COALESCE(v_plan.code, v_app.plan_code, 'edushamiit_premium'), 'annual',
            COALESCE(v_plan.max_institutes, 25), v_max_students,
            COALESCE(v_plan.default_revenue_share_pct, 20.00), v_unit_price,
            v_region, v_country, COALESCE(NULLIF(v_kyc.gstin, ''), NULLIF(v_app.gstin, ''), ''),
            COALESCE(NULLIF(v_kyc.pan_masked, ''), NULLIF(v_app.pan_masked, ''), ''), COALESCE(v_kyc.pan_hash, ''),
            COALESCE(NULLIF(v_kyc.aadhaar_last4, ''), NULLIF(v_app.aadhaar_last4, ''), ''), COALESCE(v_kyc.aadhaar_hash, ''),
            COALESCE(NULLIF(v_kyc.owner_pan_masked, ''), NULLIF(v_app.owner_pan_masked, ''), ''), COALESCE(v_kyc.owner_pan_hash, ''),
            COALESCE(NULLIF(v_kyc.owner_aadhaar_last4, ''), NULLIF(v_app.owner_aadhaar_last4, ''), ''), COALESCE(v_kyc.owner_aadhaar_hash, ''),
            COALESCE(NULLIF(v_kyc.msme_number, ''), NULLIF(v_app.msme_number, ''), ''),
            v_email, v_phone, COALESCE(NULLIF(v_full_address, ''), ''), COALESCE(NULLIF(v_city, ''), ''), COALESCE(NULLIF(v_state, ''), ''), COALESCE(NULLIF(v_pincode, ''), ''),
            v_created_by_master
        )
        RETURNING id INTO v_partner_id;
    END IF;

    UPDATE public.master_partners
    SET owner_phone = COALESCE(NULLIF(owner_phone, ''), v_phone),
        country = COALESCE(NULLIF(country, ''), v_country),
        region = COALESCE(NULLIF(region, ''), v_region),
        max_students_quota = COALESCE(v_max_students, max_students_quota),
        monthly_base_fee = COALESCE(NULLIF(v_unit_price, 0), monthly_base_fee),
        gst_number = COALESCE(NULLIF(gst_number, ''), NULLIF(v_kyc.gstin, ''), NULLIF(v_app.gstin, ''), ''),
        pan_masked = COALESCE(NULLIF(pan_masked, ''), NULLIF(v_kyc.pan_masked, ''), NULLIF(v_app.pan_masked, ''), ''),
        pan_hash = COALESCE(NULLIF(pan_hash, ''), COALESCE(v_kyc.pan_hash, '')),
        aadhaar_last4 = COALESCE(NULLIF(aadhaar_last4, ''), NULLIF(v_kyc.aadhaar_last4, ''), NULLIF(v_app.aadhaar_last4, ''), ''),
        aadhaar_hash = COALESCE(NULLIF(aadhaar_hash, ''), COALESCE(v_kyc.aadhaar_hash, '')),
        owner_pan_masked = COALESCE(NULLIF(owner_pan_masked, ''), NULLIF(v_kyc.owner_pan_masked, ''), NULLIF(v_app.owner_pan_masked, ''), ''),
        owner_pan_hash = COALESCE(NULLIF(owner_pan_hash, ''), COALESCE(v_kyc.owner_pan_hash, '')),
        owner_aadhaar_last4 = COALESCE(NULLIF(owner_aadhaar_last4, ''), NULLIF(v_kyc.owner_aadhaar_last4, ''), NULLIF(v_app.owner_aadhaar_last4, ''), ''),
        owner_aadhaar_hash = COALESCE(NULLIF(owner_aadhaar_hash, ''), COALESCE(v_kyc.owner_aadhaar_hash, '')),
        msme_number = COALESCE(NULLIF(msme_number, ''), NULLIF(v_kyc.msme_number, ''), NULLIF(v_app.msme_number, ''), ''),
        billing_cycle = 'annual',
        status = 'active',
        updated_at = NOW()
    WHERE id = v_partner_id;

    UPDATE public.partner_kyc_records SET partner_id = v_partner_id, updated_at = NOW() WHERE application_id = p_app_id AND partner_id IS NULL;
    UPDATE public.partner_documents SET partner_id = v_partner_id WHERE application_id = p_app_id AND partner_id IS NULL;
    UPDATE public.partner_payments SET partner_id = v_partner_id WHERE application_id = p_app_id AND partner_id IS NULL;

    INSERT INTO public.institutes (
        id, name, institute_code, address, phone, board, institute_email,
        subscription_status, subscription_tier, max_students, subscription_end_date,
        branding, academic_config, activated_at
    ) VALUES (
        v_partner_id, v_company, v_partner_code, NULLIF(v_full_address, ''), v_phone, v_region, v_email,
        'active', COALESCE(v_plan.code, v_app.plan_code, 'edushamiit_premium'), v_max_students,
        NOW() + INTERVAL '365 days', '{}'::jsonb,
        jsonb_build_object(
            'partner_application_id', p_app_id,
            'funding_type', v_app.funding_type,
            'student_tier_code', v_app.student_tier_code,
            'revenue_share_pct', COALESCE(v_plan.default_revenue_share_pct, 20.00),
            'max_institutes_quota', COALESCE(v_plan.max_institutes, 25),
            'udise_affiliation', COALESCE(NULLIF(v_kyc.gstin, ''), NULLIF(v_app.gstin, ''), '')
        ),
        NOW()
    )
    ON CONFLICT (id) DO UPDATE SET
        address = COALESCE(NULLIF(BTRIM(public.institutes.address), ''), v_full_address),
        phone = COALESCE(NULLIF(BTRIM(public.institutes.phone), ''), v_phone),
        institute_email = COALESCE(NULLIF(BTRIM(public.institutes.institute_email), ''), v_email),
        board = COALESCE(NULLIF(BTRIM(public.institutes.board), ''), v_region),
        max_students = v_max_students,
        activated_at = COALESCE(public.institutes.activated_at, NOW()),
        updated_at = NOW();

    INSERT INTO public.institute_subscriptions (
        institute_id, plan_id, plan_code, student_tier_code, max_students_quota, region_market, currency,
        billing_cycle, status, current_period_start, current_period_end, grace_period_days, unit_price
    ) VALUES (
        v_partner_id, v_plan.id, COALESCE(v_plan.code, v_app.plan_code, 'edushamiit_premium'),
        COALESCE(v_app.student_tier_code, 'students_5000'), v_max_students,
        COALESCE(NULLIF(v_app.region_market, ''), 'india'), COALESCE(NULLIF(v_app.currency, ''), 'INR'),
        'yearly', 'active', NOW(), NOW() + INTERVAL '365 days', 7, v_unit_price
    )
    ON CONFLICT (institute_id) DO UPDATE SET
        plan_id = COALESCE(EXCLUDED.plan_id, public.institute_subscriptions.plan_id),
        plan_code = EXCLUDED.plan_code,
        student_tier_code = EXCLUDED.student_tier_code,
        max_students_quota = EXCLUDED.max_students_quota,
        region_market = EXCLUDED.region_market,
        currency = EXCLUDED.currency,
        billing_cycle = 'yearly',
        status = 'active',
        unit_price = EXCLUDED.unit_price,
        updated_at = NOW()
    RETURNING id INTO v_sub_id;

    INSERT INTO public.institute_storage_usage (institute_id, file_storage_mb, db_size_mb, quota_mb)
    VALUES (v_partner_id, 0, 0, COALESCE(v_plan.max_storage_mb, 25600))
    ON CONFLICT (institute_id) DO NOTHING;

    INSERT INTO public.system_configurations (institute_id, system_name, system_title, contact_email, contact_phone, contact_address)
    VALUES (v_partner_id, v_company, 'Smart Management. Better Education.', NULLIF(v_email, ''), NULLIF(v_phone, ''), COALESCE(NULLIF(v_full_address, ''), v_country))
    ON CONFLICT (institute_id) WHERE (institute_id IS NOT NULL) DO UPDATE SET
        contact_email = COALESCE(NULLIF(public.system_configurations.contact_email, ''), EXCLUDED.contact_email),
        contact_phone = COALESCE(NULLIF(public.system_configurations.contact_phone, ''), EXCLUDED.contact_phone),
        contact_address = COALESCE(NULLIF(public.system_configurations.contact_address, ''), EXCLUDED.contact_address),
        updated_at = NOW();

    -- Record verified onboarding payments into subscription_invoices & subscription_payments
    FOR v_pay_rec IN
        SELECT * FROM public.partner_payments
        WHERE application_id = p_app_id AND LOWER(COALESCE(status, '')) = 'successful'
    LOOP
        INSERT INTO public.subscription_invoices (
            id, invoice_number, institute_id, subscription_id, plan_id, billing_cycle,
            subtotal, tax_amount, discount_amount, total_amount, currency, status,
            due_date, paid_at, billing_period_start, billing_period_end, notes, coupon_code
        ) VALUES (
            v_pay_rec.id,
            'INV-' || COALESCE(NULLIF(BTRIM(v_pay_rec.transaction_ref), ''), UPPER(SUBSTRING(REPLACE(v_pay_rec.id::text, '-', '') FROM 1 FOR 10))),
            v_partner_id, v_sub_id, v_plan.id, 'yearly',
            COALESCE(v_pay_rec.base_amount, v_pay_rec.total_amount, 0),
            COALESCE(v_pay_rec.tax_amount, 0),
            COALESCE(v_pay_rec.discount_amount, 0),
            COALESCE(v_pay_rec.total_amount, 0),
            COALESCE(NULLIF(BTRIM(v_pay_rec.currency), ''), 'INR'),
            'paid',
            COALESCE(v_pay_rec.paid_at, v_pay_rec.created_at),
            COALESCE(v_pay_rec.paid_at, v_pay_rec.created_at),
            NOW(), NOW() + INTERVAL '365 days',
            'Partner Onboarding Payment (' || COALESCE(v_pay_rec.payment_method, 'gateway') || ')',
            v_app.coupon_code
        )
        ON CONFLICT (id) DO NOTHING;

        INSERT INTO public.subscription_payments (
            invoice_id, institute_id, gateway, gateway_order_id, gateway_payment_id,
            idempotency_key, amount, currency, status, webhook_verified, raw_event
        ) VALUES (
            v_pay_rec.id, v_partner_id,
            CASE LOWER(COALESCE(NULLIF(BTRIM(v_pay_rec.gateway_provider), ''), NULLIF(BTRIM(v_pay_rec.gateway_name), ''), NULLIF(BTRIM(v_pay_rec.payment_method), ''), 'razorpay'))
                WHEN 'razorpay' THEN 'razorpay'
                WHEN 'zoho_payments' THEN 'zoho_payments'
                WHEN 'zoho' THEN 'zoho_payments'
                WHEN 'razorpay_smart_collect' THEN 'razorpay_smart_collect'
                WHEN 'smart_collect' THEN 'razorpay_smart_collect'
                WHEN 'stripe' THEN 'stripe'
                WHEN 'cashfree' THEN 'cashfree'
                WHEN 'upi' THEN 'upi'
                WHEN 'bank_transfer' THEN 'bank_transfer'
                WHEN 'netbanking' THEN 'bank_transfer'
                ELSE 'manual'
            END,
            v_pay_rec.gateway_order_id,
            COALESCE(NULLIF(BTRIM(v_pay_rec.gateway_payment_id), ''), v_pay_rec.transaction_ref),
            'partner-pay:' || v_pay_rec.id::text,
            COALESCE(v_pay_rec.total_amount, 0),
            COALESCE(NULLIF(BTRIM(v_pay_rec.currency), ''), 'INR'),
            'captured', TRUE,
            jsonb_build_object('source', 'partner_payments', 'partner_payment_id', v_pay_rec.id::text, 'transaction_ref', v_pay_rec.transaction_ref)
        )
        ON CONFLICT DO NOTHING;
    END LOOP;

    INSERT INTO public.partner_module_entitlements (partner_id, module_key, enabled, max_seats)
    SELECT v_partner_id, m.val::text, TRUE, COALESCE(v_max_students, 15000)
    FROM jsonb_array_elements_text(COALESCE(v_plan.product_access, '["edushamiit_erp"]'::jsonb)) AS m(val)
    ON CONFLICT (partner_id, module_key) DO UPDATE SET enabled = TRUE, updated_at = NOW();

    INSERT INTO public.partner_agreements (partner_id, document_type, version, status, signed_by_name, signed_by_email, signed_at)
    VALUES (v_partner_id, 'EduSHAMIIT Authorized Partner Agreement', 'v2.0', 'signed', v_owner, v_email, COALESCE(v_app.consent_timestamp, NOW()));

    SELECT license_key INTO v_license_key FROM public.partner_licenses WHERE partner_id = v_partner_id LIMIT 1;
    IF v_license_key IS NULL THEN
        v_license_key := 'LIC-ESH-' || UPPER(SUBSTRING(REPLACE(gen_random_uuid()::text, '-', '') FROM 1 FOR 10));
        INSERT INTO public.partner_licenses (license_key, partner_id, application_id, plan_code, plan_version, entitlements, status, expires_at)
        VALUES (
            v_license_key, v_partner_id, p_app_id, COALESCE(v_plan.code, v_app.plan_code),
            COALESCE(v_plan.version_number, 1), COALESCE(v_plan.product_access, '["edushamiit_erp"]'::jsonb), 'active', NOW() + INTERVAL '365 days'
        );
    END IF;

    IF v_app.zone_id IS NOT NULL THEN
        UPDATE public.partner_zones
        SET assigned_partner_id = v_partner_id,
            availability_status = CASE WHEN is_exclusive THEN 'assigned' ELSE 'reserved' END,
            updated_at = NOW()
        WHERE id = v_app.zone_id;
    END IF;

    UPDATE public.partner_applications
    SET partner_id = v_partner_id,
        partner_code = v_partner_code,
        activated_at = NOW(),
        current_step = 5,
        updated_at = NOW()
    WHERE id = p_app_id;

    PERFORM public.fn_partner_transition_app_status(
        p_app_id, 'ACTIVE', p_actor_id, 'system@shamiit.com', 'system',
        'Partner account, plan subscription, payment ledger, license & workspace provisioned automatically.',
        TRUE, '{}'::jsonb, '{}'::jsonb
    );

    RETURN jsonb_build_object(
        'success', TRUE,
        'partner_id', v_partner_id,
        'partner_code', v_partner_code,
        'license_key', v_license_key,
        'company_name', v_company,
        'owner_name', v_owner,
        'owner_email', v_email,
        'owner_phone', v_phone,
        'country', v_country,
        'state', v_state,
        'city', v_city,
        'pincode', v_pincode,
        'address', v_full_address,
        'plan_code', COALESCE(v_plan.code, v_app.plan_code),
        'status', 'ACTIVE',
        'activated_at', NOW()
    );
END;
$$;

-- ----------------------------------------------------------------------------
-- 6. Upgrade fn_platform_update_institute_profile to save & lock PAN/Aadhaar/GSTIN
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_platform_update_institute_profile(
    p_institute_id uuid,
    p_name text DEFAULT NULL::text,
    p_institute_email text DEFAULT NULL::text,
    p_phone text DEFAULT NULL::text,
    p_address text DEFAULT NULL::text,
    p_board text DEFAULT NULL::text,
    p_custom_domain text DEFAULT NULL::text,
    p_owner_name text DEFAULT NULL::text,
    p_owner_email text DEFAULT NULL::text,
    p_branding jsonb DEFAULT NULL::jsonb,
    p_academic_config jsonb DEFAULT NULL::jsonb,
    p_module_toggles jsonb DEFAULT NULL::jsonb,
    p_actor_id uuid DEFAULT NULL::uuid
)
RETURNS jsonb
LANGUAGE plpgsql
AS $function$
DECLARE
    v_profile_id UUID;
    v_clean_domain TEXT;
    v_domain_res JSONB;
    v_gst TEXT := UPPER(BTRIM(COALESCE(p_academic_config ->> 'gst_number', p_academic_config ->> 'udise_affiliation', '')));
    v_pan_masked TEXT := COALESCE(NULLIF(BTRIM(p_academic_config ->> 'pan_masked'), ''), '');
    v_pan_hash TEXT := COALESCE(NULLIF(BTRIM(p_academic_config ->> 'pan_hash'), ''), '');
    v_adh_last4 TEXT := COALESCE(NULLIF(BTRIM(p_academic_config ->> 'aadhaar_last4'), ''), '');
    v_adh_hash TEXT := COALESCE(NULLIF(BTRIM(p_academic_config ->> 'aadhaar_hash'), ''), '');
    v_uniq JSONB;
    v_cur_email TEXT;
    v_linked_app_id UUID;
BEGIN
    SELECT id INTO v_profile_id FROM public.profiles WHERE id = p_actor_id OR user_id = p_actor_id::text LIMIT 1;
    SELECT LOWER(COALESCE(owner_email, institute_email)) INTO v_cur_email FROM public.institutes WHERE id = p_institute_id AND deleted_at IS NULL;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Partner not found');
    END IF;

    IF v_pan_hash <> '' OR v_adh_hash <> '' OR v_gst <> '' THEN
        v_uniq := public.fn_partner_assert_unique_kyc(
            NULL,
            p_institute_id,
            COALESCE(NULLIF(LOWER(BTRIM(p_owner_email)), ''), v_cur_email),
            v_pan_hash,
            v_adh_hash,
            v_pan_hash,
            v_adh_hash,
            v_gst
        );
        IF COALESCE((v_uniq ->> 'success')::boolean, TRUE) IS FALSE THEN
            RETURN v_uniq;
        END IF;
    END IF;

    IF p_custom_domain IS NOT NULL AND NULLIF(TRIM(p_custom_domain), '') IS NOT NULL THEN
        v_clean_domain := LOWER(REGEXP_REPLACE(REGEXP_REPLACE(SPLIT_PART(SPLIT_PART(REGEXP_REPLACE(TRIM(p_custom_domain), '^https?://', '', 'i'), '/', 1), '?', 1), ':\d+$', ''), '\.+$', ''));
        v_domain_res := public.fn_platform_domain_upsert(p_institute_id, v_clean_domain, 'partner', TRUE, TRUE, TRUE, COALESCE(v_profile_id, p_actor_id), NULL);
        IF COALESCE((v_domain_res->>'success')::BOOLEAN, FALSE) IS FALSE THEN
            RETURN v_domain_res;
        END IF;
    END IF;

    UPDATE public.institutes
    SET name = COALESCE(NULLIF(TRIM(p_name), ''), name),
        institute_email = COALESCE(NULLIF(TRIM(p_institute_email), ''), institute_email),
        phone = COALESCE(p_phone, phone),
        address = COALESCE(p_address, address),
        board = COALESCE(NULLIF(TRIM(p_board), ''), board),
        custom_domain = COALESCE(NULLIF(TRIM(v_clean_domain), ''), custom_domain),
        owner_name = COALESCE(NULLIF(TRIM(p_owner_name), ''), owner_name),
        owner_email = COALESCE(NULLIF(TRIM(p_owner_email), ''), owner_email),
        branding = COALESCE(p_branding, branding),
        academic_config = COALESCE(public.institutes.academic_config, '{}'::jsonb) || COALESCE(p_academic_config - 'pan_hash' - 'aadhaar_hash', '{}'::jsonb),
        module_toggles = COALESCE(p_module_toggles, module_toggles),
        updated_by = v_profile_id,
        updated_at = NOW()
    WHERE id = p_institute_id;

    UPDATE public.master_partners
    SET company_name = COALESCE(NULLIF(TRIM(p_name), ''), company_name),
        owner_email = COALESCE(NULLIF(TRIM(COALESCE(p_owner_email, p_institute_email)), ''), owner_email),
        owner_phone = COALESCE(p_phone, owner_phone),
        owner_name = COALESCE(NULLIF(TRIM(p_owner_name), ''), owner_name),
        region = COALESCE(NULLIF(TRIM(p_board), ''), region),
        primary_domain = COALESCE(NULLIF(TRIM(v_clean_domain), ''), primary_domain),
        branding_json = COALESCE(p_branding, branding_json),
        max_institutes_quota = COALESCE(NULLIF((p_academic_config->>'max_institutes_quota'), '')::int, max_institutes_quota),
        max_students_quota = COALESCE(NULLIF((p_academic_config->>'max_students_quota'), '')::int, max_students_quota),
        revenue_share_pct = COALESCE(NULLIF((p_academic_config->>'revenue_share_pct'), '')::numeric, revenue_share_pct),
        legal_name = COALESCE(NULLIF(TRIM(p_academic_config->>'legal_name'), ''), legal_name),
        gst_number = COALESCE(NULLIF(v_gst, ''), gst_number),
        pan_masked = COALESCE(NULLIF(v_pan_masked, ''), pan_masked),
        pan_hash = COALESCE(NULLIF(v_pan_hash, ''), pan_hash),
        aadhaar_last4 = COALESCE(NULLIF(v_adh_last4, ''), aadhaar_last4),
        aadhaar_hash = COALESCE(NULLIF(v_adh_hash, ''), aadhaar_hash),
        owner_pan_masked = COALESCE(NULLIF(v_pan_masked, ''), owner_pan_masked),
        owner_pan_hash = COALESCE(NULLIF(v_pan_hash, ''), owner_pan_hash),
        owner_aadhaar_last4 = COALESCE(NULLIF(v_adh_last4, ''), owner_aadhaar_last4),
        owner_aadhaar_hash = COALESCE(NULLIF(v_adh_hash, ''), owner_aadhaar_hash),
        address = COALESCE(NULLIF(TRIM(p_address), ''), address),
        contact_email = COALESCE(NULLIF(TRIM(p_institute_email), ''), contact_email),
        contact_phone = COALESCE(NULLIF(TRIM(p_phone), ''), contact_phone),
        updated_at = NOW()
    WHERE id = p_institute_id;

    -- Keep partner_kyc_records & linked partner_applications synchronized
    IF v_pan_hash <> '' OR v_adh_hash <> '' OR v_gst <> '' THEN
        UPDATE public.partner_kyc_records
        SET pan_masked = COALESCE(NULLIF(v_pan_masked, ''), pan_masked),
            tax_id_masked = COALESCE(NULLIF(v_pan_masked, ''), tax_id_masked),
            pan_hash = COALESCE(NULLIF(v_pan_hash, ''), pan_hash),
            pan_verified = CASE WHEN v_pan_hash <> '' THEN TRUE ELSE pan_verified END,
            aadhaar_last4 = COALESCE(NULLIF(v_adh_last4, ''), aadhaar_last4),
            aadhaar_hash = COALESCE(NULLIF(v_adh_hash, ''), aadhaar_hash),
            aadhaar_verified = CASE WHEN v_adh_hash <> '' THEN TRUE ELSE aadhaar_verified END,
            owner_pan_masked = COALESCE(NULLIF(v_pan_masked, ''), owner_pan_masked),
            owner_pan_hash = COALESCE(NULLIF(v_pan_hash, ''), owner_pan_hash),
            owner_aadhaar_last4 = COALESCE(NULLIF(v_adh_last4, ''), owner_aadhaar_last4),
            owner_aadhaar_hash = COALESCE(NULLIF(v_adh_hash, ''), owner_aadhaar_hash),
            gstin = COALESCE(NULLIF(v_gst, ''), gstin),
            gst_verified = CASE WHEN v_gst <> '' THEN TRUE ELSE gst_verified END,
            updated_at = NOW()
        WHERE partner_id = p_institute_id;

        IF NOT FOUND THEN
            SELECT id INTO v_linked_app_id
            FROM public.partner_applications
            WHERE partner_id = p_institute_id AND deleted_at IS NULL
            ORDER BY created_at DESC LIMIT 1;

            IF v_linked_app_id IS NOT NULL THEN
                INSERT INTO public.partner_kyc_records (
                    application_id, partner_id, registration_type, pan_masked, tax_id_masked, pan_hash, pan_verified,
                    aadhaar_last4, aadhaar_hash, aadhaar_verified, gstin, gst_verified,
                    owner_pan_masked, owner_pan_hash, owner_aadhaar_last4, owner_aadhaar_hash, verification_status
                ) VALUES (
                    v_linked_app_id, p_institute_id, 'individual', v_pan_masked, v_pan_masked, v_pan_hash, (v_pan_hash <> ''),
                    v_adh_last4, v_adh_hash, (v_adh_hash <> ''), v_gst, (v_gst <> ''),
                    v_pan_masked, v_pan_hash, v_adh_last4, v_adh_hash, 'verified'
                )
                ON CONFLICT (application_id) DO UPDATE SET
                    partner_id = EXCLUDED.partner_id,
                    pan_masked = COALESCE(NULLIF(EXCLUDED.pan_masked, ''), public.partner_kyc_records.pan_masked),
                    pan_hash = COALESCE(NULLIF(EXCLUDED.pan_hash, ''), public.partner_kyc_records.pan_hash),
                    aadhaar_last4 = COALESCE(NULLIF(EXCLUDED.aadhaar_last4, ''), public.partner_kyc_records.aadhaar_last4),
                    aadhaar_hash = COALESCE(NULLIF(EXCLUDED.aadhaar_hash, ''), public.partner_kyc_records.aadhaar_hash),
                    owner_pan_masked = COALESCE(NULLIF(EXCLUDED.owner_pan_masked, ''), public.partner_kyc_records.owner_pan_masked),
                    owner_pan_hash = COALESCE(NULLIF(EXCLUDED.owner_pan_hash, ''), public.partner_kyc_records.owner_pan_hash),
                    owner_aadhaar_last4 = COALESCE(NULLIF(EXCLUDED.owner_aadhaar_last4, ''), public.partner_kyc_records.owner_aadhaar_last4),
                    owner_aadhaar_hash = COALESCE(NULLIF(EXCLUDED.owner_aadhaar_hash, ''), public.partner_kyc_records.owner_aadhaar_hash),
                    gstin = COALESCE(NULLIF(EXCLUDED.gstin, ''), public.partner_kyc_records.gstin),
                    updated_at = NOW();
            END IF;
        END IF;

        UPDATE public.partner_applications
        SET pan_masked = COALESCE(NULLIF(v_pan_masked, ''), pan_masked),
            aadhaar_last4 = COALESCE(NULLIF(v_adh_last4, ''), aadhaar_last4),
            owner_pan_masked = COALESCE(NULLIF(v_pan_masked, ''), owner_pan_masked),
            owner_aadhaar_last4 = COALESCE(NULLIF(v_adh_last4, ''), owner_aadhaar_last4),
            gstin = COALESCE(NULLIF(v_gst, ''), gstin),
            updated_at = NOW()
        WHERE partner_id = p_institute_id AND deleted_at IS NULL;
    END IF;

    RETURN jsonb_build_object('success', TRUE, 'institute_id', p_institute_id, 'partner_id', p_institute_id, 'custom_domain', v_clean_domain);
END;
$function$;

-- ----------------------------------------------------------------------------
-- 7. Admin Document Metadata Lookup SP (Defect 2: Loan & Onboarding Docs)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_partner_admin_get_document(
    p_app_id UUID,
    p_doc_id UUID
)
RETURNS JSONB
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
    SELECT to_jsonb(d) || jsonb_build_object(
        'id', d.id::text,
        'application_id', d.application_id::text,
        'partner_id', d.partner_id::text
    )
    FROM public.partner_documents d
    WHERE d.id = p_doc_id
      AND (p_app_id IS NULL OR d.application_id = p_app_id)
    LIMIT 1;
$$;

-- ----------------------------------------------------------------------------
-- 8. Upgrade fn_platform_get_institute_detail: KYC fields + unioned Invoices & Payments
-- ----------------------------------------------------------------------------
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
                    'id', mp.id, 'company_name', mp.company_name, 'partner_code', mp.partner_code,
                    'owner_name', mp.owner_name, 'owner_email', mp.owner_email,
                    'primary_domain', mp.primary_domain, 'status', mp.status
                )
                FROM public.master_partners mp WHERE mp.id = v_owner_partner_id LIMIT 1
            ), (
                SELECT jsonb_build_object(
                    'id', co.id, 'company_name', co.name, 'partner_code', co.code,
                    'owner_name', co.owner_name, 'owner_email', co.owner_email,
                    'primary_domain', co.primary_domain, 'status', co.status
                )
                FROM public.central_organizations co WHERE co.id = v_owner_partner_id LIMIT 1
            ), '{}'::jsonb) INTO v_owner_partner;
        END IF;
    ELSE
        SELECT COUNT(*) INTO v_owned_cnt
        FROM public.institutes ci
        LEFT JOIN public.central_organizations co2 ON co2.id = ci.id
        WHERE ci.deleted_at IS NULL
          AND NOT EXISTS (SELECT 1 FROM public.master_partners mp2 WHERE mp2.id = ci.id)
          AND COALESCE(co2.root_partner_id, CASE WHEN co2.parent_org_id <> v_hq_id THEN co2.parent_org_id END) = p_institute_id;

        SELECT COALESCE(jsonb_agg(row_to_json(oi) ORDER BY oi.is_archived ASC, oi.created_at DESC), '[]'::jsonb)
        INTO v_owned_institutes
        FROM (
            SELECT
                ci.id, ci.name, ci.institute_code, ci.custom_domain AS primary_domain,
                ci.owner_name, ci.owner_email,
                CASE WHEN ci.deleted_at IS NOT NULL THEN 'archived' ELSE LOWER(COALESCE(ci.subscription_status, co2.status, 'active')) END AS status,
                (ci.deleted_at IS NOT NULL) AS is_archived, ci.deleted_at, ci.created_at,
                (SELECT COUNT(DISTINCT m.identity_id) FROM public.central_identity_memberships m WHERE m.org_id = ci.id AND (ci.deleted_at IS NOT NULL OR LOWER(COALESCE(m.status, 'active')) = 'active')) AS tagged_people_count
            FROM public.institutes ci
            LEFT JOIN public.central_organizations co2 ON co2.id = ci.id
            WHERE ci.id <> p_institute_id
              AND NOT EXISTS (SELECT 1 FROM public.master_partners mp2 WHERE mp2.id = ci.id)
              AND COALESCE(co2.root_partner_id, CASE WHEN co2.parent_org_id <> v_hq_id THEN co2.parent_org_id END) = p_institute_id
        ) oi;
    END IF;

    SELECT COUNT(DISTINCT m.identity_id) INTO v_tagged_people_count
    FROM public.central_identity_memberships m
    WHERE m.org_id = p_institute_id AND (v_is_archived OR LOWER(COALESCE(m.status, 'active')) = 'active');

    IF v_is_partner THEN
        SELECT COUNT(DISTINCT m.identity_id) INTO v_network_tagged_people_count
        FROM public.central_identity_memberships m
        LEFT JOIN public.central_organizations co2 ON co2.id = m.org_id
        WHERE (m.org_id = p_institute_id OR COALESCE(co2.root_partner_id, CASE WHEN co2.parent_org_id <> v_hq_id THEN co2.parent_org_id END) = p_institute_id)
          AND (v_is_archived OR LOWER(COALESCE(m.status, 'active')) = 'active');
    ELSE
        v_network_tagged_people_count := v_tagged_people_count;
    END IF;

    SELECT COALESCE(jsonb_agg(row_to_json(tp)), '[]'::jsonb)
    INTO v_tagged_people
    FROM (
        SELECT ci.id::text AS identity_id, ci.full_name, ci.email, ci.phone, ci.status AS identity_status,
               m.org_id::text AS org_id, co3.name AS org_name, co3.org_type AS org_type,
               m.role_code, m.portal_scope, m.app_code, m.department, m.designation, m.status AS membership_status, ci.last_login_at
        FROM public.central_identity_memberships m
        JOIN public.central_identities ci ON ci.id = m.identity_id AND ci.deleted_at IS NULL
        LEFT JOIN public.central_organizations co3 ON co3.id = m.org_id
        WHERE (m.org_id = p_institute_id OR (v_is_partner AND (co3.root_partner_id = p_institute_id OR co3.parent_org_id = p_institute_id)))
        ORDER BY (m.org_id = p_institute_id) DESC, m.is_primary DESC, LOWER(COALESCE(ci.full_name, ci.email)) ASC
        LIMIT 150
    ) tp;

    v_partner := CASE WHEN v_partner_rec.id IS NOT NULL THEN row_to_json(v_partner_rec)::jsonb ELSE '{}'::jsonb END;
    v_institute := CASE
        WHEN v_institute_rec.id IS NOT NULL THEN row_to_json(v_institute_rec)::jsonb
        ELSE jsonb_build_object(
            'id', v_partner_rec.id, 'name', v_partner_rec.company_name, 'institute_code', v_partner_rec.partner_code,
            'institute_email', v_partner_rec.owner_email, 'phone', v_partner_rec.owner_phone,
            'board', v_partner_rec.region, 'owner_name', v_partner_rec.owner_name, 'owner_email', v_partner_rec.owner_email,
            'custom_domain', v_partner_rec.primary_domain, 'subscription_status', UPPER(COALESCE(v_partner_rec.status, 'ACTIVE')),
            'subscription_tier', v_partner_rec.plan_code, 'max_students', v_partner_rec.max_students_quota,
            'branding', COALESCE(v_partner_rec.branding_json, '{}'::jsonb), 'created_at', v_partner_rec.created_at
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
        'pan_masked', v_partner_rec.pan_masked,
        'aadhaar_last4', v_partner_rec.aadhaar_last4,
        'owner_pan_masked', v_partner_rec.owner_pan_masked,
        'owner_aadhaar_last4', v_partner_rec.owner_aadhaar_last4,
        'msme_number', v_partner_rec.msme_number,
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

    SELECT jsonb_build_object('subscription', row_to_json(ss), 'plan', row_to_json(sp)::jsonb)
    INTO v_sub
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
        'students', v_students_cnt, 'teachers', v_teachers_cnt, 'institutes_managed', v_teachers_cnt,
        'max_institutes_quota', v_parents_cnt, 'parents', v_parents_cnt, 'staff', v_staff_cnt,
        'tagged_people_count', v_tagged_people_count, 'network_tagged_people_count', v_network_tagged_people_count,
        'total_users', GREATEST(v_students_cnt + v_staff_cnt, v_network_tagged_people_count),
        'storage_mb', COALESCE((SELECT file_storage_mb + db_size_mb FROM public.institute_storage_usage WHERE institute_id = p_institute_id LIMIT 1), 0),
        'storage', COALESCE((SELECT row_to_json(su)::jsonb FROM public.institute_storage_usage su WHERE su.institute_id = p_institute_id LIMIT 1), '{}'::jsonb),
        'daily_metrics', COALESCE((SELECT jsonb_agg(row_to_json(dm) ORDER BY dm.metric_date DESC) FROM (SELECT * FROM public.institute_usage_metrics WHERE institute_id = p_institute_id ORDER BY metric_date DESC LIMIT 30) dm), '[]'::jsonb),
        'api_calls_30d', 0, 'active_courses', 0
    ) INTO v_usage;

    SELECT COALESCE((SELECT jsonb_agg(row_to_json(dm) ORDER BY dm.is_primary DESC, dm.created_at DESC) FROM (SELECT * FROM public.partner_domains WHERE partner_id = p_institute_id LIMIT 20) dm), '[]'::jsonb) INTO v_domains;
    SELECT COALESCE((SELECT jsonb_agg(row_to_json(tm) ORDER BY tm.created_at DESC) FROM (SELECT * FROM public.partner_telemetry_logs WHERE partner_id = p_institute_id ORDER BY created_at DESC LIMIT 20) tm), '[]'::jsonb) INTO v_telemetry;

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'feature_key', sf.feature_key, 'feature_name', sf.feature_name, 'category', sf.category, 'value_type', sf.value_type,
        'plan_enabled', COALESCE(spf.is_enabled, FALSE), 'plan_limit', spf.limit_value,
        'override_enabled', sfo.is_enabled, 'override_limit', sfo.limit_override,
        'is_overridden', (sfo.id IS NOT NULL),
        'effective_enabled', COALESCE(sfo.is_enabled, spf.is_enabled, FALSE),
        'effective_limit', COALESCE(sfo.limit_override, spf.limit_value, sf.default_limit),
        'override_reason', sfo.reason, 'override_expires_at', sfo.expires_at
    ) ORDER BY sf.display_order), '[]'::jsonb)
    INTO v_features
    FROM public.subscription_features sf
    LEFT JOIN public.institute_subscriptions ss ON ss.institute_id = p_institute_id
    LEFT JOIN public.subscription_plan_features spf ON spf.plan_id = ss.plan_id AND spf.feature_key = sf.feature_key
    LEFT JOIN public.institute_feature_overrides sfo ON sfo.institute_id = p_institute_id AND sfo.feature_key = sf.feature_key AND (sfo.expires_at IS NULL OR sfo.expires_at > NOW());

    SELECT COALESCE((SELECT row_to_json(sc)::jsonb FROM public.system_configurations sc WHERE sc.institute_id = p_institute_id LIMIT 1), '{}'::jsonb) INTO v_config;
    SELECT COALESCE((SELECT jsonb_agg(row_to_json(t) ORDER BY t.created_at DESC) FROM (SELECT id, ticket_code, subject, category, priority, status, escalation_level, created_at, updated_at FROM public.it_support_tickets WHERE institute_id = p_institute_id ORDER BY created_at DESC LIMIT 50) t), '[]'::jsonb) INTO v_tickets;

    SELECT COALESCE((
        SELECT jsonb_agg(jsonb_build_object(
            'id', ssess.id, 'session_code', ssess.session_code, 'actor_name', pu.full_name, 'actor_email', pu.email,
            'reason', ssess.reason, 'status', ssess.status, 'started_at', ssess.started_at, 'expires_at', ssess.expires_at, 'ended_at', ssess.ended_at
        ) ORDER BY ssess.created_at DESC)
        FROM public.support_sessions ssess
        JOIN public.platform_users pu ON pu.id = ssess.platform_user_id
        WHERE ssess.institute_id = p_institute_id LIMIT 30
    ), '[]'::jsonb) INTO v_access_history;

    SELECT COALESCE((
        SELECT jsonb_agg(jsonb_build_object(
            'agreement_id', sa.id, 'agreement_code', sa.code, 'title', sa.title, 'agreement_type', sa.agreement_type,
            'is_mandatory', sa.is_mandatory, 'version_id', av.id, 'current_version', av.version_number,
            'accepted', (aa.id IS NOT NULL), 'accepted_at', aa.accepted_at, 'accepted_by_name', aa.accepted_by_name,
            'accepted_by_email', aa.accepted_by_email, 'accepted_by_role', aa.accepted_by_role, 'ip_address', aa.ip_address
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

    -- Invoices: union subscription_invoices + any paid partner_payments lacking a separate invoice row
    SELECT COALESCE((
        SELECT jsonb_agg(row_to_json(si) ORDER BY si.created_at DESC)
        FROM (
            SELECT id, invoice_number, institute_id, billing_cycle, subtotal, tax_amount, discount_amount,
                   total_amount, currency, status, due_date, paid_at, notes, coupon_code, created_at
            FROM public.subscription_invoices
            WHERE institute_id = p_institute_id
            UNION ALL
            SELECT pp.id,
                   'INV-' || COALESCE(NULLIF(BTRIM(pp.transaction_ref), ''), UPPER(SUBSTRING(REPLACE(pp.id::text, '-', '') FROM 1 FOR 10))) AS invoice_number,
                   COALESCE(pp.partner_id, pa.partner_id) AS institute_id,
                   'yearly' AS billing_cycle,
                   COALESCE(pp.base_amount, pp.total_amount, 0) AS subtotal,
                   COALESCE(pp.tax_amount, 0) AS tax_amount,
                   COALESCE(pp.discount_amount, 0) AS discount_amount,
                   COALESCE(pp.total_amount, 0) AS total_amount,
                   COALESCE(NULLIF(BTRIM(pp.currency), ''), 'INR') AS currency,
                   CASE WHEN LOWER(COALESCE(pp.status, '')) = 'successful' THEN 'paid' ELSE LOWER(COALESCE(pp.status, 'pending')) END AS status,
                   COALESCE(pp.paid_at, pp.created_at) AS due_date,
                   pp.paid_at,
                   'Partner Onboarding (' || COALESCE(pp.payment_method, 'gateway') || ')' AS notes,
                   pa.coupon_code,
                   COALESCE(pp.paid_at, pp.created_at) AS created_at
            FROM public.partner_payments pp
            LEFT JOIN public.partner_applications pa ON pa.id = pp.application_id
            WHERE (pp.partner_id = p_institute_id OR pa.partner_id = p_institute_id)
              AND LOWER(COALESCE(pp.status, '')) = 'successful'
              AND NOT EXISTS (
                  SELECT 1 FROM public.subscription_invoices si2
                  WHERE si2.institute_id = p_institute_id
                    AND (si2.id = pp.id OR si2.invoice_number = 'INV-' || COALESCE(NULLIF(BTRIM(pp.transaction_ref), ''), UPPER(SUBSTRING(REPLACE(pp.id::text, '-', '') FROM 1 FOR 10))))
              )
            LIMIT 50
        ) si
    ), '[]'::jsonb) INTO v_invoices;

    -- Payment History: union subscription_payments + ALL partner_payments linked by partner_id OR application_id
    SELECT COALESCE((
        SELECT jsonb_agg(row_to_json(spay) ORDER BY spay.created_at DESC)
        FROM (
            SELECT sp.id, sp.amount, sp.currency, sp.gateway AS payment_method, sp.gateway AS provider,
                   COALESCE(NULLIF(sp.gateway_payment_id, ''), sp.idempotency_key) AS provider_payment_id,
                   si.invoice_number AS transaction_ref,
                   sp.gateway_order_id, sp.gateway_payment_id, sp.status, sp.webhook_verified, sp.created_at
            FROM public.subscription_payments sp
            LEFT JOIN public.subscription_invoices si ON si.id = sp.invoice_id
            WHERE sp.institute_id = p_institute_id
            UNION ALL
            SELECT pp.id, pp.total_amount AS amount, pp.currency, pp.payment_method,
                   COALESCE(NULLIF(pp.gateway_provider, ''), pp.gateway_name, pp.payment_method) AS provider,
                   COALESCE(NULLIF(pp.gateway_payment_id, ''), pp.transaction_ref) AS provider_payment_id,
                   pp.transaction_ref,
                   pp.gateway_order_id, pp.gateway_payment_id, pp.status,
                   (LOWER(COALESCE(pp.status, '')) = 'successful') AS webhook_verified,
                   COALESCE(pp.paid_at, pp.created_at) AS created_at
            FROM public.partner_payments pp
            LEFT JOIN public.partner_applications pa ON pa.id = pp.application_id
            WHERE (pp.partner_id = p_institute_id OR pa.partner_id = p_institute_id)
              AND NOT EXISTS (
                  SELECT 1 FROM public.subscription_payments sp2
                  WHERE sp2.institute_id = p_institute_id
                    AND sp2.idempotency_key = 'partner-pay:' || pp.id::text
              )
            LIMIT 50
        ) spay
    ), '[]'::jsonb) INTO v_payments;

    SELECT COALESCE((SELECT jsonb_agg(row_to_json(se) ORDER BY se.created_at DESC) FROM (SELECT * FROM public.subscription_events WHERE institute_id = p_institute_id ORDER BY created_at DESC LIMIT 25) se), '[]'::jsonb) INTO v_sub_events;
    SELECT COALESCE((SELECT jsonb_agg(row_to_json(al) ORDER BY al.created_at DESC) FROM (SELECT id, user_email AS actor_email, event_type, module, action, resource, status, created_at FROM public.audit_logs WHERE institute_id = p_institute_id ORDER BY created_at DESC LIMIT 30) al), '[]'::jsonb) INTO v_audit_logs;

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
    v_has_admin_active := COALESCE(v_partner_rec.status, '') IN ('active', 'trial')
        OR EXISTS (SELECT 1 FROM public.institute_admin_invitations inv WHERE inv.institute_id = p_institute_id AND inv.status = 'accepted')
        OR EXISTS (SELECT 1 FROM public.central_identity_memberships m WHERE m.org_id = p_institute_id);
    v_has_agreements := NOT EXISTS (
        SELECT 1 FROM public.institute_agreements sa
        JOIN public.agreement_versions av ON av.agreement_id = sa.id AND av.is_current = TRUE
        WHERE sa.is_mandatory = TRUE AND sa.status = 'active'
          AND NOT EXISTS (SELECT 1 FROM public.agreement_acceptances aa WHERE aa.institute_id = p_institute_id AND aa.agreement_id = sa.id AND aa.version_id = av.id)
    ) OR EXISTS (SELECT 1 FROM public.partner_agreements pa WHERE pa.partner_id = p_institute_id AND pa.status = 'signed');
    v_has_active_plan := LOWER(COALESCE(v_partner_rec.status, v_institute_rec.subscription_status, '')) IN ('active', 'trial');
    v_has_users := (v_teachers_cnt + v_students_cnt + v_network_tagged_people_count) > 0
        OR EXISTS (SELECT 1 FROM public.profiles p WHERE p.institute_id = p_institute_id);

    v_health_score := COALESCE(v_partner_rec.health_score, LEAST(100, (
        (CASE WHEN v_has_active_plan THEN 30 ELSE 0 END)
        + (CASE WHEN v_has_admin_active THEN 25 ELSE 10 END)
        + (CASE WHEN v_has_agreements THEN 20 ELSE 10 END)
        + (CASE WHEN v_has_users THEN 15 ELSE 5 END)
        + (CASE WHEN v_has_domain THEN 10 ELSE 0 END)
    )));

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
$function$;

COMMIT;
