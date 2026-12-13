-- Idempotent update of default non-secret SMTP metadata for SHAMIIT Master & Platform portals (SSL/TLS port 465).
-- Live credentials (SMTP_USER / SMTP_PASS / overrides) are stored encrypted in Vault / platform_vault_secrets.

UPDATE public.platform_settings
SET value_json = jsonb_set(
        jsonb_set(
            jsonb_set(
                jsonb_set(
                    jsonb_set(
                        COALESCE(value_json, '{}'::jsonb),
                        '{host}', '"mail.shamiit.com"'::jsonb, true
                    ),
                    '{port}', '465'::jsonb, true
                ),
                '{encryption}', '"SSL/TLS"'::jsonb, true
            ),
            '{sender_email}', '"support@shamiit.com"'::jsonb, true
        ),
        '{sender_name}', '"SHAMIIT"'::jsonb, true
    ) || '{"provider": "SMTP", "has_api_secret": true}'::jsonb,
    updated_at = NOW()
WHERE setting_key = 'email_provider'
  AND (
      value_json->>'host' IN ('smtp.gmail.com', 'smtp.shamiit-infra.com', '')
      OR value_json->>'sender_email' IN ('noreply@edushamiit.com', 'binaftab936@gmail.com', '')
      OR value_json IS NULL
  );
