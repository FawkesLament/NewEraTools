-- Pull-scoped phase state machine with per-phase ResourceScopes and rate-aware clocks.
local _, ns = ...
local ResourceScope = ns.ResourceScope
local Timer = ns.Api.Timer

local PhaseMachine = {}
ns.PhaseMachine = PhaseMachine

---@class EncounterPhase
---@field phase string
---@field startTime number
---@field rate number
---@field scope ResourceScope
---@field GetElapsed fun(self: EncounterPhase): number
---@field ToWallTime fun(self: EncounterPhase, phaseElapsed: number): number
---@field ToRealDelay fun(self: EncounterPhase, phaseDelay: number): number
---@field At fun(self: EncounterPhase, phaseElapsed: number, callback: fun())

---@class PhaseEnterOptions
---@field immediate boolean|nil

---@class PhaseMachine
---@field GetPhase fun(self: PhaseMachine): string|nil
---@field GetCurrent fun(self: PhaseMachine): EncounterPhase|nil
---@field GetPhaseStartTime fun(self: PhaseMachine): number|nil
---@field GetPhaseElapsed fun(self: PhaseMachine): number|nil
---@field Enter fun(self: PhaseMachine, nextPhase: string, at: number|nil): EncounterPhase|nil
---@field OnChanged fun(self: PhaseMachine, callback: fun(current: EncounterPhase, previousPhase: string|nil)): fun()
---@field OnEnter fun(self: PhaseMachine, phaseId: string, callback: fun(current: EncounterPhase), options: PhaseEnterOptions|nil): fun()

local PhaseMethods = {}

---Phase-relative elapsed seconds, scaled by `phase.rate`.
---@return number
function PhaseMethods:GetElapsed()
    return (Timer.GetTime() - self.startTime) * self.rate
end

---Converts a phase-elapsed timestamp (seconds) into a `Timer.GetTime()` wall-clock timestamp.
---@param phaseElapsed number
---@return number
function PhaseMethods:ToWallTime(phaseElapsed)
    return self.startTime + phaseElapsed / self.rate
end

---Converts a phase-elapsed delay (seconds) into real-time seconds (`phaseDelay / phase.rate`).
---@param phaseDelay number
---@return number
function PhaseMethods:ToRealDelay(phaseDelay)
    return phaseDelay / self.rate
end

---Runs `callback` at `phaseElapsed` phase seconds (immediately if already reached), or no-ops if disposed.
---@param phaseElapsed number
---@param callback fun()
function PhaseMethods:At(phaseElapsed, callback)
    assert(type(phaseElapsed) == "number", "EncounterPhase:At requires phaseElapsed")
    assert(type(callback) == "function", "EncounterPhase:At requires callback")
    if self.scope:IsDisposed() then
        return
    end
    local remaining = phaseElapsed - self:GetElapsed()
    if remaining <= 0 then
        callback()
        return
    end
    self.scope:After(self:ToRealDelay(remaining), callback)
end

---@param phase string
---@param startTime number
---@param rate number
---@return EncounterPhase
local function NewPhase(phase, startTime, rate)
    local data = {
        phase = phase,
        startTime = startTime,
        rate = rate,
        scope = ResourceScope.New(),
    }
    setmetatable(data, { __index = PhaseMethods })
    return setmetatable({}, {
        __index = data,
        __newindex = function()
            error("EncounterPhase is read-only", 2)
        end,
    })
end

local function Noop() end

