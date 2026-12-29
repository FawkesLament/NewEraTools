local Loader = require("helpers.loader")

describe("TacticalNote", function()
    local ns, TacticalNote

    before_each(function()
        ns = Loader.Load()
        ns.Modules.Start(ns.Database.Load(nil))
        TacticalNote = ns.Modules.Get("TacticalNote")
    end)

    it("migrates schema v31 per-encounter string notes into default Raid note entries", function()
        local saved = {
            schemaVersion = 31,
            modules = {
                TacticalNote = {
                    enableCallout = false,
                    defaultLeadTime = 8,
                    notes = {
                        [3420] = "{00:30} 减伤",
                        [3421] = "",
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
        assert.equals(3420, TacticalNote:GetSelectedEncounterID())

        local notes3420 = TacticalNote:ListNotes(3420)
        assert.equals(1, #notes3420)
        assert.equals(TacticalNote.KIND_RAID, notes3420[1].kind)
        assert.equals(TacticalNote.DIFF_ANY, notes3420[1].difficulty)
        assert.is_true(notes3420[1].enabled)
        assert.equals("{00:30} 减伤", notes3420[1].text)
        assert.equals(ns.L.TACTICAL_NOTE_DEFAULT_RAID_NAME, notes3420[1].name)

        -- Empty legacy strings are dropped rather than turned into stub entries.
        assert.equals(0, #TacticalNote:ListNotes(3421))
    end)

    it("migrates schema v32 notes for per-slot exclusivity and legacy personal scopes", function()
        local saved = {
            schemaVersion = 32,
            modules = {
                TacticalNote = {
                    notes = {
                        [3420] = {
                            {
                                id = "r1",
                                encounterID = 3420,
                                kind = "raid",
                                name = "史诗A",
                                enabled = true,
                                difficulty = 16,
                                scopeType = "always",
                                text = "A",
                            },
                            {
                                id = "r2",
                                encounterID = 3420,
                                kind = "raid",
                                name = "史诗B",
                                enabled = true,
                                difficulty = 16,
                                scopeType = "always",
                                text = "B",
                            },
                            {
                                id = "p1",
                                encounterID = 3420,
                                kind = "personal",
                                name = "暗牧A",
                                enabled = true,
                                difficulty = 16,
                                scopeType = "spec",
                                scopeClassFile = "PRIEST",
                                scopeSpecID = 258,
                                text = "PA",
                            },
                            {
                                id = "p2",
                                encounterID = 3420,
                                kind = "personal",
                                name = "暗牧B",
                                enabled = true,
                                difficulty = 16,
                                scopeType = "spec",
                                scopeClassFile = "PRIEST",
                                scopeSpecID = 258,
                                text = "PB",
                            },
                            {
                                id = "pLegacy",
                                encounterID = 3420,
                                kind = "personal",
                                name = "旧版职业轴",
                                enabled = true,
                                difficulty = 16,
                                scopeType = "class",
                                scopeClassFile = "PRIEST",
                                text = "OLD",
                            },
                        },
                    },
                },
            },
        }
        ns = Loader.Load()
        ns.Modules.Start(ns.Database.Load(saved))
        TacticalNote = ns.Modules.Get("TacticalNote")

        assert.is_true(TacticalNote:IsEnabled())
        assert.is_true(TacticalNote:GetNoteByID(3420, "r1").enabled)
        assert.is_false(TacticalNote:GetNoteByID(3420, "r2").enabled)
        assert.is_true(TacticalNote:GetNoteByID(3420, "p1").enabled)
        assert.is_false(TacticalNote:GetNoteByID(3420, "p2").enabled)
        assert.is_false(TacticalNote:GetNoteByID(3420, "pLegacy").enabled)
    end)

    it("sanitizes invalid persisted encounterID and lead time on init", function()
        local saved = {
            schemaVersion = 32,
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
        it("accepts valid positive numbers within (0, 30]", function()
            local ok, value = TacticalNote:SetDefaultLeadTime("0.5")
            assert.is_true(ok)
            assert.equals(0.5, value)
            assert.equals(0.5, TacticalNote:GetDefaultLeadTime())

            ok, value = TacticalNote:SetDefaultLeadTime("12.5")
            assert.is_true(ok)
            assert.equals(12.5, value)
            assert.equals("12.5", TacticalNote.FormatLeadTime(value))

            ok, value = TacticalNote:SetDefaultLeadTime("30")
            assert.is_true(ok)
            assert.equals(30, value)
            assert.equals("30", TacticalNote.FormatLeadTime(value))
        end)

        it("reverts to the last valid value on invalid input including 0", function()
            TacticalNote:SetDefaultLeadTime("7")
            local ok, value = TacticalNote:SetDefaultLeadTime("0")
            assert.is_false(ok)
            assert.equals(7, value)

            ok, value = TacticalNote:SetDefaultLeadTime("-1")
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

    describe("multi-note CRUD, exclusivity, and hooks", function()
        it("creates, updates, saves, clears, and deletes notes per encounterID", function()
            assert.equals(0, #TacticalNote:ListNotes(3420))

            local raidA = TacticalNote:CreateNote(3420, {
                kind = TacticalNote.KIND_RAID,
                name = "史诗主轴",
                difficulty = TacticalNote.DIFF_MYTHIC,
                text = "{00:15} 分散",
            })
            local personalA = TacticalNote:CreateNote(3420, {
                kind = TacticalNote.KIND_PERSONAL,
                name = "爆发轴",
                difficulty = TacticalNote.DIFF_MYTHIC,
                scopeType = TacticalNote.SCOPE_SPEC,
                scopeClassFile = "PRIEST",
                scopeSpecID = 258,
                text = "{00:05} 开爆发",
            })

            assert.equals(2, #TacticalNote:ListNotes(3420))
            assert.equals(1, #TacticalNote:ListNotes(3420, TacticalNote.KIND_RAID))
            assert.equals(1, #TacticalNote:ListNotes(3420, TacticalNote.KIND_PERSONAL))
            assert.equals(0, #TacticalNote:ListNotes(3421))

            TacticalNote:SaveNoteText(3420, raidA.id, "{00:20} 集合")
            assert.equals("{00:20} 集合", TacticalNote:GetNoteByID(3420, raidA.id).text)
            TacticalNote:ClearNoteText(3420, raidA.id)
            assert.equals("", TacticalNote:GetNoteByID(3420, raidA.id).text)

            assert.is_true(TacticalNote:DeleteNote(3420, personalA.id))
            assert.is_nil(TacticalNote:GetNoteByID(3420, personalA.id))
        end)

        it("enforces same-difficulty mutual exclusion for Raid notes without affecting other difficulties", function()
            local m1 = TacticalNote:CreateNote(3420, {
                kind = TacticalNote.KIND_RAID,
                name = "M 打法1",
                difficulty = TacticalNote.DIFF_MYTHIC,
                enabled = true,
            })
            local h1 = TacticalNote:CreateNote(3420, {
                kind = TacticalNote.KIND_RAID,
                name = "H 打法",
                difficulty = TacticalNote.DIFF_HEROIC,
                enabled = true,
            })
            local m2 = TacticalNote:CreateNote(3420, {
                kind = TacticalNote.KIND_RAID,
                name = "M 打法2",
                difficulty = TacticalNote.DIFF_MYTHIC,
                enabled = true,
            })

            assert.is_false(m1.enabled)
            assert.is_true(m2.enabled)
            assert.is_true(h1.enabled)

            -- Re-enabling m1 disables m2 while leaving h1 untouched.
            TacticalNote:UpdateNote(3420, m1.id, { enabled = true })
            assert.is_true(m1.enabled)
            assert.is_false(m2.enabled)
            assert.is_true(h1.enabled)
        end)

        it("enforces per-slot Personal exclusivity and supports slot listing", function()
            local p1 = TacticalNote:CreateNote(3420, {
                kind = TacticalNote.KIND_PERSONAL,
                name = "奥法1",
                difficulty = TacticalNote.DIFF_MYTHIC,
                scopeSpecID = 62,
                enabled = true,
                text = "{time:0:10} 爆发",
            })
            local pOtherSpec = TacticalNote:CreateNote(3420, {
                kind = TacticalNote.KIND_PERSONAL,
                name = "火法1",
                difficulty = TacticalNote.DIFF_MYTHIC,
                scopeSpecID = 63,
                enabled = true,
            })
            local p2 = TacticalNote:CreateNote(3420, {
                kind = TacticalNote.KIND_PERSONAL,
                name = "奥法2",
                difficulty = TacticalNote.DIFF_MYTHIC,
                scopeSpecID = 62,
                enabled = true,
            })

            assert.is_false(p1.enabled)
            assert.is_true(p2.enabled)
            assert.is_true(pOtherSpec.enabled)

            local arcaneSlot = TacticalNote:ListNotesForSlot(
                3420,
                TacticalNote.KIND_PERSONAL,
                TacticalNote.DIFF_MYTHIC,
                62
            )
            assert.equals(2, #arcaneSlot)
            local activeArcane = TacticalNote:GetActiveNoteForSlot(
                3420,
                TacticalNote.KIND_PERSONAL,
                TacticalNote.DIFF_MYTHIC,
                62
            )
            assert.equals(p2.id, activeArcane.id)
        end)

        it("cascades note counts by encounter, difficulty, and spec while excluding legacy personal notes", function()
            local r1 = TacticalNote:CreateNote(3420, {
                kind = TacticalNote.KIND_RAID,
                name = "M1",
                difficulty = TacticalNote.DIFF_MYTHIC,
            })
            TacticalNote:CreateNote(3420, {
                kind = TacticalNote.KIND_RAID,
                name = "M2",
                difficulty = TacticalNote.DIFF_MYTHIC,
            })
            TacticalNote:CreateNote(3420, {
                kind = TacticalNote.KIND_RAID,
                name = "H1",
                difficulty = TacticalNote.DIFF_HEROIC,
            })
            TacticalNote:CreateNote(TacticalNote.DEFAULT_ENCOUNTER_ID, {
                kind = TacticalNote.KIND_RAID,
                name = "通用1",
                difficulty = TacticalNote.DIFF_ANY,
            })

            TacticalNote:CreateNote(3420, {
                kind = TacticalNote.KIND_PERSONAL,
                name = "奥法M1",
                difficulty = TacticalNote.DIFF_MYTHIC,
                scopeSpecID = 62,
            })
            TacticalNote:CreateNote(3420, {
                kind = TacticalNote.KIND_PERSONAL,
                name = "奥法M2",
                difficulty = TacticalNote.DIFF_MYTHIC,
                scopeSpecID = 62,
            })
            TacticalNote:CreateNote(3420, {
                kind = TacticalNote.KIND_PERSONAL,
                name = "火法M1",
                difficulty = TacticalNote.DIFF_MYTHIC,
                scopeSpecID = 63,
            })
            TacticalNote:CreateNote(3420, {
                kind = TacticalNote.KIND_PERSONAL,
                name = "奥法H1",
                difficulty = TacticalNote.DIFF_HEROIC,
                scopeSpecID = 62,
            })
            -- Legacy non-spec Personal note must not inflate selectable slot counts.
            TacticalNote:CreateNote(3420, {
                kind = TacticalNote.KIND_PERSONAL,
                name = "旧版职业轴",
                difficulty = TacticalNote.DIFF_MYTHIC,
                scopeType = TacticalNote.SCOPE_CLASS,
                scopeClassFile = "MAGE",
            })

            assert.same({
                [3420] = 3,
                [TacticalNote.DEFAULT_ENCOUNTER_ID] = 1,
            }, TacticalNote:CountNotesByEncounter(TacticalNote.KIND_RAID))

            assert.same({
                [3420] = 4,
            }, TacticalNote:CountNotesByEncounter(TacticalNote.KIND_PERSONAL))

            assert.same({
                [TacticalNote.DIFF_MYTHIC] = 2,
                [TacticalNote.DIFF_HEROIC] = 1,
            }, TacticalNote:CountNotesByDifficulty(3420, TacticalNote.KIND_RAID))

            assert.same({
                [TacticalNote.DIFF_MYTHIC] = 3,
                [TacticalNote.DIFF_HEROIC] = 1,
            }, TacticalNote:CountNotesByDifficulty(3420, TacticalNote.KIND_PERSONAL))

            assert.same({
                [62] = 2,
                [63] = 1,
            }, TacticalNote:CountPersonalNotesBySpec(3420, TacticalNote.DIFF_MYTHIC))

            assert.same({
                [62] = 1,
            }, TacticalNote:CountPersonalNotesBySpec(3420, TacticalNote.DIFF_HEROIC))

            assert.same({}, TacticalNote:CountPersonalNotesBySpec(3421, TacticalNote.DIFF_MYTHIC))

            TacticalNote:DeleteNote(3420, r1.id)
            assert.same({
                [3420] = 2,
                [TacticalNote.DEFAULT_ENCOUNTER_ID] = 1,
            }, TacticalNote:CountNotesByEncounter(TacticalNote.KIND_RAID))
            assert.same({
                [TacticalNote.DIFF_MYTHIC] = 1,
                [TacticalNote.DIFF_HEROIC] = 1,
            }, TacticalNote:CountNotesByDifficulty(3420, TacticalNote.KIND_RAID))
        end)

        it("syncs only the active Raid note for the current slot when in a raid", function()
            local ok, msg = TacticalNote:SyncActiveRaidNote(3420, TacticalNote.DIFF_MYTHIC)
            assert.is_false(ok)
            assert.equals(ns.L.TACTICAL_NOTE_SYNC_NO_ACTIVE, msg)

            local active = TacticalNote:CreateNote(3420, {
                kind = TacticalNote.KIND_RAID,
                name = "史诗主轴",
                difficulty = TacticalNote.DIFF_MYTHIC,
                enabled = true,
            })

            ok, msg = TacticalNote:SyncActiveRaidNote(3420, TacticalNote.DIFF_MYTHIC)
            assert.is_false(ok)
            assert.equals(ns.L.COMMON_NOT_IN_RAID, msg)

            ns.Api.Group.inRaid = true
            local syncedEntry = nil
            TacticalNote:SetSyncHandler(function(entry)
                syncedEntry = entry
                return true, "ok"
            end)

            ok, msg = TacticalNote:SyncActiveRaidNote(3420, TacticalNote.DIFF_MYTHIC)
            assert.is_true(ok)
            assert.equals("ok", msg)
            assert.equals(active.id, syncedEntry.id)
        end)

        it("counts lines with empty text as 0", function()
            assert.equals(0, TacticalNote.CountLines(""))
            assert.equals(1, TacticalNote.CountLines("00:10 开减伤"))
            assert.equals(2, TacticalNote.CountLines("a\nb"))
            assert.equals(3, TacticalNote.CountLines("a\nb\n"))
        end)

        it("invokes the post-save handler on save and clear", function()
            local calls = {}
            TacticalNote:SetNoteSavedHandler(function(encounterID, rawText, noteID)
                calls[#calls + 1] = { id = encounterID, text = rawText, noteID = noteID }
            end)

            local note = TacticalNote:CreateNote(3420, { kind = TacticalNote.KIND_RAID, name = "轴" })
            TacticalNote:SaveNoteText(3420, note.id, "{00:20} 灵车")
            TacticalNote:ClearNoteText(3420, note.id)
            assert.same({
                { id = 3420, text = "{00:20} 灵车", noteID = note.id },
                { id = 3420, text = "", noteID = note.id },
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

    describe("deterministic resolution and room preloading", function()
        it("resolves Raid and spec-bound Personal notes while ignoring legacy non-spec Personal notes", function()
            local raidAny = TacticalNote:CreateNote(3420, {
                kind = TacticalNote.KIND_RAID,
                name = "通用主轴",
                difficulty = TacticalNote.DIFF_ANY,
                enabled = true,
            })
            local raidMythic = TacticalNote:CreateNote(3420, {
                kind = TacticalNote.KIND_RAID,
                name = "史诗主轴",
                difficulty = TacticalNote.DIFF_MYTHIC,
                enabled = true,
            })
            local personalSpec = TacticalNote:CreateNote(3420, {
                kind = TacticalNote.KIND_PERSONAL,
                name = "暗牧爆发",
                difficulty = TacticalNote.DIFF_MYTHIC,
                scopeType = TacticalNote.SCOPE_SPEC,
                scopeClassFile = "PRIEST",
                scopeSpecID = 258,
                enabled = true,
            })
            local personalLegacy = TacticalNote:CreateNote(3420, {
                kind = TacticalNote.KIND_PERSONAL,
                name = "旧版全员任务",
                difficulty = TacticalNote.DIFF_MYTHIC,
                scopeType = TacticalNote.SCOPE_ALWAYS,
                enabled = true,
            })
            local personalOff = TacticalNote:CreateNote(3420, {
                kind = TacticalNote.KIND_PERSONAL,
                name = "停用任务",
                difficulty = TacticalNote.DIFF_MYTHIC,
                scopeType = TacticalNote.SCOPE_SPEC,
                scopeSpecID = 258,
                enabled = false,
            })
            local personalOtherSpec = TacticalNote:CreateNote(3420, {
                kind = TacticalNote.KIND_PERSONAL,
                name = "奶骑减伤",
                difficulty = TacticalNote.DIFF_MYTHIC,
                scopeType = TacticalNote.SCOPE_SPEC,
                scopeClassFile = "PALADIN",
                scopeSpecID = 65,
                enabled = true,
            })

            local spriestCtx = { classFile = "PRIEST", specializationId = 258, role = "DAMAGER" }
            local mythicRes = TacticalNote:ResolveActiveNotes(3420, TacticalNote.DIFF_MYTHIC, spriestCtx)
            assert.equals(raidMythic.id, mythicRes.raid.id)
            assert.equals(1, #mythicRes.personal)
            assert.equals(personalSpec.id, mythicRes.personal[1].id)
            assert.is_true(mythicRes.activeById[raidMythic.id])
            assert.is_true(mythicRes.activeById[personalSpec.id])
            assert.is_nil(mythicRes.activeById[personalLegacy.id])
            assert.is_nil(mythicRes.activeById[personalOff.id])
            assert.is_nil(mythicRes.activeById[personalOtherSpec.id])

            -- On Heroic, Raid falls back to Any difficulty; Mythic-only personal notes do not match.
            local heroicRes = TacticalNote:ResolveActiveNotes(3420, TacticalNote.DIFF_HEROIC, spriestCtx)
            assert.equals(raidAny.id, heroicRes.raid.id)
            assert.equals(0, #heroicRes.personal)
        end)

        it("clears live active context when module master toggle is disabled", function()
            local raidMythic = TacticalNote:CreateNote(3420, {
                kind = TacticalNote.KIND_RAID,
                name = "斯索拉克史诗",
                difficulty = TacticalNote.DIFF_MYTHIC,
                enabled = true,
            })
            TacticalNote:EnableContextTracking()

            ns.Api.Instance.info.instanceID = 3004
            ns.Api.Instance.info.difficultyID = TacticalNote.DIFF_MYTHIC
            ns.Api.Instance.subZoneText = "Altar of the Six Winds"
            for _, cb in ipairs(ns.Api.Instance.zoneChangedIndoorsCallbacks) do
                cb()
            end
            assert.equals(raidMythic.id, TacticalNote:GetActiveContext().raid.id)

            TacticalNote:SetEnabled(false)
            assert.is_nil(TacticalNote:GetActiveContext().raid)
            assert.equals(0, #TacticalNote:GetActiveContext().personal)

            TacticalNote:SetEnabled(true)
            assert.equals(raidMythic.id, TacticalNote:GetActiveContext().raid.id)
        end)

        it("preloads notes when entering a boss room and locks context during live encounters", function()
            local raidMythic = TacticalNote:CreateNote(3420, {
                kind = TacticalNote.KIND_RAID,
                name = "斯索拉克史诗",
                difficulty = TacticalNote.DIFF_MYTHIC,
                enabled = true,
            })
            local raidHeroic = TacticalNote:CreateNote(3420, {
                kind = TacticalNote.KIND_RAID,
                name = "斯索拉克英雄",
                difficulty = TacticalNote.DIFF_HEROIC,
                enabled = true,
            })

            local snapshots = {}
            local unsub = TacticalNote:OnActiveContextChanged(function(ctx)
                snapshots[#snapshots + 1] = {
                    encounterID = ctx.encounterID,
                    difficultyID = ctx.difficultyID,
                    locked = ctx.locked,
                    raidID = ctx.raid and ctx.raid.id or nil,
                }
            end)

            TacticalNote:EnableContextTracking()

            -- Enter Sszorak's room on Mythic.
            ns.Api.Instance.info.instanceID = 3004
            ns.Api.Instance.info.difficultyID = TacticalNote.DIFF_MYTHIC
            ns.Api.Instance.subZoneText = "Altar of the Six Winds"
            for _, cb in ipairs(ns.Api.Instance.zoneChangedIndoorsCallbacks) do
                cb()
            end

            local ctx = TacticalNote:GetActiveContext()
            assert.equals(3420, ctx.encounterID)
            assert.equals(TacticalNote.DIFF_MYTHIC, ctx.difficultyID)
            assert.is_false(ctx.locked)
            assert.equals(raidMythic.id, ctx.raid.id)

            -- Switch instance difficulty to Heroic while in room.
            ns.Api.Instance.info.difficultyID = TacticalNote.DIFF_HEROIC
            for _, cb in ipairs(ns.Api.Instance.difficultyChangedCallbacks) do
                cb()
            end
            assert.equals(raidHeroic.id, TacticalNote:GetActiveContext().raid.id)

            -- ENCOUNTER_START locks context to Mythic even if subzone changes mid-fight.
            ns.Api.Encounter.FireStart(3420, "Sszorak", TacticalNote.DIFF_MYTHIC, 20)
            ctx = TacticalNote:GetActiveContext()
            assert.is_true(ctx.locked)
            assert.equals(raidMythic.id, ctx.raid.id)

            ns.Api.Instance.subZoneText = "Outside"
            for _, cb in ipairs(ns.Api.Instance.zoneChangedCallbacks) do
                cb()
            end
            assert.equals(3420, TacticalNote:GetActiveContext().encounterID)
            assert.is_true(TacticalNote:GetActiveContext().locked)

            -- ENCOUNTER_END unlocks and re-evaluates the current room ("Outside" -> nil).
            ns.Api.Encounter.FireEnd(3420, "Sszorak", TacticalNote.DIFF_MYTHIC, 20, 0)
            ctx = TacticalNote:GetActiveContext()
            assert.is_false(ctx.locked)
            assert.is_nil(ctx.encounterID)
            assert.is_nil(ctx.raid)

            unsub()
            assert.is_true(#snapshots >= 3)
        end)
    end)

    describe("roster player class color resolution", function()
        it("resolves raid, party, and solo self to class colors while keeping HasRoster false when solo", function()
            local classColors = {
                DRUID = { r = 1.0, g = 0.49, b = 0.04 },
                MAGE = { r = 0.25, g = 0.78, b = 0.92 },
                PRIEST = { r = 1.0, g = 1.0, b = 1.0 },
                WARRIOR = { r = 0.78, g = 0.61, b = 0.43 },
            }
            ns.Api.Unit.GetClassColor = function(classFile)
                return classColors[classFile]
            end
            ns.Api.Player.fullName = "小明-白银之手"
            ns.Api.Player.classFile = "DRUID"
            TacticalNote.InvalidateRosterColorCache()

            -- Solo: player's own name resolves to class color, other names return nil, HasRoster stays false.
            assert.is_false(TacticalNote.HasRoster())
            assert.equals("ff7d0a", TacticalNote.ResolveRosterPlayerColor("小明"))
            assert.equals("ff7d0a", TacticalNote.ResolveRosterPlayerColor("小明-白银之手"))
            assert.is_nil(TacticalNote.ResolveRosterPlayerColor("张三"))
            assert.is_false(TacticalNote.IsRosterPlayerPresent("小明"))

            -- Party roster: matches short name, full name, and case-insensitive ASCII.
            ns.Api.Group.inGroup = true
            ns.Api.Group.members = {
                { name = "张三", fullName = "张三-白银之手", classFile = "MAGE" },
                { name = "Alice-Stormrage", fullName = "Alice-Stormrage", classFile = "PRIEST" },
            }
            TacticalNote.InvalidateRosterColorCache()

            assert.is_true(TacticalNote.HasRoster())
            assert.equals("40c7eb", TacticalNote.ResolveRosterPlayerColor("张三"))
            assert.equals("40c7eb", TacticalNote.ResolveRosterPlayerColor("张三-白银之手"))
            assert.equals("ffffff", TacticalNote.ResolveRosterPlayerColor("alice"))
            assert.equals("ffffff", TacticalNote.ResolveRosterPlayerColor("ALICE-STORMRAGE"))
            assert.is_nil(TacticalNote.ResolveRosterPlayerColor("未进组"))
            assert.is_true(TacticalNote.IsRosterPlayerPresent("张三"))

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
