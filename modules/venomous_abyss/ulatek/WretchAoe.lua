-- Predicts and calibrates Phase 1 Wretch AoE (Festering Eruption) cast times for Ulatek.
local _, ns = ...
local Internals = ns.Modules.Internals("Ulatek")
local ResourceScope = ns.ResourceScope
local Encounter = ns.Api.Encounter
local EncounterTimeline = ns.Api.EncounterTimeline
local Secrets = ns.Api.Secrets
local Spell = ns.Api.Spell
local Timer = ns.Api.Timer
local Unit = ns.Api.Unit

local PHASE_P1 = "P1"
local PHASE_P2_WAIT = "P2_WAIT"
local PHASE_P3 = "P3"
local PHASE_STOPPED = "STOPPED"

local STATUS_PENDING = "pending"
local STATUS_ALIVE = "alive"
local STATUS_DEAD = "dead"

local ENTRY_PREDICTED = "predicted"
local ENTRY_CONFIRMED = "confirmed"
local ENTRY_UNOBSERVED = "unobserved"

local EVENT_PREDICTED = "predicted"
local EVENT_CONFIRMED = "confirmed"
local EVENT_FINISHED = "finished"
local EVENT_CANCELLED = "cancelled"
local EVENT_EXPIRED = "expired"

local BOSS_TOKENS = {}
for index = 1, 8 do
    BOSS_TOKENS[index] = "boss" .. index
end

---@class UlatekWretchAoeConfig
---@field LEVEL integer
---@field R1_FIRST_OFFSET number
---@field R1_FIRST_WINDOW number
---@field R2_FIRST_OFFSET number
---@field R2_FIRST_WINDOW number
---@field REPEAT_INTERVAL number
---@field REPEAT_WINDOW number
---@field CAST_FIRST number
---@field CAST_REPEAT number
---@field MATCH_TOLERANCE number
---@field KEEP_IF_VANISH_WITHIN number
---@field EXPIRE_GRACE number
---@field FALLBACK_ENGAGE_DELAY number
---@field FALLBACK_WINDOW number
---@field TICK_INTERVAL number
---@field R1_BAR_DURATION number
---@field R1_BAR_WINDOW number
---@field ADD_BAR_DURATION number
---@field P2_BAR_DURATION number
---@field P3_WRETCH_RECORD_ID integer
---@field P3_WRETCH_WINDOW_CENTER number
---@field P3_WRETCH_WINDOW_HALF number
---@field BOSS_SCAN_MAX integer
local CONFIG = {
    LEVEL = 92,
    R1_FIRST_OFFSET = 34.6,
    R1_FIRST_WINDOW = 0.6,
    R2_FIRST_OFFSET = 33.9,
    R2_FIRST_WINDOW = 0.4,
    REPEAT_INTERVAL = 34.8,
    REPEAT_WINDOW = 0.4,
    CAST_FIRST = 4.0,
    CAST_REPEAT = 2.0,
    MATCH_TOLERANCE = 2.0,
    KEEP_IF_VANISH_WITHIN = 3.0,
    EXPIRE_GRACE = 2.5,
    FALLBACK_ENGAGE_DELAY = 2.5,
    FALLBACK_WINDOW = 1.5,
    TICK_INTERVAL = 0.1,
    R1_BAR_DURATION = 1,
    R1_BAR_WINDOW = 0.5,
    ADD_BAR_DURATION = 69,
    P2_BAR_DURATION = 118,
    P3_WRETCH_RECORD_ID = 3,
    P3_WRETCH_WINDOW_CENTER = 7 * 60 + 9,
    P3_WRETCH_WINDOW_HALF = 5.0,
    BOSS_SCAN_MAX = 8,
}

---@alias UlatekWretchAoeEntryState "predicted"|"confirmed"|"unobserved"
---@alias UlatekWretchAoeEventType "predicted"|"confirmed"|"finished"|"cancelled"|"expired"

---@class UlatekWretchAoeEntrySnapshot
---@field recordId integer
---@field castIndex integer
---@field state UlatekWretchAoeEntryState
---@field startTime number  Confirmed cast start when confirmed, otherwise predictedStart.
---@field predictedStart number
---@field castStart number|nil
---@field castDuration number
---@field estimatedLand number
---@field window number

---@class UlatekWretchAoeEventMeta
---@field reason string|nil
---@field delta number|nil
---@field now number

---@alias UlatekWretchAoeListener fun(eventType: UlatekWretchAoeEventType, entry: UlatekWretchAoeEntrySnapshot, meta: UlatekWretchAoeEventMeta)

