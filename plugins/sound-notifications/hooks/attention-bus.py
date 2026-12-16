#!/usr/bin/env python3
"""
Local hook handler for Antigravity side notifications, sounds, and [ORCH] 🧹 beacon:
  - clear    (PreInvocation)            : remove banner on user turn + inject [ORCH] 🧹 compact beacon (>=300K)
  - ask      (PreToolUse ask_question)  : send WAIT side banner + sound
  - artifact (PreToolUse write/edit)    : send PROCEED side banner + sound if RequestFeedback=true
  - stop     (Stop)                     : send WAIT/ERR/DONE side banner + sound
"""

from __future__ import annotations

import argparse
import fcntl
import json
import os
import re
import shutil
import sqlite3
import subprocess
import sys
import time
from contextlib import contextmanager
from typing import Any

APP_DATA = os.path.expanduser(
    os.environ.get("ANTIGRAVITY_APP_DATA_DIR") or "~/.gemini/antigravity"
)
DB_PATH = os.path.join(APP_DATA, "conversation_summaries.db")
ANN_DIR = os.path.join(APP_DATA, "annotations")
DEDUP_PATH = os.environ.get("AGY_ALERT_DEDUP_PATH") or "/tmp/agy-last-alert.json"
DEDUP_LOCK = f"{DEDUP_PATH}.lock"
LOG_FILE = "/tmp/agy-attention-hook.log"

AGY_BUNDLE_ID = "com.google.antigravity"
SOUNDS_WAIT = [
    "/System/Library/Sounds/Funk.aiff",
    "/System/Library/Sounds/Glass.aiff",
    "/System/Library/Sounds/Ping.aiff",
]
SOUNDS_ERR = [
    "/System/Library/Sounds/Basso.aiff",
    "/System/Library/Sounds/Funk.aiff",
]
SOUNDS_DONE = [
    "/System/Library/Sounds/Glass.aiff",
    "/System/Library/Sounds/Funk.aiff",
]

BELL_RE = re.compile(r"^(?:🔔(?:\(\d+\))?\s*)+")
CLEAN_BADGE = "🧹"
CLEAN_RE = re.compile(r"^(?:🧹\s*)+")
CLEAN_TRAIL_RE = re.compile(r"(?:\s*🧹)+$")
ALL_BADGES_RE = re.compile(r"^(?:(?:🔔(?:\(\d+\))?|🧹)\s*)+")
TITLE_PBTXT_RE = re.compile(r'title:\s*"((?:[^"\\]|\\.)*)"')

CONTEXT_WARN_TOKENS = int(os.environ.get("AGY_COMPACT_WARN_TOKENS") or 300_000)
CONTEXT_HIGH_TOKENS = int(os.environ.get("AGY_COMPACT_HIGH_TOKENS") or 400_000)
CONTEXT_CLEAR_TOKENS = int(os.environ.get("AGY_COMPACT_CLEAR_TOKENS") or 200_000)
ORCH_TITLE_RE = re.compile(r"(?:\borch\b|оркестр)", re.IGNORECASE)
DEFAULT_BEACON_PATH = "/tmp/agy-compact-beacon.json"


def log_event(action: str, detail: str = "") -> None:
    try:
        ts = time.strftime("%Y-%m-%d %H:%M:%S")
        clean = detail.replace("\r", " ").replace("\n", " ")[:240]
        with open(LOG_FILE, "a", encoding="utf-8") as fh:
            fh.write(f"{ts} | {action} | {clean}\n")
    except Exception:
        pass


def strip_bell(title: str) -> str:
    return BELL_RE.sub("", title or "").strip()


def strip_all_badges(title: str) -> str:
    s = ALL_BADGES_RE.sub("", title or "").strip()
    return CLEAN_TRAIL_RE.sub("", s).strip()


def parse_title_badges(title: str | None) -> tuple[bool, bool]:
    t = (title or "").strip()
    has_bell = bool(BELL_RE.match(t))
    rest = BELL_RE.sub("", t).strip()
    has_clean = bool(CLEAN_TRAIL_RE.search(rest) or CLEAN_RE.match(rest))
    return has_bell, has_clean


