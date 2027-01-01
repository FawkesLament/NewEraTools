local _, ns = ...
local Internals = ns.Modules.Internals("Ulatek")
local L = ns.L
local Assets = ns.Assets
local BossEncounter = ns.BossEncounter
local CalloutManager = ns.CalloutManager
local EncounterCatalog = ns.EncounterCatalog
local Chat = ns.Api.Chat
local Instance = ns.Api.Instance
local Player = ns.Api.Player
local Timer = ns.Api.Timer

local Ulatek = ns.Modules.Get("Ulatek")
local SoakTimeline = Internals.SoakTimeline
local Timeline = Internals.Timeline
local WretchAoe = Internals.WretchAoe
local SerpentInterrupt = Internals.SerpentInterrupt

-- Ulatek in The Venomous Abyss.
local BOSS = EncounterCatalog.Require(EncounterCatalog.ID.ULATEK)
local ENCOUNTER_ID = BOSS.encounterID
local CALLOUT_SOURCE = "Ulatek"
-- Inline |T size next to 56pt callout text; source TGA is 128x128.
local DIRECTION_ICON_SIZE = 28
-- Caustic-wave callouts can be long (directional or custom 2nd-wave text); speak them faster.
local WAVE_SPEECH_RATE_OFFSET = 3
local MECHANIC_VOICE_COUNTDOWN = {
    [Timeline.P2_PULL_LINE] = 5,
    [Timeline.P2_BIG_EGGS_PICKUP] = 3,
}

Ulatek.ENCOUNTER_ID = ENCOUNTER_ID

Internals.Encounter = BossEncounter.New(BOSS)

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

---@type { StartCombat: fun(durationSeconds: number|nil), StopCombat: fun() }
local tailBeamUi = {
    StartCombat = function() end,
    StopCombat = function() end,
}

---TailBeam binds nameplate combat tracking after it loads. No-ops until then (logic-only tests).
---@param ui { StartCombat: fun(durationSeconds: number|nil), StopCombat: fun() }
function Internals.BindTailBeam(ui)
    tailBeamUi = ui
end

function Internals.StopTailLocatorCombat()
    tailBeamUi.StopCombat()
end

---@type { Start: fun(beginAt: number, rate: number|nil, assignedHits: table<integer, boolean>|nil), SetAssignedHits: fun(assignedHits: table<integer, boolean>|nil), Stop: fun() }
local soakTimelineUi = {
    Start = function() end,
    SetAssignedHits = function() end,
    Stop = function() end,
}

---SoakTimeline UI binds live bar control after it loads. No-ops until then (logic-only tests).
---@param ui { Start: fun(beginAt: number, rate: number|nil, assignedHits: table<integer, boolean>|nil), SetAssignedHits: fun(assignedHits: table<integer, boolean>|nil), Stop: fun() }
function Internals.BindSoakTimeline(ui)
    soakTimelineUi = ui
end

local callouts = CalloutManager.NewChannel(CALLOUT_SOURCE)

local P2_PULL_LINE_KEYS = {
    Timeline.P2_PULL_WARDEN,
    Timeline.P2_PULL_LINE,
}

local P2_BIG_EGGS_KEYS = {
    Timeline.P2_BIG_EGGS_PICKUP,
    Timeline.P2_BIG_EGGS_DEPOSIT,
}

local DAMAGE_AMP_KEYS = {
    Timeline.DAMAGE_AMP_PREPARE,
    Timeline.DAMAGE_AMP,
    Timeline.POTION_PREPARE,
    Timeline.BLOODLUST,
}

local P3_SERPENTS_BITE_KEYS = {
    Timeline.P3_SERPENTS_BITE,
    Timeline.P3_SOAK_PLATFORM_1,
    Timeline.P3_SOAK_PLATFORM_2,
    Timeline.P3_SOAK_PLATFORM_4,
}

