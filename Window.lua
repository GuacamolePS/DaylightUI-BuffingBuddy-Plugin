local _, ns = ...
if ns.disabled then return end

local API = ns.API
local db = ns.db
local getSetting = ns.getSetting

local MAX_VISIBLE = 3
local DEFAULT_ROW_HEIGHT = 24
local HEADER_HEIGHT = 22
local PAD_X = 8
local PAD_BOTTOM = 6
local DEFAULT_WIDTH = 210
local MIN_WIDTH = 170

local previewMode = false
local previewSamples = {}

function ns.isPreviewMode()
    return previewMode
end

local function getLayoutMetrics()
    local fontSize = tonumber(getSetting("fontSize")) or 12
    local iconSize = tonumber(getSetting("iconSize")) or 18
    local rowH = math.max(DEFAULT_ROW_HEIGHT, iconSize + 6, fontSize + 10)
    local frameW = math.max(MIN_WIDTH, tonumber(getSetting("windowWidth")) or DEFAULT_WIDTH)
    local maxRows = math.max(1, tonumber(getSetting("maxRows")) or MAX_VISIBLE)
    return frameW, rowH, fontSize, iconSize, maxRows
end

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

function ns.restorePosition()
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

local topLineFrame = CreateFrame("Frame", nil, frame)
topLineFrame:SetAllPoints(frame)
topLineFrame:SetFrameLevel(frame:GetFrameLevel() + 12)
topLineFrame:EnableMouse(false)

local topLine = topLineFrame:CreateTexture(nil, "OVERLAY", nil, 7)
topLine:SetTexture("Interface\\Buttons\\WHITE8X8")
topLine:SetHeight(API.LINE or 2)

local function applyFrameChrome()
    ns.applyWindowChrome(frame, topLineFrame, topLine)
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
            ns.lastClicked = {
                guid = row.data.guid,
                spellID = row.data.spellID,
                time = GetTime(),
            }
        end
    end,
})

local function isDirectUnit(unit)
    if type(unit) ~= "string" then return false end
    if unit == "player" or unit == "target" or unit == "focus" then return true end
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

function ns.refreshWindow()
    if previewMode then
        applyEntries(previewSamples)
        return
    end
    local entries = {}
    if ns.shouldRunNow and ns.shouldRunNow() then
        for _, item in ipairs(ns.scanMissingBuffs()) do
            entries[#entries + 1] = item
        end
    end
    if ns.shouldDebuffNow and ns.shouldDebuffNow() then
        for _, item in ipairs(ns.scanDispellableDebuffs()) do
            entries[#entries + 1] = item
        end
    end
    if #entries == 0 then
        if caster then caster.Hide() end
        frame:Hide()
        return
    end
    applyEntries(entries)
end

function ns.togglePreview(rowRef)
    previewMode = not previewMode
    if previewMode and ns.buildPreviewSamples then
        previewSamples = ns.buildPreviewSamples()
    end
    ns.refreshWindow()
    if rowRef and rowRef.Refresh then
        rowRef.Refresh()
    end
end
