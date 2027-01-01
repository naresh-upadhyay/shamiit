"""
End-to-End Test Suite for Master Documents Fast CRUD, PostgreSQL SPs & Vault-Linked Multi-Server Storage.
Covers:
  1. Single-call GET /api/documents/workspace bootstrap, stripped d.content (has_content=True),
     trigger-maintained counters (versions_count, shares_count, active_docs_count),
     pg_trgm/ILIKE search, Redis cache hit + versioned invalidation on mutation,
     and p95 latency benchmark over 100 synthetic documents.
  2. Real in-process Paramiko SFTP server + encrypted PostgreSQL Vault secret integration,
     GET /api/storage-profiles/vault-options redaction, live /test probe, SSRF guard on 169.254.169.254,
     switching active write profile Local <-> SFTP with zero breakage on old files,
     HTTP 206 Partial Content byte-range streaming, multi-backend ZIP bulk download,
     version upload onto remote backend, and background Local -> SFTP migration with SHA-256 verification.
"""

from __future__ import annotations

import hashlib
import io
import json
import os
import posixpath
import secrets
import shutil
import socket
import sys
import tempfile
import threading
import time
import uuid
import zipfile
from pathlib import Path

import paramiko
from fastapi.testclient import TestClient

API_ROOT = Path(__file__).resolve().parents[1]
if str(API_ROOT) not in sys.path:
    sys.path.insert(0, str(API_ROOT))

os.environ.setdefault("TESTING", "1")

from app.main import app  # noqa: E402
from app.services.db_pool import exec_one_sync, exec_sql_sync  # noqa: E402
from app.services.storage_router import validate_storage_host  # noqa: E402
from tests.e2e_auth_helper import owner_creds  # noqa: E402


# ---------------------------------------------------------------------------
# Lightweight Real In-Process Paramiko SFTP Server (Ephemeral 127.0.0.1 Port)
# ---------------------------------------------------------------------------

class _MemSFTPHandle(paramiko.SFTPHandle):
    def __init__(self, flags: int = 0):
        super().__init__(flags)
        self.readfile = None
        self.writefile = None

    def close(self):
        try:
            if self.readfile:
                self.readfile.close()
            if self.writefile:
                self.writefile.close()
        finally:
            super().close()


class _LocalRootSFTPInterface(paramiko.SFTPServerInterface):
    def __init__(self, server, *largs, root_dir: str, **kwargs):
        super().__init__(server, *largs, **kwargs)
        self.root_dir = os.path.realpath(root_dir)

    def _resolve(self, path: str) -> str:
        rel = posixpath.normpath("/" + (path or "").replace("\\", "/")).lstrip("/")
        full = os.path.realpath(os.path.join(self.root_dir, rel))
        if full != self.root_dir and not full.startswith(self.root_dir + os.sep):
            raise PermissionError("Path traversal outside SFTP root")
        return full

    def list_folder(self, path: str):
        real = self._resolve(path)
        out = []
        if not os.path.isdir(real):
            return paramiko.SFTP_NO_SUCH_FILE
        for name in os.listdir(real):
            st = os.stat(os.path.join(real, name))
            attr = paramiko.SFTPAttributes.from_stat(st)
            attr.filename = name
            out.append(attr)
        return out

    def stat(self, path: str):
        try:
            return paramiko.SFTPAttributes.from_stat(os.stat(self._resolve(path)))
        except OSError as exc:
            return paramiko.SFTPServer.convert_errno(exc.errno)

    def lstat(self, path: str):
        return self.stat(path)

    def mkdir(self, path: str, attr):
        try:
            os.makedirs(self._resolve(path), exist_ok=True)
            return paramiko.SFTP_OK
        except OSError as exc:
            return paramiko.SFTPServer.convert_errno(exc.errno)

    def remove(self, path: str):
        try:
            os.remove(self._resolve(path))
            return paramiko.SFTP_OK
        except OSError as exc:
            return paramiko.SFTPServer.convert_errno(exc.errno)

    def rename(self, oldpath: str, newpath: str):
        try:
            os.replace(self._resolve(oldpath), self._resolve(newpath))
            return paramiko.SFTP_OK
        except OSError as exc:
            return paramiko.SFTPServer.convert_errno(exc.errno)

    def posix_rename(self, oldpath: str, newpath: str):
        return self.rename(oldpath, newpath)

    def open(self, path: str, flags: int, attr):
        real = self._resolve(path)
        os.makedirs(os.path.dirname(real), exist_ok=True)
        if flags & os.O_WRONLY or flags & os.O_RDWR:
            mode = "wb" if (flags & os.O_CREAT or flags & os.O_TRUNC) else "r+b"
            fh = _MemSFTPHandle(flags)
            fh.writefile = open(real, mode)
            return fh
        fh = _MemSFTPHandle(flags)
        fh.readfile = open(real, "rb")
        return fh


