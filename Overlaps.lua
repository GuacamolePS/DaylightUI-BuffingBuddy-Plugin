local addon, ns = ...
if ns.disabled then return end

local DUI = ns.DUI
local API = ns.API
local db = ns.db
local getSetting = ns.getSetting

local function isAddonLoaded(name)
    if C_AddOns and C_AddOns.IsAddOnLoaded then
        return C_AddOns.IsAddOnLoaded(name) == true
    end
    return IsAddOnLoaded and IsAddOnLoaded(name) == true
end

local function disableStandaloneAddon(name)
    local player = UnitName("player")
    if C_AddOns and C_AddOns.DisableAddOn then
        C_AddOns.DisableAddOn(name, player)
        return true, true
    end
    if DisableAddOn then
        DisableAddOn(name, player)
        return true, true
    end
    return false, false
end

local function getStandaloneMannersPrompt()
    local ace = LibStub and LibStub("AceAddon-3.0", true)
    local instance = ace and ace:GetAddon("Manners", true)
    local prompt = instance and instance.db and instance.db.profile and instance.db.profile.prompt
    if type(prompt) == "table" and (type(prompt.thankEmote) == "boolean" or type(prompt.thankWhisper) == "boolean") then
        return prompt
    end
    return nil
end

local OVERLAP_CATEGORIES = {
    {
        id = "buff_thanks",
        feature = "Buff Thanks",
        isOursOn = function()
            return getSetting("thankWhisper") == true
        end,
        setOurs = function(on)
            DUI:Set(addon, "thankWhisper", on == true)
        end,
        peers = {
            {
                id = "fieldkit_thanks",
                label = "FieldKit",
                desc = "FieldKit (Buff Thanks)",
                isActive = function()
                    return isAddonLoaded("DaylightFieldKit") and DUI:Get("DaylightFieldKitBuffThanks", "enabled") == true
                end,
                disable = function()
                    return DUI:Set("DaylightFieldKitBuffThanks", "enabled", false), false
                end,
            },
            {
                id = "essentials_thanks",
                label = "Essentials",
                desc = "Glowey's Essentials (Buff Manners)",
                isActive = function()
                    if not isAddonLoaded("DaylightEssentials") then return false end
                    if DUI:Get("DaylightEssentials", "buffManners.enabled") ~= true then return false end
                    local say = DUI:Get("DaylightEssentials", "buffManners.say")
                    return DUI:Get("DaylightEssentials", "buffManners.buffedYou") == true
                        or DUI:Get("DaylightEssentials", "buffManners.emote") == true
                        or say == "say" or say == "whisper"
                end,
                disable = function()
                    local ok = DUI:Set("DaylightEssentials", "buffManners.buffedYou", false)
                    DUI:Set("DaylightEssentials", "buffManners.emote", false)
                    DUI:Set("DaylightEssentials", "buffManners.say", "off")
                    return ok, false
                end,
            },
            {
                id = "buffmanners_addon",
                label = "BuffManners",
                desc = "BuffManners",
                needsReload = true,
                isActive = function()
                    return isAddonLoaded("BuffManners")
                end,
                disable = function()
                    return disableStandaloneAddon("BuffManners")
                end,
            },
            {
                id = "manners_addon",
                label = "Manners",
                desc = "Manners",
                isActive = function()
                    if not isAddonLoaded("Manners") then return false end
                    local prompt = getStandaloneMannersPrompt()
                    if prompt then
                        return prompt.thankEmote == true or prompt.thankWhisper == true
                    end
                    return true
                end,
                needsReload = function()
                    return getStandaloneMannersPrompt() == nil
                end,
                disable = function()
                    local prompt = getStandaloneMannersPrompt()
                    if prompt then
                        prompt.thankEmote = false
                        prompt.thankWhisper = false
                        return true, false
                    end
                    return disableStandaloneAddon("Manners")
                end,
            },
        },
    },
}

local OVERLAP_W = 460
local OVERLAP_ROW_H = 54
local overlapFrame
local overlapRows = {}
local activeOverlaps = {}
local pendingOverlapCheck = false
local pendingOverlapIncludeIgnored = false

