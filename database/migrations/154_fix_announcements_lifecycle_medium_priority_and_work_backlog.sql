-- ============================================================================
-- Migration 154: Fix Announcements Lifecycle (Scheduled Auto-Publish & Expiry),
--                Priority Medium Consistency, Plain-Text Summaries, and
--                Work Backlog Epic Child Counting & Link Parity
-- ============================================================================

-- 1. Relax CHECK constraints on platform_announcements so 'medium' and 'expired' are valid
ALTER TABLE public.platform_announcements
    DROP CONSTRAINT IF EXISTS platform_announcements_priority_check;

ALTER TABLE public.platform_announcements
    ADD CONSTRAINT platform_announcements_priority_check
    CHECK (LOWER(priority) = ANY (ARRAY['low', 'normal', 'medium', 'high', 'urgent']));

ALTER TABLE public.platform_announcements
    DROP CONSTRAINT IF EXISTS platform_announcements_status_check;

ALTER TABLE public.platform_announcements
    ADD CONSTRAINT platform_announcements_status_check
    CHECK (LOWER(status) = ANY (ARRAY['draft', 'scheduled', 'published', 'expired', 'archived']));

-- Normalize existing 'normal' announcements and lookup values to 'medium' / 'Medium'
UPDATE public.platform_announcements
SET priority = 'medium', updated_at = NOW()
WHERE LOWER(priority) = 'normal';

DO $$
DECLARE
    v_prio_key_id UUID;
BEGIN
    SELECT id INTO v_prio_key_id
    FROM public.platform_lookup_keys
    WHERE UPPER(key_code) = 'ANNOUNCEMENT_PRIORITY'
      AND deleted_at IS NULL
    LIMIT 1;

    IF v_prio_key_id IS NOT NULL THEN
        IF EXISTS (
            SELECT 1 FROM public.platform_lookup_values
            WHERE lookup_key_id = v_prio_key_id AND LOWER(value_code) = 'medium' AND deleted_at IS NULL
        ) THEN
            UPDATE public.platform_lookup_values
            SET deleted_at = NOW(), status = 'INACTIVE', updated_at = NOW()
            WHERE lookup_key_id = v_prio_key_id AND LOWER(value_code) = 'normal' AND deleted_at IS NULL;
        ELSE
            UPDATE public.platform_lookup_values
            SET value_code = 'medium',
                value_name = 'Medium',
                description = COALESCE(NULLIF(description, ''), 'Medium priority announcement'),
                updated_at = NOW()
            WHERE lookup_key_id = v_prio_key_id
              AND LOWER(value_code) = 'normal'
              AND deleted_at IS NULL;
        END IF;
    END IF;
END $$;

-- 2. Markdown -> plain text helper (for clean summaries on cards & SEO snippets)
CREATE OR REPLACE FUNCTION public.fn_strip_markdown_plain(p_text TEXT)
RETURNS TEXT
LANGUAGE plpgsql
IMMUTABLE
AS $$
DECLARE
    v_out TEXT := COALESCE(p_text, '');
BEGIN
    IF BTRIM(v_out) = '' THEN
        RETURN '';
    END IF;
    -- Images ![alt](url) -> alt
    v_out := REGEXP_REPLACE(v_out, '!\[([^\]]*)\]\([^)]+\)', '\1', 'g');
    -- Links [label](url) -> label
    v_out := REGEXP_REPLACE(v_out, '\[([^\]]+)\]\([^)]+\)', '\1', 'g');
    -- Code fences ```...``` -> inner text
    v_out := REGEXP_REPLACE(v_out, '```[a-zA-Z0-9_-]*\s*', '', 'g');
    -- Headings / blockquotes / list markers at line start
    v_out := REGEXP_REPLACE(v_out, '(^|\n)\s{0,3}(#{1,6}\s+|>\s+|[-*+]\s+|\d+\.\s+)', '\1', 'g');
    -- Inline formatting (**bold**, __bold__, *italic*, _italic_, ~~strike~~, `code`)
    v_out := REGEXP_REPLACE(v_out, '\*\*([^*]+)\*\*', '\1', 'g');
    v_out := REGEXP_REPLACE(v_out, '__([^_]+)__', '\1', 'g');
    v_out := REGEXP_REPLACE(v_out, '~~([^~]+)~~', '\1', 'g');
    v_out := REGEXP_REPLACE(v_out, '`([^`]+)`', '\1', 'g');
    v_out := REGEXP_REPLACE(v_out, '(^|[\s(])\*([^*\n]+)\*([\s.,;:!?)]|$)', '\1\2\3', 'g');
    v_out := REGEXP_REPLACE(v_out, '(^|[\s(])_([^_\n]+)_([\s.,;:!?)]|$)', '\1\2\3', 'g');
    -- Fallback stray tokens
    v_out := REPLACE(REPLACE(v_out, '**', ''), '~~', '');
    v_out := REGEXP_REPLACE(v_out, '\s+', ' ', 'g');
    RETURN BTRIM(v_out);
END;
$$;

-- 3. Lifecycle Sync SP: auto-publish due scheduled announcements & auto-expire lapsed announcements
CREATE OR REPLACE FUNCTION public.fn_platform_sync_announcement_lifecycle()
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_pub_ids TEXT[] := ARRAY[]::TEXT[];
    v_pub_public_ids TEXT[] := ARRAY[]::TEXT[];
    v_exp_ids TEXT[] := ARRAY[]::TEXT[];
    v_exp_public_ids TEXT[] := ARRAY[]::TEXT[];
BEGIN
    WITH pub AS (
        UPDATE public.platform_announcements
        SET status = 'published',
            published_at = COALESCE(published_at, scheduled_at, NOW()),
            updated_at = NOW()
        WHERE LOWER(status) = 'scheduled'
          AND scheduled_at IS NOT NULL
          AND scheduled_at <= NOW()
          AND (expires_at IS NULL OR expires_at > NOW())
        RETURNING id::text AS id, is_public
    )
    SELECT
        COALESCE(array_agg(id), ARRAY[]::TEXT[]),
        COALESCE(array_agg(id) FILTER (WHERE is_public = TRUE), ARRAY[]::TEXT[])
    INTO v_pub_ids, v_pub_public_ids
    FROM pub;

    WITH exp AS (
        UPDATE public.platform_announcements
        SET status = 'expired',
            updated_at = NOW()
        WHERE LOWER(status) IN ('scheduled', 'published')
          AND expires_at IS NOT NULL
          AND expires_at <= NOW()
        RETURNING id::text AS id, is_public
    )
    SELECT
        COALESCE(array_agg(id), ARRAY[]::TEXT[]),
        COALESCE(array_agg(id) FILTER (WHERE is_public = TRUE), ARRAY[]::TEXT[])
    INTO v_exp_ids, v_exp_public_ids
    FROM exp;

    -- Also sync tenant notifications table if rows use category='announcement'
    IF to_regclass('public.notifications') IS NOT NULL THEN
        UPDATE public.notifications
        SET status = 'Published',
            metadata = COALESCE(metadata, '{}'::jsonb) || jsonb_build_object(
                'published_at', COALESCE(NULLIF(metadata ->> 'published_at', ''), NULLIF(metadata ->> 'scheduled_at', ''), NOW()::text)
            ),
            updated_at = NOW()
        WHERE category = 'announcement'
          AND LOWER(COALESCE(status, '')) = 'scheduled'
          AND NULLIF(metadata ->> 'scheduled_at', '') IS NOT NULL
          AND (metadata ->> 'scheduled_at')::timestamptz <= NOW()
          AND (NULLIF(metadata ->> 'expires_at', '') IS NULL OR (metadata ->> 'expires_at')::timestamptz > NOW());

        UPDATE public.notifications
        SET status = 'Expired',
            updated_at = NOW()
        WHERE category = 'announcement'
          AND LOWER(COALESCE(status, '')) IN ('scheduled', 'published')
          AND NULLIF(metadata ->> 'expires_at', '') IS NOT NULL
          AND (metadata ->> 'expires_at')::timestamptz <= NOW();
    END IF;

    RETURN jsonb_build_object(
        'published_count', COALESCE(array_length(v_pub_ids, 1), 0),
        'expired_count', COALESCE(array_length(v_exp_ids, 1), 0),
        'published_ids', to_jsonb(v_pub_ids),
        'published_public_ids', to_jsonb(v_pub_public_ids),
        'expired_public_ids', to_jsonb(v_exp_public_ids),
        'changed_public', (
            COALESCE(array_length(v_pub_public_ids, 1), 0) > 0
            OR COALESCE(array_length(v_exp_public_ids, 1), 0) > 0
        )
    );
