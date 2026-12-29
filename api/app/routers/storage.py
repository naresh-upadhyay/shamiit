"""
Supabase File Storage Router — Upload, List, Download URL & Delete via Supabase Storage API.
"""
from __future__ import annotations

import re
import secrets
from typing import Optional

from fastapi import APIRouter, Depends, File, Form, HTTPException, UploadFile

from app.core.security import get_current_user, record_audit_log, require_permission
from app.services.db_pool import exec_one, exec_sql
from app.services.supabase_service import storage_delete_object, storage_upload_object

router = APIRouter(prefix="/api/storage", tags=["Supabase Storage"])

_ALLOWED_BUCKETS = {"master-assets", "partner-agreements", "avatars"}


def _safe_filename(name: str) -> str:
    clean = re.sub(r"[^a-zA-Z0-9._-]+", "_", (name or "file.bin").strip())
    return clean[:120] or "file.bin"


@router.get("/buckets")
async def list_storage_buckets(user: dict = Depends(require_permission("platform.data.read", "platform.documents.read"))):
    rows = await exec_sql(
        "SELECT id, name, public, file_size_limit, created_at FROM storage.buckets ORDER BY name;"
    )
    return {"success": True, "data": rows}


@router.get("/files")
async def list_storage_files(
    bucket: Optional[str] = None,
    partner_id: Optional[str] = None,
    category: Optional[str] = None,
    user: dict = Depends(require_permission("platform.data.read", "platform.documents.read")),
):
    clauses = ["1=1"]
    params: list = []
    if not (user.get("is_company_owner") or user.get("is_platform_owner")):
        caller_pid = str(user.get("partner_id") or user.get("org_id") or "").strip()
        if caller_pid:
            clauses.append("(f.partner_id = %s::uuid OR f.uploaded_by = %s::uuid)")
            params.extend([caller_pid, user["id"]])
        else:
            clauses.append("f.uploaded_by = %s::uuid")
            params.append(user["id"])
    if bucket:
        clauses.append("f.bucket = %s")
        params.append(bucket)
    if partner_id:
        clauses.append("f.partner_id = %s::uuid")
        params.append(partner_id)
    if category:
        clauses.append("f.category = %s")
        params.append(category)

    rows = await exec_sql(
        f"""
        SELECT f.id::text, f.bucket, f.object_path, f.original_filename,
               f.content_type, f.size_bytes, f.public_url, f.category,
               f.partner_id::text, p.company_name AS partner_name,
               u.full_name AS uploaded_by_name, f.created_at
        FROM public.master_storage_files f
        LEFT JOIN public.master_partners p ON p.id = f.partner_id
        LEFT JOIN public.master_users u ON u.id = f.uploaded_by
        WHERE {' AND '.join(clauses)}
        ORDER BY f.created_at DESC
        LIMIT 100;
        """,
        tuple(params),
    )
    return {"success": True, "data": rows}


_ALLOWED_UPLOAD_EXTS = {
    ".png", ".jpg", ".jpeg", ".webp", ".gif", ".pdf", ".csv", ".txt",
    ".doc", ".docx", ".xls", ".xlsx", ".zip", ".mp4", ".mp3",
}
_ALLOWED_UPLOAD_MIMES = {
    "image/png", "image/jpeg", "image/webp", "image/gif", "application/pdf",
    "text/csv", "text/plain", "application/msword",
    "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
    "application/vnd.ms-excel",
    "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
    "application/zip", "video/mp4", "audio/mpeg", "application/octet-stream",
}


