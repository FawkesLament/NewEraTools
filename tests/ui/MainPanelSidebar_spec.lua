-- Tests for MainPanel sidebar group collapsing, persistence precedence, temporary expand, and scroll sync.
local Loader = require("helpers.loader")

local function FakeTexture()
    local texture = {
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
        return #self.text * 7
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
    function fs:SetAlpha(a)
        self.alpha = a
    end
    function fs:SetFont() end
    return fs
end

local function FakeFrame(frameType, name, parent)
    local frame = {
        frameType = frameType,
        name = name,
        parent = parent,
        shown = true,
        width = 148,
        height = 100,
        scale = 1,
        points = {},
        scripts = {},
        hooks = {},
        verticalScroll = 0,
        scrollChild = nil,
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
    function frame:SetAlpha(a)
        self.alpha = a
    end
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
    function frame:CreateTexture()
        return FakeTexture()
    end
    function frame:CreateFontString(_, _, font)
        return FakeFontString(font)
    end
    function frame:SetScrollChild(child)
        self.scrollChild = child
    end
    function frame:UpdateScrollChildRect()
        self.scrollChildRectUpdated = (self.scrollChildRectUpdated or 0) + 1
    end
    function frame:GetVerticalScrollRange()
        local childHeight = self.scrollChild and self.scrollChild:GetHeight() or 0
        return math.max(childHeight - self.height, 0)
    end
    function frame:GetVerticalScroll()
        return self.verticalScroll
    end
    function frame:SetVerticalScroll(offset)
        self.verticalScroll = offset
    end
    return frame
end

describe("MainPanel sidebar", function()
    local savedGlobals = {}
    local ns
    local savedDb
    local MainPanel
    local PanelGroups

    local function LoadMainPanel(initialSaved)
        ns = Loader.Load()
        assert(loadfile("ui/Assets.lua"))(Loader.ADDON_NAME, ns)
        assert(loadfile("ui/Theme.lua"))(Loader.ADDON_NAME, ns)
        assert(loadfile("ui/Layout.lua"))(Loader.ADDON_NAME, ns)

        ns.Widgets = {
            UnpackColor = function(c)
                return c.r, c.g, c.b, c.a
            end,
            AddHoverHighlight = function(btn)
                return btn:CreateTexture()
            end,
            CreateLabel = function(parent, font, text)
                local label = parent:CreateFontString(nil, "OVERLAY", font)
                if text then
                    label:SetText(text)
                end
                return label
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

        assert(loadfile("ui/MainPanel.lua"))(Loader.ADDON_NAME, ns)
        assert(loadfile("modules/PanelGroups.lua"))(Loader.ADDON_NAME, ns)

        savedDb = ns.Database.Load(initialSaved)
        ns.Modules.Start(savedDb)

        MainPanel = ns.MainPanel
        PanelGroups = ns.PanelGroups
    end

    local function RegisterSampleSections()
        MainPanel:RegisterSection({
            id = "combat_a",
            title = "Combat A",
            group = PanelGroups.COMBAT,
            build = function()
                return 40
            end,
        })
        MainPanel:RegisterSection({
            id = "combat_b",
            title = "Combat B",
            group = PanelGroups.COMBAT,
            build = function()
                return 40
            end,
        })
        MainPanel:RegisterSection({
            id = "util_a",
            title = "Utility A",
            group = PanelGroups.UTILITY_TOOLS,
            build = function()
                return 40
            end,
        })
        MainPanel:RegisterSection({
            id = "dev_log",
            title = "Event Log",
            group = PanelGroups.DEV_TOOLS,
            build = function()
                return 40
            end,
        })
    end

    local function FindSection(frame, id)
        for _, section in ipairs(frame.sections) do
            if section.def.id == id then
                return section
            end
        end
        error("Section not found: " .. tostring(id))
    end

    before_each(function()
        savedGlobals.CreateFrame = CreateFrame
        savedGlobals.CreateFont = CreateFont
        savedGlobals.UIParent = UIParent
        savedGlobals.UISpecialFrames = UISpecialFrames
        savedGlobals.ScrollUtil = ScrollUtil
        savedGlobals.STANDARD_TEXT_FONT = STANDARD_TEXT_FONT
        savedGlobals.DAMAGE_TEXT_FONT = DAMAGE_TEXT_FONT

        UIParent = FakeFrame("Frame", "UIParent", nil)
        UISpecialFrames = {}
        STANDARD_TEXT_FONT = "Fonts\\FRIZQT__.TTF"
        DAMAGE_TEXT_FONT = "Fonts\\FRIZQT__.TTF"
        ScrollUtil = {
            InitScrollFrameWithScrollBar = function() end,
        }
        CreateFrame = function(frameType, name, parent)
            return FakeFrame(frameType, name, parent)
        end
        CreateFont = function()
            return {
                SetFont = function() end,
                SetTextColor = function() end,
                SetShadowOffset = function() end,
                SetShadowColor = function() end,
            }
        end
    end)

    after_each(function()
        CreateFrame = savedGlobals.CreateFrame
        CreateFont = savedGlobals.CreateFont
        UIParent = savedGlobals.UIParent
        UISpecialFrames = savedGlobals.UISpecialFrames
        ScrollUtil = savedGlobals.ScrollUtil
        STANDARD_TEXT_FONT = savedGlobals.STANDARD_TEXT_FONT
        DAMAGE_TEXT_FONT = savedGlobals.DAMAGE_TEXT_FONT
    end)

    it("applies defaultCollapsed to DEV_TOOLS and expands other groups by default", function()
        LoadMainPanel(nil)
        RegisterSampleSections()
        MainPanel:Toggle()

        local frame = MainPanel:GetFrame()
        assert.is_true(PanelGroups.DEV_TOOLS.defaultCollapsed)
        assert.is_false(frame.groupHeaders[PanelGroups.COMBAT].collapsed)
        assert.equals(ns.Assets.Icons.CHEVRON_DOWN, frame.groupHeaders[PanelGroups.COMBAT].chevron.atlas)
        assert.is_true(FindSection(frame, "combat_a").navButton:IsShown())

        assert.is_true(frame.groupHeaders[PanelGroups.DEV_TOOLS].collapsed)
        assert.equals(ns.Assets.Icons.CHEVRON_RIGHT, frame.groupHeaders[PanelGroups.DEV_TOOLS].chevron.atlas)
        assert.is_false(FindSection(frame, "dev_log").navButton:IsShown())
        assert.is_nil(savedDb.ui.collapsedGroups.DEV_TOOLS)
    end)

    it("persists explicit booleans in NewEraToolsDB.ui.collapsedGroups and honors saved false over defaultCollapsed", function()
        LoadMainPanel({
            ui = {
                collapsedGroups = {
                    DEV_TOOLS = false,
                    UTILITY_TOOLS = true,
                },
            },
        })
        RegisterSampleSections()
        MainPanel:Toggle()

        local frame = MainPanel:GetFrame()
        assert.is_false(frame.groupHeaders[PanelGroups.DEV_TOOLS].collapsed)
        assert.is_true(FindSection(frame, "dev_log").navButton:IsShown())
        assert.is_true(frame.groupHeaders[PanelGroups.UTILITY_TOOLS].collapsed)
        assert.is_false(FindSection(frame, "util_a").navButton:IsShown())

        -- Clicking a collapsed group writes explicit false (not nil).
        frame.groupHeaders[PanelGroups.UTILITY_TOOLS]:Click()
        assert.equals(false, savedDb.ui.collapsedGroups.UTILITY_TOOLS)
        assert.is_true(FindSection(frame, "util_a").navButton:IsShown())

        -- Clicking again writes explicit true.
        frame.groupHeaders[PanelGroups.UTILITY_TOOLS]:Click()
        assert.equals(true, savedDb.ui.collapsedGroups.UTILITY_TOOLS)
        assert.is_false(FindSection(frame, "util_a").navButton:IsShown())
    end)

    it("recomputes scroll child height and clamps scroll offset when collapsing a group", function()
        LoadMainPanel(nil)
        RegisterSampleSections()
        MainPanel:Toggle()

        local frame = MainPanel:GetFrame()
        local expandedHeight = frame.navContent:GetHeight()
        frame.navScrollFrame:SetHeight(50)
        frame.navScrollFrame:SetVerticalScroll(frame.navScrollFrame:GetVerticalScrollRange())

        frame.groupHeaders[PanelGroups.COMBAT]:Click()
        local collapsedHeight = frame.navContent:GetHeight()
        assert.is_true(collapsedHeight < expandedHeight)
        assert.equals(frame.navScrollFrame:GetVerticalScrollRange(), frame.navScrollFrame:GetVerticalScroll())

        frame.groupHeaders[PanelGroups.COMBAT]:Click()
        assert.equals(expandedHeight, frame.navContent:GetHeight())
    end)

    it("allows manually collapsing the active module's group without changing the active page", function()
        LoadMainPanel(nil)
        RegisterSampleSections()
        MainPanel:Toggle()

        local frame = MainPanel:GetFrame()
        local active = FindSection(frame, "combat_a")
        assert.equals("combat_a", frame.activeSection.def.id)

        frame.groupHeaders[PanelGroups.COMBAT]:Click()
        assert.is_true(frame.groupHeaders[PanelGroups.COMBAT].collapsed)
        assert.is_false(active.navButton:IsShown())
        assert.equals("combat_a", frame.activeSection.def.id)
        assert.is_true(active:IsShown())
    end)

    it("temporarily expands a collapsed group on programmatic SelectSection and panel reopen without overwriting saved state", function()
        LoadMainPanel({
            ui = {
                collapsedGroups = {
                    DEV_TOOLS = true,
                },
            },
        })
        RegisterSampleSections()

        assert.is_true(MainPanel:SelectSection("dev_log"))
        local frame = MainPanel:GetFrame()
        assert.is_true(frame:IsShown())
        assert.equals("dev_log", frame.activeSection.def.id)
        assert.is_false(frame.groupHeaders[PanelGroups.DEV_TOOLS].collapsed)
        assert.is_true(FindSection(frame, "dev_log").navButton:IsShown())
        -- Saved preference must stay true.
        assert.equals(true, savedDb.ui.collapsedGroups.DEV_TOOLS)

        -- Closing and reopening while dev_log is still active re-applies temporary expand.
        MainPanel:Toggle()
        assert.is_false(frame:IsShown())
        MainPanel:Toggle()
        assert.is_true(frame:IsShown())
        assert.is_false(frame.groupHeaders[PanelGroups.DEV_TOOLS].collapsed)
        assert.equals(true, savedDb.ui.collapsedGroups.DEV_TOOLS)

        -- Switching to another group, then closing and reopening restores DEV_TOOLS to its saved collapsed state.
        FindSection(frame, "combat_a").navButton:Click()
        MainPanel:Toggle()
        MainPanel:Toggle()
        assert.is_true(frame.groupHeaders[PanelGroups.DEV_TOOLS].collapsed)
        assert.is_false(FindSection(frame, "dev_log").navButton:IsShown())
    end)
end)
