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
  realm = "Azeroth",
  blankProfession = false,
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
  PowerType = { ArcaneCharges = 16 },
  BagIndex = { Reagentbank = -3, AccountBankTab_1 = 12 },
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

UnitName = function(unit)
  if not good() then return nil end
  if unit == "pet" then return "Water Elemental" end
  return "Lyra"
end
GetRealmName = function() if good() then return STUB.realm end return nil end
UnitClass = function() if good() then return "Mage", "MAGE" end return nil, nil end
UnitRace = function() if good() then return "High Elf" end return nil end
UnitFactionGroup = function() if good() then return "Alliance" end return nil end
UnitLevel = function(unit)
  if not good() then return 0 end
  return 13
end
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
UnitHealth = function(unit)
  if not good() then return 0 end
  if unit == "pet" then return 180 end
  if STUB.secretHealth then return 999999 end
  return 300
end
UnitHealthMax = function(unit)
  if not good() then return 0 end
  if unit == "pet" then return 180 end
  return 252
end
UnitPowerType = function() return 0, "MANA" end
UnitPower = function(unit, pt)
  if not good() then return 0 end
  if pt == 16 then return 3 end
  if unit == "pet" then return 120 end
  return 300
end
UnitPowerMax = function(unit, pt)
  if not good() then return 0 end
  if pt == 4 then return 5 end
  if pt == 16 then return 4 end
  if unit == "pet" then return 200 end
  return 651
end
UnitCharacterPoints = function() return 0 end
UnitStat = function(_, i)
  if not good() then return 0, 0, 0, 0 end
  local base = ({ 21, 29, 26, 46, 36 })[i]
  return base, base + 4, 4, 0
end
UnitArmor = function(unit)
  if not good() then return 0, 0, 0, 0, 0 end
  if unit == "pet" then return 110, 110, 110, 0, 0 end
  return 88, 232, 232, 144, 0
end
GetAverageItemLevel = function()
  if not good() then return 0, 0, 0 end
  return 615.0, 612.5, 610.0
end
GetCritChance = function() return good() and 3.09 or 0 end
GetSpellCritChance = function(school)
  if not good() then return 0 end
  if school then return 4.5 + (school * 0.1) end
  return 4.89
end
GetSpellPenetration = function() return good() and 12 or 0 end
GetHitModifier = function() return good() and 1.0 or 0 end
GetSpellHitModifier = function() return good() and 2.0 or 0 end
GetHaste = function() return good() and 7.25 or 0 end
GetSpellHaste = function() return good() and 7.25 or 0 end
GetMeleeHaste = function() return good() and 1.99 or 0 end
GetMastery = function() return good() and 8.0 or 0 end
GetMasteryEffect = function()
  if not good() then return 0, 0 end
  return 18.4, 1.5
end
CR_PARRY = 4
CR_CRIT_MELEE = 9
CR_HASTE_SPELL = 20
CR_VERSATILITY_DAMAGE_DONE = 29
CR_VERSATILITY_DAMAGE_TAKEN = 30
GetCombatRating = function(id)
  if not good() then return 0 end
  if id == 29 then return 120 end
  if id == 9 then return 45 end
  if id == 20 then return 80 end
  return 0
end
GetCombatRatingBonus = function(id)
  if not good() then return 0 end
  if id == 29 then return 3.2 end
  if id == 30 then return 1.6 end
  if id == 9 then return 1.5 end
  if id == 20 then return 2.5 end
  return 0
end
GetVersatilityBonus = function(id)
  if not good() then return 0 end
  if id == 29 then return 0.5 end
  if id == 30 then return 0.25 end
  return 0
end
GetLifesteal = function() return good() and 2.1 or 0 end
GetAvoidance = function() return good() and 1.4 or 0 end
GetSpeed = function() return good() and 3.0 or 0 end
GetManaRegen = function() return good() and 9.0 or 0, good() and 0.001 or 0 end
GetSpellBonusDamage = function() return good() and 2 or 0 end
GetSpellBonusHealing = function() return good() and 2 or 0 end
GetDodgeChance = function() return good() and 5.29 or 0 end
GetParryChance = function() return 0 end
GetBlockChance = function() return 0 end
GetShieldBlock = function() return good() and 42 or 0 end
UnitDefense = function()
  if not good() then return 0, 0 end
  return 65, 5
