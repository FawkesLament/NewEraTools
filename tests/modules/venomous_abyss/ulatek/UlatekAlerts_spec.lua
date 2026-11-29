local Loader = require("helpers.loader")

describe("Ulatek alerts", function()
    local ns, Module, Encounter, Timer, CalloutManager, Instance, L, Chat, Timeline

    local HEROIC_WAVES = { 48, 100, 416.7, 471.7, 521.7, 566.7 }
    local MYTHIC_WAVES = { 56, 113, 426.7, 481.6, 531.7, 575.7 }
    local MYTHIC_WRETCH = { 38.4, 70.5, 107.8, 140.3 }
    local WAVES_LEAD = 5
    local WAVES_HOLD = 9
    local WRETCH_LEAD = 8

    local function StartEncounter(difficultyID)
        Encounter.FireStart(Module.ENCOUNTER_ID, "Ulatek", difficultyID, 20)
    end

    local function EndEncounter(difficultyID)
        Encounter.FireEnd(Module.ENCOUNTER_ID, "Ulatek", difficultyID, 20, 1)
    end

    local function AdvanceTo(absoluteTime)
        Timer.Advance(absoluteTime - Timer.GetTime())
    end

    local function EnableAll()
        Module:SetCausticWavesReminderEnabled(true)
        Module:SetWretchAoeReminderEnabled(true)
    end

    local function Rt(index)
        return Chat.ReplaceIconAndGroupExpressions("{rt" .. index .. "}")
    end

    ---@param walk "clockwise"|"counterClockwise"
    local function TravelCallout(walk, rtIndex)
        local textures = ns.Assets.Textures
        local path = walk == "clockwise" and textures.CLOCKWISE or textures.COUNTER_CLOCKWISE
        local label = walk == "clockwise" and L.ULATEK_P25_SOAK_CLOCKWISE or L.ULATEK_P25_SOAK_COUNTER_CLOCKWISE
        return "|T" .. path .. ":28:28|t " .. label:format(Rt(rtIndex))
    end

    ---@return table<string, { text: any, expiresAt: number, source: string, appendTimer: boolean }>
    local function ActiveByText()
        local byText = {}
        local active = CalloutManager.GetActive()
        for index = 1, #active do
            local message = active[index]
            if message.source == "Ulatek" then
                byText[message.text] = message
            end
        end
        return byText
    end

    before_each(function()
        ns = Loader.Load()
        ns.Modules.Start(ns.Database.Load(nil))
        Module = ns.Modules.Get("Ulatek")
        Encounter = ns.Api.Encounter
        Timer = ns.Api.Timer
        CalloutManager = ns.CalloutManager
        Instance = ns.Api.Instance
        L = ns.L
        Chat = ns.Api.Chat
        Timeline = ns.Modules.Internals("Ulatek").Timeline
        Module:ListenForEncounter()
    end)

    it("ignores encounters other than 3492", function()
        EnableAll()
        Encounter.FireStart(1, "Other", Instance.DIFFICULTY_MYTHIC_RAID, 20)
        Timer.Advance(MYTHIC_WRETCH[1])
        assert.is_nil(CalloutManager.GetDisplayed())
    end)

    it("ignores difficulties below Heroic", function()
        EnableAll()
        StartEncounter(14)
        Timer.Advance(HEROIC_WAVES[1])
        assert.is_nil(CalloutManager.GetDisplayed())
        EndEncounter(14)
        StartEncounter(17)
        Timer.Advance(HEROIC_WAVES[1])
        assert.is_nil(CalloutManager.GetDisplayed())
    end)

    describe("Heroic", function()
        local function StartHeroic()
            StartEncounter(Instance.DIFFICULTY_HEROIC_RAID)
        end

        it("shows Caustic Waves 5s before the first hit and holds 9s after", function()
            Module:SetCausticWavesReminderEnabled(true)
            StartHeroic()
            local pullStart = Timer.GetTime()
            local hitAt = pullStart + HEROIC_WAVES[1]
            AdvanceTo(hitAt - WAVES_LEAD - 0.01)
            assert.is_nil(CalloutManager.GetDisplayed())
            Timer.Advance(0.01)
            assert.equals(L.ULATEK_CAUSTIC_WAVES_CALLOUT, CalloutManager.GetDisplayed())
            assert.equals("Ulatek", CalloutManager.GetCurrent().source)
            assert.equals(hitAt + WAVES_HOLD, CalloutManager.GetExpiresAt())
            assert.is_true(CalloutManager.GetAppendTimer())
            AdvanceTo(hitAt)
            assert.equals(L.ULATEK_CAUSTIC_WAVES_CALLOUT, CalloutManager.GetDisplayed())
            AdvanceTo(hitAt + WAVES_HOLD)
            assert.is_nil(CalloutManager.GetDisplayed())
        end)

        it("holds the second Caustic Waves callout 9s after the hit", function()
            Module:SetCausticWavesReminderEnabled(true)
            StartHeroic()
            local pullStart = Timer.GetTime()
            local hitAt = pullStart + HEROIC_WAVES[2]
            AdvanceTo(hitAt - WAVES_LEAD)
            assert.equals(L.ULATEK_CAUSTIC_WAVES_CALLOUT, CalloutManager.GetDisplayed())
            assert.equals(hitAt + WAVES_HOLD, CalloutManager.GetExpiresAt())
        end)

        it("does not hold later Caustic Waves callouts past the hit", function()
            Module:SetCausticWavesReminderEnabled(true)
            StartHeroic()
            local pullStart = Timer.GetTime()
            local hitAt = pullStart + HEROIC_WAVES[3]
            AdvanceTo(hitAt - WAVES_LEAD - 0.01)
            assert.is_nil(CalloutManager.GetDisplayed())
            Timer.Advance(0.01)
            assert.equals(L.ULATEK_CAUSTIC_WAVES_CALLOUT, CalloutManager.GetDisplayed())
            assert.equals(hitAt, CalloutManager.GetExpiresAt())
            AdvanceTo(hitAt)
            assert.is_nil(CalloutManager.GetDisplayed())
        end)

        it("does not alert Wretch AoE", function()
            EnableAll()
            StartHeroic()
            local pullStart = Timer.GetTime()
            AdvanceTo(pullStart + MYTHIC_WRETCH[1])
            assert.is_nil(ActiveByText()[L.ULATEK_WRETCH_AOE_CALLOUT])
        end)

        it("does not show a disabled Caustic Waves alert", function()
            EnableAll()
            Module:SetCausticWavesReminderEnabled(false)
            StartHeroic()
            Timer.Advance(HEROIC_WAVES[1])
            assert.is_nil(CalloutManager.GetDisplayed())
        end)
    end)

    describe("Mythic", function()
        local function StartMythic()
            StartEncounter(Instance.DIFFICULTY_MYTHIC_RAID)
        end

        it("shows Wretch AoE 8s before the first hit", function()
            Module:SetWretchAoeReminderEnabled(true)
            StartMythic()
            local pullStart = Timer.GetTime()
            local hitAt = pullStart + MYTHIC_WRETCH[1]
            AdvanceTo(hitAt - WRETCH_LEAD)
            assert.equals(L.ULATEK_WRETCH_AOE_CALLOUT, CalloutManager.GetDisplayed())
            assert.equals(hitAt, CalloutManager.GetExpiresAt())
        end)

        it("shows Caustic Waves 5s before the first hit and holds 9s after", function()
            Module:SetCausticWavesReminderEnabled(true)
            StartMythic()
            local pullStart = Timer.GetTime()
            local hitAt = pullStart + MYTHIC_WAVES[1]
            AdvanceTo(hitAt - WAVES_LEAD)
            assert.equals(L.ULATEK_CAUSTIC_WAVES_CALLOUT, CalloutManager.GetDisplayed())
            assert.equals(hitAt + WAVES_HOLD, CalloutManager.GetExpiresAt())
            AdvanceTo(hitAt)
            assert.equals(L.ULATEK_CAUSTIC_WAVES_CALLOUT, CalloutManager.GetDisplayed())
            AdvanceTo(hitAt + WAVES_HOLD)
            assert.is_nil(CalloutManager.GetDisplayed())
        end)

        describe("caustic wave dodge order", function()
            local WAVE_KEY = "Ulatek:causticWaves"

            local function WaveWindows()
                return Timeline.GetWavePadWindows(Instance.DIFFICULTY_MYTHIC_RAID)
            end

            local function WaveWindow()
                return WaveWindows()[1]
            end

            local function CaptureCloseAt(window)
                window = window or WaveWindow()
                return window.closeAt + Timeline.PAD_SIGNAL_GRACE
            end

            it("replaces the default callout with left then right after a yell", function()
                Module:SetCausticWavesReminderEnabled(true)
                StartMythic()
                local pullStart = Timer.GetTime()
                local hitAt = pullStart + MYTHIC_WAVES[1]
                AdvanceTo(hitAt - WAVES_LEAD)
                assert.equals(L.ULATEK_CAUSTIC_WAVES_CALLOUT, CalloutManager.GetDisplayed())
                Chat.FireYell(".")
                local current = CalloutManager.GetCurrent()
                assert.equals(L.ULATEK_CAUSTIC_WAVES_LEFT_THEN_RIGHT, current.text)
                assert.equals(WAVE_KEY, current.key)
                assert.equals(hitAt + WAVES_HOLD, current.expiresAt)
            end)

            it("replaces the default callout with right then left after a raid warning", function()
                Module:SetCausticWavesReminderEnabled(true)
                StartMythic()
                local pullStart = Timer.GetTime()
                AdvanceTo(pullStart + MYTHIC_WAVES[1] - WAVES_LEAD)
                Chat.FireRaidWarning(".")
                assert.equals(L.ULATEK_CAUSTIC_WAVES_RIGHT_THEN_LEFT, CalloutManager.GetDisplayed())
            end)

            it("uses a signal received before the callout appears", function()
                Module:SetCausticWavesReminderEnabled(true)
                StartMythic()
                local pullStart = Timer.GetTime()
                AdvanceTo(pullStart + WaveWindow().openAt)
                Chat.FireYell(".")
                AdvanceTo(pullStart + MYTHIC_WAVES[1] - WAVES_LEAD)
                assert.equals(L.ULATEK_CAUSTIC_WAVES_LEFT_THEN_RIGHT, CalloutManager.GetDisplayed())
            end)

            it("keeps the first wave-window signal", function()
                Module:SetCausticWavesReminderEnabled(true)
                StartMythic()
                local pullStart = Timer.GetTime()
                AdvanceTo(pullStart + WaveWindow().openAt)
                Chat.FireYell(".")
                Chat.FireRaidWarning(".")
                AdvanceTo(pullStart + MYTHIC_WAVES[1] - WAVES_LEAD)
                assert.equals(L.ULATEK_CAUSTIC_WAVES_LEFT_THEN_RIGHT, CalloutManager.GetDisplayed())
            end)

            it("does not apply a late first-window signal to the next wave", function()
                Module:SetCausticWavesReminderEnabled(true)
                StartMythic()
                local pullStart = Timer.GetTime()
                AdvanceTo(pullStart + CaptureCloseAt())
                Chat.FireRaidWarning(".")
                AdvanceTo(pullStart + MYTHIC_WAVES[2] - WAVES_LEAD)
                assert.equals(L.ULATEK_CAUSTIC_WAVES_CALLOUT, CalloutManager.GetDisplayed())
            end)

            it("ignores a yell before the first wave window", function()
                Module:SetCausticWavesReminderEnabled(true)
                StartMythic()
                local pullStart = Timer.GetTime()
                AdvanceTo(pullStart + WaveWindow().openAt - 0.01)
                Chat.FireYell(".")
                AdvanceTo(pullStart + MYTHIC_WAVES[1] - WAVES_LEAD)
                assert.equals(L.ULATEK_CAUSTIC_WAVES_CALLOUT, CalloutManager.GetDisplayed())
            end)

            it("ignores a raid warning after the capture window", function()
                Module:SetCausticWavesReminderEnabled(true)
                StartMythic()
                local pullStart = Timer.GetTime()
                AdvanceTo(pullStart + CaptureCloseAt() + 0.01)
                Chat.FireRaidWarning(".")
                AdvanceTo(pullStart + MYTHIC_WAVES[2] - WAVES_LEAD)
                assert.equals(L.ULATEK_CAUSTIC_WAVES_CALLOUT, CalloutManager.GetDisplayed())
            end)

            it("does not keep the previous round's side for a later wave", function()
                Module:SetCausticWavesReminderEnabled(true)
                StartMythic()
                local pullStart = Timer.GetTime()
                AdvanceTo(pullStart + WaveWindow().openAt)
                Chat.FireYell(".")
                AdvanceTo(pullStart + MYTHIC_WAVES[2] - WAVES_LEAD)
                assert.equals(L.ULATEK_CAUSTIC_WAVES_CALLOUT, CalloutManager.GetDisplayed())
                assert.equals(pullStart + MYTHIC_WAVES[2] + WAVES_HOLD, CalloutManager.GetExpiresAt())
            end)

            it("applies a new signal in the next wave window", function()
                Module:SetCausticWavesReminderEnabled(true)
                StartMythic()
                local pullStart = Timer.GetTime()
                AdvanceTo(pullStart + WaveWindow().openAt)
                Chat.FireYell(".")
                local second = WaveWindows()[2]
                AdvanceTo(pullStart + second.openAt)
                Chat.FireRaidWarning(".")
                AdvanceTo(pullStart + MYTHIC_WAVES[2] - WAVES_LEAD)
                assert.equals(L.ULATEK_CAUSTIC_WAVES_RIGHT_THEN_LEFT, CalloutManager.GetDisplayed())
                assert.equals(pullStart + MYTHIC_WAVES[2] + WAVES_HOLD, CalloutManager.GetExpiresAt())
            end)
        end)

        describe("caustic wave custom reminder", function()
            local function WaveWindows()
                return Timeline.GetWavePadWindows(Instance.DIFFICULTY_MYTHIC_RAID)
            end

            local function BossWindow()
                return Timeline.GetBossPadWindow(Instance.DIFFICULTY_MYTHIC_RAID)
            end

            local function FillCustomSlots()
                Module:SetCausticWaveCustomText("left_left", "自定义先左尾左")
                Module:SetCausticWaveCustomText("left_right", "自定义先左尾右")
                Module:SetCausticWaveCustomText("right_left", "自定义先右尾左")
                Module:SetCausticWaveCustomText("right_right", "自定义先右尾右")
            end

            ---First-wave yell/rw, then boss-surface yell/rw, then second-wave pad signal.
            ---@param firstWaveYell boolean
            ---@param bossYell boolean
            ---@param secondWaveYell boolean
            local function SignalSecondWave(firstWaveYell, bossYell, secondWaveYell)
                local pullStart = Timer.GetTime()
                AdvanceTo(pullStart + WaveWindows()[1].openAt)
                if firstWaveYell then
                    Chat.FireYell(".")
                else
                    Chat.FireRaidWarning(".")
                end
                AdvanceTo(pullStart + BossWindow().openAt)
                if bossYell then
                    Chat.FireYell(".")
                else
                    Chat.FireRaidWarning(".")
                end
                AdvanceTo(pullStart + WaveWindows()[2].openAt)
                if secondWaveYell then
                    Chat.FireYell(".")
                else
                    Chat.FireRaidWarning(".")
                end
                return pullStart
            end

            it("keeps the default dodge order on the first wave when custom text is set", function()
                Module:SetCausticWavesReminderEnabled(true)
                FillCustomSlots()
                StartMythic()
                local pullStart = Timer.GetTime()
                AdvanceTo(pullStart + WaveWindows()[1].openAt)
                Chat.FireYell(".")
                AdvanceTo(pullStart + MYTHIC_WAVES[1] - WAVES_LEAD)
                assert.equals(L.ULATEK_CAUSTIC_WAVES_LEFT_THEN_RIGHT, CalloutManager.GetDisplayed())
            end)

            it("replaces the second-wave dodge order with custom text after the raid signal", function()
                Module:SetCausticWavesReminderEnabled(true)
                FillCustomSlots()
                StartMythic()
                local pullStart = SignalSecondWave(true, true, false)
                AdvanceTo(pullStart + MYTHIC_WAVES[2] - WAVES_LEAD)
                -- Safe-left pad (yell) is 先出右波; boss surface left → tail left.
                assert.equals("自定义先右尾左", CalloutManager.GetDisplayed())
                assert.equals("Ulatek:causticWaves", CalloutManager.GetCurrent().key)
                assert.equals(pullStart + MYTHIC_WAVES[2] + WAVES_HOLD, CalloutManager.GetExpiresAt())
            end)

            it("uses tail on the right when the boss surfaces on the right", function()
                Module:SetCausticWavesReminderEnabled(true)
                FillCustomSlots()
                StartMythic()
                local pullStart = SignalSecondWave(true, false, true)
                AdvanceTo(pullStart + MYTHIC_WAVES[2] - WAVES_LEAD)
                -- Safe-left pad is 先出右波; boss surface right → tail right.
                assert.equals("自定义先右尾右", CalloutManager.GetDisplayed())
            end)

            it("uses incoming-left custom when the first-wave safe side is right", function()
                Module:SetCausticWavesReminderEnabled(true)
                FillCustomSlots()
                StartMythic()
                local pullStart = SignalSecondWave(false, true, true)
                AdvanceTo(pullStart + MYTHIC_WAVES[2] - WAVES_LEAD)
                -- Safe-right pad is 先出左波; boss surface left → tail left.
                assert.equals("自定义先左尾左", CalloutManager.GetDisplayed())
            end)

            it("keeps the default dodge order when that slot has no custom text", function()
                Module:SetCausticWavesReminderEnabled(true)
                Module:SetCausticWaveCustomText("left_right", "自定义先左尾右")
                StartMythic()
                local pullStart = SignalSecondWave(true, true, false)
                AdvanceTo(pullStart + MYTHIC_WAVES[2] - WAVES_LEAD)
                assert.equals(L.ULATEK_CAUSTIC_WAVES_RIGHT_THEN_LEFT, CalloutManager.GetDisplayed())
            end)

            it("keeps the default dodge order when boss surface was never signaled", function()
                Module:SetCausticWavesReminderEnabled(true)
                FillCustomSlots()
                StartMythic()
                local pullStart = Timer.GetTime()
                AdvanceTo(pullStart + WaveWindows()[1].openAt)
                Chat.FireYell(".")
                AdvanceTo(pullStart + WaveWindows()[2].openAt)
                Chat.FireRaidWarning(".")
                AdvanceTo(pullStart + MYTHIC_WAVES[2] - WAVES_LEAD)
                assert.equals(L.ULATEK_CAUSTIC_WAVES_RIGHT_THEN_LEFT, CalloutManager.GetDisplayed())
            end)

            it("does not apply custom text to a later wave", function()
                Module:SetCausticWavesReminderEnabled(true)
                FillCustomSlots()
                StartMythic()
                local pullStart = SignalSecondWave(true, true, false)
                AdvanceTo(pullStart + MYTHIC_WAVES[3] - WAVES_LEAD)
                assert.equals(L.ULATEK_CAUSTIC_WAVES_CALLOUT, CalloutManager.GetDisplayed())
            end)
        end)

        it("hides the presented alert when that checkbox is turned off", function()
            Module:SetWretchAoeReminderEnabled(true)
            StartMythic()
            AdvanceTo(Timer.GetTime() + MYTHIC_WRETCH[1] - WRETCH_LEAD)
            assert.equals(L.ULATEK_WRETCH_AOE_CALLOUT, CalloutManager.GetDisplayed())
            Module:SetWretchAoeReminderEnabled(false)
            assert.is_nil(CalloutManager.GetDisplayed())
        end)

        it("cancels pending alerts when the encounter ends", function()
            Module:SetCausticWavesReminderEnabled(true)
            StartMythic()
            EndEncounter(Instance.DIFFICULTY_MYTHIC_RAID)
            Timer.Advance(MYTHIC_WAVES[1])
            assert.is_nil(CalloutManager.GetDisplayed())
        end)

        describe("P2 gateway", function()
            local function BossWindow()
                return Timeline.GetBossPadWindow(Instance.DIFFICULTY_MYTHIC_RAID)
            end

            local function CaptureCloseAt()
                return BossWindow().closeAt + Timeline.PAD_SIGNAL_GRACE
            end

            it("shows the same-side callout at 166s after a yell in the boss window", function()
                Module:SetP2GatewayReminderEnabled(true)
                Module:SetP2Group(Module.P2_GROUP_LEFT)
                StartMythic()
                local pullStart = Timer.GetTime()
                AdvanceTo(pullStart + BossWindow().openAt)
                Chat.FireYell(".")
                AdvanceTo(pullStart + Timeline.P2_GATEWAY_AT - 0.01)
                assert.is_nil(ActiveByText()[L.ULATEK_P2_GATEWAY_SAME_CALLOUT])
                Timer.Advance(0.01)
                assert.equals(L.ULATEK_P2_GATEWAY_SAME_CALLOUT, CalloutManager.GetDisplayed())
                local expiresAt = pullStart + Timeline.P2_GATEWAY_AT + Timeline.P2_GATEWAY_COUNTDOWN
                assert.equals(expiresAt, CalloutManager.GetExpiresAt())
                assert.is_true(CalloutManager.GetAppendTimer())
            end)

            it("shows the opposite-side callout when the player's group does not match", function()
                Module:SetP2GatewayReminderEnabled(true)
                Module:SetP2Group(Module.P2_GROUP_LEFT)
                StartMythic()
                local pullStart = Timer.GetTime()
                AdvanceTo(pullStart + BossWindow().openAt)
                Chat.FireRaidWarning(".")
                AdvanceTo(pullStart + Timeline.P2_GATEWAY_AT)
                assert.equals(L.ULATEK_P2_GATEWAY_OPPOSITE_CALLOUT, CalloutManager.GetDisplayed())
            end)

            it("keeps the first boss-window signal", function()
                Module:SetP2GatewayReminderEnabled(true)
                Module:SetP2Group(Module.P2_GROUP_LEFT)
                StartMythic()
                local pullStart = Timer.GetTime()
                AdvanceTo(pullStart + BossWindow().openAt)
                Chat.FireYell(".")
                Chat.FireRaidWarning(".")
                AdvanceTo(pullStart + Timeline.P2_GATEWAY_AT)
                assert.equals(L.ULATEK_P2_GATEWAY_SAME_CALLOUT, CalloutManager.GetDisplayed())
            end)

            it("accepts a signal at the latency-extended close", function()
                Module:SetP2GatewayReminderEnabled(true)
                Module:SetP2Group(Module.P2_GROUP_RIGHT)
                StartMythic()
                local pullStart = Timer.GetTime()
                AdvanceTo(pullStart + CaptureCloseAt())
                Chat.FireRaidWarning(".")
                AdvanceTo(pullStart + Timeline.P2_GATEWAY_AT)
                assert.equals(L.ULATEK_P2_GATEWAY_SAME_CALLOUT, CalloutManager.GetDisplayed())
            end)

            it("ignores yell and raid warning outside the boss window", function()
                Module:SetP2GatewayReminderEnabled(true)
                StartMythic()
                local pullStart = Timer.GetTime()
                AdvanceTo(pullStart + BossWindow().openAt - 0.01)
                Chat.FireYell(".")
                AdvanceTo(pullStart + CaptureCloseAt() + 0.01)
                Chat.FireRaidWarning(".")
                AdvanceTo(pullStart + Timeline.P2_GATEWAY_AT)
                assert.equals(L.ULATEK_P2_GATEWAY_FALLBACK_CALLOUT, CalloutManager.GetDisplayed())
            end)

            it("does not show when the reminder is off", function()
                Module:SetP2GatewayReminderEnabled(false)
                Module:SetP2Group(Module.P2_GROUP_LEFT)
                StartMythic()
                local pullStart = Timer.GetTime()
                AdvanceTo(pullStart + BossWindow().openAt)
                Chat.FireYell(".")
                AdvanceTo(pullStart + Timeline.P2_GATEWAY_AT)
                assert.is_nil(CalloutManager.GetDisplayed())
            end)

            it("shows the fallback callout when no boss-window signal arrived", function()
                Module:SetP2GatewayReminderEnabled(true)
                StartMythic()
                AdvanceTo(Timer.GetTime() + Timeline.P2_GATEWAY_AT)
                assert.equals(L.ULATEK_P2_GATEWAY_FALLBACK_CALLOUT, CalloutManager.GetDisplayed())
                assert.is_true(CalloutManager.GetAppendTimer())
            end)

            it("hides the presented gateway alert when the checkbox is turned off", function()
                Module:SetP2GatewayReminderEnabled(true)
                Module:SetP2Group(Module.P2_GROUP_LEFT)
                StartMythic()
                local pullStart = Timer.GetTime()
                AdvanceTo(pullStart + BossWindow().openAt)
                Chat.FireYell(".")
                AdvanceTo(pullStart + Timeline.P2_GATEWAY_AT)
                assert.equals(L.ULATEK_P2_GATEWAY_SAME_CALLOUT, CalloutManager.GetDisplayed())
                Module:SetP2GatewayReminderEnabled(false)
                assert.is_nil(CalloutManager.GetDisplayed())
            end)
        end)

        describe("P2.5 soak", function()
            local function MarkersWindow()
                return Timeline.GetMarkersPadWindow(Instance.DIFFICULTY_MYTHIC_RAID)
            end

            local function CaptureCloseAt()
                return MarkersWindow().closeAt + Timeline.PAD_SIGNAL_GRACE
            end

            local function Rt(index)
                return Chat.ReplaceIconAndGroupExpressions("{rt" .. index .. "}")
            end

            local function HitAt(pullStart, index)
                return pullStart + Timeline.P25_SOAK_HITS[index]
            end

            it("shows Group A's prepare callout as soon as a yell arrives", function()
                Module:SetP25SoakReminderEnabled(true)
                Module:SetP25SoakGroup(Module.P25_SOAK_A)
                StartMythic()
                local pullStart = Timer.GetTime()
                AdvanceTo(pullStart + MarkersWindow().openAt)
                Chat.FireYell(".")
                local expected = L.ULATEK_P25_SOAK_PREPARE:format(Rt(4))
                assert.equals(expected, CalloutManager.GetDisplayed())
                assert.equals(HitAt(pullStart, 1), CalloutManager.GetExpiresAt())
                assert.is_true(CalloutManager.GetAppendTimer())
            end)

            it("then sends Group A clockwise and counter-clockwise to later soaks", function()
                Module:SetP25SoakReminderEnabled(true)
                Module:SetP25SoakGroup(Module.P25_SOAK_A)
                StartMythic()
                local pullStart = Timer.GetTime()
                AdvanceTo(pullStart + MarkersWindow().openAt)
                Chat.FireYell(".")
                AdvanceTo(HitAt(pullStart, 1))
                assert.equals(TravelCallout("clockwise", 2), CalloutManager.GetDisplayed())
                assert.equals(HitAt(pullStart, 4), CalloutManager.GetExpiresAt())
                AdvanceTo(HitAt(pullStart, 4))
                assert.equals(TravelCallout("counterClockwise", 5), CalloutManager.GetDisplayed())
                assert.equals(HitAt(pullStart, 7), CalloutManager.GetExpiresAt())
                AdvanceTo(HitAt(pullStart, 7))
                assert.is_nil(CalloutManager.GetDisplayed())
            end)

            it("maps raid warning to order 2 and raid leader to order 3", function()
                Module:SetP25SoakReminderEnabled(true)
                Module:SetP25SoakGroup(Module.P25_SOAK_A)
                StartMythic()
                local pullStart = Timer.GetTime()
                AdvanceTo(pullStart + MarkersWindow().openAt)
                Chat.FireRaidWarning(".")
                assert.equals(L.ULATEK_P25_SOAK_PREPARE:format(Rt(5)), CalloutManager.GetDisplayed())
                EndEncounter(Instance.DIFFICULTY_MYTHIC_RAID)

                StartMythic()
                pullStart = Timer.GetTime()
                AdvanceTo(pullStart + MarkersWindow().openAt)
                Chat.FireRaidLeader(".")
                assert.equals(L.ULATEK_P25_SOAK_PREPARE:format(Rt(7)), CalloutManager.GetDisplayed())
            end)

            it("keeps the first signal in the marker window", function()
                Module:SetP25SoakReminderEnabled(true)
                Module:SetP25SoakGroup(Module.P25_SOAK_A)
                StartMythic()
                local pullStart = Timer.GetTime()
                AdvanceTo(pullStart + MarkersWindow().openAt)
                Chat.FireYell(".")
                Chat.FireRaidWarning(".")
                assert.equals(L.ULATEK_P25_SOAK_PREPARE:format(Rt(4)), CalloutManager.GetDisplayed())
            end)

            it("accepts a signal at the latency-extended close", function()
                Module:SetP25SoakReminderEnabled(true)
                Module:SetP25SoakGroup(Module.P25_SOAK_A)
                StartMythic()
                local pullStart = Timer.GetTime()
                AdvanceTo(pullStart + CaptureCloseAt())
                Chat.FireYell(".")
                -- Hit 1 is already over at 343s; remaining soaks still start.
                assert.equals(TravelCallout("clockwise", 2), CalloutManager.GetDisplayed())
            end)

            it("ignores signals outside the marker window", function()
                Module:SetP25SoakReminderEnabled(true)
                Module:SetP25SoakGroup(Module.P25_SOAK_A)
                StartMythic()
                local pullStart = Timer.GetTime()
                AdvanceTo(pullStart + MarkersWindow().openAt - 0.01)
                Chat.FireYell(".")
                AdvanceTo(pullStart + CaptureCloseAt() + 0.01)
                Chat.FireRaidWarning(".")
                AdvanceTo(HitAt(pullStart, 1))
                assert.is_nil(CalloutManager.GetDisplayed())
            end)

            it("does not treat raid chat as the raid-leader signal", function()
                Module:SetP25SoakReminderEnabled(true)
                Module:SetP25SoakGroup(Module.P25_SOAK_A)
                StartMythic()
                local pullStart = Timer.GetTime()
                AdvanceTo(pullStart + MarkersWindow().openAt)
                ns.Api.GameEvents.Fire("CHAT_MSG_RAID", ".")
                AdvanceTo(HitAt(pullStart, 1))
                assert.is_nil(CalloutManager.GetDisplayed())
            end)

            it("skips hits that already landed when the signal arrives", function()
                Module:SetP25SoakReminderEnabled(true)
                Module:SetP25SoakGroup(Module.P25_SOAK_A)
                StartMythic()
                local pullStart = Timer.GetTime()
                AdvanceTo(HitAt(pullStart, 1) + 0.1)
                Chat.FireYell(".")
                assert.equals(TravelCallout("clockwise", 2), CalloutManager.GetDisplayed())
                assert.equals(HitAt(pullStart, 4), CalloutManager.GetExpiresAt())
            end)

            it("shows Group C only two soaks", function()
                Module:SetP25SoakReminderEnabled(true)
                Module:SetP25SoakGroup(Module.P25_SOAK_C)
                StartMythic()
                local pullStart = Timer.GetTime()
                AdvanceTo(pullStart + MarkersWindow().openAt)
                Chat.FireYell(".")
                assert.equals(L.ULATEK_P25_SOAK_PREPARE:format(Rt(6)), CalloutManager.GetDisplayed())
                AdvanceTo(HitAt(pullStart, 3))
                assert.equals(TravelCallout("clockwise", 3), CalloutManager.GetDisplayed())
                AdvanceTo(HitAt(pullStart, 6))
                assert.is_nil(CalloutManager.GetDisplayed())
            end)

            it("uses the assigned world marker for the corner", function()
                Module:SetP25SoakReminderEnabled(true)
                Module:SetP25SoakGroup(Module.P25_SOAK_A)
                Module:SetCornerMarker(4, "SKULL")
                StartMythic()
                local pullStart = Timer.GetTime()
                AdvanceTo(pullStart + MarkersWindow().openAt)
                Chat.FireYell(".")
                assert.equals(L.ULATEK_P25_SOAK_PREPARE:format(Rt(8)), CalloutManager.GetDisplayed())
            end)

            it("does not show when the reminder is off", function()
                Module:SetP25SoakReminderEnabled(false)
                Module:SetP25SoakGroup(Module.P25_SOAK_A)
                StartMythic()
                local pullStart = Timer.GetTime()
                AdvanceTo(pullStart + MarkersWindow().openAt)
                Chat.FireYell(".")
                assert.is_nil(CalloutManager.GetDisplayed())
            end)

            it("shows nothing when no marker-window signal arrived", function()
                Module:SetP25SoakReminderEnabled(true)
                Module:SetP25SoakGroup(Module.P25_SOAK_A)
                StartMythic()
                AdvanceTo(Timer.GetTime() + Timeline.P25_SOAK_HITS[1])
                assert.is_nil(CalloutManager.GetDisplayed())
            end)

            it("hides the presented soak alert when the checkbox is turned off", function()
                Module:SetP25SoakReminderEnabled(true)
                Module:SetP25SoakGroup(Module.P25_SOAK_A)
                StartMythic()
                local pullStart = Timer.GetTime()
                AdvanceTo(pullStart + MarkersWindow().openAt)
                Chat.FireYell(".")
                assert.equals(L.ULATEK_P25_SOAK_PREPARE:format(Rt(4)), CalloutManager.GetDisplayed())
                Module:SetP25SoakReminderEnabled(false)
                assert.is_nil(CalloutManager.GetDisplayed())
            end)
        end)
    end)

    it("does not capture boss-side signals on Heroic", function()
        Module:SetP2GatewayReminderEnabled(true)
        StartEncounter(Instance.DIFFICULTY_HEROIC_RAID)
        local pullStart = Timer.GetTime()
        Timer.Advance(80)
        Chat.FireYell(".")
        Chat.FireRaidWarning(".")
        AdvanceTo(pullStart + Timeline.P2_GATEWAY_AT)
        assert.is_nil(CalloutManager.GetDisplayed())
    end)

    describe("pad test callouts", function()
        local function Rt(index)
            return Chat.ReplaceIconAndGroupExpressions("{rt" .. index .. "}")
        end

        it("shows checked Mythic schedule callouts at 3x", function()
            Module:SetWretchAoeReminderEnabled(true)
            Module:SetCausticWavesReminderEnabled(true)
            Module:StartPadTest()
            local pullStart = Timer.GetTime()
            local rate = Timeline.PAD_TEST_RATE
            AdvanceTo(pullStart + (MYTHIC_WRETCH[1] - WRETCH_LEAD) / rate)
            assert.equals(L.ULATEK_WRETCH_AOE_CALLOUT, CalloutManager.GetDisplayed())
            assert.equals(pullStart + MYTHIC_WRETCH[1] / rate, CalloutManager.GetExpiresAt())
            AdvanceTo(pullStart + (MYTHIC_WAVES[1] - WAVES_LEAD) / rate)
            assert.equals(L.ULATEK_CAUSTIC_WAVES_CALLOUT, CalloutManager.GetDisplayed())
            Module:EndPadTest()
            assert.is_nil(CalloutManager.GetDisplayed())
        end)

        it("does not show schedule callouts in pad test when those reminders are off", function()
            Module:StartPadTest()
            local pullStart = Timer.GetTime()
            local rate = Timeline.PAD_TEST_RATE
            AdvanceTo(pullStart + MYTHIC_WAVES[1] / rate)
            assert.is_nil(CalloutManager.GetDisplayed())
        end)

        it("shows custom second-wave text at 3x after wave and boss signals", function()
            Module:SetCausticWavesReminderEnabled(true)
            Module:SetCausticWaveCustomText("right_left", "自定义先右尾左")
            Module:StartPadTest()
            local pullStart = Timer.GetTime()
            local rate = Timeline.PAD_TEST_RATE
            local waves = Timeline.GetWavePadWindows(Instance.DIFFICULTY_MYTHIC_RAID)
            local boss = Timeline.GetBossPadWindow(Instance.DIFFICULTY_MYTHIC_RAID)
            AdvanceTo(pullStart + waves[1].openAt / rate)
            Chat.FireYell(".")
            AdvanceTo(pullStart + (MYTHIC_WAVES[1] - WAVES_LEAD) / rate)
            assert.equals(L.ULATEK_CAUSTIC_WAVES_LEFT_THEN_RIGHT, CalloutManager.GetDisplayed())
            AdvanceTo(pullStart + boss.openAt / rate)
            Chat.FireYell(".")
            AdvanceTo(pullStart + waves[2].openAt / rate)
            Chat.FireRaidWarning(".")
            AdvanceTo(pullStart + (MYTHIC_WAVES[2] - WAVES_LEAD) / rate)
            assert.equals("自定义先右尾左", CalloutManager.GetDisplayed())
            assert.equals(pullStart + (MYTHIC_WAVES[2] + WAVES_HOLD) / rate, CalloutManager.GetExpiresAt())
        end)

        it("shows the P2 gateway callout at 3x after a yell in the boss window", function()
            Module:SetP2GatewayReminderEnabled(true)
            Module:SetP2Group(Module.P2_GROUP_LEFT)
            Module:StartPadTest()
            local pullStart = Timer.GetTime()
            local rate = Timeline.PAD_TEST_RATE
            local window = Timeline.GetBossPadWindow(Instance.DIFFICULTY_MYTHIC_RAID)
            AdvanceTo(pullStart + window.openAt / rate)
            Chat.FireYell(".")
            AdvanceTo(pullStart + Timeline.P2_GATEWAY_AT / rate)
            assert.equals(L.ULATEK_P2_GATEWAY_SAME_CALLOUT, CalloutManager.GetDisplayed())
            local expiresAt = pullStart + Timeline.P2_GATEWAY_AT / rate + Timeline.P2_GATEWAY_COUNTDOWN / rate
            assert.equals(expiresAt, CalloutManager.GetExpiresAt())
            Module:EndPadTest()
            assert.is_nil(CalloutManager.GetDisplayed())
        end)

        it("does not show the P2 gateway callout in pad test when that reminder is off", function()
            Module:SetP2GatewayReminderEnabled(false)
            Module:SetP2Group(Module.P2_GROUP_LEFT)
            Module:StartPadTest()
            local pullStart = Timer.GetTime()
            local rate = Timeline.PAD_TEST_RATE
            local window = Timeline.GetBossPadWindow(Instance.DIFFICULTY_MYTHIC_RAID)
            AdvanceTo(pullStart + window.openAt / rate)
            Chat.FireYell(".")
            AdvanceTo(pullStart + Timeline.P2_GATEWAY_AT / rate)
            assert.is_nil(CalloutManager.GetDisplayed())
        end)

        it("shows Group A's prepare callout at 3x after a yell in the marker window", function()
            Module:SetP25SoakReminderEnabled(true)
            Module:SetP25SoakGroup(Module.P25_SOAK_A)
            Module:StartPadTest()
            local pullStart = Timer.GetTime()
            local rate = Timeline.PAD_TEST_RATE
            local window = Timeline.GetMarkersPadWindow(Instance.DIFFICULTY_MYTHIC_RAID)
            AdvanceTo(pullStart + window.openAt / rate)
            Chat.FireYell(".")
            assert.equals(L.ULATEK_P25_SOAK_PREPARE:format(Rt(4)), CalloutManager.GetDisplayed())
            assert.equals(pullStart + Timeline.P25_SOAK_HITS[1] / rate, CalloutManager.GetExpiresAt())
            assert.is_true(CalloutManager.GetAppendTimer())
        end)

        it("advances later soaks on the 3x clock and clears them when the test ends", function()
            Module:SetP25SoakReminderEnabled(true)
            Module:SetP25SoakGroup(Module.P25_SOAK_A)
            Module:StartPadTest()
            local pullStart = Timer.GetTime()
            local rate = Timeline.PAD_TEST_RATE
            local window = Timeline.GetMarkersPadWindow(Instance.DIFFICULTY_MYTHIC_RAID)
            AdvanceTo(pullStart + window.openAt / rate)
            Chat.FireYell(".")
            AdvanceTo(pullStart + Timeline.P25_SOAK_HITS[1] / rate)
            assert.equals(TravelCallout("clockwise", 2), CalloutManager.GetDisplayed())
            Module:EndPadTest()
            assert.is_nil(CalloutManager.GetDisplayed())
        end)

        it("does not show the P2.5 soak callout in pad test when that reminder is off", function()
            Module:SetP25SoakReminderEnabled(false)
            Module:SetP25SoakGroup(Module.P25_SOAK_A)
            Module:StartPadTest()
            local pullStart = Timer.GetTime()
            local rate = Timeline.PAD_TEST_RATE
            local window = Timeline.GetMarkersPadWindow(Instance.DIFFICULTY_MYTHIC_RAID)
            AdvanceTo(pullStart + window.openAt / rate)
            Chat.FireYell(".")
            assert.is_nil(CalloutManager.GetDisplayed())
        end)
    end)

    it("does not capture P2.5 soak signals on Heroic", function()
        Module:SetP25SoakReminderEnabled(true)
        StartEncounter(Instance.DIFFICULTY_HEROIC_RAID)
        Timer.Advance(325)
        Chat.FireYell(".")
        Chat.FireRaidWarning(".")
        Chat.FireRaidLeader(".")
        Timer.Advance(20)
        assert.is_nil(CalloutManager.GetDisplayed())
    end)
end)
