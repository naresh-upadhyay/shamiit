-- 007: Supabase Auth (GoTrue) User Mapping & Supabase File Storage Registry
ALTER TABLE public.master_users
    ADD COLUMN IF NOT EXISTS auth_user_id UUID;

CREATE INDEX IF NOT EXISTS idx_master_users_auth_user_id ON public.master_users (auth_user_id);

-- Registry indexing every object stored in Supabase Storage buckets
CREATE TABLE IF NOT EXISTS public.master_storage_files (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    bucket TEXT NOT NULL DEFAULT 'master-assets',
    object_path TEXT NOT NULL,
    original_filename TEXT NOT NULL,
    content_type TEXT NOT NULL DEFAULT 'application/octet-stream',
    size_bytes BIGINT NOT NULL DEFAULT 0,
    public_url TEXT NOT NULL,
    category TEXT NOT NULL DEFAULT 'general',
    partner_id UUID REFERENCES public.master_partners(id) ON DELETE CASCADE,
    uploaded_by UUID REFERENCES public.master_users(id) ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (bucket, object_path)
);

CREATE INDEX IF NOT EXISTS idx_master_storage_partner ON public.master_storage_files (partner_id, category);

-- Note: Supabase Storage buckets (master-assets, partner-agreements, avatars)
-- are provisioned via Storage API at master-api startup once storage-api migrations finish.

-- Grant API & PostgREST roles clean access on public tables
GRANT USAGE ON SCHEMA public TO anon, authenticated, service_role;
GRANT ALL ON ALL TABLES IN SCHEMA public TO anon, authenticated, service_role;
GRANT ALL ON ALL SEQUENCES IN SCHEMA public TO anon, authenticated, service_role;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA public TO anon, authenticated, service_role;
