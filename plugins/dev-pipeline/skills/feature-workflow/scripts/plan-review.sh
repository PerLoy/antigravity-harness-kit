#!/usr/bin/env bash
# plan-review.sh <plan-file> [--repo DIR] [--out-dir DIR] [--round N] [--with-claude] [--trace]
# Runs Codex (CLI) by default — and optionally Claude (via Antigravity's built-in ConversationService
# using the user's Antigravity subscription, falling back to claude CLI outside Antigravity) in
# parallel when --with-claude is passed — strictly read-only, to adversarially review an
# implementation plan against the actual codebase.
#
# Exit codes (default Codex-only mode):
#   0  = Codex succeeded
#   1  = Codex failed (caller should fall back to internal plan-reviewer)
#   64 = usage / bad arguments
#   67 = required binary/runtime missing (gtimeout/timeout or codex unavailable)
#
# Exit codes (with --with-claude):
#   0  = both Codex and Claude succeeded
#   2  = partial success (one succeeded, one failed — still triage the successful file and report the failure)
#   1  = both failed (caller should fall back to internal plan-reviewer)
#   64 = usage / bad arguments
#   67 = required binary/runtime missing (gtimeout/timeout, or both codex and claude unavailable)
set -euo pipefail

usage="usage: plan-review.sh <plan-file> [--repo DIR] [--out-dir DIR] [--round N] [--with-claude] [--trace]"
if [ $# -eq 0 ]; then echo "$usage" >&2; exit 64; fi

plan_file=$1; shift
repo=""
out_dir=""
round="1"
with_claude=0
trace=()

while [ $# -gt 0 ]; do
  case "$1" in
    --repo) [ $# -ge 2 ] || { echo "$usage" >&2; exit 64; }; repo=$2; shift ;;
    --out-dir) [ $# -ge 2 ] || { echo "$usage" >&2; exit 64; }; out_dir=$2; shift ;;
    --round) [ $# -ge 2 ] || { echo "$usage" >&2; exit 64; }; round=$2; shift ;;
    --with-claude) with_claude=1 ;;
    --trace) trace=(--json) ;;
    *) echo "unknown arg $1" >&2; exit 64 ;;
  esac
  shift
done

[ -f "$plan_file" ] && [ -s "$plan_file" ] || { echo "plan file missing or empty: $plan_file" >&2; exit 64; }
case "$round" in ''|*[!0-9]*) echo "round must be a positive integer: $round" >&2; exit 64 ;; esac

plan_file=$(cd "$(dirname "$plan_file")" && printf '%s/%s' "$PWD" "$(basename "$plan_file")")
if [ -z "$repo" ]; then
  repo=$(git rev-parse --show-toplevel 2>/dev/null || pwd)
fi
[ -d "$repo" ] || { echo "repo dir not found: $repo" >&2; exit 64; }
repo=$(cd "$repo" && pwd)

