local _, ns = ...
local L = ns.L
local Assets = ns.Assets
local Theme = ns.Theme
local Combat = ns.Api.Combat
local CollapsiblePanel = ns.CollapsiblePanel
local FeatureSection = ns.FeatureSection
local Layout = ns.Layout
local LayoutEditor = ns.LayoutEditor
local Util = ns.Util
local Slider = ns.Slider
local TabbedHeader = ns.TabbedHeader
local Widgets = ns.Widgets

local Colors = Theme.Colors
local Fonts = Theme.Fonts
local Sizes = Theme.Sizes
local Spacing = Theme.Spacing

local PANEL_WIDTH = 700
local PANEL_HEIGHT = 600
-- Fits logo + title + Edit Layout (with its move icon) + collapse/close without the scale chrome.
local COLLAPSED_PANEL_WIDTH = 320
local HEADER_LOGO = Sizes.HEADER_HEIGHT
-- Fits the widest scale readout ("150%") so the header slider doesn't shift as it changes.
local SLIDER_VALUE_WIDTH = 36
local SIDEBAR_WIDTH = 160
local SIDEBAR_SCROLL_GUTTER = Sizes.SCROLL_BAR_WIDTH + Spacing.SMALL
local NAV_GROUP_HEIGHT = 22
local NAV_GROUP_CHEVRON = 10
local NAV_GROUP_GAP = Spacing.SMALL
local NAV_ACCENT_WIDTH = 2
local NAV_GROUP_LEFT_INSET = Spacing.SMALL
local NAV_GROUP_CHEVRON_GAP = Spacing.TINY
local NAV_GROUP_TEXT_LEFT = NAV_GROUP_LEFT_INSET + NAV_GROUP_CHEVRON + NAV_GROUP_CHEVRON_GAP
-- Title/toggle band, plus gap above the divider so the line sits clearly below the title.
local PAGE_HEADER_HEIGHT = Sizes.CONTROL_ROW_HEIGHT + Spacing.LARGE
-- Compact gap between the title band and an optional full-width description.
local PAGE_HEADER_DESCRIPTION_GAP = Spacing.TINY
local PAGE_HEADER_DESCRIPTION_FALLBACK = Theme.FontStyles[Fonts.SMALL_MUTED].size
-- Matches FeatureSection's disabled content fade.
local PAGE_DISABLED_ALPHA = 0.4
local SCALE_MIN = 0.7
local SCALE_MAX = 1.5
local SCALE_STEP = 0.05

---@class PanelGroup
---@field id string  Stable SavedVariables key for UI state (e.g. collapsed groups).
---@field order integer  Position in the sidebar; unique per group.
---@field title string
---@field defaultCollapsed boolean|nil  Whether the group starts collapsed when unset in SavedVariables. Defaults to false.

---@class PanelSectionDef
---@field title string  Shown in the sidebar. Also used as the page header unless `headerTitle` is set.
---@field headerTitle string|nil  Page header title when it should name the sub-feature instead of `title`.
---@field group PanelGroup  The sidebar lists the section under this group's title.
---@field build fun(container: Frame): number|nil  Fills the container and returns its content height. Runs once, the first time the page is on screen.
---@field enabled boolean|nil  Initial On/Off when `onEnabledChanged` is set. Defaults to true.
---@field onEnabledChanged fun(enabled: boolean)|nil  When set, the page header shows an On/Off toggle and gates the body.
---@field subtitle string|nil  Persistent L4 description under the page title. Empty or nil adds no extra height.
---@field tooltip string|nil  Alias of `subtitle` for older registrations.
---@field tabs UnderlineTabItem[]|nil  When set, uses a single-row TabbedHeader (title | underline tabs | toggle).
---@field initialTab any|nil  Initial selected tab value when `tabs` is set.
---@field onTabChanged fun(value: any)|nil  Invoked when a header tab is clicked.

local MainPanel = ns.Modules.New("MainPanel", {
    defaults = {
        scale = 1,
        ---@type FloatingWindowPosition
        layoutInspectorPosition = { point = "CENTER", relativePoint = "CENTER", x = 260, y = 40 },
    },
})
ns.MainPanel = MainPanel

local sectionDefs = {}
local panel
---@type table<string, boolean>|nil
local savedCollapsedGroups

---@return table<string, boolean>
local function GetCollapsedGroups()
    if not savedCollapsedGroups then
        savedCollapsedGroups = {}
    end
    return savedCollapsedGroups
end

---Binds sidebar UI state to account-wide `saved.ui.collapsedGroups`, separate from module settings.
---@param saved table|nil
local function BindUiState(saved)
    if type(saved) ~= "table" then
        savedCollapsedGroups = {}
        return
    end
    if type(saved.ui) ~= "table" then
        saved.ui = {}
    end
    if type(saved.ui.collapsedGroups) ~= "table" then
        saved.ui.collapsedGroups = {}
    end
    savedCollapsedGroups = saved.ui.collapsedGroups
end

ns.Modules.BeforeInit(BindUiState)

