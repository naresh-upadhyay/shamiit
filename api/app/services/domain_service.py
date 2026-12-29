"""
Multi-Tenant Custom Domain Service, Dynamic Hosting Detector & DNS/TLS Prober
=============================================================================
- Detects the active server IPv4 and hosting domain dynamically (zero hardcoded
  host/IP assumptions, so the stack can move cleanly across servers/domains).
- Generates GitHub-Pages-style DNS instructions (CNAME/A + TXT) per domain.
- Resolves live DNS records (system resolver + DoH fallback) and probes HTTPS/TLS.
- Synchronizes Nginx static portal routing maps without container rebuilds.
- Enforces strict domain-to-institute login & session isolation across tenants.
"""

from __future__ import annotations

import asyncio
import ipaddress
import os
import re
import socket
import ssl
import time
import urllib.parse
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

import httpx
from fastapi import HTTPException, Request

from app.services.db_pool import call_sp, exec_sql_sync

_HOST_CACHE: Dict[str, Tuple[Dict[str, Any], float]] = {}
_ALLOWED_ORIGINS_CACHE: Dict[str, Any] = {"ts": 0.0, "hosts": set()}
_PUBLIC_IP_CACHE: Dict[str, Any] = {"ts": 0.0, "ip": ""}
_PUBLIC_IPV6_CACHE: Dict[str, Any] = {"ts": 0.0, "ip": ""}

_TENANT_CACHE_TTL = 15.0
_PUBLIC_IP_TTL = 600.0

_DOMAIN_RE = re.compile(
    r"^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?(\.[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?)+$"
)
_PARENTS = Path(__file__).resolve().parents
_DEFAULT_LOCAL_MAP = (
    (_PARENTS[4] if len(_PARENTS) > 4 else _PARENTS[-1])
    / "volumes"
    / "assets"
    / "nginx_domains"
    / "portal_map.conf"
)
_PORTAL_MAP_PATH = Path(
    os.environ.get(
        "NGINX_PORTAL_MAP_PATH",
        "/app/assets/nginx_domains/portal_map.conf"
        if os.path.exists("/app/assets")
        else str(_DEFAULT_LOCAL_MAP),
    )
)


def normalize_hostname(raw: Optional[str]) -> str:
    """Normalize a URL, origin, or host header into a clean lowercase hostname."""
    if not raw:
        return ""
    val = str(raw).strip().lower()
    if "," in val:
        val = val.split(",")[0].strip()
    if "://" in val:
        try:
            parsed = urllib.parse.urlparse(val)
            val = parsed.hostname or val
        except Exception:
            val = val.split("://", 1)[1]
    val = val.split("/", 1)[0].split("?", 1)[0].strip()
    if val.startswith("[") and "]" in val:
        val = val[1 : val.index("]")]
    elif ":" in val:
        val = val.split(":", 1)[0]
    return val.rstrip(".")


def is_local_or_ip_host(host: str) -> bool:
    """Return True for localhost, testserver, loopback, or raw IP literals."""
    h = normalize_hostname(host)
    if not h or h in ("localhost", "testserver", "edushamiit-api", "api", "nginx", "caddy"):
        return True
    try:
        ipaddress.ip_address(h)
        return True
    except ValueError:
        return False


def get_partner_portal_hosts() -> List[str]:
    """
    Return normalized non-gateway hostnames explicitly configured in env for Partner UI.
    Never implicitly reserves edu.shamiit.com / academic.shamiit.com / partners.shamiit.com —
    every Partner portal hostname must be explicitly registered to an active Partner in DB.
    """
    gateway_hosts = {
        "shamiit.com",
        "www.shamiit.com",
        "master.shamiit.com",
        "edu.shamiit.com",
        "academic.shamiit.com",
        "partners.shamiit.com",
        "platform.shamiit.com",
    }
    hosts: set[str] = set()
    for env_key in ("PARTNER_PORTAL_HOSTS", "PLATFORM_UI_HOSTS", "PLATFORM_HOSTNAMES"):
        for raw in (os.environ.get(env_key, "")).split(","):
            nh = normalize_hostname(raw)
            if (
                nh
                and not is_local_or_ip_host(nh)
                and nh not in gateway_hosts
                and not nh.startswith(("eduapi.", "api.", "panel.", "master."))
            ):
                hosts.add(nh)
    return sorted(hosts)


def is_reserved_platform_host(host: str) -> bool:
    """Block binding localhost, raw IPs, API hostnames, or SHAMIIT Company Control Plane hosts to a single Partner."""
    h = normalize_hostname(host)
    if not h or is_local_or_ip_host(h):
        return True
    if h.startswith("eduapi.") or h.startswith("api.") or h.startswith("panel.") or h.startswith("master."):
        return True
    explicit_platform_hosts = {
        "shamiit.com",
        "www.shamiit.com",
        "master.shamiit.com",
    }
    for env_key in ("PLATFORM_HOSTNAMES", "PLATFORM_UI_HOSTS", "PLATFORM_PUBLIC_DOMAIN"):
        for x in (os.environ.get(env_key, "")).split(","):
            nx = normalize_hostname(x)
            if nx and nx not in ("partners.shamiit.com", "platform.shamiit.com", "edu.shamiit.com", "academic.shamiit.com"):
                explicit_platform_hosts.add(nx)
    for env_url in (
        os.environ.get("SITE_URL"),
        os.environ.get("SUPABASE_PUBLIC_URL"),
        os.environ.get("API_EXTERNAL_URL"),
        os.environ.get("LIVEKIT_PUBLIC_URL"),
    ):
        if env_url:
            nh = normalize_hostname(env_url)
            if nh:
                explicit_platform_hosts.add(nh)
    return h in explicit_platform_hosts


def extract_request_hostname(request: Request, explicit_host: Optional[str] = None) -> Tuple[str, str]:
    """
    Determine the UI domain initiating a request.
    Returns (hostname, source) where browser-controlled `origin` / `referer`
    take strict precedence over spoofable custom headers for security checks.
    """
    origin = normalize_hostname(request.headers.get("origin"))
    if origin and not is_local_or_ip_host(origin):
        return origin, "origin"

    referer = normalize_hostname(request.headers.get("referer"))
    if referer and not is_local_or_ip_host(referer):
        return referer, "referer"

    if explicit_host:
        eh = normalize_hostname(explicit_host)
        if eh:
            return eh, "explicit"

    tenant_hdr = normalize_hostname(
        request.headers.get("x-tenant-host") or request.headers.get("X-Tenant-Host")
    )
    if tenant_hdr and not is_local_or_ip_host(tenant_hdr):
        return tenant_hdr, "x-tenant-host"

    fwd_host = normalize_hostname(request.headers.get("x-forwarded-host"))
    if fwd_host:
        return fwd_host, "x-forwarded-host"

    host_hdr = normalize_hostname(request.headers.get("host"))
    if host_hdr:
        return host_hdr, "host"

    return origin or referer or "", "fallback"


_MASTER_EPOCH_FILE = Path("/tmp/shamiit_master_domain_cache.epoch")
_WORKER_EPOCH: List[str] = [""]


def _read_epoch_marker() -> str:
    try:
        if _MASTER_EPOCH_FILE.exists():
            return _MASTER_EPOCH_FILE.read_text(encoding="utf-8").strip()
    except Exception:
        pass
    return ""


def _sync_worker_domain_cache() -> None:
    cur = _read_epoch_marker()
    if cur and cur != _WORKER_EPOCH[0]:
        _HOST_CACHE.clear()
        _ALLOWED_ORIGINS_CACHE["ts"] = 0.0
        _ALLOWED_ORIGINS_CACHE["hosts"] = set()
        _WORKER_EPOCH[0] = cur


def invalidate_domain_cache() -> None:
    _HOST_CACHE.clear()
    _ALLOWED_ORIGINS_CACHE["ts"] = 0.0
    _ALLOWED_ORIGINS_CACHE["hosts"] = set()
    marker = str(time.time_ns())
    _WORKER_EPOCH[0] = marker
    try:
        tmp = Path(f"/tmp/shamiit_master_domain_cache.epoch.{os.getpid()}")
        tmp.write_text(marker, encoding="utf-8")
        tmp.replace(_MASTER_EPOCH_FILE)
    except Exception:
        pass


