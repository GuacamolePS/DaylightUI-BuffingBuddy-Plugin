local addon, ns = ...
if ns.disabled then return end

local DUI = ns.DUI
local API = ns.API
local db = ns.db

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
        checkOverlapsOnLogin = true,
        debuffEnabled = true,
        debuffInParty = true,
        debuffInRaid = true,
        debuffInCombat = true,
    },
    OnSettingChanged = function(_, key, value)
        if key == "thankWhisper" and value == true and ns.checkOverlaps then
            ns.checkOverlaps(true, true)
        end
    end,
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
                                    return (ns.isPreviewMode and ns.isPreviewMode()) and "Hide Preview" or "Show Preview"
                                end,
                                built = function(_, row)
                                    previewBtnRow = row
                                end,
                                func = function()
                                    if ns.togglePreview then
                                        ns.togglePreview(previewBtnRow)
                                    end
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
                                        hint = ns.DEFAULT_WHISPER,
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
                                        row.input:SetText((type(val) == "string" and val ~= "") and val or ns.DEFAULT_WHISPER)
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
                    {
                        label = "Compatibility",
                        items = {
                            {
                                type = "toggle",
                                key = "checkOverlapsOnLogin",
                                label = "Check for overlapping addons on login",
                                desc = "Warn on login if another addon or module (such as FieldKit Buff Thanks or BuffManners) has an overlapping Buff Thanks feature enabled.",
                            },
                            {
                                type = "button",
                                label = "Check overlaps now",
                                text = "Check Overlaps",
                                desc = "Scan for overlapping features right now and open the selection window if any are found.",
                                func = function()
                                    if ns.checkOverlaps then
                                        ns.checkOverlaps(true, false)
                                    end
                                end,
                            },
                        },
                    },
                },
            },
            {
                id = "debuffing_buddy",
                label = "DebuffingBuddy",
                desc = "Detects nearby players and group/raid members with debuffs your class can dispel.",
                groups = {
                    {
                        label = "Debuffing",
                        items = {
                            {
                                type = "toggle",
                                key = "debuffEnabled",
                                label = "Enable DebuffingBuddy",
                                desc = "Scan nearby allies and group/raid members for dispellable debuffs and show them in the BuffingBuddy window.",
                            },
                            {
                                type = "toggle",
                                key = "debuffInParty",
                                label = "Works in party",
                                desc = "Scan party members for dispellable debuffs while in a party.",
                                disabled = function(get) return get("debuffEnabled") ~= true end,
                            },
                            {
                                type = "toggle",
                                key = "debuffInRaid",
                                label = "Works in raid",
                                desc = "Scan raid members for dispellable debuffs while in a raid group.",
                                disabled = function(get) return get("debuffEnabled") ~= true end,
                            },
                            {
                                type = "toggle",
                                key = "debuffInCombat",
                                label = "Work in combat",
                                desc = "Keep scanning and showing dispellable debuffs during combat, independent of BuffingBuddy's combat setting. Note: Blizzard combat lockdown prevents moving the click-cast overlay between rows mid-combat.",
                                disabled = function(get) return get("debuffEnabled") ~= true end,
                            },
                        },
                    },
                    {
                        label = "Ignore List",
                        desc = "Debuffs on this list are ignored and will not be shown in the BuffingBuddy window.",
                        items = {
                            {
                                type = "custom",
                                label = "Ignored debuffs",
                                height = function(row)
                                    return (row.top or 42) + math.max(1, row.count or 0) * 28 + 8
                                end,
                                build = function(row)
                                    local colors = API.Colors()
                                    row.lines = {}

                                    row.input = API.Input(row, {
                                        hint = "Debuff name or Spell ID",
                                        maxLetters = 80,
                                    })
                                    row.input:SetPoint("TOPLEFT", row, "TOPLEFT", 14, -8)
                                    row.input:SetPoint("TOPRIGHT", row, "TOPRIGHT", -104, -8)

                                    row.addBtn = API.Button(row, "Add", 24)
                                    row.addBtn:SetWidth(80)
                                    row.addBtn:SetPoint("TOPRIGHT", row, "TOPRIGHT", -14, -8)

                                    local function refreshUI()
                                        local panel = DUI.OptionsPanel
                                        if panel and panel.IsShown and panel.IsShown() and panel.Refresh then
                                            panel.Refresh()
                                        end
                                        if ns.refreshWindow then
                                            ns.refreshWindow()
                                        end
                                    end

                                    local function doAdd()
                                        local added, err = ns.addIgnoredDebuff(row.input:GetText())
                                        row.why = err
                                        if added then
                                            row.input:SetText("")
                                        end
                                        refreshUI()
                                    end

                                    row.addBtn:SetScript("OnClick", doAdd)
                                    row.input:SetScript("OnEnterPressed", doAdd)

                                    row.note = API.Text(row, "small", "LEFT")
                                    row.note:SetPoint("TOPLEFT", row, "TOPLEFT", 14, -40)
                                    row.note:SetPoint("TOPRIGHT", row, "TOPRIGHT", -14, -40)
                                    row.note:SetTextColor(colors.WARN[1], colors.WARN[2], colors.WARN[3])
                                    row.note:Hide()

                                    row.list = CreateFrame("Frame", nil, row)
                                    row.empty = API.Text(row.list, "body", "LEFT")
                                    row.empty:SetPoint("TOPLEFT", row.list, "TOPLEFT", 0, -4)
                                    row.empty:SetTextColor(colors.LABEL[1], colors.LABEL[2], colors.LABEL[3])
                                    row.empty:SetText("No ignored debuffs yet.")
                                end,
                                update = function(row)
                                    local colors = API.Colors()
                                    local top = 42 + (row.why and 20 or 0)
                                    row.note:SetText(row.why or "")
                                    row.note:SetShown(row.why ~= nil)

                                    row.list:ClearAllPoints()
                                    row.list:SetPoint("TOPLEFT", row, "TOPLEFT", 14, -top)
                                    row.list:SetPoint("TOPRIGHT", row, "TOPRIGHT", -14, -top)

                                    local entries = ns.getIgnoredDebuffEntries()
                                    for i, entry in ipairs(entries) do
                                        local line = row.lines[i]
                                        if not line then
                                            line = CreateFrame("Frame", nil, row.list)
                                            line:SetHeight(28)

                                            line.icon = line:CreateTexture(nil, "ARTWORK")
                                            line.icon:SetSize(20, 20)
                                            line.icon:SetPoint("LEFT", line, "LEFT", 2, 0)
                                            line.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

                                            line.text = API.Text(line, "body", "LEFT")
                                            line.text:SetPoint("LEFT", line.icon, "RIGHT", 8, 0)
                                            line.text:SetTextColor(colors.VALUE[1], colors.VALUE[2], colors.VALUE[3])

                                            if DUI.Widgets and DUI.Widgets.DeleteButton then
                                                line.delete = DUI.Widgets.DeleteButton(line)
                                            else
                                                line.delete = API.Button(line, "X", 20)
                                                line.delete:SetWidth(24)
                                            end
                                            line.delete:SetPoint("RIGHT", line, "RIGHT", 0, 0)
                                            line.text:SetPoint("RIGHT", line.delete, "LEFT", -8, 0)

                                            line.delete:SetScript("OnClick", function()
                                                ns.removeIgnoredDebuff(line.entryKey)
                                                local panel = DUI.OptionsPanel
                                                if panel and panel.IsShown and panel.IsShown() and panel.Refresh then
                                                    panel.Refresh()
                                                end
                                                if ns.refreshWindow then
                                                    ns.refreshWindow()
                                                end
                                            end)

                                            row.lines[i] = line
                                        end

                                        line:ClearAllPoints()
                                        line:SetPoint("TOPLEFT", row.list, "TOPLEFT", 0, -(i - 1) * 28)
                                        line:SetPoint("TOPRIGHT", row.list, "TOPRIGHT", 0, -(i - 1) * 28)
                                        line.entryKey = entry.key
                                        line.icon:SetTexture(entry.icon or 134400)
                                        if entry.id and not entry.name:find("#" .. tostring(entry.id), 1, true) then
                                            line.text:SetText(entry.name .. " (#" .. tostring(entry.id) .. ")")
                                        else
                                            line.text:SetText(entry.name)
                                        end
                                        line:Show()
                                    end

                                    for i = #entries + 1, #row.lines do
                                        row.lines[i]:Hide()
                                    end

                                    row.count = #entries
                                    row.top = top
                                    row.empty:SetShown(#entries == 0)
                                    row.list:SetHeight(math.max(28, #entries * 28))
                                end,
                            },
                        },
                    },
                },
            },
        },
    },
})
