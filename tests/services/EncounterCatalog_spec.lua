local Loader = require("helpers.loader")

describe("EncounterCatalog", function()
    local ns, EncounterCatalog, Instance

    before_each(function()
        ns = Loader.Load()
        EncounterCatalog = ns.EncounterCatalog
        Instance = ns.Api.Instance
    end)

    it("returns static raid encounters with ID fallback names when EJ is empty", function()
        local list = EncounterCatalog.List()
        assert.equals(10, #list)
        assert.equals(EncounterCatalog.ID.NEKZALI_THE_SOULCOILER, list[1].encounterID)
        assert.equals(EncounterCatalog.ID.SSZORAK, list[5].encounterID)
        assert.equals(tostring(EncounterCatalog.ID.SSZORAK), list[5].name)
        assert.equals(EncounterCatalog.RAIDS.VENOMOUS_ABYSS.instanceID, list[5].instanceID)
        assert.same({ "Altar of the Six Winds", "六风祭坛" }, list[5].subzones)
    end)

    it("merges Encounter Journal bosses with static subzones and includes EJ-only bosses", function()
        Instance.currentTierRaidEncounters = {
            {
                encounterID = 3401,
                journalEncounterID = 101,
                name = "First Raid Boss",
                instanceID = 3004,
                instanceName = "烈毒之渊",
                order = 1,
            },
            {
                encounterID = EncounterCatalog.ID.SSZORAK,
                journalEncounterID = 105,
                name = "斯索拉克",
                instanceID = 3004,
                instanceName = "烈毒之渊",
                order = 5,
            },
        }

        local list = EncounterCatalog.List()
        -- 2 EJ entries + 9 remaining static entries not in the EJ fixture.
        assert.equals(11, #list)
        assert.equals(3401, list[1].encounterID)
        assert.equals("First Raid Boss", list[1].name)
        assert.is_nil(list[1].subzones)

        assert.equals(EncounterCatalog.ID.SSZORAK, list[2].encounterID)
        assert.equals("斯索拉克", list[2].name)
        assert.same({ "Altar of the Six Winds", "六风祭坛" }, list[2].subzones)

        assert.is_true(EncounterCatalog.IsKnown(3401))
        assert.equals("First Raid Boss", EncounterCatalog.GetName(3401))
        assert.is_false(EncounterCatalog.IsKnown(999999))
        assert.equals("999999", EncounterCatalog.GetName(999999))
    end)

    it("finds encounters by instanceID and subzone using explicit arguments or live location", function()
        local byArgs = EncounterCatalog.FindByRoom(3004, "毒牙深渊")
        assert(byArgs ~= nil)
        assert.equals(EncounterCatalog.ID.TWIN_FANGS, byArgs.encounterID)

        assert.is_nil(EncounterCatalog.FindByRoom(9999, "毒牙深渊"))
        assert.is_nil(EncounterCatalog.FindByRoom(3004, ""))

        Instance.info.instanceID = 3004
        Instance.subZoneText = "The Tomb of Ula'tek"
        local byLive = EncounterCatalog.FindByRoom()
        assert(byLive ~= nil)
        assert.equals(EncounterCatalog.ID.ULATEK, byLive.encounterID)
    end)

    it("returns defensive copies from Get and Require", function()
        local entry = EncounterCatalog.Require(EncounterCatalog.ID.COILED_ALTAR)
        entry.subzones[1] = "Mutated"

        local fresh = EncounterCatalog.Get(EncounterCatalog.ID.COILED_ALTAR)
        assert.equals("The Coiled Altar", fresh.subzones[1])
        assert.is_false(pcall(EncounterCatalog.Require, 999999))
    end)
end)
