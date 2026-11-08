#!/bin/sh
# Generate bootstrap.lua from MuseState6/MuseState6.lua.
#
# The Forever client stops executing a freshly installed addon's Lua after its
# first session, but it still loads (and *executes*) the addon's SavedVariables
# file every session. bootstrap.lua is the collector source wrapped so it can be
# appended to MuseState6.lua (the SavedVariables file); sv_bootstrap.sh re-appends
# it after every client save.
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
OUT="$HERE/bootstrap.lua"
{
  echo '-- MUSE_BOOTSTRAP_V1 (generated from MuseState6/MuseState6.lua; do not edit by hand)'
  echo '-- The Forever client stops executing a fresh addon'"'"'s Lua after its first session,'
  echo '-- but it still loads (and executes) its SavedVariables every session. This'
  echo '-- block turns the SV file into the carrier. Regenerate with make_bootstrap.sh.'
  echo 'pcall(function()'
  cat "$HERE/MuseState6/MuseState6.lua"
  echo 'end)'
} > "$OUT"
if command -v luajit >/dev/null 2>&1; then
  luajit -bl "$OUT" >/dev/null
  echo "bootstrap.lua generated and parses ($(wc -l < "$OUT" | tr -d ' ') lines)"
else
  echo "bootstrap.lua generated ($(wc -l < "$OUT" | tr -d ' ') lines; luajit not available for parse check)"
fi