-- Maps Wretch AoE state-machine casts (recordId, castIndex) to Mythic wretchAoe hit indices 1..6.
local WRETCH_HIT_INDEX = {
    [1] = { [1] = 1, [2] = 2 },
    [2] = { [1] = 3, [2] = 4 },
    [3] = { [1] = 5, [2] = 6 },
}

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
    if mechanicId == Timeline.BLOCK_LINE_P1_FIRST then
        return Ulatek:IsBlockLineP1FirstReminderEnabled()
    end
    if mechanicId == Timeline.BLOCK_LINE_P1_SECOND then
        return Ulatek:IsBlockLineP1SecondReminderEnabled()
    end
    if mechanicId == Timeline.BLOCK_LINE_P3 then
        return Ulatek:IsBlockLineP3ReminderEnabled()
    end
    if mechanicId == Timeline.P2_PULL_WARDEN or mechanicId == Timeline.P2_PULL_LINE then
        return Ulatek:IsP2PullLineReminderEnabled()
    end
    if mechanicId == Timeline.P2_BIG_EGGS_PICKUP or mechanicId == Timeline.P2_BIG_EGGS_DEPOSIT then
        return Ulatek:IsP2BigEggsReminderEnabled()
    end
    if
        mechanicId == Timeline.DAMAGE_AMP_PREPARE
        or mechanicId == Timeline.DAMAGE_AMP
        or mechanicId == Timeline.POTION_PREPARE
        or mechanicId == Timeline.BLOODLUST
    then
        return Ulatek:IsDamageAmpReminderEnabled()
    end
    if mechanicId == Timeline.P3_DESTROY_PLATFORM then
        return Ulatek:IsP3DestroyPlatformReminderEnabled()
    end
    if mechanicId == Timeline.P3_SOAK_PLATFORM_1 then
        return Ulatek:IsP3SerpentsBiteReminderEnabled() and Ulatek:IsP3SoakPlatform1Enabled()
    end
    if mechanicId == Timeline.P3_SOAK_PLATFORM_2 then
        return Ulatek:IsP3SerpentsBiteReminderEnabled() and Ulatek:IsP3SoakPlatform2Enabled()
    end
    if mechanicId == Timeline.P3_SOAK_PLATFORM_4 then
        return Ulatek:IsP3SerpentsBiteReminderEnabled() and Ulatek:IsP3SoakPlatform4Enabled()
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

---@param hitIndex integer|nil
---@return string
local function WaveCalloutText(hitIndex)
    if hitIndex and hitIndex > Timeline.CAUSTIC_WAVES_EARLY_COUNT then
        return L.ULATEK_CAUSTIC_WAVES_GAP_CALLOUT
    end
    if not waveSafeSide then
        return L.ULATEK_CAUSTIC_WAVES_CALLOUT
    end
    if hitIndex == SECOND_CAUSTIC_WAVE_HIT then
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
---@param difficultyID integer|nil
---@return string
local function CalloutText(mechanicId, hitIndex, difficultyID)
    if mechanicId == Timeline.CAUSTIC_WAVES then
        return WaveCalloutText(hitIndex)
    end
    if mechanicId == Timeline.P2_PULL_WARDEN then
        return L.ULATEK_P2_PULL_WARDEN_CALLOUT
    end
    if mechanicId == Timeline.P2_PULL_LINE then
        return L.ULATEK_P2_PULL_LINE_CALLOUT
    end
    if mechanicId == Timeline.P2_BIG_EGGS_PICKUP then
        return L.ULATEK_P2_BIG_EGGS_PICKUP_CALLOUT
    end
    if mechanicId == Timeline.P2_BIG_EGGS_DEPOSIT then
        return L.ULATEK_P2_BIG_EGGS_DEPOSIT_CALLOUT
    end
    if mechanicId == Timeline.DAMAGE_AMP_PREPARE then
        if difficultyID == Instance.DIFFICULTY_MYTHIC_RAID and hitIndex == 3 then
            return L.ULATEK_DAMAGE_AMP_PREPARE_POTION_CALLOUT
        end
        return L.ULATEK_DAMAGE_AMP_PREPARE_CALLOUT
    end
    if mechanicId == Timeline.DAMAGE_AMP then
        return L.ULATEK_DAMAGE_AMP_CALLOUT
    end
    if mechanicId == Timeline.POTION_PREPARE then
        if difficultyID == Instance.DIFFICULTY_MYTHIC_RAID then
            return L.ULATEK_BLOODLUST_POTION_PREPARE_CALLOUT
        end
        return L.ULATEK_POTION_PREPARE_CALLOUT
    end
    if mechanicId == Timeline.BLOODLUST then
        return L.ULATEK_BLOODLUST_CALLOUT
    end
    if mechanicId == Timeline.P3_DESTROY_PLATFORM then
        return L.ULATEK_P3_DESTROY_PLATFORM_CALLOUT
    end
    if mechanicId == Timeline.P3_SOAK_PLATFORM_1 or mechanicId == Timeline.P3_SOAK_PLATFORM_4 then
        return L.ULATEK_P3_SERPENTS_BITE_SOAK_FRONT_LEFT_CALLOUT
    end
    if mechanicId == Timeline.P3_SOAK_PLATFORM_2 then
        return L.ULATEK_P3_SERPENTS_BITE_SOAK_FRONT_RIGHT_CALLOUT
    end
    if
        mechanicId == Timeline.BLOCK_LINE_P1_FIRST
        or mechanicId == Timeline.BLOCK_LINE_P1_SECOND
        or mechanicId == Timeline.BLOCK_LINE_P3
    then
        return L.ULATEK_BLOCK_LINE_CALLOUT
    end
    return L.ULATEK_WRETCH_AOE_CALLOUT
