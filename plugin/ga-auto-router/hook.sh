#!/bin/sh
# ga-auto-router PreInvocation + Stop hook launcher (fail-open, zero hang).

EVENT="${1:-PreInvocation}"
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)

fallback() {
  if [ "$EVENT" = "Stop" ]; then
    printf '%s' '{"decision":"allow"}'
  else
    printf '%s' '{"injectSteps":[]}'
  fi
  exit 0
}

NODE_BIN=""
if command -v node >/dev/null 2>&1; then
  NODE_BIN=$(command -v node)
else
  for cand in /opt/homebrew/bin/node /usr/local/bin/node "$HOME/.local/bin/node"; do
    if [ -x "$cand" ]; then NODE_BIN="$cand"; break; fi
  done
fi

[ -z "$NODE_BIN" ] && fallback
[ -f "$HERE/hook.mjs" ] || fallback

OUT=$("$NODE_BIN" "$HERE/hook.mjs" "$EVENT" 2>/dev/null)
[ -z "$OUT" ] && fallback

printf '%s' "$OUT"
exit 0
