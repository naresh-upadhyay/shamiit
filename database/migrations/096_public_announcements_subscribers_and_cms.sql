-- ============================================================================
-- Migration 096: Public Announcements Portal, Subscribers & Full CMS Studio
-- ============================================================================
-- 1. Enhances public.platform_announcements with is_public, slug, summary,
--    cover_image_url, cta_label, cta_url, is_pinned, notify_subscribers,
--    email_dispatched_at, email_sent_count, email_failed_count, and metadata.
-- 2. Enhances public.website_newsletter_subscribers with subscription_scope,
--    preferred_categories, unsubscribe_token, source_domain, unsubscribed_at,
--    last_notified_at, emails_sent_count, and metadata.
-- 3. Creates public.announcement_email_deliveries for per-subscriber delivery
--    deduplication and audit logs.
-- 4. Seeds ANNOUNCEMENT_* and SUBSCRIBER_* lookup values + website_pages['announcements']
--    so every element of the Public Announcements page is Portal-customizable.
-- 5. Provides PostgreSQL stored procedures for public listing/slug/subscribe,
--    portal subscriber CRUD/bulk/stats, delivery tracking, and extended upsert.
-- ============================================================================
BEGIN;

-- 1. Enhance platform_announcements
ALTER TABLE public.platform_announcements
    ADD COLUMN IF NOT EXISTS is_public BOOLEAN NOT NULL DEFAULT FALSE,
    ADD COLUMN IF NOT EXISTS slug TEXT,
    ADD COLUMN IF NOT EXISTS summary TEXT,
    ADD COLUMN IF NOT EXISTS cover_image_url TEXT,
    ADD COLUMN IF NOT EXISTS cta_label TEXT DEFAULT 'Read More',
    ADD COLUMN IF NOT EXISTS cta_url TEXT,
    ADD COLUMN IF NOT EXISTS is_pinned BOOLEAN NOT NULL DEFAULT FALSE,
    ADD COLUMN IF NOT EXISTS notify_subscribers BOOLEAN NOT NULL DEFAULT TRUE,
    ADD COLUMN IF NOT EXISTS email_dispatched_at TIMESTAMPTZ,
    ADD COLUMN IF NOT EXISTS email_sent_count INTEGER NOT NULL DEFAULT 0,
    ADD COLUMN IF NOT EXISTS email_failed_count INTEGER NOT NULL DEFAULT 0,
    ADD COLUMN IF NOT EXISTS metadata JSONB NOT NULL DEFAULT '{}'::jsonb;

ALTER TABLE public.platform_announcements
    DROP CONSTRAINT IF EXISTS platform_announcements_target_scope_check;
ALTER TABLE public.platform_announcements
    ADD CONSTRAINT platform_announcements_target_scope_check
    CHECK (target_scope = ANY (ARRAY[
        'all_institutes'::text,
        'selected_institutes'::text,
        'internal_staff'::text,
        'public'::text,
        'public_website'::text
    ]));

ALTER TABLE public.platform_announcements
    DROP CONSTRAINT IF EXISTS platform_announcements_status_check;
ALTER TABLE public.platform_announcements
    ADD CONSTRAINT platform_announcements_status_check
    CHECK (status = ANY (ARRAY[
        'draft'::text,
        'scheduled'::text,
        'published'::text,
        'archived'::text,
        'expired'::text
    ]));

CREATE UNIQUE INDEX IF NOT EXISTS uq_platform_announcements_slug_lower
    ON public.platform_announcements (LOWER(slug))
    WHERE slug IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_platform_announcements_public_feed
    ON public.platform_announcements (is_public, status, is_pinned DESC, COALESCE(published_at, created_at) DESC);

-- Backfill is_public for any historical announcement targeting public
UPDATE public.platform_announcements
SET is_public = TRUE
WHERE is_public = FALSE
  AND (
      LOWER(COALESCE(target_scope, '')) IN ('public', 'public_website')
      OR (metadata -> 'audience') @> '["public"]'::jsonb
      OR (metadata -> 'audience') @> '["PUBLIC"]'::jsonb
  );

-- 2. Enhance website_newsletter_subscribers
ALTER TABLE public.website_newsletter_subscribers
    ADD COLUMN IF NOT EXISTS subscription_scope TEXT NOT NULL DEFAULT 'announcements',
    ADD COLUMN IF NOT EXISTS preferred_categories JSONB NOT NULL DEFAULT '["all"]'::jsonb,
    ADD COLUMN IF NOT EXISTS unsubscribe_token TEXT NOT NULL DEFAULT REPLACE(gen_random_uuid()::text || gen_random_uuid()::text, '-', ''),
    ADD COLUMN IF NOT EXISTS source_domain TEXT,
    ADD COLUMN IF NOT EXISTS unsubscribed_at TIMESTAMPTZ,
    ADD COLUMN IF NOT EXISTS last_notified_at TIMESTAMPTZ,
    ADD COLUMN IF NOT EXISTS emails_sent_count INTEGER NOT NULL DEFAULT 0,
    ADD COLUMN IF NOT EXISTS metadata JSONB NOT NULL DEFAULT '{}'::jsonb;

ALTER TABLE public.website_newsletter_subscribers
    ALTER COLUMN unsubscribe_token SET DEFAULT REPLACE(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');

UPDATE public.website_newsletter_subscribers
SET unsubscribe_token = REPLACE(gen_random_uuid()::text || gen_random_uuid()::text, '-', '')
WHERE COALESCE(BTRIM(unsubscribe_token), '') = '';

CREATE UNIQUE INDEX IF NOT EXISTS uq_website_newsletter_unsub_token
    ON public.website_newsletter_subscribers (unsubscribe_token);

CREATE INDEX IF NOT EXISTS idx_website_newsletter_status_scope
    ON public.website_newsletter_subscribers (LOWER(status), LOWER(subscription_scope), created_at DESC);

-- 3. Email Delivery Log & Deduplication Table
CREATE TABLE IF NOT EXISTS public.announcement_email_deliveries (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    announcement_id UUID NOT NULL REFERENCES public.platform_announcements(id) ON DELETE CASCADE,
    subscriber_id UUID NOT NULL REFERENCES public.website_newsletter_subscribers(id) ON DELETE CASCADE,
    email TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'sent' CHECK (status IN ('queued', 'sent', 'failed', 'skipped')),
    error_message TEXT,
    sent_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (announcement_id, subscriber_id)
);

CREATE INDEX IF NOT EXISTS idx_ann_email_deliveries_ann_status
    ON public.announcement_email_deliveries (announcement_id, status, sent_at DESC);

ALTER TABLE public.announcement_email_deliveries ENABLE ROW LEVEL SECURITY;

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_policies
        WHERE schemaname = 'public'
          AND tablename = 'announcement_email_deliveries'
          AND policyname = 'sr_only_announcement_email_deliveries'
    ) THEN
        CREATE POLICY sr_only_announcement_email_deliveries
            ON public.announcement_email_deliveries
            FOR ALL TO service_role USING (true) WITH CHECK (true);
    END IF;
