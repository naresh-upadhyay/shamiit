"""
Antigravity CLI (`agy`) Service & LangChain Wrapper
===================================================
Manages headless/VPS OAuth login (`agy login --no-browser`), status checks,
logout, quota inspection, prompt execution (`agy -p ... --output-format json`),
and a LangChain `BaseChatModel` adapter with `<tool_call>` support.
"""

from __future__ import annotations

import asyncio
import json
import os
import re
import shutil
import subprocess
import time
import uuid
from pathlib import Path
from typing import Any, Dict, List, Optional, Sequence

from langchain_core.callbacks import (
    AsyncCallbackManagerForLLMRun,
    CallbackManagerForLLMRun,
)
from langchain_core.language_models.chat_models import BaseChatModel
from langchain_core.messages import AIMessage, BaseMessage, HumanMessage, SystemMessage, ToolMessage
from langchain_core.outputs import ChatGeneration, ChatResult

_STATUS_CACHE: Dict[str, Any] = {"ts": 0.0, "data": None}
_STATUS_TTL_SECONDS = 25.0

_MODELS_CACHE: Dict[str, Any] = {"ts": 0.0, "data": None}
_MODELS_TTL_SECONDS = 300.0

_LOGIN_SESSIONS: Dict[str, Dict[str, Any]] = {}
_LOGIN_SESSION_TTL = 600.0

_INSTALL_STATE: Dict[str, Any] = {
    "state": "idle",  # idle | installing | completed | failed
    "progress_label": "Not started",
    "started_at": None,
    "finished_at": None,
    "returncode": None,
    "logs": [],
    "error": None,
}
_INSTALL_LOCK = None


VALID_EFFORTS = ("low", "medium", "high", "xhigh")
DEFAULT_MODEL = "gemini-4-hydrogen"
DEFAULT_EFFORT = "low"


def _get_writable_home() -> Optional[Path]:
    """Return a writable HOME directory for `agy` (handles Docker --no-create-home)."""
    if os.name == "nt":
        return Path.home()
    home = Path.home()
    if os.access(home, os.W_OK):
        return home
    fallback = Path("/app/volumes/antigravity_home")
    fallback.mkdir(parents=True, exist_ok=True)
    return fallback


def _cli_env() -> Dict[str, str]:
    env = os.environ.copy()
    writable_home = _get_writable_home()
    if writable_home is not None:
        env["HOME"] = str(writable_home)
        extra_bins = os.pathsep.join([
            str(writable_home / ".local" / "bin"),
            str(writable_home / ".gemini" / "bin"),
        ])
        env["PATH"] = f"{extra_bins}{os.pathsep}{env.get('PATH', '')}"
    return env


class AntigravityAuthError(RuntimeError):
    """Raised when Antigravity CLI is not installed or not authenticated."""


def invalidate_status_cache() -> None:
    _STATUS_CACHE["ts"] = 0.0
    _STATUS_CACHE["data"] = None


def find_agy_binary() -> Optional[str]:
    """Locate the `agy` CLI executable on Windows or Linux/Docker."""
    env_bin = os.getenv("AGY_BIN", "").strip()
    if env_bin:
        try:
            if Path(env_bin).is_file():
                return env_bin
        except OSError:
            pass

    search_path = _cli_env().get("PATH")
    for candidate_name in ("agy", "agy.exe"):
        found = shutil.which(candidate_name, path=search_path)
        if found:
            return found

    home = Path.home()
    writable_home = _get_writable_home()
    extra_paths = [
        home / ".local" / "bin" / "agy",
        home / ".gemini" / "bin" / "agy.exe",
        home / ".gemini" / "bin" / "agy",
        home / "AppData" / "Local" / "agy" / "bin" / "agy.exe",
        Path("/app/volumes/antigravity_home/.local/bin/agy"),
        Path("/app/volumes/antigravity_home/.gemini/bin/agy"),
        Path("/usr/local/bin/agy"),
        Path("/usr/bin/agy"),
    ]
    if writable_home is not None:
        bin_name = "agy.exe" if os.name == "nt" else "agy"
        extra_paths.insert(0, writable_home / ".gemini" / "bin" / bin_name)
        extra_paths.insert(0, writable_home / ".local" / "bin" / bin_name)
    for p in extra_paths:
        try:
            if p.is_file():
                return str(p)
        except OSError:
            continue
    return None


