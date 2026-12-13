#!/usr/bin/env python3
"""Local/remote-hardened HTTP dashboard server for ModuleUnitCommitmentToolkit.jl.

Serves static dashboard assets under `gui/`, exposes validated read/write TOML
configuration endpoints (`/api/config`), and orchestrates background Julia
solver tasks (`/api/run`, `/api/status`, `/api/cancel`) via `RunManager`.
(本地可视化控制台服务：提供静态页面、`runtime_config.toml` 安全读写与 Julia 求解任务调度。)

Security & Concurrency Boundaries (安全与并发边界):
- Static file serving is strictly jailed to `(ROOT / "gui").resolve()` to prevent
  path traversal (静态文件严格限制在 `gui/` 目录内，防路径穿越).
- Remote binding requires `MODULE_UC_GUI_ALLOW_REMOTE=1`, a bearer token, and an
  explicit origin allow-list (远程监听必须同时开启显式授权与令牌校验).
- TOML config writes are type-checked, lock-guarded, and atomically replaced
  (配置写入经类型校验、加锁与原子替换，杜绝注入与并发损坏).
"""
import json
import hmac
import ipaddress
import math
import os
import re
import shutil
import signal
import stat
import subprocess
import threading
import time
import tomllib
from collections import deque
from http.server import ThreadingHTTPServer, SimpleHTTPRequestHandler
from pathlib import Path
from urllib.parse import urlparse

ROOT = Path(__file__).resolve().parent.parent
CONFIG_PATH = ROOT / 'config' / 'runtime_config.toml'
SF_DATALESS = getattr(stat, 'SF_DATALESS', 0x40000000)


def _config_path():
    """Resolve the runtime config path, honoring MODULE_UC_CONFIG_FILE.

    Keep this in sync with build_html._config_path and the Julia
    `load_runtime_config!` loader so the GUI reads/writes the same file the
    solver actually uses.
    """
    override = os.environ.get("MODULE_UC_CONFIG_FILE", "").strip()
    return Path(override) if override else CONFIG_PATH
VALID_TASKS = (
    "boundary",
    "benchmark",
    "ccg",
    "benders",
    "benders_fast",
    "pcm_standard",
    "pcm_clustered",
    "pcm_adaptive",
    "pcm_clustered_adaptive",
    "pcm_suite",
    "tests",
)
VALID_PCM_PROFILES = ("baseline", "smooth", "extreme_ramp", "all")
JULIA_RUN_TIMEOUT = 3600
JULIA_STATUS_TTL = 30.0
OUTPUT_MAX_LINES = 8000
ANSI_RE = re.compile(r'\x1b\[[0-?]*[ -/]*[@-~]')
SCENARIO_COUNTS_RE = re.compile(r'^[1-9][0-9]*(,[1-9][0-9]*)*$')
MAX_REQUEST_BYTES = 1_048_576
RATE_LIMIT_WINDOW = 60.0
RATE_STATE_MAX_KEYS = 1024
API_RATE_LIMIT = 120
RUN_RATE_LIMIT = 10
GUI_HOST = os.environ.get("MODULE_UC_GUI_HOST", "127.0.0.1")
GUI_PORT = int(os.environ.get("MODULE_UC_GUI_PORT", "8080"))
GUI_TOKEN = os.environ.get("MODULE_UC_GUI_TOKEN", "")
GUI_ALLOW_REMOTE = os.environ.get("MODULE_UC_GUI_ALLOW_REMOTE", "0").lower() in {"1", "true", "yes", "on"}
GUI_ALLOWED_ORIGINS = {
    origin.strip().rstrip("/")
    for origin in os.environ.get("MODULE_UC_GUI_ALLOWED_ORIGINS", "").split(",")
    if origin.strip()
}
RATE_STATE = {}
RATE_LOCK = threading.Lock()
CONFIG_LOCK = threading.Lock()
TASK_OUTPUT_DIRS = {
    "benchmark": ("comparison", "benchmark_uc", "benders", "ccg"),
    "ccg": ("ccg",),
    "benders": ("benders",),
    "benders_fast": ("benders",),
    "pcm_standard": ("",),
    "pcm_clustered": ("",),
    "pcm_adaptive": ("",),
    "pcm_clustered_adaptive": ("",),
    "pcm_suite": ("",),
    "boundary": (),
    "tests": (),
}


def is_loopback_host(host):
    if host.lower() == "localhost":
        return True
    try:
        return ipaddress.ip_address(host).is_loopback
    except ValueError:
        return False


