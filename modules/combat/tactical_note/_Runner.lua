-- Tactical Note runtime runner: manages live encounter and test sessions for CalloutManager and scrolling preview.
local _, ns = ...
local L = ns.L
local CalloutManager = ns.CalloutManager
local EncounterPhases = ns.EncounterPhases
local PhaseMachine = ns.PhaseMachine
local ResourceScope = ns.ResourceScope
local Util = ns.Util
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

Runner.CALLOUT_SOURCE = CALLOUT_SOURCE

local callouts = CalloutManager.NewChannel(CALLOUT_SOURCE)

---@class TacticalNoteTestState
---@field active boolean
---@field encounterID integer|nil
---@field noteID string|nil
---@field currentPhase string|nil

---@class TacticalNoteRunnerSessionInfo
---@field mode "live"|"test"
---@field encounterID integer
---@field difficultyID integer
---@field noteID string|nil
---@field pull EncounterPull
---@field machine PhaseMachine
---@field groups TacticalNotePreviewGroup[]

---@class TacticalNoteSession
---@field isTest boolean
---@field encounterID integer
---@field difficultyID integer
---@field noteID string|nil
---@field pull EncounterPull
---@field machine PhaseMachine
---@field groups TacticalNotePreviewGroup[]
---@field calloutScope ResourceScope|nil

---@class TacticalNotePrecompiledInfo
---@field encounterID integer
---@field groups TacticalNotePreviewGroup[]

---@class TacticalNoteCompiledCache
---@field encounterID integer
---@field defaultLeadTime number
---@field playerSignature string
---@field raidId string|nil
---@field raidText string|nil
---@field personalId string|nil
---@field personalText string|nil
---@field groups TacticalNotePreviewGroup[]
---@field totalEvents integer
---@field dirty boolean

local enabled = false
---@type TacticalNoteSession|nil
local activeSession = nil
---@type TacticalNoteCompiledCache|nil
local precompiled = nil
---@type { callback: fun(state: TacticalNoteTestState), active: boolean }[]
local testListeners = {}
---@type { callback: fun(info: TacticalNoteRunnerSessionInfo), active: boolean }[]
local sessionStartedListeners = {}
---@type { callback: fun(), active: boolean }[]
local sessionEndedListeners = {}
---@type { callback: fun(), active: boolean }[]
local precompiledListeners = {}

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

---@return boolean
local function HasAnyOutputEnabled()
    return TacticalNote:IsCalloutEnabled() or TacticalNote:IsPreviewEnabled()
end

---@param session TacticalNoteSession
---@return TacticalNoteRunnerSessionInfo
local function BuildSessionInfo(session)
    return {
        mode = session.isTest and "test" or "live",
        encounterID = session.encounterID,
        difficultyID = session.difficultyID,
        noteID = session.noteID,
        pull = session.pull,
        machine = session.machine,
        groups = session.groups,
    }
end

---@param session TacticalNoteSession
local function NotifySessionStarted(session)
    local info = BuildSessionInfo(session)
    local snapshot = {}
    for index = 1, #sessionStartedListeners do
        snapshot[index] = sessionStartedListeners[index]
    end
    for index = 1, #snapshot do
        local listener = snapshot[index]
        if listener.active then
            listener.callback(info)
        end
    end
end

local function NotifySessionEnded()
    local snapshot = {}
    for index = 1, #sessionEndedListeners do
        snapshot[index] = sessionEndedListeners[index]
    end
    for index = 1, #snapshot do
        local listener = snapshot[index]
        if listener.active then
            listener.callback()
        end
    end
end

local function NotifyPrecompiledChanged()
    local snapshot = {}
    for index = 1, #precompiledListeners do
        snapshot[index] = precompiledListeners[index]
    end
    for index = 1, #snapshot do
        local listener = snapshot[index]
        if listener.active then
            listener.callback()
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
    NotifySessionEnded()
    if session.isTest then
        NotifyTestStateChanged()
    end
end

---@param calloutScope ResourceScope
---@param key string
---@param tag string|nil
---@param text string
---@param expiresAt number
---@param voiceCountdown 3|4|5|nil
local function ShowAlert(calloutScope, key, tag, text, expiresAt, voiceCountdown)
    if calloutScope:IsDisposed() or expiresAt <= Timer.GetTime() then
        return
    end
    callouts:Show({
        key = key,
        tag = tag,
        text = text,
        expiresAt = expiresAt,
        appendTimer = true,
        voiceCountdown = voiceCountdown,
    })
end

