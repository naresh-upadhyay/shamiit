-- ============================================================================
-- SHAMIIT Master Control Plane Consolidated Baseline Migration
-- ============================================================================
SET statement_timeout = 0;
SET lock_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SET check_function_bodies = false;
SET search_path TO public, auth, extensions, storage;

-- Row Level Security (315), Policies (550), Role Grants

BEGIN;

ALTER TABLE public.academic_classes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.academic_sections ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.academic_subjects ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.achievements ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.agreement_acceptances ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.agreement_versions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ai_attachments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ai_chat_history ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ai_conversations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ai_feedback ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ai_insights ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ai_predictions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ai_provider_configs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ai_recommendations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ai_usage_logs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.api_gateway_configs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.api_request_logs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.app_roles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.attendance ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.attendance_daily_records ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.attendance_staff_records ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.audit_logs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.backup_records ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.blocked_users ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.buildings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.calendar_members ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.calendar_resources ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.calendars ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.call_sessions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.campuses ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.categories ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.class_subject_assignments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.class_teacher_assignments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.communication_channel_configs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.communication_delivery_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.communication_delivery_rules ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.communication_message_attempts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.communication_message_queue ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.communication_queue_batches ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.communication_rate_limit_windows ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.communication_schedules ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.communication_templates ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.contact_assignment_history ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.contact_automation_rules ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.contact_department_mappings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.contact_enquiry_attachments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.contact_enquiry_messages ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.contact_page_configs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.contact_queries ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.contact_rate_limits ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.contact_saved_views ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.contact_sla_policies ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.contact_tracking_otps ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.courses ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.data_access_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.data_breach_incidents ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.data_deletion_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.data_retention_policies ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.devices ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.document_activity_logs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.document_approvals ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.document_favorites ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.document_folders ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.document_recent_activity ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.document_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.document_shares ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.document_versions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.documents ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.drivers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.employee_onboarding ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.events ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.exams ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.fees ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.group_members ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.groups ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.homework ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.hr_document_access ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.hr_document_activity ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.hr_document_categories ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.hr_document_templates ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.hr_document_versions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.hr_documents ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.hr_policies ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.hr_policy_acknowledgements ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.hr_policy_approvals ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.hr_policy_attachments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.hr_policy_audience ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.hr_policy_versions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.hr_training_activity ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.hr_training_attendance ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.hr_training_categories ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.hr_training_certificates ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.hr_training_enrollments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.hr_training_feedback ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.hr_training_learning_path_courses ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.hr_training_learning_paths ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.hr_training_materials ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.hr_training_programs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.hr_training_sessions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.hr_training_skill_gaps ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.infra_alerts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.infra_institute_metrics ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.infra_servers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.infra_services ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.institution_xp_wallets ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.it_support_ticket_attachments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.it_support_ticket_messages ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.it_support_tickets ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.knowledge_base ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.leave_types ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.live_chat_agent_profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.live_chat_assignment_history ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.live_chat_attachments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.live_chat_automation_logs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.live_chat_automation_rules ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.live_chat_configs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.live_chat_conversations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.live_chat_messages ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.live_chat_team_members ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.live_chat_teams ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.live_chat_visitors ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.live_class_recordings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.live_classes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.lookup_keys ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.lookup_usage_registry ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.lookup_values ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.messages ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.module_categories ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.module_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.modules ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.notice_audit_logs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.notice_categories ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.notice_recipients ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.notices ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.notifications ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.onboarding_activities ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.onboarding_documents ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.onboarding_tasks ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.onboarding_templates ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.password_resets ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.payments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.platform_admin_sessions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.platform_ai_conversations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.platform_ai_messages ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.platform_announcements ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.platform_audit_logs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.platform_backup_policies ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.platform_calendar_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.platform_calendars ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.platform_compliance_reminders ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.platform_compliance_ropa ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.platform_compliance_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.platform_compliance_subprocessors ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.platform_login_history ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.platform_lookup_keys ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.platform_lookup_values ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.platform_message_participants ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.platform_message_threads ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.platform_messages ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.platform_notification_deliveries ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.platform_notification_templates ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.platform_notifications ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.platform_permissions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.platform_retention_executions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.platform_role_change_history ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.platform_role_permission_drafts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.platform_role_permissions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.platform_role_versions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.platform_roles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.platform_setting_versions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.platform_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.platform_system_alerts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.platform_ticket_internal_notes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.platform_user_documents ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.platform_user_permission_overrides ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.platform_user_roles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.platform_user_institute_scopes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.platform_users ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.platform_vault_secrets ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.platform_vault_versions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.platform_work_boards ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.platform_work_checklists ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.platform_work_comments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.platform_work_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.platform_work_sprints ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.platform_work_teams ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.question_bank ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.rbac_permission_catalog ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.rbac_role_permissions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.rbac_role_versions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.rbac_user_overrides ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.recipient_xp_wallets ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.recruitment_activities ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.recruitment_applications ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.recruitment_assessments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.recruitment_candidate_documents ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.recruitment_candidates ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.recruitment_interview_feedback ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.recruitment_interview_panel ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.recruitment_interviews ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.recruitment_jobs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.recruitment_notes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.recruitment_offers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.recruitment_stage_history ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.resource_bookings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.results ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.rooms ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.salary ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.schedule_attachments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.schedule_comments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.schedule_event_types ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.schedule_participants ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.schedule_recurrence ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.schedule_reminders ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.schedule_revisions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.schedules ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.institute_admin_invitations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.institute_agreements ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.institute_backup_archives ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.institute_backup_schedules ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.institute_domains ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.institute_feature_overrides ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.institute_integration_connectors ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.institute_mail_subscriptions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.institute_storage_usage ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.institute_subscriptions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.institute_usage_metrics ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.institute_webhook_deliveries ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.institute_webhook_endpoints ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.institutes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.section_subject_teachers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sms_gateway_automation_rules ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sms_gateway_devices ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sms_gateway_messages ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sms_gateway_sims ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sms_gateway_templates ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sprint_action_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sprint_blockers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sprint_member_availability ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sprint_member_capacities ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sprint_members ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sprint_retrospective_comments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sprint_retrospective_entries ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sprint_retrospective_entry_votes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sprint_retrospective_feedback ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sprint_retrospective_history ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sprint_retrospective_participants ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sprint_retrospectives ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sprint_workload_reassignments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.student_achievements ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.student_class_assignments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.student_fee_invoices ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.student_fee_payments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.student_fee_structures ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.subjects ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.subscription_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.subscription_features ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.subscription_invoices ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.subscription_payments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.subscription_plan_features ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.subscription_plans ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.support_access_approvals ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.support_permission_definitions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.support_session_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.support_session_permissions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.support_sessions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.system_configurations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.timetable ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.transport_route_stops ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.transport_routes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.user_active_sessions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.user_documents ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.user_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.vault_secret_metadata ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.vault_secret_versions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.vehicle_categories ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.vehicle_trips ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.vehicles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.visitor_visits ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.work_boards ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.work_homework_submissions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.work_item_activity_logs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.work_item_assignees ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.work_item_attachments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.work_item_checklists ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.work_item_comments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.work_item_dependencies ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.work_item_labels ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.work_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.work_sprint_daily_snapshots ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.work_sprints ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.work_team_activities ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.work_team_members ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.work_teams ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.xp_appeals ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.xp_approval_records ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.xp_competition_participants ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.xp_competition_submissions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.xp_competition_team_members ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.xp_competition_teams ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.xp_competitions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.xp_goal_assignments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.xp_goal_comments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.xp_goal_key_results ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.xp_goal_milestones ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.xp_goal_progress_updates ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.xp_goals ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.xp_leaderboard_snapshots ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.xp_levels ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.xp_module_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.xp_reward_redemptions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.xp_rewards ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.xp_rules ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.xp_transactions ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Public can view enabled provider configs" ON public.ai_provider_configs FOR SELECT USING ((is_enabled = true));

CREATE POLICY "Tenant Isolation Policy" ON public.achievements USING (((institute_id IS NULL) OR (institute_id = public.get_user_institute_id(auth.uid()))));

CREATE POLICY "Tenant Isolation Policy" ON public.ai_chat_history USING (((institute_id IS NULL) OR (institute_id = public.get_user_institute_id(auth.uid()))));