def _parse_status_output(raw: str, returncode: int) -> Dict[str, Any]:
    text = (raw or "").strip()
    logged_in = returncode == 0 and "signed in" in text.lower()
    email: Optional[str] = None
    auth_method: Optional[str] = None

    m = re.search(r"Signed in as\s+([^\s(]+)(?:\s*\(([^)]+)\))?", text, re.IGNORECASE)
    if m:
        logged_in = True
        email = m.group(1).strip()
        auth_method = (m.group(2) or "").strip() or None

    return {
        "logged_in": logged_in,
        "email": email,
        "auth_method": auth_method,
        "status_message": text or ("Not signed in" if not logged_in else "Signed in"),
    }


def _run_sync_cli(
    args: List[str],
    timeout: int = 15,
    stdin_text: Optional[str] = None,
    cwd: Optional[str] = None,
) -> subprocess.CompletedProcess:
    agy_bin = find_agy_binary()
    if not agy_bin:
        raise AntigravityAuthError("Antigravity CLI (`agy`) is not installed on this server.")
    return subprocess.run(
        [agy_bin, *args],
        input=stdin_text,
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        timeout=timeout,
        cwd=cwd,
        env=_cli_env(),
    )


def _get_config_path() -> Path:
    writable_home = _get_writable_home() or Path.home()
    cfg_dir = writable_home / ".gemini"
    cfg_dir.mkdir(parents=True, exist_ok=True)
    return cfg_dir / "antigravity_ai_config.json"


def get_model_config() -> Dict[str, str]:
    """Load persisted default model & thinking effort for Antigravity CLI."""
    cfg_path = _get_config_path()
    model = DEFAULT_MODEL
    effort = DEFAULT_EFFORT
    try:
        if cfg_path.is_file():
            raw = json.loads(cfg_path.read_text(encoding="utf-8"))
            if isinstance(raw, dict):
                if str(raw.get("model") or "").strip():
                    model = str(raw["model"]).strip()
                eff = str(raw.get("effort") or "").strip().lower()
                if eff in VALID_EFFORTS:
                    effort = eff
    except Exception:
        pass
    return {"model": model, "effort": effort}


def set_model_config(model: Optional[str], effort: Optional[str]) -> Dict[str, str]:
    """Persist default model & thinking effort for Antigravity CLI."""
    current = get_model_config()
    new_model = (model if model is not None else current["model"]).strip() or DEFAULT_MODEL
    new_effort = (effort if effort is not None else current["effort"]).strip().lower() or DEFAULT_EFFORT
    if new_effort not in VALID_EFFORTS:
        raise ValueError(f"Invalid thinking effort '{new_effort}'. Allowed: {', '.join(VALID_EFFORTS)}")

    cfg = {"model": new_model, "effort": new_effort}
    cfg_path = _get_config_path()
    cfg_path.write_text(json.dumps(cfg, indent=2), encoding="utf-8")
    invalidate_status_cache()
    return cfg


async def get_available_models(force_refresh: bool = False) -> Dict[str, Any]:
    """Fetch available models via `agy models` (cached 5m) and return structured choices."""
    now = time.monotonic()
    if not force_refresh and _MODELS_CACHE["data"] is not None:
        if now - _MODELS_CACHE["ts"] < _MODELS_TTL_SECONDS:
            cached = dict(_MODELS_CACHE["data"])
            cached["config"] = get_model_config()
            return cached

    raw_models: List[Dict[str, str]] = []
    base_models_map: Dict[str, str] = {}
    try:
        proc = await asyncio.to_thread(_run_sync_cli, ["models"], 20)
        if proc.returncode == 0:
            for line in proc.stdout.splitlines():
                line = line.strip()
                if not line or line.lower().startswith("fetching"):
                    continue
                parts = line.split("\t", 1)
                mid = parts[0].strip()
                label = parts[1].strip() if len(parts) > 1 else mid
                raw_models.append({"id": mid, "label": label})
                base = re.sub(r"-(low|medium|high|xhigh)$", "", mid)
                base_label = re.sub(r"\s*\((Low|Medium|High|XHigh)\)\s*$", "", label, flags=re.IGNORECASE).strip()
                if base and base not in base_models_map:
                    base_models_map[base] = base_label or base
    except Exception:
        pass

    if not base_models_map:
        base_models_map = {
            "gemini-4-hydrogen": "Gemini Hydrogen",
            "gemini-helium": "Gemini Helium",
        }

    result = {
        "models": raw_models,
        "base_models": [{"id": k, "label": v} for k, v in base_models_map.items()],
        "efforts": list(VALID_EFFORTS),
        "config": get_model_config(),
    }
    if raw_models:
        _MODELS_CACHE["ts"] = now
        _MODELS_CACHE["data"] = dict(result)
    return result


