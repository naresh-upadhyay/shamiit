-- Migration 060: Stored Procedures & N+1 Batching for Master FastAPI Endpoints
-- Eliminates multi-query sequential round-trips and loop N+1 calls while keeping
-- 100% identical JSON response shapes.

-- 1. Website CMS Admin Overview (replaces 17 sequential queries with 1 DB call)
CREATE OR REPLACE FUNCTION public.fn_website_admin_overview()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_pages JSONB;
    v_settings JSONB;
    v_products JSONB;
    v_services JSONB;
    v_industries JSONB;
    v_portfolio JSONB;
    v_faqs JSONB;
    v_redirects JSONB;
    v_enquiries JSONB;
    v_bookings JSONB;
    v_jobs_summary JSONB;
    v_blogs JSONB;
    v_comments_summary JSONB;
    v_legal_docs JSONB;
    v_testimonials JSONB;
    v_shop_items JSONB;
    v_shop_orders JSONB;
BEGIN
    SELECT COALESCE(jsonb_agg(to_jsonb(t)), '[]'::jsonb) INTO v_pages
    FROM (SELECT * FROM public.website_pages ORDER BY sort_order ASC) t;

    SELECT COALESCE(jsonb_agg(to_jsonb(t)), '[]'::jsonb) INTO v_settings
    FROM (SELECT * FROM public.website_settings ORDER BY setting_key ASC) t;

    SELECT COALESCE(jsonb_agg(to_jsonb(t)), '[]'::jsonb) INTO v_products
    FROM (SELECT * FROM public.website_products ORDER BY sort_order ASC) t;

    SELECT COALESCE(jsonb_agg(to_jsonb(t)), '[]'::jsonb) INTO v_services
    FROM (SELECT * FROM public.website_services ORDER BY sort_order ASC) t;

    SELECT COALESCE(jsonb_agg(to_jsonb(t)), '[]'::jsonb) INTO v_industries
    FROM (SELECT * FROM public.website_industries ORDER BY sort_order ASC) t;

    SELECT COALESCE(jsonb_agg(to_jsonb(t)), '[]'::jsonb) INTO v_portfolio
    FROM (SELECT * FROM public.website_portfolio ORDER BY sort_order ASC) t;

    SELECT COALESCE(jsonb_agg(to_jsonb(t)), '[]'::jsonb) INTO v_faqs
    FROM (SELECT * FROM public.website_faqs ORDER BY sort_order ASC) t;

    SELECT COALESCE(jsonb_agg(to_jsonb(t)), '[]'::jsonb) INTO v_redirects
    FROM (SELECT * FROM public.website_redirects ORDER BY created_at DESC) t;

    SELECT COALESCE(jsonb_agg(to_jsonb(t)), '[]'::jsonb) INTO v_enquiries
    FROM (SELECT * FROM public.website_project_enquiries ORDER BY created_at DESC LIMIT 100) t;

    SELECT COALESCE(jsonb_agg(to_jsonb(t)), '[]'::jsonb) INTO v_bookings
    FROM (SELECT * FROM public.website_meeting_bookings ORDER BY booking_date DESC, created_at DESC LIMIT 100) t;

    SELECT jsonb_build_object(
        'active_public_jobs', COUNT(*) FILTER (WHERE is_deleted = FALSE AND is_public = TRUE AND publishing_status = 'Active'),
        'total_jobs', COUNT(*) FILTER (WHERE is_deleted = FALSE)
    ) INTO v_jobs_summary
    FROM public.recruitment_jobs;

    SELECT COALESCE(jsonb_agg(to_jsonb(t)), '[]'::jsonb) INTO v_blogs
    FROM (
        SELECT b.id::text, b.post_key, b.slug, b.legacy_path, b.title, b.subtitle,
               b.category, b.author_name, b.author_role, b.author_bio,
               b.published_label, b.published_at, b.updated_at, b.read_time,
               b.excerpt, b.content_md, b.tags, b.cover_image_url,
               b.seo_title, b.seo_description, b.canonical_url, b.focus_keyword,
               b.allow_comments, b.moderation_mode, b.view_count,
               b.last_indexed_ping_at, b.last_indexed_status,
               b.is_featured, b.is_published, b.sort_order,
               COALESCE(cs.comment_count, 0)::int AS comment_count,
               COALESCE(cs.pending_comments_count, 0)::int AS pending_comments_count
        FROM public.website_blog_posts b
        LEFT JOIN (
            SELECT post_id,
                   COUNT(*) FILTER (WHERE deleted_at IS NULL)::int AS comment_count,
                   COUNT(*) FILTER (WHERE status = 'pending' AND deleted_at IS NULL)::int AS pending_comments_count
            FROM public.website_blog_comments
            GROUP BY post_id
        ) cs ON cs.post_id = b.id
        ORDER BY b.sort_order ASC, b.published_at DESC
    ) t;

    SELECT jsonb_build_object(
        'total_comments', COUNT(*) FILTER (WHERE deleted_at IS NULL)::int,
        'approved_comments', COUNT(*) FILTER (WHERE status = 'approved' AND deleted_at IS NULL)::int,
        'pending_comments', COUNT(*) FILTER (WHERE status = 'pending' AND deleted_at IS NULL)::int,
        'flagged_comments', COUNT(*) FILTER (WHERE status IN ('spam', 'hidden', 'rejected') AND deleted_at IS NULL)::int,
        'staff_replies', COUNT(*) FILTER (WHERE is_staff_reply = TRUE AND deleted_at IS NULL)::int
    ) INTO v_comments_summary
    FROM public.website_blog_comments;

    SELECT COALESCE(jsonb_agg(to_jsonb(t)), '[]'::jsonb) INTO v_legal_docs
    FROM (
        SELECT doc_key, slug, badge, title, subtitle, effective_date, content_md,
               seo_title, seo_description, is_published, sort_order
        FROM public.website_legal_docs
        ORDER BY sort_order ASC
    ) t;

    SELECT COALESCE(jsonb_agg(to_jsonb(t)), '[]'::jsonb) INTO v_testimonials
    FROM (SELECT * FROM public.website_testimonials ORDER BY sort_order ASC) t;

    SELECT COALESCE(jsonb_agg(to_jsonb(t)), '[]'::jsonb) INTO v_shop_items
    FROM (SELECT * FROM public.website_shop_items ORDER BY sort_order ASC) t;

    SELECT COALESCE(jsonb_agg(to_jsonb(t)), '[]'::jsonb) INTO v_shop_orders
    FROM (SELECT * FROM public.website_cart_orders ORDER BY created_at DESC LIMIT 100) t;

    RETURN jsonb_build_object(
        'pages', v_pages,
        'settings', v_settings,
        'products', v_products,
        'services', v_services,
        'industries', v_industries,
        'portfolio', v_portfolio,
        'faqs', v_faqs,
        'redirects', v_redirects,
        'project_enquiries', v_enquiries,
        'meeting_bookings', v_bookings,
        'blogs', v_blogs,
        'blog_comments_summary', COALESCE(v_comments_summary, jsonb_build_object(
            'total_comments', 0, 'approved_comments', 0, 'pending_comments', 0, 'flagged_comments', 0, 'staff_replies', 0
        )),
        'legal_docs', v_legal_docs,
        'testimonials', v_testimonials,
        'shop_items', v_shop_items,
        'shop_orders', v_shop_orders,
        'careers_summary', COALESCE(v_jobs_summary, jsonb_build_object('active_public_jobs', 0, 'total_jobs', 0))
    );
