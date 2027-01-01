-- Binds Ulatek's P3 Serpent's Bite target-mark aura sound and follow-up Volatile Purge callout while in the boss room.
local _, ns = ...
local Internals = ns.Modules.Internals("Ulatek")
local Assets = ns.Assets
local Aura = ns.Api.Aura
local AuraSoundBinding = ns.AuraSoundBinding
local Instance = ns.Api.Instance
local L = ns.L

local Ulatek = ns.Modules.Get("Ulatek")
local Timeline = Internals.Timeline

local AURA_FILTER = "HARMFUL"
local VOLATILE_PURGE_MAX_DURATION = 8
local HIGHLIGHT_MAX_DURATION = 20
local SLOT_KEY_VOLATILE_PURGE = "UlatekSerpentsBiteVolatilePurge"
local RULE_KEY_HIGHLIGHT = "UlatekSerpentsBiteHighlight"
local SUPPORTED_DIFFICULTIES = {
    Instance.DIFFICULTY_MYTHIC_RAID,
    Instance.DIFFICULTY_HEROIC_RAID,
}
-- Target-mark aura applied 5.5s early on the targeted player as a Serpent's Bite warning.
local TARGET_MARK_SPELL_ID = 1293046
local TARGET_MARK_SOUND_AUDIO_ID = "on_you"
-- Volatile Purge follow-up aura applied when Serpent's Bite is soaked/purged.
local VOLATILE_PURGE_SPELL_ID = 1312967
local VOLATILE_PURGE_SOUND_AUDIO_ID = "spread_defensive"

Ulatek.SERPENTS_BITE_TARGET_MARK_SPELL_ID = TARGET_MARK_SPELL_ID
Ulatek.SERPENTS_BITE_VOLATILE_PURGE_SPELL_ID = VOLATILE_PURGE_SPELL_ID

local listening = false
---@type integer|nil
local activeHighlightWindow = nil
---@type RaidFrameHighlightRoomRule|nil
local highlightRule = nil
---@type integer|nil
local activeVolatilePurgeWindow = nil

---Fresh candidateFilters table for the Volatile Purge follow-up DoT.
---@return table
local function VolatilePurgeCandidateFilters()
    return {
        isBossOrRoleAura = false,
        isFromPlayerOrPlayerPet = false,
        canApplyAura = false,
        maxDuration = VOLATILE_PURGE_MAX_DURATION,
    }
end

---@return CalloutMessage|nil
local function GetCallout()
    return ns.Callout and ns.Callout.Ensure and ns.Callout.Ensure() or nil
end

---Fresh candidateFilters table for the Serpent's Bite raid-frame highlight DoT.
---@return table
local function HighlightCandidateFilters()
    return {
        isFromPlayerOrPlayerPet = false,
        isBossOrRoleAura = false,
        maxDuration = HIGHLIGHT_MAX_DURATION,
    }
end

---@return boolean
local function IsInSupportedDifficultyRoom()
    return Internals.Encounter:IsInRoom(Instance.DIFFICULTY_MYTHIC_RAID)
        or Internals.Encounter:IsInRoom(Instance.DIFFICULTY_HEROIC_RAID)
end

---@return boolean
local function ShouldBindAuraSound()
    return Ulatek:IsP3SerpentsBiteReminderEnabled() and Internals.Encounter:IsInRoom()
end

---@return boolean
local function ShouldBindVolatilePurgeCallout()
    return Ulatek:IsP3SerpentsBiteReminderEnabled() and IsInSupportedDifficultyRoom()
end

---@return RaidFrameHighlightRoomRule|nil
local function EnsureHighlightRule()
    if highlightRule then
        return highlightRule
    end
    local highlight = ns.RaidFrameHighlight
    if not highlight or type(highlight.CreateRoomRule) ~= "function" then
        return nil
    end
    highlightRule = highlight.CreateRoomRule({
        key = RULE_KEY_HIGHLIGHT,
        encounter = Internals.Encounter,
        difficulties = SUPPORTED_DIFFICULTIES,
        isEnabled = function()
            return Ulatek:IsSerpentsBiteHighlightEnabled()
        end,
        isVisible = function()
            return activeHighlightWindow ~= nil
        end,
        getColor = function()
            return Ulatek:GetSerpentsBiteHighlightColor()
        end,
        buildSlotConfig = function()
            return {
                filter = AURA_FILTER,
                candidateFilters = HighlightCandidateFilters(),
            }
        end,
        includeParty = false,
    })
    return highlightRule
