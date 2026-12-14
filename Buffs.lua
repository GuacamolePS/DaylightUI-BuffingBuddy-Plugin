local _, ns = ...
if ns.disabled then return end

local isSecret = ns.isSecret
local getSetting = ns.getSetting
local isSpellLearned = ns.isSpellLearned
local getSpellName = ns.getSpellName
local getSpellIcon = ns.getSpellIcon
local getSpellLevelLearned = ns.getSpellLevelLearned
local getSpellCastText = ns.getSpellCastText
local isInRange = ns.isInRange

-- Ally-castable buffs per class (ranks ordered lowest -> highest).
local CLASS_BUFFS = {
    MAGE = {
        { cast = { 1459, 1460, 1461, 10156, 10157, 27126 }, equivalent = { 23028, 27127 }, skipClasses = { WARRIOR = true, ROGUE = true } }, -- Arcane Intellect
    },
    PRIEST = {
        { cast = { 1243, 1244, 1245, 2791, 10937, 10938, 25389 }, equivalent = { 21562, 21564, 25392 } }, -- Power Word: Fortitude
        { cast = { 14752, 14818, 14819, 27841, 25312 }, equivalent = { 27681, 32999 } }, -- Divine Spirit
        { cast = { 976, 10957, 10958, 25433 }, equivalent = { 27683, 39374 } }, -- Shadow Protection
    },
    DRUID = {
        { cast = { 1126, 5232, 6756, 5234, 8907, 9884, 9885, 26990 }, equivalent = { 21849, 21850, 26991 } }, -- Mark of the Wild
        { cast = { 467, 782, 1075, 8914, 9756, 9910, 26992 } }, -- Thorns
    },
    PALADIN = {
        { cast = { 20217 }, equivalent = { 25898 }, blessing = true, blessingKey = "KINGS" }, -- Blessing of Kings
        { cast = { 19740, 19834, 19835, 19836, 19837, 19838, 25291, 27140 }, equivalent = { 25782, 25916, 27141 }, blessing = true, blessingKey = "MIGHT" }, -- Blessing of Might
        { cast = { 19742, 19850, 19852, 19853, 19854, 25290, 27142 }, equivalent = { 25894, 25918, 27143 }, blessing = true, blessingKey = "WISDOM" }, -- Blessing of Wisdom
    },
}

local PALADIN_BLESSING_PRIORITY = {
    WARRIOR = { "MIGHT", "KINGS" },
    ROGUE   = { "MIGHT", "KINGS" },
    MAGE    = { "WISDOM", "KINGS" },
    PRIEST  = { "WISDOM", "KINGS" },
    WARLOCK = { "WISDOM", "KINGS" },
    HUNTER  = { "KINGS", "MIGHT", "WISDOM" },
    DRUID   = { "KINGS", "MIGHT", "WISDOM" },
    SHAMAN  = { "KINGS", "WISDOM", "MIGHT" },
    PALADIN = { "KINGS", "WISDOM", "MIGHT" },
}
local DEFAULT_BLESSING_PRIORITY = { "KINGS", "MIGHT", "WISDOM" }

-- Pool used for Preview mode (mix of classes).
local PREVIEW_POOL = {
    { spellID = 1459,  fallback = "Arcane Intellect",      target = "Aldric",  class = "WARRIOR" },
    { spellID = 1243,  fallback = "Power Word: Fortitude", target = "Lyra",    class = "MAGE" },
    { spellID = 14752, fallback = "Divine Spirit",         target = "Thorek",  class = "PRIEST" },
    { spellID = 1126,  fallback = "Mark of the Wild",      target = "Sylva",   class = "HUNTER" },
    { spellID = 467,   fallback = "Thorns",                target = "Bram",    class = "PALADIN" },
    { spellID = 20217, fallback = "Blessing of Kings",     target = "Kaelen",  class = "ROGUE" },
    { spellID = 19740, fallback = "Blessing of Might",     target = "Varek",   class = "WARRIOR" },
    { spellID = 19742, fallback = "Blessing of Wisdom",    target = "Mira",    class = "SHAMAN" },
}

