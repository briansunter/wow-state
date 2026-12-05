#!/bin/sh
# Generate a bootstrap.lua carrier block from WoWState/WoWState.lua.
set -eu

HERE=$(CDPATH='' cd -- "$(dirname -- "$0")/../.." && pwd)
SRC="$HERE/WoWState/WoWState.lua"
OUT="${WOW_STATE_BOOT:-$HERE/bootstrap.lua}"

usage() {
  cat <<'EOF'
Usage: extras/sv-carrier/make_bootstrap.sh [--out PATH]

Wraps WoWState/WoWState.lua in pcall(function() ... end) prefixed with the
WOWSTATE_BOOTSTRAP_V1 marker so it can be appended to SavedVariables/WoWState.lua
on custom clients that pin addon files after first load.
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --out)
      [ $# -ge 2 ] || { echo "make_bootstrap.sh: --out requires a file path" >&2; exit 2; }
      OUT="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "make_bootstrap.sh: unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

[ -f "$SRC" ] || { echo "make_bootstrap.sh: source not found: $SRC" >&2; exit 1; }
mkdir -p "$(dirname "$OUT")"

{
  printf '%s\n' '-- WOWSTATE_BOOTSTRAP_V1 (generated from WoWState/WoWState.lua; do not edit by hand)'
  printf '%s\n' 'pcall(function()'
  cat "$SRC"
  printf '%s\n' 'end)'
} > "$OUT"

if command -v luajit >/dev/null 2>&1; then
  luajit -bl "$OUT" >/dev/null
  echo "Generated and verified (luajit): $OUT ($(wc -l < "$OUT" | tr -d ' ') lines)"
elif command -v lua >/dev/null 2>&1; then
  lua -e "assert(loadfile([[$OUT]]))"
  echo "Generated and verified (lua): $OUT ($(wc -l < "$OUT" | tr -d ' ') lines)"
else
  echo "Generated: $OUT ($(wc -l < "$OUT" | tr -d ' ') lines)"
fi
