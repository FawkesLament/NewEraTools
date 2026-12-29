-- Phase transition rules for The Lost Explorers (p1 -> pi -> pj -> pk, {i, j, k} = {2, 3, 4}).
--
-- Phase definitions and start points (each phase is entered at most once; the regular phase
-- following each empowered boss phase is merged into that empowered phase):
-- - p1: Initial regular phase before the first empowered boss phase.
--       Starts at pull start (Mor'zahi's Final Ascension: https://www.wowhead.com/spell=1297075).
-- - p2: Empowered Trader phase (plus the following regular phase).
--       Starts 3s before the Trader begins casting the first Mushroom Toss
--       (https://www.wowhead.com/spell=1292104).
-- - p3: Empowered First Mate phase (plus the following regular phase).
--       Starts 3s before the boss begins casting the first Mighty Thud
--       (https://www.wowhead.com/spell=1296094).
-- - p4: Empowered Scrollsage phase (plus the following regular phase).
--       Starts 8s before the boss begins casting the first Frostfire Volley
--       (https://www.wowhead.com/spell=1295891).
--
-- Full encounter phase sequence: p1 -> pi -> pj -> pk where {i, j, k} = {2, 3, 4}.
local _, ns = ...
local L = ns.L
local EncounterCatalog = ns.EncounterCatalog
local EncounterPhases = ns.EncounterPhases
local EncounterTimeline = ns.Api.EncounterTimeline
local Timer = ns.Api.Timer

local MIN_BATCH_SIZE = 3
local REGULAR_MARKER_DURATION = 60
local P2_MARKER_DURATION = 27
local P3_MARKER_DURATION = 11
local P4_MARKER_DURATION = 16

---@param pull EncounterPull
---@param machine PhaseMachine
local function Attach(pull, machine)
    ---@type { eventID: number, timer: number }[]
    local stageBatch = {}
    local batchScheduled = false
    ---@type number|nil
    local batchStartTime = nil
    local visited = { p1 = true }

    local function ProcessStageBatch()
        batchScheduled = false
        local batch = stageBatch
        local enteredAt = batchStartTime or Timer.GetTime()
        stageBatch = {}
        batchStartTime = nil

        local timers = {}
        local seenEventIDs = {}
        local activeCount = 0
        for index = 1, #batch do
            local entry = batch[index]
            if
                not seenEventIDs[entry.eventID]
                and EncounterTimeline.GetEventState(entry.eventID) == EncounterTimeline.EVENT_STATE_ACTIVE
            then
                seenEventIDs[entry.eventID] = true
                timers[entry.timer] = true
                activeCount = activeCount + 1
            end
        end

        if activeCount < MIN_BATCH_SIZE then
            return
        end

        -- Regular-phase batches (60s Final Ascension) can also contain a 16s Shell Spin;
        -- ignore them so the trailing regular phase stays merged into the current phase.
        if timers[REGULAR_MARKER_DURATION] then
            return
        end

        ---@type string|nil
        local incomingPhase = nil
        if timers[P2_MARKER_DURATION] then
            incomingPhase = "p2"
        elseif timers[P3_MARKER_DURATION] then
            incomingPhase = "p3"
        elseif timers[P4_MARKER_DURATION] then
            incomingPhase = "p4"
        end

        if incomingPhase and not visited[incomingPhase] then
            visited[incomingPhase] = true
            machine:Enter(incomingPhase, enteredAt)
        end
    end

    ---@param eventInfo table
    local function OnTimelineEventAdded(eventInfo)
        local eventID = eventInfo.id
        local duration = eventInfo.duration
        if eventID == nil or type(duration) ~= "number" then
            return
        end
        if batchStartTime == nil then
            batchStartTime = Timer.GetTime()
        end
        stageBatch[#stageBatch + 1] = {
            eventID = eventID,
            timer = math.floor(duration + 0.5),
        }
        if not batchScheduled then
            batchScheduled = true
            pull.scope:After(0, ProcessStageBatch)
        end
    end

    pull.scope:Subscribe(EncounterTimeline.OnEventAdded, OnTimelineEventAdded)
end

EncounterPhases.Register({
    encounterID = EncounterCatalog.ID.THE_LOST_EXPLORERS,
    phases = { "p1", "p2", "p3", "p4" },
    phaseMeta = {
        p1 = {
            label = L.PHASE_LOST_EXPLORERS_P1_LABEL,
        },
        p2 = {
            label = L.PHASE_LOST_EXPLORERS_P2_LABEL,
            description = L.PHASE_LOST_EXPLORERS_EMPOWERED_DESC,
        },
        p3 = {
            label = L.PHASE_LOST_EXPLORERS_P3_LABEL,
            description = L.PHASE_LOST_EXPLORERS_EMPOWERED_DESC,
        },
        p4 = {
            label = L.PHASE_LOST_EXPLORERS_P4_LABEL,
            description = L.PHASE_LOST_EXPLORERS_EMPOWERED_DESC,
        },
    },
    attach = Attach,
})
