local Loader = require("helpers.loader")

local function FakeFrame(parent)
    local frame = {
        parent = parent,
        points = {},
        children = {},
        shown = true,
        alpha = 1,
        height = 0,
        frameLevel = parent and ((parent.frameLevel or 0) + 1) or 1,
        scripts = {},
    }

    function frame:ClearAllPoints()
        self.points = {}
    end

    function frame:SetPoint(point, relativeTo, relativePoint, x, y)
        if type(relativeTo) == "string" then
            relativePoint, x, y = relativeTo, relativePoint, x
            relativeTo = self.parent
        end
        self.points[point] = {
            relativeTo = relativeTo,
            relativePoint = relativePoint,
            x = x or 0,
            y = y or 0,
        }
    end

    function frame:SetHeight(height)
        self.height = height
    end

    function frame:Show()
        self.shown = true
    end

    function frame:Hide()
        self.shown = false
    end

    function frame:SetSize(width, height)
        self.width = width
        self.height = height
    end

    function frame:SetWidth(width)
        self.width = width
    end

    function frame:GetWidth()
        return self.width or 0
    end

    function frame:SetAlpha(alpha)
        self.alpha = alpha
    end

    function frame:SetShown(shown)
        self.shown = shown == true
    end

    function frame:SetFrameLevel(level)
        self.frameLevel = level
    end

    function frame:GetFrameLevel()
        return self.frameLevel
    end

    function frame:GetChildren()
        return unpack(self.children)
    end

    function frame:EnableMouse() end

    function frame:SetParent(parent)
        self.parent = parent
    end

    function frame:GetParent()
        return self.parent
    end

    function frame:SetAllPoints(relativeTo)
        local target = relativeTo or self.parent
        self:SetPoint("TOPLEFT", target, "TOPLEFT")
        self:SetPoint("BOTTOMRIGHT", target, "BOTTOMRIGHT")
    end

    function frame:Enable()
        self.enabled = true
    end

    function frame:Disable()
        self.enabled = false
    end

    function frame:CreateTexture()
        -- Textures are not frames and must not appear in GetChildren.
        local texture = FakeFrame()
        texture.parent = self
        self.textures = self.textures or {}
        table.insert(self.textures, texture)
        function texture:SetColorTexture() end
        function texture:SetSnapToPixelGrid() end
        function texture:SetTexelSnappingBias() end
        return texture
    end

    function frame:SetScript(name, handler)
        self.scripts[name] = handler
    end

    function frame:SetEnabled(enabled)
        self.enabled = enabled == true
    end

    if parent and parent.children then
        table.insert(parent.children, frame)
    end
    return frame
end

local function FakeFontString(parent)
    local label = FakeFrame(parent)
    label.text = ""
    function label:SetText(text)
        self.text = text
    end
    function label:GetStringWidth()
        return #self.text * 6
    end
    function label:SetJustifyH() end
    return label
end