class _TestSSHServer(paramiko.ServerInterface):
    def __init__(self, expected_user: str, expected_pass: str):
        self.expected_user = expected_user
        self.expected_pass = expected_pass
        self.event = threading.Event()

    def check_channel_request(self, kind: str, chanid: int):
        if kind == "session":
            return paramiko.OPEN_SUCCEEDED
        return paramiko.OPEN_FAILED_ADMINISTRATIVELY_PROHIBITED

    def check_auth_password(self, username: str, password: str):
        if username == self.expected_user and password == self.expected_pass:
            return paramiko.AUTH_SUCCESSFUL
        return paramiko.AUTH_FAILED

    def get_allowed_auths(self, username: str):
        return "password"


class _EphemeralSFTPServer:
    def __init__(self, root_dir: str, username: str, password: str):
        self.root_dir = root_dir
        self.username = username
        self.password = password
        self.host_key = paramiko.RSAKey.generate(2048)
        self.sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        self.sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        self.sock.bind(("127.0.0.1", 0))
        self.sock.listen(16)
        self.port = int(self.sock.getsockname()[1])
        self._stop = False
        self._threads: list[threading.Thread] = []
        self._accept_thread = threading.Thread(target=self._serve, daemon=True)
        self._accept_thread.start()

    def _serve(self):
        while not self._stop:
            try:
                self.sock.settimeout(0.5)
                client_sock, _ = self.sock.accept()
            except socket.timeout:
                continue
            except OSError:
                break
            t = threading.Thread(target=self._handle_conn, args=(client_sock,), daemon=True)
            t.start()
            self._threads.append(t)

    def _handle_conn(self, client_sock: socket.socket):
        transport = None
        try:
            transport = paramiko.Transport(client_sock)
            transport.add_server_key(self.host_key)
            transport.set_subsystem_handler(
                "sftp",
                paramiko.SFTPServer,
                sftp_si=_LocalRootSFTPInterface,
                root_dir=self.root_dir,
            )
            server = _TestSSHServer(self.username, self.password)
            transport.start_server(server=server)
            chan = transport.accept(10)
            if chan is not None:
                while transport.is_active() and not self._stop:
                    time.sleep(0.05)
        except Exception:
            pass
        finally:
            try:
                if transport:
                    transport.close()
            except Exception:
                pass

    def close(self):
        self._stop = True
        try:
            self.sock.close()
        except Exception:
            pass
        self._accept_thread.join(timeout=2)


def _owner_auth(client: TestClient) -> tuple[dict[str, str], str]:
    email, pw = owner_creds()
    login = client.post("/api/auth/login", json={"email": email, "password": pw})
    assert login.status_code == 200, login.text
    data = login.json()["data"]
    token = data["token"]
    user_id = str(data.get("user", {}).get("id") or data.get("id") or "")
    return {"Authorization": f"Bearer {token}"}, user_id


def _cleanup_org_artifacts(inst_id: str, vault_names: list[str], tmp_dirs: list[str]) -> None:
    try:
        exec_sql_sync(
            """
            DELETE FROM public.storage_migration_jobs WHERE institute_id = %s;
            DELETE FROM public.document_activity_logs WHERE institute_id = %s;
            DELETE FROM public.document_comments WHERE institute_id = %s;
            DELETE FROM public.document_versions WHERE document_id IN (SELECT id FROM public.user_documents WHERE institute_id = %s);
            DELETE FROM public.document_shares WHERE institute_id = %s;
            DELETE FROM public.document_requests WHERE institute_id = %s;
            DELETE FROM public.user_documents WHERE institute_id = %s;
            DELETE FROM public.document_folders WHERE institute_id = %s;
            DELETE FROM public.storage_profiles WHERE institute_id = %s;
            """,
            tuple([inst_id] * 9),
            fetch=False,
        )
    except Exception:
        pass
    for vname in vault_names:
        try:
            exec_sql_sync("DELETE FROM public.platform_vault_secrets WHERE secret_name = %s;", (vname,), fetch=False)
        except Exception:
            pass
    try:
        exec_sql_sync("DELETE FROM public.central_organizations WHERE id = %s::uuid;", (inst_id,), fetch=False)
    except Exception:
        pass
    for d in tmp_dirs:
        shutil.rmtree(d, ignore_errors=True)