local function collectOverlaps(includeIgnored)
    local ignored = (not includeIgnored and type(db().ignoredOverlaps) == "table") and db().ignoredOverlaps or {}
    local found = {}
    for _, cat in ipairs(OVERLAP_CATEGORIES) do
        if cat.isOursOn() then
            local activePeers = {}
            for _, peer in ipairs(cat.peers) do
                if not ignored[peer.id] and peer.isActive() then
                    activePeers[#activePeers + 1] = peer
                end
            end
            if #activePeers > 0 then
                found[#found + 1] = {
                    cat = cat,
                    peers = activePeers,
                    pick = "ours",
                }
            end
        end
    end
    return found
end

local function doesSelectionNeedReload()
    for _, item in ipairs(activeOverlaps) do
        for _, peer in ipairs(item.peers) do
            if item.pick ~= peer.id then
                local nr = type(peer.needsReload) == "function" and peer.needsReload() or (peer.needsReload == true)
                if nr then return true end
            end
        end
    end
    return false
end

local function updateOverlapApplyButton()
    if not overlapFrame or not overlapFrame.applyBtn then return end
    local text = doesSelectionNeedReload() and "Apply & Reload" or "Apply"
    overlapFrame.applyBtn.text:SetText(text)
    if overlapFrame.applyBtn.FitWidth then
        overlapFrame.applyBtn.FitWidth(110)
    end
end

local function paintOverlapRow(line)
    for _, chip in ipairs(line.chips) do
        if chip:IsShown() then
            chip.SetOn(chip.key == line.item.pick)
        end
    end
    updateOverlapApplyButton()
end

local function ensureOverlapChip(line, idx)
    local chip = line.chips[idx]
    if chip then return chip end
    chip = API.Chip(line, "")
    chip:SetScript("OnClick", function(b)
        line.item.pick = b.key
        paintOverlapRow(line)
    end)
    line.chips[idx] = chip
    return chip
end

local function ensureOverlapFrame()
    if overlapFrame then return overlapFrame end

    local f = CreateFrame("Frame", "BuffingBuddyOverlapFrame", UIParent)
    f:SetSize(OVERLAP_W, 240)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 80)
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self) self:StartMoving() end)
    f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    f:Hide()
    tinsert(UISpecialFrames, "BuffingBuddyOverlapFrame")

    f.topLineFrame = CreateFrame("Frame", nil, f)
    f.topLineFrame:SetAllPoints(f)
    f.topLineFrame:EnableMouse(false)
    f.topLine = f.topLineFrame:CreateTexture(nil, "OVERLAY", nil, 7)
    f.topLine:SetTexture("Interface\\Buttons\\WHITE8X8")

    local colors = API.Colors()

    f.title = API.Text(f, "head", "LEFT")
    f.title:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -14)
    f.title:SetTextColor(colors.TITLE[1], colors.TITLE[2], colors.TITLE[3])
    f.title:SetText("BuffingBuddy - Overlapping Features")

    f.closeBtn = API.Close(f, function() f:Hide() end)
    f.closeBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -10, -10)

    f.desc = API.Text(f, "body", "LEFT")
    f.desc:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -6)
    f.desc:SetPoint("TOPRIGHT", f, "TOPRIGHT", -16, -38)
    f.desc:SetWordWrap(true)
    f.desc:SetTextColor(colors.TEXT[1], colors.TEXT[2], colors.TEXT[3])
    f.desc:SetText("These enabled features overlap with BuffingBuddy. Select which one you want to keep for each:")

    f.topRule = API.Rule(f)
    f.topRule:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -76)
    f.topRule:SetPoint("TOPRIGHT", f, "TOPRIGHT", -14, -76)

    f.holder = CreateFrame("Frame", nil, f)
    f.holder:SetPoint("TOPLEFT", f.topRule, "BOTTOMLEFT", 0, -8)
    f.holder:SetPoint("TOPRIGHT", f.topRule, "BOTTOMRIGHT", 0, -8)

    f.bottomRule = API.Rule(f)
    f.bottomRule:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 14, 50)
    f.bottomRule:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -14, 50)

    f.applyBtn = API.Button(f, "Apply", 26)
    f.applyBtn:SetWidth(110)
    f.applyBtn:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -16, 14)
    API.MainButton(f.applyBtn, true)
    f.applyBtn:SetScript("OnClick", function()
        if InCombatLockdown() then return end
        local needReload = false
        for _, item in ipairs(activeOverlaps) do
            if item.pick == "ours" then
                for _, peer in ipairs(item.peers) do
                    local _, rel = peer.disable()
                    if rel then needReload = true end
                end
            else
                item.cat.setOurs(false)
                for _, peer in ipairs(item.peers) do
                    if peer.id ~= item.pick then
                        local _, rel = peer.disable()
                        if rel then needReload = true end
                    end
                end
            end
        end
        f:Hide()
        local panel = DUI.OptionsPanel
        if panel and panel.IsShown and panel.IsShown() and panel.Refresh then
            panel.Refresh()
        end
        if ns.refreshWindow then
            ns.refreshWindow()
        end
        if needReload and ReloadUI then
            ReloadUI()
        end
    end)

    f.keepBtn = API.Button(f, "Keep Both", 26)
    f.keepBtn:SetWidth(110)
    f.keepBtn:SetPoint("RIGHT", f.applyBtn, "LEFT", -8, 0)
    f.keepBtn:SetScript("OnClick", function()
        local t = db()
        t.ignoredOverlaps = type(t.ignoredOverlaps) == "table" and t.ignoredOverlaps or {}
        for _, item in ipairs(activeOverlaps) do
            for _, peer in ipairs(item.peers) do
                t.ignoredOverlaps[peer.id] = true
            end
        end
        f:Hide()
    end)

    overlapFrame = f
    return f
