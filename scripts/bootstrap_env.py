#!/usr/bin/env python3
"""Generate production .env from .env.example on first VPS bootstrap with signed Supabase JWTs."""
from __future__ import annotations

import base64
import hashlib
import hmac
import json
import os
import secrets


def b64(data: dict) -> str:
    return (
        base64.urlsafe_b64encode(json.dumps(data, separators=(",", ":")).encode())
        .rstrip(b"=")
        .decode()
    )


def sign_jwt(role: str, secret: str) -> str:
    msg = f"{b64({'alg': 'HS256', 'typ': 'JWT'})}.{b64({'role': role, 'iss': 'supabase', 'iat': 1700000000, 'exp': 2100000000})}"
    sig = base64.urlsafe_b64encode(hmac.new(secret.encode(), msg.encode(), hashlib.sha256).digest()).rstrip(b"=").decode()
    return f"{msg}.{sig}"


def main() -> None:
    if os.path.exists(".env"):
        return
    with open(".env.example", "r", encoding="utf-8") as f:
        text = f.read()

    jwt_sec = secrets.token_urlsafe(40)
    repls = {
        "change_me_postgres_password": secrets.token_hex(16),
        "change_me_redis_password": secrets.token_hex(16),
        "change-me-supabase-jwt-secret-minimum-32-chars": jwt_sec,
        "change-me-app-secret-key-minimum-32-characters": secrets.token_hex(32),
        "change-me-meta-crypto-key-32-chars!": secrets.token_hex(16),
        "change_me_studio_password": secrets.token_hex(12),
        "replace-with-signed-anon-jwt": sign_jwt("anon", jwt_sec),
        "replace-with-signed-service-role-jwt": sign_jwt("service_role", jwt_sec),
    }
    for k, v in repls.items():
        text = text.replace(k, v)

    with open(".env", "w", encoding="utf-8") as f:
        f.write(text)
    os.chmod(".env", 0o600)
    print("Bootstrapped .env cleanly")


if __name__ == "__main__":
    main()
