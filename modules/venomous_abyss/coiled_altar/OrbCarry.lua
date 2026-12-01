-- Matches Sever timeline events to P1 odd/even waves or P3 anchors and shows a timed Callout.
local _, ns = ...
local Internals = ns.Modules.Internals("CoiledAltar")
local CalloutManager = ns.CalloutManager
local EncounterTimeline = ns.Api.EncounterTimeline
local Timer = ns.Api.Timer
local L = ns.L

local CoiledAltar = ns.Modules.Get("CoiledAltar")

local CALLOUT_SOURCE = "CoiledAltarOrbCarry"
local PHASE_P1 = "P1"
local PHASE_I2 = "I2"
local PHASE_P3 = "P3"

local P1_ODD_DURATION = 20
local P1_EVEN_DURATION = 17
local DURATION_TOLERANCE = 0.05
local P3_DURATION_MIN = 31
local P3_DURATION_MAX = 37
local DEADLINE_OFFSET = 2.5
local REMINDER_LEAD = 10

local P3_ANCHORS = {
    32.222,
    63.333,
    96.666,
    133.333,
    164.444,
}

---@alias CoiledAltarOrbCarryKind "odd"|"even"|"p3"

---@type CalloutManagerHandle|nil
local presented = nil
---@type CoiledAltarOrbCarryKind|nil
local presentedKind = nil
---@type { duration: number, receivedAt: number }[]
local pendingI2 = {}
---@type table<string, number>
local lastDeadlineByKey = {}
---@type table<integer, boolean>
local p3Used = {}

local function HidePresented()
    if presented then
        presented:Dismiss()
        presented = nil
    end
    presentedKind = nil
end

---@param kind CoiledAltarOrbCarryKind|nil
function Internals.HideOrbCarryCallout(kind)
    if kind ~= nil and presentedKind ~= kind then
        return
    end
    HidePresented()
end

---@param duration number
---@return "odd"|"even"|nil
function Internals.MatchOrbCarryP1Wave(duration)
    if type(duration) ~= "number" then
        return nil
    end
    if math.abs(duration - P1_ODD_DURATION) <= DURATION_TOLERANCE then
        return "odd"
    end
    if math.abs(duration - P1_EVEN_DURATION) <= DURATION_TOLERANCE then
        return "even"
    end
    return nil
end

---@param duration number
---@return boolean
function Internals.IsOrbCarryP3Duration(duration)
    return type(duration) == "number" and duration >= P3_DURATION_MIN and duration <= P3_DURATION_MAX
end

---@param predictedTime number
---@return integer|nil
function Internals.MatchOrbCarryP3Anchor(predictedTime)
    if type(predictedTime) ~= "number" then
        return nil
    end
    for index = 1, #P3_ANCHORS do
        if math.abs(predictedTime - P3_ANCHORS[index]) <= DURATION_TOLERANCE then
            return index
        end
    end
    return nil
end

---@param kind CoiledAltarOrbCarryKind
---@return boolean
local function IsKindEnabled(kind)
    if kind == "odd" then
        return CoiledAltar:IsOrbCarryOddReminderEnabled()
    end
    if kind == "even" then
        return CoiledAltar:IsOrbCarryEvenReminderEnabled()
    end
    return CoiledAltar:IsOrbCarryP3ReminderEnabled()
end

local function ResetPullState()
    pendingI2 = {}
    lastDeadlineByKey = {}
    p3Used = {}
    HidePresented()
end

---@param occurrenceKey string
---@param deadline number
---@return boolean
local function ClaimOccurrence(occurrenceKey, deadline)
    local previous = lastDeadlineByKey[occurrenceKey]
    if previous and math.abs(previous - deadline) <= DURATION_TOLERANCE then
        return false
    end
    lastDeadlineByKey[occurrenceKey] = deadline
    return true
end

---@param kind CoiledAltarOrbCarryKind
---@param deadline number
local function ShowReminder(kind, deadline)
    if not IsKindEnabled(kind) then
        return
    end
    HidePresented()
    presentedKind = kind
    presented = CalloutManager.Show({
        source = CALLOUT_SOURCE,
        key = CALLOUT_SOURCE,
        text = L.COILED_ALTAR_ORB_CARRY_CALLOUT,
        expiresAt = deadline,
        appendTimer = true,
    })
