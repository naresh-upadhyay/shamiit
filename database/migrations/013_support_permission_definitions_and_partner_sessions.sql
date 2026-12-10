-- ============================================================================
-- Migration 013: Support Permission Catalog & Approval Table Restoration
-- Description:
--   Restores `public.support_permission_definitions` and
--   `public.support_access_approvals` (referenced by fn_platform_* support
--   session functions) with SHAMIIT B2B Partner Support permission scopes.
-- ============================================================================

BEGIN;

CREATE TABLE IF NOT EXISTS public.support_permission_definitions (
    permission_key TEXT PRIMARY KEY,
    label TEXT NOT NULL,
    category TEXT NOT NULL,
    description TEXT,
    is_sensitive BOOLEAN NOT NULL DEFAULT FALSE,
    maps_to_school_keys TEXT[] NOT NULL DEFAULT ARRAY[]::text[],
    display_order INT NOT NULL DEFAULT 0
);

CREATE TABLE IF NOT EXISTS public.support_access_approvals (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    session_id UUID NOT NULL UNIQUE REFERENCES public.support_sessions(id) ON DELETE CASCADE,
    requested_by UUID NOT NULL REFERENCES public.platform_users(id) ON DELETE CASCADE,
    approved_by UUID REFERENCES public.platform_users(id) ON DELETE SET NULL,
    status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'approved', 'rejected')),
    decision_note TEXT,
    decided_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE public.support_permission_definitions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.support_access_approvals ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS sr_only_support_permission_definitions ON public.support_permission_definitions;
CREATE POLICY sr_only_support_permission_definitions ON public.support_permission_definitions
    USING (auth.role() = 'service_role')
    WITH CHECK (auth.role() = 'service_role');

DROP POLICY IF EXISTS sr_only_support_access_approvals ON public.support_access_approvals;
CREATE POLICY sr_only_support_access_approvals ON public.support_access_approvals
    USING (auth.role() = 'service_role')
    WITH CHECK (auth.role() = 'service_role');

INSERT INTO public.support_permission_definitions (
    permission_key, label, category, description, is_sensitive, maps_to_school_keys, display_order
)
VALUES
    ('partner.profile.read', 'View Partner Profile & Config', 'General', 'Read partner organization profile, contracted quotas, and branding config.', FALSE, ARRAY['dashboard.screen.main.view', 'system_config.screen.main.view'], 10),
    ('partner.schools.read', 'View Partner Managed Schools', 'Partners', 'Inspect school roster and student seat utilization provisioned under the partner.', FALSE, ARRAY['schools.screen.main.view', 'schools.screen.main.read'], 20),
    ('partner.domains.read', 'View Partner Custom Domains & SSL', 'Domains', 'Inspect custom portal hostnames, DNS TXT tokens, and Caddy SSL status.', FALSE, ARRAY['domains.screen.main.view', 'domains.screen.main.read'], 30),
    ('partner.domains.troubleshoot', 'Troubleshoot Partner DNS & Edge Sync', 'Domains', 'Trigger DNS re-verification and federated Nginx portal map synchronization.', FALSE, ARRAY['domains.screen.main.update'], 31),
    ('partner.billing.read', 'View Partner Plans, Invoices & RevShare', 'Billing', 'Inspect active licensing tier, GST invoices, and revenue-share settlements.', FALSE, ARRAY['subscriptions.screen.main.view', 'analytics.screen.main.view'], 40),
    ('partner.analytics.read', 'View Partner Telemetry & Usage', 'Analytics', 'Inspect tenant seat growth, API latency, and storage utilization.', FALSE, ARRAY['analytics.screen.main.view', 'infra.screen.main.view'], 50),
    ('partner.configuration.read', 'Inspect Partner RBAC, Lookups & Modules', 'Configuration', 'Inspect partner console roles, module entitlements, and lookup keys.', FALSE, ARRAY['roles_permissions.screen.main.view', 'lookups.screen.main.view', 'modules_mgmt.screen.main.view'], 60),
    ('partner.billing.manage', 'Modify Partner Plans & Quota Overrides', 'Sensitive', 'Adjust partner subscription plans, invoice status, or school quota overrides.', TRUE, ARRAY['subscriptions.screen.main.update'], 70),
    ('partner.bulk.export', 'Bulk Export Partner Telemetry & Rosters', 'Sensitive', 'Export CSV/XLSX partner datasets, audit logs, and compliance reports.', TRUE, ARRAY['schools.feature.export', 'audit.feature.export'], 80),
    ('partner.records.delete', 'Delete Partner Staging or Sandbox Records', 'Sensitive', 'Purge corrupted or decommissioned partner staging data (requires owner approval).', TRUE, ARRAY['schools.screen.main.delete'], 90)
ON CONFLICT (permission_key) DO UPDATE SET
    label = EXCLUDED.label,
    category = EXCLUDED.category,
    description = EXCLUDED.description,
    is_sensitive = EXCLUDED.is_sensitive,
    maps_to_school_keys = EXCLUDED.maps_to_school_keys,
    display_order = EXCLUDED.display_order;

COMMIT;
