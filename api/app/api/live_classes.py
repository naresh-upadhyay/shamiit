"""Lightweight LiveKit URL & calendar sync helper for non-academic deployments."""
from __future__ import annotations
import os
from typing import Optional
from fastapi import Request


async def sync_schedule_to_live_class(
    schedule_id: Optional[str],
    institute_id: Optional[str] = None,
    user_id: Optional[str] = None,
) -> Optional[str]:
    return None


def resolve_browser_livekit_url(request: Optional[Request] = None) -> str:
    if request is not None:
        host_hdr = (
            request.headers.get("x-forwarded-host")
            or request.headers.get("host")
            or ""
        ).strip()
        proto = (
            request.headers.get("x-forwarded-proto")
            or request.url.scheme
            or "http"
        ).split(",")[0].strip().lower()
        if host_hdr:
            ws_scheme = "wss" if proto == "https" else "ws"
            return f"{ws_scheme}://{host_hdr}"
    return os.environ.get("LIVEKIT_PUBLIC_URL") or os.environ.get("LIVEKIT_URL") or "ws://localhost:7880"
