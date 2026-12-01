local Loader = require("helpers.loader")

describe("CoiledAltar collect souls", function()
    local ns, Module, Internals, Instance, Client
    local lastSlots

    local function StubCallout()
        lastSlots = "unset"
        ns.Callout = {
            Ensure = function()
                return {
                    SetAuraSlots = function(_, slots)
                        lastSlots = slots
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
        Instance.subZoneText = ""
        Instance.FireZoneChangedIndoors()
    end

    before_each(function()
        ns = Loader.Load()
        ns.Modules.Start(ns.Database.Load(nil))
        Module = ns.Modules.Get("CoiledAltar")
        Internals = ns.Modules.Internals("CoiledAltar")
        Instance = ns.Api.Instance
        Client = ns.Api.Client
        StubCallout()
        Module:ListenForCollectSouls()
    end)

    it("does not register an aura slot until the reminder is on in the boss room", function()
        assert.is_nil(lastSlots)
        Module:SetCollectSoulsReminderEnabled(true)
        assert.is_nil(lastSlots)
        EnterRoom("The Coiled Altar")
        assert.equals(1, #lastSlots)
        assert.equals("CoiledAltarCollectSouls", lastSlots[1].key)
    end)

    it("registers in both localized room names", function()
        Module:SetCollectSoulsReminderEnabled(true)
        EnterRoom("盘卷祭坛")
        assert.equals(ns.L.COILED_ALTAR_COLLECT_SOULS_CALLOUT, lastSlots[1].message)
        EnterRoom("The Coiled Altar")
        assert.equals(ns.L.COILED_ALTAR_COLLECT_SOULS_CALLOUT, lastSlots[1].message)
        EnterRoom("The Tomb of Ula'tek")
        assert.is_nil(lastSlots)
        EnterRoom("The Coiled Altar", 0)
        assert.is_nil(lastSlots)
        assert.is_false(Internals.Encounter:IsInRoom())
    end)

    it("matches the boss debuff with stacks, timer, and sounds when the locale ships audio", function()
        Module:SetCollectSoulsReminderEnabled(true)
        EnterRoom("The Coiled Altar")
        local slot = lastSlots[1]
        assert.equals("HARMFUL|IMPORTANT", slot.filter)
        assert.equals(Module.COLLECT_SOULS_SPELL_ID, slot.spellID)
        assert.equals(1286837, slot.spellID)
        assert.same({
            isBossAura = true,
            isFromPlayerOrPlayerPet = false,
            maxDuration = 20,
        }, slot.candidateFilters)
        assert.is_true(slot.appendTimer)
        assert.is_true(slot.showStacks)
        assert.equals(ns.L.COILED_ALTAR_COLLECT_SOULS_CALLOUT, slot.message)
        assert.equals(
            "Interface\\AddOns\\NewEraTools\\media\\audio\\zhCN_collect_your_souls.mp3",
            slot.sound
        )
        assert.equals("Interface\\AddOns\\NewEraTools\\media\\audio\\zhCN_soul_collected.mp3", slot.removeSound)
    end)

    it("omits sounds when the current locale has no audio files", function()
        Client.locale = "enUS"
        Module:SetCollectSoulsReminderEnabled(true)
        EnterRoom("The Coiled Altar")
        assert.is_nil(lastSlots[1].sound)
        assert.is_nil(lastSlots[1].removeSound)
    end)

    it("clears the aura slot when leaving the room or turning the reminder off", function()
        Module:SetCollectSoulsReminderEnabled(true)
        EnterRoom("盘卷祭坛")
        assert.equals(1, #lastSlots)
        LeaveRoom()
        assert.is_nil(lastSlots)
        EnterRoom("盘卷祭坛")
        assert.equals(1, #lastSlots)
        Module:SetCollectSoulsReminderEnabled(false)
        assert.is_nil(lastSlots)
    end)
end)
