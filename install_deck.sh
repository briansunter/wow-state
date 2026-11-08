#!/bin/sh
# Install MuseState6 on the Steam Deck (Lutris/Wine Forever prefix) and remove
# the superseded Muse addons, then print both sides' sha256 for verification.
# Run from the repo root. Requires Tailscale SSH to the Deck
# (open the login.tailscale.com/a/... URL ssh prints on first use).
set -e
H=deck@steamdeck.taild80340.ts.net
D='/home/deck/Games/battlenet/drive_c/Program Files (x86)/World of Warcraft/_forever_/Interface/AddOns'

COPYFILE_DISABLE=1 tar -C MuseState6/.. -cf - MuseState6 \
  | ssh "$H" "tar -C '$D' -xf - && rm -rf '$D/MuseState3' '$D/MuseState4' '$D/MuseState5' '$D/MuseProbe'"

ssh "$H" "/usr/bin/find '$D/MuseState6' -name '._*' -delete; cd '$D/MuseState6' && sha256sum MuseState6.lua MuseState6.toc; echo '--- Muse dirs:'; ls -1d '$D'/Muse*"
echo '--- repo:'
( cd MuseState6 && shasum -a 256 MuseState6.lua MuseState6.toc )
