-- 002: System Configuration, Lookups, Encrypted Vault Secrets, Announcements, Notifications & Telemetry
CREATE TABLE IF NOT EXISTS public.system_config (
    id TEXT PRIMARY KEY DEFAULT 'global',
    system_title TEXT NOT NULL DEFAULT 'SHAMIIT Master Control Plane',
    company_name TEXT NOT NULL DEFAULT 'Shami Innovation and Technologies LLP',
    support_email TEXT NOT NULL DEFAULT 'support@shamiit.com',
    primary_color TEXT NOT NULL DEFAULT '#10B981',
    theme_mode TEXT NOT NULL DEFAULT 'Light',
    timezone TEXT NOT NULL DEFAULT 'Asia/Kolkata',
    date_format TEXT NOT NULL DEFAULT 'dd MMM yyyy',
    enforce_mfa BOOLEAN NOT NULL DEFAULT FALSE,
    allow_partner_self_onboarding BOOLEAN NOT NULL DEFAULT FALSE,
    maintenance_mode BOOLEAN NOT NULL DEFAULT FALSE,
    api_rate_limit_rpm INT NOT NULL DEFAULT 500,
    extra_settings JSONB NOT NULL DEFAULT '{}'::jsonb,
    updated_by UUID REFERENCES public.master_users(id) ON DELETE SET NULL,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.lookup_keys (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    code TEXT NOT NULL UNIQUE,
    name TEXT NOT NULL,
    description TEXT NOT NULL DEFAULT '',
    module TEXT NOT NULL DEFAULT 'Master',
    is_system BOOLEAN NOT NULL DEFAULT FALSE,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.lookup_values (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    lookup_key_id UUID NOT NULL REFERENCES public.lookup_keys(id) ON DELETE CASCADE,
    code TEXT NOT NULL,
    label TEXT NOT NULL,
    description TEXT NOT NULL DEFAULT '',
    color_hex TEXT NOT NULL DEFAULT '#10B981',
    sort_order INT NOT NULL DEFAULT 10,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    metadata JSONB NOT NULL DEFAULT '{}'::jsonb,
    deleted_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (lookup_key_id, code)
);

CREATE TABLE IF NOT EXISTS public.encrypted_vault_secrets (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    secret_name TEXT NOT NULL UNIQUE,
    secret_path TEXT NOT NULL DEFAULT 'master/prod',
    secret_type TEXT NOT NULL DEFAULT 'api_key',
    environment TEXT NOT NULL DEFAULT 'production',
    encrypted_value BYTEA NOT NULL,
    masked_preview TEXT NOT NULL DEFAULT '••••••••',
    description TEXT NOT NULL DEFAULT '',
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_by UUID REFERENCES public.master_users(id) ON DELETE SET NULL,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.announcements (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    title TEXT NOT NULL,
    body TEXT NOT NULL,
    category TEXT NOT NULL DEFAULT 'company_update',
    priority TEXT NOT NULL DEFAULT 'normal' CHECK (priority IN ('low', 'normal', 'high', 'critical')),
    status TEXT NOT NULL DEFAULT 'published' CHECK (status IN ('draft', 'scheduled', 'published', 'archived')),
    target_scope TEXT NOT NULL DEFAULT 'all_partners',
    target_partner_ids JSONB NOT NULL DEFAULT '[]'::jsonb,
    published_at TIMESTAMPTZ DEFAULT NOW(),
    expires_at TIMESTAMPTZ,
    created_by UUID REFERENCES public.master_users(id) ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    deleted_at TIMESTAMPTZ
);

CREATE TABLE IF NOT EXISTS public.notifications (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    user_id UUID REFERENCES public.master_users(id) ON DELETE CASCADE,
    title TEXT NOT NULL,
    body TEXT NOT NULL,
    notification_type TEXT NOT NULL DEFAULT 'system',
    severity TEXT NOT NULL DEFAULT 'info' CHECK (severity IN ('info', 'success', 'warning', 'error')),
    reference_id TEXT,
    is_read BOOLEAN NOT NULL DEFAULT FALSE,
    read_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.api_request_logs (
    id BIGSERIAL PRIMARY KEY,
    path TEXT NOT NULL,
    method TEXT NOT NULL,
    status_code INT NOT NULL,
    response_time_ms DOUBLE PRECISION NOT NULL DEFAULT 0.0,
    ip_address TEXT NOT NULL DEFAULT '127.0.0.1',
    user_id UUID,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_api_logs_created ON public.api_request_logs (created_at DESC);
CREATE INDEX IF NOT EXISTS idx_notifications_user_unread ON public.notifications (user_id, is_read, created_at DESC);
