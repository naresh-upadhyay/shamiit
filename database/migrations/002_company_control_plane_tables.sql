-- ============================================================================
-- SHAMIIT Master Control Plane Consolidated Baseline Migration
-- ============================================================================
SET statement_timeout = 0;
SET lock_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SET check_function_bodies = false;
SET search_path TO public, auth, extensions, storage;

-- Company Control Plane, Partners, Domains, Billing, RBAC & Compliance Tables (115 tables)

CREATE TABLE public.agreement_acceptances (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    institute_id uuid NOT NULL,
    agreement_id uuid NOT NULL,
    version_id uuid NOT NULL,
    accepted_by_user_id uuid,
    accepted_by_name text NOT NULL,
    accepted_by_email text NOT NULL,
    accepted_by_role text,
    ip_address text,
    user_agent text,
    consent_metadata jsonb DEFAULT '{}'::jsonb NOT NULL,
    accepted_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.agreement_versions (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    agreement_id uuid NOT NULL,
    version_number text NOT NULL,
    content_markdown text NOT NULL,
    effective_from timestamp with time zone DEFAULT now() NOT NULL,
    jurisdiction text DEFAULT 'India (DPDP Act 2023)'::text NOT NULL,
    is_current boolean DEFAULT false NOT NULL,
    published_by uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    change_summary text,
    approved_by_legal text
);

CREATE TABLE public.app_roles (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    name character varying(50) NOT NULL,
    description text,
    permissions text[] DEFAULT '{}'::text[] NOT NULL,
    is_custom boolean DEFAULT true NOT NULL,
    created_at timestamp with time zone DEFAULT timezone('utc'::text, now()),
    code character varying(100) NOT NULL,
    status character varying(20) DEFAULT 'Active'::character varying,
    updated_at timestamp with time zone DEFAULT timezone('utc'::text, now()),
    draft_permissions text[] DEFAULT '{}'::text[],
    created_by uuid,
    updated_by uuid,
    display_name character varying(150),
    parent_role_id uuid,
    level integer DEFAULT 1,
    role_type character varying(30) DEFAULT 'SYSTEM'::character varying,
    inherit_permissions boolean DEFAULT true,
    institute_id uuid,
    display_order integer DEFAULT 0,
    is_system_root boolean DEFAULT false NOT NULL,
    portal_access text[] DEFAULT ARRAY['ADMIN'::text] NOT NULL,
    default_scope text DEFAULT 'INSTITUTE'::text NOT NULL,
    perm_version integer DEFAULT 1 NOT NULL
);

CREATE TABLE public.blocked_users (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    blocker_id uuid NOT NULL,
    blocked_id uuid NOT NULL,
    created_at timestamp with time zone DEFAULT now(),
    institute_id uuid,
    created_by uuid,
    updated_by uuid,
    updated_at timestamp with time zone DEFAULT now(),
    CONSTRAINT blocked_users_self_check CHECK ((blocker_id <> blocked_id))
);

CREATE TABLE public.data_access_requests (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    request_code text NOT NULL,
    institute_id uuid,
    subject_user_id uuid,
    subject_email text NOT NULL,
    subject_type text DEFAULT 'parent_guardian'::text NOT NULL,
    request_type text NOT NULL,
    status text DEFAULT 'submitted'::text NOT NULL,
    description text NOT NULL,
    guardian_verification_status text DEFAULT 'not_required'::text,
    due_at timestamp with time zone DEFAULT (now() + '30 days'::interval) NOT NULL,
    resolution_notes text,
    export_file_path text,
    handled_by uuid,
    completed_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    verified_by_method text,
    assigned_to uuid,
    CONSTRAINT data_access_requests_request_type_check CHECK ((request_type = ANY (ARRAY['access'::text, 'correction'::text, 'portability'::text, 'consent_withdrawal'::text, 'erasure'::text]))),
    CONSTRAINT data_access_requests_status_check CHECK ((status = ANY (ARRAY['submitted'::text, 'verifying'::text, 'in_progress'::text, 'completed'::text, 'rejected'::text]))),
    CONSTRAINT data_access_requests_subject_type_check CHECK ((subject_type = ANY (ARRAY['student'::text, 'parent_guardian'::text, 'teacher'::text, 'staff'::text, 'institute_admin'::text])))
);

CREATE TABLE public.data_breach_incidents (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    incident_code text NOT NULL,
    title text NOT NULL,
    severity text DEFAULT 'medium'::text NOT NULL,
    status text DEFAULT 'investigating'::text NOT NULL,
    affected_institute_ids uuid[] DEFAULT ARRAY[]::uuid[] NOT NULL,
    affected_records_estimate integer DEFAULT 0 NOT NULL,
    includes_children_data boolean DEFAULT false NOT NULL,
    summary text NOT NULL,
    containment_actions text,
    dpdp_board_notified_at timestamp with time zone,
    principals_notified_at timestamp with time zone,
    reported_by uuid,
    assigned_to uuid,
    detected_at timestamp with time zone DEFAULT now() NOT NULL,
    resolved_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    root_cause text,
    dpo_notes text,
    CONSTRAINT data_breach_incidents_severity_check CHECK ((severity = ANY (ARRAY['low'::text, 'medium'::text, 'high'::text, 'critical'::text]))),
    CONSTRAINT data_breach_incidents_status_check CHECK ((status = ANY (ARRAY['investigating'::text, 'contained'::text, 'notified_board'::text, 'notified_principals'::text, 'resolved'::text, 'closed'::text])))
);

CREATE TABLE public.data_deletion_requests (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    request_code text NOT NULL,
    institute_id uuid,
    target_scope text DEFAULT 'user'::text NOT NULL,
    target_user_id uuid,
    target_email text,
    requester_name text NOT NULL,
    requester_email text NOT NULL,
    reason text NOT NULL,
    status text DEFAULT 'pending_review'::text NOT NULL,
    dependency_report jsonb DEFAULT '{}'::jsonb NOT NULL,
    legal_retention_exception boolean DEFAULT false NOT NULL,
    legal_hold_reason text,
    approved_by uuid,
    executed_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT data_deletion_requests_status_check CHECK ((status = ANY (ARRAY['pending_review'::text, 'dependency_checked'::text, 'legal_hold'::text, 'approved'::text, 'executing'::text, 'completed'::text, 'rejected'::text]))),
    CONSTRAINT data_deletion_requests_target_scope_check CHECK ((target_scope = ANY (ARRAY['user'::text, 'institute_tenant'::text, 'module_records'::text])))
);

CREATE TABLE public.data_retention_policies (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    policy_code text NOT NULL,
    data_category text NOT NULL,
    retention_days integer NOT NULL,
    post_expiry_action text DEFAULT 'anonymize'::text NOT NULL,
    legal_basis text NOT NULL,
    applies_to_minors boolean DEFAULT false NOT NULL,
    is_active boolean DEFAULT true NOT NULL,
    updated_by uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT data_retention_policies_post_expiry_action_check CHECK ((post_expiry_action = ANY (ARRAY['anonymize'::text, 'archive'::text, 'hard_delete'::text]))),
    CONSTRAINT data_retention_policies_retention_days_check CHECK ((retention_days >= 1))
);

CREATE TABLE public.encrypted_vault_secrets (
    id uuid DEFAULT extensions.uuid_generate_v4() NOT NULL,
    secret_name text NOT NULL,
    secret_path text DEFAULT 'master/prod'::text NOT NULL,
    secret_type text DEFAULT 'api_key'::text NOT NULL,
    environment text DEFAULT 'production'::text NOT NULL,
    encrypted_value bytea NOT NULL,
    masked_preview text DEFAULT '••••••••'::text NOT NULL,
    description text DEFAULT ''::text NOT NULL,
    is_active boolean DEFAULT true NOT NULL,
    created_by uuid,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.infra_alerts (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    institute_id uuid,
    title text NOT NULL,
    severity character varying(20) DEFAULT 'warning'::character varying NOT NULL,
    is_active boolean DEFAULT true NOT NULL,
    created_at timestamp with time zone DEFAULT timezone('utc'::text, now()),
    created_by uuid,
    updated_by uuid,
    updated_at timestamp with time zone DEFAULT now()
);

CREATE TABLE public.infra_institute_metrics (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    institute_id uuid,
    log_date date DEFAULT CURRENT_DATE NOT NULL,
    avg_response_time_ms integer DEFAULT 100 NOT NULL,
    request_count_24h bigint DEFAULT 0 NOT NULL,
    storage_used_bytes bigint DEFAULT 0 NOT NULL,
    storage_total_bytes bigint DEFAULT '214748364800'::bigint NOT NULL,
    status character varying(20) DEFAULT 'healthy'::character varying NOT NULL,
    uptime_percentage double precision DEFAULT 100.0 NOT NULL,
    created_at timestamp with time zone DEFAULT timezone('utc'::text, now()),
    created_by uuid,
    updated_by uuid,
    updated_at timestamp with time zone DEFAULT now()
);

CREATE TABLE public.infra_servers (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    name character varying(100) NOT NULL,
    ip_address character varying(45) NOT NULL,
    region character varying(50) NOT NULL,
    status character varying(20) DEFAULT 'healthy'::character varying NOT NULL,
    cpu_usage double precision DEFAULT 0.0 NOT NULL,
    memory_usage double precision DEFAULT 0.0 NOT NULL,
    disk_usage double precision DEFAULT 0.0 NOT NULL,
    network_in_out double precision DEFAULT 0.0 NOT NULL,
    created_at timestamp with time zone DEFAULT timezone('utc'::text, now()),
    created_by uuid,
    updated_by uuid,
    updated_at timestamp with time zone DEFAULT now()
);

CREATE TABLE public.infra_services (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    name character varying(100) NOT NULL,
    status character varying(20) DEFAULT 'operational'::character varying NOT NULL,
    uptime_percentage double precision DEFAULT 100.0 NOT NULL,
    created_at timestamp with time zone DEFAULT timezone('utc'::text, now()),
    created_by uuid,
    updated_by uuid,
    updated_at timestamp with time zone DEFAULT now()
);

CREATE TABLE public.master_audit_logs (
    id uuid DEFAULT extensions.uuid_generate_v4() NOT NULL,
    actor_id uuid,
    actor_email text DEFAULT ''::text NOT NULL,
    action text NOT NULL,
    resource_type text NOT NULL,
    resource_id text,
    severity text DEFAULT 'info'::text NOT NULL,
    ip_address text DEFAULT '127.0.0.1'::text NOT NULL,
    metadata jsonb DEFAULT '{}'::jsonb NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT master_audit_logs_severity_check CHECK ((severity = ANY (ARRAY['info'::text, 'warning'::text, 'critical'::text])))
);

CREATE TABLE public.master_login_history (
    id uuid DEFAULT extensions.uuid_generate_v4() NOT NULL,
    user_id uuid,
    email text NOT NULL,
    success boolean NOT NULL,
    ip_address text DEFAULT '127.0.0.1'::text NOT NULL,
    user_agent text DEFAULT ''::text NOT NULL,
    failure_reason text,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.master_partners (
    id uuid DEFAULT extensions.uuid_generate_v4() NOT NULL,
    partner_code text NOT NULL,
    company_name text NOT NULL,
    legal_name text DEFAULT ''::text NOT NULL,
    owner_name text NOT NULL,
    owner_email text NOT NULL,
    owner_phone text DEFAULT ''::text NOT NULL,
    website text DEFAULT ''::text NOT NULL,
    primary_domain text DEFAULT ''::text NOT NULL,
    api_endpoint_url text DEFAULT ''::text NOT NULL,
    status text DEFAULT 'pending_activation'::text NOT NULL,
    suspension_reason text,
    plan_code text DEFAULT 'growth_partner'::text NOT NULL,
    billing_cycle text DEFAULT 'monthly'::text NOT NULL,
    max_institutes_quota integer DEFAULT 25 NOT NULL,
    max_students_quota integer DEFAULT 15000 NOT NULL,
    revenue_share_pct numeric(5,2) DEFAULT 15.00 NOT NULL,
    monthly_base_fee numeric(12,2) DEFAULT 4999.00 NOT NULL,
    region text DEFAULT 'IN-NORTH'::text NOT NULL,
    country text DEFAULT 'India'::text NOT NULL,
    gst_number text DEFAULT ''::text NOT NULL,
    branding_json jsonb DEFAULT '{}'::jsonb NOT NULL,
    api_key_prefix text,
    api_key_hash text,
    institutes_count_reported integer DEFAULT 0 NOT NULL,
    students_count_reported integer DEFAULT 0 NOT NULL,
    active_users_reported integer DEFAULT 0 NOT NULL,
    health_score integer DEFAULT 100 NOT NULL,
    last_heartbeat_at timestamp with time zone,
    account_manager_id uuid,
    created_by uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    deleted_at timestamp with time zone,
    CONSTRAINT master_partners_billing_cycle_check CHECK ((billing_cycle = ANY (ARRAY['monthly'::text, 'annual'::text, 'trial'::text]))),
    CONSTRAINT master_partners_health_score_check CHECK (((health_score >= 0) AND (health_score <= 100))),
    CONSTRAINT master_partners_status_check CHECK ((status = ANY (ARRAY['pending_activation'::text, 'trial'::text, 'active'::text, 'suspended'::text, 'terminated'::text])))
);

CREATE TABLE public.master_permissions (
    id uuid DEFAULT extensions.uuid_generate_v4() NOT NULL,
    key text NOT NULL,
    module text NOT NULL,
    label text NOT NULL,
    description text DEFAULT ''::text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.master_role_permissions (
    role_id uuid NOT NULL,
    permission_key text NOT NULL
);

CREATE TABLE public.master_roles (
    id uuid DEFAULT extensions.uuid_generate_v4() NOT NULL,
    name text NOT NULL,
    code text NOT NULL,
    description text DEFAULT ''::text NOT NULL,
    hierarchy_level integer DEFAULT 50 NOT NULL,
    is_system boolean DEFAULT false NOT NULL,
    is_active boolean DEFAULT true NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.master_sessions (
    id uuid DEFAULT extensions.uuid_generate_v4() NOT NULL,
    user_id uuid NOT NULL,
    user_agent text DEFAULT ''::text NOT NULL,
    ip_address text DEFAULT '127.0.0.1'::text NOT NULL,
    is_revoked boolean DEFAULT false NOT NULL,
    expires_at timestamp with time zone NOT NULL,
    last_seen_at timestamp with time zone DEFAULT now() NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.master_storage_files (
    id uuid DEFAULT extensions.uuid_generate_v4() NOT NULL,
    bucket text DEFAULT 'master-assets'::text NOT NULL,
    object_path text NOT NULL,
    original_filename text NOT NULL,
    content_type text DEFAULT 'application/octet-stream'::text NOT NULL,
    size_bytes bigint DEFAULT 0 NOT NULL,
    public_url text NOT NULL,
    category text DEFAULT 'general'::text NOT NULL,
    partner_id uuid,
    uploaded_by uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.master_user_permission_overrides (
    id uuid DEFAULT extensions.uuid_generate_v4() NOT NULL,
    user_id uuid NOT NULL,
    permission_key text NOT NULL,
    effect text NOT NULL,
    reason text DEFAULT ''::text NOT NULL,
    granted_by uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT master_user_permission_overrides_effect_check CHECK ((effect = ANY (ARRAY['allow'::text, 'deny'::text])))
);

CREATE TABLE public.master_users (
    id uuid DEFAULT extensions.uuid_generate_v4() NOT NULL,
    employee_code text,
    email text NOT NULL,
    password_hash text NOT NULL,
    full_name text NOT NULL,
    phone text DEFAULT ''::text NOT NULL,
    avatar_url text,
    department text DEFAULT 'Executive'::text NOT NULL,
    designation text DEFAULT 'Company Staff'::text NOT NULL,
    role_id uuid,
    is_company_owner boolean DEFAULT false NOT NULL,
    status text DEFAULT 'active'::text NOT NULL,
    mfa_enabled boolean DEFAULT false NOT NULL,
    mfa_secret text,
    mfa_backup_codes jsonb DEFAULT '[]'::jsonb NOT NULL,
    bio text DEFAULT ''::text NOT NULL,
    timezone text DEFAULT 'Asia/Kolkata'::text NOT NULL,
    language text DEFAULT 'English (US)'::text NOT NULL,
    preferred_theme text DEFAULT 'Light'::text NOT NULL,
    preferred_primary_color text DEFAULT '#10B981'::text NOT NULL,
    date_of_birth text DEFAULT ''::text NOT NULL,
    gender text DEFAULT 'Prefer not to say'::text NOT NULL,
    city text DEFAULT ''::text NOT NULL,
    country text DEFAULT 'India'::text NOT NULL,
    last_login_at timestamp with time zone,
    last_login_ip text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    deleted_at timestamp with time zone,
    auth_user_id uuid,
    CONSTRAINT master_users_status_check CHECK ((status = ANY (ARRAY['active'::text, 'inactive'::text, 'suspended'::text])))
);

CREATE TABLE public.partner_agreements (
    id uuid DEFAULT extensions.uuid_generate_v4() NOT NULL,
    partner_id uuid NOT NULL,
    document_type text DEFAULT 'Reseller & DPA Agreement'::text NOT NULL,
    version text DEFAULT 'v2.0'::text NOT NULL,
    status text DEFAULT 'signed'::text NOT NULL,
    signed_by_name text DEFAULT ''::text NOT NULL,
    signed_by_email text DEFAULT ''::text NOT NULL,
    signed_at timestamp with time zone DEFAULT now(),
    expires_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT partner_agreements_status_check CHECK ((status = ANY (ARRAY['pending'::text, 'signed'::text, 'expired'::text, 'revoked'::text])))
);

CREATE TABLE public.partner_domains (
    id uuid DEFAULT extensions.uuid_generate_v4() NOT NULL,
    partner_id uuid NOT NULL,
    domain text NOT NULL,
    portal_role text DEFAULT 'partners_console'::text NOT NULL,
    is_primary boolean DEFAULT true NOT NULL,
    is_active boolean DEFAULT true NOT NULL,
    enforce_https boolean DEFAULT true NOT NULL,
    dns_status text DEFAULT 'pending'::text NOT NULL,
    tls_status text DEFAULT 'pending'::text NOT NULL,
    verification_token text NOT NULL,
    dns_instructions jsonb DEFAULT '{}'::jsonb NOT NULL,
    last_checked_at timestamp with time zone,
    verified_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT partner_domains_dns_status_check CHECK ((dns_status = ANY (ARRAY['pending'::text, 'verified'::text, 'failed'::text, 'error'::text]))),
    CONSTRAINT partner_domains_tls_status_check CHECK ((tls_status = ANY (ARRAY['pending'::text, 'active'::text, 'failed'::text, 'error'::text])))
);

CREATE TABLE public.partner_invitations (
    id uuid DEFAULT extensions.uuid_generate_v4() NOT NULL,
    partner_id uuid NOT NULL,
    email text NOT NULL,
    full_name text NOT NULL,
    phone text DEFAULT ''::text NOT NULL,
    token_hash text NOT NULL,
    expires_at timestamp with time zone NOT NULL,
    accepted_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.partner_invoices (
    id uuid DEFAULT extensions.uuid_generate_v4() NOT NULL,
    invoice_number text NOT NULL,
    partner_id uuid NOT NULL,
    subscription_id uuid,
    amount numeric(12,2) NOT NULL,
    tax_amount numeric(12,2) DEFAULT 0 NOT NULL,
    total_amount numeric(12,2) NOT NULL,
    currency text DEFAULT 'INR'::text NOT NULL,
    status text DEFAULT 'issued'::text NOT NULL,
    due_date date DEFAULT (CURRENT_DATE + 15) NOT NULL,
    paid_at timestamp with time zone,
    payment_reference text,
    line_items jsonb DEFAULT '[]'::jsonb NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT partner_invoices_status_check CHECK ((status = ANY (ARRAY['draft'::text, 'issued'::text, 'paid'::text, 'overdue'::text, 'void'::text])))
);

CREATE TABLE public.partner_module_entitlements (
    partner_id uuid NOT NULL,
    module_key text NOT NULL,
    enabled boolean DEFAULT true NOT NULL,
    max_seats integer,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.partner_plans (
    id uuid DEFAULT extensions.uuid_generate_v4() NOT NULL,
    code text NOT NULL,
    name text NOT NULL,
    description text DEFAULT ''::text NOT NULL,
    monthly_fee numeric(12,2) DEFAULT 0 NOT NULL,
    annual_fee numeric(12,2) DEFAULT 0 NOT NULL,
    default_revenue_share_pct numeric(5,2) DEFAULT 15.00 NOT NULL,
    max_institutes integer DEFAULT 10 NOT NULL,
    max_students integer DEFAULT 5000 NOT NULL,
    features jsonb DEFAULT '[]'::jsonb NOT NULL,
    is_active boolean DEFAULT true NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.partner_subscriptions (
    id uuid DEFAULT extensions.uuid_generate_v4() NOT NULL,
    partner_id uuid NOT NULL,
    plan_code text NOT NULL,
    status text DEFAULT 'active'::text NOT NULL,
    monthly_fee numeric(12,2) DEFAULT 0 NOT NULL,
    revenue_share_pct numeric(5,2) DEFAULT 15.00 NOT NULL,
    current_period_start timestamp with time zone DEFAULT now() NOT NULL,
    current_period_end timestamp with time zone DEFAULT (now() + '30 days'::interval) NOT NULL,
    auto_renew boolean DEFAULT true NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT partner_subscriptions_status_check CHECK ((status = ANY (ARRAY['trial'::text, 'active'::text, 'past_due'::text, 'cancelled'::text, 'suspended'::text])))
);

CREATE TABLE public.partner_support_sessions (
    id uuid DEFAULT extensions.uuid_generate_v4() NOT NULL,
    session_code text NOT NULL,
    partner_id uuid NOT NULL,
    actor_id uuid NOT NULL,
    reason text NOT NULL,
    permissions jsonb DEFAULT '["partner.read", "institutes.telemetry"]'::jsonb NOT NULL,
    status text DEFAULT 'active'::text NOT NULL,
    expires_at timestamp with time zone NOT NULL,
    ended_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT partner_support_sessions_status_check CHECK ((status = ANY (ARRAY['active'::text, 'ended'::text, 'revoked'::text, 'expired'::text])))
);

CREATE TABLE public.partner_telemetry_logs (
    id bigint NOT NULL,
    partner_id uuid NOT NULL,
    institutes_count integer DEFAULT 0 NOT NULL,
    students_count integer DEFAULT 0 NOT NULL,
    active_users integer DEFAULT 0 NOT NULL,
    cpu_pct double precision DEFAULT 0.0 NOT NULL,
    memory_pct double precision DEFAULT 0.0 NOT NULL,
    api_p95_ms double precision DEFAULT 0.0 NOT NULL,
    uptime_pct double precision DEFAULT 99.9 NOT NULL,
    reported_version text DEFAULT '1.0.0'::text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.password_resets (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    institute_id uuid,
    user_id uuid,
    otp text NOT NULL,
    expires_at timestamp with time zone NOT NULL,
    status text DEFAULT 'pending'::text,
    created_at timestamp with time zone DEFAULT now(),
    created_by uuid,
    updated_by uuid,
    updated_at timestamp with time zone DEFAULT now(),
    CONSTRAINT password_resets_status_check CHECK ((status = ANY (ARRAY['pending'::text, 'verified'::text, 'used'::text])))
);

CREATE TABLE public.platform_admin_sessions (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    platform_user_id uuid NOT NULL,
    token_jti text NOT NULL,
    ip_address text,
    user_agent text,
    device_name text,
    browser_name text,
    location text,
    mfa_verified boolean DEFAULT false NOT NULL,
    is_active boolean DEFAULT true NOT NULL,
    expires_at timestamp with time zone NOT NULL,
    revoked_at timestamp with time zone,
    revoked_by uuid,
    revoke_reason text,
    last_seen_at timestamp with time zone DEFAULT now() NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.platform_ai_conversations (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    platform_user_id uuid NOT NULL,
    title text DEFAULT 'Platform Intelligence Session'::text NOT NULL,
    context_mode text DEFAULT 'saas_ops'::text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    is_pinned boolean DEFAULT false NOT NULL,
    is_archived boolean DEFAULT false NOT NULL,
    last_message text DEFAULT ''::text
);

CREATE TABLE public.platform_ai_messages (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    conversation_id uuid NOT NULL,
    role text NOT NULL,
    content text NOT NULL,
    metadata jsonb DEFAULT '{}'::jsonb NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    feedback_rating integer DEFAULT 0 NOT NULL,
    scratchpad_steps jsonb DEFAULT '[]'::jsonb NOT NULL,
    CONSTRAINT platform_ai_messages_role_check CHECK ((role = ANY (ARRAY['user'::text, 'assistant'::text])))
);

CREATE TABLE public.platform_announcements (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    title text NOT NULL,
    body text NOT NULL,
    category text DEFAULT 'platform_update'::text NOT NULL,
    priority text DEFAULT 'normal'::text NOT NULL,
    status text DEFAULT 'published'::text NOT NULL,
    target_scope text DEFAULT 'all_institutes'::text NOT NULL,
    target_institute_ids uuid[] DEFAULT ARRAY[]::uuid[] NOT NULL,
    scheduled_at timestamp with time zone,
    published_at timestamp with time zone DEFAULT now(),
    expires_at timestamp with time zone,
    created_by uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT platform_announcements_priority_check CHECK ((priority = ANY (ARRAY['low'::text, 'normal'::text, 'high'::text, 'urgent'::text]))),
    CONSTRAINT platform_announcements_status_check CHECK ((status = ANY (ARRAY['draft'::text, 'scheduled'::text, 'published'::text, 'archived'::text]))),
    CONSTRAINT platform_announcements_target_scope_check CHECK ((target_scope = ANY (ARRAY['all_institutes'::text, 'selected_institutes'::text, 'internal_staff'::text])))
);

CREATE TABLE public.platform_audit_logs (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    actor_id uuid,
    actor_type text DEFAULT 'platform_user'::text NOT NULL,
    actor_email text,
    actor_name text,
    target_institute_id uuid,
    target_user_id uuid,
    action text NOT NULL,
    resource text NOT NULL,
    resource_id text,
    support_session_id uuid,
    reason text,
    correlation_id text,
    ip_address text,
    user_agent text,
    status text DEFAULT 'success'::text NOT NULL,
    metadata jsonb DEFAULT '{}'::jsonb NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT platform_audit_logs_actor_type_check CHECK ((actor_type = ANY (ARRAY['platform_user'::text, 'institute_user'::text, 'system'::text, 'webhook'::text]))),
    CONSTRAINT platform_audit_logs_status_check CHECK ((status = ANY (ARRAY['success'::text, 'failed'::text, 'denied'::text])))
);

CREATE TABLE public.platform_backup_policies (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    policy_name text NOT NULL,
    auto_backup_enabled boolean DEFAULT true NOT NULL,
    schedule_frequency text DEFAULT 'daily'::text NOT NULL,
    schedule_time_ist text DEFAULT '02:00 IST'::text NOT NULL,
    rpo_target_minutes integer DEFAULT 60 NOT NULL,
    rto_target_minutes integer DEFAULT 45 NOT NULL,
    default_retention_days integer DEFAULT 30 NOT NULL,
    pitr_wal_enabled boolean DEFAULT true NOT NULL,
    encryption_algorithm text DEFAULT 'AES-256-GCM'::text NOT NULL,
    storage_bucket text DEFAULT 'supabase-backups/ap-south-1'::text NOT NULL,
    last_drill_at timestamp with time zone,
    last_drill_rto_seconds integer,
    last_drill_status text DEFAULT 'not_run'::text NOT NULL,
    updated_by uuid,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT platform_backup_policies_last_drill_status_check CHECK ((last_drill_status = ANY (ARRAY['not_run'::text, 'passed'::text, 'warning'::text, 'failed'::text]))),
    CONSTRAINT platform_backup_policies_schedule_frequency_check CHECK ((schedule_frequency = ANY (ARRAY['hourly'::text, 'every_6h'::text, 'daily'::text, 'weekly'::text])))
);

CREATE TABLE public.platform_calendar_events (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    title text NOT NULL,
    description text,
    event_type text DEFAULT 'operations'::text NOT NULL,
    status text DEFAULT 'scheduled'::text NOT NULL,
    start_at timestamp with time zone NOT NULL,
    end_at timestamp with time zone NOT NULL,
    all_day boolean DEFAULT false NOT NULL,
    target_institute_id uuid,
    location text,
    meeting_url text,
    color_hex text DEFAULT '#10B981'::text NOT NULL,
    organizer_id uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    calendar_id uuid,
    category text DEFAULT 'Operations'::text,
    priority text DEFAULT 'normal'::text,
    visibility text DEFAULT 'shared'::text,
    deleted_at timestamp with time zone,
    CONSTRAINT platform_calendar_events_event_type_check CHECK ((event_type = ANY (ARRAY['operations'::text, 'maintenance'::text, 'onboarding'::text, 'compliance'::text, 'release'::text, 'meeting'::text]))),
    CONSTRAINT platform_calendar_events_status_check CHECK ((status = ANY (ARRAY['scheduled'::text, 'in_progress'::text, 'completed'::text, 'cancelled'::text])))
);

CREATE TABLE public.platform_calendars (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    name text NOT NULL,
    description text,
    color text DEFAULT '#10B981'::text NOT NULL,
    type text DEFAULT 'operations'::text NOT NULL,
    is_system boolean DEFAULT false NOT NULL,
    is_default boolean DEFAULT false NOT NULL,
    is_archived boolean DEFAULT false NOT NULL,
    owner_id uuid,
    visibility text DEFAULT 'shared'::text NOT NULL,
    deleted_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.platform_compliance_reminders (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    institute_id uuid NOT NULL,
    agreement_id uuid,
    recipient_email text,
    message text NOT NULL,
    sent_by uuid,
    sent_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.platform_compliance_ropa (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    activity_code text NOT NULL,
    activity_name text NOT NULL,
    platform_role text DEFAULT 'data_processor'::text NOT NULL,
    purpose_of_processing text NOT NULL,
    lawful_basis text DEFAULT 'Institute Contract & Explicit Consent (DPDP Sec. 4 & 6)'::text NOT NULL,
    data_subjects text DEFAULT 'Students (<18), Parents/Guardians, Teachers & Staff'::text NOT NULL,
    personal_data_categories text NOT NULL,
    processes_children_data boolean DEFAULT false NOT NULL,
    parental_consent_required boolean DEFAULT false NOT NULL,
    retention_period text DEFAULT 'As per active Retention Policy'::text NOT NULL,
    security_controls text DEFAULT 'AES-256 at rest, TLS 1.3 in transit, Row-Level Tenant Isolation'::text NOT NULL,
    cross_border_transfer text DEFAULT 'None (Stored in India Region)'::text NOT NULL,
    status text DEFAULT 'active'::text NOT NULL,
    last_reviewed_at timestamp with time zone DEFAULT now() NOT NULL,
    created_by uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT platform_compliance_ropa_platform_role_check CHECK ((platform_role = ANY (ARRAY['data_processor'::text, 'data_fiduciary'::text, 'joint_fiduciary'::text]))),
    CONSTRAINT platform_compliance_ropa_status_check CHECK ((status = ANY (ARRAY['active'::text, 'under_review'::text, 'archived'::text])))
);

CREATE TABLE public.platform_compliance_settings (
    setting_key text NOT NULL,
    config jsonb DEFAULT '{}'::jsonb NOT NULL,
    updated_by uuid,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.platform_compliance_subprocessors (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    vendor_name text NOT NULL,
    service_purpose text NOT NULL,
    data_categories text DEFAULT 'Tenant Metadata'::text NOT NULL,
    data_region text DEFAULT 'Mumbai (ap-south-1)'::text NOT NULL,
    transfer_mechanism text DEFAULT 'India Data Residency (DPDP Sec. 16 Compliant)'::text NOT NULL,
    certifications text DEFAULT 'ISO 27001, SOC 2 Type II'::text NOT NULL,
    risk_level text DEFAULT 'low'::text NOT NULL,
    status text DEFAULT 'active'::text NOT NULL,
    notice_period_days integer DEFAULT 30 NOT NULL,
    dpa_signed_at timestamp with time zone,
    last_notice_sent_at timestamp with time zone,
    contact_email text,
    is_active boolean DEFAULT true NOT NULL,
    created_by uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT platform_compliance_subprocessors_notice_period_days_check CHECK ((notice_period_days >= 1)),
    CONSTRAINT platform_compliance_subprocessors_risk_level_check CHECK ((risk_level = ANY (ARRAY['low'::text, 'medium'::text, 'high'::text]))),
    CONSTRAINT platform_compliance_subprocessors_status_check CHECK ((status = ANY (ARRAY['active'::text, 'under_review'::text, 'deprecated'::text])))
);

CREATE TABLE public.platform_login_history (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    platform_user_id uuid,
    email text NOT NULL,
    status text NOT NULL,
    failure_reason text,
    ip_address text,
    user_agent text,
    location text,
    is_suspicious boolean DEFAULT false NOT NULL,
    metadata jsonb DEFAULT '{}'::jsonb NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT platform_login_history_status_check CHECK ((status = ANY (ARRAY['success'::text, 'failed'::text, 'mfa_failed'::text, 'locked'::text, 'suspicious'::text, 'logout'::text])))
);

CREATE TABLE public.platform_lookup_keys (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    key_code text NOT NULL,
    key_name text NOT NULL,
    description text,
    is_system boolean DEFAULT true NOT NULL,
    status text DEFAULT 'ACTIVE'::text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    key_type text DEFAULT 'CUSTOM'::text NOT NULL,
    icon text DEFAULT 'folder_outlined'::text NOT NULL,
    version integer DEFAULT 1 NOT NULL,
    created_by uuid,
    deleted_at timestamp with time zone,
    CONSTRAINT platform_lookup_keys_status_check CHECK ((status = ANY (ARRAY['ACTIVE'::text, 'INACTIVE'::text])))
);

CREATE TABLE public.platform_lookup_values (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    lookup_key_id uuid NOT NULL,
    value_code text NOT NULL,
    value_name text NOT NULL,
    description text,
    metadata jsonb DEFAULT '{}'::jsonb NOT NULL,
    sort_order integer DEFAULT 10 NOT NULL,
    status text DEFAULT 'ACTIVE'::text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    created_by uuid,
    deleted_at timestamp with time zone,
    CONSTRAINT platform_lookup_values_status_check CHECK ((status = ANY (ARRAY['ACTIVE'::text, 'INACTIVE'::text])))
);

CREATE TABLE public.platform_message_participants (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    thread_id uuid NOT NULL,
    platform_user_id uuid NOT NULL,
    last_read_at timestamp with time zone DEFAULT now()
);

CREATE TABLE public.platform_message_threads (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    title text,
    is_group boolean DEFAULT false NOT NULL,
    created_by uuid,
    last_message_at timestamp with time zone DEFAULT now() NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    description text DEFAULT ''::text,
    avatar_url text
);

CREATE TABLE public.platform_messages (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    thread_id uuid NOT NULL,
    sender_id uuid,
    content text NOT NULL,
    attachments jsonb DEFAULT '[]'::jsonb NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    message_type text DEFAULT 'text'::text NOT NULL,
    attachment_url text,
    file_name text,
    file_size integer,
    reply_to_id uuid,
    reactions jsonb DEFAULT '{}'::jsonb NOT NULL,
    is_pinned boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone
);

CREATE TABLE public.platform_notification_deliveries (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    notification_id uuid NOT NULL,
    institute_id uuid,
    recipient_email text,
    recipient_phone text,
    channel text NOT NULL,
    delivery_status text DEFAULT 'delivered'::text NOT NULL,
    error_message text,
    delivered_at timestamp with time zone DEFAULT now(),
    read_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT platform_notification_deliveries_channel_check CHECK ((channel = ANY (ARRAY['in_app'::text, 'email'::text, 'sms'::text]))),
    CONSTRAINT platform_notification_deliveries_delivery_status_check CHECK ((delivery_status = ANY (ARRAY['queued'::text, 'sent'::text, 'delivered'::text, 'failed'::text, 'read'::text])))
);

CREATE TABLE public.platform_notification_templates (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    code text NOT NULL,
    name text NOT NULL,
    category text DEFAULT 'announcement'::text NOT NULL,
    channels text[] DEFAULT ARRAY['in_app'::text, 'email'::text] NOT NULL,
    subject_template text NOT NULL,
    body_template text NOT NULL,
    is_active boolean DEFAULT true NOT NULL,
    created_by uuid,
    updated_by uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.platform_notifications (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    title text NOT NULL,
    message text NOT NULL,
    category text DEFAULT 'announcement'::text NOT NULL,
    severity text DEFAULT 'info'::text NOT NULL,
    target_scope text DEFAULT 'all_institutes'::text NOT NULL,
    target_institute_ids uuid[] DEFAULT ARRAY[]::uuid[] NOT NULL,
    channels text[] DEFAULT ARRAY['in_app'::text] NOT NULL,
    template_code text,
    status text DEFAULT 'sent'::text NOT NULL,
    scheduled_at timestamp with time zone,
    sent_at timestamp with time zone,
    created_by uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT platform_notifications_category_check CHECK ((category = ANY (ARRAY['announcement'::text, 'maintenance'::text, 'subscription'::text, 'security'::text, 'onboarding'::text]))),
    CONSTRAINT platform_notifications_severity_check CHECK ((severity = ANY (ARRAY['info'::text, 'warning'::text, 'critical'::text, 'success'::text]))),
    CONSTRAINT platform_notifications_status_check CHECK ((status = ANY (ARRAY['draft'::text, 'scheduled'::text, 'sent'::text, 'failed'::text]))),
    CONSTRAINT platform_notifications_target_scope_check CHECK ((target_scope = ANY (ARRAY['all_institutes'::text, 'selected_institutes'::text, 'platform_staff'::text])))
);

CREATE TABLE public.platform_permissions (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    permission_key text NOT NULL,
    module_key text NOT NULL,
    module_name text NOT NULL,
    action text NOT NULL,
    label text NOT NULL,
    description text,
    is_sensitive boolean DEFAULT false NOT NULL,
    display_order integer DEFAULT 0 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    portal text DEFAULT 'ADMIN'::text NOT NULL,
    pillar text DEFAULT 'Platform Administration'::text NOT NULL,
    screen_key text,
    tab_key text,
    feature_key text,
    resource_type text DEFAULT 'FEATURE'::text NOT NULL,
    route_pattern text,
    parent_key text,
    available_scopes text[] DEFAULT ARRAY['PLATFORM'::text, 'OWN'::text] NOT NULL
);

CREATE TABLE public.platform_retention_executions (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    policy_id uuid NOT NULL,
    dry_run boolean DEFAULT true NOT NULL,
    affected_records_count integer DEFAULT 0 NOT NULL,
    execution_summary text NOT NULL,
    executed_by uuid,
    executed_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.platform_role_change_history (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    role_id uuid,
    role_code text,
    actor_id uuid,
    action text NOT NULL,
    previous_state jsonb DEFAULT '{}'::jsonb NOT NULL,
    new_state jsonb DEFAULT '{}'::jsonb NOT NULL,
    reason text,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.platform_role_permission_drafts (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    role_id uuid NOT NULL,
    permission_key text NOT NULL,
    effect text NOT NULL,
    scope_level text DEFAULT 'PLATFORM'::text NOT NULL,
    updated_by uuid,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT platform_role_permission_drafts_effect_check CHECK ((effect = ANY (ARRAY['allow'::text, 'deny'::text])))
);

CREATE TABLE public.platform_role_permissions (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    role_id uuid NOT NULL,
    permission_id uuid,
    permission_key text NOT NULL,
    effect text DEFAULT 'allow'::text NOT NULL,
    granted_by uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    scope_level text DEFAULT 'PLATFORM'::text NOT NULL,
    CONSTRAINT platform_role_permissions_effect_check CHECK ((effect = ANY (ARRAY['allow'::text, 'deny'::text])))
);

CREATE TABLE public.platform_role_versions (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    role_id uuid NOT NULL,
    version_num integer DEFAULT 1 NOT NULL,
    note text,
    snapshot jsonb DEFAULT '[]'::jsonb NOT NULL,
    published_by uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.platform_roles (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    code text NOT NULL,
    name text NOT NULL,
    display_name text NOT NULL,
    description text,
    hierarchy_level integer DEFAULT 3 NOT NULL,
    is_system_owner boolean DEFAULT false NOT NULL,
    is_system_role boolean DEFAULT true NOT NULL,
    is_active boolean DEFAULT true NOT NULL,
    created_by uuid,
    updated_by uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    parent_role_id uuid,
    role_type text DEFAULT 'SYSTEM'::text NOT NULL,
    portal_access text DEFAULT 'ADMIN'::text NOT NULL,
    default_scope text DEFAULT 'PLATFORM'::text NOT NULL,
    inherit_permissions boolean DEFAULT true NOT NULL,
    perm_version integer DEFAULT 1 NOT NULL
);

CREATE TABLE public.platform_setting_versions (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    setting_id uuid NOT NULL,
    setting_key text NOT NULL,
    version integer NOT NULL,
    value_json jsonb NOT NULL,
    change_note text,
    changed_by uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.platform_settings (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    setting_key text NOT NULL,
    category text DEFAULT 'general'::text NOT NULL,
    value_json jsonb DEFAULT '{}'::jsonb NOT NULL,
    secret_masked_fields text[] DEFAULT ARRAY[]::text[] NOT NULL,
    version integer DEFAULT 1 NOT NULL,
    description text,
    updated_by uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.platform_system_alerts (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    title text NOT NULL,
    message text DEFAULT ''::text NOT NULL,
    body text DEFAULT ''::text NOT NULL,
    category text DEFAULT 'System'::text NOT NULL,
    priority text DEFAULT 'info'::text NOT NULL,
    status text DEFAULT 'New'::text NOT NULL,
    is_read boolean DEFAULT false NOT NULL,
    target_user_id uuid,
    target_institute_id uuid,
    metadata jsonb DEFAULT '{}'::jsonb NOT NULL,
    created_by uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.platform_ticket_internal_notes (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    ticket_id uuid NOT NULL,
    author_platform_user_id uuid NOT NULL,
    note text NOT NULL,
    is_escalation_note boolean DEFAULT false NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.platform_user_documents (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    platform_user_id uuid NOT NULL,
    document_type text DEFAULT 'Identity'::text NOT NULL,
    file_name text NOT NULL,
    file_url text NOT NULL,
    verification_status text DEFAULT 'Verified'::text NOT NULL,
    rejection_reason text,
    file_size bigint DEFAULT 0,
    mime_type text DEFAULT 'application/pdf'::text,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.platform_user_permission_overrides (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    permission_key text NOT NULL,
    effect text DEFAULT 'allow'::text NOT NULL,
    scope_level text DEFAULT 'PLATFORM'::text NOT NULL,
    expires_at timestamp with time zone,
    reason text,
    created_by uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT platform_user_permission_overrides_effect_check CHECK ((effect = ANY (ARRAY['allow'::text, 'deny'::text])))
);

CREATE TABLE public.platform_user_roles (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    platform_user_id uuid NOT NULL,
    role_id uuid NOT NULL,
    is_active boolean DEFAULT true NOT NULL,
    assigned_by uuid,
    assigned_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.platform_user_institute_scopes (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    platform_user_id uuid NOT NULL,
    institute_id uuid NOT NULL,
    granted_by uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.platform_users (
    id uuid NOT NULL,
    email text NOT NULL,
    full_name text NOT NULL,
    phone text,
    avatar_url text,
    department text DEFAULT 'Platform Operations'::text,
    designation text DEFAULT 'Platform Administrator'::text,
    status text DEFAULT 'active'::text NOT NULL,
    is_platform_owner boolean DEFAULT false NOT NULL,
    mfa_enabled boolean DEFAULT false NOT NULL,
    mfa_enforced boolean DEFAULT true NOT NULL,
    mfa_secret_enc text,
    mfa_backup_codes jsonb DEFAULT '[]'::jsonb NOT NULL,
    all_institutes_scope boolean DEFAULT true NOT NULL,
    failed_login_attempts integer DEFAULT 0 NOT NULL,
    locked_until timestamp with time zone,
    last_login_at timestamp with time zone,
    last_login_ip text,
    created_by uuid,
    updated_by uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    deleted_at timestamp with time zone,
    preferred_theme text DEFAULT 'Light'::text NOT NULL,
    preferred_primary_color text DEFAULT '#10B981'::text NOT NULL,
    bio text,
    timezone text DEFAULT 'Asia/Kolkata'::text NOT NULL,
    language text DEFAULT 'English (US)'::text NOT NULL,
    date_of_birth text DEFAULT '01/01/1990'::text,
    gender text DEFAULT 'Prefer not to say'::text,
    blood_group text DEFAULT 'O+'::text,
    nationality text DEFAULT 'Indian'::text,
    religion text DEFAULT ''::text,
    category text DEFAULT 'General'::text,
    address text DEFAULT ''::text,
    address_line1 text DEFAULT ''::text,
    address_line2 text DEFAULT ''::text,
    city text DEFAULT ''::text,
    state text DEFAULT ''::text,
    pincode text DEFAULT ''::text,
    country text DEFAULT 'India'::text,
    alternative_email text DEFAULT ''::text,
    alternative_phone text DEFAULT ''::text,
    emergency_contact_name text DEFAULT ''::text,
    emergency_contact_relation text DEFAULT ''::text,
    emergency_contact_phone text DEFAULT ''::text,
    email_notifications boolean DEFAULT true,
    sms_alerts boolean DEFAULT false,
    push_notifications boolean DEFAULT true,
    weekly_reports boolean DEFAULT true,
    system_alert_sounds boolean DEFAULT false NOT NULL,
    CONSTRAINT platform_users_status_check CHECK ((status = ANY (ARRAY['active'::text, 'inactive'::text, 'suspended'::text])))
);

CREATE TABLE public.platform_vault_secrets (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    secret_name text NOT NULL,
    secret_path text DEFAULT 'platform/prod'::text NOT NULL,
    secret_type text DEFAULT 'api_key'::text NOT NULL,
    environment text DEFAULT 'production'::text NOT NULL,
    status text DEFAULT 'active'::text NOT NULL,
    description text,
    encrypted_value bytea NOT NULL,
    masked_preview text DEFAULT 'â€¢â€¢â€¢â€¢â€¢â€¢â€¢â€¢'::text NOT NULL,
    version integer DEFAULT 1 NOT NULL,
    rotated_at timestamp with time zone,
    expires_at timestamp with time zone,
    created_by uuid,
    updated_by uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT platform_vault_secrets_environment_check CHECK ((environment = ANY (ARRAY['production'::text, 'staging'::text, 'development'::text, 'sandbox'::text]))),
    CONSTRAINT platform_vault_secrets_secret_type_check CHECK ((secret_type = ANY (ARRAY['api_key'::text, 'database'::text, 'webhook'::text, 'oauth'::text, 'smtp'::text, 'encryption'::text, 'certificate'::text, 'other'::text]))),
    CONSTRAINT platform_vault_secrets_status_check CHECK ((status = ANY (ARRAY['active'::text, 'rotating'::text, 'expired'::text, 'revoked'::text])))
);

CREATE TABLE public.platform_vault_versions (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    secret_id uuid NOT NULL,
    version integer NOT NULL,
    encrypted_value bytea NOT NULL,
    masked_preview text DEFAULT 'â€¢â€¢â€¢â€¢â€¢â€¢â€¢â€¢'::text NOT NULL,
    change_note text,
    changed_by uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.platform_work_boards (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    name text NOT NULL,
    code text NOT NULL,
    description text DEFAULT ''::text,
    board_type text DEFAULT 'KANBAN'::text NOT NULL,
    is_active boolean DEFAULT true NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.platform_work_checklists (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    work_item_id uuid NOT NULL,
    title text NOT NULL,
    is_completed boolean DEFAULT false NOT NULL,
    sort_order integer DEFAULT 0 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.platform_work_comments (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    work_item_id uuid NOT NULL,
    author_id uuid,
    comment text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.platform_work_items (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    item_code text NOT NULL,
    title text NOT NULL,
    description text,
    item_type text DEFAULT 'task'::text NOT NULL,
    status text DEFAULT 'todo'::text NOT NULL,
    priority text DEFAULT 'medium'::text NOT NULL,
    assignee_id uuid,
    reporter_id uuid,
    target_institute_id uuid,
    due_date timestamp with time zone,
    story_points integer DEFAULT 2 NOT NULL,
    tags text[] DEFAULT ARRAY[]::text[] NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    board_id uuid,
    sprint_id uuid,
    team_id uuid,
    parent_id uuid,
    category text DEFAULT 'Infrastructure'::text,
    severity text DEFAULT 'Medium'::text,
    reason text,
    progress_percentage integer DEFAULT 0 NOT NULL,
    rank double precision DEFAULT 1000.0 NOT NULL,
    estimated_hours double precision DEFAULT 0.0 NOT NULL,
    remaining_hours double precision DEFAULT 0.0 NOT NULL,
    actual_hours double precision DEFAULT 0.0 NOT NULL,
    start_date timestamp with time zone,
    deleted_at timestamp with time zone,
    CONSTRAINT platform_work_items_item_type_check CHECK ((item_type = ANY (ARRAY['epic'::text, 'story'::text, 'task'::text, 'bug'::text, 'incident'::text]))),
    CONSTRAINT platform_work_items_priority_check CHECK ((priority = ANY (ARRAY['low'::text, 'medium'::text, 'high'::text, 'critical'::text]))),
    CONSTRAINT platform_work_items_status_check CHECK ((status = ANY (ARRAY['backlog'::text, 'todo'::text, 'in_progress'::text, 'in_review'::text, 'done'::text, 'blocked'::text])))
);

CREATE TABLE public.platform_work_sprints (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    board_id uuid,
    name text NOT NULL,
    goal text DEFAULT ''::text,
    status text DEFAULT 'ACTIVE'::text NOT NULL,
    start_date date DEFAULT CURRENT_DATE NOT NULL,
    end_date date DEFAULT (CURRENT_DATE + 14) NOT NULL,
    capacity_points integer DEFAULT 40,
    created_by uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.platform_work_teams (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    name text NOT NULL,
    description text DEFAULT ''::text,
    team_type text DEFAULT 'PLATFORM_STAFF'::text,
    lead_id uuid,
    is_active boolean DEFAULT true NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.profiles (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    institute_id uuid,
    user_id text NOT NULL,
    full_name text NOT NULL,
    role text DEFAULT 'student'::text NOT NULL,
    class text,
    department text,
    designation text,
    roll_number integer,
    employee_id text,
    gender text,
    date_of_birth date,
    blood_group text,
    email text,
    phone text,
    admission_number text,
    nationality text DEFAULT 'Indian'::text,
    religion text,
    category text,
    address text,
    house text,
    avatar_url text,
    father_name text,
    father_occupation text,
    father_phone text,
    mother_name text,
    mother_occupation text,
    mother_phone text,
    local_guardian text,
    qualification text,
    experience_years integer DEFAULT 0,
    rating numeric(2,1) DEFAULT 0.0,
    xp_points integer DEFAULT 0,
    learning_streak integer DEFAULT 0,
    best_streak integer DEFAULT 0,
    last_login timestamp with time zone DEFAULT CURRENT_DATE,
    created_at timestamp with time zone DEFAULT now(),
    updated_at timestamp with time zone DEFAULT now(),
    session text,
    bio text,
    joining_date date DEFAULT now(),
    specialization text,
    failed_login_attempts integer DEFAULT 0 NOT NULL,
    lockout_until timestamp with time zone,
    status text DEFAULT 'Active'::text,
    last_failed_login timestamp with time zone,
    two_factor_enabled boolean DEFAULT false,
    alternative_email text,
    alternative_phone character varying(50),
    emergency_contact_name text,
    emergency_contact_phone character varying(50),
    email_notifications boolean DEFAULT true,
    sms_alerts boolean DEFAULT false,
    push_notifications boolean DEFAULT true,
    weekly_reports boolean DEFAULT true,
    system_alert_sounds boolean DEFAULT false,
    created_by uuid,
    updated_by uuid,
    manager_id uuid,
    is_verified boolean DEFAULT false,
    is_online boolean DEFAULT false,
    last_seen_at timestamp with time zone DEFAULT now(),
    ward_student_id uuid,
    preferred_language character varying(50) DEFAULT 'English (US)'::character varying,
    timezone character varying(100) DEFAULT '(GMT +05:30) Asia/Kolkata'::character varying,
    preferred_theme character varying(20) DEFAULT 'system'::character varying,
    address_line1 text,
    address_line2 text,
    city character varying(100),
    state character varying(100),
    pincode character varying(20),
    country character varying(100) DEFAULT 'India'::character varying,
    guardian_relationship character varying(50),
    guardian_phone character varying(30),
    guardian_email character varying(255),
    guardian_address text,
    two_factor_secret text,
    two_factor_backup_codes jsonb DEFAULT '[]'::jsonb,
    email_verified boolean DEFAULT false,
    phone_verified boolean DEFAULT false,
    emergency_contact_relation character varying(50),
    pan_number character varying(50),
    bank_name character varying(150),
    account_number character varying(100),
    ifsc_code character varying(50),
    role_id uuid,
    preferred_primary_color text,
    CONSTRAINT profiles_gender_check CHECK ((gender = ANY (ARRAY['Male'::text, 'Female'::text, 'Other'::text]))),
    CONSTRAINT profiles_status_check CHECK ((status = ANY (ARRAY['Active'::text, 'Inactive'::text, 'Locked'::text])))
);

CREATE TABLE public.rbac_permission_catalog (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    permission_key text NOT NULL,
    module_id text NOT NULL,
    module_name text NOT NULL,
    portal text DEFAULT 'ADMIN'::text NOT NULL,
    pillar text DEFAULT 'General'::text NOT NULL,
    screen_key text NOT NULL,
    tab_key text,
    feature_key text,
    resource_type text NOT NULL,
    action text NOT NULL,
    label text NOT NULL,
    description text,
    route_pattern text,
    parent_key text,
    display_order integer DEFAULT 0 NOT NULL,
    is_sensitive boolean DEFAULT false NOT NULL,
    available_scopes text[] DEFAULT ARRAY['ALL_INSTITUTES'::text, 'INSTITUTE'::text, 'CAMPUS'::text, 'DEPARTMENT'::text, 'CLASS_SECTION'::text, 'ASSIGNED'::text, 'SELF'::text] NOT NULL,
    endpoint_patterns jsonb DEFAULT '[]'::jsonb NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT rbac_permission_catalog_portal_check CHECK ((portal = ANY (ARRAY['ADMIN'::text, 'ACADEMIC'::text, 'DRIVER'::text, 'SHARED'::text]))),
    CONSTRAINT rbac_permission_catalog_resource_type_check CHECK ((resource_type = ANY (ARRAY['MODULE'::text, 'SCREEN'::text, 'TAB'::text, 'FEATURE'::text, 'CRUD'::text])))
);

CREATE TABLE public.rbac_role_permissions (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    role_id uuid NOT NULL,
    permission_key text NOT NULL,
    effect text NOT NULL,
    scope_level text DEFAULT 'INSTITUTE'::text NOT NULL,
    is_draft boolean DEFAULT false NOT NULL,
    conditions jsonb DEFAULT '{}'::jsonb NOT NULL,
    updated_by uuid,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT rbac_role_permissions_effect_check CHECK ((effect = ANY (ARRAY['allow'::text, 'deny'::text]))),
    CONSTRAINT rbac_role_permissions_scope_level_check CHECK ((scope_level = ANY (ARRAY['ALL_INSTITUTES'::text, 'INSTITUTE'::text, 'CAMPUS'::text, 'DEPARTMENT'::text, 'CLASS_SECTION'::text, 'ASSIGNED'::text, 'SELF'::text])))
);

CREATE TABLE public.rbac_role_versions (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    role_id uuid NOT NULL,
    institute_id uuid,
    version_num integer NOT NULL,
    snapshot jsonb NOT NULL,
    published_by uuid,
    note text,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.rbac_user_overrides (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    institute_id uuid,
    permission_key text NOT NULL,
    effect text NOT NULL,
    scope_level text,
    expires_at timestamp with time zone,
    reason text,
    granted_by uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT rbac_user_overrides_effect_check CHECK ((effect = ANY (ARRAY['allow'::text, 'deny'::text]))),
    CONSTRAINT rbac_user_overrides_scope_level_check CHECK (((scope_level IS NULL) OR (scope_level = ANY (ARRAY['ALL_INSTITUTES'::text, 'INSTITUTE'::text, 'CAMPUS'::text, 'DEPARTMENT'::text, 'CLASS_SECTION'::text, 'ASSIGNED'::text, 'SELF'::text]))))
);

CREATE TABLE public.institute_admin_invitations (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    institute_id uuid NOT NULL,
    email text NOT NULL,
    full_name text NOT NULL,
    phone text,
    role_name text DEFAULT 'admin'::text NOT NULL,
    invitation_token_hash text NOT NULL,
    status text DEFAULT 'pending'::text NOT NULL,
    expires_at timestamp with time zone NOT NULL,
    accepted_at timestamp with time zone,
    activated_user_id uuid,
    invited_by uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT institute_admin_invitations_status_check CHECK ((status = ANY (ARRAY['pending'::text, 'accepted'::text, 'expired'::text, 'revoked'::text])))
);

CREATE TABLE public.institute_agreements (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    code text NOT NULL,
    agreement_type text NOT NULL,
    title text NOT NULL,
    summary text,
    is_mandatory boolean DEFAULT true NOT NULL,
    requires_reacceptance_on_major boolean DEFAULT true NOT NULL,
    status text DEFAULT 'active'::text NOT NULL,
    created_by uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT institute_agreements_agreement_type_check CHECK ((agreement_type = ANY (ARRAY['msa_saas'::text, 'privacy_policy'::text, 'dpa'::text, 'children_data_notice'::text, 'acceptable_use'::text, 'sla_addendum'::text]))),
    CONSTRAINT institute_agreements_status_check CHECK ((status = ANY (ARRAY['draft'::text, 'active'::text, 'archived'::text])))
);

CREATE TABLE public.institute_backup_archives (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    institute_id uuid NOT NULL,
    backup_code text NOT NULL,
    backup_type text DEFAULT 'manual'::text NOT NULL,
    scope text DEFAULT 'full_institute'::text NOT NULL,
    destination_mode text DEFAULT 'server_and_minio'::text NOT NULL,
    file_name text NOT NULL,
    file_path text,
    minio_object_key text,
    size_bytes bigint DEFAULT 0 NOT NULL,
    total_tables integer DEFAULT 0 NOT NULL,
    total_rows integer DEFAULT 0 NOT NULL,
    checksum_sha256 text NOT NULL,
    is_encrypted boolean DEFAULT false NOT NULL,
    format_version text DEFAULT '2.0'::text NOT NULL,
    manifest_json jsonb DEFAULT '{}'::jsonb NOT NULL,
    status text DEFAULT 'completed'::text NOT NULL,
    notes text,
    created_by uuid,
    verified_at timestamp with time zone,
    verified_by uuid,
    restored_at timestamp with time zone,
    restored_by uuid,
    expires_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.institute_backup_schedules (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    institute_id uuid NOT NULL,
    is_enabled boolean DEFAULT true NOT NULL,
    frequency text DEFAULT 'daily'::text NOT NULL,
    run_hour_utc integer DEFAULT 2 NOT NULL,
    run_minute_utc integer DEFAULT 0 NOT NULL,
    retention_count integer DEFAULT 14 NOT NULL,
    retention_days integer DEFAULT 30 NOT NULL,
    destination_mode text DEFAULT 'server_and_minio'::text NOT NULL,
    encrypt_backups boolean DEFAULT false NOT NULL,
    backup_scope text DEFAULT 'full_institute'::text NOT NULL,
    include_sections text[] DEFAULT ARRAY['core_config'::text, 'identity_auth'::text, 'academics'::text, 'finance'::text, 'hr'::text, 'operations'::text, 'communications'::text] NOT NULL,
    auto_verify_checksum boolean DEFAULT true NOT NULL,
    notify_emails text[] DEFAULT ARRAY[]::text[] NOT NULL,
    last_run_at timestamp with time zone,
    next_run_at timestamp with time zone,
    last_status text DEFAULT 'idle'::text,
    last_backup_id uuid,
    updated_by uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.institute_domains (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    institute_id uuid NOT NULL,
    domain text NOT NULL,
    portal_type text DEFAULT 'admin'::text NOT NULL,
    is_primary boolean DEFAULT true NOT NULL,
    enforce_https boolean DEFAULT true NOT NULL,
    is_active boolean DEFAULT true NOT NULL,
    verification_token text DEFAULT encode(extensions.gen_random_bytes(12), 'hex'::text) NOT NULL,
    dns_status text DEFAULT 'pending'::text NOT NULL,
    tls_status text DEFAULT 'pending'::text NOT NULL,
    last_checked_at timestamp with time zone,
    last_resolved_ips jsonb DEFAULT '[]'::jsonb NOT NULL,
    last_resolved_cname text,
    last_error text,
    verified_at timestamp with time zone,
    created_by uuid,
    updated_by uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT institute_domains_dns_status_check CHECK ((dns_status = ANY (ARRAY['pending'::text, 'verified'::text, 'error'::text]))),
    CONSTRAINT institute_domains_portal_type_check CHECK ((portal_type = ANY (ARRAY['partner'::text, 'partners_console'::text, 'admin'::text, 'academic'::text]))),
    CONSTRAINT institute_domains_tls_status_check CHECK ((tls_status = ANY (ARRAY['pending'::text, 'active'::text, 'error'::text])))
);

CREATE TABLE public.institute_feature_overrides (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    institute_id uuid NOT NULL,
    feature_key text NOT NULL,
    is_enabled boolean,
    limit_override integer,
    reason text,
    expires_at timestamp with time zone,
    updated_by uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.institute_integration_connectors (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    institute_id uuid NOT NULL,
    connector_code text NOT NULL,
    category text DEFAULT 'GENERAL'::text NOT NULL,
    display_name text NOT NULL,
    is_enabled boolean DEFAULT false NOT NULL,
    config_json jsonb DEFAULT '{}'::jsonb NOT NULL,
    secrets_enc jsonb DEFAULT '{}'::jsonb NOT NULL,
    health_status text DEFAULT 'unconfigured'::text NOT NULL,
    last_tested_at timestamp with time zone,
    last_error text,
    updated_by uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.institute_mail_subscriptions (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    institute_id uuid,
    enabled boolean DEFAULT true,
    pricing_model text DEFAULT 'per_email'::text,
    rate_per_unit numeric DEFAULT 0.10,
    monthly_limit integer DEFAULT 5000,
    emails_sent integer DEFAULT 0,
    created_at timestamp with time zone DEFAULT now(),
    updated_at timestamp with time zone DEFAULT now(),
    mail_host text DEFAULT 'smtp.gmail.com'::text,
    mail_port integer DEFAULT 587,
    mail_username text,
    mail_password text,
    mail_server_size_limit_mb numeric DEFAULT 1024.00,
    mail_server_size_used_mb numeric DEFAULT 0.00,
    mail_plan_code text DEFAULT 'mail_starter'::text,
    created_by uuid,
    updated_by uuid
);

CREATE TABLE public.institute_storage_usage (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    institute_id uuid NOT NULL,
    files_count bigint DEFAULT 0 NOT NULL,
    file_storage_mb numeric(12,2) DEFAULT 0.00 NOT NULL,
    db_rows_estimate bigint DEFAULT 0 NOT NULL,
    db_size_mb numeric(12,2) DEFAULT 0.00 NOT NULL,
    quota_mb numeric(12,2) DEFAULT 5120.00 NOT NULL,
    last_calculated_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.institute_subscriptions (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    institute_id uuid NOT NULL,
    plan_id uuid,
    plan_code text DEFAULT 'premium'::text NOT NULL,
    billing_cycle text DEFAULT 'yearly'::text NOT NULL,
    status text DEFAULT 'active'::text NOT NULL,
    trial_starts_at timestamp with time zone,
    trial_ends_at timestamp with time zone,
    current_period_start timestamp with time zone DEFAULT now() NOT NULL,
    current_period_end timestamp with time zone DEFAULT (now() + '365 days'::interval) NOT NULL,
    grace_period_days integer DEFAULT 7 NOT NULL,
    grace_period_ends_at timestamp with time zone,
    auto_renew boolean DEFAULT true NOT NULL,
    unit_price numeric(12,2) DEFAULT 0.00 NOT NULL,
    currency text DEFAULT 'INR'::text NOT NULL,
    cancelled_at timestamp with time zone,
    cancel_reason text,
    created_by uuid,
    updated_by uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT institute_subscriptions_billing_cycle_check CHECK ((billing_cycle = ANY (ARRAY['trial'::text, 'monthly'::text, 'yearly'::text, 'custom'::text]))),
    CONSTRAINT institute_subscriptions_status_check CHECK ((status = ANY (ARRAY['trial'::text, 'active'::text, 'grace_period'::text, 'expired'::text, 'suspended'::text, 'cancelled'::text])))
);

CREATE TABLE public.institute_usage_metrics (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    institute_id uuid NOT NULL,
    metric_date date DEFAULT CURRENT_DATE NOT NULL,
    active_users integer DEFAULT 0 NOT NULL,
    students_count integer DEFAULT 0 NOT NULL,
    teachers_count integer DEFAULT 0 NOT NULL,
    parents_count integer DEFAULT 0 NOT NULL,
    api_calls_count bigint DEFAULT 0 NOT NULL,
    storage_used_mb numeric(12,2) DEFAULT 0.00 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.institute_webhook_deliveries (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    institute_id uuid NOT NULL,
    webhook_id uuid NOT NULL,
    event_id text NOT NULL,
    event_type text NOT NULL,
    request_headers jsonb DEFAULT '{}'::jsonb NOT NULL,
    payload_json jsonb DEFAULT '{}'::jsonb NOT NULL,
    status_code integer,
    latency_ms integer,
    response_body text,
    attempt_count integer DEFAULT 1 NOT NULL,
    status text DEFAULT 'PENDING'::text NOT NULL,
    error_message text,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.institute_webhook_endpoints (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    institute_id uuid NOT NULL,
    name text NOT NULL,
    endpoint_url text NOT NULL,
    subscribed_events text[] DEFAULT ARRAY['*'::text] NOT NULL,
    signing_secret text NOT NULL,
    secondary_secret text,
    rotation_expires_at timestamp with time zone,
    is_active boolean DEFAULT true NOT NULL,
    consecutive_failures integer DEFAULT 0 NOT NULL,
    circuit_open boolean DEFAULT false NOT NULL,
    last_delivery_at timestamp with time zone,
    last_status_code integer,
    last_latency_ms integer,
    created_by uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.institutes (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    name text NOT NULL,
    address text,
    phone text,
    logo_url text,
    created_at timestamp with time zone DEFAULT now(),
    subscription_status text DEFAULT 'active'::text,
    subscription_tier text DEFAULT 'premium'::text,
    subscription_start_date timestamp with time zone DEFAULT now(),
    subscription_end_date timestamp with time zone DEFAULT (now() + '1 year'::interval),
    pricing_model text DEFAULT 'per_student'::text,
    pricing_rate numeric DEFAULT 10.00,
    max_students integer DEFAULT 1000,
    owner_email text,
    owner_name text,
    send_renewal_reminders boolean DEFAULT true,
    module_toggles jsonb,
    board text,
    created_by uuid,
    updated_by uuid,
    updated_at timestamp with time zone DEFAULT now(),
    institute_code text,
    institute_email text,
    custom_domain text,
    branding jsonb DEFAULT '{}'::jsonb NOT NULL,
    academic_config jsonb DEFAULT '{}'::jsonb NOT NULL,
    suspended_at timestamp with time zone,
    suspended_reason text,
    suspended_by uuid,
    activated_at timestamp with time zone,
    deleted_at timestamp with time zone,
    retention_hold_until timestamp with time zone
);

CREATE TABLE public.subscription_events (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    institute_id uuid NOT NULL,
    subscription_id uuid,
    event_type text NOT NULL,
    previous_plan text,
    new_plan text,
    previous_status text,
    new_status text,
    actor_id uuid,
    reason text,
    metadata jsonb DEFAULT '{}'::jsonb NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.subscription_features (
    feature_key text NOT NULL,
    feature_name text NOT NULL,
    category text DEFAULT 'module'::text NOT NULL,
    value_type text DEFAULT 'boolean'::text NOT NULL,
    module_id text,
    description text,
    default_limit integer,
    display_order integer DEFAULT 0 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT subscription_features_value_type_check CHECK ((value_type = ANY (ARRAY['boolean'::text, 'limit'::text])))
);

CREATE TABLE public.subscription_invoices (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    invoice_number text NOT NULL,
    institute_id uuid NOT NULL,
    subscription_id uuid,
    plan_id uuid,
    billing_cycle text DEFAULT 'monthly'::text NOT NULL,
    subtotal numeric(12,2) DEFAULT 0.00 NOT NULL,
    tax_amount numeric(12,2) DEFAULT 0.00 NOT NULL,
    discount_amount numeric(12,2) DEFAULT 0.00 NOT NULL,
    total_amount numeric(12,2) DEFAULT 0.00 NOT NULL,
    currency text DEFAULT 'INR'::text NOT NULL,
    status text DEFAULT 'issued'::text NOT NULL,
    due_date timestamp with time zone DEFAULT (now() + '14 days'::interval) NOT NULL,
    paid_at timestamp with time zone,
    billing_period_start timestamp with time zone,
    billing_period_end timestamp with time zone,
    line_items jsonb DEFAULT '[]'::jsonb NOT NULL,
    notes text,
    created_by uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT subscription_invoices_status_check CHECK ((status = ANY (ARRAY['draft'::text, 'issued'::text, 'paid'::text, 'failed'::text, 'void'::text, 'refunded'::text, 'overdue'::text])))
);

CREATE TABLE public.subscription_payments (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    invoice_id uuid,
    institute_id uuid NOT NULL,
    gateway text DEFAULT 'razorpay'::text NOT NULL,
    gateway_order_id text,
    gateway_payment_id text,
    idempotency_key text NOT NULL,
    amount numeric(12,2) NOT NULL,
    currency text DEFAULT 'INR'::text NOT NULL,
    status text DEFAULT 'pending'::text NOT NULL,
    webhook_verified boolean DEFAULT false NOT NULL,
    failure_reason text,
    raw_event jsonb DEFAULT '{}'::jsonb NOT NULL,
    recorded_by uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT subscription_payments_gateway_check CHECK ((gateway = ANY (ARRAY['razorpay'::text, 'upi'::text, 'bank_transfer'::text, 'manual'::text]))),
    CONSTRAINT subscription_payments_status_check CHECK ((status = ANY (ARRAY['pending'::text, 'captured'::text, 'failed'::text, 'refunded'::text])))
);

CREATE TABLE public.subscription_plan_features (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    plan_id uuid NOT NULL,
    feature_key text NOT NULL,
    is_enabled boolean DEFAULT true NOT NULL,
    limit_value integer
);

CREATE TABLE public.subscription_plans (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    name text NOT NULL,
    code text NOT NULL,
    price_per_month numeric DEFAULT 0.00,
    price_per_year numeric DEFAULT 0.00,
    features jsonb DEFAULT '[]'::jsonb,
    discount_percent numeric DEFAULT 0.00,
    offer_text text,
    created_at timestamp with time zone DEFAULT now(),
    updated_at timestamp with time zone DEFAULT now(),
    plan_type text DEFAULT 'erp'::text,
    created_by uuid,
    updated_by uuid,
    description text,
    trial_days integer DEFAULT 14 NOT NULL,
    grace_period_days integer DEFAULT 7 NOT NULL,
    max_students integer DEFAULT 500 NOT NULL,
    max_teachers integer DEFAULT 50 NOT NULL,
    max_users integer DEFAULT 600 NOT NULL,
    max_storage_mb integer DEFAULT 5120 NOT NULL,
    is_active boolean DEFAULT true NOT NULL,
    sort_order integer DEFAULT 10 NOT NULL,
    max_institutes integer DEFAULT 25 NOT NULL,
    default_revenue_share_pct numeric(5,2) DEFAULT 15.00 NOT NULL
);

CREATE TABLE public.support_access_approvals (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    session_id uuid NOT NULL,
    requested_by uuid NOT NULL,
    approved_by uuid,
    status text DEFAULT 'pending'::text NOT NULL,
    decision_note text,
    decided_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT support_access_approvals_status_check CHECK ((status = ANY (ARRAY['pending'::text, 'approved'::text, 'rejected'::text])))
);

CREATE TABLE public.support_permission_definitions (
    permission_key text NOT NULL,
    label text NOT NULL,
    category text NOT NULL,
    description text,
    is_sensitive boolean DEFAULT false NOT NULL,
    maps_to_institute_keys text[] DEFAULT ARRAY[]::text[] NOT NULL,
    display_order integer DEFAULT 0 NOT NULL
);

CREATE TABLE public.support_session_events (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    session_id uuid NOT NULL,
    platform_user_id uuid NOT NULL,
    institute_id uuid NOT NULL,
    http_method text NOT NULL,
    endpoint_path text NOT NULL,
    action text NOT NULL,
    resource text NOT NULL,
    resource_id text,
    status_code integer DEFAULT 200 NOT NULL,
    correlation_id text,
    metadata jsonb DEFAULT '{}'::jsonb NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.support_session_permissions (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    session_id uuid NOT NULL,
    permission_key text NOT NULL,
    is_sensitive boolean DEFAULT false NOT NULL,
    granted boolean DEFAULT true NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.support_sessions (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    session_code text NOT NULL,
    platform_user_id uuid NOT NULL,
    institute_id uuid NOT NULL,
    target_context_role text DEFAULT 'institute_support_viewer'::text NOT NULL,
    target_user_id uuid,
    reason text NOT NULL,
    ticket_id uuid,
    status text DEFAULT 'active'::text NOT NULL,
    requires_approval boolean DEFAULT false NOT NULL,
    duration_minutes integer DEFAULT 30 NOT NULL,
    started_at timestamp with time zone,
    expires_at timestamp with time zone,
    ended_at timestamp with time zone,
    ended_by uuid,
    revoke_reason text,
    ip_address text,
    user_agent text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT support_sessions_duration_minutes_check CHECK (((duration_minutes >= 5) AND (duration_minutes <= 240))),
    CONSTRAINT support_sessions_reason_check CHECK ((char_length(TRIM(BOTH FROM reason)) >= 10)),
    CONSTRAINT support_sessions_status_check CHECK ((status = ANY (ARRAY['pending_approval'::text, 'active'::text, 'expired'::text, 'revoked'::text, 'ended'::text, 'rejected'::text])))
);

CREATE TABLE public.support_tickets (
    id uuid DEFAULT extensions.uuid_generate_v4() NOT NULL,
    ticket_number text NOT NULL,
    subject text NOT NULL,
    description text DEFAULT ''::text NOT NULL,
    category text DEFAULT 'Partner Operations'::text NOT NULL,
    priority text DEFAULT 'Medium'::text NOT NULL,
    status text DEFAULT 'Open'::text NOT NULL,
    partner_id uuid,
    requested_by_name text DEFAULT ''::text NOT NULL,
    requested_by_email text DEFAULT ''::text NOT NULL,
    assigned_to_id uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT support_tickets_priority_check CHECK ((priority = ANY (ARRAY['Low'::text, 'Medium'::text, 'High'::text, 'Critical'::text]))),
    CONSTRAINT support_tickets_status_check CHECK ((status = ANY (ARRAY['Open'::text, 'In Progress'::text, 'Pending Partner'::text, 'Escalated'::text, 'Resolved'::text, 'Closed'::text])))
);

CREATE TABLE public.system_config (
    id text DEFAULT 'global'::text NOT NULL,
    system_title text DEFAULT 'SHAMIIT Master Control Plane'::text NOT NULL,
    company_name text DEFAULT 'Shami Innovation and Technologies LLP'::text NOT NULL,
    support_email text DEFAULT 'support@shamiit.com'::text NOT NULL,
    primary_color text DEFAULT '#10B981'::text NOT NULL,
    theme_mode text DEFAULT 'Light'::text NOT NULL,
    timezone text DEFAULT 'Asia/Kolkata'::text NOT NULL,
    date_format text DEFAULT 'dd MMM yyyy'::text NOT NULL,
    enforce_mfa boolean DEFAULT false NOT NULL,
    allow_partner_self_onboarding boolean DEFAULT false NOT NULL,
    maintenance_mode boolean DEFAULT false NOT NULL,
    api_rate_limit_rpm integer DEFAULT 500 NOT NULL,
    extra_settings jsonb DEFAULT '{}'::jsonb NOT NULL,
    updated_by uuid,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.system_configurations (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    institute_id uuid,
    system_name text DEFAULT 'Institute ERP'::text NOT NULL,
    system_title text DEFAULT 'Next Generation Institute Management'::text NOT NULL,
    system_logo text,
    favicon text,
    default_language text DEFAULT 'English'::text NOT NULL,
    default_timezone text DEFAULT '(UTC+05:30) Asia/Kolkata'::text NOT NULL,
    date_format text DEFAULT 'May 24, 2025 (MMM DD, YYYY)'::text NOT NULL,
    time_format text DEFAULT '12 Hour (hh:mm AM/PM)'::text NOT NULL,
    allow_new_registrations boolean DEFAULT true NOT NULL,
    maintenance_mode boolean DEFAULT false NOT NULL,
    multi_institution_support boolean DEFAULT true NOT NULL,
    data_anonymization boolean DEFAULT false NOT NULL,
    enable_two_factor boolean DEFAULT true NOT NULL,
    email_notifications boolean DEFAULT true NOT NULL,
    sms_notifications boolean DEFAULT true NOT NULL,
    auto_logout_minutes integer DEFAULT 30 NOT NULL,
    session_timeout_minutes integer DEFAULT 120 NOT NULL,
    login_page_message text DEFAULT 'Welcome to Institute ERP. Please login with your credentials.'::text NOT NULL,
    security_settings jsonb DEFAULT '{}'::jsonb NOT NULL,
    email_sms_settings jsonb DEFAULT '{}'::jsonb NOT NULL,
    modules_settings jsonb DEFAULT '{}'::jsonb NOT NULL,
    appearance_settings jsonb DEFAULT '{}'::jsonb NOT NULL,
    payments_settings jsonb DEFAULT '{}'::jsonb NOT NULL,
    integrations_settings jsonb DEFAULT '{}'::jsonb NOT NULL,
    backup_restore_settings jsonb DEFAULT '{}'::jsonb NOT NULL,
    advanced_settings jsonb DEFAULT '{}'::jsonb NOT NULL,
    created_at timestamp with time zone DEFAULT timezone('utc'::text, now()) NOT NULL,
    updated_at timestamp with time zone DEFAULT timezone('utc'::text, now()) NOT NULL,
    contact_email text DEFAULT 'support@instituteerp.com'::text NOT NULL,
    contact_phone text DEFAULT '+91 98765 43210'::text NOT NULL,
    contact_address text DEFAULT 'Institute ERP Solutions Pvt. Ltd., Plot No. 123, Tech Park, Sector 62, Noida, Uttar Pradesh - 201309, India'::text NOT NULL,
    live_chat_info text DEFAULT 'Available in the application'::text NOT NULL,
    created_by uuid,
    updated_by uuid
);

CREATE TABLE public.user_active_sessions (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    token text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    expires_at timestamp with time zone NOT NULL,
    device_name character varying(100) DEFAULT 'Unknown Device'::character varying,
    browser_name character varying(100) DEFAULT 'Unknown Browser'::character varying,
    ip_address character varying(45) DEFAULT '127.0.0.1'::character varying,
    location character varying(150) DEFAULT 'Unknown Location'::character varying,
    last_active timestamp with time zone DEFAULT now(),
    created_by uuid,
    updated_by uuid,
    updated_at timestamp with time zone DEFAULT now()
);

CREATE TABLE public.user_settings (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    institute_id uuid,
    user_id uuid,
    push_notifications boolean DEFAULT true,
    sms_alerts boolean DEFAULT true,
    email_reports boolean DEFAULT false,
    ai_personalization boolean DEFAULT true,
    biometric_login boolean DEFAULT true,
    dark_mode boolean DEFAULT false,
    language text DEFAULT 'en'::text,
    updated_at timestamp with time zone DEFAULT now(),
    created_by uuid,
    updated_by uuid,
    created_at timestamp with time zone DEFAULT now()
);

CREATE TABLE public.vault_secret_metadata (
    secret_id uuid NOT NULL,
    path text NOT NULL,
    secret_type text NOT NULL,
    next_rotation timestamp with time zone,
    status text DEFAULT 'Active'::text NOT NULL,
    created_by text DEFAULT 'Super Admin'::text NOT NULL,
    modified_by text DEFAULT 'System'::text NOT NULL,
    version integer DEFAULT 1 NOT NULL,
    updated_by uuid,
    created_at timestamp with time zone DEFAULT now(),
    updated_at timestamp with time zone DEFAULT now(),
    scope text DEFAULT 'global'::text NOT NULL,
    user_id uuid,
    secret_key_name text,
    CONSTRAINT vault_secret_metadata_scope_check CHECK ((scope = ANY (ARRAY['global'::text, 'individual'::text])))
);

CREATE TABLE public.vault_secret_versions (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    secret_id uuid,
    version integer NOT NULL,
    secret_value text NOT NULL,
    created_at timestamp with time zone DEFAULT now(),
    created_by text DEFAULT 'Super Admin'::text NOT NULL,
    updated_by uuid,
    updated_at timestamp with time zone DEFAULT now()
);

