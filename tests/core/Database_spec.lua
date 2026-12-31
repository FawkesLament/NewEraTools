local Loader = require("helpers.loader")

describe("Database", function()
    local Database

    before_each(function()
        Database = Loader.Load().Database
    end)

    it("creates missing saved variables at the current schema", function()
        local saved = Database.Load(nil)
        assert.equals("number", type(saved.schemaVersion))
        assert.same({}, saved.modules)
    end)

    it("keeps existing module settings and fills in defaults", function()
        local saved = Database.Load({ modules = { Test = { count = 3 } } })
        local settings = Database.GetModuleSettings(saved, "Test", { count = 1, excluded = {} })
        assert.same({ count = 3, excluded = {} }, settings)
        assert.equals(settings, saved.modules.Test)
    end)

    describe("retired schemas through 12", function()
        it("loads schema 12 and older without running removed 7–12 transforms", function()
            local saved = Database.Load({
                schemaVersion = 6,
                modules = {
                    Sszorak = { mapRotated = true, mapEnabled = false },
                    CombatTimer = { enabled = true },
                },
            })

            assert.equals(36, saved.schemaVersion)
            assert.is_true(saved.modules.Sszorak.mapRotated)
            assert.is_false(saved.modules.Sszorak.mapEnabled)
            assert.is_true(saved.modules.CombatTimer.enabled)
        end)
    end)

    describe("Coiled Altar mechanic reminder", function()
        it("drops the leftover section toggle and keeps the interrupt checkbox", function()
            local saved = Database.Load({
                schemaVersion = 12,
                modules = {
                    CoiledAltar = {
                        mechanicReminder = { enabled = true, interrupt = true },
                    },
                },
            })

            assert.equals(36, saved.schemaVersion)
            assert.is_nil(saved.modules.CoiledAltar.mechanicReminder.enabled)
            assert.is_true(saved.modules.CoiledAltar.mechanicReminder.interrupt)
        end)
    end)

    describe("Boss Alert callout font size", function()
        it("converts the old alert-body size into the countdown size", function()
            local saved = Database.Load({
                schemaVersion = 13,
                modules = {
                    BossAlert = {
                        callout = { fontSize = 40, scale = 1.1 },
                    },
                },
            })

            assert.equals(36, saved.schemaVersion)
            assert.equals(48, saved.modules.BossAlert.callout.countdownFontSize)
            assert.is_nil(saved.modules.BossAlert.callout.fontSize)
            assert.equals(1.1, saved.modules.BossAlert.callout.scale)
        end)

        it("leaves callout settings alone when fontSize is unset", function()
            local saved = Database.Load({
                schemaVersion = 13,
                modules = {
                    BossAlert = {
                        callout = { scale = 1 },
                    },
                },
            })

            assert.is_nil(saved.modules.BossAlert.callout.fontSize)
            assert.is_nil(saved.modules.BossAlert.callout.countdownFontSize)
            assert.equals(1, saved.modules.BossAlert.callout.scale)
        end)

        it("renames callout appearance keys", function()
            local saved = Database.Load({
                schemaVersion = 14,
                modules = {
                    BossAlert = {
                        callout = {
                            font = "Custom Font",
                            fontSize = 48,
                            fontColor = { r = 0, g = 1, b = 0 },
                        },
                    },
                },
            })

            local callout = saved.modules.BossAlert.callout
            assert.equals("Custom Font", callout.alertFont)
            assert.equals(48, callout.countdownFontSize)
            assert.equals(0, callout.alertFontColor.r)
            assert.equals(1, callout.alertFontColor.g)
            assert.is_nil(callout.font)
            assert.is_nil(callout.fontSize)
            assert.is_nil(callout.fontColor)
        end)
    end)

    describe("Coiled Altar single-shadow migration", function()
        it("moves MELEE assignments into RANGED when RANGED is empty and resets markedChain to MELEE", function()
            local saved = Database.Load({
                schemaVersion = 15,
                modules = {
                    CoiledAltar = {
                        markedChain = "RANGED",
                        assignments = {
                            MELEE = {
                                { type = "player", value = "Alice-TestRealm" },
                            },
                            RANGED = {},
                        },
                    },
                },
            })

            local coiled = saved.modules.CoiledAltar
            assert.equals(36, saved.schemaVersion)
            assert.equals("MELEE", coiled.markedChain)
            assert.same({}, coiled.assignments.MELEE)
            assert.same({ { type = "player", value = "Alice-TestRealm" } }, coiled.assignments.RANGED)
        end)

        it("keeps RANGED when both chains are populated and markedChain was MELEE", function()
            local saved = Database.Load({
                schemaVersion = 15,
                modules = {
                    CoiledAltar = {
                        markedChain = "MELEE",
                        assignments = {
                            MELEE = { { type = "player", value = "Melee-TestRealm" } },
                            RANGED = { { type = "player", value = "Ranged-TestRealm" } },
                        },
                    },
                },
            })

            local coiled = saved.modules.CoiledAltar
            assert.equals("MELEE", coiled.markedChain)
            assert.same({}, coiled.assignments.MELEE)
            assert.same({ { type = "player", value = "Ranged-TestRealm" } }, coiled.assignments.RANGED)
        end)

        it("prefers MELEE when both chains are populated and markedChain was RANGED", function()
            local saved = Database.Load({
                schemaVersion = 15,
                modules = {
                    CoiledAltar = {
                        markedChain = "RANGED",
                        assignments = {
                            MELEE = { { type = "player", value = "Melee-TestRealm" } },
                            RANGED = { { type = "player", value = "Ranged-TestRealm" } },
                        },
                    },
                },
            })

            local coiled = saved.modules.CoiledAltar
            assert.equals("MELEE", coiled.markedChain)
            assert.same({}, coiled.assignments.MELEE)
            assert.same({ { type = "player", value = "Melee-TestRealm" } }, coiled.assignments.RANGED)
        end)
    end)

    describe("Twin Fangs venom roster appearance keys", function()
        it("renames rowSpacing and columnSpacing without overwriting newer keys", function()
            local saved = Database.Load({
                schemaVersion = 16,
                modules = {
                    TwinFangs = {
                        venomRoster = {
                            enabled = true,
                            rowSpacing = 24,
                            rowGap = 2,
                            columnSpacing = 8,
                            nameColumnWidth = 90,
                        },
                    },
                },
            })

            local roster = saved.modules.TwinFangs.venomRoster
            local monitor = saved.modules.BossAlert.debuffMonitor
            assert.equals(36, saved.schemaVersion)
            assert.equals(24, monitor.rowHeight)
            assert.equals(8, monitor.columnGap)
            assert.equals(2, monitor.rowGap)
            assert.equals(90, monitor.nameColumnWidth)
            assert.is_nil(roster.rowSpacing)
            assert.is_nil(roster.columnSpacing)
            assert.is_nil(roster.rowHeight)
            assert.is_nil(roster.columnGap)
            assert.is_nil(roster.rowGap)
            assert.is_nil(roster.nameColumnWidth)
        end)

        it("keeps already-renamed keys when both old and new names are present", function()
            local saved = Database.Load({
                schemaVersion = 16,
                modules = {
                    TwinFangs = {
                        venomRoster = {
                            rowSpacing = 18,
                            rowHeight = 26,
                            columnSpacing = 4,
                            columnGap = 10,
                        },
                    },
                },
            })

            local roster = saved.modules.TwinFangs.venomRoster
            local monitor = saved.modules.BossAlert.debuffMonitor
            assert.equals(26, monitor.rowHeight)
            assert.equals(10, monitor.columnGap)
            assert.is_nil(roster.rowSpacing)
            assert.is_nil(roster.columnSpacing)
            assert.is_nil(roster.rowHeight)
            assert.is_nil(roster.columnGap)
        end)
    end)

    describe("Ulatek Wretch AoE reminder key", function()
        it("renames addSoak without overwriting a newer key", function()
            local saved = Database.Load({
                schemaVersion = 17,
                modules = {
                    Ulatek = {
                        mechanicReminder = {
                            eggDeadline = true,
                            addSoak = true,
                        },
                    },
                },
            })

            local reminder = saved.modules.Ulatek.mechanicReminder
            assert.equals(36, saved.schemaVersion)
            assert.is_true(reminder.wretchAoe)
            assert.is_nil(reminder.eggDeadline)
            assert.is_nil(reminder.addSoak)
        end)

        it("keeps already-renamed keys when both old and new names are present", function()
            local saved = Database.Load({
                schemaVersion = 17,
                modules = {
                    Ulatek = {
                        mechanicReminder = {
                            addSoak = true,
                            wretchAoe = false,
                        },
                    },
                },
            })

            local reminder = saved.modules.Ulatek.mechanicReminder
            assert.is_false(reminder.wretchAoe)
            assert.is_nil(reminder.addSoak)
        end)
    end)

    describe("Ulatek egg deadline reminder", function()
        it("drops the leftover eggDeadline flag", function()
            local saved = Database.Load({
                schemaVersion = 18,
                modules = {
                    Ulatek = {
                        mechanicReminder = {
                            eggDeadline = true,
                            causticWaves = true,
                            wretchAoe = false,
                        },
                    },
                },
            })

            local reminder = saved.modules.Ulatek.mechanicReminder
            assert.equals(36, saved.schemaVersion)
            assert.is_nil(reminder.eggDeadline)
            assert.is_true(reminder.causticWaves)
            assert.is_false(reminder.wretchAoe)
        end)
    end)

    describe("Sszorak fight minimap", function()
        it("turns the overlay on when the key is missing", function()
            local saved = Database.Load({
                schemaVersion = 19,
                modules = {
                    Sszorak = { mapEnabled = true },
                },
            })

            assert.equals(36, saved.schemaVersion)
            assert.is_true(saved.modules.Sszorak.minimapEnabled)
            assert.is_true(saved.modules.Sszorak.mapEnabled)
        end)

        it("keeps a saved off preference", function()
            local saved = Database.Load({
                schemaVersion = 19,
                modules = {
                    Sszorak = { mapEnabled = true, minimapEnabled = false },
                },
            })

            assert.is_false(saved.modules.Sszorak.minimapEnabled)
        end)
    end)

    describe("The Lost Explorers feed-fish section", function()
        it("moves the page toggle and feed order under feedFish", function()
            local saved = Database.Load({
                schemaVersion = 20,
                modules = {
                    TheLostExplorers = {
                        enabled = true,
                        feedOrder = { "trader", "first_mate", "scrollage" },
                    },
                },
            })

            local settings = saved.modules.TheLostExplorers
            assert.equals(36, saved.schemaVersion)
            assert.is_nil(settings.enabled)
            assert.is_nil(settings.feedOrder)
            assert.is_true(settings.feedFish.enabled)
            assert.same({ "trader", "first_mate", "scrollage" }, settings.feedFish.feedOrder)
        end)

        it("keeps an existing feedFish table", function()
            local saved = Database.Load({
                schemaVersion = 20,
                modules = {
                    TheLostExplorers = {
                        enabled = true,
                        feedOrder = { "trader" },
                        feedFish = {
                            enabled = false,
                            feedOrder = { "scrollage", "trader" },
                        },
                    },
                },
            })

            local settings = saved.modules.TheLostExplorers
            assert.is_nil(settings.enabled)
            assert.is_nil(settings.feedOrder)
            assert.is_false(settings.feedFish.enabled)
            assert.same({ "scrollage", "trader" }, settings.feedFish.feedOrder)
        end)
    end)

    describe("global DebuffMonitor appearance migration", function()
        it("moves shared appearance keys from TwinFangs.venomRoster to BossAlert.debuffMonitor", function()
            local saved = Database.Load({
                schemaVersion = 21,
                modules = {
                    TwinFangs = {
                        venomRoster = {
                            enabled = true,
                            columns = 3,
                            rowHeight = 24,
                            rowGap = 4,
                            columnGap = 12,
                            nameColumnWidth = 110,
                            nameFontSize = 13,
                            stackFontSize = 19,
                            barTexture = "raid",
                            backgroundOpacity = 0.2,
                            barOpacity = 0.6,
                            barColor = { r = 0.1, g = 0.2, b = 0.3 },
                            numberColor = { r = 0.9, g = 0.8, b = 0.7 },
                        },
                    },
                },
            })

            local roster = saved.modules.TwinFangs.venomRoster
            local monitor = saved.modules.BossAlert.debuffMonitor
            assert.equals(36, saved.schemaVersion)
            assert.is_true(roster.enabled)
            assert.equals(3, roster.columns)
            assert.same({ r = 0.1, g = 0.2, b = 0.3 }, roster.barColor)
            assert.same({ r = 0.9, g = 0.8, b = 0.7 }, roster.numberColor)
            assert.is_nil(roster.rowHeight)
            assert.is_nil(roster.rowGap)
            assert.is_nil(roster.columnGap)
            assert.is_nil(roster.nameColumnWidth)
            assert.is_nil(roster.nameFontSize)
            assert.is_nil(roster.stackFontSize)
            assert.is_nil(roster.barTexture)
            assert.is_nil(roster.backgroundOpacity)
            assert.is_nil(roster.barOpacity)

            assert.equals(24, monitor.rowHeight)
            assert.equals(4, monitor.rowGap)
            assert.equals(12, monitor.columnGap)
            assert.equals(110, monitor.nameColumnWidth)
            assert.equals(13, monitor.nameFontSize)
            assert.equals(19, monitor.valueFontSize)
            assert.equals("raid", monitor.barTexture)
            assert.equals(0.2, monitor.backgroundOpacity)
            assert.equals(0.6, monitor.barOpacity)
        end)

        it("does not overwrite existing BossAlert.debuffMonitor settings", function()
            local saved = Database.Load({
                schemaVersion = 21,
                modules = {
                    BossAlert = {
                        debuffMonitor = {
                            rowHeight = 30,
                            valueFontSize = 22,
                        },
                    },
                    TwinFangs = {
                        venomRoster = {
                            rowHeight = 18,
                            stackFontSize = 14,
                            columnGap = 6,
                        },
                    },
                },
            })

            local roster = saved.modules.TwinFangs.venomRoster
            local monitor = saved.modules.BossAlert.debuffMonitor
            assert.equals(30, monitor.rowHeight)
            assert.equals(22, monitor.valueFontSize)
            assert.equals(6, monitor.columnGap)
            assert.is_nil(roster.rowHeight)
            assert.is_nil(roster.stackFontSize)
            assert.is_nil(roster.columnGap)
        end)
    end)

    describe("ChoreBuddy to CompanionPet migrations", function()
        it("migrates v22 onlyFavorites through to v24 CompanionPet.petPool", function()
            local savedFav = Database.Load({
                schemaVersion = 22,
                modules = {
                    ChoreBuddy = { enabled = true, onlyFavorites = true },
                },
            })
            assert.equals(36, savedFav.schemaVersion)
            assert.is_nil(savedFav.modules.ChoreBuddy)
            assert.equals("FAVORITES", savedFav.modules.CompanionPet.petPool)
            assert.is_nil(savedFav.modules.CompanionPet.onlyFavorites)

            local savedAll = Database.Load({
                schemaVersion = 22,
                modules = {
                    ChoreBuddy = { enabled = true, onlyFavorites = false },
                },
            })
            assert.is_nil(savedAll.modules.ChoreBuddy)
            assert.equals("ALL", savedAll.modules.CompanionPet.petPool)
            assert.is_nil(savedAll.modules.CompanionPet.onlyFavorites)
        end)

        it("renames v23 ChoreBuddy settings to CompanionPet without overwriting existing CompanionPet", function()
            local saved = Database.Load({
                schemaVersion = 23,
                modules = {
                    ChoreBuddy = { enabled = true, petPool = "SPECIFIC", specificSpeciesID = 297 },
                },
            })
            assert.equals(36, saved.schemaVersion)
            assert.is_nil(saved.modules.ChoreBuddy)
            assert.equals("SPECIFIC", saved.modules.CompanionPet.petPool)
            assert.equals(297, saved.modules.CompanionPet.specificSpeciesID)

            local preserved = Database.Load({
                schemaVersion = 23,
                modules = {
                    ChoreBuddy = { enabled = false, petPool = "ALL" },
                    CompanionPet = { enabled = true, petPool = "FAVORITES" },
                },
            })
            assert.is_nil(preserved.modules.ChoreBuddy)
            assert.equals("FAVORITES", preserved.modules.CompanionPet.petPool)
        end)
    end)

    describe("AuraTracker v25 migration", function()
        it("populates showBar and per-text color/outline defaults on existing trackers", function()
            local saved = Database.Load({
                schemaVersion = 24,
                modules = {
                    AuraTracker = {
                        trackers = {
                            {
                                id = 1,
                                spellId = 774,
                                textDisplays = {
                                    duration = { enabled = true, fontSize = 14 },
                                    stacks = {
                                        enabled = true,
                                        color = { r = 1, g = 0, b = 0 },
                                        outline = "thick",
                                    },
                                },
                            },
                            {
                                id = 2,
                                spellId = 8936,
                                showBar = false,
                            },
                        },
                    },
                },
            })

            assert.equals(36, saved.schemaVersion)
            local first = saved.modules.AuraTracker.trackers[1]
            local second = saved.modules.AuraTracker.trackers[2]
            assert.is_true(first.showBar)
            assert.same({ r = 0.902, g = 0.910, b = 0.922 }, first.textDisplays.duration.color)
            assert.equals("outline", first.textDisplays.duration.outline)
            assert.same({ r = 1, g = 0, b = 0 }, first.textDisplays.stacks.color)
            assert.equals("thick", first.textDisplays.stacks.outline)
            assert.is_false(second.showBar)
        end)
    end)

    describe("AuraTracker v26 migration", function()
        it("migrates single spellId to spellIds list and removes spellId", function()
            local saved = Database.Load({
                schemaVersion = 25,
                modules = {
                    AuraTracker = {
                        trackers = {
                            { id = 1, spellId = 774 },
                            { id = 2, spellId = 0 },
                            { id = 3 },
                            { id = 4, spellIds = { 48518, 48517 }, spellId = 774 },
                        },
                    },
                },
            })

            assert.equals(36, saved.schemaVersion)
            local trackers = saved.modules.AuraTracker.trackers
            assert.same({ 774 }, trackers[1].spellIds)
            assert.is_nil(trackers[1].spellId)
            assert.same({}, trackers[2].spellIds)
            assert.is_nil(trackers[2].spellId)
            assert.same({}, trackers[3].spellIds)
            assert.is_nil(trackers[3].spellId)
            assert.same({ 48518, 48517 }, trackers[4].spellIds)
            assert.is_nil(trackers[4].spellId)
        end)
    end)

    describe("AuraTracker v27 migration", function()
        it("decouples activationScope/activationTarget into scopeType and per-dimension fields", function()
            local saved = Database.Load({
                schemaVersion = 26,
                modules = {
                    AuraTracker = {
                        trackers = {
                            { id = 1, activationScope = "specialization", activationTarget = 62 },
                            { id = 2, activationScope = "class", activationTarget = "MAGE" },
                            { id = 3, activationScope = "role", activationTarget = "HEALER" },
                            { id = 4, activationScope = "always" },
                        },
                    },
                },
            })

            assert.equals(36, saved.schemaVersion)
            local trackers = saved.modules.AuraTracker.trackers
            assert.equals("spec", trackers[1].scopeType)
            assert.equals(62, trackers[1].scopeSpecID)
            assert.is_nil(trackers[1].scopeClassFile)
            assert.is_nil(trackers[1].activationScope)
            assert.is_nil(trackers[1].activationTarget)

            assert.equals("class", trackers[2].scopeType)
            assert.equals("MAGE", trackers[2].scopeClassFile)
            assert.is_nil(trackers[2].activationScope)

            assert.equals("role", trackers[3].scopeType)
            assert.equals("HEALER", trackers[3].scopeRole)
            assert.is_nil(trackers[3].activationScope)

            assert.equals("always", trackers[4].scopeType)
            assert.is_nil(trackers[4].activationScope)
        end)
    end)

    describe("Ulatek v28 migration", function()
        it("renames mechanicReminder.vulnerability to damageAmp", function()
            local saved = Database.Load({
                schemaVersion = 27,
                modules = {
                    Ulatek = {
                        mechanicReminder = { vulnerability = true },
                    },
                },
            })

            assert.equals(36, saved.schemaVersion)
            assert.is_true(saved.modules.Ulatek.mechanicReminder.damageAmp)
            assert.is_nil(saved.modules.Ulatek.mechanicReminder.vulnerability)
        end)
    end)

    describe("Ulatek v29 migration", function()
        it("drops the removed mechanicReminder.bloodlust flag", function()
            local saved = Database.Load({
                schemaVersion = 28,
                modules = {
                    Ulatek = {
                        mechanicReminder = { damageAmp = false, bloodlust = true },
                    },
                },
            })

            assert.equals(36, saved.schemaVersion)
            assert.is_false(saved.modules.Ulatek.mechanicReminder.damageAmp)
            assert.is_nil(saved.modules.Ulatek.mechanicReminder.bloodlust)
        end)
    end)

    describe("CompanionPet v30 migration", function()
        it("splits enabled and enableUtilityPets into independent casualEnabled and utilityEnabled", function()
            local bothOn = Database.Load({
                schemaVersion = 29,
                modules = {
                    CompanionPet = { enabled = true, enableUtilityPets = true },
                },
            })
            assert.equals(36, bothOn.schemaVersion)
            assert.is_true(bothOn.modules.CompanionPet.casualEnabled)
            assert.is_true(bothOn.modules.CompanionPet.utilityEnabled)
            assert.is_nil(bothOn.modules.CompanionPet.enabled)
            assert.is_nil(bothOn.modules.CompanionPet.enableUtilityPets)

            local casualOnly = Database.Load({
                schemaVersion = 29,
                modules = {
                    CompanionPet = { enabled = true, enableUtilityPets = false },
                },
            })
            assert.is_true(casualOnly.modules.CompanionPet.casualEnabled)
            assert.is_false(casualOnly.modules.CompanionPet.utilityEnabled)
            assert.is_nil(casualOnly.modules.CompanionPet.enabled)
            assert.is_nil(casualOnly.modules.CompanionPet.enableUtilityPets)

            local masterOff = Database.Load({
                schemaVersion = 29,
                modules = {
                    CompanionPet = { enabled = false, enableUtilityPets = true },
                },
            })
            assert.is_false(masterOff.modules.CompanionPet.casualEnabled)
            assert.is_false(masterOff.modules.CompanionPet.utilityEnabled)
            assert.is_nil(masterOff.modules.CompanionPet.enabled)
            assert.is_nil(masterOff.modules.CompanionPet.enableUtilityPets)

            local legacyDefaultUtility = Database.Load({
                schemaVersion = 29,
                modules = {
                    CompanionPet = { enabled = true },
                },
            })
            assert.is_true(legacyDefaultUtility.modules.CompanionPet.casualEnabled)
            assert.is_true(legacyDefaultUtility.modules.CompanionPet.utilityEnabled)
        end)

        it("preserves already-split casualEnabled and utilityEnabled keys", function()
            local saved = Database.Load({
                schemaVersion = 29,
                modules = {
                    CompanionPet = {
                        enabled = false,
                        enableUtilityPets = false,
                        casualEnabled = false,
                        utilityEnabled = true,
                    },
                },
            })
            assert.is_false(saved.modules.CompanionPet.casualEnabled)
            assert.is_true(saved.modules.CompanionPet.utilityEnabled)
            assert.is_nil(saved.modules.CompanionPet.enabled)
            assert.is_nil(saved.modules.CompanionPet.enableUtilityPets)
        end)
    end)

    describe("InterruptClaim v31 migration", function()
        it("converts boolean clearFocus into emptyClickAction and removes clearFocus", function()
            local clearOn = Database.Load({
                schemaVersion = 30,
                modules = {
                    InterruptClaim = { enabled = true, clearFocus = true },
                },
            })
            assert.equals(36, clearOn.schemaVersion)
            assert.equals("clear_focus", clearOn.modules.InterruptClaim.emptyClickAction)
            assert.is_nil(clearOn.modules.InterruptClaim.clearFocus)

            local clearOff = Database.Load({
                schemaVersion = 30,
                modules = {
                    InterruptClaim = { enabled = true, clearFocus = false },
                },
            })
            assert.equals("none", clearOff.modules.InterruptClaim.emptyClickAction)
            assert.is_nil(clearOff.modules.InterruptClaim.clearFocus)

            local unset = Database.Load({
                schemaVersion = 30,
                modules = {
                    InterruptClaim = { enabled = true },
                },
            })
            assert.is_nil(unset.modules.InterruptClaim.emptyClickAction)
            assert.is_nil(unset.modules.InterruptClaim.clearFocus)
        end)

        it("preserves an existing emptyClickAction when clearFocus is also present", function()
            local saved = Database.Load({
                schemaVersion = 30,
                modules = {
                    InterruptClaim = {
                        clearFocus = false,
                        emptyClickAction = "focus_target",
                    },
                },
            })
            assert.equals("focus_target", saved.modules.InterruptClaim.emptyClickAction)
            assert.is_nil(saved.modules.InterruptClaim.clearFocus)
        end)
    end)

    describe("TacticalNote v32 migration", function()
        it("migrates legacy per-encounter string notes into Raid note arrays and drops empty strings", function()
            local saved = Database.Load({
                schemaVersion = 31,
                modules = {
                    TacticalNote = {
                        notes = {
                            [3420] = "{00:15} 分散",
                            [3421] = "",
                        },
                    },
                },
            })
            assert.equals(36, saved.schemaVersion)
            assert.equals(2, saved.modules.TacticalNote.nextNoteSeq)
            local notes3420 = saved.modules.TacticalNote.notes[3420]
            assert.equals(1, #notes3420)
            assert.equals("n1", notes3420[1].id)
            assert.equals("raid", notes3420[1].kind)
            assert.equals(0, notes3420[1].difficulty)
            assert.is_true(notes3420[1].enabled)
            assert.equals("{00:15} 分散", notes3420[1].text)
            assert.is_nil(saved.modules.TacticalNote.notes[3421])
        end)
    end)

    describe("TacticalNote v33 migration", function()
        it("enforces per-slot exclusivity and disables legacy non-spec Personal notes", function()
            local saved = Database.Load({
                schemaVersion = 32,
                modules = {
                    TacticalNote = {
                        notes = {
                            [3420] = {
                                { id = "r1", kind = "raid", difficulty = 16, enabled = true, text = "A" },
                                { id = "r2", kind = "raid", difficulty = 16, enabled = true, text = "B" },
                                {
                                    id = "p1",
                                    kind = "personal",
                                    difficulty = 16,
                                    scopeType = "spec",
                                    scopeSpecID = 62,
                                    enabled = true,
                                },
                                {
                                    id = "p2",
                                    kind = "personal",
                                    difficulty = 16,
                                    scopeType = "spec",
                                    scopeSpecID = 62,
                                    enabled = true,
                                },
                                {
                                    id = "pLegacy",
                                    kind = "personal",
                                    difficulty = 16,
                                    scopeType = "role",
                                    scopeRole = "HEALER",
                                    enabled = true,
                                },
                            },
                        },
                    },
                },
            })
            assert.equals(36, saved.schemaVersion)
            assert.is_true(saved.modules.TacticalNote.enabled)
            local notes = saved.modules.TacticalNote.notes[3420]
            assert.is_true(notes[1].enabled)
            assert.is_false(notes[2].enabled)
            assert.is_true(notes[3].enabled)
            assert.is_false(notes[4].enabled)
            assert.is_false(notes[5].enabled)
        end)
    end)

    describe("TacticalNote v35 migration", function()
        it("populates scrolling preview appearance defaults and clamps maxLines to 1..7", function()
            local saved = Database.Load({
                schemaVersion = 34,
                modules = {
                    TacticalNote = {
                        enablePreview = true,
                        preview = {
                            maxLines = 12,
                            onlyMine = true,
                        },
                    },
                },
            })
            assert.equals(36, saved.schemaVersion)
            local preview = saved.modules.TacticalNote.preview
            assert.equals(7, preview.maxLines)
            assert.is_true(preview.onlyMine)
            assert.equals(250, preview.rowWidth)
            assert.equals(23, preview.rowHeight)
            assert.equals(12, preview.fontSize)
            assert.equals("default", preview.font)
            assert.is_false(preview.fontOutline)
            assert.equals(0.82, preview.bgOpacity)
        end)
    end)

    describe("TacticalNote v36 migration", function()
        it("populates scrolling preview alwaysShowInRaid default on existing v35 saves", function()
            local saved = Database.Load({
                schemaVersion = 35,
                modules = {
                    TacticalNote = {
                        enablePreview = true,
                        preview = {
                            maxLines = 5,
                            onlyMine = true,
                        },
                    },
                },
            })
            assert.equals(36, saved.schemaVersion)
            local preview = saved.modules.TacticalNote.preview
            assert.equals(5, preview.maxLines)
            assert.is_true(preview.onlyMine)
            assert.is_false(preview.alwaysShowInRaid)
        end)
    end)
end)
