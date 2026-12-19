local Loader = require("helpers.loader")

local SHARED_HIT_TIMELINE_PATH = "ui/HitTimeline.lua"
local SOAK_TIMELINE_UI_PATH = "modules/venomous_abyss/ulatek/ui/SoakTimeline.lua"

describe("Ulatek P2.5 soak timeline UI", function()
    local ns, Module, L, originalCreateFrame, registered, onScaleChanged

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
        function label:SetTextColor() end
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
        registered = {}
        onScaleChanged = nil
        CreateFrame = function()
            return FakeFrame()
        end
        ns = Loader.Load()
        ns.Modules.Start(ns.Database.Load(nil))
        Module = ns.Modules.Get("Ulatek")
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
    end)

    local function UI()
        return ns.Modules.Internals("Ulatek").SoakTimelineUI
    end

    local function AssignedTicks(frame)
        local shown = {}
        assert.equals(ns.Assets.Glyphs.SORT_DESC, frame.playhead.caret:GetText())
        for index = 1, 8 do
            local node = frame.hitNodes[index]
            local isAssigned = node.label.shown == true
            shown[index] = isAssigned
            assert.equals(isAssigned and 4 or 2, node.core.width)
            assert.equals(isAssigned and 19 or 11, node.core.height)
            assert.equals(tostring(index), node.label:GetText())
        end
        return shown
    end

    it("registers a movable Ulatek Edit Mode element tied to P2.5 soak", function()
        local ui = UI()
        local frame = ui.Ensure()
        local def = registered[ui.LAYOUT_ID]
        assert.equals("Ulatek:soakTimeline", ui.LAYOUT_ID)
        assert.equals(L.ULATEK_P25_SOAK_TIMELINE, def.label)
        assert.is_false(def.global)
        assert.is_true(def.isEnabled())
        Module:SetP25SoakReminderEnabled(false)
        assert.is_false(def.isEnabled())
        Module:SetP25SoakReminderEnabled(true)
        assert.is_true(def.isEnabled())
        assert.is_false(frame.shown)
        assert.is_nil(frame.scripts.OnUpdate)
        assert.same(Module:GetSoakTimelinePosition(), frame.position)
    end)

    it("loops the Edit Mode preview highlighting the player's group on corner 4 and stops on exit", function()
        Module:SetP25SoakGroup(Module.P25_SOAK_A)
        local ui = UI()
        local frame = ui.Ensure()
        local def = registered[ui.LAYOUT_ID]
        def.onEditBegin()
        assert.is_true(frame.shown)
        assert.equals("function", type(frame.scripts.OnUpdate))
        assert.same({ true, false, false, true, false, true, false, false }, AssignedTicks(frame))

        Module:SetP25SoakGroup(Module.P25_SOAK_C)
        frame.scripts.OnUpdate(frame)
        assert.same({ false, false, true, false, false, false, true, false }, AssignedTicks(frame))

        def.onEditEnd()
        assert.is_false(frame.shown)
        assert.is_nil(frame.scripts.OnUpdate)
    end)

    it("follows the addon UI scale", function()
        ns.MainPanel.GetScale = function()
            return 1.25
        end
        local frame = UI().Ensure()
        assert.equals(1.25, frame.scale)
        assert.equals("function", type(onScaleChanged))
        onScaleChanged(0.8)
        assert.equals(0.8, frame.scale)
        assert.same(Module:GetSoakTimelinePosition(), frame.position)
    end)

    it("shows live progress without highlights before signal, highlights dynamically on signal, and hides at Hit 8", function()
        Module:SetP25SoakReminderEnabled(true)
        local Timer = ns.Api.Timer
        local SoakTimeline = ns.Modules.Internals("Ulatek").SoakTimeline
        local ui = UI()
        local frame = ui.Ensure()

        ui.Start(Timer.GetTime(), 1, nil)
        assert.is_true(frame.shown)
        assert.same({ false, false, false, false, false, false, false, false }, AssignedTicks(frame))

        ui.SetAssignedHits(SoakTimeline.AssignedHitsForGroup(Module.P25_SOAK_B, 4))
        assert.same({ false, true, false, false, true, false, false, true }, AssignedTicks(frame))

        Timer.Advance(SoakTimeline.DURATION - 0.01)
        frame.scripts.OnUpdate(frame)
        assert.is_true(frame.shown)

        Timer.Advance(0.01)
        frame.scripts.OnUpdate(frame)
        assert.is_false(frame.shown)
        assert.is_nil(frame.scripts.OnUpdate)
    end)

    it("scales live elapsed time by the test pull rate and repositions via LayoutEditor", function()
        Module:SetP25SoakReminderEnabled(true)
        local Timer = ns.Api.Timer
        local SoakTimeline = ns.Modules.Internals("Ulatek").SoakTimeline
        local ui = UI()
        local frame = ui.Ensure()

        ui.Start(Timer.GetTime(), 3, nil)
        Timer.Advance(SoakTimeline.DURATION / 3)
        frame.scripts.OnUpdate(frame)
        assert.is_false(frame.shown)

        local def = registered[ui.LAYOUT_ID]
        local nextPosition = { point = "BOTTOM", relativePoint = "BOTTOM", x = 8, y = 20 }
        def.setPosition(nextPosition)
        assert.same(nextPosition, Module:GetSoakTimelinePosition())
        assert.same(Module.DefaultSoakTimelinePosition(), def.getDefaultPosition())
    end)
end)
