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

            local phases = EncounterPhases.GetPhases(id)
            assert.same({ "p1", "p2", "i2", "p3" }, phases)

            phases[1] = "mutated"
            assert.same({ "p1", "p2", "i2", "p3" }, EncounterPhases.GetPhases(id))
        end)

        it("falls back to single p1 phase for unregistered encounters", function()
            assert.is_false(EncounterPhases.HasRules(999999))
            assert.is_nil(EncounterPhases.GetPhases(999999))
            assert.equals("p1", EncounterPhases.GetInitialPhase(999999))

            local pull, phases, handle = StartPull(999999)
            assert.equals("table", type(pull))
            assert.equals("p1", phases:GetPhase())
            assert.is_false(EncounterTimeline.HasEventAddedListener())
            handle:StopTestPull()
            assert.is_nil(phases:GetPhase())
        end)

        it("validates Register arguments and rejects duplicate or non-canonical specs", function()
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
end)
