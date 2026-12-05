---
name: wow-state
description: Inspect, query, summarize, and archive World of Warcraft character snapshots exported by the WoWState addon (WoWStateDB SavedVariables). Use when the user asks about their WoW character level, gear, bags, bank, gold, quests, professions, recipes, spells, talents, stats, reputations, or wants to export/archive WoW SavedVariables.
---

# WoWState Skill

Read and interpret live World of Warcraft character state from `WoWState` SavedVariables without modifying the game files.

## CLI Invocation

Prefer `wow-state` if installed, `uvx wow-state` from anywhere, or run directly from the repo:

```sh
wow-state ...                          # if installed (pip/pipx/uv tool)
uvx wow-state ...                      # zero-install from PyPI
PYTHONPATH=src python3 -m wow_state ... # from a local repo checkout
```

## Standard Workflow

### 1. Inspect character state (default compact JSON or `--only`)

By default, `wow-state` auto-discovers the newest `WoWState.lua` and prints a single-line, token-efficient JSON digest containing `wowVersion`/`wowInterface`, freshness metadata, self-describing stats, gear names/slots/iLvls, aggregated bag/bank items, learned recipes, collapsed spellbook, quests, talents, macros, reputations (`bar`/`barMax`), PvP, endgame, and pet state (with raw hyperlink escape codes, zero-valued noise, and diagnostics stripped). Pass `--only` when you only need specific sections to save even more tokens:

```sh
# Compact AI-ready JSON digest for the active character (default)
wow-state

# Request only specific sections (always includes snapshot freshness & WoW version)
wow-state --only character,stats,equipment
wow-state --only inventory,bank,recipes

# Target a specific character, pretty-print, or export all characters
wow-state --character "Lyra"
wow-state --indent 2
wow-state --all

# List all characters stored in the file or discover SavedVariables files
wow-state --list
wow-state --discover

# Human-readable text digest
wow-state --summary
```

Pass an explicit `.lua` file path or set `WOW_STATE_SV` to override auto-discovery.

### 2. Query raw sections when needed

Use `--section <name>` (JSON arrays normalized by default) or `--raw` only when you need raw fields (e.g. completed quest IDs, full hyperlink strings, or diagnostics):

```sh
wow-state --section inventory
wow-state --section equipment
wow-state --section questLog
wow-state --section skills
wow-state --section bank
wow-state --section recipesByChar
wow-state --section debug
wow-state --raw
```

For full field details, see [references/schema.md](references/schema.md).

### 3. Archive snapshot history

Because WoW overwrites `SavedVariables/WoWState.lua` on every `/reload` or logout, archive changed snapshots with JSON sidecars:

```sh
wow-state-archive --dest history/
```

## Interpreting Snapshot Health & Game Caveats

Always check snapshot metadata before concluding that missing or empty data reflects real in-game state:

1. **SavedVariables flush timing**: WoW writes `SavedVariables/WoWState.lua` to disk only on `/reload`, logout, or clean client exit. If the player is currently logged in and changed gear or quests recently, ask them to `/reload` in-game (or run `/wowstate` then `/reload`) before re-reading.
2. **Degraded / Partial collects**: Check `degraded`, `liveSignals`/`liveSignalsMax`, `dataAtText` vs `collectedAtText`, and `keptFromPrevious`.
   - When `degraded` is `true` (e.g. client teardown or early login), `WoWState` preserves populated sections from the previous good collect (`dataAtText` shows when that data was actually captured).
3. **Section diagnostics (`diag`)**: Check `diag.<section>._ok`. If `_ok` is `false`, `_error` explains why that section failed; if an API probe shows `"MISSING"`, that WoW client flavor lacks that API.
4. **Opportunistic sections**:
   - **`recipesByChar`** (and `--ai` `recipes`): Learned recipes per profession, populated only after the player opens that profession window (`TRADE_SKILL_SHOW`).
   - **`bank`**: Populated when the player opens the bank (`BANKFRAME_OPENED`), then carried forward across subsequent collects with `bankCapturedAt` showing when the bank was last scanned.
   - **`character.playtime`**: Populated asynchronously after `TIME_PLAYED_MSG` arrives from the server.
5. **Load stamp (`debug`)**: `debug.loads`, `debug.lastLoadAtText`, `debug.collects`, `debug.collectsFailed`, and `debug.attempts` distinguish a client load issue from a runtime collect error.
