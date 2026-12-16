-- Manages an engine-registered aura sound with automatic deferral across addon restriction windows.
local _, ns = ...
local Aura = ns.Api.Aura

local AuraSoundBinding = {}
ns.AuraSoundBinding = AuraSoundBinding

---@class AuraSoundBindingSpec
---@field spellID integer
---@field unit string|nil  Defaults to "player".
---@field trigger string|nil  Defaults to `Aura.SOUND_TRIGGER_ADDED`.
---@field getSound fun(): (string|integer|nil)  Returns the desired sound path/FileDataID, or nil to unbind.

---@class AuraSoundBinding
---@field Sync fun(self: AuraSoundBinding)
---@field Dispose fun(self: AuraSoundBinding)

---Creates a binding that keeps one `C_UnitAuras.AddAuraSound` registration in sync with `spec.getSound()`.
---Changes attempted while addon restrictions are active are automatically deferred until restrictions lift.
---@param spec AuraSoundBindingSpec
---@return AuraSoundBinding
function AuraSoundBinding.New(spec)
    assert(type(spec) == "table", "AuraSoundBinding.New requires a spec table")
    assert(type(spec.spellID) == "number", "AuraSoundBinding.New requires spellID")
    assert(type(spec.getSound) == "function", "AuraSoundBinding.New requires getSound")

    local spellID = spec.spellID
    local unit = spec.unit or Aura.UNIT_PLAYER
    local trigger = spec.trigger or Aura.SOUND_TRIGGER_ADDED
    local getSound = spec.getSound

    local disposed = false
    ---@type integer|nil
    local registeredSoundID = nil
    ---@type string|integer|nil
    local registeredSound = nil
    local pendingSync = false
    ---@type fun()|nil
    local restrictionUnsub = nil

    local function UnsubscribeRestriction()
        if restrictionUnsub then
            local unsub = restrictionUnsub
            restrictionUnsub = nil
            unsub()
        end
    end

    local Sync

    local function DeferSyncUntilUnrestricted()
        pendingSync = true
        if restrictionUnsub then
            return
        end
        if type(Aura.OnRestrictionChanged) == "function" then
            restrictionUnsub = Aura.OnRestrictionChanged(function()
                if pendingSync and (type(Aura.CanModifyAuraSounds) ~= "function" or Aura.CanModifyAuraSounds()) then
                    UnsubscribeRestriction()
                    Sync()
                end
            end)
        end
    end

    Sync = function()
        pendingSync = false
        local desired = nil
        if not disposed then
            desired = getSound()
        end
        local canModify = type(Aura.CanModifyAuraSounds) ~= "function" or Aura.CanModifyAuraSounds()
        local deferred = false

        if registeredSoundID ~= nil and registeredSound ~= desired then
            if not canModify then
                deferred = true
            elseif type(Aura.RemoveAuraSound) == "function" then
                if Aura.RemoveAuraSound(registeredSoundID) then
                    registeredSoundID = nil
                    registeredSound = nil
                else
                    deferred = true
                end
            else
                registeredSoundID = nil
                registeredSound = nil
            end
        end

        if desired ~= nil and registeredSoundID == nil then
            if not canModify then
                deferred = true
            elseif type(Aura.AddAuraSound) == "function" then
                local soundID = Aura.AddAuraSound(spellID, desired, unit, trigger)
                if soundID ~= nil then
                    registeredSoundID = soundID
                    registeredSound = desired
                else
                    deferred = true
                end
            end
        end

        if deferred then
            DeferSyncUntilUnrestricted()
        else
            UnsubscribeRestriction()
        end
    end

    ---@type AuraSoundBinding
    local binding = {}

    function binding:Sync()
        Sync()
    end

    function binding:Dispose()
        if disposed then
            return
        end
        disposed = true
        Sync()
    end

    return binding
end