end

---@param mechanicId UlatekMechanicId
function Internals.HideMechanicCallout(mechanicId)
    -- One checkbox owns prepare, damage-amp, potion-prepare, and Bloodlust callouts.
    if mechanicId == Timeline.DAMAGE_AMP then
        callouts:DismissKeys(DAMAGE_AMP_KEYS)
        return
    end
    -- One checkbox owns both the warden-pull and pull-line callouts.
    if mechanicId == Timeline.P2_PULL_LINE then
        callouts:DismissKeys(P2_PULL_LINE_KEYS)
        return
    end
    -- One checkbox owns both the egg-pickup and egg-deposit callouts.
    if mechanicId == Timeline.P2_BIG_EGGS then
        callouts:DismissKeys(P2_BIG_EGGS_KEYS)
        return
    end
    -- One checkbox owns Serpent's Bite and its P3 platform soak callouts.
    if mechanicId == Timeline.P3_SERPENTS_BITE then
        callouts:DismissKeys(P3_SERPENTS_BITE_KEYS)
        return
    end
    if mechanicId == Timeline.P25_SOAK then
        soakTimelineUi.Stop()
    end
    if mechanicId == Timeline.P2_SERPENT_INTERRUPT then
        callouts:DismissOverlay()
        return
    end
    callouts:Dismiss(mechanicId)
end

local function ClearCallouts()
    waveCalloutExpiresAt = nil
    currentWaveHitIndex = nil
    callouts:Clear()
end

---@param mechanicId UlatekMechanicId
---@param expiresAt number
---@param hitIndex integer|nil
---@param difficultyID integer|nil
---@param textOverride string|nil
local function ShowCallout(mechanicId, expiresAt, hitIndex, difficultyID, textOverride)
    if not IsMechanicEnabled(mechanicId) then
        return
    end
    local isWave = mechanicId == Timeline.CAUSTIC_WAVES
    if isWave and hitIndex then
        currentWaveHitIndex = hitIndex
    end
    callouts:Show({
        key = mechanicId,
        text = textOverride
            or (isWave and WaveCalloutText(currentWaveHitIndex) or CalloutText(mechanicId, hitIndex, difficultyID)),
        expiresAt = expiresAt,
        appendTimer = true,
        speechRateOffset = isWave and WAVE_SPEECH_RATE_OFFSET or nil,
        voiceCountdown = MECHANIC_VOICE_COUNTDOWN[mechanicId],
    })
    if isWave then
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

