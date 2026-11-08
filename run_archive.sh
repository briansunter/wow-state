#!/bin/sh
# launchd wrapper. Under launchd, the Xcode python3 shim is denied (EPERM) on
# /Volumes/*, but /bin/cp is allowed to read the SavedVariables file. So: stage a
# local copy with cp, then run the archiver on the local copy (all state lives in
# ~/Library/Application Support/MuseState, which launchd jobs can write).
BASE="$HOME/Library/Application Support/MuseState"
SRC="${MUSESTATE_SV:-/Volumes/Storage/Games/World of Warcraft/_forever_/WTF/Account/315367748#1/SavedVariables/MuseState5.lua}"
DEST="${MUSESTATE_DEST:-$BASE/history}"
mkdir -p "$BASE/incoming"
STAGE="$BASE/incoming/$(basename "$SRC")"
if [ ! -f "$SRC" ]; then
  echo "[$(date '+%Y-%m-%d %H:%M:%S')] no snapshot yet or unreadable: $SRC (if the file exists, macOS TCC is blocking launchd from /Volumes/Storage: grant Full Disk Access to /bin/sh)"
  exit 0
fi
/bin/cp -p "$SRC" "$STAGE" || { echo "[$(date "+%Y-%m-%d %H:%M:%S")] cp denied: macOS TCC blocks launchd jobs from reading /Volumes/Storage. Grant Full Disk Access to /bin/sh (System Settings > Privacy & Security > Full Disk Access), or run archive_history.py from Terminal." >&2; exit 1; }
exec /usr/bin/python3 "$BASE/archive_history.py" --source "$STAGE" --dest "$DEST"