def _detect_server_public_ip_sync() -> str:
    """Detect the server's live public IPv4 dynamically without hardcoding."""
    env_ip = (os.environ.get("PLATFORM_PUBLIC_IP") or "").strip()
    if env_ip:
        return env_ip

    now = time.time()
    if _PUBLIC_IP_CACHE["ip"] and (now - _PUBLIC_IP_CACHE["ts"] < _PUBLIC_IP_TTL):
        return _PUBLIC_IP_CACHE["ip"]

    detected = ""
    # Skip external network echo during isolated pytest runs when TESTING=1
    if os.environ.get("TESTING") != "1":
        for endpoint in ("https://api.ipify.org", "https://ifconfig.me/ip", "https://checkip.amazonaws.com"):
            try:
                with httpx.Client(timeout=1.5) as client:
                    resp = client.get(endpoint)
                cand = (resp.text or "").strip()
                ip_obj = ipaddress.ip_address(cand)
                if ip_obj.version == 4 and not ip_obj.is_private and not ip_obj.is_loopback:
                    detected = cand
                    break
            except Exception:
                continue

    if not detected:
        # Try resolving configured public URLs (e.g. SUPABASE_PUBLIC_URL / API_EXTERNAL_URL)
        for candidate_url in (
            os.environ.get("PLATFORM_PUBLIC_DOMAIN"),
            os.environ.get("LIVEKIT_PUBLIC_URL"),
            os.environ.get("SUPABASE_PUBLIC_URL"),
            os.environ.get("API_EXTERNAL_URL"),
        ):
            host = normalize_hostname(candidate_url)
            if host and not is_local_or_ip_host(host):
                try:
                    ips = socket.gethostbyname_ex(host)[2]
                    for ip_str in ips:
                        ip_obj = ipaddress.ip_address(ip_str)
                        if ip_obj.version == 4 and not ip_obj.is_private:
                            detected = ip_str
                            break
                    if detected:
                        break
                except Exception:
                    continue

    if not detected:
        try:
            with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
                s.connect(("8.8.8.8", 80))
                detected = s.getsockname()[0]
        except Exception:
            detected = "127.0.0.1"

    _PUBLIC_IP_CACHE["ip"] = detected
    _PUBLIC_IP_CACHE["ts"] = now
    return detected


def _resolve_a_records_sync(host: str) -> List[str]:
    if not host:
        return []
    try:
        infos = socket.getaddrinfo(host, None, socket.AF_INET, socket.SOCK_STREAM)
        ips = sorted({item[4][0] for item in infos if item[4]})
        return ips
    except Exception:
        return []


def _resolve_aaaa_records_sync(host: str) -> List[str]:
    if not host:
        return []
    try:
        infos = socket.getaddrinfo(host, None, socket.AF_INET6, socket.SOCK_STREAM)
        ips = sorted({item[4][0].split("%")[0] for item in infos if item[4]})
        return ips
    except Exception:
        return []


def _detect_server_public_ipv6_sync(platform_host: str = "") -> str:
    env_ip6 = (os.environ.get("PLATFORM_PUBLIC_IPV6") or "").strip()
    if env_ip6:
        return env_ip6
    now = time.time()
    if _PUBLIC_IPV6_CACHE["ip"] and (now - _PUBLIC_IPV6_CACHE["ts"] < _PUBLIC_IP_TTL):
        return _PUBLIC_IPV6_CACHE["ip"]
    detected = ""
    if platform_host and not is_local_or_ip_host(platform_host):
        v6s = _resolve_aaaa_records_sync(platform_host)
        for cand in v6s:
            try:
                ip_obj = ipaddress.ip_address(cand)
                if ip_obj.version == 6 and not ip_obj.is_private and not ip_obj.is_loopback:
                    detected = cand
                    break
            except ValueError:
                continue
    _PUBLIC_IPV6_CACHE["ip"] = detected
    _PUBLIC_IPV6_CACHE["ts"] = now
    return detected


def _doh_lookup_sync(domain: str, rtype: str) -> List[str]:
    """Query public DNS-over-HTTPS (no extra binary dependencies) for live CNAME/A/TXT records."""
    if os.environ.get("TESTING") == "1" or not domain:
        return []
    for url in (
        f"https://cloudflare-dns.com/dns-query?name={urllib.parse.quote(domain)}&type={rtype}",
        f"https://dns.google/resolve?name={urllib.parse.quote(domain)}&type={rtype}",
    ):
        try:
            with httpx.Client(timeout=2.5) as client:
                r = client.get(url, headers={"Accept": "application/dns-json"})
            if r.status_code == 200:
                answers = r.json().get("Answer") or []
                vals: List[str] = []
                for ans in answers:
                    data = str(ans.get("data") or "").strip().strip('"').rstrip(".")
                    if data:
                        vals.append(data)
                if vals:
                    return vals
        except Exception:
            continue
    return []


def get_dynamic_hosting_info(request: Optional[Request] = None) -> Dict[str, Any]:
    """
    Compute live platform hosting coordinates dynamically from the active HTTP
    request and server environment, never hardcoding a fixed domain or IP.
    """
    server_ip = _detect_server_public_ip_sync()

    req_host = ""
    req_scheme = "https"
    if request is not None:
        req_host, _ = extract_request_hostname(request)
        req_scheme = (
            (request.headers.get("x-forwarded-proto") or request.url.scheme or "https")
            .split(",")[0]
            .strip()
            .lower()
        )

    env_domain = normalize_hostname(os.environ.get("PLATFORM_PUBLIC_DOMAIN"))
    gateway_host = normalize_hostname(
        os.environ.get("PLATFORM_CNAME_TARGET")
        or os.environ.get("PLATFORM_EDGE_CNAME")
        or os.environ.get("SUPABASE_PUBLIC_URL")
        or os.environ.get("API_EXTERNAL_URL")
    )

    platform_host = (
        env_domain
        or (req_host if req_host and not is_local_or_ip_host(req_host) else "")
        or gateway_host
        or req_host
        or server_ip
    )

    platform_ips = _resolve_a_records_sync(platform_host) if platform_host and not is_local_or_ip_host(platform_host) else []
    gateway_ips = _resolve_a_records_sync(gateway_host) if gateway_host and not is_local_or_ip_host(gateway_host) else []

    platform_points_to_this_server = bool(server_ip and server_ip in platform_ips)
    gateway_points_to_this_server = bool(server_ip and server_ip in gateway_ips)

    explicit_cname = normalize_hostname(
        os.environ.get("PLATFORM_CNAME_TARGET") or os.environ.get("PLATFORM_EDGE_CNAME")
    )
    if explicit_cname:
        cname_target = explicit_cname
    elif platform_host and not is_local_or_ip_host(platform_host) and (
        platform_points_to_this_server or not platform_ips or not gateway_points_to_this_server
    ):
        cname_target = platform_host
    elif gateway_host and not is_local_or_ip_host(gateway_host) and gateway_points_to_this_server:
        cname_target = gateway_host
    else:
        cname_target = platform_host or server_ip

    cname_target_points_to_server = bool(
        (cname_target == platform_host and platform_points_to_this_server)
        or (cname_target == gateway_host and gateway_points_to_this_server)
    )

    platform_ipv6s = _resolve_aaaa_records_sync(platform_host) if platform_host and not is_local_or_ip_host(platform_host) else []
    server_ipv6 = _detect_server_public_ipv6_sync(platform_host)

    return {
        "platform_host": platform_host,
        "platform_origin": f"{req_scheme}://{platform_host}" if platform_host else "",
        "gateway_host": gateway_host,
        "server_public_ip": server_ip,
        "server_public_ipv6": server_ipv6,
        "platform_resolved_ips": platform_ips,
        "platform_resolved_ipv6s": platform_ipv6s,
        "cname_target": cname_target,
        "platform_points_to_server": platform_points_to_this_server,
        "cname_target_points_to_server": cname_target_points_to_server,
        "https_automation": "letsencrypt_edge_and_caddy",
        "portal_endpoints": {
            "admin_login_path": "/login",
            "academic_login_path": "/login",
            "health_path": "/health",
        },
    }