async def get_usage_summary() -> Optional[Dict[str, Any]]:
    """Fetch quota/usage summary via `agy usage --json`."""
    try:
        proc = await asyncio.to_thread(_run_sync_cli, ["usage", "--json"], 20)
        if proc.returncode != 0:
            return None
        for line in proc.stdout.splitlines():
            line = line.strip()
            if line.startswith("{"):
                data = json.loads(line)
                cmd_data = (data.get("command") or {}).get("data") or {}
                return {
                    "groups": cmd_data.get("groups") or [],
                    "summary_text": (data.get("response") or "").strip(),
                }
    except Exception:
        pass
    return None


async def get_status(force_refresh: bool = False, include_usage: bool = False) -> Dict[str, Any]:
    """Check whether Antigravity CLI is installed and signed in."""
    now = time.monotonic()
    if not force_refresh and not include_usage and _STATUS_CACHE["data"] is not None:
        if now - _STATUS_CACHE["ts"] < _STATUS_TTL_SECONDS:
            return dict(_STATUS_CACHE["data"])

    agy_bin = find_agy_binary()
    if not agy_bin:
        res = {
            "installed": False,
            "binary_path": None,
            "logged_in": False,
            "email": None,
            "auth_method": None,
            "status_message": "Antigravity CLI (`agy`) is not installed on this server.",
            "usage": None,
        }
        _STATUS_CACHE["ts"] = now
        _STATUS_CACHE["data"] = dict(res)
        return res

    try:
        proc = await asyncio.to_thread(_run_sync_cli, ["login", "--status"], 12)
        combined = f"{proc.stdout}\n{proc.stderr}".strip()
        parsed = _parse_status_output(combined, proc.returncode)
    except subprocess.TimeoutExpired:
        parsed = {
            "logged_in": False,
            "email": None,
            "auth_method": None,
            "status_message": "Timed out checking `agy login --status`.",
        }
    except Exception as exc:
        parsed = {
            "logged_in": False,
            "email": None,
            "auth_method": None,
            "status_message": f"Error checking status: {exc}",
        }

    usage = await get_usage_summary() if (include_usage and parsed["logged_in"]) else None
    cfg = get_model_config()
    res = {
        "installed": True,
        "binary_path": agy_bin,
        "logged_in": parsed["logged_in"],
        "email": parsed["email"],
        "auth_method": parsed["auth_method"],
        "status_message": parsed["status_message"],
        "usage": usage,
        "model_config": cfg,
    }
    _STATUS_CACHE["ts"] = now
    _STATUS_CACHE["data"] = {**res, "usage": None}
    return res


async def is_antigravity_ready() -> bool:
    """Fast cached check used by AI chat routing."""
    st = await get_status(force_refresh=False, include_usage=False)
    return bool(st.get("installed") and st.get("logged_in"))


def _cleanup_login_sessions() -> None:
    now = time.monotonic()
    stale = [sid for sid, s in _LOGIN_SESSIONS.items() if now - s.get("created_at", 0) > _LOGIN_SESSION_TTL]
    for sid in stale:
        sess = _LOGIN_SESSIONS.pop(sid, None)
        if not sess:
            continue
        proc = sess.get("proc")
        if proc and proc.poll() is None:
            try:
                proc.kill()
            except Exception:
                pass
        master_fd = sess.get("master_fd")
        if master_fd is not None:
            try:
                os.close(master_fd)
            except Exception:
                pass