CREATE POLICY "Tenant Isolation Policy" ON public.blocked_users USING (((institute_id IS NULL) OR (institute_id = public.get_user_institute_id(auth.uid()))));

CREATE POLICY "Tenant Isolation Policy" ON public.courses USING (((institute_id IS NULL) OR (institute_id = public.get_user_institute_id(auth.uid()))));

CREATE POLICY "Tenant Isolation Policy" ON public.documents USING (((institute_id IS NULL) OR (institute_id = public.get_user_institute_id(auth.uid()))));

CREATE POLICY "Tenant Isolation Policy" ON public.events USING (((institute_id IS NULL) OR (institute_id = public.get_user_institute_id(auth.uid()))));

CREATE POLICY "Tenant Isolation Policy" ON public.exams USING (((institute_id IS NULL) OR (institute_id = public.get_user_institute_id(auth.uid()))));

CREATE POLICY "Tenant Isolation Policy" ON public.group_members USING (((institute_id IS NULL) OR (institute_id = public.get_user_institute_id(auth.uid()))));

CREATE POLICY "Tenant Isolation Policy" ON public.homework USING (((institute_id IS NULL) OR (institute_id = public.get_user_institute_id(auth.uid()))));

CREATE POLICY "Tenant Isolation Policy" ON public.live_class_recordings USING (((institute_id IS NULL) OR (institute_id = public.get_user_institute_id(auth.uid()))));

CREATE POLICY "Tenant Isolation Policy" ON public.live_classes USING (((institute_id IS NULL) OR (institute_id = public.get_user_institute_id(auth.uid()))));

CREATE POLICY "Tenant Isolation Policy" ON public.notices USING (((institute_id IS NULL) OR (institute_id = public.get_user_institute_id(auth.uid()))));

CREATE POLICY "Tenant Isolation Policy" ON public.subjects USING (((institute_id IS NULL) OR (institute_id = public.get_user_institute_id(auth.uid()))));

CREATE POLICY "Tenant Isolation Policy" ON public.timetable USING (((institute_id IS NULL) OR (institute_id = public.get_user_institute_id(auth.uid()))));

CREATE POLICY "Users View Own Audit Logs" ON public.audit_logs FOR SELECT USING (((user_id = auth.uid()) OR (public.get_user_institute_id(auth.uid()) = institute_id)));

CREATE POLICY auth_read_agreement_versions ON public.agreement_versions FOR SELECT TO authenticated USING (true);

CREATE POLICY auth_read_rbac_catalog ON public.rbac_permission_catalog FOR SELECT TO authenticated USING (true);

CREATE POLICY auth_read_institute_agreements ON public.institute_agreements FOR SELECT TO authenticated USING ((status = 'active'::text));

CREATE POLICY onboarding_tenant_isolation_docs ON public.onboarding_documents USING ((institute_id = (current_setting('app.current_institute_id'::text, true))::uuid));

CREATE POLICY onboarding_tenant_isolation_emp ON public.employee_onboarding USING ((institute_id = (current_setting('app.current_institute_id'::text, true))::uuid));

CREATE POLICY onboarding_tenant_isolation_tasks ON public.onboarding_tasks USING ((institute_id = (current_setting('app.current_institute_id'::text, true))::uuid));

CREATE POLICY own_ai_attachments ON public.ai_attachments TO authenticated USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));

CREATE POLICY own_ai_chats ON public.ai_chat_history FOR SELECT USING ((auth.uid() = user_id));

CREATE POLICY own_ai_conversations ON public.ai_conversations TO authenticated USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));

CREATE POLICY own_ai_feedback ON public.ai_feedback TO authenticated USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));

CREATE POLICY own_ai_usage_logs ON public.ai_usage_logs TO authenticated USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));

CREATE POLICY own_attendance ON public.attendance FOR SELECT USING ((auth.uid() = student_id));

CREATE POLICY own_fees ON public.fees FOR SELECT USING ((auth.uid() = student_id));

CREATE POLICY own_notifications ON public.notifications FOR SELECT USING ((auth.uid() = user_id));

CREATE POLICY own_profile_update ON public.profiles FOR UPDATE USING ((auth.uid() = id));

CREATE POLICY own_profile_view ON public.profiles FOR SELECT USING ((auth.uid() = id));

CREATE POLICY own_read_calendar_members ON public.calendar_members FOR SELECT TO authenticated USING ((user_id = auth.uid()));

CREATE POLICY own_read_payments ON public.payments FOR SELECT TO authenticated USING ((student_id = auth.uid()));

CREATE POLICY own_read_schedule_comments ON public.schedule_comments FOR SELECT TO authenticated USING ((user_id = auth.uid()));

CREATE POLICY own_read_schedule_participants ON public.schedule_participants FOR SELECT TO authenticated USING ((user_id = auth.uid()));

CREATE POLICY own_read_schedule_reminders ON public.schedule_reminders FOR SELECT TO authenticated USING ((user_id = auth.uid()));

CREATE POLICY own_read_sprint_retrospective_entry_votes ON public.sprint_retrospective_entry_votes FOR SELECT TO authenticated USING ((user_id = auth.uid()));

CREATE POLICY own_read_sprint_retrospective_feedback ON public.sprint_retrospective_feedback FOR SELECT TO authenticated USING ((user_id = auth.uid()));

CREATE POLICY own_read_sprint_retrospective_participants ON public.sprint_retrospective_participants FOR SELECT TO authenticated USING ((user_id = auth.uid()));

CREATE POLICY own_read_user_documents ON public.user_documents FOR SELECT TO authenticated USING (((owner_id = auth.uid()) OR (shared_with_id = auth.uid())));

CREATE POLICY own_read_work_homework_submissions ON public.work_homework_submissions FOR SELECT TO authenticated USING ((student_id = auth.uid()));

CREATE POLICY own_read_work_item_assignees ON public.work_item_assignees FOR SELECT TO authenticated USING ((user_id = auth.uid()));

CREATE POLICY own_read_work_item_comments ON public.work_item_comments FOR SELECT TO authenticated USING ((user_id = auth.uid()));

CREATE POLICY own_results ON public.results FOR SELECT USING ((auth.uid() = student_id));

CREATE POLICY own_rw_user_settings ON public.user_settings TO authenticated USING ((user_id = auth.uid())) WITH CHECK ((user_id = auth.uid()));

CREATE POLICY own_salary ON public.salary FOR SELECT USING ((auth.uid() = teacher_id));

CREATE POLICY own_xp_transactions ON public.xp_transactions FOR SELECT USING ((auth.uid() = student_id));

CREATE POLICY participant_read_call_sessions ON public.call_sessions FOR SELECT TO authenticated USING (((caller_id = auth.uid()) OR (callee_id = auth.uid()) OR (created_by = auth.uid())));

CREATE POLICY public_read_subscription_plans ON public.subscription_plans FOR SELECT TO authenticated, anon USING (true);

CREATE POLICY institute_isolation_ai_chat ON public.ai_chat_history USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY institute_isolation_attendance ON public.attendance USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY institute_isolation_fees ON public.fees USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY institute_isolation_homework ON public.homework USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY institute_isolation_messages ON public.messages USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY institute_isolation_notifications ON public.notifications USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY institute_isolation_profiles ON public.profiles USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY institute_isolation_results ON public.results USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY institute_isolation_xp_transactions ON public.xp_transactions USING ((institute_id = ( SELECT profiles.institute_id
   FROM public.profiles
  WHERE (profiles.id = auth.uid()))));

CREATE POLICY send_messages ON public.messages FOR INSERT WITH CHECK ((auth.uid() = sender_id));

CREATE POLICY service_role_all_achievements ON public.achievements TO service_role USING (true) WITH CHECK (true);

CREATE POLICY service_role_all_app_roles ON public.app_roles TO service_role USING (true) WITH CHECK (true);

CREATE POLICY service_role_all_calendars ON public.calendars TO service_role USING (true) WITH CHECK (true);

CREATE POLICY service_role_all_courses ON public.courses TO service_role USING (true) WITH CHECK (true);

CREATE POLICY service_role_all_drivers ON public.drivers TO service_role USING (true) WITH CHECK (true);

CREATE POLICY service_role_all_events ON public.events TO service_role USING (true) WITH CHECK (true);

CREATE POLICY service_role_all_exams ON public.exams TO service_role USING (true) WITH CHECK (true);