def split_domain_parts(domain: str) -> Tuple[str, str, bool]:
    """
    Split domain into (record_name, root_domain, is_apex).
    Handles both standard TLDs (institute.com) and 2-level ccTLDs (institute.edu.in, institute.co.uk).
    """
    clean = normalize_hostname(domain)
    labels = clean.split(".") if clean else []
    if len(labels) <= 2:
        return "@", clean, True
    second_level_suffixes = {
        "co.in", "edu.in", "ac.in", "org.in", "net.in", "gov.in",
        "co.uk", "ac.uk", "org.uk", "edu.au", "com.au", "co.za",
    }
    tail2 = ".".join(labels[-2:])
    if tail2 in second_level_suffixes and len(labels) == 3:
        return "@", clean, True
    if tail2 in second_level_suffixes and len(labels) > 3:
        return ".".join(labels[:-3]), ".".join(labels[-3:]), False
    return ".".join(labels[:-2]), ".".join(labels[-2:]), False


def build_dns_instructions(
    domain: str,
    hosting_info: Dict[str, Any],
    verification_token: str = "",
) -> Dict[str, Any]:
    """Return dynamic, provider-ready DNS records tailored for subdomain vs apex domains."""
    clean = normalize_hostname(domain)
    record_host, root_domain, is_apex = split_domain_parts(clean)
    server_ip = hosting_info.get("server_public_ip") or ""
    cname_target = hosting_info.get("cname_target") or ""
    cname_ready = bool(hosting_info.get("cname_target_points_to_server"))
    gateway_host = hosting_info.get("gateway_host") or ""
    gateway_differs = bool(gateway_host and gateway_host != cname_target and hosting_info.get("platform_points_to_server") is False)

    records: List[Dict[str, Any]] = []
    if is_apex:
        records.append({
            "role": "primary",
            "type": "A",
            "name": "@",
            "fqdn": clean,
            "value": server_ip or "<server-ip>",
            "ttl": "300 / Auto",
            "note": f"Points your apex domain directly to the EduSHAMIIT ingress server ({server_ip}).",
        })
        records.append({
            "role": "recommended_www",
            "type": "CNAME",
            "name": "www",
            "fqdn": f"www.{clean}",
            "value": clean,
            "ttl": "300 / Auto",
            "note": "Optional alias so www traffic routes identically.",
        })
    else:
        primary_cname = gateway_host if (gateway_differs and server_ip in _resolve_a_records_sync(gateway_host)) else cname_target
        records.append({
            "role": "primary",
            "type": "CNAME",
            "name": record_host,
            "fqdn": clean,
            "value": primary_cname or server_ip,
            "ttl": "300 / Auto",
            "note": (
                f"Point subdomain '{record_host}' to {primary_cname}. Works across DNS moves without updating every institute."
                if cname_ready or primary_cname == gateway_host
                else f"Once {primary_cname} points to {server_ip}, CNAME resolves automatically; or use the A record below immediately."
            ),
        })
        if server_ip:
            records.append({
                "role": "fallback_a" if cname_ready else "recommended_immediate_a",
                "type": "A",
                "name": record_host,
                "fqdn": clean,
                "value": server_ip,
                "ttl": "300 / Auto",
                "note": f"Direct IPv4 mapping to current host ({server_ip}). Activates HTTPS immediately even with Cloudflare proxy off.",
            })

    if verification_token:
        clean_tok = verification_token.replace("shamiit-master-verify=", "").replace("shamiit-verify=", "")
        txt_name = "_shamiit-verify" if is_apex else f"_shamiit-verify.{record_host}"
        records.append({
            "role": "ownership_txt",
            "type": "TXT",
            "name": txt_name,
            "fqdn": f"_shamiit-verify.{clean}",
            "value": f"shamiit-verify={clean_tok}",
            "ttl": "300 / Auto",
            "note": "Verifies partner organization domain ownership even behind Cloudflare/CDN proxy.",
        })

    return {
        "domain": clean,
        "root_domain": root_domain,
        "record_host": record_host,
        "is_apex": is_apex,
        "server_public_ip": server_ip,
        "cname_target": cname_target,
        "cname_target_ready": cname_ready,
        "records": records,
    }


def _default_gateway_ip() -> Optional[str]:
    """Read the Linux container default gateway IP so host services are reachable without extra_hosts."""
    try:
        route_path = Path("/proc/net/route")
        if not route_path.exists():
            return None
        for line in route_path.read_text(encoding="utf-8").splitlines()[1:]:
            parts = line.strip().split()
            if len(parts) >= 3 and parts[1] == "00000000":
                gw_hex = parts[2]
                if len(gw_hex) == 8:
                    octets = [str(int(gw_hex[i : i + 2], 16)) for i in (6, 4, 2, 0)]
                    return ".".join(octets)
    except Exception:
        return None
    return None


def _discover_ssl_agent_urls() -> List[str]:
    urls: List[str] = []
    explicit = (os.environ.get("SSL_AGENT_URL") or "").strip().rstrip("/")
    if explicit:
        urls.append(explicit)
    urls.append("http://host.docker.internal:8899")
    gw = _default_gateway_ip()
    if gw:
        urls.append(f"http://{gw}:8899")
    urls.append("http://127.0.0.1:8899")
    seen: List[str] = []
    for u in urls:
        if u and u not in seen:
            seen.append(u)
    return seen


def _probe_trusted_https_cert_sync(domain: str, timeout_sec: float = 4.5) -> Dict[str, Any]:
    """Check if `https://<domain>:443` presents a valid CA-trusted cert AND actually routes to SHAMIIT/EduSHAMIIT."""
    try:
        ctx = ssl.create_default_context()
        with socket.create_connection((domain, 443), timeout=timeout_sec) as sock:
            with ctx.wrap_socket(sock, server_hostname=domain) as ssock:
                cert = ssock.getpeercert() or {}
                issuer_parts = []
                for rdn in cert.get("issuer") or ():
                    for k, v in rdn:
                        if k in ("organizationName", "commonName"):
                            issuer_parts.append(str(v))
                routing_ok = False
                route_err = ""
                try:
                    with httpx.Client(timeout=timeout_sec, verify=True, follow_redirects=False) as client:
                        hr = client.get(f"https://{domain}/api/health")
                    ct = (hr.headers.get("content-type") or "").lower()
                    if hr.status_code == 200 and "json" in ct:
                        routing_ok = True
                    else:
                        route_err = f"HTTPS port reachable, but https://{domain}/api/health returned {hr.status_code} ({ct or 'unknown'}) instead of SHAMIIT gateway"
                except Exception as exc:
                    route_err = f"HTTPS edge health check failed: {exc}"
                return {
                    "valid": True,
                    "routing_ok": routing_ok,
                    "route_error": route_err,
                    "issuer": ", ".join(issuer_parts) or "Let's Encrypt",
                    "not_after": str(cert.get("notAfter") or ""),
                }
    except Exception as exc:
        return {"valid": False, "routing_ok": False, "error": str(exc)}