---Owns this pull's scheduled mechanic callouts until `pull.scope` is disposed.
---@param pull EncounterPull
function Internals.StartAlerts(pull)
    local schedule = Timeline.GetSchedule(pull.difficultyID)
    if not schedule then
        return
    end
    local now = pull.startTime
    ---@type table<integer, { activateAt: number, expiresAt: number, cancelled: boolean, activated: boolean }>
    local wretchHits = {}
    ---@type integer|nil
    local activeWretchHitIndex = nil

    for _, mechanicId in ipairs(Timeline.MECHANICS) do
        local mechanic = schedule[mechanicId]
        local hits = mechanic.hits
        if #hits > 0 then
            if mechanicId == Timeline.P2_BIG_EGGS_PICKUP then
                hits = { Ulatek:GetP2BigEggsPickupAt() }
            elseif mechanicId == Timeline.P2_BIG_EGGS_DEPOSIT then
                hits = { Ulatek:GetP2BigEggsPickupAt() + Timeline.P2_BIG_EGGS_DEPOSIT_LEAD }
            end
        end
        for index = 1, #hits do
            local hitElapsed = hits[index]
            local hold = Timeline.CalloutHoldAfterHit(mechanicId, index)
            local expiresAt = pull:ToWallTime(hitElapsed + hold)
            if expiresAt > now then
                local capturedMechanicId = mechanicId
                local capturedIndex = index
                local difficultyID = pull.difficultyID
                if mechanicId == Timeline.WRETCH_AOE then
                    local activateElapsed = hitElapsed - mechanic.leadTime
                    local hitState = {
                        activateAt = pull:ToWallTime(activateElapsed),
                        expiresAt = expiresAt,
                        cancelled = false,
                        activated = false,
                    }
                    wretchHits[index] = hitState
                    pull:At(activateElapsed, function()
                        if hitState.cancelled then
                            return
                        end
                        hitState.activated = true
                        activeWretchHitIndex = capturedIndex
                        ShowCallout(capturedMechanicId, hitState.expiresAt, capturedIndex, difficultyID)
                    end)
                elseif mechanicId == Timeline.BLOCK_LINE_P1_SECOND then
                    local switchElapsed = hitElapsed - Timeline.BLOCK_LINE_P1_SECOND_SWITCH_LEAD
                    local switchAt = pull:ToWallTime(switchElapsed)
                    if switchAt > now then
                        pull:At(hitElapsed - mechanic.leadTime, function()
                            ShowCallout(
                                capturedMechanicId,
                                switchAt,
                                capturedIndex,
                                difficultyID,
                                L.ULATEK_BLOCK_LINE_PREPARE_CALLOUT
                            )
                        end)
                    end
                    pull:At(switchElapsed, function()
                        ShowCallout(
                            capturedMechanicId,
                            expiresAt,
                            capturedIndex,
                            difficultyID,
                            L.ULATEK_BLOCK_LINE_CALLOUT
                        )
                    end)
                else
                    pull:At(hitElapsed - mechanic.leadTime, function()
                        ShowCallout(capturedMechanicId, expiresAt, capturedIndex, difficultyID)
                    end)
                end
            end
        end
    end

    if not pull.isTest and pull.difficultyID == Instance.DIFFICULTY_MYTHIC_RAID then
        local machine = WretchAoe.GetActive()
        if machine then
            pull.scope:Add(machine:OnEvent(function(eventType, entry)
                local byCast = WRETCH_HIT_INDEX[entry.recordId]
                local hitIndex = byCast and byCast[entry.castIndex]
                local hitState = hitIndex and wretchHits[hitIndex]
                if not hitState then
                    return
                end
                if eventType == WretchAoe.EVENTS.PREDICTED then
                    if hitState.cancelled then
                        hitState.cancelled = false
                        local currentTime = Timer.GetTime()
                        if currentTime >= hitState.activateAt and currentTime < hitState.expiresAt then
                            hitState.activated = true
                            activeWretchHitIndex = hitIndex
                            ShowCallout(Timeline.WRETCH_AOE, hitState.expiresAt, hitIndex, pull.difficultyID)
                        end
                    end
                elseif eventType == WretchAoe.EVENTS.CONFIRMED then
                    hitState.expiresAt = entry.estimatedLand
                    if
                        hitState.activated
                        and not hitState.cancelled
                        and activeWretchHitIndex == hitIndex
                        and Ulatek:IsWretchAoeReminderEnabled()
                    then
                        local updated = callouts:UpdateExpiresAt(Timeline.WRETCH_AOE, entry.estimatedLand)
                        if not updated and entry.estimatedLand > Timer.GetTime() then
                            ShowCallout(Timeline.WRETCH_AOE, entry.estimatedLand, hitIndex, pull.difficultyID)
                        end
                    end
                elseif eventType == WretchAoe.EVENTS.CANCELLED then
                    hitState.cancelled = true
                    if activeWretchHitIndex == hitIndex then
                        activeWretchHitIndex = nil
                        callouts:Dismiss(Timeline.WRETCH_AOE)
                    end
                end
            end))
        end
    end

    pull.scope:Add(ClearCallouts)
