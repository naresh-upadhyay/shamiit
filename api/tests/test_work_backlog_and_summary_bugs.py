import inspect
import os
import pytest
from fastapi.testclient import TestClient


def test_work_type_xp_defaults_exclude_improvement_and_issue():
    from app.api.work_management import WORK_TYPE_XP_DEFAULTS

    assert "IMPROVEMENT" not in WORK_TYPE_XP_DEFAULTS
    assert "ISSUE" not in WORK_TYPE_XP_DEFAULTS
    assert {"EPIC", "STORY", "TASK", "BUG"} <= set(WORK_TYPE_XP_DEFAULTS.keys())


def test_compat_work_backlog_delegates_to_sp_with_epic_and_type(monkeypatch):
    from fastapi import FastAPI
    from app.platform import compat

    captured = {}

    async def fake_call_sp(fn_name, arg_casts="", params=()):
        captured["fn_name"] = fn_name
        captured["arg_casts"] = arg_casts
        captured["params"] = params
        return {
            "success": True,
            "data": {
                "epics": [
                    {
                        "id": "ep-1",
                        "item_number": "EP-001",
                        "title": "Core Platform",
                        "items_count": 4,
                    }
                ],
                "stories": [
                    {
                        "id": "tk-1",
                        "item_number": "TK-001",
                        "title": "Real Task",
                        "work_type": "TASK",
                        "children": [],
                    }
                ],
                "total": 1,
                "kpis": {
                    "total_backlog": 5,
                    "epics": 1,
                    "stories": 1,
                    "tasks": 3,
                    "bugs": 0,
                },
            },
        }

    monkeypatch.setattr(compat, "call_sp", fake_call_sp)

    test_app = FastAPI()
    test_app.include_router(compat.router, prefix="/api/platform")
    for route in test_app.routes:
        if hasattr(route, "dependant"):
            for dep in route.dependant.dependencies:
                test_app.dependency_overrides[dep.call] = lambda: {
                    "id": "00000000-0000-0000-0000-000000000001",
                    "email": "owner@shamiit.com",
                    "is_platform_owner": True,
                }

    epic_uuid = "11111111-1111-1111-1111-111111111111"
    client = TestClient(test_app)
    res = client.get(f"/api/platform/compat/v1-work/backlog?epic_id={epic_uuid}&type=TASK&page=1&page_size=200")
    assert res.status_code == 200
    assert captured["fn_name"] == "fn_platform_compat_work_backlog"
    assert captured["params"][1] == epic_uuid
    assert captured["params"][3] == "TASK"
    payload = res.json()["data"]
    assert payload["kpis"]["tasks"] == 3
    assert payload["stories"][0]["work_type"] == "TASK"
    assert "issues" not in payload["kpis"]


def test_migration_134_sps_and_deactivated_lookups_in_live_db():
    try:
        from app.services.db_pool import exec_sql_sync

        exec_sql_sync("SELECT 1", ())
    except Exception as exc:
        if os.environ.get("RUN_LIVE_DB_TESTS") == "1":
            raise
        pytest.skip(f"Live PostgreSQL not reachable from host: {exc}")

    from app.services.db_pool import exec_sql_sync

    sp_check = exec_sql_sync(
        """
        SELECT proname FROM pg_proc
        WHERE proname IN ('fn_platform_compat_work_backlog', 'fn_platform_compat_work_items')
        ORDER BY proname
        """,
        (),
    )
    names = [r["proname"] for r in sp_check]
    assert "fn_platform_compat_work_backlog" in names
    assert "fn_platform_compat_work_items" in names

    # Call the live stored procedure end-to-end with TASK filter
    sp_out = exec_sql_sync(
        "SELECT public.fn_platform_compat_work_backlog(NULL::UUID, NULL::UUID, NULL::TEXT, 'TASK', 1, 200) AS res",
        (),
    )
    payload = sp_out[0]["res"]
    assert isinstance(payload, dict)
    assert payload.get("success") is True
    for row in payload.get("stories") or []:
        assert str(row.get("work_type", "")).upper() == "TASK"

    # Ensure IMPROVEMENT and ISSUE are deactivated in lookup tables
    active_removed = exec_sql_sync(
        """
        SELECT plv.value_code
        FROM public.platform_lookup_values plv
        JOIN public.platform_lookup_keys plk ON plv.lookup_key_id = plk.id
        WHERE plk.key_code IN ('WORK_ITEM_TYPE', 'WORK_TYPE')
          AND UPPER(plv.value_code) IN ('IMPROVEMENT', 'ISSUE')
          AND UPPER(COALESCE(plv.status, 'ACTIVE')) = 'ACTIVE'
        """,
        (),
    )
    assert active_removed == []
