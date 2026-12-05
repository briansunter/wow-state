#!/bin/sh
# launchd wrapper for wow-state-archive.
# Stages the SavedVariables file into Application Support before invoking
# wow-state-archive (avoiding Python TCC restrictions on external /Volumes).
set -eu

BASE="${WOW_STATE_BASE:-$HOME/Library/Application Support/WoWState}"
SRC="${WOW_STATE_SV:-}"
DEST="${WOW_STATE_DEST:-$BASE/history}"
CLI="${WOW_STATE_CLI:-wow-state-archive}"

if [ -z "$SRC" ]; then
  echo "run_archive.sh: WOW_STATE_SV must be set to SavedVariables/WoWState.lua" >&2
  exit 2
fi

mkdir -p "$BASE/incoming"
STAGE="$BASE/incoming/$(basename "$SRC")"

if [ ! -f "$SRC" ]; then
  echo "[$(date '+%Y-%m-%d %H:%M:%S')] no snapshot yet or unreadable: $SRC"
  exit 0
fi

/bin/cp -p "$SRC" "$STAGE" || {
  echo "[$(date '+%Y-%m-%d %H:%M:%S')] cp denied for $SRC (check Full Disk Access for /bin/sh if on an external volume)" >&2
  exit 1
}

exec "$CLI" --source "$STAGE" --dest "$DEST"
