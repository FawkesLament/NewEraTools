-- Binds Ulatek's Serpent's Bite aura sound and Mythic time-windowed aura callout while in the boss room.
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
local MAX_DURATION = 20
local ROLE_TANK = "TANK"
local SIDE_FRONT_LEFT = "frontLeft"
local SIDE_FRONT_RIGHT = "frontRight"
local SLOT_KEY_FRONT_LEFT = "UlatekSerpentsBiteFrontLeft"
local SLOT_KEY_FRONT_RIGHT = "UlatekSerpentsBiteFrontRight"

Ulatek.SERPENTS_BITE_DEBUFF_SPELL_ID = SPELL_ID

local listening = false
---@type "frontLeft"|"frontRight"|nil
local activeSide = nil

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
        maxDuration = MAX_DURATION,
        isBossOrRoleAura = false,
    }
end

---@return CalloutMessage|nil
local function GetCallout()
    return ns.Callout and ns.Callout.Ensure and ns.Callout.Ensure() or nil
end

---@return boolean
local function ShouldBindCallout()
    if not Ulatek:IsP3SerpentsBiteReminderEnabled() then
        return false
    end
    if Player.GetRole() == ROLE_TANK then
        return false
    end
    return Internals.Encounter:IsInRoom(Instance.DIFFICULTY_MYTHIC_RAID)
end

---@param side "frontLeft"|"frontRight"
---@return boolean
local function IsSideVisible(side)
    return activeSide == side and Ulatek:IsP3SerpentsBiteReminderEnabled() and Player.GetRole() ~= ROLE_TANK
end

local function SyncCalloutVisibility()
    local callout = GetCallout()
    if not callout or type(callout.SetAuraSlotVisible) ~= "function" then
        return
    end
    callout:SetAuraSlotVisible(SLOT_KEY_FRONT_LEFT, IsSideVisible(SIDE_FRONT_LEFT))
    callout:SetAuraSlotVisible(SLOT_KEY_FRONT_RIGHT, IsSideVisible(SIDE_FRONT_RIGHT))
end

local function SyncCalloutBinding()
    local callout = GetCallout()
    if not callout then
        return
    end
    if ShouldBindCallout() then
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
end

function Internals.SyncSerpentsBite()
    auraSound:Sync()
    SyncCalloutBinding()
    SyncCalloutVisibility()
end

---Schedules Mythic P3 Serpent's Bite aura callout visibility windows for this pull.
---@param pull EncounterPull
function Internals.StartSerpentsBiteCallout(pull)
    local windows = Timeline.GetSerpentsBiteCalloutWindows(pull.difficultyID)
    if #windows == 0 then
        return
    end
    activeSide = nil
    SyncCalloutVisibility()
    for index = 1, #windows do
        local window = windows[index]
        local side = window.side
        pull:At(window.openAt, function()
            activeSide = side
            SyncCalloutVisibility()
        end)
        pull:At(window.closeAt, function()
            if activeSide == side then
                activeSide = nil
                SyncCalloutVisibility()
            end
        end)
    end
    pull.scope:Add(function()
        activeSide = nil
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