def _spawn_login_no_browser_sync() -> Dict[str, Any]:
    """Start `agy login --no-browser` and capture the Google OAuth URL."""
    agy_bin = find_agy_binary()
    if not agy_bin:
        raise AntigravityAuthError("Antigravity CLI (`agy`) is not installed on this server.")

    _cleanup_login_sessions()
    session_id = str(uuid.uuid4())
    master_fd: Optional[int] = None
    proc: subprocess.Popen

    use_pty = False
    try:
        import pty
        master_fd, slave_fd = pty.openpty()
        proc = subprocess.Popen(
            [agy_bin, "login", "--no-browser"],
            stdin=slave_fd,
            stdout=slave_fd,
            stderr=slave_fd,
            close_fds=True,
            env=_cli_env(),
        )
        os.close(slave_fd)
        use_pty = True
    except Exception:
        proc = subprocess.Popen(
            [agy_bin, "login", "--no-browser"],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            encoding="utf-8",
            errors="replace",
            bufsize=1,
            env=_cli_env(),
        )

    chunks: List[str] = []
    login_url: Optional[str] = None
    deadline = time.monotonic() + 10.0

    if use_pty and master_fd is not None:
        import select
        while time.monotonic() < deadline:
            r, _, _ = select.select([master_fd], [], [], 0.25)
            if r:
                try:
                    data = os.read(master_fd, 4096).decode("utf-8", errors="replace")
                except OSError:
                    break
                if not data:
                    break
                chunks.append(data)
                joined = "".join(chunks)
                m = re.search(r"https://[^\s\]\"'<>]+", joined)
                if m:
                    login_url = m.group(0).rstrip(".,;)")
                    break
            if proc.poll() is not None:
                break
    else:
        # Windows / pipe mode: read line by line with a small thread-safe timeout
        import queue
        import threading

        q: queue.Queue[str] = queue.Queue()

        def _reader() -> None:
            if not proc.stdout:
                return
            try:
                for line in proc.stdout:
                    q.put(line)
            except Exception:
                pass

        t = threading.Thread(target=_reader, daemon=True)
        t.start()

        while time.monotonic() < deadline:
            try:
                line = q.get(timeout=0.25)
                chunks.append(line)
                m = re.search(r"https://[^\s\]\"'<>]+", line)
                if m:
                    login_url = m.group(0).rstrip(".,;)")
                    break
            except queue.Empty:
                if proc.poll() is not None:
                    break

    raw_output = "".join(chunks).strip()
    _LOGIN_SESSIONS[session_id] = {
        "session_id": session_id,
        "proc": proc,
        "master_fd": master_fd,
        "use_pty": use_pty,
        "login_url": login_url,
        "raw_output": raw_output,
        "created_at": time.monotonic(),
    }

    return {
        "session_id": session_id,
        "login_url": login_url,
        "state": "awaiting_code" if login_url else ("exited" if proc.poll() is not None else "pending"),
        "raw_output": raw_output,
    }


async def start_login() -> Dict[str, Any]:
    return await asyncio.to_thread(_spawn_login_no_browser_sync)


def _submit_login_code_sync(session_id: str, code: str) -> Dict[str, Any]:
    sess = _LOGIN_SESSIONS.get(session_id)
    if not sess:
        raise ValueError("Login session expired or not found. Please start login again.")

    proc: subprocess.Popen = sess["proc"]
    master_fd: Optional[int] = sess.get("master_fd")
    use_pty: bool = bool(sess.get("use_pty"))
    clean_code = (code or "").strip()
    if not clean_code:
        raise ValueError("Authorization code is required.")

    if proc.poll() is not None:
        raise ValueError("Login process already exited. Please start a new login session.")

    if use_pty and master_fd is not None:
        os.write(master_fd, (clean_code + "\n").encode("utf-8"))
    elif proc.stdin:
        proc.stdin.write(clean_code + "\n")
        proc.stdin.flush()

    out_chunks: List[str] = []
    deadline = time.monotonic() + 20.0
    if use_pty and master_fd is not None:
        import select
        while time.monotonic() < deadline:
            r, _, _ = select.select([master_fd], [], [], 0.25)
            if r:
                try:
                    data = os.read(master_fd, 4096).decode("utf-8", errors="replace")
                    if data:
                        out_chunks.append(data)
                except OSError:
                    break
            if proc.poll() is not None:
                break
        try:
            os.close(master_fd)
        except Exception:
            pass
    else:
        try:
            stdout_rest, _ = proc.communicate(timeout=20)
            if stdout_rest:
                out_chunks.append(stdout_rest)
        except subprocess.TimeoutExpired:
            proc.kill()

    _LOGIN_SESSIONS.pop(session_id, None)
    invalidate_status_cache()
    return {
        "returncode": proc.returncode,
        "raw_output": "".join(out_chunks).strip(),
    }


