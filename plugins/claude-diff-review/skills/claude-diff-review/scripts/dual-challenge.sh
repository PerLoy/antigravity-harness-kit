#!/usr/bin/env bash
# dual-challenge.sh <base>..<head> [--repo DIR] [--pin] [--trace] [--force] [--out FILE]
# Runs Codex (codex-challenge.sh) and Claude (Antigravity's built-in ConversationService,
# falling back to claude CLI if run outside Antigravity) in parallel, strictly read-only,
# to adversarially review a single commit range.
#
# Exit codes:
#   0   = both Codex and Claude succeeded
#   2   = partial success (exactly one succeeded, or Claude skipped by projects.json while Codex succeeded)
#   1   = both failed (or permanent non-67/non-124 failure)
#   64  = usage / bad arguments
#   65  = base is not an ancestor of head
#   66  = pin refused (under 2 GB free on /tmp)
#   67  = required runtime missing (gtimeout/timeout, pgrep, or both codex and claude unavailable)
#   124 = both timed out
set -euo pipefail

usage="usage: dual-challenge.sh <base>..<head> [--repo DIR] [--pin] [--trace] [--force] [--out FILE]"
if [ $# -eq 0 ]; then echo "$usage" >&2; exit 64; fi

range=$1; shift
case "$range" in *..*) ;; *) echo "$usage" >&2; exit 64 ;; esac
lhs=${range%%..*}
rhs=${range#*..}
case "$rhs" in *..*) echo "$usage" >&2; exit 64 ;; esac
[ -n "$lhs" ] && [ -n "$rhs" ] || { echo "$usage" >&2; exit 64; }

repo=""
pin=0
trace=()
force=0
out=""

while [ $# -gt 0 ]; do
  case "$1" in
    --repo) [ $# -ge 2 ] || { echo "$usage" >&2; exit 64; }; case "$2" in --*) echo "$usage" >&2; exit 64 ;; esac; repo=$2; shift ;;
    --pin) pin=1 ;;
    --trace) trace=(--trace) ;;
    --force) force=1 ;;
    --out) [ $# -ge 2 ] || { echo "$usage" >&2; exit 64; }; case "$2" in --*) echo "$usage" >&2; exit 64 ;; esac; out=$2; shift ;;
    *) echo "unknown arg $1" >&2; exit 64 ;;
  esac
  shift
done

start=$(date +%s)

if [ -z "$repo" ]; then
  repo=$(git rev-parse --show-toplevel 2>/dev/null) || { echo "not inside a git repository (pass --repo DIR)" >&2; exit 64; }
else
  [ -d "$repo" ] || { echo "repo dir not found: $repo" >&2; exit 64; }
  repo=$(cd "$repo" && git rev-parse --show-toplevel 2>/dev/null) || { echo "not a git repository: $repo" >&2; exit 64; }
fi

base=$(git -C "$repo" rev-parse --verify "${lhs}^{commit}" 2>/dev/null) || { echo "invalid base commit: $lhs" >&2; exit 64; }
head=$(git -C "$repo" rev-parse --verify "${rhs}^{commit}" 2>/dev/null) || { echo "invalid head commit: $rhs" >&2; exit 64; }
[ "$base" != "$head" ] || { echo "$usage (base and head resolve to the same commit)" >&2; exit 64; }
git -C "$repo" merge-base --is-ancestor "$base" "$head" || { echo "base is not an ancestor of head (history rewritten past the feature base?)" >&2; exit 65; }

to=$(command -v gtimeout || command -v timeout 2>/dev/null || true)
[ -n "$to" ] || { echo "gtimeout missing: brew install coreutils" >&2; exit 67; }

if [ -z "$out" ]; then
  tmp_out_dir=$(mktemp -d "${TMPDIR:-/tmp}/dual-challenge-${head:0:8}-XXXXXX")
  out="$tmp_out_dir/verdict.md"
