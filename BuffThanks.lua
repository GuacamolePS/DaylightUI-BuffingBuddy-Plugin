local _, ns = ...
if ns.disabled then return end

local db = ns.db
local isSecret = ns.isSecret
local getSetting = ns.getSetting

local WHISPER_COOLDOWN = 300 -- 5 minutes
local lastThanked = {}

-- Thank-you whisper handler when another player buffs us.
function ns.handlePlayerAuraUpdate(updateInfo)
    if not getSetting("thankWhisper") then return end
    if IsInInstance() then return end
    if not getSetting("whisperInCombat") and (InCombatLockdown() or UnitAffectingCombat("player")) then return end
    if isSecret(updateInfo) or type(updateInfo) ~= "table" then return end
    if isSecret(updateInfo.addedAuras) or type(updateInfo.addedAuras) ~= "table" then return end

    local now = GetTime()
    local allBuffIDs = ns.ALL_BUFF_IDS
    for _, aura in ipairs(updateInfo.addedAuras) do
        if type(aura) == "table" and not isSecret(aura) then
            local src = not isSecret(aura.sourceUnit) and aura.sourceUnit or nil
            local spellId = not isSecret(aura.spellId) and aura.spellId or nil
            local duration = not isSecret(aura.duration) and aura.duration or 0
            local isHelpful = not isSecret(aura.isHelpful) and aura.isHelpful or false
            local isRealBuff = (spellId and allBuffIDs and allBuffIDs[spellId])
                or (isHelpful and type(duration) == "number" and duration >= 120)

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
                            tpl = ns.DEFAULT_WHISPER
                        end
                        local msg = tpl:gsub("<name>", function() return displayName end)
                        SendChatMessage(msg, "WHISPER", nil, fullName)
                    end
                end
            end
        end
    end
end