---Creates a pull-scoped phase state machine bound to `pull.scope`, starting in `initialPhase`.
---@param pull EncounterPull
---@param initialPhase string
---@return PhaseMachine
function PhaseMachine.New(pull, initialPhase)
    assert(type(pull) == "table" and type(pull.scope) == "table", "PhaseMachine.New requires an EncounterPull")
    assert(type(pull.rate) == "number" and pull.rate > 0, "PhaseMachine.New requires pull.rate > 0")
    assert(
        type(initialPhase) == "string" and initialPhase ~= "",
        "PhaseMachine.New requires a non-empty initialPhase"
    )

    local rate = pull.rate
    local disposed = pull.scope:IsDisposed()
    ---@type EncounterPhase|nil
    local current = nil
    ---@type { kind: "changed"|"enter", phaseId: string|nil, callback: function, active: boolean }[]
    local listeners = {}

    if not disposed then
        current = NewPhase(initialPhase, Timer.GetTime(), rate)
        pull.scope:Add(function()
            if disposed then
                return
            end
            disposed = true
            for index = 1, #listeners do
                listeners[index].active = false
                listeners[index] = nil
            end
            local active = current
            current = nil
            if active then
                active.scope:Dispose()
            end
        end)
    end

    ---@param kind "changed"|"enter"
    ---@param phaseId string|nil
    ---@param callback function
    ---@return fun()
    local function AddListener(kind, phaseId, callback)
        if disposed or pull.scope:IsDisposed() then
            return Noop
        end
        local entry = {
            kind = kind,
            phaseId = phaseId,
            callback = callback,
            active = true,
        }
        listeners[#listeners + 1] = entry
        return function()
            if not entry.active then
                return
            end
            entry.active = false
            for index, candidate in ipairs(listeners) do
                if candidate == entry then
                    table.remove(listeners, index)
                    break
                end
            end
        end
    end

    local methods = {}

    ---@return string|nil
    function methods:GetPhase()
        return current and current.phase or nil
    end

    ---@return EncounterPhase|nil
    function methods:GetCurrent()
        return current
    end

    ---@return number|nil
    function methods:GetPhaseStartTime()
        return current and current.startTime or nil
    end

    ---@return number|nil
    function methods:GetPhaseElapsed()
        return current and current:GetElapsed() or nil
    end

    ---@param nextPhase string
    ---@param at number|nil
    ---@return EncounterPhase|nil
    function methods:Enter(nextPhase, at)
        assert(type(nextPhase) == "string" and nextPhase ~= "", "PhaseMachine:Enter requires a non-empty nextPhase")
        assert(at == nil or type(at) == "number", "PhaseMachine:Enter at must be a number or nil")
        if disposed or pull.scope:IsDisposed() then
            return nil
        end

        local enterAt = at ~= nil and at or Timer.GetTime()
        local previous = current
        local previousPhase = previous and previous.phase or nil
        current = nil
        if previous then
            previous.scope:Dispose()
        end
        if disposed or pull.scope:IsDisposed() then
            return nil
        end
        -- Guard against a cleanup in previous.scope:Dispose() re-entrantly calling Enter();
        -- overwriting `current` here would leak that newer phase's ResourceScope.
        if current ~= nil then
            return current
        end

        local nextCtx = NewPhase(nextPhase, enterAt, rate)
        current = nextCtx

        local snapshot = {}
        for index = 1, #listeners do
            snapshot[index] = listeners[index]
        end
        for index = 1, #snapshot do
            if current ~= nextCtx or disposed or pull.scope:IsDisposed() then
                break
            end
            local entry = snapshot[index]
            if entry.active then
                if entry.kind == "changed" then
                    entry.callback(nextCtx, previousPhase)
                elseif entry.kind == "enter" and entry.phaseId == nextPhase then
                    entry.callback(nextCtx)
                end
            end
        end

        return nextCtx
    end

    ---@param callback fun(current: EncounterPhase, previousPhase: string|nil)
    ---@return fun()
    function methods:OnChanged(callback)
        assert(type(callback) == "function", "PhaseMachine:OnChanged requires a callback")
        return AddListener("changed", nil, callback)
    end

    ---@param phaseId string
    ---@param callback fun(current: EncounterPhase)
    ---@param options PhaseEnterOptions|nil
    ---@return fun()
    function methods:OnEnter(phaseId, callback, options)
        assert(type(phaseId) == "string" and phaseId ~= "", "PhaseMachine:OnEnter requires a non-empty phaseId")
        assert(type(callback) == "function", "PhaseMachine:OnEnter requires a callback")
        assert(options == nil or type(options) == "table", "PhaseMachine:OnEnter options must be a table or nil")
        local unsubscribe = AddListener("enter", phaseId, callback)
        if options and options.immediate and current ~= nil and current.phase == phaseId then
            callback(current)
        end
        return unsubscribe
    end

    return setmetatable({}, {
        __index = methods,
        __newindex = function()
            error("PhaseMachine handle is read-only", 2)
        end,
    })
end
