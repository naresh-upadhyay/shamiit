-- ============================================================================
-- Migration 014: Unified Lookup Management SSOT + Company/Partner Seeds & Helpers
-- Description:
--   1. Seeds comprehensive SHAMIIT Company HQ, B2B Partner, Custom Domain,
--      Billing, Support Helpdesk, Audit Log, Vault, API Gateway, Compliance,
--      and Backup/Erasure lookup keys & values into `platform_lookup_keys` /
--      `platform_lookup_values` AND Corporate HQ `lookup_keys` / `lookup_values`.
--   2. Establishes bidirectional sync triggers between Corporate HQ `lookup_keys`/
--      `lookup_values` (managed via Lookup Management UI) and
--      `platform_lookup_keys`/`platform_lookup_values` (used by platform dropdowns).
--   3. Adds `fn_platform_soft_delete_school` for safe Partner offboarding/bulk delete.
-- ============================================================================

BEGIN;

CREATE OR REPLACE FUNCTION public._upsert_unified_lookup(
    p_key_code TEXT,
    p_key_name TEXT,
    p_description TEXT,
    p_values JSONB
)
RETURNS VOID
LANGUAGE plpgsql
AS $function$
DECLARE
    v_hq_id UUID := '00000000-0000-0000-0000-000000000001'::uuid;
    v_pk_id UUID;
    v_lk_id UUID;
    v_item JSONB;
    v_code TEXT;
    v_name TEXT;
    v_desc TEXT;
    v_sort INT;
    v_status TEXT;
BEGIN
    -- 1. Upsert into platform_lookup_keys
    INSERT INTO public.platform_lookup_keys (key_code, key_name, description, is_system, status, key_type)
    VALUES (UPPER(TRIM(p_key_code)), TRIM(p_key_name), p_description, TRUE, 'ACTIVE', 'SYSTEM')
    ON CONFLICT (key_code) DO UPDATE SET
        key_name = EXCLUDED.key_name,
        description = COALESCE(NULLIF(TRIM(EXCLUDED.description), ''), public.platform_lookup_keys.description),
        status = 'ACTIVE',
        deleted_at = NULL,
        updated_at = NOW()
    RETURNING id INTO v_pk_id;

    -- 2. Upsert into HQ lookup_keys (for LookupManagementScreen CRUD)
    SELECT id INTO v_lk_id
    FROM public.lookup_keys
    WHERE school_id = v_hq_id
      AND UPPER(key_code) = UPPER(TRIM(p_key_code))
      AND deleted_at IS NULL
    LIMIT 1;

    IF v_lk_id IS NULL THEN
        INSERT INTO public.lookup_keys (school_id, key_code, key_name, description, key_type, status)
        VALUES (v_hq_id, UPPER(TRIM(p_key_code)), TRIM(p_key_name), p_description, 'SYSTEM', 'ACTIVE')
        RETURNING id INTO v_lk_id;
    ELSE
        UPDATE public.lookup_keys
        SET key_name = TRIM(p_key_name),
            description = COALESCE(NULLIF(TRIM(p_description), ''), description),
            status = 'ACTIVE',
            updated_at = NOW()
        WHERE id = v_lk_id;
    END IF;

    -- 3. Upsert all seeded values into BOTH tables idempotently
    FOR v_item IN SELECT * FROM jsonb_array_elements(COALESCE(p_values, '[]'::jsonb)) LOOP
        v_code := TRIM(COALESCE(v_item->>'code', ''));
        v_name := TRIM(COALESCE(v_item->>'label', v_code));
        v_desc := NULLIF(TRIM(COALESCE(v_item->>'description', '')), '');
        v_sort := COALESCE((v_item->>'sort_order')::int, 10);
        v_status := UPPER(COALESCE(NULLIF(TRIM(v_item->>'status'), ''), 'ACTIVE'));
        IF v_code = '' THEN
            CONTINUE;
        END IF;

        INSERT INTO public.platform_lookup_values (lookup_key_id, value_code, value_name, description, sort_order, status)
        VALUES (v_pk_id, v_code, v_name, v_desc, v_sort, CASE WHEN v_status = 'INACTIVE' THEN 'INACTIVE' ELSE 'ACTIVE' END)
        ON CONFLICT (lookup_key_id, value_code) DO UPDATE SET
            value_name = EXCLUDED.value_name,
            description = COALESCE(EXCLUDED.description, public.platform_lookup_values.description),
            sort_order = EXCLUDED.sort_order,
            status = EXCLUDED.status,
            deleted_at = NULL,
            updated_at = NOW();

        IF EXISTS (
            SELECT 1 FROM public.lookup_values
            WHERE lookup_key_id = v_lk_id
              AND school_id = v_hq_id
              AND deleted_at IS NULL
              AND (value_code = v_code OR UPPER(TRIM(value_name)) = UPPER(TRIM(v_name)))
        ) THEN
            UPDATE public.lookup_values
            SET value_name = v_name,
                description = COALESCE(v_desc, description),
                sort_order = v_sort,
                status = CASE WHEN v_status = 'INACTIVE' THEN 'INACTIVE' ELSE 'ACTIVE' END,
                updated_at = NOW()
            WHERE id = (
                SELECT id FROM public.lookup_values
                WHERE lookup_key_id = v_lk_id
                  AND school_id = v_hq_id
                  AND deleted_at IS NULL
                  AND (value_code = v_code OR UPPER(TRIM(value_name)) = UPPER(TRIM(v_name)))
                LIMIT 1
            );
        ELSE
            INSERT INTO public.lookup_values (lookup_key_id, school_id, value_code, value_name, description, sort_order, status)
            VALUES (v_lk_id, v_hq_id, v_code, v_name, v_desc, v_sort, CASE WHEN v_status = 'INACTIVE' THEN 'INACTIVE' ELSE 'ACTIVE' END)
            ON CONFLICT DO NOTHING;
        END IF;
    END LOOP;
