local Loader = require("helpers.loader")

describe("Ulatek alerts", function()
    local ns, Module, Encounter, Timer, CalloutManager, Instance, L, Chat, Timeline

    local HEROIC_WAVES = { 48, 100, 416.7, 471.7, 521.7, 566.7 }
    local MYTHIC_WAVES = { 56, 113, 426.7, 481.6, 531.7, 575.7 }
    local MYTHIC_WRETCH = { 38.4, 70.5, 107.8, 140.3, 464.9, 497 }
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
    ---@param steps integer
    ---@param rtIndex integer
    local function TravelCallout(walk, steps, rtIndex)
        local textures = ns.Assets.Textures
        local path = walk == "clockwise" and textures.CLOCKWISE or textures.COUNTER_CLOCKWISE
        local label = walk == "clockwise" and L.ULATEK_P25_SOAK_CLOCKWISE or L.ULATEK_P25_SOAK_COUNTER_CLOCKWISE
        return "|T" .. path .. ":28:28|t " .. label:format(steps, Rt(rtIndex))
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

        it("shows gap callout and does not hold later Caustic Waves callouts past the hit", function()
            Module:SetCausticWavesReminderEnabled(true)
            StartHeroic()
            local pullStart = Timer.GetTime()
            for index = 3, #HEROIC_WAVES do
                local hitAt = pullStart + HEROIC_WAVES[index]
                AdvanceTo(hitAt - WAVES_LEAD - 0.01)
                assert.is_nil(CalloutManager.GetDisplayed())
                Timer.Advance(0.01)
                assert.equals(L.ULATEK_CAUSTIC_WAVES_GAP_CALLOUT, CalloutManager.GetDisplayed())
                assert.equals(hitAt, CalloutManager.GetExpiresAt())
                AdvanceTo(hitAt)
                assert.is_nil(CalloutManager.GetDisplayed())
            end
        end)

        it("does not alert Wretch AoE", function()
            EnableAll()
            StartHeroic()
            local pullStart = Timer.GetTime()
            AdvanceTo(pullStart + MYTHIC_WRETCH[1])
            assert.is_nil(ActiveByText()[L.ULATEK_WRETCH_AOE_CALLOUT])
        end)

        it("does not alert Block Line", function()
            Module:SetBlockLineP1FirstReminderEnabled(true)
            Module:SetBlockLineP1SecondReminderEnabled(true)
            Module:SetBlockLineP3ReminderEnabled(true)
            StartHeroic()
            local pullStart = Timer.GetTime()
            for _, hit in ipairs({
                Timeline.BLOCK_LINE_P1_FIRST_AT,
                Timeline.BLOCK_LINE_P1_SECOND_AT,
                Timeline.BLOCK_LINE_P3_AT,
            }) do
                local hitAt = pullStart + hit
                AdvanceTo(hitAt - Timeline.BLOCK_LINE_LEAD)
                assert.is_nil(ActiveByText()[L.ULATEK_BLOCK_LINE_CALLOUT])
                assert.is_nil(ActiveByText()[L.ULATEK_BLOCK_LINE_PREPARE_CALLOUT])
                AdvanceTo(hitAt - Timeline.BLOCK_LINE_P1_SECOND_SWITCH_LEAD)
                assert.is_nil(ActiveByText()[L.ULATEK_BLOCK_LINE_CALLOUT])
            end
        end)

        it("does not show a disabled Caustic Waves alert", function()
            EnableAll()
            Module:SetCausticWavesReminderEnabled(false)
            StartHeroic()
            Timer.Advance(HEROIC_WAVES[1])
            assert.is_nil(CalloutManager.GetDisplayed())
        end)

        it("does not show Mythic-only P2 or P3 reminders", function()
            Module:SetP2PullLineReminderEnabled(true)
            Module:SetP2BigEggsReminderEnabled(true)
            Module:SetP3DestroyPlatformReminderEnabled(true)
            Module:SetP3SoakPlatform1Enabled(true)
            Module:SetP3SoakPlatform2Enabled(true)
            Module:SetP3SoakPlatform4Enabled(true)
            StartHeroic()
            local pullStart = Timer.GetTime()
            AdvanceTo(pullStart + Timeline.P2_PULL_WARDEN_AT)
            assert.is_nil(ActiveByText()[L.ULATEK_P2_PULL_WARDEN_CALLOUT])
            AdvanceTo(pullStart + Timeline.P2_PULL_LINE_AT)
            assert.is_nil(ActiveByText()[L.ULATEK_P2_PULL_LINE_CALLOUT])
            AdvanceTo(pullStart + Timeline.P2_BIG_EGGS_PICKUP_AT)
            assert.is_nil(ActiveByText()[L.ULATEK_P2_BIG_EGGS_PICKUP_CALLOUT])
            AdvanceTo(pullStart + Timeline.P2_BIG_EGGS_DEPOSIT_AT)
            assert.is_nil(ActiveByText()[L.ULATEK_P2_BIG_EGGS_DEPOSIT_CALLOUT])
            AdvanceTo(pullStart + Timeline.P3_SOAK_PLATFORM_1_AT - Timeline.P3_SOAK_PLATFORM_LEAD)
            assert.is_nil(ActiveByText()[L.ULATEK_P3_SERPENTS_BITE_SOAK_FRONT_LEFT_CALLOUT])
            AdvanceTo(pullStart + Timeline.P3_DESTROY_PLATFORM_MYTHIC_HITS[1] - Timeline.P3_DESTROY_PLATFORM_LEAD)
            assert.is_nil(ActiveByText()[L.ULATEK_P3_DESTROY_PLATFORM_CALLOUT])
            AdvanceTo(pullStart + Timeline.P3_SOAK_PLATFORM_2_AT - Timeline.P3_SOAK_PLATFORM_LEAD)
            assert.is_nil(ActiveByText()[L.ULATEK_P3_SERPENTS_BITE_SOAK_FRONT_RIGHT_CALLOUT])
            AdvanceTo(pullStart + Timeline.P3_SOAK_PLATFORM_4_AT - Timeline.P3_SOAK_PLATFORM_LEAD)
            assert.is_nil(ActiveByText()[L.ULATEK_P3_SERPENTS_BITE_SOAK_FRONT_LEFT_CALLOUT])
        end)

        describe("damage amp", function()
            it("shows potion prepare from 2:00.5 to 2:05.5, prepare from 2:10.5, then damage amp for 20s", function()
                Module:SetDamageAmpReminderEnabled(true)
                StartHeroic()
                local pullStart = Timer.GetTime()
                local potionAt = pullStart + Timeline.POTION_PREPARE_HEROIC_AT
                local prepareAt = pullStart + Timeline.DAMAGE_AMP_PREPARE_HEROIC_HITS[1]
                local vulnAt = prepareAt + Timeline.DAMAGE_AMP_LEAD
                AdvanceTo(potionAt - Timeline.POTION_PREPARE_HEROIC_LEAD - 0.01)
                assert.is_nil(ActiveByText()[L.ULATEK_POTION_PREPARE_CALLOUT])
                Timer.Advance(0.01)
                local potion = ActiveByText()[L.ULATEK_POTION_PREPARE_CALLOUT]
                assert.is_false(potion == nil)
                assert.equals(potionAt, potion.expiresAt)
                assert.is_true(potion.appendTimer)
                AdvanceTo(potionAt)
                assert.is_nil(ActiveByText()[L.ULATEK_POTION_PREPARE_CALLOUT])
                AdvanceTo(prepareAt - Timeline.DAMAGE_AMP_PREPARE_LEAD - 0.01)
                assert.is_nil(ActiveByText()[L.ULATEK_DAMAGE_AMP_PREPARE_CALLOUT])
                Timer.Advance(0.01)
                local prepare = ActiveByText()[L.ULATEK_DAMAGE_AMP_PREPARE_CALLOUT]
                assert.is_false(prepare == nil)
                assert.equals(prepareAt, prepare.expiresAt)
                assert.is_true(prepare.appendTimer)
                AdvanceTo(prepareAt)
                assert.is_nil(ActiveByText()[L.ULATEK_DAMAGE_AMP_PREPARE_CALLOUT])
                local vuln = ActiveByText()[L.ULATEK_DAMAGE_AMP_CALLOUT]
                assert.is_false(vuln == nil)
                assert.equals(vulnAt, vuln.expiresAt)
                AdvanceTo(vulnAt)
                assert.is_nil(ActiveByText()[L.ULATEK_DAMAGE_AMP_CALLOUT])
            end)

            it("shows prepare and damage amp for the second and third windows using standard wording", function()
                Module:SetDamageAmpReminderEnabled(true)
                StartHeroic()
                local pullStart = Timer.GetTime()
                for index = 2, 3 do
                    local prepareAt = pullStart + Timeline.DAMAGE_AMP_PREPARE_HEROIC_HITS[index]
                    local vulnAt = prepareAt + Timeline.DAMAGE_AMP_LEAD
                    AdvanceTo(prepareAt - Timeline.DAMAGE_AMP_PREPARE_LEAD)
                    assert.equals(L.ULATEK_DAMAGE_AMP_PREPARE_CALLOUT, CalloutManager.GetDisplayed())
                    assert.equals(prepareAt, CalloutManager.GetExpiresAt())
                    assert.is_nil(ActiveByText()[L.ULATEK_DAMAGE_AMP_PREPARE_POTION_CALLOUT])
                    AdvanceTo(prepareAt)
                    assert.equals(L.ULATEK_DAMAGE_AMP_CALLOUT, CalloutManager.GetDisplayed())
                    assert.equals(vulnAt, CalloutManager.GetExpiresAt())
                    AdvanceTo(vulnAt)
                    assert.is_nil(ActiveByText()[L.ULATEK_DAMAGE_AMP_CALLOUT])
                end
            end)

            it("does not show when the reminder is off", function()
                Module:SetDamageAmpReminderEnabled(false)
                StartHeroic()
                local pullStart = Timer.GetTime()
                AdvanceTo(pullStart + Timeline.POTION_PREPARE_HEROIC_AT - Timeline.POTION_PREPARE_HEROIC_LEAD)
                assert.is_nil(ActiveByText()[L.ULATEK_POTION_PREPARE_CALLOUT])
                AdvanceTo(pullStart + Timeline.DAMAGE_AMP_PREPARE_HEROIC_HITS[1] - Timeline.DAMAGE_AMP_PREPARE_LEAD)
                assert.is_nil(ActiveByText()[L.ULATEK_DAMAGE_AMP_PREPARE_CALLOUT])
                AdvanceTo(pullStart + Timeline.DAMAGE_AMP_PREPARE_HEROIC_HITS[1])
                assert.is_nil(ActiveByText()[L.ULATEK_DAMAGE_AMP_CALLOUT])
            end)
        end)

        it("shows Bloodlust 5s before 1:55.5 under damage-amp and expires at the hit", function()
            Module:SetDamageAmpReminderEnabled(true)
            StartHeroic()
            local pullStart = Timer.GetTime()
            local hitAt = pullStart + Timeline.BLOODLUST_HEROIC_AT
            AdvanceTo(hitAt - Timeline.BLOODLUST_LEAD - 0.01)
            assert.is_nil(ActiveByText()[L.ULATEK_BLOODLUST_CALLOUT])
            Timer.Advance(0.01)
            assert.equals(L.ULATEK_BLOODLUST_CALLOUT, CalloutManager.GetDisplayed())
            assert.equals(hitAt, CalloutManager.GetExpiresAt())
            assert.is_true(CalloutManager.GetAppendTimer())
            AdvanceTo(hitAt)
            assert.is_nil(ActiveByText()[L.ULATEK_BLOODLUST_CALLOUT])
        end)

        it("does not show Bloodlust when the damage-amp reminder is off", function()
            Module:SetDamageAmpReminderEnabled(false)
            StartHeroic()
            local pullStart = Timer.GetTime()
            AdvanceTo(pullStart + Timeline.BLOODLUST_HEROIC_AT - Timeline.BLOODLUST_LEAD)
            assert.is_nil(ActiveByText()[L.ULATEK_BLOODLUST_CALLOUT])
        end)

        it("hides an active Heroic Bloodlust alert when the damage-amp checkbox is turned off", function()
            Module:SetDamageAmpReminderEnabled(true)
            StartHeroic()
            local pullStart = Timer.GetTime()
            AdvanceTo(pullStart + Timeline.BLOODLUST_HEROIC_AT - Timeline.BLOODLUST_LEAD)
            assert.equals(L.ULATEK_BLOODLUST_CALLOUT, CalloutManager.GetDisplayed())
            Module:SetDamageAmpReminderEnabled(false)
            assert.is_nil(ActiveByText()[L.ULATEK_BLOODLUST_CALLOUT])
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
            assert.is_nil(CalloutManager.GetCurrent().speechRateOffset)
        end)

        describe("block line", function()
            it("shows P1 1st go callout 11s before 15.1s and expires at the hit", function()
                Module:SetBlockLineP1FirstReminderEnabled(true)
                StartMythic()
                local pullStart = Timer.GetTime()
                local hitAt = pullStart + Timeline.BLOCK_LINE_P1_FIRST_AT
                AdvanceTo(hitAt - Timeline.BLOCK_LINE_LEAD - 0.01)
                assert.is_nil(ActiveByText()[L.ULATEK_BLOCK_LINE_CALLOUT])
                Timer.Advance(0.01)
                local callout = ActiveByText()[L.ULATEK_BLOCK_LINE_CALLOUT]
                assert.is_false(callout == nil)
                assert.equals("Ulatek:blockLineP1First", callout.key)
                assert.equals(hitAt, callout.expiresAt)
                assert.is_true(callout.appendTimer)
                AdvanceTo(hitAt)
                assert.is_nil(ActiveByText()[L.ULATEK_BLOCK_LINE_CALLOUT])
                -- P1 2nd and P3 remain off.
                AdvanceTo(pullStart + Timeline.BLOCK_LINE_P1_SECOND_AT - Timeline.BLOCK_LINE_LEAD)
                assert.is_nil(ActiveByText()[L.ULATEK_BLOCK_LINE_PREPARE_CALLOUT])
                AdvanceTo(pullStart + Timeline.BLOCK_LINE_P3_AT - Timeline.BLOCK_LINE_LEAD)
                assert.is_nil(ActiveByText()[L.ULATEK_BLOCK_LINE_CALLOUT])
            end)

            it("shows P1 2nd prepare for 5s until -6s then go for 6s until the hit", function()
                Module:SetBlockLineP1SecondReminderEnabled(true)
                StartMythic()
                local pullStart = Timer.GetTime()
                local hitAt = pullStart + Timeline.BLOCK_LINE_P1_SECOND_AT
                local switchAt = hitAt - Timeline.BLOCK_LINE_P1_SECOND_SWITCH_LEAD
                AdvanceTo(hitAt - Timeline.BLOCK_LINE_LEAD - 0.01)
                assert.is_nil(ActiveByText()[L.ULATEK_BLOCK_LINE_PREPARE_CALLOUT])
                Timer.Advance(0.01)
                local prepare = ActiveByText()[L.ULATEK_BLOCK_LINE_PREPARE_CALLOUT]
                assert.is_false(prepare == nil)
                assert.equals("Ulatek:blockLineP1Second", prepare.key)
                assert.equals(switchAt, prepare.expiresAt)
                assert.is_true(prepare.appendTimer)

                AdvanceTo(switchAt - 0.01)
                assert.is_false(ActiveByText()[L.ULATEK_BLOCK_LINE_PREPARE_CALLOUT] == nil)
                assert.is_nil(ActiveByText()[L.ULATEK_BLOCK_LINE_CALLOUT])
                Timer.Advance(0.01)
                assert.is_nil(ActiveByText()[L.ULATEK_BLOCK_LINE_PREPARE_CALLOUT])
                local go = ActiveByText()[L.ULATEK_BLOCK_LINE_CALLOUT]
                assert.is_false(go == nil)
                assert.equals("Ulatek:blockLineP1Second", go.key)
                assert.equals(hitAt, go.expiresAt)
                assert.is_true(go.appendTimer)

                AdvanceTo(hitAt)
                assert.is_nil(ActiveByText()[L.ULATEK_BLOCK_LINE_CALLOUT])
            end)

            it("shows P3 go callout 11s before 443.29s and expires at the hit", function()
                Module:SetBlockLineP3ReminderEnabled(true)
                StartMythic()
                local pullStart = Timer.GetTime()
                local hitAt = pullStart + Timeline.BLOCK_LINE_P3_AT
                AdvanceTo(hitAt - Timeline.BLOCK_LINE_LEAD - 0.01)
                assert.is_nil(ActiveByText()[L.ULATEK_BLOCK_LINE_CALLOUT])
                Timer.Advance(0.01)
                local callout = ActiveByText()[L.ULATEK_BLOCK_LINE_CALLOUT]
                assert.is_false(callout == nil)
                assert.equals("Ulatek:blockLineP3", callout.key)
                assert.equals(hitAt, callout.expiresAt)
                assert.is_true(callout.appendTimer)
                AdvanceTo(hitAt)
                assert.is_nil(ActiveByText()[L.ULATEK_BLOCK_LINE_CALLOUT])
            end)

            it("does not show when all three reminders are off", function()
                Module:SetBlockLineP1FirstReminderEnabled(false)
                Module:SetBlockLineP1SecondReminderEnabled(false)
                Module:SetBlockLineP3ReminderEnabled(false)
                StartMythic()
                local pullStart = Timer.GetTime()
                for _, hit in ipairs({
                    Timeline.BLOCK_LINE_P1_FIRST_AT,
                    Timeline.BLOCK_LINE_P1_SECOND_AT,
                    Timeline.BLOCK_LINE_P3_AT,
                }) do
                    local hitAt = pullStart + hit
                    AdvanceTo(hitAt - Timeline.BLOCK_LINE_LEAD)
                    assert.is_nil(ActiveByText()[L.ULATEK_BLOCK_LINE_CALLOUT])
                    assert.is_nil(ActiveByText()[L.ULATEK_BLOCK_LINE_PREPARE_CALLOUT])
                    AdvanceTo(hitAt - Timeline.BLOCK_LINE_P1_SECOND_SWITCH_LEAD)
                    assert.is_nil(ActiveByText()[L.ULATEK_BLOCK_LINE_CALLOUT])
                end
            end)

            it("hides an active P1 2nd alert when turned off and does not switch at -6s", function()
                Module:SetBlockLineP1SecondReminderEnabled(true)
                StartMythic()
                local pullStart = Timer.GetTime()
                local hitAt = pullStart + Timeline.BLOCK_LINE_P1_SECOND_AT
                AdvanceTo(hitAt - Timeline.BLOCK_LINE_LEAD)
                assert.is_false(ActiveByText()[L.ULATEK_BLOCK_LINE_PREPARE_CALLOUT] == nil)
                Module:SetBlockLineP1SecondReminderEnabled(false)
                assert.is_nil(ActiveByText()[L.ULATEK_BLOCK_LINE_PREPARE_CALLOUT])
                AdvanceTo(hitAt - Timeline.BLOCK_LINE_P1_SECOND_SWITCH_LEAD)
                assert.is_nil(ActiveByText()[L.ULATEK_BLOCK_LINE_CALLOUT])
            end)
        end)

        it("shows Caustic Waves 5s before the first hit and holds 9s after", function()
            Module:SetCausticWavesReminderEnabled(true)
            StartMythic()
            local pullStart = Timer.GetTime()
            local hitAt = pullStart + MYTHIC_WAVES[1]
            AdvanceTo(hitAt - WAVES_LEAD)
            assert.equals(L.ULATEK_CAUSTIC_WAVES_CALLOUT, CalloutManager.GetDisplayed())
            assert.equals(hitAt + WAVES_HOLD, CalloutManager.GetExpiresAt())
            assert.equals(3, CalloutManager.GetCurrent().speechRateOffset)
            AdvanceTo(hitAt)
            assert.equals(L.ULATEK_CAUSTIC_WAVES_CALLOUT, CalloutManager.GetDisplayed())
            AdvanceTo(hitAt + WAVES_HOLD)
            assert.is_nil(CalloutManager.GetDisplayed())
        end)

        it("shows gap callout and does not hold later Caustic Waves callouts past the hit", function()
            Module:SetCausticWavesReminderEnabled(true)
            StartMythic()
            local pullStart = Timer.GetTime()
            for index = 3, #MYTHIC_WAVES do
                local hitAt = pullStart + MYTHIC_WAVES[index]
                AdvanceTo(hitAt - WAVES_LEAD - 0.01)
                assert.is_nil(CalloutManager.GetDisplayed())
                Timer.Advance(0.01)
                assert.equals(L.ULATEK_CAUSTIC_WAVES_GAP_CALLOUT, CalloutManager.GetDisplayed())
                assert.equals(hitAt, CalloutManager.GetExpiresAt())
                AdvanceTo(hitAt)
                assert.is_nil(CalloutManager.GetDisplayed())
            end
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
                assert.equals(3, current.speechRateOffset)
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
                assert.equals(L.ULATEK_CAUSTIC_WAVES_GAP_CALLOUT, CalloutManager.GetDisplayed())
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

            it("uses raid leader instead of raid warning for right boss surface under NSRT encoding", function()
                Module:SetP2GatewayReminderEnabled(true)
                Module:SetP2Group(Module.P2_GROUP_LEFT)
                Module:SetSignalEncoding(Module.SIGNAL_ENCODING_NSRT)

                StartMythic()
                local pullStart = Timer.GetTime()
                AdvanceTo(pullStart + BossWindow().openAt)
                -- Raid warning and plain raid chat are ignored under NSRT.
                Chat.FireRaidWarning(".")
                ns.Api.GameEvents.Fire("CHAT_MSG_RAID", ".")
                AdvanceTo(pullStart + Timeline.P2_GATEWAY_AT)
                assert.equals(L.ULATEK_P2_GATEWAY_FALLBACK_CALLOUT, CalloutManager.GetDisplayed())
                EndEncounter(Instance.DIFFICULTY_MYTHIC_RAID)

                StartMythic()
                pullStart = Timer.GetTime()
                AdvanceTo(pullStart + BossWindow().openAt)
                Chat.FireRaidLeader(".")
                AdvanceTo(pullStart + Timeline.P2_GATEWAY_AT)
                assert.equals(L.ULATEK_P2_GATEWAY_OPPOSITE_CALLOUT, CalloutManager.GetDisplayed())
                EndEncounter(Instance.DIFFICULTY_MYTHIC_RAID)

                -- Under default encoding, raid leader is ignored for boss surface.
                Module:SetSignalEncoding(Module.SIGNAL_ENCODING_DEFAULT)
                StartMythic()
                pullStart = Timer.GetTime()
                AdvanceTo(pullStart + BossWindow().openAt)
                Chat.FireRaidLeader(".")
                AdvanceTo(pullStart + Timeline.P2_GATEWAY_AT)
                assert.equals(L.ULATEK_P2_GATEWAY_FALLBACK_CALLOUT, CalloutManager.GetDisplayed())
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

        describe("P2 pull line", function()
            it("shows warden pull 5s before 3:15 and expires at the hit", function()
                Module:SetP2PullLineReminderEnabled(true)
                StartMythic()
                local pullStart = Timer.GetTime()
                local hitAt = pullStart + Timeline.P2_PULL_WARDEN_AT
                AdvanceTo(hitAt - Timeline.P2_PULL_WARDEN_LEAD - 0.01)
                assert.is_nil(ActiveByText()[L.ULATEK_P2_PULL_WARDEN_CALLOUT])
                Timer.Advance(0.01)
                assert.equals(L.ULATEK_P2_PULL_WARDEN_CALLOUT, CalloutManager.GetDisplayed())
                assert.equals(hitAt, CalloutManager.GetExpiresAt())
                assert.is_true(CalloutManager.GetAppendTimer())
                AdvanceTo(hitAt)
                assert.is_nil(ActiveByText()[L.ULATEK_P2_PULL_WARDEN_CALLOUT])
            end)

            it("shows 8s before 3:33 and expires at the hit", function()
                Module:SetP2PullLineReminderEnabled(true)
                StartMythic()
                local pullStart = Timer.GetTime()
                local hitAt = pullStart + Timeline.P2_PULL_LINE_AT
                AdvanceTo(hitAt - Timeline.P2_PULL_LINE_LEAD - 0.01)
                assert.is_nil(ActiveByText()[L.ULATEK_P2_PULL_LINE_CALLOUT])
                Timer.Advance(0.01)
                assert.equals(L.ULATEK_P2_PULL_LINE_CALLOUT, CalloutManager.GetDisplayed())
                assert.equals(hitAt, CalloutManager.GetExpiresAt())
                assert.is_true(CalloutManager.GetAppendTimer())
                assert.equals(5, CalloutManager.GetCurrent().voiceCountdown)
                AdvanceTo(hitAt)
                assert.is_nil(ActiveByText()[L.ULATEK_P2_PULL_LINE_CALLOUT])
            end)

            it("does not show when the reminder is off", function()
                Module:SetP2PullLineReminderEnabled(false)
                StartMythic()
                local pullStart = Timer.GetTime()
                AdvanceTo(pullStart + Timeline.P2_PULL_WARDEN_AT)
                assert.is_nil(ActiveByText()[L.ULATEK_P2_PULL_WARDEN_CALLOUT])
                AdvanceTo(pullStart + Timeline.P2_PULL_LINE_AT)
                assert.is_nil(ActiveByText()[L.ULATEK_P2_PULL_LINE_CALLOUT])
            end)

            it("hides the presented alert when the checkbox is turned off", function()
                Module:SetP2PullLineReminderEnabled(true)
                StartMythic()
                local pullStart = Timer.GetTime()
                AdvanceTo(pullStart + Timeline.P2_PULL_WARDEN_AT - Timeline.P2_PULL_WARDEN_LEAD)
                assert.equals(L.ULATEK_P2_PULL_WARDEN_CALLOUT, CalloutManager.GetDisplayed())
                Module:SetP2PullLineReminderEnabled(false)
                assert.is_nil(ActiveByText()[L.ULATEK_P2_PULL_WARDEN_CALLOUT])
                Module:SetP2PullLineReminderEnabled(true)
                AdvanceTo(pullStart + Timeline.P2_PULL_LINE_AT - Timeline.P2_PULL_LINE_LEAD)
                assert.equals(L.ULATEK_P2_PULL_LINE_CALLOUT, CalloutManager.GetDisplayed())
                Module:SetP2PullLineReminderEnabled(false)
                assert.is_nil(ActiveByText()[L.ULATEK_P2_PULL_LINE_CALLOUT])
            end)
        end)

        describe("P2 big eggs", function()
            it("shows pickup 15s before 4:16 then deposit until 4:32", function()
                Module:SetP2BigEggsReminderEnabled(true)
                StartMythic()
                local pullStart = Timer.GetTime()
                local pickupAt = pullStart + Timeline.P2_BIG_EGGS_PICKUP_AT
                local depositAt = pullStart + Timeline.P2_BIG_EGGS_DEPOSIT_AT
                AdvanceTo(pickupAt - Timeline.P2_BIG_EGGS_PICKUP_LEAD - 0.01)
                assert.is_nil(ActiveByText()[L.ULATEK_P2_BIG_EGGS_PICKUP_CALLOUT])
                Timer.Advance(0.01)
                assert.equals(L.ULATEK_P2_BIG_EGGS_PICKUP_CALLOUT, CalloutManager.GetDisplayed())
                assert.equals(pickupAt, CalloutManager.GetExpiresAt())
                assert.is_true(CalloutManager.GetAppendTimer())
                assert.equals(3, CalloutManager.GetCurrent().voiceCountdown)
                AdvanceTo(pickupAt)
                assert.is_nil(ActiveByText()[L.ULATEK_P2_BIG_EGGS_PICKUP_CALLOUT])
                assert.equals(L.ULATEK_P2_BIG_EGGS_DEPOSIT_CALLOUT, CalloutManager.GetDisplayed())
                assert.equals(depositAt, CalloutManager.GetExpiresAt())
                assert.is_true(CalloutManager.GetAppendTimer())
                assert.is_nil(CalloutManager.GetCurrent().voiceCountdown)
                AdvanceTo(depositAt)
                assert.is_nil(ActiveByText()[L.ULATEK_P2_BIG_EGGS_DEPOSIT_CALLOUT])
            end)

            it("does not show when the reminder is off", function()
                Module:SetP2BigEggsReminderEnabled(false)
                StartMythic()
                local pullStart = Timer.GetTime()
                AdvanceTo(pullStart + Timeline.P2_BIG_EGGS_PICKUP_AT)
                assert.is_nil(ActiveByText()[L.ULATEK_P2_BIG_EGGS_PICKUP_CALLOUT])
                AdvanceTo(pullStart + Timeline.P2_BIG_EGGS_DEPOSIT_AT)
                assert.is_nil(ActiveByText()[L.ULATEK_P2_BIG_EGGS_DEPOSIT_CALLOUT])
            end)

            it("hides the presented alert when the checkbox is turned off", function()
                Module:SetP2BigEggsReminderEnabled(true)
                StartMythic()
                local pullStart = Timer.GetTime()
                AdvanceTo(pullStart + Timeline.P2_BIG_EGGS_PICKUP_AT - Timeline.P2_BIG_EGGS_PICKUP_LEAD)
                assert.equals(L.ULATEK_P2_BIG_EGGS_PICKUP_CALLOUT, CalloutManager.GetDisplayed())
                Module:SetP2BigEggsReminderEnabled(false)
                assert.is_nil(ActiveByText()[L.ULATEK_P2_BIG_EGGS_PICKUP_CALLOUT])
                Module:SetP2BigEggsReminderEnabled(true)
                AdvanceTo(pullStart + Timeline.P2_BIG_EGGS_PICKUP_AT)
                assert.equals(L.ULATEK_P2_BIG_EGGS_DEPOSIT_CALLOUT, CalloutManager.GetDisplayed())
                Module:SetP2BigEggsReminderEnabled(false)
                assert.is_nil(ActiveByText()[L.ULATEK_P2_BIG_EGGS_DEPOSIT_CALLOUT])
            end)

            it("uses custom pickup time and keeps deposit 16s later without mutating the static schedule", function()
                Module:SetP2BigEggsReminderEnabled(true)
                Module:SetP2BigEggsPickupAt(265)
                StartMythic()
                local pullStart = Timer.GetTime()
                local pickupAt = pullStart + 265
                local depositAt = pickupAt + Timeline.P2_BIG_EGGS_DEPOSIT_LEAD

                -- Changing pickup mid-pull does not reschedule the active pull.
                Module:SetP2BigEggsPickupAt(250)

                AdvanceTo(pickupAt - Timeline.P2_BIG_EGGS_PICKUP_LEAD - 0.01)
                assert.is_nil(ActiveByText()[L.ULATEK_P2_BIG_EGGS_PICKUP_CALLOUT])
                Timer.Advance(0.01)
                assert.equals(L.ULATEK_P2_BIG_EGGS_PICKUP_CALLOUT, CalloutManager.GetDisplayed())
                assert.equals(pickupAt, CalloutManager.GetExpiresAt())
                assert.equals(3, CalloutManager.GetCurrent().voiceCountdown)

                AdvanceTo(pickupAt)
                assert.is_nil(ActiveByText()[L.ULATEK_P2_BIG_EGGS_PICKUP_CALLOUT])
                assert.equals(L.ULATEK_P2_BIG_EGGS_DEPOSIT_CALLOUT, CalloutManager.GetDisplayed())
                assert.equals(depositAt, CalloutManager.GetExpiresAt())
                assert.is_nil(CalloutManager.GetCurrent().voiceCountdown)

                AdvanceTo(depositAt)
                assert.is_nil(ActiveByText()[L.ULATEK_P2_BIG_EGGS_DEPOSIT_CALLOUT])

                local mythicSchedule = Timeline.GetSchedule(Instance.DIFFICULTY_MYTHIC_RAID)
                assert.equals(Timeline.P2_BIG_EGGS_PICKUP_AT, mythicSchedule[Timeline.P2_BIG_EGGS_PICKUP].hits[1])
                assert.equals(Timeline.P2_BIG_EGGS_DEPOSIT_AT, mythicSchedule[Timeline.P2_BIG_EGGS_DEPOSIT].hits[1])
            end)

            it("applies custom pickup time on Heroic as still disabled", function()
                Module:SetP2BigEggsReminderEnabled(true)
                Module:SetP2BigEggsPickupAt(250)
                StartEncounter(Instance.DIFFICULTY_HEROIC_RAID)
                local pullStart = Timer.GetTime()
                AdvanceTo(pullStart + 250 - Timeline.P2_BIG_EGGS_PICKUP_LEAD)
                assert.is_nil(ActiveByText()[L.ULATEK_P2_BIG_EGGS_PICKUP_CALLOUT])
                AdvanceTo(pullStart + 250)
                assert.is_nil(ActiveByText()[L.ULATEK_P2_BIG_EGGS_DEPOSIT_CALLOUT])
            end)

            it("uses custom pickup time in pad test at scaled rate", function()
                Module:SetP2BigEggsReminderEnabled(true)
                Module:SetP2BigEggsPickupAt(268)
                Module:StartPadTest()
                local pullStart = Timer.GetTime()
                local rate = Timeline.PAD_TEST_RATE
                AdvanceTo(pullStart + (268 - Timeline.P2_BIG_EGGS_PICKUP_LEAD) / rate)
                assert.equals(L.ULATEK_P2_BIG_EGGS_PICKUP_CALLOUT, CalloutManager.GetDisplayed())
                assert.equals(pullStart + 268 / rate, CalloutManager.GetExpiresAt())
                AdvanceTo(pullStart + 268 / rate)
                assert.equals(L.ULATEK_P2_BIG_EGGS_DEPOSIT_CALLOUT, CalloutManager.GetDisplayed())
                assert.equals(
                    pullStart + (268 + Timeline.P2_BIG_EGGS_DEPOSIT_LEAD) / rate,
                    CalloutManager.GetExpiresAt()
                )
                Module:EndPadTest()
            end)
        end)

        describe("damage amp", function()
            it("shows prepare 5s before 2:25.5 then damage amp until 20s later", function()
                Module:SetDamageAmpReminderEnabled(true)
                StartMythic()
                local pullStart = Timer.GetTime()
                local prepareAt = pullStart + Timeline.DAMAGE_AMP_PREPARE_MYTHIC_HITS[1]
                local vulnAt = prepareAt + Timeline.DAMAGE_AMP_LEAD
                AdvanceTo(prepareAt - Timeline.DAMAGE_AMP_PREPARE_LEAD - 0.01)
                assert.is_nil(ActiveByText()[L.ULATEK_DAMAGE_AMP_PREPARE_CALLOUT])
                Timer.Advance(0.01)
                assert.equals(L.ULATEK_DAMAGE_AMP_PREPARE_CALLOUT, CalloutManager.GetDisplayed())
                assert.equals(prepareAt, CalloutManager.GetExpiresAt())
                assert.is_true(CalloutManager.GetAppendTimer())
                AdvanceTo(prepareAt)
                assert.is_nil(ActiveByText()[L.ULATEK_DAMAGE_AMP_PREPARE_CALLOUT])
                assert.equals(L.ULATEK_DAMAGE_AMP_CALLOUT, CalloutManager.GetDisplayed())
                assert.equals(vulnAt, CalloutManager.GetExpiresAt())
                AdvanceTo(vulnAt)
                assert.is_nil(ActiveByText()[L.ULATEK_DAMAGE_AMP_CALLOUT])
            end)

            it("shows combined Bloodlust and potion prepare 5s before 4:44.5 without a separate Bloodlust alert", function()
                Module:SetDamageAmpReminderEnabled(true)
                StartMythic()
                local pullStart = Timer.GetTime()
                local hitAt = pullStart + Timeline.POTION_PREPARE_MYTHIC_AT
                AdvanceTo(hitAt - 10 - Timeline.BLOODLUST_LEAD)
                assert.is_nil(ActiveByText()[L.ULATEK_BLOODLUST_CALLOUT])
                AdvanceTo(hitAt - Timeline.POTION_PREPARE_MYTHIC_LEAD - 0.01)
                assert.is_nil(ActiveByText()[L.ULATEK_BLOODLUST_CALLOUT])
                assert.is_nil(ActiveByText()[L.ULATEK_BLOODLUST_POTION_PREPARE_CALLOUT])
                Timer.Advance(0.01)
                assert.equals(L.ULATEK_BLOODLUST_POTION_PREPARE_CALLOUT, CalloutManager.GetDisplayed())
                assert.equals(hitAt, CalloutManager.GetExpiresAt())
                AdvanceTo(hitAt)
                assert.is_nil(ActiveByText()[L.ULATEK_BLOODLUST_POTION_PREPARE_CALLOUT])
            end)

            it("uses the potion-prepare wording for the third damage-amp prepare", function()
                Module:SetDamageAmpReminderEnabled(true)
                StartMythic()
                local pullStart = Timer.GetTime()
                local prepareAt = pullStart + Timeline.DAMAGE_AMP_PREPARE_MYTHIC_HITS[3]
                AdvanceTo(prepareAt - Timeline.DAMAGE_AMP_PREPARE_LEAD)
                assert.equals(L.ULATEK_DAMAGE_AMP_PREPARE_POTION_CALLOUT, CalloutManager.GetDisplayed())
                assert.equals(prepareAt, CalloutManager.GetExpiresAt())
                AdvanceTo(prepareAt)
                assert.equals(L.ULATEK_DAMAGE_AMP_CALLOUT, CalloutManager.GetDisplayed())
            end)

            it("does not show when the reminder is off", function()
                Module:SetDamageAmpReminderEnabled(false)
                StartMythic()
                local pullStart = Timer.GetTime()
                AdvanceTo(pullStart + Timeline.DAMAGE_AMP_PREPARE_MYTHIC_HITS[1])
                assert.is_nil(ActiveByText()[L.ULATEK_DAMAGE_AMP_PREPARE_CALLOUT])
                assert.is_nil(ActiveByText()[L.ULATEK_DAMAGE_AMP_CALLOUT])
                AdvanceTo(pullStart + Timeline.POTION_PREPARE_MYTHIC_AT)
                assert.is_nil(ActiveByText()[L.ULATEK_BLOODLUST_POTION_PREPARE_CALLOUT])
            end)

            it("hides every damage-amp callout when the checkbox is turned off", function()
                Module:SetDamageAmpReminderEnabled(true)
                StartMythic()
                local pullStart = Timer.GetTime()
                AdvanceTo(pullStart + Timeline.POTION_PREPARE_MYTHIC_AT - Timeline.POTION_PREPARE_MYTHIC_LEAD)
                assert.equals(L.ULATEK_BLOODLUST_POTION_PREPARE_CALLOUT, CalloutManager.GetDisplayed())
                Module:SetDamageAmpReminderEnabled(false)
                assert.is_nil(ActiveByText()[L.ULATEK_BLOODLUST_POTION_PREPARE_CALLOUT])
                AdvanceTo(pullStart + Timeline.DAMAGE_AMP_PREPARE_MYTHIC_HITS[2])
                assert.is_nil(ActiveByText()[L.ULATEK_DAMAGE_AMP_PREPARE_CALLOUT])
                assert.is_nil(ActiveByText()[L.ULATEK_DAMAGE_AMP_CALLOUT])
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

            it("shows each group's staging prepare callout right after the 2nd damage amp until Hit 1", function()
                local cases = {
                    { group = Module.P25_SOAK_A, corner = 4 },
                    { group = Module.P25_SOAK_B, corner = 8 },
                    { group = Module.P25_SOAK_C, corner = 6 },
                }
                for _, case in ipairs(cases) do
                    Module:SetP25SoakReminderEnabled(true)
                    Module:SetP25SoakGroup(case.group)
                    StartMythic()
                    local pullStart = Timer.GetTime()
                    AdvanceTo(pullStart + Timeline.P25_SOAK_PREPARE_AT - 0.01)
                    assert.is_nil(CalloutManager.GetDisplayed())
                    AdvanceTo(pullStart + Timeline.P25_SOAK_PREPARE_AT)
                    assert.equals(L.ULATEK_P25_SOAK_PREPARE:format(Rt(case.corner)), CalloutManager.GetDisplayed())
                    assert.equals(HitAt(pullStart, 1), CalloutManager.GetExpiresAt())
                    assert.is_true(CalloutManager.GetAppendTimer())
                    AdvanceTo(HitAt(pullStart, 1))
                    assert.is_nil(CalloutManager.GetDisplayed())
                    EndEncounter(Instance.DIFFICULTY_MYTHIC_RAID)
                end
            end)

            it("includes the boss-facing clock hour in the prepare callout when boss side is known", function()
                local bossWindow = Timeline.GetBossPadWindow(Instance.DIFFICULTY_MYTHIC_RAID)
                local cases = {
                    { group = Module.P25_SOAK_A, corner = 4, side = "left", hour = 2 },
                    { group = Module.P25_SOAK_A, corner = 4, side = "right", hour = 8 },
                    { group = Module.P25_SOAK_B, corner = 8, side = "left", hour = 8 },
                    { group = Module.P25_SOAK_B, corner = 8, side = "right", hour = 2 },
                    { group = Module.P25_SOAK_C, corner = 6, side = "left", hour = 11 },
                    { group = Module.P25_SOAK_C, corner = 6, side = "right", hour = 5 },
                }
                for _, case in ipairs(cases) do
                    Module:SetP25SoakReminderEnabled(true)
                    Module:SetP25SoakGroup(case.group)
                    StartMythic()
                    local pullStart = Timer.GetTime()
                    AdvanceTo(pullStart + bossWindow.openAt + 0.1)
                    if case.side == "left" then
                        Chat.FireYell(".")
                    else
                        Chat.FireRaidWarning(".")
                    end
                    AdvanceTo(pullStart + Timeline.P25_SOAK_PREPARE_AT)
                    assert.equals(
                        L.ULATEK_P25_SOAK_PREPARE_CLOCK:format(Rt(case.corner), case.hour),
                        CalloutManager.GetDisplayed()
                    )
                    -- First soak after marker signal stays plain without clock direction.
                    AdvanceTo(pullStart + MarkersWindow().openAt)
                    Chat.FireYell(".")
                    if case.group == Module.P25_SOAK_A then
                        assert.equals(L.ULATEK_P25_SOAK_GO:format(Rt(4)), CalloutManager.GetDisplayed())
                    end
                    EndEncounter(Instance.DIFFICULTY_MYTHIC_RAID)
                end
            end)

            it("replaces Group A's staging prepare callout as soon as a yell arrives", function()
                Module:SetP25SoakReminderEnabled(true)
                Module:SetP25SoakGroup(Module.P25_SOAK_A)
                StartMythic()
                local pullStart = Timer.GetTime()
                AdvanceTo(pullStart + Timeline.P25_SOAK_PREPARE_AT)
                assert.equals(L.ULATEK_P25_SOAK_PREPARE:format(Rt(4)), CalloutManager.GetDisplayed())
                AdvanceTo(pullStart + MarkersWindow().openAt)
                Chat.FireYell(".")
                local expected = L.ULATEK_P25_SOAK_GO:format(Rt(4))
                assert.equals(expected, CalloutManager.GetDisplayed())
                assert.equals(1, #CalloutManager.GetActive())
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
                assert.equals(TravelCallout("clockwise", 2, 2), CalloutManager.GetDisplayed())
                assert.equals(HitAt(pullStart, 4), CalloutManager.GetExpiresAt())
                AdvanceTo(HitAt(pullStart, 4))
                assert.equals(TravelCallout("counterClockwise", 1, 3), CalloutManager.GetDisplayed())
                assert.equals(HitAt(pullStart, 6), CalloutManager.GetExpiresAt())
                AdvanceTo(HitAt(pullStart, 6))
                assert.is_nil(CalloutManager.GetDisplayed())
            end)

            it("maps raid warning to order 2 and raid leader to order 3", function()
                Module:SetP25SoakReminderEnabled(true)
                Module:SetP25SoakGroup(Module.P25_SOAK_A)
                StartMythic()
                local pullStart = Timer.GetTime()
                AdvanceTo(pullStart + MarkersWindow().openAt)
                Chat.FireRaidWarning(".")
                assert.equals(L.ULATEK_P25_SOAK_GO:format(Rt(5)), CalloutManager.GetDisplayed())
                assert.equals(HitAt(pullStart, 1), CalloutManager.GetExpiresAt())
                AdvanceTo(HitAt(pullStart, 1))
                assert.equals(TravelCallout("clockwise", 2, 3), CalloutManager.GetDisplayed())
                assert.equals(HitAt(pullStart, 4), CalloutManager.GetExpiresAt())
                AdvanceTo(HitAt(pullStart, 4))
                assert.equals(TravelCallout("counterClockwise", 1, 4), CalloutManager.GetDisplayed())
                assert.equals(HitAt(pullStart, 7), CalloutManager.GetExpiresAt())
                EndEncounter(Instance.DIFFICULTY_MYTHIC_RAID)

                StartMythic()
                pullStart = Timer.GetTime()
                AdvanceTo(pullStart + MarkersWindow().openAt)
                Chat.FireRaidLeader(".")
                assert.equals(L.ULATEK_P25_SOAK_GO:format(Rt(3)), CalloutManager.GetDisplayed())
                assert.equals(HitAt(pullStart, 2), CalloutManager.GetExpiresAt())
                AdvanceTo(HitAt(pullStart, 2))
                assert.equals(TravelCallout("counterClockwise", 1, 4), CalloutManager.GetDisplayed())
                assert.equals(HitAt(pullStart, 5), CalloutManager.GetExpiresAt())
                AdvanceTo(HitAt(pullStart, 5))
                assert.equals(TravelCallout("clockwise", 2, 2), CalloutManager.GetDisplayed())
                assert.equals(HitAt(pullStart, 8), CalloutManager.GetExpiresAt())
            end)

            it("assigns Group B hits 1, 4, 6 on order 3", function()
                Module:SetP25SoakReminderEnabled(true)
                Module:SetP25SoakGroup(Module.P25_SOAK_B)
                StartMythic()
                local pullStart = Timer.GetTime()
                AdvanceTo(pullStart + MarkersWindow().openAt)
                Chat.FireRaidLeader(".")
                assert.equals(L.ULATEK_P25_SOAK_GO:format(Rt(7)), CalloutManager.GetDisplayed())
                assert.equals(HitAt(pullStart, 1), CalloutManager.GetExpiresAt())
                AdvanceTo(HitAt(pullStart, 1))
                assert.equals(TravelCallout("counterClockwise", 2, 1), CalloutManager.GetDisplayed())
                assert.equals(HitAt(pullStart, 4), CalloutManager.GetExpiresAt())
                AdvanceTo(HitAt(pullStart, 4))
                assert.equals(TravelCallout("clockwise", 1, 8), CalloutManager.GetDisplayed())
                assert.equals(HitAt(pullStart, 6), CalloutManager.GetExpiresAt())
                AdvanceTo(HitAt(pullStart, 6))
                assert.is_nil(CalloutManager.GetDisplayed())
            end)

            it("keeps the first signal in the marker window", function()
                Module:SetP25SoakReminderEnabled(true)
                Module:SetP25SoakGroup(Module.P25_SOAK_A)
                StartMythic()
                local pullStart = Timer.GetTime()
                AdvanceTo(pullStart + MarkersWindow().openAt)
                Chat.FireYell(".")
                Chat.FireRaidWarning(".")
                assert.equals(L.ULATEK_P25_SOAK_GO:format(Rt(4)), CalloutManager.GetDisplayed())
            end)

            it("accepts a signal at the latency-extended close", function()
                Module:SetP25SoakReminderEnabled(true)
                Module:SetP25SoakGroup(Module.P25_SOAK_A)
                StartMythic()
                local pullStart = Timer.GetTime()
                AdvanceTo(pullStart + CaptureCloseAt())
                Chat.FireYell(".")
                -- Hit 1 is already over at 343s; remaining soaks still start.
                assert.equals(TravelCallout("clockwise", 2, 2), CalloutManager.GetDisplayed())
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
                assert.equals(TravelCallout("clockwise", 2, 2), CalloutManager.GetDisplayed())
                assert.equals(HitAt(pullStart, 4), CalloutManager.GetExpiresAt())
            end)

            it("shows Group C only two soaks", function()
                Module:SetP25SoakReminderEnabled(true)
                Module:SetP25SoakGroup(Module.P25_SOAK_C)
                StartMythic()
                local pullStart = Timer.GetTime()
                AdvanceTo(pullStart + MarkersWindow().openAt)
                Chat.FireYell(".")
                assert.equals(L.ULATEK_P25_SOAK_GO:format(Rt(6)), CalloutManager.GetDisplayed())
                assert.equals(HitAt(pullStart, 3), CalloutManager.GetExpiresAt())
                AdvanceTo(HitAt(pullStart, 3))
                assert.equals(TravelCallout("clockwise", 1, 5), CalloutManager.GetDisplayed())
                assert.equals(HitAt(pullStart, 7), CalloutManager.GetExpiresAt())
                AdvanceTo(HitAt(pullStart, 7))
                assert.is_nil(CalloutManager.GetDisplayed())
            end)

            it("uses the assigned world marker for the corner", function()
                Module:SetP25SoakReminderEnabled(true)
                Module:SetP25SoakGroup(Module.P25_SOAK_A)
                Module:SetCornerMarker(4, "SKULL")
                StartMythic()
                local pullStart = Timer.GetTime()
                AdvanceTo(pullStart + Timeline.P25_SOAK_PREPARE_AT)
                assert.equals(L.ULATEK_P25_SOAK_PREPARE:format(Rt(8)), CalloutManager.GetDisplayed())
                AdvanceTo(pullStart + MarkersWindow().openAt)
                Chat.FireYell(".")
                assert.equals(L.ULATEK_P25_SOAK_GO:format(Rt(8)), CalloutManager.GetDisplayed())
            end)

            it("does not show when the reminder is off", function()
                Module:SetP25SoakReminderEnabled(false)
                Module:SetP25SoakGroup(Module.P25_SOAK_A)
                StartMythic()
                local pullStart = Timer.GetTime()
                AdvanceTo(pullStart + Timeline.P25_SOAK_PREPARE_AT)
                assert.is_nil(CalloutManager.GetDisplayed())
                AdvanceTo(pullStart + MarkersWindow().openAt)
                Chat.FireYell(".")
                assert.is_nil(CalloutManager.GetDisplayed())
            end)

            it("clears the staging prepare alert at Hit 1 when no marker-window signal arrived", function()
                Module:SetP25SoakReminderEnabled(true)
                Module:SetP25SoakGroup(Module.P25_SOAK_A)
                StartMythic()
                local pullStart = Timer.GetTime()
                AdvanceTo(pullStart + Timeline.P25_SOAK_PREPARE_AT)
                assert.equals(L.ULATEK_P25_SOAK_PREPARE:format(Rt(4)), CalloutManager.GetDisplayed())
                AdvanceTo(HitAt(pullStart, 1))
                assert.is_nil(CalloutManager.GetDisplayed())
            end)

            it("hides the presented soak alert when the checkbox is turned off", function()
                Module:SetP25SoakReminderEnabled(true)
                Module:SetP25SoakGroup(Module.P25_SOAK_A)
                StartMythic()
                local pullStart = Timer.GetTime()
                AdvanceTo(pullStart + MarkersWindow().openAt)
                Chat.FireYell(".")
                assert.equals(L.ULATEK_P25_SOAK_GO:format(Rt(4)), CalloutManager.GetDisplayed())
                Module:SetP25SoakReminderEnabled(false)
                assert.is_nil(CalloutManager.GetDisplayed())
            end)

            it("decodes signals according to DFT and NSRT encoding presets", function()
                -- For Group A: corner 4 starts at corner 4, corner 5 starts at corner 5, corner 7 starts at corner 3.
                local cases = {
                    {
                        encoding = Module.SIGNAL_ENCODING_DFT,
                        yellCorner = 5,
                        rwCorner = 4,
                        rlCorner = 3,
                    },
                    {
                        encoding = Module.SIGNAL_ENCODING_NSRT,
                        yellCorner = 5,
                        rwCorner = 3,
                        rlCorner = 4,
                    },
                }
                for _, case in ipairs(cases) do
                    Module:SetP25SoakReminderEnabled(true)
                    Module:SetP25SoakGroup(Module.P25_SOAK_A)
                    Module:SetSignalEncoding(case.encoding)

                    local signals = {
                        { fire = Chat.FireYell, expected = case.yellCorner },
                        { fire = Chat.FireRaidWarning, expected = case.rwCorner },
                        { fire = Chat.FireRaidLeader, expected = case.rlCorner },
                    }
                    for _, signal in ipairs(signals) do
                        StartMythic()
                        local pullStart = Timer.GetTime()
                        AdvanceTo(pullStart + MarkersWindow().openAt)
                        signal.fire(".")
                        assert.equals(L.ULATEK_P25_SOAK_GO:format(Rt(signal.expected)), CalloutManager.GetDisplayed())
                        EndEncounter(Instance.DIFFICULTY_MYTHIC_RAID)
                    end
                end
            end)
        end)

        describe("P3 destroy platform", function()
            it("shows 8s before 7:20.2, 8:11.1, and 9:12.1 and expires at each hit", function()
                Module:SetP3DestroyPlatformReminderEnabled(true)
                StartMythic()
                local pullStart = Timer.GetTime()
                local expectedHits = { 7 * 60 + 20.2, 8 * 60 + 11.1, 9 * 60 + 12.1 }
                for index = 1, #expectedHits do
                    local hitAt = pullStart + expectedHits[index]
                    AdvanceTo(hitAt - 8 - 0.01)
                    assert.is_nil(ActiveByText()[L.ULATEK_P3_DESTROY_PLATFORM_CALLOUT])
                    Timer.Advance(0.01)
                    local active = ActiveByText()[L.ULATEK_P3_DESTROY_PLATFORM_CALLOUT]
                    assert.is_false(active == nil)
                    assert.equals(hitAt, active.expiresAt)
                    assert.is_true(active.appendTimer)
                    AdvanceTo(hitAt)
                    assert.is_nil(ActiveByText()[L.ULATEK_P3_DESTROY_PLATFORM_CALLOUT])
                end
            end)

            it("does not show when the reminder is off", function()
                Module:SetP3DestroyPlatformReminderEnabled(false)
                StartMythic()
                local pullStart = Timer.GetTime()
                AdvanceTo(pullStart + Timeline.P3_DESTROY_PLATFORM_MYTHIC_HITS[1] - Timeline.P3_DESTROY_PLATFORM_LEAD)
                assert.is_nil(ActiveByText()[L.ULATEK_P3_DESTROY_PLATFORM_CALLOUT])
            end)

            it("hides an active alert when the checkbox is turned off", function()
                Module:SetP3DestroyPlatformReminderEnabled(true)
                StartMythic()
                local pullStart = Timer.GetTime()
                AdvanceTo(pullStart + Timeline.P3_DESTROY_PLATFORM_MYTHIC_HITS[1] - Timeline.P3_DESTROY_PLATFORM_LEAD)
                assert.is_false(ActiveByText()[L.ULATEK_P3_DESTROY_PLATFORM_CALLOUT] == nil)
                Module:SetP3DestroyPlatformReminderEnabled(false)
                assert.is_nil(ActiveByText()[L.ULATEK_P3_DESTROY_PLATFORM_CALLOUT])
            end)
        end)

        describe("P3 platform soak tasks", function()
            it("shows 10s before 6:42.1, 7:46.2, and 9:30.1 with directional wording and expires at each hit", function()
                Module:SetP3SoakPlatform1Enabled(true)
                Module:SetP3SoakPlatform2Enabled(true)
                Module:SetP3SoakPlatform4Enabled(true)
                StartMythic()
                local pullStart = Timer.GetTime()
                local expected = {
                    { at = 6 * 60 + 42.1, text = L.ULATEK_P3_SERPENTS_BITE_SOAK_FRONT_LEFT_CALLOUT },
                    { at = 7 * 60 + 46.2, text = L.ULATEK_P3_SERPENTS_BITE_SOAK_FRONT_RIGHT_CALLOUT },
                    { at = 9 * 60 + 30.1, text = L.ULATEK_P3_SERPENTS_BITE_SOAK_FRONT_LEFT_CALLOUT },
                }
                for index = 1, #expected do
                    local hitAt = pullStart + expected[index].at
                    local text = expected[index].text
                    AdvanceTo(hitAt - 10 - 0.01)
                    assert.is_nil(ActiveByText()[text])
                    Timer.Advance(0.01)
                    local active = ActiveByText()[text]
                    assert.is_false(active == nil)
                    assert.equals(hitAt, active.expiresAt)
                    assert.is_true(active.appendTimer)
                    AdvanceTo(hitAt)
                    assert.is_nil(ActiveByText()[text])
                end
            end)

            it("gates each platform soak independently by its own checkbox", function()
                Module:SetP3SoakPlatform2Enabled(true)
                StartMythic()
                local pullStart = Timer.GetTime()
                AdvanceTo(pullStart + Timeline.P3_SOAK_PLATFORM_1_AT - Timeline.P3_SOAK_PLATFORM_LEAD)
                assert.is_nil(ActiveByText()[L.ULATEK_P3_SERPENTS_BITE_SOAK_FRONT_LEFT_CALLOUT])
                AdvanceTo(pullStart + Timeline.P3_SOAK_PLATFORM_2_AT - Timeline.P3_SOAK_PLATFORM_LEAD)
                assert.is_false(ActiveByText()[L.ULATEK_P3_SERPENTS_BITE_SOAK_FRONT_RIGHT_CALLOUT] == nil)
                AdvanceTo(pullStart + Timeline.P3_SOAK_PLATFORM_4_AT - Timeline.P3_SOAK_PLATFORM_LEAD)
                assert.is_nil(ActiveByText()[L.ULATEK_P3_SERPENTS_BITE_SOAK_FRONT_LEFT_CALLOUT])
            end)

            it("hides an active soak alert when its checkbox is turned off", function()
                Module:SetP3SoakPlatform1Enabled(true)
                StartMythic()
                local pullStart = Timer.GetTime()
                AdvanceTo(pullStart + Timeline.P3_SOAK_PLATFORM_1_AT - Timeline.P3_SOAK_PLATFORM_LEAD)
                assert.is_false(ActiveByText()[L.ULATEK_P3_SERPENTS_BITE_SOAK_FRONT_LEFT_CALLOUT] == nil)
                Module:SetP3SoakPlatform1Enabled(false)
                assert.is_nil(ActiveByText()[L.ULATEK_P3_SERPENTS_BITE_SOAK_FRONT_LEFT_CALLOUT])
            end)

            it("does not show soak alerts when Serpent's Bite reminder is off", function()
                Module:SetP3SerpentsBiteReminderEnabled(false)
                Module:SetP3SoakPlatform1Enabled(true)
                Module:SetP3SoakPlatform2Enabled(true)
                Module:SetP3SoakPlatform4Enabled(true)
                StartMythic()
                local pullStart = Timer.GetTime()
                AdvanceTo(pullStart + Timeline.P3_SOAK_PLATFORM_1_AT - Timeline.P3_SOAK_PLATFORM_LEAD)
                assert.is_nil(ActiveByText()[L.ULATEK_P3_SERPENTS_BITE_SOAK_FRONT_LEFT_CALLOUT])
                AdvanceTo(pullStart + Timeline.P3_SOAK_PLATFORM_2_AT - Timeline.P3_SOAK_PLATFORM_LEAD)
                assert.is_nil(ActiveByText()[L.ULATEK_P3_SERPENTS_BITE_SOAK_FRONT_RIGHT_CALLOUT])
                AdvanceTo(pullStart + Timeline.P3_SOAK_PLATFORM_4_AT - Timeline.P3_SOAK_PLATFORM_LEAD)
                assert.is_nil(ActiveByText()[L.ULATEK_P3_SERPENTS_BITE_SOAK_FRONT_LEFT_CALLOUT])
            end)

            it("hides an active soak alert when Serpent's Bite reminder is turned off", function()
                Module:SetP3SerpentsBiteReminderEnabled(true)
                Module:SetP3SoakPlatform1Enabled(true)
                StartMythic()
                local pullStart = Timer.GetTime()
                AdvanceTo(pullStart + Timeline.P3_SOAK_PLATFORM_1_AT - Timeline.P3_SOAK_PLATFORM_LEAD)
                assert.is_false(ActiveByText()[L.ULATEK_P3_SERPENTS_BITE_SOAK_FRONT_LEFT_CALLOUT] == nil)
                Module:SetP3SerpentsBiteReminderEnabled(false)
                assert.is_nil(ActiveByText()[L.ULATEK_P3_SERPENTS_BITE_SOAK_FRONT_LEFT_CALLOUT])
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
            local expiresAt = pullStart + (Timeline.P2_GATEWAY_AT + Timeline.P2_GATEWAY_COUNTDOWN) / rate
            assert.equals(expiresAt, CalloutManager.GetExpiresAt())
            Module:EndPadTest()
            assert.is_nil(CalloutManager.GetDisplayed())
        end)

        it("shows P2 pull-line and big-eggs callouts at 3x", function()
            Module:SetP2PullLineReminderEnabled(true)
            Module:SetP2BigEggsReminderEnabled(true)
            Module:StartPadTest()
            local pullStart = Timer.GetTime()
            local rate = Timeline.PAD_TEST_RATE
            AdvanceTo(pullStart + (Timeline.P2_PULL_WARDEN_AT - Timeline.P2_PULL_WARDEN_LEAD) / rate)
            assert.equals(L.ULATEK_P2_PULL_WARDEN_CALLOUT, CalloutManager.GetDisplayed())
            assert.equals(pullStart + Timeline.P2_PULL_WARDEN_AT / rate, CalloutManager.GetExpiresAt())
            AdvanceTo(pullStart + (Timeline.P2_PULL_LINE_AT - Timeline.P2_PULL_LINE_LEAD) / rate)
            assert.equals(L.ULATEK_P2_PULL_LINE_CALLOUT, CalloutManager.GetDisplayed())
            assert.equals(pullStart + Timeline.P2_PULL_LINE_AT / rate, CalloutManager.GetExpiresAt())
            AdvanceTo(pullStart + (Timeline.P2_BIG_EGGS_PICKUP_AT - Timeline.P2_BIG_EGGS_PICKUP_LEAD) / rate)
            assert.equals(L.ULATEK_P2_BIG_EGGS_PICKUP_CALLOUT, CalloutManager.GetDisplayed())
            assert.equals(pullStart + Timeline.P2_BIG_EGGS_PICKUP_AT / rate, CalloutManager.GetExpiresAt())
            AdvanceTo(pullStart + Timeline.P2_BIG_EGGS_PICKUP_AT / rate)
            assert.equals(L.ULATEK_P2_BIG_EGGS_DEPOSIT_CALLOUT, CalloutManager.GetDisplayed())
            assert.equals(pullStart + Timeline.P2_BIG_EGGS_DEPOSIT_AT / rate, CalloutManager.GetExpiresAt())
            Module:EndPadTest()
            assert.is_nil(CalloutManager.GetDisplayed())
        end)

        it("shows damage-amp callouts at 3x", function()
            Module:SetDamageAmpReminderEnabled(true)
            Module:StartPadTest()
            local pullStart = Timer.GetTime()
            local rate = Timeline.PAD_TEST_RATE
            local prepareAt = Timeline.DAMAGE_AMP_PREPARE_MYTHIC_HITS[1]
            AdvanceTo(pullStart + (prepareAt - Timeline.DAMAGE_AMP_PREPARE_LEAD) / rate)
            assert.equals(L.ULATEK_DAMAGE_AMP_PREPARE_CALLOUT, CalloutManager.GetDisplayed())
            AdvanceTo(pullStart + prepareAt / rate)
            assert.equals(L.ULATEK_DAMAGE_AMP_CALLOUT, CalloutManager.GetDisplayed())
            assert.equals(pullStart + (prepareAt + Timeline.DAMAGE_AMP_LEAD) / rate, CalloutManager.GetExpiresAt())
            AdvanceTo(pullStart + (Timeline.POTION_PREPARE_MYTHIC_AT - Timeline.POTION_PREPARE_MYTHIC_LEAD) / rate)
            assert.equals(L.ULATEK_BLOODLUST_POTION_PREPARE_CALLOUT, CalloutManager.GetDisplayed())
            AdvanceTo(pullStart + (Timeline.DAMAGE_AMP_PREPARE_MYTHIC_HITS[3] - Timeline.DAMAGE_AMP_PREPARE_LEAD) / rate)
            assert.equals(L.ULATEK_DAMAGE_AMP_PREPARE_POTION_CALLOUT, CalloutManager.GetDisplayed())
            Module:EndPadTest()
            assert.is_nil(CalloutManager.GetDisplayed())
        end)

        it("does not show P2 pull-line or big-eggs callouts in pad test when those reminders are off", function()
            Module:SetP2PullLineReminderEnabled(false)
            Module:SetP2BigEggsReminderEnabled(false)
            Module:StartPadTest()
            local pullStart = Timer.GetTime()
            local rate = Timeline.PAD_TEST_RATE
            AdvanceTo(pullStart + Timeline.P2_PULL_WARDEN_AT / rate)
            assert.is_nil(ActiveByText()[L.ULATEK_P2_PULL_WARDEN_CALLOUT])
            AdvanceTo(pullStart + Timeline.P2_PULL_LINE_AT / rate)
            assert.is_nil(ActiveByText()[L.ULATEK_P2_PULL_LINE_CALLOUT])
            AdvanceTo(pullStart + Timeline.P2_BIG_EGGS_PICKUP_AT / rate)
            assert.is_nil(ActiveByText()[L.ULATEK_P2_BIG_EGGS_PICKUP_CALLOUT])
            AdvanceTo(pullStart + Timeline.P2_BIG_EGGS_DEPOSIT_AT / rate)
            assert.is_nil(ActiveByText()[L.ULATEK_P2_BIG_EGGS_DEPOSIT_CALLOUT])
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

        it("shows Group A's staging prepare callout at 3x and replaces it after a yell in the marker window", function()
            Module:SetP25SoakReminderEnabled(true)
            Module:SetP25SoakGroup(Module.P25_SOAK_A)
            Module:StartPadTest()
            local pullStart = Timer.GetTime()
            local rate = Timeline.PAD_TEST_RATE
            local window = Timeline.GetMarkersPadWindow(Instance.DIFFICULTY_MYTHIC_RAID)
            AdvanceTo(pullStart + Timeline.P25_SOAK_PREPARE_AT / rate)
            assert.equals(L.ULATEK_P25_SOAK_PREPARE:format(Rt(4)), CalloutManager.GetDisplayed())
            assert.equals(pullStart + Timeline.P25_SOAK_HITS[1] / rate, CalloutManager.GetExpiresAt())
            AdvanceTo(pullStart + window.openAt / rate)
            Chat.FireYell(".")
            assert.equals(L.ULATEK_P25_SOAK_GO:format(Rt(4)), CalloutManager.GetDisplayed())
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
            assert.equals(TravelCallout("clockwise", 2, 2), CalloutManager.GetDisplayed())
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

    it("does not capture P2.5 soak signals or show staging prepare on Heroic", function()
        Module:SetP25SoakReminderEnabled(true)
        StartEncounter(Instance.DIFFICULTY_HEROIC_RAID)
        Timer.Advance(Timeline.P25_SOAK_PREPARE_AT)
        assert.is_nil(CalloutManager.GetDisplayed())
        Timer.Advance(325 - Timeline.P25_SOAK_PREPARE_AT)
        Chat.FireYell(".")
        Chat.FireRaidWarning(".")
        Chat.FireRaidLeader(".")
        Timer.Advance(20)
        assert.is_nil(CalloutManager.GetDisplayed())
    end)
end)
