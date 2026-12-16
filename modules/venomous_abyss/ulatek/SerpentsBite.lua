-- Binds the engine-managed aura sound for Ulatek's Serpent's Bite debuff while in the boss room.
local _, ns = ...
local Internals = ns.Modules.Internals("Ulatek")
local Assets = ns.Assets
local Aura = ns.Api.Aura
local AuraSoundBinding = ns.AuraSoundBinding

local Ulatek = ns.Modules.Get("Ulatek")

local SPELL_ID = 1288879
local SOUND_AUDIO_ID = "circle_on_you"

Ulatek.SERPENTS_BITE_DEBUFF_SPELL_ID = SPELL_ID

local listening = false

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

function Internals.SyncSerpentsBiteSound()
    auraSound:Sync()
end

---Binds the Serpent's Bite debuff aura sound upon entering the boss room. Called from OnEnable.
function Ulatek:ListenForSerpentsBite()
    if not listening then
        listening = true
        Internals.Encounter:OnRoomChanged(function()
            auraSound:Sync()
        end)
    end
    auraSound:Sync()
end
