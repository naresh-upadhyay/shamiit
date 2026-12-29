-- =============================================================================
-- Migration 109: Consolidate Partner Plans & Billing (Single Source of Truth)
-- =============================================================================
-- 1. Eliminates duplicate partner_plans & partner_subscriptions tables;
--    unifies all licensing & billing tiers on public.subscription_plans +
--    public.institute_subscriptions + public.partner_plan_versions.
-- 2. Enforces Yearly-Only billing across plans, subscriptions, lookups, & SPs
--    (removes monthly pricing model completely).
-- 3. Adds Student-Capacity Yearly Pricing Tiers (2000, 5000, 10000, Unlimited)
--    with Actual Price vs Current (Discounted) Price in both India (INR) and
--    International (USD) markets + Full CRUD Stored Procedures.
-- 4. Adds full Coupon System (subscription_coupons & coupon redemptions) with
--    CRUD + server-side validation & pricing calculation SPs.
-- 5. Keeps public pricing responses discount-only (no raw currency amounts on
--    public catalog endpoints); exposes full breakdown on partner onboarding
--    plan selection / checkout steps and admin console.
-- =============================================================================

BEGIN;

-- ---------------------------------------------------------------------------
-- 1. Helper for consistent discount calculation
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_compute_discount_pct(
    p_actual NUMERIC,
    p_current NUMERIC
)
RETURNS NUMERIC(5,2)
LANGUAGE sql
IMMUTABLE
AS $$
    SELECT CASE
        WHEN COALESCE(p_actual, 0) > 0 AND COALESCE(p_current, 0) >= 0 AND p_current < p_actual
            THEN ROUND(((p_actual - p_current) / p_actual) * 100.0, 2)::numeric(5,2)
        ELSE 0.00::numeric(5,2)
    END;
$$;

-- ---------------------------------------------------------------------------
-- 2. Extend public.subscription_plans as Single Canonical Plan Catalog
-- ---------------------------------------------------------------------------
ALTER TABLE public.subscription_plans
    ADD COLUMN IF NOT EXISTS program_code TEXT NOT NULL DEFAULT 'edushamiit',
    ADD COLUMN IF NOT EXISTS plan_tier TEXT NOT NULL DEFAULT 'standard',
    ADD COLUMN IF NOT EXISTS billing_model TEXT NOT NULL DEFAULT 'yearly',
    ADD COLUMN IF NOT EXISTS tax_rate_pct NUMERIC(5,2) NOT NULL DEFAULT 18.00,
    ADD COLUMN IF NOT EXISTS supports_dedicated_zone BOOLEAN NOT NULL DEFAULT TRUE,
    ADD COLUMN IF NOT EXISTS exclusive_zone_eligible BOOLEAN NOT NULL DEFAULT FALSE,
    ADD COLUMN IF NOT EXISTS support_level TEXT NOT NULL DEFAULT 'Priority Support',
    ADD COLUMN IF NOT EXISTS training_entitlement TEXT NOT NULL DEFAULT 'Partner Academy',
    ADD COLUMN IF NOT EXISTS product_access JSONB NOT NULL DEFAULT '["edushamiit_erp"]'::jsonb,
    ADD COLUMN IF NOT EXISTS benefits JSONB NOT NULL DEFAULT '[]'::jsonb,
    ADD COLUMN IF NOT EXISTS limits_json JSONB NOT NULL DEFAULT '{}'::jsonb,
    ADD COLUMN IF NOT EXISTS version_number INTEGER NOT NULL DEFAULT 1,
    ADD COLUMN IF NOT EXISTS is_recommended BOOLEAN NOT NULL DEFAULT FALSE,
    ADD COLUMN IF NOT EXISTS is_unlimited_students BOOLEAN NOT NULL DEFAULT FALSE,
    ADD COLUMN IF NOT EXISTS actual_price_inr NUMERIC(12,2) NOT NULL DEFAULT 0.00,
    ADD COLUMN IF NOT EXISTS current_price_inr NUMERIC(12,2) NOT NULL DEFAULT 0.00,
    ADD COLUMN IF NOT EXISTS actual_price_usd NUMERIC(12,2) NOT NULL DEFAULT 0.00,
    ADD COLUMN IF NOT EXISTS current_price_usd NUMERIC(12,2) NOT NULL DEFAULT 0.00,
    ADD COLUMN IF NOT EXISTS usd_discount_percent NUMERIC(5,2) NOT NULL DEFAULT 0.00;

-- ---------------------------------------------------------------------------
-- 3. Student-Capacity Yearly Pricing Tiers (2000, 5000, 10000, Unlimited, ...)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.subscription_plan_student_tiers (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    plan_id UUID NOT NULL REFERENCES public.subscription_plans(id) ON DELETE CASCADE,
    tier_code TEXT NOT NULL,
    tier_label TEXT NOT NULL,
    max_students INTEGER NULL,
    is_unlimited BOOLEAN NOT NULL DEFAULT FALSE,
    actual_price_inr NUMERIC(12,2) NOT NULL DEFAULT 0.00,
    current_price_inr NUMERIC(12,2) NOT NULL DEFAULT 0.00,
    discount_pct_inr NUMERIC(5,2) NOT NULL DEFAULT 0.00,
    actual_price_usd NUMERIC(12,2) NOT NULL DEFAULT 0.00,
    current_price_usd NUMERIC(12,2) NOT NULL DEFAULT 0.00,
    discount_pct_usd NUMERIC(5,2) NOT NULL DEFAULT 0.00,
    offer_text TEXT NOT NULL DEFAULT '',
    sort_order INTEGER NOT NULL DEFAULT 10,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT subscription_plan_student_tiers_unique UNIQUE (plan_id, tier_code)
);

CREATE INDEX IF NOT EXISTS idx_sub_plan_student_tiers_plan_sort
    ON public.subscription_plan_student_tiers (plan_id, sort_order ASC);

-- ---------------------------------------------------------------------------
-- 4. Coupon Management System
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.subscription_coupons (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    code TEXT NOT NULL UNIQUE,
    title TEXT NOT NULL,
    description TEXT NOT NULL DEFAULT '',
    discount_type TEXT NOT NULL DEFAULT 'percent' CHECK (discount_type IN ('percent', 'fixed')),
    discount_value NUMERIC(12,2) NOT NULL DEFAULT 0.00,
    discount_value_usd NUMERIC(12,2) NOT NULL DEFAULT 0.00,
    max_discount_inr NUMERIC(12,2) NULL,
    max_discount_usd NUMERIC(12,2) NULL,
    min_order_amount_inr NUMERIC(12,2) NOT NULL DEFAULT 0.00,
    min_order_amount_usd NUMERIC(12,2) NOT NULL DEFAULT 0.00,
    applicable_region TEXT NOT NULL DEFAULT 'all' CHECK (applicable_region IN ('all', 'india', 'international')),
    applicable_plan_codes JSONB NOT NULL DEFAULT '[]'::jsonb,
    applicable_student_tiers JSONB NOT NULL DEFAULT '[]'::jsonb,
    max_redemptions INTEGER NULL,
    per_applicant_limit INTEGER NOT NULL DEFAULT 1,
    redeemed_count INTEGER NOT NULL DEFAULT 0,
    valid_from TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    valid_until TIMESTAMPTZ NULL,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_by UUID NULL,
    updated_by UUID NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.subscription_coupon_redemptions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    coupon_id UUID NOT NULL REFERENCES public.subscription_coupons(id) ON DELETE CASCADE,
    coupon_code TEXT NOT NULL,
    application_id UUID NULL,
    payment_id UUID NULL,
    partner_id UUID NULL,
    applicant_email TEXT NOT NULL DEFAULT '',
    region_market TEXT NOT NULL DEFAULT 'india',
    currency TEXT NOT NULL DEFAULT 'INR',
    discount_applied NUMERIC(12,2) NOT NULL DEFAULT 0.00,
    redeemed_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_coupon_redemptions_coupon ON public.subscription_coupon_redemptions (coupon_id, redeemed_at DESC);
CREATE INDEX IF NOT EXISTS idx_coupon_redemptions_email ON public.subscription_coupon_redemptions (LOWER(applicant_email), coupon_id);

-- ---------------------------------------------------------------------------
-- 5. Extend Onboarding Applications & Payments for Student Tier, Region & Coupon
-- ---------------------------------------------------------------------------
ALTER TABLE public.partner_applications
    ADD COLUMN IF NOT EXISTS student_tier_code TEXT NOT NULL DEFAULT 'students_2000',
    ADD COLUMN IF NOT EXISTS student_tier_label TEXT NOT NULL DEFAULT 'Up to 2,000 Students',
    ADD COLUMN IF NOT EXISTS max_students_selected INTEGER NULL DEFAULT 2000,
    ADD COLUMN IF NOT EXISTS region_market TEXT NOT NULL DEFAULT 'india',
    ADD COLUMN IF NOT EXISTS currency TEXT NOT NULL DEFAULT 'INR',
    ADD COLUMN IF NOT EXISTS actual_amount NUMERIC(12,2) NOT NULL DEFAULT 0.00,
    ADD COLUMN IF NOT EXISTS plan_discount_amount NUMERIC(12,2) NOT NULL DEFAULT 0.00,
    ADD COLUMN IF NOT EXISTS coupon_id UUID NULL REFERENCES public.subscription_coupons(id) ON DELETE SET NULL,
    ADD COLUMN IF NOT EXISTS coupon_code TEXT NOT NULL DEFAULT '',
    ADD COLUMN IF NOT EXISTS coupon_discount_amount NUMERIC(12,2) NOT NULL DEFAULT 0.00;

ALTER TABLE public.partner_payments
    ADD COLUMN IF NOT EXISTS student_tier_code TEXT NOT NULL DEFAULT 'students_2000',
    ADD COLUMN IF NOT EXISTS region_market TEXT NOT NULL DEFAULT 'india',
    ADD COLUMN IF NOT EXISTS currency TEXT NOT NULL DEFAULT 'INR',
    ADD COLUMN IF NOT EXISTS actual_amount NUMERIC(12,2) NOT NULL DEFAULT 0.00,
    ADD COLUMN IF NOT EXISTS coupon_code TEXT NOT NULL DEFAULT '',
    ADD COLUMN IF NOT EXISTS coupon_discount_amount NUMERIC(12,2) NOT NULL DEFAULT 0.00;

ALTER TABLE public.institute_subscriptions
    ADD COLUMN IF NOT EXISTS student_tier_code TEXT NULL,
    ADD COLUMN IF NOT EXISTS max_students_quota INTEGER NULL,
    ADD COLUMN IF NOT EXISTS region_market TEXT NOT NULL DEFAULT 'india';

ALTER TABLE public.subscription_invoices
    ADD COLUMN IF NOT EXISTS coupon_code TEXT NULL;

-- ---------------------------------------------------------------------------
-- 6. Migrate Data from partner_plans + partner_subscriptions & Deduplicate
-- ---------------------------------------------------------------------------
DO $$
DECLARE
    v_pp RECORD;
    v_target_id UUID;
    v_src_id UUID;
    v_alias RECORD;
    v_ps RECORD;
    v_plan_rec RECORD;
    v_has_partner_plans BOOLEAN := to_regclass('public.partner_plans') IS NOT NULL;
    v_has_partner_subs BOOLEAN := to_regclass('public.partner_subscriptions') IS NOT NULL;
BEGIN
    -- 6A. Merge public.partner_plans into public.subscription_plans
    IF v_has_partner_plans THEN
        FOR v_pp IN SELECT * FROM public.partner_plans LOOP
            SELECT id INTO v_target_id
            FROM public.subscription_plans
            WHERE LOWER(code) = LOWER(v_pp.code)
            LIMIT 1;

            IF v_target_id IS NULL THEN
                v_target_id := v_pp.id;
                INSERT INTO public.subscription_plans (
                    id, name, code, description, plan_type, program_code, plan_tier, billing_model,
                    price_per_year, actual_price_inr, current_price_inr,
                    actual_price_usd, current_price_usd,
                    discount_percent, usd_discount_percent,
                    tax_rate_pct, default_revenue_share_pct, max_institutes, max_students,
                    supports_dedicated_zone, exclusive_zone_eligible,
                    support_level, training_entitlement, product_access, benefits, features,
                    limits_json, version_number, is_recommended, is_active, sort_order,
                    created_at, updated_at
                ) VALUES (
                    v_pp.id,
                    v_pp.name,
                    LOWER(BTRIM(v_pp.code)),
                    COALESCE(v_pp.description, ''),
                    'partner',
                    COALESCE(v_pp.program_code, 'edushamiit'),
                    COALESCE(v_pp.plan_tier, 'standard'),
                    'yearly',
                    COALESCE(NULLIF(v_pp.annual_fee, 0), NULLIF(v_pp.one_time_fee, 0), 49990.00),
                    ROUND(COALESCE(NULLIF(v_pp.one_time_fee, 0), NULLIF(v_pp.annual_fee, 0), 49990.00) * 1.35, 2),
                    COALESCE(NULLIF(v_pp.annual_fee, 0), NULLIF(v_pp.one_time_fee, 0), 49990.00),
                    ROUND((COALESCE(NULLIF(v_pp.one_time_fee, 0), NULLIF(v_pp.annual_fee, 0), 49990.00) / 80.0) * 1.35, 2),
                    ROUND(COALESCE(NULLIF(v_pp.annual_fee, 0), NULLIF(v_pp.one_time_fee, 0), 49990.00) / 80.0, 2),
                    public.fn_compute_discount_pct(
                        ROUND(COALESCE(NULLIF(v_pp.one_time_fee, 0), NULLIF(v_pp.annual_fee, 0), 49990.00) * 1.35, 2),
                        COALESCE(NULLIF(v_pp.annual_fee, 0), NULLIF(v_pp.one_time_fee, 0), 49990.00)
                    ),
                    25.93,
                    COALESCE(v_pp.tax_rate_pct, 18.00),
                    COALESCE(v_pp.default_revenue_share_pct, 15.00),
                    COALESCE(v_pp.max_institutes, 25),
                    COALESCE(v_pp.max_students, 5000),
                    COALESCE(v_pp.supports_dedicated_zone, TRUE),
                    COALESCE(v_pp.exclusive_zone_eligible, FALSE),
                    COALESCE(v_pp.support_level, 'Priority Support'),
                    COALESCE(v_pp.training_entitlement, 'Partner Academy'),
                    COALESCE(v_pp.product_access, '["edushamiit_erp"]'::jsonb),
                    COALESCE(v_pp.benefits, v_pp.features, '[]'::jsonb),
                    COALESCE(v_pp.features, v_pp.benefits, '[]'::jsonb),
                    COALESCE(v_pp.limits_json, '{}'::jsonb),
                    COALESCE(v_pp.version_number, 1),
                    COALESCE(v_pp.is_recommended, FALSE),
                    COALESCE(v_pp.is_active, TRUE),
                    COALESCE(v_pp.sort_order, 10),
                    COALESCE(v_pp.created_at, NOW()),
                    COALESCE(v_pp.updated_at, NOW())
                )
                ON CONFLICT (code) DO NOTHING;
            ELSE
                UPDATE public.subscription_plans
                SET name = COALESCE(NULLIF(v_pp.name, ''), name),
                    description = COALESCE(NULLIF(v_pp.description, ''), description),
                    plan_type = 'partner',
                    program_code = COALESCE(v_pp.program_code, program_code),
                    plan_tier = COALESCE(v_pp.plan_tier, plan_tier),
                    billing_model = 'yearly',
                    price_per_year = COALESCE(NULLIF(v_pp.annual_fee, 0), NULLIF(v_pp.one_time_fee, 0), price_per_year),
                    tax_rate_pct = COALESCE(v_pp.tax_rate_pct, tax_rate_pct),
                    default_revenue_share_pct = COALESCE(v_pp.default_revenue_share_pct, default_revenue_share_pct),
                    max_institutes = COALESCE(v_pp.max_institutes, max_institutes),
                    max_students = COALESCE(v_pp.max_students, max_students),
                    supports_dedicated_zone = COALESCE(v_pp.supports_dedicated_zone, supports_dedicated_zone),
                    exclusive_zone_eligible = COALESCE(v_pp.exclusive_zone_eligible, exclusive_zone_eligible),
                    support_level = COALESCE(v_pp.support_level, support_level),
                    training_entitlement = COALESCE(v_pp.training_entitlement, training_entitlement),
                    product_access = COALESCE(v_pp.product_access, product_access),
                    benefits = COALESCE(v_pp.benefits, benefits),
                    features = COALESCE(v_pp.features, features),
                    limits_json = COALESCE(v_pp.limits_json, limits_json),
                    version_number = GREATEST(COALESCE(version_number, 1), COALESCE(v_pp.version_number, 1)),
                    is_recommended = COALESCE(v_pp.is_recommended, is_recommended),
                    sort_order = COALESCE(v_pp.sort_order, sort_order),
                    updated_at = NOW()
                WHERE id = v_target_id;
            END IF;

            -- Remap partner_plan_versions & partner_applications from old partner_plans.id to v_target_id
            IF to_regclass('public.partner_plan_versions') IS NOT NULL AND v_target_id <> v_pp.id THEN
                UPDATE public.partner_plan_versions SET plan_id = v_target_id WHERE plan_id = v_pp.id;
            END IF;
            UPDATE public.partner_applications SET plan_id = v_target_id WHERE plan_id = v_pp.id;
        END LOOP;
    END IF;

    -- 6B. Consolidate duplicate legacy partner alias plans into canonical EduSHAMIIT partner plans
    FOR v_alias IN
        SELECT * FROM (VALUES
            ('starter_partner', 'edushamiit_starter'),
            ('growth_partner', 'edushamiit_premium'),
            ('enterprise_partner', 'edushamiit_advance')
        ) AS m(old_code, new_code)
    LOOP
        SELECT id INTO v_src_id FROM public.subscription_plans WHERE LOWER(code) = v_alias.old_code LIMIT 1;
        SELECT id INTO v_target_id FROM public.subscription_plans WHERE LOWER(code) = v_alias.new_code LIMIT 1;

        IF v_src_id IS NOT NULL AND v_target_id IS NOT NULL AND v_src_id <> v_target_id THEN
            UPDATE public.institute_subscriptions
            SET plan_id = v_target_id, plan_code = v_alias.new_code, updated_at = NOW()
            WHERE plan_id = v_src_id OR LOWER(plan_code) = v_alias.old_code;

            UPDATE public.subscription_invoices
            SET plan_id = v_target_id
            WHERE plan_id = v_src_id;

            UPDATE public.master_partners
            SET plan_code = v_alias.new_code, updated_at = NOW()
            WHERE LOWER(plan_code) = v_alias.old_code;

            INSERT INTO public.subscription_plan_features (plan_id, feature_key, is_enabled, limit_value)
            SELECT v_target_id, feature_key, is_enabled, limit_value
            FROM public.subscription_plan_features
            WHERE plan_id = v_src_id
            ON CONFLICT (plan_id, feature_key) DO NOTHING;

            DELETE FROM public.subscription_plan_features WHERE plan_id = v_src_id;
            DELETE FROM public.subscription_plans WHERE id = v_src_id;
        END IF;
    END LOOP;

    -- 6C. Ensure every existing plan has populated Yearly Actual & Current Prices (INR + USD)
    UPDATE public.subscription_plans
    SET billing_model = 'yearly',
        current_price_inr = CASE
            WHEN COALESCE(current_price_inr, 0) > 0 THEN current_price_inr
            WHEN COALESCE(price_per_year, 0) > 0 THEN price_per_year
            ELSE 49990.00
        END,
        actual_price_inr = CASE
            WHEN COALESCE(actual_price_inr, 0) >= GREATEST(COALESCE(current_price_inr, 0), COALESCE(price_per_year, 0), 1)
                THEN actual_price_inr
            WHEN LOWER(code) LIKE '%starter%' THEN 79990.00
            WHEN LOWER(code) LIKE '%premium%' OR LOWER(code) LIKE '%growth%' THEN 199990.00
            WHEN LOWER(code) LIKE '%advance%' OR LOWER(code) LIKE '%enterprise%' THEN 399990.00
            ELSE ROUND(GREATEST(COALESCE(price_per_year, 0), 49990.00) * 1.35, 2)
        END,
        current_price_usd = CASE
            WHEN COALESCE(current_price_usd, 0) > 0 THEN current_price_usd
            WHEN LOWER(code) LIKE '%starter%' THEN 699.00
            WHEN LOWER(code) LIKE '%premium%' OR LOWER(code) LIKE '%growth%' THEN 1799.00
            WHEN LOWER(code) LIKE '%advance%' OR LOWER(code) LIKE '%enterprise%' THEN 3499.00
            ELSE ROUND(GREATEST(COALESCE(price_per_year, 0), 49990.00) / 80.0, 2)
        END,
        actual_price_usd = CASE
            WHEN COALESCE(actual_price_usd, 0) > 0 THEN actual_price_usd
            WHEN LOWER(code) LIKE '%starter%' THEN 999.00
            WHEN LOWER(code) LIKE '%premium%' OR LOWER(code) LIKE '%growth%' THEN 2499.00
            WHEN LOWER(code) LIKE '%advance%' OR LOWER(code) LIKE '%enterprise%' THEN 4999.00
            ELSE ROUND((GREATEST(COALESCE(price_per_year, 0), 49990.00) / 80.0) * 1.35, 2)
        END,
        updated_at = NOW()
    WHERE COALESCE(plan_type, 'erp') <> 'legacy_institute';

    -- Synchronize discount_percent & price_per_year after populating INR/USD
    UPDATE public.subscription_plans
    SET price_per_year = current_price_inr,
        discount_percent = public.fn_compute_discount_pct(actual_price_inr, current_price_inr),
        usd_discount_percent = public.fn_compute_discount_pct(actual_price_usd, current_price_usd),
        offer_text = CASE
            WHEN COALESCE(NULLIF(BTRIM(offer_text), ''), '') <> '' THEN offer_text
            WHEN public.fn_compute_discount_pct(actual_price_inr, current_price_inr) > 0
                THEN format('Save %s%% on Yearly Plan', TRIM(TRAILING '.00' FROM public.fn_compute_discount_pct(actual_price_inr, current_price_inr)::text))
            ELSE 'Annual Reseller License'
        END;

    -- 6D. Seed canonical student-capacity tiers (2000, 5000, 10000, Unlimited) for each plan
    FOR v_plan_rec IN
        SELECT * FROM public.subscription_plans WHERE COALESCE(plan_type, 'erp') <> 'legacy_institute'
    LOOP
        INSERT INTO public.subscription_plan_student_tiers (
            plan_id, tier_code, tier_label, max_students, is_unlimited,
            actual_price_inr, current_price_inr, discount_pct_inr,
            actual_price_usd, current_price_usd, discount_pct_usd,
            offer_text, sort_order, is_active
        )
        SELECT
            v_plan_rec.id,
            t.tier_code,
            t.tier_label,
            t.max_students,
            t.is_unlimited,
            t.act_inr,
            t.cur_inr,
            public.fn_compute_discount_pct(t.act_inr, t.cur_inr),
            t.act_usd,
            t.cur_usd,
            public.fn_compute_discount_pct(t.act_usd, t.cur_usd),
            t.offer_txt,
            t.sord,
            TRUE
        FROM (
            VALUES
                (
                    'students_2000', 'Up to 2,000 Students', 2000, FALSE,
                    ROUND(GREATEST(v_plan_rec.actual_price_inr, 49990) * 1.00, 2),
                    ROUND(GREATEST(v_plan_rec.current_price_inr, 29990) * 1.00, 2),
                    ROUND(GREATEST(v_plan_rec.actual_price_usd, 799) * 1.00, 2),
                    ROUND(GREATEST(v_plan_rec.current_price_usd, 499) * 1.00, 2),
                    'Yearly Campus Launch', 1
                ),
                (
                    'students_5000', 'Up to 5,000 Students', 5000, FALSE,
                    ROUND(GREATEST(v_plan_rec.actual_price_inr, 49990) * 1.45, 2),
                    ROUND(GREATEST(v_plan_rec.current_price_inr, 29990) * 1.38, 2),
                    ROUND(GREATEST(v_plan_rec.actual_price_usd, 799) * 1.45, 2),
                    ROUND(GREATEST(v_plan_rec.current_price_usd, 499) * 1.38, 2),
                    'Most Popular Yearly Pack', 2
                ),
                (
                    'students_10000', 'Up to 10,000 Students', 10000, FALSE,
                    ROUND(GREATEST(v_plan_rec.actual_price_inr, 49990) * 2.10, 2),
                    ROUND(GREATEST(v_plan_rec.current_price_inr, 29990) * 1.92, 2),
                    ROUND(GREATEST(v_plan_rec.actual_price_usd, 799) * 2.10, 2),
                    ROUND(GREATEST(v_plan_rec.current_price_usd, 499) * 1.92, 2),
                    'Multi-Campus Volume Savings', 3
                ),
                (
                    'students_unlimited', 'Unlimited Students', NULL, TRUE,
                    ROUND(GREATEST(v_plan_rec.actual_price_inr, 49990) * 3.20, 2),
                    ROUND(GREATEST(v_plan_rec.current_price_inr, 29990) * 2.75, 2),
                    ROUND(GREATEST(v_plan_rec.actual_price_usd, 799) * 3.20, 2),
                    ROUND(GREATEST(v_plan_rec.current_price_usd, 499) * 2.75, 2),
                    'Enterprise Unlimited Discount', 4
                )
        ) AS t(tier_code, tier_label, max_students, is_unlimited, act_inr, cur_inr, act_usd, cur_usd, offer_txt, sord)
        ON CONFLICT (plan_id, tier_code) DO NOTHING;
    END LOOP;

    -- 6E. Migrate any partner_subscriptions rows into institute_subscriptions
    IF v_has_partner_subs THEN
        FOR v_ps IN SELECT * FROM public.partner_subscriptions LOOP
            IF EXISTS (SELECT 1 FROM public.institutes WHERE id = v_ps.partner_id) THEN
                SELECT id, code, current_price_inr, max_students INTO v_plan_rec
                FROM public.subscription_plans
                WHERE LOWER(code) = CASE LOWER(COALESCE(v_ps.plan_code, ''))
                    WHEN 'starter_partner' THEN 'edushamiit_starter'
                    WHEN 'growth_partner' THEN 'edushamiit_premium'
                    WHEN 'enterprise_partner' THEN 'edushamiit_advance'
                    ELSE LOWER(COALESCE(v_ps.plan_code, 'edushamiit_premium'))
                END
                LIMIT 1;

                INSERT INTO public.institute_subscriptions (
                    institute_id, plan_id, plan_code, billing_cycle, status,
                    current_period_start, current_period_end, grace_period_days,
                    unit_price, currency, auto_renew, max_students_quota
                ) VALUES (
                    v_ps.partner_id,
                    v_plan_rec.id,
                    COALESCE(v_plan_rec.code, v_ps.plan_code, 'edushamiit_premium'),
                    'yearly',
                    CASE WHEN v_ps.status = 'past_due' THEN 'grace_period' ELSE v_ps.status END,
                    COALESCE(v_ps.current_period_start, NOW()),
                    COALESCE(v_ps.current_period_end, NOW() + INTERVAL '365 days'),
                    7,
                    COALESCE(v_plan_rec.current_price_inr, v_ps.monthly_fee, 0),
                    'INR',
                    COALESCE(v_ps.auto_renew, TRUE),
                    v_plan_rec.max_students
                )
                ON CONFLICT (institute_id) DO NOTHING;
            END IF;
        END LOOP;
    END IF;
END $$;

-- ---------------------------------------------------------------------------
-- 7. Enforce Yearly-Only Cycles + Drop Redundant Tables & Columns
-- ---------------------------------------------------------------------------
UPDATE public.institute_subscriptions SET billing_cycle = 'yearly', updated_at = NOW() WHERE LOWER(billing_cycle) = 'monthly';
UPDATE public.subscription_invoices SET billing_cycle = 'yearly' WHERE LOWER(billing_cycle) = 'monthly';
UPDATE public.master_partners SET billing_cycle = 'annual', updated_at = NOW() WHERE LOWER(billing_cycle) = 'monthly';

-- Update FKs to point strictly to public.subscription_plans
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'partner_plan_versions_plan_id_fkey') THEN
        ALTER TABLE public.partner_plan_versions DROP CONSTRAINT partner_plan_versions_plan_id_fkey;
    END IF;
    IF to_regclass('public.partner_plan_versions') IS NOT NULL THEN
        DELETE FROM public.partner_plan_versions v
        WHERE NOT EXISTS (SELECT 1 FROM public.subscription_plans sp WHERE sp.id = v.plan_id);
        ALTER TABLE public.partner_plan_versions
            ADD CONSTRAINT partner_plan_versions_plan_id_fkey
            FOREIGN KEY (plan_id) REFERENCES public.subscription_plans(id) ON DELETE CASCADE;
    END IF;

    IF EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'partner_applications_plan_id_fkey') THEN
        ALTER TABLE public.partner_applications DROP CONSTRAINT partner_applications_plan_id_fkey;
    END IF;
    UPDATE public.partner_applications a
    SET plan_id = sp.id
    FROM public.subscription_plans sp
    WHERE a.plan_id IS NOT NULL
      AND LOWER(sp.code) = LOWER(a.plan_code)
      AND NOT EXISTS (SELECT 1 FROM public.subscription_plans sp2 WHERE sp2.id = a.plan_id);
    UPDATE public.partner_applications a
    SET plan_id = NULL
    WHERE a.plan_id IS NOT NULL
      AND NOT EXISTS (SELECT 1 FROM public.subscription_plans sp WHERE sp.id = a.plan_id);
    ALTER TABLE public.partner_applications
        ADD CONSTRAINT partner_applications_plan_id_fkey
        FOREIGN KEY (plan_id) REFERENCES public.subscription_plans(id) ON DELETE SET NULL;

    IF EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'partner_invoices_subscription_id_fkey') THEN
        ALTER TABLE public.partner_invoices DROP CONSTRAINT partner_invoices_subscription_id_fkey;
    END IF;
    UPDATE public.partner_invoices pi
    SET subscription_id = sub.id
    FROM public.institute_subscriptions sub
    WHERE sub.institute_id = pi.partner_id;
    UPDATE public.partner_invoices pi
    SET subscription_id = NULL
    WHERE pi.subscription_id IS NOT NULL
      AND NOT EXISTS (SELECT 1 FROM public.institute_subscriptions sub WHERE sub.id = pi.subscription_id);
    ALTER TABLE public.partner_invoices
        ADD CONSTRAINT partner_invoices_subscription_id_fkey
        FOREIGN KEY (subscription_id) REFERENCES public.institute_subscriptions(id) ON DELETE SET NULL;

    IF EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'institute_subscriptions_billing_cycle_check') THEN
        ALTER TABLE public.institute_subscriptions DROP CONSTRAINT institute_subscriptions_billing_cycle_check;
    END IF;
    ALTER TABLE public.institute_subscriptions
        ADD CONSTRAINT institute_subscriptions_billing_cycle_check
        CHECK (billing_cycle = ANY (ARRAY['trial'::text, 'yearly'::text, 'custom'::text]));

    IF EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'master_partners_billing_cycle_check') THEN
        ALTER TABLE public.master_partners DROP CONSTRAINT master_partners_billing_cycle_check;
    END IF;
    ALTER TABLE public.master_partners
        ADD CONSTRAINT master_partners_billing_cycle_check
        CHECK (billing_cycle = ANY (ARRAY['annual'::text, 'yearly'::text, 'trial'::text]));
