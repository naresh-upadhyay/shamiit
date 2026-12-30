-- ============================================================================
-- Migration 114: Full 5-Dimension Platform RBAC Catalog, Inheritance,
--                User Overrides, Draft/Publish Fix & Stored Procedures
-- ============================================================================
BEGIN;

-- 1. Allow 'inherit' markers in platform_role_permission_drafts so reverting a
--    published permission to Inherit stays as a Draft Diff until Publish Live.
ALTER TABLE public.platform_role_permission_drafts
    DROP CONSTRAINT IF EXISTS platform_role_permission_drafts_effect_check;
ALTER TABLE public.platform_role_permission_drafts
    ADD CONSTRAINT platform_role_permission_drafts_effect_check
    CHECK (effect = ANY (ARRAY['allow'::text, 'deny'::text, 'inherit'::text]));

-- Normalize legacy INSTITUTE scopes on platform permissions to PLATFORM/OWN
UPDATE public.platform_permissions
SET available_scopes = ARRAY['PLATFORM'::text, 'OWN'::text]
WHERE available_scopes IS DISTINCT FROM ARRAY['PLATFORM'::text, 'OWN'::text];

-- 2. Enrich existing 60 platform_permissions rows with clean 5-dimension metadata
WITH meta(permission_key, module_key, module_name, pillar, screen_key, tab_key, resource_type, route_pattern, display_order) AS (
    VALUES
    -- Command & Intelligence
    ('platform.dashboard.read',      'dashboard',           'Company Overview',             'Command & Intelligence',      'dashboard.main',          NULL,                         'SCREEN',  '/platform/dashboard',        10),
    ('platform.ai.use',              'ai',                  'AI Intelligence Chat',         'Command & Intelligence',      'ai.main',                 NULL,                         'SCREEN',  '/platform/ai-chat',          30),
    ('platform.work.read',           'work',                'Work Management',              'Command & Intelligence',      'work.main',               NULL,                         'SCREEN',  '/platform/work',             40),
    ('platform.work.manage',         'work',                'Work Management',              'Command & Intelligence',      'work.main',               NULL,                         'FEATURE', '/platform/work',             48),
    ('platform.calendar.read',       'calendar',            'Operations Calendar',          'Command & Intelligence',      'calendar.main',           NULL,                         'SCREEN',  '/platform/calendar',         50),
    ('platform.calendar.manage',     'calendar',            'Operations Calendar',          'Command & Intelligence',      'calendar.main',           NULL,                         'FEATURE', '/platform/calendar',         56),
    ('platform.messages.read',       'messages',            'Team Messages',                'Command & Intelligence',      'messages.main',           NULL,                         'SCREEN',  '/platform/messages',         60),
    -- Partners & Ecosystem
    ('partner.application.view',     'partners_onboarding', 'Partner Management Hub',       'Partners & Ecosystem',        'partners_onboarding.main','partners_onboarding.main.tab.applications', 'FEATURE', '/platform/partners/hub', 165),
    ('partner.application.review',   'partners_onboarding', 'Partner Management Hub',       'Partners & Ecosystem',        'partners_onboarding.main','partners_onboarding.main.tab.applications', 'FEATURE', '/platform/partners/hub', 166),
    ('partner.application.approve',  'partners_onboarding', 'Partner Management Hub',       'Partners & Ecosystem',        'partners_onboarding.main','partners_onboarding.main.tab.applications', 'FEATURE', '/platform/partners/hub', 167),
    ('partner.application.reject',   'partners_onboarding', 'Partner Management Hub',       'Partners & Ecosystem',        'partners_onboarding.main','partners_onboarding.main.tab.applications', 'FEATURE', '/platform/partners/hub', 168),
    ('partner.kyc.verify',           'partners_onboarding', 'Partner Management Hub',       'Partners & Ecosystem',        'partners_onboarding.main','partners_onboarding.main.tab.kyc',          'FEATURE', '/platform/partners/hub', 169),
    ('partner.loan.review',          'partners_onboarding', 'Partner Management Hub',       'Partners & Ecosystem',        'partners_onboarding.main','partners_onboarding.main.tab.loans',        'FEATURE', '/platform/partners/hub', 170),
    ('partner.loan.approve',         'partners_onboarding', 'Partner Management Hub',       'Partners & Ecosystem',        'partners_onboarding.main','partners_onboarding.main.tab.loans',        'FEATURE', '/platform/partners/hub', 171),
    ('partner.zone.manage',          'partners_onboarding', 'Partner Management Hub',       'Partners & Ecosystem',        'partners_onboarding.main','partners_onboarding.main.tab.zones',        'FEATURE', '/platform/partners/hub', 172),
    ('partner.plan.manage',          'partners_onboarding', 'Partner Management Hub',       'Partners & Ecosystem',        'partners_onboarding.main','partners_onboarding.main.tab.settings',     'FEATURE', '/platform/partners/hub', 173),
    ('partner.payment.view',         'partners_onboarding', 'Partner Management Hub',       'Partners & Ecosystem',        'partners_onboarding.main','partners_onboarding.main.tab.applications', 'FEATURE', '/platform/partners/hub', 174),
    ('partner.payment.reconcile',    'partners_onboarding', 'Partner Management Hub',       'Partners & Ecosystem',        'partners_onboarding.main','partners_onboarding.main.tab.applications', 'FEATURE', '/platform/partners/hub', 175),
    ('partner.activate',             'partners_onboarding', 'Partner Management Hub',       'Partners & Ecosystem',        'partners_onboarding.main','partners_onboarding.main.tab.activation',   'FEATURE', '/platform/partners/hub', 176),
    ('partner.suspend',              'partners_onboarding', 'Partner Management Hub',       'Partners & Ecosystem',        'partners_onboarding.main','partners_onboarding.main.tab.activation',   'FEATURE', '/platform/partners/hub', 177),
    ('partner.reports.view',         'partners_onboarding', 'Partner Management Hub',       'Partners & Ecosystem',        'partners_onboarding.main','partners_onboarding.main.tab.audit_reports','FEATURE', '/platform/partners/hub', 178),
    ('platform.institutes.read',     'institutes',          'Partner Directory & Onboarding','Partners & Ecosystem',       'institutes.main',         NULL,                         'SCREEN',  '/platform/institutes',       180),
    ('platform.institutes.create',   'institutes',          'Partner Directory & Onboarding','Partners & Ecosystem',       'institutes.register',     NULL,                         'CRUD',    '/platform/institutes/register', 182),
    ('platform.institutes.update',   'institutes',          'Partner Directory & Onboarding','Partners & Ecosystem',       'institutes.main',         NULL,                         'CRUD',    '/platform/institutes',       183),
    ('platform.institutes.suspend',  'institutes',          'Partner Directory & Onboarding','Partners & Ecosystem',       'institutes.main',         NULL,                         'FEATURE', '/platform/institutes',       185),
    ('platform.institutes.delete',   'institutes',          'Partner Directory & Onboarding','Partners & Ecosystem',       'institutes.main',         NULL,                         'CRUD',    '/platform/institutes',       184),
    ('platform.domains.read',        'domains',             'Partner Custom Domains',       'Partners & Ecosystem',        'domains.main',            NULL,                         'SCREEN',  '/platform/domains',          200),
    ('platform.domains.manage',      'domains',             'Partner Custom Domains',       'Partners & Ecosystem',        'domains.main',            NULL,                         'FEATURE', '/platform/domains',          206),
    ('platform.modules.read',        'modules',             'Partner Entitlements',         'Partners & Ecosystem',        'modules.main',            NULL,                         'SCREEN',  '/platform/modules',          210),
    ('platform.modules.manage',      'modules',             'Partner Entitlements',         'Partners & Ecosystem',        'modules.main',            NULL,                         'FEATURE', '/platform/modules',          219),
    ('platform.subscriptions.read',  'subscriptions',       'Partner Plans & Billing',      'Partners & Ecosystem',        'subscriptions.main',      NULL,                         'SCREEN',  '/platform/subscriptions',    220),
    ('platform.subscriptions.manage','subscriptions',       'Partner Plans & Billing',      'Partners & Ecosystem',        'subscriptions.main',      NULL,                         'FEATURE', '/platform/subscriptions',    229),
    ('platform.billing.manage',      'subscriptions',       'Partner Plans & Billing',      'Partners & Ecosystem',        'subscriptions.billing',   NULL,                         'FEATURE', '/platform/billing',          230),
    ('platform.analytics.read',      'analytics',           'Partner SaaS Analytics',       'Partners & Ecosystem',        'analytics.main',          NULL,                         'SCREEN',  '/platform/analytics',        240),
    ('platform.analytics.export',    'analytics',           'Partner SaaS Analytics',       'Partners & Ecosystem',        'analytics.main',          NULL,                         'FEATURE', '/platform/analytics',        246),
    ('platform.support.read',        'support',             'Partner Support Sessions',     'Partners & Ecosystem',        'support.main',            NULL,                         'SCREEN',  '/platform/support-sessions', 250),
    ('platform.support.create',      'support',             'Partner Support Sessions',     'Partners & Ecosystem',        'support.main',            NULL,                         'CRUD',    '/platform/support-sessions', 252),
    ('platform.support.approve',     'support',             'Partner Support Sessions',     'Partners & Ecosystem',        'support.main',            NULL,                         'FEATURE', '/platform/support-sessions', 255),
    ('platform.support.sensitive',   'support',             'Partner Support Sessions',     'Partners & Ecosystem',        'support.main',            NULL,                         'FEATURE', '/platform/support-sessions', 256),
    ('platform.tickets.read',        'tickets',             'Partner Helpdesk',             'Partners & Ecosystem',        'tickets.main',            NULL,                         'SCREEN',  '/platform/tickets',          260),
    ('platform.tickets.manage',      'tickets',             'Partner Helpdesk',             'Partners & Ecosystem',        'tickets.main',            NULL,                         'FEATURE', '/platform/tickets',          265),
    ('platform.compliance.read',     'compliance',          'Partner Legal & DPDP',         'Partners & Ecosystem',        'compliance.main',         NULL,                         'SCREEN',  '/platform/compliance/documents', 270),
    ('platform.compliance.manage',   'compliance',          'Partner Legal & DPDP',         'Partners & Ecosystem',        'compliance.main',         NULL,                         'FEATURE', '/platform/compliance/documents', 279),
    ('platform.data.read',           'data_storage',        'Partner Data & Backups',       'Partners & Ecosystem',        'data_storage.main',       NULL,                         'SCREEN',  '/platform/data-management',  280),
    ('platform.data.manage',         'data_storage',        'Partner Data & Backups',       'Partners & Ecosystem',        'data_storage.main',       NULL,                         'FEATURE', '/platform/data-management',  289),
    -- Infrastructure & Governance
    ('platform.users.read',          'users',               'Company Team Users',           'Infrastructure & Governance', 'users.main',              NULL,                         'SCREEN',  '/platform/users',            290),
    ('platform.users.manage',        'users',               'Company Team Users',           'Infrastructure & Governance', 'users.main',              NULL,                         'FEATURE', '/platform/users',            296),
    ('platform.roles.read',          'roles',               'Roles & Permissions',          'Infrastructure & Governance', 'roles.main',              NULL,                         'SCREEN',  '/platform/roles',            300),
    ('platform.roles.manage',        'roles',               'Roles & Permissions',          'Infrastructure & Governance', 'roles.main',              NULL,                         'FEATURE', '/platform/roles',            315),
    ('platform.vault.read',          'vault',               'Vault Secrets',                'Infrastructure & Governance', 'vault.main',              NULL,                         'SCREEN',  '/platform/vault',            320),
    ('platform.vault.manage',        'vault',               'Vault Secrets',                'Infrastructure & Governance', 'vault.main',              NULL,                         'FEATURE', '/platform/vault',            326),
    ('platform.lookups.manage',      'lookups',             'Lookup Management',            'Infrastructure & Governance', 'lookups.main',            NULL,                         'FEATURE', '/platform/lookups',          375),
    ('platform.configuration.read',  'configuration',       'Company Configuration',        'Infrastructure & Governance', 'configuration.main',      NULL,                         'SCREEN',  '/platform/config',           380),
    ('platform.configuration.manage','configuration',       'Company Configuration',        'Infrastructure & Governance', 'configuration.main',      NULL,                         'FEATURE', '/platform/config',           389),
    ('platform.notifications.read',  'notifications',       'Alerts & Notifications',       'Infrastructure & Governance', 'notifications.main',      NULL,                         'SCREEN',  '/platform/notifications',    410),
    ('platform.notifications.manage','notifications',       'Alerts & Notifications',       'Infrastructure & Governance', 'notifications.main',      NULL,                         'FEATURE', '/platform/notifications',    415),
    ('platform.audit.read',          'audit',               'Audit Logs',                   'Infrastructure & Governance', 'audit.main',              NULL,                         'SCREEN',  '/platform/audit-logs',       420),
    ('platform.audit.export',        'audit',               'Audit Logs',                   'Infrastructure & Governance', 'audit.main',              NULL,                         'FEATURE', '/platform/audit-logs',       422),
    ('platform.security.read',       'security',            'Security Center',              'Infrastructure & Governance', 'security.main',           NULL,                         'SCREEN',  '/platform/security',         430),
    ('platform.security.manage',     'security',            'Security Center',              'Infrastructure & Governance', 'security.main',           NULL,                         'FEATURE', '/platform/security',         435)
)
UPDATE public.platform_permissions p
SET module_key    = m.module_key,
    module_name   = m.module_name,
    pillar        = m.pillar,
    screen_key    = m.screen_key,
    tab_key       = m.tab_key,
    resource_type = m.resource_type,
    route_pattern = m.route_pattern,
    display_order = m.display_order,
    available_scopes = ARRAY['PLATFORM'::text, 'OWN'::text]
FROM meta m
WHERE p.permission_key = m.permission_key;

