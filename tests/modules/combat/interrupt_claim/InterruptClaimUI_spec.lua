local Loader = require("helpers.loader")

local UI_PATH = "modules/combat/interrupt_claim/InterruptClaimUI.lua"
local MACRO = "/clearfocus [@mouseover,noexists]\n/focus [@mouseover,exists]"

describe("InterruptClaim UI", function()
    local ns, InterruptClaim, Binding, Combat, UnitFrame, originalCreateFrame
    local created
    local createCount
    local section

    local function FakeButton(name)
        local frame = {
            name = name,
            parent = true,
            shown = true,
            attributes = {},
            clicks = nil,
            mouseEnabled = true,
        }
        function frame:RegisterForClicks(...)
            self.clicks = { ... }
        end
        function frame:SetAttribute(key, value)
            self.attributes[key] = value
        end
        function frame:GetAttribute(key)
            return self.attributes[key]
        end
        function frame:EnableMouse(enabled)
            self.mouseEnabled = enabled == true
        end
        function frame:Hide()
            self.shown = false
        end
        function frame:SetParent(parent)
            self.parent = parent
        end
        function frame:GetName()
            return self.name
        end
        return frame
    end

    local function AttachUi()
        created = nil
        createCount = 0
        section = nil
        ns.MainPanel = {
            RegisterSection = function(_, def)
                section = def
            end,
        }
        ns.Checkbox = {
            Create = function()
                local box = FakeButton()
                function box:SetChecked() end
                function box:GetChecked()
                    return false
                end
                function box:SetScript() end
                function box:SetHitRectInsets() end
                function box:SetPoint() end
                return box
            end,
        }
        CreateFrame = function(frameType, name, _, template)
            createCount = createCount + 1
            created = FakeButton(name)
            created.frameType = frameType
            created.template = template
            return created
        end
        assert(loadfile(UI_PATH))(Loader.ADDON_NAME, ns)
        InterruptClaim:OnEnable()
    end

    before_each(function()
        originalCreateFrame = CreateFrame
        ns = Loader.Load()
        ns.Modules.Start(ns.Database.Load(nil))
        InterruptClaim = ns.Modules.Get("InterruptClaim")
        Binding = ns.Api.Binding
        Combat = ns.Api.Combat
        UnitFrame = ns.Api.UnitFrame
        AttachUi()
    end)

    after_each(function()
        CreateFrame = originalCreateFrame
    end)

    it("registers a combat page with a header toggle", function()
        assert.equals(ns.L.INTERRUPT_CLAIM_TITLE, section.title)
        assert.equals(ns.PanelGroups.COMBAT, section.group)
        assert.equals(ns.L.INTERRUPT_CLAIM_SUBTITLE, section.subtitle)
        assert.is_false(section.enabled)
        assert.equals("function", type(section.onEnabledChanged))
        assert.equals("function", type(section.build))
    end)

    it("does not create a click button or hook unit frame creation while disabled", function()
        assert.equals(0, createCount)
        assert.is_nil(next(Binding.overrides))
        assert.equals(0, #UnitFrame.created)
    end)

    it("binds Shift+left-click to a hidden secure focus macro when enabled", function()
        InterruptClaim:SetEnabled(true)
        assert.equals(1, createCount)
        assert.equals("Button", created.frameType)
        assert.equals("SecureActionButtonTemplate", created.template)
        assert.equals(Loader.ADDON_NAME .. "InterruptClaim", created.name)
        assert.same({ "AnyDown", "AnyUp" }, created.clicks)
        assert.is_true(created.attributes.useOnKeyDown)
        assert.equals("macro", created.attributes.type)
        assert.equals(MACRO, created.attributes.macrotext)
        assert.is_false(created.mouseEnabled)
        assert.is_false(created.shown)
        local overrides = Binding.overrides[created]
        assert.equals(1, #overrides)
        assert.is_true(overrides[1].isPriority)
        assert.equals("SHIFT-BUTTON1", overrides[1].key)
        assert.equals(created.name, overrides[1].buttonName)
    end)

    it("removes the override and button when disabled", function()
        InterruptClaim:SetEnabled(true)
        local frame = created
        InterruptClaim:SetEnabled(false)
        assert.is_nil(Binding.overrides[frame])
        assert.is_false(frame.shown)
        assert.is_nil(frame.parent)
    end)

    it("reuses one named button across enable cycles", function()
        InterruptClaim:SetEnabled(true)
        InterruptClaim:SetEnabled(false)
        InterruptClaim:SetEnabled(true)
        assert.equals(1, createCount)
        assert.equals(1, #Binding.overrides[created])
    end)

    it("defers binding changes until combat lockdown ends", function()
        Combat.FireEnter()
        InterruptClaim:SetEnabled(true)
        assert.equals(0, createCount)
        Combat.FireLeave()
        assert.equals(1, createCount)
        assert.equals(1, #Binding.overrides[created])

        Combat.FireEnter()
        InterruptClaim:SetEnabled(false)
        assert.equals(1, #Binding.overrides[created])
        Combat.FireLeave()
        assert.is_nil(Binding.overrides[created])
    end)

    it("rebinds when the chosen click changes", function()
        InterruptClaim:SetEnabled(true)
        InterruptClaim:SetModifier(InterruptClaim.MODIFIER_CTRL)
        InterruptClaim:SetMouseButton(InterruptClaim.MOUSE_RIGHT)
        local overrides = Binding.overrides[created]
        assert.equals(1, #overrides)
        assert.equals("CTRL-BUTTON2", overrides[1].key)
    end)

    it("defers a click change until combat lockdown ends", function()
        InterruptClaim:SetEnabled(true)
        Combat.FireEnter()
        InterruptClaim:SetMouseButton(InterruptClaim.MOUSE_FORWARD)
        assert.equals("SHIFT-BUTTON1", Binding.overrides[created][1].key)
        Combat.FireLeave()
        assert.equals("SHIFT-BUTTON5", Binding.overrides[created][1].key)
    end)

    it("rewrites the macro when empty-click action changes", function()
        InterruptClaim:SetEnabled(true)
        InterruptClaim:SetEmptyClickAction(InterruptClaim.EMPTY_CLICK_NONE)
        assert.equals("/focus [@mouseover,exists]", created.attributes.macrotext)
        InterruptClaim:SetEmptyClickAction(InterruptClaim.EMPTY_CLICK_FOCUS_TARGET)
        assert.equals("/focus [@mouseover,exists][@target,exists]", created.attributes.macrotext)
        InterruptClaim:SetMarkEnabled(true)
        assert.equals("/focus [@mouseover,exists][@target,exists]\n/tm [@focus]1", created.attributes.macrotext)
        InterruptClaim:SetEmptyClickAction(InterruptClaim.EMPTY_CLICK_NONE)
        assert.equals(
            "/stopmacro [@mouseover,noexists]\n/focus [@mouseover,exists]\n/tm [@focus]1",
            created.attributes.macrotext
        )
        InterruptClaim:SetEmptyClickAction(InterruptClaim.EMPTY_CLICK_CLEAR_FOCUS)
        assert.equals(MACRO .. "\n/tm [@focus]1", created.attributes.macrotext)
    end)

    it("rewrites the macro when marking is turned on", function()
        InterruptClaim:SetEnabled(true)
        InterruptClaim:SetMarkEnabled(true)
        assert.equals(MACRO .. "\n/tm [@focus]1", created.attributes.macrotext)
        InterruptClaim:SetMarkIndex(3)
        assert.equals(MACRO .. "\n/tm [@focus]3", created.attributes.macrotext)
        InterruptClaim:SetPreventOverwrite(true)
        assert.equals(MACRO .. "\n/tm [@focus]~3", created.attributes.macrotext)
        InterruptClaim:SetAnnounceChannel(InterruptClaim.CHANNEL_PARTY)
        assert.equals(
            MACRO .. "\n/tm [@focus]~3\n/stopmacro [nogroup:party][@focus,noexists][group:raid]\n/p 我断{rt3}%f",
            created.attributes.macrotext
        )
        InterruptClaim:SetAnnounceMessage("我断{marker}")
        assert.equals(
            MACRO .. "\n/tm [@focus]~3\n/stopmacro [nogroup:party][@focus,noexists][group:raid]\n/p 我断{rt3}",
            created.attributes.macrotext
        )
        InterruptClaim:SetAnnounceChannel(InterruptClaim.CHANNEL_SAY)
        assert.equals(
            MACRO .. "\n/tm [@focus]~3\n/stopmacro [nogroup:party][@focus,noexists][group:raid]\n/s 我断{rt3}",
            created.attributes.macrotext
        )
        InterruptClaim:SetAnnounceMessage("")
        assert.equals(MACRO .. "\n/tm [@focus]~3", created.attributes.macrotext)
        assert.equals(1, #Binding.overrides[created])
    end)

    it("defers a marker change until combat lockdown ends", function()
        InterruptClaim:SetEnabled(true)
        Combat.FireEnter()
        InterruptClaim:SetMarkEnabled(true)
        assert.equals(MACRO, created.attributes.macrotext)
        Combat.FireLeave()
        assert.equals(MACRO .. "\n/tm [@focus]1", created.attributes.macrotext)
    end)

    local function UnitButton(name)
        local frame = FakeButton(name)
        frame.protected = true
        return frame
    end

    it("sets shift-left-click to focus on unit frames without changing unmodified targeting", function()
        local player = UnitButton("PlayerFrame")
        player.attributes["*type1"] = "target"
        player.attributes.type1 = "target"
        UnitFrame.frames[1] = player
        InterruptClaim:SetEnabled(true)
        assert.equals("focus", player.attributes["shift-type1"])
        assert.is_nil(player.attributes["shift-macrotext1"])
        assert.equals("shift-type1", player.attributes["neweratools-interruptclaim"])
        assert.equals("target", player.attributes.type1)
        assert.equals("target", player.attributes["*type1"])
        assert.equals(1, #Binding.overrides[created])
        assert.equals("SHIFT-BUTTON1", Binding.overrides[created][1].key)
    end)

    it("skips a unit frame that already has that modified click", function()
        local player = UnitButton("PlayerFrame")
        player.attributes["shift-type1"] = "spell"
        UnitFrame.frames[1] = player
        InterruptClaim:SetEnabled(true)
        assert.equals("spell", player.attributes["shift-type1"])
        assert.is_nil(player.attributes["neweratools-interruptclaim"])
    end)

    it("configures ClickCastFrames and compact frames that appear after login", function()
        local elv = UnitButton("ElvUF_PartyGroup1UnitButton1")
        UnitFrame.frames[1] = elv
        InterruptClaim:SetEnabled(true)
        assert.equals("focus", elv.attributes["shift-type1"])

        local raid = UnitButton("CompactRaidFrame1")
        UnitFrame.FireCreated(raid)
        assert.equals("focus", raid.attributes["shift-type1"])
        assert.equals("shift-type1", raid.attributes["neweratools-interruptclaim"])
    end)

    it("does not configure nameplates or unprotected frames", function()
        local plate = UnitButton("NamePlate1")
        plate.nameplate = true
        local insecure = UnitButton("SomeFrame")
        insecure.protected = false
        UnitFrame.frames[1] = plate
        UnitFrame.frames[2] = insecure
        InterruptClaim:SetEnabled(true)
        UnitFrame.FireCreated(plate)
        UnitFrame.FireCreated(insecure)
        assert.is_nil(plate.attributes["shift-type1"])
        assert.is_nil(insecure.attributes["shift-type1"])
    end)

    it("defers unit-frame attributes until combat lockdown ends", function()
        local player = UnitButton("PlayerFrame")
        UnitFrame.frames[1] = player
        Combat.FireEnter()
        InterruptClaim:SetEnabled(true)
        assert.is_nil(player.attributes["shift-type1"])
        local raid = UnitButton("CompactRaidFrame1")
        UnitFrame.FireCreated(raid)
        assert.is_nil(raid.attributes["shift-type1"])
        Combat.FireLeave()
        assert.equals("focus", player.attributes["shift-type1"])
        assert.equals("focus", raid.attributes["shift-type1"])
    end)

    it("clears unit-frame attributes when disabled and when the click changes", function()
        local player = UnitButton("PlayerFrame")
        UnitFrame.frames[1] = player
        InterruptClaim:SetEnabled(true)
        InterruptClaim:SetModifier(InterruptClaim.MODIFIER_CTRL)
        assert.is_nil(player.attributes["shift-type1"])
        assert.equals("focus", player.attributes["ctrl-type1"])
        InterruptClaim:SetEnabled(false)
        assert.is_nil(player.attributes["ctrl-type1"])
        assert.is_nil(player.attributes["neweratools-interruptclaim"])
    end)

    it("does not take over another addon's binding when the click changes", function()
        local player = UnitButton("PlayerFrame")
        player.attributes["ctrl-type1"] = "spell"
        UnitFrame.frames[1] = player
        InterruptClaim:SetEnabled(true)
        assert.equals("focus", player.attributes["shift-type1"])
        InterruptClaim:SetModifier(InterruptClaim.MODIFIER_CTRL)
        assert.is_nil(player.attributes["shift-type1"])
        assert.equals("spell", player.attributes["ctrl-type1"])
        assert.is_nil(player.attributes["neweratools-interruptclaim"])
    end)

    local function RosterRescan()
        ns.Api.Group.FireRosterChanged()
        ns.Api.Timer.RunPending()
    end

    local function CountWalks()
        local count = { walks = 0 }
        local forEach = UnitFrame.ForEach
        UnitFrame.ForEach = function(handler)
            count.walks = count.walks + 1
            forEach(handler)
        end
        return count
    end

    it("picks up unnotified frames on the next frame after a roster change, then verifies later", function()
        local Timer = ns.Api.Timer
        InterruptClaim:SetEnabled(true)
        local cell = UnitButton("DFPartyFrame1")
        UnitFrame.frames[1] = cell
        ns.Api.Group.FireRosterChanged()
        ns.Api.Group.FireRosterChanged()
        assert.is_nil(cell.attributes["shift-type1"])
        assert.equals(2, #Timer.pending)
        Timer.Advance(0)
        assert.equals("focus", cell.attributes["shift-type1"])
        assert.equals(1, #Timer.pending)
        cell.attributes["shift-type1"] = ""
        Timer.Advance(4)
        assert.equals("focus", cell.attributes["shift-type1"])
    end)

    it("ignores role and leader changes and skips rescans while disabled", function()
        local Timer = ns.Api.Timer
        ns.Api.Group.FireRosterChanged()
        assert.equals(0, #Timer.pending)
        InterruptClaim:SetEnabled(true)
        ns.Api.Group.FireChanged()
        assert.equals(0, #Timer.pending)
    end)

    it("rewrites nothing when a pass finds the frame already configured", function()
        local cell = UnitButton("DFPartyFrame1")
        UnitFrame.frames[1] = cell
        InterruptClaim:SetEnabled(true)
        local writes = 0
        local set = cell.SetAttribute
        cell.SetAttribute = function(self, key, value)
            writes = writes + 1
            set(self, key, value)
        end
        RosterRescan()
        assert.equals(0, writes)
        assert.equals("focus", cell.attributes["shift-type1"])
    end)

    it("skips the unit-frame walk when combat ends with nothing queued", function()
        UnitFrame.frames[1] = UnitButton("PlayerFrame")
        InterruptClaim:SetEnabled(true)
        local count = CountWalks()
        Combat.FireEnter()
        Combat.FireLeave()
        assert.equals(0, count.walks)
    end)

    describe("during an encounter", function()
        local savedInstanceEncounter
        local inProgress

        before_each(function()
            savedInstanceEncounter = _G.C_InstanceEncounter
            inProgress = false
            _G.C_InstanceEncounter = {
                IsEncounterInProgress = function()
                    return inProgress
                end,
            }
        end)

        after_each(function()
            _G.C_InstanceEncounter = savedInstanceEncounter
        end)

        it("defers roster rescans while out of lockdown and runs one pass after the encounter ends", function()
            local Timer = ns.Api.Timer
            InterruptClaim:SetEnabled(true)
            local count = CountWalks()
            inProgress = true
            local cell = UnitButton("DFRaidFrame1")
            UnitFrame.frames[1] = cell
            for _ = 1, 5 do
                ns.Api.Group.FireRosterChanged()
            end
            Combat.FireLeave()
            assert.equals(0, #Timer.pending)
            assert.equals(0, count.walks)
            assert.is_nil(cell.attributes["shift-type1"])

            ns.Api.Encounter.FireEnd(1, "Boss", 16, 20, 1)
            Timer.RunPending()
            assert.equals(1, count.walks)
            assert.equals("focus", cell.attributes["shift-type1"])
            Combat.FireLeave()
            assert.equals(1, count.walks)
        end)

        it("does nothing at encounter end when nothing was deferred", function()
            InterruptClaim:SetEnabled(true)
            local count = CountWalks()
            ns.Api.Encounter.FireEnd(1, "Boss", 16, 20, 1)
            ns.Api.Timer.RunPending()
            assert.equals(0, count.walks)
        end)
    end)

    it("releases a frame once the walk stops reporting it", function()
        local cell = UnitButton("ElvUF_Party1")
        UnitFrame.frames[1] = cell
        InterruptClaim:SetEnabled(true)
        assert.equals("focus", cell.attributes["shift-type1"])
        UnitFrame.frames[1] = nil
        RosterRescan()
        assert.is_nil(cell.attributes["shift-type1"])
        assert.is_nil(cell.attributes["neweratools-interruptclaim"])
    end)

    -- Mirrors DandersFrames' ClearBlizzardClickCastFromFrame suppression pass.
    local function BlankModifierClicks(frame)
        frame:SetAttribute("type1", "")
        for _, mod in ipairs({ "shift-", "ctrl-", "alt-", "shift-ctrl-" }) do
            frame:SetAttribute(mod .. "type1", "")
            frame:SetAttribute(mod .. "type2", "")
        end
    end

    it("restores a blanked click on the next pass, then undoes later blanks immediately", function()
        local target = UnitButton("EQOLUFTargetFrame")
        UnitFrame.frames[1] = target
        InterruptClaim:SetEnabled(true)
        BlankModifierClicks(target)
        assert.equals("", target.attributes["shift-type1"])
        RosterRescan()
        assert.equals("focus", target.attributes["shift-type1"])

        BlankModifierClicks(target)
        assert.equals("focus", target.attributes["shift-type1"])
        assert.equals("", target.attributes["ctrl-type1"])

        InterruptClaim:SetMarkEnabled(true)
        BlankModifierClicks(target)
        target:SetAttribute("shift-macrotext1", nil)
        assert.equals("macro", target.attributes["shift-type1"])
        assert.equals(MACRO .. "\n/tm [@focus]1", target.attributes["shift-macrotext1"])
    end)

    it("does not hook frames that were never blanked", function()
        local cell = UnitButton("DFRaidFrame1")
        local set = cell.SetAttribute
        UnitFrame.frames[1] = cell
        InterruptClaim:SetEnabled(true)
        RosterRescan()
        assert.equals(set, cell.SetAttribute)
    end)

    it("yields to a real binding another addon writes later and does not reclaim it", function()
        local target = UnitButton("TargetFrame")
        UnitFrame.frames[1] = target
        InterruptClaim:SetEnabled(true)
        target:SetAttribute("shift-type1", "spell")
        RosterRescan()
        assert.equals("spell", target.attributes["shift-type1"])
        assert.is_nil(target.attributes["neweratools-interruptclaim"])
        RosterRescan()
        assert.equals("spell", target.attributes["shift-type1"])
    end)

    it("yields immediately on a watched frame", function()
        local target = UnitButton("TargetFrame")
        UnitFrame.frames[1] = target
        InterruptClaim:SetEnabled(true)
        BlankModifierClicks(target)
        RosterRescan()
        target:SetAttribute("shift-type1", "spell")
        assert.equals("spell", target.attributes["shift-type1"])
        assert.is_nil(target.attributes["neweratools-interruptclaim"])
    end)

    it("leaves blanked clicks alone once disabled", function()
        local target = UnitButton("TargetFrame")
        UnitFrame.frames[1] = target
        InterruptClaim:SetEnabled(true)
        BlankModifierClicks(target)
        RosterRescan()
        InterruptClaim:SetEnabled(false)
        assert.is_nil(target.attributes["shift-type1"])
        BlankModifierClicks(target)
        assert.equals("", target.attributes["shift-type1"])
    end)

    it("restores a click blanked during combat once lockdown ends", function()
        local target = UnitButton("TargetFrame")
        UnitFrame.frames[1] = target
        InterruptClaim:SetEnabled(true)
        BlankModifierClicks(target)
        RosterRescan()
        Combat.FireEnter()
        target:SetAttribute("shift-type1", "")
        assert.equals("", target.attributes["shift-type1"])
        Combat.FireLeave()
        assert.equals("focus", target.attributes["shift-type1"])
    end)

    it("writes the mark macro onto unit frames when marking is on", function()
        local player = UnitButton("PlayerFrame")
        UnitFrame.frames[1] = player
        InterruptClaim:SetEnabled(true)
        InterruptClaim:SetMarkEnabled(true)
        assert.equals("macro", player.attributes["shift-type1"])
        assert.equals(MACRO .. "\n/tm [@focus]1", player.attributes["shift-macrotext1"])
    end)

    it("writes the hostile-only macro onto unit frames when hostile-only is on", function()
        local player = UnitButton("PlayerFrame")
        UnitFrame.frames[1] = player
        InterruptClaim:SetEnabled(true)
        InterruptClaim:SetHostileOnly(true)
        assert.equals("macro", player.attributes["shift-type1"])
        assert.equals(
            "/clearfocus [@mouseover,noexists]\n/focus [@mouseover,exists,harm]",
            player.attributes["shift-macrotext1"]
        )
        assert.equals(
            "/clearfocus [@mouseover,noexists]\n/focus [@mouseover,exists,harm]",
            created.attributes.macrotext
        )
        InterruptClaim:SetHostileOnly(false)
        assert.equals("focus", player.attributes["shift-type1"])
        assert.is_nil(player.attributes["shift-macrotext1"])
    end)
end)