END;
$function$;

-- Seed & align all Company, B2B Partner, Domain, Billing, Support, Governance, and Infra lookup catalogs
SELECT public._upsert_unified_lookup(
    'PARTNER_REGION',
    'Partner Operating Region',
    'Primary geographical region & compliance zone assigned to B2B Partners.',
    '[
      {"code":"IN-NORTH","label":"India North (Delhi NCR / UP / UK)","sort_order":10},
      {"code":"IN-SOUTH","label":"India South (KA / TN / TS / KL)","sort_order":20},
      {"code":"IN-WEST","label":"India West (MH / GJ / RJ)","sort_order":30},
      {"code":"IN-EAST","label":"India East (WB / OD / AS)","sort_order":40},
      {"code":"IN-CENTRAL","label":"India Central (MP / CG)","sort_order":50},
      {"code":"MEA","label":"Middle East & Africa (UAE / KSA)","sort_order":60},
      {"code":"APAC","label":"Asia Pacific (SG / MY / ID)","sort_order":70},
      {"code":"GLOBAL","label":"Global Multi-Region","sort_order":80}
    ]'::jsonb
);

SELECT public._upsert_unified_lookup(
    'SCHOOL_STATUS',
    'Partner Tenant Lifecycle Status',
    'Operational & commercial status of Partner organizations.',
    '[
      {"code":"active","label":"Active","sort_order":10},
      {"code":"trial","label":"Trial","sort_order":20},
      {"code":"grace_period","label":"Grace Period","sort_order":30},
      {"code":"suspended","label":"Suspended","sort_order":40},
      {"code":"inactive","label":"Inactive","sort_order":50}
    ]'::jsonb
);

SELECT public._upsert_unified_lookup(
    'INSTITUTE_BOARD',
    'Partner Territory / Education Focus',
    'Territory and vertical focus tags for Partner onboarding.',
    '[
      {"code":"IN-NORTH","label":"India North (Multi-Board)","sort_order":10},
      {"code":"IN-SOUTH","label":"India South (Multi-Board)","sort_order":20},
      {"code":"IN-WEST","label":"India West (Multi-Board)","sort_order":30},
      {"code":"IN-EAST","label":"India East (Multi-Board)","sort_order":40},
      {"code":"CBSE","label":"CBSE Network Partner","sort_order":50},
      {"code":"ICSE","label":"ICSE / ISC Network Partner","sort_order":60},
      {"code":"IB","label":"IB / Cambridge International Partner","sort_order":70},
      {"code":"HIGHER_ED","label":"University & Higher-Ed Partner","sort_order":80}
    ]'::jsonb
);

