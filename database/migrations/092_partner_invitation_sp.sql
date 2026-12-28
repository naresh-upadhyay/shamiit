-- ============================================================================
-- Migration 092: Stored Procedure for Partner Activation Invitation Creation
-- ============================================================================
BEGIN;

CREATE OR REPLACE FUNCTION public.fn_partner_create_invitation(
    p_partner_id UUID,
    p_email TEXT,
    p_full_name TEXT,
    p_phone TEXT,
    p_token_hash TEXT
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_id UUID;
BEGIN
    INSERT INTO public.partner_invitations (
        partner_id, email, full_name, phone, token_hash, expires_at
    ) VALUES (
        p_partner_id, LOWER(BTRIM(p_email)), BTRIM(p_full_name), BTRIM(COALESCE(p_phone, '')), p_token_hash, NOW() + INTERVAL '7 days'
    )
    RETURNING id INTO v_id;
    RETURN v_id;
END;
$$;

GRANT EXECUTE ON FUNCTION public.fn_partner_create_invitation(UUID, TEXT, TEXT, TEXT, TEXT) TO postgres, service_role;

COMMIT;
