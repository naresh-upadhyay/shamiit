#!/bin/bash
set -e
cd /root/shamiit-master

docker compose up -d --no-build --remove-orphans \
  master-db master-pgbouncer master-auth master-rest master-imgproxy master-storage \
  master-kong master-redis master-docker-proxy master-minio

docker rm -f shamiit-master-studio shamiit-master-meta >/dev/null 2>&1 || true

echo ">>> Applying pending database migrations idempotently..."
PG_PW=$(grep "^POSTGRES_PASSWORD=" .env | head -n1 | cut -d= -f2- | tr -d "\r\n")
for i in $(seq 1 30); do
  if docker exec shamiit-master-db pg_isready -U postgres >/dev/null 2>&1; then
    break
  fi
  sleep 2
done

HAS_SM=$(docker exec shamiit-master-db psql -U postgres -d postgres -tAc "SELECT 1 FROM pg_tables WHERE schemaname='public' AND tablename='schema_migrations' LIMIT 1;" || true)
if [ "$HAS_SM" != "1" ]; then
  docker exec -e PGPASSWORD="$PG_PW" shamiit-master-db psql -h 127.0.0.1 -U supabase_admin -d postgres -v ON_ERROR_STOP=1 \
    -c "CREATE TABLE IF NOT EXISTS public.schema_migrations (version text PRIMARY KEY, applied_at timestamptz NOT NULL DEFAULT now(), checksum text);" \
  || docker exec shamiit-master-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 \
    -c "CREATE TABLE IF NOT EXISTS public.schema_migrations (version text PRIMARY KEY, applied_at timestamptz NOT NULL DEFAULT now(), checksum text);"
else
  HAS_CHECKSUM=$(docker exec shamiit-master-db psql -U postgres -d postgres -tAc "SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='schema_migrations' AND column_name='checksum' LIMIT 1;" || true)
  if [ "$HAS_CHECKSUM" != "1" ]; then
    SM_OWNER=$(docker exec shamiit-master-db psql -U postgres -d postgres -tAc "SELECT tableowner FROM pg_tables WHERE schemaname='public' AND tablename='schema_migrations' LIMIT 1;" || true)
    ( [ -n "$SM_OWNER" ] && docker exec shamiit-master-db psql -U "$SM_OWNER" -d postgres -v ON_ERROR_STOP=1 -c "ALTER TABLE public.schema_migrations ADD COLUMN IF NOT EXISTS checksum text;" ) \
    || docker exec -e PGPASSWORD="$PG_PW" shamiit-master-db psql -h 127.0.0.1 -U supabase_admin -d postgres -v ON_ERROR_STOP=1 -c "ALTER TABLE public.schema_migrations ADD COLUMN IF NOT EXISTS checksum text;" \
    || docker exec shamiit-master-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -c "ALTER TABLE public.schema_migrations ADD COLUMN IF NOT EXISTS checksum text;"
  fi
fi
SM_OWNER=$(docker exec shamiit-master-db psql -U postgres -d postgres -tAc "SELECT tableowner FROM pg_tables WHERE schemaname='public' AND tablename='schema_migrations' LIMIT 1;" || true)
docker exec -e PGPASSWORD="$PG_PW" shamiit-master-db psql -h 127.0.0.1 -U supabase_admin -d postgres -c "GRANT ALL ON TABLE public.schema_migrations TO supabase_admin, postgres;" >/dev/null 2>&1 \
|| { [ -n "$SM_OWNER" ] && docker exec shamiit-master-db psql -U "$SM_OWNER" -d postgres -c "GRANT ALL ON TABLE public.schema_migrations TO supabase_admin, postgres;" >/dev/null 2>&1; } \
|| docker exec shamiit-master-db psql -U postgres -d postgres -c "GRANT ALL ON TABLE public.schema_migrations TO supabase_admin, postgres;" >/dev/null 2>&1 || true

