-- 006: Initial Seeds for SHAMIIT Master Company Control Plane
INSERT INTO public.master_roles (id, name, code, description, hierarchy_level, is_system)
VALUES
    ('10000000-0000-0000-0000-000000000001', 'Company Owner', 'company_owner', 'Full SHAMIIT corporate control over all Partners, billing, security, and infrastructure', 100, TRUE),
    ('10000000-0000-0000-0000-000000000002', 'Partner Success Manager', 'partner_success', 'Onboards, configures, and supports EduSHAMIIT B2B Partners', 75, TRUE),
    ('10000000-0000-0000-0000-000000000003', 'Finance & Billing Ops', 'finance_ops', 'Manages partner plans, invoices, GST billing, and revenue share settlements', 70, TRUE),
    ('10000000-0000-0000-0000-000000000004', 'Platform SRE', 'platform_sre', 'Monitors infrastructure, APIs, partner telemetry, and Vault secrets', 80, TRUE),
    ('10000000-0000-0000-0000-000000000005', 'HR & Operations', 'hr_ops', 'Manages internal SHAMIIT employees, hiring, policies, and work assignments', 60, TRUE)
ON CONFLICT (code) DO NOTHING;

INSERT INTO public.master_permissions (key, module, label, description)
VALUES
    ('master.dashboard.read', 'Command Center', 'View Command Center', 'Access SHAMIIT Master KPIs and partner overview'),
    ('master.partners.read', 'Partners', 'View Partners', 'List partners and inspect Partner 360 details'),
    ('master.partners.write', 'Partners', 'Manage Partners', 'Create, edit, suspend, activate, and invite partners'),
    ('master.domains.manage', 'Domains', 'Manage Partner Domains', 'Bind and verify custom domains for Partner portals'),
    ('master.billing.read', 'Billing', 'View Partner Billing', 'View partner subscriptions, invoices, and revenue share'),
    ('master.billing.write', 'Billing', 'Manage Partner Billing', 'Create plans, issue invoices, and mark payments'),
    ('master.tickets.manage', 'Support', 'Manage Partner Tickets', 'Handle partner support escalations'),
    ('master.work.manage', 'Work', 'Manage Work Items', 'Create sprints, tasks, and link work items'),
    ('master.calendar.manage', 'Calendar', 'Manage Company Calendar', 'Create and manage calendar events'),
    ('master.leaderboard.manage', 'Leaderboard', 'Manage Team XP', 'Award team XP and manage badges/levels'),
    ('master.roles.manage', 'Governance', 'Manage Roles & RBAC', 'Edit roles, permissions, and overrides'),
    ('master.vault.manage', 'Security', 'Manage Vault Secrets', 'View and rotate company API secrets'),
    ('master.infra.read', 'Infra', 'View Infra Monitor', 'Inspect server containers, DB, Redis, and logs'),
    ('master.hr.manage', 'HR', 'Manage Company HR', 'Manage internal employees, jobs, and policies'),
    ('master.config.manage', 'Config', 'Global System Config', 'Modify global company portal settings')
ON CONFLICT (key) DO NOTHING;

-- Grant Partner Success & SRE appropriate default permissions
INSERT INTO public.master_role_permissions (role_id, permission_key)
SELECT '10000000-0000-0000-0000-000000000001', key FROM public.master_permissions
ON CONFLICT DO NOTHING;

INSERT INTO public.master_role_permissions (role_id, permission_key)
SELECT '10000000-0000-0000-0000-000000000002', key
FROM public.master_permissions
WHERE key IN ('master.dashboard.read','master.partners.read','master.partners.write','master.domains.manage','master.tickets.manage','master.work.manage','master.calendar.manage','master.leaderboard.manage')
ON CONFLICT DO NOTHING;

