local _, ns = ...
if ns.disabled then return end

local db = ns.db
local isSecret = ns.isSecret
local getSetting = ns.getSetting
local isSpellLearned = ns.isSpellLearned
local getSpellName = ns.getSpellName
local getSpellIcon = ns.getSpellIcon
local isInRange = ns.isInRange

-- Ally-castable dispel spells per class (ordered fallback -> preferred).
local CLASS_DISPELS = {
    MAGE = {
        { types = { Curse = true }, cast = { 475 } }, -- Remove Lesser Curse
    },
    PRIEST = {
        { types = { Magic = true }, cast = { 527, 988 } }, -- Dispel Magic
        { types = { Disease = true }, cast = { 528, 552 } }, -- Cure Disease -> Abolish Disease
    },
    PALADIN = {
        { types = { Magic = true }, cast = { 4987 } }, -- Cleanse
        { types = { Poison = true, Disease = true }, cast = { 1152, 4987 } }, -- Purify -> Cleanse
    },
    DRUID = {
        { types = { Curse = true }, cast = { 2782 } }, -- Remove Curse
        { types = { Poison = true }, cast = { 8946, 2893 } }, -- Cure Poison -> Abolish Poison
    },
    SHAMAN = {
        { types = { Poison = true }, cast = { 526, 51886 } }, -- Cure Poison -> Cleanse Spirit
        { types = { Disease = true }, cast = { 2870, 51886 } }, -- Cure Disease -> Cleanse Spirit
        { types = { Curse = true }, cast = { 51886 } }, -- Cleanse Spirit
    },
}

local knownDispels = {}
local dispelByType = {}
local seenDebuffs = {}

