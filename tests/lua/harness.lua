-- tests/lua/harness.lua: offline stub harness for WoWState/WoWState.lua.
--
-- Run:
--   luajit tests/lua/harness.lua
--   lua tests/lua/harness.lua
--
-- Optional fixture generation:
--   WOWSTATE_DUMP=/path          write a healthy WoWStateDB SavedVariables file
--   WOWSTATE_DUMP_DEGRADED=/path write a post-teardown (degraded) snapshot

local STUB = {
  now = 1794123317,
  degraded = false,
  printed = {},
  timers = {},
  frames = {},
  requestTimePlayedCalls = 0,
  zone = "Elwynn Forest",
  subZone = "Goldshire",
  mapPosNil = false,
  emptyTalents = false,
  emptyQuests = false,
  secretHealth = false,
  secretMoney = false,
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
    return { interval = interval, fn = fn }
  end,
}

-- ---------------------------------------------------------------------------
-- Client data (fully synthetic)
-- ---------------------------------------------------------------------------
Enum = {
  SpellBookSpellBank = { Player = 0 },
  SpellBookItemType = { FutureSpell = 2 },
}
SlashCmdList = {}

local EQUIP = {
  [4] = "|cnIQ1:|Hitem:271655::::::::13:1482::75:::::::|h[Apprentice Shirt]|h|r",
  [5] = "|cnIQ0:|Hitem:1433::::::::13:1482:::::::::|h[Patchwork Armor]|h|r",
  [6] = "|cnIQ1:|Hitem:4672::::::::13:1482:::::::::|h[Ancestral Belt]|h|r",
  [7] = "|cnIQ2:|Hitem:263307::::::::13:1482::11:::::::|h[Shadowgale Pants]|h|r",
  [8] = "|cnIQ1:|Hitem:14086::::::::13:1482:::::::::|h[Beaded Sandals]|h|r",
  [9] = "|cnIQ1:|Hitem:263425::::::::13:1482::11:::::::|h[Elegant Cuffs]|h|r",
  [10] = "|cnIQ1:|Hitem:3290::::::::13:1482:::::::::|h[Ancestral Gloves]|h|r",
  [11] = "|cnIQ1:|Hitem:264908::::::::13:1482::11:::::::|h[Ancient Heirloom]|h|r",
  [15] = "|cnIQ1:|Hitem:4692::::::::13:1482:::::::::|h[Ceremonial Cloak]|h|r",
  [17] = "|cnIQ2:|Hitem:15969::::::::13:1482:::1:12760::::::|h[Beaded Orb]|h|r",
  [18] = "|cnIQ2:|Hitem:263430::::::::13:1482::11:::::::|h[Windbough Wand]|h|r",
  [31] = "|cnIQ1:|Hitem:4240::::::::13:1482:::::::::|h[Woolen Bag]|h|r",
  [32] = "|cnIQ1:|Hitem:4240::::::::13:1482:::::::::|h[Woolen Bag]|h|r",
  [33] = "|cnIQ1:|Hitem:4240::::::::13:1482:::::::::|h[Woolen Bag]|h|r",
  [34] = "|cnIQ1:|Hitem:4240::::::::13:1482:::::::::|h[Woolen Bag]|h|r",
  [35] = "|cnIQ1:|Hitem:4496::::::::13:1482:::::::::|h[Small Brown Pouch]|h|r",
}

local function good()
  return not STUB.degraded
end

UnitName = function() if good() then return "Lyra" end return nil end
GetRealmName = function() if good() then return "Azeroth" end return nil end
UnitClass = function() if good() then return "Mage", "MAGE" end return nil, nil end
UnitRace = function() if good() then return "High Elf" end return nil end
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
GetBindLocation = function() if good() then return "Goldshire" end return nil end
GetGuildInfo = function() return nil end
UnitIsPVP = function() return good() end
UnitHealth = function()
  if not good() then return 0 end
  if STUB.secretHealth then return 999999 end
  return 300
end
UnitHealthMax = function() if good() then return 252 end return 0 end
UnitPowerType = function() return 0 end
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
GetSpellBonusDamage = function() return good() and 2 or 0 end
GetSpellBonusHealing = function() return good() and 2 or 0 end
GetDodgeChance = function() return good() and 5.29 or 0 end
GetParryChance = function() return 0 end
GetBlockChance = function() return 0 end

