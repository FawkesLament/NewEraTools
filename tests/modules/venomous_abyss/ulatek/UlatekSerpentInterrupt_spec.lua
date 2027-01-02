local Loader = require("helpers.loader")

describe("Ulatek SerpentInterrupt", function()
    local ns, SerpentInterrupt, CalloutManager, Timer, Spell, Unit, Encounter, Nameplate, Ulatek

    local function ReplayBatch(machine, events)
        for index = 1, #events do
            local ev = events[index]
            local kind = ev[1]
            local t = ev[2]
            if kind == "START" then
                machine:OnCastStart(ev[3], t, ev[4])
            elseif kind == "INTERRUPTED" then
                machine:OnCastInterrupted(ev[3], ev[4], t)
            elseif kind == "SUCCEEDED" then
                machine:OnCastSucceeded(ev[3], t)
            elseif kind == "STOP" then
                machine:OnCastStop(ev[3], t)
            elseif kind == "ENGAGE" then
                machine:OnEngageUnit(t)
            elseif kind == "PLATE_REMOVED" then
                machine:OnNameplateRemoved(ev[3], t)
            elseif kind == "FOCUS_CHANGED" then
                machine:OnFocusChanged()
            end
        end
        machine:Flush()
    end

    before_each(function()
        ns = Loader.Load()
        ns.Modules.Start(ns.Database.Load(nil))
        Timer = ns.Api.Timer
        Spell = ns.Api.Spell
        Unit = ns.Api.Unit
        Encounter = ns.Api.Encounter
        Nameplate = ns.Api.Nameplate
        CalloutManager = ns.CalloutManager
        Ulatek = ns.Modules.Get("Ulatek")
        SerpentInterrupt = ns.Modules.Internals("Ulatek").SerpentInterrupt
    end)

    it("replays Pull 1 (late focus, nameplate vanish, bossN shifts) with 100% accurate kicks", function()
        local alerts = {}
        local ends = {}
        local machine = SerpentInterrupt.New({
            startTime = 0,
            onCastStart = function(alert)
                alerts[#alerts + 1] = alert
            end,
            onCastEnd = function(reason)
                ends[#ends + 1] = reason
            end,
        })

        -- Wave 1 Anguished Cry (273.750): not focused yet; boss4 (nameplate5) and boss3 (nameplate3) cast together.
        ReplayBatch(machine, {
            { "START", 273.750, "nameplate5" },
            { "START", 273.750, "boss4" },
            { "START", 273.750, "nameplate3" },
            { "START", 273.750, "boss3" },
        })
        assert.equals(0, #alerts)

        -- boss4 interrupted at 274.123, boss3 interrupted at 274.495.
        ReplayBatch(machine, {
            { "INTERRUPTED", 274.123, "nameplate5", "player" },
            { "INTERRUPTED", 274.123, "boss4", "player" },
        })
        ReplayBatch(machine, {
            { "INTERRUPTED", 274.495, "nameplate3", "player" },
            { "INTERRUPTED", 274.495, "boss3", "player" },
        })

        -- Player sets focus on boss4 (nameplate5) before Desperate Thrash #1 (278.619).
        machine:OnFocusChanged()
        ReplayBatch(machine, {
            { "START", 278.619, "nameplate5" },
            { "START", 278.619, "boss4" },
            { "START", 278.619, "focus", true },
        })
        -- Guaranteed Desperate Thrash (4.87s after Anguished Cry #1): no alert at all.
        assert.equals(0, #alerts)

        ReplayBatch(machine, {
            { "SUCCEEDED", 281.610, "nameplate5" },
            { "SUCCEEDED", 281.610, "boss4" },
            { "SUCCEEDED", 281.610, "focus" },
        })

        -- Nameplate vanishes & reappears on camera turn (282.617 -> 283.934).
        machine:OnNameplateRemoved("nameplate5")

        -- Anguished Cry #2 (289.565): guaranteed Anguished Cry (10.95s after Desperate Thrash #1) -> Kick 2!
        ReplayBatch(machine, {
            { "START", 289.565, "nameplate5" },
            { "START", 289.565, "boss4" },
            { "START", 289.565, "focus", false },
        })
        assert.equals(1, #alerts)
        assert.equals(2, alerts[1].kickNumber)
        assert.is_false(alerts[1].muteSpeech)
        assert.is_false(alerts[1].notInterruptible)

        ReplayBatch(machine, {
            { "INTERRUPTED", 289.997, "nameplate5", "player" },
            { "INTERRUPTED", 289.997, "boss4", "player" },
            { "INTERRUPTED", 289.997, "focus", "player" },
        })
        assert.equals(1, #ends)

        -- Heart of Venom spawns as boss2 at 294.624 -> focus shifts from boss4 to boss5.
        machine:OnEngageUnit(294.624)

        -- Desperate Thrash #2 (296.839): guaranteed Desperate Thrash (7.27s after Anguished Cry #2).
        ReplayBatch(machine, {
            { "START", 296.839, "nameplate5" },
            { "START", 296.839, "boss5" },
            { "START", 296.839, "focus", true },
        })
        assert.equals(1, #alerts)
        ReplayBatch(machine, {
            { "SUCCEEDED", 299.861, "nameplate5" },
            { "SUCCEEDED", 299.861, "boss5" },
            { "SUCCEEDED", 299.861, "focus" },
        })

        -- Anguished Cry #3 (305.376): guaranteed Anguished Cry -> Kick 3!
        ReplayBatch(machine, {
            { "START", 305.376, "nameplate5" },
            { "START", 305.376, "boss5" },
            { "START", 305.376, "focus", false },
        })
        assert.equals(2, #alerts)
        assert.equals(3, alerts[2].kickNumber)
        assert.is_false(alerts[2].muteSpeech)

        ReplayBatch(machine, {
            { "INTERRUPTED", 306.438, "nameplate5", "player" },
            { "INTERRUPTED", 306.438, "boss5", "player" },
            { "INTERRUPTED", 306.438, "focus", "player" },
        })

        -- Heart dies (314.602) -> shifts to boss4; Desperate Thrash #3 (315.053) -> guaranteed Desperate Thrash.
        machine:OnEngageUnit(314.602)
        ReplayBatch(machine, {
            { "START", 315.053, "nameplate5" },
            { "START", 315.053, "boss4" },
            { "START", 315.053, "focus", true },
        })
        assert.equals(2, #alerts)
        ReplayBatch(machine, {
            { "SUCCEEDED", 318.086, "nameplate5" },
            { "SUCCEEDED", 318.086, "boss4" },
            { "SUCCEEDED", 318.086, "focus" },
        })

        -- Another serpent dies (318.086) -> shifts to boss3; Anguished Cry #4 (321.157) -> Kick 4!
        machine:OnEngageUnit(318.086)
        ReplayBatch(machine, {
            { "START", 321.157, "nameplate5" },
            { "START", 321.157, "boss3" },
            { "START", 321.157, "focus", false },
        })
        assert.equals(3, #alerts)
        assert.equals(4, alerts[3].kickNumber)
        assert.is_false(alerts[3].muteSpeech)
    end)

    it("replays Pull 2 (early focus, standard alternation, bossN shift)", function()
        local alerts = {}
        local machine = SerpentInterrupt.New({
            startTime = 0,
            onCastStart = function(alert)
                alerts[#alerts + 1] = alert
            end,
        })

        -- Anguished Cry #1 (276.366)
        ReplayBatch(machine, {
            { "START", 276.366, "nameplate3" },
            { "START", 276.366, "boss2" },
            { "START", 276.366, "focus", false },
        })
        assert.equals(1, #alerts)
        assert.equals(1, alerts[1].kickNumber)
        assert.is_false(alerts[1].muteSpeech)
        ReplayBatch(machine, {
            { "INTERRUPTED", 277.048, "nameplate3", "player" },
            { "INTERRUPTED", 277.048, "boss2", "player" },
            { "INTERRUPTED", 277.048, "focus", "player" },
        })

        -- Desperate Thrash #1 (284.881) -> guaranteed Desperate Thrash
        ReplayBatch(machine, {
            { "START", 284.881, "nameplate3" },
            { "START", 284.881, "boss2" },
            { "START", 284.881, "focus", true },
        })
        assert.equals(1, #alerts)
        ReplayBatch(machine, {
            { "SUCCEEDED", 287.904, "nameplate3" },
            { "SUCCEEDED", 287.904, "boss2" },
            { "SUCCEEDED", 287.904, "focus" },
        })

        -- Anguished Cry #2 (292.591) -> Kick 2!
        ReplayBatch(machine, {
            { "START", 292.591, "nameplate3" },
            { "START", 292.591, "boss2" },
            { "START", 292.591, "focus", false },
        })
        assert.equals(2, #alerts)
        assert.equals(2, alerts[2].kickNumber)
        assert.is_false(alerts[2].muteSpeech)
        ReplayBatch(machine, {
            { "INTERRUPTED", 293.975, "nameplate3", "player" },
            { "INTERRUPTED", 293.975, "boss2", "player" },
            { "INTERRUPTED", 293.975, "focus", "player" },
        })

        -- Heart spawns (294.569) -> shifts to boss3; Desperate Thrash #2 (303.581) -> guaranteed Desperate Thrash
        machine:OnEngageUnit(294.569)
        ReplayBatch(machine, {
            { "START", 303.581, "nameplate3" },
            { "START", 303.581, "boss3" },
            { "START", 303.581, "focus", true },
        })
        assert.equals(2, #alerts)
        ReplayBatch(machine, {
            { "SUCCEEDED", 306.572, "nameplate3" },
            { "SUCCEEDED", 306.572, "boss3" },
            { "SUCCEEDED", 306.572, "focus" },
        })

        -- Anguished Cry #3 (308.452) -> Kick 3!
        ReplayBatch(machine, {
            { "START", 308.452, "nameplate3" },
            { "START", 308.452, "boss3" },
            { "START", 308.452, "focus", false },
        })
        assert.equals(3, #alerts)
        assert.equals(3, alerts[3].kickNumber)
        assert.is_false(alerts[3].muteSpeech)
    end)

    it("replays Pull 3 (focus pushed off boss5 + back-to-back Anguished Cry fuzzy zone)", function()
        local alerts = {}
        local machine = SerpentInterrupt.New({
            startTime = 0,
            onCastStart = function(alert)
                alerts[#alerts + 1] = alert
            end,
        })

        -- Anguished Cry #1 (280.002)
        ReplayBatch(machine, {
            { "START", 280.002, "nameplate1" },
            { "START", 280.002, "boss5" },
            { "START", 280.002, "focus", false },
        })
        assert.equals(1, #alerts)
        assert.equals(1, alerts[1].kickNumber)
        assert.is_false(alerts[1].muteSpeech)
        ReplayBatch(machine, {
            { "INTERRUPTED", 280.276, "nameplate1", "player" },
            { "INTERRUPTED", 280.276, "boss5", "player" },
            { "INTERRUPTED", 280.276, "focus", "player" },
        })

        -- Desperate Thrash #1 (292.595) -> guaranteed Desperate Thrash
        ReplayBatch(machine, {
            { "START", 292.595, "nameplate1" },
            { "START", 292.595, "boss5" },
            { "START", 292.595, "focus", true },
        })
        assert.equals(1, #alerts)

        -- Heart spawns at 294.585 -> focus is pushed OFF boss1..boss5 completely!
        machine:OnEngageUnit(294.585)
        ReplayBatch(machine, {
            { "SUCCEEDED", 295.606, "nameplate1" },
            { "SUCCEEDED", 295.606, "focus" },
        })

        -- Anguished Cry #2 (296.241) with NO boss token -> still tracked, Kick 2! + TTS enabled.
        ReplayBatch(machine, {
            { "START", 296.241, "nameplate1" },
            { "START", 296.241, "focus", false },
        })
        assert.equals(2, #alerts)
        assert.equals(2, alerts[2].kickNumber)
        assert.is_false(alerts[2].muteSpeech)
        ReplayBatch(machine, {
            { "INTERRUPTED", 298.294, "nameplate1", "player" },
            { "INTERRUPTED", 298.294, "focus", "player" },
        })

        -- Back-to-back Anguished Cry #3 at 311.611 (15.37s after Cry #2, 19.02s after Thrash #1) -> FUZZY zone!
        -- Must show overlay (Kick 3!) with muteSpeech = true and pass notInterruptible = false.
        ReplayBatch(machine, {
            { "START", 311.611, "nameplate1" },
            { "START", 311.611, "boss5" },
            { "START", 311.611, "focus", false },
        })
        assert.equals(3, #alerts)
        assert.equals(3, alerts[3].kickNumber)
        assert.equals(SerpentInterrupt.CLASS.FUZZY, alerts[3].classification)
        assert.is_true(alerts[3].muteSpeech)
        assert.is_false(alerts[3].notInterruptible)
        ReplayBatch(machine, {
            { "INTERRUPTED", 311.977, "nameplate1", "player" },
            { "INTERRUPTED", 311.977, "boss5", "player" },
            { "INTERRUPTED", 311.977, "focus", "player" },
        })

        -- Subsequent Desperate Thrash #2 at 316.858 (5.25s after Anguished Cry #3) -> guaranteed Desperate Thrash.
        ReplayBatch(machine, {
            { "START", 316.858, "nameplate1" },
            { "START", 316.858, "boss3" },
            { "START", 316.858, "focus", true },
        })
        assert.equals(3, #alerts)
    end)

    it("does not increment kicks on death interrupt (nil interruptedBy) and ignores out-of-window casts", function()
        local alerts = {}
        local ends = {}
        local machine = SerpentInterrupt.New({
            startTime = 0,
            onCastStart = function(alert)
                alerts[#alerts + 1] = alert
            end,
            onCastEnd = function(reason)
                ends[#ends + 1] = reason
            end,
        })

        -- P1 cast at t=50 is ignored.
        ReplayBatch(machine, {
            { "START", 50, "focus", false },
        })
        assert.equals(0, #alerts)

        -- P2 Anguished Cry #1 interrupted by death (interruptedBy == nil) followed by STOP -> stays dead, kicks stays 0.
        ReplayBatch(machine, {
            { "START", 275, "boss2" },
            { "START", 275, "focus", false },
        })
        assert.equals(1, #alerts)
        assert.equals(1, alerts[1].kickNumber)
        ReplayBatch(machine, {
            { "INTERRUPTED", 276, "boss2", nil },
            { "INTERRUPTED", 276, "focus", nil },
            { "STOP", 276, "boss2" },
            { "STOP", 276, "focus" },
        })
        assert.equals(1, #ends)
        assert.is_nil(machine:GetFocusRecord())
        assert.equals(0, machine:GetRecords()[1].kicks)
        assert.is_true(machine:GetRecords()[1].dead)
    end)

    it("ignores stale activeCastStart from an off-screen serpent that died mid-cast", function()
        local alerts = {}
        local machine = SerpentInterrupt.New({
            startTime = 0,
            onCastStart = function(alert)
                alerts[#alerts + 1] = alert
            end,
        })

        -- Off-screen boss2 casts Anguished Cry #1 (kicks=1), then starts a cast at 280 and dies off-screen.
        ReplayBatch(machine, { { "START", 272, "boss2" } })
        ReplayBatch(machine, { { "INTERRUPTED", 273, "boss2", "player" } })
        -- Off-screen boss3 casts Anguished Cry #1 and #2 (kicks=2).
        ReplayBatch(machine, { { "START", 273, "boss3" } })
        ReplayBatch(machine, { { "INTERRUPTED", 274, "boss3", "player" } })
        ReplayBatch(machine, { { "START", 289, "boss3" } })
        ReplayBatch(machine, { { "INTERRUPTED", 290, "boss3", "player" } })

        -- boss2 starts casting at 280 and dies mid-cast off-screen (ENGAGE clears bossTokens, no plate/INTERRUPTED).
        ReplayBatch(machine, { { "START", 280, "boss2" } })
        machine:OnEngageUnit(281)

        -- Later at 296, surviving boss3 starts Desperate Thrash and finishes at 299 after another ENGAGE shift.
        -- boss2's old activeCastStart=280 is stale (19s > 4s), so 299 SUCCEEDED binds to the live caster (kicks=2).
        ReplayBatch(machine, { { "START", 296, "boss3" } })
        machine:OnEngageUnit(297)
        ReplayBatch(machine, { { "SUCCEEDED", 299, "boss2" } })

        -- Player focuses the surviving serpent on boss2; its next Anguished Cry at 305 must report Kick 3!
        ReplayBatch(machine, {
            { "START", 305, "boss2" },
            { "START", 305, "focus", false },
        })
        assert.equals(1, #alerts)
        assert.equals(3, alerts[1].kickNumber)
    end)

    it("integrates with live Mythic Ulatek encounter, CalloutManager overlay, and cleans up on pull end", function()
        local secretNotInterruptible = setmetatable({}, {
            __eq = function()
                error("secret compared")
            end,
        })
        Ulatek:ListenForEncounter()
        Encounter.FireStart(Ulatek.ENCOUNTER_ID, "Ulatek", ns.Api.Instance.DIFFICULTY_MYTHIC_RAID, 20)
        Timer.Advance(275)

        Spell.SetCastNotInterruptibleForTests("focus", secretNotInterruptible)
        Spell.FireCastStart("boss2")
        Spell.FireCastStart("focus")
        Timer.Advance(0)

        local overlay = CalloutManager.GetOverlay()
        assert.is_true(overlay ~= nil)
        assert.equals(ns.L.ULATEK_P2_SERPENT_INTERRUPT_CALLOUT_1, overlay.text)
        assert.is_true(overlay.appendTimer)
        assert.is_false(overlay.muteSpeech)
        assert.equals(secretNotInterruptible, overlay.hideWhen)
        assert.equals(CalloutManager.PRIORITY.CRITICAL, overlay.priority)

        -- Interrupted immediately dismisses overlay.
        Spell.FireCastInterrupted("boss2", nil, nil, "player")
        Spell.FireCastInterrupted("focus", nil, nil, "player")
        Timer.Advance(0)
        assert.is_nil(CalloutManager.GetOverlay())

        -- Disabling reminder suppresses overlay.
        Ulatek:SetP2SerpentInterruptReminderEnabled(false)
        Timer.Advance(16)
        Spell.FireCastStart("boss2")
        Spell.FireCastStart("focus")
        Timer.Advance(0)
        assert.is_nil(CalloutManager.GetOverlay())

        -- Ending encounter disposes all listeners cleanly.
        Encounter.FireEnd(Ulatek.ENCOUNTER_ID, "Ulatek", ns.Api.Instance.DIFFICULTY_MYTHIC_RAID, 20, 0)
        assert.is_false(Unit.HasFocusChangedListener())
        assert.is_false(Spell.HasCastInterruptedListener())
        assert.is_false(Spell.HasCastSucceededListener())
        assert.equals(0, #Nameplate.removed)
    end)

    it("activates during 3:40-5:00 on Heroic difficulty and deactivates at 5:00", function()
        Ulatek:ListenForEncounter()
        Encounter.FireStart(Ulatek.ENCOUNTER_ID, "Ulatek", ns.Api.Instance.DIFFICULTY_HEROIC_RAID, 20)

        -- Before 3:40 (220s): not subscribed yet.
        Timer.Advance(219)
        assert.is_false(Unit.HasFocusChangedListener())

        -- At 3:40 (220s): active and alerts on focus cast.
        Timer.Advance(1)
        assert.is_true(Unit.HasFocusChangedListener())
        Spell.SetCastNotInterruptibleForTests("focus", false)
        Spell.FireCastStart("boss2")
        Spell.FireCastStart("focus")
        Timer.Advance(0)
        local overlay = CalloutManager.GetOverlay()
        assert.is_true(overlay ~= nil)
        assert.equals(ns.L.ULATEK_P2_SERPENT_INTERRUPT_CALLOUT_1, overlay.text)

        -- At 5:00 (300s): auto-deactivates and disposes listeners.
        Timer.Advance(80)
        assert.is_false(Unit.HasFocusChangedListener())
        assert.is_nil(CalloutManager.GetOverlay())

        Encounter.FireEnd(Ulatek.ENCOUNTER_ID, "Ulatek", ns.Api.Instance.DIFFICULTY_HEROIC_RAID, 20, 0)
    end)

    it("replays Heroic cross-platform focus switch after right serpent dies (reports Kick 3)", function()
        local alerts = {}
        local machine = SerpentInterrupt.New({
            startTime = 0,
            windowStart = SerpentInterrupt.CONFIG.HEROIC_WINDOW_START,
            windowEnd = SerpentInterrupt.CONFIG.HEROIC_WINDOW_END,
            onCastStart = function(alert)
                alerts[#alerts + 1] = alert
            end,
        })

        -- Right serpent (boss2, nameplate6, focus) Wail #1 at 229.929 -> interrupted at 231.149.
        ReplayBatch(machine, {
            { "START", 229.929, "nameplate6" },
            { "START", 229.929, "boss2" },
            { "START", 229.929, "focus", false },
        })
        assert.equals(1, #alerts)
        assert.equals(1, alerts[1].kickNumber)
        assert.is_false(alerts[1].muteSpeech)
        ReplayBatch(machine, {
            { "INTERRUPTED", 231.149, "nameplate6", "player" },
            { "INTERRUPTED", 231.149, "boss2", "player" },
            { "INTERRUPTED", 231.149, "focus", "player" },
        })

        -- Left serpent (boss3, out of nameplate range) Wail #1 at 232.766 -> interrupted at 233.640.
        ReplayBatch(machine, { { "START", 232.766, "boss3" } })
        ReplayBatch(machine, { { "INTERRUPTED", 233.640, "boss3", "player" } })

        -- Lash #1 on both serpents (237.219 / 238.823).
        ReplayBatch(machine, {
            { "START", 237.219, "nameplate6" },
            { "START", 237.219, "boss2" },
            { "START", 237.219, "focus", true },
        })
        assert.equals(1, #alerts)
        ReplayBatch(machine, { { "START", 238.823, "boss3" } })
        ReplayBatch(machine, {
            { "SUCCEEDED", 240.212, "nameplate6" },
            { "SUCCEEDED", 240.212, "boss2" },
            { "SUCCEEDED", 240.212, "focus" },
        })
        ReplayBatch(machine, { { "SUCCEEDED", 241.838, "boss3" } })

        -- Wail #2 on both serpents (246.105 / 248.943).
        ReplayBatch(machine, {
            { "START", 246.105, "nameplate6" },
            { "START", 246.105, "boss2" },
            { "START", 246.105, "focus", false },
        })
        assert.equals(2, #alerts)
        assert.equals(2, alerts[2].kickNumber)
        assert.is_false(alerts[2].muteSpeech)
        ReplayBatch(machine, {
            { "INTERRUPTED", 247.070, "nameplate6", "player" },
            { "INTERRUPTED", 247.070, "boss2", "player" },
            { "INTERRUPTED", 247.070, "focus", "player" },
        })
        ReplayBatch(machine, { { "START", 248.943, "boss3" } })
        ReplayBatch(machine, { { "INTERRUPTED", 249.891, "boss3", "player" } })

        -- Lash #2 on both serpents (255.833 / 257.443).
        ReplayBatch(machine, {
            { "START", 255.833, "nameplate6" },
            { "START", 255.833, "boss2" },
            { "START", 255.833, "focus", true },
        })
        assert.equals(2, #alerts)
        ReplayBatch(machine, { { "START", 257.443, "boss3" } })
        ReplayBatch(machine, {
            { "SUCCEEDED", 258.819, "nameplate6" },
            { "SUCCEEDED", 258.819, "boss2" },
            { "SUCCEEDED", 258.819, "focus" },
        })

        -- Right serpent dies at 259.047 (ENGAGE) + 259.313 (PLATE_REMOVED nameplate6).
        machine:OnEngageUnit(259.047)
        machine:OnNameplateRemoved("nameplate6", 259.313)

        -- Left serpent shifts from boss3 -> boss2 and finishes Lash #2 at 260.430.
        ReplayBatch(machine, { { "SUCCEEDED", 260.430, "boss2" } })

        -- Player returns to middle, focuses left serpent, and left serpent casts Wail #3 at 264.711.
        machine:OnFocusChanged()
        ReplayBatch(machine, {
            { "START", 264.711, "nameplate1" },
            { "START", 264.711, "boss2" },
            { "START", 264.711, "focus", false },
        })
        assert.equals(3, #alerts)
        assert.equals(3, alerts[3].kickNumber)
        assert.is_false(alerts[3].muteSpeech)
    end)

    it("classifies 14.58s Thrash, late first Thrash, and post-Thrash Cry priority accurately", function()
        local alerts = {}
        local machine = SerpentInterrupt.New({
            startTime = 0,
            onCastStart = function(alert)
                alerts[#alerts + 1] = alert
            end,
        })

        -- Instant SUCCEEDED before any START (e.g. spawn aura) must not populate lastDesperateThrashStart.
        ReplayBatch(machine, {
            { "SUCCEEDED", 268.0, "boss2" },
            { "SUCCEEDED", 268.0, "focus" },
        })
        assert.is_nil(machine:GetRecords()[1].lastDesperateThrashStart)

        -- Cry #1 at 280.0 -> Kick 1.
        ReplayBatch(machine, {
            { "START", 280.0, "boss2" },
            { "START", 280.0, "focus", false },
        })
        assert.equals(1, #alerts)
        assert.equals(1, alerts[1].kickNumber)
        assert.is_false(alerts[1].muteSpeech)
        ReplayBatch(machine, {
            { "INTERRUPTED", 280.5, "boss2", "player" },
            { "INTERRUPTED", 280.5, "focus", "player" },
        })

        -- Late Thrash #1 at 295.80 (15.80s after Cry #1, no prior Thrash) -> guaranteed Thrash, no alert.
        ReplayBatch(machine, {
            { "START", 295.80, "boss2" },
            { "START", 295.80, "focus", true },
        })
        assert.equals(1, #alerts)
        ReplayBatch(machine, {
            { "SUCCEEDED", 298.80, "boss2" },
            { "SUCCEEDED", 298.80, "focus" },
        })

        -- Cry #2 at 299.45 (3.65s after Thrash #1) -> Kick 2.
        ReplayBatch(machine, {
            { "START", 299.45, "boss2" },
            { "START", 299.45, "focus", false },
        })
        assert.equals(2, #alerts)
        assert.equals(2, alerts[2].kickNumber)
        assert.is_false(alerts[2].muteSpeech)
        ReplayBatch(machine, {
            { "INTERRUPTED", 300.0, "boss2", "player" },
            { "INTERRUPTED", 300.0, "focus", "player" },
        })

        -- Thrash #2 at 314.03 (14.58s after Cry #2, 18.23s after Thrash #1) -> guaranteed Thrash (< 14.8s).
        ReplayBatch(machine, {
            { "START", 314.03, "boss2" },
            { "START", 314.03, "focus", true },
        })
        assert.equals(2, #alerts)
        ReplayBatch(machine, {
            { "SUCCEEDED", 317.03, "boss2" },
            { "SUCCEEDED", 317.03, "focus" },
        })

        -- Priority check: Thrash CD (< 17.8s) takes precedence over Cry CD (< 14.8s).
        ReplayBatch(machine, { { "START", 275.0, "boss3" } })
        ReplayBatch(machine, { { "INTERRUPTED", 275.5, "boss3", "player" } })
        ReplayBatch(machine, { { "START", 282.0, "boss3" } })
        ReplayBatch(machine, { { "SUCCEEDED", 285.0, "boss3" } })
        -- Focus switches to boss3; Cry #2 starts at 289.70 (14.70s after Cry #1, 7.70s after Thrash #1).
        -- Because Thrash CD (< 17.8s) is checked first, this must still be classified as Anguished Cry!
        machine:OnFocusChanged()
        ReplayBatch(machine, {
            { "START", 289.70, "boss3" },
            { "START", 289.70, "focus", false },
        })
        assert.equals(3, #alerts)
        assert.equals(2, alerts[3].kickNumber)
        assert.equals(SerpentInterrupt.CLASS.ANGUISHED_CRY, alerts[3].classification)
        assert.is_false(alerts[3].muteSpeech)

        -- Missed Thrash #1 guard: serpent with no prior Thrash casting at 17.0s after Cry #1 (>= 16.2s) -> FUZZY.
        ReplayBatch(machine, { { "START", 275.0, "boss4" } })
        ReplayBatch(machine, { { "INTERRUPTED", 275.5, "boss4", "player" } })
        machine:OnFocusChanged()
        ReplayBatch(machine, {
            { "START", 292.0, "boss4" },
            { "START", 292.0, "focus", false },
        })
        assert.equals(4, #alerts)
        assert.equals(2, alerts[4].kickNumber)
        assert.equals(SerpentInterrupt.CLASS.FUZZY, alerts[4].classification)
        assert.is_true(alerts[4].muteSpeech)
    end)
end)
