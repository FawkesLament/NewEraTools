local Loader = require("helpers.loader")

local PULL_FIXTURES = {
    require("modules.venomous_abyss.ulatek.fixtures.pull_0"),
    require("modules.venomous_abyss.ulatek.fixtures.pull_1"),
    require("modules.venomous_abyss.ulatek.fixtures.pull_2"),
    require("modules.venomous_abyss.ulatek.fixtures.pull_3"),
    require("modules.venomous_abyss.ulatek.fixtures.pull_4"),
}

---@return table
local function MakeSecretValue(label)
    local function Forbid(op)
        return function()
            error("Forbidden operation " .. op .. " on secret value: " .. label, 2)
        end
    end
    return setmetatable({}, {
        __eq = Forbid("=="),
        __lt = Forbid("<"),
        __le = Forbid("<="),
        __concat = Forbid(".."),
        __tostring = Forbid("tostring"),
        __index = Forbid("index"),
        __newindex = Forbid("newindex"),
        __add = Forbid("+"),
        __sub = Forbid("-"),
        __mul = Forbid("*"),
        __div = Forbid("/"),
        __len = Forbid("#"),
    })
end

---@param duration number
---@param secretValue table
---@return table
local function MakeTimelinePayload(duration, secretValue)
    return setmetatable({}, {
        __index = function(_, key)
            if key == "duration" then
                return duration
            end
            if key == "source" then
                return nil
            end
            error("Forbidden ENCOUNTER_TIMELINE_EVENT_ADDED field read: " .. tostring(key), 2)
        end,
        __newindex = function()
            error("Forbidden mutation of timeline payload", 2)
        end,
        __tostring = function()
            return tostring(secretValue)
        end,
    })
end

