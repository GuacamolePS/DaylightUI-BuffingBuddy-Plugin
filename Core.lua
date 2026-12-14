local addon, ns = ...
local DUI = DaylightUI
local API = DUI and DUI.API
if not API or API.major ~= 1 then
    ns.disabled = true
    return
end

DUI:RegisterPlugin(addon, {
    needs = { 1, 18 },
    formerly = "DaylightUI_BuffingBuddy",
    icon = "Interface\\AddOns\\BuffingBuddy\\Media\\icon.png",
    color = { 0.35, 0.82, 0.95 },
    short = "BuffingBuddy",
    blurb = "Detects nearby allies in range missing your class buffs.",
})

local me = API.For(addon)

ns.DUI = DUI
ns.API = API
ns.me = me

ns.SCAN_INTERVAL = 0.5
ns.CARD_CUT = 12
ns.SUPPRESS_COOLDOWN = 120 -- 2 minutes after "more powerful spell" error
ns.DEFAULT_WHISPER = "Hi <name>, thank you so much for the buff!"

ns.suppressedUntil = {}
ns.lastClicked = nil

-- Shared unit list: friendly nameplates and target/mouseover/focus (solo/outside group only).
local SCAN_UNITS = {}
for i = 1, 40 do SCAN_UNITS[#SCAN_UNITS + 1] = "nameplate" .. i end
SCAN_UNITS[#SCAN_UNITS + 1] = "target"
SCAN_UNITS[#SCAN_UNITS + 1] = "mouseover"
SCAN_UNITS[#SCAN_UNITS + 1] = "focus"
ns.SCAN_UNITS = SCAN_UNITS

local function isSecret(val)
    return issecretvalue and issecretvalue(val)
end
ns.isSecret = isSecret

local function db()
    if type(BuffingBuddyDB) ~= "table" then
        BuffingBuddyDB = {}
    end
    return BuffingBuddyDB
end
ns.db = db

local function getSetting(key)
    return API.GetSetting(addon, key)
end
ns.getSetting = getSetting

function ns.isSpellLearned(id)
    if IsSpellKnown and IsSpellKnown(id) then return true end
    if C_SpellBook and C_SpellBook.IsSpellInSpellBook and Enum and Enum.SpellBookSpellBank then
        return C_SpellBook.IsSpellInSpellBook(id, Enum.SpellBookSpellBank.Player)
    end
    return false
end

function ns.getSpellName(id)
    if C_Spell and C_Spell.GetSpellName then
        return C_Spell.GetSpellName(id)
    end
    return nil
end

function ns.getSpellIcon(id)
    if C_Spell and C_Spell.GetSpellTexture then
        return C_Spell.GetSpellTexture(id)
    end
    return nil
end

function ns.getSpellLevelLearned(id)
    if C_Spell and C_Spell.GetSpellLevelLearned then
        return C_Spell.GetSpellLevelLearned(id)
    end
    if GetSpellLevelLearned then
        return GetSpellLevelLearned(id)
    end
    return nil
end

function ns.getSpellCastText(id, baseName)
    local sub = C_Spell and C_Spell.GetSpellSubtext and C_Spell.GetSpellSubtext(id)
    if type(sub) == "string" and sub ~= "" then
        return baseName .. "(" .. sub .. ")"
    end
    return baseName
end

function ns.isInRange(spell, unit)
    if unit == "player" or UnitIsUnit(unit, "player") then
        return true
    end
    if C_Spell and C_Spell.IsSpellInRange then
        local ok, res = pcall(C_Spell.IsSpellInRange, spell.spellID, unit)
        if ok and not isSecret(res) and res ~= nil then
            return res == true
        end
    end
    if IsSpellInRange and spell.spellName then
        local ok, res = pcall(IsSpellInRange, spell.spellName, unit)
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

function ns.applyWindowChrome(target, lineFrame, lineTex)
    API.Skin(target, { window = true, cornerPx = 0, noBevel = true })
    if DUI.Style and DUI.Style.CutShell then
        DUI.Style.CutShell(target, ns.CARD_CUT)
    end
    local one = (DUI.Pixel and DUI.Pixel.Px) and DUI.Pixel.Px(target, 1) or 1
    local topLineH = API.LINE or 2
    lineFrame:SetFrameLevel(target:GetFrameLevel() + 12)
    lineTex:ClearAllPoints()
    lineTex:SetPoint("TOPLEFT", target, "TOPLEFT", one, -one)
    lineTex:SetPoint("TOPRIGHT", target, "TOPRIGHT", -one, -one)
    lineTex:SetHeight(topLineH)
    local _, playerClass = UnitClass("player")
    local cr, cg, cb = API.ClassColor(playerClass)
    if cr then
        lineTex:SetVertexColor(cr, cg, cb, 1)
    else
        local rAcc, gAcc, bAcc = API.Accent()
        lineTex:SetVertexColor(rAcc, gAcc, bAcc, 1)
    end
end

local function isMorePowerfulError(msg)
    if type(msg) ~= "string" or isSecret(msg) then return false end
    if SPELL_FAILED_AURA_BOUNCED and msg == SPELL_FAILED_AURA_BOUNCED then return true end
    return msg:lower():find("more powerful", 1, true) ~= nil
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

events:SetScript("OnEvent", function(_, event, arg1, arg2)
    if event == "PLAYER_LOGIN" then
        if ns.restorePosition then ns.restorePosition() end
        if ns.rebuildKnownBuffs then ns.rebuildKnownBuffs() end
        if ns.rebuildKnownDispels then ns.rebuildKnownDispels() end
        if ns.refreshWindow then ns.refreshWindow() end
        if getSetting("checkOverlapsOnLogin") ~= false and ns.runLoginOverlapCheck then
            C_Timer.After(3.5, ns.runLoginOverlapCheck)
        end
    elseif event == "PLAYER_REGEN_DISABLED" then
        if ns.onOverlapCombatStart then ns.onOverlapCombatStart() end
        if ns.refreshWindow then ns.refreshWindow() end
    elseif event == "PLAYER_REGEN_ENABLED" then
        if ns.onOverlapCombatEnd then ns.onOverlapCombatEnd() end
        if ns.refreshWindow then ns.refreshWindow() end
    elseif event == "SPELLS_CHANGED" then
        if ns.rebuildKnownBuffs then ns.rebuildKnownBuffs() end
        if ns.rebuildKnownDispels then ns.rebuildKnownDispels() end
        if ns.refreshWindow then ns.refreshWindow() end
    elseif event == "UNIT_AURA" and arg1 == "player" then
        if ns.handlePlayerAuraUpdate then ns.handlePlayerAuraUpdate(arg2) end
    elseif event == "UI_ERROR_MESSAGE" then
        if ns.lastClicked and (GetTime() - ns.lastClicked.time) <= 1.5 and isMorePowerfulError(arg2) then
            ns.suppressedUntil[ns.lastClicked.guid .. ":" .. ns.lastClicked.spellID] = GetTime() + ns.SUPPRESS_COOLDOWN
            ns.lastClicked = nil
            if ns.refreshWindow then ns.refreshWindow() end
        end
    else
        if ns.refreshWindow then ns.refreshWindow() end
    end
end)

C_Timer.NewTicker(ns.SCAN_INTERVAL, function()
    if ns.refreshWindow then
        ns.refreshWindow()
    end
end)

me.RegisterCommand("buffingbuddy", function(msg)
    if type(msg) == "string" and msg:lower():match("^%s*overlaps?%s*$") then
        if ns.checkOverlaps then
            ns.checkOverlaps(true, false)
        end
        return
    end
    if ns.togglePreview then
        ns.togglePreview()
    end
end, "Toggle BuffingBuddy preview window")
