-- =============================================================================
-- Migration 112: Platform Messaging Compatibility & Master/Platform User Bridge
-- Ensures direct messaging works seamlessly whether opening a thread by
-- thread_id OR by peer user_id (including master_users staff members).
-- =============================================================================

BEGIN;

CREATE OR REPLACE FUNCTION public.fn_platform_compat_msg_conversations(p_user_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_items JSONB;
BEGIN
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', t.id,
        'name', COALESCE(NULLIF(t.title, ''), (
            SELECT STRING_AGG(pu.full_name, ', ')
            FROM public.platform_message_participants mp2
            JOIN public.platform_users pu ON pu.id = mp2.platform_user_id
            WHERE mp2.thread_id = t.id AND mp2.platform_user_id <> p_user_id
        ), 'Platform Team'),
        'avatar_url', COALESCE(t.avatar_url, (
            SELECT pu.avatar_url
            FROM public.platform_message_participants mp2
            JOIN public.platform_users pu ON pu.id = mp2.platform_user_id
            WHERE mp2.thread_id = t.id AND mp2.platform_user_id <> p_user_id
            LIMIT 1
        )),
        'type', CASE WHEN t.is_group THEN 'group' ELSE 'direct' END,
        'last_message', COALESCE((SELECT content FROM public.platform_messages m WHERE m.thread_id = t.id AND m.deleted_at IS NULL ORDER BY m.created_at DESC LIMIT 1), 'No messages yet'),
        'last_message_time', t.last_message_at,
        'unread_count', 0,
        'role', CASE WHEN t.is_group THEN 'group' ELSE COALESCE((
            SELECT COALESCE(NULLIF(BTRIM(pu.designation), ''), CASE WHEN pu.is_platform_owner THEN 'Platform Owner' ELSE 'Platform Staff' END)
            FROM public.platform_message_participants mp2
            JOIN public.platform_users pu ON pu.id = mp2.platform_user_id
            WHERE mp2.thread_id = t.id AND mp2.platform_user_id <> p_user_id
            LIMIT 1
        ), 'staff') END,
        'email', CASE WHEN t.is_group THEN NULL ELSE (
            SELECT pu.email
            FROM public.platform_message_participants mp2
            JOIN public.platform_users pu ON pu.id = mp2.platform_user_id
            WHERE mp2.thread_id = t.id AND mp2.platform_user_id <> p_user_id
            LIMIT 1
        ) END,
        'phone', CASE WHEN t.is_group THEN NULL ELSE (
            SELECT pu.phone
            FROM public.platform_message_participants mp2
            JOIN public.platform_users pu ON pu.id = mp2.platform_user_id
            WHERE mp2.thread_id = t.id AND mp2.platform_user_id <> p_user_id
            LIMIT 1
        ) END,
        'is_verified', TRUE,
        'is_online', TRUE,
        'description', COALESCE(t.description, '')
    ) ORDER BY t.last_message_at DESC), '[]'::jsonb)
    INTO v_items
    FROM public.platform_message_threads t
    WHERE EXISTS (SELECT 1 FROM public.platform_message_participants mp WHERE mp.thread_id = t.id AND mp.platform_user_id = p_user_id);

    RETURN v_items;
END;
$function$;

CREATE OR REPLACE FUNCTION public.fn_platform_compat_msg_chat(p_chat_id uuid, p_user_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_items JSONB;
    v_tid UUID := p_chat_id;
BEGIN
    -- If p_chat_id is a peer user id (direct chat clicked from New Message), resolve existing 1:1 thread
    IF NOT EXISTS (SELECT 1 FROM public.platform_message_threads WHERE id = p_chat_id) THEN
        SELECT t.id INTO v_tid
        FROM public.platform_message_threads t
        WHERE t.is_group = FALSE
          AND EXISTS (SELECT 1 FROM public.platform_message_participants mp1 WHERE mp1.thread_id = t.id AND mp1.platform_user_id = p_user_id)
          AND EXISTS (
              SELECT 1 FROM public.platform_message_participants mp2
              JOIN public.platform_users pu2 ON pu2.id = mp2.platform_user_id
              LEFT JOIN public.master_users mu2 ON LOWER(BTRIM(mu2.email)) = LOWER(BTRIM(pu2.email))
              WHERE mp2.thread_id = t.id
                AND (mp2.platform_user_id = p_chat_id OR mu2.id = p_chat_id OR mu2.auth_user_id = p_chat_id)
          )
        LIMIT 1;
        IF v_tid IS NULL THEN
            RETURN '[]'::jsonb;
        END IF;
    END IF;

    IF NOT EXISTS (SELECT 1 FROM public.platform_message_participants WHERE thread_id = v_tid AND platform_user_id = p_user_id) THEN
        RETURN '[]'::jsonb;
    END IF;

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', m.id,
        'sender_id', m.sender_id,
        'content', m.content,
        'attachment_url', m.attachment_url,
        'file_name', m.file_name,
        'file_size', m.file_size,
        'message_type', COALESCE(m.message_type, 'text'),
        'reply_to_id', m.reply_to_id,
        'reactions', COALESCE(m.reactions, '{}'::jsonb),
        'is_pinned', COALESCE(m.is_pinned, FALSE),
        'is_read', TRUE,
        'created_at', m.created_at,
        'profiles', jsonb_build_object(
            'full_name', COALESCE(pu.full_name, 'Platform Staff'),
            'avatar_url', pu.avatar_url,
            'role', COALESCE(NULLIF(BTRIM(pu.designation), ''), 'Platform Staff'),
            'email', pu.email,
            'phone', pu.phone
        )
    ) ORDER BY m.created_at ASC), '[]'::jsonb)
    INTO v_items
    FROM public.platform_messages m
    JOIN public.platform_users pu ON pu.id = m.sender_id
    WHERE m.thread_id = v_tid AND m.deleted_at IS NULL;

    RETURN v_items;
