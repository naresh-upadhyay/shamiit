-- =============================================================================
-- Migration 044: Purge Synthetic E2E / Security-Scan Test Data & Repair Owner Profile
-- =============================================================================
-- Safely removes synthetic test records created by automated endpoint sweeps,
-- E2E test suites, security scanners, and QA scripts without affecting any
-- legitimate production tenants, CMS pages, system roles, lookups, or the
-- SHAMIIT-HQ / owner@shamiit.com / ops@shamiit.com records.
--
-- Note: public.platform_audit_logs is intentionally immutable (enforced by
-- trg_immutable_platform_audit_logs) and is left untouched.
--
-- Idempotent and safe to run on both local and production databases.
-- =============================================================================

BEGIN;

-- -----------------------------------------------------------------------------
-- 1. Repair owner@shamiit.com and ops@shamiit.com if corrupted by CRUD scans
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

UPDATE public.platform_users
SET full_name = 'Aarav Verma', updated_at = NOW()
WHERE email = 'ops@shamiit.com' AND COALESCE(full_name, '') ~* '^(CRUD_|scan_)';

UPDATE public.master_users
SET full_name = 'Aarav Verma', updated_at = NOW()
WHERE email = 'ops@shamiit.com' AND COALESCE(full_name, '') ~* '^(CRUD_|scan_)';

-- -----------------------------------------------------------------------------
-- 2. Snapshot exact synthetic entity IDs into temp tables for FK-safe cleanup
-- -----------------------------------------------------------------------------
CREATE TEMP TABLE _tmp_synth_institutes ON COMMIT DROP AS
SELECT id
FROM public.institutes
WHERE id <> '00000000-0000-0000-0000-000000000001'
  AND (
    COALESCE(name, '') ~* '^(Deletable Partner|Zenith Test|Shared Partner|Bulk Test|Flex P[0-9]|QA |Reclaim |Hub Partner|Hub Institute|E2E |Sweep |Horizon Academy|scan_|Compat|AuditTest|Smoke|Test |CRUD_|Stranger Org|Org [0-9a-f]{8}$|Dup$|EduSHAMIIT International Institute|Apex |Verify)'
    OR COALESCE(institute_code, '') ~* '^(CHI-|STR-|PRT-[A-F0-9]{4}|SW[AB]|SCH-[0-9A-F]{6}|QA[0-9A-F]{6}|RX|RY|OB|FP[1-4]|DEL-|CRUD|ORG-[A-F0-9]{6})'
    OR COALESCE(owner_email, '') ~* '(@example\.|@zenith-test\.|@partner-e2e\.|@shamiit\.test|@zenithcampus\.org|@shamiitpartners\.in|^crud_|^scan_|^bulk\.|^inq_|^shared-plat-)'
    OR COALESCE(custom_domain, '') ~* '(\.example\.org|\.edushamiit\.in|^partners\.[0-9a-f]{4}\.org$)'
  );

CREATE TEMP TABLE _tmp_synth_partners ON COMMIT DROP AS
SELECT id
FROM public.master_partners
WHERE id <> '00000000-0000-0000-0000-000000000001'
  AND (
    id IN (SELECT id FROM _tmp_synth_institutes)
    OR COALESCE(company_name, '') ~* '^(Deletable Partner|Zenith Test|Shared Partner|Bulk Test|Flex P[0-9]|QA |Reclaim |Hub Partner|Hub Institute|E2E |Sweep |Horizon Academy|scan_|Compat|AuditTest|Smoke|Test |CRUD_|Stranger Org|Org [0-9a-f]{8}$|Dup$|EduSHAMIIT International Institute|Apex |Verify)'
    OR COALESCE(partner_code, '') ~* '^(CHI-|STR-|PRT-[A-F0-9]{4}|SW[AB]|SCH-[0-9A-F]{6}|QA[0-9A-F]{6}|RX|RY|OB|FP[1-4]|DEL-|CRUD|ORG-[A-F0-9]{6})'
    OR COALESCE(owner_email, '') ~* '(@example\.|@zenith-test\.|@partner-e2e\.|@shamiit\.test|@zenithcampus\.org|@shamiitpartners\.in|^crud_|^scan_|^bulk\.|^inq_|^shared-plat-)'
    OR COALESCE(primary_domain, '') ~* '(\.example\.org|\.edushamiit\.in|^partners\.[0-9a-f]{4}\.org$)'
  );

