-- AuraContainer collect-souls callout while standing in the Coiled Altar room.
local _, ns = ...
local Internals = ns.Modules.Internals("CoiledAltar")
local Assets = ns.Assets
local Instance = ns.Api.Instance
local L = ns.L

local CoiledAltar = ns.Modules.Get("CoiledAltar")

local SPELL_ID = 1286837
local SLOT_KEY = "CoiledAltarCollectSouls"
-- Exact GetSubZoneText values for the boss room (enUS / zhCN).
local ROOM_SUBZONES = {
    ["The Coiled Altar"] = true,
    ["盘卷祭坛"] = true,
}

CoiledAltar.COLLECT_SOULS_SPELL_ID = SPELL_ID

---@return boolean
function Internals.IsAtCoiledAltarRoom()
    return ROOM_SUBZONES[Instance.GetSubZoneText()] == true
end

---@return string|nil
---@return string|nil
local function CollectSoulsSounds()
    local apply = Assets.LocaleAudioPath("collect_your_souls")
    local remove = Assets.LocaleAudioPath("soul_collected")
    if apply == nil or remove == nil then
        return nil, nil
    end
    return apply, remove
end

---@return CalloutMessageAuraSlot[]|nil
function Internals.CollectSoulsAuraSlots()
    if not CoiledAltar:IsCollectSoulsReminderEnabled() then
        return nil
    end
    if not Internals.IsAtCoiledAltarRoom() then
        return nil
    end
    local sound, removeSound = CollectSoulsSounds()
    return {
        {
            key = SLOT_KEY,
            filter = "HARMFUL|IMPORTANT",
            candidateFilters = {
                isBossAura = true,
                isFromPlayerOrPlayerPet = false,
                maxDuration = 20,
            },
            spellID = SPELL_ID,
            message = L.COILED_ALTAR_COLLECT_SOULS_CALLOUT,
            appendTimer = true,
            showStacks = true,
            sound = sound,
            removeSound = removeSound,
        },
    }
end

function Internals.SyncCollectSoulsCallout()
    local callout = ns.Callout and ns.Callout.Ensure and ns.Callout.Ensure()
    if not callout or type(callout.SetAuraSlots) ~= "function" then
        return
    end
    callout:SetAuraSlots(Internals.CollectSoulsAuraSlots())
end

---Registers the aura callout while the player is in the boss room. Called from OnEnable.
function CoiledAltar:ListenForCollectSouls()
    Instance.OnEnteringWorld(Internals.SyncCollectSoulsCallout)
    Instance.OnZoneChangedIndoors(Internals.SyncCollectSoulsCallout)
    Instance.OnZoneChangedNewArea(Internals.SyncCollectSoulsCallout)
    Internals.SyncCollectSoulsCallout()
end
