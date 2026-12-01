-- Schedules Guillotine soak Callouts from P1/P3 clocks: 10s before each soak deadline.
local _, ns = ...
local Internals = ns.Modules.Internals("CoiledAltar")
local CalloutManager = ns.CalloutManager
local L = ns.L

local CoiledAltar = ns.Modules.Get("CoiledAltar")

local CALLOUT_SOURCE = "CoiledAltarSoak"
local PHASE_P1 = "P1"
local PHASE_P3 = "P3"

local CAST_DEADLINE = 3.5
local REMINDER_LEAD = 10

---@alias CoiledAltarSoakKind "p1First"|"p1Second"|"p3First"|"p3Second"|"p3Third"

---@class CoiledAltarSoakOccurrence
---@field kind CoiledAltarSoakKind
---@field castAt number

---@type table<string, CoiledAltarSoakOccurrence[]>
local PHASE_CASTS = {
    [PHASE_P1] = {
        { kind = "p1First", castAt = 43.0 },
        { kind = "p1Second", castAt = 128.0 },
    },
    [PHASE_P3] = {
        { kind = "p3First", castAt = 16.64 },
        { kind = "p3Second", castAt = 81.1 },
        { kind = "p3Third", castAt = 181.1 },
    },
}

---@type CalloutManagerHandle|nil
local presented = nil
---@type CoiledAltarSoakKind|nil
local presentedKind = nil

local function HidePresented()
    if presented then
        presented:Dismiss()
        presented = nil
    end
    presentedKind = nil
end

---@param kind CoiledAltarSoakKind|nil
function Internals.HideSoakCallout(kind)
    if kind ~= nil and presentedKind ~= kind then
        return
    end
    HidePresented()
end

---@param kind CoiledAltarSoakKind
---@return boolean
local function IsKindEnabled(kind)
    if kind == "p1First" then
        return CoiledAltar:IsSoakP1FirstReminderEnabled()
    end
    if kind == "p1Second" then
        return CoiledAltar:IsSoakP1SecondReminderEnabled()
    end
    if kind == "p3First" then
        return CoiledAltar:IsSoakP3FirstReminderEnabled()
    end
    if kind == "p3Second" then
        return CoiledAltar:IsSoakP3SecondReminderEnabled()
    end
    return CoiledAltar:IsSoakP3ThirdReminderEnabled()
end

---@param kind CoiledAltarSoakKind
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
        text = L.COILED_ALTAR_SOAK_CALLOUT,
        expiresAt = deadline,
        appendTimer = true,
    })
end

---@param phaseCtx EncounterPhase
local function SchedulePhase(phaseCtx)
    local occurrences = PHASE_CASTS[phaseCtx.phase]
    if not occurrences then
        return
    end
    phaseCtx.scope:Add(HidePresented)
    local elapsed = phaseCtx:GetElapsed()
    for index = 1, #occurrences do
        local occurrence = occurrences[index]
        local deadlineElapsed = occurrence.castAt + CAST_DEADLINE
        if deadlineElapsed > elapsed then
            local kind = occurrence.kind
            local deadline = phaseCtx:ToWallTime(deadlineElapsed)
            phaseCtx:At(deadlineElapsed - REMINDER_LEAD, function()
                ShowReminder(kind, deadline)
            end)
        end
    end
end

---Owns this pull's phase-scoped soak reminders until `pull.scope` is disposed.
---@param pull EncounterPull
---@param phases PhaseMachine
function Internals.StartSoak(pull, phases)
    HidePresented()
    phases:OnEnter(PHASE_P1, SchedulePhase, { immediate = true })
    phases:OnEnter(PHASE_P3, SchedulePhase)
    pull.scope:Add(HidePresented)
end