END $$;

-- 4. Seed Announcement Categories, Audience ('public'), and Subscriber Lookups
DO $$
DECLARE
    r RECORD;
    v_key_id UUID;
BEGIN
    FOR r IN SELECT * FROM (VALUES
        ('ANNOUNCEMENT_AUDIENCE', 'Announcement Target Audience', 'Target audience roles and public website visibility.', 'groups_outlined', 'public', 'Public Website', 40, 'Visible publicly on SHAMIIT website & subscriber alerts'),
        ('ANNOUNCEMENT_CATEGORY', 'Announcement Categories', 'Categories for Portal & Public Website announcements.', 'campaign_outlined', 'product_launch', 'Product & Launches', 10, 'Product launches, major versions & new features'),
        ('ANNOUNCEMENT_CATEGORY', 'Announcement Categories', 'Categories for Portal & Public Website announcements.', 'campaign_outlined', 'company_update', 'Company Updates', 20, 'Leadership, corporate milestones & company news'),
        ('ANNOUNCEMENT_CATEGORY', 'Announcement Categories', 'Categories for Portal & Public Website announcements.', 'campaign_outlined', 'partnership', 'Partnerships', 30, 'Strategic partner networks & alliances'),
        ('ANNOUNCEMENT_CATEGORY', 'Announcement Categories', 'Categories for Portal & Public Website announcements.', 'campaign_outlined', 'event', 'Events', 40, 'Conferences, summits, webinars & showcases'),
        ('ANNOUNCEMENT_CATEGORY', 'Announcement Categories', 'Categories for Portal & Public Website announcements.', 'campaign_outlined', 'important_notice', 'Important Notices', 50, 'Critical notices, policy updates & advisories'),
        ('SUBSCRIBER_STATUS', 'Public Subscriber Status', 'Subscription lifecycle status for announcement email alerts.', 'mark_email_read_outlined', 'subscribed', 'Subscribed', 10, 'Actively receiving public announcement emails'),
        ('SUBSCRIBER_STATUS', 'Public Subscriber Status', 'Subscription lifecycle status for announcement email alerts.', 'mark_email_read_outlined', 'unsubscribed', 'Unsubscribed', 20, 'Opted out of public announcement emails'),
        ('SUBSCRIBER_SCOPE', 'Subscriber Scope', 'Feed scope for website subscribers.', 'rss_feed_outlined', 'announcements', 'Public Announcements', 10, 'Public newsroom & announcement alerts'),
        ('SUBSCRIBER_SCOPE', 'Subscriber Scope', 'Feed scope for website subscribers.', 'rss_feed_outlined', 'all', 'All SHAMIIT Updates', 20, 'Announcements, product updates & careers alerts'),
        ('SUBSCRIBER_SCOPE', 'Subscriber Scope', 'Feed scope for website subscribers.', 'rss_feed_outlined', 'product_updates', 'Product Releases', 30, 'Product releases and changelog notices'),
        ('SUBSCRIBER_SCOPE', 'Subscriber Scope', 'Feed scope for website subscribers.', 'rss_feed_outlined', 'careers', 'Careers & Talent Alerts', 40, 'Hiring & job opening notifications')
    ) AS t(key_code, key_name, key_desc, icon, value_code, value_name, sort_order, val_desc)
    LOOP
        SELECT k.id INTO v_key_id
        FROM public.platform_lookup_keys k
        WHERE UPPER(k.key_code) = UPPER(r.key_code) AND k.deleted_at IS NULL
        LIMIT 1;

        IF v_key_id IS NULL THEN
            INSERT INTO public.platform_lookup_keys (key_code, key_name, description, icon, is_system, key_type, status)
            VALUES (r.key_code, r.key_name, r.key_desc, r.icon, TRUE, 'SYSTEM', 'ACTIVE')
            RETURNING id INTO v_key_id;
        END IF;

        IF NOT EXISTS (
            SELECT 1 FROM public.platform_lookup_values v
            WHERE v.lookup_key_id = v_key_id
              AND v.deleted_at IS NULL
              AND (LOWER(BTRIM(v.value_code)) = LOWER(BTRIM(r.value_code))
                   OR LOWER(BTRIM(v.value_name)) = LOWER(BTRIM(r.value_name)))
        ) THEN
            INSERT INTO public.platform_lookup_values (lookup_key_id, value_code, value_name, sort_order, description, status)
            VALUES (v_key_id, r.value_code, r.value_name, r.sort_order, r.val_desc, 'ACTIVE');
        END IF;
    END LOOP;
END $$;

