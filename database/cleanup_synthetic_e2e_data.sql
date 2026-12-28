-- =============================================================================
-- Comprehensive Idempotent Synthetic Test / E2E / Scan Data Cleanup
-- =============================================================================
-- Safely removes synthetic test records created by automated endpoint sweeps,
-- E2E test suites, security scanners, and QA scripts across ALL modules/screens
-- without affecting legitimate production tenants, SHAMIIT-HQ, owner@shamiit.com,
-- ops@shamiit.com, real partners (e.g. Print perch org / KING), CMS content,
-- system roles, or real lookups.
--
-- Used both as migration 049_purge_all_synthetic_test_data_v2.sql AND as the
-- automatic post-E2E cleanup hook in scripts/ci_deploy_backend.sh.
-- =============================================================================

BEGIN;

-- -----------------------------------------------------------------------------
-- 1. Repair real admin accounts & singleton settings if corrupted by CRUD scans
-- -----------------------------------------------------------------------------
UPDATE public.platform_users
SET
    full_name = CASE WHEN COALESCE(full_name, '') ~* '^(CRUD_|scan_)' OR COALESCE(full_name, '') = '' THEN 'Naresh Upadhyay' ELSE full_name END,
    designation = CASE WHEN COALESCE(designation, '') ~* '^(CRUD_|scan_)' OR COALESCE(designation, '') = '' THEN 'Founder & Company Owner' ELSE designation END,
    department = CASE WHEN COALESCE(department, '') ~* '^(CRUD_|scan_)' OR COALESCE(department, '') = '' THEN 'Executive Leadership' ELSE department END,
    updated_at = NOW()
WHERE email = 'owner@shamiit.com'
  AND (COALESCE(full_name, '') ~* '^(CRUD_|scan_)' OR COALESCE(designation, '') ~* '^(CRUD_|scan_)' OR COALESCE(department, '') ~* '^(CRUD_|scan_)');

UPDATE public.master_users
SET
    full_name = CASE WHEN COALESCE(full_name, '') ~* '^(CRUD_|scan_)' OR COALESCE(full_name, '') = '' THEN 'Naresh Upadhyay' ELSE full_name END,
    updated_at = NOW()
WHERE email = 'owner@shamiit.com'
  AND COALESCE(full_name, '') ~* '^(CRUD_|scan_)';

UPDATE public.profiles
SET
    full_name = CASE WHEN COALESCE(full_name, '') ~* '^(CRUD_|scan_)' OR COALESCE(full_name, '') = '' THEN 'Naresh Upadhyay' ELSE full_name END,
    updated_at = NOW()
WHERE email = 'owner@shamiit.com'
  AND COALESCE(full_name, '') ~* '^(CRUD_|scan_)';

UPDATE public.central_identities
SET
    full_name = CASE WHEN COALESCE(full_name, '') ~* '^(CRUD_|scan_)' OR COALESCE(full_name, '') = '' THEN 'Naresh Upadhyay' ELSE full_name END,
    updated_at = NOW()
WHERE email = 'owner@shamiit.com'
  AND COALESCE(full_name, '') ~* '^(CRUD_|scan_)';

UPDATE public.hr_employees
SET
    full_name = 'Naresh Upadhyay',
    updated_at = NOW()
WHERE email = 'owner@shamiit.com'
  AND COALESCE(full_name, '') ~* '^(CRUD_|scan_)';

UPDATE public.platform_users
SET full_name = 'Aarav Verma', updated_at = NOW()
WHERE email = 'ops@shamiit.com' AND COALESCE(full_name, '') ~* '^(CRUD_|scan_)';

UPDATE public.master_users
SET full_name = 'Aarav Verma', updated_at = NOW()
WHERE email = 'ops@shamiit.com' AND COALESCE(full_name, '') ~* '^(CRUD_|scan_)';

UPDATE public.hr_employees
SET full_name = 'Aarav Verma', updated_at = NOW()
WHERE email = 'ops@shamiit.com' AND COALESCE(full_name, '') ~* '^(CRUD_|scan_)';

UPDATE public.system_config
SET
    theme_mode = 'Light',
    maintenance_mode = FALSE,
    updated_at = NOW()
WHERE id = 'global'
  AND (
    COALESCE(theme_mode, '') ~* '^(CRUD_|scan_)'
    OR COALESCE(system_title, '') ~* '^(CRUD_|scan_)'
    OR COALESCE(company_name, '') ~* '^(CRUD_|scan_)'
  );

UPDATE public.communication_channel_configs
SET
    sms_sender_number = CASE WHEN COALESCE(sms_sender_number, '') ~* '^(CRUD_|scan_|E2E)' THEN NULL ELSE sms_sender_number END,
    sender_name = CASE WHEN COALESCE(sender_name, '') ~* '^(CRUD_|scan_|E2E)' THEN NULL ELSE sender_name END,
    sender_email = CASE WHEN COALESCE(sender_email, '') ~* '^(CRUD_|scan_|E2E)' THEN NULL ELSE sender_email END,
    reply_to_email = CASE WHEN COALESCE(reply_to_email, '') ~* '^(CRUD_|scan_|E2E)' THEN NULL ELSE reply_to_email END,
    whatsapp_sender_number = CASE WHEN COALESCE(whatsapp_sender_number, '') ~* '^(CRUD_|scan_|E2E)' THEN NULL ELSE whatsapp_sender_number END,
    updated_at = NOW()
WHERE COALESCE(sms_sender_number, '') ~* '^(CRUD_|scan_|E2E)'
   OR COALESCE(sender_name, '') ~* '^(CRUD_|scan_|E2E)'
   OR COALESCE(sender_email, '') ~* '^(CRUD_|scan_|E2E)'
   OR COALESCE(reply_to_email, '') ~* '^(CRUD_|scan_|E2E)'
   OR COALESCE(whatsapp_sender_number, '') ~* '^(CRUD_|scan_|E2E)';

UPDATE public.platform_compliance_settings
SET
    config = jsonb_build_object(
        'officer_name', 'Naresh Upadhyay',
        'designation', 'Data Protection & Grievance Officer',
        'email', 'privacy@shamiit.com',
        'phone', '+91-95484-50539',
        'office_address', 'Plot No. 37 Dayanatpur Jewar, Greater Noida, UP 203135, India',
        'dsar_sla_days', 30,
        'breach_sla_hours', 72,
        'minor_age_threshold', 18,
        'subprocessor_notice_days', 30,
        'iso27001_certified', true,
        'soc2_type2_attested', true,
        'child_profiling_blocked', true,
        'consent_manager_integrated', true
    ),
    updated_at = NOW()
WHERE setting_key = 'grievance_dpo'
  AND config::text ~* '(crud_|scan_|@example\.)';

UPDATE public.xp_module_settings
SET
    tie_handling = CASE WHEN COALESCE(tie_handling, '') ~* '^(CRUD_|scan_)' THEN 'COMPETITION_RANK' ELSE tie_handling END,
    default_ranking_period = CASE WHEN COALESCE(default_ranking_period, '') ~* '^(CRUD_|scan_)' THEN 'CURRENT_TERM' ELSE default_ranking_period END,
    updated_at = NOW()
WHERE COALESCE(tie_handling, '') ~* '^(CRUD_|scan_)'
   OR COALESCE(default_ranking_period, '') ~* '^(CRUD_|scan_)';

-- -----------------------------------------------------------------------------
-- 2. Snapshot exact synthetic entity IDs into temp tables for FK-safe cleanup
-- -----------------------------------------------------------------------------
CREATE TEMP TABLE _tmp_synth_institutes ON COMMIT DROP AS
SELECT id
FROM public.institutes
WHERE id <> '00000000-0000-0000-0000-000000000001'
  AND (
    COALESCE(name, '') ~* '^(Deletable Partner|Zenith Test|Shared Partner|Bulk Test|Flex P[0-9]|QA |Reclaim |Self Recover|Archive Alpha|Horizon Academy|Hub Partner|Hub Institute|Hub Parent|Hub Child|E2E |Sweep |scan_|Compat|AuditTest|Smoke|Test |CRUD_|Stranger Org|Org [0-9a-f]{8}$|Dup$|Iso Partner|Iso Academy|EduSHAMIIT International Institute|Edu Arch |Edu Conflict|Edu Reclaim|Edu Recover|Apex |Verify|Activated Owner|CI E2E|Reg[A-Z])'
    OR COALESCE(institute_code, '') ~* '^(CHI-|STR-|SW[AB]-?|SCH-[0-9A-F]{6}|QA[0-9A-F]{6}|ISO-|RX|RY|OB|FP[1-4]|DEL-|BULK-|CRUD|ORG-[A-F0-9]{6}|PAR-[0-9A-F]{8}|HPA-[0-9A-F]{8}|HIB-[0-9A-F]{8}|ZTA-|PRT-DEL-)'
    OR COALESCE(owner_email, '') ~* '(@example\.|@zenith-test\.|@partner-e2e\.|@reader-qa\.test|@shamiit\.test|@shamiit\.internal|@shamiit-test\.example|@bot-qa\.test|@shamiit-qa\.local|@bot\.local|@test\.local|@zenithcampus\.org|@shamiitpartners\.in|^crud_|^scan_|^bulk\.|^inq_|^shared-plat-|^ci-e2e-|^ci-smoke-|^del\.|^owner\.[0-9a-f]+@|^priya\.[0-9a-f]+@|^alpha-[0-9a-f]+@|^beta[0-9]*-[0-9a-f]+@|^gamma-[0-9a-f]+@|^partner_|^e2e_admin_|^qa-)'
    OR COALESCE(institute_email, '') ~* '(@example\.|@zenith-test\.|@partner-e2e\.|@shamiit\.test|@shamiit\.internal|@shamiit-test\.example|@test\.local|^crud_|^scan_|^bulk\.|^shared-plat-|^ci-e2e-|^del\.|^owner\.[0-9a-f]+@|^priya\.[0-9a-f]+@|^partner_|^e2e_admin_|^hubuser_)'
    OR COALESCE(custom_domain, '') ~* '(\.example\.org|\.shamiit-test\.example|\.edushamiit\.in|^partners\.[0-9a-f]{4,}(-campus)?\.org$|^del-[0-9a-f]+\.|^(par|chi|stranger|tenant-[ab])-[0-9a-f]+\.)'
  );