---@type fun(scale: number)[]
local scaleListeners = {}

---Snapped main-panel UI scale (same range as the header slider).
---@return number
function MainPanel.GetScale()
    local scale = MainPanel.db and MainPanel.db.scale or 1
    return Util.Snap(scale, SCALE_MIN, SCALE_MAX, SCALE_STEP)
end

---Subscribes to scale changes from the header slider. Returns an unsubscribe function.
---@param callback fun(scale: number)
---@return fun()
function MainPanel.OnScaleChanged(callback)
    assert(type(callback) == "function", "MainPanel.OnScaleChanged requires a callback")
    table.insert(scaleListeners, callback)
    local removed = false
    return function()
        if removed then
            return
        end
        removed = true
        for index, candidate in ipairs(scaleListeners) do
            if candidate == callback then
                table.remove(scaleListeners, index)
                return
            end
        end
    end
end

local function NotifyScaleChanged(scale)
    local snapshot = {}
    for i = 1, #scaleListeners do
        snapshot[i] = scaleListeners[i]
    end
    for i = 1, #snapshot do
        snapshot[i](scale)
    end
end

local function ApplyGroupHeaderVisual(header)
    local color = header.hovered and Colors.Text.ACCENT_MUTED_HOVER or Colors.Text.ACCENT_MUTED
    local r, g, b = Widgets.UnpackColor(color)
    header.label:SetTextColor(r, g, b)
    header.chevron:SetAtlas(header.collapsed and Assets.Icons.CHEVRON_RIGHT or Assets.Icons.CHEVRON_DOWN)
    header.chevron:SetVertexColor(r, g, b)
end

local function CreateGroupHeader(sidebar, group, onClick)
    local header = CreateFrame("Button", nil, sidebar)
    Widgets.AddHoverHighlight(header)

    local chevron = header:CreateTexture(nil, "ARTWORK")
    chevron:SetSize(NAV_GROUP_CHEVRON, NAV_GROUP_CHEVRON)
    chevron:SetPoint("LEFT", NAV_GROUP_LEFT_INSET, 0)
    header.chevron = chevron

    local label = Widgets.CreateLabel(header, Fonts.SMALL_MUTED, group.title)
    label:SetPoint("LEFT", NAV_GROUP_TEXT_LEFT, 0)
    label:SetPoint("RIGHT", -Spacing.MEDIUM, 0)
    label:SetJustifyH("LEFT")
    label:SetWordWrap(false)
    header.label = label

    header.collapsed = false
    header.hovered = false
    header:SetScript("OnEnter", function()
        header.hovered = true
        ApplyGroupHeaderVisual(header)
    end)
    header:SetScript("OnLeave", function()
        header.hovered = false
        ApplyGroupHeaderVisual(header)
    end)
    header:SetScript("OnClick", onClick)
    ApplyGroupHeaderVisual(header)

    return header
end

local function CreateNavButton(sidebar, def)
    local button = CreateFrame("Button", nil, sidebar)
    Widgets.AddHoverHighlight(button)

    local selected = button:CreateTexture(nil, "BACKGROUND")
    selected:SetAllPoints()
    selected:SetColorTexture(Widgets.UnpackColor(Colors.Surface.RAISED))
    button.selected = selected

    local accent = button:CreateTexture(nil, "ARTWORK")
    accent:SetPoint("TOPLEFT")
    accent:SetPoint("BOTTOMLEFT")
    accent:SetWidth(NAV_ACCENT_WIDTH)
    accent:SetColorTexture(Widgets.UnpackColor(Colors.Accent.MENU_GOLD))
    button.accent = accent

    local label = Widgets.CreateLabel(button, Fonts.SUBTITLE, def.title)
    label:SetTextColor(Widgets.UnpackColor(Colors.Text.NAV))
    label:SetPoint("LEFT", NAV_GROUP_TEXT_LEFT, 0)
    label:SetPoint("RIGHT", -Spacing.MEDIUM, 0)
    label:SetJustifyH("LEFT")
    label:SetWordWrap(false)
    button.label = label

    return button
end

local function SetNavSelected(button, isSelected)
    button.selected:SetShown(isSelected)
    button.accent:SetShown(isSelected)
    button.label:SetTextColor(
        Widgets.UnpackColor(isSelected and Colors.Text.PRIMARY or Colors.Text.NAV)
    )
end

---@param text any
---@return boolean
local function HasPageDescription(text)
    return type(text) == "string" and text ~= ""
end

---Pins the shared scroll frame under the frozen page header. Header height can grow when a
---description is present, so this must follow the active section rather than a constant offset.
---@param frame Frame
---@param section Frame|nil
local function AnchorScrollFrame(frame, section)
    local scrollFrame = frame.scrollFrame
    scrollFrame:ClearAllPoints()
    if section then
        scrollFrame:SetPoint("TOPLEFT", section, "BOTTOMLEFT")
    else
        scrollFrame:SetPoint("TOPLEFT", 0, -PAGE_HEADER_HEIGHT)
    end
    scrollFrame:SetPoint("BOTTOMRIGHT")
