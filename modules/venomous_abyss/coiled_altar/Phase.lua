-- Coiled Altar phase transition rules backed by ns.PhaseMachine; no UI.
local _, ns = ...
local Internals = ns.Modules.Internals("CoiledAltar")
local PhaseMachine = ns.PhaseMachine
local EncounterTimeline = ns.Api.EncounterTimeline
local Spell = ns.Api.Spell
local Timer = ns.Api.Timer

local PHASE_P1 = "P1"
local PHASE_P2 = "P2"
local PHASE_I2 = "I2"
local PHASE_P3 = "P3"

local P2_DURATION = 70
local P2_MIN_ELAPSED = 5
local P3_BATCH_WINDOW = 0.01
local P3_BATCH_SIZE = 4
local I2_CHANNEL_UNIT = "boss2"

---@alias CoiledAltarPhase "P1"|"P2"|"I2"|"P3"

local Detector = {}
Internals.PhaseDetector = Detector

---@type PhaseMachine|nil
local machine = nil
---@type number|nil
local p3BatchStart = nil
local p3BatchCount = 0

local function Noop() end

local function ClearState()
    machine = nil
    p3BatchStart = nil
    p3BatchCount = 0
end

---@return PhaseMachine|nil
function Detector.GetMachine()
    return machine
end

---@return EncounterPhase|nil
function Detector.GetCurrent()
    return machine and machine:GetCurrent() or nil
end

---@return CoiledAltarPhase|nil
function Detector.GetPhase()
    return machine and machine:GetPhase() or nil
end

---@return number|nil
function Detector.GetPhaseStartTime()
    return machine and machine:GetPhaseStartTime() or nil
end

---@return number|nil
function Detector.GetPhaseElapsed()
    return machine and machine:GetPhaseElapsed() or nil
end

---Subscribes to phase transitions on the active pull's PhaseMachine.
---@param callback fun(current: EncounterPhase, previousPhase: string|nil)
---@return fun()
function Detector.OnChanged(callback)
    assert(type(callback) == "function", "PhaseDetector.OnChanged requires a callback")
    if not machine then
        return Noop
    end
    return machine:OnChanged(callback)
end

---Subscribes to entering `phaseId` on the active pull's PhaseMachine.
---@param phaseId CoiledAltarPhase
---@param callback fun(current: EncounterPhase)
---@param options PhaseEnterOptions|nil
---@return fun()
function Detector.OnEnter(phaseId, callback, options)
    if not machine then
        return Noop
    end
    return machine:OnEnter(phaseId, callback, options)
end

---@return boolean
local function HasActiveEncounterEvent()
    local eventIDs = EncounterTimeline.GetEventList()
    for index = 1, #eventIDs do
        local eventID = eventIDs[index]
        local eventInfo = EncounterTimeline.GetEventInfo(eventID)
        if
            type(eventInfo) == "table"
            and eventInfo.source == EncounterTimeline.EVENT_SOURCE_ENCOUNTER
            and EncounterTimeline.GetEventState(eventID) == EncounterTimeline.EVENT_STATE_ACTIVE
        then
            return true
        end
    end
    return false
end

---@param eventInfo table|nil
local function OnTimelineEventAdded(eventInfo)
    if not machine or type(eventInfo) ~= "table" then
        return
    end
    if eventInfo.source ~= EncounterTimeline.EVENT_SOURCE_ENCOUNTER then
        return
    end
    local current = machine:GetCurrent()
    if not current then
        return
    end
    local now = Timer.GetTime()
    if current.phase == PHASE_P1 then
        if eventInfo.duration == P2_DURATION and current:GetElapsed() >= P2_MIN_ELAPSED then
            p3BatchStart = nil
            p3BatchCount = 0
            machine:Enter(PHASE_P2, now)
        end
        return
    end
    if current.phase ~= PHASE_I2 then
        return
    end
    if p3BatchStart == nil or now - p3BatchStart > P3_BATCH_WINDOW then
        p3BatchStart = now
        p3BatchCount = 1
    else
        p3BatchCount = p3BatchCount + 1
    end
    if p3BatchCount >= P3_BATCH_SIZE then
        p3BatchStart = nil
        p3BatchCount = 0
        machine:Enter(PHASE_P3, now)
    end
end

local function OnBoss2ChannelStart()
    if not machine or machine:GetPhase() ~= PHASE_P2 then
        return
    end
    if HasActiveEncounterEvent() then
        return
    end
    p3BatchStart = nil
    p3BatchCount = 0
    machine:Enter(PHASE_I2, Timer.GetTime())
end

---Starts Coiled Altar phase detection for `pull` and returns its pull-scoped `PhaseMachine`.
---@param pull EncounterPull
---@return PhaseMachine
function Detector.Start(pull)
    p3BatchStart = nil
    p3BatchCount = 0
    machine = PhaseMachine.New(pull, PHASE_P1)
    pull.scope:Subscribe(EncounterTimeline.OnAnyEventAdded, OnTimelineEventAdded)
    pull.scope:Add(Spell.OnUnitChannelStart(I2_CHANNEL_UNIT, OnBoss2ChannelStart))
    pull.scope:Add(ClearState)
    return machine
end
