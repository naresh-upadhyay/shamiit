import importlib.util
import io
import os
import sys
import uuid

from fastapi import FastAPI
from fastapi.testclient import TestClient


def _load_module(name: str, file_path: str):
    spec = importlib.util.spec_from_file_location(name, file_path)
    mod = importlib.util.module_from_spec(spec)
    assert spec and spec.loader
    spec.loader.exec_module(mod)
    return mod


def test_master_compat_work_upload_download_delete(tmp_path, monkeypatch):
    api_root = r"E:\SHAMIIT\shamiit\api"
    if api_root not in sys.path:
        sys.path.insert(0, api_root)
    monkeypatch.setenv("WORK_UPLOAD_DIR", str(tmp_path))

    # Minimal stub modules so test runs offline without DB/Redis
    fake_actor = {
        "id": "91000000-0000-0000-0000-000000000001",
        "email": "e2e.host@shamiit.local",
        "role": "platform_owner",
        "is_platform_owner": True,
        "permissions": ["*"],
    }

    stored_rows = {}
    item_id = str(uuid.uuid4())

    async def fake_call_sp(fn_name, arg_casts="", params=()):
        if fn_name == "fn_platform_compat_work_add_attachment":
            att_id, wid, fname, furl, fsize, mtype, up = params
            if str(wid) != item_id:
                return {"success": False, "error": "Work item not found"}
            aid = str(att_id or uuid.uuid4())
            row = {
                "id": aid,
                "work_item_id": str(wid),
                "file_name": fname,
                "file_url": furl,
                "file_size": fsize,
                "file_size_bytes": fsize,
                "mime_type": mtype,
                "file_type": mtype,
                "created_at": "2026-12-31T00:00:00Z",
            }
            stored_rows[aid] = row
            return {"success": True, "data": row}
        if fn_name == "fn_platform_compat_work_get_attachment":
            row = stored_rows.get(str(params[0]))
            return {"success": True, "data": row} if row else {"success": False, "error": "Attachment not found"}
        if fn_name == "fn_platform_compat_work_delete_attachment":
            row = stored_rows.pop(str(params[0]), None)
            if not row:
                return {"success": False, "error": "Attachment not found"}
            return {"success": True, "work_item_id": row["work_item_id"], "file_name": row["file_name"]}
        return None

    from app.platform import compat_extensions as ce

    monkeypatch.setattr(ce, "call_sp", fake_call_sp)

    app = FastAPI()
    app.include_router(ce.router, prefix="/api/platform/compat")
    from app.core.platform_security import require_platform_permission

    app.dependency_overrides[require_platform_permission] = lambda *a, **kw: (lambda: fake_actor)
    # Override all permission dependencies attached at route definition time
    for route in app.routes:
        if hasattr(route, "dependant"):
            for dep in route.dependant.dependencies:
                app.dependency_overrides[dep.call] = lambda: fake_actor

    client = TestClient(app)

    # 1. Multipart upload (.docx)
    payload = b"PK\x03\x04WORK_MGMT_DOCX_E2E_BYTES" * 10
    resp = client.post(
        f"/api/platform/compat/v1-work/items/{item_id}/attachments/upload",
        files={"file": ("Management hub (1).docx", io.BytesIO(payload), "application/vnd.openxmlformats-officedocument.wordprocessingml.document")},
    )
    assert resp.status_code == 200, resp.text
    data = resp.json()
    assert data["success"] is True
    att_id = data["attachment_id"]
    assert data["file_size_bytes"] == len(payload)
    assert data["file_url"] == f"/api/platform/compat/v1-work/attachments/{att_id}/download"

    # 2. Download returns exact bytes
    dl = client.get(f"/api/platform/compat/v1-work/attachments/{att_id}/download")
    assert dl.status_code == 200
    assert dl.content == payload
    assert "attachment" in (dl.headers.get("content-disposition") or "").lower()

    # 3. External URL attach accepts file_size_bytes
    ext_resp = client.post(
        f"/api/platform/compat/v1-work/items/{item_id}/attachments",
        json={"file_name": "Spec.pdf", "file_url": "https://example.com/spec.pdf", "file_size_bytes": 1024, "file_type": "pdf"},
    )
    assert ext_resp.status_code == 200
    assert ext_resp.json()["data"]["file_size_bytes"] == 1024

    # 4. Delete removes DB record and file on disk
    del_resp = client.delete(f"/api/platform/compat/v1-work/attachments/{att_id}")
    assert del_resp.status_code == 200
    assert client.get(f"/api/platform/compat/v1-work/attachments/{att_id}/download").status_code == 404


def test_work_actor_uid_prefers_auth_user_id():
    api_root = r"E:\SHAMIIT\shamiit\api"
    if api_root not in sys.path:
        sys.path.insert(0, api_root)
    from app.api.work_management import _work_actor_uid

    assert _work_actor_uid({"id": "90000000-0000-0000-0000-000000000001", "auth_user_id": "91000000-0000-0000-0000-000000000001"}) == "91000000-0000-0000-0000-000000000001"
    assert _work_actor_uid({"id": "91000000-0000-0000-0000-000000000002"}) == "91000000-0000-0000-0000-000000000002"
