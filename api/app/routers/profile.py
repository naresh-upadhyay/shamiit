"""
My Profile, Appearance Preferences (Light/Dark Theme & Accent Color) & Password Change.
"""
from __future__ import annotations

import json
from typing import Any, Dict, Optional

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel

from app.core.security import get_current_user, record_audit_log
from app.services.db_pool import exec_one, exec_sql
from app.services.supabase_service import gotrue_update_password

router = APIRouter(prefix="/api/profile", tags=["Profile"])


class ProfileUpdateRequest(BaseModel):
    full_name: Optional[str] = None
    phone: Optional[str] = None
    department: Optional[str] = None
    designation: Optional[str] = None
    bio: Optional[str] = None
    timezone: Optional[str] = None
    language: Optional[str] = None
    preferred_theme: Optional[str] = None
    preferred_primary_color: Optional[str] = None
    preferred_zoom_scale: Optional[float] = None
    preferred_hide_horizontal_scrollbar: Optional[bool] = None
    notification_topics: Optional[Dict[str, Any]] = None
    city: Optional[str] = None
    country: Optional[str] = None


class PasswordChangeRequest(BaseModel):
    current_password: str
    new_password: str


@router.get("")
async def get_profile(user: dict = Depends(get_current_user)):
    xp = await exec_one(
        "SELECT total_xp, current_level, streak_days, monthly_xp FROM public.team_xp_profiles WHERE user_id = %s::uuid;",
        (user["id"],),
    )
    return {"success": True, "data": {**user, "xp": xp or {"total_xp": 0, "current_level": 1, "streak_days": 0}}}


@router.put("")
async def update_profile(body: ProfileUpdateRequest, user: dict = Depends(get_current_user)):
    zoom_val = None
    if body.preferred_zoom_scale is not None:
        zoom_val = round(max(0.50, min(1.50, float(body.preferred_zoom_scale))), 2)
    updated = await exec_one(
        """
        UPDATE public.master_users
        SET full_name = COALESCE(%s, full_name),
            phone = COALESCE(%s, phone),
            department = COALESCE(%s, department),
            designation = COALESCE(%s, designation),
            bio = COALESCE(%s, bio),
            timezone = COALESCE(%s, timezone),
            language = COALESCE(%s, language),
            preferred_theme = COALESCE(%s, preferred_theme),
            preferred_primary_color = COALESCE(%s, preferred_primary_color),
            preferred_zoom_scale = COALESCE(%s, preferred_zoom_scale),
            preferred_hide_horizontal_scrollbar = COALESCE(%s, preferred_hide_horizontal_scrollbar),
            notification_topics = CASE WHEN %s::jsonb IS NOT NULL THEN COALESCE(notification_topics, '{}'::jsonb) || %s::jsonb ELSE notification_topics END,
            city = COALESCE(%s, city),
            country = COALESCE(%s, country),
            updated_at = NOW()
        WHERE id = %s::uuid
        RETURNING id::text, email, full_name, phone, department, designation, bio,
                  timezone, language, preferred_theme, preferred_primary_color,
                  COALESCE(preferred_zoom_scale, 1.00)::float8 AS preferred_zoom_scale,
                  COALESCE(preferred_hide_horizontal_scrollbar, FALSE) AS preferred_hide_horizontal_scrollbar,
                  COALESCE(notification_topics, '{}'::jsonb) AS notification_topics,
                  city, country;
        """,
        (
            body.full_name,
            body.phone,
            body.department,
            body.designation,
            body.bio,
            body.timezone,
            body.language,
            body.preferred_theme,
            body.preferred_primary_color,
            zoom_val,
            body.preferred_hide_horizontal_scrollbar,
            json.dumps(body.notification_topics) if body.notification_topics is not None else None,
            json.dumps(body.notification_topics) if body.notification_topics is not None else None,
            body.city,
            body.country,
            user["id"],
        ),
    )
    if any(
        x is not None
        for x in (
            body.preferred_theme,
            body.preferred_primary_color,
            zoom_val,
            body.preferred_hide_horizontal_scrollbar,
            body.notification_topics,
        )
    ):
        try:
            await exec_sql(
                """
                UPDATE public.platform_users
                SET preferred_theme = COALESCE(NULLIF(TRIM(%s), ''), preferred_theme),
                    preferred_primary_color = COALESCE(NULLIF(TRIM(%s), ''), preferred_primary_color),
                    preferred_zoom_scale = COALESCE(%s, preferred_zoom_scale),
                    preferred_hide_horizontal_scrollbar = COALESCE(%s, preferred_hide_horizontal_scrollbar),
                    notification_topics = CASE WHEN %s::jsonb IS NOT NULL THEN COALESCE(notification_topics, '{}'::jsonb) || %s::jsonb ELSE notification_topics END,
                    updated_at = NOW()
                WHERE id = %s::uuid OR LOWER(email) = LOWER(%s);
                """,
                (
                    body.preferred_theme,
                    body.preferred_primary_color,
                    zoom_val,
                    body.preferred_hide_horizontal_scrollbar,
                    json.dumps(body.notification_topics) if body.notification_topics is not None else None,
                    json.dumps(body.notification_topics) if body.notification_topics is not None else None,
                    user["id"],
                    user.get("email", ""),
                ),
            )
            await exec_sql(
                """
                UPDATE public.profiles
                SET preferred_theme = COALESCE(NULLIF(TRIM(%s), ''), preferred_theme),
                    preferred_primary_color = COALESCE(NULLIF(TRIM(%s), ''), preferred_primary_color),
                    preferred_zoom_scale = COALESCE(%s, preferred_zoom_scale),
                    preferred_hide_horizontal_scrollbar = COALESCE(%s, preferred_hide_horizontal_scrollbar),
                    updated_at = NOW()
                WHERE id = %s::uuid OR LOWER(email) = LOWER(%s);
                """,
                (
                    body.preferred_theme,
                    body.preferred_primary_color,
                    zoom_val,
                    body.preferred_hide_horizontal_scrollbar,
                    user["id"],
                    user.get("email", ""),
                ),
            )
        except Exception:
            pass
    await record_audit_log(
        actor_id=user["id"],
        actor_email=user["email"],
        action="profile_updated",
        resource_type="user",
        resource_id=user["id"],
    )
    return {"success": True, "data": updated}