-- 3. Seed comprehensive hierarchical permissions (SCREEN, TAB, CRUD, FEATURE)
--    for EVERY module, screen, subscreen, and tab in the Platform Console.
WITH catalog(permission_key, module_key, module_name, pillar, screen_key, tab_key, feature_key, resource_type, action, label, description, route_pattern, is_sensitive, display_order) AS (
    VALUES
    -- ── COMPANY COMMAND ──
    ('platform.dashboard.crud.read',   'dashboard', 'Company Overview', 'Command & Intelligence', 'dashboard.main', NULL, NULL, 'CRUD', 'read', 'Read Overview Metrics', 'View dashboard KPIs and charts.', '/platform/dashboard', FALSE, 11),

    ('platform.approvals.read',        'approvals', 'My Approvals', 'Command & Intelligence', 'approvals.main', NULL, NULL, 'SCREEN', 'read', 'View My Approvals', 'Access pending approvals inbox.', '/platform/approvals', FALSE, 20),
    ('platform.approvals.crud.read',   'approvals', 'My Approvals', 'Command & Intelligence', 'approvals.main', NULL, NULL, 'CRUD', 'read', 'Read Approvals', 'View approval request details.', '/platform/approvals', FALSE, 21),
    ('platform.approvals.crud.update', 'approvals', 'My Approvals', 'Command & Intelligence', 'approvals.main', NULL, NULL, 'CRUD', 'update', 'Decide Approvals', 'Approve or reject pending items.', '/platform/approvals', TRUE, 22),

    ('platform.ai.crud.create',        'ai', 'AI Intelligence Chat', 'Command & Intelligence', 'ai.main', NULL, NULL, 'CRUD', 'create', 'Send AI Prompts', 'Create new AI chat sessions and prompts.', '/platform/ai-chat', FALSE, 31),
    ('platform.ai.crud.read',          'ai', 'AI Intelligence Chat', 'Command & Intelligence', 'ai.main', NULL, NULL, 'CRUD', 'read', 'Read AI Conversations', 'View AI chat conversation history.', '/platform/ai-chat', FALSE, 32),
    ('platform.ai.crud.delete',        'ai', 'AI Intelligence Chat', 'Command & Intelligence', 'ai.main', NULL, NULL, 'CRUD', 'delete', 'Delete AI Conversations', 'Remove saved AI chat sessions.', '/platform/ai-chat', FALSE, 33),

    ('platform.work.tab.board.view',   'work', 'Work Management', 'Command & Intelligence', 'work.main', 'work.main.tab.board', NULL, 'TAB', 'view', 'Board Tab', 'View Kanban board subscreen.', '/platform/work/board', FALSE, 41),
    ('platform.work.tab.list.view',    'work', 'Work Management', 'Command & Intelligence', 'work.main', 'work.main.tab.list', NULL, 'TAB', 'view', 'List Tab', 'View work items list subscreen.', '/platform/work/list', FALSE, 42),
    ('platform.work.tab.backlog.view', 'work', 'Work Management', 'Command & Intelligence', 'work.main', 'work.main.tab.backlog', NULL, 'TAB', 'view', 'Backlog Tab', 'View sprint backlog subscreen.', '/platform/work/backlog', FALSE, 43),
    ('platform.work.tab.sprints.view', 'work', 'Work Management', 'Command & Intelligence', 'work.main', 'work.main.tab.sprints', NULL, 'TAB', 'view', 'Sprints Tab', 'View sprint capacity and retrospectives subscreen.', '/platform/work/sprints', FALSE, 44),
    ('platform.work.tab.team.view',    'work', 'Work Management', 'Command & Intelligence', 'work.main', 'work.main.tab.team', NULL, 'TAB', 'view', 'Team Tab', 'View work teams subscreen.', '/platform/work/team', FALSE, 45),
    ('platform.work.crud.create',      'work', 'Work Management', 'Command & Intelligence', 'work.main', NULL, NULL, 'CRUD', 'create', 'Create Work Items & Sprints', 'Create tasks, sprints, and teams.', '/platform/work', FALSE, 46),
    ('platform.work.crud.read',        'work', 'Work Management', 'Command & Intelligence', 'work.main', NULL, NULL, 'CRUD', 'read', 'Read Work Items', 'View tasks, sprints, and comments.', '/platform/work', FALSE, 47),
    ('platform.work.crud.update',      'work', 'Work Management', 'Command & Intelligence', 'work.main', NULL, NULL, 'CRUD', 'update', 'Update Work Items & Sprints', 'Edit, move, or transition work items.', '/platform/work', FALSE, 47),
    ('platform.work.crud.delete',      'work', 'Work Management', 'Command & Intelligence', 'work.main', NULL, NULL, 'CRUD', 'delete', 'Delete Work Items & Sprints', 'Delete tasks, sprints, or teams.', '/platform/work', TRUE, 49),

    ('platform.calendar.crud.create',  'calendar', 'Operations Calendar', 'Command & Intelligence', 'calendar.main', NULL, NULL, 'CRUD', 'create', 'Create Calendar Events', 'Schedule new events and calendars.', '/platform/calendar', FALSE, 51),
    ('platform.calendar.crud.read',    'calendar', 'Operations Calendar', 'Command & Intelligence', 'calendar.main', NULL, NULL, 'CRUD', 'read', 'Read Calendar Events', 'View calendar schedules.', '/platform/calendar', FALSE, 52),
    ('platform.calendar.crud.update',  'calendar', 'Operations Calendar', 'Command & Intelligence', 'calendar.main', NULL, NULL, 'CRUD', 'update', 'Update Calendar Events', 'Modify or cancel calendar schedules.', '/platform/calendar', FALSE, 53),
    ('platform.calendar.crud.delete',  'calendar', 'Operations Calendar', 'Command & Intelligence', 'calendar.main', NULL, NULL, 'CRUD', 'delete', 'Delete Calendar Events', 'Delete events or calendars.', '/platform/calendar', FALSE, 54),

    ('platform.messages.crud.create',  'messages', 'Team Messages', 'Command & Intelligence', 'messages.main', NULL, NULL, 'CRUD', 'create', 'Send Messages & Create Groups', 'Send direct/group messages and create groups.', '/platform/messages', FALSE, 61),
    ('platform.messages.crud.read',    'messages', 'Team Messages', 'Command & Intelligence', 'messages.main', NULL, NULL, 'CRUD', 'read', 'Read Messages', 'View chats and group threads.', '/platform/messages', FALSE, 62),
    ('platform.messages.crud.update',  'messages', 'Team Messages', 'Command & Intelligence', 'messages.main', NULL, NULL, 'CRUD', 'update', 'Update Messages & Groups', 'React, pin, or edit group settings.', '/platform/messages', FALSE, 63),
    ('platform.messages.crud.delete',  'messages', 'Team Messages', 'Command & Intelligence', 'messages.main', NULL, NULL, 'CRUD', 'delete', 'Delete Messages & Groups', 'Delete messages or groups.', '/platform/messages', FALSE, 64),

    ('platform.meetings.read',         'meetings', 'Meetings & Townhalls', 'Command & Intelligence', 'meetings.main', NULL, NULL, 'SCREEN', 'read', 'View Meetings & Townhalls', 'Access video syncs and townhalls.', '/platform/meetings', FALSE, 70),
    ('platform.meetings.crud.create',  'meetings', 'Meetings & Townhalls', 'Command & Intelligence', 'meetings.main', NULL, NULL, 'CRUD', 'create', 'Schedule & Host Meetings', 'Create video meetings and whiteboards.', '/platform/meetings', FALSE, 71),
    ('platform.meetings.crud.read',    'meetings', 'Meetings & Townhalls', 'Command & Intelligence', 'meetings.main', NULL, NULL, 'CRUD', 'read', 'Read Meeting Details', 'Join and view meeting recordings/details.', '/platform/meetings', FALSE, 72),
    ('platform.meetings.crud.update',  'meetings', 'Meetings & Townhalls', 'Command & Intelligence', 'meetings.main', NULL, NULL, 'CRUD', 'update', 'Update Meetings', 'Edit meeting details and participants.', '/platform/meetings', FALSE, 73),
    ('platform.meetings.crud.delete',  'meetings', 'Meetings & Townhalls', 'Command & Intelligence', 'meetings.main', NULL, NULL, 'CRUD', 'delete', 'Cancel & Delete Meetings', 'Cancel or delete scheduled meetings.', '/platform/meetings', FALSE, 74),

    ('platform.lms.read',              'lms', 'Corporate LMS', 'Command & Intelligence', 'lms.catalog', NULL, NULL, 'SCREEN', 'read', 'View Course Catalog', 'Browse corporate training courses.', '/platform/lms', FALSE, 80),
    ('platform.lms.studio.read',       'lms', 'Corporate LMS', 'Command & Intelligence', 'lms.studio', NULL, NULL, 'SCREEN', 'read', 'View L&D Content Studio', 'Access L&D course authoring studio.', '/platform/lms/studio', FALSE, 81),
    ('platform.lms.crud.create',       'lms', 'Corporate LMS', 'Command & Intelligence', 'lms.studio', NULL, NULL, 'CRUD', 'create', 'Create Courses & Lessons', 'Author new LMS courses and modules.', '/platform/lms/studio', FALSE, 82),
    ('platform.lms.crud.read',         'lms', 'Corporate LMS', 'Command & Intelligence', 'lms.catalog', NULL, NULL, 'CRUD', 'read', 'Read LMS Content', 'View course materials and enrollments.', '/platform/lms', FALSE, 83),
    ('platform.lms.crud.update',       'lms', 'Corporate LMS', 'Command & Intelligence', 'lms.studio', NULL, NULL, 'CRUD', 'update', 'Update Courses & Progress', 'Edit courses and manage enrollments.', '/platform/lms/studio', FALSE, 84),
    ('platform.lms.crud.delete',       'lms', 'Corporate LMS', 'Command & Intelligence', 'lms.studio', NULL, NULL, 'CRUD', 'delete', 'Delete Courses & Lessons', 'Delete LMS courses or lessons.', '/platform/lms/studio', TRUE, 85),

    ('platform.leaderboard.read',                     'leaderboard', 'Leaderboard & XP', 'Command & Intelligence', 'leaderboard.main', NULL, NULL, 'SCREEN', 'read', 'View Leaderboard & XP', 'Access workforce XP & performance module.', '/platform/leaderboard', FALSE, 90),
    ('platform.leaderboard.tab.overview.view',        'leaderboard', 'Leaderboard & XP', 'Command & Intelligence', 'leaderboard.main', 'leaderboard.main.tab.overview', NULL, 'TAB', 'view', 'Performance Overview Tab', 'View XP performance overview.', '/platform/leaderboard?tab=0', FALSE, 91),
    ('platform.leaderboard.tab.rankings.view',        'leaderboard', 'Leaderboard & XP', 'Command & Intelligence', 'leaderboard.main', 'leaderboard.main.tab.rankings', NULL, 'TAB', 'view', 'Workforce Rankings Tab', 'View leaderboard rankings.', '/platform/leaderboard?tab=1', FALSE, 92),
    ('platform.leaderboard.tab.salary_increment.view','leaderboard', 'Leaderboard & XP', 'Command & Intelligence', 'leaderboard.main', 'leaderboard.main.tab.salary_increment', NULL, 'TAB', 'view', 'Salary Increment Engine Tab', 'View merit & salary increment engine.', '/platform/leaderboard?tab=8', TRUE, 93),
    ('platform.leaderboard.crud.create',              'leaderboard', 'Leaderboard & XP', 'Command & Intelligence', 'leaderboard.main', NULL, NULL, 'CRUD', 'create', 'Award XP / Create Rules', 'Award XP points, goals, or rewards.', '/platform/leaderboard', FALSE, 94),
    ('platform.leaderboard.crud.read',                'leaderboard', 'Leaderboard & XP', 'Command & Intelligence', 'leaderboard.main', NULL, NULL, 'CRUD', 'read', 'Read XP & Increments', 'Read XP logs and increment calculations.', '/platform/leaderboard', FALSE, 95),
    ('platform.leaderboard.crud.update',              'leaderboard', 'Leaderboard & XP', 'Command & Intelligence', 'leaderboard.main', NULL, NULL, 'CRUD', 'update', 'Manage XP & Approvals', 'Approve rewards and update increment rules.', '/platform/leaderboard', TRUE, 96),
    ('platform.leaderboard.crud.delete',              'leaderboard', 'Leaderboard & XP', 'Command & Intelligence', 'leaderboard.main', NULL, NULL, 'CRUD', 'delete', 'Reverse XP / Delete Rules', 'Reverse XP awards or delete rules.', '/platform/leaderboard', TRUE, 97),

    ('platform.documents.read',        'documents', 'Documents', 'Command & Intelligence', 'documents.main', NULL, NULL, 'SCREEN', 'read', 'View Documents', 'Access collaborative documents vault.', '/platform/documents', FALSE, 100),
    ('platform.documents.crud.create', 'documents', 'Documents', 'Command & Intelligence', 'documents.main', NULL, NULL, 'CRUD', 'create', 'Create & Upload Documents', 'Create docs or upload files.', '/platform/documents', FALSE, 101),
    ('platform.documents.crud.read',   'documents', 'Documents', 'Command & Intelligence', 'documents.main', NULL, NULL, 'CRUD', 'read', 'Read Documents', 'Open and download documents.', '/platform/documents', FALSE, 102),
    ('platform.documents.crud.update', 'documents', 'Documents', 'Command & Intelligence', 'documents.main', NULL, NULL, 'CRUD', 'update', 'Edit & Share Documents', 'Edit docs and update sharing permissions.', '/platform/documents', FALSE, 103),
    ('platform.documents.crud.delete', 'documents', 'Documents', 'Command & Intelligence', 'documents.main', NULL, NULL, 'CRUD', 'delete', 'Delete Documents', 'Delete documents or folders.', '/platform/documents', TRUE, 104),

    -- ── CRM & PEOPLE ──
    ('platform.contact_queries.read',        'contact_queries', 'Website Inquiries', 'CRM & People', 'contact_queries.main', NULL, NULL, 'SCREEN', 'read', 'View Website Inquiries', 'Access website contact inquiries.', '/platform/contact-queries', FALSE, 110),
    ('platform.contact_queries.crud.create', 'contact_queries', 'Website Inquiries', 'CRM & People', 'contact_queries.main', NULL, NULL, 'CRUD', 'create', 'Create / Reply Inquiries', 'Reply or log inquiries.', '/platform/contact-queries', FALSE, 111),
    ('platform.contact_queries.crud.read',   'contact_queries', 'Website Inquiries', 'CRM & People', 'contact_queries.main', NULL, NULL, 'CRUD', 'read', 'Read Inquiries', 'Read contact query threads.', '/platform/contact-queries', FALSE, 112),
    ('platform.contact_queries.crud.update', 'contact_queries', 'Website Inquiries', 'CRM & People', 'contact_queries.main', NULL, NULL, 'CRUD', 'update', 'Update & Assign Inquiries', 'Change status, SLA, or assignee.', '/platform/contact-queries', FALSE, 113),
    ('platform.contact_queries.crud.delete', 'contact_queries', 'Website Inquiries', 'CRM & People', 'contact_queries.main', NULL, NULL, 'CRUD', 'delete', 'Delete Inquiries', 'Delete contact inquiry records.', '/platform/contact-queries', TRUE, 114),

    ('platform.live_chat.read',        'live_chat', 'Live Chat Concierge', 'CRM & People', 'live_chat.main', NULL, NULL, 'SCREEN', 'read', 'View Live Chat Concierge', 'Access live chat support workspace.', '/platform/live-chat', FALSE, 120),
    ('platform.live_chat.crud.create', 'live_chat', 'Live Chat Concierge', 'CRM & People', 'live_chat.main', NULL, NULL, 'CRUD', 'create', 'Reply in Live Chat', 'Send replies and canned responses.', '/platform/live-chat', FALSE, 121),
    ('platform.live_chat.crud.read',   'live_chat', 'Live Chat Concierge', 'CRM & People', 'live_chat.main', NULL, NULL, 'CRUD', 'read', 'Read Live Chat Sessions', 'View conversations and reports.', '/platform/live-chat', FALSE, 122),
    ('platform.live_chat.crud.update', 'live_chat', 'Live Chat Concierge', 'CRM & People', 'live_chat.main', NULL, NULL, 'CRUD', 'update', 'Assign & Configure Live Chat', 'Assign agents and edit chat settings.', '/platform/live-chat', FALSE, 123),
    ('platform.live_chat.crud.delete', 'live_chat', 'Live Chat Concierge', 'CRM & People', 'live_chat.main', NULL, NULL, 'CRUD', 'delete', 'Delete Live Chat Records', 'Delete canned responses or sessions.', '/platform/live-chat', TRUE, 124),

    ('platform.hr.read',                 'hr', 'HR & Workforce Suite', 'CRM & People', 'hr.overview', NULL, NULL, 'SCREEN', 'read', 'View HR Overview', 'Access HR & workforce overview.', '/platform/hr/overview', FALSE, 130),
    ('platform.hr.attendance.read',      'hr', 'HR & Workforce Suite', 'CRM & People', 'hr.attendance', NULL, NULL, 'SCREEN', 'read', 'Staff Attendance & Leave', 'View staff attendance and leave requests.', '/platform/hr/attendance', FALSE, 131),
    ('platform.hr.payroll.read',         'hr', 'HR & Workforce Suite', 'CRM & People', 'hr.payroll', NULL, NULL, 'SCREEN', 'read', 'Staff Payroll & Salary', 'View staff payroll and salary slips.', '/platform/hr/payroll', TRUE, 132),
    ('platform.hr.recruitment.read',     'hr', 'HR & Workforce Suite', 'CRM & People', 'hr.recruitment', NULL, NULL, 'SCREEN', 'read', 'HR Recruitment', 'View job requisitions and applicants.', '/platform/hr/recruitment', FALSE, 133),
    ('platform.hr.onboarding.read',      'hr', 'HR & Workforce Suite', 'CRM & People', 'hr.onboarding', NULL, NULL, 'SCREEN', 'read', 'HR Onboarding', 'View employee onboarding checklists.', '/platform/hr/onboarding', FALSE, 134),
    ('platform.hr.training.read',        'hr', 'HR & Workforce Suite', 'CRM & People', 'hr.training', NULL, NULL, 'SCREEN', 'read', 'HR Training & Learning', 'View staff training programs.', '/platform/hr/training', FALSE, 135),
    ('platform.hr.policies.read',        'hr', 'HR & Workforce Suite', 'CRM & People', 'hr.policies', NULL, NULL, 'SCREEN', 'read', 'HR Policies & Documents', 'View HR policies and handbook.', '/platform/hr/policies', FALSE, 136),
    ('platform.hr.crud.create',          'hr', 'HR & Workforce Suite', 'CRM & People', 'hr.overview', NULL, NULL, 'CRUD', 'create', 'Create HR Records', 'Create job postings, policies, payroll runs, or leaves.', '/platform/hr/overview', FALSE, 137),
    ('platform.hr.crud.read',            'hr', 'HR & Workforce Suite', 'CRM & People', 'hr.overview', NULL, NULL, 'CRUD', 'read', 'Read HR Records', 'Read workforce, attendance, and payroll data.', '/platform/hr/overview', FALSE, 138),
    ('platform.hr.crud.update',          'hr', 'HR & Workforce Suite', 'CRM & People', 'hr.overview', NULL, NULL, 'CRUD', 'update', 'Update HR Records', 'Approve leaves, update applicants, edit policies.', '/platform/hr/overview', TRUE, 139),
    ('platform.hr.crud.delete',          'hr', 'HR & Workforce Suite', 'CRM & People', 'hr.overview', NULL, NULL, 'CRUD', 'delete', 'Delete HR Records', 'Delete HR policies, jobs, or records.', '/platform/hr/overview', TRUE, 139),

    ('platform.finance.read',            'finance', 'Corporate Finance Suite', 'CRM & People', 'finance.main', NULL, NULL, 'SCREEN', 'read', 'View Corporate Finance Suite', 'Access ledger, P&L, budgets, and vouchers.', '/platform/finance', TRUE, 140),
    ('platform.finance.crud.create',     'finance', 'Corporate Finance Suite', 'CRM & People', 'finance.main', NULL, NULL, 'CRUD', 'create', 'Create Finance Entries', 'Create vouchers, budgets, and ledger entries.', '/platform/finance', TRUE, 141),
    ('platform.finance.crud.read',       'finance', 'Corporate Finance Suite', 'CRM & People', 'finance.main', NULL, NULL, 'CRUD', 'read', 'Read Finance Records', 'View financial statements and vouchers.', '/platform/finance', TRUE, 142),
    ('platform.finance.crud.update',     'finance', 'Corporate Finance Suite', 'CRM & People', 'finance.main', NULL, NULL, 'CRUD', 'update', 'Update & Approve Finance Entries', 'Approve vouchers and edit budgets.', '/platform/finance', TRUE, 143),
    ('platform.finance.crud.delete',     'finance', 'Corporate Finance Suite', 'CRM & People', 'finance.main', NULL, NULL, 'CRUD', 'delete', 'Delete Finance Entries', 'Delete draft vouchers or entries.', '/platform/finance', TRUE, 144),

    ('platform.offices.read',                     'offices', 'Offices & Facilities', 'CRM & People', 'offices.main', NULL, NULL, 'SCREEN', 'read', 'View Offices & Facilities', 'Access office buildings and facilities.', '/platform/offices', FALSE, 150),
    ('platform.offices.tab.offices.view',         'offices', 'Offices & Facilities', 'CRM & People', 'offices.main', 'offices.main.tab.offices', NULL, 'TAB', 'view', 'Offices & Workspaces Tab', 'View office buildings and workspaces.', '/platform/offices?tab=0', FALSE, 151),
    ('platform.offices.tab.booking.view',         'offices', 'Offices & Facilities', 'CRM & People', 'offices.main', 'offices.main.tab.booking', NULL, 'TAB', 'view', 'Room & Desk Booking Tab', 'View meeting room and desk bookings.', '/platform/offices?tab=2', FALSE, 152),
    ('platform.offices.tab.maintenance.view',     'offices', 'Offices & Facilities', 'CRM & People', 'offices.main', 'offices.main.tab.maintenance', NULL, 'TAB', 'view', 'Facility Maintenance Tab', 'View maintenance tickets and vendor contracts.', '/platform/offices?tab=3', FALSE, 153),
    ('platform.offices.tab.safety.view',          'offices', 'Offices & Facilities', 'CRM & People', 'offices.main', 'offices.main.tab.safety', NULL, 'TAB', 'view', 'Safety & Compliance Tab', 'View workplace safety inspections.', '/platform/offices?tab=4', FALSE, 154),
    ('platform.offices.tab.devices.view',         'offices', 'Offices & Facilities', 'CRM & People', 'offices.main', 'offices.main.tab.devices', NULL, 'TAB', 'view', 'Smart Office Devices Tab', 'View smart office IoT devices.', '/platform/offices?tab=5', FALSE, 155),
    ('platform.offices.tab.utilities.view',       'offices', 'Offices & Facilities', 'CRM & People', 'offices.main', 'offices.main.tab.utilities', NULL, 'TAB', 'view', 'Utilities & Energy Tab', 'View office utility and energy usage.', '/platform/offices?tab=6', FALSE, 156),
    ('platform.offices.crud.create',              'offices', 'Offices & Facilities', 'CRM & People', 'offices.main', NULL, NULL, 'CRUD', 'create', 'Create Facility Records', 'Add offices, bookings, maintenance, or devices.', '/platform/offices', FALSE, 157),
    ('platform.offices.crud.read',                'offices', 'Offices & Facilities', 'CRM & People', 'offices.main', NULL, NULL, 'CRUD', 'read', 'Read Facility Records', 'Read buildings, bookings, and device logs.', '/platform/offices', FALSE, 158),
    ('platform.offices.crud.update',              'offices', 'Offices & Facilities', 'CRM & People', 'offices.main', NULL, NULL, 'CRUD', 'update', 'Update Facility Records', 'Edit offices, bookings, and maintenance.', '/platform/offices', FALSE, 158),
    ('platform.offices.crud.delete',              'offices', 'Offices & Facilities', 'CRM & People', 'offices.main', NULL, NULL, 'CRUD', 'delete', 'Delete Facility Records', 'Remove offices, bookings, or devices.', '/platform/offices', TRUE, 159),

    -- ── PARTNERS & ECOSYSTEM ──
    ('platform.partners_hub.read',                     'partners_onboarding', 'Partner Management Hub', 'Partners & Ecosystem', 'partners_onboarding.main', NULL, NULL, 'SCREEN', 'read', 'View Partner Management Hub', 'Access integrated partner onboarding hub.', '/platform/partners/hub', FALSE, 160),
    ('platform.partners_hub.tab.dashboard.view',       'partners_onboarding', 'Partner Management Hub', 'Partners & Ecosystem', 'partners_onboarding.main', 'partners_onboarding.main.tab.dashboard', NULL, 'TAB', 'view', 'Hub Dashboard Tab', 'View partner onboarding KPIs.', '/platform/partners/hub?tab=0', FALSE, 161),
    ('platform.partners_hub.tab.applications.view',    'partners_onboarding', 'Partner Management Hub', 'Partners & Ecosystem', 'partners_onboarding.main', 'partners_onboarding.main.tab.applications', NULL, 'TAB', 'view', 'Applications Tab', 'View partner onboarding applications.', '/platform/partners/hub?tab=1', FALSE, 162),
    ('platform.partners_hub.tab.kyc.view',             'partners_onboarding', 'Partner Management Hub', 'Partners & Ecosystem', 'partners_onboarding.main', 'partners_onboarding.main.tab.kyc', NULL, 'TAB', 'view', 'KYC Verification Tab', 'View partner KYC records.', '/platform/partners/hub?tab=2', TRUE, 163),
    ('platform.partners_hub.tab.loans.view',           'partners_onboarding', 'Partner Management Hub', 'Partners & Ecosystem', 'partners_onboarding.main', 'partners_onboarding.main.tab.loans', NULL, 'TAB', 'view', 'Loan Reviews Tab', 'View partner financing requests.', '/platform/partners/hub?tab=3', TRUE, 164),
    ('platform.partners_hub.tab.zones.view',           'partners_onboarding', 'Partner Management Hub', 'Partners & Ecosystem', 'partners_onboarding.main', 'partners_onboarding.main.tab.zones', NULL, 'TAB', 'view', 'Zone Management Tab', 'View partner geographic zones.', '/platform/partners/hub?tab=4', FALSE, 164),
    ('platform.partners_hub.tab.activation.view',      'partners_onboarding', 'Partner Management Hub', 'Partners & Ecosystem', 'partners_onboarding.main', 'partners_onboarding.main.tab.activation', NULL, 'TAB', 'view', 'Activation Tab', 'View partner activation queue.', '/platform/partners/hub?tab=5', TRUE, 164),
    ('platform.partners_hub.tab.settings.view',        'partners_onboarding', 'Partner Management Hub', 'Partners & Ecosystem', 'partners_onboarding.main', 'partners_onboarding.main.tab.settings', NULL, 'TAB', 'view', 'Partner Program Settings Tab', 'View onboarding program settings.', '/platform/partners/hub?tab=6', TRUE, 164),
    ('platform.partners_hub.tab.audit_reports.view',   'partners_onboarding', 'Partner Management Hub', 'Partners & Ecosystem', 'partners_onboarding.main', 'partners_onboarding.main.tab.audit_reports', NULL, 'TAB', 'view', 'Audit & Reports Tab', 'View partner onboarding audit logs & reports.', '/platform/partners/hub?tab=7', FALSE, 164),
    ('platform.partners_hub.crud.create',              'partners_onboarding', 'Partner Management Hub', 'Partners & Ecosystem', 'partners_onboarding.main', NULL, NULL, 'CRUD', 'create', 'Create Partner Hub Records', 'Create applications, zones, or plans.', '/platform/partners/hub', FALSE, 179),
    ('platform.partners_hub.crud.read',                'partners_onboarding', 'Partner Management Hub', 'Partners & Ecosystem', 'partners_onboarding.main', NULL, NULL, 'CRUD', 'read', 'Read Partner Hub Records', 'Read partner hub records.', '/platform/partners/hub', FALSE, 179),
    ('platform.partners_hub.crud.update',              'partners_onboarding', 'Partner Management Hub', 'Partners & Ecosystem', 'partners_onboarding.main', NULL, NULL, 'CRUD', 'update', 'Update & Approve Partner Hub Records', 'Review, verify, approve, or edit hub items.', '/platform/partners/hub', TRUE, 179),
    ('platform.partners_hub.crud.delete',              'partners_onboarding', 'Partner Management Hub', 'Partners & Ecosystem', 'partners_onboarding.main', NULL, NULL, 'CRUD', 'delete', 'Delete Partner Hub Records', 'Delete zones or draft applications.', '/platform/partners/hub', TRUE, 179),

    ('platform.institutes.onboard.read', 'institutes', 'Partner Directory & Onboarding', 'Partners & Ecosystem', 'institutes.register', NULL, NULL, 'SCREEN', 'read', 'Onboard Partner Screen', 'Access new partner registration wizard.', '/platform/institutes/register', FALSE, 181),
    ('platform.institutes.crud.read',    'institutes', 'Partner Directory & Onboarding', 'Partners & Ecosystem', 'institutes.main', NULL, NULL, 'CRUD', 'read', 'Read Partner Directory', 'View partner organizations and 360 profiles.', '/platform/institutes', FALSE, 181),

    ('platform.domains.crud.create', 'domains', 'Partner Custom Domains', 'Partners & Ecosystem', 'domains.main', NULL, NULL, 'CRUD', 'create', 'Bind Custom Domain', 'Add new custom domains for partners.', '/platform/domains', FALSE, 201),
    ('platform.domains.crud.read',   'domains', 'Partner Custom Domains', 'Partners & Ecosystem', 'domains.main', NULL, NULL, 'CRUD', 'read', 'Read Custom Domains', 'View custom domains and DNS records.', '/platform/domains', FALSE, 202),
    ('platform.domains.crud.update', 'domains', 'Partner Custom Domains', 'Partners & Ecosystem', 'domains.main', NULL, NULL, 'CRUD', 'update', 'Update & Verify Domains', 'Update domain routing, verify DNS, provision SSL.', '/platform/domains', TRUE, 203),
    ('platform.domains.crud.delete', 'domains', 'Partner Custom Domains', 'Partners & Ecosystem', 'domains.main', NULL, NULL, 'CRUD', 'delete', 'Remove Custom Domains', 'Delete partner custom domain bindings.', '/platform/domains', TRUE, 204),

    ('platform.modules.tab.all_modules.view',     'modules', 'Partner Entitlements', 'Partners & Ecosystem', 'modules.main', 'modules.main.tab.all_modules', NULL, 'TAB', 'view', 'All Modules Tab', 'View all system modules catalog.', '/platform/modules?tab=0', FALSE, 211),
    ('platform.modules.tab.categories.view',      'modules', 'Partner Entitlements', 'Partners & Ecosystem', 'modules.main', 'modules.main.tab.categories', NULL, 'TAB', 'view', 'Module Categories Tab', 'View module categories.', '/platform/modules?tab=1', FALSE, 212),
    ('platform.modules.tab.assign_modules.view',  'modules', 'Partner Entitlements', 'Partners & Ecosystem', 'modules.main', 'modules.main.tab.assign_modules', NULL, 'TAB', 'view', 'Assign to Partners Tab', 'View partner module assignments.', '/platform/modules?tab=2', FALSE, 213),
    ('platform.modules.tab.module_requests.view', 'modules', 'Partner Entitlements', 'Partners & Ecosystem', 'modules.main', 'modules.main.tab.module_requests', NULL, 'TAB', 'view', 'Module Requests Tab', 'View partner module activation requests.', '/platform/modules?tab=3', FALSE, 214),
    ('platform.modules.crud.create',              'modules', 'Partner Entitlements', 'Partners & Ecosystem', 'modules.main', NULL, NULL, 'CRUD', 'create', 'Create Modules & Categories', 'Create new modules or categories.', '/platform/modules', TRUE, 215),
    ('platform.modules.crud.read',                'modules', 'Partner Entitlements', 'Partners & Ecosystem', 'modules.main', NULL, NULL, 'CRUD', 'read', 'Read Modules & Requests', 'View module catalog and requests.', '/platform/modules', FALSE, 216),
    ('platform.modules.crud.update',              'modules', 'Partner Entitlements', 'Partners & Ecosystem', 'modules.main', NULL, NULL, 'CRUD', 'update', 'Assign & Approve Modules', 'Toggle partner entitlements and approve requests.', '/platform/modules', TRUE, 217),
    ('platform.modules.crud.delete',              'modules', 'Partner Entitlements', 'Partners & Ecosystem', 'modules.main', NULL, NULL, 'CRUD', 'delete', 'Delete Modules & Categories', 'Delete custom modules or categories.', '/platform/modules', TRUE, 218),

    ('platform.subscriptions.tab.plans.view',         'subscriptions', 'Partner Plans & Billing', 'Partners & Ecosystem', 'subscriptions.main', 'subscriptions.main.tab.plans', NULL, 'TAB', 'view', 'Licensing Plans Tab', 'View partner licensing plans.', '/platform/subscriptions/plans', FALSE, 221),
    ('platform.subscriptions.tab.subscriptions.view', 'subscriptions', 'Partner Plans & Billing', 'Partners & Ecosystem', 'subscriptions.main', 'subscriptions.main.tab.subscriptions', NULL, 'TAB', 'view', 'Partner Subscriptions Tab', 'View active partner subscriptions.', '/platform/subscriptions', FALSE, 222),
    ('platform.subscriptions.tab.billing.view',       'subscriptions', 'Partner Plans & Billing', 'Partners & Ecosystem', 'subscriptions.main', 'subscriptions.main.tab.billing', NULL, 'TAB', 'view', 'Billing & Invoices Tab', 'View invoices and payment ledger.', '/platform/billing', FALSE, 223),
    ('platform.subscriptions.tab.coupons.view',       'subscriptions', 'Partner Plans & Billing', 'Partners & Ecosystem', 'subscriptions.main', 'subscriptions.main.tab.coupons', NULL, 'TAB', 'view', 'Coupons Tab', 'View discount coupons.', '/platform/subscriptions?tab=3', FALSE, 224),
    ('platform.subscriptions.crud.create',            'subscriptions', 'Partner Plans & Billing', 'Partners & Ecosystem', 'subscriptions.main', NULL, NULL, 'CRUD', 'create', 'Create Plans, Invoices & Coupons', 'Create licensing plans, invoices, or coupons.', '/platform/subscriptions', TRUE, 225),
    ('platform.subscriptions.crud.read',              'subscriptions', 'Partner Plans & Billing', 'Partners & Ecosystem', 'subscriptions.main', NULL, NULL, 'CRUD', 'read', 'Read Plans & Billing', 'View plans, subscriptions, and invoices.', '/platform/subscriptions', FALSE, 226),
    ('platform.subscriptions.crud.update',            'subscriptions', 'Partner Plans & Billing', 'Partners & Ecosystem', 'subscriptions.main', NULL, NULL, 'CRUD', 'update', 'Update Plans & Subscriptions', 'Edit plans, transition subscriptions, mark paid.', '/platform/subscriptions', TRUE, 227),
    ('platform.subscriptions.crud.delete',            'subscriptions', 'Partner Plans & Billing', 'Partners & Ecosystem', 'subscriptions.main', NULL, NULL, 'CRUD', 'delete', 'Delete Plans, Invoices & Coupons', 'Delete plans, void invoices, or remove coupons.', '/platform/subscriptions', TRUE, 228),

    ('platform.analytics.tab.overview.view',      'analytics', 'Partner SaaS Analytics', 'Partners & Ecosystem', 'analytics.main', 'analytics.main.tab.overview', NULL, 'TAB', 'view', 'Overview & Revenue Tab', 'View revenue and MRR analytics.', '/platform/analytics?tab=0', FALSE, 241),
    ('platform.analytics.tab.usage.view',         'analytics', 'Partner SaaS Analytics', 'Partners & Ecosystem', 'analytics.main', 'analytics.main.tab.usage', NULL, 'TAB', 'view', 'Usage & Adoption Tab', 'View platform usage & adoption metrics.', '/platform/analytics?tab=1', FALSE, 242),
    ('platform.analytics.tab.cohorts.view',       'analytics', 'Partner SaaS Analytics', 'Partners & Ecosystem', 'analytics.main', 'analytics.main.tab.cohorts', NULL, 'TAB', 'view', 'Cohorts & Retention Tab', 'View retention cohorts.', '/platform/analytics?tab=2', FALSE, 243),
    ('platform.analytics.tab.partners_risk.view', 'analytics', 'Partner SaaS Analytics', 'Partners & Ecosystem', 'analytics.main', 'analytics.main.tab.partners_risk', NULL, 'TAB', 'view', 'Partners & Billing Risk Tab', 'View at-risk partner accounts.', '/platform/analytics?tab=3', FALSE, 244),
    ('platform.analytics.crud.read',              'analytics', 'Partner SaaS Analytics', 'Partners & Ecosystem', 'analytics.main', NULL, NULL, 'CRUD', 'read', 'Read SaaS Analytics', 'Read analytics datasets.', '/platform/analytics', FALSE, 245),

    ('platform.support.crud.read',   'support', 'Partner Support Sessions', 'Partners & Ecosystem', 'support.main', NULL, NULL, 'CRUD', 'read', 'Read Support Sessions', 'View support session logs.', '/platform/support-sessions', FALSE, 251),
    ('platform.support.crud.update', 'support', 'Partner Support Sessions', 'Partners & Ecosystem', 'support.main', NULL, NULL, 'CRUD', 'update', 'End / Manage Support Sessions', 'End or revoke active support sessions.', '/platform/support-sessions', TRUE, 253),
    ('platform.support.crud.delete', 'support', 'Partner Support Sessions', 'Partners & Ecosystem', 'support.main', NULL, NULL, 'CRUD', 'delete', 'Revoke Support Sessions', 'Force-revoke support sessions.', '/platform/support-sessions', TRUE, 254),

    ('platform.tickets.crud.create', 'tickets', 'Partner Helpdesk', 'Partners & Ecosystem', 'tickets.main', NULL, NULL, 'CRUD', 'create', 'Create Support Tickets', 'Create or reply to tickets.', '/platform/tickets', FALSE, 261),
    ('platform.tickets.crud.read',   'tickets', 'Partner Helpdesk', 'Partners & Ecosystem', 'tickets.main', NULL, NULL, 'CRUD', 'read', 'Read Support Tickets', 'View partner support tickets.', '/platform/tickets', FALSE, 262),
    ('platform.tickets.crud.update', 'tickets', 'Partner Helpdesk', 'Partners & Ecosystem', 'tickets.main', NULL, NULL, 'CRUD', 'update', 'Update & Escalate Tickets', 'Assign, change status, or escalate tickets.', '/platform/tickets', FALSE, 263),
    ('platform.tickets.crud.delete', 'tickets', 'Partner Helpdesk', 'Partners & Ecosystem', 'tickets.main', NULL, NULL, 'CRUD', 'delete', 'Delete Support Tickets', 'Close or delete ticket entries.', '/platform/tickets', TRUE, 264),

    ('platform.compliance.tab.documents.view',     'compliance', 'Partner Legal & DPDP', 'Partners & Ecosystem', 'compliance.main', 'compliance.main.tab.documents', NULL, 'TAB', 'view', 'Legal Documents Tab', 'View legal agreements and versions.', '/platform/compliance/documents', FALSE, 271),
    ('platform.compliance.tab.agreements.view',    'compliance', 'Partner Legal & DPDP', 'Partners & Ecosystem', 'compliance.main', 'compliance.main.tab.agreements', NULL, 'TAB', 'view', 'Partner Acceptances Tab', 'View partner legal acceptances.', '/platform/compliance/agreements', FALSE, 272),
    ('platform.compliance.tab.data_requests.view', 'compliance', 'Partner Legal & DPDP', 'Partners & Ecosystem', 'compliance.main', 'compliance.main.tab.data_requests', NULL, 'TAB', 'view', 'DPDP & Data Rights Tab', 'View DPDP DSAR and erasure requests.', '/platform/compliance/data-requests', TRUE, 273),
    ('platform.compliance.tab.retention.view',     'compliance', 'Partner Legal & DPDP', 'Partners & Ecosystem', 'compliance.main', 'compliance.main.tab.retention', NULL, 'TAB', 'view', 'Retention & Breaches Tab', 'View retention policies and 72h breaches.', '/platform/compliance/retention', TRUE, 274),
    ('platform.compliance.tab.governance.view',    'compliance', 'Partner Legal & DPDP', 'Partners & Ecosystem', 'compliance.main', 'compliance.main.tab.governance', NULL, 'TAB', 'view', 'Sub-processors & RoPA Tab', 'View sub-processors, RoPA, and DPO.', '/platform/compliance/governance', FALSE, 275),
    ('platform.compliance.crud.create',            'compliance', 'Partner Legal & DPDP', 'Partners & Ecosystem', 'compliance.main', NULL, NULL, 'CRUD', 'create', 'Create Compliance Records', 'Publish legal documents, log incidents, add sub-processors.', '/platform/compliance/documents', TRUE, 276),
    ('platform.compliance.crud.read',              'compliance', 'Partner Legal & DPDP', 'Partners & Ecosystem', 'compliance.main', NULL, NULL, 'CRUD', 'read', 'Read Compliance Records', 'Read compliance, DPDP, and governance records.', '/platform/compliance/documents', FALSE, 277),
    ('platform.compliance.crud.update',            'compliance', 'Partner Legal & DPDP', 'Partners & Ecosystem', 'compliance.main', NULL, NULL, 'CRUD', 'update', 'Update Compliance Records', 'Process DSARs, update policies, and manage DPO.', '/platform/compliance/documents', TRUE, 278),
    ('platform.compliance.crud.delete',            'compliance', 'Partner Legal & DPDP', 'Partners & Ecosystem', 'compliance.main', NULL, NULL, 'CRUD', 'delete', 'Delete Compliance Records', 'Archive or delete draft legal docs/policies.', '/platform/compliance/documents', TRUE, 278),

    ('platform.data.tab.storage.view',   'data_storage', 'Partner Data & Backups', 'Partners & Ecosystem', 'data_storage.main', 'data_storage.main.tab.storage', NULL, 'TAB', 'view', 'Partner Storage Tab', 'View partner storage utilization.', '/platform/data-management', FALSE, 281),
    ('platform.data.tab.backups.view',   'data_storage', 'Partner Data & Backups', 'Partners & Ecosystem', 'data_storage.main', 'data_storage.main.tab.backups', NULL, 'TAB', 'view', 'Backup Monitoring Tab', 'View backup snapshots and DR console.', '/platform/backups', FALSE, 282),
    ('platform.data.tab.deletions.view', 'data_storage', 'Partner Data & Backups', 'Partners & Ecosystem', 'data_storage.main', 'data_storage.main.tab.deletions', NULL, 'TAB', 'view', 'Deletion Workflows Tab', 'View partner deletion workflows.', '/platform/data-management/deletions', TRUE, 283),
    ('platform.data.tab.integrity.view', 'data_storage', 'Partner Data & Backups', 'Partners & Ecosystem', 'data_storage.main', 'data_storage.main.tab.integrity', NULL, 'TAB', 'view', 'Isolation Monitor Tab', 'View tenant RLS isolation monitor.', '/platform/data-management/integrity', FALSE, 284),
    ('platform.data.crud.create',        'data_storage', 'Partner Data & Backups', 'Partners & Ecosystem', 'data_storage.main', NULL, NULL, 'CRUD', 'create', 'Trigger Backups & Exports', 'Trigger manual backups or data exports.', '/platform/data-management', TRUE, 285),
    ('platform.data.crud.read',          'data_storage', 'Partner Data & Backups', 'Partners & Ecosystem', 'data_storage.main', NULL, NULL, 'CRUD', 'read', 'Read Storage & Backup Telemetry', 'View storage, backup, and integrity data.', '/platform/data-management', FALSE, 286),
    ('platform.data.crud.update',        'data_storage', 'Partner Data & Backups', 'Partners & Ecosystem', 'data_storage.main', NULL, NULL, 'CRUD', 'update', 'Update DR Policy & Deletion Status', 'Modify DR policy or approve deletion stages.', '/platform/data-management', TRUE, 287),
    ('platform.data.crud.delete',        'data_storage', 'Partner Data & Backups', 'Partners & Ecosystem', 'data_storage.main', NULL, NULL, 'CRUD', 'delete', 'Execute Tenant Data Deletion', 'Purge expired backups or execute data erasure.', '/platform/data-management', TRUE, 288),

    -- ── INFRASTRUCTURE & GOVERNANCE ──
    ('platform.users.crud.create',  'users', 'Company Team Users', 'Infrastructure & Governance', 'users.main', NULL, NULL, 'CRUD', 'create', 'Create Platform Staff Users', 'Invite and create company team users.', '/platform/users', TRUE, 291),
    ('platform.users.crud.read',    'users', 'Company Team Users', 'Infrastructure & Governance', 'users.main', NULL, NULL, 'CRUD', 'read', 'Read Platform Staff Users', 'View staff directory and profiles.', '/platform/users', FALSE, 292),
    ('platform.users.crud.update',  'users', 'Company Team Users', 'Infrastructure & Governance', 'users.main', NULL, NULL, 'CRUD', 'update', 'Edit Platform Staff Users', 'Update staff roles, status, or reporting manager.', '/platform/users', TRUE, 293),
    ('platform.users.crud.delete',  'users', 'Company Team Users', 'Infrastructure & Governance', 'users.main', NULL, NULL, 'CRUD', 'delete', 'Delete / Disable Platform Staff Users', 'Disable or delete company team user accounts.', '/platform/users', TRUE, 294),
    ('platform.users.feature.export','users','Company Team Users', 'Infrastructure & Governance', 'users.main', NULL, NULL, 'FEATURE', 'export', 'Export Staff Directory', 'Export staff users to CSV/XLSX.', '/platform/users', FALSE, 295),

    -- Roles & Permissions (all 5 tabs + full CRUD + features)
    ('platform.roles.tab.roles.view',               'roles', 'Roles & Permissions', 'Infrastructure & Governance', 'roles.main', 'roles.main.tab.roles', NULL, 'TAB', 'view', 'Roles Directory Tab', 'View Roles directory tab (/platform/roles?tab=0).', '/platform/roles?tab=0', FALSE, 301),
    ('platform.roles.tab.hierarchy.view',           'roles', 'Roles & Permissions', 'Infrastructure & Governance', 'roles.main', 'roles.main.tab.hierarchy', NULL, 'TAB', 'view', 'Role Hierarchy Tab', 'View interactive Role Hierarchy tab (/platform/roles?tab=1).', '/platform/roles?tab=1', FALSE, 302),
    ('platform.roles.tab.assign_permissions.view',  'roles', 'Roles & Permissions', 'Infrastructure & Governance', 'roles.main', 'roles.main.tab.assign_permissions', NULL, 'TAB', 'view', 'Assign Permissions Tab', 'View 5-Dimension Assign Permissions matrix tab (/platform/roles?tab=2).', '/platform/roles?tab=2', FALSE, 303),
    ('platform.roles.tab.drafted_permissions.view', 'roles', 'Roles & Permissions', 'Infrastructure & Governance', 'roles.main', 'roles.main.tab.drafted_permissions', NULL, 'TAB', 'view', 'Drafted Permissions Tab', 'View Drafted Permissions comparison tab (/platform/roles?tab=3).', '/platform/roles?tab=3', FALSE, 304),
    ('platform.roles.tab.user_overrides.view',      'roles', 'Roles & Permissions', 'Infrastructure & Governance', 'roles.main', 'roles.main.tab.user_overrides', NULL, 'TAB', 'view', 'User Overrides Tab', 'View Per-User Overrides tab (/platform/roles?tab=4).', '/platform/roles?tab=4', TRUE, 305),
    ('platform.roles.crud.create',                  'roles', 'Roles & Permissions', 'Infrastructure & Governance', 'roles.main', NULL, NULL, 'CRUD', 'create', 'Create Roles', 'Create new system or custom roles and sub-roles.', '/platform/roles', TRUE, 306),
    ('platform.roles.crud.read',                    'roles', 'Roles & Permissions', 'Infrastructure & Governance', 'roles.main', NULL, NULL, 'CRUD', 'read', 'Read Roles & Matrix', 'Read roles, hierarchy, assigned users, and audit logs.', '/platform/roles', FALSE, 307),
    ('platform.roles.crud.update',                  'roles', 'Roles & Permissions', 'Infrastructure & Governance', 'roles.main', NULL, NULL, 'CRUD', 'update', 'Update Roles & Draft Permissions', 'Edit role details, hierarchy, and save permission drafts.', '/platform/roles', TRUE, 308),
    ('platform.roles.crud.delete',                  'roles', 'Roles & Permissions', 'Infrastructure & Governance', 'roles.main', NULL, NULL, 'CRUD', 'delete', 'Delete Roles & Overrides', 'Delete custom roles or remove user overrides.', '/platform/roles', TRUE, 309),
    ('platform.roles.feature.publish',              'roles', 'Roles & Permissions', 'Infrastructure & Governance', 'roles.main', NULL, NULL, 'FEATURE', 'publish', 'Publish Permissions Live', 'Publish drafted permission changes live to users.', '/platform/roles', TRUE, 310),
    ('platform.roles.feature.clone',                'roles', 'Roles & Permissions', 'Infrastructure & Governance', 'roles.main', NULL, NULL, 'FEATURE', 'clone', 'Clone Roles', 'Clone existing roles with their permission matrix.', '/platform/roles', FALSE, 311),
    ('platform.roles.feature.simulate',             'roles', 'Roles & Permissions', 'Infrastructure & Governance', 'roles.main', NULL, NULL, 'FEATURE', 'simulate', 'Simulate Role Access', 'Preview effective screens, tabs, and routes for a role.', '/platform/roles', FALSE, 312),
    ('platform.roles.feature.rollback',             'roles', 'Roles & Permissions', 'Infrastructure & Governance', 'roles.main', NULL, NULL, 'FEATURE', 'rollback', 'Rollback Role Versions', 'Restore historical published permission snapshots.', '/platform/roles', TRUE, 313),
    ('platform.roles.feature.overrides',            'roles', 'Roles & Permissions', 'Infrastructure & Governance', 'roles.main', NULL, NULL, 'FEATURE', 'manage_overrides', 'Manage Per-User Overrides', 'Grant or revoke individual user permission overrides.', '/platform/roles', TRUE, 314),
    ('platform.roles.feature.export',               'roles', 'Roles & Permissions', 'Infrastructure & Governance', 'roles.main', NULL, NULL, 'FEATURE', 'export', 'Export Role Hierarchy PDF', 'Download role hierarchy PDF report.', '/platform/roles', FALSE, 314),

    -- Vault Secrets
    ('platform.vault.crud.create',    'vault', 'Vault Secrets', 'Infrastructure & Governance', 'vault.main', NULL, NULL, 'CRUD', 'create', 'Create Vault Secrets', 'Store new encrypted secrets in Vault.', '/platform/vault', TRUE, 321),
    ('platform.vault.crud.read',      'vault', 'Vault Secrets', 'Infrastructure & Governance', 'vault.main', NULL, NULL, 'CRUD', 'read', 'Read Vault Metadata', 'View masked vault secrets and version history.', '/platform/vault', TRUE, 322),
    ('platform.vault.crud.update',    'vault', 'Vault Secrets', 'Infrastructure & Governance', 'vault.main', NULL, NULL, 'CRUD', 'update', 'Update & Rotate Secrets', 'Rotate or edit vault secret values.', '/platform/vault', TRUE, 323),
    ('platform.vault.crud.delete',    'vault', 'Vault Secrets', 'Infrastructure & Governance', 'vault.main', NULL, NULL, 'CRUD', 'delete', 'Delete Vault Secrets', 'Revoke or delete vault secrets.', '/platform/vault', TRUE, 324),
    ('platform.vault.feature.reveal', 'vault', 'Vault Secrets', 'Infrastructure & Governance', 'vault.main', NULL, NULL, 'FEATURE', 'reveal', 'Reveal Plaintext Secret', 'Decrypt and copy plaintext vault secret values.', '/platform/vault', TRUE, 325),

    -- Identity & Orgs
    ('platform.identity.read',                       'identity', 'Identity & Orgs', 'Infrastructure & Governance', 'identity.main', NULL, NULL, 'SCREEN', 'read', 'View Identity & Orgs Hub', 'Access centralized identity & SSO hub.', '/platform/identity', FALSE, 330),
    ('platform.identity.tab.organizations.view',     'identity', 'Identity & Orgs', 'Infrastructure & Governance', 'identity.main', 'identity.main.tab.organizations', NULL, 'TAB', 'view', 'Organizations & Hierarchy Tab', 'View organizations graph.', '/platform/identity?tab=0', FALSE, 331),
    ('platform.identity.tab.identities.view',        'identity', 'Identity & Orgs', 'Infrastructure & Governance', 'identity.main', 'identity.main.tab.identities', NULL, 'TAB', 'view', 'Central Identities & SSO Tab', 'View central identities and SSO sessions.', '/platform/identity?tab=1', FALSE, 332),
    ('platform.identity.tab.claim_simulator.view',   'identity', 'Identity & Orgs', 'Infrastructure & Governance', 'identity.main', 'identity.main.tab.claim_simulator', NULL, 'TAB', 'view', 'Context & Claim Simulator Tab', 'Simulate OIDC/context claims.', '/platform/identity?tab=2', FALSE, 333),
    ('platform.identity.tab.service_clients.view',   'identity', 'Identity & Orgs', 'Infrastructure & Governance', 'identity.main', 'identity.main.tab.service_clients', NULL, 'TAB', 'view', 'Service Clients & Outbox Tab', 'View OAuth service clients and webhook outbox.', '/platform/identity?tab=3', FALSE, 334),
    ('platform.identity.crud.create',                'identity', 'Identity & Orgs', 'Infrastructure & Governance', 'identity.main', NULL, NULL, 'CRUD', 'create', 'Create Organizations & Clients', 'Provision central organizations or clients.', '/platform/identity', TRUE, 335),
    ('platform.identity.crud.read',                  'identity', 'Identity & Orgs', 'Infrastructure & Governance', 'identity.main', NULL, NULL, 'CRUD', 'read', 'Read Identity & Orgs', 'Read organizations, users, and outbox.', '/platform/identity', FALSE, 336),
    ('platform.identity.crud.update',                'identity', 'Identity & Orgs', 'Infrastructure & Governance', 'identity.main', NULL, NULL, 'CRUD', 'update', 'Update Orgs & Revoke Sessions', 'Edit orgs, revoke SSO sessions, replay webhooks.', '/platform/identity', TRUE, 337),
    ('platform.identity.crud.delete',                'identity', 'Identity & Orgs', 'Infrastructure & Governance', 'identity.main', NULL, NULL, 'CRUD', 'delete', 'Delete Organizations & Clients', 'Deactivate or remove central organizations.', '/platform/identity', TRUE, 338),

    -- Payment Bridge Hub
    ('platform.payment_bridge.read',                    'payment_bridge', 'Payment Bridge Hub', 'Infrastructure & Governance', 'payment_bridge.main', NULL, NULL, 'SCREEN', 'read', 'View Payment Bridge Hub', 'Access multi-org payment bridge hub.', '/platform/payment-bridge', FALSE, 340),
    ('platform.payment_bridge.tab.terminals.view',      'payment_bridge', 'Payment Bridge Hub', 'Infrastructure & Governance', 'payment_bridge.main', 'payment_bridge.main.tab.terminals', NULL, 'TAB', 'view', 'Enrolled Terminals Tab', 'View UPI listener devices.', '/platform/payment-bridge?tab=0', FALSE, 341),
    ('platform.payment_bridge.tab.notifications.view',  'payment_bridge', 'Payment Bridge Hub', 'Infrastructure & Governance', 'payment_bridge.main', 'payment_bridge.main.tab.notifications', NULL, 'TAB', 'view', 'Live Notifications Tab', 'View raw payment notification events.', '/platform/payment-bridge?tab=1', FALSE, 342),
    ('platform.payment_bridge.tab.intents.view',        'payment_bridge', 'Payment Bridge Hub', 'Infrastructure & Governance', 'payment_bridge.main', 'payment_bridge.main.tab.intents', NULL, 'TAB', 'view', 'Payment Intents & QR Tab', 'View UPI intents and QR codes.', '/platform/payment-bridge?tab=2', FALSE, 343),
    ('platform.payment_bridge.tab.webhooks.view',       'payment_bridge', 'Payment Bridge Hub', 'Infrastructure & Governance', 'payment_bridge.main', 'payment_bridge.main.tab.webhooks', NULL, 'TAB', 'view', 'Webhook Outbox Tab', 'View payment webhook deliveries.', '/platform/payment-bridge?tab=3', FALSE, 344),
    ('platform.payment_bridge.crud.create',             'payment_bridge', 'Payment Bridge Hub', 'Infrastructure & Governance', 'payment_bridge.main', NULL, NULL, 'CRUD', 'create', 'Create Payment Intents', 'Generate payment intents and QR codes.', '/platform/payment-bridge', TRUE, 345),
    ('platform.payment_bridge.crud.read',               'payment_bridge', 'Payment Bridge Hub', 'Infrastructure & Governance', 'payment_bridge.main', NULL, NULL, 'CRUD', 'read', 'Read Payment Bridge Data', 'Read devices, intents, and notifications.', '/platform/payment-bridge', FALSE, 346),
    ('platform.payment_bridge.crud.update',             'payment_bridge', 'Payment Bridge Hub', 'Infrastructure & Governance', 'payment_bridge.main', NULL, NULL, 'CRUD', 'update', 'Manage Payment Terminals & Webhooks', 'Authorize terminals, match payments, replay webhooks.', '/platform/payment-bridge', TRUE, 347),
    ('platform.payment_bridge.crud.delete',             'payment_bridge', 'Payment Bridge Hub', 'Infrastructure & Governance', 'payment_bridge.main', NULL, NULL, 'CRUD', 'delete', 'Revoke Payment Terminals', 'Revoke or remove payment terminals.', '/platform/payment-bridge', TRUE, 348),

    -- SMS Gateway Hub
    ('platform.sms_gateway.read',               'sms_gateway', 'SMS Gateway Hub', 'Infrastructure & Governance', 'sms_gateway.main', NULL, NULL, 'SCREEN', 'read', 'View SMS Gateway Hub', 'Access multi-org SMS relay hub.', '/platform/sms-gateway', FALSE, 350),
    ('platform.sms_gateway.tab.devices.view',   'sms_gateway', 'SMS Gateway Hub', 'Infrastructure & Governance', 'sms_gateway.main', 'sms_gateway.main.tab.devices', NULL, 'TAB', 'view', 'Devices & Shared Relay Tab', 'View enrolled SMS relay devices.', '/platform/sms-gateway?tab=0', FALSE, 351),
    ('platform.sms_gateway.tab.sims.view',      'sms_gateway', 'SMS Gateway Hub', 'Infrastructure & Governance', 'sms_gateway.main', 'sms_gateway.main.tab.sims', NULL, 'TAB', 'view', 'SIM Inventory Tab', 'View SIM card slots and quotas.', '/platform/sms-gateway?tab=1', FALSE, 352),
    ('platform.sms_gateway.tab.queue.view',     'sms_gateway', 'SMS Gateway Hub', 'Infrastructure & Governance', 'sms_gateway.main', 'sms_gateway.main.tab.queue', NULL, 'TAB', 'view', 'SMS Queue & Logs Tab', 'View queued and delivered SMS logs.', '/platform/sms-gateway?tab=2', FALSE, 353),
    ('platform.sms_gateway.tab.webhooks.view',  'sms_gateway', 'SMS Gateway Hub', 'Infrastructure & Governance', 'sms_gateway.main', 'sms_gateway.main.tab.webhooks', NULL, 'TAB', 'view', 'Callback Outbox Tab', 'View SMS callback webhook deliveries.', '/platform/sms-gateway?tab=3', FALSE, 354),
    ('platform.sms_gateway.crud.create',        'sms_gateway', 'SMS Gateway Hub', 'Infrastructure & Governance', 'sms_gateway.main', NULL, NULL, 'CRUD', 'create', 'Dispatch SMS & Verify SIMs', 'Send SMS messages and trigger SIM verification.', '/platform/sms-gateway', TRUE, 355),
    ('platform.sms_gateway.crud.read',          'sms_gateway', 'SMS Gateway Hub', 'Infrastructure & Governance', 'sms_gateway.main', NULL, NULL, 'CRUD', 'read', 'Read SMS Gateway Data', 'Read devices, SIMs, and SMS logs.', '/platform/sms-gateway', FALSE, 356),
    ('platform.sms_gateway.crud.update',        'sms_gateway', 'SMS Gateway Hub', 'Infrastructure & Governance', 'sms_gateway.main', NULL, NULL, 'CRUD', 'update', 'Update SMS Relay & SIMs', 'Toggle shared relay, update SIMs, replay callbacks.', '/platform/sms-gateway', TRUE, 357),
    ('platform.sms_gateway.crud.delete',        'sms_gateway', 'SMS Gateway Hub', 'Infrastructure & Governance', 'sms_gateway.main', NULL, NULL, 'CRUD', 'delete', 'Remove SMS Devices', 'Deregister SMS relay devices.', '/platform/sms-gateway', TRUE, 358),

    -- Infra Monitor
    ('platform.infra.read',                    'infra', 'Infra Monitor', 'Infrastructure & Governance', 'infra.main', NULL, NULL, 'SCREEN', 'read', 'View Infra Monitor', 'Access Docker, DB, Redis, and server telemetry.', '/platform/infra', FALSE, 360),
    ('platform.infra.tab.overview.view',       'infra', 'Infra Monitor', 'Infrastructure & Governance', 'infra.main', 'infra.main.tab.overview', NULL, 'TAB', 'view', 'Overview & Topology Tab', 'View system topology and alerts.', '/platform/infra?tab=0', FALSE, 361),
    ('platform.infra.tab.containers.view',     'infra', 'Infra Monitor', 'Infrastructure & Governance', 'infra.main', 'infra.main.tab.containers', NULL, 'TAB', 'view', 'Docker & Services Tab', 'View Docker containers and resource limits.', '/platform/infra?tab=1', FALSE, 362),
    ('platform.infra.tab.db_redis_red.view',   'infra', 'Infra Monitor', 'Infrastructure & Governance', 'infra.main', 'infra.main.tab.db_redis_red', NULL, 'TAB', 'view', 'DB, Redis & API RED Tab', 'View DB, Redis, and latency metrics.', '/platform/infra?tab=2', FALSE, 363),
    ('platform.infra.tab.institutions.view',   'infra', 'Infra Monitor', 'Infrastructure & Governance', 'infra.main', 'infra.main.tab.institutions', NULL, 'TAB', 'view', 'Institutions Telemetry Tab', 'View per-institution infra metrics.', '/platform/infra?tab=3', FALSE, 364),
    ('platform.infra.crud.create',             'infra', 'Infra Monitor', 'Infrastructure & Governance', 'infra.main', NULL, NULL, 'CRUD', 'create', 'Run Infra Diagnostics', 'Execute safe diagnostic commands and alerts ack.', '/platform/infra', TRUE, 365),
    ('platform.infra.crud.read',               'infra', 'Infra Monitor', 'Infrastructure & Governance', 'infra.main', NULL, NULL, 'CRUD', 'read', 'Read Infra Logs & Configs', 'View container logs and resource profiles.', '/platform/infra', FALSE, 366),
    ('platform.infra.crud.update',             'infra', 'Infra Monitor', 'Infrastructure & Governance', 'infra.main', NULL, NULL, 'CRUD', 'update', 'Control Containers & Configs', 'Restart containers and tune CPU/RAM limits.', '/platform/infra', TRUE, 367),
    ('platform.infra.crud.delete',             'infra', 'Infra Monitor', 'Infrastructure & Governance', 'infra.main', NULL, NULL, 'CRUD', 'delete', 'Delete Container Profiles', 'Remove saved container resource profiles.', '/platform/infra', TRUE, 368),

    -- API Gateway
    ('platform.apis.read',        'apis', 'API Gateway', 'Infrastructure & Governance', 'apis.main', NULL, NULL, 'SCREEN', 'read', 'View API Gateway', 'Access API gateway endpoints and rate limits.', '/platform/apis', FALSE, 370),
    ('platform.apis.crud.create', 'apis', 'API Gateway', 'Infrastructure & Governance', 'apis.main', NULL, NULL, 'CRUD', 'create', 'Create API Gateway Rules', 'Add rate-limit rules or simulate traffic.', '/platform/apis', TRUE, 371),
    ('platform.apis.crud.read',   'apis', 'API Gateway', 'Infrastructure & Governance', 'apis.main', NULL, NULL, 'CRUD', 'read', 'Read API Gateway Telemetry', 'Read gateway rules and traffic logs.', '/platform/apis', FALSE, 372),
    ('platform.apis.crud.update', 'apis', 'API Gateway', 'Infrastructure & Governance', 'apis.main', NULL, NULL, 'CRUD', 'update', 'Update API Gateway Rules', 'Modify rate limits and route configs.', '/platform/apis', TRUE, 373),
    ('platform.apis.crud.delete', 'apis', 'API Gateway', 'Infrastructure & Governance', 'apis.main', NULL, NULL, 'CRUD', 'delete', 'Delete API Gateway Rules', 'Remove custom API gateway configs.', '/platform/apis', TRUE, 374),

    -- Lookup Management
    ('platform.lookups.read',        'lookups', 'Lookup Management', 'Infrastructure & Governance', 'lookups.main', NULL, NULL, 'SCREEN', 'read', 'View Lookup Management', 'Access system lookup keys and enum values.', '/platform/lookups', FALSE, 375),
    ('platform.lookups.crud.create', 'lookups', 'Lookup Management', 'Infrastructure & Governance', 'lookups.main', NULL, NULL, 'CRUD', 'create', 'Create Lookups & Values', 'Create lookup keys, values, and bulk imports.', '/platform/lookups', FALSE, 376),
    ('platform.lookups.crud.read',   'lookups', 'Lookup Management', 'Infrastructure & Governance', 'lookups.main', NULL, NULL, 'CRUD', 'read', 'Read Lookups & Audit Logs', 'View lookup values and audit logs.', '/platform/lookups', FALSE, 377),
    ('platform.lookups.crud.update', 'lookups', 'Lookup Management', 'Infrastructure & Governance', 'lookups.main', NULL, NULL, 'CRUD', 'update', 'Update & Reorder Lookups', 'Edit lookup values and sort orders.', '/platform/lookups', FALSE, 378),
    ('platform.lookups.crud.delete', 'lookups', 'Lookup Management', 'Infrastructure & Governance', 'lookups.main', NULL, NULL, 'CRUD', 'delete', 'Delete Lookups & Values', 'Delete lookup keys or values.', '/platform/lookups', TRUE, 379),

    -- Company Configuration
    ('platform.configuration.tab.general.view',    'configuration', 'Company Configuration', 'Infrastructure & Governance', 'configuration.main', 'configuration.main.tab.general', NULL, 'TAB', 'view', 'General & Branding Tab', 'View general and branding settings.', '/platform/config?tab=0', FALSE, 381),
    ('platform.configuration.tab.security.view',   'configuration', 'Company Configuration', 'Infrastructure & Governance', 'configuration.main', 'configuration.main.tab.security', NULL, 'TAB', 'view', 'Security & API Tab', 'View security policies and API keys.', '/platform/config?tab=1', TRUE, 382),
    ('platform.configuration.tab.providers.view',  'configuration', 'Company Configuration', 'Infrastructure & Governance', 'configuration.main', 'configuration.main.tab.providers', NULL, 'TAB', 'view', 'Providers & Gateways Tab', 'View email/SMS/payment providers.', '/platform/config?tab=2', TRUE, 383),
    ('platform.configuration.tab.operations.view', 'configuration', 'Company Configuration', 'Infrastructure & Governance', 'configuration.main', 'configuration.main.tab.operations', NULL, 'TAB', 'view', 'Operations & Flags Tab', 'View maintenance and operational flags.', '/platform/config?tab=3', FALSE, 384),
    ('platform.configuration.tab.versions.view',   'configuration', 'Company Configuration', 'Infrastructure & Governance', 'configuration.main', 'configuration.main.tab.versions', NULL, 'TAB', 'view', 'Version History Tab', 'View configuration version history.', '/platform/config?tab=4', FALSE, 385),
    ('platform.configuration.tab.lookups.view',    'configuration', 'Company Configuration', 'Infrastructure & Governance', 'configuration.main', 'configuration.main.tab.lookups', NULL, 'TAB', 'view', 'Config Lookups Tab', 'View configuration lookups tab.', '/platform/config?tab=5', FALSE, 385),
    ('platform.configuration.crud.create',         'configuration', 'Company Configuration', 'Infrastructure & Governance', 'configuration.main', NULL, NULL, 'CRUD', 'create', 'Create Config Entries', 'Add configuration keys or upload assets.', '/platform/config', TRUE, 386),
    ('platform.configuration.crud.read',           'configuration', 'Company Configuration', 'Infrastructure & Governance', 'configuration.main', NULL, NULL, 'CRUD', 'read', 'Read Config Settings', 'Read platform settings and versions.', '/platform/config', FALSE, 387),
    ('platform.configuration.crud.update',         'configuration', 'Company Configuration', 'Infrastructure & Governance', 'configuration.main', NULL, NULL, 'CRUD', 'update', 'Update Config Settings', 'Save settings, rollback versions, test providers.', '/platform/config', TRUE, 388),
    ('platform.configuration.crud.delete',         'configuration', 'Company Configuration', 'Infrastructure & Governance', 'configuration.main', NULL, NULL, 'CRUD', 'delete', 'Delete Config Entries', 'Delete custom config entries.', '/platform/config', TRUE, 388),

    -- Website CMS & Careers (all 10 tabs + full CRUD)
    ('platform.website.read',                        'website', 'Website CMS & Careers', 'Infrastructure & Governance', 'website.main', NULL, NULL, 'SCREEN', 'read', 'View Website CMS & Careers', 'Access public website CMS studio.', '/platform/website', FALSE, 390),
    ('platform.website.tab.header_footer.view',      'website', 'Website CMS & Careers', 'Infrastructure & Governance', 'website.main', 'website.main.tab.header_footer', NULL, 'TAB', 'view', 'Header & Footer Tab', 'View website header and footer studio.', '/platform/website?tab=0', FALSE, 391),
    ('platform.website.tab.pages.view',              'website', 'Website CMS & Careers', 'Infrastructure & Governance', 'website.main', 'website.main.tab.pages', NULL, 'TAB', 'view', 'Pages & Sections Tab', 'View CMS pages and sections.', '/platform/website?tab=1', FALSE, 392),
    ('platform.website.tab.products.view',           'website', 'Website CMS & Careers', 'Infrastructure & Governance', 'website.main', 'website.main.tab.products', NULL, 'TAB', 'view', 'Products & External Tab', 'View products and external links.', '/platform/website?tab=2', FALSE, 393),
    ('platform.website.tab.store.view',              'website', 'Website CMS & Careers', 'Infrastructure & Governance', 'website.main', 'website.main.tab.store', NULL, 'TAB', 'view', 'Store SKUs & Orders Tab', 'View store products and customer orders.', '/platform/website?tab=3', FALSE, 394),
    ('platform.website.tab.services.view',           'website', 'Website CMS & Careers', 'Infrastructure & Governance', 'website.main', 'website.main.tab.services', NULL, 'TAB', 'view', 'Services & Sectors Tab', 'View services, industries, and portfolio.', '/platform/website?tab=4', FALSE, 395),
    ('platform.website.tab.blogs_legal_faqs.view',   'website', 'Website CMS & Careers', 'Infrastructure & Governance', 'website.main', 'website.main.tab.blogs_legal_faqs', NULL, 'TAB', 'view', 'Blogs, Legal & FAQs Tab', 'View blogs, comments, legal docs, and FAQs.', '/platform/website?tab=5', FALSE, 396),
    ('platform.website.tab.bookings.view',           'website', 'Website CMS & Careers', 'Infrastructure & Governance', 'website.main', 'website.main.tab.bookings', NULL, 'TAB', 'view', 'Meeting Bookings Tab', 'View scheduled sales/demo meeting bookings.', '/platform/website?tab=6', FALSE, 397),
    ('platform.website.tab.enquiries.view',          'website', 'Website CMS & Careers', 'Infrastructure & Governance', 'website.main', 'website.main.tab.enquiries', NULL, 'TAB', 'view', 'Project Enquiries Tab', 'View project enquiries and leads.', '/platform/website?tab=7', FALSE, 398),
    ('platform.website.tab.careers.view',            'website', 'Website CMS & Careers', 'Infrastructure & Governance', 'website.main', 'website.main.tab.careers', NULL, 'TAB', 'view', 'Careers Control Tab', 'View job openings and applications.', '/platform/website?tab=8', FALSE, 399),
    ('platform.website.tab.seo_redirects.view',      'website', 'Website CMS & Careers', 'Infrastructure & Governance', 'website.main', 'website.main.tab.seo_redirects', NULL, 'TAB', 'view', 'SEO & 301 Redirects Tab', 'View 301 redirects and SEO settings.', '/platform/website?tab=9', FALSE, 399),
    ('platform.website.crud.create',                 'website', 'Website CMS & Careers', 'Infrastructure & Governance', 'website.main', NULL, NULL, 'CRUD', 'create', 'Create CMS Content', 'Create pages, blogs, products, SKUs, jobs, or redirects.', '/platform/website', FALSE, 399),
    ('platform.website.crud.read',                   'website', 'Website CMS & Careers', 'Infrastructure & Governance', 'website.main', NULL, NULL, 'CRUD', 'read', 'Read CMS Content', 'Read website CMS items, bookings, and enquiries.', '/platform/website', FALSE, 399),
    ('platform.website.crud.update',                 'website', 'Website CMS & Careers', 'Infrastructure & Governance', 'website.main', NULL, NULL, 'CRUD', 'update', 'Update CMS Content', 'Edit pages, blogs, orders, bookings, or SEO settings.', '/platform/website', FALSE, 399),
    ('platform.website.crud.delete',                 'website', 'Website CMS & Careers', 'Infrastructure & Governance', 'website.main', NULL, NULL, 'CRUD', 'delete', 'Delete CMS Content', 'Delete blogs, products, FAQs, redirects, or jobs.', '/platform/website', TRUE, 399),

    -- Announcements
    ('platform.announcements.read',        'announcements', 'Announcements', 'Infrastructure & Governance', 'announcements.main', NULL, NULL, 'SCREEN', 'read', 'View Announcements', 'Access announcements & subscribers module.', '/platform/announcements', FALSE, 400),
    ('platform.announcements.crud.create', 'announcements', 'Announcements', 'Infrastructure & Governance', 'announcements.main', NULL, NULL, 'CRUD', 'create', 'Create Announcements & Subscribers', 'Publish circulars and add subscribers.', '/platform/announcements', FALSE, 401),
    ('platform.announcements.crud.read',   'announcements', 'Announcements', 'Infrastructure & Governance', 'announcements.main', NULL, NULL, 'CRUD', 'read', 'Read Announcements', 'Read circulars, categories, and subscribers.', '/platform/announcements', FALSE, 402),
    ('platform.announcements.crud.update', 'announcements', 'Announcements', 'Infrastructure & Governance', 'announcements.main', NULL, NULL, 'CRUD', 'update', 'Update Announcements', 'Edit notices, verify subscribers, update config.', '/platform/announcements', FALSE, 403),
    ('platform.announcements.crud.delete', 'announcements', 'Announcements', 'Infrastructure & Governance', 'announcements.main', NULL, NULL, 'CRUD', 'delete', 'Delete Announcements', 'Delete circulars, categories, or subscribers.', '/platform/announcements', TRUE, 404),

    -- Alerts & Notifications
    ('platform.notifications.crud.create', 'notifications', 'Alerts & Notifications', 'Infrastructure & Governance', 'notifications.main', NULL, NULL, 'CRUD', 'create', 'Create System Alerts', 'Send alerts and notification broadcasts.', '/platform/notifications', FALSE, 411),
    ('platform.notifications.crud.read',   'notifications', 'Alerts & Notifications', 'Infrastructure & Governance', 'notifications.main', NULL, NULL, 'CRUD', 'read', 'Read Alerts & Notifications', 'View alert inbox and delivery logs.', '/platform/notifications', FALSE, 412),
    ('platform.notifications.crud.update', 'notifications', 'Alerts & Notifications', 'Infrastructure & Governance', 'notifications.main', NULL, NULL, 'CRUD', 'update', 'Update Alert Settings & Status', 'Mark read, resolve alerts, edit alert settings.', '/platform/notifications', FALSE, 413),
    ('platform.notifications.crud.delete', 'notifications', 'Alerts & Notifications', 'Infrastructure & Governance', 'notifications.main', NULL, NULL, 'CRUD', 'delete', 'Delete System Alerts', 'Remove alert records.', '/platform/notifications', TRUE, 414),

    -- Audit Logs & Security
    ('platform.audit.crud.read',     'audit', 'Audit Logs', 'Infrastructure & Governance', 'audit.main', NULL, NULL, 'CRUD', 'read', 'Read Audit Logs', 'Query immutable security and activity audit logs.', '/platform/audit-logs', FALSE, 421),
    ('platform.security.crud.read',  'security', 'Security Center', 'Infrastructure & Governance', 'security.main', NULL, NULL, 'CRUD', 'read', 'Read Security Telemetry', 'View sessions and security state.', '/platform/security', FALSE, 431),
    ('platform.security.crud.update','security', 'Security Center', 'Infrastructure & Governance', 'security.main', NULL, NULL, 'CRUD', 'update', 'Update Security Policies', 'Enforce MFA and revoke sessions.', '/platform/security', TRUE, 432)
)
INSERT INTO public.platform_permissions (
    permission_key, module_key, module_name, portal, pillar, screen_key, tab_key,
    feature_key, resource_type, action, label, description, route_pattern, is_sensitive,
    display_order, available_scopes
)
SELECT
    c.permission_key, c.module_key, c.module_name, 'ADMIN', c.pillar, c.screen_key, c.tab_key,
    c.feature_key, c.resource_type, c.action, c.label, c.description, c.route_pattern, c.is_sensitive,
    c.display_order, ARRAY['PLATFORM'::text, 'OWN'::text]
