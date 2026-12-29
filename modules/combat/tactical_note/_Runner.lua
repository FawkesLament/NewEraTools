-- Tactical Note callout runner: schedules live encounter and simulation test alerts onto CalloutManager.
local _, ns = ...
local CalloutManager = ns.CalloutManager
local EncounterPhases = ns.EncounterPhases
local PhaseMachine = ns.PhaseMachine
local ResourceScope = ns.ResourceScope
local Encounter = ns.Api.Encounter
local Group = ns.Api.Group
local Player = ns.Api.Player
local Timer = ns.Api.Timer

local TacticalNote = ns.Modules.Get("TacticalNote")
local Internals = ns.Modules.Internals("TacticalNote")
local Parser = Internals.Parser

local Runner = {}
Internals.Runner = Runner

local CALLOUT_SOURCE = "TacticalNote"
-- Higher than default (0) so raid-assigned tactical notes take TTS priority over generic boss alerts.
local CALLOUT_PRIORITY = 10

Runner.CALLOUT_SOURCE = CALLOUT_SOURCE
Runner.CALLOUT_PRIORITY = CALLOUT_PRIORITY

local callouts = CalloutManager.NewChannel(CALLOUT_SOURCE)

---@class TacticalNoteTestState
---@field active boolean
---@field encounterID integer|nil
---@field noteID string|nil
---@field currentPhase string|nil

---@class TacticalNoteSession
---@field isTest boolean
---@field encounterID integer
---@field difficultyID integer
---@field noteID string|nil
---@field pull EncounterPull
---@field machine PhaseMachine

---@class TacticalNoteCompiledCache
---@field encounterID integer
---@field defaultLeadTime number
---@field playerSignature string
---@field raidId string|nil
---@field raidText string|nil
---@field personalId string|nil
---@field personalText string|nil
---@field groups { prefix: string, events: TacticalNoteAlertEvent[] }[]
---@field totalEvents integer
---@field dirty boolean

local enabled = false
---@type TacticalNoteSession|nil
local activeSession = nil
---@type TacticalNoteCompiledCache|nil
local precompiled = nil
---@type { callback: fun(state: TacticalNoteTestState), active: boolean }[]
local testListeners = {}

local SessionPullMethods = {}

---@return number
function SessionPullMethods:GetElapsed()
    return (Timer.GetTime() - self.startTime) * self.rate
end

---@param pullElapsed number
---@return number
function SessionPullMethods:ToWallTime(pullElapsed)
    return self.startTime + pullElapsed / self.rate
end

---@param pullDelay number
---@return number
function SessionPullMethods:ToRealDelay(pullDelay)
    return pullDelay / self.rate
end

---@param pullElapsed number
---@param callback fun()
function SessionPullMethods:At(pullElapsed, callback)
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

---@param encounterID integer
---@param difficultyID integer
---@param isTest boolean
---@return EncounterPull
local function NewSessionPull(encounterID, difficultyID, isTest)
    return setmetatable({
        encounterID = encounterID,
        difficultyID = difficultyID,
        isTest = isTest,
        rate = 1,
        startTime = Timer.GetTime(),
        scope = ResourceScope.New(),
    }, { __index = SessionPullMethods })
end

---@return TacticalNoteTestState
function Runner.GetTestState()
    if activeSession and activeSession.isTest then
        return {
            active = true,
            encounterID = activeSession.encounterID,
            noteID = activeSession.noteID,
            currentPhase = activeSession.machine:GetPhase(),
        }
    end
    return {
        active = false,
        encounterID = nil,
        noteID = nil,
        currentPhase = nil,
    }
end

local function NotifyTestStateChanged()
    local state = Runner.GetTestState()
    local snapshot = {}
    for index = 1, #testListeners do
        snapshot[index] = testListeners[index]
    end
    for index = 1, #snapshot do
        local listener = snapshot[index]
        if listener.active then
            listener.callback(state)
        end
    end
end

local function DisposeActiveSession()
    local session = activeSession
    if not session then
        return
    end
    activeSession = nil
    session.pull.scope:Dispose()
    if session.isTest then
        NotifyTestStateChanged()
    end
end

