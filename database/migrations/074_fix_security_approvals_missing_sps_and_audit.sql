-- ============================================================================
-- Migration 074: Security, Cross-Tenant IDORs, Multi-User Approval State Machines,
-- Complete 36 Missing Student-Fee/Badge/Attendance SPs & Unified Approvals Inbox
-- ============================================================================
BEGIN;

-- 1. Schema Enhancements for Rejection Reasons, Voucher Approvals & Store Orders
ALTER TABLE public.module_requests
    ADD COLUMN IF NOT EXISTS rejection_reason TEXT;

ALTER TABLE public.data_deletion_requests
    ADD COLUMN IF NOT EXISTS rejection_reason TEXT;

ALTER TABLE public.finance_manual_entries
    ADD COLUMN IF NOT EXISTS rejection_reason TEXT,
    ADD COLUMN IF NOT EXISTS approved_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
    ADD COLUMN IF NOT EXISTS approved_at TIMESTAMPTZ;

DO $$
BEGIN
    ALTER TABLE public.finance_manual_entries
        DROP CONSTRAINT IF EXISTS finance_manual_entries_status_check;
    ALTER TABLE public.finance_manual_entries
        ADD CONSTRAINT finance_manual_entries_status_check
        CHECK (status = ANY (ARRAY['Posted'::text, 'Approved'::text, 'Pending'::text, 'Rejected'::text, 'Cancelled'::text]));
EXCEPTION WHEN OTHERS THEN NULL;
END $$;

ALTER TABLE public.website_cart_orders
    ADD COLUMN IF NOT EXISTS license_key TEXT,
    ADD COLUMN IF NOT EXISTS refund_status TEXT NOT NULL DEFAULT 'none',
    ADD COLUMN IF NOT EXISTS refund_amount NUMERIC(12,2) NOT NULL DEFAULT 0,
    ADD COLUMN IF NOT EXISTS refund_reason TEXT,
    ADD COLUMN IF NOT EXISTS refunded_at TIMESTAMPTZ;

DO $$
BEGIN
    ALTER TABLE public.website_cart_orders
        DROP CONSTRAINT IF EXISTS website_cart_orders_status_check;
    ALTER TABLE public.website_cart_orders
        ADD CONSTRAINT website_cart_orders_status_check
        CHECK (status = ANY (ARRAY['pending_verification'::text, 'payment_confirmed'::text, 'license_issued'::text, 'cancelled'::text, 'refunded'::text]));
EXCEPTION WHEN OTHERS THEN NULL;
END $$;

-- 2. Fix Action URL Resolver (/platform/backups, /platform/data-management/deletions, /platform/website?tab=3, ?tab=2&leave_id=, ?policy_id=)
CREATE OR REPLACE FUNCTION public.fn_resolve_notification_action_url(
    p_reference_type text,
    p_reference_id uuid DEFAULT NULL::uuid,
    p_type text DEFAULT NULL::text,
    p_category text DEFAULT NULL::text,
    p_portal_scope text DEFAULT 'all'::text,
    p_metadata jsonb DEFAULT '{}'::jsonb
)
RETURNS text
LANGUAGE plpgsql
STABLE
AS $function$
DECLARE
    v_ref_type TEXT := LOWER(TRIM(COALESCE(p_reference_type, '')));
    v_type TEXT := LOWER(TRIM(COALESCE(p_type, '')));
    v_cat TEXT := LOWER(TRIM(COALESCE(p_category, '')));
    v_scope TEXT := LOWER(TRIM(COALESCE(p_portal_scope, 'all')));
    v_ref TEXT := COALESCE(p_reference_id::text, NULLIF(TRIM(COALESCE(p_metadata->>'entity_id', '')), ''));
    v_tab TEXT := NULLIF(TRIM(COALESCE(p_metadata->>'tab', '')), '');
BEGIN
    IF NULLIF(TRIM(COALESCE(p_metadata->>'action_url', '')), '') IS NOT NULL THEN
        RETURN p_metadata->>'action_url';
    END IF;

    IF v_scope = 'platform' THEN
        IF v_ref_type IN ('platform_work_item', 'platform_work_comment', 'work_item', 'work_dependency', 'work_blocker', 'work_unblocked')
           OR v_type IN ('work_assigned', 'work_updated', 'work_comment', 'work_approval', 'work_dependency', 'work_blocker', 'work_unblocked') THEN
            RETURN '/platform/work/board' || CASE WHEN v_ref IS NOT NULL THEN '?item_id=' || v_ref ELSE '' END;
        ELSIF v_ref_type IN ('infra_alert', 'server_health', 'infra_container')
           OR v_type IN ('infra_alert', 'server_health')
           OR v_cat IN ('infrastructure', 'infra') THEN
            RETURN '/platform/infra';
        ELSIF v_ref_type IN ('partner_domain', 'institute_domain', 'domain_ssl')
           OR v_type IN ('domain_verified', 'domain_ssl') THEN
            RETURN '/platform/domains';
        ELSIF v_ref_type IN ('partner_invoice', 'subscription_invoice', 'billing_invoice')
           OR v_type IN ('partner_invoice', 'billing_overdue', 'invoice_paid') THEN
            RETURN '/platform/subscriptions' || CASE WHEN v_ref IS NOT NULL THEN '?invoice_id=' || v_ref ELSE '' END;
        ELSIF v_ref_type IN ('breach_incident', 'compliance_agreement', 'retention_policy', 'subprocessor')
           OR v_type IN ('breach_incident', 'compliance_alert')
           OR v_cat = 'compliance' THEN
            RETURN '/platform/compliance';
        ELSIF v_ref_type IN ('data_deletion_request') OR v_type = 'data_deletion' THEN
            RETURN '/platform/data-management/deletions';
        ELSIF v_ref_type IN ('backup_record', 'storage_quota') OR v_type IN ('backup_failed') THEN
            RETURN '/platform/backups';
        ELSIF v_ref_type IN ('platform_vault_secret', 'vault_secret') OR v_type = 'vault_secret' THEN
            RETURN '/platform/vault';
        ELSIF v_ref_type IN ('shop_order', 'website_cart_order') OR v_type = 'shop_order' THEN
            RETURN '/platform/website?tab=3';
        ELSIF v_ref_type IN ('module_request') OR v_type = 'module_request' THEN
            RETURN '/platform/modules';
        ELSIF v_ref_type IN ('voucher', 'budget', 'salary_advance') OR v_type = 'voucher_approval' THEN
            RETURN '/platform/finance' || CASE WHEN v_ref IS NOT NULL THEN '?id=' || v_ref ELSE '' END;
        ELSIF v_ref_type IN ('platform_calendar_event', 'platform_calendar_rsvp', 'schedule', 'calendar_event')
           OR v_type IN ('calendar_schedule', 'calendar_invite', 'calendar_rsvp') THEN
            RETURN '/platform/calendar' || CASE WHEN v_ref IS NOT NULL THEN '?event_id=' || v_ref ELSE '' END;
        ELSIF v_ref_type IN ('platform_message_thread', 'platform_message', 'message')
           OR v_type IN ('platform_message', 'message', 'direct_message') THEN
            RETURN '/platform/messages' || CASE WHEN v_ref IS NOT NULL THEN '?chat_id=' || v_ref ELSE '' END;
        ELSIF v_ref_type IN ('it_support_ticket', 'ticket', 'support_ticket')
           OR v_type IN ('ticket', 'support_ticket') THEN
            RETURN '/platform/tickets' || CASE WHEN v_ref IS NOT NULL THEN '?ticket_id=' || v_ref ELSE '' END;
        ELSIF v_ref_type IN ('support_session', 'support_access_approval') THEN
            RETURN '/platform/support-sessions' || CASE WHEN v_ref IS NOT NULL THEN '/' || v_ref ELSE '' END;
        ELSIF v_ref_type IN ('contact_query', 'website_enquiry', 'project_enquiry') THEN
            RETURN '/platform/contact-queries' || CASE WHEN v_ref IS NOT NULL THEN '?query_id=' || v_ref ELSE '' END;
        ELSIF v_ref_type IN ('website_meeting_booking', 'meeting_booking') THEN
            RETURN '/platform/meetings';
        ELSIF v_ref_type IN ('institute', 'partner')
           OR v_type IN ('partner_onboarded', 'partner_status_updated', 'partner_activated', 'partner_trial_extended') THEN
            RETURN '/platform/institutes' || CASE WHEN v_ref IS NOT NULL THEN '/' || v_ref ELSE '' END;
        ELSIF v_ref_type IN ('platform_announcement', 'announcement') OR v_cat = 'announcement' THEN
            RETURN '/platform/announcements';
        ELSIF v_ref_type IN ('leave_application', 'leave') OR v_type IN ('leave_request', 'leave_decision') THEN
            RETURN '/platform/hr/attendance?tab=2' || CASE WHEN v_ref IS NOT NULL THEN '&leave_id=' || v_ref ELSE '' END;
        ELSIF v_ref_type IN ('hr_policy', 'hr_document') OR v_cat = 'hr' THEN
            RETURN '/platform/hr/policies' || CASE WHEN v_ref IS NOT NULL THEN '?policy_id=' || v_ref ELSE '' END;
        ELSIF v_ref_type IN ('document_approval', 'user_document') THEN
            RETURN '/platform/documents' || CASE WHEN v_ref IS NOT NULL THEN '?doc_id=' || v_ref ELSE '' END;
        ELSIF v_ref_type IN ('recruitment', 'candidate', 'job_application') THEN
            RETURN '/platform/hr/recruitment';
        END IF;
        RETURN '/platform/notifications';
    END IF;

    IF v_ref_type IN ('group_message', 'direct_message', 'message') OR v_type IN ('message', 'direct_message', 'group_message') THEN
        RETURN '/admin/messaging' || CASE WHEN v_ref IS NOT NULL THEN '?chat_id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('live_chat', 'live_chat_conversation') OR v_type = 'live_chat' THEN
        RETURN '/admin/live-chat' || CASE WHEN v_ref IS NOT NULL THEN '?conv_id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('work_item', 'work_item_comment', 'work_approval', 'homework', 'work_dependency', 'work_blocker', 'work_unblocked')
       OR v_type IN ('work_assigned', 'work_updated', 'work_comment', 'work_approval', 'homework', 'work_dependency', 'work_blocker', 'work_unblocked') THEN
        RETURN '/admin/work' || CASE WHEN v_ref IS NOT NULL THEN '?item_id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('schedule', 'calendar_event', 'schedule_participant') OR v_type IN ('calendar_schedule', 'calendar_invite', 'calendar_rsvp') THEN
        RETURN '/admin/calendar' || CASE WHEN v_ref IS NOT NULL THEN '?event_id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('leave_application', 'leave') OR v_type IN ('leave_request', 'leave_decision') THEN
        RETURN '/admin/attendance?tab=2' || CASE WHEN v_ref IS NOT NULL THEN '&leave_id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('document_approval', 'user_document') THEN
        RETURN '/admin/documents' || CASE WHEN v_ref IS NOT NULL THEN '?doc_id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('hr_document', 'hr_policy', 'hr_acknowledgement') OR v_cat = 'hr' THEN
        RETURN '/admin/hr/policies' || CASE WHEN v_ref IS NOT NULL THEN '?policy_id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('recruitment', 'candidate', 'interview', 'onboarding') THEN
        RETURN '/admin/hr/recruitment' || CASE WHEN v_ref IS NOT NULL THEN '?id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('space_booking', 'booking') THEN
        RETURN '/admin/space-booking' || CASE WHEN v_ref IS NOT NULL THEN '?booking_id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('maintenance_request') THEN
        RETURN '/admin/maintenance' || CASE WHEN v_ref IS NOT NULL THEN '?request_id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('notice', 'announcement') OR v_cat IN ('announcement', 'notice') OR v_type IN ('announcement', 'notice', 'notice_approval') THEN
        RETURN '/admin/notices' || CASE WHEN v_ref IS NOT NULL THEN '?notice_id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('student_fee_invoice', 'payment_intent', 'fee', 'voucher', 'budget', 'salary_advance')
       OR v_cat IN ('payments', 'finance')
       OR v_type IN ('fee_pending', 'fee_overdue', 'payment_received', 'payment_verification', 'voucher_approval') THEN
        RETURN '/admin/fees' || CASE WHEN v_tab IS NOT NULL THEN '?tab=' || v_tab ELSE '' END || CASE WHEN v_ref IS NOT NULL THEN (CASE WHEN v_tab IS NOT NULL THEN '&id=' ELSE '?id=' END) || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('it_support_ticket', 'ticket') OR v_type IN ('ticket', 'support_ticket') THEN
        RETURN '/admin/tickets' || CASE WHEN v_ref IS NOT NULL THEN '?ticket_id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('contact_query', 'website_enquiry') OR v_type IN ('contact_query', 'inquiry') THEN
        RETURN '/admin/parent-requests' || CASE WHEN v_ref IS NOT NULL THEN '?query_id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('support_access_approval', 'support_session') THEN
        RETURN '/admin/alerts-notifications';
    END IF;

    RETURN '/admin/alerts-notifications';
END;
$function$;

-- 3. Module Requests: Create + Scoped List + Decide with Mandatory Rejection Reason & Notification
DROP FUNCTION IF EXISTS public.fn_platform_module_requests_list(text, text);
DROP FUNCTION IF EXISTS public.fn_platform_module_requests_decide(text, text, uuid);

CREATE OR REPLACE FUNCTION public.fn_platform_module_requests_create(
    p_institute_id UUID,
    p_module_id TEXT,
    p_actor_id UUID,
    p_reason TEXT DEFAULT NULL,
    p_notes TEXT DEFAULT NULL,
    p_required_for TEXT DEFAULT NULL,
    p_expected_users TEXT DEFAULT NULL,
    p_priority TEXT DEFAULT 'Medium'
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_id TEXT := 'mreq_' || REPLACE(gen_random_uuid()::TEXT, '-', '');
    v_name TEXT := 'Administrator';
    v_email TEXT := '';
    v_row JSONB;
BEGIN
    SELECT COALESCE(NULLIF(TRIM(full_name), ''), email, 'Administrator'), COALESCE(email, '')
    INTO v_name, v_email
    FROM (
        SELECT full_name, email FROM public.platform_users WHERE id = p_actor_id
        UNION ALL
        SELECT full_name, email FROM public.profiles WHERE id = p_actor_id
        UNION ALL
        SELECT full_name, email FROM public.master_users WHERE id = p_actor_id
    ) u
    LIMIT 1;

    INSERT INTO public.module_requests (
        id, module_id, institute_id, requested_by_name, requested_by_email,
        reason, additional_notes, required_for, expected_users, priority, status, created_by
    ) VALUES (
        v_id, p_module_id, p_institute_id, COALESCE(v_name, 'Administrator'), COALESCE(v_email, ''),
        NULLIF(TRIM(COALESCE(p_reason, '')), ''), NULLIF(TRIM(COALESCE(p_notes, '')), ''),
        p_required_for, p_expected_users, COALESCE(NULLIF(TRIM(p_priority), ''), 'Medium'),
        'Pending', p_actor_id
    )
    RETURNING to_jsonb(module_requests.*) INTO v_row;

    PERFORM public.fn_emit_platform_role_notifications(
        'partner_lifecycle_approvals',
        ARRAY['PLATFORM_OWNER', 'PLATFORM_SUPER_ADMIN'],
        ARRAY['platform.modules.manage'],
        'Module Access Requested: ' || COALESCE(p_module_id, 'module'),
        COALESCE(v_name, 'Partner') || ' requested enablement of module "' || COALESCE(p_module_id, '') || '".',
        'module_request',
        'Modules',
        CASE WHEN LOWER(COALESCE(p_priority, '')) IN ('high', 'urgent', 'critical') THEN 'high' ELSE 'normal' END,
        NULL,
        'module_request',
        '/platform/modules',
        p_institute_id,
        p_actor_id,
        jsonb_build_object('request_id', v_id, 'module_id', p_module_id),
        NULL
    );

    RETURN jsonb_build_object('success', TRUE, 'data', v_row);
END;
$function$;

CREATE OR REPLACE FUNCTION public.fn_platform_module_requests_list(
    p_sort_by text DEFAULT 'created_at'::text,
    p_sort_dir text DEFAULT 'DESC'::text,
    p_actor_id uuid DEFAULT NULL::uuid
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_sb TEXT := LOWER(COALESCE(NULLIF(TRIM(p_sort_by), ''), 'created_at'));
    v_sd TEXT := CASE WHEN UPPER(COALESCE(p_sort_dir, 'DESC')) = 'ASC' THEN 'ASC' ELSE 'DESC' END;
    v_all_scope BOOLEAN := TRUE;
    v_is_owner BOOLEAN := TRUE;
    v_scopes UUID[] := ARRAY[]::UUID[];
    v_res JSONB;
BEGIN
    IF p_actor_id IS NOT NULL THEN
        SELECT COALESCE(pu.all_institutes_scope, FALSE),
               COALESCE(pu.is_platform_owner, FALSE)
        INTO v_all_scope, v_is_owner
        FROM public.platform_users pu WHERE pu.id = p_actor_id LIMIT 1;

        SELECT COALESCE(ARRAY_AGG(institute_id), ARRAY[]::UUID[])
        INTO v_scopes
        FROM public.platform_user_institute_scopes
        WHERE platform_user_id = p_actor_id;
    END IF;

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', r.id,
        'module_id', r.module_id,
        'module_name', m.name,
        'institute_id', r.institute_id,
        'institute_name', s.name,
        'requested_by_name', r.requested_by_name,
        'requested_by_email', r.requested_by_email,
        'reason', r.reason,
        'rejection_reason', r.rejection_reason,
        'additional_notes', r.additional_notes,
        'required_for', r.required_for,
        'expected_users', r.expected_users,
        'priority', r.priority,
        'status', r.status,
        'created_by', r.created_by,
        'created_at', r.created_at
    ) ORDER BY
        CASE WHEN v_sd = 'ASC'  AND v_sb = 'module_name'    THEN LOWER(COALESCE(m.name, r.module_id, '')) END ASC NULLS LAST,
        CASE WHEN v_sd = 'DESC' AND v_sb = 'module_name'    THEN LOWER(COALESCE(m.name, r.module_id, '')) END DESC NULLS LAST,
        CASE WHEN v_sd = 'ASC'  AND v_sb = 'institute_name' THEN LOWER(COALESCE(s.name, '')) END ASC NULLS LAST,
        CASE WHEN v_sd = 'DESC' AND v_sb = 'institute_name' THEN LOWER(COALESCE(s.name, '')) END DESC NULLS LAST,
        CASE WHEN v_sd = 'ASC'  AND v_sb = 'status'         THEN LOWER(COALESCE(r.status, '')) END ASC NULLS LAST,
        CASE WHEN v_sd = 'DESC' AND v_sb = 'status'         THEN LOWER(COALESCE(r.status, '')) END DESC NULLS LAST,
        CASE WHEN v_sd = 'ASC'  AND v_sb = 'priority'       THEN LOWER(COALESCE(r.priority, '')) END ASC NULLS LAST,
        CASE WHEN v_sd = 'DESC' AND v_sb = 'priority'       THEN LOWER(COALESCE(r.priority, '')) END DESC NULLS LAST,
        CASE WHEN v_sd = 'ASC'  AND v_sb = 'created_at'     THEN r.created_at END ASC NULLS LAST,
        r.created_at DESC
    ), '[]'::jsonb)
    INTO v_res
    FROM public.module_requests r
    LEFT JOIN public.modules m ON m.id = r.module_id
    LEFT JOIN public.institutes s ON s.id = r.institute_id
    WHERE (
        p_actor_id IS NULL
        OR v_is_owner
        OR v_all_scope
        OR r.institute_id = ANY(v_scopes)
        OR r.created_by = p_actor_id
    );
    RETURN v_res;
END;
$function$;