END;
$$;

-- Run initial lifecycle sync immediately on migration apply
SELECT public.fn_platform_sync_announcement_lifecycle();

-- 4. Upgrade fn_platform_compat_announcements_stats with dynamic effective status parity
CREATE OR REPLACE FUNCTION public.fn_platform_compat_announcements_stats()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_tot INT := 0;
    v_pub INT := 0;
    v_dft INT := 0;
    v_sch INT := 0;
    v_exp INT := 0;
    v_public INT := 0;
    v_subs INT := 0;
    v_emails_sent INT := 0;
BEGIN
    WITH eff AS (
        SELECT
            a.is_public,
            CASE
                WHEN a.expires_at IS NOT NULL AND a.expires_at <= NOW() AND LOWER(a.status) NOT IN ('draft', 'archived') THEN 'expired'
                WHEN LOWER(a.status) = 'scheduled' AND a.scheduled_at IS NOT NULL AND a.scheduled_at <= NOW() THEN 'published'
                ELSE LOWER(a.status)
            END AS eff_status
        FROM public.platform_announcements a
    )
    SELECT
        COUNT(*),
        COUNT(*) FILTER (WHERE eff_status = 'published'),
        COUNT(*) FILTER (WHERE eff_status = 'draft'),
        COUNT(*) FILTER (WHERE eff_status = 'scheduled'),
        COUNT(*) FILTER (WHERE eff_status IN ('expired', 'archived')),
        COUNT(*) FILTER (WHERE is_public = TRUE AND eff_status = 'published')
    INTO v_tot, v_pub, v_dft, v_sch, v_exp, v_public
    FROM eff;

    SELECT
        COUNT(*) FILTER (WHERE LOWER(status) = 'subscribed'),
        COALESCE(SUM(emails_sent_count), 0)::int
    INTO v_subs, v_emails_sent
    FROM public.website_newsletter_subscribers;

    RETURN jsonb_build_object(
        'total', v_tot,
        'published', v_pub,
        'scheduled', v_sch,
        'draft', v_dft,
        'expired', v_exp,
        'public_live', v_public,
        'active_subscribers', v_subs,
        'emails_sent', v_emails_sent,
        'audience_breakdown', jsonb_build_object(
            'All Partners', GREATEST(v_tot - v_public, 0),
            'Public Website', v_public,
            'Email Subscribers', v_subs
        )
    );
END;
$$;

-- 5. Upgrade fn_platform_list_announcements with effective status + medium/normal parity
CREATE OR REPLACE FUNCTION public.fn_platform_list_announcements(
    p_search TEXT DEFAULT NULL,
    p_category TEXT DEFAULT NULL,
    p_priority TEXT DEFAULT NULL,
    p_status TEXT DEFAULT NULL,
    p_page INTEGER DEFAULT 1,
    p_page_size INTEGER DEFAULT 20,
    p_sort_by TEXT DEFAULT 'created_at',
    p_sort_dir TEXT DEFAULT 'DESC',
    p_is_public BOOLEAN DEFAULT NULL,
    p_division TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_sb TEXT := COALESCE(NULLIF(LOWER(TRIM(COALESCE(p_sort_by, ''))), ''), 'created_at');
    v_sd TEXT := CASE WHEN UPPER(TRIM(COALESCE(p_sort_dir, 'DESC'))) = 'ASC' THEN 'ASC' ELSE 'DESC' END;
    v_cats TEXT[] := public.fn_normalize_announcement_categories(p_category);
    v_div TEXT := LOWER(NULLIF(BTRIM(COALESCE(p_division, '')), ''));
    v_prio TEXT := LOWER(NULLIF(BTRIM(COALESCE(p_priority, '')), ''));
    v_st TEXT := LOWER(NULLIF(BTRIM(COALESCE(p_status, '')), ''));
    v_total INT := 0;
    v_items JSONB;
BEGIN
    IF v_div IN ('all', 'all divisions', 'all_divisions', 'all_shamiit_products', 'all shamiit products') THEN v_div := NULL; END IF;
    IF v_prio IN ('all', 'all priority', 'all priorities', '') THEN v_prio := NULL; END IF;
    IF v_st IN ('all', 'all status', 'all statuses', '') THEN v_st := NULL; END IF;

    WITH base AS (
        SELECT
            a.*,
            CASE
                WHEN a.expires_at IS NOT NULL AND a.expires_at <= NOW() AND LOWER(a.status) NOT IN ('draft', 'archived') THEN 'expired'
                WHEN LOWER(a.status) = 'scheduled' AND a.scheduled_at IS NOT NULL AND a.scheduled_at <= NOW() THEN 'published'
                ELSE LOWER(a.status)
            END AS eff_status,
            CASE WHEN LOWER(a.priority) = 'normal' THEN 'medium' ELSE LOWER(a.priority) END AS eff_priority,
            CASE
                WHEN LOWER(a.status) = 'scheduled' AND a.scheduled_at IS NOT NULL AND a.scheduled_at <= NOW()
                THEN COALESCE(a.published_at, a.scheduled_at)
                ELSE a.published_at
            END AS eff_published_at
        FROM public.platform_announcements a
    )
    SELECT COUNT(*) INTO v_total
    FROM base a
    WHERE (p_search IS NULL OR BTRIM(p_search) = '' OR a.title ILIKE '%' || BTRIM(p_search) || '%' OR a.body ILIKE '%' || BTRIM(p_search) || '%' OR COALESCE(a.summary, '') ILIKE '%' || BTRIM(p_search) || '%')
      AND (v_cats IS NULL OR LOWER(a.category) = ANY(v_cats))
      AND (v_prio IS NULL OR (
          CASE WHEN v_prio IN ('medium', 'normal') THEN a.eff_priority IN ('medium', 'normal')
               ELSE a.eff_priority = v_prio
          END
      ))
      AND (v_st IS NULL OR a.eff_status = v_st)
      AND (p_is_public IS NULL OR a.is_public = p_is_public)
      AND (v_div IS NULL OR COALESCE(a.division_tags, '["corporate"]'::jsonb) @> jsonb_build_array(v_div));

    WITH base AS (
        SELECT
            a.*,
            CASE
                WHEN a.expires_at IS NOT NULL AND a.expires_at <= NOW() AND LOWER(a.status) NOT IN ('draft', 'archived') THEN 'expired'
                WHEN LOWER(a.status) = 'scheduled' AND a.scheduled_at IS NOT NULL AND a.scheduled_at <= NOW() THEN 'published'
                ELSE LOWER(a.status)
            END AS eff_status,
            CASE WHEN LOWER(a.priority) = 'normal' THEN 'medium' ELSE LOWER(a.priority) END AS eff_priority,
            CASE
                WHEN LOWER(a.status) = 'scheduled' AND a.scheduled_at IS NOT NULL AND a.scheduled_at <= NOW()
                THEN COALESCE(a.published_at, a.scheduled_at)
                ELSE a.published_at
            END AS eff_published_at
        FROM public.platform_announcements a
    )
    SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb)
    INTO v_items
    FROM (
        SELECT
            a.id, a.title, a.body, a.category,
            a.eff_priority AS priority,
            a.eff_status AS status,
            a.target_scope, a.target_institute_ids, a.scheduled_at,
            a.eff_published_at AS published_at,
            a.expires_at, a.created_by, a.created_at, a.updated_at,
            a.is_public, a.slug, a.summary, a.cover_image_url, a.cta_label, a.cta_url,
            a.is_pinned, a.notify_subscribers, a.metadata, a.is_featured, a.division_tags,
            a.video_url, a.attachments, a.seo_title, a.seo_description, a.seo_keywords,
            pu.full_name AS author_name,
            COALESCE(a.metadata -> 'audience', CASE WHEN a.is_public THEN '["public"]'::jsonb ELSE jsonb_build_array(a.target_scope) END) AS audience_list
        FROM base a
        LEFT JOIN public.platform_users pu ON pu.id = a.created_by
        WHERE (p_search IS NULL OR BTRIM(p_search) = '' OR a.title ILIKE '%' || BTRIM(p_search) || '%' OR a.body ILIKE '%' || BTRIM(p_search) || '%' OR COALESCE(a.summary, '') ILIKE '%' || BTRIM(p_search) || '%')
          AND (v_cats IS NULL OR LOWER(a.category) = ANY(v_cats))
          AND (v_prio IS NULL OR (
              CASE WHEN v_prio IN ('medium', 'normal') THEN a.eff_priority IN ('medium', 'normal')
                   ELSE a.eff_priority = v_prio
              END
          ))
          AND (v_st IS NULL OR a.eff_status = v_st)
          AND (p_is_public IS NULL OR a.is_public = p_is_public)
          AND (v_div IS NULL OR COALESCE(a.division_tags, '["corporate"]'::jsonb) @> jsonb_build_array(v_div))
        ORDER BY
            a.is_featured DESC,
            a.is_pinned DESC,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'title' THEN LOWER(COALESCE(a.title, '')) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'title' THEN LOWER(COALESCE(a.title, '')) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'category' THEN LOWER(COALESCE(a.category, '')) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'category' THEN LOWER(COALESCE(a.category, '')) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'priority' THEN a.eff_priority END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'priority' THEN a.eff_priority END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'status' THEN a.eff_status END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'status' THEN a.eff_status END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'target_scope' THEN LOWER(COALESCE(a.target_scope, '')) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'target_scope' THEN LOWER(COALESCE(a.target_scope, '')) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'created_at' THEN a.created_at END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'created_at' THEN a.created_at END DESC NULLS LAST,
            a.created_at DESC
        LIMIT GREATEST(COALESCE(p_page_size, 20), 1)
        OFFSET GREATEST(COALESCE(p_page, 1) - 1, 0) * GREATEST(COALESCE(p_page_size, 20), 1)
    ) t;

    RETURN jsonb_build_object(
        'items', v_items,
        'total', v_total,
        'page', p_page,
        'page_size', p_page_size
    );