end

---Places L4 text under the page title and grows the frozen header to fit. Used by `subtitle`
---and by live labels such as `BossPanelHeader`.
---@param header Frame
---@param description FontString
function MainPanel.MountPageDescription(header, description)
    assert(type(header) == "table" and type(header.SetHeight) == "function", "MountPageDescription requires a header")
    assert(
        type(description) == "table" and type(description.SetText) == "function",
        "MountPageDescription requires a FontString"
    )
    local section = header.GetParent and header:GetParent()
    description:SetJustifyH("LEFT")
    description:SetJustifyV("TOP")
    description:SetWordWrap(true)
    description:ClearAllPoints()
    description:SetPoint("TOPLEFT", header, "TOPLEFT", 0, -(Sizes.CONTROL_ROW_HEIGHT + PAGE_HEADER_DESCRIPTION_GAP))
    description:SetPoint("TOPRIGHT", header, "TOPRIGHT")

    local appliedHeight = PAGE_HEADER_HEIGHT
    local function SyncPageHeaderHeight()
        local width = header:GetWidth()
        if type(width) == "number" and width > 0 then
            description:SetWidth(width)
        end
        local descHeight = description:GetStringHeight()
        if type(descHeight) ~= "number" or descHeight <= 0 then
            descHeight = PAGE_HEADER_DESCRIPTION_FALLBACK
        end
        description:SetHeight(descHeight)
        local height = Sizes.CONTROL_ROW_HEIGHT + PAGE_HEADER_DESCRIPTION_GAP + descHeight + Spacing.LARGE
        if appliedHeight == height then
            return
        end
        appliedHeight = height
        header:SetHeight(height)
        if section and section.SetHeight then
            section:SetHeight(height)
        end
    end

    header:HookScript("OnSizeChanged", SyncPageHeaderHeight)
    if section and section.HookScript then
        section:HookScript("OnShow", SyncPageHeaderHeight)
    end
    SyncPageHeaderHeight()
end

local function CreateSection(frame, def)
    -- Title row lives on the page host, not the scroll child, so it stays put while the body moves.
    local section = CreateFrame("Frame", nil, frame.pageHost)
    section:SetPoint("TOPLEFT")
    section:SetPoint("TOPRIGHT")
    section:Hide()

    local body = CreateFrame("Frame", nil, frame.content)
    body:SetPoint("TOPLEFT")
    body:SetPoint("TOPRIGHT")
    body:SetHeight(1)
    body:Hide()
    section.body = body
    section.bodyHeight = 0

    local headerAction
    local enabled = def.enabled ~= false

    local function SetHeaderActionEnabled(isEnabled)
        if not headerAction then
            return
        end
        if headerAction.SetEnabled then
            headerAction:SetEnabled(isEnabled)
        elseif isEnabled then
            headerAction:Enable()
        else
            headerAction:Disable()
        end
    end

    local function ApplyContentInteractive()
        if not def.onEnabledChanged then
            return
        end
        body:SetAlpha(enabled and 1 or PAGE_DISABLED_ALPHA)
        FeatureSection.SetSubtreeInteractive(body, enabled)
        SetHeaderActionEnabled(enabled)
    end

    if type(def.tabs) == "table" and #def.tabs > 0 then
        local header = TabbedHeader.Create(section, {
            title = def.headerTitle or def.title,
            tabs = def.tabs,
            selectedTab = def.initialTab,
            onTabSelected = def.onTabChanged,
            enabled = enabled,
            onEnabledChanged = def.onEnabledChanged and function(value)
                enabled = value == true
                ApplyContentInteractive()
                def.onEnabledChanged(enabled)
            end or nil,
        })
        header:SetPoint("TOPLEFT")
        header:SetPoint("TOPRIGHT")
        section:SetHeight(header:GetHeight())

        body.header = header
        body.titleLabel = header.titleLabel
        body.tabBar = header.tabBar

        function body:SetHeaderAction(actionFrame)
            header:SetHeaderAction(actionFrame)
            headerAction = actionFrame
            if def.onEnabledChanged then
                ApplyContentInteractive()
            else
                SetHeaderActionEnabled(true)
            end
        end

        if def.onEnabledChanged then
            function body:RefreshContentInteractive()
                ApplyContentInteractive()
            end

            ApplyContentInteractive()
        end

        return section
    end

    section:SetHeight(PAGE_HEADER_HEIGHT)

    local header = CreateFrame("Frame", nil, section)
    header:SetPoint("TOPLEFT")
    header:SetPoint("TOPRIGHT")
    header:SetHeight(PAGE_HEADER_HEIGHT)

    -- Keep title and toggle in the top control band; Spacing.LARGE below is the gap to the line.
    local titleBandCenterY = -Sizes.CONTROL_ROW_HEIGHT / 2

    local title = Widgets.CreateLabel(header, Fonts.TITLE, def.headerTitle or def.title)
    title:SetJustifyH("LEFT")
    title:SetPoint("LEFT", header, "TOPLEFT", 0, titleBandCenterY)
    title:SetWordWrap(false)

    local subtitle = def.subtitle or def.tooltip
    if HasPageDescription(subtitle) then
        local description = Widgets.CreateLabel(header, Fonts.SMALL_MUTED, subtitle)
        MainPanel.MountPageDescription(header, description)
    end

    local divider = header:CreateTexture(nil, "ARTWORK")
    divider:SetHeight(1)
    divider:SetPoint("BOTTOMLEFT")
    divider:SetPoint("BOTTOMRIGHT")
    divider:SetColorTexture(Widgets.UnpackColor(Colors.Border.HAIRLINE))

    -- Callers may add a compact readout on this row. The title stays left; a toggle, if any, stays right.
    body.header = header
    body.titleLabel = title

    local toggle

    ---Places `frame` immediately left of the On/Off toggle, or at the header's right when there is no toggle.
    ---One action at a time; a later call replaces the anchor. Disabled with the page body; the toggle stays available.
    ---@param actionFrame Frame
    function body:SetHeaderAction(actionFrame)
        assert(
            type(actionFrame) == "table" and type(actionFrame.SetPoint) == "function",
            "MainPanel header action must be a frame"
        )
        actionFrame:SetParent(header)
        actionFrame:ClearAllPoints()
        if toggle then
            actionFrame:SetPoint("RIGHT", toggle, "LEFT", -Spacing.MEDIUM, 0)
        else
            actionFrame:SetPoint("RIGHT", header, "TOPRIGHT", 0, titleBandCenterY)
        end
        headerAction = actionFrame
        if def.onEnabledChanged then
            ApplyContentInteractive()
        else
            SetHeaderActionEnabled(true)
        end
    end

    if def.onEnabledChanged then
        -- Declare before CreateToggleSwitch so the click closure captures the local
        -- (Lua 5.1: a local is not in scope on the RHS of its own declaration).
        toggle = Widgets.CreateToggleSwitch(header, function(value)
            value = value == true
            if enabled == value then
                ApplyContentInteractive()
                return
            end
            enabled = value
            toggle:SetChecked(enabled)
            ApplyContentInteractive()
            def.onEnabledChanged(enabled)
        end)
        toggle:SetPoint("RIGHT", header, "TOPRIGHT", 0, titleBandCenterY)
        toggle:SetChecked(enabled)

        function body:RefreshContentInteractive()
            ApplyContentInteractive()
        end

        ApplyContentInteractive()
    end

    return section
