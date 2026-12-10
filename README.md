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

## CI/CD Workflows (`.github/workflows/`)
- `ci.yml`: Runs on every push and PR (Python compile + `pytest`, Docker Compose validation, Flutter analyze + widget tests, Flutter Web build check).
- `deploy-master-vps.yml`: Builds Flutter Web and deploys the full Supabase + FastAPI + Nginx stack to `/root/shamiit-master` on push to `main`.
- `deploy-web.yml`: Fast-path rebuild & rsync deploy of the Flutter Web bundle when `ui/**` changes.

### Required Repository Secrets for CD
- `VPS_HOST`: Target server IP or hostname
- `VPS_SSH_PRIVATE_KEY`: SSH private key for `root@${VPS_HOST}`