describe("FeatureSection", function()
    local FeatureSection, Layout, originalCreateFrame

    before_each(function()
        originalCreateFrame = CreateFrame
        CreateFrame = function(_, _, parent)
            return FakeFrame(parent)
        end

        local ns = {
            L = { FEATURE_ON = "On", FEATURE_OFF = "Off" },
            Theme = {
                Sizes = {
                    CONTROL_ROW_HEIGHT = 32,
                    CONTROL_HEIGHT = 24,
                    BORDER = 1,
                },
                Spacing = { SMALL = 4, MEDIUM = 8, LARGE = 12 },
                Colors = {
                    Surface = { CARD = { r = 0.1, g = 0.1, b = 0.1, a = 1 } },
                    Border = {
                        DEFAULT = { r = 1, g = 1, b = 1, a = 1 },
                        CARD = { r = 0.2, g = 0.2, b = 0.2, a = 1 },
                        WINDOW = { r = 0.15, g = 0.15, b = 0.15, a = 1 },
                    },
                },
                Fonts = { BODY = "Body", SUBTITLE = "Subtitle" },
            },
        }
        assert(loadfile("ui/Layout.lua"))(Loader.ADDON_NAME, ns)

        local Widgets = {}
        ns.Widgets = Widgets
        function Widgets.CreateLabel(parent, _, text)
            local label = FakeFontString(parent)
            if text then
                label:SetText(text)
            end
            return label
        end
        function Widgets.CreateToggleSwitch(parent, onToggle)
            local control = FakeFrame(parent)
            control.onToggle = onToggle
            function control:SetChecked(value)
                self.checked = value == true
            end
            function control:IsChecked()
                return self.checked == true
            end
            function control:SetEnabled(enabled)
                self.enabled = enabled == true
            end
            function control:IsEnabled()
                return self.enabled ~= false
            end
            control:SetSize(40, 20)
            return control
        end
        function Widgets.AttachTooltip() end
        function Widgets.UnpackColor(color)
            return color.r, color.g, color.b, color.a
        end

        assert(loadfile("ui/FeatureSection.lua"))(Loader.ADDON_NAME, ns)
        FeatureSection = ns.FeatureSection
        Layout = ns.Layout
    end)

    after_each(function()
        CreateFrame = originalCreateFrame
    end)

    ---@return FeatureSection, LayoutStack, Frame
    local function CreateSection(overrides)
        local host = FakeFrame()
        local stack = Layout.Stack(host)
        local options = {
            title = "Encounter Map",
            enabled = true,
        }
        for key, value in pairs(overrides or {}) do
            options[key] = value
        end
        return FeatureSection.Create(stack, options), stack, host
    end

    it("starts with only the header height until content is measured", function()
        local section, stack = CreateSection()
        -- Card paddingY (8) around the 32px header; no content gap while height is 0.
        assert.equals(48, section:GetHeight())
        assert.equals(48, stack:GetHeight())
    end)

    it("parents to stack.container and keeps that entry in sync", function()
        local host = FakeFrame()
        local stack = Layout.Stack(host)
        local stackHeights = {}
        local section = FeatureSection.Create(stack, {
            title = "Encounter Map",
            onStackHeightChanged = function(height)
                table.insert(stackHeights, height)
            end,
        })

        assert.is_true(section.parent == host)
        assert.equals(48, stack:GetHeight())
        assert.equals(48, stackHeights[#stackHeights])

        section:SetContentHeight(100)
        assert.equals(152, section:GetHeight())
        assert.equals(152, stack:GetHeight())
        assert.equals(152, stackHeights[#stackHeights])
    end)

    it("grows when content height is set", function()
        local section = CreateSection()
        section:SetContentHeight(100)
        -- paddingY 8 + header 32 + content gap 4 + content 100 + paddingY 8
        assert.equals(152, section:GetHeight())
    end)

    it("dims and disables content when the feature is turned off", function()
        local section = CreateSection()
        local child = FakeFrame(section.content)
        function child:SetEnabled(enabled)
            self.enabled = enabled == true
        end
        section:SetContentHeight(40)
        section:SetEnabled(false)
        assert.is_false(section:IsEnabled())
        assert.equals(0.4, section.content.alpha)
        assert.is_false(child.enabled)
        assert.equals(1, child.alpha)
    end)

    it("re-applies disabled fade for locked children when the feature turns back on", function()
        local section = CreateSection({ enabled = false })
        local locked = FakeFrame(section.content)
        local nested = FakeFrame(locked)
        -- Stays disabled while the feature is on (e.g. a feed-order slot waiting on an earlier one).
        function locked:SetEnabled()
            self.enabled = false
        end
        function locked:IsEnabled()
            return false
        end
        function nested:SetEnabled(enabled)
            self.enabled = enabled == true
        end
        section:SetContentHeight(40)
        section:SetEnabled(false)
        assert.equals(1, locked.alpha)
        assert.equals(1, nested.alpha)

        section:SetEnabled(true)
        assert.is_false(locked.enabled)
        assert.equals(0.4, locked.alpha)
        -- Nested SetEnabled targets stay gated but opaque under the locked parent's fade.
        assert.is_false(nested.enabled)
        assert.equals(1, nested.alpha)
    end)

    it("keeps configuration callbacks for enable changes only", function()
        local enabledChanges = {}
        local section = CreateSection({
            enabled = false,
            onEnabledChanged = function(enabled)
                table.insert(enabledChanges, enabled)
            end,
        })
        section:SetEnabled(false)
        assert.equals(0, #enabledChanges)
        section:SetEnabled(true)
        assert.same({ true }, enabledChanges)
    end)

    it("draws a divider under the title when asked", function()
        local plain = CreateSection({ card = false })
        assert.equals(nil, plain.children[1].textures)

        local section = CreateSection({ card = false, divider = true })
        local divider = section.children[1].textures[1]
        assert.equals(1, divider.height)
        assert.is_true(divider.points.BOTTOMLEFT ~= nil)
        assert.is_true(divider.points.BOTTOMRIGHT ~= nil)
    end)

    it("keeps nested sections flat so cards are not nested", function()
        local parent = CreateSection()
        local nestedStack = Layout.Stack(parent.content)
        local nested = FeatureSection.Create(nestedStack, {
            title = "Show Remaining Time",
        })
        assert.equals(32, nested:GetHeight())
        nested:SetContentHeight(40)
        assert.equals(72, nested:GetHeight())
    end)

    it("accepts an optional title tooltip", function()
        local section = CreateSection({ tooltip = "Click the vents" })
        assert.equals(48, section:GetHeight())
    end)

    it("can lock the On/Off toggle without changing the feature state", function()
        local function FindToggle(frame)
            if frame.SetChecked then
                return frame
            end
            for _, child in ipairs(frame.children or {}) do
                local found = FindToggle(child)
                if found then
                    return found
                end
            end
        end
        local section = CreateSection()
        local toggle = FindToggle(section)
        assert.is_true(toggle ~= nil)
        section:SetToggleEnabled(false)
        assert.is_false(toggle.enabled)
        assert.equals(0.4, toggle.alpha)
        assert.is_true(section:IsEnabled())
        section:SetEnabled(true)
        assert.is_false(toggle.enabled)
        assert.equals(0.4, toggle.alpha)
        section:SetToggleEnabled(true)
        assert.is_true(toggle.enabled)
        assert.equals(1, toggle.alpha)
    end)

    it("can omit the On/Off toggle and stay enabled", function()
        local section = CreateSection({ toggle = false })
        local header = section.children[1]
        local toggle
        for _, child in ipairs(header.children) do
            if child.SetChecked then
                toggle = child
            end
        end
        assert.is_nil(toggle)
        assert.is_true(section:IsEnabled())
        assert.equals(1, section.content.alpha)
    end)

    it("places a header action to the left of the On/Off toggle", function()
        local section = CreateSection()
        local header = section.children[1]
        local toggle = header.children[2]
        local action = FakeFrame(section)

        section:SetHeaderAction(action)

        assert.is_true(action.parent == header)
        assert.is_true(action.points.RIGHT.relativeTo == toggle)
        assert.equals("LEFT", action.points.RIGHT.relativePoint)
        assert.equals(-8, action.points.RIGHT.x)
    end)

    it("disables the header action while the feature is off", function()
        local section = CreateSection()
        local action = FakeFrame(section)
        function action:SetEnabled(enabled)
            self.enabled = enabled == true
        end
        section:SetHeaderAction(action)
        assert.is_true(action.enabled)

        section:SetEnabled(false)
        assert.is_false(action.enabled)
        section:SetEnabled(true)
        assert.is_true(action.enabled)
    end)

    it("gates nested feature sections without overwriting their On/Off state", function()
        local nestedChanges = {}
        local parent = CreateSection()
        local nestedStack = Layout.Stack(parent.content)
        local nested = FeatureSection.Create(nestedStack, {
            title = "Show Remaining Time",
            enabled = false,
            onEnabledChanged = function(enabled)
                table.insert(nestedChanges, enabled)
            end,
        })
        local nestedChild = FakeFrame(nested.content)
        function nestedChild:SetEnabled(enabled)
            self.enabled = enabled == true
        end
        nested:SetContentHeight(40)
        parent:SetContentHeight(nestedStack:GetHeight())

        parent:RefreshContentInteractive()
        assert.is_false(nested:IsEnabled())
        assert.equals(0, #nestedChanges)
        assert.is_false(nestedChild.enabled)

        nested:SetEnabled(true)
        assert.same({ true }, nestedChanges)
        assert.is_true(nestedChild.enabled)

        parent:SetEnabled(false)
        assert.is_true(nested:IsEnabled())
        assert.same({ true }, nestedChanges)
        assert.is_false(nestedChild.enabled)
    end)
end)