FROM catalog c
ON CONFLICT (permission_key) DO UPDATE SET
    module_key       = EXCLUDED.module_key,
    module_name      = EXCLUDED.module_name,
    pillar           = EXCLUDED.pillar,
    screen_key       = EXCLUDED.screen_key,
    tab_key          = EXCLUDED.tab_key,
    feature_key      = EXCLUDED.feature_key,
    resource_type    = EXCLUDED.resource_type,
    action           = EXCLUDED.action,
    label            = EXCLUDED.label,
    description      = EXCLUDED.description,
    route_pattern    = EXCLUDED.route_pattern,
    is_sensitive     = EXCLUDED.is_sensitive,
    display_order    = EXCLUDED.display_order,
    available_scopes = EXCLUDED.available_scopes;

-- 4. Backfill granular permissions onto existing roles seamlessly from their
--    currently assigned legacy keys so existing non-owner roles keep full parity
--    while gaining fine-grained screen/tab/CRUD entries in the matrix.
DO $$
DECLARE
    r RECORD;
BEGIN
    FOR r IN SELECT id, code, is_system_owner FROM public.platform_roles LOOP
        IF r.is_system_owner OR UPPER(r.code) = 'PLATFORM_OWNER' THEN
            INSERT INTO public.platform_role_permissions (role_id, permission_id, permission_key, effect, scope_level)
            SELECT r.id, p.id, p.permission_key, 'allow', 'PLATFORM'
            FROM public.platform_permissions p
            ON CONFLICT (role_id, permission_key) DO NOTHING;
        ELSE
            -- Grant read CRUD + tab views for any module where role already has .read / .use
            INSERT INTO public.platform_role_permissions (role_id, permission_id, permission_key, effect, scope_level)
            SELECT DISTINCT r.id, p_new.id, p_new.permission_key, 'allow', COALESCE(rp_old.scope_level, 'PLATFORM')
            FROM public.platform_role_permissions rp_old
            JOIN public.platform_permissions p_old ON p_old.permission_key = rp_old.permission_key
            JOIN public.platform_permissions p_new ON p_new.module_key = p_old.module_key
            WHERE rp_old.role_id = r.id
              AND rp_old.effect = 'allow'
              AND p_old.action IN ('read', 'view', 'use')
              AND (p_new.resource_type IN ('SCREEN', 'TAB') OR (p_new.resource_type = 'CRUD' AND p_new.action = 'read'))
            ON CONFLICT (role_id, permission_key) DO NOTHING;

            -- Grant full CRUD + features for any module where role already has .manage
            INSERT INTO public.platform_role_permissions (role_id, permission_id, permission_key, effect, scope_level)
            SELECT DISTINCT r.id, p_new.id, p_new.permission_key, 'allow', COALESCE(rp_old.scope_level, 'PLATFORM')
            FROM public.platform_role_permissions rp_old
            JOIN public.platform_permissions p_old ON p_old.permission_key = rp_old.permission_key
            JOIN public.platform_permissions p_new ON p_new.module_key = p_old.module_key
            WHERE rp_old.role_id = r.id
              AND rp_old.effect = 'allow'
              AND p_old.action = 'manage'
            ON CONFLICT (role_id, permission_key) DO NOTHING;

            -- Special parity: roles with platform.configuration.read/manage also get website/apis/lookups/payment_bridge/sms_gateway/identity/infra parity if legacy
            IF EXISTS (SELECT 1 FROM public.platform_role_permissions WHERE role_id = r.id AND permission_key = 'platform.configuration.read' AND effect = 'allow') THEN
                INSERT INTO public.platform_role_permissions (role_id, permission_id, permission_key, effect, scope_level)
                SELECT r.id, p.id, p.permission_key, 'allow', 'PLATFORM'
                FROM public.platform_permissions p
                WHERE p.module_key IN ('website', 'apis', 'lookups', 'payment_bridge', 'sms_gateway')
                  AND (p.resource_type IN ('SCREEN', 'TAB') OR (p.resource_type = 'CRUD' AND p.action = 'read'))
                ON CONFLICT (role_id, permission_key) DO NOTHING;
            END IF;
            IF EXISTS (SELECT 1 FROM public.platform_role_permissions WHERE role_id = r.id AND permission_key = 'platform.configuration.manage' AND effect = 'allow') THEN
                INSERT INTO public.platform_role_permissions (role_id, permission_id, permission_key, effect, scope_level)
                SELECT r.id, p.id, p.permission_key, 'allow', 'PLATFORM'
                FROM public.platform_permissions p
                WHERE p.module_key IN ('website', 'apis', 'lookups', 'payment_bridge', 'sms_gateway')
                ON CONFLICT (role_id, permission_key) DO NOTHING;
            END IF;
            IF EXISTS (SELECT 1 FROM public.platform_role_permissions WHERE role_id = r.id AND permission_key = 'platform.security.read' AND effect = 'allow') THEN
                INSERT INTO public.platform_role_permissions (role_id, permission_id, permission_key, effect, scope_level)
                SELECT r.id, p.id, p.permission_key, 'allow', 'PLATFORM'
                FROM public.platform_permissions p
                WHERE p.module_key IN ('identity', 'vault')
                  AND (p.resource_type IN ('SCREEN', 'TAB') OR (p.resource_type = 'CRUD' AND p.action = 'read'))
                ON CONFLICT (role_id, permission_key) DO NOTHING;
            END IF;
            IF EXISTS (SELECT 1 FROM public.platform_role_permissions WHERE role_id = r.id AND permission_key = 'platform.security.manage' AND effect = 'allow') THEN
                INSERT INTO public.platform_role_permissions (role_id, permission_id, permission_key, effect, scope_level)
                SELECT r.id, p.id, p.permission_key, 'allow', 'PLATFORM'
                FROM public.platform_permissions p
                WHERE p.module_key IN ('identity', 'vault')
                ON CONFLICT (role_id, permission_key) DO NOTHING;
            END IF;
            IF EXISTS (SELECT 1 FROM public.platform_role_permissions WHERE role_id = r.id AND permission_key = 'platform.notifications.read' AND effect = 'allow') THEN
                INSERT INTO public.platform_role_permissions (role_id, permission_id, permission_key, effect, scope_level)
                SELECT r.id, p.id, p.permission_key, 'allow', 'PLATFORM'
                FROM public.platform_permissions p
                WHERE p.module_key = 'announcements'
                  AND (p.resource_type IN ('SCREEN', 'TAB') OR (p.resource_type = 'CRUD' AND p.action = 'read'))
                ON CONFLICT (role_id, permission_key) DO NOTHING;
            END IF;
            IF EXISTS (SELECT 1 FROM public.platform_role_permissions WHERE role_id = r.id AND permission_key = 'platform.notifications.manage' AND effect = 'allow') THEN
                INSERT INTO public.platform_role_permissions (role_id, permission_id, permission_key, effect, scope_level)
                SELECT r.id, p.id, p.permission_key, 'allow', 'PLATFORM'
                FROM public.platform_permissions p
                WHERE p.module_key = 'announcements'
                ON CONFLICT (role_id, permission_key) DO NOTHING;
            END IF;
            IF EXISTS (SELECT 1 FROM public.platform_role_permissions WHERE role_id = r.id AND permission_key = 'platform.dashboard.read' AND effect = 'allow') THEN
                INSERT INTO public.platform_role_permissions (role_id, permission_id, permission_key, effect, scope_level)
                SELECT r.id, p.id, p.permission_key, 'allow', 'PLATFORM'
                FROM public.platform_permissions p
                WHERE p.module_key = 'approvals'
                  AND (p.resource_type IN ('SCREEN', 'TAB') OR (p.resource_type = 'CRUD' AND p.action = 'read'))
                ON CONFLICT (role_id, permission_key) DO NOTHING;
            END IF;
            IF UPPER(COALESCE(r.code, '')) IN ('TECHNICAL_ADMIN', 'PLATFORM_SUPER_ADMIN', 'PLATFORM_OWNER') THEN
                INSERT INTO public.platform_role_permissions (role_id, permission_id, permission_key, effect, scope_level)
                SELECT r.id, p.id, p.permission_key, 'allow', 'PLATFORM'
                FROM public.platform_permissions p
                WHERE p.module_key = 'infra'
                  AND (p.resource_type IN ('SCREEN', 'TAB') OR (p.resource_type = 'CRUD' AND p.action = 'read'))
                ON CONFLICT (role_id, permission_key) DO NOTHING;
            END IF;
            -- Ensure PLATFORM_SUPER_ADMIN has workspace + people + partners hub read/CRUD parity
            IF UPPER(r.code) = 'PLATFORM_SUPER_ADMIN' THEN
                INSERT INTO public.platform_role_permissions (role_id, permission_id, permission_key, effect, scope_level)
                SELECT r.id, p.id, p.permission_key, 'allow', 'PLATFORM'
                FROM public.platform_permissions p
                ON CONFLICT (role_id, permission_key) DO NOTHING;
            END IF;
        END IF;
    END LOOP;
