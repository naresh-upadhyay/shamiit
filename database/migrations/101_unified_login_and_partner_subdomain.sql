-- =============================================================================
-- Migration 101: Unified /login & /reset-password Slugs + Partner Portal Domain
-- Bundle Enrichment + Clean Stale Footer /partner/login Links
-- =============================================================================

BEGIN;

-- -----------------------------------------------------------------------------
-- 1. Unify Welcome Email Login & Reset Paths (`/login` & `/reset-password`)
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_master_welcome_email_context(
    p_scope TEXT DEFAULT 'master',
    p_partner_id UUID DEFAULT NULL,
    p_request_host TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
AS $fn$
DECLARE
    v_scope TEXT := LOWER(COALESCE(NULLIF(BTRIM(p_scope), ''), 'master'));
    v_partner RECORD;
    v_dom_domain TEXT := NULL;
    v_enforce_https BOOLEAN := TRUE;
    v_org_name TEXT := 'SHAMIIT Cloud';
    v_org_code TEXT := 'SHAMIIT';
    v_logo_url TEXT := '';
    v_brand_color TEXT := '#4F46E5';
    v_support_email TEXT := 'support@shamiit.com';
    v_support_phone TEXT := '';
    v_tagline TEXT := 'Master Control Plane • Enterprise Cloud ERP';
    v_host TEXT := '';
    v_scheme TEXT := 'https';
    v_base_url TEXT := '';
    v_login_path TEXT := '/login';
    v_reset_path TEXT := '/reset-password';
BEGIN
    IF p_partner_id IS NOT NULL THEN
        SELECT id, partner_code, company_name, owner_email, owner_phone, primary_domain, branding_json
        INTO v_partner
        FROM public.master_partners
        WHERE id = p_partner_id AND deleted_at IS NULL
        LIMIT 1;

        SELECT domain, COALESCE(enforce_https, TRUE)
        INTO v_dom_domain, v_enforce_https
        FROM public.partner_domains
        WHERE partner_id = p_partner_id
          AND is_active = TRUE
        ORDER BY is_primary DESC, verified_at DESC NULLS LAST, created_at ASC
        LIMIT 1;

        IF v_partner.id IS NOT NULL THEN
            v_org_name := COALESCE(NULLIF(BTRIM(v_partner.company_name), ''), 'SHAMIIT Partner');
            v_org_code := COALESCE(NULLIF(BTRIM(v_partner.partner_code), ''), '');
            v_support_email := COALESCE(NULLIF(BTRIM(v_partner.owner_email), ''), 'support@shamiit.com');
            v_support_phone := COALESCE(NULLIF(BTRIM(v_partner.owner_phone), ''), '');
            v_logo_url := COALESCE(NULLIF(BTRIM(v_partner.branding_json ->> 'logo_url'), ''), '');
            v_brand_color := COALESCE(NULLIF(BTRIM(v_partner.branding_json ->> 'primary_color'), ''), '#4F46E5');
            v_tagline := COALESCE(NULLIF(BTRIM(v_partner.branding_json ->> 'tagline'), ''), 'SaaS Partner Control Plane');
            v_host := COALESCE(
                NULLIF(BTRIM(v_dom_domain), ''),
                NULLIF(BTRIM(v_partner.primary_domain), ''),
                NULLIF(BTRIM(p_request_host), ''),
                'shamiit.com'
            );
        END IF;
    ELSE
        v_host := COALESCE(NULLIF(BTRIM(p_request_host), ''), 'shamiit.com');
        IF v_scope = 'platform' THEN
            v_tagline := 'Platform Operations Control Plane';
        ELSE
            v_tagline := 'Master Control Plane • Company Portal';
        END IF;
        v_login_path := '/login';
        v_reset_path := '/reset-password';
    END IF;

    IF v_enforce_https IS FALSE OR v_host LIKE 'localhost%' OR v_host LIKE '127.0.0.1%' THEN
        v_scheme := 'http';
    END IF;

    IF v_host ~* '^https?://' THEN
        v_base_url := REGEXP_REPLACE(v_host, '/+$', '');
    ELSE
        v_base_url := v_scheme || '://' || REGEXP_REPLACE(v_host, '/+$', '');
    END IF;

    RETURN jsonb_build_object(
        'org_type', v_scope,
        'org_name', v_org_name,
        'org_code', v_org_code,
        'logo_url', v_logo_url,
        'brand_color', v_brand_color,
        'support_email', v_support_email,
        'support_phone', v_support_phone,
        'tagline', v_tagline,
        'portal_base_url', v_base_url,
        'login_url', v_base_url || v_login_path,
        'reset_password_url', v_base_url || v_reset_path
    );
END;
$fn$;

-- -----------------------------------------------------------------------------
-- 2. Enrich Partner Application Bundle with Partner Portal Domain & Login URL
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_partner_app_get_bundle(
    p_app_id UUID,
    p_include_internal BOOLEAN DEFAULT FALSE
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_app JSONB;
    v_kyc JSONB;
    v_docs JSONB;
    v_loan JSONB;
    v_payments JSONB;
    v_latest_pay JSONB;
    v_history JSONB;
    v_partner_domain TEXT := '';
    v_portal_login_url TEXT := '';
BEGIN
    SELECT to_jsonb(a) || jsonb_build_object(
        'id', a.id::text,
        'id_str', a.id::text,
        'zone_id', a.zone_id::text,
        'zone_id_str', a.zone_id::text,
        'plan_id', a.plan_id::text,
        'plan_id_str', a.plan_id::text,
        'partner_id', a.partner_id::text,
        'partner_id_str', a.partner_id::text,
        'assigned_reviewer_id', a.assigned_reviewer_id::text,
        'base_amount', a.base_amount::float8,
        'zone_surcharge', a.zone_surcharge::float8,
        'discount_amount', a.discount_amount::float8,
        'tax_amount', a.tax_amount::float8,
        'total_payable', a.total_payable::float8
    ) INTO v_app
    FROM public.partner_applications a
    WHERE a.id = p_app_id AND a.deleted_at IS NULL;

    IF v_app IS NULL THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Partner application not found');
    END IF;

    IF NULLIF(v_app ->> 'partner_id', '') IS NOT NULL THEN
        SELECT COALESCE(
            NULLIF(BTRIM((
                SELECT pd.domain
                FROM public.partner_domains pd
                WHERE pd.partner_id = mp.id AND pd.is_active = TRUE
                ORDER BY pd.is_primary DESC, pd.created_at ASC
                LIMIT 1
            )), ''),
            NULLIF(BTRIM(mp.primary_domain), ''),
            ''
        )
        INTO v_partner_domain
        FROM public.master_partners mp
        WHERE mp.id = (v_app ->> 'partner_id')::uuid
          AND mp.deleted_at IS NULL
        LIMIT 1;

        v_partner_domain := COALESCE(v_partner_domain, '');
        IF v_partner_domain <> '' THEN
            v_portal_login_url := 'https://' || v_partner_domain || '/login';
        END IF;
    END IF;

    v_app := v_app || jsonb_build_object(
        'primary_domain', v_partner_domain,
        'portal_login_url', v_portal_login_url
    );

    IF NOT COALESCE(p_include_internal, FALSE) THEN
        v_app := v_app - 'internal_notes' - 'resume_token_hash';
    END IF;

    SELECT jsonb_build_object(
        'id', k.id::text,
        'pan_masked', k.pan_masked,
        'pan_verified', k.pan_verified,
        'aadhaar_last4', k.aadhaar_last4,
        'aadhaar_token_ref', CASE WHEN COALESCE(p_include_internal, FALSE) THEN k.aadhaar_token_ref ELSE NULL END,
        'aadhaar_verified', k.aadhaar_verified,
        'gstin', k.gstin,
        'gst_verified', k.gst_verified,
        'business_reg_number', k.business_reg_number,
        'verification_status', k.verification_status,
        'reviewer_notes', CASE WHEN COALESCE(p_include_internal, FALSE) THEN k.reviewer_notes ELSE NULL END,
        'public_notes', k.public_notes,
        'verified_at', k.verified_at
    ) INTO v_kyc
    FROM public.partner_kyc_records k
    WHERE k.application_id = p_app_id;

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', d.id::text,
        'document_type', d.document_type,
        'file_name', d.file_name,
        'mime_type', d.mime_type,
        'file_size_bytes', d.file_size_bytes,
        'review_status', d.review_status,
        'reviewer_notes', d.reviewer_notes,
        'created_at', d.created_at
    ) ORDER BY d.created_at DESC), '[]'::jsonb)
    INTO v_docs
    FROM public.partner_documents d
    WHERE d.application_id = p_app_id;

    SELECT to_jsonb(l) || jsonb_build_object(
        'id', l.id::text,
        'application_id', l.application_id::text,
        'assigned_finance_reviewer_id', l.assigned_finance_reviewer_id::text,
        'requested_financing_amount', l.requested_financing_amount::float8
    ) INTO v_loan
    FROM public.partner_loan_applications l
    WHERE l.application_id = p_app_id;

    IF v_loan IS NOT NULL AND NOT COALESCE(p_include_internal, FALSE) THEN
        v_loan := v_loan - 'internal_comments' - 'assigned_finance_reviewer_id';
    END IF;

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', p.id::text,
        'transaction_ref', p.transaction_ref,
        'total_amount', p.total_amount::float8,
        'payment_method', p.payment_method,
        'gateway_name', p.gateway_name,
        'gateway_provider', p.gateway_provider,
        'gateway_payment_id', p.gateway_payment_id,
        'status', p.status,
        'paid_at', p.paid_at,
        'created_at', p.created_at
    ) ORDER BY p.created_at DESC), '[]'::jsonb)
    INTO v_payments
    FROM public.partner_payments p
    WHERE p.application_id = p_app_id;

    v_latest_pay := CASE WHEN jsonb_array_length(v_payments) > 0 THEN v_payments -> 0 ELSE NULL END;

    SELECT COALESCE(jsonb_agg(q ORDER BY q.created_at DESC), '[]'::jsonb)
    INTO v_history
    FROM (
        SELECT h.previous_status, h.new_status,
               CASE WHEN COALESCE(p_include_internal, FALSE) THEN h.actor_email ELSE NULL END AS actor_email,
               CASE WHEN COALESCE(p_include_internal, FALSE) THEN h.actor_role ELSE NULL END AS actor_role,
               h.reason, h.is_public, h.created_at
        FROM public.partner_status_history h
        WHERE h.application_id = p_app_id
          AND (COALESCE(p_include_internal, FALSE) OR h.is_public = TRUE)
        ORDER BY h.created_at DESC
        LIMIT 30
    ) q;

    RETURN jsonb_build_object(
        'success', TRUE,
        'data', jsonb_build_object(
            'application', v_app,
            'kyc', v_kyc,
            'documents', v_docs,
            'loan', v_loan,
            'latest_payment', v_latest_pay,
            'payments', v_payments,
            'history', v_history
        )
    );
END;
$$;

-- -----------------------------------------------------------------------------
-- 3. Remove stale '/partner/login' footer link from website_settings
-- -----------------------------------------------------------------------------
UPDATE public.website_settings
SET value_json = jsonb_set(
    value_json,
    '{legal_links}',
    COALESCE((
        SELECT jsonb_agg(
            CASE
                WHEN COALESCE(elem->>'route', '') IN ('/partner/login', '/platform/login')
                THEN jsonb_build_object('label', 'Partner Activation', 'route', '/activate-partner')
                ELSE elem
            END
        )
        FROM jsonb_array_elements(value_json->'legal_links') AS elem
    ), value_json->'legal_links')
),
    updated_at = NOW()
WHERE setting_key = 'footer'
  AND value_json ? 'legal_links'
  AND (value_json::text LIKE '%/partner/login%' OR value_json::text LIKE '%/platform/login%');

COMMIT;
