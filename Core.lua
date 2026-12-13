local addon = ...
local DUI = DaylightUI
local API = DUI and DUI.API
if not API or API.major ~= 1 then return end

DUI:RegisterPlugin(addon, {
    needs = { 1, 18 },
    formerly = "DaylightUI_BuffingBuddy",
    icon = "Interface\\AddOns\\BuffingBuddy\\Media\\icon.png",
    color = { 0.35, 0.82, 0.95 },
    short = "BuffingBuddy",
    blurb = "Detects nearby allies in range missing your class buffs.",
})

local me = API.For(addon)

local MAX_VISIBLE = 3
local DEFAULT_ROW_HEIGHT = 24
local HEADER_HEIGHT = 22
local PAD_X = 8
local PAD_BOTTOM = 6
local DEFAULT_WIDTH = 210
local MIN_WIDTH = 170
local SCAN_INTERVAL = 0.5
local WHISPER_COOLDOWN = 300 -- 5 minutes
local DEFAULT_WHISPER = "Hi <name>, thank you so much for the buff!"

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

local previewMode = false
local previewSamples = {}
local knownBuffs = {}
local allPlayerBlessings = {}
local lastThanked = {}
local suppressedUntil = {}
local lastClicked = nil
local SUPPRESS_COOLDOWN = 120 -- 2 minutes after "more powerful spell" error

local function isSecret(val)
    return issecretvalue and issecretvalue(val)
end

local function db()
    if type(BuffingBuddyDB) ~= "table" then
        BuffingBuddyDB = {}
    end
    return BuffingBuddyDB
end

local function getSetting(key)
    return API.GetSetting(addon, key)
end

local function isSpellLearned(id)
    if IsSpellKnown and IsSpellKnown(id) then return true end
    if C_SpellBook and C_SpellBook.IsSpellInSpellBook and Enum and Enum.SpellBookSpellBank then
        return C_SpellBook.IsSpellInSpellBook(id, Enum.SpellBookSpellBank.Player)
    end
    return false
end

local function getSpellName(id)
    if C_Spell and C_Spell.GetSpellName then
        return C_Spell.GetSpellName(id)
    end
    return nil
end

local function getSpellIcon(id)
    if C_Spell and C_Spell.GetSpellTexture then
        return C_Spell.GetSpellTexture(id)
    end
    return nil
end

local function getSpellLevelLearned(id)
    if C_Spell and C_Spell.GetSpellLevelLearned then
        return C_Spell.GetSpellLevelLearned(id)
    end
    if GetSpellLevelLearned then
        return GetSpellLevelLearned(id)
    end
    return nil
end

local function getSpellCastText(id, baseName)
    local sub = C_Spell and C_Spell.GetSpellSubtext and C_Spell.GetSpellSubtext(id)
    if type(sub) == "string" and sub ~= "" then
        return baseName .. "(" .. sub .. ")"
    end
    return baseName
end

local function rebuildKnownBuffs()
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

