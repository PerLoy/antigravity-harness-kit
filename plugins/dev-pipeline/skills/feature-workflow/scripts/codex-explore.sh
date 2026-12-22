#!/usr/bin/env bash
# codex-explore.sh --repo DIR --out FILE [--mode explore|spec-review] [--prompt-file FILE | --prompt TEXT] [--plan FILE] [--range RANGE] [--model MODEL] [--effort LEVEL] [--timeout SEC] [--trace]
# Headless read-only OpenAI Codex CLI runner for codebase discovery and spec-conformance review.
# Exit codes:
#   0  = Codex succeeded
#   !=0 = Codex or timeout failed (124 = timed out)
#   64 = usage / bad arguments
#   67 = required binary missing (gtimeout/timeout or codex)
set -euo pipefail

usage="usage: codex-explore.sh --repo DIR --out FILE [--mode explore|spec-review] [--prompt-file FILE | --prompt TEXT] [--plan FILE] [--range RANGE] [--model MODEL] [--effort LEVEL] [--timeout SEC] [--trace]"

repo=""
out=""
mode="explore"
prompt_file=""
prompt_text=""
plan_file=""
range=""
model_arg=""
effort_arg=""
timeout_sec=600
trace=()

while [ $# -gt 0 ]; do
  case "$1" in
    --repo) [ $# -ge 2 ] || { echo "$usage" >&2; exit 64; }; repo=$2; shift ;;
    --out) [ $# -ge 2 ] || { echo "$usage" >&2; exit 64; }; out=$2; shift ;;
    --mode) [ $# -ge 2 ] || { echo "$usage" >&2; exit 64; }; mode=$2; shift ;;
    --prompt-file) [ $# -ge 2 ] || { echo "$usage" >&2; exit 64; }; prompt_file=$2; shift ;;
    --prompt) [ $# -ge 2 ] || { echo "$usage" >&2; exit 64; }; prompt_text=$2; shift ;;
    --plan) [ $# -ge 2 ] || { echo "$usage" >&2; exit 64; }; plan_file=$2; shift ;;
    --range) [ $# -ge 2 ] || { echo "$usage" >&2; exit 64; }; range=$2; shift ;;
    --model) [ $# -ge 2 ] || { echo "$usage" >&2; exit 64; }; model_arg=$2; shift ;;
    --effort) [ $# -ge 2 ] || { echo "$usage" >&2; exit 64; }; effort_arg=$2; shift ;;
    --timeout) [ $# -ge 2 ] || { echo "$usage" >&2; exit 64; }; timeout_sec=$2; shift ;;
    --trace) trace=(--json) ;;
    *) echo "unknown arg $1" >&2; exit 64 ;;
  esac
  shift
done

[ -n "$repo" ] && [ -n "$out" ] || { echo "$usage" >&2; exit 64; }
[ -d "$repo" ] || { echo "repo dir not found: $repo" >&2; exit 64; }
case "$timeout_sec" in
  ''|*[!0-9]*) echo "invalid --timeout: $timeout_sec" >&2; exit 64 ;;
esac
case "$mode" in
  explore|spec-review) ;;
  *) echo "invalid --mode: $mode (use explore or spec-review)" >&2; exit 64 ;;
esac

if [ -n "$prompt_file" ] && [ -n "$prompt_text" ]; then
  echo "use either --prompt-file or --prompt, not both" >&2
  exit 64
fi
if [ -n "$prompt_file" ]; then
  [ -f "$prompt_file" ] && [ -s "$prompt_file" ] || { echo "prompt file missing or empty: $prompt_file" >&2; exit 64; }
  prompt_file=$(cd "$(dirname "$prompt_file")" && printf '%s/%s' "$PWD" "$(basename "$prompt_file")")
fi

if [ "$mode" = "explore" ]; then
  if [ -z "$prompt_file" ] && [ -z "$prompt_text" ]; then
    echo "explore mode requires --prompt-file or --prompt" >&2
    exit 64
  fi
