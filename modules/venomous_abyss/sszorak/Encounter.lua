local _, ns = ...
local Internals = ns.Modules.Internals("Sszorak")
local BossEncounter = ns.BossEncounter

local Sszorak = ns.Modules.Get("Sszorak")
local Timeline = Internals.Timeline

-- Mythic Sszorak in The Venomous Abyss; matches DBM/WCL encounter ID 3420.
local ENCOUNTER_ID = 3420
local INSTANCE_ID = ns.PanelGroups.VENOMOUS_ABYSS.instanceID
-- The boss is tanked on the entrance-exit centerline, near the entrance edge at x = 1.
local BOSS_X = 0.7
-- How far each group stands above or below the boss.
local GROUP_OFFSET = 0.25
-- At entrance/exit stations, groups sit this much closer to center on X than the boss (boss unchanged).
local GROUP_EDGE_INSET = 0.1
-- Preview plays the same timeline this many times faster than a real pull.
local ANIM_PREVIEW_RATE = 10
local STATION_HOME = Timeline.STATION_HOME
local STATION_CENTER = Timeline.STATION_CENTER
local STATION_FAR = Timeline.STATION_FAR
local STATION_X = {
    [STATION_HOME] = BOSS_X,
    [STATION_CENTER] = 0,
    [STATION_FAR] = -BOSS_X,
}

-- Group A stands below the boss, group B above.
local GROUP_DIRECTIONS = {
    A = -1,
    B = 1,
}

Sszorak.ENCOUNTER_ID = ENCOUNTER_ID
Sszorak.ANIM_PREVIEW_RATE = ANIM_PREVIEW_RATE
Sszorak.STATION_HOME = STATION_HOME
Sszorak.STATION_CENTER = STATION_CENTER
Sszorak.STATION_FAR = STATION_FAR

Internals.Encounter = BossEncounter.New({
    encounterID = ENCOUNTER_ID,
    instanceID = INSTANCE_ID,
    subzones = { "Altar of the Six Winds", "六风祭坛" },
})

---@type SszorakGroup[]
Sszorak.GROUPS = { "A", "B" }

-- Session-only: schedule for the current pull / map test (heroic when difficulty is unknown).
---@type SszorakTimelineSchedule
Sszorak.ACTIVE_SCHEDULE = Timeline.GetSchedule()

local function SetActiveSchedule(difficultyID)
    Sszorak.ACTIVE_SCHEDULE = Timeline.GetSchedule(difficultyID)
end

-- Session-only map animation: which horizontal station the dots occupy.
local positionStation = STATION_HOME
local mapAnimating = false
local testWithCapture = false

---@return boolean
function Sszorak:IsInEncounter()
    return Internals.Encounter:IsInEncounter()
end

---Whether a pull or map-test timeline is running.
---@return boolean
function Sszorak:IsMapAnimating()
    return mapAnimating
end

---Whether the boss/group dots are at the entrance-side home station.
---@return boolean
function Sszorak:IsAtHomeStation()
    return positionStation == STATION_HOME
end

---Elapsed timeline seconds since the current pull/test started (scaled by animation rate).
---@return number
function Sszorak:GetTimelineElapsed()
    local pull = Internals.Encounter:GetActivePull()
    if not pull or not mapAnimating then
        return 0
    end
    return pull:GetElapsed()
end

local function NotifyPositionsChanged()
    if Sszorak.OnPositionsChanged then
        Sszorak:OnPositionsChanged()
    end
end

local function NotifyMapAnimationStarted()
    if Sszorak.OnMapAnimationStarted then
        Sszorak:OnMapAnimationStarted()
    end
end

local function NotifyMapAnimationStopped()
    if Sszorak.OnMapAnimationStopped then
        Sszorak:OnMapAnimationStopped()
    end
end

local function SetPositionStation(station)
    if positionStation == station then
        return
    end
    local fromStation = positionStation
    positionStation = station
    if station == STATION_HOME and fromStation ~= STATION_HOME then
        -- communication/Host.lua. Home returns clear the active protocol's buffer.
        Sszorak:ClearCalloutMessages()
    end
    Sszorak:NotifyCalloutStationChanged(fromStation, station)
    NotifyPositionsChanged()
end