-- 5. Seed CMS Page 'announcements' in public.website_pages (100% portal-customizable)
INSERT INTO public.website_pages (
    page_key, slug, nav_label, eyebrow, hero_title, hero_highlight, hero_subtitle,
    primary_cta_label, primary_cta_href, secondary_cta_label, secondary_cta_href,
    hero_image_url, trust_strip, sections_json, seo_title, seo_description,
    canonical_path, is_published, sort_order
)
VALUES (
    'announcements',
    '/announcements/',
    'Public Announcements',
    'Public Announcements',
    'Public',
    'Announcements',
    'Stay updated with the latest news, product launches, company updates, partnerships, events and important information from SHAMIIT.',
    'Subscribe for Alerts',
    '#subscribe',
    'Explore Products',
    '/products',
    'assets/images/announcements_hero_3d.jpg',
    '[]'::jsonb,
    '{
        "latest_section_title": "Latest Announcements",
        "default_sort": "most_recent",
        "show_search": true,
        "show_category_filters": true,
        "show_highlights_card": true,
        "highlights_title": "Announcement Highlights",
        "highlights": [
            {
                "icon": "rocket_launch",
                "title": "New Releases & Features",
                "subtitle": "Latest product updates and enhancements",
                "category": "product_launch"
            },
            {
                "icon": "handshake",
                "title": "Strategic Partnerships",
                "subtitle": "Collaborations and ecosystem expansion",
                "category": "partnership"
            },
            {
                "icon": "groups",
                "title": "Events & Webinars",
                "subtitle": "Conferences, webinars and industry events",
                "category": "event"
            }
        ],
        "show_subscribe_card": true,
        "subscribe_title": "Get Announcement Updates",
        "subscribe_subtitle": "Subscribe to receive important news, product releases and event updates from SHAMIIT.",
        "subscribe_placeholder": "Enter your email address",
        "subscribe_button_label": "Subscribe",
        "show_archives_card": true,
        "archives_title": "Announcement Archives",
        "archives_subtitle": "Browse older announcements by month and year.",
        "archives_cta_label": "View Archives",
        "read_more_label": "Read More",
        "empty_state_title": "No Public Announcements Published Yet",
        "empty_state_subtitle": "Subscribe below to receive instant email alerts as soon as new official SHAMIIT announcements are published.",
        "category_tabs": [
            {"code": "all", "label": "All Announcements", "icon": "apps"},
            {"code": "product_launch", "label": "Product & Launches", "icon": "rocket_launch"},
            {"code": "company_update", "label": "Company Updates", "icon": "campaign"},
            {"code": "partnership", "label": "Partnerships", "icon": "handshake"},
            {"code": "event", "label": "Events", "icon": "event"},
            {"code": "important_notice", "label": "Important Notices", "icon": "info"}
        ],
        "cta_banner": {
            "show": true,
            "title": "Have a bold idea? ",
            "highlight": "Let''s engineer it.",
            "subtitle": "From concept to scalable product, we turn your vision into real, high-impact digital solutions.",
            "button_label": "Start a Project",
            "button_route": "/start-a-project"
        }
    }'::jsonb,
    'Public Announcements & Official Newsroom | SHAMIIT',
    'Official SHAMIIT announcements, product releases, partnerships, events, and important platform notices from Shami Innovation and Technologies LLP.',
    '/announcements/',
    TRUE,
    16
)
ON CONFLICT (page_key) DO NOTHING;

-- 6. Helper function to generate URL-safe unique announcement slug
CREATE OR REPLACE FUNCTION public.fn_platform_slugify_announcement(p_title TEXT, p_id UUID)
RETURNS TEXT
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_base TEXT;
    v_candidate TEXT;
    v_n INT := 1;
BEGIN
    v_base := LOWER(REGEXP_REPLACE(COALESCE(p_title, 'announcement'), '[^a-zA-Z0-9]+', '-', 'g'));
    v_base := BTRIM(v_base, '-');
    IF v_base = '' THEN
        v_base := 'announcement';
    END IF;
    v_base := LEFT(v_base, 80);
    v_candidate := v_base;

    WHILE EXISTS (
        SELECT 1 FROM public.platform_announcements a
        WHERE LOWER(a.slug) = LOWER(v_candidate)
          AND (p_id IS NULL OR a.id <> p_id)
    ) LOOP
        v_n := v_n + 1;
        v_candidate := v_base || '-' || v_n::text;
    END LOOP;
    RETURN v_candidate;
END;
$$;