CREATE TEMP TABLE _tmp_synth_central_orgs ON COMMIT DROP AS
SELECT id
FROM public.central_organizations
WHERE id <> '00000000-0000-0000-0000-000000000001'
  AND (
    id IN (SELECT id FROM _tmp_synth_institutes)
    OR id IN (SELECT id FROM _tmp_synth_partners)
    OR COALESCE(name, '') ~* '^(Deletable Partner|Zenith Test|Shared Partner|Bulk Test|Flex P[0-9]|QA |Reclaim |Hub Partner|Hub Institute|E2E |Sweep |Horizon Academy|scan_|Compat|AuditTest|Smoke|Test |CRUD_|Stranger Org|Org [0-9a-f]{8}$|Dup$|EduSHAMIIT International Institute|Apex |Verify)'
    OR COALESCE(code, '') ~* '^(CHI-|STR-|PRT-[A-F0-9]{4}|SW[AB]|SCH-[0-9A-F]{6}|QA[0-9A-F]{6}|RX|RY|OB|FP[1-4]|DEL-|CRUD|ORG-[A-F0-9]{6})'
    OR COALESCE(owner_email, '') ~* '(@example\.|@zenith-test\.|@partner-e2e\.|@shamiit\.test|@zenithcampus\.org|@shamiitpartners\.in|^crud_|^scan_|^bulk\.|^inq_|^shared-plat-)'
  );

CREATE TEMP TABLE _tmp_synth_auth_users ON COMMIT DROP AS
SELECT id
FROM auth.users
WHERE COALESCE(email, '') NOT IN ('owner@shamiit.com', 'ops@shamiit.com')
  AND (
    COALESCE(email, '') ~* '(@example\.|@zenith-test\.|@partner-e2e\.|@shamiit\.test|@zenithcampus\.org|@shamiitpartners\.in|^crud_|^scan_|^bulk\.|^hubuser_|^partner_|^shared-plat-)'
    OR email = 'shamiitltd@gmail.com'
  );

CREATE TEMP TABLE _tmp_synth_platform_users ON COMMIT DROP AS
SELECT id
FROM public.platform_users
WHERE COALESCE(email, '') NOT IN ('owner@shamiit.com', 'ops@shamiit.com')
  AND (
    id IN (SELECT id FROM _tmp_synth_auth_users)
    OR COALESCE(email, '') ~* '(@example\.|@zenith-test\.|@partner-e2e\.|@shamiit\.test|@zenithcampus\.org|@shamiitpartners\.in|^crud_|^scan_|^bulk\.|^hubuser_|^partner_|^shared-plat-)'
    OR COALESCE(full_name, '') ~* '^(CRUD_|scan_|CI E2E|Activated Owner)'
  );

CREATE TEMP TABLE _tmp_synth_master_users ON COMMIT DROP AS
SELECT id
FROM public.master_users
WHERE COALESCE(email, '') NOT IN ('owner@shamiit.com', 'ops@shamiit.com')
  AND (
    id IN (SELECT id FROM _tmp_synth_auth_users)
    OR COALESCE(email, '') ~* '(@example\.|@zenith-test\.|@partner-e2e\.|@shamiit\.test|@zenithcampus\.org|@shamiitpartners\.in|^crud_|^scan_|^bulk\.|^hubuser_|^partner_|^shared-plat-)'
    OR COALESCE(full_name, '') ~* '^(CRUD_|scan_|CI E2E|Activated Owner)'
  );

CREATE TEMP TABLE _tmp_synth_profiles ON COMMIT DROP AS
SELECT id
FROM public.profiles
WHERE COALESCE(email, '') NOT IN ('owner@shamiit.com', 'ops@shamiit.com')
  AND (
    institute_id IN (SELECT id FROM _tmp_synth_institutes)
    OR COALESCE(email, '') ~* '(@example\.|@zenith-test\.|@partner-e2e\.|@shamiit\.test|@zenithcampus\.org|@shamiitpartners\.in|^crud_|^scan_|^bulk\.|^hubuser_|^partner_|^shared-plat-)'
    OR COALESCE(full_name, '') ~* '^(CRUD_|scan_|CI E2E|Activated Owner)'
  );

CREATE TEMP TABLE _tmp_synth_identities ON COMMIT DROP AS
SELECT id
FROM public.central_identities
WHERE COALESCE(email, '') NOT IN ('owner@shamiit.com', 'ops@shamiit.com')
  AND (
    id IN (SELECT id FROM _tmp_synth_profiles)
    OR id IN (SELECT id FROM _tmp_synth_platform_users)
    OR id IN (SELECT id FROM _tmp_synth_master_users)
    OR COALESCE(email, '') ~* '(@example\.|@zenith-test\.|@partner-e2e\.|@shamiit\.test|@zenithcampus\.org|@shamiitpartners\.in|^crud_|^scan_|^bulk\.|^hubuser_|^partner_|^shared-plat-)'
    OR email = 'shamiitltd@gmail.com'
    OR COALESCE(full_name, '') ~* '^(CRUD_|scan_|CI E2E|Activated Owner|Dr\. Rajesh Shami)'
  );