CREATE TEMP TABLE _tmp_synth_partners ON COMMIT DROP AS
SELECT id
FROM public.master_partners
WHERE id <> '00000000-0000-0000-0000-000000000001'
  AND (
    id IN (SELECT id FROM _tmp_synth_institutes)
    OR COALESCE(company_name, '') ~* '^(Deletable Partner|Zenith Test|Shared Partner|Bulk Test|Flex P[0-9]|QA |Reclaim |Self Recover|Archive Alpha|Horizon Academy|Hub Partner|Hub Institute|Hub Parent|Hub Child|E2E |Sweep |scan_|Compat|AuditTest|Smoke|Test |CRUD_|Stranger Org|Org [0-9a-f]{8}$|Dup$|Iso Partner|Iso Academy|EduSHAMIIT International Institute|Edu Arch |Edu Conflict|Edu Reclaim|Edu Recover|Apex |Verify|Activated Owner|CI E2E|Reg[A-Z])'
    OR COALESCE(partner_code, '') ~* '^(CHI-|STR-|SW[AB]-?|SCH-[0-9A-F]{6}|QA[0-9A-F]{6}|ISO-|RX|RY|OB|FP[1-4]|DEL-|BULK-|CRUD|ORG-[A-F0-9]{6}|PAR-[0-9A-F]{8}|HPA-[0-9A-F]{8}|HIB-[0-9A-F]{8}|ZTA-|PRT-DEL-)'
    OR COALESCE(owner_email, '') ~* '(@example\.|@zenith-test\.|@partner-e2e\.|@reader-qa\.test|@shamiit\.test|@shamiit\.internal|@shamiit-test\.example|@bot-qa\.test|@shamiit-qa\.local|@bot\.local|@test\.local|@zenithcampus\.org|@shamiitpartners\.in|^crud_|^scan_|^bulk\.|^inq_|^shared-plat-|^ci-e2e-|^ci-smoke-|^del\.|^owner\.[0-9a-f]+@|^priya\.[0-9a-f]+@|^alpha-[0-9a-f]+@|^beta[0-9]*-[0-9a-f]+@|^gamma-[0-9a-f]+@|^partner_|^e2e_admin_|^qa-)'
    OR COALESCE(primary_domain, '') ~* '(\.example\.org|\.shamiit-test\.example|\.edushamiit\.in|^partners\.[0-9a-f]{4,}(-campus)?\.org$|^del-[0-9a-f]+\.|^(par|chi|stranger|tenant-[ab])-[0-9a-f]+\.)'
  );

CREATE TEMP TABLE _tmp_synth_central_orgs ON COMMIT DROP AS
SELECT id
FROM public.central_organizations
WHERE id <> '00000000-0000-0000-0000-000000000001'
  AND (
    id IN (SELECT id FROM _tmp_synth_institutes)
    OR id IN (SELECT id FROM _tmp_synth_partners)
    OR COALESCE(name, '') ~* '^(Deletable Partner|Zenith Test|Shared Partner|Bulk Test|Flex P[0-9]|QA |Reclaim |Self Recover|Archive Alpha|Horizon Academy|Hub Partner|Hub Institute|Hub Parent|Hub Child|E2E |Sweep |scan_|Compat|AuditTest|Smoke|Test |CRUD_|Stranger Org|Org [0-9a-f]{8}$|Dup$|Iso Partner|Iso Academy|EduSHAMIIT International Institute|Apex |Verify|Activated Owner|CI E2E|Reg[A-Z])'
    OR COALESCE(code, '') ~* '^(CHI-|STR-|SW[AB]-?|SCH-[0-9A-F]{6}|QA[0-9A-F]{6}|ISO-|RX|RY|OB|FP[1-4]|DEL-|BULK-|CRUD|ORG-[A-F0-9]{6}|PAR-[0-9A-F]{8}|HPA-[0-9A-F]{8}|HIB-[0-9A-F]{8}|ZTA-|PRT-DEL-)'
    OR COALESCE(owner_email, '') ~* '(@example\.|@zenith-test\.|@partner-e2e\.|@reader-qa\.test|@shamiit\.test|@shamiit\.internal|@shamiit-test\.example|@bot-qa\.test|@shamiit-qa\.local|@bot\.local|@test\.local|@zenithcampus\.org|@shamiitpartners\.in|^crud_|^scan_|^bulk\.|^inq_|^shared-plat-|^ci-e2e-|^ci-smoke-|^del\.|^owner\.[0-9a-f]+@|^priya\.[0-9a-f]+@|^alpha-[0-9a-f]+@|^beta[0-9]*-[0-9a-f]+@|^gamma-[0-9a-f]+@|^partner_|^e2e_admin_|^qa-)'
    OR COALESCE(primary_domain, '') ~* '(\.example\.org|\.shamiit-test\.example|\.edushamiit\.in|^partners\.[0-9a-f]{4,}(-campus)?\.org$|^del-[0-9a-f]+\.|^(par|chi|stranger|tenant-[ab])-[0-9a-f]+\.)'
  );

CREATE TEMP TABLE _tmp_synth_auth_users ON COMMIT DROP AS
SELECT id
FROM auth.users
WHERE COALESCE(email, '') NOT IN ('owner@shamiit.com', 'ops@shamiit.com')
  AND (
    COALESCE(email, '') ~* '(@example\.|@zenith-test\.|@partner-e2e\.|@reader-qa\.test|@shamiit\.test|@shamiit\.internal|@shamiit-test\.example|@bot-qa\.test|@shamiit-qa\.local|@bot\.local|@test\.local|@zenithcampus\.org|@shamiitpartners\.in|^crud_|^scan_|^bulk\.|^hubuser_|^partner_|^shared-plat-|^ci-e2e-|^ci-smoke-|^e2e_admin_|^alpha-[0-9a-f]+@|^beta[0-9]*-[0-9a-f]+@|^gamma-[0-9a-f]+@|^priya\.[0-9a-f]+@|^owner\.[0-9a-f]+@|^del\.|^qa-)'
    OR email = 'shamiitltd@gmail.com'
  );

CREATE TEMP TABLE _tmp_synth_platform_users ON COMMIT DROP AS
SELECT id
FROM public.platform_users
WHERE COALESCE(email, '') NOT IN ('owner@shamiit.com', 'ops@shamiit.com')
  AND (
    id IN (SELECT id FROM _tmp_synth_auth_users)
    OR COALESCE(email, '') ~* '(@example\.|@zenith-test\.|@partner-e2e\.|@reader-qa\.test|@shamiit\.test|@shamiit\.internal|@shamiit-test\.example|@bot-qa\.test|@shamiit-qa\.local|@bot\.local|@test\.local|@zenithcampus\.org|@shamiitpartners\.in|^crud_|^scan_|^bulk\.|^hubuser_|^partner_|^shared-plat-|^ci-e2e-|^ci-smoke-|^e2e_admin_|^alpha-[0-9a-f]+@|^beta[0-9]*-[0-9a-f]+@|^gamma-[0-9a-f]+@|^priya\.[0-9a-f]+@|^owner\.[0-9a-f]+@|^del\.|^qa-)'
    OR COALESCE(full_name, '') ~* '^(CRUD_|scan_|CI E2E|Activated Owner|QA Blog Owner|Test Platform|Test Auditor|Test Support|Test Billing|Disabled Staff|MFA Staff|Revoke Test|Iso Owner|Bulk Tester|Del Owner)'
  );

CREATE TEMP TABLE _tmp_synth_master_users ON COMMIT DROP AS
SELECT id
FROM public.master_users
WHERE COALESCE(email, '') NOT IN ('owner@shamiit.com', 'ops@shamiit.com')
  AND (
    id IN (SELECT id FROM _tmp_synth_auth_users)
    OR COALESCE(email, '') ~* '(@example\.|@zenith-test\.|@partner-e2e\.|@reader-qa\.test|@shamiit\.test|@shamiit\.internal|@shamiit-test\.example|@bot-qa\.test|@shamiit-qa\.local|@bot\.local|@test\.local|@zenithcampus\.org|@shamiitpartners\.in|^crud_|^scan_|^bulk\.|^hubuser_|^partner_|^shared-plat-|^ci-e2e-|^ci-smoke-|^e2e_admin_|^alpha-[0-9a-f]+@|^beta[0-9]*-[0-9a-f]+@|^gamma-[0-9a-f]+@|^priya\.[0-9a-f]+@|^owner\.[0-9a-f]+@|^del\.|^qa-)'
    OR COALESCE(full_name, '') ~* '^(CRUD_|scan_|CI E2E|Activated Owner|QA Blog Owner|Iso Owner|Bulk Tester|Del Owner)'
  );

CREATE TEMP TABLE _tmp_synth_profiles ON COMMIT DROP AS
SELECT id
FROM public.profiles
WHERE COALESCE(email, '') NOT IN ('owner@shamiit.com', 'ops@shamiit.com')
  AND (
    institute_id IN (SELECT id FROM _tmp_synth_institutes)
    OR COALESCE(email, '') ~* '(@example\.|@zenith-test\.|@partner-e2e\.|@reader-qa\.test|@shamiit\.test|@shamiit\.internal|@shamiit-test\.example|@bot-qa\.test|@shamiit-qa\.local|@bot\.local|@test\.local|@zenithcampus\.org|@shamiitpartners\.in|^crud_|^scan_|^bulk\.|^hubuser_|^partner_|^shared-plat-|^ci-e2e-|^ci-smoke-|^e2e_admin_|^alpha-[0-9a-f]+@|^beta[0-9]*-[0-9a-f]+@|^gamma-[0-9a-f]+@|^priya\.[0-9a-f]+@|^owner\.[0-9a-f]+@|^del\.|^qa-)'
    OR COALESCE(full_name, '') ~* '^(CRUD_|scan_|CI E2E|Activated Owner|QA Blog Owner|Bulk Tester|Del Owner)'
  );