def _request_ssl_issuance_sync(
    domain: str,
    email: Optional[str] = None,
    force: bool = False,
) -> Dict[str, Any]:
    """
    Ask the Edge Gateway / Host SSL Agent to issue a real Let's Encrypt certificate
    and wire it into Nginx `ssl_certs.map`, falling back to Caddy On-Demand TLS.
    """
    if os.environ.get("TESTING") == "1":
        return {"success": False, "tls_status": "pending", "error": "Skipped during TESTING=1"}

    secret = (os.environ.get("SSL_AGENT_SECRET") or os.environ.get("MASTER_SYNC_SECRET") or "").strip()
    acme_email = (email or os.environ.get("ACME_EMAIL") or "admin@shamiit.com").strip()
    payload = {"domain": domain, "email": acme_email, "force": bool(force)}

    # 1. Try federated Edge Gateway API if EDUSHAMIIT_EDGE_SYNC_URL points to a remote edge cluster
    edge_sync_url = (os.environ.get("EDUSHAMIIT_EDGE_SYNC_URL") or "").strip()
    if edge_sync_url:
        try:
            parsed = urllib.parse.urlparse(edge_sync_url)
            edge_base = f"{parsed.scheme}://{parsed.netloc}"
            with httpx.Client(timeout=95.0) as client:
                r = client.post(
                    f"{edge_base}/api/public/provision-domain-ssl",
                    json=payload,
                    headers={"X-Master-Sync-Secret": secret},
                )
            if r.status_code < 500:
                data = r.json() if r.headers.get("content-type", "").startswith("application/json") else {}
                if data.get("success"):
                    return {
                        "success": True,
                        "tls_status": "active",
                        "issuer": data.get("issuer") or "Let's Encrypt",
                        "not_after": data.get("not_after") or "",
                        "message": data.get("message") or f"Let's Encrypt SSL active for {domain}",
                    }
                if r.status_code in (400, 422) and data.get("error"):
                    last_agent_err = str(data.get("error"))
        except Exception as exc:
            last_agent_err = str(exc)
    else:
        last_agent_err = ""

    # 2. Try local/gateway host SSL Agent (certbot + host nginx ssl_certs.map)
    for base in _discover_ssl_agent_urls():
        try:
            with httpx.Client(timeout=95.0) as client:
                r = client.post(
                    f"{base}/ssl/issue",
                    json=payload,
                    headers={"X-SSL-Agent-Secret": secret},
                )
            data = r.json() if r.headers.get("content-type", "").startswith("application/json") else {}
            if r.status_code == 200 and data.get("success"):
                return {
                    "success": True,
                    "tls_status": "active",
                    "issuer": data.get("issuer") or "Let's Encrypt",
                    "not_after": data.get("not_after") or "",
                    "message": data.get("message") or f"Let's Encrypt SSL active for {domain}",
                }
            if data.get("error"):
                last_agent_err = str(data.get("error"))
                if r.status_code in (400, 422):
                    return {"success": False, "tls_status": "error", "error": last_agent_err}
        except Exception:
            continue

    # 3. Fallback: trigger internal Caddy On-Demand TLS if running in pure-Caddy topology
    caddy_https_port = int(os.environ.get("CADDY_HTTPS_INTERNAL_PORT", "8448"))
    for host_addr, port_num in (("caddy", 443), ("127.0.0.1", caddy_https_port)):
        try:
            ctx = ssl._create_unverified_context()
            with socket.create_connection((host_addr, port_num), timeout=15.0) as sock:
                with ctx.wrap_socket(sock, server_hostname=domain) as ssock:
                    if ssock.getpeercert(binary_form=True):
                        return {
                            "success": True,
                            "tls_status": "active",
                            "issuer": "ACME On-Demand TLS",
                            "not_after": "",
                            "message": f"On-Demand TLS activated for {domain}",
                        }
        except Exception:
            continue

    return {
        "success": False,
        "tls_status": "error" if last_agent_err else "pending",
        "error": last_agent_err or "Edge SSL Agent unreachable and external HTTPS verification pending.",
    }


async def verify_domain_dns_and_tls(
    domain_row: Dict[str, Any],
    hosting_info: Dict[str, Any],
    *,
    auto_ssl: bool = True,
    force_ssl: bool = False,
    acme_email: Optional[str] = None,
) -> Dict[str, Any]:
    """Run live DNS (A, AAAA, CNAME, TXT) + Let's Encrypt SSL provisioning & HTTPS probes."""
    domain = normalize_hostname(domain_row.get("domain"))
    domain_id = str(domain_row.get("id") or "")
    server_ip = str(hosting_info.get("server_public_ip") or "").strip()
    server_ipv6 = str(hosting_info.get("server_public_ipv6") or "").strip()
    cname_target = normalize_hostname(hosting_info.get("cname_target"))
    gateway_host = normalize_hostname(hosting_info.get("gateway_host"))
    token = str(domain_row.get("verification_token") or "").strip()
    enforce_https = bool(domain_row.get("enforce_https", True))

    def _probe_sync() -> Tuple[str, str, List[str], Optional[str], Optional[str], str, str, str]:
        ips = _resolve_a_records_sync(domain)
        doh_ips = _doh_lookup_sync(domain, "A")
        for ip in doh_ips:
            if ip not in ips:
                ips.append(ip)
        ipv6s = _resolve_aaaa_records_sync(domain)
        cnames = [normalize_hostname(c) for c in _doh_lookup_sync(domain, "CNAME") if normalize_hostname(c)]
        resolved_cname = cnames[0] if cnames else None
        clean_tok = token.replace("shamiit-master-verify=", "").replace("shamiit-verify=", "")
        txts_shamiit = _doh_lookup_sync(f"_shamiit-verify.{domain}", "TXT")
        txts_legacy = _doh_lookup_sync(f"_edushamiit-verify.{domain}", "TXT")
        txts = [*txts_shamiit, *txts_legacy]
        txt_matched = bool(
            clean_tok
            and any(
                (f"shamiit-verify={clean_tok}" in t)
                or (f"shamiit-master-verify={clean_tok}" in t)
                or (f"edushamiit-verify={clean_tok}" in t)
                for t in txts
            )
        )

        dns_points_here = bool(
            (server_ip and server_ip in ips)
            or (server_ipv6 and server_ipv6 in ipv6s)
            or (resolved_cname and resolved_cname in {c for c in (cname_target, gateway_host) if c})
        )

        last_error = None
        if dns_points_here or txt_matched:
            dns_status = "verified"
            if not dns_points_here and txt_matched:
                last_error = f"TXT verified (CDN/Proxy active), awaiting direct origin traffic to {server_ip}"
        elif ips or ipv6s or resolved_cname:
            dns_status = "error"
            got = ", ".join(ips or ipv6s) if (ips or ipv6s) else resolved_cname
            last_error = f"DNS resolves to {got}, expected {server_ip or cname_target}"
        else:
            dns_status = "pending"
            last_error = f"Waiting for DNS propagation (no A/CNAME record found yet for {domain})"

        tls_status = "pending"
        cert_issuer = ""
        cert_expires_at = ""
        ssl_message = ""

        # Auto-register & query Cloudflare for SaaS (Custom Hostnames) when configured in Vault
        cf_res: Dict[str, Any] = {}
        if enforce_https and os.environ.get("TESTING") != "1":
            try:
                from app.services.cloudflare_saas_service import (
                    ensure_custom_hostname_sync,
                    get_custom_hostname_status_sync,
                )
                cf_res = ensure_custom_hostname_sync(domain) if auto_ssl else get_custom_hostname_status_sync(domain)
                if cf_res.get("configured") and cf_res.get("active"):
                    dns_status = "verified"
                    tls_status = "active"
                    last_error = None
                    cert_issuer = cert_issuer or "Cloudflare Universal / SaaS Edge SSL"
                    ssl_message = f"Protected by Cloudflare for SaaS & SSL active ({domain})."
                elif cf_res.get("configured") and cf_res.get("success") and not ssl_message:
                    cf_st = cf_res.get("status") or "pending"
                    cf_ssl = cf_res.get("ssl_status") or "pending"
                    if cf_st == "active":
                        dns_status = "verified"
                    ssl_message = f"Cloudflare SaaS status: hostname={cf_st}, ssl={cf_ssl}."
                elif cf_res.get("configured") and cf_res.get("error") and not ssl_message:
                    ssl_message = f"Cloudflare SaaS notice: {cf_res['error']}"
            except Exception:
                pass

        # Support Cloudflare/CDN proxied domains where DNS A record points to proxy edge IPs
        # (not directly to server_ip) yet HTTPS already terminates with a valid cert and routes here.
        if tls_status != "active" and not dns_points_here and (ips or ipv6s or resolved_cname) and enforce_https and os.environ.get("TESTING") != "1":
            proxied_cert = None if force_ssl else _probe_trusted_https_cert_sync(domain)
            if proxied_cert and proxied_cert.get("valid") and proxied_cert.get("routing_ok"):
                dns_status = "verified"
                tls_status = "active"
                last_error = None
                cert_issuer = str(proxied_cert.get("issuer") or "Cloudflare / Let's Encrypt")
                cert_expires_at = str(proxied_cert.get("not_after") or "")
                ssl_message = f"Live via CDN/proxy with valid SSL ({cert_issuer})."

        if tls_status != "active" and dns_points_here and enforce_https and os.environ.get("TESTING") != "1":
            live_cert = None if force_ssl else _probe_trusted_https_cert_sync(domain)
            if live_cert and live_cert.get("valid") and live_cert.get("routing_ok"):
                tls_status = "active"
                cert_issuer = str(live_cert.get("issuer") or "Let's Encrypt")
                cert_expires_at = str(live_cert.get("not_after") or "")
                ssl_message = f"Valid SSL certificate active ({cert_issuer})."
            elif auto_ssl:
                issued = _request_ssl_issuance_sync(domain, email=acme_email, force=force_ssl)
                if issued.get("success"):
                    cert_issuer = str(issued.get("issuer") or "Let's Encrypt")
                    cert_expires_at = str(issued.get("not_after") or "")
                    verify_live = _probe_trusted_https_cert_sync(domain)
                    if verify_live.get("valid") and verify_live.get("routing_ok"):
                        tls_status = "active"
                        ssl_message = str(issued.get("message") or f"Let's Encrypt SSL active for {domain}")
                    elif issued.get("tls_status") == "active" and not verify_live.get("route_error"):
                        tls_status = "active"
                        ssl_message = str(issued.get("message") or f"Let's Encrypt SSL active for {domain}")
                    else:
                        tls_status = "error"
                        err_txt = str(verify_live.get("route_error") or verify_live.get("error") or "Edge proxy did not route to SHAMIIT")
                        ssl_message = err_txt
                        last_error = f"DNS verified, routing/SSL issue: {err_txt}"
                else:
                    tls_status = str(issued.get("tls_status") or "error")
                    err_txt = str(issued.get("error") or "SSL provisioning failed")
                    ssl_message = err_txt
                    last_error = f"DNS verified, SSL setup issue: {err_txt}"
            elif live_cert and live_cert.get("valid") and not live_cert.get("routing_ok"):
                tls_status = "error"
                err_txt = str(live_cert.get("route_error") or f"https://{domain} is intercepted by another web vhost")
                ssl_message = err_txt
                last_error = err_txt
        elif not dns_points_here and auto_ssl and force_ssl:
            ssl_message = last_error or f"Point A/CNAME DNS record for {domain} to {server_ip} before issuing SSL."

        return dns_status, tls_status, ips, resolved_cname, last_error, cert_issuer, cert_expires_at, ssl_message

    dns_status, tls_status, ips, resolved_cname, last_error, cert_issuer, cert_expires_at, ssl_message = await asyncio.to_thread(_probe_sync)

    if domain_id:
        import json as _json
        await asyncio.to_thread(
            exec_sql_sync,
            "SELECT public.fn_platform_domain_update_probe(%s::UUID, %s, %s, %s::JSONB, %s, %s)",
            (domain_id, dns_status, tls_status, _json.dumps(ips), resolved_cname, last_error),
            True,
        )
        invalidate_domain_cache()

    return {
        "dns_status": dns_status,
        "tls_status": tls_status,
        "resolved_ips": ips,
        "resolved_cname": resolved_cname,
        "last_error": last_error,
        "cert_issuer": cert_issuer,
        "cert_expires_at": cert_expires_at,
        "ssl_message": ssl_message,
        "ssl_provider": "lets_encrypt" if tls_status == "active" else None,
    }


