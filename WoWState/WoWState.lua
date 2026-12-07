-- WoWState v1.1.3: full character state snapshot into SavedVariables (WoWStateDB).
--
-- Design goals:
--   * Self-healing collects: a failed, skipped, or erroring collect never
--     wedges later ones; attempts and failures are recorded in DB.debug.
--   * Load-stamped: DB.debug.loads and loadHistory are incremented at file scope
--     and re-synchronized via syncDB()/ADDON_LOADED once SavedVariables load.
--   * Keep-last-good merge: a torn-down (logout) or not-ready (login) collect
--     never overwrites a populated snapshot with empty/zeroed sections.
--   * Multi-flavor API support: guards modern C_* namespaces (Retail, Classic
--     Progression, Classic Era, custom builds) and older global-API fallbacks,
--     and filters restricted/secret client values safely inside pcall/xpcall.

local ADDON_NAME = "WoWState"
local ADDON_VERSION = "1.1.3"

local DB = nil
local loadStampedFor = nil
local loadAt = time()
local loadAtText = date("%Y-%m-%d %H:%M:%S", loadAt)
local handlerInstalled = false
local regOK, regTotal, regFailed = 0, 0, {}
local regAt, regAtText = nil, nil

-- WoW executes addon files at file scope before loading SavedVariables/WoWState.lua
-- into _G.WoWStateDB; syncDB() rebinds DB if WoW swaps the global table on load.
local function syncDB()
  if type(WoWStateDB) ~= "table" then WoWStateDB = {} end
  if DB ~= WoWStateDB then DB = WoWStateDB end
  DB.version = 1
  DB.addonVersion = ADDON_VERSION
  if type(DB.characters) ~= "table" then DB.characters = {} end
  if type(DB.debug) ~= "table" then DB.debug = {} end
  if type(DB.playtimeByChar) ~= "table" then DB.playtimeByChar = {} end
  if type(DB.recipesByChar) ~= "table" then DB.recipesByChar = {} end

  if loadStampedFor ~= DB then
    loadStampedFor = DB
    DB.debug.loads = (tonumber(DB.debug.loads) or 0) + 1
    DB.debug.lastLoadAt = loadAt
    DB.debug.lastLoadAtText = loadAtText
    DB.debug.firstLoadAt = DB.debug.firstLoadAt or loadAt
    DB.debug.sessionActive = false
    DB.debug.skillExpandDone = false
    DB.debug.addonVersion = ADDON_VERSION
    DB.debug.collects = tonumber(DB.debug.collects) or 0
    DB.debug.collectsFailed = tonumber(DB.debug.collectsFailed) or 0
    DB.debug.skippedReentrant = tonumber(DB.debug.skippedReentrant) or 0
    DB.debug.skippedThrottle = tonumber(DB.debug.skippedThrottle) or 0
    if type(DB.debug.attempts) ~= "table" then DB.debug.attempts = {} end
    if type(DB.debug.loadHistory) ~= "table" then DB.debug.loadHistory = {} end
    local h = DB.debug.loadHistory
    h[#h + 1] = { at = loadAt, text = loadAtText }
    while #h > 12 do table.remove(h, 1) end
    DB.debug.handlerInstalled = handlerInstalled
    if regTotal > 0 then
      DB.debug.registered = regOK
      DB.debug.registeredTotal = regTotal
      DB.debug.failed = regFailed
      DB.debug.registrationAt = regAt
      DB.debug.registrationAtText = regAtText
    end
  end
  return DB
end

syncDB()

local bankOpen = false
local skillExpandDone = false
local inCollect = false
local lastCollectWall = 0
local ticker = nil
local recipeTimerArmed = false
local timersArmed = false
local trailingArmed = false
local pendingAfterCombat = false

-- --------------------------------------------------------------------------- --
-- Helpers
-- --------------------------------------------------------------------------- --
local function safe(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b, c, d, e, f, g, h, i, j, k, l, m, n = pcall(fn, ...)
  if ok then return a, b, c, d, e, f, g, h, i, j, k, l, m, n end
  return nil
end

local function isSecret(v)
  if type(issecretvalue) == "function" then
    local ok, r = pcall(issecretvalue, v)
    if ok and r then return true end
  end
  return false
end

-- Plain numbers only: secret values on modern clients can have type "number",
-- but storing, comparing, or doing arithmetic on them throws.
local function plainNumber(v)
  if type(v) ~= "number" then return nil end
  if isSecret(v) then return nil end
  return v
end

local function num(fn, ...)
  return plainNumber(safe(fn, ...))
end

local function numOr(v)
  return plainNumber(v)
end

local function readable(v)
  if v == nil or isSecret(v) then return nil end
  return v
end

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

local CUR
local function note(key, ...)
  if not CUR then return end
  local parts = {}
  for i = 1, select("#", ...) do parts[#parts + 1] = short((select(i, ...))) end
  CUR[key] = table.concat(parts, ",")
end

-- Call + record into section diagnostics: "ok:<returns>" / "ERR:<msg>" / "MISSING"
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

local function pnum(key, fn, ...)
  return plainNumber(probe(key, fn, ...))
end

local function nonEmptyString(v)
  v = readable(v)
  if type(v) == "string" and v ~= "" then return v end
  return nil
end

local SLOT_NAMES = {
  [0] = "Ammo", [1] = "Head", [2] = "Neck", [3] = "Shoulder", [4] = "Shirt",
  [5] = "Chest", [6] = "Waist", [7] = "Legs", [8] = "Feet", [9] = "Wrist",
  [10] = "Hands", [11] = "Finger1", [12] = "Finger2", [13] = "Trinket1",
  [14] = "Trinket2", [15] = "Back", [16] = "MainHand", [17] = "OffHand",
  [18] = "Ranged", [19] = "Tabard",
}

local QUALITY_NAMES = {
  [0] = "Poor", [1] = "Common", [2] = "Uncommon", [3] = "Rare",
  [4] = "Epic", [5] = "Legendary", [6] = "Artifact", [7] = "Heirloom",
  [8] = "WoWToken",
}

local HEX_QUALITY = {
  ["9d9d9d"] = 0, ["ffffff"] = 1, ["1eff00"] = 2, ["0070dd"] = 3,
  ["a335ee"] = 4, ["ff8000"] = 5, ["e6cc80"] = 6, ["00ccff"] = 7,
}

local STANDING_NAMES = {
  [1] = "Hated", [2] = "Hostile", [3] = "Unfriendly", [4] = "Neutral",
  [5] = "Friendly", [6] = "Honored", [7] = "Revered", [8] = "Exalted",
}

local ATTR_NAMES = { "strength", "agility", "stamina", "intellect", "spirit" }

local SPELL_SCHOOL_NAMES = {
  [2] = "holy", [3] = "fire", [4] = "nature",
  [5] = "frost", [6] = "shadow", [7] = "arcane",
}

local RESIST_SCHOOL_NAMES = {
  [2] = "fire", [3] = "nature", [4] = "frost", [5] = "shadow", [6] = "arcane",
}

local function itemIdFromLink(link)
  if type(link) ~= "string" then return nil end
  local id = string.match(link, "item:(%d+)")
  return id and tonumber(id) or nil
end

local function itemNameFromLink(link)
  if type(link) ~= "string" then return nil end
  return nonEmptyString(string.match(link, "%[(.-)%]"))
end

local function itemQualityFromLink(link)
  if type(link) ~= "string" then return nil end
  local iq = string.match(link, "|cnIQ(%d+):")
  if iq then return QUALITY_NAMES[tonumber(iq)] end
  local hex = string.match(link, "|cff(%x%x%x%x%x%x)")
  if hex then
    local q = HEX_QUALITY[string.lower(hex)]
    if q ~= nil then return QUALITY_NAMES[q] end
  end
  return nil
end

local function itemNameByID(itemID)
  if not itemID then return nil end
  if type(C_Item) == "table" and type(C_Item.GetItemNameByID) == "function" then
    local name = nonEmptyString(safe(C_Item.GetItemNameByID, itemID))
    if name then return name end
  end
  if type(GetItemInfo) == "function" then
    local name = nonEmptyString(safe(GetItemInfo, itemID))
    if name then return name end
  end
  return nil
end

local function countEntries(v)
  if type(v) ~= "table" then return 0 end
  local n = 0
  for _ in pairs(v) do n = n + 1 end
  return n
end

local function hasData(v)
  if type(v) ~= "table" then return v ~= nil end
  return next(v) ~= nil
end

local function playerRealm()
  return nonEmptyString(safe(GetRealmName)) or nonEmptyString(safe(GetNormalizedRealmName))
end

-- UnitName's second value is the realm on Retail and Classic, but the surname
-- on realmless Forever. Tell them apart by comparing it with the realm rather
-- than trusting a presentation flag, which non-Forever clients also set.
local function squeezeName(s)
  s = nonEmptyString(s)
  if not s then return nil end
  s = s:lower():gsub("[%s%-]", "")
  return s ~= "" and s or nil
end

local function identityParts()
  local name, second = safe(UnitName, "player")
  name, second = nonEmptyString(name), nonEmptyString(second)
  local realm = playerRealm()
  local surname
  if second and realm then
    if squeezeName(second) ~= squeezeName(realm) then surname = second end
  elseif second and not realm then
    surname = second
  end
  if surname then realm = nil end
  return name, surname, realm
end

local function fullName(name, surname)
  if not name then return nil end
  return surname and (name .. " " .. surname) or name
end

local function charKey()
  local name, surname, realm = identityParts()
  local full = fullName(name, surname)
  if full then
    local key = realm and (full .. " - " .. realm) or full
    -- Migrate entries saved before surnames were read: they sit under the first
    -- name alone, which now belongs to a different (or missing) character.
    if type(DB.characters) == "table" and DB.characters[key] == nil then
      local first = name
      if first and first ~= key and type(DB.characters[first]) == "table" then
        DB.characters[key] = DB.characters[first]
        DB.characters[first] = nil
        if DB.lastKey == first then DB.lastKey = key end
      end
    end
    return key
  end
  -- At logout the player unit can already be unavailable; never create a bogus key.
  if type(DB.lastKey) == "string" and DB.lastKey ~= "" then return DB.lastKey end
  return realm and ("Unknown - " .. realm) or "Unknown"
end

local function msNow()
  if type(debugprofilestop) == "function" then
    local ok, v = pcall(debugprofilestop)
    if ok and type(v) == "number" then return v end
  end
  return 0
end

-- A collect is considered live only when basic player queries still answer.
local function liveSignals()
  local n, max = 0, 6
  local name = readable(safe(UnitName, "player"))
  if type(name) == "string" and name ~= "" then n = n + 1 end
  local lvl = num(UnitLevel, "player")
  if lvl and lvl > 0 then n = n + 1 end
  local hmax = num(UnitHealthMax, "player")
  if hmax and hmax > 0 then n = n + 1 end
  if type(num(GetMoney)) == "number" then n = n + 1 end
  if type(num(UnitXP, "player")) == "number" then n = n + 1 end
  if type(C_Map) == "table" and type(C_Map.GetBestMapForUnit) == "function" then
    if num(C_Map.GetBestMapForUnit, "player") then n = n + 1 end
  end
  return n, max
end

-- --------------------------------------------------------------------------- --
-- Section collectors
-- --------------------------------------------------------------------------- --
local function collectIdentity(t)
  local c = {}
  local firstName, surname, realm = identityParts()
  if surname then
    -- Only Forever splits a name; other clients keep the exact fields they had.
    c.name = fullName(firstName, surname)
    c.firstName = firstName
    c.surname = surname
  else
    c.name = firstName
  end
  c.realm = realm
  local className, classFile = safe(UnitClass, "player")
  c.class, c.classFile = readable(className), readable(classFile)
  c.race = readable(safe(UnitRace, "player"))
  c.faction = readable(safe(UnitFactionGroup, "player"))
  c.level = num(UnitLevel, "player")
  c.xp = pnum("UnitXP", UnitXP, "player")
  c.xpMax = pnum("UnitXPMax", UnitXPMax, "player")
  c.restedXP = num(GetXPExhaustion)
  c.money = pnum("GetMoney", GetMoney)
  c.bindLocation = readable(safe(GetBindLocation))
  local gName, gRankName, gRankIndex = safe(GetGuildInfo, "player")
  gName = readable(gName)
  if gName then
    c.guild = {
      name = gName,
      rankName = readable(gRankName),
      rankIndex = numOr(gRankIndex),
    }
  end
  c.isPVP = readable(safe(UnitIsPVP, "player"))
  local key = charKey()
  c.playtime = DB.playtimeByChar[key]
  t.character = c
end

local function collectLocation(t)
  local l = {}
  l.zone = readable(safe(GetZoneText))
  l.subZone = readable(safe(GetSubZoneText))
  l.realZone = readable(safe(GetRealZoneText))
  l.minimapZone = readable(safe(GetMinimapZoneText))
  if type(C_Map) == "table" and type(C_Map.GetBestMapForUnit) == "function" then
    local mapID = num(C_Map.GetBestMapForUnit, "player")
    l.mapID = mapID
    if mapID and type(C_Map.GetPlayerMapPosition) == "function" then
      local pos = safe(C_Map.GetPlayerMapPosition, mapID, "player")
      if type(pos) == "table" and type(pos.GetXY) == "function" then
        local x, y = safe(pos.GetXY, pos)
        x, y = numOr(x), numOr(y)
        if x and y then
          l.x = math.floor(x * 10000) / 100
          l.y = math.floor(y * 10000) / 100
        end
      end
    end
    if mapID and type(C_Map.GetMapInfo) == "function" then
      local info = safe(C_Map.GetMapInfo, mapID)
      if type(info) == "table" then l.mapName = readable(info.name) end
    end
  end
  local iname, itype, diffID, diffName = safe(GetInstanceInfo)
  iname, itype = nonEmptyString(iname), nonEmptyString(itype)
  if iname and (itype == nil or itype == "none") then
    -- Open world: GetInstanceInfo reports the continent, not an instance.
    l.continent = iname
  elseif iname then
    l.instance = {
      name = iname,
      type = itype,
      difficultyID = numOr(diffID),
      difficultyName = nonEmptyString(diffName),
    }
  end
  t.location = l
end

local function containerNumSlots(bagID)
  if type(C_Container) == "table" and type(C_Container.GetContainerNumSlots) == "function" then
    return num(C_Container.GetContainerNumSlots, bagID)
  end
  return num(GetContainerNumSlots, bagID)
end

local function itemLevelFromLink(link)
  if type(link) ~= "string" then return nil end
  if type(C_Item) == "table" and type(C_Item.GetDetailedItemLevelInfo) == "function" then
    local lvl = num(C_Item.GetDetailedItemLevelInfo, link)
    if lvl then return lvl end
  end
  if type(GetDetailedItemLevelInfo) == "function" then
    local lvl = num(GetDetailedItemLevelInfo, link)
    if lvl then return lvl end
  end
  if type(C_Item) == "table" and type(C_Item.GetItemInfo) == "function" then
    local _, _, _, lvl = safe(C_Item.GetItemInfo, link)
    lvl = numOr(lvl)
    if lvl then return lvl end
  end
  if type(GetItemInfo) == "function" then
    local _, _, _, lvl = safe(GetItemInfo, link)
    lvl = numOr(lvl)
    if lvl then return lvl end
  end
  return nil
end

local function spellNameByID(spellID)
  if not spellID then return nil end
  if type(C_Spell) == "table" and type(C_Spell.GetSpellInfo) == "function" then
    local info = safe(C_Spell.GetSpellInfo, spellID)
    if type(info) == "table" then return readable(info.name) end
  end
  if type(GetSpellInfo) == "function" then
    local name = safe(GetSpellInfo, spellID)
    return readable(name)
  end
  return nil
end

local function collectPowerParts(fn, unit, noteKey)
  if type(fn) ~= "function" then
    note(noteKey, "MISSING")
    return nil, nil
  end
  local ok, apBase, apPos, apNeg = pcall(fn, unit)
  if not ok then
    note(noteKey, "ERR:" .. tostring(apBase))
    return nil, nil
  end
  local parts = {}
  local total, n = 0, 0
  local vals = { base = apBase, pos = apPos, neg = apNeg }
  for k, v in pairs(vals) do
    if isSecret(v) then
      note(noteKey .. "." .. k, "secret")
    elseif type(v) == "number" then
      parts[k] = v
      total = total + v
      n = n + 1
    else
      note(noteKey .. "." .. k, type(v))
    end
  end
  if n == 0 then
    note(noteKey, 0, "nil")
    return nil, nil
  end
  note(noteKey, n, total)
  return total, parts
end

local SECONDARY_POWERS = {
  { "comboPoints", "ComboPoints", 4, { ROGUE = true, DRUID = true } },
  { "runes", "Runes", 5, { DEATHKNIGHT = true } },
  { "soulShards", "SoulShards", 7, { WARLOCK = true } },
  { "holyPower", "HolyPower", 9, { PALADIN = true } },
  { "chi", "Chi", 12, { MONK = true } },
  { "arcaneCharges", "ArcaneCharges", 16, { MAGE = true } },
  { "essence", "Essence", 19, { EVOKER = true } },
}

local COMBAT_RATING_CONSTANTS = {
  { "weaponSkill", "CR_WEAPON_SKILL" },
  { "defenseSkill", "CR_DEFENSE_SKILL" },
  { "dodge", "CR_DODGE" },
  { "parry", "CR_PARRY" },
  { "block", "CR_BLOCK" },
  { "hitMelee", "CR_HIT_MELEE" },
  { "hitRanged", "CR_HIT_RANGED" },
  { "hitSpell", "CR_HIT_SPELL" },
  { "critMelee", "CR_CRIT_MELEE" },
  { "critRanged", "CR_CRIT_RANGED" },
  { "critSpell", "CR_CRIT_SPELL" },
  { "hasteMelee", "CR_HASTE_MELEE" },
  { "hasteRanged", "CR_HASTE_RANGED" },
  { "hasteSpell", "CR_HASTE_SPELL" },
  { "expertise", "CR_EXPERTISE" },
  { "armorPenetration", "CR_ARMOR_PENETRATION" },
  { "mastery", "CR_MASTERY" },
  { "versatilityDamageDone", "CR_VERSATILITY_DAMAGE_DONE" },
  { "versatilityDamageTaken", "CR_VERSATILITY_DAMAGE_TAKEN" },
  { "lifesteal", "CR_LIFESTEAL" },
  { "avoidance", "CR_AVOIDANCE" },
  { "speed", "CR_SPEED" },
  { "resilienceCritTaken", "CR_RESILIENCE_CRIT_TAKEN" },
  { "resiliencePlayerDamageTaken", "CR_RESILIENCE_PLAYER_DAMAGE_TAKEN" },
}

local function collectSecondaryPowers(s, classFile)
  local enumPower = type(Enum) == "table" and type(Enum.PowerType) == "table" and Enum.PowerType or nil
  local out = {}
  for _, def in ipairs(SECONDARY_POWERS) do
    local key, enumKey, fallbackID, classes = def[1], def[2], def[3], def[4]
    if not classes or not classFile or classes[classFile] then
      local pid = (enumPower and numOr(enumPower[enumKey])) or fallbackID
      local pMax = num(UnitPowerMax, "player", pid)
      if pMax and pMax > 0 and pid ~= s.powerType then
        out[key] = {
          current = num(UnitPower, "player", pid),
          max = pMax,
          powerType = pid,
        }
      end
    end
  end
  if next(out) ~= nil then s.secondaryPowers = out end
end

local function collectCombatRatings()
  if type(_G) ~= "table" then return nil end
  if type(GetCombatRating) ~= "function" and type(GetCombatRatingBonus) ~= "function" then
    return nil
  end
  local ratings = {}
  for _, entry in ipairs(COMBAT_RATING_CONSTANTS) do
    local id = plainNumber(_G[entry[2]])
    if id then
      local r = num(GetCombatRating, id)
      local b = num(GetCombatRatingBonus, id)
      if (r and r ~= 0) or (b and b ~= 0) then
        ratings[entry[1]] = { rating = r, bonus = b }
      end
    end
  end
  if next(ratings) ~= nil then return ratings end
  return nil
end

local function collectWeaponStats(s)
  s.attackPower, s.attackPowerParts = collectPowerParts(UnitAttackPower, "player", "attackPower")
  s.rangedAttackPower, s.rangedAttackPowerParts = collectPowerParts(UnitRangedAttackPower, "player", "rangedAttackPower")
  s.rangedCrit = num(GetRangedCritChance)
  s.rangedHaste = num(GetRangedHaste)

  do
    local rSpeed, rMin, rMax, rPos, rNeg, rPct = safe(UnitRangedDamage, "player")
    rSpeed, rMin, rMax = numOr(rSpeed), numOr(rMin), numOr(rMax)
    if rSpeed or rMin or rMax then
      s.rangedDamage = {
        speed = rSpeed, min = rMin, max = rMax,
        posBuff = numOr(rPos), negBuff = numOr(rNeg), percent = numOr(rPct),
      }
    end
  end

  do
    local mhMin, mhMax, ohMin, ohMax, pos, neg, pct = safe(UnitDamage, "player")
    local mhSpeed, ohSpeed = safe(UnitAttackSpeed, "player")
    local md = {
      mainHandMin = numOr(mhMin), mainHandMax = numOr(mhMax),
      offHandMin = numOr(ohMin), offHandMax = numOr(ohMax),
      posBuff = numOr(pos), negBuff = numOr(neg), percent = numOr(pct),
      mainHandSpeed = numOr(mhSpeed), offHandSpeed = numOr(ohSpeed),
    }
    if next(md) ~= nil then s.meleeDamage = md end
  end

  do
    local mhExp, ohExp, rExp = safe(GetExpertise)
    mhExp = numOr(mhExp)
    if mhExp then
      s.expertise = { mainHand = mhExp, offHand = numOr(ohExp), ranged = numOr(rExp) }
    end
  end
  s.armorPenetration = num(GetArmorPenetration)
end

local function collectStats(t)
  local s = {}
  s.health = num(UnitHealth, "player")
  s.healthMax = pnum("UnitHealthMax", UnitHealthMax, "player")
  local pt, pToken = safe(UnitPowerType, "player")
  s.powerType = numOr(pt)
  s.powerToken = readable(pToken)
  s.power = num(UnitPower, "player")
  s.powerMax = num(UnitPowerMax, "player")
  local _, classFile = safe(UnitClass, "player")
  collectSecondaryPowers(s, readable(classFile))

  if type(GetAverageItemLevel) == "function" then
    local overall, equipped, pvp = safe(GetAverageItemLevel)
    local ilvl = { overall = numOr(overall), equipped = numOr(equipped), pvp = numOr(pvp) }
    if next(ilvl) ~= nil then s.itemLevel = ilvl end
  end

  s.attributes = {}
  for i = 1, 5 do
    local base, eff, pos, neg
    if i == 1 then
      base, eff, pos, neg = probe("UnitStat1", UnitStat, "player", i)
    else
      base, eff, pos, neg = safe(UnitStat, "player", i)
    end
    base, eff = numOr(base), numOr(eff)
    local attrName = ATTR_NAMES[i]
    if base and attrName then
      s.attributes[attrName] = {
        base = base, effective = eff,
        posBuff = numOr(pos), negBuff = numOr(neg),
      }
    end
  end

  local baseArmor, armor, _, posArmor, negArmor = probe("UnitArmor", UnitArmor, "player")
  s.armor = numOr(armor)
  do
    local ap
    if numOr(negArmor) ~= nil then
      ap = {
        base = numOr(baseArmor), effective = s.armor,
        posBuff = numOr(posArmor), negBuff = numOr(negArmor),
      }
    else
      ap = {
        base = numOr(baseArmor), effective = s.armor,
        bonus = numOr(posArmor),
      }
    end
    if next(ap) ~= nil then s.armorParts = ap end
  end

  do
    local res = {}
    for school = 2, 6 do
      local rBase, rTotal, rBonus, rMinus = safe(UnitResistance, "player", school)
      rBase, rTotal = numOr(rBase), numOr(rTotal)
      local sName = RESIST_SCHOOL_NAMES[school]
      if sName and (rTotal or rBase) then
        res[sName] = {
          base = rBase, total = rTotal,
          bonus = numOr(rBonus), minus = numOr(rMinus),
        }
      end
    end
    if next(res) ~= nil then s.resistances = res end
  end

  do
    local defBase, defMod = safe(UnitDefense, "player")
    defBase = numOr(defBase)
    if defBase then
      local mod = numOr(defMod)
      s.defense = { base = defBase, modifier = mod, total = defBase + (mod or 0) }
    end
  end
  s.blockValue = num(GetShieldBlock)

  s.critChance = num(GetCritChance)
  do
    local bySchool = {}
    local firstSchoolCrit = nil
    for school = 2, 7 do
      local v = num(GetSpellCritChance, school)
      local sName = SPELL_SCHOOL_NAMES[school]
      if v and sName then
        bySchool[sName] = v
        if firstSchoolCrit == nil then firstSchoolCrit = v end
      end
    end
    if next(bySchool) ~= nil then s.spellCritBySchool = bySchool end
    s.spellCrit = firstSchoolCrit or num(GetSpellCritChance)
  end
  s.spellPenetration = num(GetSpellPenetration)
  s.hitModifier = num(GetHitModifier)
  s.spellHitModifier = num(GetSpellHitModifier)
  s.haste = num(GetHaste)
  s.spellHaste = num(GetSpellHaste)
  s.meleeHaste = num(GetMeleeHaste)

  do
    local mEff, mCoeff = safe(GetMasteryEffect)
    s.mastery = numOr(mEff) or num(GetMastery)
    s.masteryBonus = numOr(mCoeff)
  end

  do
    local crDmg = type(_G) == "table" and plainNumber(_G.CR_VERSATILITY_DAMAGE_DONE) or nil
    local crTaken = type(_G) == "table" and plainNumber(_G.CR_VERSATILITY_DAMAGE_TAKEN) or nil
    if crDmg then
      local dmgBonus = num(GetCombatRatingBonus, crDmg)
      local dmgExtra = num(GetVersatilityBonus, crDmg)
      local takenBonus = crTaken and num(GetCombatRatingBonus, crTaken)
      local takenExtra = crTaken and num(GetVersatilityBonus, crTaken)
      local rating = num(GetCombatRating, crDmg)
      local vers = {}
      if dmgBonus or dmgExtra then vers.damageDone = (dmgBonus or 0) + (dmgExtra or 0) end
      if takenBonus or takenExtra then vers.damageTaken = (takenBonus or 0) + (takenExtra or 0) end
      if rating then vers.rating = rating end
      if next(vers) ~= nil then s.versatility = vers end
    end
  end

  s.leech = num(GetLifesteal)
  s.avoidance = num(GetAvoidance)
  s.speed = num(GetSpeed)
  s.combatRatings = collectCombatRatings()

  s.manaRegenBase, s.manaRegenCasting = safe(GetManaRegen)
  s.manaRegenBase, s.manaRegenCasting = numOr(s.manaRegenBase), numOr(s.manaRegenCasting)
  s.spellBonusDamage = {}
  for school = 2, 7 do
    local v = num(GetSpellBonusDamage, school)
    local sName = SPELL_SCHOOL_NAMES[school]
    if v and sName then s.spellBonusDamage[sName] = v end
  end
  s.spellBonusHealing = num(GetSpellBonusHealing)
  s.dodge = num(GetDodgeChance)
  s.parry = num(GetParryChance)
  s.block = num(GetBlockChance)

  collectWeaponStats(s)

  do
    local curSpd, runSpd, flightSpd, swimSpd = safe(GetUnitSpeed, "player")
    local spd = {
      current = numOr(curSpd), run = numOr(runSpd),
      flight = numOr(flightSpd), swim = numOr(swimSpd),
    }
    if next(spd) ~= nil then s.movementSpeed = spd end
  end

  t.stats = s
end

local function professionRows(list, seen)
  local GetProfessionsFn = GetProfessions
  if type(GetProfessionsFn) ~= "function" then
    note("GetProfessions", "MISSING")
    return
  end
  -- Returns up to 5 indexes with nil holes; walk positions 1..5 explicitly.
  local r = { pcall(GetProfessionsFn) }
  local raw = {}
  for pos = 1, 5 do raw[#raw + 1] = short(r[pos + 1]) end
  note("GetProfessions", (r[1] and "ok:" or "ERR:") .. table.concat(raw, ","))
  if not r[1] then return end
  for pos = 1, 5 do
    local idx = numOr(r[pos + 1])
    if idx and type(GetProfessionInfo) == "function" then
      local ok, name, _, rank, maxRank, _, _, skillLine = pcall(GetProfessionInfo, idx)
      note("GetProfessionInfo" .. pos, ok and (short(name) .. "," .. short(rank) .. "/" .. short(maxRank)) or ("ERR:" .. tostring(name)))
      name = ok and readable(name) or nil
      if type(name) == "string" and name ~= "" then
        local key = string.lower(name)
        if not seen[key] then
          seen[key] = true
          list[#list + 1] = {
            name = name, rank = numOr(rank), maxRank = numOr(maxRank),
            skillLine = numOr(skillLine), slot = pos, source = "professions",
          }
        end
      end
    end
  end
end

local function skillInfoRows(list, seen, allowExpand)
  local SI = C_SkillInfo
  if type(SI) ~= "table" or type(SI.GetNumSkillLines) ~= "function" then
    note("C_SkillInfo", "MISSING")
    return 0
  end
  local n = num(SI.GetNumSkillLines)
  note("C_SkillInfo.GetNumSkillLines", n)
  if type(n) ~= "number" then return 0 end

  -- Weapon skills can live under collapsed headers; expand once per session
  -- back-to-front so shifting indices do not skip lines.
  if allowExpand and not skillExpandDone and type(SI.ExpandSkillHeader) == "function" then
    local expanded = 0
    for i = n, 1, -1 do
      local info = safe(SI.GetSkillLineInfo, i)
      if type(info) == "table" and readable(info.isHeader) and readable(info.isCollapsed) then
        if pcall(SI.ExpandSkillHeader, i) then expanded = expanded + 1 end
      end
    end
    skillExpandDone = true
    DB.debug.skillExpandDone = true
    note("C_SkillInfo.expanded", expanded)
    n = num(SI.GetNumSkillLines) or n
  end

  local rows = 0
  for i = 1, n do
    local info = safe(SI.GetSkillLineInfo, i)
    if type(info) == "table" and not readable(info.isHeader) then
      local name = readable(info.name)
      if type(name) == "string" and name ~= "" then
        rows = rows + 1
        local key = string.lower(name)
        if not seen[key] then
          seen[key] = true
          list[#list + 1] = {
            name = name,
            rank = numOr(info.rank),
            maxRank = numOr(info.maxRank),
            modifier = numOr(info.modifier),
            skillLine = numOr(info.skillID) or numOr(info.skillLineID),
            isWeaponSkill = readable(info.isWeaponSkill),
            source = "C_SkillInfo",
          }
        end
      end
    end
  end
  note("C_SkillInfo.rows", rows)
  return rows
end

local function globalSkillRows(list, seen)
  if type(GetNumSkillLines) ~= "function" or type(GetSkillLineInfo) ~= "function" then
    note("GetNumSkillLines", "MISSING")
    return 0
  end
  local n = num(GetNumSkillLines)
  note("GetNumSkillLines", n)
  local rows = 0
  for i = 1, (type(n) == "number" and n or 0) do
    local name, isHeader, _, rank, _, modifier, maxRank = safe(GetSkillLineInfo, i)
    name = readable(name)
    if type(name) == "string" and name ~= "" and not readable(isHeader) then
      local key = string.lower(name)
      if not seen[key] then
        seen[key] = true
        rows = rows + 1
        list[#list + 1] = {
          name = name,
          rank = numOr(rank),
          maxRank = numOr(maxRank),
          modifier = numOr(modifier),
          source = "skillLines",
        }
      end
    end
  end
  return rows
end

local function collectSkills(t)
  local list, seen = {}, {}
  local si = skillInfoRows(list, seen, true)
  professionRows(list, seen)
  local globalRows = globalSkillRows(list, seen)
  note("rows", "C_SkillInfo=" .. tostring(si) .. " global=" .. tostring(globalRows) .. " total=" .. tostring(#list))
  t.skills = list

  if type(C_SpellBook) == "table" and type(C_SpellBook.GetNumSpellBookSkillLines) == "function" then
    local lines = {}
    local n = num(C_SpellBook.GetNumSpellBookSkillLines)
    if type(n) == "number" then
      for li = 1, n do
        local info = safe(C_SpellBook.GetSpellBookSkillLineInfo, li)
        if type(info) == "table" then
          lines[#lines + 1] = {
            name = readable(info.name),
            offset = numOr(info.itemIndexOffset),
            count = numOr(info.numSpellBookItems),
            specID = numOr(info.specID),
          }
        end
      end
    end
    t.spellbookLines = lines
  end
end

local function spellLineToTable(info, tabName)
  if type(info) ~= "table" then return nil end
  local name = readable(info.name)
  if type(name) ~= "string" or name == "" then return nil end
  return {
    name = name,
    subName = readable(info.subName),
    tab = tabName,
    id = numOr(info.spellID) or numOr(info.actionID),
    type = readable(info.itemType),
    passive = readable(info.isPassive),
  }
end

local function collectSpellbook(t)
  local spells = {}
  local seen = {}
  local function add(sp)
    if not sp or type(sp.name) ~= "string" or sp.name == "" then return end
    local key = sp.id or (sp.name .. "|" .. tostring(sp.subName))
    if seen[key] then return end
    seen[key] = true
    spells[#spells + 1] = sp
  end
  if type(GetNumSpellTabs) == "function" then
    local tabs = pnum("GetNumSpellTabs", GetNumSpellTabs) or 0
    for tab = 1, tabs do
      local tabName, _, offset, numSpells = safe(GetSpellTabInfo, tab)
      tabName = readable(tabName)
      offset, numSpells = numOr(offset), numOr(numSpells)
      if offset and numSpells then
        for i = offset + 1, offset + numSpells do
          local name, sub = safe(GetSpellBookItemName, i, "spell")
          name, sub = readable(name), readable(sub)
          if name then
            local stype, sid = safe(GetSpellBookItemInfo, i, "spell")
            add({
              name = name,
              subName = sub,
              tab = tabName,
              type = readable(stype),
              id = numOr(sid),
            })
          end
        end
      end
    end
  end
  local book = C_SpellBook
  if type(book) == "table" then
    local bank = 0
    if type(Enum) == "table" and type(Enum.SpellBookSpellBank) == "table" then
      bank = numOr(Enum.SpellBookSpellBank.Player) or 0
    end
    local futureType = (type(Enum) == "table" and type(Enum.SpellBookItemType) == "table" and numOr(Enum.SpellBookItemType.FutureSpell)) or 2
    note("bank", bank)
    if type(book.GetNumSpellBookSkillLines) == "function" and type(book.GetSpellBookSkillLineInfo) == "function" and type(book.GetSpellBookItemInfo) == "function" then
      local lines = pnum("GetNumSpellBookSkillLines", book.GetNumSpellBookSkillLines) or 0
      local itemErrors, itemNil, itemOK = 0, 0, 0
      for li = 1, lines do
        local okL, lineInfo = pcall(book.GetSpellBookSkillLineInfo, li)
        if CUR and li <= 8 then
          CUR["line" .. li] = okL and (short(lineInfo and lineInfo.name) .. " off=" .. short(lineInfo and lineInfo.itemIndexOffset) .. " n=" .. short(lineInfo and lineInfo.numSpellBookItems))
            or ("ERR:" .. tostring(lineInfo))
        end
        if okL and type(lineInfo) == "table" then
          local offset, count = numOr(lineInfo.itemIndexOffset), numOr(lineInfo.numSpellBookItems)
          local tabName = readable(lineInfo.name)
          if offset and count then
            for slot = offset + 1, offset + count do
              local okI, item = pcall(book.GetSpellBookItemInfo, slot, bank)
              if not okI then
                itemErrors = itemErrors + 1
                if itemErrors == 1 and CUR then CUR["firstItemErr"] = string.sub(tostring(item), 1, 160) end
              elseif type(item) ~= "table" then
                itemNil = itemNil + 1
              else
                itemOK = itemOK + 1
                local itype = numOr(item.itemType)
                if itype ~= futureType then add(spellLineToTable(item, tabName)) end
              end
            end
          end
        end
      end
      if CUR then CUR["items"] = "ok=" .. itemOK .. " nil=" .. itemNil .. " err=" .. itemErrors end
    end
    if #spells == 0 and type(book.GetNumSpellBookItems) == "function" and type(book.GetSpellBookItemInfo) == "function" then
      local n = pnum("GetNumSpellBookItems", book.GetNumSpellBookItems, bank) or 0
      for i = 1, n do
        local item = safe(book.GetSpellBookItemInfo, i, bank)
        if type(item) == "table" and numOr(item.itemType) ~= futureType then
          add(spellLineToTable(item, nil))
        end
      end
    end
  else
    note("C_SpellBook", "MISSING")
  end
  t.spellbook = spells
  local known = {}
  for _, sp in ipairs(spells) do if sp.id then known[sp.id] = sp.name end end
  t.knownSpellIDs = known
end

local function collectTalents(t)
  local out = { tabs = {} }
  if type(GetNumTalentTabs) == "function" then
    local tabs = num(GetNumTalentTabs) or 0
    for tab = 1, tabs do
      local tabName, _, pointsSpent = safe(GetTalentTabInfo, tab)
      local entry = {
        name = readable(tabName),
        pointsSpent = numOr(pointsSpent),
        talents = {},
      }
      local n = num(GetNumTalents, tab) or 0
      for i = 1, n do
        local name, _, _, _, rank, maxRank = safe(GetTalentInfo, tab, i)
        name = readable(name)
        rank, maxRank = plainNumber(rank), plainNumber(maxRank)
        if name and rank and rank > 0 then
          entry.talents[#entry.talents + 1] = { name = name, rank = rank, maxRank = maxRank }
        end
      end
      out.tabs[#out.tabs + 1] = entry
    end
  end
  if type(GetSpecialization) == "function" and type(GetSpecializationInfo) == "function" then
    local specIdx = num(GetSpecialization)
    if specIdx then
      local id, name, _, _, role = safe(GetSpecializationInfo, specIdx)
      name = readable(name)
      if name then
        out.specialization = {
          index = specIdx,
          id = numOr(id),
          name = name,
          role = readable(role),
        }
      end
    end
  end
  if type(C_ClassTalents) == "table" and type(C_Traits) == "table" and type(C_ClassTalents.GetActiveConfigID) == "function" then
    local configID = num(C_ClassTalents.GetActiveConfigID)
    if configID then
      out.configID = configID
      if type(C_Traits.GenerateImportString) == "function" then
        local imp = readable(safe(C_Traits.GenerateImportString, configID))
        if type(imp) == "string" and imp ~= "" then out.loadoutString = imp end
      end
      if type(C_ClassTalents.GetActiveHeroTalentSpec) == "function" then
        out.heroSpecID = num(C_ClassTalents.GetActiveHeroTalentSpec)
      end
      local cfgInfo = type(C_Traits.GetConfigInfo) == "function" and safe(C_Traits.GetConfigInfo, configID) or nil
      if type(cfgInfo) == "table" then
        out.loadoutName = readable(cfgInfo.name)
        if type(cfgInfo.treeIDs) == "table" and type(C_Traits.GetTreeNodes) == "function" and type(C_Traits.GetNodeInfo) == "function" then
          local nodes = {}
          for _, treeID in ipairs(cfgInfo.treeIDs) do
            local treeNodes = safe(C_Traits.GetTreeNodes, treeID)
            if type(treeNodes) == "table" then
              for _, nodeID in ipairs(treeNodes) do
                if #nodes >= 200 then break end
                local nInfo = safe(C_Traits.GetNodeInfo, configID, nodeID)
                local ranks = type(nInfo) == "table" and (plainNumber(nInfo.activeRank) or plainNumber(nInfo.ranksPurchased) or plainNumber(nInfo.currentRank)) or nil
                if ranks and ranks > 0 then
                  local entryID = type(nInfo.activeEntry) == "table" and numOr(nInfo.activeEntry.entryID) or nil
                  local spellID, entryName = nil, nil
                  if entryID and type(C_Traits.GetEntryInfo) == "function" then
                    local eInfo = safe(C_Traits.GetEntryInfo, configID, entryID)
                    local defID = type(eInfo) == "table" and numOr(eInfo.definitionID) or nil
                    if defID and type(C_Traits.GetDefinitionInfo) == "function" then
                      local dInfo = safe(C_Traits.GetDefinitionInfo, defID)
                      if type(dInfo) == "table" then
                        spellID = numOr(dInfo.spellID) or numOr(dInfo.overriddenSpellID)
                        entryName = readable(dInfo.overrideName) or spellNameByID(spellID)
                      end
                    end
                  end
                  nodes[#nodes + 1] = {
                    nodeID = numOr(nodeID),
                    entryID = entryID,
                    spellID = spellID,
                    name = entryName,
                    rank = ranks,
                    maxRanks = numOr(nInfo.maxRanks),
                  }
                end
              end
            end
            if #nodes >= 200 then break end
          end
          if #nodes > 0 then out.nodes = nodes end
        end
      end
    end
  end
  out.unspentPoints = num(UnitCharacterPoints, "player")
  t.talents = out
end

local function collectActions(t)
  local acts = {}
  for slot = 1, 180 do
    local atype, aid, asub = safe(GetActionInfo, slot)
    atype = readable(atype)
    if atype then
      local numId = numOr(aid)
      local text = nonEmptyString(safe(GetActionText, slot))
      local name = nil
      if atype == "spell" and numId then
        name = spellNameByID(numId)
      elseif atype == "item" and numId then
        name = itemNameByID(numId)
      elseif atype == "macro" then
        name = text or (numId and nonEmptyString(safe(GetMacroInfo, numId)) or nil)
      end
      acts[#acts + 1] = {
        slot = slot,
        type = atype,
        name = name,
        id = numId or readable(aid),
        subType = readable(asub),
        text = text,
      }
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
    if type(link) == "string" then
      local cur, max = safe(GetInventoryItemDurability, slot)
      eq[#eq + 1] = {
        slot = slot,
        slotName = SLOT_NAMES[slot],
        name = itemNameFromLink(link),
        quality = itemQualityFromLink(link),
        link = link,
        itemID = itemIdFromLink(link),
        itemLevel = itemLevelFromLink(link),
        durability = numOr(cur),
        durabilityMax = numOr(max),
      }
    end
  end
  t.equipment = eq
end

local function scanContainer(bagID, out)
  local numSlots = containerNumSlots(bagID)
  if CUR then CUR["bag" .. bagID] = short(numSlots) end
  if type(numSlots) ~= "number" or numSlots == 0 then return end
  for slot = 1, numSlots do
    local link, count
    if type(C_Container) == "table" and (C_Container.GetContainerItemLink or C_Container.GetContainerItemInfo) then
      local info = safe(C_Container.GetContainerItemInfo, bagID, slot)
      link = readable(safe(C_Container.GetContainerItemLink, bagID, slot)) or (type(info) == "table" and readable(info.hyperlink)) or nil
      if type(info) == "table" then count = numOr(info.stackCount) end
      if CUR and bagID == 0 and slot == 1 then
        CUR["bag0slot1"] = type(info) == "table" and ("info:" .. short(info.hyperlink)) or short(info)
      end
    else
      local _, cnt, _, _, _, _, infoLink = safe(GetContainerItemInfo, bagID, slot)
      link = readable(safe(GetContainerItemLink, bagID, slot)) or readable(infoLink)
      count = numOr(cnt)
    end
    if type(link) == "string" then
      out[#out + 1] = {
        bag = bagID,
        slot = slot,
        name = itemNameFromLink(link),
        quality = itemQualityFromLink(link),
        link = link,
        itemID = itemIdFromLink(link),
        count = count or 1,
      }
    end
  end
end

local function bagInventorySlot(bagID)
  if type(C_Container) == "table" and type(C_Container.ContainerIDToInventoryID) == "function" then
    local v = num(C_Container.ContainerIDToInventoryID, bagID)
    if v then return v, "C_Container" end
  end
  if type(ContainerIDToInventoryID) == "function" then
    local v = num(ContainerIDToInventoryID, bagID)
    if v then return v, "global" end
  end
  return 20 + (bagID - 1), "fallback"
end

local function collectBags(t)
  local items = {}
  for _, bagID in ipairs({ 0, 1, 2, 3, 4, 5 }) do scanContainer(bagID, items) end
  t.inventory = items

  if bankOpen then
    local bankItems, seenBankBags = {}, {}
    local enumBags = type(Enum) == "table" and type(Enum.BagIndex) == "table" and Enum.BagIndex or nil
    local bankBagIDs = { -1, 6, 7, 8, 9, 10, 11 }
    if enumBags then
      local i = 1
      while i <= 20 and enumBags["CharacterBankTab_" .. i] ~= nil do
        local tabID = numOr(enumBags["CharacterBankTab_" .. i])
        if tabID then bankBagIDs[#bankBagIDs + 1] = tabID end
        i = i + 1
      end
    end
    for _, bagID in ipairs(bankBagIDs) do
      if not seenBankBags[bagID] then
        seenBankBags[bagID] = true
        scanContainer(bagID, bankItems)
      end
    end
    t.bank = bankItems
    t.bankCaptured = true
    t.bankCapturedAt = time()

    local reagentID = (enumBags and numOr(enumBags.Reagentbank)) or -3
    local rSlots = containerNumSlots(reagentID)
    if rSlots and rSlots > 0 then
      local rItems = {}
      scanContainer(reagentID, rItems)
      t.reagentBank = rItems
      t.reagentBankCaptured = true
      t.reagentBankCapturedAt = time()
    else
      t.reagentBankCaptured = false
    end

    local warbandIDs = {}
    if enumBags then
      local i = 1
      while i <= 20 and enumBags["AccountBankTab_" .. i] ~= nil do
        local tabID = numOr(enumBags["AccountBankTab_" .. i])
        if tabID then
          local wSlots = containerNumSlots(tabID)
          if wSlots and wSlots > 0 then warbandIDs[#warbandIDs + 1] = tabID end
        end
        i = i + 1
      end
    end
    if #warbandIDs > 0 then
      local wItems = {}
      for _, bagID in ipairs(warbandIDs) do scanContainer(bagID, wItems) end
      t.warbandBank = wItems
      t.warbandBankCaptured = true
      t.warbandBankCapturedAt = time()
    else
      t.warbandBankCaptured = false
    end
  else
    t.bankCaptured = false
    t.reagentBankCaptured = false
    t.warbandBankCaptured = false
  end

  local bags, bySlot = {}, {}
  local found = 0
  for bagID = 1, 5 do
    local inv, source = bagInventorySlot(bagID)
    local link = inv and readable(safe(GetInventoryItemLink, "player", inv)) or nil
    if type(link) == "string" then
      found = found + 1
      local entry = {
        bagID = bagID,
        invSlot = inv,
        name = itemNameFromLink(link),
        link = link,
        itemID = itemIdFromLink(link),
        mapSource = source,
      }
      bags[#bags + 1] = entry
      bySlot[inv] = link
      note("bag" .. bagID, inv, short(link))
    else
      note("bag" .. bagID, inv, source, "no link")
    end
  end
  t.equippedBags = bags
  t.equippedBagsBySlot = bySlot
  t.equippedBagCount = found
  note("equipped", found)
end

local function collectQuests(t)
  local quests = {}
  if type(C_QuestLog) == "table" and type(C_QuestLog.GetNumQuestLogEntries) == "function" then
    local n = num(C_QuestLog.GetNumQuestLogEntries) or 0
    for i = 1, n do
      local info = safe(C_QuestLog.GetInfo, i)
      if type(info) == "table" and not readable(info.isHeader) then
        local title = readable(info.title)
        local isComplete = readable(info.isComplete)
        if title then
          local qid = numOr(info.questID)
          local failed = qid and type(C_QuestLog.IsFailed) == "function" and readable(safe(C_QuestLog.IsFailed, qid)) == true
          quests[#quests + 1] = {
            title = title,
            id = qid,
            level = numOr(info.level),
            complete = isComplete == 1 or isComplete == true,
            failed = failed or nil,
            frequency = numOr(info.frequency),
            isBounty = readable(info.isBounty) and true or nil,
          }
        end
      end
    end
    note("GetNumQuestLogEntries", n, #quests)
  elseif type(GetNumQuestLogEntries) == "function" then
    local n = num(GetNumQuestLogEntries) or 0
    for i = 1, n do
      local title, level, _, isHeader, _, isComplete, _, questID = safe(GetQuestLogTitle, i)
      title = readable(title)
      if title and not readable(isHeader) then
        isComplete = readable(isComplete)
        quests[#quests + 1] = {
          title = title,
          id = numOr(questID),
          level = numOr(level),
          complete = isComplete == 1 or isComplete == true,
          failed = (isComplete == -1) or nil,
        }
      end
    end
    note("GetNumQuestLogEntries", n, #quests)
  else
    note("C_QuestLog", "MISSING")
  end
  t.questLog = quests

  local done, doneSource
  if type(C_QuestLog) == "table" and type(C_QuestLog.GetAllCompletedQuestIDs) == "function" then
    local ok, ids = pcall(C_QuestLog.GetAllCompletedQuestIDs)
    if ok and type(ids) == "table" then done, doneSource = ids, "C_QuestLog.GetAllCompletedQuestIDs" end
  end
  if not done and type(GetQuestsCompleted) == "function" then
    local ids = safe(GetQuestsCompleted)
    if type(ids) == "table" then done, doneSource = ids, "GetQuestsCompleted" end
  end
  if type(done) == "table" then
    local out, total, cap = {}, 0, 4000
    for _, id in ipairs(done) do
      total = total + 1
      local qid = numOr(id)
      if qid and #out < cap then out[#out + 1] = qid end
    end
    if total == 0 then
      for id in pairs(done) do
        total = total + 1
        local qid = numOr(id)
        if qid and #out < cap then out[#out + 1] = qid end
      end
    end
    table.sort(out, function(a, b)
      if type(a) == "number" and type(b) == "number" then return a < b end
      return tostring(a) < tostring(b)
    end)
    t.questsCompleted = out
    t.questsCompletedCount = total
    t.questsCompletedTruncated = total > #out
    t.questsCompletedSource = doneSource
    note("completed", doneSource, total, #out)
  else
    note("completed", "MISSING")
  end
end

local function collectReputations(t)
  local reps = {}
  if type(GetNumFactions) == "function" then
    local n = pnum("GetNumFactions", GetNumFactions) or 0
    for i = 1, n do
      local name, _, standing, barMin, barMax, barValue, _, _, isHeader = safe(GetFactionInfo, i)
      name = readable(name)
      if name then
        local st = numOr(standing)
        reps[#reps + 1] = {
          name = name, standing = st, standingName = st and STANDING_NAMES[st] or nil,
          value = numOr(barValue), min = numOr(barMin), max = numOr(barMax),
          isHeader = readable(isHeader) and true or false,
        }
      end
    end
  end
  local R = C_Reputation
  if #reps == 0 and type(R) == "table" and type(R.GetNumFactions) == "function" and type(R.GetFactionDataByIndex) == "function" then
    local n = pnum("C_Reputation.GetNumFactions", R.GetNumFactions) or 0
    for i = 1, n do
      local d = safe(R.GetFactionDataByIndex, i)
      if type(d) == "table" and readable(d.name) then
        local st = numOr(d.reaction)
        reps[#reps + 1] = {
          name = readable(d.name), standing = st, standingName = st and STANDING_NAMES[st] or nil,
          value = numOr(d.currentStanding), min = numOr(d.currentReactionThreshold),
          max = numOr(d.nextReactionThreshold), factionID = numOr(d.factionID),
          isHeader = readable(d.isHeader) and true or false,
        }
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
  if type(C_CurrencyInfo) == "table" and type(C_CurrencyInfo.GetCurrencyListSize) == "function" then
    local n = pnum("GetCurrencyListSize", C_CurrencyInfo.GetCurrencyListSize) or 0
    for i = 1, n do
      local info = safe(C_CurrencyInfo.GetCurrencyListInfo, i)
      if type(info) == "table" and not readable(info.isHeader) then
        local name = readable(info.name)
        if name then
          cur[#cur + 1] = {
            name = name, quantity = numOr(info.quantity),
            maxQuantity = numOr(info.maxQuantity), id = numOr(info.currencyID),
          }
        end
      end
    end
  elseif type(GetCurrencyListSize) == "function" then
    local n = pnum("GetCurrencyListSize", GetCurrencyListSize) or 0
    for i = 1, n do
      local name, isHeader, _, quantity = safe(GetCurrencyListInfo, i)
      name = readable(name)
      if name and not readable(isHeader) then
        cur[#cur + 1] = { name = name, quantity = numOr(quantity) }
      end
    end
  else
    note("C_CurrencyInfo", "MISSING")
  end
  t.currencies = cur
end

local function collectBuffs(t)
  local now = num(GetTime)
  local function auras(filter)
    local out = {}
    if type(C_UnitAuras) == "table" and type(C_UnitAuras.GetAuraDataByIndex) == "function" then
      for i = 1, 40 do
        local ok, d = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, filter)
        if i == 1 and CUR then CUR["GetAuraDataByIndex" .. filter] = ok and short(d) or ("ERR:" .. tostring(d)) end
        if not ok or type(d) ~= "table" then break end
        local name = readable(d.name)
        if name then
          local exp = numOr(d.expirationTime)
          local remaining = nil
          if exp and exp > 0 and now then remaining = math.floor(exp - now) end
          out[#out + 1] = {
            name = name, id = numOr(d.spellId), count = numOr(d.applications),
            duration = numOr(d.duration), remainingSec = remaining,
          }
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
      expiration = numOr(expiration)
      local remaining = nil
      if expiration and expiration > 0 and now then remaining = math.floor(expiration - now) end
      out[#out + 1] = { name = name, count = numOr(count), duration = numOr(duration), remainingSec = remaining }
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
    na, nc = numOr(na), numOr(nc)
    t.macroCounts = { account = na, character = nc }
    local function grab(fromIdx, toIdx)
      for i = fromIdx, toIdx do
        local name, _, body = safe(GetMacroInfo, i)
        name = readable(name)
        if name then list[#list + 1] = { index = i, name = name, body = readable(body) } end
      end
    end
    if na and na > 0 then grab(1, na) end
    -- Character macros start after the account slots (120 on modern clients, 36 on old ones).
    local accountSlots = (type(_G) == "table" and plainNumber(_G.MAX_ACCOUNT_MACROS)) or 120
    if nc and nc > 0 then grab(accountSlots + 1, accountSlots + nc) end
  end
  t.macros = list
end

local function collectCollections(t)
  local col = {}
  local MJ = C_MountJournal
  if type(MJ) == "table" and type(MJ.GetMountIDs) == "function" and type(MJ.GetMountInfoByID) == "function" then
    -- Owned mounts regardless of the Mount Journal's search box / filters.
    local ids = safe(MJ.GetMountIDs)
    if type(ids) == "table" then
      local names, n = {}, 0
      for _, id in ipairs(ids) do
        local name, _, _, _, _, _, _, _, _, _, isCollected = safe(MJ.GetMountInfoByID, id)
        if readable(isCollected) == true then
          n = n + 1
          name = nonEmptyString(name)
          if name then names[#names + 1] = name end
        end
      end
      col.mountCount = n
      if n > 0 and n <= 400 then
        table.sort(names)
        col.mounts = names
      end
    end
  elseif type(MJ) == "table" and type(MJ.GetNumDisplayedMounts) == "function" then
    local n = num(MJ.GetNumDisplayedMounts)
    col.mountCount = n
    if n and n > 0 and n <= 400 then
      local names = {}
      for i = 1, n do
        local name = readable(safe(MJ.GetDisplayedMountInfo, i))
        if name then names[#names + 1] = name end
      end
      col.mounts = names
    end
  end
  if type(GetTotalAchievementPoints) == "function" then
    col.achievementPoints = num(GetTotalAchievementPoints)
  end
  t.collections = col
end

local PVP_BRACKET_NAMES = {
  [1] = "2v2", [2] = "3v3", [3] = "5v5", [4] = "RBG",
  [7] = "Solo Shuffle", [9] = "Battleground Blitz",
}

local function vaultTypeName(tval)
  if not tval then return nil end
  if type(Enum) == "table" and type(Enum.WeeklyRewardChestThresholdType) == "table" then
    for k, v in pairs(Enum.WeeklyRewardChestThresholdType) do
      if v == tval then return k end
    end
  end
  local fallback = { [1] = "Activities", [2] = "RankedPvP", [3] = "Raid", [6] = "World" }
  return fallback[tval]
end

local function collectPvP(t)
  local pvp = {}
  if type(GetPVPLifetimeStats) == "function" then
    local hk, dk, highRank = safe(GetPVPLifetimeStats)
    pvp.honorableKills = numOr(hk)
    pvp.dishonorableKills = numOr(dk)
    pvp.highestRank = numOr(highRank)
  end
  if type(GetPVPSessionStats) == "function" then
    local sHK, sDK = safe(GetPVPSessionStats)
    pvp.sessionHK = numOr(sHK)
    pvp.sessionDK = numOr(sDK)
  end
  if type(GetPVPYesterdayStats) == "function" then
    local yHK, yDK, yContrib = safe(GetPVPYesterdayStats)
    pvp.yesterdayHK = numOr(yHK)
    pvp.yesterdayDK = numOr(yDK)
    pvp.yesterdayContribution = numOr(yContrib)
  end
  if type(UnitPVPRank) == "function" then
    local rank = num(UnitPVPRank, "player")
    if rank and rank > 0 and type(GetPVPRankInfo) == "function" then
      local rName, rNum = safe(GetPVPRankInfo, rank)
      pvp.rankName = readable(rName)
      pvp.rankNumber = numOr(rNum)
    end
  end
  pvp.rankProgress = num(GetPVPRankProgress)
  pvp.honorLevel = num(UnitHonorLevel, "player")
  pvp.honor = num(UnitHonor, "player")
  pvp.honorMax = num(UnitHonorMax, "player")

  if type(GetPersonalRatedInfo) == "function" then
    local brackets = {}
    for _, bracket in ipairs({ 1, 2, 3, 4, 7, 9 }) do
      local rating, seasonBest, weeklyBest, seasonPlayed, seasonWon, weeklyPlayed, weeklyWon = safe(GetPersonalRatedInfo, bracket)
      local rNum, spNum = numOr(rating), numOr(seasonPlayed)
      if (rNum and rNum > 0) or (spNum and spNum > 0) then
        brackets[#brackets + 1] = {
          bracket = bracket,
          bracketName = PVP_BRACKET_NAMES[bracket],
          rating = rNum,
          seasonBest = numOr(seasonBest),
          weeklyBest = numOr(weeklyBest),
          seasonPlayed = spNum,
          seasonWon = numOr(seasonWon),
          weeklyPlayed = numOr(weeklyPlayed),
          weeklyWon = numOr(weeklyWon),
        }
      end
    end
    if #brackets > 0 then pvp.ratedBrackets = brackets end
  end

  t.pvp = next(pvp) ~= nil and pvp or nil
end

local function collectEndgame(t)
  local eg = {}
  if type(GetNumSavedInstances) == "function" and type(GetSavedInstanceInfo) == "function" then
    local n = num(GetNumSavedInstances) or 0
    local lockouts = {}
    for i = 1, n do
      local name, id, reset, diff, locked, extended, _, isRaid, maxPlayers, diffName, numEnc, encProg = safe(GetSavedInstanceInfo, i)
      name = readable(name)
      local resetSec = numOr(reset)
      local isLocked = readable(locked) and true or false
      local isExt = readable(extended) and true or false
      if name and (isLocked or isExt or (resetSec and resetSec > 0)) then
        lockouts[#lockouts + 1] = {
          name = name,
          id = numOr(id),
          resetSec = resetSec,
          difficulty = numOr(diff),
          difficultyName = nonEmptyString(diffName),
          locked = isLocked,
          extended = isExt,
          isRaid = readable(isRaid) and true or false,
          maxPlayers = numOr(maxPlayers),
          numEncounters = numOr(numEnc),
          encounterProgress = numOr(encProg),
        }
      end
    end
    if #lockouts > 0 then eg.lockouts = lockouts end
  end

  if type(GetNumSavedWorldBosses) == "function" and type(GetSavedWorldBossInfo) == "function" then
    local n = num(GetNumSavedWorldBosses) or 0
    local bosses = {}
    for i = 1, n do
      local name, id, reset = safe(GetSavedWorldBossInfo, i)
      name = readable(name)
      if name then
        bosses[#bosses + 1] = { name = name, id = numOr(id), resetSec = numOr(reset) }
      end
    end
    if #bosses > 0 then eg.worldBosses = bosses end
  end

  do
    local mp = {}
    if type(C_ChallengeMode) == "table" then
      mp.overallScore = num(C_ChallengeMode.GetOverallDungeonScore)
    end
    if type(C_MythicPlus) == "table" then
      local mapID = num(C_MythicPlus.GetOwnedKeystoneChallengeMapID) or num(C_MythicPlus.GetOwnedKeystoneMapID)
      local level = num(C_MythicPlus.GetOwnedKeystoneLevel)
      if mapID or level then
        local kName = nil
        if mapID and type(C_ChallengeMode) == "table" and type(C_ChallengeMode.GetMapUIInfo) == "function" then
          kName = readable(safe(C_ChallengeMode.GetMapUIInfo, mapID))
        end
        mp.keystone = { mapID = mapID, name = kName, level = level }
      end
      if type(C_MythicPlus.GetRunHistory) == "function" then
        local runs = safe(C_MythicPlus.GetRunHistory, false, true)
        if type(runs) == "table" then mp.weeklyRuns = #runs end
      end
    end
    local hasMP = (mp.overallScore and mp.overallScore > 0) or mp.keystone ~= nil
      or (mp.weeklyRuns and mp.weeklyRuns > 0)
    if hasMP then eg.mythicPlus = mp end
  end

  if type(C_WeeklyRewards) == "table" then
    local gv = {}
    gv.hasAvailableRewards = readable(safe(C_WeeklyRewards.HasAvailableRewards))
    if type(C_WeeklyRewards.GetActivities) == "function" then
      local raw = safe(C_WeeklyRewards.GetActivities)
      if type(raw) == "table" and #raw > 0 then
        local acts = {}
        for _, a in ipairs(raw) do
          if type(a) == "table" then
            local actType = numOr(a.type)
            acts[#acts + 1] = {
              type = actType,
              typeName = vaultTypeName(actType),
              index = numOr(a.index),
              threshold = numOr(a.threshold),
              progress = numOr(a.progress),
              level = numOr(a.level),
            }
          end
        end
        if #acts > 0 then gv.activities = acts end
      end
    end
    if gv.activities or gv.hasAvailableRewards == true then eg.greatVault = gv end
  end

  t.endgame = next(eg) ~= nil and eg or nil
end

local function collectPet(t)
  if not readable(safe(UnitExists, "pet")) then
    t.pet = nil
    return
  end
  local pet = {}
  pet.name = readable(safe(UnitName, "pet"))
  pet.family = readable(safe(UnitCreatureFamily, "pet"))
  pet.creatureType = readable(safe(UnitCreatureType, "pet"))
  pet.level = num(UnitLevel, "pet")
  pet.health = num(UnitHealth, "pet")
  pet.healthMax = num(UnitHealthMax, "pet")
  pet.power = num(UnitPower, "pet")
  pet.powerMax = num(UnitPowerMax, "pet")
  if type(GetPetExperience) == "function" then
    local curXP, nextXP = safe(GetPetExperience)
    pet.xp = numOr(curXP)
    pet.xpMax = numOr(nextXP)
  end
  if type(GetPetHappiness) == "function" then
    local hap, dmgPct, loyaltyRate = safe(GetPetHappiness)
    pet.happiness = numOr(hap)
    pet.damagePct = numOr(dmgPct)
    pet.loyaltyRate = numOr(loyaltyRate)
  end
  if type(GetPetLoyalty) == "function" then
    pet.loyalty = readable(safe(GetPetLoyalty))
  end
  pet.attackPower, pet.attackPowerParts = collectPowerParts(UnitAttackPower, "pet", "petAttackPower")
  do
    local _, armor = safe(UnitArmor, "pet")
    pet.armor = numOr(armor)
  end
  t.pet = next(pet) ~= nil and pet or nil
end

local function collectProbe(t)
  local T = C_TradeSkillUI
  local C = C_Container
  local Q = C_QuestLog
  local S = C_SkillInfo
  local B = C_SpellBook
  local I = C_CurrencyInfo
  local TM = C_Timer
  t.apiProbe = {
    C_Container = type(C) == "table",
    ["C_Container.ContainerIDToInventoryID"] = type(C) == "table" and type(C.ContainerIDToInventoryID) == "function",
    ["C_Container.GetContainerNumSlots"] = type(C) == "table" and type(C.GetContainerNumSlots) == "function",
    ["C_Container.GetContainerItemInfo"] = type(C) == "table" and type(C.GetContainerItemInfo) == "function",
    C_QuestLog = type(Q) == "table",
    ["C_QuestLog.GetAllCompletedQuestIDs"] = type(Q) == "table" and type(Q.GetAllCompletedQuestIDs) == "function",
    C_Map = type(C_Map) == "table",
    C_TradeSkillUI = type(T) == "table",
    ["C_TradeSkillUI.GetAllRecipeIDs"] = type(T) == "table" and type(T.GetAllRecipeIDs) == "function",
    ["C_TradeSkillUI.GetRecipeInfo"] = type(T) == "table" and type(T.GetRecipeInfo) == "function",
    ["C_TradeSkillUI.GetBaseProfessionInfo"] = type(T) == "table" and type(T.GetBaseProfessionInfo) == "function",
    C_SkillInfo = type(S) == "table",
    ["C_SkillInfo.GetNumSkillLines"] = type(S) == "table" and type(S.GetNumSkillLines) == "function",
    ["C_SkillInfo.GetSkillLineInfo"] = type(S) == "table" and type(S.GetSkillLineInfo) == "function",
    ["C_SkillInfo.ExpandSkillHeader"] = type(S) == "table" and type(S.ExpandSkillHeader) == "function",
    C_SpellBook = type(B) == "table",
    ["C_SpellBook.GetNumSpellBookItems"] = type(B) == "table" and type(B.GetNumSpellBookItems) == "function",
    ["C_SpellBook.GetNumSpellBookSkillLines"] = type(B) == "table" and type(B.GetNumSpellBookSkillLines) == "function",
    ["C_SpellBook.GetSpellBookSkillLineInfo"] = type(B) == "table" and type(B.GetSpellBookSkillLineInfo) == "function",
    ["C_SpellBook.GetSpellBookItemInfo"] = type(B) == "table" and type(B.GetSpellBookItemInfo) == "function",
    C_CurrencyInfo = type(I) == "table",
    ["C_CurrencyInfo.GetCurrencyListSize"] = type(I) == "table" and type(I.GetCurrencyListSize) == "function",
    C_UnitAuras = type(C_UnitAuras) == "table",
    C_Reputation = type(C_Reputation) == "table",
    C_Timer = type(TM) == "table",
    ["C_Timer.After"] = type(TM) == "table" and type(TM.After) == "function",
    ["C_Timer.NewTicker"] = type(TM) == "table" and type(TM.NewTicker) == "function",
    GetProfessions = type(GetProfessions) == "function",
    GetProfessionInfo = type(GetProfessionInfo) == "function",
    GetNumSkillLines = type(GetNumSkillLines) == "function",
    GetQuestsCompleted = type(GetQuestsCompleted) == "function",
    GetInventoryItemLink = type(GetInventoryItemLink) == "function",
    ContainerIDToInventoryID = type(ContainerIDToInventoryID) == "function",
    GetNumSpellTabs = type(GetNumSpellTabs) == "function",
    GetNumTalentTabs = type(GetNumTalentTabs) == "function",
    GetTalentInfo = type(GetTalentInfo) == "function",
    GetSpecialization = type(GetSpecialization) == "function",
    GetAverageItemLevel = type(GetAverageItemLevel) == "function",
    GetMasteryEffect = type(GetMasteryEffect) == "function",
    GetHaste = type(GetHaste) == "function",
    GetLifesteal = type(GetLifesteal) == "function",
    GetAvoidance = type(GetAvoidance) == "function",
    GetSpeed = type(GetSpeed) == "function",
    UnitResistance = type(UnitResistance) == "function",
    UnitDefense = type(UnitDefense) == "function",
    GetPVPLifetimeStats = type(GetPVPLifetimeStats) == "function",
    GetNumSavedInstances = type(GetNumSavedInstances) == "function",
    C_ClassTalents = type(C_ClassTalents) == "table",
    C_Traits = type(C_Traits) == "table",
    C_ChallengeMode = type(C_ChallengeMode) == "table",
    C_MythicPlus = type(C_MythicPlus) == "table",
    C_WeeklyRewards = type(C_WeeklyRewards) == "table",
    C_Item = type(C_Item) == "table",
    C_Spell = type(C_Spell) == "table",
    UnitAura = type(UnitAura) == "function",
    UnitAttackPower = type(UnitAttackPower) == "function",
    issecretvalue = type(issecretvalue) == "function",
    ["Enum.SpellBookSpellBank"] = type(Enum) == "table" and type(Enum.SpellBookSpellBank) == "table",
  }
  local ver, build, bdate, iface = safe(GetBuildInfo)
  t.client = {
    version = readable(ver),
    build = readable(build),
    buildDate = readable(bdate),
    interface = numOr(iface) or readable(iface),
  }
  t.timePlayedRequestedAt = DB.debug.lastTimePlayedRequestAt
end

-- --------------------------------------------------------------------------- --
-- Recipes: opportunistic capture (available while a profession window is open)
-- --------------------------------------------------------------------------- --
local function currentProfession()
  local T = C_TradeSkillUI
  local diag = {}
  if type(T) == "table" then
    if type(T.GetBaseProfessionInfo) == "function" then
      local info = safe(T.GetBaseProfessionInfo)
      if type(info) == "table" then
        diag.base = true
        local name = nonEmptyString(info.professionName) or nonEmptyString(info.name) or nonEmptyString(info.displayName)
        local id = numOr(info.professionID) or numOr(info.skillLineID) or numOr(info.skillLine)
        if id and id <= 0 then id = nil end
        if name or id then return name, id, diag end
      else
        diag.base = "nil"
      end
    end
    if type(T.GetProfessionByInventorySlot) == "function" then
      local p = num(T.GetProfessionByInventorySlot, 0)
      if p and p > 0 then return nil, p, diag end
    end
  end
  if type(GetTradeSkillLine) == "function" then
    local line = nonEmptyString(safe(GetTradeSkillLine))
    if line then diag.classic = true; return line, nil, diag end
  end
  return nil, nil, diag
end

local function saveProfessionRecipes(key, entry)
  local ck = charKey()
  DB.recipesByChar[ck] = DB.recipesByChar[ck] or {}
  DB.recipesByChar[ck][key] = entry
end

local function captureRecipes(reason)
  syncDB()
  local result = { at = time(), atText = date("%Y-%m-%d %H:%M:%S"), reason = reason, ok = false, count = 0 }
  local ok, err = pcall(function()
    local T = C_TradeSkillUI
    local line, lineID = currentProfession()
    local ids
    if type(T) == "table" and type(T.GetAllRecipeIDs) == "function" then
      local got = safe(T.GetAllRecipeIDs)
      if type(got) == "table" then ids = got end
    end
    if type(ids) == "table" then
      if not line and not lineID then return end
      local list = {}
      local total = #ids
      for _, rid in ipairs(ids) do
        local info = type(T.GetRecipeInfo) == "function" and safe(T.GetRecipeInfo, rid) or nil
        if type(info) == "table" and readable(info.learned) == true then
          list[#list + 1] = {
            id = numOr(info.recipeID) or numOr(rid),
            name = nonEmptyString(info.name),
          }
        end
      end
      local key = line or ("skillLine:" .. tostring(lineID))
      saveProfessionRecipes(key, {
        capturedAt = result.at,
        capturedAtText = result.atText,
        skillLineID = lineID,
        api = "C_TradeSkillUI.GetAllRecipeIDs",
        learnedCount = #list,
        totalAvailable = total,
        recipes = list,
      })
      result.ok = true
      result.count = #list
      result.totalAvailable = total
      result.profession = key
    elseif type(GetNumTradeSkills) == "function" and type(GetTradeSkillInfo) == "function" then
      local n = num(GetNumTradeSkills) or 0
      local list = {}
      for i = 1, n do
        local name, stype = safe(GetTradeSkillInfo, i)
        name, stype = nonEmptyString(name), nonEmptyString(stype)
        if name and stype ~= "header" then list[#list + 1] = { name = name } end
      end
      if line then
        saveProfessionRecipes(line, {
          capturedAt = result.at,
          capturedAtText = result.atText,
          api = "GetTradeSkillInfo",
          learnedCount = #list,
          totalAvailable = #list,
          recipes = list,
        })
        result.ok = true
        result.count = #list
        result.totalAvailable = #list
        result.profession = line
      end
    end
  end)
  result.error = (not ok) and string.sub(tostring(err), 1, 200) or nil
  DB.debug.recipeCaptures = DB.debug.recipeCaptures or {}
  local cap = DB.debug.recipeCaptures
  cap[#cap + 1] = result
  while #cap > 10 do table.remove(cap, 1) end
  DB.debug.lastRecipeCapture = result
  return result
end

local function scheduleRecipeCapture(reason)
  if recipeTimerArmed then return end
  recipeTimerArmed = true
  local function run()
    pcall(captureRecipes, reason)
    recipeTimerArmed = false
  end
  if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
    pcall(C_Timer.After, 1, run)
    pcall(C_Timer.After, 3, function() pcall(captureRecipes, reason .. "-late") end)
  else
    run()
  end
end

-- --------------------------------------------------------------------------- --
-- Keep-last-good merge
-- --------------------------------------------------------------------------- --
local KEEP_SECTIONS = {
  "spellbook", "knownSpellIDs", "spellbookLines", "skills", "inventory", "equipment",
  "equippedBags", "equippedBagsBySlot", "equippedBagCount", "reputations", "talents",
  "actionBars", "buffs", "debuffs", "questLog", "questsCompleted", "currencies",
  "collections", "macros", "pvp", "endgame", "pet",
}
-- Sections whose complete emptiness is implausible mid-session.
local CORE_SECTIONS = {
  spellbook = true, knownSpellIDs = true, skills = true, inventory = true,
  equipment = true, equippedBags = true, equippedBagsBySlot = true,
  reputations = true, talents = true,
}
local MAP_SECTIONS = {
  knownSpellIDs = true,
  equippedBagsBySlot = true,
}
local NUMBER_SCALARS = { "level", "xp", "xpMax", "money", "restedXP" }
local STRING_SCALARS = { "name", "firstName", "surname", "realm", "class", "classFile", "race", "faction", "bindLocation" }

local function sectionHasData(sec, v)
  if sec == "talents" then
    if type(v) ~= "table" then return false end
    local hasTabs = type(v.tabs) == "table" and #v.tabs > 0
    local hasSpec = type(v.specialization) == "table" and v.specialization.name ~= nil
    local hasLoadout = type(v.loadoutString) == "string" and v.loadoutString ~= ""
    local hasNodes = type(v.nodes) == "table" and #v.nodes > 0
    return hasTabs or hasSpec or hasLoadout or hasNodes
  end
  return hasData(v)
end

local function sectionSize(sec, v)
  if type(v) ~= "table" then return 0 end
  if sec == "talents" then
    if type(v.tabs) == "table" and #v.tabs > 0 then return #v.tabs end
    if type(v.nodes) == "table" and #v.nodes > 0 then return #v.nodes end
    if type(v.specialization) == "table" and v.specialization.name ~= nil then return 1 end
    if type(v.loadoutString) == "string" and v.loadoutString ~= "" then return 1 end
    return 0
  end
  if MAP_SECTIONS[sec] then
    return countEntries(v)
  end
  return #v
end

local function mergeKeepLastGood(t, prev, degraded)
  local kept, keptScalars, keptFields = {}, {}, {}
  if type(prev) ~= "table" then return kept, keptScalars, keptFields end

  for _, sec in ipairs(KEEP_SECTIONS) do
    local nv, pv = t[sec], prev[sec]
    if type(nv) == "table" or type(pv) == "table" then
      if degraded then
        if not sectionHasData(sec, nv) and sectionHasData(sec, pv) then
          t[sec] = pv
          kept[#kept + 1] = sec
        elseif CORE_SECTIONS[sec] and type(nv) == "table" and type(pv) == "table" then
          local nl, pl = sectionSize(sec, nv), sectionSize(sec, pv)
          if pl >= 4 and nl < pl * 0.5 then
            t[sec] = pv
            kept[#kept + 1] = sec
          end
        end
      elseif CORE_SECTIONS[sec] and not sectionHasData(sec, nv) and sectionSize(sec, pv) >= 1 and (sec == "talents" or countEntries(pv) >= 3) then
        -- Live session but an implausibly empty core section (partial read).
        t[sec] = pv
        kept[#kept + 1] = sec
      end
    elseif degraded then
      local nvNum, pvNum = plainNumber(nv), plainNumber(pv)
      if nv == nil and pv ~= nil and not isSecret(pv) then
        t[sec] = pv
        kept[#kept + 1] = sec
      elseif nvNum == 0 and pvNum and pvNum > 0 then
        t[sec] = pvNum
        kept[#kept + 1] = sec
      end
    end
  end

  -- Keep derived metadata consistent with whichever section survived.
  for _, sec in ipairs(kept) do
    if sec == "questsCompleted" then
      t.questsCompletedCount = plainNumber(prev.questsCompletedCount) or (type(t.questsCompleted) == "table" and #t.questsCompleted or 0)
      t.questsCompletedTruncated = prev.questsCompletedTruncated
      t.questsCompletedSource = readable(prev.questsCompletedSource)
      break
    end
  end
  if type(t.equippedBags) == "table" then
    t.equippedBagCount = #t.equippedBags
  end

  -- Preserve the most recent bank snapshots across collects when the bank is closed
  -- without marking the snapshot partial.
  if not bankOpen then
    if t.bank == nil and type(prev.bank) == "table" then
      t.bank = prev.bank
      t.bankCapturedAt = plainNumber(prev.bankCapturedAt)
    end
    if t.reagentBank == nil and type(prev.reagentBank) == "table" then
      t.reagentBank = prev.reagentBank
      t.reagentBankCapturedAt = plainNumber(prev.reagentBankCapturedAt)
    end
    if t.warbandBank == nil and type(prev.warbandBank) == "table" then
      t.warbandBank = prev.warbandBank
      t.warbandBankCapturedAt = plainNumber(prev.warbandBankCapturedAt)
    end
  end

  local c, pc = t.character, prev.character
  if type(c) == "table" and type(pc) == "table" then
    for _, f in ipairs(NUMBER_SCALARS) do
      local nv, pv = plainNumber(c[f]), plainNumber(pc[f])
      local missing = (nv == nil) or (degraded and nv == 0)
      if pv and pv > 0 and missing then
        c[f] = pv
        keptFields[#keptFields + 1] = "character." .. f
      end
    end
    for _, f in ipairs(STRING_SCALARS) do
      local nv, pv = readable(c[f]), readable(pc[f])
      if type(nv) ~= "string" and type(pv) == "string" then
        c[f] = pv
        keptFields[#keptFields + 1] = "character." .. f
      end
    end
    if c.playtime == nil and type(pc.playtime) == "table" then
      c.playtime = pc.playtime
    end
  end

  local s, ps = t.stats, prev.stats
  if type(s) == "table" and type(ps) == "table" then
    for k, pv in pairs(ps) do
      local nv = s[k]
      local pvNum = plainNumber(pv)
      local nvNum = plainNumber(nv)
      local missing = (nvNum == nil) or (degraded and nvNum == 0)
      local tableMissing = (type(nv) ~= "table") or next(nv) == nil
      if pvNum and pvNum > 0 and missing then
        s[k] = pvNum
        keptScalars[#keptScalars + 1] = "stats." .. tostring(k)
      elseif type(pv) == "table" and next(pv) ~= nil and (tableMissing and (degraded or (nv == nil and k ~= "combatRatings" and k ~= "secondaryPowers"))) then
        s[k] = pv
        keptScalars[#keptScalars + 1] = "stats." .. tostring(k)
      end
    end
    local psMax, sMax = plainNumber(ps.healthMax), plainNumber(s.healthMax)
    if psMax and psMax > 0 and (sMax == nil or sMax == 0) then
      kept[#kept + 1] = "stats"
    end
  end

  -- Merge zone strings first, then only preserve map/coordinates if degraded or same zone.
  local l, pl = t.location, prev.location
  if type(l) == "table" and type(pl) == "table" then
    for _, f in ipairs({ "zone", "subZone", "realZone", "minimapZone" }) do
      local pv = readable(pl[f])
      local nv = readable(l[f])
      local missing = (nv == nil) or (nv == "")
      if missing and pv ~= nil and pv ~= "" then
        l[f] = pv
        keptFields[#keptFields + 1] = "location." .. f
      end
    end
    local sameZone = (readable(l.zone) ~= nil and readable(l.zone) == readable(pl.zone))
    if degraded or sameZone then
      for _, f in ipairs({ "mapName", "mapID", "x", "y" }) do
        local pv = readable(pl[f])
        local nv = readable(l[f])
        local missing = (nv == nil) or (nv == "")
        if missing and pv ~= nil and pv ~= "" then
          l[f] = pv
          keptFields[#keptFields + 1] = "location." .. f
        end
      end
    end
  end

  return kept, keptScalars, keptFields
end

-- --------------------------------------------------------------------------- --
-- Collect
-- --------------------------------------------------------------------------- --
local SECTIONS = {
  { "identity", collectIdentity }, { "location", collectLocation }, { "stats", collectStats },
  { "skills", collectSkills }, { "spellbook", collectSpellbook }, { "talents", collectTalents },
  { "actions", collectActions }, { "equipment", collectEquipment }, { "bags", collectBags },
  { "quests", collectQuests }, { "reputations", collectReputations }, { "currencies", collectCurrencies },
  { "buffs", collectBuffs }, { "macros", collectMacros }, { "collections", collectCollections },
  { "pvp", collectPvP }, { "endgame", collectEndgame }, { "pet", collectPet },
  { "probe", collectProbe },
}

local function recordAttempt(rec)
  DB.debug.attempts = DB.debug.attempts or {}
  local a = DB.debug.attempts
  a[#a + 1] = rec
  while #a > 30 do table.remove(a, 1) end
  DB.debug.lastAttempt = rec
end

local function CollectImpl(reason, opts)
  local t = {}
  t.collectedAt = time()
  t.collectedAtText = date("%Y-%m-%d %H:%M:%S", t.collectedAt)
  t.collectReason = reason or "event"
  t.addonVersion = ADDON_VERSION
  t.loadCount = DB.debug.loads
  t.sessionID = DB.session and DB.session.id or nil

  local live, liveMax = liveSignals()
  t.liveSignals, t.liveSignalsMax = live, liveMax
  local degraded = live < 4
  t.degraded = degraded

  local diag = {}
  local okSections, badSections = 0, {}
  for _, e in ipairs(SECTIONS) do
    local d = {}
    CUR = d
    local t0 = msNow()
    local ok, err = xpcall(e[2], function(m) return tostring(m) end, t)
    CUR = nil
    d._ok = ok
    d._ms = math.floor((msNow() - t0) + 0.5)
    if not ok then
      d._error = string.sub(tostring(err), 1, 300)
      badSections[#badSections + 1] = e[1]
    else
      okSections = okSections + 1
    end
    diag[e[1]] = d
  end

  local key = charKey()
  if opts.keep ~= false then
    local prev = DB.characters[key]
    local kept, keptScalars, keptFields = mergeKeepLastGood(t, prev, degraded)
    t.keptFromPrevious = kept
    t.keptScalars = keptScalars
    t.keptFields = keptFields
    if #kept > 0 or #keptFields > 0 then
      local prevDataAt = plainNumber(prev and (prev.dataAt or prev.collectedAt))
      t.dataAt = prevDataAt or t.collectedAt
    else
      t.dataAt = t.collectedAt
    end
  else
    t.keptFromPrevious = {}
    t.keptScalars = {}
    t.keptFields = {}
    t.dataAt = t.collectedAt
  end
  t.dataAtText = date("%Y-%m-%d %H:%M:%S", t.dataAt)
  t.partial = (#t.keptFromPrevious > 0 or #t.keptFields > 0)
  t.diag = diag
  t.diagSummary = {
    okSections = okSections,
    totalSections = #SECTIONS,
    failedSections = badSections,
  }

  DB.characters[key] = t
  DB.lastKey = key
  DB.updatedAt = t.collectedAt
  return t, badSections, okSections
end

local Collect -- forward declaration: trailing collects call back into Collect

local function scheduleTrailingCollect(reason, delay)
  if trailingArmed or type(C_Timer) ~= "table" or type(C_Timer.After) ~= "function" then return end
  trailingArmed = true
  pcall(C_Timer.After, delay, function()
    trailingArmed = false
    pcall(Collect, reason .. "-trailing", { keep = true })
  end)
end

function Collect(reason, opts)
  syncDB()
  opts = opts or {}
  if inCollect then
    DB.debug.skippedReentrant = (DB.debug.skippedReentrant or 0) + 1
    scheduleTrailingCollect(reason or "event", 1)
    return nil
  end
  -- Never scan hundreds of APIs mid-fight; PLAYER_REGEN_ENABLED catches up afterwards.
  if not opts.allowCombat and readable(safe(InCombatLockdown)) == true then
    pendingAfterCombat = true
    DB.debug.skippedCombat = (DB.debug.skippedCombat or 0) + 1
    return nil
  end
  local now = time()
  local throttle = opts.throttle or 0
  if throttle > 0 and lastCollectWall > 0 and (now - lastCollectWall) < throttle then
    -- Coalesce bursts (looting, vendoring) into one trailing collect instead of dropping them.
    DB.debug.skippedThrottle = (DB.debug.skippedThrottle or 0) + 1
    scheduleTrailingCollect(reason or "event", throttle)
    return nil
  end

  inCollect = true
  DB.debug.collects = (DB.debug.collects or 0) + 1
  local seq = (tonumber(DB.debug.attemptSeq) or 0) + 1
  DB.debug.attemptSeq = seq
  local t0 = msNow()
  local ok, res, badSections, okSections = pcall(CollectImpl, reason, opts)
  inCollect = false
  lastCollectWall = time()

  local rec = {
    n = seq,
    at = now,
    atText = date("%Y-%m-%d %H:%M:%S", now),
    reason = reason or "event",
    ok = ok,
    ms = math.floor((msNow() - t0) + 0.5),
  }
  if ok and type(res) == "table" then
    rec.live = res.liveSignals
    rec.degraded = res.degraded
    rec.kept = #(res.keptFromPrevious or {})
    rec.dataAt = res.dataAt
    rec.sectionsOK = okSections
    rec.sectionsFailed = badSections or {}
    DB.debug.lastCollectAt = res.collectedAt
    DB.debug.lastCollectAtText = res.collectedAtText
    DB.debug.lastCollectOk = true
    DB.debug.lastReason = reason
    DB.debug.lastDataAt = res.dataAt
    DB.debug.lastDegraded = res.degraded
    DB.debug.lastKept = rec.kept
    DB.debug.sessionCollects = (DB.debug.sessionCollects or 0) + 1
    DB.debug.sessionLastCollectAt = res.collectedAt
    DB.session = DB.session or {}
    DB.session.lastCollectAt = res.collectedAt
  else
    DB.debug.collectsFailed = (DB.debug.collectsFailed or 0) + 1
    DB.debug.lastCollectOk = false
    DB.debug.lastErrorAt = now
    DB.debug.lastErrorAtText = rec.atText
    DB.debug.lastError = string.sub(tostring(res), 1, 400)
    DB.debug.lastReason = reason
    rec.error = DB.debug.lastError
  end
  recordAttempt(rec)
  return ok and res or nil
end

-- --------------------------------------------------------------------------- --
-- Sessions, scheduling, events
-- --------------------------------------------------------------------------- --
local function newSessionIfNeeded(reason)
  DB.debug.lastSeenAt = time()
  if DB.debug.sessionActive then return end
  DB.debug.sessionActive = true
  DB.debug.loginCount = (tonumber(DB.debug.loginCount) or 0) + 1
  local lastCollect = tonumber(DB.debug.lastCollectAt) or 0
  local loadedAt = tonumber(DB.debug.lastLoadAt) or 0
  if lastCollect < loadedAt then DB.debug.sessionCollects = 0 end
  DB.debug.lastLoginAt = time()
  DB.debug.lastLoginAtText = date("%Y-%m-%d %H:%M:%S", DB.debug.lastLoginAt)
  DB.debug.loginReason = reason
  DB.session = {
    id = DB.debug.loads .. "-" .. tostring(DB.debug.lastLoginAt),
    loginAt = DB.debug.lastLoginAt,
    loginAtText = DB.debug.lastLoginAtText,
    loadCount = DB.debug.loads,
  }
end

local function recordLogin(reason)
  local first = not DB.debug.sessionActive
  newSessionIfNeeded(reason)
  if first and type(RequestTimePlayed) == "function" then
    DB.debug.lastTimePlayedRequestAt = time()
    pcall(RequestTimePlayed)
  end
end

local function scheduleCollects()
  local function run(reason)
    pcall(Collect, reason, { keep = true, throttle = 0 })
  end
  if not timersArmed and type(C_Timer) == "table" and type(C_Timer.After) == "function" then
    timersArmed = true
    for _, delay in ipairs({ 5, 20, 60 }) do
      pcall(C_Timer.After, delay, function() run("timer-" .. delay) end)
    end
  end
  if type(C_Timer) == "table" and type(C_Timer.NewTicker) == "function" then
    if not ticker then
      local okT, tk = pcall(C_Timer.NewTicker, 180, function() run("ticker") end)
      if okT then ticker = tk end
    end
  end
end

local function onLogout()
  DB.debug.logoutAt = time()
  DB.debug.logoutAtText = date("%Y-%m-%d %H:%M:%S", DB.debug.logoutAt)
  DB.debug.lastSeenAt = DB.debug.logoutAt
  DB.debug.logoutCount = (tonumber(DB.debug.logoutCount) or 0) + 1
  DB.debug.sessionActive = false
  local sess = tonumber(DB.debug.sessionCollects) or 0
  DB.debug.lastSessionCollects = sess
  if sess == 0 then
    -- Session produced no collects yet; make one guarded attempt.
    local okLogout, resLogout = pcall(Collect, "logout-first-collect", { keep = true, allowCombat = true })
    DB.debug.logoutCollected = (okLogout and resLogout ~= nil) and true or false
    DB.debug.logoutCollectError = (not DB.debug.logoutCollected) and (DB.debug.lastError or "skipped") or nil
  else
    -- Normal logout: do not re-collect during client teardown.
    DB.debug.logoutCollected = false
    DB.debug.logoutKeptLastGood = true
  end
end

local function handleEvent(event, arg1, arg2)
  if event == "ADDON_LOADED" then
    if arg1 == ADDON_NAME then
      syncDB()
      DB.debug.handlerInstalled = true
      DB.debug.addonLoadedAt = time()
      DB.debug.addonLoadedAtText = date("%Y-%m-%d %H:%M:%S", DB.debug.addonLoadedAt)
    end
    return
  end
  DB.debug.lastEvent = event
  DB.debug.lastEventAt = time()
  DB.debug.lastEventAtText = date("%Y-%m-%d %H:%M:%S", DB.debug.lastEventAt)
  DB.debug.eventCount = (tonumber(DB.debug.eventCount) or 0) + 1
  if event == "TIME_PLAYED_MSG" then
    local totalSec = plainNumber(arg1)
    local levelSec = plainNumber(arg2)
    if totalSec or levelSec then
      local pt = { totalSec = totalSec, levelSec = levelSec, capturedAt = time() }
      local key = charKey()
      DB.playtimeByChar[key] = pt
      if type(DB.characters[key]) == "table" and type(DB.characters[key].character) == "table" then
        DB.characters[key].character.playtime = pt
      end
      DB.debug.lastTimePlayedMsgAt = pt.capturedAt
    end
    return
  end
  if event == "PLAYER_LOGIN" or event == "PLAYER_ENTERING_WORLD" then
    recordLogin(event)
    scheduleCollects()
    pcall(Collect, event, { keep = true })
    return
  end
  if event == "PLAYER_LOGOUT" then
    onLogout()
    return
  end
  if event == "PLAYER_REGEN_ENABLED" then
    if pendingAfterCombat then
      pendingAfterCombat = false
      pcall(Collect, "after-combat", { keep = true })
    end
    return
  end
  if event == "TRADE_SKILL_SHOW" or event == "TRADE_SKILL_LIST_UPDATE" then
    scheduleRecipeCapture(event)
    pcall(Collect, event, { keep = true, throttle = 3 })
    return
  end
  if event == "BANKFRAME_OPENED" then
    bankOpen = true
  elseif event == "BANKFRAME_CLOSED" then
    bankOpen = false
  end
  pcall(Collect, event, { keep = true, throttle = 3 })
end

local frame = CreateFrame("Frame")
frame:SetScript("OnEvent", function(_, event, arg1, arg2)
  syncDB()
  local ok, err = xpcall(function() handleEvent(event, arg1, arg2) end, function(m) return tostring(m) end)
  if not ok then
    DB.debug.lastHandlerError = string.sub(tostring(err), 1, 300)
    DB.debug.lastHandlerErrorAt = time()
    DB.debug.lastHandlerErrorEvent = event
  end
end)
handlerInstalled = true
DB.debug.handlerInstalled = true

-- Watchdog: stamps a heartbeat every 30s and forces a collect if 180s elapsed.
local watchdog = CreateFrame("Frame")
local watchdogAcc = 0
watchdog:SetScript("OnUpdate", function(_, elapsed)
  watchdogAcc = watchdogAcc + (tonumber(elapsed) or 0)
  if watchdogAcc < 30 then return end
  watchdogAcc = 0
  syncDB()
  local now = time()
  DB.debug.lastHeartbeatAt = now
  DB.debug.lastHeartbeatAtText = date("%Y-%m-%d %H:%M:%S", now)
  DB.debug.heartbeats = (tonumber(DB.debug.heartbeats) or 0) + 1
  local last = tonumber(DB.debug.lastCollectAt) or 0
  if now - last >= 180 then
    pcall(Collect, "watchdog", { keep = true })
  end
end)

local WOWSTATE_EVENTS = {
  "ADDON_LOADED",
  "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "PLAYER_LOGOUT", "PLAYER_XP_UPDATE", "UNIT_LEVEL",
  "SKILL_LINES_CHANGED", "SPELLS_CHANGED", "BAG_UPDATE_DELAYED", "QUEST_LOG_UPDATE", "PLAYER_MONEY",
  "PLAYER_EQUIPMENT_CHANGED", "ZONE_CHANGED_NEW_AREA", "TIME_PLAYED_MSG",
  "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "BANKFRAME_OPENED", "BANKFRAME_CLOSED",
  "CHARACTER_POINTS_CHANGED", "UPDATE_INSTANCE_INFO", "UNIT_PET", "PLAYER_TALENT_UPDATE",
  "PLAYER_REGEN_ENABLED",
}
regOK = 0
regFailed = {}
for _, ev in ipairs(WOWSTATE_EVENTS) do
  if pcall(frame.RegisterEvent, frame, ev) then
    regOK = regOK + 1
  else
    regFailed[#regFailed + 1] = ev
  end
end
regTotal = #WOWSTATE_EVENTS
regAt = time()
regAtText = date("%Y-%m-%d %H:%M:%S", regAt)
DB.debug.registered = regOK
DB.debug.registeredTotal = regTotal
DB.debug.failed = regFailed
DB.debug.registrationAt = regAt
DB.debug.registrationAtText = regAtText

SLASH_WOWSTATE1 = "/wowstate"
SLASH_WOWSTATE2 = "/wstate"
SlashCmdList["WOWSTATE"] = function(msg)
  syncDB()
  local cmd = string.lower(string.match(tostring(msg or ""), "^%s*(.-)%s*$") or "")
  if cmd == "help" then
    print("|cff66ccffWoWState|r commands: /wowstate (or /wstate) [save|collect|status|help] (default: save to disk)")
    return
  end
  if cmd == "status" then
    print(string.format(
      "|cff66ccffWoWState|r v%s | loads=%s collects=%s failed=%s | last=%s (%s)%s",
      ADDON_VERSION,
      tostring(DB.debug.loads),
      tostring(DB.debug.collects),
      tostring(DB.debug.collectsFailed),
      tostring(DB.debug.lastCollectAtText or "never"),
      tostring(DB.debug.lastReason or "n/a"),
      DB.debug.lastDegraded and " [DEGRADED]" or ""
    ))
    return
  end
  local memoryOnly = (cmd == "collect")
  local t = Collect(memoryOnly and "slash" or "slash-save", { keep = true, allowCombat = true })
  if not t then
    print("|cff66ccffWoWState|r collect did not run (re-entrant or throttled); try /wowstate again in a moment.")
    return
  end
  if not memoryOnly then
    if readable(safe(InCombatLockdown)) == true then
      print("|cff66ccffWoWState|r snapshot refreshed in memory, but cannot reload UI in combat — run /wowstate after combat.")
      return
    end
    local reloadFn = (type(C_UI) == "table" and type(C_UI.Reload) == "function" and C_UI.Reload)
      or (type(ReloadUI) == "function" and ReloadUI)
      or nil
    if reloadFn and pcall(reloadFn) then
      return
    end
    print("|cff66ccffWoWState|r snapshot refreshed, but UI reload is unavailable — run /reload to write to disk.")
    return
  end
  local inv = t.inventory and #t.inventory or 0
  local q = t.questLog and #t.questLog or 0
  local sk = t.skills and #t.skills or 0
  local bags = t.equippedBagCount or 0
  local done = t.questsCompletedCount or 0
  print(string.format(
    "|cff66ccffWoWState|r snapshot refreshed: level %s, %d items, %d quests, %d skills, %d bags, %d completed quests%s. (Run /wowstate or /reload to write to disk.)",
    tostring(t.character and t.character.level), inv, q, sk, bags, done,
    t.degraded and " [DEGRADED - kept last good]" or ""
  ))
end
