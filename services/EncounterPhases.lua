-- Shared encounter phase rule registry: maps encounterID to canonical phase metadata and pull-scoped detectors.
local _, ns = ...
local PhaseMachine = ns.PhaseMachine

local DEFAULT_INITIAL_PHASE = "p1"

local EncounterPhases = {}
ns.EncounterPhases = EncounterPhases

EncounterPhases.DEFAULT_INITIAL_PHASE = DEFAULT_INITIAL_PHASE

---@class EncounterPhaseMeta
---@field label string
---@field description string|nil

---@class EncounterPhaseInfo
---@field id string
---@field label string|nil
---@field description string|nil

---@class EncounterPhaseRuleSpec
---@field encounterID integer
---@field phases string[]
---@field phaseMeta table<string, EncounterPhaseMeta>|nil
---@field attach fun(pull: EncounterPull, machine: PhaseMachine)

---@class EncounterPhaseRuleEntry
---@field encounterID integer
---@field phases string[]
---@field phaseSet table<string, boolean>
---@field phaseMeta table<string, EncounterPhaseMeta>
---@field attach fun(pull: EncounterPull, machine: PhaseMachine)

---@type table<integer, EncounterPhaseRuleEntry>
local rulesByEncounterID = {}

---Normalizes a phase tag (`p<N>` / `i<N>`, case-insensitive, N >= 1) to a canonical lowercase phase ID.
---@param text any
---@return string|nil
function EncounterPhases.NormalizePhaseId(text)
    if type(text) ~= "string" then
        return nil
    end
    local prefix, digits = text:match("^([pPiI])(%d+)$")
    if not prefix then
        return nil
    end
    local number = tonumber(digits)
    if not number or number < 1 then
        return nil
    end
    return prefix:lower() .. digits
end

---@param phaseId any
---@return boolean
local function IsCanonicalPhaseId(phaseId)
    return type(phaseId) == "string" and EncounterPhases.NormalizePhaseId(phaseId) == phaseId
end

