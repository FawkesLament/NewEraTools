local Loader = require("helpers.loader")

describe("Ulatek Serpent's Bite aura sound", function()
    local ns, Module, Instance, Client, GameEvents, Player, Encounter, Timer
    local savedGlobals
    local addedSounds
    local removedSounds
    local nextSoundID
    local soundRestricted
    local registeredSlots
    local slotVisibility

    local function EnterRoom(name, instanceID, difficultyID)
        Instance.info.instanceID = instanceID == nil and ns.PanelGroups.VENOMOUS_ABYSS.instanceID or instanceID
        if difficultyID ~= nil then
            Instance.info.difficultyID = difficultyID
        end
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
        registeredSlots = {}
        slotVisibility = {}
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
        ns.Callout = {
            Ensure = function()
                return {
                    RegisterAuraSlot = function(_, slot)
                        registeredSlots[slot.key] = slot
                        if slot.visible ~= nil then
                            slotVisibility[slot.key] = slot.visible == true
                        end
                    end,
                    UnregisterAuraSlot = function(_, key)
                        registeredSlots[key] = nil
                        slotVisibility[key] = false
                    end,
                    SetAuraSlotVisible = function(_, key, visible)
                        slotVisibility[key] = visible == true
                    end,
                }
            end,
        }
        ns.Modules.Start(ns.Database.Load(nil))
        Module = ns.Modules.Get("Ulatek")
        Instance = ns.Api.Instance
        Client = ns.Api.Client
        GameEvents = ns.Api.GameEvents
        Player = ns.Api.Player
        Encounter = ns.Api.Encounter
        Timer = ns.Api.Timer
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

    it("pre-binds Mythic Serpent's Bite aura callout slots in the boss room for non-tanks", function()
        Player.role = "DAMAGER"
        EnterRoom("The Tomb of Ula'tek", nil, Instance.DIFFICULTY_MYTHIC_RAID)

        local left = registeredSlots.UlatekSerpentsBiteFrontLeft
        local right = registeredSlots.UlatekSerpentsBiteFrontRight
        assert.equals("table", type(left))
        assert.equals("table", type(right))
        assert.equals("HARMFUL", left.filter)
        assert.equals("HARMFUL", right.filter)
        assert.same({
            isFromPlayerOrPlayerPet = false,
            maxDuration = 20,
            isBossOrRoleAura = false,
        }, left.candidateFilters)
        assert.same(left.candidateFilters, right.candidateFilters)
        assert.is_true(left.candidateFilters ~= right.candidateFilters)
        assert.equals(ns.L.ULATEK_P3_SERPENTS_BITE_STACK_FRONT_LEFT_CALLOUT, left.message)
        assert.equals(ns.L.ULATEK_P3_SERPENTS_BITE_STACK_FRONT_RIGHT_CALLOUT, right.message)
        assert.is_true(left.appendTimer)
        assert.is_true(right.appendTimer)
        assert.is_false(slotVisibility.UlatekSerpentsBiteFrontLeft)
        assert.is_false(slotVisibility.UlatekSerpentsBiteFrontRight)

        LeaveRoom()
        assert.is_nil(registeredSlots.UlatekSerpentsBiteFrontLeft)
        assert.is_nil(registeredSlots.UlatekSerpentsBiteFrontRight)
    end)

    it("does not bind the aura callout on Heroic, for tanks, or when disabled", function()
        Player.role = "DAMAGER"
        EnterRoom("The Tomb of Ula'tek", nil, Instance.DIFFICULTY_HEROIC_RAID)
        assert.is_nil(registeredSlots.UlatekSerpentsBiteFrontLeft)
        assert.is_nil(registeredSlots.UlatekSerpentsBiteFrontRight)

        EnterRoom("The Tomb of Ula'tek", nil, Instance.DIFFICULTY_MYTHIC_RAID)
        assert.equals("table", type(registeredSlots.UlatekSerpentsBiteFrontLeft))

        Player.role = "TANK"
        Player.FireChanged()
        assert.is_nil(registeredSlots.UlatekSerpentsBiteFrontLeft)
        assert.is_nil(registeredSlots.UlatekSerpentsBiteFrontRight)

        Player.role = "HEALER"
        Player.FireChanged()
        assert.equals("table", type(registeredSlots.UlatekSerpentsBiteFrontLeft))

        Module:SetP3SerpentsBiteReminderEnabled(false)
        assert.is_nil(registeredSlots.UlatekSerpentsBiteFrontLeft)
        assert.is_nil(registeredSlots.UlatekSerpentsBiteFrontRight)
    end)

    it("activates front-left and front-right aura callout windows on Mythic and clears on encounter end", function()
        Player.role = "DAMAGER"
        EnterRoom("The Tomb of Ula'tek", nil, Instance.DIFFICULTY_MYTHIC_RAID)

        Encounter.FireStart(Module.ENCOUNTER_ID, "Ulatek", Instance.DIFFICULTY_MYTHIC_RAID, 20)
        assert.is_false(slotVisibility.UlatekSerpentsBiteFrontLeft)
        assert.is_false(slotVisibility.UlatekSerpentsBiteFrontRight)

        -- Window 1: 400s - 420s -> front-left
        Timer.Advance(399)
        assert.is_false(slotVisibility.UlatekSerpentsBiteFrontLeft)
        Timer.Advance(1)
        assert.is_true(slotVisibility.UlatekSerpentsBiteFrontLeft)
        assert.is_false(slotVisibility.UlatekSerpentsBiteFrontRight)
        Timer.Advance(20)
        assert.is_false(slotVisibility.UlatekSerpentsBiteFrontLeft)

        -- Window 2: 464s - 484s -> front-right
        Timer.Advance(44)
        assert.is_false(slotVisibility.UlatekSerpentsBiteFrontLeft)
        assert.is_true(slotVisibility.UlatekSerpentsBiteFrontRight)
        Timer.Advance(20)
        assert.is_false(slotVisibility.UlatekSerpentsBiteFrontRight)

        -- Window 3: 568s - 588s -> front-left
        Timer.Advance(84)
        assert.is_true(slotVisibility.UlatekSerpentsBiteFrontLeft)
        assert.is_false(slotVisibility.UlatekSerpentsBiteFrontRight)

        -- Encounter end mid-window hides immediately.
        Encounter.FireEnd(Module.ENCOUNTER_ID, "Ulatek", Instance.DIFFICULTY_MYTHIC_RAID, 20, 0)
        assert.is_false(slotVisibility.UlatekSerpentsBiteFrontLeft)
        assert.is_false(slotVisibility.UlatekSerpentsBiteFrontRight)
    end)

    it("hides immediately when toggled off mid-window and skips Heroic pulls", function()
        Player.role = "DAMAGER"
        EnterRoom("The Tomb of Ula'tek", nil, Instance.DIFFICULTY_MYTHIC_RAID)

        Encounter.FireStart(Module.ENCOUNTER_ID, "Ulatek", Instance.DIFFICULTY_MYTHIC_RAID, 20)
        Timer.Advance(405)
        assert.is_true(slotVisibility.UlatekSerpentsBiteFrontLeft)

        Module:SetP3SerpentsBiteReminderEnabled(false)
        assert.is_false(slotVisibility.UlatekSerpentsBiteFrontLeft)

        Module:SetP3SerpentsBiteReminderEnabled(true)
        assert.is_true(slotVisibility.UlatekSerpentsBiteFrontLeft)

        Encounter.FireEnd(Module.ENCOUNTER_ID, "Ulatek", Instance.DIFFICULTY_MYTHIC_RAID, 20, 0)

        -- Heroic pull must not activate any window.
        Encounter.FireStart(Module.ENCOUNTER_ID, "Ulatek", Instance.DIFFICULTY_HEROIC_RAID, 20)
        Timer.Advance(405)
        assert.is_false(slotVisibility.UlatekSerpentsBiteFrontLeft)
        assert.is_false(slotVisibility.UlatekSerpentsBiteFrontRight)
        Encounter.FireEnd(Module.ENCOUNTER_ID, "Ulatek", Instance.DIFFICULTY_HEROIC_RAID, 20, 0)
    end)
end)
