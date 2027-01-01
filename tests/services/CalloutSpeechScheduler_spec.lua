local Loader = require("helpers.loader")

describe("CalloutSpeechScheduler", function()
    local ns, CalloutManager, Timer, Speech, scheduler, enabled
    local savedIsSecret

    before_each(function()
        savedIsSecret = issecretvalue
        ns = Loader.Load()
        ns.Modules.Start(ns.Database.Load(nil))
        CalloutManager = ns.CalloutManager
        Timer = ns.Api.Timer
        Speech = ns.Api.Speech
        enabled = true
        scheduler = ns.CalloutSpeechScheduler.New({
            isEnabled = function()
                return enabled
            end,
        })
        scheduler:Start()
    end)

    after_each(function()
        if scheduler then
            scheduler:Stop()
        end
        issecretvalue = savedIsSecret
    end)

    local function Show(overrides)
        local options = {
            source = "alpha",
            text = "First",
            duration = 5,
        }
        for key, value in pairs(overrides or {}) do
            options[key] = value
        end
        return CalloutManager.Show(options)
    end

    it("speaks queued callouts sequentially without repeating promoted entries", function()
        Show({ key = "a", text = "First", duration = 4 })
        Show({ key = "b", text = "Second", duration = 6 })
        assert.same({ "First" }, Speech.spoken)
        assert.equals(0, Speech.stops)

        -- Finishing A immediately advances to B while A is still visible.
        Speech.FinishPlayback()
        assert.same({ "First", "Second" }, Speech.spoken)

        -- Finishing B and letting A expire promotes B visually, but B is not spoken again.
        Speech.FinishPlayback()
        Timer.Advance(4)
        assert.same({ "First", "Second" }, Speech.spoken)
    end)

    it("skips a queued callout that expired before the active utterance finished", function()
        Show({ key = "a", text = "LongFirst", duration = 6 })
        Show({ key = "b", text = "ShortSecond", duration = 3 })
        assert.same({ "LongFirst" }, Speech.spoken)

        -- B expires while A is still speaking.
        Timer.Advance(3)
        Speech.FinishPlayback()
        assert.same({ "LongFirst" }, Speech.spoken)
    end)

    it("selects higher priority first, then sooner expiry, then later show", function()
        scheduler:Stop()
        Show({ key = "low_soon", text = "LowSoon", duration = 2, priority = 0 })
        Show({ key = "high_late", text = "HighLate", duration = 10, priority = 5 })
        Show({ key = "high_soon", text = "HighSoon", duration = 6, priority = 5 })
        scheduler:Start()

        assert.same({ "HighSoon" }, Speech.spoken)
        Speech.FinishPlayback()
        assert.same({ "HighSoon", "HighLate" }, Speech.spoken)
        Speech.FinishPlayback()
        assert.same({ "HighSoon", "HighLate", "LowSoon" }, Speech.spoken)
    end)

    it("immediately preempts a lower-priority utterance when remaining time is within 8s", function()
        Show({ key = "low", text = "Low", duration = 10, priority = 0 })
        assert.same({ "Low" }, Speech.spoken)

        Show({ key = "high", text = "UrgentHigh", duration = 8, priority = 2 })
        assert.equals(1, Speech.stops)
        assert.same({ "Low", "UrgentHigh" }, Speech.spoken)

        -- Interrupted low-priority utterance is not replayed after high finishes.
        Speech.FinishPlayback()
        assert.same({ "Low", "UrgentHigh" }, Speech.spoken)
    end)

    it("lets low-priority finish when high-priority has more than 8s remaining", function()
        Show({ key = "low", text = "Low", duration = 10, priority = 0 })
        Show({ key = "high", text = "RelaxedHigh", duration = 12, priority = 2 })

        -- High has 12s > 8s remaining: does not interrupt Low.
        assert.equals(0, Speech.stops)
        assert.same({ "Low" }, Speech.spoken)

        -- Once Low finishes naturally, High speaks immediately.
        Timer.Advance(1)
        Speech.FinishPlayback()
        assert.equals(0, Speech.stops)
        assert.same({ "Low", "RelaxedHigh" }, Speech.spoken)
    end)

    it("preempts low-priority once a deferred high-priority crosses into the 8s window", function()
        Show({ key = "low", text = "LowLong", duration = 15, priority = 0 })
        Show({ key = "high", text = "DeferredHigh", duration = 12, priority = 2 })
        assert.equals(0, Speech.stops)
        assert.same({ "LowLong" }, Speech.spoken)

        -- Still 9s left on High at t=3: no preemption yet.
        Timer.Advance(3)
        assert.equals(0, Speech.stops)

        -- At t=4, High has 8s left: preempts LowLong automatically.
        Timer.Advance(1)
        assert.equals(1, Speech.stops)
        assert.same({ "LowLong", "DeferredHigh" }, Speech.spoken)
    end)

    it("does not preempt an active utterance for a same-priority callout", function()
        Show({ key = "a", text = "First", duration = 10, priority = 1 })
        Show({ key = "b", text = "SecondSooner", duration = 3, priority = 1 })
        assert.equals(0, Speech.stops)
        assert.same({ "First" }, Speech.spoken)

        Speech.FinishPlayback()
        assert.same({ "First", "SecondSooner" }, Speech.spoken)
    end)

    it("re-speaks when the active key is shown again (new turn or updated text)", function()
        Show({ key = "a", text = "Phase1", duration = 5 })
        assert.same({ "Phase1" }, Speech.spoken)

        -- A new Show on the same key (e.g., consecutive interrupt turn) stops and speaks again.
        Show({ key = "a", text = "Phase1", duration = 8 })
        assert.equals(1, Speech.stops)
        assert.same({ "Phase1", "Phase1" }, Speech.spoken)

        -- Updating text on the active key stops and speaks the new text.
        Show({ key = "a", text = "Phase2", duration = 8 })
        assert.equals(2, Speech.stops)
        assert.same({ "Phase1", "Phase1", "Phase2" }, Speech.spoken)
    end)

    it("stops and advances when the active utterance is dismissed or expires", function()
        local handle = Show({ key = "a", text = "First", duration = 10 })
        Show({ key = "b", text = "Second", duration = 10 })
        assert.same({ "First" }, Speech.spoken)

        handle:Dismiss()
        assert.equals(1, Speech.stops)
        assert.same({ "First", "Second" }, Speech.spoken)

        CalloutManager.ClearSource("alpha")
        assert.equals(2, Speech.stops)
        assert.is_nil(scheduler:GetSpeaking())
    end)

    it("applies wrap and forwards speechRateOffset", function()
        Show({ key = "a", text = "左", wrap = "先往%s躲", speechRateOffset = 3, duration = 5 })
        assert.same({ { text = "先往左躲", rateOffset = 3 } }, Speech.calls)
    end)

    it("advances via fallback timeout if playback-finished event never arrives", function()
        scheduler:Stop()
        scheduler = ns.CalloutSpeechScheduler.New({
            isEnabled = function()
                return enabled
            end,
            fallbackTimeout = function()
                return 2
            end,
        })
        scheduler:Start()

        Show({ key = "a", text = "First", duration = 10 })
        Show({ key = "b", text = "Second", duration = 10 })
        assert.same({ "First" }, Speech.spoken)

        Timer.Advance(2)
        assert.same({ "First", "Second" }, Speech.spoken)
    end)

    it("handles secret text without comparing it and tracks secret utterances by id", function()
        local secretA = setmetatable({}, {
            __eq = function()
                error("secret value compared")
            end,
        })
        local secretB = setmetatable({}, {
            __eq = function()
                error("secret value compared")
            end,
        })
        issecretvalue = function(value)
            return value == secretA or value == secretB
        end

        -- Default Speech does not support secrets: skipped safely without error.
        Show({ key = "s", text = secretA, duration = 5 })
        assert.same({}, Speech.spoken)

        -- When a speech transport supports secrets, dedup tracks entry.id safely.
        local spokenSecrets = {}
        local secretSpeech = {
            SupportsSecret = true,
            IsPlainText = Speech.IsPlainText,
            Stop = function() end,
            Say = function(payload)
                spokenSecrets[#spokenSecrets + 1] = payload
            end,
            OnPlaybackFinished = function()
                return function() end
            end,
        }
        local secretScheduler = ns.CalloutSpeechScheduler.New({
            speech = secretSpeech,
            secrets = {
                IsSecret = function(value)
                    return value == secretA or value == secretB
                end,
            },
        })
        secretScheduler:Start()
        assert.equals(1, #spokenSecrets)
        assert.equals(secretA, spokenSecrets[1])

        -- Unrelated change does not re-speak secretA.
        Show({ key = "other", text = "Other", duration = 10 })
        assert.equals(1, #spokenSecrets)

        -- New Show on the same key with a new secret id stops and speaks secretB.
        Show({ key = "s", text = secretB, duration = 5 })
        assert.equals(2, #spokenSecrets)
        assert.equals(secretB, spokenSecrets[2])
        secretScheduler:Stop()
    end)

    it("stops speaking when disabled and stays clean across Start/Stop cycles", function()
        Show({ key = "a", text = "First", duration = 10 })
        assert.same({ "First" }, Speech.spoken)

        enabled = false
        scheduler:Sync()
        assert.equals(1, Speech.stops)
        assert.is_nil(scheduler:GetSpeaking())

        -- Repeated Start/Stop does not accumulate duplicate listeners.
        enabled = true
        scheduler:Stop()
        scheduler:Start()
        scheduler:Start()
        CalloutManager.ClearSource("alpha")
        Speech.spoken = {}
        Show({ key = "b", text = "Once", duration = 5 })
        assert.same({ "Once" }, Speech.spoken)
    end)

    it("skips muteSpeech entries and preempts/stops TTS for non-muted CRITICAL overlays", function()
        -- Muted regular entry is skipped.
        Show({ key = "muted", text = "Silent", duration = 5, muteSpeech = true })
        assert.same({}, Speech.spoken)

        -- Normal regular entry speaks.
        Show({ key = "amp", text = "Damage Amp", duration = 20 })
        assert.same({ "Damage Amp" }, Speech.spoken)

        -- Muted overlay does not interrupt or speak.
        CalloutManager.ShowOverlay({
            source = "alpha",
            text = "Kick 3!",
            duration = 2.5,
            priority = CalloutManager.PRIORITY.CRITICAL,
            muteSpeech = true,
        })
        assert.same({ "Damage Amp" }, Speech.spoken)

        -- Non-muted CRITICAL overlay preempts normal speech and stops immediately on DismissOverlay.
        local stopsBefore = Speech.stops
        CalloutManager.ShowOverlay({
            source = "alpha",
            text = "Kick 1!",
            duration = 2.5,
            priority = CalloutManager.PRIORITY.CRITICAL,
            muteSpeech = false,
        })
        assert.same({ "Damage Amp", "Kick 1!" }, Speech.spoken)
        assert.equals(stopsBefore + 1, Speech.stops)

        CalloutManager.DismissOverlay("alpha")
        assert.equals(stopsBefore + 2, Speech.stops)
        assert.is_nil(scheduler:GetSpeaking())
    end)
end)
