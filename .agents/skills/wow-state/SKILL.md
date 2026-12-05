---
name: wow-state
description: Inspect, query, summarize, and archive World of Warcraft character snapshots exported by the WoWState addon (WoWStateDB SavedVariables). Use when the user asks about their WoW character level, gear, bags, bank, gold, quests, professions, recipes, spells, talents, stats, reputations, or wants to export/archive WoW SavedVariables.
---

# WoWState Skill

Read and interpret live World of Warcraft character state from `WoWState` SavedVariables without modifying the game files.

## CLI Invocation

Run with `uvx` (zero-install from PyPI, works from any directory), or use an installed binary / local checkout:

```sh
uvx wow-state ...                      # zero-install from PyPI (recommended)
wow-state ...                          # if installed (pip/pipx/uv tool)
PYTHONPATH=src python3 -m wow_state ... # from a local repo checkout
```

If neither `uvx` nor `wow-state` is available and you are outside this repo, you can still inspect the plain Lua table file directly at `<WoW>/<flavor>/WTF/Account/<account>/SavedVariables/WoWState.lua` (though raw files are much larger and include diagnostics and item hyperlink codes).

## Standard Workflow

### 1. Inspect character state (default compact JSON or `--only`)

By default, `wow-state` auto-discovers the newest `WoWState.lua` and prints a single-line, token-efficient JSON digest containing `wowVersion`/`wowInterface`, freshness metadata, self-describing stats, gear names/slots/iLvls, aggregated bag/bank items, learned recipes, collapsed spellbook, quests, talents, macros, reputations (`bar`/`barMax`), PvP, endgame, and pet state (with raw hyperlink escape codes, zero-valued noise, and diagnostics stripped). Pass `--only` when you only need specific sections to save even more tokens:

```sh
# Compact AI-ready JSON digest for the active character (default)
uvx wow-state

# Request only specific sections (always includes snapshot freshness & WoW version)
uvx wow-state --only character,stats,equipment
uvx wow-state --only inventory,bank,recipes

# Target a specific character, pretty-print, or export all characters
uvx wow-state --character "Lyra"
uvx wow-state --indent 2
uvx wow-state --all

# List all characters stored in the file or discover SavedVariables files
uvx wow-state --list
uvx wow-state --discover

# Human-readable text digest
uvx wow-state --summary
```

Pass an explicit `WoWState.lua` path (or any WoW install / flavor / account / `SavedVariables` folder), or set `WOW_STATE_SV`, to override auto-discovery. Section names for `--only` are case-insensitive.

### 2. Query raw sections when needed

Use `--section <name>` or `--raw` (Lua sequences become JSON arrays by default; `--no-arrays` keeps raw keys) only when you need raw fields (e.g. completed quest IDs, full hyperlink strings, or diagnostics):

```sh
uvx wow-state --section inventory
uvx wow-state --section equipment
uvx wow-state --section questLog
uvx wow-state --section skills
uvx wow-state --section bank
uvx wow-state --section recipes
uvx wow-state --section debug
uvx wow-state --raw
```

For full field details, see [references/schema.md](references/schema.md).

### 3. Archive snapshot history

Because WoW overwrites `SavedVariables/WoWState.lua` on every `/reload` or logout, archive changed snapshots with JSON sidecars:

```sh
wow-state-archive --dest history/
```

## Interpreting Snapshot Health & Game Caveats

Always check snapshot metadata before concluding that missing or empty data reflects real in-game state:

1. **SavedVariables flush timing**: WoW writes `SavedVariables/WoWState.lua` to disk only on `/reload`, logout, or clean client exit. If the player is currently logged in and changed gear or quests recently, ask them to run `/wowstate` (or `/reload`) before re-reading. The addon skips scans during combat and catches up when combat ends.
2. **Degraded / Partial collects**: Check `snapshot.degraded`, `snapshot.partial`, `snapshot.dataAt` (shown when stale), `snapshot.keptFromPrevious`, and `snapshot.failedSections`.
   - When `degraded` is `true` (e.g. client teardown or early login), `WoWState` preserves populated sections from the previous good collect (`dataAt` shows when that data was actually captured).
3. **Multi-character files**: When other characters exist in the same SavedVariables file, `snapshot.otherCharacters` lists them so you can query them with `--character <name>` or `--all`.
4. **Section diagnostics (`diag`)**: Run `--section diag` if `failedSections` is present. Check `diag.<section>._ok`; `_error` explains why a section failed, and `"MISSING"` means that WoW client flavor lacks that API.
5. **Opportunistic sections**:
   - **`recipes`** (raw `recipesByChar`): Learned recipes per profession (with `capturedAt`), populated only after the player opens that profession window (`TRADE_SKILL_SHOW`).
   - **`bank`**: Populated when the player opens the bank (`BANKFRAME_OPENED`), then carried forward across subsequent collects with `bankCapturedAt` showing when the bank was last scanned.
   - **`character.playtime`**: Populated asynchronously after `TIME_PLAYED_MSG` arrives from the server.
6. **Load stamp (`debug`)**: Run `--section debug` to inspect `loads`, `lastLoadAtText`, `collects`, `collectsFailed`, and `attempts` to distinguish a client load issue from a runtime collect error.
