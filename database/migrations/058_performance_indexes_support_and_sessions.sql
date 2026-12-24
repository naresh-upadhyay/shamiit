-- Migration 058: Hot-path composite & partial indexes for Support Tickets and Central Identity sessions

CREATE INDEX IF NOT EXISTS idx_it_tickets_status_priority_updated
    ON public.it_support_tickets (status, priority, updated_at DESC);

CREATE INDEX IF NOT EXISTS idx_it_tickets_institute_status_updated
    ON public.it_support_tickets (institute_id, status, updated_at DESC);

CREATE INDEX IF NOT EXISTS idx_it_tickets_active_sla_due
    ON public.it_support_tickets (sla_due_at ASC)
    WHERE status NOT IN ('Resolved', 'Closed') AND sla_due_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_it_msg_ticket_type_created
    ON public.it_support_ticket_messages (ticket_id, message_type, created_at ASC);

CREATE INDEX IF NOT EXISTS idx_central_sessions_active_id
    ON public.central_sessions (id, expires_at DESC)
    WHERE is_revoked = FALSE;
