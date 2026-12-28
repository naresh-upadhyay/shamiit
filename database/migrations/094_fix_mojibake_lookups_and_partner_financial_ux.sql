-- ============================================================================
-- Migration 094: Fix Mojibake Lookups/Configs & Enhance Partner Step 2 UX
-- 1. Repairs double-encoded UTF-8/WIN1252 mojibake (â‚¹, â‚¬, â€“, â€”, etc.)
--    across platform_lookup_values, lookup_values, partner_onboarding_configs,
--    and partner_applications, removing duplicate mojibake lookup entries.
-- 2. Adds 'Others' option to PARTNER_BUSINESS_CATEGORY for custom sector entry.
-- ============================================================================
BEGIN;

CREATE OR REPLACE FUNCTION public._shamiit_fix_mojibake(p_txt TEXT)
RETURNS TEXT
LANGUAGE sql
IMMUTABLE
AS $$
    SELECT CASE
        WHEN p_txt IS NULL THEN NULL
        ELSE REPLACE(
            REPLACE(
                REPLACE(
                    REPLACE(
                        REPLACE(
                            REPLACE(
                                REPLACE(
                                    REPLACE(p_txt, 'â‚¹', '₹'),
                                    'â‚¬', '€'
                                ),
                                'â€“', '–'
                            ),
                            'â€”', '—'
                        ),
                        'â†’', '→'
                    ),
                    'â€¢', '•'
                ),
                'â€™', ''''
            ),
            'â€œ', '"'
        )
    END;
$$;

-- 1. Deduplicate & repair public.platform_lookup_values
DELETE FROM public.platform_lookup_values bad
WHERE (
    bad.value_name LIKE '%â%'
    OR bad.value_code LIKE '%â%'
    OR COALESCE(bad.description, '') LIKE '%â%'
)
AND EXISTS (
    SELECT 1
    FROM public.platform_lookup_values good
    WHERE good.lookup_key_id = bad.lookup_key_id
      AND good.id <> bad.id
      AND good.deleted_at IS NULL
      AND (
          LOWER(BTRIM(good.value_name)) = LOWER(BTRIM(public._shamiit_fix_mojibake(bad.value_name)))
          OR LOWER(BTRIM(good.value_code)) = LOWER(BTRIM(public._shamiit_fix_mojibake(bad.value_code)))
      )
      AND good.value_name NOT LIKE '%â%'
      AND good.value_code NOT LIKE '%â%'
);

UPDATE public.platform_lookup_values
SET value_code = public._shamiit_fix_mojibake(value_code),
    value_name = public._shamiit_fix_mojibake(value_name),
    description = public._shamiit_fix_mojibake(description),
    updated_at = NOW()
WHERE value_name LIKE '%â%'
   OR value_code LIKE '%â%'
   OR COALESCE(description, '') LIKE '%â%';

-- 2. Deduplicate & repair public.lookup_values
DELETE FROM public.lookup_values bad
WHERE (
    bad.value_name LIKE '%â%'
    OR bad.value_code LIKE '%â%'
    OR COALESCE(bad.description, '') LIKE '%â%'
)
AND EXISTS (
    SELECT 1
    FROM public.lookup_values good
    WHERE good.lookup_key_id = bad.lookup_key_id
      AND good.institute_id = bad.institute_id
      AND good.id <> bad.id
      AND good.deleted_at IS NULL
      AND (
          LOWER(BTRIM(good.value_name)) = LOWER(BTRIM(public._shamiit_fix_mojibake(bad.value_name)))
          OR LOWER(BTRIM(good.value_code)) = LOWER(BTRIM(public._shamiit_fix_mojibake(bad.value_code)))
      )
      AND good.value_name NOT LIKE '%â%'
      AND good.value_code NOT LIKE '%â%'
);

UPDATE public.lookup_values
SET value_code = public._shamiit_fix_mojibake(value_code),
    value_name = public._shamiit_fix_mojibake(value_name),
    description = public._shamiit_fix_mojibake(description),
    updated_at = NOW()
WHERE value_name LIKE '%â%'
   OR value_code LIKE '%â%'
   OR COALESCE(description, '') LIKE '%â%';

-- 3. Repair partner_onboarding_configs JSONB (especially financial_criteria)
--    and ensure 'Others' is included in financial_criteria.business_categories
UPDATE public.partner_onboarding_configs
SET config_value = public._shamiit_fix_mojibake(config_value::text)::jsonb,
    updated_at = NOW()
WHERE config_value::text LIKE '%â%';

UPDATE public.partner_onboarding_configs
SET config_value = jsonb_set(
        config_value,
        '{business_categories}',
        COALESCE(config_value -> 'business_categories', '[]'::jsonb) || jsonb_build_array('Others'),
        TRUE
    ),
    updated_at = NOW()
WHERE config_key = 'financial_criteria'
  AND NOT (COALESCE(config_value -> 'business_categories', '[]'::jsonb) ? 'Others');

-- 4. Clean any previously saved mojibake ranges in partner_applications
UPDATE public.partner_applications
SET annual_income_range = public._shamiit_fix_mojibake(annual_income_range),
    annual_turnover_range = public._shamiit_fix_mojibake(annual_turnover_range),
    investment_budget = public._shamiit_fix_mojibake(investment_budget),
    updated_at = NOW()
WHERE COALESCE(annual_income_range, '') LIKE '%â%'
   OR COALESCE(annual_turnover_range, '') LIKE '%â%'
   OR COALESCE(investment_budget, '') LIKE '%â%';

-- 5. Add 'Others' option to PARTNER_BUSINESS_CATEGORY in both platform_lookup_values and lookup_values
INSERT INTO public.platform_lookup_values (lookup_key_id, value_code, value_name, sort_order, description, status)
SELECT k.id, 'Others', 'Others', 90, 'Other business or industry sector (specify manually)', 'ACTIVE'
FROM public.platform_lookup_keys k
WHERE UPPER(k.key_code) = 'PARTNER_BUSINESS_CATEGORY'
  AND k.deleted_at IS NULL
  AND NOT EXISTS (
      SELECT 1 FROM public.platform_lookup_values v
      WHERE v.lookup_key_id = k.id
        AND v.deleted_at IS NULL
        AND (LOWER(BTRIM(v.value_name)) = 'others' OR LOWER(BTRIM(v.value_code)) = 'others')
  );

INSERT INTO public.lookup_values (lookup_key_id, institute_id, value_code, value_name, sort_order, description, status)
SELECT k.id, k.institute_id, 'Others', 'Others', 90, 'Other business or industry sector (specify manually)', 'ACTIVE'
FROM public.lookup_keys k
WHERE UPPER(k.key_code) = 'PARTNER_BUSINESS_CATEGORY'
  AND k.deleted_at IS NULL
  AND k.institute_id IS NOT NULL
  AND NOT EXISTS (
      SELECT 1 FROM public.lookup_values v
      WHERE v.lookup_key_id = k.id
        AND v.institute_id = k.institute_id
        AND v.deleted_at IS NULL
        AND (LOWER(BTRIM(v.value_name)) = 'others' OR LOWER(BTRIM(v.value_code)) = 'others')
  );

COMMIT;
