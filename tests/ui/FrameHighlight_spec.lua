local Loader = require("helpers.loader")

local HIGHLIGHT_PATH = "ui/FrameHighlight.lua"

local function FakeAnimationGroup(owner)
    local group = {
        owner = owner,
        looping = nil,
        animations = {},
        playing = false,
        playCount = 0,
        stopCount = 0,
    }

    function group:SetLooping(mode)
        self.looping = mode
    end

    function group:CreateAnimation(kind)
        local anim = {
            kind = kind,
            degrees = 0,
            duration = 0,
        }
        function anim:SetDegrees(degrees)
            self.degrees = degrees
        end
        function anim:SetDuration(duration)
            self.duration = duration
        end
        self.animations[#self.animations + 1] = anim
        return anim
    end

    function group:Play()
        self.playing = true
        self.playCount = self.playCount + 1
    end

    function group:Stop()
        self.playing = false
        self.stopCount = self.stopCount + 1
    end

    return group
end

local function FakeFrame(parent)
    local frame = {
        parent = parent,
        shown = true,
        points = {},
        width = 0,
        height = 0,
        scale = 1,
        strata = "MEDIUM",
        level = 1,
        mouseEnabled = true,
        clipsChildren = false,
        ignoreParentAlpha = false,
        scripts = {},
        hookedScripts = {},
        textures = {},
        children = {},
    }

    if parent and parent.children then
        parent.children[#parent.children + 1] = frame
    end

    function frame:SetSize(width, height)
        self.width = width
        self.height = height
    end

    function frame:SetWidth(width)
        self.width = width
    end

    function frame:SetHeight(height)
        self.height = height
    end

    function frame:GetWidth()
        return self.width
    end

    function frame:GetHeight()
        return self.height
    end

    function frame:GetEffectiveScale()
        return self.scale
    end

    function frame:SetFrameStrata(strata)
        self.strata = strata
    end

    function frame:GetFrameStrata()
        return self.strata
    end

    function frame:SetFrameLevel(level)
        self.level = level
    end

    function frame:GetFrameLevel()
        return self.level
    end

    function frame:EnableMouse(enabled)
        self.mouseEnabled = enabled == true
    end

    function frame:SetClipsChildren(enabled)
        self.clipsChildren = enabled == true
    end

    function frame:SetIgnoreParentAlpha(enabled)
        self.ignoreParentAlpha = enabled == true
    end

    function frame:SetParent(parentFrame)
        self.parent = parentFrame
    end

    function frame:GetParent()
        return self.parent
    end

    function frame:ClearAllPoints()
        self.points = {}
    end

    function frame:SetPoint(point, relativeTo, relativePoint, x, y)
        self.points[#self.points + 1] = {
            point = point,
            relativeTo = relativeTo,
            relativePoint = relativePoint,
            x = x or 0,
            y = y or 0,
        }
    end

    function frame:SetAllPoints(relativeTo)
        self.allPoints = relativeTo or self.parent
    end

    function frame:Show()
        self.shown = true
    end

    function frame:Hide()
        self.shown = false
    end

    function frame:IsShown()
        return self.shown
    end

    function frame:SetScript(event, handler)
        self.scripts[event] = handler
    end

    function frame:HookScript(event, handler)
        self.hookedScripts[event] = self.hookedScripts[event] or {}
        self.hookedScripts[event][#self.hookedScripts[event] + 1] = handler
    end

    function frame:CreateTexture(_, layer, _, sublevel)
        local tex = FakeFrame(self)
        tex.layer = layer
        tex.sublevel = sublevel or 0
        tex.animGroups = {}

        function tex:SetTexture(path)
            self.texture = path
        end

        function tex:SetColorTexture(r, g, b, a)
            self.color = { r = r, g = g, b = b, a = a }
        end

        function tex:SetVertexColor(r, g, b, a)
            self.vertexColor = { r = r, g = g, b = b, a = a }
        end

        function tex:SetBlendMode(mode)
            self.blendMode = mode
        end

        function tex:SetGradient(orientation, minColor, maxColor)
            self.gradient = {
                orientation = orientation,
                minColor = minColor,
                maxColor = maxColor,
            }
        end

        function tex:SetSnapToPixelGrid(enabled)
            self.snapToPixelGrid = enabled == true
        end

        function tex:SetTexelSnappingBias(bias)
            self.texelSnappingBias = bias
        end

        function tex:CreateAnimationGroup()
            local ag = FakeAnimationGroup(self)
            self.animGroups[#self.animGroups + 1] = ag
            return ag
        end

        self.textures[#self.textures + 1] = tex
        return tex
    end

    return frame
end

describe("FrameHighlight", function()
    local ns, Highlight, createdFrames
    local savedCreateFrame, savedCreateColor, savedGetPhysicalScreenSize, savedUIParent
    local fakeUIParent

    local function MakeHostFrame(width, height, strata, level)
        local host = FakeFrame(nil)
        host.width = width or 120
        host.height = height or 60
        host.strata = strata or "LOW"
        host.level = level or 10
        return host
    end

    local function CountKeys(t)
        local n = 0
        for _ in pairs(t) do
            n = n + 1
        end
        return n
    end

    before_each(function()
        savedCreateFrame = CreateFrame
        savedCreateColor = _G.CreateColor
        savedGetPhysicalScreenSize = _G.GetPhysicalScreenSize
        savedUIParent = _G.UIParent

        createdFrames = {}
        fakeUIParent = FakeFrame(nil)
        _G.UIParent = fakeUIParent
        _G.GetPhysicalScreenSize = function()
            return 1920, 768
        end
        _G.CreateColor = function(r, g, b, a)
            return { r = r, g = g, b = b, a = a }
        end

        ns = Loader.Load()
        CreateFrame = function(_, _, parent)
            local f = FakeFrame(parent)
            createdFrames[#createdFrames + 1] = f
            return f
        end
        assert(loadfile(HIGHLIGHT_PATH))(Loader.ADDON_NAME, ns)
        Highlight = ns.FrameHighlight
    end)

    after_each(function()
        CreateFrame = savedCreateFrame
        _G.CreateColor = savedCreateColor
        _G.GetPhysicalScreenSize = savedGetPhysicalScreenSize
        _G.UIParent = savedUIParent
    end)

    describe("imperative mode", function()
        it("attaches a taint-safe mouse-transparent overlay without writing fields to targetFrame", function()
            local host = MakeHostFrame(120, 60, "LOW", 10)
            local initialKeyCount = CountKeys(host)

            Highlight.Apply(host)

            assert.is_true(Highlight.IsHighlighted(host))
            assert.equals(initialKeyCount, CountKeys(host))

            -- Overlay + 4 clip frames + 1 corner frame = 6 created frames.
            assert.equals(6, #createdFrames)
            local overlay = createdFrames[1]
            assert.is_true(overlay:GetParent() == host)
            assert.is_false(overlay.mouseEnabled)
            assert.equals("LOW", overlay:GetFrameStrata())
            assert.equals(25, overlay:GetFrameLevel())
            assert.is_true(overlay.ignoreParentAlpha)

            for i = 2, 5 do
                local clip = createdFrames[i]
                assert.is_false(clip.mouseEnabled)
                assert.is_true(clip.clipsChildren)
                assert.equals("LOW", clip:GetFrameStrata())
                assert.equals(26, clip:GetFrameLevel())
            end

            local cornerFrame = createdFrames[6]
            assert.is_false(cornerFrame.mouseEnabled)
            assert.equals("LOW", cornerFrame:GetFrameStrata())
            assert.equals(27, cornerFrame:GetFrameLevel())
            assert.is_false(cornerFrame:IsShown())
        end)

        it("builds all four visual layers with expected gradients, sheen texture, and diagonal size", function()
            local host = MakeHostFrame(100, 50)
            Highlight.Apply(host, {
                color = { 0.2, 0.8, 1.0 },
                thickness = 2,
                shadowAlpha = 0.6,
                cycleDuration = 2.0,
            })

            local overlay = createdFrames[1]
            -- 4 shadow textures (BORDER -2) + 4 outer black (BORDER 0) + 4 base border (BORDER 0).
            assert.equals(12, #overlay.textures)

            local shadowTop, shadowBottom, shadowLeft, shadowRight =
                overlay.textures[1], overlay.textures[2], overlay.textures[3], overlay.textures[4]
            assert.equals("BORDER", shadowTop.layer)
            assert.equals(-2, shadowTop.sublevel)
            assert.equals(ns.Assets.Textures.WHITE, shadowTop.texture)
            -- min(10px, min(100, 50) * 0.22) = min(10, 11) = 10.
            assert.equals(10, shadowTop.height)
            assert.equals("VERTICAL", shadowTop.gradient.orientation)
            assert.equals(0, shadowTop.gradient.minColor.a)
            assert.equals(0.6, shadowTop.gradient.maxColor.a)

            assert.equals("VERTICAL", shadowBottom.gradient.orientation)
            assert.equals(0.6, shadowBottom.gradient.minColor.a)
            assert.equals(0, shadowBottom.gradient.maxColor.a)

            assert.equals("HORIZONTAL", shadowLeft.gradient.orientation)
            assert.equals(0.6, shadowLeft.gradient.minColor.a)
            assert.equals(0, shadowLeft.gradient.maxColor.a)

            assert.equals("HORIZONTAL", shadowRight.gradient.orientation)
            assert.equals(0.6, shadowRight.gradient.minColor.a)
            assert.equals(0, shadowRight.gradient.maxColor.a)

            -- Sheen textures inside the 4 clip frames.
            local expectedDiag = math.ceil(math.sqrt(100 * 100 + 50 * 50)) + 4
            for i = 2, 5 do
                local tex = createdFrames[i].textures[1]
                assert.equals(ns.Assets.Textures.FRAME_SHEEN, tex.texture)
                assert.equals("ADD", tex.blendMode)
                assert.equals(expectedDiag, tex.width)
                assert.equals(expectedDiag, tex.height)
                assert.equals(0.2, tex.vertexColor.r)
                assert.equals(0.8, tex.vertexColor.g)
                assert.equals(1.0, tex.vertexColor.b)
                assert.equals(1, tex.vertexColor.a)

                local ag = tex.animGroups[1]
                assert.equals("REPEAT", ag.looping)
                assert.is_true(ag.playing)
                assert.equals(1, ag.playCount)
                assert.equals(-360, ag.animations[1].degrees)
                assert.equals(2.0, ag.animations[1].duration)
            end
        end)

        it("hides shadow textures when shadowAlpha is zero or negative", function()
            local host = MakeHostFrame(100, 50)
            Highlight.Apply(host, { shadowAlpha = 0 })

            local overlay = createdFrames[1]
            for i = 1, 4 do
                assert.is_false(overlay.textures[i]:IsShown())
            end

            Highlight.UpdateStyle(host, { shadowAlpha = 0.5 })
            for i = 1, 4 do
                assert.is_true(overlay.textures[i]:IsShown())
            end
        end)

        it("does not restart rotation animations on UpdateStyle when cycleDuration is unchanged", function()
            local host = MakeHostFrame(100, 50)
            Highlight.Apply(host, { cycleDuration = 2.2, thickness = 2 })

            Highlight.UpdateStyle(host, {
                color = { r = 0.0, g = 0.9, b = 1.0 },
                thickness = 3,
                cornerAccents = true,
            })

            for i = 2, 5 do
                local ag = createdFrames[i].textures[1].animGroups[1]
                assert.equals(1, ag.playCount)
                assert.equals(1, ag.stopCount)
                assert.is_true(ag.playing)
            end

            -- Changing cycleDuration restarts all 4 animations synchronously.
            Highlight.UpdateStyle(host, { cycleDuration = 1.4 })
            for i = 2, 5 do
                local ag = createdFrames[i].textures[1].animGroups[1]
                assert.equals(2, ag.playCount)
                assert.equals(2, ag.stopCount)
                assert.equals(1.4, ag.animations[1].duration)
            end
        end)

        it("recycles overlays cleanly through the pool on Clear and ClearAll", function()
            local hostA = MakeHostFrame(120, 60)
            local hostB = MakeHostFrame(80, 40)

            Highlight.Apply(hostA)
            local overlayA = createdFrames[1]
            assert.equals(6, #createdFrames)

            Highlight.Clear(hostA)
            assert.is_false(Highlight.IsHighlighted(hostA))
            assert.is_false(overlayA:IsShown())
            assert.is_true(overlayA:GetParent() == fakeUIParent)
            assert.equals(0, #overlayA.points)
            for i = 2, 5 do
                assert.is_false(createdFrames[i].textures[1].animGroups[1].playing)
            end

            -- Re-applying to another host reuses the pooled overlay without creating new frames.
            Highlight.Apply(hostB, { cornerAccents = true })
            assert.equals(6, #createdFrames)
            assert.is_true(Highlight.IsHighlighted(hostB))
            assert.is_true(overlayA:GetParent() == hostB)
            assert.is_true(overlayA:IsShown())
            assert.is_true(createdFrames[6]:IsShown())

            Highlight.ClearAll()
            assert.is_false(Highlight.IsHighlighted(hostB))
            assert.is_false(overlayA:IsShown())
        end)

        it("preserves individual frame colors during UpdateAllStyles when color is omitted", function()
            local hostA = MakeHostFrame(100, 50)
            local hostB = MakeHostFrame(100, 50)

            Highlight.Apply(hostA, { color = { 1, 0, 0 }, thickness = 2 })
            Highlight.Apply(hostB, { color = { 0, 1, 0 }, thickness = 2 })

            Highlight.UpdateAllStyles({ thickness = 4, cornerAccents = true })

            local baseA = createdFrames[1].textures[9]
            local baseB = createdFrames[7].textures[9]
            assert.equals(1, baseA.color.r)
            assert.equals(0, baseA.color.g)
            assert.equals(0, baseB.color.r)
            assert.equals(1, baseB.color.g)
            assert.equals(4, baseA.height)
            assert.equals(4, baseB.height)
            assert.is_true(createdFrames[6]:IsShown())
            assert.is_true(createdFrames[12]:IsShown())
        end)

        it("recalculates shadow width and sheen diagonal size on OnSizeChanged", function()
            local host = MakeHostFrame(120, 60)
            Highlight.Apply(host, { shadowAlpha = 0.6 })

            local overlay = createdFrames[1]
            local onSizeChanged = overlay.scripts.OnSizeChanged
            assert.equals("function", type(onSizeChanged))

            -- Tiny 30x20 frame: shadow width = min(10, 20 * 0.22) = 4.4.
            onSizeChanged(overlay, 30, 20)
            assert.equals(4.4, overlay.textures[1].height)

            local expectedDiag = math.ceil(math.sqrt(30 * 30 + 20 * 20)) + 4
            for i = 2, 5 do
                local tex = createdFrames[i].textures[1]
                assert.equals(expectedDiag, tex.width)
                assert.equals(expectedDiag, tex.height)
            end
        end)

        it("aligns border thickness and inset to physical pixels under UI scale", function()
            _G.GetPhysicalScreenSize = function()
                return 2560, 1440
            end
            local host = MakeHostFrame(120, 60)
            Highlight.Apply(host, { thickness = 3, inset = 2 })

            local overlay = createdFrames[1]
            local pixel = 768 / 1440
            assert.equals(2 * pixel, overlay.points[1].x)
            assert.equals(-2 * pixel, overlay.points[1].y)
            assert.equals(3 * pixel, overlay.textures[9].height)
            assert.equals(pixel, overlay.textures[5].height)
        end)
    end)

    describe("declarative Attach mode", function()
        it("decouples parent from anchor without hooking parent scripts or entering activeOverlays", function()
            local parentFrame = MakeHostFrame(20, 20, "HIGH", 50)
            local anchorFrame = MakeHostFrame(120, 60, "LOW", 10)

            local handle = Highlight.Attach(parentFrame, anchorFrame, {
                color = { 0.1, 0.9, 0.5 },
                frameLevelOffset = 20,
            })

            assert.is_true(handle ~= nil)
            assert.equals(anchorFrame, handle:GetAnchor())
            assert.is_false(Highlight.IsHighlighted(parentFrame))
            assert.is_false(Highlight.IsHighlighted(anchorFrame))
            assert.is_nil(parentFrame.scripts.OnShow)
            assert.is_nil(parentFrame.scripts.OnHide)
            assert.is_nil(parentFrame.hookedScripts.OnShow)
            assert.is_nil(parentFrame.hookedScripts.OnHide)

            local overlay = createdFrames[1]
            assert.is_true(overlay:GetParent() == parentFrame)
            assert.is_true(overlay:IsShown())
            assert.equals("LOW", overlay:GetFrameStrata())
            assert.equals(30, overlay:GetFrameLevel())
            assert.equals(31, createdFrames[2]:GetFrameLevel())
            assert.equals(32, createdFrames[6]:GetFrameLevel())
            assert.equals(anchorFrame, overlay.points[1].relativeTo)
            assert.equals(anchorFrame, overlay.points[2].relativeTo)

            -- Rotation animations are running immediately.
            for i = 2, 5 do
                assert.is_true(createdFrames[i].textures[1].animGroups[1].playing)
            end

            -- Imperative ClearAll and UpdateAllStyles must not disturb attached handles.
            Highlight.ClearAll()
            Highlight.UpdateAllStyles({ thickness = 5 })
            assert.is_true(overlay:IsShown())
            assert.equals(2, overlay.textures[9].height)
        end)

        it("supports nil initial anchor in hidden standby state and later SetAnchor binding/switching", function()
            local parentFrame = MakeHostFrame(20, 20)
            local anchorA = MakeHostFrame(100, 50, "LOW", 5)
            local anchorB = MakeHostFrame(200, 100, "MEDIUM", 12)

            local handle = Highlight.Attach(parentFrame, nil, {
                color = { 1, 0.5, 0 },
                inset = 2,
                frameLevelOffset = 15,
            })

            local overlay = createdFrames[1]
            assert.is_nil(handle:GetAnchor())
            assert.is_false(overlay:IsShown())
            assert.equals(0, #overlay.points)
            -- Animations stay stopped while in unanchored standby.
            for i = 2, 5 do
                assert.is_false(createdFrames[i].textures[1].animGroups[1].playing)
                assert.equals(0, createdFrames[i].textures[1].animGroups[1].playCount)
            end

            -- Bind to anchorA -> starts animations.
            handle:SetAnchor(anchorA)
            assert.equals(anchorA, handle:GetAnchor())
            assert.is_true(overlay:IsShown())
            assert.equals("LOW", overlay:GetFrameStrata())
            assert.equals(20, overlay:GetFrameLevel())
            assert.equals(anchorA, overlay.points[1].relativeTo)
            assert.equals(2, overlay.points[1].x)
            local diagA = math.ceil(math.sqrt(96 * 96 + 46 * 46)) + 4
            assert.equals(diagA, createdFrames[2].textures[1].width)
            for i = 2, 5 do
                assert.is_true(createdFrames[i].textures[1].animGroups[1].playing)
                assert.equals(1, createdFrames[i].textures[1].animGroups[1].playCount)
            end

            -- Switch to anchorB -> keeps animations running without restarting.
            handle:SetAnchor(anchorB)
            assert.equals(anchorB, handle:GetAnchor())
            assert.is_true(overlay:IsShown())
            assert.equals("MEDIUM", overlay:GetFrameStrata())
            assert.equals(27, overlay:GetFrameLevel())
            assert.equals(anchorB, overlay.points[1].relativeTo)
            local diagB = math.ceil(math.sqrt(196 * 196 + 96 * 96)) + 4
            assert.equals(diagB, createdFrames[2].textures[1].width)
            for i = 2, 5 do
                assert.is_true(createdFrames[i].textures[1].animGroups[1].playing)
                assert.equals(1, createdFrames[i].textures[1].animGroups[1].playCount)
            end

            -- Detach anchor back to nil -> stops animations.
            handle:SetAnchor(nil)
            assert.is_nil(handle:GetAnchor())
            assert.is_false(overlay:IsShown())
            assert.equals(0, #overlay.points)
            for i = 2, 5 do
                assert.is_false(createdFrames[i].textures[1].animGroups[1].playing)
            end
        end)

        it("hot-updates style and frameLevelOffset without restarting unchanged animations", function()
            local parentFrame = MakeHostFrame(20, 20)
            local anchor = MakeHostFrame(120, 60, "LOW", 10)

            local handle = Highlight.Attach(parentFrame, anchor, {
                color = { 1, 0, 0 },
                thickness = 2,
                inset = 0,
                cycleDuration = 2.2,
                frameLevelOffset = 15,
            })

            local overlay = createdFrames[1]
            handle:UpdateStyle({
                color = { 0, 1, 1 },
                thickness = 4,
                inset = 3,
                cornerAccents = true,
                ignoreRangeAlpha = false,
                frameLevelOffset = 25,
            })

            assert.equals(35, overlay:GetFrameLevel())
            assert.equals(36, createdFrames[2]:GetFrameLevel())
            assert.equals(37, createdFrames[6]:GetFrameLevel())
            assert.equals(3, overlay.points[1].x)
            assert.equals(4, overlay.textures[9].height)
            assert.is_true(createdFrames[6]:IsShown())
            assert.is_false(overlay.ignoreParentAlpha)

            for i = 2, 5 do
                local ag = createdFrames[i].textures[1].animGroups[1]
                assert.equals(1, ag.playCount)
                assert.equals(1, ag.stopCount)
            end

            handle:UpdateStyle({ cycleDuration = 1.5 })
            for i = 2, 5 do
                local ag = createdFrames[i].textures[1].animGroups[1]
                assert.equals(2, ag.playCount)
                assert.equals(2, ag.stopCount)
                assert.equals(1.5, ag.animations[1].duration)
            end
        end)

        it("releases idempotently, returns overlay to pool, and ignores subsequent handle calls", function()
            local parentFrame = MakeHostFrame(20, 20)
            local anchor = MakeHostFrame(120, 60)

            local handle = Highlight.Attach(parentFrame, anchor)
            local overlay = createdFrames[1]
            assert.equals(6, #createdFrames)

            handle:Release()
            assert.is_nil(handle:GetAnchor())
            assert.is_false(overlay:IsShown())
            assert.is_true(overlay:GetParent() == fakeUIParent)
            assert.equals(0, #overlay.points)
            for i = 2, 5 do
                assert.is_false(createdFrames[i].textures[1].animGroups[1].playing)
            end

            -- Second Release and post-release calls are safe no-ops.
            handle:Release()
            handle:SetAnchor(anchor)
            handle:UpdateStyle({ thickness = 5 })
            assert.is_nil(handle:GetAnchor())
            assert.is_false(overlay:IsShown())

            -- Next Attach/Apply reuses the pooled overlay without creating new frames.
            local secondHandle = Highlight.Attach(parentFrame, anchor)
            assert.equals(6, #createdFrames)
            assert.is_true(overlay:GetParent() == parentFrame)
            assert.is_true(overlay:IsShown())
            secondHandle:Release()
        end)

        it("skips forbidden overlay access during SetAnchor, UpdateStyle, OnSizeChanged, and Release", function()
            local parentFrame = MakeHostFrame(20, 20)
            local anchorA = MakeHostFrame(120, 60, "LOW", 10)
            local anchorB = MakeHostFrame(140, 70, "HIGH", 25)

            local handle = Highlight.Attach(parentFrame, anchorA, {
                color = { 1, 0, 0 },
                thickness = 2,
                inset = 0,
            })
            local overlay = createdFrames[1]
            assert.equals(anchorA, handle:GetAnchor())

            -- Simulate AuraContainer applying DenyTaintedAccessWhenAurasAreSecret to overlay.
            local accessible = false
            overlay.CanBeAccessedInContext = function()
                return accessible
            end
            local origSetFrameStrata = overlay.SetFrameStrata
            function overlay:SetFrameStrata(strata)
                if not accessible then
                    error("calling 'SetFrameStrata' on bad self (Attempt to access forbidden object)")
                end
                return origSetFrameStrata(self, strata)
            end

            -- SetAnchor and UpdateStyle return false without touching forbidden overlay.
            assert.is_false(handle:SetAnchor(anchorB))
            assert.equals(anchorA, handle:GetAnchor())
            assert.equals("LOW", overlay:GetFrameStrata())

            assert.is_false(handle:UpdateStyle({ thickness = 4, inset = 2 }))
            assert.equals(2, overlay.textures[9].height)

            -- OnSizeChanged is a safe no-op while forbidden.
            overlay.scripts.OnSizeChanged(overlay, 160, 80)

            -- Once access returns, SetAnchor and UpdateStyle succeed normally.
            accessible = true
            assert.is_true(handle:SetAnchor(anchorB))
            assert.equals(anchorB, handle:GetAnchor())
            assert.equals("HIGH", overlay:GetFrameStrata())
            assert.is_true(handle:UpdateStyle({ thickness = 4, inset = 2 }))
            assert.equals(4, overlay.textures[9].height)
            assert.equals(2, overlay.points[1].x)

            -- Releasing while forbidden does not error and does not poison the overlay pool.
            accessible = false
            handle:Release()
            assert.is_nil(handle:GetAnchor())

            -- Next Attach allocates a fresh overlay instead of reusing the forbidden one.
            local freshHandle = Highlight.Attach(parentFrame, anchorA)
            assert.equals(12, #createdFrames)
            freshHandle:Release()
        end)
    end)
end)