def clean_human_text(text: str, max_len: int = 130) -> str:
    if not text:
        return ""
    s = text
    s = re.sub(r"\[([^\]]+)\]\([^)]+\)", r"\1", s)
    s = re.sub(r"```[\w-]*", " ", s)
    s = s.replace("**", "").replace("__", "").replace("`", "")
    s = re.sub(r"(?m)^\s{0,3}(?:#{1,6}|>|[-*•]|\d+[.)])\s+", "", s)
    s = re.sub(r"\s+", " ", s).strip()
    if len(s) <= max_len:
        return s
    cut = s[: max_len - 1]
    sp = cut.rfind(" ")
    if sp > int(max_len * 0.55):
        cut = cut[:sp]
    return cut.rstrip(" ,;:-") + "…"


def extract_done_summary(raw_text: str) -> str:
    if not raw_text:
        return "Готово"
    sc_match = re.search(r"(?im)^SC\s*\[[^\]]+\]:\s*(.+)$", raw_text)
    if sc_match:
        return clean_human_text(sc_match.group(1), 90) or "Готово"
    paragraphs = [p.strip() for p in re.split(r"\n\s*\n", raw_text.strip()) if p.strip()]
    cleaned = [clean_human_text(p, 90) for p in paragraphs]
    cleaned = [c for c in cleaned if c]
    if not cleaned:
        return "Готово"
    for idx, c in enumerate(cleaned):
        has_more = idx < len(cleaned) - 1
        if has_more and (c.endswith(":") or len(c) < 18):
            continue
        return c
    return cleaned[0]


def format_banner_title(prefix: str, project: str) -> str:
    return f"{prefix} {project or 'Antigravity'}"


@contextmanager
def dedup_lock():
    with open(DEDUP_LOCK, "a+", encoding="utf-8") as lock_fh:
        fcntl.flock(lock_fh.fileno(), fcntl.LOCK_EX)
        try:
            yield
        finally:
            fcntl.flock(lock_fh.fileno(), fcntl.LOCK_UN)


def load_dedup() -> dict[str, float]:
    if not os.path.exists(DEDUP_PATH):
        return {}
    try:
        with open(DEDUP_PATH, "r", encoding="utf-8") as fh:
            data = json.load(fh)
        if isinstance(data, dict):
            return {str(k): float(v) for k, v in data.items()}
    except Exception:
        pass
    return {}


def mark_alert_sent(cid: str) -> None:
    now = time.time()
    try:
        with dedup_lock():
            data = {k: v for k, v in load_dedup().items() if now - v < 300.0}
            data[cid] = now
            tmp = f"{DEDUP_PATH}.tmp.{os.getpid()}"
            with open(tmp, "w", encoding="utf-8") as fh:
                json.dump(data, fh)
            os.replace(tmp, DEDUP_PATH)
    except Exception:
        pass


def clear_alert_dedup(cid: str) -> None:
    try:
        with dedup_lock():
            data = load_dedup()
            if cid in data:
                data.pop(cid, None)
                tmp = f"{DEDUP_PATH}.tmp.{os.getpid()}"
                with open(tmp, "w", encoding="utf-8") as fh:
                    json.dump(data, fh)
                os.replace(tmp, DEDUP_PATH)
    except Exception:
        pass


def was_recent_alert(cid: str, window_sec: float = 25.0) -> bool:
    try:
        with dedup_lock():
            ts = load_dedup().get(cid, 0.0)
        return (time.time() - ts) < window_sec
    except Exception:
        return False


def read_annotation_title(cid: str) -> str | None:
    pb_path = os.path.join(ANN_DIR, f"{cid}.pbtxt")
    if not os.path.exists(pb_path):
        return None
    try:
        with open(pb_path, "r", encoding="utf-8", errors="replace") as fh:
            raw = fh.read()
        m = TITLE_PBTXT_RE.search(raw)
        if m:
            try:
                return json.loads(f'"{m.group(1)}"')
            except Exception:
                return m.group(1)
    except Exception:
        pass
    return None


def parse_project_from_uris(raw_uris: str | None) -> str:
    if not raw_uris:
        return ""
    uris: list[str] = []
    try:
        parsed = json.loads(raw_uris)
        if isinstance(parsed, list):
            uris = [str(u) for u in parsed]
    except Exception:
        uris = [raw_uris]
    if not uris or not uris[0]:
        return ""
    stripped = re.sub(r"^file://", "", uris[0]).rstrip("/")
    parts = [p for p in stripped.split("/") if p]
    return parts[-1] if parts else stripped


