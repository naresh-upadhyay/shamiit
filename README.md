# SHAMIIT — Master Company Portal & EduSHAMIIT B2B Partner Control Plane

Corporate website, Master B2B Partner Control Plane, and Company Operations Hub for **Shami Innovation and Technologies LLP (SHAMIIT, LLPIN: ABZ-3395)**.

## Architecture
- **Frontend (`ui/shamiit_core`, `ui/master_app`)**: Flutter Web (Material 3 + Riverpod + GoRouter + `fl_chart`), responsive across mobile, laptop, and desktop.
- **Backend (`api/`)**: FastAPI + asyncpg/psycopg2 + Redis + TOTP 2FA + RBAC + SSE AI Copilot.
- **Supabase Stack (`docker-compose.yml`, `volumes/`)**:
  - **Auth**: Supabase GoTrue (`master-auth`) synchronized with `public.master_users`.
  - **Database**: Supabase Postgres 15 (`master-db`) + PostgREST (`master-rest`) + Studio (`master-studio`).
  - **File Storage**: Supabase Storage API (`master-storage`) + ImgProxy (`master-imgproxy`) with `master-assets`, `partner-agreements`, and `avatars` buckets.
  - **Gateway & Edge**: Kong (`master-kong`) + Nginx (`master-nginx`).

## Quick Start (Local Docker)
```bash
cp .env.example .env
# Update secrets/keys in .env if deploying publicly
docker compose up -d --build
```
- **Portal UI**: `http://localhost:9080`
- **FastAPI Docs**: `http://localhost:9000/docs`
- **Supabase Studio**: `http://localhost:56323`

## Automated Verification
```bash
# Backend Pytest E2E
docker compose exec -T master-api python -m pytest -v tests/test_master_e2e.py

# Flutter Static Analysis & Multi-Viewport Widget Tests
cd ui/shamiit_core && flutter analyze --no-pub --no-fatal-infos
cd ../master_app && flutter analyze --no-pub --no-fatal-infos && flutter test --no-pub
```

## Chained CI/CD & Auto-Rollback Architecture (`.github/workflows/ci-cd.yml`)
All heavy builds (`flutter build web`, `docker build`) run on **GitHub Actions Runners** and store release packages as **GitHub Artifacts** (7-day retention), keeping the VPS completely lightweight with zero Flutter SDK or historical archive bloat.

1. **Chain 1 — CI Gate (`ci-backend`, `ci-flutter`)**:
   - Validates `docker compose config`, Python syntax, builds immutable `shamiit-master-api:latest` image, runs `flutter analyze` + multi-viewport `flutter test`, builds release Web assets, and uploads `master-api-image`, `master-infra-manifests`, and `master-web-dist` to **GitHub Artifacts**.
2. **Chain 2 — Backend CD (`cd-backend-deploy` → `cd-backend-rollback`)**:
   - Snapshots current `:latest` image to `:previous` + previous compose config, streams pre-built API image straight into Docker (`gunzip | docker load`), starts Supabase + API services (`--no-build`), and verifies `/health`, `/api/public/overview`, and GoTrue login.
   - On any failure, **`cd-backend-rollback`** automatically restores `:previous` and verifies `/health` 200 OK.
3. **Chain 3 — UI CD (`cd-ui-deploy` → `cd-ui-rollback`)**:
   - Runs strictly after Backend CD succeeds. Streams Web dist into staging, swaps `web` ↔ `web_previous` atomically, reloads Nginx, and verifies `/`, `main.dart.js`, `flutter_bootstrap.js`, `/health`, `/auth/v1/health`, and `/storage/v1/status`.
   - On any failure, **`cd-ui-rollback`** automatically restores `web_previous` and reloads Nginx.
4. **Manual 1-Click Rollback (`workflow_dispatch`)**:
   - Trigger `rollback-ui`, `rollback-backend`, or `rollback-both` directly from GitHub Actions.

### Required Repository Secrets for CD
- `VPS_HOST`: Target server IP or hostname
- `VPS_SSH_PRIVATE_KEY`: SSH private key (`-----BEGIN OPENSSH PRIVATE KEY----- ...`) authorized for `root@${VPS_HOST}`
