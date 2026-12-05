# `WoWStateDB` Schema Reference

Root SavedVariables global: `WoWStateDB`.

## Top-Level Keys

| Key | Type | Description |
|---|---|---|
| `version` | `int` | Schema version (`1` for `WoWStateDB`). |
| `addonVersion` | `string` | Addon version (e.g. `"1.1.1"`). |
| `lastKey` | `string` | Most recently updated character key (`"Name - Realm"`, or `"Name"` when the client reports no realm). |
| `updatedAt` | `int` | Unix timestamp of the last completed collect. |
| `characters` | `map<string, Snapshot>` | Map from `"Name - Realm"` to character snapshot. |
| `playtimeByChar` | `map<string, Playtime>` | Per-character `/played` records (`totalSec`, `levelSec`, `capturedAt`). |
| `recipesByChar` | `map<string, map<string, ProfessionRecipes>>` | Per-character learned recipes: `recipesByChar[charKey][profession] = { capturedAt, capturedAtText, skillLineID, api, learnedCount, totalAvailable, recipes = [{ id, name }] }`, captured when a profession window opens. |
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
- `location`: `zone`, `subZone`, `realZone`, `minimapZone`, `mapID`, `mapName`, `x`, `y` (0–100%), `continent` (open world) or `instance` (`{ name, type, difficultyID, difficultyName }` inside dungeons/raids/battlegrounds).
- `stats`: `health`, `healthMax`, `powerType`, `powerToken`, `power`, `powerMax`, `secondaryPowers` (class-gated), `itemLevel` (`overall`, `equipped`, `pvp`), `attributes.{strength,agility,stamina,intellect,spirit}` (`base`, `effective`, `posBuff`, `negBuff`), `armor`, `armorParts`, `resistances.{fire,nature,frost,shadow,arcane}`, `defense`, `blockValue`, `critChance`, `spellCrit`, `spellCritBySchool.{holy,fire,nature,frost,shadow,arcane}`, `spellPenetration`, `hitModifier`, `spellHitModifier`, `haste`, `spellHaste`, `meleeHaste`, `mastery`, `masteryBonus`, `versatility` (`damageDone`, `damageTaken`, `rating`), `leech`, `avoidance`, `speed`, `combatRatings` (non-zero ratings only), `manaRegenBase`, `manaRegenCasting`, `spellBonusDamage.{holy..arcane}`, `spellBonusHealing`, `dodge`, `parry`, `block`, `attackPower`, `attackPowerParts`, `rangedAttackPower`, `rangedAttackPowerParts`, `rangedCrit`, `rangedHaste`, `rangedDamage`, `meleeDamage`, `expertise`, `armorPenetration`, `movementSpeed`.
- `skills`: List of `{ name, rank, maxRank, modifier, skillLine, isWeaponSkill, source }`.
- `spellbook`, `spellbookLines`, `knownSpellIDs`: Known spells (`{ name, subName, tab, id, type, passive }`) and `id -> name` map.
- `talents`: `{ tabs, specialization, configID, loadoutName, loadoutString, heroSpecID, nodes, unspentPoints }` (Classic talent tabs, Retail specialization, and Retail `C_Traits` active loadout + purchased nodes).
- `actionBars`: List of `{ slot, type, name, id, subType, text }` for slots 1–180.
- `equipment`: List of `{ slot, slotName, name, quality, link, itemID, itemLevel, durability, durabilityMax }` for slots 0–19.
- `inventory`: List of `{ bag, slot, name, quality, link, itemID, count }` for carried bags 0–5.
- `bank`, `bankCaptured`, `bankCapturedAt`: List of `{ bag, slot, name, quality, link, itemID, count }` for character bank bags (`-1`, `6..11`, plus Retail `CharacterBankTab_*`), preserved across collects when the bank is closed.
- `reagentBank`, `reagentBankCaptured`, `reagentBankCapturedAt`: Retail Reagent Bank items (`Enum.BagIndex.Reagentbank` / `-3`), preserved across collects when the bank is closed.
- `warbandBank`, `warbandBankCaptured`, `warbandBankCapturedAt`: Retail Warband Bank items (`Enum.BagIndex.AccountBankTab_*`), preserved across collects when the bank is closed.
- `equippedBags`, `equippedBagsBySlot`, `equippedBagCount`: Equipped carried bags 1–5 (`{ bagID, invSlot, name, link, itemID, mapSource }`) and inventory slot mappings.
- `questLog`: List of `{ title, id, level, complete (boolean), failed, frequency, isBounty }`.
- `questsCompleted`, `questsCompletedCount`, `questsCompletedTruncated`, `questsCompletedSource`: Sorted completed quest IDs (capped at 4000).
- `reputations`: List of `{ name, standing, standingName, value, min, max, factionID, isHeader }`.
- `currencies`: List of `{ name, quantity, maxQuantity, id }`.
- `buffs`, `debuffs`: List of `{ name, id, count, duration, remainingSec }`.
- `macros`, `macroCounts`: Account and character macros `{ index, name, body }`.
- `collections`: `{ mountCount, mounts, achievementPoints }`.
- `pvp`: `honorableKills`, `dishonorableKills`, `highestRank`, `sessionHK`, `sessionDK`, `yesterdayHK`, `yesterdayDK`, `yesterdayContribution`, `rankName`, `rankNumber`, `rankProgress`, `honorLevel`, `honor`, `honorMax`, `ratedBrackets` (`{ bracket, bracketName, rating, seasonBest, weeklyBest, seasonPlayed, seasonWon, weeklyPlayed, weeklyWon }`).
- `endgame`: `lockouts` (`{ name, id, resetSec, difficulty, difficultyName, locked, extended, isRaid, maxPlayers, numEncounters, encounterProgress }`), `worldBosses`, `mythicPlus` (`overallScore`, `keystone`, `weeklyRuns`), `greatVault` (`hasAvailableRewards`, `activities`: `{ type, typeName, index, threshold, progress, level }`).
- `pet`: Active companion/pet `name`, `family`, `creatureType`, `level`, `health`, `healthMax`, `power`, `powerMax`, `xp`, `xpMax`, `happiness`, `damagePct`, `loyaltyRate`, `loyalty`, `attackPower`, `attackPowerParts`, `armor`.
- `client`, `apiProbe`: Game version/build/interface and detected WoW API capabilities.

