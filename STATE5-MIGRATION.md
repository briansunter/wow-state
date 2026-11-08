# MuseState5: root cause of the silent no-collect, and the v5 design

Status: **root cause established at the client-load layer; the exact in-world
load-gate reason is not provable from the logs of the failed session** (the
client's addon-load debugger was off then). Everything below is grounded in
files on the game volume, not in recollection. In-game behaviour of MuseState5
itself is still unverified — no client session has run with it yet.

## 1. Summary

MuseState4 v2.0.0 did not fail to *collect* on Nov 7 23:38 – 01:43. Its Lua file
was **never executed** by the client in that session. The client loaded the
addon's TOC and its SavedVariables (and re-saved them unchanged at exit), then
skipped every line of `MuseState4.lua`. MuseState3 and MuseProbe were skipped the
same way in the same session, while Questie, Auctionator, EnhanceQoL, WhatsTraining
and Baganator kept writing new data.

That makes the failure a *client addon-loading* problem, not a bug in the collect
code path: no MuseState event handler, timer or collect ran at all.

## 2. Evidence (all paths relative to
`/Volumes/Storage/Games/World of Warcraft/_forever_/`)

### 2.1 The session really happened and ended normally

`Logs/General.log`:

```
11/7 23:38:04.693  Client Initialize.
11/7 23:39:00.676  Loading Screen : World Loaded 100%
11/8 01:43:30.485  Logout response received result="0" instant="1"
11/8 01:43:30.901  Logout completed
```

### 2.2 MuseState4's SavedVariables were loaded and re-saved — with no code effect

| File | Size | mtime | sha256 (first 16) |
|---|---|---|---|
| `WTF/Account/315367748#1/SavedVariables/MuseState4.lua` | 20113 | 2026-11-08 01:43:31 | `706ae660c1304c66` |
| `.../MuseState4.lua.bak` (state before the session) | 20192 | 2026-11-07 21:35:34 | `243f94e1de7edf34` |

The only differences between `.bak` and the re-saved file are hash-table key
ordering plus the disappearance of two keys:

```
["health"] = nil --[[ secret value ]],
["power"]  = nil --[[ secret value ]],
```

That is the exact fingerprint of a *load → save with no code running* round trip:
the client loads SavedVariables by executing it as a Lua chunk, so
`t.health = nil` does not create a key, and the file it writes back at exit no
longer contains the placeholder.

### 2.3 The addon's own load-time code provably did not run

State4's file-scope code unconditionally does (v2.0.0, line 794):

```lua
DB.debug = { registered = regOK, failed = regFailed, handlerInstalled = true,
             addonVersion = "2.0.0", collects = 0 }
```

The re-saved Nov 8 file still contains the *Nov 7* debug state:

```
["collects"] = 597,
["lastCollectAt"] = 1794123317,   -- 2026-11-07 21:35:17
["lastReason"] = "QUEST_LOG_UPDATE",
["logoutAt"] = 1794123334,        -- 2026-11-07 21:35:34
["handlerInstalled"] = true,
["registered"] = 16,
```

If even the first line of the file had executed, `collects` would be 0 and
`lastCollectAt` / `logoutAt` would be gone. They are intact, so the file did not
execute. (The DB was still loaded: the secret-value placeholders above were
normalised away by the load/save round trip.)

### 2.4 It was not a Lua error

The client's console history (`WTF/SavedVariables/Blizzard_Console.lua`, 1011
messages, includes load-time Lua errors such as Baganator's) contains no
`MuseState` entry at all. A compile/runtime error in the file would appear there.

### 2.5 The client demonstrably has a "load TOC + SavedVariables, skip the Lua" path

`addonLoadDebugging` was off during the failed session, so no per-addon log
exists for it. After enabling the CVar (see §7) and launching the client to the
character-select screen, the client wrote `Logs/AddOnLoad.log` showing that it
*does* parse a user addon, load its SavedVariables, and still refuse to execute
its files, recording the reason:

```
Loading AddOn (Mode: Full, Chain: Full): MuseState4
  Error(MuseState4): USER_ADDONS_DISABLED
Finished Loading AddOn (Mode: Full, Chain: Full): MuseState4
```

Every user addon (Questie, EnhanceQoL, Auctionator, …) shows the same at the
glue screen — this is normal there, and it is exactly the "TOC + SV loaded, Lua
not run" state observed for the whole Nov 8 session. Excerpt preserved in
`evidence-addonload-20261108.txt`.

### 2.6 Other addons were unaffected in the same session

Same directory, same mtimes (2026-11-08 01:43:31), content changed:

