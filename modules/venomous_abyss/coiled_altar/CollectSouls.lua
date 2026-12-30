-- AuraContainer collect-souls callout and aura sounds while standing in the Coiled Altar room.
local _, ns = ...
local Internals = ns.Modules.Internals("CoiledAltar")
local Assets = ns.Assets
local Aura = ns.Api.Aura
local AuraSoundBinding = ns.AuraSoundBinding
local L = ns.L

local CoiledAltar = ns.Modules.Get("CoiledAltar")

local SPELL_ID = 1286837
local SLOT_KEY = "CoiledAltarCollectSouls"

CoiledAltar.COLLECT_SOULS_SPELL_ID = SPELL_ID

---@return boolean
local function ShouldBindCollectSouls()
    return CoiledAltar:IsCollectSoulsReminderEnabled() and Internals.Encounter:IsInRoom()
end

---@return string|nil
---@return string|nil
local function CollectSoulsSounds()
    if not ShouldBindCollectSouls() then
        return nil, nil
    end
    local apply = Assets.LocaleAudioPath("collect_your_souls")
    local remove = Assets.LocaleAudioPath("soul_collected")
    if apply == nil or remove == nil then
        return nil, nil
    end
    return apply, remove
end

local applySound = AuraSoundBinding.New({
    spellID = SPELL_ID,
    unit = Aura.UNIT_PLAYER,
    trigger = Aura.SOUND_TRIGGER_ADDED,
    getSound = function()
        local apply = CollectSoulsSounds()
        return apply
    end,
})

local removeSound = AuraSoundBinding.New({
    spellID = SPELL_ID,
    unit = Aura.UNIT_PLAYER,
    trigger = Aura.SOUND_TRIGGER_REMOVED,
    getSound = function()
        local _, remove = CollectSoulsSounds()
        return remove
    end,
})

---@return CalloutMessageAuraSlot
local function BuildCollectSoulsSlot()
    return {
        key = SLOT_KEY,
        filter = "HARMFUL|IMPORTANT",
        candidateFilters = {
            isBossAura = true,
            isFromPlayerOrPlayerPet = false,
            maxDuration = 20,
        },
        message = L.COILED_ALTAR_COLLECT_SOULS_CALLOUT,
        appendTimer = true,
        showStacks = true,
    }
end

function Internals.SyncCollectSoulsCallout()
    applySound:Sync()
    removeSound:Sync()
    local callout = ns.Callout and ns.Callout.Ensure and ns.Callout.Ensure()
    if not callout then
        return
    end
    if ShouldBindCollectSouls() then
        if type(callout.RegisterAuraSlot) == "function" then
            callout:RegisterAuraSlot(BuildCollectSoulsSlot())
        end
    elseif type(callout.UnregisterAuraSlot) == "function" then
        callout:UnregisterAuraSlot(SLOT_KEY)
    end
end

---Registers the aura callout and sounds while the player is in the boss room. Called from OnEnable.
function CoiledAltar:ListenForCollectSouls()
    Internals.Encounter:OnRoomChanged(function()
        Internals.SyncCollectSoulsCallout()
    end)
    Internals.SyncCollectSoulsCallout()
end