---@param pull EncounterPull
---@param machine PhaseMachine
---@param calloutScope ResourceScope
---@param groups TacticalNotePreviewGroup[]
local function ScheduleEventGroups(pull, machine, calloutScope, groups)
    ---@type table<string, { prefix: string, index: integer, event: TacticalNoteAlertEvent }[]>
    local byPhase = {}
    local phaseOrder = {}

    for _, group in ipairs(groups) do
        local prefix = group.prefix
        for index, event in ipairs(group.events) do
            if event.isMine ~= false then
                if event.phaseId == nil then
                    local slotKey = prefix .. ":" .. tostring(index)
                    local triggerAt = math.max(0, event.seconds - event.leadSeconds)
                    pull:At(triggerAt, function()
                        ShowAlert(
                            calloutScope,
                            slotKey,
                            nil,
                            event.text,
                            pull:ToWallTime(event.seconds),
                            event.voiceCountdown
                        )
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
    end

    local enterSeq = 0
    for _, phaseId in ipairs(phaseOrder) do
        local bucket = byPhase[phaseId]
        machine:OnEnter(phaseId, function(phase)
            if calloutScope:IsDisposed() then
                return
            end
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
                        ShowAlert(calloutScope, slotKey, nil, event.text, expiresAt, event.voiceCountdown)
                    else
                        calloutScope:After(delay, function()
                            ShowAlert(calloutScope, slotKey, nil, event.text, expiresAt, event.voiceCountdown)
                        end)
                    end
                else
                    if not boundPhaseCleanup then
                        boundPhaseCleanup = true
                        phase.scope:Add(function()
                            if not calloutScope:IsDisposed() then
                                callouts:DismissTag(phaseTag)
                            end
                        end)
                    end
                    phase:At(triggerAt, function()
                        ShowAlert(
                            calloutScope,
                            slotKey,
                            phaseTag,
                            event.text,
                            phase:ToWallTime(event.seconds),
                            event.voiceCountdown
                        )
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
            includeAll = true,
        })
        if #events > 0 then
            groups[#groups + 1] = {
                prefix = entry.id,
                source = entry.kind == TacticalNote.KIND_PERSONAL and TacticalNote.KIND_PERSONAL
                    or TacticalNote.KIND_RAID,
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
    if not ctx.encounterID or not TacticalNote:IsEnabled() or not HasAnyOutputEnabled() then
        if precompiled ~= nil then
            precompiled = nil
            NotifyPrecompiledChanged()
        end
        return
    end

    local raid = ctx.raid
    local personal = ctx.personal and ctx.personal[1] or nil
    if not raid and not personal then
        if precompiled ~= nil then
            precompiled = nil
            NotifyPrecompiledChanged()
        end
        return
    end

    local playerCtx = Parser.BuildPlayerContext()
    local signature = PlayerContextSignature(playerCtx)
    local defaultLeadTime = TacticalNote:GetDefaultLeadTime()
    if CacheMatches(precompiled, ctx.encounterID, defaultLeadTime, raid, personal, signature) then
        return
    end

    precompiled = CompileEntries(ctx.encounterID, raid, personal, playerCtx)
    NotifyPrecompiledChanged()
end

---@param encounterID integer
---@param difficultyID integer|nil
local function StartLiveEncounter(encounterID, difficultyID)
    DisposeActiveSession()

    if not TacticalNote:IsEnabled() or not HasAnyOutputEnabled() then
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
    local machine = EncounterPhases.Start(pull)
    local calloutScope = nil
    if TacticalNote:IsCalloutEnabled() then
        calloutScope = ResourceScope.New()
        pull.scope:Add(function()
            calloutScope:Dispose()
        end)
        callouts:Bind(calloutScope)
    end
    activeSession = {
        isTest = false,
        encounterID = encounterID,
        difficultyID = difficultyID or 0,
        noteID = nil,
        pull = pull,
        machine = machine,
        groups = compiled.groups,
        calloutScope = calloutScope,
    }
    if calloutScope then
        ScheduleEventGroups(pull, machine, calloutScope, compiled.groups)
    end
    NotifySessionStarted(activeSession)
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
        PrecompileContext(TacticalNote:GetActiveContext())
        if activeSession and not activeSession.isTest then
            DisposeActiveSession()
        end
    end)

    TacticalNote:OnActiveContextChanged(function(ctx)
        PrecompileContext(ctx)
    end)

    TacticalNote:OnSettingsChanged(function()
        if activeSession and not activeSession.isTest then
            if not TacticalNote:IsEnabled() or not HasAnyOutputEnabled() then
                DisposeActiveSession()
            elseif not TacticalNote:IsCalloutEnabled() and activeSession.calloutScope then
                activeSession.calloutScope:Dispose()
                activeSession.calloutScope = nil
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
---@field kind "raid"|"personal"|nil
---@field text string

---Starts a 1x simulation test session for a single note; returns false if a live encounter is active
---or neither Callout nor Scrolling Preview is enabled.
---@param opts TacticalNoteTestOptions
---@return boolean
function Runner.StartTest(opts)
    assert(type(opts) == "table", "Runner.StartTest requires options")
    if activeSession and not activeSession.isTest then
        return false
    end

    local calloutOn = TacticalNote:IsCalloutEnabled()
    local previewOn = TacticalNote:IsPreviewEnabled()
    if not calloutOn and not previewOn then
        Util.Print(L.TACTICAL_NOTE_TEST_NO_OUTPUT)
        return false
    end

    DisposeActiveSession()

    local encounterID = type(opts.encounterID) == "number" and opts.encounterID or TacticalNote.DEFAULT_ENCOUNTER_ID
    local pull = NewSessionPull(encounterID, 0, true)
    local initialPhase = EncounterPhases.GetInitialPhase(encounterID)
    local machine = PhaseMachine.New(pull, initialPhase)
    machine:OnChanged(function()
        NotifyTestStateChanged()
    end)

    local events = Parser.ParseNote(opts.text, {
        encounterID = encounterID,
        includeAll = true,
    })
    local source = opts.kind == TacticalNote.KIND_PERSONAL and TacticalNote.KIND_PERSONAL or TacticalNote.KIND_RAID
    local groups = {}
    if #events > 0 then
        groups[1] = {
            prefix = opts.noteID or "test",
            source = source,
            events = events,
        }
    end

    local calloutScope = nil
    if calloutOn then
        calloutScope = ResourceScope.New()
        pull.scope:Add(function()
            calloutScope:Dispose()
        end)
        callouts:Bind(calloutScope)
    end

    activeSession = {
        isTest = true,
        encounterID = encounterID,
        difficultyID = 0,
        noteID = opts.noteID,
        pull = pull,
        machine = machine,
        groups = groups,
        calloutScope = calloutScope,
    }

    if calloutScope and #groups > 0 then
        ScheduleEventGroups(pull, machine, calloutScope, groups)
    end

    NotifySessionStarted(activeSession)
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

---Returns the active live or test session descriptor, or nil when idle.
---@return TacticalNoteRunnerSessionInfo|nil
function Runner.GetActiveSessionInfo()
    return activeSession and BuildSessionInfo(activeSession) or nil
end

---Returns the currently precompiled out-of-combat room descriptor, or nil when unavailable.
---@return TacticalNotePrecompiledInfo|nil
function Runner.GetPrecompiledInfo()
    if not precompiled or precompiled.dirty then
        return nil
    end
    return {
        encounterID = precompiled.encounterID,
        groups = precompiled.groups,
    }
end

---Subscribes to precompiled room cache updates (created, updated, or cleared).
---@param callback fun()
---@return fun() unsubscribe
function Runner.OnPrecompiledChanged(callback)
    assert(type(callback) == "function", "Bad precompiled listener")
    local entry = { callback = callback, active = true }
    precompiledListeners[#precompiledListeners + 1] = entry
    return function()
        if not entry.active then
            return
        end
        entry.active = false
        for index, candidate in ipairs(precompiledListeners) do
            if candidate == entry then
                table.remove(precompiledListeners, index)
                break
            end
        end
    end
end

---Subscribes to live/test session start notifications.
---@param callback fun(info: TacticalNoteRunnerSessionInfo)
---@return fun() unsubscribe
function Runner.OnSessionStarted(callback)
    assert(type(callback) == "function", "Bad session start listener")
    local entry = { callback = callback, active = true }
    sessionStartedListeners[#sessionStartedListeners + 1] = entry
    return function()
        if not entry.active then
            return
        end
        entry.active = false
        for index, candidate in ipairs(sessionStartedListeners) do
            if candidate == entry then
                table.remove(sessionStartedListeners, index)
                break
            end
        end
    end
end

---Subscribes to live/test session end notifications.
---@param callback fun()
---@return fun() unsubscribe
function Runner.OnSessionEnded(callback)
    assert(type(callback) == "function", "Bad session end listener")
    local entry = { callback = callback, active = true }
    sessionEndedListeners[#sessionEndedListeners + 1] = entry
    return function()
        if not entry.active then
            return
        end
        entry.active = false
        for index, candidate in ipairs(sessionEndedListeners) do
            if candidate == entry then
                table.remove(sessionEndedListeners, index)
                break
            end
        end
    end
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
