local Loader = require("helpers.loader")

describe("Ulatek TailBeam", function()
    local ns, Ulatek, TailBeam, Nameplate, Player, Unit, Timer, GameEvents
    local savedCreateFrame, savedCreateColor, savedUIParent
    local createdFrames
    local animGroups

    local function MakeAnimGroup()
        local group = {
            playing = false,
            looping = nil,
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
            self.animations[#self.animations + 1] = anim
            return anim
        end
        function group:Play()
            self.playing = true
        end
        function group:Stop()
            self.playing = false
        end
        function group:IsPlaying()
            return self.playing
        end
        animGroups[#animGroups + 1] = group
        return group
    end

    local function MakeTexture(layer, sublevel)
        local tex = {
            layer = layer,
            sublevel = sublevel,
            alpha = 1,
            points = {},
        }
        function tex:SetBlendMode(mode)
            self.blendMode = mode
        end
        function tex:SetTexture(path)
            self.texture = path
        end
        function tex:SetTexCoord(...)
            self.texCoord = { ... }
        end
        function tex:SetAtlas(atlas)
            self.atlas = atlas
        end
        function tex:SetDesaturated(desaturated)
            self.desaturated = desaturated == true
        end
        function tex:SetSize(w, h)
            self.width = w
            self.height = h
        end
        function tex:SetWidth(w)
            self.width = w
        end
        function tex:SetPoint(...)
            self.points[#self.points + 1] = { ... }
        end
        function tex:SetGradient(orientation, minColor, maxColor)
            self.gradient = { orientation = orientation, minColor = minColor, maxColor = maxColor }
        end
        function tex:SetVertexColor(r, g, b, a)
            self.vertexColor = { r, g, b, a }
        end
        function tex:SetAlpha(value)
            self.alpha = value
        end
        function tex:CreateAnimationGroup()
            return MakeAnimGroup()
        end
        return tex
    end

    local function MakeNameplate(opts)
        opts = opts or {}
        local plate = {
            _shown = opts.shown ~= false,
            _forbidden = opts.forbidden == true,
            _frameLevel = opts.frameLevel or 10,
        }
        function plate:IsShown()
            return self._shown
        end
        function plate:IsForbidden()
            return self._forbidden
        end
        function plate:GetFrameLevel()
            return self._frameLevel
        end
        return plate
    end

    before_each(function()
        savedCreateFrame = CreateFrame
        savedCreateColor = CreateColor
        savedUIParent = UIParent
        createdFrames = {}
        animGroups = {}

        UIParent = {
            isUIParent = true,
            GetEffectiveScale = function()
                return 0.7111
            end,
        }
        CreateColor = function(r, g, b, a)
            return { r = r, g = g, b = b, a = a }
        end
        CreateFrame = function(_, _, parent)
            local frame = {
                parent = parent,
                shown = true,
                mouseEnabled = true,
                ignoreParentAlpha = false,
                ignoreParentScale = false,
                scale = 1,
                frameLevel = 0,
                allPointsTarget = nil,
                setParentCalls = 0,
                clearAllPointsCalls = 0,
                textures = {},
            }
            function frame:EnableMouse(enabled)
                self.mouseEnabled = enabled == true
            end
            function frame:SetIgnoreParentAlpha(ignore)
                self.ignoreParentAlpha = ignore == true
            end
            function frame:SetIgnoreParentScale(ignore)
                self.ignoreParentScale = ignore == true
            end
            function frame:SetScale(value)
                self.scale = value
            end
            function frame:SetFrameLevel(level)
                self.frameLevel = level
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
            function frame:SetParent(newParent)
                self.setParentCalls = self.setParentCalls + 1
                self.parent = newParent
            end
            function frame:ClearAllPoints()
                self.clearAllPointsCalls = self.clearAllPointsCalls + 1
                self.allPointsTarget = nil
            end
            function frame:SetAllPoints(target)
                self.allPointsTarget = target
            end
            function frame:CreateTexture(_, layer, _, sublevel)
                local tex = MakeTexture(layer, sublevel)
                self.textures[#self.textures + 1] = tex
                return tex
            end
            createdFrames[#createdFrames + 1] = frame
            return frame
        end

        ns = Loader.Load()
        ns.Modules.Start(ns.Database.Load(nil))
        Ulatek = ns.Modules.Get("Ulatek")
        Nameplate = ns.Api.Nameplate
        Player = ns.Api.Player
        Unit = ns.Api.Unit
        Timer = ns.Api.Timer
        GameEvents = ns.Api.GameEvents
        assert(loadfile("modules/venomous_abyss/ulatek/ui/TailBeam.lua"))("NewEraTools", ns)
        TailBeam = ns.Modules.Internals("Ulatek").TailBeam
        Ulatek:ListenForEncounter()
    end)

    after_each(function()
        if TailBeam and TailBeam.IsActive() then
            TailBeam.Stop()
        end
        CreateFrame = savedCreateFrame
        CreateColor = savedCreateColor
        UIParent = savedUIParent
    end)

    it("attaches to the tracked unit nameplate and follows target and nameplate changes", function()
        local plateA = MakeNameplate()
        local plateB = MakeNameplate()
        Nameplate.frames.target = plateA

        TailBeam.Start("target")
        assert.is_true(TailBeam.IsActive())
        assert.equals(1, #createdFrames)
        local overlay = createdFrames[1]
        assert.is_true(overlay.shown)
        assert.is_false(overlay.mouseEnabled)
        assert.is_true(overlay.ignoreParentAlpha)
        assert.is_true(overlay.ignoreParentScale)
        assert.equals(0.7111, overlay.scale)
        assert.equals(30, overlay.frameLevel)
        assert.equals(plateA, overlay.parent)
        assert.equals(plateA, overlay.allPointsTarget)
        assert.equals(3, #animGroups)
        assert.is_true(animGroups[1].playing)
        assert.is_true(animGroups[2].playing)
        assert.is_true(animGroups[3].playing)

        -- Switch to another target.
        Nameplate.frames.target = plateB
        Player.FireTargetChanged()
        assert.equals(plateB, overlay.parent)
        assert.is_true(overlay.shown)

        -- Clear target: beam hides and detaches, but stays active.
        Nameplate.frames.target = nil
        Player.FireTargetChanged()
        assert.is_true(TailBeam.IsActive())
        assert.is_false(overlay.shown)
        assert.equals(UIParent, overlay.parent)
        assert.is_false(animGroups[1].playing)
        assert.is_false(animGroups[2].playing)
        assert.is_false(animGroups[3].playing)

        -- Nameplate appears for target again: beam restores automatically.
        Nameplate.frames.target = plateA
        Nameplate.FireAdded("nameplate1", plateA)
        assert.equals(plateA, overlay.parent)
        assert.is_true(overlay.shown)
        assert.is_true(animGroups[1].playing)

        -- Nameplate removed: beam hides and detaches.
        Nameplate.frames.target = nil
        Nameplate.FireRemoved("nameplate1")
        assert.is_false(overlay.shown)
        assert.equals(UIParent, overlay.parent)
    end)

    it("ignores forbidden or hidden nameplates and never mutates Blizzard frames", function()
        local forbidden = MakeNameplate({ forbidden = true })
        local hidden = MakeNameplate({ shown = false })
        local valid = MakeNameplate()

        Nameplate.frames.target = forbidden
        TailBeam.Start("target")
        assert.equals(0, #createdFrames)

        Nameplate.frames.target = hidden
        Player.FireTargetChanged()
        assert.equals(0, #createdFrames)

        local keysBefore = {}
        for k in pairs(valid) do
            keysBefore[k] = true
        end
        Nameplate.frames.target = valid
        Player.FireTargetChanged()
        assert.equals(1, #createdFrames)
        assert.equals(valid, createdFrames[1].parent)
        for k in pairs(valid) do
            assert.is_true(keysBefore[k], "Unexpected field written to Blizzard nameplate: " .. tostring(k))
        end
    end)

    it("unsubscribes events, stops animations, and detaches on Stop", function()
        local plate = MakeNameplate()
        Nameplate.frames.target = plate

        TailBeam.Start("target")
        assert.equals(1, #Player.targetChangeCallbacks)
        assert.equals(1, #Nameplate.added)
        assert.equals(1, #Nameplate.removed)

        -- Re-starting with a different unit (e.g. boss2) must not duplicate listeners.
        local bossPlate = MakeNameplate()
        Nameplate.frames.boss2 = bossPlate
        TailBeam.Start("boss2")
        assert.equals(1, #Player.targetChangeCallbacks)
        assert.equals(1, #Nameplate.added)
        assert.equals(1, #Nameplate.removed)
        assert.equals(bossPlate, createdFrames[1].parent)

        TailBeam.Stop()
        assert.is_false(TailBeam.IsActive())
        assert.equals(0, #Player.targetChangeCallbacks)
        assert.equals(0, #Nameplate.added)
        assert.equals(0, #Nameplate.removed)
        assert.is_false(createdFrames[1].shown)
        assert.equals(UIParent, createdFrames[1].parent)
        assert.is_false(animGroups[1].playing)
        assert.is_false(animGroups[2].playing)
        assert.is_false(animGroups[3].playing)
    end)

    it("finds the tail among visible nameplates by level -1, isBossMob, and Rage power type", function()
        local plateMain = MakeNameplate()
        local plateElite = MakeNameplate()
        local plateTail = MakeNameplate()

        -- Main boss (Energy = 3) and level 92 elite (Rage = 1) must be skipped.
        Unit.SetForTests("nameplate1", { exists = true, level = -1, isBossMob = true, powerType = 3 })
        Unit.SetForTests("nameplate2", { exists = true, level = 92, isBossMob = false, powerType = 1 })
        Nameplate.FireAdded("nameplate1", plateMain)
        Nameplate.FireAdded("nameplate2", plateElite)
        assert.is_nil(TailBeam.FindTailUnit())

        -- Tail (level -1, isBossMob = true, Rage = 1) matches.
        Unit.SetForTests("nameplate3", { exists = true, level = -1, isBossMob = true, powerType = 1 })
        Nameplate.FireAdded("nameplate3", plateTail)
        assert.equals("nameplate3", TailBeam.FindTailUnit())

        -- Removing the tail's nameplate clears the match.
        Nameplate.FireRemoved("nameplate3")
        assert.is_nil(TailBeam.FindTailUnit())
    end)

    it("runs combat mode during Mythic Ulatek encounters for 2:23 when enabled", function()
        local plateMain = MakeNameplate()
        local plateTailA = MakeNameplate()
        local plateTailB = MakeNameplate()
        Unit.SetForTests("nameplate1", { exists = true, level = -1, isBossMob = true, powerType = 3 })
        Unit.SetForTests("nameplate2", { exists = true, level = 92, isBossMob = false, powerType = 1 })
        Unit.SetForTests("nameplate3", { exists = true, level = -1, isBossMob = true, powerType = 1 })
        Nameplate.FireAdded("nameplate1", plateMain)
        Nameplate.FireAdded("nameplate2", MakeNameplate())
        Nameplate.FireAdded("nameplate3", plateTailA)

        -- Disabled by default: encounter start does nothing.
        GameEvents.Fire("ENCOUNTER_START", Ulatek.ENCOUNTER_ID, "Ulatek", 16, 20)
        assert.is_false(TailBeam.IsCombatActive())
        GameEvents.Fire("ENCOUNTER_END", Ulatek.ENCOUNTER_ID, "Ulatek", 16, 20, 0)

        -- Enable and pull again.
        Ulatek:SetTailLocatorEnabled(true)
        GameEvents.Fire("ENCOUNTER_START", Ulatek.ENCOUNTER_ID, "Ulatek", 16, 20)
        assert.is_true(TailBeam.IsCombatActive())
        assert.is_false(TailBeam.IsPreviewing())
        assert.equals(1, #createdFrames)
        assert.equals(plateTailA, createdFrames[1].parent)
        assert.is_true(createdFrames[1].shown)
        assert.equals(0, #Player.targetChangeCallbacks)
        assert.equals(1, #Nameplate.added)
        assert.equals(1, #Nameplate.removed)

        -- Tail nameplate disappears: immediately hides and detaches back to UIParent.
        Nameplate.FireRemoved("nameplate3")
        assert.is_false(createdFrames[1].shown)
        assert.equals(UIParent, createdFrames[1].parent)
        assert.is_nil(createdFrames[1].allPointsTarget)

        -- Tail reappears on a different nameplate slot before 2:23 (143s).
        Timer.Advance(142)
        assert.is_true(TailBeam.IsCombatActive())
        Unit.SetForTests("nameplate4", { exists = true, level = -1, isBossMob = true, powerType = 1 })
        Nameplate.FireAdded("nameplate4", plateTailB)
        assert.equals(plateTailB, createdFrames[1].parent)
        assert.is_true(createdFrames[1].shown)

        -- At 2:23 (143s), combat mode stops automatically and cleans up listeners/overlay.
        Timer.Advance(1)
        assert.is_false(TailBeam.IsCombatActive())
        assert.is_false(TailBeam.IsActive())
        assert.equals(0, #Nameplate.added)
        assert.equals(0, #Nameplate.removed)
        assert.is_false(createdFrames[1].shown)
        assert.equals(UIParent, createdFrames[1].parent)

        GameEvents.Fire("ENCOUNTER_END", Ulatek.ENCOUNTER_ID, "Ulatek", 16, 20, 1)
    end)

    it("runs combat mode during Heroic Ulatek encounters for 2:13", function()
        local plateTail = MakeNameplate()
        Unit.SetForTests("nameplate3", { exists = true, level = -1, isBossMob = true, powerType = 1 })
        Nameplate.FireAdded("nameplate3", plateTail)
        Ulatek:SetTailLocatorEnabled(true)

        GameEvents.Fire("ENCOUNTER_START", Ulatek.ENCOUNTER_ID, "Ulatek", 15, 20)
        assert.is_true(TailBeam.IsCombatActive())
        assert.equals(plateTail, createdFrames[1].parent)

        Timer.Advance(132)
        assert.is_true(TailBeam.IsCombatActive())

        -- At 2:13 (133s), combat mode stops automatically.
        Timer.Advance(1)
        assert.is_false(TailBeam.IsCombatActive())
        assert.is_false(TailBeam.IsActive())
        assert.equals(0, #Nameplate.added)
        assert.equals(0, #Nameplate.removed)
        assert.is_false(createdFrames[1].shown)
        assert.equals(UIParent, createdFrames[1].parent)

        GameEvents.Fire("ENCOUNTER_END", Ulatek.ENCOUNTER_ID, "Ulatek", 15, 20, 1)
    end)

    it("stops combat mode and cancels timer on early encounter end or toggle off", function()
        local plate = MakeNameplate()
        Unit.SetForTests("nameplate2", { exists = true, level = -1, isBossMob = true, powerType = 1 })
        Nameplate.FireAdded("nameplate2", plate)
        Ulatek:SetTailLocatorEnabled(true)

        -- Early wipe ends combat mode before 150s.
        GameEvents.Fire("ENCOUNTER_START", Ulatek.ENCOUNTER_ID, "Ulatek", 16, 20)
        assert.is_true(TailBeam.IsCombatActive())
        Timer.Advance(30)
        GameEvents.Fire("ENCOUNTER_END", Ulatek.ENCOUNTER_ID, "Ulatek", 16, 20, 0)
        assert.is_false(TailBeam.IsCombatActive())
        assert.equals(0, #Nameplate.added)
        assert.equals(UIParent, createdFrames[1].parent)

        -- Toggling off mid-fight stops combat mode immediately.
        GameEvents.Fire("ENCOUNTER_START", Ulatek.ENCOUNTER_ID, "Ulatek", 16, 20)
        assert.is_true(TailBeam.IsCombatActive())
        Ulatek:SetTailLocatorEnabled(false)
        assert.is_false(TailBeam.IsCombatActive())
        assert.equals(0, #Nameplate.added)
        assert.is_false(createdFrames[1].shown)
        assert.equals(UIParent, createdFrames[1].parent)
        GameEvents.Fire("ENCOUNTER_END", Ulatek.ENCOUNTER_ID, "Ulatek", 16, 20, 0)
    end)

    it("ends active preview and notifies callback when combat mode starts", function()
        local previewStoppedCount = 0
        TailBeam.SetOnPreviewStopped(function()
            previewStoppedCount = previewStoppedCount + 1
        end)

        local targetPlate = MakeNameplate()
        local tailPlate = MakeNameplate()
        Nameplate.frames.target = targetPlate
        Unit.SetForTests("nameplate2", { exists = true, level = -1, isBossMob = true, powerType = 1 })
        Nameplate.FireAdded("nameplate2", tailPlate)
        Ulatek:SetTailLocatorEnabled(true)

        TailBeam.Start("target")
        assert.is_true(TailBeam.IsPreviewing())
        assert.equals(targetPlate, createdFrames[1].parent)

        GameEvents.Fire("ENCOUNTER_START", Ulatek.ENCOUNTER_ID, "Ulatek", 16, 20)
        assert.equals(1, previewStoppedCount)
        assert.is_false(TailBeam.IsPreviewing())
        assert.is_true(TailBeam.IsCombatActive())
        assert.equals(tailPlate, createdFrames[1].parent)

        GameEvents.Fire("ENCOUNTER_END", Ulatek.ENCOUNTER_ID, "Ulatek", 16, 20, 0)
        TailBeam.SetOnPreviewStopped(nil)
    end)

    it("avoids rescanning or re-parenting on unrelated nameplate churn in combat", function()
        local plateTail = MakeNameplate()
        Unit.SetForTests("nameplate1", { exists = true, level = -1, isBossMob = true, powerType = 1 })
        Nameplate.FireAdded("nameplate1", plateTail)
        Ulatek:SetTailLocatorEnabled(true)

        GameEvents.Fire("ENCOUNTER_START", Ulatek.ENCOUNTER_ID, "Ulatek", 16, 20)
        local overlay = createdFrames[1]
        assert.equals(plateTail, overlay.parent)
        local parentCallsBefore = overlay.setParentCalls
        local clearCallsBefore = overlay.clearAllPointsCalls

        local getFrameCalls = 0
        local realGetFrame = Nameplate.GetFrame
        Nameplate.GetFrame = function(unit)
            getFrameCalls = getFrameCalls + 1
            return realGetFrame(unit)
        end

        for index = 2, 30 do
            local unit = "nameplate" .. index
            Unit.SetForTests(unit, { exists = true, level = 90, isBossMob = false, powerType = 0 })
            Nameplate.FireAdded(unit, MakeNameplate())
        end
        for index = 2, 30 do
            Nameplate.FireRemoved("nameplate" .. index)
        end

        Nameplate.GetFrame = realGetFrame

        assert.equals(0, getFrameCalls)
        assert.equals(parentCallsBefore, overlay.setParentCalls)
        assert.equals(clearCallsBefore, overlay.clearAllPointsCalls)
        assert.equals(plateTail, overlay.parent)
        assert.is_true(overlay.shown)

        GameEvents.Fire("ENCOUNTER_END", Ulatek.ENCOUNTER_ID, "Ulatek", 16, 20, 0)
    end)

    it("checks only the newly added nameplate when unattached in combat", function()
        Ulatek:SetTailLocatorEnabled(true)
        GameEvents.Fire("ENCOUNTER_START", Ulatek.ENCOUNTER_ID, "Ulatek", 16, 20)

        local getLevelCalls = 0
        local realGetLevel = Unit.GetLevel
        Unit.GetLevel = function(unit)
            getLevelCalls = getLevelCalls + 1
            return realGetLevel(unit)
        end

        for index = 1, 20 do
            local unit = "nameplate" .. index
            Unit.SetForTests(unit, { exists = true, level = 90, isBossMob = false, powerType = 0 })
            Nameplate.FireAdded(unit, MakeNameplate())
        end

        Unit.GetLevel = realGetLevel

        -- O(1) per added plate: 20 adds -> 20 Unit.GetLevel checks (not O(N^2) = 210).
        assert.equals(20, getLevelCalls)
        assert.equals(0, #createdFrames)

        -- Tail spawns after boss engage metadata settles on an existing nameplate.
        local plateTail = MakeNameplate()
        Unit.SetForTests("nameplate21", { exists = true, level = 90, isBossMob = false, powerType = 0 })
        Nameplate.FireAdded("nameplate21", plateTail)
        assert.equals(0, #createdFrames)

        Unit.SetForTests("nameplate21", { exists = true, level = -1, isBossMob = true, powerType = 1 })
        GameEvents.Fire("INSTANCE_ENCOUNTER_ENGAGE_UNIT")
        assert.equals(1, #createdFrames)
        assert.equals(plateTail, createdFrames[1].parent)
        assert.is_true(createdFrames[1].shown)

        GameEvents.Fire("ENCOUNTER_END", Ulatek.ENCOUNTER_ID, "Ulatek", 16, 20, 0)
    end)

    it("avoids redundant re-parenting on unrelated nameplate churn in preview mode", function()
        local targetPlate = MakeNameplate()
        Nameplate.frames.target = targetPlate

        TailBeam.Start("target")
        local overlay = createdFrames[1]
        local parentCallsBefore = overlay.setParentCalls
        local clearCallsBefore = overlay.clearAllPointsCalls

        for index = 1, 20 do
            Nameplate.FireAdded("nameplate" .. index, MakeNameplate())
            Nameplate.FireRemoved("nameplate" .. index)
        end

        assert.equals(parentCallsBefore, overlay.setParentCalls)
        assert.equals(clearCallsBefore, overlay.clearAllPointsCalls)
        assert.equals(targetPlate, overlay.parent)
        assert.is_true(overlay.shown)
    end)
end)