@router.post("/upload")
async def upload_file_to_supabase(
    file: UploadFile = File(...),
    bucket: str = Form("master-assets"),
    category: str = Form("general"),
    partner_id: Optional[str] = Form(None),
    user: dict = Depends(require_permission("platform.documents.crud.create", "platform.data.crud.create")),
):
    target_bucket = bucket.strip() if bucket.strip() in _ALLOWED_BUCKETS else "master-assets"
    data = await file.read()
    if not data:
        raise HTTPException(status_code=400, detail="Uploaded file is empty")
    if len(data) > 50 * 1024 * 1024:
        raise HTTPException(status_code=413, detail="File exceeds 50 MB limit")

    safe_name = _safe_filename(file.filename or "upload.bin")
    ext = ("." + safe_name.rsplit(".", 1)[-1].lower()) if "." in safe_name else ""
    if ext and ext not in _ALLOWED_UPLOAD_EXTS:
        raise HTTPException(status_code=400, detail=f"File extension '{ext}' is not allowed")
    content_type = (file.content_type or "application/octet-stream").split(";", 1)[0].strip().lower()
    if content_type not in _ALLOWED_UPLOAD_MIMES:
        raise HTTPException(status_code=400, detail=f"MIME type '{content_type}' is not allowed")

    if partner_id and not (user.get("is_company_owner") or user.get("is_platform_owner")):
        caller_pid = str(user.get("partner_id") or user.get("org_id") or "").strip().lower()
        if not caller_pid or caller_pid != str(partner_id).strip().lower():
            raise HTTPException(status_code=403, detail="Cannot upload files under another partner")

    safe_cat = re.sub(r"[^a-zA-Z0-9_-]", "", (category or "general").strip())[:40] or "general"
    prefix = f"partners/{partner_id}" if partner_id else f"users/{user['id']}"
    object_path = f"{prefix}/{safe_cat}/{secrets.token_hex(6)}_{safe_name}"

    try:
        await storage_upload_object(target_bucket, object_path, data, content_type)
    except Exception:
        raise HTTPException(status_code=502, detail="File storage upload failed")

    public_url = f"/storage/v1/object/public/{target_bucket}/{object_path}"
    row = await exec_one(
        """
        INSERT INTO public.master_storage_files
            (bucket, object_path, original_filename, content_type, size_bytes, public_url, category, partner_id, uploaded_by)
        VALUES (%s, %s, %s, %s, %s, %s, %s, %s::uuid, %s::uuid)
        RETURNING id::text, bucket, object_path, original_filename, content_type, size_bytes, public_url, category, partner_id::text, created_at;
        """,
        (
            target_bucket,
            object_path,
            file.filename or safe_name,
            content_type,
            len(data),
            public_url,
            category.strip(),
            partner_id or None,
            user["id"],
        ),
    )

    if category == "avatar":
        await exec_sql(
            "UPDATE public.master_users SET avatar_url = %s, updated_at = NOW() WHERE id = %s::uuid;",
            (public_url, user["id"]),
            fetch=False,
        )

    await record_audit_log(
        actor_id=user["id"],
        actor_email=user["email"],
        action="supabase_storage_upload",
        resource_type="storage_file",
        resource_id=row["id"],
        metadata={"bucket": target_bucket, "object_path": object_path, "size": len(data)},
    )
    return {"success": True, "data": row}


@router.delete("/files/{file_id}")
async def delete_storage_file(file_id: str, user: dict = Depends(require_permission("platform.documents.crud.delete", "platform.data.crud.delete"))):
    row = await exec_one(
        "SELECT id::text, bucket, object_path, uploaded_by::text, partner_id::text FROM public.master_storage_files WHERE id = %s::uuid;",
        (file_id,),
    )
    if not row:
        raise HTTPException(status_code=404, detail="File not found")

    is_owner = bool(user.get("is_company_owner") or user.get("is_platform_owner"))
    is_uploader = str(row.get("uploaded_by") or "").lower() == str(user.get("id") or "").lower()
    if not is_owner and not is_uploader:
        raise HTTPException(status_code=403, detail="You are not authorized to delete this file")

    await storage_delete_object(row["bucket"], row["object_path"])
    await exec_sql("DELETE FROM public.master_storage_files WHERE id = %s::uuid;", (file_id,), fetch=False)
    await record_audit_log(
        actor_id=user["id"],
        actor_email=user["email"],
        action="supabase_storage_delete",
        resource_type="storage_file",
        resource_id=file_id,
    )
    return {"success": True}