end

local function UpdateNavSelection(frame)
    for _, section in ipairs(frame.sections) do
        SetNavSelected(section.navButton, section == frame.activeSection)
    end
end

---Keeps a ScrollFrame's child as tall as its content and clamps the offset if the range shrank.
local function SyncScrollChildHeight(scrollFrame, content, height)
    content:SetHeight(math.max(height, 1))
    if not scrollFrame then
        return
    end
    if scrollFrame.UpdateScrollChildRect then
        scrollFrame:UpdateScrollChildRect()
    end
    local range = scrollFrame.GetVerticalScrollRange and scrollFrame:GetVerticalScrollRange() or 0
    local current = scrollFrame.GetVerticalScroll and scrollFrame:GetVerticalScroll() or 0
    if current > range then
        scrollFrame:SetVerticalScroll(range)
    end
end

local function SyncActivePageHeight(frame)
    local section = frame.activeSection
    local height = 1
    if section then
        height = math.max(section.bodyHeight, 1)
    end
    SyncScrollChildHeight(frame.scrollFrame, frame.content, height)
end

local function SyncNavScroll(frame)
    local stack = frame.navStack
    local content = frame.navContent
    if not stack or not content then
        return
    end
    SyncScrollChildHeight(frame.navScrollFrame, content, stack:GetHeight() or 1)
end

---Nav buttons eat the wheel; send it to the sidebar list instead of the page body.
local function ForwardMouseWheel(widget, scrollFrame)
    widget:EnableMouseWheel(true)
    widget:SetScript("OnMouseWheel", function(_, delta)
        local onMouseWheel = scrollFrame:GetScript("OnMouseWheel")
        if onMouseWheel then
            onMouseWheel(scrollFrame, delta)
        end
    end)
end

local function SetSectionBodyHeight(frame, section, height)
    section.bodyHeight = math.max(height, 0)
    section.body:SetHeight(math.max(height, 1))
    if section == frame.activeSection then
        SyncActivePageHeight(frame)
    end
end