SELECT public._upsert_unified_lookup(
    'DOMAIN_PORTAL_TYPE',
    'Custom Domain Portal Target',
    'Edge bundle target activated by custom domains.',
    '[
      {"code":"partner","label":"Partner Console","sort_order":10},
      {"code":"partners_console","label":"White-Label Partner Portal","sort_order":20}
    ]'::jsonb
);

SELECT public._upsert_unified_lookup(
    'DOMAIN_DNS_STATUS',
    'Custom Domain DNS Status',
    'DNS resolution & TXT ownership verification status.',
    '[
      {"code":"verified","label":"Verified","sort_order":10},
      {"code":"pending","label":"Pending","sort_order":20},
      {"code":"error","label":"Needs Fix","sort_order":30}
    ]'::jsonb
);

SELECT public._upsert_unified_lookup(
    'INVOICE_STATUS',
    'Partner Invoice Status',
    'Commercial settlement state for GST partner invoices.',
    '[
      {"code":"pending","label":"Pending","sort_order":10},
      {"code":"paid","label":"Paid","sort_order":20},
      {"code":"overdue","label":"Overdue","sort_order":30},
      {"code":"void","label":"Void","sort_order":40}
    ]'::jsonb
);

SELECT public._upsert_unified_lookup(
    'PAYMENT_GATEWAY',
    'Commercial Payment Mode',
    'Settlement rails supported for Partner subscriptions and manual reconciliation.',
    '[
      {"code":"razorpay","label":"Razorpay","sort_order":10},
      {"code":"stripe","label":"Stripe","sort_order":20},
      {"code":"neft_rtgs","label":"NEFT / RTGS Wire","sort_order":30},
      {"code":"upi","label":"Corporate UPI","sort_order":40}
    ]'::jsonb
);

SELECT public._upsert_unified_lookup(
    'SUPPORT_SESSION_STATUS',
    'Support Session Status',
    'State transitions for delegated Partner troubleshooting sessions.',
    '[
      {"code":"active","label":"Active","sort_order":10},
      {"code":"pending_approval","label":"Pending Approval","sort_order":20},
      {"code":"ended","label":"Ended","sort_order":30},
      {"code":"revoked","label":"Revoked","sort_order":40},
      {"code":"expired","label":"Expired","sort_order":50},
      {"code":"rejected","label":"Rejected","sort_order":60}
    ]'::jsonb
);

SELECT public._upsert_unified_lookup(
    'TICKET_CATEGORY',
    'Partner Helpdesk Category',
    'Support escalation categories for Partner & Infrastructure tickets.',
    '[
      {"code":"Partner Onboarding","label":"Partner Onboarding","sort_order":10},
      {"code":"Custom Domain & SSL","label":"Custom Domain & SSL","sort_order":20},
      {"code":"Quota & Licensing","label":"Quota & Licensing","sort_order":30},
      {"code":"Billing & RevShare","label":"Billing & RevShare","sort_order":40},
      {"code":"API & Webhooks","label":"API & Webhooks","sort_order":50},
      {"code":"LiveKit & Media","label":"LiveKit & Media","sort_order":60},
      {"code":"Security & RBAC","label":"Security & RBAC","sort_order":70},
      {"code":"Data & Backups","label":"Data & Backups","sort_order":80},
      {"code":"System","label":"System / Platform","sort_order":90}
    ]'::jsonb
);

SELECT public._upsert_unified_lookup(
    'ERASURE_SCOPE',
    'DPDP Erasure Scope',
    'Target boundary for cryptographic erasure and purge requests.',
    '[
      {"code":"full_tenant","label":"Full Partner Offboard Erasure","sort_order":10},
      {"code":"school_data","label":"Managed School Sub-Tenant Data","sort_order":20},
      {"code":"user_pii","label":"Single User / Staff PII","sort_order":30},
      {"code":"billing_logs","label":"Anonymize Commercial Logs","sort_order":40}
    ]'::jsonb
);