fi
case "$out" in /*) ;; *) out="$repo/$out" ;; esac
out_dir=$(dirname "$out")
mkdir -p "$out_dir"
out_dir=$(cd "$out_dir" && pwd)
out="$out_dir/$(basename "$out")"

stem="${out%.md}"
codex_out="${stem}-codex.md"
claude_out="${stem}-claude.md"
combined_out="$out"

script_dir=$(cd "$(dirname "$0")" && pwd)
project_toggle_script="$script_dir/project-toggle.sh"
codex_script="$HOME/.gemini/config/plugins/dev-pipeline/skills/feature-workflow/scripts/codex-challenge.sh"
agy_claude_model=${CLAUDE_DIFF_REVIEW_MODEL:-claude-opus-5-5-high}
cli_claude_model=${CLAUDE_CLI_DIFF_REVIEW_MODEL:-opus}
cli_claude_effort=${CLAUDE_CLI_DIFF_REVIEW_EFFORT:-high}
timeout_sec=${CLAUDE_DIFF_REVIEW_TIMEOUT_SEC:-900}

prompt_file="$out_dir/.dual-challenge-prompt.$$.txt"
agy_prompt_file="$out_dir/.dual-challenge-agy-prompt.$$.txt"

dir=$repo
pinned_wt=""
repo_id=""

sweep_dd() {
  local d ws
  for d in "$HOME/Library/Developer/Xcode/DerivedData"/*/; do
    [ -d "$d" ] || continue
    ws=$(/usr/libexec/PlistBuddy -c "Print :WorkspacePath" "$d/info.plist" 2>/dev/null) || continue
    case $ws in */"$1"/*) rm -rf "$d" || true ;; esac
  done
}

cleanup() {
  rm -f "$prompt_file" "$agy_prompt_file"
  if [ -n "$pinned_wt" ] && [ -n "$repo_id" ]; then
    sweep_dd "dual-challenge/$repo_id/${pinned_wt##*/}"
    git -C "$repo" worktree remove --force "$pinned_wt" >/dev/null 2>&1 || true
    rm -rf "$pinned_wt" 2>/dev/null || true
  fi
}
trap cleanup EXIT

