local _, ns = ...
local Internals = ns.Modules.Internals("AuraTracker")
local Player = ns.Api.Player

local ALWAYS = "always"
local SPEC = "spec"
local CLASS = "class"
local ROLE = "role"
local ROLES = { TANK = true, HEALER = true, DAMAGER = true }

local Activation = {
    ALWAYS = ALWAYS,
    SPEC = SPEC,
    CLASS = CLASS,
    ROLE = ROLE,
}
Internals.Activation = Activation

---@param scopeType any
---@return string|nil
function Activation.NormalizeScopeType(scopeType)
    if scopeType == ALWAYS or scopeType == SPEC or scopeType == CLASS or scopeType == ROLE then
        return scopeType
    end
    return nil
end

---@param specId any
---@return integer|nil
function Activation.NormalizeSpecID(specId)
    if type(specId) ~= "number" then
        return nil
    end
    local id = math.floor(specId)
    if id < 1 or id ~= specId then
        return nil
    end
    return id
end

---@param classFile any
---@return string|nil
function Activation.NormalizeClassFile(classFile)
    if type(classFile) == "string" and classFile ~= "" then
        return classFile
    end
    return nil
end

---@param role any
---@return PlayerRole|nil
function Activation.NormalizeRole(role)
    if ROLES[role] then
        return role
    end
    return nil
end

---@param scopeType string
---@param target any
---@return integer|string|nil
function Activation.NormalizeTarget(scopeType, target)
    if scopeType == ALWAYS then
        return nil
    end
    if scopeType == SPEC then
        return Activation.NormalizeSpecID(target)
    end
    if scopeType == CLASS then
        return Activation.NormalizeClassFile(target)
    end
    if scopeType == ROLE then
        return Activation.NormalizeRole(target)
    end
    return nil
end

---Returns the active target value stored on `tracker` for its current `scopeType`.
---@param tracker AuraTrackerInstance
---@return integer|string|nil
function Activation.GetActiveTarget(tracker)
    local scopeType = tracker.scopeType
    if scopeType == SPEC then
        return tracker.scopeSpecID
    end
    if scopeType == CLASS then
        return tracker.scopeClassFile
    end
    if scopeType == ROLE then
        return tracker.scopeRole
    end
    return nil
end

---Translates unmigrated legacy `activationScope` / `activationTarget` fields in place.
---@param tracker table
local function MigrateLegacyFields(tracker)
    if tracker.scopeType == nil and tracker.activationScope ~= nil then
        local oldScope = tracker.activationScope
        local oldTarget = tracker.activationTarget
        if oldScope == "specialization" or oldScope == SPEC then
            tracker.scopeType = SPEC
            tracker.scopeSpecID = Activation.NormalizeSpecID(oldTarget)
        elseif oldScope == CLASS then
            tracker.scopeType = CLASS
            tracker.scopeClassFile = Activation.NormalizeClassFile(oldTarget)
        elseif oldScope == ROLE then
            tracker.scopeType = ROLE
            tracker.scopeRole = Activation.NormalizeRole(oldTarget)
        elseif oldScope == ALWAYS then
            tracker.scopeType = ALWAYS
        end
    end
    tracker.activationScope = nil
    tracker.activationTarget = nil
end

---Ensures the target for `nextScopeType` is populated without clearing other saved dimensions.
---Derives missing values from sibling fields before falling back to the live player.
---@param tracker table
---@param nextScopeType string
function Activation.EnsureTargetForScope(tracker, nextScopeType)
    if nextScopeType == CLASS then
        if tracker.scopeClassFile == nil then
            tracker.scopeClassFile = Player.GetClassFileForSpecialization(tracker.scopeSpecID)
                or Player.GetClassFile()
        end
        return
    end
    if nextScopeType == SPEC then
        if tracker.scopeSpecID == nil then
            local classFile = tracker.scopeClassFile
            if classFile then
                if classFile == Player.GetClassFile() and Player.GetSpecializationId() then
                    tracker.scopeSpecID = Player.GetSpecializationId()
                else
                    local specs = Player.ListSpecializationsForClass(classFile)
                    if specs[1] then
                        tracker.scopeSpecID = specs[1].id
                    end
                end
            end
            if tracker.scopeSpecID == nil then
                tracker.scopeSpecID = Player.GetSpecializationId()
            end
        end
        return
    end
    if nextScopeType == ROLE then
        if tracker.scopeRole == nil then
            tracker.scopeRole = Player.GetRoleForSpecialization(tracker.scopeSpecID)
                or Player.GetRole()
                or "DAMAGER"
        end
    end
