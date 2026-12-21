#!/usr/bin/env python3
"""
PreToolUse guard enforcing pure-dispatcher discipline in [ORCH] conversations.

Allows subagents and non-[ORCH] chats unconditionally.
In confirmed top-level [ORCH] chats (title matching `^[ORCH](?:\s|$)` after
stripping notification/compact badges), denies direct project file reads/edits,
MCP/search/media calls, non-whitelisted shell commands, and non-task-lead
subagent spawns.
"""

from __future__ import annotations

import json
import os
import re
import sqlite3
import sys
from typing import Any

APP_DATA = os.path.expanduser(
    os.environ.get("ANTIGRAVITY_APP_DATA_DIR") or "~/.gemini/antigravity"
)
DB_PATH = os.path.join(APP_DATA, "conversation_summaries.db")
ANN_DIR = os.path.join(APP_DATA, "annotations")

TITLE_PBTXT_RE = re.compile(r'title:\s*"((?:[^"\\]|\\.)*)"')
BADGE_PREFIX_RE = re.compile(r"^(?:(?:🔔(?:\(\d+\))?|🧹)\s*)+")
BADGE_SUFFIX_RE = re.compile(r"(?:\s*🧹)+$")
ORCH_TITLE_RE = re.compile(r"^\[ORCH\](?:\s|$)", re.IGNORECASE)

ALWAYS_ALLOW_TOOLS = {
    "send_message",
    "manage_subagents",
    "manage_task",
    "schedule",
    "ask_question",
    "update_focus",
    "update_steps",
    "exit_plan_mode",
    "enter_plan_mode",
    "swarm",
    "list_plugin_accounts",
}

ALWAYS_DENY_TOOLS = {
    "call_mcp_tool",
    "list_resources",
    "read_resource",
    "search_web",
    "generate_image",
    "run_workflow",
    "define_subagent",
}

FORBIDDEN_CMD_RE = re.compile(
    r"(?:^|[\s;|&(`])(?:git|gh|glab|pytest|python3?|rg|grep|egrep|fgrep|cat|head|tail|sed|awk|docker|ssh|scp|rsync|npm|pnpm|yarn|uv|pip|make|curl\s+(?!.*ConversationService/UpdateConversation))(?:\s|$|;|\||&)",
    re.IGNORECASE,
)
WATCHDOG_FORBIDDEN_RE = re.compile(
    r"(?:^|[\s;|&(`])(?:cat|head|tail|sed|awk|grep|rg|python3?|git|gh|glab|pytest|docker|ssh)(?:\s|$)",
    re.IGNORECASE,
)


def allow() -> None:
    print("{}")
    sys.exit(0)


def deny(reason: str) -> None:
    print(json.dumps({"decision": "deny", "reason": reason}, ensure_ascii=False))
    sys.exit(0)


def strip_badges(title: str) -> str:
    s = BADGE_PREFIX_RE.sub("", (title or "").strip()).strip()
    return BADGE_SUFFIX_RE.sub("", s).strip()


def read_annotation_title(cid: str) -> str | None:
    if not cid:
        return None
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


def get_db_row(cid: str) -> dict[str, Any] | None:
    if not cid or not os.path.exists(DB_PATH):
        return None
    conn = None
    try:
        conn = sqlite3.connect(f"file:{DB_PATH}?mode=ro", uri=True, timeout=1.0)
        conn.row_factory = sqlite3.Row
        row = conn.execute(
            """SELECT title, parent_conversation_id, nesting_depth
               FROM conversation_summaries
               WHERE conversation_id = ?""",
            (cid,),
        ).fetchone()
        return dict(row) if row else None
    except Exception:
        return None
    finally:
        if conn is not None:
            try:
                conn.close()
            except Exception:
                pass


def maybe_unquote_str(val: Any) -> str:
    if isinstance(val, str):
        s = val.strip()
        if len(s) >= 2 and s[0] == '"' and s[-1] == '"':
            try:
                parsed = json.loads(s)
                if isinstance(parsed, str):
                    return parsed
            except Exception:
                pass
        return val
    return "" if val is None else str(val)


def normalize_path(raw_path: Any, cwd: str) -> str:
    p = maybe_unquote_str(raw_path)
    if not p:
        return ""
    p = os.path.expanduser(p)
    if not os.path.isabs(p) and cwd:
        p = os.path.join(cwd, p)
    return os.path.normpath(p)


def is_allowed_orch_state_path(norm_path: str) -> bool:
    return norm_path.endswith("/.agents/orch-state.md") or norm_path.endswith(
        "/.git/info/exclude"
    )


def is_allowed_read_path(norm_path: str) -> bool:
    if is_allowed_orch_state_path(norm_path):
        return True
    config_root = os.path.normpath(os.path.expanduser("~/.gemini/config")) + "/"
    builtin_root = (
        os.path.normpath(os.path.expanduser("~/.gemini/antigravity/builtin")) + "/"
    )
    return norm_path.startswith(config_root) or norm_path.startswith(builtin_root)