async def submit_login_code(session_id: str, code: str) -> Dict[str, Any]:
    res = await asyncio.to_thread(_submit_login_code_sync, session_id, code)
    status = await get_status(force_refresh=True, include_usage=True)
    return {
        "success": bool(status.get("logged_in")),
        "status": status,
        "raw_output": res.get("raw_output", ""),
    }


async def logout() -> Dict[str, Any]:
    """Sign out of Antigravity CLI and clear cached credentials."""
    _cleanup_login_sessions()
    for sid in list(_LOGIN_SESSIONS.keys()):
        sess = _LOGIN_SESSIONS.pop(sid, None)
        if sess and sess.get("proc") and sess["proc"].poll() is None:
            try:
                sess["proc"].kill()
            except Exception:
                pass
    try:
        proc = await asyncio.to_thread(_run_sync_cli, ["logout"], 15)
        raw = f"{proc.stdout}\n{proc.stderr}".strip()
    except AntigravityAuthError as e:
        invalidate_status_cache()
        return {"success": False, "message": str(e), "status": await get_status(force_refresh=True)}
    invalidate_status_cache()
    status = await get_status(force_refresh=True)
    return {
        "success": not bool(status.get("logged_in")),
        "message": raw or "Signed out from Antigravity CLI.",
        "status": status,
    }


def _append_install_log(line: str) -> None:
    clean = line.rstrip("\r\n")
    if not clean:
        return
    logs: List[str] = _INSTALL_STATE["logs"]
    logs.append(clean)
    if len(logs) > 200:
        del logs[:-200]


def _run_install_worker() -> None:
    import threading

    env = _cli_env()
    if os.name == "nt":
        cmd = [
            "powershell",
            "-NoProfile",
            "-ExecutionPolicy",
            "Bypass",
            "-Command",
            "irm https://antigravity.google/cli/install.ps1 | iex",
        ]
    else:
        cmd = ["bash", "-lc", "curl -fsSL https://antigravity.google/cli/install.sh | bash"]

    _append_install_log(f"$ {' '.join(cmd)}")
    try:
        proc = subprocess.Popen(
            cmd,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            encoding="utf-8",
            errors="replace",
            bufsize=1,
            env=env,
        )
        if proc.stdout:
            for line in proc.stdout:
                _append_install_log(line)
        rc = proc.wait(timeout=300)
        _INSTALL_STATE["returncode"] = rc
        _INSTALL_STATE["finished_at"] = time.time()
        invalidate_status_cache()
        if rc == 0 and find_agy_binary():
            _INSTALL_STATE["state"] = "completed"
            _INSTALL_STATE["progress_label"] = "Antigravity CLI installed successfully."
            _append_install_log(f"[OK] Installed at: {find_agy_binary()}")
        elif rc == 0:
            _INSTALL_STATE["state"] = "failed"
            _INSTALL_STATE["progress_label"] = "Installer finished, but `agy` binary was not found."
            _INSTALL_STATE["error"] = _INSTALL_STATE["progress_label"]
        else:
            _INSTALL_STATE["state"] = "failed"
            _INSTALL_STATE["progress_label"] = f"Installer exited with code {rc}."
            _INSTALL_STATE["error"] = _INSTALL_STATE["progress_label"]
    except Exception as exc:
        _INSTALL_STATE["state"] = "failed"
        _INSTALL_STATE["finished_at"] = time.time()
        _INSTALL_STATE["error"] = str(exc)
        _INSTALL_STATE["progress_label"] = f"Installation error: {exc}"
        _append_install_log(f"[ERROR] {exc}")


async def start_install() -> Dict[str, Any]:
    """Start non-blocking installation of `agy` CLI and return current install state."""
    import threading

    if _INSTALL_STATE["state"] == "installing":
        return await get_install_status()

    existing = find_agy_binary()
    if existing:
        invalidate_status_cache()
        st = await get_status(force_refresh=True, include_usage=False)
        return {
            "state": "completed",
            "progress_label": f"Antigravity CLI already installed at {existing}.",
            "started_at": time.time(),
            "finished_at": time.time(),
            "returncode": 0,
            "logs": [f"[OK] Already installed at: {existing}"],
            "error": None,
            "status": st,
        }

    _INSTALL_STATE.update({
        "state": "installing",
        "progress_label": "Downloading and installing Antigravity CLI...",
        "started_at": time.time(),
        "finished_at": None,
        "returncode": None,
        "logs": [],
        "error": None,
    })
    t = threading.Thread(target=_run_install_worker, daemon=True)
    t.start()
    return await get_install_status()


