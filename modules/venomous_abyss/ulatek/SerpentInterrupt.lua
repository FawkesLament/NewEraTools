-- Tracks focused Feathered Serpent (Weakened Dreadscale) casts in Ulatek Phase 2 to alert interrupt order.
local _, ns = ...
local Internals = ns.Modules.Internals("Ulatek")
local ResourceScope = ns.ResourceScope
local Encounter = ns.Api.Encounter
local Instance = ns.Api.Instance
local Nameplate = ns.Api.Nameplate
local Secrets = ns.Api.Secrets
local Spell = ns.Api.Spell
local Timer = ns.Api.Timer
local Unit = ns.Api.Unit

local START = "START"
local INTERRUPTED = "INTERRUPTED"
local SUCCEEDED = "SUCCEEDED"
local STOP = "STOP"

local CLASS_ANGUISHED_CRY = "anguishedCry"
local CLASS_DESPERATE_THRASH = "desperateThrash"
local CLASS_FUZZY = "fuzzy"
-- Longest serpent cast is 3.0s; older activeCastStart timestamps are stale (e.g. off-screen mid-cast death).
local MAX_ACTIVE_CAST_AGE = 4.0

---@class UlatekSerpentInterruptConfig
---@field WINDOW_START number  Pull-elapsed seconds when Phase 2 serpent tracking activates.
---@field WINDOW_END number  Pull-elapsed seconds when Phase 2 serpent tracking deactivates.
---@field ANGUISHED_CRY_MIN_INTERVAL number  Min seconds between Anguished Cry casts; earlier casts are Desperate Thrash.
---@field DESPERATE_THRASH_MIN_INTERVAL number  Min seconds between Desperate Thrash casts; earlier casts are Anguished Cry.
---@field FIRST_THRASH_MAX_AFTER_CRY number  Max seconds after Cry #1 to guarantee Thrash #1 when no Thrash seen.
---@field CAST_DURATION number  Visual countdown duration in seconds for Anguished Cry alerts.
---@field BOSS_MIN integer  Lowest bossN index that can belong to a Feathered Serpent.
---@field BOSS_MAX integer  Highest bossN index that can belong to a Feathered Serpent.
---@field DEATH_PLATE_WINDOW number  Seconds after ENGAGE_UNIT within which plate removal marks a serpent dead.
local CONFIG = {
    WINDOW_START = 260,
    WINDOW_END = 360,
    HEROIC_WINDOW_START = 220,
    HEROIC_WINDOW_END = 300,
    ANGUISHED_CRY_MIN_INTERVAL = 14.8,
    DESPERATE_THRASH_MIN_INTERVAL = 17.8,
    FIRST_THRASH_MAX_AFTER_CRY = 16.2,
    CAST_DURATION = 2.5,
    BOSS_MIN = 2,
    BOSS_MAX = 5,
    DEATH_PLATE_WINDOW = 0.4,
}

---@type table<integer, { start: number, stop: number }>
local WINDOWS_BY_DIFFICULTY = {
    [Instance.DIFFICULTY_MYTHIC_RAID] = {
        start = CONFIG.WINDOW_START,
        stop = CONFIG.WINDOW_END,
    },
    [Instance.DIFFICULTY_HEROIC_RAID] = {
        start = CONFIG.HEROIC_WINDOW_START,
        stop = CONFIG.HEROIC_WINDOW_END,
    },
}

---@class UlatekSerpentRecord
---@field id integer
---@field kicks integer
---@field lastAnguishedCryStart number|nil
---@field lastDesperateThrashStart number|nil
---@field activeCastStart number|nil
---@field bossToken string|nil
---@field prevBossIndex integer|nil
---@field plateToken string|nil
---@field isFocus boolean
---@field dead boolean

---@class UlatekSerpentInterruptAlert
---@field kickNumber integer
---@field classification "anguishedCry"|"fuzzy"
---@field muteSpeech boolean
---@field notInterruptible any|nil
---@field duration number
---@field now number

