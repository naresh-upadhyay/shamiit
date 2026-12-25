-- Migration 075: Public Newsletter Subscribers & Compatibility Hardening
BEGIN;

CREATE TABLE IF NOT EXISTS public.website_newsletter_subscribers (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    email TEXT NOT NULL UNIQUE,
    full_name TEXT,
    source_page TEXT DEFAULT 'careers',
    status TEXT NOT NULL DEFAULT 'subscribed',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_website_newsletter_email_lower
    ON public.website_newsletter_subscribers (LOWER(email));

ALTER TABLE public.website_newsletter_subscribers ENABLE ROW LEVEL SECURITY;

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_policies
        WHERE schemaname = 'public' AND tablename = 'website_newsletter_subscribers' AND policyname = 'newsletter_service_all'
    ) THEN
        CREATE POLICY newsletter_service_all ON public.website_newsletter_subscribers
            FOR ALL TO service_role USING (true) WITH CHECK (true);
    END IF;
END $$;

COMMIT;