CREATE TEMP TABLE _tmp_synth_identities ON COMMIT DROP AS
SELECT id
FROM public.central_identities
WHERE COALESCE(email, '') NOT IN ('owner@shamiit.com', 'ops@shamiit.com')
  AND (
    id IN (SELECT id FROM _tmp_synth_profiles)
    OR id IN (SELECT id FROM _tmp_synth_platform_users)
    OR id IN (SELECT id FROM _tmp_synth_master_users)
    OR COALESCE(email, '') ~* '(@example\.|@zenith-test\.|@partner-e2e\.|@reader-qa\.test|@shamiit\.test|@shamiit\.internal|@shamiit-test\.example|@bot-qa\.test|@shamiit-qa\.local|@bot\.local|@test\.local|@zenithcampus\.org|@shamiitpartners\.in|^crud_|^scan_|^bulk\.|^hubuser_|^partner_|^shared-plat-|^ci-e2e-|^ci-smoke-|^e2e_admin_|^alpha-[0-9a-f]+@|^beta[0-9]*-[0-9a-f]+@|^gamma-[0-9a-f]+@|^priya\.[0-9a-f]+@|^owner\.[0-9a-f]+@|^del\.|^qa-)'
    OR email = 'shamiitltd@gmail.com'
    OR COALESCE(full_name, '') ~* '^(CRUD_|scan_|CI E2E|Activated Owner|QA Blog Owner|Dr\. Rajesh Shami|Hub Dual User)'
  );

CREATE TEMP TABLE _tmp_synth_platform_roles ON COMMIT DROP AS
SELECT id
FROM public.platform_roles
WHERE COALESCE(is_system_role, FALSE) = FALSE
  AND (
    COALESCE(code, '') ~* '^(Z_P1_|CRUD_|SCAN_|SCN_|E2E_)'
    OR COALESCE(name, '') ~* '^(z_p1_|crud_|scan_|scn_|e2e_)'
    OR COALESCE(display_name, '') ~* '^(z_p1_|crud_|scan_|e2e_)'
  );

-- -----------------------------------------------------------------------------
-- 3. Purge Central Hub & Federation Synthetic Data
-- -----------------------------------------------------------------------------
DELETE FROM public.central_webhook_outbox
WHERE org_id IN (SELECT id FROM _tmp_synth_central_orgs)
   OR to_jsonb(central_webhook_outbox)::text ~* '(@example\.|@zenith-test\.|@partner-e2e\.|@shamiit\.test|@shamiit\.internal|@shamiit-test\.example|scan_|crud_|hubuser_|Bulk Test|Flex P|Zenith|Horizon Academy|Stranger Org|Hub Partner|Hub Institute|Hub Parent|Hub Child|E2E Partner|Deletable Partner|Shared Partner|shamiitltd@gmail\.com)';

DELETE FROM public.central_sessions
WHERE identity_id IN (SELECT id FROM _tmp_synth_identities)
   OR active_org_id IN (SELECT id FROM _tmp_synth_central_orgs)
   OR COALESCE(ip_address, '') = '127.0.0.1';

DELETE FROM public.central_identity_memberships
WHERE identity_id IN (SELECT id FROM _tmp_synth_identities)
   OR org_id IN (SELECT id FROM _tmp_synth_central_orgs);

DELETE FROM public.central_organization_domains
WHERE org_id IN (SELECT id FROM _tmp_synth_central_orgs)
   OR COALESCE(domain, '') ~* '(\.example\.org|\.edushamiit\.in|^partners\.[0-9a-f]{4,}\.org$|^del-[0-9a-f]+\.|^(scan_|crud_))';

-- -----------------------------------------------------------------------------
-- 4. Purge RBAC Synthetic Roles & Permissions
-- -----------------------------------------------------------------------------
DELETE FROM public.platform_role_permissions
WHERE role_id IN (SELECT id FROM _tmp_synth_platform_roles);

DELETE FROM public.platform_role_permission_drafts
WHERE role_id IN (SELECT id FROM _tmp_synth_platform_roles);

DELETE FROM public.platform_role_versions
WHERE role_id IN (SELECT id FROM _tmp_synth_platform_roles);

DELETE FROM public.platform_user_roles
WHERE role_id IN (SELECT id FROM _tmp_synth_platform_roles)
   OR platform_user_id IN (SELECT id FROM _tmp_synth_platform_users);

DELETE FROM public.platform_role_change_history
WHERE role_id IN (SELECT id FROM _tmp_synth_platform_roles)
   OR actor_id IN (SELECT id FROM _tmp_synth_platform_users)
   OR COALESCE(role_code, '') ~* '^(Z_P1_|CRUD_|SCAN_|SCN_|E2E_)'
   OR to_jsonb(platform_role_change_history)::text ~* '(Z_P1_|CRUD_|scan_|E2E)';

DELETE FROM public.platform_roles
WHERE id IN (SELECT id FROM _tmp_synth_platform_roles);

-- -----------------------------------------------------------------------------
-- 5. Purge Payment, Banking & SMS Gateway Synthetic Data
-- -----------------------------------------------------------------------------
DELETE FROM public.payment_audit_logs
WHERE entity_id::text IN (
    SELECT id::text FROM public.payment_transactions
    WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
       OR org_id IN (SELECT id FROM _tmp_synth_central_orgs)
       OR COALESCE(transaction_reference, '') ~* '^(UTR[A-F0-9]{8}99|scan_|crud_)'
       OR COALESCE(notes, '') ~* '(scan_|crud_|e2e)'
)
   OR institute_id IN (SELECT id FROM _tmp_synth_institutes);

DELETE FROM public.payment_transactions
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR org_id IN (SELECT id FROM _tmp_synth_central_orgs)
   OR (COALESCE(transaction_reference, '') ~* '^UTR[A-F0-9]{8}99$' AND excess_paise = 7 AND base_fee_paise = 51200)
   OR COALESCE(notes, '') ~* '(scan_|crud_|e2e)';

DELETE FROM public.payment_bank_transactions
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR COALESCE(utr_number, '') ~* '^(scan_|crud_|UTR[A-F0-9]{8}99)';

DELETE FROM public.payment_bridge_custom_parsers
WHERE COALESCE(app_name, '') ~* '^(scan_|crud_)'
   OR COALESCE(bank_regex, '') ~* '^(scan_|crud_)';

DELETE FROM public.payment_bridge_monitored_apps
WHERE COALESCE(app_name, '') ~* '^(scan_|crud_)'
   OR COALESCE(icon_name, '') ~* '^(scan_|crud_)';

DELETE FROM public.institute_upi_accounts
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR COALESCE(vpa, '') ~* '^(scan_|crud_|e2e)'
   OR COALESCE(display_name, '') ~* '^(scan_|crud_|e2e)';

DELETE FROM public.institute_bank_accounts
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR COALESCE(bank_name, '') ~* '^(scan_|crud_|e2e)'
   OR COALESCE(account_holder_name, '') ~* '^(scan_|crud_|e2e)';

DELETE FROM public.payment_notification_events
WHERE device_id ~* '^(PB-HUB-|scan_|CRUD_|E2E)'
   OR org_id IN (SELECT id FROM _tmp_synth_central_orgs)
   OR org_id IN (SELECT id FROM _tmp_synth_institutes);

DELETE FROM public.payment_intents
WHERE org_id IN (SELECT id FROM _tmp_synth_central_orgs)
   OR org_id IN (SELECT id FROM _tmp_synth_institutes)
   OR institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR COALESCE(intent_reference, '') ~* '^(INV-HUB-|scan_|CRUD_|E2E)';

DELETE FROM public.payment_bridge_device_credentials
WHERE device_pk IN (
    SELECT id FROM public.payment_bridge_devices
    WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
       OR COALESCE(device_id, '') ~* '^(PB-HUB-|scan_|CRUD_|E2E)'
       OR COALESCE(device_name, '') ~* '^(scan_|crud_|e2e)'
);

DELETE FROM public.payment_bridge_devices
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR COALESCE(device_id, '') ~* '^(PB-HUB-|scan_|CRUD_|E2E)'
   OR COALESCE(device_name, '') ~* '^(scan_|crud_|e2e)';

DELETE FROM public.subscription_payments
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR COALESCE(gateway_order_id, '') LIKE 'order_e2e_test_%'
   OR COALESCE(gateway_payment_id, '') LIKE 'pay_e2e_%';

DELETE FROM public.subscription_invoices
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes);

DELETE FROM public.sms_gateway_events
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR to_jsonb(sms_gateway_events)::text ~* '(scan_|crud_|SMS-HUB-[0-9a-f]{8}|example\.org)';

DELETE FROM public.sms_gateway_messages
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR to_jsonb(sms_gateway_messages)::text ~* '(scan_|crud_|Gateway Test Receiver)';

DELETE FROM public.sms_gateway_templates
WHERE to_jsonb(sms_gateway_templates)::text ~* '(scan_|crud_|SCN_)';

DELETE FROM public.sms_gateway_sims
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR COALESCE(phone_number, '') = '+919876500112';

DELETE FROM public.sms_gateway_settings
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR COALESCE(server_url, '') ~* 'example\.org'
   OR COALESCE(preferred_sim_mode, '') ~* '^(CRUD_|scan_)';

DELETE FROM public.sms_gateway_devices
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR COALESCE(device_id, '') ~* '^(SMS-HUB-|scan_|CRUD_|E2E)'
   OR COALESCE(device_name, '') ~* '^(scan_|CRUD_|E2E)'
   OR (model = 'Android Device' AND COALESCE(manufacturer, '') = '' AND device_name = device_id::text);

-- -----------------------------------------------------------------------------
-- 6. Purge Communication Queue & Messaging Synthetic Data
-- -----------------------------------------------------------------------------
DELETE FROM public.communication_channel_configs
WHERE COALESCE(channel, '') ~* '^(SCAN_|CRUD_)';

DELETE FROM public.communication_delivery_events
WHERE queue_id IN (
    SELECT id FROM public.communication_message_queue
    WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
       OR COALESCE(message_body, '') ~* '^(scan_|CRUD_)'
       OR COALESCE(sender_identity, '') ~* '^(scan_|CRUD_)'
       OR COALESCE(recipient_contact, '') ~* '^(scan_|CRUD_|@example\.)'
       OR COALESCE(recipient_name, '') = 'Gateway Test Receiver'
)
   OR to_jsonb(communication_delivery_events)::text ~* '(@example\.|scan_|CRUD_|E2E|inq_|Gateway Test Receiver)';

