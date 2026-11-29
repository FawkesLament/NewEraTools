local Loader = require("helpers.loader")

local EPSILON = 1e-9

local function AssertNear(expected, actual)
    if math.abs(expected - actual) >= EPSILON then
        error(string.format("expected %.12f, got %.12f", expected, actual), 2)
    end
end

describe("Ulatek", function()
    local Module

    before_each(function()
        local ns = Loader.Load()
        ns.Modules.Start(ns.Database.Load(nil))
        Module = ns.Modules.Get("Ulatek")
    end)

    it("registers with schedule reminders off and P2 reminders on", function()
        assert.is_false(Module == nil)
        assert.equals("table", type(Module.db))
        assert.is_false(Module:IsEggDeadlineReminderEnabled())
        assert.is_false(Module.db.mechanicReminder.eggDeadline)
        assert.is_false(Module:IsCausticWavesReminderEnabled())
        assert.is_false(Module.db.mechanicReminder.causticWaves)
        assert.is_false(Module:IsWretchAoeReminderEnabled())
        assert.is_false(Module.db.mechanicReminder.wretchAoe)
        assert.is_true(Module:IsP2GatewayReminderEnabled())
        assert.is_true(Module.db.mechanicReminder.p2Gateway)
        assert.is_true(Module:IsP25SoakReminderEnabled())
        assert.is_true(Module.db.mechanicReminder.p25Soak)
        assert.is_true(Module:IsDefaultCornerMarkers())
        assert.equals("STAR", Module:GetCornerMarker(1))
        assert.equals(Module.P2_GROUP_LEFT, Module:GetP2Group())
        assert.equals(Module.P25_SOAK_A, Module:GetP25SoakGroup())
    end)

    it("toggles and persists each reminder independently", function()
        Module:SetEggDeadlineReminderEnabled(true)
        assert.is_true(Module:IsEggDeadlineReminderEnabled())
        assert.is_false(Module:IsCausticWavesReminderEnabled())
        assert.is_false(Module:IsWretchAoeReminderEnabled())
        assert.is_true(Module:IsP2GatewayReminderEnabled())
        assert.is_true(Module:IsP25SoakReminderEnabled())

        Module:SetCausticWavesReminderEnabled(true)
        Module:SetWretchAoeReminderEnabled(true)
        Module:SetP2GatewayReminderEnabled(true)
        Module:SetP25SoakReminderEnabled(true)
        Module:SetEggDeadlineReminderEnabled(false)
        assert.is_false(Module:IsEggDeadlineReminderEnabled())
        assert.is_true(Module:IsCausticWavesReminderEnabled())
        assert.is_true(Module:IsWretchAoeReminderEnabled())
        assert.is_true(Module:IsP2GatewayReminderEnabled())
        assert.is_true(Module:IsP25SoakReminderEnabled())
        assert.is_true(Module.db.mechanicReminder.causticWaves)
        assert.is_true(Module.db.mechanicReminder.wretchAoe)
        assert.is_true(Module.db.mechanicReminder.p2Gateway)
        assert.is_true(Module.db.mechanicReminder.p25Soak)
    end)

    it("coerces invalid reminder flags to false", function()
        local ns = Loader.Load()
        ns.Modules.Start(ns.Database.Load({
            schemaVersion = 17,
            modules = {
                Ulatek = {
                    mechanicReminder = { eggDeadline = 1, causticWaves = "yes", p2Gateway = "on", p25Soak = "yes" },
                },
            },
        }))
        local ulatek = ns.Modules.Get("Ulatek")
        assert.is_false(ulatek:IsEggDeadlineReminderEnabled())
        assert.is_false(ulatek:IsCausticWavesReminderEnabled())
        assert.is_false(ulatek:IsWretchAoeReminderEnabled())
        assert.is_false(ulatek:IsP2GatewayReminderEnabled())
        assert.is_false(ulatek:IsP25SoakReminderEnabled())
    end)

    describe("P2 group", function()
        it("is saved", function()
            Module:SetP2Group(Module.P2_GROUP_RIGHT)
            assert.equals(Module.P2_GROUP_RIGHT, Module:GetP2Group())
            assert.equals(Module.P2_GROUP_RIGHT, Module.db.p2Group)
            Module:SetP2Group(Module.P2_GROUP_LEFT)
            assert.equals(Module.P2_GROUP_LEFT, Module:GetP2Group())
        end)

        it("rejects an unknown side", function()
            assert.is_false(pcall(Module.SetP2Group, Module, "middle"))
            assert.equals(Module.P2_GROUP_LEFT, Module:GetP2Group())
        end)

        it("repairs a corrupt saved side", function()
            local ns = Loader.Load()
            ns.Modules.Start(ns.Database.Load({
                schemaVersion = 18,
                modules = {
                    Ulatek = { p2Group = "middle" },
                },
            }))
            local ulatek = ns.Modules.Get("Ulatek")
            assert.equals(ulatek.P2_GROUP_LEFT, ulatek:GetP2Group())
        end)
    end)

    describe("arena corner walk", function()
        it("picks the shorter direction and treats opposites as diagonal", function()
            assert.equals("clockwise", Module.CornerWalk(4, 2))
            assert.equals("counterClockwise", Module.CornerWalk(2, 5))
            assert.equals("diagonal", Module.CornerWalk(4, 8))
            assert.equals("clockwise", Module.CornerWalk(8, 7))
        end)
    end)

    describe("P2.5 soak group", function()
        it("is saved", function()
            Module:SetP25SoakGroup(Module.P25_SOAK_B)
            assert.equals(Module.P25_SOAK_B, Module:GetP25SoakGroup())
            assert.equals(Module.P25_SOAK_B, Module.db.p25SoakGroup)
            Module:SetP25SoakGroup(Module.P25_SOAK_C)
            assert.equals(Module.P25_SOAK_C, Module:GetP25SoakGroup())
        end)

        it("rejects an unknown group", function()
            assert.is_false(pcall(Module.SetP25SoakGroup, Module, "D"))
            assert.equals(Module.P25_SOAK_A, Module:GetP25SoakGroup())
        end)

        it("repairs a corrupt saved group", function()
            local ns = Loader.Load()
            ns.Modules.Start(ns.Database.Load({
                schemaVersion = 18,
                modules = {
                    Ulatek = { p25SoakGroup = "left" },
                },
            }))
            local ulatek = ns.Modules.Get("Ulatek")
            assert.equals(ulatek.P25_SOAK_A, ulatek:GetP25SoakGroup())
        end)
    end)

    describe("tactical pad position", function()
        it("starts at the unset factory default", function()
            assert.same(
                { point = "CENTER", relativePoint = "CENTER", x = 0, y = 0 },
                Module:GetTacticalPadPosition()
            )
        end)

        it("is saved", function()
            Module:SetTacticalPadPosition({ point = "TOPLEFT", relativePoint = "BOTTOMLEFT", x = 120, y = 640 })
            assert.same(
                { point = "TOPLEFT", relativePoint = "BOTTOMLEFT", x = 120, y = 640 },
                Module.db.tacticalPadPosition
            )
        end)

        it("rejects incomplete positions", function()
            assert.is_false(pcall(Module.SetTacticalPadPosition, Module, { point = "TOPLEFT", x = 1, y = 2 }))
            assert.equals("CENTER", Module:GetTacticalPadPosition().point)
        end)

        it("repairs a corrupt saved position", function()
            local ns = Loader.Load()
            ns.Modules.Start(ns.Database.Load({
                schemaVersion = 18,
                modules = {
                    Ulatek = {
                        tacticalPadPosition = { point = "CENTER" },
                    },
                },
            }))
            local ulatek = ns.Modules.Get("Ulatek")
            assert.same(
                { point = "CENTER", relativePoint = "CENTER", x = 0, y = 0 },
                ulatek:GetTacticalPadPosition()
            )
        end)
    end)

    describe("tactical pad scale", function()
        it("is 100% by default", function()
            AssertNear(1, Module:GetTacticalPadScale())
        end)

        it("is saved and snapped to the step", function()
            Module:SetTacticalPadScale(1.22)
            AssertNear(1.2, Module:GetTacticalPadScale())
            AssertNear(1.2, Module.db.tacticalPadScale)
        end)

        it("clamps to the allowed range", function()
            Module:SetTacticalPadScale(0.1)
            AssertNear(Module.PAD_SCALE_MIN, Module:GetTacticalPadScale())
            Module:SetTacticalPadScale(3)
            AssertNear(Module.PAD_SCALE_MAX, Module:GetTacticalPadScale())
        end)

        it("rejects non-numbers", function()
            assert.is_false(pcall(Module.SetTacticalPadScale, Module, "big"))
            AssertNear(1, Module:GetTacticalPadScale())
        end)
    end)
end)
