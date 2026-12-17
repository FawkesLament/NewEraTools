local _, ns = ...

local Aura = {}
ns.Api.Aura = Aura

Aura.UNIT_PLAYER = "player"
Aura.UNIT_TARGET = "target"
Aura.UNIT_FOCUS = "focus"
Aura.FILTER_HELPFUL = "HELPFUL"
Aura.FILTER_HARMFUL = "HARMFUL"

local SUPPORTED_SOURCES = {
    [Aura.UNIT_PLAYER] = { [Aura.FILTER_HELPFUL] = true },
    [Aura.UNIT_TARGET] = { [Aura.FILTER_HARMFUL] = true },
    [Aura.UNIT_FOCUS] = { [Aura.FILTER_HARMFUL] = true },
}

---Player buffs, target debuffs, and focus debuffs. Other pairs are not tracked yet.
---@param unit string
---@param auraType string
---@return boolean
function Aura.IsSupportedSource(unit, auraType)
    local auraTypes = SUPPORTED_SOURCES[unit]
    return auraTypes ~= nil and auraTypes[auraType] == true
end

---Whether includeSpellIDs may be left active for this unit without admitting other auras.
---WoW 12.1.0 skips spell-ID matching for harmful auras on assistable units and then keeps
---every other debuff. Later builds reject those auras instead. Either way, a friendly
---target/focus must not keep a HARMFUL slot enabled.
---@param unit string
---@param auraType string
---@return boolean
function Aura.CanApplyIncludeSpellFilter(unit, auraType)
    if not Aura.IsSupportedSource(unit, auraType) then
        return false
    end
    if not ns.Api.Unit.Exists(unit) then
        return false
    end
    if auraType == Aura.FILTER_HARMFUL then
        return ns.Api.Unit.CanPlayerAssist(unit) == false
    end
    return true
end

---Target, focus, and reaction changes. AuraContainer already consumes UNIT_AURA for the bound
---token; it does not rebuild when the same token points at a new unit.
---The callback receives the event name and, for unit events, the registered unit token.
---@param callback fun(event: string, unit: string|nil)
function Aura.OnUnitContextChanged(callback)
    local GameEvents = ns.Api.GameEvents
    GameEvents.Listen("PLAYER_TARGET_CHANGED", function()
        callback("PLAYER_TARGET_CHANGED")
    end)
    GameEvents.Listen("PLAYER_FOCUS_CHANGED", function()
        callback("PLAYER_FOCUS_CHANGED")
    end)
    for _, unit in ipairs({ Aura.UNIT_PLAYER, Aura.UNIT_TARGET, Aura.UNIT_FOCUS }) do
        GameEvents.ListenUnit("UNIT_FACTION", unit, function()
            callback("UNIT_FACTION", unit)
        end)
        GameEvents.ListenUnit("UNIT_FLAGS", unit, function()
            callback("UNIT_FLAGS", unit)
        end)
    end
end

local ADDON_NAME = "Blizzard_AuraContainer"

---@param value any
---@return boolean
local function IsSecret(value)
    if issecretvalue and issecretvalue(value) then
        return true
    end
    if issecret and issecret(value) then
        return true
    end
    return false
end

---Whether tainted code may call methods on this widget.
---AuraContainer applies `DenyTaintedAccessWhenAurasAreSecret` after `initializeFrame`, so a
---later tainted `SetSize` on the slot button errors while aura data is secret. Untainted
---callers (and frames that do not deny access) still pass.
---@param object table|nil
---@return boolean
function Aura.CanAccessObject(object)
    if type(object) ~= "table" then
        return false
    end
    if type(object.CanBeAccessedInContext) == "function" then
        local ok, canAccess = pcall(object.CanBeAccessedInContext, object)
        if not ok or IsSecret(canAccess) or canAccess ~= true then
            return false
        end
        return true
    end
    if type(object.IsForbidden) == "function" then
        local ok, forbidden = pcall(object.IsForbidden, object)
        if not ok or IsSecret(forbidden) or forbidden == true then
            return false
        end
    end
    -- Slot buttons on older builds may omit CanBeAccessedInContext. The same secrecy
    -- rule still blocks tainted geometry once the container has restricted the frame.
    if not (issecure and issecure()) and C_Secrets and C_Secrets.ShouldAurasBeSecret then
        local ok, secret = pcall(C_Secrets.ShouldAurasBeSecret)
        if not ok or IsSecret(secret) or secret == true then
            return false
        end
    end
    return true
