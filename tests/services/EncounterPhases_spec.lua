local Loader = require("helpers.loader")

describe("EncounterPhases", function()
    local ns, BossEncounter, EncounterCatalog, EncounterPhases, EncounterTimeline, Spell, Timer

    local function StartPull(encounterID, rate)
        local handle = BossEncounter.New({ encounterID = encounterID })
        local activePhases = nil
        handle:SetHandlers({
            onPullStart = function(pull)
                activePhases = EncounterPhases.Start(pull)
            end,
        })
        local pull = handle:StartTestPull({ rate = rate or 1 })
        return pull, activePhases, handle
    end

    before_each(function()
        ns = Loader.Load()
        BossEncounter = ns.BossEncounter
        EncounterCatalog = ns.EncounterCatalog
        EncounterPhases = ns.EncounterPhases
        EncounterTimeline = ns.Api.EncounterTimeline
        Spell = ns.Api.Spell
        Timer = ns.Api.Timer
    end)

    describe("NormalizePhaseId", function()
        it("normalizes case-insensitive phase and intermission tags to lowercase", function()
            assert.equals("p1", EncounterPhases.NormalizePhaseId("p1"))
            assert.equals("p2", EncounterPhases.NormalizePhaseId("P2"))
            assert.equals("i2", EncounterPhases.NormalizePhaseId("I2"))
            assert.equals("p10", EncounterPhases.NormalizePhaseId("P10"))
        end)

        it("rejects malformed or zero phase tags", function()
            assert.is_nil(EncounterPhases.NormalizePhaseId("p0"))
            assert.is_nil(EncounterPhases.NormalizePhaseId("i0"))
            assert.is_nil(EncounterPhases.NormalizePhaseId("x1"))
            assert.is_nil(EncounterPhases.NormalizePhaseId("p1 "))
            assert.is_nil(EncounterPhases.NormalizePhaseId(""))
            assert.is_nil(EncounterPhases.NormalizePhaseId(nil))
            assert.is_nil(EncounterPhases.NormalizePhaseId(1))
        end)
    end)

    describe("registry metadata and validation", function()
        it("reports registered encounter phases and returns a defensive copy", function()
            local id = EncounterCatalog.ID.COILED_ALTAR
            assert.is_true(EncounterPhases.HasRules(id))
            assert.equals("p1", EncounterPhases.GetInitialPhase(id))
            assert.is_true(EncounterPhases.HasPhase(id, "p2"))
            assert.is_true(EncounterPhases.HasPhase(id, "I2"))
            assert.is_false(EncounterPhases.HasPhase(id, "i1"))
            assert.is_false(EncounterPhases.HasPhase(id, "p4"))

            local phases = EncounterPhases.GetPhases(id)
            assert.same({ "p1", "p2", "i2", "p3" }, phases)

            phases[1] = "mutated"
            assert.same({ "p1", "p2", "i2", "p3" }, EncounterPhases.GetPhases(id))

            local infos = EncounterPhases.GetPhaseInfos(id)
            assert.equals(4, #infos)
            assert.equals("p1", infos[1].id)
            assert.is_true(type(infos[1].label) == "string" and infos[1].label ~= "")
            assert.is_nil(infos[1].description)
            assert.is_true(type(infos[2].description) == "string" and infos[2].description ~= "")
            infos[1].label = "mutated"
            assert.is_true(EncounterPhases.GetPhaseInfo(id, "p1").label ~= "mutated")
            assert.is_nil(EncounterPhases.GetPhaseInfo(id, "i1"))
        end)

        it("falls back to single p1 phase for unregistered encounters", function()
            assert.is_false(EncounterPhases.HasRules(999999))
            assert.is_nil(EncounterPhases.GetPhases(999999))
            assert.is_nil(EncounterPhases.GetPhaseInfos(999999))
            assert.is_nil(EncounterPhases.GetPhaseInfo(999999, "p1"))
            assert.is_true(EncounterPhases.HasPhase(999999, "p1"))
            assert.is_true(EncounterPhases.HasPhase(999999, "P1"))
            assert.is_false(EncounterPhases.HasPhase(999999, "p2"))
            assert.equals("p1", EncounterPhases.GetInitialPhase(999999))

            local pull, phases, handle = StartPull(999999)
            assert.equals("table", type(pull))
            assert.equals("p1", phases:GetPhase())
            assert.is_false(EncounterTimeline.HasEventAddedListener())
            handle:StopTestPull()
            assert.is_nil(phases:GetPhase())
        end)

        it("validates Register arguments and rejects duplicate, non-canonical, or bad phaseMeta specs", function()
            assert.is_false(pcall(EncounterPhases.Register, {
                encounterID = EncounterCatalog.ID.COILED_ALTAR,
                phases = { "p1" },
                attach = function() end,
            }))
            assert.is_false(pcall(EncounterPhases.Register, {
                encounterID = 99001,
                phases = { "P1", "P2" },
                attach = function() end,
            }))
            assert.is_false(pcall(EncounterPhases.Register, {
                encounterID = 99002,
                phases = { "p1", "p1" },
                attach = function() end,
            }))
            assert.is_false(pcall(EncounterPhases.Register, {
                encounterID = 99003,
                phases = { "p1" },
                phaseMeta = { p2 = { label = "Unknown" } },
                attach = function() end,
            }))
            assert.is_false(pcall(EncounterPhases.Register, {
                encounterID = 99004,
                phases = { "p1" },
                phaseMeta = { p1 = { label = "" } },
                attach = function() end,
            }))
        end)

        it("isolates closure state across independent pulls of the same encounter", function()
            local id = EncounterCatalog.ID.COILED_ALTAR
            local _, phasesA, handleA = StartPull(id)
            Timer.Advance(5)
            EncounterTimeline.FireEventAdded({
                id = 1,
                source = EncounterTimeline.EVENT_SOURCE_ENCOUNTER,
                duration = 70,
            })
            assert.equals("p2", phasesA:GetPhase())

            local _, phasesB, handleB = StartPull(id)
            assert.equals("p1", phasesB:GetPhase())
            assert.equals("p2", phasesA:GetPhase())

            handleA:StopTestPull()
            assert.is_nil(phasesA:GetPhase())
            assert.equals("p1", phasesB:GetPhase())
            handleB:StopTestPull()
        end)
    end)

    describe("Coiled Altar rules", function()
        local function EncounterEvent(id, overrides)
            local eventInfo = {
                id = id,
                source = EncounterTimeline.EVENT_SOURCE_ENCOUNTER,
                duration = 10,
                spellID = 12345,
            }
            if overrides then
                for key, value in pairs(overrides) do
                    eventInfo[key] = value
                end
            end
            return eventInfo
        end

        local function FireEncounterAdded(id, overrides)
            EncounterTimeline.FireEventAdded(EncounterEvent(id, overrides))
        end

        local function EnterP2()
            Timer.Advance(5)
            FireEncounterAdded(70, { duration = 70 })
        end

        local function EnterI2()
            EnterP2()
            EncounterTimeline.SetEventsForTests(nil)
            Spell.FireChannelStart("boss2")
        end

        local function StartCoiledAltar()
            return StartPull(EncounterCatalog.ID.COILED_ALTAR)
        end

        it("initializes p1 and subscribes to timeline and boss2 channel listeners", function()
            Timer.Advance(12)
            local startedAt = Timer.GetTime()
            local _, phases, handle = StartCoiledAltar()
            assert.equals("p1", phases:GetPhase())
            assert.equals(startedAt, phases:GetPhaseStartTime())
            Timer.Advance(3)
            assert.equals(3, phases:GetPhaseElapsed())
            assert.is_true(EncounterTimeline.HasEventAddedListener())
            assert.is_true(Spell.HasChannelStartListener("boss2"))
            handle:StopTestPull()
        end)

        it("does not enter p2 from a 70-second timeline event in the first 5 seconds", function()
            local _, phases, handle = StartCoiledAltar()
            local p1Start = phases:GetPhaseStartTime()
            Timer.Advance(4.9)
            FireEncounterAdded(1, { duration = 70 })
            assert.equals("p1", phases:GetPhase())
            assert.equals(p1Start, phases:GetPhaseStartTime())
            handle:StopTestPull()
        end)

        it("enters p2 from a qualifying 70-second event after 5 seconds", function()
            local _, phases, handle = StartCoiledAltar()
            Timer.Advance(5)
            local p2Start = Timer.GetTime()
            FireEncounterAdded(2, { duration = 70 })
            assert.equals("p2", phases:GetPhase())
            assert.equals(p2Start, phases:GetPhaseStartTime())
            Timer.Advance(2)
            assert.equals(2, phases:GetPhaseElapsed())
            handle:StopTestPull()
        end)

        it("ignores timeline events from non-Encounter sources", function()
            local _, phases, handle = StartCoiledAltar()
            Timer.Advance(5)
            local p1Start = phases:GetPhaseStartTime()
            FireEncounterAdded(3, {
                duration = 70,
                source = EncounterTimeline.EVENT_SOURCE_ENCOUNTER + 1,
            })
            assert.equals("p1", phases:GetPhase())
            assert.equals(p1Start, phases:GetPhaseStartTime())

            EnterI2()
            for id = 4, 7 do
                FireEncounterAdded(id, { source = EncounterTimeline.EVENT_SOURCE_ENCOUNTER + 1 })
            end
            assert.equals("i2", phases:GetPhase())
            handle:StopTestPull()
        end)

        it("enters i2 on boss2 channel start only when no Encounter timeline is Active", function()
            local _, phases, handle = StartCoiledAltar()
            EnterP2()
            local p2Start = phases:GetPhaseStartTime()
            local active = EncounterEvent(8)
            EncounterTimeline.SetEventsForTests({ active })
            EncounterTimeline.SetEventStateForTests(active.id, EncounterTimeline.EVENT_STATE_ACTIVE)
            Spell.FireChannelStart("boss1")
            Spell.FireChannelStart("boss2")
            assert.equals("p2", phases:GetPhase())
            assert.equals(p2Start, phases:GetPhaseStartTime())

            EncounterTimeline.SetEventsForTests(nil)
            Spell.FireChannelStart("boss2")
            assert.equals("i2", phases:GetPhase())
            handle:StopTestPull()
        end)

        it("does not let inactive timeline states block p2 to i2", function()
            local _, phases, handle = StartCoiledAltar()
            EnterP2()
            local inactiveEncounter = EncounterEvent(9)
            local activeOther = EncounterEvent(10, { source = EncounterTimeline.EVENT_SOURCE_ENCOUNTER + 1 })
            EncounterTimeline.SetEventsForTests({ inactiveEncounter, activeOther })
            EncounterTimeline.SetEventStateForTests(inactiveEncounter.id, EncounterTimeline.EVENT_STATE_ACTIVE + 1)
            EncounterTimeline.SetEventStateForTests(activeOther.id, EncounterTimeline.EVENT_STATE_ACTIVE)
            local i2Start = Timer.GetTime()
            Spell.FireChannelStart("boss2")
            assert.equals("i2", phases:GetPhase())
            assert.equals(i2Start, phases:GetPhaseStartTime())
            handle:StopTestPull()
        end)

        it("notifies OnChanged with the p3 start timestamp used by GetPhaseStartTime", function()
            local _, phases, handle = StartCoiledAltar()
            EnterI2()
            local seen = {}
            local stop = phases:OnChanged(function(current, previousPhase)
                seen[#seen + 1] = {
                    phase = current.phase,
                    at = current.startTime,
                    previousPhase = previousPhase,
                }
            end)
            FireEncounterAdded(11)
            Timer.Advance(0.003)
            FireEncounterAdded(12)
            Timer.Advance(0.003)
            FireEncounterAdded(13)
            Timer.Advance(0.003)
            FireEncounterAdded(14)
            stop()
            assert.equals(1, #seen)
            assert.equals("p3", seen[1].phase)
            assert.equals("i2", seen[1].previousPhase)
            assert.equals(phases:GetPhaseStartTime(), seen[1].at)
            handle:StopTestPull()
        end)

        it("enters p3 when four Encounter-sourced events arrive within 10ms", function()
            local _, phases, handle = StartCoiledAltar()
            EnterI2()
            FireEncounterAdded(11)
            Timer.Advance(0.003)
            FireEncounterAdded(12, { spellID = 12345 })
            Timer.Advance(0.003)
            FireEncounterAdded(13, { spellID = 12345 })
            Timer.Advance(0.003)
            local p3Start = Timer.GetTime()
            FireEncounterAdded(14, { spellID = 12345 })
            assert.equals("p3", phases:GetPhase())
            assert.equals(p3Start, phases:GetPhaseStartTime())
            Timer.Advance(1)
            assert.equals(1, phases:GetPhaseElapsed())
            handle:StopTestPull()
        end)

        it("does not enter p3 from three eligible events", function()
            local _, phases, handle = StartCoiledAltar()
            EnterI2()
            local i2Start = phases:GetPhaseStartTime()
            FireEncounterAdded(15)
            FireEncounterAdded(16)
            FireEncounterAdded(17)
            assert.equals("i2", phases:GetPhase())
            assert.equals(i2Start, phases:GetPhaseStartTime())
            handle:StopTestPull()
        end)

        it("does not accumulate events more than 10ms after the batch start", function()
            local _, phases, handle = StartCoiledAltar()
            EnterI2()
            FireEncounterAdded(18)
            Timer.Advance(0.005)
            FireEncounterAdded(19)
            Timer.Advance(0.006)
            FireEncounterAdded(20)
            FireEncounterAdded(21)
            FireEncounterAdded(22)
            assert.equals("i2", phases:GetPhase())
            handle:StopTestPull()
        end)

        it("starts a new batch after the 10ms window expires", function()
            local _, phases, handle = StartCoiledAltar()
            EnterI2()
            FireEncounterAdded(23)
            FireEncounterAdded(24)
            FireEncounterAdded(25)
            Timer.Advance(0.011)
            FireEncounterAdded(26)
            Timer.Advance(0.002)
            FireEncounterAdded(27)
            FireEncounterAdded(28)
            local p3Start = Timer.GetTime()
            FireEncounterAdded(29)
            assert.equals("p3", phases:GetPhase())
            assert.equals(p3Start, phases:GetPhaseStartTime())
            handle:StopTestPull()
        end)

        it("clears all phase state and unsubscribes listeners when the pull ends", function()
            local _, phases, handle = StartCoiledAltar()
            EnterI2()
            handle:StopTestPull()
            assert.is_nil(phases:GetPhase())
            assert.is_nil(phases:GetPhaseStartTime())
            assert.is_nil(phases:GetPhaseElapsed())
            assert.is_false(EncounterTimeline.HasEventAddedListener())
            assert.is_false(Spell.HasChannelStartListener("boss2"))

            FireEncounterAdded(30, { duration = 70 })
            Spell.FireChannelStart("boss2")
            assert.is_nil(phases:GetPhase())

            local startedAt = Timer.GetTime()
            local _, phases2, handle2 = StartCoiledAltar()
            assert.equals("p1", phases2:GetPhase())
            assert.equals(startedAt, phases2:GetPhaseStartTime())
            handle2:StopTestPull()
            assert.is_nil(phases2:GetPhase())
            assert.is_false(EncounterTimeline.HasEventAddedListener())
        end)

        it("ignores duplicate and out-of-order transitions", function()
            local _, phases, handle = StartCoiledAltar()
            local p1Start = phases:GetPhaseStartTime()
            Spell.FireChannelStart("boss2")
            FireEncounterAdded(31)
            FireEncounterAdded(32)
            FireEncounterAdded(33)
            FireEncounterAdded(34)
            assert.equals("p1", phases:GetPhase())
            assert.equals(p1Start, phases:GetPhaseStartTime())

            EnterP2()
            local p2Start = phases:GetPhaseStartTime()
            Timer.Advance(5)
            FireEncounterAdded(35, { duration = 70 })
            assert.equals("p2", phases:GetPhase())
            assert.equals(p2Start, phases:GetPhaseStartTime())

            Spell.FireChannelStart("boss2")
            local i2Start = phases:GetPhaseStartTime()
            Spell.FireChannelStart("boss2")
            FireEncounterAdded(36, { duration = 70 })
            assert.equals("i2", phases:GetPhase())
            assert.equals(i2Start, phases:GetPhaseStartTime())

            FireEncounterAdded(37)
            FireEncounterAdded(38)
            FireEncounterAdded(39)
            FireEncounterAdded(40)
            local p3Start = phases:GetPhaseStartTime()
            FireEncounterAdded(41, { duration = 70 })
            Spell.FireChannelStart("boss2")
            FireEncounterAdded(42)
            FireEncounterAdded(43)
            FireEncounterAdded(44)
            FireEncounterAdded(45)
            assert.equals("p3", phases:GetPhase())
            assert.equals(p3Start, phases:GetPhaseStartTime())
            handle:StopTestPull()
        end)
    end)

    describe("Nek'zali the Soulcoiler rules", function()
        local function FireEncounterAdded(id, duration, source)
            EncounterTimeline.FireEventAdded({
                id = id,
                source = source ~= nil and source or EncounterTimeline.EVENT_SOURCE_ENCOUNTER,
                duration = duration,
            })
        end

        local function StartNekzali()
            return StartPull(EncounterCatalog.ID.NEKZALI_THE_SOULCOILER)
        end

        local function EnterI1()
            Spell.FireCastStart("boss1")
            Timer.Advance(1.5)
            Spell.FireCastStop("boss1")
        end

        local function EnterI2()
            EnterI1()
            Timer.Advance(25)
            EncounterTimeline.SetEventsForTests(nil)
            Spell.FireCastStart("boss2")
        end

        it("registers canonical phases p1 -> i1 -> i2 -> p2", function()
            local id = EncounterCatalog.ID.NEKZALI_THE_SOULCOILER
            assert.same({ "p1", "i1", "i2", "p2" }, EncounterPhases.GetPhases(id))
            local i2Info = EncounterPhases.GetPhaseInfo(id, "i2")
            assert.is_true(type(i2Info.label) == "string" and i2Info.label ~= "")
            assert.is_true(type(i2Info.description) == "string" and i2Info.description ~= "")
        end)

        it("enters i1 when boss1 completes a 1.5s (+/- 0.2s) cast", function()
            local _, phases, handle = StartNekzali()
            assert.equals("p1", phases:GetPhase())

            Spell.FireCastStart("boss1")
            Timer.Advance(1.5)
            local i1Start = Timer.GetTime()
            Spell.FireCastStop("boss1")

            assert.equals("i1", phases:GetPhase())
            assert.equals(i1Start, phases:GetPhaseStartTime())
            handle:StopTestPull()
        end)

        it("ignores non-boss1 casts, out-of-tolerance casts, and interrupted casts", function()
            local _, phases, handle = StartNekzali()
            local p1Start = phases:GetPhaseStartTime()

            -- Non-boss1 unit
            Spell.FireCastStart("boss2")
            Timer.Advance(1.5)
            Spell.FireCastStop("boss2")
            assert.equals("p1", phases:GetPhase())

            -- Too short (1.2s)
            Spell.FireCastStart("boss1")
            Timer.Advance(1.2)
            Spell.FireCastStop("boss1")
            assert.equals("p1", phases:GetPhase())

            -- Too long (1.8s)
            Spell.FireCastStart("boss1")
            Timer.Advance(1.8)
            Spell.FireCastStop("boss1")
            assert.equals("p1", phases:GetPhase())

            -- Interrupted at 1.5s
            Spell.FireCastStart("boss1")
            Timer.Advance(1.5)
            Spell.FireCastInterrupted("boss1")
            Spell.FireCastStop("boss1")
            assert.equals("p1", phases:GetPhase())
            assert.equals(p1Start, phases:GetPhaseStartTime())

            -- Boundary within tolerance (1.35s) still enters i1
            Spell.FireCastStart("boss1")
            Timer.Advance(1.35)
            local i1Start = Timer.GetTime()
            Spell.FireCastStop("boss1")
            assert.equals("i1", phases:GetPhase())
            assert.equals(i1Start, phases:GetPhaseStartTime())
            handle:StopTestPull()
        end)

        it("enters i2 on boss2 cast start only after 25s in i1 with no active Encounter timeline events", function()
            local _, phases, handle = StartNekzali()
            Timer.Advance(30)
            EncounterTimeline.SetEventsForTests(nil)
            Spell.FireCastStart("boss2")
            assert.equals("p1", phases:GetPhase())

            EnterI1()
            local i1Start = phases:GetPhaseStartTime()

            -- Too early in i1 (24.9s < 25s)
            Timer.Advance(24.9)
            Spell.FireCastStart("boss2")
            assert.equals("i1", phases:GetPhase())
            assert.equals(i1Start, phases:GetPhaseStartTime())

            -- Past 25s, but an active Encounter timeline event blocks transition
            Timer.Advance(0.1)
            local activeEncounter = {
                id = 101,
                source = EncounterTimeline.EVENT_SOURCE_ENCOUNTER,
                duration = 10,
            }
            EncounterTimeline.SetEventsForTests({ activeEncounter })
            EncounterTimeline.SetEventStateForTests(activeEncounter.id, EncounterTimeline.EVENT_STATE_ACTIVE)
            Spell.FireCastStart("boss2")
            assert.equals("i1", phases:GetPhase())

            -- Inactive Encounter events and active non-Encounter events do not block i2
            local inactiveEncounter = {
                id = 102,
                source = EncounterTimeline.EVENT_SOURCE_ENCOUNTER,
                duration = 10,
            }
            local activeOther = {
                id = 103,
                source = EncounterTimeline.EVENT_SOURCE_ENCOUNTER + 1,
                duration = 10,
            }
            EncounterTimeline.SetEventsForTests({ inactiveEncounter, activeOther })
            EncounterTimeline.SetEventStateForTests(inactiveEncounter.id, EncounterTimeline.EVENT_STATE_ACTIVE + 1)
            EncounterTimeline.SetEventStateForTests(activeOther.id, EncounterTimeline.EVENT_STATE_ACTIVE)

            -- Non-boss2 cast does not trigger i2
            Spell.FireCastStart("boss1")
            Spell.FireCastStart("boss3")
            assert.equals("i1", phases:GetPhase())

            local i2Start = Timer.GetTime()
            Spell.FireCastStart("boss2")
            assert.equals("i2", phases:GetPhase())
            assert.equals(i2Start, phases:GetPhaseStartTime())

            -- Subsequent boss2 casts in i2 do not re-enter i2
            Timer.Advance(2)
            Spell.FireCastStart("boss2")
            assert.equals("i2", phases:GetPhase())
            assert.equals(i2Start, phases:GetPhaseStartTime())
            handle:StopTestPull()
        end)

        it("enters p2 from i2 when a P2 opening timeline event arrives (8s, 20s, or ~49.5s)", function()
            local durations = { 8, 20, 49.499 }
            for index, duration in ipairs(durations) do
                local _, phases, handle = StartNekzali()
                EnterI2()
                assert.equals("i2", phases:GetPhase())

                -- Intermission durations (11s, 25s, 30s) do not trigger p2
                FireEncounterAdded(index * 10 + 1, 11)
                FireEncounterAdded(index * 10 + 2, 25)
                FireEncounterAdded(index * 10 + 3, 30)
                assert.equals("i2", phases:GetPhase())

                -- Non-encounter source does not trigger p2
                FireEncounterAdded(index * 10 + 4, duration, EncounterTimeline.EVENT_SOURCE_ENCOUNTER + 1)
                assert.equals("i2", phases:GetPhase())

                Timer.Advance(1)
                local p2Start = Timer.GetTime()
                FireEncounterAdded(index * 10 + 5, duration)
                assert.equals("p2", phases:GetPhase())
                assert.equals(p2Start, phases:GetPhaseStartTime())

                -- Subsequent P2 opening events do not re-enter p2
                Timer.Advance(0.5)
                FireEncounterAdded(index * 10 + 6, 20)
                assert.equals("p2", phases:GetPhase())
                assert.equals(p2Start, phases:GetPhaseStartTime())
                handle:StopTestPull()
            end
        end)

        it("still allows entering p2 directly from i1 if i2 was skipped", function()
            local _, phases, handle = StartNekzali()
            EnterI1()
            assert.equals("i1", phases:GetPhase())
            Timer.Advance(1)
            local p2Start = Timer.GetTime()
            FireEncounterAdded(1, 8)
            assert.equals("p2", phases:GetPhase())
            assert.equals(p2Start, phases:GetPhaseStartTime())
            handle:StopTestPull()
        end)

        it("does not jump directly from p1 to p2 and cleans up listeners on pull end", function()
            local _, phases, handle = StartNekzali()
            FireEncounterAdded(1, 8)
            FireEncounterAdded(2, 20)
            FireEncounterAdded(3, 49.5)
            assert.equals("p1", phases:GetPhase())

            handle:StopTestPull()
            assert.is_nil(phases:GetPhase())
            assert.is_false(Spell.HasCastStartListener())
            assert.is_false(Spell.HasCastInterruptedListener())
            assert.is_false(Spell.HasCastStopListener())
            assert.is_false(EncounterTimeline.HasEventAddedListener())
        end)
    end)

    describe("The Lost Explorers rules", function()
        local nextEventID = 0

        local function FireActiveBatch(durations, source)
            local eventIDs = {}
            for index = 1, #durations do
                nextEventID = nextEventID + 1
                local id = nextEventID
                eventIDs[index] = id
                EncounterTimeline.SetEventStateForTests(id, EncounterTimeline.EVENT_STATE_ACTIVE)
                EncounterTimeline.FireEventAdded({
                    id = id,
                    source = source ~= nil and source or EncounterTimeline.EVENT_SOURCE_ENCOUNTER,
                    duration = durations[index],
                })
            end
            return eventIDs
        end

        local function StartLostExplorers()
            nextEventID = 0
            return StartPull(EncounterCatalog.ID.THE_LOST_EXPLORERS)
        end

        it("registers canonical phases p1..p4 and starts in p1", function()
            local id = EncounterCatalog.ID.THE_LOST_EXPLORERS
            assert.is_true(EncounterPhases.HasRules(id))
            assert.same({ "p1", "p2", "p3", "p4" }, EncounterPhases.GetPhases(id))

            local _, phases, handle = StartLostExplorers()
            assert.equals("p1", phases:GetPhase())
            assert.is_true(EncounterTimeline.HasEventAddedListener())
            assert.is_false(Spell.HasChannelStartListener("boss2"))
            assert.is_false(Spell.HasChannelStopListener("boss2"))
            handle:StopTestPull()
        end)

        it("transitions through p1 -> pi -> pj -> pk and keeps trailing regular phases merged", function()
            local _, phases, handle = StartLostExplorers()
            local transitions = {}
            phases:OnChanged(function(current, previousPhase)
                transitions[#transitions + 1] = {
                    from = previousPhase,
                    to = current.phase,
                    at = current.startTime,
                }
            end)

            -- p1 -> p3 (First Mate empowered: batch contains 11s marker)
            Timer.Advance(60)
            local p3At = Timer.GetTime()
            FireActiveBatch({ 3, 11, 20, 30 })
            Timer.Advance(0)
            assert.equals("p3", phases:GetPhase())
            assert.equals(p3At, phases:GetPhaseStartTime())

            -- Trailing regular-phase batch (60s marker, even with 16s Shell Spin) stays in p3
            Timer.Advance(40)
            FireActiveBatch({ 5, 10, 16, 20, 30, 60 })
            Timer.Advance(0)
            assert.equals("p3", phases:GetPhase())
            assert.equals(p3At, phases:GetPhaseStartTime())

            -- p3 -> p2 (Trader empowered: batch contains 27s marker)
            Timer.Advance(60)
            local p2At = Timer.GetTime()
            FireActiveBatch({ 3, 7, 13, 27, 30 })
            Timer.Advance(0)
            assert.equals("p2", phases:GetPhase())
            assert.equals(p2At, phases:GetPhaseStartTime())

            -- Trailing regular-phase batch stays in p2
            Timer.Advance(40)
            FireActiveBatch({ 5, 10, 16, 20, 30, 60 })
            Timer.Advance(0)
            assert.equals("p2", phases:GetPhase())
            assert.equals(p2At, phases:GetPhaseStartTime())

            -- p2 -> p4 (Scrollsage empowered: batch contains 16s marker without 60s)
            Timer.Advance(60)
            local p4At = Timer.GetTime()
            FireActiveBatch({ 7, 8, 16, 21, 30 })
            Timer.Advance(0)
            assert.equals("p4", phases:GetPhase())
            assert.equals(p4At, phases:GetPhaseStartTime())

            -- Trailing regular-phase batch and already-visited empowered batches are ignored
            Timer.Advance(40)
            FireActiveBatch({ 5, 10, 16, 20, 30, 60 })
            Timer.Advance(0)
            FireActiveBatch({ 3, 7, 13, 27, 30 })
            Timer.Advance(0)
            assert.equals("p4", phases:GetPhase())
            assert.equals(p4At, phases:GetPhaseStartTime())

            assert.same({
                { from = "p1", to = "p3", at = p3At },
                { from = "p3", to = "p2", at = p2At },
                { from = "p2", to = "p4", at = p4At },
            }, transitions)
            handle:StopTestPull()
        end)

        it("ignores incomplete batches, non-encounter sources, and canceled events", function()
            local _, phases, handle = StartLostExplorers()

            -- Fewer than 3 active events does not trigger a transition
            FireActiveBatch({ 3, 27 })
            Timer.Advance(0)
            assert.equals("p1", phases:GetPhase())

            -- Non-encounter source does not trigger a transition
            FireActiveBatch({ 3, 13, 27 }, EncounterTimeline.EVENT_SOURCE_ENCOUNTER + 1)
            Timer.Advance(0)
            assert.equals("p1", phases:GetPhase())

            -- Event canceled before the deferred batch runs is excluded from the active count
            local ids = FireActiveBatch({ 3, 13, 27 })
            EncounterTimeline.SetEventStateForTests(ids[3], EncounterTimeline.EVENT_STATE_ACTIVE + 1)
            Timer.Advance(0)
            assert.equals("p1", phases:GetPhase())

            -- Valid batch transitions to p2
            FireActiveBatch({ 3, 13, 27 })
            Timer.Advance(0)
            assert.equals("p2", phases:GetPhase())
            handle:StopTestPull()
        end)

        it("cleans up listeners and pending batch timers when the pull ends", function()
            local _, phases, handle = StartLostExplorers()
            FireActiveBatch({ 3, 13, 27 })
            handle:StopTestPull()

            -- Deferred batch callback must not fire after pull disposal
            Timer.Advance(0)
            assert.is_nil(phases:GetPhase())
            assert.is_false(EncounterTimeline.HasEventAddedListener())
        end)
    end)

    describe("Entombed Sentinels rules", function()
        local nextEventID = 0

        local function FireEvent(duration, source)
            nextEventID = nextEventID + 1
            EncounterTimeline.FireEventAdded({
                id = nextEventID,
                source = source ~= nil and source or EncounterTimeline.EVENT_SOURCE_ENCOUNTER,
                duration = duration,
            })
        end

        local function FireBatch(count, duration, source)
            for _ = 1, count do
                FireEvent(duration ~= nil and duration or 10, source)
            end
        end

        local function StartEntombedSentinels()
            nextEventID = 0
            return StartPull(EncounterCatalog.ID.ENTOMBED_SENTINELS)
        end

        it("registers canonical phases p1..p6 with metadata and starts in p1", function()
            local id = EncounterCatalog.ID.ENTOMBED_SENTINELS
            assert.is_true(EncounterPhases.HasRules(id))
            assert.same({ "p1", "p2", "p3", "p4", "p5", "p6" }, EncounterPhases.GetPhases(id))

            local infos = EncounterPhases.GetPhaseInfos(id)
            assert.equals(6, #infos)
            assert.is_true(type(infos[1].label) == "string" and infos[1].label ~= "")
            assert.is_nil(infos[1].description)
            for index = 2, 6 do
                assert.is_true(type(infos[index].label) == "string" and infos[index].label ~= "")
                assert.is_true(type(infos[index].description) == "string" and infos[index].description ~= "")
            end

            local _, phases, handle = StartEntombedSentinels()
            assert.equals("p1", phases:GetPhase())
            assert.is_true(EncounterTimeline.HasEventAddedListener())
            handle:StopTestPull()
        end)

        it("advances strictly from p1 through p6 on qualifying same-frame batches and stops at p6", function()
            local _, phases, handle = StartEntombedSentinels()
            local transitions = {}
            phases:OnChanged(function(current, previousPhase)
                transitions[#transitions + 1] = {
                    from = previousPhase,
                    to = current.phase,
                    at = current.startTime,
                }
            end)

            local expected = { "p2", "p3", "p4", "p5", "p6" }
            local expectedTransitions = {}
            local previous = "p1"
            for _, target in ipairs(expected) do
                Timer.Advance(5)
                local at = Timer.GetTime()
                FireBatch(8, 5)
                assert.equals(target, phases:GetPhase())
                assert.equals(at, phases:GetPhaseStartTime())
                expectedTransitions[#expectedTransitions + 1] = {
                    from = previous,
                    to = target,
                    at = at,
                }
                previous = target
            end

            -- Further qualifying batches in p6 do not advance past p6
            local p6Start = phases:GetPhaseStartTime()
            Timer.Advance(10)
            FireBatch(8, 10)
            assert.equals("p6", phases:GetPhase())
            assert.equals(p6Start, phases:GetPhaseStartTime())
            assert.same(expectedTransitions, transitions)
            handle:StopTestPull()
        end)

        it("enforces same-frame batch size, minimum duration, Encounter source, and minimum phase elapsed", function()
            local _, phases, handle = StartEntombedSentinels()
            local p1Start = phases:GetPhaseStartTime()

            -- Too early in phase (4.9s < 5s)
            Timer.Advance(4.9)
            FireBatch(8, 10)
            assert.equals("p1", phases:GetPhase())

            -- Reach 5s elapsed
            Timer.Advance(0.1)

            -- Fewer than 8 qualifying events in one frame (7 valid + 1 too short + 1 non-Encounter)
            FireBatch(7, 5)
            FireEvent(4.9)
            FireEvent(10, EncounterTimeline.EVENT_SOURCE_ENCOUNTER + 1)
            assert.equals("p1", phases:GetPhase())

            -- Next frame starts a fresh count; 1 more event does not combine with previous frame
            Timer.Advance(0.016)
            FireEvent(10)
            assert.equals("p1", phases:GetPhase())
            assert.equals(p1Start, phases:GetPhaseStartTime())

            -- 16 qualifying events in a single frame advance only once (p1 -> p2), since p2 elapsed is 0
            Timer.Advance(0.016)
            local p2Start = Timer.GetTime()
            FireBatch(16, 5)
            assert.equals("p2", phases:GetPhase())
            assert.equals(p2Start, phases:GetPhaseStartTime())

            -- Qualifying batch after < 5s in p2 is ignored
            Timer.Advance(4.9)
            FireBatch(8, 10)
            assert.equals("p2", phases:GetPhase())
            assert.equals(p2Start, phases:GetPhaseStartTime())

            -- Qualifying batch at >= 5s in p2 (with interleaved short/non-Encounter events) advances to p3
            Timer.Advance(0.1)
            local p3Start = Timer.GetTime()
            FireBatch(4, 10)
            FireEvent(3)
            FireEvent(10, EncounterTimeline.EVENT_SOURCE_ENCOUNTER + 1)
            FireBatch(4, 5)
            assert.equals("p3", phases:GetPhase())
            assert.equals(p3Start, phases:GetPhaseStartTime())
            handle:StopTestPull()
        end)

        it("cleans up timeline listener when the pull ends", function()
            local _, phases, handle = StartEntombedSentinels()
            handle:StopTestPull()
            assert.is_nil(phases:GetPhase())
            assert.is_false(EncounterTimeline.HasEventAddedListener())

            Timer.Advance(5)
            FireBatch(8, 10)
            assert.is_nil(phases:GetPhase())
        end)
    end)
end)