CREATE POLICY service_role_all_homework ON public.homework TO service_role USING (true) WITH CHECK (true);

CREATE POLICY service_role_all_infra_alerts ON public.infra_alerts TO service_role USING (true) WITH CHECK (true);

CREATE POLICY service_role_all_infra_institute_metrics ON public.infra_institute_metrics TO service_role USING (true) WITH CHECK (true);

CREATE POLICY service_role_all_infra_servers ON public.infra_servers TO service_role USING (true) WITH CHECK (true);

CREATE POLICY service_role_all_infra_services ON public.infra_services TO service_role USING (true) WITH CHECK (true);

CREATE POLICY service_role_all_live_chat_conversations ON public.live_chat_conversations TO service_role USING (true) WITH CHECK (true);

CREATE POLICY service_role_all_live_chat_messages ON public.live_chat_messages TO service_role USING (true) WITH CHECK (true);

CREATE POLICY service_role_all_live_classes ON public.live_classes TO service_role USING (true) WITH CHECK (true);

CREATE POLICY service_role_all_notices ON public.notices TO service_role USING (true) WITH CHECK (true);

CREATE POLICY service_role_all_platform_calendars ON public.platform_calendars TO service_role USING (true) WITH CHECK (true);

CREATE POLICY service_role_all_platform_user_documents ON public.platform_user_documents TO service_role USING (true) WITH CHECK (true);

CREATE POLICY service_role_all_platform_work_boards ON public.platform_work_boards TO service_role USING (true) WITH CHECK (true);

CREATE POLICY service_role_all_platform_work_checklists ON public.platform_work_checklists TO service_role USING (true) WITH CHECK (true);

CREATE POLICY service_role_all_platform_work_sprints ON public.platform_work_sprints TO service_role USING (true) WITH CHECK (true);

CREATE POLICY service_role_all_platform_work_teams ON public.platform_work_teams TO service_role USING (true) WITH CHECK (true);

CREATE POLICY service_role_all_recruitment_applications ON public.recruitment_applications TO service_role USING (true) WITH CHECK (true);

CREATE POLICY service_role_all_recruitment_candidates ON public.recruitment_candidates TO service_role USING (true) WITH CHECK (true);

CREATE POLICY service_role_all_recruitment_interviews ON public.recruitment_interviews TO service_role USING (true) WITH CHECK (true);

CREATE POLICY service_role_all_recruitment_jobs ON public.recruitment_jobs TO service_role USING (true) WITH CHECK (true);

CREATE POLICY service_role_all_recruitment_offers ON public.recruitment_offers TO service_role USING (true) WITH CHECK (true);

CREATE POLICY service_role_all_schedules ON public.schedules TO service_role USING (true) WITH CHECK (true);

CREATE POLICY service_role_all_institute_mail_subscriptions ON public.institute_mail_subscriptions TO service_role USING (true) WITH CHECK (true);

CREATE POLICY service_role_all_subjects ON public.subjects TO service_role USING (true) WITH CHECK (true);

CREATE POLICY service_role_all_timetable ON public.timetable TO service_role USING (true) WITH CHECK (true);

CREATE POLICY service_role_all_vehicle_trips ON public.vehicle_trips TO service_role USING (true) WITH CHECK (true);

CREATE POLICY service_role_only_api_gateway_configs ON public.api_gateway_configs TO service_role USING (true) WITH CHECK (true);

CREATE POLICY service_role_only_api_request_logs ON public.api_request_logs TO service_role USING (true) WITH CHECK (true);

CREATE POLICY service_role_only_password_resets ON public.password_resets TO service_role USING (true) WITH CHECK (true);

CREATE POLICY service_role_only_user_active_sessions ON public.user_active_sessions TO service_role USING (true) WITH CHECK (true);

CREATE POLICY service_role_only_vault_secret_metadata ON public.vault_secret_metadata TO service_role USING (true) WITH CHECK (true);