-- -----------------------------------------------------------------------------
-- 3. Purge Central Hub & Federation Synthetic Data
-- -----------------------------------------------------------------------------
DELETE FROM public.central_webhook_outbox
WHERE org_id IN (SELECT id FROM _tmp_synth_central_orgs)
   OR to_jsonb(central_webhook_outbox)::text ~* '(@example\.|@zenith-test\.|@partner-e2e\.|@shamiit\.test|scan_|crud_|hubuser_|Bulk Test|Flex P|Zenith|Horizon Academy|Stranger Org|shamiitltd@gmail\.com)';

DELETE FROM public.central_sessions
WHERE identity_id IN (SELECT id FROM _tmp_synth_identities)
   OR active_org_id IN (SELECT id FROM _tmp_synth_central_orgs)
   OR COALESCE(ip_address, '') = '127.0.0.1';

DELETE FROM public.central_identity_memberships
WHERE identity_id IN (SELECT id FROM _tmp_synth_identities)
   OR org_id IN (SELECT id FROM _tmp_synth_central_orgs);

DELETE FROM public.central_organization_domains
WHERE org_id IN (SELECT id FROM _tmp_synth_central_orgs)
   OR COALESCE(domain, '') ~* '(\.example\.org|\.edushamiit\.in|^partners\.[0-9a-f]{4}\.org$|^(scan_|crud_))';

-- -----------------------------------------------------------------------------
-- 4. Purge Payment, Banking & SMS Gateway Synthetic Data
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

DELETE FROM public.institute_upi_accounts
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR COALESCE(vpa, '') ~* '^(scan_|crud_|e2e)'
   OR COALESCE(display_name, '') ~* '^(scan_|crud_|e2e)';

DELETE FROM public.institute_bank_accounts
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR COALESCE(bank_name, '') ~* '^(scan_|crud_|e2e)'
   OR COALESCE(account_holder_name, '') ~* '^(scan_|crud_|e2e)';

DELETE FROM public.payment_bridge_devices
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR COALESCE(device_name, '') ~* '^(scan_|crud_|e2e)';

DELETE FROM public.sms_gateway_events
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR to_jsonb(sms_gateway_events)::text ~* '(scan_|crud_|SMS-HUB-[0-9a-f]{8}|example\.org)';

DELETE FROM public.sms_gateway_messages
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR to_jsonb(sms_gateway_messages)::text ~* '(scan_|crud_|Gateway Test Receiver)';

DELETE FROM public.sms_gateway_settings
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR COALESCE(server_url, '') ~* 'example\.org'
   OR COALESCE(preferred_sim_mode, '') ~* '^(CRUD_|scan_)';

DELETE FROM public.sms_gateway_devices
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR COALESCE(device_name, '') ~* '^(scan_|CRUD_|E2E)'
   OR (model = 'Android Device' AND COALESCE(manufacturer, '') = '' AND device_name = device_id::text);

-- -----------------------------------------------------------------------------
-- 5. Purge Communication Queue & Messaging Synthetic Data
-- -----------------------------------------------------------------------------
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
-- 6. Purge Live Chat, Inquiries, Support Tickets, Work Items, Calendars & Threads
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

DELETE FROM public.contact_queries
WHERE COALESCE(full_name, '') ~* '^(E2E|scan_|CRUD_|Sweep|Test)'
   OR COALESCE(email, '') ~* '(@example\.|^scan_|^crud_|^e2e|^inq_)'
   OR COALESCE(subject, '') ~* '^(E2E|scan_|CRUD_|Sweep)';

DELETE FROM public.support_tickets
WHERE partner_id IN (SELECT id FROM _tmp_synth_partners)
   OR COALESCE(requested_by_email, '') ~* '(@example\.|^scan_|^crud_|^e2e)'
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

DELETE FROM public.platform_work_items
WHERE COALESCE(title, '') ~* '^(Untitled Task|Sweep Task|scan_|CRUD_|E2E|HGERGGE)';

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
-- 7. Purge Vault, Lookup, Gateway, HR, Courses, Live Classes, Notices, Backups
-- -----------------------------------------------------------------------------
DELETE FROM public.platform_vault_secrets
WHERE COALESCE(secret_name, '') ~* '^(RESEND_KEY_[0-9a-f]{4}$|scan_|CRUD_|E2E)';