local DEBUFF_GROUP_UNITS = { "player" }
for i = 1, 4 do DEBUFF_GROUP_UNITS[#DEBUFF_GROUP_UNITS + 1] = "party" .. i end

local DEBUFF_RAID_UNITS = {}
for i = 1, 40 do DEBUFF_RAID_UNITS[#DEBUFF_RAID_UNITS + 1] = "raid" .. i end

function ns.rebuildKnownDispels()
    wipe(knownDispels)
    wipe(dispelByType)

    local _, classToken = UnitClass("player")
    local classList = CLASS_DISPELS[classToken]
    if not classList then return end

    for _, entry in ipairs(classList) do
        local bestID
        for _, id in ipairs(entry.cast) do
            if isSpellLearned(id) then
                bestID = id
            end
        end
        if bestID then
            local name = getSpellName(bestID)
            local icon = getSpellIcon(bestID) or 134400
            if name then
                local dispel = {
                    spellID = bestID,
                    spellName = name,
                    icon = icon,
                    types = entry.types,
                }
                knownDispels[#knownDispels + 1] = dispel
                for dispelType in pairs(entry.types) do
                    if not dispelByType[dispelType] then
                        dispelByType[dispelType] = dispel
                    end
                end
            end
        end
    end
end

local function getIgnoredDebuffs()
    local d = db()
    if type(d.debuffIgnored) ~= "table" then
        d.debuffIgnored = {}
    end
    return d.debuffIgnored
end

local function isDebuffIgnored(spellId, auraName)
    local ignored = db().debuffIgnored
    if type(ignored) ~= "table" then return false end
    if spellId and ignored["id:" .. tostring(spellId)] then return true end
    if type(auraName) == "string" and auraName ~= "" then
        if ignored["name:" .. string.lower(auraName)] then return true end
    end
    return false
end

function ns.addIgnoredDebuff(raw)
    if type(raw) ~= "string" then return nil, "Enter a debuff name or spell ID." end
    local text = raw:match("^%s*(.-)%s*$")
    if text == "" then return nil, "Enter a debuff name or spell ID." end

    local ignored = getIgnoredDebuffs()
    local num = tonumber(text)
    if num and num > 0 then
        local id = math.floor(num)
        local key = "id:" .. tostring(id)
        local name = getSpellName(id)
        local icon = getSpellIcon(id)
        if (not name or not icon) and seenDebuffs[id] then
            name = name or seenDebuffs[id].name
            icon = icon or seenDebuffs[id].icon
        end
        ignored[key] = {
            key = key,
            id = id,
            name = name or ("Spell #" .. id),
            icon = icon or 134400,
        }
        return ignored[key]
    end

    local lower = string.lower(text)
    local key = "name:" .. lower
    local name, icon, spellId = text, nil, nil
    if seenDebuffs[lower] then
        name = seenDebuffs[lower].name or name
        icon = seenDebuffs[lower].icon
        spellId = seenDebuffs[lower].id
    elseif C_Spell and C_Spell.GetSpellInfo then
        local ok, info = pcall(C_Spell.GetSpellInfo, text)
        if ok and type(info) == "table" then
            name = info.name or name
            icon = info.iconID
            spellId = info.spellID
        end
    end
    ignored[key] = {
        key = key,
        id = spellId,
        name = name,
        icon = icon or 134400,
    }
    return ignored[key]
end

function ns.removeIgnoredDebuff(key)
    local ignored = db().debuffIgnored
    if type(ignored) == "table" and key then
        ignored[key] = nil
    end
end

function ns.getIgnoredDebuffEntries()
    local ignored = db().debuffIgnored
    local out = {}
    if type(ignored) ~= "table" then return out end
    for key, entry in pairs(ignored) do
        if type(entry) == "table" then
            out[#out + 1] = {
                key = entry.key or key,
                id = entry.id,
                name = entry.name or tostring(key),
                icon = entry.icon or 134400,
            }
        end
    end
    table.sort(out, function(a, b)
        return string.lower(a.name) < string.lower(b.name)
    end)
    return out
end

function ns.scanDispellableDebuffs()
    local results = {}
    if #knownDispels == 0 or not C_UnitAuras or not C_UnitAuras.GetAuraDataByIndex then return results end
    if UnitIsDeadOrGhost("player") then return results end

    local seenGUID = {}
    local function checkUnit(unit)
        if not UnitExists(unit) or not UnitIsPlayer(unit) or not UnitIsFriend("player", unit)
            or not UnitIsConnected(unit) or UnitIsDeadOrGhost(unit) then
            return
        end
        local guid = UnitGUID(unit)
        if isSecret(guid) or not guid or seenGUID[guid] then return end
        seenGUID[guid] = true

        local unitName = UnitName(unit)
        if isSecret(unitName) or not unitName then return end
        local fullName = GetUnitName and GetUnitName(unit, true) or unitName
        if isSecret(fullName) or type(fullName) ~= "string" or fullName == "" then
            fullName = unitName
        end
        local _, classToken = UnitClass(unit)

        for index = 1, 40 do
            local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, unit, index, "HARMFUL")
            if not ok or not aura then break end

            local dispelType = not isSecret(aura.dispelName) and aura.dispelName or nil
            local spellId = not isSecret(aura.spellId) and aura.spellId or nil
            local auraName = not isSecret(aura.name) and aura.name or nil
            local auraIcon = not isSecret(aura.icon) and aura.icon or nil

            if auraName and auraIcon then
                local lower = string.lower(auraName)
                seenDebuffs[lower] = { id = spellId, name = auraName, icon = auraIcon }
                if spellId then
                    seenDebuffs[spellId] = { id = spellId, name = auraName, icon = auraIcon }
                end
                local ignored = db().debuffIgnored
                if type(ignored) == "table" then
                    local byName = ignored["name:" .. lower]
                    if byName and byName.icon == 134400 then
                        byName.icon = auraIcon
                        if not byName.id and spellId then byName.id = spellId end
                    end
                    if spellId then
                        local byId = ignored["id:" .. tostring(spellId)]
                        if byId and byId.icon == 134400 then
                            byId.icon = auraIcon
                        end
                    end
                end
            end

            local dispel = dispelType and dispelByType[dispelType] or nil
            if dispel and not isDebuffIgnored(spellId, auraName) and isInRange(dispel, unit) then
                results[#results + 1] = {
                    unit = unit,
                    guid = guid,
                    target = unitName,
                    fullName = fullName,
                    class = classToken,
                    spellID = dispel.spellID,
                    castSpellID = dispel.spellID,
                    spellName = auraName or dispel.spellName,
                    castText = dispel.spellName,
                    icon = auraIcon or dispel.icon,
                    isDebuff = true,
                }
                break
            end
        end
    end

    checkUnit("player")
    if IsInRaid() then
        for _, unit in ipairs(DEBUFF_RAID_UNITS) do checkUnit(unit) end
    elseif IsInGroup() then
        for _, unit in ipairs(DEBUFF_GROUP_UNITS) do checkUnit(unit) end
    end
    for _, unit in ipairs(ns.SCAN_UNITS) do checkUnit(unit) end

    table.sort(results, function(a, b)
        local an, bn = string.lower(a.target), string.lower(b.target)
        if an ~= bn then return an < bn end
        return a.spellName < b.spellName
    end)
    return results
end

function ns.shouldDebuffNow()
    if getSetting("debuffEnabled") ~= true then
        return false
    end
    if IsInRaid() then
        if getSetting("debuffInRaid") ~= true then
            return false
        end
    elseif IsInGroup() then
        if getSetting("debuffInParty") ~= true then
            return false
        end
    end
    if getSetting("debuffInCombat") ~= true and (InCombatLockdown() or UnitAffectingCombat("player")) then
        return false
    end
    return true
end
