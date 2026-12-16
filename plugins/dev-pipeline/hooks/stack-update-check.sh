#!/usr/bin/env bash
# Antigravity SessionStart hook: checks once per 24h for newer commits on
# PerLoy/antigravity-harness-kit (master) compared to the baseline SHA recorded in
# .upstream-state/installed.
#
# Strict Antigravity protojson output contract:
#   - No news / offline / disabled -> "{}"
#   - Update available -> {"injectSteps":[{"systemMessage":{"systemMessage":"...","metadata":{"user_markdown":"..."}}}]}
# Never blocks or slows session startup: always exit 0, stderr silenced, curl timeouts 3s + 2s.

set -u
cat >/dev/null 2>&1 || true

ROOT="${PLUGIN_ROOT:-$(cd "$(dirname "$0")/.." && pwd)}"
STATE="$ROOT/.upstream-state"

noop() {
  printf '{}\n'
  exit 0
}

is_sha() { [[ "$1" =~ ^[0-9a-f]{40}$ ]]; }

slurp() {
  local v=
  IFS= read -r -d '' v 2>/dev/null < "$2" || true
  while [[ "$v" == *$'\n' ]]; do v="${v%$'\n'}"; done
  printf -v "$1" %s "$v"
}

[ -e "$STATE/disabled" ] && noop
[ -f "$STATE/installed" ] || noop

slurp installed "$STATE/installed"
is_sha "$installed" || noop

last_check=0
if [ -f "$STATE/last-check" ]; then
  slurp last_check "$STATE/last-check"
fi
case "$last_check" in
  *[!0-9]*|'') last_check=0 ;;
esac

now="${EPOCHSECONDS:-$(date +%s)}"
if [ $((now - 10#$last_check)) -ge 86400 ] \
  && { echo "$now" > "$STATE/last-check"; } 2>/dev/null; then
  remote="$(curl -sfm 3 -H 'Accept: application/vnd.github.sha' \
    "https://api.github.com/repos/PerLoy/antigravity-harness-kit/commits/master" 2>/dev/null || true)"
  if is_sha "$remote"; then
    { echo "$installed $remote -" > "$STATE/remote"; } 2>/dev/null || true
    if [ "$remote" != "$installed" ]; then
      count="$(curl -sfm 2 "https://api.github.com/repos/PerLoy/antigravity-harness-kit/compare/${installed}...${remote}?per_page=1" 2>/dev/null \
        | grep -oE '"ahead_by": *[0-9]+' | head -1 | grep -oE '[0-9]+$' || true)"
      [ -n "$count" ] && { echo "$installed $remote $count" > "$STATE/remote"; } 2>/dev/null || true
    fi
  fi
fi

polled_for="" remote="" count=""
if [ -f "$STATE/remote" ]; then
  read -r polled_for remote count 2>/dev/null < "$STATE/remote" || true
fi

if [ "$polled_for" = "$installed" ] && is_sha "$remote" && [ "$remote" != "$installed" ] \
  && [[ "$count" =~ ^(-|[0-9]+)$ ]] && [ "$count" != 0 ]; then
  from="${installed:0:7}"
  to="${remote:0:7}"
  case "$count" in
    1) what_en="1 new change"; what_ru="1 новое изменение" ;;
    -) what_en="updates available"; what_ru="доступны обновления" ;;
    *) what_en="$count new changes"; what_ru="$count новых изменений" ;;
  esac
  sys_msg="dev-pipeline upstream (PerLoy/antigravity-harness-kit): $what_en ($from -> $to). Use dev-pipeline:stack-update when the user asks to update."
  user_md="**dev-pipeline**: в \`PerLoy/antigravity-harness-kit\` — $what_ru (\`$from\` → \`$to\`). Напиши «обнови стек» (\`dev-pipeline:stack-update\`), чтобы посмотреть изменения и перенести нужные."
  printf '{"injectSteps":[{"systemMessage":{"systemMessage":"%s","metadata":{"user_markdown":"%s"}}}]}\n' \
    "$sys_msg" "$user_md"
  exit 0
fi

noop
