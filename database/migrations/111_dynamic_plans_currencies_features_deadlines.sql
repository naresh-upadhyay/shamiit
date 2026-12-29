-- =============================================================================
-- Migration 111: Dynamic Plans, Multi-Currency FX, Custom Plan Features,
--                Plan/Discount Deadlines, Optional Revenue Share & Plan Links
-- =============================================================================

BEGIN;

-- ---------------------------------------------------------------------------
-- 1. Schema Upgrades on subscription_plans & institute_subscriptions
-- ---------------------------------------------------------------------------
ALTER TABLE public.subscription_plans
    ALTER COLUMN max_students DROP NOT NULL,
    ALTER COLUMN default_revenue_share_pct DROP NOT NULL,
    ALTER COLUMN default_revenue_share_pct DROP DEFAULT;

ALTER TABLE public.subscription_plans
    ADD COLUMN IF NOT EXISTS market_region TEXT NOT NULL DEFAULT 'all',
    ADD COLUMN IF NOT EXISTS country_code TEXT,
    ADD COLUMN IF NOT EXISTS country_name TEXT,
    ADD COLUMN IF NOT EXISTS currency TEXT NOT NULL DEFAULT 'INR',
    ADD COLUMN IF NOT EXISTS actual_price NUMERIC(12,2) NOT NULL DEFAULT 0.00,
    ADD COLUMN IF NOT EXISTS current_price NUMERIC(12,2) NOT NULL DEFAULT 0.00,
    ADD COLUMN IF NOT EXISTS expires_at TIMESTAMPTZ,
    ADD COLUMN IF NOT EXISTS discount_expires_at TIMESTAMPTZ;

-- Ensure institute_subscriptions.plan_id cascades renames and safely sets NULL on delete
ALTER TABLE public.institute_subscriptions
    DROP CONSTRAINT IF EXISTS institute_subscriptions_plan_id_fkey;
ALTER TABLE public.institute_subscriptions
    ADD CONSTRAINT institute_subscriptions_plan_id_fkey
    FOREIGN KEY (plan_id) REFERENCES public.subscription_plans(id)
    ON UPDATE CASCADE ON DELETE SET NULL;

-- Backfill primary currency prices from INR where unset
UPDATE public.subscription_plans
SET
    currency = COALESCE(NULLIF(UPPER(BTRIM(currency)), ''), 'INR'),
    actual_price = CASE WHEN COALESCE(actual_price, 0) > 0 THEN actual_price ELSE COALESCE(actual_price_inr, current_price_inr, price_per_year, 0) END,
    current_price = CASE WHEN COALESCE(current_price, 0) > 0 THEN current_price ELSE COALESCE(current_price_inr, price_per_year, actual_price_inr, 0) END
WHERE COALESCE(actual_price, 0) = 0 OR COALESCE(current_price, 0) = 0;

-- ---------------------------------------------------------------------------
-- 2. Dynamic Currency Exchange Rates Table (FX Rates)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.subscription_fx_rates (
    currency_code TEXT PRIMARY KEY,
    currency_symbol TEXT NOT NULL DEFAULT '$',
    currency_name TEXT NOT NULL DEFAULT 'US Dollar',
    inr_per_unit NUMERIC(18,6) NOT NULL CHECK (inr_per_unit > 0),
    source TEXT NOT NULL DEFAULT 'seed',
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE public.subscription_fx_rates ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS sr_only_subscription_fx_rates ON public.subscription_fx_rates;
CREATE POLICY sr_only_subscription_fx_rates ON public.subscription_fx_rates
    TO service_role USING (TRUE) WITH CHECK (TRUE);

INSERT INTO public.subscription_fx_rates (currency_code, currency_symbol, currency_name, inr_per_unit, source)
VALUES
    ('INR', '₹', 'Indian Rupee', 1.000000, 'base'),
    ('USD', '$', 'US Dollar', 85.000000, 'seed'),
    ('EUR', '€', 'Euro', 92.000000, 'seed'),
    ('GBP', '£', 'British Pound', 108.000000, 'seed'),
    ('AED', 'AED ', 'UAE Dirham', 23.150000, 'seed'),
    ('SAR', 'SAR ', 'Saudi Riyal', 22.650000, 'seed'),
    ('SGD', 'S$', 'Singapore Dollar', 63.000000, 'seed'),
    ('AUD', 'A$', 'Australian Dollar', 54.000000, 'seed'),
    ('CAD', 'C$', 'Canadian Dollar', 60.000000, 'seed'),
    ('JPY', '¥', 'Japanese Yen', 0.560000, 'seed'),
    ('MYR', 'RM', 'Malaysian Ringgit', 19.200000, 'seed'),
    ('NGN', '₦', 'Nigerian Naira', 0.055000, 'seed'),
    ('KES', 'KSh ', 'Kenyan Shilling', 0.660000, 'seed'),
    ('ZAR', 'R', 'South African Rand', 4.650000, 'seed')
ON CONFLICT (currency_code) DO NOTHING;

CREATE OR REPLACE FUNCTION public.fn_platform_list_fx_rates()
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'currency_code', currency_code,
        'currency_symbol', currency_symbol,
        'currency_name', currency_name,
        'inr_per_unit', inr_per_unit::float8,
        'units_per_inr', ROUND(1.0 / inr_per_unit, 8)::float8,
        'usd_rate', ROUND(inr_per_unit / NULLIF((SELECT inr_per_unit FROM public.subscription_fx_rates WHERE currency_code = 'USD'), 0), 6)::float8,
        'source', source,
        'updated_at', updated_at
    ) ORDER BY CASE currency_code WHEN 'INR' THEN 1 WHEN 'USD' THEN 2 WHEN 'AED' THEN 3 WHEN 'GBP' THEN 4 WHEN 'EUR' THEN 5 ELSE 10 END, currency_code), '[]'::jsonb)
    FROM public.subscription_fx_rates;
$$;