-- Seed Default Company Owner & Partner Success Lead
INSERT INTO public.master_users (id, employee_code, email, password_hash, full_name, phone, department, designation, role_id, is_company_owner, status)
VALUES
    ('20000000-0000-0000-0000-000000000001', 'SHM-001', 'owner@shamiit.com', crypt('ShamiitOwner#2026!', gen_salt('bf')), 'Naresh Upadhyay', '+91-9800000001', 'Executive Leadership', 'Founder & Company Owner', '10000000-0000-0000-0000-000000000001', TRUE, 'active'),
    ('20000000-0000-0000-0000-000000000002', 'SHM-002', 'ops@shamiit.com', crypt('ShamiitOps#2026!', gen_salt('bf')), 'Aarav Verma', '+91-9800000002', 'Partner Success', 'Head of Partner Operations', '10000000-0000-0000-0000-000000000002', FALSE, 'active')
ON CONFLICT (email) DO NOTHING;

INSERT INTO public.system_config (id, system_title, company_name, support_email)
VALUES ('global', 'SHAMIIT Master Control Plane', 'Shami Innovation and Technologies LLP', 'partners@shamiit.com')
ON CONFLICT (id) DO NOTHING;

-- Partner SaaS Licensing Plans
INSERT INTO public.partner_plans (code, name, description, monthly_fee, annual_fee, default_revenue_share_pct, max_schools, max_students, features)
VALUES
    ('starter_partner', 'Starter Partner', 'Launch regional EduSHAMIIT partner network (up to 10 schools)', 4999.00, 49990.00, 20.00, 10, 5000, '["Custom Partner Domain","White-Label School Portals","Core Support Desk"]'::jsonb),
    ('growth_partner', 'Growth Partner', 'Scale regional EdTech operations with analytics & priority SLA (up to 50 schools)', 14999.00, 149990.00, 15.00, 50, 35000, '["Multi-Domain SSL","AI Insights & LiveKit","Revenue Share Billing","Dedicated Success Manager"]'::jsonb),
    ('enterprise_partner', 'Enterprise Alliance', 'Unlimited multi-region EduSHAMIIT reseller infrastructure', 39999.00, 399990.00, 10.00, 500, 500000, '["Dedicated Edge Nodes","Custom SLA","Co-Branded Mobile Apps","Full API & Webhook Sync"]'::jsonb)
ON CONFLICT (code) DO NOTHING;

-- Seed Starter EduSHAMIIT Partners
INSERT INTO public.master_partners (
    id, partner_code, company_name, legal_name, owner_name, owner_email, owner_phone,
    primary_domain, api_endpoint_url, status, plan_code, max_schools_quota, max_students_quota,
    revenue_share_pct, monthly_base_fee, region, api_key_prefix, schools_count_reported, students_count_reported, health_score, last_heartbeat_at
)
VALUES
    ('30000000-0000-0000-0000-000000000001', 'PRT-001', 'EduSHAMIIT India Hub', 'Shami EduTech Network Pvt Ltd', 'Raghav Mehta', 'raghav@shamiitpartners.in', '+91-9811001100',
     'partners.shamiit.com', 'https://eduapi.shamiit.com', 'active', 'enterprise_partner', 500, 500000,
     10.00, 39999.00, 'IN-NORTH', 'shmp_live_001', 23, 4980, 99, NOW()),
    ('30000000-0000-0000-0000-000000000002', 'PRT-002', 'Zenith Campus Network', 'Zenith EdTech Solutions LLP', 'Priya Nair', 'priya@zenithcampus.org', '+91-9822002200',
     'partners.zenithcampus.org', 'https://api.zenithcampus.org', 'trial', 'growth_partner', 50, 35000,
     15.00, 14999.00, 'IN-SOUTH', 'shmp_live_002', 4, 920, 96, NOW() - INTERVAL '2 hours')
ON CONFLICT (partner_code) DO NOTHING;

INSERT INTO public.partner_domains (partner_id, domain, is_primary, is_active, dns_status, tls_status, verification_token)
VALUES
    ('30000000-0000-0000-0000-000000000001', 'partners.shamiit.com', TRUE, TRUE, 'verified', 'active', 'shamiit-master-verify=prt001'),
    ('30000000-0000-0000-0000-000000000002', 'partners.zenithcampus.org', TRUE, TRUE, 'pending', 'pending', 'shamiit-master-verify=prt002')
