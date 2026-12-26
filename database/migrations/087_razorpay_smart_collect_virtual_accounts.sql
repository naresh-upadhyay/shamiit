-- ============================================================================
-- Migration 087: Razorpay Smart Collect (Virtual Accounts for NEFT / RTGS / IMPS)
-- ============================================================================
BEGIN;

ALTER TABLE public.partner_payments
    ADD COLUMN IF NOT EXISTS gateway_virtual_account_id TEXT NULL,
    ADD COLUMN IF NOT EXISTS virtual_account_json JSONB NOT NULL DEFAULT '{}'::jsonb;

DO $$
BEGIN
    ALTER TABLE public.partner_payments DROP CONSTRAINT IF EXISTS partner_payments_payment_method_check;
    ALTER TABLE public.partner_payments
        ADD CONSTRAINT partner_payments_payment_method_check
        CHECK (payment_method IN ('upi', 'card', 'netbanking', 'bank_transfer', 'smart_collect', 'razorpay'));
EXCEPTION WHEN OTHERS THEN
    NULL;
END $$;

CREATE INDEX IF NOT EXISTS idx_partner_payments_va_id
    ON public.partner_payments (gateway_virtual_account_id)
    WHERE gateway_virtual_account_id IS NOT NULL;

CREATE TABLE IF NOT EXISTS public.razorpay_virtual_accounts (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    gateway_va_id TEXT NOT NULL UNIQUE,
    scope TEXT NOT NULL CHECK (scope IN ('partner_onboarding', 'subscription_invoice', 'shop_order')),
    reference_id TEXT NOT NULL,
    institute_id UUID NULL REFERENCES public.master_partners(id) ON DELETE SET NULL,
    account_number TEXT NOT NULL DEFAULT '',
    ifsc TEXT NOT NULL DEFAULT '',
    bank_name TEXT NOT NULL DEFAULT '',
    beneficiary_name TEXT NOT NULL DEFAULT '',
    vpa TEXT NOT NULL DEFAULT '',
    amount_expected NUMERIC(12,2) NOT NULL DEFAULT 0.00,
    amount_paid NUMERIC(12,2) NOT NULL DEFAULT 0.00,
    currency TEXT NOT NULL DEFAULT 'INR',
    status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'paid', 'partially_paid', 'closed')),
    last_payment_id TEXT NULL,
    last_utr TEXT NULL,
    raw_payload JSONB NOT NULL DEFAULT '{}'::jsonb,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    closed_at TIMESTAMPTZ NULL
);

CREATE INDEX IF NOT EXISTS idx_rzp_va_scope_ref
    ON public.razorpay_virtual_accounts (scope, reference_id, created_at DESC);

ALTER TABLE public.razorpay_virtual_accounts ENABLE ROW LEVEL SECURITY;

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_policies
        WHERE schemaname = 'public'
          AND tablename = 'razorpay_virtual_accounts'
          AND policyname = 'razorpay_virtual_accounts_service_role_all'
    ) THEN
        CREATE POLICY razorpay_virtual_accounts_service_role_all
            ON public.razorpay_virtual_accounts
            FOR ALL TO service_role USING (true) WITH CHECK (true);
    END IF;
END $$;

COMMIT;