def resolve_tenant_by_host_sync(raw_host: Optional[str]) -> Optional[Dict[str, Any]]:
    """Synchronously resolve an incoming host to a registered institute domain (with 15s TTL cache)."""
    _sync_worker_domain_cache()
    host = normalize_hostname(raw_host)
    if not host or is_local_or_ip_host(host):
        return None

    now = time.time()
    cached = _HOST_CACHE.get(host)
    if cached and (now - cached[1] < _TENANT_CACHE_TTL):
        return cached[0] if cached[0].get("matched") else None

    try:
        rows = exec_sql_sync(
            "SELECT public.fn_public_resolve_domain_tenant(%s) AS res;",
            (host,),
            fetch=True,
        )
        res = (rows[0].get("res") if rows else None) or {"matched": False}
    except Exception:
        return None

    _HOST_CACHE[host] = (res, now)
    return res if isinstance(res, dict) and res.get("matched") else None


async def resolve_tenant_by_host(raw_host: Optional[str]) -> Optional[Dict[str, Any]]:
    return await asyncio.to_thread(resolve_tenant_by_host_sync, raw_host)


def is_origin_allowed_by_domain_registry_sync(origin: Optional[str]) -> bool:
    """Allow CORS dynamically for partner portal hosts and any active registered custom institute domain."""
    _sync_worker_domain_cache()
    host = normalize_hostname(origin)
    if not host:
        return False
    if host in get_partner_portal_hosts() or host.startswith("partners.") or host.startswith("platform."):
        return True
    now = time.time()
    if now - float(_ALLOWED_ORIGINS_CACHE.get("ts") or 0.0) > 30.0:
        try:
            rows = exec_sql_sync(
                """
                SELECT LOWER(TRIM(domain)) AS d
                FROM public.institute_domains d
                JOIN public.institutes s ON s.id = d.institute_id
                WHERE d.is_active = TRUE
                  AND s.deleted_at IS NULL
                  AND LOWER(COALESCE(s.subscription_status, 'active')) NOT IN ('terminated', 'cancelled', 'archived', 'suspended')
                UNION
                SELECT LOWER(REGEXP_REPLACE(SPLIT_PART(REGEXP_REPLACE(TRIM(COALESCE(custom_domain, '')), '^https?://', '', 'i'), '/', 1), ':\\d+$', '')) AS d
                FROM public.institutes
                WHERE deleted_at IS NULL
                  AND LOWER(COALESCE(subscription_status, 'active')) NOT IN ('terminated', 'cancelled', 'archived', 'suspended')
                  AND NULLIF(TRIM(COALESCE(custom_domain, '')), '') IS NOT NULL
                """,
                (),
                fetch=True,
            )
            _ALLOWED_ORIGINS_CACHE["hosts"] = {str(r["d"]) for r in (rows or []) if r.get("d")}
            _ALLOWED_ORIGINS_CACHE["ts"] = now
        except Exception:
            pass
    return host in _ALLOWED_ORIGINS_CACHE.get("hosts", set())


def assert_domain_tenant_match(
    request: Optional[Request],
    user_institute_id: Optional[str],
    *,
    is_platform_login: bool = False,
    explicit_host: Optional[str] = None,
) -> Optional[Dict[str, Any]]:
    """
    Enforce strict tenant-domain isolation on login & authenticated requests:
    - If request arrives from an unregistered/global/platform host -> permitted.
    - If request arrives from a custom domain registered to Institute A:
      * Platform Admin login is blocked (`403`).
      * Disabled custom domains are blocked (`403`).
      * Any user whose home institute_id != Institute A is rejected (`403`).
    """
    if request is None:
        return None
    host, source = extract_request_hostname(request, explicit_host=explicit_host)
    if not host or is_local_or_ip_host(host) or is_reserved_platform_host(host):
        return None

    tenant = resolve_tenant_by_host_sync(host)
    if not tenant:
        raise HTTPException(
            status_code=403,
            detail=f"Domain '{host}' is not linked to any active organization.",
        )

    if not tenant.get("is_active", True) or str(tenant.get("subscription_status") or "").lower() in ("terminated", "cancelled", "archived", "suspended"):
        raise HTTPException(
            status_code=403,
            detail=f"Portal domain '{host}' is currently disabled or its organization is inactive.",
        )

    if is_platform_login:
        raise HTTPException(
            status_code=403,
            detail=f"Platform Administrator login is not permitted on institute portal domain '{host}'.",
        )

    expected_sid = str(tenant.get("institute_id") or "").strip().lower()
    actual_sid = str(user_institute_id or "").strip().lower()
    if not expected_sid or actual_sid != expected_sid:
        raise HTTPException(
            status_code=403,
            detail=(
                f"Access denied: Your account does not belong to {tenant.get('institute_name') or 'this institution'} "
                f"(registered for domain '{host}'). Please sign in from your own institute's portal URL."
            ),
        )
    return tenant


def _is_partner_scoped_marker(department: Any, designation: Any) -> bool:
    dept = str(department or "").strip().lower()
    desig = str(designation or "").strip().lower()
    return dept == "b2b partner" or desig in ("partner owner", "partner admin", "partner staff")


