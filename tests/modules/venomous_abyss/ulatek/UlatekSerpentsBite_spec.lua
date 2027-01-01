local Loader = require("helpers.loader")

describe("Ulatek Serpent's Bite aura bindings", function()
    local ns, Module, Instance, Player, Encounter, Timer, Client, Combat, GameEvents
    local savedGlobals
    local registeredSlots
    local registerCount
    local slotVisibility
    local boundHighlightRules
    local highlightBindCount
    local highlightUnbindCalls
    local highlightCancelUnbindCount
    local addedSounds
    local removedSounds
    local nextSoundID
    local soundRestricted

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
        Instance.subZoneText = "Hallway"
        Instance.FireZoneChangedIndoors()
    end

    before_each(function()
        registeredSlots = {}
        registerCount = 0
        slotVisibility = {}
        boundHighlightRules = {}
        highlightBindCount = 0
        highlightUnbindCalls = {}
        highlightCancelUnbindCount = 0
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
        ns.Callout = {
            Ensure = function()
                return {
                    RegisterAuraSlot = function(_, slot)
                        registerCount = registerCount + 1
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
        ns.RaidFrameHighlight = {
            BindAuraRule = function(key, slotConfig, options)
                highlightBindCount = highlightBindCount + 1
                boundHighlightRules[key] = {
                    slotConfig = slotConfig,
                    options = options,
                    visible = options == nil or options.visible ~= false,
                    color = options and options.color or nil,
                }
                return true
            end,
            UnbindAuraRule = function(key, options)
                highlightUnbindCalls[#highlightUnbindCalls + 1] = { key = key, options = options }
                local delay = type(options) == "table" and options.delay or nil
                if delay and delay > 0 then
                    if boundHighlightRules[key] then
                        boundHighlightRules[key].visible = false
                        boundHighlightRules[key].pendingUnbind = true
                    end
                    return
                end
                boundHighlightRules[key] = nil
            end,
            CancelAuraRuleUnbind = function(key)
                highlightCancelUnbindCount = highlightCancelUnbindCount + 1
                if boundHighlightRules[key] then
                    boundHighlightRules[key].pendingUnbind = nil
                end
            end,
            HasAuraRule = function(key)
                return boundHighlightRules[key] ~= nil
            end,
            SetAuraRuleVisible = function(key, visible)
                if boundHighlightRules[key] then
                    boundHighlightRules[key].visible = visible == true
                end
            end,
            SetAuraRuleColor = function(key, color)
                if boundHighlightRules[key] then
                    boundHighlightRules[key].color = color
                end
            end,
        }
        assert(loadfile("ui/raid_frame_highlight/_RoomBinding.lua"))(Loader.ADDON_NAME, ns)
        ns.Modules.Start(ns.Database.Load(nil))
        Module = ns.Modules.Get("Ulatek")
        Instance = ns.Api.Instance
        Player = ns.Api.Player
        Encounter = ns.Api.Encounter
        Timer = ns.Api.Timer
        Client = ns.Api.Client
        Combat = ns.Api.Combat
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

    it("does not duplicate room listeners when ListenForSerpentsBite is called again", function()
        Module:ListenForSerpentsBite()
        registerCount = 0

        EnterRoom("The Tomb of Ula'tek", nil, Instance.DIFFICULTY_MYTHIC_RAID)
        assert.equals(1, registerCount)

        LeaveRoom()
        assert.is_nil(registeredSlots.UlatekSerpentsBiteVolatilePurge)
    end)

    it("pre-binds Volatile Purge aura callout on Heroic and Mythic for all roles and unbinds on leave or disable", function()
        Player.role = "TANK"
        EnterRoom("The Tomb of Ula'tek", nil, Instance.DIFFICULTY_HEROIC_RAID)

        local slot = registeredSlots.UlatekSerpentsBiteVolatilePurge
        assert.equals("table", type(slot))
        assert.equals("HARMFUL", slot.filter)
        assert.same({
            isBossOrRoleAura = false,
            isFromPlayerOrPlayerPet = false,
            canApplyAura = false,
            maxDuration = 8,
        }, slot.candidateFilters)
        assert.equals(ns.L.ULATEK_P3_SERPENTS_BITE_VOLATILE_PURGE_CALLOUT, slot.message)
        assert.is_true(slot.appendTimer)
        assert.equals(ns.Api.Aura.SORT_METHOD.DEFAULT, slot.sortMethod)
        assert.equals(ns.Api.Aura.SORT_DIRECTION.NORMAL, slot.sortDirection)
        assert.is_false(slotVisibility.UlatekSerpentsBiteVolatilePurge)

        EnterRoom("The Tomb of Ula'tek", nil, Instance.DIFFICULTY_MYTHIC_RAID)
        assert.equals("table", type(registeredSlots.UlatekSerpentsBiteVolatilePurge))

        EnterRoom("The Tomb of Ula'tek", nil, 14)
        assert.is_nil(registeredSlots.UlatekSerpentsBiteVolatilePurge)

        EnterRoom("The Tomb of Ula'tek", nil, Instance.DIFFICULTY_HEROIC_RAID)
        assert.equals("table", type(registeredSlots.UlatekSerpentsBiteVolatilePurge))

        Module:SetP3SerpentsBiteReminderEnabled(false)
        assert.is_nil(registeredSlots.UlatekSerpentsBiteVolatilePurge)

        Module:SetP3SerpentsBiteReminderEnabled(true)
        assert.equals("table", type(registeredSlots.UlatekSerpentsBiteVolatilePurge))

        LeaveRoom()
        assert.is_nil(registeredSlots.UlatekSerpentsBiteVolatilePurge)
    end)

    it("activates Volatile Purge aura callout windows on Mythic and clears on encounter end", function()
        Player.role = "DAMAGER"
        EnterRoom("The Tomb of Ula'tek", nil, Instance.DIFFICULTY_MYTHIC_RAID)

        Encounter.FireStart(Module.ENCOUNTER_ID, "Ulatek", Instance.DIFFICULTY_MYTHIC_RAID, 20)
        assert.is_false(slotVisibility.UlatekSerpentsBiteVolatilePurge)

        -- Window 1 (anchor 6:42.6 = 402.6s): 400.6s - 425.6s
        Timer.Advance(400.5)
        assert.is_false(slotVisibility.UlatekSerpentsBiteVolatilePurge)
        Timer.Advance(0.1)
        assert.is_true(slotVisibility.UlatekSerpentsBiteVolatilePurge)
        Timer.Advance(25)
        assert.is_false(slotVisibility.UlatekSerpentsBiteVolatilePurge)

        -- Window 2 (anchor 7:46.6 = 466.6s): 464.6s - 489.6s
        Timer.Advance(39)
        assert.is_true(slotVisibility.UlatekSerpentsBiteVolatilePurge)
        Timer.Advance(25)
        assert.is_false(slotVisibility.UlatekSerpentsBiteVolatilePurge)

        -- Window 3 (anchor 9:30.6 = 570.6s): 568.6s - 593.6s
        Timer.Advance(79)
        assert.is_true(slotVisibility.UlatekSerpentsBiteVolatilePurge)

        -- Toggle off/on mid-window
        Module:SetP3SerpentsBiteReminderEnabled(false)
        assert.is_false(slotVisibility.UlatekSerpentsBiteVolatilePurge)
        Module:SetP3SerpentsBiteReminderEnabled(true)
        assert.is_true(slotVisibility.UlatekSerpentsBiteVolatilePurge)

        -- Encounter end mid-window hides immediately.
        Encounter.FireEnd(Module.ENCOUNTER_ID, "Ulatek", Instance.DIFFICULTY_MYTHIC_RAID, 20, 0)
        assert.is_false(slotVisibility.UlatekSerpentsBiteVolatilePurge)
    end)

    it("activates Volatile Purge aura callout windows on Heroic and clears on encounter end", function()
        Player.role = "TANK"
        EnterRoom("The Tomb of Ula'tek", nil, Instance.DIFFICULTY_HEROIC_RAID)

        Encounter.FireStart(Module.ENCOUNTER_ID, "Ulatek", Instance.DIFFICULTY_HEROIC_RAID, 20)
        assert.is_false(slotVisibility.UlatekSerpentsBiteVolatilePurge)

        -- Window 1 (anchor 6:32.7 = 392.7s): 390.7s - 415.7s
        Timer.Advance(390.6)
        assert.is_false(slotVisibility.UlatekSerpentsBiteVolatilePurge)
        Timer.Advance(0.1)
        assert.is_true(slotVisibility.UlatekSerpentsBiteVolatilePurge)
        Timer.Advance(25)
        assert.is_false(slotVisibility.UlatekSerpentsBiteVolatilePurge)

        -- Window 2 (anchor 7:43.6 = 463.6s): 461.6s - 486.6s
        Timer.Advance(45.9)
        assert.is_true(slotVisibility.UlatekSerpentsBiteVolatilePurge)
        Timer.Advance(25)
        assert.is_false(slotVisibility.UlatekSerpentsBiteVolatilePurge)

        -- Window 3 (anchor 8:20.7 = 500.7s): 498.7s - 523.7s
        Timer.Advance(12.1)
        assert.is_true(slotVisibility.UlatekSerpentsBiteVolatilePurge)
        Timer.Advance(25)
        assert.is_false(slotVisibility.UlatekSerpentsBiteVolatilePurge)

        -- Window 4 (anchor 9:20.7 = 560.7s): 558.7s - 583.7s
        Timer.Advance(35)
        assert.is_true(slotVisibility.UlatekSerpentsBiteVolatilePurge)

        -- Encounter end mid-window hides immediately.
        Encounter.FireEnd(Module.ENCOUNTER_ID, "Ulatek", Instance.DIFFICULTY_HEROIC_RAID, 20, 0)
        assert.is_false(slotVisibility.UlatekSerpentsBiteVolatilePurge)
    end)

    it("binds target-mark and Volatile Purge aura sounds in the boss room and unbinds on leave or disable", function()
        assert.equals(0, #addedSounds)

        EnterRoom("The Tomb of Ula'tek", nil, Instance.DIFFICULTY_HEROIC_RAID)
        assert.equals(2, #addedSounds)
        assert.equals(0, addedSounds[1].trigger)
        assert.equals(1293046, addedSounds[1].soundInfo.spellID)
        assert.equals("player", addedSounds[1].soundInfo.unitToken)
        assert.equals(
            "Interface\\AddOns\\NewEraTools\\media\\audio\\zhCN_on_you.ogg",
            addedSounds[1].soundInfo.soundFileName
        )
        assert.equals(0, addedSounds[2].trigger)
        assert.equals(1312967, addedSounds[2].soundInfo.spellID)
        assert.equals("player", addedSounds[2].soundInfo.unitToken)
        assert.equals(
            "Interface\\AddOns\\NewEraTools\\media\\audio\\zhCN_spread_defensive.ogg",
            addedSounds[2].soundInfo.soundFileName
        )

        -- Switching difficulties while in the boss room keeps the same sounds registered without re-adding.
        EnterRoom("The Tomb of Ula'tek", nil, Instance.DIFFICULTY_MYTHIC_RAID)
        assert.equals(2, #addedSounds)
        assert.equals(0, #removedSounds)

        -- Toggling the reminder off and on unbinds and rebinds.
        Module:SetP3SerpentsBiteReminderEnabled(false)
        assert.same({ 1, 2 }, removedSounds)

        Module:SetP3SerpentsBiteReminderEnabled(true)
        assert.equals(4, #addedSounds)

        -- Leaving the boss room unbinds the sounds.
        LeaveRoom()
        assert.same({ 1, 2, 3, 4 }, removedSounds)
    end)

    it("omits target-mark and Volatile Purge aura sounds when the current locale ships no audio", function()
        Client.locale = "enUS"
        EnterRoom("The Tomb of Ula'tek", nil, Instance.DIFFICULTY_MYTHIC_RAID)
        assert.equals("table", type(registeredSlots.UlatekSerpentsBiteVolatilePurge))
        assert.equals(0, #addedSounds)
        assert.equals(0, #removedSounds)
    end)

    it("defers aura sound removal while restricted and completes when restrictions lift", function()
        EnterRoom("The Tomb of Ula'tek", nil, Instance.DIFFICULTY_MYTHIC_RAID)
        assert.equals(2, #addedSounds)

        soundRestricted = true
        Module:SetP3SerpentsBiteReminderEnabled(false)
        assert.equals(0, #removedSounds)

        soundRestricted = false
        GameEvents.Fire("ADDON_RESTRICTION_STATE_CHANGED")
        assert.same({ 1, 2 }, removedSounds)
    end)

    it("binds Serpent's Bite raid-frame highlight on Mythic/Heroic when enabled and updates color in place", function()
        -- Disabled by default: entering room does not bind.
        EnterRoom("The Tomb of Ula'tek", nil, Instance.DIFFICULTY_MYTHIC_RAID)
        assert.is_nil(boundHighlightRules.UlatekSerpentsBiteHighlight)

        Module:SetSerpentsBiteHighlightEnabled(true)
        local rule = boundHighlightRules.UlatekSerpentsBiteHighlight
        assert.equals("table", type(rule))
        assert.equals(1, highlightBindCount)
        assert.equals("HARMFUL", rule.slotConfig.filter)
        assert.same({
            isFromPlayerOrPlayerPet = false,
            isBossOrRoleAura = false,
            maxDuration = 20,
        }, rule.slotConfig.candidateFilters)
        assert.is_false(rule.options.includeParty)
        assert.is_false(rule.visible)
        assert.is_nil(rule.color)

        -- Color updates modify the bound rule in place without rebinding.
        Module:SetSerpentsBiteHighlightColor({ r = 0.2, g = 0.9, b = 0.4 })
        assert.equals(1, highlightBindCount)
        assert.same({ r = 0.2, g = 0.9, b = 0.4 }, rule.color)

        Module:ResetSerpentsBiteHighlightColor()
        assert.equals(1, highlightBindCount)
        assert.is_nil(rule.color)

        -- Normal difficulty unbinds immediately; Heroic rebinds.
        EnterRoom("The Tomb of Ula'tek", nil, 14)
        assert.is_nil(boundHighlightRules.UlatekSerpentsBiteHighlight)

        EnterRoom("The Tomb of Ula'tek", nil, Instance.DIFFICULTY_HEROIC_RAID)
        assert.equals("table", type(boundHighlightRules.UlatekSerpentsBiteHighlight))
        assert.equals(2, highlightBindCount)

        -- Leaving room within the same Heroic/Mythic raid requests a delayed unbind instead of tearing down.
        LeaveRoom()
        local lastUnbind = highlightUnbindCalls[#highlightUnbindCalls]
        assert.equals("UlatekSerpentsBiteHighlight", lastUnbind.key)
        assert.is_true(type(lastUnbind.options) == "table" and lastUnbind.options.delay == 90)
        assert.is_true(boundHighlightRules.UlatekSerpentsBiteHighlight ~= nil)
        assert.is_true(boundHighlightRules.UlatekSerpentsBiteHighlight.pendingUnbind)

        -- Re-entering the room cancels the delayed unbind and reuses the bound rule without rebinding.
        local cancelsBefore = highlightCancelUnbindCount
        EnterRoom("The Tomb of Ula'tek", nil, Instance.DIFFICULTY_HEROIC_RAID)
        assert.equals(2, highlightBindCount)
        assert.equals(cancelsBefore + 1, highlightCancelUnbindCount)
        assert.is_nil(boundHighlightRules.UlatekSerpentsBiteHighlight.pendingUnbind)

        -- Leaving the instance unbinds immediately.
        Instance.info.instanceID = 0
        Instance.subZoneText = ""
        Instance.FireEnteringWorld()
        assert.is_nil(boundHighlightRules.UlatekSerpentsBiteHighlight)

        -- Disabling the feature while in the room unbinds immediately.
        EnterRoom("The Tomb of Ula'tek", nil, Instance.DIFFICULTY_MYTHIC_RAID)
        assert.is_true(boundHighlightRules.UlatekSerpentsBiteHighlight ~= nil)
        Module:SetSerpentsBiteHighlightEnabled(false)
        assert.is_nil(boundHighlightRules.UlatekSerpentsBiteHighlight)
    end)

    it("defers Serpent's Bite highlight bind during combat lockdown until combat ends", function()
        EnterRoom("The Tomb of Ula'tek", nil, Instance.DIFFICULTY_MYTHIC_RAID)
        Combat.inCombat = true

        Module:SetSerpentsBiteHighlightEnabled(true)
        assert.is_nil(boundHighlightRules.UlatekSerpentsBiteHighlight)

        Combat.inCombat = false
        Combat.FireLeave()
        assert.equals("table", type(boundHighlightRules.UlatekSerpentsBiteHighlight))
        assert.is_false(boundHighlightRules.UlatekSerpentsBiteHighlight.visible)
    end)

    it("shows Serpent's Bite highlight only during per-wave P3 windows and hides on pull end", function()
        Module:SetSerpentsBiteHighlightEnabled(true)

        -- Mythic: wave 1 [400.6, 420.6], wave 2 [464.6, 484.6], wave 3 [568.6, 588.6].
        EnterRoom("The Tomb of Ula'tek", nil, Instance.DIFFICULTY_MYTHIC_RAID)
        Encounter.FireStart(Module.ENCOUNTER_ID, "Ulatek", Instance.DIFFICULTY_MYTHIC_RAID, 20)
        assert.is_false(boundHighlightRules.UlatekSerpentsBiteHighlight.visible)

        Timer.Advance(400.5)
        assert.is_false(boundHighlightRules.UlatekSerpentsBiteHighlight.visible)
        Timer.Advance(0.2)
        assert.is_true(boundHighlightRules.UlatekSerpentsBiteHighlight.visible)
        Timer.Advance(20)
        assert.is_false(boundHighlightRules.UlatekSerpentsBiteHighlight.visible)

        -- Wave 2 opens at 464.6s and hides on pull end before closing.
        Timer.Advance(44)
        assert.is_true(boundHighlightRules.UlatekSerpentsBiteHighlight.visible)
        Encounter.FireEnd(Module.ENCOUNTER_ID, "Ulatek", Instance.DIFFICULTY_MYTHIC_RAID, 20, 0)
        assert.is_false(boundHighlightRules.UlatekSerpentsBiteHighlight.visible)

        -- Heroic: wave 1 [390.7, 410.7].
        EnterRoom("The Tomb of Ula'tek", nil, Instance.DIFFICULTY_HEROIC_RAID)
        Encounter.FireStart(Module.ENCOUNTER_ID, "Ulatek", Instance.DIFFICULTY_HEROIC_RAID, 20)
        assert.is_false(boundHighlightRules.UlatekSerpentsBiteHighlight.visible)

        Timer.Advance(390.6)
        assert.is_false(boundHighlightRules.UlatekSerpentsBiteHighlight.visible)
        Timer.Advance(0.2)
        assert.is_true(boundHighlightRules.UlatekSerpentsBiteHighlight.visible)
        Timer.Advance(20)
        assert.is_false(boundHighlightRules.UlatekSerpentsBiteHighlight.visible)

        Encounter.FireEnd(Module.ENCOUNTER_ID, "Ulatek", Instance.DIFFICULTY_HEROIC_RAID, 20, 1)
        assert.is_false(boundHighlightRules.UlatekSerpentsBiteHighlight.visible)
    end)
end)
