-- ============================================================================
-- Migration 031: Standardize Legal Company Name ("Shami Innovation & Technologies LLP")
-- and enrich global 'branding' config with Company Logo, Favicon, Contact & Login fields.
-- Note: "SHAMIIT" is preserved strictly as the short form of "Shami Innovation & Technologies".
-- ============================================================================

-- 1. Clean any "SHAMIIT Innovation..." full-name typos into "Shami Innovation & Technologies LLP"
UPDATE public.platform_settings
SET value_json = (
        value_json
        || jsonb_build_object(
            'company_name',
            CASE
                WHEN COALESCE(value_json->>'company_name', '') ~* 'shamiit\s+innovation'
                     OR COALESCE(value_json->>'company_name', '') ~* 'edushamiit'
                     OR TRIM(COALESCE(value_json->>'company_name', '')) = ''
                THEN 'Shami Innovation & Technologies LLP'
                ELSE value_json->>'company_name'
            END,
            'logo_url',
            COALESCE(
                NULLIF(TRIM(value_json->>'logo_url'), ''),
                (SELECT NULLIF(TRIM(system_logo), '') FROM public.system_configurations WHERE institute_id IS NULL LIMIT 1),
                ''
            ),
            'favicon_url',
            COALESCE(
                NULLIF(TRIM(value_json->>'favicon_url'), ''),
                (SELECT NULLIF(TRIM(favicon), '') FROM public.system_configurations WHERE institute_id IS NULL LIMIT 1),
                ''
            ),
            'contact_phone',
            COALESCE(
                NULLIF(TRIM(value_json->>'contact_phone'), ''),
                (SELECT NULLIF(TRIM(contact_phone), '') FROM public.system_configurations WHERE institute_id IS NULL LIMIT 1),
                '+91 98765 43210'
            ),
            'contact_address',
            COALESCE(
                NULLIF(TRIM(value_json->>'contact_address'), ''),
                (SELECT NULLIF(TRIM(contact_address), '') FROM public.system_configurations WHERE institute_id IS NULL LIMIT 1),
                'Shami Innovation & Technologies LLP, Plot No. 123, Tech Park, Sector 62, Noida, Uttar Pradesh - 201309, India'
            ),
            'login_page_message',
            COALESCE(
                NULLIF(TRIM(value_json->>'login_page_message'), ''),
                (SELECT NULLIF(TRIM(login_page_message), '') FROM public.system_configurations WHERE institute_id IS NULL LIMIT 1),
                'Welcome to SHAMIIT Corporate Control Plane.'
            ),
            'footer_copyright',
            COALESCE(
                NULLIF(TRIM(value_json->>'footer_copyright'), ''),
                '© 2026 Shami Innovation & Technologies LLP (SHAMIIT). All rights reserved.'
            )
        )
    ),
    updated_at = NOW()
WHERE setting_key = 'branding';

UPDATE public.system_config
SET company_name = 'Shami Innovation & Technologies LLP',
    updated_at = NOW()
WHERE company_name ~* 'shamiit\s+innovation'
   OR company_name ~* 'shamiit\s+technolog'
   OR company_name IS NULL
   OR TRIM(company_name) = '';

UPDATE public.institutes
SET name = 'Shami Innovation & Technologies LLP',
    updated_at = NOW()
WHERE name ~* 'shamiit\s+innovation'
   OR name ~* 'shamiit\s+technolog';

UPDATE public.system_configurations
SET contact_address = REGEXP_REPLACE(
        contact_address,
        'SHAMIIT\s+Innovation\s*(?:&|and)?\s*Technologies(\s+LLP)?',
        'Shami Innovation & Technologies LLP',
        'gi'
    ),
    system_title = REGEXP_REPLACE(
        system_title,
        'SHAMIIT\s+Innovation\s*(?:&|and)?\s*Technologies(\s+LLP)?',
        'Shami Innovation & Technologies LLP',
        'gi'
    ),
    updated_at = NOW()
WHERE COALESCE(contact_address, '') ~* 'shamiit\s+innovation'
   OR COALESCE(system_title, '') ~* 'shamiit\s+innovation';