end

---@param phaseCtx EncounterPhase
---@param kind CoiledAltarOrbCarryKind
---@param duration number
---@param occurrenceKey string
---@param receivedAt number
local function ScheduleReminder(phaseCtx, kind, duration, occurrenceKey, receivedAt)
    if not IsKindEnabled(kind) or phaseCtx.scope:IsDisposed() then
        return
    end
    local now = Timer.GetTime()
    local deadline = receivedAt + duration - DEADLINE_OFFSET
    if deadline <= now then
        return
    end
    if not ClaimOccurrence(occurrenceKey, deadline) then
        return
    end
    local reminderStart = deadline - REMINDER_LEAD
    local delay = reminderStart - now
    if delay <= 0 then
        ShowReminder(kind, deadline)
        return
    end
    phaseCtx.scope:After(delay, function()
        ShowReminder(kind, deadline)
    end)
end

---@param phaseCtx EncounterPhase
---@param duration number
local function TryScheduleP1(phaseCtx, duration)
    local parity = Internals.MatchOrbCarryP1Wave(duration)
    if not parity then
        return
    end
    ScheduleReminder(phaseCtx, parity, duration, PHASE_P1 .. "-" .. parity, Timer.GetTime())
end

---@param phaseCtx EncounterPhase
---@param duration number
---@param receivedAt number
local function TryScheduleP3(phaseCtx, duration, receivedAt)
    if not Internals.IsOrbCarryP3Duration(duration) then
        return
    end
    local predictedTime = (receivedAt - phaseCtx.startTime) * phaseCtx.rate + duration
    local anchorIndex = Internals.MatchOrbCarryP3Anchor(predictedTime)
    if not anchorIndex or p3Used[anchorIndex] then
        return
    end
    p3Used[anchorIndex] = true
    ScheduleReminder(phaseCtx, "p3", duration, PHASE_P3 .. "-" .. tostring(anchorIndex), receivedAt)
end

---@param phaseCtx EncounterPhase
local function FlushPendingI2(phaseCtx)
    local candidates = pendingI2
    pendingI2 = {}
    for index = 1, #candidates do
        local candidate = candidates[index]
        TryScheduleP3(phaseCtx, candidate.duration, candidate.receivedAt)
    end
end

---@param eventInfo table|nil
---@param phases PhaseMachine
local function OnTimelineEventAdded(eventInfo, phases)
    if type(eventInfo) ~= "table" then
        return
    end
    if eventInfo.source ~= EncounterTimeline.EVENT_SOURCE_ENCOUNTER then
        return
    end
    local duration = eventInfo.duration
    if type(duration) ~= "number" then
        return
    end
    local current = phases:GetCurrent()
    if not current then
        return
    end
    if current.phase == PHASE_P1 then
        TryScheduleP1(current, duration)
        return
    end
    if current.phase == PHASE_P3 then
        TryScheduleP3(current, duration, Timer.GetTime())
        return
    end
    if current.phase == PHASE_I2 and Internals.IsOrbCarryP3Duration(duration) then
        pendingI2[#pendingI2 + 1] = {
            duration = duration,
            receivedAt = Timer.GetTime(),
        }
    end
end

---Owns this pull's timeline listener and phase-scoped orb carry reminders until `pull.scope` is disposed.
---@param pull EncounterPull
---@param phases PhaseMachine
function Internals.StartOrbCarry(pull, phases)
    ResetPullState()
    phases:OnEnter(PHASE_P1, function(phaseCtx)
        phaseCtx.scope:Add(HidePresented)
    end, { immediate = true })
    phases:OnEnter(PHASE_P3, function(phaseCtx)
        phaseCtx.scope:Add(HidePresented)
        FlushPendingI2(phaseCtx)
    end)
    pull.scope:Subscribe(EncounterTimeline.OnAnyEventAdded, function(eventInfo)
        OnTimelineEventAdded(eventInfo, phases)
    end)
    pull.scope:Add(ResetPullState)
end