def check_invoke_subagent(args: dict[str, Any]) -> None:
    batch = args.get("Subagents")
    if isinstance(batch, str):
        try:
            parsed = json.loads(batch)
            if isinstance(parsed, list):
                batch = parsed
        except Exception:
            batch = None
    if isinstance(batch, list) and batch:
        for item in batch:
            tname = maybe_unquote_str(item.get("TypeName")) if isinstance(item, dict) else ""
            if tname != "task-lead":
                deny(
                    "ORCH_GUARD: [ORCH] may only spawn TypeName='task-lead' "
                    "(never explorer/browser/codex-executor/research directly)."
                )
        allow()
    tname = maybe_unquote_str(args.get("TypeName"))
    if tname != "task-lead":
        deny(
            "ORCH_GUARD: [ORCH] may only spawn TypeName='task-lead' "
            "(never explorer/browser/codex-executor/research directly)."
        )
    allow()


def check_run_command(args: dict[str, Any]) -> None:
    cmd = maybe_unquote_str(args.get("CommandLine"))
    if not cmd:
        deny(
            "ORCH_GUARD: [ORCH] cannot run project/git/gh/test/inspection commands. "
            "Delegate to task-lead via invoke_subagent or send_message."
        )

    # Pattern 1: ConversationService/UpdateConversation (pin/rename/🧹 beacon)
    if "ConversationService/UpdateConversation" in cmd:
        # Reject chained shell commands using unrelated/forbidden tools
        if not re.search(
            r"(?:^|[\s;|&(`])(?:git|gh|glab|pytest|python3?|rg|grep|egrep|fgrep|cat|head|tail|sed|awk|docker|ssh|scp|rsync|npm|pnpm|yarn|uv|pip|make)(?:\s|$|;|\||&)",
            cmd,
            re.IGNORECASE,
        ) and not re.search(r"(?:;|&&|\|\|)", cmd):
            allow()
        # Allow pure shell variable guard or pipe only if it contains no forbidden commands
        if not FORBIDDEN_CMD_RE.search(cmd):
            allow()

    # Pattern 2: Watchdog transcript freshness check (stat/ls on brain/*/transcript.jsonl)
    if (
        "/.gemini/antigravity/brain/" in cmd
        and "transcript.jsonl" in cmd
        and re.search(r"\b(?:stat|ls)\b", cmd)
        and not WATCHDOG_FORBIDDEN_RE.search(cmd)
    ):
        allow()

    deny(
        "ORCH_GUARD: [ORCH] cannot run project/git/gh/test/inspection commands. "
        "Delegate to task-lead via invoke_subagent or send_message."
    )


def main() -> None:
    raw = sys.stdin.read()
    if not raw.strip():
        allow()
    payload = json.loads(raw)
    if not isinstance(payload, dict):
        allow()

    cid = str(payload.get("conversationId") or "").strip()
    root_cid = str(payload.get("rootConversationId") or "").strip()
    if not cid:
        allow()

    # Subagent bypass 1: rootConversationId differs from conversationId
    if root_cid and cid != root_cid:
        allow()

    row = get_db_row(cid)
    # Subagent bypass 2: DB confirms parent or nesting_depth > 0
    if row is not None:
        parent_id = str(row.get("parent_conversation_id") or "").strip()
        try:
            nesting_depth = int(row.get("nesting_depth") or 0)
        except Exception:
            nesting_depth = 0
        if parent_id or nesting_depth > 0:
            allow()

    title = read_annotation_title(cid)
    if not title and row is not None:
        title = str(row.get("title") or "")
    clean_title = strip_badges(title or "")
    if not ORCH_TITLE_RE.match(clean_title):
        allow()

    tool_call = payload.get("toolCall") or {}
    tool_name = str(tool_call.get("name") or "").strip()
    args = tool_call.get("args") or {}
    if not isinstance(args, dict):
        args = {}
    cwd = str(payload.get("cwd") or "").strip()

    if tool_name in ALWAYS_ALLOW_TOOLS:
        allow()

    if tool_name in ALWAYS_DENY_TOOLS or tool_name.startswith("mcp_"):
        deny(
            "ORCH_GUARD: [ORCH] is a pure dispatcher. Do not call MCP/search/media tools "
            "directly — delegate to task-lead via invoke_subagent(TypeName='task-lead') or send_message."
        )

    if tool_name == "invoke_subagent":
        check_invoke_subagent(args)

    if tool_name == "read_file":
        norm_path = normalize_path(args.get("Path"), cwd)
        if norm_path and is_allowed_read_path(norm_path):
            allow()
        deny(
            "ORCH_GUARD: [ORCH] may only read .agents/orch-state.md and plugin/skill docs "
            "under ~/.gemini/. Delegate reading/exploring project files or plans to task-lead."
        )

    if tool_name in ("write_file", "edit_file"):
        norm_path = normalize_path(args.get("Path"), cwd)
        if norm_path and is_allowed_orch_state_path(norm_path):
            allow()
        deny(
            "ORCH_GUARD: [ORCH] may only write/edit .agents/orch-state.md (or .git/info/exclude). "
            "Delegate all other file writes to task-lead."
        )

    if tool_name == "run_command":
        check_run_command(args)

    allow()


if __name__ == "__main__":
    try:
        main()
    except SystemExit:
        raise
    except Exception:
        print("{}")
        sys.exit(0)
