-- Phase transition rules for Nek'zali the Soulcoiler (p1 -> i1 -> p2).
--
-- Phase start points:
-- - p1: Pull start.
-- - i1: boss1 finishes its 1.5s Ritual of Awakening cast.
-- - p2: Nek'zali finishes casting Uncoiling — exactly 8s before Nek'zali starts
--       casting the first Invoke (https://www.wowhead.com/spell=1299673).
local _, ns = ...
local L = ns.L
local EncounterCatalog = ns.EncounterCatalog
local EncounterPhases = ns.EncounterPhases
local EncounterTimeline = ns.Api.EncounterTimeline
local Spell = ns.Api.Spell
local Timer = ns.Api.Timer

local BOSS_UNIT = "boss1"
local RITUAL_CAST_DURATION = 1.5
local RITUAL_CAST_TOLERANCE = 0.2
local P2_INVOKE_DURATION = 8
local P2_AMANI_DURATION = 20
local P2_REND_DURATION = 49.5
local P2_REND_TOLERANCE = 0.5

---@param duration number
---@return boolean
local function IsP2OpeningDuration(duration)
    local rounded = math.floor(duration + 0.5)
    return rounded == P2_INVOKE_DURATION
        or rounded == P2_AMANI_DURATION
        or math.abs(duration - P2_REND_DURATION) <= P2_REND_TOLERANCE
end

---@param pull EncounterPull
---@param machine PhaseMachine
local function Attach(pull, machine)
    ---@type number|nil
    local bossCastStartTime = nil

    ---@param unitTarget string
    local function OnCastStart(unitTarget)
        if unitTarget ~= BOSS_UNIT or machine:GetPhase() ~= "p1" then
            return
        end
        bossCastStartTime = Timer.GetTime()
    end

    ---@param unitTarget string
    local function OnCastInterrupted(unitTarget)
        if unitTarget ~= BOSS_UNIT then
            return
        end
        bossCastStartTime = nil
    end

    ---@param unitTarget string
    local function OnCastStop(unitTarget)
        if unitTarget ~= BOSS_UNIT or machine:GetPhase() ~= "p1" then
            return
        end
        if bossCastStartTime == nil then
            return
        end
        local now = Timer.GetTime()
        local duration = now - bossCastStartTime
        bossCastStartTime = nil
        if math.abs(duration - RITUAL_CAST_DURATION) <= RITUAL_CAST_TOLERANCE then
            machine:Enter("i1", now)
        end
    end

    ---@param eventInfo table|nil
    local function OnTimelineEventAdded(eventInfo)
        if type(eventInfo) ~= "table" then
            return
        end
        if eventInfo.source ~= EncounterTimeline.EVENT_SOURCE_ENCOUNTER then
            return
        end
        if machine:GetPhase() ~= "i1" then
            return
        end
        local duration = eventInfo.duration
        if type(duration) ~= "number" then
            return
        end
        if IsP2OpeningDuration(duration) then
            machine:Enter("p2", Timer.GetTime())
        end
    end

    pull.scope:Subscribe(Spell.OnCastStart, OnCastStart)
    pull.scope:Subscribe(Spell.OnCastInterrupted, OnCastInterrupted)
    pull.scope:Subscribe(Spell.OnCastStop, OnCastStop)
    pull.scope:Subscribe(EncounterTimeline.OnAnyEventAdded, OnTimelineEventAdded)
end

EncounterPhases.Register({
    encounterID = EncounterCatalog.ID.NEKZALI_THE_SOULCOILER,
    phases = { "p1", "i1", "p2" },
    phaseMeta = {
        p1 = {
            label = L.PHASE_NEKZALI_P1_LABEL,
        },
        i1 = {
            label = L.PHASE_NEKZALI_I1_LABEL,
            description = L.PHASE_NEKZALI_I1_DESC,
        },
        p2 = {
            label = L.PHASE_NEKZALI_P2_LABEL,
            description = L.PHASE_NEKZALI_P2_DESC,
        },
    },
    attach = Attach,
})