END;
$$;

-- 6. Upgrade fn_platform_upsert_announcement_ext: preserve 'medium', auto-strip Markdown for summary, honor status & expiry
CREATE OR REPLACE FUNCTION public.fn_platform_upsert_announcement_ext(
    p_id UUID DEFAULT NULL,
    p_title TEXT DEFAULT NULL,
    p_body TEXT DEFAULT NULL,
    p_category TEXT DEFAULT 'company_news',
    p_priority TEXT DEFAULT 'medium',
    p_status TEXT DEFAULT 'published',
    p_target_scope TEXT DEFAULT 'all_institutes',
    p_target_institute_ids UUID[] DEFAULT ARRAY[]::uuid[],
    p_scheduled_at TIMESTAMPTZ DEFAULT NULL,
    p_expires_at TIMESTAMPTZ DEFAULT NULL,
    p_actor_id UUID DEFAULT NULL,
    p_is_public BOOLEAN DEFAULT FALSE,
    p_slug TEXT DEFAULT NULL,
    p_summary TEXT DEFAULT NULL,
    p_cover_image_url TEXT DEFAULT NULL,
    p_cta_label TEXT DEFAULT 'Read More',
    p_cta_url TEXT DEFAULT NULL,
    p_is_pinned BOOLEAN DEFAULT FALSE,
    p_notify_subscribers BOOLEAN DEFAULT TRUE,
    p_metadata JSONB DEFAULT '{}'::jsonb,
    p_is_featured BOOLEAN DEFAULT FALSE,
    p_division_tags JSONB DEFAULT '["corporate"]'::jsonb,
    p_video_url TEXT DEFAULT NULL,
    p_attachments JSONB DEFAULT '[]'::jsonb,
    p_seo_title TEXT DEFAULT NULL,
    p_seo_description TEXT DEFAULT NULL,
    p_seo_keywords TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_id UUID := COALESCE(p_id, gen_random_uuid());
    v_eff_public BOOLEAN := COALESCE(p_is_public, FALSE)
        OR LOWER(COALESCE(p_target_scope, '')) IN ('public', 'public_website');
    v_slug TEXT;
    v_summary TEXT;
    v_cat TEXT := LOWER(REGEXP_REPLACE(COALESCE(NULLIF(BTRIM(p_category), ''), 'company_news'), '[- ]+', '_', 'g'));
    v_prio TEXT := CASE
        WHEN LOWER(TRIM(COALESCE(p_priority, ''))) = 'normal' THEN 'medium'
        WHEN LOWER(TRIM(COALESCE(p_priority, ''))) IN ('low', 'medium', 'high', 'urgent') THEN LOWER(TRIM(p_priority))
        ELSE NULL
    END;
    v_status TEXT := CASE
        WHEN LOWER(TRIM(COALESCE(p_status, ''))) IN ('draft', 'scheduled', 'published', 'expired', 'archived') THEN LOWER(TRIM(p_status))
        ELSE NULL
    END;
    v_divs JSONB := CASE
        WHEN p_division_tags IS NULL OR jsonb_typeof(p_division_tags) <> 'array' OR jsonb_array_length(p_division_tags) = 0
        THEN '["corporate"]'::jsonb
        ELSE p_division_tags
    END;
    v_atts JSONB := CASE
        WHEN p_attachments IS NULL OR jsonb_typeof(p_attachments) <> 'array'
        THEN '[]'::jsonb
        ELSE p_attachments
    END;
    v_row public.platform_announcements%ROWTYPE;
BEGIN
    IF p_id IS NOT NULL THEN
        SELECT * INTO v_row FROM public.platform_announcements WHERE id = p_id FOR UPDATE;
        IF NOT FOUND THEN
            RETURN jsonb_build_object('success', FALSE, 'error', 'Announcement not found');
        END IF;

        v_status := COALESCE(v_status, LOWER(v_row.status));
        IF p_expires_at IS NOT NULL AND p_expires_at <= NOW() AND v_status NOT IN ('draft', 'archived') THEN
            v_status := 'expired';
        ELSIF v_status = 'scheduled' AND COALESCE(p_scheduled_at, v_row.scheduled_at) IS NOT NULL
              AND COALESCE(p_scheduled_at, v_row.scheduled_at) <= NOW() - INTERVAL '5 seconds' THEN
            v_status := 'published';
        END IF;

        v_slug := NULLIF(BTRIM(COALESCE(p_slug, v_row.slug, '')), '');
        IF (v_slug IS NULL OR v_slug = '') AND v_eff_public THEN
            v_slug := public.fn_platform_slugify_announcement(COALESCE(NULLIF(BTRIM(p_title), ''), v_row.title), p_id);
        ELSIF v_slug IS NOT NULL THEN
            v_slug := LOWER(REGEXP_REPLACE(BTRIM(v_slug), '[^a-zA-Z0-9-]+', '-', 'g'));
            v_slug := BTRIM(v_slug, '-');
            IF EXISTS (SELECT 1 FROM public.platform_announcements WHERE LOWER(slug) = LOWER(v_slug) AND id <> p_id) THEN
                v_slug := public.fn_platform_slugify_announcement(v_slug, p_id);
            END IF;
        END IF;

        v_summary := CASE
            WHEN p_summary IS NOT NULL AND BTRIM(p_summary) <> '' THEN public.fn_strip_markdown_plain(BTRIM(p_summary))
            WHEN p_body IS NOT NULL AND BTRIM(p_body) <> '' THEN LEFT(public.fn_strip_markdown_plain(p_body), 240)
            WHEN v_row.summary IS NOT NULL AND BTRIM(v_row.summary) <> '' THEN public.fn_strip_markdown_plain(v_row.summary)
            ELSE LEFT(public.fn_strip_markdown_plain(v_row.body), 240)
        END;

        UPDATE public.platform_announcements
        SET title = COALESCE(NULLIF(BTRIM(p_title), ''), title),
            body = COALESCE(NULLIF(BTRIM(p_body), ''), body),
            category = COALESCE(NULLIF(v_cat, ''), category),
            priority = COALESCE(v_prio, CASE WHEN LOWER(priority) = 'normal' THEN 'medium' ELSE priority END),
            status = v_status,
            target_scope = COALESCE(NULLIF(LOWER(BTRIM(p_target_scope)), ''), target_scope),
            target_institute_ids = COALESCE(p_target_institute_ids, target_institute_ids),
            scheduled_at = COALESCE(p_scheduled_at, scheduled_at),
            expires_at = p_expires_at,
            published_at = CASE
                WHEN v_status = 'published' AND published_at IS NULL THEN COALESCE(p_scheduled_at, scheduled_at, NOW())
                ELSE published_at
            END,
            is_public = COALESCE(p_is_public, is_public) OR LOWER(COALESCE(p_target_scope, target_scope)) IN ('public', 'public_website'),
            slug = COALESCE(v_slug, slug),
            summary = v_summary,
            cover_image_url = CASE WHEN p_cover_image_url IS NULL THEN cover_image_url ELSE NULLIF(BTRIM(p_cover_image_url), '') END,
            cta_label = COALESCE(NULLIF(BTRIM(p_cta_label), ''), cta_label, 'Read More'),
            cta_url = CASE WHEN p_cta_url IS NULL THEN cta_url ELSE NULLIF(BTRIM(p_cta_url), '') END,
            is_pinned = COALESCE(p_is_pinned, is_pinned),
            is_featured = COALESCE(p_is_featured, is_featured),
            division_tags = CASE WHEN p_division_tags IS NULL THEN division_tags ELSE v_divs END,
            video_url = CASE WHEN p_video_url IS NULL THEN video_url ELSE NULLIF(BTRIM(p_video_url), '') END,
            attachments = CASE WHEN p_attachments IS NULL THEN attachments ELSE v_atts END,
            seo_title = CASE WHEN p_seo_title IS NULL THEN seo_title ELSE NULLIF(BTRIM(p_seo_title), '') END,
            seo_description = CASE WHEN p_seo_description IS NULL THEN seo_description ELSE NULLIF(BTRIM(p_seo_description), '') END,
            seo_keywords = CASE WHEN p_seo_keywords IS NULL THEN seo_keywords ELSE NULLIF(BTRIM(p_seo_keywords), '') END,
            notify_subscribers = COALESCE(p_notify_subscribers, notify_subscribers),
            metadata = COALESCE(metadata, '{}'::jsonb) || COALESCE(p_metadata, '{}'::jsonb),
            updated_at = NOW()
        WHERE id = p_id
        RETURNING * INTO v_row;
    ELSE
        IF NULLIF(BTRIM(p_title), '') IS NULL OR NULLIF(BTRIM(p_body), '') IS NULL THEN
            RETURN jsonb_build_object('success', FALSE, 'error', 'Title and body are required');
        END IF;

        v_status := COALESCE(v_status, 'published');
        IF p_expires_at IS NOT NULL AND p_expires_at <= NOW() AND v_status NOT IN ('draft', 'archived') THEN
            v_status := 'expired';
        ELSIF v_status = 'scheduled' AND p_scheduled_at IS NOT NULL AND p_scheduled_at <= NOW() - INTERVAL '5 seconds' THEN
            v_status := 'published';
        END IF;

        v_slug := NULLIF(BTRIM(COALESCE(p_slug, '')), '');
        IF v_slug IS NOT NULL THEN
            v_slug := LOWER(REGEXP_REPLACE(v_slug, '[^a-zA-Z0-9-]+', '-', 'g'));
            v_slug := BTRIM(v_slug, '-');
            IF EXISTS (SELECT 1 FROM public.platform_announcements WHERE LOWER(slug) = LOWER(v_slug)) THEN
                v_slug := public.fn_platform_slugify_announcement(v_slug, NULL);
            END IF;
        ELSIF v_eff_public THEN
            v_slug := public.fn_platform_slugify_announcement(p_title, NULL);
        END IF;

        v_summary := CASE
            WHEN p_summary IS NOT NULL AND BTRIM(p_summary) <> '' THEN public.fn_strip_markdown_plain(BTRIM(p_summary))
            ELSE LEFT(public.fn_strip_markdown_plain(p_body), 240)
        END;

        INSERT INTO public.platform_announcements (
            id, title, body, category, priority, status, target_scope, target_institute_ids,
            scheduled_at, published_at, expires_at, created_by,
            is_public, slug, summary, cover_image_url, cta_label, cta_url,
            is_pinned, is_featured, division_tags, video_url, attachments,
            seo_title, seo_description, seo_keywords, notify_subscribers, metadata
        )
        VALUES (
            v_id, BTRIM(p_title), BTRIM(p_body),
            COALESCE(NULLIF(v_cat, ''), 'company_news'),
            COALESCE(v_prio, 'medium'),
            v_status,
            COALESCE(NULLIF(LOWER(BTRIM(p_target_scope)), ''), CASE WHEN v_eff_public THEN 'public' ELSE 'all_institutes' END),
            COALESCE(p_target_institute_ids, ARRAY[]::uuid[]),
            p_scheduled_at,
            CASE WHEN v_status = 'published' THEN COALESCE(p_scheduled_at, NOW()) ELSE NULL END,
            p_expires_at,
            p_actor_id,
            v_eff_public,
            v_slug,
            v_summary,
            NULLIF(BTRIM(COALESCE(p_cover_image_url, '')), ''),
            COALESCE(NULLIF(BTRIM(p_cta_label), ''), 'Read More'),
            NULLIF(BTRIM(COALESCE(p_cta_url, '')), ''),
            COALESCE(p_is_pinned, FALSE),
            COALESCE(p_is_featured, FALSE),
            v_divs,
            NULLIF(BTRIM(COALESCE(p_video_url, '')), ''),
            v_atts,
            NULLIF(BTRIM(COALESCE(p_seo_title, '')), ''),
            NULLIF(BTRIM(COALESCE(p_seo_description, '')), ''),
            NULLIF(BTRIM(COALESCE(p_seo_keywords, '')), ''),
            COALESCE(p_notify_subscribers, TRUE),
            COALESCE(p_metadata, '{}'::jsonb)
        )
        RETURNING * INTO v_row;
    END IF;

    RETURN jsonb_build_object(
        'success', TRUE,
        'id', v_row.id::text,
        'slug', v_row.slug,
        'is_public', v_row.is_public,
        'is_featured', COALESCE(v_row.is_featured, FALSE),
        'division_tags', COALESCE(v_row.division_tags, '["corporate"]'::jsonb),
        'status', v_row.status,
        'priority', v_row.priority,
        'notify_subscribers', v_row.notify_subscribers,
        'data', to_jsonb(v_row)
    );
END;
$$;

-- 7. Upgrade fn_public_list_announcements & fn_public_get_announcement_by_slug:
--    strip markdown in summary, normalize 'all_shamiit_products' division, consistent most_recent sorting
CREATE OR REPLACE FUNCTION public.fn_public_list_announcements(
    p_category TEXT DEFAULT NULL,
    p_search TEXT DEFAULT NULL,
    p_month TEXT DEFAULT NULL,
    p_sort TEXT DEFAULT 'most_recent',
    p_page INTEGER DEFAULT 1,
    p_page_size INTEGER DEFAULT 10,
    p_division TEXT DEFAULT NULL,
    p_featured_only BOOLEAN DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_cats TEXT[] := public.fn_normalize_announcement_categories(p_category);
    v_div TEXT := LOWER(NULLIF(BTRIM(COALESCE(p_division, '')), ''));
    v_search TEXT := NULLIF(BTRIM(COALESCE(p_search, '')), '');
    v_month TEXT := NULLIF(BTRIM(COALESCE(p_month, '')), '');
    v_sort TEXT := LOWER(COALESCE(NULLIF(BTRIM(COALESCE(p_sort, '')), ''), 'most_recent'));
    v_total INT := 0;
    v_items JSONB := '[]'::jsonb;
    v_featured JSONB := '[]'::jsonb;
    v_archives JSONB := '[]'::jsonb;
    v_cat_counts JSONB := '{}'::jsonb;
    v_div_counts JSONB := '{}'::jsonb;
    v_avail_cats JSONB := '[]'::jsonb;
    v_avail_divs JSONB := '[]'::jsonb;
BEGIN
    IF v_div IN ('all', 'all_divisions', 'all_shamiit_products', 'all shamiit products', 'all products') THEN
        v_div := NULL;
    END IF;

    SELECT COUNT(*) INTO v_total
    FROM public.platform_announcements a
    WHERE a.is_public = TRUE
      AND (
          LOWER(a.status) = 'published'
          OR (LOWER(a.status) = 'scheduled' AND a.scheduled_at IS NOT NULL AND a.scheduled_at <= NOW())
      )
      AND (a.expires_at IS NULL OR a.expires_at > NOW())
      AND (v_cats IS NULL OR LOWER(a.category) = ANY(v_cats))
      AND (v_div IS NULL OR COALESCE(a.division_tags, '["corporate"]'::jsonb) @> jsonb_build_array(v_div))
      AND (p_featured_only IS NULL OR a.is_featured = p_featured_only)
      AND (v_search IS NULL OR a.title ILIKE '%' || v_search || '%' OR COALESCE(a.summary, '') ILIKE '%' || v_search || '%' OR a.body ILIKE '%' || v_search || '%')
      AND (v_month IS NULL OR TO_CHAR(COALESCE(a.published_at, a.scheduled_at, a.created_at) AT TIME ZONE 'UTC', 'YYYY-MM') = v_month);

    SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb)
    INTO v_items
    FROM (
        SELECT
            a.id::text AS id,
            COALESCE(NULLIF(a.slug, ''), a.id::text) AS slug,
            a.title,
            COALESCE(
                NULLIF(BTRIM(public.fn_strip_markdown_plain(a.summary)), ''),
                LEFT(public.fn_strip_markdown_plain(a.body), 220)
            ) AS summary,
            a.body,
            a.category,
            CASE WHEN LOWER(a.priority) = 'normal' THEN 'medium' ELSE LOWER(a.priority) END AS priority,
            a.cover_image_url,
            a.video_url,
            COALESCE(a.attachments, '[]'::jsonb) AS attachments,
            COALESCE(a.division_tags, '["corporate"]'::jsonb) AS division_tags,
            COALESCE(NULLIF(BTRIM(a.cta_label), ''), 'Read More') AS cta_label,
            a.cta_url,
            a.is_pinned,
            a.is_featured,
            a.seo_title,
            a.seo_description,
            a.seo_keywords,
            COALESCE(a.published_at, a.scheduled_at, a.created_at) AS published_at,
            a.created_at,
            a.updated_at,
            COALESCE(pu.full_name, 'SHAMIIT Editorial Desk') AS author_name
        FROM public.platform_announcements a
        LEFT JOIN public.platform_users pu ON pu.id = a.created_by
        WHERE a.is_public = TRUE
          AND (
              LOWER(a.status) = 'published'
              OR (LOWER(a.status) = 'scheduled' AND a.scheduled_at IS NOT NULL AND a.scheduled_at <= NOW())
          )
          AND (a.expires_at IS NULL OR a.expires_at > NOW())
          AND (v_cats IS NULL OR LOWER(a.category) = ANY(v_cats))
          AND (v_div IS NULL OR COALESCE(a.division_tags, '["corporate"]'::jsonb) @> jsonb_build_array(v_div))
          AND (p_featured_only IS NULL OR a.is_featured = p_featured_only)
          AND (v_search IS NULL OR a.title ILIKE '%' || v_search || '%' OR COALESCE(a.summary, '') ILIKE '%' || v_search || '%' OR a.body ILIKE '%' || v_search || '%')
          AND (v_month IS NULL OR TO_CHAR(COALESCE(a.published_at, a.scheduled_at, a.created_at) AT TIME ZONE 'UTC', 'YYYY-MM') = v_month)
        ORDER BY
            CASE WHEN v_sort = 'oldest' THEN 0 ELSE (CASE WHEN a.is_pinned THEN 1 ELSE 0 END) END DESC,
            CASE WHEN v_sort = 'priority' THEN
                CASE LOWER(a.priority) WHEN 'urgent' THEN 1 WHEN 'high' THEN 2 WHEN 'medium' THEN 3 WHEN 'normal' THEN 3 ELSE 4 END
            END ASC NULLS LAST,
            CASE WHEN v_sort = 'oldest' THEN COALESCE(a.published_at, a.scheduled_at, a.created_at) END ASC NULLS LAST,
            COALESCE(a.published_at, a.scheduled_at, a.created_at) DESC
        LIMIT GREATEST(COALESCE(p_page_size, 10), 1)
        OFFSET GREATEST(COALESCE(p_page, 1) - 1, 0) * GREATEST(COALESCE(p_page_size, 10), 1)
    ) t;

    SELECT COALESCE(jsonb_agg(row_to_json(ft)), '[]'::jsonb)
    INTO v_featured
    FROM (
        SELECT
            a.id::text AS id,
            COALESCE(NULLIF(a.slug, ''), a.id::text) AS slug,
            a.title,
            COALESCE(
                NULLIF(BTRIM(public.fn_strip_markdown_plain(a.summary)), ''),
                LEFT(public.fn_strip_markdown_plain(a.body), 180)
            ) AS summary,
            a.category,
            a.cover_image_url,
            a.video_url,
            COALESCE(a.division_tags, '["corporate"]'::jsonb) AS division_tags,
            a.is_pinned,
            a.is_featured,
            COALESCE(a.published_at, a.scheduled_at, a.created_at) AS published_at
        FROM public.platform_announcements a
        WHERE a.is_public = TRUE
          AND a.is_featured = TRUE
          AND (LOWER(a.status) = 'published' OR (LOWER(a.status) = 'scheduled' AND a.scheduled_at IS NOT NULL AND a.scheduled_at <= NOW()))
          AND (a.expires_at IS NULL OR a.expires_at > NOW())
        ORDER BY a.is_pinned DESC, COALESCE(a.published_at, a.scheduled_at, a.created_at) DESC
        LIMIT 4
    ) ft;

    SELECT COALESCE(jsonb_agg(row_to_json(arch)), '[]'::jsonb)
    INTO v_archives
    FROM (
        SELECT
            TO_CHAR(COALESCE(a.published_at, a.scheduled_at, a.created_at) AT TIME ZONE 'UTC', 'YYYY-MM') AS month_key,
            TO_CHAR(COALESCE(a.published_at, a.scheduled_at, a.created_at) AT TIME ZONE 'UTC', 'FMMonth YYYY') AS month_label,
            COUNT(*)::int AS count
        FROM public.platform_announcements a
        WHERE a.is_public = TRUE
          AND (LOWER(a.status) = 'published' OR (LOWER(a.status) = 'scheduled' AND a.scheduled_at IS NOT NULL AND a.scheduled_at <= NOW()))
          AND (a.expires_at IS NULL OR a.expires_at > NOW())
        GROUP BY 1, 2
        ORDER BY 1 DESC
        LIMIT 24
    ) arch;

    SELECT COALESCE(jsonb_object_agg(cat_key, cnt), '{}'::jsonb)
    INTO v_cat_counts
    FROM (
        SELECT LOWER(COALESCE(a.category, 'company_news')) AS cat_key, COUNT(*)::int AS cnt
        FROM public.platform_announcements a
        WHERE a.is_public = TRUE
          AND (LOWER(a.status) = 'published' OR (LOWER(a.status) = 'scheduled' AND a.scheduled_at IS NOT NULL AND a.scheduled_at <= NOW()))
          AND (a.expires_at IS NULL OR a.expires_at > NOW())
        GROUP BY 1
    ) cs;

    SELECT COALESCE(jsonb_object_agg(div_key, cnt), '{}'::jsonb)
    INTO v_div_counts
    FROM (
        SELECT LOWER(d.val) AS div_key, COUNT(*)::int AS cnt
        FROM public.platform_announcements a,
             LATERAL jsonb_array_elements_text(COALESCE(a.division_tags, '["corporate"]'::jsonb)) AS d(val)
        WHERE a.is_public = TRUE
          AND (LOWER(a.status) = 'published' OR (LOWER(a.status) = 'scheduled' AND a.scheduled_at IS NOT NULL AND a.scheduled_at <= NOW()))
          AND (a.expires_at IS NULL OR a.expires_at > NOW())
        GROUP BY 1
    ) dv;

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'code', LOWER(BTRIM(v.value_code)),
        'slug', REPLACE(LOWER(BTRIM(v.value_code)), '_', '-'),
        'label', v.value_name,
        'description', v.description,
        'sort_order', v.sort_order
    ) ORDER BY v.sort_order ASC, v.value_name ASC), '[]'::jsonb)
    INTO v_avail_cats
    FROM public.platform_lookup_values v
    JOIN public.platform_lookup_keys k ON k.id = v.lookup_key_id
    WHERE UPPER(k.key_code) = 'ANNOUNCEMENT_CATEGORY'
      AND k.deleted_at IS NULL
      AND v.deleted_at IS NULL
      AND UPPER(COALESCE(v.status, 'ACTIVE')) = 'ACTIVE';

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'code', LOWER(BTRIM(v.value_code)),
        'label', v.value_name,
        'description', v.description,
        'sort_order', v.sort_order
    ) ORDER BY v.sort_order ASC, v.value_name ASC), '[]'::jsonb)
    INTO v_avail_divs
    FROM public.platform_lookup_values v
    JOIN public.platform_lookup_keys k ON k.id = v.lookup_key_id
    WHERE UPPER(k.key_code) = 'SHAMIIT_BUSINESS_DIVISION'
      AND k.deleted_at IS NULL
      AND v.deleted_at IS NULL
      AND UPPER(COALESCE(v.status, 'ACTIVE')) = 'ACTIVE';

    RETURN jsonb_build_object(
        'items', v_items,
        'featured_items', v_featured,
        'total', v_total,
        'page', p_page,
        'page_size', p_page_size,
        'archives', v_archives,
        'category_counts', v_cat_counts,
        'division_counts', v_div_counts,
        'available_categories', v_avail_cats,
        'available_divisions', v_avail_divs
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_public_get_announcement_by_slug(p_slug TEXT)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_clean TEXT := LOWER(BTRIM(COALESCE(p_slug, '')));
    v_item JSONB;
    v_ann_id UUID;
    v_related JSONB := '[]'::jsonb;
BEGIN
    SELECT row_to_json(t)::jsonb, t.uid INTO v_item, v_ann_id
    FROM (
        SELECT
            a.id AS uid,
            a.id::text AS id,
            COALESCE(NULLIF(a.slug, ''), a.id::text) AS slug,
            a.title,
            COALESCE(
                NULLIF(BTRIM(public.fn_strip_markdown_plain(a.summary)), ''),
                LEFT(public.fn_strip_markdown_plain(a.body), 220)
            ) AS summary,
            a.body,
            a.category,
            CASE WHEN LOWER(a.priority) = 'normal' THEN 'medium' ELSE LOWER(a.priority) END AS priority,
            a.cover_image_url,
            a.video_url,
            COALESCE(a.attachments, '[]'::jsonb) AS attachments,
            COALESCE(a.division_tags, '["corporate"]'::jsonb) AS division_tags,
            COALESCE(NULLIF(BTRIM(a.cta_label), ''), 'Read More') AS cta_label,
            a.cta_url,
            a.is_pinned,
            a.is_featured,
            a.seo_title,
            a.seo_description,
            a.seo_keywords,
            COALESCE(a.published_at, a.scheduled_at, a.created_at) AS published_at,
            a.created_at,
            a.updated_at,
            COALESCE(pu.full_name, 'SHAMIIT Editorial Desk') AS author_name
        FROM public.platform_announcements a
        LEFT JOIN public.platform_users pu ON pu.id = a.created_by
        WHERE a.is_public = TRUE
          AND (LOWER(a.status) = 'published' OR (LOWER(a.status) = 'scheduled' AND a.scheduled_at IS NOT NULL AND a.scheduled_at <= NOW()))
          AND (a.expires_at IS NULL OR a.expires_at > NOW())
          AND (LOWER(COALESCE(a.slug, '')) = v_clean OR a.id::text = v_clean)
        LIMIT 1
    ) t;

    IF v_item IS NULL THEN
        RETURN jsonb_build_object('found', FALSE);
    END IF;

    SELECT COALESCE(jsonb_agg(row_to_json(r)), '[]'::jsonb)
    INTO v_related
    FROM (
        SELECT
            id::text AS id,
            COALESCE(NULLIF(slug, ''), id::text) AS slug,
            title,
            COALESCE(
                NULLIF(BTRIM(public.fn_strip_markdown_plain(summary)), ''),
                LEFT(public.fn_strip_markdown_plain(body), 160)
            ) AS summary,
            category,
            COALESCE(division_tags, '["corporate"]'::jsonb) AS division_tags,
            cover_image_url,
            COALESCE(published_at, scheduled_at, created_at) AS published_at
        FROM public.platform_announcements
        WHERE is_public = TRUE
          AND (LOWER(status) = 'published' OR (LOWER(status) = 'scheduled' AND scheduled_at IS NOT NULL AND scheduled_at <= NOW()))
          AND (expires_at IS NULL OR expires_at > NOW())
          AND id <> v_ann_id
        ORDER BY is_featured DESC, is_pinned DESC, COALESCE(published_at, scheduled_at, created_at) DESC
        LIMIT 4
    ) r;

    RETURN jsonb_build_object(
        'found', TRUE,
        'item', v_item - 'uid',
        'related', v_related
    );
END;
$$;

-- 8. Upgrade fn_platform_compat_work_backlog: include platform_work_item_links (CHILD / SUBTASK / PARENT) in Epic counts & filtering
CREATE OR REPLACE FUNCTION public.fn_platform_compat_work_backlog(
    p_board_id uuid DEFAULT NULL::uuid,
    p_epic_id uuid DEFAULT NULL::uuid,
    p_search text DEFAULT NULL::text,
    p_type text DEFAULT NULL::text,
    p_page integer DEFAULT 1,
    p_page_size integer DEFAULT 500
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_epics JSONB := '[]'::jsonb;
    v_stories JSONB := '[]'::jsonb;
    v_kpis JSONB;
    v_selected_epic JSONB := NULL;
    v_clean_type TEXT := UPPER(TRIM(COALESCE(p_type, '')));
    v_eff_type TEXT := CASE WHEN v_clean_type IN ('', 'ALL') THEN NULL ELSE LOWER(v_clean_type) END;
BEGIN
    SELECT jsonb_build_object(
        'total_backlog', COUNT(*),
        'total_items', COUNT(*),
        'epics', COUNT(*) FILTER (WHERE LOWER(item_type) = 'epic'),
        'total_epics', COUNT(*) FILTER (WHERE LOWER(item_type) = 'epic'),
        'stories', COUNT(*) FILTER (WHERE LOWER(item_type) = 'story'),
        'tasks', COUNT(*) FILTER (WHERE LOWER(item_type) = 'task'),
        'bugs', COUNT(*) FILTER (WHERE LOWER(item_type) = 'bug')
    )
    INTO v_kpis
    FROM public.platform_work_items w
    WHERE w.deleted_at IS NULL
      AND (p_board_id IS NULL OR w.board_id = p_board_id);

    SELECT COALESCE(jsonb_agg(epic_obj ORDER BY epic_rank ASC, epic_code ASC), '[]'::jsonb)
    INTO v_epics
    FROM (
        SELECT
            e.rank AS epic_rank,
            e.item_code AS epic_code,
            jsonb_build_object(
                'id', e.id,
                'item_number', e.item_code,
                'title', e.title,
                'description', COALESCE(e.description, ''),
                'category', COALESCE(NULLIF(TRIM(e.category), ''), 'General'),
                'priority', UPPER(COALESCE(e.priority, 'MEDIUM')),
                'status', CASE UPPER(REPLACE(TRIM(COALESCE(e.status, 'TODO')), ' ', '_'))
                    WHEN 'TODO' THEN 'NEW'
                    WHEN 'BACKLOG' THEN 'NEW'
                    WHEN 'IN_PROGRESS' THEN 'ACTIVE'
                    WHEN 'IN_REVIEW' THEN 'RESOLVED'
                    WHEN 'REVIEW' THEN 'RESOLVED'
                    WHEN 'DONE' THEN 'COMPLETED'
                    WHEN 'CLOSED' THEN 'COMPLETED'
                    ELSE UPPER(COALESCE(e.status, 'NEW'))
                END,
                'rank', COALESCE(e.rank, 100.0),
                'estimated_hours', COALESCE(e.estimated_hours, 0),
                'story_points', COALESCE(e.story_points, 0),
                'start_date', e.start_date,
                'due_date', e.due_date,
                'items_count', (
                    SELECT COUNT(DISTINCT d.id)
                    FROM public.platform_work_items d
                    WHERE d.deleted_at IS NULL
                      AND LOWER(d.item_type) <> 'epic'
                      AND (p_board_id IS NULL OR d.board_id = p_board_id)
                      AND (
                          d.parent_id = e.id
                          OR d.parent_id IN (
                              SELECT s2.id FROM public.platform_work_items s2
                              WHERE s2.parent_id = e.id AND s2.deleted_at IS NULL
                          )
                          OR EXISTS (
                              SELECT 1 FROM public.platform_work_item_links lnk
                              WHERE (
                                  (lnk.source_item_id = e.id AND lnk.target_item_id = d.id AND LOWER(COALESCE(lnk.link_type, '')) IN ('child', 'subtask', 'contains', 'parent_of'))
                                  OR (lnk.target_item_id = e.id AND lnk.source_item_id = d.id AND LOWER(COALESCE(lnk.link_type, '')) IN ('parent', 'child_of', 'belongs_to'))
                              )
                          )
                      )
                )
            ) AS epic_obj
        FROM public.platform_work_items e
        WHERE e.deleted_at IS NULL
          AND LOWER(e.item_type) = 'epic'
          AND (p_board_id IS NULL OR e.board_id = p_board_id)
    ) sub;

    IF p_epic_id IS NOT NULL THEN
        SELECT elem INTO v_selected_epic
        FROM jsonb_array_elements(v_epics) elem
        WHERE elem->>'id' = p_epic_id::text
        LIMIT 1;
    END IF;

    SELECT COALESCE(jsonb_agg(item_obj), '[]'::jsonb)
    INTO v_stories
    FROM (
        SELECT jsonb_build_object(
            'id', w.id,
            'item_number', w.item_code,
            'title', w.title,
            'description', COALESCE(w.description, ''),
            'work_type', UPPER(COALESCE(w.item_type, 'TASK')),
            'priority', UPPER(COALESCE(w.priority, 'MEDIUM')),
            'status', CASE UPPER(REPLACE(TRIM(COALESCE(w.status, 'TODO')), ' ', '_'))
                WHEN 'TODO' THEN 'NEW'
                WHEN 'BACKLOG' THEN 'NEW'
                WHEN 'IN_PROGRESS' THEN 'ACTIVE'
                WHEN 'IN_REVIEW' THEN 'RESOLVED'
                WHEN 'REVIEW' THEN 'RESOLVED'
                WHEN 'DONE' THEN 'COMPLETED'
                WHEN 'CLOSED' THEN 'COMPLETED'
                ELSE UPPER(COALESCE(w.status, 'NEW'))
            END,
            'category', COALESCE(NULLIF(TRIM(w.category), ''), 'General'),
            'progress_percentage', COALESCE(w.progress_percentage, 0),
            'rank', COALESCE(w.rank, 1000.0),
            'estimated_hours', COALESCE(w.estimated_hours, 0),
            'remaining_hours', COALESCE(w.remaining_hours, 0),
            'actual_hours', COALESCE(w.actual_hours, 0),
            'story_points', COALESCE(w.story_points, 2),
            'board_id', w.board_id,
            'board_name', COALESCE(b.name, 'Institute Work Board'),
            'sprint_id', w.sprint_id,
            'team_id', w.team_id,
            'team_name', t.name,
            'parent_id', w.parent_id,
            'parent_code', pw.item_code,
            'parent_title', pw.title,
            'reporter_id', w.reporter_id,
            'reporter_name', COALESCE(ur.full_name, 'Platform Owner'),
            'start_date', w.start_date,
            'due_date', w.due_date,
            'is_overdue', public.fn_is_work_item_overdue(w.due_date, w.status),
            'labels', COALESCE(to_jsonb(w.tags), '[]'::jsonb),
            'assignees', COALESCE(
                CASE
                    WHEN COALESCE(array_length(w.assignee_ids, 1), 0) > 0 THEN (
                        SELECT jsonb_agg(jsonb_build_object(
                            'user_id', u2.id, 'id', u2.id,
                            'full_name', COALESCE(u2.full_name, 'Staff'),
                            'email', u2.email, 'avatar_url', u2.avatar_url,
                            'department', COALESCE(u2.department, 'Platform Operations'),
                            'role', COALESCE(NULLIF(TRIM(u2.designation), ''), 'Platform Staff')
                        ))
                        FROM public.platform_users u2
                        WHERE u2.id = ANY(w.assignee_ids) AND u2.deleted_at IS NULL AND u2.status = 'active'
                    )
                    WHEN w.assignee_id IS NOT NULL AND ua.id IS NOT NULL AND ua.deleted_at IS NULL AND ua.status = 'active' THEN jsonb_build_array(jsonb_build_object(
                        'user_id', ua.id, 'id', ua.id,
                        'full_name', COALESCE(ua.full_name, 'Staff'),
                        'email', ua.email, 'avatar_url', ua.avatar_url,
                        'department', COALESCE(ua.department, 'Platform Operations'),
                        'role', COALESCE(NULLIF(TRIM(ua.designation), ''), 'Platform Staff')
                    ))
                    ELSE '[]'::jsonb
                END,
                '[]'::jsonb
            ),
            'children', COALESCE((
                SELECT jsonb_agg(jsonb_build_object(
                    'id', c.id,
                    'item_number', c.item_code,
                    'title', c.title,
                    'description', COALESCE(c.description, ''),
                    'work_type', UPPER(COALESCE(c.item_type, 'TASK')),
                    'priority', UPPER(COALESCE(c.priority, 'MEDIUM')),
                    'status', CASE UPPER(REPLACE(TRIM(COALESCE(c.status, 'TODO')), ' ', '_'))
                        WHEN 'TODO' THEN 'NEW'
                        WHEN 'BACKLOG' THEN 'NEW'
                        WHEN 'IN_PROGRESS' THEN 'ACTIVE'
                        WHEN 'IN_REVIEW' THEN 'RESOLVED'
                        WHEN 'REVIEW' THEN 'RESOLVED'
                        WHEN 'DONE' THEN 'COMPLETED'
                        WHEN 'CLOSED' THEN 'COMPLETED'
                        ELSE UPPER(COALESCE(c.status, 'NEW'))
                    END,
                    'category', COALESCE(NULLIF(TRIM(c.category), ''), 'General'),
                    'progress_percentage', COALESCE(c.progress_percentage, 0),
                    'rank', COALESCE(c.rank, 1000.0),
                    'estimated_hours', COALESCE(c.estimated_hours, 0),
                    'story_points', COALESCE(c.story_points, 2),
                    'board_id', c.board_id,
                    'sprint_id', c.sprint_id,
                    'team_id', c.team_id,
                    'parent_id', c.parent_id,
                    'reporter_id', c.reporter_id,
                    'due_date', c.due_date,
                    'is_overdue', public.fn_is_work_item_overdue(c.due_date, c.status),
                    'labels', COALESCE(to_jsonb(c.tags), '[]'::jsonb)
                ) ORDER BY c.rank ASC, c.item_code ASC)
                FROM public.platform_work_items c
                WHERE c.deleted_at IS NULL
                  AND (
                      c.parent_id = w.id
                      OR EXISTS (
                          SELECT 1 FROM public.platform_work_item_links lnk
                          WHERE (
                              (lnk.source_item_id = w.id AND lnk.target_item_id = c.id AND LOWER(COALESCE(lnk.link_type, '')) IN ('child', 'subtask', 'contains', 'parent_of'))
                              OR (lnk.target_item_id = w.id AND lnk.source_item_id = c.id AND LOWER(COALESCE(lnk.link_type, '')) IN ('parent', 'child_of', 'belongs_to'))
                          )
                      )
                  )
            ), '[]'::jsonb),
            'created_at', w.created_at,
            'updated_at', w.updated_at
        ) AS item_obj
        FROM public.platform_work_items w
        LEFT JOIN public.platform_work_boards b ON b.id = w.board_id
        LEFT JOIN public.platform_work_teams t ON t.id = w.team_id
        LEFT JOIN public.platform_work_items pw ON pw.id = w.parent_id AND pw.deleted_at IS NULL
        LEFT JOIN public.platform_users ua ON ua.id = w.assignee_id
        LEFT JOIN public.platform_users ur ON ur.id = w.reporter_id
        WHERE w.deleted_at IS NULL
          AND LOWER(w.item_type) <> 'epic'
          AND (p_board_id IS NULL OR w.board_id = p_board_id)
          AND (
              p_epic_id IS NULL
              OR w.parent_id = p_epic_id
              OR pw.parent_id = p_epic_id
              OR EXISTS (
                  SELECT 1 FROM public.platform_work_item_links lnk
                  WHERE (
                      (lnk.source_item_id = p_epic_id AND lnk.target_item_id = w.id AND LOWER(COALESCE(lnk.link_type, '')) IN ('child', 'subtask', 'contains', 'parent_of'))
                      OR (lnk.target_item_id = p_epic_id AND lnk.source_item_id = w.id AND LOWER(COALESCE(lnk.link_type, '')) IN ('parent', 'child_of', 'belongs_to'))
                  )
              )
          )
          AND (
              w.parent_id IS NULL
              OR pw.id IS NULL
              OR LOWER(pw.item_type) = 'epic'
          )
          AND (v_eff_type IS NULL OR LOWER(w.item_type) = v_eff_type OR EXISTS (
              SELECT 1 FROM public.platform_work_items c2
              WHERE c2.parent_id = w.id AND c2.deleted_at IS NULL AND LOWER(c2.item_type) = v_eff_type
          ))
          AND (
              NULLIF(TRIM(p_search), '') IS NULL
              OR w.title ILIKE '%' || p_search || '%'
              OR w.item_code ILIKE '%' || p_search || '%'
          )
        ORDER BY w.rank ASC, w.updated_at DESC
        LIMIT GREATEST(COALESCE(p_page_size, 500), 1)
        OFFSET (GREATEST(COALESCE(p_page, 1), 1) - 1) * GREATEST(COALESCE(p_page_size, 500), 1)
    ) sub;

    RETURN jsonb_build_object(
        'success', TRUE,
        'kpis', v_kpis,
        'epics', v_epics,
        'selected_epic', v_selected_epic,
        'stories', v_stories,
        'items', v_stories,
        'total_items', COALESCE((v_kpis->>'total_backlog')::INT, jsonb_array_length(v_stories))
    );
END;
$function$;

GRANT EXECUTE ON FUNCTION public.fn_strip_markdown_plain(TEXT) TO PUBLIC;
GRANT EXECUTE ON FUNCTION public.fn_platform_sync_announcement_lifecycle() TO service_role;
GRANT EXECUTE ON FUNCTION public.fn_platform_compat_announcements_stats() TO service_role;
GRANT EXECUTE ON FUNCTION public.fn_platform_list_announcements(TEXT, TEXT, TEXT, TEXT, INTEGER, INTEGER, TEXT, TEXT, BOOLEAN, TEXT) TO service_role;
GRANT EXECUTE ON FUNCTION public.fn_platform_upsert_announcement_ext(UUID, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, UUID[], TIMESTAMPTZ, TIMESTAMPTZ, UUID, BOOLEAN, TEXT, TEXT, TEXT, TEXT, TEXT, BOOLEAN, BOOLEAN, JSONB, BOOLEAN, JSONB, TEXT, JSONB, TEXT, TEXT, TEXT) TO service_role;
GRANT EXECUTE ON FUNCTION public.fn_public_list_announcements(TEXT, TEXT, TEXT, TEXT, INTEGER, INTEGER, TEXT, BOOLEAN) TO PUBLIC;
GRANT EXECUTE ON FUNCTION public.fn_public_get_announcement_by_slug(TEXT) TO PUBLIC;
GRANT EXECUTE ON FUNCTION public.fn_platform_compat_work_backlog(UUID, UUID, TEXT, TEXT, INTEGER, INTEGER) TO service_role;