SELECT public._upsert_unified_lookup(
    'ERASURE_STATUS',
    'DPDP Erasure Workflow Status',
    'Approval & execution stage for deletion workflows.',
    '[
      {"code":"pending_review","label":"Pending Review","sort_order":10},
      {"code":"dependency_checked","label":"Dependencies Checked","sort_order":20},
      {"code":"legal_hold","label":"Legal Hold","sort_order":30},
      {"code":"executed","label":"Executed","sort_order":40},
      {"code":"rejected","label":"Rejected","sort_order":50}
    ]'::jsonb
);

SELECT public._upsert_unified_lookup(
    'AUDIT_EVENT_TYPE',
    'Audit Log Event Type',
    'Categorized security and administrative actions recorded in audit logs.',
    '[
      {"code":"Create","label":"Create","sort_order":10},
      {"code":"Update","label":"Update","sort_order":20},
      {"code":"Delete","label":"Delete","sort_order":30},
      {"code":"Bulk Update","label":"Bulk Update","sort_order":40},
      {"code":"Login","label":"Login","sort_order":50},
      {"code":"Login Failed","label":"Login Failed","sort_order":60},
      {"code":"Export","label":"Export","sort_order":70},
      {"code":"Permission Change","label":"Permission Change","sort_order":80},
      {"code":"DOMAIN_VERIFY","label":"Domain Verify","sort_order":90}
    ]'::jsonb
);

SELECT public._upsert_unified_lookup(
    'AUDIT_MODULE',
    'Audit Log System Module',
    'Company Control Plane module labels for audit log filtering.',
    '[
      {"code":"Partners","label":"Partners","sort_order":10},
      {"code":"Custom Domains","label":"Custom Domains","sort_order":20},
      {"code":"Billing & Plans","label":"Billing & Plans","sort_order":30},
      {"code":"Support Sessions","label":"Support Sessions","sort_order":40},
      {"code":"Users & RBAC","label":"Users & RBAC","sort_order":50},
      {"code":"Lookup Management","label":"Lookup Management","sort_order":60},
      {"code":"API Gateway","label":"API Gateway","sort_order":70},
      {"code":"Vault Secrets","label":"Vault Secrets","sort_order":80},
      {"code":"Compliance & DPDP","label":"Compliance & DPDP","sort_order":90},
      {"code":"System","label":"System","sort_order":100}
    ]'::jsonb
);

SELECT public._upsert_unified_lookup(
    'AUDIT_STATUS',
    'Audit Execution Status',
    'Outcome status of audited platform actions.',
    '[
      {"code":"Success","label":"Success","sort_order":10},
      {"code":"Failed","label":"Failed","sort_order":20}
    ]'::jsonb
);

SELECT public._upsert_unified_lookup(
    'VAULT_SCOPE',
    'Vault Secret Scope',
    'Isolation scope for encrypted platform & partner secrets.',
    '[
      {"code":"global","label":"Company Global","sort_order":10},
      {"code":"partner","label":"Partner Dedicated","sort_order":20},
      {"code":"infra","label":"Infrastructure & Edge","sort_order":30},
      {"code":"billing","label":"Billing & Webhooks","sort_order":40}
    ]'::jsonb
);

SELECT public._upsert_unified_lookup(
    'API_ENVIRONMENT',
    'API Gateway Environment',
    'Deployment tier tag for gateway route policies.',
    '[
      {"code":"production","label":"Production","sort_order":10},
      {"code":"staging","label":"Staging","sort_order":20},
      {"code":"sandbox","label":"Partner Sandbox","sort_order":30},
      {"code":"internal","label":"Internal Mesh","sort_order":40}
    ]'::jsonb
);

SELECT public._upsert_unified_lookup(
    'API_STATUS',
    'API Gateway Route Status',
    'Traffic policy state for registered gateway routes.',
    '[
      {"code":"Active","label":"Active","sort_order":10},
      {"code":"Disabled","label":"Disabled","sort_order":20},
      {"code":"Deprecated","label":"Deprecated","sort_order":30},
      {"code":"Rate Limited","label":"Rate Limited","sort_order":40}
    ]'::jsonb
);