local function CurrentPositionX()
    return STATION_X[positionStation]
end

---Group X: same station as the boss, but nudged toward center on entrance/exit sides.
local function CurrentGroupPositionX()
    local x = CurrentPositionX()
    if x > 0 then
        return x - GROUP_EDGE_INSET
    end
    if x < 0 then
        return x + GROUP_EDGE_INSET
    end
    return 0
end

---@class MapAnimationOptions
---@field rate number|nil  How fast timeline seconds elapse. Defaults to 1.

local function NotifyEncounterChanged()
    if Sszorak.OnEncounterChanged then
        Sszorak:OnEncounterChanged()
    end
end

---@param pull EncounterPull
local function BeginAnimation(pull)
    mapAnimating = true
    positionStation = STATION_HOME
    NotifyPositionsChanged()
    NotifyMapAnimationStarted()
    for _, entry in ipairs(Sszorak.ACTIVE_SCHEDULE.positionTimeline) do
        local station = entry.station
        pull:At(entry.time, function()
            SetPositionStation(station)
        end)
    end
end

local function EndAnimation()
    if not mapAnimating then
        return
    end
    mapAnimating = false
    SetPositionStation(STATION_HOME)
    NotifyMapAnimationStopped()
end

Internals.Encounter:SetHandlers({
    onPullStart = function(pull)
        if pull.isTest then
            if testWithCapture then
                testWithCapture = false
                pull.scope:Add(function()
                    Sszorak:EndCalloutCapture()
                end)
                Sszorak:BeginCalloutCapture()
            end
            pull.scope:Add(EndAnimation)
            BeginAnimation(pull)
            return
        end
        SetActiveSchedule(pull.difficultyID)
        pull.scope:Add(function()
            Sszorak:EndCalloutCapture()
        end)
        Sszorak:BeginCalloutCapture()
        pull.scope:Add(EndAnimation)
        BeginAnimation(pull)
        NotifyEncounterChanged()
    end,
    onPullEnd = function(pull)
        if pull.isTest then
            return
        end
        NotifyEncounterChanged()
    end,
})

---Starts map test mode: fast timeline plus protocol capture until `EndMapTest`.
function Sszorak:StartMapTest()
    if Internals.Encounter:IsInEncounter() then
        return
    end
    SetActiveSchedule(nil)
    testWithCapture = true
    local pull = Internals.Encounter:StartTestPull({ rate = ANIM_PREVIEW_RATE })
    if not pull then
        testWithCapture = false
    end
end

---Ends map test mode and stops protocol capture.
function Sszorak:EndMapTest()
    if Internals.Encounter:IsInEncounter() then
        return
    end
    testWithCapture = false
    if Internals.Encounter:IsTestPullActive() then
        Internals.Encounter:StopTestPull()
        return
    end
    self:EndCalloutCapture()
    self:StopMapAnimation()
end

---Starts (or restarts) the map animation from home and follows `ACTIVE_SCHEDULE`.
---@param options MapAnimationOptions|nil
function Sszorak:StartMapAnimation(options)
    if Internals.Encounter:IsInEncounter() then
        return
    end
    options = options or {}
    testWithCapture = false
    Internals.Encounter:StartTestPull({ rate = options.rate or 1 })
end

---Stops the map animation and snaps the dots back home.
function Sszorak:StopMapAnimation()
    if Internals.Encounter:IsInEncounter() then
        return
    end
    if Internals.Encounter:IsTestPullActive() then
        Internals.Encounter:StopTestPull()
        return
    end
    SetPositionStation(STATION_HOME)
    NotifyMapAnimationStopped()
end

---Starts watching for this boss fight. Called from OnEnable.
function Sszorak:ListenForEncounter()
    Internals.Encounter:Enable()
end

---@return ArenaPoint  In the same coordinates as GetArenaVertices.
function Sszorak:GetBossPosition()
    return { x = CurrentPositionX(), y = 0 }
end

---@param group SszorakGroup
---@return ArenaPoint  In the same coordinates as GetArenaVertices.
function Sszorak:GetGroupPosition(group)
    local direction = assert(GROUP_DIRECTIONS[group], "Unknown group: " .. tostring(group))
    return { x = CurrentGroupPositionX(), y = direction * GROUP_OFFSET }
end