async def _find_user_org_portal_hint(email: str) -> str:
    clean = (email or "").strip().lower()
    if not clean:
        return ""
    try:
        from app.services.db_pool import exec_one
        mp = await exec_one(
            """
            SELECT primary_domain, company_name
            FROM public.master_partners
            WHERE LOWER(owner_email) = %s AND deleted_at IS NULL
              AND NULLIF(TRIM(COALESCE(primary_domain, '')), '') IS NOT NULL
            ORDER BY created_at DESC LIMIT 1;
            """,
            (clean,),
        )
        if mp and mp.get("primary_domain"):
            return str(mp["primary_domain"]).strip()
        co = await exec_one(
            """
            SELECT o.primary_domain
            FROM public.central_identity_memberships m
            JOIN public.central_identities i ON i.id = m.identity_id AND i.deleted_at IS NULL
            JOIN public.central_organizations o ON o.id = m.org_id AND o.deleted_at IS NULL
            WHERE LOWER(i.email) = %s AND LOWER(m.status) = 'active'
              AND o.org_type IN ('PARTNER', 'INSTITUTE')
              AND NULLIF(TRIM(COALESCE(o.primary_domain, '')), '') IS NOT NULL
            ORDER BY m.is_primary DESC LIMIT 1;
            """,
            (clean,),
        )
        if co and co.get("primary_domain"):
            return str(co["primary_domain"]).strip()
    except Exception:
        pass
    return ""


async def assert_master_hq_portal_access(
    request: Optional[Request],
    *,
    email: Optional[str] = None,
    master_row: Optional[Dict[str, Any]] = None,
    platform_identity: Optional[Dict[str, Any]] = None,
    explicit_host: Optional[str] = None,
) -> None:
    """
    Strictly isolate the SHAMIIT Company Portal (Master app on shamiit.com / master.shamiit.com):
    1. Rejects any login attempt hitting a Partner or Institute custom domain via Master login.
    2. Rejects any Partner-scoped or Institute-scoped user from signing into the Master Company Portal,
       even though Central Identity is shared across the ecosystem.
    """
    if request is not None:
        assert_domain_tenant_match(
            request,
            None,
            is_platform_login=True,
            explicit_host=explicit_host,
        )

    clean_email = str(
        email
        or (master_row or {}).get("email")
        or (platform_identity or {}).get("email")
        or ""
    ).strip().lower()

    def _deny_msg(hint_domain: str) -> str:
        if hint_domain:
            return (
                "Access denied: Partner and institute accounts cannot sign in to the SHAMIIT Company Portal. "
                f"Please sign in at your organization's custom domain (https://{hint_domain})."
            )
        return (
            "Access denied: Partner and institute accounts cannot sign in to the SHAMIIT Company Portal. "
            "Please sign in from your organization's custom domain."
        )

    # 1. If explicit platform identity is supplied, require Owner or global all_institutes_scope
    if platform_identity is not None:
        is_owner = bool(platform_identity.get("is_platform_owner"))
        all_scope = bool(platform_identity.get("all_institutes_scope"))
        if not is_owner and not all_scope:
            hint = await _find_user_org_portal_hint(clean_email)
            raise HTTPException(status_code=403, detail=_deny_msg(hint))
        if not is_owner and _is_partner_scoped_marker(
            platform_identity.get("department"),
            platform_identity.get("designation"),
        ):
            hint = await _find_user_org_portal_hint(clean_email)
            raise HTTPException(status_code=403, detail=_deny_msg(hint))

    # 2. If explicit master_users row is supplied, reject Partner-tagged non-owner rows immediately
    if master_row is not None and not bool(master_row.get("is_company_owner")):
        if _is_partner_scoped_marker(
            master_row.get("department"),
            master_row.get("designation"),
        ):
            hint = await _find_user_org_portal_hint(clean_email)
            raise HTTPException(status_code=403, detail=_deny_msg(hint))

    # 3. Cross-check DB records when email is known and user is not explicitly an HQ owner
    already_hq_owner = bool((master_row or {}).get("is_company_owner")) or bool(
        (platform_identity or {}).get("is_platform_owner")
    )
    if clean_email and not already_hq_owner:
        from app.services.db_pool import exec_one

        # Check if user has an active non-owner Partner-scoped platform_users record
        pu = await exec_one(
            """
            SELECT is_platform_owner, all_institutes_scope, department, designation
            FROM public.platform_users
            WHERE LOWER(email) = %s AND deleted_at IS NULL
            LIMIT 1;
            """,
            (clean_email,),
        )
        if pu:
            pu_owner = bool(pu.get("is_platform_owner"))
            pu_all = bool(pu.get("all_institutes_scope"))
            if (not pu_owner and not pu_all) or (
                not pu_owner and _is_partner_scoped_marker(pu.get("department"), pu.get("designation"))
            ):
                hint = await _find_user_org_portal_hint(clean_email)
                raise HTTPException(status_code=403, detail=_deny_msg(hint))

        # Check central_identity_memberships: if user belongs to PARTNER/INSTITUTE with zero COMPANY_HQ membership
        if platform_identity is None:
            cm = await exec_one(
                """
                SELECT
                    BOOL_OR(o.org_type = 'COMPANY_HQ') AS has_hq,
                    BOOL_OR(o.org_type IN ('PARTNER', 'INSTITUTE')) AS has_tenant
                FROM public.central_identity_memberships m
                JOIN public.central_identities i ON i.id = m.identity_id AND i.deleted_at IS NULL
                JOIN public.central_organizations o ON o.id = m.org_id AND o.deleted_at IS NULL
                WHERE LOWER(i.email) = %s AND LOWER(m.status) = 'active';
                """,
                (clean_email,),
            )
            if cm and cm.get("has_tenant") and not cm.get("has_hq"):
                hint = await _find_user_org_portal_hint(clean_email)
                raise HTTPException(status_code=403, detail=_deny_msg(hint))


def sync_nginx_portal_map_sync() -> bool:
    """
    Generate dynamic Nginx map file (`/app/assets/nginx_domains/portal_map.conf`)
    mapping Partner custom domains to `/usr/share/nginx/html/partners` &
    institute domains to `/admin`, reload nginx, and push manifest to any federated
    EduSHAMIIT Partner Edge node if configured.
    """
    try:
        rows = exec_sql_sync(
            """
            SELECT domain, portal_type, partner_name, partner_id, is_active, enforce_https, dns_status, tls_status
            FROM (
                SELECT LOWER(TRIM(d.domain)) AS domain, COALESCE(d.portal_type, 'partner') AS portal_type,
                       COALESCE(mp.company_name, s.name) AS partner_name,
                       d.institute_id::text AS partner_id,
                       d.is_active, d.enforce_https, d.dns_status, d.tls_status
                FROM public.institute_domains d
                JOIN public.institutes s ON s.id = d.institute_id
                LEFT JOIN public.master_partners mp ON mp.id = d.institute_id
                WHERE d.is_active = TRUE
                  AND s.deleted_at IS NULL
                  AND (mp.id IS NULL OR (mp.deleted_at IS NULL AND LOWER(COALESCE(mp.status, 'active')) NOT IN ('terminated', 'cancelled', 'archived', 'suspended')))
                  AND LOWER(COALESCE(s.subscription_status, 'active')) NOT IN ('terminated', 'cancelled', 'archived', 'suspended')
                  AND s.id IS DISTINCT FROM public.fn_get_company_hq_org_id()
                UNION
                SELECT LOWER(TRIM(pd.domain)) AS domain, 'partner' AS portal_type,
                       mp.company_name AS partner_name,
                       pd.partner_id::text AS partner_id,
                       pd.is_active, pd.enforce_https, pd.dns_status, pd.tls_status
                FROM public.partner_domains pd
                JOIN public.master_partners mp ON mp.id = pd.partner_id
                LEFT JOIN public.institutes s ON s.id = pd.partner_id
                WHERE pd.is_active = TRUE
                  AND mp.deleted_at IS NULL
                  AND LOWER(COALESCE(mp.status, 'active')) NOT IN ('terminated', 'cancelled', 'archived', 'suspended')
                  AND (s.id IS NULL OR (s.deleted_at IS NULL AND LOWER(COALESCE(s.subscription_status, 'active')) NOT IN ('terminated', 'cancelled', 'archived', 'suspended')))
            ) combined
            ORDER BY domain ASC;
            """,
            (),
            fetch=True,
        )
    except Exception:
        return False

    try:
        _PORTAL_MAP_PATH.parent.mkdir(parents=True, exist_ok=True)
        partner_hosts = get_partner_portal_hosts()
        partner_entries = [
            f"    {p_dom} /usr/share/nginx/html/partners;"
            for p_dom in partner_hosts
            if _DOMAIN_RE.match(p_dom)
        ]
        domain_entries: List[str] = []
        partner_manifest: List[Dict[str, Any]] = []
        for r in (rows or []):
            dom = normalize_hostname(r.get("domain"))
            if not dom or not _DOMAIN_RE.match(dom):
                continue
            ptype = str(r.get("portal_type") or "partner").lower()
            root_path = "/usr/share/nginx/html/partners" if ptype in ("partner", "partners_console") else "/usr/share/nginx/html/admin"
            domain_entries.append(f"    {dom} {root_path};")
            partner_manifest.append({
                "domain": dom,
                "portal_type": "partner" if ptype in ("partner", "partners_console") else ptype,
                "partner_id": r.get("partner_id"),
                "partner_name": r.get("partner_name"),
                "enforce_https": bool(r.get("enforce_https", True)),
            })

        content_lines = [
            "# Auto-generated by domain_service — only explicitly registered active Partner/Institute domains route",
            *partner_entries,
            *domain_entries,
            "",
        ]
        _PORTAL_MAP_PATH.write_text("\n".join(content_lines), encoding="utf-8")

        # Federated microservice push to EduSHAMIIT Edge API (non-blocking)
        edge_sync_url = (os.environ.get("EDUSHAMIIT_EDGE_SYNC_URL") or "").strip()
        if edge_sync_url and os.environ.get("TESTING") != "1":
            sync_secret = os.environ.get("MASTER_SYNC_SECRET") or os.environ.get("JWT_SECRET") or ""
            try:
                with httpx.Client(timeout=2.5) as client:
                    client.post(
                        edge_sync_url,
                        json={"domains": partner_manifest},
                        headers={"X-Master-Sync-Secret": sync_secret},
                    )
            except Exception:
                pass
    except Exception:
        return False

    # Send HUP reload to nginx container via docker-socket-proxy (preferred) or docker.sock (zero downtime)
    proxy_url = (os.environ.get("DOCKER_PROXY_URL") or "").strip().rstrip("/")
    sock_path = "/var/run/docker.sock"
    if proxy_url or os.path.exists(sock_path):
        try:
            client_ctx = (
                httpx.Client(base_url=proxy_url, timeout=2.5)
                if proxy_url
                else httpx.Client(base_url="http://localhost", transport=httpx.HTTPTransport(uds=sock_path), timeout=2.5)
            )
            with client_ctx as client:
                containers = client.get("/containers/json").json()
                for c in containers:
                    names = [n.lstrip("/") for n in (c.get("Names") or [])]
                    if "edushamiit-nginx" in names or "shamiit-master-nginx" in names:
                        cid = c["Id"]
                        client.post(f"/containers/{cid}/kill?signal=HUP")
                        break
        except Exception:
            pass
    return True


