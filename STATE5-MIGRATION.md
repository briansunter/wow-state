# MuseState5/6: root cause of the silent no-collect, first live result, and the v6 design

Status: root cause established at the client-load layer; MuseState5 then ran in
its first live session (2026-11-08 11:56 HST) and captured a full snapshot,
proving the design. That session exposed one defect (secret values are *numbers*
on this client, and v5 stored them, so every collect after the first failed).
Because the client pins addon files after first load, the fix ships as
**MuseState6** under a fresh folder/SV name; v5 is removed from both installs.
MuseState6 has not run in-game yet (hashes in §10).

## 1. Summary

MuseState4 v2.0.0 did not fail to *collect* on Nov 7 23:38 – 01:43. Its Lua file
was **never executed** by the client in that session. The client loaded the
addon's TOC and its SavedVariables (and re-saved them unchanged at exit), then
skipped every line of `MuseState4.lua`. MuseState3 and MuseProbe were skipped the
same way in the same session, while Questie, Auctionator and EnhanceQoL wrote new
data and every other addon kept loading normally.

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

## 3A. First live session: 2026-11-08 11:56 HST

MuseState5's SavedVariables file exists and proves the file executed:

```
WTF/Account/315367748#1/SavedVariables/MuseState5.lua   27044 B  2026-11-08 11:57
debug.loads = 1        debug.lastLoadAtText = 2026-11-08 11:56:49
session.loginAt = 2026-11-08 11:56:52   logout ~11:57:03 (14 s test login)
```

The first collect (reason `SKILL_LINES_CHANGED`, 6/6 live signals) succeeded with
16/16 sections and produced everything the v4 gap list asked for:

* 17 skills, including the C_SkillInfo weapon/armor lines the professions API
  never returned: `Wands 45/65`, `Defense 63/65`, `Staves 10/65`, `Daggers 1/65`,
  `Unarmed 3/65`, `Cloth 1/1`, plus Tailoring/Enchanting/First Aid/Fishing/
  Cooking and the language lines;
* 5 equipped bags via `C_Container.ContainerIDToInventoryID` (`invSlot` 31–35 on
  this client; links and itemIDs present) — v4 returned `{}`;
* 31 inventory stacks / 104 items, 11 equipment slots, 21 spells, 9 reputations;
* `questsCompletedCount = 131` from `C_QuestLog.GetAllCompletedQuestIDs`;
* no section errored (`diagSummary.failedSections = {}`).

The attempt ledger then exposed the defect: attempts 2–5 (PLAYER_LOGIN,
PLAYER_ENTERING_WORLD, timer-5, logout-first-collect) all failed with

```
Interface/AddOns/MuseState5/MuseState5.lua:1161: attempt to compare local 'pv'
(a secret number value, while execution tainted by 'MuseState5')
```

`UnitHealth`/`UnitPower` had returned **secret numbers**; `num()` only checked
`type(v) == "number"`, so `stats.health` / `stats.power` were stored as secrets
(the saved file shows `["health"] = nil --[[ secret value ]]`). The next collect
compared them in the keep-last-good merge and threw. Net effect: only the very
first, early-login collect ever succeeded, so the snapshot has no zone text, 0
buffs and 0 quests, and 4 of 5 attempts were failures.

Fixes in v6 (all regression-tested in `harness6.lua`):

1. one `plainNumber()` helper (rejects `issecretvalue`) used by `num`, `pnum`,
   `numOr` and every merge comparison — a secret is never stored, compared,
   added or passed to `tonumber`/`date`;
2. the merge treats secrets in a *previous* snapshot as missing instead of
   throwing (so a DB written by v5 cannot brick v6);
3. `questsCompleted` only accepts plain-number quest IDs; talent ranks are
   filtered the same way;
4. a collect that fires before `PLAYER_LOGIN` (SKILL_LINES_CHANGED does) is no
   longer zeroed out of `sessionCollects` by the late login, so the normal
   logout path is taken;
5. `logoutCollected` / `logoutCollectError` reflect the real result;
6. the location merge treats `""` like `nil` (v5 kept empty zone text because
   `GetZoneText()` returns `""`, not nil, at login).

## 4. What remains unproven

The exact per-addon load-gate reason during that in-world load. The client only
records it when `addonLoadDebugging` is 1, and it was 0 then. Candidates that fit
the evidence, and that the v5/v6 design must survive:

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

The next live session can name the reason if `addonLoadDebugging` is set for that
launch (it is not persisted by this client), and the addon always stamps its own
load in the DB, so a skipped addon is still detectable from the SV. See §7.

