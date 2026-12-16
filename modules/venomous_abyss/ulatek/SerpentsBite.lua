-- Binds Ulatek's Serpent's Bite aura sound and time-windowed aura callouts (stack + Volatile Purge) while in the boss room.
local _, ns = ...
local Internals = ns.Modules.Internals("Ulatek")
local Assets = ns.Assets
local Aura = ns.Api.Aura
local AuraSoundBinding = ns.AuraSoundBinding
local Instance = ns.Api.Instance
local L = ns.L
local Player = ns.Api.Player

local Ulatek = ns.Modules.Get("Ulatek")
local Timeline = Internals.Timeline

local SPELL_ID = 1288879
local SOUND_AUDIO_ID = "circle_on_you"

local AURA_FILTER = "HARMFUL"
local SERPENTS_BITE_MAX_DURATION = 20
local VOLATILE_PURGE_MAX_DURATION = 8
local ROLE_TANK = "TANK"
local SIDE_FRONT_LEFT = "frontLeft"
local SIDE_FRONT_RIGHT = "frontRight"
local SIDE_CIRCLE = "circle"
local SLOT_KEY_FRONT_LEFT = "UlatekSerpentsBiteFrontLeft"
local SLOT_KEY_FRONT_RIGHT = "UlatekSerpentsBiteFrontRight"
local SLOT_KEY_CIRCLE = "UlatekSerpentsBiteCircle"
local SLOT_KEY_VOLATILE_PURGE = "UlatekSerpentsBiteVolatilePurge"

Ulatek.SERPENTS_BITE_DEBUFF_SPELL_ID = SPELL_ID

local listening = false
---@type "frontLeft"|"frontRight"|"circle"|nil
local activeSide = nil
---@type integer|nil
local activeSerpentsBiteWindow = nil
---@type integer|nil
local activeVolatilePurgeWindow = nil

local auraSound = AuraSoundBinding.New({
    spellID = SPELL_ID,
    unit = Aura.UNIT_PLAYER,
    trigger = Aura.SOUND_TRIGGER_ADDED,
    getSound = function()
        if not Ulatek:IsP3SerpentsBiteReminderEnabled() or not Internals.Encounter:IsInRoom() then
            return nil
        end
        return Assets.LocaleAudioPath(SOUND_AUDIO_ID)
    end,
})

---Fresh candidateFilters table per slot (the engine may mutate the passed table).
---@return table
local function CandidateFilters()
    return {
        isFromPlayerOrPlayerPet = false,
        maxDuration = SERPENTS_BITE_MAX_DURATION,
        isBossOrRoleAura = false,
    }
end

---Fresh candidateFilters table for the Volatile Purge follow-up DoT.
---@return table
local function VolatilePurgeCandidateFilters()
    return {
        isBossAura = true,
        isFromPlayerOrPlayerPet = false,
        maxDuration = VOLATILE_PURGE_MAX_DURATION,
    }
end

---@return CalloutMessage|nil
local function GetCallout()
    return ns.Callout and ns.Callout.Ensure and ns.Callout.Ensure() or nil
end

---@return boolean
local function ShouldBindMythicStackCallout()
    if not Ulatek:IsP3SerpentsBiteReminderEnabled() then
        return false
    end
    if Player.GetRole() == ROLE_TANK then
        return false
    end
    return Internals.Encounter:IsInRoom(Instance.DIFFICULTY_MYTHIC_RAID)
end

---@return boolean
local function ShouldBindHeroicCircleCallout()
    if not Ulatek:IsP3SerpentsBiteReminderEnabled() then
        return false
    end
    if Player.GetRole() == ROLE_TANK then
        return false
    end
    return Internals.Encounter:IsInRoom(Instance.DIFFICULTY_HEROIC_RAID)
end

---@return boolean
local function ShouldBindVolatilePurgeCallout()
    if not Ulatek:IsP3SerpentsBiteReminderEnabled() then
        return false
    end
    return Internals.Encounter:IsInRoom(Instance.DIFFICULTY_MYTHIC_RAID)
        or Internals.Encounter:IsInRoom(Instance.DIFFICULTY_HEROIC_RAID)
end

---@param side "frontLeft"|"frontRight"|"circle"
---@return boolean
local function IsSideVisible(side)
    return activeSide == side and Ulatek:IsP3SerpentsBiteReminderEnabled() and Player.GetRole() ~= ROLE_TANK
end

---@return boolean
local function IsVolatilePurgeVisible()
    return activeVolatilePurgeWindow ~= nil and Ulatek:IsP3SerpentsBiteReminderEnabled()
end

local function SyncCalloutVisibility()
    local callout = GetCallout()
    if not callout or type(callout.SetAuraSlotVisible) ~= "function" then
        return
    end
    callout:SetAuraSlotVisible(SLOT_KEY_FRONT_LEFT, IsSideVisible(SIDE_FRONT_LEFT))
    callout:SetAuraSlotVisible(SLOT_KEY_FRONT_RIGHT, IsSideVisible(SIDE_FRONT_RIGHT))
    callout:SetAuraSlotVisible(SLOT_KEY_CIRCLE, IsSideVisible(SIDE_CIRCLE))
    callout:SetAuraSlotVisible(SLOT_KEY_VOLATILE_PURGE, IsVolatilePurgeVisible())