async def get_install_status() -> Dict[str, Any]:
    """Return live installation progress, logs, and refreshed CLI status."""
    st = await get_status(
        force_refresh=(_INSTALL_STATE["state"] == "completed"),
        include_usage=False,
    )
    return {
        "state": _INSTALL_STATE["state"],
        "progress_label": _INSTALL_STATE["progress_label"],
        "started_at": _INSTALL_STATE["started_at"],
        "finished_at": _INSTALL_STATE["finished_at"],
        "returncode": _INSTALL_STATE["returncode"],
        "logs": list(_INSTALL_STATE["logs"]),
        "error": _INSTALL_STATE["error"],
        "status": st,
    }


async def run_prompt(
    prompt: str,
    model: Optional[str] = None,
    effort: Optional[str] = None,
    timeout: int = 90,
    session_id: Optional[str] = None,
) -> Dict[str, Any]:
    """Execute a non-interactive prompt via `agy -p <prompt> --output-format json` in an isolated dir."""
    import tempfile

    cfg = get_model_config()
    selected_model = (model or cfg["model"]).strip()
    selected_effort = (effort or cfg["effort"]).strip().lower()
    if selected_effort not in VALID_EFFORTS:
        selected_effort = DEFAULT_EFFORT

    args = ["-p", prompt, "--output-format", "json", "--disable-slash-commands", "--effort", selected_effort]
    if selected_model:
        args.extend(["--model", selected_model])

    def _exec_isolated() -> subprocess.CompletedProcess:
        prefix = f"agy_{re.sub(r'[^a-zA-Z0-9_-]', '', (session_id or 'chat')[:12])}_"
        with tempfile.TemporaryDirectory(prefix=prefix) as isolated_dir:
            return _run_sync_cli(args, timeout, None, cwd=isolated_dir)

    proc = await asyncio.to_thread(_exec_isolated)
    combined = f"{proc.stdout}\n{proc.stderr}".strip()

    if proc.returncode != 0:
        low = combined.lower()
        if any(tok in low for tok in ("not signed in", "sign in", "unauthenticated", "unauthorized", "login")):
            invalidate_status_cache()
            raise AntigravityAuthError(f"Antigravity CLI authentication required: {combined[:300]}")
        raise RuntimeError(f"agy failed (exit {proc.returncode}): {combined[:400]}")

    parsed: Optional[Dict[str, Any]] = None
    for line in proc.stdout.splitlines():
        line = line.strip()
        if line.startswith("{"):
            try:
                parsed = json.loads(line)
            except Exception:
                pass

    if not parsed:
        return {
            "success": True,
            "response": proc.stdout.strip(),
            "duration_seconds": None,
            "usage": None,
            "conversation_id": None,
        }

    if str(parsed.get("status", "")).upper() not in ("SUCCESS", "OK", ""):
        err_msg = str(parsed.get("response") or parsed.get("error") or combined)
        if any(tok in err_msg.lower() for tok in ("not signed in", "sign in", "unauthenticated", "login")):
            invalidate_status_cache()
            raise AntigravityAuthError(err_msg)
        raise RuntimeError(err_msg)

    return {
        "success": True,
        "response": str(parsed.get("response") or "").strip(),
        "duration_seconds": parsed.get("duration_seconds"),
        "usage": parsed.get("usage"),
        "conversation_id": parsed.get("conversation_id"),
        "model": selected_model,
        "effort": selected_effort,
    }


