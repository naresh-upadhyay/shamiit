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
    db = os.environ.get("POSTGRES_DB", "shamiit_master")
    user = os.environ.get("POSTGRES_USER", "postgres")
    pwd = os.environ.get("POSTGRES_PASSWORD", "shamiitMaster2026_pg")
    return f"postgresql://{user}:{pwd}@{host}:{port}/{db}"


def main() -> None:
    reapply = "-reapply" in sys.argv or "--reapply" in sys.argv
    dsn = resolve_db_url()
    conn = psycopg2.connect(dsn)
    conn.autocommit = True

    with conn.cursor() as cur:
        if reapply:
            print("[DB] Resetting public schema (-reapply)...")
            cur.execute("DROP SCHEMA IF EXISTS public CASCADE; CREATE SCHEMA public;")
            cur.execute("GRANT ALL ON SCHEMA public TO postgres; GRANT ALL ON SCHEMA public TO public;")

        cur.execute(
            """
            CREATE TABLE IF NOT EXISTS public.schema_migrations (
                filename TEXT PRIMARY KEY,
                applied_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
            );
            """
        )
        cur.execute("SELECT filename FROM public.schema_migrations;")
        applied = {r[0] for r in cur.fetchall()}

        files = sorted(glob.glob(os.path.join(MIGRATIONS_DIR, "*.sql")))
        for fpath in files:
            fname = os.path.basename(fpath)
            if fname in applied and not reapply:
                continue
            print(f"[DB] Applying {fname}...")
            with open(fpath, "r", encoding="utf-8") as f:
                sql = f.read()
            cur.execute(sql)
            cur.execute(
                "INSERT INTO public.schema_migrations (filename) VALUES (%s) ON CONFLICT (filename) DO NOTHING;",
                (fname,),
            )

    conn.close()
    print("[DB] All SHAMIIT Master migrations applied successfully.")


if __name__ == "__main__":
    main()