## Compact AI Digest (default `wow-state` / `--only`)

Running `wow-state` with no flags (or with `--only section1,section2`) outputs a stripped, token-efficient compact JSON object (single-line by default; pass `--indent 2` to pretty-print):
- Freshness, health & client metadata (`key`, `wowVersion`, `wowInterface`, `capturedAt`, `bankCapturedAt`, etc.; `dataAt`, `degraded`, `partial`, `keptFromPrevious`, `failedSections`, and `otherCharacters` emitted only when applicable)
- Named keys (`attributes`, `resistances`, `spellCritBySchool`, `spellBonusDamage`), rounded floats (2 decimals), zero noise fields omitted
- Self-describing `equipment` (`slotName`, `name`, `quality`, `itemLevel`, no raw `|Hitem:` links)
- Aggregated `inventory.items` / `bank.items` (`itemID`, `name`, `count`)
- Highest-rank-collapsed `spellbook` grouped by tab, resolved `actionBars[*].name` (with carried-item and `knownSpellIDs` fallbacks), non-empty `macros`, non-header `reputations` with `standing` name and within-tier `bar`/`barMax`, learned `recipes` list (with per-profession `capturedAt`)
- Excludes `diag`, `diagSummary`, `apiProbe`, `debug`, empty `endgame` stubs, and raw `questsCompleted` ID lists (keeping `quests.completedCount`).
