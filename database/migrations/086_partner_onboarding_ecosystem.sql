-- =============================================================================
-- Migration 086: EduSHAMIIT Complete Partner Onboarding, KYC, Zones, Plans,
-- Payments, Loans & Master Admin Lifecycle Integration
-- =============================================================================

BEGIN;

-- ---------------------------------------------------------------------------
-- 1. Extend existing public.partner_plans + add Plan Versioning
-- ---------------------------------------------------------------------------
ALTER TABLE public.partner_plans
    ADD COLUMN IF NOT EXISTS program_code TEXT NOT NULL DEFAULT 'edushamiit',
    ADD COLUMN IF NOT EXISTS plan_tier TEXT NOT NULL DEFAULT 'standard',
    ADD COLUMN IF NOT EXISTS one_time_fee NUMERIC(12,2) NOT NULL DEFAULT 0,
    ADD COLUMN IF NOT EXISTS tax_rate_pct NUMERIC(5,2) NOT NULL DEFAULT 18.00,
    ADD COLUMN IF NOT EXISTS billing_model TEXT NOT NULL DEFAULT 'one_time',
    ADD COLUMN IF NOT EXISTS supports_dedicated_zone BOOLEAN NOT NULL DEFAULT TRUE,
    ADD COLUMN IF NOT EXISTS exclusive_zone_eligible BOOLEAN NOT NULL DEFAULT FALSE,
    ADD COLUMN IF NOT EXISTS support_level TEXT NOT NULL DEFAULT 'Standard Support',
    ADD COLUMN IF NOT EXISTS training_entitlement TEXT NOT NULL DEFAULT 'Self-Paced Academy',
    ADD COLUMN IF NOT EXISTS product_access JSONB NOT NULL DEFAULT '["edushamiit_erp"]'::jsonb,
    ADD COLUMN IF NOT EXISTS benefits JSONB NOT NULL DEFAULT '[]'::jsonb,
    ADD COLUMN IF NOT EXISTS limits_json JSONB NOT NULL DEFAULT '{}'::jsonb,
    ADD COLUMN IF NOT EXISTS version_number INTEGER NOT NULL DEFAULT 1,
    ADD COLUMN IF NOT EXISTS is_recommended BOOLEAN NOT NULL DEFAULT FALSE,
    ADD COLUMN IF NOT EXISTS sort_order INTEGER NOT NULL DEFAULT 10,
    ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW();

CREATE TABLE IF NOT EXISTS public.partner_plan_versions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    plan_id UUID NOT NULL REFERENCES public.partner_plans(id) ON DELETE CASCADE,
    plan_code TEXT NOT NULL,
    version_number INTEGER NOT NULL,
    snapshot JSONB NOT NULL,
    change_summary TEXT NOT NULL DEFAULT '',
    created_by UUID NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (plan_id, version_number)
);

INSERT INTO public.partner_plans (
    code, name, description, program_code, plan_tier,
    one_time_fee, monthly_fee, annual_fee, tax_rate_pct, billing_model,
    default_revenue_share_pct, max_institutes, max_students,
    supports_dedicated_zone, exclusive_zone_eligible,
    support_level, training_entitlement, product_access, benefits, features, limits_json,
    version_number, is_recommended, sort_order, is_active
) VALUES
(
    'edushamiit_starter',
    'Starter Plan',
    'Start your EduSHAMIIT ERP partner journey.',
    'edushamiit',
    'starter',
    99000.00, 4999.00, 49990.00, 18.00, 'one_time',
    15.00, 15, 7500,
    TRUE, FALSE,
    'Basic Partner Support', 'Onboarding Kit & Marketing Collateral',
    '["edushamiit_erp", "edushamiit_partners"]'::jsonb,
    '["Sell in your selected zone", "Basic partner support", "Marketing collateral"]'::jsonb,
    '["Sell in your selected zone", "Basic partner support", "Marketing collateral", "Up to 15 institutes"]'::jsonb,
    '{"max_institutes": 15, "max_students": 7500, "radius_km_limit": 50, "zone_mode": "shared_or_local"}'::jsonb,
    1, FALSE, 1, TRUE
),
(
    'edushamiit_premium',
    'Premium Plan',
    'Grow faster with enhanced benefits.',
    'edushamiit',
    'premium',
    199000.00, 14999.00, 149990.00, 18.00, 'one_time',
    22.00, 50, 35000,
    TRUE, TRUE,
    'Priority Partner Support', 'Live Onboarding & Sales Certification',
    '["edushamiit_erp", "edushamiit_partners", "edushamiit_live"]'::jsonb,
    '["All Starter Plan benefits", "Priority partner support", "Lead sharing (zone based)", "Training and onboarding"]'::jsonb,
    '["All Starter Plan benefits", "Priority partner support", "Lead sharing (zone based)", "Training and onboarding", "Up to 50 institutes"]'::jsonb,
    '{"max_institutes": 50, "max_students": 35000, "radius_km_limit": 100, "zone_mode": "dedicated"}'::jsonb,
    1, TRUE, 2, TRUE
),
(
    'edushamiit_advance',
    'Advance Plan',
    'Maximum growth and market exclusivity.',
    'edushamiit',
    'advance',
    299000.00, 29999.00, 299990.00, 18.00, 'one_time',
    30.00, 200, 150000,
    TRUE, TRUE,
    'Dedicated Account Manager', 'Executive Enablement & Co-branded Campaigns',
    '["edushamiit_erp", "edushamiit_partners", "edushamiit_live", "ai_suite"]'::jsonb,
    '["All Premium Plan benefits", "Extended zone privileges", "Co-branded marketing support", "Dedicated account manager"]'::jsonb,
    '["All Premium Plan benefits", "Extended zone privileges", "Co-branded marketing support", "Dedicated account manager", "Up to 200 institutes"]'::jsonb,
    '{"max_institutes": 200, "max_students": 150000, "radius_km_limit": 250, "zone_mode": "exclusive"}'::jsonb,
    1, FALSE, 3, TRUE
)
ON CONFLICT (code) DO UPDATE SET
    program_code = EXCLUDED.program_code,
    plan_tier = EXCLUDED.plan_tier,
    one_time_fee = CASE WHEN public.partner_plans.one_time_fee = 0 THEN EXCLUDED.one_time_fee ELSE public.partner_plans.one_time_fee END,
    benefits = CASE WHEN public.partner_plans.benefits = '[]'::jsonb THEN EXCLUDED.benefits ELSE public.partner_plans.benefits END,
    is_recommended = EXCLUDED.is_recommended,
    sort_order = EXCLUDED.sort_order,
    updated_at = NOW();