else
  [ -n "$plan_file" ] || { echo "spec-review mode requires --plan" >&2; exit 64; }
  [ -f "$plan_file" ] && [ -s "$plan_file" ] || { echo "plan file missing or empty: $plan_file" >&2; exit 64; }
  plan_file=$(cd "$(dirname "$plan_file")" && printf '%s/%s' "$PWD" "$(basename "$plan_file")")
  if [ -z "$range" ] && [ "$(git -C "$repo" rev-parse --is-inside-work-tree 2>/dev/null || true)" = "true" ]; then
    echo "spec-review mode inside a git repo requires --range (or --range none)" >&2
    exit 64
  fi
fi

repo=$(cd "$repo" && pwd)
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
model=${model_arg:-${CODEX_EXPLORE_MODEL:-$default_model}}
effort=${effort_arg:-${CODEX_EXPLORE_EFFORT:-high}}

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

combined_prompt=$(mktemp "${TMPDIR:-/tmp}/codex-explore-prompt-XXXXXX.txt")
trap 'rm -f "$combined_prompt"' EXIT

if [ "$mode" = "explore" ]; then
  {
    cat <<'EOF'
[HEADLESS CODEX READ-ONLY EXPLORER GUARDRAILS]
- Strictly read-only: NEVER modify files, NEVER create commits, NEVER run mutating commands.
- Do NOT read files under ~/.claude/, ~/.gemini/, ~/.agents/, or .agents/.
- NEVER launch Google Chrome, Chromium, Playwright, Puppeteer, Safari, or local HTTP/dev servers.
- Output contract: conclusion first, then exact `file:line` locations with a 1-line note each, plus relevant call sites, invariants, and build/test runtime constraints. Keep it compact — no raw file dumps.

--- EXPLORE REQUEST ---
EOF
    if [ -n "$prompt_file" ]; then
      cat "$prompt_file"
    else
      printf '%s\n' "$prompt_text"
    fi
  } >"$combined_prompt"
else
  if [ -n "$range" ] && [ "$range" != "none" ]; then
    spec_scope_line="- Inspect \`git diff $range\` in $repo (plus touched files where the diff alone is ambiguous) and compare against the approved plan below."
    spec_range_label="$range"
  else
    spec_scope_line="- Non-git workspace (no commit range): inspect the deliverable files named in the approved plan directly inside $repo and compare them against the approved plan below."
    spec_range_label="none (non-git workspace)"
  fi
  {
    cat <<EOF
[HEADLESS CODEX READ-ONLY SPEC-REVIEW GUARDRAILS]
- Strictly read-only: NEVER modify files, NEVER create commits, NEVER run mutating commands.
- Do NOT read files under ~/.claude/, ~/.gemini/, ~/.agents/, or .agents/.
$spec_scope_line
- Output contract: report gaps only, one line each, \`file:line — summary\`, tagged with:
  - \`[missing-requirement]\` — a plan requirement absent or incomplete in the range;
  - \`[scope-creep]\` — behavior in the range the plan never asked for;
  - \`[wrong-logic]\` — a requirement that appears implemented but does not do what the plan says.
- No style findings, no refactoring suggestions, no speculative hardening.
- If the implementation fully satisfies the plan, return a single line confirming clean conformance.

--- GIT RANGE ---
$spec_range_label

--- BEGIN APPROVED PLAN ---
EOF
    cat "$plan_file"
    printf '\n--- END APPROVED PLAN ---\n'
    if [ -n "$prompt_file" ]; then
      printf '\n--- ADDITIONAL FOCUS ---\n'
      cat "$prompt_file"
    elif [ -n "$prompt_text" ]; then
      printf '\n--- ADDITIONAL FOCUS ---\n%s\n' "$prompt_text"
    fi
  } >"$combined_prompt"
fi

rm -f "$out.msg" "$out.log"

set +e
"$to" -k 30 "$timeout_sec" "$codex_bin" exec - \
  -C "$repo" \
  --skip-git-repo-check \
  --ignore-rules \
  -s read-only \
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

printf 'CODEX_EXPLORE_EXIT=%s\n' "$rc"
printf 'MODE=%s\n' "$mode"
printf 'CODEX_BIN=%s\n' "$codex_bin"
printf 'MODEL=%s\n' "$model"
printf 'EFFORT=%s\n' "$effort"
printf 'MSG_FILE=%s\n' "$out.msg"
printf 'LOG_FILE=%s\n' "$out.log"

exit "$rc"