def validate_server_config():
    if not 1 <= GUI_PORT <= 65535:
        raise RuntimeError("MODULE_UC_GUI_PORT must be between 1 and 65535")
    remote = not is_loopback_host(GUI_HOST)
    if remote and not GUI_ALLOW_REMOTE:
        raise RuntimeError("Remote GUI binding requires MODULE_UC_GUI_ALLOW_REMOTE=1")
    if remote and not GUI_TOKEN:
        raise RuntimeError("Remote GUI binding requires MODULE_UC_GUI_TOKEN")
    if remote and not GUI_ALLOWED_ORIGINS:
        raise RuntimeError("Remote GUI binding requires MODULE_UC_GUI_ALLOWED_ORIGINS")


def rate_limit_key(handler, bucket):
    address = handler.client_address[0] if handler.client_address else "unknown"
    return bucket, address


def allow_request(handler, bucket, limit):
    now = time.monotonic()
    key = rate_limit_key(handler, bucket)
    with RATE_LOCK:
        # Opportunistically evict stale buckets so RATE_STATE does not grow
        # without bound across long-running servers and many client addrs.
        if len(RATE_STATE) > RATE_STATE_MAX_KEYS:
            for existing in list(RATE_STATE):
                if not any(now - stamp < RATE_LIMIT_WINDOW for stamp in RATE_STATE[existing]):
                    del RATE_STATE[existing]
        timestamps = [stamp for stamp in RATE_STATE.get(key, []) if now - stamp < RATE_LIMIT_WINDOW]
        if len(timestamps) >= limit:
            RATE_STATE[key] = timestamps
            return False
        timestamps.append(now)
        RATE_STATE[key] = timestamps
        return True


def julia_env():
    """Return a clean Julia subprocess environment.

    Passing JULIA_DEPOT_PATH="" makes Julia 1.12 fail during precompilation with
    an internal BoundsError, so preserve it only when the user actually set it.
    """
    env = os.environ.copy()
    if not env.get("JULIA_DEPOT_PATH"):
        env.pop("JULIA_DEPOT_PATH", None)
    return env

# ---------------------------------------------------------------------------
# Julia check
# ---------------------------------------------------------------------------

def _resolve_julia_bin():
    """Locate the Julia executable, checking PATH and common macOS install locations."""
    found = shutil.which("julia")
    if found:
        return found
    candidates = [
        Path.home() / ".juliaup" / "bin" / "julia",
        Path("/opt/homebrew/bin/julia"),
        Path("/usr/local/bin/julia"),
    ]
    apps_dir = Path("/Applications")
    if apps_dir.exists():
        for app in sorted(apps_dir.glob("Julia-*.app"), reverse=True):
            candidates.append(app / "Contents" / "Resources" / "julia" / "bin" / "julia")
    for cand in candidates:
        if cand.is_file() and os.access(cand, os.X_OK):
            return str(cand)
    return None


def _output_root():
    override = os.environ.get("MODULE_UC_OUTPUT_DIR", "").strip()
    return Path(override) if override else (ROOT / "output")


def _is_dataless(path):
    try:
        st = os.lstat(path)
    except OSError:
        return False
    return bool(getattr(st, "st_flags", 0) & SF_DATALESS)


def _ensure_index_html():
    index_path = ROOT / "gui" / "index.html"
    if index_path.exists() and not _is_dataless(index_path):
        return True
    try:
        import sys
        r = subprocess.run(
            [sys.executable, str(ROOT / "gui" / "build_html.py")],
            capture_output=True, text=True, timeout=60, cwd=str(ROOT),
        )
        return r.returncode == 0
    except Exception:
        return False


_JULIA_STATUS = {"at": 0.0, "ok": False, "msg": ""}
_JULIA_STATUS_LOCK = threading.Lock()


def _probe_julia():
    """Uncached Julia availability probe (spawns a subprocess, up to 15s)."""
    julia = _resolve_julia_bin()
    if not julia:
        return False, "`julia` not found in PATH. Install Julia (https://julialang.org) and ensure it is on $PATH."
    try:
        r = subprocess.run(
            [julia, "-v"],
            capture_output=True, text=True, timeout=15,
            env=julia_env(),
        )
        if r.returncode == 0 and r.stdout.strip():
            return True, r.stdout.strip()
        stderr = (r.stderr or "").strip()
        if "locked by another process" in stderr:
            return False, "Julia is locked by another process. Run:  pkill -f juliaup  &&  pkill -f julia"
        return False, f"Julia binary found but not responding:\n{stderr or '(no output)'}"
    except FileNotFoundError:
        return False, f"Julia binary not found at {julia}"
    except subprocess.TimeoutExpired:
        return False, f"Julia binary at {julia} timed out (possibly corrupted installation)."
    except OSError as e:
        return False, f"Cannot execute Julia at {julia}: {e}"