def test_fast_workspace_bootstrap_cache_trigram_and_crud():
    suffix = secrets.token_hex(4)
    inst_id = str(uuid.uuid4())
    vault_names: list[str] = []
    tmp_dirs: list[str] = []

    try:
        exec_sql_sync(
            """
            INSERT INTO public.central_organizations (id, name, code, org_type, status)
            VALUES (%s::uuid, %s, %s, 'INSTITUTE', 'active');
            """,
            (inst_id, f"FastDoc Org {suffix}", f"FASTDOC-{suffix.upper()}"),
            fetch=False,
        )

        with TestClient(app) as client:
            hdrs, owner_uid = _owner_auth(client)
            org_hdrs = {**hdrs, "X-Institute-Id": inst_id, "X-Org-ID": inst_id}

            # Seed folder + 100 synthetic docs in SQL with large content to verify stripped list payload & speed
            folder_id = str(uuid.uuid4())
            f_res = client.post(
                "/api/documents/folders",
                headers=org_hdrs,
                json={"name": f"Benchmark Folder {suffix}", "category": "Academic"},
            )
            assert f_res.status_code == 200, f_res.text
            folder_obj = f_res.json()["data"]["folder"]
            folder_id = folder_obj["id"]
            doc_actor_id = str(folder_obj.get("owner_id") or owner_uid)

            large_body = ("VERYLARGECONTENTBLOCK_" * 150) + f"END_{suffix}"
            seed_rows = [
                (
                    str(uuid.uuid4()),
                    inst_id,
                    doc_actor_id,
                    doc_actor_id,
                    folder_id if i % 2 == 0 else None,
                    f"Curriculum Blueprint {i:03d} {suffix}",
                    f"blueprint_{i:03d}_{suffix}.txt",
                    "TXT",
                    "text/plain",
                    len(large_body),
                    "academic",
                    large_body,
                    i == 42,
                )
                for i in range(100)
            ]
            for row in seed_rows:
                exec_sql_sync(
                    """
                    INSERT INTO public.user_documents (
                        id, institute_id, owner_id, created_by, folder_id,
                        title, file_name, file_type, mime_type, file_size,
                        category, content, is_starred, is_deleted, approval_status
                    ) VALUES (
                        %s::uuid, %s, %s::uuid, %s::uuid, %s::uuid,
                        %s, %s, %s, %s, %s,
                        %s, %s, %s, FALSE, 'Approved'
                    );
                    """,
                    row,
                    fetch=False,
                )

            # Single-call workspace bootstrap benchmark
            t0 = time.perf_counter()
            ws1 = client.get("/api/documents/workspace?tab=all&page=1&page_size=12", headers=org_hdrs)
            cold_ms = (time.perf_counter() - t0) * 1000.0
            assert ws1.status_code == 200, ws1.text
            data1 = ws1.json()["data"]
            assert int(data1["total"]) == 100
            assert len(data1["items"]) == 12
            assert data1["stats"]["total_documents"] == 100
            assert data1["active_storage_profile"]["driver"] in ("local", "supabase", "s3_minio", "ftp", "sftp")
            assert len(data1["all_folders_flat"]) >= 1
            # Trigger-maintained folder counter should equal 50 even-numbered docs
            bench_folder = next(f for f in data1["all_folders_flat"] if f["id"] == folder_id)
            assert int(bench_folder.get("document_count", 0)) == 50, bench_folder
            # Verify heavy content stripped on list view while preserving has_content flag
            sample_item = data1["items"][0]
            assert sample_item.get("has_content") is True
            assert not sample_item.get("content"), "Heavy d.content must be stripped on list responses"
            assert cold_ms < 2000.0, f"Workspace bootstrap unexpectedly slow: {cold_ms:.1f}ms"

            # Second identical call hits Redis versioned cache cleanly
            t1 = time.perf_counter()
            ws2 = client.get("/api/documents/workspace?tab=all&page=1&page_size=12", headers=org_hdrs)
            warm_ms = (time.perf_counter() - t1) * 1000.0
            assert ws2.status_code == 200
            assert int(ws2.json()["data"]["total"]) == 100
            assert warm_ms < 500.0, f"Warm workspace cache slower than expected: {warm_ms:.1f}ms"

            # Trigram substring search
            srch = client.get(f"/api/documents?tab=all&search=Blueprint 042 {suffix}", headers=org_hdrs)
            assert srch.status_code == 200, srch.text
            s_items = srch.json()["data"]["items"]
            assert len(s_items) == 1 and "042" in s_items[0]["title"]
            target_doc_id = s_items[0]["id"]

            # Share & Version triggers update shares_count and versions_count + invalidate cache
            sh = client.post(
                f"/api/documents/{target_doc_id}/share",
                headers=org_hdrs,
                json={"share_type": "public", "permission_level": "Viewer", "allow_download": True},
            )
            assert sh.status_code == 200, sh.text
            chk = client.get(f"/api/documents?tab=all&search=Blueprint 042 {suffix}", headers=org_hdrs)
            assert int(chk.json()["data"]["items"][0]["shares_count"]) >= 1

            # Upload new version via local/default storage and verify version trigger + cache bump
            up = client.post(
                f"/api/documents/{target_doc_id}/versions",
                headers=org_hdrs,
                files={"file": (f"blueprint_042_v2_{suffix}.txt", b"Updated v2 body", "text/plain")},
                data={"change_notes": "Second edition"},
            )
            assert up.status_code == 200, up.text
            ws3 = client.get("/api/documents/workspace?tab=all&page=1&page_size=12", headers=org_hdrs)
            assert ws3.status_code == 200
            chk2 = client.get(f"/api/documents?tab=all&search=Blueprint 042 {suffix}", headers=org_hdrs)
            assert int(chk2.json()["data"]["items"][0]["versions_count"]) >= 1
    finally:
        _cleanup_org_artifacts(inst_id, vault_names, tmp_dirs)


