#!/bin/sh
# Re-attach the MuseState6 bootstrap to its SavedVariables after each client
# save. Installed to ~/Library/Application Support/MuseState/ and run by
# dev.briansunter.musestate-svbootstrap (WatchPaths + 15 s interval).
#
# Writing to /Volumes from a launchd job requires Full Disk Access for /bin/sh
# (System Settings > Privacy & Security > Full Disk Access). Without it the job
# exits silently; run this script from Terminal after a session instead.
SV="/Volumes/Storage/Games/World of Warcraft/_forever_/WTF/Account/315367748#1/SavedVariables/MuseState6.lua"
BOOT="$HOME/Library/Application Support/MuseState/bootstrap.lua"
LOG="$HOME/Library/Logs/musestate-bootstrap.log"
[ -f "$BOOT" ] || exit 0
[ -f "$SV" ] || exit 0
if [ "${MUSESTATE_FORCE:-0}" != "1" ] && pgrep -f "/World of Warcraft.app/Contents/MacOS/World of Warcraft" >/dev/null 2>&1; then exit 0; fi
grep -q "MUSE_BOOTSTRAP_V1" "$SV" 2>/dev/null && exit 0
cp -p "$SV" "$HOME/Library/Application Support/MuseState/MuseState6.lua.data" 2>/dev/null || exit 0
printf '\n\n' >> "$SV" 2>/dev/null || exit 0
cat "$BOOT" >> "$SV" 2>/dev/null || exit 0
echo "[$(date '+%Y-%m-%d %H:%M:%S')] bootstrap attached ($(wc -c < "$SV" | tr -d ' ') bytes)" >> "$LOG"