END $$;

-- 5. Stored Procedure: Effective permissions builder for a platform user
--    Resolves multi-role assignment + recursive ancestor role inheritance +
--    per-user overrides (platform_user_permission_overrides, explicit deny wins).
CREATE OR REPLACE FUNCTION public.fn_platform_get_effective_permissions(
    p_user_id UUID DEFAULT NULL,
    p_email TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $$
DECLARE
    v_user RECORD;
    v_is_owner BOOLEAN := FALSE;
    v_primary_role RECORD;
    v_allowed TEXT[] := ARRAY[]::text[];
    v_denied TEXT[] := ARRAY[]::text[];
    v_scopes JSONB := '{}'::jsonb;
    v_screens TEXT[] := ARRAY[]::text[];
    v_tabs TEXT[] := ARRAY[]::text[];
    v_features TEXT[] := ARRAY[]::text[];
    v_routes TEXT[] := ARRAY[]::text[];
    v_crud JSONB := '{}'::jsonb;
BEGIN
    IF p_user_id IS NOT NULL THEN
        SELECT * INTO v_user FROM public.platform_users WHERE id = p_user_id AND deleted_at IS NULL LIMIT 1;
    END IF;
    IF v_user.id IS NULL AND NULLIF(TRIM(COALESCE(p_email, '')), '') IS NOT NULL THEN
        SELECT * INTO v_user FROM public.platform_users WHERE LOWER(TRIM(email)) = LOWER(TRIM(p_email)) AND deleted_at IS NULL LIMIT 1;
    END IF;

    IF v_user.id IS NULL THEN
        RETURN jsonb_build_object(
            'role_id', NULL,
            'role_name', 'unknown',
            'role_code', '',
            'display_name', '',
            'is_system_root', FALSE,
            'inherit_permissions', FALSE,
            'portal_access', ARRAY['ADMIN']::text[],
            'default_scope', 'PLATFORM',
            'perm_version', 1,
            'allowed_keys', '[]'::jsonb,
            'denied_keys', '[]'::jsonb,
            'scopes_by_key', '{}'::jsonb,
            'screens', '[]'::jsonb,
            'tabs', '[]'::jsonb,
            'features', '[]'::jsonb,
            'routes', '[]'::jsonb,
            'crud', '{}'::jsonb
        );
    END IF;

    SELECT r.* INTO v_primary_role
    FROM public.platform_user_roles pur
    JOIN public.platform_roles r ON r.id = pur.role_id
    WHERE pur.platform_user_id = v_user.id
      AND pur.is_active = TRUE
      AND r.is_active = TRUE
    ORDER BY r.is_system_owner DESC, r.hierarchy_level ASC, r.code ASC
    LIMIT 1;

    v_is_owner := COALESCE(v_user.is_platform_owner, FALSE) OR EXISTS (
        SELECT 1
        FROM public.platform_user_roles pur
        JOIN public.platform_roles r ON r.id = pur.role_id
        WHERE pur.platform_user_id = v_user.id
          AND pur.is_active = TRUE
          AND r.is_active = TRUE
          AND r.is_system_owner = TRUE
    );

    WITH RECURSIVE role_chain AS (
        SELECT r.id, r.parent_role_id, r.inherit_permissions, 0 AS depth, ARRAY[r.id] AS visited
        FROM public.platform_user_roles pur
        JOIN public.platform_roles r ON r.id = pur.role_id
        WHERE pur.platform_user_id = v_user.id
          AND pur.is_active = TRUE
          AND r.is_active = TRUE
        UNION ALL
        SELECT p.id, p.parent_role_id, p.inherit_permissions, rc.depth + 1, rc.visited || p.id
        FROM public.platform_roles p
        JOIN role_chain rc ON p.id = rc.parent_role_id
        WHERE COALESCE(rc.inherit_permissions, TRUE) = TRUE
          AND COALESCE(p.is_system_owner, FALSE) = FALSE
          AND p.is_active = TRUE
          AND NOT (p.id = ANY(rc.visited))
          AND rc.depth < 12
    ),
    role_entries AS (
        SELECT rp.permission_key, rp.effect, rp.scope_level, rc.depth
        FROM role_chain rc
        JOIN public.platform_role_permissions rp ON rp.role_id = rc.id
    ),
    -- Direct role rule (depth=0) overrides inherited rules; among equal depth, deny beats allow
    resolved_role AS (
        SELECT DISTINCT ON (re.permission_key)
            re.permission_key,
            re.effect,
            re.scope_level
        FROM role_entries re
        ORDER BY
            re.permission_key,
            (re.depth = 0) DESC,
            (re.effect = 'deny') DESC,
            re.depth ASC
    ),
    user_ovr AS (
        SELECT
            o.permission_key,
            o.effect,
            COALESCE(o.scope_level, 'PLATFORM') AS scope_level
        FROM public.platform_user_permission_overrides o
        WHERE o.user_id = v_user.id
          AND (o.expires_at IS NULL OR o.expires_at > NOW())
    ),
    merged AS (
        SELECT
            c.permission_key,
            c.module_key,
            c.screen_key,
            c.tab_key,
            c.resource_type,
            c.action,
            c.route_pattern,
            CASE
                WHEN v_is_owner THEN 'allow'
                WHEN uo.effect IS NOT NULL THEN uo.effect
                ELSE rr.effect
            END AS final_effect,
            COALESCE(uo.scope_level, rr.scope_level, v_primary_role.default_scope, 'PLATFORM') AS final_scope
        FROM public.platform_permissions c
        LEFT JOIN resolved_role rr ON rr.permission_key = c.permission_key
        LEFT JOIN user_ovr uo ON uo.permission_key = c.permission_key
        WHERE v_is_owner OR rr.effect IS NOT NULL OR uo.effect IS NOT NULL
    )
    SELECT
        COALESCE(ARRAY_AGG(permission_key ORDER BY permission_key) FILTER (WHERE final_effect = 'allow'), ARRAY[]::text[]),
        COALESCE(ARRAY_AGG(permission_key ORDER BY permission_key) FILTER (WHERE final_effect = 'deny'), ARRAY[]::text[]),
        COALESCE(jsonb_object_agg(permission_key, final_scope) FILTER (WHERE final_effect = 'allow'), '{}'::jsonb),
        COALESCE(ARRAY_AGG(DISTINCT COALESCE(screen_key, permission_key)) FILTER (WHERE final_effect = 'allow' AND resource_type = 'SCREEN'), ARRAY[]::text[]),
        COALESCE(ARRAY_AGG(DISTINCT permission_key) FILTER (WHERE final_effect = 'allow' AND resource_type = 'TAB'), ARRAY[]::text[]),
        COALESCE(ARRAY_AGG(DISTINCT permission_key) FILTER (WHERE final_effect = 'allow' AND resource_type = 'FEATURE'), ARRAY[]::text[]),
        COALESCE(ARRAY_AGG(DISTINCT route_pattern) FILTER (WHERE final_effect = 'allow' AND resource_type IN ('SCREEN', 'TAB') AND route_pattern IS NOT NULL), ARRAY[]::text[])
    INTO v_allowed, v_denied, v_scopes, v_screens, v_tabs, v_features, v_routes
    FROM merged;

    SELECT COALESCE(jsonb_object_agg(grp_key, actions_arr), '{}'::jsonb)
    INTO v_crud
    FROM (
        SELECT
            c.module_key || '.' || COALESCE(c.screen_key, 'main') AS grp_key,
            jsonb_agg(c.action ORDER BY c.action) AS actions_arr
        FROM public.platform_permissions c
        WHERE c.resource_type = 'CRUD'
          AND c.permission_key = ANY(v_allowed)
        GROUP BY 1
    ) t;

    RETURN jsonb_build_object(
        'role_id', v_primary_role.id,
        'role_name', COALESCE(v_primary_role.name, CASE WHEN v_is_owner THEN 'platform_owner' ELSE 'platform_staff' END),
        'role_code', COALESCE(v_primary_role.code, CASE WHEN v_is_owner THEN 'PLATFORM_OWNER' ELSE 'PLATFORM_STAFF' END),
        'display_name', COALESCE(v_primary_role.display_name, CASE WHEN v_is_owner THEN 'Platform Owner' ELSE 'Platform Staff' END),
        'is_system_root', v_is_owner,
        'inherit_permissions', COALESCE(v_primary_role.inherit_permissions, TRUE),
        'portal_access', ARRAY[COALESCE(v_primary_role.portal_access, 'ADMIN')]::text[],
        'default_scope', COALESCE(v_primary_role.default_scope, 'PLATFORM'),
        'perm_version', COALESCE(v_primary_role.perm_version, 1),
        'allowed_keys', to_jsonb(v_allowed),
        'denied_keys', to_jsonb(v_denied),
        'scopes_by_key', v_scopes,
        'screens', to_jsonb(v_screens),
        'tabs', to_jsonb(v_tabs),
        'features', to_jsonb(v_features),
        'routes', to_jsonb(v_routes),
        'crud', v_crud
    );
END;
$$;

-- 6. Update fn_platform_resolve_identity to include full inheritance,
--    per-user overrides, denied_permissions, and effective RBAC breakdown.
CREATE OR REPLACE FUNCTION public.fn_platform_resolve_identity(p_user_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $$
DECLARE
    v_user RECORD;
    v_roles JSONB := '[]'::jsonb;
    v_scopes UUID[] := ARRAY[]::uuid[];
    v_is_owner BOOLEAN := FALSE;
    v_eff JSONB;
BEGIN
    SELECT * INTO v_user
    FROM public.platform_users
    WHERE id = p_user_id AND deleted_at IS NULL
    LIMIT 1;

    IF NOT FOUND THEN
        RETURN jsonb_build_object('is_platform_user', FALSE);
    END IF;

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', r.id,
        'code', r.code,
        'name', r.name,
        'display_name', r.display_name,
        'hierarchy_level', r.hierarchy_level,
        'is_system_owner', r.is_system_owner
    ) ORDER BY r.hierarchy_level, r.code), '[]'::jsonb)
    INTO v_roles
    FROM public.platform_user_roles pur
    JOIN public.platform_roles r ON r.id = pur.role_id
    WHERE pur.platform_user_id = p_user_id
      AND pur.is_active = TRUE
      AND r.is_active = TRUE;

    v_eff := public.fn_platform_get_effective_permissions(p_user_id, v_user.email);
    v_is_owner := COALESCE((v_eff->>'is_system_root')::BOOLEAN, FALSE);

    SELECT COALESCE(ARRAY_AGG(institute_id), ARRAY[]::uuid[])
    INTO v_scopes
    FROM public.platform_user_institute_scopes
    WHERE platform_user_id = p_user_id;

    RETURN jsonb_build_object(
        'is_platform_user', TRUE,
        'id', v_user.id,
        'email', v_user.email,
        'full_name', v_user.full_name,
        'phone', v_user.phone,
        'avatar_url', v_user.avatar_url,
        'department', v_user.department,
        'designation', v_user.designation,
        'bio', v_user.bio,
        'timezone', COALESCE(v_user.timezone, 'Asia/Kolkata'),
        'language', COALESCE(v_user.language, 'English (US)'),
        'preferred_theme', COALESCE(v_user.preferred_theme, 'Light'),
        'preferred_primary_color', COALESCE(v_user.preferred_primary_color, '#10B981'),
        'preferred_zoom_scale', COALESCE(v_user.preferred_zoom_scale, 1.00),
        'preferred_hide_horizontal_scrollbar', COALESCE(v_user.preferred_hide_horizontal_scrollbar, TRUE),
        'email_notifications', COALESCE(v_user.email_notifications, TRUE),
        'sms_alerts', COALESCE(v_user.sms_alerts, FALSE),
        'push_notifications', COALESCE(v_user.push_notifications, TRUE),
        'weekly_reports', COALESCE(v_user.weekly_reports, TRUE),
        'system_alert_sounds', COALESCE(v_user.system_alert_sounds, TRUE),
        'notification_topics', COALESCE(v_user.notification_topics, '{}'::jsonb),
        'status', v_user.status,
        'is_platform_owner', v_is_owner,
        'mfa_enabled', v_user.mfa_enabled,
        'mfa_enforced', v_user.mfa_enforced,
        'all_institutes_scope', v_user.all_institutes_scope,
        'scoped_institute_ids', to_jsonb(v_scopes),
        'roles', v_roles,
        'permissions', COALESCE(v_eff->'allowed_keys', '[]'::jsonb),
        'denied_permissions', COALESCE(v_eff->'denied_keys', '[]'::jsonb),
        'screens', COALESCE(v_eff->'screens', '[]'::jsonb),
        'tabs', COALESCE(v_eff->'tabs', '[]'::jsonb),
        'features', COALESCE(v_eff->'features', '[]'::jsonb),
        'routes', COALESCE(v_eff->'routes', '[]'::jsonb),
        'crud', COALESCE(v_eff->'crud', '{}'::jsonb),
        'scopes_by_key', COALESCE(v_eff->'scopes_by_key', '{}'::jsonb),
        'effective_rbac', v_eff,
        'last_login_at', v_user.last_login_at
    );