DELETE FROM public.encrypted_vault_secrets
WHERE COALESCE(secret_name, '') ~* '^(RESEND_KEY_[0-9a-f]{4}$|scan_|CRUD_|E2E)';

DELETE FROM public.platform_lookup_values
WHERE COALESCE(value_code, '') ~* '^(CRUD_|scan_|E2E)'
   OR COALESCE(value_name, '') ~* '^(CRUD_|scan_|E2E)';

DELETE FROM public.platform_lookup_keys
WHERE COALESCE(key_code, '') ~* '^(CRUD_|scan_|E2E)'
   OR COALESCE(key_name, '') ~* '^(CRUD_|scan_|E2E)';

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

DELETE FROM public.hr_training_activity
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR to_jsonb(hr_training_activity)::text ~* '(scan_|CRUD_|E2E)';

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
   OR COALESCE(title, '') ~* '^(scan_|CRUD_|E2E|Sweep)'
   OR target_institute_id IN (SELECT id FROM _tmp_synth_institutes);

DELETE FROM public.data_access_requests
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR COALESCE(subject_email, '') ~* '(@example\.|^dpdp_|^scan_|^crud_)'
   OR (COALESCE(subject_email, '') = '' AND COALESCE(description, '') = '' AND COALESCE(request_code, '') ~ '^DPDP-');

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

DELETE FROM public.ai_conversations
WHERE COALESCE(title, '') ~* '^(scan_|CRUD_|E2E)'
   OR user_id IN (SELECT id FROM _tmp_synth_profiles)
   OR user_id IN (SELECT id FROM _tmp_synth_platform_users);

DELETE FROM public.schedules
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR COALESCE(title, '') ~* '^(Live Class Session|Local Master|scan_|CRUD_|E2E)'
   OR to_jsonb(schedules)::text ~* '(scan_|CRUD_|E2E)';

-- -----------------------------------------------------------------------------
-- 8. Purge Remaining Synthetic NO-ACTION Child Rows of Institutes & Profiles
-- -----------------------------------------------------------------------------
DELETE FROM public.user_settings
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR user_id IN (SELECT id FROM _tmp_synth_profiles)
   OR user_id IN (SELECT id FROM _tmp_synth_master_users)
   OR user_id IN (SELECT id FROM _tmp_synth_platform_users);

DELETE FROM public.notifications
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes);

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

DELETE FROM public.achievements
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
-- 9. Purge Synthetic Partner & Institute Satellite Tables + Parent Orgs/Tenants
-- -----------------------------------------------------------------------------
DELETE FROM public.subscription_events
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes);

DELETE FROM public.partner_subscriptions
WHERE partner_id IN (SELECT id FROM _tmp_synth_partners);

DELETE FROM public.partner_invitations
WHERE partner_id IN (SELECT id FROM _tmp_synth_partners)
   OR COALESCE(email, '') ~* '(@example\.|@zenith-test\.|@partner-e2e\.|@shamiit\.test|@zenithcampus\.org|@shamiitpartners\.in|^crud_|^scan_)';

DELETE FROM public.partner_domains
WHERE partner_id IN (SELECT id FROM _tmp_synth_partners)
   OR COALESCE(domain, '') ~* '(\.example\.org|\.edushamiit\.in|^partners\.[0-9a-f]{4}\.org$|^(scan_|crud_))';

DELETE FROM public.partner_invoices
WHERE partner_id IN (SELECT id FROM _tmp_synth_partners);

DELETE FROM public.partner_telemetry_logs
WHERE partner_id IN (SELECT id FROM _tmp_synth_partners);

DELETE FROM public.institute_subscriptions
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes);

DELETE FROM public.institute_domains
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR COALESCE(domain, '') ~* '(\.example\.org|\.edushamiit\.in|^partners\.[0-9a-f]{4}\.org$|^(scan_|crud_))';

DELETE FROM public.institute_admin_invitations
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR COALESCE(email, '') ~* '(@example\.|@zenith-test\.|@partner-e2e\.|@shamiit\.test|@zenithcampus\.org|@shamiitpartners\.in|^crud_|^scan_)';

DELETE FROM public.institute_storage_usage
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes);

DELETE FROM public.master_partners
WHERE id IN (SELECT id FROM _tmp_synth_partners);

DELETE FROM public.profiles
WHERE id IN (SELECT id FROM _tmp_synth_profiles);

DELETE FROM public.audit_logs
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR user_id IN (SELECT id FROM _tmp_synth_profiles)
   OR COALESCE(user_agent, '') = 'testclient'
   OR to_jsonb(audit_logs)::text ~* '(scan_|CRUD_p1_|Sweep Notice|Zenith Test|Bulk Test|Flex P[0-9]|Horizon Academy|Stranger Org|Deletable Partner)';

