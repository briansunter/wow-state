#!/bin/sh
# Re-attach the WoWState bootstrap carrier to SavedVariables/WoWState.lua
# after the WoW client writes a fresh snapshot.
set -eu

SV="${WOW_STATE_SV:-}"
BOOT="${WOW_STATE_BOOT:-$HOME/Library/Application Support/WoWState/bootstrap.lua}"
LOG="${WOW_STATE_LOG:-$HOME/Library/Logs/wowstate-bootstrap.log}"

if [ -z "$SV" ]; then
  echo "sv_bootstrap.sh: WOW_STATE_SV must be set to SavedVariables/WoWState.lua" >&2
  exit 2
fi

[ -f "$BOOT" ] || exit 0
[ -f "$SV" ] || exit 0

if [ "${WOW_STATE_FORCE:-0}" != "1" ] && pgrep -f "/World of Warcraft.app/Contents/MacOS/World of Warcraft" >/dev/null 2>&1; then
  exit 0
fi

if grep -q "WOWSTATE_BOOTSTRAP_V1" "$SV" 2>/dev/null; then
  exit 0
fi

mkdir -p "$(dirname "$LOG")"
TMP_SV=$(mktemp "${SV}.XXXXXX")
cleanup() {
  rm -f "$TMP_SV"
}
trap cleanup EXIT INT TERM

cat "$SV" > "$TMP_SV"
printf '\n\n' >> "$TMP_SV"
cat "$BOOT" >> "$TMP_SV"
mv "$TMP_SV" "$SV"

echo "[$(date '+%Y-%m-%d %H:%M:%S')] bootstrap attached ($(wc -c < "$SV" | tr -d ' ') bytes)" >> "$LOG"
