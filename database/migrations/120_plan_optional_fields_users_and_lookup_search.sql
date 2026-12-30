-- =============================================================================
-- Migration 120: Optional Plan Quotas/Fields, Users Capacity Labels,
--                Lookup-Driven Plan Categories (PLAN_TYPE), & Lookup Value Search
-- =============================================================================

BEGIN;

-- ---------------------------------------------------------------------------
-- 1. Make optional plan quota / commercial columns nullable & default-free
-- ---------------------------------------------------------------------------
ALTER TABLE public.subscription_plans
    ALTER COLUMN max_institutes DROP NOT NULL,
    ALTER COLUMN max_institutes DROP DEFAULT,
    ALTER COLUMN max_students DROP NOT NULL,
    ALTER COLUMN max_students DROP DEFAULT,
    ALTER COLUMN max_users DROP NOT NULL,
    ALTER COLUMN max_users DROP DEFAULT,
    ALTER COLUMN max_teachers DROP NOT NULL,
    ALTER COLUMN max_teachers DROP DEFAULT,
    ALTER COLUMN max_storage_mb DROP NOT NULL,
    ALTER COLUMN max_storage_mb DROP DEFAULT,
    ALTER COLUMN trial_days DROP NOT NULL,
    ALTER COLUMN trial_days DROP DEFAULT,
    ALTER COLUMN grace_period_days DROP NOT NULL,
    ALTER COLUMN grace_period_days DROP DEFAULT,
    ALTER COLUMN tax_rate_pct DROP NOT NULL,
    ALTER COLUMN tax_rate_pct DROP DEFAULT,
    ALTER COLUMN default_revenue_share_pct DROP NOT NULL,
    ALTER COLUMN default_revenue_share_pct DROP DEFAULT,
    ALTER COLUMN support_level DROP NOT NULL,
    ALTER COLUMN support_level DROP DEFAULT,
    ALTER COLUMN training_entitlement DROP NOT NULL,
    ALTER COLUMN training_entitlement DROP DEFAULT;

-- Keep max_users aligned cleanly with max_students on default seeded plans
UPDATE public.subscription_plans
SET
    max_users = CASE
        WHEN COALESCE(is_unlimited_students, FALSE) OR max_students IS NULL THEN NULL
        ELSE max_students
    END,
    updated_at = NOW()
WHERE COALESCE(plan_type, 'partner') <> 'legacy_institute';

-- Sync student tier labels to say "Users" for default seeded plans
UPDATE public.subscription_plan_student_tiers t
SET
    tier_label = CASE
        WHEN COALESCE(t.is_unlimited, FALSE) OR t.max_students IS NULL THEN 'Unlimited Users'
        ELSE format('Up to %s Users', t.max_students)
    END,
    updated_at = NOW()
WHERE t.plan_id IN (
    SELECT id FROM public.subscription_plans
    WHERE COALESCE(plan_type, 'partner') <> 'legacy_institute'
);

-- ---------------------------------------------------------------------------
-- 2. Seed Partner Plan Category in Lookup Key Value System (PLAN_TYPE)
-- ---------------------------------------------------------------------------
INSERT INTO public.platform_lookup_keys (key_code, key_name, description, is_system, status, key_type, icon)
VALUES ('PLAN_TYPE', 'Subscription Plan Category', 'Categories available when creating or filtering platform subscription and partner plans', TRUE, 'ACTIVE', 'SYSTEM', 'layers_outlined')
ON CONFLICT (key_code) DO UPDATE SET
    deleted_at = NULL,
    status = 'ACTIVE',
    updated_at = NOW();

INSERT INTO public.platform_lookup_values (lookup_key_id, value_code, value_name, description, sort_order, status)
SELECT
    k.id, v.vc, v.vn, v.vd, v.so, 'ACTIVE'
FROM public.platform_lookup_keys k
CROSS JOIN (VALUES
    ('partner', 'Partner Plan', 'Yearly B2B partner & reseller licensing plans', 10),
    ('erp', 'ERP Subscription', 'Direct campus ERP subscription plans', 20),
    ('mail', 'Mail Server Subscription', 'Custom domain email & workspace add-on plans', 30)
) AS v(vc, vn, vd, so)
WHERE k.key_code = 'PLAN_TYPE'
ON CONFLICT (lookup_key_id, value_code) DO UPDATE SET
    value_name = COALESCE(NULLIF(BTRIM(public.platform_lookup_values.value_name), ''), EXCLUDED.value_name),
    deleted_at = NULL,
    updated_at = NOW();