| Addon SV | `.bak` (21:35) | final (01:43) |
|---|---|---|
| `Questie.lua` | 22159 B | 25677 B |
| `EnhanceQoL.lua` | 467135 B | 467136 B |
| `Auctionator.lua` | 5940 B | 6302 B |
| `MuseProbe.lua` | 254 B | 254 B (re-serialised, no timestamp fields) |
| `MuseState3.lua` | 4257 B | 4257 B (re-serialised, no code effect) |
| `MuseState4.lua` | 20192 B | 20113 B (re-serialised, no code effect) |

### 2.7 Every Muse addon ran exactly once: the first session after install

* MuseState4 installed 2026-11-07 03:57 → produced data only in the 19:41–21:35
  session (`session.loginAt = 1794116498` = 2026-11-07 19:41:38; last collect
  21:35:17).
* MuseState3 installed 2026-11-06 02:29/02:37 → its only collect is
  `2026-11-06 21:38:33` in the session whose playtime was captured at
  `2026-11-06 18:51:08`. Both Nov 7 sessions are silent.
* MuseState2's SV was last written 2026-11-06 01:07 (one session).
* The addons that keep working (Questie, Auctionator, EnhanceQoL, WhatsTraining)
  were all installed before 2026-11-04.

## 3. What is proven, in one paragraph

On 2026-11-07 23:38 → 2026-11-08 01:43 the Forever client (1.60.1 build 70862)
loaded MuseState4's TOC and SavedVariables and re-saved them at exit, but never
executed `MuseState4.lua`; the same happened to MuseState3 and MuseProbe, while
five other addons ran. There was no Lua error. The addon code therefore cannot
be the cause: no MuseState code ran.

## 4. What remains unproven

The exact per-addon load-gate reason during that in-world load. The client only
records it when `addonLoadDebugging` is 1, and it was 0 then. Candidates that fit
the evidence, and that the State5 design must survive:

1. **A client-side addon catalog / file-pin cache.** A newly installed addon is
   admitted once, then its files are not executed in later sessions while its
   SavedVariables still load and save. This matches §2.7 exactly (every Muse
   addon = one session) and matches the operator rule "an addon whose files
   change after first load stops executing". MuseState, MuseState2, MuseState3,
   MuseState4 have each been affected.
2. **A per-addon load refusal the client would have logged** (`DISABLED`,
   `INTERFACE_VERSION`, `MISSING`, a remembered load error, a banned/unknown
   addon list) that the glue phase masks as `USER_ADDONS_DISABLED`.
3. **A transient file-read failure** for exactly those three addon folders in
   that session (they are the newest files on the volume). Not reproducible now:
   all three files are readable and their hashes match the installed copies.

Ruled out by evidence:

* *Bug in the collect path / wedged scheduler* — the file never ran (§2.3).
* *SavedVariables corruption* — the SV parses, loads, and the client re-saved it
  normally (§2.2).
* *Addon disabled in the addon list* — at glue the client treats every user
  addon (including the working Questie) as `USER_ADDONS_DISABLED`; and
  `WTF/Account/315367748#1/91/Bee-Bob/AddOns.txt` contains only two Blizzard
  overrides, no `MuseState*: disabled` line.
* *Interface-version mismatch* — MuseState and EnhanceQoL/Questie all declare
  `## Interface: 16001`; Questie keeps working.
* *Lua syntax/runtime error* — no error in the console history (§2.4).

The next live session will name the reason: `SET addonLoadDebugging "1"` is now
in `WTF/Config.wtf`, and State5 stamps its own load in the DB. See §9.

## 5. Why MuseState5 is a fresh addon, not an edit

Given candidate 1 (a catalog/pin keyed by addon identity), editing MuseState4 in
place cannot work, and the operator rule says the client stops executing files
that change after first load. MuseState5 is therefore a new folder and a new
SavedVariables global (`MuseState5DB`), so no stale catalog entry, stale SV or
cached file list for `MuseState4` can influence it at all.

The old addon folders (`MuseState3`, `MuseState4`, `MuseProbe`) are removed from
both installs. Their SavedVariables files are left in place as evidence; the
client cannot load them for a missing addon.

## 6. Robustness requirements derived from the candidates (how State5 meets them)