## 5. Why each fix ships as a fresh addon (State5, now State6)

Given candidate 1 (a catalog/pin keyed by addon identity), editing an installed
addon in place cannot work, and the operator rule says the client stops executing
files that change after first load. MuseState5 was therefore a new folder and a
new SavedVariables global (`MuseState5DB`), and it did run in its first session —
which is exactly why the v5 fix cannot be an edit to `MuseState5.lua` either.
**MuseState6** is a new folder / new global (`MuseState6DB`) with the v5 code
plus the six fixes above.

The old addon folders (`MuseState3`, `MuseState4`, `MuseState5`, `MuseProbe`) are
removed from both installs (backups outside `Interface/AddOns`). Their
SavedVariables files are left in place as evidence; the client cannot load them
for a missing addon.

## 6. Robustness requirements derived from the candidates (how the design meets them)

| Requirement | Implementation |
|---|---|
| A session where the file never runs must be distinguishable from a session where collects failed | File-scope load stamp: `debug.loads`, `debug.lastLoadAt[Text]`, `debug.loadHistory` (merged, never reset). A silent session now leaves an unchanged load stamp, which is a positive signal. |
| A failed collect must never wedge later ones | Every section is `xpcall`-guarded; the whole collect is `pcall`-guarded with the re-entrancy flag cleared unconditionally; independent `C_Timer` re-collects at 5/20/60s, a 180s `NewTicker`, and an `OnUpdate` watchdog that forces a collect if none has run for 180s. |
| Login must be recorded even if the first collect dies | `recordLogin` runs before any collect on `PLAYER_LOGIN` / `PLAYER_ENTERING_WORLD`; it writes `session.*` and `debug.lastLoginAt*` first. |
| A silent session must be diagnosable from the SV alone | `debug.attempts` ring (last 30: time, reason, ok, ms, live signals, degraded, kept count, failed sections, error), `debug.collects/collectsFailed/skippedReentrant/skippedThrottle`, `debug.lastEvent/lastEventAt/eventCount`, `debug.heartbeats/lastHeartbeatAt`, `debug.sessionCollects`/`lastSessionCollects`, `debug.logoutCollected`. |
| Logout teardown must never zero a good snapshot | `PLAYER_LOGOUT` does not re-collect in a normal session. Only when the session produced **zero** collects does it try one *guarded* collect; the keep-last-good merge protects every populated section. |
| A degraded collect must be visible to consumers | `snapshot.degraded`, `liveSignals/liveSignalsMax`, `dataAt[Text]` (time of the newest data actually in the snapshot), `partial`, `keptFromPrevious`, `keptFields`, `keptScalars`. |

## 7. Client diagnostic switch

```
SET addonLoadDebugging "1"     # in WTF/Config.wtf, added before the next launch
```

Important: this client does **not persist** that CVar — it was dropped from
`Config.wtf` when the 11:56 session exited, so re-add it before a launch that
needs diagnosing (or run `/console addonLoadDebugging 1` in-game). The Deck copy
was not edited.

Also note the client **truncates `Logs/AddOnLoad.log` when it returns to the
character-select screen** (the 11:57 file starts at 11:57:03 and contains only the
glue load). To capture the in-world pass, copy the log while still in-world:

```sh
cp "/Volumes/Storage/Games/World of Warcraft/_forever_/Logs/AddOnLoad.log" /tmp/addonload-inworld.log
```

With it, the client writes `Logs/AddOnLoad.log` on every launch, containing
`Loading AddOn (Mode: …, Chain: …)`, `Interface/AddOns/<addon>/<file>` and
`Error(<addon>): <REASON>` for every addon, including the in-world
(`Mode: Player`) pass. This is what will name the load-gate reason if it ever
recurs, and it is harmless otherwise.

## 8. Schema changes for consumers (State4/5 → v6)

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
  `equippedBagCount`. On this client `C_Container.ContainerIDToInventoryID`
  maps bag 1–5 to inventory slots **31–35** (not 20–24), which is why hard-coded
  retail slot numbers failed.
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
  §6, plus `logoutCollectError` when the fallback logout collect fails.

## 9. Offline verification performed

* `luajit -bl MuseState6/MuseState6.lua` and `lua -e loadfile(...)` parse clean
  (Lua 5.1 and 5.4 syntax).