end

local function SyncCalloutBinding()
    local callout = GetCallout()
    if not callout then
        return
    end
    if ShouldBindMythicStackCallout() then
        if type(callout.RegisterAuraSlot) == "function" then
            callout:RegisterAuraSlot({
                key = SLOT_KEY_FRONT_LEFT,
                filter = AURA_FILTER,
                candidateFilters = CandidateFilters(),
                message = L.ULATEK_P3_SERPENTS_BITE_STACK_FRONT_LEFT_CALLOUT,
                appendTimer = true,
                visible = IsSideVisible(SIDE_FRONT_LEFT),
            })
            callout:RegisterAuraSlot({
                key = SLOT_KEY_FRONT_RIGHT,
                filter = AURA_FILTER,
                candidateFilters = CandidateFilters(),
                message = L.ULATEK_P3_SERPENTS_BITE_STACK_FRONT_RIGHT_CALLOUT,
                appendTimer = true,
                visible = IsSideVisible(SIDE_FRONT_RIGHT),
            })
        end
    elseif type(callout.UnregisterAuraSlot) == "function" then
        callout:UnregisterAuraSlot(SLOT_KEY_FRONT_LEFT)
        callout:UnregisterAuraSlot(SLOT_KEY_FRONT_RIGHT)
    end
    if ShouldBindHeroicCircleCallout() then
        if type(callout.RegisterAuraSlot) == "function" then
            callout:RegisterAuraSlot({
                key = SLOT_KEY_CIRCLE,
                filter = AURA_FILTER,
                candidateFilters = CandidateFilters(),
                message = L.ULATEK_P3_SERPENTS_BITE_CIRCLE_CALLOUT,
                appendTimer = true,
                visible = IsSideVisible(SIDE_CIRCLE),
            })
        end
    elseif type(callout.UnregisterAuraSlot) == "function" then
        callout:UnregisterAuraSlot(SLOT_KEY_CIRCLE)
    end
    if ShouldBindVolatilePurgeCallout() then
        if type(callout.RegisterAuraSlot) == "function" then
            callout:RegisterAuraSlot({
                key = SLOT_KEY_VOLATILE_PURGE,
                filter = AURA_FILTER,
                candidateFilters = VolatilePurgeCandidateFilters(),
                message = L.ULATEK_P3_SERPENTS_BITE_VOLATILE_PURGE_CALLOUT,
                appendTimer = true,
                visible = IsVolatilePurgeVisible(),
            })
        end
    elseif type(callout.UnregisterAuraSlot) == "function" then
        callout:UnregisterAuraSlot(SLOT_KEY_VOLATILE_PURGE)
    end
end

function Internals.SyncSerpentsBite()
    auraSound:Sync()
    SyncCalloutBinding()
    SyncCalloutVisibility()
end

---Schedules P3 Serpent's Bite and Volatile Purge aura callout visibility windows for this pull.
---@param pull EncounterPull
function Internals.StartSerpentsBiteCallout(pull)
    local windows = Timeline.GetSerpentsBiteCalloutWindows(pull.difficultyID)
    local volatilePurgeWindows = Timeline.GetVolatilePurgeCalloutWindows(pull.difficultyID)
    if #windows == 0 and #volatilePurgeWindows == 0 then
        return
    end
    activeSide = nil
    activeSerpentsBiteWindow = nil
    activeVolatilePurgeWindow = nil
    SyncCalloutVisibility()
    for index = 1, #windows do
        local window = windows[index]
        local side = window.side or SIDE_CIRCLE
        local windowIndex = index
        pull:At(window.openAt, function()
            activeSide = side
            activeSerpentsBiteWindow = windowIndex
            SyncCalloutVisibility()
        end)
        pull:At(window.closeAt, function()
            if activeSerpentsBiteWindow == windowIndex then
                activeSide = nil
                activeSerpentsBiteWindow = nil
                SyncCalloutVisibility()
            end
        end)
    end
    for index = 1, #volatilePurgeWindows do
        local window = volatilePurgeWindows[index]
        local windowIndex = index
        pull:At(window.openAt, function()
            activeVolatilePurgeWindow = windowIndex
            SyncCalloutVisibility()
        end)
        pull:At(window.closeAt, function()
            if activeVolatilePurgeWindow == windowIndex then
                activeVolatilePurgeWindow = nil
                SyncCalloutVisibility()
            end
        end)
    end
    pull.scope:Add(function()
        activeSide = nil
        activeSerpentsBiteWindow = nil
        activeVolatilePurgeWindow = nil
        SyncCalloutVisibility()
    end)
end

---Binds the Serpent's Bite debuff aura sound and Mythic aura callout upon entering the boss room. Called from OnEnable.
function Ulatek:ListenForSerpentsBite()
    if not listening then
        listening = true
        Internals.Encounter:OnRoomChanged(function()
            Internals.SyncSerpentsBite()
        end)
        Player.OnChanged(function()
            Internals.SyncSerpentsBite()
        end)
    end
    Internals.SyncSerpentsBite()
end