-- 7. Upgrade fn_platform_list_announcements (drop old 8-arg overload first to avoid ambiguity)
DROP FUNCTION IF EXISTS public.fn_platform_list_announcements(TEXT, TEXT, TEXT, TEXT, INTEGER, INTEGER, TEXT, TEXT);
CREATE OR REPLACE FUNCTION public.fn_platform_list_announcements(
    p_search TEXT DEFAULT NULL,
    p_category TEXT DEFAULT NULL,
    p_priority TEXT DEFAULT NULL,
    p_status TEXT DEFAULT NULL,
    p_page INTEGER DEFAULT 1,
    p_page_size INTEGER DEFAULT 20,
    p_sort_by TEXT DEFAULT 'created_at',
    p_sort_dir TEXT DEFAULT 'DESC',
    p_is_public BOOLEAN DEFAULT NULL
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
    v_total INT := 0;
    v_items JSONB;
BEGIN
    SELECT COUNT(*) INTO v_total
    FROM public.platform_announcements a
    WHERE (p_search IS NULL OR BTRIM(p_search) = '' OR a.title ILIKE '%' || BTRIM(p_search) || '%' OR a.body ILIKE '%' || BTRIM(p_search) || '%' OR COALESCE(a.summary, '') ILIKE '%' || BTRIM(p_search) || '%')
      AND (p_category IS NULL OR LOWER(BTRIM(p_category)) IN ('all', '') OR LOWER(a.category) = LOWER(BTRIM(p_category)))
      AND (p_priority IS NULL OR LOWER(BTRIM(p_priority)) IN ('all', '') OR LOWER(a.priority) = LOWER(BTRIM(p_priority)))
      AND (p_status IS NULL OR LOWER(BTRIM(p_status)) IN ('all', '') OR LOWER(a.status) = LOWER(BTRIM(p_status)))
      AND (p_is_public IS NULL OR a.is_public = p_is_public);

    SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb)
    INTO v_items
    FROM (
        SELECT a.*,
               pu.full_name AS author_name,
               COALESCE(a.metadata -> 'audience', CASE WHEN a.is_public THEN '["public"]'::jsonb ELSE jsonb_build_array(a.target_scope) END) AS audience_list
        FROM public.platform_announcements a
        LEFT JOIN public.platform_users pu ON pu.id = a.created_by
        WHERE (p_search IS NULL OR BTRIM(p_search) = '' OR a.title ILIKE '%' || BTRIM(p_search) || '%' OR a.body ILIKE '%' || BTRIM(p_search) || '%' OR COALESCE(a.summary, '') ILIKE '%' || BTRIM(p_search) || '%')
          AND (p_category IS NULL OR LOWER(BTRIM(p_category)) IN ('all', '') OR LOWER(a.category) = LOWER(BTRIM(p_category)))
          AND (p_priority IS NULL OR LOWER(BTRIM(p_priority)) IN ('all', '') OR LOWER(a.priority) = LOWER(BTRIM(p_priority)))
          AND (p_status IS NULL OR LOWER(BTRIM(p_status)) IN ('all', '') OR LOWER(a.status) = LOWER(BTRIM(p_status)))
          AND (p_is_public IS NULL OR a.is_public = p_is_public)
        ORDER BY
            a.is_pinned DESC,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'title' THEN LOWER(COALESCE(a.title, '')) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'title' THEN LOWER(COALESCE(a.title, '')) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'category' THEN LOWER(COALESCE(a.category, '')) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'category' THEN LOWER(COALESCE(a.category, '')) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'priority' THEN LOWER(COALESCE(a.priority, '')) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'priority' THEN LOWER(COALESCE(a.priority, '')) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'status' THEN LOWER(COALESCE(a.status, '')) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'status' THEN LOWER(COALESCE(a.status, '')) END DESC NULLS LAST,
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

-- 8. Extended Upsert SP (preserves old 11-arg fn_platform_upsert_announcement intact + adds full extended SP)
CREATE OR REPLACE FUNCTION public.fn_platform_upsert_announcement_ext(
    p_id UUID DEFAULT NULL,
    p_title TEXT DEFAULT NULL,
    p_body TEXT DEFAULT NULL,
    p_category TEXT DEFAULT 'company_update',
    p_priority TEXT DEFAULT 'normal',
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
    p_metadata JSONB DEFAULT '{}'::jsonb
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
    v_row public.platform_announcements%ROWTYPE;
BEGIN
    IF p_id IS NOT NULL THEN
        SELECT * INTO v_row FROM public.platform_announcements WHERE id = p_id FOR UPDATE;
        IF NOT FOUND THEN
            RETURN jsonb_build_object('success', FALSE, 'error', 'Announcement not found');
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
            WHEN p_summary IS NOT NULL AND BTRIM(p_summary) <> '' THEN BTRIM(p_summary)
            WHEN v_row.summary IS NOT NULL AND BTRIM(v_row.summary) <> '' THEN v_row.summary
            ELSE LEFT(REGEXP_REPLACE(COALESCE(NULLIF(BTRIM(p_body), ''), v_row.body, ''), '\s+', ' ', 'g'), 240)
        END;

        UPDATE public.platform_announcements
        SET title = COALESCE(NULLIF(BTRIM(p_title), ''), title),
            body = COALESCE(NULLIF(BTRIM(p_body), ''), body),
            category = COALESCE(NULLIF(BTRIM(p_category), ''), category),
            priority = COALESCE(NULLIF(LOWER(BTRIM(p_priority)), ''), priority),
            status = COALESCE(NULLIF(LOWER(BTRIM(p_status)), ''), status),
            target_scope = COALESCE(NULLIF(LOWER(BTRIM(p_target_scope)), ''), target_scope),
            target_institute_ids = COALESCE(p_target_institute_ids, target_institute_ids),
            scheduled_at = COALESCE(p_scheduled_at, scheduled_at),
            expires_at = p_expires_at,
            published_at = CASE
                WHEN LOWER(COALESCE(p_status, status)) = 'published' AND published_at IS NULL THEN NOW()
                ELSE published_at
            END,
            is_public = COALESCE(p_is_public, is_public) OR LOWER(COALESCE(p_target_scope, target_scope)) IN ('public', 'public_website'),
            slug = COALESCE(v_slug, slug),
            summary = v_summary,
            cover_image_url = CASE WHEN p_cover_image_url IS NULL THEN cover_image_url ELSE NULLIF(BTRIM(p_cover_image_url), '') END,
            cta_label = COALESCE(NULLIF(BTRIM(p_cta_label), ''), cta_label, 'Read More'),
            cta_url = CASE WHEN p_cta_url IS NULL THEN cta_url ELSE NULLIF(BTRIM(p_cta_url), '') END,
            is_pinned = COALESCE(p_is_pinned, is_pinned),
            notify_subscribers = COALESCE(p_notify_subscribers, notify_subscribers),
            metadata = COALESCE(metadata, '{}'::jsonb) || COALESCE(p_metadata, '{}'::jsonb),
            updated_at = NOW()
        WHERE id = p_id
        RETURNING * INTO v_row;
    ELSE
        IF NULLIF(BTRIM(p_title), '') IS NULL OR NULLIF(BTRIM(p_body), '') IS NULL THEN
            RETURN jsonb_build_object('success', FALSE, 'error', 'Title and body are required');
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
            WHEN p_summary IS NOT NULL AND BTRIM(p_summary) <> '' THEN BTRIM(p_summary)
            ELSE LEFT(REGEXP_REPLACE(COALESCE(BTRIM(p_body), ''), '\s+', ' ', 'g'), 240)
        END;

        INSERT INTO public.platform_announcements (
            id, title, body, category, priority, status, target_scope, target_institute_ids,
            scheduled_at, published_at, expires_at, created_by,
            is_public, slug, summary, cover_image_url, cta_label, cta_url,
            is_pinned, notify_subscribers, metadata
        )
        VALUES (
            v_id, BTRIM(p_title), BTRIM(p_body),
            COALESCE(NULLIF(BTRIM(p_category), ''), 'company_update'),
            COALESCE(NULLIF(LOWER(BTRIM(p_priority)), ''), 'normal'),
            COALESCE(NULLIF(LOWER(BTRIM(p_status)), ''), 'published'),
            COALESCE(NULLIF(LOWER(BTRIM(p_target_scope)), ''), CASE WHEN v_eff_public THEN 'public' ELSE 'all_institutes' END),
            COALESCE(p_target_institute_ids, ARRAY[]::uuid[]),
            p_scheduled_at,
            CASE WHEN LOWER(COALESCE(p_status, 'published')) = 'published' THEN COALESCE(p_scheduled_at, NOW()) ELSE NULL END,
            p_expires_at,
            p_actor_id,
            v_eff_public,
            v_slug,
            v_summary,
            NULLIF(BTRIM(COALESCE(p_cover_image_url, '')), ''),
            COALESCE(NULLIF(BTRIM(p_cta_label), ''), 'Read More'),
            NULLIF(BTRIM(COALESCE(p_cta_url, '')), ''),
            COALESCE(p_is_pinned, FALSE),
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
        'status', v_row.status,
        'notify_subscribers', v_row.notify_subscribers,
        'data', to_jsonb(v_row)
    );
END;
$$;

-- 9. Upgrade fn_platform_compat_announcements_stats (includes public & subscriber metrics)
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
    SELECT
        COUNT(*),
        COUNT(*) FILTER (WHERE LOWER(status) = 'published'),
        COUNT(*) FILTER (WHERE LOWER(status) = 'draft'),
        COUNT(*) FILTER (WHERE LOWER(status) = 'scheduled'),
        COUNT(*) FILTER (WHERE LOWER(status) IN ('expired', 'archived') OR (expires_at IS NOT NULL AND expires_at <= NOW())),
        COUNT(*) FILTER (WHERE is_public = TRUE AND LOWER(status) = 'published')
    INTO v_tot, v_pub, v_dft, v_sch, v_exp, v_public
    FROM public.platform_announcements;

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
            'All Partners', v_tot - v_public,
            'Public Website', v_public,
            'Email Subscribers', v_subs
        )
    );