-- Flat lookup of all known long-term ally buff IDs (for thank-you whisper filtering).
local ALL_BUFF_IDS = {}
for _, list in pairs(CLASS_BUFFS) do
    for _, entry in ipairs(list) do
        for _, id in ipairs(entry.cast) do ALL_BUFF_IDS[id] = true end
        if entry.equivalent then
            for _, id in ipairs(entry.equivalent) do ALL_BUFF_IDS[id] = true end
        end
    end
end
ns.ALL_BUFF_IDS = ALL_BUFF_IDS

local knownBuffs = {}
local allPlayerBlessings = {}

function ns.rebuildKnownBuffs()
    wipe(knownBuffs)
    wipe(allPlayerBlessings)

    local _, classToken = UnitClass("player")
    local classList = CLASS_BUFFS[classToken]
    if not classList then return end

    for _, entry in ipairs(classList) do
        local bestID
        local learnedRanks = {}
        for _, id in ipairs(entry.cast) do
            if isSpellLearned(id) then
                bestID = id
                local rName = getSpellName(id)
                if rName then
                    learnedRanks[#learnedRanks + 1] = {
                        id = id,
                        req = tonumber(getSpellLevelLearned(id)) or 0,
                        castText = getSpellCastText(id, rName),
                    }
                end
            end
        end
        if bestID then
            local name = getSpellName(bestID)
            local icon = getSpellIcon(bestID) or 134400
            local idSet = {}
            local nameSet = {}
            for _, id in ipairs(entry.cast) do
                idSet[id] = true
                local n = getSpellName(id)
                if n then nameSet[n] = true end
                if entry.blessing then allPlayerBlessings[id] = true end
            end
            if entry.equivalent then
                for _, id in ipairs(entry.equivalent) do
                    idSet[id] = true
                    local n = getSpellName(id)
                    if n then nameSet[n] = true end
                    if entry.blessing then allPlayerBlessings[id] = true end
                end
            end
            if name then
                knownBuffs[#knownBuffs + 1] = {
                    spellID = bestID,
                    spellName = name,
                    icon = icon,
                    idSet = idSet,
                    nameSet = nameSet,
                    learnedRanks = learnedRanks,
                    blessing = entry.blessing,
                    blessingKey = entry.blessingKey,
                    skipClasses = entry.skipClasses,
                }
            end
        end
    end
end

local function unitHasBuff(unit, buff)
    if not C_UnitAuras or not C_UnitAuras.GetAuraDataByIndex then return false end
    local hasOwnBlessing = false
    for index = 1, 40 do
        local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, unit, index, "HELPFUL")
        if not ok or not aura then break end
        local spellId = not isSecret(aura.spellId) and aura.spellId or nil
        local auraName = not isSecret(aura.name) and aura.name or nil
        if (spellId and buff.idSet[spellId]) or (auraName and buff.nameSet[auraName]) then
            return true
        end
        if buff.blessing and spellId and allPlayerBlessings[spellId] then
            local src = not isSecret(aura.sourceUnit) and aura.sourceUnit or nil
            if src and UnitIsUnit(src, "player") then
                hasOwnBlessing = true
            end
        end
    end
    return hasOwnBlessing
end

