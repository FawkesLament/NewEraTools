local _, ns = ...

local Spell = {}
ns.Api.Spell = Spell

---Calls `callback` when any unit starts a spellcast.
---@param callback fun(unitTarget: string, castGUID: string, spellID: number)
---@return fun()  Unsubscribe.
function Spell.OnCastStart(callback)
    return ns.Api.GameEvents.Listen("UNIT_SPELLCAST_START", callback)
end

---Calls `callback` when any unit stops a spellcast.
---@param callback fun(unitTarget: string, castGUID: string, spellID: number)
---@return fun()  Unsubscribe.
function Spell.OnCastStop(callback)
    return ns.Api.GameEvents.Listen("UNIT_SPELLCAST_STOP", callback)
end

---Calls `callback` when any unit's spellcast is interrupted.
---@param callback fun(unitTarget: string, castGUID: any, spellID: any, interruptedBy: any, castBarID: any)
---@return fun()  Unsubscribe.
function Spell.OnCastInterrupted(callback)
    return ns.Api.GameEvents.Listen("UNIT_SPELLCAST_INTERRUPTED", callback)
end

---Calls `callback` when any unit successfully finishes a spellcast.
---@param callback fun(unitTarget: string, castGUID: string, spellID: number)
---@return fun()  Unsubscribe.
function Spell.OnCastSucceeded(callback)
    return ns.Api.GameEvents.Listen("UNIT_SPELLCAST_SUCCEEDED", callback)
end

---Returns the `notInterruptible` flag for `unit`'s current cast (may be a secret boolean),
---or nil when `unit` is not casting or `UnitCastingInfo` is unavailable.
---@param unit string
---@return any|nil
function Spell.GetCastNotInterruptible(unit)
    if type(unit) ~= "string" or unit == "" then
        return nil
    end
    if type(UnitCastingInfo) ~= "function" then
        return nil
    end
    local _, _, _, _, _, _, _, notInterruptible = UnitCastingInfo(unit)
    return notInterruptible
end

---Calls `callback` when `unit` starts channeling.
---@param unit string
---@param callback fun(unitTarget: string, castGUID: string, spellID: number, castBarID: number|nil)
---@return fun()  Unsubscribe.
function Spell.OnUnitChannelStart(unit, callback)
    return ns.Api.GameEvents.ListenUnit("UNIT_SPELLCAST_CHANNEL_START", unit, function(unitTarget, ...)
        if unitTarget == unit then
            callback(unitTarget, ...)
        end
    end)
end

---Calls `callback` when `unit` stops channeling.
---@param unit string
---@param callback fun(unitTarget: string, castGUID: string, spellID: number, interruptedBy: string|nil, castBarID: number|nil)
---@return fun()  Unsubscribe.
function Spell.OnUnitChannelStop(unit, callback)
    return ns.Api.GameEvents.ListenUnit("UNIT_SPELLCAST_CHANNEL_STOP", unit, function(unitTarget, ...)
        if unitTarget == unit then
            callback(unitTarget, ...)
        end
    end)
end

-- spellId -> texture path/file id, or false when looked up and missing.
local textureCache = {}

---@param spellId any
---@return integer|nil
local function NormalizeSpellId(spellId)
    if type(spellId) ~= "number" or spellId <= 0 then
        return nil
    end
    local id = math.floor(spellId)
    if id ~= spellId then
        return nil
    end
    return id
end

---Localized spell name, or nil when the ID is unknown / unavailable.
---@param spellId integer
---@return string|nil
function Spell.GetName(spellId)
    local id = NormalizeSpellId(spellId)
    if not id then
        return nil
    end

    if not C_Spell or not C_Spell.GetSpellName then
        return nil
    end

    local name = C_Spell.GetSpellName(id)
    if type(name) == "string" and name ~= "" then
        return name
    end
    return nil
end

---Spell icon texture (file id or path), or nil when the ID is unknown / unavailable.
---Results are cached so list/header refreshes do not repeat game lookups.
---@param spellId integer
---@return integer|string|nil
function Spell.GetTexture(spellId)
    local id = NormalizeSpellId(spellId)
    if not id then
        return nil
    end

    local cached = textureCache[id]
    if cached ~= nil then
        if cached == false then
            return nil
        end
        return cached
    end

    local texture
    if C_Spell and C_Spell.GetSpellTexture then
        texture = C_Spell.GetSpellTexture(id)
    elseif GetSpellInfo then
        local _, _, icon = GetSpellInfo(id)
        texture = icon
    end

    if (type(texture) == "number" and texture > 0) or (type(texture) == "string" and texture ~= "") then
        textureCache[id] = texture
        return texture
    end

    textureCache[id] = false
    return nil
end

-- Class default interrupt. Specs whose interrupt differs live in INTERRUPT_SPELLS_BY_SPEC.
local INTERRUPT_SPELLS = {
    DEATHKNIGHT = 47528,
    DEMONHUNTER = 183752,
    DRUID = 106839,
    EVOKER = 351338,
    HUNTER = 147362,
    MAGE = 2139,
    MONK = 116705,
    PALADIN = 96231,
    PRIEST = 15487,
    ROGUE = 1766,
    SHAMAN = 57994,
    WARLOCK = 119914,
    WARRIOR = 6552,
}

local INTERRUPT_SPELLS_BY_SPEC = {
    [102] = 78675, -- Balance Druid: Solar Beam
    [255] = 187707, -- Survival Hunter: Muzzle
    [266] = 19647, -- Demon Warlock: Spell Lock
}

---@param spellId integer
---@return boolean
function Spell.IsKnownByPlayerOrPet(spellId)
    local isKnown = C_SpellBook and C_SpellBook.IsSpellKnown
    if not isKnown then
        return false
    end
    if isKnown(spellId) then
        return true
    end

    local petBank = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Pet
    return petBank and isKnown(spellId, petBank)
end

---Localized name of the player's interrupt spell, or nil when none is mapped.
---@return string|nil
function Spell.GetInterruptName()
    local specId = ns.Api.Player.GetSpecializationId()
    local spellId = specId and INTERRUPT_SPELLS_BY_SPEC[specId]
    if not spellId then
        local classFile = ns.Api.Player.GetClassFile()
        spellId = classFile and INTERRUPT_SPELLS[classFile]
    end
    if not spellId then
        return nil
    end
    return Spell.GetName(spellId)
end
