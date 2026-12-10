"""
PostgreSQL Threaded Connection Pool & Async Wrapper for SHAMIIT Master API.
"""
from __future__ import annotations

import asyncio
import threading
from typing import Any, Dict, List, Optional

import psycopg2
from psycopg2 import pool as pg_pool
from psycopg2.extras import RealDictCursor

from app.config import settings

_pool: Optional[pg_pool.ThreadedConnectionPool] = None
_pool_lock = threading.Lock()


def reset_pool() -> None:
    global _pool
    with _pool_lock:
        if _pool is not None:
            try:
                _pool.closeall()
            except Exception:
                pass
            _pool = None


def _get_pool() -> pg_pool.ThreadedConnectionPool:
    global _pool
    if _pool is not None:
        return _pool
    with _pool_lock:
        if _pool is None:
            _pool = pg_pool.ThreadedConnectionPool(
                minconn=1,
                maxconn=15,
                dsn=settings.DATABASE_URL,
                connect_timeout=8,
            )
    return _pool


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
