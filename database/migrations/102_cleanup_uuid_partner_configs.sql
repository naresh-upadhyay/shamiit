-- ============================================================================
-- Migration 102: Clean up accidental UUID test keys in partner_onboarding_configs
-- ============================================================================
DELETE FROM public.partner_onboarding_configs
WHERE config_key ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
  AND (config_value IS NULL OR config_value = '{}'::jsonb);
