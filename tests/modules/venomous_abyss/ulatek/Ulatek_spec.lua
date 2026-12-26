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
        assert.is_nil(Module.db.mechanicReminder.eggDeadline)
        assert.is_false(Module:IsCausticWavesReminderEnabled())
        assert.is_false(Module.db.mechanicReminder.causticWaves)
        assert.is_false(Module:IsWretchAoeReminderEnabled())
        assert.is_false(Module.db.mechanicReminder.wretchAoe)
        assert.is_true(Module:IsP2GatewayReminderEnabled())
        assert.is_true(Module.db.mechanicReminder.p2Gateway)
        assert.is_true(Module:IsP25SoakReminderEnabled())
        assert.is_true(Module.db.mechanicReminder.p25Soak)
        assert.is_false(Module:IsP2BigEggsReminderEnabled())
        assert.is_false(Module.db.mechanicReminder.p2BigEggs)
        assert.is_true(Module:IsP2PullLineReminderEnabled())
        assert.is_true(Module.db.mechanicReminder.p2PullLine)
        assert.is_false(Module:IsDamageAmpReminderEnabled())
        assert.is_false(Module.db.mechanicReminder.damageAmp)
        assert.is_false(Module:IsBlockLineP1FirstReminderEnabled())
        assert.is_false(Module.db.mechanicReminder.blockLineP1First)
        assert.is_false(Module:IsBlockLineP1SecondReminderEnabled())
        assert.is_false(Module.db.mechanicReminder.blockLineP1Second)
        assert.is_false(Module:IsBlockLineP3ReminderEnabled())
        assert.is_false(Module.db.mechanicReminder.blockLineP3)
        assert.is_true(Module:IsP3DestroyPlatformReminderEnabled())
        assert.is_true(Module.db.mechanicReminder.p3DestroyPlatform)
        assert.is_true(Module:IsP3SerpentsBiteReminderEnabled())
        assert.is_true(Module.db.mechanicReminder.p3SerpentsBite)
        assert.is_false(Module:IsP3SoakPlatform1Enabled())
        assert.is_false(Module.db.p3SoakTasks.platform1)
        assert.is_false(Module:IsP3SoakPlatform2Enabled())
        assert.is_false(Module.db.p3SoakTasks.platform2)
        assert.is_false(Module:IsP3SoakPlatform4Enabled())
        assert.is_false(Module.db.p3SoakTasks.platform4)
        assert.is_nil(Module.db.mechanicReminder.bloodlust)
        assert.is_true(Module:IsDefaultCornerMarkers())
        assert.equals("STAR", Module:GetCornerMarker(1))
        assert.equals(Module.P2_GROUP_LEFT, Module:GetP2Group())
        assert.equals(Module.P25_SOAK_A, Module:GetP25SoakGroup())
        assert.is_true(Module:IsAutoReleaseEnabled())
        assert.is_nil(Module:GetCausticWaveCustomText("left_left"))
        assert.is_nil(Module:GetCausticWaveCustomText("left_right"))
        assert.is_nil(Module:GetCausticWaveCustomText("right_left"))
        assert.is_nil(Module:GetCausticWaveCustomText("right_right"))
    end)

    it("toggles and persists each reminder independently", function()
        Module:SetCausticWavesReminderEnabled(true)
        assert.is_true(Module:IsCausticWavesReminderEnabled())
        assert.is_false(Module:IsWretchAoeReminderEnabled())
        assert.is_true(Module:IsP2GatewayReminderEnabled())
        assert.is_true(Module:IsP25SoakReminderEnabled())
        assert.is_false(Module:IsP2BigEggsReminderEnabled())
        assert.is_true(Module:IsP2PullLineReminderEnabled())
        assert.is_false(Module:IsDamageAmpReminderEnabled())

        Module:SetWretchAoeReminderEnabled(true)
        Module:SetP2GatewayReminderEnabled(true)
        Module:SetP25SoakReminderEnabled(true)
        Module:SetP2BigEggsReminderEnabled(true)
        Module:SetP2PullLineReminderEnabled(false)
        Module:SetDamageAmpReminderEnabled(true)
        Module:SetBlockLineP1FirstReminderEnabled(true)
        Module:SetBlockLineP1SecondReminderEnabled(true)
        Module:SetBlockLineP3ReminderEnabled(true)
        Module:SetP3DestroyPlatformReminderEnabled(false)
        Module:SetP3SerpentsBiteReminderEnabled(false)
        Module:SetP3SoakPlatform1Enabled(true)
        Module:SetP3SoakPlatform2Enabled(true)
        Module:SetP3SoakPlatform4Enabled(true)
        Module:SetCausticWavesReminderEnabled(false)
        assert.is_false(Module:IsCausticWavesReminderEnabled())
        Module:SetCausticWavesReminderEnabled(true)
        assert.is_true(Module:IsCausticWavesReminderEnabled())
        assert.is_true(Module:IsWretchAoeReminderEnabled())
        assert.is_true(Module:IsP2GatewayReminderEnabled())
        assert.is_true(Module:IsP25SoakReminderEnabled())
        assert.is_true(Module:IsP2BigEggsReminderEnabled())
        assert.is_false(Module:IsP2PullLineReminderEnabled())
        assert.is_true(Module:IsDamageAmpReminderEnabled())
        assert.is_true(Module:IsBlockLineP1FirstReminderEnabled())
        assert.is_true(Module:IsBlockLineP1SecondReminderEnabled())
        assert.is_true(Module:IsBlockLineP3ReminderEnabled())
        assert.is_false(Module:IsP3DestroyPlatformReminderEnabled())
        assert.is_false(Module:IsP3SerpentsBiteReminderEnabled())
        assert.is_true(Module:IsP3SoakPlatform1Enabled())
        assert.is_true(Module:IsP3SoakPlatform2Enabled())
        assert.is_true(Module:IsP3SoakPlatform4Enabled())
        assert.is_true(Module.db.mechanicReminder.causticWaves)
        assert.is_true(Module.db.mechanicReminder.wretchAoe)
        assert.is_true(Module.db.mechanicReminder.p2Gateway)
        assert.is_true(Module.db.mechanicReminder.p25Soak)
        assert.is_true(Module.db.mechanicReminder.p2BigEggs)
        assert.is_false(Module.db.mechanicReminder.p2PullLine)
        assert.is_true(Module.db.mechanicReminder.damageAmp)
        assert.is_true(Module.db.mechanicReminder.blockLineP1First)
        assert.is_true(Module.db.mechanicReminder.blockLineP1Second)
        assert.is_true(Module.db.mechanicReminder.blockLineP3)
        assert.is_false(Module.db.mechanicReminder.p3DestroyPlatform)
        assert.is_false(Module.db.mechanicReminder.p3SerpentsBite)
        assert.is_true(Module.db.p3SoakTasks.platform1)
        assert.is_true(Module.db.p3SoakTasks.platform2)
        assert.is_true(Module.db.p3SoakTasks.platform4)
    end)

    it("coerces invalid reminder flags to false", function()
        local ns = Loader.Load()
        ns.Modules.Start(ns.Database.Load({
            schemaVersion = 17,
            modules = {
                Ulatek = {
                    mechanicReminder = {
                        eggDeadline = 1,
                        causticWaves = "yes",
                        p2Gateway = "on",
                        p25Soak = "yes",
                        p2BigEggs = "yes",
                        p2PullLine = "on",
                        damageAmp = "yes",
                        blockLine = "yes",
                        blockLineP1First = "yes",
                        blockLineP1Second = "yes",
                        blockLineP3 = "yes",
                        p3DestroyPlatform = "on",
                        p3SerpentsBite = "on",
                        p3SerpentsBiteRedCircle = "on",
                        p3SerpentsBiteSoak1 = "yes",
                        p3SerpentsBiteSoak2 = "yes",
                        p3SerpentsBiteSoak3 = "yes",
                        bloodlust = "yes",
                    },
                    p3SoakTasks = {
                        platform1 = "yes",
                        platform2 = "yes",
                        platform4 = "yes",
                    },
                },
            },
        }))
        local ulatek = ns.Modules.Get("Ulatek")
        assert.is_nil(ulatek.db.mechanicReminder.eggDeadline)
        assert.is_false(ulatek:IsCausticWavesReminderEnabled())
        assert.is_false(ulatek:IsWretchAoeReminderEnabled())
        assert.is_false(ulatek:IsP2GatewayReminderEnabled())
        assert.is_false(ulatek:IsP25SoakReminderEnabled())
        assert.is_false(ulatek:IsP2BigEggsReminderEnabled())
        assert.is_false(ulatek:IsP2PullLineReminderEnabled())
        assert.is_false(ulatek:IsDamageAmpReminderEnabled())
        assert.is_nil(ulatek.db.mechanicReminder.blockLine)
        assert.is_false(ulatek:IsBlockLineP1FirstReminderEnabled())
        assert.is_false(ulatek:IsBlockLineP1SecondReminderEnabled())
        assert.is_false(ulatek:IsBlockLineP3ReminderEnabled())
        assert.is_false(ulatek:IsP3DestroyPlatformReminderEnabled())
        assert.is_false(ulatek:IsP3SerpentsBiteReminderEnabled())
        assert.is_nil(ulatek.db.mechanicReminder.p3SerpentsBiteRedCircle)
        assert.is_nil(ulatek.db.mechanicReminder.p3SerpentsBiteSoak1)
        assert.is_nil(ulatek.db.mechanicReminder.p3SerpentsBiteSoak2)
        assert.is_nil(ulatek.db.mechanicReminder.p3SerpentsBiteSoak3)
        assert.is_false(ulatek:IsP3SoakPlatform1Enabled())
        assert.is_false(ulatek:IsP3SoakPlatform2Enabled())
        assert.is_false(ulatek:IsP3SoakPlatform4Enabled())
        assert.is_nil(ulatek.db.mechanicReminder.bloodlust)
    end)

    it("turns on default-on reminders when the saved flags are missing", function()
        local ns = Loader.Load()
        ns.Modules.Start(ns.Database.Load({
            schemaVersion = 17,
            modules = {
                Ulatek = {
                    mechanicReminder = { p2Gateway = true, p25Soak = true },
                },
            },
        }))
        local ulatek = ns.Modules.Get("Ulatek")
        assert.is_false(ulatek:IsP2BigEggsReminderEnabled())
        assert.is_true(ulatek:IsP2PullLineReminderEnabled())
        assert.is_false(ulatek:IsDamageAmpReminderEnabled())
        assert.is_nil(ulatek.db.mechanicReminder.blockLine)
        assert.is_false(ulatek:IsBlockLineP1FirstReminderEnabled())
        assert.is_false(ulatek:IsBlockLineP1SecondReminderEnabled())
        assert.is_false(ulatek:IsBlockLineP3ReminderEnabled())
        assert.is_true(ulatek:IsP3DestroyPlatformReminderEnabled())
        assert.is_true(ulatek:IsP3SerpentsBiteReminderEnabled())
        assert.is_false(ulatek:IsP3SoakPlatform1Enabled())
        assert.is_false(ulatek:IsP3SoakPlatform2Enabled())
        assert.is_false(ulatek:IsP3SoakPlatform4Enabled())
    end)

    describe("caustic wave custom text", function()
        it("is saved per slot", function()
            Module:SetCausticWaveCustomText("left_left", "躲左")
            Module:SetCausticWaveCustomText("right_right", "躲右")
            assert.equals("躲左", Module:GetCausticWaveCustomText("left_left"))
            assert.equals("躲右", Module:GetCausticWaveCustomText("right_right"))
            assert.equals("躲左", Module.db.causticWaveCustom.left_left)
            assert.is_nil(Module:GetCausticWaveCustomText("left_right"))
        end)

        it("treats blank or whitespace as the default", function()
            Module:SetCausticWaveCustomText("left_left", "  去右  ")
            assert.equals("去右", Module:GetCausticWaveCustomText("left_left"))
            Module:SetCausticWaveCustomText("left_left", "   ")
            assert.is_nil(Module:GetCausticWaveCustomText("left_left"))
            assert.is_nil(Module.db.causticWaveCustom.left_left)
        end)

        it("caps text at twenty characters", function()
            Module:SetCausticWaveCustomText("left_left", "一二三四五六七八九十一二三四五六七八九十X")
            assert.equals("一二三四五六七八九十一二三四五六七八九十", Module:GetCausticWaveCustomText("left_left"))
        end)

        it("rejects an unknown slot", function()
            assert.is_false(pcall(Module.SetCausticWaveCustomText, Module, "middle", "x"))
            assert.is_false(pcall(Module.GetCausticWaveCustomText, Module, "middle"))
        end)

        it("repairs corrupt saved values", function()
            local ns = Loader.Load()
            ns.Modules.Start(ns.Database.Load({
                schemaVersion = 18,
                modules = {
                    Ulatek = {
                        causticWaveCustom = {
                            left_left = 12,
                            left_right = "  ok  ",
                            extra = "nope",
                            right_left = "\n",
                        },
                    },
                },
            }))
            local ulatek = ns.Modules.Get("Ulatek")
            assert.is_nil(ulatek:GetCausticWaveCustomText("left_left"))
            assert.equals("ok", ulatek:GetCausticWaveCustomText("left_right"))
            assert.is_nil(ulatek:GetCausticWaveCustomText("right_left"))
            assert.is_nil(ulatek:GetCausticWaveCustomText("right_right"))
            assert.is_nil(ulatek.db.causticWaveCustom.extra)
        end)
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

    describe("tactical pad test rate", function()
        it("is 3x by default", function()
            AssertNear(3, Module:GetTacticalPadTestRate())
        end)

        it("is saved and snapped to the step", function()
            Module:SetTacticalPadTestRate(2.4)
            AssertNear(2.5, Module:GetTacticalPadTestRate())
            AssertNear(2.5, Module.db.tacticalPadTestRate)
        end)

        it("clamps to the allowed range", function()
            Module:SetTacticalPadTestRate(0.5)
            AssertNear(Module.PAD_TEST_RATE_MIN, Module:GetTacticalPadTestRate())
            Module:SetTacticalPadTestRate(9)
            AssertNear(Module.PAD_TEST_RATE_MAX, Module:GetTacticalPadTestRate())
        end)

        it("rejects non-numbers", function()
            assert.is_false(pcall(Module.SetTacticalPadTestRate, Module, "fast"))
            AssertNear(3, Module:GetTacticalPadTestRate())
        end)
    end)

    describe("auto-release", function()
        local ns, Encounter, Timer, Player

        before_each(function()
            ns = Loader.Load()
            ns.Modules.Start(ns.Database.Load(nil))
            Module = ns.Modules.Get("Ulatek")
            Encounter = ns.Api.Encounter
            Timer = ns.Api.Timer
            Player = ns.Api.Player
            Module:ListenForAutoRelease()
        end)

        it("defaults on and can be toggled off", function()
            assert.is_true(Module:IsAutoReleaseEnabled())
            Module:SetAutoReleaseEnabled(false)
            assert.is_false(Module:IsAutoReleaseEnabled())
            assert.is_false(Module.db.autoRelease)
        end)

        it("treats a missing saved flag as on", function()
            ns = Loader.Load()
            ns.Modules.Start(ns.Database.Load({
                schemaVersion = 19,
                modules = {
                    Ulatek = {},
                },
            }))
            assert.is_true(ns.Modules.Get("Ulatek"):IsAutoReleaseEnabled())
        end)

        it("releases spirit 0.5s after this boss's encounter ends", function()
            Encounter.FireEnd(Module.ENCOUNTER_ID, "Ulatek", 16, 20, 0)
            Timer.Advance(0.49)
            assert.equals(0, Player.releaseCount)
            Timer.Advance(0.01)
            assert.equals(1, Player.releaseCount)
        end)

        it("does not release when the setting is off", function()
            Module:SetAutoReleaseEnabled(false)
            Encounter.FireEnd(Module.ENCOUNTER_ID, "Ulatek", 16, 20, 0)
            Timer.Advance(1)
            assert.equals(0, Player.releaseCount)
        end)

        it("ignores other encounters", function()
            Encounter.FireEnd(1, "Other", 16, 20, 0)
            Timer.Advance(1)
            assert.equals(0, Player.releaseCount)
        end)

        it("cancels a pending release when the setting is turned off", function()
            Encounter.FireEnd(Module.ENCOUNTER_ID, "Ulatek", 16, 20, 0)
            Module:SetAutoReleaseEnabled(false)
            Timer.Advance(1)
            assert.equals(0, Player.releaseCount)
        end)
    end)

    describe("P2 big eggs pickup time", function()
        it("defaults to 256s with nil saved value", function()
            assert.equals(Module.P2_BIG_EGGS_PICKUP_AT_DEFAULT, Module:GetP2BigEggsPickupAt())
            assert.is_false(Module:IsP2BigEggsPickupAtCustom())
            assert.is_nil(Module.db.p2BigEggsPickupAt)
        end)

        it("clamps to 250..270 integer seconds and normalizes default to nil", function()
            Module:SetP2BigEggsPickupAt(265)
            assert.equals(265, Module:GetP2BigEggsPickupAt())
            assert.is_true(Module:IsP2BigEggsPickupAtCustom())
            assert.equals(265, Module.db.p2BigEggsPickupAt)

            Module:SetP2BigEggsPickupAt(200)
            assert.equals(250, Module:GetP2BigEggsPickupAt())
            assert.equals(250, Module.db.p2BigEggsPickupAt)

            Module:SetP2BigEggsPickupAt(999)
            assert.equals(270, Module:GetP2BigEggsPickupAt())
            assert.equals(270, Module.db.p2BigEggsPickupAt)

            Module:SetP2BigEggsPickupAt(262.6)
            assert.equals(263, Module:GetP2BigEggsPickupAt())

            Module:SetP2BigEggsPickupAt(256)
            assert.equals(256, Module:GetP2BigEggsPickupAt())
            assert.is_false(Module:IsP2BigEggsPickupAtCustom())
            assert.is_nil(Module.db.p2BigEggsPickupAt)

            Module:SetP2BigEggsPickupAt(260)
            Module:ResetP2BigEggsPickupAt()
            assert.equals(256, Module:GetP2BigEggsPickupAt())
            assert.is_false(Module:IsP2BigEggsPickupAtCustom())
            assert.is_nil(Module.db.p2BigEggsPickupAt)
        end)

        it("sanitizes corrupted or out-of-range saved values on init", function()
            local ns = Loader.Load()
            ns.Modules.Start(ns.Database.Load({
                schemaVersion = 33,
                modules = {
                    Ulatek = {
                        p2BigEggsPickupAt = "bad",
                    },
                },
            }))
            local loaded = ns.Modules.Get("Ulatek")
            assert.equals(256, loaded:GetP2BigEggsPickupAt())
            assert.is_nil(loaded.db.p2BigEggsPickupAt)

            ns = Loader.Load()
            ns.Modules.Start(ns.Database.Load({
                schemaVersion = 33,
                modules = {
                    Ulatek = {
                        p2BigEggsPickupAt = 240,
                    },
                },
            }))
            loaded = ns.Modules.Get("Ulatek")
            assert.equals(250, loaded:GetP2BigEggsPickupAt())
            assert.equals(250, loaded.db.p2BigEggsPickupAt)
        end)

        it("formats and parses m:ss pull times", function()
            assert.equals("4:16", Module.FormatPullTime(256))
            assert.equals("4:10", Module.FormatPullTime(250))
            assert.equals("4:05", Module.FormatPullTime(245))

            assert.equals(256, Module.ParsePullTime("4:16"))
            assert.equals(256, Module.ParsePullTime(" 04:16 "))
            assert.equals(250, Module.ParsePullTime("4:10"))
            assert.equals(270, Module.ParsePullTime("4:30"))
            assert.equals(600, Module.ParsePullTime("10:00"))

            assert.is_nil(Module.ParsePullTime(""))
            assert.is_nil(Module.ParsePullTime("   "))
            assert.is_nil(Module.ParsePullTime("256"))
            assert.is_nil(Module.ParsePullTime("4:5"))
            assert.is_nil(Module.ParsePullTime("4:60"))
            assert.is_nil(Module.ParsePullTime("4:99"))
            assert.is_nil(Module.ParsePullTime("4:16.5"))
            assert.is_nil(Module.ParsePullTime("abc"))
            assert.is_nil(Module.ParsePullTime(nil))
        end)
    end)
end)
