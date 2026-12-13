local _, ns = ...
local Internals = ns.Modules.Internals("AuraTracker")
local Player = ns.Api.Player
local Spell = ns.Api.Spell
local Activation = Internals.Activation
local L = ns.L

local AuraTracker = ns.Modules.Get("AuraTracker")

local ROLE_LABELS = {
    TANK = L.ROLE_TANK,
    HEALER = L.ROLE_HEALER,
    DAMAGER = L.ROLE_DAMAGER,
}

local MAX_DISPLAY_NAMES = 2

---Display label: unique resolved spell names joined by " / " (capped with " / ..."),
---falling back to spell IDs or a generic untitled label.
---@param trackerId integer
---@return string
function AuraTracker:GetDisplayName(trackerId)
    local spellIds = self:GetSpellIds(trackerId)
    if #spellIds == 0 then
        return L.AURA_TRACKER_UNTITLED
    end
    local names = {}
    local seen = {}
    local truncated = false
    for _, spellId in ipairs(spellIds) do
        local name = Spell.GetName(spellId) or tostring(spellId)
        if not seen[name] then
            seen[name] = true
            if #names >= MAX_DISPLAY_NAMES then
                truncated = true
                break
            end
            names[#names + 1] = name
        end
    end
    if truncated then
        names[#names + 1] = "..."
    end
    return table.concat(names, " / ")
end

---Short label for a tracker's activation scope (e.g. "Always", "Frost", "Mage", "Healer").
---@param trackerId integer
---@return string
function AuraTracker:GetActivationScopeLabel(trackerId)
    local scopeType, target = self:GetActivationScope(trackerId)
    if scopeType == Activation.ALWAYS then
        return L.AURA_TRACKER_SCOPE_ALWAYS
    end
    if scopeType == Activation.SPEC then
        return Player.GetSpecializationName(target) or (target and tostring(target)) or "-"
    end
    if scopeType == Activation.CLASS then
        return Player.GetClassName(target) or (target and tostring(target)) or "-"
    end
    if scopeType == Activation.ROLE then
        return (target and ROLE_LABELS[target]) or (target and tostring(target)) or "-"
    end
    return L.AURA_TRACKER_SCOPE_ALWAYS
end

---Options for configuring activation scope on the current character.
---@return { classFile: string|nil, specializations: PlayerSpecialization[], roles: PlayerRole[] }
function AuraTracker.GetActivationOptions()
    return {
        classFile = Player.GetClassFile(),
        specializations = Player.ListSpecializations(),
        roles = Player.ListRoles(),
    }
end

---Formats remaining seconds for the bar preview: <10 → one decimal, <60 → whole seconds, else m:ss.
---Live duration text uses the matching engine formatter from Api.Aura.GetDurationTextOptions.
---@param seconds number
---@return string
function AuraTracker:FormatRemainingTime(seconds)
    if type(seconds) ~= "number" or seconds ~= seconds or seconds < 0 then
        seconds = 0
    end
    if seconds < 10 then
        -- Floor to 0.1s so countdowns never round up into the next band.
        return string.format("%.1f", math.floor(seconds * 10 + 1e-6) / 10)
    end
    if seconds < 60 then
        return string.format("%d", math.floor(seconds))
    end
    local whole = math.floor(seconds)
    return string.format("%d:%02d", math.floor(whole / 60), whole % 60)
end
