# WoWState

**WoWState** (`wow-state`) is a lightweight, zero-UI World of Warcraft addon and stdlib-only Python toolkit that exports your full character state to `SavedVariables` (`WoWStateDB`) so external tools, scripts, and AI assistants can inspect and archive it outside the game.

**Downloads & Directories:** [CurseForge](https://www.curseforge.com/wow/addons/wowstate) · [Wago Addons](https://addons.wago.io/addons/wowstate) · [WoWInterface](https://www.wowinterface.com/downloads/info27347-WoWState.html) · [GitHub Releases](https://github.com/briansunter/wow-state/releases/latest)

## Features

- **Full character snapshot**: identity, `/played` time, location/coordinates/instance, stats, weapon & profession skills, spellbook, talents & Retail specialization, action bars, equipped gear, carried bags, bank contents, active & completed quests, reputations, currencies, buffs/debuffs, macros, mounts, and achievement points.
- **Self-healing & resilient**: every collector section runs inside `xpcall`; `Collect()` is `pcall`-guarded with re-entrancy protection, scheduled timers, and a 30s/180s `OnUpdate` watchdog.
- **Keep-last-good merge**: torn-down logout or early-login collects never overwrite populated character sections with empty/zeroed state, and restricted/secret client values are safely ignored.
- **Multi-flavor TOC support**: ships with multi-TOC manifests for Retail (`Mainline`), Mists of Pandaria Classic (`Mists`), Cataclysm Classic (`Cata`), TBC Classic (`TBC`), Classic Era (`Vanilla`), and custom `16001` builds.
- **Zero-dependency Python CLI & archiver**: parses WoW's Lua `SavedVariables` (including `\ddd` UTF-8 byte escapes and long strings) using only Python's standard library, with auto-discovery, `--summary`, `--section`, `--arrays`, and idempotent snapshot archiving with JSON sidecars.
- **Backward-compatible**: the Python parser and reader continue to read legacy `MuseStateDB` through `MuseState6DB` files seamlessly.
- **Project-local AI skill**: includes `.agents/skills/wow-state/` so coding assistants in this repo know how to discover, query, and interpret character snapshots.

## Installation

### 1. Install the WoW Addon

#### Option A: Addon Manager / Directory
Install **WoWState** directly from:
- **CurseForge**: https://www.curseforge.com/wow/addons/wowstate
- **Wago Addons**: https://addons.wago.io/addons/wowstate
- **WoWInterface**: https://www.wowinterface.com/downloads/info27347-WoWState.html

#### Option B: Release ZIP (manual install)
Download `WoWState-<version>.zip` from [GitHub Releases](https://github.com/briansunter/wow-state/releases/latest) and extract the `WoWState/` folder into your `Interface/AddOns/` directory.

#### Option C: Install from source
```sh
sh scripts/install.sh
```

Or specify your AddOns directory explicitly:
```sh
sh scripts/install.sh --addons "/path/to/World of Warcraft/_retail_/Interface/AddOns"
```

Pass `--remove-legacy` if upgrading from older `MuseState*` / `MuseProbe` addon folders.

### 2. Install the Python CLI (optional)

`wow-state` uses only the Python 3.10+ standard library. You can install the CLI tools (`wow-state` and `wow-state-archive`) with `pip` or `pipx`:

```sh
pip install .
```

Or run directly from the repository without installing:
```sh
PYTHONPATH=src python3 -m wow_state --summary
```

## In-Game Slash Commands

- `/wowstate` or `/wstate` — refresh the character snapshot immediately (flushes to disk on `/reload` or logout)
- `/wowstate status` — print addon version, load count, collect counts, and last collect status
- `/wowstate help` — show slash command usage

## Python CLI Usage

### Inspect SavedVariables (`wow-state`)

```sh
# Discover SavedVariables files on this machine
wow-state --discover

# List characters in the SavedVariables file
wow-state --list

# Print a compact human-readable summary of the latest character
wow-state --summary

# Target a specific character or summarize all characters
wow-state --summary --character "Lyra"
wow-state --summary --all

# Query a single section as clean JSON arrays
wow-state --section inventory --arrays
wow-state --section equipment --arrays
wow-state --section questLog --arrays

# Dump the entire parsed SavedVariables file as JSON
wow-state --arrays path/to/SavedVariables/WoWState.lua
```

Environment variables:
- `WOW_STATE_SV`: explicit path to `WoWState.lua` (also supports legacy `MUSESTATE_SV`)
- `WOW_DIR`: additional World of Warcraft root directory to scan during `--discover`

### Archive Snapshot History (`wow-state-archive`)

World of Warcraft overwrites `SavedVariables/WoWState.lua` on every `/reload` or logout. Archive changed snapshots along with validated `.json` sidecars:

```sh
wow-state-archive --dest ./history
```

The archiver hashes only the Lua data portion (ignoring any optional bootstrap carrier), writes atomically, and skips unchanged files.

## AI Skill

This repository includes a project-local AI skill at [`.agents/skills/wow-state/SKILL.md`](.agents/skills/wow-state/SKILL.md) with schema documentation at [`.agents/skills/wow-state/references/schema.md`](.agents/skills/wow-state/references/schema.md).

## Packaging & Extras

- **Package addon ZIP**: `sh scripts/package.sh` writes `dist/WoWState-<version>.zip` (with `WoWState*.toc`, `WoWState.lua`, and `LICENSE`) and prints its SHA-256 checksum. Also includes `.pkgmeta` and `BigWigsMods/packager` automation in [`.github/workflows/release.yml`](.github/workflows/release.yml) (set optional `CF_API_KEY`, `WAGO_API_TOKEN`, and `WOWI_API_TOKEN` repository secrets to publish to CurseForge, Wago Addons, and WoWInterface on `v*` tag pushes).
- **macOS `launchd` templates**: see [`extras/launchd/README.md`](extras/launchd/README.md) for scheduled background archiving.
- **Custom-client SavedVariables carrier**: see [`extras/sv-carrier/README.md`](extras/sv-carrier/README.md) (only needed for private/custom clients that pin addon files after first load).

## Development & Testing

```sh
# Run the Lua test harness under both LuaJIT (Lua 5.1) and Lua 5.4
luajit tests/lua/harness.lua
lua tests/lua/harness.lua

# Run the Python test suite
python3 -m pytest -v

# Lint shell scripts
shellcheck scripts/*.sh extras/sv-carrier/*.sh extras/launchd/*.sh
```

## License

MIT License — see [LICENSE](LICENSE).