---@param key string
---@param tag string|nil
---@param text string
---@param expiresAt number
---@param voiceCountdown 3|4|5|nil
local function ShowAlert(key, tag, text, expiresAt, voiceCountdown)
    if expiresAt <= Timer.GetTime() then
        return
    end
    callouts:Show({
        key = key,
        tag = tag,
        text = text,
        expiresAt = expiresAt,
        appendTimer = true,
        priority = CALLOUT_PRIORITY,
        voiceCountdown = voiceCountdown,
    })
end

---@param pull EncounterPull
---@param machine PhaseMachine
---@param groups { prefix: string, events: TacticalNoteAlertEvent[] }[]
local function ScheduleEventGroups(pull, machine, groups)
    ---@type table<string, { prefix: string, index: integer, event: TacticalNoteAlertEvent }[]>
    local byPhase = {}
    local phaseOrder = {}

    for _, group in ipairs(groups) do
        local prefix = group.prefix
        for index, event in ipairs(group.events) do
            if event.phaseId == nil then
                local slotKey = prefix .. ":" .. tostring(index)
                local triggerAt = math.max(0, event.seconds - event.leadSeconds)
                pull:At(triggerAt, function()
                    ShowAlert(slotKey, nil, event.text, pull:ToWallTime(event.seconds), event.voiceCountdown)
                end)
            else
                local bucket = byPhase[event.phaseId]
                if not bucket then
                    bucket = {}
                    byPhase[event.phaseId] = bucket
                    phaseOrder[#phaseOrder + 1] = event.phaseId
                end
                bucket[#bucket + 1] = {
                    prefix = prefix,
                    index = index,
                    event = event,
                }
            end
        end
    end

    local enterSeq = 0
    for _, phaseId in ipairs(phaseOrder) do
        local bucket = byPhase[phaseId]
        machine:OnEnter(phaseId, function(phase)
            enterSeq = enterSeq + 1
            local seq = enterSeq
            local phaseTag = "phase:" .. phaseId .. ":" .. tostring(seq)
            local boundPhaseCleanup = false

            for _, item in ipairs(bucket) do
                local event = item.event
                local slotKey = item.prefix .. ":" .. tostring(item.index) .. ":" .. tostring(seq)
                local triggerAt = math.max(0, event.seconds - event.leadSeconds)

                if event.persistPhase then
                    local expiresAt = phase:ToWallTime(event.seconds)
                    local delay = math.max(0, phase:ToRealDelay(triggerAt - phase:GetElapsed()))
                    if delay <= 0 then
                        ShowAlert(slotKey, nil, event.text, expiresAt, event.voiceCountdown)
                    else
                        pull.scope:After(delay, function()
                            ShowAlert(slotKey, nil, event.text, expiresAt, event.voiceCountdown)
                        end)
                    end
                else
                    if not boundPhaseCleanup then
                        boundPhaseCleanup = true
                        phase.scope:Add(function()
                            callouts:DismissTag(phaseTag)
                        end)
                    end
                    phase:At(triggerAt, function()
                        ShowAlert(slotKey, phaseTag, event.text, phase:ToWallTime(event.seconds), event.voiceCountdown)
                    end)
                end
            end
        end, { immediate = true })
    end
end

---@param playerCtx TacticalNotePlayerContext
---@return string
local function PlayerContextSignature(playerCtx)
    return table.concat({
        playerCtx.fullNameLower or "",
        playerCtx.role or "",
        tostring(playerCtx.specializationId or 0),
        playerCtx.classFile or "",
        tostring(playerCtx.subgroup or 0),
    }, "\0")
end

---@param encounterID integer
---@param raid TacticalNoteEntry|nil
---@param personal TacticalNoteEntry|nil
---@param playerCtx TacticalNotePlayerContext|nil
---@return TacticalNoteCompiledCache
local function CompileEntries(encounterID, raid, personal, playerCtx)
    local ctx = playerCtx or Parser.BuildPlayerContext()
    local defaultLeadTime = TacticalNote:GetDefaultLeadTime()
    local groups = {}
    local totalEvents = 0

    local entries = {}
    if raid then
        entries[#entries + 1] = raid
    end
    if personal then
        entries[#entries + 1] = personal
    end

    for _, entry in ipairs(entries) do
        local events = Parser.ParseNote(entry.text, {
            encounterID = encounterID,
            defaultLeadTime = defaultLeadTime,
            playerContext = ctx,
        })
        if #events > 0 then
            groups[#groups + 1] = {
                prefix = entry.id,
                events = events,
            }
            totalEvents = totalEvents + #events
        end
    end

    return {
        encounterID = encounterID,
        defaultLeadTime = defaultLeadTime,
        playerSignature = PlayerContextSignature(ctx),
        raidId = raid and raid.id or nil,
        raidText = raid and raid.text or nil,
        personalId = personal and personal.id or nil,
        personalText = personal and personal.text or nil,
        groups = groups,
        totalEvents = totalEvents,
        dirty = false,
    }
end

---@param cache TacticalNoteCompiledCache|nil
---@param encounterID integer
---@param defaultLeadTime number
---@param raid TacticalNoteEntry|nil
---@param personal TacticalNoteEntry|nil
---@param playerSignature string|nil
---@return boolean
local function CacheMatches(cache, encounterID, defaultLeadTime, raid, personal, playerSignature)
    if not cache or cache.dirty then
        return false
    end
    if cache.encounterID ~= encounterID or cache.defaultLeadTime ~= defaultLeadTime then
        return false
    end
    if playerSignature ~= nil and cache.playerSignature ~= playerSignature then
        return false
    end
    local raidId = raid and raid.id or nil
    local raidText = raid and raid.text or nil
    if cache.raidId ~= raidId or cache.raidText ~= raidText then
        return false
    end
    local personalId = personal and personal.id or nil
    local personalText = personal and personal.text or nil
    if cache.personalId ~= personalId or cache.personalText ~= personalText then
        return false
    end
    return true
end

---@param ctx TacticalNoteActiveContext|nil
local function PrecompileContext(ctx)
    if not ctx or ctx.locked then
        return
    end
    if not ctx.encounterID or not TacticalNote:IsEnabled() or not TacticalNote:IsCalloutEnabled() then
        precompiled = nil
        return
    end

    local raid = ctx.raid
    local personal = ctx.personal and ctx.personal[1] or nil
    if not raid and not personal then
        precompiled = nil
        return
    end

    local playerCtx = Parser.BuildPlayerContext()
    local signature = PlayerContextSignature(playerCtx)
    local defaultLeadTime = TacticalNote:GetDefaultLeadTime()
    if CacheMatches(precompiled, ctx.encounterID, defaultLeadTime, raid, personal, signature) then
        return
    end

    precompiled = CompileEntries(ctx.encounterID, raid, personal, playerCtx)
end

---@param encounterID integer
---@param difficultyID integer|nil
local function StartLiveEncounter(encounterID, difficultyID)
    DisposeActiveSession()

    if not TacticalNote:IsEnabled() or not TacticalNote:IsCalloutEnabled() then
        return
    end

    local resolved = TacticalNote:ResolveActiveNotes(encounterID, difficultyID, Player.GetActivationContext())
    local raid = resolved.raid
    local personal = resolved.personal[1]
    if not raid and not personal then
        return
    end

    local compiled = precompiled
    if not CacheMatches(compiled, encounterID, TacticalNote:GetDefaultLeadTime(), raid, personal, nil) then
        compiled = CompileEntries(encounterID, raid, personal, nil)
        precompiled = compiled
    end
    if compiled.totalEvents == 0 then
        return
    end

    local pull = NewSessionPull(encounterID, difficultyID or 0, false)
    callouts:Bind(pull.scope)
    local machine = EncounterPhases.Start(pull)
    activeSession = {
        isTest = false,
        encounterID = encounterID,
        difficultyID = difficultyID or 0,
        noteID = nil,
        pull = pull,
        machine = machine,
    }
    ScheduleEventGroups(pull, machine, compiled.groups)
end

---Subscribes to encounter lifecycle, room preloading, and enable toggles once (called from `TacticalNote:OnEnable`).
function Runner.Enable()
    if enabled then
        return
    end
    enabled = true

    Encounter.OnStart(function(encounterID, _, difficultyID)
        StartLiveEncounter(encounterID, difficultyID)
    end)

    Encounter.OnEnd(function()
        if activeSession and not activeSession.isTest then
            DisposeActiveSession()
        end
        PrecompileContext(TacticalNote:GetActiveContext())
    end)

    TacticalNote:OnActiveContextChanged(function(ctx)
        PrecompileContext(ctx)
    end)

    TacticalNote:OnSettingsChanged(function()
        if activeSession and not activeSession.isTest then
            if not TacticalNote:IsEnabled() or not TacticalNote:IsCalloutEnabled() then
                DisposeActiveSession()
            end
        end
        local ctx = TacticalNote:GetActiveContext()
        if ctx.locked then
            if precompiled then
                precompiled.dirty = true
            end
        else
            PrecompileContext(ctx)
        end
    end)

    local function OnPlayerOrGroupChanged()
        local ctx = TacticalNote:GetActiveContext()
        if ctx.locked then
            if precompiled then
                precompiled.dirty = true
            end
        else
            PrecompileContext(ctx)
        end
    end

    Group.OnChanged(OnPlayerOrGroupChanged)
    Player.OnChanged(OnPlayerOrGroupChanged)

    PrecompileContext(TacticalNote:GetActiveContext())
end

---@class TacticalNoteTestOptions
---@field encounterID integer|nil
---@field noteID string|nil
---@field text string

---Starts a 1x simulation test session for a single note; returns false if a live encounter is active.
---@param opts TacticalNoteTestOptions
---@return boolean
function Runner.StartTest(opts)
    assert(type(opts) == "table", "Runner.StartTest requires options")
    if activeSession and not activeSession.isTest then
        return false
    end

    DisposeActiveSession()

    local encounterID = type(opts.encounterID) == "number" and opts.encounterID or TacticalNote.DEFAULT_ENCOUNTER_ID
    local pull = NewSessionPull(encounterID, 0, true)
    callouts:Bind(pull.scope)
    local initialPhase = EncounterPhases.GetInitialPhase(encounterID)
    local machine = PhaseMachine.New(pull, initialPhase)
    machine:OnChanged(function()
        NotifyTestStateChanged()
    end)

    activeSession = {
        isTest = true,
        encounterID = encounterID,
        difficultyID = 0,
        noteID = opts.noteID,
        pull = pull,
        machine = machine,
    }

    local events = Parser.ParseNote(opts.text, {
        encounterID = encounterID,
    })
    if #events > 0 then
        ScheduleEventGroups(pull, machine, {
            {
                prefix = opts.noteID or "test",
                events = events,
            },
        })
    end

    NotifyTestStateChanged()
    return true
end

---Stops the active simulation test session, if any.
function Runner.StopTest()
    if activeSession and activeSession.isTest then
        DisposeActiveSession()
    end
end

---Transitions the active simulation test session to `phaseId`.
---@param phaseId string
---@return boolean
function Runner.EnterTestPhase(phaseId)
    if not (activeSession and activeSession.isTest) then
        return false
    end
    local normalized = EncounterPhases.NormalizePhaseId(phaseId)
    if not normalized then
        return false
    end
    return activeSession.machine:Enter(normalized) ~= nil
end

---Returns true when a simulation test session is running.
---@return boolean
function Runner.IsTestActive()
    return activeSession ~= nil and activeSession.isTest == true
end

---Returns true when a live combat session is running.
---@return boolean
function Runner.IsLiveActive()
    return activeSession ~= nil and activeSession.isTest == false
end

---Subscribes to simulation test state transitions (start, stop, phase switch, live preemption).
---@param callback fun(state: TacticalNoteTestState)
---@return fun() unsubscribe
function Runner.OnTestStateChanged(callback)
    assert(type(callback) == "function", "Bad test listener")
    local entry = { callback = callback, active = true }
    testListeners[#testListeners + 1] = entry
    return function()
        if not entry.active then
            return
        end
        entry.active = false
        for index, candidate in ipairs(testListeners) do
            if candidate == entry then
                table.remove(testListeners, index)
                break
            end
        end
    end
end