end

local function SyncHighlightVisibility()
    local rule = EnsureHighlightRule()
    if rule then
        rule:SyncVisibility()
    end
end

local targetMarkSound = AuraSoundBinding.New({
    spellID = TARGET_MARK_SPELL_ID,
    unit = Aura.UNIT_PLAYER,
    trigger = Aura.SOUND_TRIGGER_ADDED,
    getSound = function()
        if not ShouldBindAuraSound() then
            return nil
        end
        return Assets.LocaleAudioPath(TARGET_MARK_SOUND_AUDIO_ID)
    end,
})

local volatilePurgeSound = AuraSoundBinding.New({
    spellID = VOLATILE_PURGE_SPELL_ID,
    unit = Aura.UNIT_PLAYER,
    trigger = Aura.SOUND_TRIGGER_ADDED,
    getSound = function()
        if not ShouldBindAuraSound() then
            return nil
        end
        return Assets.LocaleAudioPath(VOLATILE_PURGE_SOUND_AUDIO_ID)
    end,
})

---@return boolean
local function IsVolatilePurgeVisible()
    return activeVolatilePurgeWindow ~= nil and Ulatek:IsP3SerpentsBiteReminderEnabled()
end

local function SyncCalloutVisibility()
    local callout = GetCallout()
    if not callout or type(callout.SetAuraSlotVisible) ~= "function" then
        return
    end
    callout:SetAuraSlotVisible(SLOT_KEY_VOLATILE_PURGE, IsVolatilePurgeVisible())
end

local function SyncCalloutBinding()
    local callout = GetCallout()
    if not callout then
        return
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
                sortMethod = Aura.SORT_METHOD.DEFAULT,
                sortDirection = Aura.SORT_DIRECTION.NORMAL,
            })
        end
    elseif type(callout.UnregisterAuraSlot) == "function" then
        callout:UnregisterAuraSlot(SLOT_KEY_VOLATILE_PURGE)
    end
end

function Internals.SyncSerpentsBiteHighlight()
    local rule = EnsureHighlightRule()
    if rule then
        rule:Sync()
    end
end

function Internals.SyncSerpentsBite()
    targetMarkSound:Sync()
    volatilePurgeSound:Sync()
    SyncCalloutBinding()
    SyncCalloutVisibility()
    Internals.SyncSerpentsBiteHighlight()
end

---Schedules P3 Serpent's Bite raid-frame highlight visibility windows for this pull.
---@param pull EncounterPull
function Internals.StartSerpentsBiteHighlight(pull)
    local windows = Timeline.GetSerpentsBiteHighlightWindows(pull.difficultyID)
    if #windows == 0 then
        return
    end
    activeHighlightWindow = nil
    SyncHighlightVisibility()
    for index = 1, #windows do
        local window = windows[index]
        local windowIndex = index
        pull:At(window.openAt, function()
            activeHighlightWindow = windowIndex
            SyncHighlightVisibility()
        end)
        pull:At(window.closeAt, function()
            if activeHighlightWindow == windowIndex then
                activeHighlightWindow = nil
                SyncHighlightVisibility()
            end
        end)
    end
    pull.scope:Add(function()
        activeHighlightWindow = nil
        SyncHighlightVisibility()
    end)
end

---Schedules P3 Volatile Purge aura callout visibility windows for this pull.
---@param pull EncounterPull
function Internals.StartSerpentsBiteCallout(pull)
    local volatilePurgeWindows = Timeline.GetVolatilePurgeCalloutWindows(pull.difficultyID)
    if #volatilePurgeWindows == 0 then
        return
    end
    activeVolatilePurgeWindow = nil
    SyncCalloutVisibility()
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
        activeVolatilePurgeWindow = nil
        SyncCalloutVisibility()
    end)
end

---Binds the P3 Serpent's Bite target-mark aura sound and Volatile Purge callout upon entering the boss room. Called from OnEnable.
function Ulatek:ListenForSerpentsBite()
    if not listening then
        listening = true
        Internals.Encounter:OnRoomChanged(function()
            Internals.SyncSerpentsBite()
        end)
    end
    Internals.SyncSerpentsBite()
end
