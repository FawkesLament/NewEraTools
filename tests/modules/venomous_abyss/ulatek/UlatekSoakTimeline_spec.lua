local Loader = require("helpers.loader")

describe("Ulatek P2.5 soak timeline", function()
    local ns, Module, Timeline, SoakTimeline

    before_each(function()
        ns = Loader.Load()
        ns.Modules.Start(ns.Database.Load(nil))
        Module = ns.Modules.Get("Ulatek")
        local internals = ns.Modules.Internals("Ulatek")
        Timeline = internals.Timeline
        SoakTimeline = internals.SoakTimeline
    end)

    it("places the 8 hits on the real pull timing starting 5s before Hit 1", function()
        local raw = Timeline.P25_SOAK_HITS
        assert.equals(8, SoakTimeline.HIT_COUNT)
        assert.equals(5, SoakTimeline.LEAD_SECONDS)
        assert.equals(raw[1] - 5, SoakTimeline.START_AT)
        assert.is_true(math.abs((raw[8] - (raw[1] - 5)) - SoakTimeline.DURATION) < 1e-6)
        assert.equals(5, SoakTimeline.HIT_AT[1])
        assert.equals(SoakTimeline.DURATION, SoakTimeline.HIT_AT[8])
        assert.equals(1, SoakTimeline.HitFraction(8))
        for index = 2, SoakTimeline.HIT_COUNT do
            assert.is_true(SoakTimeline.HitFraction(index) > SoakTimeline.HitFraction(index - 1))
        end
    end)

    it("tracks progress, active hit, completed nodes, flash, and looping preview", function()
        local atStart = SoakTimeline.StateAt(0)
        assert.equals(0, atStart.progress)
        assert.equals(1, atStart.activeHit)
        assert.equals("active", atStart.nodes[1].status)
        assert.equals("pending", atStart.nodes[2].status)
        assert.is_false(atStart.nodes[1].flashing)

        local hit1 = SoakTimeline.HIT_AT[1]
        local afterHit1 = SoakTimeline.StateAt(hit1)
        assert.equals(2, afterHit1.activeHit)
        assert.equals("completed", afterHit1.nodes[1].status)
        assert.equals("active", afterHit1.nodes[2].status)
        assert.is_true(afterHit1.nodes[1].flashing)

        local afterFlash = SoakTimeline.StateAt(hit1 + SoakTimeline.FLASH)
        assert.is_false(afterFlash.nodes[1].flashing)

        local afterHit8 = SoakTimeline.StateAt(SoakTimeline.DURATION)
        assert.equals(1, afterHit8.progress)
        assert.is_nil(afterHit8.activeHit)
        assert.equals("completed", afterHit8.nodes[8].status)
        assert.is_true(afterHit8.nodes[8].flashing)

        local holding = SoakTimeline.StateAt(SoakTimeline.DURATION + 0.4)
        assert.equals(1, holding.progress)
        assert.is_nil(holding.activeHit)
        assert.is_false(holding.nodes[8].flashing)

        local restarted = SoakTimeline.StateAt(SoakTimeline.LOOP)
        assert.equals(0, restarted.progress)
        assert.equals(1, restarted.activeHit)
        assert.equals("active", restarted.nodes[1].status)
    end)

    it("does not loop a live sequence after Hit 8", function()
        local afterHit8 = SoakTimeline.SequenceState(SoakTimeline.DURATION + 2)
        assert.equals(1, afterHit8.progress)
        assert.is_nil(afterHit8.activeHit)
        assert.equals("completed", afterHit8.nodes[8].status)
    end)

    it("marks assigned hits per group and corner, and leaves nodes unassigned without a corner", function()
        assert.is_nil(SoakTimeline.AssignedHitsForGroup(Module.P25_SOAK_A, nil))
        assert.same({ [1] = true, [4] = true, [6] = true }, SoakTimeline.AssignedHitsForGroup(Module.P25_SOAK_A, 4))
        assert.same({ [1] = true, [4] = true, [7] = true }, SoakTimeline.AssignedHitsForGroup(Module.P25_SOAK_A, 5))
        assert.same({ [2] = true, [5] = true, [8] = true }, SoakTimeline.AssignedHitsForGroup(Module.P25_SOAK_A, 7))
        assert.same({ [3] = true, [7] = true }, SoakTimeline.PreviewAssignedHits(Module.P25_SOAK_C))

        local unassigned = SoakTimeline.SequenceState(0, nil)
        for index = 1, SoakTimeline.HIT_COUNT do
            assert.is_false(unassigned.nodes[index].assigned)
        end

        local assignedC = SoakTimeline.SequenceState(0, SoakTimeline.PreviewAssignedHits(Module.P25_SOAK_C))
        for index = 1, SoakTimeline.HIT_COUNT do
            assert.equals(index == 3 or index == 7, assignedC.nodes[index].assigned)
        end
    end)

    it("persists a moved timeline anchor and replaces invalid saved positions with the default", function()
        assert.same(Module.DefaultSoakTimelinePosition(), Module:GetSoakTimelinePosition())
        local position = { point = "TOP", relativePoint = "TOP", x = 12, y = -30 }
        Module:SetSoakTimelinePosition(position)
        assert.same(position, Module:GetSoakTimelinePosition())

        local reloaded = Loader.Load()
        reloaded.Modules.Start(reloaded.Database.Load({
            modules = {
                Ulatek = { p25SoakTimelinePosition = position },
            },
        }))
        assert.same(position, reloaded.Modules.Get("Ulatek"):GetSoakTimelinePosition())

        local invalid = Loader.Load()
        invalid.Modules.Start(invalid.Database.Load({
            modules = {
                Ulatek = {
                    p25SoakTimelinePosition = { point = "CENTER", relativePoint = "CENTER", x = "bad", y = 0 },
                },
            },
        }))
        local invalidModule = invalid.Modules.Get("Ulatek")
        assert.same(invalidModule.DefaultSoakTimelinePosition(), invalidModule:GetSoakTimelinePosition())
    end)

    describe("during a Mythic pull", function()
        local Chat, Encounter, Instance, Timer
        local starts, assignedUpdates, stops

        local function AdvanceTo(wallTime)
            local delta = wallTime - Timer.GetTime()
            if delta > 0 then
                Timer.Advance(delta)
            end
        end

        before_each(function()
            Chat = ns.Api.Chat
            Encounter = ns.Api.Encounter
            Instance = ns.Api.Instance
            Timer = ns.Api.Timer
            starts = {}
            assignedUpdates = {}
            stops = 0
            ns.Modules.Internals("Ulatek").BindSoakTimeline({
                Start = function(beginAt, rate, assignedHits)
                    starts[#starts + 1] = { beginAt = beginAt, rate = rate, assignedHits = assignedHits }
                end,
                SetAssignedHits = function(assignedHits)
                    assignedUpdates[#assignedUpdates + 1] = assignedHits
                end,
                Stop = function()
                    stops = stops + 1
                end,
            })
            Module:ListenForEncounter()
            Module:SetP25SoakReminderEnabled(true)
            Module:SetP25SoakGroup(Module.P25_SOAK_A)
        end)

        it("starts 5s before Hit 1 with no highlights if unsignaled, updates on signal, and stops at Hit 8", function()
            Encounter.FireStart(Module.ENCOUNTER_ID, "Ulatek", Instance.DIFFICULTY_MYTHIC_RAID, 20)
            local pullStart = Timer.GetTime()

            AdvanceTo(pullStart + SoakTimeline.START_AT - 0.01)
            assert.equals(0, #starts)
            Timer.Advance(0.01)
            assert.equals(1, #starts)
            assert.equals(pullStart + SoakTimeline.START_AT, starts[1].beginAt)
            assert.equals(1, starts[1].rate)
            assert.is_nil(starts[1].assignedHits)

            -- Commander signals after timeline is already visible.
            Timer.Advance(1)
            Chat.FireRaidWarning(".")
            assert.equals(1, #assignedUpdates)
            assert.same({ [1] = true, [4] = true, [7] = true }, assignedUpdates[1])

            AdvanceTo(pullStart + Timeline.P25_SOAK_HITS[8] - 0.01)
            assert.equals(0, stops)
            Timer.Advance(0.01)
            assert.equals(1, stops)
        end)

        it("starts already highlighted when the commander signaled before 331.3s", function()
            Encounter.FireStart(Module.ENCOUNTER_ID, "Ulatek", Instance.DIFFICULTY_MYTHIC_RAID, 20)
            local pullStart = Timer.GetTime()
            local markersWindow = Timeline.GetMarkersPadWindow(Instance.DIFFICULTY_MYTHIC_RAID)

            AdvanceTo(pullStart + markersWindow.openAt)
            Chat.FireYell(".")
            AdvanceTo(pullStart + SoakTimeline.START_AT)
            assert.equals(1, #starts)
            assert.same({ [1] = true, [4] = true, [6] = true }, starts[1].assignedHits)
        end)

        it("stays hidden when P2.5 soak is unchecked and stops when unchecked mid-sequence", function()
            Module:SetP25SoakReminderEnabled(false)
            Encounter.FireStart(Module.ENCOUNTER_ID, "Ulatek", Instance.DIFFICULTY_MYTHIC_RAID, 20)
            Timer.Advance(Timeline.P25_SOAK_HITS[8])
            assert.equals(0, #starts)
            Encounter.FireEnd(Module.ENCOUNTER_ID, "Ulatek", Instance.DIFFICULTY_MYTHIC_RAID, 20, 0)

            Module:SetP25SoakReminderEnabled(true)
            stops = 0
            Encounter.FireStart(Module.ENCOUNTER_ID, "Ulatek", Instance.DIFFICULTY_MYTHIC_RAID, 20)
            Timer.Advance(SoakTimeline.START_AT)
            assert.equals(1, #starts)
            Module:SetP25SoakReminderEnabled(false)
            assert.equals(1, stops)
        end)

        it("runs at the pad-test rate and stops when the test ends", function()
            Module:StartPadTest()
            local pullStart = Timer.GetTime()
            local rate = Timeline.PAD_TEST_RATE
            AdvanceTo(pullStart + SoakTimeline.START_AT / rate)
            assert.equals(1, #starts)
            assert.equals(rate, starts[1].rate)
            Module:EndPadTest()
            assert.is_true(stops >= 1)
        end)

        it("does not start on Heroic", function()
            Encounter.FireStart(Module.ENCOUNTER_ID, "Ulatek", Instance.DIFFICULTY_HEROIC_RAID, 20)
            Timer.Advance(Timeline.P25_SOAK_HITS[8])
            assert.equals(0, #starts)
        end)
    end)
end)