INSERT INTO public.partner_plan_versions (plan_id, plan_code, version_number, snapshot, change_summary)
SELECT id, code, version_number,
    jsonb_build_object(
        'name', name,
        'code', code,
        'one_time_fee', one_time_fee,
        'monthly_fee', monthly_fee,
        'annual_fee', annual_fee,
        'tax_rate_pct', tax_rate_pct,
        'revenue_share_pct', default_revenue_share_pct,
        'max_institutes', max_institutes,
        'max_students', max_students,
        'benefits', benefits,
        'limits_json', limits_json,
        'support_level', support_level,
        'training_entitlement', training_entitlement
    ),
    'Initial partner plan baseline v1'
FROM public.partner_plans
WHERE code IN ('edushamiit_starter', 'edushamiit_premium', 'edushamiit_advance')
ON CONFLICT (plan_id, version_number) DO NOTHING;

-- ---------------------------------------------------------------------------
-- 2. Configurable Onboarding & Business Rules
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.partner_onboarding_configs (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    config_key TEXT NOT NULL UNIQUE,
    config_value JSONB NOT NULL DEFAULT '{}'::jsonb,
    description TEXT NOT NULL DEFAULT '',
    updated_by UUID NULL,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

INSERT INTO public.partner_onboarding_configs (config_key, config_value, description) VALUES
(
    'financial_criteria',
    '{
        "salary_ranges": [
            {"value": "below_5l", "label": "Below ₹5,00,000 / Year"},
            {"value": "5l_10l", "label": "₹5,00,000 - ₹10,00,000 / Year"},
            {"value": "10l_25l", "label": "₹10,00,000 - ₹25,00,000 / Year"},
            {"value": "above_25l", "label": "Above ₹25,00,000 / Year"}
        ],
        "turnover_ranges": [
            {"value": "below_10l", "label": "Below ₹10,00,000 / Year"},
            {"value": "10l_50l", "label": "₹10,00,000 - ₹50,00,000 / Year"},
            {"value": "50l_2cr", "label": "₹50,00,000 - ₹2 Cr / Year"},
            {"value": "above_2cr", "label": "Above ₹2 Cr / Year"}
        ],
        "investment_budgets": [
            {"value": "under_1l", "label": "Under ₹1,00,000"},
            {"value": "1l_2l", "label": "₹1,00,000 - ₹2,50,000"},
            {"value": "2_5l_5l", "label": "₹2,50,000 - ₹5,00,000"},
            {"value": "above_5l", "label": "Above ₹5,00,000"}
        ],
        "employment_types": ["Salaried Professional", "Self-Employed / Consultant", "Education Entrepreneur", "Former School Administrator"],
        "business_categories": ["EdTech / IT Reseller", "Education Trust / Society", "Consulting & Training Agency", "Regional Channel Distributor"],
        "business_experience_options": ["0 - 2 Years", "2 - 5 Years", "5 - 10 Years", "10+ Years"]
    }'::jsonb,
    'Configurable salary, turnover, budget, and business options for Onboarding Step 2'
),
(
    'activation_prerequisites',
    '{
        "require_email_verified": true,
        "require_mobile_verified": true,
        "require_kyc_verified_self_funded": false,
        "require_kyc_verified_loan": true,
        "require_agreement_accepted": true,
        "require_payment_or_loan_approved": true,
        "loan_sla_estimate": "2 - 5 business days",
        "upi_vpa": "edushamiit.partner@upi",
        "upi_merchant_name": "EduSHAMIIT Partner Network",
        "support_phone": "+91 98765 43210",
        "support_email": "partners@edushamiit.com",
        "kyc_provider_mode": "tokenized_sandbox",
        "gst_rate_pct": 18.0
    }'::jsonb,
    'Activation gates, SLA display strings, payment VPA, and KYC compliance settings'
),
(
    'program_content',
    '{
        "hero_title": "Become an Authorized EduSHAMIIT ERP Partner",
        "hero_subtitle": "Launch a high-growth education technology partnership with exclusive territory protection, enterprise cloud infrastructure, and recurring revenue share.",
        "highlights": [
            {"title": "Grow Your Business", "subtitle": "with a proven multi-campus ERP product", "icon": "rocket_launch"},
            {"title": "Flexible Plans", "subtitle": "for individual and enterprise business goals", "icon": "layers"},
            {"title": "Dedicated Zone Options", "subtitle": "with exclusive territory lock & lead sharing", "icon": "verified_user"},
            {"title": "Partner Support", "subtitle": "onboarding, training, sales kits & 24/7 help", "icon": "bar_chart"}
        ],
        "faqs": [
            {"q": "Who can apply for the EduSHAMIIT ERP Partner Program?", "a": "Both qualified individuals (education consultants, entrepreneurs) and registered businesses/LLPs/agencies can apply."},
            {"q": "What is the benefit of selecting a Dedicated Territory Zone?", "a": "Dedicated zones lock your city/pincode coverage radius against competing exclusive partners and route regional inbound leads to you."},
            {"q": "How does the Loan investment option work?", "a": "Select Loan in Step 2, complete zone & plan selection, and submit your application. Our finance team reviews within 2-5 business days; partner activation triggers after approval."}
        ]
    }'::jsonb,
    'Public Partner Program content'
)
ON CONFLICT (config_key) DO NOTHING;

