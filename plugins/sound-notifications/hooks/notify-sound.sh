#!/usr/bin/env bash
# Antigravity attention & sound hook wrapper.
# Delegates to attention-bus.py and always exits 0 with valid protojson.

set -u
export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:${PATH:-}"

mode="${1:-stop}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUS_PY="$SCRIPT_DIR/attention-bus.py"

emit_fallback() {
  if [ "$mode" = "ask" ] || [ "$mode" = "artifact" ] || [ "$mode" = "attention" ]; then
    printf '{"decision":"allow"}\n'
  else
    printf '{}\n'
  fi
  exit 0
}

[ -f "$BUS_PY" ] || emit_fallback
command -v python3 >/dev/null 2>&1 || emit_fallback

# Ultra-fast exit for write_file/edit_file when RequestFeedback is not present
if [ "$mode" = "artifact" ]; then
  input="$(cat 2>/dev/null || true)"
  if ! printf '%s' "$input" | grep -qF 'RequestFeedback'; then
    printf '{"decision":"allow"}\n'
    exit 0
  fi
  out="$(printf '%s' "$input" | python3 "$BUS_PY" --mode "$mode" 2>/dev/null || true)"
else
  out="$(python3 "$BUS_PY" --mode "$mode" 2>/dev/null || true)"
fi

if [ -n "$out" ]; then
  printf '%s\n' "$out"
  exit 0
fi

emit_fallback