end

-- Cached text options; rebuilt only if formatter creation fails on first try.
local durationTextOptions
local calloutDurationTextOptions
local applicationCountOptions
local calloutApplicationCountOptions

---Loads Blizzard's AuraContainer UI package when needed.
---@return boolean
function Aura.EnsureLoaded()
    if not C_AddOns then
        return false
    end
    if C_AddOns.IsAddOnLoaded(ADDON_NAME) then
        return true
    end
    local loaded = C_AddOns.LoadAddOn(ADDON_NAME)
    return loaded == true
end

---Whether the 12.1 AuraContainer sorting globals are available after loading.
---@return boolean
function Aura.IsSupported()
    if not Aura.EnsureLoaded() then
        return false
    end
    return type(AuraContainerSortMethod) == "table"
        and AuraContainerSortMethod.Expiration ~= nil
        and type(AuraContainerSortDirection) == "table"
        and AuraContainerSortDirection.Normal ~= nil
        and Enum ~= nil
        and Enum.StatusBarTimerDirection ~= nil
        and Enum.StatusBarTimerDirection.RemainingTime ~= nil
end

---Fresh candidateFilters table keyed by spell ID (engine may mutate the map).
---Accepts either a single spell ID or an array of spell IDs.
---@param spellIdOrIds integer|integer[]
---@return table
function Aura.BuildIncludeSpellFilters(spellIdOrIds)
    local includeSpellIDs = {}
    if type(spellIdOrIds) == "table" then
        for _, id in ipairs(spellIdOrIds) do
            if type(id) == "number" and id > 0 and id == math.floor(id) then
                includeSpellIDs[id] = true
            end
        end
    elseif type(spellIdOrIds) == "number" and spellIdOrIds > 0 and spellIdOrIds == math.floor(spellIdOrIds) then
        includeSpellIDs[spellIdOrIds] = true
    end
    return {
        includeSpellIDs = includeSpellIDs,
    }
end

---@alias AuraSortMethod "Default"|"Expiration"|"ExpirationOnly"|"Name"|"BigDefensive"|"Unsorted"
---@alias AuraSortDirection "Normal"|"Reverse"

Aura.SORT_METHOD = {
    DEFAULT = "Default",
    EXPIRATION = "Expiration",
    EXPIRATION_ONLY = "ExpirationOnly",
    NAME = "Name",
    BIG_DEFENSIVE = "BigDefensive",
    UNSORTED = "Unsorted",
}

Aura.SORT_DIRECTION = {
    NORMAL = "Normal",
    REVERSE = "Reverse",
}

---Whether `method` and `direction` exist on the Blizzard AuraContainer sort enums after loading.
---@param method AuraSortMethod
---@param direction AuraSortDirection
---@return boolean
function Aura.HasSort(method, direction)
    if not Aura.EnsureLoaded() then
        return false
    end
    return type(AuraContainerSortMethod) == "table"
        and AuraContainerSortMethod[method] ~= nil
        and type(AuraContainerSortDirection) == "table"
        and AuraContainerSortDirection[direction] ~= nil
end

---Resolves `method` and `direction` keys to Blizzard's AuraContainer sort enum values.
---@param method AuraSortMethod
---@param direction AuraSortDirection
---@return unknown|nil sortMethod
---@return unknown|nil sortDirection
function Aura.ResolveSort(method, direction)
    Aura.EnsureLoaded()
    local resolvedMethod = type(AuraContainerSortMethod) == "table" and AuraContainerSortMethod[method] or nil
    local resolvedDirection = type(AuraContainerSortDirection) == "table" and AuraContainerSortDirection[direction]
        or nil
    return resolvedMethod, resolvedDirection
end

---Options for AuraButton:SetDurationBar so the bar drains with remaining time.
---@return table
function Aura.GetDurationBarOptions()
    local options = {
        direction = Enum.StatusBarTimerDirection.RemainingTime,
    }
    if Enum and Enum.StatusBarInterpolation and Enum.StatusBarInterpolation.ExponentialEaseOut then
        options.interpolation = Enum.StatusBarInterpolation.ExponentialEaseOut
    end
    return options
end