async def sync_nginx_portal_map() -> bool:
    return await asyncio.to_thread(sync_nginx_portal_map_sync)


async def auto_sync_and_verify_saved_domain(
    institute_id: str,
    raw_domain: Optional[str],
    request: Optional[Request] = None,
    portal_type: str = "partner",
    actor_id: Optional[str] = None,
) -> Optional[Dict[str, Any]]:
    """Sync Nginx/Edge routing and auto-provision Let's Encrypt SSL after a profile/config save."""
    invalidate_domain_cache()
    clean_dom = normalize_hostname(raw_domain)
    if not clean_dom or is_local_or_ip_host(clean_dom) or is_reserved_platform_host(clean_dom):
        await sync_nginx_portal_map()
        return None
    await call_sp(
        "fn_platform_domain_upsert",
        "%s::UUID, %s, %s, %s::BOOLEAN, %s::BOOLEAN, %s::BOOLEAN, %s::UUID, NULL",
        (institute_id, clean_dom, portal_type, True, True, True, actor_id),
    )
    await sync_nginx_portal_map()
    dom_list = await call_sp("fn_platform_domains_list", "%s::UUID, NULL, NULL", (institute_id,))
    match = next(
        (d for d in (dom_list or {}).get("domains", []) if normalize_hostname(d.get("domain")) == clean_dom),
        None,
    )
    if not match:
        return None
    hosting_info = get_dynamic_hosting_info(request)
    probe = await verify_domain_dns_and_tls(match, hosting_info, auto_ssl=True)
    return {**match, **probe, "dns_instructions": build_dns_instructions(clean_dom, hosting_info, match.get("verification_token") or "")}


def _check_domain_in_edushamiit_sync(clean_dom: str, exclude_org_id: Optional[str] = None) -> Optional[Dict[str, Any]]:
    """Query EduSHAMIIT Edge API to verify a domain is not already claimed by any non-deleted Institute."""
    if not clean_dom or os.environ.get("TESTING") == "1":
        return None
    edge_sync_url = (os.environ.get("EDUSHAMIIT_EDGE_SYNC_URL") or "").strip()
    if not edge_sync_url:
        return None
    parsed = urllib.parse.urlparse(edge_sync_url)
    edge_base = f"{parsed.scheme}://{parsed.netloc}"
    sync_secret = (os.environ.get("MASTER_SYNC_SECRET") or os.environ.get("JWT_SECRET") or "").strip()
    if not edge_base or not sync_secret:
        return None
    params = {"domain": clean_dom}
    if exclude_org_id:
        params["exclude_org_id"] = str(exclude_org_id)
    try:
        with httpx.Client(timeout=2.5) as client:
            r = client.get(
                f"{edge_base}/api/public/check-domain-in-use",
                params=params,
                headers={"X-Master-Sync-Secret": sync_secret},
            )
            if r.status_code == 200:
                return r.json()
    except Exception:
        return None
    return None


async def validate_domain_available_globally(
    raw_domain: Optional[str],
    exclude_org_id: Optional[str] = None,
    *,
    raise_http: bool = True,
) -> Dict[str, Any]:
    """
    Enforce strict 1:1 domain ownership across BOTH Master Partners & EduSHAMIIT Institutes.
    A domain is reusable ONLY if unclaimed or if the previous owning tenant was soft-deleted/archived
    or the domain record was explicitly removed.
    """
    clean_dom = normalize_hostname(raw_domain)
    if not clean_dom:
        return {"available": True, "domain": ""}
    if not _DOMAIN_RE.match(clean_dom):
        if raise_http:
            raise HTTPException(status_code=400, detail="Enter a valid custom domain (e.g. partners.acme.com)")
        return {"available": False, "domain": clean_dom, "error": "Invalid domain format"}
    if is_reserved_platform_host(clean_dom):
        if raise_http:
            raise HTTPException(
                status_code=400,
                detail=f"Host '{clean_dom}' is reserved for the platform gateway and cannot be assigned.",
            )
        # Check if an org explicitly holds it in EduSHAMIIT or local DB so UI names the exact owner
        local_chk = await call_sp(
            "fn_assert_master_domain_available",
            "%s, %s::UUID",
            (clean_dom, exclude_org_id or None),
        ) or {}
        if local_chk.get("conflict_name"):
            return {
                "available": False,
                "domain": clean_dom,
                "conflict_name": local_chk.get("conflict_name"),
                "conflict_kind": local_chk.get("conflict_kind") or "partner",
                "error": local_chk.get("error") or f'Domain "{clean_dom}" is already assigned to "{local_chk.get("conflict_name")}".',
            }
        edu_chk = await asyncio.to_thread(_check_domain_in_edushamiit_sync, clean_dom, exclude_org_id)
        if isinstance(edu_chk, dict) and edu_chk.get("in_use"):
            owner = edu_chk.get("owner_name") or "another active organization"
            return {
                "available": False,
                "domain": clean_dom,
                "conflict_name": owner,
                "conflict_kind": edu_chk.get("owner_kind") or "institute",
                "error": edu_chk.get("error") or f'Domain "{clean_dom}" is already assigned to "{owner}".',
            }
        return {
            "available": False,
            "domain": clean_dom,
            "conflict_name": "SHAMIIT Cloud Platform Gateway",
            "conflict_kind": "platform_gateway",
            "error": f'Domain "{clean_dom}" is already assigned to SHAMIIT Cloud Platform Gateway (reserved system host).',
        }

    local_chk = await call_sp(
        "fn_assert_master_domain_available",
        "%s, %s::UUID",
        (clean_dom, exclude_org_id or None),
    ) or {"available": True, "domain": clean_dom}
    if not local_chk.get("available", True):
        if raise_http:
            raise HTTPException(status_code=409, detail=local_chk.get("error") or f"Domain '{clean_dom}' is already assigned")
        return local_chk

    edu_chk = await asyncio.to_thread(_check_domain_in_edushamiit_sync, clean_dom, exclude_org_id)
    if isinstance(edu_chk, dict) and edu_chk.get("in_use"):
        owner = edu_chk.get("owner_name") or "another active institute"
        msg = edu_chk.get("error") or f'Domain "{clean_dom}" is already assigned to "{owner}".'
        if raise_http:
            raise HTTPException(status_code=409, detail=msg)
        return {
            "available": False,
            "domain": clean_dom,
            "conflict_name": owner,
            "error": msg,
            "conflict_kind": edu_chk.get("owner_kind") or "institute",
        }

    return {"available": True, "domain": clean_dom}


