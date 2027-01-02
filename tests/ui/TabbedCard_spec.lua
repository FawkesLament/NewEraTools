-- Tests for ns.TabbedCard: tab switching, dynamic pane heights, status dots, and sticky header lifecycle.
local Loader = require("helpers.loader")

local function NewTexture()
    local texture = {
        shown = true,
        points = {},
        masks = {},
        color = nil,
    }
    function texture:SetAllPoints() end
    function texture:ClearAllPoints()
        self.points = {}
    end
    function texture:SetPoint(point, relativeTo, relativePoint, x, y)
        self.points[#self.points + 1] = { point, relativeTo, relativePoint, x or 0, y or 0 }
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
        self.color = { r = r, g = g, b = b, a = a }
    end
    function texture:SetTexture(path)
        self.texture = path
    end
    function texture:AddMaskTexture(mask)
        self.masks[#self.masks + 1] = mask
    end
    function texture:SetSnapToPixelGrid() end
    function texture:SetTexelSnappingBias() end
    function texture:Show()
        self.shown = true
    end
    function texture:Hide()
        self.shown = false
    end
    function texture:IsShown()
        return self.shown
    end
    return texture
end

local function NewFrame(kind, parent)
    local frame = {
        kind = kind,
        parent = parent,
        shown = true,
        width = 400,
        height = 0,
        alpha = 1,
        frameLevel = 1,
        points = {},
        scripts = {},
        hooks = {},
        children = {},
        textures = {},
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
    function frame:SetAlpha(a)
        self.alpha = a
    end
    function frame:GetAlpha()
        return self.alpha
    end
    function frame:SetFrameLevel(level)
        self.frameLevel = level
    end
    function frame:GetFrameLevel()
        return self.frameLevel
    end
    function frame:SetClipsChildren() end
    function frame:EnableMouse() end
    function frame:EnableMouseWheel() end
    function frame:SetMouseClickEnabled() end
    function frame:SetMouseMotionEnabled() end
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
    function frame:SetScript(event, fn)
        self.scripts[event] = fn
    end
    function frame:GetScript(event)
        return self.scripts[event]
    end
    function frame:HookScript(event, fn)
        self.hooks[event] = self.hooks[event] or {}
        self.hooks[event][#self.hooks[event] + 1] = fn
    end
    function frame:Fire(event, ...)
        if self.scripts[event] then
            self.scripts[event](self, ...)
        end
        for _, fn in ipairs(self.hooks[event] or {}) do
            fn(self, ...)
        end
    end
    function frame:CreateTexture()
        local tex = NewTexture()
        self.textures[#self.textures + 1] = tex
        return tex
    end
    function frame:CreateMaskTexture()
        return NewTexture()
    end
    function frame:CreateFontString()
        local label = { text = "", color = nil }
        function label:SetText(text)
            self.text = text or ""
        end
        function label:SetTextColor(r, g, b, a)
            self.color = { r = r, g = g, b = b, a = a }
        end
        function label:SetJustifyH() end
        function label:SetJustifyV() end
        function label:SetWordWrap() end
        function label:SetPoint() end
        function label:GetStringWidth()
            return #self.text * 6
        end
        return label
    end
    return frame
end

describe("TabbedCard", function()
    local ns, TabbedCard, Colors, savedCreateFrame

    before_each(function()
        savedCreateFrame = CreateFrame
        CreateFrame = function(kind, _, parent)
            return NewFrame(kind, parent)
        end

        ns = { ADDON_NAME = Loader.ADDON_NAME }
        assert(loadfile("ui/Assets.lua"))(Loader.ADDON_NAME, ns)
        assert(loadfile("ui/Theme.lua"))(Loader.ADDON_NAME, ns)
        assert(loadfile("ui/Layout.lua"))(Loader.ADDON_NAME, ns)
        ns.Widgets = {
            EnsureFonts = function() end,
            UnpackColor = function(c)
                return c.r, c.g, c.b, c.a
            end,
            CreateLabel = function(parent, _, text)
                local label = parent:CreateFontString()
                label:SetText(text)
                return label
            end,
        }
        assert(loadfile("ui/TabbedCard.lua"))(Loader.ADDON_NAME, ns)
        TabbedCard = ns.TabbedCard
        Colors = ns.Theme.Colors
    end)

    after_each(function()
        CreateFrame = savedCreateFrame
    end)

    it("switches panes, updates height from fixed values or getters, and fires callbacks", function()
        local selectedLog = {}
        local heightLog = {}
        local dynamicHeight = 180

        local parent = NewFrame("Frame")
        local card = TabbedCard.Create(parent, {
            title = "Card",
            tabs = {
                { value = "rules", text = "Rules" },
                { value = "bar", text = "Bar", hasDot = true },
            },
            onTabSelected = function(value)
                selectedLog[#selectedLog + 1] = value
            end,
            onHeightChanged = function(total)
                heightLog[#heightLog + 1] = total
            end,
        })

        card:SetPaneHeight("rules", 100)
        card:SetPaneHeight("bar", function()
            return dynamicHeight
        end)

        local rulesHeight = card:GetHeight()
        assert.equals("rules", card:GetSelectedTab())
        assert.is_true(card:GetPane("rules"):IsShown())
        assert.is_false(card:GetPane("bar"):IsShown())

        card:SetSelectedTab("bar")
        assert.equals("bar", card:GetSelectedTab())
        assert.is_false(card:GetPane("rules"):IsShown())
        assert.is_true(card:GetPane("bar"):IsShown())
        assert.equals(rulesHeight + 80, card:GetHeight())
        assert.same({ "bar" }, selectedLog)

        dynamicHeight = 220
        card:RefreshHeight()
        assert.equals(rulesHeight + 120, card:GetHeight())
        assert.equals(rulesHeight + 120, heightLog[#heightLog])
    end)

    it("toggles circular status indicator dots between accent teal and hint grey", function()
        local parent = NewFrame("Frame")
        local card = TabbedCard.Create(parent, {
            tabs = {
                { value = "rules", text = "Rules" },
                { value = "bar", text = "Bar", hasDot = true },
            },
        })

        local barButton
        for _, child in ipairs(card.tabBar.children) do
            if child.value == "bar" then
                barButton = child
                break
            end
        end
        assert.is_true(barButton ~= nil and barButton.dot ~= nil)
        assert.equals(Colors.Text.HINT.r, barButton.dot.color.r)

        card:SetTabDotActive("bar", true)
        assert.equals(Colors.Accent.MENU.r, barButton.dot.color.r)
        assert.equals(Colors.Accent.MENU.g, barButton.dot.color.g)

        card:SetTabDotActive("bar", false)
        assert.equals(Colors.Text.HINT.r, barButton.dot.color.r)

        -- Non-dot tabs ignore SetTabDotActive safely.
        card:SetTabDotActive("rules", true)
    end)

    it("pins sticky header at viewport top on scroll and cleans up on Destroy without leaking hooks", function()
        local host = NewFrame("Frame")
        local scroll = NewFrame("ScrollFrame", host)
        local scrollY = 0
        function scroll:GetVerticalScroll()
            return scrollY
        end

        local pageShown = true
        local card = TabbedCard.Create(host, {
            headerContentHeight = 36,
            tabs = {
                { value = "rules", text = "Rules" },
                { value = "bar", text = "Bar", hasDot = true },
            },
            sticky = {
                scroll = scroll,
                getOffset = function()
                    return 120
                end,
                getInset = function()
                    return 4
                end,
                isShown = function()
                    return pageShown
                end,
                getAlpha = function()
                    return 0.5
                end,
            },
        })

        local clip = card.tabBar:GetParent():GetParent()
        local header = card.tabBar:GetParent()

        -- Unpinned: scrollY (40) < offset (120) -> y = -80.
        scrollY = 40
        scroll:Fire("OnVerticalScroll")
        assert.is_true(header:IsShown())
        assert.is_true(clip:IsShown())
        assert.equals(4, header.points[1][4])
        assert.equals(-80, header.points[1][5])
        assert.equals(0.5, header:GetAlpha())

        -- Pinned: scrollY (200) >= offset (120) -> y = 0.
        scrollY = 200
        scroll:Fire("OnVerticalScroll")
        assert.equals(0, header.points[1][5])

        -- Hidden when page is not shown.
        pageShown = false
        card:SyncStickyHeader()
        assert.is_false(header:IsShown())
        assert.is_false(clip:IsShown())

        -- Destroy detaches header and a second card reuses the same scroll hooks without adding more.
        pageShown = true
        card:Destroy()
        assert.is_nil(header:GetParent())
        local hookCount = #scroll.hooks.OnVerticalScroll

        local card2 = TabbedCard.Create(host, {
            tabs = { { value = "a", text = "A" } },
            sticky = {
                scroll = scroll,
                getOffset = function()
                    return 0
                end,
                isShown = function()
                    return true
                end,
            },
        })
        assert.equals(hookCount, #scroll.hooks.OnVerticalScroll)
        card2:Destroy()
    end)
end)