END;
$$;

-- 10. Public Announcements Feed Stored Procedure (with dynamic category counts & monthly archives)
CREATE OR REPLACE FUNCTION public.fn_public_list_announcements(
    p_category TEXT DEFAULT NULL,
    p_search TEXT DEFAULT NULL,
    p_month TEXT DEFAULT NULL,
    p_sort TEXT DEFAULT 'most_recent',
    p_page INTEGER DEFAULT 1,
    p_page_size INTEGER DEFAULT 10
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_cat TEXT := LOWER(NULLIF(BTRIM(COALESCE(p_category, '')), ''));
    v_search TEXT := NULLIF(BTRIM(COALESCE(p_search, '')), '');
    v_month TEXT := NULLIF(BTRIM(COALESCE(p_month, '')), '');
    v_sort TEXT := LOWER(COALESCE(NULLIF(BTRIM(COALESCE(p_sort, '')), ''), 'most_recent'));
    v_total INT := 0;
    v_items JSONB := '[]'::jsonb;
    v_archives JSONB := '[]'::jsonb;
    v_cat_counts JSONB := '{}'::jsonb;
BEGIN
    IF v_cat IN ('all', 'all announcements') THEN
        v_cat := NULL;
    END IF;

    SELECT COUNT(*) INTO v_total
    FROM public.platform_announcements a
    WHERE a.is_public = TRUE
      AND (
          LOWER(a.status) = 'published'
          OR (LOWER(a.status) = 'scheduled' AND a.scheduled_at IS NOT NULL AND a.scheduled_at <= NOW())
      )
      AND (a.expires_at IS NULL OR a.expires_at > NOW())
      AND (v_cat IS NULL OR LOWER(a.category) = v_cat)
      AND (v_search IS NULL OR a.title ILIKE '%' || v_search || '%' OR COALESCE(a.summary, '') ILIKE '%' || v_search || '%' OR a.body ILIKE '%' || v_search || '%')
      AND (v_month IS NULL OR TO_CHAR(COALESCE(a.published_at, a.created_at) AT TIME ZONE 'UTC', 'YYYY-MM') = v_month);

    SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb)
    INTO v_items
    FROM (
        SELECT
            a.id::text AS id,
            COALESCE(NULLIF(a.slug, ''), a.id::text) AS slug,
            a.title,
            COALESCE(NULLIF(BTRIM(a.summary), ''), LEFT(REGEXP_REPLACE(a.body, '\s+', ' ', 'g'), 220)) AS summary,
            a.body,
            a.category,
            a.priority,
            a.cover_image_url,
            COALESCE(NULLIF(BTRIM(a.cta_label), ''), 'Read More') AS cta_label,
            a.cta_url,
            a.is_pinned,
            COALESCE(a.published_at, a.created_at) AS published_at,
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
          AND (v_cat IS NULL OR LOWER(a.category) = v_cat)
          AND (v_search IS NULL OR a.title ILIKE '%' || v_search || '%' OR COALESCE(a.summary, '') ILIKE '%' || v_search || '%' OR a.body ILIKE '%' || v_search || '%')
          AND (v_month IS NULL OR TO_CHAR(COALESCE(a.published_at, a.created_at) AT TIME ZONE 'UTC', 'YYYY-MM') = v_month)
        ORDER BY
            a.is_pinned DESC,
            CASE WHEN v_sort = 'priority' THEN
                CASE LOWER(a.priority) WHEN 'urgent' THEN 1 WHEN 'high' THEN 2 WHEN 'normal' THEN 3 ELSE 4 END
            END ASC NULLS LAST,
            CASE WHEN v_sort = 'oldest' THEN COALESCE(a.published_at, a.created_at) END ASC NULLS LAST,
            COALESCE(a.published_at, a.created_at) DESC
        LIMIT GREATEST(COALESCE(p_page_size, 10), 1)
        OFFSET GREATEST(COALESCE(p_page, 1) - 1, 0) * GREATEST(COALESCE(p_page_size, 10), 1)
    ) t;

    -- Monthly archives across all live public announcements
    SELECT COALESCE(jsonb_agg(row_to_json(arch)), '[]'::jsonb)
    INTO v_archives
    FROM (
        SELECT
            TO_CHAR(COALESCE(a.published_at, a.created_at) AT TIME ZONE 'UTC', 'YYYY-MM') AS month_key,
            TO_CHAR(COALESCE(a.published_at, a.created_at) AT TIME ZONE 'UTC', 'FMMonth YYYY') AS month_label,
            COUNT(*)::int AS count
        FROM public.platform_announcements a
        WHERE a.is_public = TRUE
          AND (
              LOWER(a.status) = 'published'
              OR (LOWER(a.status) = 'scheduled' AND a.scheduled_at IS NOT NULL AND a.scheduled_at <= NOW())
          )
          AND (a.expires_at IS NULL OR a.expires_at > NOW())
        GROUP BY 1, 2
        ORDER BY 1 DESC
        LIMIT 24
    ) arch;

    -- Category counts across all live public announcements
    SELECT COALESCE(jsonb_object_agg(cat_key, cnt), '{}'::jsonb)
    INTO v_cat_counts
    FROM (
        SELECT LOWER(COALESCE(a.category, 'company_update')) AS cat_key, COUNT(*)::int AS cnt
        FROM public.platform_announcements a
        WHERE a.is_public = TRUE
          AND (
              LOWER(a.status) = 'published'
              OR (LOWER(a.status) = 'scheduled' AND a.scheduled_at IS NOT NULL AND a.scheduled_at <= NOW())
          )
          AND (a.expires_at IS NULL OR a.expires_at > NOW())
        GROUP BY 1
    ) cs;

    RETURN jsonb_build_object(
        'items', v_items,
        'total', v_total,
        'page', p_page,
        'page_size', p_page_size,
        'archives', v_archives,
        'category_counts', v_cat_counts
    );
