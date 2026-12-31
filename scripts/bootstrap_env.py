#!/usr/bin/env python3
"""Generate production .env from .env.example on first VPS bootstrap with signed Supabase JWTs."""
from __future__ import annotations

import base64
import hashlib
import hmac
import json
import os
import secrets
import subprocess
import sys


def _read_running_container_env(container: str, key: str) -> str | None:
    try:
        res = subprocess.run(
            ["docker", "inspect", container, "--format", "{{range .Config.Env}}{{println .}}{{end}}"],
            capture_output=True,
            text=True,
            timeout=5,
            check=False,
        )
        if res.returncode != 0:
            return None
        prefix = f"{key}="
        for line in res.stdout.splitlines():
            if line.startswith(prefix):
                return line[len(prefix):].strip()
    except Exception:
        return None
    return None


def _ensure_missing_env() -> None:
    if not os.path.exists(".env"):
        return
    with open(".env", "r", encoding="utf-8") as f:
        lines = f.read().splitlines()

    existing: dict[str, str] = {}
    for line in lines:
        s = line.strip()
        if not s or s.startswith("#") or "=" not in s:
            continue
        k, v = s.split("=", 1)
        existing[k.strip()] = v.strip()

    additions: list[str] = []

    def need(key: str) -> bool:
        return not existing.get(key)

    if need("APP_SECRET_KEY"):
        additions.append(f"APP_SECRET_KEY={secrets.token_hex(32)}")
    if need("MINIO_ACCESS_KEY"):
        val = _read_running_container_env("shamiit-master-minio", "MINIO_ROOT_USER") or ("shamiit_minio_" + secrets.token_hex(6))
        additions.append(f"MINIO_ACCESS_KEY={val}")
    if need("MINIO_SECRET_KEY"):
        val = _read_running_container_env("shamiit-master-minio", "MINIO_ROOT_PASSWORD") or secrets.token_hex(24)
        additions.append(f"MINIO_SECRET_KEY={val}")
    if need("LIVEKIT_URL"):
        additions.append("LIVEKIT_URL=ws://master-livekit:7880")
    if need("LIVEKIT_API_KEY"):
        additions.append(f"LIVEKIT_API_KEY=lk_{secrets.token_hex(8)}")
    if need("LIVEKIT_API_SECRET"):
        additions.append(f"LIVEKIT_API_SECRET={secrets.token_hex(24)}")
    if need("COTURN_SECRET"):
        val = _read_running_container_env("shamiit-master-api", "COTURN_SECRET") or secrets.token_hex(24)
        additions.append(f"COTURN_SECRET={val}")

    if additions:
        added_keys = {item.split("=", 1)[0] for item in additions}
        kept_lines = [
            ln for ln in lines
            if not (("=" in ln) and ln.split("=", 1)[0].strip() in added_keys and not ln.split("=", 1)[1].strip())
        ]
        with open(".env", "w", encoding="utf-8") as f:
            if kept_lines:
                f.write("\n".join(kept_lines).rstrip("\n") + "\n")
            f.write("\n".join(additions) + "\n")
        os.chmod(".env", 0o600)
        print(f"Backfilled {len(additions)} missing required .env variable(s)")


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
        if "--ensure-missing" in sys.argv:
            _ensure_missing_env()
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
        "change_me_minio_access_key": "shamiit_minio_" + secrets.token_hex(6),
        "change_me_minio_secret_key": secrets.token_hex(24),
        "change_me_livekit_api_key": "lk_" + secrets.token_hex(8),
        "change_me_livekit_api_secret": secrets.token_hex(24),
        "change_me_coturn_secret": secrets.token_hex(24),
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
