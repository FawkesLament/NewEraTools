-- Borderless horizontal tab bar with a 2px bottom underline indicator for active and hovered tabs.
local _, ns = ...
local Theme = ns.Theme
local Widgets = ns.Widgets

local Colors = Theme.Colors
local Fonts = Theme.Fonts
local Sizes = Theme.Sizes
local Spacing = Theme.Spacing

local DISABLED_ALPHA = 0.4
local INDICATOR_HEIGHT = 2
local DEFAULT_PADDING_X = Spacing.LARGE

local UnderlineTabBar = {}
ns.UnderlineTabBar = UnderlineTabBar

---@class UnderlineTabItem
---@field value any
---@field text string
---@field tooltip string|nil
---@field disabled boolean|nil

---@class UnderlineTabBarOptions
---@field height number|nil  Height of the tab bar (defaults to Theme.Sizes.TABBED_HEADER_HEIGHT).
---@field paddingX number|nil  Horizontal padding on each side of a tab's label (defaults to 12).
---@field gap number|nil  Horizontal spacing between adjacent tabs (defaults to 0).
---@field font string|nil  Font object name from Theme.Fonts (defaults to SUBTITLE).
---@field selected any|nil  Initially selected tab value.

---@class UnderlineTabBar: Frame
---@field tabs Button[]
---@field SetSelected fun(self: UnderlineTabBar, value: any)
---@field GetSelected fun(self: UnderlineTabBar): any
---@field SetOnSelect fun(self: UnderlineTabBar, callback: fun(value: any)|nil)
---@field SetItems fun(self: UnderlineTabBar, items: UnderlineTabItem[])
---@field SetTabEnabled fun(self: UnderlineTabBar, value: any, enabled: boolean)
---@field SetEnabled fun(self: UnderlineTabBar, enabled: boolean)
---@field IsEnabled fun(self: UnderlineTabBar): boolean
---@field GetContentWidth fun(self: UnderlineTabBar): number

---@param texture Texture
local function SnapHairline(texture)
    if texture.SetSnapToPixelGrid then
        texture:SetSnapToPixelGrid(true)
        texture:SetTexelSnappingBias(0)
    end
end