@router.post("/password")
async def change_password(body: PasswordChangeRequest, user: dict = Depends(get_current_user)):
    from app.services.otp_auth_service import validate_password_complexity
    validate_password_complexity(body.new_password)
    chk = await exec_one(
        "SELECT (password_hash = crypt(%s, password_hash)) AS ok FROM public.master_users WHERE id = %s::uuid;",
        (body.current_password, user["id"]),
    )
    if not chk or not chk["ok"]:
        raise HTTPException(status_code=400, detail="Current password is incorrect")

    await exec_sql(
        "UPDATE public.master_users SET password_hash = crypt(%s, gen_salt('bf')), updated_at = NOW() WHERE id = %s::uuid;",
        (body.new_password, user["id"]),
        fetch=False,
    )
    u_row = await exec_one(
        """
        SELECT COALESCE(u.auth_user_id, au.id)::text AS auth_uid, u.auth_user_id IS NULL AS needs_backfill
        FROM public.master_users u
        LEFT JOIN auth.users au ON LOWER(au.email) = LOWER(u.email) AND au.deleted_at IS NULL
        WHERE u.id = %s::uuid;
        """,
        (user["id"],),
    )
    if u_row and u_row.get("auth_uid"):
        ok_gt = await gotrue_update_password(u_row["auth_uid"], body.new_password)
        if not ok_gt:
            import logging
            logging.getLogger(__name__).warning("gotrue_update_password returned False for user=%s", user["id"])
        if u_row.get("needs_backfill"):
            await exec_sql(
                "UPDATE public.master_users SET auth_user_id = %s::uuid WHERE id = %s::uuid;",
                (u_row["auth_uid"], user["id"]),
                fetch=False,
            )
    cur_sid = user.get("session_id")
    if cur_sid:
        await exec_sql(
            "UPDATE public.master_sessions SET is_revoked = TRUE WHERE user_id = %s::uuid AND id <> %s::uuid AND is_revoked = FALSE;",
            (user["id"], cur_sid),
            fetch=False,
        )
    else:
        await exec_sql(
            "UPDATE public.master_sessions SET is_revoked = TRUE WHERE user_id = %s::uuid AND is_revoked = FALSE;",
            (user["id"],),
            fetch=False,
        )
    await record_audit_log(
        actor_id=user["id"],
        actor_email=user["email"],
        action="password_changed",
        resource_type="user",
        resource_id=user["id"],
        severity="warning",
    )
    return {"success": True, "message": "Password updated"}
