-- ============================================================================
-- SHAMIIT Master Control Plane Consolidated Baseline Migration
-- ============================================================================
SET statement_timeout = 0;
SET lock_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SET check_function_bodies = false;
SET search_path TO public, auth, extensions, storage;

-- Constraints (491), Foreign Keys (996), Indexes (743)

BEGIN;

ALTER TABLE ONLY public.academic_classes
    ADD CONSTRAINT academic_classes_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.academic_sections
    ADD CONSTRAINT academic_sections_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.academic_subjects
    ADD CONSTRAINT academic_subjects_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.achievements
    ADD CONSTRAINT achievements_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.agreement_acceptances
    ADD CONSTRAINT agreement_acceptances_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.agreement_acceptances
    ADD CONSTRAINT agreement_acceptances_institute_id_version_id_key UNIQUE (institute_id, version_id);

ALTER TABLE ONLY public.agreement_versions
    ADD CONSTRAINT agreement_versions_agreement_id_version_number_key UNIQUE (agreement_id, version_number);

ALTER TABLE ONLY public.agreement_versions
    ADD CONSTRAINT agreement_versions_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.ai_attachments
    ADD CONSTRAINT ai_attachments_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.ai_chat_history
    ADD CONSTRAINT ai_chat_history_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.ai_chat_messages
    ADD CONSTRAINT ai_chat_messages_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.ai_chat_sessions
    ADD CONSTRAINT ai_chat_sessions_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.ai_conversations
    ADD CONSTRAINT ai_conversations_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.ai_feedback
    ADD CONSTRAINT ai_feedback_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.ai_insights
    ADD CONSTRAINT ai_insights_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.ai_predictions
    ADD CONSTRAINT ai_predictions_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.ai_provider_configs
    ADD CONSTRAINT ai_provider_configs_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.ai_recommendations
    ADD CONSTRAINT ai_recommendations_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.ai_usage_logs
    ADD CONSTRAINT ai_usage_logs_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.api_gateway_configs
    ADD CONSTRAINT api_gateway_configs_pkey PRIMARY KEY (path_prefix);

ALTER TABLE ONLY public.api_request_logs
    ADD CONSTRAINT api_request_logs_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.app_roles
    ADD CONSTRAINT app_roles_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.attendance_daily_records
    ADD CONSTRAINT attendance_daily_records_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.attendance
    ADD CONSTRAINT attendance_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.attendance_staff_records
    ADD CONSTRAINT attendance_staff_records_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.audit_logs
    ADD CONSTRAINT audit_logs_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.backup_records
    ADD CONSTRAINT backup_records_backup_code_key UNIQUE (backup_code);

ALTER TABLE ONLY public.backup_records
    ADD CONSTRAINT backup_records_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.blocked_users
    ADD CONSTRAINT blocked_users_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.blocked_users
    ADD CONSTRAINT blocked_users_uniq UNIQUE (blocker_id, blocked_id);

ALTER TABLE ONLY public.buildings
    ADD CONSTRAINT buildings_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.calendar_events
    ADD CONSTRAINT calendar_events_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.calendar_members
    ADD CONSTRAINT calendar_members_calendar_id_user_id_key UNIQUE (calendar_id, user_id);

ALTER TABLE ONLY public.calendar_members
    ADD CONSTRAINT calendar_members_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.calendar_resources
    ADD CONSTRAINT calendar_resources_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.calendars
    ADD CONSTRAINT calendars_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.call_sessions
    ADD CONSTRAINT call_sessions_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.campuses
    ADD CONSTRAINT campuses_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.categories
    ADD CONSTRAINT categories_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.class_subject_assignments
    ADD CONSTRAINT class_subject_assignments_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.class_teacher_assignments
    ADD CONSTRAINT class_teacher_assignments_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.communication_channel_configs
    ADD CONSTRAINT communication_channel_configs_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.communication_delivery_events
    ADD CONSTRAINT communication_delivery_events_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.communication_delivery_rules
    ADD CONSTRAINT communication_delivery_rules_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.communication_message_attempts
    ADD CONSTRAINT communication_message_attempts_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.communication_message_queue
    ADD CONSTRAINT communication_message_queue_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.communication_message_queue
    ADD CONSTRAINT communication_message_queue_queue_code_key UNIQUE (queue_code);

ALTER TABLE ONLY public.communication_queue_batches
    ADD CONSTRAINT communication_queue_batches_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.communication_rate_limit_windows
    ADD CONSTRAINT communication_rate_limit_windows_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.communication_schedules
    ADD CONSTRAINT communication_schedules_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.communication_templates
    ADD CONSTRAINT communication_templates_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.contact_assignment_history
    ADD CONSTRAINT contact_assignment_history_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.contact_automation_rules
    ADD CONSTRAINT contact_automation_rules_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.contact_department_mappings
    ADD CONSTRAINT contact_department_mappings_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.contact_enquiry_attachments
    ADD CONSTRAINT contact_enquiry_attachments_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.contact_enquiry_messages
    ADD CONSTRAINT contact_enquiry_messages_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.contact_page_configs
    ADD CONSTRAINT contact_page_configs_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.contact_queries
    ADD CONSTRAINT contact_queries_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.contact_rate_limits
    ADD CONSTRAINT contact_rate_limits_pkey PRIMARY KEY (identifier_key);

ALTER TABLE ONLY public.contact_saved_views
    ADD CONSTRAINT contact_saved_views_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.contact_sla_policies
    ADD CONSTRAINT contact_sla_policies_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.contact_tracking_otps
    ADD CONSTRAINT contact_tracking_otps_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.courses
    ADD CONSTRAINT courses_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.data_access_requests
    ADD CONSTRAINT data_access_requests_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.data_access_requests
    ADD CONSTRAINT data_access_requests_request_code_key UNIQUE (request_code);

ALTER TABLE ONLY public.data_breach_incidents
    ADD CONSTRAINT data_breach_incidents_incident_code_key UNIQUE (incident_code);

ALTER TABLE ONLY public.data_breach_incidents
    ADD CONSTRAINT data_breach_incidents_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.data_deletion_requests
    ADD CONSTRAINT data_deletion_requests_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.data_deletion_requests
    ADD CONSTRAINT data_deletion_requests_request_code_key UNIQUE (request_code);

ALTER TABLE ONLY public.data_retention_policies
    ADD CONSTRAINT data_retention_policies_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.data_retention_policies
    ADD CONSTRAINT data_retention_policies_policy_code_key UNIQUE (policy_code);

ALTER TABLE ONLY public.devices
    ADD CONSTRAINT devices_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.direct_messages
    ADD CONSTRAINT direct_messages_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.document_activity_logs
    ADD CONSTRAINT document_activity_logs_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.document_approvals
    ADD CONSTRAINT document_approvals_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.document_favorites
    ADD CONSTRAINT document_favorites_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.document_folders
    ADD CONSTRAINT document_folders_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.document_recent_activity
    ADD CONSTRAINT document_recent_activity_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.document_requests
    ADD CONSTRAINT document_requests_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.document_shares
    ADD CONSTRAINT document_shares_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.document_versions
    ADD CONSTRAINT document_versions_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.documents
    ADD CONSTRAINT documents_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.drivers
    ADD CONSTRAINT drivers_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.drivers
    ADD CONSTRAINT drivers_profile_id_key UNIQUE (profile_id);

ALTER TABLE ONLY public.employee_onboarding
    ADD CONSTRAINT employee_onboarding_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.encrypted_vault_secrets
    ADD CONSTRAINT encrypted_vault_secrets_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.encrypted_vault_secrets
    ADD CONSTRAINT encrypted_vault_secrets_secret_name_key UNIQUE (secret_name);

ALTER TABLE ONLY public.events
    ADD CONSTRAINT events_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.exams
    ADD CONSTRAINT exams_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.fees
    ADD CONSTRAINT fees_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.group_members
    ADD CONSTRAINT group_members_group_id_member_id_key UNIQUE (group_id, member_id);

ALTER TABLE ONLY public.group_members
    ADD CONSTRAINT group_members_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.groups
    ADD CONSTRAINT groups_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.homework
    ADD CONSTRAINT homework_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.hr_document_access
    ADD CONSTRAINT hr_document_access_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.hr_document_activity
    ADD CONSTRAINT hr_document_activity_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.hr_document_categories
    ADD CONSTRAINT hr_document_categories_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.hr_document_templates
    ADD CONSTRAINT hr_document_templates_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.hr_document_versions
    ADD CONSTRAINT hr_document_versions_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.hr_documents
    ADD CONSTRAINT hr_documents_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.hr_employees
    ADD CONSTRAINT hr_employees_email_key UNIQUE (email);

ALTER TABLE ONLY public.hr_employees
    ADD CONSTRAINT hr_employees_employee_code_key UNIQUE (employee_code);

ALTER TABLE ONLY public.hr_employees
    ADD CONSTRAINT hr_employees_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.hr_employees
    ADD CONSTRAINT hr_employees_user_id_key UNIQUE (user_id);

ALTER TABLE ONLY public.hr_policies
    ADD CONSTRAINT hr_policies_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.hr_policy_acknowledgements
    ADD CONSTRAINT hr_policy_acknowledgements_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.hr_policy_approvals
    ADD CONSTRAINT hr_policy_approvals_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.hr_policy_attachments
    ADD CONSTRAINT hr_policy_attachments_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.hr_policy_audience
    ADD CONSTRAINT hr_policy_audience_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.hr_policy_versions
    ADD CONSTRAINT hr_policy_versions_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.hr_recruitment_jobs
    ADD CONSTRAINT hr_recruitment_jobs_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.hr_training_activity
    ADD CONSTRAINT hr_training_activity_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.hr_training_attendance
    ADD CONSTRAINT hr_training_attendance_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.hr_training_categories
    ADD CONSTRAINT hr_training_categories_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.hr_training_certificates
    ADD CONSTRAINT hr_training_certificates_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.hr_training_enrollments
    ADD CONSTRAINT hr_training_enrollments_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.hr_training_feedback
    ADD CONSTRAINT hr_training_feedback_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.hr_training_learning_path_courses
    ADD CONSTRAINT hr_training_learning_path_courses_pkey PRIMARY KEY (learning_path_id, program_id);

ALTER TABLE ONLY public.hr_training_learning_paths
    ADD CONSTRAINT hr_training_learning_paths_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.hr_training_materials
    ADD CONSTRAINT hr_training_materials_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.hr_training_programs
    ADD CONSTRAINT hr_training_programs_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.hr_training_sessions
    ADD CONSTRAINT hr_training_sessions_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.hr_training_skill_gaps
    ADD CONSTRAINT hr_training_skill_gaps_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.infra_alerts
    ADD CONSTRAINT infra_alerts_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.infra_institute_metrics
    ADD CONSTRAINT infra_institute_metrics_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.infra_servers
    ADD CONSTRAINT infra_servers_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.infra_services
    ADD CONSTRAINT infra_services_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.institution_xp_wallets
    ADD CONSTRAINT institution_xp_wallets_pkey PRIMARY KEY (institute_id);

ALTER TABLE ONLY public.it_support_ticket_attachments
    ADD CONSTRAINT it_support_ticket_attachments_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.it_support_ticket_messages
    ADD CONSTRAINT it_support_ticket_messages_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.it_support_tickets
    ADD CONSTRAINT it_support_tickets_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.it_support_tickets
    ADD CONSTRAINT it_support_tickets_ticket_code_key UNIQUE (ticket_code);

ALTER TABLE ONLY public.knowledge_base
    ADD CONSTRAINT knowledge_base_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.leaderboard_badges
    ADD CONSTRAINT leaderboard_badges_code_key UNIQUE (code);

ALTER TABLE ONLY public.leaderboard_badges
    ADD CONSTRAINT leaderboard_badges_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.leaderboard_levels
    ADD CONSTRAINT leaderboard_levels_level_number_key UNIQUE (level_number);

ALTER TABLE ONLY public.leaderboard_levels
    ADD CONSTRAINT leaderboard_levels_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.leaderboard_xp_events
    ADD CONSTRAINT leaderboard_xp_events_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.leave_types
    ADD CONSTRAINT leave_types_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.live_chat_agent_profiles
    ADD CONSTRAINT live_chat_agent_profiles_pkey PRIMARY KEY (profile_id);

ALTER TABLE ONLY public.live_chat_assignment_history
    ADD CONSTRAINT live_chat_assignment_history_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.live_chat_attachments
    ADD CONSTRAINT live_chat_attachments_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.live_chat_automation_logs
    ADD CONSTRAINT live_chat_automation_logs_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.live_chat_automation_rules
    ADD CONSTRAINT live_chat_automation_rules_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.live_chat_configs
    ADD CONSTRAINT live_chat_configs_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.live_chat_conversations
    ADD CONSTRAINT live_chat_conversations_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.live_chat_conversations
    ADD CONSTRAINT live_chat_conversations_reference_number_key UNIQUE (reference_number);

ALTER TABLE ONLY public.live_chat_messages
    ADD CONSTRAINT live_chat_messages_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.live_chat_team_members
    ADD CONSTRAINT live_chat_team_members_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.live_chat_teams
    ADD CONSTRAINT live_chat_teams_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.live_chat_visitors
    ADD CONSTRAINT live_chat_visitors_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.live_chat_visitors
    ADD CONSTRAINT live_chat_visitors_session_token_key UNIQUE (session_token);

ALTER TABLE ONLY public.live_class_recordings
    ADD CONSTRAINT live_class_recordings_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.live_classes
    ADD CONSTRAINT live_classes_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.lookup_keys
    ADD CONSTRAINT lookup_keys_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.lookup_usage_registry
    ADD CONSTRAINT lookup_usage_registry_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.lookup_values
    ADD CONSTRAINT lookup_values_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.master_audit_logs
    ADD CONSTRAINT master_audit_logs_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.master_login_history
    ADD CONSTRAINT master_login_history_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.master_partners
    ADD CONSTRAINT master_partners_partner_code_key UNIQUE (partner_code);

ALTER TABLE ONLY public.master_partners
    ADD CONSTRAINT master_partners_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.master_permissions
    ADD CONSTRAINT master_permissions_key_key UNIQUE (key);

ALTER TABLE ONLY public.master_permissions
    ADD CONSTRAINT master_permissions_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.master_role_permissions
    ADD CONSTRAINT master_role_permissions_pkey PRIMARY KEY (role_id, permission_key);

ALTER TABLE ONLY public.master_roles
    ADD CONSTRAINT master_roles_code_key UNIQUE (code);

ALTER TABLE ONLY public.master_roles
    ADD CONSTRAINT master_roles_name_key UNIQUE (name);

ALTER TABLE ONLY public.master_roles
    ADD CONSTRAINT master_roles_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.master_sessions
    ADD CONSTRAINT master_sessions_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.master_storage_files
    ADD CONSTRAINT master_storage_files_bucket_object_path_key UNIQUE (bucket, object_path);

ALTER TABLE ONLY public.master_storage_files
    ADD CONSTRAINT master_storage_files_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.master_user_permission_overrides
    ADD CONSTRAINT master_user_permission_overrides_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.master_user_permission_overrides
    ADD CONSTRAINT master_user_permission_overrides_user_id_permission_key_key UNIQUE (user_id, permission_key);

ALTER TABLE ONLY public.master_users
    ADD CONSTRAINT master_users_email_key UNIQUE (email);

ALTER TABLE ONLY public.master_users
    ADD CONSTRAINT master_users_employee_code_key UNIQUE (employee_code);

ALTER TABLE ONLY public.master_users
    ADD CONSTRAINT master_users_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.message_threads
    ADD CONSTRAINT message_threads_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.messages
    ADD CONSTRAINT messages_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.module_categories
    ADD CONSTRAINT module_categories_pkey PRIMARY KEY (name);

ALTER TABLE ONLY public.module_requests
    ADD CONSTRAINT module_requests_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.modules
    ADD CONSTRAINT modules_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.notice_audit_logs
    ADD CONSTRAINT notice_audit_logs_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.notice_categories
    ADD CONSTRAINT notice_categories_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.notice_recipients
    ADD CONSTRAINT notice_recipients_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.notices
    ADD CONSTRAINT notices_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.notifications
    ADD CONSTRAINT notifications_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.onboarding_activities
    ADD CONSTRAINT onboarding_activities_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.onboarding_documents
    ADD CONSTRAINT onboarding_documents_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.onboarding_tasks
    ADD CONSTRAINT onboarding_tasks_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.onboarding_templates
    ADD CONSTRAINT onboarding_templates_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.partner_agreements
    ADD CONSTRAINT partner_agreements_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.partner_domains
    ADD CONSTRAINT partner_domains_domain_key UNIQUE (domain);

ALTER TABLE ONLY public.partner_domains
    ADD CONSTRAINT partner_domains_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.partner_invitations
    ADD CONSTRAINT partner_invitations_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.partner_invitations
    ADD CONSTRAINT partner_invitations_token_hash_key UNIQUE (token_hash);

ALTER TABLE ONLY public.partner_invoices
    ADD CONSTRAINT partner_invoices_invoice_number_key UNIQUE (invoice_number);

ALTER TABLE ONLY public.partner_invoices
    ADD CONSTRAINT partner_invoices_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.partner_module_entitlements
    ADD CONSTRAINT partner_module_entitlements_pkey PRIMARY KEY (partner_id, module_key);

ALTER TABLE ONLY public.partner_plans
    ADD CONSTRAINT partner_plans_code_key UNIQUE (code);

ALTER TABLE ONLY public.partner_plans
    ADD CONSTRAINT partner_plans_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.partner_subscriptions
    ADD CONSTRAINT partner_subscriptions_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.partner_support_sessions
    ADD CONSTRAINT partner_support_sessions_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.partner_support_sessions
    ADD CONSTRAINT partner_support_sessions_session_code_key UNIQUE (session_code);

ALTER TABLE ONLY public.partner_telemetry_logs
    ADD CONSTRAINT partner_telemetry_logs_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.password_resets
    ADD CONSTRAINT password_resets_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.payments
    ADD CONSTRAINT payments_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.platform_admin_sessions
    ADD CONSTRAINT platform_admin_sessions_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.platform_admin_sessions
    ADD CONSTRAINT platform_admin_sessions_token_jti_key UNIQUE (token_jti);

ALTER TABLE ONLY public.platform_ai_conversations
    ADD CONSTRAINT platform_ai_conversations_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.platform_ai_messages
    ADD CONSTRAINT platform_ai_messages_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.platform_announcements
    ADD CONSTRAINT platform_announcements_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.platform_audit_logs
    ADD CONSTRAINT platform_audit_logs_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.platform_backup_policies
    ADD CONSTRAINT platform_backup_policies_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.platform_backup_policies
    ADD CONSTRAINT platform_backup_policies_policy_name_key UNIQUE (policy_name);

ALTER TABLE ONLY public.platform_calendar_events
    ADD CONSTRAINT platform_calendar_events_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.platform_calendars
    ADD CONSTRAINT platform_calendars_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.platform_compliance_reminders
    ADD CONSTRAINT platform_compliance_reminders_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.platform_compliance_ropa
    ADD CONSTRAINT platform_compliance_ropa_activity_code_key UNIQUE (activity_code);

ALTER TABLE ONLY public.platform_compliance_ropa
    ADD CONSTRAINT platform_compliance_ropa_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.platform_compliance_settings
    ADD CONSTRAINT platform_compliance_settings_pkey PRIMARY KEY (setting_key);

ALTER TABLE ONLY public.platform_compliance_subprocessors
    ADD CONSTRAINT platform_compliance_subprocessors_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.platform_login_history
    ADD CONSTRAINT platform_login_history_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.platform_lookup_keys
    ADD CONSTRAINT platform_lookup_keys_key_code_key UNIQUE (key_code);

ALTER TABLE ONLY public.platform_lookup_keys
    ADD CONSTRAINT platform_lookup_keys_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.platform_lookup_values
    ADD CONSTRAINT platform_lookup_values_lookup_key_id_value_code_key UNIQUE (lookup_key_id, value_code);

ALTER TABLE ONLY public.platform_lookup_values
    ADD CONSTRAINT platform_lookup_values_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.platform_message_participants
    ADD CONSTRAINT platform_message_participants_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.platform_message_participants
    ADD CONSTRAINT platform_message_participants_thread_id_platform_user_id_key UNIQUE (thread_id, platform_user_id);

ALTER TABLE ONLY public.platform_message_threads
    ADD CONSTRAINT platform_message_threads_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.platform_messages
    ADD CONSTRAINT platform_messages_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.platform_notification_deliveries
    ADD CONSTRAINT platform_notification_deliveries_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.platform_notification_templates
    ADD CONSTRAINT platform_notification_templates_code_key UNIQUE (code);

ALTER TABLE ONLY public.platform_notification_templates
    ADD CONSTRAINT platform_notification_templates_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.platform_notifications
    ADD CONSTRAINT platform_notifications_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.platform_permissions
    ADD CONSTRAINT platform_permissions_permission_key_key UNIQUE (permission_key);

ALTER TABLE ONLY public.platform_permissions
    ADD CONSTRAINT platform_permissions_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.platform_retention_executions
    ADD CONSTRAINT platform_retention_executions_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.platform_role_change_history
    ADD CONSTRAINT platform_role_change_history_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.platform_role_permission_drafts
    ADD CONSTRAINT platform_role_permission_drafts_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.platform_role_permission_drafts
    ADD CONSTRAINT platform_role_permission_drafts_role_id_permission_key_key UNIQUE (role_id, permission_key);

ALTER TABLE ONLY public.platform_role_permissions
    ADD CONSTRAINT platform_role_permissions_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.platform_role_permissions
    ADD CONSTRAINT platform_role_permissions_role_id_permission_key_key UNIQUE (role_id, permission_key);

ALTER TABLE ONLY public.platform_role_versions
    ADD CONSTRAINT platform_role_versions_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.platform_roles
    ADD CONSTRAINT platform_roles_code_key UNIQUE (code);

ALTER TABLE ONLY public.platform_roles
    ADD CONSTRAINT platform_roles_name_key UNIQUE (name);

ALTER TABLE ONLY public.platform_roles
    ADD CONSTRAINT platform_roles_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.platform_setting_versions
    ADD CONSTRAINT platform_setting_versions_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.platform_settings
    ADD CONSTRAINT platform_settings_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.platform_settings
    ADD CONSTRAINT platform_settings_setting_key_key UNIQUE (setting_key);

ALTER TABLE ONLY public.platform_system_alerts
    ADD CONSTRAINT platform_system_alerts_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.platform_ticket_internal_notes
    ADD CONSTRAINT platform_ticket_internal_notes_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.platform_user_documents
    ADD CONSTRAINT platform_user_documents_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.platform_user_permission_overrides
    ADD CONSTRAINT platform_user_permission_overrides_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.platform_user_permission_overrides
    ADD CONSTRAINT platform_user_permission_overrides_user_id_permission_key_key UNIQUE (user_id, permission_key);

ALTER TABLE ONLY public.platform_user_roles
    ADD CONSTRAINT platform_user_roles_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.platform_user_roles
    ADD CONSTRAINT platform_user_roles_platform_user_id_role_id_key UNIQUE (platform_user_id, role_id);

ALTER TABLE ONLY public.platform_user_institute_scopes
    ADD CONSTRAINT platform_user_institute_scopes_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.platform_user_institute_scopes
    ADD CONSTRAINT platform_user_inst_scopes_user_inst_key UNIQUE (platform_user_id, institute_id);

ALTER TABLE ONLY public.platform_users
    ADD CONSTRAINT platform_users_email_key UNIQUE (email);

ALTER TABLE ONLY public.platform_users
    ADD CONSTRAINT platform_users_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.platform_vault_secrets
    ADD CONSTRAINT platform_vault_secrets_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.platform_vault_secrets
    ADD CONSTRAINT platform_vault_secrets_secret_name_key UNIQUE (secret_name);

ALTER TABLE ONLY public.platform_vault_versions
    ADD CONSTRAINT platform_vault_versions_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.platform_vault_versions
    ADD CONSTRAINT platform_vault_versions_secret_id_version_key UNIQUE (secret_id, version);

ALTER TABLE ONLY public.platform_work_boards
    ADD CONSTRAINT platform_work_boards_code_key UNIQUE (code);

ALTER TABLE ONLY public.platform_work_boards
    ADD CONSTRAINT platform_work_boards_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.platform_work_checklists
    ADD CONSTRAINT platform_work_checklists_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.platform_work_comments
    ADD CONSTRAINT platform_work_comments_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.platform_work_items
    ADD CONSTRAINT platform_work_items_item_code_key UNIQUE (item_code);

ALTER TABLE ONLY public.platform_work_items
    ADD CONSTRAINT platform_work_items_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.platform_work_sprints
    ADD CONSTRAINT platform_work_sprints_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.platform_work_teams
    ADD CONSTRAINT platform_work_teams_name_key UNIQUE (name);

ALTER TABLE ONLY public.platform_work_teams
    ADD CONSTRAINT platform_work_teams_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.profiles
    ADD CONSTRAINT profiles_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.profiles
    ADD CONSTRAINT profiles_institute_id_user_id_key UNIQUE (institute_id, user_id);

ALTER TABLE ONLY public.question_bank
    ADD CONSTRAINT question_bank_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.rbac_permission_catalog
    ADD CONSTRAINT rbac_permission_catalog_permission_key_key UNIQUE (permission_key);

ALTER TABLE ONLY public.rbac_permission_catalog
    ADD CONSTRAINT rbac_permission_catalog_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.rbac_role_permissions
    ADD CONSTRAINT rbac_role_permissions_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.rbac_role_permissions
    ADD CONSTRAINT rbac_role_permissions_role_id_permission_key_is_draft_key UNIQUE (role_id, permission_key, is_draft);

ALTER TABLE ONLY public.rbac_role_versions
    ADD CONSTRAINT rbac_role_versions_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.rbac_user_overrides
    ADD CONSTRAINT rbac_user_overrides_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.rbac_user_overrides
    ADD CONSTRAINT rbac_user_overrides_user_id_permission_key_key UNIQUE (user_id, permission_key);

ALTER TABLE ONLY public.recipient_xp_wallets
    ADD CONSTRAINT recipient_xp_wallets_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.recipient_xp_wallets
    ADD CONSTRAINT recipient_xp_wallets_institute_id_recipient_id_key UNIQUE (institute_id, recipient_id);

ALTER TABLE ONLY public.recruitment_activities
    ADD CONSTRAINT recruitment_activities_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.recruitment_applications
    ADD CONSTRAINT recruitment_applications_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.recruitment_assessments
    ADD CONSTRAINT recruitment_assessments_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.recruitment_candidate_documents
    ADD CONSTRAINT recruitment_candidate_documents_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.recruitment_candidates
    ADD CONSTRAINT recruitment_candidates_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.recruitment_interview_feedback
    ADD CONSTRAINT recruitment_interview_feedback_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.recruitment_interview_panel
    ADD CONSTRAINT recruitment_interview_panel_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.recruitment_interviews
    ADD CONSTRAINT recruitment_interviews_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.recruitment_jobs
    ADD CONSTRAINT recruitment_jobs_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.recruitment_notes
    ADD CONSTRAINT recruitment_notes_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.recruitment_offers
    ADD CONSTRAINT recruitment_offers_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.recruitment_stage_history
    ADD CONSTRAINT recruitment_stage_history_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.resource_bookings
    ADD CONSTRAINT resource_bookings_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.results
    ADD CONSTRAINT results_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.rooms
    ADD CONSTRAINT rooms_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.salary
    ADD CONSTRAINT salary_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.salary
    ADD CONSTRAINT salary_institute_teacher_month_str_key UNIQUE (institute_id, teacher_id, month_str);

ALTER TABLE ONLY public.schedule_attachments
    ADD CONSTRAINT schedule_attachments_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.schedule_comments
    ADD CONSTRAINT schedule_comments_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.schedule_event_types
    ADD CONSTRAINT schedule_event_types_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.schedule_participants
    ADD CONSTRAINT schedule_participants_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.schedule_recurrence
    ADD CONSTRAINT schedule_recurrence_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.schedule_reminders
    ADD CONSTRAINT schedule_reminders_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.schedule_revisions
    ADD CONSTRAINT schedule_revisions_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.schedules
    ADD CONSTRAINT schedules_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.institute_admin_invitations
    ADD CONSTRAINT institute_admin_invitations_invitation_token_hash_key UNIQUE (invitation_token_hash);

ALTER TABLE ONLY public.institute_admin_invitations
    ADD CONSTRAINT institute_admin_invitations_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.institute_agreements
    ADD CONSTRAINT institute_agreements_code_key UNIQUE (code);

ALTER TABLE ONLY public.institute_agreements
    ADD CONSTRAINT institute_agreements_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.institute_backup_archives
    ADD CONSTRAINT institute_backup_archives_backup_code_key UNIQUE (backup_code);

ALTER TABLE ONLY public.institute_backup_archives
    ADD CONSTRAINT institute_backup_archives_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.institute_backup_schedules
    ADD CONSTRAINT institute_backup_schedules_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.institute_backup_schedules
    ADD CONSTRAINT institute_backup_schedules_institute_id_key UNIQUE (institute_id);

ALTER TABLE ONLY public.institute_domains
    ADD CONSTRAINT institute_domains_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.institute_feature_overrides
    ADD CONSTRAINT institute_feature_overrides_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.institute_feature_overrides
    ADD CONSTRAINT institute_feature_overrides_institute_id_feature_key_key UNIQUE (institute_id, feature_key);

ALTER TABLE ONLY public.institute_integration_connectors
    ADD CONSTRAINT institute_integration_connectors_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.institute_mail_subscriptions
    ADD CONSTRAINT institute_mail_subscriptions_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.institute_mail_subscriptions
    ADD CONSTRAINT institute_mail_subscriptions_institute_id_key UNIQUE (institute_id);

ALTER TABLE ONLY public.institute_storage_usage
    ADD CONSTRAINT institute_storage_usage_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.institute_storage_usage
    ADD CONSTRAINT institute_storage_usage_institute_id_key UNIQUE (institute_id);

ALTER TABLE ONLY public.institute_subscriptions
    ADD CONSTRAINT institute_subscriptions_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.institute_subscriptions
    ADD CONSTRAINT institute_subscriptions_institute_id_key UNIQUE (institute_id);

ALTER TABLE ONLY public.institute_usage_metrics
    ADD CONSTRAINT institute_usage_metrics_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.institute_usage_metrics
    ADD CONSTRAINT institute_usage_metrics_institute_id_metric_date_key UNIQUE (institute_id, metric_date);

ALTER TABLE ONLY public.institute_webhook_deliveries
    ADD CONSTRAINT institute_webhook_deliveries_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.institute_webhook_endpoints
    ADD CONSTRAINT institute_webhook_endpoints_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.institutes
    ADD CONSTRAINT institutes_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.section_subject_teachers
    ADD CONSTRAINT section_subject_teachers_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.sms_gateway_automation_rules
    ADD CONSTRAINT sms_gateway_automation_rules_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.sms_gateway_devices
    ADD CONSTRAINT sms_gateway_devices_device_id_key UNIQUE (device_id);

ALTER TABLE ONLY public.sms_gateway_devices
    ADD CONSTRAINT sms_gateway_devices_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.sms_gateway_messages
    ADD CONSTRAINT sms_gateway_messages_message_uuid_key UNIQUE (message_uuid);

