-- Shared boss encounter lifecycle, room detection, rate-aware pull clock, and synthetic test-pull orchestration.
--
-- Usage:
--   1. At file load, create a handle with `BossEncounter.New({ encounterID = ..., instanceID = ..., subzones = ... })`.
--      Does not subscribe to game events.
--   2. Register pull callbacks via `handle:SetHandlers(handlers)` (or pass them directly to `Enable`).
--      `onPullStart(pull)` receives an `EncounterPull` with a pull-scoped `ResourceScope` (`pull.scope`)
--      and rate-aware clock helpers (`GetElapsed`, `ToWallTime`, `ToRealDelay`, `At`).
--      `onPullEnd(pull)` runs after `pull.scope:Dispose()` with `GetActivePull() == nil`.
--      `onEncounterEnd(info)` runs only on real `ENCOUNTER_END`, after `onPullEnd`.
--   3. In `OnEnable`, call `handle:Enable()` (idempotent) to subscribe to live `ENCOUNTER_START`/`END`.
--   4. Outside live encounters, `handle:StartTestPull(options)` / `StopTestPull()` run synthetic pulls
--      through the same `onPullStart`/`onPullEnd` handlers (preempted automatically by `ENCOUNTER_START`).
--   5. When `subzones` is provided, `handle:IsInRoom(difficultyID?)` checks instance, subzone, and optional
--      difficulty. `handle:OnRoomChanged(cb)`, `OnRoomEnter(cb)`, and `OnRoomLeave(cb)` lazily subscribe once
--      to zone events on first registration and fire on room/difficulty transitions (returning unsubscribe).
local _, ns = ...
local ResourceScope = ns.ResourceScope
local Encounter = ns.Api.Encounter
local Instance = ns.Api.Instance
local Timer = ns.Api.Timer

local DEFAULT_TICK_INTERVAL = 0.05

local BossEncounter = {}
ns.BossEncounter = BossEncounter

---@class BossEncounterSpec
---@field encounterID number
---@field instanceID number|nil
---@field subzones string[]|nil  Localized GetSubZoneText() names for this boss's room.

---@class EncounterEndInfo
---@field encounterID number
---@field difficultyID number
---@field groupSize number
---@field success boolean

---@class BossEncounterHandlers
---@field onPullStart fun(pull: EncounterPull)
---@field onPullEnd fun(pull: EncounterPull)|nil
---@field onEncounterEnd fun(info: EncounterEndInfo)|nil

---@class TestPullOptions
---@field difficultyID number|nil
---@field rate number|nil
---@field duration number|nil
---@field onTick fun(elapsed: number, duration: number|nil, rate: number)|nil
---@field tickInterval number|nil
---@field onFinished fun()|nil

---@class EncounterPull
---@field encounterID number
---@field difficultyID number
---@field isTest boolean
---@field rate number
---@field startTime number
---@field scope ResourceScope
---@field GetElapsed fun(self: EncounterPull): number
---@field ToWallTime fun(self: EncounterPull, pullElapsed: number): number
---@field ToRealDelay fun(self: EncounterPull, pullDelay: number): number
---@field At fun(self: EncounterPull, pullElapsed: number, callback: fun())

---@class BossEncounter
---@field encounterID number
---@field instanceID number|nil
---@field IsInEncounter fun(self: BossEncounter): boolean
---@field IsTestPullActive fun(self: BossEncounter): boolean
---@field IsPullActive fun(self: BossEncounter): boolean
---@field GetActivePull fun(self: BossEncounter): EncounterPull|nil
---@field IsInRoom fun(self: BossEncounter, difficultyID: number|nil): boolean
---@field OnRoomChanged fun(self: BossEncounter, callback: fun(inRoom: boolean, info: InstanceInfo)): fun()
---@field OnRoomEnter fun(self: BossEncounter, callback: fun(info: InstanceInfo)): fun()
---@field OnRoomLeave fun(self: BossEncounter, callback: fun(info: InstanceInfo)): fun()
---@field SetHandlers fun(self: BossEncounter, handlers: BossEncounterHandlers)
---@field Enable fun(self: BossEncounter, handlers: BossEncounterHandlers|nil)
---@field StartTestPull fun(self: BossEncounter, options: TestPullOptions|nil): EncounterPull|nil
---@field StopTestPull fun(self: BossEncounter)

local EncounterPull = {}
EncounterPull.__index = EncounterPull

---@param encounterID number
---@param difficultyID number
---@param isTest boolean
---@param rate number
---@return EncounterPull
local function NewPull(encounterID, difficultyID, isTest, rate)
    return setmetatable({
        encounterID = encounterID,
        difficultyID = difficultyID,
        isTest = isTest,
        rate = rate,
        startTime = Timer.GetTime(),
        scope = ResourceScope.New(),
    }, EncounterPull)