-- Frames created under a hidden page can keep an unresolved 0x0 rect, and the scroll child starts
-- at 1x1 until the scroll frame is sized. `build` waits until the page is visible and the scroll
-- frame has a positive width; Layout.OnWidth retries when that width arrives.
--
-- `built` is set before `SetWidth`. After the window has been dragged, GetWidth can carry
-- sub-pixel noise, so SetWidth synchronously fires the scroll frame's OnSizeChanged and
-- re-enters this function. A second `build` leaves a second widget tree in the same body;
-- later relayout only updates one of them, so sections overlap.
local function EnsureSectionBuilt(frame, section)
    if not section or section.built or not section:IsVisible() then
        return
    end
    local scrollFrame = frame.scrollFrame
    local width = scrollFrame and scrollFrame:GetWidth() or 0
    if type(width) ~= "number" or width <= 0 then
        return
    end
    section.built = true
    frame.content:SetWidth(width)
    local body = section.body
    local height = section.def.build and section.def.build(body)
    if type(height) ~= "number" then
        height = 0
    end
    SetSectionBodyHeight(frame, section, height)
    if body.RefreshContentInteractive then
        body:RefreshContentInteractive()
    end
end

---Shows one feature page and hides the others. Resets scroll so each page starts at the top.
local function SelectSection(frame, section)
    if frame.activeSection == section then
        UpdateNavSelection(frame)
        return
    end

    if frame.activeSection then
        frame.activeSection:Hide()
    end
    frame.activeSection = section
    AnchorScrollFrame(frame, section)
    if section then
        section:Show()
        frame.scrollFrame:SetVerticalScroll(0)
    end
    SyncActivePageHeight(frame)
    UpdateNavSelection(frame)
end

---Precedence: runtime temporary expand > saved boolean preference > group defaultCollapsed.
---@param frame Frame
---@param group PanelGroup
---@return boolean
local function IsGroupCollapsed(frame, group)
    local groupId = group.id
    if frame.tempExpandedGroups[groupId] then
        return false
    end
    local saved = GetCollapsedGroups()[groupId]
    if type(saved) == "boolean" then
        return saved
    end
    return group.defaultCollapsed == true
end

---Temporarily expands `section`'s group without overwriting the saved preference.
---@param frame Frame
---@param section Frame|nil
---@return boolean changed
local function EnsureGroupVisibleForSection(frame, section)
    if not section or not section.group then
        return false
    end
    if not IsGroupCollapsed(frame, section.group) then
        return false
    end
    frame.tempExpandedGroups[section.group.id] = true
    return true
end

local function RebuildNavLayout(frame)
    local stack = frame.navStack
    stack:BeginUpdate()
    stack:Clear()
    for _, group in ipairs(frame.orderedGroups) do
        local header = frame.groupHeaders[group]
        local collapsed = IsGroupCollapsed(frame, group)
        header.collapsed = collapsed
        ApplyGroupHeaderVisual(header)
        stack:Add(header, NAV_GROUP_HEIGHT, NAV_GROUP_GAP)
        for _, section in ipairs(frame.sections) do
            if section.group == group then
                if collapsed then
                    section.navButton:Hide()
                else
                    stack:Add(section.navButton, Sizes.NAV_ROW_HEIGHT, Spacing.TINY)
                end
            end
        end
    end
    stack:EndUpdate()
    SyncNavScroll(frame)
end

local function ToggleGroup(frame, group)
    local groupId = group.id
    local nextCollapsed = not IsGroupCollapsed(frame, group)
    frame.tempExpandedGroups[groupId] = nil
    GetCollapsedGroups()[groupId] = nextCollapsed
    RebuildNavLayout(frame)
end

local function InsertGroupOrdered(orderedGroups, group)
    for index, existing in ipairs(orderedGroups) do
        if group.order < existing.order then
            table.insert(orderedGroups, index, group)
            return
        end
    end
    table.insert(orderedGroups, group)
end

local function CountSectionsThrough(frame, group)
    local sections = 0
    for _, section in ipairs(frame.sections) do
        if section.group.order <= group.order then
            sections = sections + 1
        end
    end
    return sections
end

local function AddSection(frame, def)
    local group = def.group
    if not frame.groupHeaders[group] then
        local header = CreateGroupHeader(frame.navContent, group, function()
            ToggleGroup(frame, group)
        end)
        ForwardMouseWheel(header, frame.navScrollFrame)
        frame.groupHeaders[group] = header
        InsertGroupOrdered(frame.orderedGroups, group)
    end

    local sections = CountSectionsThrough(frame, group)
    local section = CreateSection(frame, def)
    section.group = group
    section.def = def
    section.built = false
    -- Fires on selection, on opening the panel, and on expanding it from collapsed.
    section:HookScript("OnShow", function()
        section.body:Show()
        EnsureSectionBuilt(frame, section)
    end)
    section:HookScript("OnHide", function()
        section.body:Hide()
    end)
    table.insert(frame.sections, sections + 1, section)

    local navButton = CreateNavButton(frame.navContent, def)
    section.navButton = navButton
    ForwardMouseWheel(navButton, frame.navScrollFrame)
    navButton:SetScript("OnClick", function()
        SelectSection(frame, section)
    end)

    -- The page exists before `build`, so it may call SetContentHeight right away.
    local body = section.body
    function body:SetContentHeight(height)
        SetSectionBodyHeight(frame, section, height)
    end

    -- Keep the topmost sidebar entry selected when sections register out of group order.
    if not frame.activeSection or frame.sections[1] == section then
        SelectSection(frame, section)
    else
        UpdateNavSelection(frame)
    end
    RebuildNavLayout(frame)