ALTER TABLE ONLY public.sms_gateway_messages
    ADD CONSTRAINT sms_gateway_messages_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.sms_gateway_sims
    ADD CONSTRAINT sms_gateway_sims_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.sms_gateway_templates
    ADD CONSTRAINT sms_gateway_templates_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.sprint_action_items
    ADD CONSTRAINT sprint_action_items_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.sprint_blockers
    ADD CONSTRAINT sprint_blockers_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.sprint_member_availability
    ADD CONSTRAINT sprint_member_availability_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.sprint_member_capacities
    ADD CONSTRAINT sprint_member_capacities_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.sprint_members
    ADD CONSTRAINT sprint_members_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.sprint_retrospective_comments
    ADD CONSTRAINT sprint_retrospective_comments_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.sprint_retrospective_entries
    ADD CONSTRAINT sprint_retrospective_entries_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.sprint_retrospective_entry_votes
    ADD CONSTRAINT sprint_retrospective_entry_votes_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.sprint_retrospective_feedback
    ADD CONSTRAINT sprint_retrospective_feedback_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.sprint_retrospective_history
    ADD CONSTRAINT sprint_retrospective_history_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.sprint_retrospective_participants
    ADD CONSTRAINT sprint_retrospective_participants_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.sprint_retrospectives
    ADD CONSTRAINT sprint_retrospectives_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.sprint_workload_reassignments
    ADD CONSTRAINT sprint_workload_reassignments_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.student_achievements
    ADD CONSTRAINT student_achievements_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.student_achievements
    ADD CONSTRAINT student_achievements_institute_id_student_id_achievement_id_key UNIQUE (institute_id, student_id, achievement_id);

ALTER TABLE ONLY public.student_class_assignments
    ADD CONSTRAINT student_class_assignments_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.student_fee_invoices
    ADD CONSTRAINT student_fee_invoices_payment_token_key UNIQUE (payment_token);

ALTER TABLE ONLY public.student_fee_invoices
    ADD CONSTRAINT student_fee_invoices_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.student_fee_payments
    ADD CONSTRAINT student_fee_payments_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.student_fee_structures
    ADD CONSTRAINT student_fee_structures_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.subjects
    ADD CONSTRAINT subjects_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.subscription_events
    ADD CONSTRAINT subscription_events_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.subscription_features
    ADD CONSTRAINT subscription_features_pkey PRIMARY KEY (feature_key);

ALTER TABLE ONLY public.subscription_invoices
    ADD CONSTRAINT subscription_invoices_invoice_number_key UNIQUE (invoice_number);

ALTER TABLE ONLY public.subscription_invoices
    ADD CONSTRAINT subscription_invoices_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.subscription_payments
    ADD CONSTRAINT subscription_payments_idempotency_key_key UNIQUE (idempotency_key);

ALTER TABLE ONLY public.subscription_payments
    ADD CONSTRAINT subscription_payments_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.subscription_plan_features
    ADD CONSTRAINT subscription_plan_features_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.subscription_plan_features
    ADD CONSTRAINT subscription_plan_features_plan_id_feature_key_key UNIQUE (plan_id, feature_key);

ALTER TABLE ONLY public.subscription_plans
    ADD CONSTRAINT subscription_plans_code_key UNIQUE (code);

ALTER TABLE ONLY public.subscription_plans
    ADD CONSTRAINT subscription_plans_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.support_access_approvals
    ADD CONSTRAINT support_access_approvals_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.support_access_approvals
    ADD CONSTRAINT support_access_approvals_session_id_key UNIQUE (session_id);

ALTER TABLE ONLY public.support_permission_definitions
    ADD CONSTRAINT support_permission_definitions_pkey PRIMARY KEY (permission_key);

ALTER TABLE ONLY public.support_session_events
    ADD CONSTRAINT support_session_events_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.support_session_permissions
    ADD CONSTRAINT support_session_permissions_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.support_session_permissions
    ADD CONSTRAINT support_session_permissions_session_id_permission_key_key UNIQUE (session_id, permission_key);

ALTER TABLE ONLY public.support_sessions
    ADD CONSTRAINT support_sessions_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.support_sessions
    ADD CONSTRAINT support_sessions_session_code_key UNIQUE (session_code);

ALTER TABLE ONLY public.support_tickets
    ADD CONSTRAINT support_tickets_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.support_tickets
    ADD CONSTRAINT support_tickets_ticket_number_key UNIQUE (ticket_number);

ALTER TABLE ONLY public.system_config
    ADD CONSTRAINT system_config_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.system_configurations
    ADD CONSTRAINT system_configurations_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.team_xp_profiles
    ADD CONSTRAINT team_xp_profiles_pkey PRIMARY KEY (user_id);

ALTER TABLE ONLY public.thread_participants
    ADD CONSTRAINT thread_participants_pkey PRIMARY KEY (thread_id, user_id);

ALTER TABLE ONLY public.ticket_messages
    ADD CONSTRAINT ticket_messages_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.timetable
    ADD CONSTRAINT timetable_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.transport_route_stops
    ADD CONSTRAINT transport_route_stops_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.transport_routes
    ADD CONSTRAINT transport_routes_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.transport_routes
    ADD CONSTRAINT transport_routes_institute_id_route_code_key UNIQUE (institute_id, route_code);

ALTER TABLE ONLY public.attendance_daily_records
    ADD CONSTRAINT uq_attendance_daily_student_date UNIQUE (institute_id, student_id, attendance_date);

ALTER TABLE ONLY public.attendance_staff_records
    ADD CONSTRAINT uq_attendance_staff_employee_date UNIQUE (institute_id, employee_id, attendance_date);

ALTER TABLE ONLY public.communication_queue_batches
    ADD CONSTRAINT uq_comm_batch_code UNIQUE (institute_id, batch_code);

ALTER TABLE ONLY public.communication_delivery_rules
    ADD CONSTRAINT uq_comm_delivery_rule UNIQUE (institute_id, message_type, channel);

ALTER TABLE ONLY public.communication_rate_limit_windows
    ADD CONSTRAINT uq_comm_rate_window UNIQUE (institute_id, channel, message_type, window_key);

ALTER TABLE ONLY public.communication_schedules
    ADD CONSTRAINT uq_comm_schedule_code UNIQUE (institute_id, schedule_code);

ALTER TABLE ONLY public.communication_templates
    ADD CONSTRAINT uq_comm_template_code UNIQUE (institute_id, template_code, channel);

ALTER TABLE ONLY public.contact_department_mappings
    ADD CONSTRAINT uq_contact_dept_cat_institute UNIQUE (institute_id, category_code, department_code);

ALTER TABLE ONLY public.contact_page_configs
    ADD CONSTRAINT uq_contact_page_configs_institute UNIQUE (institute_id);

ALTER TABLE ONLY public.devices
    ADD CONSTRAINT uq_devices_institute_code UNIQUE (institute_id, device_code);

ALTER TABLE ONLY public.document_favorites
    ADD CONSTRAINT uq_document_favorite UNIQUE (user_id, document_id);

ALTER TABLE ONLY public.document_recent_activity
    ADD CONSTRAINT uq_document_recent UNIQUE (user_id, document_id);

ALTER TABLE ONLY public.hr_document_categories
    ADD CONSTRAINT uq_hr_cat_institute_code UNIQUE (institute_id, code);

ALTER TABLE ONLY public.hr_document_versions
    ADD CONSTRAINT uq_hr_doc_version UNIQUE (document_id, version_number);

ALTER TABLE ONLY public.hr_policies
    ADD CONSTRAINT uq_hr_policy_institute_code UNIQUE (institute_id, policy_code);

ALTER TABLE ONLY public.hr_policy_versions
    ADD CONSTRAINT uq_hr_policy_version UNIQUE (policy_id, version_number);

ALTER TABLE ONLY public.hr_document_templates
    ADD CONSTRAINT uq_hr_template_institute_code UNIQUE (institute_id, template_code);

ALTER TABLE ONLY public.hr_training_categories
    ADD CONSTRAINT uq_hr_training_category UNIQUE (institute_id, code);

ALTER TABLE ONLY public.hr_training_certificates
    ADD CONSTRAINT uq_hr_training_cert_num UNIQUE (institute_id, certificate_number);

ALTER TABLE ONLY public.hr_training_enrollments
    ADD CONSTRAINT uq_hr_training_enrollment UNIQUE (program_id, employee_id);

ALTER TABLE ONLY public.hr_training_programs
    ADD CONSTRAINT uq_hr_training_program_code UNIQUE (institute_id, program_code);

ALTER TABLE ONLY public.hr_training_attendance
    ADD CONSTRAINT uq_hr_training_session_attendance UNIQUE (session_id, employee_id);

ALTER TABLE ONLY public.live_chat_automation_logs
    ADD CONSTRAINT uq_lc_auto_exec_key UNIQUE (conversation_id, execution_key);

ALTER TABLE ONLY public.live_chat_configs
    ADD CONSTRAINT uq_lc_configs_institute UNIQUE (institute_id);

ALTER TABLE ONLY public.live_chat_team_members
    ADD CONSTRAINT uq_lc_team_member UNIQUE (team_id, profile_id);

ALTER TABLE ONLY public.live_chat_teams
    ADD CONSTRAINT uq_lc_team_institute_name UNIQUE (institute_id, team_name);

ALTER TABLE ONLY public.leave_types
    ADD CONSTRAINT uq_leave_type_institute_code UNIQUE (institute_id, code);

ALTER TABLE ONLY public.lookup_usage_registry
    ADD CONSTRAINT uq_lookup_usage UNIQUE (institute_id, lookup_key_id, lookup_value_id, module_name, table_name);

ALTER TABLE ONLY public.notice_recipients
    ADD CONSTRAINT uq_notice_recipient UNIQUE (notice_id, user_id);

ALTER TABLE ONLY public.hr_policy_acknowledgements
    ADD CONSTRAINT uq_policy_version_user_ack UNIQUE (policy_id, version_number, user_id);

ALTER TABLE ONLY public.recruitment_applications
    ADD CONSTRAINT uq_recruitment_application_per_candidate_job UNIQUE (institute_id, candidate_id, job_id);

ALTER TABLE ONLY public.recruitment_candidates
    ADD CONSTRAINT uq_recruitment_candidates_code UNIQUE (institute_id, candidate_code);

ALTER TABLE ONLY public.recruitment_interview_feedback
    ADD CONSTRAINT uq_recruitment_feedback_per_interviewer UNIQUE (interview_id, interviewer_id);

ALTER TABLE ONLY public.recruitment_jobs
    ADD CONSTRAINT uq_recruitment_jobs_code UNIQUE (institute_id, job_code);

ALTER TABLE ONLY public.recruitment_interview_panel
    ADD CONSTRAINT uq_recruitment_panel_member UNIQUE (interview_id, interviewer_id);

ALTER TABLE ONLY public.notice_categories
    ADD CONSTRAINT uq_institute_category_code UNIQUE (institute_id, code);

ALTER TABLE ONLY public.institute_integration_connectors
    ADD CONSTRAINT uq_institute_integration_connector UNIQUE (institute_id, connector_code);

ALTER TABLE ONLY public.sms_gateway_sims
    ADD CONSTRAINT uq_sms_sim_device_sub UNIQUE (device_id, subscription_id);

ALTER TABLE ONLY public.sprint_members
    ADD CONSTRAINT uq_sprint_member UNIQUE (sprint_id, user_id);

ALTER TABLE ONLY public.sprint_retrospectives
    ADD CONSTRAINT uq_sprint_retro UNIQUE (sprint_id);

ALTER TABLE ONLY public.sprint_retrospective_entry_votes
    ADD CONSTRAINT uq_sprint_retro_entry_vote UNIQUE (entry_id, user_id);

ALTER TABLE ONLY public.sprint_retrospective_participants
    ADD CONSTRAINT uq_sprint_retro_participant UNIQUE (retrospective_id, user_id);

ALTER TABLE ONLY public.sprint_member_capacities
    ADD CONSTRAINT uq_sprint_team_member_cap UNIQUE (sprint_id, team_id, user_id);

ALTER TABLE ONLY public.work_boards
    ADD CONSTRAINT uq_work_boards_institute_code UNIQUE (institute_id, code);

ALTER TABLE ONLY public.work_homework_submissions
    ADD CONSTRAINT uq_work_homework_submission UNIQUE (work_item_id, student_id);

ALTER TABLE ONLY public.work_item_assignees
    ADD CONSTRAINT uq_work_item_assignees UNIQUE (work_item_id, user_id, role_type);

ALTER TABLE ONLY public.work_item_dependencies
    ADD CONSTRAINT uq_work_item_dependency UNIQUE (work_item_id, depends_on_item_id, dependency_type);

ALTER TABLE ONLY public.work_item_labels
    ADD CONSTRAINT uq_work_item_labels UNIQUE (work_item_id, label);

ALTER TABLE ONLY public.work_items
    ADD CONSTRAINT uq_work_items_institute_item_number UNIQUE (institute_id, item_number);

ALTER TABLE ONLY public.work_sprint_daily_snapshots
    ADD CONSTRAINT uq_work_sprint_daily UNIQUE (sprint_id, snapshot_date);

ALTER TABLE ONLY public.work_teams
    ADD CONSTRAINT uq_work_team UNIQUE (institute_id, name);

ALTER TABLE ONLY public.work_team_members
    ADD CONSTRAINT uq_work_team_member UNIQUE (team_id, user_id);

ALTER TABLE ONLY public.user_active_sessions
    ADD CONSTRAINT user_active_sessions_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.user_documents
    ADD CONSTRAINT user_documents_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.user_settings
    ADD CONSTRAINT user_settings_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.user_settings
    ADD CONSTRAINT user_settings_user_id_key UNIQUE (user_id);

ALTER TABLE ONLY public.vault_secret_metadata
    ADD CONSTRAINT vault_secret_metadata_pkey PRIMARY KEY (secret_id);

ALTER TABLE ONLY public.vault_secret_versions
    ADD CONSTRAINT vault_secret_versions_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.vehicle_categories
    ADD CONSTRAINT vehicle_categories_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.vehicle_trips
    ADD CONSTRAINT vehicle_trips_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.vehicles
    ADD CONSTRAINT vehicles_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.vehicles
    ADD CONSTRAINT vehicles_institute_id_vehicle_no_key UNIQUE (institute_id, vehicle_no);

ALTER TABLE ONLY public.visitor_visits
    ADD CONSTRAINT visitor_visits_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.work_boards
    ADD CONSTRAINT work_boards_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.work_homework_submissions
    ADD CONSTRAINT work_homework_submissions_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.work_item_activity_logs
    ADD CONSTRAINT work_item_activity_logs_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.work_item_assignees
    ADD CONSTRAINT work_item_assignees_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.work_item_attachments
    ADD CONSTRAINT work_item_attachments_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.work_item_checklists
    ADD CONSTRAINT work_item_checklists_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.work_item_comments
    ADD CONSTRAINT work_item_comments_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.work_item_dependencies
    ADD CONSTRAINT work_item_dependencies_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.work_item_labels
    ADD CONSTRAINT work_item_labels_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.work_items
    ADD CONSTRAINT work_items_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.work_sprint_daily_snapshots
    ADD CONSTRAINT work_sprint_daily_snapshots_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.work_sprints
    ADD CONSTRAINT work_sprints_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.work_team_activities
    ADD CONSTRAINT work_team_activities_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.work_team_members
    ADD CONSTRAINT work_team_members_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.work_teams
    ADD CONSTRAINT work_teams_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.xp_appeals
    ADD CONSTRAINT xp_appeals_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.xp_approval_records
    ADD CONSTRAINT xp_approval_records_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.xp_competition_participants
    ADD CONSTRAINT xp_competition_participants_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.xp_competition_submissions
    ADD CONSTRAINT xp_competition_submissions_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.xp_competition_team_members
    ADD CONSTRAINT xp_competition_team_members_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.xp_competition_team_members
    ADD CONSTRAINT xp_competition_team_members_team_id_participant_id_key UNIQUE (team_id, participant_id);

ALTER TABLE ONLY public.xp_competition_teams
    ADD CONSTRAINT xp_competition_teams_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.xp_competitions
    ADD CONSTRAINT xp_competitions_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.xp_goal_assignments
    ADD CONSTRAINT xp_goal_assignments_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.xp_goal_comments
    ADD CONSTRAINT xp_goal_comments_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.xp_goal_key_results
    ADD CONSTRAINT xp_goal_key_results_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.xp_goal_milestones
    ADD CONSTRAINT xp_goal_milestones_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.xp_goal_progress_updates
    ADD CONSTRAINT xp_goal_progress_updates_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.xp_goals
    ADD CONSTRAINT xp_goals_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.xp_leaderboard_snapshots
    ADD CONSTRAINT xp_leaderboard_snapshots_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.xp_levels
    ADD CONSTRAINT xp_levels_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.xp_levels
    ADD CONSTRAINT xp_levels_institute_id_recipient_type_code_level_number_key UNIQUE (institute_id, recipient_type_code, level_number);

ALTER TABLE ONLY public.xp_module_settings
    ADD CONSTRAINT xp_module_settings_pkey PRIMARY KEY (institute_id);

ALTER TABLE ONLY public.xp_reward_redemptions
    ADD CONSTRAINT xp_reward_redemptions_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.xp_rewards
    ADD CONSTRAINT xp_rewards_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.xp_rules
    ADD CONSTRAINT xp_rules_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.xp_rules
    ADD CONSTRAINT xp_rules_institute_id_rule_code_key UNIQUE (institute_id, rule_code);

