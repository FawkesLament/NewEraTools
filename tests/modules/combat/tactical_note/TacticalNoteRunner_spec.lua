local Loader = require("helpers.loader")

describe("TacticalNote Runner", function()
    local ns, TacticalNote, Runner, CalloutManager, Encounter, Timer, EncounterPhases

    before_each(function()
        ns = Loader.Load()
        ns.Modules.Start(ns.Database.Load(nil))
        TacticalNote = ns.Modules.Get("TacticalNote")
        Runner = ns.Modules.Internals("TacticalNote").Runner
        CalloutManager = ns.CalloutManager
        Encounter = ns.Api.Encounter
        Timer = ns.Api.Timer
        EncounterPhases = ns.EncounterPhases

        ns.Api.Player.fullName = "Alice-TestRealm"
        ns.Api.Player.SetContextForTests({
            classFile = "DRUID",
            specializationId = 105,
            role = "HEALER",
        })
        Runner.Enable()
    end)

    it("fires both active Raid and Personal notes with NORMAL priority when voiceCountdown is unset", function()
        local encID = ns.EncounterCatalog.ID.COILED_ALTAR
        TacticalNote:CreateNote(encID, {
            kind = TacticalNote.KIND_RAID,
            difficulty = TacticalNote.DIFF_MYTHIC,
            enabled = true,
            text = "{time:0:10} @healer 团轴抬血",
        })
        TacticalNote:CreateNote(encID, {
            kind = TacticalNote.KIND_PERSONAL,
            difficulty = TacticalNote.DIFF_MYTHIC,
            scopeType = TacticalNote.SCOPE_SPEC,
            scopeSpecID = 105,
            enabled = true,
            text = "{time:0:12,lead:4} @all 个人宁静",
        })

        Encounter.FireStart(encID, "Boss", TacticalNote.DIFF_MYTHIC)
        assert.is_true(Runner.IsLiveActive())
        assert.equals(0, #CalloutManager.GetActive())

        -- At t = 5s: Raid note (10 - 5 = 5) fires.
        Timer.Advance(5)
        local active = CalloutManager.GetActive()
        assert.equals(1, #active)
        assert.equals("团轴抬血", active[1].text)
        assert.equals(CalloutManager.PRIORITY.NORMAL, active[1].priority)
        assert.is_true(active[1].appendTimer)
        assert.is_nil(active[1].voiceCountdown)
        assert.equals(10, active[1].expiresAt)

        -- At t = 8s: Personal note (12 - 4 = 8) stacks alongside Raid note.
        Timer.Advance(3)
        active = CalloutManager.GetActive()
        assert.equals(2, #active)
        assert.equals("团轴抬血", active[1].text)
        assert.equals("个人宁静", active[2].text)

        -- At t = 10s: Raid note expires; Personal note remains.
        Timer.Advance(2)
        active = CalloutManager.GetActive()
        assert.equals(1, #active)
        assert.equals("个人宁静", active[1].text)

        -- Ending encounter clears remaining callouts.
        Encounter.FireEnd(encID, "Boss", TacticalNote.DIFF_MYTHIC, 20, 0)
        assert.is_false(Runner.IsLiveActive())
        assert.equals(0, #CalloutManager.GetActive())
    end)

    it("shows callout immediately on pull when target time is smaller than lead time", function()
        local encID = ns.EncounterCatalog.ID.COILED_ALTAR
        TacticalNote:CreateNote(encID, {
            kind = TacticalNote.KIND_RAID,
            difficulty = TacticalNote.DIFF_ANY,
            enabled = true,
            text = "{time:0:03} @all 开怪爆发",
        })

        Encounter.FireStart(encID, "Boss", TacticalNote.DIFF_HEROIC)
        local active = CalloutManager.GetActive()
        assert.equals(1, #active)
        assert.equals("开怪爆发", active[1].text)
        assert.equals(3, active[1].expiresAt)

        Timer.Advance(3)
        assert.equals(0, #CalloutManager.GetActive())
        Encounter.FireEnd(encID, "Boss", TacticalNote.DIFF_HEROIC, 20, 0)
    end)

    it("forwards syntax-specified voiceCountdown for pull, phase, persistPhase, and test alerts", function()
        local testEncID = 999902
        local capturedMachine = nil
        EncounterPhases.Register({
            encounterID = testEncID,
            phases = { "p1", "p2" },
            attach = function(_, machine)
                capturedMachine = machine
            end,
        })

        TacticalNote:CreateNote(testEncID, {
            kind = TacticalNote.KIND_RAID,
            difficulty = TacticalNote.DIFF_ANY,
            enabled = true,
            text = table.concat({
                "{time:0:10,cnt} @all 开怪默认五秒",
                "{time:0:12,p1+,countdown:3} @all P1延续三秒",
                "{time:0:08,p2,lead:4,cnt:4} @all P2四秒",
            }, "\n"),
        })

        Encounter.FireStart(testEncID, "TestBoss", TacticalNote.DIFF_MYTHIC)
        Timer.Advance(5)
        local active = CalloutManager.GetActive()
        assert.equals(1, #active)
        assert.equals(CalloutManager.PRIORITY.CRITICAL, active[1].priority)
        assert.equals("开怪默认五秒", active[1].text)
        assert.equals(5, active[1].voiceCountdown)

        capturedMachine:Enter("p2")
        Timer.Advance(2)
        active = CalloutManager.GetActive()
        assert.equals(2, #active)
        assert.equals("开怪默认五秒", active[1].text)
        assert.equals(5, active[1].voiceCountdown)
        assert.equals("P1延续三秒", active[2].text)
        assert.equals(3, active[2].voiceCountdown)

        Timer.Advance(2)
        active = CalloutManager.GetActive()
        assert.equals(3, #active)
        assert.equals("P2四秒", active[3].text)
        assert.equals(4, active[3].voiceCountdown)

        Encounter.FireEnd(testEncID, "TestBoss", TacticalNote.DIFF_MYTHIC, 20, 0)

        assert.is_true(Runner.StartTest({
            encounterID = testEncID,
            noteID = "n1",
            text = "{time:0:08,countdown:3} @all 测试倒数",
        }))
        Timer.Advance(3)
        active = CalloutManager.GetActive()
        assert.equals(1, #active)
        assert.equals("测试倒数", active[1].text)
        assert.equals(3, active[1].voiceCountdown)
        Runner.StopTest()
    end)

    it("cancels phase-scoped alerts on phase change while preserving pull-relative and pN+ alerts", function()
        local testEncID = 999901
        local capturedMachine = nil
        EncounterPhases.Register({
            encounterID = testEncID,
            phases = { "p1", "p2" },
            attach = function(_, machine)
                capturedMachine = machine
            end,
        })

        TacticalNote:CreateNote(testEncID, {
            kind = TacticalNote.KIND_RAID,
            difficulty = TacticalNote.DIFF_ANY,
            enabled = true,
            text = table.concat({
                "{time:0:20} @all 整场提醒",
                "{time:0:10,p1} @all P1当前提醒",
                "{time:0:25,p1} @all P1后续提醒",
                "{time:0:22,p1+} @all P1延续提醒",
                "{time:0:08,p2,lead:3} @all P2新提醒",
            }, "\n"),
        })

        Encounter.FireStart(testEncID, "TestBoss", TacticalNote.DIFF_MYTHIC)
        assert.is_true(capturedMachine ~= nil)

        -- At t = 6s: P1当前提醒 (10-5=5) is active.
        Timer.Advance(6)
        local active = CalloutManager.GetActive()
        assert.equals(1, #active)
        assert.equals("P1当前提醒", active[1].text)

        -- Enter p2 at t = 6s: P1当前提醒 is dismissed immediately; P1后续提醒 will never fire.
        capturedMachine:Enter("p2")
        assert.equals(0, #CalloutManager.GetActive())

        -- At t = 11s (p2 + 5s): P2新提醒 (8 - 3 = 5) fires.
        Timer.Advance(5)
        active = CalloutManager.GetActive()
        assert.equals(1, #active)
        assert.equals("P2新提醒", active[1].text)
        assert.equals(14, active[1].expiresAt)

        -- At t = 15s: 整场提醒 (20 - 5 = 15) fires despite phase change.
        Timer.Advance(4)
        active = CalloutManager.GetActive()
        assert.equals(1, #active)
        assert.equals("整场提醒", active[1].text)

        -- At t = 17s: P1延续提醒 (22 - 5 = 17) fires despite leaving P1.
        Timer.Advance(2)
        active = CalloutManager.GetActive()
        assert.equals(2, #active)
        assert.equals("整场提醒", active[1].text)
        assert.equals("P1延续提醒", active[2].text)

        -- At t = 21s: P1后续提醒 (25 - 5 = 20) must NOT have fired.
        Timer.Advance(4)
        active = CalloutManager.GetActive()
        assert.equals(1, #active)
        assert.equals("P1延续提醒", active[1].text)

        Encounter.FireEnd(testEncID, "TestBoss", TacticalNote.DIFF_MYTHIC, 20, 0)
    end)

    it("respects enableCallout / enabled gates and clears active callouts if disabled mid-pull", function()
        local encID = ns.EncounterCatalog.ID.COILED_ALTAR
        TacticalNote:CreateNote(encID, {
            kind = TacticalNote.KIND_RAID,
            difficulty = TacticalNote.DIFF_ANY,
            enabled = true,
            text = "{time:0:08} @all 减伤",
        })

        TacticalNote:SetCalloutEnabled(false)
        Encounter.FireStart(encID, "Boss", TacticalNote.DIFF_MYTHIC)
        assert.is_false(Runner.IsLiveActive())
        Timer.Advance(5)
        assert.equals(0, #CalloutManager.GetActive())
        Encounter.FireEnd(encID, "Boss", TacticalNote.DIFF_MYTHIC, 20, 0)

        -- Re-enable, start pull, then disable mid-pull.
        TacticalNote:SetCalloutEnabled(true)
        Encounter.FireStart(encID, "Boss", TacticalNote.DIFF_MYTHIC)
        Timer.Advance(4)
        assert.equals(1, #CalloutManager.GetActive())
        TacticalNote:SetCalloutEnabled(false)
        assert.is_false(Runner.IsLiveActive())
        assert.equals(0, #CalloutManager.GetActive())
        Encounter.FireEnd(encID, "Boss", TacticalNote.DIFF_MYTHIC, 20, 0)
    end)

    it("supports 1x simulation test with manual phase switching and live encounter preemption", function()
        local encID = ns.EncounterCatalog.ID.COILED_ALTAR
        local changes = {}
        local unsub = Runner.OnTestStateChanged(function(state)
            changes[#changes + 1] = state
        end)

        local started = Runner.StartTest({
            encounterID = encID,
            noteID = "n1",
            text = table.concat({
                "{time:0:08,p1} @all P1测试",
                "{time:0:06,p2,lead:3} @all P2测试",
            }, "\n"),
        })
        assert.is_true(started)
        assert.is_true(Runner.IsTestActive())
        assert.equals("p1", Runner.GetTestState().currentPhase)

        Timer.Advance(4)
        assert.equals(1, #CalloutManager.GetActive())
        assert.equals("P1测试", CalloutManager.GetActive()[1].text)

        -- Manual phase switch clears P1 test alert and starts P2 clock.
        assert.is_true(Runner.EnterTestPhase("p2"))
        assert.equals("p2", Runner.GetTestState().currentPhase)
        assert.equals(0, #CalloutManager.GetActive())

        Timer.Advance(3)
        assert.equals(1, #CalloutManager.GetActive())
        assert.equals("P2测试", CalloutManager.GetActive()[1].text)

        -- Real ENCOUNTER_START preempts the simulation test.
        Encounter.FireStart(encID, "Boss", TacticalNote.DIFF_MYTHIC)
        assert.is_false(Runner.IsTestActive())
        assert.equals(0, #CalloutManager.GetActive())
        assert.is_false(changes[#changes].active)

        -- Starting test while live encounter is active is rejected.
        -- Create a note first? Live session only stays active if there are events; verify StopTest is safe.
        Runner.StopTest()
        Encounter.FireEnd(encID, "Boss", TacticalNote.DIFF_MYTHIC, 20, 0)
        unsub()
    end)

    it("does not fire unsupported phase alerts during P1 in simulation test", function()
        local nekzali = ns.EncounterCatalog.ID.NEKZALI_THE_SOULCOILER
        assert.is_true(Runner.StartTest({
            encounterID = nekzali,
            noteID = "nekzali-test",
            text = table.concat({
                "{time:0:14,p1,countdown} @all 贴边放水",
                "{time:0:18,p3} @all 火圈",
            }, "\n"),
        }))

        -- At t = 13s: 贴边放水 (14 - 5 = 9) is active; unsupported p3 火圈 must NOT fire on pull timer.
        Timer.Advance(13)
        local active = CalloutManager.GetActive()
        assert.equals(1, #active)
        assert.equals("贴边放水", active[1].text)

        Timer.Advance(5)
        assert.equals(0, #CalloutManager.GetActive())
        Runner.StopTest()
    end)

    it("does not leak timers across repeated pull lifecycles", function()
        local encID = ns.EncounterCatalog.ID.COILED_ALTAR
        TacticalNote:CreateNote(encID, {
            kind = TacticalNote.KIND_RAID,
            difficulty = TacticalNote.DIFF_ANY,
            enabled = true,
            text = "{time:0:10} @all 重复测试",
        })

        for _ = 1, 3 do
            Encounter.FireStart(encID, "Boss", TacticalNote.DIFF_MYTHIC)
            Timer.Advance(2)
            Encounter.FireEnd(encID, "Boss", TacticalNote.DIFF_MYTHIC, 20, 0)
        end

        Timer.Advance(20)
        assert.equals(0, #CalloutManager.GetActive())
    end)

    describe("room precompilation cache", function()
        it("precompiles on room enter and performs zero parsing on ENCOUNTER_START", function()
            local Parser = ns.Modules.Internals("TacticalNote").Parser
            local Instance = ns.Api.Instance
            local Group = ns.Api.Group
            local encID = ns.EncounterCatalog.ID.COILED_ALTAR
            local meta = ns.EncounterCatalog.Get(encID)

            TacticalNote:EnableContextTracking()
            local note = TacticalNote:CreateNote(encID, {
                kind = TacticalNote.KIND_RAID,
                difficulty = TacticalNote.DIFF_MYTHIC,
                enabled = true,
                text = "{time:0:10} @g2 二队减伤",
            })

            Group.inRaid = true
            Group.members = {
                { name = "Alice", fullName = "Alice-TestRealm", guid = ns.Api.Player.guid, subgroup = 2 },
            }

            local parseCount = 0
            local origParseNote = Parser.ParseNote
            Parser.ParseNote = function(...)
                parseCount = parseCount + 1
                return origParseNote(...)
            end

            -- Entering the boss room precompiles the active note.
            Instance.info.instanceID = meta.instanceID
            Instance.info.difficultyID = TacticalNote.DIFF_MYTHIC
            Instance.subZoneText = meta.subzones[1]
            Instance.FireZoneChanged()
            assert.equals(1, parseCount)

            -- Unrelated raid roster change (player's own subgroup unchanged) skips reparsing.
            Group.members[2] = { name = "Bob", fullName = "Bob-TestRealm", guid = "Player-1-00000002", subgroup = 3 }
            Group.FireRosterChanged()
            assert.equals(1, parseCount)

            -- ENCOUNTER_START hits the precompiled cache with 0 additional parses.
            Encounter.FireStart(encID, "Boss", TacticalNote.DIFF_MYTHIC)
            assert.equals(1, parseCount)

            Timer.Advance(5)
            local active = CalloutManager.GetActive()
            assert.equals(1, #active)
            assert.equals("二队减伤", active[1].text)
            Encounter.FireEnd(encID, "Boss", TacticalNote.DIFF_MYTHIC, 20, 0)

            -- Editing note text recompiles out of combat; next pull still does 0 parses.
            TacticalNote:SaveNoteText(encID, note.id, "{time:0:12} @g2 新二队减伤")
            assert.equals(2, parseCount)

            Encounter.FireStart(encID, "Boss", TacticalNote.DIFF_MYTHIC)
            assert.equals(2, parseCount)
            Timer.Advance(7)
            assert.equals("新二队减伤", CalloutManager.GetActive()[1].text)
            Encounter.FireEnd(encID, "Boss", TacticalNote.DIFF_MYTHIC, 20, 0)

            -- Changing player's own subgroup invalidates and recompiles out of combat.
            Group.members[1].subgroup = 3
            Group.FireRosterChanged()
            assert.equals(3, parseCount)

            Encounter.FireStart(encID, "Boss", TacticalNote.DIFF_MYTHIC)
            assert.equals(3, parseCount)
            Timer.Advance(10)
            assert.equals(0, #CalloutManager.GetActive())
            Encounter.FireEnd(encID, "Boss", TacticalNote.DIFF_MYTHIC, 20, 0)

            -- Changing default lead time recompiles out of combat.
            Group.members[1].subgroup = 2
            Group.FireRosterChanged()
            assert.equals(4, parseCount)
            TacticalNote:SetDefaultLeadTime(3)
            assert.equals(5, parseCount)

            Encounter.FireStart(encID, "Boss", TacticalNote.DIFF_MYTHIC)
            assert.equals(5, parseCount)
            Timer.Advance(8)
            assert.equals(0, #CalloutManager.GetActive())
            Timer.Advance(1)
            assert.equals(1, #CalloutManager.GetActive())
            Encounter.FireEnd(encID, "Boss", TacticalNote.DIFF_MYTHIC, 20, 0)

            Parser.ParseNote = origParseNote
        end)
    end)
end)
