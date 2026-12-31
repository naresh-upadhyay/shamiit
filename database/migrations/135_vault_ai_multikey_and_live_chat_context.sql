-- Migration 135: Multi-key safe Vault decryption helper + latest chronological Live Chat AI context + agent FK relaxation

ALTER TABLE IF EXISTS public.live_chat_conversations DROP CONSTRAINT IF EXISTS live_chat_conversations_assigned_agent_id_fkey;
ALTER TABLE IF EXISTS public.live_chat_messages DROP CONSTRAINT IF EXISTS live_chat_messages_sender_agent_id_fkey;
ALTER TABLE IF EXISTS public.live_chat_assignment_history DROP CONSTRAINT IF EXISTS live_chat_assignment_history_assigned_by_fkey;
ALTER TABLE IF EXISTS public.live_chat_assignment_history DROP CONSTRAINT IF EXISTS live_chat_assignment_history_new_agent_id_fkey;
ALTER TABLE IF EXISTS public.live_chat_assignment_history DROP CONSTRAINT IF EXISTS live_chat_assignment_history_previous_agent_id_fkey;

CREATE OR REPLACE FUNCTION public.fn_try_decrypt_vault_value(
    p_cipher BYTEA,
    p_keys TEXT[] DEFAULT ARRAY[]::TEXT[]
)
RETURNS TEXT
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_catalog'
AS $fn$
DECLARE
    v_k TEXT;
    v_plain TEXT;
BEGIN
    IF p_cipher IS NULL THEN
        RETURN NULL;
    END IF;
    FOREACH v_k IN ARRAY COALESCE(p_keys, ARRAY[]::TEXT[])
    LOOP
        CONTINUE WHEN v_k IS NULL OR BTRIM(v_k) = '';
        BEGIN
            v_plain := pgp_sym_decrypt(p_cipher, v_k)::TEXT;
            IF v_plain IS NOT NULL THEN
                RETURN v_plain;
            END IF;
        EXCEPTION WHEN OTHERS THEN
            NULL;
        END;
    END LOOP;
    RETURN NULL;
END;
$fn$;

REVOKE ALL ON FUNCTION public.fn_try_decrypt_vault_value(BYTEA, TEXT[]) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.fn_try_decrypt_vault_value(BYTEA, TEXT[]) TO service_role, postgres;


-- Fix fn_lc_get_ai_chat_context to return the LAST p_limit messages (preserving recent agent turns)
-- ordered chronologically ASC, including sender_name for seamless Agent <-> AI handover continuity.
CREATE OR REPLACE FUNCTION public.fn_lc_get_ai_chat_context(
    p_conversation_id UUID,
    p_institute_id UUID DEFAULT NULL,
    p_limit INTEGER DEFAULT 24
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $fn$
DECLARE
    v_hist JSONB := '[]'::jsonb;
    v_sch RECORD;
BEGIN
    SELECT COALESCE(jsonb_agg(sub.row_obj ORDER BY sub.created_at ASC, sub.id ASC), '[]'::jsonb)
    INTO v_hist
    FROM (
        SELECT
            m.id,
            m.created_at,
            jsonb_build_object(
                'sender_type', UPPER(COALESCE(m.sender_type, 'VISITOR')),
                'sender_name', COALESCE(NULLIF(TRIM(m.sender_name), ''), m.sender_type, 'Participant'),
                'body_text', m.body_text
            ) AS row_obj
        FROM public.live_chat_messages m
        WHERE m.conversation_id = p_conversation_id
          AND COALESCE(m.is_internal, FALSE) = FALSE
        ORDER BY m.created_at DESC, m.id DESC
        LIMIT GREATEST(1, COALESCE(p_limit, 24))
    ) sub;

    IF p_institute_id IS NOT NULL THEN
        SELECT name, phone, owner_email
        INTO v_sch
        FROM public.institutes
        WHERE id = p_institute_id
        LIMIT 1;
    END IF;

    RETURN jsonb_build_object(
        'history', v_hist,
        'institution', jsonb_build_object(
            'name', COALESCE(NULLIF(TRIM(v_sch.name), ''), 'SHAMIIT'),
            'support_phone', COALESCE(NULLIF(TRIM(v_sch.phone), ''), '+91 98765 43210'),
            'support_email', COALESCE(NULLIF(TRIM(v_sch.owner_email), ''), 'support@shamiit.com')
        )
    );
END;
$fn$;