---@class UlatekSerpentInterruptOptions
---@field startTime number|nil
---@field windowStart number|nil
---@field windowEnd number|nil
---@field config UlatekSerpentInterruptConfig|nil
---@field getTime (fun(): number)|nil
---@field getCastNotInterruptible (fun(unit: string): any|nil)|nil
---@field scheduleFlush (fun(fn: fun()))|nil
---@field onCastStart (fun(alert: UlatekSerpentInterruptAlert))|nil
---@field onCastEnd (fun(reason: string))|nil

---@class UlatekSerpentInterruptMachine
---@field OnCastStart fun(self: UlatekSerpentInterruptMachine, unitToken: any, now: number|nil, notInterruptible: any|nil)
---@field OnCastInterrupted fun(self: UlatekSerpentInterruptMachine, unitToken: any, interruptedBy: any, now: number|nil)
---@field OnCastSucceeded fun(self: UlatekSerpentInterruptMachine, unitToken: any, now: number|nil)
---@field OnCastStop fun(self: UlatekSerpentInterruptMachine, unitToken: any, now: number|nil)
---@field OnEngageUnit fun(self: UlatekSerpentInterruptMachine, now: number|nil)
---@field OnNameplateRemoved fun(self: UlatekSerpentInterruptMachine, unitToken: any, now: number|nil)
---@field OnFocusChanged fun(self: UlatekSerpentInterruptMachine)
---@field Flush fun(self: UlatekSerpentInterruptMachine)
---@field GetRecords fun(self: UlatekSerpentInterruptMachine): UlatekSerpentRecord[]
---@field GetFocusRecord fun(self: UlatekSerpentInterruptMachine): UlatekSerpentRecord|nil
---@field Stop fun(self: UlatekSerpentInterruptMachine)

local SerpentInterrupt = {
    CONFIG = CONFIG,
    CLASS = {
        ANGUISHED_CRY = CLASS_ANGUISHED_CRY,
        DESPERATE_THRASH = CLASS_DESPERATE_THRASH,
        FUZZY = CLASS_FUZZY,
    },
}
Internals.SerpentInterrupt = SerpentInterrupt

---Returns the Phase 2 serpent tracking window for `difficultyID`, or nil if unsupported.
---@param difficultyID integer|nil
---@return { start: number, stop: number }|nil
function SerpentInterrupt.GetWindow(difficultyID)
    return difficultyID and WINDOWS_BY_DIFFICULTY[difficultyID] or nil
end

---@param unitToken any
---@return integer|nil
local function ParseBossIndex(unitToken)
    if Secrets.IsSecret(unitToken) or type(unitToken) ~= "string" then
        return nil
    end
    local indexText = unitToken:match("^boss(%d+)$")
    return indexText and tonumber(indexText) or nil
end

---@param unitToken any
---@param cfg UlatekSerpentInterruptConfig
---@return boolean
local function IsSerpentBossToken(unitToken, cfg)
    local index = ParseBossIndex(unitToken)
    return index ~= nil and index >= cfg.BOSS_MIN and index <= cfg.BOSS_MAX
end

---@param unitToken any
---@return boolean
local function IsPlateToken(unitToken)
    if Secrets.IsSecret(unitToken) or type(unitToken) ~= "string" then
        return false
    end
    return Nameplate.IsUnitToken(unitToken)
end

---@param unitToken any
---@param cfg UlatekSerpentInterruptConfig
---@return "boss"|"plate"|"focus"|nil
local function ClassifyUnitToken(unitToken, cfg)
    if Secrets.IsSecret(unitToken) or type(unitToken) ~= "string" then
        return nil
    end
    if unitToken == "focus" then
        return "focus"
    end
    if IsSerpentBossToken(unitToken, cfg) then
        return "boss"
    end
    if IsPlateToken(unitToken) then
        return "plate"
    end
    return nil
end