BASE_DONE=$(docker exec shamiit-master-db psql -U postgres -d postgres -tAc "SELECT CASE WHEN to_regclass('public.master_users') IS NOT NULL AND to_regclass('public.platform_lookup_keys') IS NOT NULL THEN 1 ELSE 0 END;" || echo 0)
if [ "$BASE_DONE" = "1" ]; then
  for base_mf in \
    001_extensions_schemas_and_storage.sql \
    002_company_control_plane_tables.sql \
    003_workspace_comms_work_hr_and_ops_tables.sql \
    004_constraints_and_indexes.sql \
    005_functions_views_and_triggers.sql \
    006_rls_policies_and_grants.sql \
    007_system_config_lookups_and_owner_bootstrap.sql; do
    docker exec -e PGPASSWORD="$PG_PW" shamiit-master-db psql -h 127.0.0.1 -U supabase_admin -d postgres \
      -c "INSERT INTO public.schema_migrations (version) VALUES ('$base_mf') ON CONFLICT (version) DO NOTHING;" >/dev/null 2>&1 \
    || docker exec shamiit-master-db psql -U "${SM_OWNER:-postgres}" -d postgres \
      -c "INSERT INTO public.schema_migrations (version) VALUES ('$base_mf') ON CONFLICT (version) DO NOTHING;" >/dev/null
  done
fi