describe("Ulatek WretchAoe state machine", function()
    local ns, Module, Internals, WretchAoe, Encounter, EncounterTimeline, Spell, Timer, Unit, Instance
    local CalloutManager, L
    local savedIsSecretValue
    local SECRET

    local function StartMythicPull()
        Encounter.FireStart(Module.ENCOUNTER_ID, "Ulatek", Instance.DIFFICULTY_MYTHIC_RAID, 20)
    end

    local function EndMythicPull()
        Encounter.FireEnd(Module.ENCOUNTER_ID, "Ulatek", Instance.DIFFICULTY_MYTHIC_RAID, 20, 0)
    end

    local function SetBossUnits(n92Count)
        Unit.SetForTests("boss1", { exists = true, level = 93 })
        for index = 2, 8 do
            local token = "boss" .. index
            if index <= 1 + n92Count then
                Unit.SetForTests(token, { exists = true, level = 92 })
            elseif index == 2 + n92Count then
                Unit.SetForTests(token, { exists = true, level = 93 })
            else
                Unit.SetForTests(token, { exists = false })
            end
        end
    end

    local function AdvanceSteppedTo(targetTime)
        local step = 0.1
        while Timer.GetTime() + 1e-9 < targetTime do
            local remaining = targetTime - Timer.GetTime()
            if remaining > step then
                Timer.Advance(step)
            else
                Timer.Advance(remaining)
            end
        end
    end

    before_each(function()
        SECRET = MakeSecretValue("payload")
        savedIsSecretValue = _G.issecretvalue
        _G.issecretvalue = function(value)
            return value == SECRET
        end

        ns = Loader.Load()
        ns.Modules.Start(ns.Database.Load(nil))
        Module = ns.Modules.Get("Ulatek")
        Internals = ns.Modules.Internals("Ulatek")
        WretchAoe = Internals.WretchAoe
        Encounter = ns.Api.Encounter
        EncounterTimeline = ns.Api.EncounterTimeline
        Spell = ns.Api.Spell
        Timer = ns.Api.Timer
        Unit = ns.Api.Unit
        Instance = ns.Api.Instance
        CalloutManager = ns.CalloutManager
        L = ns.L
        Module:ListenForEncounter()
        SetBossUnits(0)
    end)

    after_each(function()
        _G.issecretvalue = savedIsSecretValue
    end)

    describe("5-pull EventLog replay acceptance", function()
        local function RunFixtureReplay(fixture)
            local log = {
                all = {},
                predicted = {},
                confirmed = {},
                finished = {},
                cancelled = {},
                expired = {},
            }
            local unsub = WretchAoe.OnEvent(function(eventType, entry, meta)
                local item = {
                    eventType = eventType,
                    entry = entry,
                    meta = meta,
                }
                log.all[#log.all + 1] = item
                log[eventType][#log[eventType] + 1] = item
            end)

            local appearSet = {}
            local disappearSet = {}
            for _, w in ipairs(fixture.wretchWindows) do
                appearSet[string.format("%.3f", w.appear)] = true
                disappearSet[string.format("%.3f", w.disappear)] = true
            end

            local currentN92 = 0
            SetBossUnits(0)
            local pullStart = Timer.GetTime()
            StartMythicPull()
            local machine = WretchAoe.GetActive()
            assert(machine ~= nil, "WretchAoe should be active")

            for _, ev in ipairs(fixture.events) do
                AdvanceSteppedTo(pullStart + ev.t)
                if ev.event == "ENCOUNTER_TIMELINE_EVENT_ADDED" then
                    EncounterTimeline.FireEventAdded(MakeTimelinePayload(ev.duration, SECRET))
                elseif ev.event == "INSTANCE_ENCOUNTER_ENGAGE_UNIT" then
                    local key = string.format("%.3f", ev.t)
                    if appearSet[key] then
                        appearSet[key] = nil
                        currentN92 = currentN92 + 1
                    end
                    if disappearSet[key] then
                        disappearSet[key] = nil
                        currentN92 = currentN92 - 1
                    end
                    SetBossUnits(currentN92)
                    Encounter.FireEngageUnit()
                elseif ev.event == "UNIT_SPELLCAST_START" then
                    if ev.unit == "boss2" then
                        -- Ensure boss2 is level 92 for boss2 casts as specified by the replay contract,
                        -- without altering the level-92 count during P1.
                        if currentN92 == 0 then
                            Unit.SetForTests("boss2", { exists = true, level = 92 })
                        end
                    end
                    Spell.FireCastStart(ev.unit, SECRET, SECRET)
                end
            end

            local stats = {
                pullStart = pullStart,
                stopped = machine:IsStopped(),
                aliveCapTriggers = machine:GetAliveCapTriggerCount(),
                unmatchedCasts = machine:GetUnmatchedCastCount(),
                activeEntries = machine:GetActiveEntries(),
            }
            EndMythicPull()
            unsub()
            return log, stats
        end

        for _, fixture in ipairs(PULL_FIXTURES) do
            it("satisfies all invariants on " .. fixture.name, function()
                local log, stats = RunFixtureReplay(fixture)

                -- Every boss2 cast in P1 matched a prediction within 0.6s.
                assert.equals(#fixture.expectedBoss2Casts, #log.confirmed)
                for index, expectedTime in ipairs(fixture.expectedBoss2Casts) do
                    local confirmed = log.confirmed[index]
                    assert.is_true(math.abs(confirmed.entry.castStart - expectedTime) < 0.001)
                    assert(
                        math.abs(confirmed.meta.delta) <= 0.6,
                        string.format(
                            "%s cast #%d delta %.3f exceeded 0.6s",
                            fixture.name,
                            index,
                            confirmed.meta.delta
                        )
                    )
                end

                assert.equals(0, stats.unmatchedCasts)
                assert.equals(0, #log.expired)
                assert.equals(0, stats.aliveCapTriggers)
                assert.is_true(stats.stopped)
                assert.equals(0, #stats.activeEntries)
            end)
        end

        it("cancels R1 third prediction and R2 second prediction on vanish in pulls 0, 1, 3", function()
            for _, pullIndex in ipairs({ 0, 1, 3 }) do
                local fixture = PULL_FIXTURES[pullIndex + 1]
                local log, stats = RunFixtureReplay(fixture)
                local r1Vanish = stats.pullStart + fixture.wretchWindows[1].disappear
                local r2Vanish = stats.pullStart + fixture.wretchWindows[2].disappear

                local cancelledR1Third = false
                local cancelledR2Second = false
                for _, item in ipairs(log.cancelled) do
                    if
                        item.entry.recordId == 1
                        and item.entry.state == "predicted"
                        and math.abs(item.meta.now - r1Vanish) < 0.001
                        and (item.entry.predictedStart - stats.pullStart) > 100
                    then
                        cancelledR1Third = true
                    end
                    if
                        item.entry.recordId == 2
                        and item.entry.state == "predicted"
                        and math.abs(item.meta.now - r2Vanish) < 0.001
                        and item.entry.predictedStart - r2Vanish >= 4.4
                        and item.entry.predictedStart - r2Vanish <= 15.3
                    then
                        cancelledR2Second = true
                    end
                end
                assert(cancelledR1Third, "Pull " .. pullIndex .. " should cancel R1 3rd prediction on vanish")
                assert(cancelledR2Second, "Pull " .. pullIndex .. " should cancel R2 2nd prediction on vanish")
            end
        end)

        it("keeps R1 second prediction as unobserved in pull 2 and finishes at 72.986", function()
            local fixture = PULL_FIXTURES[3] -- Pull 2
            local log = RunFixtureReplay(fixture)

            -- R1 should have only 2 predictions total (first cast + second cast); no 3rd prediction.
            local r1Predictions = 0
            for _, item in ipairs(log.predicted) do
                if item.entry.recordId == 1 then
                    r1Predictions = r1Predictions + 1
                end
            end
            assert.equals(2, r1Predictions)

            -- R1's 2nd cast (predicted 70.986, castDuration 2.0 -> land 72.986) finishes as unobserved.
            local unobservedFinished = nil
            for _, item in ipairs(log.finished) do
                if item.entry.recordId == 1 and item.entry.state == "unobserved" then
                    unobservedFinished = item
                end
            end
            assert(unobservedFinished ~= nil, "Expected R1 unobserved entry to finish")
            assert.is_true(math.abs(unobservedFinished.entry.predictedStart - 70.986) < 0.001)
            assert.is_true(math.abs(unobservedFinished.entry.estimatedLand - 72.986) < 0.001)
            assert.is_true(unobservedFinished.meta.now >= 72.986)

            -- R2's 2nd prediction is cancelled when R2 vanishes at 134.574.
            local cancelledR2Second = false
            for _, item in ipairs(log.cancelled) do
                if item.entry.recordId == 2 and math.abs(item.meta.now - 134.574) < 0.001 then
                    cancelledR2Second = true
                end
            end
            assert.is_true(cancelledR2Second)
        end)

        it("confirms R2 second cast at 139.162 in pull 4 and cancels it mid-cast on vanish at 140.181", function()
            local fixture = PULL_FIXTURES[5] -- Pull 4
            local log = RunFixtureReplay(fixture)

            local r2SecondConfirmed = log.confirmed[4]
            assert(r2SecondConfirmed ~= nil, "Expected R2 2nd cast to be confirmed")
            assert.equals(2, r2SecondConfirmed.entry.recordId)
            assert.is_true(math.abs(r2SecondConfirmed.entry.castStart - 139.162) < 0.001)
            assert.is_true(math.abs(r2SecondConfirmed.meta.delta - 0.415) < 0.02)
            assert.is_true(math.abs(r2SecondConfirmed.entry.estimatedLand - 141.162) < 0.001)

            local cancelledConfirmed = false
            local cancelledNextPred = false
            for _, item in ipairs(log.cancelled) do
                if item.entry.recordId == 2 and math.abs(item.meta.now - 140.181) < 0.001 then
                    if item.entry.state == "confirmed" and item.meta.reason == "died_casting" then
                        cancelledConfirmed = true
                    elseif item.entry.state == "predicted" then
                        cancelledNextPred = true
                    end
                end
            end
            assert.is_true(cancelledConfirmed)
            assert.is_true(cancelledNextPred)
        end)
    end)

    describe("edge cases and lifecycle", function()
        it("creates a fallback record when a level-92 add appears with no pending timeline bar", function()
            local events = {}
            local unsub = WretchAoe.OnEvent(function(eventType, entry)
                events[#events + 1] = { eventType = eventType, entry = entry }
            end)

            StartMythicPull()
            AdvanceSteppedTo(10.0)
            SetBossUnits(1)
            Encounter.FireEngageUnit()

            assert.equals(1, #events)
            assert.equals("predicted", events[1].eventType)
            -- spawnBase = 10.0 - 2.5 = 7.5; R1_FIRST_OFFSET = 34.6 -> 42.1
            assert.is_true(math.abs(events[1].entry.predictedStart - 42.1) < 0.001)
            assert.equals(WretchAoe.CONFIG.FALLBACK_WINDOW, events[1].entry.window)

            EndMythicPull()
            unsub()
        end)

        it("enforces alive cap when simultaneous vanish+spawn hides a death until the new add casts", function()
            local cancelled = {}
            local unsub = WretchAoe.OnEvent(function(eventType, entry, meta)
                if eventType == "cancelled" then
                    cancelled[#cancelled + 1] = { entry = entry, meta = meta }
                end
            end)

            StartMythicPull()
            -- R1 bar at t=0 -> baseline 1.0, first cast ~35.6
            EncounterTimeline.FireEventAdded(MakeTimelinePayload(1, SECRET))
            -- R2 bar at t=1.0 -> baseline 70.0, first cast ~103.9
            AdvanceSteppedTo(1.0)
            EncounterTimeline.FireEventAdded(MakeTimelinePayload(69, SECRET))
            -- R1 spawns at t=3.5 -> n92 = 1 (R1 alive)
            AdvanceSteppedTo(3.5)
            SetBossUnits(1)
            Encounter.FireEngageUnit()
            -- R1 casts at 37.5 -> confirmed, next predicted 72.3; then casts at 74.0 -> next predicted 108.8
            AdvanceSteppedTo(37.5)
            Spell.FireCastStart("boss2", SECRET, SECRET)
            AdvanceSteppedTo(74.0)
            Spell.FireCastStart("boss2", SECRET, SECRET)
            -- Suppose R1 dies and R2 spawns in the exact same scan: n92 stays 1!
            AdvanceSteppedTo(75.0)
            Encounter.FireEngageUnit()
            -- Now R2 casts at 103.9 -> matches R2 (103.9); R1's 108.8 is 4.9s away (> KEEP_IF_VANISH_WITHIN).
            -- Confirming R2 promotes R2 from pending -> alive, making 2 alive > n92 (1),
            -- which triggers alive_cap and kills R1 (cancelling R1's 108.8 prediction).
            AdvanceSteppedTo(103.9)
            Spell.FireCastStart("boss2", SECRET, SECRET)

            local machine = WretchAoe.GetActive()
            assert.equals(1, machine:GetAliveCapTriggerCount())
            assert.equals(1, #cancelled)
            assert.equals(1, cancelled[1].entry.recordId)
            assert.equals("alive_cap", cancelled[1].meta.reason)

            EndMythicPull()
            unsub()
        end)

        it("expires an unmatched prediction after EXPIRE_GRACE and emits no further prediction", function()
            local expired = {}
            local unsub = WretchAoe.OnEvent(function(eventType, entry)
                if eventType == "expired" then
                    expired[#expired + 1] = entry
                end
            end)

            StartMythicPull()
            EncounterTimeline.FireEventAdded(MakeTimelinePayload(1, SECRET))
            -- predictedStart = 35.6, EXPIRE_GRACE = 2.5 -> expires after 38.1
            AdvanceSteppedTo(38.0)
            assert.equals(0, #expired)
            assert.equals(1, #WretchAoe.GetActiveEntries())

            AdvanceSteppedTo(38.2)
            assert.equals(1, #expired)
            assert.equals(0, #WretchAoe.GetActiveEntries())

            EndMythicPull()
            unsub()
        end)

        it("ignores non-bossN tokens, secret tokens, and non-level-92 boss casts", function()
            local confirmed = 0
            local unsub = WretchAoe.OnEvent(function(eventType)
                if eventType == "confirmed" then
                    confirmed = confirmed + 1
                end
            end)

            StartMythicPull()
            EncounterTimeline.FireEventAdded(MakeTimelinePayload(1, SECRET))
            AdvanceSteppedTo(35.6)
            SetBossUnits(0)
            Spell.FireCastStart("boss1", SECRET, SECRET)
            Spell.FireCastStart("nameplate1", SECRET, SECRET)
            Spell.FireCastStart("target", SECRET, SECRET)
            Spell.FireCastStart("softenemy", SECRET, SECRET)
            Spell.FireCastStart("focus", SECRET, SECRET)
            Spell.FireCastStart(SECRET, SECRET, SECRET)
            assert.equals(0, confirmed)

            EndMythicPull()
            unsub()
        end)

        it("does not activate on Heroic and cleans up cleanly across repeated Mythic pulls", function()
            Encounter.FireStart(Module.ENCOUNTER_ID, "Ulatek", Instance.DIFFICULTY_HEROIC_RAID, 20)
            assert.is_nil(WretchAoe.GetActive())
            Encounter.FireEnd(Module.ENCOUNTER_ID, "Ulatek", Instance.DIFFICULTY_HEROIC_RAID, 20, 0)

            local predictedCount = 0
            local unsub = WretchAoe.OnEvent(function(eventType)
                if eventType == "predicted" then
                    predictedCount = predictedCount + 1
                end
            end)

            for _ = 1, 2 do
                StartMythicPull()
                assert(WretchAoe.GetActive() ~= nil, "WretchAoe should be active in Mythic pull")
                EncounterTimeline.FireEventAdded(MakeTimelinePayload(1, SECRET))
                EndMythicPull()
                assert.is_nil(WretchAoe.GetActive())
                assert.equals(0, #WretchAoe.GetActiveEntries())
            end
            assert.equals(2, predictedCount)
            assert.is_false(EncounterTimeline.HasEventAddedListener())
            assert.is_false(Spell.HasCastStartListener())
            unsub()
        end)
    end)

    describe("wretchAoe callout calibration and cancellation", function()
        local function FindWretchCallout()
            local active = CalloutManager.GetActive()
            for index = 1, #active do
                if active[index].text == L.ULATEK_WRETCH_AOE_CALLOUT then
                    return active[index]
                end
            end
            return nil
        end

        it("keeps baseline activation and silently updates expiresAt on confirmed cast without changing id", function()
            Module:SetWretchAoeReminderEnabled(true)
            StartMythicPull()

            -- Timeline predicts R1 #1 cast at 35.6 (land 39.6), but baseline activates at 30.4 with expiresAt 38.4.
            EncounterTimeline.FireEventAdded(MakeTimelinePayload(1, SECRET))
            AdvanceSteppedTo(3.5)
            SetBossUnits(1)
            Encounter.FireEngageUnit()

            AdvanceSteppedTo(30.4)
            local before = FindWretchCallout()
            assert(before ~= nil, "Baseline wretchAoe callout should activate at 30.4")
            assert.is_true(math.abs(before.expiresAt - 38.4) < 0.001)
            local initialId = before.id

            -- Actual cast starts at 35.769 (4.0s cast -> land 39.769): updates expiresAt in place, same id.
            AdvanceSteppedTo(35.769)
            Spell.FireCastStart("boss2", SECRET, SECRET)
            local after = FindWretchCallout()
            assert(after ~= nil, "Callout should remain active after calibration")
            assert.equals(initialId, after.id)
            assert.is_true(math.abs(after.expiresAt - 39.769) < 0.001)

            -- Passing the old baseline expiry (38.4) must not hide the calibrated callout.
            AdvanceSteppedTo(39.0)
            assert(FindWretchCallout() ~= nil, "Callout should stay visible until calibrated 39.769")
            AdvanceSteppedTo(39.8)
            assert.is_nil(FindWretchCallout())

            EndMythicPull()
        end)

        it("re-shows callout if confirmed cast starts slightly after baseline expiry (pull 1 hit #2)", function()
            Module:SetWretchAoeReminderEnabled(true)
            StartMythicPull()

            EncounterTimeline.FireEventAdded(MakeTimelinePayload(1, SECRET))
            AdvanceSteppedTo(3.668)
            SetBossUnits(1)
            Encounter.FireEngageUnit()
            AdvanceSteppedTo(35.569)
            Spell.FireCastStart("boss2", SECRET, SECRET)

            -- Baseline hit #2 is 70.5; expires at 70.5 before actual cast at 70.785.
            AdvanceSteppedTo(70.6)
            assert.is_nil(FindWretchCallout())

            AdvanceSteppedTo(70.785)
            Spell.FireCastStart("boss2", SECRET, SECRET)
            local active = FindWretchCallout()
            assert(active ~= nil, "Confirmed cast after baseline expiry should show remaining cast countdown")
            assert.is_true(math.abs(active.expiresAt - 72.785) < 0.001)

            EndMythicPull()
        end)

        it("suppresses future callout when caster dies before activation and does not cancel R2 hit #3", function()
            Module:SetWretchAoeReminderEnabled(true)
            StartMythicPull()

            EncounterTimeline.FireEventAdded(MakeTimelinePayload(1, SECRET))
            AdvanceSteppedTo(0.999)
            EncounterTimeline.FireEventAdded(MakeTimelinePayload(69, SECRET))
            AdvanceSteppedTo(3.588)
            SetBossUnits(1)
            Encounter.FireEngageUnit()
            AdvanceSteppedTo(35.769)
            Spell.FireCastStart("boss2", SECRET, SECRET)
            AdvanceSteppedTo(70.177)
            Spell.FireCastStart("boss2", SECRET, SECRET)
            AdvanceSteppedTo(72.329)
            SetBossUnits(2)
            Encounter.FireEngageUnit()
            -- R1 dies at 74.963 -> cancels R1 #3; must NOT affect R2 #1 (hit #3 at 107.8).
            AdvanceSteppedTo(74.963)
            SetBossUnits(1)
            Encounter.FireEngageUnit()

            AdvanceSteppedTo(99.8)
            local hit3 = FindWretchCallout()
            assert(hit3 ~= nil, "R2 #1 callout (hit #3) should still activate at 99.8")
            assert.is_true(math.abs(hit3.expiresAt - 107.8) < 0.001)

            AdvanceSteppedTo(104.146)
            Spell.FireCastStart("boss2", SECRET, SECRET)
            -- R2 dies at 128.198 before hit #4 activates at 132.3 -> hit #4 must be suppressed.
            AdvanceSteppedTo(128.198)
            SetBossUnits(0)
            Encounter.FireEngageUnit()

            AdvanceSteppedTo(132.4)
            assert.is_nil(FindWretchCallout())

            EndMythicPull()
        end)

        it("aborts an active callout immediately when caster dies during warning or mid-cast", function()
            Module:SetWretchAoeReminderEnabled(true)
            StartMythicPull()

            EncounterTimeline.FireEventAdded(MakeTimelinePayload(1, SECRET))
            AdvanceSteppedTo(0.995)
            EncounterTimeline.FireEventAdded(MakeTimelinePayload(69, SECRET))
            AdvanceSteppedTo(3.572)
            SetBossUnits(1)
            Encounter.FireEngageUnit()
            AdvanceSteppedTo(35.073)
            Spell.FireCastStart("boss2", SECRET, SECRET)
            AdvanceSteppedTo(70.262)
            Spell.FireCastStart("boss2", SECRET, SECRET)
            AdvanceSteppedTo(73.190)
            SetBossUnits(0)
            Encounter.FireEngageUnit()
            AdvanceSteppedTo(73.450)
            SetBossUnits(1)
            Encounter.FireEngageUnit()
            AdvanceSteppedTo(103.947)
            Spell.FireCastStart("boss2", SECRET, SECRET)

            -- Hit #4 activates at 132.3, confirms at 139.162 (land 141.162), then R2 dies at 140.181.
            AdvanceSteppedTo(132.3)
            assert(FindWretchCallout() ~= nil)
            AdvanceSteppedTo(139.162)
            Spell.FireCastStart("boss2", SECRET, SECRET)
            local calibrated = FindWretchCallout()
            assert(calibrated ~= nil)
            assert.is_true(math.abs(calibrated.expiresAt - 141.162) < 0.001)

            AdvanceSteppedTo(140.181)
            SetBossUnits(0)
            Encounter.FireEngageUnit()
            assert.is_nil(FindWretchCallout())

            EndMythicPull()
        end)

        it("does not show calibrated callout when wretchAoe reminder is disabled", function()
            Module:SetWretchAoeReminderEnabled(false)
            StartMythicPull()

            EncounterTimeline.FireEventAdded(MakeTimelinePayload(1, SECRET))
            AdvanceSteppedTo(3.5)
            SetBossUnits(1)
            Encounter.FireEngageUnit()
            AdvanceSteppedTo(35.6)
            Spell.FireCastStart("boss2", SECRET, SECRET)
            assert.is_nil(FindWretchCallout())

            EndMythicPull()
        end)

        it("tracks P3 Wretch 3 inside 7:09 +-5s and calibrates hits #5 and #6", function()
            Module:SetWretchAoeReminderEnabled(true)
            StartMythicPull()

            -- Enter P2 via 118 bar.
            AdvanceSteppedTo(170.0)
            EncounterTimeline.FireEventAdded(MakeTimelinePayload(118, SECRET))
            local machine = WretchAoe.GetActive()
            assert.equals("P2_WAIT", machine:GetPhase())

            -- Wretch 3 engages at 429.0s (7:09) -> spawnBase 426.5, predictedStart 460.4, land 464.4.
            AdvanceSteppedTo(429.0)
            SetBossUnits(1)
            Encounter.FireEngageUnit()
            assert.equals("P3", machine:GetPhase())

            -- Baseline hit #5 activates at 456.9 (464.9 - 8).
            AdvanceSteppedTo(456.9)
            local hit5Before = FindWretchCallout()
            assert(hit5Before ~= nil, "Baseline hit #5 should activate at 456.9")
            assert.is_true(math.abs(hit5Before.expiresAt - 464.9) < 0.001)
            local hit5Id = hit5Before.id

            -- Wretch 3 casts #1 at 461.2 (4.0s cast -> land 465.2).
            AdvanceSteppedTo(461.2)
            Spell.FireCastStart("boss2", SECRET, SECRET)
            local hit5After = FindWretchCallout()
            assert(hit5After ~= nil)
            assert.equals(hit5Id, hit5After.id)
            assert.is_true(math.abs(hit5After.expiresAt - 465.2) < 0.001)

            -- Baseline hit #6 activates at 489.0 (497.0 - 8).
            AdvanceSteppedTo(489.0)
            local hit6Before = FindWretchCallout()
            assert(hit6Before ~= nil, "Baseline hit #6 should activate at 489.0")
            assert.is_true(math.abs(hit6Before.expiresAt - 497.0) < 0.001)
            local hit6Id = hit6Before.id

            -- Wretch 3 casts #2 at 496.3 (predicted 496.0, 2.0s cast -> land 498.3).
            AdvanceSteppedTo(496.3)
            Spell.FireCastStart("boss2", SECRET, SECRET)
            local hit6After = FindWretchCallout()
            assert(hit6After ~= nil)
            assert.equals(hit6Id, hit6After.id)
            assert.is_true(math.abs(hit6After.expiresAt - 498.3) < 0.001)

            EndMythicPull()
        end)

        it("ignores level-92 spawns outside 7:09 +-5s and avoids false cancel when another P3 add dies", function()
            Module:SetWretchAoeReminderEnabled(true)
            StartMythicPull()

            AdvanceSteppedTo(170.0)
            EncounterTimeline.FireEventAdded(MakeTimelinePayload(118, SECRET))
            local machine = WretchAoe.GetActive()

            -- A level-92 bossN spawning before the window (410s) is not Wretch 3.
            AdvanceSteppedTo(410.0)
            SetBossUnits(1)
            Encounter.FireEngageUnit()
            assert.equals("P2_WAIT", machine:GetPhase())
            assert.equals(0, #machine:GetActiveEntries())

            AdvanceSteppedTo(415.0)
            SetBossUnits(0)
            Encounter.FireEngageUnit()

            -- Wretch 3 spawns at 429.0s inside [424, 434].
            AdvanceSteppedTo(429.0)
            SetBossUnits(1)
            Encounter.FireEngageUnit()
            assert.equals("P3", machine:GetPhase())
            assert.equals(1, #machine:GetActiveEntries())

            -- After the window ends (445s), another level-92 bossN spawns -> ignored (still only 1 active entry).
            AdvanceSteppedTo(445.0)
            SetBossUnits(2)
            Encounter.FireEngageUnit()
            assert.equals(1, #machine:GetActiveEntries())

            -- That other add dies at 452s (n92: 2 -> 1) -> must NOT falsely cancel Wretch 3!
            AdvanceSteppedTo(452.0)
            SetBossUnits(1)
            Encounter.FireEngageUnit()
            assert.equals(1, #machine:GetActiveEntries())

            -- Hit #5 still activates and calibrates normally.
            AdvanceSteppedTo(456.9)
            assert(FindWretchCallout() ~= nil)
            AdvanceSteppedTo(461.0)
            Spell.FireCastStart("boss2", SECRET, SECRET)
            local hit5 = FindWretchCallout()
            assert(hit5 ~= nil)
            assert.is_true(math.abs(hit5.expiresAt - 465.0) < 0.001)

            -- Now Wretch 3 dies at 491.0 (n92: 1 -> 0) while hit #6 is active -> immediately aborts hit #6.
            AdvanceSteppedTo(489.0)
            assert(FindWretchCallout() ~= nil)
            AdvanceSteppedTo(491.0)
            SetBossUnits(0)
            Encounter.FireEngageUnit()
            assert.is_nil(FindWretchCallout())

            EndMythicPull()
        end)

        it("does not label a post-window level-92 bossN as Wretch 3 when none spawned in window", function()
            Module:SetWretchAoeReminderEnabled(true)
            StartMythicPull()

            AdvanceSteppedTo(170.0)
            EncounterTimeline.FireEventAdded(MakeTimelinePayload(118, SECRET))
            local machine = WretchAoe.GetActive()

            AdvanceSteppedTo(440.0)
            SetBossUnits(1)
            Encounter.FireEngageUnit()
            assert.equals("P2_WAIT", machine:GetPhase())
            assert.equals(0, #machine:GetActiveEntries())

            EndMythicPull()
        end)

        it("restores P3 Wretch 3 and hit #5 when boss2 briefly leaves and re-engages before activation", function()
            Module:SetWretchAoeReminderEnabled(true)
            StartMythicPull()

            AdvanceSteppedTo(170.085)
            EncounterTimeline.FireEventAdded(MakeTimelinePayload(118, SECRET))
            local machine = WretchAoe.GetActive()

            -- Replays real P3 log: Wretch 3 engages at 430.775, drops off boss2 at 435.309, returns at 451.115.
            AdvanceSteppedTo(430.775)
            SetBossUnits(1)
            Encounter.FireEngageUnit()
            assert.equals("P3", machine:GetPhase())
            assert.equals(1, #machine:GetActiveEntries())

            AdvanceSteppedTo(435.309)
            SetBossUnits(0)
            Encounter.FireEngageUnit()
            assert.equals(0, #machine:GetActiveEntries())

            AdvanceSteppedTo(451.115)
            SetBossUnits(1)
            Encounter.FireEngageUnit()
            assert.equals(1, #machine:GetActiveEntries())

            -- Baseline hit #5 activates normally at 456.9 and calibrates on the 460.821 cast (land 464.821).
            AdvanceSteppedTo(456.9)
            local hit5Before = FindWretchCallout()
            assert(hit5Before ~= nil, "Restored hit #5 should activate at 456.9")
            assert.is_true(math.abs(hit5Before.expiresAt - 464.9) < 0.001)
            local hit5Id = hit5Before.id

            AdvanceSteppedTo(460.821)
            Spell.FireCastStart("boss2", SECRET, SECRET)
            local hit5After = FindWretchCallout()
            assert(hit5After ~= nil)
            assert.equals(hit5Id, hit5After.id)
            assert.is_true(math.abs(hit5After.expiresAt - 464.821) < 0.001)

            -- Hit #6 still activates at 489.0.
            AdvanceSteppedTo(489.0)
            assert(FindWretchCallout() ~= nil)

            EndMythicPull()
        end)

        it("shows hit #5 immediately if P3 Wretch 3 re-engages after 456.9 but before cast expiry", function()
            Module:SetWretchAoeReminderEnabled(true)
            StartMythicPull()

            AdvanceSteppedTo(170.0)
            EncounterTimeline.FireEventAdded(MakeTimelinePayload(118, SECRET))

            AdvanceSteppedTo(430.775)
            SetBossUnits(1)
            Encounter.FireEngageUnit()

            AdvanceSteppedTo(435.309)
            SetBossUnits(0)
            Encounter.FireEngageUnit()

            -- 456.9 passes while vanished -> callout stays hidden.
            AdvanceSteppedTo(457.0)
            assert.is_nil(FindWretchCallout())

            -- Re-engages at 458.0 -> immediately shows hit #5 countdown until 464.9, then calibrates on cast.
            AdvanceSteppedTo(458.0)
            SetBossUnits(1)
            Encounter.FireEngageUnit()
            local hit5 = FindWretchCallout()
            assert(hit5 ~= nil, "Late re-engage should immediately show hit #5")
            assert.is_true(math.abs(hit5.expiresAt - 464.9) < 0.001)

            AdvanceSteppedTo(460.821)
            Spell.FireCastStart("boss2", SECRET, SECRET)
            local calibrated = FindWretchCallout()
            assert(calibrated ~= nil)
            assert.is_true(math.abs(calibrated.expiresAt - 464.821) < 0.001)

            EndMythicPull()
        end)

        it("does not revive P3 Wretch 3 after cast #1 window expires or after cast #1 was confirmed", function()
            Module:SetWretchAoeReminderEnabled(true)
            StartMythicPull()

            AdvanceSteppedTo(170.0)
            EncounterTimeline.FireEventAdded(MakeTimelinePayload(118, SECRET))
            local machine = WretchAoe.GetActive()

            -- Vanishes at 435.3 and does not return before predictedStart (462.175) + EXPIRE_GRACE (2.5).
            AdvanceSteppedTo(430.775)
            SetBossUnits(1)
            Encounter.FireEngageUnit()
            AdvanceSteppedTo(435.309)
            SetBossUnits(0)
            Encounter.FireEngageUnit()

            AdvanceSteppedTo(457.0)
            assert.is_nil(FindWretchCallout())

            AdvanceSteppedTo(466.0)
            SetBossUnits(1)
            Encounter.FireEngageUnit()
            assert.equals(0, #machine:GetActiveEntries())
            assert.is_nil(FindWretchCallout())

            EndMythicPull()

            -- Separate pull: dies after cast #1 confirmed -> another level-92 add later must not revive hit #6.
            StartMythicPull()
            AdvanceSteppedTo(170.0)
            EncounterTimeline.FireEventAdded(MakeTimelinePayload(118, SECRET))
            machine = WretchAoe.GetActive()

            AdvanceSteppedTo(429.0)
            SetBossUnits(1)
            Encounter.FireEngageUnit()
            AdvanceSteppedTo(461.2)
            Spell.FireCastStart("boss2", SECRET, SECRET)

            -- Wretch 3 dies at 475.0 (cancels hit #6); another level-92 add appears at 485.0.
            AdvanceSteppedTo(475.0)
            SetBossUnits(0)
            Encounter.FireEngageUnit()
            AdvanceSteppedTo(485.0)
            SetBossUnits(1)
            Encounter.FireEngageUnit()
            assert.equals(0, #machine:GetActiveEntries())

            AdvanceSteppedTo(489.5)
            assert.is_nil(FindWretchCallout())

            EndMythicPull()
        end)
    end)
end)