def get_db_row(cid: str) -> dict[str, Any] | None:
    if not cid or not os.path.exists(DB_PATH):
        return None
    try:
        conn = sqlite3.connect(f"file:{DB_PATH}?mode=ro", uri=True, timeout=1.0)
        conn.row_factory = sqlite3.Row
        row = conn.execute(
            """SELECT conversation_id, title, workspace_uris, parent_conversation_id, nesting_depth
               FROM conversation_summaries
               WHERE conversation_id = ?""",
            (cid,),
        ).fetchone()
        conn.close()
        return dict(row) if row else None
    except Exception:
        return None


def resolve_meta(cid: str) -> tuple[str, str, bool]:
    """Return (clean_title, project, is_subagent)."""
    ann_title = read_annotation_title(cid)
    row = get_db_row(cid)
    is_sub = False
    project = ""
    db_title = ""
    if row:
        parent = (row.get("parent_conversation_id") or "").strip()
        depth = int(row.get("nesting_depth") or 0)
        is_sub = bool(parent) or depth > 0
        project = parse_project_from_uris(row.get("workspace_uris"))
        db_title = str(row.get("title") or "")
    raw_title = ann_title or db_title or cid[:8]
    return strip_all_badges(raw_title) or cid[:8], project, is_sub


def resolve_transcript_path(cid: str, payload: dict[str, Any]) -> str:
    tpath = str(payload.get("transcriptPath") or "").strip()
    if tpath and os.path.exists(tpath):
        return tpath
    return os.path.join(APP_DATA, "brain", cid, ".system_generated", "logs", "transcript.jsonl")


def read_latest_context_tokens(transcript_path: str) -> int:
    if not transcript_path or not os.path.exists(transcript_path):
        return 0
    try:
        size = os.path.getsize(transcript_path)
        start = max(0, size - 65536)
        with open(transcript_path, "rb") as fh:
            fh.seek(start)
            tail = fh.read(size - start).decode("utf-8", errors="replace")
        if start > 0:
            nl = tail.find("\n")
            if nl >= 0:
                tail = tail[nl + 1 :]
        for line in reversed(tail.splitlines()):
            if not line.strip():
                continue
            try:
                obj = json.loads(line)
            except Exception:
                continue
            if not isinstance(obj, dict):
                continue
            tok = int(obj.get("input_tokens") or 0) + int(obj.get("cache_read_tokens") or 0)
            if tok > 0:
                return tok
    except Exception:
        pass
    return 0


def beacon_state_path(artifact_dir: str) -> str:
    ad = (artifact_dir or "").strip()
    if ad:
        return os.path.join(ad, "scratch", ".compact-beacon.json")
    return DEFAULT_BEACON_PATH


def load_beacon_state(path: str) -> dict[str, str]:
    if not path or not os.path.exists(path):
        return {}
    try:
        with open(path, "r", encoding="utf-8") as fh:
            data = json.load(fh)
        if isinstance(data, dict):
            return {str(k): str(v) for k, v in data.items()}
    except Exception:
        pass
    return {}


def save_beacon_state(path: str, data: dict[str, str]) -> None:
    if not path:
        return
    try:
        os.makedirs(os.path.dirname(path), exist_ok=True)
        tmp = f"{path}.tmp.{os.getpid()}"
        with open(tmp, "w", encoding="utf-8") as fh:
            json.dump(data, fh)
        os.replace(tmp, path)
    except Exception:
        pass


