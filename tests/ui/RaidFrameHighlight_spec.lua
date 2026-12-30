local Loader = require("helpers.loader")

local RAID_HIGHLIGHT_PATHS = {
    "ui/raid_frame_highlight/_FrameTracker.lua",
    "ui/raid_frame_highlight/_AuraRuleManager.lua",
    "ui/raid_frame_highlight/_RoomBinding.lua",
    "ui/raid_frame_highlight/RaidFrameHighlight.lua",
}

local function FakeRenderer()
    local renderer = {
        active = {},
        applyCalls = {},
        updateCalls = {},
        clearCalls = {},
        clearAllCount = 0,
        attachCalls = {},
        activeHandles = {},
    }

    function renderer.Apply(frame, style)
        renderer.active[frame] = style
        renderer.applyCalls[#renderer.applyCalls + 1] = { frame = frame, style = style }
    end

    function renderer.UpdateStyle(frame, style)
        if not renderer.active[frame] then
            return
        end
        renderer.active[frame] = style
        renderer.updateCalls[#renderer.updateCalls + 1] = { frame = frame, style = style }
    end

    function renderer.Clear(frame)
        renderer.active[frame] = nil
        renderer.clearCalls[#renderer.clearCalls + 1] = frame
    end

    function renderer.ClearAll()
        renderer.clearAllCount = renderer.clearAllCount + 1
        for frame in pairs(renderer.active) do
            renderer.active[frame] = nil
        end
    end

    function renderer.IsHighlighted(frame)
        return frame ~= nil and renderer.active[frame] ~= nil
    end

    function renderer.Attach(parentFrame, anchorFrame, styleConfig)
        local handle = {
            parent = parentFrame,
            anchor = anchorFrame,
            style = styleConfig,
            released = false,
            setAnchorCalls = {},
            updateStyleCalls = {},
        }
        function handle:SetAnchor(newAnchor)
            self.anchor = newAnchor
            self.setAnchorCalls[#self.setAnchorCalls + 1] = newAnchor
        end
        function handle:UpdateStyle(newStyle)
            self.style = newStyle
            self.updateStyleCalls[#self.updateStyleCalls + 1] = newStyle
        end
        function handle:GetAnchor()
            return self.anchor
        end
        function handle:Release()
            self.released = true
            self.anchor = nil
            renderer.activeHandles[self] = nil
        end
        renderer.activeHandles[handle] = true
        renderer.attachCalls[#renderer.attachCalls + 1] = handle
        return handle
    end

    return renderer
end

local function FakeLibGetFrame()
    local lgf = {
        framesByUnit = {},
        callbacks = {},
        lastOptions = nil,
        getUnitFrameCalls = 0,
    }

    function lgf.GetUnitFrame(unit, options)
        lgf.getUnitFrameCalls = lgf.getUnitFrameCalls + 1
        lgf.lastOptions = options
        return lgf.framesByUnit[unit]
    end

    function lgf.RegisterCallback(owner, event, fn)
        lgf.callbacks[event] = lgf.callbacks[event] or {}
        lgf.callbacks[event][owner] = fn
    end

    function lgf.Fire(event, ...)
        local map = lgf.callbacks[event]
        if not map then
            return
        end
        for _, fn in pairs(map) do
            fn(event, ...)
        end
    end

    return lgf
end

local function MakeUnitFrame(visible)
    local frame = { visible = visible ~= false }
    function frame:IsVisible()
        return self.visible
    end
    return frame
end

describe("RaidFrameHighlight", function()
    local savedLibStub
    local ns
    local RaidHighlight
    local Renderer
    local LGF
    local frameA
    local frameB
    local frameC

    local function SetupRoster(inRaid, units)
        ns.Api.Group.inRaid = inRaid
        ns.Api.Group.inGroup = true
        ns.Api.Group.numMembers = #units
        ns.Api.Unit.guids = {}
        ns.Api.Unit.exists = {}
        LGF.framesByUnit = {}
        for _, entry in ipairs(units) do
            ns.Api.Unit.guids[entry.unit] = entry.guid
            ns.Api.Unit.exists[entry.unit] = true
            LGF.framesByUnit[entry.unit] = entry.frame
        end
    end

    before_each(function()
        savedLibStub = _G.LibStub
        LGF = FakeLibGetFrame()
        _G.LibStub = function(name)
            if name == "LibGetFrame-1.0" then
                return LGF
            end
            return nil
        end

        ns = Loader.Load()
        Renderer = FakeRenderer()
        ns.FrameHighlight = Renderer
        for _, path in ipairs(RAID_HIGHLIGHT_PATHS) do
            assert(loadfile(path))(Loader.ADDON_NAME, ns)
        end
        RaidHighlight = ns.RaidFrameHighlight

        frameA = {}
        frameB = {}
        frameC = {}
        SetupRoster(true, {
            { unit = "raid1", guid = "Player-1-A", frame = frameA },
            { unit = "raid2", guid = "Player-1-B", frame = frameB },
        })
        ns.Api.Unit.guids.player = "Player-1-A"
        ns.Api.Unit.exists.player = true
        LGF.framesByUnit.player = frameA
    end)

    after_each(function()
        _G.LibStub = savedLibStub
    end)

    describe("GetUnitFrame and input validation", function()
        it("passes raid/party filter options to LibGetFrame and handles invalid units safely", function()
            assert.equals(frameA, RaidHighlight.GetUnitFrame("raid1"))
            assert.is_true(LGF.lastOptions.ignorePlayerFrame)
            assert.is_true(LGF.lastOptions.ignoreTargetFrame)
            assert.is_true(LGF.lastOptions.ignoreTargettargetFrame)

            assert.is_nil(RaidHighlight.GetUnitFrame(nil))
            assert.is_nil(RaidHighlight.GetUnitFrame(""))
            assert.is_nil(RaidHighlight.GetUnitFrame("raid99"))
        end)

        it("returns nil from GetUnitFrame when LibGetFrame is unavailable", function()
            _G.LibStub = function()
                return nil
            end
            assert.is_nil(RaidHighlight.GetUnitFrame("raid1"))
        end)

        it("ignores invalid keys and units without GUID", function()
            assert.is_false(RaidHighlight.HighlightUnit("raid1", "", { 1, 0, 0 }))
            assert.is_false(RaidHighlight.HighlightUnit("raid1", nil, { 1, 0, 0 }))
            assert.is_false(RaidHighlight.HighlightUnit("raid99", "TEST", { 1, 0, 0 }))
            assert.equals(0, RaidHighlight.GetActiveCount())
            assert.equals(0, #Renderer.applyCalls)
        end)

        it("never writes custom fields onto host frames", function()
            assert.is_true(RaidHighlight.HighlightUnit("raid1", "TEST", { 1, 0.84, 0 }))
            assert.is_nil(next(frameA))
        end)
    end)

    describe("multi-source priority arbitration and fallback", function()
        it("arbitrates by priority and breaks ties by most recent write", function()
            assert.is_true(RaidHighlight.HighlightUnit("raid1", "LOW", { color = { 1, 0.84, 0 }, priority = 1 }))
            assert.same({ r = 1, g = 0.84, b = 0 }, Renderer.active[frameA].color)

            assert.is_true(RaidHighlight.HighlightUnit("raid1", "HIGH", { color = { 0, 1, 1 }, priority = 10 }))
            assert.same({ r = 0, g = 1, b = 1 }, Renderer.active[frameA].color)

            -- Lower priority added later does not override HIGH.
            assert.is_true(RaidHighlight.HighlightUnit("raid1", "MID", { color = { 1, 0, 0 }, priority = 5 }))
            assert.same({ r = 0, g = 1, b = 1 }, Renderer.active[frameA].color)

            -- Same priority as HIGH overrides because seq is newer.
            assert.is_true(RaidHighlight.HighlightUnit("raid1", "HIGH_2", { color = { 0.5, 0, 1 }, priority = 10 }))
            assert.same({ r = 0.5, g = 0, b = 1 }, Renderer.active[frameA].color)
        end)

        it("falls back to next-highest priority when top key is cleared and resets styleOverride", function()
            assert.is_true(RaidHighlight.HighlightUnit("raid1", "TEST_A", { color = { 1, 0.84, 0 }, priority = 1 }))
            assert.is_true(RaidHighlight.HighlightUnit("raid1", "TEST_B", {
                color = { 0, 1, 1 },
                priority = 10,
                styleOverride = { thickness = 5, cornerAccents = true },
            }))
            assert.equals(5, Renderer.active[frameA].thickness)
            assert.is_true(Renderer.active[frameA].cornerAccents)

            RaidHighlight.ClearUnit("raid1", "TEST_B")
            assert.same({ r = 1, g = 0.84, b = 0 }, Renderer.active[frameA].color)
            assert.equals(2, Renderer.active[frameA].thickness)
            assert.is_false(Renderer.active[frameA].cornerAccents)
            assert.equals(1, RaidHighlight.GetActiveCount())

            RaidHighlight.ClearUnit("raid1", "TEST_A")
            assert.is_nil(Renderer.active[frameA])
            assert.equals(0, RaidHighlight.GetActiveCount())
        end)

        it("clears all keys on a unit when key is omitted", function()
            RaidHighlight.HighlightUnit("raid1", "A", { 1, 0, 0 })
            RaidHighlight.HighlightUnit("raid1", "B", { color = { 0, 1, 0 }, priority = 5 })
            RaidHighlight.HighlightUnit("raid2", "A", { 0, 0, 1 })
            assert.equals(2, RaidHighlight.GetActiveCount())

            RaidHighlight.ClearUnit("raid1")
            assert.is_nil(Renderer.active[frameA])
            assert.same({ r = 0, g = 0, b = 1 }, Renderer.active[frameB].color)
            assert.equals(1, RaidHighlight.GetActiveCount())
        end)

        it("clears a key across all units via ClearByKey while preserving other keys", function()
            RaidHighlight.HighlightUnit("raid1", "SHARED", { color = { 0, 1, 1 }, priority = 10 })
            RaidHighlight.HighlightUnit("raid1", "KEEP", { color = { 1, 0.84, 0 }, priority = 1 })
            RaidHighlight.HighlightUnit("raid2", "SHARED", { color = { 0, 1, 1 }, priority = 10 })
            assert.equals(2, RaidHighlight.GetActiveCount())

            RaidHighlight.ClearByKey("SHARED")
            assert.same({ r = 1, g = 0.84, b = 0 }, Renderer.active[frameA].color)
            assert.is_nil(Renderer.active[frameB])
            assert.equals(1, RaidHighlight.GetActiveCount())

            RaidHighlight.ClearByKey("KEEP")
            assert.is_nil(Renderer.active[frameA])
            assert.equals(0, RaidHighlight.GetActiveCount())
        end)

        it("clears all state and calls renderer ClearAll", function()
            RaidHighlight.HighlightUnit("raid1", "A", { 1, 0, 0 })
            RaidHighlight.HighlightUnit("raid2", "B", { 0, 1, 0 })
            RaidHighlight.ClearAll()
            assert.equals(0, RaidHighlight.GetActiveCount())
            assert.equals(1, Renderer.clearAllCount)
            assert.is_nil(Renderer.active[frameA])
            assert.is_nil(Renderer.active[frameB])
        end)
    end)

    describe("GUID tracking, roster changes, and LibGetFrame callbacks", function()
        it("migrates highlights cleanly on subgroup swap and clears stale frames on GROUP_ROSTER_UPDATE", function()
            RaidHighlight.HighlightUnit("raid1", "MARK", { 1, 0.84, 0 })
            assert.same({ r = 1, g = 0.84, b = 0 }, Renderer.active[frameA].color)

            -- Swap raid1 (A) and raid2 (B) onto opposite frames.
            SetupRoster(true, {
                { unit = "raid1", guid = "Player-1-B", frame = frameA },
                { unit = "raid2", guid = "Player-1-A", frame = frameB },
            })
            ns.Api.Unit.guids.player = "Player-1-A"
            LGF.framesByUnit.player = frameB

            -- Multiple roster events in the same frame coalesce into a single reconcile.
            ns.Api.Group.FireRosterChanged()
            ns.Api.Group.FireRosterChanged()
            ns.Api.Group.FireRosterChanged()
            assert.equals(1, #ns.Api.Timer.pending)

            ns.Api.Timer.Advance(0)
            assert.is_nil(Renderer.active[frameA])
            assert.same({ r = 1, g = 0.84, b = 0 }, Renderer.active[frameB].color)
            assert.equals(1, RaidHighlight.GetActiveCount())
        end)

        it("removes highlights for members who leave on GROUP_ROSTER_UPDATE or PLAYER_ENTERING_WORLD", function()
            RaidHighlight.HighlightUnit("raid2", "MARK", { 0, 1, 1 })
            assert.same({ r = 0, g = 1, b = 1 }, Renderer.active[frameB].color)

            -- Player B leaves the raid.
            SetupRoster(true, {
                { unit = "raid1", guid = "Player-1-A", frame = frameA },
            })
            ns.Api.Unit.guids.player = "Player-1-A"
            LGF.framesByUnit.player = frameA

            ns.Api.Instance.FireEnteringWorld()
            ns.Api.Timer.Advance(0)

            assert.is_nil(Renderer.active[frameB])
            assert.equals(0, RaidHighlight.GetActiveCount())
        end)

        it("re-anchors both old and new GUIDs on FRAME_UNIT_UPDATE", function()
            RaidHighlight.HighlightUnit("raid1", "A_MARK", { 1, 0.84, 0 })
            RaidHighlight.HighlightUnit("raid2", "B_MARK", { 0, 1, 1 })

            -- frameA now holds raid2 (B), frameB now holds raid1 (A).
            LGF.framesByUnit.raid1 = frameB
            LGF.framesByUnit.raid2 = frameA
            LGF.Fire("FRAME_UNIT_UPDATE", frameA, "raid2", "raid1")
            ns.Api.Timer.Advance(0)

            assert.same({ r = 0, g = 1, b = 1 }, Renderer.active[frameA].color)
            assert.same({ r = 1, g = 0.84, b = 0 }, Renderer.active[frameB].color)
        end)

        it("clears removed frame on FRAME_UNIT_REMOVED and re-attaches when a new frame appears", function()
            RaidHighlight.HighlightUnit("raid1", "MARK", { 1, 0.84, 0 })
            assert.same({ r = 1, g = 0.84, b = 0 }, Renderer.active[frameA].color)

            -- Frame disappears temporarily.
            LGF.framesByUnit.raid1 = nil
            LGF.framesByUnit.player = nil
            LGF.Fire("FRAME_UNIT_REMOVED", frameA, "raid1")
            ns.Api.Timer.Advance(0)

            assert.is_nil(Renderer.active[frameA])
            assert.equals(1, RaidHighlight.GetActiveCount())

            -- New frame appears for raid1.
            LGF.framesByUnit.raid1 = frameC
            LGF.Fire("FRAME_UNIT_ADDED", frameC, "raid1")
            ns.Api.Timer.Advance(0)

            assert.same({ r = 1, g = 0.84, b = 0 }, Renderer.active[frameC].color)
        end)

        it("does not lose raid frame binding when a non-raid frame updates for a highlighted unit", function()
            RaidHighlight.HighlightUnit("raid1", "MARK", { 1, 0.84, 0 })
            ns.Api.Unit.guids.target = "Player-1-A"
            LGF.framesByUnit.target = nil

            local targetFrame = {}
            LGF.Fire("FRAME_UNIT_UPDATE", targetFrame, "target", nil)
            ns.Api.Timer.Advance(0)

            assert.same({ r = 1, g = 0.84, b = 0 }, Renderer.active[frameA].color)
        end)

        it("serves cached raid frames without calling LibGetFrame repeatedly and ignores raw callback frames", function()
            RaidHighlight.HighlightUnit("raid1", "MARK", { 1, 0.84, 0 })
            local callsBefore = LGF.getUnitFrameCalls
            assert.equals(frameA, RaidHighlight.GetUnitFrame("raid1"))
            assert.equals(callsBefore, LGF.getUnitFrameCalls)

            -- Multiple FRAME_UNIT_* events in the same frame coalesce into one deferred batch.
            -- Raw callback frames (e.g. ignored secondary buttons) only invalidate cache and never override LGF priority.
            local secondaryButton = MakeUnitFrame(true)
            LGF.framesByUnit.raid1 = frameC
            LGF.Fire("FRAME_UNIT_ADDED", secondaryButton, "raid1")
            LGF.Fire("FRAME_UNIT_UPDATE", frameB, "raid2", "raid3")
            assert.equals(1, #ns.Api.Timer.pending)

            ns.Api.Timer.Advance(0)
            local callsAfterFlush = LGF.getUnitFrameCalls
            assert.equals(frameC, RaidHighlight.GetUnitFrame("raid1"))
            assert.equals(callsAfterFlush, LGF.getUnitFrameCalls)
            assert.same({ r = 1, g = 0.84, b = 0 }, Renderer.active[frameC].color)
        end)
    end)

    describe("base style injection and RefreshAllStyles", function()
        it("hot-updates base style via SetBaseStyle and RefreshAllStyles while keeping per-unit colors", function()
            RaidHighlight.HighlightUnit("raid1", "A", { 1, 0.84, 0 })
            RaidHighlight.HighlightUnit("raid2", "B", { 0, 1, 1 })

            RaidHighlight.SetBaseStyle({ thickness = 4, cornerAccents = true, inset = 2 })
            RaidHighlight.RefreshAllStyles()

            assert.equals(2, #Renderer.updateCalls)
            assert.same({ r = 1, g = 0.84, b = 0 }, Renderer.active[frameA].color)
            assert.equals(4, Renderer.active[frameA].thickness)
            assert.is_true(Renderer.active[frameA].cornerAccents)
            assert.equals(2, Renderer.active[frameA].inset)

            assert.same({ r = 0, g = 1, b = 1 }, Renderer.active[frameB].color)
            assert.equals(4, Renderer.active[frameB].thickness)
            assert.is_true(Renderer.active[frameB].cornerAccents)
            assert.equals(2, Renderer.active[frameB].inset)
        end)

        it("supports dynamic SetStyleProvider", function()
            local liveStyle = { thickness = 3, shadowAlpha = 0.4, cornerAccents = false }
            RaidHighlight.SetStyleProvider(function()
                return liveStyle
            end)

            RaidHighlight.HighlightUnit("raid1", "A", { 1, 0, 0 })
            assert.equals(3, Renderer.active[frameA].thickness)
            assert.equals(0.4, Renderer.active[frameA].shadowAlpha)
            assert.is_false(Renderer.active[frameA].cornerAccents)

            liveStyle.thickness = 5
            liveStyle.cornerAccents = true
            RaidHighlight.RefreshAllStyles()

            assert.equals(5, Renderer.active[frameA].thickness)
            assert.is_true(Renderer.active[frameA].cornerAccents)
            assert.same({ r = 1, g = 0, b = 0 }, Renderer.active[frameA].color)
        end)
    end)

    describe("preview lifecycle and settings handler", function()
        it("returns localized errors when not in a raid or no visible raid frames exist", function()
            ns.Api.Group.inRaid = false
            local active, err = RaidHighlight.TogglePreview()
            assert.is_false(active)
            assert.equals(ns.L.BOSS_ALERT_RAID_FRAME_HIGHLIGHT_PREVIEW_NOT_IN_RAID, err)
            assert.is_false(RaidHighlight.IsPreviewing())

            -- In raid, but frames are hidden.
            SetupRoster(true, {
                { unit = "raid1", guid = "Player-1-A", frame = MakeUnitFrame(false) },
            })
            active, err = RaidHighlight.TogglePreview()
            assert.is_false(active)
            assert.equals(ns.L.BOSS_ALERT_RAID_FRAME_HIGHLIGHT_PREVIEW_NO_FRAMES, err)
            assert.is_false(RaidHighlight.IsPreviewing())
        end)

        it("toggles preview on 3-5 visible raid frames and stops cleanly on combat or leaving raid", function()
            local roster = {}
            for i = 1, 8 do
                roster[i] = { unit = "raid" .. i, guid = "Player-1-" .. i, frame = MakeUnitFrame(true) }
            end
            SetupRoster(true, roster)

            local stateHistory = {}
            local handler = RaidHighlight.CreateSettingsHandler()
            handler.SetPreviewStateListener(function(isPreviewing)
                stateHistory[#stateHistory + 1] = isPreviewing
            end)

            local active, err = handler.TogglePreview()
            assert.is_true(active)
            assert.is_nil(err)
            assert.is_true(handler.IsPreviewing())
            assert.is_true(RaidHighlight.GetActiveCount() >= 3 and RaidHighlight.GetActiveCount() <= 5)
            assert.same({ true }, stateHistory)

            -- Entering combat stops preview and notifies listener.
            ns.Api.Combat.FireEnter()
            assert.is_false(handler.IsPreviewing())
            assert.equals(0, RaidHighlight.GetActiveCount())
            assert.same({ true, false }, stateHistory)

            -- Start again, then leave raid -> stops preview and notifies listener.
            active, err = handler.TogglePreview()
            assert.is_true(active)
            assert.is_nil(err)
            assert.same({ true, false, true }, stateHistory)

            ns.Api.Group.inRaid = false
            ns.Api.Group.FireRosterChanged()
            assert.is_false(handler.IsPreviewing())
            assert.equals(0, RaidHighlight.GetActiveCount())
            assert.same({ true, false, true, false }, stateHistory)
        end)

        it("drives style refresh and toggle/stop through CreateSettingsHandler", function()
            local roster = {}
            for i = 1, 4 do
                roster[i] = { unit = "raid" .. i, guid = "Player-1-" .. i, frame = MakeUnitFrame(true) }
            end
            SetupRoster(true, roster)

            local liveStyle = { thickness = 2, inset = 0 }
            RaidHighlight.SetStyleProvider(function()
                return liveStyle
            end)

            local handler = RaidHighlight.CreateSettingsHandler()
            handler.TogglePreview()
            assert.is_true(handler.IsPreviewing())

            liveStyle.thickness = 4
            handler.OnStyleChanged()
            assert.is_true(#Renderer.updateCalls >= 3)

            handler.StopPreview()
            assert.is_false(handler.IsPreviewing())
            assert.equals(0, RaidHighlight.GetActiveCount())
        end)

        it("returns global default color from style provider or fallback", function()
            local fallback = RaidHighlight.GetDefaultColor()
            assert.same({ r = 1, g = 0.84, b = 0 }, fallback)

            local provided = { color = { r = 0.2, g = 0.8, b = 0.4 } }
            RaidHighlight.SetStyleProvider(function()
                return provided
            end)
            local resolved = RaidHighlight.GetDefaultColor()
            assert.same({ r = 0.2, g = 0.8, b = 0.4 }, resolved)
            resolved.r = 0.99
            assert.equals(0.2, provided.color.r)
        end)

        it("supports color override, live color update, owner handoff, and multi-listeners", function()
            local roster = {}
            for i = 1, 4 do
                roster[i] = { unit = "raid" .. i, guid = "Player-1-" .. i, frame = MakeUnitFrame(true) }
            end
            SetupRoster(true, roster)

            RaidHighlight.SetStyleProvider(function()
                return { color = { r = 0.1, g = 0.2, b = 0.3 } }
            end)

            local ownerA = {}
            local ownerB = {}
            local history = {}
            local unsubscribe = RaidHighlight.AddPreviewStateListener(function(active)
                history[#history + 1] = active
            end)

            local active, err = RaidHighlight.TogglePreview({
                color = { r = 0.9, g = 0.1, b = 0.5 },
                owner = ownerA,
            })
            assert.is_true(active)
            assert.is_nil(err)
            assert.is_true(RaidHighlight.IsPreviewing(ownerA))
            assert.is_false(RaidHighlight.IsPreviewing(ownerB))
            for _, style in pairs(Renderer.active) do
                assert.same({ r = 0.9, g = 0.1, b = 0.5 }, style.color)
            end

            -- Updating color from wrong owner is ignored.
            RaidHighlight.UpdatePreviewColor({ r = 0.4, g = 0.5, b = 0.6 }, ownerB)
            for _, style in pairs(Renderer.active) do
                assert.same({ r = 0.9, g = 0.1, b = 0.5 }, style.color)
            end

            -- Updating color from active owner updates live frames; nil reverts to global default.
            RaidHighlight.UpdatePreviewColor({ r = 0.4, g = 0.5, b = 0.6 }, ownerA)
            for _, style in pairs(Renderer.active) do
                assert.same({ r = 0.4, g = 0.5, b = 0.6 }, style.color)
            end
            RaidHighlight.UpdatePreviewColor(nil, ownerA)
            for _, style in pairs(Renderer.active) do
                assert.same({ r = 0.1, g = 0.2, b = 0.3 }, style.color)
            end

            -- StopPreview for another owner does not stop ownerA.
            RaidHighlight.StopPreview(ownerB)
            assert.is_true(RaidHighlight.IsPreviewing(ownerA))

            -- Toggling from ownerB hands off preview cleanly to ownerB.
            active, err = RaidHighlight.TogglePreview({
                color = { r = 0.7, g = 0.8, b = 0.2 },
                owner = ownerB,
            })
            assert.is_true(active)
            assert.is_nil(err)
            assert.is_false(RaidHighlight.IsPreviewing(ownerA))
            assert.is_true(RaidHighlight.IsPreviewing(ownerB))
            for _, style in pairs(Renderer.active) do
                assert.same({ r = 0.7, g = 0.8, b = 0.2 }, style.color)
            end

            unsubscribe()
            RaidHighlight.StopPreview(ownerB)
            assert.is_false(RaidHighlight.IsPreviewing())
            assert.same({ true, false, true }, history)
        end)
    end)

    describe("declarative AuraContainer rules", function()
        local savedCreateFrame
        local savedUIParent
        local createdHosts
        local createdContainers
        local containersByUnit
        local lazyInitMode

        local function MakeMockRegion()
            local region = { shown = true, alpha = 1 }
            function region:Hide()
                self.shown = false
            end
            function region:Show()
                self.shown = true
            end
            function region:SetAlpha(a)
                self.alpha = a
            end
            return region
        end

        local function MakeMockAuraButton()
            local button = {
                mouseEnabled = true,
                Icon = MakeMockRegion(),
                Border = MakeMockRegion(),
                DebuffBorder = MakeMockRegion(),
                Overlay = MakeMockRegion(),
                Count = MakeMockRegion(),
            }
            function button:EnableMouse(enabled)
                self.mouseEnabled = enabled
            end
            return button
        end

        local function MakeMockHost()
            local host = {
                shown = true,
                mouseEnabled = true,
            }
            function host:EnableMouse(enabled)
                self.mouseEnabled = enabled
            end
            function host:SetSize(w, h)
                self.width = w
                self.height = h
            end
            function host:SetPoint(...)
                self.point = { ... }
            end
            function host:Show()
                self.shown = true
            end
            function host:Hide()
                self.shown = false
            end
            function host:SetShown(shown)
                self.shown = shown == true
            end
            return host
        end

        local function MakeMockAuraContainer(parent, template)
            local container = {
                parent = parent,
                template = template,
                shown = false,
                enabled = false,
                mouseEnabled = true,
                unit = nil,
                slots = {},
                slotEnabled = {},
                callOrder = {},
                updateAllAurasCount = 0,
                auraButtons = {},
            }
            function container:EnableMouse(enabled)
                self.mouseEnabled = enabled
            end
            function container:SetAllPoints(target)
                self.allPointsTarget = target
            end
            function container:AddAuraSlot(slotKey, filterString, cfg)
                self.callOrder[#self.callOrder + 1] = "AddAuraSlot"
                if self.slots[slotKey] then
                    error("duplicate AuraSlot key: " .. tostring(slotKey))
                end
                self.slots[slotKey] = {
                    filterString = filterString,
                    cfg = cfg,
                }
                if not lazyInitMode then
                    local button = MakeMockAuraButton()
                    self.auraButtons[slotKey] = button
                    if cfg.initializeFrame then
                        cfg.initializeFrame(button)
                    end
                    return button
                end
                return nil
            end
            function container:SetAuraSlotFilterString(slotKey, filterString)
                local slot = self.slots[slotKey]
                assert.is_true(slot ~= nil)
                slot.filterString = filterString
                slot.cfg.filterString = filterString
            end
            function container:SetAuraSlotCandidateFilters(slotKey, candidateFilters)
                local slot = self.slots[slotKey]
                assert.is_true(slot ~= nil)
                slot.cfg.candidateFilters = candidateFilters
            end
            function container:TriggerLazyAura(slotKey)
                local slot = self.slots[slotKey]
                assert.is_true(slot ~= nil)
                local button = self.auraButtons[slotKey] or MakeMockAuraButton()
                self.auraButtons[slotKey] = button
                if slot.cfg.initializeFrame then
                    slot.cfg.initializeFrame(button)
                end
                return button
            end
            function container:SetUnit(unit)
                self.callOrder[#self.callOrder + 1] = "SetUnit"
                self.unit = unit
                containersByUnit[unit] = container
            end
            function container:SetAuraSlotEnabled(slotKey, enabled)
                self.slotEnabled[slotKey] = enabled
            end
            function container:SetEnabled(enabled)
                self.enabled = enabled
            end
            function container:Show()
                self.shown = true
            end
            function container:Hide()
                self.shown = false
            end
            function container:UpdateAllAuras()
                self.updateAllAurasCount = self.updateAllAurasCount + 1
            end
            return container
        end

        local function CountActiveHandles()
            local count = 0
            for _ in pairs(Renderer.activeHandles) do
                count = count + 1
            end
            return count
        end

        local function FindHandleForUnit(unit)
            local container = containersByUnit[unit]
            if not container then
                return nil
            end
            for handle in pairs(Renderer.activeHandles) do
                for _, button in pairs(container.auraButtons) do
                    if handle.parent == button then
                        return handle
                    end
                end
            end
            return nil
        end

        before_each(function()
            savedCreateFrame = _G.CreateFrame
            savedUIParent = _G.UIParent
            createdHosts = {}
            createdContainers = {}
            containersByUnit = {}
            lazyInitMode = false
            _G.UIParent = {}
            _G.CreateFrame = function(frameType, _, parent, template)
                if frameType == "AuraContainer" then
                    local container = MakeMockAuraContainer(parent, template)
                    createdContainers[#createdContainers + 1] = container
                    return container
                end
                local host = MakeMockHost()
                createdHosts[#createdHosts + 1] = host
                return host
            end
        end)

        after_each(function()
            RaidHighlight.ClearAllAuraRules()
            _G.CreateFrame = savedCreateFrame
            _G.UIParent = savedUIParent
        end)

        it("validates inputs and creates 45 containers by default or 40 when includeParty is false", function()
            assert.is_false(RaidHighlight.BindAuraRule("", { filter = "HARMFUL" }))
            assert.is_false(RaidHighlight.BindAuraRule(nil, { filter = "HARMFUL" }))
            assert.is_false(RaidHighlight.BindAuraRule("BAD", nil))
            assert.is_false(RaidHighlight.HasAuraRule("BAD"))

            local sharedFilters = { includeSpellIDs = { [1459] = true } }
            assert.is_true(RaidHighlight.BindAuraRule("RULE_ALL", {
                filter = "HELPFUL",
                candidateFilters = sharedFilters,
            }, {
                color = { r = 0, g = 1, b = 1 },
                priority = 5,
            }))
            assert.is_true(RaidHighlight.HasAuraRule("RULE_ALL"))
            assert.equals(45, #createdContainers)
            assert.equals(45, CountActiveHandles())

            -- Verify CustomAuraContainerTemplate, AddAuraSlot before SetUnit, and isolated candidateFilters.
            local raid1Container = containersByUnit.raid1
            local raid2Container = containersByUnit.raid2
            assert.equals("CustomAuraContainerTemplate", raid1Container.template)
            assert.equals("AddAuraSlot", raid1Container.callOrder[1])
            assert.equals("SetUnit", raid1Container.callOrder[2])
            assert.is_true(raid1Container.enabled)
            assert.is_true(raid1Container.slotEnabled.RULE_ALL)
            assert.equals(1, raid1Container.updateAllAurasCount)
            assert.is_true(
                raid1Container.slots.RULE_ALL.cfg.candidateFilters
                    ~= raid2Container.slots.RULE_ALL.cfg.candidateFilters
            )
            assert.is_true(
                raid1Container.slots.RULE_ALL.cfg.candidateFilters.includeSpellIDs
                    ~= raid2Container.slots.RULE_ALL.cfg.candidateFilters.includeSpellIDs
            )

            -- Priority maps to frameLevelOffset = 15 + priority.
            local raid1Handle = FindHandleForUnit("raid1")
            assert.is_true(raid1Handle ~= nil)
            assert.equals(20, raid1Handle.style.frameLevelOffset)
            assert.same({ r = 0, g = 1, b = 1 }, raid1Handle.style.color)

            -- Rebinding with includeParty = false reuses the 40 pooled raid containers without creating new frames
            -- or re-calling AddAuraSlot with a duplicate key.
            createdContainers = {}
            containersByUnit = {}
            assert.is_true(RaidHighlight.BindAuraRule("RULE_ALL", {
                filter = "HARMFUL",
                candidateFilters = { maxDuration = 20 },
            }, {
                includeParty = false,
            }))
            assert.equals(0, #createdContainers)
            assert.equals(40, CountActiveHandles())
            assert.is_nil(containersByUnit.player)
            assert.is_true(containersByUnit.raid1 ~= nil)
            assert.equals(raid1Container, containersByUnit.raid1)
            assert.equals("HARMFUL", raid1Container.slots.RULE_ALL.filterString)
            assert.same({ maxDuration = 20 }, raid1Container.slots.RULE_ALL.cfg.candidateFilters)
            assert.is_true(raid1Container.slotEnabled.RULE_ALL)
        end)

        it("rebinds lazily initialized pooled containers after unbind without duplicate AddAuraSlot", function()
            lazyInitMode = true
            assert.is_true(RaidHighlight.BindAuraRule("LAZY_REBIND", {
                filter = "HARMFUL",
                candidateFilters = { maxDuration = 10 },
            }, {
                color = { r = 1, g = 0, b = 0 },
                includeParty = false,
            }))
            local raid1Container = containersByUnit.raid1
            assert.equals(0, CountActiveHandles())

            -- Unbind before any aura ever triggered lazy initialization, then rebind with new filters and color.
            RaidHighlight.UnbindAuraRule("LAZY_REBIND")
            createdContainers = {}
            assert.is_true(RaidHighlight.BindAuraRule("LAZY_REBIND", {
                filter = "HARMFUL",
                candidateFilters = { maxDuration = 20 },
            }, {
                color = { r = 0, g = 1, b = 0 },
                includeParty = false,
            }))
            assert.equals(0, #createdContainers)
            assert.equals(raid1Container, containersByUnit.raid1)
            assert.same({ maxDuration = 20 }, raid1Container.slots.LAZY_REBIND.cfg.candidateFilters)

            -- Lazy aura arrives after rebind: attaches to the new rule/style instead of the released one.
            raid1Container:TriggerLazyAura("LAZY_REBIND")
            local handle = FindHandleForUnit("raid1")
            assert.is_true(handle ~= nil)
            assert.same({ r = 0, g = 1, b = 0 }, handle.style.color)
            assert.equals(frameA, handle:GetAnchor())
        end)

        it("cleans auraButton default visuals, wraps user initializeFrame, and supports lazy creation", function()
            lazyInitMode = true
            local userInitCalls = {}
            assert.is_true(RaidHighlight.BindAuraRule("LAZY_RULE", {
                filter = "HARMFUL",
                candidateFilters = { isBossOrRoleAura = true },
                initializeFrame = function(btn)
                    userInitCalls[#userInitCalls + 1] = btn
                end,
            }, {
                color = { r = 1, g = 0.2, b = 0.2 },
                priority = 3,
            }))

            -- No handles exist yet before the engine creates an auraButton.
            assert.equals(0, CountActiveHandles())
            assert.equals(0, #userInitCalls)

            -- Engine lazily triggers initializeFrame on raid1 when the debuff hits.
            local button = containersByUnit.raid1:TriggerLazyAura("LAZY_RULE")
            assert.equals(1, CountActiveHandles())
            assert.equals(1, #userInitCalls)
            assert.equals(button, userInitCalls[1])
            assert.is_false(button.mouseEnabled)
            assert.is_false(button.Icon.shown)
            assert.is_false(button.Border.shown)
            assert.is_false(button.DebuffBorder.shown)
            assert.is_false(button.Overlay.shown)
            assert.is_false(button.Count.shown)

            local handle = FindHandleForUnit("raid1")
            assert.is_true(handle ~= nil)
            assert.equals(frameA, handle:GetAnchor())
            assert.equals(18, handle.style.frameLevelOffset)

            -- Duplicate initializeFrame on the same button does not double-attach.
            containersByUnit.raid1:TriggerLazyAura("LAZY_RULE")
            assert.equals(1, CountActiveHandles())

            -- Stale initializeFrame after UnbindAuraRule is ignored.
            RaidHighlight.UnbindAuraRule("LAZY_RULE")
            assert.equals(0, CountActiveHandles())
            containersByUnit.raid2:TriggerLazyAura("LAZY_RULE")
            assert.equals(0, CountActiveHandles())
        end)

        it("enforces raid vs party mutual exclusion on GROUP_ROSTER_UPDATE and PLAYER_ENTERING_WORLD", function()
            -- In raid initially: raid1 is anchored to frameA, player is NOT anchored and host is hidden.
            assert.is_true(RaidHighlight.BindAuraRule("POOL_TEST", { filter = "HELPFUL" }))

            local raid1Container = containersByUnit.raid1
            local playerContainer = containersByUnit.player
            local raid1Handle = FindHandleForUnit("raid1")
            local playerHandle = FindHandleForUnit("player")

            assert.is_true(raid1Container.parent.shown)
            assert.equals(frameA, raid1Handle:GetAnchor())
            assert.is_false(playerContainer.parent.shown)
            assert.is_nil(playerHandle:GetAnchor())

            -- Switch to solo/party mode -> coalesced roster sync detaches & hides raid1, activates player.
            ns.Api.Group.inRaid = false
            ns.Api.Group.FireRosterChanged()
            ns.Api.Group.FireRosterChanged()
            assert.equals(1, #ns.Api.Timer.pending)
            ns.Api.Timer.Advance(0)

            assert.is_false(raid1Container.parent.shown)
            assert.is_nil(raid1Handle:GetAnchor())
            assert.is_true(playerContainer.parent.shown)
            assert.equals(frameA, playerHandle:GetAnchor())

            -- Switch back to raid mode via PLAYER_ENTERING_WORLD -> raid1 re-anchors, player detaches.
            ns.Api.Group.inRaid = true
            ns.Api.Instance.FireEnteringWorld()
            ns.Api.Timer.Advance(0)

            assert.is_true(raid1Container.parent.shown)
            assert.equals(frameA, raid1Handle:GetAnchor())
            assert.is_false(playerContainer.parent.shown)
            assert.is_nil(playerHandle:GetAnchor())
        end)

        it("re-anchors handles on FRAME_UNIT_UPDATE/REMOVED/ADDED without tainting frames", function()
            assert.is_true(RaidHighlight.BindAuraRule("REANCHOR_TEST", { filter = "HARMFUL" }))

            local raid1Handle = FindHandleForUnit("raid1")
            local raid2Handle = FindHandleForUnit("raid2")
            assert.equals(frameA, raid1Handle:GetAnchor())
            assert.equals(frameB, raid2Handle:GetAnchor())
            assert.is_nil(next(frameA))
            assert.is_nil(next(frameB))

            -- Swap raid1 and raid2 across frameA and frameB.
            LGF.framesByUnit.raid1 = frameB
            LGF.framesByUnit.raid2 = frameA
            LGF.Fire("FRAME_UNIT_UPDATE", frameA, "raid2", "raid1")
            ns.Api.Timer.Advance(0)

            assert.equals(frameB, raid1Handle:GetAnchor())
            assert.equals(frameA, raid2Handle:GetAnchor())

            -- Non-raid frame update for target does not disturb raid anchors.
            LGF.Fire("FRAME_UNIT_UPDATE", {}, "target", nil)
            ns.Api.Timer.Advance(0)
            assert.equals(frameB, raid1Handle:GetAnchor())
            assert.equals(frameA, raid2Handle:GetAnchor())

            -- Remove frameB without replacement -> raid1 detaches immediately on batch flush.
            LGF.framesByUnit.raid1 = nil
            LGF.Fire("FRAME_UNIT_REMOVED", frameB, "raid1")
            ns.Api.Timer.Advance(0)
            assert.is_nil(raid1Handle:GetAnchor())

            -- New frameC appears for raid1 -> raid1 re-anchors seamlessly.
            LGF.framesByUnit.raid1 = frameC
            LGF.Fire("FRAME_UNIT_ADDED", frameC, "raid1")
            ns.Api.Timer.Advance(0)
            assert.equals(frameC, raid1Handle:GetAnchor())
            assert.is_nil(next(frameC))

            -- Remove frameC while a replacement frameB is already registered -> migrates immediately.
            LGF.framesByUnit.raid1 = frameB
            LGF.Fire("FRAME_UNIT_REMOVED", frameC, "raid1")
            ns.Api.Timer.Advance(0)
            assert.equals(frameB, raid1Handle:GetAnchor())
        end)

        it("hot-updates declarative handles via RefreshAllStyles while preserving rule color and priority", function()
            local liveStyle = {
                color = { r = 1, g = 0.84, b = 0 },
                thickness = 2,
                inset = 0,
                shadowAlpha = 0.6,
                cycleDuration = 2.2,
                cornerAccents = false,
            }
            RaidHighlight.SetStyleProvider(function()
                return liveStyle
            end)

            assert.is_true(RaidHighlight.BindAuraRule("STYLE_RULE", { filter = "HELPFUL" }, {
                color = { r = 0, g = 1, b = 1 },
                priority = 7,
            }))

            local raid1Handle = FindHandleForUnit("raid1")
            assert.equals(2, raid1Handle.style.thickness)
            assert.is_false(raid1Handle.style.cornerAccents)
            assert.equals(22, raid1Handle.style.frameLevelOffset)
            assert.same({ r = 0, g = 1, b = 1 }, raid1Handle.style.color)

            liveStyle.thickness = 4
            liveStyle.inset = -2
            liveStyle.shadowAlpha = 0.35
            liveStyle.cycleDuration = 1.5
            liveStyle.cornerAccents = true
            RaidHighlight.RefreshAllStyles()

            assert.equals(1, #raid1Handle.updateStyleCalls)
            assert.equals(4, raid1Handle.style.thickness)
            assert.equals(-2, raid1Handle.style.inset)
            assert.equals(0.35, raid1Handle.style.shadowAlpha)
            assert.equals(1.5, raid1Handle.style.cycleDuration)
            assert.is_true(raid1Handle.style.cornerAccents)
            assert.equals(22, raid1Handle.style.frameLevelOffset)
            assert.same({ r = 0, g = 1, b = 1 }, raid1Handle.style.color)
        end)

        it("defers container disable during combat and preserves imperative highlights", function()
            RaidHighlight.HighlightUnit("raid1", "IMP_KEY", { 1, 0, 0 })
            assert.is_true(RaidHighlight.BindAuraRule("COMBAT_RULE", { filter = "HARMFUL" }))
            local raid1Container = containersByUnit.raid1
            local raid1Handle = FindHandleForUnit("raid1")

            -- Unbind while in combat: handle releases and host hides immediately, container disable waits.
            ns.Api.Combat.inCombat = true
            RaidHighlight.UnbindAuraRule("COMBAT_RULE")
            assert.is_false(RaidHighlight.HasAuraRule("COMBAT_RULE"))
            assert.is_true(raid1Handle.released)
            assert.is_false(raid1Container.parent.shown)
            assert.is_true(raid1Container.enabled)

            -- Leaving combat drains deferred container disable and returns containers to the pool.
            ns.Api.Combat.FireLeave()
            assert.is_false(raid1Container.enabled)
            assert.is_false(raid1Container.slotEnabled.COMBAT_RULE)
            assert.is_false(raid1Container.shown)

            createdContainers = {}
            assert.is_true(RaidHighlight.BindAuraRule("COMBAT_RULE_REBOUND", { filter = "HARMFUL" }))
            assert.equals(0, #createdContainers)

            -- Imperative highlight remains intact.
            assert.equals(1, RaidHighlight.GetActiveCount())
            assert.same({ r = 1, g = 0, b = 0 }, Renderer.active[frameA].color)
        end)

        it("toggles bound AuraRule visibility in combat and updates color in place", function()
            RaidHighlight.SetStyleProvider(function()
                return { color = { r = 0.2, g = 0.4, b = 0.6 } }
            end)

            assert.is_true(RaidHighlight.BindAuraRule("VIS_RULE", { filter = "HARMFUL" }, {
                color = { r = 0.9, g = 0.2, b = 0.1 },
                includeParty = false,
                visible = false,
            }))

            local raid1Container = containersByUnit.raid1
            local raid1Handle = FindHandleForUnit("raid1")
            assert.is_nil(containersByUnit.player)
            assert.is_false(raid1Container.parent.shown)
            assert.equals(frameA, raid1Handle.anchor)
            assert.same({ r = 0.9, g = 0.2, b = 0.1 }, raid1Handle.style.color)

            -- Showing and hiding mid-combat updates host visibility without unbinding.
            ns.Api.Combat.inCombat = true
            RaidHighlight.SetAuraRuleVisible("VIS_RULE", true)
            assert.is_true(raid1Container.parent.shown)
            assert.is_true(RaidHighlight.HasAuraRule("VIS_RULE"))

            -- Updating color in place preserves bindings; nil reverts to global default color.
            RaidHighlight.SetAuraRuleColor("VIS_RULE", { r = 0.1, g = 0.8, b = 0.3 })
            assert.same({ r = 0.1, g = 0.8, b = 0.3 }, raid1Handle.style.color)
            RaidHighlight.SetAuraRuleColor("VIS_RULE", nil)
            assert.same({ r = 0.2, g = 0.4, b = 0.6 }, raid1Handle.style.color)

            RaidHighlight.SetAuraRuleVisible("VIS_RULE", false)
            assert.is_false(raid1Container.parent.shown)
        end)

        it("defers reanchor, style refresh, and handle release when AuraContainer slot is forbidden", function()
            assert.is_true(RaidHighlight.BindAuraRule("SECRET_RULE", { filter = "HARMFUL" }, {
                color = { r = 1, g = 0, b = 0 },
            }))

            local raid1Container = containersByUnit.raid1
            local raid1Handle = FindHandleForUnit("raid1")
            local auraButton = raid1Handle.parent
            assert.equals(frameA, raid1Handle:GetAnchor())

            -- Simulate AuraContainer denying tainted access during combat/secret auras.
            local accessDenied = true
            auraButton.CanBeAccessedInContext = function()
                return not accessDenied
            end
            local origSetAnchor = raid1Handle.SetAnchor
            function raid1Handle:SetAnchor(newAnchor)
                if accessDenied then
                    return false
                end
                return origSetAnchor(self, newAnchor)
            end
            local origUpdateStyle = raid1Handle.UpdateStyle
            function raid1Handle:UpdateStyle(newStyle)
                if accessDenied then
                    return false
                end
                return origUpdateStyle(self, newStyle)
            end

            -- Frame update and color update while forbidden defer cleanly without mutating tracked anchor.
            ns.Api.Combat.inCombat = true
            LGF.framesByUnit.raid1 = frameB
            LGF.Fire("FRAME_UNIT_UPDATE", frameB, "raid1", nil)
            ns.Api.Timer.Advance(0)
            assert.equals(frameA, raid1Handle:GetAnchor())

            RaidHighlight.SetAuraRuleColor("SECRET_RULE", { r = 0, g = 1, b = 0 })
            assert.same({ r = 1, g = 0, b = 0 }, raid1Handle.style.color)

            -- Leaving combat with access restored flushes deferred reanchor and style update.
            accessDenied = false
            ns.Api.Combat.FireLeave()
            assert.equals(frameB, raid1Handle:GetAnchor())
            assert.same({ r = 0, g = 1, b = 0 }, raid1Handle.style.color)

            -- Unbinding while forbidden defers handle release until combat leave.
            accessDenied = true
            ns.Api.Combat.inCombat = true
            RaidHighlight.UnbindAuraRule("SECRET_RULE")
            assert.is_false(raid1Handle.released)
            assert.is_false(raid1Container.parent.shown)

            accessDenied = false
            ns.Api.Combat.FireLeave()
            assert.is_true(raid1Handle.released)
            assert.is_false(raid1Container.enabled)
        end)

        it("skips LibGetFrame lookups beyond current raid roster size and activates slots on growth", function()
            -- Roster has 2 members (raid1, raid2). Binding should only query frames for raid1..raid2.
            LGF.getUnitFrameCalls = 0
            assert.is_true(RaidHighlight.BindAuraRule("ROSTER_TRIM", { filter = "HARMFUL" }, {
                includeParty = false,
            }))
            assert.equals(2, LGF.getUnitFrameCalls)
            assert.equals(frameA, FindHandleForUnit("raid1"):GetAnchor())
            assert.equals(frameB, FindHandleForUnit("raid2"):GetAnchor())
            assert.is_nil(FindHandleForUnit("raid3"):GetAnchor())
            assert.is_false(containersByUnit.raid3.parent.shown)

            -- Roster update with cached raid1..raid2 performs zero LibGetFrame lookups for raid3..raid40.
            ns.Api.Group.FireRosterChanged()
            ns.Api.Timer.Advance(0)
            assert.equals(2, LGF.getUnitFrameCalls)

            -- Growing roster to 3 members activates and anchors raid3.
            SetupRoster(true, {
                { unit = "raid1", guid = "Player-1-A", frame = frameA },
                { unit = "raid2", guid = "Player-1-B", frame = frameB },
                { unit = "raid3", guid = "Player-1-C", frame = frameC },
            })
            ns.Api.Group.FireRosterChanged()
            ns.Api.Timer.Advance(0)
            assert.equals(3, LGF.getUnitFrameCalls)
            assert.equals(frameC, FindHandleForUnit("raid3"):GetAnchor())
            assert.is_true(containersByUnit.raid3.parent.shown)
        end)

        it("supports delayed UnbindAuraRule with immediate hide and CancelAuraRuleUnbind", function()
            assert.is_true(RaidHighlight.BindAuraRule("DELAY_RULE", { filter = "HARMFUL" }, {
                includeParty = false,
                visible = true,
            }))
            local raid1Container = containersByUnit.raid1
            assert.is_true(raid1Container.parent.shown)

            -- Delayed unbind hides immediately and keeps the rule bound until the delay elapses.
            RaidHighlight.UnbindAuraRule("DELAY_RULE", { delay = 90 })
            assert.is_true(RaidHighlight.HasAuraRule("DELAY_RULE"))
            assert.is_false(raid1Container.parent.shown)

            ns.Api.Timer.Advance(89)
            assert.is_true(RaidHighlight.HasAuraRule("DELAY_RULE"))

            -- Cancelling prevents unbind even after the original deadline passes.
            RaidHighlight.CancelAuraRuleUnbind("DELAY_RULE")
            ns.Api.Timer.Advance(10)
            assert.is_true(RaidHighlight.HasAuraRule("DELAY_RULE"))

            -- Scheduling again and letting the full delay expire unbinds cleanly.
            RaidHighlight.UnbindAuraRule("DELAY_RULE", { delay = 90 })
            ns.Api.Timer.Advance(90)
            assert.is_false(RaidHighlight.HasAuraRule("DELAY_RULE"))
            assert.is_false(raid1Container.enabled)
        end)

        it("manages room-scoped bindings via CreateRoomRule with combat deferral and delayed unbind", function()
            local encounter = ns.BossEncounter.New({
                encounterID = 5099,
                instanceID = 3004,
                subzones = { "Test Boss Room" },
            })
            local enabled = true
            local visible = false
            local color = { r = 1, g = 0.2, b = 0.2 }

            local roomRule = RaidHighlight.CreateRoomRule({
                key = "ROOM_RULE",
                encounter = encounter,
                difficulties = { ns.Api.Instance.DIFFICULTY_MYTHIC_RAID },
                unbindDelay = 90,
                isEnabled = function()
                    return enabled
                end,
                isVisible = function()
                    return visible
                end,
                getColor = function()
                    return color
                end,
                buildSlotConfig = function()
                    return { filter = "HARMFUL", candidateFilters = { maxDuration = 20 } }
                end,
            })

            roomRule:Listen()
            assert.is_false(RaidHighlight.HasAuraRule("ROOM_RULE"))

            -- Entering room in combat defers binding until combat ends.
            ns.Api.Combat.inCombat = true
            ns.Api.Instance.info.instanceID = 3004
            ns.Api.Instance.info.difficultyID = ns.Api.Instance.DIFFICULTY_MYTHIC_RAID
            ns.Api.Instance.subZoneText = "Test Boss Room"
            ns.Api.Instance.FireZoneChangedIndoors()
            assert.is_false(RaidHighlight.HasAuraRule("ROOM_RULE"))

            ns.Api.Combat.inCombat = false
            ns.Api.Combat.FireLeave()
            assert.is_true(RaidHighlight.HasAuraRule("ROOM_RULE"))
            local raid1Container = containersByUnit.raid1
            assert.is_false(raid1Container.parent.shown)

            -- Visibility and color sync in place.
            visible = true
            color = { r = 0.2, g = 0.8, b = 0.4 }
            roomRule:Sync()
            assert.is_true(raid1Container.parent.shown)
            assert.same({ r = 0.2, g = 0.8, b = 0.4 }, FindHandleForUnit("raid1").style.color)

            -- Leaving room within same instance & difficulty hides immediately and defers unbind.
            ns.Api.Instance.subZoneText = "Hallway"
            ns.Api.Instance.FireZoneChangedIndoors()
            assert.is_true(RaidHighlight.HasAuraRule("ROOM_RULE"))
            assert.is_false(raid1Container.parent.shown)

            -- Returning before 90s cancels the delayed unbind.
            ns.Api.Timer.Advance(30)
            ns.Api.Instance.subZoneText = "Test Boss Room"
            ns.Api.Instance.FireZoneChangedIndoors()
            ns.Api.Timer.Advance(90)
            assert.is_true(RaidHighlight.HasAuraRule("ROOM_RULE"))

            -- Leaving the instance unbinds immediately.
            ns.Api.Instance.info.instanceID = 0
            ns.Api.Instance.subZoneText = ""
            ns.Api.Instance.FireEnteringWorld()
            assert.is_false(RaidHighlight.HasAuraRule("ROOM_RULE"))

            -- Re-enter and Dispose unbinds immediately and stops listening.
            ns.Api.Instance.info.instanceID = 3004
            ns.Api.Instance.subZoneText = "Test Boss Room"
            ns.Api.Instance.FireZoneChangedIndoors()
            assert.is_true(RaidHighlight.HasAuraRule("ROOM_RULE"))

            roomRule:Dispose()
            assert.is_false(RaidHighlight.HasAuraRule("ROOM_RULE"))

            ns.Api.Instance.subZoneText = "Hallway"
            ns.Api.Instance.FireZoneChangedIndoors()
            ns.Api.Instance.subZoneText = "Test Boss Room"
            ns.Api.Instance.FireZoneChangedIndoors()
            assert.is_false(RaidHighlight.HasAuraRule("ROOM_RULE"))
        end)
    end)
end)