---@class UlatekWretchAoeRecord
---@field id integer
---@field status "pending"|"alive"|"dead"
---@field castCount integer
---@field entries UlatekWretchAoeEntry[]

---@class UlatekWretchAoeEntry
---@field recordId integer
---@field castIndex integer
---@field predictedStart number
---@field window number
---@field castDuration number
---@field state UlatekWretchAoeEntryState
---@field castStart number|nil

---@alias UlatekWretchAoePhase "P1"|"P2_WAIT"|"P3"|"STOPPED"

---@class UlatekWretchAoeMachine
---@field OnTimelineEventAdded fun(self: UlatekWretchAoeMachine, eventInfo: table|nil, now: number|nil)
---@field OnEngageUnit fun(self: UlatekWretchAoeMachine, now: number|nil)
---@field OnSpellcastStart fun(self: UlatekWretchAoeMachine, unitToken: any, now: number|nil)
---@field Tick fun(self: UlatekWretchAoeMachine, now: number|nil)
---@field GetActiveEntries fun(self: UlatekWretchAoeMachine): UlatekWretchAoeEntrySnapshot[]
---@field OnEvent fun(self: UlatekWretchAoeMachine, callback: UlatekWretchAoeListener): fun()
---@field GetPhase fun(self: UlatekWretchAoeMachine): UlatekWretchAoePhase
---@field IsStopped fun(self: UlatekWretchAoeMachine): boolean
---@field GetN92 fun(self: UlatekWretchAoeMachine): integer
---@field GetAliveCapTriggerCount fun(self: UlatekWretchAoeMachine): integer
---@field GetUnmatchedCastCount fun(self: UlatekWretchAoeMachine): integer
---@field Stop fun(self: UlatekWretchAoeMachine)

local WretchAoe = {
    CONFIG = CONFIG,
    EVENTS = {
        PREDICTED = EVENT_PREDICTED,
        CONFIRMED = EVENT_CONFIRMED,
        FINISHED = EVENT_FINISHED,
        CANCELLED = EVENT_CANCELLED,
        EXPIRED = EVENT_EXPIRED,
    },
}
Internals.WretchAoe = WretchAoe

---@type UlatekWretchAoeMachine|nil
local activeMachine = nil
---@type { callback: UlatekWretchAoeListener, active: boolean }[]
local globalListeners = {}

---@param entry UlatekWretchAoeEntry
---@return UlatekWretchAoeEntrySnapshot
local function SnapshotEntry(entry)
    local startTime = entry.state == ENTRY_CONFIRMED and entry.castStart or entry.predictedStart
    return {
        recordId = entry.recordId,
        castIndex = entry.castIndex,
        state = entry.state,
        startTime = startTime,
        predictedStart = entry.predictedStart,
        castStart = entry.castStart,
        castDuration = entry.castDuration,
        estimatedLand = startTime + entry.castDuration,
        window = entry.window,
    }
end

---@param unitToken any
---@param bossScanMax integer
---@return boolean
local function IsTrackedBossToken(unitToken, bossScanMax)
    if Secrets.IsSecret(unitToken) or type(unitToken) ~= "string" then
        return false
    end
    local indexText = unitToken:match("^boss(%d+)$")
    if not indexText then
        return false
    end
    local index = tonumber(indexText)
    return index ~= nil and index >= 1 and index <= bossScanMax
end

---@param bossScanMax integer
---@param level integer
---@param unitExists fun(unit: string): boolean
---@param unitGetLevel fun(unit: string): number|nil
---@return integer
local function ScanLevelCount(bossScanMax, level, unitExists, unitGetLevel)
    local count = 0
    for index = 1, bossScanMax do
        local token = BOSS_TOKENS[index] or ("boss" .. index)
        if unitExists(token) and unitGetLevel(token) == level then
            count = count + 1
        end
    end
    return count
end

---@param eventInfo any
---@return number|nil
local function ReadTimelineDuration(eventInfo)
    if Secrets.IsSecret(eventInfo) or type(eventInfo) ~= "table" then
        return nil
    end
    local source = eventInfo.source
    if source ~= nil then
        if Secrets.IsSecret(source) or source ~= EncounterTimeline.EVENT_SOURCE_ENCOUNTER then
            return nil
        end
    end
    local duration = eventInfo.duration
    if Secrets.IsSecret(duration) or type(duration) ~= "number" then
        return nil
    end
    return duration
end

