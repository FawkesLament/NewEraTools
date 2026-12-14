-- State and timing model for Ulatek's P2.5 8-hit soak timeline.
local _, ns = ...
local Internals = ns.Modules.Internals("Ulatek")

local Timeline = Internals.Timeline
local Timer = ns.Api.Timer

local LEAD_SECONDS = 5
local FLASH_SECONDS = 0.2
local HOLD_SECONDS = 0.75
local PREVIEW_CORNER = Timeline.P25_SOAK_YELL_CORNER

local RAW_HITS = Timeline.P25_SOAK_HITS
local HIT_COUNT = #RAW_HITS
local START_AT = RAW_HITS[1] - LEAD_SECONDS
local HIT_AT = {}
for index = 1, HIT_COUNT do
    HIT_AT[index] = RAW_HITS[index] - START_AT
end
local DURATION = HIT_AT[HIT_COUNT]
local LOOP = DURATION + HOLD_SECONDS

---@alias UlatekSoakTimelineNodeStatus "pending"|"active"|"completed"

---@class UlatekSoakTimelineNode
---@field hit integer
---@field status UlatekSoakTimelineNodeStatus
---@field flashing boolean
---@field assigned boolean

---@class UlatekSoakTimelineState
---@field elapsed number  Sequence time, 0..DURATION.
---@field progress number  Fill fraction, 0..1.
---@field activeHit integer|nil
---@field nodes UlatekSoakTimelineNode[]

local SoakTimeline = {
    LEAD_SECONDS = LEAD_SECONDS,
    START_AT = START_AT,
    HIT_COUNT = HIT_COUNT,
    HIT_AT = HIT_AT,
    DURATION = DURATION,
    HOLD = HOLD_SECONDS,
    FLASH = FLASH_SECONDS,
    LOOP = LOOP,
    PREVIEW_CORNER = PREVIEW_CORNER,
}
Internals.SoakTimeline = SoakTimeline

---@param index integer
---@return number
function SoakTimeline.HitFraction(index)
    return HIT_AT[index] / DURATION
end

---Lookup set of hit indices (1..8) owned by `group` for `firstCorner`, or nil when unknown.
---@param group "A"|"B"|"C"|nil
---@param firstCorner integer|nil
---@return table<integer, boolean>|nil
function SoakTimeline.AssignedHitsForGroup(group, firstCorner)
    local byGroup = firstCorner and Timeline.P25_SOAK_GROUP_HITS[firstCorner]
    local hits = byGroup and group and byGroup[group]
    if not hits then
        return nil
    end
    local set = {}
    for index = 1, #hits do
        set[hits[index]] = true
    end
    return set
end

---Lookup set of hit indices owned by `group` for the Edit Mode preview (corner 4 sequence).
---@param group "A"|"B"|"C"|nil
---@return table<integer, boolean>|nil
function SoakTimeline.PreviewAssignedHits(group)
    return SoakTimeline.AssignedHitsForGroup(group, PREVIEW_CORNER)
end

---@param elapsed number
---@param flashElapsed number
---@param assignedHits table<integer, boolean>|nil
---@return UlatekSoakTimelineState
local function BuildState(elapsed, flashElapsed, assignedHits)
    local completed = 0
    for index = 1, HIT_COUNT do
        if elapsed >= HIT_AT[index] then
            completed = index
        end
    end
    local activeHit
    if completed < HIT_COUNT then
        activeHit = completed + 1
    end

    local nodes = {}
    for index = 1, HIT_COUNT do
        local status = "pending"
        if index <= completed then
            status = "completed"
        elseif index == activeHit then
            status = "active"
        end
        local sinceHit = flashElapsed - HIT_AT[index]
        nodes[index] = {
            hit = index,
            status = status,
            flashing = sinceHit >= 0 and sinceHit < FLASH_SECONDS,
            assigned = assignedHits ~= nil and assignedHits[index] == true,
        }
    end

    return {
        elapsed = elapsed,
        progress = elapsed / DURATION,
        activeHit = activeHit,
        nodes = nodes,
    }
end

---One 0..DURATION pass. Used in live pulls and pad tests; does not loop.
---@param elapsed number
---@param assignedHits table<integer, boolean>|nil
---@return UlatekSoakTimelineState
function SoakTimeline.SequenceState(elapsed, assignedHits)
    elapsed = tonumber(elapsed) or 0
    if elapsed < 0 then
        elapsed = 0
    elseif elapsed > DURATION then
        elapsed = DURATION
    end
    return BuildState(elapsed, elapsed, assignedHits)
end

---Looping preview state for Edit Mode.
---@param loopElapsed number
---@param assignedHits table<integer, boolean>|nil
---@return UlatekSoakTimelineState
function SoakTimeline.StateAt(loopElapsed, assignedHits)
    loopElapsed = tonumber(loopElapsed) or 0
    if loopElapsed < 0 then
        loopElapsed = 0
    end
    local cycle = loopElapsed % LOOP
    local elapsed = cycle
    if elapsed > DURATION then
        elapsed = DURATION
    end
    return BuildState(elapsed, cycle, assignedHits)
end

---@type number|nil
local previewOrigin

function SoakTimeline.BeginPreviewClock()
    if not previewOrigin then
        previewOrigin = Timer.GetTime()
    end
end

---@return number
function SoakTimeline.PreviewElapsed()
    if not previewOrigin then
        return 0
    end
    return Timer.GetTime() - previewOrigin
end

function SoakTimeline.EndPreviewClock()
    previewOrigin = nil
end
