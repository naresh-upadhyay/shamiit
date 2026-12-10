-- 008: EduSHAMIIT Parity Extensions, Enums, Pre-migration Cleanup & Sequences
CREATE EXTENSION IF NOT EXISTS pg_trgm WITH SCHEMA extensions;
CREATE EXTENSION IF NOT EXISTS btree_gin WITH SCHEMA extensions;
CREATE EXTENSION IF NOT EXISTS unaccent WITH SCHEMA extensions;
CREATE EXTENSION IF NOT EXISTS vector WITH SCHEMA extensions;

-- Upgrade minimal prototype tables from 002/004/005 to full EduSHAMIIT schemas (preserving master_* & partner_* tables)
DROP TABLE IF EXISTS public.hr_policies CASCADE;
DROP TABLE IF EXISTS public.live_chat_messages CASCADE;
DROP TABLE IF EXISTS public.live_chat_conversations CASCADE;
DROP TABLE IF EXISTS public.contact_queries CASCADE;
DROP TABLE IF EXISTS public.work_item_links CASCADE;
DROP TABLE IF EXISTS public.work_item_comments CASCADE;
DROP TABLE IF EXISTS public.work_items CASCADE;
DROP TABLE IF EXISTS public.work_sprints CASCADE;
DROP TABLE IF EXISTS public.api_request_logs CASCADE;
DROP TABLE IF EXISTS public.notifications CASCADE;
DROP TABLE IF EXISTS public.announcements CASCADE;
DROP TABLE IF EXISTS public.lookup_values CASCADE;
DROP TABLE IF EXISTS public.lookup_keys CASCADE;



CREATE SEQUENCE IF NOT EXISTS public.seq_comm_queue_code;