ON CONFLICT (domain) DO NOTHING;

INSERT INTO public.partner_subscriptions (id, partner_id, plan_code, status, monthly_fee, revenue_share_pct)
VALUES
    ('40000000-0000-0000-0000-000000000001', '30000000-0000-0000-0000-000000000001', 'enterprise_partner', 'active', 39999.00, 10.00),
    ('40000000-0000-0000-0000-000000000002', '30000000-0000-0000-0000-000000000002', 'growth_partner', 'trial', 14999.00, 15.00)
ON CONFLICT DO NOTHING;

INSERT INTO public.partner_invoices (invoice_number, partner_id, subscription_id, amount, tax_amount, total_amount, status, paid_at)
VALUES
    ('SHM-INV-2026-001', '30000000-0000-0000-0000-000000000001', '40000000-0000-0000-0000-000000000001', 39999.00, 7199.82, 47198.82, 'paid', NOW() - INTERVAL '5 days'),
    ('SHM-INV-2026-002', '30000000-0000-0000-0000-000000000002', '40000000-0000-0000-0000-000000000002', 14999.00, 2699.82, 17698.82, 'issued', NULL)
ON CONFLICT (invoice_number) DO NOTHING;

-- Lookup Keys & Values
WITH k_status AS (
    INSERT INTO public.lookup_keys (code, name, description, module, is_system)
    VALUES ('PARTNER_STATUS', 'Partner Lifecycle Status', 'Valid operational states for EduSHAMIIT Partners', 'Partners', TRUE)
    ON CONFLICT (code) DO UPDATE SET name = EXCLUDED.name RETURNING id
),
k_reason AS (
    INSERT INTO public.lookup_keys (code, name, description, module, is_system)
    VALUES ('SUPPORT_REASON', 'Support Session Justification', 'Audit reasons for partner support sessions', 'Support', TRUE)
    ON CONFLICT (code) DO UPDATE SET name = EXCLUDED.name RETURNING id
)
INSERT INTO public.lookup_values (lookup_key_id, code, label, color_hex, sort_order)
SELECT id, 'active', 'Active Partner', '#10B981', 10 FROM k_status
UNION ALL
SELECT id, 'trial', 'Evaluation Trial', '#3B82F6', 20 FROM k_status
UNION ALL
SELECT id, 'suspended', 'Suspended', '#EF4444', 30 FROM k_status
UNION ALL
SELECT id, 'onboarding_assist', 'Partner Onboarding Verification', '#6366F1', 10 FROM k_reason
ON CONFLICT DO NOTHING;

-- Work Management Seed Sprint & Tasks
INSERT INTO public.work_sprints (id, name, goal, status)
VALUES ('50000000-0000-0000-0000-000000000001', 'Q4 Partner Scale Sprint', 'Roll out automated TLS & federated telemetry across all Tier-1 partners', 'active')
ON CONFLICT DO NOTHING;

INSERT INTO public.work_items (item_key, title, description, item_type, status, priority, story_points, sprint_id, partner_id, assignee_id, reporter_id)
VALUES
    ('SHM-101', 'Configure wildcard TLS edge for Zenith Partner', 'Verify CNAME & Caddy on-demand TLS check', 'task', 'in_progress', 'high', 5, '50000000-0000-0000-0000-000000000001', '30000000-0000-0000-0000-000000000002', '20000000-0000-0000-0000-000000000002', '20000000-0000-0000-0000-000000000001'),
    ('SHM-102', 'Quarterly Partner Commission Settlement Report', 'Export GST summary and revenue share payout ledger', 'story', 'todo', 'medium', 3, '50000000-0000-0000-0000-000000000001', '30000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001')
ON CONFLICT (item_key) DO NOTHING;

-- Calendar, Announcements, Support Ticket, HR & Leaderboard Seeds
INSERT INTO public.calendar_events (title, description, event_type, start_at, end_at, color_hex, partner_id, organizer_id)
VALUES
    ('Q4 Partner Success QBR — EduSHAMIIT India', 'Review 23 active schools and upcoming growth milestones', 'partner_qbr', NOW() + INTERVAL '1 day', NOW() + INTERVAL '1 day 1 hour', '#10B981', '30000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001'),
    ('SHAMIIT Engineering Release Sync', 'Weekly platform release & security review', 'company_meeting', NOW() + INTERVAL '2 days', NOW() + INTERVAL '2 days 45 minutes', '#6366F1', NULL, '20000000-0000-0000-0000-000000000002');

