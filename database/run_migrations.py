#!/usr/bin/env python3
"""
SHAMIIT Master Company Portal Database Migration Runner
Usage:
    python database/run_migrations.py             # Apply pending SQL migrations
    python database/run_migrations.py -reapply    # Wipe & rebuild public schema cleanly
"""

import glob
import os
import sys

try:
    import psycopg2
except ImportError:
    print("[ERROR] psycopg2 not installed. Run: pip install psycopg2-binary")
    sys.exit(1)

BASE_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MIGRATIONS_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "migrations")

CONSOLIDATED_BASELINE = [
    "001_extensions_schemas_and_storage.sql",
    "002_company_control_plane_tables.sql",
    "003_workspace_comms_work_hr_and_ops_tables.sql",
    "004_constraints_and_indexes.sql",
    "005_functions_views_and_triggers.sql",
    "006_rls_policies_and_grants.sql",
    "007_system_config_lookups_and_owner_bootstrap.sql",
]


def resolve_db_url() -> str:
    for arg in sys.argv[1:]:
        if arg.startswith("postgres"):
            return arg
    env_url = os.environ.get("DATABASE_URL")
    if env_url and "master-db" not in env_url:
        return env_url
    host = os.environ.get("POSTGRES_HOST", "127.0.0.1")
    if host == "master-db":
        host = "127.0.0.1"
    port = os.environ.get("POSTGRES_PORT", "56322")
    db = os.environ.get("POSTGRES_DB", "postgres")
    user = os.environ.get("POSTGRES_USER", "postgres")
    pwd = os.environ.get("POSTGRES_PASSWORD", "shamiitMaster2026_pg")
    return f"postgresql://{user}:{pwd}@{host}:{port}/{db}"


def get_tracking_column(cur) -> str:
    cur.execute(
        """
        CREATE TABLE IF NOT EXISTS public.schema_migrations (
            version TEXT PRIMARY KEY,
            applied_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
        );
        """
    )
    cur.execute(
        """
        SELECT column_name
        FROM information_schema.columns
        WHERE table_schema = 'public' AND table_name = 'schema_migrations'
          AND column_name IN ('version', 'filename')
        ORDER BY CASE WHEN column_name = 'version' THEN 0 ELSE 1 END
        LIMIT 1;
        """
    )
    row = cur.fetchone()
    return row[0] if row else "version"


def main() -> None:
    reapply = "-reapply" in sys.argv or "--reapply" in sys.argv
    dsn = resolve_db_url()
    conn = psycopg2.connect(dsn)
    conn.autocommit = True

    with conn.cursor() as cur:
        if reapply:
            print("[DB] Resetting public schema (-reapply)...")
            cur.execute("DROP SCHEMA IF EXISTS public CASCADE; CREATE SCHEMA public;")
            cur.execute("GRANT ALL ON SCHEMA public TO postgres, anon, authenticated, service_role;")

        col = get_tracking_column(cur)
        cur.execute(f"SELECT {col} FROM public.schema_migrations;")
        applied = {r[0] for r in cur.fetchall()}

        # Reconcile legacy pre-consolidation databases cleanly without re-executing baseline DDL/seeds
        if not reapply and "001_extensions_schemas_and_storage.sql" not in applied:
            has_legacy = any(
                k in applied
                for k in (
                    "001_extensions_and_auth.sql",
                    "012_company_partner_control_plane.sql",
                    "014_unify_lookups_and_bulk_crud.sql",
                )
            )
            if has_legacy:
                cur.execute(
                    "SELECT to_regclass('public.master_users') IS NOT NULL AND to_regclass('public.platform_lookup_keys') IS NOT NULL;"
                )
                if cur.fetchone()[0]:
                    for bname in CONSOLIDATED_BASELINE:
                        if os.path.isfile(os.path.join(MIGRATIONS_DIR, bname)):
                            cur.execute(
                                f"INSERT INTO public.schema_migrations ({col}) VALUES (%s) ON CONFLICT ({col}) DO NOTHING;",
                                (bname,),
                            )
                            applied.add(bname)
                    print("[DB] Reconciled legacy migration history with consolidated baseline files.")

        files = sorted(glob.glob(os.path.join(MIGRATIONS_DIR, "*.sql")))
        legacy_dup_prefixes = {"083", "094", "096", "115", "119", "120"}
        seen_prefixes = {}
        for fp in files:
            bn = os.path.basename(fp)
            pfx = bn.split("_", 1)[0]
            if pfx in seen_prefixes and pfx not in legacy_dup_prefixes:
                raise RuntimeError(f"Duplicate migration prefix '{pfx}': {seen_prefixes[pfx]} and {bn}")
            seen_prefixes[pfx] = bn
        for fpath in files:
            fname = os.path.basename(fpath)
            if fname in applied and not reapply:
                continue
            print(f"[DB] Applying {fname}...")
            with open(fpath, "r", encoding="utf-8") as f:
                sql = f.read()
            cur.execute(sql)
            cur.execute(
                f"INSERT INTO public.schema_migrations ({col}) VALUES (%s) ON CONFLICT ({col}) DO NOTHING;",
                (fname,),
            )

    conn.close()
    print("[DB] All SHAMIIT Master migrations applied successfully.")


if __name__ == "__main__":
    main()
