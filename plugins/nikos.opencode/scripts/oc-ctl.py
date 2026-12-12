#!/usr/bin/env python3
"""
oc-ctl.py — Backend CLI for the Velocity `nikos.opencode` Quickshell plugin.

Reads OpenCode V2 configuration, installed skills, and SQLite telemetry
(read-only) to emit a single JSON snapshot for the top-bar popup, and performs
atomic toggles against ~/.config/opencode/opencode.jsonc (the sole writable
local override file; Nix-managed opencode.json is never touched).

Commands:
  status [--days 1|7|30|0]
  toggle-mcp <name> <on|off> [--days 1|7|30|0]
  toggle-skill <id> <on|off> [--days 1|7|30|0]
"""

# ============================================================
# SECTION: Imports & Constants
# ============================================================

from __future__ import annotations

import argparse
import contextlib
import datetime
import fcntl
import fnmatch
import hashlib
import json
import math
import os
import re
import shutil
import sqlite3
import sys
import tempfile
import time
from collections.abc import Iterator
from pathlib import Path
from typing import Any

SAFE_ID_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$")
MCP_EXEC_RE = re.compile(
    r"""\btools(?:\.([A-Za-z0-9_-]+)|\[\s*['"]([A-Za-z0-9_-]+)['"]\s*\])"""
)
BUILTIN_SKILLS: tuple[tuple[str, str, str], ...] = (
    ("opencode", "OpenCode", "Built-in OpenCode docs & troubleshooting skill."),
    ("report", "Report", "Built-in OpenCode bug report skill."),
    ("browser", "Browser", "Built-in browser automation skill."),
)
# Only count a session as busy if its time_busy timestamp is recent, so a
# crashed process cannot pin the bar indicator active forever.
BUSY_STALE_MS = 15 * 60 * 1000


# ============================================================
# SECTION: Paths & JSONC Helpers
# ============================================================


def get_paths() -> tuple[Path, Path, Path, Path, list[tuple[str, Path]]]:
    """Return (config_dir, base_json, local_jsonc, db_path, skill_roots)."""
    home = Path.home()
    config_dir = Path(
        os.environ.get("OPENCODE_CONFIG_DIR") or (home / ".config" / "opencode")
    )
    db_path = Path(
        os.environ.get("OPENCODE_DB_PATH")
        or (home / ".local" / "share" / "opencode" / "opencode.db")
    )
    skill_roots = [
        ("opencode", config_dir / "skills"),
        ("claude", home / ".claude" / "skills"),
        ("agents", home / ".agents" / "skills"),
    ]
    return config_dir, config_dir / "opencode.json", config_dir / "opencode.jsonc", db_path, skill_roots


def strip_jsonc(text: str) -> str:
    """Strip // and /* */ comments and trailing commas outside JSON strings."""
    out: list[str] = []
    i = 0
    n = len(text)
    in_string = False

    while i < n:
        ch = text[i]
        if in_string:
            out.append(ch)
            if ch == "\\" and i + 1 < n:
                out.append(text[i + 1])
                i += 2
                continue
            if ch == '"':
                in_string = False
            i += 1
            continue

        if ch == '"':
            in_string = True
            out.append(ch)
            i += 1
            continue

        nxt = text[i + 1] if i + 1 < n else ""
        if ch == "/" and nxt == "/":
            i += 2
            while i < n and text[i] != "\n":
                i += 1
            continue
        if ch == "/" and nxt == "*":
            i += 2
            while i + 1 < n and not (text[i] == "*" and text[i + 1] == "/"):
                i += 1
            i += 2
            continue

        out.append(ch)
        i += 1

    # Remove trailing commas before } or ] outside strings.
    cleaned = "".join(out)
    result: list[str] = []
    in_string = False
    i = 0
    n = len(cleaned)
    while i < n:
        ch = cleaned[i]
        if in_string:
            result.append(ch)
            if ch == "\\" and i + 1 < n:
                result.append(cleaned[i + 1])
                i += 2
                continue
            if ch == '"':
                in_string = False
            i += 1
            continue
        if ch == '"':
            in_string = True
            result.append(ch)
            i += 1
            continue
        if ch == ",":
            j = i + 1
            while j < n and cleaned[j] in " \t\r\n":
                j += 1
            if j < n and cleaned[j] in "}]":
                i += 1
                continue
        result.append(ch)
        i += 1
    return "".join(result)


