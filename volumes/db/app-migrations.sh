#!/bin/bash
set -e

echo ">>> Checking internal Supabase database..."
PGPASSWORD="$POSTGRES_PASSWORD" psql -v ON_ERROR_STOP=0 --username "supabase_admin" --dbname "postgres" <<EOSQL
  CREATE DATABASE _supabase;
EOSQL

echo ">>> Ensuring schemas, roles, extensions search_path & storage buckets..."
PGPASSWORD="$POSTGRES_PASSWORD" psql -v ON_ERROR_STOP=0 --username "supabase_admin" --dbname "$POSTGRES_DB" <<EOSQL
  CREATE SCHEMA IF NOT EXISTS public;
  GRANT ALL ON SCHEMA public TO postgres;
  GRANT ALL ON SCHEMA public TO anon;
  GRANT ALL ON SCHEMA public TO authenticated;
  GRANT ALL ON SCHEMA public TO service_role;
  ALTER DATABASE "$POSTGRES_DB" SET search_path TO public, auth, extensions, storage;
  ALTER ROLE supabase_admin SET search_path TO "\$user", public, auth, extensions, storage;
  ALTER ROLE postgres SET search_path TO "\$user", public, auth, extensions, storage;
EOSQL

echo ">>> Running SHAMIIT Master app migrations (001-007)..."
if [ -d "/docker-entrypoint-initdb.d/app-migrations" ]; then
    for f in $(ls /docker-entrypoint-initdb.d/app-migrations/*.sql | sort); do
        echo ">>> Executing $f..."
        PGPASSWORD="$POSTGRES_PASSWORD" psql -v ON_ERROR_STOP=1 --username "supabase_admin" --dbname "$POSTGRES_DB" -f "$f"
    done
fi
echo ">>> SHAMIIT Master Supabase migrations completed."
