-- 003: SHAMIIT Partners Registry, Domains, Subscriptions, Invoices, Entitlements & Compliance
CREATE TABLE IF NOT EXISTS public.partner_plans (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    code TEXT NOT NULL UNIQUE,
    name TEXT NOT NULL,
    description TEXT NOT NULL DEFAULT '',
    monthly_fee NUMERIC(12, 2) NOT NULL DEFAULT 0,
    annual_fee NUMERIC(12, 2) NOT NULL DEFAULT 0,
    default_revenue_share_pct NUMERIC(5, 2) NOT NULL DEFAULT 15.00,
    max_schools INT NOT NULL DEFAULT 10,
    max_students INT NOT NULL DEFAULT 5000,
    features JSONB NOT NULL DEFAULT '[]'::jsonb,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.master_partners (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    partner_code TEXT NOT NULL UNIQUE,
    company_name TEXT NOT NULL,
    legal_name TEXT NOT NULL DEFAULT '',
    owner_name TEXT NOT NULL,
    owner_email TEXT NOT NULL,
    owner_phone TEXT NOT NULL DEFAULT '',
    website TEXT NOT NULL DEFAULT '',
    primary_domain TEXT NOT NULL DEFAULT '',
    api_endpoint_url TEXT NOT NULL DEFAULT '',
    status TEXT NOT NULL DEFAULT 'pending_activation'
        CHECK (status IN ('pending_activation', 'trial', 'active', 'suspended', 'terminated')),
    suspension_reason TEXT,
    plan_code TEXT NOT NULL DEFAULT 'growth_partner',
    billing_cycle TEXT NOT NULL DEFAULT 'monthly' CHECK (billing_cycle IN ('monthly', 'annual', 'trial')),
    max_schools_quota INT NOT NULL DEFAULT 25,
    max_students_quota INT NOT NULL DEFAULT 15000,
    revenue_share_pct NUMERIC(5, 2) NOT NULL DEFAULT 15.00,
    monthly_base_fee NUMERIC(12, 2) NOT NULL DEFAULT 4999.00,
    region TEXT NOT NULL DEFAULT 'IN-NORTH',
    country TEXT NOT NULL DEFAULT 'India',
    gst_number TEXT NOT NULL DEFAULT '',
    branding_json JSONB NOT NULL DEFAULT '{}'::jsonb,
    api_key_prefix TEXT,
    api_key_hash TEXT,
    schools_count_reported INT NOT NULL DEFAULT 0,
    students_count_reported INT NOT NULL DEFAULT 0,
    active_users_reported INT NOT NULL DEFAULT 0,
    health_score INT NOT NULL DEFAULT 100 CHECK (health_score BETWEEN 0 AND 100),
    last_heartbeat_at TIMESTAMPTZ,
    account_manager_id UUID REFERENCES public.master_users(id) ON DELETE SET NULL,
    created_by UUID REFERENCES public.master_users(id) ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    deleted_at TIMESTAMPTZ
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_master_partners_owner_email_unique
    ON public.master_partners (LOWER(owner_email)) WHERE deleted_at IS NULL;

CREATE TABLE IF NOT EXISTS public.partner_invitations (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    partner_id UUID NOT NULL REFERENCES public.master_partners(id) ON DELETE CASCADE,
    email TEXT NOT NULL,
    full_name TEXT NOT NULL,
    phone TEXT NOT NULL DEFAULT '',
    token_hash TEXT NOT NULL UNIQUE,
    expires_at TIMESTAMPTZ NOT NULL,
    accepted_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.partner_domains (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    partner_id UUID NOT NULL REFERENCES public.master_partners(id) ON DELETE CASCADE,
    domain TEXT NOT NULL UNIQUE,
    portal_role TEXT NOT NULL DEFAULT 'partners_console',
    is_primary BOOLEAN NOT NULL DEFAULT TRUE,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    enforce_https BOOLEAN NOT NULL DEFAULT TRUE,
    dns_status TEXT NOT NULL DEFAULT 'pending' CHECK (dns_status IN ('pending', 'verified', 'failed')),
    tls_status TEXT NOT NULL DEFAULT 'pending' CHECK (tls_status IN ('pending', 'active', 'failed')),
    verification_token TEXT NOT NULL,
    dns_instructions JSONB NOT NULL DEFAULT '{}'::jsonb,
    last_checked_at TIMESTAMPTZ,
    verified_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.partner_subscriptions (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    partner_id UUID NOT NULL REFERENCES public.master_partners(id) ON DELETE CASCADE,
    plan_code TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('trial', 'active', 'past_due', 'cancelled', 'suspended')),
    monthly_fee NUMERIC(12, 2) NOT NULL DEFAULT 0,
    revenue_share_pct NUMERIC(5, 2) NOT NULL DEFAULT 15.00,
    current_period_start TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    current_period_end TIMESTAMPTZ NOT NULL DEFAULT (NOW() + INTERVAL '30 days'),
    auto_renew BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.partner_invoices (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    invoice_number TEXT NOT NULL UNIQUE,
    partner_id UUID NOT NULL REFERENCES public.master_partners(id) ON DELETE CASCADE,
    subscription_id UUID REFERENCES public.partner_subscriptions(id) ON DELETE SET NULL,
    amount NUMERIC(12, 2) NOT NULL,
    tax_amount NUMERIC(12, 2) NOT NULL DEFAULT 0,
    total_amount NUMERIC(12, 2) NOT NULL,
    currency TEXT NOT NULL DEFAULT 'INR',
    status TEXT NOT NULL DEFAULT 'issued' CHECK (status IN ('draft', 'issued', 'paid', 'overdue', 'void')),
    due_date DATE NOT NULL DEFAULT (CURRENT_DATE + 15),
    paid_at TIMESTAMPTZ,
    payment_reference TEXT,
    line_items JSONB NOT NULL DEFAULT '[]'::jsonb,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.partner_module_entitlements (
    partner_id UUID NOT NULL REFERENCES public.master_partners(id) ON DELETE CASCADE,
    module_key TEXT NOT NULL,
    enabled BOOLEAN NOT NULL DEFAULT TRUE,
    max_seats INT,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (partner_id, module_key)
);

CREATE TABLE IF NOT EXISTS public.partner_support_sessions (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    session_code TEXT NOT NULL UNIQUE,
    partner_id UUID NOT NULL REFERENCES public.master_partners(id) ON DELETE CASCADE,
    actor_id UUID NOT NULL REFERENCES public.master_users(id) ON DELETE CASCADE,
    reason TEXT NOT NULL,
    permissions JSONB NOT NULL DEFAULT '["partner.read","schools.telemetry"]'::jsonb,
    status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'ended', 'revoked', 'expired')),
    expires_at TIMESTAMPTZ NOT NULL,
    ended_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.partner_agreements (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    partner_id UUID NOT NULL REFERENCES public.master_partners(id) ON DELETE CASCADE,
    document_type TEXT NOT NULL DEFAULT 'Reseller & DPA Agreement',
    version TEXT NOT NULL DEFAULT 'v2.0',
    status TEXT NOT NULL DEFAULT 'signed' CHECK (status IN ('pending', 'signed', 'expired', 'revoked')),
    signed_by_name TEXT NOT NULL DEFAULT '',
    signed_by_email TEXT NOT NULL DEFAULT '',
    signed_at TIMESTAMPTZ DEFAULT NOW(),
    expires_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.partner_telemetry_logs (
    id BIGSERIAL PRIMARY KEY,
    partner_id UUID NOT NULL REFERENCES public.master_partners(id) ON DELETE CASCADE,
    schools_count INT NOT NULL DEFAULT 0,
    students_count INT NOT NULL DEFAULT 0,
    active_users INT NOT NULL DEFAULT 0,
    cpu_pct DOUBLE PRECISION NOT NULL DEFAULT 0.0,
    memory_pct DOUBLE PRECISION NOT NULL DEFAULT 0.0,
    api_p95_ms DOUBLE PRECISION NOT NULL DEFAULT 0.0,
    uptime_pct DOUBLE PRECISION NOT NULL DEFAULT 99.9,
    reported_version TEXT NOT NULL DEFAULT '1.0.0',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