---Registers phase metadata and transition rules for `spec.encounterID` at load time.
---@param spec EncounterPhaseRuleSpec
function EncounterPhases.Register(spec)
    assert(type(spec) == "table", "EncounterPhases.Register requires a spec table")
    assert(type(spec.encounterID) == "number", "EncounterPhases.Register requires numeric encounterID")
    assert(
        rulesByEncounterID[spec.encounterID] == nil,
        "EncounterPhases already registered for encounterID: " .. tostring(spec.encounterID)
    )
    assert(type(spec.phases) == "table" and #spec.phases > 0, "EncounterPhases.Register requires non-empty phases")
    assert(type(spec.attach) == "function", "EncounterPhases.Register requires an attach function")

    local phases = {}
    local seen = {}
    local count = 0
    for index, phaseId in ipairs(spec.phases) do
        assert(
            IsCanonicalPhaseId(phaseId),
            "EncounterPhases.Register phase must be canonical lowercase p<N>/i<N>: " .. tostring(phaseId)
        )
        assert(not seen[phaseId], "EncounterPhases.Register duplicate phase: " .. phaseId)
        phases[index] = phaseId
        seen[phaseId] = true
        count = count + 1
    end
    for _ in pairs(spec.phases) do
        count = count - 1
    end
    assert(count == 0, "EncounterPhases.Register phases must be a contiguous array")

    local phaseMeta = {}
    if spec.phaseMeta ~= nil then
        assert(type(spec.phaseMeta) == "table", "EncounterPhases.Register phaseMeta must be a table or nil")
        for phaseId, meta in pairs(spec.phaseMeta) do
            assert(
                seen[phaseId],
                "EncounterPhases.Register phaseMeta key must be in phases: " .. tostring(phaseId)
            )
            assert(type(meta) == "table", "EncounterPhases.Register phaseMeta entry must be a table")
            assert(
                type(meta.label) == "string" and meta.label ~= "",
                "EncounterPhases.Register phaseMeta.label must be a non-empty string: " .. tostring(phaseId)
            )
            assert(
                meta.description == nil or type(meta.description) == "string",
                "EncounterPhases.Register phaseMeta.description must be a string or nil: " .. tostring(phaseId)
            )
            phaseMeta[phaseId] = {
                label = meta.label,
                description = meta.description,
            }
        end
    end

    rulesByEncounterID[spec.encounterID] = {
        encounterID = spec.encounterID,
        phases = phases,
        phaseSet = seen,
        phaseMeta = phaseMeta,
        attach = spec.attach,
    }
end

---Whether phase transition rules are registered for `encounterID`.
---@param encounterID any
---@return boolean
function EncounterPhases.HasRules(encounterID)
    return type(encounterID) == "number" and rulesByEncounterID[encounterID] ~= nil
end

---Whether `phaseId` is supported for `encounterID`.
---For unregistered encounters, only `"p1"` is supported.
---@param encounterID any
---@param phaseId any
---@return boolean
function EncounterPhases.HasPhase(encounterID, phaseId)
    local normalized = EncounterPhases.NormalizePhaseId(phaseId)
    if not normalized then
        return false
    end
    if type(encounterID) == "number" then
        local rule = rulesByEncounterID[encounterID]
        if rule then
            return rule.phaseSet[normalized] == true
        end
    end
    return normalized == DEFAULT_INITIAL_PHASE
end

---Returns a copy of the ordered canonical phase IDs for `encounterID`, or nil if no rules are registered.
---@param encounterID any
---@return string[]|nil
function EncounterPhases.GetPhases(encounterID)
    if type(encounterID) ~= "number" then
        return nil
    end
    local rule = rulesByEncounterID[encounterID]
    if not rule then
        return nil
    end
    local copy = {}
    for index = 1, #rule.phases do
        copy[index] = rule.phases[index]
    end
    return copy
end

---Returns metadata for a single phase of a registered `encounterID`, or nil if unavailable.
---@param encounterID any
---@param phaseId any
---@return EncounterPhaseInfo|nil
function EncounterPhases.GetPhaseInfo(encounterID, phaseId)
    if type(encounterID) ~= "number" then
        return nil
    end
    local rule = rulesByEncounterID[encounterID]
    if not rule then
        return nil
    end
    local normalized = EncounterPhases.NormalizePhaseId(phaseId)
    if not normalized or not rule.phaseSet[normalized] then
        return nil
    end
    local meta = rule.phaseMeta[normalized]
    return {
        id = normalized,
        label = meta and meta.label or nil,
        description = meta and meta.description or nil,
    }
end

---Returns ordered phase metadata entries for a registered `encounterID`, or nil if no rules are registered.
---@param encounterID any
---@return EncounterPhaseInfo[]|nil
function EncounterPhases.GetPhaseInfos(encounterID)
    if type(encounterID) ~= "number" then
        return nil
    end
    local rule = rulesByEncounterID[encounterID]
    if not rule then
        return nil
    end
    local result = {}
    for index = 1, #rule.phases do
        local phaseId = rule.phases[index]
        local meta = rule.phaseMeta[phaseId]
        result[index] = {
            id = phaseId,
            label = meta and meta.label or nil,
            description = meta and meta.description or nil,
        }
    end
    return result
end

---Returns the initial phase ID (`phases[1]`) for `encounterID`, defaulting to `"p1"` when no rules are registered.
---@param encounterID any
---@return string
function EncounterPhases.GetInitialPhase(encounterID)
    if type(encounterID) == "number" then
        local rule = rulesByEncounterID[encounterID]
        if rule then
            return rule.phases[1]
        end
    end
    return DEFAULT_INITIAL_PHASE
end

---Creates a pull-scoped `PhaseMachine` for `pull` and attaches any registered phase rules to `pull.scope`.
---Unregistered encounters default to a single `"p1"` phase with no transition listeners.
---@param pull EncounterPull
---@return PhaseMachine
function EncounterPhases.Start(pull)
    assert(
        type(pull) == "table" and type(pull.encounterID) == "number",
        "EncounterPhases.Start requires an EncounterPull with numeric encounterID"
    )
    local rule = rulesByEncounterID[pull.encounterID]
    local initialPhase = rule and rule.phases[1] or DEFAULT_INITIAL_PHASE
    local machine = PhaseMachine.New(pull, initialPhase)
    if rule and not pull.scope:IsDisposed() then
        rule.attach(pull, machine)
    end
    return machine
end
