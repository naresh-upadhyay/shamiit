-- ============================================================================
-- Migration 121: Grant Documents RBAC Permissions for Platform & Partner Roles
-- Fixes 403 Forbidden regressions on /api/documents after method-aware RBAC
-- enforcement for non-owner platform staff (PLATFORM_SUPPORT, TECHNICAL_ADMIN,
-- BILLING_MANAGER, AUDITOR) and Partner Portal roles (PARTNER_ADMIN,
-- PARTNER_SUPPORT, PARTNER_STAFF, ADMIN, SUPPORT).
-- Uses ON CONFLICT DO NOTHING so existing production role overrides/denies
-- customized via the RBAC UI remain intact.
-- ============================================================================

BEGIN;

-- 1. Platform Staff Roles -> platform.documents.* permissions
INSERT INTO public.platform_role_permissions (
    role_id, permission_id, permission_key, effect, scope_level, updated_at
)
SELECT
    r.id,
    p.id,
    p.permission_key,
    'allow',
    'PLATFORM',
    NOW()
FROM public.platform_roles r
JOIN public.platform_permissions p
  ON p.module_key = 'documents'
WHERE UPPER(COALESCE(r.code, r.name, '')) IN ('PLATFORM_SUPPORT', 'TECHNICAL_ADMIN', 'BILLING_MANAGER', 'PARTNER_SUCCESS')
  AND p.permission_key IN (
      'platform.documents.read',
      'platform.documents.crud.read',
      'platform.documents.crud.create',
      'platform.documents.crud.update'
  )
ON CONFLICT (role_id, permission_key) DO NOTHING;

-- Read-only audit visibility for Auditor role
INSERT INTO public.platform_role_permissions (
    role_id, permission_id, permission_key, effect, scope_level, updated_at
)
SELECT
    r.id,
    p.id,
    p.permission_key,
    'allow',
    'PLATFORM',
    NOW()
FROM public.platform_roles r
JOIN public.platform_permissions p
  ON p.permission_key IN ('platform.documents.read', 'platform.documents.crud.read')
WHERE UPPER(COALESCE(r.code, r.name, '')) = 'AUDITOR'
ON CONFLICT (role_id, permission_key) DO NOTHING;

-- Delete grant for Technical Admin / Owner / Super Admin
INSERT INTO public.platform_role_permissions (
    role_id, permission_id, permission_key, effect, scope_level, updated_at
)
SELECT
    r.id,
    p.id,
    p.permission_key,
    'allow',
    'PLATFORM',
    NOW()
FROM public.platform_roles r
JOIN public.platform_permissions p
  ON p.module_key = 'documents'
WHERE (r.is_system_owner = TRUE OR UPPER(COALESCE(r.code, r.name, '')) IN ('PLATFORM_OWNER', 'PLATFORM_SUPER_ADMIN', 'TECHNICAL_ADMIN'))
ON CONFLICT (role_id, permission_key) DO NOTHING;

-- 2. Global Partner / Institute Template Roles in app_roles (institute_id IS NULL)
INSERT INTO public.app_roles (
    name, code, display_name, description, is_custom, status, role_type,
    level, inherit_permissions, institute_id, is_system_root, portal_access, default_scope
)
SELECT
    v.name,
    v.code,
    v.display_name,
    v.description,
    FALSE,
    'Active',
    'SYSTEM',
    v.lvl,
    TRUE,
    NULL,
    v.is_root,
    ARRAY['ADMIN']::TEXT[],
    v.def_scope
FROM (
    VALUES
        ('super_admin',     'SUPER_ADMIN',     'Super Admin',     'Organization super administrator',  1, TRUE,  'ALL'),
        ('partner_owner',   'PARTNER_OWNER',   'Partner Owner',   'Partner organization owner',        1, TRUE,  'INSTITUTE'),
        ('partner_admin',   'PARTNER_ADMIN',   'Partner Admin',   'Partner organization administrator',2, FALSE, 'INSTITUTE'),
        ('admin',           'ADMIN',           'Admin',           'Organization administrator',        2, FALSE, 'INSTITUTE'),
        ('partner_support', 'PARTNER_SUPPORT', 'Partner Support', 'Partner operations & support staff',3, FALSE, 'INSTITUTE'),
        ('partner_staff',   'PARTNER_STAFF',   'Partner Staff',   'Partner standard staff member',     4, FALSE, 'INSTITUTE'),
        ('support',         'SUPPORT',         'Support',         'Support staff',                     4, FALSE, 'INSTITUTE')
) AS v(name, code, display_name, description, lvl, is_root, def_scope)
WHERE NOT EXISTS (
    SELECT 1 FROM public.app_roles r
    WHERE r.institute_id IS NULL
      AND (LOWER(TRIM(r.name)) = LOWER(v.name) OR LOWER(TRIM(r.code)) = LOWER(v.code))
);

-- 3. Grant Documents permissions in rbac_role_permissions for Partner & Org roles
INSERT INTO public.rbac_role_permissions (
    role_id, permission_key, effect, scope_level, is_draft, updated_at
)
SELECT
    r.id,
    c.permission_key,
    'allow',
    'INSTITUTE',
    FALSE,
    NOW()
FROM public.app_roles r
JOIN public.rbac_permission_catalog c
  ON c.permission_key IN (
      'documents.access',
      'documents.screen.main.view',
      'documents.screen.main.read',
      'documents.screen.main.create',
      'documents.screen.main.update',
      'documents.feature.share',
      'documents.feature.manage_folders',
      'documents.screen.main.tab.all.view',
      'documents.screen.main.tab.my.view',
      'documents.screen.main.tab.recent.view',
      'documents.screen.main.tab.shared.view',
      'documents.screen.main.tab.starred.view',
      'documents.screen.main.tab.trash.view'
  )
WHERE LOWER(COALESCE(r.code, r.name, '')) IN (
    'super_admin', 'partner_owner', 'partner_admin', 'admin',
    'partner_support', 'partner_staff', 'support', 'hr_manager', 'finance'
)
ON CONFLICT (role_id, permission_key, is_draft) DO NOTHING;

-- Delete / permanent-delete grants for admin/owner roles
INSERT INTO public.rbac_role_permissions (
    role_id, permission_key, effect, scope_level, is_draft, updated_at
)
SELECT
    r.id,
    c.permission_key,
    'allow',
    'INSTITUTE',
    FALSE,
    NOW()
FROM public.app_roles r
JOIN public.rbac_permission_catalog c
  ON c.permission_key IN (
      'documents.screen.main.delete',
      'documents.feature.permanent_delete'
  )
WHERE (COALESCE(r.is_system_root, FALSE) = TRUE OR LOWER(COALESCE(r.code, r.name, '')) IN ('super_admin', 'partner_owner', 'partner_admin', 'admin'))
ON CONFLICT (role_id, permission_key, is_draft) DO NOTHING;

COMMIT;