DELETE FROM public.communication_message_attempts
WHERE queue_id IN (
    SELECT id FROM public.communication_message_queue
    WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
       OR COALESCE(message_body, '') ~* '^(scan_|CRUD_)'
       OR COALESCE(sender_identity, '') ~* '^(scan_|CRUD_)'
       OR COALESCE(recipient_contact, '') ~* '^(scan_|CRUD_|@example\.)'
       OR COALESCE(recipient_name, '') = 'Gateway Test Receiver'
);

DELETE FROM public.communication_message_queue
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR COALESCE(message_body, '') ~* '^(scan_|CRUD_)'
   OR COALESCE(sender_identity, '') ~* '^(scan_|CRUD_)'
   OR COALESCE(recipient_contact, '') ~* '(@example\.|^(scan_|CRUD_))'
   OR COALESCE(recipient_name, '') = 'Gateway Test Receiver'
   OR (COALESCE(source_module, '') = 'CONTACT' AND to_jsonb(communication_message_queue)::text ~* '(@example\.|E2E Inquiry|scan_|CRUD_)');

DELETE FROM public.communication_queue_batches b
WHERE NOT EXISTS (SELECT 1 FROM public.communication_message_queue q WHERE q.batch_id = b.id)
   OR COALESCE(b.created_by::text, '') IN (SELECT id::text FROM _tmp_synth_profiles);

DELETE FROM public.communication_rate_limit_windows
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR to_jsonb(communication_rate_limit_windows)::text ~* '(@example\.|scan_|CRUD_)';

-- -----------------------------------------------------------------------------
-- 7. Purge Website Leads, Bookings, Comments, Orders, Chat, Inquiries, Tickets & Work
-- -----------------------------------------------------------------------------
CREATE TEMP TABLE _tmp_synth_visitors ON COMMIT DROP AS
SELECT id
FROM public.live_chat_visitors
WHERE COALESCE(full_name, '') ~* '^(scan_|CRUD_|E2E|Test|Sweep)'
   OR COALESCE(email, '') ~* '(@example\.|^scan_|^crud_|^e2e|^vis_)'
   OR (COALESCE(full_name, '') = '' AND COALESCE(email, '') = '')
   OR (full_name = 'Maya' AND COALESCE(email, '') = '')
   OR (
     full_name = 'Website Visitor'
     AND COALESCE(email, '') = ''
     AND NOT EXISTS (
       SELECT 1
       FROM public.live_chat_conversations c
       JOIN public.live_chat_messages m ON m.conversation_id = c.id
       WHERE c.visitor_id = live_chat_visitors.id
         AND COALESCE(m.body_text, '') !~* '(scan_|crud_|e2e|hello|ping|test|^$)'
     )
   );

DELETE FROM public.live_chat_messages
WHERE conversation_id IN (SELECT id FROM public.live_chat_conversations WHERE visitor_id IN (SELECT id FROM _tmp_synth_visitors))
   OR COALESCE(body_text, '') ~* '^(scan_|CRUD_|E2E)';

DELETE FROM public.live_chat_conversations
WHERE visitor_id IN (SELECT id FROM _tmp_synth_visitors);

DELETE FROM public.live_chat_visitors
WHERE id IN (SELECT id FROM _tmp_synth_visitors);

DELETE FROM public.contact_saved_views
WHERE COALESCE(view_name, '') ~* '^(scan_|CRUD_)';

DELETE FROM public.contact_rate_limits
WHERE to_jsonb(contact_rate_limits)::text ~* '(@example\.|@bot|@shamiit\.test|scan_|crud_)';

DELETE FROM public.contact_queries
WHERE COALESCE(full_name, '') ~* '^(E2E|scan_|CRUD_|Sweep|Test)'
   OR COALESCE(email, '') ~* '(@example\.|@shamiit\.test|@bot-qa\.test|@shamiit-qa\.local|@bot\.local|^scan_|^crud_|^e2e|^inq_|rajesh@school\.in)'
   OR COALESCE(subject, '') ~* '^(E2E|scan_|CRUD_|Sweep)';

DELETE FROM public.website_blog_comments
WHERE COALESCE(author_email, '') ~* '(@example\.|@reader-qa\.test|@bot-qa\.test|@shamiit-qa\.local|@bot\.local|@shamiit\.test|^scan_|^crud_|^e2e|rajesh@school\.in)'
   OR COALESCE(author_name, '') ~* '^(scan_|CRUD_|E2E |QA |Flood |Spam )'
   OR staff_user_id IN (SELECT id FROM _tmp_synth_platform_users);

DELETE FROM public.website_blog_posts
WHERE COALESCE(slug, '') ~* '^(qa-enterprise-ai-seo-indexing-|qa-premod-blog-|scan_|crud_|e2e-)'
   OR COALESCE(post_key, '') ~* '^(qa-seo-blog-|qa-premod-blog-|scan_|crud_|e2e-)';

DELETE FROM public.website_project_enquiries
WHERE COALESCE(email, '') ~* '(@example\.|@bot-qa\.test|@shamiit-qa\.local|@bot\.local|@shamiit\.test|^scan_|^crud_|^e2e|rajesh@school\.in)'
   OR COALESCE(full_name, '') ~* '^(scan_|CRUD_|E2E |QA |Test )';

DELETE FROM public.website_meeting_bookings
WHERE COALESCE(email, '') ~* '(@example\.|@bot-qa\.test|@shamiit-qa\.local|@bot\.local|@shamiit\.test|^scan_|^crud_|^e2e|rajesh@school\.in)'
   OR COALESCE(full_name, '') ~* '^(scan_|CRUD_|E2E |QA |Test )';

DELETE FROM public.website_cart_orders
WHERE COALESCE(customer_email, '') ~* '(@example\.|@bot-qa\.test|@shamiit-qa\.local|@bot\.local|@shamiit\.test|^scan_|^crud_|^e2e|rajesh@school\.in)'
   OR COALESCE(customer_name, '') ~* '^(scan_|CRUD_|E2E |QA |Test )';

DELETE FROM public.support_tickets
WHERE partner_id IN (SELECT id FROM _tmp_synth_partners)
   OR COALESCE(requested_by_email, '') ~* '(@example\.|@shamiit\.test|^scan_|^crud_|^e2e)'
   OR COALESCE(subject, '') ~* '^(Domain check|RegTicket|CRUD_|scan_|E2E|Sweep)';

DELETE FROM public.work_item_activity_logs
WHERE work_item_id IN (
    SELECT id FROM public.work_items
    WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
       OR COALESCE(title, '') ~* '^(Verify SSL|Sweep Task|scan_|CRUD_|E2E)'
);

DELETE FROM public.work_item_assignees
WHERE work_item_id IN (
    SELECT id FROM public.work_items
    WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
       OR COALESCE(title, '') ~* '^(Verify SSL|Sweep Task|scan_|CRUD_|E2E)'
)
   OR user_id IN (SELECT id FROM _tmp_synth_profiles);

DELETE FROM public.work_items
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR COALESCE(title, '') ~* '^(Verify SSL|Sweep Task|scan_|CRUD_|E2E)';

DELETE FROM public.platform_compliance_ropa
WHERE COALESCE(activity_code, '') ~* '^(ROPA_|SCN_|CRUD_|SCAN_)'
   OR COALESCE(activity_name, '') ~* '^(Reg Ropa |scan_|CRUD_|E2E)';

DELETE FROM public.platform_compliance_subprocessors
WHERE COALESCE(vendor_name, '') ~* '^(RegVendor_|scan_|CRUD_|E2E)'
   OR COALESCE(contact_email, '') ~* '(@example\.|^scan_|^crud_)';

DELETE FROM public.platform_work_items
WHERE target_institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR COALESCE(title, '') ~* '^(Untitled Task|Sweep Task|E2E |Verify SSL|scan_|CRUD_|HGERGGE)'
   OR COALESCE(description, '') ~* '(@example\.|@bot-qa\.test|@shamiit-qa\.local|@bot\.local|@shamiit\.test)';

DELETE FROM public.platform_work_teams
WHERE COALESCE(name, '') ~* '^(E2E Squad|scan_|CRUD_)';

DELETE FROM public.platform_announcements
WHERE COALESCE(title, '') ~* '^(E2E Notice|scan_|CRUD_)';

DELETE FROM public.platform_vault_secrets
WHERE COALESCE(secret_name, '') ~* '^(E2E_SEC_|RESEND_KEY_[0-9a-f]{4}$|scan_|CRUD_|E2E)';

DELETE FROM public.platform_calendar_event_comments
WHERE schedule_id IN (
    SELECT id FROM public.platform_calendar_events
    WHERE title = 'Platform Schedule'
       OR COALESCE(title, '') ~* '^(scan_|CRUD_|E2E|Sweep)'
       OR organizer_id IN (SELECT id FROM _tmp_synth_platform_users)
)
   OR user_id IN (SELECT id FROM _tmp_synth_platform_users);

DELETE FROM public.platform_calendar_rsvps
WHERE schedule_id IN (
    SELECT id FROM public.platform_calendar_events
    WHERE title = 'Platform Schedule'
       OR COALESCE(title, '') ~* '^(scan_|CRUD_|E2E|Sweep)'
       OR organizer_id IN (SELECT id FROM _tmp_synth_platform_users)
)
   OR user_id IN (SELECT id FROM _tmp_synth_platform_users);

DELETE FROM public.platform_calendar_events
WHERE title = 'Platform Schedule'
   OR COALESCE(title, '') ~* '^(scan_|CRUD_|E2E|Sweep)'
   OR organizer_id IN (SELECT id FROM _tmp_synth_platform_users);

WITH ranked_cals AS (
    SELECT id, ROW_NUMBER() OVER (PARTITION BY owner_id, name ORDER BY created_at ASC) AS rn
    FROM public.platform_calendars
    WHERE name = 'Platform Schedule'
)
DELETE FROM public.platform_calendars
WHERE owner_id IN (SELECT id FROM _tmp_synth_platform_users)
   OR name = 'Custom Calendar'
   OR name ~* '^(scan_|CRUD_|E2E|Sweep)'
   OR id IN (SELECT id FROM ranked_cals WHERE rn > 1);

DELETE FROM public.calendar_resources
WHERE COALESCE(code, '') ~* '^(SCN_|CRUD_|SCAN_)'
   OR COALESCE(name, '') ~* '^(scan_|CRUD_|E2E)';

DELETE FROM public.calendars
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR COALESCE(name, '') ~* '^(scan_|CRUD_|E2E)';