CREATE OR REPLACE FUNCTION public.fn_platform_get_fx_rate(
    p_from TEXT DEFAULT 'INR',
    p_to TEXT DEFAULT 'USD'
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_from TEXT := UPPER(COALESCE(NULLIF(BTRIM(p_from), ''), 'INR'));
    v_to TEXT := UPPER(COALESCE(NULLIF(BTRIM(p_to), ''), 'USD'));
    v_from_inr NUMERIC(18,6);
    v_to_inr NUMERIC(18,6);
    v_rate NUMERIC(18,8);
    v_sym TEXT := '$';
BEGIN
    IF v_from = v_to THEN
        SELECT COALESCE(currency_symbol, v_to) INTO v_sym FROM public.subscription_fx_rates WHERE currency_code = v_to;
        RETURN jsonb_build_object(
            'from', v_from, 'to', v_to, 'rate', 1.0::float8,
            'to_symbol', COALESCE(v_sym, v_to), 'source', 'identity'
        );
    END IF;

    SELECT inr_per_unit INTO v_from_inr FROM public.subscription_fx_rates WHERE currency_code = v_from;
    SELECT inr_per_unit, currency_symbol INTO v_to_inr, v_sym FROM public.subscription_fx_rates WHERE currency_code = v_to;

    IF v_from_inr IS NULL THEN v_from_inr := 1.0; END IF;
    IF v_to_inr IS NULL THEN v_to_inr := 85.0; END IF;

    v_rate := ROUND(v_from_inr / v_to_inr, 8);
    RETURN jsonb_build_object(
        'from', v_from,
        'to', v_to,
        'rate', v_rate::float8,
        'from_inr_per_unit', v_from_inr::float8,
        'to_inr_per_unit', v_to_inr::float8,
        'to_symbol', COALESCE(v_sym, v_to),
        'source', 'db_cache'
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_platform_upsert_fx_rates(
    p_rates JSONB,
    p_source TEXT DEFAULT 'live_api'
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_item JSONB;
    v_code TEXT;
    v_inr_per_unit NUMERIC(18,6);
    v_cnt INT := 0;
BEGIN
    IF p_rates IS NULL OR jsonb_typeof(p_rates) <> 'array' THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Expected array of currency rates');
    END IF;

    FOR v_item IN SELECT * FROM jsonb_array_elements(p_rates) LOOP
        v_code := UPPER(BTRIM(COALESCE(v_item ->> 'currency_code', '')));
        v_inr_per_unit := COALESCE((v_item ->> 'inr_per_unit')::numeric, 0);
        IF v_code <> '' AND v_inr_per_unit > 0 THEN
            INSERT INTO public.subscription_fx_rates (currency_code, currency_symbol, currency_name, inr_per_unit, source, updated_at)
            VALUES (
                v_code,
                COALESCE(NULLIF(v_item ->> 'currency_symbol', ''), v_code),
                COALESCE(NULLIF(v_item ->> 'currency_name', ''), v_code),
                v_inr_per_unit,
                COALESCE(NULLIF(BTRIM(p_source), ''), 'live_api'),
                NOW()
            )
            ON CONFLICT (currency_code) DO UPDATE SET
                inr_per_unit = EXCLUDED.inr_per_unit,
                currency_symbol = COALESCE(NULLIF(EXCLUDED.currency_symbol, ''), public.subscription_fx_rates.currency_symbol),
                currency_name = COALESCE(NULLIF(EXCLUDED.currency_name, ''), public.subscription_fx_rates.currency_name),
                source = EXCLUDED.source,
                updated_at = NOW();
            v_cnt := v_cnt + 1;
        END IF;
    END LOOP;

    RETURN jsonb_build_object('success', TRUE, 'updated_count', v_cnt, 'rates', public.fn_platform_list_fx_rates());
END;
$$;

-- ---------------------------------------------------------------------------
-- 3. Custom User-Defined Plan Features Table (Full CRUD per Plan)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.subscription_plan_custom_features (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    plan_id UUID NOT NULL REFERENCES public.subscription_plans(id) ON DELETE CASCADE,
    feature_name TEXT NOT NULL,
    feature_value TEXT,
    is_included BOOLEAN NOT NULL DEFAULT TRUE,
    sort_order INTEGER NOT NULL DEFAULT 10,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_plan_custom_features_plan_sort
    ON public.subscription_plan_custom_features(plan_id, sort_order, created_at);

ALTER TABLE public.subscription_plan_custom_features ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS sr_only_plan_custom_features ON public.subscription_plan_custom_features;
CREATE POLICY sr_only_plan_custom_features ON public.subscription_plan_custom_features
    TO service_role USING (TRUE) WITH CHECK (TRUE);

-- Seed custom feature rows from existing plan benefits JSONB where none exist yet
INSERT INTO public.subscription_plan_custom_features (plan_id, feature_name, is_included, sort_order)
SELECT
    sp.id,
    b.val,
    TRUE,
    (b.ord * 10)::int
FROM public.subscription_plans sp
CROSS JOIN LATERAL jsonb_array_elements_text(
    CASE
        WHEN jsonb_typeof(COALESCE(sp.benefits, sp.features)) = 'array' THEN COALESCE(sp.benefits, sp.features)
        ELSE '[]'::jsonb
    END
) WITH ORDINALITY AS b(val, ord)
WHERE COALESCE(sp.plan_type, 'erp') <> 'legacy_institute'
  AND BTRIM(b.val) <> ''
  AND NOT EXISTS (
      SELECT 1 FROM public.subscription_plan_custom_features cf WHERE cf.plan_id = sp.id
  );

-- Helper: synchronize custom features into subscription_plans.benefits & features JSONB
CREATE OR REPLACE FUNCTION public.fn_sync_plan_benefits_from_custom_features(p_plan_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_benefits JSONB;
BEGIN
    SELECT COALESCE(jsonb_agg(
        CASE
            WHEN NULLIF(BTRIM(COALESCE(feature_value, '')), '') IS NOT NULL
                THEN feature_name || ' (' || BTRIM(feature_value) || ')'
            ELSE feature_name
        END
        ORDER BY sort_order ASC, created_at ASC
    ), '[]'::jsonb)
    INTO v_benefits
    FROM public.subscription_plan_custom_features
    WHERE plan_id = p_plan_id AND is_included = TRUE;

    UPDATE public.subscription_plans
    SET benefits = v_benefits,
        features = v_benefits,
        updated_at = NOW()
    WHERE id = p_plan_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_platform_list_plan_features(p_plan_id UUID)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', id::text,
        'plan_id', plan_id::text,
        'feature_name', feature_name,
        'feature_value', COALESCE(feature_value, ''),
        'is_included', is_included,
        'sort_order', sort_order,
        'created_at', created_at,
        'updated_at', updated_at
    ) ORDER BY sort_order ASC, created_at ASC), '[]'::jsonb)
    FROM public.subscription_plan_custom_features
    WHERE plan_id = p_plan_id;
$$;

CREATE OR REPLACE FUNCTION public.fn_platform_upsert_plan_feature(p_payload JSONB)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_id UUID := NULLIF(BTRIM(COALESCE(p_payload ->> 'id', p_payload ->> 'feature_id', '')), '')::uuid;
    v_plan_id UUID := NULLIF(BTRIM(COALESCE(p_payload ->> 'plan_id', '')), '')::uuid;
    v_name TEXT := BTRIM(COALESCE(p_payload ->> 'feature_name', ''));
    v_val TEXT := NULLIF(BTRIM(COALESCE(p_payload ->> 'feature_value', '')), '');
    v_included BOOLEAN := COALESCE((p_payload ->> 'is_included')::boolean, TRUE);
    v_sort INT := COALESCE((p_payload ->> 'sort_order')::int, 10);
    v_updated BOOLEAN := FALSE;
    v_saved RECORD;
BEGIN
    IF v_plan_id IS NULL THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'plan_id is required');
    END IF;
    IF v_name = '' THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'feature_name is required');
    END IF;

    IF v_id IS NOT NULL THEN
        UPDATE public.subscription_plan_custom_features
        SET feature_name = v_name,
            feature_value = v_val,
            is_included = v_included,
            sort_order = v_sort,
            updated_at = NOW()
        WHERE id = v_id AND plan_id = v_plan_id
        RETURNING id::text AS id, plan_id::text AS plan_id, feature_name, COALESCE(feature_value, '') AS feature_value, is_included, sort_order
        INTO v_saved;
        v_updated := FOUND;
    END IF;

    IF NOT v_updated THEN
        INSERT INTO public.subscription_plan_custom_features (plan_id, feature_name, feature_value, is_included, sort_order)
        VALUES (v_plan_id, v_name, v_val, v_included, v_sort)
        RETURNING id::text AS id, plan_id::text AS plan_id, feature_name, COALESCE(feature_value, '') AS feature_value, is_included, sort_order
        INTO v_saved;
    END IF;

    PERFORM public.fn_sync_plan_benefits_from_custom_features(v_plan_id);
    RETURN jsonb_build_object('success', TRUE, 'data', row_to_json(v_saved), 'features', public.fn_platform_list_plan_features(v_plan_id));
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_platform_delete_plan_feature(p_feature_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_plan_id UUID;
BEGIN
    DELETE FROM public.subscription_plan_custom_features
    WHERE id = p_feature_id
    RETURNING plan_id INTO v_plan_id;

    IF v_plan_id IS NULL THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Custom feature not found');
    END IF;

    PERFORM public.fn_sync_plan_benefits_from_custom_features(v_plan_id);
    RETURN jsonb_build_object('success', TRUE, 'plan_id', v_plan_id::text, 'features', public.fn_platform_list_plan_features(v_plan_id));
END;
$$;

-- ---------------------------------------------------------------------------
-- 4. Update Default Seed Plans cleanly (Smaller Plan = Less Discount,
--    Larger Plan = Higher Discount, Custom Capacity: 2000 / 50000 / Unlimited)
-- ---------------------------------------------------------------------------
UPDATE public.subscription_plans
SET
    max_students = 2000,
    is_unlimited_students = FALSE,
    max_institutes = 15,
    actual_price_inr = 58990.00,
    current_price_inr = 49990.00,
    price_per_year = 49990.00,
    actual_price_usd = 699.00,
    current_price_usd = 599.00,
    currency = 'INR',
    actual_price = 58990.00,
    current_price = 49990.00,
    market_region = 'all',
    discount_percent = public.fn_compute_discount_pct(58990.00, 49990.00),
    usd_discount_percent = public.fn_compute_discount_pct(699.00, 599.00),
    offer_text = 'Save 15% Yearly',
    sort_order = 1,
    updated_at = NOW()
WHERE LOWER(code) = 'edushamiit_starter';

UPDATE public.subscription_plans
SET
    max_students = 50000,
    is_unlimited_students = FALSE,
    max_institutes = 50,
    actual_price_inr = 199990.00,
    current_price_inr = 149990.00,
    price_per_year = 149990.00,
    actual_price_usd = 2399.00,
    current_price_usd = 1799.00,
    currency = 'INR',
    actual_price = 199990.00,
    current_price = 149990.00,
    market_region = 'all',
    discount_percent = public.fn_compute_discount_pct(199990.00, 149990.00),
    usd_discount_percent = public.fn_compute_discount_pct(2399.00, 1799.00),
    offer_text = 'Save 25% Yearly',
    sort_order = 2,
    updated_at = NOW()
WHERE LOWER(code) = 'edushamiit_premium';

UPDATE public.subscription_plans
SET
    max_students = NULL,
    is_unlimited_students = TRUE,
    max_institutes = 200,
    actual_price_inr = 459990.00,
    current_price_inr = 299990.00,
    price_per_year = 299990.00,
    actual_price_usd = 5499.00,
    current_price_usd = 3599.00,
    currency = 'INR',
    actual_price = 459990.00,
    current_price = 299990.00,
    market_region = 'all',
    discount_percent = public.fn_compute_discount_pct(459990.00, 299990.00),
    usd_discount_percent = public.fn_compute_discount_pct(5499.00, 3599.00),
    offer_text = 'Save 35% Yearly',
    sort_order = 3,
    updated_at = NOW()
WHERE LOWER(code) = 'edushamiit_advance';

-- Replace the 4 uniform 2k/5k/10k/Unlimited tiers on default plans with 1 accurate tier matching each plan's own capacity
DELETE FROM public.subscription_plan_student_tiers
WHERE plan_id IN (
    SELECT id FROM public.subscription_plans
    WHERE LOWER(code) IN ('edushamiit_starter', 'edushamiit_premium', 'edushamiit_advance')
);

INSERT INTO public.subscription_plan_student_tiers (
    plan_id, tier_code, tier_label, max_students, is_unlimited,
    actual_price_inr, current_price_inr, discount_pct_inr,
    actual_price_usd, current_price_usd, discount_pct_usd,
    offer_text, sort_order, is_active
)
SELECT
    sp.id,
    CASE WHEN COALESCE(sp.is_unlimited_students, FALSE) OR sp.max_students IS NULL THEN 'students_unlimited'
         ELSE 'students_' || sp.max_students::text END,
    CASE WHEN COALESCE(sp.is_unlimited_students, FALSE) OR sp.max_students IS NULL THEN 'Unlimited Students'
         ELSE format('Up to %s Students', sp.max_students) END,
    CASE WHEN COALESCE(sp.is_unlimited_students, FALSE) THEN NULL ELSE sp.max_students END,
    COALESCE(sp.is_unlimited_students, FALSE) OR sp.max_students IS NULL,
    sp.actual_price_inr,
    sp.current_price_inr,
    public.fn_compute_discount_pct(sp.actual_price_inr, sp.current_price_inr),
    sp.actual_price_usd,
    sp.current_price_usd,
    public.fn_compute_discount_pct(sp.actual_price_usd, sp.current_price_usd),
    COALESCE(sp.offer_text, ''),
    1,
    TRUE
FROM public.subscription_plans sp
WHERE LOWER(sp.code) IN ('edushamiit_starter', 'edushamiit_premium', 'edushamiit_advance')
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
    updated_at = NOW();

-- ---------------------------------------------------------------------------
-- 5. Deadline Enforcement Helper SP (Auto-deactivate expired plans)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_platform_enforce_plan_deadlines()
RETURNS INT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_cnt INT := 0;
BEGIN
    UPDATE public.subscription_plans
    SET is_active = FALSE,
        updated_at = NOW()
    WHERE is_active = TRUE
      AND expires_at IS NOT NULL
      AND expires_at <= NOW();
    GET DIAGNOSTICS v_cnt = ROW_COUNT;
    RETURN v_cnt;
END;
$$;

-- Helper: effective current price considering discount_expires_at
CREATE OR REPLACE FUNCTION public.fn_effective_plan_price(
    p_actual NUMERIC,
    p_current NUMERIC,
    p_discount_expires_at TIMESTAMPTZ
)
RETURNS NUMERIC
LANGUAGE sql
IMMUTABLE
AS $$
    SELECT CASE
        WHEN p_discount_expires_at IS NOT NULL AND p_discount_expires_at <= NOW()
            THEN COALESCE(NULLIF(p_actual, 0), p_current, 0)
        ELSE COALESCE(NULLIF(p_current, 0), p_actual, 0)
    END;
$$;

-- ---------------------------------------------------------------------------
-- 6. Updated Admin Plan List, Upsert & Delete SPs
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_platform_list_plans(
    p_include_inactive BOOLEAN DEFAULT TRUE
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
BEGIN
    PERFORM public.fn_platform_enforce_plan_deadlines();

    RETURN jsonb_build_object(
        'plans', COALESCE((
            SELECT jsonb_agg((jsonb_build_object(
                'id', sp.id::text,
                'name', sp.name,
                'code', sp.code,
                'plan_type', sp.plan_type,
                'program_code', sp.program_code,
                'plan_tier', sp.plan_tier,
                'billing_model', 'yearly',
                'market_region', COALESCE(sp.market_region, 'all'),
                'country_code', sp.country_code,
                'country_name', sp.country_name,
                'currency', COALESCE(sp.currency, 'INR'),
                'actual_price', COALESCE(NULLIF(sp.actual_price, 0), sp.actual_price_inr, 0)::float8,
                'current_price', COALESCE(NULLIF(sp.current_price, 0), sp.current_price_inr, sp.price_per_year, 0)::float8,
                'effective_current_price', public.fn_effective_plan_price(
                    COALESCE(NULLIF(sp.actual_price, 0), sp.actual_price_inr, 0),
                    COALESCE(NULLIF(sp.current_price, 0), sp.current_price_inr, sp.price_per_year, 0),
                    sp.discount_expires_at
                )::float8,
                'description', COALESCE(sp.description, ''),
                'actual_price_inr', COALESCE(sp.actual_price_inr, 0)::float8,
                'current_price_inr', COALESCE(sp.current_price_inr, sp.price_per_year, 0)::float8,
                'effective_price_inr', public.fn_effective_plan_price(sp.actual_price_inr, COALESCE(NULLIF(sp.current_price_inr, 0), sp.price_per_year), sp.discount_expires_at)::float8,
                'actual_price_usd', COALESCE(sp.actual_price_usd, 0)::float8,
                'current_price_usd', COALESCE(sp.current_price_usd, 0)::float8,
                'effective_price_usd', public.fn_effective_plan_price(sp.actual_price_usd, sp.current_price_usd, sp.discount_expires_at)::float8,
                'price_per_year', public.fn_effective_plan_price(sp.actual_price_inr, COALESCE(NULLIF(sp.current_price_inr, 0), sp.price_per_year), sp.discount_expires_at)::float8,
                'discount_percent', public.fn_compute_discount_pct(
                    sp.actual_price_inr,
                    public.fn_effective_plan_price(sp.actual_price_inr, COALESCE(NULLIF(sp.current_price_inr, 0), sp.price_per_year), sp.discount_expires_at)
                )::float8,
                'usd_discount_percent', public.fn_compute_discount_pct(
                    sp.actual_price_usd,
                    public.fn_effective_plan_price(sp.actual_price_usd, sp.current_price_usd, sp.discount_expires_at)
                )::float8,
                'effective_discount_pct', public.fn_compute_discount_pct(
                    COALESCE(NULLIF(sp.actual_price, 0), sp.actual_price_inr, 0),
                    public.fn_effective_plan_price(
                        COALESCE(NULLIF(sp.actual_price, 0), sp.actual_price_inr, 0),
                        COALESCE(NULLIF(sp.current_price, 0), sp.current_price_inr, sp.price_per_year, 0),
                        sp.discount_expires_at
                    )
                )::float8,
                'offer_text', COALESCE(sp.offer_text, ''),
                'tax_rate_pct', COALESCE(sp.tax_rate_pct, 18.0)::float8,
                'default_revenue_share_pct', sp.default_revenue_share_pct::float8
            ) || jsonb_build_object(
                'trial_days', sp.trial_days,
                'grace_period_days', sp.grace_period_days,
                'max_institutes', sp.max_institutes,
                'max_students', sp.max_students,
                'is_unlimited_students', COALESCE(sp.is_unlimited_students, FALSE) OR sp.max_students IS NULL,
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
                'custom_features', public.fn_platform_list_plan_features(sp.id),
                'limits_json', COALESCE(sp.limits_json, '{}'::jsonb),
                'version_number', COALESCE(sp.version_number, 1),
                'is_recommended', COALESCE(sp.is_recommended, FALSE),
                'is_active', sp.is_active AND (sp.expires_at IS NULL OR sp.expires_at > NOW()),
                'expires_at', sp.expires_at,
                'discount_expires_at', sp.discount_expires_at,
                'is_expired', (sp.expires_at IS NOT NULL AND sp.expires_at <= NOW()),
                'is_discount_expired', (sp.discount_expires_at IS NOT NULL AND sp.discount_expires_at <= NOW()),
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
                        'current_price_inr', public.fn_effective_plan_price(t.actual_price_inr, t.current_price_inr, sp.discount_expires_at)::float8,
                        'discount_pct_inr', public.fn_compute_discount_pct(t.actual_price_inr, public.fn_effective_plan_price(t.actual_price_inr, t.current_price_inr, sp.discount_expires_at))::float8,
                        'actual_price_usd', t.actual_price_usd::float8,
                        'current_price_usd', public.fn_effective_plan_price(t.actual_price_usd, t.current_price_usd, sp.discount_expires_at)::float8,
                        'discount_pct_usd', public.fn_compute_discount_pct(t.actual_price_usd, public.fn_effective_plan_price(t.actual_price_usd, t.current_price_usd, sp.discount_expires_at))::float8,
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
            )) ORDER BY COALESCE(sp.sort_order, 10) ASC, COALESCE(sp.current_price_inr, sp.current_price, sp.price_per_year, 0) ASC)
            FROM public.subscription_plans sp
            WHERE COALESCE(sp.plan_type, 'erp') <> 'legacy_institute'
              AND (p_include_inactive OR (sp.is_active = TRUE AND (sp.expires_at IS NULL OR sp.expires_at > NOW())))
        ), '[]'::jsonb),
        'fx_rates', public.fn_platform_list_fx_rates(),
        'versions', COALESCE((
            SELECT jsonb_agg(row_to_json(v))
            FROM (
                SELECT id::text AS id, plan_id::text AS plan_id, plan_code, version_number, snapshot, change_summary, created_at
                FROM public.partner_plan_versions
                ORDER BY created_at DESC
                LIMIT 100
            ) v
        ), '[]'::jsonb)
    );
END;
$$;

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
    v_market TEXT := CASE
        WHEN LOWER(COALESCE(p_payload ->> 'market_region', '')) IN ('india', 'international', 'all') THEN LOWER(p_payload ->> 'market_region')
        ELSE 'all'
    END;
    v_currency TEXT := UPPER(COALESCE(NULLIF(BTRIM(p_payload ->> 'currency'), ''), CASE WHEN v_market = 'international' THEN 'USD' ELSE 'INR' END));
    v_country_code TEXT := NULLIF(UPPER(BTRIM(COALESCE(p_payload ->> 'country_code', ''))), '');
    v_country_name TEXT := NULLIF(BTRIM(COALESCE(p_payload ->> 'country_name', '')), '');
    v_act_inr NUMERIC(12,2) := GREATEST(COALESCE((p_payload ->> 'actual_price_inr')::numeric, (p_payload ->> 'price_per_year')::numeric, (p_payload ->> 'one_time_fee')::numeric, 0), 0);
    v_cur_inr NUMERIC(12,2) := GREATEST(COALESCE((p_payload ->> 'current_price_inr')::numeric, (p_payload ->> 'price_per_year')::numeric, (p_payload ->> 'annual_fee')::numeric, v_act_inr, 0), 0);
    v_act_usd NUMERIC(12,2) := GREATEST(COALESCE((p_payload ->> 'actual_price_usd')::numeric, 0), 0);
    v_cur_usd NUMERIC(12,2) := GREATEST(COALESCE((p_payload ->> 'current_price_usd')::numeric, 0), 0);
    v_act_pri NUMERIC(12,2) := GREATEST(COALESCE((p_payload ->> 'actual_price')::numeric, CASE WHEN v_currency = 'INR' THEN v_act_inr ELSE v_act_usd END, 0), 0);
    v_cur_pri NUMERIC(12,2) := GREATEST(COALESCE((p_payload ->> 'current_price')::numeric, CASE WHEN v_currency = 'INR' THEN v_cur_inr ELSE v_cur_usd END, v_act_pri, 0), 0);
    v_fx_to_usd NUMERIC(18,8);
    v_fx_to_inr NUMERIC(18,8);
    v_disc_inr NUMERIC(5,2);
    v_disc_usd NUMERIC(5,2);
    v_unlim BOOLEAN := COALESCE((p_payload ->> 'is_unlimited_students')::boolean, FALSE);
    v_max_stu INT := CASE WHEN v_unlim THEN NULL ELSE NULLIF((p_payload ->> 'max_students')::int, 0) END;
    v_has_rev_key BOOLEAN := (p_payload ? 'default_revenue_share_pct');
    v_rev_share NUMERIC(5,2) := CASE
        WHEN v_has_rev_key AND NULLIF(BTRIM(COALESCE(p_payload ->> 'default_revenue_share_pct', '')), '') IS NULL THEN NULL
        WHEN v_has_rev_key THEN NULLIF((p_payload ->> 'default_revenue_share_pct')::numeric, 0)
        ELSE NULL
    END;
    v_expires_at TIMESTAMPTZ := NULLIF(BTRIM(COALESCE(p_payload ->> 'expires_at', '')), '')::timestamptz;
    v_disc_expires_at TIMESTAMPTZ := NULLIF(BTRIM(COALESCE(p_payload ->> 'discount_expires_at', '')), '')::timestamptz;
    v_next_ver INTEGER := 1;
    v_benefits JSONB := COALESCE(p_payload -> 'benefits', p_payload -> 'features', '[]'::jsonb);
    v_cf JSONB;
    v_cf_idx INT := 0;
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
    v_old_code TEXT;
BEGIN
    SELECT id INTO v_profile_id FROM public.profiles WHERE id = p_actor_id OR user_id = p_actor_id::text LIMIT 1;
    IF v_name = '' OR v_code = '' THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Plan name and slug code are required');
    END IF;

    -- Derive missing INR/USD mirrors using DB FX rates when custom currency is supplied
    SELECT COALESCE((inr_per_unit / NULLIF((SELECT inr_per_unit FROM public.subscription_fx_rates WHERE currency_code = 'USD'), 0)), 1.0),
           COALESCE(inr_per_unit, 85.0)
    INTO v_fx_to_usd, v_fx_to_inr
    FROM public.subscription_fx_rates WHERE currency_code = v_currency;
    IF v_fx_to_usd IS NULL THEN v_fx_to_usd := 1.0; END IF;
    IF v_fx_to_inr IS NULL THEN v_fx_to_inr := 85.0; END IF;

    IF v_act_pri = 0 AND v_act_inr > 0 AND v_currency = 'INR' THEN v_act_pri := v_act_inr; END IF;
    IF v_cur_pri = 0 AND v_cur_inr > 0 AND v_currency = 'INR' THEN v_cur_pri := v_cur_inr; END IF;
    IF v_act_inr = 0 AND v_act_pri > 0 THEN v_act_inr := ROUND(v_act_pri * v_fx_to_inr, 2); END IF;
    IF v_cur_inr = 0 AND v_cur_pri > 0 THEN v_cur_inr := ROUND(v_cur_pri * v_fx_to_inr, 2); END IF;
    IF v_act_usd = 0 AND v_act_pri > 0 THEN
        v_act_usd := CASE WHEN v_currency = 'USD' THEN v_act_pri ELSE ROUND(v_act_pri * v_fx_to_usd, 2) END;
    END IF;
    IF v_cur_usd = 0 AND v_cur_pri > 0 THEN
        v_cur_usd := CASE WHEN v_currency = 'USD' THEN v_cur_pri ELSE ROUND(v_cur_pri * v_fx_to_usd, 2) END;
    END IF;

    IF v_cur_pri > v_act_pri AND v_act_pri > 0 THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Current discounted price cannot exceed Actual price');
    END IF;
    IF v_cur_inr > v_act_inr AND v_act_inr > 0 THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Current INR price cannot exceed Actual INR price');
    END IF;
    IF v_cur_usd > v_act_usd AND v_act_usd > 0 THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Current USD price cannot exceed Actual USD price');
    END IF;

    IF v_act_inr = 0 AND v_cur_inr > 0 THEN v_act_inr := v_cur_inr; END IF;
    IF v_act_usd = 0 AND v_cur_usd > 0 THEN v_act_usd := v_cur_usd; END IF;
    IF v_act_pri = 0 AND v_cur_pri > 0 THEN v_act_pri := v_cur_pri; END IF;

    v_disc_inr := public.fn_compute_discount_pct(v_act_inr, v_cur_inr);
    v_disc_usd := public.fn_compute_discount_pct(v_act_usd, v_cur_usd);

    IF v_plan_id IS NULL THEN
        SELECT id INTO v_plan_id FROM public.subscription_plans WHERE LOWER(code) = v_code LIMIT 1;
    END IF;

    IF v_plan_id IS NOT NULL THEN
        SELECT code, COALESCE(version_number, 1) + 1 INTO v_old_code, v_next_ver
        FROM public.subscription_plans WHERE id = v_plan_id;

        UPDATE public.subscription_plans
        SET name = v_name,
            code = v_code,
            plan_type = COALESCE(NULLIF(BTRIM(p_payload ->> 'plan_type'), ''), plan_type, 'partner'),
            program_code = COALESCE(NULLIF(BTRIM(p_payload ->> 'program_code'), ''), program_code, 'edushamiit'),
            plan_tier = COALESCE(NULLIF(BTRIM(p_payload ->> 'plan_tier'), ''), plan_tier, 'standard'),
            billing_model = 'yearly',
            market_region = v_market,
            country_code = v_country_code,
            country_name = v_country_name,
            currency = v_currency,
            actual_price = v_act_pri,
            current_price = v_cur_pri,
            description = COALESCE(p_payload ->> 'description', description),
            actual_price_inr = v_act_inr,
            current_price_inr = v_cur_inr,
            price_per_year = v_cur_inr,
            actual_price_usd = v_act_usd,
            current_price_usd = v_cur_usd,
            discount_percent = v_disc_inr,
            usd_discount_percent = v_disc_usd,
            offer_text = COALESCE(NULLIF(BTRIM(p_payload ->> 'offer_text'), ''), CASE WHEN v_disc_inr > 0 THEN format('Save %s%% Yearly', TRIM(TRAILING '.00' FROM v_disc_inr::text)) ELSE 'Annual License' END),
            tax_rate_pct = COALESCE((p_payload ->> 'tax_rate_pct')::numeric, tax_rate_pct, 18.0),
            default_revenue_share_pct = CASE WHEN v_has_rev_key THEN v_rev_share ELSE default_revenue_share_pct END,
            trial_days = COALESCE((p_payload ->> 'trial_days')::int, trial_days, 14),
            grace_period_days = COALESCE((p_payload ->> 'grace_period_days')::int, grace_period_days, 7),
            max_institutes = COALESCE((p_payload ->> 'max_institutes')::int, max_institutes, 25),
            max_students = CASE WHEN (p_payload ? 'max_students' OR p_payload ? 'is_unlimited_students') THEN v_max_stu ELSE max_students END,
            is_unlimited_students = CASE WHEN (p_payload ? 'is_unlimited_students') THEN v_unlim ELSE COALESCE(is_unlimited_students, FALSE) END,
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
            expires_at = CASE WHEN (p_payload ? 'expires_at') THEN v_expires_at ELSE expires_at END,
            discount_expires_at = CASE WHEN (p_payload ? 'discount_expires_at') THEN v_disc_expires_at ELSE discount_expires_at END,
            version_number = v_next_ver,
            is_recommended = COALESCE((p_payload ->> 'is_recommended')::boolean, is_recommended),
            is_active = CASE
                WHEN (CASE WHEN (p_payload ? 'expires_at') THEN v_expires_at ELSE expires_at END) IS NOT NULL
                 AND (CASE WHEN (p_payload ? 'expires_at') THEN v_expires_at ELSE expires_at END) <= NOW() THEN FALSE
                ELSE COALESCE((p_payload ->> 'is_active')::boolean, is_active)
            END,
            sort_order = COALESCE((p_payload ->> 'sort_order')::int, sort_order, 10),
            updated_by = COALESCE(v_profile_id, updated_by),
            updated_at = NOW()
        WHERE id = v_plan_id
        RETURNING id::text AS id, code, name, version_number, current_price_inr::float8 AS current_price_inr, discount_percent::float8 AS discount_percent
        INTO v_saved;

        -- Cascade renamed plan_code to attached subscriptions / partners / applications
        IF v_old_code IS NOT NULL AND LOWER(v_old_code) <> LOWER(v_code) THEN
            UPDATE public.institute_subscriptions SET plan_code = v_code, updated_at = NOW() WHERE plan_id = v_plan_id OR LOWER(plan_code) = LOWER(v_old_code);
            UPDATE public.institutes SET subscription_tier = v_code, updated_at = NOW() WHERE LOWER(subscription_tier) = LOWER(v_old_code);
            UPDATE public.master_partners SET plan_code = v_code, updated_at = NOW() WHERE LOWER(plan_code) = LOWER(v_old_code);
            UPDATE public.partner_applications SET plan_code = v_code WHERE plan_id = v_plan_id OR LOWER(plan_code) = LOWER(v_old_code);
        END IF;
    ELSE
        v_plan_id := gen_random_uuid();
        INSERT INTO public.subscription_plans (
            id, name, code, plan_type, program_code, plan_tier, billing_model,
            market_region, country_code, country_name, currency, actual_price, current_price,
            description, actual_price_inr, current_price_inr, price_per_year, actual_price_usd, current_price_usd,
            discount_percent, usd_discount_percent, offer_text, tax_rate_pct, default_revenue_share_pct,
            trial_days, grace_period_days, max_institutes, max_students, is_unlimited_students,
            max_teachers, max_users, max_storage_mb, supports_dedicated_zone, exclusive_zone_eligible,
            support_level, training_entitlement, product_access, benefits, features, limits_json,
            expires_at, discount_expires_at,
            version_number, is_recommended, is_active, sort_order, created_by, updated_by
        ) VALUES (
            v_plan_id, v_name, v_code,
            COALESCE(NULLIF(BTRIM(p_payload ->> 'plan_type'), ''), 'partner'),
            COALESCE(NULLIF(BTRIM(p_payload ->> 'program_code'), ''), 'edushamiit'),
            COALESCE(NULLIF(BTRIM(p_payload ->> 'plan_tier'), ''), 'standard'),
            'yearly',
            v_market, v_country_code, v_country_name, v_currency, v_act_pri, v_cur_pri,
            COALESCE(p_payload ->> 'description', ''),
            v_act_inr, v_cur_inr, v_cur_inr, v_act_usd, v_cur_usd,
            v_disc_inr, v_disc_usd,
            COALESCE(NULLIF(BTRIM(p_payload ->> 'offer_text'), ''), CASE WHEN v_disc_inr > 0 THEN format('Save %s%% Yearly', TRIM(TRAILING '.00' FROM v_disc_inr::text)) ELSE 'Annual License' END),
            COALESCE((p_payload ->> 'tax_rate_pct')::numeric, 18.0),
            v_rev_share,
            COALESCE((p_payload ->> 'trial_days')::int, 14),
            COALESCE((p_payload ->> 'grace_period_days')::int, 7),
            COALESCE((p_payload ->> 'max_institutes')::int, 25),
            CASE WHEN v_unlim THEN NULL ELSE COALESCE(v_max_stu, 2000) END,
            v_unlim,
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
            v_expires_at, v_disc_expires_at,
            1,
            COALESCE((p_payload ->> 'is_recommended')::boolean, FALSE),
            CASE WHEN v_expires_at IS NOT NULL AND v_expires_at <= NOW() THEN FALSE ELSE COALESCE((p_payload ->> 'is_active')::boolean, TRUE) END,
            COALESCE((p_payload ->> 'sort_order')::int, 10),
            v_profile_id, v_profile_id
        )
        RETURNING id::text AS id, code, name, version_number, current_price_inr::float8 AS current_price_inr, discount_percent::float8 AS discount_percent
        INTO v_saved;
    END IF;

    -- Sync custom_features rows when custom_features array is supplied, else keep/seed from benefits
    IF (p_payload ? 'custom_features') AND jsonb_typeof(p_payload -> 'custom_features') = 'array' THEN
        DELETE FROM public.subscription_plan_custom_features WHERE plan_id = v_plan_id;
        FOR v_cf IN SELECT * FROM jsonb_array_elements(p_payload -> 'custom_features') LOOP
            v_cf_idx := v_cf_idx + 10;
            IF NULLIF(BTRIM(COALESCE(v_cf ->> 'feature_name', '')), '') IS NOT NULL THEN
                INSERT INTO public.subscription_plan_custom_features (plan_id, feature_name, feature_value, is_included, sort_order)
                VALUES (
                    v_plan_id,
                    BTRIM(v_cf ->> 'feature_name'),
                    NULLIF(BTRIM(COALESCE(v_cf ->> 'feature_value', '')), ''),
                    COALESCE((v_cf ->> 'is_included')::boolean, TRUE),
                    COALESCE((v_cf ->> 'sort_order')::int, v_cf_idx)
                );
            END IF;
        END LOOP;
        PERFORM public.fn_sync_plan_benefits_from_custom_features(v_plan_id);
    ELSIF NOT EXISTS (SELECT 1 FROM public.subscription_plan_custom_features WHERE plan_id = v_plan_id)
      AND jsonb_typeof(v_benefits) = 'array' AND jsonb_array_length(v_benefits) > 0 THEN
        INSERT INTO public.subscription_plan_custom_features (plan_id, feature_name, is_included, sort_order)
        SELECT v_plan_id, BTRIM(b.val), TRUE, (b.ord * 10)::int
        FROM jsonb_array_elements_text(v_benefits) WITH ORDINALITY AS b(val, ord)
        WHERE BTRIM(b.val) <> '';
    END IF;

    -- Sync single canonical capacity tier (or custom tiers if explicitly provided)
    IF (p_payload ? 'student_tiers') AND jsonb_typeof(p_payload -> 'student_tiers') = 'array' AND jsonb_array_length(p_payload -> 'student_tiers') > 0 THEN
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
            v_t_act_usd := GREATEST(COALESCE((v_tier ->> 'actual_price_usd')::numeric, v_act_usd), 0);
            v_t_cur_usd := GREATEST(COALESCE((v_tier ->> 'current_price_usd')::numeric, v_cur_usd), 0);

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
                COALESCE((v_tier ->> 'sort_order')::int, 1),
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
    ELSE
        -- Keep canonical 1-to-1 capacity tier synchronized to this plan's capacity
        DELETE FROM public.subscription_plan_student_tiers WHERE plan_id = v_plan_id;
        INSERT INTO public.subscription_plan_student_tiers (
            plan_id, tier_code, tier_label, max_students, is_unlimited,
            actual_price_inr, current_price_inr, discount_pct_inr,
            actual_price_usd, current_price_usd, discount_pct_usd,
            offer_text, sort_order, is_active
        ) VALUES (
            v_plan_id,
            CASE WHEN v_unlim OR v_max_stu IS NULL THEN 'students_unlimited' ELSE 'students_' || v_max_stu::text END,
            CASE WHEN v_unlim OR v_max_stu IS NULL THEN 'Unlimited Students' ELSE format('Up to %s Students', v_max_stu) END,
            CASE WHEN v_unlim THEN NULL ELSE v_max_stu END,
            v_unlim OR v_max_stu IS NULL,
            v_act_inr, v_cur_inr, v_disc_inr,
            v_act_usd, v_cur_usd, v_disc_usd,
            COALESCE(p_payload ->> 'offer_text', ''), 1, TRUE
        );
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

DROP FUNCTION IF EXISTS public.fn_platform_delete_plan(UUID, BOOLEAN);
DROP FUNCTION IF EXISTS public.fn_platform_delete_plan(UUID, BOOLEAN, UUID);
CREATE OR REPLACE FUNCTION public.fn_platform_delete_plan(
    p_plan_id UUID,
    p_force BOOLEAN DEFAULT FALSE,
    p_reassign_plan_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_plan RECORD;
    v_target RECORD;
    v_sub_cnt INT := 0;
    v_app_cnt INT := 0;
BEGIN
    SELECT id, code, name INTO v_plan FROM public.subscription_plans WHERE id = p_plan_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Plan not found');
    END IF;

    IF p_reassign_plan_id IS NOT NULL THEN
        IF p_reassign_plan_id = p_plan_id THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Cannot reassign plan to itself');
        END IF;
        SELECT id, code, name INTO v_target FROM public.subscription_plans WHERE id = p_reassign_plan_id;
        IF NOT FOUND THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Target replacement plan not found');
        END IF;

        UPDATE public.institute_subscriptions
        SET plan_id = v_target.id, plan_code = v_target.code, updated_at = NOW()
        WHERE plan_id = p_plan_id OR LOWER(plan_code) = LOWER(v_plan.code);

        UPDATE public.partner_applications
        SET plan_id = v_target.id, plan_code = v_target.code, updated_at = NOW()
        WHERE plan_id = p_plan_id OR LOWER(plan_code) = LOWER(v_plan.code);

        UPDATE public.subscription_invoices SET plan_id = v_target.id WHERE plan_id = p_plan_id;
    ELSE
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
                'error', format('Plan "%s" is attached to %s active subscription(s) and %s application(s). Reassign them or use Force Delete.', v_plan.code, v_sub_cnt, v_app_cnt)
            );
        END IF;

        UPDATE public.partner_applications SET plan_id = NULL WHERE plan_id = p_plan_id;
        UPDATE public.subscription_invoices SET plan_id = NULL WHERE plan_id = p_plan_id;
        IF COALESCE(p_force, FALSE) THEN
            DELETE FROM public.institute_subscriptions WHERE plan_id = p_plan_id;
        ELSE
            UPDATE public.institute_subscriptions SET plan_id = NULL WHERE plan_id = p_plan_id;
        END IF;
    END IF;

    DELETE FROM public.partner_plan_versions WHERE plan_id = p_plan_id;
    DELETE FROM public.subscription_plans WHERE id = p_plan_id;

    RETURN jsonb_build_object('success', TRUE, 'plan_id', p_plan_id::text, 'plan_code', v_plan.code);
END;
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
    SELECT public.fn_platform_delete_plan(p_plan_id, p_force, NULL);
$$;

-- ---------------------------------------------------------------------------
-- 7. Updated Subscriptions List (Dynamic plan_name join, optional rev share)
-- ---------------------------------------------------------------------------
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
    v_plan_bundle := public.fn_platform_list_plans(TRUE);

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
    LEFT JOIN LATERAL (
        SELECT * FROM public.subscription_plans p
        WHERE p.id = ss.plan_id OR LOWER(p.code) = LOWER(ss.plan_code)
        ORDER BY (p.id = ss.plan_id) DESC
        LIMIT 1
    ) sp ON TRUE
    WHERE s.id <> '00000000-0000-0000-0000-000000000001'::uuid;

    RETURN jsonb_build_object(
        'kpis', jsonb_build_object(
            'arr_inr', v_arr,
            'mrr_inr', ROUND(v_arr / 12.0, 2),
            'total_subscriptions', v_total_subs,
            'active_count', v_active_cnt,
            'trial_count', v_trial_cnt,
            'grace_period_count', v_grace_cnt,
            'trials_expiring_7d', v_expiring_7d,
            'active_plans_count', (SELECT COUNT(*) FROM public.subscription_plans WHERE is_active = TRUE AND (expires_at IS NULL OR expires_at > NOW()) AND COALESCE(plan_type, 'erp') <> 'legacy_institute'),
            'active_coupons_count', (SELECT COUNT(*) FROM public.subscription_coupons WHERE is_active = TRUE AND (valid_until IS NULL OR valid_until > NOW()))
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
                'plan_id', COALESCE(ss.plan_id::text, sp.id::text),
                'plan_code', COALESCE(sp.code, ss.plan_code),
                'plan_name', COALESCE(sp.name, INITCAP(REPLACE(ss.plan_code, '_', ' '))),
                'plan_is_active', COALESCE(sp.is_active AND (sp.expires_at IS NULL OR sp.expires_at > NOW()), FALSE),
                'student_tier_code', COALESCE(ss.student_tier_code, CASE WHEN COALESCE(sp.is_unlimited_students, FALSE) OR sp.max_students IS NULL THEN 'students_unlimited' ELSE 'students_' || sp.max_students::text END),
                'billing_cycle', CASE WHEN LOWER(ss.billing_cycle) = 'trial' THEN 'trial' ELSE 'yearly' END,
                'status', ss.status,
                'unit_price', COALESCE(NULLIF(ss.unit_price, 0), sp.current_price_inr, sp.price_per_year, 0)::float8,
                'revenue_share_pct', COALESCE(mp.revenue_share_pct, sp.default_revenue_share_pct)::float8,
                'currency', COALESCE(NULLIF(ss.currency, ''), sp.currency, 'INR'),
                'region_market', COALESCE(NULLIF(ss.region_market, ''), sp.market_region, 'india'),
                'trial_ends_at', ss.trial_ends_at,
                'current_period_start', ss.current_period_start,
                'current_period_end', ss.current_period_end,
                'grace_period_days', ss.grace_period_days,
                'grace_period_ends_at', ss.grace_period_ends_at,
                'auto_renew', ss.auto_renew,
                'max_institutes_quota', COALESCE(mp.max_institutes_quota, sp.max_institutes, 25),
                'institutes_count_reported', COALESCE(mp.institutes_count_reported, 0),
                'max_students', COALESCE(ss.max_students_quota, mp.max_students_quota, sp.max_students),
                'is_unlimited_students', COALESCE(sp.is_unlimited_students, FALSE) OR (ss.max_students_quota IS NULL AND mp.max_students_quota IS NULL AND sp.max_students IS NULL),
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
                CASE WHEN v_sd = 'ASC' AND v_sb = 'current_period_end' THEN ss.current_period_end END ASC NULLS LAST,
                CASE WHEN v_sd = 'DESC' AND v_sb = 'current_period_end' THEN ss.current_period_end END DESC NULLS LAST,
                ss.updated_at DESC
            )
            FROM public.institute_subscriptions ss
            JOIN public.institutes s ON s.id = ss.institute_id AND s.deleted_at IS NULL
            LEFT JOIN public.master_partners mp ON mp.id = s.id AND mp.deleted_at IS NULL
            LEFT JOIN LATERAL (
                SELECT * FROM public.subscription_plans p
                WHERE p.id = ss.plan_id OR LOWER(p.code) = LOWER(ss.plan_code)
                ORDER BY (p.id = ss.plan_id) DESC
                LIMIT 1
            ) sp ON TRUE
            WHERE s.id <> '00000000-0000-0000-0000-000000000001'::uuid
              AND (NULLIF(BTRIM(COALESCE(p_search, '')), '') IS NULL OR COALESCE(mp.company_name, s.name) ILIKE '%' || BTRIM(p_search) || '%' OR COALESCE(mp.owner_email, s.owner_email) ILIKE '%' || BTRIM(p_search) || '%' OR ss.plan_code ILIKE '%' || BTRIM(p_search) || '%')
              AND (NULLIF(LOWER(BTRIM(COALESCE(p_status, ''))), '') IS NULL OR LOWER(ss.status) = LOWER(BTRIM(p_status)))
              AND (NULLIF(LOWER(BTRIM(COALESCE(p_plan_code, ''))), '') IS NULL OR LOWER(COALESCE(sp.code, ss.plan_code)) = LOWER(BTRIM(p_plan_code)))
              AND (NULLIF(LOWER(BTRIM(COALESCE(p_cycle, ''))), '') IS NULL OR LOWER(ss.billing_cycle) = LOWER(BTRIM(p_cycle)))
        ), '[]'::jsonb),
        'plans', v_plan_bundle -> 'plans',
        'fx_rates', COALESCE(v_plan_bundle -> 'fx_rates', '[]'::jsonb),
        'versions', COALESCE(v_plan_bundle -> 'versions', '[]'::jsonb)
    );