-- Build unit list once: friendly nameplates and target/mouseover/focus (solo/outside group only).
local SCAN_UNITS = {}
for i = 1, 40 do SCAN_UNITS[#SCAN_UNITS + 1] = "nameplate" .. i end
SCAN_UNITS[#SCAN_UNITS + 1] = "target"
SCAN_UNITS[#SCAN_UNITS + 1] = "mouseover"
SCAN_UNITS[#SCAN_UNITS + 1] = "focus"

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

local function isInRange(buff, unit)
    if C_Spell and C_Spell.IsSpellInRange then
        local ok, res = pcall(C_Spell.IsSpellInRange, buff.spellID, unit)
        if ok and not isSecret(res) and res ~= nil then
            return res == true
        end
    end
    if IsSpellInRange and buff.spellName then
        local ok, res = pcall(IsSpellInRange, buff.spellName, unit)
        if ok and not isSecret(res) and res ~= nil then
            return res == 1 or res == true
        end
    end
    if CheckInteractDistance then
        local ok, res = pcall(CheckInteractDistance, unit, 4)
        if ok and not isSecret(res) and res ~= nil then
            return res == true
        end
    end
    return false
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
            local supExp = suppressedUntil[guid .. ":" .. buff.spellID]
            if (not supExp or now >= supExp) and isInRange(buff, unit) and not unitHasBuff(unit, buff) then
                return buff
            end
        end
    end
    return nil
end

local function scanMissingBuffs()
    local results = {}
    if #knownBuffs == 0 then return results end
    if UnitIsDeadOrGhost("player") then return results end

    local _, playerClass = UnitClass("player")
    local isPaladin = playerClass == "PALADIN"

    local seenGUID = {}
    for _, unit in ipairs(SCAN_UNITS) do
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
                                local supExp = suppressedUntil[guid .. ":" .. buff.spellID]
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

local function buildPreviewSamples()
    wipe(previewSamples)
    local indices = {}
    for i = 1, #PREVIEW_POOL do indices[i] = i end
    for i = #indices, 2, -1 do
        local j = math.random(1, i)
        indices[i], indices[j] = indices[j], indices[i]
    end
    for k = 1, math.min(3, #indices) do
        local pick = PREVIEW_POOL[indices[k]]
        previewSamples[k] = {
            target = pick.target,
            class = pick.class,
            spellID = pick.spellID,
            spellName = getSpellName(pick.spellID) or pick.fallback,
            icon = getSpellIcon(pick.spellID) or 134400,
            isPreview = true,
        }
    end
end

local function getLayoutMetrics()
    local fontSize = tonumber(getSetting("fontSize")) or 12
    local iconSize = tonumber(getSetting("iconSize")) or 18
    local rowH = math.max(DEFAULT_ROW_HEIGHT, iconSize + 6, fontSize + 10)
    local frameW = math.max(MIN_WIDTH, tonumber(getSetting("windowWidth")) or DEFAULT_WIDTH)
    local maxRows = math.max(1, tonumber(getSetting("maxRows")) or MAX_VISIBLE)
    return frameW, rowH, fontSize, iconSize, maxRows
end

-- Window & UI
local frame = CreateFrame("Frame", "BuffingBuddyFrame", UIParent)
frame:SetSize(DEFAULT_WIDTH, HEADER_HEIGHT + DEFAULT_ROW_HEIGHT + PAD_BOTTOM)
frame:SetFrameStrata("MEDIUM")
frame:SetClampedToScreen(true)
frame:SetMovable(true)
frame:EnableMouse(true)
frame:RegisterForDrag("LeftButton")
frame:Hide()

local function savePosition()
    local point, _, relPoint, x, y = frame:GetPoint(1)
    if point then
        db().pos = { point, relPoint, math.floor(x + 0.5), math.floor(y + 0.5) }
    end
end

local function restorePosition()
    frame:ClearAllPoints()
    local pos = db().pos
    if type(pos) == "table" and pos[1] and pos[2] and type(pos[3]) == "number" and type(pos[4]) == "number" then
        frame:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
    else
        frame:SetPoint("CENTER", UIParent, "CENTER", 0, 160)
    end
end

frame:SetScript("OnDragStart", function(self)
    self:StartMoving()
end)

frame:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    savePosition()
end)

local headerText = API.Text(frame, "small", "LEFT")
headerText:SetPoint("TOPLEFT", PAD_X, -5)
headerText:SetText("BuffingBuddy")

local CARD_CUT = 12
local TOP_LINE_H = API.LINE or 2
local topLineFrame = CreateFrame("Frame", nil, frame)
topLineFrame:SetAllPoints(frame)
topLineFrame:SetFrameLevel(frame:GetFrameLevel() + 12)
topLineFrame:EnableMouse(false)

local topLine = topLineFrame:CreateTexture(nil, "OVERLAY", nil, 7)
topLine:SetTexture("Interface\\Buttons\\WHITE8X8")
topLine:SetHeight(TOP_LINE_H)

local function applyFrameChrome()
    API.Skin(frame, { window = true, cornerPx = 0, noBevel = true })
    if DUI.Style and DUI.Style.CutShell then
        DUI.Style.CutShell(frame, CARD_CUT)
    end
    local one = (DUI.Pixel and DUI.Pixel.Px) and DUI.Pixel.Px(frame, 1) or 1
    topLineFrame:SetFrameLevel(frame:GetFrameLevel() + 12)
    topLine:ClearAllPoints()
    topLine:SetPoint("TOPLEFT", frame, "TOPLEFT", one, -one)
    topLine:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -one, -one)
    topLine:SetHeight(TOP_LINE_H)
    local _, playerClass = UnitClass("player")
    local cr, cg, cb = API.ClassColor(playerClass)
    if cr then
        topLine:SetVertexColor(cr, cg, cb, 1)
    else
        local rAcc, gAcc, bAcc = API.Accent()
        topLine:SetVertexColor(rAcc, gAcc, bAcc, 1)
    end
end

local previewTag = API.Text(frame, "tiny", "RIGHT")
previewTag:SetPoint("TOPRIGHT", -PAD_X, -6)
previewTag:SetText("PREVIEW")
previewTag:Hide()

local rows = {}
local caster = API.Caster({
    name = "BuffingBuddyCaster",
    above = function() return frame end,
    enter = function(row)
        API.Light(row.hl, true)
    end,
    leave = function(row)
        API.Light(row.hl, false)
    end,
    drag = function()
        frame:StartMoving()
    end,
    drop = function()
        frame:StopMovingOrSizing()
        savePosition()
    end,
    post = function(row)
        if row and row.data and row.data.guid and row.data.spellID then
            lastClicked = {
                guid = row.data.guid,
                spellID = row.data.spellID,
                time = GetTime(),
            }
        end
    end,
})

local function isDirectUnit(unit)
    if type(unit) ~= "string" then return false end
    if unit == "target" or unit == "focus" then return true end
    return unit:match("^party%d+$") ~= nil or unit:match("^raid%d+$") ~= nil
end

local function buildCastAttrs(data)
    if not data or data.isPreview then return nil end
    if isDirectUnit(data.unit) then
        return {
            type = "spell",
            spell = data.castSpellID or data.spellID,
            unit = data.unit,
        }
    end
    local targetName = data.fullName or data.target
    if type(targetName) ~= "string" or targetName == "" or targetName:find("[\r\n]") then
        return nil
    end
    local restore = UnitExists("target") and "\n/targetlasttarget" or "\n/cleartarget"
    local spellArg = data.castText or data.spellName
    local macro = "/cleartarget\n/targetexact " .. targetName .. "\n/cast [help,nodead] " .. spellArg .. restore
    if #macro > 255 then return nil end
    return {
        type = "macro",
        macrotext = macro,
    }
end

local scrollFrame = CreateFrame("ScrollFrame", nil, frame)
scrollFrame:SetPoint("TOPLEFT", PAD_X, -HEADER_HEIGHT)
scrollFrame:SetPoint("BOTTOMRIGHT", -PAD_X, PAD_BOTTOM)
scrollFrame:EnableMouseWheel(false)

local scrollChild = CreateFrame("Frame", nil, scrollFrame)
scrollChild:SetWidth(DEFAULT_WIDTH - PAD_X * 2)
scrollChild:SetHeight(DEFAULT_ROW_HEIGHT)
scrollFrame:SetScrollChild(scrollChild)

local scrollBar = API.Scroll(scrollFrame, { x = 2, step = DEFAULT_ROW_HEIGHT })
if scrollBar then scrollBar:Hide() end

scrollFrame:HookScript("OnVerticalScroll", function()
    if caster then caster.Hide() end
end)

local function ensureRow(i)
    if rows[i] then return rows[i] end
    local row = CreateFrame("Frame", nil, scrollChild)
    row:SetHeight(DEFAULT_ROW_HEIGHT)
    row:SetPoint("TOPLEFT", 0, -((i - 1) * DEFAULT_ROW_HEIGHT))
    row:SetPoint("TOPRIGHT", 0, -((i - 1) * DEFAULT_ROW_HEIGHT))
    row:EnableMouse(true)

    row.hl = row:CreateTexture(nil, "BACKGROUND")
    row.hl:SetAllPoints()
    row.hl:SetColorTexture(1, 1, 1, 0.06)
    row.hl:SetAlpha(0)

    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(18, 18)
    row.icon:SetPoint("LEFT", 2, 0)
    row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    row.name = API.Text(row, "small", "LEFT")
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
    row.name:SetPoint("RIGHT", row, "CENTER", 12, 0)
    row.name:SetWordWrap(false)

    row.spell = API.Text(row, "tiny", "RIGHT")
    row.spell:SetPoint("LEFT", row.name, "RIGHT", 4, 0)
    row.spell:SetPoint("RIGHT", -2, 0)
    row.spell:SetWordWrap(false)

    row:SetScript("OnEnter", function(self)
        API.Light(self.hl, true)
        if caster and self.data and not self.data.isPreview and not InCombatLockdown() then
            local attrs = buildCastAttrs(self.data)
            if attrs then
                caster.Over(self, attrs)
            end
        end
    end)

    row:SetScript("OnLeave", function(self)
        API.Light(self.hl, false)
    end)

    row:RegisterForDrag("LeftButton")
    row:SetScript("OnDragStart", function()
        frame:StartMoving()
    end)
    row:SetScript("OnDragStop", function()
        frame:StopMovingOrSizing()
        savePosition()
    end)

    row:Hide()
    rows[i] = row
    return row
end

local lastWidth, lastHeight = 0, 0
local function applyEntries(entries)
    entries = entries or {}
    local colors = API.Colors()
    local rAcc, gAcc, bAcc = API.Accent()
    headerText:SetTextColor(colors.TITLE[1], colors.TITLE[2], colors.TITLE[3])
    previewTag:SetTextColor(rAcc, gAcc, bAcc)
    previewTag:SetShown(previewMode)

    local total = #entries
    if total == 0 then
        if caster then caster.Hide() end
        frame:Hide()
        return
    end
    if caster and not frame:IsMouseOver() then
        caster.Hide()
    end

    local frameW, rowH, fontSize, iconSize, maxRows = getLayoutMetrics()
    local needsScroll = total > maxRows

    headerText:SetText(needsScroll and ("BuffingBuddy (" .. total .. ")") or "BuffingBuddy")

    local visible = math.min(total, maxRows)
    local newHeight = HEADER_HEIGHT + visible * rowH + PAD_BOTTOM
    if newHeight ~= lastHeight or frameW ~= lastWidth then
        lastWidth, lastHeight = frameW, newHeight
        frame:SetSize(frameW, newHeight)
        frame._skinnedOnce = true
        applyFrameChrome()
    elseif not frame._skinnedOnce then
        frame._skinnedOnce = true
        applyFrameChrome()
    end

    local contentWidth = math.max(80, frameW - PAD_X * 2 - (needsScroll and 8 or 0))
    local childHeight = needsScroll and (total * rowH) or math.max(1, (visible * rowH) - 1)
    scrollChild:SetSize(contentWidth, childHeight)
    scrollFrame:EnableMouseWheel(needsScroll)

    local showBuffName = getSetting("showBuffName") ~= false
    local fontPath = API.Font()
    local spellFontSize = math.max(9, fontSize - 2)

    for i = 1, total do
        local row = ensureRow(i)
        local data = entries[i]
        row:SetHeight(rowH)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 0, -((i - 1) * rowH))
        row:SetPoint("TOPRIGHT", 0, -((i - 1) * rowH))
        row.icon:SetSize(iconSize, iconSize)
        local _, _, nameFlags = row.name:GetFont()
        row.name:SetFont(fontPath, fontSize, nameFlags or "")
        local _, _, spellFlags = row.spell:GetFont()
        row.spell:SetFont(fontPath, spellFontSize, spellFlags or "")

        row.data = data
        row.icon:SetTexture(data.icon)
        row.name:SetText((not showBuffName and data.fullName) or data.target)
        if data.class then
            local cr, cg, cb = API.ClassColor(data.class)
            row.name:SetTextColor(cr, cg, cb)
        else
            row.name:SetTextColor(colors.VALUE[1], colors.VALUE[2], colors.VALUE[3])
        end
        row.name:ClearAllPoints()
        row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
        if showBuffName then
            row.name:SetPoint("RIGHT", row, "CENTER", 12, 0)
            row.spell:SetText(data.spellName)
            row.spell:SetTextColor(colors.LABEL[1], colors.LABEL[2], colors.LABEL[3])
            row.spell:Show()
        else
            row.name:SetPoint("RIGHT", row, "RIGHT", -2, 0)
            row.spell:Hide()
        end
        row:Show()
        if caster and row:IsMouseOver() and not InCombatLockdown() then
            local attrs = buildCastAttrs(data)
            if attrs then
                caster.Over(row, attrs)
            else
                caster.Hide()
            end
        end
    end

    for i = total + 1, #rows do
        rows[i].data = nil
        rows[i]:Hide()
    end

    if not needsScroll then
        scrollFrame:SetVerticalScroll(0)
        if scrollBar then scrollBar:Hide() end
    else
        if scrollBar and scrollBar.Update then
            scrollBar.Update()
        end
        if scrollBar then scrollBar:Show() end
    end

    frame:Show()
end

local function shouldRunNow()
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

local function refreshWindow()
    if previewMode then
        applyEntries(previewSamples)
        return
    end
    if not shouldRunNow() then
        if caster then caster.Hide() end
        frame:Hide()
        return
    end
    applyEntries(scanMissingBuffs())
end

local function togglePreview(rowRef)
    previewMode = not previewMode
    if previewMode then
        buildPreviewSamples()
    end
    refreshWindow()
    if rowRef and rowRef.Refresh then
        rowRef.Refresh()
    end
end

-- Thank-you whisper handler when another player buffs us.
local function handlePlayerAuraUpdate(updateInfo)
    if not getSetting("thankWhisper") then return end
    if IsInInstance() then return end
    if not getSetting("whisperInCombat") and (InCombatLockdown() or UnitAffectingCombat("player")) then return end
    if isSecret(updateInfo) or type(updateInfo) ~= "table" then return end
    if isSecret(updateInfo.addedAuras) or type(updateInfo.addedAuras) ~= "table" then return end

    local now = GetTime()
    for _, aura in ipairs(updateInfo.addedAuras) do
        if type(aura) == "table" and not isSecret(aura) then
            local src = not isSecret(aura.sourceUnit) and aura.sourceUnit or nil
            local spellId = not isSecret(aura.spellId) and aura.spellId or nil
            local duration = not isSecret(aura.duration) and aura.duration or 0
            local isHelpful = not isSecret(aura.isHelpful) and aura.isHelpful or false
            local isRealBuff = (spellId and ALL_BUFF_IDS[spellId]) or (isHelpful and type(duration) == "number" and duration >= 120)

            if isRealBuff and type(src) == "string" and UnitExists(src) and UnitIsPlayer(src)
                and UnitIsFriend("player", src) and not UnitIsUnit("player", src)
                and not UnitInParty(src) and not UnitInRaid(src) then
                local fullName = GetUnitName(src, true)
                local shortName = UnitName(src)
                if type(fullName) == "string" and not isSecret(fullName) and fullName ~= "" then
                    local displayName = (type(shortName) == "string" and not isSecret(shortName) and shortName ~= "") and shortName or fullName
                    local last = lastThanked[fullName]
                    if not last or (now - last) >= WHISPER_COOLDOWN then
                        lastThanked[fullName] = now
                        local tpl = db().whisperMessage
                        if type(tpl) ~= "string" or tpl == "" then
                            tpl = DEFAULT_WHISPER
                        end
                        local msg = tpl:gsub("<name>", function() return displayName end)
                        SendChatMessage(msg, "WHISPER", nil, fullName)
                    end
                end
            end
        end
    end
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("SPELLS_CHANGED")
events:RegisterEvent("PLAYER_UPDATE_RESTING")
events:RegisterEvent("PLAYER_REGEN_DISABLED")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterEvent("GROUP_ROSTER_UPDATE")
events:RegisterEvent("PLAYER_TARGET_CHANGED")
events:RegisterEvent("NAME_PLATE_UNIT_ADDED")
events:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
events:RegisterEvent("UI_ERROR_MESSAGE")
events:RegisterUnitEvent("UNIT_AURA", "player")

local function isMorePowerfulError(msg)
    if type(msg) ~= "string" or isSecret(msg) then return false end
    if SPELL_FAILED_AURA_BOUNCED and msg == SPELL_FAILED_AURA_BOUNCED then return true end
    return msg:lower():find("more powerful", 1, true) ~= nil
end

events:SetScript("OnEvent", function(_, event, arg1, arg2)
    if event == "PLAYER_LOGIN" then
        restorePosition()
        rebuildKnownBuffs()
        refreshWindow()
    elseif event == "SPELLS_CHANGED" then
        rebuildKnownBuffs()
        refreshWindow()
    elseif event == "UNIT_AURA" and arg1 == "player" then
        handlePlayerAuraUpdate(arg2)
    elseif event == "UI_ERROR_MESSAGE" then
        if lastClicked and (GetTime() - lastClicked.time) <= 1.5 and isMorePowerfulError(arg2) then
            suppressedUntil[lastClicked.guid .. ":" .. lastClicked.spellID] = GetTime() + SUPPRESS_COOLDOWN
            lastClicked = nil
            refreshWindow()
        end
    else
        refreshWindow()
    end
end)

C_Timer.NewTicker(SCAN_INTERVAL, function()
    refreshWindow()
end)

me.RegisterCommand("buffingbuddy", function()
    togglePreview()
end, "Toggle BuffingBuddy preview window")

local function disabledWhenOff(get)
    return get("enabled") ~= true
end

local previewBtnRow
DUI:RegisterModule(addon, {
    plugin = addon,
    label = "BuffingBuddy",
    defaults = {
        enabled = true,
        workInRested = false,
        workInCombat = false,
        thankWhisper = false,
        whisperInCombat = false,
        windowWidth = 210,
        maxRows = 3,
        fontSize = 12,
        iconSize = 18,
        showBuffName = true,
    },
    options = {
        pages = {
            {
                id = "buffing_buddy",
                label = "BuffingBuddy",
                desc = "Small movable window showing nearby allies in range missing your class buffs.",
                groups = {
                    {
                        label = "Buffing",
                        items = {
                            {
                                type = "toggle",
                                key = "enabled",
                                label = "Enable BuffingBuddy",
                                desc = "Turn the nearby buff scanner and floating window on or off.",
                            },
                            {
                                type = "toggle",
                                key = "workInRested",
                                label = "Work in rested areas",
                                desc = "Show the window and scan for missing buffs while in a rested area (cities and inns). Off by default.",
                                disabled = disabledWhenOff,
                            },
                            {
                                type = "toggle",
                                key = "workInCombat",
                                label = "Work in combat",
                                desc = "Keep the window visible and continue scanning during combat. Off by default.",
                                disabled = disabledWhenOff,
                            },
                            {
                                type = "button",
                                label = "Preview window",
                                desc = "Show the BuffingBuddy window with 3 random sample buffs so you can check it and drag it to your preferred position.",
                                text = function()
                                    return previewMode and "Hide Preview" or "Show Preview"
                                end,
                                built = function(_, row)
                                    previewBtnRow = row
                                end,
                                func = function()
                                    togglePreview(previewBtnRow)
                                end,
                            },
                        },
                    },
                    {
                        label = "Whispers",
                        items = {
                            {
                                type = "toggle",
                                key = "thankWhisper",
                                label = "Enable thank-you whispers (/w)",
                                desc = "Send a thank-you whisper when someone buffs you. Each player can be whispered at most once every 5 minutes.",
                            },
                            {
                                type = "toggle",
                                key = "whisperInCombat",
                                label = "Whisper in combat",
                                desc = "Allow thank-you whispers while in combat. Off by default to avoid spam during fights and raids.",
                                disabled = function(get) return get("thankWhisper") ~= true end,
                            },
                            {
                                type = "custom",
                                label = "Whisper message",
                                height = function() return 84 end,
                                build = function(row)
                                    local colors = API.Colors()
                                    row.title = API.Text(row, "body", "LEFT")
                                    row.title:SetPoint("TOPLEFT", row, "TOPLEFT", 14, -8)
                                    row.title:SetTextColor(colors.VALUE[1], colors.VALUE[2], colors.VALUE[3])
                                    row.title:SetText("Whisper message")

                                    row.input = API.Input(row, {
                                        hint = DEFAULT_WHISPER,
                                        maxLetters = 200,
                                        onChange = function(text)
                                            db().whisperMessage = text
                                        end,
                                    })
                                    row.input:SetPoint("TOPLEFT", row.title, "BOTTOMLEFT", 0, -6)
                                    row.input:SetPoint("TOPRIGHT", row, "TOPRIGHT", -14, -28)

                                    row.note = API.Text(row, "small", "LEFT")
                                    row.note:SetPoint("TOPLEFT", row.input, "BOTTOMLEFT", 0, -5)
                                    row.note:SetPoint("TOPRIGHT", row.input, "BOTTOMRIGHT", 0, -5)
                                    row.note:SetTextColor(colors.LABEL[1], colors.LABEL[2], colors.LABEL[3])
                                    row.note:SetText("Use <name> to dynamically insert the player's name.")
                                end,
                                update = function(row)
                                    if row.input and not row.input:HasFocus() then
                                        local val = db().whisperMessage
                                        row.input:SetText((type(val) == "string" and val ~= "") and val or DEFAULT_WHISPER)
                                    end
                                end,
                            },
                        },
                    },
                    {
                        label = "Look & Feel",
                        items = {
                            {
                                type = "toggle",
                                key = "showBuffName",
                                label = "Show buff name",
                                desc = "Display the missing buff name next to the player name. Turn off to show only the buff icon and player name.",
                            },
                            {
                                type = "slider",
                                key = "windowWidth",
                                label = "Window width",
                                desc = "Width of the BuffingBuddy window.",
                                min = 170,
                                max = 360,
                                step = 5,
                                unit = "px",
                            },
                            {
                                type = "slider",
                                key = "maxRows",
                                label = "Max visible rows",
                                desc = "Maximum number of players shown before scrolling is enabled.",
                                min = 1,
                                max = 10,
                                step = 1,
                            },
                            {
                                type = "slider",
                                key = "fontSize",
                                label = "Font size",
                                desc = "Size of player names and buff names in the BuffingBuddy window.",
                                min = 9,
                                max = 18,
                                step = 1,
                                unit = "px",
                            },
                            {
                                type = "slider",
                                key = "iconSize",
                                label = "Icon size",
                                desc = "Size of buff icons in the BuffingBuddy window.",
                                min = 12,
                                max = 28,
                                step = 1,
                                unit = "px",
                            },
                        },
                    },
                },
            },
        },
    },
})
