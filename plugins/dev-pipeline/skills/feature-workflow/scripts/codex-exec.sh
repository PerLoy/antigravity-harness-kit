#!/usr/bin/env bash
# codex-exec.sh --repo DIR --prompt-file FILE --out FILE [--model MODEL] [--effort LEVEL] [--sandbox workspace-write|danger-full-access] [--timeout SEC] [--trace]
# Headless Codex CLI executor for Antigravity dev-pipeline (`codex-executor`).
# Exit codes:
#   0  = Codex succeeded
#   !=0 = Codex or timeout failed (124 = timed out)
#   64 = usage / bad arguments
#   67 = required binary missing (gtimeout/timeout or codex)
set -euo pipefail

usage="usage: codex-exec.sh --repo DIR --prompt-file FILE --out FILE [--model MODEL] [--effort LEVEL] [--sandbox workspace-write|danger-full-access] [--timeout SEC] [--trace]"

repo=""
prompt_file=""
out=""
model_arg=""
effort_arg=""
sandbox="workspace-write"
timeout_sec=1200
trace=()

while [ $# -gt 0 ]; do
  case "$1" in
    --repo) [ $# -ge 2 ] || { echo "$usage" >&2; exit 64; }; repo=$2; shift ;;
    --prompt-file) [ $# -ge 2 ] || { echo "$usage" >&2; exit 64; }; prompt_file=$2; shift ;;
    --out) [ $# -ge 2 ] || { echo "$usage" >&2; exit 64; }; out=$2; shift ;;
    --model) [ $# -ge 2 ] || { echo "$usage" >&2; exit 64; }; model_arg=$2; shift ;;
    --effort) [ $# -ge 2 ] || { echo "$usage" >&2; exit 64; }; effort_arg=$2; shift ;;
    --sandbox) [ $# -ge 2 ] || { echo "$usage" >&2; exit 64; }; sandbox=$2; shift ;;
    --timeout) [ $# -ge 2 ] || { echo "$usage" >&2; exit 64; }; timeout_sec=$2; shift ;;
    --trace) trace=(--json) ;;
    *) echo "unknown arg $1" >&2; exit 64 ;;
  esac
  shift
done

[ -n "$repo" ] && [ -n "$prompt_file" ] && [ -n "$out" ] || { echo "$usage" >&2; exit 64; }
[ -d "$repo" ] || { echo "repo dir not found: $repo" >&2; exit 64; }
[ -f "$prompt_file" ] && [ -s "$prompt_file" ] || { echo "prompt file missing or empty: $prompt_file" >&2; exit 64; }
case "$sandbox" in
  workspace-write|danger-full-access) ;;
  *) echo "invalid --sandbox: $sandbox (use workspace-write or danger-full-access)" >&2; exit 64 ;;
esac
case "$timeout_sec" in
  ''|*[!0-9]*) echo "invalid --timeout: $timeout_sec" >&2; exit 64 ;;
esac