END $$;

-- Drop redundant tables and monthly column
ALTER TABLE public.subscription_plans DROP COLUMN IF EXISTS price_per_month;
DROP TABLE IF EXISTS public.partner_subscriptions;
DROP TABLE IF EXISTS public.partner_plans;

-- Remove 'monthly' option from platform_lookup_values (BILLING_CYCLE)
UPDATE public.platform_lookup_values v
SET status = 'INACTIVE', deleted_at = NOW(), updated_at = NOW()
FROM public.platform_lookup_keys k
WHERE v.lookup_key_id = k.id
  AND UPPER(k.key_code) = 'BILLING_CYCLE'
  AND LOWER(v.value_code) = 'monthly'
  AND v.deleted_at IS NULL;

-- Seed default coupons cleanly
INSERT INTO public.subscription_coupons (
    code, title, description, discount_type, discount_value, discount_value_usd,
    max_discount_inr, max_discount_usd, applicable_region, is_active
) VALUES
(
    'PARTNER10',
    'Annual Partner Launch 10% Off',
    'Additional 10% instant discount on any yearly EduSHAMIIT Partner plan.',
    'percent', 10.00, 10.00,
    50000.00, 750.00, 'all', TRUE
),
(
    'EDUYEAR5000',
    'Flat ₹5,000 / $75 Annual Grant',
    'Flat promotional savings on multi-campus yearly licensing tiers.',
    'fixed', 5000.00, 75.00,
    5000.00, 75.00, 'all', TRUE
)
ON CONFLICT (code) DO NOTHING;

-- ---------------------------------------------------------------------------
-- 8. Consolidated Plan, Student Tier & Coupon Stored Procedures
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_platform_list_plans(
    p_include_inactive BOOLEAN DEFAULT TRUE
)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
    SELECT jsonb_build_object(
        'plans', COALESCE((
            SELECT jsonb_agg(jsonb_build_object(
                'id', sp.id::text,
                'name', sp.name,
                'code', sp.code,
                'plan_type', sp.plan_type,
                'program_code', sp.program_code,
                'plan_tier', sp.plan_tier,
                'billing_model', 'yearly',
                'description', COALESCE(sp.description, ''),
                'actual_price_inr', COALESCE(sp.actual_price_inr, 0)::float8,
                'current_price_inr', COALESCE(sp.current_price_inr, sp.price_per_year, 0)::float8,
                'actual_price_usd', COALESCE(sp.actual_price_usd, 0)::float8,
                'current_price_usd', COALESCE(sp.current_price_usd, 0)::float8,
                'price_per_year', COALESCE(sp.current_price_inr, sp.price_per_year, 0)::float8,
                'discount_percent', public.fn_compute_discount_pct(sp.actual_price_inr, COALESCE(NULLIF(sp.current_price_inr, 0), sp.price_per_year))::float8,
                'usd_discount_percent', public.fn_compute_discount_pct(sp.actual_price_usd, sp.current_price_usd)::float8,
                'offer_text', COALESCE(sp.offer_text, ''),
                'tax_rate_pct', COALESCE(sp.tax_rate_pct, 18.0)::float8,
                'default_revenue_share_pct', COALESCE(sp.default_revenue_share_pct, 15.0)::float8,
                'trial_days', sp.trial_days,
                'grace_period_days', sp.grace_period_days,
                'max_institutes', sp.max_institutes,
                'max_students', sp.max_students,
                'is_unlimited_students', COALESCE(sp.is_unlimited_students, FALSE),
                'max_teachers', sp.max_teachers,
                'max_users', sp.max_users,
                'max_storage_mb', sp.max_storage_mb,
                'supports_dedicated_zone', COALESCE(sp.supports_dedicated_zone, TRUE),
                'exclusive_zone_eligible', COALESCE(sp.exclusive_zone_eligible, FALSE),
                'support_level', COALESCE(sp.support_level, 'Priority Support'),
                'training_entitlement', COALESCE(sp.training_entitlement, 'Partner Academy'),
                'product_access', COALESCE(sp.product_access, '["edushamiit_erp"]'::jsonb),
                'benefits', COALESCE(sp.benefits, sp.features, '[]'::jsonb),
                'features', COALESCE(sp.features, sp.benefits, '[]'::jsonb),
                'limits_json', COALESCE(sp.limits_json, '{}'::jsonb),
                'version_number', COALESCE(sp.version_number, 1),
                'is_recommended', COALESCE(sp.is_recommended, FALSE),
                'is_active', sp.is_active,
                'sort_order', COALESCE(sp.sort_order, 10),
                'updated_at', sp.updated_at,
                'institutes_count', (
                    SELECT COUNT(*)
                    FROM public.institute_subscriptions ss
                    JOIN public.institutes s ON s.id = ss.institute_id AND s.deleted_at IS NULL
                    WHERE s.id <> '00000000-0000-0000-0000-000000000001'::uuid
                      AND (ss.plan_id = sp.id OR LOWER(ss.plan_code) = LOWER(sp.code))
                ),
                'student_tiers', COALESCE((
                    SELECT jsonb_agg(jsonb_build_object(
                        'id', t.id::text,
                        'plan_id', t.plan_id::text,
                        'tier_code', t.tier_code,
                        'tier_label', t.tier_label,
                        'max_students', t.max_students,
                        'is_unlimited', t.is_unlimited,
                        'actual_price_inr', t.actual_price_inr::float8,
                        'current_price_inr', t.current_price_inr::float8,
                        'discount_pct_inr', public.fn_compute_discount_pct(t.actual_price_inr, t.current_price_inr)::float8,
                        'actual_price_usd', t.actual_price_usd::float8,
                        'current_price_usd', t.current_price_usd::float8,
                        'discount_pct_usd', public.fn_compute_discount_pct(t.actual_price_usd, t.current_price_usd)::float8,
                        'offer_text', COALESCE(t.offer_text, ''),
                        'sort_order', t.sort_order,
                        'is_active', t.is_active
                    ) ORDER BY t.sort_order ASC, COALESCE(t.max_students, 999999999) ASC)
                    FROM public.subscription_plan_student_tiers t
                    WHERE t.plan_id = sp.id AND (p_include_inactive OR t.is_active = TRUE)
                ), '[]'::jsonb),
                'plan_features', COALESCE((
                    SELECT jsonb_agg(jsonb_build_object(
                        'feature_key', sf.feature_key,
                        'feature_name', sf.feature_name,
                        'category', sf.category,
                        'value_type', sf.value_type,
                        'is_enabled', COALESCE(spf.is_enabled, FALSE),
                        'limit_value', spf.limit_value
                    ) ORDER BY sf.display_order)
                    FROM public.subscription_features sf
                    LEFT JOIN public.subscription_plan_features spf ON spf.plan_id = sp.id AND spf.feature_key = sf.feature_key
                ), '[]'::jsonb)
            ) ORDER BY COALESCE(sp.sort_order, 10) ASC, COALESCE(sp.current_price_inr, sp.price_per_year, 0) ASC)
            FROM public.subscription_plans sp
            WHERE COALESCE(sp.plan_type, 'erp') <> 'legacy_institute'
              AND (p_include_inactive OR sp.is_active = TRUE)
        ), '[]'::jsonb),
        'versions', COALESCE((
            SELECT jsonb_agg(row_to_json(v))
            FROM (
                SELECT id::text AS id, plan_id::text AS plan_id, plan_code, version_number, snapshot, change_summary, created_at
                FROM public.partner_plan_versions
                ORDER BY created_at DESC
                LIMIT 100
            ) v
        ), '[]'::jsonb),
        'features_catalog', COALESCE((
            SELECT jsonb_agg(row_to_json(sf) ORDER BY sf.display_order)
            FROM public.subscription_features sf
        ), '[]'::jsonb)
    );
$$;

-- Drop ambiguous older signatures and unify subscription listing on subscription_plans
DROP FUNCTION IF EXISTS public.fn_platform_list_subscriptions(text, text, text, text, text);
DROP FUNCTION IF EXISTS public.fn_platform_list_subscriptions_v2(text, text, text, text, text, text);