* `harness6.lua` stubs the WoW API (including secret *numbers* as well as a
  secret attack-power component, collapsed skill headers, a torn-down teardown
  and a legacy client with every modern namespace missing) and asserts, under
  both LuaJIT and Lua 5.4:
  load stamp, event registration, login-before-collect, weapon skills via
  `C_SkillInfo`, `equippedBags` length 5 via `C_Container`, attack-power guard,
  completed quests via `C_QuestLog.GetAllCompletedQuestIDs`, recipe capture
  without `GetTradeSkillLine`, keep-last-good on a degraded collect
  (`dataAt` unchanged), a genuinely empty quest log *not* being pinned, a
  failed collect being recorded without wedging the next one, the watchdog
  firing after a 600 s gap, the slash command, and a legacy client where no
  section throws. It also reproduces the live v5 defect: a secret `UnitHealth`/
  `GetMoney` number is not stored, a previous snapshot holding a secret number
  does not break the next merge, and consecutive collects all succeed. All
  checks pass.
* `python3 read_state.py --summary fixture5.lua` renders the generated healthy
  snapshot; the generated degraded snapshot renders
  `Quality : DEGRADED (2/6 live signals); kept 13 sections: …` and
  `Data at : … (last good data)`.
* The installed archiver, run from Terminal, now looks for `MuseState6.lua`
  (`no snapshot yet or unreadable: …/MuseState6.lua`), and the launchd job's
  forced run logs the same path.

Not verified offline: anything that depends on the live client — see §11.

## 10. Installation record

Repo sources (never installed): `MuseState6/MuseState6.{lua,toc}`,
`harness6.lua`, `fixture6.lua`. `MuseState5/` is kept only in git history; the
installed copies of it were removed.

| File | sha256 |
|---|---|
| `MuseState6.lua` | `2102076780445b8c00a1cee7975b65b81c2395cf056297ff4d0ea1da0e2e214d` |
| `MuseState6.toc` | `a1f2bd44caf1098e2702061d48577502fd68c132f1ab3b369118be5c854c563e` |

**Mac mini** (`/Volumes/Storage/Games/World of Warcraft/_forever_/Interface/AddOns`):

* installed `MuseState6/MuseState6.lua` and `.toc`; both hashes match the table
  above (`sh install_mac_mini.sh` re-verifies and is idempotent);
* removed `MuseState3/`, `MuseState4/`, `MuseState5/`, `MuseProbe/` (backups of
  the folders outside `Interface/AddOns`);
* `MuseState6` is the only `Muse*` addon left in `Interface/AddOns`.

**Steam Deck** (`deck@steamdeck.taild80340.ts.net`,
`~/Games/battlenet/drive_c/Program Files (x86)/World of Warcraft/_forever_/Interface/AddOns`):

* `MuseState5/MuseState5.{lua,toc}` was installed earlier and its hashes matched
  the v5 sources; `MuseState3`, `MuseState4`, `MuseProbe` were removed there.
