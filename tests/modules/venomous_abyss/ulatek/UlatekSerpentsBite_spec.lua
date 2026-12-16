local Loader = require("helpers.loader")

describe("Ulatek Serpent's Bite aura sound", function()
    local ns, Module, Instance, Client, GameEvents
    local savedGlobals
    local addedSounds
    local removedSounds
    local nextSoundID
    local soundRestricted

    local function EnterRoom(name, instanceID)
        Instance.info.instanceID = instanceID == nil and ns.PanelGroups.VENOMOUS_ABYSS.instanceID or instanceID
        Instance.subZoneText = name or "The Tomb of Ula'tek"
        Instance.FireZoneChangedIndoors()
    end

    local function LeaveRoom()
        Instance.info.instanceID = ns.PanelGroups.VENOMOUS_ABYSS.instanceID
        Instance.subZoneText = ""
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
        Module = ns.Modules.Get("Ulatek")
        Instance = ns.Api.Instance
        Client = ns.Api.Client
        GameEvents = ns.Api.GameEvents
        Module:ListenForEncounter()
        Module:ListenForSerpentsBite()
    end)

    after_each(function()
        if savedGlobals then
            _G.C_UnitAuras = savedGlobals.C_UnitAuras
            _G.C_RestrictedActions = savedGlobals.C_RestrictedActions
            savedGlobals = nil
        end
    end)

    it("registers AddAuraSound for debuff 1288879 in the boss room and removes it on leave", function()
        assert.is_true(Module:IsP3SerpentsBiteReminderEnabled())
        assert.equals(0, #addedSounds)

        EnterRoom("The Tomb of Ula'tek")
        assert.equals(1, #addedSounds)
        assert.equals(0, addedSounds[1].trigger)
        assert.equals(1288879, addedSounds[1].soundInfo.spellID)
        assert.equals("player", addedSounds[1].soundInfo.unitToken)
        assert.equals(
            "Interface\\AddOns\\NewEraTools\\media\\audio\\zhCN_circle_on_you.ogg",
            addedSounds[1].soundInfo.soundFileName
        )

        LeaveRoom()
        assert.same({ 1 }, removedSounds)

        EnterRoom("乌拉特克之墓")
        assert.equals(2, #addedSounds)
        assert.equals(1288879, addedSounds[2].soundInfo.spellID)
    end)

    it("binds and unbinds when toggling the Serpent's Bite reminder inside the boss room", function()
        Module:SetP3SerpentsBiteReminderEnabled(false)
        EnterRoom("The Tomb of Ula'tek")
        assert.equals(0, #addedSounds)

        Module:SetP3SerpentsBiteReminderEnabled(true)
        assert.equals(1, #addedSounds)
        assert.equals(0, #removedSounds)

        Module:SetP3SerpentsBiteReminderEnabled(false)
        assert.same({ 1 }, removedSounds)
    end)

    it("does not register AddAuraSound when the current locale has no audio file", function()
        Client.locale = "enUS"
        EnterRoom("The Tomb of Ula'tek")
        assert.equals(0, #addedSounds)
        assert.equals(0, #removedSounds)
    end)

    it("defers AddAuraSound and RemoveAuraSound while restricted and completes when restrictions lift", function()
        soundRestricted = true
        EnterRoom("The Tomb of Ula'tek")
        assert.equals(0, #addedSounds)

        soundRestricted = false
        GameEvents.Fire("ADDON_RESTRICTION_STATE_CHANGED")
        assert.equals(1, #addedSounds)

        soundRestricted = true
        Module:SetP3SerpentsBiteReminderEnabled(false)
        assert.equals(0, #removedSounds)

        soundRestricted = false
        GameEvents.Fire("ADDON_RESTRICTION_STATE_CHANGED")
        assert.same({ 1 }, removedSounds)
    end)

    it("does not duplicate room listeners or sound registrations when ListenForSerpentsBite is called again", function()
        Module:ListenForSerpentsBite()
        EnterRoom("The Tomb of Ula'tek")
        assert.equals(1, #addedSounds)

        Module:ListenForSerpentsBite()
        assert.equals(1, #addedSounds)

        LeaveRoom()
        assert.same({ 1 }, removedSounds)
    end)
end)
