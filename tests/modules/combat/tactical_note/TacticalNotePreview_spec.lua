local Loader = require("helpers.loader")

---@return table fakeWindow, table log
local function CreateFakePreviewWindow()
    local log = {
        applied = {},
        clearCount = 0,
        maxLinesCalls = {},
        lastState = nil,
        shown = false,
    }
    local fake = {}
    fake.Ensure = function(_)
        return nil
    end
    fake.ApplyState = function(_, state)
        log.applied[#log.applied + 1] = state
        log.lastState = state
        log.shown = true
    end
    fake.Clear = function(_)
        log.clearCount = log.clearCount + 1
        log.lastState = nil
        log.shown = false
    end
    fake.SetMaxLines = function(_, maxLines)
        log.maxLinesCalls[#log.maxLinesCalls + 1] = maxLines
    end
    fake.SetPosition = function(_, _pos) end
    fake.IsEditing = function(_)
        return false
    end
    fake.IsShown = function(_)
        return log.shown
    end
    fake.GetFrame = function(_)
        return nil
    end
    return fake, log
end

describe("TacticalNote Scrolling Preview", function()
    local ns, TacticalNote, Parser, Runner, PreviewController, CalloutManager, Encounter, Timer, EncounterPhases
    local fakeWindow, windowLog

    before_each(function()
        ns = Loader.Load()
        ns.Modules.Start(ns.Database.Load(nil))
        TacticalNote = ns.Modules.Get("TacticalNote")
        local Internals = ns.Modules.Internals("TacticalNote")
        Parser = Internals.Parser
        Runner = Internals.Runner
        PreviewController = Internals.PreviewController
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

        fakeWindow, windowLog = CreateFakePreviewWindow()
        Runner.Enable()
        PreviewController.SetWindow(fakeWindow)
        PreviewController.Enable()
    end)

    describe("Parser.ParseTimeline", function()
        it("includes unmatched @-tag lines and plain timed lines while preserving unexpanded placeholders", function()
            local raw = table.concat({
                "-- comment",
                "@左半场 = Alice Bob",
                "plain non-time note",
                "{time:0:00} @all 零秒跳过",
                "{time:0:10} 全团集合分摊",
                "{time:0:20} @tank 换嘲 @左半场 吃球",
                "{time:0:30} @dps 爆发转火",
            }, "\n")

            local events = Parser.ParseTimeline(raw, {
                playerContext = { fullName = "Alice-TestRealm", role = "HEALER", specializationId = 105 },
            })
            assert.equals(3, #events)

            assert.equals(10, events[1].seconds)
            assert.is_false(events[1].isMine)
            assert.equals("全团集合分摊", events[1].fullText)
            assert.is_nil(events[1].matchedText)

            assert.equals(20, events[2].seconds)
            assert.is_true(events[2].isMine)
            assert.equals("@tank 换嘲 @左半场 吃球", events[2].fullText)
            assert.equals("吃球", events[2].matchedText)

            assert.equals(30, events[3].seconds)
            assert.is_false(events[3].isMine)
            assert.equals("@dps 爆发转火", events[3].fullText)
            assert.is_nil(events[3].matchedText)
        end)
    end)

    describe("live encounter preview lifecycle", function()
        it("runs preview independently when callout is disabled and merges raid + personal notes", function()
            local encID = ns.EncounterCatalog.ID.COILED_ALTAR
            TacticalNote:SetCalloutEnabled(false)
            TacticalNote:SetPreviewEnabled(true)
            TacticalNote:SetPreviewMaxLines(2)

            TacticalNote:CreateNote(encID, {
                kind = TacticalNote.KIND_RAID,
                difficulty = TacticalNote.DIFF_MYTHIC,
                enabled = true,
                text = table.concat({
                    "{time:0:10} @tank 换嘲",
                    "{time:0:20} @healer 团轴抬血",
                }, "\n"),
            })
            TacticalNote:CreateNote(encID, {
                kind = TacticalNote.KIND_PERSONAL,
                difficulty = TacticalNote.DIFF_MYTHIC,
                scopeType = TacticalNote.SCOPE_SPEC,
                scopeSpecID = 105,
                enabled = true,
                text = "{time:0:10} @all 个人减伤",
            })

            Encounter.FireStart(encID, "Boss", TacticalNote.DIFF_MYTHIC)
            assert.is_true(Runner.IsLiveActive())
            assert.is_true(windowLog.shown)
            assert.equals("live", windowLog.lastState.mode)
            assert.equals(2, #windowLog.lastState.rows)

            -- Same expiresAt (10s): raid sorts before personal.
            assert.equals("raid", windowLog.lastState.rows[1].source)
            assert.equals("@tank 换嘲", windowLog.lastState.rows[1].text)
            assert.is_false(windowLog.lastState.rows[1].isMine)
            assert.equals(10, windowLog.lastState.rows[1].expiresAt)

            assert.equals("personal", windowLog.lastState.rows[2].source)
            assert.equals("@all 个人减伤", windowLog.lastState.rows[2].text)
            assert.is_true(windowLog.lastState.rows[2].isMine)
            assert.equals(10, windowLog.lastState.rows[2].expiresAt)

            -- Callout stays silent even at lead time (t = 6s).
            Timer.Advance(6)
            assert.equals(0, #CalloutManager.GetActive())

            -- At t = 11s (inside 1.5s grace window after 10s), the 10s rows remain visible.
            Timer.Advance(5)
            assert.equals(2, #windowLog.lastState.rows)

            -- At t = 11.6s (past 10 + 1.5 grace), both 10s rows expire and the 20s row slides in.
            Timer.Advance(0.6)
            assert.equals(1, #windowLog.lastState.rows)
            assert.equals("@healer 团轴抬血", windowLog.lastState.rows[1].text)
            assert.equals(20, windowLog.lastState.rows[1].expiresAt)

            -- Encounter end clears the window.
            Encounter.FireEnd(encID, "Boss", TacticalNote.DIFF_MYTHIC, 20, 0)
            assert.is_false(windowLog.shown)
            assert.is_nil(windowLog.lastState)
        end)

        it("handles phase transitions, pX+ persistence, and empty phases cleanly", function()
            local testEncID = 999911
            local capturedMachine = nil
            EncounterPhases.Register({
                encounterID = testEncID,
                phases = { "p1", "p2", "i1" },
                attach = function(_, machine)
                    capturedMachine = machine
                end,
            })

            TacticalNote:SetCalloutEnabled(false)
            TacticalNote:SetPreviewEnabled(true)
            TacticalNote:SetPreviewMaxLines(6)

            TacticalNote:CreateNote(testEncID, {
                kind = TacticalNote.KIND_RAID,
                difficulty = TacticalNote.DIFF_ANY,
                enabled = true,
                text = table.concat({
                    "{time:0:25} @all 全局AOE",
                    "{time:0:30,p1} @tank P1换嘲",
                    "{time:0:40,p1+} @healer P1延续抬血",
                    "{time:0:10,p2} @all P2集合",
                }, "\n"),
            })

            Encounter.FireStart(testEncID, "PhaseBoss", TacticalNote.DIFF_MYTHIC)
            assert.is_true(capturedMachine ~= nil)
            -- Initially in p1: global (25), p1 (30), p1+ (40); p2 is hidden.
            assert.equals("p1", capturedMachine:GetPhase())
            assert.equals(3, #windowLog.lastState.rows)
            assert.equals("@all 全局AOE", windowLog.lastState.rows[1].text)
            assert.equals("@tank P1换嘲", windowLog.lastState.rows[2].text)
            assert.equals("@healer P1延续抬血", windowLog.lastState.rows[3].text)

            -- Transition to p2 at t = 20s: p1 non-+ removed, p1+ kept (40), p2 added (20 + 10 = 30).
            Timer.Advance(20)
            capturedMachine:Enter("p2")
            assert.equals("p2", capturedMachine:GetPhase())
            assert.equals(3, #windowLog.lastState.rows)
            assert.equals("@all 全局AOE", windowLog.lastState.rows[1].text)
            assert.equals(25, windowLog.lastState.rows[1].expiresAt)
            assert.equals("@all P2集合", windowLog.lastState.rows[2].text)
            assert.equals(30, windowLog.lastState.rows[2].expiresAt)
            assert.equals("@healer P1延续抬血", windowLog.lastState.rows[3].text)
            assert.equals(40, windowLog.lastState.rows[3].expiresAt)

            -- Transition to empty phase i1 at t = 28s: global (25+1.5=26.5) already expired,
            -- p2 (30) removed on leave, p1+ (40) still persists!
            Timer.Advance(8)
            capturedMachine:Enter("i1")
            assert.equals("i1", capturedMachine:GetPhase())
            assert.equals(1, #windowLog.lastState.rows)
            assert.equals("@healer P1延续抬血", windowLog.lastState.rows[1].text)
            assert.equals(40, windowLog.lastState.rows[1].expiresAt)

            Encounter.FireEnd(testEncID, "PhaseBoss", TacticalNote.DIFF_MYTHIC, 20, 0)
            assert.is_false(windowLog.shown)
        end)

        it("reacts immediately to onlyMine, maxLines, and output toggle changes mid-fight", function()
            local encID = ns.EncounterCatalog.ID.COILED_ALTAR
            TacticalNote:SetCalloutEnabled(true)
            TacticalNote:SetPreviewEnabled(true)
            TacticalNote:SetPreviewMaxLines(6)
            TacticalNote:SetPreviewOnlyMine(false)

            TacticalNote:CreateNote(encID, {
                kind = TacticalNote.KIND_RAID,
                difficulty = TacticalNote.DIFF_ANY,
                enabled = true,
                text = table.concat({
                    "{time:0:10} @tank 换嘲",
                    "{time:0:15} @tank 嘲讽 @healer 交减伤",
                    "{time:0:20} @all 分摊",
                }, "\n"),
            })

            Encounter.FireStart(encID, "Boss", TacticalNote.DIFF_MYTHIC)
            assert.equals(3, #windowLog.lastState.rows)
            assert.equals("@tank 换嘲", windowLog.lastState.rows[1].text)

            -- Enable onlyMine: drops @tank row, trims multi-segment line to matchedText.
            TacticalNote:SetPreviewOnlyMine(true)
            assert.equals(2, #windowLog.lastState.rows)
            assert.equals("交减伤", windowLog.lastState.rows[1].text)
            assert.equals("分摊", windowLog.lastState.rows[2].text)

            -- Reduce maxLines to 1.
            TacticalNote:SetPreviewMaxLines(1)
            assert.equals(1, #windowLog.lastState.rows)
            assert.equals("交减伤", windowLog.lastState.rows[1].text)

            -- Disable callout mid-fight: callouts stop, preview stays alive.
            TacticalNote:SetCalloutEnabled(false)
            assert.is_true(Runner.IsLiveActive())
            assert.is_true(windowLog.shown)
            Timer.Advance(11)
            assert.equals(0, #CalloutManager.GetActive())

            -- Disable preview mid-fight: both outputs off -> session disposes and window clears.
            TacticalNote:SetPreviewEnabled(false)
            assert.is_false(Runner.IsLiveActive())
            assert.is_false(windowLog.shown)

            Encounter.FireEnd(encID, "Boss", TacticalNote.DIFF_MYTHIC, 20, 0)
        end)

        it("does not leak timers or stale updates across repeated pull lifecycles", function()
            local encID = ns.EncounterCatalog.ID.COILED_ALTAR
            TacticalNote:SetCalloutEnabled(false)
            TacticalNote:SetPreviewEnabled(true)

            TacticalNote:CreateNote(encID, {
                kind = TacticalNote.KIND_RAID,
                difficulty = TacticalNote.DIFF_ANY,
                enabled = true,
                text = "{time:0:05} @all 短轴",
            })

            for _ = 1, 3 do
                Encounter.FireStart(encID, "Boss", TacticalNote.DIFF_MYTHIC)
                Timer.Advance(2)
                Encounter.FireEnd(encID, "Boss", TacticalNote.DIFF_MYTHIC, 20, 0)
            end

            local appliedAfterEnd = #windowLog.applied
            Timer.Advance(20)
            assert.equals(appliedAfterEnd, #windowLog.applied)
            assert.is_false(windowLog.shown)
        end)
    end)

    describe("simulation test mode", function()
        it("rejects test start and prints a chat notice when both callout and preview are disabled", function()
            TacticalNote:SetCalloutEnabled(false)
            TacticalNote:SetPreviewEnabled(false)

            local printed = {}
            local origPrint = ns.Util.Print
            ns.Util.Print = function(msg)
                printed[#printed + 1] = msg
            end

            local ok = Runner.StartTest({
                encounterID = TacticalNote.DEFAULT_ENCOUNTER_ID,
                noteID = "n1",
                text = "{time:0:10} @all 测试",
            })

            ns.Util.Print = origPrint
            assert.is_false(ok)
            assert.is_false(Runner.IsTestActive())
            assert.is_false(windowLog.shown)
            assert.equals(1, #printed)
            assert.equals(ns.L.TACTICAL_NOTE_TEST_NO_OUTPUT, printed[1])
        end)

        it("drives preview in test mode when only preview is enabled and follows EnterTestPhase", function()
            local encID = ns.EncounterCatalog.ID.COILED_ALTAR
            TacticalNote:SetCalloutEnabled(false)
            TacticalNote:SetPreviewEnabled(true)

            local ok = Runner.StartTest({
                encounterID = encID,
                noteID = "p-note",
                kind = TacticalNote.KIND_PERSONAL,
                text = table.concat({
                    "{time:0:10,p1} @all P1测试",
                    "{time:0:08,p2} @all P2测试",
                }, "\n"),
            })
            assert.is_true(ok)
            assert.is_true(windowLog.shown)
            assert.equals("test", windowLog.lastState.mode)
            assert.equals(1, #windowLog.lastState.rows)
            assert.equals("personal", windowLog.lastState.rows[1].source)
            assert.equals("@all P1测试", windowLog.lastState.rows[1].text)

            Timer.Advance(6)
            assert.equals(0, #CalloutManager.GetActive())

            assert.is_true(Runner.EnterTestPhase("p2"))
            assert.equals("p2", Runner.GetTestState().currentPhase)
            assert.equals(1, #windowLog.lastState.rows)
            assert.equals("@all P2测试", windowLog.lastState.rows[1].text)

            Runner.StopTest()
            assert.is_false(windowLog.shown)
        end)

        it("drives both callout and preview simultaneously when both are enabled", function()
            TacticalNote:SetCalloutEnabled(true)
            TacticalNote:SetPreviewEnabled(true)

            assert.is_true(Runner.StartTest({
                encounterID = TacticalNote.DEFAULT_ENCOUNTER_ID,
                noteID = "both",
                text = "{time:0:10} @all 双开测试",
            }))

            assert.is_true(windowLog.shown)
            assert.equals(1, #windowLog.lastState.rows)

            Timer.Advance(5)
            assert.equals(1, #CalloutManager.GetActive())
            assert.equals("双开测试", CalloutManager.GetActive()[1].text)

            Runner.StopTest()
            assert.equals(0, #CalloutManager.GetActive())
            assert.is_false(windowLog.shown)
        end)
    end)

    describe("raid out-of-combat standby preview (alwaysShowInRaid)", function()
        local function FireZoneChangedIndoors(instanceID, difficultyID, subzone)
            ns.Api.Instance.info.instanceID = instanceID
            ns.Api.Instance.info.difficultyID = difficultyID
            ns.Api.Instance.subZoneText = subzone
            for _, cb in ipairs(ns.Api.Instance.zoneChangedIndoorsCallbacks) do
                cb()
            end
        end

        it("shows static preloaded rows in a boss room, updates on room switch, and hides on leave", function()
            local raidInstanceID = ns.EncounterCatalog.RAIDS.VENOMOUS_ABYSS.instanceID
            local sszorak = ns.EncounterCatalog.ID.SSZORAK
            local twinFangs = ns.EncounterCatalog.ID.TWIN_FANGS

            TacticalNote:EnableContextTracking()
            TacticalNote:SetCalloutEnabled(false)
            TacticalNote:SetPreviewEnabled(true)
            TacticalNote:SetPreviewMaxLines(5)
            TacticalNote:SetPreviewAlwaysShowInRaid(false)

            TacticalNote:CreateNote(sszorak, {
                kind = TacticalNote.KIND_RAID,
                difficulty = TacticalNote.DIFF_MYTHIC,
                enabled = true,
                text = table.concat({
                    "{time:0:10} @tank 换嘲",
                    "{time:0:20,p1} @healer P1团轴",
                    "{time:0:15,p2} @all P2隐藏",
                }, "\n"),
            })
            TacticalNote:CreateNote(sszorak, {
                kind = TacticalNote.KIND_PERSONAL,
                difficulty = TacticalNote.DIFF_MYTHIC,
                scopeType = TacticalNote.SCOPE_SPEC,
                scopeSpecID = 105,
                enabled = true,
                text = "{time:0:10} @all 个人爆发",
            })
            local twinNote = TacticalNote:CreateNote(twinFangs, {
                kind = TacticalNote.KIND_RAID,
                difficulty = TacticalNote.DIFF_MYTHIC,
                enabled = true,
                text = "{time:0:12} @all 双牙分散",
            })

            -- Enter Sszorak room while alwaysShowInRaid is false -> stays hidden out of combat.
            FireZoneChangedIndoors(raidInstanceID, TacticalNote.DIFF_MYTHIC, "Altar of the Six Winds")
            assert.is_false(windowLog.shown)

            -- Enable alwaysShowInRaid -> immediately displays standby rows (global + p1, excludes p2).
            TacticalNote:SetPreviewAlwaysShowInRaid(true)
            assert.is_true(windowLog.shown)
            assert.equals("standby", windowLog.lastState.mode)
            assert.equals(3, #windowLog.lastState.rows)
            assert.equals("raid", windowLog.lastState.rows[1].source)
            assert.equals("@tank 换嘲", windowLog.lastState.rows[1].text)
            assert.equals(10, windowLog.lastState.rows[1].previewRemaining)
            assert.is_nil(windowLog.lastState.rows[1].expiresAt)
            assert.equals("personal", windowLog.lastState.rows[2].source)
            assert.equals("@all 个人爆发", windowLog.lastState.rows[2].text)
            assert.equals(10, windowLog.lastState.rows[2].previewRemaining)
            assert.equals("@healer P1团轴", windowLog.lastState.rows[3].text)
            assert.equals(20, windowLog.lastState.rows[3].previewRemaining)

            -- onlyMine filter updates standby rows immediately.
            TacticalNote:SetPreviewOnlyMine(true)
            assert.equals(2, #windowLog.lastState.rows)
            assert.equals("个人爆发", windowLog.lastState.rows[1].text)
            assert.equals("P1团轴", windowLog.lastState.rows[2].text)
            TacticalNote:SetPreviewOnlyMine(false)

            -- Switch to Twin Fangs boss room -> preloaded note switches and scrolling screen updates.
            FireZoneChangedIndoors(raidInstanceID, TacticalNote.DIFF_MYTHIC, "Pit of Fangs")
            assert.is_true(windowLog.shown)
            assert.equals("standby", windowLog.lastState.mode)
            assert.equals(1, #windowLog.lastState.rows)
            assert.equals("@all 双牙分散", windowLog.lastState.rows[1].text)
            assert.equals(12, windowLog.lastState.rows[1].previewRemaining)

            -- Editing the preloaded note updates standby preview immediately.
            TacticalNote:SaveNoteText(twinFangs, twinNote.id, "{time:0:08} @all 新双牙站位")
            assert.equals(1, #windowLog.lastState.rows)
            assert.equals("@all 新双牙站位", windowLog.lastState.rows[1].text)
            assert.equals(8, windowLog.lastState.rows[1].previewRemaining)

            -- Leaving raid hides the scrolling screen.
            FireZoneChangedIndoors(0, 0, "Dornogal")
            assert.is_false(windowLog.shown)
        end)

        it("transitions cleanly between standby, live combat, and simulation test", function()
            local raidInstanceID = ns.EncounterCatalog.RAIDS.VENOMOUS_ABYSS.instanceID
            local sszorak = ns.EncounterCatalog.ID.SSZORAK

            TacticalNote:EnableContextTracking()
            TacticalNote:SetCalloutEnabled(false)
            TacticalNote:SetPreviewEnabled(true)
            TacticalNote:SetPreviewAlwaysShowInRaid(true)

            TacticalNote:CreateNote(sszorak, {
                kind = TacticalNote.KIND_RAID,
                difficulty = TacticalNote.DIFF_MYTHIC,
                enabled = true,
                text = "{time:0:15} @all 站位集合",
            })

            FireZoneChangedIndoors(raidInstanceID, TacticalNote.DIFF_MYTHIC, "Altar of the Six Winds")
            assert.is_true(windowLog.shown)
            assert.equals("standby", windowLog.lastState.mode)

            -- Pulling the boss transitions to live mode with real expiresAt timestamps.
            Encounter.FireStart(sszorak, "Sszorak", TacticalNote.DIFF_MYTHIC)
            assert.equals("live", windowLog.lastState.mode)
            assert.equals(15, windowLog.lastState.rows[1].expiresAt)

            -- Ending combat while still in the boss room returns to standby mode.
            Encounter.FireEnd(sszorak, "Sszorak", TacticalNote.DIFF_MYTHIC, 20, 0)
            assert.is_true(windowLog.shown)
            assert.equals("standby", windowLog.lastState.mode)
            assert.equals(15, windowLog.lastState.rows[1].previewRemaining)

            -- Simulation test overrides standby; stopping test restores standby.
            assert.is_true(Runner.StartTest({
                encounterID = sszorak,
                noteID = "t1",
                text = "{time:0:09} @all 测试行",
            }))
            assert.equals("test", windowLog.lastState.mode)
            assert.equals("@all 测试行", windowLog.lastState.rows[1].text)

            Runner.StopTest()
            assert.is_true(windowLog.shown)
            assert.equals("standby", windowLog.lastState.mode)
            assert.equals("@all 站位集合", windowLog.lastState.rows[1].text)

            -- Disabling alwaysShowInRaid hides standby immediately.
            TacticalNote:SetPreviewAlwaysShowInRaid(false)
            assert.is_false(windowLog.shown)
        end)
    end)

    describe("schema v34/v35/v36 migration", function()
        it("populates preview defaults and clamps legacy maxLines to 7 for existing v33 saves", function()
            local saved = {
                schemaVersion = 33,
                modules = {
                    TacticalNote = {
                        enablePreview = true,
                        preview = {
                            maxLines = 8,
                        },
                    },
                },
            }
            local freshNs = Loader.Load()
            freshNs.Modules.Start(freshNs.Database.Load(saved))
            local mod = freshNs.Modules.Get("TacticalNote")

            assert.is_true(mod:IsPreviewEnabled())
            assert.equals(7, mod:GetPreviewMaxLines())
            assert.is_false(mod:IsPreviewOnlyMine())
            assert.is_false(mod:IsPreviewAlwaysShowInRaid())
            local appearance = mod:GetPreviewAppearance()
            assert.equals(250, appearance.rowWidth)
            assert.equals(23, appearance.rowHeight)
            assert.equals(12, appearance.fontSize)
            assert.equals("default", appearance.font)
            assert.is_false(appearance.fontOutline)
            assert.is_true(math.abs(appearance.bgOpacity - 0.82) < 0.001)
            local pos = mod:GetPreviewPosition()
            assert.equals("CENTER", pos.point)
            assert.equals(360, pos.x)
            assert.equals(80, pos.y)
        end)
    end)

    describe("preview appearance settings", function()
        it("clamps dimensions, font size, opacity, and maxLines and notifies listeners", function()
            local freshNs = Loader.Load()
            freshNs.Modules.Start(freshNs.Database.Load({}))
            local mod = freshNs.Modules.Get("TacticalNote")

            assert.equals(5, mod:GetPreviewMaxLines())
            assert.is_false(mod:IsPreviewOnlyMine())

            local notifications = 0
            local unsub = mod:OnSettingsChanged(function()
                notifications = notifications + 1
            end)

            mod:SetPreviewMaxLines(99)
            assert.equals(7, mod:GetPreviewMaxLines())
            mod:SetPreviewMaxLines(0)
            assert.equals(1, mod:GetPreviewMaxLines())

            mod:SetPreviewRowWidth(999)
            assert.equals(mod.PREVIEW_ROW_WIDTH_MAX, mod:GetPreviewRowWidth())
            mod:SetPreviewRowWidth(10)
            assert.equals(mod.PREVIEW_ROW_WIDTH_MIN, mod:GetPreviewRowWidth())

            mod:SetPreviewRowHeight(99)
            assert.equals(mod.PREVIEW_ROW_HEIGHT_MAX, mod:GetPreviewRowHeight())
            mod:SetPreviewRowHeight(1)
            assert.equals(mod.PREVIEW_ROW_HEIGHT_MIN, mod:GetPreviewRowHeight())

            mod:SetPreviewFontSize(99)
            assert.equals(mod.PREVIEW_FONT_SIZE_MAX, mod:GetPreviewFontSize())
            mod:SetPreviewFontSize(1)
            assert.equals(mod.PREVIEW_FONT_SIZE_MIN, mod:GetPreviewFontSize())

            mod:SetPreviewFontOutline(true)
            assert.is_true(mod:IsPreviewFontOutline())

            mod:SetPreviewBgOpacity(2)
            assert.equals(1, mod:GetPreviewBgOpacity())
            mod:SetPreviewBgOpacity(-0.5)
            assert.equals(0, mod:GetPreviewBgOpacity())

            -- Unknown LSM font falls back to default.
            mod:SetPreviewFont("NonExistentFont")
            assert.equals("default", mod:GetPreviewFont())

            assert.is_true(notifications >= 10)

            -- ResetPreviewSettings restores defaults while preserving saved position.
            mod:SetPreviewAlwaysShowInRaid(true)
            assert.is_true(mod:IsPreviewAlwaysShowInRaid())
            mod:SetPreviewPosition({ point = "TOPLEFT", relativePoint = "TOPLEFT", x = 100, y = -50 })
            mod:ResetPreviewSettings()
            assert.equals(5, mod:GetPreviewMaxLines())
            assert.is_false(mod:IsPreviewOnlyMine())
            assert.is_false(mod:IsPreviewAlwaysShowInRaid())
            assert.equals(250, mod:GetPreviewRowWidth())
            assert.equals(23, mod:GetPreviewRowHeight())
            assert.equals(12, mod:GetPreviewFontSize())
            assert.equals("default", mod:GetPreviewFont())
            assert.is_false(mod:IsPreviewFontOutline())
            assert.is_true(math.abs(mod:GetPreviewBgOpacity() - 0.82) < 0.001)
            local pos = mod:GetPreviewPosition()
            assert.equals("TOPLEFT", pos.point)
            assert.equals(100, pos.x)
            assert.equals(-50, pos.y)

            unsub()
        end)
    end)
end)
