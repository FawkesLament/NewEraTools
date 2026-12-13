local Harness = require("helpers.aura_tracker")

describe("spellIds", function()
    local AuraTracker

    before_each(function()
        AuraTracker = select(2, Harness.Start())
    end)

    it("stores positive integers per tracker, deduplicating while preserving order", function()
        local first = AuraTracker:AddTracker()
        local second = AuraTracker:AddTracker()
        AuraTracker:SetSpellIds(first, { 48518, 48517, 48518 })
        AuraTracker:SetSpellIds(second, { 8936 })
        assert.same({ 48518, 48517 }, AuraTracker.db.trackers[1].spellIds)
        assert.same({ 8936 }, AuraTracker.db.trackers[2].spellIds)
        assert.same({ 48518, 48517 }, AuraTracker:GetSpellIds(first))
        assert.same({ 8936 }, AuraTracker:GetSpellIds(second))
        assert.equals(48518, AuraTracker:GetPrimarySpellId(first))
        assert.equals(8936, AuraTracker:GetPrimarySpellId(second))
    end)

    it("returns a fresh copy from GetSpellIds so callers cannot mutate saved state", function()
        local id = AuraTracker:AddTracker()
        AuraTracker:SetSpellIds(id, { 774 })
        local copy = AuraTracker:GetSpellIds(id)
        copy[1] = 999
        assert.same({ 774 }, AuraTracker:GetSpellIds(id))
    end)

    it("allows clearing to an empty list", function()
        local id = AuraTracker:AddTracker()
        AuraTracker:SetSpellIds(id, { 774, 8936 })
        AuraTracker:SetSpellIds(id, {})
        assert.same({}, AuraTracker:GetSpellIds(id))
        assert.equals(0, AuraTracker:GetPrimarySpellId(id))
    end)

    it("does not notify when unchanged", function()
        local id = AuraTracker:AddTracker()
        local calls = 0
        function AuraTracker:OnTrackerChanged()
            calls = calls + 1
        end
        AuraTracker:SetSpellIds(id, {})
        assert.equals(0, calls)
        AuraTracker:SetSpellIds(id, { 100, 200 })
        AuraTracker:SetSpellIds(id, { 100, 200, 100 })
        assert.equals(1, calls)
    end)

    it("rejects non-tables and invalid spell ID entries", function()
        local id = AuraTracker:AddTracker()
        local other = AuraTracker:AddTracker()
        AuraTracker:SetSpellIds(id, { 774 })
        AuraTracker:SetSpellIds(other, { 8936 })
        local tracker = AuraTracker.db.trackers[1]
        assert.is_false(pcall(AuraTracker.SetSpellIds, AuraTracker, id, 774))
        assert.same({ 774 }, tracker.spellIds)
        assert.is_false(pcall(AuraTracker.SetSpellIds, AuraTracker, id, { 1.5 }))
        assert.same({ 774 }, tracker.spellIds)
        assert.is_false(pcall(AuraTracker.SetSpellIds, AuraTracker, id, { 0 }))
        assert.same({ 774 }, tracker.spellIds)
        assert.is_false(pcall(AuraTracker.SetSpellIds, AuraTracker, id, { -1 }))
        assert.same({ 774 }, tracker.spellIds)
        assert.is_false(pcall(AuraTracker.SetSpellIds, AuraTracker, id, { "12" }))
        assert.same({ 774 }, tracker.spellIds)
        assert.same({ 8936 }, AuraTracker.db.trackers[2].spellIds)
        assert.same({ 774 }, AuraTracker:GetSpellIds(id))
    end)

    it("parses and formats comma- and whitespace-separated spell IDs", function()
        assert.same({ 48518, 48517 }, AuraTracker.ParseSpellIdsText("48518, 48517"))
        assert.same({ 48518, 48517, 774 }, AuraTracker.ParseSpellIdsText(" 48518，48517  774, 48518 "))
        assert.same({ 774 }, AuraTracker.ParseSpellIdsText("0, -5, abc, 12x, 774"))
        assert.same({}, AuraTracker.ParseSpellIdsText(""))
        assert.same({}, AuraTracker.ParseSpellIdsText(nil))
        assert.equals("48518, 48517", AuraTracker.FormatSpellIds({ 48518, 48517 }))
        assert.equals("", AuraTracker.FormatSpellIds({}))
    end)
end)

describe("display name", function()
    local ns, AuraTracker

    before_each(function()
        ns, AuraTracker = Harness.Start()
    end)

    it("falls back to Untitled, then spell ID, then resolved name", function()
        local id = AuraTracker:AddTracker()
        assert.equals(ns.L.AURA_TRACKER_UNTITLED, AuraTracker:GetDisplayName(id))
        AuraTracker:SetSpellIds(id, { 774 })
        assert.equals("774", AuraTracker:GetDisplayName(id))
        ns.Api.Spell.SetNameForTests(774, "Rejuvenation")
        assert.equals("Rejuvenation", AuraTracker:GetDisplayName(id))
    end)

    it("joins unique names, deduplicates identical names, and truncates beyond two unique names", function()
        local id = AuraTracker:AddTracker()
        ns.Api.Spell.SetNameForTests(48518, "Eclipse (Lunar)")
        ns.Api.Spell.SetNameForTests(48517, "Eclipse (Solar)")
        ns.Api.Spell.SetNameForTests(100, "Eclipse")
        ns.Api.Spell.SetNameForTests(101, "Eclipse")
        ns.Api.Spell.SetNameForTests(200, "Starlord")

        AuraTracker:SetSpellIds(id, { 48518, 48517 })
        assert.equals("Eclipse (Lunar) / Eclipse (Solar)", AuraTracker:GetDisplayName(id))

        AuraTracker:SetSpellIds(id, { 100, 101 })
        assert.equals("Eclipse", AuraTracker:GetDisplayName(id))

        AuraTracker:SetSpellIds(id, { 100, 101, 200 })
        assert.equals("Eclipse / Starlord", AuraTracker:GetDisplayName(id))

        AuraTracker:SetSpellIds(id, { 48518, 48517, 200 })
        assert.equals("Eclipse (Lunar) / Eclipse (Solar) / ...", AuraTracker:GetDisplayName(id))
    end)
end)

describe("remaining time format", function()
    local AuraTracker

    before_each(function()
        AuraTracker = select(2, Harness.Start())
    end)

    it("uses one decimal below 10 seconds", function()
        assert.equals("0.0", AuraTracker:FormatRemainingTime(0))
        assert.equals("4.3", AuraTracker:FormatRemainingTime(4.39))
        assert.equals("9.9", AuraTracker:FormatRemainingTime(9.99))
    end)

    it("uses whole seconds from 10 up to under a minute", function()
        assert.equals("10", AuraTracker:FormatRemainingTime(10))
        assert.equals("10", AuraTracker:FormatRemainingTime(10.9))
        assert.equals("59", AuraTracker:FormatRemainingTime(59.9))
    end)

    it("uses m:ss from one minute upward", function()
        assert.equals("1:00", AuraTracker:FormatRemainingTime(60))
        assert.equals("1:23", AuraTracker:FormatRemainingTime(83))
        assert.equals("2:05", AuraTracker:FormatRemainingTime(125.9))
    end)

    it("treats a negative, non-number, or NaN as zero", function()
        assert.equals("0.0", AuraTracker:FormatRemainingTime(-0.1))
        assert.equals("0.0", AuraTracker:FormatRemainingTime("4"))
        assert.equals("0.0", AuraTracker:FormatRemainingTime(0 / 0))
    end)
end)