SELECT public._upsert_unified_lookup(
    'ANNOUNCEMENT_AUDIENCE',
    'Announcement Target Audience',
    'Target recipients for SHAMIIT company & partner broadcasts.',
    '[
      {"code":"all_schools","label":"All Partners","sort_order":10},
      {"code":"selected_schools","label":"Selected Partners","sort_order":20},
      {"code":"internal_staff","label":"Company Team Staff","sort_order":30}
    ]'::jsonb
);

SELECT public._upsert_unified_lookup(
    'ANNOUNCEMENT_STATUS',
    'Announcement Lifecycle Status',
    'Publication workflow states for broadcasts.',
    '[
      {"code":"draft","label":"Draft","sort_order":10},
      {"code":"scheduled","label":"Scheduled","sort_order":20},
      {"code":"published","label":"Published","sort_order":30},
      {"code":"archived","label":"Archived","sort_order":40}
    ]'::jsonb
);

SELECT public._upsert_unified_lookup(
    'COMPANY_INQUIRY_TYPE',
    'Public Website Inquiry Type',
    'Service & partnership categories selectable on shamiit.com inquiry form.',
    '[
      {"code":"partnership","label":"EduSHAMIIT B2B Partner","sort_order":10},
      {"code":"software","label":"Custom Software / AI Project","sort_order":20},
      {"code":"enterprise","label":"Enterprise Cloud Deployment","sort_order":30},
      {"code":"demo","label":"Live Product Walkthrough","sort_order":40}
    ]'::jsonb
);

SELECT public._upsert_unified_lookup(
    'ANALYTICS_TIMEFRAME',
    'SaaS Analytics Timeframe',
    'Reporting window presets in days for revenue & usage analytics.',
    '[
      {"code":"7","label":"Last 7 Days","sort_order":10},
      {"code":"30","label":"Last 30 Days","sort_order":20},
      {"code":"90","label":"Last 90 Days","sort_order":30},
      {"code":"180","label":"Last 6 Months","sort_order":40},
      {"code":"365","label":"Last 12 Months","sort_order":50}
    ]'::jsonb
);

SELECT public._upsert_unified_lookup(
    'MODULE_CATEGORY',
    'Platform Module Category',
    'Functional groupings displayed in Partner Entitlements & Modules Catalog.',
    '[
      {"code":"Core","label":"Core Platform","sort_order":10},
      {"code":"Executive Hub","label":"Executive & AI Hub","sort_order":20},
      {"code":"Partner Operations","label":"Partner Operations","sort_order":30},
      {"code":"Finance & Operations","label":"Finance & Operations","sort_order":40},
      {"code":"System Administration","label":"System Administration","sort_order":50},
      {"code":"Communication","label":"Communication","sort_order":60}
    ]'::jsonb
);

-- Backfill ALL remaining platform_lookup_keys into HQ lookup_keys so LookupManagementScreen edits everything!
DO $$
DECLARE
    v_hq_id UUID := '00000000-0000-0000-0000-000000000001'::uuid;
    r_key RECORD;
    v_lk_id UUID;
