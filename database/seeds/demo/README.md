# Optional Demo Seeds (`database/seeds/demo/`)

Contains optional sample workspace data (`work_sprints`, `work_boards`, `work_items`, `calendar_events`, `support_tickets`, `it_support_tickets`, `partner_invoices`).

These files are **not** executed automatically on new server deployments (`run_migrations.py`, `vps_cd_backend.sh`, or Docker `app-migrations.sh`). Only core system configuration, RBAC roles/permissions, unified lookups, bootstrap corporate accounts (`owner@shamiit.com`, `ops@shamiit.com`), and starter plans/partners run during deployment.