def evaluate_context_beacon(
    cid: str,
    title: str,
    payload: dict[str, Any],
    allow_inject: bool,
) -> str | None:
    if not ORCH_TITLE_RE.search(title):
        return None

    tokens = read_latest_context_tokens(resolve_transcript_path(cid, payload))
    state_path = beacon_state_path(str(payload.get("artifactDirectoryPath") or ""))

    if tokens >= CONTEXT_WARN_TOKENS:
        bucket = "400k" if tokens >= CONTEXT_HIGH_TOKENS else "300k"
        if allow_inject:
            state = load_beacon_state(state_path)
            if state.get(cid) != bucket:
                state[cid] = bucket
                save_beacon_state(state_path, state)
                tok_k = tokens // 1000
                log_event("compact_beacon", f"cid={cid[:8]} tokens={tokens} bucket={bucket}")
                return (
                    f"Контекст оркестратора достиг ~{tok_k}K токенов. Перед завершением этого хода: "
                    "(1) актуализируй компактную таблицу состояния .agents/orch-state.md, "
                    f"(2) добавь ' {CLEAN_BADGE}' в конец заголовка этого чата через ConversationService/UpdateConversation "
                    "(если ещё не добавлено), (3) в конце ответа напомни пользователю выполнить /compact."
                )
        return None

    if 0 < tokens < CONTEXT_CLEAR_TOKENS:
        state = load_beacon_state(state_path)
        prev_state = state.get(cid)
        ann_title = read_annotation_title(cid)
        _has_bell, has_clean = parse_title_badges(ann_title)
        if has_clean and allow_inject and prev_state != "post_compact_reload":
            state[cid] = "post_compact_reload"
            save_beacon_state(state_path, state)
            tok_k = tokens // 1000
            log_event("compact_clear_badge", f"cid={cid[:8]} tokens={tokens}")
            return (
                f"Контекст оркестратора сжат (~{tok_k}K токенов): "
                f"(1) убери ' {CLEAN_BADGE}' из конца заголовка этого чата через ConversationService/UpdateConversation, "
                "(2) перечитай dev-pipeline:orchestrator (SKILL.md) и .agents/orch-state.md перед следующим действием, "
                "чтобы оставаться чистым диспетчером."
            )
        if not has_clean and allow_inject and prev_state in ("300k", "400k", "compact_cmd"):
            state[cid] = "post_compact_reload"
            save_beacon_state(state_path, state)
            tok_k = tokens // 1000
            log_event("compact_reload", f"cid={cid[:8]} tokens={tokens}")
            return (
                f"Контекст оркестратора сжат (~{tok_k}K токенов): перечитай dev-pipeline:orchestrator (SKILL.md) "
                "и .agents/orch-state.md перед следующим действием, чтобы оставаться чистым диспетчером."
            )
        if not has_clean and cid in state and prev_state == "post_compact_reload":
            state.pop(cid, None)
            save_beacon_state(state_path, state)
            log_event("compact_clear", f"cid={cid[:8]} tokens={tokens}")
        return None

    return None


def pick_sound(candidates: list[str]) -> str | None:
    for p in candidates:
        if os.path.exists(p):
            return p
    return None


def play_sound_async(candidates: list[str]) -> None:
    if os.environ.get("AGY_NO_UI_NOTIFY") == "1":
        return
    path = pick_sound(candidates)
    if not path:
        return
    try:
        subprocess.Popen(
            ["/usr/bin/afplay", path],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            stdin=subprocess.DEVNULL,
            start_new_session=True,
        )
    except Exception:
        pass


def list_terminal_notifiers() -> list[str]:
    candidates = [
        os.path.expanduser("~/Applications/AntigravityAlerts.app/Contents/MacOS/terminal-notifier"),
        "/opt/homebrew/bin/terminal-notifier",
        "/usr/local/bin/terminal-notifier",
        shutil.which("terminal-notifier") or "",
    ]
    seen: set[str] = set()
    out: list[str] = []
    for c in candidates:
        if not c or not os.path.exists(c):
            continue
        rp = os.path.realpath(c)
        if rp not in seen:
            seen.add(rp)
            out.append(c)
    return out


def _escape_tn(text: str) -> str:
    if text and text[0] in "[({\"":
        return "\\" + text
    return text


def remove_banner(group_id: str) -> None:
    if not group_id or os.environ.get("AGY_NO_UI_NOTIFY") == "1":
        return
    for tn_bin in list_terminal_notifiers():
        try:
            subprocess.Popen(
                [tn_bin, "-remove", f"agy-{group_id}"],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                stdin=subprocess.DEVNULL,
                start_new_session=True,
            )
        except Exception:
            pass