CREATE POLICY service_role_only_vault_secret_versions ON public.vault_secret_versions TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_academic_classes ON public.academic_classes TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_academic_sections ON public.academic_sections TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_academic_subjects ON public.academic_subjects TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_agreement_acceptances ON public.agreement_acceptances TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_agreement_versions ON public.agreement_versions TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_ai_attachments ON public.ai_attachments TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_ai_conversations ON public.ai_conversations TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_ai_feedback ON public.ai_feedback TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_ai_insights ON public.ai_insights TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_ai_predictions ON public.ai_predictions TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_ai_recommendations ON public.ai_recommendations TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_ai_usage_logs ON public.ai_usage_logs TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_attendance_daily_records ON public.attendance_daily_records TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_attendance_staff_records ON public.attendance_staff_records TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_audit_logs ON public.audit_logs TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_buildings ON public.buildings TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_calendar_members ON public.calendar_members TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_calendar_resources ON public.calendar_resources TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_call_sessions ON public.call_sessions TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_campuses ON public.campuses TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_categories ON public.categories TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_class_subject_assignments ON public.class_subject_assignments TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_class_teacher_assignments ON public.class_teacher_assignments TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_communication_channel_configs ON public.communication_channel_configs TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_communication_delivery_events ON public.communication_delivery_events TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_communication_delivery_rules ON public.communication_delivery_rules TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_communication_message_attempts ON public.communication_message_attempts TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_communication_message_queue ON public.communication_message_queue TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_communication_queue_batches ON public.communication_queue_batches TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_communication_rate_limit_windows ON public.communication_rate_limit_windows TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_communication_schedules ON public.communication_schedules TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_communication_templates ON public.communication_templates TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_contact_assignment_history ON public.contact_assignment_history TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_contact_automation_rules ON public.contact_automation_rules TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_contact_department_mappings ON public.contact_department_mappings TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_contact_enquiry_attachments ON public.contact_enquiry_attachments TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_contact_enquiry_messages ON public.contact_enquiry_messages TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_contact_page_configs ON public.contact_page_configs TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_contact_queries ON public.contact_queries TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_contact_rate_limits ON public.contact_rate_limits TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_contact_saved_views ON public.contact_saved_views TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_contact_sla_policies ON public.contact_sla_policies TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_contact_tracking_otps ON public.contact_tracking_otps TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_data_access_requests ON public.data_access_requests TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_data_deletion_requests ON public.data_deletion_requests TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_devices ON public.devices TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_document_activity_logs ON public.document_activity_logs TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_document_approvals ON public.document_approvals TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_document_favorites ON public.document_favorites TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_document_folders ON public.document_folders TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_document_recent_activity ON public.document_recent_activity TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_document_requests ON public.document_requests TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_document_shares ON public.document_shares TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_document_versions ON public.document_versions TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_employee_onboarding ON public.employee_onboarding TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_groups ON public.groups TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_hr_document_access ON public.hr_document_access TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_hr_document_activity ON public.hr_document_activity TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_hr_document_categories ON public.hr_document_categories TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_hr_document_templates ON public.hr_document_templates TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_hr_document_versions ON public.hr_document_versions TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_hr_documents ON public.hr_documents TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_hr_policies ON public.hr_policies TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_hr_policy_acknowledgements ON public.hr_policy_acknowledgements TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_hr_policy_approvals ON public.hr_policy_approvals TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_hr_policy_attachments ON public.hr_policy_attachments TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_hr_policy_audience ON public.hr_policy_audience TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_hr_policy_versions ON public.hr_policy_versions TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_hr_training_activity ON public.hr_training_activity TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_hr_training_attendance ON public.hr_training_attendance TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_hr_training_categories ON public.hr_training_categories TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_hr_training_certificates ON public.hr_training_certificates TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_hr_training_enrollments ON public.hr_training_enrollments TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_hr_training_feedback ON public.hr_training_feedback TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_hr_training_learning_path_courses ON public.hr_training_learning_path_courses TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_hr_training_learning_paths ON public.hr_training_learning_paths TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_hr_training_materials ON public.hr_training_materials TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_hr_training_programs ON public.hr_training_programs TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_hr_training_sessions ON public.hr_training_sessions TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_hr_training_skill_gaps ON public.hr_training_skill_gaps TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_institution_xp_wallets ON public.institution_xp_wallets TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_it_support_ticket_attachments ON public.it_support_ticket_attachments TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_it_support_ticket_messages ON public.it_support_ticket_messages TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_it_support_tickets ON public.it_support_tickets TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_knowledge_base ON public.knowledge_base TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_leave_types ON public.leave_types TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_live_chat_agent_profiles ON public.live_chat_agent_profiles TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_live_chat_assignment_history ON public.live_chat_assignment_history TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_live_chat_attachments ON public.live_chat_attachments TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_live_chat_automation_logs ON public.live_chat_automation_logs TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_live_chat_automation_rules ON public.live_chat_automation_rules TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_live_chat_configs ON public.live_chat_configs TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_live_chat_team_members ON public.live_chat_team_members TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_live_chat_teams ON public.live_chat_teams TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_live_chat_visitors ON public.live_chat_visitors TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_live_class_recordings ON public.live_class_recordings TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_lookup_keys ON public.lookup_keys TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_lookup_usage_registry ON public.lookup_usage_registry TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_lookup_values ON public.lookup_values TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_module_categories ON public.module_categories TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_module_requests ON public.module_requests TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_modules ON public.modules TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_notice_audit_logs ON public.notice_audit_logs TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_notice_categories ON public.notice_categories TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_notice_recipients ON public.notice_recipients TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_onboarding_activities ON public.onboarding_activities TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_onboarding_templates ON public.onboarding_templates TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_payments ON public.payments TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_platform_compliance_reminders ON public.platform_compliance_reminders TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_platform_compliance_ropa ON public.platform_compliance_ropa TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_platform_compliance_settings ON public.platform_compliance_settings TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_platform_compliance_subprocessors ON public.platform_compliance_subprocessors TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_platform_retention_executions ON public.platform_retention_executions TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_platform_role_permission_drafts ON public.platform_role_permission_drafts TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_platform_role_versions ON public.platform_role_versions TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_platform_user_permission_overrides ON public.platform_user_permission_overrides TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_question_bank ON public.question_bank TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_recipient_xp_wallets ON public.recipient_xp_wallets TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_recruitment_activities ON public.recruitment_activities TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_recruitment_assessments ON public.recruitment_assessments TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_recruitment_candidate_documents ON public.recruitment_candidate_documents TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_recruitment_interview_feedback ON public.recruitment_interview_feedback TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_recruitment_interview_panel ON public.recruitment_interview_panel TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_recruitment_notes ON public.recruitment_notes TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_recruitment_stage_history ON public.recruitment_stage_history TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_resource_bookings ON public.resource_bookings TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_rooms ON public.rooms TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_schedule_attachments ON public.schedule_attachments TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_schedule_comments ON public.schedule_comments TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_schedule_event_types ON public.schedule_event_types TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_schedule_participants ON public.schedule_participants TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_schedule_recurrence ON public.schedule_recurrence TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_schedule_reminders ON public.schedule_reminders TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_schedule_revisions ON public.schedule_revisions TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_institute_agreements ON public.institute_agreements TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_institute_backup_archives ON public.institute_backup_archives TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_institute_backup_schedules ON public.institute_backup_schedules TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_institute_domains ON public.institute_domains TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_institute_integration_connectors ON public.institute_integration_connectors TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_institute_storage_usage ON public.institute_storage_usage TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_institute_subscriptions ON public.institute_subscriptions TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_institute_usage_metrics ON public.institute_usage_metrics TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_institute_webhook_deliveries ON public.institute_webhook_deliveries TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_institute_webhook_endpoints ON public.institute_webhook_endpoints TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_institutes ON public.institutes TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_section_subject_teachers ON public.section_subject_teachers TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_sms_gateway_automation_rules ON public.sms_gateway_automation_rules TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_sms_gateway_devices ON public.sms_gateway_devices TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_sms_gateway_messages ON public.sms_gateway_messages TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_sms_gateway_sims ON public.sms_gateway_sims TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_sms_gateway_templates ON public.sms_gateway_templates TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_sprint_action_items ON public.sprint_action_items TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_sprint_blockers ON public.sprint_blockers TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_sprint_member_availability ON public.sprint_member_availability TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_sprint_member_capacities ON public.sprint_member_capacities TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_sprint_members ON public.sprint_members TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_sprint_retrospective_comments ON public.sprint_retrospective_comments TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_sprint_retrospective_entries ON public.sprint_retrospective_entries TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_sprint_retrospective_entry_votes ON public.sprint_retrospective_entry_votes TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_sprint_retrospective_feedback ON public.sprint_retrospective_feedback TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_sprint_retrospective_history ON public.sprint_retrospective_history TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_sprint_retrospective_participants ON public.sprint_retrospective_participants TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_sprint_retrospectives ON public.sprint_retrospectives TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_sprint_workload_reassignments ON public.sprint_workload_reassignments TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_student_class_assignments ON public.student_class_assignments TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_student_fee_invoices ON public.student_fee_invoices TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_student_fee_payments ON public.student_fee_payments TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_student_fee_structures ON public.student_fee_structures TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_subscription_invoices ON public.subscription_invoices TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_subscription_payments ON public.subscription_payments TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_subscription_plans ON public.subscription_plans TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_system_configurations ON public.system_configurations TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_transport_route_stops ON public.transport_route_stops TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_transport_routes ON public.transport_routes TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_user_documents ON public.user_documents TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_user_settings ON public.user_settings TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_vehicle_categories ON public.vehicle_categories TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_vehicles ON public.vehicles TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_visitor_visits ON public.visitor_visits TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_work_boards ON public.work_boards TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_work_homework_submissions ON public.work_homework_submissions TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_work_item_activity_logs ON public.work_item_activity_logs TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_work_item_assignees ON public.work_item_assignees TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_work_item_attachments ON public.work_item_attachments TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_work_item_checklists ON public.work_item_checklists TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_work_item_comments ON public.work_item_comments TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_work_item_dependencies ON public.work_item_dependencies TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_work_item_labels ON public.work_item_labels TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_work_items ON public.work_items TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_work_sprint_daily_snapshots ON public.work_sprint_daily_snapshots TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_work_sprints ON public.work_sprints TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_work_team_activities ON public.work_team_activities TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_work_team_members ON public.work_team_members TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_work_teams ON public.work_teams TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_xp_appeals ON public.xp_appeals TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_xp_approval_records ON public.xp_approval_records TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_xp_competition_participants ON public.xp_competition_participants TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_xp_competition_submissions ON public.xp_competition_submissions TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_xp_competition_team_members ON public.xp_competition_team_members TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_xp_competition_teams ON public.xp_competition_teams TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_xp_competitions ON public.xp_competitions TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_xp_goal_assignments ON public.xp_goal_assignments TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_xp_goal_comments ON public.xp_goal_comments TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_xp_goal_key_results ON public.xp_goal_key_results TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_xp_goal_milestones ON public.xp_goal_milestones TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_xp_goal_progress_updates ON public.xp_goal_progress_updates TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_xp_goals ON public.xp_goals TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_xp_leaderboard_snapshots ON public.xp_leaderboard_snapshots TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_xp_levels ON public.xp_levels TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_xp_module_settings ON public.xp_module_settings TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_xp_reward_redemptions ON public.xp_reward_redemptions TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_xp_rewards ON public.xp_rewards TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_full_xp_rules ON public.xp_rules TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_only_api_gateway_configs ON public.api_gateway_configs TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_only_api_request_logs ON public.api_request_logs TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_only_backup_records ON public.backup_records TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_only_data_breach_incidents ON public.data_breach_incidents TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_only_data_retention_policies ON public.data_retention_policies TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_only_platform_admin_sessions ON public.platform_admin_sessions TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_only_platform_ai_conversations ON public.platform_ai_conversations USING ((auth.role() = 'service_role'::text)) WITH CHECK ((auth.role() = 'service_role'::text));

CREATE POLICY sr_only_platform_ai_messages ON public.platform_ai_messages USING ((auth.role() = 'service_role'::text)) WITH CHECK ((auth.role() = 'service_role'::text));

CREATE POLICY sr_only_platform_announcements ON public.platform_announcements USING ((auth.role() = 'service_role'::text)) WITH CHECK ((auth.role() = 'service_role'::text));

CREATE POLICY sr_only_platform_audit_logs ON public.platform_audit_logs TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_only_platform_backup_policies ON public.platform_backup_policies TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_only_platform_calendar_events ON public.platform_calendar_events USING ((auth.role() = 'service_role'::text)) WITH CHECK ((auth.role() = 'service_role'::text));

