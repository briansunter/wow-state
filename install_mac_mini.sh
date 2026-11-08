#!/bin/sh
# Install MuseState5 into the Mac mini's WoW: Forever client and remove the
# superseded Muse addons. Idempotent: safe to re-run.
#
#   sh install_mac_mini.sh
#
# The client pins/ignores addon files that change after first load, so this
# never edits an installed addon in place: it copies the repo's MuseState5
# folder and verifies byte identity afterwards.
set -e

HERE=$(cd "$(dirname "$0")" && pwd)
SRC="$HERE/MuseState5"
ADDONS="${MUSESTATE_ADDONS:-/Volumes/Storage/Games/World of Warcraft/_forever_/Interface/AddOns}"

[ -d "$ADDONS" ] || { echo "AddOns folder not found: $ADDONS" >&2; exit 1; }
[ -f "$SRC/MuseState5.lua" ] && [ -f "$SRC/MuseState5.toc" ] || {
  echo "missing $SRC/MuseState5.lua or .toc" >&2; exit 1
}

mkdir -p "$ADDONS/MuseState5"
cp "$SRC/MuseState5.lua" "$SRC/MuseState5.toc" "$ADDONS/MuseState5/"
chmod 777 "$ADDONS/MuseState5" "$ADDONS/MuseState5/MuseState5.lua" "$ADDONS/MuseState5/MuseState5.toc"

# Remove exactly the superseded Muse addons. MuseState/MuseState2-era leftovers
# live outside Interface/AddOns (AddOns-disabled-musestate) and are not loaded.
for d in MuseState3 MuseState4 MuseProbe; do
  rm -rf "$ADDONS/$d"
done

status=0
for f in MuseState5.lua MuseState5.toc; do
  repo=$(shasum -a 256 "$SRC/$f" | cut -d' ' -f1)
  inst=$(shasum -a 256 "$ADDONS/MuseState5/$f" | cut -d' ' -f1)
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