end
UnitResistance = function(_, school)
  if not good() then return 0, 0, 0, 0 end
  return school * 2, school * 3, school, 0
end

UnitAttackPower = function(unit)
  if not good() then return 0, secret(), 0 end
  if unit == "pet" then return 45, 5, 0 end
  return 11, secret(), -2
end
UnitRangedAttackPower = function()
  if not good() then return 0, secret(), 0 end
  return 24, secret(), -4
end
GetRangedCritChance = function() return good() and 4.2 or 0 end
GetRangedHaste = function() return good() and 2.5 or 0 end
UnitRangedDamage = function()
  if not good() then return 0, 0, 0, 0, 0, 1 end
  return 2.4, 32, 48, 2, 0, 1.0
end
UnitDamage = function()
  if not good() then return 0, 0, 0, 0, 0, 0, 1 end
  return 18, 29, 0, 0, 1, 0, 1.0
end
UnitAttackSpeed = function()
  if not good() then return 0, nil end
  return 1.8, nil
end
GetExpertise = function()
  if not good() then return 0, 0, 0 end
  return 3, 0, 2
end
GetArmorPenetration = function() return good() and 5.5 or 0 end
GetUnitSpeed = function()
  if not good() then return 0, 0, 0, 0 end
  return 7.0, 7.0, 0, 4.72
end

C_Item = {
  GetDetailedItemLevelInfo = function(link)
    if not good() then return nil end
    if string.find(tostring(link), "item:15969:", 1, true) then return 25 end
    return 18
  end,
  GetItemNameByID = function(id)
    if not good() then return nil end
    return "Item #" .. tostring(id)
  end,
}
C_Spell = {
  GetSpellInfo = function(id)
    if not good() then return nil end
    return { name = "Frost Bite #" .. tostring(id) }
  end,
}