def load_jsonc_file(path: Path) -> dict[str, Any]:
    """Read a JSON/JSONC file into a dict; return {} if missing."""
    if not path.exists():
        return {}
    raw = path.read_text(encoding="utf-8")
    if not raw.strip():
        return {}
    data = json.loads(strip_jsonc(raw))
    if not isinstance(data, dict):
        raise ValueError(f"{path} root must be a JSON object")
    return data


@contextlib.contextmanager
def local_config_lock(path: Path) -> Iterator[None]:
    """Serialize read-modify-write toggles without dropping files in config dir."""
    runtime_dir = Path(os.environ.get("XDG_RUNTIME_DIR") or tempfile.gettempdir())
    digest = hashlib.sha256(str(path.resolve(strict=False)).encode("utf-8")).hexdigest()[:16]
    lock_path = runtime_dir / f"opencode-ctl-{digest}.lock"
    fd = os.open(str(lock_path), os.O_CREAT | os.O_RDWR, 0o600)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX)
        yield
    finally:
        try:
            fcntl.flock(fd, fcntl.LOCK_UN)
        finally:
            os.close(fd)


def atomic_write_json(path: Path, data: dict[str, Any]) -> None:
    """Atomically write JSON to path, keeping a one-time backup before first write."""
    if path.is_symlink():
        target = str(path.resolve(strict=False))
        if target.startswith("/nix/store/"):
            raise ValueError(f"refusing to overwrite Nix-store symlink: {path} -> {target}")

    path.parent.mkdir(parents=True, exist_ok=True)
    backup = path.with_name(path.name + ".bak-before-plugin")
    if path.exists() and not backup.exists():
        shutil.copy2(path, backup)

    payload = json.dumps(data, indent=2, ensure_ascii=False) + "\n"
    fd, tmp_name = tempfile.mkstemp(prefix=".opencode-ctl-", suffix=".tmp", dir=str(path.parent))
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            fh.write(payload)
            fh.flush()
            os.fsync(fh.fileno())
        os.replace(tmp_name, path)
    except Exception:
        try:
            os.unlink(tmp_name)
        except OSError:
            pass
        raise


# ============================================================
# SECTION: Config Normalization Helpers (V2 + V1 Fallback)
# ============================================================


def extract_mcp_servers(cfg: dict[str, Any]) -> dict[str, dict[str, Any]]:
    """Extract mcp.servers map (supporting V2 mcp.servers and V1 mcp.<name>)."""
    mcp = cfg.get("mcp")
    if not isinstance(mcp, dict):
        return {}
    servers = mcp.get("servers")
    if isinstance(servers, dict):
        return {k: v for k, v in servers.items() if isinstance(v, dict)}
    # Fallback for V1 shape where servers sit directly under mcp.<name>
    out: dict[str, dict[str, Any]] = {}
    for k, v in mcp.items():
        if isinstance(v, dict) and ("type" in v or "command" in v or "url" in v):
            entry = dict(v)
            if "enabled" in entry:
                enabled_val = entry.pop("enabled")
                if "disabled" not in entry:
                    entry["disabled"] = not bool(enabled_val)
            out[k] = entry
    return out


def extract_permissions(cfg: dict[str, Any]) -> list[dict[str, str]]:
    """Return normalized V2 permissions array [{action, resource, effect}]."""
    perms = cfg.get("permissions")
    if not isinstance(perms, list):
        return []
    out: list[dict[str, str]] = []
    for item in perms:
        if (
            isinstance(item, dict)
            and isinstance(item.get("action"), str)
            and isinstance(item.get("resource"), str)
            and isinstance(item.get("effect"), str)
        ):
            out.append(
                {
                    "action": item["action"],
                    "resource": item["resource"],
                    "effect": item["effect"],
                }
            )
    return out