end

---Records the first yell (left) or raid warning (right) during the Mythic boss pad window.
---@param pull EncounterPull
function Internals.StartBossSurfaceCapture(pull)
    local window = Timeline.GetBossPadWindow(pull.difficultyID)
    if not window then
        return
    end
    ResetBossSurfaceSide()
    local openAt = window.openAt
    local closeAt = window.closeAt + Timeline.PAD_SIGNAL_GRACE

    local function IsCapturing()
        local elapsed = pull:GetElapsed()
        return elapsed >= openAt and elapsed <= closeAt
    end

    ---@param side "left"|"right"
    local function Consider(side)
        if not IsCapturing() or bossSurfaceSide then
            return
        end
        bossSurfaceSide = side
    end

    pull.scope:Subscribe(Chat.OnYellMessage, function()
        Consider(Ulatek.P2_GROUP_LEFT)
    end)
    pull.scope:Subscribe(Chat.OnRaidWarningMessage, function()
        if Ulatek:GetSignalEncoding() ~= Ulatek.SIGNAL_ENCODING_NSRT then
            Consider(Ulatek.P2_GROUP_RIGHT)
        end
    end)
    pull.scope:Subscribe(Chat.OnRaidLeaderMessage, function()
        if Ulatek:GetSignalEncoding() == Ulatek.SIGNAL_ENCODING_NSRT then
            Consider(Ulatek.P2_GROUP_RIGHT)
        end
    end)
    pull.scope:Add(ResetBossSurfaceSide)
end

