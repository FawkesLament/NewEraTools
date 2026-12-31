-- Phase transition rules for Entombed Sentinels (p1 -> p2 -> p3 -> p4 -> p5 -> p6).
--
-- Phase start points:
-- - p1: Pull start.
-- - p2..p6: Boss finishes channeling Vitriolic Stasis (https://www.wowhead.com/spell=1284588),
--           detected by >= 8 Encounter-sourced timeline events with duration >= 5s added in the
--           same frame after at least 5s have elapsed in the current phase.
local _, ns = ...
local L = ns.L
local EncounterCatalog = ns.EncounterCatalog
local EncounterPhases = ns.EncounterPhases
local EncounterTimeline = ns.Api.EncounterTimeline
local Timer = ns.Api.Timer

local MIN_BATCH_SIZE = 8
local MIN_EVENT_DURATION = 5
local MIN_PHASE_ELAPSED = 5

local NEXT_PHASE = {
    p1 = "p2",
    p2 = "p3",
    p3 = "p4",
    p4 = "p5",
    p5 = "p6",
}

---@param pull EncounterPull
---@param machine PhaseMachine
local function Attach(pull, machine)
    ---@type number|nil
    local batchTime = nil
    local batchCount = 0

    ---@param eventInfo table|nil
    local function OnTimelineEventAdded(eventInfo)
        if type(eventInfo) ~= "table" then
            return
        end
        if eventInfo.source ~= EncounterTimeline.EVENT_SOURCE_ENCOUNTER then
            return
        end
        local duration = eventInfo.duration
        if type(duration) ~= "number" or duration < MIN_EVENT_DURATION then
            return
        end
        local current = machine:GetCurrent()
        if not current then
            return
        end
        local nextPhase = NEXT_PHASE[current.phase]
        if not nextPhase then
            return
        end
        if current:GetElapsed() < MIN_PHASE_ELAPSED then
            return
        end

        local now = Timer.GetTime()
        if batchTime ~= now then
            batchTime = now
            batchCount = 1
        else
            batchCount = batchCount + 1
        end
        if batchCount >= MIN_BATCH_SIZE then
            batchTime = nil
            batchCount = 0
            machine:Enter(nextPhase, now)
        end
    end

    pull.scope:Subscribe(EncounterTimeline.OnAnyEventAdded, OnTimelineEventAdded)
end

EncounterPhases.Register({
    encounterID = EncounterCatalog.ID.ENTOMBED_SENTINELS,
    phases = { "p1", "p2", "p3", "p4", "p5", "p6" },
    phaseMeta = {
        p1 = {
            label = L.PHASE_P1_LABEL,
        },
        p2 = {
            label = L.PHASE_P2_LABEL,
            description = L.PHASE_ENTOMBED_SENTINELS_PHASE_DESC,
        },
        p3 = {
            label = L.PHASE_P3_LABEL,
            description = L.PHASE_ENTOMBED_SENTINELS_PHASE_DESC,
        },
        p4 = {
            label = L.PHASE_P4_LABEL,
            description = L.PHASE_ENTOMBED_SENTINELS_PHASE_DESC,
        },
        p5 = {
            label = L.PHASE_P5_LABEL,
            description = L.PHASE_ENTOMBED_SENTINELS_PHASE_DESC,
        },
        p6 = {
            label = L.PHASE_P6_LABEL,
            description = L.PHASE_ENTOMBED_SENTINELS_PHASE_DESC,
        },
    },
    attach = Attach,
})
