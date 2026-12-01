local Loader = require("helpers.loader")

local EPSILON = 1e-9

local function AssertNear(expected, actual)
    if math.abs(expected - actual) >= EPSILON then
        error(string.format("expected %.12f, got %.12f", expected, actual), 2)
    end
end

describe("BossEncounter", function()
    local ns, BossEncounter, Encounter, Timer, GameEvents

    before_each(function()
        ns = Loader.Load()
        BossEncounter = ns.BossEncounter
        Encounter = ns.Api.Encounter
        Timer = ns.Api.Timer
        GameEvents = ns.Api.GameEvents
    end)

    describe("constructor and metadata", function()
        it("exposes read-only metadata without subscribing to game events", function()
            local startsBefore = #(GameEvents.handlers["ENCOUNTER_START"] or {})
            local endsBefore = #(GameEvents.handlers["ENCOUNTER_END"] or {})

            local handle = BossEncounter.New({ encounterID = 3420, instanceID = 3004 })
            assert.equals(3420, handle.encounterID)
            assert.equals(3004, handle.instanceID)
            assert.is_false(handle:IsInEncounter())
            assert.is_false(handle:IsTestPullActive())
            assert.is_false(handle:IsPullActive())
            assert.is_nil(handle:GetActivePull())
            assert.equals(startsBefore, #(GameEvents.handlers["ENCOUNTER_START"] or {}))
            assert.equals(endsBefore, #(GameEvents.handlers["ENCOUNTER_END"] or {}))

            local ok = pcall(function()
                handle.encounterID = 9999
            end)
            assert.is_false(ok)
            assert.equals(3420, handle.encounterID)

            local noInstance = BossEncounter.New({ encounterID = 1234 })
            assert.equals(1234, noInstance.encounterID)
            assert.is_nil(noInstance.instanceID)
        end)
    end)

    describe("live pulls", function()
        it("tracks active state, raw difficultyID, and LIFO scope disposal before onPullEnd/onEncounterEnd", function()
            local log = {}
            local seenPull = nil
            local handle = BossEncounter.New({ encounterID = 5001, instanceID = 3004 })
            handle:Enable({
                onPullStart = function(pull)
                    seenPull = pull
                    assert.is_true(handle:IsInEncounter())
                    assert.is_false(handle:IsTestPullActive())
                    assert.is_true(handle:IsPullActive())
                    assert.equals(pull, handle:GetActivePull())
                    assert.equals(5001, pull.encounterID)
                    assert.equals(15, pull.difficultyID)
                    assert.is_false(pull.isTest)
                    assert.equals(1, pull.rate)
                    pull.scope:Add(function()
                        table.insert(log, "scope1")
                    end)
                    pull.scope:Add(function()
                        table.insert(log, "scope2")
                    end)
                end,
                onPullEnd = function(pull)
                    assert.equals(seenPull, pull)
                    assert.is_false(handle:IsInEncounter())
                    assert.is_false(handle:IsPullActive())
                    assert.is_nil(handle:GetActivePull())
                    table.insert(log, "onPullEnd")
                end,
                onEncounterEnd = function(info)
                    assert.is_false(handle:IsInEncounter())
                    assert.is_nil(handle:GetActivePull())
                    table.insert(log, {
                        event = "onEncounterEnd",
                        encounterID = info.encounterID,
                        difficultyID = info.difficultyID,
                        groupSize = info.groupSize,
                        success = info.success,
                    })
                end,
            })

            Encounter.FireStart(9999, "Other", 16, 20)
            assert.is_false(handle:IsInEncounter())
            assert.is_nil(seenPull)

            Encounter.FireStart(5001, "Boss", 15, 20)
            assert.is_true(handle:IsInEncounter())
            assert.equals(seenPull, handle:GetActivePull())

            Encounter.FireEnd(9999, "Other", 16, 20, 1)
            assert.is_true(handle:IsInEncounter())

            Encounter.FireEnd(5001, "Boss", 15, 22, 1)
            assert.is_false(handle:IsInEncounter())
            assert.is_false(handle:IsPullActive())
            assert.is_nil(handle:GetActivePull())
            assert.same({
                "scope2",
                "scope1",
                "onPullEnd",
                {
                    event = "onEncounterEnd",
                    encounterID = 5001,
                    difficultyID = 15,
                    groupSize = 22,
                    success = true,
                },
            }, log)
        end)

        it("normalizes ENCOUNTER_END success=0 to false and fires onEncounterEnd without an active pull", function()
            local ended = nil
            local pullEnds = 0
            local handle = BossEncounter.New({ encounterID = 5002 })
            handle:Enable({
                onPullStart = function() end,
                onPullEnd = function()
                    pullEnds = pullEnds + 1
                end,
                onEncounterEnd = function(info)
                    ended = info
                end,
            })

            Encounter.FireEnd(5002, "Boss", 16, 20, 0)
            assert.equals(0, pullEnds)
            assert.same({
                encounterID = 5002,
                difficultyID = 16,
                groupSize = 20,
                success = false,
            }, ended)
        end)

        it("is idempotent on double Enable without stacking listeners", function()
            local startsBefore = #(GameEvents.handlers["ENCOUNTER_START"] or {})
            local endsBefore = #(GameEvents.handlers["ENCOUNTER_END"] or {})
            local starts, ends = 0, 0
            local handle = BossEncounter.New({ encounterID = 5003 })
            local handlers = {
                onPullStart = function()
                    starts = starts + 1
                end,
                onPullEnd = function()
                    ends = ends + 1
                end,
            }

            handle:Enable(handlers)
            handle:Enable(handlers)

            assert.equals(startsBefore + 1, #(GameEvents.handlers["ENCOUNTER_START"] or {}))
            assert.equals(endsBefore + 1, #(GameEvents.handlers["ENCOUNTER_END"] or {}))

            Encounter.FireStart(5003, "Boss", 16, 20)
            Encounter.FireEnd(5003, "Boss", 16, 20, 1)
            assert.equals(1, starts)
            assert.equals(1, ends)
        end)
    end)

    describe("EncounterPull clock helpers", function()
        it("computes elapsed, wall time, real delay, and schedules At at rate = 1", function()
            local fired = {}
            local capturedPull = nil
            local handle = BossEncounter.New({ encounterID = 5010 })
            handle:Enable({
                onPullStart = function(pull)
                    capturedPull = pull
                    pull:At(-1, function()
                        table.insert(fired, "past")
                    end)
                    pull:At(0, function()
                        table.insert(fired, "zero")
                    end)
                    pull:At(10, function()
                        table.insert(fired, "ten")
                    end)
                end,
            })

            Timer.Advance(100)
            Encounter.FireStart(5010, "Boss", 16, 20)
            assert.equals(100, capturedPull.startTime)
            assert.same({ "past", "zero" }, fired)
            AssertNear(0, capturedPull:GetElapsed())
            AssertNear(112, capturedPull:ToWallTime(12))
            AssertNear(12, capturedPull:ToRealDelay(12))

            Timer.Advance(4)
            AssertNear(4, capturedPull:GetElapsed())
            capturedPull:At(4, function()
                table.insert(fired, "now")
            end)
            assert.same({ "past", "zero", "now" }, fired)

            Timer.Advance(5.9)
            assert.same({ "past", "zero", "now" }, fired)
            Timer.Advance(0.1)
            assert.same({ "past", "zero", "now", "ten" }, fired)
        end)

        it("scales GetElapsed, ToWallTime, ToRealDelay, and At under rate > 1", function()
            local fired = {}
            local capturedPull = nil
            local handle = BossEncounter.New({ encounterID = 5011 })
            handle:Enable({
                onPullStart = function(pull)
                    capturedPull = pull
                    pull:At(30, function()
                        table.insert(fired, "thirty")
                    end)
                end,
            })

            Timer.Advance(50)
            local pull = handle:StartTestPull({ rate = 3 })
            assert.equals(pull, capturedPull)
            assert.equals(50, pull.startTime)
            assert.equals(3, pull.rate)
            AssertNear(0, pull:GetElapsed())
            AssertNear(60, pull:ToWallTime(30))
            AssertNear(10, pull:ToRealDelay(30))

            Timer.Advance(5)
            AssertNear(15, pull:GetElapsed())
            assert.same({}, fired)

            -- Schedule at pullElapsed = 24 while elapsed is already 15 (remaining pull = 9, real = 3).
            pull:At(24, function()
                table.insert(fired, "twentyfour")
            end)
            Timer.Advance(3)
            assert.same({ "twentyfour" }, fired)

            Timer.Advance(2)
            AssertNear(30, pull:GetElapsed())
            assert.same({ "twentyfour", "thirty" }, fired)
        end)

        it("no-ops pull:At for both immediate and future times once pull.scope is disposed", function()
            local handle = BossEncounter.New({ encounterID = 5012 })
            local capturedPull = nil
            local fired = 0
            handle:SetHandlers({
                onPullStart = function(pull)
                    capturedPull = pull
                end,
            })

            handle:StartTestPull({ rate = 1 })
            handle:StopTestPull()
            assert.is_true(capturedPull.scope:IsDisposed())

            capturedPull:At(0, function()
                fired = fired + 1
            end)
            capturedPull:At(5, function()
                fired = fired + 1
            end)
            Timer.Advance(10)
            assert.equals(0, fired)
        end)
    end)

    describe("test pulls", function()
        it("starts, stops, and restarts cleanly without leaking timers or scopes", function()
            local log = {}
            local handle = BossEncounter.New({ encounterID = 5020 })
            handle:Enable({
                onPullStart = function(pull)
                    table.insert(log, "start:" .. pull.difficultyID .. ":" .. pull.rate)
                    pull.scope:Add(function()
                        table.insert(log, "dispose:" .. pull.rate)
                    end)
                    pull:At(10, function()
                        table.insert(log, "timer:" .. pull.rate)
                    end)
                end,
                onPullEnd = function(pull)
                    assert.is_false(handle:IsTestPullActive())
                    assert.is_nil(handle:GetActivePull())
                    table.insert(log, "end:" .. pull.rate)
                end,
            })

            local first = handle:StartTestPull({ difficultyID = 16, rate = 2 })
            assert.is_false(first == nil)
            assert.is_true(first.isTest)
            assert.is_false(handle:IsInEncounter())
            assert.is_true(handle:IsTestPullActive())
            assert.is_true(handle:IsPullActive())
            assert.equals(first, handle:GetActivePull())

            -- Restarting disposes the first test pull first.
            local second = handle:StartTestPull({ difficultyID = 15, rate = 4 })
            assert.is_true(second ~= first)
            assert.equals(second, handle:GetActivePull())
            assert.same({
                "start:16:2",
                "dispose:2",
                "end:2",
                "start:15:4",
            }, log)

            Timer.Advance(2.5)
            assert.same({
                "start:16:2",
                "dispose:2",
                "end:2",
                "start:15:4",
                "timer:4",
            }, log)

            -- StopTestPull disposes and is safe to call repeatedly.
            handle:StopTestPull()
            handle:StopTestPull()
            assert.is_false(handle:IsTestPullActive())
            assert.is_false(handle:IsPullActive())
            assert.is_nil(handle:GetActivePull())
            assert.same({
                "start:16:2",
                "dispose:2",
                "end:2",
                "start:15:4",
                "timer:4",
                "dispose:4",
                "end:4",
            }, log)
        end)

        it("runs onTick at 0 and tickInterval, clamps at duration, disposes, and calls onFinished", function()
            local ticks = {}
            local events = {}
            local handle = BossEncounter.New({ encounterID = 5021 })
            handle:Enable({
                onPullStart = function(pull)
                    pull.scope:Add(function()
                        table.insert(events, "scopeDispose")
                    end)
                end,
                onPullEnd = function()
                    table.insert(events, "onPullEnd")
                end,
            })

            handle:StartTestPull({
                rate = 2,
                duration = 0.25,
                tickInterval = 0.05,
                onTick = function(elapsed, duration, rate)
                    table.insert(ticks, { elapsed = elapsed, duration = duration, rate = rate })
                end,
                onFinished = function()
                    assert.is_false(handle:IsTestPullActive())
                    assert.is_nil(handle:GetActivePull())
                    table.insert(events, "onFinished")
                end,
            })

            assert.equals(1, #ticks)
            AssertNear(0, ticks[1].elapsed)
            assert.equals(0.25, ticks[1].duration)
            assert.equals(2, ticks[1].rate)

            Timer.Advance(0.05)
            assert.equals(2, #ticks)
            AssertNear(0.1, ticks[2].elapsed)
            assert.is_true(handle:IsTestPullActive())

            Timer.Advance(0.05)
            assert.equals(3, #ticks)
            AssertNear(0.2, ticks[3].elapsed)
            assert.is_true(handle:IsTestPullActive())

            Timer.Advance(0.025)
            assert.equals(3, #ticks)
            assert.is_false(handle:IsTestPullActive())
            assert.same({ "scopeDispose", "onPullEnd", "onFinished" }, events)

            -- Further time does not fire leftover tickers or onFinished again.
            Timer.Advance(1)
            assert.equals(3, #ticks)
            assert.same({ "scopeDispose", "onPullEnd", "onFinished" }, events)

            -- Jumping past duration in one step clamps onTick elapsed to duration before finishing.
            ticks = {}
            events = {}
            handle:StartTestPull({
                rate = 2,
                duration = 0.2,
                tickInterval = 0.05,
                onTick = function(elapsed)
                    table.insert(ticks, elapsed)
                end,
                onFinished = function()
                    table.insert(events, "onFinished")
                end,
            })
            Timer.Advance(0.2)
            assert.equals(2, #ticks)
            AssertNear(0, ticks[1])
            AssertNear(0.2, ticks[2])
            assert.same({ "scopeDispose", "onPullEnd", "onFinished" }, events)
        end)

        it("is preempted by live ENCOUNTER_START and StartTestPull is a no-op during live pull", function()
            local log = {}
            local onEncounterEnds = 0
            local handle = BossEncounter.New({ encounterID = 5022 })
            handle:Enable({
                onPullStart = function(pull)
                    table.insert(log, pull.isTest and "start:test" or "start:live")
                    pull.scope:Add(function()
                        table.insert(log, pull.isTest and "dispose:test" or "dispose:live")
                    end)
                end,
                onPullEnd = function(pull)
                    table.insert(log, pull.isTest and "end:test" or "end:live")
                end,
                onEncounterEnd = function()
                    onEncounterEnds = onEncounterEnds + 1
                end,
            })

            handle:StartTestPull({ rate = 3 })
            assert.is_true(handle:IsTestPullActive())

            -- Real ENCOUNTER_START disposes the active test pull first, without firing onEncounterEnd.
            Encounter.FireStart(5022, "Boss", 16, 20)
            assert.is_false(handle:IsTestPullActive())
            assert.is_true(handle:IsInEncounter())
            assert.equals(0, onEncounterEnds)
            assert.same({
                "start:test",
                "dispose:test",
                "end:test",
                "start:live",
            }, log)

            -- StartTestPull is a no-op while live pull is active.
            assert.is_nil(handle:StartTestPull({ rate = 2 }))
            assert.is_false(handle:IsTestPullActive())
            assert.is_true(handle:IsInEncounter())

            Encounter.FireEnd(5022, "Boss", 16, 20, 1)
            assert.equals(1, onEncounterEnds)
            assert.same({
                "start:test",
                "dispose:test",
                "end:test",
                "start:live",
                "dispose:live",
                "end:live",
            }, log)
        end)

        it("runs test pulls via SetHandlers without subscribing to live ENCOUNTER_START", function()
            local startsBefore = #(GameEvents.handlers["ENCOUNTER_START"] or {})
            local endsBefore = #(GameEvents.handlers["ENCOUNTER_END"] or {})
            local liveStarts, testStarts = 0, 0
            local handle = BossEncounter.New({ encounterID = 5023 })
            handle:SetHandlers({
                onPullStart = function(pull)
                    if pull.isTest then
                        testStarts = testStarts + 1
                    else
                        liveStarts = liveStarts + 1
                    end
                end,
            })

            assert.equals(startsBefore, #(GameEvents.handlers["ENCOUNTER_START"] or {}))
            assert.equals(endsBefore, #(GameEvents.handlers["ENCOUNTER_END"] or {}))

            handle:StartTestPull({ rate = 2 })
            assert.equals(1, testStarts)
            assert.is_true(handle:IsTestPullActive())

            Encounter.FireStart(5023, "Boss", 16, 20)
            assert.equals(0, liveStarts)
            assert.is_false(handle:IsInEncounter())
            handle:StopTestPull()

            handle:Enable()
            assert.equals(startsBefore + 1, #(GameEvents.handlers["ENCOUNTER_START"] or {}))
            assert.equals(endsBefore + 1, #(GameEvents.handlers["ENCOUNTER_END"] or {}))
            Encounter.FireStart(5023, "Boss", 16, 20)
            assert.equals(1, liveStarts)
            assert.is_true(handle:IsInEncounter())
        end)
    end)

    describe("error recovery", function()
        local savedDebugstack

        before_each(function()
            savedDebugstack = _G.debugstack
        end)

        after_each(function()
            _G.debugstack = savedDebugstack
        end)

        it("disposes scope, clears active state, and propagates when onPullStart throws on live pull", function()
            local cleaned = 0
            local pullEnds = 0
            local handle = BossEncounter.New({ encounterID = 5030 })
            handle:Enable({
                onPullStart = function(pull)
                    assert.is_true(handle:IsInEncounter())
                    pull.scope:Add(function()
                        cleaned = cleaned + 1
                    end)
                    error("live setup boom")
                end,
                onPullEnd = function()
                    pullEnds = pullEnds + 1
                end,
            })

            local ok, err = pcall(Encounter.FireStart, 5030, "Boss", 16, 20)
            assert.is_false(ok)
            assert.is_true(tostring(err):find("live setup boom", 1, true) ~= nil)
            assert.equals(1, cleaned)
            assert.equals(0, pullEnds)
            assert.is_false(handle:IsInEncounter())
            assert.is_false(handle:IsPullActive())
            assert.is_nil(handle:GetActivePull())
        end)

        it("disposes scope, clears active state, and propagates when onPullStart throws on test pull", function()
            local cleaned = 0
            local pullEnds = 0
            local handle = BossEncounter.New({ encounterID = 5031 })
            handle:Enable({
                onPullStart = function(pull)
                    assert.is_true(handle:IsTestPullActive())
                    pull.scope:Add(function()
                        cleaned = cleaned + 1
                    end)
                    error("test setup boom")
                end,
                onPullEnd = function()
                    pullEnds = pullEnds + 1
                end,
            })

            local ok, err = pcall(function()
                handle:StartTestPull({ rate = 2 })
            end)
            assert.is_false(ok)
            assert.is_true(tostring(err):find("test setup boom", 1, true) ~= nil)
            assert.equals(1, cleaned)
            assert.equals(0, pullEnds)
            assert.is_false(handle:IsTestPullActive())
            assert.is_false(handle:IsPullActive())
            assert.is_nil(handle:GetActivePull())
        end)

        it("attaches debugstack trace when WoW debugstack global is present", function()
            _G.debugstack = function(start)
                assert.equals(2, start)
                return "stubbed-wow-stack"
            end
            local handle = BossEncounter.New({ encounterID = 5032 })
            handle:Enable({
                onPullStart = function()
                    error("wow trace check")
                end,
            })

            local ok, err = pcall(Encounter.FireStart, 5032, "Boss", 16, 20)
            assert.is_false(ok)
            assert.is_true(tostring(err):find("wow trace check", 1, true) ~= nil)
            assert.is_true(tostring(err):find("stubbed-wow-stack", 1, true) ~= nil)
        end)
    end)
end)
