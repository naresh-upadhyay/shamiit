-- 012: Company HQ + B2B Partner Control Plane Unification
-- ============================================================
-- 1. Separates Corporate HQ ('00000000-0000-0000-0000-000000000001') from managed
--    B2B Partners (public.master_partners) across all /api/platform/* views & SPs.
-- 2. Enables 'partner' custom domains in school_domains & syncs bidirectionally
--    with public.partner_domains for white-label Partner Portal activation.
-- 3. Syncs partner_subscriptions & partner_invoices with school_subscriptions &
--    subscription_invoices, and computes real Company Ops + Partner Ecosystem KPIs.

-- 1. Relax portal_type & status checks to support B2B Partner Custom Domains natively
ALTER TABLE public.school_domains DROP CONSTRAINT IF EXISTS school_domains_portal_type_check;
ALTER TABLE public.school_domains
    ADD CONSTRAINT school_domains_portal_type_check
    CHECK (portal_type = ANY (ARRAY['partner'::text, 'partners_console'::text, 'admin'::text, 'academic'::text]));

ALTER TABLE public.partner_domains DROP CONSTRAINT IF EXISTS partner_domains_dns_status_check;
ALTER TABLE public.partner_domains
    ADD CONSTRAINT partner_domains_dns_status_check
    CHECK (dns_status = ANY (ARRAY['pending'::text, 'verified'::text, 'failed'::text, 'error'::text]));

ALTER TABLE public.partner_domains DROP CONSTRAINT IF EXISTS partner_domains_tls_status_check;
ALTER TABLE public.partner_domains
    ADD CONSTRAINT partner_domains_tls_status_check
    CHECK (tls_status = ANY (ARRAY['pending'::text, 'active'::text, 'failed'::text, 'error'::text]));

-- Add revenue_share_pct & max_schools columns on subscription_plans if missing
ALTER TABLE public.subscription_plans ADD COLUMN IF NOT EXISTS max_schools INT NOT NULL DEFAULT 25;
ALTER TABLE public.subscription_plans ADD COLUMN IF NOT EXISTS default_revenue_share_pct NUMERIC(5,2) NOT NULL DEFAULT 15.00;

-- Update partner plan tiers in subscription_plans + mark legacy school tiers inactive on shamiit.com
UPDATE public.subscription_plans
SET is_active = FALSE, plan_type = 'legacy_school'
WHERE code IN ('basic', 'premium', 'enterprise') AND COALESCE(plan_type, 'erp') = 'erp';

INSERT INTO public.subscription_plans (
    code, name, plan_type, description, price_per_month, price_per_year,
    trial_days, grace_period_days, max_students, max_teachers, max_users, max_storage_mb,
    max_schools, default_revenue_share_pct, features, is_active, sort_order
)
SELECT
    pp.code,
    pp.name,
    'erp',
    pp.description,
    pp.monthly_fee,
    pp.annual_fee,
    14,
    7,
    pp.max_students,
    GREATEST(pp.max_schools * 25, 100),
    pp.max_students + GREATEST(pp.max_schools * 50, 200),
    GREATEST(pp.max_schools * 1024, 10240),
    pp.max_schools,
    pp.default_revenue_share_pct,
    pp.features,
    pp.is_active,
    CASE pp.code WHEN 'starter_partner' THEN 1 WHEN 'growth_partner' THEN 2 WHEN 'enterprise_partner' THEN 3 ELSE 10 END
FROM public.partner_plans pp
ON CONFLICT (code) DO UPDATE SET
    name = EXCLUDED.name,
    description = EXCLUDED.description,
    price_per_month = EXCLUDED.price_per_month,
    price_per_year = EXCLUDED.price_per_year,
    max_students = EXCLUDED.max_students,
    max_schools = EXCLUDED.max_schools,
    default_revenue_share_pct = EXCLUDED.default_revenue_share_pct,
    features = EXCLUDED.features,
    is_active = EXCLUDED.is_active,
    plan_type = 'erp',
    sort_order = EXCLUDED.sort_order;

-- Mark SHAMIIT Corporate HQ cleanly so it never poses as a subscriber partner
UPDATE public.schools
SET subscription_tier = 'corporate_hq',
    subscription_status = 'ACTIVE'
WHERE id = '00000000-0000-0000-0000-000000000001'::uuid;

-- Clean test E2E rows from school_subscriptions if orphan or ensure every active partner has a synced subscription
INSERT INTO public.school_subscriptions (
    id, school_id, plan_id, plan_code, billing_cycle, status,
    current_period_start, current_period_end, grace_period_days, auto_renew, unit_price, currency
)
SELECT
    ps.id,
    ps.partner_id,
    sp.id,
    ps.plan_code,
    COALESCE(mp.billing_cycle, 'monthly'),
    CASE LOWER(ps.status) WHEN 'past_due' THEN 'grace_period' ELSE LOWER(ps.status) END,
    ps.current_period_start,
    ps.current_period_end,
    7,
    ps.auto_renew,
    ps.monthly_fee,
    'INR'
FROM public.partner_subscriptions ps
JOIN public.master_partners mp ON mp.id = ps.partner_id AND mp.deleted_at IS NULL
LEFT JOIN public.subscription_plans sp ON sp.code = ps.plan_code
ON CONFLICT (school_id) DO UPDATE SET
    plan_id = COALESCE(EXCLUDED.plan_id, public.school_subscriptions.plan_id),
    plan_code = EXCLUDED.plan_code,
    status = EXCLUDED.status,
    unit_price = EXCLUDED.unit_price,
    current_period_end = EXCLUDED.current_period_end;

-- Remove HQ pseudo-subscription if accidentally created
DELETE FROM public.school_subscriptions WHERE school_id = '00000000-0000-0000-0000-000000000001'::uuid;

-- Backfill partner_invoices into subscription_invoices for unified billing views & analytics
INSERT INTO public.subscription_invoices (
    id, invoice_number, school_id, subscription_id, plan_id, billing_cycle,
    subtotal, tax_amount, discount_amount, total_amount, currency, status,
    due_date, paid_at, line_items, created_at
)
SELECT
    pi.id,
    pi.invoice_number,
    pi.partner_id,
    ss.id,
    sp.id,
    COALESCE(mp.billing_cycle, 'monthly'),
    pi.amount,
    pi.tax_amount,
    0,
    pi.total_amount,
    pi.currency,
    pi.status,
    pi.due_date::timestamptz,
    pi.paid_at,
    pi.line_items,
    pi.created_at
FROM public.partner_invoices pi
JOIN public.master_partners mp ON mp.id = pi.partner_id AND mp.deleted_at IS NULL
LEFT JOIN public.school_subscriptions ss ON ss.school_id = pi.partner_id
LEFT JOIN public.subscription_plans sp ON sp.code = mp.plan_code
ON CONFLICT (invoice_number) DO UPDATE SET
    status = EXCLUDED.status,
    paid_at = COALESCE(EXCLUDED.paid_at, public.subscription_invoices.paid_at),
    total_amount = EXCLUDED.total_amount;

-- Ensure partner storage quotas reflect active partner tier
INSERT INTO public.school_storage_usage (school_id, file_storage_mb, db_size_mb, quota_mb)
SELECT
    mp.id,
    ROUND(GREATEST(24.0, mp.schools_count_reported * 18.5 + mp.students_count_reported * 0.04)::numeric, 2),
    ROUND(GREATEST(12.0, mp.schools_count_reported * 6.2 + mp.students_count_reported * 0.015)::numeric, 2),
    COALESCE(sp.max_storage_mb, 25600)
FROM public.master_partners mp
LEFT JOIN public.subscription_plans sp ON sp.code = mp.plan_code
WHERE mp.deleted_at IS NULL
ON CONFLICT (school_id) DO UPDATE SET
    quota_mb = GREATEST(public.school_storage_usage.quota_mb, EXCLUDED.quota_mb);

-- 2. Bidirectional Sync Triggers: partner_domains <-> school_domains (portal_type='partner')
CREATE OR REPLACE FUNCTION public.fn_sync_partner_domain_to_school_domain()
RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    v_portal TEXT;
    v_token TEXT;
BEGIN
    IF pg_trigger_depth() > 1 THEN
        RETURN COALESCE(NEW, OLD);
    END IF;

    IF TG_OP = 'DELETE' THEN
        DELETE FROM public.school_domains WHERE id = OLD.id OR LOWER(TRIM(domain)) = LOWER(TRIM(OLD.domain));
        RETURN OLD;
    END IF;

    v_portal := CASE WHEN LOWER(COALESCE(NEW.portal_role, 'partners_console')) IN ('admin', 'academic') THEN LOWER(NEW.portal_role) ELSE 'partner' END;
    v_token := REPLACE(COALESCE(NEW.verification_token, ''), 'shamiit-master-verify=', '');
    IF v_token = '' THEN
        v_token := encode(gen_random_bytes(12), 'hex');
    END IF;

    INSERT INTO public.school_domains (
        id, school_id, domain, portal_type, is_primary, enforce_https, is_active,
        verification_token, dns_status, tls_status, last_checked_at, verified_at, created_at, updated_at
    ) VALUES (
        NEW.id,
        NEW.partner_id,
        LOWER(TRIM(NEW.domain)),
        v_portal,
        COALESCE(NEW.is_primary, TRUE),
        COALESCE(NEW.enforce_https, TRUE),
        COALESCE(NEW.is_active, TRUE),
        v_token,
        CASE WHEN NEW.dns_status = 'failed' THEN 'error' ELSE COALESCE(NEW.dns_status, 'pending') END,
        CASE WHEN NEW.tls_status = 'failed' THEN 'error' ELSE COALESCE(NEW.tls_status, 'pending') END,
        NEW.last_checked_at,
        NEW.verified_at,
        COALESCE(NEW.created_at, NOW()),
        NOW()
    )
    ON CONFLICT ((LOWER(BTRIM(domain)))) DO UPDATE SET
        portal_type = EXCLUDED.portal_type,
        is_primary = EXCLUDED.is_primary,
        enforce_https = EXCLUDED.enforce_https,
        is_active = EXCLUDED.is_active,
        verification_token = COALESCE(NULLIF(EXCLUDED.verification_token, ''), public.school_domains.verification_token),
        dns_status = EXCLUDED.dns_status,
        tls_status = EXCLUDED.tls_status,
        last_checked_at = COALESCE(EXCLUDED.last_checked_at, public.school_domains.last_checked_at),
        verified_at = COALESCE(EXCLUDED.verified_at, public.school_domains.verified_at),
        updated_at = NOW();

    IF COALESCE(NEW.is_primary, FALSE) THEN
        UPDATE public.master_partners SET primary_domain = LOWER(TRIM(NEW.domain)), updated_at = NOW()
        WHERE id = NEW.partner_id;
    END IF;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_sync_partner_domain_to_school_domain ON public.partner_domains;
CREATE TRIGGER trg_sync_partner_domain_to_school_domain
AFTER INSERT OR UPDATE OR DELETE ON public.partner_domains
FOR EACH ROW EXECUTE FUNCTION public.fn_sync_partner_domain_to_school_domain();

CREATE OR REPLACE FUNCTION public.fn_sync_school_domain_to_partner_domain()
RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    v_is_partner BOOLEAN;
    v_role TEXT;
BEGIN
    IF pg_trigger_depth() > 1 THEN
        RETURN COALESCE(NEW, OLD);
    END IF;

    IF TG_OP = 'DELETE' THEN
        DELETE FROM public.partner_domains WHERE id = OLD.id OR LOWER(TRIM(domain)) = LOWER(TRIM(OLD.domain));
        RETURN OLD;
    END IF;

    SELECT EXISTS (SELECT 1 FROM public.master_partners WHERE id = NEW.school_id AND deleted_at IS NULL) INTO v_is_partner;
    IF NOT v_is_partner THEN
        RETURN NEW;
    END IF;

    v_role := CASE WHEN LOWER(COALESCE(NEW.portal_type, 'partner')) IN ('partner', 'partners_console') THEN 'partners_console' ELSE LOWER(NEW.portal_type) END;

    INSERT INTO public.partner_domains (
        id, partner_id, domain, portal_role, is_primary, is_active, enforce_https,
        dns_status, tls_status, verification_token, last_checked_at, verified_at, created_at
    ) VALUES (
        NEW.id,
        NEW.school_id,
        LOWER(TRIM(NEW.domain)),
        v_role,
        COALESCE(NEW.is_primary, TRUE),
        COALESCE(NEW.is_active, TRUE),
        COALESCE(NEW.enforce_https, TRUE),
        CASE WHEN NEW.dns_status = 'error' THEN 'error' ELSE COALESCE(NEW.dns_status, 'pending') END,
        CASE WHEN NEW.tls_status = 'error' THEN 'error' ELSE COALESCE(NEW.tls_status, 'pending') END,
        COALESCE(NULLIF(NEW.verification_token, ''), encode(gen_random_bytes(12), 'hex')),
        NEW.last_checked_at,
        NEW.verified_at,
        COALESCE(NEW.created_at, NOW())
    )
    ON CONFLICT (domain) DO UPDATE SET
        partner_id = EXCLUDED.partner_id,
        portal_role = EXCLUDED.portal_role,
        is_primary = EXCLUDED.is_primary,
        is_active = EXCLUDED.is_active,
        enforce_https = EXCLUDED.enforce_https,
        dns_status = EXCLUDED.dns_status,
        tls_status = EXCLUDED.tls_status,
        verification_token = COALESCE(NULLIF(EXCLUDED.verification_token, ''), public.partner_domains.verification_token),
        last_checked_at = COALESCE(EXCLUDED.last_checked_at, public.partner_domains.last_checked_at),
        verified_at = COALESCE(EXCLUDED.verified_at, public.partner_domains.verified_at);

    IF COALESCE(NEW.is_primary, FALSE) THEN
        UPDATE public.master_partners SET primary_domain = LOWER(TRIM(NEW.domain)), updated_at = NOW()
        WHERE id = NEW.school_id;
    END IF;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_sync_school_domain_to_partner_domain ON public.school_domains;
CREATE TRIGGER trg_sync_school_domain_to_partner_domain
AFTER INSERT OR UPDATE OR DELETE ON public.school_domains
FOR EACH ROW EXECUTE FUNCTION public.fn_sync_school_domain_to_partner_domain();

-- Backfill all partner_domains -> school_domains with portal_type = 'partner'
INSERT INTO public.school_domains (
    id, school_id, domain, portal_type, is_primary, enforce_https, is_active,
    verification_token, dns_status, tls_status, last_checked_at, verified_at, created_at, updated_at
)
SELECT
    pd.id,
    pd.partner_id,
    LOWER(TRIM(pd.domain)),
    'partner',
    pd.is_primary,
    pd.enforce_https,
    pd.is_active,
    CASE WHEN NULLIF(REPLACE(pd.verification_token, 'shamiit-master-verify=', ''), '') IS NOT NULL
         THEN REPLACE(pd.verification_token, 'shamiit-master-verify=', '')
         ELSE encode(gen_random_bytes(12), 'hex')
    END,
    CASE WHEN pd.dns_status = 'failed' THEN 'error' ELSE pd.dns_status END,
    CASE WHEN pd.tls_status = 'failed' THEN 'error' ELSE pd.tls_status END,
    pd.last_checked_at,
    pd.verified_at,
    pd.created_at,
    NOW()
FROM public.partner_domains pd
JOIN public.master_partners mp ON mp.id = pd.partner_id AND mp.deleted_at IS NULL
ON CONFLICT ((LOWER(BTRIM(domain)))) DO UPDATE SET
    portal_type = 'partner',
    school_id = EXCLUDED.school_id,
    is_primary = EXCLUDED.is_primary,
    is_active = EXCLUDED.is_active,
    dns_status = EXCLUDED.dns_status,
    tls_status = EXCLUDED.tls_status,
    verified_at = COALESCE(EXCLUDED.verified_at, public.school_domains.verified_at);

-- 3. Authoritative Multi-Tenant Custom Domain Resolver (Partners + Schools)
CREATE OR REPLACE FUNCTION public.fn_public_resolve_domain_tenant(p_host text)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
AS $function$
DECLARE
    v_host TEXT;
    v_rec RECORD;
    v_cfg JSONB;
BEGIN
    v_host := LOWER(TRIM(COALESCE(p_host, '')));
    v_host := REGEXP_REPLACE(v_host, '^https?://', '', 'i');
    v_host := SPLIT_PART(v_host, '/', 1);
    v_host := REGEXP_REPLACE(v_host, ':\d+$', '');
    v_host := REGEXP_REPLACE(v_host, '\.+$', '');

    IF v_host = '' THEN
        RETURN jsonb_build_object('matched', FALSE);
    END IF;

    -- First resolve B2B Partner custom domain from partner_domains / school_domains
    SELECT
        d.id AS domain_id,
        d.domain,
        COALESCE(NULLIF(d.portal_type, ''), 'partner') AS portal_type,
        d.enforce_https,
        d.is_active,
        d.dns_status,
        d.tls_status,
        s.id AS school_id,
        COALESCE(mp.id, s.id) AS partner_id,
        COALESCE(mp.company_name, s.name) AS company_name,
        COALESCE(mp.company_name, s.name) AS school_name,
        COALESCE(mp.partner_code, s.school_code) AS partner_code,
        COALESCE(mp.partner_code, s.school_code) AS school_code,
        s.logo_url,
        s.address,
        COALESCE(mp.owner_phone, s.phone) AS phone,
        COALESCE(mp.owner_email, s.school_email) AS school_email,
        COALESCE(mp.status, s.subscription_status) AS subscription_status,
        COALESCE(mp.branding_json, s.branding, '{}'::jsonb) AS branding,
        mp.max_schools_quota,
        mp.max_students_quota,
        mp.revenue_share_pct,
        mp.region,
        (mp.id IS NOT NULL) AS is_partner
    INTO v_rec
    FROM public.school_domains d
    JOIN public.schools s ON s.id = d.school_id
    LEFT JOIN public.master_partners mp ON mp.id = d.school_id AND mp.deleted_at IS NULL
    WHERE LOWER(TRIM(d.domain)) = v_host
      AND s.deleted_at IS NULL
      AND s.id <> '00000000-0000-0000-0000-000000000001'::uuid
    LIMIT 1;

    IF NOT FOUND THEN
        SELECT
            pd.id AS domain_id,
            pd.domain,
            'partner'::text AS portal_type,
            pd.enforce_https,
            pd.is_active,
            pd.dns_status,
            pd.tls_status,
            mp.id AS school_id,
            mp.id AS partner_id,
            mp.company_name,
            mp.company_name AS school_name,
            mp.partner_code,
            mp.partner_code AS school_code,
            NULL::text AS logo_url,
            NULL::text AS address,
            mp.owner_phone AS phone,
            mp.owner_email AS school_email,
            mp.status AS subscription_status,
            COALESCE(mp.branding_json, '{}'::jsonb) AS branding,
            mp.max_schools_quota,
            mp.max_students_quota,
            mp.revenue_share_pct,
            mp.region,
            TRUE AS is_partner
        INTO v_rec
        FROM public.partner_domains pd
        JOIN public.master_partners mp ON mp.id = pd.partner_id AND mp.deleted_at IS NULL
        WHERE LOWER(TRIM(pd.domain)) = v_host
        LIMIT 1;
    END IF;

    IF NOT FOUND THEN
        RETURN jsonb_build_object('matched', FALSE);
    END IF;

    SELECT row_to_json(sc)::jsonb
    INTO v_cfg
    FROM public.system_configurations sc
    WHERE sc.school_id = v_rec.school_id
    LIMIT 1;

    RETURN jsonb_build_object(
        'matched', TRUE,
        'is_partner_domain', v_rec.is_partner,
        'domain_id', v_rec.domain_id,
        'domain', v_rec.domain,
        'portal_type', CASE WHEN v_rec.is_partner OR v_rec.portal_type IN ('partner', 'partners_console') THEN 'partner' ELSE v_rec.portal_type END,
        'enforce_https', v_rec.enforce_https,
        'is_active', v_rec.is_active,
        'dns_status', v_rec.dns_status,
        'tls_status', v_rec.tls_status,
        'partner_id', v_rec.partner_id,
        'partner_code', v_rec.partner_code,
        'company_name', v_rec.company_name,
        'max_schools_quota', v_rec.max_schools_quota,
        'max_students_quota', v_rec.max_students_quota,
        'revenue_share_pct', v_rec.revenue_share_pct,
        'region', v_rec.region,
        'school_id', v_rec.school_id,
        'school_name', v_rec.school_name,
        'school_code', v_rec.school_code,
        'logo_url', v_rec.logo_url,
        'address', v_rec.address,
        'phone', v_rec.phone,
        'school_email', v_rec.school_email,
        'subscription_status', v_rec.subscription_status,
        'branding', COALESCE(v_rec.branding, '{}'::jsonb),
        'system_config', COALESCE(v_cfg, '{}'::jsonb)
    );
END;
$function$;

-- 4. Custom Domains Management SPs (Partner Custom Domains on shamiit.com)
CREATE OR REPLACE FUNCTION public.fn_platform_domains_list(
    p_school_id uuid DEFAULT NULL::uuid,
    p_search text DEFAULT NULL::text,
    p_status text DEFAULT NULL::text
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
AS $function$
DECLARE
    v_domains JSONB;
    v_partners JSONB;
    v_stats JSONB;
    v_search TEXT := NULLIF(LOWER(TRIM(COALESCE(p_search, ''))), '');
    v_status TEXT := NULLIF(LOWER(TRIM(COALESCE(p_status, ''))), '');
BEGIN
    SELECT COALESCE(jsonb_agg(row_to_json(t)::jsonb ORDER BY t.is_primary DESC, t.created_at DESC), '[]'::jsonb)
    INTO v_domains
    FROM (
        SELECT
            d.id,
            d.school_id,
            d.school_id AS partner_id,
            COALESCE(mp.company_name, s.name) AS company_name,
            COALESCE(mp.company_name, s.name) AS school_name,
            COALESCE(mp.partner_code, s.school_code) AS partner_code,
            COALESCE(mp.partner_code, s.school_code) AS school_code,
            s.logo_url AS school_logo_url,
            COALESCE(mp.status, s.subscription_status) AS subscription_status,
            COALESCE(mp.plan_code, s.subscription_tier) AS plan_code,
            COALESCE(mp.max_schools_quota, 25) AS max_schools_quota,
            COALESCE(mp.schools_count_reported, 0) AS schools_count_reported,
            d.domain,
            CASE WHEN d.portal_type = 'partners_console' THEN 'partner' ELSE d.portal_type END AS portal_type,
            d.is_primary,
            d.enforce_https,
            d.is_active,
            d.verification_token,
            d.dns_status,
            d.tls_status,
            d.last_checked_at,
            d.last_resolved_ips,
            d.last_resolved_cname,
            d.last_error,
            d.verified_at,
            d.created_at,
            d.updated_at
        FROM public.school_domains d
        JOIN public.schools s ON s.id = d.school_id
        LEFT JOIN public.master_partners mp ON mp.id = d.school_id AND mp.deleted_at IS NULL
        WHERE s.deleted_at IS NULL
          AND s.id <> '00000000-0000-0000-0000-000000000001'::uuid
          AND (p_school_id IS NULL OR d.school_id = p_school_id)
          AND (
              v_search IS NULL
              OR LOWER(d.domain) LIKE '%' || v_search || '%'
              OR LOWER(COALESCE(mp.company_name, s.name)) LIKE '%' || v_search || '%'
              OR LOWER(COALESCE(mp.partner_code, s.school_code, '')) LIKE '%' || v_search || '%'
          )
          AND (
              v_status IS NULL
              OR v_status = 'all'
              OR LOWER(d.dns_status) = v_status
          )
    ) t;

    SELECT jsonb_build_object(
        'total', COUNT(*),
        'verified', COUNT(*) FILTER (WHERE d.dns_status = 'verified'),
        'pending', COUNT(*) FILTER (WHERE d.dns_status = 'pending'),
        'error', COUNT(*) FILTER (WHERE d.dns_status IN ('error', 'failed')),
        'https_active', COUNT(*) FILTER (WHERE d.tls_status = 'active'),
        'schools_with_domains', COUNT(DISTINCT d.school_id),
        'partners_with_domains', COUNT(DISTINCT d.school_id)
    )
    INTO v_stats
    FROM public.school_domains d
    JOIN public.schools s ON s.id = d.school_id
    WHERE s.deleted_at IS NULL
      AND s.id <> '00000000-0000-0000-0000-000000000001'::uuid;

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', COALESCE(mp.id, s.id),
        'name', COALESCE(mp.company_name, s.name),
        'company_name', COALESCE(mp.company_name, s.name),
        'school_code', COALESCE(mp.partner_code, s.school_code),
        'partner_code', COALESCE(mp.partner_code, s.school_code),
        'subscription_status', COALESCE(mp.status, s.subscription_status),
        'plan_code', COALESCE(mp.plan_code, s.subscription_tier),
        'custom_domain', COALESCE(NULLIF(mp.primary_domain, ''), s.custom_domain),
        'logo_url', s.logo_url
    ) ORDER BY COALESCE(mp.company_name, s.name) ASC), '[]'::jsonb)
    INTO v_partners
    FROM public.schools s
    LEFT JOIN public.master_partners mp ON mp.id = s.id AND mp.deleted_at IS NULL
    WHERE s.deleted_at IS NULL
      AND s.id <> '00000000-0000-0000-0000-000000000001'::uuid;

    RETURN jsonb_build_object(
        'domains', v_domains,
        'schools', v_partners,
        'partners', v_partners,
        'stats', v_stats
    );
END;
$function$;

CREATE OR REPLACE FUNCTION public.fn_platform_domain_upsert(
    p_school_id uuid,
    p_domain text,
    p_portal_type text DEFAULT 'partner'::text,
    p_is_primary boolean DEFAULT true,
    p_enforce_https boolean DEFAULT true,
    p_is_active boolean DEFAULT true,
    p_actor_id uuid DEFAULT NULL::uuid,
    p_domain_id uuid DEFAULT NULL::uuid
)
RETURNS jsonb
LANGUAGE plpgsql
AS $function$
DECLARE
    v_domain TEXT;
    v_portal TEXT;
    v_existing_id UUID;
    v_existing_school UUID;
    v_row JSONB;
    v_school RECORD;
BEGIN
    IF p_school_id = '00000000-0000-0000-0000-000000000001'::uuid THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Cannot bind a partner custom domain to Corporate HQ');
    END IF;

    SELECT id, name, school_code, subscription_status
    INTO v_school
    FROM public.schools
    WHERE id = p_school_id AND deleted_at IS NULL;

    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Partner tenant not found');
    END IF;

    v_domain := LOWER(TRIM(COALESCE(p_domain, '')));
    v_domain := REGEXP_REPLACE(v_domain, '^https?://', '', 'i');
    v_domain := SPLIT_PART(v_domain, '/', 1);
    v_domain := SPLIT_PART(v_domain, '?', 1);
    v_domain := REGEXP_REPLACE(v_domain, ':\d+$', '');
    v_domain := REGEXP_REPLACE(v_domain, '\.+$', '');

    IF v_domain = '' OR v_domain !~ '^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?(\.[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?)+$' THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Enter a valid domain (e.g. partners.acme.com)');
    END IF;

    v_portal := LOWER(TRIM(COALESCE(p_portal_type, 'partner')));
    IF v_portal IN ('partners_console', '') THEN
        v_portal := 'partner';
    END IF;
    IF v_portal NOT IN ('partner', 'admin', 'academic') THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'portal_type must be partner, admin, or academic');
    END IF;

    SELECT d.id, d.school_id
    INTO v_existing_id, v_existing_school
    FROM public.school_domains d
    WHERE LOWER(TRIM(d.domain)) = v_domain
    LIMIT 1;

    IF v_existing_id IS NOT NULL AND v_existing_school <> p_school_id THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 409, 'error', format('Domain "%s" is already bound to another Partner', v_domain));
    END IF;

    IF p_domain_id IS NOT NULL AND v_existing_id IS NOT NULL AND v_existing_id <> p_domain_id THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 409, 'error', format('Domain "%s" already exists', v_domain));
    END IF;

    IF COALESCE(p_is_primary, TRUE) THEN
        UPDATE public.school_domains
        SET is_primary = FALSE,
            updated_by = p_actor_id,
            updated_at = NOW()
        WHERE school_id = p_school_id
          AND portal_type = v_portal
          AND is_primary = TRUE
          AND (p_domain_id IS NULL OR id <> p_domain_id)
          AND LOWER(TRIM(domain)) <> v_domain;
    END IF;

    IF p_domain_id IS NOT NULL THEN
        UPDATE public.school_domains
        SET school_id = p_school_id,
            domain = v_domain,
            portal_type = v_portal,
            is_primary = COALESCE(p_is_primary, is_primary),
            enforce_https = COALESCE(p_enforce_https, enforce_https),
            is_active = COALESCE(p_is_active, is_active),
            dns_status = CASE WHEN domain <> v_domain THEN 'pending' ELSE dns_status END,
            tls_status = CASE WHEN domain <> v_domain THEN 'pending' ELSE tls_status END,
            updated_by = p_actor_id,
            updated_at = NOW()
        WHERE id = p_domain_id
        RETURNING to_jsonb(school_domains.*) INTO v_row;

        IF v_row IS NULL THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Domain record not found');
        END IF;
    ELSIF v_existing_id IS NOT NULL THEN
        UPDATE public.school_domains
        SET portal_type = v_portal,
            is_primary = COALESCE(p_is_primary, is_primary),
            enforce_https = COALESCE(p_enforce_https, enforce_https),
            is_active = COALESCE(p_is_active, is_active),
            updated_by = p_actor_id,
            updated_at = NOW()
        WHERE id = v_existing_id
        RETURNING to_jsonb(school_domains.*) INTO v_row;
    ELSE
        INSERT INTO public.school_domains (
            school_id, domain, portal_type, is_primary, enforce_https, is_active, created_by, updated_by
        )
        VALUES (
            p_school_id, v_domain, v_portal, COALESCE(p_is_primary, TRUE), COALESCE(p_enforce_https, TRUE), COALESCE(p_is_active, TRUE), p_actor_id, p_actor_id
        )
        RETURNING to_jsonb(school_domains.*) INTO v_row;
    END IF;

    IF COALESCE(p_is_primary, TRUE) THEN
        UPDATE public.schools SET custom_domain = v_domain, updated_at = NOW() WHERE id = p_school_id;
        UPDATE public.master_partners SET primary_domain = v_domain, updated_at = NOW() WHERE id = p_school_id;
    END IF;

    RETURN jsonb_build_object('success', TRUE, 'data', v_row);
END;
$function$;

-- 5. Partner Directory SP (Excludes HQ; surfaces real Partner quotas & managed schools)
CREATE OR REPLACE FUNCTION public.fn_platform_list_schools(
    p_search text DEFAULT NULL::text,
    p_status text DEFAULT NULL::text,
    p_subscription_status text DEFAULT NULL::text,
    p_plan_code text DEFAULT NULL::text,
    p_reg_from timestamp with time zone DEFAULT NULL::timestamp with time zone,
    p_reg_to timestamp with time zone DEFAULT NULL::timestamp with time zone,
    p_sort_by text DEFAULT 'created_at'::text,
    p_sort_dir text DEFAULT 'desc'::text,
    p_page integer DEFAULT 1,
    p_page_size integer DEFAULT 20,
    p_actor_id uuid DEFAULT NULL::uuid
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
AS $function$
DECLARE
    v_all_schools BOOLEAN := TRUE;
    v_offset INT := GREATEST(COALESCE(p_page, 1) - 1, 0) * GREATEST(COALESCE(p_page_size, 20), 1);
    v_limit INT := LEAST(GREATEST(COALESCE(p_page_size, 20), 1), 200);
    v_total BIGINT := 0;
    v_items JSONB := '[]'::jsonb;
BEGIN
    IF p_actor_id IS NOT NULL THEN
        SELECT COALESCE(all_schools_scope, TRUE) INTO v_all_schools
        FROM public.platform_users WHERE id = p_actor_id LIMIT 1;
    END IF;

    WITH scoped AS (
        SELECT
            s.id,
            COALESCE(mp.company_name, s.name) AS name,
            COALESCE(mp.company_name, s.name) AS company_name,
            COALESCE(mp.legal_name, '') AS legal_name,
            COALESCE(mp.partner_code, s.school_code) AS partner_code,
            COALESCE(mp.partner_code, s.school_code) AS school_code,
            COALESCE(mp.owner_email, s.school_email) AS school_email,
            COALESCE(mp.owner_phone, s.phone) AS phone,
            s.address,
            COALESCE(mp.region, s.board, 'IN-NORTH') AS region,
            COALESCE(mp.region, s.board, 'IN-NORTH') AS board,
            COALESCE(mp.country, 'India') AS country,
            COALESCE(mp.gst_number, '') AS gst_number,
            COALESCE(mp.website, '') AS website,
            s.logo_url,
            COALESCE(NULLIF(mp.primary_domain, ''), s.custom_domain) AS primary_domain,
            COALESCE(NULLIF(mp.primary_domain, ''), s.custom_domain) AS custom_domain,
            COALESCE(mp.owner_name, s.owner_name) AS owner_name,
            COALESCE(mp.owner_email, s.owner_email) AS owner_email,
            COALESCE(mp.status, ss.status, s.subscription_status, 'active') AS status,
            COALESCE(mp.plan_code, ss.plan_code, s.subscription_tier, 'growth_partner') AS plan_code,
            COALESCE(sp.name, INITCAP(REPLACE(COALESCE(mp.plan_code, ss.plan_code, s.subscription_tier, 'Growth Partner'), '_', ' '))) AS plan_name,
            COALESCE(mp.billing_cycle, ss.billing_cycle, 'monthly') AS billing_cycle,
            ss.current_period_start,
            ss.current_period_end,
            ss.grace_period_ends_at,
            COALESCE(mp.max_schools_quota, sp.max_schools, 25) AS max_schools_quota,
            COALESCE(mp.max_students_quota, s.max_students, 15000) AS max_students,
            COALESCE(mp.max_students_quota, s.max_students, 15000) AS max_students_quota,
            COALESCE(mp.schools_count_reported, 0) AS schools_managed,
            COALESCE(mp.schools_count_reported, 0) AS schools_count_reported,
            COALESCE(mp.students_count_reported, 0) AS students_count_reported,
            GREATEST(
                COALESCE(mp.students_count_reported, 0),
                (SELECT COUNT(*) FROM public.profiles p WHERE p.school_id = s.id AND LOWER(p.role) = 'student' AND NOT EXISTS (SELECT 1 FROM public.platform_users pu WHERE pu.id = p.id))
            ) AS students_count,
            GREATEST(
                COALESCE(mp.schools_count_reported, 0),
                (SELECT COUNT(*) FROM public.profiles p WHERE p.school_id = s.id AND LOWER(p.role) = 'teacher' AND NOT EXISTS (SELECT 1 FROM public.platform_users pu WHERE pu.id = p.id))
            ) AS teachers_count,
            GREATEST(
                COALESCE(mp.active_users_reported, 0),
                (SELECT COUNT(*) FROM public.profiles p WHERE p.school_id = s.id AND NOT EXISTS (SELECT 1 FROM public.platform_users pu WHERE pu.id = p.id))
            ) AS total_users_count,
            COALESCE(mp.monthly_base_fee, ss.unit_price, sp.price_per_month, 0) AS monthly_base_fee,
            COALESCE(mp.revenue_share_pct, sp.default_revenue_share_pct, 15.0) AS revenue_share_pct,
            COALESCE(mp.health_score, 100) AS health_score,
            mp.last_heartbeat_at,
            COALESCE(mp.api_key_prefix, '') AS api_key_prefix,
            s.suspended_reason,
            s.suspended_at,
            COALESCE(mp.created_at, s.created_at) AS created_at,
            (SELECT COUNT(*) FROM public.school_domains sd WHERE sd.school_id = s.id AND sd.dns_status = 'verified') AS verified_domains_count,
            (SELECT COUNT(*) FROM public.school_domains sd WHERE sd.school_id = s.id) AS total_domains_count,
            COALESCE(su.file_storage_mb + su.db_size_mb, 0) AS storage_used_mb
        FROM public.schools s
        LEFT JOIN public.master_partners mp ON mp.id = s.id AND mp.deleted_at IS NULL
        LEFT JOIN public.school_subscriptions ss ON ss.school_id = s.id
        LEFT JOIN public.subscription_plans sp ON sp.id = ss.plan_id OR sp.code = COALESCE(mp.plan_code, ss.plan_code)
        LEFT JOIN public.school_storage_usage su ON su.school_id = s.id
        WHERE s.deleted_at IS NULL
          AND s.id <> '00000000-0000-0000-0000-000000000001'::uuid
          AND (
              v_all_schools = TRUE
              OR p_actor_id IS NULL
              OR EXISTS (
                  SELECT 1 FROM public.platform_user_school_scopes uss
                  WHERE uss.platform_user_id = p_actor_id AND uss.school_id = s.id
              )
          )
          AND (
              NULLIF(TRIM(p_search), '') IS NULL
              OR COALESCE(mp.company_name, s.name) ILIKE '%' || TRIM(p_search) || '%'
              OR COALESCE(mp.partner_code, s.school_code, '') ILIKE '%' || TRIM(p_search) || '%'
              OR COALESCE(mp.owner_email, s.owner_email, '') ILIKE '%' || TRIM(p_search) || '%'
              OR COALESCE(mp.primary_domain, s.custom_domain, '') ILIKE '%' || TRIM(p_search) || '%'
          )
          AND (NULLIF(TRIM(p_status), '') IS NULL OR LOWER(p_status) = 'all' OR LOWER(COALESCE(mp.status, ss.status, s.subscription_status, 'active')) = LOWER(p_status))
          AND (NULLIF(TRIM(p_subscription_status), '') IS NULL OR LOWER(p_subscription_status) = 'all' OR LOWER(COALESCE(mp.status, ss.status, s.subscription_status, 'active')) = LOWER(p_subscription_status))
          AND (NULLIF(TRIM(p_plan_code), '') IS NULL OR LOWER(p_plan_code) = 'all' OR LOWER(COALESCE(mp.plan_code, ss.plan_code, s.subscription_tier, '')) = LOWER(p_plan_code))
          AND (p_reg_from IS NULL OR s.created_at >= p_reg_from)
          AND (p_reg_to IS NULL OR s.created_at <= p_reg_to)
    )
    SELECT
        (SELECT COUNT(*) FROM scoped),
        COALESCE((
            SELECT jsonb_agg(row_to_json(paged))
            FROM (
                SELECT *
                FROM scoped
                ORDER BY
                    CASE WHEN LOWER(p_sort_by) = 'name' AND LOWER(p_sort_dir) = 'asc' THEN name END ASC,
                    CASE WHEN LOWER(p_sort_by) = 'name' AND LOWER(p_sort_dir) <> 'asc' THEN name END DESC,
                    CASE WHEN LOWER(p_sort_by) IN ('students_count', 'schools_managed') AND LOWER(p_sort_dir) = 'asc' THEN schools_managed END ASC,
                    CASE WHEN LOWER(p_sort_by) IN ('students_count', 'schools_managed') AND LOWER(p_sort_dir) <> 'asc' THEN schools_managed END DESC,
                    CASE WHEN LOWER(p_sort_by) = 'monthly_base_fee' AND LOWER(p_sort_dir) = 'asc' THEN monthly_base_fee END ASC,
                    CASE WHEN LOWER(p_sort_by) = 'monthly_base_fee' AND LOWER(p_sort_dir) <> 'asc' THEN monthly_base_fee END DESC,
                    CASE WHEN LOWER(p_sort_by) = 'status' AND LOWER(p_sort_dir) = 'asc' THEN status END ASC,
                    CASE WHEN LOWER(p_sort_by) = 'status' AND LOWER(p_sort_dir) <> 'asc' THEN status END DESC,
                    CASE WHEN LOWER(p_sort_dir) = 'asc' THEN created_at END ASC,
                    created_at DESC
                LIMIT v_limit OFFSET v_offset
            ) paged
        ), '[]'::jsonb)
    INTO v_total, v_items;

    RETURN jsonb_build_object(
        'items', v_items,
        'total', v_total,
        'page', GREATEST(COALESCE(p_page, 1), 1),
        'page_size', v_limit
    );
END;
$function$;

-- 6. Company HQ + Partner Ecosystem Executive Dashboard Summary
CREATE OR REPLACE FUNCTION public.fn_platform_get_dashboard_summary(
    p_days integer DEFAULT 30,
    p_start_date timestamp with time zone DEFAULT NULL::timestamp with time zone,
    p_end_date timestamp with time zone DEFAULT NULL::timestamp with time zone,
    p_sort_by text DEFAULT 'students'::text,
    p_sort_order text DEFAULT 'DESC'::text
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
AS $function$
DECLARE
    v_start TIMESTAMPTZ := COALESCE(p_start_date, NOW() - make_interval(days => GREATEST(COALESCE(p_days, 30), 1)));
    v_end TIMESTAMPTZ := COALESCE(p_end_date, NOW());
    v_sb TEXT := COALESCE(NULLIF(LOWER(TRIM(COALESCE(p_sort_by, ''))), ''), 'schools_managed');
    v_sd TEXT := CASE WHEN UPPER(TRIM(COALESCE(p_sort_order, 'DESC'))) = 'ASC' THEN 'ASC' ELSE 'DESC' END;
    v_total_partners INT := 0;
    v_active_partners INT := 0;
    v_trial_partners INT := 0;
    v_suspended_partners INT := 0;
    v_inactive_partners INT := 0;
    v_grace_partners INT := 0;
    v_total_schools_managed INT := 0;
    v_total_schools_quota INT := 0;
    v_total_students_managed INT := 0;
    v_total_active_seats INT := 0;
    v_verified_domains INT := 0;
    v_avg_health NUMERIC := 100.0;
    v_active_subs INT := 0;
    v_expiring_subs INT := 0;
    v_mrr NUMERIC := 0;
    v_arr NUMERIC := 0;
    v_collected_rev NUMERIC := 0;
    v_pending_payments NUMERIC := 0;
    v_failed_payments NUMERIC := 0;
    v_pending_payments_count INT := 0;
    v_failed_payments_count INT := 0;
    v_storage_used_mb NUMERIC := 0;
    v_storage_quota_mb NUMERIC := 0;
    v_api_calls_period BIGINT := 0;
    v_api_errors_period BIGINT := 0;
    v_active_support_sessions INT := 0;
    v_open_tickets INT := 0;
    v_company_ops JSONB := '{}'::jsonb;
    v_recent_registrations JSONB := '[]'::jsonb;
    v_recent_activity JSONB := '[]'::jsonb;
    v_growth_chart JSONB := '[]'::jsonb;
    v_revenue_chart JSONB := '[]'::jsonb;
    v_sub_breakdown JSONB := '[]'::jsonb;
    v_school_comparison JSONB := '[]'::jsonb;
    v_system_health JSONB := '[]'::jsonb;
BEGIN
    SELECT
        COUNT(*) FILTER (WHERE deleted_at IS NULL),
        COUNT(*) FILTER (WHERE deleted_at IS NULL AND LOWER(status) = 'active'),
        COUNT(*) FILTER (WHERE deleted_at IS NULL AND LOWER(status) IN ('trial', 'pending_activation')),
        COUNT(*) FILTER (WHERE deleted_at IS NULL AND LOWER(status) = 'suspended'),
        COUNT(*) FILTER (WHERE deleted_at IS NULL AND LOWER(status) IN ('terminated', 'inactive')),
        COUNT(*) FILTER (WHERE deleted_at IS NULL AND LOWER(status) = 'grace_period'),
        COALESCE(SUM(schools_count_reported) FILTER (WHERE deleted_at IS NULL), 0),
        COALESCE(SUM(max_schools_quota) FILTER (WHERE deleted_at IS NULL), 0),
        COALESCE(SUM(students_count_reported) FILTER (WHERE deleted_at IS NULL), 0),
        COALESCE(SUM(active_users_reported) FILTER (WHERE deleted_at IS NULL), 0),
        COALESCE(ROUND(AVG(health_score) FILTER (WHERE deleted_at IS NULL), 1), 100.0),
        COALESCE(SUM(monthly_base_fee) FILTER (WHERE deleted_at IS NULL AND LOWER(status) IN ('active')), 0)
    INTO
        v_total_partners, v_active_partners, v_trial_partners, v_suspended_partners,
        v_inactive_partners, v_grace_partners, v_total_schools_managed, v_total_schools_quota,
        v_total_students_managed, v_total_active_seats, v_avg_health, v_mrr
    FROM public.master_partners;

    v_arr := ROUND(v_mrr * 12.0, 2);

    SELECT COUNT(*) INTO v_verified_domains
    FROM public.school_domains sd
    JOIN public.schools s ON s.id = sd.school_id AND s.deleted_at IS NULL
    WHERE sd.dns_status = 'verified' AND s.id <> '00000000-0000-0000-0000-000000000001'::uuid;

    SELECT
        COUNT(*) FILTER (WHERE ss.status = 'active'),
        COUNT(*) FILTER (WHERE ss.status IN ('active', 'trial', 'grace_period') AND ss.current_period_end BETWEEN NOW() AND NOW() + INTERVAL '30 days')
    INTO v_active_subs, v_expiring_subs
    FROM public.school_subscriptions ss
    JOIN public.schools s ON s.id = ss.school_id AND s.deleted_at IS NULL
    WHERE s.id <> '00000000-0000-0000-0000-000000000001'::uuid;

    SELECT
        COALESCE(SUM(total_amount) FILTER (WHERE status = 'paid'), 0),
        COALESCE(SUM(total_amount) FILTER (WHERE status IN ('issued', 'overdue')), 0),
        COUNT(*) FILTER (WHERE status IN ('issued', 'overdue'))
    INTO v_collected_rev, v_pending_payments, v_pending_payments_count
    FROM public.subscription_invoices;

    SELECT
        COALESCE(SUM(amount) FILTER (WHERE status = 'failed'), 0),
        COUNT(*) FILTER (WHERE status = 'failed')
    INTO v_failed_payments, v_failed_payments_count
    FROM public.subscription_payments;

    SELECT
        COALESCE(SUM(file_storage_mb + db_size_mb), 0),
        GREATEST(COALESCE(SUM(quota_mb), 0), 1)
    INTO v_storage_used_mb, v_storage_quota_mb
    FROM public.school_storage_usage
    WHERE school_id <> '00000000-0000-0000-0000-000000000001'::uuid;

    SELECT COUNT(*), COUNT(*) FILTER (WHERE status_code >= 500)
    INTO v_api_calls_period, v_api_errors_period
    FROM public.api_request_logs
    WHERE created_at BETWEEN v_start AND v_end;

    SELECT COUNT(*) INTO v_active_support_sessions
    FROM public.support_sessions
    WHERE status = 'active' AND (expires_at IS NULL OR expires_at > NOW());

    SELECT COUNT(*) INTO v_open_tickets
    FROM public.it_support_tickets
    WHERE status NOT IN ('Resolved', 'Closed');

    -- Real Company HQ Operations Summary
    SELECT jsonb_build_object(
        'company_name', 'Shami Innovation and Technologies LLP',
        'team_users_count', (SELECT COUNT(*) FROM public.platform_users WHERE status = 'active'),
        'hr_employees_count', (SELECT COUNT(*) FROM public.hr_employees),
        'open_jobs_count', (SELECT COUNT(*) FROM public.hr_recruitment_jobs WHERE LOWER(COALESCE(status, 'open')) IN ('open', 'active', 'published')),
        'work_items_open', (SELECT COUNT(*) FROM public.work_items WHERE LOWER(COALESCE(status, 'todo')) NOT IN ('done', 'closed', 'completed')),
        'work_items_done', (SELECT COUNT(*) FROM public.work_items WHERE LOWER(COALESCE(status, 'todo')) IN ('done', 'closed', 'completed')),
        'active_sprints_count', (SELECT COUNT(*) FROM public.work_sprints WHERE LOWER(COALESCE(status, 'active')) IN ('active', 'planned')),
        'website_inquiries_open', (SELECT COUNT(*) FROM public.contact_queries WHERE LOWER(COALESCE(status, 'open')) NOT IN ('resolved', 'closed', 'spam')),
        'website_inquiries_total', (SELECT COUNT(*) FROM public.contact_queries),
        'live_chats_active', (SELECT COUNT(*) FROM public.live_chat_conversations WHERE LOWER(COALESCE(status, 'open')) IN ('open', 'active', 'waiting')),
        'vault_secrets_count', (SELECT COUNT(*) FROM public.platform_vault_secrets),
        'active_modules_count', (SELECT COUNT(*) FROM public.modules WHERE COALESCE(is_enabled, TRUE) = TRUE),
        'active_api_routes_count', (SELECT COUNT(*) FROM public.api_gateway_configs WHERE COALESCE(is_active, TRUE) = TRUE),
        'audit_events_24h', (SELECT COUNT(*) FROM public.platform_audit_logs WHERE created_at >= NOW() - INTERVAL '24 hours')
    ) INTO v_company_ops;

    SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb) INTO v_recent_registrations
    FROM (
        SELECT
            mp.id,
            mp.company_name AS name,
            mp.company_name,
            mp.partner_code AS school_code,
            mp.partner_code,
            mp.status AS subscription_status,
            mp.plan_code AS subscription_tier,
            mp.owner_email,
            mp.primary_domain,
            mp.schools_count_reported,
            mp.max_schools_quota,
            mp.students_count_reported AS students_count,
            mp.monthly_base_fee,
            mp.revenue_share_pct,
            mp.health_score,
            mp.created_at
        FROM public.master_partners mp
        WHERE mp.deleted_at IS NULL
        ORDER BY mp.created_at DESC
        LIMIT 8
    ) t;

    SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb) INTO v_recent_activity
    FROM (
        SELECT id, actor_email, actor_name, actor_type, action, resource, resource_id, target_school_id, status, created_at
        FROM public.platform_audit_logs
        ORDER BY created_at DESC
        LIMIT 12
    ) t;

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'month', TO_CHAR(m.month_dt, 'Mon YY'),
        'partners', (SELECT COUNT(*) FROM public.master_partners p WHERE p.deleted_at IS NULL AND p.created_at <= m.month_dt + INTERVAL '1 month' - INTERVAL '1 second'),
        'schools', (SELECT COALESCE(SUM(p.schools_count_reported), 0) FROM public.master_partners p WHERE p.deleted_at IS NULL AND p.created_at <= m.month_dt + INTERVAL '1 month' - INTERVAL '1 second'),
        'new_schools', (SELECT COUNT(*) FROM public.master_partners p WHERE p.deleted_at IS NULL AND date_trunc('month', p.created_at) = m.month_dt),
        'students', (SELECT COALESCE(SUM(p.students_count_reported), 0) FROM public.master_partners p WHERE p.deleted_at IS NULL AND p.created_at <= m.month_dt + INTERVAL '1 month' - INTERVAL '1 second')
    ) ORDER BY m.month_dt), '[]'::jsonb)
    INTO v_growth_chart
    FROM generate_series(
        date_trunc('month', NOW()) - INTERVAL '5 months',
        date_trunc('month', NOW()),
        INTERVAL '1 month'
    ) AS m(month_dt);

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'month', TO_CHAR(m.month_dt, 'Mon YY'),
        'revenue', COALESCE((
            SELECT SUM(si.total_amount)
            FROM public.subscription_invoices si
            WHERE si.status = 'paid' AND date_trunc('month', COALESCE(si.paid_at, si.created_at)) = m.month_dt
        ), 0),
        'invoiced', COALESCE((
            SELECT SUM(si.total_amount)
            FROM public.subscription_invoices si
            WHERE si.status <> 'void' AND date_trunc('month', si.created_at) = m.month_dt
        ), 0)
    ) ORDER BY m.month_dt), '[]'::jsonb)
    INTO v_revenue_chart
    FROM generate_series(
        date_trunc('month', NOW()) - INTERVAL '5 months',
        date_trunc('month', NOW()),
        INTERVAL '1 month'
    ) AS m(month_dt);

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'plan_code', COALESCE(mp.plan_code, 'unassigned'),
        'plan_name', COALESCE(sp.name, INITCAP(REPLACE(COALESCE(mp.plan_code, 'Custom'), '_', ' '))),
        'count', cnt,
        'active_count', active_cnt
    )), '[]'::jsonb)
    INTO v_sub_breakdown
    FROM (
        SELECT plan_code, COUNT(*) AS cnt, COUNT(*) FILTER (WHERE LOWER(status) = 'active') AS active_cnt
        FROM public.master_partners
        WHERE deleted_at IS NULL
        GROUP BY plan_code
    ) mp
    LEFT JOIN public.subscription_plans sp ON sp.code = mp.plan_code;

    WITH comp AS (
        SELECT
            mp.id,
            mp.company_name AS name,
            mp.company_name,
            mp.partner_code AS school_code,
            mp.partner_code,
            mp.status AS subscription_status,
            mp.plan_code AS subscription_tier,
            mp.primary_domain,
            mp.region,
            mp.schools_count_reported AS schools_managed,
            mp.max_schools_quota,
            mp.students_count_reported AS students,
            mp.schools_count_reported AS teachers,
            mp.active_users_reported AS parents,
            mp.monthly_base_fee,
            mp.revenue_share_pct,
            mp.health_score,
            COALESCE(su.file_storage_mb + su.db_size_mb, 0) AS storage_mb
        FROM public.master_partners mp
        LEFT JOIN public.school_storage_usage su ON su.school_id = mp.id
        WHERE mp.deleted_at IS NULL
    )
    SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb) INTO v_school_comparison
    FROM (
        SELECT * FROM comp
        ORDER BY
            CASE WHEN v_sd = 'ASC' AND v_sb = 'name' THEN LOWER(COALESCE(name, '')) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'name' THEN LOWER(COALESCE(name, '')) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb IN ('school_code', 'partner_code') THEN LOWER(COALESCE(school_code, '')) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb IN ('school_code', 'partner_code') THEN LOWER(COALESCE(school_code, '')) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb IN ('status', 'subscription_status') THEN LOWER(COALESCE(subscription_status, '')) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb IN ('status', 'subscription_status') THEN LOWER(COALESCE(subscription_status, '')) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb IN ('plan', 'subscription_tier') THEN LOWER(COALESCE(subscription_tier, '')) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb IN ('plan', 'subscription_tier') THEN LOWER(COALESCE(subscription_tier, '')) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb IN ('students', 'schools_managed') THEN schools_managed END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb IN ('students', 'schools_managed') THEN schools_managed END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'monthly_base_fee' THEN monthly_base_fee END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'monthly_base_fee' THEN monthly_base_fee END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'storage_mb' THEN storage_mb END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'storage_mb' THEN storage_mb END DESC NULLS LAST,
            schools_managed DESC, monthly_base_fee DESC, name ASC
        LIMIT 10
    ) t;

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'service_name', isv.name,
        'status', isv.status,
        'uptime_percent', isv.uptime_percentage,
        'last_checked', isv.updated_at
    ) ORDER BY isv.name), '[]'::jsonb)
    INTO v_system_health
    FROM public.infra_services isv;

    RETURN jsonb_build_object(
        'kpis', jsonb_build_object(
            'total_partners', v_total_partners,
            'active_partners', v_active_partners,
            'trial_partners', v_trial_partners,
            'suspended_partners', v_suspended_partners,
            'total_schools_managed', v_total_schools_managed,
            'total_schools_quota', v_total_schools_quota,
            'total_students_managed', v_total_students_managed,
            'total_active_seats', v_total_active_seats,
            'verified_domains_count', v_verified_domains,
            'avg_partner_health', v_avg_health,
            'collected_revenue', ROUND(v_collected_rev, 2),
            'total_schools', v_total_partners,
            'active_schools', v_active_partners,
            'trial_schools', v_trial_partners,
            'suspended_schools', v_suspended_partners,
            'inactive_schools', v_inactive_partners,
            'grace_schools', v_grace_partners,
            'total_students', v_total_students_managed,
            'total_teachers', v_total_schools_managed,
            'total_parents', v_total_schools_quota,
            'active_subscriptions', v_active_subs,
            'expiring_subscriptions', v_expiring_subs,
            'mrr', ROUND(v_mrr, 2),
            'arr', ROUND(v_arr, 2),
            'pending_payments_amount', ROUND(v_pending_payments, 2),
            'pending_payments_count', v_pending_payments_count,
            'failed_payments_amount', ROUND(v_failed_payments, 2),
            'failed_payments_count', v_failed_payments_count,
            'storage_used_mb', ROUND(v_storage_used_mb, 2),
            'storage_quota_mb', ROUND(v_storage_quota_mb, 2),
            'storage_utilization_pct', ROUND((v_storage_used_mb / v_storage_quota_mb) * 100.0, 1),
            'api_calls_period', v_api_calls_period,
            'api_errors_period', v_api_errors_period,
            'active_support_sessions', v_active_support_sessions,
            'open_tickets', v_open_tickets
        ),
        'company_ops', v_company_ops,
        'recent_registrations', v_recent_registrations,
        'recent_activity', v_recent_activity,
        'growth_chart', v_growth_chart,
        'revenue_chart', v_revenue_chart,
        'subscription_breakdown', v_sub_breakdown,
        'school_comparison', v_school_comparison,
        'partner_comparison', v_school_comparison,
        'system_health', v_system_health,
        'filter_window', jsonb_build_object('start_date', v_start, 'end_date', v_end)
    );
END;
$function$;

-- 7. Partner Onboarding & Registration SP (Writes master_partners + schools + partner_domains + subscription)
CREATE OR REPLACE FUNCTION public.fn_platform_register_school_and_invite(
    p_name text,
    p_school_code text,
    p_address text,
    p_phone text,
    p_school_email text,
    p_board text,
    p_admin_name text,
    p_admin_email text,
    p_admin_phone text,
    p_plan_code text,
    p_billing_cycle text,
    p_custom_domain text,
    p_branding jsonb,
    p_academic_config jsonb,
    p_feature_overrides jsonb,
    p_invitation_token_hash text,
    p_actor_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
AS $function$
DECLARE
    v_school_id UUID := gen_random_uuid();
    v_plan RECORD;
    v_sub_id UUID;
    v_status TEXT;
    v_partner_status TEXT;
    v_period_end TIMESTAMPTZ;
    v_trial_end TIMESTAMPTZ := NULL;
    v_inv_id UUID;
    v_clean_code TEXT;
    v_clean_domain TEXT;
    v_ov JSONB;
    v_schools_quota INT;
    v_students_quota INT;
    v_rev_share NUMERIC(5,2);
    v_monthly_fee NUMERIC(12,2);
    v_region TEXT;
    v_profile_id UUID;
BEGIN
    SELECT id INTO v_profile_id FROM public.profiles WHERE id = p_actor_id OR user_id = p_actor_id::text LIMIT 1;
    IF NULLIF(TRIM(p_name), '') IS NULL THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Partner company name is required');
    END IF;
    IF EXISTS (SELECT 1 FROM public.master_partners WHERE LOWER(TRIM(company_name)) = LOWER(TRIM(p_name)) AND deleted_at IS NULL) THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'A partner with this organization name already exists');
    END IF;

    v_clean_code := COALESCE(NULLIF(UPPER(TRIM(p_school_code)), ''), 'PRT-' || UPPER(SUBSTRING(REPLACE(v_school_id::text, '-', '') FROM 1 FOR 4)));
    IF EXISTS (SELECT 1 FROM public.master_partners WHERE UPPER(TRIM(partner_code)) = v_clean_code AND deleted_at IS NULL) THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Partner code already exists');
    END IF;

    SELECT * INTO v_plan FROM public.subscription_plans WHERE LOWER(code) = LOWER(COALESCE(p_plan_code, 'growth_partner')) LIMIT 1;
    IF NOT FOUND THEN
        SELECT * INTO v_plan FROM public.subscription_plans WHERE COALESCE(plan_type, 'erp') = 'erp' AND is_active = TRUE ORDER BY sort_order LIMIT 1;
    END IF;

    IF LOWER(COALESCE(p_billing_cycle, 'trial')) = 'trial' THEN
        v_status := 'trial';
        v_partner_status := 'trial';
        v_trial_end := NOW() + make_interval(days => GREATEST(COALESCE(v_plan.trial_days, 14), 1));
        v_period_end := v_trial_end;
    ELSIF LOWER(p_billing_cycle) = 'monthly' THEN
        v_status := 'active';
        v_partner_status := 'active';
        v_period_end := NOW() + INTERVAL '30 days';
    ELSE
        v_status := 'active';
        v_partner_status := 'active';
        v_period_end := NOW() + INTERVAL '365 days';
    END IF;

    v_schools_quota := GREATEST(COALESCE(NULLIF((p_academic_config->>'max_schools_quota'), '')::int, v_plan.max_schools, 25), 1);
    v_students_quota := GREATEST(COALESCE(NULLIF((p_academic_config->>'max_students_quota'), '')::int, v_plan.max_students, 15000), 100);
    v_rev_share := COALESCE(NULLIF((p_academic_config->>'revenue_share_pct'), '')::numeric, v_plan.default_revenue_share_pct, 15.0);
    v_monthly_fee := COALESCE(v_plan.price_per_month, 14999.0);
    v_region := COALESCE(NULLIF(TRIM(p_board), ''), 'IN-NORTH');

    v_clean_domain := NULLIF(LOWER(REGEXP_REPLACE(SPLIT_PART(REGEXP_REPLACE(TRIM(COALESCE(p_custom_domain, '')), '^https?://', '', 'i'), '/', 1), ':\d+$', '')), '');

    INSERT INTO public.master_partners (
        id, partner_code, company_name, legal_name, owner_name, owner_email, owner_phone,
        primary_domain, status, plan_code, billing_cycle,
        max_schools_quota, max_students_quota, revenue_share_pct, monthly_base_fee,
        region, country, gst_number, branding_json, api_key_prefix
    ) VALUES (
        v_school_id,
        v_clean_code,
        TRIM(p_name),
        COALESCE(NULLIF(TRIM(p_academic_config->>'legal_name'), ''), TRIM(p_name)),
        TRIM(p_admin_name),
        LOWER(TRIM(p_admin_email)),
        COALESCE(p_admin_phone, p_phone, ''),
        COALESCE(v_clean_domain, ''),
        v_partner_status,
        COALESCE(v_plan.code, 'growth_partner'),
        CASE WHEN LOWER(COALESCE(p_billing_cycle, 'trial')) = 'yearly' THEN 'annual' WHEN LOWER(COALESCE(p_billing_cycle, 'trial')) = 'trial' THEN 'trial' ELSE 'monthly' END,
        v_schools_quota,
        v_students_quota,
        v_rev_share,
        v_monthly_fee,
        v_region,
        COALESCE(NULLIF(TRIM(p_academic_config->>'country'), ''), 'India'),
        COALESCE(TRIM(p_academic_config->>'gst_number'), ''),
        COALESCE(p_branding, '{}'::jsonb),
        'shmp_' || LOWER(SUBSTRING(REPLACE(v_school_id::text, '-', '') FROM 1 FOR 8))
    )
    ON CONFLICT (id) DO NOTHING;

    UPDATE public.schools
    SET address = p_address,
        phone = p_phone,
        board = v_region,
        school_email = COALESCE(NULLIF(TRIM(p_school_email), ''), LOWER(TRIM(p_admin_email))),
        custom_domain = v_clean_domain,
        branding = COALESCE(p_branding, '{}'::jsonb),
        academic_config = COALESCE(p_academic_config, '{}'::jsonb),
        created_by = v_profile_id,
        activated_at = NOW()
    WHERE id = v_school_id;

    INSERT INTO public.partner_subscriptions (
        partner_id, plan_code, status, monthly_fee, revenue_share_pct, current_period_start, current_period_end
    ) VALUES (
        v_school_id, COALESCE(v_plan.code, 'growth_partner'), v_partner_status, v_monthly_fee, v_rev_share, NOW(), v_period_end
    );

    INSERT INTO public.school_subscriptions (
        school_id, plan_id, plan_code, billing_cycle, status,
        trial_starts_at, trial_ends_at, current_period_start, current_period_end,
        grace_period_days, unit_price, created_by
    )
    VALUES (
        v_school_id, v_plan.id, COALESCE(v_plan.code, 'growth_partner'),
        COALESCE(LOWER(p_billing_cycle), 'trial'), v_status,
        CASE WHEN v_status = 'trial' THEN NOW() ELSE NULL END, v_trial_end,
        NOW(), v_period_end, COALESCE(v_plan.grace_period_days, 7),
        CASE WHEN LOWER(p_billing_cycle) = 'monthly' THEN COALESCE(v_plan.price_per_month, 0) ELSE COALESCE(v_plan.price_per_year, 0) END,
        p_actor_id
    )
    ON CONFLICT (school_id) DO UPDATE SET plan_code = EXCLUDED.plan_code, status = EXCLUDED.status
    RETURNING id INTO v_sub_id;

    IF v_clean_domain IS NOT NULL THEN
        INSERT INTO public.school_domains (school_id, domain, portal_type, is_primary, enforce_https, is_active, created_by, updated_by)
        VALUES (v_school_id, v_clean_domain, 'partner', TRUE, TRUE, TRUE, p_actor_id, p_actor_id)
        ON CONFLICT ((LOWER(BTRIM(domain)))) DO NOTHING;
    END IF;

    INSERT INTO public.school_storage_usage (school_id, quota_mb)
    VALUES (v_school_id, COALESCE(v_plan.max_storage_mb, 25600))
    ON CONFLICT (school_id) DO NOTHING;

    IF p_feature_overrides IS NOT NULL AND jsonb_typeof(p_feature_overrides) = 'array' THEN
        FOR v_ov IN SELECT * FROM jsonb_array_elements(p_feature_overrides) LOOP
            INSERT INTO public.school_feature_overrides (school_id, feature_key, is_enabled, limit_override, reason, updated_by)
            VALUES (
                v_school_id,
                v_ov->>'feature_key',
                (v_ov->>'is_enabled')::boolean,
                NULLIF(v_ov->>'limit_override', '')::int,
                COALESCE(v_ov->>'reason', 'Initial partner onboarding configuration'),
                p_actor_id
            )
            ON CONFLICT (school_id, feature_key) DO UPDATE SET
                is_enabled = EXCLUDED.is_enabled,
                limit_override = EXCLUDED.limit_override;
        END LOOP;
    END IF;

    INSERT INTO public.partner_invitations (partner_id, email, full_name, phone, token_hash, expires_at)
    VALUES (v_school_id, LOWER(TRIM(p_admin_email)), TRIM(p_admin_name), COALESCE(p_admin_phone, ''), p_invitation_token_hash, NOW() + INTERVAL '72 hours');

    INSERT INTO public.school_admin_invitations (
        school_id, email, full_name, phone, role_name, invitation_token_hash, expires_at, invited_by
    )
    VALUES (
        v_school_id, LOWER(TRIM(p_admin_email)), TRIM(p_admin_name), p_admin_phone, 'partner_owner',
        p_invitation_token_hash, NOW() + INTERVAL '72 hours', p_actor_id
    )
    RETURNING id INTO v_inv_id;

    INSERT INTO public.subscription_events (school_id, subscription_id, event_type, new_plan, new_status, actor_id, reason)
    VALUES (v_school_id, v_sub_id, 'created', COALESCE(v_plan.code, 'growth_partner'), v_status, p_actor_id, 'Partner onboarded via SHAMIIT Master Control Plane');

    RETURN jsonb_build_object(
        'success', TRUE,
        'school_id', v_school_id,
        'partner_id', v_school_id,
        'school_code', v_clean_code,
        'partner_code', v_clean_code,
        'subscription_id', v_sub_id,
        'invitation_id', v_inv_id,
        'status', v_status
    );
END;
$function$;

-- 8. Exclude HQ cleanly from Analytics, Subscriptions List, Modules List, & Compliance Denominators
CREATE OR REPLACE FUNCTION public.fn_platform_modules_schools_list(
    p_actor_id uuid DEFAULT NULL::uuid,
    p_sort_by text DEFAULT 'name'::text,
    p_sort_dir text DEFAULT 'ASC'::text
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
AS $function$
DECLARE
    v_all_schools BOOLEAN := TRUE;
    v_items JSONB := '[]'::jsonb;
    v_sb TEXT := COALESCE(NULLIF(LOWER(TRIM(COALESCE(p_sort_by, ''))), ''), 'name');
    v_sd TEXT := CASE WHEN UPPER(TRIM(COALESCE(p_sort_dir, 'ASC'))) = 'DESC' THEN 'DESC' ELSE 'ASC' END;
BEGIN
    IF p_actor_id IS NOT NULL THEN
        SELECT COALESCE(all_schools_scope, TRUE) INTO v_all_schools
        FROM public.platform_users WHERE id = p_actor_id LIMIT 1;
    END IF;

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', s.id,
        'name', COALESCE(mp.company_name, s.name),
        'school_code', COALESCE(mp.partner_code, s.school_code),
        'partner_code', COALESCE(mp.partner_code, s.school_code),
        'owner_email', COALESCE(mp.owner_email, s.owner_email),
        'subscription_status', COALESCE(mp.status, ss.status, s.subscription_status, 'active'),
        'subscription_tier', COALESCE(mp.plan_code, ss.plan_code, s.subscription_tier, 'growth_partner'),
        'module_toggles', COALESCE(s.module_toggles, '{}'::jsonb)
    ) ORDER BY
        CASE WHEN v_sd = 'ASC' AND v_sb = 'name' THEN LOWER(COALESCE(mp.company_name, s.name, '')) END ASC NULLS LAST,
        CASE WHEN v_sd = 'DESC' AND v_sb = 'name' THEN LOWER(COALESCE(mp.company_name, s.name, '')) END DESC NULLS LAST,
        CASE WHEN v_sd = 'ASC' AND v_sb = 'school_code' THEN LOWER(COALESCE(mp.partner_code, s.school_code, '')) END ASC NULLS LAST,
        CASE WHEN v_sd = 'DESC' AND v_sb = 'school_code' THEN LOWER(COALESCE(mp.partner_code, s.school_code, '')) END DESC NULLS LAST,
        CASE WHEN v_sd = 'ASC' AND v_sb = 'owner_email' THEN LOWER(COALESCE(mp.owner_email, s.owner_email, '')) END ASC NULLS LAST,
        CASE WHEN v_sd = 'DESC' AND v_sb = 'owner_email' THEN LOWER(COALESCE(mp.owner_email, s.owner_email, '')) END DESC NULLS LAST,
        CASE WHEN v_sd = 'ASC' AND v_sb = 'subscription_status' THEN LOWER(COALESCE(mp.status, ss.status, s.subscription_status, 'active')) END ASC NULLS LAST,
        CASE WHEN v_sd = 'DESC' AND v_sb = 'subscription_status' THEN LOWER(COALESCE(mp.status, ss.status, s.subscription_status, 'active')) END DESC NULLS LAST,
        CASE WHEN v_sd = 'ASC' AND v_sb = 'subscription_tier' THEN LOWER(COALESCE(mp.plan_code, ss.plan_code, s.subscription_tier, 'growth_partner')) END ASC NULLS LAST,
        CASE WHEN v_sd = 'DESC' AND v_sb = 'subscription_tier' THEN LOWER(COALESCE(mp.plan_code, ss.plan_code, s.subscription_tier, 'growth_partner')) END DESC NULLS LAST,
        COALESCE(mp.company_name, s.name) ASC
    ), '[]'::jsonb)
    INTO v_items
    FROM public.schools s
    LEFT JOIN public.master_partners mp ON mp.id = s.id AND mp.deleted_at IS NULL
    LEFT JOIN public.school_subscriptions ss ON ss.school_id = s.id
    WHERE s.deleted_at IS NULL
      AND s.id <> '00000000-0000-0000-0000-000000000001'::uuid
      AND (
          v_all_schools = TRUE
          OR p_actor_id IS NULL
          OR EXISTS (
              SELECT 1 FROM public.platform_user_school_scopes uss
              WHERE uss.platform_user_id = p_actor_id AND uss.school_id = s.id
          )
      );

    RETURN v_items;
END;
$function$;

CREATE OR REPLACE FUNCTION public.fn_platform_list_subscriptions(
    p_search text DEFAULT NULL::text,
    p_status text DEFAULT NULL::text,
    p_plan_code text DEFAULT NULL::text,
    p_sort_by text DEFAULT 'current_period_end'::text,
    p_sort_dir text DEFAULT 'ASC'::text
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
AS $function$
DECLARE
    v_sb TEXT := COALESCE(NULLIF(LOWER(TRIM(COALESCE(p_sort_by, ''))), ''), 'current_period_end');
    v_sd TEXT := CASE WHEN UPPER(TRIM(COALESCE(p_sort_dir, 'ASC'))) = 'DESC' THEN 'DESC' ELSE 'ASC' END;
    v_mrr NUMERIC := 0;
    v_active_cnt INT := 0;
    v_trial_cnt INT := 0;
    v_grace_cnt INT := 0;
    v_expiring_7d INT := 0;
    v_total_subs INT := 0;
BEGIN
    SELECT
        COUNT(*),
        COUNT(*) FILTER (WHERE LOWER(ss.status) = 'active'),
        COUNT(*) FILTER (WHERE LOWER(ss.status) = 'trial'),
        COUNT(*) FILTER (WHERE LOWER(ss.status) = 'grace_period'),
        COUNT(*) FILTER (WHERE LOWER(ss.status) = 'trial' AND ss.trial_ends_at IS NOT NULL AND ss.trial_ends_at <= NOW() + INTERVAL '7 days'),
        COALESCE(ROUND(SUM(
            CASE
                WHEN LOWER(ss.status) = 'active' AND LOWER(ss.billing_cycle) IN ('yearly', 'annual') THEN COALESCE(NULLIF(ss.unit_price, 0), sp.price_per_year, 0) / 12.0
                WHEN LOWER(ss.status) = 'active' THEN COALESCE(NULLIF(mp.monthly_base_fee, 0), NULLIF(ss.unit_price, 0), sp.price_per_month, 0)
                ELSE 0
            END
        ), 2), 0)
    INTO v_total_subs, v_active_cnt, v_trial_cnt, v_grace_cnt, v_expiring_7d, v_mrr
    FROM public.school_subscriptions ss
    JOIN public.schools s ON s.id = ss.school_id AND s.deleted_at IS NULL
    LEFT JOIN public.master_partners mp ON mp.id = s.id AND mp.deleted_at IS NULL
    LEFT JOIN public.subscription_plans sp ON sp.id = ss.plan_id OR sp.code = ss.plan_code
    WHERE s.id <> '00000000-0000-0000-0000-000000000001'::uuid;

    RETURN jsonb_build_object(
        'kpis', jsonb_build_object(
            'mrr_inr', v_mrr,
            'arr_inr', ROUND(v_mrr * 12, 2),
            'total_subscriptions', v_total_subs,
            'active_count', v_active_cnt,
            'trial_count', v_trial_cnt,
            'grace_period_count', v_grace_cnt,
            'trials_expiring_7d', v_expiring_7d,
            'active_plans_count', (SELECT COUNT(*) FROM public.subscription_plans WHERE is_active = TRUE AND COALESCE(plan_type, 'erp') <> 'legacy_school')
        ),
        'subscriptions', COALESCE((
            SELECT jsonb_agg(jsonb_build_object(
                'id', ss.id,
                'school_id', s.id,
                'partner_id', s.id,
                'school_name', COALESCE(mp.company_name, s.name),
                'partner_name', COALESCE(mp.company_name, s.name),
                'school_code', COALESCE(mp.partner_code, s.school_code),
                'partner_code', COALESCE(mp.partner_code, s.school_code),
                'owner_email', COALESCE(mp.owner_email, s.owner_email),
                'plan_id', ss.plan_id,
                'plan_code', ss.plan_code,
                'plan_name', COALESCE(sp.name, INITCAP(REPLACE(ss.plan_code, '_', ' '))),
                'billing_cycle', ss.billing_cycle,
                'status', ss.status,
                'unit_price', COALESCE(NULLIF(mp.monthly_base_fee, 0), ss.unit_price, 0),
                'revenue_share_pct', COALESCE(mp.revenue_share_pct, sp.default_revenue_share_pct, 15.0),
                'currency', ss.currency,
                'trial_ends_at', ss.trial_ends_at,
                'current_period_start', ss.current_period_start,
                'current_period_end', ss.current_period_end,
                'grace_period_days', ss.grace_period_days,
                'grace_period_ends_at', ss.grace_period_ends_at,
                'auto_renew', ss.auto_renew,
                'max_schools_quota', COALESCE(mp.max_schools_quota, sp.max_schools, 25),
                'schools_count_reported', COALESCE(mp.schools_count_reported, 0),
                'max_students', COALESCE(mp.max_students_quota, sp.max_students, 15000),
                'max_teachers', COALESCE(sp.max_teachers, 50),
                'students_count', COALESCE(mp.students_count_reported, 0),
                'open_invoices_count', (SELECT COUNT(*) FROM public.subscription_invoices si WHERE si.school_id = s.id AND LOWER(si.status) IN ('issued', 'overdue')),
                'updated_at', ss.updated_at
            ) ORDER BY
                CASE WHEN v_sd = 'ASC' AND v_sb = 'school_name' THEN LOWER(COALESCE(mp.company_name, s.name, '')) END ASC NULLS LAST,
                CASE WHEN v_sd = 'DESC' AND v_sb = 'school_name' THEN LOWER(COALESCE(mp.company_name, s.name, '')) END DESC NULLS LAST,
                CASE WHEN v_sd = 'ASC' AND v_sb IN ('plan_name', 'plan_code') THEN LOWER(COALESCE(sp.name, ss.plan_code, '')) END ASC NULLS LAST,
                CASE WHEN v_sd = 'DESC' AND v_sb IN ('plan_name', 'plan_code') THEN LOWER(COALESCE(sp.name, ss.plan_code, '')) END DESC NULLS LAST,
                CASE WHEN v_sd = 'ASC' AND v_sb = 'billing_cycle' THEN LOWER(COALESCE(ss.billing_cycle, '')) END ASC NULLS LAST,
                CASE WHEN v_sd = 'DESC' AND v_sb = 'billing_cycle' THEN LOWER(COALESCE(ss.billing_cycle, '')) END DESC NULLS LAST,
                CASE WHEN v_sd = 'ASC' AND v_sb = 'status' THEN LOWER(COALESCE(ss.status, '')) END ASC NULLS LAST,
                CASE WHEN v_sd = 'DESC' AND v_sb = 'status' THEN LOWER(COALESCE(ss.status, '')) END DESC NULLS LAST,
                CASE WHEN v_sd = 'ASC' AND v_sb = 'unit_price' THEN COALESCE(mp.monthly_base_fee, ss.unit_price, 0) END ASC NULLS LAST,
                CASE WHEN v_sd = 'DESC' AND v_sb = 'unit_price' THEN COALESCE(mp.monthly_base_fee, ss.unit_price, 0) END DESC NULLS LAST,
                CASE WHEN v_sd = 'ASC' AND v_sb = 'current_period_end' THEN ss.current_period_end END ASC NULLS LAST,
                CASE WHEN v_sd = 'DESC' AND v_sb = 'current_period_end' THEN ss.current_period_end END DESC NULLS LAST,
                ss.current_period_end ASC NULLS LAST
            )
            FROM public.school_subscriptions ss
            JOIN public.schools s ON s.id = ss.school_id AND s.deleted_at IS NULL
            LEFT JOIN public.master_partners mp ON mp.id = s.id AND mp.deleted_at IS NULL
            LEFT JOIN public.subscription_plans sp ON sp.id = ss.plan_id OR sp.code = ss.plan_code
            WHERE s.id <> '00000000-0000-0000-0000-000000000001'::uuid
              AND (NULLIF(TRIM(p_search), '') IS NULL OR COALESCE(mp.company_name, s.name) ILIKE '%' || TRIM(p_search) || '%' OR COALESCE(mp.partner_code, s.school_code, '') ILIKE '%' || TRIM(p_search) || '%')
              AND (NULLIF(TRIM(p_status), '') IS NULL OR LOWER(p_status) = 'all' OR LOWER(ss.status) = LOWER(p_status))
              AND (NULLIF(TRIM(p_plan_code), '') IS NULL OR LOWER(p_plan_code) = 'all' OR LOWER(ss.plan_code) = LOWER(p_plan_code))
        ), '[]'::jsonb),
        'plans', COALESCE((
            SELECT jsonb_agg(jsonb_build_object(
                'id', sp.id,
                'name', sp.name,
                'code', sp.code,
                'plan_type', sp.plan_type,
                'description', sp.description,
                'price_per_month', sp.price_per_month,
                'price_per_year', sp.price_per_year,
                'discount_percent', sp.discount_percent,
                'offer_text', sp.offer_text,
                'trial_days', sp.trial_days,
                'grace_period_days', sp.grace_period_days,
                'max_schools', sp.max_schools,
                'default_revenue_share_pct', sp.default_revenue_share_pct,
                'max_students', sp.max_students,
                'max_teachers', sp.max_teachers,
                'max_users', sp.max_users,
                'max_storage_mb', sp.max_storage_mb,
                'is_active', sp.is_active,
                'features', sp.features,
                'schools_count', (SELECT COUNT(*) FROM public.school_subscriptions ss JOIN public.schools s ON s.id = ss.school_id AND s.deleted_at IS NULL WHERE s.id <> '00000000-0000-0000-0000-000000000001'::uuid AND (ss.plan_id = sp.id OR ss.plan_code = sp.code)),
                'plan_features', COALESCE((
                    SELECT jsonb_agg(jsonb_build_object(
                        'feature_key', sf.feature_key,
                        'feature_name', sf.feature_name,
                        'category', sf.category,
                        'value_type', sf.value_type,
                        'is_enabled', COALESCE(spf.is_enabled, FALSE),
                        'limit_value', spf.limit_value
                    ) ORDER BY sf.display_order)
                    FROM public.subscription_features sf
                    LEFT JOIN public.subscription_plan_features spf ON spf.plan_id = sp.id AND spf.feature_key = sf.feature_key
                ), '[]'::jsonb)
            ) ORDER BY sp.sort_order, sp.price_per_month)
            FROM public.subscription_plans sp
            WHERE COALESCE(sp.plan_type, 'erp') <> 'legacy_school'
        ), '[]'::jsonb),
        'features_catalog', COALESCE((
            SELECT jsonb_agg(row_to_json(sf) ORDER BY sf.display_order)
            FROM public.subscription_features sf
        ), '[]'::jsonb)
    );
END;
$function$;

CREATE OR REPLACE FUNCTION public.fn_platform_get_analytics(p_days integer DEFAULT 90)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
AS $function$
DECLARE
    v_months_back INT := CASE WHEN COALESCE(p_days, 90) >= 365 THEN 11 ELSE 5 END;
    v_growth JSONB;
    v_churn_summary JSONB;
    v_feature_adoption JSONB;
    v_payment_failures JSONB;
    v_storage_top JSONB;
    v_rev_by_plan JSONB;
    v_mrr_movement JSONB;
    v_cohorts JSONB;
    v_top_partners JSONB;
    v_kpis JSONB;
    v_mrr NUMERIC := 0;
    v_trial_mrr NUMERIC := 0;
    v_risk_mrr NUMERIC := 0;
    v_churn_mrr NUMERIC := 0;
    v_active_subs INT := 0;
    v_trial_subs INT := 0;
    v_total_subs INT := 0;
    v_total_partners INT := 0;
    v_collected NUMERIC := 0;
    v_invoiced NUMERIC := 0;
    v_total_schools_managed INT := 0;
    v_total_students_managed INT := 0;
    v_used_mb NUMERIC := 0;
    v_quota_mb NUMERIC := 1;
BEGIN
    SELECT
        COUNT(*) FILTER (WHERE deleted_at IS NULL),
        COALESCE(SUM(schools_count_reported) FILTER (WHERE deleted_at IS NULL), 0),
        COALESCE(SUM(students_count_reported) FILTER (WHERE deleted_at IS NULL), 0)
    INTO v_total_partners, v_total_schools_managed, v_total_students_managed
    FROM public.master_partners;

    SELECT
        COUNT(*),
        COUNT(*) FILTER (WHERE LOWER(ss.status) = 'active'),
        COUNT(*) FILTER (WHERE LOWER(ss.status) = 'trial'),
        COALESCE(ROUND(SUM(CASE WHEN LOWER(ss.status) = 'active' THEN COALESCE(NULLIF(mp.monthly_base_fee, 0), sp.price_per_month, ss.unit_price, 0) ELSE 0 END), 2), 0),
        COALESCE(ROUND(SUM(CASE WHEN LOWER(ss.status) = 'trial' THEN COALESCE(NULLIF(mp.monthly_base_fee, 0), sp.price_per_month, 14999) ELSE 0 END), 2), 0),
        COALESCE(ROUND(SUM(CASE WHEN LOWER(ss.status) IN ('grace_period', 'suspended') THEN COALESCE(NULLIF(mp.monthly_base_fee, 0), sp.price_per_month, 0) ELSE 0 END), 2), 0),
        COALESCE(ROUND(SUM(CASE WHEN LOWER(ss.status) IN ('cancelled', 'expired') THEN COALESCE(NULLIF(mp.monthly_base_fee, 0), sp.price_per_month, 0) ELSE 0 END), 2), 0)
    INTO v_total_subs, v_active_subs, v_trial_subs, v_mrr, v_trial_mrr, v_risk_mrr, v_churn_mrr
    FROM public.school_subscriptions ss
    JOIN public.schools s ON s.id = ss.school_id AND s.deleted_at IS NULL AND s.id <> '00000000-0000-0000-0000-000000000001'::uuid
    LEFT JOIN public.master_partners mp ON mp.id = s.id AND mp.deleted_at IS NULL
    LEFT JOIN public.subscription_plans sp ON sp.id = ss.plan_id OR sp.code = ss.plan_code;

    SELECT COALESCE(SUM(total_amount) FILTER (WHERE LOWER(status) = 'paid'), 0),
           COALESCE(SUM(total_amount) FILTER (WHERE LOWER(status) <> 'void'), 0)
    INTO v_collected, v_invoiced
    FROM public.subscription_invoices;

    SELECT COALESCE(SUM(file_storage_mb + db_size_mb), 0), GREATEST(COALESCE(SUM(quota_mb), 1), 1)
    INTO v_used_mb, v_quota_mb
    FROM public.school_storage_usage
    WHERE school_id <> '00000000-0000-0000-0000-000000000001'::uuid;

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'month', TO_CHAR(m.dt, 'Mon YYYY'),
        'total_schools', (SELECT COUNT(*) FROM public.master_partners p WHERE p.deleted_at IS NULL AND p.created_at < m.dt + INTERVAL '1 month'),
        'new_schools', (SELECT COUNT(*) FROM public.master_partners p WHERE p.deleted_at IS NULL AND date_trunc('month', p.created_at) = m.dt),
        'students', (SELECT COALESCE(SUM(p.students_count_reported), 0) FROM public.master_partners p WHERE p.deleted_at IS NULL AND p.created_at < m.dt + INTERVAL '1 month'),
        'teachers', (SELECT COALESCE(SUM(p.schools_count_reported), 0) FROM public.master_partners p WHERE p.deleted_at IS NULL AND p.created_at < m.dt + INTERVAL '1 month'),
        'collected_revenue', COALESCE((SELECT SUM(si.total_amount) FROM public.subscription_invoices si WHERE LOWER(si.status) = 'paid' AND date_trunc('month', COALESCE(si.paid_at, si.created_at)) = m.dt), 0),
        'mrr_run_rate', COALESCE((
            SELECT ROUND(SUM(COALESCE(NULLIF(mp.monthly_base_fee, 0), spl.price_per_month, 0)), 2)
            FROM public.school_subscriptions ss
            JOIN public.master_partners mp ON mp.id = ss.school_id AND mp.deleted_at IS NULL
            LEFT JOIN public.subscription_plans spl ON spl.id = ss.plan_id OR spl.code = ss.plan_code
            WHERE LOWER(ss.status) = 'active' AND mp.created_at < m.dt + INTERVAL '1 month'
        ), 0),
        'revenue', COALESCE((
            SELECT GREATEST(
                COALESCE((SELECT SUM(si.total_amount) FROM public.subscription_invoices si WHERE LOWER(si.status) = 'paid' AND date_trunc('month', COALESCE(si.paid_at, si.created_at)) = m.dt), 0),
                COALESCE((
                    SELECT ROUND(SUM(COALESCE(NULLIF(mp.monthly_base_fee, 0), spl.price_per_month, 0)), 2)
                    FROM public.school_subscriptions ss
                    JOIN public.master_partners mp ON mp.id = ss.school_id AND mp.deleted_at IS NULL
                    LEFT JOIN public.subscription_plans spl ON spl.id = ss.plan_id OR spl.code = ss.plan_code
                    WHERE LOWER(ss.status) = 'active' AND mp.created_at < m.dt + INTERVAL '1 month'
                ), 0)
            )
        ), 0)
    ) ORDER BY m.dt), '[]'::jsonb)
    INTO v_growth
    FROM generate_series(date_trunc('month', NOW()) - (v_months_back || ' months')::interval, date_trunc('month', NOW()), INTERVAL '1 month') AS m(dt);

    SELECT jsonb_build_object(
        'active', COUNT(*) FILTER (WHERE LOWER(status) = 'active'),
        'trial', COUNT(*) FILTER (WHERE LOWER(status) = 'trial'),
        'grace_period', COUNT(*) FILTER (WHERE LOWER(status) = 'grace_period'),
        'expired', COUNT(*) FILTER (WHERE LOWER(status) = 'expired'),
        'suspended', COUNT(*) FILTER (WHERE LOWER(status) = 'suspended'),
        'cancelled', COUNT(*) FILTER (WHERE LOWER(status) = 'cancelled'),
        'total', COUNT(*),
        'churn_rate_pct', ROUND(
            CASE WHEN COUNT(*) = 0 THEN 0
            ELSE (COUNT(*) FILTER (WHERE LOWER(status) IN ('cancelled', 'expired', 'suspended'))::numeric / COUNT(*)::numeric) * 100.0 END, 2
        )
    ) INTO v_churn_summary
    FROM public.school_subscriptions
    WHERE school_id <> '00000000-0000-0000-0000-000000000001'::uuid;

    SELECT jsonb_build_object(
        'mrr_inr', v_mrr,
        'arr_inr', ROUND(v_mrr * 12, 2),
        'arpu_inr', CASE WHEN v_active_subs > 0 THEN ROUND(v_mrr / v_active_subs, 2) ELSE 0 END,
        'nrr_pct', CASE WHEN (v_mrr + v_churn_mrr) > 0 THEN ROUND(((v_mrr) / (v_mrr + v_churn_mrr)) * 100.0, 1) ELSE 100.0 END,
        'grr_pct', CASE WHEN (v_mrr + v_churn_mrr) > 0 THEN ROUND(((GREATEST(0, v_mrr - v_risk_mrr)) / (v_mrr + v_churn_mrr)) * 100.0, 1) ELSE 100.0 END,
        'collection_rate_pct', CASE WHEN v_invoiced > 0 THEN ROUND((v_collected / v_invoiced) * 100.0, 1) ELSE 100.0 END,
        'trial_conversion_pct', CASE WHEN (v_active_subs + v_trial_subs) > 0 THEN ROUND((v_active_subs::numeric / (v_active_subs + v_trial_subs)::numeric) * 100.0, 1) ELSE 0.0 END,
        'total_schools', v_total_partners,
        'active_schools', v_active_subs,
        'trial_schools', v_trial_subs,
        'total_students', v_total_students_managed,
        'total_teachers', v_total_schools_managed,
        'total_storage_mb', ROUND(v_used_mb, 2),
        'quota_storage_mb', ROUND(v_quota_mb, 2),
        'storage_utilization_pct', ROUND((v_used_mb / v_quota_mb) * 100.0, 1),
        'open_tickets_count', (SELECT COUNT(*) FROM public.it_support_tickets WHERE LOWER(status) NOT IN ('resolved', 'closed'))
    ) INTO v_kpis;

    SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb) INTO v_rev_by_plan
    FROM (
        SELECT
            sp.code,
            sp.name,
            COALESCE(sp.plan_type, 'erp') AS plan_type,
            COUNT(ss.id) AS subs_count,
            COUNT(ss.id) FILTER (WHERE LOWER(ss.status) = 'active') AS active_count,
            COUNT(ss.id) FILTER (WHERE LOWER(ss.status) = 'trial') AS trial_count,
            COALESCE(ROUND(SUM(CASE WHEN LOWER(ss.status) = 'active' THEN COALESCE(NULLIF(mp.monthly_base_fee, 0), sp.price_per_month, 0) ELSE 0 END), 2), 0) AS mrr_inr,
            CASE WHEN v_mrr > 0 THEN ROUND((COALESCE(SUM(CASE WHEN LOWER(ss.status) = 'active' THEN COALESCE(NULLIF(mp.monthly_base_fee, 0), sp.price_per_month, 0) ELSE 0 END), 0) / v_mrr) * 100.0, 1) ELSE 0 END AS share_pct
        FROM public.subscription_plans sp
        LEFT JOIN public.school_subscriptions ss ON (ss.plan_id = sp.id OR ss.plan_code = sp.code) AND ss.school_id <> '00000000-0000-0000-0000-000000000001'::uuid
        LEFT JOIN public.master_partners mp ON mp.id = ss.school_id AND mp.deleted_at IS NULL
        WHERE COALESCE(sp.plan_type, 'erp') <> 'legacy_school'
        GROUP BY sp.id, sp.code, sp.name, sp.plan_type, sp.sort_order
        ORDER BY mrr_inr DESC, sp.sort_order ASC
    ) t;

    SELECT jsonb_build_object(
        'active_mrr', v_mrr,
        'yearly_normalized_mrr', COALESCE((SELECT ROUND(SUM(COALESCE(NULLIF(mp.monthly_base_fee, 0), sp.price_per_year / 12.0, 0)), 2) FROM public.school_subscriptions ss JOIN public.master_partners mp ON mp.id = ss.school_id AND mp.deleted_at IS NULL LEFT JOIN public.subscription_plans sp ON sp.code = ss.plan_code WHERE LOWER(ss.status) = 'active' AND LOWER(ss.billing_cycle) IN ('yearly', 'annual')), 0),
        'monthly_billed_mrr', COALESCE((SELECT ROUND(SUM(COALESCE(NULLIF(mp.monthly_base_fee, 0), sp.price_per_month, 0)), 2) FROM public.school_subscriptions ss JOIN public.master_partners mp ON mp.id = ss.school_id AND mp.deleted_at IS NULL LEFT JOIN public.subscription_plans sp ON sp.code = ss.plan_code WHERE LOWER(ss.status) = 'active' AND LOWER(ss.billing_cycle) NOT IN ('yearly', 'annual')), 0),
        'trial_pipeline_mrr', v_trial_mrr,
        'at_risk_mrr', v_risk_mrr,
        'churned_mrr', v_churn_mrr
    ) INTO v_mrr_movement;

    SELECT COALESCE(jsonb_agg(row_to_json(c) ORDER BY c.cohort_dt DESC), '[]'::jsonb) INTO v_cohorts
    FROM (
        SELECT
            date_trunc('month', mp.created_at) AS cohort_dt,
            TO_CHAR(date_trunc('month', mp.created_at), 'Mon YYYY') AS cohort_month,
            COUNT(*) AS signed_up,
            COUNT(*) FILTER (WHERE LOWER(mp.status) = 'active') AS currently_active,
            COUNT(*) FILTER (WHERE LOWER(mp.status) IN ('trial', 'pending_activation')) AS still_trial,
            COUNT(*) FILTER (WHERE LOWER(mp.status) IN ('suspended', 'terminated')) AS churned,
            ROUND((COUNT(*) FILTER (WHERE LOWER(mp.status) IN ('active', 'trial'))::numeric / GREATEST(COUNT(*), 1)::numeric) * 100.0, 1) AS retention_pct
        FROM public.master_partners mp
        WHERE mp.deleted_at IS NULL
        GROUP BY date_trunc('month', mp.created_at)
        LIMIT 8
    ) c;

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'module_id', sf.feature_key,
        'module_name', sf.feature_name,
        'category', sf.category,
        'globally_enabled', TRUE,
        'enabled_schools', (
            SELECT COUNT(DISTINCT mp.id)
            FROM public.master_partners mp
            LEFT JOIN public.school_subscriptions ss ON ss.school_id = mp.id
            LEFT JOIN public.subscription_plan_features spf ON spf.plan_id = ss.plan_id AND spf.feature_key = sf.feature_key
            LEFT JOIN public.school_feature_overrides sfo ON sfo.school_id = mp.id AND sfo.feature_key = sf.feature_key AND (sfo.expires_at IS NULL OR sfo.expires_at > NOW())
            WHERE mp.deleted_at IS NULL
              AND COALESCE(sfo.is_enabled, spf.is_enabled, FALSE) = TRUE
        ),
        'adoption_pct', ROUND((
            (SELECT COUNT(DISTINCT mp.id)
             FROM public.master_partners mp
             LEFT JOIN public.school_subscriptions ss ON ss.school_id = mp.id
             LEFT JOIN public.subscription_plan_features spf ON spf.plan_id = ss.plan_id AND spf.feature_key = sf.feature_key
             LEFT JOIN public.school_feature_overrides sfo ON sfo.school_id = mp.id AND sfo.feature_key = sf.feature_key AND (sfo.expires_at IS NULL OR sfo.expires_at > NOW())
             WHERE mp.deleted_at IS NULL
               AND COALESCE(sfo.is_enabled, spf.is_enabled, FALSE) = TRUE)::numeric
            / GREATEST(v_total_partners, 1)::numeric
        ) * 100.0, 1)
    ) ORDER BY sf.display_order), '[]'::jsonb)
    INTO v_feature_adoption
    FROM public.subscription_features sf
    WHERE sf.value_type = 'boolean';

    SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb) INTO v_payment_failures
    FROM (
        SELECT sp.id, sp.school_id, COALESCE(mp.company_name, s.name) AS school_name, sp.amount, sp.gateway, sp.failure_reason, sp.created_at
        FROM public.subscription_payments sp
        JOIN public.schools s ON s.id = sp.school_id
        LEFT JOIN public.master_partners mp ON mp.id = s.id
        WHERE LOWER(sp.status) = 'failed'
        ORDER BY sp.created_at DESC
        LIMIT 20
    ) t;

    SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb) INTO v_storage_top
    FROM (
        SELECT su.school_id, COALESCE(mp.company_name, s.name) AS school_name, su.file_storage_mb, su.db_size_mb, su.quota_mb,
               ROUND(((su.file_storage_mb + su.db_size_mb) / GREATEST(su.quota_mb, 1)) * 100.0, 1) AS utilization_pct
        FROM public.school_storage_usage su
        JOIN public.schools s ON s.id = su.school_id
        LEFT JOIN public.master_partners mp ON mp.id = su.school_id
        WHERE s.deleted_at IS NULL AND s.id <> '00000000-0000-0000-0000-000000000001'::uuid
        ORDER BY (su.file_storage_mb + su.db_size_mb) DESC
        LIMIT 15
    ) t;

    SELECT COALESCE(jsonb_agg(row_to_json(ts)), '[]'::jsonb) INTO v_top_partners
    FROM (
        SELECT
            mp.id AS school_id,
            mp.id AS partner_id,
            mp.company_name AS school_name,
            mp.company_name,
            mp.partner_code AS school_code,
            mp.partner_code,
            COALESCE(sp.name, INITCAP(REPLACE(COALESCE(mp.plan_code, 'growth_partner'), '_', ' '))) AS plan_name,
            LOWER(mp.status) AS status,
            mp.students_count_reported AS students_count,
            mp.schools_count_reported AS teachers_count,
            mp.schools_count_reported AS schools_managed,
            mp.max_schools_quota,
            mp.max_students_quota AS max_students,
            mp.revenue_share_pct,
            COALESCE(ROUND(((su.file_storage_mb + su.db_size_mb) / GREATEST(su.quota_mb, 1)) * 100.0, 1), 0) AS storage_utilization_pct,
            COALESCE(mp.monthly_base_fee, 0) AS mrr_inr,
            (SELECT COUNT(*) FROM public.it_support_tickets t WHERE t.school_id = mp.id AND LOWER(t.status) NOT IN ('resolved', 'closed')) AS open_tickets
        FROM public.master_partners mp
        LEFT JOIN public.subscription_plans sp ON sp.code = mp.plan_code
        LEFT JOIN public.school_storage_usage su ON su.school_id = mp.id
        WHERE mp.deleted_at IS NULL
        ORDER BY mp.schools_count_reported DESC, mrr_inr DESC, mp.company_name ASC
        LIMIT 30
    ) ts;

    RETURN jsonb_build_object(
        'kpis', v_kpis,
        'monthly_trends', v_growth,
        'subscription_lifecycle', v_churn_summary,
        'revenue_by_plan', v_rev_by_plan,
        'mrr_movement', v_mrr_movement,
        'cohort_conversion', v_cohorts,
        'feature_adoption', v_feature_adoption,
        'payment_failures', v_payment_failures,
        'storage_top_schools', v_storage_top,
        'top_schools_by_usage', v_top_partners
    );
END;
$function$;

CREATE OR REPLACE FUNCTION public.fn_platform_get_school_detail(p_school_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
AS $function$
DECLARE
    v_school JSONB;
    v_partner JSONB;
    v_sub JSONB;
    v_usage JSONB;
    v_features JSONB;
    v_config JSONB;
    v_tickets JSONB;
    v_access_history JSONB;
    v_agreements JSONB;
    v_data_mgmt JSONB;
    v_invitations JSONB;
    v_invoices JSONB;
    v_payments JSONB;
    v_sub_events JSONB;
    v_audit_logs JSONB;
    v_dpdp_summary JSONB;
    v_onboarding JSONB;
    v_domains JSONB;
    v_telemetry JSONB;
    v_students_cnt INT := 0;
    v_teachers_cnt INT := 0;
    v_parents_cnt INT := 0;
    v_staff_cnt INT := 0;
    v_has_admin_active BOOLEAN := FALSE;
    v_has_domain BOOLEAN := FALSE;
    v_has_agreements BOOLEAN := FALSE;
    v_has_active_plan BOOLEAN := FALSE;
    v_has_users BOOLEAN := FALSE;
    v_health_score INT := 0;
    v_school_rec RECORD;
    v_partner_rec RECORD;
BEGIN
    SELECT * INTO v_school_rec FROM public.schools WHERE id = p_school_id AND deleted_at IS NULL;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('found', FALSE);
    END IF;
    SELECT * INTO v_partner_rec FROM public.master_partners WHERE id = p_school_id AND deleted_at IS NULL;

    v_partner := CASE WHEN FOUND THEN row_to_json(v_partner_rec)::jsonb ELSE '{}'::jsonb END;
    v_school := row_to_json(v_school_rec)::jsonb || CASE WHEN FOUND THEN jsonb_build_object(
        'partner_code', v_partner_rec.partner_code,
        'company_name', v_partner_rec.company_name,
        'legal_name', v_partner_rec.legal_name,
        'gst_number', v_partner_rec.gst_number,
        'region', v_partner_rec.region,
        'country', v_partner_rec.country,
        'website', v_partner_rec.website,
        'primary_domain', v_partner_rec.primary_domain,
        'api_endpoint_url', v_partner_rec.api_endpoint_url,
        'api_key_prefix', v_partner_rec.api_key_prefix,
        'max_schools_quota', v_partner_rec.max_schools_quota,
        'max_students_quota', v_partner_rec.max_students_quota,
        'revenue_share_pct', v_partner_rec.revenue_share_pct,
        'monthly_base_fee', v_partner_rec.monthly_base_fee,
        'schools_count_reported', v_partner_rec.schools_count_reported,
        'students_count_reported', v_partner_rec.students_count_reported,
        'active_users_reported', v_partner_rec.active_users_reported,
        'health_score', v_partner_rec.health_score,
        'last_heartbeat_at', v_partner_rec.last_heartbeat_at
    ) ELSE '{}'::jsonb END;

    SELECT jsonb_build_object(
        'subscription', row_to_json(ss),
        'plan', row_to_json(sp)
    ) INTO v_sub
    FROM public.school_subscriptions ss
    LEFT JOIN public.subscription_plans sp ON sp.id = ss.plan_id OR sp.code = ss.plan_code
    WHERE ss.school_id = p_school_id;

    v_students_cnt := COALESCE(v_partner_rec.students_count_reported, 0);
    v_teachers_cnt := COALESCE(v_partner_rec.schools_count_reported, 0);
    v_parents_cnt := COALESCE(v_partner_rec.max_schools_quota, 25);
    v_staff_cnt := COALESCE(v_partner_rec.active_users_reported, 0);

    SELECT jsonb_build_object(
        'students', v_students_cnt,
        'teachers', v_teachers_cnt,
        'schools_managed', v_teachers_cnt,
        'max_schools_quota', v_parents_cnt,
        'parents', v_parents_cnt,
        'staff', v_staff_cnt,
        'storage', COALESCE((SELECT row_to_json(su)::jsonb FROM public.school_storage_usage su WHERE su.school_id = p_school_id), jsonb_build_object('file_storage_mb', 0, 'db_size_mb', 0, 'quota_mb', 25600)),
        'daily_metrics', COALESCE((
            SELECT jsonb_agg(row_to_json(m) ORDER BY m.metric_date DESC)
            FROM (SELECT * FROM public.school_usage_metrics WHERE school_id = p_school_id ORDER BY metric_date DESC LIMIT 30) m
        ), '[]'::jsonb)
    ) INTO v_usage;

    SELECT COALESCE((
        SELECT jsonb_agg(row_to_json(d) ORDER BY d.is_primary DESC, d.created_at DESC)
        FROM (SELECT * FROM public.school_domains WHERE school_id = p_school_id) d
    ), '[]'::jsonb) INTO v_domains;

    SELECT COALESCE((
        SELECT jsonb_agg(row_to_json(tl) ORDER BY tl.created_at DESC)
        FROM (SELECT * FROM public.partner_telemetry_logs WHERE partner_id = p_school_id ORDER BY created_at DESC LIMIT 20) tl
    ), '[]'::jsonb) INTO v_telemetry;

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'feature_key', sf.feature_key,
        'feature_name', sf.feature_name,
        'category', sf.category,
        'value_type', sf.value_type,
        'plan_enabled', COALESCE(spf.is_enabled, FALSE),
        'plan_limit', spf.limit_value,
        'override_enabled', sfo.is_enabled,
        'override_limit', sfo.limit_override,
        'is_overridden', (sfo.id IS NOT NULL),
        'effective_enabled', COALESCE(sfo.is_enabled, spf.is_enabled, FALSE),
        'effective_limit', COALESCE(sfo.limit_override, spf.limit_value, sf.default_limit),
        'override_reason', sfo.reason,
        'override_expires_at', sfo.expires_at
    ) ORDER BY sf.display_order), '[]'::jsonb)
    INTO v_features
    FROM public.subscription_features sf
    LEFT JOIN public.school_subscriptions ss ON ss.school_id = p_school_id
    LEFT JOIN public.subscription_plan_features spf ON spf.plan_id = ss.plan_id AND spf.feature_key = sf.feature_key
    LEFT JOIN public.school_feature_overrides sfo ON sfo.school_id = p_school_id AND sfo.feature_key = sf.feature_key
        AND (sfo.expires_at IS NULL OR sfo.expires_at > NOW());

    SELECT COALESCE((SELECT row_to_json(sc)::jsonb FROM public.system_configurations sc WHERE sc.school_id = p_school_id LIMIT 1), '{}'::jsonb) INTO v_config;

    SELECT COALESCE((
        SELECT jsonb_agg(row_to_json(t) ORDER BY t.created_at DESC)
        FROM (SELECT id, ticket_code, subject, category, priority, status, escalation_level, created_at, updated_at FROM public.it_support_tickets WHERE school_id = p_school_id ORDER BY created_at DESC LIMIT 50) t
    ), '[]'::jsonb) INTO v_tickets;

    SELECT COALESCE((
        SELECT jsonb_agg(jsonb_build_object(
            'id', ssess.id,
            'session_code', ssess.session_code,
            'actor_name', pu.full_name,
            'actor_email', pu.email,
            'reason', ssess.reason,
            'status', ssess.status,
            'started_at', ssess.started_at,
            'expires_at', ssess.expires_at,
            'ended_at', ssess.ended_at
        ) ORDER BY ssess.created_at DESC)
        FROM public.support_sessions ssess
        JOIN public.platform_users pu ON pu.id = ssess.platform_user_id
        WHERE ssess.school_id = p_school_id
        LIMIT 30
    ), '[]'::jsonb) INTO v_access_history;

    SELECT COALESCE((
        SELECT jsonb_agg(jsonb_build_object(
            'agreement_id', sa.id,
            'agreement_code', sa.code,
            'title', sa.title,
            'agreement_type', sa.agreement_type,
            'is_mandatory', sa.is_mandatory,
            'version_id', av.id,
            'current_version', av.version_number,
            'accepted', (aa.id IS NOT NULL),
            'accepted_at', aa.accepted_at,
            'accepted_by_name', aa.accepted_by_name,
            'accepted_by_email', aa.accepted_by_email,
            'accepted_by_role', aa.accepted_by_role,
            'ip_address', aa.ip_address
        ) ORDER BY sa.is_mandatory DESC, sa.title)
        FROM public.school_agreements sa
        LEFT JOIN public.agreement_versions av ON av.agreement_id = sa.id AND av.is_current = TRUE
        LEFT JOIN public.agreement_acceptances aa ON aa.school_id = p_school_id AND aa.agreement_id = sa.id AND aa.version_id = av.id
        WHERE sa.status = 'active'
    ), '[]'::jsonb) INTO v_agreements;

    SELECT jsonb_build_object(
        'storage', COALESCE((SELECT row_to_json(su)::jsonb FROM public.school_storage_usage su WHERE su.school_id = p_school_id), '{}'::jsonb),
        'backups', COALESCE((SELECT jsonb_agg(row_to_json(b)) FROM (SELECT * FROM public.backup_records WHERE school_id = p_school_id OR scope = 'full_platform' ORDER BY created_at DESC LIMIT 15) b), '[]'::jsonb),
        'deletion_requests', COALESCE((SELECT jsonb_agg(row_to_json(dr)) FROM (SELECT * FROM public.data_deletion_requests WHERE school_id = p_school_id ORDER BY created_at DESC LIMIT 15) dr), '[]'::jsonb),
        'access_requests', COALESCE((SELECT jsonb_agg(row_to_json(ar)) FROM (SELECT * FROM public.data_access_requests WHERE school_id = p_school_id ORDER BY created_at DESC LIMIT 15) ar), '[]'::jsonb)
    ) INTO v_data_mgmt;

    SELECT COALESCE((
        SELECT jsonb_agg(row_to_json(inv) ORDER BY inv.created_at DESC)
        FROM (SELECT id, email, full_name, phone, role_name, status, expires_at, accepted_at, created_at FROM public.school_admin_invitations WHERE school_id = p_school_id LIMIT 20) inv
    ), '[]'::jsonb) INTO v_invitations;

    SELECT COALESCE((
        SELECT jsonb_agg(row_to_json(si) ORDER BY si.created_at DESC)
        FROM (SELECT * FROM public.subscription_invoices WHERE school_id = p_school_id LIMIT 30) si
    ), '[]'::jsonb) INTO v_invoices;

    SELECT COALESCE((
        SELECT jsonb_agg(row_to_json(spay) ORDER BY spay.created_at DESC)
        FROM (SELECT * FROM public.subscription_payments WHERE school_id = p_school_id LIMIT 30) spay
    ), '[]'::jsonb) INTO v_payments;

    SELECT COALESCE((
        SELECT jsonb_agg(row_to_json(se) ORDER BY se.created_at DESC)
        FROM (SELECT * FROM public.subscription_events WHERE school_id = p_school_id ORDER BY created_at DESC LIMIT 25) se
    ), '[]'::jsonb) INTO v_sub_events;

    SELECT COALESCE((
        SELECT jsonb_agg(row_to_json(al) ORDER BY al.created_at DESC)
        FROM (
            SELECT id, user_email AS actor_email, event_type, module, action, resource, status, created_at
            FROM public.audit_logs
            WHERE school_id = p_school_id
            ORDER BY created_at DESC
            LIMIT 30
        ) al
    ), '[]'::jsonb) INTO v_audit_logs;

    SELECT jsonb_build_object(
        'open_dsar', (SELECT COUNT(*) FROM public.data_access_requests WHERE school_id = p_school_id AND status NOT IN ('completed', 'rejected')),
        'overdue_dsar', (SELECT COUNT(*) FROM public.data_access_requests WHERE school_id = p_school_id AND status NOT IN ('completed', 'rejected') AND due_at < NOW()),
        'mandatory_signed', (
            SELECT COUNT(DISTINCT sa.id) FROM public.school_agreements sa
            JOIN public.agreement_versions av ON av.agreement_id = sa.id AND av.is_current = TRUE
            JOIN public.agreement_acceptances aa ON aa.school_id = p_school_id AND aa.agreement_id = sa.id AND aa.version_id = av.id
            WHERE sa.is_mandatory = TRUE AND sa.status = 'active'
        ),
        'mandatory_total', (SELECT COUNT(*) FROM public.school_agreements WHERE is_mandatory = TRUE AND status = 'active')
    ) INTO v_dpdp_summary;

    v_has_domain := jsonb_array_length(v_domains) > 0 OR NULLIF(TRIM(COALESCE(v_school_rec.custom_domain, '')), '') IS NOT NULL;
    v_has_admin_active := COALESCE(v_partner_rec.status, '') IN ('active', 'trial') OR EXISTS (
        SELECT 1 FROM public.school_admin_invitations inv WHERE inv.school_id = p_school_id AND inv.status = 'accepted'
    );
    v_has_agreements := NOT EXISTS (
        SELECT 1 FROM public.school_agreements sa
        JOIN public.agreement_versions av ON av.agreement_id = sa.id AND av.is_current = TRUE
        WHERE sa.is_mandatory = TRUE AND sa.status = 'active'
          AND NOT EXISTS (SELECT 1 FROM public.agreement_acceptances aa WHERE aa.school_id = p_school_id AND aa.agreement_id = sa.id AND aa.version_id = av.id)
    );
    v_has_active_plan := LOWER(COALESCE(v_school_rec.subscription_status, '')) IN ('active', 'trial');
    v_has_users := (v_teachers_cnt + v_students_cnt) > 0;

    v_health_score := COALESCE(v_partner_rec.health_score, (
        (CASE WHEN v_has_active_plan THEN 30 ELSE 0 END)
        + (CASE WHEN v_has_admin_active THEN 25 ELSE 10 END)
        + (CASE WHEN v_has_agreements THEN 20 ELSE 10 END)
        + (CASE WHEN v_has_users THEN 15 ELSE 5 END)
        + (CASE WHEN v_has_domain THEN 10 ELSE 0 END)
    ));

    v_onboarding := jsonb_build_object(
        'health_score', LEAST(100, v_health_score),
        'domain_configured', v_has_domain,
        'admin_activated', v_has_admin_active,
        'mandatory_agreements_signed', v_has_agreements,
        'plan_active', v_has_active_plan,
        'users_seeded', v_has_users
    );

    RETURN jsonb_build_object(
        'found', TRUE,
        'school', v_school,
        'partner', v_partner,
        'domains', v_domains,
        'telemetry_logs', v_telemetry,
        'subscription_bundle', COALESCE(v_sub, '{}'::jsonb),
        'usage', v_usage,
        'features', v_features,
        'configuration', v_config,
        'tickets', v_tickets,
        'access_history', v_access_history,
        'agreements', v_agreements,
        'data_management', v_data_mgmt,
        'invitations', v_invitations,
        'invoices', v_invoices,
        'payments', v_payments,
        'subscription_events', v_sub_events,
        'audit_logs', v_audit_logs,
        'dpdp_summary', v_dpdp_summary,
        'onboarding_summary', v_onboarding
    );
END;
$function$;

-- 9. Sync status & profile updates cleanly back to master_partners
CREATE OR REPLACE FUNCTION public.fn_platform_update_school_status(
    p_school_id uuid,
    p_action text,
    p_reason text,
    p_actor_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
AS $function$
DECLARE
    v_prev_status TEXT;
    v_new_status TEXT;
    v_profile_id UUID;
BEGIN
    SELECT id INTO v_profile_id FROM public.profiles WHERE id = p_actor_id OR user_id = p_actor_id::text LIMIT 1;
    SELECT COALESCE(subscription_status, 'active') INTO v_prev_status
    FROM public.schools WHERE id = p_school_id AND deleted_at IS NULL;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Partner not found');
    END IF;

    IF LOWER(p_action) = 'suspend' THEN
        IF NULLIF(TRIM(p_reason), '') IS NULL THEN
            RETURN jsonb_build_object('success', FALSE, 'error', 'Suspension reason is mandatory');
        END IF;
        v_new_status := 'suspended';
        UPDATE public.schools
        SET subscription_status = 'suspended',
            suspended_at = NOW(),
            suspended_reason = TRIM(p_reason),
            suspended_by = p_actor_id,
            updated_at = NOW(),
            updated_by = v_profile_id
        WHERE id = p_school_id;
        UPDATE public.master_partners
        SET status = 'suspended',
            suspension_reason = TRIM(p_reason),
            updated_at = NOW()
        WHERE id = p_school_id;
    ELSIF LOWER(p_action) IN ('activate', 'reactivate') THEN
        v_new_status := 'active';
        UPDATE public.schools
        SET subscription_status = 'active',
            suspended_at = NULL,
            suspended_reason = NULL,
            suspended_by = NULL,
            activated_at = COALESCE(activated_at, NOW()),
            updated_at = NOW(),
            updated_by = v_profile_id
        WHERE id = p_school_id;
        UPDATE public.master_partners
        SET status = 'active',
            suspension_reason = NULL,
            updated_at = NOW()
        WHERE id = p_school_id;
    ELSE
        RETURN jsonb_build_object('success', FALSE, 'error', 'Invalid action. Use activate, suspend, or reactivate.');
    END IF;

    UPDATE public.school_subscriptions
    SET status = v_new_status, updated_at = NOW(), updated_by = p_actor_id
    WHERE school_id = p_school_id;

    UPDATE public.partner_subscriptions
    SET status = v_new_status, updated_at = NOW()
    WHERE partner_id = p_school_id;

    INSERT INTO public.subscription_events (school_id, event_type, previous_status, new_status, actor_id, reason)
    VALUES (p_school_id, LOWER(p_action), v_prev_status, v_new_status, p_actor_id, p_reason);

    RETURN jsonb_build_object('success', TRUE, 'previous_status', v_prev_status, 'new_status', v_new_status);
END;
$function$;

CREATE OR REPLACE FUNCTION public.fn_platform_update_school_profile(
    p_school_id uuid,
    p_name text DEFAULT NULL::text,
    p_school_email text DEFAULT NULL::text,
    p_phone text DEFAULT NULL::text,
    p_address text DEFAULT NULL::text,
    p_board text DEFAULT NULL::text,
    p_custom_domain text DEFAULT NULL::text,
    p_owner_name text DEFAULT NULL::text,
    p_owner_email text DEFAULT NULL::text,
    p_branding jsonb DEFAULT NULL::jsonb,
    p_academic_config jsonb DEFAULT NULL::jsonb,
    p_module_toggles jsonb DEFAULT NULL::jsonb,
    p_actor_id uuid DEFAULT NULL::uuid
)
RETURNS jsonb
LANGUAGE plpgsql
AS $function$
DECLARE
    v_profile_id UUID;
BEGIN
    SELECT id INTO v_profile_id FROM public.profiles WHERE id = p_actor_id OR user_id = p_actor_id::text LIMIT 1;
    IF NOT EXISTS (SELECT 1 FROM public.schools WHERE id = p_school_id AND deleted_at IS NULL) THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Partner not found');
    END IF;

    UPDATE public.schools
    SET name = COALESCE(NULLIF(TRIM(p_name), ''), name),
        school_email = COALESCE(NULLIF(TRIM(p_school_email), ''), school_email),
        phone = COALESCE(p_phone, phone),
        address = COALESCE(p_address, address),
        board = COALESCE(NULLIF(TRIM(p_board), ''), board),
        custom_domain = COALESCE(p_custom_domain, custom_domain),
        owner_name = COALESCE(NULLIF(TRIM(p_owner_name), ''), owner_name),
        owner_email = COALESCE(NULLIF(TRIM(p_owner_email), ''), owner_email),
        branding = COALESCE(p_branding, branding),
        academic_config = COALESCE(p_academic_config, academic_config),
        module_toggles = COALESCE(p_module_toggles, module_toggles),
        updated_by = v_profile_id,
        updated_at = NOW()
    WHERE id = p_school_id;

    UPDATE public.master_partners
    SET company_name = COALESCE(NULLIF(TRIM(p_name), ''), company_name),
        owner_email = COALESCE(NULLIF(TRIM(COALESCE(p_owner_email, p_school_email)), ''), owner_email),
        owner_phone = COALESCE(p_phone, owner_phone),
        owner_name = COALESCE(NULLIF(TRIM(p_owner_name), ''), owner_name),
        region = COALESCE(NULLIF(TRIM(p_board), ''), region),
        primary_domain = COALESCE(p_custom_domain, primary_domain),
        branding_json = COALESCE(p_branding, branding_json),
        max_schools_quota = COALESCE(NULLIF((p_academic_config->>'max_schools_quota'), '')::int, max_schools_quota),
        max_students_quota = COALESCE(NULLIF((p_academic_config->>'max_students_quota'), '')::int, max_students_quota),
        revenue_share_pct = COALESCE(NULLIF((p_academic_config->>'revenue_share_pct'), '')::numeric, revenue_share_pct),
        legal_name = COALESCE(NULLIF(TRIM(p_academic_config->>'legal_name'), ''), legal_name),
        gst_number = COALESCE(NULLIF(TRIM(p_academic_config->>'gst_number'), ''), gst_number),
        updated_at = NOW()
    WHERE id = p_school_id;

    RETURN jsonb_build_object('success', TRUE, 'school_id', p_school_id, 'partner_id', p_school_id);
END;
$function$;