def get_partner_default_base_domain() -> str:
    """Return configurable parent domain for auto-provisioned partner subdomains (e.g. shamiit.com, never *.saas.*)."""
    for env_key in ("PARTNER_DEFAULT_BASE_DOMAIN", "PARTNER_SUBDOMAIN_BASE", "EDUSHAMIIT_PARTNER_BASE_DOMAIN", "PLATFORM_PUBLIC_DOMAIN"):
        val = normalize_hostname(os.environ.get(env_key))
        if val and "." in val and not is_local_or_ip_host(val):
            for prefix in ("saas.", "partners.", "partner.", "www.", "master.", "panel."):
                if val.startswith(prefix) and val.count(".") >= 2:
                    val = val[len(prefix):]
            return val
    return "shamiit.com"


def slugify_partner_subdomain(company_name: Optional[str], partner_code: Optional[str] = None) -> str:
    """Produce a DNS-safe lowercase label for a partner's dedicated subdomain."""
    raw = (company_name or "").strip().lower()
    slug = re.sub(r"[^a-z0-9]+", "-", raw).strip("-")
    slug = re.sub(r"-{2,}", "-", slug)
    if len(slug) < 3:
        code_slug = re.sub(r"[^a-z0-9]+", "-", (partner_code or "").strip().lower()).strip("-")
        slug = code_slug or f"partner-{int(time.time()) % 100000}"
    if slug in ("www", "api", "admin", "master", "platform", "eduapi", "panel", "mail", "cdn", "static"):
        code_sfx = re.sub(r"[^a-z0-9]+", "", (partner_code or "").lower())[-4:] or "hq"
        slug = f"{slug}-{code_sfx}"
    return slug[:48].strip("-") or "partner"


async def ensure_partner_portal_domain(
    *,
    partner_id: str,
    company_name: Optional[str] = None,
    partner_code: Optional[str] = None,
    explicit_domain: Optional[str] = None,
) -> str:
    """
    Guarantee an active Partner has a dedicated portal domain/subdomain so Partner users
    never log in through shamiit.com/login. Reuses any existing active domain or creates a
    unique `<slug>.shamiit.com` subdomain and persists it across partner/domain tables.
    """
    import secrets as _secrets
    from app.services.db_pool import exec_one, exec_sql

    clean_explicit = normalize_hostname(explicit_domain)
    if clean_explicit and not _DOMAIN_RE.match(clean_explicit):
        clean_explicit = ""
    if clean_explicit and (is_local_or_ip_host(clean_explicit) or is_reserved_platform_host(clean_explicit)):
        clean_explicit = ""

    existing_pd = await exec_one(
        """
        SELECT domain
        FROM public.partner_domains
        WHERE partner_id = %s::uuid AND is_active = TRUE
        ORDER BY is_primary DESC, verified_at DESC NULLS LAST, created_at ASC
        LIMIT 1;
        """,
        (partner_id,),
    )
    existing_mp = await exec_one(
        """
        SELECT company_name, partner_code, COALESCE(NULLIF(primary_domain, ''), '') AS primary_domain
        FROM public.master_partners
        WHERE id = %s::uuid AND deleted_at IS NULL
        LIMIT 1;
        """,
        (partner_id,),
    )

    resolved = clean_explicit or normalize_hostname((existing_pd or {}).get("domain")) or normalize_hostname((existing_mp or {}).get("primary_domain"))
    if resolved and resolved.endswith(".saas.shamiit.com"):
        resolved = re.sub(r"\.saas\.shamiit\.com$", ".shamiit.com", resolved)
    if resolved and (is_local_or_ip_host(resolved) or is_reserved_platform_host(resolved)):
        resolved = ""

    if not resolved:
        base_dom = get_partner_default_base_domain()
        label = slugify_partner_subdomain(
            company_name or (existing_mp or {}).get("company_name"),
            partner_code or (existing_mp or {}).get("partner_code"),
        )
        code_sfx = re.sub(r"[^a-z0-9]+", "", str(partner_code or (existing_mp or {}).get("partner_code") or partner_id).lower())[-5:] or _secrets.token_hex(2)
        candidates = [f"{label}.{base_dom}", f"{label}-{code_sfx}.{base_dom}", f"p-{partner_id.replace('-', '')[:8]}.{base_dom}"]
        for cand in candidates:
            chk = await validate_domain_available_globally(cand, exclude_org_id=partner_id, raise_http=False)
            if chk.get("available"):
                resolved = cand
                break
        if not resolved:
            resolved = f"p-{partner_id.replace('-', '')[:10]}.{base_dom}"

    vtok = f"shamiit-master-verify={_secrets.token_hex(8)}"
    try:
        await exec_sql(
            """
            UPDATE public.master_partners
            SET primary_domain = %s, updated_at = NOW()
            WHERE id = %s::uuid AND COALESCE(NULLIF(LOWER(TRIM(primary_domain)), ''), '') <> LOWER(%s);
            UPDATE public.institutes
            SET custom_domain = %s, updated_at = NOW()
            WHERE id = %s::uuid AND COALESCE(NULLIF(LOWER(TRIM(custom_domain)), ''), '') <> LOWER(%s);
            UPDATE public.partner_domains
            SET is_primary = FALSE
            WHERE partner_id = %s::uuid AND LOWER(domain) <> LOWER(%s) AND is_primary = TRUE;
            INSERT INTO public.partner_domains (partner_id, domain, is_primary, is_active, enforce_https, dns_status, tls_status, verified_at, verification_token)
            VALUES (%s::uuid, %s, TRUE, TRUE, TRUE, 'verified', 'active', NOW(), %s)
            ON CONFLICT (domain) DO UPDATE SET
                partner_id = EXCLUDED.partner_id,
                is_primary = TRUE,
                is_active = TRUE;
            """,
            (resolved, partner_id, resolved, resolved, partner_id, resolved, partner_id, resolved, partner_id, resolved, vtok),
            fetch=False,
        )
    except Exception:
        pass

    try:
        await exec_sql(
            """
            UPDATE public.institute_domains
            SET is_primary = FALSE
            WHERE institute_id = %s::uuid AND LOWER(domain) <> LOWER(%s) AND is_primary = TRUE;
            INSERT INTO public.institute_domains (institute_id, domain, portal_type, is_primary, is_active, enforce_https, dns_status, tls_status, verified_at, verification_token)
            SELECT id, %s, 'partner', TRUE, TRUE, TRUE, 'verified', 'active', NOW(), %s
            FROM public.institutes
            WHERE id = %s::uuid
            ON CONFLICT DO NOTHING;
            """,
            (partner_id, resolved, resolved, vtok, partner_id),
            fetch=False,
        )
    except Exception:
        pass

    try:
        from app.services.central_identity_service import ensure_central_domain, ensure_central_org
        await ensure_central_org(
            org_id=partner_id,
            name=(company_name or (existing_mp or {}).get("company_name") or "EduSHAMIIT Partner"),
            code=(partner_code or (existing_mp or {}).get("partner_code") or partner_id[:8]),
            org_type="PARTNER",
            app_code="edushamiit_partners",
            primary_domain=resolved,
        )
        await ensure_central_domain(
            org_id=partner_id,
            domain=resolved,
            portal_type="partner",
            app_code="edushamiit_partners",
            is_primary=True,
            is_active=True,
        )
    except Exception:
        pass

    try:
        invalidate_domain_cache()
        await sync_nginx_portal_map()
    except Exception:
        pass

    return resolved

