# `WoWStateDB` Schema Reference

Root SavedVariables global: `WoWStateDB` (reader also accepts legacy `MuseState6DB` down to `MuseStateDB`).

## Top-Level Keys

| Key | Type | Description |
|---|---|---|
| `version` | `int` | Schema version (`1` for `WoWStateDB`). |
| `addonVersion` | `string` | Addon version (e.g. `"1.0.0"`). |
| `lastKey` | `string` | Most recently updated `"Name - Realm"` key in `characters`. |
| `updatedAt` | `int` | Unix timestamp of the last completed collect. |
| `characters` | `map<string, Snapshot>` | Map from `"Name - Realm"` to character snapshot. |
| `playtimeByChar` | `map<string, Playtime>` | Per-character `/played` records (`totalSec`, `levelSec`, `capturedAt`). |
| `recipes` | `{ capturedAt, professions }` | Learned/known trade skill recipes captured when a profession window opens. |
| `session` | `{ id, loginAt, loginAtText, loadCount }` | Current/last session info. |
| `debug` | `table` | Load stamp (`loads`, `loadHistory`), event counters, `collects`, `collectsFailed`, `attempts` (ring of 30), `lastError`, `heartbeats`, `logoutCollected`. |

## Character Snapshot Keys (`characters["Name - Realm"]`)

### Metadata
- `collectedAt`, `collectedAtText`: Timestamp when this collect attempt ran.
- `dataAt`, `dataAtText`: Timestamp of the newest actual data in this snapshot (differs from `collectedAt` if sections were kept from a prior good collect).
- `collectReason`: Trigger event/timer/slash/watchdog reason.
- `degraded`, `liveSignals`, `liveSignalsMax`: Health check (`degraded == true` if `liveSignals < 4`).
- `partial`, `keptFromPrevious`, `keptFields`, `keptScalars`: Sections/fields preserved via keep-last-good merge.
- `diag`, `diagSummary`: Per-section `_ok`, `_ms`, `_error`, and API probe notes.

### Character Data Sections
- `character`: `name`, `realm`, `class`, `classFile`, `race`, `faction`, `level`, `xp`, `xpMax`, `restedXP`, `money` (copper), `bindLocation`, `guild`, `isPVP`, `playtime`.
- `location`: `zone`, `subZone`, `realZone`, `minimapZone`, `mapID`, `mapName`, `x`, `y` (0–100%), `instance`.
- `stats`: `health`, `healthMax`, `powerType`, `power`, `powerMax`, `attributes[1..5]`, `armor`, `critChance`, `spellCrit`, `hitModifier`, `spellHitModifier`, `spellHaste`, `meleeHaste`, `manaRegenBase`, `manaRegenCasting`, `spellBonusDamage`, `spellBonusHealing`, `dodge`, `parry`, `block`, `attackPower`, `attackPowerParts`.
- `skills`: List of `{ name, rank, maxRank, modifier, skillLine, isWeaponSkill, source }`.
- `spellbook`, `spellbookLines`, `knownSpellIDs`: Known spells (`{ name, subName, tab, id, type, passive }`) and `id -> name` map.
- `talents`: `{ tabs, specialization, unspentPoints }` (Classic talent tabs and/or Retail `specialization = { index, id, name, role }`).
- `actionBars`: List of `{ slot, type, id, subType, text }` for slots 1–180.
- `equipment`: List of `{ slot, link, itemID, durability, durabilityMax }` for slots 0–19.
- `inventory`: List of `{ bag, slot, link, itemID, count }` for carried bags 0–5.
- `bank`, `bankCaptured`, `bankCapturedAt`: List of `{ bag, slot, link, itemID, count }` for bank bags (`-1`, `6..11`), preserved across collects when the bank is closed.
- `equippedBags`, `equippedBagsBySlot`, `equippedBagCount`: Equipped bag containers 1–6 and their inventory slot mappings.
- `questLog`: List of `{ title, id, level, complete, frequency, isBounty }`.
- `questsCompleted`, `questsCompletedCount`, `questsCompletedTruncated`, `questsCompletedSource`: Sorted completed quest IDs (capped at 4000).
- `reputations`: List of `{ name, standing, value, min, max, factionID, isHeader }`.
- `currencies`: List of `{ name, quantity, maxQuantity, id }`.
- `buffs`, `debuffs`: List of `{ name, id, count, duration, remainingSec }`.
- `macros`, `macroCounts`: Account and character macros `{ index, name, body }`.
- `collections`: `{ mountCount, mounts, achievementPoints }`.
- `client`, `apiProbe`: Game version/build/interface and detected WoW API capabilities.