---Creates an isolated Phase 2 Feathered Serpent interrupt tracking state machine.
---@param options UlatekSerpentInterruptOptions|nil
---@return UlatekSerpentInterruptMachine
function SerpentInterrupt.New(options)
    options = options or {}
    local cfg = options.config or CONFIG
    local getTime = options.getTime or Timer.GetTime
    local getCastNotInterruptible = options.getCastNotInterruptible or Spell.GetCastNotInterruptible
    local scheduleFlush = options.scheduleFlush
    local onCastStart = options.onCastStart
    local onCastEnd = options.onCastEnd

    local startTime = options.startTime ~= nil and options.startTime or getTime()
    local windowStart = options.windowStart ~= nil and options.windowStart or cfg.WINDOW_START
    local windowEnd = options.windowEnd ~= nil and options.windowEnd or cfg.WINDOW_END
    local stopped = false
    local alertActive = false
    local nextRecordId = 0
    ---@type number|nil
    local lastEngageAt = nil
    ---@type UlatekSerpentRecord[]
    local records = {}
    ---@type table|nil
    local batch = nil
    local flushScheduled = false

    ---@param now number
    ---@return boolean
    local function InWindow(now)
        local elapsed = now - startTime
        return elapsed >= windowStart and elapsed <= windowEnd
    end

    ---@param reason string
    local function DismissAlert(reason)
        if not alertActive then
            return
        end
        alertActive = false
        if onCastEnd then
            onCastEnd(reason)
        end
    end

    ---@return UlatekSerpentRecord
    local function CreateRecord()
        nextRecordId = nextRecordId + 1
        ---@type UlatekSerpentRecord
        local record = {
            id = nextRecordId,
            kicks = 0,
            lastAnguishedCryStart = nil,
            lastDesperateThrashStart = nil,
            activeCastStart = nil,
            bossToken = nil,
            prevBossIndex = nil,
            plateToken = nil,
            isFocus = false,
            dead = false,
        }
        records[#records + 1] = record
        return record
    end

    ---@param token string
    ---@return UlatekSerpentRecord|nil
    local function FindByPlate(token)
        for index = 1, #records do
            if records[index].plateToken == token then
                return records[index]
            end
        end
        return nil
    end

    ---@param token string
    ---@return UlatekSerpentRecord|nil
    local function FindByBoss(token)
        for index = 1, #records do
            if records[index].bossToken == token then
                return records[index]
            end
        end
        return nil
    end

    ---@return UlatekSerpentRecord|nil
    local function FindFocusRecord()
        for index = 1, #records do
            if records[index].isFocus then
                return records[index]
            end
        end
        return nil
    end

    ---@param record UlatekSerpentRecord
    ---@param token string|nil
    local function BindPlate(record, token)
        if not token then
            return
        end
        for index = 1, #records do
            if records[index] ~= record and records[index].plateToken == token then
                records[index].plateToken = nil
            end
        end
        record.plateToken = token
    end

    ---@param record UlatekSerpentRecord
    ---@param token string|nil
    ---@param allowRevive boolean|nil
    local function BindBoss(record, token, allowRevive)
        if not token then
            return
        end
        for index = 1, #records do
            if records[index] ~= record and records[index].bossToken == token then
                records[index].bossToken = nil
            end
        end
        record.bossToken = token
        record.prevBossIndex = ParseBossIndex(token) or record.prevBossIndex
        if allowRevive then
            record.dead = false
        end
    end

    ---@param group { kind: string, now: number, boss: string|nil, plate: string|nil, hasFocus: boolean, hasInterruptor: boolean, notInterruptible: any|nil }
    ---@return UlatekSerpentRecord|nil
    local function FindUnboundRecord(group)
        local incomingBossIndex = ParseBossIndex(group.boss)
        local preferCasting = group.kind == SUCCEEDED or group.kind == INTERRUPTED or group.kind == STOP
        ---@type UlatekSerpentRecord|nil
        local best = nil
        local bestCasting = false
        local bestDist = math.huge
        local bestShiftedUp = false

        for index = 1, #records do
            local record = records[index]
            local eligible = not record.dead
                and record.prevBossIndex ~= nil
                and record.bossToken == nil
                and (not group.plate or record.plateToken == nil)
                and (not record.isFocus or group.hasFocus)
            if eligible then
                local isCasting = preferCasting
                    and record.activeCastStart ~= nil
                    and (group.now - record.activeCastStart) <= MAX_ACTIVE_CAST_AGE
                local dist = incomingBossIndex and math.abs(record.prevBossIndex - incomingBossIndex) or 0
                local shiftedUp = incomingBossIndex ~= nil and record.prevBossIndex >= incomingBossIndex
                local better = best == nil
                    or (isCasting and not bestCasting)
                    or (
                        isCasting == bestCasting
                        and (dist < bestDist or (dist == bestDist and shiftedUp and not bestShiftedUp))
                    )
                if better then
                    best = record
                    bestCasting = isCasting
                    bestDist = dist
                    bestShiftedUp = shiftedUp
                end
            end
        end
        return best
    end

    ---@param record UlatekSerpentRecord
    local function BindFocus(record)
        for index = 1, #records do
            records[index].isFocus = records[index] == record
        end
    end

    ---@param record UlatekSerpentRecord
    ---@param now number
    ---@return "anguishedCry"|"desperateThrash"|"fuzzy"
    local function ClassifyCastStart(record, now)
        if record.kicks == 0 and record.lastAnguishedCryStart == nil then
            return CLASS_ANGUISHED_CRY
        end
        if
            record.lastDesperateThrashStart ~= nil
            and (now - record.lastDesperateThrashStart) < cfg.DESPERATE_THRASH_MIN_INTERVAL
        then
            return CLASS_ANGUISHED_CRY
        end
        if record.lastAnguishedCryStart ~= nil then
            local sinceCry = now - record.lastAnguishedCryStart
            if record.lastDesperateThrashStart == nil and sinceCry < cfg.FIRST_THRASH_MAX_AFTER_CRY then
                return CLASS_DESPERATE_THRASH
            end
            if sinceCry < cfg.ANGUISHED_CRY_MIN_INTERVAL then
                return CLASS_DESPERATE_THRASH
            end
        end
        return CLASS_FUZZY
    end

    ---@param group { kind: string, now: number, boss: string|nil, plate: string|nil, hasFocus: boolean, hasInterruptor: boolean, notInterruptible: any|nil }
    ---@return UlatekSerpentRecord|nil
    local function ResolveRecord(group)
        -- Match priority: plate (stable across bossN shifts) -> boss -> focus -> unbound survivor.
        local record = (group.plate and FindByPlate(group.plate))
            or (group.boss and FindByBoss(group.boss))
            or (group.hasFocus and FindFocusRecord())
            or ((group.boss or group.hasFocus) and FindUnboundRecord(group))
            or nil
        if not record then
            -- Only serpent boss tokens or focus may spawn a tracked record; ignore unrelated trash nameplates.
            if not group.boss and not group.hasFocus then
                return nil
            end
            record = CreateRecord()
        end
        local isDeathInterrupt = group.kind == INTERRUPTED and not group.hasInterruptor
        local allowBind = group.kind == START or (group.kind ~= STOP and not isDeathInterrupt and not record.dead)
        if allowBind then
            if group.plate then
                BindPlate(record, group.plate)
            end
            if group.boss then
                BindBoss(record, group.boss, group.kind == START)
            end
            if group.hasFocus then
                BindFocus(record)
            end
        end
        return record
    end

    ---@param group { kind: string, now: number, boss: string|nil, plate: string|nil, hasFocus: boolean, hasInterruptor: boolean, notInterruptible: any|nil }
    local function ApplyGroup(group)
        local record = ResolveRecord(group)
        if not record then
            if group.hasFocus and (group.kind == INTERRUPTED or group.kind == SUCCEEDED or group.kind == STOP) then
                DismissAlert(group.kind)
            end
            return
        end

        if group.kind == START then
            local classification = ClassifyCastStart(record, group.now)
            record.activeCastStart = group.now
            if group.hasFocus then
                if classification == CLASS_DESPERATE_THRASH then
                    DismissAlert("desperate_thrash")
                else
                    alertActive = true
                    if onCastStart then
                        onCastStart({
                            kickNumber = record.kicks + 1,
                            classification = classification,
                            muteSpeech = classification == CLASS_FUZZY,
                            notInterruptible = group.notInterruptible,
                            duration = cfg.CAST_DURATION,
                            now = group.now,
                        })
                    end
                end
            end
        elseif group.kind == INTERRUPTED then
            if group.hasInterruptor then
                record.kicks = record.kicks + 1
                record.lastAnguishedCryStart = record.activeCastStart or group.now
            else
                record.dead = true
                record.isFocus = false
            end
            record.activeCastStart = nil
            if group.hasFocus then
                DismissAlert("interrupted")
            end
        elseif group.kind == SUCCEEDED then
            if record.activeCastStart ~= nil then
                record.lastDesperateThrashStart = record.activeCastStart
            end
            record.activeCastStart = nil
            if group.hasFocus then
                DismissAlert("succeeded")
            end
        elseif group.kind == STOP then
            record.activeCastStart = nil
            if group.hasFocus then
                DismissAlert("stop")
            end
        end
    end

    ---Splits consecutive same-kind events into per-mob groups (each mob has at most one boss, one plate, one focus).
    ---@param events { kind: string, tokenKind: "boss"|"plate"|"focus", unit: string, now: number, hasInterruptor: boolean, notInterruptible: any|nil }[]
    local function ProcessEvents(events)
        local current = nil
        local function FlushCurrent()
            if current then
                ApplyGroup(current)
                current = nil
            end
        end

        for index = 1, #events do
            local ev = events[index]
            local conflicts = current == nil
                or current.kind ~= ev.kind
                or (ev.tokenKind == "boss" and current.boss ~= nil and current.boss ~= ev.unit)
                or (ev.tokenKind == "plate" and current.plate ~= nil and current.plate ~= ev.unit)
                or (ev.tokenKind == "focus" and current.hasFocus)
            if conflicts then
                FlushCurrent()
                current = {
                    kind = ev.kind,
                    now = ev.now,
                    boss = nil,
                    plate = nil,
                    hasFocus = false,
                    hasInterruptor = false,
                    notInterruptible = nil,
                }
            end
            if ev.tokenKind == "boss" then
                current.boss = ev.unit
            elseif ev.tokenKind == "plate" then
                current.plate = ev.unit
            elseif ev.tokenKind == "focus" then
                current.hasFocus = true
                if ev.notInterruptible ~= nil then
                    current.notInterruptible = ev.notInterruptible
                end
            end
            if ev.hasInterruptor then
                current.hasInterruptor = true
            end
        end
        FlushCurrent()
    end

    ---@type UlatekSerpentInterruptMachine
    local machine = {}

    function machine:Flush()
        local pending = batch
        if not pending then
            return
        end
        batch = nil
        if stopped then
            return
        end
        ProcessEvents(pending)
    end

    local function EnsureBatch()
        if batch then
            return batch
        end
        batch = {}
        if scheduleFlush and not flushScheduled then
            flushScheduled = true
            scheduleFlush(function()
                flushScheduled = false
                machine:Flush()
            end)
        end
        return batch
    end

    ---@param kind string
    ---@param unitToken any
    ---@param now number|nil
    ---@param hasInterruptor boolean
    ---@param notInterruptible any|nil
    local function Enqueue(kind, unitToken, now, hasInterruptor, notInterruptible)
        if stopped then
            return
        end
        local currentTime = now ~= nil and now or getTime()
        if not InWindow(currentTime) then
            if currentTime - startTime > windowEnd then
                DismissAlert("window_end")
            end
            return
        end
        local tokenKind = ClassifyUnitToken(unitToken, cfg)
        if not tokenKind then
            return
        end
        local list = EnsureBatch()
        list[#list + 1] = {
            kind = kind,
            tokenKind = tokenKind,
            unit = unitToken,
            now = currentTime,
            hasInterruptor = hasInterruptor == true,
            notInterruptible = notInterruptible,
        }
    end

    function machine:OnCastStart(unitToken, now, notInterruptible)
        local flag = notInterruptible
        if flag == nil and not Secrets.IsSecret(unitToken) and unitToken == "focus" then
            flag = getCastNotInterruptible("focus")
        end
        Enqueue(START, unitToken, now, false, flag)
    end

    function machine:OnCastInterrupted(unitToken, interruptedBy, now)
        Enqueue(INTERRUPTED, unitToken, now, interruptedBy ~= nil, nil)
    end

    function machine:OnCastSucceeded(unitToken, now)
        Enqueue(SUCCEEDED, unitToken, now, false, nil)
    end

    function machine:OnCastStop(unitToken, now)
        Enqueue(STOP, unitToken, now, false, nil)
    end

    function machine:OnEngageUnit(now)
        if stopped then
            return
        end
        local currentTime = now ~= nil and now or getTime()
        if not InWindow(currentTime) then
            return
        end
        -- Flush any prior same-frame events before clearing boss tokens, since boss2..5 indices may shift.
        machine:Flush()
        lastEngageAt = currentTime
        for index = 1, #records do
            local record = records[index]
            if record.bossToken ~= nil then
                record.prevBossIndex = ParseBossIndex(record.bossToken) or record.prevBossIndex
                record.bossToken = nil
            end
        end
    end

    function machine:OnNameplateRemoved(unitToken, now)
        if stopped or not IsPlateToken(unitToken) then
            return
        end
        machine:Flush()
        local currentTime = now ~= nil and now or getTime()
        local isDeathRemoval = lastEngageAt ~= nil and (currentTime - lastEngageAt) <= cfg.DEATH_PLATE_WINDOW
        for index = 1, #records do
            local record = records[index]
            if record.plateToken == unitToken then
                record.plateToken = nil
                if isDeathRemoval then
                    record.dead = true
                    record.isFocus = false
                end
            end
        end
    end

    function machine:OnFocusChanged()
        if stopped then
            return
        end
        machine:Flush()
        for index = 1, #records do
            records[index].isFocus = false
        end
        DismissAlert("focus_changed")
    end

    function machine:GetRecords()
        return records
    end

    function machine:GetFocusRecord()
        return FindFocusRecord()
    end

    function machine:Stop()
        stopped = true
        batch = nil
        flushScheduled = false
        DismissAlert("stopped")
        records = {}
    end

    return machine
end

---Starts Phase 2 Feathered Serpent interrupt tracking for a live pull.
---Subscribes only during the difficulty's Phase 2 window and disposes listeners once it ends.
---@param pull EncounterPull
---@param callbacks { onCastStart: fun(alert: UlatekSerpentInterruptAlert), onCastEnd: fun(reason: string) }
---@return UlatekSerpentInterruptMachine|nil
function SerpentInterrupt.Start(pull, callbacks)
    local window = SerpentInterrupt.GetWindow(pull.difficultyID)
    if not window then
        return nil
    end
    local scope = ResourceScope.New()
    local machine = SerpentInterrupt.New({
        startTime = pull.startTime,
        windowStart = window.start,
        windowEnd = window.stop,
        scheduleFlush = function(fn)
            scope:After(0, fn)
        end,
        onCastStart = callbacks.onCastStart,
        onCastEnd = callbacks.onCastEnd,
    })

    local active = false
    local function Activate()
        if active then
            return
        end
        active = true
        scope:Subscribe(Spell.OnCastStart, function(unitToken)
            machine:OnCastStart(unitToken)
        end)
        scope:Subscribe(Spell.OnCastInterrupted, function(unitToken, _, _, interruptedBy)
            machine:OnCastInterrupted(unitToken, interruptedBy)
        end)
        scope:Subscribe(Spell.OnCastSucceeded, function(unitToken)
            machine:OnCastSucceeded(unitToken)
        end)
        scope:Subscribe(Spell.OnCastStop, function(unitToken)
            machine:OnCastStop(unitToken)
        end)
        scope:Subscribe(Encounter.OnEngageUnit, function()
            machine:OnEngageUnit()
        end)
        scope:Subscribe(Nameplate.OnRemoved, function(unitToken)
            machine:OnNameplateRemoved(unitToken)
        end)
        scope:Subscribe(Unit.OnFocusChanged, function()
            machine:OnFocusChanged()
        end)
    end

    local function Deactivate()
        active = false
        scope:Dispose()
        machine:Stop()
    end

    pull:At(window.start, Activate)
    pull:At(window.stop, Deactivate)
    pull.scope:Add(Deactivate)

    return machine
end
