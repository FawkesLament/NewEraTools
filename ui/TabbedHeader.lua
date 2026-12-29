-- Single-row 3-segment header bar: title, vertical divider + underline tab bar, and optional right toggle/action.
local _, ns = ...
local Theme = ns.Theme
local UnderlineTabBar = ns.UnderlineTabBar
local Widgets = ns.Widgets

local Colors = Theme.Colors
local Fonts = Theme.Fonts
local Sizes = Theme.Sizes
local Spacing = Theme.Spacing

local VERTICAL_DIVIDER_WIDTH = Sizes.BORDER
local VERTICAL_DIVIDER_HEIGHT = 16
local DEFAULT_DIVIDER_GAP = Spacing.LARGE
local DEFAULT_MIN_RIGHT_GAP = 20

local TabbedHeader = {}
ns.TabbedHeader = TabbedHeader

---@class TabbedHeaderOptions
---@field title string  Left-aligned header title.
---@field tabs UnderlineTabItem[]  Tab definitions shown in the center segment.
---@field selectedTab any|nil  Initially selected tab value.
---@field onTabSelected fun(value: any)|nil  Invoked when a tab is clicked.
---@field height number|nil  Header row height (defaults to Theme.Sizes.TABBED_HEADER_HEIGHT = 40).
---@field titleFont string|nil  Font object name for the title (defaults to Theme.Fonts.TITLE).
---@field enabled boolean|nil  Initial toggle state when `onEnabledChanged` is set (defaults to true).
---@field onEnabledChanged fun(enabled: boolean)|nil  When set, mounts a right-aligned On/Off toggle switch.
---@field dividerGap number|nil  Horizontal gap on each side of the vertical divider (defaults to 12).
---@field minRightGap number|nil  Minimum safety gap between the tab bar and the right control (defaults to 20).
---@field tabPaddingX number|nil  Horizontal padding per tab side (passed to UnderlineTabBar).
---@field tabGap number|nil  Horizontal gap between tabs (passed to UnderlineTabBar).

---@class TabbedHeader: Frame
---@field titleLabel FontString
---@field verticalDivider Texture
---@field bottomDivider Texture
---@field tabSlot Frame
---@field tabBar UnderlineTabBar
---@field toggle ToggleSwitch|nil
---@field SetSelectedTab fun(self: TabbedHeader, value: any)
---@field GetSelectedTab fun(self: TabbedHeader): any
---@field SetOnTabSelected fun(self: TabbedHeader, callback: fun(value: any)|nil)
---@field SetTabs fun(self: TabbedHeader, items: UnderlineTabItem[])
---@field SetEnabled fun(self: TabbedHeader, enabled: boolean)
---@field IsEnabled fun(self: TabbedHeader): boolean
---@field SetHeaderAction fun(self: TabbedHeader, frame: Frame)

---@param texture Texture
local function SnapHairline(texture)
    if texture.SetSnapToPixelGrid then
        texture:SetSnapToPixelGrid(true)
        texture:SetTexelSnappingBias(0)
    end
end

