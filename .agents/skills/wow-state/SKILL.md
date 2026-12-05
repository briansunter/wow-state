---
name: wow-state
description: Inspect, query, summarize, and archive World of Warcraft character snapshots exported by the WoWState addon (WoWStateDB and legacy MuseState*DB SavedVariables). Use when the user asks about their WoW character level, gear, bags, bank, gold, quests, professions, recipes, spells, talents, stats, reputations, or wants to export/archive WoW SavedVariables.
---

# WoWState Skill

Read and interpret live World of Warcraft character state from `WoWState` SavedVariables without modifying the game files.

## CLI Invocation

If `wow-state` is installed in the environment, run `wow-state`; otherwise run directly from the repo with:

```sh
PYTHONPATH=src python3 -m wow_state ...
```

## Standard Workflow

### 1. Discover SavedVariables files

Locate active `WoWState.lua` (or legacy `MuseState*.lua`) files sorted newest-first:

```sh
PYTHONPATH=src python3 -m wow_state --discover
```

Or specify a path explicitly (or via `WOW_STATE_SV`).

### 2. List characters or read a summary

```sh
# List all characters stored in the file
PYTHONPATH=src python3 -m wow_state --list

# Human-readable digest of the latest character
PYTHONPATH=src python3 -m wow_state --summary

# Target a specific character (by name or "Name - Realm")
PYTHONPATH=src python3 -m wow_state --summary --character "Lyra"

# Summarize all characters
PYTHONPATH=src python3 -m wow_state --summary --all
```

### 3. Query specific sections as structured JSON

Use `--section <name> --arrays` to get clean JSON arrays for a single section instead of dumping the whole file:

```sh
PYTHONPATH=src python3 -m wow_state --section inventory --arrays
PYTHONPATH=src python3 -m wow_state --section equipment --arrays
PYTHONPATH=src python3 -m wow_state --section questLog --arrays
PYTHONPATH=src python3 -m wow_state --section skills --arrays
PYTHONPATH=src python3 -m wow_state --section bank --arrays
PYTHONPATH=src python3 -m wow_state --section recipes --arrays
PYTHONPATH=src python3 -m wow_state --section debug
```

For full field details, see [references/schema.md](references/schema.md).

### 4. Archive snapshot history

Because WoW overwrites `SavedVariables/WoWState.lua` on every `/reload` or logout, archive changed snapshots with JSON sidecars:

```sh
PYTHONPATH=src python3 -m wow_state.archive --dest history/
```

## Interpreting Snapshot Health & Game Caveats

Always check snapshot metadata before concluding that missing or empty data reflects real in-game state:

1. **SavedVariables flush timing**: WoW writes `SavedVariables/WoWState.lua` to disk only on `/reload`, logout, or clean client exit. If the player is currently logged in and changed gear or quests recently, ask them to `/reload` in-game (or run `/wowstate` then `/reload`) before re-reading.
2. **Degraded / Partial collects**: Check `degraded`, `liveSignals`/`liveSignalsMax`, `dataAtText` vs `collectedAtText`, and `keptFromPrevious`.
   - When `degraded` is `true` (e.g. client teardown or early login), `WoWState` preserves populated sections from the previous good collect (`dataAtText` shows when that data was actually captured).
3. **Section diagnostics (`diag`)**: Check `diag.<section>._ok`. If `_ok` is `false`, `_error` explains why that section failed; if an API probe shows `"MISSING"`, that WoW client flavor lacks that API.
4. **Opportunistic sections**:
   - **`recipes`**: Populated only when the player opens a profession window (`TRADE_SKILL_SHOW`).
   - **`bank`**: Populated when the player opens the bank (`BANKFRAME_OPENED`), then carried forward across subsequent collects with `bankCapturedAt` showing when the bank was last scanned.
   - **`character.playtime`**: Populated asynchronously after `TIME_PLAYED_MSG` arrives from the server.
5. **Load stamp (`debug`)**: `debug.loads`, `debug.lastLoadAtText`, `debug.collects`, `debug.collectsFailed`, and `debug.attempts` distinguish a client load issue from a runtime collect error.