def check_julia(force=False):
    """Return (ok, msg) for Julia availability, memoized for JULIA_STATUS_TTL.

    The probe spawns a `julia -v` subprocess (up to 15s). Memoizing keeps the
    HTTP handler threads and RunManager.start from blocking on repeated probes;
    the startup check warms the cache so the first GUI click is instant.
    """
    now = time.monotonic()
    with _JULIA_STATUS_LOCK:
        if not force and _JULIA_STATUS["at"] and (now - _JULIA_STATUS["at"]) < JULIA_STATUS_TTL:
            return _JULIA_STATUS["ok"], _JULIA_STATUS["msg"]
        ok, msg = _probe_julia()
        _JULIA_STATUS.update(at=time.monotonic(), ok=ok, msg=msg)
        return ok, msg

# ---------------------------------------------------------------------------
# Run manager — background Julia process handling
# ---------------------------------------------------------------------------

class RunManager:
    def __init__(self):
        self._lock = threading.Lock()
        self._timer = None
        self.reset()

    def reset(self):
        self.task = None
        self.status = "idle"
        self.output = deque(maxlen=OUTPUT_MAX_LINES)
        self._proc = None
        self._structured = None
        self._result_meta = None
        self._run_started_at = None
        self._cancel_requested = False
        if self._timer:
            self._timer.cancel()
            self._timer = None

    def start(self, task, params=None):
        task, params = validate_run_request({"task": task, "params": params or {}})
        with self._lock:
            if self.status == "running":
                return False
            self.reset()
            self.task = task
            self.status = "running"
            self._run_started_at = time.time()

        julia_ok, julia_msg = check_julia()
        if not julia_ok:
            with self._lock:
                self.output.clear()
                self.output.append(f"[ERROR] {julia_msg}\n")
                self.status = "failed"
            return False

        def _run():
            proc = None
            try:
                cmd, env = self._build_cmd(task, params)
                with self._lock:
                    if self._cancel_requested or self.status == "cancelled":
                        self.status = "cancelled"
                        return
                    proc = subprocess.Popen(
                        cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                        text=True, bufsize=1, cwd=str(ROOT), env=env,
                        start_new_session=(os.name != "nt"),
                    )
                    self._proc = proc
                    self._timer = threading.Timer(JULIA_RUN_TIMEOUT, self._timeout_kill)
                    self._timer.start()

                structured_lines = []
                in_structured = False
                for line in iter(proc.stdout.readline, ""):
                    line = ANSI_RE.sub("", line)
                    stripped = line.strip()
                    with self._lock:
                        if in_structured:
                            if stripped == "###END_STRUCTURED_DATA###":
                                in_structured = False
                            else:
                                structured_lines.append(line)
                            continue
                        if stripped == "###STRUCTURED_DATA###":
                            in_structured = True
                            continue
                        self.output.append(line)

                proc.wait()
                rc = proc.returncode
                with self._lock:
                    if self._cancel_requested or self.status == "cancelled":
                        self.status = "cancelled"
                    elif self.status == "failed":
                        pass
                    elif rc == 0:
                        self.status = "completed"
                    else:
                        self.status = "failed"
                    self._proc = None
                    if structured_lines:
                        try:
                            self._structured = json.loads("".join(structured_lines))
                        except json.JSONDecodeError:
                            self._structured = None
                    collect_meta = self.status == "completed"
                # Filesystem scan must run outside the lock: _collect_result_metadata
                # walks the whole output tree (rglob) and would otherwise block the
                # frequent /api/run polling calls served by get_state().
                if collect_meta:
                    meta = self._collect_result_metadata(task)
                    with self._lock:
                        self._result_meta = meta
            except Exception as e:
                with self._lock:
                    self.output.append(f"\n[ERROR] {e}\n")
                    self.status = "failed"
                    self._proc = None
            finally:
                with self._lock:
                    if self._timer:
                        self._timer.cancel()
                        self._timer = None

        threading.Thread(target=_run, daemon=True).start()
        return True

    def _signal_proc(self, sig_posix, force_kill=False):
        if not self._proc or self._proc.poll() is not None:
            return
        if os.name != "nt":
            try:
                os.killpg(os.getpgid(self._proc.pid), sig_posix)
                return
            except OSError:
                pass
        if force_kill:
            self._proc.kill()
        else:
            self._proc.terminate()

    def _timeout_kill(self):
        with self._lock:
            if self._proc and self._proc.poll() is None:
                self._signal_proc(signal.SIGKILL, force_kill=True)
                self.output.append(f"\n[ERROR] Task timed out after {JULIA_RUN_TIMEOUT}s\n")
                self.status = "failed"

    def cancel(self):
        with self._lock:
            if self._proc and self._proc.poll() is None:
                self._cancel_requested = True
                self._signal_proc(signal.SIGTERM, force_kill=False)
                self.output.append("\n[INFO] Cancellation requested.\n")
                self.status = "cancelled"
                return True
            if self.status == "running":
                self._cancel_requested = True
                self.status = "cancelled"
                return True
        return False

    def get_state(self):
        with self._lock:
            return {
                "task": self.task,
                "status": self.status,
                "output_len": len(self.output),
                "output": list(self.output)[-600:],
                "structured": self._structured,
                "result_path": (self._result_meta or {}).get("result_path"),
                "summaries": (self._result_meta or {}).get("summaries", []),
            }

    def _collect_result_metadata(self, task):
        candidates = []
        summaries = []

        out_root = _output_root()
        for rel in TASK_OUTPUT_DIRS.get(task, ()):
            root = out_root / rel
            if not root.exists():
                continue
            for path in root.rglob("*"):
                if path.is_file() and path.suffix.lower() in (".log", ".csv", ".txt", ".md"):
                    candidates.append(path)

        comparison_root = out_root / "comparison"
        if task == "benchmark" and comparison_root.exists():
            for summary_path in comparison_root.glob("*/summary.csv"):
                summaries.append({"path": str(summary_path), "mtime": summary_path.stat().st_mtime})
                candidates.append(summary_path)

        fresh_candidates = []
        if self._run_started_at:
            fresh_candidates = [p for p in candidates if p.stat().st_mtime >= self._run_started_at - 2]
            if fresh_candidates:
                candidates = fresh_candidates

        if not candidates:
            return {"result_path": None, "summaries": summaries}

        newest = max(candidates, key=lambda p: p.stat().st_mtime)
        log_candidates = [p for p in candidates if p.suffix.lower() == ".log"]
        if log_candidates:
            newest = max(log_candidates, key=lambda p: p.stat().st_mtime)

        summaries.sort(key=lambda item: item["mtime"], reverse=True)
        return {
            "result_path": str(newest),
            "summaries": summaries[:5],
        }

    def _build_cmd(self, task, params):
        env = julia_env()
        env["PYTHON"] = ""
        env["JULIA_PKG_PRECOMPILE_AUTO"] = "0"
        julia_bin = _resolve_julia_bin() or "julia"

        if task == "boundary":
            limit = str(params.get("scenario_limit", 5))
            return [julia_bin, "--project=.", "gui/run_boundary.jl", limit], env

        if task == "benchmark":
            counts = params.get("scenario_counts", "2,6,10")
            env["BENCHMARK_SCENARIO_COUNTS"] = counts
            return [julia_bin, "--project=.", "tools/benchmark/run_algorithm_comparison.jl"], env

        if task == "ccg":
            limit = str(params.get("scenario_limit", 20))
            env["CCG_SCENARIO_LIMIT"] = limit
            return [julia_bin, "--project=.", "tools/ccg/driver.jl"], env

        if task == "benders":
            limit = str(params.get("scenario_limit", 20))
            env["BENDERS_SCENARIO_LIMIT"] = limit
            return [julia_bin, "--project=.", "tools/benders/driver.jl"], env

        if task == "benders_fast":
            limit = str(params.get("scenario_limit", 20))
            env["BENDERS_SCENARIO_LIMIT"] = limit
            env["BENDERS_FAST_DIRECT_SOLVE"] = "1"
            return [julia_bin, "--project=.", "tools/benders/driver.jl"], env

        if task in ("pcm_standard", "pcm_clustered", "pcm_adaptive", "pcm_clustered_adaptive"):
            method_map = {
                "pcm_standard": "standard",
                "pcm_clustered": "clustered_pcm",
                "pcm_adaptive": "adaptive_overlap",
                "pcm_clustered_adaptive": "clustered_adaptive_overlap",
            }
            env["PCM_METHOD"] = method_map[task]
            if "pcm_profile" in params and params["pcm_profile"] != "all":
                env["PCM_LOAD_PROFILE"] = params["pcm_profile"]
            return [julia_bin, "--project=.", "tools/pcm/main.jl"], env

        if task == "pcm_suite":
            if "pcm_profile" in params and params["pcm_profile"] != "all":
                env["PCM_SUITE_PROFILES"] = params["pcm_profile"]
                env["PCM_BENCHMARK_PROFILES"] = params["pcm_profile"]
            return [julia_bin, "--project=.", "tools/pcm/benchmark/run_suite.jl"], env

        if task == "tests":
            env["MODULE_UC_TEST_ACTIVATE_LOCAL_PROJECT"] = "0"
            return [julia_bin, "--project=.", "test/runtests.jl"], env

        raise ValueError(f"Unknown task: {task}")