CREATE OR REPLACE FUNCTION public.fn_platform_list_subscriptions_v2(
    p_search TEXT DEFAULT NULL,
    p_status TEXT DEFAULT NULL,
    p_plan_code TEXT DEFAULT NULL,
    p_cycle TEXT DEFAULT NULL,
    p_sort_by TEXT DEFAULT 'current_period_end',
    p_sort_dir TEXT DEFAULT 'ASC'
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_sb TEXT := COALESCE(NULLIF(LOWER(TRIM(COALESCE(p_sort_by, ''))), ''), 'current_period_end');
    v_sd TEXT := CASE WHEN UPPER(TRIM(COALESCE(p_sort_dir, 'ASC'))) = 'DESC' THEN 'DESC' ELSE 'ASC' END;
    v_arr NUMERIC := 0;
    v_active_cnt INT := 0;
    v_trial_cnt INT := 0;
    v_grace_cnt INT := 0;
    v_expiring_7d INT := 0;
    v_total_subs INT := 0;
    v_plan_bundle JSONB;
BEGIN
    SELECT
        COUNT(*),
        COUNT(*) FILTER (WHERE LOWER(ss.status) = 'active'),
        COUNT(*) FILTER (WHERE LOWER(ss.status) = 'trial'),
        COUNT(*) FILTER (WHERE LOWER(ss.status) = 'grace_period'),
        COUNT(*) FILTER (WHERE LOWER(ss.status) = 'trial' AND ss.trial_ends_at IS NOT NULL AND ss.trial_ends_at <= NOW() + INTERVAL '7 days'),
        COALESCE(ROUND(SUM(
            CASE
                WHEN LOWER(ss.status) = 'active'
                    THEN COALESCE(NULLIF(ss.unit_price, 0), sp.current_price_inr, sp.price_per_year, 0)
                ELSE 0
            END
        ), 2), 0)
    INTO v_total_subs, v_active_cnt, v_trial_cnt, v_grace_cnt, v_expiring_7d, v_arr
    FROM public.institute_subscriptions ss
    JOIN public.institutes s ON s.id = ss.institute_id AND s.deleted_at IS NULL
    LEFT JOIN public.master_partners mp ON mp.id = s.id AND mp.deleted_at IS NULL
    LEFT JOIN public.subscription_plans sp ON sp.id = ss.plan_id OR LOWER(sp.code) = LOWER(ss.plan_code)
    WHERE s.id <> '00000000-0000-0000-0000-000000000001'::uuid;

    v_plan_bundle := public.fn_platform_list_plans(TRUE);

    RETURN jsonb_build_object(
        'kpis', jsonb_build_object(
            'arr_inr', v_arr,
            'mrr_inr', ROUND(v_arr / 12.0, 2),
            'total_subscriptions', v_total_subs,
            'active_count', v_active_cnt,
            'trial_count', v_trial_cnt,
            'grace_period_count', v_grace_cnt,
            'trials_expiring_7d', v_expiring_7d,
            'active_plans_count', (SELECT COUNT(*) FROM public.subscription_plans WHERE is_active = TRUE AND COALESCE(plan_type, 'erp') <> 'legacy_institute'),
            'active_coupons_count', (SELECT COUNT(*) FROM public.subscription_coupons WHERE is_active = TRUE)
        ),
        'subscriptions', COALESCE((
            SELECT jsonb_agg(jsonb_build_object(
                'id', ss.id::text,
                'institute_id', s.id::text,
                'partner_id', s.id::text,
                'institute_name', COALESCE(mp.company_name, s.name),
                'partner_name', COALESCE(mp.company_name, s.name),
                'institute_code', COALESCE(mp.partner_code, s.institute_code),
                'partner_code', COALESCE(mp.partner_code, s.institute_code),
                'owner_email', COALESCE(mp.owner_email, s.owner_email),
                'plan_id', ss.plan_id::text,
                'plan_code', ss.plan_code,
                'plan_name', COALESCE(sp.name, INITCAP(REPLACE(ss.plan_code, '_', ' '))),
                'student_tier_code', COALESCE(ss.student_tier_code, 'students_' || COALESCE(sp.max_students, 5000)::text),
                'billing_cycle', CASE WHEN LOWER(ss.billing_cycle) = 'trial' THEN 'trial' ELSE 'yearly' END,
                'status', ss.status,
                'unit_price', COALESCE(NULLIF(ss.unit_price, 0), sp.current_price_inr, sp.price_per_year, 0)::float8,
                'revenue_share_pct', COALESCE(mp.revenue_share_pct, sp.default_revenue_share_pct, 15.0)::float8,
                'currency', COALESCE(NULLIF(ss.currency, ''), 'INR'),
                'region_market', COALESCE(NULLIF(ss.region_market, ''), 'india'),
                'trial_ends_at', ss.trial_ends_at,
                'current_period_start', ss.current_period_start,
                'current_period_end', ss.current_period_end,
                'grace_period_days', ss.grace_period_days,
                'grace_period_ends_at', ss.grace_period_ends_at,
                'auto_renew', ss.auto_renew,
                'max_institutes_quota', COALESCE(mp.max_institutes_quota, sp.max_institutes, 25),
                'institutes_count_reported', COALESCE(mp.institutes_count_reported, 0),
                'max_students', COALESCE(ss.max_students_quota, mp.max_students_quota, sp.max_students, 5000),
                'max_teachers', COALESCE(sp.max_teachers, 50),
                'students_count', COALESCE(mp.students_count_reported, 0),
                'open_invoices_count', (SELECT COUNT(*) FROM public.subscription_invoices si WHERE si.institute_id = s.id AND LOWER(si.status) IN ('issued', 'overdue')),
                'updated_at', ss.updated_at
            ) ORDER BY
                CASE WHEN v_sd = 'ASC' AND v_sb = 'institute_name' THEN LOWER(COALESCE(mp.company_name, s.name, '')) END ASC NULLS LAST,
                CASE WHEN v_sd = 'DESC' AND v_sb = 'institute_name' THEN LOWER(COALESCE(mp.company_name, s.name, '')) END DESC NULLS LAST,
                CASE WHEN v_sd = 'ASC' AND v_sb IN ('plan_name', 'plan_code') THEN LOWER(COALESCE(sp.name, ss.plan_code, '')) END ASC NULLS LAST,
                CASE WHEN v_sd = 'DESC' AND v_sb IN ('plan_name', 'plan_code') THEN LOWER(COALESCE(sp.name, ss.plan_code, '')) END DESC NULLS LAST,
                CASE WHEN v_sd = 'ASC' AND v_sb = 'billing_cycle' THEN LOWER(COALESCE(ss.billing_cycle, '')) END ASC NULLS LAST,
                CASE WHEN v_sd = 'DESC' AND v_sb = 'billing_cycle' THEN LOWER(COALESCE(ss.billing_cycle, '')) END DESC NULLS LAST,
                CASE WHEN v_sd = 'ASC' AND v_sb = 'status' THEN LOWER(COALESCE(ss.status, '')) END ASC NULLS LAST,
                CASE WHEN v_sd = 'DESC' AND v_sb = 'status' THEN LOWER(COALESCE(ss.status, '')) END DESC NULLS LAST,
                CASE WHEN v_sd = 'ASC' AND v_sb = 'unit_price' THEN COALESCE(ss.unit_price, 0) END ASC NULLS LAST,
                CASE WHEN v_sd = 'DESC' AND v_sb = 'unit_price' THEN COALESCE(ss.unit_price, 0) END DESC NULLS LAST,
                CASE WHEN v_sd = 'ASC' AND v_sb = 'current_period_end' THEN ss.current_period_end END ASC NULLS LAST,
                CASE WHEN v_sd = 'DESC' AND v_sb = 'current_period_end' THEN ss.current_period_end END DESC NULLS LAST,
                ss.current_period_end ASC NULLS LAST
            )
            FROM public.institute_subscriptions ss
            JOIN public.institutes s ON s.id = ss.institute_id AND s.deleted_at IS NULL
            LEFT JOIN public.master_partners mp ON mp.id = s.id AND mp.deleted_at IS NULL
            LEFT JOIN public.subscription_plans sp ON sp.id = ss.plan_id OR LOWER(sp.code) = LOWER(ss.plan_code)
            WHERE s.id <> '00000000-0000-0000-0000-000000000001'::uuid
              AND (NULLIF(TRIM(p_search), '') IS NULL
                   OR COALESCE(mp.company_name, s.name) ILIKE '%' || TRIM(p_search) || '%'
                   OR COALESCE(mp.partner_code, s.institute_code, '') ILIKE '%' || TRIM(p_search) || '%'
                   OR COALESCE(mp.owner_email, s.owner_email, '') ILIKE '%' || TRIM(p_search) || '%')
              AND (NULLIF(TRIM(p_status), '') IS NULL OR LOWER(p_status) = 'all' OR LOWER(ss.status) = LOWER(p_status))
              AND (NULLIF(TRIM(p_plan_code), '') IS NULL OR LOWER(p_plan_code) = 'all' OR LOWER(ss.plan_code) = LOWER(p_plan_code))
              AND (NULLIF(TRIM(p_cycle), '') IS NULL OR LOWER(p_cycle) = 'all' OR LOWER(ss.billing_cycle) = LOWER(p_cycle))
        ), '[]'::jsonb),
        'plans', COALESCE(v_plan_bundle -> 'plans', '[]'::jsonb),
        'plan_versions', COALESCE(v_plan_bundle -> 'versions', '[]'::jsonb),
        'features_catalog', COALESCE(v_plan_bundle -> 'features_catalog', '[]'::jsonb)
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_platform_list_subscriptions(
    p_search TEXT DEFAULT NULL,
    p_status TEXT DEFAULT NULL,
    p_plan_code TEXT DEFAULT NULL,
    p_sort_by TEXT DEFAULT 'current_period_end',
    p_sort_dir TEXT DEFAULT 'ASC'
)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
    SELECT public.fn_platform_list_subscriptions_v2(p_search, p_status, p_plan_code, NULL, p_sort_by, p_sort_dir);
$$;

-- Drop legacy 19-arg overload that referenced dropped price_per_month
DROP FUNCTION IF EXISTS public.fn_platform_upsert_plan(uuid, text, text, text, text, numeric, numeric, numeric, text, integer, integer, integer, integer, integer, integer, boolean, jsonb, jsonb, uuid);

-- Plan Upsert V2 (Single Canonical SP with Regional Yearly Pricing, Student Tiers, Feature Matrix & Version Audit)
CREATE OR REPLACE FUNCTION public.fn_platform_upsert_plan_v2(
    p_payload JSONB,
    p_actor_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_plan_id UUID := NULLIF(BTRIM(COALESCE(p_payload ->> 'plan_id', p_payload ->> 'id', '')), '')::uuid;
    v_code TEXT := LOWER(BTRIM(COALESCE(p_payload ->> 'code', '')));
    v_name TEXT := BTRIM(COALESCE(p_payload ->> 'name', ''));
    v_act_inr NUMERIC(12,2) := GREATEST(COALESCE((p_payload ->> 'actual_price_inr')::numeric, (p_payload ->> 'price_per_year')::numeric, (p_payload ->> 'one_time_fee')::numeric, 0), 0);
    v_cur_inr NUMERIC(12,2) := GREATEST(COALESCE((p_payload ->> 'current_price_inr')::numeric, (p_payload ->> 'price_per_year')::numeric, (p_payload ->> 'annual_fee')::numeric, v_act_inr, 0), 0);
    v_act_usd NUMERIC(12,2) := GREATEST(COALESCE((p_payload ->> 'actual_price_usd')::numeric, ROUND(v_act_inr / 80.0, 2), 0), 0);
    v_cur_usd NUMERIC(12,2) := GREATEST(COALESCE((p_payload ->> 'current_price_usd')::numeric, ROUND(v_cur_inr / 80.0, 2), 0), 0);
    v_disc_inr NUMERIC(5,2);
    v_disc_usd NUMERIC(5,2);
    v_next_ver INTEGER := 1;
    v_benefits JSONB := COALESCE(p_payload -> 'benefits', p_payload -> 'features', '[]'::jsonb);
    v_tier JSONB;
    v_t_id UUID;
    v_t_code TEXT;
    v_t_label TEXT;
    v_t_max INT;
    v_t_unlim BOOLEAN;
    v_t_act_inr NUMERIC(12,2);
    v_t_cur_inr NUMERIC(12,2);
    v_t_act_usd NUMERIC(12,2);
    v_t_cur_usd NUMERIC(12,2);
    v_pf JSONB;
    v_keep_tier_ids UUID[] := ARRAY[]::UUID[];
    v_profile_id UUID;
    v_saved RECORD;
BEGIN
    SELECT id INTO v_profile_id FROM public.profiles WHERE id = p_actor_id OR user_id = p_actor_id::text LIMIT 1;
    IF v_name = '' OR v_code = '' THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Plan name and slug code are required');
    END IF;
    IF v_cur_inr > v_act_inr AND v_act_inr > 0 THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Current INR price cannot exceed Actual INR price');
    END IF;
    IF v_cur_usd > v_act_usd AND v_act_usd > 0 THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Current USD price cannot exceed Actual USD price');
    END IF;

    IF v_act_inr = 0 AND v_cur_inr > 0 THEN v_act_inr := v_cur_inr; END IF;
    IF v_act_usd = 0 AND v_cur_usd > 0 THEN v_act_usd := v_cur_usd; END IF;
    v_disc_inr := public.fn_compute_discount_pct(v_act_inr, v_cur_inr);
    v_disc_usd := public.fn_compute_discount_pct(v_act_usd, v_cur_usd);

    IF v_plan_id IS NULL THEN
        SELECT id INTO v_plan_id FROM public.subscription_plans WHERE LOWER(code) = v_code LIMIT 1;
    END IF;

    IF v_plan_id IS NOT NULL THEN
        SELECT COALESCE(version_number, 1) + 1 INTO v_next_ver FROM public.subscription_plans WHERE id = v_plan_id;
        UPDATE public.subscription_plans
        SET name = v_name,
            code = v_code,
            plan_type = COALESCE(NULLIF(BTRIM(p_payload ->> 'plan_type'), ''), plan_type, 'partner'),
            program_code = COALESCE(NULLIF(BTRIM(p_payload ->> 'program_code'), ''), program_code, 'edushamiit'),
            plan_tier = COALESCE(NULLIF(BTRIM(p_payload ->> 'plan_tier'), ''), plan_tier, 'standard'),
            billing_model = 'yearly',
            description = COALESCE(p_payload ->> 'description', description),
            actual_price_inr = v_act_inr,
            current_price_inr = v_cur_inr,
            price_per_year = v_cur_inr,
            actual_price_usd = v_act_usd,
            current_price_usd = v_cur_usd,
            discount_percent = v_disc_inr,
            usd_discount_percent = v_disc_usd,
            offer_text = COALESCE(NULLIF(BTRIM(p_payload ->> 'offer_text'), ''), CASE WHEN v_disc_inr > 0 THEN format('Save %s%% Yearly', TRIM(TRAILING '.00' FROM v_disc_inr::text)) ELSE offer_text END),
            tax_rate_pct = COALESCE((p_payload ->> 'tax_rate_pct')::numeric, tax_rate_pct, 18.0),
            default_revenue_share_pct = COALESCE((p_payload ->> 'default_revenue_share_pct')::numeric, default_revenue_share_pct, 15.0),
            trial_days = COALESCE((p_payload ->> 'trial_days')::int, trial_days, 14),
            grace_period_days = COALESCE((p_payload ->> 'grace_period_days')::int, grace_period_days, 7),
            max_institutes = COALESCE((p_payload ->> 'max_institutes')::int, max_institutes, 25),
            max_students = COALESCE((p_payload ->> 'max_students')::int, max_students, 5000),
            is_unlimited_students = COALESCE((p_payload ->> 'is_unlimited_students')::boolean, is_unlimited_students, FALSE),
            max_teachers = COALESCE((p_payload ->> 'max_teachers')::int, max_teachers, 50),
            max_users = COALESCE((p_payload ->> 'max_users')::int, max_users, 600),
            max_storage_mb = COALESCE((p_payload ->> 'max_storage_mb')::int, max_storage_mb, 5120),
            supports_dedicated_zone = COALESCE((p_payload ->> 'supports_dedicated_zone')::boolean, supports_dedicated_zone, TRUE),
            exclusive_zone_eligible = COALESCE((p_payload ->> 'exclusive_zone_eligible')::boolean, exclusive_zone_eligible, FALSE),
            support_level = COALESCE(NULLIF(p_payload ->> 'support_level', ''), support_level),
            training_entitlement = COALESCE(NULLIF(p_payload ->> 'training_entitlement', ''), training_entitlement),
            product_access = COALESCE(p_payload -> 'product_access', product_access),
            benefits = v_benefits,
            features = COALESCE(p_payload -> 'features', v_benefits),
            limits_json = COALESCE(p_payload -> 'limits_json', limits_json),
            version_number = v_next_ver,
            is_recommended = COALESCE((p_payload ->> 'is_recommended')::boolean, is_recommended),
            is_active = COALESCE((p_payload ->> 'is_active')::boolean, is_active),
            sort_order = COALESCE((p_payload ->> 'sort_order')::int, sort_order, 10),
            updated_by = COALESCE(v_profile_id, updated_by),
            updated_at = NOW()
        WHERE id = v_plan_id
        RETURNING id::text AS id, code, name, version_number, current_price_inr::float8 AS current_price_inr, discount_percent::float8 AS discount_percent
        INTO v_saved;
    ELSE
        v_plan_id := gen_random_uuid();
        INSERT INTO public.subscription_plans (
            id, name, code, plan_type, program_code, plan_tier, billing_model, description,
            actual_price_inr, current_price_inr, price_per_year, actual_price_usd, current_price_usd,
            discount_percent, usd_discount_percent, offer_text, tax_rate_pct, default_revenue_share_pct,
            trial_days, grace_period_days, max_institutes, max_students, is_unlimited_students,
            max_teachers, max_users, max_storage_mb, supports_dedicated_zone, exclusive_zone_eligible,
            support_level, training_entitlement, product_access, benefits, features, limits_json,
            version_number, is_recommended, is_active, sort_order, created_by, updated_by
        ) VALUES (
            v_plan_id, v_name, v_code,
            COALESCE(NULLIF(BTRIM(p_payload ->> 'plan_type'), ''), 'partner'),
            COALESCE(NULLIF(BTRIM(p_payload ->> 'program_code'), ''), 'edushamiit'),
            COALESCE(NULLIF(BTRIM(p_payload ->> 'plan_tier'), ''), 'standard'),
            'yearly',
            COALESCE(p_payload ->> 'description', ''),
            v_act_inr, v_cur_inr, v_cur_inr, v_act_usd, v_cur_usd,
            v_disc_inr, v_disc_usd,
            COALESCE(NULLIF(BTRIM(p_payload ->> 'offer_text'), ''), CASE WHEN v_disc_inr > 0 THEN format('Save %s%% Yearly', TRIM(TRAILING '.00' FROM v_disc_inr::text)) ELSE 'Annual License' END),
            COALESCE((p_payload ->> 'tax_rate_pct')::numeric, 18.0),
            COALESCE((p_payload ->> 'default_revenue_share_pct')::numeric, 15.0),
            COALESCE((p_payload ->> 'trial_days')::int, 14),
            COALESCE((p_payload ->> 'grace_period_days')::int, 7),
            COALESCE((p_payload ->> 'max_institutes')::int, 25),
            COALESCE((p_payload ->> 'max_students')::int, 5000),
            COALESCE((p_payload ->> 'is_unlimited_students')::boolean, FALSE),
            COALESCE((p_payload ->> 'max_teachers')::int, 50),
            COALESCE((p_payload ->> 'max_users')::int, 600),
            COALESCE((p_payload ->> 'max_storage_mb')::int, 5120),
            COALESCE((p_payload ->> 'supports_dedicated_zone')::boolean, TRUE),
            COALESCE((p_payload ->> 'exclusive_zone_eligible')::boolean, FALSE),
            COALESCE(NULLIF(p_payload ->> 'support_level', ''), 'Priority Support'),
            COALESCE(NULLIF(p_payload ->> 'training_entitlement', ''), 'Partner Academy'),
            COALESCE(p_payload -> 'product_access', '["edushamiit_erp"]'::jsonb),
            v_benefits,
            COALESCE(p_payload -> 'features', v_benefits),
            COALESCE(p_payload -> 'limits_json', '{}'::jsonb),
            1,
            COALESCE((p_payload ->> 'is_recommended')::boolean, FALSE),
            COALESCE((p_payload ->> 'is_active')::boolean, TRUE),
            COALESCE((p_payload ->> 'sort_order')::int, 10),
            v_profile_id, v_profile_id
        )
        RETURNING id::text AS id, code, name, version_number, current_price_inr::float8 AS current_price_inr, discount_percent::float8 AS discount_percent
        INTO v_saved;
    END IF;

    -- Sync student tiers if supplied
    IF (p_payload ? 'student_tiers') AND jsonb_typeof(p_payload -> 'student_tiers') = 'array' THEN
        FOR v_tier IN SELECT * FROM jsonb_array_elements(p_payload -> 'student_tiers') LOOP
            v_t_code := LOWER(BTRIM(COALESCE(v_tier ->> 'tier_code', '')));
            v_t_unlim := COALESCE((v_tier ->> 'is_unlimited')::boolean, FALSE);
            v_t_max := CASE WHEN v_t_unlim THEN NULL ELSE NULLIF((v_tier ->> 'max_students')::int, 0) END;
            IF v_t_code = '' THEN
                v_t_code := CASE WHEN v_t_unlim THEN 'students_unlimited' ELSE 'students_' || COALESCE(v_t_max, 2000)::text END;
            END IF;
            v_t_label := COALESCE(NULLIF(BTRIM(v_tier ->> 'tier_label'), ''), CASE WHEN v_t_unlim THEN 'Unlimited Students' ELSE format('Up to %s Students', COALESCE(v_t_max, 2000)) END);
            v_t_act_inr := GREATEST(COALESCE((v_tier ->> 'actual_price_inr')::numeric, v_act_inr), 0);
            v_t_cur_inr := GREATEST(COALESCE((v_tier ->> 'current_price_inr')::numeric, v_cur_inr), 0);
            IF v_t_cur_inr > v_t_act_inr AND v_t_act_inr > 0 THEN
                RETURN jsonb_build_object('success', FALSE, 'error', format('Tier "%s": Current INR price cannot exceed Actual INR price', v_t_label));
            END IF;
            v_t_act_usd := GREATEST(COALESCE((v_tier ->> 'actual_price_usd')::numeric, v_act_usd), 0);
            v_t_cur_usd := GREATEST(COALESCE((v_tier ->> 'current_price_usd')::numeric, v_cur_usd), 0);
            IF v_t_cur_usd > v_t_act_usd AND v_t_act_usd > 0 THEN
                RETURN jsonb_build_object('success', FALSE, 'error', format('Tier "%s": Current USD price cannot exceed Actual USD price', v_t_label));
            END IF;

            INSERT INTO public.subscription_plan_student_tiers (
                plan_id, tier_code, tier_label, max_students, is_unlimited,
                actual_price_inr, current_price_inr, discount_pct_inr,
                actual_price_usd, current_price_usd, discount_pct_usd,
                offer_text, sort_order, is_active, updated_at
            ) VALUES (
                v_plan_id, v_t_code, v_t_label, v_t_max, v_t_unlim,
                v_t_act_inr, v_t_cur_inr, public.fn_compute_discount_pct(v_t_act_inr, v_t_cur_inr),
                v_t_act_usd, v_t_cur_usd, public.fn_compute_discount_pct(v_t_act_usd, v_t_cur_usd),
                COALESCE(v_tier ->> 'offer_text', ''),
                COALESCE((v_tier ->> 'sort_order')::int, 10),
                COALESCE((v_tier ->> 'is_active')::boolean, TRUE),
                NOW()
            )
            ON CONFLICT (plan_id, tier_code) DO UPDATE SET
                tier_label = EXCLUDED.tier_label,
                max_students = EXCLUDED.max_students,
                is_unlimited = EXCLUDED.is_unlimited,
                actual_price_inr = EXCLUDED.actual_price_inr,
                current_price_inr = EXCLUDED.current_price_inr,
                discount_pct_inr = EXCLUDED.discount_pct_inr,
                actual_price_usd = EXCLUDED.actual_price_usd,
                current_price_usd = EXCLUDED.current_price_usd,
                discount_pct_usd = EXCLUDED.discount_pct_usd,
                offer_text = EXCLUDED.offer_text,
                sort_order = EXCLUDED.sort_order,
                is_active = EXCLUDED.is_active,
                updated_at = NOW()
            RETURNING id INTO v_t_id;

            v_keep_tier_ids := array_append(v_keep_tier_ids, v_t_id);
        END LOOP;

        IF COALESCE((p_payload ->> 'replace_tiers')::boolean, FALSE) THEN
            DELETE FROM public.subscription_plan_student_tiers
            WHERE plan_id = v_plan_id AND NOT (id = ANY(v_keep_tier_ids));
        END IF;
    ELSIF NOT EXISTS (SELECT 1 FROM public.subscription_plan_student_tiers WHERE plan_id = v_plan_id) THEN
        INSERT INTO public.subscription_plan_student_tiers (
            plan_id, tier_code, tier_label, max_students, is_unlimited,
            actual_price_inr, current_price_inr, discount_pct_inr,
            actual_price_usd, current_price_usd, discount_pct_usd,
            offer_text, sort_order, is_active
        )
        SELECT
            v_plan_id, x.tc, x.tl, x.ms, x.unlim,
            x.ai, x.ci, public.fn_compute_discount_pct(x.ai, x.ci),
            x.au, x.cu, public.fn_compute_discount_pct(x.au, x.cu),
            x.ot, x.so, TRUE
        FROM (VALUES
            ('students_2000', 'Up to 2,000 Students', 2000, FALSE, ROUND(v_act_inr * 1.00, 2), ROUND(v_cur_inr * 1.00, 2), ROUND(v_act_usd * 1.00, 2), ROUND(v_cur_usd * 1.00, 2), 'Yearly Entry Tier', 1),
            ('students_5000', 'Up to 5,000 Students', 5000, FALSE, ROUND(v_act_inr * 1.45, 2), ROUND(v_cur_inr * 1.38, 2), ROUND(v_act_usd * 1.45, 2), ROUND(v_cur_usd * 1.38, 2), 'Growth Campus Tier', 2),
            ('students_10000', 'Up to 10,000 Students', 10000, FALSE, ROUND(v_act_inr * 2.10, 2), ROUND(v_cur_inr * 1.92, 2), ROUND(v_act_usd * 2.10, 2), ROUND(v_cur_usd * 1.92, 2), 'Scale Volume Discount', 3),
            ('students_unlimited', 'Unlimited Students', NULL, TRUE, ROUND(v_act_inr * 3.20, 2), ROUND(v_cur_inr * 2.75, 2), ROUND(v_act_usd * 3.20, 2), ROUND(v_cur_usd * 2.75, 2), 'Enterprise Unlimited', 4)
        ) AS x(tc, tl, ms, unlim, ai, ci, au, cu, ot, so)
        ON CONFLICT (plan_id, tier_code) DO NOTHING;
    END IF;

    -- Sync plan features matrix if supplied
    IF (p_payload ? 'plan_features') AND jsonb_typeof(p_payload -> 'plan_features') = 'array' THEN
        FOR v_pf IN SELECT * FROM jsonb_array_elements(p_payload -> 'plan_features') LOOP
            IF NULLIF(BTRIM(COALESCE(v_pf ->> 'feature_key', '')), '') IS NOT NULL THEN
                INSERT INTO public.subscription_plan_features (plan_id, feature_key, is_enabled, limit_value)
                VALUES (
                    v_plan_id,
                    v_pf ->> 'feature_key',
                    COALESCE((v_pf ->> 'is_enabled')::boolean, TRUE),
                    NULLIF(v_pf ->> 'limit_value', '')::int
                )
                ON CONFLICT (plan_id, feature_key) DO UPDATE SET
                    is_enabled = EXCLUDED.is_enabled,
                    limit_value = EXCLUDED.limit_value;
            END IF;
        END LOOP;
    END IF;

    -- Record immutable version history snapshot
    IF to_regclass('public.partner_plan_versions') IS NOT NULL THEN
        INSERT INTO public.partner_plan_versions (plan_id, plan_code, version_number, snapshot, change_summary, created_by)
        VALUES (
            v_plan_id, v_code, v_saved.version_number, p_payload,
            COALESCE(NULLIF(BTRIM(p_payload ->> 'change_summary'), ''), 'Updated yearly plan configuration'),
            p_actor_id
        )
        ON CONFLICT (plan_id, version_number) DO UPDATE SET
            snapshot = EXCLUDED.snapshot,
            change_summary = EXCLUDED.change_summary,
            created_by = EXCLUDED.created_by,
            created_at = NOW();
    END IF;

    RETURN jsonb_build_object('success', TRUE, 'plan_id', v_plan_id::text, 'data', row_to_json(v_saved));
END;
$$;

-- Student Tier CRUD SPs
CREATE OR REPLACE FUNCTION public.fn_platform_upsert_student_tier(
    p_payload JSONB,
    p_actor_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_id UUID := NULLIF(BTRIM(COALESCE(p_payload ->> 'tier_id', p_payload ->> 'id', '')), '')::uuid;
    v_plan_id UUID := NULLIF(BTRIM(COALESCE(p_payload ->> 'plan_id', '')), '')::uuid;
    v_plan_code TEXT := LOWER(BTRIM(COALESCE(p_payload ->> 'plan_code', '')));
    v_unlim BOOLEAN := COALESCE((p_payload ->> 'is_unlimited')::boolean, FALSE);
    v_max_stu INT := CASE WHEN v_unlim THEN NULL ELSE NULLIF((p_payload ->> 'max_students')::int, 0) END;
    v_code TEXT := LOWER(BTRIM(COALESCE(p_payload ->> 'tier_code', '')));
    v_label TEXT := BTRIM(COALESCE(p_payload ->> 'tier_label', ''));
    v_act_inr NUMERIC(12,2) := GREATEST(COALESCE((p_payload ->> 'actual_price_inr')::numeric, 0), 0);
    v_cur_inr NUMERIC(12,2) := GREATEST(COALESCE((p_payload ->> 'current_price_inr')::numeric, 0), 0);
    v_act_usd NUMERIC(12,2) := GREATEST(COALESCE((p_payload ->> 'actual_price_usd')::numeric, 0), 0);
    v_cur_usd NUMERIC(12,2) := GREATEST(COALESCE((p_payload ->> 'current_price_usd')::numeric, 0), 0);
    v_saved public.subscription_plan_student_tiers%ROWTYPE;
BEGIN
    IF v_plan_id IS NULL AND v_plan_code <> '' THEN
        SELECT id INTO v_plan_id FROM public.subscription_plans WHERE LOWER(code) = v_plan_code LIMIT 1;
    END IF;
    IF v_plan_id IS NULL THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Valid plan_id or plan_code is required');
    END IF;
    IF NOT v_unlim AND (v_max_stu IS NULL OR v_max_stu <= 0) THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Positive max_students is required unless Unlimited is enabled');
    END IF;
    IF v_cur_inr > v_act_inr AND v_act_inr > 0 THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Current INR price cannot exceed Actual INR price');
    END IF;
    IF v_cur_usd > v_act_usd AND v_act_usd > 0 THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Current USD price cannot exceed Actual USD price');
    END IF;

    IF v_code = '' THEN
        v_code := CASE WHEN v_unlim THEN 'students_unlimited' ELSE 'students_' || v_max_stu::text END;
    END IF;
    IF v_label = '' THEN
        v_label := CASE WHEN v_unlim THEN 'Unlimited Students' ELSE format('Up to %s Students', v_max_stu) END;
    END IF;
    IF v_act_inr = 0 AND v_cur_inr > 0 THEN v_act_inr := v_cur_inr; END IF;
    IF v_act_usd = 0 AND v_cur_usd > 0 THEN v_act_usd := v_cur_usd; END IF;

    IF v_id IS NOT NULL THEN
        UPDATE public.subscription_plan_student_tiers
        SET tier_code = v_code,
            tier_label = v_label,
            max_students = v_max_stu,
            is_unlimited = v_unlim,
            actual_price_inr = v_act_inr,
            current_price_inr = v_cur_inr,
            discount_pct_inr = public.fn_compute_discount_pct(v_act_inr, v_cur_inr),
            actual_price_usd = v_act_usd,
            current_price_usd = v_cur_usd,
            discount_pct_usd = public.fn_compute_discount_pct(v_act_usd, v_cur_usd),
            offer_text = COALESCE(p_payload ->> 'offer_text', offer_text),
            sort_order = COALESCE((p_payload ->> 'sort_order')::int, sort_order),
            is_active = COALESCE((p_payload ->> 'is_active')::boolean, is_active),
            updated_at = NOW()
        WHERE id = v_id AND plan_id = v_plan_id
        RETURNING * INTO v_saved;
        IF NOT FOUND THEN
            RETURN jsonb_build_object('success', FALSE, 'error', 'Student tier not found');
        END IF;
    ELSE
        INSERT INTO public.subscription_plan_student_tiers (
            plan_id, tier_code, tier_label, max_students, is_unlimited,
            actual_price_inr, current_price_inr, discount_pct_inr,
            actual_price_usd, current_price_usd, discount_pct_usd,
            offer_text, sort_order, is_active
        ) VALUES (
            v_plan_id, v_code, v_label, v_max_stu, v_unlim,
            v_act_inr, v_cur_inr, public.fn_compute_discount_pct(v_act_inr, v_cur_inr),
            v_act_usd, v_cur_usd, public.fn_compute_discount_pct(v_act_usd, v_cur_usd),
            COALESCE(p_payload ->> 'offer_text', ''),
            COALESCE((p_payload ->> 'sort_order')::int, CASE WHEN v_unlim THEN 99 ELSE 10 END),
            COALESCE((p_payload ->> 'is_active')::boolean, TRUE)
        )
        ON CONFLICT (plan_id, tier_code) DO UPDATE SET
            tier_label = EXCLUDED.tier_label,
            max_students = EXCLUDED.max_students,
            is_unlimited = EXCLUDED.is_unlimited,
            actual_price_inr = EXCLUDED.actual_price_inr,
            current_price_inr = EXCLUDED.current_price_inr,
            discount_pct_inr = EXCLUDED.discount_pct_inr,
            actual_price_usd = EXCLUDED.actual_price_usd,
            current_price_usd = EXCLUDED.current_price_usd,
            discount_pct_usd = EXCLUDED.discount_pct_usd,
            offer_text = EXCLUDED.offer_text,
            sort_order = EXCLUDED.sort_order,
            is_active = EXCLUDED.is_active,
            updated_at = NOW()
        RETURNING * INTO v_saved;
    END IF;

    RETURN jsonb_build_object('success', TRUE, 'data', row_to_json(v_saved));
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_platform_delete_student_tier(p_tier_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
BEGIN
    DELETE FROM public.subscription_plan_student_tiers WHERE id = p_tier_id;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Student pricing tier not found');
    END IF;
    RETURN jsonb_build_object('success', TRUE, 'deleted_tier_id', p_tier_id::text);
END;
$$;

-- Plan Clone, Delete, Status Toggle, Bulk
CREATE OR REPLACE FUNCTION public.fn_platform_clone_plan(
    p_plan_id UUID,
    p_new_code TEXT,
    p_new_name TEXT,
    p_actor_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_src RECORD;
    v_new_id UUID := gen_random_uuid();
    v_code TEXT := LOWER(TRIM(COALESCE(p_new_code, '')));
    v_profile_id UUID;
BEGIN
    SELECT id INTO v_profile_id FROM public.profiles WHERE id = p_actor_id OR user_id = p_actor_id::text LIMIT 1;
    SELECT * INTO v_src FROM public.subscription_plans WHERE id = p_plan_id;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Source plan not found');
    END IF;
    IF v_code = '' THEN
        v_code := LOWER(v_src.code || '_copy_' || SUBSTRING(REPLACE(v_new_id::text, '-', '') FROM 1 FOR 4));
    END IF;
    IF EXISTS (SELECT 1 FROM public.subscription_plans WHERE LOWER(code) = v_code) THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Plan code already exists');
    END IF;

    INSERT INTO public.subscription_plans (
        id, name, code, plan_type, program_code, plan_tier, billing_model, description,
        actual_price_inr, current_price_inr, price_per_year, actual_price_usd, current_price_usd,
        discount_percent, usd_discount_percent, offer_text, tax_rate_pct, default_revenue_share_pct,
        trial_days, grace_period_days, max_institutes, max_students, is_unlimited_students,
        max_teachers, max_users, max_storage_mb, supports_dedicated_zone, exclusive_zone_eligible,
        support_level, training_entitlement, product_access, benefits, features, limits_json,
        version_number, is_recommended, is_active, sort_order, created_by
    ) VALUES (
        v_new_id, COALESCE(NULLIF(TRIM(p_new_name), ''), v_src.name || ' Copy'), v_code,
        v_src.plan_type, v_src.program_code, v_src.plan_tier, 'yearly', v_src.description,
        v_src.actual_price_inr, v_src.current_price_inr, v_src.current_price_inr,
        v_src.actual_price_usd, v_src.current_price_usd,
        v_src.discount_percent, v_src.usd_discount_percent, v_src.offer_text,
        v_src.tax_rate_pct, v_src.default_revenue_share_pct,
        v_src.trial_days, v_src.grace_period_days, v_src.max_institutes, v_src.max_students, v_src.is_unlimited_students,
        v_src.max_teachers, v_src.max_users, v_src.max_storage_mb, v_src.supports_dedicated_zone, v_src.exclusive_zone_eligible,
        v_src.support_level, v_src.training_entitlement, v_src.product_access, v_src.benefits, v_src.features, v_src.limits_json,
        1, FALSE, TRUE, v_src.sort_order + 5, v_profile_id
    );

    INSERT INTO public.subscription_plan_student_tiers (
        plan_id, tier_code, tier_label, max_students, is_unlimited,
        actual_price_inr, current_price_inr, discount_pct_inr,
        actual_price_usd, current_price_usd, discount_pct_usd,
        offer_text, sort_order, is_active
    )
    SELECT
        v_new_id, tier_code, tier_label, max_students, is_unlimited,
        actual_price_inr, current_price_inr, discount_pct_inr,
        actual_price_usd, current_price_usd, discount_pct_usd,
        offer_text, sort_order, is_active
    FROM public.subscription_plan_student_tiers
    WHERE plan_id = p_plan_id;

    INSERT INTO public.subscription_plan_features (plan_id, feature_key, is_enabled, limit_value)
    SELECT v_new_id, feature_key, is_enabled, limit_value
    FROM public.subscription_plan_features
    WHERE plan_id = p_plan_id;

    RETURN jsonb_build_object('success', TRUE, 'plan_id', v_new_id::text, 'code', v_code);
END;
$$;

DROP FUNCTION IF EXISTS public.fn_platform_delete_plan(uuid);
CREATE OR REPLACE FUNCTION public.fn_platform_delete_plan(
    p_plan_id UUID,
    p_force BOOLEAN DEFAULT FALSE
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_plan RECORD;
    v_sub_cnt INT := 0;
    v_app_cnt INT := 0;
BEGIN
    SELECT id, code, name INTO v_plan FROM public.subscription_plans WHERE id = p_plan_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Plan not found');
    END IF;

    SELECT COUNT(*)::int INTO v_sub_cnt
    FROM public.institute_subscriptions
    WHERE (plan_id = p_plan_id OR LOWER(plan_code) = LOWER(v_plan.code))
      AND LOWER(status) IN ('active', 'trial', 'grace_period');

    SELECT COUNT(*)::int INTO v_app_cnt
    FROM public.partner_applications
    WHERE deleted_at IS NULL AND (plan_id = p_plan_id OR LOWER(plan_code) = LOWER(v_plan.code));

    IF (v_sub_cnt > 0 OR v_app_cnt > 0) AND NOT COALESCE(p_force, FALSE) THEN
        RETURN jsonb_build_object(
            'success', FALSE,
            'status_code', 409,
            'error', format('Plan "%s" is referenced by %s active subscription(s) and %s application(s). Deactivate or use Force Delete.', v_plan.code, v_sub_cnt, v_app_cnt)
        );
    END IF;

    UPDATE public.partner_applications SET plan_id = NULL WHERE plan_id = p_plan_id;
    UPDATE public.subscription_invoices SET plan_id = NULL WHERE plan_id = p_plan_id;
    DELETE FROM public.institute_subscriptions WHERE plan_id = p_plan_id AND COALESCE(p_force, FALSE);
    DELETE FROM public.partner_plan_versions WHERE plan_id = p_plan_id;
    DELETE FROM public.subscription_plans WHERE id = p_plan_id;

    RETURN jsonb_build_object('success', TRUE, 'plan_id', p_plan_id::text, 'plan_code', v_plan.code);
END;
$$;

-- Partner Admin Plan SPs now delegate directly to consolidated tables/functions
CREATE OR REPLACE FUNCTION public.fn_partner_admin_list_plans()
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
    SELECT public.fn_platform_list_plans(TRUE);
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_admin_upsert_plan(
    p_payload JSONB,
    p_actor_id UUID
)
RETURNS JSONB
LANGUAGE sql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
    SELECT public.fn_platform_upsert_plan_v2(p_payload, p_actor_id);
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_admin_delete_plan(
    p_plan_id UUID,
    p_force BOOLEAN DEFAULT FALSE,
    p_actor_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE sql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
    SELECT public.fn_platform_delete_plan(p_plan_id, p_force);
$$;

CREATE OR REPLACE FUNCTION public.fn_platform_bulk_action_plans(
    p_plan_ids UUID[],
    p_action TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_pid UUID;
    v_res JSONB;
    v_results JSONB := '[]'::jsonb;
BEGIN
    FOREACH v_pid IN ARRAY COALESCE(p_plan_ids, ARRAY[]::UUID[]) LOOP
        IF p_action IN ('activate', 'deactivate') THEN
            v_res := COALESCE(public.fn_platform_toggle_plan_status(v_pid, (p_action = 'activate')), '{}'::jsonb);
        ELSE
            v_res := COALESCE(public.fn_platform_delete_plan(v_pid, FALSE), '{}'::jsonb);
        END IF;
        v_results := v_results || jsonb_build_array(jsonb_build_object('plan_id', v_pid::text) || v_res);
    END LOOP;
    RETURN jsonb_build_object('results', v_results);
END;
$$;

-- ---------------------------------------------------------------------------
-- 9. Coupon CRUD Stored Procedures
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_platform_list_coupons(
    p_search TEXT DEFAULT NULL,
    p_region TEXT DEFAULT NULL,
    p_active_only BOOLEAN DEFAULT FALSE
)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
    SELECT COALESCE(jsonb_agg(row_to_json(q)), '[]'::jsonb)
    FROM (
        SELECT
            id::text AS id,
            code,
            title,
            description,
            discount_type,
            discount_value::float8 AS discount_value,
            discount_value_usd::float8 AS discount_value_usd,
            max_discount_inr::float8 AS max_discount_inr,
            max_discount_usd::float8 AS max_discount_usd,
            min_order_amount_inr::float8 AS min_order_amount_inr,
            min_order_amount_usd::float8 AS min_order_amount_usd,
            applicable_region,
            applicable_plan_codes,
            applicable_student_tiers,
            max_redemptions,
            per_applicant_limit,
            redeemed_count,
            valid_from,
            valid_until,
            is_active,
            created_at,
            updated_at
        FROM public.subscription_coupons
        WHERE (NOT COALESCE(p_active_only, FALSE) OR is_active = TRUE)
          AND (NULLIF(LOWER(BTRIM(COALESCE(p_region, ''))), '') IS NULL OR LOWER(BTRIM(p_region)) = 'all' OR applicable_region IN ('all', LOWER(BTRIM(p_region))))
          AND (NULLIF(BTRIM(COALESCE(p_search, '')), '') IS NULL OR code ILIKE '%' || BTRIM(p_search) || '%' OR title ILIKE '%' || BTRIM(p_search) || '%')
        ORDER BY is_active DESC, created_at DESC
    ) q;
$$;

CREATE OR REPLACE FUNCTION public.fn_platform_upsert_coupon(
    p_payload JSONB,
    p_actor_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_id UUID := NULLIF(BTRIM(COALESCE(p_payload ->> 'coupon_id', p_payload ->> 'id', '')), '')::uuid;
    v_code TEXT := UPPER(REGEXP_REPLACE(BTRIM(COALESCE(p_payload ->> 'code', '')), '\s+', '', 'g'));
    v_title TEXT := BTRIM(COALESCE(p_payload ->> 'title', ''));
    v_type TEXT := CASE WHEN LOWER(COALESCE(p_payload ->> 'discount_type', 'percent')) = 'fixed' THEN 'fixed' ELSE 'percent' END;
    v_val NUMERIC(12,2) := GREATEST(COALESCE((p_payload ->> 'discount_value')::numeric, 0), 0);
    v_val_usd NUMERIC(12,2) := GREATEST(COALESCE((p_payload ->> 'discount_value_usd')::numeric, CASE WHEN v_type = 'percent' THEN v_val ELSE ROUND(v_val / 80.0, 2) END, 0), 0);
    v_region TEXT := LOWER(COALESCE(NULLIF(BTRIM(p_payload ->> 'applicable_region'), ''), 'all'));
    v_valid_from TIMESTAMPTZ := COALESCE(NULLIF(BTRIM(p_payload ->> 'valid_from'), '')::timestamptz, NOW());
    v_valid_until TIMESTAMPTZ := NULLIF(BTRIM(COALESCE(p_payload ->> 'valid_until', '')), '')::timestamptz;
    v_saved public.subscription_coupons%ROWTYPE;
BEGIN
    IF v_code = '' OR v_title = '' THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Coupon code and title are required');
    END IF;
    IF v_type = 'percent' AND (v_val <= 0 OR v_val > 95) THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Percentage discount must be between 1 and 95');
    END IF;
    IF v_type = 'fixed' AND v_val <= 0 THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Fixed discount value must be positive');
    END IF;
    IF v_region NOT IN ('all', 'india', 'international') THEN
        v_region := 'all';
    END IF;

    IF v_id IS NOT NULL THEN
        UPDATE public.subscription_coupons
        SET code = v_code,
            title = v_title,
            description = COALESCE(p_payload ->> 'description', description),
            discount_type = v_type,
            discount_value = v_val,
            discount_value_usd = v_val_usd,
            max_discount_inr = NULLIF((p_payload ->> 'max_discount_inr')::numeric, 0),
            max_discount_usd = NULLIF((p_payload ->> 'max_discount_usd')::numeric, 0),
            min_order_amount_inr = COALESCE((p_payload ->> 'min_order_amount_inr')::numeric, 0),
            min_order_amount_usd = COALESCE((p_payload ->> 'min_order_amount_usd')::numeric, 0),
            applicable_region = v_region,
            applicable_plan_codes = COALESCE(p_payload -> 'applicable_plan_codes', '[]'::jsonb),
            applicable_student_tiers = COALESCE(p_payload -> 'applicable_student_tiers', '[]'::jsonb),
            max_redemptions = NULLIF((p_payload ->> 'max_redemptions')::int, 0),
            per_applicant_limit = GREATEST(COALESCE((p_payload ->> 'per_applicant_limit')::int, 1), 1),
            valid_from = v_valid_from,
            valid_until = v_valid_until,
            is_active = COALESCE((p_payload ->> 'is_active')::boolean, is_active),
            updated_by = p_actor_id,
            updated_at = NOW()
        WHERE id = v_id
        RETURNING * INTO v_saved;
        IF NOT FOUND THEN
            RETURN jsonb_build_object('success', FALSE, 'error', 'Coupon not found');
        END IF;
    ELSE
        IF EXISTS (SELECT 1 FROM public.subscription_coupons WHERE UPPER(code) = v_code) THEN
            RETURN jsonb_build_object('success', FALSE, 'error', format('Coupon code %s already exists', v_code));
        END IF;
        INSERT INTO public.subscription_coupons (
            code, title, description, discount_type, discount_value, discount_value_usd,
            max_discount_inr, max_discount_usd, min_order_amount_inr, min_order_amount_usd,
            applicable_region, applicable_plan_codes, applicable_student_tiers,
            max_redemptions, per_applicant_limit, valid_from, valid_until, is_active,
            created_by, updated_by
        ) VALUES (
            v_code, v_title, COALESCE(p_payload ->> 'description', ''),
            v_type, v_val, v_val_usd,
            NULLIF((p_payload ->> 'max_discount_inr')::numeric, 0),
            NULLIF((p_payload ->> 'max_discount_usd')::numeric, 0),
            COALESCE((p_payload ->> 'min_order_amount_inr')::numeric, 0),
            COALESCE((p_payload ->> 'min_order_amount_usd')::numeric, 0),
            v_region,
            COALESCE(p_payload -> 'applicable_plan_codes', '[]'::jsonb),
            COALESCE(p_payload -> 'applicable_student_tiers', '[]'::jsonb),
            NULLIF((p_payload ->> 'max_redemptions')::int, 0),
            GREATEST(COALESCE((p_payload ->> 'per_applicant_limit')::int, 1), 1),
            v_valid_from, v_valid_until,
            COALESCE((p_payload ->> 'is_active')::boolean, TRUE),
            p_actor_id, p_actor_id
        )
        RETURNING * INTO v_saved;
    END IF;

    RETURN jsonb_build_object('success', TRUE, 'data', row_to_json(v_saved));
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_platform_toggle_coupon_status(
    p_coupon_id UUID,
    p_is_active BOOLEAN
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
BEGIN
    UPDATE public.subscription_coupons
    SET is_active = COALESCE(p_is_active, TRUE), updated_at = NOW()
    WHERE id = p_coupon_id;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Coupon not found');
    END IF;
    RETURN jsonb_build_object('success', TRUE, 'id', p_coupon_id::text, 'is_active', COALESCE(p_is_active, TRUE));
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_platform_delete_coupon(p_coupon_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
BEGIN
    DELETE FROM public.subscription_coupons WHERE id = p_coupon_id;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Coupon not found');
    END IF;
    RETURN jsonb_build_object('success', TRUE, 'deleted_coupon_id', p_coupon_id::text);
END;
$$;

-- ---------------------------------------------------------------------------
-- 10. Public Discount-Only Catalog SPs (Zero Raw Prices on Public Pages!)
-- ---------------------------------------------------------------------------
DROP FUNCTION IF EXISTS public.fn_partner_list_public_plans();

CREATE OR REPLACE FUNCTION public.fn_partner_list_public_plans(
    p_region TEXT DEFAULT 'all'
)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
    SELECT COALESCE(jsonb_agg(row_to_json(q)), '[]'::jsonb)
    FROM (
        SELECT
            sp.id::text AS id,
            sp.code,
            sp.name,
            COALESCE(sp.description, '') AS description,
            COALESCE(sp.program_code, 'edushamiit') AS program_code,
            COALESCE(sp.plan_tier, 'standard') AS plan_tier,
            'yearly' AS billing_cycle,
            TRUE AS yearly_only,
            COALESCE(sp.default_revenue_share_pct, 15.0)::float8 AS revenue_share_pct,
            sp.max_institutes,
            sp.max_students,
            COALESCE(sp.is_unlimited_students, FALSE) AS is_unlimited_students,
            COALESCE(sp.supports_dedicated_zone, TRUE) AS supports_dedicated_zone,
            COALESCE(sp.exclusive_zone_eligible, FALSE) AS exclusive_zone_eligible,
            COALESCE(sp.support_level, 'Priority Support') AS support_level,
            COALESCE(sp.training_entitlement, 'Partner Academy') AS training_entitlement,
            COALESCE(sp.product_access, '["edushamiit_erp"]'::jsonb) AS product_access,
            COALESCE(sp.benefits, sp.features, '[]'::jsonb) AS benefits,
            COALESCE(sp.features, sp.benefits, '[]'::jsonb) AS features,
            COALESCE(sp.limits_json, '{}'::jsonb) AS limits_json,
            COALESCE(sp.version_number, 1) AS version_number,
            COALESCE(sp.is_recommended, FALSE) AS is_recommended,
            COALESCE(sp.offer_text, '') AS offer_text,
            -- Public discount-only fields (no monetary price amounts exposed on public catalog)
            public.fn_compute_discount_pct(sp.actual_price_inr, COALESCE(NULLIF(sp.current_price_inr, 0), sp.price_per_year))::float8 AS india_discount_pct,
            public.fn_compute_discount_pct(sp.actual_price_usd, sp.current_price_usd)::float8 AS international_discount_pct,
            CASE
                WHEN LOWER(COALESCE(p_region, 'india')) = 'international'
                    THEN public.fn_compute_discount_pct(sp.actual_price_usd, sp.current_price_usd)::float8
                ELSE public.fn_compute_discount_pct(sp.actual_price_inr, COALESCE(NULLIF(sp.current_price_inr, 0), sp.price_per_year))::float8
            END AS discount_percent,
            COALESCE((
                SELECT jsonb_agg(jsonb_build_object(
                    'tier_code', t.tier_code,
                    'tier_label', t.tier_label,
                    'max_students', t.max_students,
                    'is_unlimited', t.is_unlimited,
                    'india_discount_pct', public.fn_compute_discount_pct(t.actual_price_inr, t.current_price_inr)::float8,
                    'international_discount_pct', public.fn_compute_discount_pct(t.actual_price_usd, t.current_price_usd)::float8,
                    'discount_pct', CASE
                        WHEN LOWER(COALESCE(p_region, 'india')) = 'international'
                            THEN public.fn_compute_discount_pct(t.actual_price_usd, t.current_price_usd)::float8
                        ELSE public.fn_compute_discount_pct(t.actual_price_inr, t.current_price_inr)::float8
                    END,
                    'offer_text', COALESCE(t.offer_text, '')
                ) ORDER BY t.sort_order ASC, COALESCE(t.max_students, 999999999) ASC)
                FROM public.subscription_plan_student_tiers t
                WHERE t.plan_id = sp.id AND t.is_active = TRUE
            ), '[]'::jsonb) AS student_tiers
        FROM public.subscription_plans sp
        WHERE sp.is_active = TRUE
          AND COALESCE(sp.plan_type, 'erp') IN ('partner', 'erp')
        ORDER BY COALESCE(sp.sort_order, 10) ASC, COALESCE(sp.current_price_inr, sp.price_per_year, 0) ASC
    ) q;
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_get_public_overview_bundle(
    p_region TEXT DEFAULT 'india'
)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
    SELECT jsonb_build_object(
        'stats', jsonb_build_object(
            'partners', (SELECT COUNT(*) FROM public.master_partners WHERE deleted_at IS NULL AND status IN ('active', 'trial')),
            'institutes', (SELECT COALESCE(SUM(institutes_count_reported), 0) FROM public.master_partners WHERE deleted_at IS NULL)
        ),
        'plans', public.fn_partner_list_public_plans(p_region)
    );
$$;

-- ---------------------------------------------------------------------------
-- 11. Server-Side Partner Onboarding Pricing & Coupon Validation SPs
-- ---------------------------------------------------------------------------
DROP FUNCTION IF EXISTS public.fn_partner_get_pricing_context(TEXT, UUID);

CREATE OR REPLACE FUNCTION public.fn_partner_get_onboarding_plans(
    p_region_market TEXT DEFAULT 'india'
)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
    SELECT COALESCE(jsonb_agg(row_to_json(q)), '[]'::jsonb)
    FROM (
        SELECT
            sp.id::text AS id,
            sp.code,
            sp.name,
            COALESCE(sp.description, '') AS description,
            COALESCE(sp.plan_tier, 'standard') AS plan_tier,
            'yearly' AS billing_cycle,
            COALESCE(sp.tax_rate_pct, 18.0)::float8 AS tax_rate_pct,
            COALESCE(sp.default_revenue_share_pct, 15.0)::float8 AS revenue_share_pct,
            sp.max_institutes,
            sp.max_students,
            COALESCE(sp.supports_dedicated_zone, TRUE) AS supports_dedicated_zone,
            COALESCE(sp.exclusive_zone_eligible, FALSE) AS exclusive_zone_eligible,
            COALESCE(sp.support_level, 'Priority Support') AS support_level,
            COALESCE(sp.training_entitlement, 'Partner Academy') AS training_entitlement,
            COALESCE(sp.benefits, sp.features, '[]'::jsonb) AS benefits,
            COALESCE(sp.version_number, 1) AS version_number,
            COALESCE(sp.is_recommended, FALSE) AS is_recommended,
            COALESCE(sp.offer_text, '') AS offer_text,
            COALESCE(sp.actual_price_inr, 0)::float8 AS actual_price_inr,
            COALESCE(sp.current_price_inr, sp.price_per_year, 0)::float8 AS current_price_inr,
            COALESCE(sp.actual_price_usd, 0)::float8 AS actual_price_usd,
            COALESCE(sp.current_price_usd, 0)::float8 AS current_price_usd,
            public.fn_compute_discount_pct(sp.actual_price_inr, COALESCE(NULLIF(sp.current_price_inr, 0), sp.price_per_year))::float8 AS india_discount_pct,
            public.fn_compute_discount_pct(sp.actual_price_usd, sp.current_price_usd)::float8 AS international_discount_pct,
            COALESCE((
                SELECT jsonb_agg(jsonb_build_object(
                    'id', t.id::text,
                    'tier_code', t.tier_code,
                    'tier_label', t.tier_label,
                    'max_students', t.max_students,
                    'is_unlimited', t.is_unlimited,
                    'actual_price_inr', t.actual_price_inr::float8,
                    'current_price_inr', t.current_price_inr::float8,
                    'discount_pct_inr', public.fn_compute_discount_pct(t.actual_price_inr, t.current_price_inr)::float8,
                    'actual_price_usd', t.actual_price_usd::float8,
                    'current_price_usd', t.current_price_usd::float8,
                    'discount_pct_usd', public.fn_compute_discount_pct(t.actual_price_usd, t.current_price_usd)::float8,
                    'offer_text', COALESCE(t.offer_text, '')
                ) ORDER BY t.sort_order ASC, COALESCE(t.max_students, 999999999) ASC)
                FROM public.subscription_plan_student_tiers t
                WHERE t.plan_id = sp.id AND t.is_active = TRUE
            ), '[]'::jsonb) AS student_tiers
        FROM public.subscription_plans sp
        WHERE sp.is_active = TRUE
          AND COALESCE(sp.plan_type, 'erp') IN ('partner', 'erp')
        ORDER BY COALESCE(sp.sort_order, 10) ASC, COALESCE(sp.current_price_inr, sp.price_per_year, 0) ASC
    ) q;
$$;

CREATE OR REPLACE FUNCTION public.fn_validate_and_calculate_partner_pricing(
    p_plan_code TEXT,
    p_student_tier_code TEXT DEFAULT NULL,
    p_region_market TEXT DEFAULT 'india',
    p_zone_id UUID DEFAULT NULL,
    p_wants_dedicated_zone BOOLEAN DEFAULT FALSE,
    p_zone_type TEXT DEFAULT 'domestic',
    p_coupon_code TEXT DEFAULT NULL,
    p_applicant_email TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_plan public.subscription_plans%ROWTYPE;
    v_tier public.subscription_plan_student_tiers%ROWTYPE;
    v_has_tier BOOLEAN := FALSE;
    v_region TEXT := CASE WHEN LOWER(COALESCE(p_region_market, 'india')) = 'international' OR LOWER(COALESCE(p_zone_type, '')) = 'international' THEN 'international' ELSE 'india' END;
    v_currency TEXT;
    v_actual NUMERIC(12,2) := 0;
    v_current NUMERIC(12,2) := 0;
    v_plan_disc NUMERIC(12,2) := 0;
    v_plan_disc_pct NUMERIC(5,2) := 0;
    v_surcharge NUMERIC(12,2) := 0;
    v_gst_rate NUMERIC(5,2) := 18.0;
    v_prereq JSONB := '{}'::jsonb;
    v_coupon public.subscription_coupons%ROWTYPE;
    v_clean_coupon TEXT := UPPER(BTRIM(COALESCE(p_coupon_code, '')));
    v_coupon_valid BOOLEAN := FALSE;
    v_coupon_msg TEXT := '';
    v_coupon_disc NUMERIC(12,2) := 0;
    v_used_by_email INT := 0;
    v_subtotal_before_coupon NUMERIC(12,2) := 0;
    v_subtotal_after_coupon NUMERIC(12,2) := 0;
    v_tax NUMERIC(12,2) := 0;
    v_total NUMERIC(12,2) := 0;
    v_cap NUMERIC(12,2);
    v_min_ord NUMERIC(12,2);
BEGIN
    SELECT * INTO v_plan
    FROM public.subscription_plans
    WHERE LOWER(code) = LOWER(BTRIM(COALESCE(p_plan_code, '')))
      AND is_active = TRUE
    LIMIT 1;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', format('Active partner plan "%s" not found', COALESCE(p_plan_code, '')));
    END IF;

    IF NULLIF(BTRIM(COALESCE(p_student_tier_code, '')), '') IS NOT NULL THEN
        SELECT * INTO v_tier
        FROM public.subscription_plan_student_tiers
        WHERE plan_id = v_plan.id AND LOWER(tier_code) = LOWER(BTRIM(p_student_tier_code)) AND is_active = TRUE
        LIMIT 1;
        v_has_tier := FOUND;
    END IF;

    IF NOT v_has_tier THEN
        SELECT * INTO v_tier
        FROM public.subscription_plan_student_tiers
        WHERE plan_id = v_plan.id AND is_active = TRUE
        ORDER BY sort_order ASC, COALESCE(max_students, 999999999) ASC
        LIMIT 1;
        v_has_tier := FOUND;
    END IF;

    v_currency := CASE WHEN v_region = 'international' THEN 'USD' ELSE 'INR' END;

    IF v_has_tier THEN
        IF v_region = 'international' THEN
            v_actual := COALESCE(v_tier.actual_price_usd, v_tier.current_price_usd, 0);
            v_current := COALESCE(v_tier.current_price_usd, v_actual, 0);
        ELSE
            v_actual := COALESCE(v_tier.actual_price_inr, v_tier.current_price_inr, 0);
            v_current := COALESCE(v_tier.current_price_inr, v_actual, 0);
        END IF;
    ELSE
        IF v_region = 'international' THEN
            v_actual := COALESCE(v_plan.actual_price_usd, v_plan.current_price_usd, 0);
            v_current := COALESCE(v_plan.current_price_usd, v_actual, 0);
        ELSE
            v_actual := COALESCE(v_plan.actual_price_inr, v_plan.current_price_inr, v_plan.price_per_year, 0);
            v_current := COALESCE(v_plan.current_price_inr, v_plan.price_per_year, v_actual, 0);
        END IF;
    END IF;

    IF v_actual < v_current THEN v_actual := v_current; END IF;
    v_plan_disc := ROUND(GREATEST(v_actual - v_current, 0), 2);
    v_plan_disc_pct := public.fn_compute_discount_pct(v_actual, v_current);

    IF COALESCE(p_wants_dedicated_zone, FALSE) THEN
        IF p_zone_id IS NOT NULL THEN
            SELECT COALESCE(zone_surcharge, 0)::numeric(12,2) INTO v_surcharge
            FROM public.partner_zones WHERE id = p_zone_id LIMIT 1;
        END IF;
        IF COALESCE(v_surcharge, 0) = 0 AND v_region = 'international' THEN
            v_surcharge := 300.00;
        END IF;
        IF v_region = 'international' AND COALESCE(v_surcharge, 0) > 1000 THEN
            -- Convert domestic INR surcharge cleanly when international currency is selected
            v_surcharge := ROUND(v_surcharge / 80.0, 2);
        END IF;
    END IF;

    SELECT config_value INTO v_prereq FROM public.partner_onboarding_configs WHERE config_key = 'activation_prerequisites' LIMIT 1;
    v_gst_rate := CASE WHEN v_region = 'international' THEN 0.00 ELSE COALESCE(v_plan.tax_rate_pct, (v_prereq ->> 'gst_rate_pct')::numeric, 18.0) END;

    v_subtotal_before_coupon := ROUND(v_current + COALESCE(v_surcharge, 0), 2);

    IF v_clean_coupon <> '' THEN
        SELECT * INTO v_coupon FROM public.subscription_coupons WHERE UPPER(code) = v_clean_coupon LIMIT 1;
        IF NOT FOUND THEN
            v_coupon_msg := format('Coupon "%s" was not found.', v_clean_coupon);
        ELSIF NOT v_coupon.is_active THEN
            v_coupon_msg := 'This coupon is currently inactive.';
        ELSIF v_coupon.valid_from > NOW() THEN
            v_coupon_msg := 'This coupon is not yet active.';
        ELSIF v_coupon.valid_until IS NOT NULL AND v_coupon.valid_until < NOW() THEN
            v_coupon_msg := 'This coupon has expired.';
        ELSIF v_coupon.max_redemptions IS NOT NULL AND v_coupon.redeemed_count >= v_coupon.max_redemptions THEN
            v_coupon_msg := 'Maximum redemption limit reached for this coupon.';
        ELSIF v_coupon.applicable_region <> 'all' AND v_coupon.applicable_region <> v_region THEN
            v_coupon_msg := format('Coupon %s is valid only for %s plans.', v_coupon.code, INITCAP(v_coupon.applicable_region));
        ELSIF jsonb_array_length(COALESCE(v_coupon.applicable_plan_codes, '[]'::jsonb)) > 0
          AND NOT EXISTS (SELECT 1 FROM jsonb_array_elements_text(v_coupon.applicable_plan_codes) x WHERE LOWER(x) = LOWER(v_plan.code)) THEN
            v_coupon_msg := format('Coupon %s is not valid for %s.', v_coupon.code, v_plan.name);
        ELSIF v_has_tier AND jsonb_array_length(COALESCE(v_coupon.applicable_student_tiers, '[]'::jsonb)) > 0
          AND NOT EXISTS (SELECT 1 FROM jsonb_array_elements_text(v_coupon.applicable_student_tiers) x WHERE LOWER(x) = LOWER(v_tier.tier_code)) THEN
            v_coupon_msg := format('Coupon %s is not eligible for the %s tier.', v_coupon.code, v_tier.tier_label);
        ELSE
            v_min_ord := CASE WHEN v_region = 'international' THEN v_coupon.min_order_amount_usd ELSE v_coupon.min_order_amount_inr END;
            IF v_subtotal_before_coupon < COALESCE(v_min_ord, 0) THEN
                v_coupon_msg := format('Minimum subtotal of %s %s required for %s.', v_currency, v_min_ord, v_coupon.code);
            ELSE
                IF NULLIF(LOWER(BTRIM(COALESCE(p_applicant_email, ''))), '') IS NOT NULL THEN
                    SELECT COUNT(*)::int INTO v_used_by_email
                    FROM public.subscription_coupon_redemptions
                    WHERE coupon_id = v_coupon.id AND LOWER(applicant_email) = LOWER(BTRIM(p_applicant_email));
                END IF;
                IF v_used_by_email >= COALESCE(v_coupon.per_applicant_limit, 1) THEN
                    v_coupon_msg := 'You have already redeemed this coupon.';
                ELSE
                    v_coupon_valid := TRUE;
                    IF v_coupon.discount_type = 'percent' THEN
                        v_coupon_disc := ROUND(v_subtotal_before_coupon * (v_coupon.discount_value / 100.0), 2);
                        v_cap := CASE WHEN v_region = 'international' THEN v_coupon.max_discount_usd ELSE v_coupon.max_discount_inr END;
                        IF v_cap IS NOT NULL AND v_cap > 0 THEN
                            v_coupon_disc := LEAST(v_coupon_disc, v_cap);
                        END IF;
                    ELSE
                        v_coupon_disc := CASE WHEN v_region = 'international' THEN COALESCE(v_coupon.discount_value_usd, 0) ELSE COALESCE(v_coupon.discount_value, 0) END;
                    END IF;
                    v_coupon_disc := LEAST(ROUND(GREATEST(v_coupon_disc, 0), 2), v_subtotal_before_coupon);
                    v_coupon_msg := format('Coupon %s applied!', v_coupon.code);
                END IF;
            END IF;
        END IF;
    END IF;

    v_subtotal_after_coupon := ROUND(GREATEST(v_subtotal_before_coupon - v_coupon_disc, 0), 2);
    v_tax := ROUND(v_subtotal_after_coupon * v_gst_rate / 100.0, 2);
    v_total := ROUND(v_subtotal_after_coupon + v_tax, 2);

    RETURN jsonb_build_object(
        'success', TRUE,
        'plan_id', v_plan.id::text,
        'plan_code', v_plan.code,
        'plan_name', v_plan.name,
        'plan_version', COALESCE(v_plan.version_number, 1),
        'billing_cycle', 'yearly',
        'region_market', v_region,
        'currency', v_currency,
        'student_tier_code', CASE WHEN v_has_tier THEN v_tier.tier_code ELSE 'students_' || COALESCE(v_plan.max_students, 5000)::text END,
        'student_tier_label', CASE WHEN v_has_tier THEN v_tier.tier_label ELSE format('Up to %s Students', COALESCE(v_plan.max_students, 5000)) END,
        'max_students_selected', CASE WHEN v_has_tier THEN v_tier.max_students ELSE v_plan.max_students END,
        'is_unlimited_students', CASE WHEN v_has_tier THEN v_tier.is_unlimited ELSE COALESCE(v_plan.is_unlimited_students, FALSE) END,
        'actual_amount', v_actual::float8,
        'base_amount', v_current::float8,
        'plan_discount_amount', v_plan_disc::float8,
        'plan_discount_pct', v_plan_disc_pct::float8,
        'zone_surcharge', COALESCE(v_surcharge, 0)::float8,
        'coupon_id', CASE WHEN v_coupon_valid THEN v_coupon.id::text ELSE NULL END,
        'coupon_code', CASE WHEN v_coupon_valid THEN v_coupon.code ELSE '' END,
        'coupon_valid', v_coupon_valid,
        'coupon_message', v_coupon_msg,
        'coupon_discount_amount', v_coupon_disc::float8,
        'discount_amount', v_coupon_disc::float8,
        'subtotal_after_coupon', v_subtotal_after_coupon::float8,
        'tax_rate_pct', v_gst_rate::float8,
        'tax_amount', v_tax::float8,
        'total_payable', v_total::float8,
        'benefits', COALESCE(v_plan.benefits, v_plan.features, '[]'::jsonb)
    );
END;
$$;

-- Update fn_partner_plan_select to persist student tier, region, currency, actual/discount & coupon
DROP FUNCTION IF EXISTS public.fn_partner_plan_select(UUID, JSONB, TEXT, TEXT, BOOLEAN);

CREATE OR REPLACE FUNCTION public.fn_partner_plan_select(
    p_app_id UUID,
    p_pricing JSONB,
    p_target_status TEXT,
    p_reason TEXT,
    p_draft_save BOOLEAN DEFAULT FALSE
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_curr public.partner_applications%ROWTYPE;
    v_target_step INTEGER := CASE WHEN COALESCE(p_draft_save, FALSE) THEN 3 ELSE 4 END;
    v_coupon_id UUID := NULLIF(BTRIM(COALESCE(p_pricing ->> 'coupon_id', '')), '')::uuid;
BEGIN
    SELECT * INTO v_curr FROM public.partner_applications WHERE id = p_app_id AND deleted_at IS NULL FOR UPDATE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Partner application not found');
    END IF;
    IF NOT COALESCE(v_curr.email_verified, FALSE) THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Email OTP verification must be completed first.');
    END IF;

    UPDATE public.partner_applications
    SET plan_id = NULLIF(p_pricing ->> 'plan_id', '')::uuid,
        plan_code = COALESCE(p_pricing ->> 'plan_code', ''),
        plan_version = COALESCE((p_pricing ->> 'plan_version')::int, 1),
        student_tier_code = COALESCE(NULLIF(p_pricing ->> 'student_tier_code', ''), student_tier_code),
        student_tier_label = COALESCE(NULLIF(p_pricing ->> 'student_tier_label', ''), student_tier_label),
        max_students_selected = (p_pricing ->> 'max_students_selected')::int,
        region_market = COALESCE(NULLIF(p_pricing ->> 'region_market', ''), region_market),
        currency = COALESCE(NULLIF(p_pricing ->> 'currency', ''), currency),
        actual_amount = COALESCE((p_pricing ->> 'actual_amount')::numeric, 0),
        base_amount = COALESCE((p_pricing ->> 'base_amount')::numeric, 0),
        plan_discount_amount = COALESCE((p_pricing ->> 'plan_discount_amount')::numeric, 0),
        zone_surcharge = COALESCE((p_pricing ->> 'zone_surcharge')::numeric, 0),
        coupon_id = v_coupon_id,
        coupon_code = COALESCE(p_pricing ->> 'coupon_code', ''),
        coupon_discount_amount = COALESCE((p_pricing ->> 'coupon_discount_amount')::numeric, (p_pricing ->> 'discount_amount')::numeric, 0),
        discount_amount = COALESCE((p_pricing ->> 'discount_amount')::numeric, 0),
        tax_amount = COALESCE((p_pricing ->> 'tax_amount')::numeric, 0),
        total_payable = COALESCE((p_pricing ->> 'total_payable')::numeric, 0),
        pricing_snapshot = p_pricing,
        current_step = GREATEST(COALESCE(current_step, 1), v_target_step),
        updated_at = NOW()
    WHERE id = p_app_id;

    IF NOT COALESCE(p_draft_save, FALSE)
       AND v_curr.status IN ('ZONE_SELECTION_PENDING', 'PLAN_SELECTION_PENDING') THEN
        PERFORM public.fn_partner_transition_app_status(
            p_app_id, p_target_status, NULL,
            COALESCE(NULLIF(v_curr.email, ''), 'applicant'), 'applicant',
            p_reason, TRUE, '{}'::jsonb, '{}'::jsonb
        );
    END IF;

    RETURN jsonb_build_object('success', TRUE);
END;
$$;

-- Update payment initiate & finalize to track coupon & currency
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
        transaction_ref, application_id, plan_code, student_tier_code, region_market, currency,
        actual_amount, base_amount, zone_surcharge, tax_amount, discount_amount,
        coupon_code, coupon_discount_amount, total_amount, payment_method, gateway_name, gateway_provider,
        gateway_order_id, gateway_session_id, gateway_virtual_account_id, virtual_account_json,
        upi_qr_data, idempotency_key, status
    ) VALUES (
        p_payload ->> 'transaction_ref',
        p_app_id,
        COALESCE(p_payload ->> 'plan_code', v_curr.plan_code, ''),
        COALESCE(p_payload ->> 'student_tier_code', v_curr.student_tier_code, 'students_2000'),
        COALESCE(p_payload ->> 'region_market', v_curr.region_market, 'india'),
        COALESCE(p_payload ->> 'currency', v_curr.currency, 'INR'),
        COALESCE((p_payload ->> 'actual_amount')::numeric, v_curr.actual_amount, 0),
        COALESCE((p_payload ->> 'base_amount')::numeric, 0),
        COALESCE((p_payload ->> 'zone_surcharge')::numeric, 0),
        COALESCE((p_payload ->> 'tax_amount')::numeric, 0),
        COALESCE((p_payload ->> 'discount_amount')::numeric, 0),
        COALESCE(p_payload ->> 'coupon_code', v_curr.coupon_code, ''),
        COALESCE((p_payload ->> 'coupon_discount_amount')::numeric, v_curr.coupon_discount_amount, 0),
        COALESCE((p_payload ->> 'total_amount')::numeric, 0),
        COALESCE(p_payload ->> 'payment_method', 'upi'),
        COALESCE(p_payload ->> 'gateway_name', 'upi_direct'),
        COALESCE(p_payload ->> 'gateway_provider', 'UPI_DIRECT'),
        p_payload ->> 'gateway_order_id',
        NULLIF(p_payload ->> 'gateway_session_id', ''),
        NULLIF(p_payload ->> 'gateway_virtual_account_id', ''),
        COALESCE(p_payload -> 'virtual_account_json', '{}'::jsonb),
        p_payload ->> 'upi_qr_data',
        p_payload ->> 'idempotency_key',
        'pending'
    )
    RETURNING id::text AS id, transaction_ref, currency, total_amount::float8 AS total_amount,
              payment_method, gateway_name, gateway_provider, gateway_order_id,
              gateway_session_id, gateway_virtual_account_id, virtual_account_json,
              upi_qr_data, status, created_at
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
            'currency', v_pay.currency,
            'total_amount', v_pay.total_amount,
            'payment_method', v_pay.payment_method,
            'gateway_name', v_pay.gateway_name,
            'gateway_provider', v_pay.gateway_provider,
            'gateway_order_id', v_pay.gateway_order_id,
            'gateway_session_id', v_pay.gateway_session_id,
            'gateway_virtual_account_id', v_pay.gateway_virtual_account_id,
            'virtual_account_json', v_pay.virtual_account_json,
            'upi_qr_data', v_pay.upi_qr_data,
            'status', v_pay.status,
            'created_at', v_pay.created_at
        )
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_payment_finalize(
    p_payment_id UUID,
    p_gateway_payment_id TEXT,
    p_sig_verified BOOLEAN,
    p_actor_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_pay public.partner_payments%ROWTYPE;
    v_app_rec public.partner_applications%ROWTYPE;
    v_app JSONB;
    v_act JSONB;
    v_inv_id UUID;
    v_partner_id UUID;
BEGIN
    SELECT * INTO v_pay FROM public.partner_payments WHERE id = p_payment_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Payment record not found');
    END IF;

    IF v_pay.status = 'successful' AND v_pay.partner_id IS NOT NULL THEN
        SELECT public.fn_activate_partner_from_application(v_pay.application_id, p_actor_id) INTO v_act;
        RETURN jsonb_build_object('success', TRUE, 'payment_status', 'successful', 'activation', v_act, 'idempotent', TRUE);
    END IF;

    UPDATE public.partner_payments
    SET status = 'successful',
        gateway_payment_id = COALESCE(NULLIF(p_gateway_payment_id, ''), gateway_payment_id),
        gateway_signature_verified = COALESCE(p_sig_verified, FALSE),
        paid_at = COALESCE(paid_at, NOW()),
        reconciled_at = NOW(),
        reconciled_by = p_actor_id,
        updated_at = NOW()
    WHERE id = p_payment_id;

    UPDATE public.partner_applications
    SET status = CASE WHEN status = 'ACTIVE' THEN status ELSE 'PARTNER_ACTIVATION_PENDING' END,
        submitted_at = COALESCE(submitted_at, NOW()),
        updated_at = NOW()
    WHERE id = v_pay.application_id
    RETURNING * INTO v_app_rec;

    SELECT public.fn_activate_partner_from_application(v_pay.application_id, p_actor_id) INTO v_act;
    IF NOT COALESCE((v_act ->> 'success')::boolean, FALSE) THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', COALESCE(v_act ->> 'error', 'Activation failed'));
    END IF;

    v_partner_id := (v_act ->> 'partner_id')::uuid;

    -- Record coupon redemption idempotently if coupon applied
    IF v_app_rec.coupon_id IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM public.subscription_coupon_redemptions WHERE payment_id = p_payment_id
    ) THEN
        INSERT INTO public.subscription_coupon_redemptions (
            coupon_id, coupon_code, application_id, payment_id, partner_id,
            applicant_email, region_market, currency, discount_applied
        ) VALUES (
            v_app_rec.coupon_id,
            COALESCE(NULLIF(v_app_rec.coupon_code, ''), v_pay.coupon_code),
            v_pay.application_id, p_payment_id, v_partner_id,
            COALESCE(v_app_rec.email, ''),
            COALESCE(v_pay.region_market, v_app_rec.region_market, 'india'),
            COALESCE(v_pay.currency, v_app_rec.currency, 'INR'),
            COALESCE(v_pay.coupon_discount_amount, v_app_rec.coupon_discount_amount, 0)
        );
        UPDATE public.subscription_coupons
        SET redeemed_count = redeemed_count + 1, updated_at = NOW()
        WHERE id = v_app_rec.coupon_id;
    END IF;

    INSERT INTO public.partner_invoices (
        invoice_number, partner_id, amount, tax_amount, total_amount, currency, status, paid_at, payment_reference, line_items
    ) VALUES (
        'INV-' || v_pay.transaction_ref,
        v_partner_id,
        GREATEST(0, v_pay.base_amount + COALESCE(v_pay.zone_surcharge, 0) - COALESCE(v_pay.coupon_discount_amount, 0)),
        v_pay.tax_amount,
        v_pay.total_amount,
        COALESCE(v_pay.currency, 'INR'),
        'paid',
        NOW(),
        COALESCE(NULLIF(p_gateway_payment_id, ''), v_pay.transaction_ref),
        jsonb_build_array(jsonb_build_object(
            'plan_code', v_pay.plan_code,
            'student_tier_code', v_pay.student_tier_code,
            'coupon_code', v_pay.coupon_code,
            'total_amount', v_pay.total_amount::float8,
            'currency', COALESCE(v_pay.currency, 'INR')
        ))
    )
    ON CONFLICT (invoice_number) DO NOTHING
    RETURNING id INTO v_inv_id;

    IF v_inv_id IS NOT NULL THEN
        UPDATE public.partner_payments SET invoice_id = v_inv_id, partner_id = v_partner_id WHERE id = p_payment_id;
    ELSE
        UPDATE public.partner_payments SET partner_id = v_partner_id WHERE id = p_payment_id AND partner_id IS NULL;
    END IF;

    SELECT to_jsonb(a) || jsonb_build_object('id', a.id::text, 'id_str', a.id::text)
    INTO v_app FROM public.partner_applications a WHERE a.id = v_pay.application_id;

    RETURN jsonb_build_object('success', TRUE, 'payment_status', 'successful', 'activation', v_act, 'application', v_app);
END;
$$;

-- ---------------------------------------------------------------------------
-- 12. Update All Downstream SPs (Zero partner_plans / partner_subscriptions / price_per_month)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_partner_get_plan_defaults(p_plan_code TEXT DEFAULT NULL)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
    SELECT CASE WHEN NULLIF(BTRIM(COALESCE(p_plan_code, '')), '') IS NULL THEN
        COALESCE((
            SELECT jsonb_agg(jsonb_build_object(
                'id', sp.id::text,
                'code', sp.code,
                'name', sp.name,
                'description', COALESCE(sp.description, ''),
                'actual_price_inr', COALESCE(sp.actual_price_inr, 0)::float8,
                'current_price_inr', COALESCE(sp.current_price_inr, sp.price_per_year, 0)::float8,
                'actual_price_usd', COALESCE(sp.actual_price_usd, 0)::float8,
                'current_price_usd', COALESCE(sp.current_price_usd, 0)::float8,
                'discount_percent', public.fn_compute_discount_pct(sp.actual_price_inr, COALESCE(NULLIF(sp.current_price_inr, 0), sp.price_per_year))::float8,
                'default_revenue_share_pct', COALESCE(sp.default_revenue_share_pct, 15.0)::float8,
                'max_institutes', sp.max_institutes,
                'max_students', sp.max_students,
                'features', COALESCE(sp.features, '[]'::jsonb),
                'is_active', sp.is_active
            ) ORDER BY COALESCE(sp.sort_order, 10) ASC)
            FROM public.subscription_plans sp
            WHERE COALESCE(sp.plan_type, 'erp') <> 'legacy_institute'
        ), '[]'::jsonb)
    ELSE
        COALESCE((
            SELECT jsonb_build_object(
                'id', sp.id::text,
                'code', sp.code,
                'name', sp.name,
                'actual_price_inr', COALESCE(sp.actual_price_inr, 0)::float8,
                'current_price_inr', COALESCE(sp.current_price_inr, sp.price_per_year, 0)::float8,
                'default_revenue_share_pct', COALESCE(sp.default_revenue_share_pct, 15.0)::float8,
                'max_institutes', sp.max_institutes,
                'max_students', sp.max_students
            )
            FROM public.subscription_plans sp
            WHERE LOWER(sp.code) IN (
                LOWER(BTRIM(p_plan_code)),
                CASE LOWER(BTRIM(p_plan_code))
                    WHEN 'starter_partner' THEN 'edushamiit_starter'
                    WHEN 'growth_partner' THEN 'edushamiit_premium'
                    WHEN 'enterprise_partner' THEN 'edushamiit_advance'
                    WHEN 'advance_partner' THEN 'edushamiit_advance'
                    ELSE ''
                END
            )
            ORDER BY (LOWER(sp.code) = LOWER(BTRIM(p_plan_code))) DESC
            LIMIT 1
        ), '{}'::jsonb)
    END;
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_list_billing_summary()
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
    SELECT jsonb_build_object(
        'plans', public.fn_partner_get_plan_defaults(NULL),
        'subscriptions', COALESCE((
            SELECT jsonb_agg(jsonb_build_object(
                'id', s.id::text,
                'partner_id', s.institute_id::text,
                'partner_name', COALESCE(p.company_name, inst.name),
                'partner_code', COALESCE(p.partner_code, inst.institute_code),
                'plan_code', s.plan_code,
                'billing_cycle', s.billing_cycle,
                'status', s.status,
                'unit_price', COALESCE(s.unit_price, 0)::float8,
                'revenue_share_pct', COALESCE(p.revenue_share_pct, 15.0)::float8,
                'current_period_end', s.current_period_end,
                'auto_renew', s.auto_renew
            ) ORDER BY s.created_at DESC)
            FROM public.institute_subscriptions s
            JOIN public.master_partners p ON p.id = s.institute_id AND p.deleted_at IS NULL
            LEFT JOIN public.institutes inst ON inst.id = s.institute_id
        ), '[]'::jsonb),
        'invoices', COALESCE((
            SELECT jsonb_agg(jsonb_build_object(
                'id', i.id::text,
                'invoice_number', i.invoice_number,
                'partner_id', i.partner_id::text,
                'partner_name', p.company_name,
                'amount', i.amount::float8,
                'tax_amount', i.tax_amount::float8,
                'total_amount', i.total_amount::float8,
                'currency', i.currency,
                'status', i.status,
                'due_date', i.due_date,
                'paid_at', i.paid_at,
                'created_at', i.created_at
            ) ORDER BY i.created_at DESC)
            FROM public.partner_invoices i
            JOIN public.master_partners p ON p.id = i.partner_id
        ), '[]'::jsonb)
    );
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_admin_list_payments(p_status TEXT DEFAULT NULL)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
    SELECT COALESCE(jsonb_agg(row_to_json(q)), '[]'::jsonb)
    FROM (
        SELECT p.id::text AS id, p.transaction_ref, p.application_id::text AS application_id, a.application_code,
               COALESCE(NULLIF(a.legal_business_name, ''), NULLIF(a.full_name, ''), 'Applicant') AS applicant_name,
               p.partner_id::text AS partner_id, p.plan_code,
               p.student_tier_code, p.region_market, p.currency,
               p.actual_amount::float8 AS actual_amount,
               p.base_amount::float8 AS base_amount, p.zone_surcharge::float8 AS zone_surcharge,
               p.tax_amount::float8 AS tax_amount, p.discount_amount::float8 AS discount_amount,
               p.coupon_code, p.coupon_discount_amount::float8 AS coupon_discount_amount,
               p.total_amount::float8 AS total_amount,
               p.payment_method, p.gateway_name, p.gateway_order_id, p.gateway_payment_id,
               p.gateway_signature_verified, p.status, p.refund_amount::float8 AS refund_amount,
               p.paid_at, p.created_at
        FROM public.partner_payments p
        JOIN public.partner_applications a ON a.id = p.application_id
        WHERE (NULLIF(LOWER(BTRIM(COALESCE(p_status, ''))), '') IS NULL OR LOWER(BTRIM(p_status)) = 'all' OR p.status = LOWER(BTRIM(p_status)))
        ORDER BY p.created_at DESC
        LIMIT 250
    ) q;
$$;

-- Update fn_platform_change_institute_subscription to Yearly/Trial/Custom & single plan table
CREATE OR REPLACE FUNCTION public.fn_platform_change_institute_subscription(
    p_institute_id UUID,
    p_action TEXT,
    p_plan_code TEXT DEFAULT NULL,
    p_billing_cycle TEXT DEFAULT NULL,
    p_reason TEXT DEFAULT NULL,
    p_actor_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
AS $$
DECLARE
    v_sub RECORD;
    v_plan RECORD;
    v_prev_plan TEXT;
    v_prev_status TEXT;
    v_new_status TEXT;
    v_cycle TEXT;
    v_new_end TIMESTAMPTZ;
    v_grace_end TIMESTAMPTZ := NULL;
BEGIN
    SELECT * INTO v_sub FROM public.institute_subscriptions WHERE institute_id = p_institute_id;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Subscription record not found for partner/institute');
    END IF;

    v_prev_plan := v_sub.plan_code;
    v_prev_status := v_sub.status;
    v_cycle := CASE WHEN LOWER(COALESCE(p_billing_cycle, v_sub.billing_cycle, 'yearly')) = 'trial' THEN 'trial' ELSE 'yearly' END;

    IF p_plan_code IS NOT NULL THEN
        SELECT * INTO v_plan FROM public.subscription_plans WHERE LOWER(code) = LOWER(p_plan_code) LIMIT 1;
        IF NOT FOUND THEN
            RETURN jsonb_build_object('success', FALSE, 'error', 'Target subscription plan not found');
        END IF;
    ELSE
        SELECT * INTO v_plan FROM public.subscription_plans WHERE id = v_sub.plan_id LIMIT 1;
    END IF;

    IF LOWER(p_action) IN ('activate', 'renew', 'upgrade', 'downgrade') THEN
        v_new_status := 'active';
        v_new_end := CASE
            WHEN v_cycle = 'trial' THEN NOW() + make_interval(days => COALESCE(v_plan.trial_days, 14))
            ELSE GREATEST(COALESCE(v_sub.current_period_end, NOW()), NOW()) + INTERVAL '365 days'
        END;
        IF LOWER(p_action) IN ('upgrade', 'downgrade') AND v_cycle <> 'trial' THEN
            v_new_end := NOW() + INTERVAL '365 days';
        END IF;
    ELSIF LOWER(p_action) = 'grace_period' THEN
        v_new_status := 'grace_period';
        v_new_end := v_sub.current_period_end;
        v_grace_end := NOW() + make_interval(days => COALESCE(v_sub.grace_period_days, 7));
    ELSIF LOWER(p_action) = 'cancel' THEN
        v_new_status := 'cancelled';
        v_new_end := v_sub.current_period_end;
    ELSIF LOWER(p_action) = 'expire' THEN
        v_new_status := 'expired';
        v_new_end := NOW();
    ELSE
        RETURN jsonb_build_object('success', FALSE, 'error', 'Unsupported subscription action');
    END IF;

    UPDATE public.institute_subscriptions
    SET plan_id = COALESCE(v_plan.id, plan_id),
        plan_code = COALESCE(v_plan.code, plan_code),
        billing_cycle = v_cycle,
        status = v_new_status,
        current_period_end = v_new_end,
        grace_period_ends_at = v_grace_end,
        cancelled_at = CASE WHEN v_new_status = 'cancelled' THEN NOW() ELSE cancelled_at END,
        cancel_reason = CASE WHEN v_new_status = 'cancelled' THEN p_reason ELSE cancel_reason END,
        unit_price = COALESCE(v_plan.current_price_inr, v_plan.price_per_year, unit_price),
        updated_by = p_actor_id,
        updated_at = NOW()
    WHERE institute_id = p_institute_id;

    UPDATE public.institutes
    SET subscription_status = v_new_status,
        subscription_tier = COALESCE(v_plan.code, subscription_tier),
        subscription_end_date = v_new_end,
        max_students = COALESCE(v_plan.max_students, max_students),
        updated_at = NOW()
    WHERE id = p_institute_id;

    UPDATE public.master_partners
    SET status = v_new_status,
        plan_code = COALESCE(v_plan.code, plan_code),
        billing_cycle = CASE WHEN v_cycle = 'trial' THEN 'trial' ELSE 'annual' END,
        monthly_base_fee = COALESCE(v_plan.current_price_inr, v_plan.price_per_year, monthly_base_fee),
        updated_at = NOW()
    WHERE id = p_institute_id;

    UPDATE public.institute_storage_usage
    SET quota_mb = COALESCE(v_plan.max_storage_mb, quota_mb)
    WHERE institute_id = p_institute_id;

    INSERT INTO public.subscription_events (
        institute_id, subscription_id, event_type, previous_plan, new_plan, previous_status, new_status, actor_id, reason
    )
    VALUES (
        p_institute_id, v_sub.id, LOWER(p_action), v_prev_plan, COALESCE(v_plan.code, v_prev_plan), v_prev_status, v_new_status, p_actor_id, p_reason
    );

    RETURN jsonb_build_object('success', TRUE, 'status', v_new_status, 'plan_code', COALESCE(v_plan.code, v_prev_plan), 'period_end', v_new_end);
END;
$$;

-- Update fn_platform_create_invoice to default yearly
CREATE OR REPLACE FUNCTION public.fn_platform_create_invoice(
    p_institute_id UUID,
    p_plan_id UUID,
    p_billing_cycle TEXT,
    p_subtotal NUMERIC,
    p_tax_amount NUMERIC,
    p_discount_amount NUMERIC,
    p_notes TEXT,
    p_actor_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql
AS $$
DECLARE
    v_id UUID := gen_random_uuid();
    v_num TEXT := 'INV-' || TO_CHAR(NOW(), 'YYYYMM') || '-' || UPPER(SUBSTRING(REPLACE(v_id::text, '-', '') FROM 1 FOR 6));
    v_sub_id UUID;
    v_cycle TEXT := CASE WHEN LOWER(COALESCE(p_billing_cycle, 'yearly')) = 'trial' THEN 'trial' ELSE 'yearly' END;
    v_total NUMERIC := GREATEST(COALESCE(p_subtotal, 0) + COALESCE(p_tax_amount, 0) - COALESCE(p_discount_amount, 0), 0);
BEGIN
    SELECT id INTO v_sub_id FROM public.institute_subscriptions WHERE institute_id = p_institute_id LIMIT 1;

    INSERT INTO public.subscription_invoices (
        id, invoice_number, institute_id, subscription_id, plan_id, billing_cycle,
        subtotal, tax_amount, discount_amount, total_amount, status, notes, created_by,
        billing_period_start, billing_period_end
    )
    VALUES (
        v_id, v_num, p_institute_id, v_sub_id, p_plan_id, v_cycle,
        COALESCE(p_subtotal, 0), COALESCE(p_tax_amount, 0), COALESCE(p_discount_amount, 0),
        v_total, 'issued', p_notes, p_actor_id, NOW(), NOW() + INTERVAL '365 days'
    );

    RETURN jsonb_build_object('success', TRUE, 'invoice_id', v_id, 'invoice_number', v_num, 'total_amount', v_total);
END;
$$;

-- Update fn_platform_register_institute_and_invite to remove partner_subscriptions & price_per_month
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
    v_yearly_fee NUMERIC(12,2);
    v_region TEXT;
    v_profile_id UUID;
    v_eff_cycle TEXT := CASE WHEN LOWER(COALESCE(p_billing_cycle, 'yearly')) = 'trial' THEN 'trial' ELSE 'yearly' END;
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

    SELECT * INTO v_plan FROM public.subscription_plans WHERE LOWER(code) = LOWER(COALESCE(p_plan_code, 'edushamiit_premium')) LIMIT 1;
    IF NOT FOUND THEN
        SELECT * INTO v_plan FROM public.subscription_plans WHERE COALESCE(plan_type, 'erp') IN ('partner', 'erp') AND is_active = TRUE ORDER BY sort_order LIMIT 1;
    END IF;

    IF v_eff_cycle = 'trial' THEN
        v_status := 'trial';
        v_partner_status := 'trial';
        v_trial_end := NOW() + make_interval(days => GREATEST(COALESCE(v_plan.trial_days, 14), 1));
        v_period_end := v_trial_end;
    ELSE
        v_status := 'active';
        v_partner_status := 'active';
        v_period_end := NOW() + INTERVAL '365 days';
    END IF;

    v_institutes_quota := GREATEST(COALESCE(NULLIF((p_academic_config->>'max_institutes_quota'), '')::int, v_plan.max_institutes, 25), 1);
    v_students_quota := GREATEST(COALESCE(NULLIF((p_academic_config->>'max_students_quota'), '')::int, v_plan.max_students, 5000), 100);
    v_rev_share := COALESCE(NULLIF((p_academic_config->>'revenue_share_pct'), '')::numeric, v_plan.default_revenue_share_pct, 15.0);
    v_yearly_fee := COALESCE(NULLIF(v_plan.current_price_inr, 0), v_plan.price_per_year, 49990.0);
    v_region := COALESCE(NULLIF(TRIM(p_board), ''), 'IN-NORTH');

    INSERT INTO public.master_partners (
        id, partner_code, company_name, legal_name, owner_name, owner_email, owner_phone,
        primary_domain, archived_primary_domain, status, plan_code, billing_cycle,
        max_institutes_quota, max_students_quota, revenue_share_pct, monthly_base_fee,
        region, country, gst_number, branding_json, api_key_prefix
    ) VALUES (
        v_institute_id, v_clean_code, TRIM(p_name),
        COALESCE(NULLIF(TRIM(p_academic_config->>'legal_name'), ''), TRIM(p_name)),
        TRIM(p_admin_name), v_clean_owner_email, COALESCE(p_admin_phone, p_phone, ''),
        COALESCE(v_clean_domain, ''), v_clean_domain, v_partner_status,
        COALESCE(v_plan.code, 'edushamiit_premium'),
        CASE WHEN v_eff_cycle = 'trial' THEN 'trial' ELSE 'annual' END,
        v_institutes_quota, v_students_quota, v_rev_share, v_yearly_fee, v_region,
        COALESCE(NULLIF(TRIM(p_academic_config->>'country'), ''), 'India'),
        COALESCE(TRIM(p_academic_config->>'gst_number'), ''),
        COALESCE(p_branding, '{}'::jsonb),
        'shmp_' || LOWER(SUBSTRING(REPLACE(v_institute_id::text, '-', '') FROM 1 FOR 8))
    )
    ON CONFLICT (id) DO NOTHING;

    UPDATE public.institutes
    SET address = p_address, phone = p_phone, board = v_region,
        institute_email = COALESCE(NULLIF(TRIM(p_institute_email), ''), v_clean_owner_email),
        custom_domain = v_clean_domain, archived_custom_domain = v_clean_domain,
        branding = COALESCE(p_branding, '{}'::jsonb),
        academic_config = COALESCE(p_academic_config, '{}'::jsonb),
        created_by = v_profile_id, activated_at = NOW()
    WHERE id = v_institute_id;

    INSERT INTO public.institute_subscriptions (
        institute_id, plan_id, plan_code, billing_cycle, status,
        trial_starts_at, trial_ends_at, current_period_start, current_period_end,
        grace_period_days, unit_price, max_students_quota, created_by
    )
    VALUES (
        v_institute_id, v_plan.id, COALESCE(v_plan.code, 'edushamiit_premium'),
        v_eff_cycle, v_status,
        CASE WHEN v_status = 'trial' THEN NOW() ELSE NULL END, v_trial_end,
        NOW(), v_period_end, COALESCE(v_plan.grace_period_days, 7),
        v_yearly_fee, v_students_quota, p_actor_id
    )
    ON CONFLICT (institute_id) DO UPDATE SET plan_code = EXCLUDED.plan_code, status = EXCLUDED.status
    RETURNING id INTO v_sub_id;

    IF v_clean_domain IS NOT NULL THEN
        v_domain_res := public.fn_platform_domain_upsert(
            v_institute_id, v_clean_domain, 'partner', TRUE, TRUE, TRUE, COALESCE(v_profile_id, p_actor_id), NULL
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
                v_institute_id, v_ov->>'feature_key', (v_ov->>'is_enabled')::boolean,
                NULLIF(v_ov->>'limit_override', '')::int,
                COALESCE(v_ov->>'reason', 'Initial partner onboarding configuration'), p_actor_id
            )
            ON CONFLICT (institute_id, feature_key) DO UPDATE SET is_enabled = EXCLUDED.is_enabled, limit_override = EXCLUDED.limit_override;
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
    VALUES (v_institute_id, v_sub_id, 'created', COALESCE(v_plan.code, 'edushamiit_premium'), v_status, p_actor_id, 'Partner onboarded via SHAMIIT Master Control Plane');

    RETURN jsonb_build_object(
        'success', TRUE, 'institute_id', v_institute_id, 'partner_id', v_institute_id,
        'institute_code', v_clean_code, 'invitation_id', v_inv_id, 'custom_domain', v_clean_domain
    );
END;
$$;

-- Update fn_platform_update_institute_status (no partner_subscriptions update)
CREATE OR REPLACE FUNCTION public.fn_platform_update_institute_status(
    p_institute_id UUID,
    p_action TEXT,
    p_reason TEXT,
    p_actor_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql
AS $$
DECLARE
    v_action TEXT := LOWER(TRIM(COALESCE(p_action, '')));
    v_reason TEXT := NULLIF(TRIM(COALESCE(p_reason, '')), '');
    v_prev_status TEXT;
    v_new_status TEXT;
    v_deleted_at TIMESTAMPTZ;
    v_has_inst BOOLEAN := FALSE;
    v_profile_id UUID;
    v_platform_actor_id UUID;
    v_sub_res JSONB;
BEGIN
    SELECT id INTO v_profile_id FROM public.profiles WHERE id = p_actor_id OR user_id = p_actor_id::text LIMIT 1;
    SELECT id INTO v_platform_actor_id FROM public.platform_users
    WHERE id = p_actor_id
       OR (to_regclass('public.master_users') IS NOT NULL AND LOWER(email) = (SELECT LOWER(email) FROM public.master_users WHERE id = p_actor_id LIMIT 1))
    LIMIT 1;

    IF v_action IN ('archive', 'archived', 'terminate', 'soft_delete') THEN
        v_sub_res := public.fn_platform_soft_delete_institute(p_institute_id, v_platform_actor_id);
        IF COALESCE((v_sub_res->>'success')::boolean, FALSE) IS FALSE THEN RETURN v_sub_res; END IF;
        IF v_reason IS NOT NULL THEN
            UPDATE public.master_partners SET suspension_reason = v_reason, updated_at = NOW() WHERE id = p_institute_id;
        END IF;
        RETURN jsonb_build_object('success', TRUE, 'id', p_institute_id, 'new_status', 'archived', 'archived', TRUE,
            'archived_domain', v_sub_res->>'archived_domain', 'released_domains', COALESCE(v_sub_res->'released_domains', '[]'::jsonb));
    END IF;

    IF v_action = 'restore' THEN
        v_sub_res := public.fn_platform_restore_institute(p_institute_id, v_platform_actor_id);
        IF COALESCE((v_sub_res->>'success')::boolean, FALSE) IS FALSE THEN RETURN v_sub_res; END IF;
        RETURN jsonb_build_object('success', TRUE, 'id', p_institute_id, 'new_status', COALESCE(v_sub_res->>'status', 'active'),
            'restored_domain', v_sub_res->>'restored_domain', 'domain_conflict_skipped', COALESCE((v_sub_res->>'domain_conflict_skipped')::boolean, FALSE));
    END IF;

    SELECT COALESCE(mp.status, s.subscription_status, 'active'), COALESCE(s.deleted_at, mp.deleted_at), (s.id IS NOT NULL)
    INTO v_prev_status, v_deleted_at, v_has_inst
    FROM public.institutes s FULL OUTER JOIN public.master_partners mp ON mp.id = s.id
    WHERE COALESCE(s.id, mp.id) = p_institute_id;
    IF NOT FOUND THEN RETURN jsonb_build_object('success', FALSE, 'error', 'Partner not found'); END IF;

    IF v_action IN ('activate', 'reactivate', 'active') THEN v_new_status := 'active';
    ELSIF v_action = 'trial' THEN v_new_status := 'trial';
    ELSIF v_action IN ('grace_period', 'grace') THEN v_new_status := 'grace_period';
    ELSIF v_action IN ('suspend', 'suspended') THEN
        IF v_reason IS NULL THEN RETURN jsonb_build_object('success', FALSE, 'error', 'Suspension reason is mandatory'); END IF;
        v_new_status := 'suspended';
    ELSIF v_action IN ('inactive', 'deactivate') THEN v_new_status := 'inactive';
    ELSIF v_action = 'expired' THEN v_new_status := 'expired';
    ELSE RETURN jsonb_build_object('success', FALSE, 'error', 'Invalid status/action');
    END IF;

    IF v_deleted_at IS NOT NULL OR LOWER(COALESCE(v_prev_status, '')) = 'archived' THEN
        v_sub_res := public.fn_platform_restore_institute(p_institute_id, v_platform_actor_id);
        IF COALESCE((v_sub_res->>'success')::boolean, FALSE) IS FALSE THEN RETURN v_sub_res; END IF;
    END IF;

    IF v_new_status IN ('suspended', 'inactive', 'expired') THEN
        IF v_has_inst THEN
            UPDATE public.institutes
            SET subscription_status = v_new_status,
                suspended_at = CASE WHEN v_new_status = 'suspended' THEN NOW() ELSE suspended_at END,
                suspended_reason = COALESCE(v_reason, suspended_reason),
                suspended_by = CASE WHEN v_new_status = 'suspended' THEN v_platform_actor_id ELSE suspended_by END,
                updated_at = NOW(), updated_by = v_profile_id
            WHERE id = p_institute_id;
        END IF;
        UPDATE public.master_partners SET status = v_new_status, suspension_reason = COALESCE(v_reason, suspension_reason), updated_at = NOW() WHERE id = p_institute_id;
        UPDATE public.central_organizations SET status = v_new_status, updated_at = NOW() WHERE id = p_institute_id OR external_org_id = p_institute_id;
    ELSE
        IF v_has_inst THEN
            UPDATE public.institutes
            SET subscription_status = v_new_status, suspended_at = NULL, suspended_reason = NULL, suspended_by = NULL,
                activated_at = COALESCE(activated_at, NOW()), updated_at = NOW(), updated_by = v_profile_id
            WHERE id = p_institute_id;
        END IF;
        UPDATE public.master_partners SET status = v_new_status, suspension_reason = NULL, updated_at = NOW() WHERE id = p_institute_id;
        UPDATE public.central_organizations SET status = v_new_status, updated_at = NOW() WHERE id = p_institute_id OR external_org_id = p_institute_id;
    END IF;

    UPDATE public.institute_subscriptions SET status = v_new_status, updated_at = NOW(), updated_by = COALESCE(v_platform_actor_id, updated_by)
    WHERE institute_id = p_institute_id;

    IF v_has_inst THEN
        INSERT INTO public.subscription_events (institute_id, event_type, previous_status, new_status, actor_id, reason)
        VALUES (p_institute_id, v_new_status, v_prev_status, v_new_status, v_platform_actor_id, COALESCE(v_reason, 'Status updated via platform control panel'));
    END IF;

    RETURN jsonb_build_object('success', TRUE, 'id', p_institute_id, 'previous_status', v_prev_status, 'new_status', v_new_status);
END;
$$;

-- Update fn_partner_admin_purge_application (remove partner_subscriptions reference)
CREATE OR REPLACE FUNCTION public.fn_partner_admin_purge_application(
    p_app_id UUID,
    p_purge_linked_partner BOOLEAN DEFAULT FALSE,
    p_actor_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_app public.partner_applications%ROWTYPE;
    v_other_apps INT := 0;
    v_hq UUID := '00000000-0000-0000-0000-000000000001'::uuid;
BEGIN
    SELECT * INTO v_app FROM public.partner_applications WHERE id = p_app_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Partner application not found');
    END IF;

    UPDATE public.partner_zones
    SET assigned_application_id = NULL,
        assigned_partner_id = CASE WHEN p_purge_linked_partner AND assigned_partner_id = v_app.partner_id THEN NULL ELSE assigned_partner_id END,
        availability_status = CASE WHEN availability_status IN ('reserved', 'assigned') THEN 'available' ELSE availability_status END,
        updated_at = NOW()
    WHERE assigned_application_id = p_app_id
       OR (p_purge_linked_partner AND v_app.partner_id IS NOT NULL AND assigned_partner_id = v_app.partner_id);

    DELETE FROM public.partner_provisioning_outbox WHERE application_id = p_app_id;
    DELETE FROM public.partner_zone_assignments WHERE application_id = p_app_id;
    DELETE FROM public.partner_licenses WHERE application_id = p_app_id;
    DELETE FROM public.partner_payment_events WHERE payment_id IN (SELECT id FROM public.partner_payments WHERE application_id = p_app_id);
    DELETE FROM public.notifications WHERE reference_id = p_app_id;

    IF p_purge_linked_partner AND v_app.partner_id IS NOT NULL AND v_app.partner_id <> v_hq THEN
        SELECT COUNT(*)::int INTO v_other_apps
        FROM public.partner_applications
        WHERE partner_id = v_app.partner_id AND id <> p_app_id AND deleted_at IS NULL;

        IF v_other_apps = 0 THEN
            DELETE FROM public.partner_applications WHERE id = p_app_id;
            DELETE FROM public.partner_provisioning_outbox WHERE partner_id = v_app.partner_id;
            DELETE FROM public.partner_invitations WHERE partner_id = v_app.partner_id;
            DELETE FROM public.partner_domains WHERE partner_id = v_app.partner_id;
            DELETE FROM public.subscription_payments WHERE institute_id = v_app.partner_id;
            DELETE FROM public.institute_subscriptions WHERE institute_id = v_app.partner_id;
            DELETE FROM public.institute_admin_invitations WHERE institute_id = v_app.partner_id;
            DELETE FROM public.institute_storage_usage WHERE institute_id = v_app.partner_id;
            DELETE FROM public.system_configurations WHERE institute_id = v_app.partner_id;
            DELETE FROM public.agreement_acceptances WHERE institute_id = v_app.partner_id;
            DELETE FROM public.notifications WHERE institute_id = v_app.partner_id;
            DELETE FROM public.master_partners WHERE id = v_app.partner_id;
            DELETE FROM public.institutes WHERE id = v_app.partner_id;
            DELETE FROM public.central_organizations WHERE id = v_app.partner_id;
            RETURN jsonb_build_object('success', TRUE, 'deleted_application_id', p_app_id::text, 'application_code', v_app.application_code, 'purged_partner_id', v_app.partner_id::text);
        END IF;
    END IF;

    DELETE FROM public.partner_applications WHERE id = p_app_id;
    RETURN jsonb_build_object('success', TRUE, 'deleted_application_id', p_app_id::text, 'application_code', v_app.application_code);
END;
$$;

-- Update fn_partner_admin_upsert_application (use subscription_plans only)
CREATE OR REPLACE FUNCTION public.fn_partner_admin_upsert_application(
    p_payload JSONB,
    p_actor_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_id UUID := NULLIF(BTRIM(COALESCE(p_payload ->> 'application_id', p_payload ->> 'id', '')), '')::uuid;
    v_reg_type TEXT := CASE WHEN LOWER(COALESCE(p_payload ->> 'registration_type', 'individual')) = 'business' THEN 'business' ELSE 'individual' END;
    v_funding TEXT := CASE WHEN LOWER(COALESCE(p_payload ->> 'funding_type', 'self_funded')) = 'loan' THEN 'loan' ELSE 'self_funded' END;
    v_status TEXT := UPPER(COALESCE(NULLIF(BTRIM(p_payload ->> 'status'), ''), 'DRAFT'));
    v_kyc_stat TEXT := LOWER(COALESCE(NULLIF(BTRIM(p_payload ->> 'kyc_status'), ''), 'pending'));
    v_plan_code TEXT := BTRIM(COALESCE(p_payload ->> 'plan_code', ''));
    v_plan RECORD;
    v_zone_id UUID := NULLIF(BTRIM(COALESCE(p_payload ->> 'zone_id', '')), '')::uuid;
    v_base NUMERIC(12,2) := COALESCE((p_payload ->> 'base_amount')::numeric, 0);
    v_sur NUMERIC(12,2) := COALESCE((p_payload ->> 'zone_surcharge')::numeric, 0);
    v_tax NUMERIC(12,2) := COALESCE((p_payload ->> 'tax_amount')::numeric, 0);
    v_total NUMERIC(12,2) := COALESCE((p_payload ->> 'total_payable')::numeric, 0);
    v_prev public.partner_applications%ROWTYPE;
    v_code TEXT;
    v_saved public.partner_applications%ROWTYPE;
BEGIN
    IF v_plan_code <> '' THEN
        SELECT id, code, version_number, COALESCE(NULLIF(current_price_inr, 0), price_per_year)::numeric(12,2) AS price, tax_rate_pct
        INTO v_plan
        FROM public.subscription_plans
        WHERE LOWER(code) = LOWER(v_plan_code)
        LIMIT 1;
        IF v_plan.id IS NOT NULL AND v_total = 0 AND v_base = 0 THEN
            v_base := v_plan.price;
            v_tax := ROUND((v_base + v_sur) * COALESCE(v_plan.tax_rate_pct, 18.0) / 100.0, 2);
            v_total := ROUND(v_base + v_sur + v_tax, 2);
        END IF;
    END IF;

    IF v_id IS NOT NULL THEN
        SELECT * INTO v_prev FROM public.partner_applications WHERE id = v_id AND deleted_at IS NULL FOR UPDATE;
        IF NOT FOUND THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Partner application not found');
        END IF;

        UPDATE public.partner_applications
        SET registration_type = v_reg_type,
            full_name = COALESCE(p_payload ->> 'full_name', full_name),
            legal_business_name = COALESCE(p_payload ->> 'legal_business_name', legal_business_name),
            authorized_representative = COALESCE(p_payload ->> 'authorized_representative', authorized_representative),
            email = LOWER(BTRIM(COALESCE(NULLIF(p_payload ->> 'email', ''), email))),
            phone = COALESCE(p_payload ->> 'phone', phone),
            email_verified = COALESCE((p_payload ->> 'email_verified')::boolean, email_verified),
            phone_verified = COALESCE((p_payload ->> 'phone_verified')::boolean, phone_verified),
            address = COALESCE(p_payload ->> 'address', address),
            country = COALESCE(NULLIF(p_payload ->> 'country', ''), country),
            state = COALESCE(p_payload ->> 'state', state),
            district = COALESCE(p_payload ->> 'district', district),
            city = COALESCE(p_payload ->> 'city', city),
            pincode = COALESCE(p_payload ->> 'pincode', pincode),
            funding_type = v_funding,
            wants_dedicated_zone = COALESCE((p_payload ->> 'wants_dedicated_zone')::boolean, wants_dedicated_zone),
            zone_id = COALESCE(v_zone_id, zone_id),
            zone_summary = COALESCE(p_payload ->> 'zone_summary', zone_summary),
            plan_id = COALESCE(v_plan.id, plan_id),
            plan_code = COALESCE(NULLIF(v_plan_code, ''), plan_code),
            base_amount = CASE WHEN p_payload ? 'base_amount' OR v_base > 0 THEN v_base ELSE base_amount END,
            zone_surcharge = CASE WHEN p_payload ? 'zone_surcharge' THEN v_sur ELSE zone_surcharge END,
            tax_amount = CASE WHEN p_payload ? 'tax_amount' OR v_tax > 0 THEN v_tax ELSE tax_amount END,
            total_payable = CASE WHEN p_payload ? 'total_payable' OR v_total > 0 THEN v_total ELSE total_payable END,
            status = v_status,
            kyc_status = v_kyc_stat,
            public_review_comment = COALESCE(p_payload ->> 'public_review_comment', public_review_comment),
            internal_notes = COALESCE(p_payload ->> 'internal_notes', internal_notes),
            updated_at = NOW()
        WHERE id = v_id
        RETURNING * INTO v_saved;
    ELSE
        v_code := UPPER(COALESCE(NULLIF(BTRIM(p_payload ->> 'application_code'), ''), 'ESH-' || to_char(NOW(), 'YYYY') || '-' || substr(replace(gen_random_uuid()::text, '-', ''), 1, 6)));
        INSERT INTO public.partner_applications (
            application_code, registration_type, full_name, legal_business_name, authorized_representative,
            email, phone, email_verified, phone_verified, address, country, state, district, city, pincode,
            funding_type, wants_dedicated_zone, zone_id, zone_summary, plan_id, plan_code, plan_version,
            base_amount, zone_surcharge, tax_amount, total_payable, status, kyc_status,
            public_review_comment, internal_notes, current_step
        ) VALUES (
            v_code, v_reg_type, COALESCE(p_payload ->> 'full_name', ''), COALESCE(p_payload ->> 'legal_business_name', ''),
            COALESCE(p_payload ->> 'authorized_representative', ''), LOWER(BTRIM(COALESCE(p_payload ->> 'email', ''))),
            COALESCE(p_payload ->> 'phone', ''), COALESCE((p_payload ->> 'email_verified')::boolean, FALSE),
            COALESCE((p_payload ->> 'phone_verified')::boolean, FALSE), COALESCE(p_payload ->> 'address', ''),
            COALESCE(NULLIF(p_payload ->> 'country', ''), 'India'), COALESCE(p_payload ->> 'state', ''),
            COALESCE(p_payload ->> 'district', ''), COALESCE(p_payload ->> 'city', ''), COALESCE(p_payload ->> 'pincode', ''),
            v_funding, COALESCE((p_payload ->> 'wants_dedicated_zone')::boolean, TRUE), v_zone_id,
            COALESCE(p_payload ->> 'zone_summary', ''), v_plan.id, v_plan_code, COALESCE(v_plan.version_number, 1),
            v_base, v_sur, v_tax, v_total, v_status, v_kyc_stat,
            COALESCE(p_payload ->> 'public_review_comment', ''), COALESCE(p_payload ->> 'internal_notes', ''), 1
        )
        RETURNING * INTO v_saved;
    END IF;

    RETURN jsonb_build_object('success', TRUE, 'data', jsonb_build_object('id', v_saved.id::text, 'application_code', v_saved.application_code, 'status', v_saved.status));
END;
$$;

-- Update fn_activate_partner_from_application to use single subscription_plans & institute_subscriptions tables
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
            revenue_share_pct, monthly_base_fee, region, country, gst_number, created_by
        ) VALUES (
            v_partner_code, v_company, v_company, v_owner, v_email, v_phone,
            'active', COALESCE(v_plan.code, v_app.plan_code, 'edushamiit_premium'), 'annual',
            COALESCE(v_plan.max_institutes, 25), v_max_students,
            COALESCE(v_plan.default_revenue_share_pct, 20.00), v_unit_price,
            v_region, v_country, COALESCE(NULLIF(v_kyc.gstin, ''), NULLIF(v_app.gstin, ''), ''), v_created_by_master
        )
        RETURNING id INTO v_partner_id;
    END IF;

    UPDATE public.master_partners
    SET owner_phone = COALESCE(NULLIF(owner_phone, ''), v_phone),
        country = COALESCE(NULLIF(country, ''), v_country),
        region = COALESCE(NULLIF(region, ''), v_region),
        max_students_quota = COALESCE(v_max_students, max_students_quota),
        monthly_base_fee = COALESCE(NULLIF(v_unit_price, 0), monthly_base_fee),
        billing_cycle = 'annual',
        status = 'active',
        updated_at = NOW()
    WHERE id = v_partner_id;

    INSERT INTO public.institutes (
        id, name, institute_code, address, phone, board, institute_email,
        subscription_status, subscription_tier, max_students, subscription_end_date,
        branding, academic_config, activated_at
    ) VALUES (
        v_partner_id, v_company, v_partner_code, NULLIF(v_full_address, ''), v_phone, v_region, v_email,
        'active', COALESCE(v_plan.code, v_app.plan_code, 'edushamiit_premium'), v_max_students,
        NOW() + INTERVAL '365 days', '{}'::jsonb,
        jsonb_build_object('partner_application_id', p_app_id, 'funding_type', v_app.funding_type, 'student_tier_code', v_app.student_tier_code,
            'revenue_share_pct', COALESCE(v_plan.default_revenue_share_pct, 20.00), 'max_institutes_quota', COALESCE(v_plan.max_institutes, 25)),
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
            v_license_key,
            v_partner_id,
            p_app_id,
            COALESCE(v_app.plan_code, v_plan.code, 'edushamiit_premium'),
            COALESCE(v_app.plan_version, 1),
            jsonb_build_object(
                'max_institutes', COALESCE(v_plan.max_institutes, 25),
                'max_students', v_max_students,
                'revenue_share_pct', COALESCE(v_plan.default_revenue_share_pct, 20.00),
                'product_access', COALESCE(v_plan.product_access, '[]'::jsonb)
            ),
            'active',
            NOW() + INTERVAL '365 days'
        );
    ELSE
        UPDATE public.partner_licenses
        SET plan_code = COALESCE(v_app.plan_code, v_plan.code, plan_code),
            plan_version = COALESCE(v_app.plan_version, plan_version, 1),
            entitlements = COALESCE(entitlements, '{}'::jsonb) || jsonb_build_object(
                'max_institutes', COALESCE(v_plan.max_institutes, 25),
                'max_students', v_max_students,
                'revenue_share_pct', COALESCE(v_plan.default_revenue_share_pct, 20.00),
                'product_access', COALESCE(v_plan.product_access, '[]'::jsonb)
            ),
            status = 'active'
        WHERE partner_id = v_partner_id;
    END IF;

    v_zone_id := v_app.zone_id;
    IF v_app.wants_dedicated_zone AND v_zone_id IS NULL THEN
        INSERT INTO public.partner_zones (zone_code, zone_name, zone_type, country, state, district, city, pincode, coverage_radius_km, is_exclusive, availability_status, assigned_partner_id, assigned_application_id)
        VALUES (
            'ZN-' || UPPER(SUBSTRING(REPLACE(p_app_id::text, '-', '') FROM 1 FOR 6)),
            COALESCE(NULLIF(v_app.zone_summary, ''), NULLIF(v_city, ''), v_state, v_country, 'Dedicated Zone'),
            COALESCE(NULLIF(v_app.zone_type, ''), 'domestic'), COALESCE(NULLIF(v_app.zone_country, ''), v_country),
            COALESCE(NULLIF(v_app.zone_state, ''), v_state), COALESCE(v_app.district, ''),
            COALESCE(NULLIF(v_app.zone_city, ''), v_city), COALESCE(NULLIF(v_app.zone_pincode, ''), v_pincode),
            COALESCE(v_app.coverage_radius_km, 50), TRUE, 'assigned', v_partner_id, p_app_id
        )
        RETURNING id INTO v_zone_id;
    ELSIF v_zone_id IS NOT NULL THEN
        UPDATE public.partner_zones SET availability_status = 'assigned', assigned_partner_id = v_partner_id, assigned_application_id = p_app_id, updated_at = NOW() WHERE id = v_zone_id;
    END IF;

    IF v_zone_id IS NOT NULL THEN
        IF NOT EXISTS (
            SELECT 1 FROM public.partner_zone_assignments
            WHERE zone_id = v_zone_id AND partner_id = v_partner_id
        ) THEN
            INSERT INTO public.partner_zone_assignments (zone_id, partner_id, application_id, is_exclusive, status, assigned_by)
            VALUES (v_zone_id, v_partner_id, p_app_id, TRUE, 'active', p_actor_id);
        END IF;
    END IF;

    SELECT * INTO v_pay_rec FROM public.partner_payments WHERE application_id = p_app_id AND status = 'successful' ORDER BY COALESCE(paid_at, created_at) DESC LIMIT 1;
    IF FOUND THEN
        INSERT INTO public.subscription_payments (
            institute_id, gateway, gateway_order_id, gateway_payment_id, idempotency_key,
            amount, currency, status, webhook_verified, raw_event, created_at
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
            'partner-pay-' || v_pay_rec.id::text,
            v_pay_rec.total_amount,
            COALESCE(NULLIF(v_pay_rec.currency, ''), 'INR'),
            'captured',
            COALESCE(v_pay_rec.gateway_signature_verified, TRUE),
            jsonb_build_object(
                'transaction_ref', v_pay_rec.transaction_ref,
                'plan_code', v_pay_rec.plan_code,
                'student_tier_code', v_pay_rec.student_tier_code,
                'coupon_code', v_pay_rec.coupon_code
            ),
            COALESCE(v_pay_rec.paid_at, v_pay_rec.created_at, NOW())
        )
        ON CONFLICT (idempotency_key) DO NOTHING;
    END IF;

    UPDATE public.partner_applications
    SET partner_id = v_partner_id, partner_code = v_partner_code, zone_id = COALESCE(v_zone_id, zone_id),
        status = 'ACTIVE', current_step = 4, submitted_at = COALESCE(submitted_at, NOW()), activated_at = COALESCE(activated_at, NOW()), updated_at = NOW()
    WHERE id = p_app_id;

    PERFORM public.fn_partner_transition_app_status(
        p_app_id, 'ACTIVE', v_created_by_master, 'platform_admin', 'admin',
        format('Partner activated (%s) with license %s', v_partner_code, v_license_key), TRUE,
        jsonb_build_object('partner_id', v_partner_id, 'partner_code', v_partner_code, 'license_key', v_license_key), '{}'::jsonb
    );

    PERFORM public.fn_partner_provisioning_enqueue(
        v_partner_id, p_app_id, 'central_identity_sync',
        jsonb_build_object('partner_code', v_partner_code, 'company_name', v_company, 'email', v_email, 'plan_code', v_app.plan_code, 'student_tier_code', v_app.student_tier_code, 'license_key', v_license_key)
    );

    RETURN jsonb_build_object(
        'success', TRUE, 'idempotent', FALSE, 'partner_id', v_partner_id, 'partner_code', v_partner_code,
        'license_key', v_license_key, 'zone_id', v_zone_id,
        'company_name', v_company, 'owner_email', v_email, 'owner_phone', v_phone,
        'address', v_full_address, 'city', v_city, 'state', v_state, 'country', v_country, 'pincode', v_pincode,
        'status', 'ACTIVE', 'activated_at', NOW()
    );
END;
$$;

-- Drop legacy 6-arg fn_platform_list_subscriptions overload if present
DROP FUNCTION IF EXISTS public.fn_platform_list_subscriptions(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT);

-- Recreate fn_partner_admin_upsert_application using consolidated subscription_plans
CREATE OR REPLACE FUNCTION public.fn_partner_admin_upsert_application(
    p_payload JSONB,
    p_actor_id UUID DEFAULT NULL,
    p_actor_email TEXT DEFAULT 'admin'
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_id UUID := NULLIF(BTRIM(COALESCE(p_payload ->> 'application_id', p_payload ->> 'id', '')), '')::uuid;
    v_reg_type TEXT := CASE WHEN LOWER(COALESCE(p_payload ->> 'registration_type', 'individual')) = 'business' THEN 'business' ELSE 'individual' END;
    v_funding TEXT := CASE WHEN LOWER(COALESCE(p_payload ->> 'funding_type', 'self_funded')) = 'loan' THEN 'loan' ELSE 'self_funded' END;
    v_status TEXT := UPPER(COALESCE(NULLIF(BTRIM(p_payload ->> 'status'), ''), 'DRAFT'));
    v_kyc_stat TEXT := LOWER(COALESCE(NULLIF(BTRIM(p_payload ->> 'kyc_status'), ''), 'pending'));
    v_plan_code TEXT := BTRIM(COALESCE(p_payload ->> 'plan_code', ''));
    v_plan RECORD;
    v_zone_id UUID := NULLIF(BTRIM(COALESCE(p_payload ->> 'zone_id', '')), '')::uuid;
    v_base NUMERIC(12,2) := COALESCE((p_payload ->> 'base_amount')::numeric, 0);
    v_sur NUMERIC(12,2) := COALESCE((p_payload ->> 'zone_surcharge')::numeric, 0);
    v_tax NUMERIC(12,2) := COALESCE((p_payload ->> 'tax_amount')::numeric, 0);
    v_total NUMERIC(12,2) := COALESCE((p_payload ->> 'total_payable')::numeric, 0);
    v_prev public.partner_applications%ROWTYPE;
    v_code TEXT;
    v_saved public.partner_applications%ROWTYPE;
BEGIN
    IF v_plan_code <> '' THEN
        SELECT id, code, version_number, COALESCE(NULLIF(current_price_inr, 0), NULLIF(price_per_year, 0), 0)::numeric(12,2) AS price, COALESCE(tax_rate_pct, 18.0) AS tax_rate_pct
        INTO v_plan
        FROM public.subscription_plans
        WHERE LOWER(code) = LOWER(v_plan_code)
        LIMIT 1;
        IF v_plan.id IS NOT NULL AND v_total = 0 AND v_base = 0 THEN
            v_base := v_plan.price;
            v_tax := ROUND((v_base + v_sur) * COALESCE(v_plan.tax_rate_pct, 18.0) / 100.0, 2);
            v_total := ROUND(v_base + v_sur + v_tax, 2);
        END IF;
    END IF;

    IF v_id IS NOT NULL THEN
        SELECT * INTO v_prev FROM public.partner_applications WHERE id = v_id AND deleted_at IS NULL FOR UPDATE;
        IF NOT FOUND THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Partner application not found');
        END IF;

        UPDATE public.partner_applications
        SET registration_type = v_reg_type,
            full_name = COALESCE(p_payload ->> 'full_name', full_name),
            legal_business_name = COALESCE(p_payload ->> 'legal_business_name', legal_business_name),
            authorized_representative = COALESCE(p_payload ->> 'authorized_representative', authorized_representative),
            email = LOWER(BTRIM(COALESCE(NULLIF(p_payload ->> 'email', ''), email))),
            phone = COALESCE(p_payload ->> 'phone', phone),
            email_verified = COALESCE((p_payload ->> 'email_verified')::boolean, email_verified),
            phone_verified = COALESCE((p_payload ->> 'phone_verified')::boolean, phone_verified),
            address = COALESCE(p_payload ->> 'address', address),
            country = COALESCE(NULLIF(p_payload ->> 'country', ''), country),
            state = COALESCE(p_payload ->> 'state', state),
            district = COALESCE(p_payload ->> 'district', district),
            city = COALESCE(p_payload ->> 'city', city),
            pincode = COALESCE(p_payload ->> 'pincode', pincode),
            funding_type = v_funding,
            wants_dedicated_zone = COALESCE((p_payload ->> 'wants_dedicated_zone')::boolean, wants_dedicated_zone),
            zone_id = COALESCE(v_zone_id, zone_id),
            zone_summary = COALESCE(p_payload ->> 'zone_summary', zone_summary),
            plan_id = COALESCE(v_plan.id, plan_id),
            plan_code = COALESCE(NULLIF(v_plan_code, ''), plan_code),
            base_amount = CASE WHEN p_payload ? 'base_amount' OR v_base > 0 THEN v_base ELSE base_amount END,
            zone_surcharge = CASE WHEN p_payload ? 'zone_surcharge' OR v_sur > 0 THEN v_sur ELSE zone_surcharge END,
            tax_amount = CASE WHEN p_payload ? 'tax_amount' OR v_tax > 0 THEN v_tax ELSE tax_amount END,
            total_payable = CASE WHEN p_payload ? 'total_payable' OR v_total > 0 THEN v_total ELSE total_payable END,
            status = v_status,
            kyc_status = v_kyc_stat,
            public_review_comment = COALESCE(p_payload ->> 'public_review_comment', public_review_comment),
            internal_notes = COALESCE(p_payload ->> 'internal_notes', internal_notes),
            updated_at = NOW()
        WHERE id = v_id
        RETURNING * INTO v_saved;

        IF v_prev.status IS DISTINCT FROM v_saved.status THEN
            INSERT INTO public.partner_status_history (
                application_id, previous_status, new_status, actor_id, actor_email, actor_role, reason, is_public
            ) VALUES (
                v_saved.id, v_prev.status, v_saved.status, p_actor_id, COALESCE(NULLIF(p_actor_email, ''), 'admin'),
                'platform_admin', 'Application updated via Partner Management Hub', TRUE
            );
        END IF;
    ELSE
        IF NULLIF(BTRIM(COALESCE(p_payload ->> 'email', '')), '') IS NULL THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Applicant email is required');
        END IF;
        v_code := UPPER(COALESCE(NULLIF(BTRIM(p_payload ->> 'application_code'), ''), 'ESH-' || to_char(NOW(), 'YYYY') || '-' || substr(replace(gen_random_uuid()::text, '-', ''), 1, 6)));
        INSERT INTO public.partner_applications (
            application_code, program_code, registration_type, status, current_step,
            full_name, legal_business_name, authorized_representative,
            email, phone, email_verified, phone_verified,
            address, country, state, district, city, pincode,
            kyc_status, funding_type, wants_dedicated_zone, zone_type, zone_id, zone_summary,
            plan_id, plan_code, plan_version,
            base_amount, zone_surcharge, tax_amount, total_payable,
            public_review_comment, internal_notes, declarations_accepted, terms_accepted, submitted_at
        ) VALUES (
            v_code, 'edushamiit', v_reg_type, v_status,
            CASE WHEN v_status = 'ACTIVE' THEN 5 WHEN v_status IN ('PAYMENT_PENDING', 'PAYMENT_VERIFICATION_PENDING', 'LOAN_SUBMITTED') THEN 4 ELSE 1 END,
            COALESCE(p_payload ->> 'full_name', ''),
            COALESCE(p_payload ->> 'legal_business_name', ''),
            COALESCE(p_payload ->> 'authorized_representative', ''),
            LOWER(BTRIM(p_payload ->> 'email')),
            COALESCE(p_payload ->> 'phone', ''),
            COALESCE((p_payload ->> 'email_verified')::boolean, TRUE),
            COALESCE((p_payload ->> 'phone_verified')::boolean, FALSE),
            COALESCE(p_payload ->> 'address', ''),
            COALESCE(NULLIF(p_payload ->> 'country', ''), 'India'),
            COALESCE(p_payload ->> 'state', ''),
            COALESCE(p_payload ->> 'district', ''),
            COALESCE(p_payload ->> 'city', ''),
            COALESCE(p_payload ->> 'pincode', ''),
            v_kyc_stat, v_funding,
            COALESCE((p_payload ->> 'wants_dedicated_zone')::boolean, TRUE),
            COALESCE(NULLIF(p_payload ->> 'zone_type', ''), 'domestic'),
            v_zone_id, COALESCE(p_payload ->> 'zone_summary', ''),
            v_plan.id, v_plan_code, COALESCE(v_plan.version_number, 1),
            v_base, v_sur, v_tax, v_total,
            COALESCE(p_payload ->> 'public_review_comment', ''),
            COALESCE(p_payload ->> 'internal_notes', ''),
            TRUE, TRUE, NOW()
        )
        RETURNING * INTO v_saved;

        INSERT INTO public.partner_status_history (
            application_id, previous_status, new_status, actor_id, actor_email, actor_role, reason, is_public
        ) VALUES (
            v_saved.id, '', v_saved.status, p_actor_id, COALESCE(NULLIF(p_actor_email, ''), 'admin'),
            'platform_admin', 'Application created via Partner Management Hub', TRUE
        );
    END IF;

    RETURN jsonb_build_object(
        'success', TRUE,
        'data', jsonb_build_object(
            'id', v_saved.id::text,
            'application_code', v_saved.application_code,
            'status', v_saved.status
        )
    );
END;
$$;

-- Recreate fn_partner_admin_delete_application without dropped partner_subscriptions table
CREATE OR REPLACE FUNCTION public.fn_partner_admin_delete_application(
    p_app_id UUID,
    p_purge_linked_partner BOOLEAN DEFAULT FALSE,
    p_actor_id UUID DEFAULT NULL,
    p_actor_email TEXT DEFAULT 'admin'
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_app public.partner_applications%ROWTYPE;
    v_hq UUID := '00000000-0000-0000-0000-000000000001'::uuid;
    v_other_apps INTEGER := 0;
BEGIN
    SELECT * INTO v_app FROM public.partner_applications WHERE id = p_app_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Partner application not found');
    END IF;

    UPDATE public.partner_zones
    SET assigned_application_id = NULL,
        assigned_partner_id = CASE WHEN p_purge_linked_partner AND assigned_partner_id = v_app.partner_id THEN NULL ELSE assigned_partner_id END,
        availability_status = CASE WHEN availability_status IN ('reserved', 'assigned') THEN 'available' ELSE availability_status END,
        updated_at = NOW()
    WHERE assigned_application_id = p_app_id
       OR (p_purge_linked_partner AND v_app.partner_id IS NOT NULL AND assigned_partner_id = v_app.partner_id);

    DELETE FROM public.partner_provisioning_outbox WHERE application_id = p_app_id;
    DELETE FROM public.partner_zone_assignments WHERE application_id = p_app_id;
    DELETE FROM public.partner_licenses WHERE application_id = p_app_id;
    DELETE FROM public.partner_payment_events WHERE payment_id IN (
        SELECT id FROM public.partner_payments WHERE application_id = p_app_id
    );
    DELETE FROM public.notifications WHERE reference_id = p_app_id;

    IF p_purge_linked_partner AND v_app.partner_id IS NOT NULL AND v_app.partner_id <> v_hq THEN
        SELECT COUNT(*)::int INTO v_other_apps
        FROM public.partner_applications
        WHERE partner_id = v_app.partner_id AND id <> p_app_id AND deleted_at IS NULL;

        IF v_other_apps = 0 THEN
            DELETE FROM public.partner_applications WHERE id = p_app_id;
            DELETE FROM public.partner_provisioning_outbox WHERE partner_id = v_app.partner_id;
            DELETE FROM public.partner_invitations WHERE partner_id = v_app.partner_id;
            DELETE FROM public.partner_domains WHERE partner_id = v_app.partner_id;
            DELETE FROM public.subscription_payments WHERE institute_id = v_app.partner_id;
            DELETE FROM public.institute_subscriptions WHERE institute_id = v_app.partner_id;
            DELETE FROM public.institute_admin_invitations WHERE institute_id = v_app.partner_id;
            DELETE FROM public.institute_storage_usage WHERE institute_id = v_app.partner_id;
            DELETE FROM public.system_configurations WHERE institute_id = v_app.partner_id;
            DELETE FROM public.agreement_acceptances WHERE institute_id = v_app.partner_id;
            DELETE FROM public.notifications WHERE institute_id = v_app.partner_id;
            DELETE FROM public.master_partners WHERE id = v_app.partner_id;
            DELETE FROM public.institutes WHERE id = v_app.partner_id;
            DELETE FROM public.central_organizations WHERE id = v_app.partner_id;
            RETURN jsonb_build_object(
                'success', TRUE,
                'deleted_application_id', p_app_id::text,
                'application_code', v_app.application_code,
                'purged_partner_id', v_app.partner_id::text
            );
        END IF;
    END IF;

    DELETE FROM public.partner_applications WHERE id = p_app_id;
    RETURN jsonb_build_object(
        'success', TRUE,
        'deleted_application_id', p_app_id::text,
        'application_code', v_app.application_code,
        'purged_partner_id', NULL
    );
END;
$$;

-- Dynamically update any remaining functions referencing dropped price_per_month / partner_plans / partner_subscriptions
DO $$
DECLARE
    v_rec RECORD;
    v_def TEXT;
    v_orig TEXT;
BEGIN
    FOR v_rec IN
        SELECT oid, proname, pg_get_functiondef(oid) AS def
        FROM pg_proc
        WHERE pronamespace = 'public'::regnamespace
          AND prokind = 'f'
          AND proname IN (
              'fn_platform_global_search',
              'fn_platform_list_institutes',
              'fn_platform_get_analytics',
              'fn_platform_soft_delete_institute',
              'fn_platform_restore_institute',
              'fn_platform_get_institute_detail'
          )
    LOOP
        v_def := v_rec.def;
        v_orig := v_def;

        -- Replace price_per_month references across search, list_institutes, and analytics
        v_def := REPLACE(v_def, 'COALESCE(sp.price_per_month::text, ''0'') || ''/mo''', 'COALESCE(sp.current_price_inr::text, sp.price_per_year::text, ''0'') || ''/yr''');
        v_def := REPLACE(v_def, 'spl.price_per_month', 'spl.current_price_inr');
        v_def := REPLACE(v_def, 'sp.price_per_month', 'sp.current_price_inr');

        -- Remove obsolete partner_subscriptions UPDATE statements in soft_delete and restore
        v_def := REGEXP_REPLACE(v_def, E'\\s*UPDATE\\s+public\\.partner_subscriptions[^;]*;', '', 'gi');

        -- Clean partner_plans & partner_subscriptions inside fn_platform_get_institute_detail
        IF v_rec.proname = 'fn_platform_get_institute_detail' THEN
            v_def := REGEXP_REPLACE(
                v_def,
                E'-- Subscription bundle:[^;]*;[\\s]*IF\\s+v_sub\\s+IS\\s+NULL\\s+AND\\s+v_partner_rec\\.id\\s+IS\\s+NOT\\s+NULL\\s+THEN[^;]*;[\\s]*END\\s+IF;',
                $sub$-- Subscription bundle from unified institute_subscriptions + subscription_plans
    SELECT jsonb_build_object(
        'subscription', row_to_json(ss),
        'plan', row_to_json(sp)::jsonb
    ) INTO v_sub
    FROM public.institute_subscriptions ss
    LEFT JOIN public.subscription_plans sp ON sp.id = ss.plan_id OR LOWER(sp.code) = LOWER(ss.plan_code)
    WHERE ss.institute_id = p_institute_id
    ORDER BY ss.created_at DESC
    LIMIT 1;$sub$,
                'gi'
            );
        END IF;

        IF v_def IS DISTINCT FROM v_orig THEN
            EXECUTE v_def;
        END IF;
    END LOOP;
END $$;

-- Grant execute permissions
REVOKE ALL ON FUNCTION public.fn_platform_list_plans(BOOLEAN) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.fn_platform_list_plans(BOOLEAN) TO service_role;

REVOKE ALL ON FUNCTION public.fn_platform_list_subscriptions_v2(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.fn_platform_list_subscriptions_v2(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT) TO service_role;

REVOKE ALL ON FUNCTION public.fn_platform_list_subscriptions(TEXT, TEXT, TEXT, TEXT, TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.fn_platform_list_subscriptions(TEXT, TEXT, TEXT, TEXT, TEXT) TO service_role;

REVOKE ALL ON FUNCTION public.fn_platform_upsert_plan_v2(JSONB, UUID) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.fn_platform_upsert_plan_v2(JSONB, UUID) TO service_role;

REVOKE ALL ON FUNCTION public.fn_platform_upsert_student_tier(JSONB, UUID) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.fn_platform_upsert_student_tier(JSONB, UUID) TO service_role;

REVOKE ALL ON FUNCTION public.fn_platform_delete_student_tier(UUID) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.fn_platform_delete_student_tier(UUID) TO service_role;

REVOKE ALL ON FUNCTION public.fn_platform_clone_plan(UUID, TEXT, TEXT, UUID) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.fn_platform_clone_plan(UUID, TEXT, TEXT, UUID) TO service_role;

REVOKE ALL ON FUNCTION public.fn_platform_delete_plan(UUID, BOOLEAN) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.fn_platform_delete_plan(UUID, BOOLEAN) TO service_role;

REVOKE ALL ON FUNCTION public.fn_partner_admin_list_plans() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.fn_partner_admin_list_plans() TO service_role;

REVOKE ALL ON FUNCTION public.fn_partner_admin_upsert_plan(JSONB, UUID) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.fn_partner_admin_upsert_plan(JSONB, UUID) TO service_role;

REVOKE ALL ON FUNCTION public.fn_partner_admin_delete_plan(UUID, BOOLEAN, UUID) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.fn_partner_admin_delete_plan(UUID, BOOLEAN, UUID) TO service_role;

REVOKE ALL ON FUNCTION public.fn_platform_bulk_action_plans(UUID[], TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.fn_platform_bulk_action_plans(UUID[], TEXT) TO service_role;

REVOKE ALL ON FUNCTION public.fn_platform_list_coupons(TEXT, TEXT, BOOLEAN) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.fn_platform_list_coupons(TEXT, TEXT, BOOLEAN) TO service_role;

REVOKE ALL ON FUNCTION public.fn_platform_upsert_coupon(JSONB, UUID) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.fn_platform_upsert_coupon(JSONB, UUID) TO service_role;

REVOKE ALL ON FUNCTION public.fn_platform_toggle_coupon_status(UUID, BOOLEAN) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.fn_platform_toggle_coupon_status(UUID, BOOLEAN) TO service_role;

REVOKE ALL ON FUNCTION public.fn_platform_delete_coupon(UUID) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.fn_platform_delete_coupon(UUID) TO service_role;

REVOKE ALL ON FUNCTION public.fn_partner_list_public_plans(TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.fn_partner_list_public_plans(TEXT) TO service_role;

REVOKE ALL ON FUNCTION public.fn_partner_get_public_overview_bundle(TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.fn_partner_get_public_overview_bundle(TEXT) TO service_role;

REVOKE ALL ON FUNCTION public.fn_partner_get_onboarding_plans(TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.fn_partner_get_onboarding_plans(TEXT) TO service_role;

REVOKE ALL ON FUNCTION public.fn_validate_and_calculate_partner_pricing(TEXT, TEXT, TEXT, UUID, BOOLEAN, TEXT, TEXT, TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.fn_validate_and_calculate_partner_pricing(TEXT, TEXT, TEXT, UUID, BOOLEAN, TEXT, TEXT, TEXT) TO service_role;

REVOKE ALL ON FUNCTION public.fn_partner_plan_select(UUID, JSONB, TEXT, TEXT, BOOLEAN) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.fn_partner_plan_select(UUID, JSONB, TEXT, TEXT, BOOLEAN) TO service_role;

REVOKE ALL ON FUNCTION public.fn_partner_get_plan_defaults(TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.fn_partner_get_plan_defaults(TEXT) TO service_role;

REVOKE ALL ON FUNCTION public.fn_partner_list_billing_summary() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.fn_partner_list_billing_summary() TO service_role;

COMMIT;
