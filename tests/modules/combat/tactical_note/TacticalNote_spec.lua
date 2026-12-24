local Loader = require("helpers.loader")

describe("TacticalNote", function()
    local ns, TacticalNote

    before_each(function()
        ns = Loader.Load()
        ns.Modules.Start(ns.Database.Load(nil))
        TacticalNote = ns.Modules.Get("TacticalNote")
    end)

    it("initializes defaults and preserves existing saved data", function()
        local saved = {
            schemaVersion = 31,
            modules = {
                TacticalNote = {
                    enableCallout = false,
                    defaultLeadTime = 8,
                    notes = {
                        [3420] = "00:30 减伤",
                    },
                    lastSelectedEncounterID = 3420,
                },
            },
        }
        ns = Loader.Load()
        ns.Modules.Start(ns.Database.Load(saved))
        TacticalNote = ns.Modules.Get("TacticalNote")

        assert.is_false(TacticalNote:IsCalloutEnabled())
        assert.is_false(TacticalNote:IsPreviewEnabled())
        assert.equals(8, TacticalNote:GetDefaultLeadTime())
        assert.is_false(TacticalNote.db.lockLocalNote)
        assert.equals(6, TacticalNote.db.preview.maxLines)
        assert.equals("00:30 减伤", TacticalNote:GetNote(3420))
        assert.equals(3420, TacticalNote:GetSelectedEncounterID())
    end)

    it("sanitizes invalid persisted encounterID and lead time on init", function()
        local saved = {
            schemaVersion = 31,
            modules = {
                TacticalNote = {
                    defaultLeadTime = -3,
                    lastSelectedEncounterID = 999999,
                },
            },
        }
        ns = Loader.Load()
        ns.Modules.Start(ns.Database.Load(saved))
        TacticalNote = ns.Modules.Get("TacticalNote")

        assert.equals(5, TacticalNote:GetDefaultLeadTime())
        assert.equals(TacticalNote.DEFAULT_ENCOUNTER_ID, TacticalNote:GetSelectedEncounterID())
    end)

    it("exposes Encounter Journal raid bosses beyond modules with dedicated boss helpers", function()
        ns.Api.Instance.currentTierRaidEncounters = {
            {
                encounterID = 3401,
                journalEncounterID = 101,
                name = "一号首领",
                instanceID = 3004,
                instanceName = "烈毒之渊",
                order = 1,
            },
            {
                encounterID = 3420,
                journalEncounterID = 105,
                name = "斯索拉克",
                instanceID = 3004,
                instanceName = "烈毒之渊",
                order = 5,
            },
        }

        assert.is_true(TacticalNote:IsKnownEncounter(3401))
        assert.equals("[烈毒之渊 #1] 一号首领", TacticalNote:GetEncounterName(3401))
        TacticalNote:SetSelectedEncounterID(3401)
        assert.equals(3401, TacticalNote:GetSelectedEncounterID())

        local encounters = TacticalNote:GetEncounters()
        assert.equals(TacticalNote.DEFAULT_ENCOUNTER_ID, encounters[1].id)
        assert.equals(3401, encounters[2].id)
        assert.equals("[烈毒之渊 #1] 一号首领", encounters[2].name)
        assert.equals(3420, encounters[3].id)
        assert.equals("[烈毒之渊 #5] 斯索拉克", encounters[3].name)
    end)

    describe("lead time validation", function()
        it("accepts valid non-negative numbers within 0..30", function()
            local ok, value = TacticalNote:SetDefaultLeadTime("0")
            assert.is_true(ok)
            assert.equals(0, value)
            assert.equals(0, TacticalNote:GetDefaultLeadTime())

            ok, value = TacticalNote:SetDefaultLeadTime("12.5")
            assert.is_true(ok)
            assert.equals(12.5, value)
            assert.equals("12.5", TacticalNote.FormatLeadTime(value))

            ok, value = TacticalNote:SetDefaultLeadTime("30")
            assert.is_true(ok)
            assert.equals(30, value)
            assert.equals("30", TacticalNote.FormatLeadTime(value))
        end)

        it("reverts to the last valid value on invalid input", function()
            TacticalNote:SetDefaultLeadTime("7")
            local ok, value = TacticalNote:SetDefaultLeadTime("-1")
            assert.is_false(ok)
            assert.equals(7, value)

            ok, value = TacticalNote:SetDefaultLeadTime("31")
            assert.is_false(ok)
            assert.equals(7, value)

            ok, value = TacticalNote:SetDefaultLeadTime("abc")
            assert.is_false(ok)
            assert.equals(7, value)

            ok, value = TacticalNote:SetDefaultLeadTime("   ")
            assert.is_false(ok)
            assert.equals(7, value)
        end)
    end)

    describe("notes and hooks", function()
        it("saves, reads, and clears notes per encounterID", function()
            assert.equals("", TacticalNote:GetNote(3420))
            TacticalNote:SaveNote(3420, "line1\nline2")
            TacticalNote:SaveNote(3421, "other")

            assert.equals("line1\nline2", TacticalNote:GetNote(3420))
            assert.equals("other", TacticalNote:GetNote(3421))

            TacticalNote:ClearNote(3420)
            assert.equals("", TacticalNote:GetNote(3420))
            assert.equals("other", TacticalNote:GetNote(3421))
        end)

        it("counts lines with empty text as 0", function()
            assert.equals(0, TacticalNote.CountLines(""))
            assert.equals(1, TacticalNote.CountLines("00:10 开减伤"))
            assert.equals(2, TacticalNote.CountLines("a\nb"))
            assert.equals(3, TacticalNote.CountLines("a\nb\n"))
        end)

        it("invokes the post-save handler on save and clear", function()
            local calls = {}
            TacticalNote:SetNoteSavedHandler(function(encounterID, rawText)
                calls[#calls + 1] = { id = encounterID, text = rawText }
            end)

            TacticalNote:SaveNote(3420, "00:20 灵车")
            TacticalNote:ClearNote(3420)
            assert.same({
                { id = 3420, text = "00:20 灵车" },
                { id = 3420, text = "" },
            }, calls)
        end)

        it("forwards UpdateStatusBar calls to RenderStatusBar", function()
            local lastText, lastError
            TacticalNote.RenderStatusBar = function(summaryText, isError)
                lastText = summaryText
                lastError = isError
            end

            TacticalNote:UpdateStatusBar("syntax error at line 3", true)
            assert.equals("syntax error at line 3", lastText)
            assert.is_true(lastError)

            TacticalNote:UpdateStatusBar("已保存 · 共 2 行", false)
            assert.equals("已保存 · 共 2 行", lastText)
            assert.is_false(lastError)
        end)
    end)

    describe("roster player class color resolution", function()
        it("resolves raid and party members to WoW native class colors and returns nil when solo or missing", function()
            local classColors = {
                MAGE = { r = 0.25, g = 0.78, b = 0.92 },
                PRIEST = { r = 1.0, g = 1.0, b = 1.0 },
                WARRIOR = { r = 0.78, g = 0.61, b = 0.43 },
            }
            ns.Api.Unit.GetClassColor = function(classFile)
                return classColors[classFile]
            end

            -- Solo: no roster members match.
            assert.is_nil(TacticalNote.ResolveRosterPlayerColor("张三"))

            -- Party roster: matches short name, full name, and case-insensitive ASCII.
            ns.Api.Group.inGroup = true
            ns.Api.Group.members = {
                { name = "张三", fullName = "张三-白银之手", classFile = "MAGE" },
                { name = "Alice-Stormrage", fullName = "Alice-Stormrage", classFile = "PRIEST" },
            }
            TacticalNote.InvalidateRosterColorCache()

            assert.equals("40c7eb", TacticalNote.ResolveRosterPlayerColor("张三"))
            assert.equals("40c7eb", TacticalNote.ResolveRosterPlayerColor("张三-白银之手"))
            assert.equals("ffffff", TacticalNote.ResolveRosterPlayerColor("alice"))
            assert.equals("ffffff", TacticalNote.ResolveRosterPlayerColor("ALICE-STORMRAGE"))
            assert.is_nil(TacticalNote.ResolveRosterPlayerColor("未进组"))

            -- Raid roster update after cache invalidation reflects new members.
            ns.Api.Group.inRaid = true
            ns.Api.Group.members = {
                { name = "李四", fullName = "李四-安苏", classFile = "WARRIOR" },
            }
            TacticalNote.InvalidateRosterColorCache()

            assert.is_nil(TacticalNote.ResolveRosterPlayerColor("张三"))
            assert.equals("c79c6e", TacticalNote.ResolveRosterPlayerColor("李四"))
        end)
    end)
end)