DELETE FROM public.institutes
WHERE id IN (SELECT id FROM _tmp_synth_institutes);

DELETE FROM public.central_organizations
WHERE id IN (SELECT id FROM _tmp_synth_central_orgs);

DELETE FROM public.central_identities
WHERE id IN (SELECT id FROM _tmp_synth_identities);

-- -----------------------------------------------------------------------------
-- 10. Purge Synthetic Users, Auth Accounts, Sessions & Mutable Test Logs
-- -----------------------------------------------------------------------------
DELETE FROM public.platform_admin_sessions
WHERE platform_user_id IN (SELECT id FROM _tmp_synth_platform_users)
   OR COALESCE(ip_address::text, '') = '127.0.0.1';

DELETE FROM public.platform_login_history
WHERE platform_user_id IN (SELECT id FROM _tmp_synth_platform_users)
   OR COALESCE(email, '') ~* '(@example\.|@zenith-test\.|@partner-e2e\.|@shamiit\.test|^crud_|^scan_|^hubuser_|^partner_)'
   OR COALESCE(ip_address::text, '') = '127.0.0.1'
   OR COALESCE(user_agent, '') = 'testclient';

DELETE FROM public.master_sessions
WHERE user_id IN (SELECT id FROM _tmp_synth_master_users)
   OR COALESCE(ip_address::text, '') = '127.0.0.1'
   OR COALESCE(user_agent, '') = 'testclient';

DELETE FROM public.master_login_history
WHERE user_id IN (SELECT id FROM _tmp_synth_master_users)
   OR COALESCE(email, '') ~* '(@example\.|@zenith-test\.|@partner-e2e\.|@shamiit\.test|^crud_|^scan_|^hubuser_|^partner_)'
   OR COALESCE(ip_address::text, '') = '127.0.0.1'
   OR COALESCE(user_agent, '') = 'testclient';

DELETE FROM public.platform_auth_otps
WHERE COALESCE(email, '') ~* '(@example\.|@zenith-test\.|@partner-e2e\.|@shamiit\.test|^crud_|^scan_)'
   OR user_id IN (SELECT id FROM _tmp_synth_platform_users);

DELETE FROM public.platform_users
WHERE id IN (SELECT id FROM _tmp_synth_platform_users);

DELETE FROM public.master_users
WHERE id IN (SELECT id FROM _tmp_synth_master_users);

DO $$
BEGIN
    IF to_regclass('auth.identities') IS NOT NULL THEN
        DELETE FROM auth.identities
        WHERE user_id IN (SELECT id FROM _tmp_synth_auth_users);
    END IF;
END $$;

DELETE FROM auth.users
WHERE id IN (SELECT id FROM _tmp_synth_auth_users);

DELETE FROM public.api_request_logs
WHERE COALESCE(ip_address::text, '') = '127.0.0.1'
   OR user_id IN (SELECT id FROM _tmp_synth_platform_users)
   OR user_id IN (SELECT id FROM _tmp_synth_master_users)
   OR COALESCE(path, '') ~* '(scan_|crud_|ci-e2e)';

DELETE FROM public.master_audit_logs
WHERE actor_id IN (SELECT id FROM _tmp_synth_master_users)
   OR COALESCE(actor_email, '') ~* '(@example\.|@zenith-test\.|@partner-e2e\.|@shamiit\.test|@zenithcampus\.org|@shamiitpartners\.in|^crud_|^scan_|^bulk\.|^hubuser_|^partner_|^shared-plat-)'
   OR COALESCE(ip_address::text, '') = '127.0.0.1'
   OR COALESCE(metadata::text, '') ~* '(scan_|CRUD_p1_|E2E |Zenith Test|Bulk Test|Flex P[0-9]|Horizon Academy|Stranger Org|Deletable Partner)';

DELETE FROM public.audit_logs
WHERE institute_id IN (SELECT id FROM _tmp_synth_institutes)
   OR user_id IN (SELECT id FROM _tmp_synth_profiles)
   OR COALESCE(user_agent, '') = 'testclient'
   OR to_jsonb(audit_logs)::text ~* '(scan_|CRUD_p1_|Sweep Notice|Zenith Test|Bulk Test|Flex P[0-9]|Horizon Academy|Stranger Org|Deletable Partner)';

DELETE FROM public.platform_role_change_history
WHERE actor_id IN (SELECT id FROM _tmp_synth_platform_users);

COMMIT;