def _format_messages_for_cli(messages: List[BaseMessage], bound_tools: Sequence[Any]) -> str:
    """Convert LangChain messages + optional tools into a single prompt for `agy -p`."""
    parts: List[str] = []
    system_texts: List[str] = []

    for msg in messages:
        if isinstance(msg, SystemMessage):
            system_texts.append(str(msg.content))

    if bound_tools:
        tool_specs = []
        for t in bound_tools:
            schema = {}
            try:
                if hasattr(t, "args_schema") and t.args_schema is not None:
                    schema = t.args_schema.model_json_schema()
            except Exception:
                pass
            tool_specs.append({
                "name": getattr(t, "name", str(t)),
                "description": getattr(t, "description", ""),
                "parameters": schema,
            })
        system_texts.append(
            "AVAILABLE TOOLS (use ONLY if needed to answer accurately):\n"
            + json.dumps(tool_specs, ensure_ascii=False)
            + "\nIf you need to call a tool, output ONLY a block in this exact format:\n"
            + '<tool_call>{"name": "<tool_name>", "arguments": { ... }}</tool_call>\n'
            + "Wait for the tool result before giving your final answer."
        )

    if system_texts:
        parts.append("[SYSTEM INSTRUCTIONS]\n" + "\n\n".join(system_texts))

    for msg in messages:
        if isinstance(msg, SystemMessage):
            continue
        if isinstance(msg, HumanMessage):
            parts.append(f"[USER]\n{msg.content}")
        elif isinstance(msg, AIMessage):
            tcalls = getattr(msg, "tool_calls", None) or []
            if tcalls:
                calls_str = "\n".join(
                    f'<tool_call>{json.dumps({"name": tc.get("name"), "arguments": tc.get("args") or {}})}</tool_call>'
                    for tc in tcalls
                )
                parts.append(f"[ASSISTANT]\n{msg.content or ''}\n{calls_str}".strip())
            else:
                parts.append(f"[ASSISTANT]\n{msg.content}")
        elif isinstance(msg, ToolMessage):
            parts.append(f"[TOOL RESULT ({msg.tool_call_id})]\n{msg.content}")

    parts.append("[ASSISTANT]\n")
    return "\n\n".join(parts)


def _extract_tool_calls(text: str) -> tuple[str, List[Dict[str, Any]]]:
    calls: List[Dict[str, Any]] = []
    if not text:
        return "", calls

    for idx, m in enumerate(re.finditer(r"<tool_call>\s*(\{.*?\})\s*</tool_call>", text, re.DOTALL)):
        try:
            payload = json.loads(m.group(1))
            name = payload.get("name") or payload.get("tool")
            args = payload.get("arguments") or payload.get("args") or {}
            if name:
                calls.append({
                    "name": str(name),
                    "args": args if isinstance(args, dict) else {},
                    "id": f"agy_call_{uuid.uuid4().hex[:8]}_{idx}",
                    "type": "tool_call",
                })
        except Exception:
            pass

    clean = re.sub(r"<tool_call>.*?</tool_call>", "", text, flags=re.DOTALL).strip()
    return clean, calls


class AntigravityCliChatModel(BaseChatModel):
    """LangChain BaseChatModel backed by local `agy -p` CLI."""

    model_name: str = ""
    effort: str = ""
    session_id: str = ""
    bound_tools: List[Any] = []

    @property
    def _llm_type(self) -> str:
        return "antigravity-cli"

    def bind_tools(self, tools: Sequence[Any], **kwargs: Any) -> "AntigravityCliChatModel":
        return AntigravityCliChatModel(
            model_name=self.model_name,
            effort=self.effort,
            session_id=self.session_id,
            bound_tools=list(tools),
        )

    def _generate(
        self,
        messages: List[BaseMessage],
        stop: Optional[List[str]] = None,
        run_manager: Optional[CallbackManagerForLLMRun] = None,
        **kwargs: Any,
    ) -> ChatResult:
        raise NotImplementedError("Use async ainvoke() for AntigravityCliChatModel.")

    async def _agenerate(
        self,
        messages: List[BaseMessage],
        stop: Optional[List[str]] = None,
        run_manager: Optional[AsyncCallbackManagerForLLMRun] = None,
        **kwargs: Any,
    ) -> ChatResult:
        prompt = _format_messages_for_cli(messages, self.bound_tools)
        cli_res = await run_prompt(
            prompt=prompt,
            model=self.model_name or None,
            effort=self.effort or None,
            session_id=self.session_id or None,
        )
        raw_text = cli_res.get("response") or ""
        clean_text, tool_calls = _extract_tool_calls(raw_text)
        ai_msg = AIMessage(content=clean_text, tool_calls=tool_calls)
        return ChatResult(generations=[ChatGeneration(message=ai_msg)])
