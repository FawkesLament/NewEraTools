describe("VignetteAlert", function()
    local ns, originalCreateFrame, originalUIParent
    local createdFrames, fakeUIParent, inCombat

    local function FakeAnimationGroup()
        local group = {
            playing = false,
            playCount = 0,
            stopCount = 0,
            animations = {},
        }
        function group:SetLooping(mode)
            self.looping = mode
        end
        function group:CreateAnimation(kind)
            local anim = { kind = kind }
            function anim:SetFromAlpha(value)
                self.fromAlpha = value
            end
            function anim:SetToAlpha(value)
                self.toAlpha = value
            end
            function anim:SetDuration(value)
                self.duration = value
            end
            function anim:SetSmoothing(value)
                self.smoothing = value
            end
            function anim:SetDegrees(value)
                self.degrees = value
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
        function group:IsPlaying()
            return self.playing
        end
        return group
    end

    local function FakeTexture(layer)
        local texture = {
            layer = layer,
            shown = true,
            points = {},
            animGroups = {},
        }
        function texture:SetAllPoints(target)
            self.allPointsTarget = target or true
        end
        function texture:SetPoint(...)
            self.points[#self.points + 1] = { ... }
        end
        function texture:ClearAllPoints()
            self.points = {}
        end
        function texture:SetSize(width, height)
            self.size = { width = width, height = height }
        end
        function texture:SetTexture(path)
            self.texturePath = path
        end
        function texture:SetBlendMode(mode)
            self.blendMode = mode
        end
        function texture:SetDesaturated(enabled)
            self.desaturated = enabled == true
        end
        function texture:SetVertexColor(r, g, b, a)
            self.vertexColor = { r = r, g = g, b = b, a = a }
        end
        function texture:SetAlpha(alpha)
            self.alpha = alpha
        end
        function texture:Show()
            self.shown = true
        end
        function texture:Hide()
            self.shown = false
        end
        function texture:CreateAnimationGroup()
            local group = FakeAnimationGroup()
            self.animGroups[#self.animGroups + 1] = group
            return group
        end
        return texture
    end

    local function FakeLabel(font)
        local label = {
            font = font,
            text = "",
            shown = true,
            points = {},
        }
        function label:SetJustifyH(value)
            self.justifyH = value
        end
        function label:SetJustifyV(value)
            self.justifyV = value
        end
        function label:SetWordWrap(value)
            self.wordWrap = value
        end
        function label:SetTextColor(r, g, b, a)
            self.color = { r = r, g = g, b = b, a = a }
        end
        function label:SetText(value)
            self.text = value
        end
        function label:SetPoint(...)
            self.points[#self.points + 1] = { ... }
        end
        function label:ClearAllPoints()
            self.points = {}
        end
        function label:Show()
            self.shown = true
        end
        function label:Hide()
            self.shown = false
        end
        return label
    end

    local function FakeFrame(frameType, name, parent)
        local frame = {
            frameType = frameType,
            name = name,
            parent = parent,
            shown = true,
            mouseEnabled = true,
            points = {},
            textures = {},
            labels = {},
            animGroups = {},
            scripts = {},
        }
        function frame:SetSize(width, height)
            self.size = { width = width, height = height }
        end
        function frame:SetFrameStrata(strata)
            self.strata = strata
        end
        function frame:SetAlpha(alpha)
            self.alpha = alpha
        end
        function frame:EnableMouse(enabled)
            self.mouseEnabled = enabled
        end
        function frame:SetAllPoints(target)
            self.allPointsTarget = target or true
        end
        function frame:SetPoint(...)
            self.points[#self.points + 1] = { ... }
        end
        function frame:ClearAllPoints()
            self.points = {}
        end
        function frame:Show()
            self.shown = true
        end
        function frame:Hide()
            self.shown = false
        end
        function frame:SetShown(shown)
            self.shown = shown == true
        end
        function frame:IsShown()
            return self.shown
        end
        function frame:SetScript(event, handler)
            self.scripts[event] = handler
        end
        function frame:HookScript(event, handler)
            self.hooks = self.hooks or {}
            self.hooks[event] = self.hooks[event] or {}
            self.hooks[event][#self.hooks[event] + 1] = handler
        end
        function frame:CreateAnimationGroup()
            local group = FakeAnimationGroup()
            self.animGroups[#self.animGroups + 1] = group
            return group
        end
        function frame:CreateTexture(_, layer)
            local texture = FakeTexture(layer)
            self.textures[#self.textures + 1] = texture
            return texture
        end
        createdFrames[#createdFrames + 1] = frame
        return frame
    end

    before_each(function()
        originalCreateFrame = CreateFrame
        originalUIParent = _G.UIParent
        createdFrames = {}
        inCombat = false
        fakeUIParent = { name = "UIParent" }
        _G.UIParent = fakeUIParent
        CreateFrame = FakeFrame

        ns = {
            ADDON_NAME = "NewEraTools",
            Assets = {
                Textures = {
                    LOW_HEALTH = "Interface\\FullScreenTextures\\LowHealth",
                },
            },
            Api = {
                Combat = {
                    IsLockedDown = function()
                        return inCombat
                    end,
                },
            },
        }

        assert(loadfile("ui/VignetteAlert.lua"))("NewEraTools", ns)
    end)

    after_each(function()
        CreateFrame = originalCreateFrame
        _G.UIParent = originalUIParent
    end)

    it("requires an explicit color in Create and StartPreview", function()
        assert.is_false((pcall(ns.VignetteAlert.Create)))
        assert.is_false((pcall(ns.VignetteAlert.Create, nil, {})))
        assert.is_false((pcall(ns.VignetteAlert.Create, nil, { color = { r = 1, g = 0 } })))
        assert.is_false((pcall(ns.VignetteAlert.StartPreview, "ModuleA")))
        assert.is_false((pcall(ns.VignetteAlert.StartPreview, "ModuleA", {})))
    end)

    it("separates parent from screen anchors and pre-starts the breathing vignette animation", function()
        local auraSlot = { name = "AuraSlot" }
        local alert = ns.VignetteAlert.Create(auraSlot, {
            color = { r = 0.545, g = 0, b = 0.545 },
        })

        local rootFrame = createdFrames[1]
        local vignetteFrame = createdFrames[2]
        local badgeFrame = createdFrames[3]

        assert.equals(rootFrame, alert:GetFrame())
        assert.equals(auraSlot, rootFrame.parent)
        assert.is_false(rootFrame.shown)
        assert.is_false(rootFrame.mouseEnabled)

        assert.equals(rootFrame, vignetteFrame.parent)
        assert.equals(fakeUIParent, vignetteFrame.allPointsTarget)
        assert.equals("BACKGROUND", vignetteFrame.strata)
        assert.is_false(vignetteFrame.mouseEnabled)
        assert.is_true(vignetteFrame.shown)

        assert.equals(3, #vignetteFrame.textures)
        for index = 1, 3 do
            local vignetteTex = vignetteFrame.textures[index]
            assert.equals("Interface\\FullScreenTextures\\LowHealth", vignetteTex.texturePath)
            assert.equals("ADD", vignetteTex.blendMode)
            assert.is_true(vignetteTex.desaturated)
            assert.same({ r = 0.545, g = 0, b = 0.545, a = 1 }, vignetteTex.vertexColor)
            assert.is_true(vignetteTex.shown)
        end
        assert.equals(0.15, vignetteFrame.alpha)

        local animGroup = vignetteFrame.animGroups[1]
        assert.equals("BOUNCE", animGroup.looping)
        assert.is_true(animGroup.playing)
        assert.equals("Alpha", animGroup.animations[1].kind)
        assert.equals(0.15, animGroup.animations[1].fromAlpha)
        assert.equals(0.75, animGroup.animations[1].toAlpha)
        assert.equals(0.4, animGroup.animations[1].duration)
        assert.equals("IN_OUT", animGroup.animations[1].smoothing)

        -- Resumes animation on OnShow when WoW stopped it while hidden.
        animGroup:Stop()
        assert.is_false(animGroup.playing)
        vignetteFrame.scripts.OnShow()
        assert.is_true(animGroup.playing)

        -- Custom vignette textures use a single pass (no LowHealth boost passes).
        assert.is_true(alert:ApplyConfig({
            vignette = { texture = "Interface\\AddOns\\NewEraTools\\media\\vignette_custom" },
        }))
        assert.is_true(vignetteFrame.textures[1].shown)
        assert.is_false(vignetteFrame.textures[2].shown)
        assert.is_false(vignetteFrame.textures[3].shown)

        assert.equals(rootFrame, badgeFrame.parent)
        assert.equals("MEDIUM", badgeFrame.strata)
        assert.is_false(badgeFrame.mouseEnabled)
        assert.same({ "CENTER", fakeUIParent, "CENTER", 0, 200 }, badgeFrame.points[1])
        assert.equals(0, #badgeFrame.textures)
        assert.equals(0, #badgeFrame.labels)
        assert.is_false(badgeFrame.shown)
    end)

    it("supports Phase 1B icon and rotating ring slots and cleans them up when cleared", function()
        local alert = ns.VignetteAlert.Create(nil, {
            color = { r = 0.545, g = 0, b = 0.545 },
            badge = {
                iconTexture = "Interface\\AddOns\\NewEraTools\\media\\icons\\eye",
                ringTexture = "Interface\\AddOns\\NewEraTools\\media\\icons\\ring",
            },
        })

        local badgeFrame = createdFrames[3]
        assert.equals(2, #badgeFrame.textures)
        assert.is_true(badgeFrame.shown)
        local iconTex = badgeFrame.textures[1]
        local ringTex = badgeFrame.textures[2]

        assert.equals("Interface\\AddOns\\NewEraTools\\media\\icons\\eye", iconTex.texturePath)
        assert.same({ width = 44, height = 44 }, iconTex.size)
        assert.equals(0.85, iconTex.alpha)
        assert.is_true(iconTex.shown)

        assert.equals("Interface\\AddOns\\NewEraTools\\media\\icons\\ring", ringTex.texturePath)
        assert.same({ width = 56, height = 56 }, ringTex.size)
        assert.is_true(ringTex.shown)
        local ringGroup = ringTex.animGroups[1]
        assert.equals("REPEAT", ringGroup.looping)
        assert.is_true(ringGroup.playing)
        assert.equals("Rotation", ringGroup.animations[1].kind)
        assert.equals(-360, ringGroup.animations[1].degrees)
        assert.equals(8.0, ringGroup.animations[1].duration)

        assert.is_true(alert:ApplyConfig({
            badge = {
                iconTexture = "",
                ringTexture = "",
            },
        }))
        assert.is_false(iconTex.shown)
        assert.is_false(ringTex.shown)
        assert.is_false(ringGroup.playing)
        assert.is_false(badgeFrame.shown)
    end)

    it("forwards visibility and blocks ApplyConfig during combat lockdown", function()
        local alert = ns.VignetteAlert.Create(nil, { color = { r = 0.545, g = 0, b = 0.545 } })
        local rootFrame = createdFrames[1]
        local vignetteFrame = createdFrames[2]
        local badgeFrame = createdFrames[3]

        alert:Show()
        assert.is_true(alert:IsShown())
        assert.is_true(rootFrame.shown)
        alert:SetShown(false)
        assert.is_false(alert:IsShown())
        alert:SetShown(true)
        assert.is_true(alert:IsShown())
        alert:Hide()
        assert.is_false(alert:IsShown())

        assert.is_true(alert:ApplyConfig({
            color = { r = 1, g = 0.5, b = 0 },
            vignette = { pulseDuration = 1.2, enabled = false },
            badge = { yOffset = 240 },
        }))
        assert.same({ r = 1, g = 0.5, b = 0, a = 1 }, vignetteFrame.textures[1].vertexColor)
        assert.is_false(vignetteFrame.shown)
        assert.is_false(vignetteFrame.animGroups[1].playing)
        assert.same({ "CENTER", fakeUIParent, "CENTER", 0, 240 }, badgeFrame.points[1])

        inCombat = true
        assert.is_false(alert:ApplyConfig({ badge = { yOffset = 100 } }))
        assert.same({ "CENTER", fakeUIParent, "CENTER", 0, 240 }, badgeFrame.points[1])
    end)

    it("manages a shared owner-exclusive preview with config reset and MainPanel OnHide cleanup", function()
        local mainPanelFrame = FakeFrame("Frame", "MainPanel", fakeUIParent)
        ns.MainPanel = {
            GetFrame = function()
                return mainPanelFrame
            end,
        }
        createdFrames = {}

        local stoppedA = 0
        local stoppedB = 0
        assert.is_false(ns.VignetteAlert.IsPreviewing())

        assert.is_true(ns.VignetteAlert.StartPreview("ModuleA", {
            color = { r = 1, g = 0, b = 0 },
            vignette = { pulseDuration = 0.2 },
        }, function()
            stoppedA = stoppedA + 1
        end))
        assert.equals(3, #createdFrames)
        assert.is_true(createdFrames[1].shown)
        assert.is_true(ns.VignetteAlert.IsPreviewing())
        assert.is_true(ns.VignetteAlert.IsPreviewing("ModuleA"))
        assert.is_false(ns.VignetteAlert.IsPreviewing("ModuleB"))
        assert.same({ r = 1, g = 0, b = 0, a = 1 }, createdFrames[2].textures[1].vertexColor)
        assert.equals(0.2, createdFrames[2].animGroups[1].animations[1].duration)

        -- Non-owner StopPreview is ignored.
        assert.is_false(ns.VignetteAlert.StopPreview("ModuleB"))
        assert.is_true(ns.VignetteAlert.IsPreviewing("ModuleA"))

        -- Starting preview for ModuleB preempts ModuleA, calls its onStop, reuses the frame, and resets vignette defaults.
        assert.is_true(ns.VignetteAlert.StartPreview("ModuleB", {
            color = { r = 0.2, g = 0.6, b = 0.9 },
        }, function()
            stoppedB = stoppedB + 1
        end))
        assert.equals(3, #createdFrames)
        assert.equals(1, stoppedA)
        assert.is_false(ns.VignetteAlert.IsPreviewing("ModuleA"))
        assert.is_true(ns.VignetteAlert.IsPreviewing("ModuleB"))
        assert.same({ r = 0.2, g = 0.6, b = 0.9, a = 1 }, createdFrames[2].textures[1].vertexColor)
        assert.equals(0.4, createdFrames[2].animGroups[1].animations[1].duration)

        -- Closing MainPanel stops whichever owner is previewing and fires onStop.
        for _, hook in ipairs(mainPanelFrame.hooks.OnHide or {}) do
            hook(mainPanelFrame)
        end
        assert.equals(1, stoppedB)
        assert.is_false(ns.VignetteAlert.IsPreviewing())
        assert.is_false(createdFrames[1].shown)

        -- Combat lockdown blocks starting a preview.
        inCombat = true
        assert.is_false(ns.VignetteAlert.StartPreview("ModuleA", { color = { r = 1, g = 0, b = 0 } }))
        assert.is_false(ns.VignetteAlert.IsPreviewing())
    end)
end)