CREATE POLICY sr_only_platform_login_history ON public.platform_login_history TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_only_platform_lookup_keys ON public.platform_lookup_keys TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_only_platform_lookup_values ON public.platform_lookup_values TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_only_platform_message_participants ON public.platform_message_participants USING ((auth.role() = 'service_role'::text)) WITH CHECK ((auth.role() = 'service_role'::text));

CREATE POLICY sr_only_platform_message_threads ON public.platform_message_threads USING ((auth.role() = 'service_role'::text)) WITH CHECK ((auth.role() = 'service_role'::text));

CREATE POLICY sr_only_platform_messages ON public.platform_messages USING ((auth.role() = 'service_role'::text)) WITH CHECK ((auth.role() = 'service_role'::text));

CREATE POLICY sr_only_platform_notification_deliveries ON public.platform_notification_deliveries TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_only_platform_notification_templates ON public.platform_notification_templates TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_only_platform_notifications ON public.platform_notifications TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_only_platform_permissions ON public.platform_permissions TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_only_platform_role_change_history ON public.platform_role_change_history TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_only_platform_role_permissions ON public.platform_role_permissions TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_only_platform_roles ON public.platform_roles TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_only_platform_setting_versions ON public.platform_setting_versions TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_only_platform_settings ON public.platform_settings TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_only_platform_system_alerts ON public.platform_system_alerts TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_only_platform_ticket_internal_notes ON public.platform_ticket_internal_notes TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_only_platform_user_roles ON public.platform_user_roles TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_only_platform_user_institute_scopes ON public.platform_user_institute_scopes TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_only_platform_users ON public.platform_users TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_only_platform_vault_secrets ON public.platform_vault_secrets USING ((auth.role() = 'service_role'::text)) WITH CHECK ((auth.role() = 'service_role'::text));

CREATE POLICY sr_only_platform_vault_versions ON public.platform_vault_versions USING ((auth.role() = 'service_role'::text)) WITH CHECK ((auth.role() = 'service_role'::text));

CREATE POLICY sr_only_platform_work_comments ON public.platform_work_comments USING ((auth.role() = 'service_role'::text)) WITH CHECK ((auth.role() = 'service_role'::text));

CREATE POLICY sr_only_platform_work_items ON public.platform_work_items USING ((auth.role() = 'service_role'::text)) WITH CHECK ((auth.role() = 'service_role'::text));

CREATE POLICY sr_only_institute_admin_invitations ON public.institute_admin_invitations TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_only_institute_feature_overrides ON public.institute_feature_overrides TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_only_subscription_events ON public.subscription_events TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_only_subscription_features ON public.subscription_features TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_only_subscription_plan_features ON public.subscription_plan_features TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_only_support_access_approvals ON public.support_access_approvals USING ((auth.role() = 'service_role'::text)) WITH CHECK ((auth.role() = 'service_role'::text));

CREATE POLICY sr_only_support_permission_definitions ON public.support_permission_definitions USING ((auth.role() = 'service_role'::text)) WITH CHECK ((auth.role() = 'service_role'::text));

CREATE POLICY sr_only_support_session_events ON public.support_session_events TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_only_support_session_permissions ON public.support_session_permissions TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_only_support_sessions ON public.support_sessions TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_rbac_catalog ON public.rbac_permission_catalog TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_rbac_role_perms ON public.rbac_role_permissions TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_rbac_role_versions ON public.rbac_role_versions TO service_role USING (true) WITH CHECK (true);

CREATE POLICY sr_rbac_user_overrides ON public.rbac_user_overrides TO service_role USING (true) WITH CHECK (true);

CREATE POLICY staff_iso_question_bank ON public.question_bank TO authenticated USING (((institute_id = COALESCE(public.fn_current_institute_id(), public.get_user_institute_id(auth.uid()))) AND (EXISTS ( SELECT 1
   FROM public.profiles p
  WHERE ((p.id = auth.uid()) AND (lower(COALESCE(p.role, ''::text)) <> ALL (ARRAY['student'::text, 'parent'::text]))))))) WITH CHECK (((institute_id = COALESCE(public.fn_current_institute_id(), public.get_user_institute_id(auth.uid()))) AND (EXISTS ( SELECT 1
   FROM public.profiles p
  WHERE ((p.id = auth.uid()) AND (lower(COALESCE(p.role, ''::text)) <> ALL (ARRAY['student'::text, 'parent'::text])))))));

CREATE POLICY tenant_iso_app_roles ON public.app_roles FOR SELECT TO authenticated USING (((institute_id IS NULL) OR (institute_id = ( SELECT p.institute_id
   FROM public.profiles p
  WHERE (p.id = auth.uid())
 LIMIT 1))));

CREATE POLICY tenant_iso_employee_onboarding ON public.employee_onboarding TO authenticated USING ((institute_id = COALESCE(public.fn_current_institute_id(), public.get_user_institute_id(auth.uid())))) WITH CHECK ((institute_id = COALESCE(public.fn_current_institute_id(), public.get_user_institute_id(auth.uid()))));

CREATE POLICY tenant_iso_infra_alerts ON public.infra_alerts TO authenticated USING ((institute_id = ( SELECT p.institute_id
   FROM public.profiles p
  WHERE (p.id = auth.uid())
 LIMIT 1))) WITH CHECK ((institute_id = ( SELECT p.institute_id
   FROM public.profiles p
  WHERE (p.id = auth.uid())
 LIMIT 1)));

CREATE POLICY tenant_iso_infra_institute_metrics ON public.infra_institute_metrics TO authenticated USING ((institute_id = ( SELECT p.institute_id
   FROM public.profiles p
  WHERE (p.id = auth.uid())
 LIMIT 1))) WITH CHECK ((institute_id = ( SELECT p.institute_id
   FROM public.profiles p
  WHERE (p.id = auth.uid())
 LIMIT 1)));

CREATE POLICY tenant_iso_it_support_ticket_attachments ON public.it_support_ticket_attachments TO authenticated USING ((EXISTS ( SELECT 1
   FROM public.it_support_tickets t
  WHERE ((t.id = it_support_ticket_attachments.ticket_id) AND (t.institute_id = COALESCE(public.fn_current_institute_id(), public.get_user_institute_id(auth.uid()))))))) WITH CHECK ((EXISTS ( SELECT 1
   FROM public.it_support_tickets t
  WHERE ((t.id = it_support_ticket_attachments.ticket_id) AND (t.institute_id = COALESCE(public.fn_current_institute_id(), public.get_user_institute_id(auth.uid())))))));

CREATE POLICY tenant_iso_it_support_ticket_messages ON public.it_support_ticket_messages TO authenticated USING ((EXISTS ( SELECT 1
   FROM public.it_support_tickets t
  WHERE ((t.id = it_support_ticket_messages.ticket_id) AND (t.institute_id = ( SELECT p.institute_id
           FROM public.profiles p
          WHERE (p.id = auth.uid())
         LIMIT 1))))));

CREATE POLICY tenant_iso_it_support_tickets ON public.it_support_tickets TO authenticated USING ((institute_id = COALESCE(public.fn_current_institute_id(), public.get_user_institute_id(auth.uid())))) WITH CHECK ((institute_id = COALESCE(public.fn_current_institute_id(), public.get_user_institute_id(auth.uid()))));

CREATE POLICY tenant_iso_live_class_recordings ON public.live_class_recordings TO authenticated USING ((institute_id = COALESCE(public.fn_current_institute_id(), public.get_user_institute_id(auth.uid())))) WITH CHECK ((institute_id = COALESCE(public.fn_current_institute_id(), public.get_user_institute_id(auth.uid()))));

CREATE POLICY tenant_iso_lookup_keys ON public.lookup_keys TO authenticated USING ((institute_id = ( SELECT p.institute_id
   FROM public.profiles p
  WHERE (p.id = auth.uid())
 LIMIT 1))) WITH CHECK ((institute_id = ( SELECT p.institute_id
   FROM public.profiles p
  WHERE (p.id = auth.uid())
 LIMIT 1)));

CREATE POLICY tenant_iso_lookup_values ON public.lookup_values TO authenticated USING ((institute_id = ( SELECT p.institute_id
   FROM public.profiles p
  WHERE (p.id = auth.uid())
 LIMIT 1))) WITH CHECK ((institute_id = ( SELECT p.institute_id
   FROM public.profiles p
  WHERE (p.id = auth.uid())
 LIMIT 1)));

