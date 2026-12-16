#!/usr/bin/env bash
# project-toggle.sh <check|status|enable|disable|reset|mode> [args]
# Manages per-project enable/disable rules in projects.json for claude-diff-review.
#
# Exit codes:
#   0  = success (for `check`: project is enabled)
#   10 = project is disabled (`check` only)
#   64 = usage / invalid arguments
set -euo pipefail

usage="usage: project-toggle.sh <check [DIR]|status [DIR]|enable DIR|disable DIR|reset DIR|mode <allowlist|denylist|enabled|disabled>>"
[ $# -ge 1 ] || { echo "$usage" >&2; exit 64; }

cmd=$1
shift
default_file="$HOME/.gemini/config/plugins/claude-diff-review/projects.json"
cfg_file=${CLAUDE_DIFF_REVIEW_PROJECTS_FILE:-$default_file}

case "$cmd" in
  check|status)
    [ $# -le 1 ] || { echo "$usage" >&2; exit 64; }
    target=${1:-$PWD}
    ;;
  enable|disable|reset)
    [ $# -eq 1 ] || { echo "$usage" >&2; exit 64; }
    target=$1
    ;;
  mode)
    [ $# -eq 1 ] || { echo "$usage" >&2; exit 64; }
    target=$1
    ;;
  *)
    echo "$usage" >&2
    exit 64
    ;;
esac

python3 - "$cmd" "$target" "$cfg_file" <<'PY'
import json
import os
import sys
import tempfile

cmd, target, cfg_path = sys.argv[1:4]


def norm_path(p: str) -> str:
    return os.path.realpath(os.path.expanduser(p))


def load_cfg(path: str) -> dict:
    if not os.path.exists(path):
        return {"default": "enabled", "enabled": [], "disabled": []}
    with open(path, "r", encoding="utf-8") as f:
        data = json.load(f)
    if not isinstance(data, dict):
        raise ValueError(f"invalid config root in {path}")
    default = data.get("default", "enabled")
    if default not in ("enabled", "disabled"):
        default = "enabled"
    enabled = [x for x in (data.get("enabled") or []) if isinstance(x, str) and x.strip()]
    disabled = [x for x in (data.get("disabled") or []) if isinstance(x, str) and x.strip()]
    return {"default": default, "enabled": enabled, "disabled": disabled}


def save_cfg(path: str, data: dict) -> None:
    parent = os.path.dirname(os.path.abspath(path))
    os.makedirs(parent, exist_ok=True)
    fd, tmp_path = tempfile.mkstemp(prefix=".projects.", suffix=".json", dir=parent)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            json.dump(data, f, indent=2, ensure_ascii=False)
            f.write("\n")
        os.replace(tmp_path, path)
    except Exception:
        try:
            os.unlink(tmp_path)
        except OSError:
            pass
        raise


def prefix_match(target_norm: str, entry_raw: str) -> int:
    entry_norm = norm_path(entry_raw)
    if target_norm == entry_norm:
        return len(entry_norm)
    prefix = entry_norm if entry_norm == "/" else entry_norm + "/"
    if target_norm.startswith(prefix):
        return len(entry_norm)
    return -1


def evaluate(cfg: dict, target_dir: str) -> tuple[str, str]:
    t_norm = norm_path(target_dir)
    best_en_len, best_en_raw = -1, ""
    for raw in cfg["enabled"]:
        m = prefix_match(t_norm, raw)
        if m > best_en_len:
            best_en_len, best_en_raw = m, raw

    best_dis_len, best_dis_raw = -1, ""
    for raw in cfg["disabled"]:
        m = prefix_match(t_norm, raw)
        if m > best_dis_len:
            best_dis_len, best_dis_raw = m, raw

    if best_en_len < 0 and best_dis_len < 0:
        return cfg["default"], f"default={cfg['default']}"
    if best_dis_len >= best_en_len:
        return "disabled", f"matched disabled: {best_dis_raw}"
    return "enabled", f"matched enabled: {best_en_raw}"


cfg = load_cfg(cfg_path)

if cmd == "check":
    state, reason = evaluate(cfg, target)
    print(f"{state} ({reason})")
    sys.exit(0 if state == "enabled" else 10)

if cmd == "status":
    t_norm = norm_path(target)
    state, reason = evaluate(cfg, target)
    print(f"config:   {cfg_path}")
    print(f"default:  {cfg['default']}")
    print(f"enabled:  {cfg['enabled']}")
    print(f"disabled: {cfg['disabled']}")
    print(f"target:   {t_norm} -> {state} ({reason})")
    sys.exit(0)

if cmd in ("enable", "disable", "reset"):
    t_norm = norm_path(target)
    cfg["enabled"] = [x for x in cfg["enabled"] if norm_path(x) != t_norm]
    cfg["disabled"] = [x for x in cfg["disabled"] if norm_path(x) != t_norm]
    if cmd == "enable":
        cfg["enabled"].append(t_norm)
    elif cmd == "disable":
        cfg["disabled"].append(t_norm)
    save_cfg(cfg_path, cfg)
    state, reason = evaluate(cfg, t_norm)
    print(f"{t_norm}: {state} ({reason})")
    sys.exit(0)

if cmd == "mode":
    mapping = {
        "allowlist": "disabled",
        "disabled": "disabled",
        "denylist": "enabled",
        "enabled": "enabled",
    }
    if target not in mapping:
        print(f"invalid mode: {target} (expected allowlist|denylist|enabled|disabled)", file=sys.stderr)
        sys.exit(64)
    cfg["default"] = mapping[target]
    save_cfg(cfg_path, cfg)
    print(f"default={cfg['default']}")
    sys.exit(0)
PY