end

local function showOverlapWindow(overlaps)
    if InCombatLockdown() then
        pendingOverlapCheck = true
        return
    end
    local f = ensureOverlapFrame()
    activeOverlaps = overlaps

    local colors = API.Colors()
    local cardColors = API.CardColors and API.CardColors()
    local totalPeers = 0

    for i, item in ipairs(overlaps) do
        local line = overlapRows[i]
        if not line then
            line = CreateFrame("Frame", nil, f.holder)
            line:SetHeight(OVERLAP_ROW_H)

            line.bg = line:CreateTexture(nil, "BACKGROUND")
            line.bg:SetAllPoints()
            line.bg:SetTexture("Interface\\Buttons\\WHITE8X8")

            line.title = API.Text(line, "body", "LEFT")
            line.title:SetPoint("TOPLEFT", line, "TOPLEFT", 10, -8)

            line.sub = API.Text(line, "small", "LEFT")
            line.sub:SetPoint("TOPLEFT", line.title, "BOTTOMLEFT", 0, -3)

            line.chips = {}
            overlapRows[i] = line
        end

        line.item = item
        line:ClearAllPoints()
        line:SetPoint("TOPLEFT", f.holder, "TOPLEFT", 0, -(i - 1) * OVERLAP_ROW_H)
        line:SetPoint("TOPRIGHT", f.holder, "TOPRIGHT", 0, -(i - 1) * OVERLAP_ROW_H)

        if i % 2 == 0 then
            if cardColors and cardColors.card then
                line.bg:SetVertexColor(cardColors.card[1], cardColors.card[2], cardColors.card[3], 0.55)
            else
                line.bg:SetVertexColor(1, 1, 1, 0.04)
            end
            line.bg:Show()
        else
            line.bg:Hide()
        end

        line.title:SetTextColor(colors.VALUE[1], colors.VALUE[2], colors.VALUE[3])
        line.title:SetText(item.cat.feature)

        local peerNames = {}
        for _, peer in ipairs(item.peers) do
            peerNames[#peerNames + 1] = peer.desc
            totalPeers = totalPeers + 1
        end
        line.sub:SetTextColor(colors.LABEL[1], colors.LABEL[2], colors.LABEL[3])
        line.sub:SetText("Overlaps with " .. table.concat(peerNames, ", "))

        local picks = { { key = "ours", text = "BuffingBuddy" } }
        for _, peer in ipairs(item.peers) do
            picks[#picks + 1] = { key = peer.id, text = peer.label }
        end

        local prev
        for j = #picks, 1, -1 do
            local chip = ensureOverlapChip(line, j)
            chip.key = picks[j].key
            chip.text:SetText(picks[j].text)
            if chip.FitWidth then chip.FitWidth() end
            chip:ClearAllPoints()
            if prev then
                chip:SetPoint("RIGHT", prev, "LEFT", -6, 0)
            else
                chip:SetPoint("RIGHT", line, "RIGHT", -10, 0)
            end
            chip:Show()
            prev = chip
        end
        for j = #picks + 1, #line.chips do
            line.chips[j]:Hide()
        end
        if prev then
            line.sub:SetPoint("RIGHT", prev, "LEFT", -8, 0)
        else
            line.sub:SetPoint("RIGHT", line, "RIGHT", -10, 0)
        end

        line:Show()
        paintOverlapRow(line)
    end

    for i = #overlaps + 1, #overlapRows do
        overlapRows[i]:Hide()
    end

    local listHeight = #overlaps * OVERLAP_ROW_H
    f.holder:SetHeight(listHeight)
    f:SetSize(OVERLAP_W, 84 + listHeight + 60)

    f.keepBtn.text:SetText(totalPeers > 1 and "Keep All" or "Keep Both")
    if f.keepBtn.FitWidth then f.keepBtn.FitWidth(100) end
    updateOverlapApplyButton()

    ns.applyWindowChrome(f, f.topLineFrame, f.topLine)
    f:Show()
    f:Raise()
end

function ns.checkOverlaps(includeIgnored, silent)
    if InCombatLockdown() then
        pendingOverlapCheck = true
        if includeIgnored then
            pendingOverlapIncludeIgnored = true
        end
        if not silent and DUI.Print then
            DUI.Print("BuffingBuddy: Cannot open overlap check during combat.")
        end
        return false
    end
    local overlaps = collectOverlaps(includeIgnored == true)
    if #overlaps == 0 then
        if not silent then
            if DUI.Print then
                DUI.Print("BuffingBuddy: No overlapping features detected.")
            else
                print("|cff59d1f2BuffingBuddy:|r No overlapping features detected.")
            end
        end
        return false
    end
    showOverlapWindow(overlaps)
    return true
end

local loginOverlapTries = 0
function ns.runLoginOverlapCheck()
    if getSetting("checkOverlapsOnLogin") == false then return end
    if DUI.InstallerUI and DUI.InstallerUI.IsShown and DUI.InstallerUI.IsShown() then
        loginOverlapTries = loginOverlapTries + 1
        if loginOverlapTries < 12 then
            C_Timer.After(5, ns.runLoginOverlapCheck)
        end
        return
    end
    ns.checkOverlaps(false, true)
end

function ns.onOverlapCombatStart()
    if overlapFrame and overlapFrame:IsShown() then
        overlapFrame:Hide()
        pendingOverlapCheck = true
    end
end

function ns.onOverlapCombatEnd()
    if pendingOverlapCheck then
        local inc = pendingOverlapIncludeIgnored
        pendingOverlapCheck = false
        pendingOverlapIncludeIgnored = false
        ns.checkOverlaps(inc, true)
    end
end

if DUI.On then
    DUI.On("SettingChanged", function(scope, key, value)
        if getSetting("thankWhisper") ~= true then return end
        if (scope == "DaylightFieldKitBuffThanks" and key == "enabled" and value == true)
            or (scope == "DaylightEssentials" and type(key) == "string" and key:match("^buffManners")
                and (value == true or value == "say" or value == "whisper")) then
            ns.checkOverlaps(true, true)
        end
    end)
end