DELETE FROM public.calendar_events
WHERE partner_id IN (SELECT id FROM _tmp_synth_partners)
   OR COALESCE(title, '') ~* '^(scan_|CRUD_|E2E|Sweep|Platform Schedule)'
   OR organizer_id IN (SELECT id FROM _tmp_synth_master_users)
   OR organizer_id IN (SELECT id FROM _tmp_synth_platform_users);

DELETE FROM public.platform_messages
WHERE thread_id IN (
    SELECT id FROM public.platform_message_threads
    WHERE (title IN ('Platform Group', 'E2E Ops Group') AND COALESCE(description, '') = '')
       OR COALESCE(title, '') ~* '^(scan_|CRUD_|E2E)'
       OR created_by IN (SELECT id FROM _tmp_synth_platform_users)
);

DELETE FROM public.platform_message_threads
WHERE (title IN ('Platform Group', 'E2E Ops Group') AND COALESCE(description, '') = '')
   OR COALESCE(title, '') ~* '^(scan_|CRUD_|E2E)'
   OR created_by IN (SELECT id FROM _tmp_synth_platform_users);

DELETE FROM public.direct_messages
WHERE thread_id IN (
    SELECT id FROM public.message_threads
    WHERE to_jsonb(message_threads)::text ~* '(scan_|CRUD_|E2E|Sweep)'
)
   OR sender_id IN (SELECT id FROM _tmp_synth_profiles)
   OR COALESCE(content, '') ~* '^(scan_|CRUD_|E2E)';

DELETE FROM public.thread_participants
WHERE user_id IN (SELECT id FROM _tmp_synth_profiles)
   OR thread_id IN (
       SELECT id FROM public.message_threads
       WHERE to_jsonb(message_threads)::text ~* '(scan_|CRUD_|E2E|Sweep)'
   );

DELETE FROM public.message_threads
WHERE id NOT IN (SELECT DISTINCT thread_id FROM public.direct_messages)
   OR to_jsonb(message_threads)::text ~* '(scan_|CRUD_|E2E|Sweep)';

-- -----------------------------------------------------------------------------
-- 8. Purge Vault, Lookups, Gateway, HR, Campus, Energy, Bulk, XP, Devices & LMS
-- -----------------------------------------------------------------------------
DELETE FROM public.platform_vault_secrets
WHERE COALESCE(secret_name, '') ~* '^(RESEND_KEY_[0-9a-f]{4}$|scan_|CRUD_|E2E)';

DELETE FROM public.encrypted_vault_secrets
WHERE COALESCE(secret_name, '') ~* '^(RESEND_KEY_[0-9a-f]{4}$|scan_|CRUD_|E2E)';

DELETE FROM public.platform_setting_versions
WHERE changed_by IN (SELECT id FROM _tmp_synth_platform_users)
   OR to_jsonb(platform_setting_versions)::text ~* '(scan_|CRUD_)';

DELETE FROM public.platform_lookup_values
WHERE COALESCE(value_code, '') ~* '^(Z_P1_|CRUD_|SCN_|scan_|E2E)'
   OR COALESCE(value_name, '') ~* '^(CRUD_|scan_|E2E)';

DELETE FROM public.platform_lookup_keys
WHERE COALESCE(key_code, '') ~* '^(Z_P1_|CRUD_|SCN_|scan_|E2E)'
   OR COALESCE(key_name, '') ~* '^(CRUD_|scan_|E2E)';

DELETE FROM public.lookup_values
WHERE lookup_key_id IN (
    SELECT id FROM public.lookup_keys
    WHERE COALESCE(key_code, '') ~* '^(Z_P1_|CRUD_|SCN_|scan_)'
       OR COALESCE(key_name, '') ~* '^(CRUD_|scan_)'
)
   OR COALESCE(value_code, '') ~* '^(Z_P1_|CRUD_|SCN_|scan_)'
   OR COALESCE(value_name, '') ~* '^(CRUD_|scan_)';

DELETE FROM public.lookup_keys
WHERE COALESCE(key_code, '') ~* '^(Z_P1_|CRUD_|SCN_|scan_)'
   OR COALESCE(key_name, '') ~* '^(CRUD_|scan_)';

UPDATE public.lookup_keys
SET
    created_by = CASE WHEN created_by IN (SELECT id FROM _tmp_synth_profiles) THEN NULL ELSE created_by END,
    updated_by = CASE WHEN updated_by IN (SELECT id FROM _tmp_synth_profiles) THEN NULL ELSE updated_by END,
    deleted_by = CASE WHEN deleted_by IN (SELECT id FROM _tmp_synth_profiles) THEN NULL ELSE deleted_by END
WHERE created_by IN (SELECT id FROM _tmp_synth_profiles)
   OR updated_by IN (SELECT id FROM _tmp_synth_profiles)
   OR deleted_by IN (SELECT id FROM _tmp_synth_profiles);

UPDATE public.lookup_values
SET
    created_by = CASE WHEN created_by IN (SELECT id FROM _tmp_synth_profiles) THEN NULL ELSE created_by END,
    updated_by = CASE WHEN updated_by IN (SELECT id FROM _tmp_synth_profiles) THEN NULL ELSE updated_by END,
    deleted_by = CASE WHEN deleted_by IN (SELECT id FROM _tmp_synth_profiles) THEN NULL ELSE deleted_by END
WHERE created_by IN (SELECT id FROM _tmp_synth_profiles)
   OR updated_by IN (SELECT id FROM _tmp_synth_profiles)
   OR deleted_by IN (SELECT id FROM _tmp_synth_profiles);

DELETE FROM public.api_gateway_configs
WHERE COALESCE(path_prefix, '') ~* '(crud_|scan_|e2e)'
   OR COALESCE(api_name, '') ~* '^(scan_|CRUD_|E2E)';

DELETE FROM public.institute_webhook_endpoints
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR COALESCE(name, '') ~* '^(scan_|CRUD_|E2E)';

DELETE FROM public.hr_document_activity
WHERE entity_id IN (
    SELECT id FROM public.hr_documents
    WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
       OR COALESCE(file_name, '') = 'e2e_hr_policy.txt'
       OR COALESCE(document_name, '') ~* '^(E2E|scan_|CRUD_)'
       OR COALESCE(owner_name, '') ~* '^(CRUD_|scan_)'
)
   OR institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR COALESCE(performer_name, '') ~* '^(CRUD_|scan_)';

DELETE FROM public.hr_document_versions
WHERE document_id IN (
    SELECT id FROM public.hr_documents
    WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
       OR COALESCE(file_name, '') = 'e2e_hr_policy.txt'
       OR COALESCE(document_name, '') ~* '^(E2E|scan_|CRUD_)'
       OR COALESCE(owner_name, '') ~* '^(CRUD_|scan_)'
);

DELETE FROM public.hr_documents
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR COALESCE(file_name, '') = 'e2e_hr_policy.txt'
   OR COALESCE(document_name, '') ~* '^(E2E|scan_|CRUD_)'
   OR COALESCE(owner_name, '') ~* '^(CRUD_|scan_)';

DELETE FROM public.hr_document_categories
WHERE COALESCE(code, '') ~* '^(SCN_|CRUD_|SCAN_)'
   OR COALESCE(name, '') ~* '^(scan_|CRUD_)';

DELETE FROM public.hr_training_activity
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR to_jsonb(hr_training_activity)::text ~* '(scan_|CRUD_|E2E)';

DELETE FROM public.hr_training_skill_gaps
WHERE COALESCE(topic, '') ~* '^(scan_|CRUD_)'
   OR COALESCE(department, '') ~* '^(scan_|CRUD_)';

DELETE FROM public.hr_recruitment_jobs
WHERE COALESCE(title, '') ~* '^(scan_|CRUD_|E2E )'
   OR COALESCE(department, '') ~* '^(scan_|CRUD_)';

DELETE FROM public.hr_employees
WHERE COALESCE(email, '') NOT IN ('owner@shamiit.com', 'ops@shamiit.com')
  AND (
    COALESCE(email, '') ~* '(@example\.|@shamiit\.test|^scan_|^crud_)'
    OR COALESCE(full_name, '') ~* '^(scan_|CRUD_|CI E2E)'
  );

DELETE FROM public.user_documents
WHERE COALESCE(title, '') ~* '^(CRUD_|scan_)';

DELETE FROM public.bulk_operation_audit_logs
WHERE operation_id IN (
    SELECT id FROM public.bulk_operations
    WHERE COALESCE(name, '') ~* '^(scan_|CRUD_|E2E)'
)
   OR COALESCE(metadata::text, '') ~* '(BLK-20261216-|scan_|CRUD_)';

DELETE FROM public.bulk_operations
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR COALESCE(name, '') ~* '^(scan_|CRUD_|E2E)';

DELETE FROM public.bulk_operation_templates
WHERE COALESCE(icon, '') ~* '^(scan_|CRUD_)'
   OR to_jsonb(bulk_operation_templates)::text ~* '(scan_|CRUD_)';

DELETE FROM public.safety_drills
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR COALESCE(title, '') ~* '^(scan_|CRUD_|E2E)';

DELETE FROM public.campus_utility_readings
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR COALESCE(notes, '') ~* '^(scan_|CRUD_)'
   OR COALESCE(location, '') ~* '^(scan_|CRUD_)';

DELETE FROM public.campus_energy_meters
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR COALESCE(room_name, '') ~* '^(scan_|CRUD_)';

DELETE FROM public.campus_energy_reports
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR to_jsonb(campus_energy_reports)::text ~* '(scan_|CRUD_|a6844ea1-eead-48fa-8da7-1234952327f7|4512127f-7d31-42f2-ad76-0d5280773fa1)';

DELETE FROM public.campus_energy_tariffs
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR COALESCE(tariff_name, '') ~* '^(scan_|CRUD_)';

DELETE FROM public.maintenance_vendors
WHERE COALESCE(email, '') ~* '(@example\.|^crud_|^scan_)'
   OR COALESCE(notes, '') ~* '^(CRUD_|scan_)';

DELETE FROM public.space_booking_recurring_series
WHERE COALESCE(title, '') ~* '^(CRUD_|scan_)';

DELETE FROM public.campuses
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR COALESCE(name, '') ~* '^(scan_|CRUD_|E2E)';