CREATE POLICY tenant_iso_recruitment_activities ON public.recruitment_activities TO authenticated USING ((institute_id = COALESCE(public.fn_current_institute_id(), public.get_user_institute_id(auth.uid())))) WITH CHECK ((institute_id = COALESCE(public.fn_current_institute_id(), public.get_user_institute_id(auth.uid()))));

CREATE POLICY tenant_iso_recruitment_applications ON public.recruitment_applications TO authenticated USING ((institute_id = ( SELECT p.institute_id
   FROM public.profiles p
  WHERE (p.id = auth.uid())
 LIMIT 1))) WITH CHECK ((institute_id = ( SELECT p.institute_id
   FROM public.profiles p
  WHERE (p.id = auth.uid())
 LIMIT 1)));

CREATE POLICY tenant_iso_recruitment_assessments ON public.recruitment_assessments TO authenticated USING ((institute_id = COALESCE(public.fn_current_institute_id(), public.get_user_institute_id(auth.uid())))) WITH CHECK ((institute_id = COALESCE(public.fn_current_institute_id(), public.get_user_institute_id(auth.uid()))));

CREATE POLICY tenant_iso_recruitment_candidate_documents ON public.recruitment_candidate_documents TO authenticated USING ((institute_id = COALESCE(public.fn_current_institute_id(), public.get_user_institute_id(auth.uid())))) WITH CHECK ((institute_id = COALESCE(public.fn_current_institute_id(), public.get_user_institute_id(auth.uid()))));

CREATE POLICY tenant_iso_recruitment_candidates ON public.recruitment_candidates TO authenticated USING ((institute_id = ( SELECT p.institute_id
   FROM public.profiles p
  WHERE (p.id = auth.uid())
 LIMIT 1))) WITH CHECK ((institute_id = ( SELECT p.institute_id
   FROM public.profiles p
  WHERE (p.id = auth.uid())
 LIMIT 1)));

CREATE POLICY tenant_iso_recruitment_interview_feedback ON public.recruitment_interview_feedback TO authenticated USING ((institute_id = COALESCE(public.fn_current_institute_id(), public.get_user_institute_id(auth.uid())))) WITH CHECK ((institute_id = COALESCE(public.fn_current_institute_id(), public.get_user_institute_id(auth.uid()))));

CREATE POLICY tenant_iso_recruitment_interview_panel ON public.recruitment_interview_panel TO authenticated USING ((EXISTS ( SELECT 1
   FROM public.recruitment_interviews ri
  WHERE ((ri.id = recruitment_interview_panel.interview_id) AND (ri.institute_id = COALESCE(public.fn_current_institute_id(), public.get_user_institute_id(auth.uid()))))))) WITH CHECK ((EXISTS ( SELECT 1
   FROM public.recruitment_interviews ri
  WHERE ((ri.id = recruitment_interview_panel.interview_id) AND (ri.institute_id = COALESCE(public.fn_current_institute_id(), public.get_user_institute_id(auth.uid())))))));

CREATE POLICY tenant_iso_recruitment_interviews ON public.recruitment_interviews TO authenticated USING ((institute_id = ( SELECT p.institute_id
   FROM public.profiles p
  WHERE (p.id = auth.uid())
 LIMIT 1))) WITH CHECK ((institute_id = ( SELECT p.institute_id
   FROM public.profiles p
  WHERE (p.id = auth.uid())
 LIMIT 1)));

CREATE POLICY tenant_iso_recruitment_jobs ON public.recruitment_jobs TO authenticated USING ((institute_id = ( SELECT p.institute_id
   FROM public.profiles p
  WHERE (p.id = auth.uid())
 LIMIT 1))) WITH CHECK ((institute_id = ( SELECT p.institute_id
   FROM public.profiles p
  WHERE (p.id = auth.uid())
 LIMIT 1)));

CREATE POLICY tenant_iso_recruitment_notes ON public.recruitment_notes TO authenticated USING ((institute_id = COALESCE(public.fn_current_institute_id(), public.get_user_institute_id(auth.uid())))) WITH CHECK ((institute_id = COALESCE(public.fn_current_institute_id(), public.get_user_institute_id(auth.uid()))));

CREATE POLICY tenant_iso_recruitment_offers ON public.recruitment_offers TO authenticated USING ((institute_id = ( SELECT p.institute_id
   FROM public.profiles p
  WHERE (p.id = auth.uid())
 LIMIT 1))) WITH CHECK ((institute_id = ( SELECT p.institute_id
   FROM public.profiles p
  WHERE (p.id = auth.uid())
 LIMIT 1)));

CREATE POLICY tenant_iso_recruitment_stage_history ON public.recruitment_stage_history TO authenticated USING ((institute_id = COALESCE(public.fn_current_institute_id(), public.get_user_institute_id(auth.uid())))) WITH CHECK ((institute_id = COALESCE(public.fn_current_institute_id(), public.get_user_institute_id(auth.uid()))));

CREATE POLICY tenant_iso_institute_backup_archives ON public.institute_backup_archives TO authenticated USING ((institute_id = COALESCE(public.fn_current_institute_id(), public.get_user_institute_id(auth.uid())))) WITH CHECK ((institute_id = COALESCE(public.fn_current_institute_id(), public.get_user_institute_id(auth.uid()))));

CREATE POLICY tenant_iso_institute_backup_schedules ON public.institute_backup_schedules TO authenticated USING ((institute_id = COALESCE(public.fn_current_institute_id(), public.get_user_institute_id(auth.uid())))) WITH CHECK ((institute_id = COALESCE(public.fn_current_institute_id(), public.get_user_institute_id(auth.uid()))));

CREATE POLICY tenant_iso_institute_integration_connectors ON public.institute_integration_connectors TO authenticated USING ((institute_id = COALESCE(public.fn_current_institute_id(), public.get_user_institute_id(auth.uid())))) WITH CHECK ((institute_id = COALESCE(public.fn_current_institute_id(), public.get_user_institute_id(auth.uid()))));

CREATE POLICY tenant_iso_institute_mail_subscriptions ON public.institute_mail_subscriptions TO authenticated USING ((institute_id = ( SELECT p.institute_id
   FROM public.profiles p
  WHERE (p.id = auth.uid())
 LIMIT 1))) WITH CHECK ((institute_id = ( SELECT p.institute_id
   FROM public.profiles p
  WHERE (p.id = auth.uid())
 LIMIT 1)));

CREATE POLICY tenant_iso_institute_webhook_deliveries ON public.institute_webhook_deliveries TO authenticated USING ((institute_id = COALESCE(public.fn_current_institute_id(), public.get_user_institute_id(auth.uid())))) WITH CHECK ((institute_id = COALESCE(public.fn_current_institute_id(), public.get_user_institute_id(auth.uid()))));

CREATE POLICY tenant_iso_institute_webhook_endpoints ON public.institute_webhook_endpoints TO authenticated USING ((institute_id = COALESCE(public.fn_current_institute_id(), public.get_user_institute_id(auth.uid())))) WITH CHECK ((institute_id = COALESCE(public.fn_current_institute_id(), public.get_user_institute_id(auth.uid()))));

CREATE POLICY tenant_iso_vehicles ON public.vehicles TO authenticated USING ((institute_id = COALESCE(public.fn_current_institute_id(), public.get_user_institute_id(auth.uid())))) WITH CHECK ((institute_id = COALESCE(public.fn_current_institute_id(), public.get_user_institute_id(auth.uid()))));

CREATE POLICY tenant_read_academic_classes ON public.academic_classes FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_academic_sections ON public.academic_sections FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_academic_subjects ON public.academic_subjects FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_achievements ON public.achievements FOR SELECT TO authenticated USING ((institute_id = ( SELECT p.institute_id
   FROM public.profiles p
  WHERE (p.id = auth.uid())
 LIMIT 1)));

CREATE POLICY tenant_read_agreement_acceptances ON public.agreement_acceptances FOR SELECT TO authenticated USING ((institute_id = ( SELECT p.institute_id
   FROM public.profiles p
  WHERE (p.id = auth.uid())
 LIMIT 1)));