END;
$$;

-- 7. Stored Procedure: Resolve unified permissions for Master/Platform callers
--    (used by /api/auth/login, /api/auth/me, get_current_user, load_user_permissions)
CREATE OR REPLACE FUNCTION public.fn_platform_resolve_user_permissions(
    p_user_id UUID DEFAULT NULL,
    p_email TEXT DEFAULT NULL,
    p_master_role_id UUID DEFAULT NULL,
    p_is_owner BOOLEAN DEFAULT FALSE
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $$
DECLARE
    v_plat_uid UUID := NULL;
    v_eff JSONB := NULL;
    v_perms TEXT[] := ARRAY[]::text[];
    v_master_perms TEXT[] := ARRAY[]::text[];
BEGIN
    IF p_user_id IS NOT NULL THEN
        SELECT id INTO v_plat_uid FROM public.platform_users WHERE id = p_user_id AND deleted_at IS NULL LIMIT 1;
    END IF;
    IF v_plat_uid IS NULL AND NULLIF(TRIM(COALESCE(p_email, '')), '') IS NOT NULL THEN
        SELECT id INTO v_plat_uid FROM public.platform_users WHERE LOWER(TRIM(email)) = LOWER(TRIM(p_email)) AND deleted_at IS NULL LIMIT 1;
    END IF;

    IF v_plat_uid IS NOT NULL THEN
        v_eff := public.fn_platform_get_effective_permissions(v_plat_uid, p_email);
        SELECT COALESCE(ARRAY_AGG(x), ARRAY[]::text[])
        INTO v_perms
        FROM jsonb_array_elements_text(COALESCE(v_eff->'allowed_keys', '[]'::jsonb)) AS x;
    END IF;

    IF p_is_owner OR COALESCE((v_eff->>'is_system_root')::BOOLEAN, FALSE) THEN
        SELECT COALESCE(ARRAY_AGG(DISTINCT k), ARRAY[]::text[])
        INTO v_master_perms
        FROM (
            SELECT '*'::text AS k
            UNION ALL
            SELECT key FROM public.master_permissions
            UNION ALL
            SELECT permission_key FROM public.platform_permissions
        ) u;
        RETURN jsonb_build_object(
            'is_owner', TRUE,
            'platform_user_id', v_plat_uid,
            'permissions', to_jsonb(v_master_perms),
            'effective_rbac', COALESCE(v_eff, public.fn_platform_get_effective_permissions(v_plat_uid, p_email))
        );
    END IF;

    -- Include any explicit master_user_permission_overrides or master_role_permissions ONLY
    -- as supplemental keys if not denied by platform_user_permission_overrides
    IF p_master_role_id IS NOT NULL AND v_plat_uid IS NULL THEN
        SELECT COALESCE(ARRAY_AGG(permission_key), ARRAY[]::text[])
        INTO v_master_perms
        FROM public.master_role_permissions
        WHERE role_id = p_master_role_id;
    END IF;

    RETURN jsonb_build_object(
        'is_owner', FALSE,
        'platform_user_id', v_plat_uid,
        'permissions', to_jsonb(COALESCE(
            (SELECT ARRAY_AGG(DISTINCT x) FROM unnest(v_perms || v_master_perms) AS x),
            ARRAY[]::text[]
        )),
        'effective_rbac', v_eff
    );
END;
$$;

-- 8. Fix fn_platform_rbac_save_role_draft: keep ALL draft edits in
--    platform_role_permission_drafts WITHOUT deleting live platform_role_permissions.
CREATE OR REPLACE FUNCTION public.fn_platform_rbac_save_role_draft(
    p_role_id uuid,
    p_entries jsonb,
    p_actor_id uuid DEFAULT NULL::uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $$
DECLARE
    v_role RECORD;
    v_entry JSONB;
    v_key TEXT;
    v_effect TEXT;
    v_scope TEXT;
    v_pub RECORD;
    v_saved INT := 0;
BEGIN
    SELECT * INTO v_role FROM public.platform_roles WHERE id = p_role_id;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Role not found');
    END IF;
    IF v_role.is_system_owner THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'PLATFORM_OWNER retains unconditional wildcard access');
    END IF;

    DELETE FROM public.platform_role_permission_drafts WHERE role_id = p_role_id;

    FOR v_entry IN SELECT * FROM jsonb_array_elements(COALESCE(p_entries, '[]'::jsonb)) LOOP
        v_key := v_entry->>'permission_key';
        v_effect := LOWER(COALESCE(v_entry->>'effect', 'inherit'));
        v_scope := UPPER(COALESCE(v_entry->>'scope_level', 'PLATFORM'));
        IF v_scope NOT IN ('PLATFORM', 'OWN') THEN
            v_scope := 'PLATFORM';
        END IF;

        IF EXISTS (SELECT 1 FROM public.platform_permissions WHERE permission_key = v_key) THEN
            SELECT effect, scope_level INTO v_pub
            FROM public.platform_role_permissions
            WHERE role_id = p_role_id AND permission_key = v_key
            LIMIT 1;

            IF v_effect IN ('allow', 'deny') THEN
                IF v_pub.effect IS DISTINCT FROM v_effect OR v_pub.scope_level IS DISTINCT FROM v_scope THEN
                    INSERT INTO public.platform_role_permission_drafts (role_id, permission_key, effect, scope_level, updated_by, updated_at)
                    VALUES (p_role_id, v_key, v_effect, v_scope, p_actor_id, NOW())
                    ON CONFLICT (role_id, permission_key) DO UPDATE SET
                        effect = EXCLUDED.effect,
                        scope_level = EXCLUDED.scope_level,
                        updated_by = EXCLUDED.updated_by,
                        updated_at = NOW();
                    v_saved := v_saved + 1;
                END IF;
            ELSIF v_effect = 'inherit' AND v_pub.effect IS NOT NULL THEN
                -- Store explicit 'inherit' removal marker as a draft diff until Publish Live
                INSERT INTO public.platform_role_permission_drafts (role_id, permission_key, effect, scope_level, updated_by, updated_at)
                VALUES (p_role_id, v_key, 'inherit', v_scope, p_actor_id, NOW())
                ON CONFLICT (role_id, permission_key) DO UPDATE SET
                    effect = 'inherit',
                    scope_level = EXCLUDED.scope_level,
                    updated_by = EXCLUDED.updated_by,
                    updated_at = NOW();
                v_saved := v_saved + 1;
            END IF;
        END IF;
    END LOOP;

    RETURN jsonb_build_object('success', TRUE, 'saved_count', v_saved);
END;
$$;

-- 9. Fix fn_platform_rbac_publish_role: apply draft deltas cleanly (allow/deny/inherit)
CREATE OR REPLACE FUNCTION public.fn_platform_rbac_publish_role(
    p_role_id uuid,
    p_actor_id uuid DEFAULT NULL::uuid,
    p_note text DEFAULT NULL::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $$
DECLARE
    v_role RECORD;
    v_ver INT;
    v_snap JSONB;
    v_changes INT := 0;
BEGIN
    SELECT * INTO v_role FROM public.platform_roles WHERE id = p_role_id;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Role not found');
    END IF;

    SELECT COUNT(*) INTO v_changes FROM public.platform_role_permission_drafts WHERE role_id = p_role_id;

    IF v_changes > 0 THEN
        -- Remove published entries reverted to 'inherit' in draft
        DELETE FROM public.platform_role_permissions rp
        USING public.platform_role_permission_drafts d
        WHERE rp.role_id = p_role_id
          AND d.role_id = p_role_id
          AND d.permission_key = rp.permission_key
          AND d.effect = 'inherit';

        -- Upsert drafted 'allow' and 'deny' entries into live platform_role_permissions
        INSERT INTO public.platform_role_permissions (role_id, permission_id, permission_key, effect, scope_level, granted_by, updated_at)
        SELECT d.role_id, p.id, d.permission_key, d.effect, d.scope_level, p_actor_id, NOW()
        FROM public.platform_role_permission_drafts d
        JOIN public.platform_permissions p ON p.permission_key = d.permission_key
        WHERE d.role_id = p_role_id AND d.effect IN ('allow', 'deny')
        ON CONFLICT (role_id, permission_key) DO UPDATE SET
            effect = EXCLUDED.effect,
            scope_level = EXCLUDED.scope_level,
            granted_by = EXCLUDED.granted_by,
            updated_at = NOW();

        DELETE FROM public.platform_role_permission_drafts WHERE role_id = p_role_id;
    END IF;

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'permission_key', permission_key,
        'effect', effect,
        'scope_level', scope_level
    ) ORDER BY permission_key), '[]'::jsonb)
    INTO v_snap
    FROM public.platform_role_permissions
    WHERE role_id = p_role_id;

    v_ver := COALESCE(v_role.perm_version, 1) + 1;
    UPDATE public.platform_roles
    SET perm_version = v_ver,
        updated_at = NOW(),
        updated_by = p_actor_id
    WHERE id = p_role_id;

    INSERT INTO public.platform_role_versions (role_id, version_num, note, snapshot, published_by)
    VALUES (p_role_id, v_ver, COALESCE(NULLIF(TRIM(p_note), ''), 'Matrix publish v' || v_ver), v_snap, p_actor_id);

    INSERT INTO public.platform_role_change_history (role_id, role_code, actor_id, action, reason, new_state)
    VALUES (
        p_role_id, v_role.code, p_actor_id, 'publish_permissions',
        COALESCE(NULLIF(TRIM(p_note), ''), 'Published v' || v_ver),
        jsonb_build_object('version_num', v_ver, 'rules_count', jsonb_array_length(v_snap), 'changes_applied', v_changes)
    );

    RETURN jsonb_build_object('success', TRUE, 'version_num', v_ver, 'rules_count', jsonb_array_length(v_snap));