def eval_skill_effect(rules: list[dict[str, str]], skill_id: str) -> str:
    """Evaluate OpenCode's last-match-wins permission rules for a skill ID."""
    effect = "allow"
    for rule in rules:
        act = rule["action"]
        res = rule["resource"]
        if fnmatch.fnmatchcase("skill", act) and fnmatch.fnmatchcase(skill_id, res):
            effect = rule["effect"]
    return effect


# ============================================================
# SECTION: Skill Frontmatter Scanner
# ============================================================


def parse_frontmatter(text: str) -> dict[str, Any]:
    """Parse minimal YAML frontmatter (name, description, disable-model-invocation)."""
    if not text.startswith("---"):
        return {}
    lines = text.splitlines()
    end_idx = None
    for idx in range(1, len(lines)):
        if lines[idx].strip() == "---":
            end_idx = idx
            break
    if end_idx is None:
        return {}

    meta: dict[str, Any] = {}
    i = 1
    while i < end_idx:
        line = lines[i]
        m = re.match(r"^([A-Za-z0-9_-]+)\s*:\s*(.*)$", line)
        if not m:
            i += 1
            continue
        key = m.group(1).strip()
        val = m.group(2).strip()

        # Handle block scalars (> | >- |-)
        if val in (">", "|", ">-", "|-", ">+", "|+"):
            block_lines: list[str] = []
            i += 1
            while i < end_idx:
                nxt = lines[i]
                if nxt == "" or nxt.startswith(" ") or nxt.startswith("\t"):
                    block_lines.append(nxt.strip())
                    i += 1
                else:
                    break
            joiner = " " if val.startswith(">") else "\n"
            meta[key] = joiner.join(part for part in block_lines if part).strip()
            continue

        # Strip matching single/double quotes
        if len(val) >= 2 and val[0] == val[-1] and val[0] in ("'", '"'):
            val = val[1:-1]
        elif val.lower() == "true":
            meta[key] = True
            i += 1
            continue
        elif val.lower() == "false":
            meta[key] = False
            i += 1
            continue

        meta[key] = val
        i += 1
    return meta


def estimate_skill_prompt_chars(skill_id: str, name: str, description: str) -> int:
    """Approximate the XML block injected into <available_skills>."""
    block = (
        f"  <skill>\n"
        f"    <id>{skill_id}</id>\n"
        f"    <name>{name}</name>\n"
        f"    <description>{description}</description>\n"
        f"  </skill>\n"
    )
    return len(block)


