#!/bin/bash
set -e

echo ">>> Checking internal Supabase database..."
PGPASSWORD="$POSTGRES_PASSWORD" psql -v ON_ERROR_STOP=0 --username "supabase_admin" --dbname "postgres" <<EOSQL
  CREATE DATABASE _supabase;
EOSQL

echo ">>> Ensuring schemas, tracking table & search_path..."
PGPASSWORD="$POSTGRES_PASSWORD" psql -v ON_ERROR_STOP=0 --username "supabase_admin" --dbname "$POSTGRES_DB" <<EOSQL
  CREATE SCHEMA IF NOT EXISTS public;
  GRANT ALL ON SCHEMA public TO postgres;
  GRANT ALL ON SCHEMA public TO anon;
  GRANT ALL ON SCHEMA public TO authenticated;
  GRANT ALL ON SCHEMA public TO service_role;
  ALTER DATABASE "$POSTGRES_DB" SET search_path TO public, auth, extensions, storage;
  ALTER ROLE supabase_admin SET search_path TO "\$user", public, auth, extensions, storage;
  ALTER ROLE postgres SET search_path TO "\$user", public, auth, extensions, storage;
  CREATE TABLE IF NOT EXISTS public.schema_migrations (
      version TEXT PRIMARY KEY,
      applied_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
      checksum TEXT
  );
  ALTER TABLE public.schema_migrations ADD COLUMN IF NOT EXISTS checksum TEXT;
EOSQL

echo ">>> Running SHAMIIT Master ordered SQL migrations..."
if [ -d "/docker-entrypoint-initdb.d/app-migrations" ]; then
    for f in $(ls /docker-entrypoint-initdb.d/app-migrations/*.sql | sort); do
        fname=$(basename "$f")
        echo ">>> Executing $fname..."
        csum=$(sha256sum "$f" | awk '{print $1}')
        if grep -qiE '\bCONCURRENTLY\b' "$f"; then
            PGPASSWORD="$POSTGRES_PASSWORD" psql -v ON_ERROR_STOP=1 --username "supabase_admin" --dbname "$POSTGRES_DB" -f "$f"
        else
            PGPASSWORD="$POSTGRES_PASSWORD" psql -v ON_ERROR_STOP=1 --single-transaction --username "supabase_admin" --dbname "$POSTGRES_DB" -f "$f"
        fi
        PGPASSWORD="$POSTGRES_PASSWORD" psql -v ON_ERROR_STOP=1 --username "supabase_admin" --dbname "$POSTGRES_DB" \
            -c "INSERT INTO public.schema_migrations (version, checksum) VALUES ('$fname', '$csum') ON CONFLICT (version) DO UPDATE SET checksum = EXCLUDED.checksum;"
    done
fi
echo ">>> SHAMIIT Master Supabase migrations completed."