end

local function CreateDivider(parent)
    local divider = parent:CreateTexture(nil, "BORDER")
    divider:SetColorTexture(Widgets.UnpackColor(Colors.Border.HAIRLINE))
    return divider
end

-- Keeps the panel's center where it is on screen; anchor offsets are in the frame's own scale.
local function ApplyScale(frame, scale)
    local oldScale = frame:GetScale()
    if math.abs(oldScale - scale) >= 0.001 then
        local x, y = frame:GetCenter()
        frame:SetScale(scale)
        if x then
            frame:ClearAllPoints()
            frame:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x * oldScale / scale, y * oldScale / scale)
        end
    end
    NotifyScaleChanged(scale)
end

---Scale slider + label; parented to a chrome frame so the whole group can hide when collapsed.
---Typed entry is off: rescaling moves the control under the cursor, so a textbox is a poor fit.
local function CreateScaleControl(frame, chrome, anchorRight)
    local value = Widgets.CreateLabel(chrome, Fonts.SUBTITLE)
    value:SetWidth(SLIDER_VALUE_WIDTH)
    value:SetJustifyH("RIGHT")
    value:SetPoint("RIGHT", anchorRight, "LEFT", -Spacing.MEDIUM, 0)

    local slider = Slider.Create(chrome, SCALE_MIN, SCALE_MAX, SCALE_STEP, {
        allowMouseWheel = true,
        allowTypedValue = false,
    })
    slider:SetPoint("RIGHT", value, "LEFT", -Spacing.MEDIUM, 0)

    local label = Widgets.CreateLabel(chrome, Fonts.SMALL_MUTED, L.MAIN_PANEL_SCALE)
    label:SetPoint("RIGHT", slider, "LEFT", -Spacing.MEDIUM, 0)

    local function ShowValue(scale)
        value:SetText(string.format("%d%s", math.floor(scale * 100 + 0.5), L.PERCENT_SUFFIX))
    end

    -- Rescaling moves the slider under the cursor, so a drag only applies the scale on release.
    local pressed = false
    slider:SetScript("OnMouseDown", function()
        pressed = true
    end)
    slider:SetScript("OnMouseUp", function()
        pressed = false
        ApplyScale(frame, MainPanel.db.scale)
    end)

    slider:SetValue(MainPanel.db.scale)
    ShowValue(MainPanel.db.scale)
    slider:SetScript("OnValueChanged", function(_, rawValue)
        local scale = Util.Snap(rawValue, SCALE_MIN, SCALE_MAX, SCALE_STEP)
        MainPanel.db.scale = scale
        ShowValue(scale)
        if not pressed then
            ApplyScale(frame, scale)
        end
    end)
end

local function CreateHeader(frame)
    local header = CreateFrame("Frame", nil, frame)
    header:SetPoint("TOPLEFT", Sizes.BORDER, -Sizes.BORDER)
    header:SetPoint("TOPRIGHT", -Sizes.BORDER, -Sizes.BORDER)
    header:SetHeight(Sizes.HEADER_HEIGHT)
    local titleBar = header:CreateTexture(nil, "BACKGROUND")
    titleBar:SetAllPoints()
    titleBar:SetColorTexture(Widgets.UnpackColor(Colors.Surface.TITLE_BAR))

    header:EnableMouse(true)
    header:RegisterForDrag("LeftButton")
    header:SetScript("OnDragStart", function()
        frame:StartMoving()
    end)
    header:SetScript("OnDragStop", function()
        frame:StopMovingOrSizing()
    end)

    local logo = header:CreateTexture(nil, "ARTWORK")
    logo:SetSize(HEADER_LOGO, HEADER_LOGO)
    logo:SetTexture(Assets.LOGO)

    local title = Widgets.CreateLabel(header, Fonts.TITLE, ns.ADDON_NAME)
    local welcome = Widgets.CreateLabel(header, Fonts.SMALL_MUTED, L.MAIN_PANEL_WELCOME)
    Layout.Row(header, { logo, title, welcome }, Spacing.MEDIUM, Spacing.LARGE)

    local closeButton = Widgets.CreateCloseButton(header, function()
        frame:Hide()
    end)
    closeButton:SetPoint("RIGHT", -Spacing.MEDIUM, 0)

    local collapseButton = Widgets.CreateCollapseButton(header, function()
        frame.collapse:Toggle()
    end)
    collapseButton:SetPoint("RIGHT", closeButton, "LEFT", -Spacing.MEDIUM, 0)

    -- Stays visible while collapsed so layout editing stays reachable from the title bar.
    local editLayout = Widgets.CreateLayoutEditButton(header, L.LAYOUT_EDIT, function()
        if Combat.IsInCombat() or Combat.IsLockedDown() then
            Util.Print(L.LAYOUT_EDIT_IN_COMBAT)
            return
        end
        LayoutEditor.BeginGlobal()
    end)
    editLayout:SetPoint("RIGHT", collapseButton, "LEFT", -Spacing.MEDIUM, 0)

    local scaleChrome = CreateFrame("Frame", nil, header)
    scaleChrome:SetPoint("TOPLEFT")
    scaleChrome:SetPoint("BOTTOMRIGHT", editLayout, "BOTTOMLEFT", -Spacing.MEDIUM, 0)
    CreateScaleControl(frame, scaleChrome, editLayout)

    local divider = CreateDivider(header)
    divider:SetHeight(Sizes.BORDER)
    divider:SetPoint("TOPLEFT", header, "BOTTOMLEFT")
    divider:SetPoint("TOPRIGHT", header, "BOTTOMRIGHT")

    header.welcome = welcome
    header.scaleChrome = scaleChrome
    header.collapseButton = collapseButton
    header.divider = divider
    return header
