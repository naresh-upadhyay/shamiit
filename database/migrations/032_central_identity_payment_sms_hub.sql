-- ============================================================================
-- Migration 032: Central Identity Provider, Unified Org/Domain Graph,
-- Generic Payment Bridge Hub, Generic SMS Gateway Hub & Webhook Outbox
-- ============================================================================

-- 1. RSA/JWK Signing Keys (Shared across API workers for RS256 OIDC + JWKS)
CREATE TABLE IF NOT EXISTS public.central_signing_keys (
    kid text PRIMARY KEY,
    alg text NOT NULL DEFAULT 'RS256',
    use text NOT NULL DEFAULT 'sig',
    private_pem text NOT NULL,
    public_pem text NOT NULL,
    jwk_json jsonb NOT NULL DEFAULT '{}'::jsonb,
    is_active boolean NOT NULL DEFAULT true,
    created_at timestamp with time zone NOT NULL DEFAULT now()
);

-- 2. Unified Hierarchical Organization Registry (Company HQ -> Partner -> Institute -> Sub-Org -> External Client)
CREATE TABLE IF NOT EXISTS public.central_organizations (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    parent_org_id uuid REFERENCES public.central_organizations(id) ON DELETE SET NULL,
    root_partner_id uuid,
    external_org_id uuid,
    org_type text NOT NULL DEFAULT 'INSTITUTE',
    app_code text NOT NULL DEFAULT 'master',
    name text NOT NULL,
    code text NOT NULL DEFAULT '',
    status text NOT NULL DEFAULT 'active',
    primary_domain text NOT NULL DEFAULT '',
    logo_url text,
    owner_email text NOT NULL DEFAULT '',
    owner_name text NOT NULL DEFAULT '',
    product_api_base_url text NOT NULL DEFAULT '',
    webhook_url text NOT NULL DEFAULT '',
    webhook_secret text NOT NULL DEFAULT '',
    allow_shared_sms_relay boolean NOT NULL DEFAULT false,
    metadata_json jsonb NOT NULL DEFAULT '{}'::jsonb,
    created_at timestamp with time zone NOT NULL DEFAULT now(),
    updated_at timestamp with time zone NOT NULL DEFAULT now(),
    deleted_at timestamp with time zone,
    CONSTRAINT central_organizations_type_check CHECK (
        org_type = ANY (ARRAY['COMPANY_HQ'::text, 'PARTNER'::text, 'INSTITUTE'::text, 'SUB_ORGANIZATION'::text, 'EXTERNAL_CLIENT'::text])
    )
);

CREATE INDEX IF NOT EXISTS idx_central_orgs_parent ON public.central_organizations (parent_org_id) WHERE deleted_at IS NULL;
CREATE INDEX IF NOT EXISTS idx_central_orgs_type ON public.central_organizations (org_type, status) WHERE deleted_at IS NULL;
CREATE INDEX IF NOT EXISTS idx_central_orgs_ext ON public.central_organizations (external_org_id) WHERE external_org_id IS NOT NULL;

-- 3. Unified Domain Registry across Company HQ, Partners, Institutes & Custom Apps
CREATE TABLE IF NOT EXISTS public.central_organization_domains (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id uuid NOT NULL REFERENCES public.central_organizations(id) ON DELETE CASCADE,
    domain text NOT NULL,
    portal_type text NOT NULL DEFAULT 'partner',
    app_code text NOT NULL DEFAULT 'master',
    is_primary boolean NOT NULL DEFAULT true,
    is_active boolean NOT NULL DEFAULT true,
    enforce_https boolean NOT NULL DEFAULT true,
    dns_status text NOT NULL DEFAULT 'pending',
    tls_status text NOT NULL DEFAULT 'pending',
    verification_token text NOT NULL DEFAULT '',
    created_at timestamp with time zone NOT NULL DEFAULT now(),
    updated_at timestamp with time zone NOT NULL DEFAULT now(),
    CONSTRAINT central_organization_domains_domain_key UNIQUE (domain)
);

CREATE INDEX IF NOT EXISTS idx_central_org_domains_org ON public.central_organization_domains (org_id);
CREATE INDEX IF NOT EXISTS idx_central_org_domains_lookup ON public.central_organization_domains (LOWER(domain)) WHERE is_active = true;

