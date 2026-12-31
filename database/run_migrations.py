#!/usr/bin/env python3
"""
SHAMIIT Master Company Portal Database Migration Runner
Usage:
    python database/run_migrations.py             # Apply pending SQL migrations
    python database/run_migrations.py -reapply    # Wipe & rebuild public schema cleanly
"""

import glob
import hashlib
import os
import re
import sys
from urllib.parse import urlparse, urlunparse, quote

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


def _load_dotenv_vars() -> dict[str, str]:
    env_path = os.path.join(BASE_DIR, ".env")
    out: dict[str, str] = {}
    if not os.path.isfile(env_path):
        return out
    with open(env_path, "r", encoding="utf-8", errors="ignore") as f:
        for line in f:
            s = line.strip()
            if not s or s.startswith("#") or "=" not in s:
                continue
            k, v = s.split("=", 1)
            out[k.strip()] = v.strip().strip('"').strip("'")
    return out


def _replace_dsn_user(dsn: str, new_user: str, new_password: str | None = None) -> str:
    """Return a copy of dsn with its username (and optionally password) replaced."""
    try:
        parsed = urlparse(dsn)
        if not parsed.scheme or not parsed.hostname:
            return dsn
        pwd = new_password if new_password is not None else (parsed.password or "")
        user_enc = quote(new_user, safe="")
        pwd_enc = quote(pwd, safe="") if pwd else ""
        auth = f"{user_enc}:{pwd_enc}@" if pwd_enc else f"{user_enc}@"
        host_part = f"[{parsed.hostname}]" if ":" in parsed.hostname else parsed.hostname
        port_part = f":{parsed.port}" if parsed.port else ""
        return urlunparse((
            parsed.scheme,
            f"{auth}{host_part}{port_part}",
            parsed.path,
            parsed.params,
            parsed.query,
            parsed.fragment,
        ))
    except Exception:
        return dsn


def _role_info(conn) -> tuple[str, bool]:
    """Return (current_user, is_superuser) for an open connection."""
    with conn.cursor() as cur:
        cur.execute(
            """
            SELECT current_user, COALESCE(r.rolsuper, FALSE)
            FROM pg_roles r
            WHERE r.rolname = current_user;
            """
        )
        row = cur.fetchone()
        return (row[0], bool(row[1])) if row else ("unknown", False)


def resolve_db_url() -> str:
    for arg in sys.argv[1:]:
        if arg.startswith("postgres"):
            return arg
    env_url = os.environ.get("DATABASE_URL")
    if env_url and "master-db" not in env_url:
        return env_url
    dotenv = _load_dotenv_vars()
    host = os.environ.get("POSTGRES_HOST") or dotenv.get("POSTGRES_HOST") or "127.0.0.1"
    if host == "master-db":
        host = "127.0.0.1"
    port = os.environ.get("POSTGRES_PORT") or dotenv.get("POSTGRES_PORT") or "56322"
    db = os.environ.get("POSTGRES_DB") or dotenv.get("POSTGRES_DB") or "postgres"
    user = os.environ.get("POSTGRES_USER") or dotenv.get("POSTGRES_USER") or "postgres"
    pwd = os.environ.get("POSTGRES_PASSWORD") or dotenv.get("POSTGRES_PASSWORD")
    if not pwd:
        raise RuntimeError(
            "POSTGRES_PASSWORD / DATABASE_URL must be set in environment or .env before running migrations."
        )
    return f"postgresql://{user}:{pwd}@{host}:{port}/{db}"


def connect_with_superuser(dsn: str):
    """Connect to PostgreSQL, upgrading to supabase_admin when the default role lacks superuser."""
    dotenv = _load_dotenv_vars()
    pg_password = os.environ.get("POSTGRES_PASSWORD") or dotenv.get("POSTGRES_PASSWORD")
    conn = psycopg2.connect(dsn)
    conn.autocommit = True
    cur_user, is_super = _role_info(conn)
    if not is_super or cur_user != "supabase_admin":
        upgrade_dsns = [_replace_dsn_user(dsn, "supabase_admin")]
        if pg_password:
            upgrade_dsns.append(_replace_dsn_user(dsn, "supabase_admin", pg_password))
        for upg_dsn in upgrade_dsns:
            if not upg_dsn or upg_dsn == dsn:
                continue
            try:
                supa_conn = psycopg2.connect(upg_dsn, connect_timeout=4)
                supa_conn.autocommit = True
                supa_user, supa_super = _role_info(supa_conn)
                if supa_super and (not is_super or supa_user == "supabase_admin"):
                    conn.close()
                    conn = supa_conn
                    dsn = upg_dsn
                    cur_user, is_super = supa_user, supa_super
                    print("[DB] Selected superuser role 'supabase_admin' for migration DDL")
                    break
                supa_conn.close()
            except Exception:
                continue
    masked_dsn = re.sub(r":([^@]+)@", r":****@", dsn)
    print(f"[DB] Connected: {masked_dsn} (role={cur_user}, superuser={is_super})")
    return conn