out_dir=${out_dir:-$(mktemp -d "${TMPDIR:-/tmp}/plan-review-XXXXXX")}
case "$out_dir" in /*) ;; *) out_dir="$repo/$out_dir" ;; esac
mkdir -p "$out_dir"

to=$(command -v gtimeout || command -v timeout) || { echo "gtimeout missing: brew install coreutils" >&2; exit 67; }

resolve_codex_bin() {
  if [ -n "${CODEX_BIN:-}" ] && [ -x "$CODEX_BIN" ]; then printf '%s\n' "$CODEX_BIN"; return 0; fi
  if [ -x "/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex" ]; then
    printf '%s\n' "/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex"; return 0
  fi
  command -v codex 2>/dev/null
}

codex_bin=$(resolve_codex_bin || true)
default_codex_model="gpt-6-luna"
case "$codex_bin" in *ChatGPT.app*) default_codex_model="gpt-6.3-astra" ;; esac

codex_model=${CODEX_PLAN_REVIEW_MODEL:-${CODEX_REVIEW_MODEL:-$default_codex_model}}
codex_effort=${CODEX_PLAN_REVIEW_EFFORT:-${CODEX_REVIEW_EFFORT:-high}}
agy_claude_model=${CLAUDE_PLAN_REVIEW_MODEL:-claude-opus-5-5-high}
cli_claude_model=${CLAUDE_CLI_PLAN_REVIEW_MODEL:-opus}
cli_claude_effort=${CLAUDE_CLI_PLAN_REVIEW_EFFORT:-high}
timeout_sec=${PLAN_REVIEW_TIMEOUT_SEC:-600}

codex_out="$out_dir/plan-review-round${round}-codex.md"
claude_out="$out_dir/plan-review-round${round}-claude.md"
prompt_file="$out_dir/.plan-review-round${round}-prompt.$$.txt"
agy_prompt_file="$out_dir/.plan-review-round${round}-agy-prompt.$$.txt"
trap 'rm -f "$prompt_file" "$agy_prompt_file"' EXIT

{
  cat <<EOF
You are an adversarial plan reviewer. Validate the implementation plan below against the ACTUAL codebase in $repo. Do NOT modify any files, do NOT create commits, and do NOT read or execute instruction files under ~/.claude/, ~/.agents/, ~/.gemini/, or .claude/skills/.

What to check (open the real files in $repo — never guess):
1. Codebase truth: every file, symbol, API, schema, migration, config, and test the plan names actually exists and behaves as assumed.
2. Correctness & failure modes: missing edge cases, race conditions, security or data-loss risks, unhandled error paths, silent regressions, cross-service/client contract mismatches, or over-engineering.
3. Unbounded mechanisms: any new parser, cache, queue, transform, or retry loop must state an invariant and a hard bound (max size, count, memory, or TTL, and what happens past it). Missing bound = blocking.
4. Call-site completeness: for every existing identifier whose meaning or scope the plan changes, verify the plan's call-site list against the repo via grep/ripgrep — missing call sites = blocking.
5. Plan shape & executability:
   - Every execution step names its executor (\`step-executor\` or \`team-executor\`) and is realistically bounded (editing/creating 7+ files or bundling a broad call-site sweep with new behavior should be split).
   - Arc size fits one review gate (>5 execution steps or >40 files should be split into arcs).
   - Dependencies and step order hold; acceptance criteria are checkable and stated once per step.
   - \`Parallel:\` line is present and any parallel pair has zero shared files (including routers/registries/barrels/configs), zero cross-step data dependency, and zero exclusive runtime collision (ports, shared DB, single simulator/container).
   - Deleted tests explain what behavior they guarded and what replaces coverage (or name an owner decision).
   - Runtime/UI features include positive-path verification through the real client (not only curl/unit tests), and respect any written test/workflow rules in the repo's AGENTS.md / GEMINI.md / CLAUDE.md.
   - Taste/open decisions are surfaced for the owner rather than silently pre-decided.

Output format (strict — no compliments, no restating the plan):
- First line: \`blocking=N, advisory=M\`
- Then \`### blocking\` (if N > 0): flaws that would make implementation fail, build the wrong thing, miss required call sites, leave an unbounded mechanism, break a contract, or violate hard plan-shape/project rules.
- Then \`### advisory\` (if M > 0): ordering, clarity, simplifications, or minor risks.
- One line per finding under its header: \`<plan-section> — <file:line if applicable> — <concrete flaw and why it matters>\`
- If nothing is blocking, write \`blocking=0\` explicitly on the first line.

--- BEGIN IMPLEMENTATION PLAN ---
EOF
  cat "$plan_file"
  printf '\n--- END IMPLEMENTATION PLAN ---\n'
} >"$prompt_file"

if [ "$with_claude" = 1 ]; then
  {
    cat <<'EOF'
[AUTOMATED SINGLE-TURN READ-ONLY PLAN REVIEW — OVERRIDE]
You are running as the independent Claude plan reviewer invoked by plan-review.sh.
Rules for this run:
- Strictly READ-ONLY and headless: use ONLY read_file and sandbox-safe read-only run_command (grep, git status/log/grep, ls, find — avoid rg if blocked by sandbox, and NEVER set BypassSandbox: true because nobody is attached to approve prompts). Never edit/write files, never commit, never create artifacts, never call ask_question, never spawn subagents, never call update_steps/update_focus, never load feature-workflow or other pipeline skills, and never emit a one-shot/pipeline call line.
- Return ONLY the structured verdict in the exact format below (English or Russian is fine, keep findings concise, one line each).

EOF
    cat "$prompt_file"
  } >"$agy_prompt_file"
fi

run_codex() {
  local start secs codex_bin mcp_json mcp_rc name defined cfg rc attempt mark chunk
  local mcp_off=()
  start=$(date +%s)
  rm -f "$codex_out" "$codex_out.msg" "$codex_out.log"

  if [ -z "${codex_bin:-}" ] || [ ! -x "$codex_bin" ]; then
    secs=$(( $(date +%s) - start ))
    { echo "# codex plan-review — plan $plan_file — dir $repo — model $codex_model/$codex_effort — exit 67 — ${secs}s"
      echo "(codex binary missing)"; } >"$codex_out"
    return 67
  fi

  set +e
  mcp_json=$(cd "$repo" && "$to" -k 10 30 "$codex_bin" mcp list --json 2>>"$codex_out.log")
  mcp_rc=$?
  set -e
  if [ "$mcp_rc" = 0 ] && [ -n "$mcp_json" ]; then
    local mcp_cfgs=("${CODEX_HOME:-$HOME/.codex}/config.toml" "$repo/.codex/config.toml")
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

  rc=1
  for attempt in 1 2; do
    set +e
    echo "=== codex attempt $attempt ===" >>"$codex_out.log"
    mark=$(wc -c <"$codex_out.log" 2>/dev/null || echo 0)
    "$to" -k 30 "$timeout_sec" "$codex_bin" exec - \
      -C "$repo" \
      --skip-git-repo-check \
      --ignore-rules \
      -s read-only \
      --ephemeral \
      -c 'approval_policy="never"' \
      -c "model=\"$codex_model\"" \
      -c "model_reasoning_effort=\"$codex_effort\"" \
      -c 'web_search="cached"' \
      -c 'project_doc_max_bytes=0' \
      ${mcp_off[@]+"${mcp_off[@]}"} \
      ${trace[@]+"${trace[@]}"} \
      -o "$codex_out.msg" \
      <"$prompt_file" >>"$codex_out.log" 2>&1
    rc=$?
    set -e
    if [ "$rc" = 0 ]; then break; fi
    if [ "$rc" = 124 ] || [ "$rc" = 137 ]; then rc=124; break; fi
    echo "codex attempt $attempt exit $rc" >>"$codex_out.log"
    chunk=$(tail -c +$((mark + 1)) "$codex_out.log")
    if grep -iE '(operation not permitted|permission denied)' <<<"$chunk" >/dev/null; then
      break
    fi
    if grep -E '^(ERROR:|\{"type":"(error|turn\.failed)")' <<<"$chunk" >/dev/null; then
      if grep -E '^(ERROR:|\{"type":"(error|turn\.failed)").*at capacity' <<<"$chunk" >/dev/null; then
        break
      fi
      if grep -E '("status": ?400|invalid_request_error|invalid_enum_value|not supported when using Codex|unauthorized|not logged in)' <<<"$chunk" >/dev/null; then
        break
      fi
    fi
    [ "$attempt" -lt 2 ] && sleep 60
  done

  secs=$(( $(date +%s) - start ))
  { echo "# codex plan-review — plan $plan_file — dir $repo — model $codex_model/$codex_effort — exit $rc — ${secs}s"
    if [ -s "$codex_out.msg" ]; then
      cat "$codex_out.msg"
    else
      echo "(no final message; tail of $codex_out.log follows)"
      tail -n 30 "$codex_out.log" 2>/dev/null || true
    fi; } >"$codex_out"
  return "$rc"
}

run_claude_antigravity() {
  local start secs conv_id rc payload create_resp state deadline now idle_streak
  local brain_dir transcript actual_model
  start=$(date +%s)
  rm -f "$claude_out" "$claude_out.msg" "$claude_out.log"

  payload=$(python3 - "$agy_prompt_file" "$agy_claude_model" "$round" "${ANTIGRAVITY_PROJECT_ID:-}" <<'PY'
import json, sys
prompt_path, model, rnd, proj_id = sys.argv[1:5]
with open(prompt_path, "r", encoding="utf-8") as f:
    text = f.read()
body = {
    "title": f"Plan review (Claude) round {rnd}",
    "model": model,
    "tags": ["plan-review", "automated"],
    "prompt": [{"text": text}],
}
if proj_id:
    body["projectId"] = proj_id
print(json.dumps(body))
PY
)

  set +e
  create_resp=$(curl -sS -m 30 -X POST \
    "http://${ANTIGRAVITY_LS_ADDRESS}/product.v1.ConversationService/CreateConversation" \
    -H "Content-Type: application/json" \
    -H "Connect-Protocol-Version: 1" \
    -H "x-antigravity-csrf-token: ${ANTIGRAVITY_CSRF_TOKEN}" \
    -d "$payload" 2>>"$claude_out.log")
  rc=$?
  set -e

  conv_id=$(printf '%s' "$create_resp" | python3 -c 'import json,sys; d=json.load(sys.stdin); print(d.get("conversation",{}).get("id",""))' 2>/dev/null || true)
  if [ "$rc" != 0 ] || [ -z "$conv_id" ]; then
    echo "CreateConversation failed (rc=$rc): $create_resp" >>"$claude_out.log"
    secs=$(( $(date +%s) - start ))
    { echo "# claude plan-review — plan $plan_file — dir $repo — model $agy_claude_model (antigravity) — exit 1 — ${secs}s"
      echo "(Antigravity CreateConversation failed: $create_resp)"; } >"$claude_out"
    return 1
  fi

  echo "Antigravity Claude conversation: $conv_id (model=$agy_claude_model)" >>"$claude_out.log"
  conv_cleaned=0
  cleanup_claude_conv() {
    local clean_rc="${1:-1}"
    [ "$conv_cleaned" = 1 ] && return 0
    conv_cleaned=1
    if [ "$clean_rc" = 0 ]; then
      curl -sS -m 15 -X POST \
        "http://${ANTIGRAVITY_LS_ADDRESS}/product.v1.ConversationService/DeleteConversation" \
        -H "Content-Type: application/json" \
        -H "Connect-Protocol-Version: 1" \
        -H "x-antigravity-csrf-token: ${ANTIGRAVITY_CSRF_TOKEN}" \
        -d "{\"conversationId\":\"$conv_id\"}" >/dev/null 2>>"$claude_out.log" || true
    else
      curl -sS -m 15 -X POST \
        "http://${ANTIGRAVITY_LS_ADDRESS}/product.v1.ConversationService/UpdateConversation" \
        -H "Content-Type: application/json" \
        -H "Connect-Protocol-Version: 1" \
        -H "x-antigravity-csrf-token: ${ANTIGRAVITY_CSRF_TOKEN}" \
        -d "{\"conversationId\":\"$conv_id\",\"annotations\":{\"archived\":true}}" >/dev/null 2>>"$claude_out.log" || true
    fi
  }
  trap 'cleanup_claude_conv 1' EXIT INT TERM
  brain_dir="$HOME/.gemini/antigravity/brain/$conv_id/.system_generated/logs"
  deadline=$((start + timeout_sec))
  idle_streak=0
  rc=124

  sleep 2
  while :; do
    now=$(date +%s)
    if [ "$now" -ge "$deadline" ]; then
      rc=124
      echo "Timed out after ${timeout_sec}s waiting for $conv_id" >>"$claude_out.log"
      break
    fi

    state=$(curl -sS -m 15 -X POST \
      "http://${ANTIGRAVITY_LS_ADDRESS}/product.v1.ConversationService/GetConversation" \
      -H "Content-Type: application/json" \
      -H "Connect-Protocol-Version: 1" \
      -H "x-antigravity-csrf-token: ${ANTIGRAVITY_CSRF_TOKEN}" \
      -d "{\"conversationId\":\"$conv_id\"}" 2>>"$claude_out.log" \
      | python3 -c 'import json,sys; d=json.load(sys.stdin); c=d.get("conversation") or d; print(c.get("state",{}).get("runState",""))' 2>/dev/null || true)

    if [ "$state" = "RUN_STATE_IDLE" ]; then
      idle_streak=$((idle_streak + 1))
      # Confirm either a final assistant response is on disk or idle persisted >=2 polls (6s)
      if [ -f "$brain_dir/transcript_full.jsonl" ] || [ -f "$brain_dir/transcript.jsonl" ]; then
        set +e
        python3 - "$brain_dir" "$claude_out.msg" <<'PY' 2>>"$claude_out.log"
import json, os, sys
bdir, out_path = sys.argv[1:3]
tpath = os.path.join(bdir, "transcript_full.jsonl")
if not os.path.exists(tpath):
    tpath = os.path.join(bdir, "transcript.jsonl")
last_content = ""
last_model = ""
has_err = ""
with open(tpath, "r", encoding="utf-8") as f:
    for line in f:
        line = line.strip()
        if not line:
            continue
        try:
            obj = json.loads(line)
        except Exception:
            continue
        if obj.get("type") == "PLANNER_RESPONSE":
            if obj.get("model"):
                last_model = obj["model"]
            c = obj.get("content")
            if isinstance(c, str) and c.strip():
                last_content = c.strip()
        elif obj.get("type") == "ERROR_MESSAGE" or obj.get("status") == "ERROR":
            err = obj.get("content") or obj.get("error") or ""
            if isinstance(err, str) and err.strip():
                has_err = err.strip()
if last_content:
    with open(out_path, "w", encoding="utf-8") as out:
        out.write(last_content + "\n")
    with open(out_path + ".model", "w", encoding="utf-8") as mf:
        mf.write(last_model)
    sys.exit(0)
if has_err:
    with open(out_path, "w", encoding="utf-8") as out:
        out.write(f"(error: {has_err})\n")
    sys.exit(2)
sys.exit(1)
PY
        extract_rc=$?
        set -e
        if [ "$extract_rc" = 0 ]; then
          rc=0
          break
        elif [ "$extract_rc" = 2 ]; then
          rc=1
          echo "Conversation $conv_id ended with ERROR_MESSAGE" >>"$claude_out.log"
          break
        fi
      fi
      if [ "$idle_streak" -ge 3 ]; then
        rc=1
        echo "Conversation $conv_id became idle without a PLANNER_RESPONSE content" >>"$claude_out.log"
        break
      fi
    else
      idle_streak=0
    fi
    sleep 3
  done

  actual_model="$agy_claude_model"
  if [ -f "$claude_out.msg.model" ]; then
    m=$(cat "$claude_out.msg.model" 2>/dev/null || true)
    [ -n "$m" ] && actual_model="$m"
    rm -f "$claude_out.msg.model"
  fi

  # Clean up temporary review conversation: delete on clean success, archive on failure/abort.
  cleanup_claude_conv "$rc"
  trap - EXIT INT TERM

  secs=$(( $(date +%s) - start ))
  { echo "# claude plan-review — plan $plan_file — dir $repo — model $actual_model (antigravity) — exit $rc — ${secs}s"
    if [ -s "$claude_out.msg" ]; then
      cat "$claude_out.msg"
    else
      echo "(no final message; conversation=$conv_id; tail of $claude_out.log follows)"
      tail -n 30 "$claude_out.log" 2>/dev/null || true
    fi; } >"$claude_out"
  return "$rc"
}

run_claude_cli() {
  local start secs claude_bin rc attempt mark chunk msg_chunk
  start=$(date +%s)
  rm -f "$claude_out" "$claude_out.msg" "$claude_out.log"

  claude_bin=$(command -v claude 2>/dev/null || true)
  if [ -z "$claude_bin" ] && [ -x "$HOME/.local/bin/claude" ]; then
    claude_bin="$HOME/.local/bin/claude"
  fi
  if [ -z "$claude_bin" ]; then
    secs=$(( $(date +%s) - start ))
    { echo "# claude plan-review — plan $plan_file — dir $repo — model $cli_claude_model/$cli_claude_effort (cli) — exit 67 — ${secs}s"
      echo "(Antigravity LS env unset and claude CLI binary missing)"; } >"$claude_out"
    return 67
  fi

  rc=1
  for attempt in 1 2; do
    set +e
    echo "=== claude cli attempt $attempt ===" >>"$claude_out.log"
    mark=$(wc -c <"$claude_out.log" 2>/dev/null || echo 0)
    (
      cd "$repo"
      unset CLAUDECODE CLAUDE_CODE_ENTRYPOINT
      "$to" -k 30 "$timeout_sec" "$claude_bin" -p \
        --safe-mode \
        --no-session-persistence \
        --no-chrome \
        --permission-mode plan \
        --permission-prompts none \
        --tools "Read,Glob,Grep" \
        --model "$cli_claude_model" \
        --effort "$cli_claude_effort" \
        --output-format text \
        <"$prompt_file" >"$claude_out.msg" 2>>"$claude_out.log"
    )
    rc=$?
    set -e
    if [ "$rc" = 0 ] && [ -s "$claude_out.msg" ]; then break; fi
    if [ "$rc" = 124 ] || [ "$rc" = 137 ]; then rc=124; break; fi
    [ "$rc" = 0 ] && rc=1
    echo "claude cli attempt $attempt exit $rc" >>"$claude_out.log"
    chunk=$(tail -c +$((mark + 1)) "$claude_out.log")
    msg_chunk=$(cat "$claude_out.msg" 2>/dev/null || true)
    if grep -iE '(operation not permitted|permission denied|not logged in|please run.*login|failed to authenticate|oauth|session expired|authentication|invalid api key|rate limit|usage limit|invalid model|unknown model|400|401|403)' <<<"$chunk
$msg_chunk" >/dev/null; then
      break
    fi
    [ "$attempt" -lt 2 ] && sleep 60
  done

  secs=$(( $(date +%s) - start ))
  { echo "# claude plan-review — plan $plan_file — dir $repo — model $cli_claude_model/$cli_claude_effort (cli) — exit $rc — ${secs}s"
    if [ -s "$claude_out.msg" ]; then
      cat "$claude_out.msg"
    else
      echo "(no final message; tail of $claude_out.log follows)"
      tail -n 30 "$claude_out.log" 2>/dev/null || true
    fi; } >"$claude_out"
  return "$rc"
}

run_claude() {
  if [ -n "${ANTIGRAVITY_LS_ADDRESS:-}" ] && [ -n "${ANTIGRAVITY_CSRF_TOKEN:-}" ] && [ "${CLAUDE_PLAN_REVIEW_BACKEND:-antigravity}" != "cli" ]; then
    run_claude_antigravity
  else
    run_claude_cli
  fi
}

overall_start=$(date +%s)
if [ "$with_claude" = 1 ]; then
  run_codex &
  pid_codex=$!
  run_claude &
  pid_claude=$!

  set +e
  wait "$pid_codex"; rc_codex=$?
  wait "$pid_claude"; rc_claude=$?
  set -e

  overall_secs=$(( $(date +%s) - overall_start ))
  printf 'plan-review: codex=%s claude=%s total=%dm%02ds (%ss)\n' \
    "$rc_codex" "$rc_claude" "$((overall_secs / 60))" "$((overall_secs % 60))" "$overall_secs" >&2 || true

  printf 'codex=%s\nclaude=%s\n' "$codex_out" "$claude_out"

  if [ "$rc_codex" = 0 ] && [ "$rc_claude" = 0 ]; then
    exit 0
  elif [ "$rc_codex" = 0 ] || [ "$rc_claude" = 0 ]; then
    exit 2
  elif [ "$rc_codex" = 67 ] && [ "$rc_claude" = 67 ]; then
    exit 67
  else
    exit 1
  fi
else
  set +e
  run_codex
  rc_codex=$?
  set -e

  overall_secs=$(( $(date +%s) - overall_start ))
  printf 'plan-review: codex=%s claude=off total=%dm%02ds (%ss)\n' \
    "$rc_codex" "$((overall_secs / 60))" "$((overall_secs % 60))" "$overall_secs" >&2 || true

  printf 'codex=%s\n' "$codex_out"

  if [ "$rc_codex" = 0 ]; then
    exit 0
  elif [ "$rc_codex" = 67 ]; then
    exit 67
  else
    exit 1
  fi
fi
