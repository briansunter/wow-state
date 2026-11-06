-- MuseState: full character state snapshot into SavedVariables (MuseStateDB).
-- Pure data collection, no UI. Every section is pcall-guarded so a missing API
-- on the Forever client yields a nil section instead of a Lua error.

MuseStateDB = MuseStateDB or {}
local DB = MuseStateDB
DB.version = 1
DB.characters = DB.characters or {}

local bankOpen = false

local function safe(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b, c, d, e, f, g, h, i, j = pcall(fn, ...)
  if ok then return a, b, c, d, e, f, g, h, i, j end
  return nil
end

-- like safe(), but only numbers pass (this client returns secret values
-- for some unit stats at some times; storing one breaks serialization)
local function num(fn, ...)
  local v = safe(fn, ...)
  if type(v) == "number" then return v end
  return nil
end

local function itemIdFromLink(link)
  if not link then return nil end
  local id = string.match(link, "item:(%d+)")
  return id and tonumber(id) or nil
end

local function charKey()
  local name = UnitName("player") or "Unknown"
  local realm = safe(GetRealmName) or ""
  return name .. " - " .. realm
end

local function collectIdentity(t)
  local c = {}
  c.name = UnitName("player")
  c.realm = safe(GetRealmName)
  local className, classFile = safe(UnitClass, "player")
  c.class, c.classFile = className, classFile
  c.race = safe(UnitRace, "player")
  c.faction = safe(UnitFactionGroup, "player")
  c.level = UnitLevel("player")
  c.xp = safe(UnitXP, "player")
  c.xpMax = safe(UnitXPMax, "player")
  c.restedXP = safe(GetXPExhaustion)
  c.money = safe(GetMoney)
  c.bindLocation = safe(GetBindLocation)
  local gName, gRankName, gRankIndex = safe(GetGuildInfo, "player")
  if gName then c.guild = { name = gName, rankName = gRankName, rankIndex = gRankIndex } end
  c.isPVP = safe(UnitIsPVP, "player")
  c.playtime = DB.playtime
  t.character = c
end

local function collectLocation(t)
  local l = {}
  l.zone = safe(GetZoneText)
  l.subZone = safe(GetSubZoneText)
  l.realZone = safe(GetRealZoneText)
  l.minimapZone = safe(GetMinimapZoneText)
  if C_Map and C_Map.GetBestMapForUnit then
    local mapID = safe(C_Map.GetBestMapForUnit, "player")
    l.mapID = mapID
    if mapID and C_Map.GetPlayerMapPosition then
      local pos = safe(C_Map.GetPlayerMapPosition, mapID, "player")
      if pos then
        local x, y = pos:GetXY()
        if x then l.x, l.y = math.floor(x * 10000) / 100, math.floor(y * 10000) / 100 end
      end
    end
    if mapID and C_Map.GetMapInfo then
      local info = safe(C_Map.GetMapInfo, mapID)
      if info then l.mapName = info.name end
    end
  end
  local iname, itype, diffID, diffName = safe(GetInstanceInfo)
  if iname then
    l.instance = { name = iname, type = itype, difficultyID = diffID, difficultyName = diffName }
  end
  t.location = l
end

local function collectStats(t)
  local s = {}
  s.health, s.healthMax = num(UnitHealth, "player"), num(UnitHealthMax, "player")
  local ptype = safe(UnitPowerType, "player")
  s.powerType = ptype
  s.power, s.powerMax = num(UnitPower, "player"), num(UnitPowerMax, "player")
  s.attributes = {}
  for i = 1, 5 do
    local base, eff = safe(UnitStat, "player", i)
    if base then s.attributes[i] = { base = base, effective = eff } end
  end
  local _, armor = safe(UnitArmor, "player")
  s.armor = armor
  s.critChance = safe(GetCritChance)
  s.spellCrit = safe(GetSpellCritChance)
  s.hitModifier = safe(GetHitModifier)
  s.spellHitModifier = safe(GetSpellHitModifier)
  s.spellHaste = safe(GetSpellHaste)
  s.meleeHaste = safe(GetMeleeHaste)
  s.manaRegenBase, s.manaRegenCasting = safe(GetManaRegen)
  s.spellBonusDamage = {}
  for school = 2, 7 do
    local v = safe(GetSpellBonusDamage, school)
    if v then s.spellBonusDamage[school] = v end
  end
  s.spellBonusHealing = safe(GetSpellBonusHealing)
  s.attackPower = nil
  local apBase, apPos, apNeg = safe(UnitAttackPower, "player")
  if apBase then s.attackPower = apBase + apPos + apNeg end
  s.dodge = safe(GetDodgeChance)
  s.parry = safe(GetParryChance)
  s.block = safe(GetBlockChance)
  t.stats = s
end

local function collectSkills(t)
  local list = {}
  -- Classic skill-line API (Forever visibly keeps skill lines: Comprehension sits with the secondaries)
  if type(GetNumSkillLines) == "function" then
    local n = safe(GetNumSkillLines)
    if n then
      for i = 1, n do
        -- GetSkillLineInfo: skillName, header, isExpanded, skillRank,
        -- numTempPoints, skillModifier, skillMaxRank, ... (numTempPoints is the
        -- 5th return, so modifier/maxRank are the 6th/7th, not the 5th/6th).
        local name, isHeader, _, rank, _, modifier, maxRank = safe(GetSkillLineInfo, i)
        if name and not isHeader then
          list[#list + 1] = { name = name, rank = rank, maxRank = maxRank, modifier = modifier, source = "skillLines" }
        end
      end
    end
  end
  -- Modern professions API, as a supplement / fallback
  if type(GetProfessions) == "function" then
    local idxs = { safe(GetProfessions) }
    for _, idx in ipairs(idxs) do
      if idx then
        local name, _, rank, maxRank = safe(GetProfessionInfo, idx)
        if name then
          local dup = false
          for _, s in ipairs(list) do if s.name == name then dup = true break end end
          if not dup then list[#list + 1] = { name = name, rank = rank, maxRank = maxRank, source = "professions" } end
        end
      end
    end
  end
  t.skills = list
end

local function collectSpellbook(t)
  local spells = {}
  if type(GetNumSpellTabs) == "function" then
    local tabs = safe(GetNumSpellTabs) or 0
    for tab = 1, tabs do
      local tabName, _, offset, numSpells = safe(GetSpellTabInfo, tab)
      if offset and numSpells then
        for i = offset + 1, offset + numSpells do
          local name, sub = safe(GetSpellBookItemName, i, "spell")
          if name then
            local stype, sid = safe(GetSpellBookItemInfo, i, "spell")
            spells[#spells + 1] = { name = name, subName = sub, tab = tabName, type = stype, id = sid }
          end
        end
      end
    end
  end
  if #spells == 0 and C_SpellBook and C_SpellBook.GetNumSpellBookSkillLines then
    local lines = safe(C_SpellBook.GetNumSpellBookSkillLines) or 0
    for li = 1, lines do
      local lineInfo = safe(C_SpellBook.GetSpellBookSkillLineInfo, li)
      if lineInfo and lineInfo.numSpellBookItems then
        for ii = 1, lineInfo.numSpellBookItems do
          local info = safe(C_SpellBook.GetSpellBookItemInfo, li, ii)
          if info and info.name then
            spells[#spells + 1] = { name = info.name, tab = lineInfo.name, id = info.spellID, type = info.itemType }
          end
        end
      end
    end
  end
  if #spells == 0 and C_SpellBook and type(C_SpellBook.GetNumSpellBookItems) == "function"
    and type(C_SpellBook.GetSpellBookItemInfo) == "function" then
    local bank = 0
    if type(Enum) == "table" and type(Enum.SpellBookSpellBank) == "table"
      and type(Enum.SpellBookSpellBank.Player) == "number" then
      bank = Enum.SpellBookSpellBank.Player
    end
    local n = safe(C_SpellBook.GetNumSpellBookItems, bank) or 0
    for i = 1, n do
      local info = safe(C_SpellBook.GetSpellBookItemInfo, i, bank)
      if type(info) == "table" and info.name then
        spells[#spells + 1] = { name = info.name, subName = info.subName, id = info.actionID or info.spellID, type = info.itemType }
      end
    end
  end
  t.spellbook = spells
  -- Known spell IDs set for quick diffing
  local known = {}
  for _, sp in ipairs(spells) do if sp.id then known[sp.id] = sp.name end end
  t.knownSpellIDs = known
end

local function collectTalents(t)
  local out = { tabs = {} }
  if type(GetNumTalentTabs) == "function" then
    local tabs = safe(GetNumTalentTabs) or 0
    for tab = 1, tabs do
      local tabName, _, pointsSpent = safe(GetTalentTabInfo, tab)
      local entry = { name = tabName, pointsSpent = pointsSpent, talents = {} }
      local n = safe(GetNumTalents, tab) or 0
      for i = 1, n do
        local name, _, _, _, rank, maxRank = safe(GetTalentInfo, tab, i)
        if name and rank and rank > 0 then
          entry.talents[#entry.talents + 1] = { name = name, rank = rank, maxRank = maxRank }
        end
      end
      out.tabs[#out.tabs + 1] = entry
    end
  end
  out.unspentPoints = safe(UnitCharacterPoints, "player")
  t.talents = out
end

local function collectActions(t)
  local acts = {}
  for slot = 1, 180 do
    local atype, aid, asub = safe(GetActionInfo, slot)
    if atype then
      acts[#acts + 1] = { slot = slot, type = atype, id = aid, subType = asub, text = safe(GetActionText, slot) }
    end
  end
  t.actionBars = acts
end

local function collectEquipment(t)
  local eq = {}
  for slot = 0, 19 do
    local link = safe(GetInventoryItemLink, "player", slot)
    if link then
      local cur, max = safe(GetInventoryItemDurability, slot)
      eq[#eq + 1] = { slot = slot, link = link, itemID = itemIdFromLink(link), durability = cur, durabilityMax = max }
    end
  end
  t.equipment = eq
end

local function scanContainer(bagID, out)
  local numSlots
  if C_Container and C_Container.GetContainerNumSlots then
    numSlots = safe(C_Container.GetContainerNumSlots, bagID)
  else
    numSlots = safe(GetContainerNumSlots, bagID)
  end
  if not numSlots or numSlots == 0 then return end
  for slot = 1, numSlots do
    local link, count
    if C_Container and (C_Container.GetContainerItemLink or C_Container.GetContainerItemInfo) then
      -- Modern namespaced API: GetContainerItemInfo returns a ContainerItemInfo
      -- table (stackCount / hyperlink), not a positional tuple.
      local info = safe(C_Container.GetContainerItemInfo, bagID, slot)
      link = safe(C_Container.GetContainerItemLink, bagID, slot) or (info and info.hyperlink)
      if info then count = info.stackCount end
    else
      -- Classic global GetContainerItemInfo has shipped in several shapes:
      -- 1.12 returns only (texture, itemCount, locked, quality, readable),
      -- while 1.14.4+/Wrath add lootable, itemLink, ... . The itemLink slot is
      -- therefore not reliable; prefer the dedicated link API and keep the
      -- 7th return as a legacy fallback. All placeholders stay local so `_`
      -- does not leak into the global namespace.
      local _, cnt, _, _, _, _, legacyLink = safe(GetContainerItemInfo, bagID, slot)
      link = safe(GetContainerItemLink, bagID, slot) or legacyLink
      count = cnt
    end
    if link then
      out[#out + 1] = { bag = bagID, slot = slot, link = link, itemID = itemIdFromLink(link), count = count or 1 }
    end
  end
end

local function collectBags(t)
  local items = {}
  for _, bagID in ipairs({ 0, 1, 2, 3, 4, 5 }) do scanContainer(bagID, items) end
  if bankOpen then
    for _, bagID in ipairs({ -1, -2, 6, 7, 8, 9, 10, 11 }) do scanContainer(bagID, items) end
    t.bankCaptured = true
  end
  t.inventory = items
  -- Bag items themselves (which bags are equipped in each slot)
  local bags = {}
  for slot = 1, 5 do
    local link = safe(GetInventoryItemLink, "player", 18 + slot) -- 19..23: bag slots sit after equipment slots 0..19 in classic numbering via ContainerIDToInventoryID; fallback below
    bags[slot] = link
  end
  if type(ContainerIDToInventoryID) == "function" then
    bags = {}
    for bagID = 1, 5 do
      local inv = safe(ContainerIDToInventoryID, bagID)
      if inv then bags[bagID] = safe(GetInventoryItemLink, "player", inv) end
    end
  end
  t.equippedBags = bags
end

local function collectQuests(t)
  local quests = {}
  if C_QuestLog and C_QuestLog.GetNumQuestLogEntries then
    local n = safe(C_QuestLog.GetNumQuestLogEntries) or 0
    for i = 1, n do
      local info = safe(C_QuestLog.GetInfo, i)
      if info and not info.isHeader then
        quests[#quests + 1] = {
          title = info.title, id = info.questID, level = info.level,
          complete = (info.isComplete == 1 or info.isComplete == true) and 1 or 0,
        }
      end
    end
  elseif type(GetNumQuestLogEntries) == "function" then
    local n = safe(GetNumQuestLogEntries) or 0
    for i = 1, n do
      local title, level, _, isHeader, _, isComplete, _, questID = safe(GetQuestLogTitle, i)
      if title and not isHeader then
        quests[#quests + 1] = { title = title, id = questID, level = level, complete = isComplete }
      end
    end
  end
  t.questLog = quests
  local done = safe(GetQuestsCompleted)
  if type(done) == "table" then
    local cnt = 0
    for _ in pairs(done) do cnt = cnt + 1 end
    t.questsCompletedCount = cnt
  end
end

local function collectReputations(t)
  local reps = {}
  if type(GetNumFactions) == "function" then
    local n = safe(GetNumFactions) or 0
    for i = 1, n do
      local name, _, standing, barMin, barMax, barValue, _, _, isHeader = safe(GetFactionInfo, i)
      if name then
        reps[#reps + 1] = { name = name, standing = standing, value = barValue, min = barMin, max = barMax, isHeader = isHeader or false }
      end
    end
  end
  t.reputations = reps
end

local function collectCurrencies(t)
  local cur = {}
  if C_CurrencyInfo and C_CurrencyInfo.GetCurrencyListSize then
    local n = safe(C_CurrencyInfo.GetCurrencyListSize) or 0
    for i = 1, n do
      local info = safe(C_CurrencyInfo.GetCurrencyListInfo, i)
      if info and not info.isHeader then
        cur[#cur + 1] = { name = info.name, quantity = info.quantity, maxQuantity = info.maxQuantity, id = info.currencyID }
      end
    end
  end
  t.currencies = cur
end

local function collectBuffs(t)
  local function auras(filter)
    local out = {}
    for i = 1, 40 do
      -- UnitAura has two historical return layouts and the client's API mix is
      -- intentionally unknown here, so detect the shape instead of assuming one:
      --   3.0.2-7.3.5: name, rank, icon, count, dispelType, duration, expirationTime, ...
      --   8.0.1+ / Classic Era: name, icon, count, dispelType, duration, expirationTime, ...
      -- (the `rank` string return was removed in 8.0.1). expirationTime is the
      -- 7th return in the legacy layout and the 6th in the modern layout.
      local a, b, c, d, e, f, g = safe(UnitAura, "player", i, filter)
      local name = a
      if not name then break end
      local count, duration, expiration
      if type(b) == "string" or type(c) == "string" then
        -- legacy: rank at #2, icon at #3 -> count #4, duration #6, expiration #7
        count, duration, expiration = d, f, g
      else
        -- modern: icon at #2 -> count #3, duration #5, expiration #6
        count, duration, expiration = c, e, f
      end
      local remaining = nil
      if type(expiration) == "number" and expiration > 0 then
        remaining = math.floor(expiration - GetTime())
      end
      out[#out + 1] = { name = name, count = count, duration = duration, remainingSec = remaining }
    end
    return out
  end
  t.buffs = auras("HELPFUL")
  t.debuffs = auras("HARMFUL")
end

local function collectMacros(t)
  local list = {}
  if type(GetNumMacros) == "function" then
    local na, nc = safe(GetNumMacros)
    t.macroCounts = { account = na, character = nc }
    local function grab(fromIdx, toIdx)
      for i = fromIdx, toIdx do
        local name, _, body = safe(GetMacroInfo, i)
        if name then list[#list + 1] = { index = i, name = name, body = body } end
      end
    end
    if na and na > 0 then grab(1, na) end
    if nc and nc > 0 then grab(121, 120 + nc) end
  end
  t.macros = list
end

local function collectCollections(t)
  local col = {}
  if C_MountJournal and C_MountJournal.GetNumDisplayedMounts then
    local n = safe(C_MountJournal.GetNumDisplayedMounts)
    col.mountCount = n
    if n and n > 0 and n <= 400 then
      local names = {}
      for i = 1, n do
        local name = safe(C_MountJournal.GetDisplayedMountInfo, i)
        if name then names[#names + 1] = name end
      end
      col.mounts = names
    end
  end
  if type(GetTotalAchievementPoints) == "function" then
    col.achievementPoints = safe(GetTotalAchievementPoints)
  end
  t.collections = col
end

-- Recipes: captured opportunistically when a profession window opens,
-- because recipe data is only guaranteed loaded then. Persists across collects.
local function captureRecipes()
  local recipes = { capturedAt = time(), professions = {} }
  if C_TradeSkillUI and C_TradeSkillUI.GetAllRecipeIDs and C_TradeSkillUI.GetTradeSkillLine then
    local line = safe(C_TradeSkillUI.GetTradeSkillLine)
    local ids = safe(C_TradeSkillUI.GetAllRecipeIDs)
    if ids then
      local list = {}
      for _, rid in ipairs(ids) do
        local info = safe(C_TradeSkillUI.GetRecipeInfo, rid)
        if info then list[#list + 1] = { id = rid, name = info.name, learned = info.learned } end
      end
      recipes.professions[line or "unknown"] = list
    end
  elseif type(GetTradeSkillLine) == "function" and type(GetNumTradeSkills) == "function" then
    local line = safe(GetTradeSkillLine)
    local n = safe(GetNumTradeSkills) or 0
    local list = {}
    for i = 1, n do
      local name, stype = safe(GetTradeSkillInfo, i)
      if name and stype ~= "header" then list[#list + 1] = { name = name, type = stype } end
    end
    if line then recipes.professions[line] = list end
  end
  -- Merge with anything captured earlier for other professions
  if DB.recipes and DB.recipes.professions then
    for prof, list in pairs(DB.recipes.professions) do
      if not recipes.professions[prof] then recipes.professions[prof] = list end
    end
  end
  DB.recipes = recipes
end

local function collectProbe(t)
  t.apiProbe = {
    C_Container = C_Container ~= nil,
    C_QuestLog = C_QuestLog ~= nil,
    C_Map = C_Map ~= nil,
    C_TradeSkillUI = C_TradeSkillUI ~= nil,
    C_SpellBook = C_SpellBook ~= nil,
    ["C_SpellBook.GetNumSpellBookItems"] = C_SpellBook ~= nil and type(C_SpellBook.GetNumSpellBookItems) == "function",
    GetTalentInfo = type(GetTalentInfo) == "function",
    GetProfessionInfo = type(GetProfessionInfo) == "function",
    C_Talents = C_Talents ~= nil,
    C_ClassTalents = C_ClassTalents ~= nil,
    C_Timer = C_Timer ~= nil,
    GetSpecialization = type(GetSpecialization) == "function",
    C_CurrencyInfo = C_CurrencyInfo ~= nil,
    C_MountJournal = C_MountJournal ~= nil,
    GetNumSkillLines = type(GetNumSkillLines) == "function",
    GetProfessions = type(GetProfessions) == "function",
    GetNumSpellTabs = type(GetNumSpellTabs) == "function",
    GetNumTalentTabs = type(GetNumTalentTabs) == "function",
    GetQuestsCompleted = type(GetQuestsCompleted) == "function",
  }
  local ver, build, bdate, iface = safe(GetBuildInfo)
  t.client = { version = ver, build = build, buildDate = bdate, interface = iface }
end

local function Collect()
  local t = {}
  t.collectedAt = time()
  t.collectedAtText = date("%Y-%m-%d %H:%M:%S", t.collectedAt)
  local sections = {
    collectIdentity, collectLocation, collectStats, collectSkills,
    collectSpellbook, collectTalents, collectActions, collectEquipment,
    collectBags, collectQuests, collectReputations, collectCurrencies,
    collectBuffs, collectMacros, collectCollections, collectProbe,
  }
  for _, fn in ipairs(sections) do pcall(fn, t) end
  DB.characters[charKey()] = t
  DB.lastKey = charKey()
  DB.updatedAt = t.collectedAt
  if DB.debug then DB.debug.lastCollectAt = t.collectedAt end
  return t
end

local frame = CreateFrame("Frame")
frame:SetScript("OnEvent", function(_, event, arg1, arg2)
  if event == "TIME_PLAYED_MSG" then
    DB.playtime = { totalSec = arg1, levelSec = arg2, capturedAt = time() }
    return
  end
  if event == "PLAYER_ENTERING_WORLD" then
    if type(RequestTimePlayed) == "function" then pcall(RequestTimePlayed) end
    if not DB.session then DB.session = {} end
    DB.session.loginAt = time()
    if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
      pcall(C_Timer.After, 4, function() Collect("timer-refresh") end)
    end
  elseif event == "TRADE_SKILL_SHOW" then
    pcall(captureRecipes)
  elseif event == "BANKFRAME_OPENED" then
    bankOpen = true
  elseif event == "BANKFRAME_CLOSED" then
    bankOpen = false
  end
  pcall(Collect)
end)

-- Register events one by one under pcall: on this custom client an unknown
-- event name can throw, and a throw here previously aborted the whole file
-- before SetScript was installed (v1.0.0 bug: empty snapshots). Diagnostics
-- are persisted so the next SavedVariables read names the rejected events.
local MUSESTATE_EVENTS = {
  "PLAYER_ENTERING_WORLD", "PLAYER_LOGOUT", "PLAYER_XP_UPDATE", "UNIT_LEVEL",
  "SKILL_LINES_CHANGED", "BAG_UPDATE_DELAYED", "QUEST_LOG_UPDATE", "PLAYER_MONEY",
  "PLAYER_EQUIPMENT_CHANGED", "ZONE_CHANGED_NEW_AREA", "TIME_PLAYED_MSG",
  "TRADE_SKILL_SHOW", "BANKFRAME_OPENED", "BANKFRAME_CLOSED",
  "LEARNED_SPELL_IN_TAB", "CHARACTER_POINTS_CHANGED",
}
local regOK, regFailed = 0, {}
for _, ev in ipairs(MUSESTATE_EVENTS) do
  if pcall(frame.RegisterEvent, frame, ev) then
    regOK = regOK + 1
  else
    regFailed[#regFailed + 1] = ev
  end
end
DB.debug = { registered = regOK, failed = regFailed, handlerInstalled = true }

SLASH_MUSESTATE1 = "/musestate"
SlashCmdList["MUSESTATE"] = function()
  local t = Collect()
  local inv = t.inventory and #t.inventory or 0
  local q = t.questLog and #t.questLog or 0
  local sk = t.skills and #t.skills or 0
  print(string.format("|cff66ccffMuseState|r snapshot refreshed: level %s, %d items, %d quests, %d skills. (File writes on logout / reload.)",
    tostring(t.character and t.character.level), inv, q, sk))
end
