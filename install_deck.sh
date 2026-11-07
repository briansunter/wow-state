#!/bin/sh
# Install MuseState4 on the Steam Deck (leaves MuseState3 untouched). Run from the repo root.
# Requires a completed Tailscale SSH check (open the login.tailscale.com/a/... URL ssh prints).
set -e
H=deck@steamdeck.taild80340.ts.net
D='/home/deck/Games/battlenet/drive_c/Program Files (x86)/World of Warcraft/_forever_/Interface/AddOns'
COPYFILE_DISABLE=1 tar -C MuseState4/.. -cf - MuseState4 | ssh "$H" "/usr/bin/tar -C '$D' -xf -"
ssh "$H" "/usr/bin/find '$D/MuseState4' -name '._*' -delete; cd '$D/MuseState4' && /usr/bin/sha256sum MuseState4.lua MuseState4.toc; /usr/bin/ls -d '$D'/MuseState*"
( cd MuseState4 && shasum -a 256 MuseState4.lua MuseState4.toc )