DELETE FROM public.device_scene_executions
WHERE scene_id IN (
    SELECT id FROM public.device_scenes
    WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
       OR COALESCE(code, '') ~* '^(SCN_|CRUD_|SCAN_)'
       OR COALESCE(name, '') ~* '^(scan_|CRUD_)'
)
   OR to_jsonb(device_scene_executions)::text ~* '(scan_|CRUD_)';

DELETE FROM public.device_scenes
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR COALESCE(code, '') ~* '^(SCN_|CRUD_|SCAN_)'
   OR COALESCE(name, '') ~* '^(scan_|CRUD_)';

DELETE FROM public.device_health_rules
WHERE COALESCE(rule_code, '') ~* '^(SCN_|CRUD_|SCAN_)'
   OR COALESCE(rule_name, '') ~* '^(scan_|CRUD_)';

DELETE FROM public.xp_appeals
WHERE COALESCE(reason, '') ~* '^(scan_|CRUD_)'
   OR COALESCE(entity_type, '') ~* '^(scan_|CRUD_)';

DELETE FROM public.xp_rules
WHERE COALESCE(rule_code, '') ~* '^(SCN_|CRUD_|SCAN_)';

DELETE FROM public.xp_levels
WHERE COALESCE(level_name, '') ~* '^(scan_|CRUD_)'
   OR benefits::text ~* '(scan_|CRUD_)';

DELETE FROM public.xp_rewards
WHERE COALESCE(title, '') ~* '^(scan_|CRUD_)';

DELETE FROM public.achievements
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR COALESCE(name, '') ~* '^(scan_|CRUD_)';

DELETE FROM public.student_learning_bookmarks
WHERE COALESCE(title, '') ~* '^(scan_|CRUD_)';

DELETE FROM public.notice_categories
WHERE COALESCE(code, '') ~* '^(SCN_|CRUD_|SCAN_)'
   OR COALESCE(name, '') ~* '^(scan_|CRUD_)';

DELETE FROM public.live_class_comments
WHERE live_class_id IN (
    SELECT id FROM public.live_classes
    WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
       OR COALESCE(title, '') ~* '^(Local Master|Authorize Join|Live Class Session|scan_|CRUD_|E2E)'
)
   OR institute_id IN (SELECT id FROM _tmp_synth_institutes);

DELETE FROM public.live_class_participants
WHERE live_class_id IN (
    SELECT id FROM public.live_classes
    WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
       OR COALESCE(title, '') ~* '^(Local Master|Authorize Join|Live Class Session|scan_|CRUD_|E2E)'
);

DELETE FROM public.live_class_recording_events
WHERE recording_id IN (
    SELECT id FROM public.live_class_recordings
    WHERE live_class_id IN (
        SELECT id FROM public.live_classes
        WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
           OR COALESCE(title, '') ~* '^(Local Master|Authorize Join|Live Class Session|scan_|CRUD_|E2E)'
    )
);

DELETE FROM public.live_class_recordings
WHERE live_class_id IN (
    SELECT id FROM public.live_classes
    WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
       OR COALESCE(title, '') ~* '^(Local Master|Authorize Join|Live Class Session|scan_|CRUD_|E2E)'
);

DELETE FROM public.whiteboard_audit_logs
WHERE whiteboard_id IN (
    SELECT id FROM public.live_class_whiteboards
    WHERE session_id IN (
        SELECT id FROM public.live_classes
        WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
           OR COALESCE(title, '') ~* '^(Local Master|Authorize Join|Live Class Session|scan_|CRUD_|E2E)'
    )
    OR (title = 'New Class Whiteboard' AND session_id IS NULL)
    OR institute_id IN (SELECT id FROM _tmp_synth_institutes)
    OR COALESCE(title, '') ~* '^(scan_|CRUD_|E2E)'
)
   OR institute_id IN (SELECT id FROM _tmp_synth_institutes);

DELETE FROM public.whiteboard_objects
WHERE whiteboard_id IN (
    SELECT id FROM public.live_class_whiteboards
    WHERE session_id IN (
        SELECT id FROM public.live_classes
        WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
           OR COALESCE(title, '') ~* '^(Local Master|Authorize Join|Live Class Session|scan_|CRUD_|E2E)'
    )
    OR (title = 'New Class Whiteboard' AND session_id IS NULL)
    OR institute_id IN (SELECT id FROM _tmp_synth_institutes)
    OR COALESCE(title, '') ~* '^(scan_|CRUD_|E2E)'
)
   OR institute_id IN (SELECT id FROM _tmp_synth_institutes);

DELETE FROM public.whiteboard_pages
WHERE whiteboard_id IN (
    SELECT id FROM public.live_class_whiteboards
    WHERE session_id IN (
        SELECT id FROM public.live_classes
        WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
           OR COALESCE(title, '') ~* '^(Local Master|Authorize Join|Live Class Session|scan_|CRUD_|E2E)'
    )
    OR (title = 'New Class Whiteboard' AND session_id IS NULL)
    OR institute_id IN (SELECT id FROM _tmp_synth_institutes)
    OR COALESCE(title, '') ~* '^(scan_|CRUD_|E2E)'
)
   OR institute_id IN (SELECT id FROM _tmp_synth_institutes);

DELETE FROM public.whiteboard_permissions
WHERE whiteboard_id IN (
    SELECT id FROM public.live_class_whiteboards
    WHERE session_id IN (
        SELECT id FROM public.live_classes
        WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
           OR COALESCE(title, '') ~* '^(Local Master|Authorize Join|Live Class Session|scan_|CRUD_|E2E)'
    )
    OR (title = 'New Class Whiteboard' AND session_id IS NULL)
    OR institute_id IN (SELECT id FROM _tmp_synth_institutes)
    OR COALESCE(title, '') ~* '^(scan_|CRUD_|E2E)'
)
   OR institute_id IN (SELECT id FROM _tmp_synth_institutes);

DELETE FROM public.whiteboard_snapshots
WHERE whiteboard_id IN (
    SELECT id FROM public.live_class_whiteboards
    WHERE session_id IN (
        SELECT id FROM public.live_classes
        WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
           OR COALESCE(title, '') ~* '^(Local Master|Authorize Join|Live Class Session|scan_|CRUD_|E2E)'
    )
    OR (title = 'New Class Whiteboard' AND session_id IS NULL)
    OR institute_id IN (SELECT id FROM _tmp_synth_institutes)
    OR COALESCE(title, '') ~* '^(scan_|CRUD_|E2E)'
)
   OR institute_id IN (SELECT id FROM _tmp_synth_institutes);

DELETE FROM public.whiteboard_versions
WHERE whiteboard_id IN (
    SELECT id FROM public.live_class_whiteboards
    WHERE session_id IN (
        SELECT id FROM public.live_classes
        WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
           OR COALESCE(title, '') ~* '^(Local Master|Authorize Join|Live Class Session|scan_|CRUD_|E2E)'
    )
    OR (title = 'New Class Whiteboard' AND session_id IS NULL)
    OR institute_id IN (SELECT id FROM _tmp_synth_institutes)
    OR COALESCE(title, '') ~* '^(scan_|CRUD_|E2E)'
)
   OR institute_id IN (SELECT id FROM _tmp_synth_institutes);

DELETE FROM public.live_class_whiteboards
WHERE session_id IN (
    SELECT id FROM public.live_classes
    WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
       OR COALESCE(title, '') ~* '^(Local Master|Authorize Join|Live Class Session|scan_|CRUD_|E2E)'
)
   OR (title = 'New Class Whiteboard' AND session_id IS NULL)
   OR institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR COALESCE(title, '') ~* '^(scan_|CRUD_|E2E)';

DELETE FROM public.live_classes
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR COALESCE(title, '') ~* '^(Local Master|Authorize Join|Live Class Session|scan_|CRUD_|E2E)'
   OR teacher_id IN (SELECT id FROM _tmp_synth_profiles);

DELETE FROM public.courses
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR COALESCE(title, '') IN ('Untitled Course')
   OR COALESCE(title, '') ~* '^(scan_|CRUD_|E2E)'
   OR teacher_id IN (SELECT id FROM _tmp_synth_profiles);

DELETE FROM public.notice_recipients
WHERE notice_id IN (
    SELECT id FROM public.notices
    WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
       OR COALESCE(title, '') ~* '^(Copy of )?(Sweep Notice|CRUD_|scan_|E2E)'
       OR author_id IN (SELECT id FROM _tmp_synth_profiles)
);

DELETE FROM public.notice_audit_logs
WHERE notice_id IN (
    SELECT id FROM public.notices
    WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
       OR COALESCE(title, '') ~* '^(Copy of )?(Sweep Notice|CRUD_|scan_|E2E)'
       OR author_id IN (SELECT id FROM _tmp_synth_profiles)
);

DELETE FROM public.notices
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR COALESCE(title, '') ~* '^(Copy of )?(Sweep Notice|CRUD_|scan_|E2E)'
   OR author_id IN (SELECT id FROM _tmp_synth_profiles);

DELETE FROM public.platform_system_alerts
WHERE (title = 'Platform Alert' AND COALESCE(message, '') = '' AND COALESCE(body, '') = '')
   OR COALESCE(title, '') ~* '^(scan_|CRUD_|E2E|Sweep|Reg Inc |New (Low|High|Medium|Critical|Urgent|Support) Ticket: .*RegTicket)'
   OR COALESCE(message, '') ~* '(RegTicket|Reg Inc |Platform Schedule \()'
   OR target_institute_id IN (SELECT id FROM _tmp_synth_institutes);

DELETE FROM public.data_access_requests
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR COALESCE(subject_email, '') ~* '(@example\.|^dpdp_|^scan_|^crud_)'
   OR (COALESCE(subject_email, '') = '' AND COALESCE(description, '') = '' AND COALESCE(request_code, '') ~ '^DPDP-');

DELETE FROM public.data_deletion_requests
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR COALESCE(reason, '') ~* '^(scan_|CRUD_|E2E)';

DELETE FROM public.institute_backup_archives
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR COALESCE(notes, '') ~* '^(scan_|CRUD_|E2E)'
   OR manifest_json::text ~* '(scan_|CRUD_|E2E)'
   OR COALESCE(destination_mode, '') ~* '^(scan_|CRUD_)';

