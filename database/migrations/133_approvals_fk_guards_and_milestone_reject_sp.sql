-- ============================================================================
-- Migration 133: Cross-Org Approval Profile Resolver (FK Guard), XP Milestone
--                Reject SP & Updated Approval Decision Stored Procedures
-- ============================================================================
BEGIN;

-- ----------------------------------------------------------------------------
-- 1. Helper: Safely resolve any actor UUID (profiles / platform_users /
--    master_users) to an existing public.profiles.id, or NULL so FK columns
--    referencing profiles(id) never throw 23503 when Platform Owners act.
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_resolve_approval_profile_id(
    p_actor_id UUID,
    p_institute_id UUID DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_pid UUID;
    v_email TEXT;
BEGIN
    IF p_actor_id IS NULL THEN
        RETURN NULL;
    END IF;

    SELECT id INTO v_pid
    FROM public.profiles
    WHERE id = p_actor_id
    LIMIT 1;
    IF v_pid IS NOT NULL THEN
        RETURN v_pid;
    END IF;

    SELECT LOWER(TRIM(email)) INTO v_email
    FROM public.platform_users
    WHERE id = p_actor_id AND deleted_at IS NULL
    LIMIT 1;

    IF v_email IS NULL THEN
        SELECT LOWER(TRIM(email)) INTO v_email
        FROM public.master_users
        WHERE (id = p_actor_id OR auth_user_id = p_actor_id) AND deleted_at IS NULL
        LIMIT 1;
    END IF;

    IF v_email IS NOT NULL AND v_email <> '' THEN
        SELECT id INTO v_pid
        FROM public.profiles
        WHERE LOWER(TRIM(email)) = v_email
          AND (p_institute_id IS NULL OR institute_id = p_institute_id)
        ORDER BY CASE WHEN institute_id = p_institute_id THEN 0 ELSE 1 END, created_at ASC
        LIMIT 1;
        IF v_pid IS NOT NULL THEN
            RETURN v_pid;
        END IF;
    END IF;

    RETURN NULL;
END;
$function$;

-- ----------------------------------------------------------------------------
-- 2. Upgrade fn_finance_decide_voucher with FK-safe profile resolution
-- ----------------------------------------------------------------------------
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
    v_profile_actor UUID := public.fn_resolve_approval_profile_id(p_actor_id, p_institute_id);
BEGIN
    SELECT * INTO v_row
    FROM public.finance_manual_entries
    WHERE id = p_voucher_id AND institute_id = p_institute_id;

    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Financial voucher not found');
    END IF;

    IF v_act IN ('APPROVE', 'APPROVED') THEN
        IF v_row.created_by IS NOT NULL AND (v_row.created_by = p_actor_id OR v_row.created_by = v_profile_actor) THEN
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
        approved_by = CASE WHEN v_new_status = 'Approved' THEN v_profile_actor ELSE approved_by END,
        approved_at = CASE WHEN v_new_status = 'Approved' THEN NOW() ELSE approved_at END,
        updated_by = v_profile_actor,
        updated_at = NOW()
    WHERE id = p_voucher_id
    RETURNING * INTO v_row;

    IF v_row.created_by IS NOT NULL AND v_row.created_by <> p_actor_id AND (v_profile_actor IS NULL OR v_row.created_by <> v_profile_actor) THEN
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
            '/platform/finance?tab=4&id=' || p_voucher_id::TEXT,
            'all',
            p_actor_id,
            NULL
        );
    END IF;

    RETURN jsonb_build_object('success', TRUE, 'data', to_jsonb(v_row));
END;
$function$;

-- ----------------------------------------------------------------------------
-- 3. Upgrade fn_hr_decide_policy with FK-safe profile resolution
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_hr_decide_policy(
    p_institute_id UUID,
    p_policy_id UUID,
    p_action TEXT,
    p_actor_id UUID,
    p_actor_email TEXT,
    p_actor_role TEXT DEFAULT 'admin',
    p_comments_or_reason TEXT DEFAULT NULL,
    p_allow_self_approve BOOLEAN DEFAULT FALSE
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_pol public.hr_policies%ROWTYPE;
    v_act TEXT := LOWER(TRIM(COALESCE(p_action, '')));
    v_clean_text TEXT := NULLIF(TRIM(COALESCE(p_comments_or_reason, '')), '');
    v_target_status TEXT;
    v_profile_actor UUID := public.fn_resolve_approval_profile_id(p_actor_id, p_institute_id);
BEGIN
    SELECT * INTO v_pol
    FROM public.hr_policies
    WHERE id = p_policy_id AND institute_id = p_institute_id AND COALESCE(is_deleted, FALSE) = FALSE;

    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Policy not found.');
    END IF;

    IF v_act = 'approve' THEN
        IF UPPER(COALESCE(v_pol.status, '')) <> 'PENDING_REVIEW' THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Only PENDING_REVIEW policies can be approved (current: ' || COALESCE(v_pol.status, 'UNKNOWN') || ').');
        END IF;
        IF NOT p_allow_self_approve AND v_pol.created_by IS NOT NULL AND (v_pol.created_by = p_actor_id OR v_pol.created_by = v_profile_actor) THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 403, 'error', 'Policy author cannot approve their own policy submission.');
        END IF;
        v_target_status := 'APPROVED';
        UPDATE public.hr_policies
        SET status = 'APPROVED',
            approved_at = NOW(),
            approved_by = v_profile_actor,
            approved_by_name = COALESCE(NULLIF(TRIM(p_actor_email), ''), 'Reviewer'),
            updated_at = NOW(),
            updated_by = v_profile_actor
        WHERE id = p_policy_id AND institute_id = p_institute_id
        RETURNING * INTO v_pol;
    ELSIF v_act = 'reject' THEN
        IF v_clean_text IS NULL THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Rejection reason is mandatory.');
        END IF;
        v_target_status := 'REJECTED';
        UPDATE public.hr_policies
        SET status = 'REJECTED',
            rejection_reason = v_clean_text,
            updated_at = NOW(),
            updated_by = v_profile_actor
        WHERE id = p_policy_id AND institute_id = p_institute_id
        RETURNING * INTO v_pol;
    ELSE
        RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Invalid action.');
    END IF;

    INSERT INTO public.hr_policy_approvals (
        institute_id, policy_id, version_number, from_status, to_status,
        performed_by, performer_name, performer_role, comments
    ) VALUES (
        p_institute_id, p_policy_id, COALESCE(v_pol.current_version, '1.0'),
        'PENDING_REVIEW', v_target_status, v_profile_actor, p_actor_email, p_actor_role, v_clean_text
    );

    RETURN jsonb_build_object('success', TRUE, 'data', to_jsonb(v_pol), 'created_by', v_pol.created_by, 'title', v_pol.title);
END;
$function$;