END;
$$;

-- 11. Public Announcement Detail by Slug or UUID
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
            COALESCE(NULLIF(BTRIM(a.summary), ''), LEFT(REGEXP_REPLACE(a.body, '\s+', ' ', 'g'), 220)) AS summary,
            a.body,
            a.category,
            a.priority,
            a.cover_image_url,
            COALESCE(NULLIF(BTRIM(a.cta_label), ''), 'Read More') AS cta_label,
            a.cta_url,
            a.is_pinned,
            COALESCE(a.published_at, a.created_at) AS published_at,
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
            COALESCE(NULLIF(BTRIM(summary), ''), LEFT(REGEXP_REPLACE(body, '\s+', ' ', 'g'), 160)) AS summary,
            category,
            cover_image_url,
            COALESCE(published_at, created_at) AS published_at
        FROM public.platform_announcements
        WHERE is_public = TRUE
          AND (LOWER(status) = 'published' OR (LOWER(status) = 'scheduled' AND scheduled_at <= NOW()))
          AND (expires_at IS NULL OR expires_at > NOW())
          AND id <> v_ann_id
        ORDER BY is_pinned DESC, COALESCE(published_at, created_at) DESC
        LIMIT 4
    ) r;

    RETURN jsonb_build_object(
        'found', TRUE,
        'item', v_item - 'uid',
        'related', v_related
    );
END;
$$;

