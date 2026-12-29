-- Tests for UnderlineTabBar, TabbedHeader, and MainPanel tabbed-header integration.
local Loader = require("helpers.loader")

local function FakeTexture(layer)
    local texture = {
        layer = layer,
        shown = true,
        points = {},
    }
    function texture:SetAllPoints() end
    function texture:SetPoint(...)
        self.points[#self.points + 1] = { ... }
    end
    function texture:ClearAllPoints()
        self.points = {}
    end
    function texture:SetSize(w, h)
        self.width = w
        self.height = h
    end
    function texture:SetWidth(w)
        self.width = w
    end
    function texture:SetHeight(h)
        self.height = h
    end
    function texture:SetColorTexture(r, g, b, a)
        self.color = { r, g, b, a }
    end
    function texture:SetTexture(path)
        self.texture = path
    end
    function texture:SetAtlas(atlas)
        self.atlas = atlas
    end
    function texture:SetVertexColor(r, g, b, a)
        self.vertexColor = { r, g, b, a }
    end
    function texture:SetSnapToPixelGrid(snap)
        self.snapped = snap
    end
    function texture:SetTexelSnappingBias(bias)
        self.bias = bias
    end
    function texture:SetShown(shown)
        self.shown = shown == true
    end
    function texture:IsShown()
        return self.shown == true
    end
    function texture:Show()
        self.shown = true
    end
    function texture:Hide()
        self.shown = false
    end
    return texture
end

local function FakeFontString(font)
    local fs = {
        font = font,
        text = "",
        points = {},
    }
    function fs:SetText(text)
        self.text = text or ""
    end
    function fs:GetText()
        return self.text
    end
    function fs:SetPoint(...)
        self.points[#self.points + 1] = { ... }
    end
    function fs:ClearAllPoints()
        self.points = {}
    end
    function fs:SetWidth(w)
        self.width = w
    end
    function fs:SetHeight(h)
        self.height = h
    end
    function fs:GetStringWidth()
        return #self.text * 8
    end
    function fs:GetStringHeight()
        return 14
    end
    function fs:SetJustifyH() end
    function fs:SetJustifyV() end
    function fs:SetWordWrap() end
    function fs:SetTextColor(r, g, b, a)
        self.color = { r, g, b, a }
    end
    return fs
end

local function FakeFrame(frameType, name, parent)
    local frame = {
        frameType = frameType,
        name = name,
        parent = parent,
        shown = true,
        enabled = true,
        alpha = 1,
        width = 494,
        height = 40,
        scale = 1,
        points = {},
        scripts = {},
        hooks = {},
        clipsChildren = false,
        verticalScroll = 0,
    }

    local function FireScript(scriptName, ...)
        if frame.scripts[scriptName] then
            frame.scripts[scriptName](frame, ...)
        end
        local hookList = frame.hooks[scriptName]
        if hookList then
            for _, fn in ipairs(hookList) do
                fn(frame, ...)
            end
        end
    end

    function frame:GetName()
        return self.name
    end
    function frame:GetParent()
        return self.parent
    end
    function frame:SetParent(newParent)
        self.parent = newParent
    end
    function frame:SetSize(w, h)
        self.width = w
        self.height = h
    end
    function frame:SetWidth(w)
        self.width = w
    end
    function frame:GetWidth()
        return self.width
    end
    function frame:SetHeight(h)
        self.height = h
    end
    function frame:GetHeight()
        return self.height
    end
    function frame:SetScale(s)
        self.scale = s
    end
    function frame:GetScale()
        return self.scale
    end
    function frame:GetCenter()
        return 500, 400
    end
    function frame:SetPoint(...)
        self.points[#self.points + 1] = { ... }
    end
    function frame:ClearAllPoints()
        self.points = {}
    end
    function frame:SetClipsChildren(clips)
        self.clipsChildren = clips == true
    end
    function frame:Show()
        if not self.shown then
            self.shown = true
            FireScript("OnShow")
        end
    end
    function frame:Hide()
        if self.shown then
            self.shown = false
            FireScript("OnHide")
        end
    end
    function frame:SetShown(shown)
        if shown then
            self:Show()
        else
            self:Hide()
        end
    end
    function frame:IsShown()
        return self.shown == true
    end
    function frame:IsVisible()
        return self.shown == true
    end
    function frame:Enable()
        self.enabled = true
    end
    function frame:Disable()
        self.enabled = false
    end
    function frame:SetEnabled(value)
        self.enabled = value == true
    end
    function frame:IsEnabled()
        return self.enabled == true
    end
    function frame:SetAlpha(a)
        self.alpha = a
    end
    function frame:GetAlpha()
        return self.alpha
    end
    function frame:Raise() end
    function frame:SetFrameStrata() end
    function frame:SetToplevel() end
    function frame:SetClampedToScreen() end
    function frame:SetMovable() end
    function frame:EnableMouse() end
    function frame:EnableMouseWheel() end
    function frame:RegisterForDrag() end
    function frame:StartMoving() end
    function frame:StopMovingOrSizing() end
    function frame:SetBackdrop() end
    function frame:SetBackdropColor() end
    function frame:SetBackdropBorderColor() end
    function frame:SetScript(scriptName, handler)
        self.scripts[scriptName] = handler
    end
    function frame:GetScript(scriptName)
        return self.scripts[scriptName]
    end
    function frame:HookScript(scriptName, handler)
        self.hooks[scriptName] = self.hooks[scriptName] or {}
        table.insert(self.hooks[scriptName], handler)
    end
    function frame:Click()
        FireScript("OnClick")
    end
    function frame:Enter()
        FireScript("OnEnter")
    end
    function frame:Leave()
        FireScript("OnLeave")
    end
    function frame:CreateTexture(_, layer)
        return FakeTexture(layer)
    end
    function frame:CreateFontString(_, _, font)
        return FakeFontString(font)
    end
    function frame:SetScrollChild(child)
        self.scrollChild = child
    end
    function frame:UpdateScrollChildRect() end
    function frame:GetVerticalScrollRange()
        return 0
    end
    function frame:GetVerticalScroll()
        return self.verticalScroll
    end
    function frame:SetVerticalScroll(offset)
        self.verticalScroll = offset
    end
    return frame
end

describe("UnderlineTabBar and TabbedHeader", function()
    local savedGlobals = {}
    local ns

    local function LoadComponents()
        ns = Loader.Load()
        assert(loadfile("ui/Assets.lua"))(Loader.ADDON_NAME, ns)
        assert(loadfile("ui/Theme.lua"))(Loader.ADDON_NAME, ns)
        assert(loadfile("ui/Layout.lua"))(Loader.ADDON_NAME, ns)

        ns.Widgets = {
            UnpackColor = function(c)
                return c.r, c.g, c.b, c.a
            end,
            AddHoverHighlight = function(btn)
                return btn:CreateTexture(nil, "HIGHLIGHT")
            end,
            CreateLabel = function(parent, font, text)
                local label = parent:CreateFontString(nil, "OVERLAY", font)
                if text then
                    label:SetText(text)
                end
                return label
            end,
            CreateToggleSwitch = function(parent, onToggle)
                local checked = false
                local toggle = FakeFrame("Button", nil, parent)
                toggle:SetSize(40, 20)
                function toggle:SetChecked(value)
                    checked = value == true
                end
                function toggle:IsChecked()
                    return checked
                end
                toggle:SetScript("OnClick", function()
                    onToggle(not checked)
                end)
                return toggle
            end,
            CreateSurface = function(parent, _, _, name)
                return FakeFrame("Frame", name, parent)
            end,
            CreateCloseButton = function(parent, onClick)
                local btn = FakeFrame("Button", nil, parent)
                btn:SetScript("OnClick", onClick)
                return btn
            end,
            CreateCollapseButton = function(parent, onClick)
                local btn = FakeFrame("Button", nil, parent)
                btn:SetScript("OnClick", onClick)
                function btn:SetCollapsed() end
                return btn
            end,
            CreateLayoutEditButton = function(parent, _, onClick)
                local btn = FakeFrame("Button", nil, parent)
                btn:SetScript("OnClick", onClick)
                return btn
            end,
        }
        ns.Slider = {
            Create = function(parent)
                local slider = FakeFrame("Slider", nil, parent)
                function slider:SetValue() end
                return slider
            end,
        }
        ns.CollapsiblePanel = {
            Attach = function()
                return { Toggle = function() end }
            end,
        }
        ns.FeatureSection = {
            SetSubtreeInteractive = function() end,
        }
        ns.LayoutEditor = {
            BeginGlobal = function() end,
        }

        assert(loadfile("ui/UnderlineTabBar.lua"))(Loader.ADDON_NAME, ns)
        assert(loadfile("ui/TabbedHeader.lua"))(Loader.ADDON_NAME, ns)
        assert(loadfile("ui/MainPanel.lua"))(Loader.ADDON_NAME, ns)
        assert(loadfile("modules/PanelGroups.lua"))(Loader.ADDON_NAME, ns)
    end

    before_each(function()
        savedGlobals.CreateFrame = _G.CreateFrame
        savedGlobals.CreateFont = _G.CreateFont
        savedGlobals.UIParent = _G.UIParent
        savedGlobals.UISpecialFrames = _G.UISpecialFrames
        savedGlobals.ScrollUtil = _G.ScrollUtil
        savedGlobals.GameTooltip = _G.GameTooltip
        savedGlobals.STANDARD_TEXT_FONT = _G.STANDARD_TEXT_FONT
        savedGlobals.DAMAGE_TEXT_FONT = _G.DAMAGE_TEXT_FONT

        _G.UIParent = FakeFrame("Frame", "UIParent", nil)
        _G.UISpecialFrames = {}
        _G.STANDARD_TEXT_FONT = "Fonts\\FRIZQT__.TTF"
        _G.DAMAGE_TEXT_FONT = "Fonts\\FRIZQT__.TTF"
        _G.ScrollUtil = {
            InitScrollFrameWithScrollBar = function() end,
        }
        _G.GameTooltip = {
            SetOwner = function() end,
            SetText = function() end,
            Show = function() end,
            Hide = function() end,
        }
        _G.CreateFrame = function(frameType, name, parent)
            return FakeFrame(frameType, name, parent)
        end
        _G.CreateFont = function()
            return {
                SetFont = function() end,
                SetTextColor = function() end,
                SetShadowOffset = function() end,
                SetShadowColor = function() end,
            }
        end
    end)

    after_each(function()
        _G.CreateFrame = savedGlobals.CreateFrame
        _G.CreateFont = savedGlobals.CreateFont
        _G.UIParent = savedGlobals.UIParent
        _G.UISpecialFrames = savedGlobals.UISpecialFrames
        _G.ScrollUtil = savedGlobals.ScrollUtil
        _G.GameTooltip = savedGlobals.GameTooltip
        _G.STANDARD_TEXT_FONT = savedGlobals.STANDARD_TEXT_FONT
        _G.DAMAGE_TEXT_FONT = savedGlobals.DAMAGE_TEXT_FONT
    end)

    it("renders active gold OVERLAY underline, normal muted text, and hover feedback on UnderlineTabBar", function()
        LoadComponents()
        local parent = FakeFrame("Frame", nil, _G.UIParent)
        local selected = {}
        local bar = ns.UnderlineTabBar.Create(parent, {
            { value = "raid", text = "Raid" },
            { value = "personal", text = "Personal" },
            { value = "settings", text = "General" },
        }, function(value)
            selected[#selected + 1] = value
        end, { selected = "raid" })

        local Colors = ns.Theme.Colors
        local raidTab = bar.tabs[1]
        local personalTab = bar.tabs[2]

        -- Active tab: pure white text, 2px gold indicator on OVERLAY, no hover background.
        assert.equals("OVERLAY", raidTab.indicator.layer)
        assert.equals(2, raidTab.indicator.height)
        assert.is_true(raidTab.indicator:IsShown())
        assert.same(
            { Colors.Accent.MENU_GOLD.r, Colors.Accent.MENU_GOLD.g, Colors.Accent.MENU_GOLD.b, 1 },
            raidTab.indicator.color
        )
        assert.same({ 1, 1, 1 }, raidTab.label.color)
        assert.is_false(raidTab.hoverBg:IsShown())

        -- Unselected normal tab: muted text, no indicator, no hover background.
        assert.is_false(personalTab.indicator:IsShown())
        assert.is_false(personalTab.hoverBg:IsShown())
        assert.same(
            { Colors.Text.TAB_NORMAL.r, Colors.Text.TAB_NORMAL.g, Colors.Text.TAB_NORMAL.b },
            personalTab.label.color
        )

        -- Hover unselected tab: brighter text + subtle 2px indicator + faint hover background.
        personalTab:Enter()
        assert.is_true(personalTab.indicator:IsShown())
        assert.is_true(personalTab.hoverBg:IsShown())
        assert.same(
            { Colors.Text.TAB_HOVER.r, Colors.Text.TAB_HOVER.g, Colors.Text.TAB_HOVER.b },
            personalTab.label.color
        )
        assert.same(
            {
                Colors.Border.TAB_HOVER.r,
                Colors.Border.TAB_HOVER.g,
                Colors.Border.TAB_HOVER.b,
                Colors.Border.TAB_HOVER.a,
            },
            personalTab.indicator.color
        )

        personalTab:Leave()
        assert.is_false(personalTab.indicator:IsShown())
        assert.is_false(personalTab.hoverBg:IsShown())

        -- Clicking invokes onSelect and SetSelected updates active visual.
        personalTab:Click()
        assert.same({ "personal" }, selected)
        bar:SetSelected("personal")
        assert.equals("personal", bar:GetSelected())
        assert.is_false(raidTab.indicator:IsShown())
        assert.is_true(personalTab.indicator:IsShown())
    end)

    it("gates clicks on disabled tabs and supports SetOnSelect and SetItems", function()
        LoadComponents()
        local parent = FakeFrame("Frame", nil, _G.UIParent)
        local calls = {}
        local bar = ns.UnderlineTabBar.Create(parent, {
            { value = "a", text = "Alpha" },
            { value = "b", text = "Beta", disabled = true },
        }, nil, { selected = "a" })

        bar:SetOnSelect(function(value)
            calls[#calls + 1] = value
        end)

        bar.tabs[2]:Click()
        assert.same({}, calls)

        bar:SetTabEnabled("b", true)
        bar.tabs[2]:Click()
        assert.same({ "b" }, calls)

        bar:SetEnabled(false)
        bar.tabs[1]:Click()
        assert.same({ "b" }, calls)

        bar:SetEnabled(true)
        local widthBefore = bar:GetContentWidth()
        bar:SetItems({
            { value = "a", text = "A" },
            { value = "b", text = "B" },
        })
        assert.is_true(bar:GetContentWidth() < widthBefore)
    end)

    it("builds a 40px 3-segment TabbedHeader with vertical separator and 20px toggle safety gap", function()
        LoadComponents()
        local parent = FakeFrame("Frame", nil, _G.UIParent)
        local toggleStates = {}
        local header = ns.TabbedHeader.Create(parent, {
            title = "Tactical Note",
            tabs = {
                { value = "raid", text = "Raid" },
                { value = "personal", text = "Personal" },
                { value = "settings", text = "General" },
                { value = "help", text = "Help" },
            },
            selectedTab = "raid",
            enabled = true,
            onEnabledChanged = function(enabled)
                toggleStates[#toggleStates + 1] = enabled
            end,
        })

        assert.equals(40, header:GetHeight())
        assert.equals("ARTWORK", header.bottomDivider.layer)
        assert.equals(1, header.verticalDivider.width)
        assert.equals(16, header.verticalDivider.height)
        assert.is_true(header.tabSlot.clipsChildren)
        assert.is_true(header.toggle ~= nil)

        -- Verify tabSlot reserves at least 20px before the right toggle.
        local foundRightAnchor = false
        for _, pt in ipairs(header.tabSlot.points) do
            if pt[1] == "RIGHT" and pt[2] == header.toggle and pt[3] == "LEFT" then
                assert.equals(-20, pt[4])
                foundRightAnchor = true
            end
        end
        assert.is_true(foundRightAnchor)

        -- Toggle callback fires on state change.
        header.toggle:Click()
        assert.same({ false }, toggleStates)
        assert.is_false(header:IsEnabled())
    end)

    it("mounts TabbedHeader in MainPanel when section defines tabs without affecting standard sections", function()
        LoadComponents()
        local savedDb = ns.Database.Load(nil)
        ns.Modules.Start(savedDb)

        local receivedTabBar
        local selectedTabs = {}
        ns.MainPanel:RegisterSection({
            id = "tabbed_page",
            title = "Tabbed Page",
            group = ns.PanelGroups.COMBAT,
            enabled = true,
            onEnabledChanged = function() end,
            tabs = {
                { value = "t1", text = "Tab 1" },
                { value = "t2", text = "Tab 2" },
            },
            initialTab = "t1",
            onTabChanged = function(value)
                selectedTabs[#selectedTabs + 1] = value
            end,
            build = function(container)
                receivedTabBar = container.tabBar
                return 100
            end,
        })
        ns.MainPanel:RegisterSection({
            id = "plain_page",
            title = "Plain Page",
            subtitle = "Standard description",
            group = ns.PanelGroups.COMBAT,
            build = function()
                return 80
            end,
        })

        ns.MainPanel:Toggle()
        local frame = ns.MainPanel:GetFrame()
        local tabbedSection = frame.sections[1]
        local plainSection = frame.sections[2]

        assert.equals(40, tabbedSection:GetHeight())
        assert.is_true(receivedTabBar ~= nil)
        assert.equals("t1", receivedTabBar:GetSelected())
        receivedTabBar.tabs[2]:Click()
        assert.same({ "t2" }, selectedTabs)

        -- Plain section keeps its standard non-tabbed header without tabBar.
        assert.is_nil(plainSection.body.tabBar)
        assert.is_true(plainSection:GetHeight() > 40)
    end)
end)
