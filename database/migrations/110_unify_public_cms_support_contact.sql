-- =============================================================================
-- Migration 110: Unify Public Support Phone, Email & WhatsApp via Website CMS
-- =============================================================================
-- Ensures Partner Program, Track Application, Store, Contact, and Public
-- Footer always resolve support contact details from a single source of truth
-- (public.website_settings 'footer' + 'global'), removing stale dummy defaults.
-- =============================================================================

BEGIN;

CREATE OR REPLACE FUNCTION public.fn_public_get_support_contact()
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
    WITH cfg AS (
        SELECT
            MAX(CASE WHEN setting_key = 'footer' THEN value_json::text END)::jsonb AS footer_json,
            MAX(CASE WHEN setting_key = 'global' THEN value_json::text END)::jsonb AS global_json
        FROM public.website_settings
        WHERE setting_key IN ('footer', 'global')
    ),
    resolved AS (
        SELECT
            COALESCE(
                NULLIF(BTRIM(footer_json ->> 'phone'), ''),
                NULLIF(BTRIM(global_json ->> 'phone_display'), ''),
                NULLIF(BTRIM(global_json ->> 'phone'), ''),
                '+91 95484 50539'
            ) AS phone,
            COALESCE(
                NULLIF(BTRIM(footer_json ->> 'email'), ''),
                NULLIF(BTRIM(global_json ->> 'email'), ''),
                'info@shamiit.com'
            ) AS email,
            COALESCE(
                NULLIF(BTRIM(global_json ->> 'whatsapp_href'), ''),
                (
                    SELECT NULLIF(BTRIM(s ->> 'href'), '')
                    FROM jsonb_array_elements(
                        COALESCE(footer_json -> 'socials', global_json -> 'socials', '[]'::jsonb)
                    ) s
                    WHERE LOWER(COALESCE(s ->> 'icon', s ->> 'name', '')) = 'whatsapp'
                    LIMIT 1
                )
            ) AS raw_whatsapp_href,
            COALESCE(
                NULLIF(BTRIM(footer_json ->> 'location'), ''),
                NULLIF(BTRIM(global_json ->> 'location_full'), ''),
                'Greater Noida, Uttar Pradesh, India'
            ) AS location,
            COALESCE(
                NULLIF(BTRIM(footer_json ->> 'legal_name'), ''),
                NULLIF(BTRIM(global_json ->> 'legal_name'), ''),
                'Shami Innovation and Technologies LLP'
            ) AS legal_name,
            COALESCE(
                NULLIF(BTRIM(global_json ->> 'llpin'), ''),
                'ABZ-3395'
            ) AS llpin
        FROM cfg
    )
    SELECT jsonb_build_object(
        'phone', phone,
        'email', email,
        'whatsapp_href', COALESCE(
            NULLIF(raw_whatsapp_href, ''),
            'https://wa.me/' || NULLIF(regexp_replace(phone, '[^0-9]', '', 'g'), '')
        ),
        'location', location,
        'legal_name', legal_name,
        'llpin', llpin
    )
    FROM resolved;
$$;

REVOKE ALL ON FUNCTION public.fn_public_get_support_contact() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.fn_public_get_support_contact() TO service_role;

-- Replace legacy placeholder phone/email inside partner_onboarding_configs so
-- admin defaults also reflect Website CMS instead of +91 98765 43210 / partners@edushamiit.com.
DO $$
DECLARE
    v_cms JSONB;
    v_phone TEXT;
    v_email TEXT;
BEGIN
    SELECT public.fn_public_get_support_contact() INTO v_cms;
    v_phone := COALESCE(NULLIF(BTRIM(v_cms ->> 'phone'), ''), '+91 95484 50539');
    v_email := COALESCE(NULLIF(BTRIM(v_cms ->> 'email'), ''), 'info@shamiit.com');

    UPDATE public.partner_onboarding_configs
    SET config_value = COALESCE(config_value, '{}'::jsonb) || jsonb_build_object(
            'support_phone',
            CASE
                WHEN NULLIF(BTRIM(COALESCE(config_value ->> 'support_phone', '')), '') IS NULL
                     OR BTRIM(config_value ->> 'support_phone') IN ('+91 98765 43210', '9876543210')
                THEN v_phone
                ELSE BTRIM(config_value ->> 'support_phone')
            END,
            'support_email',
            CASE
                WHEN NULLIF(BTRIM(COALESCE(config_value ->> 'support_email', '')), '') IS NULL
                     OR LOWER(BTRIM(config_value ->> 'support_email')) IN ('partners@edushamiit.com', 'partners@shamiit.com')
                THEN v_email
                ELSE BTRIM(config_value ->> 'support_email')
            END
        ),
        updated_at = NOW()
    WHERE config_key IN ('activation_prerequisites', 'support_desk');
END $$;

COMMIT;