RUN_MGR = RunManager()

# ---------------------------------------------------------------------------
# TOML helpers
# ---------------------------------------------------------------------------

def parse_toml_with_lines(path):
    text = path.read_text(encoding='utf-8')
    lines = text.split('\n')
    parsed = tomllib.loads(text)

    # Index lines by (section, key) so duplicate key names across sections keep
    # their own location, with a bare-key fallback for the (currently unique)
    # GUI contract that posts {key: value} without a section qualifier.
    key_lines = {}
    current_section = None
    for i, line in enumerate(lines):
        stripped = line.strip()
        if stripped.startswith('#') or not stripped:
            continue
        m = re.match(r'^\[([^\]]+)\]', stripped)
        if m:
            current_section = m.group(1).strip()
            continue
        m = re.match(r'^(\w+)\s*=\s*(.+)$', stripped)
        if m:
            key = m.group(1)
            entry = {'line': i, 'section': current_section, 'raw_value': m.group(2).strip()}
            key_lines[(current_section, key)] = entry
            key_lines.setdefault(key, entry)

    def _meta(sec, key, default_value):
        entry = key_lines.get((sec, key), key_lines.get(key, {}))
        return entry.get('line', -1), entry.get('raw_value', str(default_value))

    sections = []
    for sec_name in parsed:
        fields = []
        sec_data = parsed[sec_name]
        if isinstance(sec_data, dict):
            for k, v in sec_data.items():
                if isinstance(v, dict):
                    continue
                t = 'bool' if isinstance(v, bool) else 'number' if isinstance(v, (int, float)) else 'string'
                line_no, raw_value = _meta(sec_name, k, v)
                fields.append({'key': k, 'value': v, 'type': t,
                               'section': sec_name,
                               'line': line_no,
                               'raw_value': raw_value})
        sections.append({'name': sec_name, 'fields': fields})

    for sec_name in parsed:
        sec_data = parsed[sec_name]
        if isinstance(sec_data, dict):
            for k, v in sec_data.items():
                if isinstance(v, dict):
                    sub_sec = f'{sec_name}.{k}'
                    sub_fields = []
                    for fk, fv in v.items():
                        t = 'bool' if isinstance(fv, bool) else 'number' if isinstance(fv, (int, float)) else 'string'
                        line_no, raw_value = _meta(sub_sec, fk, fv)
                        sub_fields.append({'key': fk, 'value': fv, 'type': t,
                                           'section': sub_sec,
                                           'line': line_no,
                                           'raw_value': raw_value})
                    sections.append({'name': sub_sec, 'fields': sub_fields})

    return {'sections': sections, '_lines': lines, '_key_lines': key_lines,
            '_raw': {str(k): v['raw_value'] for k, v in key_lines.items() if isinstance(k, str)}}