-- ----------------------------------------------------------------------------
-- 4. Upgrade fn_calendar_decide_schedule & fn_decide_document_approval
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_calendar_decide_schedule(
    p_schedule_id UUID,
    p_action TEXT,
    p_actor_id UUID,
    p_reason TEXT DEFAULT NULL,
    p_allow_self_approve BOOLEAN DEFAULT FALSE
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_sch public.schedules%ROWTYPE;
    v_act TEXT := LOWER(TRIM(COALESCE(p_action, '')));
    v_clean_reason TEXT := NULLIF(TRIM(COALESCE(p_reason, '')), '');
    v_new_status TEXT;
    v_profile_actor UUID;
BEGIN
    SELECT * INTO v_sch FROM public.schedules WHERE id = p_schedule_id AND deleted_at IS NULL LIMIT 1;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Schedule not found.');
    END IF;

    v_profile_actor := public.fn_resolve_approval_profile_id(p_actor_id, v_sch.institute_id);

    IF v_act = 'approve' THEN
        IF NOT p_allow_self_approve AND v_sch.created_by IS NOT NULL AND (v_sch.created_by = p_actor_id OR v_sch.created_by = v_profile_actor) THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 403, 'error', 'Schedule requester cannot approve their own schedule request.');
        END IF;
        v_new_status := 'scheduled';
    ELSIF v_act = 'reject' THEN
        IF v_clean_reason IS NULL THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Rejection reason is mandatory when rejecting a schedule.');
        END IF;
        v_new_status := 'rejected';
    ELSE
        RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Invalid decision.');
    END IF;

    UPDATE public.schedules
    SET status = v_new_status,
        approval_status = CASE WHEN v_act = 'approve' THEN 'approved' ELSE 'rejected' END,
        approved_by = v_profile_actor,
        approved_at = NOW(),
        updated_at = NOW()
    WHERE id = p_schedule_id;

    RETURN jsonb_build_object(
        'success', TRUE,
        'schedule_id', p_schedule_id,
        'status', v_new_status,
        'title', v_sch.title,
        'created_by', v_sch.created_by,
        'institute_id', v_sch.institute_id
    );
END;
$function$;

CREATE OR REPLACE FUNCTION public.fn_decide_document_approval(
    p_institute_id TEXT,
    p_doc_id UUID,
    p_actor_id UUID,
    p_action TEXT,
    p_comments_or_reason TEXT DEFAULT NULL,
    p_allow_self_approve BOOLEAN DEFAULT FALSE
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_pending RECORD;
    v_act TEXT := LOWER(TRIM(COALESCE(p_action, '')));
    v_clean_text TEXT := NULLIF(TRIM(COALESCE(p_comments_or_reason, '')), '');
    v_target_status TEXT;
    v_req_uid UUID;
    v_profile_actor UUID;
    v_inst_uuid UUID;
BEGIN
    SELECT da.id AS approval_id, da.requester_id, d.title, d.owner_id, d.is_deleted
    INTO v_pending
    FROM public.document_approvals da
    JOIN public.user_documents d ON d.id = da.document_id
    WHERE da.document_id = p_doc_id
      AND da.institute_id = p_institute_id
      AND LOWER(COALESCE(da.status, '')) IN ('pending', 'in review')
    ORDER BY da.submitted_at DESC NULLS LAST
    LIMIT 1;

    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Document has no pending approval request');
    END IF;
    IF COALESCE(v_pending.is_deleted, FALSE) THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Cannot process a document that is in Trash. Restore it first.');
    END IF;

    BEGIN
        v_inst_uuid := p_institute_id::UUID;
    EXCEPTION WHEN OTHERS THEN
        v_inst_uuid := NULL;
    END;
    v_profile_actor := public.fn_resolve_approval_profile_id(p_actor_id, v_inst_uuid);
    v_req_uid := COALESCE(v_pending.requester_id, v_pending.owner_id);

    IF v_act = 'approve' THEN
        IF NOT p_allow_self_approve AND v_req_uid IS NOT NULL AND (v_req_uid = p_actor_id OR v_req_uid = v_profile_actor) THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 403, 'error', 'Requester cannot approve their own document submission');
        END IF;
        v_target_status := 'Approved';
    ELSIF v_act = 'reject' THEN
        IF v_clean_text IS NULL THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Rejection reason is mandatory');
        END IF;
        v_target_status := 'Rejected';
    ELSE
        RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Invalid document decision action');
    END IF;

    UPDATE public.user_documents
    SET approval_status = v_target_status,
        approval_notes = COALESCE(v_clean_text, v_target_status),
        updated_at = NOW()
    WHERE id = p_doc_id AND institute_id = p_institute_id;

    UPDATE public.document_approvals
    SET status = v_target_status,
        approver_id = v_profile_actor,
        reviewed_at = NOW(),
        comments = CASE WHEN v_target_status = 'Approved' THEN COALESCE(v_clean_text, 'Approved') ELSE comments END,
        rejection_reason = CASE WHEN v_target_status = 'Rejected' THEN v_clean_text ELSE rejection_reason END
    WHERE id = v_pending.approval_id;

    RETURN jsonb_build_object(
        'success', TRUE,
        'status', v_target_status,
        'title', COALESCE(v_pending.title, 'Document'),
        'requester_id', v_req_uid
    );
END;
$function$;

