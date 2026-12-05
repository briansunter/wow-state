# macOS LaunchAgent Templates (`extras/launchd`)

Optional macOS `launchd` templates for automatically archiving changed `WoWState.lua` snapshots (and optionally re-attaching the SavedVariables bootstrap carrier for clients that pin addons).

## Setup

1. Install the `wow-state` Python package (e.g. `pipx install .` or `pip install --user .`).
2. Copy `run_archive.sh` (and optionally `extras/sv-carrier/sv_bootstrap.sh` + `bootstrap.lua`) to `~/Library/Application Support/WoWState/`.
3. Render `wowstate-history.plist.tmpl` by replacing the placeholders:
   - `__LABEL_PREFIX__` (e.g. `com.example`)
   - `__HOME__` (your `$HOME` path)
   - `__SV_PATH__` (full path to `WTF/Account/<ACCOUNT>/SavedVariables/WoWState.lua`)
   - `__SCRIPT_PATH__` (full path to `run_archive.sh` or `sv_bootstrap.sh`)
4. Install into `~/Library/LaunchAgents/` and load with `launchctl bootstrap "gui/$(id -u)" <plist>`.

## External Volume Permissions (macOS TCC)

If your World of Warcraft directory lives on an external drive under `/Volumes/...`, macOS TCC blocks `launchd` jobs from reading or writing `/Volumes` unless `/bin/sh` is granted **Full Disk Access** (`System Settings -> Privacy & Security -> Full Disk Access`).

`run_archive.sh` stages the SavedVariables file with `/bin/cp` into `~/Library/Application Support/WoWState/incoming/` before invoking `wow-state-archive`, avoiding Python's separate TCC restrictions when `/bin/sh` has Full Disk Access.
