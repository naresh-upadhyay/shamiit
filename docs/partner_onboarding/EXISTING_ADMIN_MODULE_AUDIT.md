# EXISTING_ADMIN_MODULE_AUDIT.md

## 1. Existing Master Admin Navigation (`PlatformShellScreen`)
File inspected: `ui/master_app/lib/platform/platform_shell_screen.dart`.

The sidebar already organizes company operations under clear sections:
1. **COMPANY COMMAND**: Company Overview (`/platform/dashboard`), My Approvals (`/platform/approvals`), AI Intelligence Chat, Work Management, Operations Calendar, Team Messages, Meetings & Townhalls, Corporate LMS, Leaderboard & XP, Documents.
2. **CRM & PEOPLE**: Website Inquiries (`/platform/contact-queries`), Live Chat Concierge (`/platform/live-chat`), HR & Workforce Suite, Corporate Finance Suite, Offices & Facilities.
3. **PARTNERS & ECOSYSTEM**:
   - `Partner Directory` (`/platform/institutes`) -> `PlatformInstitutesScreen` (supports All/Active/Trial/Pending/Suspended/Archived filters, sorting, export, archive/restore).
   - `Onboard Partner` (`/platform/institutes/register`) -> `PlatformInstituteRegisterScreen` (4-step manual onboarding by SHAMIIT staff).
   - `Partner Custom Domains` (`/platform/domains`) -> `PlatformDomainsScreen`.
   - `Partner Entitlements` (`/platform/modules`) -> `ModuleToggleScreen`.
   - `Partner Plans & Billing` (`/platform/subscriptions`, `/platform/subscriptions/plans`, `/platform/billing`) -> `PlatformSubscriptionsScreen` (KPIs, Razorpay checkout/config, plan CRUD, invoices, payments).
   - `Partner SaaS Analytics` (`/platform/analytics`), `Partner Support Sessions` (`/platform/support-sessions`), `Partner Helpdesk` (`/platform/tickets`), `Partner Legal & DPDP` (`/platform/compliance/*`), `Partner Data & Backups` (`/platform/data-management/*`).
4. **INFRASTRUCTURE & GOVERNANCE**: Company Team Users, Roles & Permissions, Vault Secrets, Infra Monitor, API Gateway, Lookup Management, Company Configuration, Website CMS & Careers, Announcements, Alerts & Notifications, Audit Logs.

## 2. Reuse & Non-Duplication Mapping
| Requested Admin Feature | Existing Module | Integration Strategy |
| :--- | :--- | :--- |
| Partner Directory / Individual & Business Partners | `PlatformInstitutesScreen` (`/platform/institutes`) | Keep as Partner Registry; deep-link activated partners from Onboarding Hub directly into `/platform/institutes/:id`. |
| Partner Users | `PlatformUsers` + Partner 360 Users tab (`/platform/institutes/:id`) | Expose unified deep link from Partner Management Hub instead of duplicating CRUD. |
| Partner Domains & Licensing | `PlatformDomainsScreen` + `PlatformSubscriptionsScreen` + `ModuleToggleScreen` | Link entitlements/domains/subscriptions cleanly + add Partner Plan versioning inside Partner Plans tab. |
| Audit Logs | `AuditLogsScreen` (`/platform/audit-logs`) + `master_audit_logs` | All onboarding/KYC/loan/zone/activation mutations write to `master_audit_logs` AND `partner_status_history`, visible in both Partner Hub Audit tab and global Audit Logs. |
| Notifications | `/platform/notifications` + `notification_hub.py` | Trigger company-staff notifications on new applications, KYC uploads, loan submissions, payments, and activations. |
| **NEW Under PARTNERS & ECOSYSTEM**: Partner Management Hub | New (`PlatformPartnerManagementScreen` at `/platform/partners/hub`) | Houses Partner Overview Dashboard, Applications Queue, KYC Verification Console, Loan Review Console, Territory/Zone Manager, Partner Plans & Versions, Onboarding Payments & Reconciliation, Activation Checklist Console, and Onboarding Settings & Reports. |