def _known_config_types(parsed):
    types = {}
    for sec in parsed["sections"]:
        for field in sec["fields"]:
            types[field["key"]] = field["type"]
    return types


def _split_trailing_comment(rest):
    """Split the text after `=` into (value_part, comment_part).

    The comment starts at the first `#` that is not inside a quoted string, so
    inline comments survive config round-trips while string values containing
    `#` are left intact.
    """
    in_str = False
    quote = ''
    i = 0
    n = len(rest)
    while i < n:
        ch = rest[i]
        if in_str:
            if ch == '\\' and quote == '"':
                i += 2
                continue
            if ch == quote:
                in_str = False
        else:
            if ch in ('"', "'"):
                in_str = True
                quote = ch
            elif ch == '#':
                return rest[:i], rest[i:]
        i += 1
    return rest, ''


def write_toml_values(path, updates):
    with CONFIG_LOCK:
        parsed = parse_toml_with_lines(path)
        lines = parsed['_lines'][:]
        key_lines = parsed['_key_lines']
        key_types = _known_config_types(parsed)

        def _format_toml_value(key, new_value):
            expected_type = key_types.get(key)
            if new_value is None:
                raise ValueError(f"Empty value is not valid for {key}")
            if expected_type == 'bool':
                if not isinstance(new_value, bool):
                    raise ValueError(f"Expected boolean value for {key}")
                return 'true' if new_value else 'false'
            if expected_type == 'number':
                if isinstance(new_value, bool) or not isinstance(new_value, (int, float)):
                    raise ValueError(f"Expected numeric value for {key}")
                if isinstance(new_value, float) and not math.isfinite(new_value):
                    raise ValueError(f"Invalid numeric value for {key}")
                return str(new_value)
            if expected_type == 'string':
                if not isinstance(new_value, str) or any(ch in new_value for ch in ("\n", "\r", "\x00")):
                    raise ValueError(f"Invalid string value for {key}")
                return json.dumps(new_value)
            raise ValueError(f"Unsupported value type for {key}")

        for key, new_value in updates.items():
            if key not in key_lines:
                continue
            line_no = key_lines[key]['line']
            old_line = lines[line_no]
            eq = old_line.find('=')
            if eq < 0:
                raise ValueError(f"Malformed TOML assignment for {key}")
            _, comment = _split_trailing_comment(old_line[eq + 1:])
            new_raw = _format_toml_value(key, new_value)
            suffix = f' {comment}' if comment else ''
            lines[line_no] = f"{old_line[:eq].rstrip()} = {new_raw}{suffix}"

        new_text = '\n'.join(lines)
        tomllib.loads(new_text)
        tmp_path = path.with_suffix(path.suffix + '.tmp')
        tmp_path.write_text(new_text, encoding='utf-8')
        os.replace(tmp_path, path)


