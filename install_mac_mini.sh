#!/bin/sh
# Install MuseState6 into the Mac mini's WoW: Forever client and remove the
# superseded Muse addons. Idempotent: safe to re-run.
#
#   sh install_mac_mini.sh
#
# The client pins/ignores addon files that change after first load, so this
# never edits an installed addon in place: it copies the repo's MuseState6
# folder and verifies byte identity afterwards.
set -e

HERE=$(cd "$(dirname "$0")" && pwd)
SRC="$HERE/MuseState6"
ADDONS="${MUSESTATE_ADDONS:-/Volumes/Storage/Games/World of Warcraft/_forever_/Interface/AddOns}"

[ -d "$ADDONS" ] || { echo "AddOns folder not found: $ADDONS" >&2; exit 1; }
[ -f "$SRC/MuseState6.lua" ] && [ -f "$SRC/MuseState6.toc" ] || {
  echo "missing $SRC/MuseState6.lua or .toc" >&2; exit 1
}

mkdir -p "$ADDONS/MuseState6"
cp "$SRC/MuseState6.lua" "$SRC/MuseState6.toc" "$ADDONS/MuseState6/"
chmod 777 "$ADDONS/MuseState6" "$ADDONS/MuseState6/MuseState6.lua" "$ADDONS/MuseState6/MuseState6.toc"

# Remove exactly the superseded Muse addons. MuseState/MuseState2-era leftovers
# live outside Interface/AddOns (AddOns-disabled-musestate) and are not loaded.
for d in MuseState3 MuseState4 MuseState5 MuseProbe; do
  rm -rf "$ADDONS/$d"
done

# --- SavedVariables carrier -------------------------------------------------
# The client stops executing a fresh addon's Lua after its first session, so
# the collector is also carried by the addon's SavedVariables file, which the
# client still executes every session. This installs the re-attach agent and
# seeds the current SV file if it exists.
B="$HOME/Library/Application Support/MuseState"
SV="${MUSESTATE_SV:-/Volumes/Storage/Games/World of Warcraft/_forever_/WTF/Account/315367748#1/SavedVariables/MuseState6.lua}"
sh "$HERE/make_bootstrap.sh"
mkdir -p "$B"
cp "$HERE/bootstrap.lua" "$B/bootstrap.lua"
cp "$HERE/sv_bootstrap.sh" "$B/sv_bootstrap.sh"
chmod +x "$B/sv_bootstrap.sh"
cp "$HERE/musestate-svbootstrap.plist" "$HOME/Library/LaunchAgents/dev.briansunter.musestate-svbootstrap.plist"
launchctl bootout "gui/$(id -u)/dev.briansunter.musestate-svbootstrap" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$HOME/Library/LaunchAgents/dev.briansunter.musestate-svbootstrap.plist" || true
if [ -f "$SV" ] && ! pgrep -f "/World of Warcraft.app/Contents/MacOS/World of Warcraft" >/dev/null 2>&1; then
  if ! grep -q MUSE_BOOTSTRAP_V1 "$SV"; then
    printf '\n\n' >> "$SV"
    cat "$B/bootstrap.lua" >> "$SV"
  fi
fi

status=0
for f in MuseState6.lua MuseState6.toc; do
  repo=$(shasum -a 256 "$SRC/$f" | cut -d' ' -f1)
  inst=$(shasum -a 256 "$ADDONS/MuseState6/$f" | cut -d' ' -f1)
  if [ "$repo" = "$inst" ]; then
    printf 'OK   %-16s %s\n' "$f" "$repo"
  else
    printf 'FAIL %-16s repo=%s inst=%s\n' "$f" "$repo" "$inst" >&2
    status=1
  fi
done

echo "Muse addons now in $ADDONS:"
ls -1 "$ADDONS" | grep -i '^Muse' || true
exit $status