CREATE OR REPLACE FUNCTION public.fn_platform_module_requests_decide(
    p_request_id text,
    p_status text,
    p_actor_id uuid DEFAULT NULL::uuid,
    p_reason text DEFAULT NULL::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_req RECORD;
    v_row JSONB;
    v_clean_reason TEXT := NULLIF(TRIM(COALESCE(p_reason, '')), '');
BEGIN
    IF p_status NOT IN ('Pending', 'Approved', 'Rejected') THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Invalid status');
    END IF;

    IF p_status = 'Rejected' AND v_clean_reason IS NULL THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Rejection reason is required when rejecting a module request');
    END IF;

    SELECT * INTO v_req FROM public.module_requests WHERE id = p_request_id;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Request not found');
    END IF;

    IF p_actor_id IS NOT NULL AND v_req.created_by = p_actor_id AND p_status = 'Approved' THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Requesters cannot self-approve their own module request');
    END IF;

    UPDATE public.module_requests
    SET status = p_status,
        rejection_reason = CASE WHEN p_status = 'Rejected' THEN v_clean_reason ELSE rejection_reason END,
        updated_by = COALESCE(p_actor_id, updated_by),
        updated_at = NOW()
    WHERE id = p_request_id
    RETURNING to_jsonb(module_requests.*) INTO v_row;

    IF p_status = 'Approved' AND v_req.institute_id IS NOT NULL AND v_req.module_id IS NOT NULL THEN
        UPDATE public.institutes
        SET module_toggles = COALESCE(module_toggles, '{}'::jsonb) || jsonb_build_object(v_req.module_id, TRUE),
            updated_at = NOW()
        WHERE id = v_req.institute_id;
    END IF;

    RETURN jsonb_build_object('success', TRUE, 'data', v_row);
END;
$function$;

-- 4. DPDP Deletion Request Workflow: Approved Gate + Reject Reason + Real User Data Redaction
CREATE OR REPLACE FUNCTION public.fn_platform_process_deletion_request(
    p_request_id uuid,
    p_action text,
    p_legal_hold boolean DEFAULT false,
    p_legal_hold_reason text DEFAULT NULL::text,
    p_actor_id uuid DEFAULT NULL::uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_req RECORD;
    v_dep JSONB := '{}'::jsonb;
    v_inv_count INT := 0;
    v_users_count INT := 0;
    v_tickets_count INT := 0;
    v_agreements_count INT := 0;
    v_storage_mb NUMERIC(12,2) := 0;
    v_receipt TEXT;
    v_redacted INT := 0;
    v_tmp INT := 0;
    v_reason TEXT := NULLIF(TRIM(COALESCE(p_legal_hold_reason, '')), '');
BEGIN
    SELECT * INTO v_req FROM public.data_deletion_requests WHERE id = p_request_id;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Deletion request not found');
    END IF;

    IF v_req.institute_id IS NOT NULL THEN
        SELECT COUNT(*) INTO v_inv_count FROM public.subscription_invoices WHERE institute_id = v_req.institute_id AND LOWER(status) = 'paid';
        SELECT COUNT(*) INTO v_users_count FROM public.profiles WHERE institute_id = v_req.institute_id;
        SELECT COUNT(*) INTO v_tickets_count FROM public.it_support_tickets WHERE institute_id = v_req.institute_id AND LOWER(status) NOT IN ('resolved', 'closed');
        SELECT COUNT(*) INTO v_agreements_count FROM public.agreement_acceptances WHERE institute_id = v_req.institute_id;
        SELECT COALESCE(file_storage_mb + db_size_mb, 0) INTO v_storage_mb FROM public.institute_storage_usage WHERE institute_id = v_req.institute_id;
    END IF;

    v_dep := COALESCE(v_req.dependency_report, '{}'::jsonb) || jsonb_build_object(
        'paid_invoices_count', v_inv_count,
        'institute_users_count', v_users_count,
        'open_tickets_count', v_tickets_count,
        'agreement_acceptances_count', v_agreements_count,
        'storage_used_mb', COALESCE(v_storage_mb, 0),
        'checked_at', NOW()
    );

    IF p_legal_hold OR LOWER(COALESCE(p_action, '')) = 'legal_hold' THEN
        UPDATE public.data_deletion_requests
        SET status = 'legal_hold',
            legal_retention_exception = TRUE,
            legal_hold_reason = COALESCE(v_reason, 'Retained under statutory tax & DPDP educational record rule'),
            dependency_report = v_dep,
            updated_at = NOW()
        WHERE id = p_request_id;
        RETURN jsonb_build_object('success', TRUE, 'status', 'legal_hold', 'dependency_report', v_dep);
    END IF;

    IF LOWER(p_action) = 'release_hold' THEN
        UPDATE public.data_deletion_requests
        SET status = 'dependency_checked',
            legal_retention_exception = FALSE,
            legal_hold_reason = NULL,
            dependency_report = v_dep,
            updated_at = NOW()
        WHERE id = p_request_id;
        RETURN jsonb_build_object('success', TRUE, 'status', 'dependency_checked', 'dependency_report', v_dep);
    ELSIF LOWER(p_action) = 'check_dependencies' THEN
        UPDATE public.data_deletion_requests SET status = 'dependency_checked', dependency_report = v_dep, updated_at = NOW() WHERE id = p_request_id;
        RETURN jsonb_build_object('success', TRUE, 'status', 'dependency_checked', 'dependency_report', v_dep);
    ELSIF LOWER(p_action) = 'approve' THEN
        IF v_req.legal_retention_exception THEN
            RETURN jsonb_build_object('success', FALSE, 'error', 'Release active legal hold before approving erasure');
        END IF;
        UPDATE public.data_deletion_requests SET status = 'approved', dependency_report = v_dep, approved_by = p_actor_id, updated_at = NOW() WHERE id = p_request_id;
        RETURN jsonb_build_object('success', TRUE, 'status', 'approved', 'dependency_report', v_dep);
    ELSIF LOWER(p_action) = 'reject' THEN
        IF v_reason IS NULL THEN
            RETURN jsonb_build_object('success', FALSE, 'error', 'Rejection reason is required');
        END IF;
        UPDATE public.data_deletion_requests
        SET status = 'rejected',
            rejection_reason = v_reason,
            dependency_report = v_dep,
            approved_by = p_actor_id,
            updated_at = NOW()
        WHERE id = p_request_id;
        RETURN jsonb_build_object('success', TRUE, 'status', 'rejected', 'rejection_reason', v_reason);
    ELSIF LOWER(p_action) = 'execute' THEN
        IF v_req.legal_retention_exception THEN
            RETURN jsonb_build_object('success', FALSE, 'error', 'Cannot execute deletion while legal retention exception is active');
        END IF;
        IF LOWER(COALESCE(v_req.status, '')) <> 'approved' THEN
            RETURN jsonb_build_object('success', FALSE, 'error', 'Deletion request must be approved before execution');
        END IF;

        IF v_req.target_scope = 'institute_tenant' AND v_req.institute_id IS NOT NULL THEN
            UPDATE public.institutes SET deleted_at = NOW(), subscription_status = 'cancelled', updated_at = NOW() WHERE id = v_req.institute_id;
            GET DIAGNOSTICS v_tmp = ROW_COUNT;
            v_redacted := v_redacted + v_tmp;
        ELSIF v_req.target_scope = 'user' THEN
            UPDATE public.profiles
            SET full_name = 'Redacted User',
                email = 'redacted+' || LEFT(id::TEXT, 8) || '@erased.local',
                phone = NULL,
                status = 'Inactive',
                updated_at = NOW()
            WHERE (v_req.target_user_id IS NOT NULL AND id = v_req.target_user_id)
               OR (NULLIF(TRIM(COALESCE(v_req.target_email, '')), '') IS NOT NULL AND LOWER(email) = LOWER(TRIM(v_req.target_email)));
            GET DIAGNOSTICS v_tmp = ROW_COUNT;
            v_redacted := v_redacted + v_tmp;

            UPDATE public.platform_users
            SET full_name = 'Redacted User',
                phone = NULL,
                status = 'disabled',
                deleted_at = COALESCE(deleted_at, NOW()),
                updated_at = NOW()
            WHERE (v_req.target_user_id IS NOT NULL AND id = v_req.target_user_id)
               OR (NULLIF(TRIM(COALESCE(v_req.target_email, '')), '') IS NOT NULL AND LOWER(email) = LOWER(TRIM(v_req.target_email)));
            GET DIAGNOSTICS v_tmp = ROW_COUNT;
            v_redacted := v_redacted + v_tmp;

            UPDATE public.master_users
            SET full_name = 'Redacted User',
                phone = '',
                status = 'inactive',
                deleted_at = COALESCE(deleted_at, NOW()),
                updated_at = NOW()
            WHERE (v_req.target_user_id IS NOT NULL AND (id = v_req.target_user_id OR auth_user_id = v_req.target_user_id))
               OR (NULLIF(TRIM(COALESCE(v_req.target_email, '')), '') IS NOT NULL AND LOWER(email) = LOWER(TRIM(v_req.target_email)));
            GET DIAGNOSTICS v_tmp = ROW_COUNT;
            v_redacted := v_redacted + v_tmp;
        END IF;

        v_receipt := ENCODE(SHA256(CONVERT_TO(v_req.request_code || COALESCE(v_req.target_email, '') || NOW()::text, 'UTF8')), 'hex');
        v_dep := v_dep || jsonb_build_object('erasure_receipt_sha256', v_receipt, 'redacted_records', v_redacted, 'executed_at', NOW());
        UPDATE public.data_deletion_requests
        SET status = 'completed',
            dependency_report = v_dep,
            executed_at = NOW(),
            approved_by = COALESCE(approved_by, p_actor_id),
            updated_at = NOW()
        WHERE id = p_request_id;

        RETURN jsonb_build_object('success', TRUE, 'status', 'completed', 'erasure_receipt_sha256', v_receipt, 'redacted_records', v_redacted, 'dependency_report', v_dep);
    END IF;

    RETURN jsonb_build_object('success', FALSE, 'error', 'Invalid action');
END;
$function$;

-- 5. Fix Leave Application & Process SPs (Server-Computed Days Guard, Tenant Isolation, Self-Approval Block, Mandatory Reject Reason, Notifications)
CREATE OR REPLACE FUNCTION public.fn_apply_leave_request(
    p_institute_id uuid,
    p_applicant_id uuid,
    p_leave_type character varying,
    p_start_date date,
    p_end_date date,
    p_reason text,
    p_half_day_type character varying DEFAULT 'FULL_DAY'::character varying,
    p_attachment_url text DEFAULT NULL::text,
    p_contact_number character varying DEFAULT NULL::character varying,
    p_billable_days numeric DEFAULT NULL::numeric
)
RETURNS jsonb
LANGUAGE plpgsql
AS $function$
DECLARE
    v_leave_type_id UUID;
    v_leave_type_name VARCHAR;
    v_annual_entitlement NUMERIC(5, 1);
    v_allow_half_day BOOLEAN;
    v_policy_roles TEXT[];
    v_applicant_role VARCHAR;
    v_total_days INT;
    v_server_days NUMERIC(5, 1);
    v_billable_days NUMERIC(5, 1);
    v_holidays_count INT := 0;
    v_overlap_count INT := 0;
    v_cur_date DATE;
    v_is_holiday BOOLEAN;
    v_has_overlap BOOLEAN;
    v_actual_used NUMERIC(5, 1) := 0.0;
    v_actual_pending NUMERIC(5, 1) := 0.0;
    v_custom_allocated NUMERIC(5, 1);
    v_carried_forward NUMERIC(5, 1) := 0.0;
    v_effective_total NUMERIC(5, 1);
    v_available_balance NUMERIC(5, 1);
    v_req_id UUID;
    v_req_code VARCHAR;
    v_applicant_name VARCHAR;
    v_applicant_email VARCHAR;
    v_acad_year VARCHAR;
BEGIN
    v_acad_year := public.fn_resolve_academic_year(p_start_date, p_institute_id);

    IF p_start_date IS NULL OR p_end_date IS NULL THEN
        RETURN jsonb_build_object('success', FALSE, 'message', 'Start date and end date are required.', 'error', 'Start date and end date are required.');
    END IF;
    IF p_start_date > p_end_date THEN
        RETURN jsonb_build_object('success', FALSE, 'message', 'Start date cannot be after end date.', 'error', 'Start date cannot be after end date.');
    END IF;
    IF p_reason IS NULL OR TRIM(p_reason) = '' THEN
        RETURN jsonb_build_object('success', FALSE, 'message', 'Reason for leave application is mandatory.', 'error', 'Reason for leave application is mandatory.');
    END IF;

    SELECT role, full_name, email, institute_id
    INTO v_applicant_role, v_applicant_name, v_applicant_email, p_institute_id
    FROM public.profiles
    WHERE id = p_applicant_id;

    IF v_applicant_role IS NULL THEN
        RETURN jsonb_build_object('success', FALSE, 'message', 'Applicant profile not found.', 'error', 'Applicant profile not found.');
    END IF;

    SELECT id, name, annual_entitlement, allow_half_day, applicable_roles
    INTO v_leave_type_id, v_leave_type_name, v_annual_entitlement, v_allow_half_day, v_policy_roles
    FROM public.leave_types
    WHERE (institute_id = p_institute_id OR institute_id IS NULL)
      AND (UPPER(name) = UPPER(p_leave_type) OR UPPER(code) = UPPER(p_leave_type) OR id::TEXT = p_leave_type)
      AND is_active = TRUE
    ORDER BY (institute_id = p_institute_id) DESC, institute_id NULLS LAST
    LIMIT 1;

    IF v_leave_type_id IS NULL THEN
        RETURN jsonb_build_object('success', FALSE, 'message', 'Invalid or inactive leave policy: ' || p_leave_type, 'error', 'Invalid or inactive leave policy: ' || p_leave_type);
    END IF;

    IF v_policy_roles IS NOT NULL AND array_length(v_policy_roles, 1) > 0 THEN
        IF NOT (
            'all' = ANY(ARRAY(SELECT LOWER(r) FROM unnest(v_policy_roles) r))
            OR LOWER(v_applicant_role) = ANY(ARRAY(SELECT LOWER(r) FROM unnest(v_policy_roles) r))
        ) THEN
            RETURN jsonb_build_object('success', FALSE, 'message', 'Leave policy "' || v_leave_type_name || '" is not applicable for your role (' || v_applicant_role || ').', 'error', 'Leave policy not applicable.');
        END IF;
    END IF;

    IF p_half_day_type IN ('FIRST_HALF', 'SECOND_HALF') THEN
        IF p_start_date != p_end_date THEN
            RETURN jsonb_build_object('success', FALSE, 'message', 'Half-day leaves can only be applied for a single calendar day.', 'error', 'Half-day single day only.');
        END IF;
        IF NOT COALESCE(v_allow_half_day, TRUE) THEN
            RETURN jsonb_build_object('success', FALSE, 'message', 'Half-day leaves are not permitted for this leave type.', 'error', 'Half-day not permitted.');
        END IF;
    END IF;

    v_total_days := (p_end_date - p_start_date) + 1;
    v_cur_date := p_start_date;

    WHILE v_cur_date <= p_end_date LOOP
        v_is_holiday := FALSE;
        v_has_overlap := FALSE;

        SELECT EXISTS(
            SELECT 1 FROM public.events
            WHERE (institute_id = p_institute_id OR institute_id IS NULL)
              AND (category ILIKE '%holiday%' OR category ILIKE '%holy%' OR category ILIKE '%vacation%' OR title ILIKE '%holiday%' OR title ILIKE '%vacation%' OR title ILIKE '%closed%' OR title ILIKE '%break%')
              AND v_cur_date BETWEEN event_date AND event_date
        ) INTO v_is_holiday;

        IF NOT v_is_holiday THEN
            SELECT EXISTS(
                SELECT 1 FROM public.schedules s
                LEFT JOIN public.calendars c ON s.calendar_id = c.id
                LEFT JOIN public.schedule_recurrence sr ON sr.schedule_id = s.id
                WHERE (s.institute_id = p_institute_id OR s.institute_id IS NULL)
                  AND s.deleted_at IS NULL
                  AND (
                      c.name ILIKE '%holiday%' OR c.name ILIKE '%holy%' OR c.name ILIKE '%vacation%' OR c.name ILIKE '%closure%'
                      OR c.type ILIKE '%holiday%' OR c.type ILIKE '%institute_events%'
                      OR s.schedule_type ILIKE '%holiday%' OR s.schedule_type ILIKE '%holy%' OR s.schedule_type ILIKE '%vacation%' OR s.schedule_type ILIKE '%off%'
                      OR s.category ILIKE '%holiday%' OR s.category ILIKE '%holy%' OR s.category ILIKE '%vacation%'
                      OR s.title ILIKE '%holiday%' OR s.title ILIKE '%holy%' OR s.title ILIKE '%vacation%' OR s.title ILIKE '%closed%' OR s.title ILIKE '%off%' OR s.title ILIKE '%leave%' OR s.title ILIKE '%sunday%'
                  )
                  AND (
                      (v_cur_date >= (s.start_time AT TIME ZONE COALESCE(s.timezone, 'Asia/Kolkata'))::DATE AND v_cur_date <= (s.end_time AT TIME ZONE COALESCE(s.timezone, 'Asia/Kolkata'))::DATE)
                      OR (
                          (s.is_recurring = TRUE OR sr.id IS NOT NULL)
                          AND v_cur_date >= (s.start_time AT TIME ZONE COALESCE(s.timezone, 'Asia/Kolkata'))::DATE
                          AND (sr.end_date IS NULL OR v_cur_date <= sr.end_date::DATE)
                      )
                  )
            ) INTO v_is_holiday;
        END IF;

        IF v_is_holiday THEN
            v_holidays_count := v_holidays_count + 1;
        ELSE
            SELECT EXISTS(
                SELECT 1 FROM public.leave_applications
                WHERE applicant_id = p_applicant_id
                  AND LOWER(status) IN ('approved', 'pending')
                  AND v_cur_date BETWEEN start_date AND end_date
            ) INTO v_has_overlap;
            IF v_has_overlap THEN
                v_overlap_count := v_overlap_count + 1;
            END IF;
        END IF;

        v_cur_date := v_cur_date + 1;
    END LOOP;

    IF p_half_day_type IN ('FIRST_HALF', 'SECOND_HALF') THEN
        IF v_holidays_count > 0 THEN
            RETURN jsonb_build_object('success', FALSE, 'message', 'Selected date is an official Holiday. No leave application is required.', 'error', 'Holiday.');
        END IF;
        IF v_overlap_count > 0 THEN
            RETURN jsonb_build_object('success', FALSE, 'message', 'Selected date is already covered by an existing leave application.', 'error', 'Overlap.');
        END IF;
        v_server_days := 0.5;
    ELSE
        v_server_days := GREATEST(0, (v_total_days - v_holidays_count - v_overlap_count))::NUMERIC(5, 1);
    END IF;

    -- Server-authoritative billable days (ignore spoofed client under-reporting)
    IF p_billable_days IS NOT NULL AND p_billable_days >= v_server_days AND p_billable_days <= v_total_days THEN
        v_billable_days := p_billable_days;
    ELSE
        v_billable_days := v_server_days;
    END IF;

    IF v_billable_days <= 0 THEN
        RETURN jsonb_build_object('success', FALSE, 'message', 'All selected dates are already covered by holidays or active leave requests.', 'error', 'Zero billable days.');
    END IF;

    SELECT COALESCE(SUM(billable_days), 0.0) INTO v_actual_used
    FROM public.leave_applications
    WHERE applicant_id = p_applicant_id AND (leave_type_id = v_leave_type_id OR UPPER(leave_type) = UPPER(v_leave_type_name))
      AND public.fn_resolve_academic_year(start_date, institute_id) = v_acad_year AND LOWER(status) = 'approved';

    SELECT COALESCE(SUM(billable_days), 0.0) INTO v_actual_pending
    FROM public.leave_applications
    WHERE applicant_id = p_applicant_id AND (leave_type_id = v_leave_type_id OR UPPER(leave_type) = UPPER(v_leave_type_name))
      AND public.fn_resolve_academic_year(start_date, institute_id) = v_acad_year AND LOWER(status) = 'pending';

    SELECT allocated_days, carried_forward_days INTO v_custom_allocated, v_carried_forward
    FROM public.leave_balances
    WHERE user_id = p_applicant_id AND leave_type_id = v_leave_type_id AND public.fn_normalize_academic_year(academic_year) = v_acad_year;

    v_effective_total := COALESCE(v_custom_allocated, v_annual_entitlement, 12.0) + COALESCE(v_carried_forward, 0.0);
    v_available_balance := GREATEST(0.0, v_effective_total - v_actual_used - v_actual_pending);

    IF v_billable_days > v_available_balance THEN
        RETURN jsonb_build_object('success', FALSE, 'message', 'Insufficient leave balance. Requested: ' || v_billable_days || ' days, Available: ' || v_available_balance || ' days.', 'error', 'Insufficient leave balance.');
    END IF;

    v_req_id := gen_random_uuid();
    v_req_code := 'LV-' || TO_CHAR(CURRENT_DATE, 'YYYY') || '-' || LPAD((FLOOR(RANDOM() * 900) + 100)::TEXT, 3, '0');

    INSERT INTO public.leave_applications (
        id, institute_id, applicant_id, applicant_role, leave_type_id, leave_type,
        start_date, end_date, billable_days, half_day_type,
        reason, status, attachment_url, contact_number, request_code,
        applied_at, created_at, updated_at
    ) VALUES (
        v_req_id, p_institute_id, p_applicant_id, v_applicant_role, v_leave_type_id, v_leave_type_name,
        p_start_date, p_end_date, v_billable_days, p_half_day_type,
        p_reason, 'pending', p_attachment_url, p_contact_number, v_req_code,
        NOW(), NOW(), NOW()
    );

    INSERT INTO public.attendance_audit_logs (
        institute_id, user_id, action, record_type, record_id, new_value, reason
    ) VALUES (
        p_institute_id, p_applicant_id, 'LEAVE_APPLY', 'LEAVE_APPLICATION', v_req_id,
        jsonb_build_object('request_code', v_req_code, 'billable_days', v_billable_days, 'academic_year', v_acad_year), p_reason
    );

    -- Notify approvers in institute
    PERFORM public.fn_emit_role_notifications(
        p_institute_id,
        ARRAY['admin', 'super_admin', 'principal', 'hr_manager'],
        ARRAY['attendance.leave.approve'],
        'Leave Request Pending (' || v_req_code || '): ' || COALESCE(v_applicant_name, 'Team Member'),
        COALESCE(v_applicant_name, 'Applicant') || ' requested ' || v_billable_days || ' day(s) of ' || v_leave_type_name || ' (' || p_start_date || ' to ' || p_end_date || ').',
        'leave_request',
        'Leave & Attendance',
        'normal',
        v_req_id,
        'leave_application',
        '/admin/attendance?tab=2&leave_id=' || v_req_id::TEXT,
        'admin',
        p_applicant_id,
        jsonb_build_object('leave_id', v_req_id, 'request_code', v_req_code)
    );

    RETURN jsonb_build_object(
        'success', TRUE,
        'message', 'Leave application submitted successfully (' || v_billable_days || ' net billable days in ' || v_acad_year || ')',
        'data', jsonb_build_object(
            'id', v_req_id, 'request_code', v_req_code, 'academic_year', v_acad_year,
            'total_calendar_days', v_total_days, 'holidays_excluded', v_holidays_count,
            'overlap_days_excluded', v_overlap_count, 'billable_days', v_billable_days, 'days_count', v_billable_days
        )
    );
END;
$function$;

CREATE OR REPLACE FUNCTION public.fn_process_leave_action(
    p_institute_id uuid,
    p_leave_id uuid,
    p_action character varying,
    p_actor_id uuid,
    p_remarks text DEFAULT NULL::text
)
RETURNS jsonb
LANGUAGE plpgsql
AS $function$
DECLARE
    v_leave RECORD;
    v_new_status VARCHAR;
    v_cur_date DATE;
    v_class_id UUID;
    v_section_id UUID;
    v_actual_used NUMERIC(5, 1);
    v_actual_pending NUMERIC(5, 1);
    v_acad_year VARCHAR;
    v_lt RECORD;
    v_eff_institute UUID;
    v_clean_remarks TEXT := NULLIF(TRIM(COALESCE(p_remarks, '')), '');
BEGIN
    SELECT la.*, COALESCE(la.applicant_role, p.role) AS resolved_role, p.full_name AS applicant_name
    INTO v_leave
    FROM public.leave_applications la
    JOIN public.profiles p ON p.id = la.applicant_id
    WHERE la.id = p_leave_id
      AND (p_institute_id IS NULL OR la.institute_id = p_institute_id);

    IF v_leave.id IS NULL THEN
        RETURN jsonb_build_object('success', FALSE, 'message', 'Leave application not found');
    END IF;

    IF UPPER(p_action) = 'APPROVE' THEN
        IF v_leave.applicant_id = p_actor_id THEN
            RETURN jsonb_build_object('success', FALSE, 'message', 'Applicants cannot self-approve their own leave application');
        END IF;
        v_new_status := 'approved';
    ELSIF UPPER(p_action) = 'REJECT' THEN
        IF v_clean_remarks IS NULL THEN
            RETURN jsonb_build_object('success', FALSE, 'message', 'Rejection reason/remarks are required when rejecting leave');
        END IF;
        v_new_status := 'rejected';
    ELSIF UPPER(p_action) = 'CANCEL' THEN
        v_new_status := 'cancelled';
    ELSE
        RETURN jsonb_build_object('success', FALSE, 'message', 'Invalid action: ' || p_action);
    END IF;

    IF LOWER(v_leave.status) = 'pending' THEN
        NULL;
    ELSIF LOWER(v_leave.status) = 'approved' AND v_new_status = 'cancelled' THEN
        NULL;
    ELSE
        RETURN jsonb_build_object('success', FALSE, 'message', 'Leave application has already been ' || v_leave.status);
    END IF;

    v_eff_institute := COALESCE(p_institute_id, v_leave.institute_id, '11111111-1111-1111-1111-111111111111'::UUID);

    UPDATE public.leave_applications
    SET status = v_new_status,
        approved_by = CASE WHEN v_new_status = 'approved' THEN p_actor_id ELSE approved_by END,
        approved_at = CASE WHEN v_new_status = 'approved' THEN NOW() ELSE approved_at END,
        reviewed_by = p_actor_id,
        reviewed_at = NOW(),
        rejection_reason = CASE WHEN v_new_status = 'rejected' THEN v_clean_remarks ELSE rejection_reason END,
        remarks = COALESCE(v_clean_remarks, remarks),
        updated_at = NOW()
    WHERE id = p_leave_id AND institute_id = v_leave.institute_id;

    IF LOWER(v_leave.status) = 'approved' AND v_new_status = 'cancelled' THEN
        IF LOWER(COALESCE(v_leave.resolved_role, '')) = 'student' THEN
            DELETE FROM public.attendance_daily_records
            WHERE student_id = v_leave.applicant_id
              AND (institute_id = v_eff_institute OR institute_id IS NULL)
              AND attendance_date BETWEEN v_leave.start_date AND v_leave.end_date
              AND UPPER(status) = 'ON_LEAVE'
              AND COALESCE(is_overridden, FALSE) = FALSE;
        ELSE
            DELETE FROM public.attendance_staff_records
            WHERE employee_id = v_leave.applicant_id
              AND (institute_id = v_eff_institute OR institute_id IS NULL)
              AND attendance_date BETWEEN v_leave.start_date AND v_leave.end_date
              AND UPPER(status) = 'ON_LEAVE';
        END IF;
    END IF;

    PERFORM public.fn_recalculate_applicant_leave_applications(v_leave.applicant_id, v_eff_institute);
    v_acad_year := public.fn_resolve_academic_year(v_leave.start_date, v_leave.institute_id);

    FOR v_lt IN (
        SELECT id, name, annual_entitlement
        FROM public.leave_types
        WHERE (institute_id = v_eff_institute OR institute_id IS NULL) AND is_active = TRUE
    ) LOOP
        SELECT COALESCE(SUM(la.billable_days), 0.0) INTO v_actual_used
        FROM public.leave_applications la
        WHERE la.applicant_id = v_leave.applicant_id
          AND (la.leave_type_id = v_lt.id OR UPPER(la.leave_type) = UPPER(v_lt.name))
          AND public.fn_resolve_academic_year(la.start_date, la.institute_id) = v_acad_year
          AND LOWER(la.status) = 'approved';

        SELECT COALESCE(SUM(la.billable_days), 0.0) INTO v_actual_pending
        FROM public.leave_applications la
        WHERE la.applicant_id = v_leave.applicant_id
          AND (la.leave_type_id = v_lt.id OR UPPER(la.leave_type) = UPPER(v_lt.name))
          AND public.fn_resolve_academic_year(la.start_date, la.institute_id) = v_acad_year
          AND LOWER(la.status) = 'pending';

        INSERT INTO public.leave_balances (
            institute_id, user_id, leave_type_id, academic_year,
            allocated_days, used_days, pending_days, carried_forward_days, updated_at
        ) VALUES (
            v_eff_institute, v_leave.applicant_id, v_lt.id, v_acad_year,
            COALESCE(v_lt.annual_entitlement, 12.0), v_actual_used, v_actual_pending, 0.0, NOW()
        )
        ON CONFLICT (institute_id, user_id, leave_type_id, academic_year)
        DO UPDATE SET used_days = EXCLUDED.used_days, pending_days = EXCLUDED.pending_days, updated_at = NOW();
    END LOOP;

    IF v_new_status = 'approved' THEN
        IF LOWER(COALESCE(v_leave.resolved_role, '')) = 'student' THEN
            SELECT class_id, section_id INTO v_class_id, v_section_id
            FROM public.student_class_assignments
            WHERE student_id = v_leave.applicant_id AND (institute_id = v_eff_institute OR institute_id IS NULL)
            ORDER BY (LOWER(COALESCE(status, 'active')) = 'active') DESC, assigned_at DESC NULLS LAST
            LIMIT 1;

            v_cur_date := v_leave.start_date;
            WHILE v_cur_date <= v_leave.end_date LOOP
                INSERT INTO public.attendance_daily_records (
                    institute_id, student_id, class_id, section_id, attendance_date, status, remarks, is_locked, is_all_day, created_by, updated_by
                ) VALUES (
                    v_eff_institute, v_leave.applicant_id, v_class_id, v_section_id, v_cur_date, 'ON_LEAVE',
                    'Approved Leave: ' || v_leave.leave_type || ' (' || COALESCE(v_leave.reason, '') || ')', TRUE, TRUE, p_actor_id, p_actor_id
                )
                ON CONFLICT (institute_id, student_id, attendance_date)
                DO UPDATE SET status = 'ON_LEAVE', remarks = EXCLUDED.remarks, is_locked = TRUE, updated_by = p_actor_id, updated_at = NOW();
                v_cur_date := v_cur_date + 1;
            END LOOP;
        ELSE
            v_cur_date := v_leave.start_date;
            WHILE v_cur_date <= v_leave.end_date LOOP
                INSERT INTO public.attendance_staff_records (
                    institute_id, employee_id, attendance_date, status, remarks, created_by, updated_by
                ) VALUES (
                    v_eff_institute, v_leave.applicant_id, v_cur_date, 'ON_LEAVE',
                    'Approved Leave: ' || v_leave.leave_type || ' (' || COALESCE(v_leave.reason, '') || ')', p_actor_id, p_actor_id
                )
                ON CONFLICT (institute_id, employee_id, attendance_date)
                DO UPDATE SET status = 'ON_LEAVE', remarks = EXCLUDED.remarks, updated_by = p_actor_id, updated_at = NOW();
                v_cur_date := v_cur_date + 1;
            END LOOP;
        END IF;
    END IF;

    INSERT INTO public.attendance_audit_logs (
        institute_id, user_id, action, record_type, record_id, new_value, reason
    ) VALUES (
        v_eff_institute, v_leave.applicant_id,
        'LEAVE_' || UPPER(v_new_status), 'LEAVE_APPLICATION', p_leave_id,
        jsonb_build_object('request_code', v_leave.request_code, 'action', p_action, 'actor_id', p_actor_id), p_remarks
    );

    -- Notify applicant
    IF v_leave.applicant_id <> p_actor_id THEN
        PERFORM public.fn_emit_notification(
            v_eff_institute,
            v_leave.applicant_id,
            'Leave Request ' || INITCAP(v_new_status) || ' (' || COALESCE(v_leave.request_code, 'LV') || ')',
            'Your ' || v_leave.leave_type || ' request (' || v_leave.start_date || ' to ' || v_leave.end_date || ') was ' || v_new_status ||
                CASE WHEN v_clean_remarks IS NOT NULL THEN ': ' || v_clean_remarks ELSE '.' END,
            'leave_decision',
            'Leave & Attendance',
            CASE WHEN v_new_status = 'rejected' THEN 'high' ELSE 'normal' END,
            p_leave_id,
            'leave_application',
            '/admin/attendance?tab=2&leave_id=' || p_leave_id::TEXT,
            'all',
            p_actor_id,
            NULL,
            NULL,
            jsonb_build_object('leave_id', p_leave_id, 'status', v_new_status)
        );
    END IF;

    RETURN jsonb_build_object(
        'success', TRUE,
        'message', 'Leave request ' || v_new_status || ' successfully',
        'data', jsonb_build_object('id', p_leave_id, 'status', v_new_status, 'request_code', v_leave.request_code)
    );
END;
$function$;

-- 6. Space Booking Approval: Pass facility_id to conflict check, require reject reason, notify requester
CREATE OR REPLACE FUNCTION public.fn_space_booking_decide_approval(
    p_booking_id uuid,
    p_institute_id uuid,
    p_action character varying,
    p_user_id uuid,
    p_comments text DEFAULT NULL::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_old_status VARCHAR(30);
    v_new_status VARCHAR(30);
    v_user_name VARCHAR(150);
    v_booking RECORD;
    v_conflict RECORD;
    v_clean_comments TEXT := NULLIF(TRIM(COALESCE(p_comments, '')), '');
    v_requester UUID;
BEGIN
    SELECT * INTO v_booking
    FROM public.space_bookings
    WHERE id = p_booking_id AND institute_id = p_institute_id;

    IF v_booking.id IS NULL THEN
        RETURN jsonb_build_object('success', FALSE, 'message', 'Booking not found');
    END IF;

    v_old_status := v_booking.status;
    v_requester := COALESCE(v_booking.requested_by, v_booking.created_by);

    SELECT full_name INTO v_user_name FROM public.profiles WHERE id = p_user_id;
    IF v_user_name IS NULL THEN v_user_name := 'Administrator'; END IF;

    IF UPPER(p_action) = 'APPROVE' THEN
        SELECT * INTO v_conflict
        FROM public.fn_space_booking_check_conflict(
            p_institute_id,
            v_booking.room_id,
            v_booking.buffer_start_datetime,
            v_booking.buffer_end_datetime,
            p_booking_id,
            TRUE,
            v_booking.facility_id
        );

        IF v_conflict.has_conflict THEN
            UPDATE public.space_bookings SET
                status = 'Conflict',
                is_approved = FALSE,
                rejection_reason = 'Approval conflicted with ' || COALESCE(v_conflict.conflicting_title, 'existing booking'),
                updated_at = NOW()
            WHERE id = p_booking_id;

            UPDATE public.space_booking_approvals SET
                status = 'Conflict',
                approver_user_id = p_user_id,
                comments = 'Automated conflict detection: Space is already booked by ' || COALESCE(v_conflict.conflicting_title, 'another booking'),
                decided_at = NOW()
            WHERE booking_id = p_booking_id;

            INSERT INTO public.space_booking_status_history (
                institute_id, booking_id, previous_status, new_status, changed_by, changed_by_name, remarks
            ) VALUES (
                p_institute_id, p_booking_id, v_old_status, 'Conflict', p_user_id, v_user_name,
                'Approval blocked due to conflict with ' || COALESCE(v_conflict.conflicting_title, 'approved booking')
            );

            RETURN jsonb_build_object(
                'success', FALSE, 'conflict', TRUE, 'booking_id', p_booking_id,
                'previous_status', v_old_status, 'new_status', 'Conflict',
                'message', 'Cannot approve: Space is already booked by "' || COALESCE(v_conflict.conflicting_title, 'existing booking') || '"'
            );
        END IF;

        v_new_status := 'Approved';
        UPDATE public.space_bookings SET
            status = 'Approved', is_approved = TRUE, approved_by = p_user_id, approved_at = NOW(), updated_at = NOW()
        WHERE id = p_booking_id;
        UPDATE public.space_booking_approvals SET
            status = 'Approved', approver_user_id = p_user_id, comments = p_comments, decided_at = NOW()
        WHERE booking_id = p_booking_id;

    ELSIF UPPER(p_action) = 'REJECT' THEN
        IF v_clean_comments IS NULL THEN
            RETURN jsonb_build_object('success', FALSE, 'message', 'Rejection reason is required when rejecting a booking');
        END IF;
        v_new_status := 'Rejected';
        UPDATE public.space_bookings SET
            status = 'Rejected', is_approved = FALSE, rejection_reason = v_clean_comments, updated_at = NOW()
        WHERE id = p_booking_id;
        UPDATE public.space_booking_approvals SET
            status = 'Rejected', approver_user_id = p_user_id, comments = v_clean_comments, decided_at = NOW()
        WHERE booking_id = p_booking_id;

    ELSIF UPPER(p_action) = 'CANCEL' THEN
        v_new_status := 'Cancelled';
        UPDATE public.space_bookings SET
            status = 'Cancelled', cancelled_by = p_user_id, cancelled_at = NOW(), cancellation_reason = p_comments, updated_at = NOW()
        WHERE id = p_booking_id;
    ELSE
        RETURN jsonb_build_object('success', FALSE, 'message', 'Invalid approval action');
    END IF;

    INSERT INTO public.space_booking_status_history (
        institute_id, booking_id, previous_status, new_status, changed_by, changed_by_name, remarks
    ) VALUES (
        p_institute_id, p_booking_id, v_old_status, v_new_status, p_user_id, v_user_name, p_comments
    );

    IF v_requester IS NOT NULL AND v_requester <> p_user_id THEN
        PERFORM public.fn_emit_notification(
            p_institute_id,
            v_requester,
            'Space Booking ' || v_new_status || ': ' || COALESCE(v_booking.title, v_booking.booking_ref),
            'Booking "' || COALESCE(v_booking.title, v_booking.booking_ref) || '" was marked ' || v_new_status ||
                CASE WHEN v_clean_comments IS NOT NULL THEN ' (' || v_clean_comments || ').' ELSE '.' END,
            'booking',
            'Space Booking',
            CASE WHEN v_new_status = 'Rejected' THEN 'high' ELSE 'normal' END,
            p_booking_id,
            'space_booking',
            '/admin/space-booking?booking_id=' || p_booking_id::TEXT,
            'all',
            p_user_id,
            v_user_name
        );
    END IF;

    RETURN jsonb_build_object('success', TRUE, 'conflict', FALSE, 'booking_id', p_booking_id, 'previous_status', v_old_status, 'new_status', v_new_status);
END;
$function$;

-- 7. Corporate Finance Voucher Approve/Reject SP & Unified Pending Approvals Inbox SP
CREATE OR REPLACE FUNCTION public.fn_finance_decide_voucher(
    p_institute_id UUID,
    p_voucher_id UUID,
    p_action TEXT,
    p_actor_id UUID,
    p_reason TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_row public.finance_manual_entries%ROWTYPE;
    v_act TEXT := UPPER(TRIM(COALESCE(p_action, '')));
    v_new_status TEXT;
    v_clean_reason TEXT := NULLIF(TRIM(COALESCE(p_reason, '')), '');
BEGIN
    SELECT * INTO v_row
    FROM public.finance_manual_entries
    WHERE id = p_voucher_id AND institute_id = p_institute_id;

    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Financial voucher not found');
    END IF;

    IF v_act IN ('APPROVE', 'APPROVED') THEN
        IF v_row.created_by IS NOT NULL AND v_row.created_by = p_actor_id THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Creator cannot self-approve a financial voucher');
        END IF;
        v_new_status := 'Approved';
    ELSIF v_act IN ('REJECT', 'REJECTED') THEN
        IF v_clean_reason IS NULL THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Rejection reason is required');
        END IF;
        v_new_status := 'Rejected';
    ELSE
        RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Action must be approve or reject');
    END IF;

    UPDATE public.finance_manual_entries
    SET status = v_new_status,
        rejection_reason = CASE WHEN v_new_status = 'Rejected' THEN v_clean_reason ELSE rejection_reason END,
        approved_by = CASE WHEN v_new_status = 'Approved' THEN p_actor_id ELSE approved_by END,
        approved_at = CASE WHEN v_new_status = 'Approved' THEN NOW() ELSE approved_at END,
        updated_by = p_actor_id,
        updated_at = NOW()
    WHERE id = p_voucher_id
    RETURNING * INTO v_row;

    IF v_row.created_by IS NOT NULL AND v_row.created_by <> p_actor_id THEN
        PERFORM public.fn_emit_notification(
            p_institute_id,
            v_row.created_by,
            'Voucher ' || v_new_status || ': ' || v_row.title,
            'Your ' || v_row.entry_type || ' voucher (' || COALESCE(v_row.reference_no, v_row.title) || ') was ' || LOWER(v_new_status) ||
                CASE WHEN v_clean_reason IS NOT NULL THEN ': ' || v_clean_reason ELSE '.' END,
            'voucher_approval',
            'Finance',
            CASE WHEN v_new_status = 'Rejected' THEN 'high' ELSE 'normal' END,
            p_voucher_id,
            'voucher',
            '/platform/finance?id=' || p_voucher_id::TEXT,
            'all',
            p_actor_id,
            NULL
        );
    END IF;

    RETURN jsonb_build_object('success', TRUE, 'data', to_jsonb(v_row));
END;
$function$;

-- 8. Unified Pending Approvals Queue Reader (across Modules, Support Sessions, Deletions, Leaves, Vouchers, Documents, Notices, Work)
CREATE OR REPLACE FUNCTION public.fn_get_pending_approvals_inbox(
    p_actor_id UUID,
    p_scope TEXT DEFAULT 'platform'
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_items JSONB := '[]'::jsonb;
BEGIN
    SELECT COALESCE(jsonb_agg(item ORDER BY created_at DESC), '[]'::jsonb)
    INTO v_items
    FROM (
        -- 1. Support Sessions pending approval
        SELECT jsonb_build_object(
            'id', s.id::TEXT,
            'domain', 'support_session',
            'domain_label', 'Support Access',
            'title', 'Support Access: ' || COALESCE(i.name, 'Partner Org'),
            'subtitle', COALESCE(s.reason, 'Sensitive support access request'),
            'requester_name', COALESCE(pu.full_name, pu.email, 'Staff'),
            'priority', 'high',
            'status', s.status,
            'institute_id', s.institute_id::TEXT,
            'created_at', s.created_at,
            'action_url', '/platform/support-sessions/' || s.id::TEXT
        ) AS item, s.created_at
        FROM public.support_sessions s
        LEFT JOIN public.institutes i ON i.id = s.institute_id
        LEFT JOIN public.platform_users pu ON pu.id = s.platform_user_id
        WHERE s.status = 'pending_approval' AND p_scope = 'platform'

        UNION ALL
        -- 2. Module Requests pending approval
        SELECT jsonb_build_object(
            'id', mr.id,
            'domain', 'module_request',
            'domain_label', 'Module Request',
            'title', 'Enable Module: ' || COALESCE(m.name, mr.module_id),
            'subtitle', COALESCE(i.name, '') || COALESCE(' â€” ' || NULLIF(mr.reason, ''), ''),
            'requester_name', mr.requested_by_name,
            'priority', LOWER(COALESCE(mr.priority, 'medium')),
            'status', mr.status,
            'institute_id', mr.institute_id::TEXT,
            'created_at', mr.created_at,
            'action_url', '/platform/modules'
        ) AS item, mr.created_at
        FROM public.module_requests mr
        LEFT JOIN public.modules m ON m.id = mr.module_id
        LEFT JOIN public.institutes i ON i.id = mr.institute_id
        WHERE LOWER(COALESCE(mr.status, '')) = 'pending' AND p_scope = 'platform'

        UNION ALL
        -- 3. DPDP Deletion Requests pending review/approval
        SELECT jsonb_build_object(
            'id', dr.id::TEXT,
            'domain', 'dpdp_deletion',
            'domain_label', 'DPDP Erasure',
            'title', 'Data Deletion (' || dr.request_code || '): ' || dr.target_scope,
            'subtitle', COALESCE(dr.target_email, '') || ' â€” ' || dr.reason,
            'requester_name', dr.requester_name,
            'priority', 'high',
            'status', dr.status,
            'institute_id', dr.institute_id::TEXT,
            'created_at', dr.created_at,
            'action_url', '/platform/data-management/deletions'
        ) AS item, dr.created_at
        FROM public.data_deletion_requests dr
        WHERE dr.status IN ('pending_review', 'dependency_checked') AND p_scope = 'platform'

        UNION ALL
        -- 4. Leave Applications pending approval
        SELECT jsonb_build_object(
            'id', la.id::TEXT,
            'domain', 'leave_application',
            'domain_label', 'Leave Approval',
            'title', 'Leave (' || COALESCE(la.request_code, 'LV') || '): ' || la.leave_type,
            'subtitle', la.start_date::TEXT || ' to ' || la.end_date::TEXT || ' (' || la.billable_days || 'd)',
            'requester_name', COALESCE(pr.full_name, 'Applicant'),
            'priority', 'normal',
            'status', la.status,
            'institute_id', la.institute_id::TEXT,
            'created_at', la.created_at,
            'action_url', CASE WHEN p_scope = 'platform' THEN '/platform/hr/attendance?tab=2&leave_id=' || la.id::TEXT ELSE '/admin/attendance?tab=2&leave_id=' || la.id::TEXT END
        ) AS item, la.created_at
        FROM public.leave_applications la
        LEFT JOIN public.profiles pr ON pr.id = la.applicant_id
        WHERE LOWER(COALESCE(la.status, '')) = 'pending'

        UNION ALL
        -- 5. Corporate Vouchers pending approval
        SELECT jsonb_build_object(
            'id', f.id::TEXT,
            'domain', 'finance_voucher',
            'domain_label', 'Voucher Approval',
            'title', f.entry_type || ' Voucher: ' || f.title,
            'subtitle', COALESCE(f.reference_no || ' â€¢ ', '') || 'INR ' || f.amount::TEXT,
            'requester_name', COALESCE(pr.full_name, 'Finance Staff'),
            'priority', CASE WHEN f.amount >= 50000 THEN 'high' ELSE 'normal' END,
            'status', f.status,
            'institute_id', f.institute_id::TEXT,
            'created_at', f.created_at,
            'action_url', CASE WHEN p_scope = 'platform' THEN '/platform/finance?id=' || f.id::TEXT ELSE '/admin/fees?id=' || f.id::TEXT END
        ) AS item, f.created_at
        FROM public.finance_manual_entries f
        LEFT JOIN public.profiles pr ON pr.id = f.created_by
        WHERE LOWER(COALESCE(f.status, '')) = 'pending'

        UNION ALL
        -- 6. Platform Work Items in_review
        SELECT jsonb_build_object(
            'id', w.id::TEXT,
            'domain', 'work_review',
            'domain_label', 'Work Review',
            'title', COALESCE(w.item_code || ' ', '') || w.title,
            'subtitle', 'Awaiting reviewer sign-off',
            'requester_name', COALESCE(pu.full_name, 'Assignee'),
            'priority', LOWER(COALESCE(w.priority, 'medium')),
            'status', w.status,
            'institute_id', w.target_institute_id::TEXT,
            'created_at', w.updated_at,
            'action_url', '/platform/work/board?item_id=' || w.id::TEXT
        ) AS item, w.updated_at AS created_at
        FROM public.platform_work_items w
        LEFT JOIN public.platform_users pu ON pu.id = w.assignee_id
        WHERE w.deleted_at IS NULL AND LOWER(COALESCE(w.status, '')) = 'in_review' AND p_scope = 'platform'

        UNION ALL
        -- 7. Notices pending approval
        SELECT jsonb_build_object(
            'id', n.id::TEXT,
            'domain', 'notice_approval',
            'domain_label', 'Notice Approval',
            'title', n.title,
            'subtitle', 'Category: ' || COALESCE(n.category, 'General'),
            'requester_name', COALESCE(n.author_name, 'Author'),
            'priority', LOWER(COALESCE(n.priority, 'normal')),
            'status', n.status,
            'institute_id', n.institute_id::TEXT,
            'created_at', n.created_at,
            'action_url', CASE WHEN p_scope = 'platform' THEN '/platform/announcements' ELSE '/admin/notices?notice_id=' || n.id::TEXT END
        ) AS item, n.created_at
        FROM public.notices n
        WHERE n.deleted_at IS NULL
          AND LOWER(COALESCE(n.status, '')) IN ('pending_approval', 'pending approval', 'pending')
    ) q;

    RETURN jsonb_build_object('items', v_items, 'total', jsonb_array_length(v_items));
END;
$function$;

-- 9. Staff Salary Advance Default Pending + Dynamic Refund Year
CREATE OR REPLACE FUNCTION public.fn_request_staff_salary_advance(
    p_institute_id uuid,
    p_staff_id uuid,
    p_amount numeric,
    p_purpose_type text,
    p_reason text,
    p_repayment_months integer DEFAULT 3,
    p_user_id uuid DEFAULT NULL::uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_adv_id UUID;
    v_monthly_ded NUMERIC(12,2);
    v_months INT := GREATEST(1, COALESCE(p_repayment_months, 3));
    v_staff_name TEXT;
BEGIN
    IF p_amount IS NULL OR p_amount <= 0 THEN
        RETURN jsonb_build_object('success', FALSE, 'message', 'Advance amount must be greater than zero');
    END IF;
    v_monthly_ded := ROUND(p_amount / v_months, 2);

    SELECT COALESCE(full_name, 'Staff Member') INTO v_staff_name FROM public.profiles WHERE id = p_staff_id LIMIT 1;

    INSERT INTO public.staff_salary_advances (
        institute_id, staff_id, amount, purpose_type, reason,
        repayment_months, monthly_deduction, amount_repaid, status,
        disbursed_at, approved_by
    ) VALUES (
        p_institute_id, p_staff_id, p_amount, p_purpose_type, p_reason,
        v_months, v_monthly_ded, 0.0, 'Pending',
        NULL, NULL
    ) RETURNING id INTO v_adv_id;

    PERFORM public.fn_emit_role_notifications(
        p_institute_id,
        ARRAY['admin', 'super_admin', 'owner', 'accountant'],
        ARRAY['staff_payroll.screen.main.view'],
        'Salary Advance Pending Approval: ' || COALESCE(v_staff_name, 'Staff'),
        COALESCE(v_staff_name, 'Staff') || ' requested salary advance of INR ' || p_amount::TEXT || ' (' || p_purpose_type || ').',
        'voucher_approval',
        'Finance',
        'normal',
        v_adv_id,
        'salary_advance',
        '/admin/fees?tab=payroll&id=' || v_adv_id::TEXT,
        'admin',
        p_user_id,
        jsonb_build_object('advance_id', v_adv_id, 'amount', p_amount)
    );

    RETURN jsonb_build_object(
        'success', TRUE,
        'status', 'Pending',
        'message', 'Salary advance request submitted for finance approval',
        'advance_id', v_adv_id,
        'monthly_deduction', v_monthly_ded
    );
END;
$function$;


-- 10. Ported 36 Missing Student Fee, Badge & Attendance Insight Stored Procedures
CREATE OR REPLACE FUNCTION public.fn_apply_student_concession(p_institute_id uuid, p_student_id uuid, p_invoice_id uuid, p_concession_type text, p_amount numeric, p_reason text, p_user_id uuid DEFAULT NULL::uuid, p_user_name text DEFAULT 'Admin'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_conc_id UUID;
    v_inv_id UUID := p_invoice_id;
BEGIN
    IF v_inv_id IS NULL THEN
        SELECT id INTO v_inv_id
        FROM public.student_fee_invoices
        WHERE student_id = p_student_id AND institute_id = p_institute_id AND balance_amount > 0
        ORDER BY due_date ASC LIMIT 1;
    END IF;

    INSERT INTO public.student_fee_concessions (
        institute_id, student_id, invoice_id, concession_type, amount, reason, approved_by
    ) VALUES (
        p_institute_id, p_student_id, v_inv_id, p_concession_type, p_amount, p_reason, p_user_id
    ) RETURNING id INTO v_conc_id;

    IF v_inv_id IS NOT NULL THEN
        UPDATE public.student_fee_invoices
        SET concession_amount = concession_amount + p_amount,
            total_billed = GREATEST(0.0, total_billed - p_amount),
            balance_amount = GREATEST(0.0, GREATEST(0.0, total_billed - p_amount) - paid_amount),
            status = CASE 
                WHEN paid_amount >= GREATEST(0.0, total_billed - p_amount) AND GREATEST(0.0, total_billed - p_amount) > 0 THEN 'Paid'
                WHEN GREATEST(0.0, GREATEST(0.0, total_billed - p_amount) - paid_amount) = 0.0 THEN 'Paid'
                WHEN paid_amount > 0 THEN 'Partial'
                ELSE status
            END,
            updated_at = NOW()
        WHERE id = v_inv_id AND institute_id = p_institute_id;
    END IF;

    -- Audit Log
    INSERT INTO public.student_fee_audit_logs (
        institute_id, student_id, entity_type, entity_id, action,
        description, amount, performed_by_id, performed_by_name
    ) VALUES (
        p_institute_id, p_student_id, 'CONCESSION', v_conc_id, 'CONCESSION_APPLIED',
        'Applied ' || p_concession_type || ' of ₹' || TO_CHAR(p_amount, 'FM99,99,990.00'),
        p_amount, p_user_id, p_user_name
    );

    RETURN jsonb_build_object(
        'success', true,
        'concession_id', v_conc_id,
        'message', 'Fee concession applied successfully'
    );
END;
$function$
;

CREATE OR REPLACE FUNCTION public.fn_apply_student_penalty(p_institute_id uuid, p_student_id uuid, p_invoice_id uuid, p_penalty_type text, p_amount numeric, p_reason text, p_user_id uuid DEFAULT NULL::uuid, p_user_name text DEFAULT 'Admin'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_pen_id UUID;
    v_inv_id UUID := p_invoice_id;
BEGIN
    IF v_inv_id IS NULL THEN
        SELECT id INTO v_inv_id
        FROM public.student_fee_invoices
        WHERE student_id = p_student_id AND institute_id = p_institute_id
        ORDER BY due_date ASC LIMIT 1;
    END IF;

    INSERT INTO public.student_fee_penalties (
        institute_id, student_id, invoice_id, penalty_type, amount, reason, applied_by
    ) VALUES (
        p_institute_id, p_student_id, v_inv_id, p_penalty_type, p_amount, p_reason, p_user_id
    ) RETURNING id INTO v_pen_id;

    IF v_inv_id IS NOT NULL THEN
        UPDATE public.student_fee_invoices
        SET penalty_amount = penalty_amount + p_amount,
            total_billed = total_billed + p_amount,
            balance_amount = balance_amount + p_amount,
            status = CASE 
                WHEN due_date < CURRENT_DATE AND (balance_amount + p_amount) > 0 THEN 'Overdue'
                WHEN paid_amount > 0 THEN 'Partial'
                ELSE status
            END,
            updated_at = NOW()
        WHERE id = v_inv_id AND institute_id = p_institute_id;
    END IF;

    -- Audit Log
    INSERT INTO public.student_fee_audit_logs (
        institute_id, student_id, entity_type, entity_id, action,
        description, amount, performed_by_id, performed_by_name
    ) VALUES (
        p_institute_id, p_student_id, 'PENALTY', v_pen_id, 'PENALTY_APPLIED',
        'Applied ' || p_penalty_type || ' fine of ₹' || TO_CHAR(p_amount, 'FM99,99,990.00'),
        p_amount, p_user_id, p_user_name
    );

    RETURN jsonb_build_object(
        'success', true,
        'penalty_id', v_pen_id,
        'message', 'Penalty applied successfully'
    );
END;
$function$
;

CREATE OR REPLACE FUNCTION public.fn_bulk_create_student_fee_invoices(p_institute_id uuid, p_class_name text, p_fee_type text, p_fee_plan text, p_academic_year text, p_amount numeric, p_due_date date, p_title text DEFAULT NULL::text, p_notes text DEFAULT NULL::text, p_user_id uuid DEFAULT NULL::uuid, p_user_name text DEFAULT 'Admin'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_sid UUID;
    v_count INT := 0;
BEGIN
    FOR v_sid IN 
        SELECT id FROM public.profiles
        WHERE institute_id = p_institute_id AND role = 'student'
          AND (p_class_name IS NULL OR p_class_name IN ('All Classes', 'All', '') OR class = p_class_name)
    LOOP
        PERFORM public.fn_create_student_fee_invoice(
            p_institute_id, v_sid, p_fee_type, p_fee_plan, p_academic_year,
            p_amount, p_due_date, p_title, p_notes, p_user_id, p_user_name
        );
        v_count := v_count + 1;
    END LOOP;

    RETURN jsonb_build_object(
        'success', true,
        'count', v_count,
        'message', 'Generated ' || v_count || ' invoices for class ' || COALESCE(p_class_name, 'All')
    );
END;
$function$
;

CREATE OR REPLACE FUNCTION public.fn_bulk_generate_student_invoices_v2(p_institute_id uuid, p_target_type text, p_target_class text, p_student_ids jsonb, p_fee_type text, p_fee_plan text, p_academic_year text, p_amount numeric, p_due_date date, p_title text, p_notes text DEFAULT NULL::text, p_user_id uuid DEFAULT NULL::uuid, p_user_name text DEFAULT 'Admin'::text, p_skip_duplicates boolean DEFAULT true)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_sid UUID;
    v_student_count INT := 0;
    v_invoices_created INT := 0;
    v_duplicates_skipped INT := 0;
    v_total_billed NUMERIC(12,2) := 0.0;
    v_seq INT := 0;
    v_inv_num TEXT;
    v_inv_id UUID;
    v_actor_name TEXT := COALESCE(p_user_name, 'Admin');
    v_actor_email TEXT := '';
    v_actor_role TEXT := 'admin';
    v_already_exists BOOLEAN;
BEGIN
    IF p_user_id IS NOT NULL THEN
        SELECT COALESCE(full_name, 'Admin'), COALESCE(email, ''), COALESCE(role, 'admin')
        INTO v_actor_name, v_actor_email, v_actor_role
        FROM public.profiles
        WHERE id = p_user_id;
    END IF;

    FOR v_sid IN 
        SELECT p.id 
        FROM public.profiles p
        WHERE p.institute_id = p_institute_id 
          AND p.role = 'student'
          AND (
            p_target_type = 'ALL'
            OR (p_target_type = 'CLASS' AND (
                p_target_class IS NULL 
                OR p_target_class IN ('All Classes', 'All', '')
                OR p.class = p_target_class
                OR REPLACE(LOWER(COALESCE(p.class, '')), ' ', '') = REPLACE(LOWER(p_target_class), ' ', '')
            ))
            OR (p_target_type = 'INDIVIDUALS' AND (
                p_student_ids ? p.id::TEXT
            ))
          )
    LOOP
        v_student_count := v_student_count + 1;

        IF p_skip_duplicates THEN
            SELECT EXISTS (
                SELECT 1 FROM public.student_fee_invoices
                WHERE student_id = v_sid
                  AND fee_type = p_fee_type
                  AND title = p_title
                  AND academic_year = p_academic_year
                  AND status != 'Cancelled'
            ) INTO v_already_exists;
        ELSE
            v_already_exists := false;
        END IF;

        IF v_already_exists THEN
            v_duplicates_skipped := v_duplicates_skipped + 1;
        ELSE
            SELECT COUNT(*) + 1 INTO v_seq
            FROM public.student_fee_invoices
            WHERE institute_id = p_institute_id;
            v_inv_num := 'INV-2026-' || LPAD(v_seq::text, 5, '0');

            INSERT INTO public.student_fee_invoices (
                institute_id, student_id, invoice_number, title, fee_type, fee_plan,
                academic_year, billing_date, due_date, subtotal, total_billed,
                paid_amount, balance_amount, status, notes, created_at, updated_at
            ) VALUES (
                p_institute_id, v_sid, v_inv_num, p_title, p_fee_type, COALESCE(p_fee_plan, 'Monthly'),
                COALESCE(p_academic_year, '2026-27'), CURRENT_DATE, p_due_date, p_amount, p_amount,
                0.0, p_amount, 'Pending', p_notes, NOW(), NOW()
            ) RETURNING id INTO v_inv_id;

            INSERT INTO public.student_fee_audit_logs (
                institute_id, student_id, entity_type, entity_id, action,
                description, old_status, new_status, amount,
                performed_by_id, performed_by_name, performed_by_email, performed_by_role
            ) VALUES (
                p_institute_id, v_sid, 'INVOICE', v_inv_id, 'INVOICE_GENERATED',
                'Bulk generated invoice ' || v_inv_num || ' for ' || p_title || ' of ₹' || TO_CHAR(p_amount, 'FM99,99,990.00'),
                NULL, 'Pending', p_amount,
                p_user_id, v_actor_name, v_actor_email, v_actor_role
            );

            v_invoices_created := v_invoices_created + 1;
            v_total_billed := v_total_billed + p_amount;
        END IF;
    END LOOP;

    -- Record run telemetry
    INSERT INTO public.student_fee_schedule_runs (
        institute_id, rule_name, triggered_by, triggered_by_name, trigger_type,
        status, invoices_created, students_targeted, duplicates_skipped,
        total_amount_billed, billing_period, due_date, execution_notes, executed_at
    ) VALUES (
        p_institute_id, 'On-Demand Bulk Invoicing (' || COALESCE(p_target_class, p_target_type) || ')',
        p_user_id, v_actor_name, 'BULK_EXECUTE',
        CASE WHEN v_invoices_created > 0 OR v_duplicates_skipped > 0 THEN 'SUCCESS' ELSE 'FAILED' END,
        v_invoices_created, v_student_count, v_duplicates_skipped,
        v_total_billed, TO_CHAR(CURRENT_DATE, 'FMMonth YYYY'), p_due_date,
        'Bulk generated ' || v_invoices_created || ' invoices (Total ₹' || TO_CHAR(v_total_billed, 'FM99,99,990.00') || '). Skipped ' || v_duplicates_skipped || ' duplicates.',
        NOW()
    );

    RETURN jsonb_build_object(
        'success', true,
        'invoices_created', v_invoices_created,
        'students_targeted', v_student_count,
        'duplicates_skipped', v_duplicates_skipped,
        'total_amount_billed', v_total_billed,
        'message', 'Generated ' || v_invoices_created || ' invoices. Skipped ' || v_duplicates_skipped || ' duplicates.'
    );
END;
$function$
;

CREATE OR REPLACE FUNCTION public.fn_bulk_generate_student_invoices_v2(p_institute_id uuid, p_target_type text, p_target_class text, p_student_ids jsonb, p_fee_type text, p_fee_plan text, p_academic_year text, p_amount numeric, p_due_date date, p_title text, p_notes text DEFAULT NULL::text, p_user_id uuid DEFAULT NULL::uuid, p_user_name text DEFAULT 'Admin'::text, p_skip_duplicates boolean DEFAULT true, p_target_section text DEFAULT NULL::text, p_auto_deduct_advance boolean DEFAULT true)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_sid UUID;
    v_s_name TEXT;
    v_s_email TEXT;
    v_s_class TEXT;
    v_s_roll TEXT;
    v_s_adm TEXT;
    v_student_count INT := 0;
    v_invoices_created INT := 0;
    v_duplicates_skipped INT := 0;
    v_total_billed NUMERIC(12,2) := 0.0;
    v_total_advance_deducted NUMERIC(12,2) := 0.0;
    v_net_amount_due NUMERIC(12,2) := 0.0;
    v_fully_settled_count INT := 0;
    v_partial_settled_count INT := 0;
    v_pending_count INT := 0;
    v_student_advance NUMERIC(12,2) := 0.0;
    v_deduct_amount NUMERIC(12,2) := 0.0;
    v_paid NUMERIC(12,2) := 0.0;
    v_balance NUMERIC(12,2) := 0.0;
    v_status TEXT := 'Pending';
    v_inv_notes TEXT;
    v_seq INT := 0;
    v_inv_num TEXT;
    v_inv_id UUID;
    v_rec_num TEXT;
    v_actor_name TEXT := COALESCE(p_user_name, 'Admin');
    v_actor_email TEXT := '';
    v_actor_role TEXT := 'admin';
    v_already_exists BOOLEAN;
    v_generated_invoices JSONB := '[]'::jsonb;
    v_clean_class TEXT := TRIM(COALESCE(p_target_class, ''));
    v_clean_sec TEXT := TRIM(COALESCE(p_target_section, ''));
    v_filter_section BOOLEAN := (v_clean_sec != '' AND v_clean_sec != 'All Sections' AND v_clean_sec != 'All');
BEGIN
    -- Performer lookup
    IF p_user_id IS NOT NULL THEN
        SELECT COALESCE(full_name, 'Admin'), COALESCE(email, ''), COALESCE(role, 'admin')
        INTO v_actor_name, v_actor_email, v_actor_role
        FROM public.profiles
        WHERE id = p_user_id;
    END IF;

    -- Compute starting invoice sequence from MAX
    SELECT COALESCE(MAX(
        CASE 
            WHEN invoice_number ~ '^INV-[0-9]{4}-[0-9]+$' 
            THEN SUBSTRING(invoice_number FROM 10)::INT 
            ELSE 0 
        END
    ), 0) INTO v_seq
    FROM public.student_fee_invoices
    WHERE institute_id = p_institute_id;

    -- Iterate targeted students
    FOR v_sid, v_s_name, v_s_email, v_s_class, v_s_roll, v_s_adm IN 
        SELECT 
            p.id,
            p.full_name,
            COALESCE(p.email, ''),
            COALESCE(ac.name, p.class, ''),
            COALESCE(p.roll_number::text, '-'),
            COALESCE(p.admission_number, 'ADM-' || UPPER(SUBSTRING(p.id::text, 1, 6)))
        FROM public.profiles p
        LEFT JOIN public.student_class_assignments sca ON sca.student_id = p.id AND sca.institute_id = p.institute_id
        LEFT JOIN public.academic_classes ac ON ac.id = sca.class_id
        WHERE p.institute_id = p_institute_id 
          AND p.role = 'student'
          AND (
            p_target_type = 'ALL'
            OR (p_target_type = 'CLASS' AND (
                v_clean_class = '' OR v_clean_class IN ('All Classes', 'All')
                OR p.class = v_clean_class
                OR REPLACE(LOWER(COALESCE(p.class, '')), ' ', '') = REPLACE(LOWER(v_clean_class), ' ', '')
                OR ac.name = v_clean_class
                OR REPLACE(LOWER(COALESCE(ac.name, '')), ' ', '') = REPLACE(LOWER(v_clean_class), ' ', '')
                OR (
                    REGEXP_REPLACE(COALESCE(p.class, ''), '[^0-9]', '', 'g') <> ''
                    AND REGEXP_REPLACE(COALESCE(p.class, ''), '[^0-9]', '', 'g') = REGEXP_REPLACE(v_clean_class, '[^0-9]', '', 'g')
                )
            ))
            OR (p_target_type = 'INDIVIDUALS' AND (
                p_student_ids ? p.id::TEXT
            ))
          )
          AND (
            p_target_type IN ('ALL', 'INDIVIDUALS')
            OR NOT v_filter_section
            OR p.class ILIKE '%' || v_clean_sec || '%'
            OR EXISTS (
                SELECT 1 
                FROM public.student_class_assignments sca_sec 
                JOIN public.academic_sections sec ON sec.id = sca_sec.section_id 
                WHERE sca_sec.student_id = p.id 
                  AND (sec.name ILIKE v_clean_sec OR sec.code ILIKE v_clean_sec OR sec.name ILIKE '%' || v_clean_sec || '%')
            )
          )
        ORDER BY p.full_name ASC
    LOOP
        v_student_count := v_student_count + 1;

        -- Check duplicate
        IF p_skip_duplicates THEN
            SELECT EXISTS (
                SELECT 1 FROM public.student_fee_invoices
                WHERE student_id = v_sid
                  AND fee_type = p_fee_type
                  AND title = p_title
                  AND academic_year = p_academic_year
                  AND status != 'Cancelled'
            ) INTO v_already_exists;
        ELSE
            v_already_exists := false;
        END IF;

        IF v_already_exists THEN
            v_duplicates_skipped := v_duplicates_skipped + 1;
        ELSE
            v_seq := v_seq + 1;
            v_inv_num := 'INV-2026-' || LPAD(v_seq::text, 5, '0');

            -- 1. Compute student's available advance credit balance (Payments - Invoices)
            v_student_advance := 0.0;
            IF p_auto_deduct_advance THEN
                SELECT GREATEST(0.0, 
                    COALESCE((
                        SELECT SUM(amount_paid) 
                        FROM public.student_fee_payments 
                        WHERE student_id = v_sid 
                          AND institute_id = p_institute_id 
                          AND (status IS NULL OR status IN ('SUCCESS', 'COMPLETED', 'VERIFIED_SUCCESS'))
                    ), 0.0) 
                    - 
                    COALESCE((
                        SELECT SUM(total_billed) 
                        FROM public.student_fee_invoices 
                        WHERE student_id = v_sid 
                          AND institute_id = p_institute_id 
                          AND status != 'Cancelled'
                    ), 0.0)
                ) INTO v_student_advance;
            END IF;

            -- 2. Determine advance credit deduction amount
            IF v_student_advance > 0.0 THEN
                v_deduct_amount := LEAST(p_amount, v_student_advance);
            ELSE
                v_deduct_amount := 0.0;
            END IF;

            -- 3. Calculate net remaining balance and status
            v_paid := v_deduct_amount;
            v_balance := p_amount - v_deduct_amount;

            IF v_balance <= 0.0 THEN
                v_status := 'Paid';
            ELSIF v_paid > 0.0 THEN
                v_status := 'Partial';
            ELSE
                v_status := 'Pending';
            END IF;

            -- Build invoice notes
            v_inv_notes := COALESCE(p_notes, 'Bulk Invoiced by ' || v_actor_name);
            IF v_deduct_amount > 0 THEN
                v_inv_notes := v_inv_notes || ' [Auto-deducted ₹' || TO_CHAR(v_deduct_amount, 'FM99,99,990.00') || ' from student advance credit wallet]';
            END IF;

            -- 4. Insert Invoice
            INSERT INTO public.student_fee_invoices (
                institute_id, student_id, invoice_number, title, fee_type, fee_plan,
                academic_year, billing_date, due_date, subtotal, total_billed,
                paid_amount, balance_amount, status, notes, created_at, updated_at
            ) VALUES (
                p_institute_id, v_sid, v_inv_num, p_title, p_fee_type, COALESCE(p_fee_plan, 'Monthly'),
                COALESCE(p_academic_year, '2026-27'), CURRENT_DATE, p_due_date, p_amount, p_amount,
                v_paid, v_balance, v_status, v_inv_notes, NOW(), NOW()
            ) RETURNING id INTO v_inv_id;

            -- 5. If advance credit was applied, generate an advance payment ledger receipt
            IF v_deduct_amount > 0 THEN
                v_rec_num := 'REC-ADV-2026-' || LPAD(ROUND(RANDOM() * 89999 + 10000)::TEXT, 5, '0');

                INSERT INTO public.student_fee_payments (
                    institute_id, student_id, invoice_id, receipt_number,
                    payment_date, payment_mode, amount_paid, transaction_reference,
                    notes, is_reconciled, status, collected_by_id, created_at, updated_at
                ) VALUES (
                    p_institute_id, v_sid, v_inv_id, v_rec_num,
                    CURRENT_DATE, 'Advance Credit Wallet', v_deduct_amount, 'ADV-WALLET-' || SUBSTRING(v_inv_id::text, 1, 8),
                    'Automatic wallet deduction against bulk invoice ' || v_inv_num, true, 'SUCCESS', p_user_id, NOW(), NOW()
                );

                INSERT INTO public.student_fee_audit_logs (
                    institute_id, student_id, entity_type, entity_id, action,
                    description, old_status, new_status, amount,
                    performed_by_id, performed_by_name, performed_by_email, performed_by_role
                ) VALUES (
                    p_institute_id, v_sid, 'PAYMENT', v_inv_id, 'PAYMENT_RECORDED',
                    'Auto-deducted advance credit of ₹' || TO_CHAR(v_deduct_amount, 'FM99,99,990.00') || ' for invoice ' || v_inv_num,
                    NULL, 'SUCCESS', v_deduct_amount,
                    p_user_id, v_actor_name, v_actor_email, v_actor_role
                );
            END IF;

            -- 6. Insert audit log for invoice creation
            INSERT INTO public.student_fee_audit_logs (
                institute_id, student_id, entity_type, entity_id, action,
                description, old_status, new_status, amount,
                performed_by_id, performed_by_name, performed_by_email, performed_by_role
            ) VALUES (
                p_institute_id, v_sid, 'INVOICE', v_inv_id, 'INVOICE_GENERATED',
                'Bulk generated invoice ' || v_inv_num || ' for ' || p_title || ' of ₹' || TO_CHAR(p_amount, 'FM99,99,990.00')
                || CASE WHEN v_deduct_amount > 0 THEN ' (Auto-deducted ₹' || TO_CHAR(v_deduct_amount, 'FM99,99,990.00') || ' from advance wallet; net due: ₹' || TO_CHAR(v_balance, 'FM99,99,990.00') || ')' ELSE '' END,
                NULL, v_status, p_amount,
                p_user_id, v_actor_name, v_actor_email, v_actor_role
            );

            -- 7. Accumulate statistics
            v_invoices_created := v_invoices_created + 1;
            v_total_billed := v_total_billed + p_amount;
            v_total_advance_deducted := v_total_advance_deducted + v_deduct_amount;
            v_net_amount_due := v_net_amount_due + v_balance;

            IF v_status = 'Paid' THEN
                v_fully_settled_count := v_fully_settled_count + 1;
            ELSIF v_status = 'Partial' THEN
                v_partial_settled_count := v_partial_settled_count + 1;
            ELSE
                v_pending_count := v_pending_count + 1;
            END IF;

            -- Add to generated list for email dispatch
            v_generated_invoices := v_generated_invoices || jsonb_build_array(
                jsonb_build_object(
                    'invoice_id', v_inv_id,
                    'invoice_number', v_inv_num,
                    'student_id', v_sid,
                    'student_name', v_s_name,
                    'student_email', v_s_email,
                    'class_name', v_s_class,
                    'roll_number', v_s_roll,
                    'admission_number', v_s_adm,
                    'gross_amount', p_amount,
                    'advance_deducted', v_deduct_amount,
                    'net_payable', v_balance,
                    'remaining_advance', GREATEST(0.0, v_student_advance - v_deduct_amount),
                    'due_date', p_due_date,
                    'status', v_status
                )
            );
        END IF;
    END LOOP;

    -- Record run telemetry in student_fee_schedule_runs
    INSERT INTO public.student_fee_schedule_runs (
        institute_id, rule_name, triggered_by, triggered_by_name, trigger_type,
        status, invoices_created, students_targeted, duplicates_skipped,
        total_amount_billed, advance_credits_applied, net_amount_due, target_section,
        billing_period, due_date, execution_notes, executed_at
    ) VALUES (
        p_institute_id, 
        'On-Demand Bulk Invoicing (' || COALESCE(p_target_class, p_target_type) || CASE WHEN v_filter_section THEN ' - ' || v_clean_sec ELSE '' END || ')',
        p_user_id, v_actor_name, 'BULK_EXECUTE',
        CASE WHEN v_invoices_created > 0 OR v_duplicates_skipped > 0 THEN 'SUCCESS' ELSE 'FAILED' END,
        v_invoices_created, v_student_count, v_duplicates_skipped,
        v_total_billed, v_total_advance_deducted, v_net_amount_due, v_clean_sec,
        TO_CHAR(CURRENT_DATE, 'FMMonth YYYY'), p_due_date,
        'Bulk generated ' || v_invoices_created || ' invoices (Gross ₹' || TO_CHAR(v_total_billed, 'FM99,99,990.00') 
        || ', Advance Wallet Deducted ₹' || TO_CHAR(v_total_advance_deducted, 'FM99,99,990.00')
        || ', Net Due ₹' || TO_CHAR(v_net_amount_due, 'FM99,99,990.00')
        || '). Skipped ' || v_duplicates_skipped || ' duplicates.',
        NOW()
    );

    RETURN jsonb_build_object(
        'success', true,
        'invoices_created', v_invoices_created,
        'students_targeted', v_student_count,
        'duplicates_skipped', v_duplicates_skipped,
        'total_amount_billed', v_total_billed,
        'total_advance_credits_applied', v_total_advance_deducted,
        'net_amount_due', v_net_amount_due,
        'fully_settled_count', v_fully_settled_count,
        'partial_settled_count', v_partial_settled_count,
        'pending_count', v_pending_count,
        'target_section', v_clean_sec,
        'generated_invoices', v_generated_invoices,
        'message', 'Generated ' || v_invoices_created || ' invoices (Gross ₹' || TO_CHAR(v_total_billed, 'FM99,99,990.00') 
            || ', Advance Deducted ₹' || TO_CHAR(v_total_advance_deducted, 'FM99,99,990.00')
            || ', Net Due ₹' || TO_CHAR(v_net_amount_due, 'FM99,99,990.00')
            || '). Skipped ' || v_duplicates_skipped || ' duplicates.'
    );
END;
$function$
;

CREATE OR REPLACE FUNCTION public.fn_bulk_generate_student_invoices_v2(p_institute_id uuid, p_target_type text, p_target_class text, p_student_ids jsonb, p_fee_type text, p_fee_plan text, p_academic_year text, p_amount numeric, p_due_date date, p_title text, p_notes text DEFAULT NULL::text, p_user_id uuid DEFAULT NULL::uuid, p_user_name text DEFAULT 'Admin'::text, p_skip_duplicates boolean DEFAULT true, p_target_section text DEFAULT NULL::text, p_auto_deduct_advance boolean DEFAULT true, p_fee_structure_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_sid UUID;
    v_s_name TEXT;
    v_s_email TEXT;
    v_s_class TEXT;
    v_s_roll TEXT;
    v_s_adm TEXT;
    v_student_count INT := 0;
    v_invoices_created INT := 0;
    v_duplicates_skipped INT := 0;
    v_total_billed NUMERIC(12,2) := 0.0;
    v_total_advance_deducted NUMERIC(12,2) := 0.0;
    v_net_amount_due NUMERIC(12,2) := 0.0;
    v_fully_settled_count INT := 0;
    v_partial_settled_count INT := 0;
    v_pending_count INT := 0;
    v_student_advance NUMERIC(12,2) := 0.0;
    v_deduct_amount NUMERIC(12,2) := 0.0;
    v_paid NUMERIC(12,2) := 0.0;
    v_balance NUMERIC(12,2) := 0.0;
    v_status TEXT := 'Pending';
    v_inv_notes TEXT;
    v_seq INT := 0;
    v_inv_num TEXT;
    v_inv_id UUID;
    v_rec_num TEXT;
    v_pay_token TEXT;
    v_actor_name TEXT := COALESCE(p_user_name, 'Admin');
    v_actor_email TEXT := '';
    v_actor_role TEXT := 'admin';
    v_already_exists BOOLEAN;
    v_generated_invoices JSONB := '[]'::jsonb;
    v_clean_class TEXT := TRIM(COALESCE(p_target_class, ''));
    v_clean_sec TEXT := TRIM(COALESCE(p_target_section, ''));
    v_filter_section BOOLEAN := (v_clean_sec != '' AND v_clean_sec != 'All Sections' AND v_clean_sec != 'All');
BEGIN
    IF p_user_id IS NOT NULL THEN
        SELECT COALESCE(full_name, 'Admin'), COALESCE(email, ''), COALESCE(role, 'admin')
        INTO v_actor_name, v_actor_email, v_actor_role
        FROM public.profiles
        WHERE id = p_user_id;
    END IF;

    SELECT COALESCE(MAX(
        CASE
            WHEN invoice_number ~ '^INV-[0-9]{4}-[0-9]+$'
            THEN SUBSTRING(invoice_number FROM 10)::INT
            ELSE 0
        END
    ), 0) INTO v_seq
    FROM public.student_fee_invoices
    WHERE institute_id = p_institute_id;

    FOR v_sid, v_s_name, v_s_email, v_s_class, v_s_roll, v_s_adm IN
        SELECT
            p.id,
            p.full_name,
            COALESCE(p.email, ''),
            COALESCE(ac.name, p.class, ''),
            COALESCE(p.roll_number::text, '-'),
            COALESCE(p.admission_number, 'ADM-' || UPPER(SUBSTRING(p.id::text, 1, 6)))
        FROM public.profiles p
        LEFT JOIN public.student_class_assignments sca ON sca.student_id = p.id AND sca.institute_id = p.institute_id
        LEFT JOIN public.academic_classes ac ON ac.id = sca.class_id
        WHERE p.institute_id = p_institute_id
          AND p.role = 'student'
          AND (
            p_target_type = 'ALL'
            OR (p_target_type = 'CLASS' AND (
                v_clean_class = '' OR v_clean_class IN ('All Classes', 'All')
                OR p.class = v_clean_class
                OR REPLACE(LOWER(COALESCE(p.class, '')), ' ', '') = REPLACE(LOWER(v_clean_class), ' ', '')
                OR ac.name = v_clean_class
                OR REPLACE(LOWER(COALESCE(ac.name, '')), ' ', '') = REPLACE(LOWER(v_clean_class), ' ', '')
                OR (
                    REGEXP_REPLACE(COALESCE(p.class, ''), '[^0-9]', '', 'g') <> ''
                    AND REGEXP_REPLACE(COALESCE(p.class, ''), '[^0-9]', '', 'g') = REGEXP_REPLACE(v_clean_class, '[^0-9]', '', 'g')
                )
            ))
            OR (p_target_type = 'INDIVIDUALS' AND (
                p_student_ids ? p.id::TEXT
            ))
          )
          AND (
            p_target_type IN ('ALL', 'INDIVIDUALS')
            OR NOT v_filter_section
            OR p.class ILIKE '%' || v_clean_sec || '%'
            OR EXISTS (
                SELECT 1
                FROM public.student_class_assignments sca_sec
                JOIN public.academic_sections sec ON sec.id = sca_sec.section_id
                WHERE sca_sec.student_id = p.id
                  AND (sec.name ILIKE v_clean_sec OR sec.code ILIKE v_clean_sec OR sec.name ILIKE '%' || v_clean_sec || '%')
            )
          )
        ORDER BY p.full_name ASC
    LOOP
        v_student_count := v_student_count + 1;

        IF p_skip_duplicates THEN
            SELECT EXISTS (
                SELECT 1 FROM public.student_fee_invoices
                WHERE student_id = v_sid
                  AND institute_id = p_institute_id
                  AND fee_type = p_fee_type
                  AND title = p_title
                  AND academic_year = p_academic_year
                  AND status != 'Cancelled'
            ) INTO v_already_exists;
        ELSE
            v_already_exists := FALSE;
        END IF;

        IF v_already_exists THEN
            v_duplicates_skipped := v_duplicates_skipped + 1;
        ELSE
            v_seq := v_seq + 1;
            v_inv_num := 'INV-' || TO_CHAR(NOW(), 'YYYY') || '-' || LPAD(v_seq::text, 5, '0');
            v_pay_token := 'pay_' || encode(gen_random_bytes(24), 'hex');

            v_student_advance := CASE WHEN p_auto_deduct_advance THEN public.fn_get_student_wallet_balance(p_institute_id, v_sid) ELSE 0.0 END;
            v_deduct_amount := CASE WHEN v_student_advance > 0.0 THEN LEAST(p_amount, v_student_advance) ELSE 0.0 END;
            v_paid := v_deduct_amount;
            v_balance := ROUND(p_amount - v_deduct_amount, 2);

            v_status := CASE
                WHEN v_balance <= 0.0 THEN 'Paid'
                WHEN v_paid > 0.0 THEN 'Partial'
                ELSE 'Pending'
            END;

            v_inv_notes := COALESCE(p_notes, 'Bulk Invoiced by ' || v_actor_name);
            IF v_deduct_amount > 0 THEN
                v_inv_notes := v_inv_notes || ' [Auto-adjusted ₹' || TO_CHAR(v_deduct_amount, 'FM99,99,990.00') || ' from Student Wallet]';
            END IF;

            INSERT INTO public.student_fee_invoices (
                institute_id, student_id, invoice_number, title, fee_type, fee_plan,
                academic_year, billing_date, due_date, subtotal, total_billed,
                paid_amount, balance_amount, status, notes, payment_token,
                payment_token_created_at, fee_structure_id, created_at, updated_at
            ) VALUES (
                p_institute_id, v_sid, v_inv_num, p_title, p_fee_type, COALESCE(p_fee_plan, 'Monthly'),
                COALESCE(p_academic_year, '2026-27'), CURRENT_DATE, p_due_date, p_amount, p_amount,
                v_paid, v_balance, v_status, v_inv_notes, v_pay_token,
                NOW(), p_fee_structure_id, NOW(), NOW()
            ) RETURNING id INTO v_inv_id;

            IF v_deduct_amount > 0 THEN
                v_rec_num := 'REC-ADV-' || TO_CHAR(NOW(), 'YYYY') || '-' || LPAD(ROUND(RANDOM() * 89999 + 10000)::INT::TEXT, 5, '0');

                INSERT INTO public.student_fee_payments (
                    institute_id, student_id, invoice_id, receipt_number,
                    payment_date, payment_method, amount_paid, transaction_reference,
                    remarks, status, status_remarks, recorded_by, created_at, updated_at
                ) VALUES (
                    p_institute_id, v_sid, v_inv_id, v_rec_num,
                    NOW(), 'Advance Credit Wallet', v_deduct_amount, 'ADV-WALLET-' || SUBSTRING(v_inv_id::text, 1, 8),
                    'Automatic Wallet adjustment against bulk invoice ' || v_inv_num, 'SUCCESS',
                    'Auto-adjusted from Student Wallet on bulk invoice generation', p_user_id, NOW(), NOW()
                );

                INSERT INTO public.student_fee_audit_logs (
                    institute_id, student_id, entity_type, entity_id, action,
                    description, old_status, new_status, amount,
                    performed_by_id, performed_by_name, performed_by_email, performed_by_role
                ) VALUES (
                    p_institute_id, v_sid, 'WALLET', v_inv_id, 'WALLET_AUTO_ADJUSTED',
                    'Auto-adjusted Student Wallet credit of ₹' || TO_CHAR(v_deduct_amount, 'FM99,99,990.00') || ' for invoice ' || v_inv_num,
                    'Pending', v_status, v_deduct_amount,
                    p_user_id, v_actor_name, v_actor_email, v_actor_role
                );
            END IF;

            INSERT INTO public.student_fee_audit_logs (
                institute_id, student_id, entity_type, entity_id, action,
                description, old_status, new_status, amount,
                performed_by_id, performed_by_name, performed_by_email, performed_by_role
            ) VALUES (
                p_institute_id, v_sid, 'INVOICE', v_inv_id, 'INVOICE_GENERATED',
                'Bulk generated invoice ' || v_inv_num || ' for ' || p_title || ' of ₹' || TO_CHAR(p_amount, 'FM99,99,990.00')
                || CASE WHEN v_deduct_amount > 0 THEN ' (Auto-adjusted ₹' || TO_CHAR(v_deduct_amount, 'FM99,99,990.00') || ' from Wallet; net due ₹' || TO_CHAR(v_balance, 'FM99,99,990.00') || ')' ELSE '' END,
                NULL, v_status, p_amount,
                p_user_id, v_actor_name, v_actor_email, v_actor_role
            );

            v_invoices_created := v_invoices_created + 1;
            v_total_billed := v_total_billed + p_amount;
            v_total_advance_deducted := v_total_advance_deducted + v_deduct_amount;
            v_net_amount_due := v_net_amount_due + v_balance;

            IF v_status = 'Paid' THEN
                v_fully_settled_count := v_fully_settled_count + 1;
            ELSIF v_status = 'Partial' THEN
                v_partial_settled_count := v_partial_settled_count + 1;
            ELSE
                v_pending_count := v_pending_count + 1;
            END IF;

            v_generated_invoices := v_generated_invoices || jsonb_build_array(
                jsonb_build_object(
                    'invoice_id', v_inv_id,
                    'invoice_number', v_inv_num,
                    'payment_token', v_pay_token,
                    'public_payment_url', '/pay/invoice/' || v_pay_token,
                    'student_id', v_sid,
                    'student_name', v_s_name,
                    'student_email', v_s_email,
                    'class_name', v_s_class,
                    'roll_number', v_s_roll,
                    'admission_number', v_s_adm,
                    'gross_amount', p_amount,
                    'advance_deducted', v_deduct_amount,
                    'net_payable', v_balance,
                    'remaining_advance', public.fn_get_student_wallet_balance(p_institute_id, v_sid),
                    'due_date', p_due_date,
                    'status', v_status,
                    'fee_structure_id', p_fee_structure_id
                )
            );
        END IF;
    END LOOP;

    INSERT INTO public.student_fee_schedule_runs (
        institute_id, rule_name, triggered_by, triggered_by_name, trigger_type,
        status, invoices_created, students_targeted, duplicates_skipped,
        total_amount_billed, advance_credits_applied, net_amount_due, target_section,
        billing_period, due_date, fee_structure_id, execution_notes, executed_at
    ) VALUES (
        p_institute_id,
        'On-Demand Bulk Invoicing (' || COALESCE(p_target_class, p_target_type) || CASE WHEN v_filter_section THEN ' - ' || v_clean_sec ELSE '' END || ')',
        p_user_id, v_actor_name, 'BULK_EXECUTE',
        CASE WHEN v_invoices_created > 0 OR v_duplicates_skipped > 0 THEN 'SUCCESS' ELSE 'FAILED' END,
        v_invoices_created, v_student_count, v_duplicates_skipped,
        v_total_billed, v_total_advance_deducted, v_net_amount_due, v_clean_sec,
        TO_CHAR(CURRENT_DATE, 'FMMonth YYYY'), p_due_date, p_fee_structure_id,
        'Bulk generated ' || v_invoices_created || ' invoices (Gross ₹' || TO_CHAR(v_total_billed, 'FM99,99,990.00')
        || ', Wallet Adjusted ₹' || TO_CHAR(v_total_advance_deducted, 'FM99,99,990.00')
        || ', Net Due ₹' || TO_CHAR(v_net_amount_due, 'FM99,99,990.00')
        || '). Skipped ' || v_duplicates_skipped || ' duplicates.',
        NOW()
    );

    RETURN jsonb_build_object(
        'success', true,
        'invoices_created', v_invoices_created,
        'students_targeted', v_student_count,
        'duplicates_skipped', v_duplicates_skipped,
        'total_amount_billed', v_total_billed,
        'total_advance_credits_applied', v_total_advance_deducted,
        'net_amount_due', v_net_amount_due,
        'fully_settled_count', v_fully_settled_count,
        'partial_settled_count', v_partial_settled_count,
        'pending_count', v_pending_count,
        'target_section', v_clean_sec,
        'fee_structure_id', p_fee_structure_id,
        'generated_invoices', v_generated_invoices,
        'message', 'Generated ' || v_invoices_created || ' invoices (Gross ₹' || TO_CHAR(v_total_billed, 'FM99,99,990.00')
            || ', Wallet Adjusted ₹' || TO_CHAR(v_total_advance_deducted, 'FM99,99,990.00')
            || ', Net Due ₹' || TO_CHAR(v_net_amount_due, 'FM99,99,990.00')
            || '). Skipped ' || v_duplicates_skipped || ' duplicates.'
    );
END;
$function$
;

CREATE OR REPLACE FUNCTION public.fn_bulk_student_fee_action(p_institute_id uuid, p_action text, p_student_ids uuid[], p_notes text, p_user_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $function$
BEGIN
    RETURN public.fn_bulk_student_fee_action(p_institute_id, p_action, p_student_ids, p_user_id, p_notes);
END;
$function$
;

CREATE OR REPLACE FUNCTION public.fn_bulk_student_fee_action(p_institute_id uuid, p_action text, p_student_ids uuid[], p_user_id uuid, p_notes text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_count INT := 0;
    v_sid UUID;
BEGIN
    IF p_action = 'send_reminder' THEN
        FOREACH v_sid IN ARRAY p_student_ids LOOP
            INSERT INTO public.student_fee_audit_logs (
                institute_id, student_id, entity_type, entity_id, action,
                description, performed_by_id, performed_by_name, performed_by_role
            ) VALUES (
                p_institute_id, v_sid, 'INVOICE', v_sid, 'REMINDER_SENT',
                'Payment reminder queued: ' || COALESCE(p_notes, 'Standard Fee Due Notice'),
                p_user_id, 'System Scheduler', 'System'
            );
            v_count := v_count + 1;
        END LOOP;
        RETURN jsonb_build_object('success', true, 'count', v_count, 'message', 'Payment reminders queued for ' || v_count || ' students');

    ELSIF p_action = 'mark_paid' THEN
        UPDATE public.student_fee_invoices
        SET paid_amount = total_billed,
            balance_amount = 0.0,
            status = 'Paid',
            updated_at = NOW()
        WHERE institute_id = p_institute_id 
          AND student_id = ANY(p_student_ids) 
          AND status IN ('Pending', 'Partial', 'Overdue');
        
        GET DIAGNOSTICS v_count = ROW_COUNT;
        RETURN jsonb_build_object('success', true, 'count', v_count, 'message', 'Marked invoices as Paid for selected students');

    ELSIF p_action = 'void_invoices' THEN
        DELETE FROM public.student_fee_invoices
        WHERE institute_id = p_institute_id 
          AND student_id = ANY(p_student_ids) 
          AND status IN ('Pending', 'Overdue');
        
        GET DIAGNOSTICS v_count = ROW_COUNT;
        RETURN jsonb_build_object('success', true, 'count', v_count, 'message', 'Voided ' || v_count || ' pending/overdue invoices');
    END IF;

    RETURN jsonb_build_object('success', false, 'message', 'Unknown bulk action: ' || p_action);
END;
$function$
;

CREATE OR REPLACE FUNCTION public.fn_calculate_next_fee_schedule_run(p_frequency text, p_schedule_day integer, p_from_time timestamp with time zone DEFAULT now())
 RETURNS timestamp with time zone
 LANGUAGE plpgsql
 IMMUTABLE
AS $function$
DECLARE
    v_target_day INT := GREATEST(1, LEAST(31, COALESCE(p_schedule_day, 25)));
    v_cand DATE;
    v_curr_year INT := EXTRACT(YEAR FROM p_from_time)::INT;
    v_curr_month INT := EXTRACT(MONTH FROM p_from_time)::INT;
    v_curr_day INT := EXTRACT(DAY FROM p_from_time)::INT;
    v_next_month INT;
    v_next_year INT;
BEGIN
    IF UPPER(p_frequency) = 'ONE_TIME' THEN
        RETURN NULL;
    ELSIF UPPER(p_frequency) = 'QUARTERLY' THEN
        -- Add 3 months
        RETURN (p_from_time + INTERVAL '3 months');
    ELSIF UPPER(p_frequency) = 'HALF_YEARLY' THEN
        -- Add 6 months
        RETURN (p_from_time + INTERVAL '6 months');
    ELSIF UPPER(p_frequency) = 'ANNUALLY' THEN
        -- Add 1 year
        RETURN (p_from_time + INTERVAL '1 year');
    ELSE
        -- Default MONTHLY
        IF v_curr_day < v_target_day THEN
            -- Can run this month on v_target_day
            BEGIN
                v_cand := MAKE_DATE(v_curr_year, v_curr_month, v_target_day);
            EXCEPTION WHEN OTHERS THEN
                -- If day exceeds month max (e.g. 31 in Feb), take last day of month
                v_cand := (DATE_TRUNC('month', p_from_time::DATE) + INTERVAL '1 month - 1 day')::DATE;
            END;
        ELSE
            -- Run next month on v_target_day
            v_next_month := v_curr_month + 1;
            v_next_year := v_curr_year;
            IF v_next_month > 12 THEN
                v_next_month := 1;
                v_next_year := v_curr_year + 1;
            END IF;
            BEGIN
                v_cand := MAKE_DATE(v_next_year, v_next_month, v_target_day);
            EXCEPTION WHEN OTHERS THEN
                v_cand := (MAKE_DATE(v_next_year, v_next_month, 1) + INTERVAL '1 month - 1 day')::DATE;
            END;
        END IF;
        RETURN (v_cand::TIMESTAMP + TIME '06:00:00') AT TIME ZONE 'UTC';
    END IF;
END;
$function$
;

CREATE OR REPLACE FUNCTION public.fn_clone_fee_structure_to_cohort(p_institute_id uuid, p_source_class text, p_source_section text DEFAULT 'All Sections'::text, p_target_class text DEFAULT NULL::text, p_target_section text DEFAULT 'All Sections'::text, p_markup_percent numeric DEFAULT 0.0, p_user_id uuid DEFAULT NULL::uuid, p_user_name text DEFAULT 'Finance Administrator'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    rec RECORD;
    v_cloned_count INT := 0;
    v_clean_target_class TEXT := COALESCE(NULLIF(p_target_class, ''), p_source_class);
    v_clean_target_section TEXT := COALESCE(NULLIF(p_target_section, ''), 'All Sections');
    v_new_amount NUMERIC(12,2);
BEGIN
    IF p_source_class IS NULL OR p_source_class = '' THEN
        RETURN jsonb_build_object('success', false, 'message', 'Source class is required for cloning');
    END IF;

    IF v_clean_target_class = p_source_class AND v_clean_target_section = p_source_section THEN
        RETURN jsonb_build_object('success', false, 'message', 'Target class and section cannot be identical to source');
    END IF;

    FOR rec IN 
        SELECT *
        FROM public.student_fee_structures
        WHERE institute_id = p_institute_id
          AND status = 'ACTIVE'
          AND class_grade = p_source_class
          AND (p_source_section = 'All Sections' OR section_name = p_source_section OR section_name = 'All Sections')
    LOOP
        v_new_amount := ROUND(rec.amount * (1.0 + (COALESCE(p_markup_percent, 0.0) / 100.0)), 2);

        INSERT INTO public.student_fee_structures (
            institute_id, fee_name, fee_type, class_grade, section_name,
            billing_cycle, frequency_type, amount, due_day_of_cycle,
            grace_period_days, late_fine_amount, late_fine_type,
            is_mandatory, is_refundable, description, academic_year
        ) VALUES (
            p_institute_id,
            rec.fee_name,
            rec.fee_type,
            v_clean_target_class,
            v_clean_target_section,
            rec.billing_cycle,
            rec.frequency_type,
            v_new_amount,
            rec.due_day_of_cycle,
            rec.grace_period_days,
            rec.late_fine_amount,
            rec.late_fine_type,
            rec.is_mandatory,
            rec.is_refundable,
            COALESCE(rec.description, '') || ' (Cloned from ' || p_source_class || ' ' || p_source_section || ')',
            rec.academic_year
        );

        v_cloned_count := v_cloned_count + 1;
    END LOOP;

    -- Audit log
    INSERT INTO public.student_fee_audit_logs (
        institute_id, student_id, action, entity_type,
        performed_by_id, performed_by_name, description
    ) VALUES (
        p_institute_id, NULL, 'FEE_STRUCTURE_CLONED', 'FEE_STRUCTURE',
        p_user_id, p_user_name,
        'Cloned ' || v_cloned_count || ' fee heads from ' || p_source_class || ' (' || p_source_section || ') to ' || v_clean_target_class || ' (' || v_clean_target_section || ') with ' || COALESCE(p_markup_percent, 0.0) || '% adjustment'
    );

    RETURN jsonb_build_object(
        'success', true,
        'message', 'Successfully cloned ' || v_cloned_count || ' fee heads to ' || v_clean_target_class || ' (' || v_clean_target_section || ')',
        'cloned_count', v_cloned_count,
        'target_class', v_clean_target_class,
        'target_section', v_clean_target_section
    );
END;
$function$
;

CREATE OR REPLACE FUNCTION public.fn_collect_student_fee_payment(p_institute_id uuid, p_student_id uuid, p_invoice_id uuid, p_amount numeric, p_payment_method text, p_transaction_reference text, p_remarks text, p_user_id uuid, p_user_name text DEFAULT 'Finance Officer'::text, p_user_role text DEFAULT 'Finance Officer'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_rec_num TEXT;
    v_wallet_rec_num TEXT;
    v_inv_id UUID := p_invoice_id;
    v_pay_id UUID;
    v_wallet_pay_id UUID;
    v_inv RECORD;
    v_remaining NUMERIC(12,2) := ROUND(COALESCE(p_amount, 0.0), 2);
    v_inv_apply NUMERIC(12,2) := 0.0;
    v_wallet_credited NUMERIC(12,2) := 0.0;
    v_new_paid NUMERIC(12,2);
    v_new_bal NUMERIC(12,2);
    v_new_status TEXT;
    v_tx_ref TEXT := COALESCE(NULLIF(TRIM(p_transaction_reference), ''), 'ADM-' || TO_CHAR(NOW(), 'YYYYMMDDHH24MISS'));
    v_new_wallet NUMERIC(12,2) := 0.0;
BEGIN
    IF v_remaining <= 0 THEN
        RETURN jsonb_build_object('success', false, 'message', 'Payment amount must be greater than zero');
    END IF;

    -- Auto allocate first open invoice only if not explicitly passed
    IF v_inv_id IS NULL THEN
        SELECT id INTO v_inv_id
        FROM public.student_fee_invoices
        WHERE student_id = p_student_id
          AND institute_id = p_institute_id
          AND COALESCE(status, '') <> 'Cancelled'
          AND balance_amount > 0
        ORDER BY due_date ASC NULLS LAST, created_at ASC
        LIMIT 1;
    END IF;

    IF v_inv_id IS NOT NULL THEN
        SELECT * INTO v_inv
        FROM public.student_fee_invoices
        WHERE id = v_inv_id AND institute_id = p_institute_id
        FOR UPDATE;

        IF FOUND AND v_inv.balance_amount > 0 THEN
            v_inv_apply := LEAST(v_inv.balance_amount, v_remaining);
            v_remaining := ROUND(v_remaining - v_inv_apply, 2);

            v_rec_num := public.fn_next_student_fee_receipt_number(p_institute_id);
            INSERT INTO public.student_fee_payments (
                institute_id, student_id, invoice_id, receipt_number, amount_paid,
                payment_method, transaction_reference, payment_date, status, status_remarks,
                remarks, recorded_by, created_at, updated_at
            ) VALUES (
                p_institute_id, p_student_id, v_inv.id, v_rec_num, v_inv_apply,
                COALESCE(NULLIF(TRIM(p_payment_method), ''), 'Cash'), v_tx_ref, NOW(), 'SUCCESS',
                'Collected by ' || COALESCE(p_user_name, 'Finance Officer'),
                COALESCE(NULLIF(TRIM(p_remarks), ''), 'Fee collected for ' || v_inv.invoice_number),
                p_user_id, NOW(), NOW()
            ) RETURNING id INTO v_pay_id;

            v_new_paid := ROUND(v_inv.paid_amount + v_inv_apply, 2);
            v_new_bal := GREATEST(0.0, ROUND(v_inv.total_billed - v_new_paid, 2));
            v_new_status := CASE WHEN v_new_bal <= 0.0 AND v_inv.total_billed > 0 THEN 'Paid' ELSE 'Partial' END;

            UPDATE public.student_fee_invoices
            SET paid_amount = v_new_paid,
                balance_amount = v_new_bal,
                status = v_new_status,
                updated_at = NOW()
            WHERE id = v_inv.id AND institute_id = p_institute_id;

            INSERT INTO public.student_fee_audit_logs (
                institute_id, student_id, entity_type, entity_id, action,
                description, old_status, new_status, amount,
                performed_by_id, performed_by_name, performed_by_role, created_at
            ) VALUES (
                p_institute_id, p_student_id, 'PAYMENT', v_pay_id, 'PAYMENT_COLLECTED',
                'Collected payment ' || v_rec_num || ' (' || COALESCE(p_payment_method, 'Cash') || ') of ₹' || TO_CHAR(v_inv_apply, 'FM99,99,990.00') || ' for ' || v_inv.invoice_number,
                v_inv.status, v_new_status, v_inv_apply,
                p_user_id, p_user_name, p_user_role, NOW()
            );
        END IF;
    END IF;

    -- Credit ANY remaining surplus to Student Wallet!
    IF v_remaining > 0 THEN
        v_wallet_credited := v_remaining;
        v_wallet_rec_num := public.fn_next_student_fee_receipt_number(p_institute_id);
        IF v_rec_num IS NULL THEN
            v_rec_num := v_wallet_rec_num;
        END IF;

        INSERT INTO public.student_fee_payments (
            institute_id, student_id, invoice_id, receipt_number, amount_paid,
            payment_method, transaction_reference, payment_date, status, status_remarks,
            remarks, recorded_by, created_at, updated_at
        ) VALUES (
            p_institute_id, p_student_id, NULL, v_wallet_rec_num, v_wallet_credited,
            COALESCE(NULLIF(TRIM(p_payment_method), ''), 'Cash'), v_tx_ref, NOW(), 'SUCCESS',
            'Overpayment surplus credited to Student Wallet (auto-applies to next invoice)',
            COALESCE(NULLIF(TRIM(p_remarks), ''), 'Overpayment wallet advance credit'),
            p_user_id, NOW(), NOW()
        ) RETURNING id INTO v_wallet_pay_id;

        IF v_pay_id IS NULL THEN
            v_pay_id := v_wallet_pay_id;
        END IF;

        INSERT INTO public.student_fee_audit_logs (
            institute_id, student_id, entity_type, entity_id, action,
            description, old_status, new_status, amount,
            performed_by_id, performed_by_name, performed_by_role, created_at
        ) VALUES (
            p_institute_id, p_student_id, 'WALLET', v_wallet_pay_id, 'WALLET_CREDIT',
            'Overpayment surplus of ₹' || TO_CHAR(v_wallet_credited, 'FM99,99,990.00') || ' credited to Student Wallet (' || COALESCE(p_payment_method, 'Cash') || ')',
            'Active', 'SUCCESS', v_wallet_credited,
            p_user_id, p_user_name, p_user_role, NOW()
        );
    END IF;

    v_new_wallet := public.fn_get_student_wallet_balance(p_institute_id, p_student_id);

    RETURN jsonb_build_object(
        'success', true,
        'message', CASE
            WHEN v_wallet_credited > 0 AND v_inv_apply > 0 THEN
                'Payment recorded! Invoice settled & ₹' || TO_CHAR(v_wallet_credited, 'FM99,99,990.00') || ' excess credited to Student Wallet.'
            WHEN v_wallet_credited > 0 THEN
                '₹' || TO_CHAR(v_wallet_credited, 'FM99,99,990.00') || ' credited to Student Wallet.'
            ELSE
                'Payment recorded successfully'
        END,
        'wallet_credited', v_wallet_credited,
        'new_wallet_balance', v_new_wallet,
        'receipt', jsonb_build_object(
            'id', v_pay_id,
            'receipt_number', v_rec_num,
            'amount_paid', ROUND(p_amount, 2),
            'invoice_id', v_inv_id
        )
    );
END;
$function$
;

CREATE OR REPLACE FUNCTION public.fn_create_student_fee_invoice(p_institute_id uuid, p_student_id uuid, p_fee_type text, p_fee_plan text, p_academic_year text, p_amount numeric, p_due_date date, p_title text DEFAULT NULL::text, p_notes text DEFAULT NULL::text, p_user_id uuid DEFAULT NULL::uuid, p_user_name text DEFAULT 'Admin'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_seq INT := 0;
    v_inv_num TEXT;
    v_inv_id UUID;
    v_pay_token TEXT;
    v_title TEXT := COALESCE(NULLIF(TRIM(p_title), ''), p_fee_type || ' - ' || COALESCE(p_academic_year, '2026-27'));
    v_advance_avail NUMERIC(12,2) := 0.0;
    v_deduct NUMERIC(12,2) := 0.0;
    v_balance NUMERIC(12,2) := ROUND(COALESCE(p_amount, 0.0), 2);
    v_status TEXT := 'Pending';
    v_notes TEXT := p_notes;
    v_receipt_num TEXT;
    v_pay_id UUID;
BEGIN
    SELECT COALESCE(
        MAX(NULLIF(regexp_replace(invoice_number, '^INV-[0-9]{4}-', ''), '')::INT),
        0
    ) + 1 INTO v_seq
    FROM public.student_fee_invoices
    WHERE institute_id = p_institute_id
      AND invoice_number ~ '^INV-[0-9]{4}-[0-9]+$';

    LOOP
        v_inv_num := 'INV-' || TO_CHAR(NOW(), 'YYYY') || '-' || LPAD(v_seq::TEXT, 5, '0');
        EXIT WHEN NOT EXISTS (
            SELECT 1 FROM public.student_fee_invoices
            WHERE institute_id = p_institute_id AND invoice_number = v_inv_num
        );
        v_seq := v_seq + 1;
    END LOOP;

    v_pay_token := 'pay_' || encode(gen_random_bytes(24), 'hex');
    v_advance_avail := public.fn_get_student_wallet_balance(p_institute_id, p_student_id);

    IF v_advance_avail > 0 AND v_balance > 0 THEN
        v_deduct := LEAST(v_balance, v_advance_avail);
        v_balance := ROUND(v_balance - v_deduct, 2);
        v_status := CASE WHEN v_balance <= 0 THEN 'Paid' ELSE 'Partial' END;
        v_notes := TRIM(COALESCE(v_notes, '')) || CASE WHEN COALESCE(TRIM(v_notes), '') <> '' THEN ' ' ELSE '' END
            || '[Auto-adjusted ₹' || TO_CHAR(v_deduct, 'FM99,99,990.00') || ' from Student Wallet]';
    END IF;

    INSERT INTO public.student_fee_invoices (
        institute_id, student_id, invoice_number, title, fee_type,
        fee_plan, academic_year, billing_date, due_date, subtotal,
        total_billed, paid_amount, balance_amount, status, notes, payment_token, payment_token_created_at
    ) VALUES (
        p_institute_id, p_student_id, v_inv_num, v_title, p_fee_type,
        COALESCE(NULLIF(TRIM(p_fee_plan), ''), 'Monthly'), COALESCE(NULLIF(TRIM(p_academic_year), ''), '2026-27'),
        CURRENT_DATE, p_due_date, p_amount,
        p_amount, v_deduct, v_balance, v_status, v_notes, v_pay_token, NOW()
    ) RETURNING id INTO v_inv_id;

    IF v_deduct > 0 THEN
        v_receipt_num := 'REC-ADV-' || TO_CHAR(NOW(), 'YYYY') || '-' || LPAD((FLOOR(RANDOM() * 90000 + 10000))::INT::TEXT, 5, '0');

        INSERT INTO public.student_fee_payments (
            institute_id, student_id, invoice_id, receipt_number, amount_paid,
            payment_method, transaction_reference, payment_date, status, status_remarks, remarks, recorded_by
        ) VALUES (
            p_institute_id, p_student_id, v_inv_id, v_receipt_num, v_deduct,
            'Advance Credit Wallet', 'ADV-NEW-INV-' || SUBSTRING(v_inv_id::TEXT, 1, 8),
            NOW(), 'SUCCESS', 'Auto-adjusted from Student Wallet on invoice generation',
            'Automatic Wallet deduction for invoice ' || v_inv_num, p_user_id
        ) RETURNING id INTO v_pay_id;

        INSERT INTO public.student_fee_audit_logs (
            institute_id, student_id, entity_type, entity_id, action,
            description, old_status, new_status, amount, performed_by_id, performed_by_name
        ) VALUES (
            p_institute_id, p_student_id, 'WALLET', v_pay_id, 'WALLET_AUTO_ADJUSTED',
            'Auto-applied ₹' || TO_CHAR(v_deduct, 'FM99,99,990.00') || ' from Student Wallet onto new invoice ' || v_inv_num,
            'Pending', v_status, v_deduct, p_user_id, p_user_name
        );
    END IF;

    INSERT INTO public.student_fee_audit_logs (
        institute_id, student_id, entity_type, entity_id, action,
        description, old_status, new_status, amount, performed_by_id, performed_by_name
    ) VALUES (
        p_institute_id, p_student_id, 'INVOICE', v_inv_id, 'INVOICE_GENERATED',
        'Generated invoice ' || v_inv_num || ' for ' || p_fee_type || ' of ₹' || TO_CHAR(p_amount, 'FM99,99,990.00')
        || CASE WHEN v_deduct > 0 THEN ' (Auto-adjusted ₹' || TO_CHAR(v_deduct, 'FM99,99,990.00') || ' via Student Wallet; net due ₹' || TO_CHAR(v_balance, 'FM99,99,990.00') || ')' ELSE '' END,
        NULL, v_status, p_amount, p_user_id, p_user_name
    );

    RETURN jsonb_build_object(
        'success', true,
        'message', 'Invoice generated successfully' || CASE WHEN v_deduct > 0 THEN ' and ₹' || TO_CHAR(v_deduct, 'FM99,99,990.00') || ' auto-adjusted from Wallet' ELSE '' END,
        'invoice_id', v_inv_id,
        'invoice_number', v_inv_num,
        'payment_token', v_pay_token,
        'advance_deducted', v_deduct,
        'balance_remaining', v_balance,
        'remaining_advance', public.fn_get_student_wallet_balance(p_institute_id, p_student_id),
        'status', v_status
    );
END;
$function$
;

CREATE OR REPLACE FUNCTION public.fn_create_student_fee_payment_intent(p_institute_id uuid, p_student_id uuid, p_invoice_id uuid DEFAULT NULL::uuid, p_invoice_ids uuid[] DEFAULT NULL::uuid[], p_amount numeric DEFAULT 0.0, p_payment_method text DEFAULT 'UPI'::text, p_notes text DEFAULT NULL::text, p_actor_id uuid DEFAULT NULL::uuid, p_actor_name text DEFAULT 'User'::text, p_actor_email text DEFAULT ''::text, p_actor_role text DEFAULT 'student'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_student_name TEXT := 'Student';
    v_qr_mins INT := 5;
    v_grace_mins INT := 2;
    v_win_mins INT := 10;
    v_max_extra INT := 99;
    v_unique_enabled BOOLEAN := TRUE;
    v_inst_name TEXT := 'EduSHAMIIT Academy';
    v_vpa TEXT;
    v_beneficiary TEXT;
    v_base_paise BIGINT;
    v_extra_paise INT := 0;
    v_total_paise BIGINT;
    v_total_amount NUMERIC(12,2);
    v_intent_ref TEXT;
    v_now TIMESTAMPTZ := NOW();
    v_expires_at TIMESTAMPTZ;
    v_grace_expires_at TIMESTAMPTZ;
    v_primary_inv_id UUID := p_invoice_id;
    v_target_ids UUID[] := p_invoice_ids;
    v_intent_id UUID;
    v_rec_num TEXT;
    v_upi_uri TEXT;
    v_metadata JSONB;
BEGIN
    IF p_amount IS NULL OR p_amount <= 0 THEN
        RETURN jsonb_build_object('success', false, 'message', 'Payment amount must be greater than zero');
    END IF;

    SELECT COALESCE(full_name, 'Student') INTO v_student_name
    FROM public.profiles
    WHERE id = p_student_id AND institute_id = p_institute_id
    LIMIT 1;

    SELECT COALESCE(name, 'EduSHAMIIT Academy') INTO v_inst_name
    FROM public.institutes
    WHERE id = p_institute_id
    LIMIT 1;

    SELECT
        COALESCE(qr_validity_minutes, 5),
        COALESCE(grace_period_minutes, 2),
        COALESCE(unique_paise_window_minutes, 10),
        COALESCE(max_additional_paise, 99),
        COALESCE(unique_paise_enabled, TRUE),
        COALESCE(NULLIF(TRIM(institution_display_name), ''), v_inst_name)
    INTO v_qr_mins, v_grace_mins, v_win_mins, v_max_extra, v_unique_enabled, v_inst_name
    FROM public.institution_payment_settings
    WHERE institute_id = p_institute_id
    LIMIT 1;

    SELECT vpa, COALESCE(NULLIF(TRIM(beneficiary_name), ''), v_inst_name)
    INTO v_vpa, v_beneficiary
    FROM public.institute_upi_accounts
    WHERE institute_id = p_institute_id AND is_active = TRUE
    ORDER BY is_default DESC, created_at ASC
    LIMIT 1;

    IF v_vpa IS NULL THEN
        SELECT upi_id, COALESCE(NULLIF(TRIM(account_holder_name), ''), v_inst_name)
        INTO v_vpa, v_beneficiary
        FROM public.institute_payment_configs
        WHERE institute_id = p_institute_id
        LIMIT 1;
    END IF;

    v_vpa := COALESCE(NULLIF(TRIM(v_vpa), ''), 'edushamiit@okaxis');
    v_beneficiary := COALESCE(NULLIF(TRIM(v_beneficiary), ''), v_inst_name);

    -- Normalize target invoice IDs
    IF v_primary_inv_id IS NOT NULL AND (v_target_ids IS NULL OR CARDINALITY(v_target_ids) = 0) THEN
        v_target_ids := ARRAY[v_primary_inv_id];
    ELSIF v_primary_inv_id IS NULL AND v_target_ids IS NOT NULL AND CARDINALITY(v_target_ids) > 0 THEN
        v_primary_inv_id := v_target_ids[1];
    END IF;

    IF v_primary_inv_id IS NULL THEN
        SELECT id INTO v_primary_inv_id
        FROM public.student_fee_invoices
        WHERE institute_id = p_institute_id
          AND student_id = p_student_id
          AND COALESCE(status, '') <> 'Cancelled'
          AND balance_amount > 0
        ORDER BY due_date ASC NULLS LAST, created_at ASC
        LIMIT 1;
    END IF;

    -- Concurrency-safe unique paise allocation inside rolling window
    v_base_paise := ROUND(p_amount * 100)::BIGINT;
    IF v_unique_enabled AND v_max_extra > 0 THEN
        SELECT candidate INTO v_extra_paise
        FROM generate_series(1, LEAST(v_max_extra, 99)) AS candidate
        WHERE NOT EXISTS (
            SELECT 1
            FROM public.payment_intents pi
            WHERE pi.institute_id = p_institute_id
              AND pi.total_amount_paise = (v_base_paise + candidate)
              AND pi.status IN ('PENDING', 'AWAITING_VERIFICATION', 'VERIFYING')
              AND pi.created_at >= (v_now - make_interval(mins => GREATEST(v_win_mins, 1)))
        )
        ORDER BY candidate ASC
        LIMIT 1;

        v_extra_paise := COALESCE(v_extra_paise, 0);
    END IF;

    v_total_paise := v_base_paise + v_extra_paise;
    v_total_amount := ROUND(v_total_paise / 100.0, 2);

    v_intent_ref := 'EDU' || TO_CHAR(v_now AT TIME ZONE 'UTC', 'YYYYMMDDHH24MI') || UPPER(SUBSTRING(REPLACE(gen_random_uuid()::TEXT, '-', ''), 1, 4));
    v_expires_at := v_now + make_interval(mins => GREATEST(v_qr_mins, 1));
    v_grace_expires_at := v_expires_at + make_interval(mins => GREATEST(v_grace_mins, 1));

    v_metadata := jsonb_build_object(
        'notes', COALESCE(NULLIF(TRIM(p_notes), ''), 'Student Fee Collection'),
        'student_name', v_student_name,
        'payment_method', COALESCE(NULLIF(TRIM(p_payment_method), ''), 'UPI'),
        'base_amount', ROUND(p_amount, 2),
        'unique_paise', v_extra_paise,
        'total_amount', v_total_amount,
        'invoice_ids', CASE WHEN v_target_ids IS NOT NULL AND CARDINALITY(v_target_ids) > 0 THEN to_jsonb(v_target_ids) ELSE '[]'::jsonb END
    );

    INSERT INTO public.payment_intents (
        institute_id, student_id, invoice_id, intent_reference, base_amount_paise,
        total_amount_paise, unique_paise, currency, upi_vpa, payment_method, status,
        expires_at, grace_expires_at, metadata, created_at, updated_at
    ) VALUES (
        p_institute_id, p_student_id, v_primary_inv_id, v_intent_ref, v_base_paise,
        v_total_paise, v_extra_paise, 'INR', v_vpa, COALESCE(NULLIF(TRIM(p_payment_method), ''), 'UPI'),
        'PENDING', v_expires_at, v_grace_expires_at, v_metadata, v_now, v_now
    ) RETURNING id INTO v_intent_id;

    -- Track waiting confirmation entry in student_fee_payments so Student & Admin see live QR state
    v_rec_num := 'REC-UPI-' || LPAD((FLOOR(RANDOM() * 89999 + 10000))::INT::TEXT, 5, '0');
    INSERT INTO public.student_fee_payments (
        institute_id, student_id, invoice_id, receipt_number, amount_paid,
        payment_method, transaction_reference, status, status_remarks, remarks, recorded_by, created_at, updated_at
    ) VALUES (
        p_institute_id, p_student_id, v_primary_inv_id, v_rec_num, v_total_amount,
        'UPI', v_intent_ref, 'WAITING_CONFIRMATION',
        'Dynamic UPI QR generated (' || v_intent_ref || ') — awaiting Payment Bridge / bank confirmation',
        COALESCE(NULLIF(TRIM(p_notes), ''), 'Dynamic UPI QR payment intent'),
        COALESCE(p_actor_id, p_student_id), v_now, v_now
    );

    INSERT INTO public.student_fee_audit_logs (
        institute_id, student_id, entity_type, entity_id, action,
        description, old_status, new_status, amount,
        performed_by_id, performed_by_name, performed_by_email, performed_by_role, created_at
    ) VALUES (
        p_institute_id, p_student_id, 'PAYMENT', v_intent_id, 'UPI_QR_CREATED',
        'Dynamic UPI QR created for ₹' || TO_CHAR(v_total_amount, 'FM99,99,990.00') || ' (Ref: ' || v_intent_ref || '). Waiting confirmation.',
        'Pending', 'WAITING_CONFIRMATION', v_total_amount,
        p_actor_id, p_actor_name, p_actor_email, p_actor_role, v_now
    );

    v_upi_uri := 'upi://pay?pa=' || v_vpa
        || '&pn=' || REPLACE(v_beneficiary, ' ', '%20')
        || '&am=' || TO_CHAR(v_total_amount, 'FM9999990.00')
        || '&cu=INR'
        || '&tr=' || v_intent_ref
        || '&tn=Fee%20Payment%20' || v_intent_ref;

    RETURN jsonb_build_object(
        'success', true,
        'intent_id', v_intent_id,
        'intent_reference', v_intent_ref,
        'student_id', p_student_id,
        'student_name', v_student_name,
        'invoice_id', v_primary_inv_id,
        'base_amount', ROUND(p_amount, 2),
        'unique_paise', v_extra_paise,
        'extra_paise_amount', ROUND(v_extra_paise / 100.0, 2),
        'total_amount', v_total_amount,
        'total_amount_paise', v_total_paise,
        'currency', 'INR',
        'upi_vpa', v_vpa,
        'payee_name', v_beneficiary,
        'upi_uri', v_upi_uri,
        'qr_timer_seconds', GREATEST(v_qr_mins, 1) * 60,
        'grace_timer_seconds', GREATEST(v_grace_mins, 1) * 60,
        'total_window_seconds', (GREATEST(v_qr_mins, 1) + GREATEST(v_grace_mins, 1)) * 60,
        'created_at', v_now,
        'expires_at', v_expires_at,
        'grace_expires_at', v_grace_expires_at,
        'status', 'PENDING'
    );
END;
$function$
;

CREATE OR REPLACE FUNCTION public.fn_delete_student_fee_structure(p_institute_id uuid, p_structure_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $function$
BEGIN
    DELETE FROM public.student_fee_structures
    WHERE id = p_structure_id AND institute_id = p_institute_id;

    RETURN jsonb_build_object(
        'success', true,
        'message', 'Fee structure deleted successfully'
    );
END;
$function$
;

CREATE OR REPLACE FUNCTION public.fn_evaluate_and_update_student_badges(p_institute_id uuid, p_student_id uuid)
 RETURNS void
 LANGUAGE plpgsql
AS $function$
DECLARE
    v_rec RECORD;
    v_existing_id UUID;
    v_existing_progress NUMERIC;
    v_calculated_progress NUMERIC;
    v_subject_name TEXT;
    v_min_average NUMERIC;
    v_min_days INT;
    v_target_count INT;
    v_min_percentage NUMERIC;
    v_min_subjects INT;
    v_class_name TEXT;
    v_student_avg NUMERIC;
    v_topper_avg NUMERIC;
    v_hw_count INT;
    v_streak INT;
    v_borrows_count INT;
    v_stem_avg_count INT;
    v_stem_rec RECORD;
    v_unlocked_xp INT := 0;
    v_current_xp INT := 0;
    v_has_changes BOOLEAN := FALSE;
    v_attendance_pct NUMERIC;
BEGIN
    -- Loop through all achievements defined for the institute with rules configured
    FOR v_rec IN 
        SELECT id, name, rule_type, rule_params, xp_reward
        FROM public.achievements 
        WHERE institute_id = p_institute_id AND rule_type IS NOT NULL
    LOOP
        -- Check if student already has earned this badge at 100.0%
        SELECT id, progress INTO v_existing_id, v_existing_progress
        FROM public.student_achievements
        WHERE institute_id = p_institute_id AND student_id = p_student_id AND achievement_id = v_rec.id;

        IF v_existing_progress >= 100.0 THEN
            CONTINUE;
        END IF;

        v_calculated_progress := 0.0;

        -- Evaluate progress based on rule_type
        IF v_rec.rule_type = 'subject_average' THEN
            v_subject_name := v_rec.rule_params->>'subject_name';
            v_min_average := COALESCE((v_rec.rule_params->>'min_average')::NUMERIC, 90.0);

            IF v_subject_name IS NOT NULL AND v_subject_name <> '' THEN
                v_calculated_progress := (public.fn_calculate_subject_average(p_institute_id, p_student_id, v_subject_name) / v_min_average) * 100.0;
            ELSE
                -- Any exam score >= 90% (max exam pct)
                DECLARE
                    v_max_exam_pct NUMERIC := 0.0;
                    v_exam_pct NUMERIC;
                    v_sub_rec RECORD;
                BEGIN
                    FOR v_sub_rec IN 
                        SELECT es.score, e.total_marks
                        FROM public.exam_submissions es
                        JOIN public.exams e ON es.exam_id = e.id
                        WHERE es.student_id = p_student_id AND es.status = 'graded' AND e.total_marks > 0
                    LOOP
                        v_exam_pct := (v_sub_rec.score / v_sub_rec.total_marks) * 100.0;
                        IF v_exam_pct > v_max_exam_pct THEN
                            v_max_exam_pct := v_exam_pct;
                        END IF;
                    END LOOP;

                    FOR v_sub_rec IN 
                        SELECT r.marks_obtained, r.total_marks
                        FROM public.results r
                        WHERE r.institute_id = p_institute_id AND r.student_id = p_student_id AND r.total_marks > 0
                    LOOP
                        v_exam_pct := (v_sub_rec.marks_obtained / v_sub_rec.total_marks) * 100.0;
                        IF v_exam_pct > v_max_exam_pct THEN
                            v_max_exam_pct := v_exam_pct;
                        END IF;
                    END LOOP;

                    v_calculated_progress := (v_max_exam_pct / v_min_average) * 100.0;
                END;
            END IF;

        ELSIF v_rec.rule_type = 'class_topper' THEN
            SELECT class INTO v_class_name FROM public.profiles WHERE id = p_student_id;
            IF v_class_name IS NOT NULL AND v_class_name <> '' THEN
                SELECT COALESCE(avg_score, 0.0) INTO v_student_avg FROM public.student_profile_stats WHERE student_id = p_student_id;
                SELECT COALESCE(MAX(avg_score), 0.0) INTO v_topper_avg FROM public.student_profile_stats WHERE institute_id = p_institute_id AND class = v_class_name;
                
                IF v_topper_avg > 0.0 THEN
                    IF v_student_avg >= v_topper_avg THEN
                        v_calculated_progress := 100.0;
                    ELSE
                        v_calculated_progress := (v_student_avg / v_topper_avg) * 100.0;
                    END IF;
                END IF;
            END IF;

        ELSIF v_rec.rule_type = 'attendance_pct' THEN
            v_min_percentage := COALESCE((v_rec.rule_params->>'min_percentage')::NUMERIC, 100.0);
            SELECT COALESCE(attendance_pct, 0.0) INTO v_attendance_pct FROM public.student_profile_stats WHERE student_id = p_student_id;
            
            v_calculated_progress := (v_attendance_pct / v_min_percentage) * 100.0;

        ELSIF v_rec.rule_type = 'homework_submissions' THEN
            v_target_count := COALESCE((v_rec.rule_params->>'count')::INT, 5);
            SELECT COUNT(*) INTO v_hw_count FROM public.homework_submissions WHERE student_id = p_student_id AND status = 'graded';
            
            v_calculated_progress := (v_hw_count::NUMERIC / v_target_count::NUMERIC) * 100.0;

        ELSIF v_rec.rule_type = 'streak_days' THEN
            v_min_days := COALESCE((v_rec.rule_params->>'min_days')::INT, 18);
            SELECT COALESCE(learning_streak, 0) INTO v_streak FROM public.profiles WHERE id = p_student_id;
            
            v_calculated_progress := (v_streak::NUMERIC / v_min_days::NUMERIC) * 100.0;

        ELSIF v_rec.rule_type = 'library_borrows' THEN
            v_target_count := COALESCE((v_rec.rule_params->>'count')::INT, 10);
            SELECT COUNT(*) INTO v_borrows_count FROM public.library_borrows WHERE student_id = p_student_id;
            
            v_calculated_progress := (v_borrows_count::NUMERIC / v_target_count::NUMERIC) * 100.0;

        ELSIF v_rec.rule_type = 'science_prodigy' THEN
            v_min_average := COALESCE((v_rec.rule_params->>'min_average')::NUMERIC, 90.0);
            v_min_subjects := COALESCE((v_rec.rule_params->>'min_subjects')::INT, 2);
            v_stem_avg_count := 0;

            -- Check Mathematics, Physics, Chemistry, Biology, Computer Science
            FOR v_stem_rec IN 
                SELECT s.name
                FROM public.subjects s
                WHERE s.institute_id = p_institute_id 
                  AND LOWER(TRIM(s.name)) IN ('mathematics', 'physics', 'chemistry', 'biology', 'computer science')
            LOOP
                IF public.fn_calculate_subject_average(p_institute_id, p_student_id, v_stem_rec.name) >= v_min_average THEN
                    v_stem_avg_count := v_stem_avg_count + 1;
                END IF;
            END LOOP;

            v_calculated_progress := (v_stem_avg_count::NUMERIC / v_min_subjects::NUMERIC) * 100.0;
        END IF;

        v_calculated_progress := ROUND(LEAST(100.0, GREATEST(0.0, v_calculated_progress)), 1);

        -- If record exists and progress didn't change, do nothing
        IF v_existing_id IS NOT NULL AND COALESCE(v_existing_progress, 0.0) = v_calculated_progress THEN
            CONTINUE;
        END IF;

        v_has_changes := TRUE;

        IF v_calculated_progress >= 100.0 THEN
            -- Unlock achievement!
            IF v_existing_id IS NOT NULL THEN
                UPDATE public.student_achievements 
                SET progress = 100.0, earned_at = NOW() 
                WHERE id = v_existing_id;
            ELSE
                INSERT INTO public.student_achievements (institute_id, student_id, achievement_id, progress, earned_at)
                VALUES (p_institute_id, p_student_id, v_rec.id, 100.0, NOW());
            END IF;

            -- Accumulate XP
            v_unlocked_xp := v_unlocked_xp + v_rec.xp_reward;

            -- Write XP transaction record
            INSERT INTO public.xp_transactions (institute_id, student_id, amount, source_type, source_id, description)
            VALUES (p_institute_id, p_student_id, v_rec.xp_reward, 'achievement', v_rec.id, 'Achievement unlocked: ' || v_rec.name);

            -- Send notification
            INSERT INTO public.notifications (institute_id, user_id, title, body, type, reference_id)
            VALUES (p_institute_id, p_student_id, '🏆 Achievement Unlocked: ' || v_rec.name, 'You earned ' || v_rec.xp_reward || ' XP! Keep it up! 🎉', 'achievement', v_rec.id);
        ELSE
            -- Update progress < 100.0
            IF v_existing_id IS NOT NULL THEN
                UPDATE public.student_achievements 
                SET progress = v_calculated_progress, earned_at = NULL 
                WHERE id = v_existing_id;
            ELSE
                INSERT INTO public.student_achievements (institute_id, student_id, achievement_id, progress, earned_at)
                VALUES (p_institute_id, p_student_id, v_rec.id, v_calculated_progress, NULL);
            END IF;
        END IF;
    END LOOP;

    -- Update profiles.xp_points in one write if new badges unlocked
    IF v_unlocked_xp > 0 THEN
        SELECT COALESCE(xp_points, 0) INTO v_current_xp FROM public.profiles WHERE id = p_student_id;
        UPDATE public.profiles SET xp_points = v_current_xp + v_unlocked_xp WHERE id = p_student_id;
    END IF;
END;
$function$
;

CREATE OR REPLACE FUNCTION public.fn_evaluate_cohort_due_fee_heads(p_institute_id uuid, p_class_grade text, p_section_name text DEFAULT 'All Sections'::text, p_academic_year text DEFAULT '2026 - 2027'::text, p_reference_date date DEFAULT CURRENT_DATE)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_cls TEXT := COALESCE(NULLIF(p_class_grade, ''), 'All Classes');
    v_sec TEXT := COALESCE(NULLIF(p_section_name, ''), 'All Sections');
    v_ref_date DATE := COALESCE(p_reference_date, CURRENT_DATE);
    v_ref_month_start DATE := date_trunc('month', v_ref_date)::date;
    v_ref_month_end DATE := (date_trunc('month', v_ref_date) + interval '1 month - 1 day')::date;
    
    v_due_heads JSONB := '[]'::jsonb;
    v_future_heads JSONB := '[]'::jsonb;
    v_completed_heads JSONB := '[]'::jsonb;

    v_head RECORD;
    v_inst RECORD;
    v_inst_date DATE;
    v_inst_label TEXT;
    v_inst_seq INT;
    v_inst_amount NUMERIC;
    v_is_due BOOLEAN;
    v_days_diff INT;
    v_already_billed BOOLEAN;
    v_late_penalty_note TEXT;
BEGIN
    FOR v_head IN
        WITH ranked_heads AS (
            SELECT 
                s.id, s.fee_name, s.fee_type, s.class_grade, s.section_name,
                s.billing_cycle, s.frequency_type, s.amount, s.due_day_of_cycle,
                s.grace_period_days, s.late_fine_amount, s.late_fine_type,
                s.is_mandatory, s.is_refundable, s.status, s.academic_year,
                s.academic_start_date, s.installment_dates, s.reminder_stages,
                CASE 
                    WHEN LOWER(TRIM(s.class_grade)) = LOWER(TRIM(v_cls)) 
                         AND LOWER(TRIM(s.section_name)) = LOWER(TRIM(v_sec)) THEN 1
                    WHEN LOWER(TRIM(s.class_grade)) = LOWER(TRIM(v_cls)) 
                         AND (LOWER(TRIM(s.section_name)) IN ('all sections', 'all', '') OR s.section_name IS NULL) THEN 2
                    WHEN LOWER(TRIM(s.class_grade)) IN ('all classes', 'all', '') OR s.class_grade IS NULL THEN 3
                    ELSE 99
                END AS cohort_rank,
                ROW_NUMBER() OVER (
                    PARTITION BY LOWER(TRIM(s.fee_name)) 
                    ORDER BY 
                        CASE 
                            WHEN LOWER(TRIM(s.class_grade)) = LOWER(TRIM(v_cls)) 
                                 AND LOWER(TRIM(s.section_name)) = LOWER(TRIM(v_sec)) THEN 1
                            WHEN LOWER(TRIM(s.class_grade)) = LOWER(TRIM(v_cls)) 
                                 AND (LOWER(TRIM(s.section_name)) IN ('all sections', 'all', '') OR s.section_name IS NULL) THEN 2
                            WHEN LOWER(TRIM(s.class_grade)) IN ('all classes', 'all', '') OR s.class_grade IS NULL THEN 3
                            ELSE 99
                        END ASC,
                        s.updated_at DESC
                ) AS rank_in_name
            FROM public.student_fee_structures s
            WHERE s.institute_id = p_institute_id
              AND s.status = 'ACTIVE'
              AND (s.academic_year = p_academic_year OR s.academic_year IS NULL)
              AND (
                  (LOWER(TRIM(s.class_grade)) = LOWER(TRIM(v_cls)) AND (LOWER(TRIM(s.section_name)) = LOWER(TRIM(v_sec)) OR LOWER(TRIM(s.section_name)) IN ('all sections', 'all', '') OR s.section_name IS NULL))
                  OR (LOWER(TRIM(s.class_grade)) = LOWER(TRIM(v_cls)))
                  OR (LOWER(TRIM(s.class_grade)) IN ('all classes', 'all', '') OR s.class_grade IS NULL)
              )
        )
        SELECT * FROM ranked_heads WHERE rank_in_name = 1 ORDER BY cohort_rank ASC, fee_name ASC
    LOOP
        -- Penalty formatting note
        IF v_head.late_fine_amount > 0 THEN
            v_late_penalty_note := 'Late fee of ₹' || v_head.late_fine_amount::text || ' (' || v_head.late_fine_type || ') applies after ' || v_head.grace_period_days::text || ' days grace period.';
        ELSE
            v_late_penalty_note := 'No late fine surcharge configured.';
        END IF;

        -- Iterate through the installment dates of this fee head
        v_is_due := FALSE;
        IF v_head.installment_dates IS NOT NULL AND jsonb_array_length(v_head.installment_dates) > 0 THEN
            FOR v_inst IN 
                SELECT 
                    (item->>'seq')::int AS seq,
                    item->>'label' AS label,
                    COALESCE(NULLIF(item->>'date', ''), NULLIF(item->>'due_date', ''))::date AS due_date,
                    COALESCE((item->>'amount')::numeric, v_head.amount) AS inst_amount
                FROM jsonb_array_elements(v_head.installment_dates) AS item
                WHERE COALESCE(NULLIF(item->>'date', ''), NULLIF(item->>'due_date', '')) IS NOT NULL
                ORDER BY COALESCE(NULLIF(item->>'date', ''), NULLIF(item->>'due_date', ''))::date ASC
            LOOP
                v_inst_date := v_inst.due_date;
                v_days_diff := v_inst_date - v_ref_date;

                -- Check if an invoice was already generated for this cohort for this fee head and installment date
                SELECT EXISTS (
                    SELECT 1 FROM public.student_fee_invoices inv
                    JOIN public.profiles st ON st.id = inv.student_id
                    WHERE inv.institute_id = p_institute_id
                      AND (inv.fee_structure_id = v_head.id OR LOWER(TRIM(inv.title)) = LOWER(TRIM(v_head.fee_name || ' (' || v_inst.label || ')')))
                      AND inv.due_date = v_inst_date
                      AND inv.status != 'CANCELLED'
                      AND (v_cls = 'All Classes' OR st.class = v_cls OR EXISTS (
                          SELECT 1 FROM public.student_class_assignments sca
                          JOIN public.academic_classes ac ON ac.id = sca.class_id
                          WHERE sca.student_id = st.id AND ac.name = v_cls
                      ))
                    LIMIT 1
                ) INTO v_already_billed;

                -- If installment falls within current month or within next 30 days or is overdue but not billed
                IF NOT v_already_billed AND (
                    (v_inst_date >= v_ref_month_start AND v_inst_date <= v_ref_month_end)
                    OR (v_days_diff >= -30 AND v_days_diff <= 35)
                ) THEN
                    v_is_due := TRUE;
                    v_due_heads := v_due_heads || jsonb_build_object(
                        'fee_structure_id', v_head.id,
                        'fee_name', v_head.fee_name,
                        'fee_type', v_head.fee_type,
                        'billing_cycle', v_head.billing_cycle,
                        'frequency_type', v_head.frequency_type,
                        'installment_seq', v_inst.seq,
                        'installment_label', v_inst.label,
                        'due_date', v_inst.due_date,
                        'days_diff', v_days_diff,
                        'amount', v_inst.inst_amount,
                        'suggested_title', v_head.fee_name || ' (' || v_inst.label || ')',
                        'late_fine_amount', v_head.late_fine_amount,
                        'late_fine_type', v_head.late_fine_type,
                        'late_penalty_note', v_late_penalty_note,
                        'grace_period_days', v_head.grace_period_days,
                        'is_mandatory', v_head.is_mandatory,
                        'cohort_rank', v_head.cohort_rank
                    );
                    -- Handled current active installment, don't double count for this head
                    EXIT;
                ELSIF v_already_billed THEN
                    v_completed_heads := v_completed_heads || jsonb_build_object(
                        'fee_structure_id', v_head.id,
                        'fee_name', v_head.fee_name,
                        'installment_label', v_inst.label,
                        'due_date', v_inst.due_date,
                        'amount', v_inst.inst_amount,
                        'status', 'ALREADY_BILLED'
                    );
                ELSIF v_days_diff > 35 THEN
                    v_future_heads := v_future_heads || jsonb_build_object(
                        'fee_structure_id', v_head.id,
                        'fee_name', v_head.fee_name,
                        'installment_label', v_inst.label,
                        'due_date', v_inst.due_date,
                        'amount', v_inst.inst_amount,
                        'days_until_due', v_days_diff,
                        'status', 'FUTURE_SCHEDULED',
                        'skip_reason', 'Scheduled for ' || to_char(v_inst.due_date, 'DD Mon YYYY') || ' (' || v_days_diff::text || ' days away - protected from early billing)'
                    );
                END IF;
            END LOOP;
        ELSE
            -- Fallback if no installment_dates defined: standard monthly assessment
            v_due_heads := v_due_heads || jsonb_build_object(
                'fee_structure_id', v_head.id,
                'fee_name', v_head.fee_name,
                'fee_type', v_head.fee_type,
                'billing_cycle', v_head.billing_cycle,
                'frequency_type', v_head.frequency_type,
                'installment_seq', 1,
                'installment_label', to_char(v_ref_date, 'Mon YYYY'),
                'due_date', (v_ref_month_end),
                'days_diff', (v_ref_month_end - v_ref_date),
                'amount', v_head.amount,
                'suggested_title', v_head.fee_name || ' - ' || to_char(v_ref_date, 'Mon YYYY'),
                'late_fine_amount', v_head.late_fine_amount,
                'late_fine_type', v_head.late_fine_type,
                'late_penalty_note', v_late_penalty_note,
                'grace_period_days', v_head.grace_period_days,
                'is_mandatory', v_head.is_mandatory,
                'cohort_rank', v_head.cohort_rank
            );
        END IF;
    END LOOP;

    RETURN jsonb_build_object(
        'success', true,
        'reference_date', v_ref_date,
        'cohort_class', v_cls,
        'cohort_section', v_sec,
        'due_heads_count', jsonb_array_length(v_due_heads),
        'due_heads', v_due_heads,
        'future_heads_count', jsonb_array_length(v_future_heads),
        'future_heads', v_future_heads,
        'completed_heads_count', jsonb_array_length(v_completed_heads),
        'completed_heads', v_completed_heads
    );
END;
$function$
;

CREATE OR REPLACE FUNCTION public.fn_execute_fee_schedule_rule(p_rule_id uuid, p_triggered_by uuid DEFAULT NULL::uuid, p_triggered_by_name text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_rule RECORD;
    v_sid UUID;
    v_s_name TEXT;
    v_s_email TEXT;
    v_s_class TEXT;
    v_s_roll TEXT;
    v_s_adm TEXT;
    v_student_count INT := 0;
    v_invoices_created INT := 0;
    v_duplicates_skipped INT := 0;
    v_total_billed NUMERIC(12,2) := 0.0;
    v_total_advance_deducted NUMERIC(12,2) := 0.0;
    v_net_amount_due NUMERIC(12,2) := 0.0;
    v_fully_settled_count INT := 0;
    v_student_advance NUMERIC(12,2) := 0.0;
    v_deduct_amount NUMERIC(12,2) := 0.0;
    v_paid NUMERIC(12,2) := 0.0;
    v_balance NUMERIC(12,2) := 0.0;
    v_status TEXT := 'Pending';
    v_inv_notes TEXT;
    v_due_date DATE;
    v_billing_period TEXT;
    v_title TEXT;
    v_next_run TIMESTAMPTZ;
    v_actor_name TEXT := COALESCE(p_triggered_by_name, 'Automated System Scheduler');
    v_actor_email TEXT := '';
    v_actor_role TEXT := 'System';
    v_trigger_type TEXT := CASE WHEN p_triggered_by IS NOT NULL THEN 'MANUAL_TRIGGER' ELSE 'SCHEDULED' END;
    v_month_name TEXT;
    v_year_name TEXT;
    v_quarter_name TEXT;
    v_seq INT := 0;
    v_inv_num TEXT;
    v_inv_id UUID;
    v_pay_token TEXT;
    v_rec_num TEXT;
    v_already_exists BOOLEAN;
    v_generated_invoices JSONB := '[]'::jsonb;
    v_clean_class TEXT;
    v_clean_sec TEXT;
    v_filter_section BOOLEAN;
BEGIN
    SELECT * INTO v_rule
    FROM public.student_fee_schedule_rules
    WHERE id = p_rule_id;

    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', false, 'message', 'Rule not found');
    END IF;

    v_clean_class := TRIM(COALESCE(v_rule.target_class, ''));
    v_clean_sec := TRIM(COALESCE(v_rule.target_section, ''));
    v_filter_section := (v_clean_sec != '' AND v_clean_sec != 'All Sections' AND v_clean_sec != 'All');

    IF p_triggered_by IS NOT NULL THEN
        SELECT COALESCE(full_name, 'Admin'), COALESCE(email, ''), COALESCE(role, 'admin')
        INTO v_actor_name, v_actor_email, v_actor_role
        FROM public.profiles
        WHERE id = p_triggered_by;
    END IF;

    IF v_rule.billing_period_target = 'NEXT_MONTH' THEN
        v_month_name := TO_CHAR(CURRENT_DATE + INTERVAL '1 month', 'FMMonth');
        v_year_name := TO_CHAR(CURRENT_DATE + INTERVAL '1 month', 'YYYY');
    ELSE
        v_month_name := TO_CHAR(CURRENT_DATE, 'FMMonth');
        v_year_name := TO_CHAR(CURRENT_DATE, 'YYYY');
    END IF;
    v_quarter_name := 'Q' || EXTRACT(QUARTER FROM CURRENT_DATE)::TEXT;
    v_billing_period := v_month_name || ' ' || v_year_name;

    v_title := v_rule.title_template;
    v_title := REPLACE(v_title, '{MONTH}', v_month_name);
    v_title := REPLACE(v_title, '{YEAR}', v_year_name);
    v_title := REPLACE(v_title, '{QUARTER}', v_quarter_name);
    v_title := REPLACE(v_title, '{CLASS}', COALESCE(v_rule.target_class, 'All'));
    v_title := REPLACE(v_title, '{SECTION}', COALESCE(v_rule.target_section, 'All'));

    v_due_date := CURRENT_DATE + (COALESCE(v_rule.due_days_offset, 10) || ' days')::INTERVAL;

    SELECT COALESCE(MAX(
        CASE
            WHEN invoice_number ~ '^INV-[0-9]{4}-[0-9]+$'
            THEN SUBSTRING(invoice_number FROM 10)::INT
            ELSE 0
        END
    ), 0) INTO v_seq
    FROM public.student_fee_invoices
    WHERE institute_id = v_rule.institute_id;

    FOR v_sid, v_s_name, v_s_email, v_s_class, v_s_roll, v_s_adm IN
        SELECT
            p.id, p.full_name, COALESCE(p.email, ''), COALESCE(p.class, ''),
            COALESCE(p.roll_number::text, '-'),
            COALESCE(p.admission_number, 'ADM-' || UPPER(SUBSTRING(p.id::text, 1, 6)))
        FROM public.profiles p
        WHERE p.institute_id = v_rule.institute_id
          AND p.role = 'student'
          AND (
            v_rule.target_type = 'ALL'
            OR (v_rule.target_type = 'CLASS' AND (
                v_clean_class = '' OR v_clean_class IN ('All Classes', 'All')
                OR p.class = v_clean_class
                OR REPLACE(LOWER(COALESCE(p.class, '')), ' ', '') = REPLACE(LOWER(v_clean_class), ' ', '')
                OR EXISTS (
                    SELECT 1
                    FROM public.student_class_assignments sca
                    JOIN public.academic_classes ac ON ac.id = sca.class_id
                    WHERE sca.student_id = p.id
                      AND (ac.name = v_clean_class OR REPLACE(LOWER(ac.name), ' ', '') = REPLACE(LOWER(v_clean_class), ' ', ''))
                )
            ))
            OR (v_rule.target_type = 'INDIVIDUALS' AND (v_rule.student_ids ? p.id::TEXT))
          )
          AND (
            NOT v_filter_section
            OR p.class ILIKE '%' || v_clean_sec || '%'
            OR EXISTS (
                SELECT 1
                FROM public.student_class_assignments sca
                JOIN public.academic_sections sec ON sec.id = sca.section_id
                WHERE sca.student_id = p.id
                  AND (sec.name ILIKE v_clean_sec OR sec.code ILIKE v_clean_sec OR sec.name ILIKE '%' || v_clean_sec || '%')
            )
          )
        ORDER BY p.full_name ASC
    LOOP
        v_student_count := v_student_count + 1;

        SELECT EXISTS (
            SELECT 1 FROM public.student_fee_invoices
            WHERE student_id = v_sid
              AND institute_id = v_rule.institute_id
              AND fee_type = v_rule.fee_type
              AND title = v_title
              AND academic_year = v_rule.academic_year
              AND status != 'Cancelled'
        ) INTO v_already_exists;

        IF v_already_exists THEN
            v_duplicates_skipped := v_duplicates_skipped + 1;
        ELSE
            v_student_advance := CASE WHEN COALESCE(v_rule.auto_deduct_advance_credit, TRUE)
                THEN public.fn_get_student_wallet_balance(v_rule.institute_id, v_sid) ELSE 0.0 END;

            IF COALESCE(v_rule.auto_deduct_advance_credit, TRUE) AND v_student_advance > 0 THEN
                v_deduct_amount := LEAST(v_rule.amount, v_student_advance);
                v_balance := ROUND(v_rule.amount - v_deduct_amount, 2);
                v_paid := v_deduct_amount;
                v_status := CASE WHEN v_balance <= 0.0 THEN 'Paid' ELSE 'Partial' END;
                v_inv_notes := 'Auto-adjusted ₹' || TO_CHAR(v_deduct_amount, 'FM99,99,990.00')
                    || ' from Student Wallet. Net due: ₹' || TO_CHAR(v_balance, 'FM99,99,990.00')
                    || ' via recurring rule: ' || v_rule.rule_name;
            ELSE
                v_deduct_amount := 0.0;
                v_balance := v_rule.amount;
                v_paid := 0.0;
                v_status := 'Pending';
                v_inv_notes := COALESCE(v_rule.notes, 'Automated generation rule: ' || v_rule.rule_name);
            END IF;

            v_seq := v_seq + 1;
            v_inv_num := 'INV-' || TO_CHAR(NOW(), 'YYYY') || '-' || LPAD(v_seq::text, 5, '0');
            v_pay_token := 'pay_' || encode(gen_random_bytes(24), 'hex');

            INSERT INTO public.student_fee_invoices (
                institute_id, student_id, invoice_number, title, fee_type, fee_plan,
                academic_year, billing_date, due_date, subtotal, total_billed,
                paid_amount, balance_amount, status, notes, schedule_rule_id,
                payment_token, payment_token_created_at, fee_structure_id,
                created_at, updated_at
            ) VALUES (
                v_rule.institute_id, v_sid, v_inv_num, v_title, v_rule.fee_type, v_rule.fee_plan,
                v_rule.academic_year, CURRENT_DATE, v_due_date, v_rule.amount, v_rule.amount,
                v_paid, v_balance, v_status, v_inv_notes, v_rule.id,
                v_pay_token, NOW(), v_rule.fee_structure_id,
                NOW(), NOW()
            ) RETURNING id INTO v_inv_id;

            IF v_deduct_amount > 0 THEN
                v_rec_num := 'REC-WAL-' || TO_CHAR(CURRENT_DATE, 'YYYYMMDD') || '-' || LPAD(v_seq::text, 4, '0');

                INSERT INTO public.student_fee_payments (
                    institute_id, student_id, invoice_id, receipt_number,
                    amount_paid, payment_method, payment_date, transaction_reference,
                    status, status_remarks, remarks, recorded_by, created_at, updated_at
                ) VALUES (
                    v_rule.institute_id, v_sid, v_inv_id, v_rec_num,
                    v_deduct_amount, 'Advance Credit Wallet', NOW(), 'AUTO-WALLET-RULE',
                    'SUCCESS', 'Auto-adjusted from Student Wallet via rule',
                    'Auto-applied from Student Wallet via rule: ' || v_rule.rule_name,
                    p_triggered_by, NOW(), NOW()
                );
            END IF;

            INSERT INTO public.student_fee_audit_logs (
                institute_id, student_id, entity_type, entity_id, action,
                description, old_status, new_status, amount,
                performed_by_id, performed_by_name, performed_by_email, performed_by_role
            ) VALUES (
                v_rule.institute_id, v_sid, 'INVOICE', v_inv_id, 'INVOICE_GENERATED',
                'Generated invoice ' || v_inv_num || ' for ' || v_title || ' of ₹' || TO_CHAR(v_rule.amount, 'FM99,99,990.00')
                || CASE WHEN v_deduct_amount > 0 THEN ' (Auto-adjusted ₹' || TO_CHAR(v_deduct_amount, 'FM99,99,990.00') || ' from Wallet; net due: ₹' || TO_CHAR(v_balance, 'FM99,99,990.00') || ')' ELSE '' END
                || ' via rule: ' || v_rule.rule_name,
                NULL, v_status, v_rule.amount,
                p_triggered_by, v_actor_name, v_actor_email, v_actor_role
            );

            v_invoices_created := v_invoices_created + 1;
            v_total_billed := v_total_billed + v_rule.amount;
            v_total_advance_deducted := v_total_advance_deducted + v_deduct_amount;
            v_net_amount_due := v_net_amount_due + v_balance;

            IF v_status = 'Paid' THEN
                v_fully_settled_count := v_fully_settled_count + 1;
            END IF;

            v_generated_invoices := v_generated_invoices || jsonb_build_array(
                jsonb_build_object(
                    'invoice_id', v_inv_id,
                    'invoice_number', v_inv_num,
                    'payment_token', v_pay_token,
                    'public_payment_url', '/pay/invoice/' || v_pay_token,
                    'student_id', v_sid,
                    'student_name', v_s_name,
                    'student_email', v_s_email,
                    'class_name', v_s_class,
                    'roll_number', v_s_roll,
                    'admission_number', v_s_adm,
                    'gross_amount', v_rule.amount,
                    'advance_deducted', v_deduct_amount,
                    'net_payable', v_balance,
                    'remaining_advance', public.fn_get_student_wallet_balance(v_rule.institute_id, v_sid),
                    'due_date', v_due_date,
                    'status', v_status,
                    'fee_structure_id', v_rule.fee_structure_id
                )
            );
        END IF;
    END LOOP;

    SELECT public.fn_calculate_next_fee_schedule_run(v_rule.frequency, v_rule.schedule_day_of_month, CURRENT_DATE)
    INTO v_next_run;

    INSERT INTO public.student_fee_schedule_runs (
        institute_id, rule_id, rule_name, triggered_by, triggered_by_name,
        trigger_type, status, invoices_created, students_targeted,
        duplicates_skipped, total_amount_billed, advance_credits_applied,
        net_amount_due, target_section, fee_structure_id, billing_period, due_date,
        execution_notes, executed_at
    ) VALUES (
        v_rule.institute_id, v_rule.id, v_rule.rule_name, p_triggered_by, v_actor_name,
        v_trigger_type,
        CASE WHEN v_invoices_created > 0 OR v_duplicates_skipped > 0 THEN 'SUCCESS' ELSE 'FAILED' END,
        v_invoices_created, v_student_count, v_duplicates_skipped,
        v_total_billed, v_total_advance_deducted, v_net_amount_due,
        v_clean_sec, v_rule.fee_structure_id, v_billing_period, v_due_date,
        'Generated ' || v_invoices_created || ' invoices (Gross ₹' || TO_CHAR(v_total_billed, 'FM99,99,990.00')
        || ', Wallet Adjusted ₹' || TO_CHAR(v_total_advance_deducted, 'FM99,99,990.00')
        || ', Net Due ₹' || TO_CHAR(v_net_amount_due, 'FM99,99,990.00')
        || '). Skipped ' || v_duplicates_skipped || ' duplicates.',
        NOW()
    );

    UPDATE public.student_fee_schedule_rules
    SET last_run_at = NOW(),
        next_run_at = v_next_run,
        total_runs = total_runs + 1,
        total_invoices_generated = total_invoices_generated + v_invoices_created,
        total_amount_generated = total_amount_generated + v_total_billed,
        updated_at = NOW()
    WHERE id = p_rule_id;

    RETURN jsonb_build_object(
        'success', true,
        'rule_id', v_rule.id,
        'rule_name', v_rule.rule_name,
        'invoices_created', v_invoices_created,
        'students_targeted', v_student_count,
        'duplicates_skipped', v_duplicates_skipped,
        'total_amount_billed', v_total_billed,
        'total_advance_credits_applied', v_total_advance_deducted,
        'net_amount_due', v_net_amount_due,
        'fully_settled_count', v_fully_settled_count,
        'due_date', v_due_date,
        'billing_period', v_billing_period,
        'next_run_at', v_next_run,
        'send_parent_email', v_rule.send_parent_email,
        'generated_invoices', v_generated_invoices,
        'message', 'Successfully generated ' || v_invoices_created || ' invoices for ' || v_rule.rule_name
    );
END;
$function$
;

CREATE OR REPLACE FUNCTION public.fn_expire_waiting_upi_payments(p_institute_id uuid DEFAULT NULL::uuid)
 RETURNS integer
 LANGUAGE plpgsql
AS $function$
DECLARE
    v_count INTEGER := 0;
    r RECORD;
BEGIN
    FOR r IN 
        SELECT id, institute_id, student_id, receipt_number, amount_paid, payment_method, created_at
        FROM public.student_fee_payments
        WHERE (p_institute_id IS NULL OR institute_id = p_institute_id)
          AND UPPER(status) = 'WAITING_CONFIRMATION'
          AND created_at < NOW() - INTERVAL '48 hours'
    LOOP
        -- Update payment to FAILED
        UPDATE public.student_fee_payments
        SET status = 'FAILED',
            status_remarks = 'Payment confirmation not received within 48-hour timeout window. Transaction marked as failed.',
            status_updated_at = NOW(),
            updated_at = NOW()
        WHERE id = r.id;

        -- Also fail corresponding payment_intents if any
        UPDATE public.payment_intents
        SET status = 'FAILED',
            updated_at = NOW()
        WHERE receipt_number = r.receipt_number OR intent_reference = r.receipt_number;

        -- Record Audit Log
        INSERT INTO public.student_fee_audit_logs (
            institute_id, student_id, entity_type, entity_id, action,
            description, old_status, new_status, amount,
            performed_by_name, performed_by_role
        ) VALUES (
            r.institute_id, r.student_id, 'PAYMENT', r.id, 'STATUS_UPDATED',
            'Payment marked as Failed: 48-hour confirmation timeout expired without bridge confirmation.',
            'WAITING_CONFIRMATION', 'FAILED', r.amount_paid,
            'System Automation', 'System'
        );

        v_count := v_count + 1;
    END LOOP;

    RETURN v_count;
END;
$function$
;

CREATE OR REPLACE FUNCTION public.fn_get_student_applicable_fee_structure(p_institute_id uuid, p_student_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_student RECORD;
    v_class TEXT := '';
    v_section TEXT := '';
    v_advance_credit NUMERIC(14,2) := 0.0;
    v_fee_heads JSONB := '[]'::jsonb;
    v_total_annual NUMERIC(14,2) := 0.0;
    v_monthly_rate NUMERIC(14,2) := 0.0;
    v_quarterly_rate NUMERIC(14,2) := 0.0;
    v_one_time_total NUMERIC(14,2) := 0.0;
BEGIN
    -- 1. Identify student profile
    SELECT p.id, p.full_name, p.email, p.roll_number, p.admission_number, p.class, p.avatar_url
    INTO v_student
    FROM public.profiles p
    WHERE p.id = p_student_id AND p.institute_id = p_institute_id;

    IF v_student.id IS NULL THEN
        RETURN jsonb_build_object('success', false, 'message', 'Student record not found');
    END IF;

    -- 2. Resolve Class and Section from student_class_assignments or profile
    SELECT 
        COALESCE(ac.name, v_student.class, 'All Classes'),
        COALESCE(asec.name, '')
    INTO v_class, v_section
    FROM public.student_class_assignments sca
    LEFT JOIN public.academic_classes ac ON ac.id = sca.class_id
    LEFT JOIN public.academic_sections asec ON asec.id = sca.section_id
    WHERE sca.student_id = p_student_id AND sca.institute_id = p_institute_id AND sca.status = 'ACTIVE'
    LIMIT 1;

    IF v_class IS NULL OR v_class = '' THEN
        v_class := COALESCE(v_student.class, 'Class 10');
    END IF;

    -- Extract section from class string if necessary (e.g. "10A" or "Class 10-A")
    IF (v_section IS NULL OR v_section = '') AND v_class ~* '[0-9]+[ -]*[A-D]' THEN
        v_section := SUBSTRING(v_class FROM '[A-D]$');
    END IF;
    IF v_section IS NULL OR v_section = '' THEN
        v_section := 'All Sections';
    END IF;

    -- 3. Get Student Advance Credit Wallet Balance
    SELECT COALESCE(GREATEST(0.0, (
        COALESCE((SELECT SUM(amount_paid) FROM public.student_fee_payments WHERE student_id = p_student_id AND institute_id = p_institute_id AND status = 'COMPLETED'), 0.0)
        -
        COALESCE((SELECT SUM(total_billed) FROM public.student_fee_invoices WHERE student_id = p_student_id AND institute_id = p_institute_id AND status != 'CANCELLED'), 0.0)
    )), 0.0) INTO v_advance_credit;

    -- 4. Match all applicable fee structures for this student's class and section
    WITH matched_heads AS (
        SELECT 
            s.id,
            s.fee_name,
            s.fee_type,
            s.class_grade,
            s.section_name,
            s.billing_cycle,
            s.frequency_type,
            s.amount,
            CASE s.frequency_type
                WHEN 'One-Time' THEN s.amount * 1.0
                WHEN 'Monthly' THEN s.amount * 12.0
                WHEN 'Quarterly' THEN s.amount * 4.0
                WHEN 'Half-Yearly' THEN s.amount * 2.0
                WHEN 'Annual' THEN s.amount * 1.0
                ELSE s.amount * 1.0
            END AS annual_liability,
            s.due_day_of_cycle,
            s.grace_period_days,
            s.late_fine_amount,
            s.late_fine_type,
            s.is_mandatory,
            s.is_refundable,
            s.description
        FROM public.student_fee_structures s
        WHERE s.institute_id = p_institute_id
          AND s.status = 'ACTIVE'
          AND (
              s.class_grade = 'All Classes' OR 
              s.class_grade = v_class OR 
              v_class ILIKE s.class_grade || '%' OR
              s.class_grade ILIKE v_class || '%'
          )
          AND (
              s.section_name = 'All Sections' OR 
              s.section_name = v_section OR
              v_section = 'All Sections' OR
              s.section_name IS NULL
          )
        ORDER BY 
            CASE s.frequency_type
                WHEN 'One-Time' THEN 1
                WHEN 'Annual' THEN 2
                WHEN 'Half-Yearly' THEN 3
                WHEN 'Quarterly' THEN 4
                WHEN 'Monthly' THEN 5
                ELSE 6
            END,
            s.fee_name ASC
    )
    SELECT 
        COALESCE(jsonb_agg(
            jsonb_build_object(
                'id', m.id,
                'fee_name', m.fee_name,
                'fee_type', m.fee_type,
                'class_grade', m.class_grade,
                'section_name', m.section_name,
                'billing_cycle', m.billing_cycle,
                'frequency_type', m.frequency_type,
                'amount', m.amount,
                'annual_liability', m.annual_liability,
                'due_day_of_cycle', m.due_day_of_cycle,
                'grace_period_days', m.grace_period_days,
                'late_fine_amount', m.late_fine_amount,
                'late_fine_type', m.late_fine_type,
                'is_mandatory', m.is_mandatory,
                'is_refundable', m.is_refundable,
                'description', m.description
            )
        ), '[]'::jsonb),
        COALESCE(SUM(m.annual_liability), 0.0),
        COALESCE(SUM(CASE WHEN m.frequency_type = 'Monthly' THEN m.amount ELSE 0 END), 0.0),
        COALESCE(SUM(CASE WHEN m.frequency_type = 'Quarterly' THEN m.amount ELSE 0 END), 0.0),
        COALESCE(SUM(CASE WHEN m.frequency_type = 'One-Time' THEN m.amount ELSE 0 END), 0.0)
    INTO 
        v_fee_heads,
        v_total_annual,
        v_monthly_rate,
        v_quarterly_rate,
        v_one_time_total
    FROM matched_heads m;

    RETURN jsonb_build_object(
        'success', true,
        'student', jsonb_build_object(
            'id', v_student.id,
            'name', v_student.full_name,
            'email', v_student.email,
            'roll_number', v_student.roll_number,
            'admission_number', v_student.admission_number,
            'class', v_class,
            'section', v_section,
            'avatar_url', v_student.avatar_url,
            'advance_credit_wallet', v_advance_credit
        ),
        'applicable_heads', v_fee_heads,
        'totals', jsonb_build_object(
            'total_annual_commitment', v_total_annual,
            'monthly_recurring_tuition', v_monthly_rate,
            'quarterly_composite_rate', v_quarterly_rate,
            'one_time_admission_charges', v_one_time_total,
            'advance_credit_available', v_advance_credit
        )
    );
END;
$function$
;

CREATE OR REPLACE FUNCTION public.fn_get_student_insights_profile(p_institute_id uuid, p_person_id uuid, p_start_date date DEFAULT NULL::date, p_end_date date DEFAULT NULL::date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_s_date DATE;
    v_e_date DATE;
    v_profile RECORD;
    v_total_days BIGINT := 0;
    v_present_days BIGINT := 0;
    v_absent_days BIGINT := 0;
    v_late_days BIGINT := 0;
    v_half_days BIGINT := 0;
    v_leave_days BIGINT := 0;
    v_attendance_pct NUMERIC := 0.0;
    v_heatmap JSONB := '[]'::JSONB;
    v_history JSONB := '[]'::JSONB;
BEGIN
    v_e_date := COALESCE(p_end_date, CURRENT_DATE);
    v_s_date := COALESCE(p_start_date, v_e_date - INTERVAL '60 days')::DATE;

    -- 1. Fetch Profile
    SELECT 
        p.id, p.full_name, p.email, p.phone, p.avatar_url, p.role, p.department, p.admission_number,
        c.name AS class_name, s.name AS section_name, sca.roll_number
    INTO v_profile
    FROM public.profiles p
    LEFT JOIN public.student_class_assignments sca ON sca.student_id = p.id AND sca.status = 'ACTIVE'
    LEFT JOIN public.academic_classes c ON c.id = sca.class_id
    LEFT JOIN public.academic_sections s ON s.id = sca.section_id
    WHERE p.id = p_person_id AND p.institute_id = p_institute_id
    LIMIT 1;

    IF v_profile.id IS NULL THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Profile not found');
    END IF;

    -- 2. Aggregate Stats in period
    SELECT 
        COUNT(rec.id),
        COUNT(CASE WHEN UPPER(rec.status) = 'PRESENT' THEN 1 END),
        COUNT(CASE WHEN UPPER(rec.status) = 'ABSENT' THEN 1 END),
        COUNT(CASE WHEN UPPER(rec.status) = 'LATE' THEN 1 END),
        COUNT(CASE WHEN UPPER(rec.status) = 'HALF_DAY' THEN 1 END),
        COUNT(CASE WHEN UPPER(rec.status) IN ('ON_LEAVE', 'WORK_FROM_HOME') THEN 1 END)
    INTO 
        v_total_days, v_present_days, v_absent_days, v_late_days, v_half_days, v_leave_days
    FROM (
        SELECT id, attendance_date, status FROM public.attendance_daily_records WHERE student_id = p_person_id AND institute_id = p_institute_id AND attendance_date BETWEEN v_s_date AND v_e_date
        UNION ALL
        SELECT id, attendance_date, status FROM public.attendance_staff_records WHERE employee_id = p_person_id AND institute_id = p_institute_id AND attendance_date BETWEEN v_s_date AND v_e_date
    ) rec;

    IF v_total_days > 0 THEN
        v_attendance_pct := ROUND(((v_present_days + v_late_days + (v_half_days * 0.5))::NUMERIC / v_total_days::NUMERIC) * 100.0, 2);
    ELSE
        v_attendance_pct := 100.0;
    END IF;

    -- 3. Detailed History Logs
    SELECT COALESCE(
        jsonb_agg(
            jsonb_build_object(
                'id', rec.id,
                'date', rec.attendance_date,
                'status', rec.status,
                'remarks', COALESCE(rec.remarks, ''),
                'marked_at', rec.created_at,
                'is_overridden', COALESCE(rec.is_overridden, FALSE),
                'override_reason', COALESCE(rec.override_reason, '')
            ) ORDER BY rec.attendance_date DESC
        ),
        '[]'::JSONB
    )
    INTO v_history
    FROM (
        SELECT id, attendance_date, status, remarks, created_at, is_overridden, override_reason 
        FROM public.attendance_daily_records 
        WHERE student_id = p_person_id AND institute_id = p_institute_id AND attendance_date BETWEEN v_s_date AND v_e_date
        UNION ALL
        SELECT id, attendance_date, status, remarks, created_at, FALSE AS is_overridden, '' AS override_reason 
        FROM public.attendance_staff_records 
        WHERE employee_id = p_person_id AND institute_id = p_institute_id AND attendance_date BETWEEN v_s_date AND v_e_date
    ) rec;

    -- 4. 30-Day Heatmap Generation (Daily sequence)
    SELECT COALESCE(
        jsonb_agg(
            jsonb_build_object(
                'date', d.dt::DATE,
                'day', TO_CHAR(d.dt, 'DD'),
                'day_name', TO_CHAR(d.dt, 'Dy'),
                'status', COALESCE(rec.status, 'NOT_MARKED')
            ) ORDER BY d.dt ASC
        ),
        '[]'::JSONB
    )
    INTO v_heatmap
    FROM generate_series((v_e_date - INTERVAL '29 days')::DATE, v_e_date, INTERVAL '1 day') AS d(dt)
    LEFT JOIN (
        SELECT a.attendance_date, a.status FROM public.attendance_daily_records a WHERE a.student_id = p_person_id AND a.institute_id = p_institute_id AND a.attendance_date BETWEEN (v_e_date - INTERVAL '29 days')::DATE AND v_e_date
        UNION ALL
        SELECT a.attendance_date, a.status FROM public.attendance_staff_records a WHERE a.employee_id = p_person_id AND a.institute_id = p_institute_id AND a.attendance_date BETWEEN (v_e_date - INTERVAL '29 days')::DATE AND v_e_date
    ) rec ON rec.attendance_date = d.dt::DATE;

    RETURN jsonb_build_object(
        'success', TRUE,
        'data', jsonb_build_object(
            'profile', jsonb_build_object(
                'id', v_profile.id,
                'full_name', v_profile.full_name,
                'email', v_profile.email,
                'phone', v_profile.phone,
                'avatar_url', v_profile.avatar_url,
                'role', v_profile.role,
                'department', v_profile.department,
                'admission_number', v_profile.admission_number,
                'class_name', v_profile.class_name,
                'section_name', v_profile.section_name,
                'roll_number', v_profile.roll_number
            ),
            'stats', jsonb_build_object(
                'total_days', v_total_days,
                'present_days', v_present_days,
                'absent_days', v_absent_days,
                'late_days', v_late_days,
                'half_days', v_half_days,
                'leave_days', v_leave_days,
                'attendance_pct', v_attendance_pct
            ),
            'heatmap', v_heatmap,
            'history', v_history
        )
    );
END;
$function$
;

CREATE OR REPLACE FUNCTION public.fn_list_all_student_invoices(p_institute_id uuid, p_search text DEFAULT NULL::text, p_status text DEFAULT NULL::text, p_page integer DEFAULT 1, p_page_size integer DEFAULT 15, p_sort_by text DEFAULT 'created_at'::text, p_sort_order text DEFAULT 'DESC'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_clean_page INT := GREATEST(1, COALESCE(p_page, 1));
    v_clean_size INT := GREATEST(1, LEAST(100, COALESCE(p_page_size, 15)));
    v_offset INT := (v_clean_page - 1) * v_clean_size;
    v_total_items INT := 0;
    v_total_pages INT := 1;
    v_invoices JSONB := '[]'::jsonb;
BEGIN
    WITH filtered AS (
        SELECT
            i.id, i.invoice_number, i.title, i.fee_type, i.fee_plan, i.due_date,
            i.total_billed, i.paid_amount, i.balance_amount, i.status,
            i.student_id, p.full_name AS student_name, p.roll_number, p.class AS class_name,
            i.created_at,
            public.fn_get_student_wallet_balance(p_institute_id, i.student_id) AS student_advance_balance
        FROM public.student_fee_invoices i
        JOIN public.profiles p ON i.student_id = p.id
        WHERE i.institute_id = p_institute_id
          AND (p_status IS NULL OR p_status IN ('All Status', 'All', '') OR i.status = p_status)
          AND (
              p_search IS NULL OR p_search = '' OR (
                  i.invoice_number ILIKE '%' || p_search || '%' OR
                  p.full_name ILIKE '%' || p_search || '%' OR
                  p.roll_number::text ILIKE '%' || p_search || '%' OR
                  i.title ILIKE '%' || p_search || '%'
              )
          )
    ),
    counted AS (
        SELECT COUNT(*) AS total_count FROM filtered
    ),
    sorted_page AS (
        SELECT f.*, c.total_count
        FROM filtered f
        CROSS JOIN counted c
        ORDER BY
            CASE WHEN LOWER(COALESCE(p_sort_by, 'created_at')) = 'invoice_number' AND UPPER(COALESCE(p_sort_order, 'DESC')) = 'ASC' THEN LOWER(COALESCE(f.invoice_number, '')) END ASC,
            CASE WHEN LOWER(COALESCE(p_sort_by, 'created_at')) = 'invoice_number' AND UPPER(COALESCE(p_sort_order, 'DESC')) <> 'ASC' THEN LOWER(COALESCE(f.invoice_number, '')) END DESC,
            CASE WHEN LOWER(COALESCE(p_sort_by, 'created_at')) = 'student_name' AND UPPER(COALESCE(p_sort_order, 'DESC')) = 'ASC' THEN LOWER(COALESCE(f.student_name, '')) END ASC,
            CASE WHEN LOWER(COALESCE(p_sort_by, 'created_at')) = 'student_name' AND UPPER(COALESCE(p_sort_order, 'DESC')) <> 'ASC' THEN LOWER(COALESCE(f.student_name, '')) END DESC,
            CASE WHEN LOWER(COALESCE(p_sort_by, 'created_at')) = 'title' AND UPPER(COALESCE(p_sort_order, 'DESC')) = 'ASC' THEN LOWER(COALESCE(f.title, '')) END ASC,
            CASE WHEN LOWER(COALESCE(p_sort_by, 'created_at')) = 'title' AND UPPER(COALESCE(p_sort_order, 'DESC')) <> 'ASC' THEN LOWER(COALESCE(f.title, '')) END DESC,
            CASE WHEN LOWER(COALESCE(p_sort_by, 'created_at')) = 'due_date' AND UPPER(COALESCE(p_sort_order, 'DESC')) = 'ASC' THEN f.due_date END ASC NULLS LAST,
            CASE WHEN LOWER(COALESCE(p_sort_by, 'created_at')) = 'due_date' AND UPPER(COALESCE(p_sort_order, 'DESC')) <> 'ASC' THEN f.due_date END DESC NULLS LAST,
            CASE WHEN LOWER(COALESCE(p_sort_by, 'created_at')) = 'total_billed' AND UPPER(COALESCE(p_sort_order, 'DESC')) = 'ASC' THEN COALESCE(f.total_billed, 0) END ASC,
            CASE WHEN LOWER(COALESCE(p_sort_by, 'created_at')) = 'total_billed' AND UPPER(COALESCE(p_sort_order, 'DESC')) <> 'ASC' THEN COALESCE(f.total_billed, 0) END DESC,
            CASE WHEN LOWER(COALESCE(p_sort_by, 'created_at')) = 'paid_amount' AND UPPER(COALESCE(p_sort_order, 'DESC')) = 'ASC' THEN COALESCE(f.paid_amount, 0) END ASC,
            CASE WHEN LOWER(COALESCE(p_sort_by, 'created_at')) = 'paid_amount' AND UPPER(COALESCE(p_sort_order, 'DESC')) <> 'ASC' THEN COALESCE(f.paid_amount, 0) END DESC,
            CASE WHEN LOWER(COALESCE(p_sort_by, 'created_at')) = 'balance_amount' AND UPPER(COALESCE(p_sort_order, 'DESC')) = 'ASC' THEN COALESCE(f.balance_amount, 0) END ASC,
            CASE WHEN LOWER(COALESCE(p_sort_by, 'created_at')) = 'balance_amount' AND UPPER(COALESCE(p_sort_order, 'DESC')) <> 'ASC' THEN COALESCE(f.balance_amount, 0) END DESC,
            CASE WHEN LOWER(COALESCE(p_sort_by, 'created_at')) = 'status' AND UPPER(COALESCE(p_sort_order, 'DESC')) = 'ASC' THEN LOWER(COALESCE(f.status, '')) END ASC,
            CASE WHEN LOWER(COALESCE(p_sort_by, 'created_at')) = 'status' AND UPPER(COALESCE(p_sort_order, 'DESC')) <> 'ASC' THEN LOWER(COALESCE(f.status, '')) END DESC,
            CASE WHEN LOWER(COALESCE(p_sort_by, 'created_at')) = 'created_at' AND UPPER(COALESCE(p_sort_order, 'DESC')) = 'ASC' THEN f.created_at END ASC,
            f.created_at DESC, f.id ASC
        LIMIT v_clean_size OFFSET v_offset
    )
    SELECT
        MAX(sp.total_count),
        COALESCE(
            jsonb_agg(
                jsonb_build_object(
                    'id', sp.id,
                    'invoice_number', sp.invoice_number,
                    'title', sp.title,
                    'fee_type', sp.fee_type,
                    'fee_plan', sp.fee_plan,
                    'due_date', sp.due_date,
                    'total_billed', sp.total_billed,
                    'paid_amount', sp.paid_amount,
                    'balance_amount', sp.balance_amount,
                    'status', sp.status,
                    'student_id', sp.student_id,
                    'student_name', sp.student_name,
                    'roll_number', sp.roll_number,
                    'class_name', sp.class_name,
                    'created_at', sp.created_at,
                    'student_advance_balance', sp.student_advance_balance
                )
            ), '[]'::jsonb
        ) INTO v_total_items, v_invoices
    FROM sorted_page sp;

    v_total_items := COALESCE(v_total_items, 0);
    IF v_total_items > 0 THEN
        v_total_pages := CEIL(v_total_items::numeric / v_clean_size);
    END IF;

    RETURN jsonb_build_object(
        'success', true,
        'invoices', v_invoices,
        'pagination', jsonb_build_object(
            'page', v_clean_page,
            'page_size', v_clean_size,
            'total_items', v_total_items,
            'total_pages', v_total_pages
        )
    );
END;
$function$
;

CREATE OR REPLACE FUNCTION public.fn_list_all_student_payments(p_institute_id uuid, p_search text DEFAULT NULL::text, p_page integer DEFAULT 1, p_page_size integer DEFAULT 15, p_sort_by text DEFAULT 'created_at'::text, p_sort_order text DEFAULT 'DESC'::text, p_status text DEFAULT NULL::text, p_payment_method text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_clean_page INT := GREATEST(1, COALESCE(p_page, 1));
    v_clean_size INT := GREATEST(1, LEAST(500, COALESCE(p_page_size, 15)));
    v_offset INT := (v_clean_page - 1) * v_clean_size;
    v_total_items INT := 0;
    v_total_pages INT := 1;
    v_pending_verif INT := 0;
    v_payments JSONB := '[]'::jsonb;
BEGIN
    SELECT COUNT(*) FILTER (WHERE UPPER(COALESCE(status, '')) IN ('WAITING_CONFIRMATION', 'PENDING_MANUAL_VERIFICATION'))::INT
    INTO v_pending_verif
    FROM public.student_fee_payments
    WHERE institute_id = p_institute_id;

    WITH filtered AS (
        SELECT
            pay.id, pay.student_id, pay.invoice_id, pay.receipt_number, pay.amount_paid,
            pay.payment_method, pay.transaction_reference, COALESCE(pay.payment_date, pay.created_at) AS payment_date,
            pay.status, pay.status_remarks, pay.remarks, pay.recorded_by, pay.created_at,
            p.full_name AS student_name, p.roll_number, p.class AS class_name,
            i.invoice_number,
            COALESCE(rec.role, 'staff') AS recorded_by_role
        FROM public.student_fee_payments pay
        JOIN public.profiles p ON pay.student_id = p.id
        LEFT JOIN public.student_fee_invoices i ON pay.invoice_id = i.id
        LEFT JOIN public.profiles rec ON rec.id = pay.recorded_by
        WHERE pay.institute_id = p_institute_id
          AND (p_search IS NULL OR p_search = '' OR (
              pay.receipt_number ILIKE '%' || p_search || '%' OR
              p.full_name ILIKE '%' || p_search || '%' OR
              COALESCE(pay.transaction_reference, '') ILIKE '%' || p_search || '%' OR
              COALESCE(i.invoice_number, '') ILIKE '%' || p_search || '%'
          ))
          AND (
              p_status IS NULL OR TRIM(p_status) = '' OR UPPER(TRIM(p_status)) IN ('ALL', 'ALL STATUSES')
              OR (UPPER(TRIM(p_status)) = 'PENDING_VERIFICATION' AND UPPER(COALESCE(pay.status, '')) IN ('WAITING_CONFIRMATION', 'PENDING_MANUAL_VERIFICATION'))
              OR UPPER(COALESCE(pay.status, '')) = UPPER(TRIM(p_status))
          )
          AND (
              p_payment_method IS NULL OR TRIM(p_payment_method) = '' OR UPPER(TRIM(p_payment_method)) IN ('ALL', 'ALL MODES')
              OR COALESCE(pay.payment_method, '') ILIKE '%' || TRIM(p_payment_method) || '%'
          )
    ),
    counted AS (
        SELECT COUNT(*) AS total_items FROM filtered
    ),
    sorted_page AS (
        SELECT * FROM filtered
        ORDER BY
            CASE WHEN LOWER(COALESCE(p_sort_by, 'created_at')) = 'receipt_number' AND UPPER(COALESCE(p_sort_order, 'DESC')) = 'ASC' THEN LOWER(COALESCE(receipt_number, '')) END ASC,
            CASE WHEN LOWER(COALESCE(p_sort_by, 'created_at')) = 'receipt_number' AND UPPER(COALESCE(p_sort_order, 'DESC')) <> 'ASC' THEN LOWER(COALESCE(receipt_number, '')) END DESC,
            CASE WHEN LOWER(COALESCE(p_sort_by, 'created_at')) = 'student_name' AND UPPER(COALESCE(p_sort_order, 'DESC')) = 'ASC' THEN LOWER(COALESCE(student_name, '')) END ASC,
            CASE WHEN LOWER(COALESCE(p_sort_by, 'created_at')) = 'student_name' AND UPPER(COALESCE(p_sort_order, 'DESC')) <> 'ASC' THEN LOWER(COALESCE(student_name, '')) END DESC,
            CASE WHEN LOWER(COALESCE(p_sort_by, 'created_at')) = 'payment_date' AND UPPER(COALESCE(p_sort_order, 'DESC')) = 'ASC' THEN payment_date END ASC NULLS LAST,
            CASE WHEN LOWER(COALESCE(p_sort_by, 'created_at')) = 'payment_date' AND UPPER(COALESCE(p_sort_order, 'DESC')) <> 'ASC' THEN payment_date END DESC NULLS LAST,
            CASE WHEN LOWER(COALESCE(p_sort_by, 'created_at')) = 'payment_method' AND UPPER(COALESCE(p_sort_order, 'DESC')) = 'ASC' THEN LOWER(COALESCE(payment_method, '')) END ASC,
            CASE WHEN LOWER(COALESCE(p_sort_by, 'created_at')) = 'payment_method' AND UPPER(COALESCE(p_sort_order, 'DESC')) <> 'ASC' THEN LOWER(COALESCE(payment_method, '')) END DESC,
            CASE WHEN LOWER(COALESCE(p_sort_by, 'created_at')) = 'amount_paid' AND UPPER(COALESCE(p_sort_order, 'DESC')) = 'ASC' THEN COALESCE(amount_paid, 0) END ASC,
            CASE WHEN LOWER(COALESCE(p_sort_by, 'created_at')) = 'amount_paid' AND UPPER(COALESCE(p_sort_order, 'DESC')) <> 'ASC' THEN COALESCE(amount_paid, 0) END DESC,
            CASE WHEN LOWER(COALESCE(p_sort_by, 'created_at')) = 'status' AND UPPER(COALESCE(p_sort_order, 'DESC')) = 'ASC' THEN LOWER(COALESCE(status, '')) END ASC,
            CASE WHEN LOWER(COALESCE(p_sort_by, 'created_at')) = 'status' AND UPPER(COALESCE(p_sort_order, 'DESC')) <> 'ASC' THEN LOWER(COALESCE(status, '')) END DESC,
            CASE WHEN LOWER(COALESCE(p_sort_by, 'created_at')) = 'created_at' AND UPPER(COALESCE(p_sort_order, 'DESC')) = 'ASC' THEN created_at END ASC,
            created_at DESC, id ASC
        LIMIT v_clean_size OFFSET v_offset
    )
    SELECT
        (SELECT total_items FROM counted),
        COALESCE(
            jsonb_agg(
                jsonb_build_object(
                    'id', sp.id,
                    'student_id', sp.student_id,
                    'invoice_id', sp.invoice_id,
                    'receipt_number', sp.receipt_number,
                    'amount_paid', sp.amount_paid,
                    'payment_method', sp.payment_method,
                    'transaction_reference', sp.transaction_reference,
                    'payment_date', sp.payment_date,
                    'status', sp.status,
                    'status_remarks', sp.status_remarks,
                    'remarks', sp.remarks,
                    'recorded_by_role', sp.recorded_by_role,
                    'created_at', sp.created_at,
                    'student_name', sp.student_name,
                    'roll_number', sp.roll_number,
                    'class_name', sp.class_name,
                    'invoice_number', sp.invoice_number
                )
            ), '[]'::jsonb
        ) INTO v_total_items, v_payments
    FROM sorted_page sp;

    v_total_items := COALESCE(v_total_items, 0);
    IF v_total_items > 0 THEN
        v_total_pages := CEIL(v_total_items::numeric / v_clean_size);
    END IF;

    RETURN jsonb_build_object(
        'success', true,
        'payments', v_payments,
        'pending_verification_count', v_pending_verif,
        'pagination', jsonb_build_object(
            'page', v_clean_page,
            'page_size', v_clean_size,
            'total_items', v_total_items,
            'total_pages', v_total_pages
        )
    );
END;
$function$
;

CREATE OR REPLACE FUNCTION public.fn_list_student_fee_structures(p_institute_id uuid, p_class_grade text DEFAULT NULL::text, p_section_name text DEFAULT NULL::text, p_frequency_type text DEFAULT NULL::text, p_search text DEFAULT NULL::text, p_sort_by text DEFAULT 'default'::text, p_sort_order text DEFAULT 'ASC'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_structures JSONB := '[]'::jsonb;
    v_summary JSONB;
    v_total_annual NUMERIC(14,2) := 0.0;
    v_monthly_annual NUMERIC(14,2) := 0.0;
    v_quarterly_annual NUMERIC(14,2) := 0.0;
    v_half_yearly_annual NUMERIC(14,2) := 0.0;
    v_annual_total NUMERIC(14,2) := 0.0;
    v_one_time_total NUMERIC(14,2) := 0.0;
    v_total_heads INT := 0;
    v_sb TEXT := LOWER(TRIM(COALESCE(NULLIF(p_sort_by, ''), 'default')));
    v_sd TEXT := CASE WHEN UPPER(TRIM(COALESCE(p_sort_order, 'ASC'))) = 'DESC' THEN 'DESC' ELSE 'ASC' END;
BEGIN
    WITH matching_heads AS (
        SELECT
            s.id,
            s.institute_id,
            s.fee_name,
            s.fee_type,
            COALESCE(s.class_grade, 'All Classes') AS class_grade,
            COALESCE(s.section_name, 'All Sections') AS section_name,
            COALESCE(s.billing_cycle, 'Monthly') AS billing_cycle,
            COALESCE(s.frequency_type, 'Monthly') AS frequency_type,
            COALESCE(s.amount, 0.0) AS amount,
            -- Calculate annual commitment based on custom installment count if present, else standard multiplier
            CASE 
                WHEN s.installment_dates IS NOT NULL AND jsonb_array_length(s.installment_dates) > 0 
                    THEN COALESCE(s.amount, 0.0) * jsonb_array_length(s.installment_dates)
                WHEN COALESCE(s.frequency_type, 'Monthly') = 'One-Time' THEN COALESCE(s.amount, 0.0)
                WHEN COALESCE(s.frequency_type, 'Monthly') = 'Monthly' THEN COALESCE(s.amount, 0.0) * 12.0
                WHEN COALESCE(s.frequency_type, 'Monthly') = 'Quarterly' THEN COALESCE(s.amount, 0.0) * 4.0
                WHEN COALESCE(s.frequency_type, 'Monthly') = 'Half-Yearly' THEN COALESCE(s.amount, 0.0) * 2.0
                WHEN COALESCE(s.frequency_type, 'Monthly') = 'Annual' THEN COALESCE(s.amount, 0.0)
                ELSE COALESCE(s.amount, 0.0) * 12.0
            END AS annual_commitment,
            COALESCE(s.due_day_of_cycle, 10) AS due_day_of_cycle,
            COALESCE(s.grace_period_days, 5) AS grace_period_days,
            COALESCE(s.late_fine_amount, 0.0) AS late_fine_amount,
            COALESCE(s.late_fine_type, 'FLAT') AS late_fine_type,
            COALESCE(s.is_mandatory, true) AS is_mandatory,
            COALESCE(s.is_refundable, false) AS is_refundable,
            s.description,
            COALESCE(s.status, 'ACTIVE') AS status,
            COALESCE(s.academic_year, '2026-27') AS academic_year,
            COALESCE(s.academic_start_date, '2026-04-01'::date) AS academic_start_date,
            COALESCE(s.installment_dates, '[]'::jsonb) AS installment_dates,
            COALESCE(s.reminder_stages, '{"d_10": true, "d_5": true, "d_2": true, "d_1": true, "d_due": true, "d_overdue": true}'::jsonb) AS reminder_stages,
            CASE 
                WHEN s.installment_dates IS NOT NULL AND jsonb_array_length(s.installment_dates) > 0 
                    THEN jsonb_array_length(s.installment_dates)
                WHEN COALESCE(s.frequency_type, 'Monthly') = 'Monthly' THEN 12
                WHEN COALESCE(s.frequency_type, 'Monthly') = 'Quarterly' THEN 4
                WHEN COALESCE(s.frequency_type, 'Monthly') = 'Half-Yearly' THEN 2
                ELSE 1
            END AS installment_count,
            s.created_at,
            s.updated_at
        FROM public.student_fee_structures s
        WHERE s.institute_id = p_institute_id
          AND s.status = 'ACTIVE'
          AND (p_class_grade IS NULL OR p_class_grade = '' OR p_class_grade = 'All Classes' 
               OR s.class_grade = 'All Classes' OR s.class_grade = p_class_grade)
          AND (p_section_name IS NULL OR p_section_name = '' OR p_section_name = 'All Sections' 
               OR s.section_name = 'All Sections' OR s.section_name = p_section_name)
          AND (p_frequency_type IS NULL OR p_frequency_type = '' OR p_frequency_type = 'All' 
               OR s.frequency_type = p_frequency_type)
          AND (p_search IS NULL OR p_search = '' 
               OR s.fee_name ILIKE '%' || p_search || '%' 
               OR s.fee_type ILIKE '%' || p_search || '%'
               OR s.class_grade ILIKE '%' || p_search || '%')
    ),
    ordered_heads AS (
        SELECT m.*,
            ROW_NUMBER() OVER (ORDER BY
                CASE WHEN v_sb IN ('fee_name', 'name') AND v_sd = 'ASC' THEN LOWER(COALESCE(m.fee_name, '')) END ASC NULLS LAST,
                CASE WHEN v_sb IN ('fee_name', 'name') AND v_sd = 'DESC' THEN LOWER(COALESCE(m.fee_name, '')) END DESC NULLS LAST,
                CASE WHEN v_sb = 'fee_type' AND v_sd = 'ASC' THEN LOWER(COALESCE(m.fee_type, '')) END ASC NULLS LAST,
                CASE WHEN v_sb = 'fee_type' AND v_sd = 'DESC' THEN LOWER(COALESCE(m.fee_type, '')) END DESC NULLS LAST,
                CASE WHEN v_sb = 'class_grade' AND v_sd = 'ASC' THEN LOWER(COALESCE(m.class_grade, '')) END ASC NULLS LAST,
                CASE WHEN v_sb = 'class_grade' AND v_sd = 'DESC' THEN LOWER(COALESCE(m.class_grade, '')) END DESC NULLS LAST,
                CASE WHEN v_sb IN ('frequency_type', 'billing_cycle') AND v_sd = 'ASC' THEN LOWER(COALESCE(m.frequency_type, '')) END ASC NULLS LAST,
                CASE WHEN v_sb IN ('frequency_type', 'billing_cycle') AND v_sd = 'DESC' THEN LOWER(COALESCE(m.frequency_type, '')) END DESC NULLS LAST,
                CASE WHEN v_sb = 'amount' AND v_sd = 'ASC' THEN COALESCE(m.amount, 0) END ASC NULLS LAST,
                CASE WHEN v_sb = 'amount' AND v_sd = 'DESC' THEN COALESCE(m.amount, 0) END DESC NULLS LAST,
                CASE WHEN v_sb = 'annual_commitment' AND v_sd = 'ASC' THEN COALESCE(m.annual_commitment, 0) END ASC NULLS LAST,
                CASE WHEN v_sb = 'annual_commitment' AND v_sd = 'DESC' THEN COALESCE(m.annual_commitment, 0) END DESC NULLS LAST,
                CASE WHEN v_sb = 'installment_count' AND v_sd = 'ASC' THEN COALESCE(m.installment_count, 0) END ASC NULLS LAST,
                CASE WHEN v_sb = 'installment_count' AND v_sd = 'DESC' THEN COALESCE(m.installment_count, 0) END DESC NULLS LAST,
                CASE WHEN v_sb = 'due_day_of_cycle' AND v_sd = 'ASC' THEN COALESCE(m.due_day_of_cycle, 0) END ASC NULLS LAST,
                CASE WHEN v_sb = 'due_day_of_cycle' AND v_sd = 'DESC' THEN COALESCE(m.due_day_of_cycle, 0) END DESC NULLS LAST,
                CASE WHEN v_sb = 'created_at' AND v_sd = 'ASC' THEN m.created_at END ASC NULLS LAST,
                CASE WHEN v_sb = 'created_at' AND v_sd = 'DESC' THEN m.created_at END DESC NULLS LAST,
                CASE WHEN m.class_grade = 'All Classes' THEN 2 ELSE 1 END ASC,
                LOWER(COALESCE(m.fee_name, '')) ASC,
                m.id ASC
            ) AS _rn
        FROM matching_heads m
    )
    SELECT
        COALESCE(jsonb_agg(to_jsonb(m) - '_rn' ORDER BY m._rn), '[]'::jsonb),
        COUNT(*),
        COALESCE(SUM(m.annual_commitment), 0.0),
        COALESCE(SUM(CASE WHEN m.frequency_type = 'Monthly' THEN m.annual_commitment ELSE 0.0 END), 0.0),
        COALESCE(SUM(CASE WHEN m.frequency_type = 'Quarterly' THEN m.annual_commitment ELSE 0.0 END), 0.0),
        COALESCE(SUM(CASE WHEN m.frequency_type = 'Half-Yearly' THEN m.annual_commitment ELSE 0.0 END), 0.0),
        COALESCE(SUM(CASE WHEN m.frequency_type = 'Annual' THEN m.annual_commitment ELSE 0.0 END), 0.0),
        COALESCE(SUM(CASE WHEN m.frequency_type = 'One-Time' THEN m.annual_commitment ELSE 0.0 END), 0.0)
    INTO
        v_structures,
        v_total_heads,
        v_total_annual,
        v_monthly_annual,
        v_quarterly_annual,
        v_half_yearly_annual,
        v_annual_total,
        v_one_time_total
    FROM ordered_heads m;

    v_summary := jsonb_build_object(
        'cohort_class', COALESCE(p_class_grade, 'All Classes'),
        'cohort_section', COALESCE(p_section_name, 'All Sections'),
        'total_fee_heads', v_total_heads,
        'total_annual_liability', v_total_annual,
        'monthly_annual_total', v_monthly_annual,
        'monthly_rate', ROUND(v_monthly_annual / 12.0, 2),
        'quarterly_annual_total', v_quarterly_annual,
        'quarterly_rate', ROUND(v_quarterly_annual / 4.0, 2),
        'half_yearly_annual_total', v_half_yearly_annual,
        'annual_charges_total', v_annual_total,
        'one_time_admission_total', v_one_time_total
    );

    RETURN jsonb_build_object(
        'success', true,
        'structures', v_structures,
        'summary', v_summary
    );
END;
$function$
;

CREATE OR REPLACE FUNCTION public.fn_mq_enqueue_fee_notification(p_institute_id uuid, p_actor_id uuid, p_invoice_id uuid DEFAULT NULL::uuid, p_student_id uuid DEFAULT NULL::uuid, p_channels text[] DEFAULT ARRAY['EMAIL'::text, 'SMS'::text], p_event_kind text DEFAULT 'INVOICE_GENERATED'::text, p_custom_message text DEFAULT NULL::text, p_schedule_at timestamp with time zone DEFAULT NULL::timestamp with time zone, p_html_override text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
AS $function$
DECLARE
    v_inv RECORD;
    v_stu RECORD;
    v_parent RECORD;
    v_institute_name TEXT;
    v_ch TEXT;
    v_results JSONB := '[]'::JSONB;
    v_total_queued INT := 0;
    v_target_name TEXT;
    v_target_type TEXT;
    v_target_uid UUID;
    v_email TEXT;
    v_phone TEXT;
    v_title TEXT;
    v_subj TEXT;
    v_body TEXT;
    v_vars JSONB;
    v_enq JSONB;
    v_inv_amt NUMERIC := 0;
    v_due_str TEXT := '';
    v_inv_num TEXT := '';
BEGIN
    SELECT name INTO v_institute_name FROM public.institutes WHERE id = p_institute_id;

    IF p_invoice_id IS NOT NULL THEN
        SELECT * INTO v_inv FROM public.student_fee_invoices WHERE id = p_invoice_id AND institute_id = p_institute_id;
        IF v_inv.id IS NOT NULL AND p_student_id IS NULL THEN
            p_student_id := v_inv.student_id;
        END IF;
    ELSIF p_student_id IS NOT NULL THEN
        SELECT * INTO v_inv
        FROM public.student_fee_invoices
        WHERE student_id = p_student_id AND institute_id = p_institute_id AND status NOT IN ('Paid', 'Voided', 'Cancelled')
        ORDER BY due_date ASC
        LIMIT 1;
    END IF;

    SELECT * INTO v_stu FROM public.profiles WHERE id = p_student_id AND institute_id = p_institute_id;
    IF v_stu.id IS NULL THEN
        RETURN jsonb_build_object('success', false, 'error', 'Student profile not found');
    END IF;

    SELECT * INTO v_parent
    FROM public.profiles
    WHERE institute_id = p_institute_id AND ward_student_id = v_stu.id AND LOWER(role) = 'parent'
    LIMIT 1;

    v_target_uid := COALESCE(v_parent.id, v_stu.id);
    v_target_name := COALESCE(NULLIF(v_parent.full_name, ''), NULLIF(v_stu.father_name, ''), NULLIF(v_stu.mother_name, ''), NULLIF(v_stu.local_guardian, ''), v_stu.full_name);
    v_target_type := CASE WHEN v_parent.id IS NOT NULL OR NULLIF(v_stu.father_phone, '') IS NOT NULL THEN 'PARENT' ELSE 'STUDENT' END;

    v_email := COALESCE(NULLIF(v_parent.email, ''), NULLIF(v_stu.guardian_email, ''), NULLIF(v_stu.email, ''));
    v_phone := COALESCE(NULLIF(v_parent.phone, ''), NULLIF(v_stu.father_phone, ''), NULLIF(v_stu.mother_phone, ''), NULLIF(v_stu.guardian_phone, ''), NULLIF(v_stu.phone, ''));

    v_inv_amt := COALESCE(v_inv.balance_amount, v_inv.total_billed, 0);
    v_due_str := COALESCE(to_char(v_inv.due_date, 'DD Mon YYYY'), to_char(CURRENT_DATE + 10, 'DD Mon YYYY'));
    v_inv_num := COALESCE(v_inv.invoice_number, 'FEE-DUE');

    IF p_event_kind = 'FEE_REMINDER' THEN
        v_title := 'Fee Payment Reminder - ' || v_stu.full_name;
        v_subj := '[' || COALESCE(v_institute_name, 'EduSHAMIIT') || '] Fee Reminder ' || v_inv_num || ' - Due ' || v_due_str;
        v_body := COALESCE(NULLIF(TRIM(p_custom_message), ''),
            'Dear {{parent_name}}, reminder for {{student_name}} ({{class_name}}): fee invoice ' || v_inv_num ||
            ' of Rs. {{fee_amount}} is due on {{due_date}}. Please complete payment at your earliest convenience. - {{institution_name}}');
    ELSE
        v_title := 'Fee Invoice ' || v_inv_num || ' - ' || v_stu.full_name;
        v_subj := '[' || COALESCE(v_institute_name, 'EduSHAMIIT') || '] Fee Invoice ' || v_inv_num || ' - Due ' || v_due_str;
        v_body := COALESCE(NULLIF(TRIM(p_custom_message), ''),
            'Dear {{parent_name}}, fee invoice ' || v_inv_num || ' of Rs. {{fee_amount}} for {{student_name}} ({{class_name}}) has been generated. Due date: {{due_date}}. - {{institution_name}}');
    END IF;

    v_vars := jsonb_build_object(
        'student_name', v_stu.full_name,
        'parent_name', v_target_name,
        'class_name', COALESCE(v_stu.class, ''),
        'admission_number', COALESCE(v_stu.admission_number, ''),
        'fee_amount', TO_CHAR(v_inv_amt, 'FM99,99,990.00'),
        'due_date', v_due_str,
        'invoice_number', v_inv_num,
        'institution_name', COALESCE(v_institute_name, 'EduSHAMIIT')
    );

    FOREACH v_ch IN ARRAY COALESCE(p_channels, ARRAY['EMAIL', 'SMS'])
    LOOP
        v_ch := UPPER(TRIM(v_ch));
        v_enq := public.fn_mq_enqueue_messages(
            p_institute_id,
            p_actor_id,
            jsonb_build_object(
                'channel', v_ch,
                'message_type', 'FEE_NOTIFICATION',
                'source_module', 'STUDENT_FEES',
                'source_entity_id', COALESCE(v_inv.id, v_stu.id),
                'message_title', v_title,
                'email_subject', v_subj,
                'message_body', v_body,
                'html_body', CASE WHEN v_ch = 'EMAIL' THEN p_html_override ELSE NULL END,
                'schedule_mode', CASE WHEN p_schedule_at IS NOT NULL AND p_schedule_at > NOW() THEN 'SCHEDULED' ELSE 'INSTANT' END,
                'scheduled_at', p_schedule_at,
                'priority', 'HIGH',
                'dynamic_variables', v_vars,
                'metadata', jsonb_build_object('student_id', v_stu.id, 'invoice_id', v_inv.id, 'invoice_number', v_inv_num, 'event_kind', p_event_kind),
                'recipients', jsonb_build_array(jsonb_build_object(
                    'user_id', v_target_uid,
                    'full_name', v_target_name,
                    'recipient_type', v_target_type,
                    'email', v_email,
                    'phone', v_phone,
                    'class_name', COALESCE(v_stu.class, ''),
                    'student_name', v_stu.full_name,
                    'parent_name', v_target_name
                ))
            )
        );
        v_total_queued := v_total_queued + COALESCE((v_enq->>'queued_count')::INT, 0);
        v_results := v_results || jsonb_build_object('channel', v_ch, 'result', v_enq);
    END LOOP;

    RETURN jsonb_build_object(
        'success', true,
        'queued_count', v_total_queued,
        'channels', v_results
    );
END;
$function$
;

CREATE OR REPLACE FUNCTION public.fn_process_due_fee_schedules()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    r RECORD;
    v_results JSONB := '[]'::jsonb;
    v_run_res JSONB;
    v_count INT := 0;
BEGIN
    FOR r IN 
        SELECT id, rule_name 
        FROM public.student_fee_schedule_rules
        WHERE is_active = true 
          AND (next_run_at IS NULL OR next_run_at <= NOW())
        ORDER BY next_run_at ASC NULLS FIRST
    LOOP
        v_run_res := public.fn_execute_fee_schedule_rule(r.id, NULL, 'Automated System Scheduler');
        v_results := v_results || jsonb_build_array(v_run_res);
        v_count := v_count + 1;
    END LOOP;

    RETURN jsonb_build_object(
        'success', true,
        'rules_processed_count', v_count,
        'results', v_results
    );
END;
$function$
;

CREATE OR REPLACE FUNCTION public.fn_refund_student_fee(p_institute_id uuid, p_student_id uuid, p_amount numeric, p_refund_mode text DEFAULT 'Bank Transfer'::text, p_reference_number text DEFAULT NULL::text, p_reason text DEFAULT 'Excess fee overpayment refund'::text, p_invoice_id uuid DEFAULT NULL::uuid, p_payment_id uuid DEFAULT NULL::uuid, p_user_id uuid DEFAULT NULL::uuid, p_user_name text DEFAULT 'Finance Officer'::text, p_user_role text DEFAULT 'Finance Officer'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_seq INT := 0;
    v_ref_num TEXT;
    v_ref_id UUID;
    v_remaining NUMERIC(12,2) := p_amount;
    v_deduct NUMERIC(12,2) := 0.0;
    r_pay RECORD;
    r_inv RECORD;
    r_user RECORD;
    v_new_paid NUMERIC(12,2);
    v_new_bal NUMERIC(12,2);
    v_new_status TEXT;
    v_total_paid NUMERIC(12,2) := 0.0;
    v_total_billed NUMERIC(12,2) := 0.0;
    v_advance NUMERIC(12,2) := 0.0;
    v_user_name TEXT := p_user_name;
    v_user_email TEXT := NULL;
    v_user_role TEXT := p_user_role;
BEGIN
    IF p_amount <= 0.0 THEN
        RETURN jsonb_build_object('success', false, 'message', 'Refund amount must be greater than zero');
    END IF;

    -- Look up exact performer profile (Name, Email, Role)
    IF p_user_id IS NOT NULL THEN
        SELECT full_name, email, role INTO r_user
        FROM public.profiles
        WHERE id = p_user_id;

        IF r_user.full_name IS NOT NULL AND r_user.full_name <> '' THEN
            v_user_name := r_user.full_name;
        END IF;
        IF r_user.email IS NOT NULL AND r_user.email <> '' THEN
            v_user_email := r_user.email;
        END IF;
        IF r_user.role IS NOT NULL AND r_user.role <> '' THEN
            v_user_role := r_user.role;
        END IF;
    END IF;

    -- Calculate current financial position of the student
    SELECT 
        COALESCE(SUM(i.total_billed), 0.0),
        COALESCE(SUM(i.paid_amount), 0.0) + COALESCE((
            SELECT SUM(pay.amount_paid) 
            FROM public.student_fee_payments pay 
            WHERE pay.student_id = p_student_id AND pay.institute_id = p_institute_id 
              AND pay.invoice_id IS NULL
              AND (pay.status IS NULL OR pay.status IN ('SUCCESS', 'COMPLETED', 'VERIFIED_SUCCESS'))
        ), 0.0)
    INTO v_total_billed, v_total_paid
    FROM public.student_fee_invoices i
    WHERE i.student_id = p_student_id AND i.institute_id = p_institute_id;

    v_advance := GREATEST(0.0, v_total_paid - v_total_billed);

    -- If neither invoice nor payment is specified, this is a student surplus / overpayment refund
    IF p_invoice_id IS NULL AND p_payment_id IS NULL THEN
        IF v_advance <= 0.0 THEN
            RETURN jsonb_build_object('success', false, 'message', 'This student has no advance credit or overpayment surplus balance to refund.');
        END IF;
        IF p_amount > v_advance THEN
            RETURN jsonb_build_object('success', false, 'message', 'Refund amount cannot exceed available advance credit of ₹' || TO_CHAR(v_advance, 'FM99,99,999.00'));
        END IF;
    END IF;

    -- Sequence number for refund receipt
    SELECT COUNT(*) + 1 INTO v_seq
    FROM public.student_fee_refunds
    WHERE institute_id = p_institute_id;

    v_ref_num := 'REF-2026-' || LPAD(v_seq::text, 5, '0');

    -- Insert refund record
    INSERT INTO public.student_fee_refunds (
        institute_id, student_id, invoice_id, payment_id, refund_number,
        amount, refund_mode, reference_number, reason,
        refunded_by, refunded_by_name, status, created_at
    ) VALUES (
        p_institute_id, p_student_id, p_invoice_id, p_payment_id, v_ref_num,
        p_amount, COALESCE(p_refund_mode, 'Bank Transfer'), p_reference_number,
        COALESCE(p_reason, 'Overpayment refund'),
        p_user_id, COALESCE(v_user_name, 'Finance Officer'), 'COMPLETED', NOW()
    ) RETURNING id INTO v_ref_id;

    -- Rebalance payments & invoices
    -- Case 1: Specific payment requested
    IF p_payment_id IS NOT NULL THEN
        SELECT id, amount_paid, invoice_id, status INTO r_pay
        FROM public.student_fee_payments
        WHERE id = p_payment_id AND institute_id = p_institute_id;

        IF r_pay.id IS NOT NULL THEN
            IF r_pay.amount_paid <= p_amount THEN
                UPDATE public.student_fee_payments
                SET status = 'REFUNDED',
                    status_remarks = 'Refunded: ' || COALESCE(p_reason, 'Overpaid amount refund'),
                    status_updated_by = p_user_id,
                    status_updated_at = NOW(),
                    updated_at = NOW()
                WHERE id = r_pay.id;

                v_deduct := r_pay.amount_paid;
            ELSE
                UPDATE public.student_fee_payments
                SET amount_paid = amount_paid - p_amount,
                    status_remarks = 'Partially refunded ₹' || p_amount || ': ' || COALESCE(p_reason, 'Overpaid amount refund'),
                    status_updated_by = p_user_id,
                    status_updated_at = NOW(),
                    updated_at = NOW()
                WHERE id = r_pay.id;

                v_deduct := p_amount;
            END IF;

            -- If attached to an invoice, rebalance invoice paid amount
            IF r_pay.invoice_id IS NOT NULL THEN
                UPDATE public.student_fee_invoices
                SET paid_amount = GREATEST(0.0, paid_amount - v_deduct),
                    balance_amount = GREATEST(0.0, total_billed - (paid_amount - v_deduct)),
                    status = CASE 
                        WHEN GREATEST(0.0, paid_amount - v_deduct) >= total_billed THEN 'Paid'
                        WHEN GREATEST(0.0, paid_amount - v_deduct) > 0 THEN 'Partial'
                        ELSE 'Pending'
                    END,
                    updated_at = NOW()
                WHERE id = r_pay.invoice_id AND institute_id = p_institute_id;
            END IF;

            v_remaining := v_remaining - v_deduct;
        END IF;
    END IF;

    -- Case 2: Specific invoice requested
    IF p_invoice_id IS NOT NULL AND v_remaining > 0.0 THEN
        SELECT id, total_billed, paid_amount, balance_amount INTO r_inv
        FROM public.student_fee_invoices
        WHERE id = p_invoice_id AND institute_id = p_institute_id;

        IF r_inv.id IS NOT NULL AND r_inv.paid_amount > 0.0 THEN
            v_deduct := LEAST(r_inv.paid_amount, v_remaining);
            v_new_paid := r_inv.paid_amount - v_deduct;
            v_new_bal := GREATEST(0.0, r_inv.total_billed - v_new_paid);
            v_new_status := CASE 
                WHEN v_new_paid >= r_inv.total_billed THEN 'Paid'
                WHEN v_new_paid > 0.0 THEN 'Partial'
                ELSE 'Pending'
            END;

            UPDATE public.student_fee_invoices
            SET paid_amount = v_new_paid,
                balance_amount = v_new_bal,
                status = v_new_status,
                updated_at = NOW()
            WHERE id = r_inv.id;

            v_remaining := v_remaining - v_deduct;
        END IF;
    END IF;

    -- Case 3: General overpayment refund - First exhaust unallocated payments
    IF v_remaining > 0.0 THEN
        FOR r_pay IN 
            SELECT id, amount_paid, status
            FROM public.student_fee_payments
            WHERE student_id = p_student_id AND institute_id = p_institute_id
              AND invoice_id IS NULL
              AND (status IS NULL OR status IN ('SUCCESS', 'COMPLETED', 'VERIFIED_SUCCESS'))
            ORDER BY created_at DESC
        LOOP
            IF r_pay.amount_paid <= v_remaining THEN
                UPDATE public.student_fee_payments
                SET status = 'REFUNDED',
                    status_remarks = 'Refunded ₹' || r_pay.amount_paid || ' to student (Ref: ' || v_ref_num || ')',
                    status_updated_by = p_user_id,
                    status_updated_at = NOW(),
                    updated_at = NOW()
                WHERE id = r_pay.id;

                v_deduct := r_pay.amount_paid;
            ELSE
                UPDATE public.student_fee_payments
                SET amount_paid = amount_paid - v_remaining,
                    status_remarks = 'Refunded partial ₹' || v_remaining || ' (Ref: ' || v_ref_num || ')',
                    status_updated_by = p_user_id,
                    status_updated_at = NOW(),
                    updated_at = NOW()
                WHERE id = r_pay.id;

                v_deduct := v_remaining;
            END IF;

            v_remaining := v_remaining - v_deduct;
            EXIT WHEN v_remaining <= 0.0;
        END LOOP;
    END IF;

    -- Case 4: General overpayment refund - If still remaining, deduct from overpaid invoices
    IF v_remaining > 0.0 THEN
        FOR r_inv IN 
            SELECT id, total_billed, paid_amount, balance_amount
            FROM public.student_fee_invoices
            WHERE student_id = p_student_id AND institute_id = p_institute_id
              AND paid_amount > total_billed
            ORDER BY created_at DESC
        LOOP
            v_deduct := LEAST(r_inv.paid_amount - r_inv.total_billed, v_remaining);
            IF v_deduct <= 0.0 THEN
                v_deduct := LEAST(r_inv.paid_amount, v_remaining);
            END IF;

            v_new_paid := r_inv.paid_amount - v_deduct;
            v_new_bal := GREATEST(0.0, r_inv.total_billed - v_new_paid);
            v_new_status := CASE 
                WHEN v_new_paid >= r_inv.total_billed THEN 'Paid'
                WHEN v_new_paid > 0.0 THEN 'Partial'
                ELSE 'Pending'
            END;

            UPDATE public.student_fee_invoices
            SET paid_amount = v_new_paid,
                balance_amount = v_new_bal,
                status = v_new_status,
                updated_at = NOW()
            WHERE id = r_inv.id;

            v_remaining := v_remaining - v_deduct;
            EXIT WHEN v_remaining <= 0.0;
        END LOOP;
    END IF;

    -- Audit Log Entry with User Name, Email, and Role
    INSERT INTO public.student_fee_audit_logs (
        institute_id, student_id, entity_type, entity_id, action,
        description, old_status, new_status, amount,
        performed_by_id, performed_by_name, performed_by_email, performed_by_role, metadata, created_at
    ) VALUES (
        p_institute_id, p_student_id, 'REFUND', v_ref_id, 'REFUND_PROCESSED',
        'Fee refund of ₹' || TO_CHAR(p_amount, 'FM99,99,990.00') || ' processed (' || COALESCE(p_refund_mode, 'Bank Transfer') || '). Reason: ' || COALESCE(p_reason, 'Overpayment refund') || ' (Voucher: ' || v_ref_num || ')',
        'OVERPAID', 'REFUNDED', p_amount,
        p_user_id, COALESCE(v_user_name, 'Finance Officer'), v_user_email, COALESCE(v_user_role, 'Finance Officer'),
        jsonb_build_object(
            'refund_number', v_ref_num,
            'refund_mode', p_refund_mode,
            'reference_number', p_reference_number,
            'initial_advance', v_advance,
            'performed_by_email', v_user_email
        ),
        NOW()
    );

    RETURN jsonb_build_object(
        'success', true,
        'refund_id', v_ref_id,
        'refund_number', v_ref_num,
        'amount', p_amount,
        'message', 'Fee refund of ₹' || TO_CHAR(p_amount, 'FM99,99,990.00') || ' processed successfully'
    );
END;
$function$
;

CREATE OR REPLACE FUNCTION public.fn_reverse_student_concession(p_institute_id uuid, p_concession_id uuid, p_user_id uuid DEFAULT NULL::uuid, p_user_name text DEFAULT 'Admin'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_conc RECORD;
BEGIN
    SELECT * INTO v_conc
    FROM public.student_fee_concessions
    WHERE id = p_concession_id AND institute_id = p_institute_id;

    IF v_conc.id IS NULL THEN
        RETURN jsonb_build_object('success', false, 'message', 'Concession not found');
    END IF;

    IF v_conc.invoice_id IS NOT NULL THEN
        UPDATE public.student_fee_invoices
        SET concession_amount = GREATEST(0.0, concession_amount - v_conc.amount),
            total_billed = total_billed + v_conc.amount,
            balance_amount = balance_amount + v_conc.amount,
            status = CASE 
                WHEN due_date < CURRENT_DATE AND (balance_amount + v_conc.amount) > 0 THEN 'Overdue'
                WHEN paid_amount > 0 THEN 'Partial'
                ELSE 'Pending'
            END,
            updated_at = NOW()
        WHERE id = v_conc.invoice_id AND institute_id = p_institute_id;
    END IF;

    DELETE FROM public.student_fee_concessions WHERE id = p_concession_id;

    -- Audit Log
    INSERT INTO public.student_fee_audit_logs (
        institute_id, student_id, entity_type, entity_id, action,
        description, amount, performed_by_id, performed_by_name
    ) VALUES (
        p_institute_id, v_conc.student_id, 'CONCESSION', p_concession_id, 'CONCESSION_REVERSED',
        'Reversed concession ' || v_conc.concession_type || ' of ₹' || TO_CHAR(v_conc.amount, 'FM99,99,990.00'),
        v_conc.amount, p_user_id, p_user_name
    );

    RETURN jsonb_build_object('success', true, 'message', 'Concession reversed successfully');
END;
$function$
;

CREATE OR REPLACE FUNCTION public.fn_reverse_student_penalty(p_institute_id uuid, p_penalty_id uuid, p_user_id uuid DEFAULT NULL::uuid, p_user_name text DEFAULT 'Admin'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_pen RECORD;
BEGIN
    SELECT * INTO v_pen
    FROM public.student_fee_penalties
    WHERE id = p_penalty_id AND institute_id = p_institute_id;

    IF v_pen.id IS NULL THEN
        RETURN jsonb_build_object('success', false, 'message', 'Penalty not found');
    END IF;

    IF v_pen.invoice_id IS NOT NULL THEN
        UPDATE public.student_fee_invoices
        SET penalty_amount = GREATEST(0.0, penalty_amount - v_pen.amount),
            total_billed = GREATEST(0.0, total_billed - v_pen.amount),
            balance_amount = GREATEST(0.0, balance_amount - v_pen.amount),
            status = CASE 
                WHEN balance_amount - v_pen.amount <= 0 AND total_billed - v_pen.amount > 0 THEN 'Paid'
                WHEN paid_amount > 0 THEN 'Partial'
                ELSE status
            END,
            updated_at = NOW()
        WHERE id = v_pen.invoice_id AND institute_id = p_institute_id;
    END IF;

    DELETE FROM public.student_fee_penalties WHERE id = p_penalty_id;

    -- Audit Log
    INSERT INTO public.student_fee_audit_logs (
        institute_id, student_id, entity_type, entity_id, action,
        description, amount, performed_by_id, performed_by_name
    ) VALUES (
        p_institute_id, v_pen.student_id, 'PENALTY', p_penalty_id, 'PENALTY_REVERSED',
        'Reversed penalty ' || v_pen.penalty_type || ' of ₹' || TO_CHAR(v_pen.amount, 'FM99,99,990.00'),
        v_pen.amount, p_user_id, p_user_name
    );

    RETURN jsonb_build_object('success', true, 'message', 'Penalty reversed successfully');
END;
$function$
;

CREATE OR REPLACE FUNCTION public.fn_save_student_fee_structure(p_institute_id uuid, p_structure_id uuid, p_fee_name text, p_fee_type text, p_class_grade text, p_billing_cycle text, p_amount numeric, p_description text, p_is_mandatory boolean, p_section_name text, p_frequency_type text, p_due_day_of_cycle integer, p_grace_period_days integer, p_late_fine_amount numeric, p_late_fine_type text, p_is_refundable boolean, p_academic_year text, p_academic_start_date date DEFAULT '2026-04-01'::date, p_installment_dates jsonb DEFAULT '[]'::jsonb, p_reminder_stages jsonb DEFAULT '{"d_1": true, "d_2": true, "d_5": true, "d_10": true, "d_due": true, "d_overdue": true}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_id UUID := p_structure_id;
    v_freq TEXT := COALESCE(NULLIF(p_frequency_type, ''), 'Monthly');
    v_cycle TEXT := COALESCE(NULLIF(p_billing_cycle, ''), 'Monthly');
    v_start_date DATE := COALESCE(p_academic_start_date, '2026-04-01'::date);
    v_dates JSONB := COALESCE(p_installment_dates, '[]'::jsonb);
    v_reminders JSONB := COALESCE(p_reminder_stages, '{"d_10": true, "d_5": true, "d_2": true, "d_1": true, "d_due": true, "d_overdue": true}'::jsonb);
BEGIN
    IF v_freq IN ('One-Time', 'Monthly', 'Quarterly', 'Half-Yearly', 'Annual') AND v_cycle = 'Monthly' THEN
        v_cycle := v_freq;
    END IF;

    IF v_id IS NOT NULL THEN
        UPDATE public.student_fee_structures
        SET fee_name = p_fee_name,
            fee_type = p_fee_type,
            class_grade = COALESCE(NULLIF(p_class_grade, ''), 'All Classes'),
            section_name = COALESCE(NULLIF(p_section_name, ''), 'All Sections'),
            billing_cycle = v_cycle,
            frequency_type = v_freq,
            amount = COALESCE(p_amount, 0.0),
            description = p_description,
            is_mandatory = COALESCE(p_is_mandatory, true),
            is_refundable = COALESCE(p_is_refundable, false),
            due_day_of_cycle = COALESCE(p_due_day_of_cycle, 10),
            grace_period_days = COALESCE(p_grace_period_days, 5),
            late_fine_amount = COALESCE(p_late_fine_amount, 0.0),
            late_fine_type = COALESCE(p_late_fine_type, 'FLAT'),
            academic_year = COALESCE(p_academic_year, '2026-27'),
            academic_start_date = v_start_date,
            installment_dates = v_dates,
            reminder_stages = v_reminders,
            updated_at = NOW()
        WHERE id = v_id AND institute_id = p_institute_id;
    ELSE
        INSERT INTO public.student_fee_structures (
            institute_id, fee_name, fee_type, class_grade, section_name,
            billing_cycle, frequency_type, amount, due_day_of_cycle,
            grace_period_days, late_fine_amount, late_fine_type,
            is_mandatory, is_refundable, description, academic_year,
            academic_start_date, installment_dates, reminder_stages
        ) VALUES (
            p_institute_id, p_fee_name, p_fee_type, COALESCE(NULLIF(p_class_grade, ''), 'All Classes'),
            COALESCE(NULLIF(p_section_name, ''), 'All Sections'),
            v_cycle, v_freq, COALESCE(p_amount, 0.0), COALESCE(p_due_day_of_cycle, 10),
            COALESCE(p_grace_period_days, 5), COALESCE(p_late_fine_amount, 0.0),
            COALESCE(p_late_fine_type, 'FLAT'), COALESCE(p_is_mandatory, true),
            COALESCE(p_is_refundable, false), p_description, COALESCE(p_academic_year, '2026-27'),
            v_start_date, v_dates, v_reminders
        ) RETURNING id INTO v_id;
    END IF;

    RETURN jsonb_build_object(
        'success', true,
        'message', 'Fee structure saved successfully',
        'structure_id', v_id
    );
END;
$function$
;

CREATE OR REPLACE FUNCTION public.fn_settle_invoice_from_advance(p_institute_id uuid, p_invoice_id uuid, p_user_id uuid DEFAULT NULL::uuid, p_user_name text DEFAULT 'Admin'::text, p_user_email text DEFAULT ''::text, p_user_role text DEFAULT 'Staff'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_inv RECORD;
    v_student_id UUID;
    v_advance_avail NUMERIC(12,2) := 0.0;
    v_deduct NUMERIC(12,2) := 0.0;
    v_new_paid NUMERIC(12,2);
    v_new_bal NUMERIC(12,2);
    v_new_status TEXT;
    v_receipt_num TEXT;
    v_pay_id UUID;
BEGIN
    SELECT * INTO v_inv
    FROM public.student_fee_invoices
    WHERE id = p_invoice_id AND institute_id = p_institute_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', false, 'message', 'Invoice not found');
    END IF;

    IF v_inv.balance_amount <= 0 OR v_inv.status = 'Paid' THEN
        RETURN jsonb_build_object('success', false, 'message', 'Invoice is already fully settled');
    END IF;

    v_student_id := v_inv.student_id;
    v_advance_avail := public.fn_get_student_wallet_balance(p_institute_id, v_student_id);

    IF v_advance_avail <= 0 THEN
        RETURN jsonb_build_object(
            'success', false,
            'message', 'Student does not have any advance credit wallet balance available'
        );
    END IF;

    v_deduct := LEAST(v_inv.balance_amount, v_advance_avail);
    v_new_paid := ROUND(v_inv.paid_amount + v_deduct, 2);
    v_new_bal := GREATEST(0.0, ROUND(v_inv.total_billed - v_new_paid, 2));
    v_new_status := CASE WHEN v_new_bal <= 0 THEN 'Paid' ELSE 'Partial' END;

    UPDATE public.student_fee_invoices
    SET paid_amount = v_new_paid,
        balance_amount = v_new_bal,
        status = v_new_status,
        notes = CASE
            WHEN COALESCE(notes, '') = '' THEN 'Settled ₹' || TO_CHAR(v_deduct, 'FM99,99,990.00') || ' via Student Wallet'
            ELSE notes || E'\n[Wallet Adjusted ₹' || TO_CHAR(v_deduct, 'FM99,99,990.00') || ']'
        END,
        updated_at = NOW()
    WHERE id = p_invoice_id;

    v_receipt_num := 'REC-ADV-' || TO_CHAR(NOW(), 'YYYY') || '-' || LPAD((FLOOR(RANDOM() * 90000 + 10000))::INT::TEXT, 5, '0');

    INSERT INTO public.student_fee_payments (
        institute_id, student_id, invoice_id, receipt_number, amount_paid,
        payment_method, transaction_reference, payment_date, status, status_remarks, remarks, recorded_by
    ) VALUES (
        p_institute_id, v_student_id, p_invoice_id, v_receipt_num, v_deduct,
        'Advance Credit Wallet', 'ADV-WALLET-' || SUBSTRING(p_invoice_id::TEXT, 1, 8),
        NOW(), 'SUCCESS', 'Settled from Student Wallet advance balance',
        'Auto-settled ₹' || TO_CHAR(v_deduct, 'FM99,99,990.00') || ' from Student Wallet for ' || v_inv.invoice_number, p_user_id
    ) RETURNING id INTO v_pay_id;

    INSERT INTO public.student_fee_audit_logs (
        institute_id, student_id, entity_type, entity_id, action,
        description, old_status, new_status, amount,
        performed_by_id, performed_by_name, performed_by_email, performed_by_role
    ) VALUES (
        p_institute_id, v_student_id, 'WALLET', v_pay_id, 'WALLET_ADJUSTED',
        'Settled ₹' || TO_CHAR(v_deduct, 'FM99,99,990.00') || ' from Student Wallet for invoice ' || v_inv.invoice_number,
        v_inv.status, v_new_status, v_deduct, p_user_id, p_user_name, p_user_email, p_user_role
    );

    RETURN jsonb_build_object(
        'success', true,
        'message', 'Successfully settled ₹' || TO_CHAR(v_deduct, 'FM99,99,990.00') || ' from Student Wallet',
        'deducted_amount', v_deduct,
        'remaining_balance', v_new_bal,
        'new_status', v_new_status,
        'receipt_number', v_receipt_num,
        'remaining_advance', public.fn_get_student_wallet_balance(p_institute_id, v_student_id)
    );
END;
$function$
;

CREATE OR REPLACE FUNCTION public.fn_settle_payment_intent_from_bridge(p_institute_id uuid, p_intent_id uuid, p_amount_paise bigint DEFAULT NULL::bigint, p_utr text DEFAULT NULL::text, p_receipt_number text DEFAULT NULL::text, p_source_app text DEFAULT 'Payment Bridge'::text, p_actor_name text DEFAULT 'EduSHAMIIT Payment Bridge'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_intent RECORD;
    v_remaining NUMERIC(12,2);
    v_total_paid_tx NUMERIC(12,2);
    v_target_ids UUID[] := ARRAY[]::UUID[];
    v_inv RECORD;
    v_alloc NUMERIC(12,2);
    v_new_paid NUMERIC(12,2);
    v_new_bal NUMERIC(12,2);
    v_new_status TEXT;
    v_first_receipt TEXT := NULLIF(TRIM(p_receipt_number), '');
    v_rec_num TEXT;
    v_utr TEXT;
    v_waiting_id UUID;
    v_pay_id UUID;
    v_wallet_credited NUMERIC(12,2) := 0.0;
    v_new_wallet NUMERIC(12,2) := 0.0;
    v_inv_updated INT := 0;
BEGIN
    SELECT * INTO v_intent
    FROM public.payment_intents
    WHERE id = p_intent_id AND institute_id = p_institute_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', false, 'message', 'Payment intent not found');
    END IF;

    IF v_intent.status IN ('VERIFIED_SUCCESS', 'COMPLETED', 'PAID') THEN
        RETURN jsonb_build_object(
            'success', true,
            'already_settled', true,
            'receipt_number', COALESCE(v_intent.receipt_number, ''),
            'utr', COALESCE(v_intent.utr_number, v_intent.intent_reference),
            'wallet_credited', 0.0,
            'new_wallet_balance', public.fn_get_student_wallet_balance(p_institute_id, v_intent.student_id)
        );
    END IF;

    v_total_paid_tx := ROUND(COALESCE(NULLIF(p_amount_paise, 0), v_intent.total_amount_paise, 0) / 100.0, 2);
    IF v_total_paid_tx <= 0 THEN
        RETURN jsonb_build_object('success', false, 'message', 'Invalid bridge settlement amount');
    END IF;
    v_remaining := v_total_paid_tx;
    v_utr := COALESCE(NULLIF(TRIM(p_utr), ''), NULLIF(TRIM(v_intent.utr_number), ''), v_intent.intent_reference);

    -- Gather explicit invoice IDs from metadata->invoice_ids or intent.invoice_id
    IF v_intent.metadata IS NOT NULL AND jsonb_typeof(v_intent.metadata->'invoice_ids') = 'array' THEN
        SELECT ARRAY_AGG(elem::UUID)
        INTO v_target_ids
        FROM jsonb_array_elements_text(v_intent.metadata->'invoice_ids') AS elem
        WHERE elem ~* '^[0-9a-f-]{36}$';
    END IF;
    IF (v_target_ids IS NULL OR CARDINALITY(v_target_ids) = 0) AND v_intent.invoice_id IS NOT NULL THEN
        v_target_ids := ARRAY[v_intent.invoice_id];
    END IF;

    -- Find existing WAITING_CONFIRMATION / PENDING_MANUAL_VERIFICATION payment row created when intent started
    SELECT id INTO v_waiting_id
    FROM public.student_fee_payments
    WHERE institute_id = p_institute_id
      AND student_id = v_intent.student_id
      AND (transaction_reference = v_intent.intent_reference OR transaction_reference = v_utr)
      AND UPPER(COALESCE(status, '')) IN ('WAITING_CONFIRMATION', 'PENDING_MANUAL_VERIFICATION')
    ORDER BY created_at DESC
    LIMIT 1;

    -- Allocate FIFO across targeted open invoices (if any)
    IF v_target_ids IS NOT NULL AND CARDINALITY(v_target_ids) > 0 THEN
        FOR v_inv IN
            SELECT *
            FROM public.student_fee_invoices
            WHERE institute_id = p_institute_id
              AND student_id = v_intent.student_id
              AND id = ANY(v_target_ids)
              AND COALESCE(status, '') <> 'Cancelled'
              AND balance_amount > 0
            ORDER BY due_date ASC NULLS LAST, created_at ASC
            FOR UPDATE
        LOOP
            EXIT WHEN v_remaining <= 0;
            v_alloc := LEAST(v_inv.balance_amount, v_remaining);
            v_remaining := ROUND(v_remaining - v_alloc, 2);
            v_inv_updated := v_inv_updated + 1;

            v_new_paid := ROUND(v_inv.paid_amount + v_alloc, 2);
            v_new_bal := GREATEST(0.0, ROUND(v_inv.total_billed - v_new_paid, 2));
            v_new_status := CASE WHEN v_new_bal <= 0.0 AND v_inv.total_billed > 0 THEN 'Paid' ELSE 'Partial' END;

            UPDATE public.student_fee_invoices
            SET paid_amount = v_new_paid,
                balance_amount = v_new_bal,
                status = v_new_status,
                updated_at = NOW()
            WHERE id = v_inv.id AND institute_id = p_institute_id;

            IF v_waiting_id IS NOT NULL THEN
                v_rec_num := COALESCE(v_first_receipt, public.fn_next_student_fee_receipt_number(p_institute_id));
                UPDATE public.student_fee_payments
                SET invoice_id = v_inv.id,
                    receipt_number = v_rec_num,
                    amount_paid = v_alloc,
                    transaction_reference = v_utr,
                    payment_date = NOW(),
                    status = 'SUCCESS',
                    status_remarks = 'Auto-verified via ' || p_actor_name || ' (' || COALESCE(p_source_app, 'UPI') || ')',
                    updated_at = NOW()
                WHERE id = v_waiting_id;
                v_pay_id := v_waiting_id;
                v_waiting_id := NULL;
            ELSE
                v_rec_num := public.fn_next_student_fee_receipt_number(p_institute_id);
                INSERT INTO public.student_fee_payments (
                    institute_id, student_id, invoice_id, receipt_number, amount_paid,
                    payment_method, transaction_reference, payment_date, status, status_remarks, remarks, created_at, updated_at
                ) VALUES (
                    p_institute_id, v_intent.student_id, v_inv.id, v_rec_num, v_alloc,
                    'UPI', v_utr, NOW(), 'SUCCESS',
                    'Auto-verified via ' || p_actor_name || ' (' || COALESCE(p_source_app, 'UPI') || ')',
                    'UPI QR verified for ' || v_inv.invoice_number, NOW(), NOW()
                ) RETURNING id INTO v_pay_id;
            END IF;

            IF v_first_receipt IS NULL THEN
                v_first_receipt := v_rec_num;
            END IF;
        END LOOP;
    END IF;

    -- Credit ANY remaining surplus / overpayment directly to Student Wallet!
    IF v_remaining > 0 THEN
        v_wallet_credited := v_remaining;
        IF v_waiting_id IS NOT NULL THEN
            v_rec_num := COALESCE(v_first_receipt, public.fn_next_student_fee_receipt_number(p_institute_id));
            UPDATE public.student_fee_payments
            SET invoice_id = NULL,
                receipt_number = v_rec_num,
                amount_paid = v_wallet_credited,
                transaction_reference = v_utr,
                payment_date = NOW(),
                status = 'SUCCESS',
                status_remarks = 'Overpayment surplus credited to Student Wallet via ' || p_actor_name,
                remarks = 'Overpayment surplus ₹' || TO_CHAR(v_wallet_credited, 'FM99,99,990.00') || ' credited to Student Wallet (auto-applies to next invoice)',
                updated_at = NOW()
            WHERE id = v_waiting_id;
            v_pay_id := v_waiting_id;
            v_waiting_id := NULL;
        ELSE
            v_rec_num := public.fn_next_student_fee_receipt_number(p_institute_id);
            INSERT INTO public.student_fee_payments (
                institute_id, student_id, invoice_id, receipt_number, amount_paid,
                payment_method, transaction_reference, payment_date, status, status_remarks, remarks, created_at, updated_at
            ) VALUES (
                p_institute_id, v_intent.student_id, NULL, v_rec_num, v_wallet_credited,
                'UPI', v_utr, NOW(), 'SUCCESS',
                'Overpayment surplus credited to Student Wallet via ' || p_actor_name,
                'Overpayment surplus ₹' || TO_CHAR(v_wallet_credited, 'FM99,99,990.00') || ' credited to Student Wallet (auto-applies to next invoice)',
                NOW(), NOW()
            ) RETURNING id INTO v_pay_id;
        END IF;

        IF v_first_receipt IS NULL THEN
            v_first_receipt := v_rec_num;
        END IF;

        INSERT INTO public.student_fee_audit_logs (
            institute_id, student_id, entity_type, entity_id, action,
            description, old_status, new_status, amount,
            performed_by_id, performed_by_name, performed_by_role, created_at
        ) VALUES (
            p_institute_id, v_intent.student_id, 'WALLET', v_pay_id, 'WALLET_CREDIT',
            'Overpayment / surplus of ₹' || TO_CHAR(v_wallet_credited, 'FM99,99,990.00') || ' credited to Student Wallet (Ref: ' || v_utr || ')',
            'PENDING', 'SUCCESS', v_wallet_credited,
            NULL, p_actor_name, 'Automated Gateway', NOW()
        );
    END IF;

    v_first_receipt := COALESCE(v_first_receipt, public.fn_next_student_fee_receipt_number(p_institute_id));

    -- Mark intent VERIFIED_SUCCESS
    UPDATE public.payment_intents
    SET status = 'VERIFIED_SUCCESS',
        receipt_number = v_first_receipt,
        utr_number = v_utr,
        paid_at = NOW(),
        updated_at = NOW()
    WHERE id = p_intent_id AND institute_id = p_institute_id;

    -- Approve any pending manual reviews for this intent
    UPDATE public.payment_manual_reviews
    SET status = 'APPROVED',
        reviewer_notes = 'Auto-verified via ' || p_actor_name,
        reviewed_at = NOW()
    WHERE institute_id = p_institute_id
      AND intent_id = p_intent_id
      AND status = 'PENDING';

    INSERT INTO public.student_fee_audit_logs (
        institute_id, student_id, entity_type, entity_id, action,
        description, old_status, new_status, amount,
        performed_by_id, performed_by_name, performed_by_role, created_at
    ) VALUES (
        p_institute_id, v_intent.student_id, 'PAYMENT', COALESCE(v_pay_id, p_intent_id), 'PAYMENT_CONFIRMED',
        'UPI payment ' || v_first_receipt || ' verified for ₹' || TO_CHAR(v_total_paid_tx, 'FM99,99,990.00')
        || ' (Ref: ' || v_utr || ')'
        || CASE WHEN v_wallet_credited > 0 THEN ' [₹' || TO_CHAR(v_wallet_credited, 'FM99,99,990.00') || ' credited to Wallet]' ELSE '' END,
        'WAITING_CONFIRMATION', 'SUCCESS', v_total_paid_tx,
        NULL, p_actor_name, 'Automated Gateway', NOW()
    );

    v_new_wallet := public.fn_get_student_wallet_balance(p_institute_id, v_intent.student_id);

    RETURN jsonb_build_object(
        'success', true,
        'already_settled', false,
        'intent_id', p_intent_id,
        'student_id', v_intent.student_id,
        'receipt_number', v_first_receipt,
        'utr', v_utr,
        'total_paid', v_total_paid_tx,
        'invoices_updated', v_inv_updated,
        'wallet_credited', v_wallet_credited,
        'new_wallet_balance', v_new_wallet
    );
END;
$function$
;

CREATE OR REPLACE FUNCTION public.fn_settle_student_invoices_from_advance(p_institute_id uuid, p_student_id uuid, p_user_id uuid DEFAULT NULL::uuid, p_user_name text DEFAULT 'Admin'::text, p_user_email text DEFAULT ''::text, p_user_role text DEFAULT 'Staff'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_inv RECORD;
    v_advance_avail NUMERIC(12,2) := 0.0;
    v_settled_count INT := 0;
    v_total_deducted NUMERIC(12,2) := 0.0;
    v_res JSONB;
BEGIN
    v_advance_avail := public.fn_get_student_wallet_balance(p_institute_id, p_student_id);

    IF v_advance_avail <= 0 THEN
        RETURN jsonb_build_object(
            'success', false,
            'message', 'Student does not have any advance credit wallet balance available'
        );
    END IF;

    FOR v_inv IN (
        SELECT id, invoice_number, balance_amount
        FROM public.student_fee_invoices
        WHERE student_id = p_student_id
          AND institute_id = p_institute_id
          AND COALESCE(status, '') <> 'Cancelled'
          AND balance_amount > 0
        ORDER BY due_date ASC NULLS LAST, created_at ASC
    ) LOOP
        EXIT WHEN v_advance_avail <= 0;

        v_res := public.fn_settle_invoice_from_advance(
            p_institute_id, v_inv.id, p_user_id, p_user_name, p_user_email, p_user_role
        );

        IF COALESCE((v_res->>'success')::BOOLEAN, FALSE) = TRUE THEN
            v_settled_count := v_settled_count + 1;
            v_total_deducted := v_total_deducted + COALESCE((v_res->>'deducted_amount')::NUMERIC, 0.0);
            v_advance_avail := COALESCE((v_res->>'remaining_advance')::NUMERIC, 0.0);
        END IF;
    END LOOP;

    RETURN jsonb_build_object(
        'success', true,
        'message', 'Settled ' || v_settled_count::TEXT || ' invoice(s) using ₹' || TO_CHAR(v_total_deducted, 'FM99,99,990.00') || ' from Student Wallet',
        'invoices_settled', v_settled_count,
        'total_deducted', v_total_deducted,
        'remaining_advance', public.fn_get_student_wallet_balance(p_institute_id, p_student_id)
    );
END;
$function$
;

CREATE OR REPLACE FUNCTION public.fn_student_fee_account_details(p_institute_id uuid, p_student_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_student JSONB;
    v_invoices JSONB;
    v_payments JSONB;
    v_concessions JSONB;
    v_penalties JSONB;
    v_audit_logs JSONB;
    v_refunds JSONB;
    v_total_billed NUMERIC(12,2) := 0.0;
    v_total_paid NUMERIC(12,2) := 0.0;
    v_balance NUMERIC(12,2) := 0.0;
    v_advance NUMERIC(12,2) := 0.0;
    v_unalloc_cash NUMERIC(12,2) := 0.0;
    v_wallet_used NUMERIC(12,2) := 0.0;
    v_status TEXT := 'Pending';
BEGIN
    SELECT jsonb_build_object(
        'id', p.id,
        'name', p.full_name,
        'class_name', COALESCE(p.class, '10A'),
        'roll_number', COALESCE(p.roll_number::text, '-'),
        'admission_number', COALESCE(p.admission_number, ''),
        'email', p.email,
        'phone', p.phone,
        'avatar_url', p.avatar_url
    ) INTO v_student
    FROM public.profiles p
    WHERE p.id = p_student_id AND p.institute_id = p_institute_id;

    IF v_student IS NULL THEN
        RETURN jsonb_build_object('success', false, 'message', 'Student profile not found');
    END IF;

    SELECT COALESCE(
        jsonb_agg(
            jsonb_build_object(
                'id', i.id,
                'invoice_number', i.invoice_number,
                'title', i.title,
                'fee_type', i.fee_type,
                'fee_plan', i.fee_plan,
                'academic_year', i.academic_year,
                'billing_date', i.billing_date,
                'due_date', i.due_date,
                'subtotal', i.subtotal,
                'concession_amount', i.concession_amount,
                'penalty_amount', i.penalty_amount,
                'total_billed', i.total_billed,
                'paid_amount', i.paid_amount,
                'balance_amount', i.balance_amount,
                'status', i.status,
                'created_at', i.created_at
            ) ORDER BY i.created_at DESC
        ), '[]'::jsonb
    ) INTO v_invoices
    FROM public.student_fee_invoices i
    WHERE i.student_id = p_student_id AND i.institute_id = p_institute_id;

    SELECT COALESCE(
        jsonb_agg(
            jsonb_build_object(
                'id', pay.id,
                'receipt_number', pay.receipt_number,
                'amount_paid', pay.amount_paid,
                'payment_method', pay.payment_method,
                'transaction_reference', pay.transaction_reference,
                'status', pay.status,
                'remarks', pay.remarks,
                'created_at', pay.created_at
            ) ORDER BY pay.created_at DESC
        ), '[]'::jsonb
    ) INTO v_payments
    FROM public.student_fee_payments pay
    WHERE pay.student_id = p_student_id AND pay.institute_id = p_institute_id;

    SELECT COALESCE(
        jsonb_agg(
            jsonb_build_object(
                'id', c.id,
                'concession_type', c.concession_type,
                'amount', c.amount,
                'reason', c.reason,
                'created_at', c.created_at
            ) ORDER BY c.created_at DESC
        ), '[]'::jsonb
    ) INTO v_concessions
    FROM public.student_fee_concessions c
    WHERE c.student_id = p_student_id AND c.institute_id = p_institute_id;

    SELECT COALESCE(
        jsonb_agg(
            jsonb_build_object(
                'id', pen.id,
                'penalty_type', pen.penalty_type,
                'amount', pen.amount,
                'reason', pen.reason,
                'created_at', pen.created_at
            ) ORDER BY pen.created_at DESC
        ), '[]'::jsonb
    ) INTO v_penalties
    FROM public.student_fee_penalties pen
    WHERE pen.student_id = p_student_id AND pen.institute_id = p_institute_id;

    SELECT COALESCE(
        jsonb_agg(
            jsonb_build_object(
                'id', r.id,
                'refund_number', r.refund_number,
                'amount', r.amount,
                'refund_mode', r.refund_mode,
                'reference_number', r.reference_number,
                'reason', r.reason,
                'refunded_by_name', r.refunded_by_name,
                'status', r.status,
                'created_at', r.created_at
            ) ORDER BY r.created_at DESC
        ), '[]'::jsonb
    ) INTO v_refunds
    FROM public.student_fee_refunds r
    WHERE r.student_id = p_student_id AND r.institute_id = p_institute_id;

    SELECT COALESCE(
        jsonb_agg(
            jsonb_build_object(
                'id', a.id,
                'action', a.action,
                'description', a.description,
                'amount', a.amount,
                'performed_by_id', a.performed_by_id,
                'performed_by_name', COALESCE(NULLIF(p.full_name, ''), a.performed_by_name, 'System'),
                'performed_by_email', COALESCE(a.performed_by_email, p.email, ''),
                'performed_by_role', COALESCE(NULLIF(p.role, ''), a.performed_by_role, 'Staff'),
                'created_at', a.created_at
            ) ORDER BY a.created_at DESC
        ), '[]'::jsonb
    ) INTO v_audit_logs
    FROM public.student_fee_audit_logs a
    LEFT JOIN public.profiles p ON p.id = a.performed_by_id
    WHERE a.student_id = p_student_id AND a.institute_id = p_institute_id
    LIMIT 50;

    v_advance := public.fn_get_student_wallet_balance(p_institute_id, p_student_id);

    SELECT
        COALESCE(SUM(pay.amount_paid) FILTER (
            WHERE pay.invoice_id IS NULL AND NOT public.fn_is_wallet_payment_method(pay.payment_method)
        ), 0.0),
        COALESCE(SUM(pay.amount_paid) FILTER (
            WHERE public.fn_is_wallet_payment_method(pay.payment_method)
        ), 0.0)
    INTO v_unalloc_cash, v_wallet_used
    FROM public.student_fee_payments pay
    WHERE pay.student_id = p_student_id AND pay.institute_id = p_institute_id
      AND UPPER(COALESCE(pay.status, 'SUCCESS')) IN ('SUCCESS', 'COMPLETED', 'VERIFIED_SUCCESS');

    SELECT
        COALESCE(SUM(i.total_billed), 0.0),
        GREATEST(0.0, COALESCE(SUM(i.paid_amount), 0.0) + v_unalloc_cash - v_wallet_used),
        COALESCE(SUM(i.balance_amount), 0.0)
    INTO v_total_billed, v_total_paid, v_balance
    FROM public.student_fee_invoices i
    WHERE i.student_id = p_student_id AND i.institute_id = p_institute_id
      AND COALESCE(i.status, '') <> 'Cancelled';

    IF v_total_billed = 0.0 AND v_total_paid = 0.0 AND v_advance = 0.0 THEN
        v_status := 'Unbilled';
    ELSIF v_advance > 0 AND v_balance <= 0 THEN
        v_status := 'Overpaid';
    ELSIF v_balance <= 0.0 AND v_total_billed > 0 THEN
        v_status := 'Paid';
    ELSIF v_total_paid > 0 THEN
        v_status := 'Partial';
    ELSIF EXISTS (SELECT 1 FROM public.student_fee_invoices WHERE student_id = p_student_id AND institute_id = p_institute_id AND due_date < CURRENT_DATE AND balance_amount > 0) THEN
        v_status := 'Overdue';
    ELSE
        v_status := 'Pending';
    END IF;

    v_student := v_student || jsonb_build_object(
        'total_billed', v_total_billed,
        'paid_amount', v_total_paid,
        'balance_amount', v_balance,
        'advance_amount', v_advance,
        'status', v_status
    );

    RETURN jsonb_build_object(
        'success', true,
        'student', v_student,
        'invoices', v_invoices,
        'payments', v_payments,
        'concessions', v_concessions,
        'penalties', v_penalties,
        'refunds', v_refunds,
        'audit_logs', v_audit_logs
    );
END;
$function$
;

CREATE OR REPLACE FUNCTION public.fn_student_fee_dashboard_kpis(p_institute_id uuid, p_academic_year text DEFAULT '2026-27'::text, p_class_name text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_total_students INT := 0;
    v_total_billed NUMERIC(14,2) := 0.0;
    v_total_collected NUMERIC(14,2) := 0.0;
    v_pending_dues NUMERIC(14,2) := 0.0;
    v_overdue_amount NUMERIC(14,2) := 0.0;
    v_advance_amount NUMERIC(14,2) := 0.0;
    v_paid_count INT := 0;
    v_partial_count INT := 0;
    v_pending_count INT := 0;
    v_overdue_count INT := 0;
    v_overpaid_count INT := 0;
    v_unbilled_count INT := 0;
    v_structures_count INT := 0;
    v_invoices_count INT := 0;
    v_payments_count INT := 0;
    v_coll_rate NUMERIC(5,1) := 0.0;
    v_norm_year TEXT := public.fn_normalize_academic_year(p_academic_year);
BEGIN
    SELECT COUNT(*) INTO v_total_students
    FROM public.profiles
    WHERE institute_id = p_institute_id
      AND role = 'student'
      AND (p_class_name IS NULL OR p_class_name IN ('All Classes', 'All', '') OR class = p_class_name);

    WITH student_finances AS (
        SELECT
            p.id AS student_id,
            COALESCE(SUM(i.total_billed), 0.0) AS billed,
            GREATEST(0.0,
                COALESCE(SUM(i.paid_amount), 0.0)
                + COALESCE((
                    SELECT SUM(pay.amount_paid)
                    FROM public.student_fee_payments pay
                    WHERE pay.student_id = p.id AND pay.institute_id = p.institute_id
                      AND pay.invoice_id IS NULL
                      AND NOT public.fn_is_wallet_payment_method(pay.payment_method)
                      AND UPPER(COALESCE(pay.status, 'SUCCESS')) IN ('SUCCESS', 'COMPLETED', 'VERIFIED_SUCCESS')
                ), 0.0)
                - COALESCE((
                    SELECT SUM(pay.amount_paid)
                    FROM public.student_fee_payments pay
                    WHERE pay.student_id = p.id AND pay.institute_id = p.institute_id
                      AND public.fn_is_wallet_payment_method(pay.payment_method)
                      AND UPPER(COALESCE(pay.status, 'SUCCESS')) IN ('SUCCESS', 'COMPLETED', 'VERIFIED_SUCCESS')
                ), 0.0)
            ) AS paid,
            COALESCE(SUM(i.balance_amount), 0.0) AS balance,
            public.fn_get_student_wallet_balance(p_institute_id, p.id) AS advance,
            MAX(i.due_date) AS max_due_date
        FROM public.profiles p
        LEFT JOIN public.student_fee_invoices i
            ON p.id = i.student_id
           AND i.institute_id = p.institute_id
           AND COALESCE(i.status, '') <> 'Cancelled'
           AND (v_norm_year IS NULL OR public.fn_normalize_academic_year(i.academic_year) = v_norm_year)
        WHERE p.institute_id = p_institute_id
          AND p.role = 'student'
          AND (p_class_name IS NULL OR p_class_name IN ('All Classes', 'All', '') OR p.class = p_class_name)
        GROUP BY p.id, p.institute_id
    ),
    classified AS (
        SELECT
            student_id,
            billed,
            paid,
            balance,
            advance,
            CASE
                WHEN billed = 0.0 AND paid = 0.0 AND advance = 0.0 THEN 'Unbilled'
                WHEN advance > 0.0 AND balance <= 0.0 THEN 'Overpaid'
                WHEN balance <= 0.0 AND billed > 0.0 THEN 'Paid'
                WHEN max_due_date < CURRENT_DATE AND balance > 0.0 THEN 'Overdue'
                WHEN paid > 0.0 AND balance > 0.0 THEN 'Partial'
                ELSE 'Pending'
            END AS computed_status
        FROM student_finances
    )
    SELECT
        COALESCE(SUM(billed), 0.0),
        COALESCE(SUM(paid), 0.0),
        COALESCE(SUM(CASE WHEN computed_status IN ('Partial', 'Pending') THEN balance ELSE 0.0 END), 0.0),
        COALESCE(SUM(CASE WHEN computed_status = 'Overdue' THEN balance ELSE 0.0 END), 0.0),
        COALESCE(SUM(advance), 0.0),
        COUNT(CASE WHEN computed_status = 'Paid' THEN 1 END),
        COUNT(CASE WHEN computed_status = 'Partial' THEN 1 END),
        COUNT(CASE WHEN computed_status = 'Pending' THEN 1 END),
        COUNT(CASE WHEN computed_status = 'Overdue' THEN 1 END),
        COUNT(CASE WHEN computed_status = 'Overpaid' THEN 1 END),
        COUNT(CASE WHEN computed_status = 'Unbilled' THEN 1 END)
    INTO
        v_total_billed, v_total_collected, v_pending_dues, v_overdue_amount, v_advance_amount,
        v_paid_count, v_partial_count, v_pending_count, v_overdue_count, v_overpaid_count, v_unbilled_count
    FROM classified;

    SELECT COUNT(*) INTO v_structures_count FROM public.student_fee_structures WHERE institute_id = p_institute_id;

    SELECT COUNT(*) INTO v_invoices_count
    FROM public.student_fee_invoices inv
    JOIN public.profiles pr ON pr.id = inv.student_id AND pr.institute_id = inv.institute_id
    WHERE inv.institute_id = p_institute_id
      AND COALESCE(inv.status, '') <> 'Cancelled'
      AND (v_norm_year IS NULL OR public.fn_normalize_academic_year(inv.academic_year) = v_norm_year)
      AND (p_class_name IS NULL OR p_class_name IN ('All Classes', 'All', '') OR pr.class = p_class_name);

    SELECT COUNT(*) INTO v_payments_count
    FROM public.student_fee_payments pay
    JOIN public.profiles pr ON pr.id = pay.student_id AND pr.institute_id = pay.institute_id
    WHERE pay.institute_id = p_institute_id
      AND (p_class_name IS NULL OR p_class_name IN ('All Classes', 'All', '') OR pr.class = p_class_name);

    IF v_total_billed > 0 THEN
        v_coll_rate := ROUND((LEAST(v_total_collected, v_total_billed) / v_total_billed * 100)::numeric, 1);
    END IF;

    RETURN jsonb_build_object(
        'success', true,
        'kpis', jsonb_build_object(
            'total_billed', v_total_billed,
            'total_collected', v_total_collected,
            'pending_dues', v_pending_dues,
            'overdue_amount', v_overdue_amount,
            'advance_amount', v_advance_amount,
            'collection_rate', v_coll_rate,
            'collection_rate_formatted', v_coll_rate::text || '% Collection',
            'total_students', v_total_students,
            'paid_students_count', v_paid_count,
            'partial_students_count', v_partial_count,
            'pending_students_count', v_pending_count,
            'overdue_students_count', v_overdue_count,
            'overpaid_students_count', v_overpaid_count,
            'unbilled_students_count', v_unbilled_count,
            'fee_structures_count', v_structures_count,
            'invoices_count', v_invoices_count,
            'payments_count', v_payments_count
        )
    );
END;
$function$
;

CREATE OR REPLACE FUNCTION public.fn_student_fee_metadata(p_institute_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_classes JSONB;
    v_years JSONB;
    v_fee_types JSONB;
    v_payment_modes JSONB;
    v_concession_types JSONB;
    v_penalty_types JSONB;
BEGIN
    SELECT COALESCE(jsonb_agg(DISTINCT c.name ORDER BY c.name ASC), '[]'::jsonb)
    INTO v_classes
    FROM public.academic_classes c
    WHERE c.institute_id = p_institute_id
      AND c.deleted_at IS NULL
      AND c.status = 'ACTIVE';

    SELECT COALESCE(jsonb_agg(public.fn_normalize_academic_year(v.value_name) ORDER BY v.sort_order), '["2026-27", "2025-26", "2024-25", "2027-28"]'::jsonb)
    INTO v_years
    FROM public.lookup_values v
    JOIN public.lookup_keys k ON v.lookup_key_id = k.id
    WHERE k.key_code = 'ACADEMIC_YEAR'
      AND k.deleted_at IS NULL
      AND v.institute_id = p_institute_id
      AND v.status = 'ACTIVE'
      AND v.deleted_at IS NULL;

    SELECT COALESCE(jsonb_agg(v.value_name ORDER BY v.sort_order), '["Tuition Fee", "Admission Fee", "Exam Fee", "Library Fee", "Transport Fee", "Laboratory Fee", "Sports Fee", "Hostel Fee", "Annual Development Charges"]'::jsonb)
    INTO v_fee_types
    FROM public.lookup_values v
    JOIN public.lookup_keys k ON v.lookup_key_id = k.id
    WHERE k.key_code = 'STUDENT_FEE_TYPE'
      AND v.institute_id = p_institute_id
      AND v.status = 'ACTIVE'
      AND v.deleted_at IS NULL;

    SELECT COALESCE(jsonb_agg(v.value_name ORDER BY v.sort_order), '["Cash", "UPI", "Net Banking", "Debit Card", "Credit Card", "Cheque", "Demand Draft"]'::jsonb)
    INTO v_payment_modes
    FROM public.lookup_values v
    JOIN public.lookup_keys k ON v.lookup_key_id = k.id
    WHERE k.key_code = 'PAYMENT_MODE'
      AND v.institute_id = p_institute_id
      AND v.status = 'ACTIVE'
      AND v.deleted_at IS NULL;

    SELECT COALESCE(jsonb_agg(v.value_name ORDER BY v.sort_order), '["Merit Scholarship", "Staff Ward Concession", "Sibling Discount", "Financial Aid / EWS", "Sports Excellence Waiver"]'::jsonb)
    INTO v_concession_types
    FROM public.lookup_values v
    JOIN public.lookup_keys k ON v.lookup_key_id = k.id
    WHERE k.key_code = 'STUDENT_FEE_CONCESSION_TYPE'
      AND v.institute_id = p_institute_id
      AND v.status = 'ACTIVE'
      AND v.deleted_at IS NULL;

    SELECT COALESCE(jsonb_agg(v.value_name ORDER BY v.sort_order), '["Late Fee Surcharge", "Bounced Cheque Penalty", "Library Overdue Fine", "Hostel Property Damage Surcharge"]'::jsonb)
    INTO v_penalty_types
    FROM public.lookup_values v
    JOIN public.lookup_keys k ON v.lookup_key_id = k.id
    WHERE k.key_code = 'STUDENT_FEE_PENALTY_TYPE'
      AND v.institute_id = p_institute_id
      AND v.status = 'ACTIVE'
      AND v.deleted_at IS NULL;

    RETURN jsonb_build_object(
        'success', true,
        'classes', v_classes,
        'academic_years', v_years,
        'fee_types', v_fee_types,
        'payment_modes', v_payment_modes,
        'concession_types', v_concession_types,
        'penalty_types', v_penalty_types
    );
END;
$function$
;

CREATE OR REPLACE FUNCTION public.fn_student_fee_roster(p_institute_id uuid, p_academic_year text DEFAULT '2026 - 2027'::text, p_search text DEFAULT NULL::text, p_class_name text DEFAULT NULL::text, p_status text DEFAULT NULL::text, p_sort_by text DEFAULT 'name'::text, p_sort_order text DEFAULT 'ASC'::text, p_page integer DEFAULT 1, p_page_size integer DEFAULT 10)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_total_items INT := 0;
    v_total_pages INT := 1;
    v_offset INT := 0;
    v_students JSONB := '[]'::jsonb;
    v_clean_page INT := GREATEST(1, COALESCE(p_page, 1));
    v_clean_size INT := GREATEST(1, LEAST(100, COALESCE(p_page_size, 10)));
BEGIN
    v_offset := (v_clean_page - 1) * v_clean_size;

    WITH student_calc AS (
        SELECT
            p.id AS student_id,
            p.full_name AS student_name,
            COALESCE(p.email, '') AS student_email,
            COALESCE(p.phone, '') AS student_phone,
            COALESCE(NULLIF(p.class, ''), '10A') AS class_name,
            COALESCE(NULLIF(p.roll_number::text, ''), '-') AS roll_number,
            COALESCE(p.admission_number, 'ADM-' || UPPER(SUBSTRING(p.id::text, 1, 6))) AS admission_number,
            p.avatar_url,
            COALESCE(MAX(i.fee_plan), 'Monthly') AS fee_plan,
            COALESCE(SUM(i.total_billed), 0.0) AS total_billed,
            GREATEST(0.0,
                COALESCE(SUM(i.paid_amount), 0.0)
                + COALESCE((
                    SELECT SUM(pay.amount_paid)
                    FROM public.student_fee_payments pay
                    WHERE pay.student_id = p.id AND pay.institute_id = p.institute_id
                      AND pay.invoice_id IS NULL
                      AND NOT public.fn_is_wallet_payment_method(pay.payment_method)
                      AND UPPER(COALESCE(pay.status, 'SUCCESS')) IN ('SUCCESS', 'COMPLETED', 'VERIFIED_SUCCESS')
                ), 0.0)
                - COALESCE((
                    SELECT SUM(pay.amount_paid)
                    FROM public.student_fee_payments pay
                    WHERE pay.student_id = p.id AND pay.institute_id = p.institute_id
                      AND public.fn_is_wallet_payment_method(pay.payment_method)
                      AND UPPER(COALESCE(pay.status, 'SUCCESS')) IN ('SUCCESS', 'COMPLETED', 'VERIFIED_SUCCESS')
                ), 0.0)
            ) AS paid_amount,
            COALESCE(SUM(i.balance_amount), 0.0) AS balance_amount,
            public.fn_get_student_wallet_balance(p_institute_id, p.id) AS advance_amount,
            MAX(i.due_date) AS max_due_date,
            MAX(i.id::text) AS latest_invoice_id,
            MAX(i.invoice_number) AS latest_invoice_number,
            COUNT(i.id) AS invoices_count
        FROM public.profiles p
        LEFT JOIN public.student_fee_invoices i
            ON p.id = i.student_id
           AND i.institute_id = p.institute_id
           AND COALESCE(i.status, '') <> 'Cancelled'
           AND (p_academic_year IS NULL OR p_academic_year = '' OR REPLACE(i.academic_year, ' ', '') = REPLACE(p_academic_year, ' ', ''))
        WHERE p.institute_id = p_institute_id
          AND p.role = 'student'
          AND (p_search IS NULL OR p_search = '' OR (
              p.full_name ILIKE '%' || p_search || '%' OR
              p.email ILIKE '%' || p_search || '%' OR
              p.roll_number::text ILIKE '%' || p_search || '%' OR
              p.admission_number ILIKE '%' || p_search || '%'
          ))
          AND (p_class_name IS NULL OR p_class_name IN ('All Classes', 'All', '') OR p.class = p_class_name)
        GROUP BY p.id, p.full_name, p.email, p.phone, p.class, p.roll_number, p.admission_number, p.avatar_url
    ),
    student_classified AS (
        SELECT
            sc.*,
            CASE
                WHEN sc.total_billed = 0.0 AND sc.paid_amount = 0.0 AND sc.advance_amount = 0.0 THEN 'Unbilled'
                WHEN sc.advance_amount > 0.0 AND sc.balance_amount <= 0.0 THEN 'Overpaid'
                WHEN sc.balance_amount <= 0.0 AND sc.total_billed > 0.0 THEN 'Paid'
                WHEN sc.max_due_date < CURRENT_DATE AND sc.balance_amount > 0.0 THEN 'Overdue'
                WHEN sc.paid_amount > 0.0 AND sc.balance_amount > 0.0 THEN 'Partial'
                ELSE 'Pending'
            END AS computed_status
        FROM student_calc sc
    ),
    filtered AS (
        SELECT * FROM student_classified
        WHERE (
            p_status IS NULL OR p_status IN ('All Status', 'All Fees', 'All', '')
            OR (LOWER(p_status) IN ('overpaid', 'over paid', 'advance', 'credit') AND (computed_status = 'Overpaid' OR advance_amount > 0))
            OR (LOWER(p_status) = 'paid' AND computed_status = 'Paid')
            OR (LOWER(p_status) = 'partial' AND computed_status = 'Partial')
            OR (LOWER(p_status) = 'pending' AND computed_status = 'Pending')
            OR (LOWER(p_status) = 'overdue' AND computed_status = 'Overdue')
            OR (LOWER(p_status) = 'unbilled' AND computed_status = 'Unbilled')
            OR (computed_status ILIKE p_status)
        )
    ),
    counted AS (
        SELECT COUNT(*) AS total_items FROM filtered
    ),
    sorted_page AS (
        SELECT *
        FROM filtered f
        ORDER BY
            CASE WHEN UPPER(p_sort_order) = 'ASC' AND LOWER(p_sort_by) = 'name' THEN f.student_name END ASC NULLS LAST,
            CASE WHEN UPPER(p_sort_order) = 'DESC' AND LOWER(p_sort_by) = 'name' THEN f.student_name END DESC NULLS LAST,
            CASE WHEN UPPER(p_sort_order) = 'ASC' AND LOWER(p_sort_by) = 'billed' THEN f.total_billed END ASC NULLS LAST,
            CASE WHEN UPPER(p_sort_order) = 'DESC' AND LOWER(p_sort_by) = 'billed' THEN f.total_billed END DESC NULLS LAST,
            CASE WHEN UPPER(p_sort_order) = 'ASC' AND LOWER(p_sort_by) = 'paid' THEN f.paid_amount END ASC NULLS LAST,
            CASE WHEN UPPER(p_sort_order) = 'DESC' AND LOWER(p_sort_by) = 'paid' THEN f.paid_amount END DESC NULLS LAST,
            CASE WHEN UPPER(p_sort_order) = 'ASC' AND LOWER(p_sort_by) = 'balance' THEN f.balance_amount END ASC NULLS LAST,
            CASE WHEN UPPER(p_sort_order) = 'DESC' AND LOWER(p_sort_by) = 'balance' THEN f.balance_amount END DESC NULLS LAST,
            CASE WHEN UPPER(p_sort_order) = 'ASC' AND LOWER(p_sort_by) = 'advance' THEN f.advance_amount END ASC NULLS LAST,
            CASE WHEN UPPER(p_sort_order) = 'DESC' AND LOWER(p_sort_by) = 'advance' THEN f.advance_amount END DESC NULLS LAST,
            CASE WHEN UPPER(p_sort_order) = 'ASC' AND LOWER(p_sort_by) = 'status' THEN f.computed_status END ASC NULLS LAST,
            CASE WHEN UPPER(p_sort_order) = 'DESC' AND LOWER(p_sort_by) = 'status' THEN f.computed_status END DESC NULLS LAST,
            CASE WHEN UPPER(p_sort_order) = 'ASC' AND LOWER(p_sort_by) = 'class' THEN f.class_name END ASC NULLS LAST,
            CASE WHEN UPPER(p_sort_order) = 'DESC' AND LOWER(p_sort_by) = 'class' THEN f.class_name END DESC NULLS LAST,
            CASE WHEN UPPER(p_sort_order) = 'ASC' AND LOWER(p_sort_by) = 'admission_number' THEN f.admission_number END ASC NULLS LAST,
            CASE WHEN UPPER(p_sort_order) = 'DESC' AND LOWER(p_sort_by) = 'admission_number' THEN f.admission_number END DESC NULLS LAST,
            f.student_name ASC
        LIMIT v_clean_size OFFSET v_offset
    )
    SELECT
        (SELECT total_items FROM counted),
        COALESCE(
            jsonb_agg(
                jsonb_build_object(
                    'student_id', sp.student_id,
                    'student_name', sp.student_name,
                    'student_email', sp.student_email,
                    'student_phone', sp.student_phone,
                    'class_name', sp.class_name,
                    'roll_number', sp.roll_number,
                    'admission_number', sp.admission_number,
                    'avatar_url', sp.avatar_url,
                    'fee_plan', sp.fee_plan,
                    'total_billed', sp.total_billed,
                    'total_billed_formatted', '₹ ' || TO_CHAR(sp.total_billed, 'FM99,99,990.00'),
                    'paid_amount', sp.paid_amount,
                    'paid_amount_formatted', '₹ ' || TO_CHAR(sp.paid_amount, 'FM99,99,990.00'),
                    'balance_amount', sp.balance_amount,
                    'balance_amount_formatted', CASE WHEN sp.balance_amount = 0 THEN '₹ 0.00' ELSE '₹ ' || TO_CHAR(sp.balance_amount, 'FM99,99,990.00') END,
                    'advance_amount', sp.advance_amount,
                    'advance_amount_formatted', CASE WHEN sp.advance_amount = 0 THEN '₹ 0.00' ELSE '+₹ ' || TO_CHAR(sp.advance_amount, 'FM99,99,990.00') END,
                    'status', sp.computed_status,
                    'latest_invoice_id', sp.latest_invoice_id,
                    'latest_invoice_number', sp.latest_invoice_number,
                    'due_date', sp.max_due_date,
                    'invoices_count', sp.invoices_count
                )
            ), '[]'::jsonb
        )
    INTO v_total_items, v_students
    FROM sorted_page sp;

    v_total_items := COALESCE(v_total_items, 0);
    IF v_total_items > 0 THEN
        v_total_pages := CEIL(v_total_items::numeric / v_clean_size);
    ELSE
        v_total_pages := 1;
    END IF;

    RETURN jsonb_build_object(
        'success', true,
        'students', v_students,
        'pagination', jsonb_build_object(
            'page', v_clean_page,
            'page_size', v_clean_size,
            'total_items', v_total_items,
            'total_pages', v_total_pages,
            'sort_by', p_sort_by,
            'sort_order', p_sort_order
        )
    );
END;
$function$
;

CREATE OR REPLACE FUNCTION public.fn_student_submit_utr_payment(p_institute_id uuid, p_intent_id uuid, p_utr_number text, p_actor_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_utr TEXT := TRIM(COALESCE(p_utr_number, ''));
    v_intent RECORD;
    v_match_event RECORD;
    v_pay_id UUID;
    v_actor_name TEXT := 'Student';
    v_actor_email TEXT := '';
    v_actor_role TEXT := 'student';
    v_rec_num TEXT;
BEGIN
    IF LENGTH(v_utr) < 6 THEN
        RETURN jsonb_build_object('success', false, 'message', 'Please enter a valid transaction reference / UTR number (minimum 6 characters)');
    END IF;

    SELECT * INTO v_intent
    FROM public.payment_intents
    WHERE id = p_intent_id AND institute_id = p_institute_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', false, 'message', 'Payment intent not found');
    END IF;

    UPDATE public.payment_intents
    SET utr_number = v_utr, updated_at = NOW()
    WHERE id = p_intent_id AND institute_id = p_institute_id;

    -- Check for matching bridge notification event first
    SELECT id, event_uuid, amount_paise, source_app, sender_name, masked_sender_identifier, notification_timestamp
    INTO v_match_event
    FROM public.payment_notification_events
    WHERE institute_id = p_institute_id
      AND candidate_match_status <> 'MATCHED_CANDIDATE'
      AND (
          transaction_reference = v_utr
          OR transaction_reference ILIKE '%' || v_utr || '%'
          OR v_utr ILIKE '%' || transaction_reference || '%'
      )
    ORDER BY notification_timestamp DESC
    LIMIT 1;

    IF FOUND THEN
        RETURN jsonb_build_object(
            'success', true,
            'has_matching_event', true,
            'event', jsonb_build_object(
                'id', v_match_event.id,
                'amount_paise', v_match_event.amount_paise,
                'source_app', COALESCE(v_match_event.source_app, 'UPI'),
                'masked_sender_identifier', v_match_event.masked_sender_identifier,
                'notification_timestamp', v_match_event.notification_timestamp
            )
        );
    END IF;

    IF p_actor_id IS NOT NULL THEN
        SELECT COALESCE(full_name, 'User'), COALESCE(email, ''), COALESCE(role, 'student')
        INTO v_actor_name, v_actor_email, v_actor_role
        FROM public.profiles
        WHERE id = p_actor_id;
    END IF;

    UPDATE public.payment_intents
    SET status = 'PENDING_MANUAL_VERIFICATION', updated_at = NOW()
    WHERE id = p_intent_id AND institute_id = p_institute_id;

    -- Update linked student_fee_payments row so Admin Payments Registry & Drawer immediately see the UTR!
    UPDATE public.student_fee_payments
    SET status = 'PENDING_MANUAL_VERIFICATION',
        transaction_reference = v_utr,
        status_remarks = 'UTR ' || v_utr || ' submitted (Ref: ' || v_intent.intent_reference || ') — pending finance verification',
        updated_at = NOW()
    WHERE institute_id = p_institute_id
      AND student_id = v_intent.student_id
      AND (transaction_reference = v_intent.intent_reference OR transaction_reference = v_utr)
    RETURNING id, receipt_number INTO v_pay_id, v_rec_num;

    IF v_pay_id IS NULL THEN
        v_rec_num := public.fn_next_student_fee_receipt_number(p_institute_id);
        INSERT INTO public.student_fee_payments (
            institute_id, student_id, invoice_id, receipt_number, amount_paid,
            payment_method, transaction_reference, payment_date, status, status_remarks,
            remarks, recorded_by, created_at, updated_at
        ) VALUES (
            p_institute_id, v_intent.student_id, v_intent.invoice_id, v_rec_num,
            ROUND(v_intent.total_amount_paise / 100.0, 2),
            'UPI', v_utr, NOW(), 'PENDING_MANUAL_VERIFICATION',
            'UTR ' || v_utr || ' submitted for intent ' || v_intent.intent_reference,
            'Submitted UTR awaiting manual verification', COALESCE(p_actor_id, v_intent.student_id), NOW(), NOW()
        ) RETURNING id INTO v_pay_id;
    END IF;

    INSERT INTO public.payment_manual_reviews (
        institute_id, intent_id, review_reason, status, possible_matches
    ) VALUES (
        p_institute_id, p_intent_id,
        'UTR ' || v_utr || ' submitted for manual verification',
        'PENDING',
        jsonb_build_object('intent_id', p_intent_id, 'payment_id', v_pay_id, 'utr', v_utr, 'receipt_number', v_rec_num)
    );

    INSERT INTO public.student_fee_audit_logs (
        institute_id, student_id, entity_type, entity_id, action,
        description, old_status, new_status, amount,
        performed_by_id, performed_by_name, performed_by_email, performed_by_role, created_at
    ) VALUES (
        p_institute_id, v_intent.student_id, 'PAYMENT', v_pay_id, 'UTR_SUBMITTED',
        'Submitted UTR reference ' || v_utr || ' for QR Ref ' || v_intent.intent_reference || ' (₹' || TO_CHAR(v_intent.total_amount_paise / 100.0, 'FM99,99,990.00') || ')',
        'WAITING_CONFIRMATION', 'PENDING_MANUAL_VERIFICATION', ROUND(v_intent.total_amount_paise / 100.0, 2),
        p_actor_id, v_actor_name, v_actor_email, v_actor_role, NOW()
    );

    RETURN jsonb_build_object(
        'success', true,
        'has_matching_event', false,
        'auto_verified', false,
        'payment_id', v_pay_id,
        'receipt_number', v_rec_num,
        'message', 'UTR reference submitted successfully. Our finance department will verify and update your balance. If amount was debited, your funds are safe; duplicate deductions are refunded to source within 7 business days.'
    );
END;
$function$
;

CREATE OR REPLACE FUNCTION public.fn_update_student_payment_verification_status(p_institute_id uuid, p_payment_id uuid, p_new_status text, p_remarks text DEFAULT NULL::text, p_user_id uuid DEFAULT NULL::uuid, p_user_name text DEFAULT 'Finance Officer'::text, p_user_email text DEFAULT ''::text, p_user_role text DEFAULT 'Finance Officer'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_pay RECORD;
    v_inv RECORD;
    v_old_status TEXT;
    v_norm_status TEXT := UPPER(TRIM(COALESCE(p_new_status, '')));
    v_amt NUMERIC(12,2);
    v_new_paid NUMERIC(12,2);
    v_new_bal NUMERIC(12,2);
    v_inv_status TEXT;
    v_desc TEXT;
BEGIN
    SELECT * INTO v_pay
    FROM public.student_fee_payments
    WHERE id = p_payment_id AND institute_id = p_institute_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', false, 'message', 'Payment record not found');
    END IF;

    v_old_status := UPPER(TRIM(COALESCE(v_pay.status, 'SUCCESS')));
    IF v_norm_status IN ('COMPLETED', 'SUCCESS', 'PAID', 'VERIFIED', 'APPROVE', 'APPROVED') THEN
        v_norm_status := 'SUCCESS';
    ELSIF v_norm_status IN ('WAITING', 'WAITING_CONFIRMATION', 'WAITING CONFIRMATION') THEN
        v_norm_status := 'WAITING_CONFIRMATION';
    ELSIF v_norm_status IN ('PENDING_MANUAL_VERIFICATION', 'PENDING_VERIFICATION') THEN
        v_norm_status := 'PENDING_MANUAL_VERIFICATION';
    ELSIF v_norm_status IN ('FAILED', 'FAIL', 'REJECTED', 'REJECT') THEN
        v_norm_status := 'FAILED';
    ELSIF v_norm_status IN ('REFUNDED', 'REFUND') THEN
        v_norm_status := 'REFUNDED';
    ELSE
        RETURN jsonb_build_object('success', false, 'message', 'Unsupported status: ' || p_new_status);
    END IF;

    v_amt := COALESCE(v_pay.amount_paid, 0.0);

    IF v_old_status <> v_norm_status THEN
        IF v_old_status IN ('SUCCESS', 'COMPLETED', 'VERIFIED_SUCCESS')
           AND v_norm_status NOT IN ('SUCCESS', 'COMPLETED', 'VERIFIED_SUCCESS')
           AND v_pay.invoice_id IS NOT NULL THEN
            SELECT * INTO v_inv
            FROM public.student_fee_invoices
            WHERE id = v_pay.invoice_id AND institute_id = p_institute_id
            FOR UPDATE;

            IF FOUND THEN
                v_new_paid := GREATEST(0.0, ROUND(v_inv.paid_amount - v_amt, 2));
                v_new_bal := GREATEST(0.0, ROUND(v_inv.total_billed - v_new_paid, 2));
                v_inv_status := CASE
                    WHEN v_new_paid > v_inv.total_billed AND v_inv.total_billed > 0 THEN 'Overpaid'
                    WHEN v_new_bal <= 0.0 AND v_inv.total_billed > 0 THEN 'Paid'
                    WHEN v_new_paid > 0 THEN 'Partial'
                    WHEN v_inv.due_date < CURRENT_DATE THEN 'Overdue'
                    ELSE 'Pending'
                END;

                UPDATE public.student_fee_invoices
                SET paid_amount = v_new_paid, balance_amount = v_new_bal, status = v_inv_status, updated_at = NOW()
                WHERE id = v_inv.id AND institute_id = p_institute_id;
            END IF;

        ELSIF v_old_status NOT IN ('SUCCESS', 'COMPLETED', 'VERIFIED_SUCCESS')
              AND v_norm_status = 'SUCCESS'
              AND v_pay.invoice_id IS NOT NULL THEN
            SELECT * INTO v_inv
            FROM public.student_fee_invoices
            WHERE id = v_pay.invoice_id AND institute_id = p_institute_id
            FOR UPDATE;

            IF FOUND THEN
                v_new_paid := ROUND(v_inv.paid_amount + v_amt, 2);
                v_new_bal := GREATEST(0.0, ROUND(v_inv.total_billed - v_new_paid, 2));
                v_inv_status := CASE
                    WHEN v_new_paid > v_inv.total_billed AND v_inv.total_billed > 0 THEN 'Overpaid'
                    WHEN v_new_bal <= 0.0 AND v_inv.total_billed > 0 THEN 'Paid'
                    ELSE 'Partial'
                END;

                UPDATE public.student_fee_invoices
                SET paid_amount = v_new_paid, balance_amount = v_new_bal, status = v_inv_status, updated_at = NOW()
                WHERE id = v_inv.id AND institute_id = p_institute_id;
            END IF;
        END IF;

        UPDATE public.student_fee_payments
        SET status = v_norm_status,
            status_remarks = COALESCE(NULLIF(TRIM(p_remarks), ''), status_remarks),
            status_updated_by = p_user_id,
            status_updated_at = NOW(),
            updated_at = NOW()
        WHERE id = p_payment_id AND institute_id = p_institute_id;

        IF v_pay.transaction_reference IS NOT NULL AND v_pay.transaction_reference <> '' THEN
            UPDATE public.payment_intents
            SET status = CASE
                    WHEN v_norm_status = 'SUCCESS' THEN 'VERIFIED_SUCCESS'
                    WHEN v_norm_status = 'FAILED' THEN 'FAILED'
                    ELSE status
                END,
                receipt_number = CASE WHEN v_norm_status = 'SUCCESS' THEN v_pay.receipt_number ELSE receipt_number END,
                paid_at = CASE WHEN v_norm_status = 'SUCCESS' THEN NOW() ELSE paid_at END,
                updated_at = NOW()
            WHERE institute_id = p_institute_id
              AND student_id = v_pay.student_id
              AND (intent_reference = v_pay.transaction_reference OR utr_number = v_pay.transaction_reference);

            UPDATE public.payment_manual_reviews
            SET status = CASE WHEN v_norm_status = 'SUCCESS' THEN 'APPROVED' WHEN v_norm_status = 'FAILED' THEN 'REJECTED' ELSE status END,
                reviewer_notes = COALESCE(NULLIF(TRIM(p_remarks), ''), reviewer_notes),
                reviewed_by = p_user_id,
                reviewed_at = NOW()
            WHERE institute_id = p_institute_id
              AND (
                  (possible_matches->>'payment_id') = p_payment_id::TEXT
                  OR (possible_matches->>'utr') = v_pay.transaction_reference
              );
        END IF;

        v_desc := 'Payment ' || v_pay.receipt_number || ' status changed from ' || v_old_status || ' to ' || v_norm_status || '.';
        IF NULLIF(TRIM(p_remarks), '') IS NOT NULL THEN
            v_desc := v_desc || ' Remarks: ' || TRIM(p_remarks);
        END IF;

        INSERT INTO public.student_fee_audit_logs (
            institute_id, student_id, entity_type, entity_id, action,
            description, old_status, new_status, amount,
            performed_by_id, performed_by_name, performed_by_email, performed_by_role, created_at
        ) VALUES (
            p_institute_id, v_pay.student_id, 'PAYMENT', p_payment_id, 'STATUS_UPDATED',
            v_desc, v_old_status, v_norm_status, v_amt,
            p_user_id, p_user_name, p_user_email, p_user_role, NOW()
        );
    END IF;

    RETURN jsonb_build_object(
        'success', true,
        'message', 'Payment status successfully updated to ' || v_norm_status,
        'new_status', v_norm_status,
        'new_wallet_balance', public.fn_get_student_wallet_balance(p_institute_id, v_pay.student_id)
    );
END;
$function$
;

CREATE OR REPLACE FUNCTION public.fn_void_student_payment(p_institute_id uuid, p_payment_id uuid, p_user_id uuid DEFAULT NULL::uuid, p_user_name text DEFAULT 'Admin'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'vault', 'storage', 'extensions', 'pg_catalog'
AS $function$
DECLARE
    v_status TEXT;
    v_amt NUMERIC(12,2);
    v_inv_id UUID;
    v_rcpt TEXT;
    v_student_id UUID;
BEGIN
    SELECT status, amount_paid, invoice_id, receipt_number, student_id
    INTO v_status, v_amt, v_inv_id, v_rcpt, v_student_id
    FROM public.student_fee_payments
    WHERE id = p_payment_id AND institute_id = p_institute_id;

    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', false, 'message', 'Payment receipt not found');
    END IF;

    -- Strict Anti-Fraud Guard: Completed/cleared payments cannot be deleted
    IF UPPER(COALESCE(v_status, '')) IN ('COMPLETED', 'SUCCESS', 'CLEARED', 'PAID') OR v_amt > 0 THEN
        RETURN jsonb_build_object(
            'success', false,
            'message', 'Completed payment receipts are audit-locked and cannot be deleted to prevent fraud and maintain financial compliance.'
        );
    END IF;

    IF v_inv_id IS NOT NULL THEN
        UPDATE public.student_fee_invoices
        SET paid_amount = GREATEST(0, paid_amount - v_amt),
            balance_amount = balance_amount + v_amt,
            status = 'Pending',
            updated_at = NOW()
        WHERE id = v_inv_id;
    END IF;

    DELETE FROM public.student_fee_payments WHERE id = p_payment_id;

    RETURN jsonb_build_object('success', true, 'message', 'Payment record voided successfully');
END;
$function$
;


INSERT INTO public.schema_migrations (version)
VALUES ('074_fix_security_approvals_missing_sps_and_audit.sql')
ON CONFLICT (version) DO NOTHING;

COMMIT;