repo=$(cd "$repo" && pwd)
prompt_file=$(cd "$(dirname "$prompt_file")" && printf '%s/%s' "$PWD" "$(basename "$prompt_file")")
case "$out" in /*) ;; *) out="$repo/$out";; esac
mkdir -p "$(dirname "$out")"

to=$(command -v gtimeout || command -v timeout) || { echo "gtimeout missing: brew install coreutils" >&2; exit 67; }

resolve_codex_bin() {
  if [ -n "${CODEX_BIN:-}" ] && [ -x "$CODEX_BIN" ]; then printf '%s\n' "$CODEX_BIN"; return 0; fi
  if [ -x "/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex" ]; then
    printf '%s\n' "/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex"; return 0
  fi
  command -v codex 2>/dev/null
}
codex_bin=$(resolve_codex_bin) || { echo "codex missing" >&2; exit 67; }

default_model="gpt-6.1-sol"
case "$codex_bin" in *ChatGPT.app*) default_model="gpt-6.3-astra" ;; esac
model=${model_arg:-${CODEX_EXEC_MODEL:-$default_model}}
effort=${effort_arg:-${CODEX_EXEC_EFFORT:-high}}

# Disable configured MCP servers so stale OAuth or GUI-only MCPs never stall headless runs.
mcp_off=()
set +e
mcp_json=$(cd "$repo" && "$to" -k 10 30 "$codex_bin" mcp list --json 2>>"$out.log")
mcp_rc=$?
set -e
if [ "$mcp_rc" = 0 ] && [ -n "$mcp_json" ]; then
  mcp_cfgs=("${CODEX_HOME:-$HOME/.codex}/config.toml" "$repo/.codex/config.toml")
  while IFS= read -r name; do
    case $name in *[!A-Za-z0-9_-]*|'') continue ;; esac
    defined=0
    for cfg in "${mcp_cfgs[@]}"; do
      [ -f "$cfg" ] && grep -qE "^[[:space:]]*\[mcp_servers\.(\"${name}\"|${name})(\.|\])" "$cfg" && { defined=1; break; }
    done
    [ "$defined" = 1 ] || continue
    mcp_off+=(-c "mcp_servers.${name}.enabled=false")
  done < <(printf '%s\n' "$mcp_json" | sed -nE 's/^[[:space:]]*"name":[[:space:]]*"(.*)",?$/\1/p' | sort -u)
fi

pre_head=$(git -C "$repo" rev-parse HEAD 2>/dev/null || echo "none")

combined_prompt=$(mktemp "${TMPDIR:-/tmp}/codex-exec-prompt-XXXXXX.txt")
trap 'rm -f "$combined_prompt"' EXIT

{
  cat <<'EOF'
[HEADLESS CODEX EXECUTOR GUARDRAILS]
- Do NOT read or modify files under ~/.claude/, ~/.gemini/, ~/.agents/, or .agents/.
- Stay strictly within the scope of the task below: write the minimum surgical code needed, no unrequested refactoring of adjacent code, and clean up imports/variables made unused by your change.
- Run the targeted build/tests named in the task (or relevant tests for touched files) and report exact executed/skipped/failed counts.
- Before writing your final message, run `git diff` on your edits (or directly inspect touched files when outside a git repo) and self-audit once against every acceptance criterion, edge case, error path, and unused import/variable so cross-review passes cleanly on Round 1.
- NEVER launch Google Chrome, Chromium, `chrome-headless-shell`, Playwright, Puppeteer, Safari, or local listening HTTP/dev servers (e.g. `vite`, `next dev`, `node http.createServer`) inside this sandbox — macOS Seatbelt blocks WindowServer/Mach ports and listening sockets, causing Chrome to crash with SIGABRT/SIGTRAP (spamming macOS crash dialogs) and servers to fail with EPERM. Run build, typecheck, lint, and non-browser unit tests only; live UI/browser verification is handled externally by Antigravity's `browser` subagent after you finish.
- Do NOT run `git add`, `git commit`, `git push`, or any mutating git command (`.git/` is read-only under `workspace-write` sandbox; the outer `codex-executor` will inspect your diff and commit locally). Leave clean working-tree edits only.
- NEVER run `git push`, NEVER open PRs/MRs, and NEVER run destructive git operations (`reset --hard`, `push --force`, `clean -fd`, deleting branches).
- End your final message with concise sections:
  Summary: <what was implemented and why>
  Files: <touched paths>
  SuggestedCommit: <one-line commit message without Co-Authored-By>
  Tests: <exact executed/skipped/failed counts and command>
  Environment: <none, or exact external/machine failure>

--- TASK BRIEF ---
EOF
  cat "$prompt_file"
} >"$combined_prompt"

rm -f "$out.msg" "$out.log"

set +e
"$to" -k 60 "$timeout_sec" "$codex_bin" exec - \
  -C "$repo" \
  --ignore-rules \
  --skip-git-repo-check \
  -s "$sandbox" \
  --ephemeral \
  -c 'approval_policy="never"' \
  -c "model=\"$model\"" \
  -c "model_reasoning_effort=\"$effort\"" \
  -c 'web_search="cached"' \
  -c 'project_doc_max_bytes=0' \
  ${mcp_off[@]+"${mcp_off[@]}"} \
  ${trace[@]+"${trace[@]}"} \
  -o "$out.msg" \
  <"$combined_prompt" >>"$out.log" 2>&1
rc=$?
set -e

post_head=$(git -C "$repo" rev-parse HEAD 2>/dev/null || echo "none")
if [ "$(git -C "$repo" rev-parse --is-inside-work-tree 2>/dev/null || true)" = "true" ]; then
  set +e
  git_status_out=$(git -C "$repo" status --porcelain 2>/dev/null)
  status_rc=$?
  set -e
  if [ "$status_rc" -eq 0 ]; then
    dirty_count=$(printf '%s' "$git_status_out" | awk 'END { print NR }')
  else
    dirty_count="error($status_rc)"
  fi
else
  dirty_count="n/a"
fi

printf 'CODEX_EXEC_EXIT=%s\n' "$rc"
printf 'CODEX_BIN=%s\n' "$codex_bin"
printf 'MODEL=%s\n' "$model"
printf 'EFFORT=%s\n' "$effort"
printf 'PRE_HEAD=%s\n' "$pre_head"
printf 'POST_HEAD=%s\n' "$post_head"
printf 'DIRTY_FILES=%s\n' "$dirty_count"
printf 'MSG_FILE=%s\n' "$out.msg"
printf 'LOG_FILE=%s\n' "$out.log"

exit "$rc"
