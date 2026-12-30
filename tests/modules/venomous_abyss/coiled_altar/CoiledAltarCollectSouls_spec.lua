local Loader = require("helpers.loader")

describe("CoiledAltar collect souls", function()
    local ns, Module, Internals, Instance, Client, GameEvents
    local savedGlobals
    local registeredSlots
    local addedSounds
    local removedSounds
    local nextSoundID
    local soundRestricted

    local function StubCallout()
        registeredSlots = {}
        ns.Callout = {
            Ensure = function()
                return {
                    RegisterAuraSlot = function(_, slot)
                        registeredSlots[slot.key] = slot
                    end,
                    UnregisterAuraSlot = function(_, key)
                        registeredSlots[key] = nil
                    end,
                }
            end,
        }
    end

    local function EnterRoom(name, instanceID)
        Instance.info.instanceID = instanceID == nil and 3004 or instanceID
        Instance.subZoneText = name
        Instance.FireZoneChangedIndoors()
    end

    local function LeaveRoom()
        Instance.info.instanceID = 3004
        Instance.subZoneText = "Hallway"
        Instance.FireZoneChangedIndoors()
    end

    before_each(function()
        addedSounds = {}
        removedSounds = {}
        nextSoundID = 0
        soundRestricted = false
        savedGlobals = {
            C_UnitAuras = _G.C_UnitAuras,
            C_RestrictedActions = _G.C_RestrictedActions,
        }
        _G.C_UnitAuras = {
            AddAuraSound = function(trigger, soundInfo)
                nextSoundID = nextSoundID + 1
                addedSounds[#addedSounds + 1] = {
                    id = nextSoundID,
                    trigger = trigger,
                    soundInfo = soundInfo,
                }
                return nextSoundID
            end,
            RemoveAuraSound = function(id)
                removedSounds[#removedSounds + 1] = id
            end,
        }
        _G.C_RestrictedActions = {
            IsAddOnRestrictionActive = function()
                return soundRestricted == true
            end,
        }

        ns = Loader.Load()
        ns.Modules.Start(ns.Database.Load(nil))
        Module = ns.Modules.Get("CoiledAltar")
        Internals = ns.Modules.Internals("CoiledAltar")
        Instance = ns.Api.Instance
        Client = ns.Api.Client
        GameEvents = ns.Api.GameEvents
        StubCallout()
        Module:ListenForCollectSouls()
    end)

    after_each(function()
        if savedGlobals then
            _G.C_UnitAuras = savedGlobals.C_UnitAuras
            _G.C_RestrictedActions = savedGlobals.C_RestrictedActions
            savedGlobals = nil
        end
    end)

    it("does not register an aura slot or sounds until the reminder is on in the boss room", function()
        assert.is_nil(registeredSlots.CoiledAltarCollectSouls)
        assert.equals(0, #addedSounds)
        Module:SetCollectSoulsReminderEnabled(true)
        assert.is_nil(registeredSlots.CoiledAltarCollectSouls)
        assert.equals(0, #addedSounds)
        EnterRoom("The Coiled Altar")
        assert.is_true(registeredSlots.CoiledAltarCollectSouls ~= nil)
        assert.equals("CoiledAltarCollectSouls", registeredSlots.CoiledAltarCollectSouls.key)
        assert.equals(2, #addedSounds)
    end)

    it("registers in both localized room names", function()
        Module:SetCollectSoulsReminderEnabled(true)
        EnterRoom("盘卷祭坛")
        assert.equals(ns.L.COILED_ALTAR_COLLECT_SOULS_CALLOUT, registeredSlots.CoiledAltarCollectSouls.message)
        EnterRoom("The Coiled Altar")
        assert.equals(ns.L.COILED_ALTAR_COLLECT_SOULS_CALLOUT, registeredSlots.CoiledAltarCollectSouls.message)
        EnterRoom("The Tomb of Ula'tek")
        assert.is_nil(registeredSlots.CoiledAltarCollectSouls)
        EnterRoom("The Coiled Altar", 0)
        assert.is_nil(registeredSlots.CoiledAltarCollectSouls)
        assert.is_false(Internals.Encounter:IsInRoom())
    end)

    it("matches the boss debuff with stacks, timer, and AuraSoundBinding sounds when the locale ships audio", function()
        Module:SetCollectSoulsReminderEnabled(true)
        EnterRoom("The Coiled Altar")
        local slot = registeredSlots.CoiledAltarCollectSouls
        assert.equals("HARMFUL|IMPORTANT", slot.filter)
        assert.is_nil(slot.spellID)
        assert.same({
            isBossAura = true,
            isFromPlayerOrPlayerPet = false,
            maxDuration = 20,
        }, slot.candidateFilters)
        assert.is_true(slot.appendTimer)
        assert.is_true(slot.showStacks)
        assert.equals(ns.L.COILED_ALTAR_COLLECT_SOULS_CALLOUT, slot.message)
        assert.is_nil(slot.sound)
        assert.is_nil(slot.removeSound)

        assert.equals(2, #addedSounds)
        assert.equals(0, addedSounds[1].trigger)
        assert.equals(1286837, addedSounds[1].soundInfo.spellID)
        assert.equals("player", addedSounds[1].soundInfo.unitToken)
        assert.equals(
            "Interface\\AddOns\\NewEraTools\\media\\audio\\zhCN_collect_your_souls.ogg",
            addedSounds[1].soundInfo.soundFileName
        )
        assert.equals(2, addedSounds[2].trigger)
        assert.equals(1286837, addedSounds[2].soundInfo.spellID)
        assert.equals("player", addedSounds[2].soundInfo.unitToken)
        assert.equals(
            "Interface\\AddOns\\NewEraTools\\media\\audio\\zhCN_soul_collected.ogg",
            addedSounds[2].soundInfo.soundFileName
        )
    end)

    it("omits sounds when the current locale has no audio files", function()
        Client.locale = "enUS"
        Module:SetCollectSoulsReminderEnabled(true)
        EnterRoom("The Coiled Altar")
        assert.is_true(registeredSlots.CoiledAltarCollectSouls ~= nil)
        assert.equals(0, #addedSounds)
        assert.equals(0, #removedSounds)
    end)

    it("clears only its own aura slot and removes sounds when leaving the room or turning the reminder off", function()
        registeredSlots.OtherBossSlot = { key = "OtherBossSlot" }
        Module:SetCollectSoulsReminderEnabled(true)
        EnterRoom("盘卷祭坛")
        assert.is_true(registeredSlots.CoiledAltarCollectSouls ~= nil)
        assert.equals(2, #addedSounds)

        LeaveRoom()
        assert.is_nil(registeredSlots.CoiledAltarCollectSouls)
        assert.is_true(registeredSlots.OtherBossSlot ~= nil)
        assert.same({ 1, 2 }, removedSounds)

        EnterRoom("盘卷祭坛")
        assert.is_true(registeredSlots.CoiledAltarCollectSouls ~= nil)
        assert.equals(4, #addedSounds)

        Module:SetCollectSoulsReminderEnabled(false)
        assert.is_nil(registeredSlots.CoiledAltarCollectSouls)
        assert.is_true(registeredSlots.OtherBossSlot ~= nil)
        assert.same({ 1, 2, 3, 4 }, removedSounds)
    end)

    it("defers sound removal while restricted and completes when restrictions lift", function()
        Module:SetCollectSoulsReminderEnabled(true)
        EnterRoom("The Coiled Altar")
        assert.equals(2, #addedSounds)

        soundRestricted = true
        Module:SetCollectSoulsReminderEnabled(false)
        assert.equals(0, #removedSounds)

        soundRestricted = false
        GameEvents.Fire("ADDON_RESTRICTION_STATE_CHANGED")
        assert.same({ 1, 2 }, removedSounds)
    end)
end)
