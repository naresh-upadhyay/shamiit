-- Migration 026: Ensure Supabase Storage 'documents' bucket is public so /storage/v1/object/public/documents/... loads cleanly in browser previews and new-tab views.
DO $$
BEGIN
    IF to_regclass('storage.buckets') IS NOT NULL THEN
        IF EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='storage' AND table_name='buckets' AND column_name='public') THEN
            INSERT INTO storage.buckets (id, name, public)
            VALUES ('documents', 'documents', TRUE)
            ON CONFLICT (id) DO UPDATE SET public = TRUE;
        ELSE
            INSERT INTO storage.buckets (id, name)
            VALUES ('documents', 'documents')
            ON CONFLICT (id) DO NOTHING;
        END IF;
    END IF;
END $$;