-- ---------------------------------------------------------------------------
-- 3. Territory / Zone Management
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.partner_zones (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    zone_code TEXT NOT NULL UNIQUE,
    zone_name TEXT NOT NULL,
    zone_type TEXT NOT NULL CHECK (zone_type IN ('domestic', 'international', 'non_dedicated')),
    country TEXT NOT NULL DEFAULT 'India',
    state TEXT NOT NULL DEFAULT '',
    district TEXT NOT NULL DEFAULT '',
    city TEXT NOT NULL DEFAULT '',
    pincode TEXT NOT NULL DEFAULT '',
    pincode_prefixes JSONB NOT NULL DEFAULT '[]'::jsonb,
    coverage_radius_km INTEGER NOT NULL DEFAULT 50 CHECK (coverage_radius_km >= 5 AND coverage_radius_km <= 5000),
    is_exclusive BOOLEAN NOT NULL DEFAULT TRUE,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    availability_status TEXT NOT NULL DEFAULT 'available' CHECK (availability_status IN ('available', 'reserved', 'assigned', 'disabled')),
    zone_surcharge NUMERIC(12,2) NOT NULL DEFAULT 0.00,
    restrictions TEXT NOT NULL DEFAULT '',
    assigned_partner_id UUID NULL REFERENCES public.master_partners(id) ON DELETE SET NULL,
    assigned_application_id UUID NULL,
    override_reason TEXT NULL,
    created_by UUID NULL,
    updated_by UUID NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_partner_zones_lookup
    ON public.partner_zones (zone_type, country, state, pincode, is_active, availability_status);

INSERT INTO public.partner_zones (
    zone_code, zone_name, zone_type, country, state, district, city, pincode, coverage_radius_km, is_exclusive, availability_status, zone_surcharge
) VALUES
    ('ZONE-IN-UP-226010', 'Lucknow Central (226010)', 'domestic', 'India', 'Uttar Pradesh', 'Lucknow', 'Lucknow', '226010', 50, TRUE, 'available', 0.00),
    ('ZONE-IN-UP-201301', 'Noida Sector Hub (201301)', 'domestic', 'India', 'Uttar Pradesh', 'Gautam Buddha Nagar', 'Noida', '201301', 50, TRUE, 'available', 0.00),
    ('ZONE-IN-DL-110001', 'New Delhi Metro (110001)', 'domestic', 'India', 'Delhi', 'Central Delhi', 'New Delhi', '110001', 50, TRUE, 'available', 0.00),
    ('ZONE-IN-MH-400001', 'Mumbai South & Metro (400001)', 'domestic', 'India', 'Maharashtra', 'Mumbai', 'Mumbai', '400001', 50, TRUE, 'available', 0.00),
    ('ZONE-IN-KA-560001', 'Bengaluru Urban (560001)', 'domestic', 'India', 'Karnataka', 'Bengaluru Urban', 'Bengaluru', '560001', 50, TRUE, 'available', 0.00),
    ('ZONE-IN-RJ-302001', 'Jaipur Capital Region (302001)', 'domestic', 'India', 'Rajasthan', 'Jaipur', 'Jaipur', '302001', 50, TRUE, 'available', 0.00),
    ('ZONE-INTL-AE-DXB', 'UAE — Dubai & Northern Emirates', 'international', 'United Arab Emirates', 'Dubai', 'Dubai', 'Dubai', '00000', 100, TRUE, 'available', 25000.00),
    ('ZONE-INTL-SG-01', 'Singapore National Territory', 'international', 'Singapore', 'Central Region', 'Singapore', 'Singapore', '018956', 50, TRUE, 'available', 35000.00)
ON CONFLICT (zone_code) DO NOTHING;

-- ---------------------------------------------------------------------------
-- 4. Partner Applications (Persistent Multi-Step Onboarding & State Machine)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.partner_applications (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    application_code TEXT NOT NULL UNIQUE,
    program_code TEXT NOT NULL DEFAULT 'edushamiit',
    registration_type TEXT NOT NULL DEFAULT 'individual' CHECK (registration_type IN ('individual', 'business')),
    status TEXT NOT NULL DEFAULT 'DRAFT' CHECK (status IN (
        'DRAFT',
        'EMAIL_VERIFICATION_PENDING',
        'PHONE_VERIFICATION_PENDING',
        'KYC_PENDING',
        'KYC_UNDER_REVIEW',
        'KYC_REJECTED',
        'FINANCIAL_DETAILS_PENDING',
        'ZONE_SELECTION_PENDING',
        'PLAN_SELECTION_PENDING',
        'PAYMENT_PENDING',
        'PAYMENT_VERIFICATION_PENDING',
        'LOAN_SUBMITTED',
        'LOAN_UNDER_REVIEW',
        'LOAN_DOCUMENTS_REQUIRED',
        'LOAN_APPROVED',
        'LOAN_REJECTED',
        'PARTNER_ACTIVATION_PENDING',
        'ACTIVE',
        'SUSPENDED',
        'CANCELLED'
    )),
    current_step INTEGER NOT NULL DEFAULT 1 CHECK (current_step BETWEEN 1 AND 5),
    resume_token_hash TEXT NULL,

    -- Individual fields
    full_name TEXT NOT NULL DEFAULT '',
    date_of_birth TEXT NOT NULL DEFAULT '',
    gender TEXT NOT NULL DEFAULT '',
    father_or_spouse_name TEXT NOT NULL DEFAULT '',

    -- Business fields
    legal_business_name TEXT NOT NULL DEFAULT '',
    business_type TEXT NOT NULL DEFAULT '',
    authorized_representative TEXT NOT NULL DEFAULT '',
    business_registration_number TEXT NOT NULL DEFAULT '',
    gstin TEXT NOT NULL DEFAULT '',

    -- Contact + OTP states
    email TEXT NOT NULL DEFAULT '',
    phone TEXT NOT NULL DEFAULT '',
    email_verified BOOLEAN NOT NULL DEFAULT FALSE,
    phone_verified BOOLEAN NOT NULL DEFAULT FALSE,

    -- Location
    address TEXT NOT NULL DEFAULT '',
    country TEXT NOT NULL DEFAULT 'India',
    state TEXT NOT NULL DEFAULT '',
    district TEXT NOT NULL DEFAULT '',
    city TEXT NOT NULL DEFAULT '',
    pincode TEXT NOT NULL DEFAULT '',

    -- Masked identity summaries (plaintext Aadhaar never persisted here)
    pan_masked TEXT NOT NULL DEFAULT '',
    aadhaar_last4 TEXT NOT NULL DEFAULT '',
    kyc_status TEXT NOT NULL DEFAULT 'pending' CHECK (kyc_status IN ('pending', 'under_review', 'verified', 'rejected', 'resubmit_required')),

    -- Compliance & Declarations
    declarations_accepted BOOLEAN NOT NULL DEFAULT FALSE,
    terms_accepted BOOLEAN NOT NULL DEFAULT FALSE,
    consent_timestamp TIMESTAMPTZ NULL,

    -- Financial Details (Step 2)
    earning_type TEXT NOT NULL DEFAULT '',
    annual_income_range TEXT NOT NULL DEFAULT '',
    annual_turnover_range TEXT NOT NULL DEFAULT '',
    business_category TEXT NOT NULL DEFAULT '',
    business_experience TEXT NOT NULL DEFAULT '',
    investment_budget TEXT NOT NULL DEFAULT '',
    funding_type TEXT NOT NULL DEFAULT 'self_funded' CHECK (funding_type IN ('self_funded', 'loan')),

    -- Territory & Plan Selection (Step 3)
    wants_dedicated_zone BOOLEAN NOT NULL DEFAULT TRUE,
    zone_type TEXT NOT NULL DEFAULT 'domestic' CHECK (zone_type IN ('domestic', 'international', 'non_dedicated')),
    zone_id UUID NULL REFERENCES public.partner_zones(id) ON DELETE SET NULL,
    zone_country TEXT NOT NULL DEFAULT 'India',
    zone_state TEXT NOT NULL DEFAULT '',
    zone_district TEXT NOT NULL DEFAULT '',
    zone_city TEXT NOT NULL DEFAULT '',
    zone_pincode TEXT NOT NULL DEFAULT '',
    coverage_radius_km INTEGER NOT NULL DEFAULT 50,
    zone_summary TEXT NOT NULL DEFAULT '',

    plan_id UUID NULL REFERENCES public.partner_plans(id) ON DELETE SET NULL,
    plan_code TEXT NOT NULL DEFAULT '',
    plan_version INTEGER NOT NULL DEFAULT 1,
    base_amount NUMERIC(12,2) NOT NULL DEFAULT 0.00,
    zone_surcharge NUMERIC(12,2) NOT NULL DEFAULT 0.00,
    discount_amount NUMERIC(12,2) NOT NULL DEFAULT 0.00,
    tax_amount NUMERIC(12,2) NOT NULL DEFAULT 0.00,
    total_payable NUMERIC(12,2) NOT NULL DEFAULT 0.00,
    pricing_snapshot JSONB NOT NULL DEFAULT '{}'::jsonb,

    -- Review & Activation links
    assigned_reviewer_id UUID NULL,
    public_review_comment TEXT NOT NULL DEFAULT '',
    internal_notes TEXT NOT NULL DEFAULT '',
    missing_info_requests JSONB NOT NULL DEFAULT '[]'::jsonb,
    partner_id UUID NULL REFERENCES public.master_partners(id) ON DELETE SET NULL,
    partner_code TEXT NULL,

    submitted_at TIMESTAMPTZ NULL,
    activated_at TIMESTAMPTZ NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    deleted_at TIMESTAMPTZ NULL
);

CREATE INDEX IF NOT EXISTS idx_partner_apps_status ON public.partner_applications (status, funding_type, registration_type, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_partner_apps_email ON public.partner_applications (LOWER(email));
CREATE INDEX IF NOT EXISTS idx_partner_apps_code ON public.partner_applications (UPPER(application_code));

-- ---------------------------------------------------------------------------
-- 5. OTP Verifications, KYC Records, Documents
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.partner_onboarding_otps (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    application_id UUID NOT NULL REFERENCES public.partner_applications(id) ON DELETE CASCADE,
    channel TEXT NOT NULL CHECK (channel IN ('email', 'mobile')),
    target_value TEXT NOT NULL,
    otp_hash TEXT NOT NULL,
    attempts INTEGER NOT NULL DEFAULT 0,
    max_attempts INTEGER NOT NULL DEFAULT 5,
    status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'verified', 'expired', 'locked')),
    expires_at TIMESTAMPTZ NOT NULL,
    verified_at TIMESTAMPTZ NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_partner_onb_otps_lookup
    ON public.partner_onboarding_otps (application_id, channel, status, created_at DESC);

CREATE TABLE IF NOT EXISTS public.partner_kyc_records (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    application_id UUID NOT NULL UNIQUE REFERENCES public.partner_applications(id) ON DELETE CASCADE,
    partner_id UUID NULL REFERENCES public.master_partners(id) ON DELETE SET NULL,
    registration_type TEXT NOT NULL DEFAULT 'individual',
    pan_masked TEXT NOT NULL DEFAULT '',
    pan_hash TEXT NOT NULL DEFAULT '',
    pan_verified BOOLEAN NOT NULL DEFAULT FALSE,
    aadhaar_last4 TEXT NOT NULL DEFAULT '',
    aadhaar_hash TEXT NOT NULL DEFAULT '',
    aadhaar_token_ref TEXT NOT NULL DEFAULT '',
    aadhaar_verified BOOLEAN NOT NULL DEFAULT FALSE,
    gstin TEXT NOT NULL DEFAULT '',
    gst_verified BOOLEAN NOT NULL DEFAULT FALSE,
    business_reg_number TEXT NOT NULL DEFAULT '',
    provider_name TEXT NOT NULL DEFAULT 'shamiit_tokenized_kyc',
    provider_response JSONB NOT NULL DEFAULT '{}'::jsonb,
    verification_status TEXT NOT NULL DEFAULT 'pending' CHECK (verification_status IN ('pending', 'under_review', 'verified', 'rejected', 'resubmit_required')),
    reviewer_id UUID NULL,
    reviewer_notes TEXT NOT NULL DEFAULT '',
    public_notes TEXT NOT NULL DEFAULT '',
    verified_at TIMESTAMPTZ NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.partner_documents (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    application_id UUID NOT NULL REFERENCES public.partner_applications(id) ON DELETE CASCADE,
    partner_id UUID NULL REFERENCES public.master_partners(id) ON DELETE SET NULL,
    document_type TEXT NOT NULL,
    file_name TEXT NOT NULL,
    mime_type TEXT NOT NULL DEFAULT 'application/pdf',
    file_size_bytes BIGINT NOT NULL DEFAULT 0,
    storage_bucket TEXT NOT NULL DEFAULT 'master-assets',
    storage_path TEXT NOT NULL,
    review_status TEXT NOT NULL DEFAULT 'pending' CHECK (review_status IN ('pending', 'approved', 'rejected', 'reupload_required')),
    reviewer_notes TEXT NOT NULL DEFAULT '',
    uploaded_by UUID NULL,
    reviewed_by UUID NULL,
    reviewed_at TIMESTAMPTZ NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_partner_documents_app ON public.partner_documents (application_id, created_at DESC);

-- ---------------------------------------------------------------------------
-- 6. Loan Applications & Finance Reviews
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.partner_loan_applications (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    loan_reference TEXT NOT NULL UNIQUE,
    application_id UUID NOT NULL UNIQUE REFERENCES public.partner_applications(id) ON DELETE CASCADE,
    partner_id UUID NULL REFERENCES public.master_partners(id) ON DELETE SET NULL,
    applicant_name TEXT NOT NULL,
    registration_type TEXT NOT NULL DEFAULT 'individual',
    earning_type TEXT NOT NULL DEFAULT '',
    annual_income_or_turnover TEXT NOT NULL DEFAULT '',
    investment_budget TEXT NOT NULL DEFAULT '',
    requested_financing_amount NUMERIC(12,2) NOT NULL DEFAULT 0.00,
    plan_code TEXT NOT NULL DEFAULT '',
    zone_summary TEXT NOT NULL DEFAULT '',
    status TEXT NOT NULL DEFAULT 'SUBMITTED' CHECK (status IN (
        'SUBMITTED',
        'UNDER_REVIEW',
        'DOCUMENTS_REQUIRED',
        'VERIFICATION_PENDING',
        'APPROVED',
        'REJECTED',
        'WITHDRAWN'
    )),
    assigned_finance_reviewer_id UUID NULL,
    public_comments TEXT NOT NULL DEFAULT '',
    internal_comments TEXT NOT NULL DEFAULT '',
    decision_reason TEXT NOT NULL DEFAULT '',
    decided_by UUID NULL,
    decided_at TIMESTAMPTZ NULL,
    submitted_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.partner_loan_reviews (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    loan_application_id UUID NOT NULL REFERENCES public.partner_loan_applications(id) ON DELETE CASCADE,
    reviewer_id UUID NULL,
    reviewer_name TEXT NOT NULL DEFAULT '',
    action TEXT NOT NULL,
    previous_status TEXT NOT NULL,
    new_status TEXT NOT NULL,
    is_public BOOLEAN NOT NULL DEFAULT FALSE,
    comment TEXT NOT NULL DEFAULT '',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ---------------------------------------------------------------------------
-- 7. Onboarding Payments & Signed Webhook Audit
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.partner_payments (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    transaction_ref TEXT NOT NULL UNIQUE,
    application_id UUID NOT NULL REFERENCES public.partner_applications(id) ON DELETE CASCADE,
    partner_id UUID NULL REFERENCES public.master_partners(id) ON DELETE SET NULL,
    invoice_id UUID NULL REFERENCES public.partner_invoices(id) ON DELETE SET NULL,
    plan_code TEXT NOT NULL DEFAULT '',
    base_amount NUMERIC(12,2) NOT NULL DEFAULT 0.00,
    zone_surcharge NUMERIC(12,2) NOT NULL DEFAULT 0.00,
    tax_amount NUMERIC(12,2) NOT NULL DEFAULT 0.00,
    discount_amount NUMERIC(12,2) NOT NULL DEFAULT 0.00,
    total_amount NUMERIC(12,2) NOT NULL DEFAULT 0.00,
    currency TEXT NOT NULL DEFAULT 'INR',
    payment_method TEXT NOT NULL DEFAULT 'upi' CHECK (payment_method IN ('upi', 'card', 'netbanking', 'bank_transfer', 'razorpay')),
    gateway_name TEXT NOT NULL DEFAULT 'razorpay',
    gateway_order_id TEXT NULL,
    gateway_payment_id TEXT NULL,
    gateway_signature_verified BOOLEAN NOT NULL DEFAULT FALSE,
    upi_qr_data TEXT NULL,
    idempotency_key TEXT NOT NULL UNIQUE,
    status TEXT NOT NULL DEFAULT 'initiated' CHECK (status IN ('initiated', 'pending', 'successful', 'failed', 'refunded', 'partially_refunded')),
    refund_amount NUMERIC(12,2) NOT NULL DEFAULT 0.00,
    refund_reason TEXT NULL,
    failure_reason TEXT NULL,
    raw_metadata JSONB NOT NULL DEFAULT '{}'::jsonb,
    paid_at TIMESTAMPTZ NULL,
    reconciled_at TIMESTAMPTZ NULL,
    reconciled_by UUID NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.partner_payment_events (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    payment_id UUID NULL REFERENCES public.partner_payments(id) ON DELETE SET NULL,
    event_id TEXT NULL UNIQUE,
    event_type TEXT NOT NULL,
    signature_valid BOOLEAN NOT NULL DEFAULT FALSE,
    payload JSONB NOT NULL DEFAULT '{}'::jsonb,
    processed_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ---------------------------------------------------------------------------
-- 8. Partner Licenses, Zone Assignments & Status History
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.partner_licenses (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    license_key TEXT NOT NULL UNIQUE,
    partner_id UUID NOT NULL REFERENCES public.master_partners(id) ON DELETE CASCADE,
    application_id UUID NULL REFERENCES public.partner_applications(id) ON DELETE SET NULL,
    plan_code TEXT NOT NULL,
    plan_version INTEGER NOT NULL DEFAULT 1,
    entitlements JSONB NOT NULL DEFAULT '{}'::jsonb,
    status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'suspended', 'expired', 'revoked')),
    issued_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    expires_at TIMESTAMPTZ NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.partner_zone_assignments (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    zone_id UUID NOT NULL REFERENCES public.partner_zones(id) ON DELETE CASCADE,
    partner_id UUID NOT NULL REFERENCES public.master_partners(id) ON DELETE CASCADE,
    application_id UUID NULL REFERENCES public.partner_applications(id) ON DELETE SET NULL,
    is_exclusive BOOLEAN NOT NULL DEFAULT TRUE,
    override_reason TEXT NULL,
    status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'released', 'suspended')),
    assigned_by UUID NULL,
    assigned_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    released_at TIMESTAMPTZ NULL
);

CREATE TABLE IF NOT EXISTS public.partner_status_history (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    application_id UUID NOT NULL REFERENCES public.partner_applications(id) ON DELETE CASCADE,
    previous_status TEXT NOT NULL DEFAULT '',
    new_status TEXT NOT NULL,
    actor_id UUID NULL,
    actor_email TEXT NOT NULL DEFAULT 'system',
    actor_role TEXT NOT NULL DEFAULT 'system',
    reason TEXT NOT NULL DEFAULT '',
    is_public BOOLEAN NOT NULL DEFAULT TRUE,
    metadata JSONB NOT NULL DEFAULT '{}'::jsonb,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_partner_status_hist_app ON public.partner_status_history (application_id, created_at DESC);

-- ---------------------------------------------------------------------------
-- 9. Stored Procedures (State Machine, Zone Availability, Activation, KPIs)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_validate_partner_app_transition(
    p_from TEXT,
    p_to TEXT
)
RETURNS BOOLEAN
LANGUAGE plpgsql
IMMUTABLE
AS $$
BEGIN
    IF p_from = p_to THEN
        RETURN TRUE;
    END IF;
    IF p_to IN ('CANCELLED', 'SUSPENDED') THEN
        RETURN TRUE;
    END IF;
    RETURN CASE p_from
        WHEN 'DRAFT' THEN p_to IN ('EMAIL_VERIFICATION_PENDING', 'PHONE_VERIFICATION_PENDING', 'KYC_PENDING', 'FINANCIAL_DETAILS_PENDING')
        WHEN 'EMAIL_VERIFICATION_PENDING' THEN p_to IN ('PHONE_VERIFICATION_PENDING', 'KYC_PENDING', 'FINANCIAL_DETAILS_PENDING')
        WHEN 'PHONE_VERIFICATION_PENDING' THEN p_to IN ('KYC_PENDING', 'FINANCIAL_DETAILS_PENDING')
        WHEN 'KYC_PENDING' THEN p_to IN ('KYC_UNDER_REVIEW', 'FINANCIAL_DETAILS_PENDING', 'ZONE_SELECTION_PENDING', 'KYC_REJECTED')
        WHEN 'KYC_UNDER_REVIEW' THEN p_to IN ('KYC_REJECTED', 'FINANCIAL_DETAILS_PENDING', 'ZONE_SELECTION_PENDING', 'PLAN_SELECTION_PENDING', 'PAYMENT_PENDING', 'LOAN_SUBMITTED', 'PARTNER_ACTIVATION_PENDING')
        WHEN 'KYC_REJECTED' THEN p_to IN ('KYC_UNDER_REVIEW', 'KYC_PENDING')
        WHEN 'FINANCIAL_DETAILS_PENDING' THEN p_to IN ('ZONE_SELECTION_PENDING', 'PLAN_SELECTION_PENDING')
        WHEN 'ZONE_SELECTION_PENDING' THEN p_to IN ('PLAN_SELECTION_PENDING', 'PAYMENT_PENDING', 'LOAN_SUBMITTED')
        WHEN 'PLAN_SELECTION_PENDING' THEN p_to IN ('PAYMENT_PENDING', 'PAYMENT_VERIFICATION_PENDING', 'LOAN_SUBMITTED')
        WHEN 'PAYMENT_PENDING' THEN p_to IN ('PAYMENT_VERIFICATION_PENDING', 'PARTNER_ACTIVATION_PENDING', 'ACTIVE', 'PLAN_SELECTION_PENDING', 'LOAN_SUBMITTED')
        WHEN 'PAYMENT_VERIFICATION_PENDING' THEN p_to IN ('PARTNER_ACTIVATION_PENDING', 'ACTIVE', 'PAYMENT_PENDING')
        WHEN 'LOAN_SUBMITTED' THEN p_to IN ('LOAN_UNDER_REVIEW', 'LOAN_DOCUMENTS_REQUIRED', 'LOAN_APPROVED', 'LOAN_REJECTED')
        WHEN 'LOAN_UNDER_REVIEW' THEN p_to IN ('LOAN_DOCUMENTS_REQUIRED', 'LOAN_APPROVED', 'LOAN_REJECTED')
        WHEN 'LOAN_DOCUMENTS_REQUIRED' THEN p_to IN ('LOAN_UNDER_REVIEW', 'LOAN_APPROVED', 'LOAN_REJECTED')
        WHEN 'LOAN_APPROVED' THEN p_to IN ('PARTNER_ACTIVATION_PENDING', 'PAYMENT_PENDING', 'ACTIVE')
        WHEN 'PARTNER_ACTIVATION_PENDING' THEN p_to IN ('ACTIVE')
        WHEN 'SUSPENDED' THEN p_to IN ('ACTIVE')
        ELSE FALSE
    END;
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_check_partner_zone_availability(
    p_zone_type TEXT,
    p_country TEXT,
    p_state TEXT,
    p_district TEXT,
    p_city TEXT,
    p_pincode TEXT,
    p_radius_km INTEGER,
    p_exclude_app_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_conflict RECORD;
    v_zone RECORD;
    v_pin TEXT := LOWER(BTRIM(COALESCE(p_pincode, '')));
    v_city TEXT := LOWER(BTRIM(COALESCE(p_city, p_district, '')));
    v_state TEXT := LOWER(BTRIM(COALESCE(p_state, '')));
    v_country TEXT := LOWER(COALESCE(NULLIF(BTRIM(p_country), ''), 'india'));
BEGIN
    -- First inspect exclusive catalog zone matches
    SELECT id, zone_code, zone_name, is_exclusive, availability_status, zone_surcharge, assigned_partner_id
    INTO v_zone
    FROM public.partner_zones
    WHERE is_active = TRUE
      AND LOWER(country) = v_country
      AND (
          (v_pin <> '' AND LOWER(pincode) = v_pin)
          OR (v_state <> '' AND LOWER(state) = v_state AND v_city <> '' AND (LOWER(city) = v_city OR LOWER(district) = v_city))
      )
    LIMIT 1;

    IF v_zone.id IS NOT NULL AND v_zone.is_exclusive AND v_zone.availability_status IN ('assigned', 'disabled') THEN
        RETURN jsonb_build_object(
            'available', FALSE,
            'conflict_reason', format('Territory "%s" is already exclusively assigned or disabled.', v_zone.zone_name),
            'zone_id', v_zone.id,
            'zone_surcharge', v_zone.zone_surcharge
        );
    END IF;

    -- Also check active partner applications holding exclusive territory locks on the same pincode/city
    SELECT id, application_code, COALESCE(NULLIF(legal_business_name, ''), NULLIF(full_name, ''), 'Existing Applicant') AS holder_name
    INTO v_conflict
    FROM public.partner_applications
    WHERE deleted_at IS NULL
      AND id IS DISTINCT FROM p_exclude_app_id
      AND wants_dedicated_zone = TRUE
      AND status IN ('PAYMENT_VERIFICATION_PENDING', 'PARTNER_ACTIVATION_PENDING', 'ACTIVE', 'LOAN_APPROVED')
      AND LOWER(COALESCE(zone_country, 'india')) = v_country
      AND (
          (v_pin <> '' AND LOWER(COALESCE(zone_pincode, '')) = v_pin)
          OR (v_pin = '' AND v_city <> '' AND LOWER(COALESCE(zone_state, '')) = v_state AND LOWER(COALESCE(zone_city, zone_district, '')) = v_city)
      )
    LIMIT 1;

    IF v_conflict.id IS NOT NULL THEN
        RETURN jsonb_build_object(
            'available', FALSE,
            'conflict_reason', format('Exclusive territory lock active for application %s in %s.', v_conflict.application_code, COALESCE(NULLIF(v_pin, ''), v_city)),
            'zone_id', v_zone.id,
            'zone_surcharge', COALESCE(v_zone.zone_surcharge, 0)
        );
    END IF;

    RETURN jsonb_build_object(
        'available', TRUE,
        'zone_id', v_zone.id,
        'zone_code', v_zone.zone_code,
        'zone_name', v_zone.zone_name,
        'zone_surcharge', COALESCE(v_zone.zone_surcharge, CASE WHEN p_zone_type = 'international' THEN 25000.00 ELSE 0.00 END),
        'is_exclusive', COALESCE(v_zone.is_exclusive, TRUE)
    );
END;
$$;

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
BEGIN
    SELECT * INTO v_app FROM public.partner_applications WHERE id = p_app_id AND deleted_at IS NULL FOR UPDATE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Partner application not found');
    END IF;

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

    SELECT config_value INTO v_prereq FROM public.partner_onboarding_configs WHERE config_key = 'activation_prerequisites' LIMIT 1;
    SELECT * INTO v_kyc FROM public.partner_kyc_records WHERE application_id = p_app_id LIMIT 1;

    IF COALESCE((v_prereq ->> 'require_email_verified')::boolean, TRUE) AND NOT v_app.email_verified THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Email verification prerequisite not completed');
    END IF;
    IF COALESCE((v_prereq ->> 'require_mobile_verified')::boolean, TRUE) AND NOT v_app.phone_verified THEN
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
            COALESCE(NULLIF(BTRIM(v_app.zone_state), ''), 'IN-NORTH'),
            COALESCE(NULLIF(BTRIM(v_app.zone_country), ''), 'India'),
            BTRIM(v_app.gstin),
            jsonb_build_object(
                'partner_tier', COALESCE(v_plan.plan_tier, 'premium'),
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
            updated_at = NOW()
        WHERE id = v_partner_id;
    END IF;

    -- Subscription & entitlements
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

    INSERT INTO public.partner_module_entitlements (partner_id, module_key, enabled, max_seats)
    SELECT v_partner_id, m.val::text, TRUE, COALESCE(v_plan.max_students, 15000)
    FROM jsonb_array_elements_text(COALESCE(v_plan.product_access, '["edushamiit_erp"]'::jsonb)) AS m(val)
    ON CONFLICT (partner_id, module_key) DO UPDATE SET enabled = TRUE, updated_at = NOW();

    -- Signed Partner Agreement record
    INSERT INTO public.partner_agreements (partner_id, document_type, version, status, signed_by_name, signed_by_email, signed_at)
    VALUES (v_partner_id, 'EduSHAMIIT Authorized Partner Agreement', 'v2.0', 'signed', v_owner, LOWER(BTRIM(v_app.email)), COALESCE(v_app.consent_timestamp, NOW()));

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

-- ---------------------------------------------------------------------------
-- 10. RBAC Permissions & RLS Policies
-- ---------------------------------------------------------------------------
INSERT INTO public.master_permissions (key, module, label, description) VALUES
    ('partner.application.view', 'Partners', 'View Partner Applications', 'View onboarding applications'),
    ('partner.application.review', 'Partners', 'Review Partner Applications', 'Review, note, and request info on partner applications'),
    ('partner.application.approve', 'Partners', 'Approve Partner Applications', 'Approve partner onboarding applications'),
    ('partner.application.reject', 'Partners', 'Reject Partner Applications', 'Reject partner onboarding applications'),
    ('partner.kyc.verify', 'Partners', 'Verify Partner KYC', 'Approve, reject, or request new KYC documents'),
    ('partner.loan.review', 'Partners', 'Review Partner Loans', 'Review partner financing requests'),
    ('partner.loan.approve', 'Partners', 'Approve Partner Loans', 'Approve or reject partner financing requests'),
    ('partner.zone.manage', 'Partners', 'Manage Partner Zones', 'Create, edit, and assign partner territories'),
    ('partner.plan.manage', 'Partners', 'Manage Partner Plans', 'Create, version, and price partner plans'),
    ('partner.payment.view', 'Partners', 'View Partner Payments', 'Inspect onboarding payments and invoices'),
    ('partner.payment.reconcile', 'Partners', 'Reconcile Partner Payments', 'Reconcile payments and record refunds'),
    ('partner.activate', 'Partners', 'Activate Partners', 'Activate verified partner accounts & licenses'),
    ('partner.suspend', 'Partners', 'Suspend Partners', 'Suspend or reactivate active partners'),
    ('partner.reports.view', 'Partners', 'View Partner Reports', 'View partner analytics and audit reports')
ON CONFLICT (key) DO NOTHING;

INSERT INTO public.master_role_permissions (role_id, permission_key)
SELECT r.id, p.key
FROM public.master_roles r
CROSS JOIN public.master_permissions p
WHERE r.code IN ('company_owner', 'partner_success', 'finance_ops')
  AND p.key LIKE 'partner.%'
ON CONFLICT DO NOTHING;

INSERT INTO public.platform_permissions (
    permission_key, module_key, module_name, action, label, description, portal, pillar, resource_type
) VALUES
    ('partner.application.view', 'partners_onboarding', 'Partner Onboarding & Management', 'view', 'View Partner Applications', 'View onboarding applications', 'ADMIN', 'Partners & Ecosystem', 'FEATURE'),
    ('partner.application.review', 'partners_onboarding', 'Partner Onboarding & Management', 'review', 'Review Partner Applications', 'Review applications & request info', 'ADMIN', 'Partners & Ecosystem', 'FEATURE'),
    ('partner.application.approve', 'partners_onboarding', 'Partner Onboarding & Management', 'approve', 'Approve Partner Applications', 'Approve partner applications', 'ADMIN', 'Partners & Ecosystem', 'FEATURE'),
    ('partner.application.reject', 'partners_onboarding', 'Partner Onboarding & Management', 'reject', 'Reject Partner Applications', 'Reject partner applications', 'ADMIN', 'Partners & Ecosystem', 'FEATURE'),
    ('partner.kyc.verify', 'partners_onboarding', 'Partner Onboarding & Management', 'verify', 'Verify Partner KYC', 'Verify/reject masked KYC records', 'ADMIN', 'Partners & Ecosystem', 'FEATURE'),
    ('partner.loan.review', 'partners_onboarding', 'Partner Onboarding & Management', 'review', 'Review Partner Loans', 'Review partner loan applications', 'ADMIN', 'Partners & Ecosystem', 'FEATURE'),
    ('partner.loan.approve', 'partners_onboarding', 'Partner Onboarding & Management', 'approve', 'Approve Partner Loans', 'Approve or reject partner loans', 'ADMIN', 'Partners & Ecosystem', 'FEATURE'),
    ('partner.zone.manage', 'partners_onboarding', 'Partner Onboarding & Management', 'manage', 'Manage Partner Zones', 'Configure territories & exclusivity', 'ADMIN', 'Partners & Ecosystem', 'FEATURE'),
    ('partner.plan.manage', 'partners_onboarding', 'Partner Onboarding & Management', 'manage', 'Manage Partner Plans', 'Configure partner plans & pricing versions', 'ADMIN', 'Partners & Ecosystem', 'FEATURE'),
    ('partner.payment.view', 'partners_onboarding', 'Partner Onboarding & Management', 'view', 'View Partner Payments', 'View onboarding payment transactions', 'ADMIN', 'Partners & Ecosystem', 'FEATURE'),
    ('partner.payment.reconcile', 'partners_onboarding', 'Partner Onboarding & Management', 'reconcile', 'Reconcile Partner Payments', 'Verify, reconcile & refund transactions', 'ADMIN', 'Partners & Ecosystem', 'FEATURE'),
    ('partner.activate', 'partners_onboarding', 'Partner Onboarding & Management', 'activate', 'Activate Partners', 'Activate eligible partners into ecosystem', 'ADMIN', 'Partners & Ecosystem', 'FEATURE'),
    ('partner.suspend', 'partners_onboarding', 'Partner Onboarding & Management', 'suspend', 'Suspend Partners', 'Suspend/reactivate partners', 'ADMIN', 'Partners & Ecosystem', 'FEATURE'),
    ('partner.reports.view', 'partners_onboarding', 'Partner Onboarding & Management', 'view', 'View Partner Reports', 'View KPIs, charts & onboarding reports', 'ADMIN', 'Partners & Ecosystem', 'FEATURE')
ON CONFLICT (permission_key) DO NOTHING;

INSERT INTO public.platform_role_permissions (role_id, permission_id, permission_key, effect, scope_level)
SELECT r.id, p.id, p.permission_key, 'allow', 'PLATFORM'
FROM public.platform_roles r
JOIN public.platform_permissions p ON p.permission_key LIKE 'partner.%'
WHERE r.code IN ('PLATFORM_OWNER', 'PLATFORM_SUPER_ADMIN', 'BILLING_MANAGER')
ON CONFLICT (role_id, permission_key) DO NOTHING;

DO $$
DECLARE
    tbl TEXT;
BEGIN
    FOREACH tbl IN ARRAY ARRAY[
        'partner_plan_versions',
        'partner_onboarding_configs',
        'partner_zones',
        'partner_applications',
        'partner_onboarding_otps',
        'partner_kyc_records',
        'partner_documents',
        'partner_loan_applications',
        'partner_loan_reviews',
        'partner_payments',
        'partner_payment_events',
        'partner_licenses',
        'partner_zone_assignments',
        'partner_status_history'
    ]
    LOOP
        EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY;', tbl);
        IF NOT EXISTS (
            SELECT 1 FROM pg_policies WHERE schemaname = 'public' AND tablename = tbl AND policyname = 'sr_full_' || tbl
        ) THEN
            EXECUTE format('CREATE POLICY %I ON public.%I TO service_role USING (true) WITH CHECK (true);', 'sr_full_' || tbl, tbl);
        END IF;
    END LOOP;
END $$;

COMMIT;