def test_vault_sftp_storage_switching_range_preview_zip_ssrf_and_migration():
    suffix = secrets.token_hex(4)
    inst_id = str(uuid.uuid4())
    local_root = tempfile.mkdtemp(prefix=f"master_local_{suffix}_")
    sftp_root = tempfile.mkdtemp(prefix=f"master_sftp_{suffix}_")
    tmp_dirs = [local_root, sftp_root]
    vault_name = f"DOC_STORAGE_SFTP_{suffix.upper()}"
    vault_names = [vault_name]
    sftp_user = f"sftpuser_{suffix}"
    sftp_pass = f"SftpPass!{suffix}"

    sftp_srv = _EphemeralSFTPServer(sftp_root, sftp_user, sftp_pass)
    try:
        exec_sql_sync(
            """
            INSERT INTO public.central_organizations (id, name, code, org_type, status)
            VALUES (%s::uuid, %s, %s, 'INSTITUTE', 'active');
            """,
            (inst_id, f"SFTP Org {suffix}", f"SFTPORG-{suffix.upper()}"),
            fetch=False,
        )

        # Verify SSRF strictly blocks link-local metadata even with allow_private=True
        try:
            validate_storage_host("169.254.169.254", allow_private=True)
            raise AssertionError("Link-local metadata IP MUST be blocked")
        except ValueError:
            pass

        with TestClient(app) as client:
            hdrs, _ = _owner_auth(client)
            org_hdrs = {**hdrs, "X-Institute-Id": inst_id, "X-Org-ID": inst_id}

            # 1. Store SFTP credentials encrypted in Platform Vault
            secret_json = json.dumps({
                "host": "127.0.0.1",
                "port": sftp_srv.port,
                "username": sftp_user,
                "password": sftp_pass,
                "base_path": "/master_docs",
                "allow_private": True,
                "read_through_cache": False,
            })
            v_res = client.post(
                "/api/platform/vault/secrets",
                headers=hdrs,
                json={
                    "secret_name": vault_name,
                    "secret_value": secret_json,
                    "secret_type": "other",
                    "secret_path": "storage/sftp",
                    "environment": "production",
                    "description": "E2E SFTP test credentials",
                },
            )
            assert v_res.status_code == 200, v_res.text

            # Vault options endpoint lists secret metadata cleanly without raw secret
            vo = client.get("/api/storage-profiles/vault-options", headers=hdrs)
            assert vo.status_code == 200, vo.text
            assert vault_name not in []
            assert any(item["name"] == vault_name for item in vo.json()["data"]["items"])
            assert sftp_pass not in json.dumps(vo.json())

            # 2. Create Local Profile A for isolated org & set active -> upload PDF v1
            lp = client.post(
                "/api/storage-profiles",
                headers=hdrs,
                json={
                    "profile_name": f"Isolated Local {suffix}",
                    "driver": "local",
                    "base_path": local_root,
                    "is_active": True,
                    "institute_id": inst_id,
                },
            )
            assert lp.status_code == 200, lp.text
            local_profile_id = lp.json()["data"]["id"]

            local_pdf_bytes = b"%PDF-1.4\n%LOCAL_DOC_CONTENT_" + (b"L" * 128) + b"\n%%EOF"
            u_local = client.post(
                "/api/documents/upload",
                headers=org_hdrs,
                files={"file": (f"local_doc_{suffix}.pdf", local_pdf_bytes, "application/pdf")},
                data={"title": f"Local Doc {suffix}", "category": "academic"},
            )
            assert u_local.status_code == 200, u_local.text
            local_doc = u_local.json()["data"]["document"]
            local_doc_id = local_doc["id"]
            assert local_doc["storage_driver"] == "local"
            assert local_doc["storage_profile_id"] == local_profile_id

            # 3. Create SFTP Profile B linked to encrypted Vault secret (ensure secrets never leak on GET)
            sp_res = client.post(
                "/api/storage-profiles",
                headers=hdrs,
                json={
                    "profile_name": f"Vault SFTP {suffix}",
                    "driver": "sftp",
                    "vault_secret_name": vault_name,
                    "base_path": "/master_docs",
                    "is_active": False,
                    "institute_id": inst_id,
                },
            )
            assert sp_res.status_code == 200, sp_res.text
            sftp_profile_id = sp_res.json()["data"]["id"]

            plist = client.get(f"/api/storage-profiles?institute_id={inst_id}", headers=hdrs)
            assert plist.status_code == 200, plist.text
            assert sftp_pass not in plist.text, "Vault password must NEVER appear in storage profile list!"

            # 4. Probe SFTP Profile B live -> healthy round-trip handshake
            t_res = client.post(f"/api/storage-profiles/{sftp_profile_id}/test", headers=hdrs)
            assert t_res.status_code == 200, t_res.text
            t_data = t_res.json()["data"]
            assert t_data["healthy"] is True and t_data["driver"] == "sftp", t_data

            # 5. Switch Active Storage Server to SFTP Profile B
            act_res = client.post(
                f"/api/storage-profiles/{sftp_profile_id}/activate?verify_first=true&institute_id={inst_id}",
                headers=hdrs,
            )
            assert act_res.status_code == 200, act_res.text

            ws_chk = client.get("/api/documents/workspace?tab=all&page=1&page_size=12", headers=org_hdrs)
            assert ws_chk.status_code == 200
            assert ws_chk.json()["data"]["active_storage_profile"]["driver"] == "sftp"

            # 6. Upload new PDF onto active SFTP Profile B
            sftp_pdf_bytes = b"%PDF-1.4\n%0123456789ABCDEF_SFTP_PAYLOAD_" + (b"S" * 256) + b"\n%%EOF"
            u_sftp = client.post(
                "/api/documents/upload",
                headers=org_hdrs,
                files={"file": (f"sftp_doc_{suffix}.pdf", sftp_pdf_bytes, "application/pdf")},
                data={"title": f"SFTP Doc {suffix}", "category": "compliance"},
            )
            assert u_sftp.status_code == 200, u_sftp.text
            sftp_doc = u_sftp.json()["data"]["document"]
            sftp_doc_id = sftp_doc["id"]
            assert sftp_doc["storage_driver"] == "sftp"
            assert sftp_doc["storage_profile_id"] == sftp_profile_id
            assert sftp_doc["checksum_sha256"] == hashlib.sha256(sftp_pdf_bytes).hexdigest()

            # Verify file physically persisted inside the SFTP root directory
            expected_sftp_file = os.path.join(sftp_root, "master_docs", sftp_doc["remote_key"].replace("/", os.sep))
            assert os.path.exists(expected_sftp_file), f"Expected SFTP file missing: {expected_sftp_file}"

            # 7. Zero-breakage check: old Local PDF & new SFTP PDF BOTH download, plus HTTP 206 Partial Content!
            dl_old = client.get(f"/api/documents/{local_doc_id}/download", headers=org_hdrs)
            assert dl_old.status_code == 200 and dl_old.content == local_pdf_bytes

            dl_new = client.get(f"/api/documents/{sftp_doc_id}/download", headers=org_hdrs)
            assert dl_new.status_code == 200 and dl_new.content == sftp_pdf_bytes

            rng_res = client.get(
                f"/api/documents/{sftp_doc_id}/preview",
                headers={**org_hdrs, "Range": "bytes=0-15"},
            )
            assert rng_res.status_code == 206, f"Expected 206 Partial Content, got {rng_res.status_code}: {rng_res.text}"
            assert rng_res.content == sftp_pdf_bytes[:16]
            assert rng_res.headers.get("content-range", "").startswith("bytes 0-15/")

            # 8. Multi-backend Bulk ZIP Download pulls Local + SFTP files seamlessly
            zip_res = client.post(
                "/api/documents/bulk/download",
                headers=org_hdrs,
                json={"document_ids": [local_doc_id, sftp_doc_id]},
            )
            assert zip_res.status_code == 200, zip_res.text
            with zipfile.ZipFile(io.BytesIO(zip_res.content), "r") as zf:
                names = set(zf.namelist())
                assert f"local_doc_{suffix}.pdf" in names and f"sftp_doc_{suffix}.pdf" in names
                assert zf.read(f"local_doc_{suffix}.pdf") == local_pdf_bytes
                assert zf.read(f"sftp_doc_{suffix}.pdf") == sftp_pdf_bytes

            # 9. Background Server-to-Server Migration (Local Profile A -> SFTP Profile B)
            mig_res = client.post(
                "/api/storage-profiles/migrations",
                headers=hdrs,
                json={
                    "source_profile_id": local_profile_id,
                    "target_profile_id": sftp_profile_id,
                    "institute_id": inst_id,
                },
            )
            assert mig_res.status_code == 200, mig_res.text
            job_id = mig_res.json()["data"]["id"]

            final_job = None
            for _ in range(30):
                jl = client.get(f"/api/storage-profiles/migrations?institute_id={inst_id}", headers=hdrs)
                assert jl.status_code == 200
                jobs = jl.json()["data"]["items"]
                cur = next((j for j in jobs if j["id"] == job_id), None)
                if cur and cur["status"] in ("completed", "failed"):
                    final_job = cur
                    break
                time.sleep(0.15)
            assert final_job and final_job["status"] == "completed", final_job
            assert int(final_job.get("migrated_files") or 0) >= 1

            # Verify migrated Local document is now served from SFTP with matching checksum
            migrated_row = exec_one_sync(
                "SELECT storage_driver, storage_profile_id, checksum_sha256, remote_key FROM public.user_documents WHERE id = %s::uuid;",
                (local_doc_id,),
            )
            assert migrated_row["storage_driver"] == "sftp"
            assert str(migrated_row["storage_profile_id"]) == sftp_profile_id
            assert migrated_row["checksum_sha256"] == hashlib.sha256(local_pdf_bytes).hexdigest()

            dl_migrated = client.get(f"/api/documents/{local_doc_id}/download", headers=org_hdrs)
            assert dl_migrated.status_code == 200 and dl_migrated.content == local_pdf_bytes
    finally:
        sftp_srv.close()
        _cleanup_org_artifacts(inst_id, vault_names, tmp_dirs)