GetZoneText = function() if good() then return STUB.zone end return nil end
GetSubZoneText = function() if good() then return STUB.subZone end return nil end
GetRealZoneText = function() if good() then return STUB.zone end return nil end
GetMinimapZoneText = function() if good() then return STUB.subZone end return nil end
GetInstanceInfo = function() if good() then return "Eastern Kingdoms", "none", 0, "" end return nil end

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
    if bagID == -1 or bagID == -3 or bagID == 12 then return 28 end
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
    if bagID == -3 and slot == 1 then
      return { hyperlink = "|cnIQ1:|Hitem:4306::::::::13:1482:::::::::|h[Silk Cloth]|h|r", stackCount = 10 }
    end
    if bagID == 12 and slot == 1 then
      return { hyperlink = "|cnIQ2:|Hitem:210771::::::::13:1482:::::::::|h[Warband Flask]|h|r", stackCount = 5 }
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
  GetNumFactions = function() if good() then return 3 end return 0 end,
  GetFactionDataByIndex = function(i)
    if not good() then return nil end
    local names = { "Stormwind", "Ironforge", "Darnassus" }
    local ids = { 72, 47, 69 }
    return {
      name = names[i],
      reaction = 5, currentStanding = 3100, currentReactionThreshold = 3000,
      nextReactionThreshold = 9000, factionID = ids[i], isHeader = false,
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
C_ClassTalents = {
  GetActiveConfigID = function()
    if not good() or STUB.emptyTalents then return nil end
    return 101
  end,
  GetActiveHeroTalentSpec = function()
    if not good() or STUB.emptyTalents then return nil end
    return 55
  end,
}
C_Traits = {
  GenerateImportString = function(cfg)
    if not good() or STUB.emptyTalents or cfg ~= 101 then return "" end
    return "CAEAAAAAAAAAAAAAAAAAAAAAAYZmZMLzMzMzMmZGzMMzMzYMmZMzMzMzMzMzMzMzMzMA"
  end,
  GetConfigInfo = function(cfg)
    if not good() or STUB.emptyTalents or cfg ~= 101 then return nil end
    return { name = "Raid Frost", treeIDs = { 700 } }
  end,
  GetTreeNodes = function(treeID)
    if not good() or STUB.emptyTalents or treeID ~= 700 then return {} end
    return { 8001 }
  end,
  GetNodeInfo = function(_, nodeID)
    if not good() or STUB.emptyTalents or nodeID ~= 8001 then return nil end
    return { activeRank = 2, ranksPurchased = 2, maxRanks = 2, activeEntry = { entryID = 9001 } }
  end,
  GetEntryInfo = function(_, entryID)
    if entryID == 9001 then return { definitionID = 9101 } end
    return nil
  end,
  GetDefinitionInfo = function(defID)
    if defID == 9101 then return { spellID = 44614 } end
    return nil
  end,
}

GetPVPLifetimeStats = function()
  if not good() then return nil end
  return 1234, 0, 4
end
UnitHonorLevel = function() return good() and 22 or nil end
UnitHonor = function() return good() and 1500 or nil end
UnitHonorMax = function() return good() and 8800 or nil end
GetPersonalRatedInfo = function(bracket)
  if not good() then return nil end
  if bracket == 9 then return 1840, 1900, 1840, 42, 24, 8, 5 end
  return 0, 0, 0, 0, 0, 0, 0
end

GetNumSavedInstances = function() return good() and 1 or 0 end
GetSavedInstanceInfo = function()
  if not good() then return nil end
  return "Nerub-ar Palace", 555001, 172800, 14, true, false, 0, true, 20, "Normal", 8, 5
end
GetNumSavedWorldBosses = function() return good() and 1 or 0 end
GetSavedWorldBossInfo = function()
  if not good() then return nil end
  return "Aggregation of Horrors", 9001, 172800
end
C_ChallengeMode = {
  GetOverallDungeonScore = function() return good() and 2450 or nil end,
  GetMapUIInfo = function(mapID)
    if mapID == 375 then return "Mists of Tirna Scithe" end
    return nil
  end,
}
C_MythicPlus = {
  GetOwnedKeystoneChallengeMapID = function() return good() and 375 or nil end,
  GetOwnedKeystoneLevel = function() return good() and 10 or nil end,
  GetRunHistory = function() return good() and { {}, {}, {} } or nil end,
}
C_WeeklyRewards = {
  HasAvailableRewards = function() return good() and false or nil end,
  GetActivities = function()
    if not good() then return {} end
    return {
      { type = 1, index = 1, threshold = 1, progress = 3, level = 10 },
      { type = 3, index = 1, threshold = 2, progress = 1, level = 14 },
    }
  end,
}

UnitExists = function(unit) return good() and unit == "pet" end
UnitCreatureFamily = function() return good() and "Elemental" or nil end
UnitCreatureType = function() return good() and "Elemental" or nil end
GetPetExperience = function() return good() and 100 or nil, good() and 400 or nil end
GetPetHappiness = function() return good() and 3 or nil, good() and 125 or nil, good() and 0 or nil end
GetPetLoyalty = function() return good() and "Loyalty Level 6" or nil end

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
  GetBaseProfessionInfo = function()
    if STUB.blankProfession then return { professionName = "", professionID = nil } end
    return { professionName = "Tailoring", professionID = 197, skillLineID = 197 }
  end,
  GetAllRecipeIDs = function() return { 1001, 1002, 1003, 1004 } end,
  GetRecipeInfo = function(id)
    return { name = "Recipe " .. tostring(id), learned = (id ~= 1004), skillLineID = 197, recipeID = id }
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
check(snap.stats.rangedAttackPower == 24 - 4, "ranged attack power survived a secret component (" .. tostring(snap.stats.rangedAttackPower) .. ")")
check(snap.stats.itemLevel and snap.stats.itemLevel.equipped == 612.5 and snap.stats.itemLevel.overall == 615.0, "average item level captured")
check(snap.stats.attributes.strength.posBuff == 4 and snap.stats.armorParts.base == 88, "stat & armor breakdowns captured")
check(snap.stats.resistances and snap.stats.resistances.fire.total == 6, "elemental resistances captured")
check(snap.stats.defense and snap.stats.defense.total == 70 and snap.stats.blockValue == 42, "defense & block value captured")
check(snap.stats.spellCritBySchool and snap.stats.spellCritBySchool.fire ~= nil, "per-school spell crit captured")
check(snap.stats.haste == 7.25 and snap.stats.mastery == 18.4 and snap.stats.leech == 2.1, "secondary & tertiary stats captured")
check(snap.stats.versatility and snap.stats.versatility.damageDone == 3.7 and snap.stats.versatility.rating == 120, "versatility captured")
check(snap.stats.combatRatings and snap.stats.combatRatings.parry == nil and snap.stats.combatRatings.critSpell == nil and snap.stats.combatRatings.hasteSpell.rating == 80, "combat ratings captured (zeros omitted)")
check(snap.stats.secondaryPowers and snap.stats.secondaryPowers.arcaneCharges.current == 3 and snap.stats.secondaryPowers.comboPoints == nil, "class-gated secondary power captured")
check(snap.stats.meleeDamage and snap.stats.meleeDamage.mainHandSpeed == 1.8 and snap.stats.expertise.mainHand == 3, "weapon damage & expertise captured")
check(snap.stats.rangedDamage and snap.stats.rangedDamage.speed == 2.4 and snap.stats.armorPenetration == 5.5, "ranged damage & armor pen captured")
check(snap.stats.movementSpeed and snap.stats.movementSpeed.run == 7.0, "movement speed captured")
check(snap.diag.stats._ok == true, "stats section did not throw")
check(snap.equipment[1].itemLevel ~= nil and snap.equipment[1].slotName == "Shirt" and snap.equipment[1].name == "Apprentice Shirt" and snap.equipment[1].quality == "Common", "per-slot equipment itemLevel, slotName, name, and quality captured")
check(snap.inventory[1].name ~= nil, "inventory item name captured")
check(snap.actionBars[1].name == "Frost Bite #133", "action bar spell name resolved")
check(snap.reputations[1].standingName == "Friendly", "reputation standingName captured")
check(snap.questsCompletedCount == 4, "completed quests captured (" .. tostring(snap.questsCompletedCount) .. ")")
check(snap.questLog[1].complete == false and snap.questLog[2].complete == true, "quest completion stored as booleans")
check(snap.location.continent == "Eastern Kingdoms" and snap.location.instance == nil, "open world records continent instead of instance")
check(snap.questsCompletedSource == "C_QuestLog.GetAllCompletedQuestIDs", "completed quests source recorded")
check(snap.talents.specialization and snap.talents.specialization.name == "Frost", "retail specialization captured")
check(snap.talents.loadoutName == "Raid Frost" and snap.talents.heroSpecID == 55 and #snap.talents.nodes == 1, "retail talent loadout & nodes captured")
check(snap.pvp and snap.pvp.honorableKills == 1234 and snap.pvp.honorLevel == 22 and #snap.pvp.ratedBrackets == 1 and snap.pvp.ratedBrackets[1].bracketName == "Battleground Blitz", "pvp stats & rated brackets with bracketName captured")
check(snap.endgame and #snap.endgame.lockouts == 1 and snap.endgame.lockouts[1].numEncounters == 8 and snap.endgame.lockouts[1].encounterProgress == 5 and snap.endgame.mythicPlus.overallScore == 2450 and #snap.endgame.greatVault.activities == 2 and snap.endgame.greatVault.activities[1].typeName == "Activities" and snap.endgame.greatVault.activities[2].typeName == "Raid", "endgame lockouts (12 returns), M+, and Great Vault typeName captured")
check(snap.pet and snap.pet.name == "Water Elemental" and snap.pet.attackPower == 50, "pet stats captured")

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
check(DB.characters[key].reagentBankCaptured == true and #DB.characters[key].reagentBank == 1, "reagent bank captured while open")
check(DB.characters[key].warbandBankCaptured == true and #DB.characters[key].warbandBank == 1, "warband bank captured while open")
local bankTs = DB.characters[key].bankCapturedAt
local reagentTs = DB.characters[key].reagentBankCapturedAt
local warbandTs = DB.characters[key].warbandBankCapturedAt
STUB.now = STUB.now + 5
STUB.Fire("BANKFRAME_CLOSED")
check(DB.characters[key].bankCaptured == false, "bankCaptured false when bank closed")
check(DB.characters[key].bank ~= nil and #DB.characters[key].bank == 1, "bank items preserved when bank closed")
check(DB.characters[key].reagentBank ~= nil and #DB.characters[key].reagentBank == 1, "reagent bank items preserved when bank closed")
check(DB.characters[key].warbandBank ~= nil and #DB.characters[key].warbandBank == 1, "warband bank items preserved when bank closed")
check(DB.characters[key].bankCapturedAt == bankTs and DB.characters[key].reagentBankCapturedAt == reagentTs and DB.characters[key].warbandBankCapturedAt == warbandTs, "bank timestamps preserved")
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

STUB.blankProfession = true
STUB.Fire("TRADE_SKILL_SHOW")
STUB.RunTimers()
check(DB.recipesByChar[key] == nil or DB.recipesByChar[key][""] == nil, "blank profession name skipped without creating empty key")
STUB.blankProfession = false
STUB.Fire("TRADE_SKILL_SHOW")
STUB.RunTimers()
local tailoring = DB.recipesByChar[key] and DB.recipesByChar[key]["Tailoring"]
check(tailoring ~= nil, "recipes captured per character without GetTradeSkillLine")
check(#tailoring.recipes == 3, "learned recipe list length ignores unlearned")
check(tailoring.totalAvailable == 4 and tailoring.learnedCount == 3, "recipe learnedCount and totalAvailable recorded")
check(tailoring.recipes[1].id == 1001 and tailoring.recipes[1].name == "Recipe 1001", "recipe entries are compact { id, name }")
check(DB.recipes == nil, "no account-wide recipe table")

-- Closed profession window returning professionID=0 must not create a bogus skillLine:0 entry
local origBaseProf = C_TradeSkillUI.GetBaseProfessionInfo
C_TradeSkillUI.GetBaseProfessionInfo = function() return { professionName = "", professionID = 0 } end
STUB.now = STUB.now + 5
STUB.Fire("TRADE_SKILL_SHOW")
STUB.RunTimers()
C_TradeSkillUI.GetBaseProfessionInfo = origBaseProf
check(DB.recipesByChar[key]["skillLine:0"] == nil, "closed profession window (professionID=0) ignored")

-- Blank realm must produce key without trailing ' - '
local savedLastKey = DB.lastKey
STUB.realm = ""
STUB.now = STUB.now + 10
STUB.Fire("PLAYER_MONEY")
check(DB.lastKey == "Lyra" and DB.characters["Lyra"] ~= nil, "blank realm produces clean charKey without trailing separator")
DB.characters["Lyra"] = nil
STUB.realm = "Azeroth"
DB.lastKey = savedLastKey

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
check(#after.reputations == 3, "reputations kept from previous")
check(after.talents and #after.talents.tabs == 1 and after.talents.specialization.name == "Frost" and after.talents.loadoutName == "Raid Frost", "talents + specialization + loadout kept from previous")
check(after.pvp and after.pvp.honorableKills == 1234, "pvp kept from previous on degraded collect")
check(after.endgame and after.endgame.mythicPlus and after.endgame.mythicPlus.overallScore == 2450, "endgame kept from previous on degraded collect")
check(after.pet and after.pet.name == "Water Elemental", "pet kept from previous on degraded collect")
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
SlashCmdList["WOWSTATE"]("collect")
check(#STUB.printed == 1 and DB.debug.collects == collectsBeforeStatus + 1 and DB.debug.lastReason == "slash", "slash collect refreshed snapshot in memory")

-- Default /wowstate and /wowstate save collect + trigger UI reload to flush to disk
local reloadCalls = 0
ReloadUI = function() reloadCalls = reloadCalls + 1 end
local collectsBeforeDefaultSave = DB.debug.collects
STUB.printed = {}
SlashCmdList["WOWSTATE"]("")
check(DB.debug.collects == collectsBeforeDefaultSave + 1 and DB.debug.lastReason == "slash-save" and reloadCalls == 1, "slash default collected and triggered UI reload")

STUB.printed = {}
SlashCmdList["WOWSTATE"]("save")
check(DB.debug.collects == collectsBeforeDefaultSave + 2 and DB.debug.lastReason == "slash-save" and reloadCalls == 2, "slash save collected and triggered UI reload")

-- /wowstate during combat skips reload safely
InCombatLockdown = function() return true end
STUB.printed = {}
SlashCmdList["WOWSTATE"]("")
check(reloadCalls == 2 and #STUB.printed == 1 and string.find(STUB.printed[1], "combat", 1, true) ~= nil, "slash save skips reload during combat")
InCombatLockdown = nil

-- /wowstate when reload API is unavailable prints fallback hint
ReloadUI = nil
C_UI = nil
STUB.printed = {}
SlashCmdList["WOWSTATE"]("")
check(#STUB.printed == 1 and string.find(STUB.printed[1], "/reload", 1, true) ~= nil, "slash save prints /reload hint when reload API unavailable")

-- Throttled event bursts coalesce into one trailing collect instead of being dropped
STUB.timers = {}
local throttledBefore = DB.debug.skippedThrottle or 0
STUB.Fire("PLAYER_MONEY")
STUB.Fire("BAG_UPDATE_DELAYED")
check((DB.debug.skippedThrottle or 0) == throttledBefore + 2, "burst events within throttle window are skipped")
check(#STUB.timers == 1, "throttled burst armed exactly one trailing collect")
STUB.now = STUB.now + 5
STUB.RunTimers()
check(string.find(tostring(DB.debug.lastReason), "-trailing", 1, true) ~= nil, "trailing collect ran after throttle window")

-- Collects are deferred during combat and caught up on PLAYER_REGEN_ENABLED
InCombatLockdown = function() return true end
local combatBefore = DB.debug.collects
STUB.now = STUB.now + 10
STUB.Fire("PLAYER_MONEY")
check(DB.debug.collects == combatBefore and (DB.debug.skippedCombat or 0) >= 1, "no collect while in combat")
InCombatLockdown = function() return false end
STUB.Fire("PLAYER_REGEN_ENABLED")
check(DB.debug.collects == combatBefore + 1 and DB.debug.lastReason == "after-combat", "deferred collect ran after combat")
InCombatLockdown = nil

-- Mount count ignores Mount Journal filters; character macros start after account slots
C_MountJournal = {
  GetMountIDs = function() return { 10, 11, 12 } end,
  GetMountInfoByID = function(id)
    local names = { [10] = "Brown Horse", [11] = "Black Stallion", [12] = "Unowned Ram" }
    return names[id], nil, nil, nil, nil, nil, nil, nil, nil, nil, id ~= 12
  end,
  GetNumDisplayedMounts = function() return 0 end,
}
MAX_ACCOUNT_MACROS = 36
GetNumMacros = function() return 1, 1 end
GetMacroInfo = function(i)
  if i == 1 then return "Acct", nil, "/say a" end
  if i == 37 then return "Char", nil, "/say c" end
  return nil
end
STUB.now = STUB.now + 10
SlashCmdList["WOWSTATE"]("collect")
local extraSnap = DB.characters[key]
check(extraSnap.collections.mountCount == 2 and extraSnap.collections.mounts[1] == "Black Stallion", "owned mounts counted via GetMountIDs, sorted")
check(#extraSnap.macros == 2 and extraSnap.macros[2].name == "Char" and extraSnap.macros[2].index == 37, "character macros read after MAX_ACCOUNT_MACROS")
GetNumMacros = function() return 0, 0 end
GetMacroInfo = function() return nil end
MAX_ACCOUNT_MACROS = nil

-- Classic-API client: every modern C_* namespace nil
C_SkillInfo, C_Container, C_QuestLog, C_TradeSkillUI = nil, nil, nil, nil
C_UnitAuras, C_Reputation, C_CurrencyInfo, C_Map = nil, nil, nil, nil
C_SpellBook, C_MountJournal, Enum, issecretvalue, C_Timer = nil, nil, nil, nil, nil
C_ClassTalents, C_Traits, C_ChallengeMode, C_MythicPlus = nil, nil, nil, nil
C_WeeklyRewards, C_Item, C_Spell = nil, nil, nil
GetSpecialization, GetSpecializationInfo, GetAverageItemLevel = nil, nil, nil
GetMastery, GetMasteryEffect, GetHaste, GetLifesteal, GetAvoidance, GetSpeed = nil, nil, nil, nil, nil, nil
GetPersonalRatedInfo, UnitHonorLevel, UnitHonor, UnitHonorMax = nil, nil, nil, nil
CR_VERSATILITY_DAMAGE_DONE, CR_VERSATILITY_DAMAGE_TAKEN = nil, nil
CR_PARRY, CR_CRIT_MELEE, CR_HASTE_SPELL = nil, nil, nil
STUB.degraded = false
STUB.emptyTalents = false
STUB.now = STUB.now + 10
STUB.Fire("PLAYER_ENTERING_WORLD")
local classicSnap = DB.characters[key]
local bad = {}
for name, d in pairs(classicSnap.diag) do
  if type(d) == "table" and d._ok == false then bad[#bad + 1] = name end
end
check(#bad == 0, "classic-API client: no section threw" .. (#bad > 0 and (" (" .. table.concat(bad, ",") .. ")") or ""))
check(classicSnap.character.level == 13, "classic-API client: identity still captured")
check(classicSnap.diag.skills.C_SkillInfo == "MISSING", "classic-API client: missing C_SkillInfo recorded")
check(classicSnap.diag.quests.completed == "MISSING", "classic-API client: missing completed-quest API recorded")
check(classicSnap.endgame == nil or (classicSnap.endgame.mythicPlus == nil and classicSnap.endgame.greatVault == nil), "classic-API client: no empty Mythic+/Great Vault noise")

-- Session 2+: WoW replaces global WoWStateDB with loaded SavedVariables AFTER file scope executes
local persisted = {
  version = 1,
  addonVersion = "1.0.0",
  debug = { loads = 1, collects = 5 },
  recipesByChar = { ["Lyra - Azeroth"] = { Tailoring = { learnedCount = 3 } } },
  characters = {},
}
WoWStateDB = persisted
STUB.now = STUB.now + 10
STUB.Fire("ADDON_LOADED", "WoWState")
SlashCmdList["WOWSTATE"]("collect")
check(WoWStateDB == persisted, "global WoWStateDB kept as active table after ADDON_LOADED")
check(WoWStateDB.debug.loads == 2, "ADDON_LOADED syncDB incremented loads on loaded SavedVariables")
check(WoWStateDB.debug.collects == 6, "collect incremented persisted count on loaded SavedVariables")
check(WoWStateDB.debug.handlerInstalled == true and (WoWStateDB.debug.registeredTotal or 0) > 0, "registration/handler metadata copied into loaded SavedVariables")
check(WoWStateDB.recipesByChar["Lyra - Azeroth"].Tailoring.learnedCount == 3, "persisted recipesByChar survived ADDON_LOADED rebind")
check(WoWStateDB.characters["Lyra - Azeroth"] ~= nil, "collect wrote snapshot into loaded WoWStateDB")

-- Retail-style client: UnitName's second value is the realm, so it stays in the key
GetUnitName = function() return "Aria" end
UnitName = function() return "Aria", "Area 52" end
GetRealmName = function() return "Area 52" end
GetNormalizedRealmName = function() return "Area52" end
STUB.now = STUB.now + 10
STUB.Fire("PLAYER_ENTERING_WORLD")
check(WoWStateDB.characters["Aria - Area 52"] ~= nil, "retail client: realm kept in key")
check(WoWStateDB.characters["Aria - Area 52"] ~= nil and WoWStateDB.characters["Aria - Area 52"].character.surname == nil, "retail client: realm not stored as surname")
check(WoWStateDB.characters["Aria - Area 52"] ~= nil and WoWStateDB.characters["Aria - Area 52"].character.firstName == nil, "retail client: no surname fields added to the schema")

-- Forever client: realmless, characters are "First Surname", UnitName's second value is the surname
GetUnitName = function() return "Aria Starling" end
UnitName = function() return "Aria", "Starling" end
RegionalUniqueNamesEnabled = function() return true end
GetRealmName = function() return "Classic Beta PvE" end
STUB.now = STUB.now + 10
STUB.Fire("PLAYER_ENTERING_WORLD")
local forever = WoWStateDB.characters["Aria Starling"]
check(forever ~= nil, "forever client: keyed by full name, no realm suffix")
check(forever and forever.character.name == "Aria Starling", "forever client: full name stored")
check(forever and forever.character.firstName == "Aria" and forever.character.surname == "Starling", "forever client: name parts stored")
check(forever and forever.character.realm == nil, "forever client: no realm stored")

-- A pre-surname entry under the first name alone is migrated, not duplicated
WoWStateDB.characters["Aria Starling"] = nil
WoWStateDB.characters["Aria"] = { character = { name = "Aria", level = 12 }, snapshot = {} }
STUB.now = STUB.now + 10
STUB.Fire("PLAYER_ENTERING_WORLD")
check(WoWStateDB.characters["Aria"] == nil, "forever client: legacy first-name entry removed")
check(WoWStateDB.characters["Aria Starling"] ~= nil, "forever client: legacy entry migrated to full name")

io.write("\nALL CHECKS PASSED\n")
