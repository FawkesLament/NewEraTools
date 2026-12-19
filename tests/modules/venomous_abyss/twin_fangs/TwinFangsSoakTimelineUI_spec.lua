local Loader = require("helpers.loader")

local SHARED_HIT_TIMELINE_PATH = "ui/HitTimeline.lua"
local SOAK_TIMELINE_UI_PATH = "modules/venomous_abyss/twin_fangs/ui/SoakTimeline.lua"

describe("TwinFangs soak timeline UI", function()
    local ns, Module, L, originalCreateFrame, originalCreateColor, createColorCalls, registered, onScaleChanged

    local function FakeLabel(parent)
        local label = { parent = parent, text = "", shown = true }
        function label:SetJustifyH() end
        function label:SetWordWrap() end
        function label:SetPoint() end
        function label:SetText(text)
            self.text = text
        end
        function label:GetText()
            return self.text
        end
        function label:SetTextColor(r, g, b, a)
            self.textColor = { r = r, g = g, b = b, a = a }
        end
        function label:SetFont() end
        function label:Show()
            self.shown = true
        end
        function label:Hide()
            self.shown = false
        end
        return label
    end

    local function FakeFrame(parent)
        local frame = {
            parent = parent,
            shown = true,
            scripts = {},
            width = 0,
            height = 0,
            frameLevel = 1,
            scale = 1,
        }
        function frame:SetFrameStrata() end
        function frame:SetToplevel() end
        function frame:SetClampedToScreen() end
        function frame:EnableMouse() end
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
        function frame:GetFrameLevel()
            return self.frameLevel
        end
        function frame:SetFrameLevel(level)
            self.frameLevel = level
        end
        function frame:SetScale(scale)
            self.scale = scale
        end
        function frame:GetScale()
            return self.scale
        end
        function frame:ClearAllPoints() end
        function frame:SetPoint() end
        function frame:SetAllPoints() end
        function frame:SetBackdrop() end
        function frame:SetBackdropColor() end
        function frame:SetBackdropBorderColor() end
        function frame:SetTexture() end
        function frame:SetVertexColor(r, g, b, a)
            self.vertexColor = { r = r, g = g, b = b, a = a }
        end
        function frame:SetGradient(orientation, minColor, maxColor)
            self.gradient = { orientation = orientation, minColor = minColor, maxColor = maxColor }
        end
        function frame:SetBlendMode(mode)
            self.blendMode = mode
        end
        function frame:AddMaskTexture() end
        function frame:CreateFontString()
            return FakeLabel(self)
        end
        function frame:CreateTexture()
            return FakeFrame(self)
        end
        function frame:CreateMaskTexture()
            local mask = FakeFrame(self)
            function mask:SetTexture() end
            return mask
        end
        function frame:SetScript(name, handler)
            self.scripts[name] = handler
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
        function frame:Raise() end
        return frame
    end

    before_each(function()
        originalCreateFrame = CreateFrame
        originalCreateColor = CreateColor
        createColorCalls = 0
        registered = {}
        onScaleChanged = nil
        CreateFrame = function()
            return FakeFrame()
        end
        CreateColor = function(r, g, b, a)
            createColorCalls = createColorCalls + 1
            return { r = r, g = g, b = b, a = a }
        end
        ns = Loader.Load()
        ns.Modules.Start(ns.Database.Load(nil))
        Module = ns.Modules.Get("TwinFangs")
        L = ns.L
        ns.Widgets = {
            UnpackColor = function(color)
                return color.r, color.g, color.b, color.a
            end,
            CreateSurface = function(parent)
                return FakeFrame(parent)
            end,
            CreateLabel = function(parent, _, text)
                local label = FakeLabel(parent)
                if text then
                    label.text = text
                end
                return label
            end,
        }
        ns.LayoutEditor = {
            Register = function(def)
                registered[def.id] = def
            end,
            ApplyPosition = function(frame, position)
                frame.position = position
            end,
        }
        ns.MainPanel = {
            GetScale = function()
                return 1
            end,
            OnScaleChanged = function(callback)
                onScaleChanged = callback
            end,
        }
        assert(loadfile(SHARED_HIT_TIMELINE_PATH))(Loader.ADDON_NAME, ns)
        assert(loadfile(SOAK_TIMELINE_UI_PATH))(Loader.ADDON_NAME, ns)
    end)

    after_each(function()
        CreateFrame = originalCreateFrame
        CreateColor = originalCreateColor
    end)

    local function Binding()
        return ns.Modules.Internals("TwinFangs").SoakTimelineUI
    end

    it("registers a movable Twin Fangs element and stays hidden until Edit Mode", function()
        local binding = Binding()
        local frame = binding.Ensure()
        local def = registered[binding.LAYOUT_ID]
        assert.equals("TwinFangs:soakTimeline", binding.LAYOUT_ID)
        assert.equals(L.TWIN_FANGS_SOAK_TIMELINE, def.label)
        assert.is_false(def.global)
        assert.is_false(def.isEnabled())
        Module:SetSoakReminderEnabled(true)
        assert.is_true(def.isEnabled())
        Module:SetSoakTimelineEnabled(false)
        assert.is_false(def.isEnabled())
        Module:SetSoakTimelineEnabled(true)
        assert.is_true(def.isEnabled())
        assert.is_false(frame.shown)
        assert.is_nil(frame.scripts.OnUpdate)
        assert.same(Module:GetSoakTimelinePosition(), frame.position)
    end)

    it("loops the preview while Twin Fangs Edit Mode is open and stops when it ends", function()
        local binding = Binding()
        local frame = binding.Ensure()
        local def = registered[binding.LAYOUT_ID]
        def.onEditBegin()
        assert.is_true(frame.shown)
        assert.equals("function", type(frame.scripts.OnUpdate))

        local SoakTimeline = ns.Modules.Internals("TwinFangs").SoakTimeline
        local Timer = ns.Api.Timer
        Timer.Advance(SoakTimeline.DURATION)
        frame.scripts.OnUpdate(frame)
        Timer.Advance(SoakTimeline.LOOP)
        frame.scripts.OnUpdate(frame)

        def.onEditEnd()
        assert.is_false(frame.shown)
        assert.is_nil(frame.scripts.OnUpdate)
    end)

    it("follows the addon UI scale", function()
        ns.MainPanel.GetScale = function()
            return 1.25
        end
        local frame = Binding().Ensure()
        assert.equals(1.25, frame.scale)
        assert.equals("function", type(onScaleChanged))
        onScaleChanged(0.8)
        assert.equals(0.8, frame.scale)
        assert.same(Module:GetSoakTimelinePosition(), frame.position)
    end)

    it("shows a live feast sequence and hides after hit 3", function()
        Module:SetSoakReminderEnabled(true)
        local Timer = ns.Api.Timer
        local SoakTimeline = ns.Modules.Internals("TwinFangs").SoakTimeline
        local frame = Binding().Ensure()
        local beginAt = Timer.GetTime()
        Module:StartSoakTimeline(beginAt)
        assert.is_true(frame.shown)
        assert.equals("function", type(frame.scripts.OnUpdate))

        Timer.Advance(SoakTimeline.DURATION - 0.01)
        frame.scripts.OnUpdate(frame)
        assert.is_true(frame.shown)

        Timer.Advance(0.01)
        frame.scripts.OnUpdate(frame)
        assert.is_false(frame.shown)
        assert.is_nil(frame.scripts.OnUpdate)
    end)

    it("marks the assigned hit with a tall gold tick and digit label while keeping normal ticks unlabeled", function()
        local Schema = ns.Modules.Internals("TwinFangs").Schema
        Module:SetSoakGroup(Schema.GROUP_MIDDLE)
        local frame = Binding().Ensure()
        local def = registered[Binding().LAYOUT_ID]
        def.onEditBegin()
        frame.scripts.OnUpdate(frame)

        local function AssignedTicks()
            local shown = {}
            for index = 1, 3 do
                local node = frame.hitNodes[index]
                shown[index] = node.label.shown == true
                assert.equals(tostring(index), node.label:GetText())
            end
            return shown
        end

        assert.same({ false, false, true }, AssignedTicks())
        assert.equals(4, frame.hitNodes[3].core.width)
        assert.equals(19, frame.hitNodes[3].core.height)
        assert.equals(1.0, frame.hitNodes[3].core.vertexColor.r)
        assert.equals(0.84, frame.hitNodes[3].core.vertexColor.g)
        assert.equals(0.22, frame.hitNodes[3].core.vertexColor.b)
        assert.is_nil(frame.hitNodes[3].glow)
        assert.is_nil(frame.hitNodes[3].cushion)
        assert.equals(2, frame.hitNodes[1].core.width)
        assert.equals(11, frame.hitNodes[1].core.height)
        assert.is_nil(frame.hitNodes[1].border)

        Module:SetSoakGroup(Schema.GROUP_RIGHT)
        frame.scripts.OnUpdate(frame)
        assert.same({ true, false, false }, AssignedTicks())

        local SoakTimeline = ns.Modules.Internals("TwinFangs").SoakTimeline
        local Timer = ns.Api.Timer
        Timer.Advance(SoakTimeline.HIT_AT[1])
        frame.scripts.OnUpdate(frame)
        assert.same({ true, false, false }, AssignedTicks())
        assert.equals(1, frame.hitNodes[1].core.vertexColor.r)
        assert.equals(1, frame.hitNodes[1].core.vertexColor.g)
        assert.equals(1, frame.hitNodes[1].core.vertexColor.b)
        Timer.Advance(SoakTimeline.FLASH)
        frame.scripts.OnUpdate(frame)
        assert.same({ true, false, false }, AssignedTicks())
        assert.equals(0.18, frame.hitNodes[1].core.vertexColor.a)
        assert.equals(0.18, frame.hitNodes[1].label.textColor.a)
        Timer.Advance(SoakTimeline.LOOP - SoakTimeline.HIT_AT[1] - SoakTimeline.FLASH)
        frame.scripts.OnUpdate(frame)
        assert.same({ true, false, false }, AssignedTicks())
        assert.equals(1.0, frame.hitNodes[1].core.vertexColor.r)
        assert.is_true(frame.hitNodes[1].core.vertexColor.g >= 0.84)
        assert.is_true(frame.hitNodes[1].core.vertexColor.g <= 0.96)
        assert.is_true(frame.hitNodes[1].core.vertexColor.b >= 0.22)
        assert.is_true(frame.hitNodes[1].core.vertexColor.b <= 0.72)
    end)

    it("highlights the assigned hit with gold tick, breathing glow, and scanning playhead during live cast", function()
        Module:SetSoakReminderEnabled(true)
        local Schema = ns.Modules.Internals("TwinFangs").Schema
        local SoakTimeline = ns.Modules.Internals("TwinFangs").SoakTimeline
        local Timer = ns.Api.Timer
        Module:SetSoakGroup(Schema.GROUP_RIGHT)
        local frame = Binding().Ensure()
        assert.equals(40, frame.height)
        assert.equals(ns.Assets.Glyphs.SORT_DESC, frame.playhead.caret:GetText())

        Module:StartSoakTimeline(Timer.GetTime(), 1)
        frame.scripts.OnUpdate(frame)
        assert.is_true(frame.hitNodes[1].label.shown)
        assert.is_false(frame.hitNodes[2].label.shown)
        assert.is_false(frame.playhead.frame.shown)
        assert.is_true(frame.remainingFill.shown)
        assert.equals(220, frame.remainingFill.width)

        -- At elapsed = 0, sin(0) = 0 -> pulse = 0.5 -> midpoint between (1, 0.84, 0.22) and (1, 0.96, 0.72).
        local core = frame.hitNodes[1].core.vertexColor
        assert.equals(1.0, core.r)
        assert.is_true(math.abs(core.g - 0.90) < 0.001)
        assert.is_true(math.abs(core.b - 0.47) < 0.001)
        assert.is_nil(frame.playhead.border)
        assert.equals(6, frame.playhead.halo.width)
        assert.equals(24, frame.playhead.halo.height)
        assert.equals(4, frame.playhead.glow.width)
        assert.equals(22, frame.playhead.glow.height)
        assert.equals(2, frame.playhead.core.width)
        assert.equals(20, frame.playhead.core.height)

        -- Near start: playhead shown, trail width clamped to playheadX (< 18).
        local colorCallsBeforeUpdate = createColorCalls
        Timer.Advance(0.1)
        frame.scripts.OnUpdate(frame)
        assert.is_true(frame.playhead.frame.shown)
        local expectedX = (0.1 / SoakTimeline.DURATION) * 220
        assert.is_true(math.abs(frame.playhead.trail.width - math.min(18, expectedX)) < 0.001)
        assert.is_true(math.abs(frame.remainingFill.width - (220 - expectedX)) < 0.001)
        assert.equals("HORIZONTAL", frame.playhead.trail.gradient.orientation)
        assert.equals(0, frame.playhead.trail.gradient.minColor.a)
        assert.equals(0.40, frame.playhead.trail.gradient.maxColor.a)

        -- Mid-cast: trail width caps at 18 and OnUpdate allocates no CreateColor objects.
        Timer.Advance(SoakTimeline.DURATION * 0.5)
        frame.scripts.OnUpdate(frame)
        assert.is_true(frame.playhead.frame.shown)
        assert.equals(18, frame.playhead.trail.width)
        assert.equals(colorCallsBeforeUpdate, createColorCalls)
    end)

    it("repositions through the Twin Fangs layout element", function()
        local binding = Binding()
        binding.Ensure()
        local def = registered[binding.LAYOUT_ID]
        local nextPosition = { point = "BOTTOM", relativePoint = "BOTTOM", x = 6, y = 18 }
        def.setPosition(nextPosition)
        assert.same(nextPosition, Module:GetSoakTimelinePosition())
        assert.same(ns.Modules.Internals("TwinFangs").Schema.DefaultSoakTimelinePosition(), def.getDefaultPosition())
    end)
end)