end

---Repairs scope fields on a saved or newly created tracker.
---New trackers default to `scopeType = "spec"` and pre-populate all three dimensions from the current character.
---@param tracker table
function Activation.Normalize(tracker)
    MigrateLegacyFields(tracker)

    local scopeType = Activation.NormalizeScopeType(tracker.scopeType)
    local isNew = scopeType == nil

    tracker.scopeSpecID = Activation.NormalizeSpecID(tracker.scopeSpecID)
    tracker.scopeClassFile = Activation.NormalizeClassFile(tracker.scopeClassFile)
    tracker.scopeRole = Activation.NormalizeRole(tracker.scopeRole)

    if isNew then
        local specId = Player.GetSpecializationId()
        local classFile = Player.GetClassFile()
        local role = Player.GetRole()
        if tracker.scopeSpecID == nil then
            tracker.scopeSpecID = specId
        end
        if tracker.scopeClassFile == nil then
            tracker.scopeClassFile = classFile
        end
        if tracker.scopeRole == nil then
            tracker.scopeRole = role
        end
        if tracker.scopeSpecID ~= nil then
            scopeType = SPEC
        elseif tracker.scopeClassFile ~= nil then
            scopeType = CLASS
        else
            scopeType = ALWAYS
        end
    else
        if scopeType == SPEC and tracker.scopeSpecID == nil then
            tracker.scopeSpecID = Player.GetSpecializationId()
        elseif scopeType == CLASS and tracker.scopeClassFile == nil then
            tracker.scopeClassFile = Player.GetClassFileForSpecialization(tracker.scopeSpecID)
                or Player.GetClassFile()
        elseif scopeType == ROLE and tracker.scopeRole == nil then
            tracker.scopeRole = Player.GetRoleForSpecialization(tracker.scopeSpecID) or Player.GetRole()
        end
    end

    tracker.scopeType = scopeType
end

---Validates a scopeType/target pair for persistence. Raises on an unknown scope or a missing required target.
---@param scopeType any
---@param target any
---@return string normalizedScopeType
---@return integer|string|nil normalizedTarget
function Activation.Require(scopeType, target)
    local normalizedScope = Activation.NormalizeScopeType(scopeType)
    assert(normalizedScope ~= nil, "Bad activation scope")
    local normalizedTarget = Activation.NormalizeTarget(normalizedScope, target)
    if normalizedScope == SPEC then
        assert(normalizedTarget ~= nil, "Bad specialization ID")
    elseif normalizedScope == CLASS then
        assert(normalizedTarget ~= nil, "Bad class file")
    elseif normalizedScope == ROLE then
        assert(normalizedTarget ~= nil, "Bad role")
    end
    return normalizedScope, normalizedTarget
end

---Whether a tracker's saved activation scope applies to the given player context.
---Pure matching helper: reads only the field corresponding to `scopeType`.
---@param tracker table
---@param context PlayerActivationContext|nil
---@return boolean
function Activation.AppliesToPlayer(tracker, context)
    local scopeType = Activation.NormalizeScopeType(tracker.scopeType) or ALWAYS
    if scopeType == ALWAYS then
        return true
    end
    if not context then
        return false
    end
    if scopeType == SPEC then
        local target = Activation.NormalizeSpecID(tracker.scopeSpecID)
        return target ~= nil and context.specializationId == target
    end
    if scopeType == CLASS then
        local target = Activation.NormalizeClassFile(tracker.scopeClassFile)
        return target ~= nil and context.classFile == target
    end
    if scopeType == ROLE then
        local target = Activation.NormalizeRole(tracker.scopeRole)
        return target ~= nil and context.role == target
    end
    return false
end