CREATE POLICY tenant_read_ai_insights ON public.ai_insights FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_ai_predictions ON public.ai_predictions FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_ai_recommendations ON public.ai_recommendations FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_attendance_daily_records ON public.attendance_daily_records FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_attendance_staff_records ON public.attendance_staff_records FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_audit_logs ON public.audit_logs FOR SELECT TO authenticated USING ((institute_id = COALESCE(public.fn_current_institute_id(), public.get_user_institute_id(auth.uid()))));

CREATE POLICY tenant_read_buildings ON public.buildings FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_calendar_resources ON public.calendar_resources FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_calendars ON public.calendars FOR SELECT TO authenticated USING ((institute_id = ( SELECT p.institute_id
   FROM public.profiles p
  WHERE (p.id = auth.uid())
 LIMIT 1)));

CREATE POLICY tenant_read_campuses ON public.campuses FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_categories ON public.categories FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_class_subject_assignments ON public.class_subject_assignments FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_class_teacher_assignments ON public.class_teacher_assignments FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_communication_delivery_events ON public.communication_delivery_events FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_communication_delivery_rules ON public.communication_delivery_rules FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_communication_message_attempts ON public.communication_message_attempts FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_communication_message_queue ON public.communication_message_queue FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_communication_queue_batches ON public.communication_queue_batches FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_communication_rate_limit_windows ON public.communication_rate_limit_windows FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_communication_schedules ON public.communication_schedules FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_communication_templates ON public.communication_templates FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_contact_assignment_history ON public.contact_assignment_history FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_contact_automation_rules ON public.contact_automation_rules FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_contact_department_mappings ON public.contact_department_mappings FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_contact_enquiry_attachments ON public.contact_enquiry_attachments FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_contact_enquiry_messages ON public.contact_enquiry_messages FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_contact_page_configs ON public.contact_page_configs FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_contact_queries ON public.contact_queries FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_contact_saved_views ON public.contact_saved_views FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_contact_sla_policies ON public.contact_sla_policies FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_courses ON public.courses FOR SELECT TO authenticated USING ((institute_id = ( SELECT p.institute_id
   FROM public.profiles p
  WHERE (p.id = auth.uid())
 LIMIT 1)));

CREATE POLICY tenant_read_data_access_requests ON public.data_access_requests FOR SELECT TO authenticated USING ((institute_id = ( SELECT p.institute_id
   FROM public.profiles p
  WHERE (p.id = auth.uid())
 LIMIT 1)));

CREATE POLICY tenant_read_data_deletion_requests ON public.data_deletion_requests FOR SELECT TO authenticated USING ((institute_id = ( SELECT p.institute_id
   FROM public.profiles p
  WHERE (p.id = auth.uid())
 LIMIT 1)));

CREATE POLICY tenant_read_devices ON public.devices FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_document_activity_logs ON public.document_activity_logs FOR SELECT TO authenticated USING ((institute_id = (public.get_user_institute_id())::text));

CREATE POLICY tenant_read_document_approvals ON public.document_approvals FOR SELECT TO authenticated USING ((institute_id = (public.get_user_institute_id())::text));

CREATE POLICY tenant_read_document_favorites ON public.document_favorites FOR SELECT TO authenticated USING ((institute_id = (public.get_user_institute_id())::text));

CREATE POLICY tenant_read_document_folders ON public.document_folders FOR SELECT TO authenticated USING ((institute_id = (public.get_user_institute_id())::text));

CREATE POLICY tenant_read_document_recent_activity ON public.document_recent_activity FOR SELECT TO authenticated USING ((institute_id = (public.get_user_institute_id())::text));

CREATE POLICY tenant_read_document_requests ON public.document_requests FOR SELECT TO authenticated USING ((institute_id = (public.get_user_institute_id())::text));

CREATE POLICY tenant_read_document_shares ON public.document_shares FOR SELECT TO authenticated USING ((institute_id = (public.get_user_institute_id())::text));

CREATE POLICY tenant_read_drivers ON public.drivers FOR SELECT TO authenticated USING ((institute_id = ( SELECT p.institute_id
   FROM public.profiles p
  WHERE (p.id = auth.uid())
 LIMIT 1)));

CREATE POLICY tenant_read_events ON public.events FOR SELECT TO authenticated USING ((institute_id = ( SELECT p.institute_id
   FROM public.profiles p
  WHERE (p.id = auth.uid())
 LIMIT 1)));

CREATE POLICY tenant_read_exams ON public.exams FOR SELECT TO authenticated USING ((institute_id = ( SELECT p.institute_id
   FROM public.profiles p
  WHERE (p.id = auth.uid())
 LIMIT 1)));

CREATE POLICY tenant_read_groups ON public.groups FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_homework ON public.homework FOR SELECT TO authenticated USING ((institute_id = ( SELECT p.institute_id
   FROM public.profiles p
  WHERE (p.id = auth.uid())
 LIMIT 1)));

CREATE POLICY tenant_read_hr_document_access ON public.hr_document_access FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_hr_document_activity ON public.hr_document_activity FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_hr_document_categories ON public.hr_document_categories FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_hr_document_templates ON public.hr_document_templates FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_hr_document_versions ON public.hr_document_versions FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_hr_documents ON public.hr_documents FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_hr_policies ON public.hr_policies FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_hr_policy_acknowledgements ON public.hr_policy_acknowledgements FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_hr_policy_approvals ON public.hr_policy_approvals FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_hr_policy_attachments ON public.hr_policy_attachments FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_hr_policy_audience ON public.hr_policy_audience FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_hr_policy_versions ON public.hr_policy_versions FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_hr_training_activity ON public.hr_training_activity FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_hr_training_attendance ON public.hr_training_attendance FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_hr_training_categories ON public.hr_training_categories FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_hr_training_certificates ON public.hr_training_certificates FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_hr_training_enrollments ON public.hr_training_enrollments FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_hr_training_feedback ON public.hr_training_feedback FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_hr_training_learning_paths ON public.hr_training_learning_paths FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_hr_training_materials ON public.hr_training_materials FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_hr_training_programs ON public.hr_training_programs FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_hr_training_sessions ON public.hr_training_sessions FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_hr_training_skill_gaps ON public.hr_training_skill_gaps FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_institution_xp_wallets ON public.institution_xp_wallets FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_knowledge_base ON public.knowledge_base FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_leave_types ON public.leave_types FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_live_chat_agent_profiles ON public.live_chat_agent_profiles FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_live_chat_assignment_history ON public.live_chat_assignment_history FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_live_chat_attachments ON public.live_chat_attachments FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_live_chat_automation_logs ON public.live_chat_automation_logs FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_live_chat_automation_rules ON public.live_chat_automation_rules FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_live_chat_configs ON public.live_chat_configs FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_live_chat_conversations ON public.live_chat_conversations FOR SELECT TO authenticated USING ((institute_id = ( SELECT p.institute_id
   FROM public.profiles p
  WHERE (p.id = auth.uid())
 LIMIT 1)));

CREATE POLICY tenant_read_live_chat_messages ON public.live_chat_messages FOR SELECT TO authenticated USING ((institute_id = ( SELECT p.institute_id
   FROM public.profiles p
  WHERE (p.id = auth.uid())
 LIMIT 1)));

CREATE POLICY tenant_read_live_chat_teams ON public.live_chat_teams FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_live_chat_visitors ON public.live_chat_visitors FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_live_classes ON public.live_classes FOR SELECT TO authenticated USING ((institute_id = ( SELECT p.institute_id
   FROM public.profiles p
  WHERE (p.id = auth.uid())
 LIMIT 1)));

CREATE POLICY tenant_read_lookup_usage_registry ON public.lookup_usage_registry FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_module_requests ON public.module_requests FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_notice_audit_logs ON public.notice_audit_logs FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_notice_categories ON public.notice_categories FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_notice_recipients ON public.notice_recipients FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_notices ON public.notices FOR SELECT TO authenticated USING ((institute_id = ( SELECT p.institute_id
   FROM public.profiles p
  WHERE (p.id = auth.uid())
 LIMIT 1)));

CREATE POLICY tenant_read_onboarding_activities ON public.onboarding_activities FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_onboarding_templates ON public.onboarding_templates FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_recipient_xp_wallets ON public.recipient_xp_wallets FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_rooms ON public.rooms FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_schedule_event_types ON public.schedule_event_types FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_schedules ON public.schedules FOR SELECT TO authenticated USING ((institute_id = ( SELECT p.institute_id
   FROM public.profiles p
  WHERE (p.id = auth.uid())
 LIMIT 1)));