END;
$function$;

CREATE OR REPLACE FUNCTION public.fn_platform_compat_msg_send(p_sender_id uuid, p_chat_id uuid, p_content text, p_msg_type text DEFAULT 'text'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_tid UUID := p_chat_id;
    v_mid UUID := gen_random_uuid();
    v_peer_id UUID;
    v_mu RECORD;
BEGIN
    IF NOT EXISTS (SELECT 1 FROM public.platform_message_threads WHERE id = p_chat_id) THEN
        SELECT id INTO v_peer_id FROM public.platform_users WHERE id = p_chat_id LIMIT 1;

        -- Bridge master_users peer seamlessly into platform_users if not yet present
        IF v_peer_id IS NULL THEN
            SELECT * INTO v_mu
            FROM public.master_users
            WHERE deleted_at IS NULL AND (id = p_chat_id OR auth_user_id = p_chat_id)
            LIMIT 1;
            IF FOUND THEN
                SELECT id INTO v_peer_id
                FROM public.platform_users
                WHERE LOWER(BTRIM(email)) = LOWER(BTRIM(v_mu.email))
                LIMIT 1;
                IF v_peer_id IS NULL THEN
                    v_peer_id := COALESCE(v_mu.auth_user_id, v_mu.id);
                    INSERT INTO public.platform_users (id, email, full_name, phone, avatar_url, department, designation, is_platform_owner, status)
                    VALUES (
                        v_peer_id,
                        LOWER(BTRIM(v_mu.email)),
                        COALESCE(NULLIF(BTRIM(v_mu.full_name), ''), SPLIT_PART(v_mu.email, '@', 1)),
                        v_mu.phone,
                        v_mu.avatar_url,
                        COALESCE(NULLIF(BTRIM(v_mu.department), ''), 'SHAMIIT HQ'),
                        COALESCE(NULLIF(BTRIM(v_mu.designation), ''), 'Platform Staff'),
                        COALESCE(v_mu.is_company_owner, FALSE),
                        'active'
                    )
                    ON CONFLICT (id) DO NOTHING;
                END IF;
            END IF;
        END IF;

        IF v_peer_id IS NOT NULL THEN
            SELECT t.id INTO v_tid
            FROM public.platform_message_threads t
            WHERE t.is_group = FALSE
              AND EXISTS (SELECT 1 FROM public.platform_message_participants mp1 WHERE mp1.thread_id = t.id AND mp1.platform_user_id = p_sender_id)
              AND EXISTS (SELECT 1 FROM public.platform_message_participants mp2 WHERE mp2.thread_id = t.id AND mp2.platform_user_id = v_peer_id)
            LIMIT 1;
            IF v_tid IS NULL THEN
                v_tid := gen_random_uuid();
                INSERT INTO public.platform_message_threads (id, is_group, created_by) VALUES (v_tid, FALSE, p_sender_id);
                INSERT INTO public.platform_message_participants (thread_id, platform_user_id)
                VALUES (v_tid, p_sender_id), (v_tid, v_peer_id)
                ON CONFLICT DO NOTHING;
            END IF;
        ELSE
            RETURN jsonb_build_object('success', FALSE, 'error', 'Chat thread not found');
        END IF;
    END IF;

    INSERT INTO public.platform_messages (id, thread_id, sender_id, content, message_type)
    VALUES (v_mid, v_tid, p_sender_id, p_content, COALESCE(NULLIF(p_msg_type, ''), 'text'));

    UPDATE public.platform_message_threads SET last_message_at = NOW() WHERE id = v_tid;
    RETURN jsonb_build_object('success', TRUE, 'id', v_mid, 'thread_id', v_tid);
END;
$function$;

COMMIT;