end

local function CreateBody(frame, header)
    local body = CreateFrame("Frame", nil, frame)
    body:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -Sizes.BORDER)
    body:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -Sizes.BORDER, Sizes.BORDER)

    local sidebar = Widgets.CreateSurface(body, Colors.Surface.SIDEBAR)
    sidebar:SetPoint("TOPLEFT")
    sidebar:SetPoint("BOTTOMLEFT")
    sidebar:SetWidth(SIDEBAR_WIDTH)

    -- Scrollbar sits on the list's left so it does not sit against the page divider.
    local navScrollBar = CreateFrame("EventFrame", nil, sidebar, Assets.Templates.SCROLL_BAR)
    navScrollBar:SetPoint("TOPLEFT")
    navScrollBar:SetPoint("BOTTOMLEFT")

    local navScrollFrame = CreateFrame("ScrollFrame", nil, sidebar)
    navScrollFrame:SetPoint("TOPLEFT", SIDEBAR_SCROLL_GUTTER, 0)
    navScrollFrame:SetPoint("BOTTOMRIGHT")
    ScrollUtil.InitScrollFrameWithScrollBar(navScrollFrame, navScrollBar)

    local navContent = CreateFrame("Frame", nil, navScrollFrame)
    navContent:SetSize(1, 1)
    navScrollFrame:SetScrollChild(navContent)

    -- Wheel over empty sidebar chrome still moves the list, not the page.
    sidebar:EnableMouseWheel(true)
    sidebar:SetScript("OnMouseWheel", function(_, delta)
        local onMouseWheel = navScrollFrame:GetScript("OnMouseWheel")
        if onMouseWheel then
            onMouseWheel(navScrollFrame, delta)
        end
    end)

    local sidebarDivider = CreateDivider(sidebar)
    sidebarDivider:SetWidth(Sizes.BORDER)
    sidebarDivider:SetPoint("TOPLEFT", sidebar, "TOPRIGHT")
    sidebarDivider:SetPoint("BOTTOMLEFT", sidebar, "BOTTOMRIGHT")

    local pageHost = CreateFrame("Frame", nil, body)
    pageHost:SetPoint("TOPLEFT", sidebar, "TOPRIGHT", Spacing.XLARGE, -Spacing.LARGE)
    pageHost:SetPoint(
        "BOTTOMRIGHT",
        body,
        "BOTTOMRIGHT",
        -(Spacing.XLARGE + Sizes.SCROLL_BAR_WIDTH + Spacing.SMALL),
        Spacing.LARGE
    )

    local scrollFrame = CreateFrame("ScrollFrame", nil, pageHost)
    scrollFrame:SetPoint("TOPLEFT", 0, -PAGE_HEADER_HEIGHT)
    scrollFrame:SetPoint("BOTTOMRIGHT")

    -- Wheel over the frozen title row still moves the page, same as hovering the body.
    pageHost:EnableMouseWheel(true)
    pageHost:SetScript("OnMouseWheel", function(_, delta)
        local onMouseWheel = scrollFrame:GetScript("OnMouseWheel")
        if onMouseWheel then
            onMouseWheel(scrollFrame, delta)
        end
    end)

    local scrollBar = CreateFrame("EventFrame", nil, body, Assets.Templates.SCROLL_BAR)
    scrollBar:SetPoint("TOPLEFT", scrollFrame, "TOPRIGHT", Spacing.MEDIUM, 0)
    scrollBar:SetPoint("BOTTOMLEFT", scrollFrame, "BOTTOMRIGHT", Spacing.MEDIUM, 0)
    -- Installs its own scroll and range handlers, so ours must be hooked afterwards.
    ScrollUtil.InitScrollFrameWithScrollBar(scrollFrame, scrollBar)

    local content = CreateFrame("Frame", nil, scrollFrame)
    content:SetSize(1, 1)
    scrollFrame:SetScrollChild(content)

    return body, sidebar, scrollFrame, content, pageHost, navScrollFrame, navContent
end