| Requirement | Implementation |
|---|---|
| A session where the file never runs must be distinguishable from a session where collects failed | File-scope load stamp: `debug.loads`, `debug.lastLoadAt[Text]`, `debug.loadHistory` (merged, never reset). A silent session now leaves an unchanged load stamp, which is a positive signal. |
| A failed collect must never wedge later ones | Every section is `xpcall`-guarded; the whole collect is `pcall`-guarded with the re-entrancy flag cleared unconditionally; independent `C_Timer` re-collects at 5/20/60s, a 180s `NewTicker`, and an `OnUpdate` watchdog that forces a collect if none has run for 180s. |
| Login must be recorded even if the first collect dies | `recordLogin` runs before any collect on `PLAYER_LOGIN` / `PLAYER_ENTERING_WORLD`; it writes `session.*` and `debug.lastLoginAt*` first. |
| A silent session must be diagnosable from the SV alone | `debug.attempts` ring (last 30: time, reason, ok, ms, live signals, degraded, kept count, failed sections, error), `debug.collects/collectsFailed/skippedReentrant/skippedThrottle`, `debug.lastEvent/lastEventAt/eventCount`, `debug.heartbeats/lastHeartbeatAt`, `debug.sessionCollects`/`lastSessionCollects`, `debug.logoutCollected`. |
| Logout teardown must never zero a good snapshot | `PLAYER_LOGOUT` does not re-collect in a normal session. Only when the session produced **zero** collects does it try one *guarded* collect; the keep-last-good merge protects every populated section. |
| A degraded collect must be visible to consumers | `snapshot.degraded`, `liveSignals/liveSignalsMax`, `dataAt[Text]` (time of the newest data actually in the snapshot), `partial`, `keptFromPrevious`, `keptFields`, `keptScalars`. |

## 7. Client diagnostic switch

`WTF/Config.wtf` now contains:

```
SET addonLoadDebugging "1"
```

With it, the client writes `Logs/AddOnLoad.log` on every launch, containing
`Loading AddOn (Mode: …, Chain: …)`, `Interface/AddOns/<addon>/<file>` and
`Error(<addon>): <REASON>` for every addon, including the in-world
(`Mode: Player`) pass. This is what will name the load-gate reason if it ever
recurs, and it is harmless otherwise.

## 8. Schema changes for consumers (State4 → State5)

Unchanged: `characters["Name - Realm"]`, `character`, `location`, `stats`,
`spellbook`, `knownSpellIDs`, `talents`, `actionBars`, `equipment`, `inventory`,
`questLog`, `reputations`, `currencies`, `buffs`, `debuffs`, `macros`,
`collections`, `apiProbe`, `client`, `diag`, `collectedAt[Text]`,
`collectReason`, `keptFromPrevious`; DB-level `version`, `addonVersion`,
`lastKey`, `updatedAt`, `session`, `playtime`, `recipes`, `debug`.

Added / changed:

* `equippedBags` is now an **array** of `{ bagID, invSlot, link, itemID, mapSource }`
  (it was a sparse map keyed by bag number and was always `{}`). It is also
  available as a map: `equippedBagsBySlot[invSlot] = link`, plus
  `equippedBagCount`.
* `skills[]` entries gain `isWeaponSkill`, and are deduplicated by name across
  `C_SkillInfo`, `GetProfessions` and the legacy skill-line API. Weapon skills
  (Wands, Defense, …) now appear.
* `questsCompleted` (sorted ID array, capped at 4000), `questsCompletedCount`,
  `questsCompletedTruncated`, `questsCompletedSource`.
* `stats.attackPowerParts = { base, pos, neg }`; `attackPower` is omitted rather
  than guessed when no component is a real number.
* `location.*`, `diag`, per-section `_ms`.
* Snapshot metadata: `dataAt`, `dataAtText`, `degraded`, `liveSignals`,
  `liveSignalsMax`, `partial`, `keptScalars`, `keptFields`, `diagSummary`,
  `loadCount`, `sessionID`, `addonVersion`.
* `debug` is merged across sessions (never replaced), with the fields listed in
  §6.

## 9. What the first live snapshot still has to prove

1. That the client **executes `MuseState5.lua` at all** — visible as
   `debug.loads` incrementing and `debug.lastLoadAtText` matching the session
   start, and in `Logs/AddOnLoad.log` as `Interface/AddOns/MuseState5/MuseState5.lua`
   under a `Mode: Player` load with no `Error(MuseState5)` line.
2. That a **populated snapshot** is written: `spellbook` non-empty, `skills`
   containing both professions and weapon skills, `equippedBags` length 5,
   `equipment` non-empty, `stats.attackPower` present.
3. That `questsCompletedCount > 0` with
   `questsCompletedSource = "C_QuestLog.GetAllCompletedQuestIDs"`.
4. That a recipe capture exists after opening a profession window
   (`DB.recipes.professions[...]` non-empty, `debug.lastRecipeCapture.ok = true`).
5. That **no `debug.attempts` entry has `ok = false`** and that
   `debug.collects` grows across the session (the watchdog is alive).
6. That a **second, later session still executes the file** (`debug.loads`
   increments again). This is the one that proves the one-session load pattern is
   gone for a fresh addon name; it cannot be proven by any single session.