PENDING_MIGS=0
for mf in /root/shamiit-master/database/migrations/*.sql; do
  [ -f "$mf" ] || continue
  bname=$(basename "$mf")
  APPLIED=$(docker exec shamiit-master-db psql -U postgres -d postgres -tAc "SELECT 1 FROM public.schema_migrations WHERE version='$bname' LIMIT 1;" || true)
  if [ "$APPLIED" != "1" ]; then
    PENDING_MIGS=$((PENDING_MIGS + 1))
  fi
done

if [ "$PENDING_MIGS" -gt 0 ]; then
  echo ">>> $PENDING_MIGS pending migration(s) detected; capturing pre-migration pg_dump checkpoint..."
  mkdir -p /root/shamiit-master/volumes/assets/backups
  if [ -f /root/shamiit-master/volumes/assets/backups/pre_migration_latest.dump ]; then
    mv -f /root/shamiit-master/volumes/assets/backups/pre_migration_latest.dump /root/shamiit-master/volumes/assets/backups/pre_migration_previous.dump || true
  fi
  if ! docker exec -e PGPASSWORD="$PG_PW" shamiit-master-db pg_dump -h 127.0.0.1 -U supabase_admin -d postgres -Fc --no-owner --no-acl > /root/shamiit-master/volumes/assets/backups/pre_migration_latest.dump; then
    echo "ERROR: Pre-migration pg_dump failed! Aborting deployment." >&2
    exit 1
  fi
  if [ ! -s /root/shamiit-master/volumes/assets/backups/pre_migration_latest.dump ]; then
    echo "ERROR: Pre-migration pg_dump output is empty! Aborting deployment." >&2
    exit 1
  fi
fi

for mf in /root/shamiit-master/database/migrations/*.sql; do
  [ -f "$mf" ] || continue
  bname=$(basename "$mf")
  APPLIED=$(docker exec shamiit-master-db psql -U postgres -d postgres -tAc "SELECT 1 FROM public.schema_migrations WHERE version='$bname' LIMIT 1;" || true)
  if [ "$APPLIED" != "1" ]; then
    echo "Applying migration $bname..."
    csum=$(sha256sum "$mf" | awk '{print $1}')
    if grep -qiE '\bCONCURRENTLY\b' "$mf"; then
      docker exec -i -e PGPASSWORD="$PG_PW" shamiit-master-db psql -h 127.0.0.1 -U supabase_admin -d postgres -v ON_ERROR_STOP=1 < "$mf"
    else
      docker exec -i -e PGPASSWORD="$PG_PW" shamiit-master-db psql -h 127.0.0.1 -U supabase_admin -d postgres -v ON_ERROR_STOP=1 --single-transaction < "$mf"
    fi
    docker exec -e PGPASSWORD="$PG_PW" shamiit-master-db psql -h 127.0.0.1 -U supabase_admin -d postgres \
      -v ON_ERROR_STOP=1 \
      -c "INSERT INTO public.schema_migrations (version, checksum) VALUES ('$bname', '$csum') ON CONFLICT (version) DO UPDATE SET checksum = EXCLUDED.checksum;" 2>/dev/null \
    || docker exec shamiit-master-db psql -U "${SM_OWNER:-postgres}" -d postgres \
      -v ON_ERROR_STOP=1 \
      -c "INSERT INTO public.schema_migrations (version, checksum) VALUES ('$bname', '$csum') ON CONFLICT (version) DO UPDATE SET checksum = EXCLUDED.checksum;"
  fi
done

# Invalidate SSR SEO cache in Redis on every deploy so DB migrations & content updates reflect immediately
docker exec shamiit-master-redis sh -c 'redis-cli -a "$REDIS_PASSWORD" --no-auth-warning --scan --pattern "seo_ssr:*" | xargs -r redis-cli -a "$REDIS_PASSWORD" --no-auth-warning del' >/dev/null 2>&1 || true

if [ -f /root/shamiit-master/deploy/shamiit_ssl_agent.py ]; then
  if ! cmp -s /root/shamiit-master/deploy/shamiit_ssl_agent.py /usr/local/bin/shamiit_ssl_agent.py 2>/dev/null; then
    install -m 0755 /root/shamiit-master/deploy/shamiit_ssl_agent.py /usr/local/bin/shamiit_ssl_agent.py
    systemctl restart shamiit-ssl-agent >/dev/null 2>&1 || true
    echo ">>> Updated & restarted /usr/local/bin/shamiit_ssl_agent.py"
  fi
fi

docker compose up -d --no-build --remove-orphans master-api master-livekit master-egress

echo ">>> Waiting for shamiit-master-api /health (up to 120s)..."
READY=0
for i in $(seq 1 40); do
  if docker exec shamiit-master-api curl -fsS --max-time 3 http://127.0.0.1:8000/health 2>/dev/null | grep -q "healthy"; then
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
if docker ps --format '{{.Names}}' | grep -q '^shamiit-master-nginx$'; then
  docker exec shamiit-master-nginx nginx -t
  docker compose up -d --no-build --no-deps master-nginx >/dev/null 2>&1 || true
  docker exec shamiit-master-nginx nginx -s reload >/dev/null 2>&1 || true
else
  docker compose up -d --no-build --no-deps master-nginx >/dev/null 2>&1 || true
fi

echo ">>> Running live Backend E2E smoke checks (/api/public/overview, website CMS & GoTrue auth)..."
curl -fsS --max-time 5 http://127.0.0.1:9000/api/public/overview | grep -qE "edushamiit_starter|edushamiit_premium|growth_partner"
curl -fsS --max-time 8 http://127.0.0.1:9000/api/public/website/bootstrap | grep -q '"success":true'
docker exec shamiit-master-api curl -fsS --max-time 5 http://master-auth:9999/health | grep -q "GoTrue"

BAD_STATUS=$(curl -s -o /dev/null -w "%{http_code}" --max-time 5 -X POST http://127.0.0.1:9000/api/auth/login -H "Content-Type: application/json" -d '{"email":"nonexistent-smoke@shamiit.invalid","password":"WrongPassword!"}')
test "$BAD_STATUS" = "401"

# Ephemeral isolated CI smoke user verifies live PostgreSQL + GoTrue + FastAPI auth without touching owner@shamiit.com
SMOKE_SUFFIX="$(date +%s)_$$"
SMOKE_EMAIL="ci-smoke-${SMOKE_SUFFIX}@shamiit.internal"
SMOKE_CODE="CI-SMOKE-${SMOKE_SUFFIX}"
SMOKE_PASS="CiSmoke#${SMOKE_SUFFIX}!"
cleanup_smoke_user() {
  docker exec -i shamiit-master-db psql -U postgres -d postgres -v email="$SMOKE_EMAIL" >/dev/null 2>&1 <<'EOSQL' || true
DELETE FROM public.master_login_history WHERE LOWER(email) = LOWER(:'email');
DELETE FROM public.master_audit_logs WHERE LOWER(actor_email) = LOWER(:'email');
DELETE FROM public.master_sessions WHERE user_id IN (SELECT id FROM public.master_users WHERE LOWER(email) = LOWER(:'email'));
DELETE FROM public.master_users WHERE LOWER(email) = LOWER(:'email');
DELETE FROM auth.users WHERE LOWER(email) = LOWER(:'email');
EOSQL
}
trap cleanup_smoke_user EXIT

docker exec -i shamiit-master-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -v code="$SMOKE_CODE" -v email="$SMOKE_EMAIL" -v pass="$SMOKE_PASS" >/dev/null <<'EOSQL'
INSERT INTO public.master_users (id, employee_code, email, password_hash, full_name, is_company_owner, status)
VALUES (gen_random_uuid(), :'code', :'email', crypt(:'pass', gen_salt('bf')), 'CI Smoke Verifier', FALSE, 'active');
EOSQL

curl -fsS --max-time 10 -X POST http://127.0.0.1:9000/api/auth/login \
  -H "Content-Type: application/json" \
  -d "{\"email\":\"${SMOKE_EMAIL}\",\"password\":\"${SMOKE_PASS}\"}" | grep -q "supabase_gotrue"

cleanup_smoke_user
trap - EXIT
echo "BACKEND_GOTRUE_SMOKE_OK"
docker image prune -f >/dev/null 2>&1 || true
