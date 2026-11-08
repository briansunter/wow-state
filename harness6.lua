-- harness6.lua: offline stub harness for MuseState6.lua.
--
-- Not part of the addon (never installed). It defines just enough of the WoW API
-- to load MuseState6.lua outside the game, fire the real event sequence, then
-- simulate a torn-down logout collect and assert keep-last-good behaviour.
--
-- Run: luajit harness5.lua   (or: lua harness5.lua)
-- Fixtures:
--   MUSE_DUMP=/path        write a healthy MuseState6DB SavedVariables file
--   MUSE_DUMP_DEGRADED=/path write the post-teardown (degraded) snapshot instead

local STUB = {
  now = 1794123317,
  degraded = false,
  printed = {},
  timers = {},
  frames = {},
  requestTimePlayedCalls = 0,
}

local function fmtTime(t)
  return os.date("%Y-%m-%d %H:%M:%S", t or STUB.now)
end

time = function() return STUB.now end
date = function(f, t) return fmtTime(t) end
GetTime = function() return STUB.now end
print = function(...)
  local parts = {}
  for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
  STUB.printed[#STUB.printed + 1] = table.concat(parts, " ")
end

-- secret values: the client marks restricted values; arithmetic on them throws.
local SECRET_MT = {
  __add = function() error("attempt to perform arithmetic on a secret value") end,
  __sub = function() error("attempt to perform arithmetic on a secret value") end,
  __mul = function() error("attempt to perform arithmetic on a secret value") end,
  __tostring = function() error("attempt to use a secret value") end,
}
local function secret()
  return setmetatable({ __secret = true }, SECRET_MT)
end
local SECRET_NUMBERS = { [999999] = true }
issecretvalue = function(v)
  if type(v) == "table" and getmetatable(v) == SECRET_MT then return true end
  return SECRET_NUMBERS[v] == true
end

-- ---------------------------------------------------------------------------
-- Frames, events, timers
-- ---------------------------------------------------------------------------
function CreateFrame(kind, name)
  local f = { kind = kind, name = name, events = {}, scripts = {} }
  function f:SetScript(script, fn) self.scripts[script] = fn end
  function f:RegisterEvent(ev)
    if STUB.invalidEvents and STUB.invalidEvents[ev] then
      error("Invalid event: " .. tostring(ev))
    end
    self.events[ev] = true
  end
  function f:UnregisterEvent(ev) self.events[ev] = nil end
  STUB.frames[#STUB.frames + 1] = f
  return f
end

function STUB.Fire(event, ...)
  for _, f in ipairs(STUB.frames) do
    if f.events[event] and f.scripts.OnEvent then
      f.scripts.OnEvent(f, event, ...)
    end
  end
end

function STUB.Tick(elapsed)
  for _, f in ipairs(STUB.frames) do
    if f.scripts.OnUpdate then f.scripts.OnUpdate(f, elapsed) end
  end
end

function STUB.RunTimers()
  local pending = STUB.timers
  STUB.timers = {}
  for _, t in ipairs(pending) do pcall(t.fn) end
end

C_Timer = {
  After = function(delay, fn) STUB.timers[#STUB.timers + 1] = { delay = delay, fn = fn } end,
  NewTicker = function(interval, fn)
    local tk = { interval = interval, fn = fn }
    return tk
  end,
}

-- ---------------------------------------------------------------------------
-- Client data
-- ---------------------------------------------------------------------------
Enum = { SpellBookSpellBank = { Player = 0 } }
SlashCmdList = {}

local EQUIP = {
  [4] = "|cnIQ1:|Hitem:271655::::::::13:1482::75:::::::|h[Thendal Apprentice's Shirt]|h|r",
  [5] = "|cnIQ0:|Hitem:1433::::::::13:1482:::::::::|h[Patchwork Armor]|h|r",
  [6] = "|cnIQ1:|Hitem:4672::::::::13:1482:::::::::|h[Ancestral Belt]|h|r",
  [7] = "|cnIQ2:|Hitem:263307::::::::13:1482::11:::::::|h[Shadowgale Pants]|h|r",
  [8] = "|cnIQ1:|Hitem:14086::::::::13:1482:::::::::|h[Beaded Sandals]|h|r",
  [9] = "|cnIQ1:|Hitem:263425::::::::13:1482::11:::::::|h[Elegant Cuffs]|h|r",
  [10] = "|cnIQ1:|Hitem:3290::::::::13:1482:::::::::|h[Ancestral Gloves]|h|r",
  [11] = "|cnIQ1:|Hitem:264908::::::::13:1482::11:::::::|h[Ancient Heirloom]|h|r",
  [15] = "|cnIQ1:|Hitem:4692::::::::13:1482:::::::::|h[Ceremonial Cloak]|h|r",
  [17] = "|cnIQ2:|Hitem:15969::::::::13:1482:::1:12760::::::|h[Beaded Orb of Nature's Wrath]|h|r",
  [18] = "|cnIQ2:|Hitem:263430::::::::13:1482::11:::::::|h[Windbough Wand]|h|r",
  [20] = "|cnIQ1:|Hitem:4240::::::::13:1482:::::::::|h[Woolen Bag]|h|r",
  [21] = "|cnIQ1:|Hitem:4240::::::::13:1482:::::::::|h[Woolen Bag]|h|r",
  [22] = "|cnIQ1:|Hitem:4240::::::::13:1482:::::::::|h[Woolen Bag]|h|r",
  [23] = "|cnIQ1:|Hitem:4240::::::::13:1482:::::::::|h[Woolen Bag]|h|r",
  [24] = "|cnIQ1:|Hitem:4496::::::::13:1482:::::::::|h[Small Brown Pouch]|h|r",
}

local function good()
  return not STUB.degraded
end

UnitName = function() if good() then return "Bee" end return nil end
GetRealmName = function() if good() then return "CAMWOW US1 Realm 8 PvP" end return nil end
UnitClass = function() if good() then return "Mage", "MAGE" end return nil, nil end
UnitRace = function() if good() then return "High Order Skyborne" end return nil end
UnitFactionGroup = function() if good() then return "Alliance" end return nil end
UnitLevel = function() if good() then return 13 end return 0 end
UnitXP = function() if good() then return 2257 end return 0 end
UnitXPMax = function() if good() then return 11400 end return 0 end
GetXPExhaustion = function() if good() then return 0 end return 0 end
GetMoney = function()
  if not good() then return 0 end
  if STUB.secretMoney then return 999999 end
  return 8834
end
GetBindLocation = function() if good() then return "Valanaar" end return nil end
GetGuildInfo = function() return nil end
UnitIsPVP = function() return good() end
UnitHealth = function()
  if not good() then return 0 end
  if STUB.secretHealth then return 999999 end
  return 300
end
UnitHealthMax = function() if good() then return 252 end return 0 end
UnitPowerType = function() if good() then return 0 end return 0 end
UnitPower = function() if good() then return 300 end return 0 end
UnitPowerMax = function() if good() then return 651 end return 0 end
UnitCharacterPoints = function() return 0 end
UnitStat = function(_, i)
  if not good() then return 0, 0 end
  local base = ({ 21, 29, 26, 46, 36 })[i]
  return base, base
end
UnitArmor = function() if good() then return 88, 232, 232, 144 end return 0, 0 end
GetCritChance = function() return good() and 3.09 or 0 end
GetSpellCritChance = function() return good() and 4.89 or 0 end
GetHitModifier = function() return 0 end
GetSpellHitModifier = function() return 0 end
GetSpellHaste = function() return 0 end
GetMeleeHaste = function() return good() and 1.99 or 0 end
GetManaRegen = function() return good() and 9.0 or 0, good() and 0.001 or 0 end
GetSpellBonusDamage = function(school) return good() and 2 or 0 end
GetSpellBonusHealing = function() return good() and 2 or 0 end
GetDodgeChance = function() return good() and 5.29 or 0 end
GetParryChance = function() return 0 end
GetBlockChance = function() return 0 end

-- Deliberately returns a secret value in the "+pos" component on every call:
-- State4 did `apBase + apPos + apNeg` here, which throws and dropped stats.
UnitAttackPower = function()
  if not good() then return 0, secret(), 0 end
  return 11, secret(), -2
end

GetZoneText = function() if good() then return "Zephras Isle" end return nil end
GetSubZoneText = function() if good() then return "Overlook Standing Stones" end return nil end
GetRealZoneText = function() if good() then return "Zephras Isle" end return nil end
GetMinimapZoneText = function() if good() then return "Overlook Standing Stones" end return nil end
GetInstanceInfo = function() if good() then return "Zephras Isle", "none", 0, "" end return nil end

C_Map = {
  GetBestMapForUnit = function() if good() then return 2521 end return nil end,
  GetPlayerMapPosition = function()
    if not good() then return nil end
    return { GetXY = function() return 0.4742, 0.6981 end }
  end,
  GetMapInfo = function() if good() then return { name = "Zephras Isle" } end return nil end,
}

GetActionInfo = function(slot)
  if not good() then return nil end
  if slot == 1 then return "spell", 133 end
  if slot == 2 then return "spell", 116 end
  return nil
end
GetActionText = function() return nil end
GetInventoryItemLink = function(_, slot)
  if not good() then return nil end
  return EQUIP[slot]
end
GetInventoryItemDurability = function(slot)
  if slot == 5 then return 21, 40 end
  return nil
end

C_Container = {
  GetContainerNumSlots = function(bagID)
    if not good() then return 0 end
    if bagID == 0 then return 20 end
    if bagID >= 1 and bagID <= 5 then return 6 end
    return 0
  end,
  GetContainerItemInfo = function(bagID, slot)
    if not good() then return nil end
    if bagID == 0 and slot == 1 then
      return { hyperlink = "|cnIQ1:|Hitem:2996::::::::13:1482:::::::::|h[Bolt of Linen Cloth]|h|r", stackCount = 2 }
    end
    if bagID == 1 and slot == 1 then
      return { hyperlink = "|cnIQ1:|Hitem:6948::::::::13:1482::75:::::::|h[Hearthstone]|h|r", stackCount = 1 }
    end
    return nil
  end,
  GetContainerItemLink = function() return nil end,
  ContainerIDToInventoryID = function(bagID) return 19 + bagID end,
}

local QUESTS = {
  { title = "Catching Wind", questID = 92840, level = 11, isComplete = false },
  { title = "Camping 101: First Aid", questID = 97965, level = 6, isComplete = false },
  { title = "Camping 101: Fishing", questID = 97967, level = 6, isComplete = true },
}
C_QuestLog = {
  GetNumQuestLogEntries = function()
    if not good() then return 0 end
    if STUB.emptyQuests then return 0 end
    return #QUESTS
  end,
  GetInfo = function(i) if good() then return QUESTS[i] end return nil end,
  GetAllCompletedQuestIDs = function()
    if not good() then return nil end
    return { 12, 456, 789, 92693 }
  end,
}

C_Reputation = {
  GetNumFactions = function() if good() then return 9 end return 0 end,
  GetFactionDataByIndex = function(i)
    if not good() then return nil end
    return {
      name = ({ "Stormwind", "Ironforge", "Darnassus" })[((i - 1) % 3) + 1],
      reaction = 5, currentStanding = 3100, currentReactionThreshold = 3000,
      nextReactionThreshold = 9000, factionID = 72, isHeader = false,
    }
  end,
}

C_CurrencyInfo = { GetCurrencyListSize = function() return good() and 0 or 0 end }
C_UnitAuras = {
  GetAuraDataByIndex = function(_, i, filter)
    if not good() then return nil end
    if filter == "HELPFUL" and i == 1 then
      return { name = "Mark of the Wild", spellId = 5232, applications = 0, duration = 3600, expirationTime = STUB.now + 640 }
    end
    return nil
  end,
}

GetNumMacros = function() return 0, 0 end
GetMacroInfo = function() return nil end
C_MountJournal = {
  GetNumDisplayedMounts = function() return good() and 1 or 0 end,
  GetDisplayedMountInfo = function() return "Cerulean Prideclaw" end,
}
GetTotalAchievementPoints = function() return 0 end

-- C_SkillInfo: collapsed headers hide their children until expanded.
local SKILL_TREE = {
  { name = "Professions", isHeader = true, isCollapsed = true, children = {
    { name = "Tailoring", rank = 26, maxRank = 75, skillID = 197 },
    { name = "Enchanting", rank = 23, maxRank = 75, skillID = 333 },
    { name = "First Aid", rank = 18, maxRank = 75, skillID = 129 },
    { name = "Fishing", rank = 2, maxRank = 75, skillID = 356 },
    { name = "Cooking", rank = 1, maxRank = 75, skillID = 185 },
  } },
  { name = "Weapon Skills", isHeader = true, isCollapsed = true, children = {
    { name = "Wands", rank = 5, maxRank = 75, skillID = 228 },
    { name = "Defense", rank = 12, maxRank = 75, skillID = 95 },
  } },
}
local function visibleSkills()
  local out = {}
  if not good() then return out end
  for _, node in ipairs(SKILL_TREE) do
    out[#out + 1] = node
    if node.isHeader and not node.isCollapsed then
      for _, child in ipairs(node.children) do out[#out + 1] = child end
    end
  end
  return out
end
C_SkillInfo = {
  GetNumSkillLines = function() return #visibleSkills() end,
  GetSkillLineInfo = function(i) return visibleSkills()[i] end,
  ExpandSkillHeader = function(i)
    local node = visibleSkills()[i]
    if node and node.isHeader and node.isCollapsed then node.isCollapsed = false end
  end,
}

GetProfessions = function() return 1, 2, 3, 4, 5 end
local PROF_INFO = {
  { "Tailoring", 26, 75, 197 }, { "Enchanting", 23, 75, 333 }, { "First Aid", 18, 75, 129 },
  { "Fishing", 2, 75, 356 }, { "Cooking", 1, 75, 185 },
}
GetProfessionInfo = function(idx)
  local p = PROF_INFO[idx]
  if not p then return nil end
  return p[1], "icon", p[2], p[3], 0, "", p[4]
end

local SPELL_LINES = {
  { name = "General", itemIndexOffset = 0, numSpellBookItems = 3 },
  { name = "Frost", itemIndexOffset = 3, numSpellBookItems = 2 },
}
local function spellAt(slot)
  if not good() then return nil end
  local spells = {
    { name = "Attack", spellID = 6603, itemType = 1, subName = "", isPassive = false },
    { name = "Conjure Food", spellID = 587, itemType = 1, subName = "", isPassive = false },
    { name = "Conjure Water", spellID = 5504, itemType = 1, subName = "", isPassive = false },
    { name = "Frostbolt", spellID = 116, itemType = 1, subName = "", isPassive = false },
    { name = "Frost Nova", spellID = 122, itemType = 1, subName = "", isPassive = false },
  }
  return spells[slot]
end
C_SpellBook = {
  GetNumSpellBookSkillLines = function() if good() then return #SPELL_LINES end return 0 end,
  GetSpellBookSkillLineInfo = function(i) if good() then return SPELL_LINES[i] end return nil end,
  GetSpellBookItemInfo = function(slot) return spellAt(slot) end,
}

GetBuildInfo = function() return "1.60.1", "70862", "Nov  6 2026", 16001 end
RequestTimePlayed = function() STUB.requestTimePlayedCalls = STUB.requestTimePlayedCalls + 1 end

-- Recipes: the client has C_TradeSkillUI.GetBaseProfessionInfo/GetAllRecipeIDs/
-- GetRecipeInfo but NOT GetTradeSkillLine.
C_TradeSkillUI = {
  GetBaseProfessionInfo = function() return { professionName = "Tailoring", professionID = 197, skillLineID = 197 } end,
  GetAllRecipeIDs = function() return { 1001, 1002, 1003 } end,
  GetRecipeInfo = function(id)
    return { name = "Recipe " .. tostring(id), learned = true, skillLineID = 197, recipeID = id }
  end,
}

-- ---------------------------------------------------------------------------
-- Optional SavedVariables dump (fixture generator for read_state.py)
-- ---------------------------------------------------------------------------
local function sortedKeys(t)
  local nums, strs = {}, {}
  for k in pairs(t) do
    if type(k) == "number" then nums[#nums + 1] = k
    else strs[#strs + 1] = tostring(k) end
  end
  table.sort(nums)
  table.sort(strs)
  return nums, strs
end

local function serialize(v, indent)
  local tv = type(v)
  if tv == "string" then return string.format("%q", v) end
  if tv == "number" or tv == "boolean" then return tostring(v) end
  if tv ~= "table" then return "nil" end
  local pad = string.rep("\t", indent)
  local pad2 = string.rep("\t", indent + 1)
  local nums, strs = sortedKeys(v)
  local parts = { "{\n" }
  for _, k in ipairs(nums) do
    parts[#parts + 1] = pad2 .. "[" .. tostring(k) .. "] = " .. serialize(v[k], indent + 1) .. ",\n"
  end
  for _, k in ipairs(strs) do
    parts[#parts + 1] = pad2 .. "[" .. string.format("%q", k) .. "] = " .. serialize(v[k], indent + 1) .. ",\n"
  end
  parts[#parts + 1] = pad .. "}"
  return table.concat(parts)
end

local function dumpDB(path)
  local f = assert(io.open(path, "w"))
  f:write("\nMuseState6DB = " .. serialize(MuseState6DB, 0) .. "\n")
  f:close()
  io.write("wrote " .. path .. "\n")
end

-- ---------------------------------------------------------------------------
-- Load the addon
-- ---------------------------------------------------------------------------
assert(loadfile("MuseState6/MuseState6.lua"))()

local function check(cond, msg)
  if not cond then
    io.stderr:write("FAIL: " .. msg .. "\n")
    os.exit(1)
  end
  io.write("ok - " .. msg .. "\n")
end

local DB = MuseState6DB
check(DB ~= nil, "SavedVariables global MuseState6DB created")
check(DB.debug.loads == 1, "load stamped (loads=1)")
check(DB.debug.handlerInstalled == true, "event handler installed before registration")
check(DB.debug.registered and DB.debug.registered >= 16, "events registered (" .. tostring(DB.debug.registered) .. ")")
check(#DB.debug.failed == 0, "no rejected event names")
check(type(DB.debug.lastLoadAtText) == "string", "load timestamp recorded")

STUB.Fire("ADDON_LOADED", "MuseState6")
STUB.Fire("PLAYER_LOGIN")
check(DB.debug.sessionActive == true, "login recorded before first collect")
check(type(DB.session.loginAt) == "number", "session.loginAt set")
check(STUB.requestTimePlayedCalls == 1, "RequestTimePlayed called once")

STUB.now = STUB.now + 5
STUB.RunTimers()
STUB.now = STUB.now + 5
STUB.Fire("QUEST_LOG_UPDATE")
STUB.Fire("TIME_PLAYED_MSG", 46794, 4247)

local key = DB.lastKey
local snap = DB.characters[key]
check(snap ~= nil, "snapshot written for " .. tostring(key))
check(snap.collectReason == "QUEST_LOG_UPDATE", "last collect reason recorded")
check(snap.character.level == 13, "level captured")
check(#snap.equipment == 11, "equipment captured (" .. #snap.equipment .. ")")
check(#snap.inventory >= 2, "inventory captured (" .. #snap.inventory .. ")")
check(snap.equippedBagCount == 5, "equipped bags captured via C_Container (" .. tostring(snap.equippedBagCount) .. ")")
check(snap.equippedBagsBySlot[20] ~= nil and snap.equippedBagsBySlot[24] ~= nil, "bag inventory-slot map populated")
check(snap.stats.attackPower == 11 - 2, "attack power survived a secret component (" .. tostring(snap.stats.attackPower) .. ")")
check(snap.diag.stats._ok == true, "stats section did not throw")
check(snap.questsCompletedCount == 4, "completed quests captured (" .. tostring(snap.questsCompletedCount) .. ")")
check(snap.questsCompletedSource == "C_QuestLog.GetAllCompletedQuestIDs", "completed quests source recorded")

local skillNames = {}
for _, s in ipairs(snap.skills) do skillNames[s.name] = true end
check(skillNames["Tailoring"] == true, "profession skill captured")
check(skillNames["Wands"] == true and skillNames["Defense"] == true, "weapon skills captured via C_SkillInfo")
check(#snap.skills == 7, "no duplicate skill rows (" .. #snap.skills .. ")")
check(DB.debug.skillExpandDone == true, "skill headers expanded once")

-- Secret *numbers* (the live 2026-11-08 failure): UnitHealth/UnitPower return a
-- number flagged secret. It must never be stored, compared, or merged.
STUB.secretHealth = true
STUB.secretMoney = true
STUB.now = STUB.now + 10
STUB.Fire("QUEST_LOG_UPDATE")
local secretSnap = DB.characters[key]
check(secretSnap.stats.health ~= 999999 and secretSnap.stats.health == 300, "secret health number not stored (kept last good)")
check(secretSnap.character.money == 8834, "secret money did not replace the last known value")
check(secretSnap.diag.stats._ok == true, "stats survived a secret number")

-- Simulate a previous in-memory snapshot that still holds a secret number (the
-- exact state v5 wrote into stats.health/power): the next merge must not throw.
secretSnap.stats.health = 999999
secretSnap.stats.power = 999999
STUB.now = STUB.now + 10
STUB.Fire("QUEST_LOG_UPDATE")
check(DB.debug.lastCollectOk == true, "merge tolerated secrets in the previous snapshot")
check(DB.characters[key].stats.health ~= 999999, "secret value not carried into the new snapshot")

-- Two consecutive collects must both succeed (v5 failed every collect after the
-- first one in the session).
local okBefore = DB.debug.collectsFailed
STUB.now = STUB.now + 10
STUB.Fire("BAG_UPDATE_DELAYED")
STUB.now = STUB.now + 10
STUB.Fire("BAG_UPDATE_DELAYED")
check(DB.debug.collectsFailed == okBefore, "consecutive collects all succeed")
STUB.secretHealth = false
STUB.secretMoney = false

STUB.Fire("TRADE_SKILL_SHOW")
STUB.RunTimers()
check(DB.recipes.professions["Tailoring"] ~= nil, "recipes captured without GetTradeSkillLine")
check(#DB.recipes.professions["Tailoring"].recipes == 3, "recipe list length")

local firstCollectedAt = DB.characters[key].collectedAt
local firstDataAt = DB.characters[key].dataAt

-- A collect that dies before any section runs (client API throwing at the top)
-- must be recorded, must keep the previous snapshot, and must not wedge later
-- collects.
local goodUnitName = UnitName
UnitName = function() error("simulated client API failure") end
STUB.now = STUB.now + 10
STUB.Fire("PLAYER_MONEY")
check(DB.debug.collectsFailed >= 1, "failed collect counted")
check(DB.debug.lastCollectOk == false, "failed collect visible in debug")
check(type(DB.debug.lastError) == "string", "failure message recorded")
check(DB.characters[key].collectedAt == firstCollectedAt, "failed collect did not overwrite the snapshot")
UnitName = goodUnitName
STUB.now = STUB.now + 10
STUB.Fire("PLAYER_MONEY")
check(DB.debug.lastCollectOk == true, "collect recovered after a failure")
check(DB.characters[key].collectedAt > firstCollectedAt, "recovered collect wrote a new snapshot")

-- A live session with a genuinely empty quest log must accept the empty list
-- (only degraded/core sections are pinned to the last good value).
STUB.emptyQuests = true
STUB.now = STUB.now + 10
STUB.Fire("QUEST_LOG_UPDATE")
check(#DB.characters[key].questLog == 0, "live empty quest log accepted (not pinned)")
STUB.emptyQuests = false
STUB.now = STUB.now + 10
STUB.Fire("QUEST_LOG_UPDATE")
check(#DB.characters[key].questLog == 3, "quest log repopulated")

firstCollectedAt = DB.characters[key].collectedAt
firstDataAt = DB.characters[key].dataAt

if os.getenv("MUSE_DUMP") then dumpDB(os.getenv("MUSE_DUMP")) end

-- Torn-down read: every live API returns nil/0 and the attack-power components
-- are secret. The snapshot must keep the good data (keep-last-good).
STUB.degraded = true
STUB.now = STUB.now + 3600
STUB.Fire("BAG_UPDATE_DELAYED") -- generic event still fires during teardown

local after = DB.characters[key]
check(after ~= nil, "snapshot still present after a degraded collect")
check(after.degraded == true, "degraded collect detected (" .. tostring(after.liveSignals) .. "/" .. tostring(after.liveSignalsMax) .. " live signals)")
check(after.collectedAt > firstCollectedAt, "attempt time advanced")
check(after.dataAt == firstDataAt, "dataAt stayed at the last good collect")
check(#after.equipment == 11, "equipment kept from previous")
check(#after.inventory >= 2, "inventory kept from previous")
check(after.equippedBagCount == 5, "equipped bags kept from previous")
check(#after.spellbook == 5, "spellbook kept from previous")
check(#after.reputations == 9, "reputations kept from previous")
check(after.stats.healthMax == 252, "stats kept from previous (healthMax)")
check(after.character.level == 13, "level kept from previous")
check(#after.keptFromPrevious > 0, "keptFromPrevious names the kept sections")
check(after.diag ~= nil and after.diag.bags._ok == true, "degraded collect did not abort")

if os.getenv("MUSE_DUMP_DEGRADED") then dumpDB(os.getenv("MUSE_DUMP_DEGRADED")) end

-- Normal logout: never re-collect during teardown (this is what zeroed v3).
DB.debug.sessionCollects = 5
local beforeLogoutAt = after.collectedAt
STUB.Fire("PLAYER_LOGOUT")
check(DB.debug.logoutCollected == false, "normal logout did not re-collect")
check(DB.characters[key].collectedAt == beforeLogoutAt, "normal logout preserved the snapshot")

-- A session with zero successful collects still gets one guarded attempt.
DB.debug.sessionCollects = 0
STUB.Fire("PLAYER_LOGOUT")
check(DB.debug.logoutCollected == true, "logout collects when the session had no collect")
check(DB.characters[key].dataAt == firstDataAt, "logout-first-collect kept the last good data")

check(#DB.debug.attempts >= 2, "collect attempts recorded (" .. #DB.debug.attempts .. ")")
check(DB.debug.lastDegraded == true, "debug.lastDegraded set")
check(DB.debug.lastCollectOk == true, "last collect recorded as ok (guarded)")
check(DB.debug.logoutCollected == true, "logout collect ran because the session had no collect")

-- Watchdog must self-heal: after a long gap it collects on its own.
local before = DB.debug.collects
STUB.now = STUB.now + 600
for _ = 1, 4 do STUB.Tick(30) end
check(type(DB.debug.lastHeartbeatAt) == "number", "watchdog heartbeat stamped")
check(DB.debug.collects > before, "watchdog fired a collect after a long gap")

-- Slash command must not error and must run a collect.
SlashCmdList["MUSESTATE6"]()
check(#STUB.printed > 0, "slash command printed a status line")

-- Legacy/classic-shaped client: every modern namespace absent. The addon must
-- still load a snapshot and no section may throw.
C_SkillInfo, C_Container, C_QuestLog, C_TradeSkillUI = nil, nil, nil, nil
C_UnitAuras, C_Reputation, C_CurrencyInfo, C_Map = nil, nil, nil, nil
C_SpellBook, C_MountJournal, Enum, issecretvalue, C_Timer = nil, nil, nil, nil, nil
STUB.degraded = false
STUB.now = STUB.now + 10
STUB.Fire("PLAYER_ENTERING_WORLD")
local legacySnap = DB.characters[key]
local bad = {}
for name, d in pairs(legacySnap.diag) do
  if type(d) == "table" and d._ok == false then bad[#bad + 1] = name end
end
check(#bad == 0, "legacy client: no section threw" .. (#bad > 0 and (" (" .. table.concat(bad, ",") .. ")") or ""))
check(legacySnap.character.level == 13, "legacy client: identity still captured")
check(legacySnap.diag.skills.C_SkillInfo == "MISSING", "legacy client: missing C_SkillInfo recorded")
check(legacySnap.diag.quests.completed == "MISSING", "legacy client: missing completed-quest API recorded")

io.write("\nALL CHECKS PASSED\n")
