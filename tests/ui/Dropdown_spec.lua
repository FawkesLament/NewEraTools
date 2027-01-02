-- Tests for ns.Dropdown: smart upward/downward popup flipping across scales and screen clamping.
local Loader = require("helpers.loader")

local function NewTexture()
    local texture = { shown = true, points = {} }
    function texture:SetAllPoints() end
    function texture:SetPoint(point, relativeTo, relativePoint, x, y)
        self.points[#self.points + 1] = { point, relativeTo, relativePoint, x or 0, y or 0 }
    end
    function texture:SetWidth(w)
        self.width = w
    end
    function texture:SetHeight(h)
        self.height = h
    end
    function texture:SetColorTexture(r, g, b, a)
        self.color = { r = r, g = g, b = b, a = a }
    end
    function texture:Show()
        self.shown = true
    end
    function texture:Hide()
        self.shown = false
    end
    return texture
end

local function NewLine()
    local line = {}
    function line:SetThickness() end
    function line:SetColorTexture() end
    function line:SetSnapToPixelGrid() end
    function line:SetTexelSnappingBias() end
    function line:SetStartPoint() end
    function line:SetEndPoint() end
    return line
end

local function NewFontString()
    local fs = { text = "", shown = true, points = {} }
    function fs:SetFontObject() end
    function fs:SetText(text)
        self.text = text or ""
    end
    function fs:GetStringWidth()
        return #self.text * 6
    end
    function fs:SetTextColor() end
    function fs:SetJustifyH() end
    function fs:SetWordWrap() end
    function fs:SetPoint(point, relativeTo, relativePoint, x, y)
        self.points[#self.points + 1] = { point, relativeTo, relativePoint, x or 0, y or 0 }
    end
    function fs:Show()
        self.shown = true
    end
    function fs:Hide()
        self.shown = false
    end
    return fs
end

local function NewFrame(kind, parent)
    local frame = {
        kind = kind,
        parent = parent,
        shown = true,
        width = 0,
        height = 0,
        scale = 1,
        alpha = 1,
        enabled = true,
        clampedToScreen = false,
        frameLevel = 1,
        frameStrata = "MEDIUM",
        points = {},
        scripts = {},
        hooks = {},
        children = {},
        verticalScroll = 0,
        verticalScrollRange = 0,
    }
    if parent and parent.children then
        parent.children[#parent.children + 1] = frame
    end

    function frame:GetParent()
        return self.parent
    end
    function frame:SetParent(nextParent)
        self.parent = nextParent
    end
    function frame:SetAllPoints() end
    function frame:ClearAllPoints()
        self.points = {}
    end
    function frame:SetPoint(point, relativeTo, relativePoint, x, y)
        self.points[#self.points + 1] = { point, relativeTo, relativePoint, x or 0, y or 0 }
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
    function frame:GetEffectiveScale()
        local parentScale = self.parent and self.parent.GetEffectiveScale and self.parent:GetEffectiveScale() or 1
        return self.scale * parentScale
    end
    function frame:GetTop()
        return self._top
    end
    function frame:GetBottom()
        return self._bottom
    end
    function frame:SetClampedToScreen(clamped)
        self.clampedToScreen = clamped == true
    end
    function frame:SetBackdrop() end
    function frame:SetBackdropColor() end
    function frame:SetBackdropBorderColor() end
    function frame:SetNormalFontObject() end
    function frame:SetDisabledFontObject() end
    function frame:SetFrameStrata(strata)
        self.frameStrata = strata
    end
    function frame:SetFrameLevel(level)
        self.frameLevel = level
    end
    function frame:GetFrameLevel()
        return self.frameLevel
    end
    function frame:Raise() end
    function frame:EnableMouse() end
    function frame:EnableMouseWheel() end
    function frame:SetAlpha(a)
        self.alpha = a
    end
    function frame:SetEnabled(enabled)
        self.enabled = enabled == true
    end
    function frame:IsEnabled()
        return self.enabled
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
    function frame:SetScrollChild(child)
        self.scrollChild = child
    end
    function frame:GetVerticalScroll()
        return self.verticalScroll
    end
    function frame:SetVerticalScroll(v)
        self.verticalScroll = v
    end
    function frame:GetVerticalScrollRange()
        return self.verticalScrollRange
    end
    function frame:CreateTexture()
        return NewTexture()
    end
    function frame:CreateLine()
        return NewLine()
    end
    function frame:CreateFontString()
        return NewFontString()
    end
    function frame:SetScript(name, handler)
        self.scripts[name] = handler
    end
    function frame:HookScript(name, handler)
        self.hooks[name] = self.hooks[name] or {}
        self.hooks[name][#self.hooks[name] + 1] = handler
    end

    return frame
end

local function BuildItems(count)
    local items = {}
    for i = 1, count do
        items[i] = { value = i, text = "Option " .. i }
    end
    return items
end

describe("Dropdown", function()
    local ns, Dropdown, uiParent
    local originalCreateFrame, originalCreateFont, originalUIParent, originalScrollUtil
    local originalStandardFont, originalDamageFont

    local function FindTrigger(dropdown)
        for _, child in ipairs(dropdown.children) do
            if child.kind == "Button" and child.scripts.OnClick then
                return child
            end
        end
        error("Trigger button not found")
    end

    local function FindMenu()
        for _, child in ipairs(uiParent.children) do
            if child.kind == "Frame" and child.frameStrata == "TOOLTIP" then
                return child
            end
        end
        error("Popup menu frame not found")
    end

    local function AssertAnchors(menu, expected)
        assert.equals(#expected, #menu.points)
        for i, want in ipairs(expected) do
            local got = menu.points[i]
            assert.equals(want[1], got[1])
            assert.is_true(want[2] == got[2])
            assert.equals(want[3], got[3])
            assert.equals(want[4], got[4])
            assert.equals(want[5], got[5])
        end
    end

    before_each(function()
        originalCreateFrame = _G.CreateFrame
        originalCreateFont = _G.CreateFont
        originalUIParent = _G.UIParent
        originalScrollUtil = _G.ScrollUtil
        originalStandardFont = _G.STANDARD_TEXT_FONT
        originalDamageFont = _G.DAMAGE_TEXT_FONT

        uiParent = NewFrame("Frame", nil)
        uiParent.scale = 1
        uiParent._bottom = 0
        uiParent._top = 768

        _G.UIParent = uiParent
        _G.STANDARD_TEXT_FONT = "Fonts\\FRIZQT__.TTF"
        _G.DAMAGE_TEXT_FONT = "Fonts\\FRIZQT__.TTF"
        _G.CreateFont = function()
            return {
                SetFont = function() end,
                SetTextColor = function() end,
                SetShadowOffset = function() end,
                SetShadowColor = function() end,
            }
        end
        _G.CreateFrame = function(kind, _, parent)
            return NewFrame(kind, parent)
        end
        _G.ScrollUtil = {
            InitScrollFrameWithScrollBar = function() end,
        }

        ns = { ADDON_NAME = Loader.ADDON_NAME, L = {}, Util = {} }
        assert(loadfile("ui/Assets.lua"))(Loader.ADDON_NAME, ns)
        assert(loadfile("ui/Theme.lua"))(Loader.ADDON_NAME, ns)
        assert(loadfile("ui/Widgets.lua"))(Loader.ADDON_NAME, ns)
        assert(loadfile("ui/Dropdown.lua"))(Loader.ADDON_NAME, ns)
        Dropdown = ns.Dropdown
    end)

    after_each(function()
        _G.CreateFrame = originalCreateFrame
        _G.CreateFont = originalCreateFont
        _G.UIParent = originalUIParent
        _G.ScrollUtil = originalScrollUtil
        _G.STANDARD_TEXT_FONT = originalStandardFont
        _G.DAMAGE_TEXT_FONT = originalDamageFont
    end)

    it("opens downward with clamping enabled when there is enough space below", function()
        local panel = NewFrame("Frame", uiParent)
        local dropdown = Dropdown.Create(panel, BuildItems(5), function() end)
        dropdown._bottom = 450
        dropdown._top = 472

        FindTrigger(dropdown).scripts.OnClick()
        local menu = FindMenu()

        assert.is_true(menu.clampedToScreen)
        assert.is_true(menu:IsShown())
        AssertAnchors(menu, {
            { "TOPLEFT", dropdown, "BOTTOMLEFT", 0, -2 },
            { "TOPRIGHT", dropdown, "BOTTOMRIGHT", 0, -2 },
        })
    end)

    it("flips upward when near the bottom at 150% panel scale", function()
        -- 1080p UIParent scale ~0.711 -> UIParent height = 1080; 150% panel scale -> effective scale ~1.0665.
        uiParent.scale = 0.711111
        uiParent._top = 1080
        local panel = NewFrame("Frame", uiParent)
        panel.scale = 1.5

        -- 8 visible rows: menu height = 8 * 22 + 2 = 178 in menu coords (~189.8 screen units).
        -- Trigger bottom at 140 in panel coords (~149.3 screen units) -> overflows bottom, plenty of room above.
        local dropdown = Dropdown.Create(panel, BuildItems(12), function() end)
        dropdown._bottom = 140
        dropdown._top = 162

        FindTrigger(dropdown).scripts.OnClick()
        local menu = FindMenu()

        assert.is_true(menu.clampedToScreen)
        assert.is_true(math.abs(menu:GetScale() - 1.5) < 1e-6)
        AssertAnchors(menu, {
            { "BOTTOMLEFT", dropdown, "TOPLEFT", 0, 2 },
            { "BOTTOMRIGHT", dropdown, "TOPRIGHT", 0, 2 },
        })
    end)

    it("stays downward when space below is tight but space above is even smaller", function()
        local panel = NewFrame("Frame", uiParent)
        uiParent._top = 200
        local dropdown = Dropdown.Create(panel, BuildItems(8), function() end)
        -- 120 below, 58 above; menu height is 178, so neither fits, but below has more room.
        dropdown._bottom = 120
        dropdown._top = 142

        FindTrigger(dropdown).scripts.OnClick()
        local menu = FindMenu()

        AssertAnchors(menu, {
            { "TOPLEFT", dropdown, "BOTTOMLEFT", 0, -2 },
            { "TOPRIGHT", dropdown, "BOTTOMRIGHT", 0, -2 },
        })
    end)

    it("re-evaluates direction dynamically after the trigger moves between opens", function()
        local panel = NewFrame("Frame", uiParent)
        local dropdown = Dropdown.Create(panel, BuildItems(8), function() end)
        local trigger = FindTrigger(dropdown)

        -- First open near the bottom -> opens upward.
        dropdown._bottom = 60
        dropdown._top = 82
        trigger.scripts.OnClick()
        local menu = FindMenu()
        AssertAnchors(menu, {
            { "BOTTOMLEFT", dropdown, "TOPLEFT", 0, 2 },
            { "BOTTOMRIGHT", dropdown, "TOPRIGHT", 0, 2 },
        })

        -- Close, move panel near the top, reopen -> switches back to downward.
        dropdown:Close()
        dropdown._bottom = 600
        dropdown._top = 622
        trigger.scripts.OnClick()
        AssertAnchors(menu, {
            { "TOPLEFT", dropdown, "BOTTOMLEFT", 0, -2 },
            { "TOPRIGHT", dropdown, "BOTTOMRIGHT", 0, -2 },
        })

        -- Close, move panel back to the bottom, reopen -> flips upward again.
        dropdown:Close()
        dropdown._bottom = 40
        dropdown._top = 62
        trigger.scripts.OnClick()
        AssertAnchors(menu, {
            { "BOTTOMLEFT", dropdown, "TOPLEFT", 0, 2 },
            { "BOTTOMRIGHT", dropdown, "TOPRIGHT", 0, 2 },
        })
    end)

    it("falls back to downward when trigger layout bounds are not yet available", function()
        local panel = NewFrame("Frame", uiParent)
        local dropdown = Dropdown.Create(panel, BuildItems(4), function() end)
        -- _bottom and _top intentionally nil.

        FindTrigger(dropdown).scripts.OnClick()
        local menu = FindMenu()

        AssertAnchors(menu, {
            { "TOPLEFT", dropdown, "BOTTOMLEFT", 0, -2 },
            { "TOPRIGHT", dropdown, "BOTTOMRIGHT", 0, -2 },
        })
    end)
end)
