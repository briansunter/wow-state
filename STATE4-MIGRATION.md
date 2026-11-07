# MuseState3 -> MuseState4 migration (downstream consumers)

| What | MuseState3 | MuseState4 |
|---|---|---|
| Addon folder | `Interface/AddOns/MuseState3` | `Interface/AddOns/MuseState4` |
| TOC / Lua | `MuseState3.toc` / `.lua` | `MuseState4.toc` / `MuseState4.lua` (v2.0.0) |
| SavedVariables global | `MuseState3DB` | `MuseState4DB` |
| SavedVariables file | `WTF/Account/315367748#1/SavedVariables/MuseState3.lua` | `.../SavedVariables/MuseState4.lua` (created on first logout/reload) |
| Slash command | `/musestate` | `/musestate4` |
| Reader default path | MuseState3.lua | MuseState4.lua (`read_state.py`; still accepts MuseStateDB/2/3 files) |
| Archiver | source MuseState3.lua | source MuseState4.lua; runs from `~/Library/Application Support/MuseState/` |

Schema (additive, `DB.version = 2`, `DB.addonVersion = "2.0.0"`):
- Same `characters["Name - Realm"]` layout; new per-character keys: `diag` (per-section API call results / errors, `_ok`, `_error`),
  `collectReason`, `keptFromPrevious` (sections preserved from an earlier good collect), `spellbookLines`.
- `skills[]` gain `skillLine`, `slot`; `spellbook[]` gain `passive`; `buffs[]` gain `id`.
- `debug` gains `addonVersion`, `lastReason`, `collects`, `logoutAt`.
- The addon no longer re-collects on PLAYER_LOGOUT (that collect zeroed the first v3 snapshot); last data = last in-game event/timer collect.

Consumer changes to apply (vault sync reference, wow-state-sync cron — NOT edited here):
1. Point the file path at `.../SavedVariables/MuseState4.lua`.
2. Read the root global `MuseState4DB` (not `MuseState3DB`).
3. Do not treat empty `spellbook`/`skills` as "no spells" without checking `diag.spellbook` / `diag.skills`.
4. History: archived snapshots live in `~/Library/Application Support/MuseState/history/` (launchd) — see README note in the final report about the Full Disk Access requirement.
5. Keep MuseState3 files; they are frozen (pinned addon, never edit).