def get_tracking_info(cur) -> tuple[str, bool]:
    cur.execute(
        """
        SELECT to_regclass('public.schema_migrations') IS NOT NULL;
        """
    )
    if not cur.fetchone()[0]:
        cur.execute(
            """
            CREATE TABLE IF NOT EXISTS public.schema_migrations (
                version TEXT PRIMARY KEY,
                applied_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
                checksum TEXT
            );
            """
        )
    cur.execute(
        """
        SELECT column_name
        FROM information_schema.columns
        WHERE table_schema = 'public' AND table_name = 'schema_migrations'
          AND column_name IN ('version', 'filename', 'checksum');
        """
    )
    cols = {r[0] for r in cur.fetchall()}
    has_checksum = "checksum" in cols
    if not has_checksum:
        try:
            cur.execute("ALTER TABLE public.schema_migrations ADD COLUMN IF NOT EXISTS checksum TEXT;")
            has_checksum = True
        except Exception:
            has_checksum = False
    col = "version" if "version" in cols else ("filename" if "filename" in cols else "version")
    return col, has_checksum


def validate_migration_prefixes(files: list[str]) -> None:
    legacy_dup_prefixes = {"083", "094", "096", "115", "119", "120", "122", "124", "129"}
    seen_prefixes: dict[str, str] = {}
    for fp in files:
        bn = os.path.basename(fp)
        pfx = bn.split("_", 1)[0]
        if pfx in seen_prefixes and pfx not in legacy_dup_prefixes:
            raise RuntimeError(f"Duplicate migration prefix '{pfx}': {seen_prefixes[pfx]} and {bn}")
        seen_prefixes[pfx] = bn


def _requires_autocommit(sql: str) -> bool:
    return bool(re.search(r"\b(CONCURRENTLY|VACUUM)\b", sql, re.IGNORECASE))


def main() -> None:
    reapply = "-reapply" in sys.argv or "--reapply" in sys.argv
    dry_run = "--dry-run" in sys.argv
    check_only = "--check" in sys.argv

    files = sorted(glob.glob(os.path.join(MIGRATIONS_DIR, "*.sql")))
    validate_migration_prefixes(files)
    if check_only:
        print(f"[DB] Validation OK: {len(files)} migration file(s) checked with zero unexpected prefix conflicts.")
        return

    dsn = resolve_db_url()
    conn = connect_with_superuser(dsn)

    with conn.cursor() as lock_cur:
        lock_cur.execute("SELECT pg_advisory_lock(hashtext('shamiit_master_migrations'));")

    try:
        with conn.cursor() as cur:
            if reapply:
                print("[DB] Resetting public schema (-reapply)...")
                cur.execute("DROP SCHEMA IF EXISTS public CASCADE; CREATE SCHEMA public;")
                cur.execute("GRANT ALL ON SCHEMA public TO postgres, anon, authenticated, service_role;")

            col, has_checksum = get_tracking_info(cur)
            if has_checksum:
                cur.execute(f"SELECT {col}, checksum FROM public.schema_migrations;")
                applied = {r[0]: r[1] for r in cur.fetchall()}
            else:
                cur.execute(f"SELECT {col} FROM public.schema_migrations;")
                applied = {r[0]: None for r in cur.fetchall()}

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
                            bpath = os.path.join(MIGRATIONS_DIR, bname)
                            if os.path.isfile(bpath):
                                with open(bpath, "rb") as bf:
                                    bhash = hashlib.sha256(bf.read()).hexdigest()
                                if has_checksum:
                                    cur.execute(
                                        f"INSERT INTO public.schema_migrations ({col}, checksum) VALUES (%s, %s) ON CONFLICT ({col}) DO UPDATE SET checksum = COALESCE(public.schema_migrations.checksum, EXCLUDED.checksum);",
                                        (bname, bhash),
                                    )
                                else:
                                    cur.execute(
                                        f"INSERT INTO public.schema_migrations ({col}) VALUES (%s) ON CONFLICT ({col}) DO NOTHING;",
                                        (bname,),
                                    )
                                applied[bname] = bhash
                        print("[DB] Reconciled legacy migration history with consolidated baseline files.")

        pending = []
        for fpath in files:
            fname = os.path.basename(fpath)
            with open(fpath, "r", encoding="utf-8") as f:
                sql = f.read()
            digest = hashlib.sha256(sql.encode("utf-8")).hexdigest()
            if fname in applied and not reapply:
                if applied[fname] and applied[fname] != digest:
                    print(f"[WARN] Checksum drift detected for already-applied migration: {fname}")
                continue
            pending.append((fname, sql, digest))

        if dry_run:
            print(f"[DB] Dry run: {len(pending)} pending migration(s):")
            for fname, _, _ in pending:
                print(f"  - {fname}")
            return

        for fname, sql, digest in pending:
            print(f"[DB] Applying {fname}...")
            use_auto = _requires_autocommit(sql)
            conn.autocommit = use_auto
            try:
                with conn.cursor() as cur:
                    cur.execute(sql)
                    if has_checksum:
                        cur.execute(
                            f"INSERT INTO public.schema_migrations ({col}, checksum) VALUES (%s, %s) ON CONFLICT ({col}) DO UPDATE SET checksum = EXCLUDED.checksum, applied_at = NOW();",
                            (fname, digest),
                        )
                    else:
                        cur.execute(
                            f"INSERT INTO public.schema_migrations ({col}) VALUES (%s) ON CONFLICT ({col}) DO NOTHING;",
                            (fname,),
                        )
                if not use_auto:
                    conn.commit()
            except Exception:
                if not use_auto:
                    conn.rollback()
                raise
            finally:
                conn.autocommit = True
    finally:
        try:
            conn.autocommit = True
            with conn.cursor() as lock_cur:
                lock_cur.execute("SELECT pg_advisory_unlock(hashtext('shamiit_master_migrations'));")
        except Exception:
            pass
        conn.close()

    print("[DB] All SHAMIIT Master migrations applied successfully.")


if __name__ == "__main__":
    main()
