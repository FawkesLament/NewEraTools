local _, ns = ...
local Internals = ns.Modules.Internals("Ulatek")
local L = ns.L
local Assets = ns.Assets
local CalloutManager = ns.CalloutManager
local Chat = ns.Api.Chat
local Encounter = ns.Api.Encounter
local Instance = ns.Api.Instance
local Player = ns.Api.Player
local Timer = ns.Api.Timer
local ResourceScope = ns.ResourceScope

local Ulatek = ns.Modules.Get("Ulatek")
local Timeline = Internals.Timeline

-- Ulatek in The Venomous Abyss.
local ENCOUNTER_ID = 3492
local CALLOUT_SOURCE = "Ulatek"
-- Inline |T size next to 56pt callout text; source TGA is 128x128.
local DIRECTION_ICON_SIZE = 28

Ulatek.ENCOUNTER_ID = ENCOUNTER_ID

---@type { SetCalloutGroupActive: fun(group: UlatekPadGroupId, active: boolean), ResetCalloutGroups: fun() }
local padCallouts = {
    SetCalloutGroupActive = function() end,
    ResetCalloutGroups = function() end,
}

---Map binds combat-safe pad visuals after it loads. No-ops until then (logic-only tests).
---@param ui { SetCalloutGroupActive: fun(group: UlatekPadGroupId, active: boolean), ResetCalloutGroups: fun() }
function Internals.BindPadCallouts(ui)
    padCallouts = ui
end

---@type { OnTick: fun(elapsed: number, duration: number, rate: number), OnFinished: fun(), OnEnded: fun() }
local padTestUi = {
    OnTick = function() end,
    OnFinished = function() end,
    OnEnded = function() end,
}

---Window binds test-timer chrome after it loads.
---@param ui { OnTick: fun(elapsed: number, duration: number, rate: number), OnFinished: fun(), OnEnded: fun() }
function Internals.BindPadTestUi(ui)
    padTestUi = ui
end

---@type ResourceScope|nil
local padTestScope = nil

---@type table<UlatekMechanicId, CalloutManagerHandle>
local handles = {}

-- Commander's boss-surface click for this pull: yell is left, raid warning is right.
---@type "left"|"right"|nil
local bossSurfaceSide = nil