local function pickRankForTarget(buff, unit)
    local ranks = buff.learnedRanks
    if not ranks or #ranks == 0 then
        return buff.spellID, buff.spellName
    end
    local targetLevel = UnitLevel(unit)
    if not isSecret(targetLevel) and type(targetLevel) == "number" and targetLevel > 0 then
        for i = #ranks, 1, -1 do
            local r = ranks[i]
            if r.req <= 0 or (r.req - 10) <= targetLevel then
                return r.id, r.castText
            end
        end
        return ranks[1].id, ranks[1].castText
    end
    local top = ranks[#ranks]
    return top.id, top.castText
end

local function addResult(results, unit, guid, unitName, fullName, classToken, buff)
    local castSpellID, castText = pickRankForTarget(buff, unit)
    results[#results + 1] = {
        unit = unit,
        guid = guid,
        target = unitName,
        fullName = fullName,
        class = classToken,
        spellID = buff.spellID,
        castSpellID = castSpellID,
        spellName = buff.spellName,
        castText = castText,
        icon = buff.icon,
    }
end

local function pickPaladinBlessing(unit, guid, classToken, now)
    local byKey = {}
    for _, buff in ipairs(knownBuffs) do
        if buff.blessingKey then
            byKey[buff.blessingKey] = buff
        end
    end
    local order = PALADIN_BLESSING_PRIORITY[classToken] or DEFAULT_BLESSING_PRIORITY
    for _, key in ipairs(order) do
        local buff = byKey[key]
        if buff then
            local supExp = ns.suppressedUntil[guid .. ":" .. buff.spellID]
            if (not supExp or now >= supExp) and isInRange(buff, unit) and not unitHasBuff(unit, buff) then
                return buff
            end
        end
    end
    return nil
end

function ns.scanMissingBuffs()
    local results = {}
    if #knownBuffs == 0 then return results end
    if UnitIsDeadOrGhost("player") then return results end

    local _, playerClass = UnitClass("player")
    local isPaladin = playerClass == "PALADIN"

    local seenGUID = {}
    for _, unit in ipairs(ns.SCAN_UNITS) do
        if UnitExists(unit) and UnitIsPlayer(unit) and UnitIsFriend("player", unit)
            and not UnitIsUnit("player", unit) and not UnitInParty(unit) and not UnitInRaid(unit)
            and UnitIsConnected(unit) and not UnitIsDeadOrGhost(unit) then
            local guid = UnitGUID(unit)
            if not isSecret(guid) and guid and not seenGUID[guid] then
                seenGUID[guid] = true
                local unitName = UnitName(unit)
                local fullName = GetUnitName and GetUnitName(unit, true) or unitName
                if not isSecret(unitName) and unitName then
                    if isSecret(fullName) or type(fullName) ~= "string" or fullName == "" then
                        fullName = unitName
                    end
                    local _, classToken = UnitClass(unit)
                    local now = GetTime()
                    if isPaladin then
                        local buff = pickPaladinBlessing(unit, guid, classToken, now)
                        if buff then
                            addResult(results, unit, guid, unitName, fullName, classToken, buff)
                        end
                    else
                        for _, buff in ipairs(knownBuffs) do
                            if not (buff.skipClasses and classToken and buff.skipClasses[classToken]) then
                                local supExp = ns.suppressedUntil[guid .. ":" .. buff.spellID]
                                if (not supExp or now >= supExp) and isInRange(buff, unit) and not unitHasBuff(unit, buff) then
                                    addResult(results, unit, guid, unitName, fullName, classToken, buff)
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    table.sort(results, function(a, b)
        local an, bn = string.lower(a.target), string.lower(b.target)
        if an ~= bn then return an < bn end
        return a.spellName < b.spellName
    end)
    return results
end

function ns.buildPreviewSamples()
    local samples = {}
    local indices = {}
    for i = 1, #PREVIEW_POOL do indices[i] = i end
    for i = #indices, 2, -1 do
        local j = math.random(1, i)
        indices[i], indices[j] = indices[j], indices[i]
    end
    for k = 1, math.min(3, #indices) do
        local pick = PREVIEW_POOL[indices[k]]
        samples[k] = {
            target = pick.target,
            class = pick.class,
            spellID = pick.spellID,
            spellName = getSpellName(pick.spellID) or pick.fallback,
            icon = getSpellIcon(pick.spellID) or 134400,
            isPreview = true,
        }
    end
    return samples
end

function ns.shouldRunNow()
    if not getSetting("enabled") then
        return false
    end
    if IsInInstance() then
        return false
    end
    if not getSetting("workInRested") and IsResting() then
        return false
    end
    if not getSetting("workInCombat") and (InCombatLockdown() or UnitAffectingCombat("player")) then
        return false
    end
    return true
end