ALTER TABLE ONLY public.xp_transactions
    ADD CONSTRAINT xp_transactions_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.academic_classes
    ADD CONSTRAINT academic_classes_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.academic_classes
    ADD CONSTRAINT academic_classes_deleted_by_fkey FOREIGN KEY (deleted_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.academic_classes
    ADD CONSTRAINT academic_classes_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.academic_classes
    ADD CONSTRAINT academic_classes_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.academic_sections
    ADD CONSTRAINT academic_sections_class_id_fkey FOREIGN KEY (class_id) REFERENCES public.academic_classes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.academic_sections
    ADD CONSTRAINT academic_sections_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.academic_sections
    ADD CONSTRAINT academic_sections_deleted_by_fkey FOREIGN KEY (deleted_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.academic_sections
    ADD CONSTRAINT academic_sections_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.academic_sections
    ADD CONSTRAINT academic_sections_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.academic_subjects
    ADD CONSTRAINT academic_subjects_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.academic_subjects
    ADD CONSTRAINT academic_subjects_deleted_by_fkey FOREIGN KEY (deleted_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.academic_subjects
    ADD CONSTRAINT academic_subjects_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.academic_subjects
    ADD CONSTRAINT academic_subjects_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.achievements
    ADD CONSTRAINT achievements_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.achievements
    ADD CONSTRAINT achievements_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id);

ALTER TABLE ONLY public.achievements
    ADD CONSTRAINT achievements_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.agreement_acceptances
    ADD CONSTRAINT agreement_acceptances_agreement_id_fkey FOREIGN KEY (agreement_id) REFERENCES public.institute_agreements(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.agreement_acceptances
    ADD CONSTRAINT agreement_acceptances_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.agreement_acceptances
    ADD CONSTRAINT agreement_acceptances_version_id_fkey FOREIGN KEY (version_id) REFERENCES public.agreement_versions(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.agreement_versions
    ADD CONSTRAINT agreement_versions_agreement_id_fkey FOREIGN KEY (agreement_id) REFERENCES public.institute_agreements(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.agreement_versions
    ADD CONSTRAINT agreement_versions_published_by_fkey FOREIGN KEY (published_by) REFERENCES public.platform_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.ai_attachments
    ADD CONSTRAINT ai_attachments_message_id_fkey FOREIGN KEY (message_id) REFERENCES public.ai_chat_history(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.ai_attachments
    ADD CONSTRAINT ai_attachments_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.ai_attachments
    ADD CONSTRAINT ai_attachments_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.ai_chat_history
    ADD CONSTRAINT ai_chat_history_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.ai_chat_history
    ADD CONSTRAINT ai_chat_history_parent_message_id_fkey FOREIGN KEY (parent_message_id) REFERENCES public.ai_chat_history(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.ai_chat_history
    ADD CONSTRAINT ai_chat_history_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id);

ALTER TABLE ONLY public.ai_chat_history
    ADD CONSTRAINT ai_chat_history_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.ai_chat_history
    ADD CONSTRAINT ai_chat_history_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.ai_chat_messages
    ADD CONSTRAINT ai_chat_messages_session_id_fkey FOREIGN KEY (session_id) REFERENCES public.ai_chat_sessions(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.ai_chat_sessions
    ADD CONSTRAINT ai_chat_sessions_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.master_users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.ai_conversations
    ADD CONSTRAINT ai_conversations_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.ai_conversations
    ADD CONSTRAINT ai_conversations_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.ai_feedback
    ADD CONSTRAINT ai_feedback_message_id_fkey FOREIGN KEY (message_id) REFERENCES public.ai_chat_history(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.ai_feedback
    ADD CONSTRAINT ai_feedback_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.ai_feedback
    ADD CONSTRAINT ai_feedback_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.ai_insights
    ADD CONSTRAINT ai_insights_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.ai_insights
    ADD CONSTRAINT ai_insights_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.ai_insights
    ADD CONSTRAINT ai_insights_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.ai_predictions
    ADD CONSTRAINT ai_predictions_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.ai_predictions
    ADD CONSTRAINT ai_predictions_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.ai_predictions
    ADD CONSTRAINT ai_predictions_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.ai_provider_configs
    ADD CONSTRAINT ai_provider_configs_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.ai_recommendations
    ADD CONSTRAINT ai_recommendations_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.ai_recommendations
    ADD CONSTRAINT ai_recommendations_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.ai_recommendations
    ADD CONSTRAINT ai_recommendations_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.ai_usage_logs
    ADD CONSTRAINT ai_usage_logs_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.ai_usage_logs
    ADD CONSTRAINT ai_usage_logs_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.api_gateway_configs
    ADD CONSTRAINT api_gateway_configs_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.api_gateway_configs
    ADD CONSTRAINT api_gateway_configs_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.api_request_logs
    ADD CONSTRAINT api_request_logs_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.api_request_logs
    ADD CONSTRAINT api_request_logs_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.app_roles
    ADD CONSTRAINT app_roles_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.app_roles
    ADD CONSTRAINT app_roles_parent_role_id_fkey FOREIGN KEY (parent_role_id) REFERENCES public.app_roles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.app_roles
    ADD CONSTRAINT app_roles_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.app_roles
    ADD CONSTRAINT app_roles_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.attendance
    ADD CONSTRAINT attendance_corrected_by_fkey FOREIGN KEY (corrected_by) REFERENCES public.profiles(id);

ALTER TABLE ONLY public.attendance
    ADD CONSTRAINT attendance_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.attendance_daily_records
    ADD CONSTRAINT attendance_daily_records_class_id_fkey FOREIGN KEY (class_id) REFERENCES public.academic_classes(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.attendance_daily_records
    ADD CONSTRAINT attendance_daily_records_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.attendance_daily_records
    ADD CONSTRAINT attendance_daily_records_locked_by_fkey FOREIGN KEY (locked_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.attendance_daily_records
    ADD CONSTRAINT attendance_daily_records_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.attendance_daily_records
    ADD CONSTRAINT attendance_daily_records_section_id_fkey FOREIGN KEY (section_id) REFERENCES public.academic_sections(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.attendance_daily_records
    ADD CONSTRAINT attendance_daily_records_student_id_fkey FOREIGN KEY (student_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.attendance_daily_records
    ADD CONSTRAINT attendance_daily_records_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.attendance
    ADD CONSTRAINT attendance_marked_by_fkey FOREIGN KEY (marked_by) REFERENCES public.profiles(id);

ALTER TABLE ONLY public.attendance
    ADD CONSTRAINT attendance_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id);

ALTER TABLE ONLY public.attendance_staff_records
    ADD CONSTRAINT attendance_staff_records_approved_by_fkey FOREIGN KEY (approved_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.attendance_staff_records
    ADD CONSTRAINT attendance_staff_records_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.attendance_staff_records
    ADD CONSTRAINT attendance_staff_records_employee_id_fkey FOREIGN KEY (employee_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.attendance_staff_records
    ADD CONSTRAINT attendance_staff_records_manager_id_fkey FOREIGN KEY (manager_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.attendance_staff_records
    ADD CONSTRAINT attendance_staff_records_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.attendance_staff_records
    ADD CONSTRAINT attendance_staff_records_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.attendance
    ADD CONSTRAINT attendance_student_id_fkey FOREIGN KEY (student_id) REFERENCES public.profiles(id);

ALTER TABLE ONLY public.attendance
    ADD CONSTRAINT attendance_subject_id_fkey FOREIGN KEY (subject_id) REFERENCES public.subjects(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.attendance
    ADD CONSTRAINT attendance_teacher_id_fkey FOREIGN KEY (teacher_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.attendance
    ADD CONSTRAINT attendance_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.audit_logs
    ADD CONSTRAINT audit_logs_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.audit_logs
    ADD CONSTRAINT audit_logs_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.audit_logs
    ADD CONSTRAINT audit_logs_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.audit_logs
    ADD CONSTRAINT audit_logs_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.backup_records
    ADD CONSTRAINT backup_records_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.backup_records
    ADD CONSTRAINT backup_records_triggered_by_fkey FOREIGN KEY (triggered_by) REFERENCES public.platform_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.backup_records
    ADD CONSTRAINT backup_records_verified_by_fkey FOREIGN KEY (verified_by) REFERENCES public.platform_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.blocked_users
    ADD CONSTRAINT blocked_users_blocked_id_fkey FOREIGN KEY (blocked_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.blocked_users
    ADD CONSTRAINT blocked_users_blocker_id_fkey FOREIGN KEY (blocker_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.blocked_users
    ADD CONSTRAINT blocked_users_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.blocked_users
    ADD CONSTRAINT blocked_users_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.blocked_users
    ADD CONSTRAINT blocked_users_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.buildings
    ADD CONSTRAINT buildings_campus_id_fkey FOREIGN KEY (campus_id) REFERENCES public.campuses(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.buildings
    ADD CONSTRAINT buildings_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.buildings
    ADD CONSTRAINT buildings_deleted_by_fkey FOREIGN KEY (deleted_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.buildings
    ADD CONSTRAINT buildings_manager_user_id_fkey FOREIGN KEY (manager_user_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.buildings
    ADD CONSTRAINT buildings_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.buildings
    ADD CONSTRAINT buildings_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.calendar_events
    ADD CONSTRAINT calendar_events_organizer_id_fkey FOREIGN KEY (organizer_id) REFERENCES public.master_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.calendar_events
    ADD CONSTRAINT calendar_events_partner_id_fkey FOREIGN KEY (partner_id) REFERENCES public.master_partners(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.calendar_members
    ADD CONSTRAINT calendar_members_calendar_id_fkey FOREIGN KEY (calendar_id) REFERENCES public.calendars(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.calendar_members
    ADD CONSTRAINT calendar_members_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.calendar_resources
    ADD CONSTRAINT calendar_resources_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.calendars
    ADD CONSTRAINT calendars_owner_id_fkey FOREIGN KEY (owner_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.calendars
    ADD CONSTRAINT calendars_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.call_sessions
    ADD CONSTRAINT call_sessions_callee_id_fkey FOREIGN KEY (callee_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.call_sessions
    ADD CONSTRAINT call_sessions_caller_id_fkey FOREIGN KEY (caller_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.call_sessions
    ADD CONSTRAINT call_sessions_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.call_sessions
    ADD CONSTRAINT call_sessions_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.call_sessions
    ADD CONSTRAINT call_sessions_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.campuses
    ADD CONSTRAINT campuses_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.campuses
    ADD CONSTRAINT campuses_deleted_by_fkey FOREIGN KEY (deleted_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.campuses
    ADD CONSTRAINT campuses_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.campuses
    ADD CONSTRAINT campuses_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.categories
    ADD CONSTRAINT categories_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.class_subject_assignments
    ADD CONSTRAINT class_subject_assignments_class_id_fkey FOREIGN KEY (class_id) REFERENCES public.academic_classes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.class_subject_assignments
    ADD CONSTRAINT class_subject_assignments_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.class_subject_assignments
    ADD CONSTRAINT class_subject_assignments_section_id_fkey FOREIGN KEY (section_id) REFERENCES public.academic_sections(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.class_subject_assignments
    ADD CONSTRAINT class_subject_assignments_subject_id_fkey FOREIGN KEY (subject_id) REFERENCES public.academic_subjects(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.class_teacher_assignments
    ADD CONSTRAINT class_teacher_assignments_class_id_fkey FOREIGN KEY (class_id) REFERENCES public.academic_classes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.class_teacher_assignments
    ADD CONSTRAINT class_teacher_assignments_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.class_teacher_assignments
    ADD CONSTRAINT class_teacher_assignments_section_id_fkey FOREIGN KEY (section_id) REFERENCES public.academic_sections(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.class_teacher_assignments
    ADD CONSTRAINT class_teacher_assignments_teacher_id_fkey FOREIGN KEY (teacher_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.communication_channel_configs
    ADD CONSTRAINT communication_channel_configs_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.communication_channel_configs
    ADD CONSTRAINT communication_channel_configs_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.communication_delivery_events
    ADD CONSTRAINT communication_delivery_events_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.communication_delivery_events
    ADD CONSTRAINT communication_delivery_events_queue_id_fkey FOREIGN KEY (queue_id) REFERENCES public.communication_message_queue(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.communication_delivery_events
    ADD CONSTRAINT communication_delivery_events_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.communication_delivery_rules
    ADD CONSTRAINT communication_delivery_rules_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.communication_delivery_rules
    ADD CONSTRAINT communication_delivery_rules_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.communication_message_attempts
    ADD CONSTRAINT communication_message_attempts_queue_id_fkey FOREIGN KEY (queue_id) REFERENCES public.communication_message_queue(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.communication_message_attempts
    ADD CONSTRAINT communication_message_attempts_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.communication_message_queue
    ADD CONSTRAINT communication_message_queue_approved_by_fkey FOREIGN KEY (approved_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.communication_message_queue
    ADD CONSTRAINT communication_message_queue_batch_id_fkey FOREIGN KEY (batch_id) REFERENCES public.communication_queue_batches(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.communication_message_queue
    ADD CONSTRAINT communication_message_queue_campus_id_fkey FOREIGN KEY (campus_id) REFERENCES public.campuses(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.communication_message_queue
    ADD CONSTRAINT communication_message_queue_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.communication_message_queue
    ADD CONSTRAINT communication_message_queue_recipient_user_id_fkey FOREIGN KEY (recipient_user_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.communication_message_queue
    ADD CONSTRAINT communication_message_queue_schedule_id_fkey FOREIGN KEY (schedule_id) REFERENCES public.communication_schedules(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.communication_message_queue
    ADD CONSTRAINT communication_message_queue_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.communication_message_queue
    ADD CONSTRAINT communication_message_queue_template_id_fkey FOREIGN KEY (template_id) REFERENCES public.communication_templates(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.communication_queue_batches
    ADD CONSTRAINT communication_queue_batches_campus_id_fkey FOREIGN KEY (campus_id) REFERENCES public.campuses(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.communication_queue_batches
    ADD CONSTRAINT communication_queue_batches_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.communication_queue_batches
    ADD CONSTRAINT communication_queue_batches_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.communication_rate_limit_windows
    ADD CONSTRAINT communication_rate_limit_windows_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.communication_schedules
    ADD CONSTRAINT communication_schedules_campus_id_fkey FOREIGN KEY (campus_id) REFERENCES public.campuses(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.communication_schedules
    ADD CONSTRAINT communication_schedules_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.communication_schedules
    ADD CONSTRAINT communication_schedules_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.communication_schedules
    ADD CONSTRAINT communication_schedules_template_id_fkey FOREIGN KEY (template_id) REFERENCES public.communication_templates(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.communication_templates
    ADD CONSTRAINT communication_templates_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.communication_templates
    ADD CONSTRAINT communication_templates_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.contact_assignment_history
    ADD CONSTRAINT contact_assignment_history_assigned_by_fkey FOREIGN KEY (assigned_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.contact_assignment_history
    ADD CONSTRAINT contact_assignment_history_new_assigned_to_fkey FOREIGN KEY (new_assigned_to) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.contact_assignment_history
    ADD CONSTRAINT contact_assignment_history_previous_assigned_to_fkey FOREIGN KEY (previous_assigned_to) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.contact_assignment_history
    ADD CONSTRAINT contact_assignment_history_query_id_fkey FOREIGN KEY (query_id) REFERENCES public.contact_queries(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.contact_assignment_history
    ADD CONSTRAINT contact_assignment_history_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.contact_automation_rules
    ADD CONSTRAINT contact_automation_rules_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.contact_automation_rules
    ADD CONSTRAINT contact_automation_rules_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.contact_automation_rules
    ADD CONSTRAINT contact_automation_rules_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.contact_department_mappings
    ADD CONSTRAINT contact_department_mappings_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.contact_department_mappings
    ADD CONSTRAINT contact_department_mappings_head_profile_id_fkey FOREIGN KEY (head_profile_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.contact_department_mappings
    ADD CONSTRAINT contact_department_mappings_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.contact_department_mappings
    ADD CONSTRAINT contact_department_mappings_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.contact_enquiry_attachments
    ADD CONSTRAINT contact_enquiry_attachments_message_id_fkey FOREIGN KEY (message_id) REFERENCES public.contact_enquiry_messages(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.contact_enquiry_attachments
    ADD CONSTRAINT contact_enquiry_attachments_query_id_fkey FOREIGN KEY (query_id) REFERENCES public.contact_queries(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.contact_enquiry_attachments
    ADD CONSTRAINT contact_enquiry_attachments_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.contact_enquiry_attachments
    ADD CONSTRAINT contact_enquiry_attachments_uploaded_by_fkey FOREIGN KEY (uploaded_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.contact_enquiry_messages
    ADD CONSTRAINT contact_enquiry_messages_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.contact_enquiry_messages
    ADD CONSTRAINT contact_enquiry_messages_mq_message_id_fkey FOREIGN KEY (mq_message_id) REFERENCES public.communication_message_queue(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.contact_enquiry_messages
    ADD CONSTRAINT contact_enquiry_messages_query_id_fkey FOREIGN KEY (query_id) REFERENCES public.contact_queries(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.contact_enquiry_messages
    ADD CONSTRAINT contact_enquiry_messages_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.contact_enquiry_messages
    ADD CONSTRAINT contact_enquiry_messages_sender_profile_id_fkey FOREIGN KEY (sender_profile_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.contact_enquiry_messages
    ADD CONSTRAINT contact_enquiry_messages_template_id_fkey FOREIGN KEY (template_id) REFERENCES public.communication_templates(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.contact_enquiry_messages
    ADD CONSTRAINT contact_enquiry_messages_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.contact_page_configs
    ADD CONSTRAINT contact_page_configs_published_by_fkey FOREIGN KEY (published_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.contact_page_configs
    ADD CONSTRAINT contact_page_configs_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.contact_page_configs
    ADD CONSTRAINT contact_page_configs_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.contact_queries
    ADD CONSTRAINT contact_queries_assigned_by_fkey FOREIGN KEY (assigned_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.contact_queries
    ADD CONSTRAINT contact_queries_assigned_to_fkey FOREIGN KEY (assigned_to) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.contact_queries
    ADD CONSTRAINT contact_queries_campus_id_fkey FOREIGN KEY (campus_id) REFERENCES public.campuses(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.contact_queries
    ADD CONSTRAINT contact_queries_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.contact_queries
    ADD CONSTRAINT contact_queries_duplicate_of_id_fkey FOREIGN KEY (duplicate_of_id) REFERENCES public.contact_queries(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.contact_queries
    ADD CONSTRAINT contact_queries_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.contact_queries
    ADD CONSTRAINT contact_queries_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.contact_saved_views
    ADD CONSTRAINT contact_saved_views_owner_profile_id_fkey FOREIGN KEY (owner_profile_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.contact_saved_views
    ADD CONSTRAINT contact_saved_views_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.contact_sla_policies
    ADD CONSTRAINT contact_sla_policies_campus_id_fkey FOREIGN KEY (campus_id) REFERENCES public.campuses(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.contact_sla_policies
    ADD CONSTRAINT contact_sla_policies_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.contact_sla_policies
    ADD CONSTRAINT contact_sla_policies_escalation_target_profile_id_fkey FOREIGN KEY (escalation_target_profile_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.contact_sla_policies
    ADD CONSTRAINT contact_sla_policies_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.contact_sla_policies
    ADD CONSTRAINT contact_sla_policies_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.contact_tracking_otps
    ADD CONSTRAINT contact_tracking_otps_query_id_fkey FOREIGN KEY (query_id) REFERENCES public.contact_queries(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.courses
    ADD CONSTRAINT courses_academic_subject_id_fkey FOREIGN KEY (academic_subject_id) REFERENCES public.academic_subjects(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.courses
    ADD CONSTRAINT courses_approved_by_fkey FOREIGN KEY (approved_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.courses
    ADD CONSTRAINT courses_class_id_fkey FOREIGN KEY (class_id) REFERENCES public.academic_classes(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.courses
    ADD CONSTRAINT courses_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.courses
    ADD CONSTRAINT courses_deleted_by_fkey FOREIGN KEY (deleted_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.courses
    ADD CONSTRAINT courses_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id);

ALTER TABLE ONLY public.courses
    ADD CONSTRAINT courses_section_id_fkey FOREIGN KEY (section_id) REFERENCES public.academic_sections(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.courses
    ADD CONSTRAINT courses_subject_id_fkey FOREIGN KEY (subject_id) REFERENCES public.subjects(id);

ALTER TABLE ONLY public.courses
    ADD CONSTRAINT courses_teacher_id_fkey FOREIGN KEY (teacher_id) REFERENCES public.profiles(id);

ALTER TABLE ONLY public.courses
    ADD CONSTRAINT courses_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.data_access_requests
    ADD CONSTRAINT data_access_requests_assigned_to_fkey FOREIGN KEY (assigned_to) REFERENCES public.platform_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.data_access_requests
    ADD CONSTRAINT data_access_requests_handled_by_fkey FOREIGN KEY (handled_by) REFERENCES public.platform_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.data_access_requests
    ADD CONSTRAINT data_access_requests_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.data_breach_incidents
    ADD CONSTRAINT data_breach_incidents_assigned_to_fkey FOREIGN KEY (assigned_to) REFERENCES public.platform_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.data_breach_incidents
    ADD CONSTRAINT data_breach_incidents_reported_by_fkey FOREIGN KEY (reported_by) REFERENCES public.platform_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.data_deletion_requests
    ADD CONSTRAINT data_deletion_requests_approved_by_fkey FOREIGN KEY (approved_by) REFERENCES public.platform_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.data_deletion_requests
    ADD CONSTRAINT data_deletion_requests_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.data_retention_policies
    ADD CONSTRAINT data_retention_policies_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.platform_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.devices
    ADD CONSTRAINT devices_building_id_fkey FOREIGN KEY (building_id) REFERENCES public.buildings(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.devices
    ADD CONSTRAINT devices_room_id_fkey FOREIGN KEY (room_id) REFERENCES public.rooms(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.devices
    ADD CONSTRAINT devices_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.direct_messages
    ADD CONSTRAINT direct_messages_sender_id_fkey FOREIGN KEY (sender_id) REFERENCES public.master_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.direct_messages
    ADD CONSTRAINT direct_messages_thread_id_fkey FOREIGN KEY (thread_id) REFERENCES public.message_threads(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.document_activity_logs
    ADD CONSTRAINT document_activity_logs_document_id_fkey FOREIGN KEY (document_id) REFERENCES public.user_documents(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.document_activity_logs
    ADD CONSTRAINT document_activity_logs_folder_id_fkey FOREIGN KEY (folder_id) REFERENCES public.document_folders(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.document_activity_logs
    ADD CONSTRAINT document_activity_logs_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.document_approvals
    ADD CONSTRAINT document_approvals_approver_id_fkey FOREIGN KEY (approver_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.document_approvals
    ADD CONSTRAINT document_approvals_document_id_fkey FOREIGN KEY (document_id) REFERENCES public.user_documents(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.document_approvals
    ADD CONSTRAINT document_approvals_requester_id_fkey FOREIGN KEY (requester_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.document_favorites
    ADD CONSTRAINT document_favorites_document_id_fkey FOREIGN KEY (document_id) REFERENCES public.user_documents(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.document_favorites
    ADD CONSTRAINT document_favorites_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.document_folders
    ADD CONSTRAINT document_folders_parent_id_fkey FOREIGN KEY (parent_id) REFERENCES public.document_folders(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.document_recent_activity
    ADD CONSTRAINT document_recent_activity_document_id_fkey FOREIGN KEY (document_id) REFERENCES public.user_documents(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.document_recent_activity
    ADD CONSTRAINT document_recent_activity_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.document_requests
    ADD CONSTRAINT document_requests_assigned_to_id_fkey FOREIGN KEY (assigned_to_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.document_requests
    ADD CONSTRAINT document_requests_fulfilled_document_id_fkey FOREIGN KEY (fulfilled_document_id) REFERENCES public.user_documents(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.document_requests
    ADD CONSTRAINT document_requests_requester_id_fkey FOREIGN KEY (requester_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.document_shares
    ADD CONSTRAINT document_shares_document_id_fkey FOREIGN KEY (document_id) REFERENCES public.user_documents(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.document_shares
    ADD CONSTRAINT document_shares_folder_id_fkey FOREIGN KEY (folder_id) REFERENCES public.document_folders(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.document_shares
    ADD CONSTRAINT document_shares_shared_by_id_fkey FOREIGN KEY (shared_by_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.document_versions
    ADD CONSTRAINT document_versions_document_id_fkey FOREIGN KEY (document_id) REFERENCES public.user_documents(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.document_versions
    ADD CONSTRAINT document_versions_uploaded_by_id_fkey FOREIGN KEY (uploaded_by_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.documents
    ADD CONSTRAINT documents_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.documents
    ADD CONSTRAINT documents_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id);

ALTER TABLE ONLY public.documents
    ADD CONSTRAINT documents_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.documents
    ADD CONSTRAINT documents_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.drivers
    ADD CONSTRAINT drivers_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.drivers
    ADD CONSTRAINT drivers_profile_id_fkey FOREIGN KEY (profile_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.drivers
    ADD CONSTRAINT drivers_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.drivers
    ADD CONSTRAINT drivers_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.employee_onboarding
    ADD CONSTRAINT employee_onboarding_candidate_id_fkey FOREIGN KEY (candidate_id) REFERENCES public.recruitment_candidates(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.employee_onboarding
    ADD CONSTRAINT employee_onboarding_employee_profile_id_fkey FOREIGN KEY (employee_profile_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.employee_onboarding
    ADD CONSTRAINT employee_onboarding_hr_owner_id_fkey FOREIGN KEY (hr_owner_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.employee_onboarding
    ADD CONSTRAINT employee_onboarding_reporting_manager_id_fkey FOREIGN KEY (reporting_manager_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.employee_onboarding
    ADD CONSTRAINT employee_onboarding_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.encrypted_vault_secrets
    ADD CONSTRAINT encrypted_vault_secrets_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.master_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.events
    ADD CONSTRAINT events_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.events
    ADD CONSTRAINT events_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id);

ALTER TABLE ONLY public.events
    ADD CONSTRAINT events_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.exams
    ADD CONSTRAINT exams_archived_by_fkey FOREIGN KEY (archived_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.exams
    ADD CONSTRAINT exams_course_id_fkey FOREIGN KEY (course_id) REFERENCES public.courses(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.exams
    ADD CONSTRAINT exams_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.exams
    ADD CONSTRAINT exams_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id);

ALTER TABLE ONLY public.exams
    ADD CONSTRAINT exams_teacher_id_fkey FOREIGN KEY (teacher_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.exams
    ADD CONSTRAINT exams_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.fees
    ADD CONSTRAINT fees_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.fees
    ADD CONSTRAINT fees_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id);

ALTER TABLE ONLY public.fees
    ADD CONSTRAINT fees_student_id_fkey FOREIGN KEY (student_id) REFERENCES public.profiles(id);

ALTER TABLE ONLY public.fees
    ADD CONSTRAINT fees_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.group_members
    ADD CONSTRAINT group_members_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.group_members
    ADD CONSTRAINT group_members_group_id_fkey FOREIGN KEY (group_id) REFERENCES public.groups(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.group_members
    ADD CONSTRAINT group_members_member_id_fkey FOREIGN KEY (member_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.group_members
    ADD CONSTRAINT group_members_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.group_members
    ADD CONSTRAINT group_members_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.group_members
    ADD CONSTRAINT group_members_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.groups
    ADD CONSTRAINT groups_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.groups
    ADD CONSTRAINT groups_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.groups
    ADD CONSTRAINT groups_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.homework
    ADD CONSTRAINT homework_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.homework
    ADD CONSTRAINT homework_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id);

ALTER TABLE ONLY public.homework
    ADD CONSTRAINT homework_subject_id_fkey FOREIGN KEY (subject_id) REFERENCES public.subjects(id);

ALTER TABLE ONLY public.homework
    ADD CONSTRAINT homework_teacher_id_fkey FOREIGN KEY (teacher_id) REFERENCES public.profiles(id);

ALTER TABLE ONLY public.homework
    ADD CONSTRAINT homework_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.hr_document_access
    ADD CONSTRAINT hr_document_access_document_id_fkey FOREIGN KEY (document_id) REFERENCES public.hr_documents(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.hr_document_access
    ADD CONSTRAINT hr_document_access_granted_by_fkey FOREIGN KEY (granted_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.hr_document_access
    ADD CONSTRAINT hr_document_access_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.hr_document_activity
    ADD CONSTRAINT hr_document_activity_performed_by_fkey FOREIGN KEY (performed_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.hr_document_activity
    ADD CONSTRAINT hr_document_activity_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.hr_document_categories
    ADD CONSTRAINT hr_document_categories_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.hr_document_templates
    ADD CONSTRAINT hr_document_templates_category_id_fkey FOREIGN KEY (category_id) REFERENCES public.hr_document_categories(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.hr_document_templates
    ADD CONSTRAINT hr_document_templates_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.hr_document_templates
    ADD CONSTRAINT hr_document_templates_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.hr_document_templates
    ADD CONSTRAINT hr_document_templates_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.hr_document_versions
    ADD CONSTRAINT hr_document_versions_document_id_fkey FOREIGN KEY (document_id) REFERENCES public.hr_documents(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.hr_document_versions
    ADD CONSTRAINT hr_document_versions_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.hr_document_versions
    ADD CONSTRAINT hr_document_versions_uploaded_by_fkey FOREIGN KEY (uploaded_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.hr_documents
    ADD CONSTRAINT hr_documents_category_id_fkey FOREIGN KEY (category_id) REFERENCES public.hr_document_categories(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.hr_documents
    ADD CONSTRAINT hr_documents_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.hr_documents
    ADD CONSTRAINT hr_documents_linked_employee_id_fkey FOREIGN KEY (linked_employee_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.hr_documents
    ADD CONSTRAINT hr_documents_linked_policy_id_fkey FOREIGN KEY (linked_policy_id) REFERENCES public.hr_policies(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.hr_documents
    ADD CONSTRAINT hr_documents_owner_id_fkey FOREIGN KEY (owner_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.hr_documents
    ADD CONSTRAINT hr_documents_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.hr_documents
    ADD CONSTRAINT hr_documents_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.hr_employees
    ADD CONSTRAINT hr_employees_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.master_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.hr_policies
    ADD CONSTRAINT hr_policies_approved_by_fkey FOREIGN KEY (approved_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.hr_policies
    ADD CONSTRAINT hr_policies_category_id_fkey FOREIGN KEY (category_id) REFERENCES public.hr_document_categories(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.hr_policies
    ADD CONSTRAINT hr_policies_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.hr_policies
    ADD CONSTRAINT hr_policies_policy_owner_id_fkey FOREIGN KEY (policy_owner_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.hr_policies
    ADD CONSTRAINT hr_policies_reviewer_id_fkey FOREIGN KEY (reviewer_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.hr_policies
    ADD CONSTRAINT hr_policies_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.hr_policies
    ADD CONSTRAINT hr_policies_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.hr_policy_acknowledgements
    ADD CONSTRAINT hr_policy_acknowledgements_policy_id_fkey FOREIGN KEY (policy_id) REFERENCES public.hr_policies(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.hr_policy_acknowledgements
    ADD CONSTRAINT hr_policy_acknowledgements_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.hr_policy_acknowledgements
    ADD CONSTRAINT hr_policy_acknowledgements_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.hr_policy_approvals
    ADD CONSTRAINT hr_policy_approvals_performed_by_fkey FOREIGN KEY (performed_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.hr_policy_approvals
    ADD CONSTRAINT hr_policy_approvals_policy_id_fkey FOREIGN KEY (policy_id) REFERENCES public.hr_policies(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.hr_policy_approvals
    ADD CONSTRAINT hr_policy_approvals_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.hr_policy_attachments
    ADD CONSTRAINT hr_policy_attachments_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.hr_policy_attachments
    ADD CONSTRAINT hr_policy_attachments_policy_id_fkey FOREIGN KEY (policy_id) REFERENCES public.hr_policies(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.hr_policy_attachments
    ADD CONSTRAINT hr_policy_attachments_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.hr_policy_attachments
    ADD CONSTRAINT hr_policy_attachments_version_id_fkey FOREIGN KEY (version_id) REFERENCES public.hr_policy_versions(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.hr_policy_audience
    ADD CONSTRAINT hr_policy_audience_policy_id_fkey FOREIGN KEY (policy_id) REFERENCES public.hr_policies(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.hr_policy_audience
    ADD CONSTRAINT hr_policy_audience_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.hr_policy_versions
    ADD CONSTRAINT hr_policy_versions_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.hr_policy_versions
    ADD CONSTRAINT hr_policy_versions_policy_id_fkey FOREIGN KEY (policy_id) REFERENCES public.hr_policies(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.hr_policy_versions
    ADD CONSTRAINT hr_policy_versions_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.hr_training_activity
    ADD CONSTRAINT hr_training_activity_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.hr_training_attendance
    ADD CONSTRAINT hr_training_attendance_enrollment_id_fkey FOREIGN KEY (enrollment_id) REFERENCES public.hr_training_enrollments(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.hr_training_attendance
    ADD CONSTRAINT hr_training_attendance_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.hr_training_attendance
    ADD CONSTRAINT hr_training_attendance_session_id_fkey FOREIGN KEY (session_id) REFERENCES public.hr_training_sessions(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.hr_training_categories
    ADD CONSTRAINT hr_training_categories_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.hr_training_certificates
    ADD CONSTRAINT hr_training_certificates_enrollment_id_fkey FOREIGN KEY (enrollment_id) REFERENCES public.hr_training_enrollments(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.hr_training_certificates
    ADD CONSTRAINT hr_training_certificates_program_id_fkey FOREIGN KEY (program_id) REFERENCES public.hr_training_programs(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.hr_training_certificates
    ADD CONSTRAINT hr_training_certificates_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.hr_training_enrollments
    ADD CONSTRAINT hr_training_enrollments_program_id_fkey FOREIGN KEY (program_id) REFERENCES public.hr_training_programs(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.hr_training_enrollments
    ADD CONSTRAINT hr_training_enrollments_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.hr_training_feedback
    ADD CONSTRAINT hr_training_feedback_program_id_fkey FOREIGN KEY (program_id) REFERENCES public.hr_training_programs(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.hr_training_feedback
    ADD CONSTRAINT hr_training_feedback_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.hr_training_learning_path_courses
    ADD CONSTRAINT hr_training_learning_path_courses_learning_path_id_fkey FOREIGN KEY (learning_path_id) REFERENCES public.hr_training_learning_paths(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.hr_training_learning_path_courses
    ADD CONSTRAINT hr_training_learning_path_courses_program_id_fkey FOREIGN KEY (program_id) REFERENCES public.hr_training_programs(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.hr_training_learning_paths
    ADD CONSTRAINT hr_training_learning_paths_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.hr_training_materials
    ADD CONSTRAINT hr_training_materials_program_id_fkey FOREIGN KEY (program_id) REFERENCES public.hr_training_programs(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.hr_training_materials
    ADD CONSTRAINT hr_training_materials_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.hr_training_programs
    ADD CONSTRAINT hr_training_programs_category_id_fkey FOREIGN KEY (category_id) REFERENCES public.hr_training_categories(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.hr_training_programs
    ADD CONSTRAINT hr_training_programs_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.hr_training_sessions
    ADD CONSTRAINT hr_training_sessions_program_id_fkey FOREIGN KEY (program_id) REFERENCES public.hr_training_programs(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.hr_training_sessions
    ADD CONSTRAINT hr_training_sessions_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.hr_training_skill_gaps
    ADD CONSTRAINT hr_training_skill_gaps_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.infra_alerts
    ADD CONSTRAINT infra_alerts_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.infra_alerts
    ADD CONSTRAINT infra_alerts_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.infra_alerts
    ADD CONSTRAINT infra_alerts_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.infra_institute_metrics
    ADD CONSTRAINT infra_institute_metrics_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.infra_institute_metrics
    ADD CONSTRAINT infra_institute_metrics_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.infra_institute_metrics
    ADD CONSTRAINT infra_institute_metrics_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.infra_servers
    ADD CONSTRAINT infra_servers_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.infra_servers
    ADD CONSTRAINT infra_servers_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.infra_services
    ADD CONSTRAINT infra_services_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.infra_services
    ADD CONSTRAINT infra_services_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.institution_xp_wallets
    ADD CONSTRAINT institution_xp_wallets_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.it_support_ticket_attachments
    ADD CONSTRAINT it_support_ticket_attachments_ticket_id_fkey FOREIGN KEY (ticket_id) REFERENCES public.it_support_tickets(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.it_support_ticket_messages
    ADD CONSTRAINT it_support_ticket_messages_ticket_id_fkey FOREIGN KEY (ticket_id) REFERENCES public.it_support_tickets(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.it_support_tickets
    ADD CONSTRAINT it_support_tickets_escalated_to_platform_user_id_fkey FOREIGN KEY (escalated_to_platform_user_id) REFERENCES public.platform_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.it_support_tickets
    ADD CONSTRAINT it_support_tickets_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.knowledge_base
    ADD CONSTRAINT knowledge_base_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.knowledge_base
    ADD CONSTRAINT knowledge_base_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id);

ALTER TABLE ONLY public.knowledge_base
    ADD CONSTRAINT knowledge_base_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.leaderboard_xp_events
    ADD CONSTRAINT leaderboard_xp_events_awarded_by_fkey FOREIGN KEY (awarded_by) REFERENCES public.master_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.leaderboard_xp_events
    ADD CONSTRAINT leaderboard_xp_events_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.master_users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.leave_types
    ADD CONSTRAINT leave_types_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.live_chat_agent_profiles
    ADD CONSTRAINT live_chat_agent_profiles_profile_id_fkey FOREIGN KEY (profile_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.live_chat_agent_profiles
    ADD CONSTRAINT live_chat_agent_profiles_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.live_chat_assignment_history
    ADD CONSTRAINT live_chat_assignment_history_assigned_by_fkey FOREIGN KEY (assigned_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.live_chat_assignment_history
    ADD CONSTRAINT live_chat_assignment_history_conversation_id_fkey FOREIGN KEY (conversation_id) REFERENCES public.live_chat_conversations(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.live_chat_assignment_history
    ADD CONSTRAINT live_chat_assignment_history_new_agent_id_fkey FOREIGN KEY (new_agent_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.live_chat_assignment_history
    ADD CONSTRAINT live_chat_assignment_history_new_team_id_fkey FOREIGN KEY (new_team_id) REFERENCES public.live_chat_teams(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.live_chat_assignment_history
    ADD CONSTRAINT live_chat_assignment_history_previous_agent_id_fkey FOREIGN KEY (previous_agent_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.live_chat_assignment_history
    ADD CONSTRAINT live_chat_assignment_history_previous_team_id_fkey FOREIGN KEY (previous_team_id) REFERENCES public.live_chat_teams(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.live_chat_assignment_history
    ADD CONSTRAINT live_chat_assignment_history_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.live_chat_attachments
    ADD CONSTRAINT live_chat_attachments_conversation_id_fkey FOREIGN KEY (conversation_id) REFERENCES public.live_chat_conversations(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.live_chat_attachments
    ADD CONSTRAINT live_chat_attachments_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.live_chat_attachments
    ADD CONSTRAINT live_chat_attachments_uploaded_by_agent_id_fkey FOREIGN KEY (uploaded_by_agent_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.live_chat_attachments
    ADD CONSTRAINT live_chat_attachments_uploaded_by_visitor_id_fkey FOREIGN KEY (uploaded_by_visitor_id) REFERENCES public.live_chat_visitors(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.live_chat_automation_logs
    ADD CONSTRAINT live_chat_automation_logs_conversation_id_fkey FOREIGN KEY (conversation_id) REFERENCES public.live_chat_conversations(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.live_chat_automation_logs
    ADD CONSTRAINT live_chat_automation_logs_rule_id_fkey FOREIGN KEY (rule_id) REFERENCES public.live_chat_automation_rules(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.live_chat_automation_logs
    ADD CONSTRAINT live_chat_automation_logs_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.live_chat_automation_rules
    ADD CONSTRAINT live_chat_automation_rules_campus_id_fkey FOREIGN KEY (campus_id) REFERENCES public.campuses(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.live_chat_automation_rules
    ADD CONSTRAINT live_chat_automation_rules_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.live_chat_automation_rules
    ADD CONSTRAINT live_chat_automation_rules_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.live_chat_automation_rules
    ADD CONSTRAINT live_chat_automation_rules_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.live_chat_configs
    ADD CONSTRAINT live_chat_configs_published_by_fkey FOREIGN KEY (published_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.live_chat_configs
    ADD CONSTRAINT live_chat_configs_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.live_chat_configs
    ADD CONSTRAINT live_chat_configs_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.live_chat_conversations
    ADD CONSTRAINT live_chat_conversations_assigned_agent_id_fkey FOREIGN KEY (assigned_agent_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.live_chat_conversations
    ADD CONSTRAINT live_chat_conversations_assigned_team_id_fkey FOREIGN KEY (assigned_team_id) REFERENCES public.live_chat_teams(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.live_chat_conversations
    ADD CONSTRAINT live_chat_conversations_campus_id_fkey FOREIGN KEY (campus_id) REFERENCES public.campuses(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.live_chat_conversations
    ADD CONSTRAINT live_chat_conversations_linked_contact_query_id_fkey FOREIGN KEY (linked_contact_query_id) REFERENCES public.contact_queries(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.live_chat_conversations
    ADD CONSTRAINT live_chat_conversations_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.live_chat_conversations
    ADD CONSTRAINT live_chat_conversations_visitor_id_fkey FOREIGN KEY (visitor_id) REFERENCES public.live_chat_visitors(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.live_chat_messages
    ADD CONSTRAINT live_chat_messages_conversation_id_fkey FOREIGN KEY (conversation_id) REFERENCES public.live_chat_conversations(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.live_chat_messages
    ADD CONSTRAINT live_chat_messages_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.live_chat_messages
    ADD CONSTRAINT live_chat_messages_sender_agent_id_fkey FOREIGN KEY (sender_agent_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.live_chat_team_members
    ADD CONSTRAINT live_chat_team_members_profile_id_fkey FOREIGN KEY (profile_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.live_chat_team_members
    ADD CONSTRAINT live_chat_team_members_team_id_fkey FOREIGN KEY (team_id) REFERENCES public.live_chat_teams(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.live_chat_teams
    ADD CONSTRAINT live_chat_teams_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.live_chat_teams
    ADD CONSTRAINT live_chat_teams_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.live_chat_teams
    ADD CONSTRAINT live_chat_teams_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.live_chat_visitors
    ADD CONSTRAINT live_chat_visitors_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.live_class_recordings
    ADD CONSTRAINT live_class_recordings_class_id_fkey FOREIGN KEY (class_id) REFERENCES public.academic_classes(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.live_class_recordings
    ADD CONSTRAINT live_class_recordings_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.live_class_recordings
    ADD CONSTRAINT live_class_recordings_live_class_id_fkey FOREIGN KEY (live_class_id) REFERENCES public.live_classes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.live_class_recordings
    ADD CONSTRAINT live_class_recordings_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.live_class_recordings
    ADD CONSTRAINT live_class_recordings_section_id_fkey FOREIGN KEY (section_id) REFERENCES public.academic_sections(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.live_class_recordings
    ADD CONSTRAINT live_class_recordings_subject_id_fkey FOREIGN KEY (subject_id) REFERENCES public.subjects(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.live_class_recordings
    ADD CONSTRAINT live_class_recordings_teacher_id_fkey FOREIGN KEY (teacher_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.live_class_recordings
    ADD CONSTRAINT live_class_recordings_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.live_class_recordings
    ADD CONSTRAINT live_class_recordings_uploaded_by_fkey FOREIGN KEY (uploaded_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.live_classes
    ADD CONSTRAINT live_classes_co_host_id_fkey FOREIGN KEY (co_host_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.live_classes
    ADD CONSTRAINT live_classes_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.live_classes
    ADD CONSTRAINT live_classes_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id);

ALTER TABLE ONLY public.live_classes
    ADD CONSTRAINT live_classes_subject_id_fkey FOREIGN KEY (subject_id) REFERENCES public.subjects(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.live_classes
    ADD CONSTRAINT live_classes_teacher_id_fkey FOREIGN KEY (teacher_id) REFERENCES public.profiles(id);

ALTER TABLE ONLY public.live_classes
    ADD CONSTRAINT live_classes_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.lookup_keys
    ADD CONSTRAINT lookup_keys_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id);

ALTER TABLE ONLY public.lookup_keys
    ADD CONSTRAINT lookup_keys_deleted_by_fkey FOREIGN KEY (deleted_by) REFERENCES public.profiles(id);

ALTER TABLE ONLY public.lookup_keys
    ADD CONSTRAINT lookup_keys_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.lookup_keys
    ADD CONSTRAINT lookup_keys_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id);

ALTER TABLE ONLY public.lookup_usage_registry
    ADD CONSTRAINT lookup_usage_registry_lookup_key_id_fkey FOREIGN KEY (lookup_key_id) REFERENCES public.lookup_keys(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.lookup_usage_registry
    ADD CONSTRAINT lookup_usage_registry_lookup_value_id_fkey FOREIGN KEY (lookup_value_id) REFERENCES public.lookup_values(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.lookup_usage_registry
    ADD CONSTRAINT lookup_usage_registry_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.lookup_values
    ADD CONSTRAINT lookup_values_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id);

ALTER TABLE ONLY public.lookup_values
    ADD CONSTRAINT lookup_values_deleted_by_fkey FOREIGN KEY (deleted_by) REFERENCES public.profiles(id);

ALTER TABLE ONLY public.lookup_values
    ADD CONSTRAINT lookup_values_lookup_key_id_fkey FOREIGN KEY (lookup_key_id) REFERENCES public.lookup_keys(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.lookup_values
    ADD CONSTRAINT lookup_values_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.lookup_values
    ADD CONSTRAINT lookup_values_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id);

ALTER TABLE ONLY public.master_audit_logs
    ADD CONSTRAINT master_audit_logs_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES public.master_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.master_login_history
    ADD CONSTRAINT master_login_history_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.master_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.master_partners
    ADD CONSTRAINT master_partners_account_manager_id_fkey FOREIGN KEY (account_manager_id) REFERENCES public.master_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.master_partners
    ADD CONSTRAINT master_partners_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.master_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.master_role_permissions
    ADD CONSTRAINT master_role_permissions_permission_key_fkey FOREIGN KEY (permission_key) REFERENCES public.master_permissions(key) ON DELETE CASCADE;

ALTER TABLE ONLY public.master_role_permissions
    ADD CONSTRAINT master_role_permissions_role_id_fkey FOREIGN KEY (role_id) REFERENCES public.master_roles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.master_sessions
    ADD CONSTRAINT master_sessions_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.master_users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.master_storage_files
    ADD CONSTRAINT master_storage_files_partner_id_fkey FOREIGN KEY (partner_id) REFERENCES public.master_partners(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.master_storage_files
    ADD CONSTRAINT master_storage_files_uploaded_by_fkey FOREIGN KEY (uploaded_by) REFERENCES public.master_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.master_user_permission_overrides
    ADD CONSTRAINT master_user_permission_overrides_granted_by_fkey FOREIGN KEY (granted_by) REFERENCES public.master_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.master_user_permission_overrides
    ADD CONSTRAINT master_user_permission_overrides_permission_key_fkey FOREIGN KEY (permission_key) REFERENCES public.master_permissions(key) ON DELETE CASCADE;

ALTER TABLE ONLY public.master_user_permission_overrides
    ADD CONSTRAINT master_user_permission_overrides_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.master_users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.master_users
    ADD CONSTRAINT master_users_role_id_fkey FOREIGN KEY (role_id) REFERENCES public.master_roles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.message_threads
    ADD CONSTRAINT message_threads_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.master_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.message_threads
    ADD CONSTRAINT message_threads_partner_id_fkey FOREIGN KEY (partner_id) REFERENCES public.master_partners(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.messages
    ADD CONSTRAINT messages_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.messages
    ADD CONSTRAINT messages_group_id_fkey FOREIGN KEY (group_id) REFERENCES public.groups(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.messages
    ADD CONSTRAINT messages_receiver_id_fkey FOREIGN KEY (receiver_id) REFERENCES public.profiles(id);

ALTER TABLE ONLY public.messages
    ADD CONSTRAINT messages_reply_to_id_fkey FOREIGN KEY (reply_to_id) REFERENCES public.messages(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.messages
    ADD CONSTRAINT messages_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id);

ALTER TABLE ONLY public.messages
    ADD CONSTRAINT messages_sender_id_fkey FOREIGN KEY (sender_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.messages
    ADD CONSTRAINT messages_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.module_categories
    ADD CONSTRAINT module_categories_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.module_categories
    ADD CONSTRAINT module_categories_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.module_requests
    ADD CONSTRAINT module_requests_module_id_fkey FOREIGN KEY (module_id) REFERENCES public.modules(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.module_requests
    ADD CONSTRAINT module_requests_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.modules
    ADD CONSTRAINT modules_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.modules
    ADD CONSTRAINT modules_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.notice_audit_logs
    ADD CONSTRAINT notice_audit_logs_notice_id_fkey FOREIGN KEY (notice_id) REFERENCES public.notices(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.notice_audit_logs
    ADD CONSTRAINT notice_audit_logs_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.notice_audit_logs
    ADD CONSTRAINT notice_audit_logs_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.notice_categories
    ADD CONSTRAINT notice_categories_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.notice_recipients
    ADD CONSTRAINT notice_recipients_notice_id_fkey FOREIGN KEY (notice_id) REFERENCES public.notices(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.notice_recipients
    ADD CONSTRAINT notice_recipients_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.notice_recipients
    ADD CONSTRAINT notice_recipients_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.notices
    ADD CONSTRAINT notices_approved_by_fkey FOREIGN KEY (approved_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.notices
    ADD CONSTRAINT notices_author_id_fkey FOREIGN KEY (author_id) REFERENCES public.profiles(id);

ALTER TABLE ONLY public.notices
    ADD CONSTRAINT notices_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.notices
    ADD CONSTRAINT notices_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id);

ALTER TABLE ONLY public.notices
    ADD CONSTRAINT notices_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.notifications
    ADD CONSTRAINT notifications_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.notifications
    ADD CONSTRAINT notifications_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id);

ALTER TABLE ONLY public.notifications
    ADD CONSTRAINT notifications_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.notifications
    ADD CONSTRAINT notifications_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.onboarding_activities
    ADD CONSTRAINT onboarding_activities_onboarding_id_fkey FOREIGN KEY (onboarding_id) REFERENCES public.employee_onboarding(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.onboarding_activities
    ADD CONSTRAINT onboarding_activities_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.onboarding_activities
    ADD CONSTRAINT onboarding_activities_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.onboarding_documents
    ADD CONSTRAINT onboarding_documents_onboarding_id_fkey FOREIGN KEY (onboarding_id) REFERENCES public.employee_onboarding(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.onboarding_documents
    ADD CONSTRAINT onboarding_documents_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.onboarding_documents
    ADD CONSTRAINT onboarding_documents_verified_by_fkey FOREIGN KEY (verified_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.onboarding_tasks
    ADD CONSTRAINT onboarding_tasks_assigned_to_id_fkey FOREIGN KEY (assigned_to_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.onboarding_tasks
    ADD CONSTRAINT onboarding_tasks_completed_by_fkey FOREIGN KEY (completed_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.onboarding_tasks
    ADD CONSTRAINT onboarding_tasks_onboarding_id_fkey FOREIGN KEY (onboarding_id) REFERENCES public.employee_onboarding(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.onboarding_tasks
    ADD CONSTRAINT onboarding_tasks_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.onboarding_templates
    ADD CONSTRAINT onboarding_templates_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.partner_agreements
    ADD CONSTRAINT partner_agreements_partner_id_fkey FOREIGN KEY (partner_id) REFERENCES public.master_partners(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.partner_domains
    ADD CONSTRAINT partner_domains_partner_id_fkey FOREIGN KEY (partner_id) REFERENCES public.master_partners(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.partner_invitations
    ADD CONSTRAINT partner_invitations_partner_id_fkey FOREIGN KEY (partner_id) REFERENCES public.master_partners(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.partner_invoices
    ADD CONSTRAINT partner_invoices_partner_id_fkey FOREIGN KEY (partner_id) REFERENCES public.master_partners(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.partner_invoices
    ADD CONSTRAINT partner_invoices_subscription_id_fkey FOREIGN KEY (subscription_id) REFERENCES public.partner_subscriptions(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.partner_module_entitlements
    ADD CONSTRAINT partner_module_entitlements_partner_id_fkey FOREIGN KEY (partner_id) REFERENCES public.master_partners(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.partner_subscriptions
    ADD CONSTRAINT partner_subscriptions_partner_id_fkey FOREIGN KEY (partner_id) REFERENCES public.master_partners(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.partner_support_sessions
    ADD CONSTRAINT partner_support_sessions_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES public.master_users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.partner_support_sessions
    ADD CONSTRAINT partner_support_sessions_partner_id_fkey FOREIGN KEY (partner_id) REFERENCES public.master_partners(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.partner_telemetry_logs
    ADD CONSTRAINT partner_telemetry_logs_partner_id_fkey FOREIGN KEY (partner_id) REFERENCES public.master_partners(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.password_resets
    ADD CONSTRAINT password_resets_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.password_resets
    ADD CONSTRAINT password_resets_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id);

ALTER TABLE ONLY public.password_resets
    ADD CONSTRAINT password_resets_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.password_resets
    ADD CONSTRAINT password_resets_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.payments
    ADD CONSTRAINT payments_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.payments
    ADD CONSTRAINT payments_fee_id_fkey FOREIGN KEY (fee_id) REFERENCES public.fees(id);

ALTER TABLE ONLY public.payments
    ADD CONSTRAINT payments_initiated_by_fkey FOREIGN KEY (initiated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.payments
    ADD CONSTRAINT payments_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.payments
    ADD CONSTRAINT payments_student_id_fkey FOREIGN KEY (student_id) REFERENCES public.profiles(id);

ALTER TABLE ONLY public.payments
    ADD CONSTRAINT payments_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.platform_admin_sessions
    ADD CONSTRAINT platform_admin_sessions_platform_user_id_fkey FOREIGN KEY (platform_user_id) REFERENCES public.platform_users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.platform_admin_sessions
    ADD CONSTRAINT platform_admin_sessions_revoked_by_fkey FOREIGN KEY (revoked_by) REFERENCES public.platform_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.platform_ai_conversations
    ADD CONSTRAINT platform_ai_conversations_platform_user_id_fkey FOREIGN KEY (platform_user_id) REFERENCES public.platform_users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.platform_ai_messages
    ADD CONSTRAINT platform_ai_messages_conversation_id_fkey FOREIGN KEY (conversation_id) REFERENCES public.platform_ai_conversations(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.platform_announcements
    ADD CONSTRAINT platform_announcements_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.platform_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.platform_backup_policies
    ADD CONSTRAINT platform_backup_policies_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.platform_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.platform_calendar_events
    ADD CONSTRAINT platform_calendar_events_calendar_id_fkey FOREIGN KEY (calendar_id) REFERENCES public.platform_calendars(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.platform_calendar_events
    ADD CONSTRAINT platform_calendar_events_organizer_id_fkey FOREIGN KEY (organizer_id) REFERENCES public.platform_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.platform_calendar_events
    ADD CONSTRAINT platform_calendar_events_target_institute_id_fkey FOREIGN KEY (target_institute_id) REFERENCES public.institutes(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.platform_calendars
    ADD CONSTRAINT platform_calendars_owner_id_fkey FOREIGN KEY (owner_id) REFERENCES public.platform_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.platform_compliance_reminders
    ADD CONSTRAINT platform_compliance_reminders_agreement_id_fkey FOREIGN KEY (agreement_id) REFERENCES public.institute_agreements(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.platform_compliance_reminders
    ADD CONSTRAINT platform_compliance_reminders_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.platform_compliance_reminders
    ADD CONSTRAINT platform_compliance_reminders_sent_by_fkey FOREIGN KEY (sent_by) REFERENCES public.platform_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.platform_compliance_ropa
    ADD CONSTRAINT platform_compliance_ropa_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.platform_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.platform_compliance_settings
    ADD CONSTRAINT platform_compliance_settings_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.platform_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.platform_compliance_subprocessors
    ADD CONSTRAINT platform_compliance_subprocessors_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.platform_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.platform_login_history
    ADD CONSTRAINT platform_login_history_platform_user_id_fkey FOREIGN KEY (platform_user_id) REFERENCES public.platform_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.platform_lookup_keys
    ADD CONSTRAINT platform_lookup_keys_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.platform_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.platform_lookup_values
    ADD CONSTRAINT platform_lookup_values_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.platform_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.platform_lookup_values
    ADD CONSTRAINT platform_lookup_values_lookup_key_id_fkey FOREIGN KEY (lookup_key_id) REFERENCES public.platform_lookup_keys(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.platform_message_participants
    ADD CONSTRAINT platform_message_participants_platform_user_id_fkey FOREIGN KEY (platform_user_id) REFERENCES public.platform_users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.platform_message_participants
    ADD CONSTRAINT platform_message_participants_thread_id_fkey FOREIGN KEY (thread_id) REFERENCES public.platform_message_threads(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.platform_message_threads
    ADD CONSTRAINT platform_message_threads_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.platform_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.platform_messages
    ADD CONSTRAINT platform_messages_sender_id_fkey FOREIGN KEY (sender_id) REFERENCES public.platform_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.platform_messages
    ADD CONSTRAINT platform_messages_thread_id_fkey FOREIGN KEY (thread_id) REFERENCES public.platform_message_threads(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.platform_notification_deliveries
    ADD CONSTRAINT platform_notification_deliveries_notification_id_fkey FOREIGN KEY (notification_id) REFERENCES public.platform_notifications(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.platform_notification_deliveries
    ADD CONSTRAINT platform_notification_deliveries_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.platform_notification_templates
    ADD CONSTRAINT platform_notification_templates_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.platform_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.platform_notification_templates
    ADD CONSTRAINT platform_notification_templates_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.platform_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.platform_notifications
    ADD CONSTRAINT platform_notifications_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.platform_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.platform_retention_executions
    ADD CONSTRAINT platform_retention_executions_executed_by_fkey FOREIGN KEY (executed_by) REFERENCES public.platform_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.platform_retention_executions
    ADD CONSTRAINT platform_retention_executions_policy_id_fkey FOREIGN KEY (policy_id) REFERENCES public.data_retention_policies(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.platform_role_change_history
    ADD CONSTRAINT platform_role_change_history_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES public.platform_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.platform_role_change_history
    ADD CONSTRAINT platform_role_change_history_role_id_fkey FOREIGN KEY (role_id) REFERENCES public.platform_roles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.platform_role_permission_drafts
    ADD CONSTRAINT platform_role_permission_drafts_permission_key_fkey FOREIGN KEY (permission_key) REFERENCES public.platform_permissions(permission_key) ON DELETE CASCADE;

ALTER TABLE ONLY public.platform_role_permission_drafts
    ADD CONSTRAINT platform_role_permission_drafts_role_id_fkey FOREIGN KEY (role_id) REFERENCES public.platform_roles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.platform_role_permission_drafts
    ADD CONSTRAINT platform_role_permission_drafts_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.platform_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.platform_role_permissions
    ADD CONSTRAINT platform_role_permissions_permission_id_fkey FOREIGN KEY (permission_id) REFERENCES public.platform_permissions(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.platform_role_permissions
    ADD CONSTRAINT platform_role_permissions_permission_key_fkey FOREIGN KEY (permission_key) REFERENCES public.platform_permissions(permission_key) ON DELETE CASCADE;

ALTER TABLE ONLY public.platform_role_permissions
    ADD CONSTRAINT platform_role_permissions_role_id_fkey FOREIGN KEY (role_id) REFERENCES public.platform_roles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.platform_role_versions
    ADD CONSTRAINT platform_role_versions_published_by_fkey FOREIGN KEY (published_by) REFERENCES public.platform_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.platform_role_versions
    ADD CONSTRAINT platform_role_versions_role_id_fkey FOREIGN KEY (role_id) REFERENCES public.platform_roles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.platform_roles
    ADD CONSTRAINT platform_roles_parent_role_id_fkey FOREIGN KEY (parent_role_id) REFERENCES public.platform_roles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.platform_setting_versions
    ADD CONSTRAINT platform_setting_versions_changed_by_fkey FOREIGN KEY (changed_by) REFERENCES public.platform_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.platform_setting_versions
    ADD CONSTRAINT platform_setting_versions_setting_id_fkey FOREIGN KEY (setting_id) REFERENCES public.platform_settings(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.platform_settings
    ADD CONSTRAINT platform_settings_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.platform_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.platform_system_alerts
    ADD CONSTRAINT platform_system_alerts_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.platform_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.platform_system_alerts
    ADD CONSTRAINT platform_system_alerts_target_institute_id_fkey FOREIGN KEY (target_institute_id) REFERENCES public.institutes(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.platform_system_alerts
    ADD CONSTRAINT platform_system_alerts_target_user_id_fkey FOREIGN KEY (target_user_id) REFERENCES public.platform_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.platform_ticket_internal_notes
    ADD CONSTRAINT platform_ticket_internal_notes_author_platform_user_id_fkey FOREIGN KEY (author_platform_user_id) REFERENCES public.platform_users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.platform_ticket_internal_notes
    ADD CONSTRAINT platform_ticket_internal_notes_ticket_id_fkey FOREIGN KEY (ticket_id) REFERENCES public.it_support_tickets(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.platform_user_documents
    ADD CONSTRAINT platform_user_documents_platform_user_id_fkey FOREIGN KEY (platform_user_id) REFERENCES public.platform_users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.platform_user_permission_overrides
    ADD CONSTRAINT platform_user_permission_overrides_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.platform_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.platform_user_permission_overrides
    ADD CONSTRAINT platform_user_permission_overrides_permission_key_fkey FOREIGN KEY (permission_key) REFERENCES public.platform_permissions(permission_key) ON DELETE CASCADE;

ALTER TABLE ONLY public.platform_user_permission_overrides
    ADD CONSTRAINT platform_user_permission_overrides_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.platform_users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.platform_user_roles
    ADD CONSTRAINT platform_user_roles_assigned_by_fkey FOREIGN KEY (assigned_by) REFERENCES public.platform_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.platform_user_roles
    ADD CONSTRAINT platform_user_roles_platform_user_id_fkey FOREIGN KEY (platform_user_id) REFERENCES public.platform_users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.platform_user_roles
    ADD CONSTRAINT platform_user_roles_role_id_fkey FOREIGN KEY (role_id) REFERENCES public.platform_roles(id) ON DELETE RESTRICT;

ALTER TABLE ONLY public.platform_user_institute_scopes
    ADD CONSTRAINT platform_user_institute_scopes_granted_by_fkey FOREIGN KEY (granted_by) REFERENCES public.platform_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.platform_user_institute_scopes
    ADD CONSTRAINT platform_user_institute_scopes_platform_user_id_fkey FOREIGN KEY (platform_user_id) REFERENCES public.platform_users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.platform_user_institute_scopes
    ADD CONSTRAINT platform_user_institute_scopes_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.platform_users
    ADD CONSTRAINT platform_users_id_fkey FOREIGN KEY (id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.platform_vault_secrets
    ADD CONSTRAINT platform_vault_secrets_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.platform_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.platform_vault_secrets
    ADD CONSTRAINT platform_vault_secrets_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.platform_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.platform_vault_versions
    ADD CONSTRAINT platform_vault_versions_changed_by_fkey FOREIGN KEY (changed_by) REFERENCES public.platform_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.platform_vault_versions
    ADD CONSTRAINT platform_vault_versions_secret_id_fkey FOREIGN KEY (secret_id) REFERENCES public.platform_vault_secrets(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.platform_work_checklists
    ADD CONSTRAINT platform_work_checklists_work_item_id_fkey FOREIGN KEY (work_item_id) REFERENCES public.platform_work_items(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.platform_work_comments
    ADD CONSTRAINT platform_work_comments_author_id_fkey FOREIGN KEY (author_id) REFERENCES public.platform_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.platform_work_comments
    ADD CONSTRAINT platform_work_comments_work_item_id_fkey FOREIGN KEY (work_item_id) REFERENCES public.platform_work_items(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.platform_work_items
    ADD CONSTRAINT platform_work_items_assignee_id_fkey FOREIGN KEY (assignee_id) REFERENCES public.platform_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.platform_work_items
    ADD CONSTRAINT platform_work_items_board_id_fkey FOREIGN KEY (board_id) REFERENCES public.platform_work_boards(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.platform_work_items
    ADD CONSTRAINT platform_work_items_parent_id_fkey FOREIGN KEY (parent_id) REFERENCES public.platform_work_items(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.platform_work_items
    ADD CONSTRAINT platform_work_items_reporter_id_fkey FOREIGN KEY (reporter_id) REFERENCES public.platform_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.platform_work_items
    ADD CONSTRAINT platform_work_items_sprint_id_fkey FOREIGN KEY (sprint_id) REFERENCES public.platform_work_sprints(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.platform_work_items
    ADD CONSTRAINT platform_work_items_target_institute_id_fkey FOREIGN KEY (target_institute_id) REFERENCES public.institutes(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.platform_work_items
    ADD CONSTRAINT platform_work_items_team_id_fkey FOREIGN KEY (team_id) REFERENCES public.platform_work_teams(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.platform_work_sprints
    ADD CONSTRAINT platform_work_sprints_board_id_fkey FOREIGN KEY (board_id) REFERENCES public.platform_work_boards(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.platform_work_sprints
    ADD CONSTRAINT platform_work_sprints_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.platform_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.platform_work_teams
    ADD CONSTRAINT platform_work_teams_lead_id_fkey FOREIGN KEY (lead_id) REFERENCES public.platform_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.profiles
    ADD CONSTRAINT profiles_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.profiles
    ADD CONSTRAINT profiles_manager_id_fkey FOREIGN KEY (manager_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.profiles
    ADD CONSTRAINT profiles_role_id_fkey FOREIGN KEY (role_id) REFERENCES public.app_roles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.profiles
    ADD CONSTRAINT profiles_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id);

ALTER TABLE ONLY public.profiles
    ADD CONSTRAINT profiles_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.profiles
    ADD CONSTRAINT profiles_ward_student_id_fkey FOREIGN KEY (ward_student_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.question_bank
    ADD CONSTRAINT question_bank_approved_by_fkey FOREIGN KEY (approved_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.question_bank
    ADD CONSTRAINT question_bank_class_id_fkey FOREIGN KEY (class_id) REFERENCES public.academic_classes(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.question_bank
    ADD CONSTRAINT question_bank_course_id_fkey FOREIGN KEY (course_id) REFERENCES public.courses(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.question_bank
    ADD CONSTRAINT question_bank_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.question_bank
    ADD CONSTRAINT question_bank_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.question_bank
    ADD CONSTRAINT question_bank_section_id_fkey FOREIGN KEY (section_id) REFERENCES public.academic_sections(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.question_bank
    ADD CONSTRAINT question_bank_subject_id_fkey FOREIGN KEY (subject_id) REFERENCES public.subjects(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.question_bank
    ADD CONSTRAINT question_bank_teacher_id_fkey FOREIGN KEY (teacher_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.question_bank
    ADD CONSTRAINT question_bank_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.rbac_role_permissions
    ADD CONSTRAINT rbac_role_permissions_permission_key_fkey FOREIGN KEY (permission_key) REFERENCES public.rbac_permission_catalog(permission_key) ON DELETE CASCADE;

ALTER TABLE ONLY public.rbac_role_permissions
    ADD CONSTRAINT rbac_role_permissions_role_id_fkey FOREIGN KEY (role_id) REFERENCES public.app_roles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.rbac_role_permissions
    ADD CONSTRAINT rbac_role_permissions_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.rbac_role_versions
    ADD CONSTRAINT rbac_role_versions_published_by_fkey FOREIGN KEY (published_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.rbac_role_versions
    ADD CONSTRAINT rbac_role_versions_role_id_fkey FOREIGN KEY (role_id) REFERENCES public.app_roles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.rbac_role_versions
    ADD CONSTRAINT rbac_role_versions_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.rbac_user_overrides
    ADD CONSTRAINT rbac_user_overrides_granted_by_fkey FOREIGN KEY (granted_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.rbac_user_overrides
    ADD CONSTRAINT rbac_user_overrides_permission_key_fkey FOREIGN KEY (permission_key) REFERENCES public.rbac_permission_catalog(permission_key) ON DELETE CASCADE;

ALTER TABLE ONLY public.rbac_user_overrides
    ADD CONSTRAINT rbac_user_overrides_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.rbac_user_overrides
    ADD CONSTRAINT rbac_user_overrides_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.recipient_xp_wallets
    ADD CONSTRAINT recipient_xp_wallets_campus_id_fkey FOREIGN KEY (campus_id) REFERENCES public.campuses(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.recipient_xp_wallets
    ADD CONSTRAINT recipient_xp_wallets_recipient_id_fkey FOREIGN KEY (recipient_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.recipient_xp_wallets
    ADD CONSTRAINT recipient_xp_wallets_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.recruitment_activities
    ADD CONSTRAINT recruitment_activities_candidate_id_fkey FOREIGN KEY (candidate_id) REFERENCES public.recruitment_candidates(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.recruitment_activities
    ADD CONSTRAINT recruitment_activities_job_id_fkey FOREIGN KEY (job_id) REFERENCES public.recruitment_jobs(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.recruitment_activities
    ADD CONSTRAINT recruitment_activities_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.recruitment_activities
    ADD CONSTRAINT recruitment_activities_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.recruitment_applications
    ADD CONSTRAINT recruitment_applications_candidate_id_fkey FOREIGN KEY (candidate_id) REFERENCES public.recruitment_candidates(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.recruitment_applications
    ADD CONSTRAINT recruitment_applications_job_id_fkey FOREIGN KEY (job_id) REFERENCES public.recruitment_jobs(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.recruitment_applications
    ADD CONSTRAINT recruitment_applications_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.recruitment_assessments
    ADD CONSTRAINT recruitment_assessments_application_id_fkey FOREIGN KEY (application_id) REFERENCES public.recruitment_applications(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.recruitment_assessments
    ADD CONSTRAINT recruitment_assessments_candidate_id_fkey FOREIGN KEY (candidate_id) REFERENCES public.recruitment_candidates(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.recruitment_assessments
    ADD CONSTRAINT recruitment_assessments_evaluator_id_fkey FOREIGN KEY (evaluator_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.recruitment_assessments
    ADD CONSTRAINT recruitment_assessments_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.recruitment_candidate_documents
    ADD CONSTRAINT recruitment_candidate_documents_candidate_id_fkey FOREIGN KEY (candidate_id) REFERENCES public.recruitment_candidates(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.recruitment_candidate_documents
    ADD CONSTRAINT recruitment_candidate_documents_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.recruitment_candidates
    ADD CONSTRAINT recruitment_candidates_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.recruitment_candidates
    ADD CONSTRAINT recruitment_candidates_recruiter_id_fkey FOREIGN KEY (recruiter_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.recruitment_candidates
    ADD CONSTRAINT recruitment_candidates_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.recruitment_interview_feedback
    ADD CONSTRAINT recruitment_interview_feedback_interview_id_fkey FOREIGN KEY (interview_id) REFERENCES public.recruitment_interviews(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.recruitment_interview_feedback
    ADD CONSTRAINT recruitment_interview_feedback_interviewer_id_fkey FOREIGN KEY (interviewer_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.recruitment_interview_feedback
    ADD CONSTRAINT recruitment_interview_feedback_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.recruitment_interview_panel
    ADD CONSTRAINT recruitment_interview_panel_interview_id_fkey FOREIGN KEY (interview_id) REFERENCES public.recruitment_interviews(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.recruitment_interview_panel
    ADD CONSTRAINT recruitment_interview_panel_interviewer_id_fkey FOREIGN KEY (interviewer_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.recruitment_interviews
    ADD CONSTRAINT recruitment_interviews_application_id_fkey FOREIGN KEY (application_id) REFERENCES public.recruitment_applications(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.recruitment_interviews
    ADD CONSTRAINT recruitment_interviews_candidate_id_fkey FOREIGN KEY (candidate_id) REFERENCES public.recruitment_candidates(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.recruitment_interviews
    ADD CONSTRAINT recruitment_interviews_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.recruitment_interviews
    ADD CONSTRAINT recruitment_interviews_job_id_fkey FOREIGN KEY (job_id) REFERENCES public.recruitment_jobs(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.recruitment_interviews
    ADD CONSTRAINT recruitment_interviews_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.recruitment_jobs
    ADD CONSTRAINT recruitment_jobs_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.recruitment_jobs
    ADD CONSTRAINT recruitment_jobs_hiring_manager_id_fkey FOREIGN KEY (hiring_manager_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.recruitment_jobs
    ADD CONSTRAINT recruitment_jobs_recruiter_id_fkey FOREIGN KEY (recruiter_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.recruitment_jobs
    ADD CONSTRAINT recruitment_jobs_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.recruitment_notes
    ADD CONSTRAINT recruitment_notes_author_id_fkey FOREIGN KEY (author_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.recruitment_notes
    ADD CONSTRAINT recruitment_notes_candidate_id_fkey FOREIGN KEY (candidate_id) REFERENCES public.recruitment_candidates(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.recruitment_notes
    ADD CONSTRAINT recruitment_notes_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.recruitment_offers
    ADD CONSTRAINT recruitment_offers_application_id_fkey FOREIGN KEY (application_id) REFERENCES public.recruitment_applications(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.recruitment_offers
    ADD CONSTRAINT recruitment_offers_candidate_id_fkey FOREIGN KEY (candidate_id) REFERENCES public.recruitment_candidates(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.recruitment_offers
    ADD CONSTRAINT recruitment_offers_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.recruitment_offers
    ADD CONSTRAINT recruitment_offers_job_id_fkey FOREIGN KEY (job_id) REFERENCES public.recruitment_jobs(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.recruitment_offers
    ADD CONSTRAINT recruitment_offers_reporting_manager_id_fkey FOREIGN KEY (reporting_manager_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.recruitment_offers
    ADD CONSTRAINT recruitment_offers_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.recruitment_stage_history
    ADD CONSTRAINT recruitment_stage_history_application_id_fkey FOREIGN KEY (application_id) REFERENCES public.recruitment_applications(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.recruitment_stage_history
    ADD CONSTRAINT recruitment_stage_history_candidate_id_fkey FOREIGN KEY (candidate_id) REFERENCES public.recruitment_candidates(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.recruitment_stage_history
    ADD CONSTRAINT recruitment_stage_history_changed_by_fkey FOREIGN KEY (changed_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.recruitment_stage_history
    ADD CONSTRAINT recruitment_stage_history_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.resource_bookings
    ADD CONSTRAINT resource_bookings_resource_id_fkey FOREIGN KEY (resource_id) REFERENCES public.calendar_resources(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.resource_bookings
    ADD CONSTRAINT resource_bookings_schedule_id_fkey FOREIGN KEY (schedule_id) REFERENCES public.schedules(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.results
    ADD CONSTRAINT results_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.results
    ADD CONSTRAINT results_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id);

ALTER TABLE ONLY public.results
    ADD CONSTRAINT results_student_id_fkey FOREIGN KEY (student_id) REFERENCES public.profiles(id);

ALTER TABLE ONLY public.results
    ADD CONSTRAINT results_subject_id_fkey FOREIGN KEY (subject_id) REFERENCES public.subjects(id);

ALTER TABLE ONLY public.results
    ADD CONSTRAINT results_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.rooms
    ADD CONSTRAINT rooms_building_id_fkey FOREIGN KEY (building_id) REFERENCES public.buildings(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.rooms
    ADD CONSTRAINT rooms_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.rooms
    ADD CONSTRAINT rooms_deleted_by_fkey FOREIGN KEY (deleted_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.rooms
    ADD CONSTRAINT rooms_responsible_person_user_id_fkey FOREIGN KEY (responsible_person_user_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.rooms
    ADD CONSTRAINT rooms_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.rooms
    ADD CONSTRAINT rooms_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.salary
    ADD CONSTRAINT salary_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.salary
    ADD CONSTRAINT salary_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id);

ALTER TABLE ONLY public.salary
    ADD CONSTRAINT salary_teacher_id_fkey FOREIGN KEY (teacher_id) REFERENCES public.profiles(id);

ALTER TABLE ONLY public.salary
    ADD CONSTRAINT salary_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.schedule_attachments
    ADD CONSTRAINT schedule_attachments_schedule_id_fkey FOREIGN KEY (schedule_id) REFERENCES public.schedules(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.schedule_attachments
    ADD CONSTRAINT schedule_attachments_uploaded_by_fkey FOREIGN KEY (uploaded_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.schedule_comments
    ADD CONSTRAINT schedule_comments_schedule_id_fkey FOREIGN KEY (schedule_id) REFERENCES public.schedules(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.schedule_comments
    ADD CONSTRAINT schedule_comments_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.schedule_event_types
    ADD CONSTRAINT schedule_event_types_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.schedule_participants
    ADD CONSTRAINT schedule_participants_schedule_id_fkey FOREIGN KEY (schedule_id) REFERENCES public.schedules(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.schedule_participants
    ADD CONSTRAINT schedule_participants_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.schedule_recurrence
    ADD CONSTRAINT schedule_recurrence_schedule_id_fkey FOREIGN KEY (schedule_id) REFERENCES public.schedules(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.schedule_reminders
    ADD CONSTRAINT schedule_reminders_schedule_id_fkey FOREIGN KEY (schedule_id) REFERENCES public.schedules(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.schedule_reminders
    ADD CONSTRAINT schedule_reminders_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.schedule_revisions
    ADD CONSTRAINT schedule_revisions_changed_by_fkey FOREIGN KEY (changed_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.schedule_revisions
    ADD CONSTRAINT schedule_revisions_schedule_id_fkey FOREIGN KEY (schedule_id) REFERENCES public.schedules(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.schedules
    ADD CONSTRAINT schedules_approved_by_fkey FOREIGN KEY (approved_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.schedules
    ADD CONSTRAINT schedules_calendar_id_fkey FOREIGN KEY (calendar_id) REFERENCES public.calendars(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.schedules
    ADD CONSTRAINT schedules_cancelled_by_fkey FOREIGN KEY (cancelled_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.schedules
    ADD CONSTRAINT schedules_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.schedules
    ADD CONSTRAINT schedules_organizer_id_fkey FOREIGN KEY (organizer_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.schedules
    ADD CONSTRAINT schedules_parent_schedule_id_fkey FOREIGN KEY (parent_schedule_id) REFERENCES public.schedules(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.schedules
    ADD CONSTRAINT schedules_recurring_parent_id_fkey FOREIGN KEY (recurring_parent_id) REFERENCES public.schedules(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.schedules
    ADD CONSTRAINT schedules_route_id_fkey FOREIGN KEY (route_id) REFERENCES public.transport_routes(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.schedules
    ADD CONSTRAINT schedules_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.institute_admin_invitations
    ADD CONSTRAINT institute_admin_invitations_activated_user_id_fkey FOREIGN KEY (activated_user_id) REFERENCES auth.users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.institute_admin_invitations
    ADD CONSTRAINT institute_admin_invitations_invited_by_fkey FOREIGN KEY (invited_by) REFERENCES public.platform_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.institute_admin_invitations
    ADD CONSTRAINT institute_admin_invitations_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.institute_agreements
    ADD CONSTRAINT institute_agreements_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.platform_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.institute_backup_archives
    ADD CONSTRAINT institute_backup_archives_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.institute_backup_archives
    ADD CONSTRAINT institute_backup_archives_restored_by_fkey FOREIGN KEY (restored_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.institute_backup_archives
    ADD CONSTRAINT institute_backup_archives_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.institute_backup_archives
    ADD CONSTRAINT institute_backup_archives_verified_by_fkey FOREIGN KEY (verified_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.institute_backup_schedules
    ADD CONSTRAINT institute_backup_schedules_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.institute_backup_schedules
    ADD CONSTRAINT institute_backup_schedules_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.institute_domains
    ADD CONSTRAINT institute_domains_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.institute_feature_overrides
    ADD CONSTRAINT institute_feature_overrides_feature_key_fkey FOREIGN KEY (feature_key) REFERENCES public.subscription_features(feature_key) ON DELETE CASCADE;

ALTER TABLE ONLY public.institute_feature_overrides
    ADD CONSTRAINT institute_feature_overrides_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.institute_feature_overrides
    ADD CONSTRAINT institute_feature_overrides_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.platform_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.institute_integration_connectors
    ADD CONSTRAINT institute_integration_connectors_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.institute_integration_connectors
    ADD CONSTRAINT institute_integration_connectors_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.institute_mail_subscriptions
    ADD CONSTRAINT institute_mail_subscriptions_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.institute_mail_subscriptions
    ADD CONSTRAINT institute_mail_subscriptions_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.institute_mail_subscriptions
    ADD CONSTRAINT institute_mail_subscriptions_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.institute_storage_usage
    ADD CONSTRAINT institute_storage_usage_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.institute_subscriptions
    ADD CONSTRAINT institute_subscriptions_plan_id_fkey FOREIGN KEY (plan_id) REFERENCES public.subscription_plans(id) ON DELETE RESTRICT;

ALTER TABLE ONLY public.institute_subscriptions
    ADD CONSTRAINT institute_subscriptions_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.institute_usage_metrics
    ADD CONSTRAINT institute_usage_metrics_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.institute_webhook_deliveries
    ADD CONSTRAINT institute_webhook_deliveries_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.institute_webhook_deliveries
    ADD CONSTRAINT institute_webhook_deliveries_webhook_id_fkey FOREIGN KEY (webhook_id) REFERENCES public.institute_webhook_endpoints(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.institute_webhook_endpoints
    ADD CONSTRAINT institute_webhook_endpoints_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.institute_webhook_endpoints
    ADD CONSTRAINT institute_webhook_endpoints_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.institutes
    ADD CONSTRAINT institutes_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.institutes
    ADD CONSTRAINT institutes_suspended_by_fkey FOREIGN KEY (suspended_by) REFERENCES public.platform_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.institutes
    ADD CONSTRAINT institutes_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.section_subject_teachers
    ADD CONSTRAINT section_subject_teachers_class_id_fkey FOREIGN KEY (class_id) REFERENCES public.academic_classes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.section_subject_teachers
    ADD CONSTRAINT section_subject_teachers_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.section_subject_teachers
    ADD CONSTRAINT section_subject_teachers_section_id_fkey FOREIGN KEY (section_id) REFERENCES public.academic_sections(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.section_subject_teachers
    ADD CONSTRAINT section_subject_teachers_subject_id_fkey FOREIGN KEY (subject_id) REFERENCES public.academic_subjects(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.section_subject_teachers
    ADD CONSTRAINT section_subject_teachers_teacher_id_fkey FOREIGN KEY (teacher_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.sms_gateway_automation_rules
    ADD CONSTRAINT sms_gateway_automation_rules_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.sms_gateway_automation_rules
    ADD CONSTRAINT sms_gateway_automation_rules_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.sms_gateway_automation_rules
    ADD CONSTRAINT sms_gateway_automation_rules_template_id_fkey FOREIGN KEY (template_id) REFERENCES public.sms_gateway_templates(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.sms_gateway_devices
    ADD CONSTRAINT sms_gateway_devices_registered_by_fkey FOREIGN KEY (registered_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.sms_gateway_devices
    ADD CONSTRAINT sms_gateway_devices_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.sms_gateway_messages
    ADD CONSTRAINT sms_gateway_messages_automation_rule_id_fkey FOREIGN KEY (automation_rule_id) REFERENCES public.sms_gateway_automation_rules(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.sms_gateway_messages
    ADD CONSTRAINT sms_gateway_messages_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.sms_gateway_messages
    ADD CONSTRAINT sms_gateway_messages_template_id_fkey FOREIGN KEY (template_id) REFERENCES public.sms_gateway_templates(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.sms_gateway_sims
    ADD CONSTRAINT sms_gateway_sims_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.sms_gateway_templates
    ADD CONSTRAINT sms_gateway_templates_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.sms_gateway_templates
    ADD CONSTRAINT sms_gateway_templates_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.sprint_action_items
    ADD CONSTRAINT sprint_action_items_linked_work_item_id_fkey FOREIGN KEY (linked_work_item_id) REFERENCES public.work_items(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.sprint_action_items
    ADD CONSTRAINT sprint_action_items_owner_id_fkey FOREIGN KEY (owner_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.sprint_action_items
    ADD CONSTRAINT sprint_action_items_retrospective_id_fkey FOREIGN KEY (retrospective_id) REFERENCES public.sprint_retrospectives(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.sprint_action_items
    ADD CONSTRAINT sprint_action_items_source_entry_id_fkey FOREIGN KEY (source_entry_id) REFERENCES public.sprint_retrospective_entries(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.sprint_action_items
    ADD CONSTRAINT sprint_action_items_team_id_fkey FOREIGN KEY (team_id) REFERENCES public.work_teams(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.sprint_blockers
    ADD CONSTRAINT sprint_blockers_owner_id_fkey FOREIGN KEY (owner_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.sprint_blockers
    ADD CONSTRAINT sprint_blockers_reporter_id_fkey FOREIGN KEY (reporter_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.sprint_blockers
    ADD CONSTRAINT sprint_blockers_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.sprint_blockers
    ADD CONSTRAINT sprint_blockers_sprint_id_fkey FOREIGN KEY (sprint_id) REFERENCES public.work_sprints(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.sprint_blockers
    ADD CONSTRAINT sprint_blockers_work_item_id_fkey FOREIGN KEY (work_item_id) REFERENCES public.work_items(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.sprint_member_availability
    ADD CONSTRAINT sprint_member_availability_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.sprint_member_availability
    ADD CONSTRAINT sprint_member_availability_sprint_id_fkey FOREIGN KEY (sprint_id) REFERENCES public.work_sprints(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.sprint_member_availability
    ADD CONSTRAINT sprint_member_availability_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.sprint_member_capacities
    ADD CONSTRAINT sprint_member_capacities_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.sprint_member_capacities
    ADD CONSTRAINT sprint_member_capacities_sprint_id_fkey FOREIGN KEY (sprint_id) REFERENCES public.work_sprints(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.sprint_member_capacities
    ADD CONSTRAINT sprint_member_capacities_team_id_fkey FOREIGN KEY (team_id) REFERENCES public.work_teams(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.sprint_member_capacities
    ADD CONSTRAINT sprint_member_capacities_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.sprint_members
    ADD CONSTRAINT sprint_members_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.sprint_members
    ADD CONSTRAINT sprint_members_sprint_id_fkey FOREIGN KEY (sprint_id) REFERENCES public.work_sprints(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.sprint_members
    ADD CONSTRAINT sprint_members_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.sprint_retrospective_comments
    ADD CONSTRAINT sprint_retrospective_comments_author_id_fkey FOREIGN KEY (author_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.sprint_retrospective_comments
    ADD CONSTRAINT sprint_retrospective_comments_entry_id_fkey FOREIGN KEY (entry_id) REFERENCES public.sprint_retrospective_entries(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.sprint_retrospective_comments
    ADD CONSTRAINT sprint_retrospective_comments_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.sprint_retrospective_entries
    ADD CONSTRAINT sprint_retrospective_entries_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.sprint_retrospective_entries
    ADD CONSTRAINT sprint_retrospective_entries_retrospective_id_fkey FOREIGN KEY (retrospective_id) REFERENCES public.sprint_retrospectives(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.sprint_retrospective_entries
    ADD CONSTRAINT sprint_retrospective_entries_team_id_fkey FOREIGN KEY (team_id) REFERENCES public.work_teams(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.sprint_retrospective_entry_votes
    ADD CONSTRAINT sprint_retrospective_entry_votes_entry_id_fkey FOREIGN KEY (entry_id) REFERENCES public.sprint_retrospective_entries(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.sprint_retrospective_entry_votes
    ADD CONSTRAINT sprint_retrospective_entry_votes_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.sprint_retrospective_feedback
    ADD CONSTRAINT sprint_retrospective_feedback_retrospective_id_fkey FOREIGN KEY (retrospective_id) REFERENCES public.sprint_retrospectives(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.sprint_retrospective_feedback
    ADD CONSTRAINT sprint_retrospective_feedback_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.sprint_retrospective_history
    ADD CONSTRAINT sprint_retrospective_history_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.sprint_retrospective_history
    ADD CONSTRAINT sprint_retrospective_history_retrospective_id_fkey FOREIGN KEY (retrospective_id) REFERENCES public.sprint_retrospectives(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.sprint_retrospective_participants
    ADD CONSTRAINT sprint_retrospective_participants_retrospective_id_fkey FOREIGN KEY (retrospective_id) REFERENCES public.sprint_retrospectives(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.sprint_retrospective_participants
    ADD CONSTRAINT sprint_retrospective_participants_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.sprint_retrospectives
    ADD CONSTRAINT sprint_retrospectives_facilitator_id_fkey FOREIGN KEY (facilitator_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.sprint_retrospectives
    ADD CONSTRAINT sprint_retrospectives_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.sprint_retrospectives
    ADD CONSTRAINT sprint_retrospectives_sprint_id_fkey FOREIGN KEY (sprint_id) REFERENCES public.work_sprints(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.sprint_workload_reassignments
    ADD CONSTRAINT sprint_workload_reassignments_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.sprint_workload_reassignments
    ADD CONSTRAINT sprint_workload_reassignments_from_user_id_fkey FOREIGN KEY (from_user_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.sprint_workload_reassignments
    ADD CONSTRAINT sprint_workload_reassignments_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.sprint_workload_reassignments
    ADD CONSTRAINT sprint_workload_reassignments_sprint_id_fkey FOREIGN KEY (sprint_id) REFERENCES public.work_sprints(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.sprint_workload_reassignments
    ADD CONSTRAINT sprint_workload_reassignments_to_user_id_fkey FOREIGN KEY (to_user_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.sprint_workload_reassignments
    ADD CONSTRAINT sprint_workload_reassignments_work_item_id_fkey FOREIGN KEY (work_item_id) REFERENCES public.work_items(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.student_achievements
    ADD CONSTRAINT student_achievements_achievement_id_fkey FOREIGN KEY (achievement_id) REFERENCES public.achievements(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.student_achievements
    ADD CONSTRAINT student_achievements_approved_by_fkey FOREIGN KEY (approved_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.student_achievements
    ADD CONSTRAINT student_achievements_awarded_by_fkey FOREIGN KEY (awarded_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.student_achievements
    ADD CONSTRAINT student_achievements_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.student_achievements
    ADD CONSTRAINT student_achievements_nominated_by_fkey FOREIGN KEY (nominated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.student_achievements
    ADD CONSTRAINT student_achievements_revoked_by_fkey FOREIGN KEY (revoked_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.student_achievements
    ADD CONSTRAINT student_achievements_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id);

ALTER TABLE ONLY public.student_achievements
    ADD CONSTRAINT student_achievements_student_id_fkey FOREIGN KEY (student_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.student_achievements
    ADD CONSTRAINT student_achievements_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.student_class_assignments
    ADD CONSTRAINT student_class_assignments_class_id_fkey FOREIGN KEY (class_id) REFERENCES public.academic_classes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.student_class_assignments
    ADD CONSTRAINT student_class_assignments_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.student_class_assignments
    ADD CONSTRAINT student_class_assignments_section_id_fkey FOREIGN KEY (section_id) REFERENCES public.academic_sections(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.student_class_assignments
    ADD CONSTRAINT student_class_assignments_student_id_fkey FOREIGN KEY (student_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.student_fee_invoices
    ADD CONSTRAINT student_fee_invoices_fee_structure_id_fkey FOREIGN KEY (fee_structure_id) REFERENCES public.student_fee_structures(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.student_fee_invoices
    ADD CONSTRAINT student_fee_invoices_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.student_fee_invoices
    ADD CONSTRAINT student_fee_invoices_student_id_fkey FOREIGN KEY (student_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.student_fee_payments
    ADD CONSTRAINT student_fee_payments_invoice_id_fkey FOREIGN KEY (invoice_id) REFERENCES public.student_fee_invoices(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.student_fee_payments
    ADD CONSTRAINT student_fee_payments_recorded_by_fkey FOREIGN KEY (recorded_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.student_fee_payments
    ADD CONSTRAINT student_fee_payments_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.student_fee_payments
    ADD CONSTRAINT student_fee_payments_status_updated_by_fkey FOREIGN KEY (status_updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.student_fee_payments
    ADD CONSTRAINT student_fee_payments_student_id_fkey FOREIGN KEY (student_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.student_fee_structures
    ADD CONSTRAINT student_fee_structures_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.subjects
    ADD CONSTRAINT subjects_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.subjects
    ADD CONSTRAINT subjects_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id);

ALTER TABLE ONLY public.subjects
    ADD CONSTRAINT subjects_teacher_id_fkey FOREIGN KEY (teacher_id) REFERENCES public.profiles(id);

ALTER TABLE ONLY public.subjects
    ADD CONSTRAINT subjects_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.subscription_events
    ADD CONSTRAINT subscription_events_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.subscription_events
    ADD CONSTRAINT subscription_events_subscription_id_fkey FOREIGN KEY (subscription_id) REFERENCES public.institute_subscriptions(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.subscription_invoices
    ADD CONSTRAINT subscription_invoices_plan_id_fkey FOREIGN KEY (plan_id) REFERENCES public.subscription_plans(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.subscription_invoices
    ADD CONSTRAINT subscription_invoices_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.subscription_invoices
    ADD CONSTRAINT subscription_invoices_subscription_id_fkey FOREIGN KEY (subscription_id) REFERENCES public.institute_subscriptions(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.subscription_payments
    ADD CONSTRAINT subscription_payments_invoice_id_fkey FOREIGN KEY (invoice_id) REFERENCES public.subscription_invoices(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.subscription_payments
    ADD CONSTRAINT subscription_payments_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.subscription_plan_features
    ADD CONSTRAINT subscription_plan_features_feature_key_fkey FOREIGN KEY (feature_key) REFERENCES public.subscription_features(feature_key) ON DELETE CASCADE;

ALTER TABLE ONLY public.subscription_plan_features
    ADD CONSTRAINT subscription_plan_features_plan_id_fkey FOREIGN KEY (plan_id) REFERENCES public.subscription_plans(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.subscription_plans
    ADD CONSTRAINT subscription_plans_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.subscription_plans
    ADD CONSTRAINT subscription_plans_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.support_access_approvals
    ADD CONSTRAINT support_access_approvals_approved_by_fkey FOREIGN KEY (approved_by) REFERENCES public.platform_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.support_access_approvals
    ADD CONSTRAINT support_access_approvals_requested_by_fkey FOREIGN KEY (requested_by) REFERENCES public.platform_users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.support_access_approvals
    ADD CONSTRAINT support_access_approvals_session_id_fkey FOREIGN KEY (session_id) REFERENCES public.support_sessions(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.support_session_events
    ADD CONSTRAINT support_session_events_platform_user_id_fkey FOREIGN KEY (platform_user_id) REFERENCES public.platform_users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.support_session_events
    ADD CONSTRAINT support_session_events_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.support_session_events
    ADD CONSTRAINT support_session_events_session_id_fkey FOREIGN KEY (session_id) REFERENCES public.support_sessions(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.support_session_permissions
    ADD CONSTRAINT support_session_permissions_session_id_fkey FOREIGN KEY (session_id) REFERENCES public.support_sessions(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.support_sessions
    ADD CONSTRAINT support_sessions_ended_by_fkey FOREIGN KEY (ended_by) REFERENCES public.platform_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.support_sessions
    ADD CONSTRAINT support_sessions_platform_user_id_fkey FOREIGN KEY (platform_user_id) REFERENCES public.platform_users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.support_sessions
    ADD CONSTRAINT support_sessions_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.support_sessions
    ADD CONSTRAINT support_sessions_target_user_id_fkey FOREIGN KEY (target_user_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.support_sessions
    ADD CONSTRAINT support_sessions_ticket_id_fkey FOREIGN KEY (ticket_id) REFERENCES public.it_support_tickets(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.support_tickets
    ADD CONSTRAINT support_tickets_assigned_to_id_fkey FOREIGN KEY (assigned_to_id) REFERENCES public.master_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.support_tickets
    ADD CONSTRAINT support_tickets_partner_id_fkey FOREIGN KEY (partner_id) REFERENCES public.master_partners(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.system_config
    ADD CONSTRAINT system_config_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.master_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.system_configurations
    ADD CONSTRAINT system_configurations_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.system_configurations
    ADD CONSTRAINT system_configurations_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.system_configurations
    ADD CONSTRAINT system_configurations_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.team_xp_profiles
    ADD CONSTRAINT team_xp_profiles_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.master_users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.thread_participants
    ADD CONSTRAINT thread_participants_thread_id_fkey FOREIGN KEY (thread_id) REFERENCES public.message_threads(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.thread_participants
    ADD CONSTRAINT thread_participants_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.master_users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.ticket_messages
    ADD CONSTRAINT ticket_messages_sender_id_fkey FOREIGN KEY (sender_id) REFERENCES public.master_users(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.ticket_messages
    ADD CONSTRAINT ticket_messages_ticket_id_fkey FOREIGN KEY (ticket_id) REFERENCES public.support_tickets(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.timetable
    ADD CONSTRAINT timetable_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.timetable
    ADD CONSTRAINT timetable_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id);

ALTER TABLE ONLY public.timetable
    ADD CONSTRAINT timetable_subject_id_fkey FOREIGN KEY (subject_id) REFERENCES public.subjects(id);

ALTER TABLE ONLY public.timetable
    ADD CONSTRAINT timetable_teacher_id_fkey FOREIGN KEY (teacher_id) REFERENCES public.profiles(id);

ALTER TABLE ONLY public.timetable
    ADD CONSTRAINT timetable_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.transport_route_stops
    ADD CONSTRAINT transport_route_stops_route_id_fkey FOREIGN KEY (route_id) REFERENCES public.transport_routes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.transport_route_stops
    ADD CONSTRAINT transport_route_stops_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.transport_route_stops
    ADD CONSTRAINT transport_route_stops_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.transport_routes
    ADD CONSTRAINT transport_routes_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.transport_routes
    ADD CONSTRAINT transport_routes_driver_id_fkey FOREIGN KEY (driver_id) REFERENCES public.drivers(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.transport_routes
    ADD CONSTRAINT transport_routes_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.transport_routes
    ADD CONSTRAINT transport_routes_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.transport_routes
    ADD CONSTRAINT transport_routes_vehicle_id_fkey FOREIGN KEY (vehicle_id) REFERENCES public.vehicles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.user_active_sessions
    ADD CONSTRAINT user_active_sessions_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.user_active_sessions
    ADD CONSTRAINT user_active_sessions_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.user_active_sessions
    ADD CONSTRAINT user_active_sessions_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.user_documents
    ADD CONSTRAINT user_documents_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.user_documents
    ADD CONSTRAINT user_documents_deleted_by_id_fkey FOREIGN KEY (deleted_by_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.user_documents
    ADD CONSTRAINT user_documents_folder_id_fkey FOREIGN KEY (folder_id) REFERENCES public.document_folders(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.user_documents
    ADD CONSTRAINT user_documents_responsible_person_id_fkey FOREIGN KEY (responsible_person_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.user_documents
    ADD CONSTRAINT user_documents_shared_by_id_fkey FOREIGN KEY (shared_by_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.user_documents
    ADD CONSTRAINT user_documents_shared_with_id_fkey FOREIGN KEY (shared_with_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.user_documents
    ADD CONSTRAINT user_documents_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.user_settings
    ADD CONSTRAINT user_settings_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.user_settings
    ADD CONSTRAINT user_settings_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id);

ALTER TABLE ONLY public.user_settings
    ADD CONSTRAINT user_settings_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.user_settings
    ADD CONSTRAINT user_settings_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.vault_secret_metadata
    ADD CONSTRAINT vault_secret_metadata_secret_id_fkey FOREIGN KEY (secret_id) REFERENCES vault.secrets(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.vault_secret_metadata
    ADD CONSTRAINT vault_secret_metadata_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.vault_secret_metadata
    ADD CONSTRAINT vault_secret_metadata_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.vault_secret_versions
    ADD CONSTRAINT vault_secret_versions_secret_id_fkey FOREIGN KEY (secret_id) REFERENCES vault.secrets(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.vault_secret_versions
    ADD CONSTRAINT vault_secret_versions_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.vehicle_categories
    ADD CONSTRAINT vehicle_categories_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.vehicle_trips
    ADD CONSTRAINT vehicle_trips_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.vehicle_trips
    ADD CONSTRAINT vehicle_trips_schedule_id_fkey FOREIGN KEY (schedule_id) REFERENCES public.schedules(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.vehicle_trips
    ADD CONSTRAINT vehicle_trips_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id);

ALTER TABLE ONLY public.vehicle_trips
    ADD CONSTRAINT vehicle_trips_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.vehicles
    ADD CONSTRAINT vehicles_category_id_fkey FOREIGN KEY (category_id) REFERENCES public.vehicle_categories(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.vehicles
    ADD CONSTRAINT vehicles_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.vehicles
    ADD CONSTRAINT vehicles_driver_id_fkey FOREIGN KEY (driver_id) REFERENCES public.drivers(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.vehicles
    ADD CONSTRAINT vehicles_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.vehicles
    ADD CONSTRAINT vehicles_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.visitor_visits
    ADD CONSTRAINT visitor_visits_checked_in_by_fkey FOREIGN KEY (checked_in_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.visitor_visits
    ADD CONSTRAINT visitor_visits_checked_out_by_fkey FOREIGN KEY (checked_out_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.visitor_visits
    ADD CONSTRAINT visitor_visits_host_user_id_fkey FOREIGN KEY (host_user_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.visitor_visits
    ADD CONSTRAINT visitor_visits_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.work_boards
    ADD CONSTRAINT work_boards_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.work_boards
    ADD CONSTRAINT work_boards_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.work_homework_submissions
    ADD CONSTRAINT work_homework_submissions_evaluated_by_fkey FOREIGN KEY (evaluated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.work_homework_submissions
    ADD CONSTRAINT work_homework_submissions_student_id_fkey FOREIGN KEY (student_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.work_homework_submissions
    ADD CONSTRAINT work_homework_submissions_work_item_id_fkey FOREIGN KEY (work_item_id) REFERENCES public.work_items(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.work_item_activity_logs
    ADD CONSTRAINT work_item_activity_logs_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.work_item_activity_logs
    ADD CONSTRAINT work_item_activity_logs_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.work_item_activity_logs
    ADD CONSTRAINT work_item_activity_logs_work_item_id_fkey FOREIGN KEY (work_item_id) REFERENCES public.work_items(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.work_item_assignees
    ADD CONSTRAINT work_item_assignees_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.work_item_assignees
    ADD CONSTRAINT work_item_assignees_work_item_id_fkey FOREIGN KEY (work_item_id) REFERENCES public.work_items(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.work_item_attachments
    ADD CONSTRAINT work_item_attachments_uploaded_by_fkey FOREIGN KEY (uploaded_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.work_item_attachments
    ADD CONSTRAINT work_item_attachments_work_item_id_fkey FOREIGN KEY (work_item_id) REFERENCES public.work_items(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.work_item_checklists
    ADD CONSTRAINT work_item_checklists_work_item_id_fkey FOREIGN KEY (work_item_id) REFERENCES public.work_items(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.work_item_comments
    ADD CONSTRAINT work_item_comments_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.work_item_comments
    ADD CONSTRAINT work_item_comments_work_item_id_fkey FOREIGN KEY (work_item_id) REFERENCES public.work_items(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.work_item_dependencies
    ADD CONSTRAINT work_item_dependencies_depends_on_item_id_fkey FOREIGN KEY (depends_on_item_id) REFERENCES public.work_items(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.work_item_dependencies
    ADD CONSTRAINT work_item_dependencies_work_item_id_fkey FOREIGN KEY (work_item_id) REFERENCES public.work_items(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.work_item_labels
    ADD CONSTRAINT work_item_labels_work_item_id_fkey FOREIGN KEY (work_item_id) REFERENCES public.work_items(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.work_items
    ADD CONSTRAINT work_items_approver_id_fkey FOREIGN KEY (approver_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.work_items
    ADD CONSTRAINT work_items_board_id_fkey FOREIGN KEY (board_id) REFERENCES public.work_boards(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.work_items
    ADD CONSTRAINT work_items_course_id_fkey FOREIGN KEY (course_id) REFERENCES public.courses(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.work_items
    ADD CONSTRAINT work_items_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.work_items
    ADD CONSTRAINT work_items_parent_id_fkey FOREIGN KEY (parent_id) REFERENCES public.work_items(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.work_items
    ADD CONSTRAINT work_items_reporter_id_fkey FOREIGN KEY (reporter_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.work_items
    ADD CONSTRAINT work_items_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.work_items
    ADD CONSTRAINT work_items_sprint_id_fkey FOREIGN KEY (sprint_id) REFERENCES public.work_sprints(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.work_items
    ADD CONSTRAINT work_items_team_id_fkey FOREIGN KEY (team_id) REFERENCES public.work_teams(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.work_items
    ADD CONSTRAINT work_items_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.work_sprint_daily_snapshots
    ADD CONSTRAINT work_sprint_daily_snapshots_sprint_id_fkey FOREIGN KEY (sprint_id) REFERENCES public.work_sprints(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.work_sprints
    ADD CONSTRAINT work_sprints_board_id_fkey FOREIGN KEY (board_id) REFERENCES public.work_boards(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.work_sprints
    ADD CONSTRAINT work_sprints_owner_id_fkey FOREIGN KEY (owner_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.work_sprints
    ADD CONSTRAINT work_sprints_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.work_team_activities
    ADD CONSTRAINT work_team_activities_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.work_team_activities
    ADD CONSTRAINT work_team_activities_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.work_team_activities
    ADD CONSTRAINT work_team_activities_team_id_fkey FOREIGN KEY (team_id) REFERENCES public.work_teams(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.work_team_members
    ADD CONSTRAINT work_team_members_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.work_team_members
    ADD CONSTRAINT work_team_members_team_id_fkey FOREIGN KEY (team_id) REFERENCES public.work_teams(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.work_team_members
    ADD CONSTRAINT work_team_members_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.work_teams
    ADD CONSTRAINT work_teams_lead_id_fkey FOREIGN KEY (lead_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.work_teams
    ADD CONSTRAINT work_teams_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.xp_appeals
    ADD CONSTRAINT xp_appeals_appellant_id_fkey FOREIGN KEY (appellant_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.xp_appeals
    ADD CONSTRAINT xp_appeals_resolved_by_fkey FOREIGN KEY (resolved_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.xp_appeals
    ADD CONSTRAINT xp_appeals_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.xp_approval_records
    ADD CONSTRAINT xp_approval_records_reviewer_id_fkey FOREIGN KEY (reviewer_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.xp_approval_records
    ADD CONSTRAINT xp_approval_records_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.xp_competition_participants
    ADD CONSTRAINT xp_competition_participants_competition_id_fkey FOREIGN KEY (competition_id) REFERENCES public.xp_competitions(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.xp_competition_participants
    ADD CONSTRAINT xp_competition_participants_institution_id_fkey FOREIGN KEY (institution_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.xp_competition_participants
    ADD CONSTRAINT xp_competition_participants_participant_id_fkey FOREIGN KEY (participant_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.xp_competition_participants
    ADD CONSTRAINT xp_competition_participants_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.xp_competition_participants
    ADD CONSTRAINT xp_competition_participants_team_id_fkey FOREIGN KEY (team_id) REFERENCES public.xp_competition_teams(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.xp_competition_submissions
    ADD CONSTRAINT xp_competition_submissions_competition_id_fkey FOREIGN KEY (competition_id) REFERENCES public.xp_competitions(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.xp_competition_submissions
    ADD CONSTRAINT xp_competition_submissions_evidence_document_id_fkey FOREIGN KEY (evidence_document_id) REFERENCES public.documents(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.xp_competition_submissions
    ADD CONSTRAINT xp_competition_submissions_participant_record_id_fkey FOREIGN KEY (participant_record_id) REFERENCES public.xp_competition_participants(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.xp_competition_submissions
    ADD CONSTRAINT xp_competition_submissions_reviewer_id_fkey FOREIGN KEY (reviewer_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.xp_competition_submissions
    ADD CONSTRAINT xp_competition_submissions_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.xp_competition_submissions
    ADD CONSTRAINT xp_competition_submissions_submitted_by_fkey FOREIGN KEY (submitted_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.xp_competition_team_members
    ADD CONSTRAINT xp_competition_team_members_participant_id_fkey FOREIGN KEY (participant_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.xp_competition_team_members
    ADD CONSTRAINT xp_competition_team_members_team_id_fkey FOREIGN KEY (team_id) REFERENCES public.xp_competition_teams(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.xp_competition_teams
    ADD CONSTRAINT xp_competition_teams_competition_id_fkey FOREIGN KEY (competition_id) REFERENCES public.xp_competitions(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.xp_competition_teams
    ADD CONSTRAINT xp_competition_teams_owner_id_fkey FOREIGN KEY (owner_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.xp_competition_teams
    ADD CONSTRAINT xp_competition_teams_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.xp_competitions
    ADD CONSTRAINT xp_competitions_campus_id_fkey FOREIGN KEY (campus_id) REFERENCES public.campuses(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.xp_competitions
    ADD CONSTRAINT xp_competitions_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.xp_competitions
    ADD CONSTRAINT xp_competitions_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.xp_competitions
    ADD CONSTRAINT xp_competitions_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.xp_goal_assignments
    ADD CONSTRAINT xp_goal_assignments_assignee_id_fkey FOREIGN KEY (assignee_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.xp_goal_assignments
    ADD CONSTRAINT xp_goal_assignments_goal_id_fkey FOREIGN KEY (goal_id) REFERENCES public.xp_goals(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.xp_goal_assignments
    ADD CONSTRAINT xp_goal_assignments_institution_id_fkey FOREIGN KEY (institution_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.xp_goal_assignments
    ADD CONSTRAINT xp_goal_assignments_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.xp_goal_comments
    ADD CONSTRAINT xp_goal_comments_author_id_fkey FOREIGN KEY (author_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.xp_goal_comments
    ADD CONSTRAINT xp_goal_comments_goal_id_fkey FOREIGN KEY (goal_id) REFERENCES public.xp_goals(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.xp_goal_comments
    ADD CONSTRAINT xp_goal_comments_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.xp_goal_key_results
    ADD CONSTRAINT xp_goal_key_results_goal_id_fkey FOREIGN KEY (goal_id) REFERENCES public.xp_goals(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.xp_goal_key_results
    ADD CONSTRAINT xp_goal_key_results_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.xp_goal_milestones
    ADD CONSTRAINT xp_goal_milestones_approved_by_fkey FOREIGN KEY (approved_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.xp_goal_milestones
    ADD CONSTRAINT xp_goal_milestones_goal_id_fkey FOREIGN KEY (goal_id) REFERENCES public.xp_goals(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.xp_goal_milestones
    ADD CONSTRAINT xp_goal_milestones_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.xp_goal_progress_updates
    ADD CONSTRAINT xp_goal_progress_updates_evidence_document_id_fkey FOREIGN KEY (evidence_document_id) REFERENCES public.documents(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.xp_goal_progress_updates
    ADD CONSTRAINT xp_goal_progress_updates_goal_id_fkey FOREIGN KEY (goal_id) REFERENCES public.xp_goals(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.xp_goal_progress_updates
    ADD CONSTRAINT xp_goal_progress_updates_key_result_id_fkey FOREIGN KEY (key_result_id) REFERENCES public.xp_goal_key_results(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.xp_goal_progress_updates
    ADD CONSTRAINT xp_goal_progress_updates_reviewed_by_fkey FOREIGN KEY (reviewed_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.xp_goal_progress_updates
    ADD CONSTRAINT xp_goal_progress_updates_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.xp_goal_progress_updates
    ADD CONSTRAINT xp_goal_progress_updates_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.xp_goals
    ADD CONSTRAINT xp_goals_campus_id_fkey FOREIGN KEY (campus_id) REFERENCES public.campuses(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.xp_goals
    ADD CONSTRAINT xp_goals_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.xp_goals
    ADD CONSTRAINT xp_goals_owner_id_fkey FOREIGN KEY (owner_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.xp_goals
    ADD CONSTRAINT xp_goals_reviewer_id_fkey FOREIGN KEY (reviewer_id) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.xp_goals
    ADD CONSTRAINT xp_goals_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.xp_goals
    ADD CONSTRAINT xp_goals_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.xp_leaderboard_snapshots
    ADD CONSTRAINT xp_leaderboard_snapshots_institution_id_fkey FOREIGN KEY (institution_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.xp_leaderboard_snapshots
    ADD CONSTRAINT xp_leaderboard_snapshots_recipient_id_fkey FOREIGN KEY (recipient_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.xp_leaderboard_snapshots
    ADD CONSTRAINT xp_leaderboard_snapshots_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.xp_levels
    ADD CONSTRAINT xp_levels_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.xp_module_settings
    ADD CONSTRAINT xp_module_settings_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.xp_module_settings
    ADD CONSTRAINT xp_module_settings_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.xp_reward_redemptions
    ADD CONSTRAINT xp_reward_redemptions_approved_by_fkey FOREIGN KEY (approved_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.xp_reward_redemptions
    ADD CONSTRAINT xp_reward_redemptions_delivered_by_fkey FOREIGN KEY (delivered_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.xp_reward_redemptions
    ADD CONSTRAINT xp_reward_redemptions_institution_id_fkey FOREIGN KEY (institution_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.xp_reward_redemptions
    ADD CONSTRAINT xp_reward_redemptions_recipient_id_fkey FOREIGN KEY (recipient_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.xp_reward_redemptions
    ADD CONSTRAINT xp_reward_redemptions_reward_id_fkey FOREIGN KEY (reward_id) REFERENCES public.xp_rewards(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.xp_reward_redemptions
    ADD CONSTRAINT xp_reward_redemptions_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.xp_rewards
    ADD CONSTRAINT xp_rewards_campus_id_fkey FOREIGN KEY (campus_id) REFERENCES public.campuses(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.xp_rewards
    ADD CONSTRAINT xp_rewards_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.xp_rewards
    ADD CONSTRAINT xp_rewards_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.xp_rewards
    ADD CONSTRAINT xp_rewards_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.xp_rules
    ADD CONSTRAINT xp_rules_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.xp_rules
    ADD CONSTRAINT xp_rules_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.xp_rules
    ADD CONSTRAINT xp_rules_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.xp_transactions
    ADD CONSTRAINT xp_transactions_approved_by_fkey FOREIGN KEY (approved_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.xp_transactions
    ADD CONSTRAINT xp_transactions_awarded_by_fkey FOREIGN KEY (awarded_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.xp_transactions
    ADD CONSTRAINT xp_transactions_campus_id_fkey FOREIGN KEY (campus_id) REFERENCES public.campuses(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.xp_transactions
    ADD CONSTRAINT xp_transactions_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.xp_transactions
    ADD CONSTRAINT xp_transactions_reversal_of_id_fkey FOREIGN KEY (reversal_of_id) REFERENCES public.xp_transactions(id) ON DELETE SET NULL;

ALTER TABLE ONLY public.xp_transactions
    ADD CONSTRAINT xp_transactions_institute_id_fkey FOREIGN KEY (institute_id) REFERENCES public.institutes(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.xp_transactions
    ADD CONSTRAINT xp_transactions_student_id_fkey FOREIGN KEY (student_id) REFERENCES public.profiles(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.xp_transactions
    ADD CONSTRAINT xp_transactions_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

CREATE INDEX idx_academic_classes_institute_status ON public.academic_classes USING btree (institute_id, status) WHERE (deleted_at IS NULL);

CREATE INDEX idx_academic_sections_class ON public.academic_sections USING btree (class_id, status) WHERE (deleted_at IS NULL);

CREATE INDEX idx_academic_sections_room_id ON public.academic_sections USING btree (room_id);

CREATE INDEX idx_academic_subjects_institute ON public.academic_subjects USING btree (institute_id, status) WHERE (deleted_at IS NULL);

CREATE INDEX idx_achievements_created_by ON public.achievements USING btree (created_by);

CREATE INDEX idx_achievements_institute ON public.achievements USING btree (institute_id);

CREATE INDEX idx_achievements_updated_by ON public.achievements USING btree (updated_by);

CREATE INDEX idx_agreement_acceptances_institute ON public.agreement_acceptances USING btree (institute_id, accepted_at DESC);

CREATE INDEX idx_ai_attachments_session ON public.ai_attachments USING btree (session_id);

CREATE INDEX idx_ai_attachments_user ON public.ai_attachments USING btree (user_id);

CREATE INDEX idx_ai_chat_created ON public.ai_chat_history USING btree (institute_id, created_at DESC);

CREATE INDEX idx_ai_chat_hist_institute ON public.ai_chat_history USING btree (institute_id);

CREATE INDEX idx_ai_chat_hist_user ON public.ai_chat_history USING btree (user_id);

CREATE INDEX idx_ai_chat_history_created_by ON public.ai_chat_history USING btree (created_by);

CREATE INDEX idx_ai_chat_history_session_created ON public.ai_chat_history USING btree (session_id, created_at);

CREATE INDEX idx_ai_chat_history_updated_by ON public.ai_chat_history USING btree (updated_by);

CREATE INDEX idx_ai_chat_history_user ON public.ai_chat_history USING btree (user_id);

CREATE INDEX idx_ai_chat_history_user_role ON public.ai_chat_history USING btree (user_id, role, created_at DESC);

CREATE INDEX idx_ai_chat_institute ON public.ai_chat_history USING btree (institute_id);

CREATE INDEX idx_ai_chat_session ON public.ai_chat_history USING btree (user_id, session_id, created_at DESC);

CREATE INDEX idx_ai_chat_user ON public.ai_chat_history USING btree (user_id);

CREATE INDEX idx_ai_conversations_archived ON public.ai_conversations USING btree (user_id, is_archived) WHERE (is_archived = true);

CREATE INDEX idx_ai_conversations_pinned ON public.ai_conversations USING btree (user_id, is_pinned) WHERE (is_pinned = true);

CREATE INDEX idx_ai_conversations_institute ON public.ai_conversations USING btree (institute_id);

CREATE INDEX idx_ai_conversations_institute_user ON public.ai_conversations USING btree (institute_id, user_id, updated_at DESC);

CREATE INDEX idx_ai_conversations_user ON public.ai_conversations USING btree (user_id, updated_at DESC);

CREATE INDEX idx_ai_conversations_user_archived ON public.ai_conversations USING btree (user_id, is_archived, updated_at DESC);

CREATE INDEX idx_ai_conversations_user_pinned ON public.ai_conversations USING btree (user_id, is_pinned, pinned_at DESC);

CREATE INDEX idx_ai_feedback_message ON public.ai_feedback USING btree (message_id);

CREATE INDEX idx_ai_insights_created_by ON public.ai_insights USING btree (created_by);

CREATE INDEX idx_ai_insights_institute ON public.ai_insights USING btree (institute_id);

CREATE INDEX idx_ai_insights_updated_by ON public.ai_insights USING btree (updated_by);

CREATE INDEX idx_ai_predictions_created_by ON public.ai_predictions USING btree (created_by);

CREATE INDEX idx_ai_predictions_institute ON public.ai_predictions USING btree (institute_id);

CREATE INDEX idx_ai_predictions_updated_by ON public.ai_predictions USING btree (updated_by);

CREATE INDEX idx_ai_recommendations_created_by ON public.ai_recommendations USING btree (created_by);

CREATE INDEX idx_ai_recommendations_institute ON public.ai_recommendations USING btree (institute_id);

CREATE INDEX idx_ai_recommendations_updated_by ON public.ai_recommendations USING btree (updated_by);

CREATE INDEX idx_ai_usage_logs_institute ON public.ai_usage_logs USING btree (institute_id, created_at DESC);

CREATE INDEX idx_ai_usage_logs_user ON public.ai_usage_logs USING btree (user_id, created_at DESC);

CREATE INDEX idx_api_gateway_configs_created_by ON public.api_gateway_configs USING btree (created_by);

CREATE INDEX idx_api_gateway_configs_updated_by ON public.api_gateway_configs USING btree (updated_by);

CREATE INDEX idx_api_request_logs_created_at ON public.api_request_logs USING btree (created_at);

CREATE INDEX idx_api_request_logs_created_by ON public.api_request_logs USING btree (created_by);

CREATE INDEX idx_api_request_logs_path ON public.api_request_logs USING btree (path);

CREATE INDEX idx_api_request_logs_status_code ON public.api_request_logs USING btree (status_code);

CREATE INDEX idx_api_request_logs_updated_by ON public.api_request_logs USING btree (updated_by);

CREATE INDEX idx_app_roles_created_by ON public.app_roles USING btree (created_by);

CREATE INDEX idx_app_roles_level ON public.app_roles USING btree (level);

CREATE INDEX idx_app_roles_parent ON public.app_roles USING btree (parent_role_id);

CREATE INDEX idx_app_roles_role_type ON public.app_roles USING btree (role_type);

CREATE INDEX idx_app_roles_institute_id ON public.app_roles USING btree (institute_id);

CREATE INDEX idx_app_roles_updated_by ON public.app_roles USING btree (updated_by);

CREATE INDEX idx_att_daily_institute_date_class ON public.attendance_daily_records USING btree (institute_id, attendance_date, class_id, section_id);

CREATE INDEX idx_att_daily_status ON public.attendance_daily_records USING btree (institute_id, attendance_date, status);

CREATE INDEX idx_att_daily_student_date ON public.attendance_daily_records USING btree (student_id, attendance_date);

CREATE INDEX idx_att_staff_employee ON public.attendance_staff_records USING btree (employee_id, attendance_date);

CREATE INDEX idx_att_staff_institute_date ON public.attendance_staff_records USING btree (institute_id, attendance_date, status);

CREATE INDEX idx_attendance_absent_only ON public.attendance USING btree (institute_id, date DESC) WHERE (lower(status) = 'absent'::text);

CREATE INDEX idx_attendance_created_by ON public.attendance USING btree (created_by);

CREATE INDEX idx_attendance_date ON public.attendance USING btree (institute_id, date);

CREATE INDEX idx_attendance_institute ON public.attendance USING btree (institute_id);

CREATE INDEX idx_attendance_institute_date ON public.attendance USING btree (institute_id, date DESC);

CREATE INDEX idx_attendance_student ON public.attendance USING btree (student_id);

CREATE INDEX idx_attendance_student_date ON public.attendance USING btree (student_id, date);

CREATE INDEX idx_attendance_teacher_id ON public.attendance USING btree (teacher_id);

CREATE INDEX idx_attendance_updated_by ON public.attendance USING btree (updated_by);

CREATE INDEX idx_audit_logs_created_at_desc ON public.audit_logs USING btree (created_at DESC);

CREATE INDEX idx_audit_logs_created_by ON public.audit_logs USING btree (created_by);

CREATE INDEX idx_audit_logs_event_module ON public.audit_logs USING btree (event_type, module);

CREATE INDEX idx_audit_logs_institute ON public.audit_logs USING btree (institute_id);

CREATE INDEX idx_audit_logs_institute_history ON public.audit_logs USING btree (institute_id, created_at DESC);

CREATE INDEX idx_audit_logs_updated_by ON public.audit_logs USING btree (updated_by);

CREATE INDEX idx_audit_logs_user ON public.audit_logs USING btree (user_id);

CREATE INDEX idx_audit_logs_user_history ON public.audit_logs USING btree (user_id, created_at DESC);

CREATE INDEX idx_audit_logs_user_id ON public.audit_logs USING btree (user_id);

CREATE INDEX idx_block_users_blocked ON public.blocked_users USING btree (blocked_id);

CREATE INDEX idx_block_users_blocker ON public.blocked_users USING btree (blocker_id);

CREATE INDEX idx_blocked_users_blocked ON public.blocked_users USING btree (blocked_id);

CREATE INDEX idx_blocked_users_blocker ON public.blocked_users USING btree (blocker_id);

CREATE INDEX idx_blocked_users_created_by ON public.blocked_users USING btree (created_by);

CREATE INDEX idx_blocked_users_institute ON public.blocked_users USING btree (institute_id);

CREATE INDEX idx_blocked_users_updated_by ON public.blocked_users USING btree (updated_by);

CREATE INDEX idx_buildings_institute_status ON public.buildings USING btree (institute_id, status) WHERE (deleted_at IS NULL);

CREATE INDEX idx_buildings_type ON public.buildings USING btree (institute_id, building_type) WHERE (deleted_at IS NULL);

CREATE INDEX idx_calendar_members_user ON public.calendar_members USING btree (user_id, calendar_id);

CREATE INDEX idx_calendar_start ON public.calendar_events USING btree (start_at) WHERE (deleted_at IS NULL);

CREATE INDEX idx_calendars_institute_owner ON public.calendars USING btree (institute_id, owner_id);

CREATE INDEX idx_calendars_type ON public.calendars USING btree (type);

CREATE INDEX idx_call_sess_caller ON public.call_sessions USING btree (caller_id);

CREATE INDEX idx_call_sessions_callee ON public.call_sessions USING btree (callee_id, started_at DESC);

CREATE INDEX idx_call_sessions_created_by ON public.call_sessions USING btree (created_by);

CREATE INDEX idx_call_sessions_institute ON public.call_sessions USING btree (institute_id, started_at DESC);

CREATE INDEX idx_call_sessions_updated_by ON public.call_sessions USING btree (updated_by);

CREATE INDEX idx_campuses_institute_status ON public.campuses USING btree (institute_id, status) WHERE (deleted_at IS NULL);

CREATE INDEX idx_categories_institute ON public.categories USING btree (institute_id);

CREATE UNIQUE INDEX idx_categories_unique_type_name ON public.categories USING btree (type, lower((name)::text));

CREATE INDEX idx_class_subject_class ON public.class_subject_assignments USING btree (class_id);

CREATE INDEX idx_class_subject_section ON public.class_subject_assignments USING btree (section_id);

CREATE INDEX idx_class_teacher_class ON public.class_teacher_assignments USING btree (class_id);

CREATE INDEX idx_class_teacher_teacher ON public.class_teacher_assignments USING btree (teacher_id);

CREATE INDEX idx_comm_attempts_queue ON public.communication_message_attempts USING btree (queue_id, attempt_number DESC);

CREATE INDEX idx_comm_channel_cfg_institute ON public.communication_channel_configs USING btree (institute_id, channel, is_enabled);

CREATE INDEX idx_comm_delivery_rules_lookup ON public.communication_delivery_rules USING btree (institute_id, message_type, channel, is_active);

CREATE INDEX idx_comm_events_queue ON public.communication_delivery_events USING btree (queue_id, created_at);

CREATE INDEX idx_comm_mq_provider_msg ON public.communication_message_queue USING btree (provider_message_id) WHERE (provider_message_id IS NOT NULL);

CREATE INDEX idx_comm_mq_institute_status_channel ON public.communication_message_queue USING btree (institute_id, status, channel, created_at DESC);

CREATE INDEX idx_comm_mq_source ON public.communication_message_queue USING btree (institute_id, source_module, source_entity_id);

CREATE INDEX idx_comm_mq_worker_claim ON public.communication_message_queue USING btree (status, next_attempt_at, scheduled_at, priority) WHERE ((status)::text = ANY (ARRAY[('QUEUED'::character varying)::text, ('SCHEDULED'::character varying)::text, ('RETRY_PENDING'::character varying)::text, ('PROCESSING'::character varying)::text]));

CREATE INDEX idx_comm_schedules_due ON public.communication_schedules USING btree (status, next_run_at) WHERE ((status)::text = 'ACTIVE'::text);

CREATE INDEX idx_contact_assign_history_query ON public.contact_assignment_history USING btree (query_id, created_at DESC);

CREATE INDEX idx_contact_attachments_query ON public.contact_enquiry_attachments USING btree (query_id, created_at);

CREATE INDEX idx_contact_messages_public_filter ON public.contact_enquiry_messages USING btree (query_id, is_internal, is_draft, created_at);

CREATE INDEX idx_contact_messages_query_time ON public.contact_enquiry_messages USING btree (query_id, created_at);

CREATE INDEX idx_contact_queries_assigned_to ON public.contact_queries USING btree (assigned_to, status) WHERE (assigned_to IS NOT NULL);

CREATE INDEX idx_contact_queries_category_dept ON public.contact_queries USING btree (institute_id, category_code, department_code);

CREATE INDEX idx_contact_queries_created_by ON public.contact_queries USING btree (created_by);

CREATE INDEX idx_contact_queries_institute_status ON public.contact_queries USING btree (institute_id, status, created_at DESC);

CREATE INDEX idx_contact_queries_sla_due ON public.contact_queries USING btree (institute_id, sla_status, resolution_due_at);

CREATE INDEX idx_contact_queries_updated_by ON public.contact_queries USING btree (updated_by);

CREATE INDEX idx_contact_sla_institute_active ON public.contact_sla_policies USING btree (institute_id, is_active, is_default);

CREATE INDEX idx_contact_tracking_otps_ref ON public.contact_tracking_otps USING btree (reference_number, created_at DESC);

CREATE INDEX idx_courses_created_by ON public.courses USING btree (created_by);

CREATE INDEX idx_courses_featured ON public.courses USING btree (institute_id, is_featured) WHERE (deleted_at IS NULL);

CREATE INDEX idx_courses_lms_discovery ON public.courses USING btree (institute_id, publication_status, learning_mode, class_id, section_id, subject_id, difficulty_level) WHERE (deleted_at IS NULL);

CREATE INDEX idx_courses_institute ON public.courses USING btree (institute_id);

CREATE INDEX idx_courses_updated_by ON public.courses USING btree (updated_by);

CREATE INDEX idx_devices_building_floor_room ON public.devices USING btree (building_id, floor_id, room_id);

CREATE INDEX idx_devices_gateway_id ON public.devices USING btree (gateway_id);

CREATE INDEX idx_devices_health_status ON public.devices USING btree (institute_id, health_status);

CREATE INDEX idx_devices_profile_id ON public.devices USING btree (profile_id);

CREATE INDEX idx_devices_institute_id ON public.devices USING btree (institute_id);

CREATE INDEX idx_devices_status ON public.devices USING btree (is_online, operational_status);

CREATE INDEX idx_devices_type ON public.devices USING btree (device_type_id);

CREATE INDEX idx_doc_approvals_institute_status ON public.document_approvals USING btree (institute_id, status, submitted_at DESC);

CREATE INDEX idx_doc_recent_user_accessed ON public.document_recent_activity USING btree (user_id, accessed_at DESC);

CREATE INDEX idx_doc_requests_institute_status ON public.document_requests USING btree (institute_id, status, created_at DESC);

CREATE INDEX idx_doc_shares_doc_target ON public.document_shares USING btree (document_id, target_id);

CREATE INDEX idx_doc_shares_institute_target ON public.document_shares USING btree (institute_id, target_id);

CREATE INDEX idx_document_activity_logs_doc ON public.document_activity_logs USING btree (document_id, created_at DESC);

CREATE INDEX idx_document_activity_logs_institute ON public.document_activity_logs USING btree (institute_id, created_at DESC);

CREATE INDEX idx_document_approvals_institute ON public.document_approvals USING btree (institute_id, status);

CREATE INDEX idx_document_favorites_user ON public.document_favorites USING btree (user_id, institute_id);

CREATE INDEX idx_document_folders_is_deleted ON public.document_folders USING btree (institute_id, is_deleted);

CREATE INDEX idx_document_folders_owner ON public.document_folders USING btree (institute_id, owner_id) WHERE (COALESCE(is_deleted, false) = false);

CREATE INDEX idx_document_folders_institute_parent ON public.document_folders USING btree (institute_id, parent_id);

CREATE INDEX idx_document_recent_user ON public.document_recent_activity USING btree (user_id, accessed_at DESC);

CREATE INDEX idx_document_requests_institute ON public.document_requests USING btree (institute_id, status);

CREATE INDEX idx_document_shares_doc ON public.document_shares USING btree (document_id);

CREATE INDEX idx_document_shares_folder_target ON public.document_shares USING btree (folder_id, institute_id, share_type, target_id) WHERE (folder_id IS NOT NULL);

CREATE INDEX idx_document_shares_target ON public.document_shares USING btree (institute_id, share_type, target_id);

CREATE INDEX idx_document_versions_doc ON public.document_versions USING btree (document_id, version_number DESC);

CREATE INDEX idx_documents_created_by ON public.documents USING btree (created_by);

CREATE INDEX idx_documents_institute_user ON public.documents USING btree (institute_id, user_id);

CREATE INDEX idx_documents_updated_by ON public.documents USING btree (updated_by);

CREATE INDEX idx_documents_user ON public.documents USING btree (user_id);

CREATE INDEX idx_documents_user_id ON public.documents USING btree (user_id);

CREATE INDEX idx_drivers_created_by ON public.drivers USING btree (created_by);

CREATE INDEX idx_drivers_profile_id ON public.drivers USING btree (profile_id);

CREATE INDEX idx_drivers_institute ON public.drivers USING btree (institute_id);

CREATE INDEX idx_drivers_updated_by ON public.drivers USING btree (updated_by);

CREATE INDEX idx_drivers_vehicle ON public.drivers USING btree (assigned_vehicle_id);

CREATE INDEX idx_emp_onb_candidate ON public.employee_onboarding USING btree (institute_id, candidate_id);

CREATE INDEX idx_emp_onb_dept ON public.employee_onboarding USING btree (institute_id, department);

CREATE INDEX idx_emp_onb_institute_stage ON public.employee_onboarding USING btree (institute_id, stage) WHERE (is_deleted = false);

CREATE INDEX idx_emp_onb_institute_status ON public.employee_onboarding USING btree (institute_id, status) WHERE (is_deleted = false);

CREATE INDEX idx_employee_onboarding_joining ON public.employee_onboarding USING btree (institute_id, expected_joining_date, joining_status) WHERE (is_deleted = false);

CREATE INDEX idx_events_created_by ON public.events USING btree (created_by);

CREATE INDEX idx_events_institute ON public.events USING btree (institute_id);

CREATE INDEX idx_events_updated_by ON public.events USING btree (updated_by);

CREATE INDEX idx_exams_created_by ON public.exams USING btree (created_by);

CREATE INDEX idx_exams_exam_date ON public.exams USING btree (exam_date);

CREATE INDEX idx_exams_exam_type ON public.exams USING btree (exam_type);

CREATE INDEX idx_exams_lms_paper_builder ON public.exams USING btree (institute_id, exam_type, paper_status, course_id, subject_id, is_archived) WHERE (deleted_at IS NULL);

CREATE INDEX idx_exams_results_published_at ON public.exams USING btree (results_published_at) WHERE (results_published_at IS NOT NULL);

CREATE INDEX idx_exams_institute ON public.exams USING btree (institute_id);

CREATE INDEX idx_exams_institute_class_subject ON public.exams USING btree (institute_id, subject_id);

CREATE INDEX idx_exams_status ON public.exams USING btree (institute_id, status);

CREATE INDEX idx_exams_teacher_id ON public.exams USING btree (teacher_id);

CREATE INDEX idx_exams_updated_by ON public.exams USING btree (updated_by);

CREATE INDEX idx_fees_created_by ON public.fees USING btree (created_by);

CREATE INDEX idx_fees_due ON public.fees USING btree (institute_id, due_date);

CREATE INDEX idx_fees_institute ON public.fees USING btree (institute_id);

CREATE INDEX idx_fees_status ON public.fees USING btree (institute_id, status);

CREATE INDEX idx_fees_student ON public.fees USING btree (student_id);

CREATE INDEX idx_fees_updated_by ON public.fees USING btree (updated_by);

CREATE INDEX idx_fts_courses_search ON public.courses USING gin (to_tsvector('english'::regconfig, ((COALESCE(title, ''::text) || ' '::text) || COALESCE(description, ''::text))));

CREATE INDEX idx_fts_knowledge_base_search ON public.knowledge_base USING gin (to_tsvector('english'::regconfig, ((((((COALESCE(subject, ''::text) || ' '::text) || COALESCE(grade, ''::text)) || ' '::text) || COALESCE(source, ''::text)) || ' '::text) || COALESCE(content, ''::text))));

CREATE INDEX idx_fts_notices_search ON public.notices USING gin (to_tsvector('english'::regconfig, ((COALESCE(title, ''::text) || ' '::text) || COALESCE(content, ''::text))));

CREATE INDEX idx_fts_profiles_search ON public.profiles USING gin (to_tsvector('english'::regconfig, ((((COALESCE(full_name, ''::text) || ' '::text) || COALESCE(email, ''::text)) || ' '::text) || COALESCE(role, ''::text))));

CREATE INDEX idx_group_mem_institute ON public.group_members USING btree (institute_id);

CREATE INDEX idx_group_members_created_by ON public.group_members USING btree (created_by);

CREATE INDEX idx_group_members_group ON public.group_members USING btree (group_id);

CREATE INDEX idx_group_members_group_member_lookup ON public.group_members USING btree (group_id, member_id);

CREATE INDEX idx_group_members_group_role ON public.group_members USING btree (group_id, role);

CREATE INDEX idx_group_members_member ON public.group_members USING btree (member_id);

CREATE INDEX idx_group_members_member_institute ON public.group_members USING btree (member_id, institute_id);

CREATE INDEX idx_group_members_institute ON public.group_members USING btree (institute_id);

CREATE INDEX idx_group_members_updated_by ON public.group_members USING btree (updated_by);

CREATE INDEX idx_groups_created_by ON public.groups USING btree (created_by);

CREATE INDEX idx_groups_institute_id ON public.groups USING btree (institute_id);

CREATE INDEX idx_groups_updated_by ON public.groups USING btree (updated_by);

CREATE INDEX idx_grp_mem_group_id ON public.group_members USING btree (group_id);

CREATE INDEX idx_grp_mem_member_id ON public.group_members USING btree (member_id);

CREATE INDEX idx_grp_mem_user_id ON public.group_members USING btree (user_id);

CREATE INDEX idx_homework_active ON public.homework USING btree (institute_id, created_at DESC) WHERE (lower(status) = 'active'::text);

CREATE INDEX idx_homework_class ON public.homework USING btree (institute_id, class);

CREATE INDEX idx_homework_created_by ON public.homework USING btree (created_by);

CREATE INDEX idx_homework_due ON public.homework USING btree (institute_id, due_date);

CREATE INDEX idx_homework_institute ON public.homework USING btree (institute_id);

CREATE INDEX idx_homework_institute_status ON public.homework USING btree (institute_id, status);

CREATE INDEX idx_homework_teacher ON public.homework USING btree (teacher_id);

CREATE INDEX idx_homework_updated_by ON public.homework USING btree (updated_by);

CREATE INDEX idx_hr_acks_deadline ON public.hr_policy_acknowledgements USING btree (deadline, status);

CREATE INDEX idx_hr_acks_policy_ver ON public.hr_policy_acknowledgements USING btree (policy_id, version_number);

CREATE INDEX idx_hr_acks_user_status ON public.hr_policy_acknowledgements USING btree (institute_id, user_id, status);

CREATE INDEX idx_hr_act_created ON public.hr_document_activity USING btree (created_at DESC);

CREATE INDEX idx_hr_act_entity ON public.hr_document_activity USING btree (institute_id, entity_type, entity_id);

CREATE INDEX idx_hr_docs_access ON public.hr_documents USING btree (institute_id, access_level);

CREATE INDEX idx_hr_docs_category ON public.hr_documents USING btree (institute_id, category_id);

CREATE INDEX idx_hr_docs_dates ON public.hr_documents USING btree (expiry_date, review_date);

CREATE INDEX idx_hr_docs_employee ON public.hr_documents USING btree (institute_id, linked_employee_id);

CREATE INDEX idx_hr_docs_institute_status ON public.hr_documents USING btree (institute_id, status);

CREATE INDEX idx_hr_documents_institute_expiring ON public.hr_documents USING btree (institute_id, expiry_date, is_archived) WHERE (expiry_date IS NOT NULL);

CREATE INDEX idx_hr_policies_category ON public.hr_policies USING btree (institute_id, category_id);

CREATE INDEX idx_hr_policies_dates ON public.hr_policies USING btree (effective_date, review_date, expiry_date);

CREATE INDEX idx_hr_policies_owner ON public.hr_policies USING btree (institute_id, policy_owner_id);

CREATE INDEX idx_hr_policies_institute_status ON public.hr_policies USING btree (institute_id, status);

CREATE INDEX idx_hr_policies_visibility ON public.hr_policies USING btree (institute_id, status, created_by, reviewer_id);

CREATE INDEX idx_hr_training_activity_entity ON public.hr_training_activity USING btree (entity_id);

CREATE INDEX idx_hr_training_activity_institute ON public.hr_training_activity USING btree (institute_id, created_at DESC);

CREATE INDEX idx_hr_training_att_emp ON public.hr_training_attendance USING btree (employee_id);

CREATE INDEX idx_hr_training_att_session ON public.hr_training_attendance USING btree (session_id);

CREATE INDEX idx_hr_training_categories_institute ON public.hr_training_categories USING btree (institute_id);

CREATE INDEX idx_hr_training_certs_emp ON public.hr_training_certificates USING btree (employee_id);

CREATE INDEX idx_hr_training_certs_institute ON public.hr_training_certificates USING btree (institute_id);

CREATE INDEX idx_hr_training_enroll_emp ON public.hr_training_enrollments USING btree (employee_id);

CREATE INDEX idx_hr_training_enroll_prog ON public.hr_training_enrollments USING btree (program_id);

CREATE INDEX idx_hr_training_enroll_institute ON public.hr_training_enrollments USING btree (institute_id);

CREATE INDEX idx_hr_training_feedback_prog ON public.hr_training_feedback USING btree (program_id);

CREATE INDEX idx_hr_training_gaps_institute ON public.hr_training_skill_gaps USING btree (institute_id);

CREATE INDEX idx_hr_training_materials_prog ON public.hr_training_materials USING btree (program_id);

CREATE INDEX idx_hr_training_paths_institute ON public.hr_training_learning_paths USING btree (institute_id);

CREATE INDEX idx_hr_training_programs_category ON public.hr_training_programs USING btree (institute_id, category_name);

CREATE INDEX idx_hr_training_programs_dates ON public.hr_training_programs USING btree (institute_id, start_date, end_date);

CREATE INDEX idx_hr_training_programs_institute ON public.hr_training_programs USING btree (institute_id);

CREATE INDEX idx_hr_training_programs_institute_status ON public.hr_training_programs USING btree (institute_id, status);

CREATE INDEX idx_hr_training_programs_status ON public.hr_training_programs USING btree (institute_id, status);

CREATE INDEX idx_hr_training_sessions_prog ON public.hr_training_sessions USING btree (program_id);

CREATE INDEX idx_hr_training_sessions_institute_date ON public.hr_training_sessions USING btree (institute_id, session_date);

CREATE INDEX idx_infra_alerts_created_by ON public.infra_alerts USING btree (created_by);

CREATE INDEX idx_infra_alerts_institute_id ON public.infra_alerts USING btree (institute_id);

CREATE INDEX idx_infra_alerts_updated_by ON public.infra_alerts USING btree (updated_by);

CREATE INDEX idx_infra_institute_metrics_created_by ON public.infra_institute_metrics USING btree (created_by);

CREATE INDEX idx_infra_institute_metrics_institute_date ON public.infra_institute_metrics USING btree (institute_id, log_date);

CREATE INDEX idx_infra_institute_metrics_updated_by ON public.infra_institute_metrics USING btree (updated_by);

CREATE INDEX idx_infra_servers_created_by ON public.infra_servers USING btree (created_by);

CREATE INDEX idx_infra_servers_updated_by ON public.infra_servers USING btree (updated_by);

CREATE INDEX idx_infra_services_created_by ON public.infra_services USING btree (created_by);

CREATE INDEX idx_infra_services_updated_by ON public.infra_services USING btree (updated_by);

CREATE INDEX idx_it_att_ticket ON public.it_support_ticket_attachments USING btree (ticket_id);

CREATE INDEX idx_it_att_uploader ON public.it_support_ticket_attachments USING btree (uploaded_by);

CREATE INDEX idx_it_msg_sender ON public.it_support_ticket_messages USING btree (sender_id);

CREATE INDEX idx_it_msg_ticket ON public.it_support_ticket_messages USING btree (ticket_id);

CREATE INDEX idx_it_support_ticket_attachments_created_by ON public.it_support_ticket_attachments USING btree (created_by);

CREATE INDEX idx_it_support_ticket_attachments_updated_by ON public.it_support_ticket_attachments USING btree (updated_by);

CREATE INDEX idx_it_support_ticket_messages_created_by ON public.it_support_ticket_messages USING btree (created_by);

CREATE INDEX idx_it_support_ticket_messages_updated_by ON public.it_support_ticket_messages USING btree (updated_by);

CREATE INDEX idx_it_support_tickets_created_by ON public.it_support_tickets USING btree (created_by);

CREATE INDEX idx_it_support_tickets_updated_by ON public.it_support_tickets USING btree (updated_by);

CREATE INDEX idx_it_tickets_assign ON public.it_support_tickets USING btree (assigned_to_id);

CREATE INDEX idx_it_tickets_req ON public.it_support_tickets USING btree (requested_by_id);

CREATE INDEX idx_it_tickets_institute ON public.it_support_tickets USING btree (institute_id);

CREATE INDEX idx_kb_embedding_hnsw ON public.knowledge_base USING hnsw (embedding extensions.vector_cosine_ops);

CREATE INDEX idx_kb_grade ON public.knowledge_base USING btree (grade);

CREATE INDEX idx_kb_public_published ON public.knowledge_base USING btree (institute_id, is_public, status) WHERE ((is_public = true) AND ((status)::text = 'PUBLISHED'::text));

CREATE INDEX idx_kb_institute ON public.knowledge_base USING btree (institute_id);

CREATE INDEX idx_kb_subject ON public.knowledge_base USING btree (subject);

CREATE INDEX idx_knowledge_base_created_by ON public.knowledge_base USING btree (created_by);

CREATE INDEX idx_knowledge_base_updated_by ON public.knowledge_base USING btree (updated_by);

CREATE INDEX idx_lc_conv_agent ON public.live_chat_conversations USING btree (assigned_agent_id, status) WHERE (assigned_agent_id IS NOT NULL);

CREATE INDEX idx_lc_conv_ring_active ON public.live_chat_conversations USING btree (institute_id, ring_status, ring_expires_at) WHERE ((ring_status)::text = 'RINGING'::text);

CREATE INDEX idx_lc_conv_institute_status ON public.live_chat_conversations USING btree (institute_id, status, last_activity_at DESC);

CREATE INDEX idx_lc_conv_visitor ON public.live_chat_conversations USING btree (visitor_id, last_activity_at DESC);

CREATE INDEX idx_lc_msgs_conv_time ON public.live_chat_messages USING btree (conversation_id, created_at);

CREATE INDEX idx_lc_rec_lc_id ON public.live_class_recordings USING btree (live_class_id);

CREATE INDEX idx_lc_rec_institute ON public.live_class_recordings USING btree (institute_id);

CREATE INDEX idx_lc_visitors_institute_online ON public.live_chat_visitors USING btree (institute_id, is_online, last_seen_at DESC);

CREATE INDEX idx_leave_types_perf_active ON public.leave_types USING btree (institute_id, is_active, name, id);

CREATE INDEX idx_leave_types_institute ON public.leave_types USING btree (institute_id, is_active);

CREATE INDEX idx_live_class_recordings_created_by ON public.live_class_recordings USING btree (created_by);

CREATE INDEX idx_live_class_recordings_session ON public.live_class_recordings USING btree (live_class_id);

CREATE INDEX idx_live_class_recordings_updated_by ON public.live_class_recordings USING btree (updated_by);

CREATE INDEX idx_live_classes_class_id ON public.live_classes USING btree (class_id);

CREATE INDEX idx_live_classes_class_section ON public.live_classes USING btree (class_id, section_id);

CREATE INDEX idx_live_classes_created_by ON public.live_classes USING btree (created_by);

CREATE INDEX idx_live_classes_schedule_id ON public.live_classes USING btree (schedule_id);

CREATE INDEX idx_live_classes_scheduled_at ON public.live_classes USING btree (scheduled_at);

CREATE INDEX idx_live_classes_institute ON public.live_classes USING btree (institute_id);

CREATE INDEX idx_live_classes_institute_status_time ON public.live_classes USING btree (institute_id, status, created_at DESC);

CREATE INDEX idx_live_classes_section_id ON public.live_classes USING btree (section_id);

CREATE INDEX idx_live_classes_status ON public.live_classes USING btree (institute_id, status);

CREATE INDEX idx_live_classes_subject ON public.live_classes USING btree (subject_id);

CREATE INDEX idx_live_classes_subject_id ON public.live_classes USING btree (subject_id);

CREATE INDEX idx_live_classes_teacher ON public.live_classes USING btree (teacher_id);

CREATE INDEX idx_live_classes_updated_by ON public.live_classes USING btree (updated_by);

CREATE INDEX idx_lookup_keys_created_by ON public.lookup_keys USING btree (institute_id, created_by) WHERE (deleted_at IS NULL);

CREATE INDEX idx_lookup_keys_key_type ON public.lookup_keys USING btree (institute_id, key_type) WHERE (deleted_at IS NULL);

CREATE INDEX idx_lookup_keys_institute_status ON public.lookup_keys USING btree (institute_id, status) WHERE (deleted_at IS NULL);

CREATE INDEX idx_lookup_usage_key ON public.lookup_usage_registry USING btree (lookup_key_id);

CREATE INDEX idx_lookup_usage_value ON public.lookup_usage_registry USING btree (lookup_value_id);

CREATE INDEX idx_lookup_values_key_sort ON public.lookup_values USING btree (lookup_key_id, sort_order, created_at) WHERE (deleted_at IS NULL);

CREATE INDEX idx_lookup_values_institute_status ON public.lookup_values USING btree (institute_id, status) WHERE (deleted_at IS NULL);

CREATE INDEX idx_mail_sub_institute ON public.institute_mail_subscriptions USING btree (institute_id);

CREATE INDEX idx_master_audit_created ON public.master_audit_logs USING btree (created_at DESC);

CREATE UNIQUE INDEX idx_master_partners_owner_email_unique ON public.master_partners USING btree (lower(owner_email)) WHERE (deleted_at IS NULL);

CREATE INDEX idx_master_sessions_user ON public.master_sessions USING btree (user_id, is_revoked);

CREATE INDEX idx_master_storage_partner ON public.master_storage_files USING btree (partner_id, category);

CREATE INDEX idx_master_users_auth_user_id ON public.master_users USING btree (auth_user_id);

CREATE INDEX idx_master_users_email ON public.master_users USING btree (lower(email)) WHERE (deleted_at IS NULL);

CREATE INDEX idx_messages_created ON public.messages USING btree (institute_id, created_at DESC);

CREATE INDEX idx_messages_created_by ON public.messages USING btree (created_by);

CREATE INDEX idx_messages_direct_conversation ON public.messages USING btree (institute_id, sender_id, receiver_id, created_at DESC);

CREATE INDEX idx_messages_direct_timeline ON public.messages USING btree (institute_id, sender_id, receiver_id, created_at DESC) WHERE (group_id IS NULL);

CREATE INDEX idx_messages_group_created ON public.messages USING btree (group_id, created_at DESC) WHERE (group_id IS NOT NULL);

CREATE INDEX idx_messages_group_timeline ON public.messages USING btree (group_id, created_at DESC) WHERE (group_id IS NOT NULL);

CREATE INDEX idx_messages_pinned ON public.messages USING btree (institute_id, is_pinned) WHERE (is_pinned = true);

CREATE INDEX idx_messages_receiver ON public.messages USING btree (receiver_id);

CREATE INDEX idx_messages_receiver_filtered ON public.messages USING btree (receiver_id, is_read, created_at DESC);

CREATE INDEX idx_messages_reply_to_id ON public.messages USING btree (reply_to_id);

CREATE INDEX idx_messages_institute ON public.messages USING btree (institute_id);

CREATE INDEX idx_messages_sender ON public.messages USING btree (sender_id);

CREATE INDEX idx_messages_updated_by ON public.messages USING btree (updated_by);

CREATE INDEX idx_mod_req_mod ON public.module_requests USING btree (module_id);

CREATE INDEX idx_mod_req_institute ON public.module_requests USING btree (institute_id);

CREATE INDEX idx_module_categories_created_by ON public.module_categories USING btree (created_by);

CREATE INDEX idx_module_categories_updated_by ON public.module_categories USING btree (updated_by);

CREATE INDEX idx_module_requests_created_by ON public.module_requests USING btree (created_by);

CREATE INDEX idx_module_requests_updated_by ON public.module_requests USING btree (updated_by);

CREATE INDEX idx_modules_created_by ON public.modules USING btree (created_by);

CREATE INDEX idx_modules_updated_by ON public.modules USING btree (updated_by);

CREATE INDEX idx_notice_audit_notice ON public.notice_audit_logs USING btree (notice_id, created_at DESC);

CREATE INDEX idx_notice_categories_institute ON public.notice_categories USING btree (institute_id, is_active);

CREATE INDEX idx_notice_recipients_notice ON public.notice_recipients USING btree (notice_id, delivery_status);

CREATE INDEX idx_notice_recipients_user ON public.notice_recipients USING btree (user_id, is_read, is_acknowledged);

CREATE INDEX idx_notices_author ON public.notices USING btree (author_id);

CREATE INDEX idx_notices_category ON public.notices USING btree (institute_id, category);

CREATE INDEX idx_notices_created_by ON public.notices USING btree (created_by);

CREATE INDEX idx_notices_published ON public.notices USING btree (institute_id, published_at DESC);

CREATE INDEX idx_notices_institute ON public.notices USING btree (institute_id);

CREATE INDEX idx_notices_institute_published ON public.notices USING btree (institute_id, published_at DESC);

CREATE INDEX idx_notices_institute_status ON public.notices USING btree (institute_id, status, deleted_at);

CREATE INDEX idx_notices_status ON public.notices USING btree (institute_id, status);

CREATE INDEX idx_notices_updated_by ON public.notices USING btree (updated_by);

CREATE INDEX idx_notifications_created ON public.notifications USING btree (institute_id, created_at DESC);

CREATE INDEX idx_notifications_created_by ON public.notifications USING btree (created_by);

CREATE INDEX idx_notifications_read ON public.notifications USING btree (institute_id, is_read);

CREATE INDEX idx_notifications_institute ON public.notifications USING btree (institute_id);

CREATE INDEX idx_notifications_status ON public.notifications USING btree (status);

CREATE INDEX idx_notifications_unread ON public.notifications USING btree (user_id, created_at DESC) WHERE (is_read = false);

CREATE INDEX idx_notifications_updated_by ON public.notifications USING btree (updated_by);

CREATE INDEX idx_notifications_user ON public.notifications USING btree (user_id);

CREATE INDEX idx_notifications_user_filtered ON public.notifications USING btree (user_id, is_read, created_at DESC);

CREATE INDEX idx_onb_act_onb ON public.onboarding_activities USING btree (onboarding_id, created_at DESC);

CREATE INDEX idx_onb_docs_onb ON public.onboarding_documents USING btree (onboarding_id, status);

CREATE INDEX idx_onb_tasks_onb ON public.onboarding_tasks USING btree (onboarding_id, status);

CREATE INDEX idx_onboarding_docs_status ON public.onboarding_documents USING btree (institute_id, status, is_mandatory);

CREATE INDEX idx_onboarding_tasks_pending ON public.onboarding_tasks USING btree (institute_id, status, is_mandatory);

CREATE INDEX idx_password_resets_created_by ON public.password_resets USING btree (created_by);

CREATE INDEX idx_password_resets_institute ON public.password_resets USING btree (institute_id);

CREATE INDEX idx_password_resets_updated_by ON public.password_resets USING btree (updated_by);

CREATE INDEX idx_password_resets_user ON public.password_resets USING btree (user_id);

CREATE INDEX idx_payments_created_by ON public.payments USING btree (created_by);

CREATE INDEX idx_payments_fee ON public.payments USING btree (fee_id);

CREATE INDEX idx_payments_fee_id ON public.payments USING btree (fee_id);

CREATE INDEX idx_payments_gateway_ref ON public.payments USING btree (gateway_ref_id);

CREATE INDEX idx_payments_paid_at ON public.payments USING btree (paid_at);

CREATE INDEX idx_payments_pending ON public.payments USING btree (institute_id, student_id) WHERE (lower(status) = 'pending'::text);

CREATE INDEX idx_payments_institute ON public.payments USING btree (institute_id);

CREATE INDEX idx_payments_institute_id ON public.payments USING btree (institute_id);

CREATE INDEX idx_payments_institute_status ON public.payments USING btree (institute_id, status);

CREATE INDEX idx_payments_status ON public.payments USING btree (status);

CREATE INDEX idx_payments_student ON public.payments USING btree (student_id);

CREATE INDEX idx_payments_student_id ON public.payments USING btree (student_id);

CREATE INDEX idx_payments_student_status ON public.payments USING btree (student_id, status);

CREATE INDEX idx_payments_transaction_id ON public.payments USING btree (transaction_id);

CREATE INDEX idx_payments_updated_by ON public.payments USING btree (updated_by);

CREATE INDEX idx_payments_upi_txn ON public.payments USING btree (upi_transaction_id);

CREATE INDEX idx_plat_cal_range ON public.platform_calendar_events USING btree (start_at, end_at);

CREATE INDEX idx_plat_msgs_thread ON public.platform_messages USING btree (thread_id, created_at);

CREATE INDEX idx_plat_sys_alerts_created ON public.platform_system_alerts USING btree (created_at DESC);

CREATE INDEX idx_plat_sys_alerts_status ON public.platform_system_alerts USING btree (status, priority, is_read);

CREATE INDEX idx_plat_work_assignee ON public.platform_work_items USING btree (assignee_id);

CREATE INDEX idx_plat_work_status ON public.platform_work_items USING btree (status, priority, updated_at DESC);

CREATE INDEX idx_platform_admin_sessions_user_active ON public.platform_admin_sessions USING btree (platform_user_id, is_active, expires_at DESC);

CREATE INDEX idx_platform_audit_actor ON public.platform_audit_logs USING btree (actor_id, created_at DESC);

CREATE INDEX idx_platform_audit_created ON public.platform_audit_logs USING btree (created_at DESC);

CREATE INDEX idx_platform_audit_institute ON public.platform_audit_logs USING btree (target_institute_id, created_at DESC);

CREATE INDEX idx_platform_audit_session ON public.platform_audit_logs USING btree (support_session_id) WHERE (support_session_id IS NOT NULL);

CREATE INDEX idx_platform_login_history_created ON public.platform_login_history USING btree (created_at DESC);

CREATE INDEX idx_platform_login_history_user ON public.platform_login_history USING btree (platform_user_id, created_at DESC);

CREATE INDEX idx_platform_lookup_values_key ON public.platform_lookup_values USING btree (lookup_key_id, status, sort_order);

CREATE INDEX idx_platform_notif_deliveries_notif ON public.platform_notification_deliveries USING btree (notification_id, delivery_status);

CREATE INDEX idx_platform_permissions_module ON public.platform_permissions USING btree (module_key, display_order);

CREATE INDEX idx_platform_role_change_history_role ON public.platform_role_change_history USING btree (role_id, created_at DESC);

CREATE INDEX idx_platform_role_perms_role ON public.platform_role_permissions USING btree (role_id, effect);

CREATE INDEX idx_platform_setting_versions_key ON public.platform_setting_versions USING btree (setting_key, version DESC);

CREATE INDEX idx_platform_ticket_notes_ticket ON public.platform_ticket_internal_notes USING btree (ticket_id, created_at);

CREATE INDEX idx_platform_user_roles_user ON public.platform_user_roles USING btree (platform_user_id, is_active);

CREATE INDEX idx_platform_user_institute_scopes_institute ON public.platform_user_institute_scopes USING btree (institute_id);

CREATE INDEX idx_platform_users_status ON public.platform_users USING btree (status) WHERE (deleted_at IS NULL);

CREATE INDEX idx_profiles_class ON public.profiles USING btree (institute_id, class);

CREATE INDEX idx_profiles_created_at_desc ON public.profiles USING btree (created_at DESC);

CREATE INDEX idx_profiles_created_by ON public.profiles USING btree (created_by);

CREATE INDEX idx_profiles_id_institute ON public.profiles USING btree (id, institute_id);

CREATE INDEX idx_profiles_manager_id ON public.profiles USING btree (manager_id) WHERE (manager_id IS NOT NULL);

CREATE INDEX idx_profiles_perf_dept_role ON public.profiles USING btree (institute_id, department, role);

CREATE INDEX idx_profiles_perf_name_id ON public.profiles USING btree (institute_id, full_name, id);

CREATE INDEX idx_profiles_role ON public.profiles USING btree (institute_id, role);

CREATE INDEX idx_profiles_role_id ON public.profiles USING btree (role_id);

CREATE INDEX idx_profiles_institute ON public.profiles USING btree (institute_id);

CREATE INDEX idx_profiles_institute_class ON public.profiles USING btree (institute_id, class);

CREATE INDEX idx_profiles_institute_dept ON public.profiles USING btree (institute_id, department);

CREATE INDEX idx_profiles_institute_role ON public.profiles USING btree (institute_id, role);

CREATE INDEX idx_profiles_institute_role_status ON public.profiles USING btree (institute_id, role, status);

CREATE INDEX idx_profiles_status ON public.profiles USING btree (status);

CREATE INDEX idx_profiles_updated_by ON public.profiles USING btree (updated_by);

CREATE INDEX idx_profiles_ward_student ON public.profiles USING btree (ward_student_id) WHERE (ward_student_id IS NOT NULL);

CREATE INDEX idx_profiles_xp ON public.profiles USING btree (institute_id, xp_points DESC);

CREATE INDEX idx_qb_active_questions ON public.question_bank USING btree (institute_id, is_active) WHERE ((is_active = true) AND (deleted_at IS NULL));

CREATE INDEX idx_qb_class_name ON public.question_bank USING btree (class_name);

CREATE INDEX idx_qb_lms_filter ON public.question_bank USING btree (institute_id, course_id, chapter_id, subject_id, question_type, difficulty, status) WHERE (deleted_at IS NULL);

CREATE INDEX idx_qb_institute ON public.question_bank USING btree (institute_id);

CREATE INDEX idx_qb_institute_status ON public.question_bank USING btree (institute_id, status);

CREATE INDEX idx_qb_institute_type ON public.question_bank USING btree (institute_id, question_type);

CREATE INDEX idx_qb_subject ON public.question_bank USING btree (subject_id);

CREATE INDEX idx_qb_subject_diff ON public.question_bank USING btree (subject_id, difficulty);

CREATE INDEX idx_qb_teacher ON public.question_bank USING btree (teacher_id);

CREATE INDEX idx_question_bank_created_by ON public.question_bank USING btree (created_by);

CREATE INDEX idx_question_bank_updated_by ON public.question_bank USING btree (updated_by);

CREATE INDEX idx_rbac_catalog_parent ON public.rbac_permission_catalog USING btree (parent_key);

CREATE INDEX idx_rbac_catalog_portal_module ON public.rbac_permission_catalog USING btree (portal, pillar, module_id, display_order);

CREATE INDEX idx_rbac_catalog_screen ON public.rbac_permission_catalog USING btree (screen_key, resource_type);

CREATE INDEX idx_rbac_role_perms_key ON public.rbac_role_permissions USING btree (permission_key);

CREATE INDEX idx_rbac_role_perms_lookup ON public.rbac_role_permissions USING btree (role_id, is_draft);

CREATE INDEX idx_rbac_role_versions_role ON public.rbac_role_versions USING btree (role_id, version_num DESC);

CREATE INDEX idx_rbac_user_overrides_user ON public.rbac_user_overrides USING btree (user_id, expires_at);

CREATE INDEX idx_rec_activities_candidate ON public.recruitment_activities USING btree (candidate_id, created_at DESC);

CREATE INDEX idx_rec_app_job ON public.recruitment_applications USING btree (institute_id, job_id);

CREATE INDEX idx_rec_app_stage ON public.recruitment_applications USING btree (institute_id, current_stage) WHERE (is_deleted = false);

CREATE INDEX idx_rec_candidates_email ON public.recruitment_candidates USING btree (institute_id, email);

CREATE INDEX idx_rec_candidates_phone ON public.recruitment_candidates USING btree (institute_id, phone);

CREATE INDEX idx_rec_candidates_institute ON public.recruitment_candidates USING btree (institute_id) WHERE (is_deleted = false);

CREATE INDEX idx_rec_interviews_date ON public.recruitment_interviews USING btree (institute_id, scheduled_date, status);

CREATE INDEX idx_rec_jobs_dept ON public.recruitment_jobs USING btree (institute_id, department);

CREATE INDEX idx_rec_jobs_institute_status ON public.recruitment_jobs USING btree (institute_id, publishing_status) WHERE (is_deleted = false);

CREATE INDEX idx_rec_stage_history_app ON public.recruitment_stage_history USING btree (application_id);

CREATE INDEX idx_recipient_xp_wallets_institute_type ON public.recipient_xp_wallets USING btree (institute_id, recipient_type_code, lifetime_xp DESC);

CREATE INDEX idx_recruitment_apps_institute_stage ON public.recruitment_applications USING btree (institute_id, current_stage) WHERE (is_deleted = false);

CREATE INDEX idx_recruitment_interviews_date_status ON public.recruitment_interviews USING btree (institute_id, scheduled_date, status) WHERE (is_deleted = false);

CREATE INDEX idx_recruitment_jobs_public_discovery ON public.recruitment_jobs USING btree (institute_id, is_public, publishing_status, application_deadline) WHERE (is_deleted = false);

CREATE INDEX idx_recruitment_jobs_institute_status ON public.recruitment_jobs USING btree (institute_id, publishing_status) WHERE (is_deleted = false);

CREATE INDEX idx_resource_bookings_resource_timerange ON public.resource_bookings USING btree (resource_id, start_time, end_time);

CREATE INDEX idx_resource_bookings_schedule ON public.resource_bookings USING btree (schedule_id);

CREATE INDEX idx_results_created_by ON public.results USING btree (created_by);

CREATE INDEX idx_results_institute ON public.results USING btree (institute_id);

CREATE INDEX idx_results_student ON public.results USING btree (student_id);

CREATE INDEX idx_results_subject ON public.results USING btree (subject_id);

CREATE INDEX idx_results_updated_by ON public.results USING btree (updated_by);

CREATE INDEX idx_retro_comments_entry ON public.sprint_retrospective_comments USING btree (entry_id);

CREATE INDEX idx_retro_feedback_retro ON public.sprint_retrospective_feedback USING btree (retrospective_id);

CREATE INDEX idx_retro_history_retro ON public.sprint_retrospective_history USING btree (retrospective_id);

CREATE INDEX idx_retro_participants_retro ON public.sprint_retrospective_participants USING btree (retrospective_id);

CREATE INDEX idx_retro_votes_entry ON public.sprint_retrospective_entry_votes USING btree (entry_id);

CREATE INDEX idx_retro_votes_user ON public.sprint_retrospective_entry_votes USING btree (user_id);

CREATE INDEX idx_rooms_building_status ON public.rooms USING btree (building_id, operational_status) WHERE (deleted_at IS NULL);

CREATE INDEX idx_rooms_floor ON public.rooms USING btree (floor_id) WHERE (deleted_at IS NULL);

CREATE INDEX idx_rooms_type ON public.rooms USING btree (institute_id, room_type) WHERE (deleted_at IS NULL);

CREATE INDEX idx_salary_created_by ON public.salary USING btree (created_by);

CREATE INDEX idx_salary_month ON public.salary USING btree (institute_id, month);

CREATE INDEX idx_salary_month_str ON public.salary USING btree (month_str, institute_id);

CREATE INDEX idx_salary_institute ON public.salary USING btree (institute_id);

CREATE INDEX idx_salary_teacher ON public.salary USING btree (teacher_id);

CREATE INDEX idx_salary_updated_by ON public.salary USING btree (updated_by);

CREATE INDEX idx_sched_part_class_sec_subj ON public.schedule_participants USING btree (class_id, section_id, target_subject_id);

CREATE INDEX idx_sched_part_target_role ON public.schedule_participants USING btree (target_role);

CREATE UNIQUE INDEX idx_sched_part_unique_user ON public.schedule_participants USING btree (schedule_id, user_id) WHERE (user_id IS NOT NULL);

CREATE INDEX idx_schedule_comments_schedule ON public.schedule_comments USING btree (schedule_id);

CREATE INDEX idx_schedule_participants_perm ON public.schedule_participants USING btree (schedule_id, user_id, permission);

CREATE INDEX idx_schedule_participants_role_dept ON public.schedule_participants USING btree (target_role, target_department);

CREATE INDEX idx_schedule_participants_user_schedule ON public.schedule_participants USING btree (user_id, schedule_id);

CREATE INDEX idx_schedule_recurrence_exceptions ON public.schedule_recurrence USING gin (exceptions);

CREATE INDEX idx_schedule_recurrence_schedule ON public.schedule_recurrence USING btree (schedule_id);

CREATE UNIQUE INDEX idx_schedule_recurrence_schedule_id ON public.schedule_recurrence USING btree (schedule_id);

CREATE INDEX idx_schedule_reminders_user ON public.schedule_reminders USING btree (user_id, is_sent);

CREATE INDEX idx_schedule_revisions_schedule ON public.schedule_revisions USING btree (schedule_id, version);

CREATE INDEX idx_schedules_calendar_timerange ON public.schedules USING btree (calendar_id, start_time, end_time);

CREATE INDEX idx_schedules_created_by ON public.schedules USING btree (created_by);

CREATE INDEX idx_schedules_deleted_at ON public.schedules USING btree (deleted_at);

CREATE INDEX idx_schedules_organizer ON public.schedules USING btree (organizer_id);

CREATE INDEX idx_schedules_orig_instance_date ON public.schedules USING btree (original_instance_date) WHERE (original_instance_date IS NOT NULL);

CREATE INDEX idx_schedules_recurring_parent ON public.schedules USING btree (recurring_parent_id) WHERE (recurring_parent_id IS NOT NULL);

CREATE INDEX idx_schedules_route ON public.schedules USING btree (route_id);

CREATE INDEX idx_schedules_schedule_type ON public.schedules USING btree (schedule_type);

CREATE INDEX idx_schedules_institute_timerange ON public.schedules USING btree (institute_id, start_time, end_time);

CREATE INDEX idx_schedules_status ON public.schedules USING btree (status);

CREATE INDEX idx_institute_admin_invitations_institute ON public.institute_admin_invitations USING btree (institute_id, status);

CREATE INDEX idx_institute_bkp_arch_institute ON public.institute_backup_archives USING btree (institute_id, created_at DESC);

CREATE INDEX idx_institute_domains_institute ON public.institute_domains USING btree (institute_id, portal_type, is_primary);

CREATE INDEX idx_institute_int_conn_institute ON public.institute_integration_connectors USING btree (institute_id);

CREATE INDEX idx_institute_mail_subscriptions_created_by ON public.institute_mail_subscriptions USING btree (created_by);

CREATE INDEX idx_institute_mail_subscriptions_updated_by ON public.institute_mail_subscriptions USING btree (updated_by);

CREATE INDEX idx_institute_subscriptions_status_end ON public.institute_subscriptions USING btree (status, current_period_end);

CREATE INDEX idx_institute_wh_deliv_institute ON public.institute_webhook_deliveries USING btree (institute_id, created_at DESC);

CREATE INDEX idx_institute_wh_institute ON public.institute_webhook_endpoints USING btree (institute_id, is_active);

CREATE INDEX idx_institutes_created_by ON public.institutes USING btree (created_by);

CREATE INDEX idx_institutes_name ON public.institutes USING btree (name);

CREATE INDEX idx_institutes_updated_by ON public.institutes USING btree (updated_by);

CREATE INDEX idx_sec_sub_teacher_class ON public.section_subject_teachers USING btree (class_id);

CREATE INDEX idx_sec_sub_teacher_section ON public.section_subject_teachers USING btree (section_id);

CREATE INDEX idx_sec_sub_teacher_subject ON public.section_subject_teachers USING btree (subject_id);

CREATE INDEX idx_sec_sub_teacher_teacher ON public.section_subject_teachers USING btree (teacher_id);

CREATE INDEX idx_smc_sprint_team ON public.sprint_member_capacities USING btree (sprint_id, team_id);

CREATE INDEX idx_smc_user ON public.sprint_member_capacities USING btree (user_id);

CREATE INDEX idx_sms_devices_last_heartbeat ON public.sms_gateway_devices USING btree (last_heartbeat_at DESC);

CREATE INDEX idx_sms_devices_institute_status ON public.sms_gateway_devices USING btree (institute_id, status);

CREATE INDEX idx_sms_messages_lease ON public.sms_gateway_messages USING btree (status, scheduled_at, leased_until);

CREATE INDEX idx_sms_messages_ref ON public.sms_gateway_messages USING btree (institute_id, reference_id);

CREATE INDEX idx_sms_messages_institute_dir_created ON public.sms_gateway_messages USING btree (institute_id, direction, created_at DESC);

CREATE INDEX idx_sms_messages_institute_status_created ON public.sms_gateway_messages USING btree (institute_id, status, created_at DESC);

CREATE INDEX idx_sms_rules_institute_app_trigger ON public.sms_gateway_automation_rules USING btree (institute_id, application_name, trigger_event, is_active);

CREATE INDEX idx_sms_sims_institute_device ON public.sms_gateway_sims USING btree (institute_id, device_id, sim_slot_index);

CREATE INDEX idx_sms_templates_institute_active ON public.sms_gateway_templates USING btree (institute_id, is_active);

CREATE INDEX idx_sprint_action_items ON public.sprint_action_items USING btree (retrospective_id, status);

CREATE INDEX idx_sprint_action_items_key ON public.sprint_action_items USING btree (item_key);

CREATE INDEX idx_sprint_blockers_sprint ON public.sprint_blockers USING btree (sprint_id);

CREATE INDEX idx_sprint_blockers_status ON public.sprint_blockers USING btree (sprint_id, status);

CREATE INDEX idx_sprint_member_avail ON public.sprint_member_availability USING btree (sprint_id, user_id);

CREATE INDEX idx_sprint_members_sprint ON public.sprint_members USING btree (sprint_id);

CREATE INDEX idx_sprint_members_user ON public.sprint_members USING btree (user_id);

CREATE INDEX idx_sprint_retro_entries ON public.sprint_retrospective_entries USING btree (retrospective_id, category);

CREATE INDEX idx_sprint_workload_reassignments ON public.sprint_workload_reassignments USING btree (sprint_id);

CREATE INDEX idx_stud_invoices_institute_status ON public.student_fee_invoices USING btree (institute_id, status);

CREATE INDEX idx_stud_invoices_student_due ON public.student_fee_invoices USING btree (institute_id, student_id, due_date DESC);

CREATE INDEX idx_stud_payments_institute_date ON public.student_fee_payments USING btree (institute_id, payment_date DESC);

CREATE INDEX idx_student_class_class ON public.student_class_assignments USING btree (class_id);

CREATE INDEX idx_student_class_section ON public.student_class_assignments USING btree (section_id);

CREATE INDEX idx_student_class_student ON public.student_class_assignments USING btree (student_id);

CREATE INDEX idx_student_fee_invoices_due ON public.student_fee_invoices USING btree (institute_id, due_date, status);

CREATE INDEX idx_student_fee_invoices_fee_structure_id ON public.student_fee_invoices USING btree (fee_structure_id);

CREATE INDEX idx_student_fee_invoices_payment_token ON public.student_fee_invoices USING btree (payment_token);

CREATE INDEX idx_student_fee_invoices_schedule_rule ON public.student_fee_invoices USING btree (schedule_rule_id);

CREATE INDEX idx_student_fee_invoices_student ON public.student_fee_invoices USING btree (institute_id, student_id, status);

CREATE INDEX idx_student_fee_payments_student ON public.student_fee_payments USING btree (institute_id, student_id);

CREATE INDEX idx_student_fee_struct_cohort ON public.student_fee_structures USING btree (institute_id, class_grade, section_name, status);

CREATE INDEX idx_student_fee_struct_institute ON public.student_fee_structures USING btree (institute_id, status);

CREATE INDEX idx_subjects_class ON public.subjects USING btree (institute_id, class);

CREATE INDEX idx_subjects_created_by ON public.subjects USING btree (created_by);

CREATE INDEX idx_subjects_institute ON public.subjects USING btree (institute_id);

CREATE INDEX idx_subjects_teacher ON public.subjects USING btree (teacher_id);

CREATE INDEX idx_subjects_updated_by ON public.subjects USING btree (updated_by);

CREATE INDEX idx_subscription_events_institute ON public.subscription_events USING btree (institute_id, created_at DESC);

CREATE INDEX idx_subscription_invoices_institute ON public.subscription_invoices USING btree (institute_id, status, created_at DESC);

CREATE INDEX idx_subscription_payments_institute ON public.subscription_payments USING btree (institute_id, status, created_at DESC);

CREATE INDEX idx_subscription_plans_created_by ON public.subscription_plans USING btree (created_by);

CREATE INDEX idx_subscription_plans_updated_by ON public.subscription_plans USING btree (updated_by);

CREATE INDEX idx_support_session_events_session ON public.support_session_events USING btree (session_id, created_at DESC);

CREATE INDEX idx_support_session_perms_session ON public.support_session_permissions USING btree (session_id, granted);

CREATE INDEX idx_support_sessions_active_expiry ON public.support_sessions USING btree (status, expires_at) WHERE (status = 'active'::text);

CREATE INDEX idx_support_sessions_actor ON public.support_sessions USING btree (platform_user_id, status, created_at DESC);

CREATE INDEX idx_support_sessions_institute ON public.support_sessions USING btree (institute_id, status, created_at DESC);

CREATE INDEX idx_system_configurations_created_by ON public.system_configurations USING btree (created_by);

CREATE INDEX idx_system_configurations_updated_by ON public.system_configurations USING btree (updated_by);

CREATE INDEX idx_tickets_partner ON public.support_tickets USING btree (partner_id, status);

CREATE INDEX idx_timetable_created_by ON public.timetable USING btree (created_by);

CREATE INDEX idx_timetable_day ON public.timetable USING btree (institute_id, day_of_week);

CREATE INDEX idx_timetable_institute_class ON public.timetable USING btree (institute_id, class);

CREATE INDEX idx_timetable_teacher ON public.timetable USING btree (teacher_id);

CREATE INDEX idx_timetable_updated_by ON public.timetable USING btree (updated_by);

CREATE INDEX idx_trans_routes_driver ON public.transport_routes USING btree (driver_id);

CREATE INDEX idx_trans_routes_institute ON public.transport_routes USING btree (institute_id);

CREATE INDEX idx_trans_routes_vehicle ON public.transport_routes USING btree (vehicle_id);

CREATE INDEX idx_trans_stops_route ON public.transport_route_stops USING btree (route_id);

CREATE INDEX idx_trans_stops_institute ON public.transport_route_stops USING btree (institute_id);

CREATE INDEX idx_transport_route_stops_created_by ON public.transport_route_stops USING btree (created_by);

CREATE INDEX idx_transport_route_stops_route_order ON public.transport_route_stops USING btree (route_id, stop_order);

CREATE INDEX idx_transport_route_stops_updated_by ON public.transport_route_stops USING btree (updated_by);

CREATE INDEX idx_transport_routes_created_by ON public.transport_routes USING btree (created_by);

CREATE INDEX idx_transport_routes_live_status ON public.transport_routes USING btree (live_status);

CREATE INDEX idx_transport_routes_updated_by ON public.transport_routes USING btree (updated_by);

CREATE INDEX idx_user_active_sessions_created_by ON public.user_active_sessions USING btree (created_by);

CREATE INDEX idx_user_active_sessions_token ON public.user_active_sessions USING btree (token);

CREATE INDEX idx_user_active_sessions_token_expires ON public.user_active_sessions USING btree (token, expires_at);

CREATE INDEX idx_user_active_sessions_updated_by ON public.user_active_sessions USING btree (updated_by);

CREATE INDEX idx_user_active_sessions_user ON public.user_active_sessions USING btree (user_id);

CREATE INDEX idx_user_active_sessions_user_id ON public.user_active_sessions USING btree (user_id);

CREATE UNIQUE INDEX idx_user_docs_entity_sync ON public.user_documents USING btree (institute_id, entity_type, entity_id) WHERE ((entity_id IS NOT NULL) AND (is_deleted = false));

CREATE INDEX idx_user_docs_institute_approval ON public.user_documents USING btree (institute_id, approval_status) WHERE (is_deleted = false);

CREATE INDEX idx_user_docs_institute_deleted_created ON public.user_documents USING btree (institute_id, is_deleted, created_at DESC);

CREATE INDEX idx_user_docs_institute_folder ON public.user_documents USING btree (institute_id, folder_id) WHERE (is_deleted = false);

CREATE INDEX idx_user_docs_institute_owner ON public.user_documents USING btree (institute_id, owner_id) WHERE (is_deleted = false);

CREATE INDEX idx_user_docs_institute_starred ON public.user_documents USING btree (institute_id, is_starred) WHERE (is_deleted = false);

CREATE INDEX idx_user_docs_shared_by ON public.user_documents USING btree (shared_by_id);

CREATE INDEX idx_user_documents_created ON public.user_documents USING btree (created_at DESC);

CREATE INDEX idx_user_documents_created_by ON public.user_documents USING btree (created_by);

CREATE INDEX idx_user_documents_folder ON public.user_documents USING btree (institute_id, folder_id) WHERE (COALESCE(is_deleted, false) = false);

CREATE INDEX idx_user_documents_owner ON public.user_documents USING btree (institute_id, owner_id, category);

CREATE INDEX idx_user_documents_owner_created ON public.user_documents USING btree (institute_id, owner_id, created_by) WHERE (COALESCE(is_deleted, false) = false);

CREATE INDEX idx_user_documents_institute_approval ON public.user_documents USING btree (institute_id, approval_status);

CREATE INDEX idx_user_documents_institute_category ON public.user_documents USING btree (institute_id, category);

CREATE INDEX idx_user_documents_institute_deleted ON public.user_documents USING btree (institute_id, is_deleted);

CREATE INDEX idx_user_documents_institute_folder ON public.user_documents USING btree (institute_id, folder_id);

CREATE INDEX idx_user_documents_shared ON public.user_documents USING btree (institute_id, shared_with_id, category);

CREATE INDEX idx_user_documents_updated_by ON public.user_documents USING btree (updated_by);

CREATE INDEX idx_user_settings_created_by ON public.user_settings USING btree (created_by);

CREATE INDEX idx_user_settings_updated_by ON public.user_settings USING btree (updated_by);

CREATE INDEX idx_vault_meta_secret ON public.vault_secret_metadata USING btree (secret_id);

CREATE INDEX idx_vault_metadata_user_scope ON public.vault_secret_metadata USING btree (user_id, scope, secret_key_name);

CREATE INDEX idx_vault_secret_metadata_created_by ON public.vault_secret_metadata USING btree (created_by);

CREATE INDEX idx_vault_secret_metadata_updated_by ON public.vault_secret_metadata USING btree (updated_by);

CREATE INDEX idx_vault_secret_versions_created_by ON public.vault_secret_versions USING btree (created_by);

CREATE INDEX idx_vault_secret_versions_updated_by ON public.vault_secret_versions USING btree (updated_by);

CREATE INDEX idx_vault_ver_secret ON public.vault_secret_versions USING btree (secret_id);

CREATE INDEX idx_vehicle_categories_created_by ON public.vehicle_categories USING btree (created_by);

CREATE INDEX idx_vehicle_categories_updated_by ON public.vehicle_categories USING btree (updated_by);

CREATE INDEX idx_vehicle_cats_institute ON public.vehicle_categories USING btree (institute_id);

CREATE INDEX idx_vehicle_trips_created_at ON public.vehicle_trips USING btree (created_at DESC);

CREATE INDEX idx_vehicle_trips_created_by ON public.vehicle_trips USING btree (created_by);

CREATE INDEX idx_vehicle_trips_route_date ON public.vehicle_trips USING btree (route_id, start_date);

CREATE INDEX idx_vehicle_trips_route_id ON public.vehicle_trips USING btree (route_id);

CREATE INDEX idx_vehicle_trips_route_status ON public.vehicle_trips USING btree (route_id, status);

CREATE INDEX idx_vehicle_trips_schedule_date ON public.vehicle_trips USING btree (schedule_id, start_date);

CREATE INDEX idx_vehicle_trips_schedule_id ON public.vehicle_trips USING btree (schedule_id);

CREATE INDEX idx_vehicle_trips_institute_id ON public.vehicle_trips USING btree (institute_id);

CREATE INDEX idx_vehicle_trips_status ON public.vehicle_trips USING btree (status);

CREATE INDEX idx_vehicle_trips_updated_by ON public.vehicle_trips USING btree (updated_by);

CREATE INDEX idx_vehicle_trips_vehicle_date ON public.vehicle_trips USING btree (vehicle_id, created_at DESC);

CREATE INDEX idx_vehicles_category ON public.vehicles USING btree (category_id);

CREATE INDEX idx_vehicles_created_by ON public.vehicles USING btree (created_by);

CREATE INDEX idx_vehicles_institute ON public.vehicles USING btree (institute_id);

CREATE INDEX idx_vehicles_institute_status ON public.vehicles USING btree (institute_id, status);

CREATE INDEX idx_vehicles_status ON public.vehicles USING btree (status);

CREATE INDEX idx_vehicles_updated_by ON public.vehicles USING btree (updated_by);

CREATE INDEX idx_visitor_visits_number_lower ON public.visitor_visits USING btree (institute_id, lower((visit_number)::text));

CREATE INDEX idx_visitor_visits_pass_ref_lower ON public.visitor_visits USING btree (institute_id, lower((pass_reference)::text));

CREATE INDEX idx_visitor_visits_institute_check_in ON public.visitor_visits USING btree (institute_id, check_in_at DESC);

CREATE INDEX idx_visitor_visits_institute_status ON public.visitor_visits USING btree (institute_id, status);

CREATE INDEX idx_visitor_visits_visitor_id ON public.visitor_visits USING btree (visitor_id);

CREATE INDEX idx_work_boards_active ON public.work_boards USING btree (institute_id, is_active);

CREATE INDEX idx_work_boards_institute ON public.work_boards USING btree (institute_id);

CREATE INDEX idx_work_hw_sub_item ON public.work_homework_submissions USING btree (work_item_id);

CREATE INDEX idx_work_hw_sub_student ON public.work_homework_submissions USING btree (student_id);

CREATE INDEX idx_work_item_activity_item ON public.work_item_activity_logs USING btree (work_item_id, created_at DESC);

CREATE INDEX idx_work_item_activity_institute ON public.work_item_activity_logs USING btree (institute_id, created_at DESC);

CREATE INDEX idx_work_item_assignees_item ON public.work_item_assignees USING btree (work_item_id);

CREATE INDEX idx_work_item_assignees_user ON public.work_item_assignees USING btree (user_id);

CREATE INDEX idx_work_item_attachments_item ON public.work_item_attachments USING btree (work_item_id);

CREATE INDEX idx_work_item_checklists_item ON public.work_item_checklists USING btree (work_item_id, sort_order);

CREATE INDEX idx_work_item_comments_item ON public.work_item_comments USING btree (work_item_id, created_at);

CREATE INDEX idx_work_item_dep_item ON public.work_item_dependencies USING btree (work_item_id);

CREATE INDEX idx_work_item_dep_target ON public.work_item_dependencies USING btree (depends_on_item_id);

CREATE INDEX idx_work_item_labels_item ON public.work_item_labels USING btree (work_item_id);

CREATE INDEX idx_work_item_labels_label ON public.work_item_labels USING btree (label);

CREATE INDEX idx_work_items_due_date ON public.work_items USING btree (institute_id, due_date);

CREATE INDEX idx_work_items_lms_course ON public.work_items USING btree (institute_id, course_id) WHERE (deleted_at IS NULL);

CREATE INDEX idx_work_items_lms_type ON public.work_items USING btree (institute_id, work_type, publication_status) WHERE (deleted_at IS NULL);

CREATE INDEX idx_work_items_parent ON public.work_items USING btree (parent_id);

CREATE INDEX idx_work_items_rank ON public.work_items USING btree (board_id, rank);

CREATE INDEX idx_work_items_institute_board ON public.work_items USING btree (institute_id, board_id);

CREATE INDEX idx_work_items_institute_priority ON public.work_items USING btree (institute_id, priority);

CREATE INDEX idx_work_items_institute_status ON public.work_items USING btree (institute_id, status);

CREATE INDEX idx_work_items_institute_type ON public.work_items USING btree (institute_id, work_type);

CREATE INDEX idx_work_items_institute_type_ay ON public.work_items USING btree (institute_id, work_type, academic_session) WHERE (is_archived = false);

CREATE INDEX idx_work_items_sprint ON public.work_items USING btree (sprint_id);

CREATE INDEX idx_work_items_team_id ON public.work_items USING btree (team_id);

CREATE INDEX idx_work_sprint_daily_sprint ON public.work_sprint_daily_snapshots USING btree (sprint_id, snapshot_date);

CREATE INDEX idx_work_sprints_dates ON public.work_sprints USING btree (institute_id, start_date, end_date);

CREATE INDEX idx_work_sprints_institute_board ON public.work_sprints USING btree (institute_id, board_id);

CREATE INDEX idx_work_sprints_status ON public.work_sprints USING btree (institute_id, status);

CREATE INDEX idx_work_team_activities_team ON public.work_team_activities USING btree (team_id, created_at DESC);

CREATE INDEX idx_work_team_members_team ON public.work_team_members USING btree (team_id);

CREATE INDEX idx_work_team_members_user ON public.work_team_members USING btree (user_id);

CREATE INDEX idx_work_teams_institute ON public.work_teams USING btree (institute_id);

CREATE INDEX idx_xp_approvals_entity ON public.xp_approval_records USING btree (institute_id, entity_type, entity_id, created_at DESC);

CREATE INDEX idx_xp_competitions_institute_status ON public.xp_competitions USING btree (institute_id, recipient_type_code, status) WHERE (deleted_at IS NULL);

CREATE INDEX idx_xp_snapshots_lookup ON public.xp_leaderboard_snapshots USING btree (institute_id, recipient_type_code, period_code, snapshot_date DESC);

CREATE INDEX idx_xp_trans_institute ON public.xp_transactions USING btree (institute_id);

CREATE INDEX idx_xp_transactions_category ON public.xp_transactions USING btree (institute_id, category_code, academic_year, term_code);

CREATE INDEX idx_xp_transactions_created_by ON public.xp_transactions USING btree (created_by);

CREATE INDEX idx_xp_transactions_recipient_status ON public.xp_transactions USING btree (institute_id, student_id, recipient_type, approval_status, created_at DESC);

CREATE INDEX idx_xp_transactions_student_time ON public.xp_transactions USING btree (student_id, created_at DESC);

CREATE INDEX idx_xp_transactions_updated_by ON public.xp_transactions USING btree (updated_by);

CREATE UNIQUE INDEX unique_attendance_student_date_subject ON public.attendance USING btree (institute_id, student_id, date, COALESCE(subject_id, '00000000-0000-0000-0000-000000000000'::uuid));

CREATE UNIQUE INDEX unique_global_configuration ON public.system_configurations USING btree (((institute_id IS NULL))) WHERE (institute_id IS NULL);

CREATE UNIQUE INDEX unique_institute_configuration ON public.system_configurations USING btree (institute_id) WHERE (institute_id IS NOT NULL);

CREATE UNIQUE INDEX uq_academic_classes_institute_code ON public.academic_classes USING btree (institute_id, academic_year, upper((code)::text)) WHERE (deleted_at IS NULL);

CREATE UNIQUE INDEX uq_academic_classes_institute_name ON public.academic_classes USING btree (institute_id, academic_year, upper((name)::text)) WHERE (deleted_at IS NULL);

CREATE UNIQUE INDEX uq_academic_sections_code ON public.academic_sections USING btree (institute_id, class_id, academic_year, upper((code)::text)) WHERE (deleted_at IS NULL);

CREATE UNIQUE INDEX uq_academic_sections_name ON public.academic_sections USING btree (institute_id, class_id, academic_year, upper((name)::text)) WHERE (deleted_at IS NULL);

CREATE UNIQUE INDEX uq_academic_sections_institute_class_code ON public.academic_sections USING btree (institute_id, class_id, academic_year, upper((code)::text)) WHERE (deleted_at IS NULL);

CREATE UNIQUE INDEX uq_academic_subjects_code ON public.academic_subjects USING btree (institute_id, upper((code)::text)) WHERE (deleted_at IS NULL);

CREATE UNIQUE INDEX uq_academic_subjects_institute_code ON public.academic_subjects USING btree (institute_id, upper((code)::text)) WHERE (deleted_at IS NULL);

CREATE UNIQUE INDEX uq_app_roles_tenant_code ON public.app_roles USING btree (COALESCE(institute_id, '00000000-0000-0000-0000-000000000000'::uuid), lower(TRIM(BOTH FROM code)));

CREATE UNIQUE INDEX uq_app_roles_tenant_name ON public.app_roles USING btree (COALESCE(institute_id, '00000000-0000-0000-0000-000000000000'::uuid), lower(TRIM(BOTH FROM name)));

CREATE UNIQUE INDEX uq_buildings_institute_code ON public.buildings USING btree (institute_id, upper((code)::text)) WHERE (deleted_at IS NULL);

CREATE UNIQUE INDEX uq_campuses_institute_code ON public.campuses USING btree (institute_id, upper((code)::text)) WHERE (deleted_at IS NULL);

CREATE UNIQUE INDEX uq_class_section_subject_offering ON public.class_subject_assignments USING btree (institute_id, academic_year, class_id, COALESCE(section_id, '00000000-0000-0000-0000-000000000000'::uuid), subject_id);

CREATE UNIQUE INDEX uq_class_subject_assignment ON public.class_subject_assignments USING btree (institute_id, class_id, COALESCE(section_id, '00000000-0000-0000-0000-000000000000'::uuid), subject_id, academic_year);

CREATE UNIQUE INDEX uq_class_teacher_assignment ON public.class_teacher_assignments USING btree (institute_id, class_id, COALESCE(section_id, '00000000-0000-0000-0000-000000000000'::uuid), teacher_id, academic_year);

CREATE UNIQUE INDEX uq_comm_channel_cfg_global ON public.communication_channel_configs USING btree (channel) WHERE (institute_id IS NULL);

CREATE UNIQUE INDEX uq_comm_channel_cfg_institute ON public.communication_channel_configs USING btree (institute_id, channel) WHERE (institute_id IS NOT NULL);

CREATE UNIQUE INDEX uq_comm_mq_idempotency ON public.communication_message_queue USING btree (institute_id, idempotency_key) WHERE (idempotency_key IS NOT NULL);

CREATE UNIQUE INDEX uq_contact_queries_reference_number ON public.contact_queries USING btree (reference_number) WHERE (reference_number IS NOT NULL);

CREATE UNIQUE INDEX uq_drivers_institute_driver_code ON public.drivers USING btree (institute_id, upper(driver_code)) WHERE (institute_id IS NOT NULL);

CREATE UNIQUE INDEX uq_drivers_institute_license_no ON public.drivers USING btree (institute_id, upper(license_no)) WHERE (institute_id IS NOT NULL);

CREATE UNIQUE INDEX uq_hr_training_cert_program_employee ON public.hr_training_certificates USING btree (program_id, employee_id);

CREATE UNIQUE INDEX uq_hr_training_session_enrollment ON public.hr_training_attendance USING btree (session_id, enrollment_id);

CREATE UNIQUE INDEX uq_lc_msgs_client_id ON public.live_chat_messages USING btree (conversation_id, client_msg_id) WHERE (client_msg_id IS NOT NULL);

CREATE UNIQUE INDEX uq_live_classes_schedule_id ON public.live_classes USING btree (schedule_id) WHERE (schedule_id IS NOT NULL);

CREATE UNIQUE INDEX uq_lookup_keys_institute_code ON public.lookup_keys USING btree (institute_id, key_code) WHERE (deleted_at IS NULL);

CREATE UNIQUE INDEX uq_lookup_values_dept_canonical ON public.lookup_values USING btree (lookup_key_id, institute_id, upper(TRIM(BOTH FROM value_name))) WHERE (deleted_at IS NULL);

CREATE UNIQUE INDEX uq_lookup_values_key_code ON public.lookup_values USING btree (lookup_key_id, value_code) WHERE (deleted_at IS NULL);

CREATE UNIQUE INDEX uq_profiles_lower_email ON public.profiles USING btree (lower(TRIM(BOTH FROM email)));

CREATE UNIQUE INDEX uq_profiles_user_id ON public.profiles USING btree (user_id) WHERE (user_id IS NOT NULL);

CREATE UNIQUE INDEX uq_recruitment_applications_ref ON public.recruitment_applications USING btree (application_reference) WHERE (application_reference IS NOT NULL);

CREATE UNIQUE INDEX uq_recruitment_jobs_slug ON public.recruitment_jobs USING btree (institute_id, slug) WHERE (is_deleted = false);

CREATE UNIQUE INDEX uq_rooms_building_number ON public.rooms USING btree (building_id, upper((room_number)::text)) WHERE (deleted_at IS NULL);

CREATE UNIQUE INDEX uq_rooms_institute_code ON public.rooms USING btree (institute_id, upper((room_code)::text)) WHERE (deleted_at IS NULL);

CREATE UNIQUE INDEX uq_institute_domains_lower_domain ON public.institute_domains USING btree (lower(TRIM(BOTH FROM domain)));

CREATE UNIQUE INDEX uq_institutes_lower_name ON public.institutes USING btree (lower(TRIM(BOTH FROM name)));

CREATE UNIQUE INDEX uq_institutes_institute_code ON public.institutes USING btree (upper(TRIM(BOTH FROM institute_code))) WHERE ((institute_code IS NOT NULL) AND (deleted_at IS NULL));

CREATE UNIQUE INDEX uq_sec_sub_teacher_composite ON public.section_subject_teachers USING btree (institute_id, academic_year, class_id, COALESCE(section_id, '00000000-0000-0000-0000-000000000000'::uuid), subject_id, teacher_id);

CREATE UNIQUE INDEX uq_section_subject_faculty_assignment ON public.section_subject_teachers USING btree (institute_id, academic_year, section_id, subject_id, teacher_id);

CREATE UNIQUE INDEX uq_section_subject_teacher ON public.section_subject_teachers USING btree (institute_id, academic_year, section_id, subject_id, teacher_id);

CREATE UNIQUE INDEX uq_student_academic_assignment ON public.student_class_assignments USING btree (institute_id, student_id, academic_year);

CREATE UNIQUE INDEX uq_student_invoice_num ON public.student_fee_invoices USING btree (institute_id, invoice_number);

CREATE UNIQUE INDEX uq_student_payment_receipt ON public.student_fee_payments USING btree (institute_id, receipt_number);

CREATE UNIQUE INDEX uq_visitor_visits_institute_number ON public.visitor_visits USING btree (institute_id, upper((visit_number)::text));

CREATE UNIQUE INDEX uq_xp_comp_participant_inst ON public.xp_competition_participants USING btree (competition_id, institution_id) WHERE ((institution_id IS NOT NULL) AND (participant_id IS NULL));

CREATE UNIQUE INDEX uq_xp_comp_participant_profile ON public.xp_competition_participants USING btree (competition_id, participant_id) WHERE (participant_id IS NOT NULL);

CREATE UNIQUE INDEX uq_xp_goal_assign_profile ON public.xp_goal_assignments USING btree (goal_id, assignee_id) WHERE (assignee_id IS NOT NULL);

CREATE UNIQUE INDEX uq_xp_redemptions_idempotency ON public.xp_reward_redemptions USING btree (institute_id, idempotency_key) WHERE (idempotency_key IS NOT NULL);

CREATE UNIQUE INDEX uq_xp_transactions_idempotency ON public.xp_transactions USING btree (institute_id, idempotency_key) WHERE (idempotency_key IS NOT NULL);

COMMIT;
