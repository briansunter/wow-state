-- MuseState4 v2.0.0: full character state snapshot into SavedVariables (MuseState4DB).
-- Pure data collection, no UI. Every section is pcall-guarded so a missing API
-- on the Forever client yields a nil section instead of a Lua error.

MuseState4DB = MuseState4DB or {}
local DB = MuseState4DB
DB.version = 2
DB.addonVersion = "2.0.0"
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

-- Secret values (restricted-data fork): never store or compare them.
local function isSecret(v)
  if type(issecretvalue) == "function" then
    local ok, r = pcall(issecretvalue, v)
    if ok and r then return true end
  end
  return false
end

-- Per-section diagnostics. CUR is the diag table of the section being collected.
-- note() records what a key API call returned (or the error thrown) so the next
-- real snapshot proves or refutes the fix section by section.
local CUR
local function short(v)
  if isSecret(v) then return "<secret>" end
  local tv = type(v)
  if tv == "table" then
    local n = 0
    for _ in pairs(v) do n = n + 1 end
    return "table(" .. n .. ")"
  elseif tv == "string" then
    return string.sub(v, 1, 60)
  elseif tv == "number" or tv == "boolean" or tv == "nil" then
    return tostring(v)
  end
  return tv
end
local function note(key, ...)
  if not CUR then return end
  local parts = {}
  for i = 1, select("#", ...) do parts[#parts + 1] = short((select(i, ...))) end
  CUR[key] = table.concat(parts, ",")
end
-- call + record: returns the results, records "ok:<returns>" or "ERR:<msg>"
local function probe(key, fn, ...)
  if type(fn) ~= "function" then
    if CUR then CUR[key] = "MISSING" end
    return nil
  end
  local r = { pcall(fn, ...) }
  if r[1] then
    if CUR then
      local parts = {}
      for i = 2, math.min(#r, 6) do parts[#parts + 1] = short(r[i]) end
      if #r == 1 then parts[1] = "(no return)" end
      CUR[key] = "ok:" .. table.concat(parts, ",")
    end
    return r[2], r[3], r[4], r[5], r[6], r[7], r[8], r[9], r[10]
  end
  if CUR then CUR[key] = "ERR:" .. string.sub(tostring(r[2]), 1, 160) end
  return nil
end

local function readable(v)
  if v == nil or isSecret(v) then return nil end
  return v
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
  c.xp = readable(probe("UnitXP", UnitXP, "player"))
  c.xpMax = readable(probe("UnitXPMax", UnitXPMax, "player"))
  c.restedXP = safe(GetXPExhaustion)
  c.money = readable(probe("GetMoney", GetMoney))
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
  probe("UnitHealthMax", UnitHealthMax, "player")
  probe("UnitStat1", UnitStat, "player", 1)
  probe("UnitArmor", UnitArmor, "player")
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
  -- Classic skill lines (absent on this client; recorded so that is proven)
  if type(GetNumSkillLines) == "function" then
    local n = probe("GetNumSkillLines", GetNumSkillLines)
    if type(n) == "number" then
      for i = 1, n do
        local name, isHeader, _, rank, _, modifier, maxRank = safe(GetSkillLineInfo, i)
        if name and not isHeader then
          list[#list + 1] = { name = name, rank = rank, maxRank = maxRank, modifier = modifier, source = "skillLines" }
        end
      end
    end
  else
    note("GetNumSkillLines", "MISSING")
  end
  -- Modern: GetProfessions returns up to 5 indexes WITH NIL HOLES (prof1, prof2,
  -- archaeology, fishing, cooking). The old {GetProfessions()} + ipairs stopped at
  -- the first hole, so iterate positions 1..5 explicitly.
  if type(GetProfessions) == "function" then
    local r = { pcall(GetProfessions) }
    local raw = {}
    for pos = 1, 5 do raw[#raw + 1] = tostring(r[pos + 1]) end
    if CUR then CUR["GetProfessions"] = (r[1] and "ok:" or "ERR:") .. table.concat(raw, ",") end
    if r[1] then
      for pos = 1, 5 do
        local idx = r[pos + 1]
        if type(idx) == "number" and type(GetProfessionInfo) == "function" then
          local ok, name, _, rank, maxRank, numAbilities, _, skillLine = pcall(GetProfessionInfo, idx)
          if CUR then CUR["GetProfessionInfo" .. pos] = ok and (short(name) .. "," .. short(rank) .. "/" .. short(maxRank)) or ("ERR:" .. tostring(name)) end
          name = ok and readable(name) or nil
          if name then
            local dup = false
            for _, sk in ipairs(list) do if sk.name == name then dup = true break end end
            if not dup then
              list[#list + 1] = { name = name, rank = readable(rank), maxRank = readable(maxRank), skillLine = readable(skillLine), slot = pos, source = "professions" }
            end
          end
        end
      end
    end
  else
    note("GetProfessions", "MISSING")
  end
  -- Spellbook skill lines (class school + General + profession lines on this client)
  if C_SpellBook and type(C_SpellBook.GetNumSpellBookSkillLines) == "function" then
    local lines = {}
    local n = readable(probe("SkillLineCount", C_SpellBook.GetNumSpellBookSkillLines))
    if type(n) == "number" then
      for li = 1, n do
        local info = safe(C_SpellBook.GetSpellBookSkillLineInfo, li)
        if type(info) == "table" then
          lines[#lines + 1] = { name = readable(info.name), offset = readable(info.itemIndexOffset), count = readable(info.numSpellBookItems), specID = readable(info.specID) }
        end
      end
    end
    t.spellbookLines = lines
  end
  t.skills = list
end

local function spellLineToTable(info, tabName)
  if type(info) ~= "table" then return nil end
  local name = readable(info.name)
  if not name then return nil end
  return { name = name, subName = readable(info.subName), tab = tabName,
           id = readable(info.spellID) or readable(info.actionID), type = readable(info.itemType),
           passive = readable(info.isPassive) }
end

local function collectSpellbook(t)
  local spells = {}
  local seen = {}
  local function add(sp)
    if not sp then return end
    local key = sp.id or (sp.name .. "|" .. tostring(sp.subName))
    if seen[key] then return end
    seen[key] = true
    spells[#spells + 1] = sp
  end
  -- Pattern copied from the working WhatsTraining addon: iterate skill lines, use
  -- itemIndexOffset + 1 .. offset + numSpellBookItems as ABSOLUTE slots into
  -- GetSpellBookItemInfo(slot, bank). (Old code passed (lineIndex, itemIndex), wrong.)
  local book = C_SpellBook
  if type(GetNumSpellTabs) == "function" then
    local tabs = probe("GetNumSpellTabs", GetNumSpellTabs) or 0
    for tab = 1, tabs do
      local tabName, _, offset, numSpells = safe(GetSpellTabInfo, tab)
      if offset and numSpells then
        for i = offset + 1, offset + numSpells do
          local name, sub = safe(GetSpellBookItemName, i, "spell")
          if name then
            local stype, sid = safe(GetSpellBookItemInfo, i, "spell")
            add({ name = name, subName = sub, tab = tabName, type = stype, id = sid })
          end
        end
      end
    end
  end
  if type(book) == "table" then
    local bank = 0
    if type(Enum) == "table" and type(Enum.SpellBookSpellBank) == "table" and type(Enum.SpellBookSpellBank.Player) == "number" then
      bank = Enum.SpellBookSpellBank.Player
    end
    note("bank", bank)
    if type(book.GetNumSpellBookSkillLines) == "function" and type(book.GetSpellBookSkillLineInfo) == "function" and type(book.GetSpellBookItemInfo) == "function" then
      local lines = readable(probe("GetNumSpellBookSkillLines", book.GetNumSpellBookSkillLines)) or 0
      local itemErrors, itemNil, itemOK = 0, 0, 0
      for li = 1, lines do
        local okL, lineInfo = pcall(book.GetSpellBookSkillLineInfo, li)
        if CUR and li <= 8 then CUR["line" .. li] = okL and (short(lineInfo and lineInfo.name) .. " off=" .. short(lineInfo and lineInfo.itemIndexOffset) .. " n=" .. short(lineInfo and lineInfo.numSpellBookItems)) or ("ERR:" .. tostring(lineInfo)) end
        if okL and type(lineInfo) == "table" then
          local offset, count = readable(lineInfo.itemIndexOffset), readable(lineInfo.numSpellBookItems)
          local tabName = readable(lineInfo.name)
          if type(offset) == "number" and type(count) == "number" then
            for slot = offset + 1, offset + count do
              local okI, item = pcall(book.GetSpellBookItemInfo, slot, bank)
              if not okI then
                itemErrors = itemErrors + 1
                if itemErrors == 1 and CUR then CUR["firstItemErr"] = string.sub(tostring(item), 1, 160) end
              elseif type(item) ~= "table" then itemNil = itemNil + 1
              else
                itemOK = itemOK + 1
                local itype = readable(item.itemType)
                -- skip greyed-out future spells (Enum.SpellBookItemType.FutureSpell == 2)
                if itype ~= 2 then add(spellLineToTable(item, tabName)) end
              end
            end
          end
        end
      end
      if CUR then CUR["items"] = "ok=" .. itemOK .. " nil=" .. itemNil .. " err=" .. itemErrors end
    end
    -- flat enumeration fallback
    if #spells == 0 and type(book.GetNumSpellBookItems) == "function" and type(book.GetSpellBookItemInfo) == "function" then
      local n = readable(probe("GetNumSpellBookItems", book.GetNumSpellBookItems, bank)) or 0
      if type(n) == "number" then
        for i = 1, n do add(spellLineToTable(safe(book.GetSpellBookItemInfo, i, bank), nil)) end
      end
    end
  else
    note("C_SpellBook", "MISSING")
  end
  -- Last resort cross-check: does the client think a class spell is known? (records only)
  if CUR and type(IsPlayerSpell) == "function" then
    CUR["IsPlayerSpell(1459 ArcaneIntellect)"] = short(safe(IsPlayerSpell, 1459))
    CUR["IsPlayerSpell(116 Frostbolt)"] = short(safe(IsPlayerSpell, 116))
  end
  t.spellbook = spells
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
  probe("GetInventoryItemLink(16)", GetInventoryItemLink, "player", 16)
  probe("GetInventoryItemLink(1)", GetInventoryItemLink, "player", 1)
  for slot = 0, 19 do
    local link = readable(safe(GetInventoryItemLink, "player", slot))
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
  if CUR then CUR["bag" .. bagID] = short(numSlots) end
  if type(numSlots) ~= "number" or numSlots == 0 then return end
  for slot = 1, numSlots do
    local link, count
    if C_Container and (C_Container.GetContainerItemLink or C_Container.GetContainerItemInfo) then
      -- Modern namespaced API: GetContainerItemInfo returns a ContainerItemInfo
      -- table (stackCount / hyperlink), not a positional tuple.
      local info = safe(C_Container.GetContainerItemInfo, bagID, slot)
      link = readable(safe(C_Container.GetContainerItemLink, bagID, slot)) or (type(info) == "table" and readable(info.hyperlink)) or nil
      if type(info) == "table" then count = readable(info.stackCount) end
      if CUR and bagID == 0 and slot == 1 then CUR["bag0slot1"] = type(info) == "table" and ("info:" .. short(info.hyperlink)) or short(info) end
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
  local R = C_Reputation
  if type(GetNumFactions) == "function" then
    local n = readable(probe("GetNumFactions", GetNumFactions)) or 0
    for i = 1, n do
      local name, _, standing, barMin, barMax, barValue, _, _, isHeader = safe(GetFactionInfo, i)
      name = readable(name)
      if name then
        reps[#reps + 1] = { name = name, standing = readable(standing), value = readable(barValue), min = readable(barMin), max = readable(barMax), isHeader = isHeader and true or false }
      end
    end
  end
  if #reps == 0 and type(R) == "table" and type(R.GetNumFactions) == "function" and type(R.GetFactionDataByIndex) == "function" then
    local n = readable(probe("C_Reputation.GetNumFactions", R.GetNumFactions)) or 0
    for i = 1, n do
      local d = safe(R.GetFactionDataByIndex, i)
      if type(d) == "table" and readable(d.name) then
        reps[#reps + 1] = { name = readable(d.name), standing = readable(d.reaction), value = readable(d.currentStanding), min = readable(d.currentReactionThreshold), max = readable(d.nextReactionThreshold), factionID = readable(d.factionID), isHeader = d.isHeader and true or false }
      end
    end
  end
  if CUR and #reps == 0 then
    CUR["GetNumFactions"] = CUR["GetNumFactions"] or "MISSING"
    CUR["C_Reputation"] = type(R) == "table" and "present" or "MISSING"
  end
  t.reputations = reps
end

local function collectCurrencies(t)
  local cur = {}
  if C_CurrencyInfo and C_CurrencyInfo.GetCurrencyListSize then
    local n = readable(probe("GetCurrencyListSize", C_CurrencyInfo.GetCurrencyListSize)) or 0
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
    -- Preferred: C_UnitAuras (the modern API; UnitAura is gone in retail-era clients)
    if type(C_UnitAuras) == "table" and type(C_UnitAuras.GetAuraDataByIndex) == "function" then
      for i = 1, 40 do
        local ok, d = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, filter)
        if i == 1 and CUR then CUR["GetAuraDataByIndex" .. filter] = ok and short(d) or ("ERR:" .. tostring(d)) end
        if not ok or type(d) ~= "table" then break end
        local name = readable(d.name)
        if name then
          local exp = readable(d.expirationTime)
          local remaining = nil
          if type(exp) == "number" and exp > 0 then remaining = math.floor(exp - GetTime()) end
          out[#out + 1] = { name = name, id = readable(d.spellId), count = readable(d.applications), duration = readable(d.duration), remainingSec = remaining }
        end
      end
      return out
    end
    if type(UnitAura) ~= "function" then
      if CUR then CUR["aura"] = "MISSING C_UnitAuras and UnitAura" end
      return out
    end
    for i = 1, 40 do
      local a, b, c, d, e, f, g = safe(UnitAura, "player", i, filter)
      local name = readable(a)
      if not name then break end
      local count, duration, expiration
      if type(b) == "string" or type(c) == "string" then
        count, duration, expiration = d, f, g
      else
        count, duration, expiration = c, e, f
      end
      local remaining = nil
      if type(expiration) == "number" and expiration > 0 then remaining = math.floor(expiration - GetTime()) end
      out[#out + 1] = { name = name, count = readable(count), duration = readable(duration), remainingSec = remaining }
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
    UnitAura = type(UnitAura) == "function",
    C_UnitAuras = C_UnitAuras ~= nil,
    C_Reputation = C_Reputation ~= nil,
    GetNumFactions = type(GetNumFactions) == "function",
    GetMoney = type(GetMoney) == "function",
    UnitXP = type(UnitXP) == "function",
    IsPlayerSpell = type(IsPlayerSpell) == "function",
    issecretvalue = type(issecretvalue) == "function",
    ["C_SpellBook.GetNumSpellBookSkillLines"] = C_SpellBook ~= nil and type(C_SpellBook.GetNumSpellBookSkillLines) == "function",
    ["C_SpellBook.GetSpellBookSkillLineInfo"] = C_SpellBook ~= nil and type(C_SpellBook.GetSpellBookSkillLineInfo) == "function",
    ["C_SpellBook.GetSpellBookItemInfo"] = C_SpellBook ~= nil and type(C_SpellBook.GetSpellBookItemInfo) == "function",
    ["Enum.SpellBookSpellBank"] = type(Enum) == "table" and type(Enum.SpellBookSpellBank) == "table",
    ["C_Container.GetContainerNumSlots"] = C_Container ~= nil and type(C_Container.GetContainerNumSlots) == "function",
    ["C_Container.GetContainerItemInfo"] = C_Container ~= nil and type(C_Container.GetContainerItemInfo) == "function",
    GetInventoryItemLink = type(GetInventoryItemLink) == "function",
  }
  local ver, build, bdate, iface = safe(GetBuildInfo)
  t.client = { version = ver, build = build, buildDate = bdate, interface = iface }
end

-- Sections that must not be clobbered by a degraded (torn-down / not-ready) collect.
local GUARDED = { "spellbook", "knownSpellIDs", "skills", "inventory", "equipment", "equippedBags",
  "reputations" }
local function hasData(v)
  if type(v) ~= "table" then return v ~= nil end
  return next(v) ~= nil
end

local function Collect(reason, allowKeep)
  local t = {}
  t.collectedAt = time()
  t.collectedAtText = date("%Y-%m-%d %H:%M:%S", t.collectedAt)
  t.collectReason = reason or "event"
  local diag = {}
  local sections = {
    { "identity", collectIdentity }, { "location", collectLocation }, { "stats", collectStats },
    { "skills", collectSkills }, { "spellbook", collectSpellbook }, { "talents", collectTalents },
    { "actions", collectActions }, { "equipment", collectEquipment }, { "bags", collectBags },
    { "quests", collectQuests }, { "reputations", collectReputations }, { "currencies", collectCurrencies },
    { "buffs", collectBuffs }, { "macros", collectMacros }, { "collections", collectCollections },
    { "probe", collectProbe },
  }
  for _, e in ipairs(sections) do
    local d = {}
    CUR = d
    local ok, err = xpcall(e[2], function(m) return tostring(m) end, t)
    CUR = nil
    d._ok = ok
    if not ok then d._error = string.sub(tostring(err), 1, 300) end
    diag[e[1]] = d
  end
  -- Merge guard: a collect run before APIs are ready (login instant) or while the
  -- client is tearing down (logout) returns zeros/empties; never let that replace
  -- a populated earlier snapshot of the same character.
  local key = charKey()
  local prev = DB.characters[key]
  local kept = {}
  if allowKeep and prev then
    for _, sec in ipairs(GUARDED) do
      if not hasData(t[sec]) and hasData(prev[sec]) then
        t[sec] = prev[sec]
        kept[#kept + 1] = sec
      end
    end
    -- scalar state: zero xpMax/money from a degraded read must not replace real values
    local c, pc = t.character, prev.character
    if c and pc and (c.xpMax == nil or c.xpMax == 0) and type(pc.xpMax) == "number" and pc.xpMax > 0 then
      c.xp, c.xpMax, c.restedXP = pc.xp, pc.xpMax, pc.restedXP
      kept[#kept + 1] = "xp"
    end
    if c and pc and (c.money == nil or c.money == 0) and type(pc.money) == "number" and pc.money > 0 then
      c.money = pc.money
      kept[#kept + 1] = "money"
    end
  end
  t.keptFromPrevious = kept
  t.diag = diag
  DB.characters[key] = t
  DB.lastKey = key
  DB.updatedAt = t.collectedAt
  if DB.debug then
    DB.debug.lastCollectAt = t.collectedAt
    DB.debug.lastReason = t.collectReason
    DB.debug.collects = (DB.debug.collects or 0) + 1
  end
  return t
end

local frame = CreateFrame("Frame")
frame:SetScript("OnEvent", function(_, event, arg1, arg2)
  if event == "TIME_PLAYED_MSG" then
    DB.playtime = { totalSec = arg1, levelSec = arg2, capturedAt = time() }
    return
  end
  if event == "PLAYER_LOGOUT" then
    -- Do NOT re-collect: at logout unit/bag/spell data is torn down and reads as
    -- 0/empty (this is what zeroed the first MuseState3 snapshot). Keep the last
    -- good collect and only stamp the logout.
    DB.debug = DB.debug or {}
    DB.debug.logoutAt = time()
    return
  end
  if event == "PLAYER_ENTERING_WORLD" then
    if type(RequestTimePlayed) == "function" then pcall(RequestTimePlayed) end
    if not DB.session then DB.session = {} end
    DB.session.loginAt = time()
    if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
      -- API readiness: re-collect several times after the world loads
      for _, delay in ipairs({ 5, 20, 60 }) do
        pcall(C_Timer.After, delay, function() pcall(Collect, "timer-" .. delay, true) end)
      end
    end
  elseif event == "TRADE_SKILL_SHOW" then
    pcall(captureRecipes)
  elseif event == "BANKFRAME_OPENED" then
    bankOpen = true
  elseif event == "BANKFRAME_CLOSED" then
    bankOpen = false
  end
  pcall(Collect, event, true)
end)

-- Register events one by one under pcall: on this custom client an unknown
-- event name can throw, and a throw here previously aborted the whole file
-- before SetScript was installed (v1.0.0 bug: empty snapshots). Diagnostics
-- are persisted so the next SavedVariables read names the rejected events.
local MUSESTATE_EVENTS = {
  "PLAYER_ENTERING_WORLD", "PLAYER_LOGOUT", "PLAYER_XP_UPDATE", "UNIT_LEVEL",
  "SKILL_LINES_CHANGED", "SPELLS_CHANGED", "BAG_UPDATE_DELAYED", "QUEST_LOG_UPDATE", "PLAYER_MONEY",
  "PLAYER_EQUIPMENT_CHANGED", "ZONE_CHANGED_NEW_AREA", "TIME_PLAYED_MSG",
  "TRADE_SKILL_SHOW", "BANKFRAME_OPENED", "BANKFRAME_CLOSED",
  "CHARACTER_POINTS_CHANGED",
}
local regOK, regFailed = 0, {}
for _, ev in ipairs(MUSESTATE_EVENTS) do
  if pcall(frame.RegisterEvent, frame, ev) then
    regOK = regOK + 1
  else
    regFailed[#regFailed + 1] = ev
  end
end
DB.debug = { registered = regOK, failed = regFailed, handlerInstalled = true, addonVersion = "2.0.0", collects = 0 }

SLASH_MUSESTATE41 = "/musestate4"
SlashCmdList["MUSESTATE4"] = function()
  local t = Collect("slash", false)
  local inv = t.inventory and #t.inventory or 0
  local q = t.questLog and #t.questLog or 0
  local sk = t.skills and #t.skills or 0
  print(string.format("|cff66ccffMuseState|r snapshot refreshed: level %s, %d items, %d quests, %d skills. (File writes on logout / reload.)",
    tostring(t.character and t.character.level), inv, q, sk))
end