END;
$$;

-- 10. Fix fn_platform_rbac_simulate_role: include ancestor inheritance + CRUD
CREATE OR REPLACE FUNCTION public.fn_platform_rbac_simulate_role(
    p_role_id uuid,
    p_use_draft boolean DEFAULT true
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $$
DECLARE
    v_role RECORD;
    v_screens JSONB := '[]'::jsonb;
    v_tabs JSONB := '[]'::jsonb;
    v_features JSONB := '[]'::jsonb;
    v_routes JSONB := '[]'::jsonb;
    v_denied JSONB := '[]'::jsonb;
    v_crud JSONB := '{}'::jsonb;
BEGIN
    SELECT * INTO v_role FROM public.platform_roles WHERE id = p_role_id;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('screens', '[]'::jsonb, 'tabs', '[]'::jsonb, 'features', '[]'::jsonb, 'routes', '[]'::jsonb, 'denied_keys', '[]'::jsonb, 'crud', '{}'::jsonb);
    END IF;

    IF v_role.is_system_owner OR UPPER(v_role.code) = 'PLATFORM_OWNER' THEN
        SELECT
            COALESCE(jsonb_agg(DISTINCT COALESCE(screen_key, permission_key)) FILTER (WHERE resource_type = 'SCREEN'), '[]'::jsonb),
            COALESCE(jsonb_agg(DISTINCT permission_key) FILTER (WHERE resource_type = 'TAB'), '[]'::jsonb),
            COALESCE(jsonb_agg(DISTINCT permission_key) FILTER (WHERE resource_type = 'FEATURE'), '[]'::jsonb),
            COALESCE(jsonb_agg(DISTINCT route_pattern) FILTER (WHERE resource_type IN ('SCREEN', 'TAB') AND route_pattern IS NOT NULL), '[]'::jsonb)
        INTO v_screens, v_tabs, v_features, v_routes
        FROM public.platform_permissions;

        SELECT COALESCE(jsonb_object_agg(grp_key, actions_arr), '{}'::jsonb)
        INTO v_crud
        FROM (
            SELECT module_key || '.' || COALESCE(screen_key, 'main') AS grp_key,
                   jsonb_agg(action ORDER BY action) AS actions_arr
            FROM public.platform_permissions
            WHERE resource_type = 'CRUD'
            GROUP BY 1
        ) t;
    ELSE
        WITH RECURSIVE role_chain AS (
            SELECT r.id, r.parent_role_id, r.inherit_permissions, 0 AS depth, ARRAY[r.id] AS visited
            FROM public.platform_roles r
            WHERE r.id = p_role_id
            UNION ALL
            SELECT p.id, p.parent_role_id, p.inherit_permissions, rc.depth + 1, rc.visited || p.id
            FROM public.platform_roles p
            JOIN role_chain rc ON p.id = rc.parent_role_id
            WHERE COALESCE(rc.inherit_permissions, TRUE) = TRUE
              AND COALESCE(p.is_system_owner, FALSE) = FALSE
              AND p.is_active = TRUE
              AND NOT (p.id = ANY(rc.visited))
              AND rc.depth < 12
        ),
        chain_entries AS (
            SELECT
                c.permission_key,
                CASE
                    WHEN rc.depth = 0 AND p_use_draft AND d.effect IS NOT NULL THEN d.effect
                    ELSE rp.effect
                END AS eff,
                rc.depth
            FROM role_chain rc
            CROSS JOIN public.platform_permissions c
            LEFT JOIN public.platform_role_permissions rp ON rp.role_id = rc.id AND rp.permission_key = c.permission_key
            LEFT JOIN public.platform_role_permission_drafts d ON d.role_id = rc.id AND d.permission_key = c.permission_key
            WHERE (rc.depth = 0 AND ((p_use_draft AND d.effect IS NOT NULL) OR rp.effect IS NOT NULL))
               OR (rc.depth > 0 AND rp.effect IS NOT NULL)
        ),
        resolved AS (
            SELECT DISTINCT ON (ce.permission_key)
                ce.permission_key,
                ce.eff AS final_effect
            FROM chain_entries ce
            WHERE ce.eff IN ('allow', 'deny')
            ORDER BY ce.permission_key, (ce.depth = 0) DESC, (ce.eff = 'deny') DESC, ce.depth ASC
        ),
        eff AS (
            SELECT c.*, r.final_effect
            FROM public.platform_permissions c
            LEFT JOIN resolved r ON r.permission_key = c.permission_key
        )
        SELECT
            COALESCE(jsonb_agg(DISTINCT COALESCE(screen_key, permission_key)) FILTER (WHERE final_effect = 'allow' AND resource_type = 'SCREEN'), '[]'::jsonb),
            COALESCE(jsonb_agg(DISTINCT permission_key) FILTER (WHERE final_effect = 'allow' AND resource_type = 'TAB'), '[]'::jsonb),
            COALESCE(jsonb_agg(DISTINCT permission_key) FILTER (WHERE final_effect = 'allow' AND resource_type = 'FEATURE'), '[]'::jsonb),
            COALESCE(jsonb_agg(DISTINCT route_pattern) FILTER (WHERE final_effect = 'allow' AND resource_type IN ('SCREEN', 'TAB') AND route_pattern IS NOT NULL), '[]'::jsonb),
            COALESCE(jsonb_agg(DISTINCT permission_key) FILTER (WHERE final_effect = 'deny'), '[]'::jsonb)
        INTO v_screens, v_tabs, v_features, v_routes, v_denied
        FROM eff;

        WITH RECURSIVE role_chain AS (
            SELECT r.id, r.parent_role_id, r.inherit_permissions, 0 AS depth, ARRAY[r.id] AS visited
            FROM public.platform_roles r WHERE r.id = p_role_id
            UNION ALL
            SELECT p.id, p.parent_role_id, p.inherit_permissions, rc.depth + 1, rc.visited || p.id
            FROM public.platform_roles p JOIN role_chain rc ON p.id = rc.parent_role_id
            WHERE COALESCE(rc.inherit_permissions, TRUE) = TRUE AND COALESCE(p.is_system_owner, FALSE) = FALSE AND p.is_active = TRUE AND NOT (p.id = ANY(rc.visited)) AND rc.depth < 12
        ),
        chain_entries AS (
            SELECT c.permission_key,
                   CASE WHEN rc.depth = 0 AND p_use_draft AND d.effect IS NOT NULL THEN d.effect ELSE rp.effect END AS eff,
                   rc.depth
            FROM role_chain rc
            CROSS JOIN public.platform_permissions c
            LEFT JOIN public.platform_role_permissions rp ON rp.role_id = rc.id AND rp.permission_key = c.permission_key
            LEFT JOIN public.platform_role_permission_drafts d ON d.role_id = rc.id AND d.permission_key = c.permission_key
            WHERE (rc.depth = 0 AND ((p_use_draft AND d.effect IS NOT NULL) OR rp.effect IS NOT NULL)) OR (rc.depth > 0 AND rp.effect IS NOT NULL)
        ),
        resolved AS (
            SELECT DISTINCT ON (ce.permission_key) ce.permission_key, ce.eff AS final_effect
            FROM chain_entries ce WHERE ce.eff IN ('allow', 'deny')
            ORDER BY ce.permission_key, (ce.depth = 0) DESC, (ce.eff = 'deny') DESC, ce.depth ASC
        )
        SELECT COALESCE(jsonb_object_agg(grp_key, actions_arr), '{}'::jsonb)
        INTO v_crud
        FROM (
            SELECT c.module_key || '.' || COALESCE(c.screen_key, 'main') AS grp_key,
                   jsonb_agg(c.action ORDER BY c.action) AS actions_arr
            FROM public.platform_permissions c
            JOIN resolved r ON r.permission_key = c.permission_key AND r.final_effect = 'allow'
            WHERE c.resource_type = 'CRUD'
            GROUP BY 1
        ) t;
    END IF;

    RETURN jsonb_build_object(
        'screens', v_screens,
        'tabs', v_tabs,
        'features', v_features,
        'routes', v_routes,
        'denied_keys', v_denied,
        'crud', v_crud
    );
END;
$$;

-- 11. Fix fn_platform_compat_roles_list: accurate is_system_root,
--     has_pending_publish, draft_permissions, effective_permissions_count, updated_at
CREATE OR REPLACE FUNCTION public.fn_platform_compat_roles_list(
    p_q text DEFAULT NULL::text,
    p_role_type text DEFAULT NULL::text,
    p_status text DEFAULT NULL::text,
    p_level integer DEFAULT NULL::integer
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $$
DECLARE
    v_items JSONB;
BEGIN
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', r.id,
        'name', r.name,
        'code', r.code,
        'display_name', r.display_name,
        'description', COALESCE(r.description, ''),
        'role_type', COALESCE(r.role_type, CASE WHEN r.is_system_role THEN 'SYSTEM' ELSE 'CUSTOM' END),
        'portal_access', COALESCE(r.portal_access, 'ADMIN'),
        'default_scope', COALESCE(r.default_scope, 'PLATFORM'),
        'inherit_permissions', COALESCE(r.inherit_permissions, TRUE),
        'level', r.hierarchy_level,
        'is_system', r.is_system_role,
        'is_system_root', COALESCE(r.is_system_owner, FALSE),
        'is_custom', (NOT COALESCE(r.is_system_owner, FALSE) AND NOT COALESCE(r.is_system_role, FALSE)),
        'status', CASE WHEN r.is_active THEN 'Active' ELSE 'Inactive' END,
        'user_count', (
            SELECT COUNT(*)::int
            FROM public.platform_user_roles pur
            JOIN public.platform_users pu ON pu.id = pur.platform_user_id AND pu.deleted_at IS NULL
            WHERE pur.role_id = r.id AND pur.is_active = TRUE
        ),
        'child_roles_count', (SELECT COUNT(*)::int FROM public.platform_roles rc WHERE rc.parent_role_id = r.id AND rc.is_active),
        'direct_permissions_count', (
            CASE WHEN COALESCE(r.is_system_owner, FALSE) THEN (SELECT COUNT(*)::int FROM public.platform_permissions)
            ELSE (SELECT COUNT(*)::int FROM public.platform_role_permissions prp WHERE prp.role_id = r.id AND prp.effect = 'allow')
            END
        ),
        'permissions_count', (
            CASE WHEN COALESCE(r.is_system_owner, FALSE) THEN (SELECT COUNT(*)::int FROM public.platform_permissions)
            ELSE (SELECT COUNT(*)::int FROM public.platform_role_permissions prp WHERE prp.role_id = r.id AND prp.effect = 'allow')
            END
        ),
        'effective_permissions_count', (
            CASE WHEN COALESCE(r.is_system_owner, FALSE) THEN (SELECT COUNT(*)::int FROM public.platform_permissions)
            ELSE (
                WITH RECURSIVE anc AS (
                    SELECT r2.id, r2.parent_role_id, r2.inherit_permissions, 0 AS depth, ARRAY[r2.id] AS visited
                    FROM public.platform_roles r2 WHERE r2.id = r.id
                    UNION ALL
                    SELECT p2.id, p2.parent_role_id, p2.inherit_permissions, a.depth + 1, a.visited || p2.id
                    FROM public.platform_roles p2 JOIN anc a ON p2.id = a.parent_role_id
                    WHERE COALESCE(a.inherit_permissions, TRUE) = TRUE AND COALESCE(p2.is_system_owner, FALSE) = FALSE AND p2.is_active = TRUE AND NOT (p2.id = ANY(a.visited)) AND a.depth < 12
                ),
                eff AS (
                    SELECT DISTINCT ON (rp2.permission_key) rp2.permission_key, rp2.effect
                    FROM anc a JOIN public.platform_role_permissions rp2 ON rp2.role_id = a.id
                    ORDER BY rp2.permission_key, (a.depth = 0) DESC, (rp2.effect = 'deny') DESC, a.depth ASC
                )
                SELECT COUNT(*)::int FROM eff WHERE effect = 'allow'
            )
            END
        ),
        'has_pending_publish', EXISTS(SELECT 1 FROM public.platform_role_permission_drafts d WHERE d.role_id = r.id),
        'parent_role_id', r.parent_role_id,
        'parent_role_name', p.name,
        'parent_role_display_name', p.display_name,
        'permissions', COALESCE((
            SELECT jsonb_agg(prp.permission_key ORDER BY prp.permission_key)
            FROM public.platform_role_permissions prp
            WHERE prp.role_id = r.id AND prp.effect = 'allow'
        ), '[]'::jsonb),
        'draft_permissions', COALESCE((
            SELECT jsonb_agg(c.permission_key ORDER BY c.permission_key)
            FROM public.platform_permissions c
            LEFT JOIN public.platform_role_permissions prp ON prp.role_id = r.id AND prp.permission_key = c.permission_key
            LEFT JOIN public.platform_role_permission_drafts d ON d.role_id = r.id AND d.permission_key = c.permission_key
            WHERE COALESCE(d.effect, prp.effect) = 'allow'
        ), '[]'::jsonb),
        'created_at', r.created_at,
        'updated_at', r.updated_at
    ) ORDER BY r.hierarchy_level ASC, r.display_name ASC), '[]'::jsonb)
    INTO v_items
    FROM public.platform_roles r
    LEFT JOIN public.platform_roles p ON p.id = r.parent_role_id
    WHERE (NULLIF(TRIM(p_q), '') IS NULL OR r.display_name ILIKE '%' || p_q || '%' OR r.name ILIKE '%' || p_q || '%' OR r.code ILIKE '%' || p_q || '%')
      AND (NULLIF(TRIM(p_role_type), '') IS NULL OR UPPER(p_role_type) = 'ALL' OR UPPER(COALESCE(r.role_type, CASE WHEN r.is_system_role THEN 'SYSTEM' ELSE 'CUSTOM' END)) = UPPER(p_role_type))
      AND (NULLIF(TRIM(p_status), '') IS NULL OR p_status = 'All Status' OR (LOWER(p_status) = 'active' AND r.is_active) OR (LOWER(p_status) = 'inactive' AND NOT r.is_active))
      AND (p_level IS NULL OR p_level <= 0 OR r.hierarchy_level = p_level);

    RETURN v_items;