END;
$$;

-- ---------------------------------------------------------------------------
-- 8. Public & Onboarding Plan Catalog + Pricing SPs
--    (Region/Country filtering, deadline enforcement, optional rev share)
-- ---------------------------------------------------------------------------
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
            COALESCE(sp.market_region, 'all') AS market_region,
            sp.country_code,
            sp.country_name,
            COALESCE(sp.currency, 'INR') AS currency,
            sp.default_revenue_share_pct::float8 AS revenue_share_pct,
            sp.max_institutes,
            sp.max_students,
            COALESCE(sp.is_unlimited_students, FALSE) OR sp.max_students IS NULL AS is_unlimited_students,
            CASE
                WHEN COALESCE(sp.is_unlimited_students, FALSE) OR sp.max_students IS NULL THEN 'Unlimited Students'
                ELSE format('Up to %s Students', sp.max_students)
            END AS capacity_label,
            COALESCE(sp.supports_dedicated_zone, TRUE) AS supports_dedicated_zone,
            COALESCE(sp.exclusive_zone_eligible, FALSE) AS exclusive_zone_eligible,
            COALESCE(sp.support_level, 'Priority Support') AS support_level,
            COALESCE(sp.training_entitlement, 'Partner Academy') AS training_entitlement,
            COALESCE(sp.product_access, '["edushamiit_erp"]'::jsonb) AS product_access,
            COALESCE(sp.benefits, sp.features, '[]'::jsonb) AS benefits,
            COALESCE(sp.features, sp.benefits, '[]'::jsonb) AS features,
            public.fn_platform_list_plan_features(sp.id) AS custom_features,
            COALESCE(sp.limits_json, '{}'::jsonb) AS limits_json,
            COALESCE(sp.version_number, 1) AS version_number,
            COALESCE(sp.is_recommended, FALSE) AS is_recommended,
            CASE
                WHEN sp.discount_expires_at IS NOT NULL AND sp.discount_expires_at <= NOW() THEN ''
                ELSE COALESCE(sp.offer_text, '')
            END AS offer_text,
            sp.expires_at,
            sp.discount_expires_at,
            public.fn_compute_discount_pct(
                sp.actual_price_inr,
                public.fn_effective_plan_price(sp.actual_price_inr, COALESCE(NULLIF(sp.current_price_inr, 0), sp.price_per_year), sp.discount_expires_at)
            )::float8 AS india_discount_pct,
            public.fn_compute_discount_pct(
                CASE WHEN COALESCE(sp.currency, 'INR') NOT IN ('INR') THEN COALESCE(NULLIF(sp.actual_price, 0), sp.actual_price_usd) ELSE sp.actual_price_usd END,
                public.fn_effective_plan_price(
                    CASE WHEN COALESCE(sp.currency, 'INR') NOT IN ('INR') THEN COALESCE(NULLIF(sp.actual_price, 0), sp.actual_price_usd) ELSE sp.actual_price_usd END,
                    CASE WHEN COALESCE(sp.currency, 'INR') NOT IN ('INR') THEN COALESCE(NULLIF(sp.current_price, 0), sp.current_price_usd) ELSE sp.current_price_usd END,
                    sp.discount_expires_at
                )
            )::float8 AS international_discount_pct,
            CASE
                WHEN LOWER(COALESCE(p_region, 'india')) = 'international' THEN
                    public.fn_compute_discount_pct(
                        CASE WHEN COALESCE(sp.currency, 'INR') NOT IN ('INR') THEN COALESCE(NULLIF(sp.actual_price, 0), sp.actual_price_usd) ELSE sp.actual_price_usd END,
                        public.fn_effective_plan_price(
                            CASE WHEN COALESCE(sp.currency, 'INR') NOT IN ('INR') THEN COALESCE(NULLIF(sp.actual_price, 0), sp.actual_price_usd) ELSE sp.actual_price_usd END,
                            CASE WHEN COALESCE(sp.currency, 'INR') NOT IN ('INR') THEN COALESCE(NULLIF(sp.current_price, 0), sp.current_price_usd) ELSE sp.current_price_usd END,
                            sp.discount_expires_at
                        )
                    )::float8
                ELSE
                    public.fn_compute_discount_pct(
                        sp.actual_price_inr,
                        public.fn_effective_plan_price(sp.actual_price_inr, COALESCE(NULLIF(sp.current_price_inr, 0), sp.price_per_year), sp.discount_expires_at)
                    )::float8
            END AS discount_percent,
            COALESCE((
                SELECT jsonb_agg(jsonb_build_object(
                    'tier_code', t.tier_code,
                    'tier_label', t.tier_label,
                    'max_students', t.max_students,
                    'is_unlimited', t.is_unlimited,
                    'india_discount_pct', public.fn_compute_discount_pct(t.actual_price_inr, public.fn_effective_plan_price(t.actual_price_inr, t.current_price_inr, sp.discount_expires_at))::float8,
                    'international_discount_pct', public.fn_compute_discount_pct(t.actual_price_usd, public.fn_effective_plan_price(t.actual_price_usd, t.current_price_usd, sp.discount_expires_at))::float8,
                    'discount_pct', CASE
                        WHEN LOWER(COALESCE(p_region, 'india')) = 'international'
                            THEN public.fn_compute_discount_pct(t.actual_price_usd, public.fn_effective_plan_price(t.actual_price_usd, t.current_price_usd, sp.discount_expires_at))::float8
                        ELSE public.fn_compute_discount_pct(t.actual_price_inr, public.fn_effective_plan_price(t.actual_price_inr, t.current_price_inr, sp.discount_expires_at))::float8
                    END,
                    'offer_text', COALESCE(t.offer_text, '')
                ) ORDER BY t.sort_order ASC, COALESCE(t.max_students, 999999999) ASC)
                FROM public.subscription_plan_student_tiers t
                WHERE t.plan_id = sp.id AND t.is_active = TRUE
            ), '[]'::jsonb) AS student_tiers
        FROM public.subscription_plans sp
        WHERE sp.is_active = TRUE
          AND (sp.expires_at IS NULL OR sp.expires_at > NOW())
          AND COALESCE(sp.plan_type, 'erp') IN ('partner', 'erp')
          AND (
              LOWER(COALESCE(p_region, 'all')) = 'all'
              OR COALESCE(sp.market_region, 'all') IN ('all', LOWER(BTRIM(p_region)))
          )
        ORDER BY COALESCE(sp.sort_order, 10) ASC, COALESCE(sp.current_price_inr, sp.current_price, sp.price_per_year, 0) ASC
    ) q;
