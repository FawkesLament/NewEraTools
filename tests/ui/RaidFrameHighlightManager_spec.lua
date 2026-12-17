local Loader = require("helpers.loader")

local MANAGER_PATH = "ui/RaidFrameHighlightManager.lua"

local function FakeRenderer()
    local renderer = {
        active = {},
        applyCalls = {},
        updateCalls = {},
        clearCalls = {},
        clearAllCount = 0,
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

describe("RaidFrameHighlightManager", function()
    local savedLibStub
    local ns
    local Manager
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
        ns.RaidFrameHighlight = Renderer
        assert(loadfile(MANAGER_PATH))(Loader.ADDON_NAME, ns)
        Manager = ns.RaidFrameHighlightManager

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
            assert.equals(frameA, Manager.GetUnitFrame("raid1"))
            assert.is_true(LGF.lastOptions.ignorePlayerFrame)
            assert.is_true(LGF.lastOptions.ignoreTargetFrame)
            assert.is_true(LGF.lastOptions.ignoreTargettargetFrame)

            assert.is_nil(Manager.GetUnitFrame(nil))
            assert.is_nil(Manager.GetUnitFrame(""))
            assert.is_nil(Manager.GetUnitFrame("raid99"))
        end)

        it("returns nil from GetUnitFrame when LibGetFrame is unavailable", function()
            _G.LibStub = function()
                return nil
            end
            assert.is_nil(Manager.GetUnitFrame("raid1"))
        end)

        it("ignores invalid keys and units without GUID", function()
            assert.is_false(Manager.HighlightUnit("raid1", "", { 1, 0, 0 }))
            assert.is_false(Manager.HighlightUnit("raid1", nil, { 1, 0, 0 }))
            assert.is_false(Manager.HighlightUnit("raid99", "TEST", { 1, 0, 0 }))
            assert.equals(0, Manager.GetActiveCount())
            assert.equals(0, #Renderer.applyCalls)
        end)

        it("never writes custom fields onto host frames", function()
            assert.is_true(Manager.HighlightUnit("raid1", "TEST", { 1, 0.84, 0 }))
            assert.is_nil(next(frameA))
        end)
    end)

    describe("multi-source priority arbitration and fallback", function()
        it("arbitrates by priority and breaks ties by most recent write", function()
            assert.is_true(Manager.HighlightUnit("raid1", "LOW", { color = { 1, 0.84, 0 }, priority = 1 }))
            assert.same({ r = 1, g = 0.84, b = 0 }, Renderer.active[frameA].color)

            assert.is_true(Manager.HighlightUnit("raid1", "HIGH", { color = { 0, 1, 1 }, priority = 10 }))
            assert.same({ r = 0, g = 1, b = 1 }, Renderer.active[frameA].color)

            -- Lower priority added later does not override HIGH.
            assert.is_true(Manager.HighlightUnit("raid1", "MID", { color = { 1, 0, 0 }, priority = 5 }))
            assert.same({ r = 0, g = 1, b = 1 }, Renderer.active[frameA].color)

            -- Same priority as HIGH overrides because seq is newer.
            assert.is_true(Manager.HighlightUnit("raid1", "HIGH_2", { color = { 0.5, 0, 1 }, priority = 10 }))
            assert.same({ r = 0.5, g = 0, b = 1 }, Renderer.active[frameA].color)
        end)

        it("falls back to next-highest priority when top key is cleared and resets styleOverride", function()
            assert.is_true(Manager.HighlightUnit("raid1", "TEST_A", { color = { 1, 0.84, 0 }, priority = 1 }))
            assert.is_true(Manager.HighlightUnit("raid1", "TEST_B", {
                color = { 0, 1, 1 },
                priority = 10,
                styleOverride = { thickness = 5, cornerAccents = true },
            }))
            assert.equals(5, Renderer.active[frameA].thickness)
            assert.is_true(Renderer.active[frameA].cornerAccents)

            Manager.ClearUnit("raid1", "TEST_B")
            assert.same({ r = 1, g = 0.84, b = 0 }, Renderer.active[frameA].color)
            assert.equals(2, Renderer.active[frameA].thickness)
            assert.is_false(Renderer.active[frameA].cornerAccents)
            assert.equals(1, Manager.GetActiveCount())

            Manager.ClearUnit("raid1", "TEST_A")
            assert.is_nil(Renderer.active[frameA])
            assert.equals(0, Manager.GetActiveCount())
        end)

        it("clears all keys on a unit when key is omitted", function()
            Manager.HighlightUnit("raid1", "A", { 1, 0, 0 })
            Manager.HighlightUnit("raid1", "B", { color = { 0, 1, 0 }, priority = 5 })
            Manager.HighlightUnit("raid2", "A", { 0, 0, 1 })
            assert.equals(2, Manager.GetActiveCount())

            Manager.ClearUnit("raid1")
            assert.is_nil(Renderer.active[frameA])
            assert.same({ r = 0, g = 0, b = 1 }, Renderer.active[frameB].color)
            assert.equals(1, Manager.GetActiveCount())
        end)

        it("clears a key across all units via ClearByKey while preserving other keys", function()
            Manager.HighlightUnit("raid1", "SHARED", { color = { 0, 1, 1 }, priority = 10 })
            Manager.HighlightUnit("raid1", "KEEP", { color = { 1, 0.84, 0 }, priority = 1 })
            Manager.HighlightUnit("raid2", "SHARED", { color = { 0, 1, 1 }, priority = 10 })
            assert.equals(2, Manager.GetActiveCount())

            Manager.ClearByKey("SHARED")
            assert.same({ r = 1, g = 0.84, b = 0 }, Renderer.active[frameA].color)
            assert.is_nil(Renderer.active[frameB])
            assert.equals(1, Manager.GetActiveCount())

            Manager.ClearByKey("KEEP")
            assert.is_nil(Renderer.active[frameA])
            assert.equals(0, Manager.GetActiveCount())
        end)

        it("clears all state and calls renderer ClearAll", function()
            Manager.HighlightUnit("raid1", "A", { 1, 0, 0 })
            Manager.HighlightUnit("raid2", "B", { 0, 1, 0 })
            Manager.ClearAll()
            assert.equals(0, Manager.GetActiveCount())
            assert.equals(1, Renderer.clearAllCount)
            assert.is_nil(Renderer.active[frameA])
            assert.is_nil(Renderer.active[frameB])
        end)
    end)

    describe("GUID tracking, roster changes, and LibGetFrame callbacks", function()
        it("migrates highlights cleanly on subgroup swap and clears stale frames on GROUP_ROSTER_UPDATE", function()
            Manager.HighlightUnit("raid1", "MARK", { 1, 0.84, 0 })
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
            assert.equals(1, Manager.GetActiveCount())
        end)

        it("removes highlights for members who leave on GROUP_ROSTER_UPDATE or PLAYER_ENTERING_WORLD", function()
            Manager.HighlightUnit("raid2", "MARK", { 0, 1, 1 })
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
            assert.equals(0, Manager.GetActiveCount())
        end)

        it("re-anchors both old and new GUIDs on FRAME_UNIT_UPDATE", function()
            Manager.HighlightUnit("raid1", "A_MARK", { 1, 0.84, 0 })
            Manager.HighlightUnit("raid2", "B_MARK", { 0, 1, 1 })

            -- frameA now holds raid2 (B), frameB now holds raid1 (A).
            LGF.framesByUnit.raid1 = frameB
            LGF.framesByUnit.raid2 = frameA
            LGF.Fire("FRAME_UNIT_UPDATE", frameA, "raid2", "raid1")

            assert.same({ r = 0, g = 1, b = 1 }, Renderer.active[frameA].color)
            assert.same({ r = 1, g = 0.84, b = 0 }, Renderer.active[frameB].color)
        end)

        it("clears removed frame on FRAME_UNIT_REMOVED and re-attaches when a new frame appears", function()
            Manager.HighlightUnit("raid1", "MARK", { 1, 0.84, 0 })
            assert.same({ r = 1, g = 0.84, b = 0 }, Renderer.active[frameA].color)

            -- Frame disappears temporarily.
            LGF.framesByUnit.raid1 = nil
            LGF.framesByUnit.player = nil
            LGF.Fire("FRAME_UNIT_REMOVED", frameA, "raid1")

            assert.is_nil(Renderer.active[frameA])
            assert.equals(1, Manager.GetActiveCount())

            -- New frame appears for raid1.
            LGF.framesByUnit.raid1 = frameC
            LGF.Fire("FRAME_UNIT_ADDED", frameC, "raid1")

            assert.same({ r = 1, g = 0.84, b = 0 }, Renderer.active[frameC].color)
        end)

        it("does not lose raid frame binding when a non-raid frame updates for a highlighted unit", function()
            Manager.HighlightUnit("raid1", "MARK", { 1, 0.84, 0 })
            ns.Api.Unit.guids.target = "Player-1-A"
            LGF.framesByUnit.target = nil

            local targetFrame = {}
            LGF.Fire("FRAME_UNIT_UPDATE", targetFrame, "target", nil)

            assert.same({ r = 1, g = 0.84, b = 0 }, Renderer.active[frameA].color)
        end)
    end)

    describe("base style injection and RefreshAllStyles", function()
        it("hot-updates base style via SetBaseStyle and RefreshAllStyles while keeping per-unit colors", function()
            Manager.HighlightUnit("raid1", "A", { 1, 0.84, 0 })
            Manager.HighlightUnit("raid2", "B", { 0, 1, 1 })

            Manager.SetBaseStyle({ thickness = 4, cornerAccents = true, inset = 2 })
            Manager.RefreshAllStyles()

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
            Manager.SetStyleProvider(function()
                return liveStyle
            end)

            Manager.HighlightUnit("raid1", "A", { 1, 0, 0 })
            assert.equals(3, Renderer.active[frameA].thickness)
            assert.equals(0.4, Renderer.active[frameA].shadowAlpha)
            assert.is_false(Renderer.active[frameA].cornerAccents)

            liveStyle.thickness = 5
            liveStyle.cornerAccents = true
            Manager.RefreshAllStyles()

            assert.equals(5, Renderer.active[frameA].thickness)
            assert.is_true(Renderer.active[frameA].cornerAccents)
            assert.same({ r = 1, g = 0, b = 0 }, Renderer.active[frameA].color)
        end)
    end)
end)
