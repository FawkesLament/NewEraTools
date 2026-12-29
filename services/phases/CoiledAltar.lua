-- Phase transition rules for The Coiled Altar (p1 -> p2 -> i2 -> p3).
--
-- Phase start points:
-- - p2: 70s before Hex Lord Malacrass starts his first Eternal Nightfall cast
--       (https://www.wowhead.com/spell=1286918).
-- - i2: Start of the damage amp phase.
-- - p3: Zul'jan casts Defilement of the Coiled Altar
--       (https://www.wowhead.com/spell=1298381).
local _, ns = ...
local L = ns.L
local EncounterCatalog = ns.EncounterCatalog
local EncounterPhases = ns.EncounterPhases
local EncounterTimeline = ns.Api.EncounterTimeline
local Spell = ns.Api.Spell
local Timer = ns.Api.Timer

local P2_DURATION = 70
local P2_MIN_ELAPSED = 5
local P3_BATCH_WINDOW = 0.01
local P3_BATCH_SIZE = 4
local I2_CHANNEL_UNIT = "boss2"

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

---@param pull EncounterPull
---@param machine PhaseMachine
local function Attach(pull, machine)
    ---@type number|nil
    local p3BatchStart = nil
    local p3BatchCount = 0

    ---@param eventInfo table|nil
    local function OnTimelineEventAdded(eventInfo)
        if type(eventInfo) ~= "table" then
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
        if current.phase == "p1" then
            -- p1 -> p2: 70s timer leading into Hex Lord Malacrass's first Eternal Nightfall (1286918).
            if eventInfo.duration == P2_DURATION and current:GetElapsed() >= P2_MIN_ELAPSED then
                p3BatchStart = nil
                p3BatchCount = 0
                machine:Enter("p2", now)
            end
            return
        end
        if current.phase ~= "i2" then
            return
        end
        -- i2 -> p3: Zul'jan casts Defilement of the Coiled Altar (1298381), scheduling the P3 event batch.
        if p3BatchStart == nil or now - p3BatchStart > P3_BATCH_WINDOW then
            p3BatchStart = now
            p3BatchCount = 1
        else
            p3BatchCount = p3BatchCount + 1
        end
        if p3BatchCount >= P3_BATCH_SIZE then
            p3BatchStart = nil
            p3BatchCount = 0
            machine:Enter("p3", now)
        end
    end

    -- p2 -> i2: damage amp phase starts when boss2 channels with no active encounter timeline events.
    local function OnBoss2ChannelStart()
        if machine:GetPhase() ~= "p2" then
            return
        end
        if HasActiveEncounterEvent() then
            return
        end
        p3BatchStart = nil
        p3BatchCount = 0
        machine:Enter("i2", Timer.GetTime())
    end

    pull.scope:Subscribe(EncounterTimeline.OnAnyEventAdded, OnTimelineEventAdded)
    pull.scope:Add(Spell.OnUnitChannelStart(I2_CHANNEL_UNIT, OnBoss2ChannelStart))
end

EncounterPhases.Register({
    encounterID = EncounterCatalog.ID.COILED_ALTAR,
    phases = { "p1", "p2", "i2", "p3" },
    phaseMeta = {
        p1 = {
            label = L.PHASE_COILED_ALTAR_P1_LABEL,
        },
        p2 = {
            label = L.PHASE_COILED_ALTAR_P2_LABEL,
            description = L.PHASE_COILED_ALTAR_P2_DESC,
        },
        i2 = {
            label = L.PHASE_COILED_ALTAR_I2_LABEL,
            description = L.PHASE_COILED_ALTAR_I2_DESC,
        },
        p3 = {
            label = L.PHASE_COILED_ALTAR_P3_LABEL,
            description = L.PHASE_COILED_ALTAR_P3_DESC,
        },
    },
    attach = Attach,
})
