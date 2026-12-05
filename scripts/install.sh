#!/bin/sh
# Install WoWState into a World of Warcraft Interface/AddOns directory.
# Idempotent: copies WoWState/ files and verifies SHA-256 checksums.
set -eu

HERE=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
SRC="$HERE/WoWState"
ADDONS="${WOW_ADDONS_DIR:-}"
REMOVE_LEGACY=0

usage() {
  cat <<'EOF'
Usage: scripts/install.sh [--addons DIR] [--remove-legacy]

Options:
  --addons DIR       Target Interface/AddOns directory (or set WOW_ADDONS_DIR)
  --remove-legacy    Remove superseded MuseState3/4/5/6/MuseProbe folders if present
  -h, --help         Show this help message
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --addons)
      [ $# -ge 2 ] || { echo "install.sh: --addons requires a directory argument" >&2; exit 2; }
      ADDONS="$2"
      shift 2
      ;;
    --remove-legacy)
      REMOVE_LEGACY=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "install.sh: unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

sha256_file() {
  if command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$1" | awk '{print $1}'
  elif command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  else
    echo ""
  fi
}

discover_addons_dirs() {
  for root in \
    "${WOW_DIR:-}" \
    "/Applications/World of Warcraft" \
    "$HOME/Applications/World of Warcraft" \
    "$HOME/Games/World of Warcraft" \
    "$HOME/Games/battlenet/drive_c/Program Files (x86)/World of Warcraft" \
    /Volumes/*/Games/"World of Warcraft"
  do
    [ -n "$root" ] || continue
    [ -d "$root" ] || continue
    for flavor in _retail_ _classic_ _classic_era_ _classic_ptr_ _forever_ _ptr_ _beta_; do
      cand="$root/$flavor/Interface/AddOns"
      [ -d "$cand" ] && printf '%s\n' "$cand"
    done
  done
}

if [ -z "$ADDONS" ]; then
  matches=""
  count=0
  while IFS= read -r dir; do
    [ -n "$dir" ] || continue
    matches="${matches}${matches:+
}${dir}"
    count=$((count + 1))
  done <<EOF
$(discover_addons_dirs)
EOF
  if [ "$count" -eq 0 ]; then
    echo "install.sh: no WoW Interface/AddOns directory found. Pass --addons DIR." >&2
    exit 1
  elif [ "$count" -gt 1 ]; then
    echo "install.sh: multiple AddOns directories found; pass --addons DIR:" >&2
    printf '  %s\n' "$matches" | sed 's/^/  /' >&2
    exit 1
  fi
  ADDONS="$matches"
fi

[ -d "$ADDONS" ] || { echo "install.sh: AddOns directory not found: $ADDONS" >&2; exit 1; }
[ -f "$SRC/WoWState.lua" ] && [ -f "$SRC/WoWState.toc" ] || {
  echo "install.sh: missing WoWState addon sources in $SRC" >&2
  exit 1
}

DEST="${ADDONS:?}/WoWState"
mkdir -p "$DEST"
chmod 755 "$DEST"

for f in "$SRC"/WoWState*.toc "$SRC/WoWState.lua"; do
  [ -f "$f" ] || continue
  base=$(basename "$f")
  cp "$f" "$DEST/$base"
  chmod 644 "$DEST/$base"
done

if [ -f "$HERE/LICENSE" ]; then
  cp "$HERE/LICENSE" "$DEST/LICENSE"
  chmod 644 "$DEST/LICENSE"
fi

if [ "$REMOVE_LEGACY" -eq 1 ]; then
  for legacy in MuseState MuseState2 MuseState3 MuseState4 MuseState5 MuseState6 MuseProbe; do
    if [ -d "${ADDONS:?}/$legacy" ]; then
      rm -rf "${ADDONS:?}/$legacy"
      echo "Removed legacy addon folder: $ADDONS/$legacy"
    fi
  done
fi

status=0
for f in "$SRC"/WoWState*.toc "$SRC/WoWState.lua"; do
  [ -f "$f" ] || continue
  base=$(basename "$f")
  repo_hash=$(sha256_file "$f")
  inst_hash=$(sha256_file "$DEST/$base")
  if [ -z "$repo_hash" ]; then
    printf 'OK   %-24s (installed, sha256 tool unavailable)\n' "$base"
  elif [ "$repo_hash" = "$inst_hash" ]; then
    printf 'OK   %-24s %s\n' "$base" "$repo_hash"
  else
    printf 'FAIL %-24s repo=%s inst=%s\n' "$base" "$repo_hash" "$inst_hash" >&2
    status=1
  fi
done

exit "$status"
