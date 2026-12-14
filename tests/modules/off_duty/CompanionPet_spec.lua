-- Behavioral specs for CompanionPet auto-summoning, guards, profession pets, and lifecycle.
local Loader = require("helpers.loader")

describe("CompanionPet", function()
    local ns
    local CompanionPet
    local Combat
    local Instance
    local PetJournal
    local Player
    local Profession
    local Timer
    local printed

    before_each(function()
        ns = Loader.Load()
        ns.Modules.Start(ns.Database.Load(nil))
        CompanionPet = ns.Modules.Get("CompanionPet")
        Combat = ns.Api.Combat
        Instance = ns.Api.Instance
        PetJournal = ns.Api.PetJournal
        Player = ns.Api.Player
        Profession = ns.Api.Profession
        Timer = ns.Api.Timer
        printed = {}
        ns.Util.Print = function(message)
            table.insert(printed, message)
        end
        CompanionPet:StartMonitoring()
    end)

    describe("lifecycle and independent toggles", function()
        it("starts with both sub-features disabled and no active subscriptions", function()
            assert.is_false(CompanionPet:IsCasualEnabled())
            assert.is_false(CompanionPet:IsUtilityEnabled())
            assert.equals(0, #Player.questTurnedInCallbacks)
            assert.equals(0, #Player.achievementEarnedCallbacks)
            assert.equals(0, #Player.tradeCompletedCallbacks)
            assert.equals(0, #Instance.enteringWorldCallbacks)
            assert.equals(0, #Instance.zoneChangedNewAreaCallbacks)
            assert.equals(0, #Profession.tradeSkillShowCallbacks)
        end)

        it("subscribes and unsubscribes casual and utility events independently", function()
            CompanionPet:SetCasualEnabled(true)
            assert.equals(1, #Player.questTurnedInCallbacks)
            assert.equals(0, #Profession.tradeSkillShowCallbacks)

            CompanionPet:SetUtilityEnabled(true)
            assert.equals(1, #Player.questTurnedInCallbacks)
            assert.equals(1, #Profession.tradeSkillShowCallbacks)

            CompanionPet:SetCasualEnabled(false)
            assert.equals(0, #Player.questTurnedInCallbacks)
            assert.equals(0, #Player.achievementEarnedCallbacks)
            assert.equals(0, #Player.tradeCompletedCallbacks)
            assert.equals(0, #Instance.enteringWorldCallbacks)
            assert.equals(0, #Instance.zoneChangedNewAreaCallbacks)
            assert.equals(1, #Profession.tradeSkillShowCallbacks)

            CompanionPet:SetUtilityEnabled(false)
            assert.equals(0, #Profession.tradeSkillShowCallbacks)
        end)

        it("cancels pending delayed summon when casual companion is disabled", function()
            CompanionPet:SetCasualEnabled(true)
            Instance.FireEnteringWorld()
            CompanionPet:SetCasualEnabled(false)

            Timer.Advance(5)
            assert.equals(0, #PetJournal.randomSummonCalls)
        end)

        it("does not accumulate subscriptions across repeated enable/disable cycles", function()
            for _ = 1, 3 do
                CompanionPet:SetCasualEnabled(true)
                CompanionPet:SetCasualEnabled(false)
                CompanionPet:SetUtilityEnabled(true)
                CompanionPet:SetUtilityEnabled(false)
            end
            CompanionPet:SetCasualEnabled(true)
            CompanionPet:SetUtilityEnabled(true)

            assert.equals(1, #Player.questTurnedInCallbacks)
            assert.equals(1, #Profession.tradeSkillShowCallbacks)
            Player.FireQuestTurnedIn()
            assert.equals(1, #PetJournal.randomSummonCalls)
        end)

        it("fills missing new settings defaults when loading older saved data", function()
            local legacyNs = Loader.Load()
            local saved = {
                schemaVersion = 29,
                modules = {
                    CompanionPet = { enabled = true },
                },
            }
            legacyNs.Modules.Start(legacyNs.Database.Load(saved))
            local legacyBuddy = legacyNs.Modules.Get("CompanionPet")

            assert.is_true(legacyBuddy:IsCasualEnabled())
            assert.is_true(legacyBuddy:IsUtilityEnabled())
            assert.equals(legacyBuddy.POOL_ALL, legacyBuddy:GetPetPool())
            assert.is_nil(legacyBuddy:GetSpecificSpeciesID())
            assert.equals(3, legacyBuddy:GetCooldownMinutes())
            assert.is_true(legacyBuddy:IsDisableInInstance())
        end)
    end)

    describe("casual companion summon", function()
        before_each(function()
            CompanionPet:SetCasualEnabled(true)
        end)

        it("summons a non-favorite-only random pet on quest turn-in and completed trade", function()
            PetJournal.AddOwnedPet(101, "BattlePet-0-RAND1", true, "|Hbattlepet:101|h[小软泥]|h")
            PetJournal.AddOwnedPet(102, "BattlePet-0-RAND2", true, "|Hbattlepet:102|h[小猫头鹰]|h")

            Player.FireQuestTurnedIn()
            assert.equals(1, #PetJournal.randomSummonCalls)
            assert.is_false(PetJournal.randomSummonCalls[1])
            assert.equals(0, #printed)

            PetJournal.FireSummonedPetChanged("BattlePet-0-RAND1")
            assert.same({ string.format(ns.L.COMPANION_PET_SUMMON_RANDOM, "|Hbattlepet:101|h[小软泥]|h") }, printed)
            assert.equals(0, #PetJournal.summonedPetChangedCallbacks)

            Timer.Advance(180)
            Player.FireTradeCompleted()
            assert.equals(2, #PetJournal.randomSummonCalls)
            assert.is_false(PetJournal.randomSummonCalls[2])

            PetJournal.FireSummonedPetChanged("BattlePet-0-RAND2")
            assert.equals(2, #printed)
            assert.equals(
                string.format(ns.L.COMPANION_PET_SUMMON_RANDOM, "|Hbattlepet:102|h[小猫头鹰]|h"),
                printed[2]
            )
        end)

        it("cleans up the random-summon link watcher on timeout or disable", function()
            Player.FireQuestTurnedIn()
            assert.equals(1, #PetJournal.summonedPetChangedCallbacks)

            Timer.Advance(2)
            assert.equals(0, #PetJournal.summonedPetChangedCallbacks)
            assert.equals(0, #printed)

            Timer.Advance(180)
            Player.FireQuestTurnedIn()
            assert.equals(1, #PetJournal.summonedPetChangedCallbacks)
            CompanionPet:SetCasualEnabled(false)
            assert.equals(0, #PetJournal.summonedPetChangedCallbacks)
        end)

        it("defers random summon by 1s on entering world, zone change, and achievement", function()
            Instance.FireEnteringWorld()
            Instance.FireZoneChangedNewArea()
            assert.equals(0, #PetJournal.randomSummonCalls)

            Timer.Advance(0.5)
            assert.equals(0, #PetJournal.randomSummonCalls)

            Timer.Advance(0.5)
            assert.equals(1, #PetJournal.randomSummonCalls)

            Timer.Advance(180)
            Player.FireAchievementEarned()
            assert.equals(1, #PetJournal.randomSummonCalls)
            Timer.Advance(1)
            assert.equals(2, #PetJournal.randomSummonCalls)
        end)

        it("enforces the 180s cooldown after a successful random summon", function()
            Player.FireQuestTurnedIn()
            assert.equals(1, #PetJournal.randomSummonCalls)

            Timer.Advance(179)
            Player.FireTradeCompleted()
            assert.equals(1, #PetJournal.randomSummonCalls)

            Timer.Advance(1)
            Player.FireTradeCompleted()
            assert.equals(2, #PetJournal.randomSummonCalls)
        end)

        it("skips inside instances without starting cooldown", function()
            Instance.inInstance = true
            Player.FireQuestTurnedIn()
            assert.equals(0, #PetJournal.randomSummonCalls)

            Instance.inInstance = false
            Player.FireQuestTurnedIn()
            assert.equals(1, #PetJournal.randomSummonCalls)
        end)

        it("respects petPool FAVORITES, custom cooldownMinutes, and disableInInstance immediately", function()
            CompanionPet:SetPetPool(CompanionPet.POOL_FAVORITES)
            CompanionPet:SetCooldownMinutes(5)
            CompanionPet:SetDisableInInstance(false)
            Instance.inInstance = true

            Player.FireQuestTurnedIn()
            assert.equals(1, #PetJournal.randomSummonCalls)
            assert.is_true(PetJournal.randomSummonCalls[1])

            -- 5-minute cooldown = 300s
            Timer.Advance(299)
            Player.FireTradeCompleted()
            assert.equals(1, #PetJournal.randomSummonCalls)

            Timer.Advance(1)
            Player.FireTradeCompleted()
            assert.equals(2, #PetJournal.randomSummonCalls)

            -- Clamps out-of-range cooldown values to [1, 15].
            CompanionPet:SetCooldownMinutes(0)
            assert.equals(1, CompanionPet:GetCooldownMinutes())
            CompanionPet:SetCooldownMinutes(99)
            assert.equals(15, CompanionPet:GetCooldownMinutes())
        end)

        it("resolves specific species IDs into EMPTY, INVALID_ID, NOT_OWNED, or OK with link", function()
            PetJournal.validSpecies[555] = true
            PetJournal.AddOwnedPet(297, "BattlePet-0-RAG", true, "|Hbattlepet:297|h[小拉格]|h")

            local status, link, speciesID = CompanionPet:ResolveSpecificPet("")
            assert.equals("EMPTY", status)
            assert.is_nil(link)
            assert.is_nil(speciesID)

            status, link, speciesID = CompanionPet:ResolveSpecificPet("   ")
            assert.equals("EMPTY", status)
            assert.is_nil(link)
            assert.is_nil(speciesID)

            status, link, speciesID = CompanionPet:ResolveSpecificPet("9999999")
            assert.equals("INVALID_ID", status)
            assert.is_nil(link)
            assert.is_nil(speciesID)

            status, link, speciesID = CompanionPet:ResolveSpecificPet("555")
            assert.equals("NOT_OWNED", status)
            assert.is_nil(link)
            assert.equals(555, speciesID)

            status, link, speciesID = CompanionPet:ResolveSpecificPet(" 297 ")
            assert.equals("OK", status)
            assert.equals("|Hbattlepet:297|h[小拉格]|h", link)
            assert.equals(297, speciesID)
        end)

        it("resolves pet names into speciesIDs with ownership checks or INVALID_NAME", function()
            PetJournal.validSpecies[555] = true
            PetJournal.speciesByName["未拥有宠物"] = 555
            PetJournal.AddOwnedPet(297, "BattlePet-0-RAG", true, "|Hbattlepet:297|h[小拉格]|h")
            PetJournal.speciesByName["小拉格"] = 297
            PetJournal.speciesByName["Lil' Ragnaros"] = 297

            local status, link, speciesID = CompanionPet:ResolveSpecificPet("小拉格")
            assert.equals("OK", status)
            assert.equals("|Hbattlepet:297|h[小拉格]|h", link)
            assert.equals(297, speciesID)

            status, link, speciesID = CompanionPet:ResolveSpecificPet("  lil' ragnaros  ")
            assert.equals("OK", status)
            assert.equals("|Hbattlepet:297|h[小拉格]|h", link)
            assert.equals(297, speciesID)

            status, link, speciesID = CompanionPet:ResolveSpecificPet("未拥有宠物")
            assert.equals("NOT_OWNED", status)
            assert.is_nil(link)
            assert.equals(555, speciesID)

            status, link, speciesID = CompanionPet:ResolveSpecificPet("不存在的宠物")
            assert.equals("INVALID_NAME", status)
            assert.is_nil(link)
            assert.is_nil(speciesID)

            status, link, speciesID = CompanionPet:ResolveSpecificPet("297abc")
            assert.equals("INVALID_NAME", status)
            assert.is_nil(link)
            assert.is_nil(speciesID)
        end)

        it("summons the specified pet when petPool is SPECIFIC and avoids dismissing it", function()
            PetJournal.AddOwnedPet(297, "BattlePet-0-RAG", true, "|Hbattlepet:297|h[小拉格]|h")
            CompanionPet:SetPetPool(CompanionPet.POOL_SPECIFIC)
            CompanionPet:SetSpecificSpeciesID(297)

            Player.FireQuestTurnedIn()
            assert.equals(0, #PetJournal.randomSummonCalls)
            assert.same({ "BattlePet-0-RAG" }, PetJournal.guidSummonCalls)
            assert.same({ string.format(ns.L.COMPANION_PET_SUMMON_RANDOM, "|Hbattlepet:297|h[小拉格]|h") }, printed)

            -- After cooldown, already-summoned specific pet must not be dismissed.
            Timer.Advance(180)
            Player.FireTradeCompleted()
            assert.same({ "BattlePet-0-RAG" }, PetJournal.guidSummonCalls)
        end)

        it("skips during combat, stealth, death, flying, taxi, and casting/channeling", function()
            local guards = {
                function(active)
                    Combat.inCombat = active
                end,
                function(active)
                    Player.stealthed = active
                end,
                function(active)
                    Player.deadOrGhost = active
                end,
                function(active)
                    Player.flying = active
                end,
                function(active)
                    Player.onTaxi = active
                end,
                function(active)
                    Player.castingOrChanneling = active
                end,
            }

            for _, toggleGuard in ipairs(guards) do
                toggleGuard(true)
                Player.FireQuestTurnedIn()
                toggleGuard(false)
            end
            assert.equals(0, #PetJournal.randomSummonCalls)

            Player.FireQuestTurnedIn()
            assert.equals(1, #PetJournal.randomSummonCalls)
        end)
    end)

    describe("utility companion summon", function()
        local LIL_RAGNAROS_SPECIES = 297
        local PIERRE_SPECIES = 1204
        local ALVIN_SPECIES = 3274

        before_each(function()
            CompanionPet:SetUtilityEnabled(true)
            PetJournal.AddOwnedPet(LIL_RAGNAROS_SPECIES, "BattlePet-0-RAG", true, "|Hbattlepet:297|h[小拉格]|h")
            PetJournal.AddOwnedPet(PIERRE_SPECIES, "BattlePet-0-PIERRE", true, "|Hbattlepet:1204|h[皮埃尔]|h")
            PetJournal.AddOwnedPet(ALVIN_SPECIES, "BattlePet-0-ALVIN", true, "|Hbattlepet:3274|h[铁砧阿尔文]|h")
        end)

        it("summons Lil' Ragnaros on Cooking and Alvin the Anvil on Blacksmithing", function()
            Profession.FireTradeSkillShow(Profession.COOKING)
            assert.same({ "BattlePet-0-RAG" }, PetJournal.guidSummonCalls)
            assert.same({ string.format(ns.L.COMPANION_PET_SUMMON_COOKING, "|Hbattlepet:297|h[小拉格]|h") }, printed)

            Profession.FireTradeSkillShow(Profession.BLACKSMITHING)
            assert.same({ "BattlePet-0-RAG", "BattlePet-0-ALVIN" }, PetJournal.guidSummonCalls)
            assert.same({
                string.format(ns.L.COMPANION_PET_SUMMON_COOKING, "|Hbattlepet:297|h[小拉格]|h"),
                string.format(ns.L.COMPANION_PET_SUMMON_BLACKSMITHING, "|Hbattlepet:3274|h[铁砧阿尔文]|h"),
            }, printed)
        end)

        it("falls back to Pierre for Cooking when Lil' Ragnaros is unowned and avoids swapping when Pierre is out", function()
            -- If Pierre is already summoned (even when Lil' Ragnaros is owned), do not dismiss/swap.
            PetJournal.summonedGUID = "BattlePet-0-PIERRE"
            Profession.FireTradeSkillShow(Profession.COOKING)
            assert.equals(0, #PetJournal.guidSummonCalls)

            -- When Lil' Ragnaros is not owned and nothing is summoned, Pierre is summoned.
            PetJournal.summonedGUID = nil
            PetJournal.ownedBySpecies[LIL_RAGNAROS_SPECIES] = nil
            Profession.FireTradeSkillShow(Profession.COOKING)
            assert.same({ "BattlePet-0-PIERRE" }, PetJournal.guidSummonCalls)
            assert.same({ string.format(ns.L.COMPANION_PET_SUMMON_COOKING, "|Hbattlepet:1204|h[皮埃尔]|h") }, printed)
        end)

        it("works independently when casual companion is disabled and skips when utility is disabled", function()
            assert.is_false(CompanionPet:IsCasualEnabled())
            Profession.FireTradeSkillShow(Profession.COOKING)
            assert.same({ "BattlePet-0-RAG" }, PetJournal.guidSummonCalls)

            PetJournal.summonedGUID = nil
            CompanionPet:SetUtilityEnabled(false)
            Profession.FireTradeSkillShow(Profession.COOKING)
            Profession.FireTradeSkillShow(Profession.BLACKSMITHING)
            assert.equals(1, #PetJournal.guidSummonCalls)
        end)

        it("ignores random cooldown, works inside instances, and does not reset random cooldown", function()
            CompanionPet:SetCasualEnabled(true)
            -- Trigger random summon to start the 180s cooldown, then enter an instance.
            Player.FireQuestTurnedIn()
            assert.equals(1, #PetJournal.randomSummonCalls)
            Instance.inInstance = true

            Profession.FireTradeSkillShow(Profession.COOKING)
            assert.same({ "BattlePet-0-RAG" }, PetJournal.guidSummonCalls)

            -- Advance to 180s from the original random summon (not from the profession summon).
            Instance.inInstance = false
            Timer.Advance(180)
            Player.FireTradeCompleted()
            assert.equals(2, #PetJournal.randomSummonCalls)
        end)

        it("does not summon profession pets during combat lockdown", function()
            Combat.inCombat = true
            Profession.FireTradeSkillShow(Profession.COOKING)
            assert.equals(0, #PetJournal.guidSummonCalls)
        end)

        it("does not re-summon (dismiss) when the pet or same species is already summoned", function()
            PetJournal.summonedGUID = "BattlePet-0-RAG"
            Profession.FireTradeSkillShow(Profession.COOKING)
            assert.equals(0, #PetJournal.guidSummonCalls)

            -- Another owned copy of the same species is currently out.
            PetJournal.speciesByGUID["BattlePet-0-RAG-2"] = LIL_RAGNAROS_SPECIES
            PetJournal.summonedGUID = "BattlePet-0-RAG-2"
            Profession.FireTradeSkillShow(Profession.COOKING)
            assert.equals(0, #PetJournal.guidSummonCalls)
        end)

        it("silently skips unmapped professions, unowned pets, and unsummonable pets", function()
            Profession.FireTradeSkillShow(999)
            assert.equals(0, #PetJournal.guidSummonCalls)

            PetJournal.ownedBySpecies[LIL_RAGNAROS_SPECIES] = nil
            PetJournal.ownedBySpecies[PIERRE_SPECIES] = nil
            Profession.FireTradeSkillShow(Profession.COOKING)
            assert.equals(0, #PetJournal.guidSummonCalls)

            PetJournal.summonableByGUID["BattlePet-0-ALVIN"] = false
            Profession.FireTradeSkillShow(Profession.BLACKSMITHING)
            assert.equals(0, #PetJournal.guidSummonCalls)
        end)
    end)
end)