end

---Pull-relative elapsed seconds, scaled by `pull.rate`.
---@return number
function EncounterPull:GetElapsed()
    return (Timer.GetTime() - self.startTime) * self.rate
end

---Converts a pull-elapsed timestamp (seconds) into a `Timer.GetTime()` wall-clock timestamp.
---@param pullElapsed number
---@return number
function EncounterPull:ToWallTime(pullElapsed)
    return self.startTime + pullElapsed / self.rate
end

---Converts a pull-elapsed delay (seconds) into real-time seconds (`pullDelay / pull.rate`).
---@param pullDelay number
---@return number
function EncounterPull:ToRealDelay(pullDelay)
    return pullDelay / self.rate
end

---Runs `callback` at `pullElapsed` pull seconds (immediately if already reached), or no-ops if disposed.
---@param pullElapsed number
---@param callback fun()
function EncounterPull:At(pullElapsed, callback)
    assert(type(pullElapsed) == "number", "EncounterPull:At requires pullElapsed")
    assert(type(callback) == "function", "EncounterPull:At requires callback")
    if self.scope:IsDisposed() then
        return
    end
    local remaining = pullElapsed - self:GetElapsed()
    if remaining <= 0 then
        callback()
        return
    end
    self.scope:After(self:ToRealDelay(remaining), callback)
end