$$;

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
            COALESCE(sp.market_region, 'all') AS market_region,
            sp.country_code,
            sp.country_name,
            COALESCE(sp.currency, 'INR') AS currency,
            COALESCE(sp.tax_rate_pct, 18.0)::float8 AS tax_rate_pct,
            sp.default_revenue_share_pct::float8 AS revenue_share_pct,
            sp.max_institutes,
            sp.max_students,
            COALESCE(sp.is_unlimited_students, FALSE) OR sp.max_students IS NULL AS is_unlimited_students,
            CASE
                WHEN COALESCE(sp.is_unlimited_students, FALSE) OR sp.max_students IS NULL THEN 'Unlimited Students'
                ELSE format('Up to %s Students', sp.max_students)
            END AS capacity_label,
            COALESCE(sp.supports_dedicated_zone, TRUE) AS supports_dedicated_zone,
            COALESCE(sp.exclusive_zone_eligible, FALSE) AS exclusive_zone_eligible,
            COALESCE(sp.support_level, 'Priority Support') AS support_level,
            COALESCE(sp.training_entitlement, 'Partner Academy') AS training_entitlement,
            COALESCE(sp.benefits, sp.features, '[]'::jsonb) AS benefits,
            public.fn_platform_list_plan_features(sp.id) AS custom_features,
            COALESCE(sp.version_number, 1) AS version_number,
            COALESCE(sp.is_recommended, FALSE) AS is_recommended,
            CASE
                WHEN sp.discount_expires_at IS NOT NULL AND sp.discount_expires_at <= NOW() THEN ''
                ELSE COALESCE(sp.offer_text, '')
            END AS offer_text,
            sp.expires_at,
            sp.discount_expires_at,
            (sp.discount_expires_at IS NOT NULL AND sp.discount_expires_at <= NOW()) AS is_discount_expired,
            COALESCE(NULLIF(sp.actual_price, 0), sp.actual_price_inr, 0)::float8 AS actual_price,
            public.fn_effective_plan_price(
                COALESCE(NULLIF(sp.actual_price, 0), sp.actual_price_inr, 0),
                COALESCE(NULLIF(sp.current_price, 0), sp.current_price_inr, sp.price_per_year, 0),
                sp.discount_expires_at
            )::float8 AS current_price,
            COALESCE(sp.actual_price_inr, 0)::float8 AS actual_price_inr,
            public.fn_effective_plan_price(sp.actual_price_inr, COALESCE(NULLIF(sp.current_price_inr, 0), sp.price_per_year), sp.discount_expires_at)::float8 AS current_price_inr,
            COALESCE(sp.actual_price_usd, 0)::float8 AS actual_price_usd,
            public.fn_effective_plan_price(sp.actual_price_usd, sp.current_price_usd, sp.discount_expires_at)::float8 AS current_price_usd,
            public.fn_compute_discount_pct(sp.actual_price_inr, public.fn_effective_plan_price(sp.actual_price_inr, COALESCE(NULLIF(sp.current_price_inr, 0), sp.price_per_year), sp.discount_expires_at))::float8 AS india_discount_pct,
            public.fn_compute_discount_pct(
                CASE WHEN COALESCE(sp.currency, 'INR') NOT IN ('INR') THEN COALESCE(NULLIF(sp.actual_price, 0), sp.actual_price_usd) ELSE sp.actual_price_usd END,
                public.fn_effective_plan_price(
                    CASE WHEN COALESCE(sp.currency, 'INR') NOT IN ('INR') THEN COALESCE(NULLIF(sp.actual_price, 0), sp.actual_price_usd) ELSE sp.actual_price_usd END,
                    CASE WHEN COALESCE(sp.currency, 'INR') NOT IN ('INR') THEN COALESCE(NULLIF(sp.current_price, 0), sp.current_price_usd) ELSE sp.current_price_usd END,
                    sp.discount_expires_at
                )
            )::float8 AS international_discount_pct,
            COALESCE((
                SELECT jsonb_agg(jsonb_build_object(
                    'id', t.id::text,
                    'tier_code', t.tier_code,
                    'tier_label', t.tier_label,
                    'max_students', t.max_students,
                    'is_unlimited', t.is_unlimited,
                    'actual_price_inr', t.actual_price_inr::float8,
                    'current_price_inr', public.fn_effective_plan_price(t.actual_price_inr, t.current_price_inr, sp.discount_expires_at)::float8,
                    'discount_pct_inr', public.fn_compute_discount_pct(t.actual_price_inr, public.fn_effective_plan_price(t.actual_price_inr, t.current_price_inr, sp.discount_expires_at))::float8,
                    'actual_price_usd', t.actual_price_usd::float8,
                    'current_price_usd', public.fn_effective_plan_price(t.actual_price_usd, t.current_price_usd, sp.discount_expires_at)::float8,
                    'discount_pct_usd', public.fn_compute_discount_pct(t.actual_price_usd, public.fn_effective_plan_price(t.actual_price_usd, t.current_price_usd, sp.discount_expires_at))::float8,
                    'offer_text', COALESCE(t.offer_text, '')
                ) ORDER BY t.sort_order ASC, COALESCE(t.max_students, 999999999) ASC)
                FROM public.subscription_plan_student_tiers t
                WHERE t.plan_id = sp.id AND t.is_active = TRUE
            ), '[]'::jsonb) AS student_tiers
        FROM public.subscription_plans sp
        WHERE sp.is_active = TRUE
          AND (sp.expires_at IS NULL OR sp.expires_at > NOW())
          AND COALESCE(sp.plan_type, 'erp') IN ('partner', 'erp')
          AND (
              LOWER(COALESCE(p_region_market, 'all')) = 'all'
              OR COALESCE(sp.market_region, 'all') IN ('all', LOWER(BTRIM(p_region_market)))
          )
        ORDER BY COALESCE(sp.sort_order, 10) ASC, COALESCE(sp.current_price_inr, sp.current_price, sp.price_per_year, 0) ASC
    ) q;