def send_banner(title: str, subtitle: str, message: str, group_id: str = "") -> None:
    if os.environ.get("AGY_NO_UI_NOTIFY") == "1":
        return
    bins = list_terminal_notifiers()
    if not bins:
        log_event("tn_missing", title)
        return

    msg_s = clean_human_text(message, 90) or " "
    title_s = clean_human_text(title, 64) or "Antigravity"
    sub_s = clean_human_text(subtitle, 56) or ""

    for tn_bin in bins:
        # Do not trigger a silent denial on custom AntigravityAlerts.app before user authorizes it in GUI Terminal
        if "AntigravityAlerts.app" in tn_bin:
            try:
                diag = subprocess.run(
                    [tn_bin, "-diagnose"],
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.DEVNULL,
                    stdin=subprocess.DEVNULL,
                    timeout=1.0,
                )
                if diag.returncode != 0:
                    continue
            except Exception:
                continue

        cmd = [
            tn_bin,
            "-title",
            _escape_tn(title_s),
            "-message",
            _escape_tn(msg_s),
            "-activate",
            AGY_BUNDLE_ID,
        ]
        if sub_s:
            cmd.extend(["-subtitle", _escape_tn(sub_s)])
        if group_id:
            cmd.extend(["-group", f"agy-{group_id}"])

        try:
            res = subprocess.run(
                cmd,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                stdin=subprocess.DEVNULL,
                timeout=1.5,
            )
            if res.returncode == 0:
                return
            log_event("tn_try_next", f"bin={os.path.basename(os.path.dirname(os.path.dirname(os.path.dirname(tn_bin))))} rc={res.returncode}")
        except Exception as exc:
            log_event("tn_err", str(exc))


def extract_tool_args(payload: dict[str, Any]) -> dict[str, Any]:
    tc = payload.get("toolCall")
    if isinstance(tc, dict):
        tc_args = tc.get("args")
        if isinstance(tc_args, dict):
            return tc_args
        if isinstance(tc_args, str):
            try:
                parsed = json.loads(tc_args)
                if isinstance(parsed, dict):
                    return parsed
            except Exception:
                pass
    for key in ("toolInput", "tool_input", "input", "arguments", "args", "params"):
        val = payload.get(key)
        if isinstance(val, dict):
            return val
        if isinstance(val, str):
            try:
                parsed = json.loads(val)
                if isinstance(parsed, dict):
                    return parsed
            except Exception:
                pass
    return payload


def extract_ask_reason(payload: dict[str, Any]) -> str:
    args = extract_tool_args(payload)
    raw_qs = args.get("questions")
    if isinstance(raw_qs, str):
        try:
            raw_qs = json.loads(raw_qs)
        except Exception:
            raw_qs = None
    if isinstance(raw_qs, list) and raw_qs:
        first = raw_qs[0]
        if isinstance(first, dict) and first.get("question"):
            extra = f" (+{len(raw_qs) - 1})" if len(raw_qs) > 1 else ""
            return clean_human_text(str(first["question"]), 130) + extra
    return "Ожидает ответа на вопрос"


def is_proceed_artifact(payload: dict[str, Any], raw_stdin: str) -> tuple[bool, str]:
    args = extract_tool_args(payload)
    am = args.get("ArtifactMetadata")
    has_rf = False
    if isinstance(am, dict):
        has_rf = bool(am.get("RequestFeedback") is True)
    elif isinstance(am, str):
        has_rf = bool(re.search(r'RequestFeedback["\']?\s*:\s*true\b', am, re.IGNORECASE))
    elif re.search(r'"RequestFeedback"\s*:\s*true\b', raw_stdin, re.IGNORECASE):
        has_rf = True

    if not has_rf:
        return False, ""

    plan_path = str(args.get("Path") or "")
    if plan_path:
        return True, f"План ждёт Proceed ({os.path.basename(plan_path)})"
    return True, "План ждёт Proceed"