def discover_skills(
    skill_roots: list[tuple[str, Path]],
    merged_rules: list[dict[str, str]],
    skill_usage: dict[str, tuple[int, int]],
) -> list[dict[str, Any]]:
    """Discover all global skills matching OpenCode's discovery precedence."""
    seen: set[str] = set()
    skills: list[dict[str, Any]] = []

    for origin, root in skill_roots:
        if not root.is_dir():
            continue
        for entry in sorted(root.iterdir(), key=lambda p: p.name.lower()):
            if entry.name.startswith("."):
                continue
            try:
                if not entry.is_dir():
                    continue
                skill_md = entry / "SKILL.md"
                if not skill_md.is_file():
                    continue
                raw = skill_md.read_text(encoding="utf-8", errors="replace")
            except OSError:
                continue

            meta = parse_frontmatter(raw)
            skill_id = entry.name
            if skill_id in seen:
                continue
            seen.add(skill_id)

            real_md = str(skill_md.resolve())
            agents_dir = str((Path.home() / ".agents" / "skills").resolve())
            if real_md.startswith("/nix/store/"):
                source = "nix"
            elif real_md.startswith(agents_dir + os.sep):
                source = "agents"
            else:
                source = origin
            name = str(meta.get("name") or skill_id)
            description = str(meta.get("description") or "").strip()
            manual_only = bool(meta.get("disable-model-invocation") is True)
            denied = eval_skill_effect(merged_rules, skill_id) == "deny"
            auto_injected = (not denied) and (not manual_only)

            chars = estimate_skill_prompt_chars(skill_id, name, description) if auto_injected else 0
            tokens = math.ceil(chars / 4) if chars > 0 else 0
            calls, last_used = skill_usage.get(skill_id, (0, 0))

            skills.append(
                {
                    "id": skill_id,
                    "name": name,
                    "description": description,
                    "source": source,
                    "enabled": not denied,
                    "denied": denied,
                    "manualOnly": manual_only,
                    "autoInjected": auto_injected,
                    "chars": chars,
                    "tokens": tokens,
                    "calls": calls,
                    "lastUsed": last_used,
                }
            )

    for skill_id, name, desc in BUILTIN_SKILLS:
        if skill_id in seen:
            continue
        denied = eval_skill_effect(merged_rules, skill_id) == "deny"
        auto_injected = not denied
        chars = estimate_skill_prompt_chars(skill_id, name, desc) if auto_injected else 0
        tokens = math.ceil(chars / 4) if chars > 0 else 0
        calls, last_used = skill_usage.get(skill_id, (0, 0))
        skills.append(
            {
                "id": skill_id,
                "name": name,
                "description": desc,
                "source": "builtin",
                "enabled": not denied,
                "denied": denied,
                "manualOnly": False,
                "autoInjected": auto_injected,
                "chars": chars,
                "tokens": tokens,
                "calls": calls,
                "lastUsed": last_used,
            }
        )

    # Sort: auto-injected first, then manual-only, then denied; within group by calls desc then id.
    def sort_key(item: dict[str, Any]) -> tuple[int, int, str]:
        tier = 0 if item["autoInjected"] else (1 if item["manualOnly"] and not item["denied"] else 2)
        return (tier, -item["calls"], item["id"].lower())

    skills.sort(key=sort_key)
    return skills


# ============================================================
# SECTION: SQLite Telemetry Reader (Read-Only)
# ============================================================