UnitAttackPower = function()
  if not good() then return 0, secret(), 0 end
  return 11, secret(), -2
end

GetZoneText = function() if good() then return STUB.zone end return nil end
GetSubZoneText = function() if good() then return STUB.subZone end return nil end
GetRealZoneText = function() if good() then return STUB.zone end return nil end
GetMinimapZoneText = function() if good() then return STUB.subZone end return nil end
GetInstanceInfo = function() if good() then return STUB.zone, "none", 0, "" end return nil end

C_Map = {
  GetBestMapForUnit = function() if good() then return 2521 end return nil end,
  GetPlayerMapPosition = function()
    if not good() or STUB.mapPosNil then return nil end
    return { GetXY = function() return 0.4742, 0.6981 end }
  end,
  GetMapInfo = function() if good() then return { name = STUB.zone } end return nil end,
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
    if bagID == -1 then return 28 end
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
    if bagID == -1 and slot == 1 then
      return { hyperlink = "|cnIQ2:|Hitem:2589::::::::13:1482:::::::::|h[Linen Cloth]|h|r", stackCount = 20 }
    end
    return nil
  end,
  GetContainerItemLink = function() return nil end,
  ContainerIDToInventoryID = function(bagID) return 30 + bagID end,
}

local QUESTS = {
  { title = "Kobold Camp Cleanup", questID = 7, level = 2, isComplete = false },
  { title = "A Threat Within", questID = 783, level = 1, isComplete = true },
  { title = "Rest and Relaxation", questID = 2158, level = 5, isComplete = false },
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
  GetNumFactions = function() if good() then return 6 end return 0 end,
  GetFactionDataByIndex = function(i)
    if not good() then return nil end
    return {
      name = ({ "Stormwind", "Ironforge", "Darnassus" })[((i - 1) % 3) + 1],
      reaction = 5, currentStanding = 3100, currentReactionThreshold = 3000,
      nextReactionThreshold = 9000, factionID = 72, isHeader = false,
    }
  end,
}

C_CurrencyInfo = { GetCurrencyListSize = function() return 0 end }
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
  GetDisplayedMountInfo = function() return "Brown Horse" end,
}
GetTotalAchievementPoints = function() return 0 end

GetNumTalentTabs = function()
  if not good() or STUB.emptyTalents then return 0 end
  return 1
end
GetTalentTabInfo = function() return "Frost", nil, 4 end
GetNumTalents = function() return 1 end
GetTalentInfo = function() return "Improved Frostbolt", nil, 1, 1, 4, 5 end
GetSpecialization = function()
  if not good() or STUB.emptyTalents then return nil end
  return 3
end
GetSpecializationInfo = function() return 64, "Frost", "Freezes foes", nil, "DAMAGER" end

