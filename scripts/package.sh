#!/bin/sh
# Package WoWState/ into a clean CurseForge/Wago/manual-install zip under dist/.
set -eu

HERE=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
SRC="$HERE/WoWState"
DIST="$HERE/dist"
VERSION=""

usage() {
  cat <<'EOF'
Usage: scripts/package.sh [--version VERSION]

Packages WoWState/ (WoWState*.toc, WoWState.lua, LICENSE) into
dist/WoWState-<version>.zip.
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --version)
      [ $# -ge 2 ] || { echo "package.sh: --version requires an argument" >&2; exit 2; }
      VERSION="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "package.sh: unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

[ -f "$SRC/WoWState.toc" ] && [ -f "$SRC/WoWState.lua" ] || {
  echo "package.sh: missing $SRC/WoWState.toc or WoWState.lua" >&2
  exit 1
}

if [ -z "$VERSION" ]; then
  VERSION=$(awk -F': *' '/^## Version:/ {print $2; exit}' "$SRC/WoWState.toc" | tr -d '\r')
fi
[ -n "$VERSION" ] || { echo "package.sh: could not determine version" >&2; exit 1; }
VERSION=${VERSION#v}

command -v zip >/dev/null 2>&1 || {
  echo "package.sh: 'zip' command is required" >&2
  exit 1
}

STAGE=$(mktemp -d "${TMPDIR:-/tmp}/wowstate-pkg.XXXXXX")
cleanup() {
  rm -rf "$STAGE"
}
trap cleanup EXIT INT TERM

PKG_DIR="$STAGE/WoWState"
mkdir -p "$PKG_DIR" "$DIST"

for f in "$SRC"/WoWState*.toc "$SRC/WoWState.lua"; do
  [ -f "$f" ] || continue
  cp "$f" "$PKG_DIR/"
done
if [ -f "$HERE/LICENSE" ]; then
  cp "$HERE/LICENSE" "$PKG_DIR/LICENSE"
fi
find "$PKG_DIR" -name '._*' -delete 2>/dev/null || true

OUT_ZIP="$DIST/WoWState-${VERSION}.zip"
rm -f "$OUT_ZIP"
(
  cd "$STAGE"
  COPYFILE_DISABLE=1 zip -r -q "$OUT_ZIP" WoWState
)

echo "Created $OUT_ZIP"
unzip -l "$OUT_ZIP"
if command -v shasum >/dev/null 2>&1; then
  shasum -a 256 "$OUT_ZIP"
elif command -v sha256sum >/dev/null 2>&1; then
  sha256sum "$OUT_ZIP"
fi
