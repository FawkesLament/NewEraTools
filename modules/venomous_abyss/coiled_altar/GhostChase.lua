-- Tracks Coiled Altar P2/P3 phase state, room binding policy, and aura sound for the ghost-chase vignette.
local _, ns = ...
local Internals = ns.Modules.Internals("CoiledAltar")
local Assets = ns.Assets
local Aura = ns.Api.Aura

local CoiledAltar = ns.Modules.Get("CoiledAltar")

local UNIT = "player"
local GROUP_KEY = "CoiledAltarGhostChase"
local FILTER = "HARMFUL|!PLAYER|!CROWD_CONTROL|IMPORTANT"
local MAX_COUNT = 1
local PER_ROW = 1
local PHASE_P2 = "P2"
local PHASE_P3 = "P3"
local SPELL_ID = 1285911
local SOUND_AUDIO_ID = "watch_your_ghost"

CoiledAltar.GHOST_CHASE_SPELL_ID = SPELL_ID

---@class CoiledAltarGhostChaseAuraSpec
---@field unit string
---@field groupKey string
---@field filter string
---@field showDebuffs boolean
---@field showBuffs boolean
---@field maxCount integer
---@field perRow integer
---@field candidateFilters table

local phaseActive = false
---@type integer|nil
local registeredSoundID = nil
---@type string|nil
local registeredSoundPath = nil
local pendingSoundSync = false
---@type fun()|nil
local restrictionUnsub = nil

local function UnsubscribeRestriction()
    if restrictionUnsub then
        local unsub = restrictionUnsub
        restrictionUnsub = nil
        unsub()
    end
end

local SyncAuraSound

local function DeferSoundSyncUntilUnrestricted()
    pendingSoundSync = true
    if restrictionUnsub then
        return
    end
    if type(Aura.OnRestrictionChanged) == "function" then
        restrictionUnsub = Aura.OnRestrictionChanged(function()
            if pendingSoundSync and (type(Aura.CanModifyAuraSounds) ~= "function" or Aura.CanModifyAuraSounds()) then
                UnsubscribeRestriction()
                SyncAuraSound()
            end
        end)
    end
end

---@return string|nil
local function DesiredAuraSound()
    if not Internals.ShouldBindGhostChase() then
        return nil
    end
    return Assets.LocaleAudioPath(SOUND_AUDIO_ID)
end

SyncAuraSound = function()
    pendingSoundSync = false
    local desired = DesiredAuraSound()
    local canModify = type(Aura.CanModifyAuraSounds) ~= "function" or Aura.CanModifyAuraSounds()
    local deferred = false

    if registeredSoundID ~= nil and registeredSoundPath ~= desired then
        if not canModify then
            deferred = true
        elseif type(Aura.RemoveAuraSound) == "function" then
            if Aura.RemoveAuraSound(registeredSoundID) then
                registeredSoundID = nil
                registeredSoundPath = nil
            else
                deferred = true
            end
        else
            registeredSoundID = nil
            registeredSoundPath = nil
        end
    end

    if desired ~= nil and registeredSoundID == nil then
        if not canModify then
            deferred = true
        elseif type(Aura.AddAuraSound) == "function" then
            local soundID = Aura.AddAuraSound(SPELL_ID, desired, UNIT, Aura.SOUND_TRIGGER_ADDED)
            if soundID ~= nil then
                registeredSoundID = soundID
                registeredSoundPath = desired
            else
                deferred = true
            end
        end
    end

    if deferred then
        DeferSoundSyncUntilUnrestricted()
    else
        UnsubscribeRestriction()
    end
end

---@param phase CoiledAltarPhase|nil
---@return boolean
local function IsActivePhase(phase)
    return phase == PHASE_P2 or phase == PHASE_P3
end

---Fresh AuraContainer binding spec for the ghost-chase debuff (engine may mutate candidateFilters).
---@return CoiledAltarGhostChaseAuraSpec
function Internals.GhostChaseAuraSpec()
    return {
        unit = UNIT,
        groupKey = GROUP_KEY,
        filter = FILTER,
        showDebuffs = true,
        showBuffs = false,
        maxCount = MAX_COUNT,
        perRow = PER_ROW,
        candidateFilters = {
            isBossAura = true,
            isBossOrRoleAura = true,
            isFromPlayerOrPlayerPet = false,
        },
    }
end

---@return VignetteAlertConfig
function Internals.BuildGhostChaseVignetteConfig()
    return {
        color = CoiledAltar:GetGhostChaseVignetteColor(),
        vignette = {
            maxAlpha = CoiledAltar:GetGhostChaseVignetteMaxAlpha(),
            pulseDuration = CoiledAltar:GetGhostChaseVignettePulseDuration(),
        },
    }
end

---True when the ghost-chase AuraContainer should be bound to the player (before or during combat in the boss room).
---@return boolean
function Internals.ShouldBindGhostChase()
    if not CoiledAltar:IsGhostChaseReminderEnabled() then
        return false
    end
    return Internals.Encounter:IsInRoom() or Internals.Encounter:IsPullActive()
end

---True when the ghost-chase vignette child should be shown whenever the bound AuraContainer detects the debuff.
---@return boolean
function Internals.ShouldShowGhostChaseVignette()
    return CoiledAltar:IsGhostChaseReminderEnabled() and phaseActive
end

function Internals.SyncGhostChase()
    SyncAuraSound()
    if CoiledAltar.OnGhostChaseStateChanged then
        CoiledAltar:OnGhostChaseStateChanged()
    end
end

---Tracks P2/P3 phase activation for the active pull until `pull.scope` is disposed.
---@param pull EncounterPull
---@param phases PhaseMachine
function Internals.StartGhostChase(pull, phases)
    phaseActive = IsActivePhase(phases:GetPhase())
    Internals.SyncGhostChase()
    pull.scope:Add(phases:OnChanged(function(current)
        local nextActive = IsActivePhase(current and current.phase)
        if nextActive ~= phaseActive then
            phaseActive = nextActive
            Internals.SyncGhostChase()
        end
    end))
    pull.scope:Add(function()
        phaseActive = false
        Internals.SyncGhostChase()
    end)
end

---Binds the ghost-chase AuraContainer upon entering the boss room. Called from OnEnable.
function CoiledAltar:ListenForGhostChase()
    Internals.Encounter:OnRoomChanged(function()
        Internals.SyncGhostChase()
    end)
    Internals.SyncGhostChase()
end