def inspect_transcript_stop(transcript_path: str) -> tuple[str, str, str]:
    """Return (first_src, kind, reason) where kind in {'WAIT', 'ERR', 'DONE', 'IGNORE'}."""
    if not transcript_path or not os.path.exists(transcript_path):
        return "", "DONE", ""

    first_src = ""
    try:
        with open(transcript_path, "r", encoding="utf-8", errors="replace") as fh:
            first_line = fh.readline()
        if "[AUTOMATED" in first_line:
            return "AUTOMATED", "IGNORE", ""
        if re.search(r'"source"\s*:\s*"USER_EXPLICIT"', first_line):
            first_src = "USER_EXPLICIT"
        elif re.search(r'"source"\s*:\s*"SYSTEM"', first_line):
            first_src = "SYSTEM"
        elif first_line:
            first_src = "OTHER"

        if first_src != "USER_EXPLICIT":
            return first_src, "IGNORE", ""
    except Exception:
        return "", "DONE", ""

    tail_text = ""
    try:
        size = os.path.getsize(transcript_path)
        start = max(0, size - 32768)
        with open(transcript_path, "rb") as fh:
            fh.seek(start)
            tail_text = fh.read(size - start).decode("utf-8", errors="replace")
        if start > 0:
            nl = tail_text.find("\n")
            if nl >= 0:
                tail_text = tail_text[nl + 1 :]
    except Exception:
        return first_src, "DONE", ""

    steps: list[dict[str, Any]] = []
    for line in tail_text.splitlines():
        if not line.strip():
            continue
        try:
            obj = json.loads(line)
            if isinstance(obj, dict):
                steps.append(obj)
        except Exception:
            pass

    if not steps:
        return first_src, "DONE", ""

    after_user: list[dict[str, Any]] = []
    for st in reversed(steps):
        if st.get("type") == "USER_INPUT":
            break
        after_user.append(st)
    after_user.reverse()

    last_err = ""
    last_text = ""
    for st in after_user:
        stype = st.get("type")
        if stype == "ERROR_MESSAGE" or st.get("status") == "ERROR":
            last_err = clean_human_text(str(st.get("content") or "Ошибка выполнения"), 130)
        elif stype == "PLANNER_RESPONSE":
            txt = str(st.get("content") or "").strip()
            if txt:
                last_text = txt
                last_err = ""

    if last_err:
        return first_src, "ERR", last_err

    if last_text:
        if re.search(r"(?:^|\n)\s*(?:DECISION NEEDED:|BLOCKED\b)", last_text, re.IGNORECASE):
            lines = [ln.strip() for ln in last_text.splitlines() if ln.strip()]
            q_line = next(
                (ln for ln in lines if re.match(r"^(?:DECISION NEEDED:|BLOCKED\b)", ln, re.I)),
                lines[0],
            )
            q_clean = re.sub(r"^DECISION NEEDED:\s*", "", q_line, flags=re.I)
            return first_src, "WAIT", clean_human_text(q_clean, 130)

        if re.search(
            r"(?:^|[\s(>*])(?:нажми(?:те)?\s+\*{0,2}Proceed\*{0,2}|click\s+\*{0,2}Proceed\*{0,2})",
            last_text,
            re.IGNORECASE,
        ):
            return first_src, "WAIT", "План ждёт подтверждения (Proceed)"

        if last_text.endswith("?") and len(last_text) < 1500:
            lines = [ln.strip() for ln in last_text.splitlines() if ln.strip()]
            q_line = next((ln for ln in reversed(lines) if ln.endswith("?")), lines[-1])
            return first_src, "WAIT", clean_human_text(q_line, 130)

    return first_src, "DONE", extract_done_summary(last_text)


