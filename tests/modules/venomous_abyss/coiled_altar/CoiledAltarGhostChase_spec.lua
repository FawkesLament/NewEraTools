local Loader = require("helpers.loader")

local VIGNETTE_UI_PATH = "modules/venomous_abyss/coiled_altar/ui/GhostChaseVignette.lua"

describe("CoiledAltar ghost chase", function()
    local ns, Module, Internals, Detector, Encounter, EncounterTimeline, Spell, Timer, Instance, Combat, Client, GameEvents
    local savedGlobals
    local phaseHosts
    local containers
    local createdAlerts
    local addedSounds
    local removedSounds
    local nextSoundID
    local soundRestricted

    local function EnterRoom(name, instanceID)
        Instance.info.instanceID = instanceID == nil and 3004 or instanceID
        Instance.subZoneText = name or "The Coiled Altar"
        Instance.FireZoneChangedIndoors()
    end

    local function LeaveRoom()
        Instance.info.instanceID = 3004
        Instance.subZoneText = ""
        Instance.FireZoneChangedIndoors()
    end

    local function StartEncounter(difficultyID)
        Encounter.FireStart(
            Module.ENCOUNTER_ID,
            "The Coiled Altar",
            difficultyID or Instance.DIFFICULTY_MYTHIC_RAID,
            20
        )
    end

    local function EndEncounter(difficultyID)
        Encounter.FireEnd(
            Module.ENCOUNTER_ID,
            "The Coiled Altar",
            difficultyID or Instance.DIFFICULTY_MYTHIC_RAID,
            20,
            1
        )
    end

    local function FireEncounterAdded(id, overrides)
        local eventInfo = {
            id = id,
            source = EncounterTimeline.EVENT_SOURCE_ENCOUNTER,
            duration = 10,
            spellID = 12345,
        }
        if overrides then
            for key, value in pairs(overrides) do
                eventInfo[key] = value
            end
        end
        EncounterTimeline.FireEventAdded(eventInfo)
    end

    local function EnterP2()
        Timer.Advance(5)
        FireEncounterAdded(70, { duration = 70 })
    end

    local function EnterI2()
        EncounterTimeline.SetEventsForTests(nil)
        Spell.FireChannelStart("boss2")
    end

    local function EnterP3()
        EnterP2()
        EnterI2()
        FireEncounterAdded(11)
        Timer.Advance(0.003)
        FireEncounterAdded(12)
        Timer.Advance(0.003)
        FireEncounterAdded(13)
        Timer.Advance(0.003)
        FireEncounterAdded(14)
    end

    local function FakeRegion()
        local region = { shown = true }
        function region:Hide()
            self.shown = false
        end
        function region:Show()
            self.shown = true
        end
        return region
    end

    local function FakeAuraButton()
        local button = {
            mouseEnabled = true,
            Icon = FakeRegion(),
            Border = FakeRegion(),
            DebuffBorder = FakeRegion(),
            Overlay = FakeRegion(),
            Count = FakeRegion(),
            Cooldown = FakeRegion(),
            Duration = FakeRegion(),
        }
        function button:EnableMouse(enabled)
            self.mouseEnabled = enabled == true
        end
        return button
    end

    local function FakePhaseHost(parent)
        local host = {
            parent = parent,
            shown = true,
        }
        function host:SetFrameStrata(strata)
            self.strata = strata
        end
        function host:EnableMouse(enabled)
            self.mouseEnabled = enabled == true
        end
        function host:SetSize(width, height)
            self.width = width
            self.height = height
        end
        function host:ClearAllPoints() end
        function host:SetPoint() end
        function host:Show()
            self.shown = true
        end
        function host:Hide()
            self.shown = false
        end
        function host:SetShown(shown)
            self.shown = shown == true
        end
        function host:IsShown()
            return self.shown == true
        end
        phaseHosts[#phaseHosts + 1] = host
        return host
    end

    local function FakeAuraContainer(parent)
        local frame = {
            parent = parent,
            shown = true,
            enabled = false,
            unit = nil,
            showDebuffs = nil,
            showBuffs = nil,
            maxLineSize = nil,
            groups = {},
            groupEnabled = {},
            updateCount = 0,
        }
        function frame:SetFrameStrata(strata)
            self.strata = strata
        end
        function frame:EnableMouse(enabled)
            self.mouseEnabled = enabled == true
        end
        function frame:SetSize(width, height)
            self.width = width
            self.height = height
        end
        function frame:ClearAllPoints() end
        function frame:SetPoint() end
        function frame:Show()
            self.shown = true
        end
        function frame:Hide()
            self.shown = false
        end
        function frame:SetShowDebuffs(value)
            self.showDebuffs = value
        end
        function frame:SetShowBuffs(value)
            self.showBuffs = value
        end
        function frame:SetFlowLayoutMaximumLineSize(size)
            self.maxLineSize = size
        end
        function frame:SetUnit(unit)
            self.unit = unit
        end
        function frame:SetEnabled(enabled)
            self.enabled = enabled == true
        end
        function frame:UpdateAllAuras()
            self.updateCount = self.updateCount + 1
        end
        function frame:AddAuraGroup(key, filter, options)
            self.groups[key] = {
                filter = filter,
                options = options,
            }
            self.groupEnabled[key] = true
        end
        function frame:SetAuraGroupEnabled(key, enabled)
            self.groupEnabled[key] = enabled == true
        end
        containers[#containers + 1] = frame
        return frame
    end

    local function AttachVignetteUi()
        phaseHosts = {}
        containers = {}
        createdAlerts = {}
        addedSounds = {}
        removedSounds = {}
        nextSoundID = 0
        soundRestricted = false
        savedGlobals = {
            CreateFrame = CreateFrame,
            UIParent = UIParent,
            C_AddOns = C_AddOns,
            C_UnitAuras = C_UnitAuras,
            C_RestrictedActions = C_RestrictedActions,
            AuraContainerSortMethod = AuraContainerSortMethod,
            AuraContainerSortDirection = AuraContainerSortDirection,
        }
        UIParent = {}
        C_AddOns = {
            IsAddOnLoaded = function()
                return true
            end,
            LoadAddOn = function()
                return true
            end,
        }
        C_UnitAuras = {
            AddAuraSound = function(trigger, soundInfo)
                nextSoundID = nextSoundID + 1
                addedSounds[#addedSounds + 1] = {
                    id = nextSoundID,
                    trigger = trigger,
                    soundInfo = soundInfo,
                }
                return nextSoundID
            end,
            RemoveAuraSound = function(id)
                removedSounds[#removedSounds + 1] = id
            end,
        }
        C_RestrictedActions = {
            IsAddOnRestrictionActive = function()
                return soundRestricted == true
            end,
        }
        AuraContainerSortMethod = { Expiration = "Expiration" }
        AuraContainerSortDirection = { Normal = "Normal", Reverse = "Reverse" }
        CreateFrame = function(frameType, _, parent)
            if frameType == "Frame" then
                return FakePhaseHost(parent)
            end
            assert.equals("AuraContainer", frameType)
            return FakeAuraContainer(parent)
        end
        ns.VignetteAlert = {
            Create = function(parent, config)
                local alert = {
                    parent = parent,
                    config = config,
                    shown = false,
                    forbiddenAfterInit = false,
                    applyCount = 0,
                }
                function alert:Show()
                    assert.is_false(self.forbiddenAfterInit, "must not call Show on forbidden alert in combat")
                    self.shown = true
                end
                function alert:Hide()
                    assert.is_false(self.forbiddenAfterInit, "must not call Hide on forbidden alert in combat")
                    self.shown = false
                end
                function alert:SetShown(shown)
                    assert.is_false(self.forbiddenAfterInit, "must not call SetShown on forbidden alert in combat")
                    self.shown = shown == true
                end
                function alert:IsShown()
                    return self.shown == true
                end
                function alert:ApplyConfig(nextConfig)
                    if Combat.IsLockedDown() then
                        return false
                    end
                    self.config = nextConfig
                    self.applyCount = self.applyCount + 1
                    return true
                end
                createdAlerts[#createdAlerts + 1] = alert
                return alert
            end,
        }
        assert(loadfile(VIGNETTE_UI_PATH))("NewEraTools", ns)
    end

    before_each(function()
        ns = Loader.Load()
        ns.Modules.Start(ns.Database.Load(nil))
        Module = ns.Modules.Get("CoiledAltar")
        Internals = ns.Modules.Internals("CoiledAltar")
        Detector = Internals.PhaseDetector
        Encounter = ns.Api.Encounter
        EncounterTimeline = ns.Api.EncounterTimeline
        Spell = ns.Api.Spell
        Timer = ns.Api.Timer
        Instance = ns.Api.Instance
        Combat = ns.Api.Combat
        Client = ns.Api.Client
        GameEvents = ns.Api.GameEvents
        AttachVignetteUi()
        Module:ListenForEncounter()
        Module:ListenForGhostChase()
    end)

    after_each(function()
        if savedGlobals then
            CreateFrame = savedGlobals.CreateFrame
            UIParent = savedGlobals.UIParent
            C_AddOns = savedGlobals.C_AddOns
            C_UnitAuras = savedGlobals.C_UnitAuras
            C_RestrictedActions = savedGlobals.C_RestrictedActions
            AuraContainerSortMethod = savedGlobals.AuraContainerSortMethod
            AuraContainerSortDirection = savedGlobals.AuraContainerSortDirection
            savedGlobals = nil
        end
    end)

    it("binds the AuraContainer upon entering the boss room before combat begins", function()
        assert.equals(0, #containers)
        Module:SetGhostChaseReminderEnabled(true)
        assert.equals(0, #containers)

        EnterRoom("The Coiled Altar")
        assert.equals(1, #containers)
        local container = containers[1]
        assert.equals("player", container.unit)
        assert.is_true(container.showDebuffs)
        assert.is_false(container.showBuffs)
        assert.equals(1, container.maxLineSize)
        assert.is_true(container.enabled)
        assert.is_true(container.shown)

        local group = container.groups.CoiledAltarGhostChase
        assert.equals("table", type(group))
        assert.equals("HARMFUL|!PLAYER|!CROWD_CONTROL|IMPORTANT", group.filter)
        assert.equals(1, group.options.maxFrameCount)
        assert.is_nil(group.options.perRow)
        assert.equals("Expiration", group.options.sortMethod)
        assert.equals("Reverse", group.options.sortDirection)
        assert.same({
            isBossAura = true,
            isBossOrRoleAura = true,
            isFromPlayerOrPlayerPet = false,
        }, group.options.candidateFilters)
        assert.is_true(container.groupEnabled.CoiledAltarGhostChase)
    end)

    it("hides native button visuals and activates the VignetteAlert only in P2 and P3", function()
        Module:SetGhostChaseReminderEnabled(true)
        EnterRoom("盘卷祭坛")

        local container = containers[1]
        local button = FakeAuraButton()
        container.groups.CoiledAltarGhostChase.options.initializeFrame(button)

        assert.is_false(button.mouseEnabled)
        assert.is_false(button.Icon.shown)
        assert.is_false(button.Border.shown)
        assert.is_false(button.DebuffBorder.shown)
        assert.is_false(button.Overlay.shown)
        assert.is_false(button.Count.shown)
        assert.is_false(button.Cooldown.shown)
        assert.is_false(button.Duration.shown)

        assert.equals(1, #createdAlerts)
        local alert = createdAlerts[1]
        local host = phaseHosts[1]
        assert.equals(host, container.parent)
        assert.equals(button, alert.parent)
        -- Alert is shown once inside initializeFrame; engine locks button+alert afterwards.
        assert.is_true(alert:IsShown())
        alert.forbiddenAfterInit = true
        assert.is_false(host:IsShown())

        StartEncounter()
        assert.equals("P1", Detector.GetPhase())
        assert.is_false(host:IsShown())

        EnterP2()
        assert.equals("P2", Detector.GetPhase())
        assert.is_true(host:IsShown())

        EnterI2()
        assert.equals("I2", Detector.GetPhase())
        assert.is_false(host:IsShown())

        FireEncounterAdded(11)
        Timer.Advance(0.003)
        FireEncounterAdded(12)
        Timer.Advance(0.003)
        FireEncounterAdded(13)
        Timer.Advance(0.003)
        FireEncounterAdded(14)
        assert.equals("P3", Detector.GetPhase())
        assert.is_true(host:IsShown())

        EndEncounter()
        assert.is_false(host:IsShown())
    end)

    it("activates on all raid difficulties, not only Mythic", function()
        Module:SetGhostChaseReminderEnabled(true)
        EnterRoom("The Coiled Altar")
        local button = FakeAuraButton()
        containers[1].groups.CoiledAltarGhostChase.options.initializeFrame(button)
        local host = phaseHosts[1]
        createdAlerts[1].forbiddenAfterInit = true

        StartEncounter(Instance.DIFFICULTY_HEROIC_RAID)
        EnterP2()
        assert.is_true(host:IsShown())
        EndEncounter(Instance.DIFFICULTY_HEROIC_RAID)
        assert.is_false(host:IsShown())

        StartEncounter(14)
        EnterP3()
        assert.is_true(host:IsShown())
        EndEncounter(14)
        assert.is_false(host:IsShown())
    end)

    it("hides immediately in combat when toggled off and defers unbinding until combat ends", function()
        Module:SetGhostChaseReminderEnabled(true)
        EnterRoom("The Coiled Altar")
        local container = containers[1]
        local host = phaseHosts[1]
        local button = FakeAuraButton()
        container.groups.CoiledAltarGhostChase.options.initializeFrame(button)
        createdAlerts[1].forbiddenAfterInit = true

        StartEncounter()
        Combat.FireEnter()
        EnterP2()
        assert.is_true(host:IsShown())

        Module:SetGhostChaseReminderEnabled(false)
        assert.is_false(host:IsShown())
        assert.is_true(container.enabled)

        Combat.FireLeave()
        assert.is_false(container.enabled)
        assert.is_false(container.groupEnabled.CoiledAltarGhostChase)
        assert.is_false(container.shown)
        EndEncounter()
    end)

    it("propagates vignette color, intensity, and frequency updates to the live alert", function()
        Module:SetGhostChaseReminderEnabled(true)
        EnterRoom("The Coiled Altar")
        local button = FakeAuraButton()
        containers[1].groups.CoiledAltarGhostChase.options.initializeFrame(button)
        local alert = createdAlerts[1]

        Module:SetGhostChaseVignetteColor({ r = 0.2, g = 0.8, b = 0.4 })
        Module:SetGhostChaseVignetteMaxAlpha(0.5)
        Module:SetGhostChaseVignetteFrequency(2.0)

        assert.same({ r = 0.2, g = 0.8, b = 0.4 }, alert.config.color)
        assert.equals(0.5, alert.config.vignette.maxAlpha)
        assert.equals(0.25, alert.config.vignette.pulseDuration)
    end)

    it("unbinds when leaving the room and rebinds cleanly on re-entry without duplicating containers", function()
        Module:SetGhostChaseReminderEnabled(true)
        EnterRoom("The Coiled Altar")
        assert.equals(1, #containers)
        assert.is_true(containers[1].enabled)

        LeaveRoom()
        assert.is_false(containers[1].enabled)
        assert.is_false(containers[1].shown)

        EnterRoom("The Coiled Altar")
        assert.equals(1, #containers)
        assert.is_true(containers[1].enabled)
        assert.is_true(containers[1].shown)
    end)

    it("registers AddAuraSound for debuff 1285911 when the locale ships audio and removes it on leave", function()
        Module:SetGhostChaseReminderEnabled(true)
        assert.equals(0, #addedSounds)

        EnterRoom("The Coiled Altar")
        assert.equals(1, #addedSounds)
        assert.equals(0, addedSounds[1].trigger)
        assert.equals(1285911, addedSounds[1].soundInfo.spellID)
        assert.equals("player", addedSounds[1].soundInfo.unitToken)
        assert.equals(
            "Interface\\AddOns\\NewEraTools\\media\\audio\\zhCN_watch_your_ghost.mp3",
            addedSounds[1].soundInfo.soundFileName
        )

        LeaveRoom()
        assert.same({ 1 }, removedSounds)
    end)

    it("does not register AddAuraSound when the current locale has no audio file", function()
        Client.locale = "enUS"
        Module:SetGhostChaseReminderEnabled(true)
        EnterRoom("The Coiled Altar")
        assert.equals(0, #addedSounds)
        assert.equals(0, #removedSounds)
    end)

    it("defers RemoveAuraSound while restricted and completes when restrictions lift", function()
        Module:SetGhostChaseReminderEnabled(true)
        EnterRoom("The Coiled Altar")
        assert.equals(1, #addedSounds)

        soundRestricted = true
        Module:SetGhostChaseReminderEnabled(false)
        assert.equals(0, #removedSounds)

        soundRestricted = false
        GameEvents.Fire("ADDON_RESTRICTION_STATE_CHANGED")
        assert.same({ 1 }, removedSounds)
    end)
end)