-- This round's wave-pad click (safe side): yell is left, raid warning is right.
---@type "left"|"right"|nil
local waveSafeSide = nil
-- Incoming side of the first wave (opposite the first pad's safe-side click).
---@type "left"|"right"|nil
local firstWaveSide = nil
---@type number|nil
local waveCalloutExpiresAt = nil
---@type integer|nil
local currentWaveHitIndex = nil

-- Custom second-wave callouts are keyed by first incoming wave × tail.
local SECOND_CAUSTIC_WAVE_HIT = 2

local function ResetBossSurfaceSide()
    bossSurfaceSide = nil
end

local function ResetWaveSafeSide()
    waveSafeSide = nil
    firstWaveSide = nil
    waveCalloutExpiresAt = nil
    currentWaveHitIndex = nil
end

---@param mechanicId UlatekMechanicId
---@return boolean
local function IsMechanicEnabled(mechanicId)
    if mechanicId == Timeline.CAUSTIC_WAVES then
        return Ulatek:IsCausticWavesReminderEnabled()
    end
    if mechanicId == Timeline.WRETCH_AOE then
        return Ulatek:IsWretchAoeReminderEnabled()
    end
    if mechanicId == Timeline.P2_PULL_LINE then
        return Ulatek:IsP2PullLineReminderEnabled()
    end
    if mechanicId == Timeline.P2_BIG_EGGS then
        return Ulatek:IsP2BigEggsReminderEnabled()
    end
    if
        mechanicId == Timeline.VULNERABILITY_PREPARE
        or mechanicId == Timeline.VULNERABILITY
        or mechanicId == Timeline.POTION_PREPARE
    then
        return Ulatek:IsVulnerabilityReminderEnabled()
    end
    return false
end

---@param side "left"|"right"
---@return "left"|"right"
local function OppositeSide(side)
    if side == Ulatek.P2_GROUP_LEFT then
        return Ulatek.P2_GROUP_RIGHT
    end
    return Ulatek.P2_GROUP_LEFT
end

---Raid faces the boss from mid; tail stays at the entrance, so it matches the boss-surface side.
---@return string|nil
local function SecondWaveCustomText()
    if not firstWaveSide or not bossSurfaceSide then
        return nil
    end
    return Ulatek:GetCausticWaveCustomText(firstWaveSide .. "_" .. bossSurfaceSide)
end

---@return string
local function WaveCalloutText()
    if not waveSafeSide then
        return L.ULATEK_CAUSTIC_WAVES_CALLOUT
    end
    if currentWaveHitIndex == SECOND_CAUSTIC_WAVE_HIT then
        local custom = SecondWaveCustomText()
        if custom then
            return custom
        end
    end
    if waveSafeSide == Ulatek.P2_GROUP_LEFT then
        return L.ULATEK_CAUSTIC_WAVES_LEFT_THEN_RIGHT
    end
    return L.ULATEK_CAUSTIC_WAVES_RIGHT_THEN_LEFT
end

---@param mechanicId UlatekMechanicId
---@param hitIndex integer|nil
---@return string
local function CalloutText(mechanicId, hitIndex)
    if mechanicId == Timeline.CAUSTIC_WAVES then
        return WaveCalloutText()
    end
    if mechanicId == Timeline.P2_PULL_LINE then
        return L.ULATEK_P2_PULL_LINE_CALLOUT
    end
    if mechanicId == Timeline.P2_BIG_EGGS then
        return L.ULATEK_P2_BIG_EGGS_CALLOUT
    end
    if mechanicId == Timeline.VULNERABILITY_PREPARE then
        if hitIndex == 3 then
            return L.ULATEK_VULNERABILITY_PREPARE_POTION_CALLOUT
        end
        return L.ULATEK_VULNERABILITY_PREPARE_CALLOUT
    end
    if mechanicId == Timeline.VULNERABILITY then
        return L.ULATEK_VULNERABILITY_CALLOUT
    end
    if mechanicId == Timeline.POTION_PREPARE then
        return L.ULATEK_POTION_PREPARE_CALLOUT
    end
    return L.ULATEK_WRETCH_AOE_CALLOUT
end

---@param mechanicId UlatekMechanicId
function Internals.HideMechanicCallout(mechanicId)
    -- One checkbox owns prepare, vulnerability, and potion-prepare callouts.
    local ids = { mechanicId }
    if mechanicId == Timeline.VULNERABILITY then
        ids = {
            Timeline.VULNERABILITY_PREPARE,
            Timeline.VULNERABILITY,
            Timeline.POTION_PREPARE,
        }
    end
    for index = 1, #ids do
        local id = ids[index]
        local handle = handles[id]
        handles[id] = nil
        if handle then
            handle:Dismiss()
        end
    end
end

local function ClearCallouts()
    handles = {}
    waveCalloutExpiresAt = nil
    currentWaveHitIndex = nil
    CalloutManager.ClearSource(CALLOUT_SOURCE)
end

---@param mechanicId UlatekMechanicId
---@param expiresAt number
---@param hitIndex integer|nil
local function ShowCallout(mechanicId, expiresAt, hitIndex)
    if not IsMechanicEnabled(mechanicId) then
        return
    end
    if mechanicId == Timeline.CAUSTIC_WAVES and hitIndex then
        currentWaveHitIndex = hitIndex
    end
    handles[mechanicId] = CalloutManager.Show({
        source = CALLOUT_SOURCE,
        key = CALLOUT_SOURCE .. ":" .. mechanicId,
        text = CalloutText(mechanicId, hitIndex),
        expiresAt = expiresAt,
        appendTimer = true,
    })
    if mechanicId == Timeline.CAUSTIC_WAVES then
        waveCalloutExpiresAt = expiresAt
        -- Consume this round's side so the next wave starts from the default text.
        waveSafeSide = nil
    end
end

local function RefreshActiveWaveCallout()
    if not waveCalloutExpiresAt or Timer.GetTime() >= waveCalloutExpiresAt then
        return
    end
    ShowCallout(Timeline.CAUSTIC_WAVES, waveCalloutExpiresAt, currentWaveHitIndex)
end

---Owns this pull's scheduled mechanic callouts until `scope` is disposed.
---@param scope ResourceScope
---@param difficultyID number
---@param rate number|nil  Timeline speed. Defaults to 1. Pad test uses `Timeline.PAD_TEST_RATE`.
function Internals.StartAlerts(scope, difficultyID, rate)
    local schedule = Timeline.GetSchedule(difficultyID)
    if not schedule then
        return
    end
    rate = rate or 1
    local pullStart = Timer.GetTime()
    local now = pullStart
    ---Captures per-hit values so Lua 5.1 closures do not share loop locals.
    ---@param mechanicId UlatekMechanicId
    ---@param delay number
    ---@param expiresAt number
    ---@param hitIndex integer
    local function ScheduleShow(mechanicId, delay, expiresAt, hitIndex)
        if delay <= 0 then
            ShowCallout(mechanicId, expiresAt, hitIndex)
            return
        end
        scope:After(delay, function()
            ShowCallout(mechanicId, expiresAt, hitIndex)
        end)
    end
    for _, mechanicId in ipairs(Timeline.MECHANICS) do
        local mechanic = schedule[mechanicId]
        for index = 1, #mechanic.hits do
            local hitElapsed = mechanic.hits[index]
            local hold = Timeline.CalloutHoldAfterHit(mechanicId, index)
            local expiresAt = pullStart + (hitElapsed + hold) / rate
            if expiresAt > now then
                local showAt = pullStart + (hitElapsed - mechanic.leadTime) / rate
                ScheduleShow(mechanicId, showAt - now, expiresAt, index)
            end
        end
    end
    scope:Add(ClearCallouts)
end

---Records the first yell (left) or raid warning (right) during the Mythic boss pad window.
---@param scope ResourceScope
---@param difficultyID number
---@param rate number|nil  Timeline speed. Defaults to 1. Pad test uses `Timeline.PAD_TEST_RATE`.
function Internals.StartBossSurfaceCapture(scope, difficultyID, rate)
    local window = Timeline.GetBossPadWindow(difficultyID)
    if not window then
        return
    end
    rate = rate or 1
    ResetBossSurfaceSide()
    local pullStart = Timer.GetTime()
    local openAt = window.openAt
    local closeAt = window.closeAt + Timeline.PAD_SIGNAL_GRACE

    local function IsCapturing()
        local elapsed = (Timer.GetTime() - pullStart) * rate
        return elapsed >= openAt and elapsed <= closeAt
    end

    ---@param side "left"|"right"
    local function Consider(side)
        if not IsCapturing() or bossSurfaceSide then
            return
        end
        bossSurfaceSide = side
    end

    scope:Subscribe(Chat.OnYellMessage, function()
        Consider(Ulatek.P2_GROUP_LEFT)
    end)
    scope:Subscribe(Chat.OnRaidWarningMessage, function()
        Consider(Ulatek.P2_GROUP_RIGHT)
    end)
    scope:Add(ResetBossSurfaceSide)
end

---Records yell (left) or raid warning (right) during each Mythic wave pad window.
---Each window is independent: a side from one round is not reused for the next.
---@param scope ResourceScope
---@param difficultyID number
---@param rate number|nil  Timeline speed. Defaults to 1. Pad test uses `Timeline.PAD_TEST_RATE`.
function Internals.StartWaveSafeSideCapture(scope, difficultyID, rate)
    local windows = Timeline.GetWavePadWindows(difficultyID)
    if #windows == 0 then
        return
    end
    local schedule = Timeline.GetSchedule(difficultyID)
    if not schedule then
        return
    end
    rate = rate or 1
    ResetWaveSafeSide()
    local pullStart = Timer.GetTime()
    local hits = schedule[Timeline.CAUSTIC_WAVES].hits
    ---@type boolean[]
    local captured = {}

    ---@param window UlatekPadWindow
    ---@return number|nil
    local function HitElapsed(window)
        local closeAt = window.closeAt + Timeline.PAD_SIGNAL_GRACE
        for index = 1, #hits do
            local hit = hits[index]
            if hit >= window.openAt and hit <= closeAt then
                return hit
            end
        end
    end

    ---@return integer|nil
    ---@return number|nil
    local function ActiveWindow()
        local elapsed = (Timer.GetTime() - pullStart) * rate
        for index = 1, #windows do
            local window = windows[index]
            local closeAt = window.closeAt + Timeline.PAD_SIGNAL_GRACE
            if elapsed >= window.openAt and elapsed <= closeAt then
                return index, HitElapsed(window)
            end
        end
    end

    ---@param side "left"|"right"
    local function Consider(side)
        local index, hitElapsed = ActiveWindow()
        if not index or captured[index] or not hitElapsed then
            return
        end
        if Timer.GetTime() >= pullStart + hitElapsed / rate then
            return
        end
        captured[index] = true
        waveSafeSide = side
        if index == 1 then
            -- Pad click is the safe side; custom slots are keyed by the incoming wave.
            firstWaveSide = OppositeSide(side)
        end
        RefreshActiveWaveCallout()
    end

    scope:Subscribe(Chat.OnYellMessage, function()
        Consider(Ulatek.P2_GROUP_LEFT)
    end)
    scope:Subscribe(Chat.OnRaidWarningMessage, function()
        Consider(Ulatek.P2_GROUP_RIGHT)
    end)
    scope:Add(ResetWaveSafeSide)
end

---@return string
local function GatewayCalloutText()
    if not bossSurfaceSide then
        return L.ULATEK_P2_GATEWAY_FALLBACK_CALLOUT
    end
    if bossSurfaceSide == Ulatek:GetP2Group() then
        return L.ULATEK_P2_GATEWAY_SAME_CALLOUT
    end
    return L.ULATEK_P2_GATEWAY_OPPOSITE_CALLOUT
end

---Shows the P2 gateway reminder at `Timeline.P2_GATEWAY_AT`. Missing yell/rw uses the fallback text.
---@param scope ResourceScope
---@param difficultyID number
---@param rate number|nil  Timeline speed. Defaults to 1. Pad test uses `Timeline.PAD_TEST_RATE`.
function Internals.StartGatewayAlert(scope, difficultyID, rate)
    if difficultyID ~= Instance.DIFFICULTY_MYTHIC_RAID then
        return
    end
    rate = rate or 1
    local pullStart = Timer.GetTime()
    local showAt = pullStart + Timeline.P2_GATEWAY_AT / rate
    local expiresAt = showAt + Timeline.P2_GATEWAY_COUNTDOWN / rate
    local delay = showAt - pullStart
    local function ShowGateway()
        if not Ulatek:IsP2GatewayReminderEnabled() then
            return
        end
        handles[Timeline.P2_GATEWAY] = CalloutManager.Show({
            source = CALLOUT_SOURCE,
            key = CALLOUT_SOURCE .. ":" .. Timeline.P2_GATEWAY,
            text = GatewayCalloutText(),
            expiresAt = expiresAt,
            appendTimer = true,
        })
    end
    if delay <= 0 then
        ShowGateway()
        return
    end
    scope:After(delay, ShowGateway)
    scope:Add(function()
        Internals.HideMechanicCallout(Timeline.P2_GATEWAY)
    end)
end

---@param corner integer
---@return string
local function SoakMarkerIcon(corner)
    local marker = Ulatek:GetCornerMarker(corner)
    return Chat.ReplaceIconAndGroupExpressions("{rt" .. Ulatek.MARKER_RAID_TARGET[marker] .. "}")
end

---@param isPrepare boolean
---@param fromCorner integer|nil
---@param toCorner integer
---@return string
---@param texture string
---@return string
local function DirectionMarkup(texture)
    return "|T" .. texture .. ":" .. DIRECTION_ICON_SIZE .. ":" .. DIRECTION_ICON_SIZE .. "|t "
end

local function SoakCalloutText(isPrepare, fromCorner, toCorner)
    local icon = SoakMarkerIcon(toCorner)
    if isPrepare then
        return L.ULATEK_P25_SOAK_PREPARE:format(icon)
    end
    assert(fromCorner, "Soak travel callout needs a previous corner")
    local walk = Ulatek.CornerWalk(fromCorner, toCorner)
    if walk == "clockwise" then
        return DirectionMarkup(Assets.Textures.CLOCKWISE) .. L.ULATEK_P25_SOAK_CLOCKWISE:format(icon)
    end
    if walk == "counterClockwise" then
        return DirectionMarkup(Assets.Textures.COUNTER_CLOCKWISE) .. L.ULATEK_P25_SOAK_COUNTER_CLOCKWISE:format(icon)
    end
    return L.ULATEK_P25_SOAK_DIAGONAL:format(icon)
end

---@param isPrepare boolean
---@param fromCorner integer|nil
---@param toCorner integer
---@param expiresAt number
local function ShowSoakCallout(isPrepare, fromCorner, toCorner, expiresAt)
    if not Ulatek:IsP25SoakReminderEnabled() then
        return
    end
    handles[Timeline.P25_SOAK] = CalloutManager.Show({
        source = CALLOUT_SOURCE,
        key = CALLOUT_SOURCE .. ":" .. Timeline.P25_SOAK,
        text = SoakCalloutText(isPrepare, fromCorner, toCorner),
        expiresAt = expiresAt,
        appendTimer = true,
    })
end

---Listens for the first-hit commander signal, then shows this player's remaining soak callouts.
---@param scope ResourceScope
---@param difficultyID number
---@param rate number|nil  Timeline speed. Defaults to 1. Pad test uses `Timeline.PAD_TEST_RATE`.
function Internals.StartP25SoakAlert(scope, difficultyID, rate)
    local window = Timeline.GetMarkersPadWindow(difficultyID)
    if not window then
        return
    end
    rate = rate or 1
    local pullStart = Timer.GetTime()
    local openAt = window.openAt
    local closeAt = window.closeAt + Timeline.PAD_SIGNAL_GRACE
    local firstCorner = nil

    local function IsCapturing()
        local elapsed = (Timer.GetTime() - pullStart) * rate
        return elapsed >= openAt and elapsed <= closeAt
    end

    ---@param pullElapsed number
    ---@return number
    local function WallTime(pullElapsed)
        return pullStart + pullElapsed / rate
    end

    ---Captures per-hit values so Lua 5.1 closures do not share loop locals.
    ---@param delay number
    ---@param isPrepare boolean
    ---@param fromCorner integer|nil
    ---@param toCorner integer
    ---@param expiresAt number
    local function ScheduleShow(delay, isPrepare, fromCorner, toCorner, expiresAt)
        local function Show()
            ShowSoakCallout(isPrepare, fromCorner, toCorner, expiresAt)
        end
        if delay <= 0 then
            Show()
            return
        end
        scope:After(delay, Show)
    end

    ---@param corner integer
    local function ScheduleOwnedHits(corner)
        local order = Timeline.P25_SOAK_ORDERS[corner]
        local owned = Timeline.P25_SOAK_GROUP_HITS[Ulatek:GetP25SoakGroup()]
        local hits = Timeline.P25_SOAK_HITS
        local now = Timer.GetTime()
        for index = 1, #owned do
            local hitIndex = owned[index]
            local expiresAt = WallTime(hits[hitIndex])
            if expiresAt > now then
                local startAt = now
                if index > 1 then
                    local previousAt = WallTime(hits[owned[index - 1]])
                    if previousAt > startAt then
                        startAt = previousAt
                    end
                end
                if startAt < expiresAt then
                    local fromCorner = nil
                    if index > 1 then
                        fromCorner = order[owned[index - 1]]
                    end
                    ScheduleShow(startAt - now, index == 1, fromCorner, order[hitIndex], expiresAt)
                end
            end
        end
    end

    ---@param corner integer
    local function Consider(corner)
        if not IsCapturing() or firstCorner then
            return
        end
        firstCorner = corner
        ScheduleOwnedHits(corner)
    end

    scope:Subscribe(Chat.OnYellMessage, function()
        Consider(Timeline.P25_SOAK_YELL_CORNER)
    end)
    scope:Subscribe(Chat.OnRaidWarningMessage, function()
        Consider(Timeline.P25_SOAK_RAID_WARNING_CORNER)
    end)
    scope:Subscribe(Chat.OnRaidLeaderMessage, function()
        Consider(Timeline.P25_SOAK_RAID_LEADER_CORNER)
    end)
    scope:Add(function()
        Internals.HideMechanicCallout(Timeline.P25_SOAK)
    end)
end

---Schedules tactical-pad wave/boss click windows. Map applies combat-safe visuals.
---@param scope ResourceScope
---@param difficultyID number
---@param rate number|nil  Timeline speed. Defaults to 1.
function Internals.StartPadCallouts(scope, difficultyID, rate)
    local windows = Timeline.GetPadWindows(difficultyID)
    if #windows == 0 then
        return
    end
    rate = rate or 1
    ---Captures per-window values so Lua 5.1 closures do not share loop locals.
    ---@param group UlatekPadGroupId
    ---@param delay number
    ---@param active boolean
    local function ScheduleGroup(group, delay, active)
        local function Apply()
            padCallouts.SetCalloutGroupActive(group, active)
        end
        if delay <= 0 then
            Apply()
            return
        end
        scope:After(delay, Apply)
    end
    for _, window in ipairs(windows) do
        ScheduleGroup(window.group, window.openAt / rate, true)
        ScheduleGroup(window.group, window.closeAt / rate, false)
    end
    scope:Add(function()
        padCallouts.ResetCalloutGroups()
    end)
end

---Pad windows, signal capture, and every mechanic callout for this pull.
---Pad test and a live encounter both start here so a new callout is wired once.
---@param scope ResourceScope
---@param difficultyID number
---@param rate number|nil  Timeline speed. Defaults to 1. Pad test uses `Timeline.PAD_TEST_RATE`.
function Internals.StartPull(scope, difficultyID, rate)
    Internals.StartPadCallouts(scope, difficultyID, rate)
    Internals.StartWaveSafeSideCapture(scope, difficultyID, rate)
    Internals.StartBossSurfaceCapture(scope, difficultyID, rate)
    Internals.StartAlerts(scope, difficultyID, rate)
    Internals.StartGatewayAlert(scope, difficultyID, rate)
    Internals.StartP25SoakAlert(scope, difficultyID, rate)
end

local function NotifyEncounterChanged()
    if Ulatek.OnEncounterChanged then
        Ulatek:OnEncounterChanged()
    end
end

---Ends the 3x pad preview. Safe to call when no test is running.
function Ulatek:EndPadTest()
    local scope = padTestScope
    if not scope then
        return
    end
    padTestScope = nil
    scope:Dispose()
end

---Whether the pad preview timeline is running.
---@return boolean
function Ulatek:IsPadTestActive()
    return padTestScope ~= nil
end

---Starts (or restarts) the Mythic pad click windows at the saved test rate.
function Ulatek:StartPadTest()
    self:EndPadTest()
    local rate = Ulatek:GetTacticalPadTestRate()
    local duration = Timeline.PAD_TEST_DURATION
    local scope = ResourceScope.New()
    padTestScope = scope
    local startTime = Timer.GetTime()
    Internals.StartPull(scope, Instance.DIFFICULTY_MYTHIC_RAID, rate)
    padTestUi.OnTick(0, duration, rate)
    scope:Ticker(0.05, function()
        local elapsed = (Timer.GetTime() - startTime) * rate
        if elapsed > duration then
            elapsed = duration
        end
        padTestUi.OnTick(elapsed, duration, rate)
    end)
    scope:After(duration / rate, function()
        padTestUi.OnFinished()
    end)
    scope:Add(function()
        padTestUi.OnEnded()
    end)
end

---Starts watching this boss fight. Called from OnEnable.
function Ulatek:ListenForEncounter()
    Encounter.WhileIn(ENCOUNTER_ID, function(difficultyID, scope)
        -- Drop the 3x preview so production windows own the pad from pull-start.
        Ulatek:EndPadTest()
        NotifyEncounterChanged()
        scope:Add(NotifyEncounterChanged)
        Internals.StartPull(scope, difficultyID)
    end)
end

-- WhileIn disposes on ENCOUNTER_END, so this delay must live outside that scope.
local AUTO_RELEASE_DELAY = 0.5

---@type table|nil
local autoReleaseTimer = nil
local autoReleaseListening = false

function Internals.CancelPendingAutoRelease()
    local timer = autoReleaseTimer
    if not timer then
        return
    end
    autoReleaseTimer = nil
    timer:Cancel()
end

---Releases spirit shortly after this boss's encounter ends. Called from OnEnable.
function Ulatek:ListenForAutoRelease()
    if autoReleaseListening then
        return
    end
    autoReleaseListening = true
    Encounter.OnEnd(function(encounterID)
        Internals.CancelPendingAutoRelease()
        if encounterID ~= ENCOUNTER_ID or not Ulatek:IsAutoReleaseEnabled() then
            return
        end
        autoReleaseTimer = Timer.NewTimer(AUTO_RELEASE_DELAY, function()
            autoReleaseTimer = nil
            if not Ulatek:IsAutoReleaseEnabled() then
                return
            end
            Player.ReleaseSpirit()
        end)
    end)
end