-- 4. Canonical Global Identities & Multi-Organization Memberships
CREATE TABLE IF NOT EXISTS public.central_identities (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    auth_user_id uuid,
    email text NOT NULL,
    phone text NOT NULL DEFAULT '',
    full_name text NOT NULL DEFAULT '',
    avatar_url text,
    password_hash text,
    mfa_enabled boolean NOT NULL DEFAULT false,
    mfa_secret text,
    mfa_backup_codes jsonb NOT NULL DEFAULT '[]'::jsonb,
    source_stack text NOT NULL DEFAULT 'master',
    status text NOT NULL DEFAULT 'active',
    last_login_at timestamp with time zone,
    last_login_ip text,
    created_at timestamp with time zone NOT NULL DEFAULT now(),
    updated_at timestamp with time zone NOT NULL DEFAULT now(),
    deleted_at timestamp with time zone
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_central_identities_email_uniq
    ON public.central_identities (LOWER(email)) WHERE deleted_at IS NULL;
CREATE INDEX IF NOT EXISTS idx_central_identities_auth_uid
    ON public.central_identities (auth_user_id) WHERE auth_user_id IS NOT NULL;

CREATE TABLE IF NOT EXISTS public.central_identity_memberships (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    identity_id uuid NOT NULL REFERENCES public.central_identities(id) ON DELETE CASCADE,
    org_id uuid NOT NULL REFERENCES public.central_organizations(id) ON DELETE CASCADE,
    external_user_id uuid,
    role_code text NOT NULL DEFAULT 'user',
    portal_scope text NOT NULL DEFAULT 'admin',
    app_code text NOT NULL DEFAULT 'edushamiit_admin',
    department text NOT NULL DEFAULT '',
    designation text NOT NULL DEFAULT '',
    is_primary boolean NOT NULL DEFAULT true,
    status text NOT NULL DEFAULT 'active',
    metadata_json jsonb NOT NULL DEFAULT '{}'::jsonb,
    created_at timestamp with time zone NOT NULL DEFAULT now(),
    updated_at timestamp with time zone NOT NULL DEFAULT now(),
    CONSTRAINT central_identity_memberships_uniq UNIQUE (identity_id, org_id, portal_scope)
);

CREATE INDEX IF NOT EXISTS idx_central_memberships_org ON public.central_identity_memberships (org_id, status);
CREATE INDEX IF NOT EXISTS idx_central_memberships_ext_uid ON public.central_identity_memberships (external_user_id) WHERE external_user_id IS NOT NULL;

-- 5. Central SSO Sessions (Single Source of Truth for global session revocation)
CREATE TABLE IF NOT EXISTS public.central_sessions (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    identity_id uuid NOT NULL REFERENCES public.central_identities(id) ON DELETE CASCADE,
    active_org_id uuid NOT NULL REFERENCES public.central_organizations(id) ON DELETE CASCADE,
    app_code text NOT NULL DEFAULT 'master',
    portal_scope text NOT NULL DEFAULT 'master',
    issued_domain text NOT NULL DEFAULT '',
    ip_address text NOT NULL DEFAULT '127.0.0.1',
    user_agent text NOT NULL DEFAULT '',
    is_revoked boolean NOT NULL DEFAULT false,
    revoked_reason text,
    expires_at timestamp with time zone NOT NULL,
    last_seen_at timestamp with time zone NOT NULL DEFAULT now(),
    created_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_central_sessions_identity ON public.central_sessions (identity_id, is_revoked, expires_at);

-- 6. Downstream Microservice Clients & Signed Webhook Transactional Outbox
CREATE TABLE IF NOT EXISTS public.central_service_clients (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    client_code text NOT NULL UNIQUE,
    name text NOT NULL,
    app_type text NOT NULL DEFAULT 'backend_service',
    base_url text NOT NULL DEFAULT '',
    webhook_url text NOT NULL DEFAULT '',
    is_active boolean NOT NULL DEFAULT true,
    allowed_scopes jsonb NOT NULL DEFAULT '["identity:read","payment:hub","sms:hub"]'::jsonb,
    metadata_json jsonb NOT NULL DEFAULT '{}'::jsonb,
    created_at timestamp with time zone NOT NULL DEFAULT now(),
    updated_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.central_webhook_outbox (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id uuid,
    target_service text NOT NULL DEFAULT 'edushamiit_backend',
    event_type text NOT NULL,
    target_url text NOT NULL,
    payload jsonb NOT NULL DEFAULT '{}'::jsonb,
    status text NOT NULL DEFAULT 'PENDING',
    attempts integer NOT NULL DEFAULT 0,
    max_attempts integer NOT NULL DEFAULT 6,
    next_retry_at timestamp with time zone NOT NULL DEFAULT now(),
    last_http_status integer,
    last_error text,
    delivered_at timestamp with time zone,
    created_at timestamp with time zone NOT NULL DEFAULT now(),
    updated_at timestamp with time zone NOT NULL DEFAULT now(),
    CONSTRAINT central_webhook_outbox_status_check CHECK (
        status = ANY (ARRAY['PENDING'::text, 'DELIVERED'::text, 'RETRYING'::text, 'DEAD_LETTER'::text])
    )
);

CREATE INDEX IF NOT EXISTS idx_central_webhook_outbox_pending
    ON public.central_webhook_outbox (status, next_retry_at)
    WHERE status IN ('PENDING', 'RETRYING');

-- 7. Expand OTP table scope to support centralized 'identity' challenges
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'platform_auth_otps_scope_check') THEN
        ALTER TABLE public.platform_auth_otps DROP CONSTRAINT platform_auth_otps_scope_check;
    END IF;
    ALTER TABLE public.platform_auth_otps
        ADD CONSTRAINT platform_auth_otps_scope_check
        CHECK (scope = ANY (ARRAY['master'::text, 'platform'::text, 'identity'::text]));
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

-- 8. Generalize Payment Bridge & SMS Gateway tables for Company HQ, Partners, Institutes & Sub-Orgs
DO $$
DECLARE
    v_tbl text;
    v_con record;
BEGIN
    -- Make payment_intents.student_id nullable so generic org invoices/payments need no fake student_id
    BEGIN
        ALTER TABLE public.payment_intents ALTER COLUMN student_id DROP NOT NULL;
    EXCEPTION WHEN undefined_column THEN NULL;
    END;

    -- Drop restrictive cross-product FKs referencing student_fee_invoices / profiles / institutes on payment_* and sms_gateway_*
    FOR v_con IN
        SELECT conname, conrelid::regclass::text AS tbl_name
        FROM pg_constraint
        WHERE contype = 'f'
          AND (
              conrelid::regclass::text LIKE 'public.payment\_%' ESCAPE '\'
              OR conrelid::regclass::text LIKE 'public.sms\_gateway\_%' ESCAPE '\'
              OR conrelid::regclass::text LIKE 'payment\_%' ESCAPE '\'
              OR conrelid::regclass::text LIKE 'sms\_gateway\_%' ESCAPE '\'
          )
          AND (
              pg_get_constraintdef(oid) LIKE '%REFERENCES public.profiles%'
              OR pg_get_constraintdef(oid) LIKE '%REFERENCES profiles%'
              OR pg_get_constraintdef(oid) LIKE '%REFERENCES public.student_fee_invoices%'
              OR pg_get_constraintdef(oid) LIKE '%REFERENCES student_fee_invoices%'
              OR pg_get_constraintdef(oid) LIKE '%REFERENCES public.institutes%'
              OR pg_get_constraintdef(oid) LIKE '%REFERENCES institutes%'
          )
    LOOP
        EXECUTE format('ALTER TABLE %s DROP CONSTRAINT IF EXISTS %I', v_con.tbl_name, v_con.conname);
    END LOOP;
END $$;

ALTER TABLE public.payment_bridge_devices
    ADD COLUMN IF NOT EXISTS org_id uuid,
    ADD COLUMN IF NOT EXISTS org_type text DEFAULT 'INSTITUTE',
    ADD COLUMN IF NOT EXISTS source_app text DEFAULT 'master',
    ADD COLUMN IF NOT EXISTS registered_by_identity_id uuid;

ALTER TABLE public.payment_bridge_settings
    ADD COLUMN IF NOT EXISTS org_id uuid,
    ADD COLUMN IF NOT EXISTS org_type text DEFAULT 'INSTITUTE';

ALTER TABLE public.payment_bridge_settings
    ALTER COLUMN server_url SET DEFAULT 'https://shamiit.com/api/v1/payment-bridge';

UPDATE public.payment_bridge_settings
SET server_url = 'https://shamiit.com/api/v1/payment-bridge'
WHERE server_url IS NULL
   OR TRIM(server_url) = ''
   OR server_url LIKE '%erp.edushamiit.in%'
   OR server_url LIKE '%eduapi.shamiit.com%';

ALTER TABLE public.payment_intents
    ADD COLUMN IF NOT EXISTS org_id uuid,
    ADD COLUMN IF NOT EXISTS org_type text DEFAULT 'INSTITUTE',
    ADD COLUMN IF NOT EXISTS source_app text DEFAULT 'master',
    ADD COLUMN IF NOT EXISTS entity_type text DEFAULT 'custom',
    ADD COLUMN IF NOT EXISTS entity_id text,
    ADD COLUMN IF NOT EXISTS payer_name text,
    ADD COLUMN IF NOT EXISTS callback_url text;

ALTER TABLE public.payment_notification_events
    ADD COLUMN IF NOT EXISTS org_id uuid,
    ADD COLUMN IF NOT EXISTS source_app text DEFAULT 'master';

ALTER TABLE public.payment_transactions
    ADD COLUMN IF NOT EXISTS org_id uuid,
    ADD COLUMN IF NOT EXISTS source_app text DEFAULT 'master',
    ADD COLUMN IF NOT EXISTS entity_type text DEFAULT 'custom',
    ADD COLUMN IF NOT EXISTS entity_id text;

ALTER TABLE public.payment_unmatched_transactions
    ADD COLUMN IF NOT EXISTS org_id uuid;
ALTER TABLE public.payment_manual_reviews
    ADD COLUMN IF NOT EXISTS org_id uuid;
ALTER TABLE public.payment_bridge_monitored_apps
    ADD COLUMN IF NOT EXISTS org_id uuid;
ALTER TABLE public.payment_bridge_custom_parsers
    ADD COLUMN IF NOT EXISTS org_id uuid;

ALTER TABLE public.sms_gateway_devices
    ADD COLUMN IF NOT EXISTS org_id uuid,
    ADD COLUMN IF NOT EXISTS org_type text DEFAULT 'INSTITUTE',
    ADD COLUMN IF NOT EXISTS source_app text DEFAULT 'master',
    ADD COLUMN IF NOT EXISTS allow_shared_relay boolean NOT NULL DEFAULT false,
    ADD COLUMN IF NOT EXISTS registered_by_identity_id uuid;

ALTER TABLE public.sms_gateway_settings
    ADD COLUMN IF NOT EXISTS org_id uuid,
    ADD COLUMN IF NOT EXISTS org_type text DEFAULT 'INSTITUTE',
    ADD COLUMN IF NOT EXISTS callback_url text;

ALTER TABLE public.sms_gateway_settings
    ALTER COLUMN server_url SET DEFAULT 'https://shamiit.com/api/v1';

UPDATE public.sms_gateway_settings
SET server_url = 'https://shamiit.com/api/v1'
WHERE server_url IS NULL
   OR TRIM(server_url) = ''
   OR server_url LIKE '%sms.shamiit.com%'
   OR server_url LIKE '%eduapi.shamiit.com%';

ALTER TABLE public.sms_gateway_messages
    ADD COLUMN IF NOT EXISTS org_id uuid,
    ADD COLUMN IF NOT EXISTS requested_by_org_id uuid,
    ADD COLUMN IF NOT EXISTS source_app text DEFAULT 'master',
    ADD COLUMN IF NOT EXISTS external_queue_id uuid,
    ADD COLUMN IF NOT EXISTS callback_url text;

ALTER TABLE public.sms_gateway_sims
    ADD COLUMN IF NOT EXISTS org_id uuid;
ALTER TABLE public.sms_gateway_events
    ADD COLUMN IF NOT EXISTS org_id uuid;
ALTER TABLE public.sms_gateway_templates
    ADD COLUMN IF NOT EXISTS org_id uuid;
ALTER TABLE public.sms_gateway_automation_rules
    ADD COLUMN IF NOT EXISTS org_id uuid;

-- Backfill org_id from institute_id on existing rows
UPDATE public.payment_bridge_devices SET org_id = institute_id WHERE org_id IS NULL;
UPDATE public.payment_bridge_settings SET org_id = institute_id WHERE org_id IS NULL;
UPDATE public.payment_intents SET org_id = institute_id WHERE org_id IS NULL;
UPDATE public.payment_notification_events SET org_id = institute_id WHERE org_id IS NULL;
UPDATE public.payment_transactions SET org_id = institute_id WHERE org_id IS NULL;
UPDATE public.payment_unmatched_transactions SET org_id = institute_id WHERE org_id IS NULL;
UPDATE public.payment_manual_reviews SET org_id = institute_id WHERE org_id IS NULL;
UPDATE public.payment_bridge_monitored_apps SET org_id = institute_id WHERE org_id IS NULL;
UPDATE public.payment_bridge_custom_parsers SET org_id = institute_id WHERE org_id IS NULL;

UPDATE public.sms_gateway_devices SET org_id = institute_id WHERE org_id IS NULL;
UPDATE public.sms_gateway_settings SET org_id = institute_id WHERE org_id IS NULL;
UPDATE public.sms_gateway_messages SET org_id = institute_id WHERE org_id IS NULL;
UPDATE public.sms_gateway_sims SET org_id = institute_id WHERE org_id IS NULL;
UPDATE public.sms_gateway_events SET org_id = institute_id WHERE org_id IS NULL;
UPDATE public.sms_gateway_templates SET org_id = institute_id WHERE org_id IS NULL;
UPDATE public.sms_gateway_automation_rules SET org_id = institute_id WHERE org_id IS NULL;

-- 9. Backfill Unified Organizations, Domains & Identities from existing Master + Partner + Institute data
INSERT INTO public.central_organizations (
    id, parent_org_id, root_partner_id, external_org_id, org_type, app_code,
    name, code, status, primary_domain, logo_url, owner_email, owner_name,
    allow_shared_sms_relay, created_at, updated_at
)
VALUES (
    '00000000-0000-0000-0000-000000000001'::uuid,
    NULL,
    NULL,
    '00000000-0000-0000-0000-000000000001'::uuid,
    'COMPANY_HQ',
    'master',
    'Shami Innovation & Technologies LLP',
    'SHAMIIT-HQ',
    'active',
    'shamiit.com',
    NULL,
    'owner@shamiit.com',
    'Naresh Upadhyay',
    TRUE,
    NOW(),
    NOW()
)
ON CONFLICT (id) DO UPDATE SET
    name = EXCLUDED.name,
    org_type = 'COMPANY_HQ',
    app_code = 'master',
    primary_domain = 'shamiit.com',
    updated_at = NOW();

-- All Partners under Company HQ
INSERT INTO public.central_organizations (
    id, parent_org_id, root_partner_id, external_org_id, org_type, app_code,
    name, code, status, primary_domain, owner_email, owner_name,
    metadata_json, created_at, updated_at, deleted_at
)
SELECT
    mp.id,
    '00000000-0000-0000-0000-000000000001'::uuid,
    mp.id,
    mp.id,
    'PARTNER',
    'edushamiit_partners',
    mp.company_name,
    COALESCE(mp.partner_code, ''),
    COALESCE(mp.status, 'active'),
    LOWER(TRIM(COALESCE(mp.primary_domain, ''))),
    LOWER(TRIM(COALESCE(mp.owner_email, ''))),
    COALESCE(mp.owner_name, ''),
    jsonb_build_object(
        'plan_code', mp.plan_code,
        'region', mp.region,
        'max_institutes_quota', mp.max_institutes_quota,
        'branding', COALESCE(mp.branding_json, '{}'::jsonb)
    ),
    mp.created_at,
    mp.updated_at,
    mp.deleted_at
FROM public.master_partners mp
ON CONFLICT (id) DO UPDATE SET
    name = EXCLUDED.name,
    code = EXCLUDED.code,
    status = EXCLUDED.status,
    primary_domain = EXCLUDED.primary_domain,
    owner_email = EXCLUDED.owner_email,
    owner_name = EXCLUDED.owner_name,
    metadata_json = EXCLUDED.metadata_json,
    deleted_at = EXCLUDED.deleted_at,
    updated_at = NOW();

-- Any remaining non-HQ institutes not already registered as Partners
INSERT INTO public.central_organizations (
    id, parent_org_id, root_partner_id, external_org_id, org_type, app_code,
    name, code, status, primary_domain, logo_url, owner_email,
    created_at, updated_at, deleted_at
)
SELECT
    i.id,
    '00000000-0000-0000-0000-000000000001'::uuid,
    NULL,
    i.id,
    'INSTITUTE',
    'edushamiit_admin',
    i.name,
    COALESCE(i.institute_code, ''),
    COALESCE(i.subscription_status, 'active'),
    LOWER(TRIM(COALESCE(i.custom_domain, ''))),
    i.logo_url,
    LOWER(TRIM(COALESCE(i.institute_email, ''))),
    i.created_at,
    i.updated_at,
    i.deleted_at
FROM public.institutes i
WHERE i.id <> '00000000-0000-0000-0000-000000000001'::uuid
  AND NOT EXISTS (SELECT 1 FROM public.central_organizations co WHERE co.id = i.id)
ON CONFLICT (id) DO NOTHING;

-- Mirror Domains (shamiit.com + partner_domains + institute_domains)
INSERT INTO public.central_organization_domains (
    org_id, domain, portal_type, app_code, is_primary, is_active, enforce_https, dns_status, tls_status, verification_token
)
VALUES (
    '00000000-0000-0000-0000-000000000001'::uuid,
    'shamiit.com',
    'master',
    'master',
    TRUE,
    TRUE,
    TRUE,
    'verified',
    'active',
    'shamiit-root-verified'
)
ON CONFLICT (domain) DO NOTHING;

INSERT INTO public.central_organization_domains (
    org_id, domain, portal_type, app_code, is_primary, is_active, enforce_https, dns_status, tls_status, verification_token
)
SELECT
    pd.partner_id,
    LOWER(TRIM(pd.domain)),
    CASE WHEN pd.portal_role = 'partners_console' THEN 'partner' ELSE COALESCE(NULLIF(pd.portal_role, ''), 'partner') END,
    'edushamiit_partners',
    pd.is_primary,
    pd.is_active,
    pd.enforce_https,
    pd.dns_status,
    pd.tls_status,
    pd.verification_token
FROM public.partner_domains pd
JOIN public.central_organizations co ON co.id = pd.partner_id
WHERE TRIM(COALESCE(pd.domain, '')) <> ''
ON CONFLICT (domain) DO UPDATE SET
    org_id = EXCLUDED.org_id,
    is_active = EXCLUDED.is_active,
    enforce_https = EXCLUDED.enforce_https,
    dns_status = EXCLUDED.dns_status,
    tls_status = EXCLUDED.tls_status,
    updated_at = NOW();

INSERT INTO public.central_organization_domains (
    org_id, domain, portal_type, app_code, is_primary, is_active, enforce_https, dns_status, tls_status, verification_token
)
SELECT
    d.institute_id,
    LOWER(TRIM(d.domain)),
    COALESCE(NULLIF(d.portal_type, ''), 'admin'),
    CASE WHEN COALESCE(d.portal_type, '') IN ('partner', 'partners_console') THEN 'edushamiit_partners' ELSE 'edushamiit_admin' END,
    d.is_primary,
    d.is_active,
    d.enforce_https,
    d.dns_status,
    d.tls_status,
    COALESCE(d.verification_token, '')
FROM public.institute_domains d
JOIN public.central_organizations co ON co.id = d.institute_id
WHERE TRIM(COALESCE(d.domain, '')) <> ''
ON CONFLICT (domain) DO NOTHING;

-- Backfill Master Company Users -> central_identities + memberships
INSERT INTO public.central_identities (
    id, auth_user_id, email, phone, full_name, avatar_url, password_hash,
    mfa_enabled, mfa_secret, mfa_backup_codes, source_stack, status, last_login_at
)
SELECT
    mu.id,
    mu.auth_user_id,
    LOWER(TRIM(mu.email)),
    COALESCE(mu.phone, ''),
    mu.full_name,
    mu.avatar_url,
    mu.password_hash,
    mu.mfa_enabled,
    mu.mfa_secret,
    COALESCE(mu.mfa_backup_codes, '[]'::jsonb),
    'master',
    mu.status,
    mu.last_login_at
FROM public.master_users mu
WHERE mu.deleted_at IS NULL AND TRIM(COALESCE(mu.email, '')) <> ''
ON CONFLICT (LOWER(email)) WHERE deleted_at IS NULL DO UPDATE SET
    auth_user_id = COALESCE(EXCLUDED.auth_user_id, central_identities.auth_user_id),
    full_name = COALESCE(NULLIF(EXCLUDED.full_name, ''), central_identities.full_name),
    password_hash = COALESCE(EXCLUDED.password_hash, central_identities.password_hash),
    updated_at = NOW();

INSERT INTO public.central_identity_memberships (
    identity_id, org_id, external_user_id, role_code, portal_scope, app_code, department, designation, is_primary, status
)
SELECT
    ci.id,
    '00000000-0000-0000-0000-000000000001'::uuid,
    mu.id,
    CASE WHEN mu.is_company_owner THEN 'super_admin' ELSE COALESCE(LOWER(r.code), 'admin') END,
    'master',
    'master',
    COALESCE(mu.department, ''),
    COALESCE(mu.designation, ''),
    TRUE,
    mu.status
FROM public.master_users mu
LEFT JOIN public.master_roles r ON r.id = mu.role_id
JOIN public.central_identities ci ON LOWER(ci.email) = LOWER(TRIM(mu.email)) AND ci.deleted_at IS NULL
WHERE mu.deleted_at IS NULL
ON CONFLICT (identity_id, org_id, portal_scope) DO UPDATE SET
    role_code = EXCLUDED.role_code,
    external_user_id = EXCLUDED.external_user_id,
    status = EXCLUDED.status,
    updated_at = NOW();

-- Backfill platform_users -> central_identities + memberships (Platform / Partner)
INSERT INTO public.central_identities (
    id, auth_user_id, email, phone, full_name, avatar_url,
    mfa_enabled, mfa_secret, mfa_backup_codes, source_stack, status, last_login_at
)
SELECT
    pu.id,
    pu.id,
    LOWER(TRIM(pu.email)),
    COALESCE(pu.phone, ''),
    COALESCE(pu.full_name, pu.email),
    pu.avatar_url,
    COALESCE(pu.mfa_enabled, FALSE),
    pu.mfa_secret_enc,
    COALESCE(pu.mfa_backup_codes, '[]'::jsonb),
    'master',
    COALESCE(pu.status, 'active'),
    pu.last_login_at
FROM public.platform_users pu
WHERE pu.deleted_at IS NULL AND TRIM(COALESCE(pu.email, '')) <> ''
ON CONFLICT (LOWER(email)) WHERE deleted_at IS NULL DO UPDATE SET
    auth_user_id = COALESCE(central_identities.auth_user_id, EXCLUDED.auth_user_id),
    full_name = COALESCE(NULLIF(central_identities.full_name, ''), EXCLUDED.full_name),
    updated_at = NOW();

INSERT INTO public.central_identity_memberships (
    identity_id, org_id, external_user_id, role_code, portal_scope, app_code, department, designation, is_primary, status
)
SELECT
    ci.id,
    '00000000-0000-0000-0000-000000000001'::uuid,
    pu.id,
    CASE WHEN COALESCE(pu.is_platform_owner, FALSE) THEN 'platform_owner' ELSE 'platform_staff' END,
    'platform',
    'master',
    COALESCE(pu.department, ''),
    COALESCE(pu.designation, ''),
    FALSE,
    COALESCE(pu.status, 'active')
FROM public.platform_users pu
JOIN public.central_identities ci ON LOWER(ci.email) = LOWER(TRIM(pu.email)) AND ci.deleted_at IS NULL
WHERE pu.deleted_at IS NULL
ON CONFLICT (identity_id, org_id, portal_scope) DO UPDATE SET
    role_code = EXCLUDED.role_code,
    external_user_id = EXCLUDED.external_user_id,
    updated_at = NOW();

-- Backfill profiles -> central_identities + memberships (Partner / Institute ERP users)
INSERT INTO public.central_identities (
    id, auth_user_id, email, phone, full_name, avatar_url,
    mfa_enabled, mfa_secret, mfa_backup_codes, source_stack, status
)
SELECT
    pr.id,
    pr.id,
    LOWER(TRIM(pr.email)),
    COALESCE(pr.phone, ''),
    COALESCE(pr.full_name, pr.email),
    pr.avatar_url,
    COALESCE(pr.two_factor_enabled, FALSE),
    pr.two_factor_secret,
    COALESCE(pr.two_factor_backup_codes, '[]'::jsonb),
    'master',
    LOWER(COALESCE(pr.status, 'active'))
FROM public.profiles pr
WHERE TRIM(COALESCE(pr.email, '')) <> ''
ON CONFLICT (LOWER(email)) WHERE deleted_at IS NULL DO NOTHING;

INSERT INTO public.central_identity_memberships (
    identity_id, org_id, external_user_id, role_code, portal_scope, app_code, department, designation, is_primary, status
)
SELECT
    ci.id,
    co.id,
    pr.id,
    LOWER(COALESCE(NULLIF(pr.role, ''), 'user')),
    CASE WHEN co.org_type = 'PARTNER' THEN 'partner' ELSE 'admin' END,
    CASE WHEN co.org_type = 'PARTNER' THEN 'edushamiit_partners' ELSE 'edushamiit_admin' END,
    COALESCE(pr.department, ''),
    COALESCE(pr.designation, ''),
    (co.org_type <> 'COMPANY_HQ'),
    LOWER(COALESCE(pr.status, 'active'))
FROM public.profiles pr
JOIN public.central_organizations co ON co.id = pr.institute_id
JOIN public.central_identities ci ON LOWER(ci.email) = LOWER(TRIM(pr.email)) AND ci.deleted_at IS NULL
WHERE TRIM(COALESCE(pr.email, '')) <> ''
ON CONFLICT (identity_id, org_id, portal_scope) DO UPDATE SET
    role_code = EXCLUDED.role_code,
    external_user_id = EXCLUDED.external_user_id,
    updated_at = NOW();

-- Seed Central Service Clients
INSERT INTO public.central_service_clients (client_code, name, app_type, allowed_scopes)
VALUES
    ('master_control_plane', 'SHAMIIT Master Company Portal', 'web_portal', '["identity:read","identity:write","payment:hub","sms:hub"]'::jsonb),
    ('edushamiit_backend', 'EduSHAMIIT Multi-Tenant Backend', 'backend_service', '["identity:read","identity:sync","payment:hub","sms:hub"]'::jsonb),
    ('edushamiit_partners', 'EduSHAMIIT Partners Portal', 'web_portal', '["identity:read","payment:hub","sms:hub"]'::jsonb),
    ('edushamiit_admin', 'EduSHAMIIT Institute Admin & Academic Portal', 'web_portal', '["identity:read","payment:hub","sms:hub"]'::jsonb),
    ('shamiit_payment_bridge', 'SHAMIIT Payment Bridge Android App', 'mobile_app', '["identity:read","payment:hub"]'::jsonb),
    ('shamiit_sms_gateway', 'SHAMIIT SMS Gateway Android App', 'mobile_app', '["identity:read","sms:hub"]'::jsonb)
ON CONFLICT (client_code) DO UPDATE SET
    name = EXCLUDED.name,
    app_type = EXCLUDED.app_type,
    allowed_scopes = EXCLUDED.allowed_scopes,
    updated_at = NOW();

-- 10. Permissions & Lookups for Central UI Screens
INSERT INTO public.master_permissions (key, module, label, description)
VALUES
    ('master.identity.manage', 'Security', 'Manage Central Identity & Orgs', 'Manage centralized SSO, organization graph, domains & service clients'),
    ('master.payment_bridge.manage', 'Billing', 'Manage Payment Bridge Hub', 'Monitor and manage Payment Bridge terminals, notifications & webhooks'),
    ('master.sms_gateway.manage', 'Governance', 'Manage SMS Gateway Hub', 'Monitor and manage SMS Gateway devices, SIMs, templates & queues')
ON CONFLICT (key) DO NOTHING;

DO $$
DECLARE
    v_hq uuid := '00000000-0000-0000-0000-000000000001'::uuid;
    v_key_org uuid;
    v_key_app uuid;
    v_key_wh uuid;
BEGIN
    SELECT id INTO v_key_org FROM public.lookup_keys WHERE institute_id = v_hq AND key_code = 'CENTRAL_ORG_TYPE' LIMIT 1;
    IF v_key_org IS NULL THEN
        INSERT INTO public.lookup_keys (institute_id, key_name, key_code, description, key_type, icon, status)
        VALUES (v_hq, 'Central Organization Type', 'CENTRAL_ORG_TYPE', 'Hierarchy tiers in SHAMIIT Central Identity Hub', 'SYSTEM', 'account_tree', 'ACTIVE')
        RETURNING id INTO v_key_org;
    END IF;
    INSERT INTO public.lookup_values (lookup_key_id, institute_id, value_name, value_code, status, sort_order)
    VALUES
        (v_key_org, v_hq, 'Company HQ', 'COMPANY_HQ', 'ACTIVE', 1),
        (v_key_org, v_hq, 'B2B Partner', 'PARTNER', 'ACTIVE', 2),
        (v_key_org, v_hq, 'Institute / Client Org', 'INSTITUTE', 'ACTIVE', 3),
        (v_key_org, v_hq, 'Sub-Organization', 'SUB_ORGANIZATION', 'ACTIVE', 4),
        (v_key_org, v_hq, 'External Client', 'EXTERNAL_CLIENT', 'ACTIVE', 5)
    ON CONFLICT DO NOTHING;

    SELECT id INTO v_key_app FROM public.lookup_keys WHERE institute_id = v_hq AND key_code = 'CENTRAL_APP_CODE' LIMIT 1;
    IF v_key_app IS NULL THEN
        INSERT INTO public.lookup_keys (institute_id, key_name, key_code, description, key_type, icon, status)
        VALUES (v_hq, 'SHAMIIT Ecosystem App', 'CENTRAL_APP_CODE', 'Applications federated with SHAMIIT Central Auth & Hubs', 'SYSTEM', 'apps', 'ACTIVE')
        RETURNING id INTO v_key_app;
    END IF;
    INSERT INTO public.lookup_values (lookup_key_id, institute_id, value_name, value_code, status, sort_order)
    VALUES
        (v_key_app, v_hq, 'SHAMIIT Master', 'master', 'ACTIVE', 1),
        (v_key_app, v_hq, 'EduSHAMIIT Partners', 'edushamiit_partners', 'ACTIVE', 2),
        (v_key_app, v_hq, 'EduSHAMIIT Admin', 'edushamiit_admin', 'ACTIVE', 3),
        (v_key_app, v_hq, 'Payment Bridge Mobile', 'shamiit_payment_bridge', 'ACTIVE', 4),
        (v_key_app, v_hq, 'SMS Gateway Mobile', 'shamiit_sms_gateway', 'ACTIVE', 5)
    ON CONFLICT DO NOTHING;

    SELECT id INTO v_key_wh FROM public.lookup_keys WHERE institute_id = v_hq AND key_code = 'WEBHOOK_OUTBOX_STATUS' LIMIT 1;
    IF v_key_wh IS NULL THEN
        INSERT INTO public.lookup_keys (institute_id, key_name, key_code, description, key_type, icon, status)
        VALUES (v_hq, 'Webhook Delivery Status', 'WEBHOOK_OUTBOX_STATUS', 'Outbound hub webhook delivery lifecycle states', 'SYSTEM', 'webhook', 'ACTIVE')
        RETURNING id INTO v_key_wh;
    END IF;
    INSERT INTO public.lookup_values (lookup_key_id, institute_id, value_name, value_code, status, sort_order)
    VALUES
        (v_key_wh, v_hq, 'Pending', 'PENDING', 'ACTIVE', 1),
        (v_key_wh, v_hq, 'Delivered', 'DELIVERED', 'ACTIVE', 2),
        (v_key_wh, v_hq, 'Retrying', 'RETRYING', 'ACTIVE', 3),
        (v_key_wh, v_hq, 'Dead Letter', 'DEAD_LETTER', 'ACTIVE', 4)
    ON CONFLICT DO NOTHING;
END $$;

-- 11. Grants & Privileges
GRANT ALL ON TABLE
    public.central_signing_keys,
    public.central_organizations,
    public.central_organization_domains,
    public.central_identities,
    public.central_identity_memberships,
    public.central_sessions,
    public.central_service_clients,
    public.central_webhook_outbox
TO postgres, service_role;

GRANT SELECT ON TABLE
    public.central_signing_keys,
    public.central_organizations,
    public.central_organization_domains,
    public.central_service_clients
TO authenticated, anon;