-- ----------------------------------------------------------------------------
-- 5. Upgrade fn_approve_reject_notice with FK-safe profile resolution
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_approve_reject_notice(
    p_institute_id UUID,
    p_notice_id UUID,
    p_approver_id UUID,
    p_action TEXT,
    p_reason TEXT DEFAULT NULL::text
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_approver_name TEXT;
    v_approver_role TEXT;
    v_new_status TEXT;
    v_new_approval_status TEXT;
    v_profile_actor UUID := public.fn_resolve_approval_profile_id(p_approver_id, p_institute_id);
BEGIN
    SELECT full_name, COALESCE(role, 'admin')
    INTO v_approver_name, v_approver_role
    FROM public.profiles
    WHERE id = COALESCE(v_profile_actor, p_approver_id)
    LIMIT 1;

    IF v_approver_name IS NULL THEN
        SELECT full_name, COALESCE(role, 'platform_owner')
        INTO v_approver_name, v_approver_role
        FROM public.platform_users
        WHERE id = p_approver_id AND deleted_at IS NULL
        LIMIT 1;
    END IF;
    v_approver_name := COALESCE(v_approver_name, 'Platform Approver');
    v_approver_role := COALESCE(v_approver_role, 'admin');

    IF p_action = 'approve' THEN
        v_new_status := 'published';
        v_new_approval_status := 'approved';
    ELSIF p_action = 'reject' THEN
        IF p_reason IS NULL OR TRIM(p_reason) = '' THEN
            RETURN jsonb_build_object('success', FALSE, 'error', 'Rejection reason is mandatory');
        END IF;
        v_new_status := 'rejected';
        v_new_approval_status := 'rejected';
    ELSIF p_action = 'request_changes' THEN
        IF p_reason IS NULL OR TRIM(p_reason) = '' THEN
            RETURN jsonb_build_object('success', FALSE, 'error', 'Comment/reason for changes is mandatory');
        END IF;
        v_new_status := 'draft';
        v_new_approval_status := 'changes_requested';
    ELSE
        RETURN jsonb_build_object('success', FALSE, 'error', 'Invalid approval action');
    END IF;

    UPDATE public.notices
    SET
        status = v_new_status,
        approval_status = v_new_approval_status,
        approved_by = v_profile_actor,
        approved_at = NOW(),
        rejection_reason = p_reason,
        published_at = CASE WHEN v_new_status = 'published' AND published_at IS NULL THEN NOW() ELSE published_at END,
        updated_at = NOW()
    WHERE id = p_notice_id AND (institute_id = p_institute_id OR institute_id IS NULL);

    INSERT INTO public.notice_audit_logs (
        institute_id, notice_id, user_id, user_name, user_role, action, details
    ) VALUES (
        p_institute_id, p_notice_id, v_profile_actor, v_approver_name, v_approver_role, p_action,
        jsonb_build_object('status', v_new_status, 'approval_status', v_new_approval_status, 'reason', p_reason)
    );

    RETURN jsonb_build_object(
        'success', TRUE,
        'notice_id', p_notice_id,
        'status', v_new_status,
        'approval_status', v_new_approval_status
    );
END;
$function$;

-- ----------------------------------------------------------------------------
-- 6. Upgrade fn_xp_approve_milestone + Add fn_xp_reject_milestone SP
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_xp_approve_milestone(
    p_institute_id UUID,
    p_user_id UUID,
    p_goal_id UUID,
    p_milestone_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_ms RECORD;
    v_goal RECORD;
    v_profile_actor UUID := public.fn_resolve_approval_profile_id(p_user_id, p_institute_id);
BEGIN
    UPDATE public.xp_goal_milestones
    SET status = 'APPROVED',
        approved_by = v_profile_actor,
        approved_at = NOW(),
        xp_awarded = TRUE
    WHERE id = p_milestone_id AND goal_id = p_goal_id AND institute_id = p_institute_id
    RETURNING * INTO v_ms;
    IF v_ms.id IS NULL THEN
        RETURN NULL;
    END IF;

    SELECT * INTO v_goal FROM public.xp_goals WHERE id = p_goal_id;
    IF COALESCE(v_ms.xp_reward, 0) > 0 AND v_goal.owner_id IS NOT NULL THEN
        PERFORM public.fn_xp_award_event(
            p_institute_id,
            v_goal.owner_id,
            v_ms.xp_reward,
            'goal_milestone',
            p_milestone_id,
            'Milestone reached: ' || v_ms.title,
            NULL,
            'GOALS_OKRS',
            COALESCE(v_profile_actor, p_user_id),
            'goal_ms:' || p_milestone_id::TEXT
        );
    END IF;
    RETURN to_jsonb(v_ms);
END;
$function$;

CREATE OR REPLACE FUNCTION public.fn_xp_reject_milestone(
    p_institute_id UUID,
    p_user_id UUID,
    p_goal_id UUID,
    p_milestone_id UUID,
    p_reason TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_ms RECORD;
    v_goal RECORD;
    v_clean_reason TEXT := NULLIF(TRIM(COALESCE(p_reason, '')), '');
    v_profile_actor UUID := public.fn_resolve_approval_profile_id(p_user_id, p_institute_id);
BEGIN
    IF v_clean_reason IS NULL THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Rejection reason is mandatory');
    END IF;

    UPDATE public.xp_goal_milestones
    SET status = 'REJECTED',
        approved_by = v_profile_actor,
        approved_at = NOW(),
        xp_awarded = FALSE
    WHERE id = p_milestone_id AND goal_id = p_goal_id AND institute_id = p_institute_id
    RETURNING * INTO v_ms;
    IF v_ms.id IS NULL THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Milestone not found');
    END IF;

    SELECT * INTO v_goal FROM public.xp_goals WHERE id = p_goal_id;
    IF v_goal.owner_id IS NOT NULL AND v_goal.owner_id <> p_user_id AND (v_profile_actor IS NULL OR v_goal.owner_id <> v_profile_actor) THEN
        PERFORM public.fn_emit_notification(
            p_institute_id,
            v_goal.owner_id,
            'Milestone Rejected: ' || COALESCE(v_ms.title, 'Goal Milestone'),
            'Milestone for goal "' || COALESCE(v_goal.title, 'Goal') || '" was rejected: ' || v_clean_reason,
            'work_approval',
            'Recognition',
            'high',
            p_milestone_id,
            'xp_goal_milestone',
            '/platform/leaderboard?tab=3',
            'all',
            p_user_id,
            NULL
        );
    END IF;

    RETURN jsonb_build_object('success', TRUE, 'data', to_jsonb(v_ms));
END;
$function$;

CREATE OR REPLACE FUNCTION public.fn_resolve_notification_action_url(
    p_reference_type TEXT,
    p_reference_id UUID DEFAULT NULL,
    p_type TEXT DEFAULT NULL,
    p_category TEXT DEFAULT NULL,
    p_portal_scope TEXT DEFAULT 'all',
    p_metadata JSONB DEFAULT '{}'::jsonb
) RETURNS TEXT
LANGUAGE plpgsql
STABLE
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_ref_type TEXT := LOWER(TRIM(COALESCE(p_reference_type, '')));
    v_type TEXT := LOWER(TRIM(COALESCE(p_type, '')));
    v_cat TEXT := LOWER(TRIM(COALESCE(p_category, '')));
    v_scope TEXT := LOWER(TRIM(COALESCE(p_portal_scope, 'all')));
    v_ref TEXT := COALESCE(p_reference_id::text, NULLIF(TRIM(COALESCE(p_metadata->>'entity_id', '')), ''));
    v_tab TEXT := NULLIF(TRIM(COALESCE(p_metadata->>'tab', '')), '');
BEGIN
    IF NULLIF(TRIM(COALESCE(p_metadata->>'action_url', '')), '') IS NOT NULL THEN
        RETURN TRIM(p_metadata->>'action_url');
    END IF;

    IF v_scope = 'platform' THEN
        IF v_ref_type IN ('platform_work_item', 'platform_work_comment', 'work_item', 'work_review') OR v_type IN ('work_assigned', 'work_updated', 'work_comment', 'work_approval', 'work_review') THEN
            RETURN '/platform/work/board' || CASE WHEN v_ref IS NOT NULL THEN '?item_id=' || v_ref ELSE '' END;
        ELSIF v_ref_type IN ('platform_calendar_event', 'platform_calendar_rsvp', 'schedule', 'calendar_event', 'schedule_approval') OR v_type IN ('calendar_schedule', 'calendar_invite', 'calendar_rsvp', 'schedule_approval') THEN
            RETURN '/platform/calendar' || CASE WHEN v_ref IS NOT NULL THEN '?event_id=' || v_ref ELSE '' END;
        ELSIF v_ref_type IN ('platform_message_thread', 'platform_message', 'message') OR v_type IN ('platform_message', 'message', 'direct_message') THEN
            RETURN '/platform/messages' || CASE WHEN v_ref IS NOT NULL THEN '?chat_id=' || v_ref ELSE '' END;
        ELSIF v_ref_type IN ('it_support_ticket', 'ticket', 'support_ticket') OR v_type IN ('ticket', 'support_ticket') THEN
            RETURN '/platform/tickets' || CASE WHEN v_ref IS NOT NULL THEN '?ticket_id=' || v_ref ELSE '' END;
        ELSIF v_ref_type IN ('support_session', 'support_access_approval') THEN
            RETURN '/platform/support-sessions' || CASE WHEN v_ref IS NOT NULL THEN '/' || v_ref ELSE '' END;
        ELSIF v_ref_type IN ('contact_query', 'website_enquiry', 'project_enquiry') THEN
            RETURN '/platform/contact-queries' || CASE WHEN v_ref IS NOT NULL THEN '?query_id=' || v_ref ELSE '' END;
        ELSIF v_ref_type IN ('website_meeting_booking', 'meeting_booking') THEN
            RETURN '/platform/meetings';
        ELSIF v_ref_type IN ('shop_order', 'website_cart_order') OR v_type = 'shop_order' THEN
            RETURN '/platform/website?tab=3';
        ELSIF v_ref_type IN ('partner_application') THEN
            RETURN '/platform/partners/hub?tab=1' || CASE WHEN v_ref IS NOT NULL THEN '&app_id=' || v_ref ELSE '' END;
        ELSIF v_ref_type IN ('partner_kyc') THEN
            RETURN '/platform/partners/hub?tab=2' || CASE WHEN v_ref IS NOT NULL THEN '&kyc_id=' || v_ref ELSE '' END;
        ELSIF v_ref_type IN ('partner_loan', 'partner_loan_application') THEN
            RETURN '/platform/partners/hub?tab=3' || CASE WHEN v_ref IS NOT NULL THEN '&loan_id=' || v_ref ELSE '' END;
        ELSIF v_ref_type IN ('institute', 'partner', 'partner_onboarded', 'partner_status_updated')
           OR v_type IN ('partner_onboarded', 'partner_status_updated', 'partner_activated', 'partner_trial_extended') THEN
            RETURN '/platform/institutes' || CASE WHEN v_ref IS NOT NULL THEN '/' || v_ref ELSE '' END;
        ELSIF v_ref_type IN ('partner_domain', 'institute_domain', 'domain_ssl') OR v_type IN ('domain_verified', 'domain_ssl') THEN
            RETURN '/platform/domains';
        ELSIF v_ref_type IN ('partner_invoice', 'subscription_invoice', 'billing_invoice') OR v_type IN ('partner_invoice', 'billing_overdue', 'invoice_paid') THEN
            RETURN '/platform/subscriptions' || CASE WHEN v_ref IS NOT NULL THEN '?invoice_id=' || v_ref ELSE '' END;
        ELSIF v_ref_type IN ('data_deletion_request', 'dpdp_deletion') OR v_type IN ('data_deletion', 'dpdp_deletion') THEN
            RETURN '/platform/data-management/deletions' || CASE WHEN v_ref IS NOT NULL THEN '?request_id=' || v_ref ELSE '' END;
        ELSIF v_ref_type IN ('backup_record', 'storage_quota') OR v_type IN ('backup_failed') THEN
            RETURN '/platform/backups';
        ELSIF v_ref_type IN ('platform_vault_secret', 'vault_secret') OR v_type = 'vault_secret' THEN
            RETURN '/platform/vault';
        ELSIF v_ref_type IN ('module_request') OR v_type = 'module_request' THEN
            RETURN '/platform/modules?tab=3' || CASE WHEN v_ref IS NOT NULL THEN '&request_id=' || v_ref ELSE '' END;
        ELSIF v_ref_type IN ('voucher', 'budget', 'salary_advance', 'finance_voucher') OR v_type IN ('voucher_approval', 'finance_voucher') THEN
            RETURN '/platform/finance?tab=' || COALESCE(v_tab, '4') || CASE WHEN v_ref IS NOT NULL THEN '&id=' || v_ref ELSE '' END;
        ELSIF v_ref_type IN ('platform_announcement', 'announcement', 'notice', 'notice_approval') OR v_cat = 'announcement' OR v_type = 'notice_approval' THEN
            RETURN '/platform/announcements' || CASE WHEN v_ref IS NOT NULL THEN '?notice_id=' || v_ref ELSE '' END;
        ELSIF v_ref_type IN ('leave_application', 'leave') OR v_type IN ('leave_request', 'leave_decision', 'leave_application') THEN
            RETURN '/platform/hr/attendance?tab=2' || CASE WHEN v_ref IS NOT NULL THEN '&leave_id=' || v_ref ELSE '' END;
        ELSIF v_ref_type IN ('hr_policy', 'hr_document', 'hr_acknowledgement') OR v_cat = 'hr' OR v_type = 'hr_policy' THEN
            RETURN '/platform/hr/policies' || CASE WHEN v_ref IS NOT NULL THEN '?policy_id=' || v_ref ELSE '' END;
        ELSIF v_ref_type IN ('document_approval', 'user_document', 'document') OR v_type = 'document_approval' THEN
            RETURN '/platform/documents' || CASE WHEN v_ref IS NOT NULL THEN '?doc_id=' || v_ref ELSE '' END;
        ELSIF v_ref_type IN ('recruitment', 'candidate', 'job_application', 'interview_scheduled') THEN
            RETURN '/platform/hr/recruitment';
        ELSIF v_ref_type IN ('space_booking', 'booking') OR v_type = 'space_booking' THEN
            RETURN '/platform/offices?tab=2' || CASE WHEN v_ref IS NOT NULL THEN '&booking_id=' || v_ref ELSE '' END;
        ELSIF v_ref_type IN ('maintenance_request', 'maintenance_status', 'maintenance_assigned') THEN
            RETURN '/platform/offices?tab=3';
        ELSIF v_ref_type IN ('xp_transaction', 'xp_goal', 'xp_goal_milestone') OR v_type IN ('xp_awarded', 'xp_transaction', 'xp_goal_milestone') THEN
            RETURN '/platform/leaderboard' || CASE WHEN v_tab IS NOT NULL THEN '?tab=' || v_tab WHEN v_ref_type = 'xp_goal_milestone' THEN '?tab=3' ELSE '?tab=approvals' END;
        ELSIF v_ref_type IN ('infra_alert', 'server_health', 'infra_container', 'container_metric')
           OR v_type IN ('infra_alert', 'server_health')
           OR v_cat IN ('infrastructure', 'infra') THEN
            RETURN '/platform/infra';
        ELSIF v_ref_type IN ('dpdp_incident', 'breach_incident', 'compliance_document', 'compliance_agreement', 'retention_policy', 'subprocessor')
           OR v_type IN ('breach_incident', 'compliance_alert')
           OR v_cat IN ('compliance', 'dpdp') THEN
            RETURN '/platform/compliance/breaches';
        END IF;
        RETURN '/platform/notifications';
    END IF;

    IF v_scope IN ('student', 'parent') THEN
        IF v_ref_type IN ('transport', 'route', 'trip', 'stop', 'vehicle_live_alert') OR v_cat IN ('transport', 'trip_updates', 'delays', 'route_changes', 'emergency') OR v_type IN ('transport', 'trip_updates', 'bus_stoppage') THEN
            RETURN '/student/transport' || CASE WHEN v_ref IS NOT NULL THEN '?trip_id=' || v_ref ELSE '' END;
        ELSIF v_ref_type IN ('student_fee_invoice', 'payment_intent', 'fee') OR v_cat IN ('payments', 'fee') OR v_type IN ('fee_pending', 'fee_overdue', 'payment_received') THEN
            RETURN '/student/fees' || CASE WHEN v_ref IS NOT NULL THEN '?invoice_id=' || v_ref ELSE '' END;
        ELSIF v_ref_type IN ('group_message', 'direct_message', 'message') OR v_type IN ('message', 'direct_message', 'group_message') THEN
            RETURN '/student/messaging' || CASE WHEN v_ref IS NOT NULL THEN '?chat_id=' || v_ref ELSE '' END;
        ELSIF v_ref_type IN ('work_item', 'homework', 'assignment') OR v_type IN ('work_assigned', 'homework') THEN
            RETURN '/student/work' || CASE WHEN v_ref IS NOT NULL THEN '?item_id=' || v_ref ELSE '' END;
        ELSIF v_ref_type IN ('exam', 'exam_result') OR v_type IN ('exam', 'exam_result', 'result_published') THEN
            RETURN CASE WHEN v_ref IS NOT NULL THEN '/student/exams/result/' || v_ref ELSE '/student/results' END;
        ELSIF v_ref_type IN ('leave_application', 'hostel_leave_outing_request') OR v_type IN ('leave_decision', 'hostel_outing') THEN
            RETURN '/student/leave-application' || CASE WHEN v_ref IS NOT NULL THEN '?id=' || v_ref ELSE '' END;
        ELSIF v_ref_type IN ('notice', 'announcement') OR v_cat IN ('announcement', 'notice') THEN
            RETURN '/student/notices' || CASE WHEN v_ref IS NOT NULL THEN '?notice_id=' || v_ref ELSE '' END;
        ELSIF v_ref_type IN ('schedule', 'calendar_event') OR v_type IN ('calendar_schedule', 'calendar_invite') THEN
            RETURN '/student/calendar' || CASE WHEN v_ref IS NOT NULL THEN '?event_id=' || v_ref ELSE '' END;
        END IF;
        RETURN '/student/alerts-notifications';
    END IF;

    IF v_ref_type IN ('group_message', 'direct_message', 'message') OR v_type IN ('message', 'direct_message', 'group_message') THEN
        RETURN '/admin/messaging' || CASE WHEN v_ref IS NOT NULL THEN '?chat_id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('live_chat', 'live_chat_conversation') OR v_type = 'live_chat' THEN
        RETURN '/admin/live-chat' || CASE WHEN v_ref IS NOT NULL THEN '?conv_id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('work_item', 'work_item_comment', 'work_approval', 'work_review', 'homework') OR v_type IN ('work_assigned', 'work_updated', 'work_comment', 'work_approval', 'work_review', 'homework') THEN
        RETURN '/admin/work' || CASE WHEN v_ref IS NOT NULL THEN '?item_id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('schedule', 'calendar_event', 'schedule_participant', 'schedule_approval') OR v_type IN ('calendar_schedule', 'calendar_invite', 'calendar_rsvp', 'schedule_approval') THEN
        RETURN '/admin/calendar' || CASE WHEN v_ref IS NOT NULL THEN '?event_id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('leave_application', 'leave') OR v_type IN ('leave_request', 'leave_decision', 'leave_application') THEN
        RETURN '/admin/attendance?tab=2' || CASE WHEN v_ref IS NOT NULL THEN '&leave_id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('document_approval', 'user_document', 'document') OR v_type = 'document_approval' THEN
        RETURN '/admin/documents' || CASE WHEN v_ref IS NOT NULL THEN '?doc_id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('hr_document', 'hr_policy', 'hr_acknowledgement') OR v_cat = 'hr' OR v_type = 'hr_policy' THEN
        RETURN '/admin/hr/policies' || CASE WHEN v_ref IS NOT NULL THEN '?policy_id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('recruitment', 'candidate', 'interview', 'onboarding') THEN
        RETURN '/admin/hr/recruitment' || CASE WHEN v_ref IS NOT NULL THEN '?id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('space_booking', 'booking') OR v_type = 'space_booking' THEN
        RETURN '/admin/space-booking' || CASE WHEN v_ref IS NOT NULL THEN '?booking_id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('maintenance_request') THEN
        RETURN '/admin/maintenance' || CASE WHEN v_ref IS NOT NULL THEN '?request_id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('notice', 'announcement', 'notice_approval') OR v_cat IN ('announcement', 'notice') OR v_type IN ('announcement', 'notice', 'notice_approval') THEN
        RETURN '/admin/notices' || CASE WHEN v_ref IS NOT NULL THEN '?notice_id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('voucher', 'budget', 'salary_advance', 'finance_voucher') OR v_type IN ('voucher_approval', 'finance_voucher') THEN
        RETURN '/admin/finance?tab=' || COALESCE(v_tab, '4') || CASE WHEN v_ref IS NOT NULL THEN '&id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('student_fee_invoice', 'payment_intent', 'fee') OR v_cat IN ('payments', 'finance') OR v_type IN ('fee_pending', 'fee_overdue', 'payment_received', 'payment_verification') THEN
        RETURN '/admin/fees' || CASE WHEN v_tab IS NOT NULL THEN '?tab=' || v_tab ELSE '' END || CASE WHEN v_ref IS NOT NULL THEN (CASE WHEN v_tab IS NOT NULL THEN '&id=' ELSE '?id=' END) || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('it_support_ticket', 'ticket') OR v_type IN ('ticket', 'support_ticket') THEN
        RETURN '/admin/tickets' || CASE WHEN v_ref IS NOT NULL THEN '?ticket_id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('contact_query', 'website_enquiry') OR v_type IN ('contact_query', 'inquiry') THEN
        RETURN '/admin/parent-requests' || CASE WHEN v_ref IS NOT NULL THEN '?query_id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('support_access_approval', 'support_session') THEN
        RETURN '/platform/support-sessions' || CASE WHEN v_ref IS NOT NULL THEN '/' || v_ref ELSE '' END;
    END IF;

    RETURN '/admin/alerts-notifications';
END;
$$;

-- ----------------------------------------------------------------------------
-- 8. Fix fn_platform_global_search (subscription_plans has no price_per_month)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_platform_global_search(
    p_query TEXT,
    p_limit INTEGER DEFAULT 5,
    p_scoped_institute_ids UUID[] DEFAULT NULL::uuid[],
    p_all_institutes_scope BOOLEAN DEFAULT TRUE
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
AS $function$
DECLARE
    v_q TEXT := '%' || LOWER(COALESCE(BTRIM(p_query), '')) || '%';
    v_lim INT := GREATEST(1, LEAST(COALESCE(p_limit, 5), 15));
    v_items JSONB := '[]'::JSONB;
    v_part JSONB;
BEGIN
    IF COALESCE(BTRIM(p_query), '') = '' THEN
        RETURN jsonb_build_object('items', '[]'::JSONB);
    END IF;

    -- 1. Partners / Institutes -> /platform/institutes/:id
    SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::JSONB) INTO v_part
    FROM (
        SELECT
            'partners' AS category,
            'Partner 360' AS badge,
            'partner' AS entity_type,
            i.id::text AS id,
            i.name AS title,
            COALESCE(i.institute_code, '') ||
                CASE WHEN COALESCE(i.custom_domain, '') <> '' THEN ' • ' || i.custom_domain ELSE '' END ||
                CASE WHEN COALESCE(i.owner_email, '') <> '' THEN ' • ' || i.owner_email ELSE '' END AS subtitle,
            '/platform/institutes/' || i.id::text AS route,
            COALESCE(i.subscription_status, 'active') AS status,
            'platform.institutes.read' AS permission
        FROM public.institutes i
        WHERE i.deleted_at IS NULL
          AND (p_all_institutes_scope OR i.id = ANY(COALESCE(p_scoped_institute_ids, '{}'::UUID[])))
          AND (
              LOWER(COALESCE(i.name, '')) LIKE v_q
              OR LOWER(COALESCE(i.institute_code, '')) LIKE v_q
              OR LOWER(COALESCE(i.custom_domain, '')) LIKE v_q
              OR LOWER(COALESCE(i.owner_email, '')) LIKE v_q
              OR LOWER(COALESCE(i.owner_name, '')) LIKE v_q
          )
        ORDER BY i.created_at DESC NULLS LAST
        LIMIT v_lim
    ) t;
    v_items := v_items || v_part;

    -- 2. Custom Domains -> /platform/domains
    SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::JSONB) INTO v_part
    FROM (
        SELECT
            'domains' AS category,
            'Custom Domain' AS badge,
            'domain' AS entity_type,
            d.id::text AS id,
            d.domain AS title,
            COALESCE(i.name, 'Unassigned') || ' • DNS: ' || COALESCE(d.dns_status, 'pending') || ' • SSL: ' || COALESCE(d.tls_status, 'pending') AS subtitle,
            '/platform/domains?institute_id=' || COALESCE(d.institute_id::text, '') AS route,
            COALESCE(d.dns_status, 'pending') AS status,
            'platform.domains.read' AS permission
        FROM public.institute_domains d
        LEFT JOIN public.institutes i ON i.id = d.institute_id
        WHERE (p_all_institutes_scope OR d.institute_id = ANY(COALESCE(p_scoped_institute_ids, '{}'::UUID[])))
          AND (
              LOWER(COALESCE(d.domain, '')) LIKE v_q
              OR LOWER(COALESCE(i.name, '')) LIKE v_q
          )
        ORDER BY d.created_at DESC NULLS LAST
        LIMIT v_lim
    ) t;
    v_items := v_items || v_part;

    -- 3. Central Organizations -> /platform/identity?tab=0
    SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::JSONB) INTO v_part
    FROM (
        SELECT
            'identity' AS category,
            COALESCE(o.org_type, 'ORG') AS badge,
            'organization' AS entity_type,
            o.id::text AS id,
            o.name AS title,
            COALESCE(o.code, '') || ' • ' || COALESCE(NULLIF(o.primary_domain, ''), o.owner_email, o.app_code, '') AS subtitle,
            '/platform/identity?tab=0' AS route,
            COALESCE(o.status, 'active') AS status,
            'platform.security.read' AS permission
        FROM public.central_organizations o
        WHERE o.deleted_at IS NULL
          AND (p_all_institutes_scope OR o.id = ANY(COALESCE(p_scoped_institute_ids, '{}'::UUID[])) OR o.external_org_id = ANY(COALESCE(p_scoped_institute_ids, '{}'::UUID[])))
          AND (
              LOWER(COALESCE(o.name, '')) LIKE v_q
              OR LOWER(COALESCE(o.code, '')) LIKE v_q
              OR LOWER(COALESCE(o.primary_domain, '')) LIKE v_q
              OR LOWER(COALESCE(o.owner_email, '')) LIKE v_q
          )
        ORDER BY o.created_at DESC NULLS LAST
        LIMIT v_lim
    ) t;
    v_items := v_items || v_part;

    -- 4. Platform Users -> /platform/users
    SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::JSONB) INTO v_part
    FROM (
        SELECT
            'users' AS category,
            CASE WHEN u.is_platform_owner THEN 'Platform Owner' ELSE 'Team User' END AS badge,
            'platform_user' AS entity_type,
            u.id::text AS id,
            COALESCE(NULLIF(u.full_name, ''), u.email) AS title,
            u.email || CASE WHEN COALESCE(u.designation, '') <> '' THEN ' • ' || u.designation ELSE '' END AS subtitle,
            '/platform/users' AS route,
            COALESCE(u.status, 'active') AS status,
            'platform.users.read' AS permission
        FROM public.platform_users u
        WHERE u.deleted_at IS NULL
          AND (
              LOWER(COALESCE(u.full_name, '')) LIKE v_q
              OR LOWER(COALESCE(u.email, '')) LIKE v_q
              OR LOWER(COALESCE(u.department, '')) LIKE v_q
              OR LOWER(COALESCE(u.designation, '')) LIKE v_q
          )
        ORDER BY u.created_at DESC NULLS LAST
        LIMIT v_lim
    ) t;
    v_items := v_items || v_part;

    -- 5. Central Identities (SSO) -> /platform/identity?tab=1
    SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::JSONB) INTO v_part
    FROM (
        SELECT
            'identity' AS category,
            'SSO Identity' AS badge,
            'central_identity' AS entity_type,
            ci.id::text AS id,
            COALESCE(NULLIF(ci.full_name, ''), ci.email) AS title,
            ci.email || CASE WHEN COALESCE(ci.phone, '') <> '' THEN ' • ' || ci.phone ELSE '' END AS subtitle,
            '/platform/identity?tab=1' AS route,
            COALESCE(ci.status, 'active') AS status,
            'platform.security.read' AS permission
        FROM public.central_identities ci
        WHERE ci.deleted_at IS NULL
          AND (
              LOWER(COALESCE(ci.full_name, '')) LIKE v_q
              OR LOWER(COALESCE(ci.email, '')) LIKE v_q
              OR LOWER(COALESCE(ci.phone, '')) LIKE v_q
          )
        ORDER BY ci.last_login_at DESC NULLS LAST, ci.created_at DESC NULLS LAST
        LIMIT v_lim
    ) t;
    v_items := v_items || v_part;

    -- 6. Support Tickets -> /platform/tickets
    SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::JSONB) INTO v_part
    FROM (
        SELECT
            'support' AS category,
            COALESCE(tk.ticket_number, 'TICKET') AS badge,
            'ticket' AS entity_type,
            tk.id::text AS id,
            COALESCE(tk.subject, tk.ticket_number, 'Support Ticket') AS title,
            COALESCE(tk.ticket_number, '') || ' • ' || COALESCE(tk.requested_by_name, tk.requested_by_email, tk.category, '') || ' • ' || COALESCE(tk.priority, 'medium') AS subtitle,
            '/platform/tickets' AS route,
            COALESCE(tk.status, 'open') AS status,
            'platform.tickets.read' AS permission
        FROM public.support_tickets tk
        WHERE (p_all_institutes_scope OR tk.partner_id = ANY(COALESCE(p_scoped_institute_ids, '{}'::UUID[])))
          AND (
              LOWER(COALESCE(tk.ticket_number, '')) LIKE v_q
              OR LOWER(COALESCE(tk.subject, '')) LIKE v_q
              OR LOWER(COALESCE(tk.requested_by_email, '')) LIKE v_q
              OR LOWER(COALESCE(tk.requested_by_name, '')) LIKE v_q
          )
        ORDER BY tk.created_at DESC NULLS LAST
        LIMIT v_lim
    ) t;
    v_items := v_items || v_part;

    -- 7. Support Sessions -> /platform/support-sessions/:id
    SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::JSONB) INTO v_part
    FROM (
        SELECT
            'support' AS category,
            COALESCE(ss.session_code, 'SESSION') AS badge,
            'support_session' AS entity_type,
            ss.id::text AS id,
            COALESCE(ss.session_code, 'Support Session') || ' • ' || COALESCE(i.name, 'Partner') AS title,
            COALESCE(ss.reason, '') AS subtitle,
            '/platform/support-sessions/' || ss.id::text AS route,
            COALESCE(ss.status, 'active') AS status,
            'platform.support.read' AS permission
        FROM public.support_sessions ss
        LEFT JOIN public.institutes i ON i.id = ss.institute_id
        WHERE (p_all_institutes_scope OR ss.institute_id = ANY(COALESCE(p_scoped_institute_ids, '{}'::UUID[])))
          AND (
              LOWER(COALESCE(ss.session_code, '')) LIKE v_q
              OR LOWER(COALESCE(ss.reason, '')) LIKE v_q
              OR LOWER(COALESCE(i.name, '')) LIKE v_q
          )
        ORDER BY ss.created_at DESC NULLS LAST
        LIMIT v_lim
    ) t;
    v_items := v_items || v_part;

    -- 8. Subscription Plans & Invoices -> /platform/subscriptions/plans & /platform/billing
    SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::JSONB) INTO v_part
    FROM (
        SELECT
            'billing' AS category,
            'Plan Tier' AS badge,
            'subscription_plan' AS entity_type,
            sp.id::text AS id,
            sp.name AS title,
            COALESCE(sp.code, '') || ' • ' || UPPER(COALESCE(sp.plan_type, 'erp')) || ' • ₹' || COALESCE(NULLIF(sp.current_price_inr, 0), NULLIF(sp.current_price, 0), sp.price_per_year, 0)::text || '/' || COALESCE(NULLIF(sp.billing_model, ''), 'yr') AS subtitle,
            '/platform/subscriptions/plans' AS route,
            CASE WHEN COALESCE(sp.is_active, TRUE) THEN 'active' ELSE 'suspended' END AS status,
            'platform.subscriptions.read' AS permission
        FROM public.subscription_plans sp
        WHERE LOWER(COALESCE(sp.name, '')) LIKE v_q
           OR LOWER(COALESCE(sp.code, '')) LIKE v_q
           OR LOWER(COALESCE(sp.description, '')) LIKE v_q
        ORDER BY sp.sort_order ASC NULLS LAST
        LIMIT v_lim
    ) t;
    v_items := v_items || v_part;

    SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::JSONB) INTO v_part
    FROM (
        SELECT
            'billing' AS category,
            'Invoice' AS badge,
            'invoice' AS entity_type,
            inv.id::text AS id,
            inv.invoice_number || COALESCE(' • ' || i.name, '') AS title,
            UPPER(COALESCE(inv.billing_cycle, 'monthly')) || ' • ₹' || COALESCE(inv.total_amount::text, '0') AS subtitle,
            '/platform/billing' AS route,
            COALESCE(inv.status, 'issued') AS status,
            'platform.subscriptions.read' AS permission
        FROM public.subscription_invoices inv
        LEFT JOIN public.institutes i ON i.id = inv.institute_id
        WHERE (p_all_institutes_scope OR inv.institute_id = ANY(COALESCE(p_scoped_institute_ids, '{}'::UUID[])))
          AND (
              LOWER(COALESCE(inv.invoice_number, '')) LIKE v_q
              OR LOWER(COALESCE(i.name, '')) LIKE v_q
          )
        ORDER BY inv.created_at DESC NULLS LAST
        LIMIT v_lim
    ) t;
    v_items := v_items || v_part;

    -- 9. Payment Bridge Devices & Intents -> /platform/payment-bridge?tab=0|2
    SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::JSONB) INTO v_part
    FROM (
        SELECT
            'hubs' AS category,
            'Payment Terminal' AS badge,
            'payment_device' AS entity_type,
            d.id::text AS id,
            COALESCE(NULLIF(d.device_name, ''), d.device_id) AS title,
            d.device_id || ' • ' || COALESCE(d.model, 'Android') AS subtitle,
            '/platform/payment-bridge?tab=0' AS route,
            CASE WHEN COALESCE(d.is_online, FALSE) THEN 'online' ELSE 'offline' END AS status,
            'platform.configuration.read' AS permission
        FROM public.payment_bridge_devices d
        WHERE LOWER(COALESCE(d.device_name, '')) LIKE v_q
           OR LOWER(COALESCE(d.device_id, '')) LIKE v_q
           OR LOWER(COALESCE(d.model, '')) LIKE v_q
        ORDER BY d.is_online DESC, d.last_heartbeat_at DESC NULLS LAST
        LIMIT v_lim
    ) t;
    v_items := v_items || v_part;

    SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::JSONB) INTO v_part
    FROM (
        SELECT
            'hubs' AS category,
            'Payment Intent' AS badge,
            'payment_intent' AS entity_type,
            pi.id::text AS id,
            pi.intent_reference AS title,
            COALESCE(pi.payer_name, pi.entity_type, 'Payment') || ' • ' || COALESCE(pi.source_app, '') AS subtitle,
            '/platform/payment-bridge?tab=2' AS route,
            COALESCE(pi.status, 'PENDING') AS status,
            'platform.configuration.read' AS permission
        FROM public.payment_intents pi
        WHERE LOWER(COALESCE(pi.intent_reference, '')) LIKE v_q
           OR LOWER(COALESCE(pi.payer_name, '')) LIKE v_q
           OR LOWER(COALESCE(pi.utr_number, '')) LIKE v_q
        ORDER BY pi.created_at DESC NULLS LAST
        LIMIT v_lim
    ) t;
    v_items := v_items || v_part;

    -- 10. SMS Gateway Devices & SIMs -> /platform/sms-gateway?tab=0|1
    SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::JSONB) INTO v_part
    FROM (
        SELECT
            'hubs' AS category,
            'SMS Relay' AS badge,
            'sms_device' AS entity_type,
            sd.id::text AS id,
            COALESCE(NULLIF(sd.device_name, ''), sd.device_id) AS title,
            sd.device_id || ' • ' || COALESCE(sd.model, 'Android') AS subtitle,
            '/platform/sms-gateway?tab=0' AS route,
            CASE WHEN COALESCE(sd.is_online, FALSE) THEN 'online' ELSE 'offline' END AS status,
            'platform.configuration.read' AS permission
        FROM public.sms_gateway_devices sd
        WHERE LOWER(COALESCE(sd.device_name, '')) LIKE v_q
           OR LOWER(COALESCE(sd.device_id, '')) LIKE v_q
           OR LOWER(COALESCE(sd.model, '')) LIKE v_q
        ORDER BY sd.is_online DESC, sd.last_heartbeat_at DESC NULLS LAST
        LIMIT v_lim
    ) t;
    v_items := v_items || v_part;

    SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::JSONB) INTO v_part
    FROM (
        SELECT
            'hubs' AS category,
            'SIM Card' AS badge,
            'sms_sim' AS entity_type,
            ss.id::text AS id,
            COALESCE(NULLIF(ss.phone_number, ''), ss.display_name, ss.carrier_name, 'SIM') AS title,
            COALESCE(ss.carrier_name, '') || ' • ' || COALESCE(ss.device_id, '') AS subtitle,
            '/platform/sms-gateway?tab=1' AS route,
            CASE WHEN COALESCE(ss.is_active, FALSE) THEN 'active' ELSE 'inactive' END AS status,
            'platform.configuration.read' AS permission
        FROM public.sms_gateway_sims ss
        WHERE LOWER(COALESCE(ss.phone_number, '')) LIKE v_q
           OR LOWER(COALESCE(ss.carrier_name, '')) LIKE v_q
           OR LOWER(COALESCE(ss.display_name, '')) LIKE v_q
        ORDER BY ss.is_active DESC, ss.last_seen_at DESC NULLS LAST
        LIMIT v_lim
    ) t;
    v_items := v_items || v_part;

    -- 11. Work Items -> /platform/work/board
    SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::JSONB) INTO v_part
    FROM (
        SELECT
            'work' AS category,
            COALESCE(wi.item_number, wi.work_type, 'TASK') AS badge,
            'work_item' AS entity_type,
            wi.id::text AS id,
            wi.title AS title,
            COALESCE(wi.item_number, '') || ' • ' || COALESCE(wi.status, 'todo') || ' • ' || COALESCE(wi.priority, 'medium') AS subtitle,
            '/platform/work/board' AS route,
            COALESCE(wi.status, 'todo') AS status,
            NULL AS permission
        FROM public.work_items wi
        WHERE wi.deleted_at IS NULL
          AND (
              LOWER(COALESCE(wi.title, '')) LIKE v_q
              OR LOWER(COALESCE(wi.item_number, '')) LIKE v_q
          )
        ORDER BY wi.updated_at DESC NULLS LAST, wi.created_at DESC NULLS LAST
        LIMIT v_lim
    ) t;
    v_items := v_items || v_part;

    -- 12. Website Inquiries -> /platform/contact-queries
    SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::JSONB) INTO v_part
    FROM (
        SELECT
            'crm' AS category,
            COALESCE(cq.reference_number, 'INQUIRY') AS badge,
            'contact_query' AS entity_type,
            cq.id::text AS id,
            COALESCE(NULLIF(cq.subject, ''), cq.full_name) AS title,
            cq.full_name || ' <' || cq.email || '>' AS subtitle,
            '/platform/contact-queries' AS route,
            COALESCE(cq.status, 'NEW') AS status,
            NULL AS permission
        FROM public.contact_queries cq
        WHERE COALESCE(cq.is_archived, FALSE) = FALSE
          AND (
              LOWER(COALESCE(cq.subject, '')) LIKE v_q
              OR LOWER(COALESCE(cq.full_name, '')) LIKE v_q
              OR LOWER(COALESCE(cq.email, '')) LIKE v_q
              OR LOWER(COALESCE(cq.reference_number, '')) LIKE v_q
          )
        ORDER BY cq.created_at DESC NULLS LAST
        LIMIT v_lim
    ) t;
    v_items := v_items || v_part;

    -- 13. Website CMS (Pages, Products, Store SKUs, Careers) -> /platform/website?tab=1|2|3|8
    SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::JSONB) INTO v_part
    FROM (
        SELECT
            'cms' AS category,
            'CMS Page' AS badge,
            'website_page' AS entity_type,
            wp.id::text AS id,
            COALESCE(NULLIF(wp.nav_label, ''), wp.page_key) AS title,
            COALESCE(wp.slug, '/') || ' • ' || COALESCE(wp.seo_title, '') AS subtitle,
            '/platform/website?tab=1' AS route,
            CASE WHEN COALESCE(wp.is_published, TRUE) THEN 'published' ELSE 'draft' END AS status,
            'platform.configuration.read' AS permission
        FROM public.website_pages wp
        WHERE LOWER(COALESCE(wp.page_key, '')) LIKE v_q
           OR LOWER(COALESCE(wp.nav_label, '')) LIKE v_q
           OR LOWER(COALESCE(wp.slug, '')) LIKE v_q
           OR LOWER(COALESCE(wp.seo_title, '')) LIKE v_q
        ORDER BY wp.sort_order ASC NULLS LAST
        LIMIT v_lim
    ) t;
    v_items := v_items || v_part;

    SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::JSONB) INTO v_part
    FROM (
        SELECT
            'cms' AS category,
            'Product' AS badge,
            'website_product' AS entity_type,
            pr.id::text AS id,
            pr.name AS title,
            COALESCE(pr.category, '') || ' • ' || COALESCE(pr.status, 'Live') AS subtitle,
            '/platform/website?tab=2' AS route,
            COALESCE(pr.status, 'Live') AS status,
            'platform.configuration.read' AS permission
        FROM public.website_products pr
        WHERE LOWER(COALESCE(pr.name, '')) LIKE v_q
           OR LOWER(COALESCE(pr.product_key, '')) LIKE v_q
           OR LOWER(COALESCE(pr.category, '')) LIKE v_q
        ORDER BY pr.sort_order ASC NULLS LAST
        LIMIT v_lim
    ) t;
    v_items := v_items || v_part;

    SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::JSONB) INTO v_part
    FROM (
        SELECT
            'cms' AS category,
            'Store SKU' AS badge,
            'website_shop_item' AS entity_type,
            si.id::text AS id,
            si.title AS title,
            COALESCE(si.sku, '') || ' • ₹' || COALESCE(si.sale_price_inr::text, si.regular_price_inr::text, '0') AS subtitle,
            '/platform/website?tab=3' AS route,
            CASE WHEN COALESCE(si.is_active, TRUE) THEN 'active' ELSE 'inactive' END AS status,
            'platform.configuration.read' AS permission
        FROM public.website_shop_items si
        WHERE LOWER(COALESCE(si.title, '')) LIKE v_q
           OR LOWER(COALESCE(si.sku, '')) LIKE v_q
           OR LOWER(COALESCE(si.edition, '')) LIKE v_q
        ORDER BY si.sort_order ASC NULLS LAST
        LIMIT v_lim
    ) t;
    v_items := v_items || v_part;

    SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::JSONB) INTO v_part
    FROM (
        SELECT
            'cms' AS category,
            'Career Opening' AS badge,
            'career_job' AS entity_type,
            rj.id::text AS id,
            rj.job_title AS title,
            COALESCE(rj.department, '') || ' • ' || COALESCE(rj.location, '') || ' • ' || COALESCE(rj.publishing_status, '') AS subtitle,
            '/platform/website?tab=8' AS route,
            COALESCE(rj.publishing_status, 'published') AS status,
            'platform.configuration.read' AS permission
        FROM public.recruitment_jobs rj
        WHERE COALESCE(rj.is_deleted, FALSE) = FALSE
          AND (
              LOWER(COALESCE(rj.job_title, '')) LIKE v_q
              OR LOWER(COALESCE(rj.job_code, '')) LIKE v_q
              OR LOWER(COALESCE(rj.department, '')) LIKE v_q
          )
        ORDER BY rj.created_at DESC NULLS LAST
        LIMIT v_lim
    ) t;
    v_items := v_items || v_part;

    RETURN jsonb_build_object('items', v_items);