def validate_config_updates(updates):
    if not isinstance(updates, dict):
        raise ValueError("Configuration updates must be a JSON object")
    parsed = parse_toml_with_lines(_config_path())
    key_types = _known_config_types(parsed)
    for key, value in updates.items():
        if not isinstance(key, str) or key not in key_types:
            raise ValueError(f"Unknown configuration key: {key}")
        expected_type = key_types[key]
        if expected_type == 'bool':
            if not isinstance(value, bool):
                raise ValueError(f"Expected boolean value for {key}")
            continue
        if expected_type == 'number':
            if isinstance(value, bool) or not isinstance(value, (int, float)):
                raise ValueError(f"Expected numeric value for {key}")
            if isinstance(value, float) and not math.isfinite(value):
                raise ValueError(f"Invalid numeric value for {key}")
            continue
        if expected_type == 'string':
            if not isinstance(value, str) or len(value) > 256 or any(ch in value for ch in ("\n", "\r", "\x00")):
                raise ValueError(f"Invalid string value for {key}")
            continue
        raise ValueError(f"Invalid value for {key}")


def validate_run_request(body):
    if not isinstance(body, dict):
        raise ValueError("Run request must be a JSON object")
    task = body.get("task")
    if not isinstance(task, str) or task not in VALID_TASKS:
        raise ValueError(f"Unknown task '{task}'. Valid: {', '.join(VALID_TASKS)}")
    params = body.get("params", {})
    if not isinstance(params, dict):
        raise ValueError("params must be a JSON object")

    allowed = {
        "boundary": {"scenario_limit"},
        "benchmark": {"scenario_counts"},
        "ccg": {"scenario_limit"},
        "benders": {"scenario_limit"},
        "benders_fast": {"scenario_limit"},
        "pcm_standard": {"pcm_profile"},
        "pcm_clustered": {"pcm_profile"},
        "pcm_adaptive": {"pcm_profile"},
        "pcm_clustered_adaptive": {"pcm_profile"},
        "pcm_suite": {"pcm_profile"},
        "tests": set(),
    }[task]
    unknown = set(params) - allowed
    if unknown:
        raise ValueError(f"Unsupported parameters for {task}: {sorted(unknown)}")

    if "scenario_limit" in params:
        limit = params["scenario_limit"]
        if isinstance(limit, bool) or not isinstance(limit, int) or not 1 <= limit <= 200:
            raise ValueError("scenario_limit must be an integer between 1 and 200")
    if "scenario_counts" in params:
        counts = params["scenario_counts"]
        if not isinstance(counts, str) or len(counts) > 128 or not SCENARIO_COUNTS_RE.fullmatch(counts):
            raise ValueError("scenario_counts must be comma-separated positive integers")
        if any(int(value) > 200 for value in counts.split(",")):
            raise ValueError("scenario_counts values must be between 1 and 200")
    if "pcm_profile" in params:
        profile = params["pcm_profile"]
        if not isinstance(profile, str) or profile not in VALID_PCM_PROFILES:
            raise ValueError(f"pcm_profile must be one of: {', '.join(VALID_PCM_PROFILES)}")
    return task, params