---Creates a read-only encounter handle without subscribing to game events.
---@param spec BossEncounterSpec
---@return BossEncounter
function BossEncounter.New(spec)
    assert(type(spec) == "table", "BossEncounter.New requires a spec table")
    assert(type(spec.encounterID) == "number", "BossEncounter.New requires encounterID")
    assert(
        spec.instanceID == nil or type(spec.instanceID) == "number",
        "BossEncounter.New instanceID must be a number or nil"
    )

    local encounterID = spec.encounterID
    local instanceID = spec.instanceID
    local subzoneSet = nil
    if spec.subzones ~= nil then
        assert(type(spec.subzones) == "table", "BossEncounter.New subzones must be a table or nil")
        subzoneSet = {}
        local count = 0
        for _, name in ipairs(spec.subzones) do
            assert(
                type(name) == "string" and name ~= "",
                "BossEncounter.New subzones entries must be non-empty strings"
            )
            subzoneSet[name] = true
            count = count + 1
        end
        for _ in pairs(spec.subzones) do
            count = count - 1
        end
        assert(count == 0, "BossEncounter.New subzones must be a contiguous array")
    end
    local hasSubzones = subzoneSet ~= nil and next(subzoneSet) ~= nil

    local enabled = false
    ---@type BossEncounterHandlers|nil
    local handlers = nil
    ---@type EncounterPull|nil
    local livePull = nil
    ---@type EncounterPull|nil
    local testPull = nil

    local zoneSubscribed = false
    ---@type boolean|nil
    local lastInRoom = nil
    ---@type number|nil
    local lastDifficultyID = nil
    ---@type { kind: "changed"|"enter"|"leave", callback: function, active: boolean }[]
    local roomListeners = {}

    ---@param info InstanceInfo
    ---@param difficultyID number|nil
    ---@return boolean
    local function CheckInRoom(info, difficultyID)
        if not hasSubzones then
            return false
        end
        if instanceID ~= nil and info.instanceID ~= instanceID then
            return false
        end
        if difficultyID ~= nil and info.difficultyID ~= difficultyID then
            return false
        end
        return subzoneSet[Instance.GetSubZoneText()] == true
    end

    local function EvaluateRoom()
        local info = Instance.GetInfo()
        -- Zoning/respawn events can briefly report an empty subzone while still in the same instance;
        -- ignore that transient blank value so room listeners do not churn leave -> enter.
        if
            Instance.GetSubZoneText() == ""
            and lastInRoom == true
            and (instanceID == nil or info.instanceID == instanceID)
        then
            return
        end
        local inRoom = CheckInRoom(info, nil)
        local difficultyID = info.difficultyID
        local wasUninitialized = lastInRoom == nil
        local wasInRoom = lastInRoom == true
        local entered = not wasInRoom and inRoom
        local left = wasInRoom and not inRoom
        local changed = wasUninitialized or (inRoom ~= wasInRoom) or (inRoom and difficultyID ~= lastDifficultyID)

        lastInRoom = inRoom
        lastDifficultyID = difficultyID

        if not changed and not entered and not left then
            return
        end

        local snapshot = {}
        for index = 1, #roomListeners do
            snapshot[index] = roomListeners[index]
        end
        for index = 1, #snapshot do
            local entry = snapshot[index]
            if entry.active then
                if entry.kind == "changed" and changed then
                    entry.callback(inRoom, info)
                elseif entry.kind == "enter" and entered then
                    entry.callback(info)
                elseif entry.kind == "leave" and left then
                    entry.callback(info)
                end
            end
        end
    end

    local function EnsureZoneSubscription()
        if zoneSubscribed then
            return
        end
        zoneSubscribed = true
        Instance.OnEnteringWorld(EvaluateRoom)
        Instance.OnZoneChanged(EvaluateRoom)
        Instance.OnZoneChangedIndoors(EvaluateRoom)
        Instance.OnZoneChangedNewArea(EvaluateRoom)
        if type(Instance.OnDifficultyChanged) == "function" then
            Instance.OnDifficultyChanged(EvaluateRoom)
        end
    end

    ---@param kind "changed"|"enter"|"leave"
    ---@param callback function
    ---@return fun()
    local function AddRoomListener(kind, callback)
        EnsureZoneSubscription()
        local entry = {
            kind = kind,
            callback = callback,
            active = true,
        }
        roomListeners[#roomListeners + 1] = entry
        return function()
            if not entry.active then
                return
            end
            entry.active = false
            for index, candidate in ipairs(roomListeners) do
                if candidate == entry then
                    table.remove(roomListeners, index)
                    break
                end
            end
        end
    end

    local function DisposeTestPull()
        local pull = testPull
        if not pull then
            return
        end
        testPull = nil
        pull.scope:Dispose()
        if handlers and handlers.onPullEnd then
            handlers.onPullEnd(pull)
        end
    end

    local function DisposeLivePull()
        local pull = livePull
        if not pull then
            return
        end
        livePull = nil
        pull.scope:Dispose()
        if handlers and handlers.onPullEnd then
            handlers.onPullEnd(pull)
        end
    end

    ---@param pull EncounterPull
    ---@param clearActive fun()
    local function RunOnPullStart(pull, clearActive)
        if not handlers or not handlers.onPullStart then
            return
        end
        local ok, err = xpcall(function()
            handlers.onPullStart(pull)
        end, Encounter.AttachTraceback)
        if not ok then
            clearActive()
            pull.scope:Dispose()
            error(err, 0)
        end
    end

    local methods = {}

    ---True only during a live pull (`ENCOUNTER_START`..`ENCOUNTER_END`).
    ---@return boolean
    function methods:IsInEncounter()
        return livePull ~= nil
    end

    ---True only while a synthetic test pull is running.
    ---@return boolean
    function methods:IsTestPullActive()
        return testPull ~= nil
    end

    ---True when either a live pull or a test pull is active.
    ---@return boolean
    function methods:IsPullActive()
        return livePull ~= nil or testPull ~= nil
    end

    ---Returns the active live or test pull, or nil when idle.
    ---@return EncounterPull|nil
    function methods:GetActivePull()
        return livePull or testPull
    end

    ---True when the player is in the configured boss room (matching instance, subzone, and optional difficulty).
    ---@param difficultyID number|nil
    ---@return boolean
    function methods:IsInRoom(difficultyID)
        assert(
            difficultyID == nil or type(difficultyID) == "number",
            "BossEncounter:IsInRoom difficultyID must be a number or nil"
        )
        if not hasSubzones then
            return false
        end
        return CheckInRoom(Instance.GetInfo(), difficultyID)
    end

    ---Subscribes to room state transitions (`inRoom` changes or `difficultyID` changes while inside).
    ---@param callback fun(inRoom: boolean, info: InstanceInfo)
    ---@return fun() unsubscribe
    function methods:OnRoomChanged(callback)
        assert(type(callback) == "function", "BossEncounter:OnRoomChanged requires a callback")
        return AddRoomListener("changed", callback)
    end

    ---Subscribes to transitions into the boss room.
    ---@param callback fun(info: InstanceInfo)
    ---@return fun() unsubscribe
    function methods:OnRoomEnter(callback)
        assert(type(callback) == "function", "BossEncounter:OnRoomEnter requires a callback")
        return AddRoomListener("enter", callback)
    end

    ---Subscribes to transitions out of the boss room.
    ---@param callback fun(info: InstanceInfo)
    ---@return fun() unsubscribe
    function methods:OnRoomLeave(callback)
        assert(type(callback) == "function", "BossEncounter:OnRoomLeave requires a callback")
        return AddRoomListener("leave", callback)
    end

    ---Registers pull lifecycle callbacks without subscribing to live encounter events.
    ---@param nextHandlers BossEncounterHandlers
    function methods:SetHandlers(nextHandlers)
        assert(type(nextHandlers) == "table", "BossEncounter:SetHandlers requires a handlers table")
        assert(type(nextHandlers.onPullStart) == "function", "BossEncounter:SetHandlers requires onPullStart")
        assert(
            nextHandlers.onPullEnd == nil or type(nextHandlers.onPullEnd) == "function",
            "BossEncounter:SetHandlers onPullEnd must be a function or nil"
        )
        assert(
            nextHandlers.onEncounterEnd == nil or type(nextHandlers.onEncounterEnd) == "function",
            "BossEncounter:SetHandlers onEncounterEnd must be a function or nil"
        )
        handlers = nextHandlers
    end

    ---Subscribes to live `ENCOUNTER_START`/`ENCOUNTER_END` events (idempotent; call from `OnEnable`).
    ---@param enableHandlers BossEncounterHandlers|nil
    function methods:Enable(enableHandlers)
        if enableHandlers ~= nil then
            self:SetHandlers(enableHandlers)
        end
        assert(handlers ~= nil, "BossEncounter:Enable requires handlers")
        if enabled then
            return
        end
        enabled = true

        Encounter.OnStart(function(id, _, startDifficultyID)
            if id ~= encounterID then
                return
            end
            DisposeTestPull()
            if livePull then
                return
            end
            local pull = NewPull(encounterID, startDifficultyID or 0, false, 1)
            livePull = pull
            RunOnPullStart(pull, function()
                if livePull == pull then
                    livePull = nil
                end
            end)
        end)

        Encounter.OnEnd(function(id, _, endDifficultyID, groupSize, success)
            if id ~= encounterID then
                return
            end
            DisposeLivePull()
            if handlers and handlers.onEncounterEnd then
                handlers.onEncounterEnd({
                    encounterID = id,
                    difficultyID = endDifficultyID or 0,
                    groupSize = groupSize or 0,
                    success = success == 1 or success == true,
                })
            end
        end)
    end

    ---Starts (or restarts) a synthetic test pull; returns nil if a live encounter is active.
    ---@param options TestPullOptions|nil
    ---@return EncounterPull|nil
    function methods:StartTestPull(options)
        options = options or {}
        assert(type(options) == "table", "BossEncounter:StartTestPull options must be a table or nil")
        local rate = options.rate == nil and 1 or options.rate
        assert(type(rate) == "number" and rate > 0, "BossEncounter:StartTestPull rate must be > 0")
        local duration = options.duration
        assert(
            duration == nil or (type(duration) == "number" and duration >= 0),
            "BossEncounter:StartTestPull duration must be non-negative or nil"
        )
        local tickInterval = options.tickInterval == nil and DEFAULT_TICK_INTERVAL or options.tickInterval
        assert(
            type(tickInterval) == "number" and tickInterval > 0,
            "BossEncounter:StartTestPull tickInterval must be > 0"
        )
        assert(
            options.onTick == nil or type(options.onTick) == "function",
            "BossEncounter:StartTestPull onTick must be a function or nil"
        )
        assert(
            options.onFinished == nil or type(options.onFinished) == "function",
            "BossEncounter:StartTestPull onFinished must be a function or nil"
        )

        if livePull ~= nil then
            return nil
        end

        DisposeTestPull()

        local pull = NewPull(encounterID, options.difficultyID or 0, true, rate)
        testPull = pull
        RunOnPullStart(pull, function()
            if testPull == pull then
                testPull = nil
            end
        end)
        if testPull ~= pull then
            pull.scope:Dispose()
            return nil
        end

        local onTick = options.onTick
        if onTick then
            onTick(0, duration, rate)
            if testPull ~= pull then
                return nil
            end
            pull.scope:Ticker(tickInterval, function()
                local elapsed = pull:GetElapsed()
                if duration ~= nil and elapsed > duration then
                    elapsed = duration
                end
                onTick(elapsed, duration, rate)
            end)
        end

        if duration ~= nil then
            local onFinished = options.onFinished
            pull:At(duration, function()
                if testPull ~= pull then
                    return
                end
                DisposeTestPull()
                if onFinished then
                    onFinished()
                end
            end)
        end

        return pull
    end

    ---Stops and disposes the active test pull, if any.
    function methods:StopTestPull()
        DisposeTestPull()
    end

    local metadata = {
        encounterID = encounterID,
        instanceID = instanceID,
    }
    setmetatable(metadata, { __index = methods })

    return setmetatable({}, {
        __index = metadata,
        __newindex = function()
            error("BossEncounter handle is read-only", 2)
        end,
    })
end