END;
$$;

-- 2. Contact Admin Lookups (replaces 8 sequential queries with 1 DB call)
CREATE OR REPLACE FUNCTION public.fn_contact_get_admin_lookups(p_institute_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_statuses JSONB := '[]'::jsonb;
    v_priorities JSONB := '[]'::jsonb;
    v_categories JSONB := '[]'::jsonb;
    v_channels JSONB := '[]'::jsonb;
    v_assign_modes JSONB := '[]'::jsonb;
    v_departments JSONB := '[]'::jsonb;
    v_campuses JSONB := '[]'::jsonb;
    v_staff JSONB := '[]'::jsonb;
BEGIN
    SELECT COALESCE(public.fn_get_lookup_by_code(p_institute_id, 'CONTACT_STATUS', FALSE)->'values', '[]'::jsonb) INTO v_statuses;
    SELECT COALESCE(public.fn_get_lookup_by_code(p_institute_id, 'CONTACT_PRIORITY', FALSE)->'values', '[]'::jsonb) INTO v_priorities;
    SELECT COALESCE(public.fn_get_lookup_by_code(p_institute_id, 'CONTACT_ENQUIRY_CATEGORY', FALSE)->'values', '[]'::jsonb) INTO v_categories;
    SELECT COALESCE(public.fn_get_lookup_by_code(p_institute_id, 'CONTACT_SOURCE_CHANNEL', FALSE)->'values', '[]'::jsonb) INTO v_channels;
    SELECT COALESCE(public.fn_get_lookup_by_code(p_institute_id, 'CONTACT_ASSIGN_MODE', FALSE)->'values', '[]'::jsonb) INTO v_assign_modes;
    SELECT COALESCE(public.fn_get_standard_departments(p_institute_id)->'data', '[]'::jsonb) INTO v_departments;

    SELECT COALESCE(jsonb_agg(to_jsonb(c)), '[]'::jsonb) INTO v_campuses
    FROM (
        SELECT id::text, name, code, city, state, status, metadata
        FROM public.campuses
        WHERE (p_institute_id IS NULL OR institute_id = p_institute_id)
          AND deleted_at IS NULL
        ORDER BY created_at ASC
    ) c;

    SELECT COALESCE(jsonb_agg(to_jsonb(s)), '[]'::jsonb) INTO v_staff
    FROM (
        SELECT id::text, full_name, email, role, avatar_url
        FROM public.profiles
        WHERE (p_institute_id IS NULL OR institute_id = p_institute_id)
          AND LOWER(role) IN ('super_admin', 'admin', 'director', 'principal', 'staff', 'accountant', 'hr', 'teacher')
          AND COALESCE(status, 'Active') IN ('Active', 'ACTIVE', 'active')
        ORDER BY full_name ASC
    ) s;

    RETURN jsonb_build_object(
        'statuses', v_statuses,
        'priorities', v_priorities,
        'categories', v_categories,
        'channels', v_channels,
        'assign_modes', v_assign_modes,
        'departments', v_departments,
        'campuses', v_campuses,
        'staff', v_staff
    );
END;
$$;

-- 3. Recruitment KPI Stats (replaces 6 sequential queries with 1 DB call)
CREATE OR REPLACE FUNCTION public.fn_recruitment_get_stats(p_institute_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_active_positions INT := 0;
    v_total_applicants INT := 0;
    v_new_apps_week INT := 0;
    v_scheduled_interviews INT := 0;
    v_avg_hire_days INT := 0;
    v_stages JSONB := '{}'::jsonb;
BEGIN
    SELECT COUNT(*)::int INTO v_active_positions
    FROM public.recruitment_jobs
    WHERE institute_id = p_institute_id AND publishing_status = 'Active' AND is_deleted = FALSE;

    SELECT
        COUNT(*)::int,
        COUNT(*) FILTER (WHERE applied_date >= NOW() - INTERVAL '7 days')::int,
        COALESCE(ROUND(AVG(DATE_PART('day', updated_at - applied_date)) FILTER (WHERE current_stage = 'Hired')), 0)::int
    INTO v_total_applicants, v_new_apps_week, v_avg_hire_days
    FROM public.recruitment_applications
    WHERE institute_id = p_institute_id AND is_deleted = FALSE;

    SELECT COALESCE(jsonb_object_agg(current_stage, cnt), '{}'::jsonb) INTO v_stages
    FROM (
        SELECT current_stage, COUNT(*)::int AS cnt
        FROM public.recruitment_applications
        WHERE institute_id = p_institute_id AND is_deleted = FALSE AND current_stage IS NOT NULL
        GROUP BY current_stage
    ) s;

    SELECT COUNT(*)::int INTO v_scheduled_interviews
    FROM public.recruitment_interviews
    WHERE institute_id = p_institute_id AND status = 'Scheduled' AND is_deleted = FALSE;

    RETURN jsonb_build_object(
        'active_positions', v_active_positions,
        'total_applicants', v_total_applicants,
        'new_applications_this_week', v_new_apps_week,
        'applied', COALESCE((v_stages->>'Applied')::int, 0),
        'screening', COALESCE((v_stages->>'Screening')::int, 0),
        'shortlisted', COALESCE((v_stages->>'Shortlisted')::int, 0),
        'assessment', COALESCE((v_stages->>'Assessment')::int, 0),
        'interviews', COALESCE((v_stages->>'Interview')::int, 0),
        'scheduled_interviews', v_scheduled_interviews,
        'selected', COALESCE((v_stages->>'Selected')::int, 0),
        'offers_pending', COALESCE((v_stages->>'Offer')::int, 0),
        'hired', COALESCE((v_stages->>'Hired')::int, 0),
        'avg_time_to_hire_days', v_avg_hire_days
    );
END;
$$;

-- 4. Platform Bulk Action Tickets (replaces loop SP N+1 with 1 atomic DB call)
CREATE OR REPLACE FUNCTION public.fn_platform_bulk_action_tickets(
    p_ticket_ids UUID[],
    p_action TEXT,
    p_actor_id UUID,
    p_status TEXT DEFAULT NULL,
    p_priority TEXT DEFAULT NULL,
    p_assigned_to_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
AS $$
DECLARE
    v_tid UUID;
    v_res JSONB;
    v_results JSONB := '[]'::jsonb;
BEGIN
    FOREACH v_tid IN ARRAY p_ticket_ids LOOP
        IF p_action = 'delete' THEN
            v_res := COALESCE(public.fn_platform_delete_ticket(v_tid, p_actor_id), '{}'::jsonb);
        ELSIF p_action = 'status' THEN
            v_res := COALESCE(public.fn_platform_update_ticket_full(v_tid, p_status, NULL, NULL, NULL, FALSE, NULL, NULL, NULL, p_actor_id), '{}'::jsonb);
        ELSIF p_action = 'priority' THEN
            v_res := COALESCE(public.fn_platform_update_ticket_full(v_tid, NULL, p_priority, NULL, NULL, FALSE, NULL, NULL, NULL, p_actor_id), '{}'::jsonb);
        ELSE
            v_res := COALESCE(public.fn_platform_update_ticket_full(v_tid, NULL, NULL, NULL, p_assigned_to_id, (p_assigned_to_id IS NULL), NULL, NULL, NULL, p_actor_id), '{}'::jsonb);
        END IF;
        v_results := v_results || jsonb_build_array(jsonb_build_object('ticket_id', v_tid::text) || v_res);
    END LOOP;
    RETURN jsonb_build_object('results', v_results, 'processed', COALESCE(array_length(p_ticket_ids, 1), 0));
END;
$$;

-- 5. Platform Bulk Action Invoices (replaces loop N+1 with 1 atomic DB call)
CREATE OR REPLACE FUNCTION public.fn_platform_bulk_action_invoices(
    p_invoice_ids UUID[],
    p_action TEXT,
    p_actor_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql
AS $$
DECLARE
    v_iid UUID;
    v_res JSONB;
    v_results JSONB := '[]'::jsonb;
    v_st TEXT;
BEGIN
    FOREACH v_iid IN ARRAY p_invoice_ids LOOP
        IF p_action IN ('mark_paid', 'void') THEN
            v_st := CASE WHEN p_action = 'mark_paid' THEN 'paid' ELSE 'void' END;
            v_res := COALESCE(public.fn_platform_update_invoice_status(v_iid, v_st, 'Bulk ' || v_st), '{}'::jsonb);
        ELSIF p_action = 'remind' THEN
            v_res := COALESCE(public.fn_platform_send_invoice_dunning_reminder(v_iid, p_actor_id), '{}'::jsonb);
        ELSE
            DELETE FROM public.subscription_invoices WHERE id = v_iid;
            DELETE FROM public.partner_invoices WHERE id = v_iid;
            v_res := jsonb_build_object('success', TRUE);
        END IF;
        v_results := v_results || jsonb_build_array(jsonb_build_object('invoice_id', v_iid::text) || v_res);
    END LOOP;
    RETURN jsonb_build_object('results', v_results, 'processed', COALESCE(array_length(p_invoice_ids, 1), 0));
END;
$$;

-- 6. Platform Bulk Action Domains HTTPS Flag (replaces looped UPDATEs with 1 statement)
CREATE OR REPLACE FUNCTION public.fn_platform_bulk_set_domains_https(
    p_domain_ids UUID[],
    p_enforce_https BOOLEAN
)
RETURNS JSONB
LANGUAGE plpgsql
AS $$
DECLARE
    v_updated_inst INT := 0;
    v_updated_part INT := 0;
BEGIN
    UPDATE public.institute_domains
    SET enforce_https = p_enforce_https, updated_at = NOW()
    WHERE id = ANY(p_domain_ids);
    GET DIAGNOSTICS v_updated_inst = ROW_COUNT;

    UPDATE public.partner_domains
    SET enforce_https = p_enforce_https
    WHERE id = ANY(p_domain_ids);
    GET DIAGNOSTICS v_updated_part = ROW_COUNT;

    RETURN jsonb_build_object(
        'success', TRUE,
        'institute_domains_updated', v_updated_inst,
        'partner_domains_updated', v_updated_part
    );
END;
$$;