END;
$$;

-- 11b. Update fn_platform_rbac_get_role_matrix to stop ancestor inheritance at system owner
CREATE OR REPLACE FUNCTION public.fn_platform_rbac_get_role_matrix(p_role_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $$
DECLARE
    v_role RECORD;
    v_items JSONB := '[]'::jsonb;
    v_pending_count INT := 0;
BEGIN
    SELECT * INTO v_role FROM public.platform_roles WHERE id = p_role_id LIMIT 1;
    IF v_role.id IS NULL THEN
        RETURN jsonb_build_object('error', 'Role not found');
    END IF;

    WITH RECURSIVE ancestors AS (
        SELECT r.id, r.name, r.display_name, r.parent_role_id, r.inherit_permissions, 0 AS depth, ARRAY[r.id] AS visited
        FROM public.platform_roles r
        WHERE r.id = v_role.id
        UNION ALL
        SELECT p.id, p.name, p.display_name, p.parent_role_id, p.inherit_permissions, a.depth + 1, a.visited || p.id
        FROM public.platform_roles p
        JOIN ancestors a ON p.id = a.parent_role_id
        WHERE COALESCE(a.inherit_permissions, TRUE) = TRUE
          AND COALESCE(p.is_system_owner, FALSE) = FALSE
          AND p.is_active = TRUE
          AND NOT (p.id = ANY(a.visited))
          AND a.depth < 12
    ),
    inh AS (
        SELECT DISTINCT ON (rp.permission_key)
            rp.permission_key,
            rp.effect AS inherited_effect,
            rp.scope_level AS inherited_scope,
            COALESCE(a.display_name, a.name) AS inherited_from
        FROM ancestors a
        JOIN public.platform_role_permissions rp ON rp.role_id = a.id
        WHERE a.depth > 0
        ORDER BY rp.permission_key, (rp.effect = 'deny') DESC, a.depth ASC
    ),
    pub AS (
        SELECT permission_key, effect, scope_level
        FROM public.platform_role_permissions
        WHERE role_id = v_role.id
    ),
    drf AS (
        SELECT permission_key, effect, scope_level
        FROM public.platform_role_permission_drafts
        WHERE role_id = v_role.id
    ),
    joined AS (
        SELECT
            c.*,
            pub.effect AS published_effect,
            pub.scope_level AS published_scope,
            drf.effect AS draft_effect,
            drf.scope_level AS draft_scope,
            inh.inherited_effect,
            inh.inherited_scope,
            inh.inherited_from,
            CASE
                WHEN COALESCE(v_role.is_system_owner, FALSE) OR UPPER(v_role.code) = 'PLATFORM_OWNER' THEN 'allow'
                ELSE COALESCE(drf.effect, pub.effect, inh.inherited_effect, 'not_set')
            END AS effective_draft_effect,
            COALESCE(drf.scope_level, pub.scope_level, inh.inherited_scope, v_role.default_scope, 'PLATFORM') AS effective_draft_scope,
            (drf.permission_key IS NOT NULL AND (
                COALESCE(pub.effect, 'inherit') IS DISTINCT FROM COALESCE(drf.effect, 'inherit')
                OR COALESCE(pub.scope_level, '') IS DISTINCT FROM COALESCE(drf.scope_level, '')
            )) AS has_draft_change
        FROM public.platform_permissions c
        LEFT JOIN pub ON pub.permission_key = c.permission_key
        LEFT JOIN drf ON drf.permission_key = c.permission_key
        LEFT JOIN inh ON inh.permission_key = c.permission_key
    )
    SELECT
        COALESCE(jsonb_agg(jsonb_build_object(
            'permission_key', permission_key,
            'module_id', module_key,
            'module_name', module_name,
            'portal', portal,
            'pillar', pillar,
            'screen_key', COALESCE(screen_key, module_key || '.main'),
            'tab_key', tab_key,
            'feature_key', COALESCE(feature_key, permission_key),
            'resource_type', COALESCE(resource_type, 'FEATURE'),
            'action', action,
            'label', label,
            'route_pattern', COALESCE(route_pattern, '/platform/' || module_key),
            'parent_key', parent_key,
            'is_sensitive', is_sensitive,
            'available_scopes', to_jsonb(available_scopes),
            'published_effect', COALESCE(published_effect, 'inherit'),
            'published_scope', published_scope,
            'draft_effect', COALESCE(draft_effect, published_effect, 'inherit'),
            'draft_scope', COALESCE(draft_scope, published_scope),
            'inherited_effect', inherited_effect,
            'inherited_scope', inherited_scope,
            'inherited_from', inherited_from,
            'effective_effect', effective_draft_effect,
            'effective_scope', effective_draft_scope,
            'has_draft_change', has_draft_change
        ) ORDER BY display_order, permission_key), '[]'::jsonb),
        COUNT(*) FILTER (WHERE has_draft_change)
    INTO v_items, v_pending_count
    FROM joined;

    RETURN jsonb_build_object(
        'role', jsonb_build_object(
            'id', v_role.id,
            'name', v_role.name,
            'display_name', COALESCE(v_role.display_name, v_role.name),
            'code', v_role.code,
            'description', COALESCE(v_role.description, ''),
            'status', CASE WHEN v_role.is_active THEN 'Active' ELSE 'Inactive' END,
            'role_type', v_role.role_type,
            'is_custom', (NOT COALESCE(v_role.is_system_owner, FALSE) AND NOT COALESCE(v_role.is_system_role, FALSE)),
            'is_system_root', COALESCE(v_role.is_system_owner, FALSE),
            'level', v_role.hierarchy_level,
            'parent_role_id', v_role.parent_role_id,
            'inherit_permissions', COALESCE(v_role.inherit_permissions, TRUE),
            'portal_access', jsonb_build_array(COALESCE(v_role.portal_access, 'ADMIN')),
            'default_scope', COALESCE(v_role.default_scope, 'PLATFORM'),
            'institute_id', NULL,
            'perm_version', COALESCE(v_role.perm_version, 1)
        ),
        'pending_changes_count', v_pending_count,
        'matrix', v_items
    );
END;
$$;

-- 12. Fix fn_platform_upsert_user: match roles by code OR name so custom roles
--     assigned from AdminUsersScreen attach reliably.
CREATE OR REPLACE FUNCTION public.fn_platform_upsert_user(
    p_user_id uuid,
    p_email text,
    p_full_name text,
    p_phone text,
    p_department text,
    p_designation text,
    p_status text,
    p_mfa_enforced boolean,
    p_all_institutes_scope boolean,
    p_role_codes text[],
    p_institute_ids uuid[],
    p_actor_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $$
DECLARE
    v_actor_is_owner BOOLEAN := FALSE;
    v_is_owner_target BOOLEAN := FALSE;
    v_rc TEXT;
    v_rid UUID;
    v_sid UUID;
    v_matched_codes TEXT[] := ARRAY[]::text[];
    v_resolved_code TEXT;
BEGIN
    SELECT EXISTS (
        SELECT 1 FROM public.platform_user_roles pur
        JOIN public.platform_roles r ON r.id = pur.role_id
        WHERE pur.platform_user_id = p_actor_id AND pur.is_active = TRUE AND r.is_system_owner = TRUE
    ) INTO v_actor_is_owner;

    v_is_owner_target := EXISTS (
        SELECT 1 FROM unnest(COALESCE(p_role_codes, ARRAY[]::text[])) rc
        JOIN public.platform_roles r ON (UPPER(r.code) = UPPER(TRIM(rc)) OR LOWER(r.name) = LOWER(TRIM(rc)))
        WHERE r.is_system_owner = TRUE OR UPPER(r.code) = 'PLATFORM_OWNER'
    );

    IF v_is_owner_target AND NOT v_actor_is_owner THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Only a Platform Owner can assign the PLATFORM_OWNER role');
    END IF;

    INSERT INTO public.platform_users (
        id, email, full_name, phone, department, designation, status,
        is_platform_owner, mfa_enforced, all_institutes_scope, created_by, updated_by
    )
    VALUES (
        p_user_id, LOWER(TRIM(p_email)), TRIM(p_full_name), p_phone,
        COALESCE(NULLIF(TRIM(p_department), ''), 'Platform Operations'),
        COALESCE(NULLIF(TRIM(p_designation), ''), 'Platform Staff'),
        COALESCE(NULLIF(LOWER(TRIM(p_status)), ''), 'active'),
        v_is_owner_target, COALESCE(p_mfa_enforced, TRUE), COALESCE(p_all_institutes_scope, TRUE),
        p_actor_id, p_actor_id
    )
    ON CONFLICT (id) DO UPDATE SET
        full_name = EXCLUDED.full_name,
        phone = EXCLUDED.phone,
        department = EXCLUDED.department,
        designation = EXCLUDED.designation,
        status = EXCLUDED.status,
        is_platform_owner = EXCLUDED.is_platform_owner,
        mfa_enforced = EXCLUDED.mfa_enforced,
        all_institutes_scope = EXCLUDED.all_institutes_scope,
        updated_by = p_actor_id,
        updated_at = NOW();

    IF p_role_codes IS NOT NULL THEN
        v_matched_codes := ARRAY[]::text[];

        DELETE FROM public.platform_user_roles
        WHERE platform_user_id = p_user_id
          AND role_id NOT IN (
              SELECT r.id
              FROM public.platform_roles r
              WHERE EXISTS (
                  SELECT 1 FROM unnest(p_role_codes) rc
                  WHERE UPPER(r.code) = UPPER(TRIM(rc)) OR LOWER(r.name) = LOWER(TRIM(rc))
              )
          );

        FOREACH v_rc IN ARRAY p_role_codes LOOP
            SELECT r.id, r.code INTO v_rid, v_resolved_code
            FROM public.platform_roles r
            WHERE UPPER(r.code) = UPPER(TRIM(v_rc)) OR LOWER(r.name) = LOWER(TRIM(v_rc))
            ORDER BY (UPPER(r.code) = UPPER(TRIM(v_rc))) DESC
            LIMIT 1;

            IF v_rid IS NOT NULL THEN
                INSERT INTO public.platform_user_roles (platform_user_id, role_id, is_active, assigned_by)
                VALUES (p_user_id, v_rid, TRUE, p_actor_id)
                ON CONFLICT (platform_user_id, role_id) DO UPDATE SET is_active = TRUE, assigned_by = p_actor_id;
                v_matched_codes := array_append(v_matched_codes, v_resolved_code);
            END IF;
        END LOOP;
    END IF;

    DELETE FROM public.platform_user_institute_scopes WHERE platform_user_id = p_user_id;
    IF NOT COALESCE(p_all_institutes_scope, TRUE) AND p_institute_ids IS NOT NULL THEN
        FOREACH v_sid IN ARRAY p_institute_ids LOOP
            INSERT INTO public.platform_user_institute_scopes (platform_user_id, institute_id, granted_by)
            VALUES (p_user_id, v_sid, p_actor_id)
            ON CONFLICT (platform_user_id, institute_id) DO NOTHING;
        END LOOP;
    END IF;

    RETURN jsonb_build_object('success', TRUE, 'user_id', p_user_id, 'role_codes', to_jsonb(v_matched_codes));
END;
$$;

-- 13. Additional RBAC & User/Role Management Stored Procedures (replacing inline SQL in FastAPI)
CREATE OR REPLACE FUNCTION public.fn_platform_rbac_list_user_overrides(p_user_id uuid DEFAULT NULL::uuid)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $$
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', o.id,
        'user_id', o.user_id,
        'user_name', u.full_name,
        'user_email', u.email,
        'user_role', COALESCE((
            SELECT r.display_name
            FROM public.platform_user_roles pur
            JOIN public.platform_roles r ON r.id = pur.role_id
            WHERE pur.platform_user_id = u.id AND pur.is_active = TRUE
            ORDER BY r.hierarchy_level ASC
            LIMIT 1
        ), 'Platform Staff'),
        'permission_key', o.permission_key,
        'permission_label', COALESCE(p.label, o.permission_key),
        'module_name', COALESCE(p.module_name, ''),
        'effect', o.effect,
        'scope_level', o.scope_level,
        'expires_at', o.expires_at,
        'reason', COALESCE(o.reason, ''),
        'created_at', o.created_at
    ) ORDER BY o.created_at DESC), '[]'::jsonb)
    FROM public.platform_user_permission_overrides o
    JOIN public.platform_users u ON u.id = o.user_id AND u.deleted_at IS NULL
    LEFT JOIN public.platform_permissions p ON p.permission_key = o.permission_key
    WHERE p_user_id IS NULL OR o.user_id = p_user_id;
