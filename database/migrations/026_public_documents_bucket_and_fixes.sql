-- Migration 026: Ensure Supabase Storage 'documents' bucket is public so /storage/v1/object/public/documents/... loads cleanly in browser previews and new-tab views.
INSERT INTO storage.buckets (id, name, public)
VALUES ('documents', 'documents', TRUE)
ON CONFLICT (id) DO UPDATE SET public = TRUE;