$$;

DROP FUNCTION IF EXISTS public.fn_validate_and_calculate_partner_pricing(TEXT, TEXT, TEXT, UUID, TEXT, BOOLEAN, TEXT, TEXT);
DROP FUNCTION IF EXISTS public.fn_validate_and_calculate_partner_pricing(TEXT, TEXT, TEXT, UUID, BOOLEAN, TEXT, TEXT, TEXT);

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
    v_region TEXT := CASE WHEN LOWER(COALESCE(p_region_market, 'india')) = 'international' OR LOWER(COALESCE(p_zone_type, 'domestic')) = 'international' THEN 'international' ELSE 'india' END;
    v_currency TEXT := 'INR';
    v_actual NUMERIC(12,2) := 0;
    v_current NUMERIC(12,2) := 0;
    v_plan_disc NUMERIC(12,2) := 0;
    v_plan_disc_pct NUMERIC(5,2) := 0;
    v_surcharge NUMERIC(12,2) := 0;
    v_fx_inr_to_curr NUMERIC(18,8) := 1.0;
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
    v_disc_expired BOOLEAN := FALSE;
BEGIN
    SELECT * INTO v_plan
    FROM public.subscription_plans
    WHERE LOWER(code) = LOWER(BTRIM(COALESCE(p_plan_code, '')))
      AND is_active = TRUE
      AND (expires_at IS NULL OR expires_at > NOW())
    LIMIT 1;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', format('Active partner plan "%s" not found or has expired', COALESCE(p_plan_code, '')));
    END IF;

    v_disc_expired := (v_plan.discount_expires_at IS NOT NULL AND v_plan.discount_expires_at <= NOW());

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

    IF v_region = 'international' THEN
        v_currency := CASE
            WHEN UPPER(COALESCE(v_plan.currency, 'USD')) NOT IN ('INR', '') THEN UPPER(v_plan.currency)
            ELSE 'USD'
        END;
    ELSE
        v_currency := 'INR';
    END IF;

    IF v_region = 'international' THEN
        IF UPPER(COALESCE(v_plan.currency, 'INR')) NOT IN ('INR', '') AND COALESCE(v_plan.actual_price, 0) > 0 THEN
            v_actual := COALESCE(v_plan.actual_price, v_plan.current_price, 0);
            v_current := COALESCE(v_plan.current_price, v_actual, 0);
        ELSIF v_has_tier AND COALESCE(v_tier.actual_price_usd, 0) > 0 THEN
            v_actual := COALESCE(v_tier.actual_price_usd, v_tier.current_price_usd, 0);
            v_current := COALESCE(v_tier.current_price_usd, v_actual, 0);
        ELSE
            v_actual := COALESCE(v_plan.actual_price_usd, v_plan.current_price_usd, 0);
            v_current := COALESCE(v_plan.current_price_usd, v_actual, 0);
        END IF;
    ELSE
        IF v_has_tier AND COALESCE(v_tier.actual_price_inr, 0) > 0 THEN
            v_actual := COALESCE(v_tier.actual_price_inr, v_tier.current_price_inr, 0);
            v_current := COALESCE(v_tier.current_price_inr, v_actual, 0);
        ELSE
            v_actual := COALESCE(v_plan.actual_price_inr, v_plan.current_price_inr, v_plan.price_per_year, 0);
            v_current := COALESCE(v_plan.current_price_inr, v_plan.price_per_year, v_actual, 0);
        END IF;
    END IF;

    -- Revert to real price automatically when discount deadline has passed
    IF v_disc_expired THEN
        v_current := v_actual;
    END IF;

    IF v_actual < v_current THEN v_actual := v_current; END IF;
    v_plan_disc := ROUND(GREATEST(v_actual - v_current, 0), 2);
    v_plan_disc_pct := public.fn_compute_discount_pct(v_actual, v_current);

    SELECT COALESCE((public.fn_platform_get_fx_rate('INR', v_currency) ->> 'rate')::numeric, 0.01176) INTO v_fx_inr_to_curr;

    IF COALESCE(p_wants_dedicated_zone, FALSE) THEN
        IF p_zone_id IS NOT NULL THEN
            SELECT COALESCE(zone_surcharge, 0)::numeric(12,2) INTO v_surcharge
            FROM public.partner_zones WHERE id = p_zone_id LIMIT 1;
        END IF;
        IF COALESCE(v_surcharge, 0) = 0 AND v_region = 'international' THEN
            v_surcharge := ROUND(25000.0 * v_fx_inr_to_curr, 2);
        ELSIF v_region = 'international' AND COALESCE(v_surcharge, 0) > 1000 THEN
            v_surcharge := ROUND(v_surcharge * v_fx_inr_to_curr, 2);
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
        'country_code', v_plan.country_code,
        'country_name', v_plan.country_name,
        'currency', v_currency,
        'discount_expired', v_disc_expired,
        'discount_expires_at', v_plan.discount_expires_at,
        'expires_at', v_plan.expires_at,
        'revenue_share_pct', v_plan.default_revenue_share_pct::float8,
        'student_tier_code', CASE
            WHEN v_has_tier THEN v_tier.tier_code
            WHEN COALESCE(v_plan.is_unlimited_students, FALSE) OR v_plan.max_students IS NULL THEN 'students_unlimited'
            ELSE 'students_' || v_plan.max_students::text
        END,
        'student_tier_label', CASE
            WHEN COALESCE(v_plan.is_unlimited_students, FALSE) OR v_plan.max_students IS NULL THEN 'Unlimited Students'
            ELSE format('Up to %s Students', COALESCE(v_plan.max_students, v_tier.max_students, 2000))
        END,
        'max_students_selected', CASE WHEN COALESCE(v_plan.is_unlimited_students, FALSE) THEN NULL ELSE COALESCE(v_plan.max_students, v_tier.max_students) END,
        'is_unlimited_students', COALESCE(v_plan.is_unlimited_students, FALSE) OR v_plan.max_students IS NULL,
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
        'benefits', COALESCE(v_plan.benefits, v_plan.features, '[]'::jsonb),
        'custom_features', public.fn_platform_list_plan_features(v_plan.id)
    );