END;
$function$;

GRANT EXECUTE ON FUNCTION public.fn_resolve_notification_action_url(TEXT, UUID, TEXT, TEXT, TEXT, JSONB) TO service_role;
GRANT EXECUTE ON FUNCTION public.fn_resolve_approval_profile_id(UUID, UUID) TO service_role;
GRANT EXECUTE ON FUNCTION public.fn_finance_decide_voucher(UUID, UUID, TEXT, UUID, TEXT) TO service_role;
GRANT EXECUTE ON FUNCTION public.fn_hr_decide_policy(UUID, UUID, TEXT, UUID, TEXT, TEXT, TEXT, BOOLEAN) TO service_role;
GRANT EXECUTE ON FUNCTION public.fn_calendar_decide_schedule(UUID, TEXT, UUID, TEXT, BOOLEAN) TO service_role;
GRANT EXECUTE ON FUNCTION public.fn_decide_document_approval(TEXT, UUID, UUID, TEXT, TEXT, BOOLEAN) TO service_role;
GRANT EXECUTE ON FUNCTION public.fn_approve_reject_notice(UUID, UUID, UUID, TEXT, TEXT) TO service_role;
GRANT EXECUTE ON FUNCTION public.fn_xp_approve_milestone(UUID, UUID, UUID, UUID) TO service_role;
GRANT EXECUTE ON FUNCTION public.fn_xp_reject_milestone(UUID, UUID, UUID, UUID, TEXT) TO service_role;
GRANT EXECUTE ON FUNCTION public.fn_platform_global_search(TEXT, INTEGER, UUID[], BOOLEAN) TO service_role;

COMMIT;