BEGIN
    FOR r_key IN
        SELECT id, key_code, key_name, description, key_type, status
        FROM public.platform_lookup_keys
        WHERE deleted_at IS NULL
    LOOP
        SELECT id INTO v_lk_id
        FROM public.lookup_keys
        WHERE school_id = v_hq_id AND UPPER(key_code) = UPPER(r_key.key_code) AND deleted_at IS NULL
        LIMIT 1;

        IF v_lk_id IS NULL THEN
            INSERT INTO public.lookup_keys (school_id, key_code, key_name, description, key_type, status)
            VALUES (
                v_hq_id,
                UPPER(r_key.key_code),
                r_key.key_name,
                r_key.description,
                CASE WHEN UPPER(COALESCE(r_key.key_type, 'SYSTEM')) = 'SYSTEM' THEN 'SYSTEM' ELSE 'CUSTOM' END,
                CASE WHEN UPPER(COALESCE(r_key.status, 'ACTIVE')) = 'INACTIVE' THEN 'INACTIVE' ELSE 'ACTIVE' END
            )
            RETURNING id INTO v_lk_id;
        END IF;

        INSERT INTO public.lookup_values (lookup_key_id, school_id, value_code, value_name, description, sort_order, status)
        SELECT
            v_lk_id,
            v_hq_id,
            pv.value_code,
            pv.value_name,
            pv.description,
            pv.sort_order,
            CASE WHEN UPPER(COALESCE(pv.status, 'ACTIVE')) = 'INACTIVE' THEN 'INACTIVE' ELSE 'ACTIVE' END
        FROM public.platform_lookup_values pv
        WHERE pv.lookup_key_id = r_key.id
          AND pv.deleted_at IS NULL
          AND NOT EXISTS (
              SELECT 1 FROM public.lookup_values existing
              WHERE existing.lookup_key_id = v_lk_id
                AND existing.school_id = v_hq_id
                AND existing.deleted_at IS NULL
                AND (existing.value_code = pv.value_code OR UPPER(TRIM(existing.value_name)) = UPPER(TRIM(pv.value_name)))
          )
        ON CONFLICT DO NOTHING;
    END LOOP;
END $$;

-- Sync trigger: LookupManagementScreen (`lookup_keys` / `lookup_values` on HQ) -> `platform_lookup_*`
CREATE OR REPLACE FUNCTION public.fn_trg_sync_hq_lookup_key_to_platform()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $function$
DECLARE
    v_hq_id UUID := '00000000-0000-0000-0000-000000000001'::uuid;
BEGIN
    IF pg_trigger_depth() > 1 THEN
        RETURN NULL;
    END IF;
    IF TG_OP = 'DELETE' THEN
        IF OLD.school_id = v_hq_id THEN
            DELETE FROM public.platform_lookup_keys WHERE UPPER(key_code) = UPPER(OLD.key_code);
        END IF;
        RETURN OLD;
    END IF;
    IF NEW.school_id <> v_hq_id THEN
        RETURN NEW;
    END IF;
    IF NEW.deleted_at IS NOT NULL THEN
        UPDATE public.platform_lookup_keys
        SET deleted_at = NEW.deleted_at, status = 'INACTIVE', updated_at = NOW()
        WHERE UPPER(key_code) = UPPER(NEW.key_code);
        RETURN NEW;
    END IF;
    INSERT INTO public.platform_lookup_keys (key_code, key_name, description, key_type, status)
    VALUES (
        UPPER(NEW.key_code),
        NEW.key_name,
        NEW.description,
        CASE WHEN UPPER(COALESCE(NEW.key_type, 'CUSTOM')) = 'SYSTEM' THEN 'SYSTEM' ELSE 'CUSTOM' END,
        CASE WHEN UPPER(COALESCE(NEW.status, 'ACTIVE')) = 'INACTIVE' THEN 'INACTIVE' ELSE 'ACTIVE' END
    )
    ON CONFLICT (key_code) DO UPDATE SET
        key_name = EXCLUDED.key_name,
        description = EXCLUDED.description,
        status = EXCLUDED.status,
        deleted_at = NULL,
        updated_at = NOW();
    RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_sync_hq_lookup_key_to_platform ON public.lookup_keys;
CREATE TRIGGER trg_sync_hq_lookup_key_to_platform
AFTER INSERT OR UPDATE OR DELETE ON public.lookup_keys
FOR EACH ROW EXECUTE FUNCTION public.fn_trg_sync_hq_lookup_key_to_platform();

CREATE OR REPLACE FUNCTION public.fn_trg_sync_hq_lookup_val_to_platform()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $function$
DECLARE
    v_hq_id UUID := '00000000-0000-0000-0000-000000000001'::uuid;
    v_k RECORD;
    v_pk_id UUID;
