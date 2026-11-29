local _, ns = ...
local Internals = ns.Modules.Internals("Ulatek")
local L = ns.L
local Assets = ns.Assets
local CalloutManager = ns.CalloutManager
local Chat = ns.Api.Chat
local Encounter = ns.Api.Encounter
local Instance = ns.Api.Instance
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

---@type { OnTick: fun(elapsed: number, duration: number), OnFinished: fun(), OnEnded: fun() }
local padTestUi = {
    OnTick = function() end,
    OnFinished = function() end,
    OnEnded = function() end,
}

---Window binds test-timer chrome after it loads.
---@param ui { OnTick: fun(elapsed: number, duration: number), OnFinished: fun(), OnEnded: fun() }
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

local function ResetBossSurfaceSide()
    bossSurfaceSide = nil
end

---@param mechanicId UlatekMechanicId
---@return boolean
local function IsMechanicEnabled(mechanicId)
    if mechanicId == Timeline.CAUSTIC_WAVES then
        return Ulatek:IsCausticWavesReminderEnabled()
    end
    if mechanicId == Timeline.EGG_DEADLINE then
        return Ulatek:IsEggDeadlineReminderEnabled()
    end
    return Ulatek:IsWretchAoeReminderEnabled()
end

---@param mechanicId UlatekMechanicId
---@return string
local function CalloutText(mechanicId)
    if mechanicId == Timeline.CAUSTIC_WAVES then
        return L.ULATEK_CAUSTIC_WAVES_CALLOUT
    end
    if mechanicId == Timeline.EGG_DEADLINE then
        return L.ULATEK_EGG_DEADLINE_CALLOUT
    end
    return L.ULATEK_WRETCH_AOE_CALLOUT
end

---@param mechanicId UlatekMechanicId
function Internals.HideMechanicCallout(mechanicId)
    local handle = handles[mechanicId]
    handles[mechanicId] = nil
    if handle then
        handle:Dismiss()
    end
end

local function ClearCallouts()
    handles = {}
    CalloutManager.ClearSource(CALLOUT_SOURCE)
end

---@param mechanicId UlatekMechanicId
---@param expiresAt number
local function ShowCallout(mechanicId, expiresAt)
    if not IsMechanicEnabled(mechanicId) then
        return
    end
    handles[mechanicId] = CalloutManager.Show({
        source = CALLOUT_SOURCE,
        key = CALLOUT_SOURCE .. ":" .. mechanicId,
        text = CalloutText(mechanicId),
        expiresAt = expiresAt,
        appendTimer = true,
    })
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
    local function ScheduleShow(mechanicId, delay, expiresAt)
        if delay <= 0 then
            ShowCallout(mechanicId, expiresAt)
            return
        end
        scope:After(delay, function()
            ShowCallout(mechanicId, expiresAt)
        end)
    end
    for _, mechanicId in ipairs(Timeline.MECHANICS) do
        local mechanic = schedule[mechanicId]
        for index = 1, #mechanic.hits do
            local expiresAt = pullStart + mechanic.hits[index] / rate
            if expiresAt > now then
                local showAt = pullStart + (mechanic.hits[index] - mechanic.leadTime) / rate
                ScheduleShow(mechanicId, showAt - now, expiresAt)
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

---Whether the 3x pad preview timeline is running.
---@return boolean
function Ulatek:IsPadTestActive()
    return padTestScope ~= nil
end

---Starts (or restarts) the Mythic pad click windows at `Timeline.PAD_TEST_RATE`.
function Ulatek:StartPadTest()
    self:EndPadTest()
    local rate = Timeline.PAD_TEST_RATE
    local duration = Timeline.PAD_TEST_DURATION
    local scope = ResourceScope.New()
    padTestScope = scope
    local startTime = Timer.GetTime()
    Internals.StartPull(scope, Instance.DIFFICULTY_MYTHIC_RAID, rate)
    padTestUi.OnTick(0, duration)
    scope:Ticker(0.05, function()
        local elapsed = (Timer.GetTime() - startTime) * rate
        if elapsed > duration then
            elapsed = duration
        end
        padTestUi.OnTick(elapsed, duration)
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