local function CreatePanel()
    local frame =
        Widgets.CreateSurface(UIParent, Colors.Surface.CONTENT, Colors.Border.WINDOW, ns.ADDON_NAME .. "Panel")
    frame:SetSize(PANEL_WIDTH, PANEL_HEIGHT)
    frame:SetScale(Util.Snap(MainPanel.db.scale, SCALE_MIN, SCALE_MAX, SCALE_STEP))
    frame:SetPoint("CENTER")
    -- HIGH keeps the settings window above ordinary MEDIUM UI without competing with
    -- Blizzard DIALOG popups (ready checks, invitations). Sharing DIALOG interleaves
    -- child frame levels so one popup can sit partly above and partly below this window.
    frame:SetFrameStrata("HIGH")
    frame:SetToplevel(true)
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:Hide()

    local header = CreateHeader(frame)
    local body, sidebar, scrollFrame, content, pageHost, navScrollFrame, navContent = CreateBody(frame, header)
    frame.sidebar = sidebar
    frame.navScrollFrame = navScrollFrame
    frame.navContent = navContent
    frame.navStack = Layout.Stack(navContent, { paddingY = Spacing.MEDIUM })
    frame.scrollFrame = scrollFrame
    frame.content = content
    frame.pageHost = pageHost

    Layout.OnWidth(navScrollFrame, function(width)
        navContent:SetWidth(width)
    end)
    Layout.OnWidth(scrollFrame, function(width)
        content:SetWidth(width)
        EnsureSectionBuilt(frame, frame.activeSection)
    end)

    frame.collapse = CollapsiblePanel.Attach({
        frame = frame,
        body = body,
        header = header,
        expandedChrome = { header.welcome, header.scaleChrome, header.divider },
        collapsedWidth = COLLAPSED_PANEL_WIDTH,
        collapsedHeight = Sizes.COLLAPSED_PANEL_HEIGHT,
        onExpandedChanged = function(expanded)
            header.collapseButton:SetCollapsed(not expanded)
        end,
    })
    header.collapseButton:SetCollapsed(false)

    frame.sections = {}
    frame.groupHeaders = {}
    frame.orderedGroups = {}
    frame.tempExpandedGroups = {}
    frame.activeSection = nil

    frame:HookScript("OnShow", function()
        EnsureGroupVisibleForSection(frame, frame.activeSection)
        RebuildNavLayout(frame)
    end)
    frame:HookScript("OnHide", function()
        frame.tempExpandedGroups = {}
    end)

    -- Lets the Escape key close the panel.
    table.insert(UISpecialFrames, frame:GetName())

    for _, def in ipairs(sectionDefs) do
        AddSection(frame, def)
    end

    return frame
end

---Adds a feature settings page to the panel. `def.build` runs the first time the page is visible
---and the scroll area has a positive width, so modules must not depend on its widgets existing
---before then. The container passed to it also has
---`container:SetContentHeight(height)` for when its content height changes later.
---`container.header` is the frozen title row above the scrollable body; `container.titleLabel` is
---the title on its left. A non-empty `subtitle` is shown as wrapping L4 text under that title.
---Live labels (for example `BossPanelHeader`) use `MainPanel.MountPageDescription` for the same slot.
---An On/Off toggle, when present, occupies the header's right side.
---`container:SetHeaderAction(frame)` places one compact control left of that toggle, or at the
---header's right when there is no toggle.
---When `onEnabledChanged` is set, the page header shows an On/Off toggle and the container also has
---`container:RefreshContentInteractive()` to re-apply enable/disable after rebuilding controls.
---@param def PanelSectionDef
function MainPanel:RegisterSection(def)
    assert(type(def) == "table" and type(def.title) == "string", "RegisterSection requires a title")
    local group = def.group
    assert(
        type(group) == "table"
            and type(group.id) == "string"
            and group.id ~= ""
            and type(group.order) == "number"
            and type(group.title) == "string",
        "RegisterSection requires a group with an id, an order, and a title"
    )
    table.insert(sectionDefs, def)
    if panel then
        AddSection(panel, def)
    end
end

function MainPanel:Toggle()
    if not panel then
        panel = CreatePanel()
    end
    panel:SetShown(not panel:IsShown())
    if panel:IsShown() then
        panel:Raise()
    end
end

---Returns the settings panel frame once it has been created; nil before the first open.
---@return Frame|nil
function MainPanel:GetFrame()
    return panel
end

---Switches the settings panel to a registered section by `id` (or `title`), opening it if hidden.
---@param key string
---@return boolean
function MainPanel:SelectSection(key)
    if not panel then
        panel = CreatePanel()
    end
    for _, section in ipairs(panel.sections) do
        if section.def.id == key or section.def.title == key then
            SelectSection(panel, section)
            if EnsureGroupVisibleForSection(panel, section) then
                RebuildNavLayout(panel)
            end
            if not panel:IsShown() then
                panel:Show()
            end
            panel:Raise()
            return true
        end
    end
    return false
end

function MainPanel:OnEnable()
    ns.Api.Slash.Register("NEWERATOOLS", { "/netools", "/nets" }, function()
        self:Toggle()
    end)
end
