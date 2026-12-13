local Harness = require("helpers.aura_tracker")

describe("ShouldTrack", function()
    local AuraTracker

    before_each(function()
        AuraTracker = select(2, Harness.Start())
    end)

    it("requires module enable, tracker enable, a positive spell ID, and an active scope", function()
        local id = AuraTracker:AddTracker()
        AuraTracker:SetEnabled(true)
        assert.is_false(AuraTracker:ShouldTrack(id))
        AuraTracker:SetSpellIds(id, { 12345 })
        assert.is_true(AuraTracker:ShouldTrack(id))
        AuraTracker:SetTrackerEnabled(id, false)
        assert.is_false(AuraTracker:ShouldTrack(id))
        AuraTracker:SetTrackerEnabled(id, true)
        AuraTracker:SetEnabled(false)
        assert.is_false(AuraTracker:ShouldTrack(id))
        assert.is_true(AuraTracker:IsTrackerEnabled(id))
    end)
end)

describe("activation scope", function()
    local ns, AuraTracker, Activation
    local Player

    before_each(function()
        ns, AuraTracker, Activation = Harness.Start()
        Player = ns.Api.Player
    end)

    it("returns the first enabled tracker whose activation matches the current player", function()
        local otherSpec = AuraTracker:AddTracker()
        AuraTracker:SetActivationScope(otherSpec, Activation.SPEC, 102)
        local disabled = AuraTracker:AddTracker()
        AuraTracker:SetTrackerEnabled(disabled, false)
        local match = AuraTracker:AddTracker()
        local later = AuraTracker:AddTracker()
        assert.equals(match, AuraTracker:GetFirstTrackerEnabledForCurrentPlayer())

        AuraTracker:SetTrackerEnabled(match, false)
        AuraTracker:SetTrackerEnabled(later, false)
        assert.is_nil(AuraTracker:GetFirstTrackerEnabledForCurrentPlayer())
    end)

    it("defaults new trackers to spec and populates spec, class, and role from current player", function()
        local id = AuraTracker:AddTracker()
        local scope, target = AuraTracker:GetActivationScope(id)
        assert.equals(Activation.SPEC, scope)
        assert.equals(105, target)
        assert.equals(105, AuraTracker:GetScopeSpecID(id))
        assert.equals("DRUID", AuraTracker:GetScopeClassFile(id))
        assert.equals("HEALER", AuraTracker:GetScopeRole(id))

        Player.SetContextForTests({ classFile = "MAGE", specializationId = 64, role = "DAMAGER" })
        local other = AuraTracker:AddTracker()
        scope, target = AuraTracker:GetActivationScope(other)
        assert.equals(Activation.SPEC, scope)
        assert.equals(64, target)
        assert.equals(64, AuraTracker.db.trackers[2].scopeSpecID)
        assert.equals("MAGE", AuraTracker.db.trackers[2].scopeClassFile)
        assert.equals("DAMAGER", AuraTracker.db.trackers[2].scopeRole)
        assert.equals(105, select(2, AuraTracker:GetActivationScope(id)))
        assert.equals(105, AuraTracker.db.trackers[1].scopeSpecID)
    end)

    it("AppliesToPlayer reads only the field corresponding to scopeType", function()
        local context = { classFile = "DRUID", specializationId = 105, role = "HEALER" }
        assert.is_true(Activation.AppliesToPlayer({
            scopeType = Activation.ALWAYS,
            scopeSpecID = 62,
            scopeClassFile = "MAGE",
            scopeRole = "TANK",
        }, context))
        assert.is_true(Activation.AppliesToPlayer({
            scopeType = Activation.SPEC,
            scopeSpecID = 105,
            scopeClassFile = "MAGE",
            scopeRole = "TANK",
        }, context))
        assert.is_false(Activation.AppliesToPlayer({
            scopeType = Activation.SPEC,
            scopeSpecID = 102,
            scopeClassFile = "DRUID",
            scopeRole = "HEALER",
        }, context))
        assert.is_true(Activation.AppliesToPlayer({
            scopeType = Activation.CLASS,
            scopeSpecID = 62,
            scopeClassFile = "DRUID",
            scopeRole = "TANK",
        }, context))
        assert.is_false(Activation.AppliesToPlayer({
            scopeType = Activation.CLASS,
            scopeSpecID = 105,
            scopeClassFile = "MAGE",
            scopeRole = "HEALER",
        }, context))
        assert.is_true(Activation.AppliesToPlayer({
            scopeType = Activation.ROLE,
            scopeSpecID = 62,
            scopeClassFile = "MAGE",
            scopeRole = "HEALER",
        }, context))
        assert.is_false(Activation.AppliesToPlayer({
            scopeType = Activation.ROLE,
            scopeSpecID = 105,
            scopeClassFile = "DRUID",
            scopeRole = "TANK",
        }, context))
    end)

    it("preserves saved dimension values when switching scopeType", function()
        local id = AuraTracker:AddTracker()
        AuraTracker:SetScopeSpecID(id, 62)
        AuraTracker:SetScopeClassFile(id, "WARRIOR")
        AuraTracker:SetScopeRole(id, "TANK")

        AuraTracker:SetScopeType(id, Activation.CLASS)
        assert.equals(Activation.CLASS, AuraTracker:GetScopeType(id))
        assert.equals("WARRIOR", AuraTracker:GetScopeClassFile(id))
        assert.equals(62, AuraTracker:GetScopeSpecID(id))

        AuraTracker:SetScopeType(id, Activation.ALWAYS)
        assert.equals(Activation.ALWAYS, AuraTracker:GetScopeType(id))
        assert.equals(62, AuraTracker:GetScopeSpecID(id))
        assert.equals("WARRIOR", AuraTracker:GetScopeClassFile(id))
        assert.equals("TANK", AuraTracker:GetScopeRole(id))

        AuraTracker:SetScopeType(id, Activation.SPEC)
        assert.equals(Activation.SPEC, AuraTracker:GetScopeType(id))
        assert.equals(62, AuraTracker:GetScopeSpecID(id))
    end)

    it("derives missing class from scopeSpecID instead of overwriting with current player class", function()
        local id = AuraTracker:AddTracker()
        local tracker = AuraTracker.db.trackers[1]
        tracker.scopeType = Activation.SPEC
        tracker.scopeSpecID = 62
        tracker.scopeClassFile = nil
        tracker.scopeRole = nil

        -- Current player is DRUID (Restoration / HEALER), tracker is Arcane Mage (62 / DAMAGER).
        AuraTracker:SetScopeType(id, Activation.CLASS)
        assert.equals("MAGE", AuraTracker:GetScopeClassFile(id))
        assert.equals(62, AuraTracker:GetScopeSpecID(id))

        AuraTracker:SetScopeType(id, Activation.ROLE)
        assert.equals("DAMAGER", AuraTracker:GetScopeRole(id))
        assert.equals("MAGE", AuraTracker:GetScopeClassFile(id))
        assert.equals(62, AuraTracker:GetScopeSpecID(id))
    end)

    it("derives missing spec from scopeClassFile when switching from class to spec", function()
        local id = AuraTracker:AddTracker()
        local tracker = AuraTracker.db.trackers[1]
        tracker.scopeType = Activation.CLASS
        tracker.scopeClassFile = "MAGE"
        tracker.scopeSpecID = nil

        AuraTracker:SetScopeType(id, Activation.SPEC)
        assert.equals(62, AuraTracker:GetScopeSpecID(id))
    end)

    it("normalizes unmigrated legacy activationScope and activationTarget fields", function()
        local legacy = { activationScope = "specialization", activationTarget = 62 }
        Activation.Normalize(legacy)
        assert.equals(Activation.SPEC, legacy.scopeType)
        assert.equals(62, legacy.scopeSpecID)
        assert.is_nil(legacy.scopeClassFile)
        assert.is_nil(legacy.activationScope)
        assert.is_nil(legacy.activationTarget)
    end)

    it("keeps inactive auras in the saved list when the scope does not match", function()
        local id = AuraTracker:AddTracker()
        AuraTracker:SetEnabled(true)
        AuraTracker:SetSpellIds(id, { 774 })
        AuraTracker:SetActivationScope(id, Activation.SPEC, 102)
        assert.is_false(AuraTracker:ShouldTrack(id))
        assert.same({ id }, AuraTracker:GetTrackerIds())
        local scope, target = AuraTracker:GetActivationScope(id)
        assert.equals(Activation.SPEC, scope)
        assert.equals(102, target)
    end)

    it("does not rewrite saved scopes when the specialization changes", function()
        local id = AuraTracker:AddTracker()
        AuraTracker:SetActivationScope(id, Activation.SPEC, 105)
        AuraTracker:SetEnabled(true)
        AuraTracker:SetSpellIds(id, { 774 })

        local notifications = 0
        function AuraTracker:OnTrackerChanged(trackerId)
            assert.is_nil(trackerId)
            notifications = notifications + 1
        end
        AuraTracker:ListenForPlayerContext()

        Player.SetContextForTests({
            specializationId = 104,
            role = "TANK",
        })
        Player.FireChanged()

        local scope, target = AuraTracker:GetActivationScope(id)
        assert.equals(Activation.SPEC, scope)
        assert.equals(105, target)
        assert.is_false(AuraTracker:ShouldTrack(id))
        assert.equals(1, notifications)
    end)

    it("refreshes when entering the world so late specialization context activates trackers", function()
        local Instance = ns.Api.Instance
        local Timer = ns.Api.Timer
        local id = AuraTracker:AddTracker()
        AuraTracker:SetEnabled(true)
        AuraTracker:SetSpellIds(id, { 774 })
        AuraTracker:SetActivationScope(id, Activation.SPEC, 64)

        Player.ClearContextForTests({ "specializationId" })
        assert.is_nil(Player.GetSpecializationId())
        assert.is_false(AuraTracker:ShouldTrack(id))
        local scope, target = AuraTracker:GetActivationScope(id)
        assert.equals(Activation.SPEC, scope)
        assert.equals(64, target)

        local notifications = 0
        function AuraTracker:OnTrackerChanged(trackerId)
            assert.is_nil(trackerId)
            notifications = notifications + 1
        end
        AuraTracker:ListenForPlayerContext()

        Player.SetContextForTests({
            specializationId = 64,
            role = "DAMAGER",
        })
        Instance.FireEnteringWorld()
        assert.equals(1, notifications)
        assert.is_true(AuraTracker:ShouldTrack(id))
        assert.equals(1, #Timer.pending)
        assert.equals(0, Timer.pending[1].due)

        Timer.RunPending()
        assert.equals(2, notifications)
    end)

    it("reactivates when switching back to a matching specialization", function()
        local id = AuraTracker:AddTracker()
        AuraTracker:SetEnabled(true)
        AuraTracker:SetSpellIds(id, { 774 })
        AuraTracker:SetActivationScope(id, Activation.SPEC, 102)

        Player.SetContextForTests({ specializationId = 102, role = "DAMAGER" })
        assert.is_true(AuraTracker:ShouldTrack(id))

        Player.SetContextForTests({ specializationId = 105, role = "HEALER" })
        assert.is_false(AuraTracker:ShouldTrack(id))
    end)

    it("filters by class when switching characters", function()
        local id = AuraTracker:AddTracker()
        AuraTracker:SetEnabled(true)
        AuraTracker:SetSpellIds(id, { 774 })
        AuraTracker:SetActivationScope(id, Activation.CLASS, "DRUID")
        assert.is_true(AuraTracker:ShouldTrack(id))

        Player.SetContextForTests({
            classFile = "MAGE",
            specializationId = 64,
            role = "DAMAGER",
            specializations = {
                { id = 62, name = "Arcane", role = "DAMAGER" },
                { id = 63, name = "Fire", role = "DAMAGER" },
                { id = 64, name = "Frost", role = "DAMAGER" },
            },
        })
        assert.is_false(AuraTracker:ShouldTrack(id))
        assert.equals("DRUID", select(2, AuraTracker:GetActivationScope(id)))
    end)

    it("filters by role independently of specialization ID", function()
        local id = AuraTracker:AddTracker()
        AuraTracker:SetEnabled(true)
        AuraTracker:SetSpellIds(id, { 774 })
        AuraTracker:SetActivationScope(id, Activation.ROLE, "HEALER")
        assert.is_true(AuraTracker:ShouldTrack(id))

        Player.SetContextForTests({ role = "TANK" })
        assert.equals(105, Player.GetSpecializationId())
        assert.is_false(AuraTracker:ShouldTrack(id))

        Player.SetContextForTests({ specializationId = 104 })
        assert.equals("TANK", Player.GetRole())
        assert.is_false(AuraTracker:ShouldTrack(id))

        Player.SetContextForTests({ role = "HEALER" })
        assert.equals(104, Player.GetSpecializationId())
        assert.is_true(AuraTracker:ShouldTrack(id))
        local scope, target = AuraTracker:GetActivationScope(id)
        assert.equals(Activation.ROLE, scope)
        assert.equals("HEALER", target)
    end)

    it("always-scoped auras stay active across specialization and class changes", function()
        local id = AuraTracker:AddTracker()
        AuraTracker:SetEnabled(true)
        AuraTracker:SetSpellIds(id, { 774 })
        AuraTracker:SetActivationScope(id, Activation.ALWAYS, nil)
        assert.is_true(AuraTracker:ShouldTrack(id))

        Player.SetContextForTests({
            classFile = "WARRIOR",
            specializationId = 71,
            role = "DAMAGER",
        })
        assert.is_true(AuraTracker:ShouldTrack(id))
        assert.equals(Activation.ALWAYS, AuraTracker:GetActivationScope(id))
        assert.is_nil(select(2, AuraTracker:GetActivationScope(id)))
    end)

    it("rejects invalid scope targets and unchanged sets do not notify", function()
        local id = AuraTracker:AddTracker()
        local calls = 0
        function AuraTracker:OnTrackerChanged()
            calls = calls + 1
        end
        local tracker = AuraTracker.db.trackers[1]
        assert.is_false(pcall(AuraTracker.SetActivationScope, AuraTracker, id, "nope", nil))
        assert.equals(Activation.SPEC, tracker.scopeType)
        assert.equals(105, tracker.scopeSpecID)
        assert.is_false(pcall(AuraTracker.SetActivationScope, AuraTracker, id, Activation.SPEC, 0))
        assert.equals(Activation.SPEC, tracker.scopeType)
        assert.equals(105, tracker.scopeSpecID)
        assert.is_false(pcall(AuraTracker.SetActivationScope, AuraTracker, id, Activation.ROLE, "NONE"))
        assert.equals(Activation.SPEC, tracker.scopeType)
        assert.equals(105, tracker.scopeSpecID)
        AuraTracker:SetActivationScope(id, Activation.SPEC, 105)
        assert.equals(0, calls)
        AuraTracker:SetActivationScope(id, Activation.CLASS, "DRUID")
        assert.equals(1, calls)
    end)

    it("exposes activation options for the current character", function()
        local options = AuraTracker.GetActivationOptions()
        assert.equals("DRUID", options.classFile)
        assert.equals(4, #options.specializations)
        assert.equals(102, options.specializations[1].id)
        assert.same({ "TANK", "HEALER", "DAMAGER" }, options.roles)
    end)

    it("formats activation scope labels for the list UI", function()
        local id = AuraTracker:AddTracker()
        assert.equals("Restoration", AuraTracker:GetActivationScopeLabel(id))
        AuraTracker:SetActivationScope(id, Activation.ALWAYS, nil)
        assert.equals(ns.L.AURA_TRACKER_SCOPE_ALWAYS, AuraTracker:GetActivationScopeLabel(id))
        AuraTracker:SetActivationScope(id, Activation.CLASS, "MAGE")
        assert.equals("Mage", AuraTracker:GetActivationScopeLabel(id))
        AuraTracker:SetActivationScope(id, Activation.ROLE, "HEALER")
        assert.equals(ns.L.ROLE_HEALER, AuraTracker:GetActivationScopeLabel(id))
        AuraTracker:SetActivationScope(id, Activation.SPEC, 64)
        assert.equals("Frost", AuraTracker:GetActivationScopeLabel(id))
    end)
end)