def query_telemetry(
    db_path: Path, days: int
) -> tuple[dict[str, Any], dict[str, tuple[int, int]], dict[str, tuple[int, int]], int]:
    """Read usage stats, per-skill counts, per-MCP counts, and busy session count."""
    empty_usage: dict[str, Any] = {
        "sessions": 0,
        "subagents": 0,
        "prompts": 0,
        "steps": 0,
        "activeDays": 0,
        "tokens": {
            "input": 0,
            "output": 0,
            "reasoning": 0,
            "cacheRead": 0,
            "cacheWrite": 0,
            "total": 0,
        },
        "cacheHitPct": 0.0,
        "cost": 0.0,
        "models": [],
        "daily": [],
    }
    if not db_path.is_file():
        return empty_usage, {}, {}, 0

    now_dt = datetime.datetime.now()
    today_midnight = now_dt.replace(hour=0, minute=0, second=0, microsecond=0)
    now_ms = int(time.time() * 1000)

    if days <= 0:
        since_ms = 0
    else:
        since_dt = today_midnight - datetime.timedelta(days=days - 1)
        since_ms = int(since_dt.timestamp() * 1000)

    # Always compute a 7-day daily activity sparkline regardless of selected window.
    daily_dates = [
        (today_midnight - datetime.timedelta(days=offset)).strftime("%Y-%m-%d")
        for offset in range(6, -1, -1)
    ]
    daily_since_ms = int((today_midnight - datetime.timedelta(days=6)).timestamp() * 1000)

    con: sqlite3.Connection | None = None
    try:
        con = sqlite3.connect(f"file:{db_path}?mode=ro", uri=True, timeout=2.0)
        cur = con.cursor()

        # Sessions / subagents in window
        sess_row = cur.execute(
            """
            SELECT
                COALESCE(SUM(CASE WHEN parent_id IS NULL THEN 1 ELSE 0 END), 0),
                COALESCE(SUM(CASE WHEN parent_id IS NOT NULL THEN 1 ELSE 0 END), 0)
            FROM session_v2
            WHERE time_created >= ?
            """,
            (since_ms,),
        ).fetchone()
        sessions = int(sess_row[0] or 0) if sess_row else 0
        subagents = int(sess_row[1] or 0) if sess_row else 0

        # Busy sessions right now (bounded by staleness on time_updated so
        # long active sessions stay lit while crashed processes expire)
        busy_row = cur.execute(
            """
            SELECT COUNT(*)
            FROM session_v2
            WHERE time_busy IS NOT NULL
              AND time_updated >= ?
              AND (time_idle IS NULL OR time_busy > time_idle)
            """,
            (now_ms - BUSY_STALE_MS,),
        ).fetchone()
        busy_sessions = int(busy_row[0] or 0) if busy_row else 0

        # User prompts in window
        prompt_row = cur.execute(
            """
            SELECT COUNT(*)
            FROM session_message
            WHERE type = 'user' AND time_created >= ?
            """,
            (since_ms,),
        ).fetchone()
        prompts = int(prompt_row[0] or 0) if prompt_row else 0

        # Active days in window
        active_days_row = cur.execute(
            """
            SELECT COUNT(DISTINCT date(time_created / 1000, 'unixepoch', 'localtime'))
            FROM session_message
            WHERE type = 'assistant' AND time_created >= ?
            """,
            (since_ms,),
        ).fetchone()
        active_days = int(active_days_row[0] or 0) if active_days_row else 0

        # Per-model breakdown + totals in window
        model_rows = cur.execute(
            """
            SELECT
                COALESCE(json_extract(data, '$.model.providerID'), 'unknown') AS prov,
                COALESCE(json_extract(data, '$.model.id'), 'unknown') AS mid,
                COUNT(*) AS steps,
                COALESCE(SUM(json_extract(data, '$.tokens.input')), 0) AS inp,
                COALESCE(SUM(json_extract(data, '$.tokens.output')), 0) AS outp,
                COALESCE(SUM(json_extract(data, '$.tokens.reasoning')), 0) AS reas,
                COALESCE(SUM(json_extract(data, '$.tokens.cache.read')), 0) AS cread,
                COALESCE(SUM(json_extract(data, '$.tokens.cache.write')), 0) AS cwrite,
                COALESCE(SUM(json_extract(data, '$.cost')), 0.0) AS cost
            FROM session_message
            WHERE type = 'assistant' AND time_created >= ?
            GROUP BY prov, mid
            ORDER BY steps DESC
            """,
            (since_ms,),
        ).fetchall()

        models: list[dict[str, Any]] = []
        tot_steps = 0
        tot_in = 0
        tot_out = 0
        tot_reas = 0
        tot_cread = 0
        tot_cwrite = 0
        tot_cost = 0.0

        for prov, mid, steps, inp, outp, reas, cread, cwrite, cost in model_rows:
            steps_i = int(steps or 0)
            inp_i = int(inp or 0)
            outp_i = int(outp or 0)
            reas_i = int(reas or 0)
            cread_i = int(cread or 0)
            cwrite_i = int(cwrite or 0)
            cost_f = float(cost or 0.0)

            tot_steps += steps_i
            tot_in += inp_i
            tot_out += outp_i
            tot_reas += reas_i
            tot_cread += cread_i
            tot_cwrite += cwrite_i
            tot_cost += cost_f

            models.append(
                {
                    "provider": str(prov),
                    "id": str(mid),
                    "steps": steps_i,
                    "input": inp_i,
                    "output": outp_i,
                    "reasoning": reas_i,
                    "cacheRead": cread_i,
                    "cacheWrite": cwrite_i,
                    "cost": round(cost_f, 4),
                }
            )

        # Last 7 calendar days activity sparkline
        daily_map: dict[str, tuple[int, int]] = {}
        for day_str, d_steps, d_toks in cur.execute(
            """
            SELECT
                date(time_created / 1000, 'unixepoch', 'localtime') AS d,
                COUNT(*) AS steps,
                COALESCE(
                    SUM(
                        COALESCE(json_extract(data, '$.tokens.input'), 0)
                        + COALESCE(json_extract(data, '$.tokens.output'), 0)
                        + COALESCE(json_extract(data, '$.tokens.reasoning'), 0)
                    ),
                    0
                ) AS toks
            FROM session_message
            WHERE type = 'assistant' AND time_created >= ?
            GROUP BY d
            """,
            (daily_since_ms,),
        ).fetchall():
            if day_str:
                daily_map[str(day_str)] = (int(d_steps or 0), int(d_toks or 0))

        daily = [
            {
                "date": d,
                "steps": daily_map.get(d, (0, 0))[0],
                "tokens": daily_map.get(d, (0, 0))[1],
            }
            for d in daily_dates
        ]

        # All-time per-skill invocations (helps identify unused skills)
        skill_usage: dict[str, tuple[int, int]] = {}
        for sid, cnt, last_ms in cur.execute(
            """
            SELECT
                json_extract(data, '$.state.input.id') AS sid,
                COUNT(*) AS cnt,
                MAX(time_created) AS last_ms
            FROM session_part
            WHERE type = 'tool' AND json_extract(data, '$.name') = 'skill'
            GROUP BY sid
            """
        ).fetchall():
            if sid:
                skill_usage[str(sid)] = (int(cnt or 0), int((last_ms or 0) // 1000))

        # All-time per-MCP-server calls via Code Mode execute tool
        mcp_usage: dict[str, tuple[int, int]] = {}
        for code_str, created_ms in cur.execute(
            """
            SELECT
                json_extract(data, '$.state.input.code'),
                time_created
            FROM session_part
            WHERE type = 'tool' AND json_extract(data, '$.name') = 'execute'
            """
        ).fetchall():
            if not isinstance(code_str, str):
                continue
            ts_sec = int((created_ms or 0) // 1000)
            namespaces = {
                m.group(1) or m.group(2) for m in MCP_EXEC_RE.finditer(code_str)
            }
            for ns in namespaces:
                if not ns or ns == "opencode":
                    continue
                prev_cnt, prev_ts = mcp_usage.get(ns, (0, 0))
                mcp_usage[ns] = (prev_cnt + 1, max(prev_ts, ts_sec))

        cache_denom = tot_in + tot_cread
        cache_hit_pct = round((tot_cread / cache_denom) * 100.0, 1) if cache_denom > 0 else 0.0

        usage = {
            "sessions": sessions,
            "subagents": subagents,
            "prompts": prompts,
            "steps": tot_steps,
            "activeDays": active_days,
            "tokens": {
                "input": tot_in,
                "output": tot_out,
                "reasoning": tot_reas,
                "cacheRead": tot_cread,
                "cacheWrite": tot_cwrite,
                "total": tot_in + tot_out + tot_reas,
            },
            "cacheHitPct": cache_hit_pct,
            "cost": round(tot_cost, 4),
            "models": models,
            "daily": daily,
        }
        return usage, skill_usage, mcp_usage, busy_sessions
    except sqlite3.Error:
        # Degrade gracefully on transient WAL lock/recovery or schema mismatch so
        # MCP and skill controls remain usable even if telemetry cannot be read.
        return empty_usage, {}, {}, 0
    finally:
        if con is not None:
            con.close()


# ============================================================
# SECTION: Snapshot Assembly & Toggle Mutations
# ============================================================


def format_command_preview(entry: dict[str, Any]) -> str:
    """Build a short human-readable preview for an MCP server entry."""
    cmd = entry.get("command")
    if isinstance(cmd, list) and cmd:
        parts = [os.path.basename(str(cmd[0]))] + [str(a) for a in cmd[1:]]
        return " ".join(parts)
    url = entry.get("url")
    if isinstance(url, str) and url:
        return url
    return str(entry.get("type") or "local")


def build_status(days: int) -> dict[str, Any]:
    """Collect config, skills, MCP servers, and usage into one snapshot."""
    _, base_path, local_path, db_path, skill_roots = get_paths()
    base_cfg = load_jsonc_file(base_path)
    local_cfg = load_jsonc_file(local_path)

    base_mcp = extract_mcp_servers(base_cfg)
    local_mcp = extract_mcp_servers(local_cfg)
    merged_rules = extract_permissions(base_cfg) + extract_permissions(local_cfg)

    usage, skill_usage, mcp_usage, busy_sessions = query_telemetry(db_path, days)

    # Merge MCP servers (local entry replaces baseline entry, matching OpenCode V2)
    all_mcp_names = sorted(set(base_mcp.keys()) | set(local_mcp.keys()))
    mcp_list: list[dict[str, Any]] = []
    for name in all_mcp_names:
        b_entry = base_mcp.get(name)
        l_entry = local_mcp.get(name)
        eff = l_entry if l_entry is not None else (b_entry or {})
        enabled = not bool(eff.get("disabled", False))
        baseline_enabled = (not bool(b_entry.get("disabled", False))) if b_entry is not None else None
        overridden = l_entry is not None
        calls, last_used = mcp_usage.get(name, (0, 0))
        mcp_list.append(
            {
                "name": name,
                "enabled": enabled,
                "baselineEnabled": baseline_enabled,
                "overridden": overridden,
                "type": str(eff.get("type") or "local"),
                "command": format_command_preview(eff),
                "calls": calls,
                "lastUsed": last_used,
            }
        )

    skills = discover_skills(skill_roots, merged_rules, skill_usage)

    skills_active = sum(1 for s in skills if s["autoInjected"])
    skills_manual = sum(1 for s in skills if s["manualOnly"] and not s["denied"])
    skills_denied = sum(1 for s in skills if s["denied"])
    skill_prompt_chars = sum(s["chars"] for s in skills)
    skill_prompt_tokens = sum(s["tokens"] for s in skills)

    return {
        "ok": True,
        "ts": int(time.time()),
        "days": days,
        "busySessions": busy_sessions,
        "summary": {
            "mcpEnabled": sum(1 for m in mcp_list if m["enabled"]),
            "mcpTotal": len(mcp_list),
            "skillsActive": skills_active,
            "skillsManual": skills_manual,
            "skillsDenied": skills_denied,
            "skillsTotal": len(skills),
            "skillPromptChars": skill_prompt_chars,
            "skillPromptTokens": skill_prompt_tokens,
        },
        "usage": usage,
        "mcp": mcp_list,
        "skills": skills,
    }


def _mcp_entries_equivalent(a: dict[str, Any], b: dict[str, Any]) -> bool:
    """Return True if two MCP server entries match (treating missing disabled as False)."""
    a_rest = {k: v for k, v in a.items() if k != "disabled"}
    b_rest = {k: v for k, v in b.items() if k != "disabled"}
    return a_rest == b_rest and bool(a.get("disabled", False)) == bool(b.get("disabled", False))


def toggle_mcp(name: str, state: str, days: int) -> dict[str, Any]:
    """Toggle an MCP server in ~/.config/opencode/opencode.jsonc atomically."""
    if not SAFE_ID_RE.match(name):
        raise ValueError(f"invalid MCP server name: {name!r}")
    if state not in ("on", "off"):
        raise ValueError(f"invalid state: {state!r}")

    _, base_path, local_path, _, _ = get_paths()
    with local_config_lock(local_path):
        base_cfg = load_jsonc_file(base_path)
        local_cfg = load_jsonc_file(local_path)

        base_mcp = extract_mcp_servers(base_cfg)
        local_mcp = extract_mcp_servers(local_cfg)

        if name not in base_mcp and name not in local_mcp:
            raise ValueError(f"unknown MCP server: {name!r}")

        target_disabled = state == "off"
        base_entry = base_mcp.get(name)

        if "$schema" not in local_cfg:
            local_cfg["$schema"] = "https://opencode.ai/config.json"

        mcp_section = local_cfg.get("mcp")
        if not isinstance(mcp_section, dict):
            mcp_section = {}
        servers = mcp_section.get("servers")
        if not isinstance(servers, dict):
            servers = {}

        candidate = dict(local_mcp.get(name) or base_entry or {})
        candidate.pop("enabled", None)
        candidate["disabled"] = target_disabled

        if base_entry is not None and _mcp_entries_equivalent(candidate, base_entry):
            # Identical to Nix baseline across all fields — drop redundant local override.
            servers.pop(name, None)
        else:
            servers[name] = candidate

        if servers:
            mcp_section["servers"] = servers
            local_cfg["mcp"] = mcp_section
        else:
            mcp_section.pop("servers", None)
            if mcp_section:
                local_cfg["mcp"] = mcp_section
            else:
                local_cfg.pop("mcp", None)

        atomic_write_json(local_path, local_cfg)
    return build_status(days)


def toggle_skill(skill_id: str, state: str, days: int) -> dict[str, Any]:
    """Toggle a skill via permissions in ~/.config/opencode/opencode.jsonc."""
    if not SAFE_ID_RE.match(skill_id):
        raise ValueError(f"invalid skill id: {skill_id!r}")
    if state not in ("on", "off"):
        raise ValueError(f"invalid state: {state!r}")

    _, base_path, local_path, _, _ = get_paths()
    with local_config_lock(local_path):
        base_cfg = load_jsonc_file(base_path)
        local_cfg = load_jsonc_file(local_path)

        if "$schema" not in local_cfg:
            local_cfg["$schema"] = "https://opencode.ai/config.json"

        existing = local_cfg.get("permissions")
        perms: list[Any] = list(existing) if isinstance(existing, list) else []

        # Remove prior per-skill overrides for this exact skill ID.
        perms = [
            rule
            for rule in perms
            if not (
                isinstance(rule, dict)
                and rule.get("action") == "skill"
                and rule.get("resource") == skill_id
            )
        ]

        if state == "off":
            perms.append({"action": "skill", "resource": skill_id, "effect": "deny"})
        else:
            # Only add an explicit allow if the Nix baseline denied this skill.
            if eval_skill_effect(extract_permissions(base_cfg), skill_id) == "deny":
                perms.append({"action": "skill", "resource": skill_id, "effect": "allow"})

        if perms:
            local_cfg["permissions"] = perms
        else:
            local_cfg.pop("permissions", None)

        atomic_write_json(local_path, local_cfg)
    return build_status(days)


# ============================================================
# SECTION: CLI Entrypoint
# ============================================================


def parse_args(argv: list[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(prog="oc-ctl.py")
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_status = sub.add_parser("status")
    p_status.add_argument("--days", type=int, default=7, choices=(0, 1, 7, 30))

    p_mcp = sub.add_parser("toggle-mcp")
    p_mcp.add_argument("name")
    p_mcp.add_argument("state", choices=("on", "off"))
    p_mcp.add_argument("--days", type=int, default=7, choices=(0, 1, 7, 30))

    p_skill = sub.add_parser("toggle-skill")
    p_skill.add_argument("skill_id")
    p_skill.add_argument("state", choices=("on", "off"))
    p_skill.add_argument("--days", type=int, default=7, choices=(0, 1, 7, 30))

    return parser.parse_args(argv)


def main(argv: list[str]) -> int:
    try:
        args = parse_args(argv)
        if args.cmd == "status":
            result = build_status(args.days)
        elif args.cmd == "toggle-mcp":
            result = toggle_mcp(args.name, args.state, args.days)
        elif args.cmd == "toggle-skill":
            result = toggle_skill(args.skill_id, args.state, args.days)
        else:
            raise ValueError(f"unsupported command: {args.cmd}")
        print(json.dumps(result, ensure_ascii=False))
        return 0
    except Exception as exc:
        print(json.dumps({"ok": False, "error": str(exc)}, ensure_ascii=False))
        return 1


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