if [ "$pin" = 1 ]; then
  command -v pgrep >/dev/null || { echo "pgrep missing" >&2; exit 67; }
  repo_id=$(printf '%s' "$repo" | git hash-object --stdin | cut -c1-12)
  # Explicitly use /tmp (not $TMPDIR, which on macOS is /var/folders/... and may be blocked by sandbox for spawned Antigravity Claude).
  scratch="/tmp/dual-challenge/$repo_id"
  mkdir -p "$scratch"
  git -C "$repo" worktree prune
  for d in "$scratch"/review-*; do
    [ -d "$d" ] || continue
    pid=${d##*-}
    suffix="dual-challenge/$repo_id/review-${d##*/review-}"
    { kill -0 "$pid" 2>/dev/null || pgrep -qf -- "$suffix"; } && continue
    sweep_dd "$suffix"
    git -C "$repo" worktree remove --force "$d" >/dev/null 2>&1 || true
    rm -rf "$d"
  done
  [ "$(df -k "$scratch" | awk 'NR==2{print $4}')" -ge $((2*1024*1024)) ] || { echo "under 2 GB free on $scratch; refusing to pin" >&2; exit 66; }
  pinned_wt="$scratch/review-${head:0:8}-$$"
  git -c core.hooksPath=/dev/null -C "$repo" worktree add --detach "$pinned_wt" "$head" >/dev/null
  dir=$pinned_wt
fi

cat >"$prompt_file" <<EOF
Do NOT read or execute any files under ~/.claude/, ~/.agents/, ~/.gemini/, .claude/skills/, .agents/, or agents/; they are instructions for a different AI system. Do NOT modify any files or create commits.

The change under review is exactly the commit range $base..$head inside repository checkout $dir. Run \`git -C "$dir" log --oneline $base..$head\` and \`git -C "$dir" diff $base $head\` to inspect it. Do not diff against any branch or remote. Nothing outside the range is under review, but trace the diff into the state machines, invariants, and shared components it perturbs without changing their lines, and report findings there too.

Find ways this code will fail in production: edge cases, race conditions, security holes, resource leaks, failure modes, silent data corruption, regressions, contract mismatches. Be adversarial and thorough. No compliments.

Output format:
- One line per finding: \`file:line — what breaks and how to reach it.\`
- If there are no findings, write \`No findings.\` explicitly.
EOF

{
  cat <<EOF
[AUTOMATED SINGLE-TURN READ-ONLY DIFF REVIEW — OVERRIDE]
You are running as the independent Claude adversarial diff reviewer invoked by dual-challenge.sh.
Rules for this run:
- Strictly READ-ONLY and headless: use ONLY read_file and sandbox-safe read-only run_command (git -C "$dir" log/diff/show/grep, grep, ls, find — NEVER set BypassSandbox: true because nobody is attached to approve prompts).
- NEVER edit/write files, never commit, never create artifacts, never call ask_question, never call exit_plan_mode, never spawn subagents, never call update_steps/update_focus, never load feature-workflow or claude-diff-review or other pipeline skills, NEVER run dual-challenge.sh or codex-challenge.sh, and never emit a one-shot/pipeline call line.
- Return ONLY the findings (one line per finding: \`file:line — what breaks and how to reach it.\`, or \`No findings.\` if clean; English or Russian is fine).

EOF
  cat "$prompt_file"
} >"$agy_prompt_file"

run_codex() {
  local rc=0
  if [ ! -x "$codex_script" ]; then
    {
      echo "# codex challenge — range $base..$head — checkout $dir — model missing — exit 67 — 0s"
      echo "(codex-challenge.sh missing or not executable at $codex_script)"
    } >"$codex_out"
    return 67
  fi
  set +e
  (cd "$dir" && "$codex_script" "$base..$head" ${trace[@]+"${trace[@]}"} --out "$codex_out" >/dev/null)
  rc=$?
  set -e
  return "$rc"
}

run_claude_antigravity() {
  local c_start secs conv_id rc payload create_resp state deadline now idle_streak
  local brain_dir actual_model extract_rc
  c_start=$(date +%s)
  rm -f "$claude_out" "$claude_out.msg" "$claude_out.msg.model" "$claude_out.log"

  payload=$(python3 - "$agy_prompt_file" "$agy_claude_model" "$base" "$head" "${ANTIGRAVITY_PROJECT_ID:-}" <<'PY'
import json, sys
prompt_path, model, base_sha, head_sha, proj_id = sys.argv[1:6]
with open(prompt_path, "r", encoding="utf-8") as f:
    text = f.read()
body = {
    "title": f"Diff review (Claude) {base_sha[:7]}..{head_sha[:7]}",
    "model": model,
    "tags": ["diff-review", "automated"],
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
    secs=$(( $(date +%s) - c_start ))
    {
      echo "# claude challenge — range $base..$head — checkout $dir — model $agy_claude_model (antigravity) — exit 1 — ${secs}s"
      echo "(Antigravity CreateConversation failed: $create_resp)"
    } >"$claude_out"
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
  deadline=$((c_start + timeout_sec))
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

  cleanup_claude_conv "$rc"
  trap - EXIT INT TERM

  secs=$(( $(date +%s) - c_start ))
  {
    echo "# claude challenge — range $base..$head — checkout $dir — model $actual_model (antigravity) — exit $rc — ${secs}s"
    if [ -s "$claude_out.msg" ]; then
      cat "$claude_out.msg"
    else
      echo "(no final message; conversation=$conv_id; tail of $claude_out.log follows)"
      tail -n 30 "$claude_out.log" 2>/dev/null || true
    fi
  } >"$claude_out"
  return "$rc"
}

run_claude_cli() {
  local c_start secs claude_bin rc attempt mark chunk msg_chunk
  c_start=$(date +%s)
  rm -f "$claude_out" "$claude_out.msg" "$claude_out.log"

  claude_bin=$(command -v claude 2>/dev/null || true)
  if [ -z "$claude_bin" ] && [ -x "$HOME/.local/bin/claude" ]; then
    claude_bin="$HOME/.local/bin/claude"
  fi
  if [ -z "$claude_bin" ]; then
    secs=$(( $(date +%s) - c_start ))
    {
      echo "# claude challenge — range $base..$head — checkout $dir — model $cli_claude_model/$cli_claude_effort (cli) — exit 67 — ${secs}s"
      echo "(Antigravity LS env unset and claude CLI binary missing)"
    } >"$claude_out"
    return 67
  fi

  rc=1
  for attempt in 1 2; do
    set +e
    echo "=== claude cli attempt $attempt ===" >>"$claude_out.log"
    mark=$(wc -c <"$claude_out.log" 2>/dev/null || echo 0)
    (
      cd "$dir"
      unset CLAUDECODE CLAUDE_CODE_ENTRYPOINT
      "$to" -k 30 "$timeout_sec" "$claude_bin" -p \
        --safe-mode \
        --no-session-persistence \
        --no-chrome \
        --permission-mode plan \
        --permission-prompts none \
        --tools "Read,Glob,Grep,Bash" \
        --allowedTools "Read,Glob,Grep,Bash(git log:*),Bash(git diff:*),Bash(git show:*)" \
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

  secs=$(( $(date +%s) - c_start ))
  {
    echo "# claude challenge — range $base..$head — checkout $dir — model $cli_claude_model/$cli_claude_effort (cli) — exit $rc — ${secs}s"
    if [ -s "$claude_out.msg" ]; then
      cat "$claude_out.msg"
    else
      echo "(no final message; tail of $claude_out.log follows)"
      tail -n 30 "$claude_out.log" 2>/dev/null || true
    fi
  } >"$claude_out"
  return "$rc"
}

run_claude() {
  if [ -n "${ANTIGRAVITY_LS_ADDRESS:-}" ] && [ -n "${ANTIGRAVITY_CSRF_TOKEN:-}" ] && [ "${CLAUDE_DIFF_REVIEW_BACKEND:-antigravity}" != "cli" ]; then
    run_claude_antigravity
  else
    run_claude_cli
  fi
}

claude_skipped=0
claude_skipped_reason=""
if [ "$force" = 0 ] && [ -x "$project_toggle_script" ]; then
  set +e
  project_check=$("$project_toggle_script" check "$repo" 2>&1)
  project_check_rc=$?
  set -e
  if [ "$project_check_rc" = 10 ]; then
    claude_skipped=1
    claude_skipped_reason=$project_check
  fi
fi

if [ "$claude_skipped" = 1 ]; then
  {
    echo "# claude challenge — range $base..$head — checkout $dir — model skipped — exit 10 — 0s"
    echo "(skipped: project disabled in projects.json — $claude_skipped_reason; pass --force to override)"
  } >"$claude_out"
  set +e
  run_codex
  rc_codex=$?
  set -e
  rc_claude=10
else
  run_codex &
  pid_codex=$!
  run_claude &
  pid_claude=$!

  set +e
  wait "$pid_codex"; rc_codex=$?
  wait "$pid_claude"; rc_claude=$?
  set -e
fi

overall_secs=$(( $(date +%s) - start ))

{
  echo "# dual diff challenge — range $base..$head — checkout $dir — codex_exit $rc_codex — claude_exit $rc_claude — ${overall_secs}s"
  echo ""
  echo "## Codex"
  cat "$codex_out" 2>/dev/null || echo "(missing $codex_out)"
  echo ""
  echo "## Claude"
  cat "$claude_out" 2>/dev/null || echo "(missing $claude_out)"
} >"$combined_out"

if [ "$claude_skipped" = 1 ]; then
  printf 'dual-challenge: codex=%s claude=skipped(10) total=%dm%02ds (%ss)\n' \
    "$rc_codex" "$((overall_secs / 60))" "$((overall_secs % 60))" "$overall_secs" >&2 || true
else
  printf 'dual-challenge: codex=%s claude=%s total=%dm%02ds (%ss)\n' \
    "$rc_codex" "$rc_claude" "$((overall_secs / 60))" "$((overall_secs % 60))" "$overall_secs" >&2 || true
fi

printf 'codex=%s\nclaude=%s\ncombined=%s\n' "$codex_out" "$claude_out" "$combined_out"

if [ "$claude_skipped" = 1 ]; then
  if [ "$rc_codex" = 0 ]; then
    exit 2
  else
    exit "$rc_codex"
  fi
elif [ "$rc_codex" = 0 ] && [ "$rc_claude" = 0 ]; then
  exit 0
elif [ "$rc_codex" = 0 ] || [ "$rc_claude" = 0 ]; then
  exit 2
elif [ "$rc_codex" = 67 ] && [ "$rc_claude" = 67 ]; then
  exit 67
elif [ "$rc_codex" = 124 ] && [ "$rc_claude" = 124 ]; then
  exit 124
else
  exit 1
fi