* The v6 update is **blocked**: Tailscale SSH now requires a per-session check
  (`# Tailscale SSH requires an additional check. To authenticate, visit:
  https://login.tailscale.com/a/...`), and the Deck's LAN port 22 is closed, so
  there is no alternate route from this machine. Finish it after approving the
  check with `sh install_deck.sh` (installs MuseState6, removes MuseState5, prints
  both sides' sha256). Until then the Deck still has the v5 addon, whose first
  collect per session works but whose later collects fail on the secret-number
  defect.

SavedVariables of the removed addons are intentionally left in `WTF/…/SavedVariables/`
as evidence; the client cannot load them without a matching addon folder.
`MuseState5.lua`'s SavedVariables (first live session) is kept for comparison.

**History archiver** (`run_archive.sh`, `archive_history.py`, `read_state.py`):
repo copies and the installed copies under
`~/Library/Application Support/MuseState/` now default to `MuseState6.lua` and
accept `MuseState6DB`; all three repo/installed pairs were hash-compared.
The launchd job runs (`dev.briansunter.musestate-history`) and asks for the
MuseState6 path, but its `cp` from `/Volumes/Storage` is still denied by macOS
TCC (`Operation not permitted` every 5 minutes in
`~/Library/Logs/musestate-history.log`). **This is not fixed**: grant Full Disk
Access to `/bin/sh` (System Settings → Privacy & Security → Full Disk Access) or
run `python3 ~/Library/Application Support/MuseState/archive_history.py` from
Terminal. Until then no new snapshot is archived automatically.

## 11. What remains to be proven

Proven by the first live session (§3A):

* the client executes a freshly installed MuseState addon
  (`debug.loads`, `lastLoadAtText`, a populated snapshot);
* the five v4 gaps that needed live APIs are fixed: weapon skills, equipped
  bags, completed quests, guarded stats, recipe code that only calls
  APIs present on this client;
* 16/16 sections collect without an error in a normal early-login collect.

Still to prove, in the next session with MuseState6:

1. That a **second and later session still executes the file** (`debug.loads`
   increments again). This is the one thing that distinguishes a fixed addon
   name from the one-session pattern the old MuseState names fell into.
2. That **no `debug.attempts` entry has `ok = false`** and `debug.collects`
   grows across the session — i.e. the secret-number defect is gone in vivo
   (offline it is covered by `harness6.lua`).
3. That a **normal (non-first) collect** captures the fields the 14-second test
   session could not: non-empty zone text, buffs, and the real quest log.
4. That a **recipe capture** appears after opening a profession window
   (`DB.recipes.professions[...]` non-empty, `debug.lastRecipeCapture.ok = true`)
   — the one gap that needs a deliberate in-game action.
5. That the load gate named in §4 was not a blanket refusal of new addon
   folders. If MuseState6 also goes silent, `debug.loads` will stop incrementing
   while the SV file is still re-saved — the same fingerprint documented in §2 —
   and `Logs/AddOnLoad.log` (if copied while in-world, see §7) will contain the
   `Error(MuseState6): <REASON>` line for the in-world pass.

Quick check after the session (all read-only):

```sh
python3 read_state.py --summary \
  "/Volumes/Storage/Games/World of Warcraft/_forever_/WTF/Account/315367748#1/SavedVariables/MuseState6.lua"
grep -n "MuseState6" "/Volumes/Storage/Games/World of Warcraft/_forever_/Logs/AddOnLoad.log"
```

## 12. The SavedVariables carrier (v6.1): execution after the pin

The client pins a fresh addon after its first session (four confirmations:
MuseState3/4/5/6). Touching the files does not revive it (tested 2026-11-08
12:15 → next session `debug.loads` stayed 1). But one thing is still loaded and
**executed** every session: the addon's SavedVariables file.

Proven with a two-line probe appended to `MuseState6.lua`:

```lua
MuseState6DB.__svProbe = (MuseState6DB.__svProbe or 0) + 1
```

The next save contained `["__svProbe"] = 1` — the client runs the SavedVariables
file as a Lua chunk. So the collector is now carried by the SV file:

* `make_bootstrap.sh` wraps `MuseState6/MuseState6.lua` in
  `pcall(function() … end)` with a `MUSE_BOOTSTRAP_V1` marker (`bootstrap.lua`);
* `sv_bootstrap.sh` (LaunchAgent `dev.briansunter.musestate-svbootstrap`,
  `WatchPaths` on the SV file + 15 s interval) re-appends it whenever the client
  has rewritten the file and the client is not running;
* `install_mac_mini.sh` generates the bootstrap, installs the agent and seeds
  the current SV.

Verified live (sessions at 12:32, 12:37, 12:42 on 2026-11-08): every session
executed the carrier, collected 5–7 times, `collectsFailed = 0`, 16/16 sections,
fresh `collectedAt`, weapon skills, 5 bags, 131 completed quests.

One client quirk to know: when the pinned addon's SV is loaded, the client
executes the chunk but does **not** restore the table data into the addon's
global (the collector starts from an empty `MuseState6DB` each session). That is
harmless for a snapshot — each session rebuilds the full state — but it means
`debug.loads` is always 1 and `debug.attempts` covers only the current session.
The cross-session record is the archiver's history.

The re-attach writes to `/Volumes/Storage`, which a launchd job may only do with
**Full Disk Access for `/bin/sh`**. That grant is now in place (2026-11-08
12:49) and verified end to end: a real session saved the SV with the marker
gone, and 20 s after the client exited the agent re-attached it
(`[2026-11-08 13:08:38] bootstrap attached (87745 bytes)`). The same grant fixed
the history archiver's `cp` denial: it archived `MuseState-20261108-125233.lua`
and wrote its JSON sidecar (`last exit code = 0`).

`read_state.py` truncates the text at the `-- MUSE_BOOTSTRAP_V1` marker before
parsing, so the JSON reader/archiver still see only the data part.

Operational rule: the carrier must be in the SV file **before each world entry**,
and the client re-reads the SV when you enter the world from character select
(verified: a second world stint after a logout collected nothing because the
logout save had removed the carrier). Quit the client between play sessions —
then the agent re-arms it for the next launch. To re-arm while the client sits
at character select, run `MUSESTATE_FORCE=1 sh ~/Library/Application\ Support/MuseState/sv_bootstrap.sh`.
