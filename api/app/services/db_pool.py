"""
PostgreSQL Threaded Connection Pool & Stored Procedure Wrapper for SHAMIIT Master API.
"""
from __future__ import annotations

import asyncio
from contextlib import contextmanager
import os
import threading
import zlib
from typing import Any, Dict, List, Optional, Sequence

import psycopg2
from psycopg2 import pool as pg_pool
from psycopg2.extras import RealDictCursor

from app.config import settings

_pool: Optional[pg_pool.ThreadedConnectionPool] = None
_pool_lock = threading.Lock()
_leader_conns: Dict[str, Any] = {}
_hq_org_cache: Optional[str] = None
_hq_org_cache_lock = threading.Lock()


def get_direct_dsn() -> str:
    """Return direct session-capable Postgres DSN (bypasses PgBouncer for LISTEN, advisory locks & pg_dump)."""
    direct = str(getattr(settings, "DIRECT_DATABASE_URL", "") or "").strip()
    if direct:
        return direct
    dsn = str(getattr(settings, "DATABASE_URL", "") or "")
    return (
        dsn.replace("@master-pgbouncer:6432/", "@master-db:5432/")
        .replace("@edu-pgbouncer:6432/", "@db:5432/")
        .replace(":6432/", ":5432/")
    )


def get_dynamic_hq_institute_id_sync() -> str:
    """Resolve Company HQ org UUID dynamically from PostgreSQL central_organizations."""
    global _hq_org_cache
    with _hq_org_cache_lock:
        if _hq_org_cache:
            return _hq_org_cache
    try:
        rows = exec_sql_sync("SELECT public.fn_get_company_hq_org_id()::text AS id;")
        hq = str((rows[0] or {}).get("id") or "").strip() if rows else ""
        if hq:
            with _hq_org_cache_lock:
                _hq_org_cache = hq
            return hq
    except Exception:
        pass
    return str(getattr(settings, "SHAMIIT_HQ_INSTITUTE_ID", "") or "").strip()


async def get_dynamic_hq_institute_id() -> str:
    """Async dynamic Company HQ org UUID resolver backed by DB stored procedure."""
    return await asyncio.to_thread(get_dynamic_hq_institute_id_sync)


def reset_pool() -> None:
    global _pool
    with _pool_lock:
        if _pool is not None:
            try:
                _pool.closeall()
            except Exception:
                pass
            _pool = None
        for lname, lconn in list(_leader_conns.items()):
            try:
                lconn.close()
            except Exception:
                pass
            _leader_conns.pop(lname, None)


def close_pool() -> None:
    reset_pool()


def _get_pool() -> pg_pool.ThreadedConnectionPool:
    global _pool
    if _pool is not None:
        return _pool
    with _pool_lock:
        if _pool is None:
            maxconn = max(5, int(os.getenv("DB_POOL_MAXCONN", "15")))
            stmt_ms = max(5000, int(os.getenv("DB_STATEMENT_TIMEOUT_MS", "30000")))
            lock_ms = max(1000, int(os.getenv("DB_LOCK_TIMEOUT_MS", "5000")))
            opts = f"-c statement_timeout={stmt_ms} -c lock_timeout={lock_ms}"
            if os.environ.get("TESTING") == "1":
                opts += " -c app.is_testing=1"
            _pool = pg_pool.ThreadedConnectionPool(
                minconn=1,
                maxconn=maxconn,
                dsn=settings.DATABASE_URL,
                connect_timeout=8,
                options=opts,
            )
    return _pool


@contextmanager
def pooled_connection():
    """Borrow a pooled connection for multi-statement transactions and return it safely."""
    p, conn = _borrow_conn()
    broken = False
    try:
        yield conn
    except (psycopg2.OperationalError, psycopg2.InterfaceError):
        broken = True
        try:
            conn.rollback()
        except Exception:
            pass
        raise
    except Exception:
        try:
            conn.rollback()
        except Exception:
            pass
        raise
    finally:
        try:
            p.putconn(conn, close=broken or bool(conn.closed))
        except Exception:
            pass


def _borrow_conn():
    p = _get_pool()
    conn = p.getconn()
    try:
        if conn.closed:
            p.putconn(conn, close=True)
            conn = p.getconn()
    except Exception:
        try:
            p.putconn(conn, close=True)
        except Exception:
            pass
        conn = p.getconn()
    return p, conn


def exec_sql_sync(
    sql: str, params: tuple = (), fetch: bool = True
) -> List[Dict[str, Any]]:
    p, conn = _borrow_conn()
    broken = False
    try:
        with conn.cursor(cursor_factory=RealDictCursor) as cur:
            cur.execute(sql, params)
            if fetch and cur.description:
                rows = [dict(r) for r in cur.fetchall()]
                conn.commit()
                return rows
            conn.commit()
            return []
    except (psycopg2.OperationalError, psycopg2.InterfaceError):
        broken = True
        try:
            conn.rollback()
        except Exception:
            pass
        raise
    except Exception:
        try:
            conn.rollback()
        except Exception:
            pass
        raise
    finally:
        try:
            p.putconn(conn, close=broken or bool(conn.closed))
        except Exception:
            pass