def handle_hook(mode: str) -> None:
    def emit_hook_out(default_json: str) -> None:
        sys.stdout.write(default_json + "\n")
        sys.stdout.flush()

    out_json = '{"decision":"allow"}' if mode in ("ask", "artifact", "attention") else "{}"

    raw_stdin = ""
    try:
        raw_stdin = sys.stdin.read() or ""
    except Exception:
        pass

    try:
        payload = json.loads(raw_stdin) if raw_stdin.strip() else {}
        if not isinstance(payload, dict):
            payload = {}
    except Exception:
        payload = {}

    cid = str(
        payload.get("conversationId")
        or payload.get("conversation_id")
        or os.environ.get("ANTIGRAVITY_CONVERSATION_ID")
        or ""
    ).strip()

    if not cid:
        emit_hook_out(out_json)
        return

    # 1) PreInvocation: clear previous banner on user turn + inject [ORCH] 🧹 compact beacon
    if mode == "clear":
        if was_recent_alert(cid, 300.0):
            clear_alert_dedup(cid)
            remove_banner(cid)
            log_event("clear", f"cid={cid[:8]}")

        inv_num = payload.get("invocationNum")
        try:
            inv_num_int = int(inv_num) if inv_num is not None else 0
        except (TypeError, ValueError):
            inv_num_int = 0
        if inv_num_int > 0:
            emit_hook_out(out_json)
            return

        last_user_in = str(payload.get("lastUserInput") or "").strip()
        if last_user_in.startswith("/compact"):
            title, _project, is_sub = resolve_meta(cid)
            if not is_sub and ORCH_TITLE_RE.search(title):
                state_path = beacon_state_path(str(payload.get("artifactDirectoryPath") or ""))
                state = load_beacon_state(state_path)
                state[cid] = "compact_cmd"
                save_beacon_state(state_path, state)
            log_event("compact_cmd", f"cid={cid[:8]}")
            emit_hook_out(out_json)
            return

        title, _project, is_sub = resolve_meta(cid)
        if not is_sub:
            inject_msg = evaluate_context_beacon(
                cid, title, payload, allow_inject=True
            )
            if inject_msg:
                emit_hook_out(
                    json.dumps(
                        {
                            "injectSteps": [{"systemMessage": {"systemMessage": inject_msg}}],
                            "terminationBehavior": "",
                        },
                        ensure_ascii=False,
                    )
                )
                return

        emit_hook_out(out_json)
        return

    # Ignore internal subagents across notification modes
    title, project, is_sub = resolve_meta(cid)
    if is_sub:
        log_event("skip_subagent", f"mode={mode} cid={cid[:8]}")
        emit_hook_out(out_json)
        return

    # 2) PreToolUse ask_question
    if mode in ("ask", "attention"):
        reason = clean_human_text(extract_ask_reason(payload), 90)
        mark_alert_sent(cid)
        play_sound_async(SOUNDS_WAIT)
        send_banner(
            format_banner_title("💬", project),
            title,
            reason,
            group_id=cid,
        )
        log_event("ask", f"cid={cid[:8]} reason={reason}")
        emit_hook_out(out_json)
        return

    # 3) PreToolUse write_file|edit_file (only RequestFeedback: true)
    if mode == "artifact":
        ok_rf, msg = is_proceed_artifact(payload, raw_stdin)
        if not ok_rf:
            emit_hook_out(out_json)
            return
        mark_alert_sent(cid)
        play_sound_async(SOUNDS_WAIT)
        send_banner(
            format_banner_title("📝", project),
            title,
            msg,
            group_id=cid,
        )
        log_event("artifact_proceed", f"cid={cid[:8]} msg={msg}")
        emit_hook_out(out_json)
        return

    # 4) Stop hook
    term_reason = str(payload.get("terminationReason") or "").strip()
    fully_idle = payload.get("fullyIdle", True) is not False
    last_user_in = str(payload.get("lastUserInput") or "").lstrip()
    tpath = str(payload.get("transcriptPath") or "").strip()

    if not fully_idle or last_user_in.startswith("[AUTOMATED"):
        emit_hook_out(out_json)
        return

    if term_reason == "USER_CANCELED":
        clear_alert_dedup(cid)
        remove_banner(cid)
        log_event("stop_canceled", f"cid={cid[:8]}")
        emit_hook_out(out_json)
        return

    if was_recent_alert(cid, 25.0):
        log_event("stop_dedup", f"cid={cid[:8]}")
        emit_hook_out(out_json)
        return

    first_src, kind, reason = inspect_transcript_stop(tpath)
    if kind == "IGNORE":
        log_event("stop_ignore", f"cid={cid[:8]} first_src={first_src}")
        emit_hook_out(out_json)
        return

    if kind in ("WAIT", "ERR"):
        mark_alert_sent(cid)
        play_sound_async(SOUNDS_ERR if kind == "ERR" else SOUNDS_WAIT)
        b_prefix = "⛔" if kind == "ERR" else "💬"
        b_msg = (
            f"Ошибка: {clean_human_text(reason, 82)}"
            if kind == "ERR"
            else clean_human_text(reason, 90) or "Ждёт ответа"
        )
        send_banner(
            format_banner_title(b_prefix, project),
            title,
            b_msg,
            group_id=cid,
        )
        log_event(f"stop_{kind.lower()}", f"cid={cid[:8]} reason={b_msg}")
    else:
        clear_alert_dedup(cid)
        remove_banner(cid)
        play_sound_async(SOUNDS_DONE)
        send_banner(
            format_banner_title("✅", project),
            title,
            clean_human_text(reason, 90) or "Готово",
            group_id=cid,
        )
        log_event("stop_done", f"cid={cid[:8]}")

    emit_hook_out(out_json)


def main() -> None:
    parser = argparse.ArgumentParser(add_help=False)
    parser.add_argument("--mode", default="stop")
    args, _ = parser.parse_known_args()
    handle_hook(args.mode or "stop")


if __name__ == "__main__":
    try:
        main()
    except Exception as exc:
        log_event("fatal", str(exc))
        mode = sys.argv[sys.argv.index("--mode") + 1] if "--mode" in sys.argv and len(sys.argv) > sys.argv.index("--mode") + 1 else "stop"
        if mode in ("ask", "artifact", "attention"):
            sys.stdout.write('{"decision":"allow"}\n')
        else:
            sys.stdout.write("{}\n")
        sys.exit(0)