---Creates a borderless underline tab bar. Controlled pattern: clicking an enabled tab invokes
---`onSelect(value)`, and the caller updates selection via `SetSelected(value)`.
---@param parent Frame
---@param items UnderlineTabItem[]
---@param onSelect fun(value: any)|nil
---@param options UnderlineTabBarOptions|nil
---@return UnderlineTabBar
function UnderlineTabBar.Create(parent, items, onSelect, options)
    assert(type(items) == "table" and #items > 0, "UnderlineTabBar.Create requires a non-empty items list")
    options = options or {}

    local height = options.height or Sizes.TABBED_HEADER_HEIGHT
    local paddingX = options.paddingX or DEFAULT_PADDING_X
    local gap = options.gap or 0
    local font = options.font or Fonts.SUBTITLE

    local bar = CreateFrame("Frame", nil, parent) --[[@as UnderlineTabBar]]
    bar:SetHeight(height)

    ---@type Button[]
    local tabs = {}
    bar.tabs = tabs

    local selectedValue = options.selected
    local onSelectCallback = onSelect
    local barEnabled = true
    local contentWidth = 0

    local function ApplyTabVisual(tab)
        local isEnabled = barEnabled and tab.tabEnabled ~= false
        local isSelected = selectedValue ~= nil and tab.value == selectedValue

        if not isEnabled then
            tab.label:SetTextColor(Widgets.UnpackColor(Colors.Text.HINT))
            tab.hoverBg:Hide()
            if isSelected then
                tab.indicator:SetColorTexture(Widgets.UnpackColor(Colors.Accent.MENU_GOLD))
                tab.indicator:Show()
            else
                tab.indicator:Hide()
            end
            tab:SetAlpha(DISABLED_ALPHA)
            return
        end

        tab:SetAlpha(1)
        if isSelected then
            tab.label:SetTextColor(Widgets.UnpackColor(Colors.Text.TAB_ACTIVE))
            tab.hoverBg:Hide()
            tab.indicator:SetColorTexture(Widgets.UnpackColor(Colors.Accent.MENU_GOLD))
            tab.indicator:Show()
        elseif tab.hovered then
            tab.label:SetTextColor(Widgets.UnpackColor(Colors.Text.TAB_HOVER))
            tab.hoverBg:Show()
            tab.indicator:SetColorTexture(Widgets.UnpackColor(Colors.Border.TAB_HOVER))
            tab.indicator:Show()
        else
            tab.label:SetTextColor(Widgets.UnpackColor(Colors.Text.TAB_NORMAL))
            tab.hoverBg:Hide()
            tab.indicator:Hide()
        end
    end

    local function ApplyTabInteractive(tab)
        local isEnabled = barEnabled and tab.tabEnabled ~= false
        if isEnabled then
            tab:Enable()
        else
            tab:Disable()
            tab.hovered = false
        end
        ApplyTabVisual(tab)
    end

    local function Relayout()
        local x = 0
        for index, tab in ipairs(tabs) do
            if index > 1 then
                x = x + gap
            end
            local textWidth = tab.label:GetStringWidth() or 0
            local width = math.ceil(textWidth) + 2 * paddingX
            tab:SetWidth(width)
            tab:ClearAllPoints()
            tab:SetPoint("TOPLEFT", bar, "TOPLEFT", x, 0)
            tab:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", x, 0)
            x = x + width
        end
        contentWidth = x
        bar:SetWidth(math.max(contentWidth, 1))
    end

    local function CreateTabButton(item)
        local tab = CreateFrame("Button", nil, bar)
        tab.value = item.value
        tab.tooltip = item.tooltip
        tab.tabEnabled = item.disabled ~= true
        tab.hovered = false

        local hoverBg = tab:CreateTexture(nil, "BACKGROUND")
        hoverBg:SetAllPoints()
        hoverBg:SetColorTexture(Widgets.UnpackColor(Colors.Surface.TAB_HOVER))
        hoverBg:Hide()
        tab.hoverBg = hoverBg

        -- OVERLAY keeps the 2px underline above the parent header's 1px ARTWORK divider.
        local indicator = tab:CreateTexture(nil, "OVERLAY")
        indicator:SetHeight(INDICATOR_HEIGHT)
        indicator:SetPoint("BOTTOMLEFT", tab, "BOTTOMLEFT", 0, 0)
        indicator:SetPoint("BOTTOMRIGHT", tab, "BOTTOMRIGHT", 0, 0)
        SnapHairline(indicator)
        indicator:Hide()
        tab.indicator = indicator

        local label = Widgets.CreateLabel(tab, font, item.text)
        label:SetJustifyH("CENTER")
        label:SetWordWrap(false)
        label:SetPoint("CENTER", tab, "CENTER", 0, 0)
        tab.label = label

        tab:SetScript("OnEnter", function(self)
            self.hovered = true
            ApplyTabVisual(self)
            if self.tooltip then
                GameTooltip:SetOwner(self, "ANCHOR_TOP")
                GameTooltip:SetText(self.tooltip)
                GameTooltip:Show()
            end
        end)
        tab:SetScript("OnLeave", function(self)
            self.hovered = false
            ApplyTabVisual(self)
            if self.tooltip then
                GameTooltip:Hide()
            end
        end)
        tab:SetScript("OnClick", function(self)
            if not barEnabled or self.tabEnabled == false then
                return
            end
            if onSelectCallback then
                onSelectCallback(self.value)
            end
        end)

        ApplyTabInteractive(tab)
        return tab
    end

    for index, item in ipairs(items) do
        tabs[index] = CreateTabButton(item)
    end
    Relayout()

    function bar:SetSelected(value)
        selectedValue = value
        for _, tab in ipairs(tabs) do
            ApplyTabVisual(tab)
        end
    end

    function bar:GetSelected()
        return selectedValue
    end

    function bar:SetOnSelect(callback)
        assert(
            callback == nil or type(callback) == "function",
            "UnderlineTabBar.SetOnSelect requires a function or nil"
        )
        onSelectCallback = callback
    end

    ---Replaces tab values/labels in order; count must match the original.
    ---@param nextItems UnderlineTabItem[]
    function bar:SetItems(nextItems)
        assert(type(nextItems) == "table" and #nextItems == #tabs, "UnderlineTabBar.SetItems count mismatch")
        for index, item in ipairs(nextItems) do
            local tab = tabs[index]
            tab.value = item.value
            tab.label:SetText(item.text)
            tab.tooltip = item.tooltip
            tab.tabEnabled = item.disabled ~= true
            ApplyTabInteractive(tab)
        end
        Relayout()
    end

    ---Locks or unlocks the tab matching `value`. Unknown values are ignored.
    ---@param value any
    ---@param enabled boolean
    function bar:SetTabEnabled(value, enabled)
        for _, tab in ipairs(tabs) do
            if tab.value == value then
                tab.tabEnabled = enabled == true
                ApplyTabInteractive(tab)
                return
            end
        end
    end

    function bar:IsEnabled()
        return barEnabled
    end

    function bar:SetEnabled(enabled)
        barEnabled = enabled == true
        self:SetAlpha(1)
        for _, tab in ipairs(tabs) do
            ApplyTabInteractive(tab)
        end
    end

    function bar:GetContentWidth()
        return contentWidth
    end

    return bar
end