---@param listeners { callback: UlatekWretchAoeListener, active: boolean }[]
---@param eventType UlatekWretchAoeEventType
---@param snapshot UlatekWretchAoeEntrySnapshot
---@param meta UlatekWretchAoeEventMeta
local function DispatchListeners(listeners, eventType, snapshot, meta)
    local count = #listeners
    if count == 0 then
        return
    end
    local copy = {}
    for index = 1, count do
        copy[index] = listeners[index]
    end
    for index = 1, count do
        local item = copy[index]
        if item.active then
            item.callback(eventType, snapshot, meta)
        end
    end
end

---@param list { callback: UlatekWretchAoeListener, active: boolean }[]
---@param callback UlatekWretchAoeListener
---@return fun()
local function AddListener(list, callback)
    assert(type(callback) == "function", "WretchAoe listener must be a function")
    local item = { callback = callback, active = true }
    list[#list + 1] = item
    return function()
        if not item.active then
            return
        end
        item.active = false
        for index = 1, #list do
            if list[index] == item then
                table.remove(list, index)
                break
            end
        end
    end
end

---@class UlatekWretchAoeOptions
---@field startTime number|nil
---@field config UlatekWretchAoeConfig|nil
---@field getTime (fun(): number)|nil
---@field unitExists (fun(unit: string): boolean)|nil
---@field unitGetLevel (fun(unit: string): number|nil)|nil
---@field onPhase2 fun()|nil

---Creates an isolated Phase 1 Wretch AoE prediction state machine.
---@param options UlatekWretchAoeOptions|nil
---@return UlatekWretchAoeMachine
function WretchAoe.New(options)
    options = options or {}
    local cfg = options.config or CONFIG
    local getTime = options.getTime or Timer.GetTime
    local unitExists = options.unitExists or Unit.Exists
    local unitGetLevel = options.unitGetLevel or Unit.GetLevel
    local onPhase2 = options.onPhase2

    local startTime = options.startTime ~= nil and options.startTime or getTime()
    ---@type UlatekWretchAoeRecord[]
    local records = {}
    ---@type UlatekWretchAoeRecord|nil
    local p3WretchRecord = nil
    ---@type UlatekWretchAoeEntry|nil
    local p3SuspendedEntry = nil
    local n92 = 0
    local hasR1Bar = false
    ---@type UlatekWretchAoePhase
    local phase = PHASE_P1
    local aliveCapTriggers = 0
    local unmatchedCasts = 0
    ---@type { callback: UlatekWretchAoeListener, active: boolean }[]
    local listeners = {}

    ---@param eventType UlatekWretchAoeEventType
    ---@param entry UlatekWretchAoeEntry
    ---@param meta UlatekWretchAoeEventMeta
    local function Emit(eventType, entry, meta)
        DispatchListeners(listeners, eventType, SnapshotEntry(entry), meta)
    end

    ---@param record UlatekWretchAoeRecord
    ---@param predictedStart number
    ---@param window number
    ---@param castDuration number
    ---@param now number
    ---@return UlatekWretchAoeEntry
    local function AddPredictedEntry(record, predictedStart, window, castDuration, now)
        record.castCount = record.castCount + 1
        ---@type UlatekWretchAoeEntry
        local entry = {
            recordId = record.id,
            castIndex = record.castCount,
            predictedStart = predictedStart,
            window = window,
            castDuration = castDuration,
            state = ENTRY_PREDICTED,
            castStart = nil,
        }
        record.entries[#record.entries + 1] = entry
        Emit(EVENT_PREDICTED, entry, { now = now })
        return entry
    end

    ---@param status "pending"|"alive"
    ---@param spawnBase number
    ---@param now number
    ---@param windowOverride number|nil
    ---@param explicitId integer|nil
    ---@return UlatekWretchAoeRecord
    local function CreateRecord(status, spawnBase, now, windowOverride, explicitId)
        local id = explicitId or (#records + 1)
        ---@type UlatekWretchAoeRecord
        local record = {
            id = id,
            status = status,
            castCount = 0,
            entries = {},
        }
        records[#records + 1] = record
        local isFirst = id == 1
        local offset = isFirst and cfg.R1_FIRST_OFFSET or cfg.R2_FIRST_OFFSET
        local window = windowOverride or (isFirst and cfg.R1_FIRST_WINDOW or cfg.R2_FIRST_WINDOW)
        AddPredictedEntry(record, spawnBase + offset, window, cfg.CAST_FIRST, now)
        return record
    end

    ---@param status "pending"|"alive"
    ---@return UlatekWretchAoeRecord|nil
    local function FindOldestByStatus(status)
        for index = 1, #records do
            local record = records[index]
            if record.status == status then
                return record
            end
        end
        return nil
    end

    ---@return integer
    local function CountAlive()
        local count = 0
        for index = 1, #records do
            if records[index].status == STATUS_ALIVE then
                count = count + 1
            end
        end
        return count
    end

    ---@param record UlatekWretchAoeRecord
    ---@param now number
    ---@param vanishReason string
    local function KillRecord(record, now, vanishReason)
        record.status = STATUS_DEAD
        local kept = {}
        local existing = record.entries
        record.entries = kept
        for index = 1, #existing do
            local entry = existing[index]
            if entry.state == ENTRY_CONFIRMED then
                local landAt = entry.castStart + entry.castDuration
                if now < landAt then
                    Emit(EVENT_CANCELLED, entry, { reason = "died_casting", now = now })
                else
                    Emit(EVENT_FINISHED, entry, { now = now })
                end
            elseif entry.state == ENTRY_PREDICTED then
                if entry.predictedStart - now <= cfg.KEEP_IF_VANISH_WITHIN then
                    entry.state = ENTRY_UNOBSERVED
                    kept[#kept + 1] = entry
                else
                    Emit(EVENT_CANCELLED, entry, { reason = vanishReason, now = now })
                end
            else
                kept[#kept + 1] = entry
            end
        end
    end

    ---@param now number
    local function EnforceAliveCap(now)
        while CountAlive() > n92 do
            local oldest = FindOldestByStatus(STATUS_ALIVE)
            if not oldest then
                break
            end
            aliveCapTriggers = aliveCapTriggers + 1
            KillRecord(oldest, now, "alive_cap")
        end
    end

    ---@type UlatekWretchAoeMachine
    local machine = {}

    function machine:OnTimelineEventAdded(eventInfo, now)
        if phase ~= PHASE_P1 then
            return
        end
        local duration = ReadTimelineDuration(eventInfo)
        if not duration then
            return
        end
        local currentTime = now ~= nil and now or getTime()
        if duration == cfg.R1_BAR_DURATION and (currentTime - startTime) <= cfg.R1_BAR_WINDOW then
            if not hasR1Bar then
                hasR1Bar = true
                CreateRecord(STATUS_PENDING, currentTime + cfg.R1_BAR_DURATION, currentTime, nil)
            end
            return
        end
        if duration == cfg.ADD_BAR_DURATION then
            CreateRecord(STATUS_PENDING, currentTime + cfg.ADD_BAR_DURATION, currentTime, nil)
            return
        end
        if duration == cfg.P2_BAR_DURATION then
            phase = PHASE_P2_WAIT
            local toCancel = {}
            for recordIndex = 1, #records do
                local record = records[recordIndex]
                record.status = STATUS_DEAD
                local entries = record.entries
                for entryIndex = 1, #entries do
                    toCancel[#toCancel + 1] = entries[entryIndex]
                end
                record.entries = {}
            end
            for index = 1, #toCancel do
                Emit(EVENT_CANCELLED, toCancel[index], { reason = "phase2", now = currentTime })
            end
            if onPhase2 then
                onPhase2()
            end
        end
    end

    function machine:OnEngageUnit(now)
        if phase == PHASE_STOPPED then
            return
        end
        local currentTime = now ~= nil and now or getTime()
        local scanned = ScanLevelCount(cfg.BOSS_SCAN_MAX, cfg.LEVEL, unitExists, unitGetLevel)
        if phase == PHASE_P2_WAIT then
            local elapsed = currentTime - startTime
            local windowStart = cfg.P3_WRETCH_WINDOW_CENTER - cfg.P3_WRETCH_WINDOW_HALF
            local windowEnd = cfg.P3_WRETCH_WINDOW_CENTER + cfg.P3_WRETCH_WINDOW_HALF
            if elapsed >= windowStart and elapsed <= windowEnd and scanned > n92 then
                phase = PHASE_P3
                p3SuspendedEntry = nil
                p3WretchRecord = CreateRecord(
                    STATUS_ALIVE,
                    currentTime - cfg.FALLBACK_ENGAGE_DELAY,
                    currentTime,
                    cfg.FALLBACK_WINDOW,
                    cfg.P3_WRETCH_RECORD_ID
                )
            end
            n92 = scanned
            return
        end
        if phase == PHASE_P3 then
            -- Post-window level-92 bossN spawns are other adds, not Wretch 3.
            -- Only mark Wretch 3 dead when no level-92 boss units remain so another add dying cannot falsely cancel it.
            -- During platform destruction Wretch 3 can briefly leave bossN frames and re-engage before its first cast;
            -- suspend and restore its initial prediction if a level-92 bossN returns before that cast window expires.
            if scanned == 0 and n92 > 0 then
                if p3WretchRecord and p3WretchRecord.status == STATUS_ALIVE then
                    local firstEntry = p3WretchRecord.castCount == 1
                            and #p3WretchRecord.entries == 1
                            and p3WretchRecord.entries[1]
                        or nil
                    if
                        firstEntry
                        and firstEntry.state == ENTRY_PREDICTED
                        and firstEntry.predictedStart - currentTime > cfg.KEEP_IF_VANISH_WITHIN
                    then
                        p3SuspendedEntry = firstEntry
                    end
                    KillRecord(p3WretchRecord, currentTime, "vanished")
                end
            elseif scanned > 0 and p3WretchRecord and p3WretchRecord.status == STATUS_DEAD and p3SuspendedEntry then
                local suspended = p3SuspendedEntry
                p3SuspendedEntry = nil
                if currentTime <= suspended.predictedStart + cfg.EXPIRE_GRACE then
                    p3WretchRecord.status = STATUS_ALIVE
                    p3WretchRecord.entries[#p3WretchRecord.entries + 1] = suspended
                    Emit(EVENT_PREDICTED, suspended, { now = currentTime })
                end
            end
            n92 = scanned
            return
        end
        if scanned > n92 then
            local added = scanned - n92
            for _ = 1, added do
                local pending = FindOldestByStatus(STATUS_PENDING)
                if pending then
                    pending.status = STATUS_ALIVE
                else
                    CreateRecord(
                        STATUS_ALIVE,
                        currentTime - cfg.FALLBACK_ENGAGE_DELAY,
                        currentTime,
                        cfg.FALLBACK_WINDOW
                    )
                end
            end
        elseif scanned < n92 then
            local removed = n92 - scanned
            for _ = 1, removed do
                local alive = FindOldestByStatus(STATUS_ALIVE)
                if alive then
                    KillRecord(alive, currentTime, "vanished")
                end
            end
        end
        n92 = scanned
        EnforceAliveCap(currentTime)
    end

    function machine:OnSpellcastStart(unitToken, now)
        if phase ~= PHASE_P1 and phase ~= PHASE_P3 then
            return
        end
        if not IsTrackedBossToken(unitToken, cfg.BOSS_SCAN_MAX) then
            return
        end
        if not unitExists(unitToken) or unitGetLevel(unitToken) ~= cfg.LEVEL then
            return
        end
        local currentTime = now ~= nil and now or getTime()

        ---@type UlatekWretchAoeRecord|nil
        local bestRecord = nil
        ---@type UlatekWretchAoeEntry|nil
        local bestEntry = nil
        local bestAbsDelta = nil

        for recordIndex = 1, #records do
            local record = records[recordIndex]
            if record.status ~= STATUS_DEAD then
                local entries = record.entries
                for entryIndex = 1, #entries do
                    local entry = entries[entryIndex]
                    if entry.state == ENTRY_PREDICTED then
                        local absDelta = math.abs(currentTime - entry.predictedStart)
                        if absDelta <= cfg.MATCH_TOLERANCE and (bestAbsDelta == nil or absDelta < bestAbsDelta) then
                            bestAbsDelta = absDelta
                            bestRecord = record
                            bestEntry = entry
                        end
                    end
                end
            end
        end

        if not bestEntry or not bestRecord then
            unmatchedCasts = unmatchedCasts + 1
            return
        end

        local delta = currentTime - bestEntry.predictedStart
        bestEntry.state = ENTRY_CONFIRMED
        bestEntry.castStart = currentTime
        if bestRecord.status == STATUS_PENDING then
            bestRecord.status = STATUS_ALIVE
        end
        Emit(EVENT_CONFIRMED, bestEntry, { delta = delta, now = currentTime })
        AddPredictedEntry(
            bestRecord,
            currentTime + cfg.REPEAT_INTERVAL,
            cfg.REPEAT_WINDOW,
            cfg.CAST_REPEAT,
            currentTime
        )
        if phase == PHASE_P1 then
            EnforceAliveCap(currentTime)
        end
    end

    function machine:Tick(now)
        if phase ~= PHASE_P1 and phase ~= PHASE_P3 then
            return
        end
        local currentTime = now ~= nil and now or getTime()
        for recordIndex = 1, #records do
            local record = records[recordIndex]
            local existing = record.entries
            if #existing > 0 then
                local kept = {}
                local finished = {}
                local expired = {}
                for entryIndex = 1, #existing do
                    local entry = existing[entryIndex]
                    if entry.state == ENTRY_CONFIRMED then
                        if currentTime >= entry.castStart + entry.castDuration then
                            finished[#finished + 1] = entry
                        else
                            kept[#kept + 1] = entry
                        end
                    elseif entry.state == ENTRY_UNOBSERVED then
                        if currentTime >= entry.predictedStart + entry.castDuration then
                            finished[#finished + 1] = entry
                        else
                            kept[#kept + 1] = entry
                        end
                    elseif entry.state == ENTRY_PREDICTED then
                        if currentTime > entry.predictedStart + cfg.EXPIRE_GRACE then
                            expired[#expired + 1] = entry
                        else
                            kept[#kept + 1] = entry
                        end
                    else
                        kept[#kept + 1] = entry
                    end
                end
                record.entries = kept
                for index = 1, #finished do
                    Emit(EVENT_FINISHED, finished[index], { now = currentTime })
                end
                for index = 1, #expired do
                    Emit(EVENT_EXPIRED, expired[index], { now = currentTime })
                end
            end
        end
    end

    function machine:GetActiveEntries()
        local result = {}
        for recordIndex = 1, #records do
            local entries = records[recordIndex].entries
            for entryIndex = 1, #entries do
                result[#result + 1] = SnapshotEntry(entries[entryIndex])
            end
        end
        return result
    end

    function machine:OnEvent(callback)
        return AddListener(listeners, callback)
    end

    function machine:GetPhase()
        return phase
    end

    function machine:IsStopped()
        return phase == PHASE_STOPPED or phase == PHASE_P2_WAIT
    end

    function machine:GetN92()
        return n92
    end

    function machine:GetAliveCapTriggerCount()
        return aliveCapTriggers
    end

    function machine:GetUnmatchedCastCount()
        return unmatchedCasts
    end

    function machine:Stop()
        phase = PHASE_STOPPED
        records = {}
        p3WretchRecord = nil
        p3SuspendedEntry = nil
        n92 = 0
        hasR1Bar = false
    end

    return machine
end

---Subscribes to state change events from the active pull's Wretch AoE tracker.
---@param callback UlatekWretchAoeListener
---@return fun()  Unsubscribe.
function WretchAoe.OnEvent(callback)
    return AddListener(globalListeners, callback)
end

---Returns unfinished entries for the active pull, or an empty table when idle.
---@return UlatekWretchAoeEntrySnapshot[]
function WretchAoe.GetActiveEntries()
    if not activeMachine then
        return {}
    end
    return activeMachine:GetActiveEntries()
end

---Returns the active pull's state machine instance, or nil when idle.
---@return UlatekWretchAoeMachine|nil
function WretchAoe.GetActive()
    return activeMachine
end

---Starts Wretch AoE tracking for a live pull (Phase 1 via timeline + Phase 3 Wretch 3 via spawn window).
---@param pull EncounterPull
---@return UlatekWretchAoeMachine
function WretchAoe.Start(pull)
    local timelineScope = ResourceScope.New()
    local trackerScope = ResourceScope.New()
    local machine = WretchAoe.New({
        startTime = pull.startTime,
        onPhase2 = function()
            timelineScope:Dispose()
        end,
    })
    activeMachine = machine

    trackerScope:Add(machine:OnEvent(function(eventType, entry, meta)
        DispatchListeners(globalListeners, eventType, entry, meta)
    end))
    timelineScope:Subscribe(EncounterTimeline.OnAnyEventAdded, function(eventInfo)
        machine:OnTimelineEventAdded(eventInfo)
    end)
    trackerScope:Subscribe(Encounter.OnEngageUnit, function()
        machine:OnEngageUnit()
    end)
    trackerScope:Subscribe(Spell.OnCastStart, function(unitToken)
        machine:OnSpellcastStart(unitToken)
    end)
    trackerScope:Ticker(CONFIG.TICK_INTERVAL, function()
        machine:Tick()
    end)

    pull.scope:Add(function()
        timelineScope:Dispose()
        trackerScope:Dispose()
        machine:Stop()
        if activeMachine == machine then
            activeMachine = nil
        end
    end)

    return machine
end