DELETE FROM public.backup_records
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR to_jsonb(backup_records)::text ~* '(scan_|CRUD_|E2E)';

DELETE FROM public.maintenance_plans
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR COALESCE(title, '') ~* '^(RegPlan|scan_|CRUD_|E2E)';

DELETE FROM public.device_diagnostic_sessions
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR to_jsonb(device_diagnostic_sessions)::text ~* '(scan_|CRUD_|E2E)';

DELETE FROM public.device_automation_rules
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR to_jsonb(device_automation_rules)::text ~* '(scan_|CRUD_|E2E)';

DELETE FROM public.attendance_audit_logs
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR (action = 'UPDATE_SETTINGS' AND reason = 'Updated institute attendance rules')
   OR to_jsonb(attendance_audit_logs)::text ~* '(scan_|CRUD_|E2E)';

DELETE FROM public.leaderboard_xp_events
WHERE user_id IN (SELECT id FROM _tmp_synth_profiles)
   OR awarded_by IN (SELECT id FROM _tmp_synth_profiles)
   OR COALESCE(title, '') ~* '^(scan_|CRUD_|E2E)';

DELETE FROM public.xp_leaderboard_snapshots
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR recipient_id IN (SELECT id FROM _tmp_synth_profiles);

DELETE FROM public.enterprise_data_operations
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR COALESCE(file_name, '') IN ('device_registry_20261216.csv', 'uploaded_devices.xlsx')
   OR to_jsonb(enterprise_data_operations)::text ~* '(scan_|CRUD_|E2E)';

DELETE FROM public.enterprise_audit_reports
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR to_jsonb(enterprise_audit_reports)::text ~* '(scan_|CRUD_|E2E)';

DELETE FROM public.enterprise_scheduled_exports
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR (schedule_name = 'Custom Export Schedule' AND COALESCE(recipient_email, '') IN ('admin@edushamiit.edu', 'admin@shamiit.com'))
   OR to_jsonb(enterprise_scheduled_exports)::text ~* '(scan_|CRUD_|E2E)';

DELETE FROM public.enterprise_audit_retention_policies
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR (policy_name = 'Custom Retention Policy' AND COALESCE(category, '') = 'General')
   OR to_jsonb(enterprise_audit_retention_policies)::text ~* '(scan_|CRUD_|E2E)';

DELETE FROM public.enterprise_audit_logs
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR (action IN ('create', 'bulk_update') AND target_name IN ('LMS Entity', 'Bulk Selection'))
   OR to_jsonb(enterprise_audit_logs)::text ~* '(scan_|CRUD_|E2E)';

DELETE FROM public.ai_chat_messages
WHERE session_id IN (
    SELECT id FROM public.ai_chat_sessions
    WHERE user_id IN (SELECT id FROM _tmp_synth_profiles)
       OR user_id IN (SELECT id FROM _tmp_synth_platform_users)
       OR COALESCE(title, '') ~* '^(scan_|CRUD_|E2E|New Chat)'
)
   OR content ~* '^(Give me my partner summary|SHAMIIT Executive Summary \(Live DB\):)'
   OR NOT EXISTS (SELECT 1 FROM public.ai_chat_sessions s WHERE s.id = session_id);

DELETE FROM public.ai_chat_sessions
WHERE user_id IN (SELECT id FROM _tmp_synth_profiles)
   OR user_id IN (SELECT id FROM _tmp_synth_platform_users)
   OR COALESCE(title, '') ~* '^(scan_|CRUD_|E2E|New Chat)';

DELETE FROM public.platform_ai_messages
WHERE COALESCE(content, '') ~* '(scan_|CRUD_|E2E)'
   OR conversation_id IN (
       SELECT id FROM public.platform_ai_conversations
       WHERE platform_user_id IN (SELECT id FROM _tmp_synth_platform_users)
          OR COALESCE(title, '') ~* '^(scan_|CRUD_|E2E)'
   );

DELETE FROM public.platform_ai_conversations
WHERE platform_user_id IN (SELECT id FROM _tmp_synth_platform_users)
   OR COALESCE(title, '') ~* '^(scan_|CRUD_|E2E)';

DELETE FROM public.ai_conversations
WHERE COALESCE(title, '') ~* '^(scan_|CRUD_|E2E)'
   OR institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR user_id IN (SELECT id FROM _tmp_synth_profiles)
   OR user_id IN (SELECT id FROM _tmp_synth_platform_users);

DELETE FROM public.schedules
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR COALESCE(title, '') ~* '^(Live Class Session|Local Master|scan_|CRUD_|E2E)'
   OR to_jsonb(schedules)::text ~* '(scan_|CRUD_|E2E)';

-- -----------------------------------------------------------------------------
-- 9. Purge Remaining Synthetic NO-ACTION Child Rows of Institutes & Profiles
-- -----------------------------------------------------------------------------
DELETE FROM public.user_settings
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR user_id IN (SELECT id FROM _tmp_synth_profiles)
   OR user_id IN (SELECT id FROM _tmp_synth_master_users)
   OR user_id IN (SELECT id FROM _tmp_synth_platform_users);

DELETE FROM public.notification_read_receipts
WHERE notification_id IN (
    SELECT n.id FROM public.notifications n
    WHERE n.institute_id IN (SELECT id FROM _tmp_synth_institutes)
       OR n.user_id IN (SELECT id FROM _tmp_synth_profiles)
       OR n.user_id IN (SELECT id FROM _tmp_synth_platform_users)
       OR COALESCE((n.metadata ->> '_e2e_test')::boolean, FALSE) = TRUE
       OR COALESCE(n.title, '') ~* '^(scan_|CRUD_|E2E |Sweep )'
       OR COALESCE(n.message, '') ~* '(RegTicket|Reg Inc |RegPlan|bot-qa\.test|shamiit-qa\.local|@bot\.local|@shamiit\.test|@example\.)'
       OR COALESCE(n.title, '') = 'Platform Calendar Event: Platform Schedule'
       OR COALESCE(n.message, '') ~* '^Platform Schedule \('
       OR (COALESCE(n.reference_type, '') = 'it_support_ticket' AND n.reference_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.it_support_tickets t WHERE t.id = n.reference_id))
       OR (COALESCE(n.reference_type, '') = 'breach_incident' AND n.reference_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.data_breach_incidents b WHERE b.id = n.reference_id))
       OR (COALESCE(n.reference_type, '') = 'platform_calendar_event' AND n.reference_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.platform_calendar_events e WHERE e.id = n.reference_id))
       OR (COALESCE(n.reference_type, '') = 'platform_work_item' AND n.reference_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.platform_work_items w WHERE w.id = n.reference_id))
       OR (COALESCE(n.reference_type, '') = 'work_item' AND n.reference_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.work_items w WHERE w.id = n.reference_id))
       OR to_jsonb(n)::text ~* '(scan_|CRUD_|E2E |RegTicket|Reg Inc |@bot-qa\.test|@shamiit-qa\.local)'
);

DELETE FROM public.notifications n
WHERE n.institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR n.user_id IN (SELECT id FROM _tmp_synth_profiles)
   OR n.user_id IN (SELECT id FROM _tmp_synth_platform_users)
   OR COALESCE((n.metadata ->> '_e2e_test')::boolean, FALSE) = TRUE
   OR COALESCE(n.title, '') ~* '^(scan_|CRUD_|E2E |Sweep )'
   OR COALESCE(n.message, '') ~* '(RegTicket|Reg Inc |RegPlan|bot-qa\.test|shamiit-qa\.local|@bot\.local|@shamiit\.test|@example\.)'
   OR COALESCE(n.title, '') = 'Platform Calendar Event: Platform Schedule'
   OR COALESCE(n.message, '') ~* '^Platform Schedule \('
   OR (COALESCE(n.reference_type, '') = 'it_support_ticket' AND n.reference_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.it_support_tickets t WHERE t.id = n.reference_id))
   OR (COALESCE(n.reference_type, '') = 'breach_incident' AND n.reference_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.data_breach_incidents b WHERE b.id = n.reference_id))
   OR (COALESCE(n.reference_type, '') = 'platform_calendar_event' AND n.reference_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.platform_calendar_events e WHERE e.id = n.reference_id))
   OR (COALESCE(n.reference_type, '') = 'platform_work_item' AND n.reference_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.platform_work_items w WHERE w.id = n.reference_id))
   OR (COALESCE(n.reference_type, '') = 'work_item' AND n.reference_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.work_items w WHERE w.id = n.reference_id))
   OR to_jsonb(n)::text ~* '(scan_|CRUD_|E2E |RegTicket|Reg Inc |@bot-qa\.test|@shamiit-qa\.local)';

DELETE FROM public.hr_document_activity
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR to_jsonb(hr_document_activity)::text ~* '(scan_|CRUD_|chrome_e2e_test|chrome e2e test|E2E)';

DELETE FROM public.messages
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR receiver_id IN (SELECT id FROM _tmp_synth_profiles);

DELETE FROM public.documents
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes);

DELETE FROM public.events
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes);

DELETE FROM public.attendance
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR student_id IN (SELECT id FROM _tmp_synth_profiles);

DELETE FROM public.fees
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR student_id IN (SELECT id FROM _tmp_synth_profiles);

DELETE FROM public.homework
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR teacher_id IN (SELECT id FROM _tmp_synth_profiles);

DELETE FROM public.exams
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes);

DELETE FROM public.results
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR student_id IN (SELECT id FROM _tmp_synth_profiles);

DELETE FROM public.salary
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR teacher_id IN (SELECT id FROM _tmp_synth_profiles);

DELETE FROM public.study_materials
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR teacher_id IN (SELECT id FROM _tmp_synth_profiles);

DELETE FROM public.subjects
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR teacher_id IN (SELECT id FROM _tmp_synth_profiles);

DELETE FROM public.timetable
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR teacher_id IN (SELECT id FROM _tmp_synth_profiles);

DELETE FROM public.leave_applications
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes);

DELETE FROM public.student_achievements
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes);

DELETE FROM public.knowledge_base
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes);

DELETE FROM public.password_resets
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes);

DELETE FROM public.payments
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR student_id IN (SELECT id FROM _tmp_synth_profiles);

DELETE FROM public.vehicle_trips
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes);

DELETE FROM public.vehicles
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes);

DELETE FROM public.transport_routes
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes);