# ---------------------------------------------------------------------------
# HTTP handler
# ---------------------------------------------------------------------------

class Handler(SimpleHTTPRequestHandler):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=str(ROOT), **kwargs)

    def end_headers(self):
        self.send_header('X-Content-Type-Options', 'nosniff')
        self.send_header('X-Frame-Options', 'DENY')
        self.send_header('Referrer-Policy', 'no-referrer')
        if not urlparse(self.path).path.startswith('/api/'):
            self.send_header('Cache-Control', 'no-cache')
        self.send_header('Content-Security-Policy', "default-src 'self'; script-src 'self' 'unsafe-inline' https://cdn.plot.ly; style-src 'self' 'unsafe-inline'; img-src 'self' data:; connect-src 'self'; frame-ancestors 'none'; base-uri 'self'; form-action 'self'")
        super().end_headers()

    def _allowed_origins(self):
        if GUI_ALLOWED_ORIGINS:
            return GUI_ALLOWED_ORIGINS
        if is_loopback_host(GUI_HOST):
            return {
                f'http://localhost:{GUI_PORT}',
                f'http://127.0.0.1:{GUI_PORT}',
                f'http://[::1]:{GUI_PORT}',
            }
        return set()

    def _origin_allowed(self):
        origin = self.headers.get('Origin')
        return not origin or origin.rstrip('/') in self._allowed_origins()

    def _authorized(self):
        if not GUI_TOKEN and is_loopback_host(GUI_HOST):
            return True
        authorization = self.headers.get('Authorization', '')
        scheme, _, token = authorization.partition(' ')
        return scheme.lower() == 'bearer' and bool(token) and hmac.compare_digest(token, GUI_TOKEN)

    def _guard_api(self, mutating=False, expensive=False):
        if not allow_request(self, 'api', API_RATE_LIMIT):
            self._send_json({'ok': False, 'error': 'Rate limit exceeded'}, status=429)
            return False
        if not self._authorized():
            self._send_json({'ok': False, 'error': 'Authentication required'}, status=401)
            return False
        if mutating and not self._origin_allowed():
            self._send_json({'ok': False, 'error': 'Origin is not allowed'}, status=403)
            return False
        if expensive and not allow_request(self, 'run', RUN_RATE_LIMIT):
            self._send_json({'ok': False, 'error': 'Run request rate limit exceeded'}, status=429)
            return False
        return True

    def _read_json_body(self):
        content_length = self.headers.get('Content-Length')
        if content_length is None:
            raise ValueError('Content-Length is required')
        try:
            length = int(content_length)
        except ValueError as exc:
            raise ValueError('Invalid Content-Length') from exc
        if length < 0 or length > MAX_REQUEST_BYTES:
            raise ValueError('Request body is too large')
        raw = self.rfile.read(length)
        if len(raw) != length:
            raise ValueError('Incomplete request body')
        try:
            body = json.loads(raw) if raw else {}
        except json.JSONDecodeError as exc:
            raise ValueError('Invalid JSON body') from exc
        if not isinstance(body, dict):
            raise ValueError('JSON body must be an object')
        return body

    def _send_json(self, data, status=200):
        self.send_response(status)
        self.send_header('Content-Type', 'application/json')
        origin = self.headers.get('Origin', '').rstrip('/')
        if origin and origin in self._allowed_origins():
            self.send_header('Access-Control-Allow-Origin', origin)
            self.send_header('Vary', 'Origin')
        self.send_header('Cache-Control', 'no-store')
        self.end_headers()
        self.wfile.write(json.dumps(data, separators=(',', ':')).encode())

    def do_GET(self):
        parsed = urlparse(self.path)
        path = parsed.path

        if path.startswith('/api/') and not self._guard_api():
            return

        if path == '/api/config':
            result = parse_toml_with_lines(_config_path())
            del result['_lines']
            del result['_key_lines']
            result.pop('_raw', None)
            self._send_json(result)
            return

        if path == '/api/run':
            self._send_json(RUN_MGR.get_state())
            return

        if path == '/api/check/julia':
            ok, msg = check_julia()
            self._send_json({'ok': ok, 'msg': msg})
            return

        if path in ('/', '/gui', '/gui/', '/GUI', '/GUI/'):
            self.path = '/gui/index.html'
        if self.path.startswith('/gui/'):
            gui_root = (ROOT / 'gui').resolve()
            resolved = Path(self.translate_path(self.path)).resolve()
            if not resolved.is_relative_to(gui_root):
                self.send_error(403, 'Forbidden')
                return
            if resolved.name == 'index.html' and not _ensure_index_html():
                self.send_error(500, 'Failed to build dashboard HTML')
                return
            if _is_dataless(resolved):
                self.send_error(503, 'Asset is cloud-evicted (SF_DATALESS)')
                return
            super().do_GET()
            return
        self.send_error(404, 'Not found')

    def do_HEAD(self):
        parsed = urlparse(self.path)
        path = parsed.path
        if path in ('/', '/gui', '/gui/', '/GUI', '/GUI/'):
            self.path = '/gui/index.html'
        if self.path.startswith('/gui/'):
            gui_root = (ROOT / 'gui').resolve()
            resolved = Path(self.translate_path(self.path)).resolve()
            if not resolved.is_relative_to(gui_root):
                self.send_error(403, 'Forbidden')
                return
            if resolved.name == 'index.html' and not _ensure_index_html():
                self.send_error(500, 'Failed to build dashboard HTML')
                return
            if _is_dataless(resolved):
                self.send_error(503, 'Asset is cloud-evicted (SF_DATALESS)')
                return
            super().do_HEAD()
            return
        self.send_error(404, 'Not found')

    def do_POST(self):
        path = urlparse(self.path).path
        if path not in ('/api/config', '/api/run', '/api/run/cancel', '/api/rebuild'):
            self.send_error(404, 'Not found')
            return
        if not self._guard_api(mutating=True, expensive=path == '/api/run'):
            return
        if path in ('/api/run/cancel', '/api/rebuild'):
            body = {}
        else:
            if self.headers.get('Content-Type', '').split(';', 1)[0].lower() != 'application/json':
                self._send_json({'ok': False, 'error': 'Content-Type must be application/json'}, status=415)
                return
            try:
                body = self._read_json_body()
            except ValueError as exc:
                self._send_json({'ok': False, 'error': str(exc)}, status=400)
                return

        if path == '/api/config':
            try:
                validate_config_updates(body)
                write_toml_values(_config_path(), body)
                self._send_json({'ok': True})
            except ValueError as e:
                self._send_json({'ok': False, 'error': str(e)}, status=400)
            return

        if path == '/api/run':
            try:
                task, params = validate_run_request(body)
                ok = RUN_MGR.start(task, params)
                state = RUN_MGR.get_state()
                error = 'Task already running' if not ok and state.get('status') == 'running' else None
                self._send_json({'ok': ok, 'task': task, 'status': state.get('status'), 'error': error})
            except ValueError as exc:
                self._send_json({'ok': False, 'error': str(exc)}, status=400)
            return

        if path == '/api/run/cancel':
            self._send_json({'ok': RUN_MGR.cancel()})
            return

        if path == '/api/rebuild':
            try:
                import sys
                r = subprocess.run(
                    [sys.executable, str(ROOT / 'gui' / 'build_html.py')],
                    capture_output=True, text=True, timeout=60, cwd=str(ROOT),
                )
                if r.returncode == 0:
                    self._send_json({'ok': True, 'msg': r.stdout.strip()})
                else:
                    self._send_json({'ok': False, 'error': (r.stderr or r.stdout).strip()}, status=500)
            except Exception as exc:
                self._send_json({'ok': False, 'error': str(exc)}, status=500)
            return

    def do_OPTIONS(self):
        if not self._origin_allowed():
            self._send_json({'ok': False, 'error': 'Origin is not allowed'}, status=403)
            return
        self.send_response(204)
        origin = self.headers.get('Origin', '').rstrip('/')
        if origin:
            self.send_header('Access-Control-Allow-Origin', origin)
            self.send_header('Vary', 'Origin')
        self.send_header('Access-Control-Allow-Methods', 'GET, POST, OPTIONS')
        self.send_header('Access-Control-Allow-Headers', 'Authorization, Content-Type')
        self.end_headers()


if __name__ == '__main__':
    validate_server_config()
    # The dashboard exposes local config-write and process-launch endpoints.
    # Keep the default listener local unless deployment explicitly adds its own
    # authenticated front end.
    server = ThreadingHTTPServer((GUI_HOST, GUI_PORT), Handler)
    print(f'Server running at http://{GUI_HOST}:{GUI_PORT}/gui/', flush=True)

    def _log_startup_julia_check():
        ok, msg = check_julia()
        print(f"Julia check: {'OK' if ok else 'FAIL'} {msg}", flush=True)

    threading.Thread(target=_log_startup_julia_check, daemon=True).start()
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        server.server_close()