local SKILL_TREE = {
  { name = "Professions", isHeader = true, isCollapsed = true, children = {
    { name = "Tailoring", rank = 26, maxRank = 75, skillID = 197, isWeaponSkill = false },
    { name = "Enchanting", rank = 23, maxRank = 75, skillID = 333, isWeaponSkill = false },
    { name = "First Aid", rank = 18, maxRank = 75, skillID = 129, isWeaponSkill = false },
    { name = "Fishing", rank = 2, maxRank = 75, skillID = 356, isWeaponSkill = false },
    { name = "Cooking", rank = 1, maxRank = 75, skillID = 185, isWeaponSkill = false },
  } },
  { name = "Weapon Skills", isHeader = true, isCollapsed = true, children = {
    { name = "Wands", rank = 5, maxRank = 75, skillID = 228, isWeaponSkill = true },
    { name = "Defense", rank = 12, maxRank = 75, skillID = 95, isWeaponSkill = true },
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

GetBuildInfo = function() return "1.15.7", "60000", "Nov 10 2026", 11507 end
RequestTimePlayed = function() STUB.requestTimePlayedCalls = STUB.requestTimePlayedCalls + 1 end

C_TradeSkillUI = {
  GetBaseProfessionInfo = function() return { professionName = "Tailoring", professionID = 197, skillLineID = 197 } end,
  GetAllRecipeIDs = function() return { 1001, 1002, 1003 } end,
  GetRecipeInfo = function(id)
    return { name = "Recipe " .. tostring(id), learned = true, skillLineID = 197, recipeID = id }
  end,
}

-- ---------------------------------------------------------------------------
-- Optional SavedVariables dump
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
  f:write("\nWoWStateDB = " .. serialize(WoWStateDB, 0) .. "\n")
  f:close()
  io.write("wrote " .. path .. "\n")
end

local function check(cond, msg)
  if not cond then
    io.stderr:write("FAIL: " .. msg .. "\n")
    os.exit(1)
  end
  io.write("ok - " .. msg .. "\n")
end

-- ---------------------------------------------------------------------------
-- Load addon with pre-existing DB.debug.skillExpandDone = true to verify
-- per-session expansion still runs on session 2+.
-- ---------------------------------------------------------------------------
WoWStateDB = { debug = { skillExpandDone = true } }
assert(loadfile("WoWState/WoWState.lua"))()

local DB = WoWStateDB
check(DB ~= nil, "SavedVariables global WoWStateDB created")
check(DB.debug.loads == 1, "load stamped (loads=1)")
check(DB.debug.skillExpandDone == false, "persisted skillExpandDone reset on load")
check(DB.debug.handlerInstalled == true, "event handler installed before registration")
check(DB.debug.registered and DB.debug.registered >= 16, "events registered (" .. tostring(DB.debug.registered) .. ")")
check(#DB.debug.failed == 0, "no rejected event names")
check(type(DB.debug.lastLoadAtText) == "string", "load timestamp recorded")

STUB.Fire("ADDON_LOADED", "WoWState")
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
check(DB.playtimeByChar[key] ~= nil and DB.playtimeByChar[key].totalSec == 46794, "per-character playtime captured")
check(snap.character.playtime ~= nil and snap.character.playtime.totalSec == 46794, "playtime attached to character snapshot")
check(#snap.equipment == 11, "equipment captured (" .. #snap.equipment .. ")")
check(#snap.inventory >= 2, "inventory captured (" .. #snap.inventory .. ")")
check(snap.equippedBagCount == 5, "equipped bags captured via C_Container (" .. tostring(snap.equippedBagCount) .. ")")
check(snap.equippedBagsBySlot[31] ~= nil and snap.equippedBagsBySlot[35] ~= nil, "bag inventory-slot map populated")
check(snap.stats.attackPower == 11 - 2, "attack power survived a secret component (" .. tostring(snap.stats.attackPower) .. ")")
check(snap.diag.stats._ok == true, "stats section did not throw")
check(snap.questsCompletedCount == 4, "completed quests captured (" .. tostring(snap.questsCompletedCount) .. ")")
check(snap.questsCompletedSource == "C_QuestLog.GetAllCompletedQuestIDs", "completed quests source recorded")
check(snap.talents.specialization and snap.talents.specialization.name == "Frost", "retail specialization captured")

local skillByName = {}
for _, s in ipairs(snap.skills) do skillByName[s.name] = s end
check(skillByName["Tailoring"] ~= nil, "profession skill captured")
check(skillByName["Wands"] ~= nil and skillByName["Defense"] ~= nil, "weapon skills captured via C_SkillInfo")
check(skillByName["Wands"].isWeaponSkill == true, "isWeaponSkill boolean preserved (not dropped)")
check(skillByName["Tailoring"].isWeaponSkill == false, "non-weapon skill boolean preserved")
check(#snap.skills == 7, "no duplicate skill rows (" .. #snap.skills .. ")")
check(DB.debug.skillExpandDone == true, "skill headers expanded in fresh session")

-- Secret playtime event must be ignored safely without erasing valid playtime
STUB.Fire("TIME_PLAYED_MSG", 999999, 999999)
check(DB.playtimeByChar[key].totalSec == 46794, "secret TIME_PLAYED_MSG ignored")

-- Bank capture + preservation after BANKFRAME_CLOSED without marking partial
STUB.now = STUB.now + 5
STUB.Fire("BANKFRAME_OPENED")
check(DB.characters[key].bankCaptured == true and #DB.characters[key].bank == 1, "bank captured while open")
local bankTs = DB.characters[key].bankCapturedAt
STUB.now = STUB.now + 5
STUB.Fire("BANKFRAME_CLOSED")
check(DB.characters[key].bankCaptured == false, "bankCaptured false when bank closed")
check(DB.characters[key].bank ~= nil and #DB.characters[key].bank == 1, "bank items preserved when bank closed")
check(DB.characters[key].bankCapturedAt == bankTs, "bankCapturedAt preserved")
check(DB.characters[key].partial == false, "bank preservation does not mark snapshot partial")

-- Zone transition where GetPlayerMapPosition returns nil must NOT leak old coords
STUB.zone = "The Deadmines"
STUB.subZone = "Goblin Foundry"
STUB.mapPosNil = true
STUB.now = STUB.now + 5
STUB.Fire("ZONE_CHANGED_NEW_AREA")
check(DB.characters[key].location.zone == "The Deadmines", "zone updated on zone change")
check(DB.characters[key].location.x == nil and DB.characters[key].location.y == nil, "old zone coordinates do not leak across zones")
STUB.zone = "Elwynn Forest"
STUB.subZone = "Goldshire"
STUB.mapPosNil = false
STUB.now = STUB.now + 5
STUB.Fire("ZONE_CHANGED_NEW_AREA")
check(DB.characters[key].location.x == 47.42, "coordinates restored in outdoor zone")

-- Secret numbers in live session
STUB.secretHealth = true
STUB.secretMoney = true
STUB.now = STUB.now + 10
STUB.Fire("QUEST_LOG_UPDATE")
local secretSnap = DB.characters[key]
check(secretSnap.stats.health ~= 999999 and secretSnap.stats.health == 300, "secret health number not stored (kept last good)")
check(secretSnap.character.money == 8834, "secret money did not replace last known value")
check(secretSnap.diag.stats._ok == true, "stats survived a secret number")

-- Secret numbers left in previous snapshot must not crash merge
secretSnap.stats.health = 999999
secretSnap.stats.power = 999999
STUB.now = STUB.now + 10
STUB.Fire("QUEST_LOG_UPDATE")
check(DB.debug.lastCollectOk == true, "merge tolerated secrets in previous snapshot")
check(DB.characters[key].stats.health ~= 999999, "secret value not carried into new snapshot")
STUB.secretHealth = false
STUB.secretMoney = false

STUB.Fire("TRADE_SKILL_SHOW")
STUB.RunTimers()
check(DB.recipes.professions["Tailoring"] ~= nil, "recipes captured without GetTradeSkillLine")
check(#DB.recipes.professions["Tailoring"].recipes == 3, "recipe list length")

local firstCollectedAt = DB.characters[key].collectedAt
local firstDataAt = DB.characters[key].dataAt

-- Failed collect must be recorded without wedging subsequent collects
local goodDate = date
local failOnCall = 2
local dateCalls = 0
date = function(f, t)
  dateCalls = dateCalls + 1
  if dateCalls == failOnCall then error("simulated client failure") end
  return goodDate(f, t)
end
STUB.now = STUB.now + 10
STUB.Fire("PLAYER_MONEY")
date = goodDate
check(DB.debug.collectsFailed >= 1, "failed collect counted")
check(DB.debug.lastCollectOk == false, "failed collect visible in debug")
check(type(DB.debug.lastError) == "string", "failure message recorded")
check(DB.characters[key].collectedAt == firstCollectedAt, "failed collect did not overwrite snapshot")
STUB.now = STUB.now + 10
STUB.Fire("PLAYER_MONEY")
check(DB.debug.lastCollectOk == true, "collect recovered after failure")
check(DB.characters[key].collectedAt > firstCollectedAt, "recovered collect wrote new snapshot")

-- Live session with empty quest log accepts empty list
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

if os.getenv("WOWSTATE_DUMP") then dumpDB(os.getenv("WOWSTATE_DUMP")) end

-- Torn-down / degraded read keeps last good data including map sections, talents, and questsCompleted metadata
STUB.degraded = true
STUB.emptyTalents = true
STUB.now = STUB.now + 3600
STUB.Fire("BAG_UPDATE_DELAYED")

local after = DB.characters[key]
check(after ~= nil, "snapshot still present after degraded collect")
check(after.degraded == true, "degraded collect detected (" .. tostring(after.liveSignals) .. "/" .. tostring(after.liveSignalsMax) .. " live signals)")
check(after.collectedAt > firstCollectedAt, "attempt time advanced")
check(after.dataAt == firstDataAt, "dataAt stayed at last good collect")
check(#after.equipment == 11, "equipment kept from previous")
check(#after.inventory >= 2, "inventory kept from previous")
check(after.equippedBagCount == 5, "equipped bags kept from previous")
check(#after.spellbook == 5, "spellbook kept from previous")
check(after.knownSpellIDs[116] == "Frostbolt", "knownSpellIDs map kept from previous")
check(after.equippedBagsBySlot[31] ~= nil, "equippedBagsBySlot map kept from previous")
check(#after.reputations == 6, "reputations kept from previous")
check(after.talents and #after.talents.tabs == 1 and after.talents.specialization.name == "Frost", "talents + specialization kept from previous")
check(after.questsCompletedCount == 4 and after.questsCompletedSource == "C_QuestLog.GetAllCompletedQuestIDs", "questsCompleted metadata kept from previous")
check(after.stats.healthMax == 252, "stats kept from previous (healthMax)")
check(after.character.level == 13, "level kept from previous")
check(after.location.x == 47.42, "degraded teardown preserved location coordinates")
check(#after.keptFromPrevious > 0, "keptFromPrevious names kept sections")

if os.getenv("WOWSTATE_DUMP_DEGRADED") then dumpDB(os.getenv("WOWSTATE_DUMP_DEGRADED")) end

-- Normal logout: never re-collect during teardown
DB.debug.sessionCollects = 5
local beforeLogoutAt = after.collectedAt
STUB.Fire("PLAYER_LOGOUT")
check(DB.debug.logoutCollected == false, "normal logout did not re-collect")
check(DB.characters[key].collectedAt == beforeLogoutAt, "normal logout preserved snapshot")

-- Zero-collect session gets one guarded attempt at logout
DB.debug.sessionCollects = 0
STUB.Fire("PLAYER_LOGOUT")
check(DB.debug.logoutCollected == true, "logout collects when session had no collect")
check(DB.characters[key].dataAt == firstDataAt, "logout-first-collect kept last good data")

-- Zero-collect logout where collect throws sets logoutCollected = false
DB.debug.sessionCollects = 0
dateCalls = 0
date = function(f, t)
  dateCalls = dateCalls + 1
  if dateCalls == 3 then error("logout failure") end
  return goodDate(f, t)
end
STUB.Fire("PLAYER_LOGOUT")
date = goodDate
check(DB.debug.logoutCollected == false, "logoutCollected is false when fallback collect fails")
check(type(DB.debug.logoutCollectError) == "string", "logoutCollectError recorded on fallback failure")

-- Watchdog self-heals after long gap
local before = DB.debug.collects
STUB.now = STUB.now + 600
for _ = 1, 4 do STUB.Tick(30) end
check(type(DB.debug.lastHeartbeatAt) == "number", "watchdog heartbeat stamped")
check(DB.debug.collects > before, "watchdog fired a collect after long gap")

-- Slash commands
STUB.printed = {}
SlashCmdList["WOWSTATE"]("help")
check(#STUB.printed == 1 and string.find(STUB.printed[1], "/wowstate", 1, true) ~= nil, "slash help printed usage")

STUB.printed = {}
local collectsBeforeStatus = DB.debug.collects
SlashCmdList["WOWSTATE"]("status")
check(#STUB.printed == 1 and DB.debug.collects == collectsBeforeStatus, "slash status printed without triggering collect")

STUB.printed = {}
SlashCmdList["WOWSTATE"]("")
check(#STUB.printed == 1 and DB.debug.collects == collectsBeforeStatus + 1, "slash default refreshed snapshot")

-- Legacy/classic-shaped client: every modern namespace nil
C_SkillInfo, C_Container, C_QuestLog, C_TradeSkillUI = nil, nil, nil, nil
C_UnitAuras, C_Reputation, C_CurrencyInfo, C_Map = nil, nil, nil, nil
C_SpellBook, C_MountJournal, Enum, issecretvalue, C_Timer = nil, nil, nil, nil, nil
GetSpecialization, GetSpecializationInfo = nil, nil
STUB.degraded = false
STUB.emptyTalents = false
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