DELETE FROM public.iot_control_log
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes);

DELETE FROM public.iot_device_states
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes);

DELETE FROM public.iot_scheduled_actions
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes);

DELETE FROM public.iot_devices
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes);

-- -----------------------------------------------------------------------------
-- 10. Purge Synthetic Partner & Institute Satellite Tables + Parent Orgs/Tenants
-- -----------------------------------------------------------------------------
DELETE FROM public.subscription_events
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes);

DELETE FROM public.partner_subscriptions
WHERE partner_id IN (SELECT id FROM _tmp_synth_partners);

DELETE FROM public.partner_invitations
WHERE partner_id IN (SELECT id FROM _tmp_synth_partners)
   OR COALESCE(email, '') ~* '(@example\.|@zenith-test\.|@partner-e2e\.|@shamiit\.test|@shamiit\.internal|@zenithcampus\.org|@shamiitpartners\.in|^crud_|^scan_)';

DELETE FROM public.partner_domains
WHERE partner_id IN (SELECT id FROM _tmp_synth_partners)
   OR COALESCE(domain, '') ~* '(\.example\.org|\.edushamiit\.in|^partners\.[0-9a-f]{4,}\.org$|^del-[0-9a-f]+\.|^(scan_|crud_))';

DELETE FROM public.partner_invoices
WHERE partner_id IN (SELECT id FROM _tmp_synth_partners);

DELETE FROM public.partner_telemetry_logs
WHERE partner_id IN (SELECT id FROM _tmp_synth_partners);

DELETE FROM public.institute_subscriptions
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes);

DELETE FROM public.institute_domains
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR COALESCE(domain, '') ~* '(\.example\.org|\.edushamiit\.in|^partners\.[0-9a-f]{4,}\.org$|^del-[0-9a-f]+\.|^(scan_|crud_))';

DELETE FROM public.institute_admin_invitations
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR COALESCE(email, '') ~* '(@example\.|@zenith-test\.|@partner-e2e\.|@shamiit\.test|@shamiit\.internal|@zenithcampus\.org|@shamiitpartners\.in|^crud_|^scan_)';

DELETE FROM public.institute_storage_usage
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes);

-- Dynamic FK safety net: remove any remaining child rows pointing at synthetic
-- institutes, master_partners, or central_organizations before deleting parents.
DO $$
DECLARE
    rec RECORD;
BEGIN
    FOR rec IN
        SELECT
            conrelid::regclass AS child_tbl,
            a.attname AS col_name,
            confrelid::regclass AS parent_tbl
        FROM pg_constraint c
        JOIN pg_attribute a ON a.attrelid = c.conrelid AND a.attnum = ANY(c.conkey)
        WHERE c.contype = 'f'
          AND array_length(c.conkey, 1) = 1
          AND c.confrelid IN (
              'public.institutes'::regclass,
              'public.master_partners'::regclass,
              'public.central_organizations'::regclass
          )
          AND c.conrelid NOT IN (
              'public.institutes'::regclass,
              'public.master_partners'::regclass,
              'public.central_organizations'::regclass
          )
    LOOP
        IF rec.parent_tbl = 'public.institutes'::regclass THEN
            EXECUTE format('DELETE FROM %s WHERE %I IN (SELECT id FROM _tmp_synth_institutes);', rec.child_tbl, rec.col_name);
        ELSIF rec.parent_tbl = 'public.master_partners'::regclass THEN
            EXECUTE format('DELETE FROM %s WHERE %I IN (SELECT id FROM _tmp_synth_partners);', rec.child_tbl, rec.col_name);
        ELSIF rec.parent_tbl = 'public.central_organizations'::regclass THEN
            EXECUTE format('DELETE FROM %s WHERE %I IN (SELECT id FROM _tmp_synth_central_orgs);', rec.child_tbl, rec.col_name);
        END IF;
    END LOOP;
END $$;

DELETE FROM public.master_partners
WHERE id IN (SELECT id FROM _tmp_synth_partners);

DELETE FROM public.profiles
WHERE id IN (SELECT id FROM _tmp_synth_profiles);

DELETE FROM public.audit_logs
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR user_id IN (SELECT id FROM _tmp_synth_profiles)
   OR COALESCE(user_agent, '') = 'testclient'
   OR to_jsonb(audit_logs)::text ~* '(scan_|CRUD_|CI E2E|chrome_e2e|chrome e2e|Sweep Notice|Zenith Test|Bulk Test|Flex P[0-9]|Horizon Academy|Stranger Org|Deletable Partner|@example\.|@zenith-test\.|@partner-e2e\.|@shamiit\.test|@shamiit\.internal)';

DELETE FROM public.institutes
WHERE id IN (SELECT id FROM _tmp_synth_institutes);

DELETE FROM public.central_organizations
WHERE id IN (SELECT id FROM _tmp_synth_central_orgs);

DELETE FROM public.central_identities
WHERE id IN (SELECT id FROM _tmp_synth_identities);

-- -----------------------------------------------------------------------------
-- 11. Purge Synthetic Users, Auth Accounts, Sessions & Mutable Test Logs
-- -----------------------------------------------------------------------------
DELETE FROM public.platform_admin_sessions
WHERE platform_user_id IN (SELECT id FROM _tmp_synth_platform_users)
   OR COALESCE(ip_address::text, '') = '127.0.0.1';

DELETE FROM public.platform_login_history
WHERE platform_user_id IN (SELECT id FROM _tmp_synth_platform_users)
   OR COALESCE(email, '') ~* '(@example\.|@zenith-test\.|@partner-e2e\.|@shamiit\.test|@shamiit\.internal|^crud_|^scan_|^hubuser_|^partner_|^ci-)'
   OR COALESCE(ip_address::text, '') = '127.0.0.1'
   OR COALESCE(user_agent, '') = 'testclient';

DELETE FROM public.master_sessions
WHERE user_id IN (SELECT id FROM _tmp_synth_master_users)
   OR COALESCE(ip_address::text, '') = '127.0.0.1'
   OR COALESCE(user_agent, '') = 'testclient';

DELETE FROM public.master_login_history
WHERE user_id IN (SELECT id FROM _tmp_synth_master_users)
   OR COALESCE(email, '') ~* '(@example\.|@zenith-test\.|@partner-e2e\.|@shamiit\.test|@shamiit\.internal|^crud_|^scan_|^hubuser_|^partner_|^ci-)'
   OR COALESCE(ip_address::text, '') = '127.0.0.1'
   OR COALESCE(user_agent, '') = 'testclient';

DELETE FROM public.platform_auth_otps
WHERE COALESCE(email, '') ~* '(@example\.|@zenith-test\.|@partner-e2e\.|@shamiit\.test|@shamiit\.internal|^crud_|^scan_|^ci-)'
   OR user_id IN (SELECT id FROM _tmp_synth_platform_users);

DELETE FROM public.platform_users
WHERE id IN (SELECT id FROM _tmp_synth_platform_users);

DELETE FROM public.master_users
WHERE id IN (SELECT id FROM _tmp_synth_master_users);

DELETE FROM auth.identities
WHERE user_id IN (SELECT id FROM _tmp_synth_auth_users);

DELETE FROM auth.users
WHERE id IN (SELECT id FROM _tmp_synth_auth_users);

DELETE FROM public.api_request_logs
WHERE COALESCE(ip_address::text, '') = '127.0.0.1'
   OR user_id IN (SELECT id FROM _tmp_synth_platform_users)
   OR user_id IN (SELECT id FROM _tmp_synth_master_users)
   OR COALESCE(path, '') ~* '(scan_|crud_|ci-e2e)';

DELETE FROM public.master_audit_logs
WHERE actor_id IN (SELECT id FROM _tmp_synth_master_users)
   OR COALESCE(actor_email, '') ~* '(@example\.|@zenith-test\.|@partner-e2e\.|@shamiit\.test|@shamiit\.internal|@zenithcampus\.org|@shamiitpartners\.in|^crud_|^scan_|^bulk\.|^hubuser_|^partner_|^shared-plat-|^ci-)'
   OR COALESCE(ip_address::text, '') = '127.0.0.1'
   OR COALESCE(metadata::text, '') ~* '(scan_|CRUD_|E2E |Zenith Test|Bulk Test|Flex P[0-9]|Horizon Academy|Stranger Org|Deletable Partner)';

DO $$
DECLARE
    v_app_ids UUID[];
BEGIN
    IF to_regclass('public.partner_applications') IS NOT NULL THEN
        SELECT ARRAY(
            SELECT id FROM public.partner_applications
            WHERE COALESCE(email, '') ~* '(@shamiit\.invalid$|@shamiit\.test$|@shamiit\.internal$|^qa-live-e2e@|@example\.com$)'
               OR COALESCE(full_name, '') ~* '^(Partial Partner |SelfFunded Partner |E2E )'
        ) INTO v_app_ids;
        IF array_length(v_app_ids, 1) IS NOT NULL THEN
            DELETE FROM public.partner_payment_events WHERE payment_id IN (SELECT id FROM public.partner_payments WHERE application_id = ANY(v_app_ids));
            DELETE FROM public.partner_payments WHERE application_id = ANY(v_app_ids);
            DELETE FROM public.partner_loan_reviews WHERE loan_application_id IN (SELECT id FROM public.partner_loan_applications WHERE application_id = ANY(v_app_ids));
            DELETE FROM public.partner_loan_applications WHERE application_id = ANY(v_app_ids);
            DELETE FROM public.partner_documents WHERE application_id = ANY(v_app_ids);
            DELETE FROM public.partner_kyc_records WHERE application_id = ANY(v_app_ids);
            DELETE FROM public.partner_onboarding_otps WHERE application_id = ANY(v_app_ids);
            DELETE FROM public.partner_status_history WHERE application_id = ANY(v_app_ids);
            DELETE FROM public.partner_zone_assignments WHERE application_id = ANY(v_app_ids);
            DELETE FROM public.partner_licenses WHERE application_id = ANY(v_app_ids);
            IF to_regclass('public.partner_provisioning_outbox') IS NOT NULL THEN
                DELETE FROM public.partner_provisioning_outbox WHERE application_id = ANY(v_app_ids);
            END IF;
            DELETE FROM public.partner_applications WHERE id = ANY(v_app_ids);
        END IF;
    END IF;
END $$;

COMMIT;
