#!/bin/bash
set -e
cd /root/shamiit-master

docker compose up -d --no-build --remove-orphans \
  master-db master-auth master-rest master-imgproxy master-storage \
  master-meta master-kong master-redis

echo ">>> Applying pending database migrations idempotently..."
PG_PW=$(grep "^POSTGRES_PASSWORD=" .env | head -n1 | cut -d= -f2- | tr -d "\r")
for i in $(seq 1 30); do
  if docker exec shamiit-master-db pg_isready -U postgres >/dev/null 2>&1; then
    break
  fi
  sleep 2
done

docker exec shamiit-master-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 \
  -c "CREATE TABLE IF NOT EXISTS public.schema_migrations (version text PRIMARY KEY, applied_at timestamptz NOT NULL DEFAULT now());"

BASE_DONE=$(docker exec shamiit-master-db psql -U postgres -d postgres -tAc "SELECT CASE WHEN to_regclass('public.master_users') IS NOT NULL THEN 1 ELSE 0 END;" || echo 0)
if [ "$BASE_DONE" = "1" ]; then
  for base_mf in \
    001_extensions_and_auth.sql \
    002_system_lookups_vault.sql \
    003_partners_registry_and_billing.sql \
    004_workspace_calendar_chat_work.sql \
    005_leaderboard_xp_and_hr.sql \
    006_seeds_company_owner_and_defaults.sql \
    007_supabase_auth_and_storage.sql; do
    docker exec shamiit-master-db psql -U postgres -d postgres \
      -c "INSERT INTO public.schema_migrations (version) VALUES ('$base_mf') ON CONFLICT (version) DO NOTHING;" >/dev/null
  done
fi

for mf in $(ls /root/shamiit-master/database/migrations/*.sql | sort); do
  bname=$(basename "$mf")
  APPLIED=$(docker exec shamiit-master-db psql -U postgres -d postgres -tAc "SELECT 1 FROM public.schema_migrations WHERE version='$bname' LIMIT 1;" || true)
  if [ "$APPLIED" != "1" ]; then
    echo "Applying migration $bname..."
    docker exec -i -e PGPASSWORD="$PG_PW" shamiit-master-db psql -h 127.0.0.1 -U supabase_admin -d postgres -v ON_ERROR_STOP=1 < "$mf"
    docker exec shamiit-master-db psql -U postgres -d postgres \
      -c "INSERT INTO public.schema_migrations (version) VALUES ('$bname') ON CONFLICT (version) DO NOTHING;"
  fi
done

docker compose up -d --no-build --remove-orphans master-api master-studio

echo ">>> Waiting for shamiit-master-api /health (up to 120s)..."
READY=0
for i in $(seq 1 40); do
  if docker exec shamiit-master-api curl -fsS --max-time 3 http://127.0.0.1:8000/health | grep -q "healthy"; then
    READY=1
    break
  fi
  sleep 3
done
if [ "$READY" != "1" ]; then
  echo "ERROR: shamiit-master-api failed health check"
  docker logs --tail 80 shamiit-master-api || true
  exit 1
fi
docker compose exec -T master-nginx nginx -s reload >/dev/null 2>&1 || true

echo ">>> Running live Backend E2E smoke checks (/api/public/overview & GoTrue auth)..."
curl -fsS --max-time 5 http://127.0.0.1:9000/api/public/overview | grep -q "growth_partner"
curl -fsS --max-time 8 -X POST http://127.0.0.1:9000/api/auth/login -H "Content-Type: application/json" -d '{"email":"owner@shamiit.com","password":"ShamiitOwner#2026!"}' | grep -q "supabase_gotrue"
echo "BACKEND_GOTRUE_SMOKE_OK"
docker image prune -f >/dev/null 2>&1 || true