---Options for AuraButton:SetApplicationBar (`currentStacks / maxApplications`).
---@param maxApplications integer
---@return table
function Aura.GetApplicationBarOptions(maxApplications)
    local options = {
        maxApplications = maxApplications,
    }
    if Enum and Enum.StatusBarInterpolation and Enum.StatusBarInterpolation.ExponentialEaseOut then
        options.interpolation = Enum.StatusBarInterpolation.ExponentialEaseOut
    end
    return options
end

---Engine-side formatter for Aura Tracker's remaining-time bands (secret-safe SetDurationText).
---Bands: <10s → one decimal; <60s → whole seconds; else m:ss. Matches AuraTracker:FormatRemainingTime.
---@return table|nil
local function BuildDurationTextFormatter()
    if not (C_StringUtil and C_StringUtil.CreateNumericRuleFormatter) then
        return nil
    end
    if not (Enum and Enum.NumericRuleFormatRounding and Enum.NumericRuleFormatRounding.Down) then
        return nil
    end
    local formatter = C_StringUtil.CreateNumericRuleFormatter()
    local down = Enum.NumericRuleFormatRounding.Down
    local ok = pcall(formatter.SetBreakpoints, formatter, {
        { threshold = 0, format = "%.1f", step = 0.1, rounding = down },
        { threshold = 10, format = "%d", step = 1, rounding = down },
        {
            threshold = 60,
            format = "%d:%02d",
            step = 1,
            rounding = down,
            components = { { div = 60 }, { mod = 60 } },
        },
    })
    if not ok then
        return nil
    end
    return formatter
end

---Options for AuraButton:SetDurationText (banded remaining-time formatter when available).
---@return table
function Aura.GetDurationTextOptions()
    if durationTextOptions == nil then
        local formatter = BuildDurationTextFormatter()
        durationTextOptions = formatter and { textFormatter = formatter } or {}
    end
    return durationTextOptions
end

---Engine-side formatter for CalloutMessage aura countdowns (<10s tenths, >=10s whole seconds).
---@return table|nil
local function BuildCalloutDurationTextFormatter()
    if not (C_StringUtil and C_StringUtil.CreateNumericRuleFormatter) then
        return nil
    end
    if not (Enum and Enum.NumericRuleFormatRounding and Enum.NumericRuleFormatRounding.Down) then
        return nil
    end
    local formatter = C_StringUtil.CreateNumericRuleFormatter()
    local down = Enum.NumericRuleFormatRounding.Down
    local ok = pcall(formatter.SetBreakpoints, formatter, {
        { threshold = 0, format = "%.1f", step = 0.1, rounding = down },
        { threshold = 10, format = "%d", step = 1, rounding = down },
    })
    if not ok then
        return nil
    end
    return formatter
end

---Options for CalloutMessage AuraButton:SetDurationText (<10s one decimal, else whole seconds).
---@return table
function Aura.GetCalloutDurationTextOptions()
    if calloutDurationTextOptions == nil then
        local formatter = BuildCalloutDurationTextFormatter()
        calloutDurationTextOptions = formatter and { textFormatter = formatter } or {}
    end
    return calloutDurationTextOptions
end

---Whether C_UnitAuras.AddAuraSound / RemoveAuraSound may be called without ADDON_ACTION_BLOCKED.
---@return boolean
function Aura.CanModifyAuraSounds()
    if not (C_RestrictedActions and type(C_RestrictedActions.IsAddOnRestrictionActive) == "function") then
        return true
    end
    local types = Enum and Enum.AddOnRestrictionType
    local combat = types and types.Combat or 0
    local encounter = types and types.Encounter or 1
    local pvp = types and types.PvPMatch or 3
    if C_RestrictedActions.IsAddOnRestrictionActive(combat) then
        return false
    end
    if C_RestrictedActions.IsAddOnRestrictionActive(encounter) then
        return false
    end
    if C_RestrictedActions.IsAddOnRestrictionActive(pvp) then
        return false
    end
    return true
end

Aura.SOUND_TRIGGER_ADDED = "Added"
Aura.SOUND_TRIGGER_REMOVED = "Removed"

---@param trigger string|nil
---@return number
local function ResolveSoundTrigger(trigger)
    local enum = Enum and Enum.UnitAuraSoundTrigger
    if trigger == Aura.SOUND_TRIGGER_REMOVED then
        if enum and enum.Removed ~= nil then
            return enum.Removed
        end
        return 2
    end
    if enum and enum.Added ~= nil then
        return enum.Added
    end
    return 0