BEGIN
    IF pg_trigger_depth() > 1 THEN
        RETURN NULL;
    END IF;
    IF TG_OP = 'DELETE' THEN
        SELECT * INTO v_k FROM public.lookup_keys WHERE id = OLD.lookup_key_id LIMIT 1;
        IF v_k.id IS NOT NULL AND v_k.school_id = v_hq_id THEN
            SELECT id INTO v_pk_id FROM public.platform_lookup_keys WHERE UPPER(key_code) = UPPER(v_k.key_code) LIMIT 1;
            IF v_pk_id IS NOT NULL THEN
                DELETE FROM public.platform_lookup_values WHERE lookup_key_id = v_pk_id AND value_code = OLD.value_code;
            END IF;
        END IF;
        RETURN OLD;
    END IF;

    SELECT * INTO v_k FROM public.lookup_keys WHERE id = NEW.lookup_key_id LIMIT 1;
    IF v_k.id IS NULL OR v_k.school_id <> v_hq_id THEN
        RETURN NEW;
    END IF;

    INSERT INTO public.platform_lookup_keys (key_code, key_name, description, key_type, status)
    VALUES (UPPER(v_k.key_code), v_k.key_name, v_k.description, COALESCE(v_k.key_type, 'CUSTOM'), COALESCE(v_k.status, 'ACTIVE'))
    ON CONFLICT (key_code) DO UPDATE SET
        key_name = EXCLUDED.key_name,
        status = EXCLUDED.status,
        deleted_at = NULL
    RETURNING id INTO v_pk_id;

    IF NEW.deleted_at IS NOT NULL THEN
        UPDATE public.platform_lookup_values
        SET deleted_at = NEW.deleted_at, status = 'INACTIVE', updated_at = NOW()
        WHERE lookup_key_id = v_pk_id AND value_code = NEW.value_code;
        RETURN NEW;
    END IF;

    INSERT INTO public.platform_lookup_values (lookup_key_id, value_code, value_name, description, sort_order, status)
    VALUES (
        v_pk_id,
        NEW.value_code,
        NEW.value_name,
        NEW.description,
        COALESCE(NEW.sort_order, 10),
        CASE WHEN UPPER(COALESCE(NEW.status, 'ACTIVE')) = 'INACTIVE' THEN 'INACTIVE' ELSE 'ACTIVE' END
    )
    ON CONFLICT (lookup_key_id, value_code) DO UPDATE SET
        value_name = EXCLUDED.value_name,
        description = EXCLUDED.description,
        sort_order = EXCLUDED.sort_order,
        status = EXCLUDED.status,
        deleted_at = NULL,
        updated_at = NOW();
    RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_sync_hq_lookup_val_to_platform ON public.lookup_values;
CREATE TRIGGER trg_sync_hq_lookup_val_to_platform
AFTER INSERT OR UPDATE OR DELETE ON public.lookup_values
FOR EACH ROW EXECUTE FUNCTION public.fn_trg_sync_hq_lookup_val_to_platform();

-- Soft-delete Partner helper for full Partner CRUD & bulk delete
CREATE OR REPLACE FUNCTION public.fn_platform_soft_delete_school(
    p_school_id UUID,
    p_actor_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
AS $function$
DECLARE
    v_hq_id UUID := '00000000-0000-0000-0000-000000000001'::uuid;
    v_name TEXT;
BEGIN
    IF p_school_id IS NULL OR p_school_id = v_hq_id THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Cannot delete SHAMIIT Corporate HQ');
    END IF;
    SELECT company_name INTO v_name FROM public.master_partners WHERE id = p_school_id;
    IF v_name IS NULL THEN
        SELECT name INTO v_name FROM public.schools WHERE id = p_school_id AND deleted_at IS NULL;
    END IF;
    IF v_name IS NULL THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Partner not found');
    END IF;

    UPDATE public.schools
    SET deleted_at = NOW(), subscription_status = 'cancelled', updated_at = NOW()
    WHERE id = p_school_id;

    UPDATE public.master_partners
    SET status = 'terminated', updated_at = NOW()
    WHERE id = p_school_id;

    UPDATE public.school_domains
    SET is_active = FALSE, updated_at = NOW()
    WHERE school_id = p_school_id;

    UPDATE public.partner_domains
    SET is_active = FALSE
    WHERE partner_id = p_school_id;

    RETURN jsonb_build_object('success', TRUE, 'id', p_school_id, 'name', v_name);
END;
$function$;

COMMIT;
