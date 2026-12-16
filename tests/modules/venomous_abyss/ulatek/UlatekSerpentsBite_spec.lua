local Loader = require("helpers.loader")

describe("Ulatek Volatile Purge aura callout", function()
    local ns, Module, Instance, Player, Encounter, Timer
    local registeredSlots
    local registerCount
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
        registeredSlots = {}
        registerCount = 0
        slotVisibility = {}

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
        ns.Modules.Start(ns.Database.Load(nil))
        Module = ns.Modules.Get("Ulatek")
        Instance = ns.Api.Instance
        Player = ns.Api.Player
        Encounter = ns.Api.Encounter
        Timer = ns.Api.Timer
        Module:ListenForEncounter()
        Module:ListenForSerpentsBite()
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
            isBossAura = true,
            isFromPlayerOrPlayerPet = false,
            maxDuration = 8,
        }, slot.candidateFilters)
        assert.equals(ns.L.ULATEK_P3_SERPENTS_BITE_VOLATILE_PURGE_CALLOUT, slot.message)
        assert.is_true(slot.appendTimer)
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

        -- Window 1: 410s - 430s
        Timer.Advance(409)
        assert.is_false(slotVisibility.UlatekSerpentsBiteVolatilePurge)
        Timer.Advance(1)
        assert.is_true(slotVisibility.UlatekSerpentsBiteVolatilePurge)
        Timer.Advance(20)
        assert.is_false(slotVisibility.UlatekSerpentsBiteVolatilePurge)

        -- Window 2: 475s - 495s
        Timer.Advance(45)
        assert.is_true(slotVisibility.UlatekSerpentsBiteVolatilePurge)
        Timer.Advance(20)
        assert.is_false(slotVisibility.UlatekSerpentsBiteVolatilePurge)

        -- Window 3: 578s - 598s
        Timer.Advance(83)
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

        -- Window 1: 394s - 414s
        Timer.Advance(393)
        assert.is_false(slotVisibility.UlatekSerpentsBiteVolatilePurge)
        Timer.Advance(1)
        assert.is_true(slotVisibility.UlatekSerpentsBiteVolatilePurge)
        Timer.Advance(20)
        assert.is_false(slotVisibility.UlatekSerpentsBiteVolatilePurge)

        -- Window 2: 465s - 485s
        Timer.Advance(51)
        assert.is_true(slotVisibility.UlatekSerpentsBiteVolatilePurge)
        Timer.Advance(20)
        assert.is_false(slotVisibility.UlatekSerpentsBiteVolatilePurge)

        -- Window 3: 505s - 525s
        Timer.Advance(20)
        assert.is_true(slotVisibility.UlatekSerpentsBiteVolatilePurge)
        Timer.Advance(20)
        assert.is_false(slotVisibility.UlatekSerpentsBiteVolatilePurge)

        -- Window 4: 562s - 582s
        Timer.Advance(37)
        assert.is_true(slotVisibility.UlatekSerpentsBiteVolatilePurge)

        -- Encounter end mid-window hides immediately.
        Encounter.FireEnd(Module.ENCOUNTER_ID, "Ulatek", Instance.DIFFICULTY_HEROIC_RAID, 20, 0)
        assert.is_false(slotVisibility.UlatekSerpentsBiteVolatilePurge)
    end)
end)