CREATE POLICY tenant_read_institute_domains ON public.institute_domains FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_institute_storage_usage ON public.institute_storage_usage FOR SELECT TO authenticated USING ((institute_id = ( SELECT p.institute_id
   FROM public.profiles p
  WHERE (p.id = auth.uid())
 LIMIT 1)));

CREATE POLICY tenant_read_institute_subscriptions ON public.institute_subscriptions FOR SELECT TO authenticated USING ((institute_id = ( SELECT p.institute_id
   FROM public.profiles p
  WHERE (p.id = auth.uid())
 LIMIT 1)));

CREATE POLICY tenant_read_institute_usage_metrics ON public.institute_usage_metrics FOR SELECT TO authenticated USING ((institute_id = ( SELECT p.institute_id
   FROM public.profiles p
  WHERE (p.id = auth.uid())
 LIMIT 1)));

CREATE POLICY tenant_read_institutes ON public.institutes FOR SELECT TO authenticated USING ((id = public.get_user_institute_id()));

CREATE POLICY tenant_read_section_subject_teachers ON public.section_subject_teachers FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_sms_gateway_automation_rules ON public.sms_gateway_automation_rules FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_sms_gateway_messages ON public.sms_gateway_messages FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_sms_gateway_sims ON public.sms_gateway_sims FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_sms_gateway_templates ON public.sms_gateway_templates FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_sprint_blockers ON public.sprint_blockers FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_sprint_member_availability ON public.sprint_member_availability FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_sprint_member_capacities ON public.sprint_member_capacities FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_sprint_members ON public.sprint_members FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_sprint_retrospective_comments ON public.sprint_retrospective_comments FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_sprint_retrospectives ON public.sprint_retrospectives FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_sprint_workload_reassignments ON public.sprint_workload_reassignments FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_student_class_assignments ON public.student_class_assignments FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_student_fee_invoices ON public.student_fee_invoices FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_student_fee_payments ON public.student_fee_payments FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_student_fee_structures ON public.student_fee_structures FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_subjects ON public.subjects FOR SELECT TO authenticated USING ((institute_id = ( SELECT p.institute_id
   FROM public.profiles p
  WHERE (p.id = auth.uid())
 LIMIT 1)));

CREATE POLICY tenant_read_subscription_invoices ON public.subscription_invoices FOR SELECT TO authenticated USING ((institute_id = ( SELECT p.institute_id
   FROM public.profiles p
  WHERE (p.id = auth.uid())
 LIMIT 1)));

CREATE POLICY tenant_read_subscription_payments ON public.subscription_payments FOR SELECT TO authenticated USING ((institute_id = ( SELECT p.institute_id
   FROM public.profiles p
  WHERE (p.id = auth.uid())
 LIMIT 1)));

CREATE POLICY tenant_read_system_configurations ON public.system_configurations FOR SELECT TO authenticated USING ((institute_id = COALESCE(public.fn_current_institute_id(), public.get_user_institute_id(auth.uid()))));

CREATE POLICY tenant_read_timetable ON public.timetable FOR SELECT TO authenticated USING ((institute_id = ( SELECT p.institute_id
   FROM public.profiles p
  WHERE (p.id = auth.uid())
 LIMIT 1)));

CREATE POLICY tenant_read_transport_route_stops ON public.transport_route_stops FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_transport_routes ON public.transport_routes FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_vehicle_categories ON public.vehicle_categories FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_vehicle_trips ON public.vehicle_trips FOR SELECT TO authenticated USING ((institute_id = ( SELECT p.institute_id
   FROM public.profiles p
  WHERE (p.id = auth.uid())
 LIMIT 1)));

CREATE POLICY tenant_read_visitor_visits ON public.visitor_visits FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_work_boards ON public.work_boards FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_work_item_activity_logs ON public.work_item_activity_logs FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_work_items ON public.work_items FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_work_sprints ON public.work_sprints FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_work_team_activities ON public.work_team_activities FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_work_team_members ON public.work_team_members FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_work_teams ON public.work_teams FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_xp_appeals ON public.xp_appeals FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_xp_approval_records ON public.xp_approval_records FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_xp_competition_participants ON public.xp_competition_participants FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_xp_competition_submissions ON public.xp_competition_submissions FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_xp_competition_teams ON public.xp_competition_teams FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_xp_competitions ON public.xp_competitions FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_xp_goal_assignments ON public.xp_goal_assignments FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_xp_goal_comments ON public.xp_goal_comments FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_xp_goal_key_results ON public.xp_goal_key_results FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_xp_goal_milestones ON public.xp_goal_milestones FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_xp_goal_progress_updates ON public.xp_goal_progress_updates FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_xp_goals ON public.xp_goals FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_xp_leaderboard_snapshots ON public.xp_leaderboard_snapshots FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_xp_levels ON public.xp_levels FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_xp_module_settings ON public.xp_module_settings FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_xp_reward_redemptions ON public.xp_reward_redemptions FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_xp_rewards ON public.xp_rewards FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_read_xp_rules ON public.xp_rules FOR SELECT TO authenticated USING ((institute_id = public.get_user_institute_id()));

CREATE POLICY tenant_staff_access_attendance ON public.attendance TO authenticated USING (((institute_id = ( SELECT p.institute_id
   FROM public.profiles p
  WHERE (p.id = auth.uid())
 LIMIT 1)) AND (EXISTS ( SELECT 1
   FROM public.profiles p
  WHERE ((p.id = auth.uid()) AND (p.role = ANY (ARRAY['teacher'::text, 'admin'::text, 'student_admin'::text, 'teacher_admin'::text, 'principal'::text, 'director'::text]))))))) WITH CHECK (((institute_id = ( SELECT p.institute_id
   FROM public.profiles p
  WHERE (p.id = auth.uid())
 LIMIT 1)) AND (EXISTS ( SELECT 1
   FROM public.profiles p
  WHERE ((p.id = auth.uid()) AND (p.role = ANY (ARRAY['teacher'::text, 'admin'::text, 'student_admin'::text, 'teacher_admin'::text, 'principal'::text, 'director'::text])))))));

CREATE POLICY tenant_staff_access_results ON public.results TO authenticated USING (((institute_id = ( SELECT p.institute_id
   FROM public.profiles p
  WHERE (p.id = auth.uid())
 LIMIT 1)) AND (EXISTS ( SELECT 1
   FROM public.profiles p
  WHERE ((p.id = auth.uid()) AND (p.role = ANY (ARRAY['teacher'::text, 'admin'::text, 'student_admin'::text, 'teacher_admin'::text, 'principal'::text, 'director'::text]))))))) WITH CHECK (((institute_id = ( SELECT p.institute_id
   FROM public.profiles p
  WHERE (p.id = auth.uid())
 LIMIT 1)) AND (EXISTS ( SELECT 1
   FROM public.profiles p
  WHERE ((p.id = auth.uid()) AND (p.role = ANY (ARRAY['teacher'::text, 'admin'::text, 'student_admin'::text, 'teacher_admin'::text, 'principal'::text, 'director'::text])))))));

CREATE POLICY view_messages ON public.messages FOR SELECT USING (((auth.uid() = sender_id) OR (auth.uid() = receiver_id) OR ((group_id IS NOT NULL) AND (EXISTS ( SELECT 1
   FROM public.group_members gm
  WHERE ((gm.group_id = messages.group_id) AND (gm.member_id = auth.uid())))))));

GRANT USAGE ON SCHEMA public TO postgres, authenticated, service_role, supabase_admin;
GRANT ALL ON ALL TABLES IN SCHEMA public TO postgres, service_role, supabase_admin;
GRANT ALL ON ALL SEQUENCES IN SCHEMA public TO postgres, service_role, supabase_admin;
GRANT ALL ON ALL FUNCTIONS IN SCHEMA public TO postgres, service_role, supabase_admin;
GRANT SELECT ON ALL TABLES IN SCHEMA public TO authenticated;
REVOKE ALL ON ALL TABLES IN SCHEMA public FROM anon;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA public FROM anon;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA public FROM PUBLIC, anon, authenticated;
COMMIT;