END;
$$;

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
                'currency', COALESCE(sp.currency, 'INR'),
                'actual_price_inr', COALESCE(sp.actual_price_inr, 0)::float8,
                'current_price_inr', public.fn_effective_plan_price(sp.actual_price_inr, COALESCE(NULLIF(sp.current_price_inr, 0), sp.price_per_year), sp.discount_expires_at)::float8,
                'actual_price_usd', COALESCE(sp.actual_price_usd, 0)::float8,
                'current_price_usd', public.fn_effective_plan_price(sp.actual_price_usd, sp.current_price_usd, sp.discount_expires_at)::float8,
                'discount_percent', public.fn_compute_discount_pct(sp.actual_price_inr, public.fn_effective_plan_price(sp.actual_price_inr, COALESCE(NULLIF(sp.current_price_inr, 0), sp.price_per_year), sp.discount_expires_at))::float8,
                'default_revenue_share_pct', sp.default_revenue_share_pct::float8,
                'max_institutes', sp.max_institutes,
                'max_students', sp.max_students,
                'is_unlimited_students', COALESCE(sp.is_unlimited_students, FALSE) OR sp.max_students IS NULL,
                'features', COALESCE(sp.features, '[]'::jsonb),
                'custom_features', public.fn_platform_list_plan_features(sp.id),
                'expires_at', sp.expires_at,
                'discount_expires_at', sp.discount_expires_at,
                'is_active', sp.is_active AND (sp.expires_at IS NULL OR sp.expires_at > NOW())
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
                'currency', COALESCE(sp.currency, 'INR'),
                'actual_price_inr', COALESCE(sp.actual_price_inr, 0)::float8,
                'current_price_inr', public.fn_effective_plan_price(sp.actual_price_inr, COALESCE(NULLIF(sp.current_price_inr, 0), sp.price_per_year), sp.discount_expires_at)::float8,
                'default_revenue_share_pct', sp.default_revenue_share_pct::float8,
                'max_institutes', sp.max_institutes,
                'max_students', sp.max_students,
                'is_unlimited_students', COALESCE(sp.is_unlimited_students, FALSE) OR sp.max_students IS NULL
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

COMMIT;