$$;

CREATE OR REPLACE FUNCTION public.fn_platform_rbac_upsert_user_override(
    p_user_id uuid,
    p_permission_key text,
    p_effect text DEFAULT 'allow'::text,
    p_scope_level text DEFAULT 'PLATFORM'::text,
    p_expires_at timestamp with time zone DEFAULT NULL::timestamp with time zone,
    p_reason text DEFAULT NULL::text,
    p_actor_id uuid DEFAULT NULL::uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $$
DECLARE
    v_id UUID;
    v_eff TEXT := LOWER(COALESCE(NULLIF(TRIM(p_effect), ''), 'allow'));
    v_scope TEXT := UPPER(COALESCE(NULLIF(TRIM(p_scope_level), ''), 'PLATFORM'));
BEGIN
    IF p_user_id IS NULL OR NOT EXISTS (SELECT 1 FROM public.platform_users WHERE id = p_user_id AND deleted_at IS NULL) THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Platform user not found');
    END IF;
    IF p_permission_key IS NULL OR NOT EXISTS (SELECT 1 FROM public.platform_permissions WHERE permission_key = p_permission_key) THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Unknown platform permission key');
    END IF;
    IF v_eff NOT IN ('allow', 'deny') THEN
        v_eff := 'allow';
    END IF;
    IF v_scope NOT IN ('PLATFORM', 'OWN') THEN
        v_scope := 'PLATFORM';
    END IF;

    INSERT INTO public.platform_user_permission_overrides
        (user_id, permission_key, effect, scope_level, expires_at, reason, created_by, updated_at)
    VALUES
        (p_user_id, p_permission_key, v_eff, v_scope, p_expires_at, p_reason, p_actor_id, NOW())
    ON CONFLICT (user_id, permission_key) DO UPDATE SET
        effect = EXCLUDED.effect,
        scope_level = EXCLUDED.scope_level,
        expires_at = EXCLUDED.expires_at,
        reason = EXCLUDED.reason,
        updated_at = NOW()
    RETURNING id INTO v_id;

    RETURN jsonb_build_object('success', TRUE, 'id', v_id);
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_platform_rbac_delete_user_override(
    p_override_id uuid,
    p_actor_id uuid DEFAULT NULL::uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $$
DECLARE
    v_uid UUID;
    v_key TEXT;
BEGIN
    DELETE FROM public.platform_user_permission_overrides
    WHERE id = p_override_id
    RETURNING user_id, permission_key INTO v_uid, v_key;

    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Override not found');
    END IF;
    RETURN jsonb_build_object('success', TRUE, 'user_id', v_uid, 'permission_key', v_key);
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_platform_rbac_list_role_versions(p_role_id uuid)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $$
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', v.id,
        'version_num', v.version_num,
        'note', v.note,
        'created_at', v.created_at,
        'published_by_name', COALESCE(u.full_name, 'Platform Owner'),
        'permissions_count', jsonb_array_length(COALESCE(v.snapshot, '[]'::jsonb))
    ) ORDER BY v.version_num DESC), '[]'::jsonb)
    FROM (
        SELECT * FROM public.platform_role_versions
        WHERE role_id = p_role_id
        ORDER BY version_num DESC
        LIMIT 25
    ) v
    LEFT JOIN public.platform_users u ON u.id = v.published_by;
$$;

CREATE OR REPLACE FUNCTION public.fn_platform_delete_role(
    p_role_id uuid,
    p_actor_id uuid DEFAULT NULL::uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $$
DECLARE
    v_role RECORD;
    v_assigned INT := 0;
    v_children INT := 0;
BEGIN
    SELECT * INTO v_role FROM public.platform_roles WHERE id = p_role_id LIMIT 1;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Platform role not found');
    END IF;
    IF v_role.is_system_owner OR v_role.is_system_role THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 403, 'error', 'Cannot delete a protected system role');
    END IF;

    SELECT COUNT(*)::int INTO v_assigned
    FROM public.platform_user_roles pur
    JOIN public.platform_users pu ON pu.id = pur.platform_user_id AND pu.deleted_at IS NULL
    WHERE pur.role_id = p_role_id AND pur.is_active = TRUE;
    IF v_assigned > 0 THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 409, 'error', 'Reassign active staff members before deleting this role');
    END IF;

    SELECT COUNT(*)::int INTO v_children
    FROM public.platform_roles
    WHERE parent_role_id = p_role_id AND is_active = TRUE;
    IF v_children > 0 THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 409, 'error', 'Reassign dependent child roles before deleting this role');
    END IF;

    DELETE FROM public.platform_user_roles WHERE role_id = p_role_id;
    DELETE FROM public.platform_roles WHERE id = p_role_id;

    RETURN jsonb_build_object('success', TRUE, 'id', p_role_id, 'code', v_role.code, 'display_name', v_role.display_name);
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_platform_delete_user(
    p_user_id uuid,
    p_actor_id uuid DEFAULT NULL::uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $$
DECLARE
    v_target RECORD;
    v_email TEXT;
BEGIN
    IF p_user_id = p_actor_id THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Cannot delete your own platform account');
    END IF;

    SELECT id, email, is_platform_owner INTO v_target
    FROM public.platform_users
    WHERE id = p_user_id AND deleted_at IS NULL
    LIMIT 1;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Platform user not found');
    END IF;
    IF COALESCE(v_target.is_platform_owner, FALSE) THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 403, 'error', 'Cannot delete Platform Owner account');
    END IF;

    UPDATE public.platform_admin_sessions
    SET is_active = FALSE, revoked_at = NOW(), revoke_reason = 'USER_DELETED'
    WHERE platform_user_id = p_user_id;

    DELETE FROM public.platform_user_roles WHERE platform_user_id = p_user_id;

    UPDATE public.platform_users
    SET deleted_at = NOW(), status = 'inactive', updated_by = p_actor_id, updated_at = NOW()
    WHERE id = p_user_id;

    v_email := LOWER(TRIM(COALESCE(v_target.email, '')));
    IF v_email <> '' THEN
        UPDATE public.master_sessions SET is_revoked = TRUE
        WHERE user_id IN (SELECT id FROM public.master_users WHERE LOWER(email) = v_email);

        UPDATE public.master_users SET deleted_at = NOW(), status = 'inactive', updated_at = NOW()
        WHERE LOWER(email) = v_email AND COALESCE(is_company_owner, FALSE) = FALSE;

        UPDATE public.central_sessions SET is_revoked = TRUE, revoked_reason = 'USER_DELETED'
        WHERE identity_id IN (SELECT id FROM public.central_identities WHERE LOWER(email) = v_email);

        UPDATE public.central_identity_memberships SET status = 'inactive', updated_at = NOW()
        WHERE portal_scope = 'master'
          AND identity_id IN (SELECT id FROM public.central_identities WHERE LOWER(email) = v_email);
    END IF;

    RETURN jsonb_build_object('success', TRUE, 'id', p_user_id, 'email', v_target.email);
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_platform_verify_master_session(
    p_session_id uuid,
    p_sub_id uuid
)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $$
    SELECT COALESCE((
        SELECT jsonb_build_object(
            'found', TRUE,
            'is_revoked', s.is_revoked,
            'expires_at', s.expires_at,
            'expired', (s.expires_at < NOW()),
            'platform_uid', COALESCE(u.auth_user_id, pu.id, au.id)::text,
            'master_user_id', u.id::text
        )
        FROM public.master_sessions s
        JOIN public.master_users u ON u.id = s.user_id
        LEFT JOIN auth.users au ON LOWER(au.email) = LOWER(u.email) AND au.deleted_at IS NULL
        LEFT JOIN public.platform_users pu ON LOWER(pu.email) = LOWER(u.email) AND pu.deleted_at IS NULL
        WHERE s.id = p_session_id
          AND (s.user_id = p_sub_id OR u.auth_user_id = p_sub_id)
          AND u.deleted_at IS NULL
          AND u.status = 'active'
        LIMIT 1
    ), jsonb_build_object('found', FALSE));
$$;

COMMIT;
