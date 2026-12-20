-- 041_platform_global_search_sp.sql
-- Global cross-platform entity search stored function for the SHAMIIT Top Header Command Search.

CREATE OR REPLACE FUNCTION public.fn_platform_global_search(
    p_query TEXT,
    p_limit INT DEFAULT 5,
    p_scoped_institute_ids UUID[] DEFAULT NULL,
    p_all_institutes_scope BOOLEAN DEFAULT TRUE
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
AS $$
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
            COALESCE(sp.code, '') || ' • ' || UPPER(COALESCE(sp.plan_type, 'erp')) || ' • ₹' || COALESCE(sp.price_per_month::text, '0') || '/mo' AS subtitle,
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
$$;