---Creates a compact single-row header with title (left), underline tabs (middle), and optional toggle/action (right).
---@param parent Frame
---@param options TabbedHeaderOptions
---@return TabbedHeader
function TabbedHeader.Create(parent, options)
    assert(type(options) == "table" and type(options.title) == "string", "TabbedHeader.Create requires a title")
    assert(type(options.tabs) == "table" and #options.tabs > 0, "TabbedHeader.Create requires a non-empty tabs list")

    local height = options.height or Sizes.TABBED_HEADER_HEIGHT
    local dividerGap = options.dividerGap or DEFAULT_DIVIDER_GAP
    local minRightGap = options.minRightGap or DEFAULT_MIN_RIGHT_GAP
    local titleFont = options.titleFont or Fonts.TITLE

    local header = CreateFrame("Frame", nil, parent) --[[@as TabbedHeader]]
    header:SetHeight(height)

    -- 1px full-width bottom divider on ARTWORK; tab underlines draw on OVERLAY above it.
    local bottomDivider = header:CreateTexture(nil, "ARTWORK")
    bottomDivider:SetHeight(Sizes.BORDER)
    bottomDivider:SetPoint("BOTTOMLEFT", header, "BOTTOMLEFT", 0, 0)
    bottomDivider:SetPoint("BOTTOMRIGHT", header, "BOTTOMRIGHT", 0, 0)
    bottomDivider:SetColorTexture(Widgets.UnpackColor(Colors.Border.HAIRLINE))
    SnapHairline(bottomDivider)
    header.bottomDivider = bottomDivider

    -- Left segment: vertically centered module title.
    local title = Widgets.CreateLabel(header, titleFont, options.title)
    title:SetJustifyH("LEFT")
    title:SetWordWrap(false)
    title:SetPoint("LEFT", header, "LEFT", 0, 0)
    header.titleLabel = title

    -- Subtle vertical separator between title and tabs.
    local verticalDivider = header:CreateTexture(nil, "ARTWORK")
    verticalDivider:SetSize(VERTICAL_DIVIDER_WIDTH, VERTICAL_DIVIDER_HEIGHT)
    verticalDivider:SetPoint("LEFT", title, "RIGHT", dividerGap, 0)
    verticalDivider:SetColorTexture(Widgets.UnpackColor(Colors.Border.SEPARATOR))
    SnapHairline(verticalDivider)
    header.verticalDivider = verticalDivider

    -- Right segment: optional On/Off toggle switch, vertically centered.
    local enabled = options.enabled ~= false
    local toggle
    local headerAction

    if options.onEnabledChanged then
        toggle = Widgets.CreateToggleSwitch(header, function(value)
            header:SetEnabled(value)
        end)
        toggle:SetPoint("RIGHT", header, "RIGHT", 0, 0)
        toggle:SetChecked(enabled)
        header.toggle = toggle
    end

    -- Middle segment: bounded tab slot that enforces `minRightGap` before the right control.
    local tabSlot = CreateFrame("Frame", nil, header)
    if tabSlot.SetClipsChildren then
        tabSlot:SetClipsChildren(true)
    end
    header.tabSlot = tabSlot

    local function AnchorTabSlot()
        tabSlot:ClearAllPoints()
        tabSlot:SetPoint("TOP", header, "TOP", 0, 0)
        tabSlot:SetPoint("BOTTOM", header, "BOTTOM", 0, 0)
        tabSlot:SetPoint("LEFT", verticalDivider, "RIGHT", dividerGap, 0)
        if headerAction then
            tabSlot:SetPoint("RIGHT", headerAction, "LEFT", -minRightGap, 0)
        elseif toggle then
            tabSlot:SetPoint("RIGHT", toggle, "LEFT", -minRightGap, 0)
        else
            tabSlot:SetPoint("RIGHT", header, "RIGHT", 0, 0)
        end
    end
    AnchorTabSlot()

    local tabBar = UnderlineTabBar.Create(tabSlot, options.tabs, options.onTabSelected, {
        height = height,
        paddingX = options.tabPaddingX,
        gap = options.tabGap,
        selected = options.selectedTab,
    })
    tabBar:SetPoint("TOPLEFT", tabSlot, "TOPLEFT", 0, 0)
    tabBar:SetPoint("BOTTOMLEFT", tabSlot, "BOTTOMLEFT", 0, 0)
    header.tabBar = tabBar

    function header:SetSelectedTab(value)
        tabBar:SetSelected(value)
    end

    function header:GetSelectedTab()
        return tabBar:GetSelected()
    end

    function header:SetOnTabSelected(callback)
        tabBar:SetOnSelect(callback)
    end

    function header:SetTabs(items)
        tabBar:SetItems(items)
    end

    function header:IsEnabled()
        return enabled
    end

    function header:SetEnabled(value)
        value = value == true
        if enabled == value then
            return
        end
        enabled = value
        if toggle then
            toggle:SetChecked(enabled)
        end
        if options.onEnabledChanged then
            options.onEnabledChanged(enabled)
        end
    end

    ---Places a compact control to the left of the toggle (or at the header's right if there is no toggle),
    ---preserving `minRightGap` between the tab bar and the right-side controls.
    ---@param frame Frame
    function header:SetHeaderAction(frame)
        assert(
            type(frame) == "table" and type(frame.SetPoint) == "function",
            "TabbedHeader header action must be a frame"
        )
        frame:SetParent(header)
        frame:ClearAllPoints()
        if toggle then
            frame:SetPoint("RIGHT", toggle, "LEFT", -Spacing.MEDIUM, 0)
        else
            frame:SetPoint("RIGHT", header, "RIGHT", 0, 0)
        end
        headerAction = frame
        AnchorTabSlot()
    end

    return header
end