end

---Registers an engine-managed aura sound when C_UnitAuras.AddAuraSound is available.
---In WoW 12.1+, `sound` is a FileDataID (number) or sound file path (string), not a SoundKitID.
---@param spellId integer
---@param sound string|integer
---@param unitToken string|nil  Defaults to "player".
---@param trigger string|nil  `Aura.SOUND_TRIGGER_ADDED` (default) or `Aura.SOUND_TRIGGER_REMOVED`.
---@return integer|nil auraSoundID
function Aura.AddAuraSound(spellId, sound, unitToken, trigger)
    if type(spellId) ~= "number" or (type(sound) ~= "string" and type(sound) ~= "number") then
        return nil
    end
    if not (C_UnitAuras and type(C_UnitAuras.AddAuraSound) == "function") then
        return nil
    end
    if not Aura.CanModifyAuraSounds() then
        return nil
    end
    local soundInfo = {
        unitToken = unitToken or Aura.UNIT_PLAYER,
        spellID = spellId,
        outputChannel = "Master",
        throttleSeconds = 0.5,
    }
    if type(sound) == "number" then
        soundInfo.soundFileID = sound
    else
        soundInfo.soundFileName = sound
    end
    local ok, auraSoundID = pcall(C_UnitAuras.AddAuraSound, ResolveSoundTrigger(trigger), soundInfo)
    if not ok or type(auraSoundID) ~= "number" then
        return nil
    end
    return auraSoundID
end

---Calls `callback` whenever an addon restriction state changes.
---@param callback fun()
---@return fun()  Unsubscribe; safe to call more than once.
function Aura.OnRestrictionChanged(callback)
    return ns.Api.GameEvents.Listen("ADDON_RESTRICTION_STATE_CHANGED", callback)
end

---Removes an engine-managed aura sound previously registered with Aura.AddAuraSound.
---@param auraSoundID integer|nil
---@return boolean  True when removed (or invalid/no-op); false when blocked by active restrictions.
function Aura.RemoveAuraSound(auraSoundID)
    if type(auraSoundID) ~= "number" or auraSoundID <= 0 then
        return true
    end
    if not Aura.CanModifyAuraSounds() then
        return false
    end
    if C_UnitAuras and type(C_UnitAuras.RemoveAuraSound) == "function" then
        local ok = pcall(C_UnitAuras.RemoveAuraSound, auraSoundID)
        return ok == true
    end
    return true
end

---Vertical flow-layout axis constant for CustomAuraContainerTemplate when available.
---@return unknown|nil
function Aura.GetFlowLayoutVerticalAxis()
    if AnchorUtil and AnchorUtil.FlowLayoutAxis then
        return AnchorUtil.FlowLayoutAxis.Vertical
    end
    return nil
end

---Always-show integer formatter so stack count 1 is visible (native default hides ≤1).
---`auraData.applications` is 0 for a single stack (and for non-stacking auras). An unclamped
---`%d` formatter therefore prints "0"; `min` raises that to 1 without changing 2+.
---@param format string
---@return table|nil
local function BuildApplicationCountFormatter(format)
    if not (C_StringUtil and C_StringUtil.CreateNumericRuleFormatter) then
        return nil
    end
    local formatter = C_StringUtil.CreateNumericRuleFormatter()
    local ok = pcall(formatter.SetBreakpoints, formatter, {
        { threshold = 0, format = format, step = 1, min = 1 },
    })
    if not ok then
        return nil
    end
    return formatter
end

---Options for AuraButton:SetApplicationCount (integer stack display when available).
---@return table
function Aura.GetApplicationCountOptions()
    if applicationCountOptions == nil then
        local formatter = BuildApplicationCountFormatter("%d")
        applicationCountOptions = formatter and { formatter = formatter } or {}
    end
    return applicationCountOptions
end

---Options for CalloutMessage AuraButton:SetApplicationCount (`×3`, always-show min 1).
---@return table
function Aura.GetCalloutApplicationCountOptions()
    if calloutApplicationCountOptions == nil then
        local formatter = BuildApplicationCountFormatter("×%d")
        calloutApplicationCountOptions = formatter and { formatter = formatter } or {}
    end
    return calloutApplicationCountOptions
end
