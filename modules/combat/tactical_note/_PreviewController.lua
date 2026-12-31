-- Tactical Note scrolling preview controller: binds Runner sessions to PreviewTimeline and PreviewWindow.
local _, ns = ...
local EncounterPhases = ns.EncounterPhases
local Timer = ns.Api.Timer

local TacticalNote = ns.Modules.Get("TacticalNote")
local Internals = ns.Modules.Internals("TacticalNote")
local PreviewTimeline = Internals.PreviewTimeline
local Runner = Internals.Runner

local PreviewController = {}
Internals.PreviewController = PreviewController

local MIN_EXPIRE_DELAY = 0.05

local enabled = false
---@type TacticalNotePreviewWindow|nil
local window = nil
---@type fun()|nil
local activeSync = nil
---@type fun()|nil
local activeDetach = nil

local function SyncStandby()
    if not window or activeSync then
        return
    end
    if
        not TacticalNote:IsEnabled()
        or not TacticalNote:IsPreviewEnabled()
        or not TacticalNote:IsPreviewAlwaysShowInRaid()
    then
        window:Clear()
        return
    end

    local ctx = TacticalNote:GetActiveContext()
    if not ctx or ctx.locked or not ctx.encounterID then
        window:Clear()
        return
    end

    local precompiled = Runner.GetPrecompiledInfo()
    if not precompiled or precompiled.encounterID ~= ctx.encounterID then
        window:Clear()
        return
    end

    local initialPhase = EncounterPhases.GetInitialPhase(precompiled.encounterID)
    local maxLines = TacticalNote:GetPreviewMaxLines()
    local onlyMine = TacticalNote:IsPreviewOnlyMine()
    local rows = PreviewTimeline.BuildStaticRows(precompiled.groups, initialPhase, maxLines, onlyMine, {
        graceSeconds = TacticalNote.DEFAULT_PREVIEW_GRACE_SECONDS,
    })

    if #rows == 0 then
        window:Clear()
    else
        window:ApplyState({
            mode = "standby",
            rows = rows,
        })
    end
end

---@param skipStandby boolean|nil
local function DetachActiveSession(skipStandby)
    if activeDetach then
        local detach = activeDetach
        activeDetach = nil
        activeSync = nil
        detach()
    else
        activeSync = nil
    end
    if not skipStandby then
        SyncStandby()
    elseif window then
        window:Clear()
    end
end

---@param sessionInfo TacticalNoteRunnerSessionInfo
local function AttachSession(sessionInfo)
    DetachActiveSession(true)

    local pull = sessionInfo.pull
    local machine = sessionInfo.machine
    local timeline = PreviewTimeline.New(sessionInfo.groups, {
        graceSeconds = TacticalNote.DEFAULT_PREVIEW_GRACE_SECONDS,
    })

    local removeTimer = nil
    local function CancelRemoveTimer()
        if removeTimer then
            removeTimer:Cancel()
            removeTimer = nil
        end
    end

    local function SyncToWindow()
        CancelRemoveTimer()
        if not window then
            return
        end
        if pull.scope:IsDisposed() then
            window:Clear()
            return
        end
        local allowed = TacticalNote:IsPreviewEnabled()
            and (sessionInfo.mode == "test" or TacticalNote:IsEnabled())
        if not allowed then
            window:Clear()
            return
        end

        local now = Timer.GetTime()
        local maxLines = TacticalNote:GetPreviewMaxLines()
        local onlyMine = TacticalNote:IsPreviewOnlyMine()
        local rows, nextExpireAt = timeline:BuildVisibleRows(now, maxLines, onlyMine)

        if #rows == 0 then
            window:Clear()
        else
            window:ApplyState({
                mode = sessionInfo.mode,
                rows = rows,
            })
        end

        if nextExpireAt then
            local delay = math.max(MIN_EXPIRE_DELAY, nextExpireAt - now)
            removeTimer = pull.scope:After(delay, SyncToWindow)
        end
    end

    timeline:ActivateGlobal(pull)
    local initialPhase = machine:GetCurrent()
    if initialPhase then
        timeline:EnterPhase(initialPhase.phase, initialPhase)
    end

    local unsubPhase = machine:OnChanged(function(currentPhase, previousPhase)
        if previousPhase then
            timeline:LeavePhase(previousPhase)
        end
        if currentPhase then
            timeline:EnterPhase(currentPhase.phase, currentPhase)
        end
        SyncToWindow()
    end)

    activeSync = SyncToWindow
    activeDetach = function()
        CancelRemoveTimer()
        if unsubPhase then
            unsubPhase()
            unsubPhase = nil
        end
    end

    SyncToWindow()
end

---Binds the PreviewWindow instance driven by this controller.
---@param previewWindow TacticalNotePreviewWindow|nil
function PreviewController.SetWindow(previewWindow)
    window = previewWindow
    if window then
        window:SetMaxLines(TacticalNote:GetPreviewMaxLines())
        if window.SetAppearance then
            window:SetAppearance(TacticalNote:GetPreviewAppearance())
        end
        if activeSync then
            activeSync()
        else
            SyncStandby()
        end
    end
end

---Re-syncs the current active session to the window (e.g. after leaving LayoutEditor edit mode).
function PreviewController.Sync()
    if activeSync then
        activeSync()
    else
        SyncStandby()
    end
end

---Subscribes to Runner sessions and TacticalNote settings once (called from TacticalNote:OnEnable).
function PreviewController.Enable()
    if enabled then
        return
    end
    enabled = true

    Runner.OnSessionStarted(function(sessionInfo)
        AttachSession(sessionInfo)
    end)

    Runner.OnSessionEnded(function()
        DetachActiveSession(false)
    end)

    Runner.OnPrecompiledChanged(function()
        SyncStandby()
    end)

    TacticalNote:OnActiveContextChanged(function()
        SyncStandby()
    end)

    TacticalNote:OnSettingsChanged(function()
        if window then
            window:SetMaxLines(TacticalNote:GetPreviewMaxLines())
            if window.SetAppearance then
                window:SetAppearance(TacticalNote:GetPreviewAppearance())
            end
        end
        if activeSync then
            activeSync()
        else
            SyncStandby()
        end
    end)

    local current = Runner.GetActiveSessionInfo()
    if current then
        AttachSession(current)
    else
        SyncStandby()
    end
end