-- 12. Public Subscribe & Unsubscribe Stored Procedures
CREATE OR REPLACE FUNCTION public.fn_public_subscribe_announcements(
    p_email TEXT,
    p_full_name TEXT DEFAULT NULL,
    p_source_page TEXT DEFAULT 'announcements',
    p_scope TEXT DEFAULT 'announcements',
    p_categories JSONB DEFAULT '["all"]'::jsonb,
    p_source_domain TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_email TEXT := LOWER(BTRIM(COALESCE(p_email, '')));
    v_existing_status TEXT;
    v_row public.website_newsletter_subscribers%ROWTYPE;
    v_was_already BOOLEAN := FALSE;
BEGIN
    SELECT status INTO v_existing_status
    FROM public.website_newsletter_subscribers
    WHERE LOWER(email) = v_email
    LIMIT 1;

    v_was_already := (LOWER(COALESCE(v_existing_status, '')) = 'subscribed');

    INSERT INTO public.website_newsletter_subscribers (
        email, full_name, source_page, status, subscription_scope,
        preferred_categories, source_domain, unsubscribed_at, updated_at
    )
    VALUES (
        v_email,
        NULLIF(BTRIM(COALESCE(p_full_name, '')), ''),
        COALESCE(NULLIF(BTRIM(p_source_page), ''), 'announcements'),
        'subscribed',
        COALESCE(NULLIF(LOWER(BTRIM(p_scope)), ''), 'announcements'),
        COALESCE(p_categories, '["all"]'::jsonb),
        NULLIF(BTRIM(COALESCE(p_source_domain, '')), ''),
        NULL,
        NOW()
    )
    ON CONFLICT (email) DO UPDATE SET
        full_name = COALESCE(NULLIF(BTRIM(EXCLUDED.full_name), ''), public.website_newsletter_subscribers.full_name),
        source_page = EXCLUDED.source_page,
        subscription_scope = COALESCE(NULLIF(EXCLUDED.subscription_scope, ''), public.website_newsletter_subscribers.subscription_scope),
        preferred_categories = COALESCE(EXCLUDED.preferred_categories, public.website_newsletter_subscribers.preferred_categories),
        source_domain = COALESCE(EXCLUDED.source_domain, public.website_newsletter_subscribers.source_domain),
        status = 'subscribed',
        unsubscribed_at = NULL,
        unsubscribe_token = COALESCE(NULLIF(public.website_newsletter_subscribers.unsubscribe_token, ''), REPLACE(gen_random_uuid()::text || gen_random_uuid()::text, '-', '')),
        updated_at = NOW()
    RETURNING * INTO v_row;

    RETURN jsonb_build_object(
        'success', TRUE,
        'id', v_row.id::text,
        'email', v_row.email,
        'full_name', v_row.full_name,
        'status', v_row.status,
        'subscription_scope', v_row.subscription_scope,
        'unsubscribe_token', v_row.unsubscribe_token,
        'already_subscribed', v_was_already,
        'created_at', v_row.created_at
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_public_unsubscribe_announcements(p_token TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_row public.website_newsletter_subscribers%ROWTYPE;
BEGIN
    UPDATE public.website_newsletter_subscribers
    SET status = 'unsubscribed',
        unsubscribed_at = NOW(),
        updated_at = NOW()
    WHERE unsubscribe_token = BTRIM(COALESCE(p_token, ''))
    RETURNING * INTO v_row;

    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Invalid or expired unsubscribe link.');
    END IF;

    RETURN jsonb_build_object(
        'success', TRUE,
        'email', v_row.email,
        'status', v_row.status,
        'unsubscribed_at', v_row.unsubscribed_at
    );
END;
$$;

-- 13. Portal Subscriber Management Stored Procedures
CREATE OR REPLACE FUNCTION public.fn_platform_list_subscribers(
    p_search TEXT DEFAULT NULL,
    p_status TEXT DEFAULT NULL,
    p_scope TEXT DEFAULT NULL,
    p_page INTEGER DEFAULT 1,
    p_page_size INTEGER DEFAULT 20
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_search TEXT := NULLIF(BTRIM(COALESCE(p_search, '')), '');
    v_status TEXT := LOWER(NULLIF(BTRIM(COALESCE(p_status, '')), ''));
    v_scope TEXT := LOWER(NULLIF(BTRIM(COALESCE(p_scope, '')), ''));
    v_total INT := 0;
    v_items JSONB := '[]'::jsonb;
    v_stats JSONB;
BEGIN
    IF v_status IN ('all', 'all status') THEN v_status := NULL; END IF;
    IF v_scope IN ('all', 'all scopes') THEN v_scope := NULL; END IF;

    SELECT jsonb_build_object(
        'total', COUNT(*)::int,
        'subscribed', COUNT(*) FILTER (WHERE LOWER(status) = 'subscribed')::int,
        'unsubscribed', COUNT(*) FILTER (WHERE LOWER(status) = 'unsubscribed')::int,
        'total_emails_sent', COALESCE(SUM(emails_sent_count), 0)::int
    )
    INTO v_stats
    FROM public.website_newsletter_subscribers;

    SELECT COUNT(*)::int INTO v_total
    FROM public.website_newsletter_subscribers s
    WHERE (v_search IS NULL OR s.email ILIKE '%' || v_search || '%' OR COALESCE(s.full_name, '') ILIKE '%' || v_search || '%')
      AND (v_status IS NULL OR LOWER(s.status) = v_status)
      AND (v_scope IS NULL OR LOWER(s.subscription_scope) = v_scope);

    SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb)
    INTO v_items
    FROM (
        SELECT
            id::text AS id,
            email,
            full_name,
            source_page,
            status,
            subscription_scope,
            preferred_categories,
            source_domain,
            emails_sent_count,
            last_notified_at,
            unsubscribed_at,
            created_at,
            updated_at
        FROM public.website_newsletter_subscribers s
        WHERE (v_search IS NULL OR s.email ILIKE '%' || v_search || '%' OR COALESCE(s.full_name, '') ILIKE '%' || v_search || '%')
          AND (v_status IS NULL OR LOWER(s.status) = v_status)
          AND (v_scope IS NULL OR LOWER(s.subscription_scope) = v_scope)
        ORDER BY s.created_at DESC
        LIMIT GREATEST(COALESCE(p_page_size, 20), 1)
        OFFSET GREATEST(COALESCE(p_page, 1) - 1, 0) * GREATEST(COALESCE(p_page_size, 20), 1)
    ) t;

    RETURN jsonb_build_object(
        'items', v_items,
        'total', v_total,
        'page', p_page,
        'page_size', p_page_size,
        'stats', v_stats
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_platform_upsert_subscriber(
    p_id UUID DEFAULT NULL,
    p_email TEXT DEFAULT NULL,
    p_full_name TEXT DEFAULT NULL,
    p_status TEXT DEFAULT 'subscribed',
    p_scope TEXT DEFAULT 'announcements',
    p_categories JSONB DEFAULT '["all"]'::jsonb,
    p_source_page TEXT DEFAULT 'portal_admin'
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_email TEXT := LOWER(BTRIM(COALESCE(p_email, '')));
    v_status TEXT := CASE WHEN LOWER(COALESCE(p_status, 'subscribed')) = 'unsubscribed' THEN 'unsubscribed' ELSE 'subscribed' END;
    v_row public.website_newsletter_subscribers%ROWTYPE;
BEGIN
    IF p_id IS NOT NULL THEN
        UPDATE public.website_newsletter_subscribers
        SET email = COALESCE(NULLIF(v_email, ''), email),
            full_name = CASE WHEN p_full_name IS NULL THEN full_name ELSE NULLIF(BTRIM(p_full_name), '') END,
            status = v_status,
            subscription_scope = COALESCE(NULLIF(LOWER(BTRIM(p_scope)), ''), subscription_scope),
            preferred_categories = COALESCE(p_categories, preferred_categories),
            unsubscribed_at = CASE WHEN v_status = 'unsubscribed' THEN COALESCE(unsubscribed_at, NOW()) ELSE NULL END,
            updated_at = NOW()
        WHERE id = p_id
        RETURNING * INTO v_row;
        IF NOT FOUND THEN
            RETURN jsonb_build_object('success', FALSE, 'error', 'Subscriber not found');
        END IF;
    ELSE
        IF v_email = '' OR v_email NOT LIKE '%@%.%' THEN
            RETURN jsonb_build_object('success', FALSE, 'error', 'Valid email address is required');
        END IF;
        INSERT INTO public.website_newsletter_subscribers (
            email, full_name, source_page, status, subscription_scope,
            preferred_categories, unsubscribed_at, updated_at
        )
        VALUES (
            v_email,
            NULLIF(BTRIM(COALESCE(p_full_name, '')), ''),
            COALESCE(NULLIF(BTRIM(p_source_page), ''), 'portal_admin'),
            v_status,
            COALESCE(NULLIF(LOWER(BTRIM(p_scope)), ''), 'announcements'),
            COALESCE(p_categories, '["all"]'::jsonb),
            CASE WHEN v_status = 'unsubscribed' THEN NOW() ELSE NULL END,
            NOW()
        )
        ON CONFLICT (email) DO UPDATE SET
            full_name = COALESCE(NULLIF(BTRIM(EXCLUDED.full_name), ''), public.website_newsletter_subscribers.full_name),
            status = EXCLUDED.status,
            subscription_scope = EXCLUDED.subscription_scope,
            preferred_categories = EXCLUDED.preferred_categories,
            unsubscribed_at = EXCLUDED.unsubscribed_at,
            updated_at = NOW()
        RETURNING * INTO v_row;
    END IF;

    RETURN jsonb_build_object('success', TRUE, 'data', to_jsonb(v_row));
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_platform_delete_subscriber(p_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
BEGIN
    DELETE FROM public.website_newsletter_subscribers WHERE id = p_id;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Subscriber not found');
    END IF;
    RETURN jsonb_build_object('success', TRUE);
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_platform_bulk_subscribers(
    p_ids UUID[],
    p_action TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_act TEXT := LOWER(BTRIM(COALESCE(p_action, '')));
    v_cnt INT := 0;
BEGIN
    IF v_act = 'delete' THEN
        DELETE FROM public.website_newsletter_subscribers WHERE id = ANY(p_ids);
        GET DIAGNOSTICS v_cnt = ROW_COUNT;
    ELSIF v_act IN ('unsubscribe', 'subscribed', 'subscribe') THEN
        UPDATE public.website_newsletter_subscribers
        SET status = CASE WHEN v_act = 'unsubscribe' THEN 'unsubscribed' ELSE 'subscribed' END,
            unsubscribed_at = CASE WHEN v_act = 'unsubscribe' THEN NOW() ELSE NULL END,
            updated_at = NOW()
        WHERE id = ANY(p_ids);
        GET DIAGNOSTICS v_cnt = ROW_COUNT;
    ELSE
        RETURN jsonb_build_object('success', FALSE, 'error', 'Unsupported action');
    END IF;
    RETURN jsonb_build_object('success', TRUE, 'processed', v_cnt);
END;
$$;

-- 14. Delivery Target Resolution & Per-Recipient Logging SPs
CREATE OR REPLACE FUNCTION public.fn_platform_get_announcement_delivery_recipients(
    p_announcement_id UUID,
    p_force_resend BOOLEAN DEFAULT FALSE
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_ann RECORD;
    v_recips JSONB := '[]'::jsonb;
BEGIN
    SELECT * INTO v_ann
    FROM public.platform_announcements
    WHERE id = p_announcement_id;

    IF NOT FOUND THEN
        RETURN jsonb_build_object('found', FALSE);
    END IF;

    SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb)
    INTO v_recips
    FROM (
        SELECT
            s.id::text AS subscriber_id,
            s.email,
            COALESCE(s.full_name, '') AS full_name,
            s.unsubscribe_token,
            s.subscription_scope
        FROM public.website_newsletter_subscribers s
        WHERE LOWER(s.status) = 'subscribed'
          AND LOWER(COALESCE(s.subscription_scope, 'announcements')) IN ('announcements', 'all', 'product_updates')
          AND (
              p_force_resend = TRUE
              OR NOT EXISTS (
                  SELECT 1 FROM public.announcement_email_deliveries d
                  WHERE d.announcement_id = p_announcement_id
                    AND d.subscriber_id = s.id
                    AND d.status = 'sent'
              )
          )
          AND (
              s.preferred_categories @> '["all"]'::jsonb
              OR jsonb_array_length(COALESCE(s.preferred_categories, '[]'::jsonb)) = 0
              OR s.preferred_categories @> jsonb_build_array(LOWER(COALESCE(v_ann.category, 'company_update')))
          )
        ORDER BY s.created_at ASC
    ) t;

    RETURN jsonb_build_object(
        'found', TRUE,
        'announcement', to_jsonb(v_ann),
        'recipients', v_recips
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_platform_record_announcement_delivery(
    p_announcement_id UUID,
    p_subscriber_id UUID,
    p_email TEXT,
    p_status TEXT,
    p_error TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_st TEXT := CASE WHEN LOWER(COALESCE(p_status, 'sent')) IN ('queued', 'sent', 'failed', 'skipped')
                      THEN LOWER(COALESCE(p_status, 'sent')) ELSE 'sent' END;
BEGIN
    INSERT INTO public.announcement_email_deliveries (
        announcement_id, subscriber_id, email, status, error_message, sent_at
    )
    VALUES (
        p_announcement_id, p_subscriber_id, LOWER(BTRIM(p_email)), v_st, p_error, NOW()
    )
    ON CONFLICT (announcement_id, subscriber_id) DO UPDATE SET
        status = EXCLUDED.status,
        error_message = EXCLUDED.error_message,
        sent_at = NOW();

    IF v_st = 'sent' THEN
        UPDATE public.website_newsletter_subscribers
        SET emails_sent_count = emails_sent_count + 1,
            last_notified_at = NOW(),
            updated_at = NOW()
        WHERE id = p_subscriber_id;
    END IF;

    UPDATE public.platform_announcements
    SET email_sent_count = (
            SELECT COUNT(*)::int FROM public.announcement_email_deliveries
            WHERE announcement_id = p_announcement_id AND status = 'sent'
        ),
        email_failed_count = (
            SELECT COUNT(*)::int FROM public.announcement_email_deliveries
            WHERE announcement_id = p_announcement_id AND status = 'failed'
        ),
        email_dispatched_at = NOW(),
        updated_at = NOW()
    WHERE id = p_announcement_id;

    RETURN jsonb_build_object('success', TRUE);
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_platform_list_announcement_deliveries(p_announcement_id UUID)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
    SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb)
    FROM (
        SELECT
            d.id::text,
            d.announcement_id::text,
            d.subscriber_id::text,
            d.email,
            s.full_name,
            d.status,
            d.error_message,
            d.sent_at
        FROM public.announcement_email_deliveries d
        LEFT JOIN public.website_newsletter_subscribers s ON s.id = d.subscriber_id
        WHERE d.announcement_id = p_announcement_id
        ORDER BY d.sent_at DESC
    ) t;
$$;

GRANT EXECUTE ON FUNCTION public.fn_platform_slugify_announcement(TEXT, UUID) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_platform_list_announcements(TEXT, TEXT, TEXT, TEXT, INTEGER, INTEGER, TEXT, TEXT, BOOLEAN) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_platform_upsert_announcement_ext(UUID, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, UUID[], TIMESTAMPTZ, TIMESTAMPTZ, UUID, BOOLEAN, TEXT, TEXT, TEXT, TEXT, TEXT, BOOLEAN, BOOLEAN, JSONB) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_platform_compat_announcements_stats() TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_public_list_announcements(TEXT, TEXT, TEXT, TEXT, INTEGER, INTEGER) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_public_get_announcement_by_slug(TEXT) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_public_subscribe_announcements(TEXT, TEXT, TEXT, TEXT, JSONB, TEXT) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_public_unsubscribe_announcements(TEXT) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_platform_list_subscribers(TEXT, TEXT, TEXT, INTEGER, INTEGER) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_platform_upsert_subscriber(UUID, TEXT, TEXT, TEXT, TEXT, JSONB, TEXT) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_platform_delete_subscriber(UUID) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_platform_bulk_subscribers(UUID[], TEXT) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_platform_get_announcement_delivery_recipients(UUID, BOOLEAN) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_platform_record_announcement_delivery(UUID, UUID, TEXT, TEXT, TEXT) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_platform_list_announcement_deliveries(UUID) TO postgres, service_role;

COMMIT;