---Records yell (left) or raid warning (right) during each Mythic wave pad window.
---Each window is independent: a side from one round is not reused for the next.
---@param pull EncounterPull
function Internals.StartWaveSafeSideCapture(pull)
    local windows = Timeline.GetWavePadWindows(pull.difficultyID)
    if #windows == 0 then
        return
    end
    local schedule = Timeline.GetSchedule(pull.difficultyID)
    if not schedule then
        return
    end
    ResetWaveSafeSide()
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
        local elapsed = pull:GetElapsed()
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
        if Timer.GetTime() >= pull:ToWallTime(hitElapsed) then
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

    pull.scope:Subscribe(Chat.OnYellMessage, function()
        Consider(Ulatek.P2_GROUP_LEFT)
    end)
    pull.scope:Subscribe(Chat.OnRaidWarningMessage, function()
        Consider(Ulatek.P2_GROUP_RIGHT)
    end)
    pull.scope:Add(ResetWaveSafeSide)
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
---@param pull EncounterPull
function Internals.StartGatewayAlert(pull)
    if pull.difficultyID ~= Instance.DIFFICULTY_MYTHIC_RAID then
        return
    end
    local expiresAt = pull:ToWallTime(Timeline.P2_GATEWAY_AT + Timeline.P2_GATEWAY_COUNTDOWN)
    local function ShowGateway()
        if not Ulatek:IsP2GatewayReminderEnabled() then
            return
        end
        callouts:Show({
            key = Timeline.P2_GATEWAY,
            text = GatewayCalloutText(),
            expiresAt = expiresAt,
            appendTimer = true,
        })
    end
    pull:At(Timeline.P2_GATEWAY_AT, ShowGateway)
    pull.scope:Add(function()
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

local function SoakCalloutText(isFirst, fromCorner, toCorner)
    local icon = SoakMarkerIcon(toCorner)
    if isFirst then
        return L.ULATEK_P25_SOAK_GO:format(icon)
    end
    assert(fromCorner, "Soak travel callout needs a previous corner")
    local walk, steps = Ulatek.CornerWalk(fromCorner, toCorner)
    if walk == "clockwise" then
        return DirectionMarkup(Assets.Textures.CLOCKWISE) .. L.ULATEK_P25_SOAK_CLOCKWISE:format(steps, icon)
    end
    if walk == "counterClockwise" then
        return DirectionMarkup(Assets.Textures.COUNTER_CLOCKWISE)
            .. L.ULATEK_P25_SOAK_COUNTER_CLOCKWISE:format(steps, icon)
    end
    return L.ULATEK_P25_SOAK_DIAGONAL:format(icon)
end

---@param corner integer
---@return string
local function SoakPrepareCalloutText(corner)
    local icon = SoakMarkerIcon(corner)
    if bossSurfaceSide then
        return L.ULATEK_P25_SOAK_PREPARE_CLOCK:format(icon, Ulatek.CornerClockHour(corner, bossSurfaceSide))
    end
    return L.ULATEK_P25_SOAK_PREPARE:format(icon)
end

---@param corner integer
---@param expiresAt number
local function ShowSoakPrepareCallout(corner, expiresAt)
    if not Ulatek:IsP25SoakReminderEnabled() then
        return
    end
    callouts:Show({
        key = Timeline.P25_SOAK,
        text = SoakPrepareCalloutText(corner),
        expiresAt = expiresAt,
        appendTimer = true,
    })
end

---@param isFirst boolean
---@param fromCorner integer|nil
---@param toCorner integer
---@param expiresAt number
local function ShowSoakCallout(isFirst, fromCorner, toCorner, expiresAt)
    if not Ulatek:IsP25SoakReminderEnabled() then
        return
    end
    callouts:Show({
        key = Timeline.P25_SOAK,
        text = SoakCalloutText(isFirst, fromCorner, toCorner),
        expiresAt = expiresAt,
        appendTimer = true,
    })
end

---Shows the pre-signal staging callout after the 2nd damage amp, listens for the first-hit commander signal, then shows this player's remaining soak callouts.
---@param pull EncounterPull
function Internals.StartP25SoakAlert(pull)
    local window = Timeline.GetMarkersPadWindow(pull.difficultyID)
    if not window then
        return
    end
    local openAt = window.openAt
    local closeAt = window.closeAt + Timeline.PAD_SIGNAL_GRACE
    local firstCorner = nil

    local prepareExpiresAt = pull:ToWallTime(Timeline.P25_SOAK_HITS[1])
    pull:At(Timeline.P25_SOAK_PREPARE_AT, function()
        if firstCorner then
            return
        end
        local corner = Timeline.P25_SOAK_PREPARE_CORNERS[Ulatek:GetP25SoakGroup()]
        ShowSoakPrepareCallout(corner, prepareExpiresAt)
    end)

    local lastHitAt = Timeline.P25_SOAK_HITS[#Timeline.P25_SOAK_HITS]
    pull:At(SoakTimeline.START_AT, function()
        if not Ulatek:IsP25SoakReminderEnabled() then
            return
        end
        local assignedHits = firstCorner and SoakTimeline.AssignedHitsForGroup(Ulatek:GetP25SoakGroup(), firstCorner)
            or nil
        soakTimelineUi.Start(pull:ToWallTime(SoakTimeline.START_AT), pull.rate, assignedHits)
    end)
    pull:At(lastHitAt, function()
        soakTimelineUi.Stop()
    end)

    local function IsCapturing()
        local elapsed = pull:GetElapsed()
        return elapsed >= openAt and elapsed <= closeAt
    end

    ---@param corner integer
    local function ScheduleOwnedHits(corner)
        local order = Timeline.P25_SOAK_ORDERS[corner]
        local owned = Timeline.P25_SOAK_GROUP_HITS[corner][Ulatek:GetP25SoakGroup()]
        local hits = Timeline.P25_SOAK_HITS
        local now = Timer.GetTime()
        local currentElapsed = pull:GetElapsed()
        for index = 1, #owned do
            local hitIndex = owned[index]
            local expiresAt = pull:ToWallTime(hits[hitIndex])
            if expiresAt > now then
                local startAt = now
                local showElapsed = currentElapsed
                if index > 1 then
                    local previousElapsed = hits[owned[index - 1]]
                    local previousAt = pull:ToWallTime(previousElapsed)
                    if previousAt > startAt then
                        startAt = previousAt
                        showElapsed = previousElapsed
                    end
                end
                if startAt < expiresAt then
                    local fromCorner = nil
                    if index > 1 then
                        fromCorner = order[owned[index - 1]]
                    end
                    local capturedFirst = index == 1
                    local capturedFrom = fromCorner
                    local capturedTo = order[hitIndex]
                    pull:At(showElapsed, function()
                        ShowSoakCallout(capturedFirst, capturedFrom, capturedTo, expiresAt)
                    end)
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
        if Ulatek:IsP25SoakReminderEnabled() then
            soakTimelineUi.SetAssignedHits(SoakTimeline.AssignedHitsForGroup(Ulatek:GetP25SoakGroup(), corner))
        end
        ScheduleOwnedHits(corner)
    end

    pull.scope:Subscribe(Chat.OnYellMessage, function()
        Consider(Timeline.GetP25SoakSignalCorners(Ulatek:GetSignalEncoding()).yell)
    end)
    pull.scope:Subscribe(Chat.OnRaidWarningMessage, function()
        Consider(Timeline.GetP25SoakSignalCorners(Ulatek:GetSignalEncoding()).raidWarning)
    end)
    pull.scope:Subscribe(Chat.OnRaidLeaderMessage, function()
        Consider(Timeline.GetP25SoakSignalCorners(Ulatek:GetSignalEncoding()).raidLeader)
    end)
    pull.scope:Add(function()
        Internals.HideMechanicCallout(Timeline.P25_SOAK)
    end)
end

---@param kickNumber integer
---@return string|nil
local function SerpentInterruptCalloutText(kickNumber)
    local byNumber = {
        [1] = L.ULATEK_P2_SERPENT_INTERRUPT_CALLOUT_1,
        [2] = L.ULATEK_P2_SERPENT_INTERRUPT_CALLOUT_2,
        [3] = L.ULATEK_P2_SERPENT_INTERRUPT_CALLOUT_3,
        [4] = L.ULATEK_P2_SERPENT_INTERRUPT_CALLOUT_4,
        [5] = L.ULATEK_P2_SERPENT_INTERRUPT_CALLOUT_5,
    }
    return byNumber[kickNumber]
end

---Tracks focused Feathered Serpent casts in Phase 2 (Heroic and Mythic) and shows a conditional overlay callout.
---@param pull EncounterPull
function Internals.StartSerpentInterrupt(pull)
    if pull.isTest or not SerpentInterrupt.GetWindow(pull.difficultyID) then
        return
    end
    SerpentInterrupt.Start(pull, {
        onCastStart = function(alert)
            if not Ulatek:IsP2SerpentInterruptReminderEnabled() then
                return
            end
            local text = SerpentInterruptCalloutText(alert.kickNumber)
            if not text then
                return
            end
            callouts:ShowOverlay({
                key = Timeline.P2_SERPENT_INTERRUPT,
                text = text,
                duration = alert.duration,
                appendTimer = true,
                priority = CalloutManager.PRIORITY.CRITICAL,
                muteSpeech = alert.muteSpeech,
                hideWhen = alert.notInterruptible,
            })
        end,
        onCastEnd = function()
            callouts:DismissOverlay()
        end,
    })
    pull.scope:Add(function()
        callouts:DismissOverlay()
    end)
end

---Schedules tactical-pad wave/boss click windows. Map applies combat-safe visuals.
---@param pull EncounterPull
function Internals.StartPadCallouts(pull)
    local windows = Timeline.GetPadWindows(pull.difficultyID)
    if #windows == 0 then
        return
    end
    for _, window in ipairs(windows) do
        local group = window.group
        pull:At(window.openAt, function()
            padCallouts.SetCalloutGroupActive(group, true)
        end)
        pull:At(window.closeAt, function()
            padCallouts.SetCalloutGroupActive(group, false)
        end)
    end
    pull.scope:Add(function()
        padCallouts.ResetCalloutGroups()
    end)
end

---Pad windows, signal capture, and every mechanic callout for this pull.
---Pad test and a live encounter both start here so a new callout is wired once.
---@param pull EncounterPull
function Internals.StartPull(pull)
    Internals.StartPadCallouts(pull)
    Internals.StartWaveSafeSideCapture(pull)
    Internals.StartBossSurfaceCapture(pull)
    Internals.StartAlerts(pull)
    Internals.StartGatewayAlert(pull)
    Internals.StartP25SoakAlert(pull)
end

local function NotifyEncounterChanged()
    if Ulatek.OnEncounterChanged then
        Ulatek:OnEncounterChanged()
    end
end

-- Pull ends dispose the pull scope, so this delay must live outside that scope.
local AUTO_RELEASE_DELAY = 0.5

---@type table|nil
local autoReleaseTimer = nil

function Internals.CancelPendingAutoRelease()
    local timer = autoReleaseTimer
    if not timer then
        return
    end
    autoReleaseTimer = nil
    timer:Cancel()
end

Internals.Encounter:SetHandlers({
    onPullStart = function(pull)
        if pull.isTest then
            pull.scope:Add(function()
                padTestUi.OnEnded()
            end)
            Internals.StartPull(pull)
            return
        end
        NotifyEncounterChanged()
        if Ulatek:IsTailLocatorEnabled() then
            tailBeamUi.StartCombat(Timeline.GetTailLocatorDuration(pull.difficultyID))
            pull.scope:Add(Internals.StopTailLocatorCombat)
        end
        if pull.difficultyID == Instance.DIFFICULTY_MYTHIC_RAID then
            WretchAoe.Start(pull)
        end
        Internals.StartSerpentInterrupt(pull)
        Internals.StartSerpentsBiteCallout(pull)
        Internals.StartSerpentsBiteHighlight(pull)
        Internals.StartPull(pull)
    end,
    onPullEnd = function(pull)
        if pull.isTest then
            return
        end
        NotifyEncounterChanged()
    end,
    onEncounterEnd = function()
        Internals.CancelPendingAutoRelease()
        if not Ulatek:IsAutoReleaseEnabled() then
            return
        end
        autoReleaseTimer = Timer.NewTimer(AUTO_RELEASE_DELAY, function()
            autoReleaseTimer = nil
            if not Ulatek:IsAutoReleaseEnabled() then
                return
            end
            Player.ReleaseSpirit()
        end)
    end,
})

---Ends the 3x pad preview. Safe to call when no test is running.
function Ulatek:EndPadTest()
    Internals.Encounter:StopTestPull()
end

---Whether the pad preview timeline is running.
---@return boolean
function Ulatek:IsPadTestActive()
    return Internals.Encounter:IsTestPullActive()
end

---Starts (or restarts) the Mythic pad click windows at the saved test rate.
function Ulatek:StartPadTest()
    Internals.Encounter:StartTestPull({
        difficultyID = Instance.DIFFICULTY_MYTHIC_RAID,
        rate = Ulatek:GetTacticalPadTestRate(),
        duration = Timeline.PAD_TEST_DURATION,
        tickInterval = 0.05,
        onTick = function(elapsed, duration, rate)
            padTestUi.OnTick(elapsed, duration, rate)
        end,
        onFinished = function()
            padTestUi.OnFinished()
        end,
    })
end

---Starts watching this boss fight. Called from OnEnable.
function Ulatek:ListenForEncounter()
    Internals.Encounter:Enable()
end

---Releases spirit shortly after this boss's encounter ends. Called from OnEnable.
function Ulatek:ListenForAutoRelease()
    Internals.Encounter:Enable()
end