-- ---------------------------------------------------------------------------
-- 3. Upgrade fn_platform_upsert_plan_v2:
--    - Explicit blank/null optional fields stay NULL (no forced fallbacks)
--    - Syncs max_users & max_students consistently as Users Capacity
-- ---------------------------------------------------------------------------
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
    v_act_inr NUMERIC(12,2) := GREATEST(COALESCE((NULLIF(BTRIM(COALESCE(p_payload ->> 'actual_price_inr', '')), ''))::numeric, (NULLIF(BTRIM(COALESCE(p_payload ->> 'price_per_year', '')), ''))::numeric, (NULLIF(BTRIM(COALESCE(p_payload ->> 'one_time_fee', '')), ''))::numeric, 0), 0);
    v_cur_inr NUMERIC(12,2) := GREATEST(COALESCE((NULLIF(BTRIM(COALESCE(p_payload ->> 'current_price_inr', '')), ''))::numeric, (NULLIF(BTRIM(COALESCE(p_payload ->> 'price_per_year', '')), ''))::numeric, (NULLIF(BTRIM(COALESCE(p_payload ->> 'annual_fee', '')), ''))::numeric, v_act_inr, 0), 0);
    v_act_usd NUMERIC(12,2) := GREATEST(COALESCE((NULLIF(BTRIM(COALESCE(p_payload ->> 'actual_price_usd', '')), ''))::numeric, 0), 0);
    v_cur_usd NUMERIC(12,2) := GREATEST(COALESCE((NULLIF(BTRIM(COALESCE(p_payload ->> 'current_price_usd', '')), ''))::numeric, 0), 0);
    v_act_pri NUMERIC(12,2) := GREATEST(COALESCE((NULLIF(BTRIM(COALESCE(p_payload ->> 'actual_price', '')), ''))::numeric, CASE WHEN v_currency = 'INR' THEN v_act_inr ELSE v_act_usd END, 0), 0);
    v_cur_pri NUMERIC(12,2) := GREATEST(COALESCE((NULLIF(BTRIM(COALESCE(p_payload ->> 'current_price', '')), ''))::numeric, CASE WHEN v_currency = 'INR' THEN v_cur_inr ELSE v_cur_usd END, v_act_pri, 0), 0);
    v_fx_to_usd NUMERIC(18,8);
    v_fx_to_inr NUMERIC(18,8);
    v_disc_inr NUMERIC(5,2);
    v_disc_usd NUMERIC(5,2);
    v_unlim BOOLEAN := COALESCE((p_payload ->> 'is_unlimited_students')::boolean, FALSE);

    v_has_users_key BOOLEAN := (p_payload ? 'max_users' OR p_payload ? 'max_students' OR p_payload ? 'is_unlimited_students');
    v_raw_users_txt TEXT := COALESCE(NULLIF(BTRIM(COALESCE(p_payload ->> 'max_users', '')), ''), NULLIF(BTRIM(COALESCE(p_payload ->> 'max_students', '')), ''));
    v_max_users INT := CASE WHEN v_unlim THEN NULL WHEN v_raw_users_txt IS NOT NULL AND (v_raw_users_txt::int) > 0 THEN v_raw_users_txt::int ELSE NULL END;

    v_has_inst_key BOOLEAN := (p_payload ? 'max_institutes');
    v_max_inst INT := CASE WHEN v_has_inst_key AND NULLIF(BTRIM(COALESCE(p_payload ->> 'max_institutes', '')), '') IS NOT NULL AND ((BTRIM(p_payload ->> 'max_institutes'))::int) > 0 THEN (BTRIM(p_payload ->> 'max_institutes'))::int ELSE NULL END;

    v_has_rev_key BOOLEAN := (p_payload ? 'default_revenue_share_pct');
    v_rev_share NUMERIC(5,2) := CASE WHEN v_has_rev_key AND NULLIF(BTRIM(COALESCE(p_payload ->> 'default_revenue_share_pct', '')), '') IS NOT NULL AND ((BTRIM(p_payload ->> 'default_revenue_share_pct'))::numeric) > 0 THEN (BTRIM(p_payload ->> 'default_revenue_share_pct'))::numeric ELSE NULL END;

    v_has_tax_key BOOLEAN := (p_payload ? 'tax_rate_pct');
    v_tax_rate NUMERIC(5,2) := CASE WHEN v_has_tax_key AND NULLIF(BTRIM(COALESCE(p_payload ->> 'tax_rate_pct', '')), '') IS NOT NULL THEN (BTRIM(p_payload ->> 'tax_rate_pct'))::numeric ELSE NULL END;

    v_has_trial_key BOOLEAN := (p_payload ? 'trial_days');
    v_trial_days INT := CASE WHEN v_has_trial_key AND NULLIF(BTRIM(COALESCE(p_payload ->> 'trial_days', '')), '') IS NOT NULL THEN (BTRIM(p_payload ->> 'trial_days'))::int ELSE NULL END;

    v_has_grace_key BOOLEAN := (p_payload ? 'grace_period_days');
    v_grace_days INT := CASE WHEN v_has_grace_key AND NULLIF(BTRIM(COALESCE(p_payload ->> 'grace_period_days', '')), '') IS NOT NULL THEN (BTRIM(p_payload ->> 'grace_period_days'))::int ELSE NULL END;

    v_has_tea_key BOOLEAN := (p_payload ? 'max_teachers');
    v_max_tea INT := CASE WHEN v_has_tea_key AND NULLIF(BTRIM(COALESCE(p_payload ->> 'max_teachers', '')), '') IS NOT NULL AND ((BTRIM(p_payload ->> 'max_teachers'))::int) > 0 THEN (BTRIM(p_payload ->> 'max_teachers'))::int ELSE NULL END;

    v_has_sto_key BOOLEAN := (p_payload ? 'max_storage_mb');
    v_max_sto INT := CASE WHEN v_has_sto_key AND NULLIF(BTRIM(COALESCE(p_payload ->> 'max_storage_mb', '')), '') IS NOT NULL AND ((BTRIM(p_payload ->> 'max_storage_mb'))::int) > 0 THEN (BTRIM(p_payload ->> 'max_storage_mb'))::int ELSE NULL END;

    v_has_sup_key BOOLEAN := (p_payload ? 'support_level');
    v_support_level TEXT := CASE WHEN v_has_sup_key THEN NULLIF(BTRIM(COALESCE(p_payload ->> 'support_level', '')), '') ELSE NULL END;

    v_has_offer_key BOOLEAN := (p_payload ? 'offer_text');
    v_offer_text TEXT := CASE WHEN v_has_offer_key THEN NULLIF(BTRIM(COALESCE(p_payload ->> 'offer_text', '')), '') ELSE NULL END;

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
            plan_type = COALESCE(NULLIF(LOWER(BTRIM(p_payload ->> 'plan_type')), ''), plan_type, 'partner'),
            program_code = COALESCE(NULLIF(BTRIM(p_payload ->> 'program_code'), ''), program_code, 'edushamiit'),
            plan_tier = COALESCE(NULLIF(BTRIM(p_payload ->> 'plan_tier'), ''), plan_tier, 'standard'),
            billing_model = 'yearly',
            market_region = v_market,
            country_code = CASE WHEN (p_payload ? 'country_code') THEN v_country_code ELSE country_code END,
            country_name = CASE WHEN (p_payload ? 'country_name') THEN v_country_name ELSE country_name END,
            currency = v_currency,
            actual_price = v_act_pri,
            current_price = v_cur_pri,
            description = CASE WHEN (p_payload ? 'description') THEN NULLIF(BTRIM(COALESCE(p_payload ->> 'description', '')), '') ELSE description END,
            actual_price_inr = v_act_inr,
            current_price_inr = v_cur_inr,
            price_per_year = v_cur_inr,
            actual_price_usd = v_act_usd,
            current_price_usd = v_cur_usd,
            discount_percent = v_disc_inr,
            usd_discount_percent = v_disc_usd,
            offer_text = CASE WHEN v_has_offer_key THEN v_offer_text ELSE offer_text END,
            tax_rate_pct = CASE WHEN v_has_tax_key THEN v_tax_rate ELSE tax_rate_pct END,
            default_revenue_share_pct = CASE WHEN v_has_rev_key THEN v_rev_share ELSE default_revenue_share_pct END,
            trial_days = CASE WHEN v_has_trial_key THEN v_trial_days ELSE trial_days END,
            grace_period_days = CASE WHEN v_has_grace_key THEN v_grace_days ELSE grace_period_days END,
            max_institutes = CASE WHEN v_has_inst_key THEN v_max_inst ELSE max_institutes END,
            max_students = CASE WHEN v_has_users_key THEN v_max_users ELSE max_students END,
            max_users = CASE WHEN v_has_users_key THEN v_max_users ELSE max_users END,
            is_unlimited_students = CASE WHEN (p_payload ? 'is_unlimited_students') THEN v_unlim ELSE COALESCE(is_unlimited_students, FALSE) END,
            max_teachers = CASE WHEN v_has_tea_key THEN v_max_tea ELSE max_teachers END,
            max_storage_mb = CASE WHEN v_has_sto_key THEN v_max_sto ELSE max_storage_mb END,
            supports_dedicated_zone = COALESCE((p_payload ->> 'supports_dedicated_zone')::boolean, supports_dedicated_zone, TRUE),
            exclusive_zone_eligible = COALESCE((p_payload ->> 'exclusive_zone_eligible')::boolean, exclusive_zone_eligible, FALSE),
            support_level = CASE WHEN v_has_sup_key THEN v_support_level ELSE support_level END,
            training_entitlement = COALESCE(NULLIF(BTRIM(COALESCE(p_payload ->> 'training_entitlement', '')), ''), training_entitlement),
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
            trial_days, grace_period_days, max_institutes, max_students, max_users, is_unlimited_students,
            max_teachers, max_storage_mb, supports_dedicated_zone, exclusive_zone_eligible,
            support_level, training_entitlement, product_access, benefits, features, limits_json,
            expires_at, discount_expires_at,
            version_number, is_recommended, is_active, sort_order, created_by, updated_by
        ) VALUES (
            v_plan_id, v_name, v_code,
            COALESCE(NULLIF(LOWER(BTRIM(p_payload ->> 'plan_type')), ''), 'partner'),
            COALESCE(NULLIF(BTRIM(p_payload ->> 'program_code'), ''), 'edushamiit'),
            COALESCE(NULLIF(BTRIM(p_payload ->> 'plan_tier'), ''), 'standard'),
            'yearly',
            v_market, v_country_code, v_country_name, v_currency, v_act_pri, v_cur_pri,
            NULLIF(BTRIM(COALESCE(p_payload ->> 'description', '')), ''),
            v_act_inr, v_cur_inr, v_cur_inr, v_act_usd, v_cur_usd,
            v_disc_inr, v_disc_usd,
            v_offer_text,
            v_tax_rate,
            v_rev_share,
            v_trial_days,
            v_grace_days,
            v_max_inst,
            v_max_users,
            v_max_users,
            v_unlim,
            v_max_tea,
            v_max_sto,
            COALESCE((p_payload ->> 'supports_dedicated_zone')::boolean, TRUE),
            COALESCE((p_payload ->> 'exclusive_zone_eligible')::boolean, FALSE),
            v_support_level,
            NULLIF(BTRIM(COALESCE(p_payload ->> 'training_entitlement', '')), ''),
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

    IF (p_payload ? 'student_tiers') AND jsonb_typeof(p_payload -> 'student_tiers') = 'array' AND jsonb_array_length(p_payload -> 'student_tiers') > 0 THEN
        FOR v_tier IN SELECT * FROM jsonb_array_elements(p_payload -> 'student_tiers') LOOP
            v_t_code := LOWER(BTRIM(COALESCE(v_tier ->> 'tier_code', '')));
            v_t_unlim := COALESCE((v_tier ->> 'is_unlimited')::boolean, FALSE);
            v_t_max := CASE WHEN v_t_unlim THEN NULL ELSE NULLIF((v_tier ->> 'max_students')::int, 0) END;
            IF v_t_code = '' THEN
                v_t_code := CASE WHEN v_t_unlim THEN 'users_unlimited' ELSE 'users_' || COALESCE(v_t_max, 0)::text END;
            END IF;
            v_t_label := COALESCE(NULLIF(BTRIM(v_tier ->> 'tier_label'), ''), CASE WHEN v_t_unlim THEN 'Unlimited Users' WHEN v_t_max IS NOT NULL THEN format('Up to %s Users', v_t_max) ELSE '' END);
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
        DELETE FROM public.subscription_plan_student_tiers WHERE plan_id = v_plan_id;
        INSERT INTO public.subscription_plan_student_tiers (
            plan_id, tier_code, tier_label, max_students, is_unlimited,
            actual_price_inr, current_price_inr, discount_pct_inr,
            actual_price_usd, current_price_usd, discount_pct_usd,
            offer_text, sort_order, is_active
        ) VALUES (
            v_plan_id,
            CASE WHEN v_unlim THEN 'users_unlimited' ELSE 'users_' || COALESCE(v_max_users, 0)::text END,
            CASE WHEN v_unlim THEN 'Unlimited Users' WHEN v_max_users IS NOT NULL THEN format('Up to %s Users', v_max_users) ELSE '' END,
            CASE WHEN v_unlim THEN NULL ELSE v_max_users END,
            v_unlim,
            v_act_inr, v_cur_inr, v_disc_inr,
            v_act_usd, v_cur_usd, v_disc_usd,
            COALESCE(v_offer_text, ''), 1, TRUE
        );
    END IF;

    IF (p_payload ? 'plan_features') AND jsonb_typeof(p_payload -> 'plan_features') = 'array' THEN
        FOR v_pf IN SELECT * FROM jsonb_array_elements(p_payload -> 'plan_features') LOOP
            IF NULLIF(BTRIM(COALESCE(v_pf ->> 'feature_key', '')), '') IS NOT NULL THEN
                INSERT INTO public.subscription_plan_features (plan_id, feature_key, is_enabled, limit_value)
                VALUES (
                    v_plan_id,
                    v_pf ->> 'feature_key',
                    COALESCE((v_pf ->> 'is_enabled')::boolean, TRUE),
                    NULLIF(BTRIM(COALESCE(v_pf ->> 'limit_value', '')), '')::int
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

-- ---------------------------------------------------------------------------
-- 4. Update fn_platform_list_plans, fn_partner_list_public_plans,
--    fn_partner_get_onboarding_plans, fn_validate_and_calculate_partner_pricing
--    so optional fields return NULL if unset and capacity uses "Users"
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
                'tax_rate_pct', sp.tax_rate_pct::float8,
                'default_revenue_share_pct', sp.default_revenue_share_pct::float8
            ) || jsonb_build_object(
                'trial_days', sp.trial_days,
                'grace_period_days', sp.grace_period_days,
                'max_institutes', sp.max_institutes,
                'max_students', sp.max_students,
                'max_users', COALESCE(sp.max_users, sp.max_students),
                'is_unlimited_students', COALESCE(sp.is_unlimited_students, FALSE),
                'capacity_label', CASE
                    WHEN COALESCE(sp.is_unlimited_students, FALSE) THEN 'Unlimited Users'
                    WHEN COALESCE(sp.max_users, sp.max_students) IS NOT NULL AND COALESCE(sp.max_users, sp.max_students) > 0
                        THEN format('Up to %s Users', COALESCE(sp.max_users, sp.max_students))
                    ELSE NULL
                END,
                'max_teachers', sp.max_teachers,
                'max_storage_mb', sp.max_storage_mb,
                'supports_dedicated_zone', COALESCE(sp.supports_dedicated_zone, TRUE),
                'exclusive_zone_eligible', COALESCE(sp.exclusive_zone_eligible, FALSE),
                'support_level', sp.support_level,
                'training_entitlement', sp.training_entitlement,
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
            COALESCE(sp.plan_type, 'partner') AS plan_type,
            'yearly' AS billing_cycle,
            TRUE AS yearly_only,
            COALESCE(sp.market_region, 'all') AS market_region,
            sp.country_code,
            sp.country_name,
            COALESCE(sp.currency, 'INR') AS currency,
            sp.default_revenue_share_pct::float8 AS revenue_share_pct,
            sp.max_institutes,
            sp.max_students,
            COALESCE(sp.max_users, sp.max_students) AS max_users,
            COALESCE(sp.is_unlimited_students, FALSE) AS is_unlimited_students,
            CASE
                WHEN COALESCE(sp.is_unlimited_students, FALSE) THEN 'Unlimited Users'
                WHEN COALESCE(sp.max_users, sp.max_students) IS NOT NULL AND COALESCE(sp.max_users, sp.max_students) > 0
                    THEN format('Up to %s Users', COALESCE(sp.max_users, sp.max_students))
                ELSE NULL
            END AS capacity_label,
            COALESCE(sp.supports_dedicated_zone, TRUE) AS supports_dedicated_zone,
            COALESCE(sp.exclusive_zone_eligible, FALSE) AS exclusive_zone_eligible,
            sp.support_level,
            sp.training_entitlement,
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
            COALESCE(sp.plan_type, 'partner') AS plan_type,
            'yearly' AS billing_cycle,
            COALESCE(sp.market_region, 'all') AS market_region,
            sp.country_code,
            sp.country_name,
            COALESCE(sp.currency, 'INR') AS currency,
            sp.tax_rate_pct::float8 AS tax_rate_pct,
            sp.default_revenue_share_pct::float8 AS revenue_share_pct,
            sp.max_institutes,
            sp.max_students,
            COALESCE(sp.max_users, sp.max_students) AS max_users,
            COALESCE(sp.is_unlimited_students, FALSE) AS is_unlimited_students,
            CASE
                WHEN COALESCE(sp.is_unlimited_students, FALSE) THEN 'Unlimited Users'
                WHEN COALESCE(sp.max_users, sp.max_students) IS NOT NULL AND COALESCE(sp.max_users, sp.max_students) > 0
                    THEN format('Up to %s Users', COALESCE(sp.max_users, sp.max_students))
                ELSE NULL
            END AS capacity_label,
            COALESCE(sp.supports_dedicated_zone, TRUE) AS supports_dedicated_zone,
            COALESCE(sp.exclusive_zone_eligible, FALSE) AS exclusive_zone_eligible,
            sp.support_level,
            sp.training_entitlement,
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
    v_users_cnt INT;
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
    v_users_cnt := COALESCE(v_plan.max_users, v_plan.max_students);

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
        'max_institutes', v_plan.max_institutes,
        'max_users', v_users_cnt,
        'student_tier_code', CASE
            WHEN v_has_tier THEN v_tier.tier_code
            WHEN COALESCE(v_plan.is_unlimited_students, FALSE) THEN 'users_unlimited'
            WHEN v_users_cnt IS NOT NULL THEN 'users_' || v_users_cnt::text
            ELSE 'custom'
        END,
        'student_tier_label', CASE
            WHEN COALESCE(v_plan.is_unlimited_students, FALSE) THEN 'Unlimited Users'
            WHEN v_users_cnt IS NOT NULL THEN format('Up to %s Users', v_users_cnt)
            ELSE v_plan.name
        END,
        'max_students_selected', CASE WHEN COALESCE(v_plan.is_unlimited_students, FALSE) THEN NULL ELSE v_users_cnt END,
        'is_unlimited_students', COALESCE(v_plan.is_unlimited_students, FALSE),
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

-- ---------------------------------------------------------------------------
-- 5. Upgrade Lookup Search SPs (Platform + Tenant) to search BOTH
--    Lookup Keys AND Lookup Values (value_name, value_code, description)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_platform_compat_get_lookup_keys(
    p_user_id uuid,
    p_tab text DEFAULT 'all'::text,
    p_search text DEFAULT ''::text,
    p_status text DEFAULT ''::text,
    p_created_by text DEFAULT 'all'::text,
    p_key_type text DEFAULT ''::text,
    p_page integer DEFAULT 1,
    p_page_size integer DEFAULT 10,
    p_sort_by text DEFAULT 'created_at'::text,
    p_sort_order text DEFAULT 'DESC'::text
)
RETURNS jsonb
LANGUAGE plpgsql
AS $function$
DECLARE
    v_total INT := 0;
    v_items JSONB;
    v_q TEXT := NULLIF(BTRIM(COALESCE(p_search, '')), '');
BEGIN
    SELECT COUNT(*) INTO v_total
    FROM public.platform_lookup_keys k
    WHERE k.deleted_at IS NULL
      AND (
          v_q IS NULL
          OR k.key_name ILIKE '%' || v_q || '%'
          OR k.key_code ILIKE '%' || v_q || '%'
          OR COALESCE(k.description, '') ILIKE '%' || v_q || '%'
          OR EXISTS (
              SELECT 1 FROM public.platform_lookup_values lv
              WHERE lv.lookup_key_id = k.id
                AND lv.deleted_at IS NULL
                AND (
                    lv.value_name ILIKE '%' || v_q || '%'
                    OR lv.value_code ILIKE '%' || v_q || '%'
                    OR COALESCE(lv.description, '') ILIKE '%' || v_q || '%'
                )
          )
      )
      AND (NULLIF(BTRIM(p_status), '') IS NULL OR UPPER(k.status) = UPPER(BTRIM(p_status)))
      AND (NULLIF(BTRIM(p_key_type), '') IS NULL OR UPPER(k.key_type) = UPPER(BTRIM(p_key_type)))
      AND (
          LOWER(COALESCE(p_tab, 'all')) = 'all'
          OR (LOWER(p_tab) = 'active' AND UPPER(k.status) = 'ACTIVE')
          OR (LOWER(p_tab) = 'inactive' AND UPPER(k.status) = 'INACTIVE')
          OR (LOWER(p_tab) = 'system' AND UPPER(k.key_type) = 'SYSTEM')
          OR (LOWER(p_tab) = 'custom' AND UPPER(k.key_type) = 'CUSTOM')
      )
      AND (
          LOWER(COALESCE(p_created_by, 'all')) = 'all'
          OR (LOWER(p_created_by) = 'my_keys' AND k.created_by = p_user_id)
          OR (LOWER(p_created_by) = 'others' AND k.created_by IS NOT NULL AND k.created_by <> p_user_id)
          OR (LOWER(p_created_by) = 'system' AND UPPER(k.key_type) = 'SYSTEM')
      );

    SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb)
    INTO v_items
    FROM (
        SELECT
            k.id,
            '' AS institute_id,
            k.key_name,
            k.key_code,
            COALESCE(k.description, '') AS description,
            k.key_type,
            k.icon,
            k.status,
            k.version,
            COALESCE(k.created_by::text, '') AS created_by,
            COALESCE(pu.full_name, 'Platform System') AS creator_name,
            (k.created_by IS NULL OR k.created_by = p_user_id) AS is_owner,
            (SELECT COUNT(*) FROM public.platform_lookup_values v WHERE v.lookup_key_id = k.id AND v.deleted_at IS NULL) AS total_values_count,
            (SELECT COUNT(*) FROM public.platform_lookup_values v WHERE v.lookup_key_id = k.id AND v.deleted_at IS NULL AND UPPER(v.status) = 'ACTIVE') AS active_values_count,
            (SELECT COUNT(*) FROM public.platform_lookup_values v WHERE v.lookup_key_id = k.id AND v.deleted_at IS NULL AND UPPER(v.status) <> 'ACTIVE') AS inactive_values_count,
            k.created_at,
            k.updated_at,
            jsonb_build_object('total_records', 0, 'modules_count', 1, 'modules_summary', 'Platform Console', 'breakdown', '[]'::jsonb) AS usage
        FROM public.platform_lookup_keys k
        LEFT JOIN public.platform_users pu ON pu.id = k.created_by
        WHERE k.deleted_at IS NULL
          AND (
              v_q IS NULL
              OR k.key_name ILIKE '%' || v_q || '%'
              OR k.key_code ILIKE '%' || v_q || '%'
              OR COALESCE(k.description, '') ILIKE '%' || v_q || '%'
              OR EXISTS (
                  SELECT 1 FROM public.platform_lookup_values lv
                  WHERE lv.lookup_key_id = k.id
                    AND lv.deleted_at IS NULL
                    AND (
                        lv.value_name ILIKE '%' || v_q || '%'
                        OR lv.value_code ILIKE '%' || v_q || '%'
                        OR COALESCE(lv.description, '') ILIKE '%' || v_q || '%'
                    )
              )
          )
          AND (NULLIF(BTRIM(p_status), '') IS NULL OR UPPER(k.status) = UPPER(BTRIM(p_status)))
          AND (NULLIF(BTRIM(p_key_type), '') IS NULL OR UPPER(k.key_type) = UPPER(BTRIM(p_key_type)))
          AND (
              LOWER(COALESCE(p_tab, 'all')) = 'all'
              OR (LOWER(p_tab) = 'active' AND UPPER(k.status) = 'ACTIVE')
              OR (LOWER(p_tab) = 'inactive' AND UPPER(k.status) = 'INACTIVE')
              OR (LOWER(p_tab) = 'system' AND UPPER(k.key_type) = 'SYSTEM')
              OR (LOWER(p_tab) = 'custom' AND UPPER(k.key_type) = 'CUSTOM')
          )
          AND (
              LOWER(COALESCE(p_created_by, 'all')) = 'all'
              OR (LOWER(p_created_by) = 'my_keys' AND k.created_by = p_user_id)
              OR (LOWER(p_created_by) = 'others' AND k.created_by IS NOT NULL AND k.created_by <> p_user_id)
              OR (LOWER(p_created_by) = 'system' AND UPPER(k.key_type) = 'SYSTEM')
          )
        ORDER BY
            CASE WHEN LOWER(p_sort_order) = 'asc' AND p_sort_by = 'key_name' THEN k.key_name END ASC,
            CASE WHEN LOWER(p_sort_order) <> 'asc' AND p_sort_by = 'key_name' THEN k.key_name END DESC,
            k.created_at DESC
        LIMIT p_page_size OFFSET GREATEST(p_page - 1, 0) * p_page_size
    ) t;

    RETURN jsonb_build_object(
        'success', TRUE,
        'page', p_page,
        'page_size', p_page_size,
        'total_records', v_total,
        'total_pages', GREATEST(CEIL(v_total::numeric / GREATEST(p_page_size, 1))::int, 1),
        'data', v_items
    );
END;
$function$;

CREATE OR REPLACE FUNCTION public.fn_get_lookup_keys(
    p_institute_id uuid,
    p_user_id uuid,
    p_tab character varying DEFAULT 'all'::character varying,
    p_search character varying DEFAULT ''::character varying,
    p_status character varying DEFAULT ''::character varying,
    p_created_by character varying DEFAULT ''::character varying,
    p_key_type character varying DEFAULT ''::character varying,
    p_page integer DEFAULT 1,
    p_page_size integer DEFAULT 10,
    p_sort_by character varying DEFAULT 'created_at'::character varying,
    p_sort_order character varying DEFAULT 'DESC'::character varying
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_offset INT;
    v_total_records INT := 0;
    v_total_pages INT := 0;
    v_items JSONB := '[]'::JSONB;
    v_user_role VARCHAR(50);
    v_q TEXT := NULLIF(BTRIM(COALESCE(p_search, '')), '');
BEGIN
    SELECT role INTO v_user_role FROM public.profiles WHERE id = p_user_id;
    v_offset := GREATEST(p_page - 1, 0) * p_page_size;

    WITH key_data AS (
        SELECT
            k.id,
            k.institute_id,
            k.key_name,
            k.key_code,
            k.description,
            k.key_type,
            k.icon,
            k.status,
            k.version,
            k.created_by,
            k.updated_by,
            k.created_at,
            k.updated_at,
            COALESCE(p.full_name, 'System') AS creator_name,
            (k.created_by = p_user_id OR v_user_role = 'super_admin') AS is_owner,
            COUNT(v.id) FILTER (WHERE v.deleted_at IS NULL) AS total_values_count,
            COUNT(v.id) FILTER (WHERE v.deleted_at IS NULL AND v.status = 'ACTIVE') AS active_values_count,
            COUNT(v.id) FILTER (WHERE v.deleted_at IS NULL AND v.status = 'INACTIVE') AS inactive_values_count
        FROM public.lookup_keys k
        LEFT JOIN public.profiles p ON p.id = k.created_by
        LEFT JOIN public.lookup_values v ON v.lookup_key_id = k.id
        WHERE k.institute_id = p_institute_id
          AND k.deleted_at IS NULL
          AND (
            p_tab = 'all' OR p_tab = '' OR
            (p_tab = 'active' AND k.status = 'ACTIVE') OR
            (p_tab = 'inactive' AND k.status = 'INACTIVE') OR
            (p_tab = 'system' AND k.key_type = 'SYSTEM') OR
            (p_tab = 'custom' AND k.key_type = 'CUSTOM')
          )
          AND (
            v_q IS NULL OR
            k.key_name ILIKE '%' || v_q || '%' OR
            k.key_code ILIKE '%' || v_q || '%' OR
            COALESCE(k.description, '') ILIKE '%' || v_q || '%' OR
            EXISTS (
                SELECT 1 FROM public.lookup_values lv
                WHERE lv.lookup_key_id = k.id
                  AND lv.deleted_at IS NULL
                  AND (
                      lv.value_name ILIKE '%' || v_q || '%'
                      OR lv.value_code ILIKE '%' || v_q || '%'
                      OR COALESCE(lv.description, '') ILIKE '%' || v_q || '%'
                  )
            )
          )
          AND (p_status IS NULL OR BTRIM(p_status) = '' OR p_status ILIKE 'all' OR k.status ILIKE BTRIM(p_status))
          AND (p_key_type IS NULL OR BTRIM(p_key_type) = '' OR p_key_type ILIKE 'all' OR k.key_type ILIKE BTRIM(p_key_type))
          AND (
            p_created_by IS NULL OR BTRIM(p_created_by) = '' OR p_created_by ILIKE 'all' OR
            (p_created_by ILIKE 'my_keys' AND k.created_by = p_user_id) OR
            (p_created_by ILIKE 'others' AND k.created_by IS NOT NULL AND k.created_by != p_user_id) OR
            (p_created_by ILIKE 'system' AND (k.key_type = 'SYSTEM' OR k.created_by IS NULL))
          )
        GROUP BY k.id, p.full_name
    ),
    counted AS (
        SELECT COUNT(*) AS total FROM key_data
    ),
    sorted_paginated AS (
        SELECT kd.*
        FROM key_data kd
        ORDER BY
            CASE WHEN p_sort_by = 'key_name' AND p_sort_order ILIKE 'ASC' THEN kd.key_name END ASC,
            CASE WHEN p_sort_by = 'key_name' AND p_sort_order ILIKE 'DESC' THEN kd.key_name END DESC,
            CASE WHEN p_sort_by = 'key_code' AND p_sort_order ILIKE 'ASC' THEN kd.key_code END ASC,
            CASE WHEN p_sort_by = 'key_code' AND p_sort_order ILIKE 'DESC' THEN kd.key_code END DESC,
            CASE WHEN p_sort_by = 'values_count' AND p_sort_order ILIKE 'ASC' THEN kd.total_values_count END ASC,
            CASE WHEN p_sort_by = 'values_count' AND p_sort_order ILIKE 'DESC' THEN kd.total_values_count END DESC,
            CASE WHEN p_sort_by = 'status' AND p_sort_order ILIKE 'ASC' THEN kd.status END ASC,
            CASE WHEN p_sort_by = 'status' AND p_sort_order ILIKE 'DESC' THEN kd.status END DESC,
            CASE WHEN p_sort_by = 'created_at' AND p_sort_order ILIKE 'ASC' THEN kd.created_at END ASC,
            CASE WHEN p_sort_by = 'created_at' AND p_sort_order ILIKE 'DESC' THEN kd.created_at END DESC,
            kd.created_at DESC
        LIMIT p_page_size OFFSET v_offset
    )
    SELECT
        COALESCE(c.total, 0),
        COALESCE(
            jsonb_agg(
                jsonb_build_object(
                    'id', sp.id,
                    'institute_id', sp.institute_id,
                    'key_name', sp.key_name,
                    'key_code', sp.key_code,
                    'description', sp.description,
                    'key_type', sp.key_type,
                    'icon', sp.icon,
                    'status', sp.status,
                    'version', sp.version,
                    'created_by', sp.created_by,
                    'creator_name', sp.creator_name,
                    'is_owner', sp.is_owner,
                    'total_values_count', sp.total_values_count,
                    'active_values_count', sp.active_values_count,
                    'inactive_values_count', sp.inactive_values_count,
                    'created_at', sp.created_at,
                    'updated_at', sp.updated_at,
                    'usage', public.fn_calculate_lookup_usage(p_institute_id, sp.id)
                )
            ),
            '[]'::JSONB
        )
    INTO v_total_records, v_items
    FROM counted c
    LEFT JOIN sorted_paginated sp ON TRUE
    GROUP BY c.total;

    IF v_total_records > 0 THEN
        v_total_pages := CEIL(v_total_records::NUMERIC / GREATEST(p_page_size, 1)::NUMERIC)::INT;
    ELSE
        v_total_pages := 0;
        v_items := '[]'::JSONB;
    END IF;

    RETURN jsonb_build_object(
        'success', TRUE,
        'page', p_page,
        'page_size', p_page_size,
        'total_records', v_total_records,
        'total_pages', v_total_pages,
        'data', v_items
    );
END;
$function$;

COMMIT;
