-- ============================================================================
-- Migration 030: Clean Live platform_settings, compliance, and system_config
-- Ensures production rows created prior to baseline updates reflect
-- SHAMIIT / Shami Innovation and Technologies LLP / support@shamiit.com / dpo@shamiit.com.
-- ============================================================================

UPDATE public.platform_settings
SET value_json = value_json
    || jsonb_build_object(
        'platform_name',
        CASE
            WHEN COALESCE(value_json->>'platform_name', '') ILIKE '%EduSHAMIIT%'
                 OR COALESCE(value_json->>'platform_name', '') ILIKE '%Institute ERP%'
            THEN REPLACE(REPLACE(COALESCE(value_json->>'platform_name', 'SHAMIIT Cloud'), 'EduSHAMIIT', 'SHAMIIT'), 'Institute ERP', 'SHAMIIT')
            ELSE COALESCE(value_json->>'platform_name', 'SHAMIIT Cloud')
        END,
        'support_email',
        CASE
            WHEN COALESCE(value_json->>'support_email', '') ~* '(edushamiit|instituteerp)' OR TRIM(COALESCE(value_json->>'support_email', '')) = ''
            THEN 'support@shamiit.com'
            ELSE value_json->>'support_email'
        END,
        'tagline',
        CASE
            WHEN COALESCE(value_json->>'tagline', '') ~* '(institute erp|edushamiit)'
            THEN 'Enterprise B2B Partner & Corporate Operations Platform'
            ELSE COALESCE(value_json->>'tagline', 'Enterprise B2B Partner & Corporate Operations Platform')
        END
    ),
    updated_at = NOW()
WHERE setting_key = 'branding';

UPDATE public.platform_settings
SET value_json = value_json
    || jsonb_build_object(
        'sender_name',
        CASE
            WHEN COALESCE(value_json->>'sender_name', '') ILIKE '%EduSHAMIIT%' OR TRIM(COALESCE(value_json->>'sender_name', '')) = ''
            THEN 'SHAMIIT'
            ELSE value_json->>'sender_name'
        END,
        'sender_email',
        CASE
            WHEN COALESCE(value_json->>'sender_email', '') ~* '(edushamiit|instituteerp)' OR TRIM(COALESCE(value_json->>'sender_email', '')) = ''
            THEN 'support@shamiit.com'
            ELSE value_json->>'sender_email'
        END
    ),
    updated_at = NOW()
WHERE setting_key = 'email_provider';

UPDATE public.platform_settings
SET value_json = jsonb_set(value_json, '{sender_id}', '"SHMIIT"'::jsonb, TRUE),
    updated_at = NOW()
WHERE setting_key = 'sms_provider'
  AND UPPER(COALESCE(value_json->>'sender_id', '')) IN ('EDUSHM', 'EDUSMT', 'EDUSHAMIIT', '');

UPDATE public.platform_compliance_settings
SET config = config
    || jsonb_build_object(
        'email',
        CASE
            WHEN COALESCE(config->>'email', '') ~* '(edushamiit|instituteerp)' OR TRIM(COALESCE(config->>'email', '')) = ''
            THEN 'dpo@shamiit.com'
            ELSE config->>'email'
        END,
        'office_address',
        CASE
            WHEN COALESCE(config->>'office_address', '') ~* '(edushamiit|institute erp)'
            THEN REPLACE(REPLACE(config->>'office_address', 'EduSHAMIIT', 'Shami Innovation & Technologies LLP'), 'Institute ERP Solutions Pvt. Ltd.', 'Shami Innovation & Technologies LLP')
            ELSE config->>'office_address'
        END
    ),
    updated_at = NOW()
WHERE setting_key = 'grievance_dpo';

UPDATE public.system_config
SET company_name = CASE
        WHEN COALESCE(company_name, '') ~* '(edushamiit|institute erp|shamiit innovation)'
        THEN 'Shami Innovation and Technologies LLP'
        ELSE company_name
    END,
    system_title = CASE
        WHEN COALESCE(system_title, '') ~* '(edushamiit|institute erp)'
        THEN REPLACE(REPLACE(system_title, 'EduSHAMIIT', 'SHAMIIT'), 'Institute ERP', 'SHAMIIT')
        ELSE system_title
    END,
    support_email = CASE
        WHEN COALESCE(support_email, '') ~* '(edushamiit|instituteerp)' OR support_email LIKE '%example.org'
        THEN 'support@shamiit.com'
        ELSE support_email
    END,
    updated_at = NOW()
WHERE COALESCE(company_name, '') ~* '(edushamiit|institute erp|shamiit innovation)'
   OR COALESCE(system_title, '') ~* '(edushamiit|institute erp)'
   OR COALESCE(support_email, '') ~* '(edushamiit|instituteerp)'
   OR support_email LIKE '%example.org';

UPDATE public.system_configurations
SET system_name = CASE
        WHEN COALESCE(system_name, '') ~* '(institute erp|edushamiit)'
        THEN REPLACE(REPLACE(system_name, 'Institute ERP', 'SHAMIIT Cloud'), 'EduSHAMIIT', 'SHAMIIT')
        ELSE system_name
    END,
    system_title = CASE
        WHEN COALESCE(system_title, '') ~* '(institute erp|edushamiit)'
        THEN REPLACE(REPLACE(system_title, 'Institute ERP', 'SHAMIIT'), 'EduSHAMIIT', 'SHAMIIT')
        ELSE system_title
    END,
    contact_email = CASE
        WHEN COALESCE(contact_email, '') ~* '(instituteerp|edushamiit)'
        THEN 'support@shamiit.com'
        ELSE contact_email
    END,
    updated_at = NOW()
WHERE COALESCE(system_name, '') ~* '(institute erp|edushamiit)'
   OR COALESCE(system_title, '') ~* '(institute erp|edushamiit)'
   OR COALESCE(contact_email, '') ~* '(instituteerp|edushamiit)';
