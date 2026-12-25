-- Migration 059: Add partner_id, institute_id & request_host telemetry columns to api_request_logs
-- Matches EduSHAMIIT schema and supports full proxy-aware client IP + host logging in main.py

BEGIN;

ALTER TABLE IF EXISTS public.api_request_logs
    ADD COLUMN IF NOT EXISTS partner_id UUID,
    ADD COLUMN IF NOT EXISTS institute_id UUID,
    ADD COLUMN IF NOT EXISTS request_host TEXT;

CREATE INDEX IF NOT EXISTS idx_api_request_logs_partner_created
    ON public.api_request_logs (partner_id, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_api_request_logs_institute_created
    ON public.api_request_logs (institute_id, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_api_request_logs_host_created
    ON public.api_request_logs (request_host, created_at DESC);

COMMIT;