def exec_one_sync(sql: str, params: tuple = ()) -> Optional[Dict[str, Any]]:
    rows = exec_sql_sync(sql, params, fetch=True)
    return rows[0] if rows else None


async def exec_sql(
    sql: str, params: tuple = (), fetch: bool = True
) -> List[Dict[str, Any]]:
    return await asyncio.to_thread(exec_sql_sync, sql, params, fetch)


async def exec_one(sql: str, params: tuple = ()) -> Optional[Dict[str, Any]]:
    return await asyncio.to_thread(exec_one_sync, sql, params)


def exec_many_sync(sql: str, params_seq: Sequence[tuple]) -> int:
    if not params_seq:
        return 0
    p, conn = _borrow_conn()
    broken = False
    try:
        with conn.cursor() as cur:
            cur.executemany(sql, params_seq)
            conn.commit()
            return len(params_seq)
    except (psycopg2.OperationalError, psycopg2.InterfaceError):
        broken = True
        try:
            conn.rollback()
        except Exception:
            pass
        raise
    except Exception:
        try:
            conn.rollback()
        except Exception:
            pass
        raise
    finally:
        try:
            p.putconn(conn, close=broken or bool(conn.closed))
        except Exception:
            pass


async def exec_many(sql: str, params_seq: Sequence[tuple]) -> int:
    return await asyncio.to_thread(exec_many_sync, sql, params_seq)


def _call_sp_sync_impl(fn_name: str, arg_casts: str = "", params: tuple = ()) -> Any:
    import re as _re
    if not _re.match(r"^[a-zA-Z_][a-zA-Z0-9_]*$", str(fn_name or "")):
        raise ValueError(f"Invalid stored procedure identifier: {fn_name!r}")
    placeholders = arg_casts if arg_casts else ", ".join(["%s"] * len(params))
    sql = f"SELECT public.{fn_name}({placeholders}) AS result;"
    rows = exec_sql_sync(sql, params, fetch=True)
    return rows[0].get("result") if rows else None


async def call_sp(fn_name: str, arg_casts: str = "", params: tuple = ()) -> Any:
    return await asyncio.to_thread(_call_sp_sync_impl, fn_name, arg_casts, params)


def call_sp_tx_sync(
    fn_name: str,
    arg_casts: str = "",
    params: tuple = (),
    set_config: Optional[Dict[str, str]] = None,
) -> Any:
    p, conn = _borrow_conn()
    broken = False
    try:
        with conn.cursor(cursor_factory=RealDictCursor) as cur:
            if set_config:
                for k, v in set_config.items():
                    if v is not None:
                        cur.execute("SELECT set_config(%s, %s, true);", (k, str(v)))
            placeholders = arg_casts if arg_casts else ", ".join(["%s"] * len(params))
            import re as _re
            if not _re.match(r"^[a-zA-Z_][a-zA-Z0-9_]*$", str(fn_name or "")):
                raise ValueError(f"Invalid stored procedure identifier: {fn_name!r}")
            cur.execute(f"SELECT public.{fn_name}({placeholders}) AS result;", params)
            row = cur.fetchone()
            conn.commit()
            return row.get("result") if row else None
    except (psycopg2.OperationalError, psycopg2.InterfaceError):
        broken = True
        try:
            conn.rollback()
        except Exception:
            pass
        raise
    except Exception:
        try:
            conn.rollback()
        except Exception:
            pass
        raise
    finally:
        try:
            p.putconn(conn, close=broken or bool(conn.closed))
        except Exception:
            pass


async def call_sp_tx(
    fn_name: str,
    arg_casts: str = "",
    params: tuple = (),
    set_config: Optional[Dict[str, str]] = None,
) -> Any:
    return await asyncio.to_thread(call_sp_tx_sync, fn_name, arg_casts, params, set_config)


def try_acquire_worker_leader(lock_name: str = "shamiit_master_bg_worker") -> bool:
    try:
        key = zlib.crc32(lock_name.encode("utf-8")) & 0x7FFFFFFF
        conn = psycopg2.connect(dsn=get_direct_dsn(), connect_timeout=5)
        conn.autocommit = True
        with conn.cursor() as cur:
            cur.execute("SELECT pg_try_advisory_lock(%s);", (key,))
            acquired = bool(cur.fetchone()[0])
        if acquired:
            _leader_conns[lock_name] = conn
            return True
        conn.close()
        return False
    except Exception:
        return False