INSERT INTO public.announcements (title, body, category, priority, status, created_by)
VALUES ('SHAMIIT Master Control Plane Launched', 'Manage all EduSHAMIIT Partners, revenue share billing, custom domains, and team operations from master_shamiit_com.', 'company_update', 'high', 'published', '20000000-0000-0000-0000-000000000001');

INSERT INTO public.support_tickets (ticket_number, subject, description, category, priority, status, partner_id, requested_by_name, requested_by_email, assigned_to_id)
VALUES ('TKT-M-1001', 'Increase Zenith Partner School Quota to 75', 'Partner signed expansion addendum for North region.', 'Quota & Licensing', 'High', 'Open', '30000000-0000-0000-0000-000000000002', 'Priya Nair', 'priya@zenithcampus.org', '20000000-0000-0000-0000-000000000002')
ON CONFLICT (ticket_number) DO NOTHING;

INSERT INTO public.leaderboard_levels (level_number, name, min_xp, badge_emoji, color_hex)
VALUES
    (1, 'Partner Associate', 0, '🌱', '#10B981'),
    (2, 'Growth Catalyst', 500, '🚀', '#3B82F6'),
    (3, 'Alliance Architect', 1500, '🛡️', '#8B5CF6'),
    (4, 'Master Sovereign', 3000, '👑', '#F59E0B')
ON CONFLICT (level_number) DO NOTHING;

INSERT INTO public.leaderboard_badges (code, title, description, icon_emoji, category, xp_reward)
VALUES
    ('FIRST_PARTNER', 'Partner Enabler', 'Successfully onboarded a live EduSHAMIIT Partner', '🤝', 'partner_success', 250),
    ('ZERO_SLA_BREACH', 'SLA Guardian', 'Resolved 10+ partner tickets within SLA target', '⚡', 'support', 300),
    ('SPRINT_FINISHER', 'Sprint Finisher', 'Completed high-priority release milestones on schedule', '🏁', 'engineering', 200)
ON CONFLICT (code) DO NOTHING;

SELECT * FROM public.sp_award_team_xp('20000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 'partner_success', 'Launched SHAMIIT Master Ecosystem', 1800, 'system', 'bootstrap');
SELECT * FROM public.sp_award_team_xp('20000000-0000-0000-0000-000000000002', '20000000-0000-0000-0000-000000000001', 'partner_success', 'Onboarded Aurora & Zenith Partners', 950, 'partner', '30000000-0000-0000-0000-000000000002');

INSERT INTO public.hr_employees (user_id, employee_code, full_name, email, department, designation, monthly_salary)
VALUES
    ('20000000-0000-0000-0000-000000000001', 'SHM-001', 'Naresh Upadhyay', 'owner@shamiit.com', 'Executive Leadership', 'Founder & CEO', 0),
    ('20000000-0000-0000-0000-000000000002', 'SHM-002', 'Aarav Verma', 'ops@shamiit.com', 'Partner Success', 'Head of Partner Operations', 120000)
ON CONFLICT (employee_code) DO NOTHING;

INSERT INTO public.hr_recruitment_jobs (title, department, location, employment_type, openings, status, description)
VALUES ('Senior Partner Solutions Engineer', 'Partner Success', 'Bengaluru / Remote', 'Full Time', 2, 'open', 'Guide EduSHAMIIT Partners through multi-tenant cloud & DNS onboarding.')
ON CONFLICT DO NOTHING;

INSERT INTO public.hr_policies (title, category, version, summary)
VALUES ('Partner Data Security & Zero-Trust Policy', 'Security & DPDP', '2.1', 'Enforces audited support sessions, TLS 1.3, and zero plaintext secret storage.')
ON CONFLICT DO NOTHING;
