-- Unified card container with optional header, grooved segmented tabs (with status dots), and opt-in sticky header.
local _, ns = ...
local Assets = ns.Assets
local Theme = ns.Theme
local Layout = ns.Layout
local Widgets = ns.Widgets

local Colors = Theme.Colors
local Fonts = Theme.Fonts
local Sizes = Theme.Sizes
local Spacing = Theme.Spacing

local CARD_PADDING_X = Spacing.LARGE
local CARD_PADDING_Y = Spacing.MEDIUM
local SUB_TAB_HEIGHT = 28
local SUB_TAB_INSET = Spacing.TINY
local STATUS_DOT_SIZE = 6
local STATUS_DOT_GAP = Spacing.SMALL + 2

-- Grooved segmented tab bar palette (no warm gold; visually distinct from top TabbedHeader).
local TAB_TRACK_BG = Colors.Surface.TITLE_BAR
local TAB_TRACK_BORDER = Colors.Border.WINDOW
local TAB_THUMB_BG = Theme.Mix(Colors.Surface.CARD, Colors.Text.PRIMARY, 0.10)
local TAB_THUMB_BORDER = Theme.Mix(Colors.Border.CARD, Colors.Text.PRIMARY, 0.12)
local STATUS_DOT_ON = Colors.Accent.MENU
local STATUS_DOT_OFF = Colors.Text.HINT

local TabbedCard = {}
ns.TabbedCard = TabbedCard

---@class TabbedCardTab
---@field value any
---@field text string
---@field hasDot boolean|nil  When true, shows a 6px circular status dot left of the label.

---@class TabbedCardStickyOptions
---@field scroll ScrollFrame  ScrollFrame to clip and stick against.
---@field getOffset fun(): number  Distance from scroll child top to this card's top.
---@field getInset fun(): number|nil  Left/right horizontal inset inside the scroll viewport (defaults to 0).
---@field isShown fun(): boolean  Whether the card's page/container is currently visible.
---@field getAlpha fun(): number|nil  Optional alpha to mirror on the sticky header (e.g., container:GetAlpha()).

---@class TabbedCardOptions
---@field tabs TabbedCardTab[]  Non-empty list of equally wide tabs.
---@field selectedTab any|nil  Initially selected tab value; defaults to tabs[1].value.
---@field title string|nil  Optional simple header title when no custom headerContentHeight is needed.
---@field headerContentHeight number|nil  Height of `card.headerContent` above the tab bar (defaults to 0, or row height with `title`).
---@field onTabSelected fun(value: any)|nil  Called when the active tab changes.
---@field onHeightChanged fun(totalHeight: number)|nil  Called whenever the card's total height changes.
---@field sticky TabbedCardStickyOptions|nil  Optional sticky-header configuration for scrollable pages.

---@class TabbedCard: Frame
---@field headerContent Frame|nil  Header region above the tab bar (when headerContentHeight > 0 or title is set).
---@field titleLabel FontString|nil  Created when `options.title` is set.
---@field tabBar Frame  Full-width grooved segmented tab bar.
---@field paneHost Frame  Body container below the header divider.
---@field GetPane fun(self: TabbedCard, value: any): Frame
---@field SetPaneHeight fun(self: TabbedCard, value: any, heightOrGetter: number|fun(): number)
---@field RefreshHeight fun(self: TabbedCard)
---@field SetSelectedTab fun(self: TabbedCard, value: any, silent?: boolean)
---@field GetSelectedTab fun(self: TabbedCard): any
---@field SetTabDotActive fun(self: TabbedCard, value: any, active: boolean)
---@field GetHeight fun(self: TabbedCard): number
---@field SyncStickyHeader fun(self: TabbedCard)
---@field Destroy fun(self: TabbedCard)

---@param texture Texture
local function SnapHairline(texture)
    if texture.SetSnapToPixelGrid then
        texture:SetSnapToPixelGrid(true)
        texture:SetTexelSnappingBias(0)
    end
end

---@param parent Frame
---@param color table
---@param edges { width?: number, height?: number, p1: string, p2: string }[]
---@return Texture[]
local function CreateBorderEdges(parent, color, edges)
    local r, g, b, a = Widgets.UnpackColor(color)
    ---@type Texture[]
    local textures = {}
    for index, spec in ipairs(edges) do
        local texture = parent:CreateTexture(nil, "BORDER")
        if spec.width then
            texture:SetWidth(spec.width)
        else
            texture:SetHeight(spec.height)
        end
        texture:SetPoint(spec.p1)
        texture:SetPoint(spec.p2)
        texture:SetColorTexture(r, g, b, a)
        SnapHairline(texture)
        textures[index] = texture
    end
    return textures
end

---@param parent Frame
---@param color table
---@return Texture[]
local function CreateFullBorder(parent, color)
    local thickness = Sizes.BORDER
    return CreateBorderEdges(parent, color, {
        { height = thickness, p1 = "TOPLEFT", p2 = "TOPRIGHT" },
        { height = thickness, p1 = "BOTTOMLEFT", p2 = "BOTTOMRIGHT" },
        { width = thickness, p1 = "TOPLEFT", p2 = "BOTTOMLEFT" },
        { width = thickness, p1 = "TOPRIGHT", p2 = "BOTTOMRIGHT" },
    })
end

---@param parent Frame
---@param color table
---@return Texture[]
local function CreateHeaderCardBorder(parent, color)
    local thickness = Sizes.BORDER
    return CreateBorderEdges(parent, color, {
        { height = thickness, p1 = "TOPLEFT", p2 = "TOPRIGHT" },
        { width = thickness, p1 = "TOPLEFT", p2 = "BOTTOMLEFT" },
        { width = thickness, p1 = "TOPRIGHT", p2 = "BOTTOMRIGHT" },
    })
end

---@param parent Frame
---@param color table
---@return Texture[]
local function CreateBodyCardBorder(parent, color)
    local thickness = Sizes.BORDER
    return CreateBorderEdges(parent, color, {
        { height = thickness, p1 = "BOTTOMLEFT", p2 = "BOTTOMRIGHT" },
        { width = thickness, p1 = "TOPLEFT", p2 = "BOTTOMLEFT" },
        { width = thickness, p1 = "TOPRIGHT", p2 = "BOTTOMRIGHT" },
    })
end

---@class TabbedCardSubTabs: Frame
---@field SetSelected fun(self: TabbedCardSubTabs, value: any)
---@field SetDotActive fun(self: TabbedCardSubTabs, value: any, active: boolean)

---Creates a full-width, equally divided grooved segmented tab bar with optional circular status dots.
---@param parent Frame
---@param items TabbedCardTab[]
---@param onSelect fun(value: any)
---@return TabbedCardSubTabs
local function CreateSegmentedTabs(parent, items, onSelect)
    Widgets.EnsureFonts()
    local control = CreateFrame("Frame", nil, parent) --[[@as TabbedCardSubTabs]]
    control:SetHeight(SUB_TAB_HEIGHT)
    local baseLevel = (control.GetFrameLevel and control:GetFrameLevel() or 0) + 1

    local track = control:CreateTexture(nil, "BACKGROUND")
    track:SetAllPoints()
    track:SetColorTexture(Widgets.UnpackColor(TAB_TRACK_BG))
    SnapHairline(track)
    CreateFullBorder(control, TAB_TRACK_BORDER)

    local thumb = CreateFrame("Frame", nil, control)
    if thumb.SetFrameLevel then
        thumb:SetFrameLevel(baseLevel)
    end
    local thumbFill = thumb:CreateTexture(nil, "BACKGROUND")
    thumbFill:SetAllPoints()
    thumbFill:SetColorTexture(Widgets.UnpackColor(TAB_THUMB_BG))
    SnapHairline(thumbFill)
    CreateFullBorder(thumb, TAB_THUMB_BORDER)
    thumb:Hide()

    local segments = {}
    local segmentsByValue = {}
    local selectedValue

    local function ApplySegmentAppearance(segment)
        local isSelected = segment.value == selectedValue
        if not isSelected and segment.hovered then
            segment.hover:Show()
            segment.label:SetTextColor(Widgets.UnpackColor(Colors.Text.HEADING))
        else
            segment.hover:Hide()
            if isSelected then
                segment.label:SetTextColor(Widgets.UnpackColor(Colors.Text.PRIMARY))
            else
                segment.label:SetTextColor(Widgets.UnpackColor(Colors.Text.BODY))
            end
        end
    end

    local function ApplyThumb()
        local selected = selectedValue ~= nil and segmentsByValue[selectedValue] or nil
        if not selected then
            thumb:Hide()
            return
        end
        thumb:ClearAllPoints()
        thumb:SetPoint("TOPLEFT", selected, "TOPLEFT")
        thumb:SetPoint("BOTTOMRIGHT", selected, "BOTTOMRIGHT")
        thumb:Show()
    end

    local function ApplySelection()
        ApplyThumb()
        for _, segment in ipairs(segments) do
            ApplySegmentAppearance(segment)
        end
    end

    local function LayoutSegments(width)
        local count = #segments
        if count == 0 then
            return
        end
        local innerWidth = math.max(width - 2 * SUB_TAB_INSET, count)
        local segmentHeight = SUB_TAB_HEIGHT - 2 * SUB_TAB_INSET
        for index, segment in ipairs(segments) do
            local left = SUB_TAB_INSET + math.floor((index - 1) * innerWidth / count)
            local right = SUB_TAB_INSET + math.floor(index * innerWidth / count)
            segment:ClearAllPoints()
            segment:SetPoint("TOPLEFT", control, "TOPLEFT", left, -SUB_TAB_INSET)
            segment:SetSize(math.max(right - left, 1), segmentHeight)
        end
        ApplyThumb()
    end

    for _, item in ipairs(items) do
        local segment
        segment = CreateFrame("Button", nil, control)
        if segment.SetFrameLevel then
            segment:SetFrameLevel(baseLevel + 1)
        end
        local hover = segment:CreateTexture(nil, "BACKGROUND")
        hover:SetAllPoints()
        hover:SetColorTexture(Widgets.UnpackColor(Colors.Surface.HOVER))
        hover:Hide()

        local label = Widgets.CreateLabel(segment, Fonts.BODY, item.text)
        label:SetJustifyH("CENTER")
        label:SetJustifyV("MIDDLE")
        label:SetWordWrap(false)

        if item.hasDot then
            local dot = segment:CreateTexture(nil, "ARTWORK")
            dot:SetSize(STATUS_DOT_SIZE, STATUS_DOT_SIZE)
            dot:SetColorTexture(Widgets.UnpackColor(STATUS_DOT_OFF))
            if segment.CreateMaskTexture and dot.AddMaskTexture then
                local mask = segment:CreateMaskTexture()
                mask:SetAllPoints(dot)
                mask:SetTexture(Assets.Textures.CIRCLE_MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
                dot:AddMaskTexture(mask)
            end

            local clusterWidth = STATUS_DOT_SIZE + STATUS_DOT_GAP + (label:GetStringWidth() or 0)
            dot:SetPoint("LEFT", segment, "CENTER", -clusterWidth / 2, 0)
            label:SetPoint("LEFT", dot, "RIGHT", STATUS_DOT_GAP, 0)
            segment.dot = dot
        else
            label:SetPoint("CENTER", segment, "CENTER", 0, 0)
        end

        segment.hover = hover
        segment.label = label
        segment.value = item.value
        segment.hovered = false

        segment:SetScript("OnEnter", function()
            segment.hovered = true
            ApplySegmentAppearance(segment)
        end)
        segment:SetScript("OnLeave", function()
            segment.hovered = false
            ApplySegmentAppearance(segment)
        end)
        segment:SetScript("OnClick", function()
            onSelect(segment.value)
        end)

        segments[#segments + 1] = segment
        segmentsByValue[item.value] = segment
    end

    Layout.OnWidth(control, LayoutSegments)

    function control:SetSelected(value)
        selectedValue = value
        ApplySelection()
    end

    function control:SetDotActive(value, active)
        local segment = segmentsByValue[value]
        if not segment or not segment.dot then
            return
        end
        segment.dot:SetColorTexture(Widgets.UnpackColor(active and STATUS_DOT_ON or STATUS_DOT_OFF))
    end

    return control
end

-- Per-ScrollFrame sticky overlay registry; weak keys avoid retaining destroyed scroll frames.
local stickyRegistries = setmetatable({}, { __mode = "k" })

---@param scroll ScrollFrame
---@return { clip: Frame, cards: table<TabbedCard, boolean> }
local function EnsureStickyRegistry(scroll)
    local registry = stickyRegistries[scroll]
    if registry then
        return registry
    end
    local clip = CreateFrame("Frame", nil, scroll:GetParent())
    clip:SetAllPoints(scroll)
    if clip.SetClipsChildren then
        clip:SetClipsChildren(true)
    end
    -- The clip crops the sticky header to the scroll viewport without intercepting clicks below.
    if clip.EnableMouse then
        clip:EnableMouse(false)
    end
    if clip.SetMouseClickEnabled then
        clip:SetMouseClickEnabled(false)
    end
    if clip.SetMouseMotionEnabled then
        clip:SetMouseMotionEnabled(false)
    end
    if clip.SetFrameLevel and scroll.GetFrameLevel then
        clip:SetFrameLevel(scroll:GetFrameLevel() + 20)
    end
    clip:Hide()

    registry = { clip = clip, cards = {} }
    stickyRegistries[scroll] = registry

    local function SyncAll()
        for card in pairs(registry.cards) do
            card:SyncStickyHeader()
        end
    end
    if scroll.HookScript then
        scroll:HookScript("OnVerticalScroll", SyncAll)
        scroll:HookScript("OnSizeChanged", SyncAll)
        scroll:HookScript("OnShow", SyncAll)
    end
    return registry
end

---Forwards mouse wheel events from a sticky header overlay to its backing ScrollFrame.
---@param scroll ScrollFrame
---@param delta number
local function ForwardScrollWheel(scroll, delta)
    local handler = scroll.GetScript and scroll:GetScript("OnMouseWheel")
    if handler then
        handler(scroll, delta)
        return
    end
    if not scroll.GetVerticalScroll or not scroll.SetVerticalScroll then
        return
    end
    local range = scroll.GetVerticalScrollRange and scroll:GetVerticalScrollRange() or 0
    local nextScroll = scroll:GetVerticalScroll() - delta * Sizes.CONTROL_ROW_HEIGHT
    if nextScroll < 0 then
        nextScroll = 0
    elseif nextScroll > range then
        nextScroll = range
    end
    scroll:SetVerticalScroll(nextScroll)
end

---Creates a unified card with an optional header slot, grooved segmented tabs, and per-tab panes.
---@param parent Frame
---@param options TabbedCardOptions
---@return TabbedCard
function TabbedCard.Create(parent, options)
    assert(type(options) == "table", "TabbedCard.Create requires options")
    assert(type(options.tabs) == "table" and #options.tabs > 0, "TabbedCard.Create requires a non-empty tabs list")

    local card = CreateFrame("Frame", nil, parent) --[[@as TabbedCard]]
    local stack = Layout.Stack(card, { spacing = 0 })

    local headerContentHeight = options.headerContentHeight
    if headerContentHeight == nil then
        headerContentHeight = options.title and Sizes.CONTROL_ROW_HEIGHT or 0
    end
    assert(type(headerContentHeight) == "number" and headerContentHeight >= 0, "Bad headerContentHeight")

    local headerGap = headerContentHeight > 0 and Spacing.MEDIUM or 0
    local headerTotalHeight = CARD_PADDING_Y
        + headerContentHeight
        + headerGap
        + SUB_TAB_HEIGHT
        + Spacing.MEDIUM
        + Sizes.BORDER

    local sticky = options.sticky
    local stickyRegistry = sticky and sticky.scroll and EnsureStickyRegistry(sticky.scroll) or nil
    local placeholder = stack:Add(CreateFrame("Frame", nil, card), headerTotalHeight)

    local header = CreateFrame("Frame", nil, stickyRegistry and stickyRegistry.clip or card)
    header:SetHeight(headerTotalHeight)

    local headerBg = header:CreateTexture(nil, "BACKGROUND")
    headerBg:SetAllPoints()
    headerBg:SetColorTexture(Widgets.UnpackColor(Colors.Surface.CARD))
    CreateHeaderCardBorder(header, Colors.Border.CARD)

    if stickyRegistry then
        header:Hide()
        if header.EnableMouse then
            header:EnableMouse(true)
        end
        if header.EnableMouseWheel then
            header:EnableMouseWheel(true)
        end
        header:SetScript("OnMouseWheel", function(_, delta)
            ForwardScrollWheel(sticky.scroll, delta)
        end)
    else
        stack:Add(header, headerTotalHeight)
        stack:SetEntryHeight(placeholder, 0)
    end

    if headerContentHeight > 0 then
        local headerContent = CreateFrame("Frame", nil, header)
        headerContent:SetPoint("TOPLEFT", header, "TOPLEFT", CARD_PADDING_X, -CARD_PADDING_Y)
        headerContent:SetPoint("TOPRIGHT", header, "TOPRIGHT", -CARD_PADDING_X, -CARD_PADDING_Y)
        headerContent:SetHeight(headerContentHeight)
        card.headerContent = headerContent

        if options.title then
            local title = Widgets.CreateLabel(headerContent, Fonts.SUBTITLE, options.title)
            title:SetJustifyH("LEFT")
            title:SetWordWrap(false)
            title:SetPoint("LEFT", headerContent, "LEFT")
            card.titleLabel = title
        end
    end

    local selectedTab = options.selectedTab
    local panes = {}
    local paneHost = stack:Add(CreateFrame("Frame", nil, card), 0)
    card.paneHost = paneHost

    -- Card body chrome sits on paneHost so it never double-composites behind a sticky header.
    local paneBg = paneHost:CreateTexture(nil, "BACKGROUND")
    paneBg:SetAllPoints()
    paneBg:SetColorTexture(Widgets.UnpackColor(Colors.Surface.CARD))
    CreateBodyCardBorder(paneHost, Colors.Border.CARD)

    for _, item in ipairs(options.tabs) do
        local pane = CreateFrame("Frame", nil, paneHost)
        pane:SetPoint("TOPLEFT", paneHost, "TOPLEFT", CARD_PADDING_X, -CARD_PADDING_Y)
        pane:SetPoint("TOPRIGHT", paneHost, "TOPRIGHT", -CARD_PADDING_X, -CARD_PADDING_Y)
        pane:Hide()
        panes[item.value] = {
            frame = pane,
            height = 0,
            getHeight = nil,
        }
    end

    if selectedTab == nil or not panes[selectedTab] then
        selectedTab = options.tabs[1].value
    end

    local tabsTop = -(CARD_PADDING_Y + headerContentHeight + headerGap)
    local tabBar = CreateSegmentedTabs(header, options.tabs, function(value)
        card:SetSelectedTab(value)
    end)
    tabBar:SetPoint("TOPLEFT", header, "TOPLEFT", CARD_PADDING_X, tabsTop)
    tabBar:SetPoint("TOPRIGHT", header, "TOPRIGHT", -CARD_PADDING_X, tabsTop)
    card.tabBar = tabBar

    local headerDivider = header:CreateTexture(nil, "ARTWORK")
    headerDivider:SetHeight(Sizes.BORDER)
    headerDivider:SetPoint("BOTTOMLEFT", header, "BOTTOMLEFT", Sizes.BORDER, 0)
    headerDivider:SetPoint("BOTTOMRIGHT", header, "BOTTOMRIGHT", -Sizes.BORDER, 0)
    headerDivider:SetColorTexture(Widgets.UnpackColor(Colors.Border.DEFAULT))
    SnapHairline(headerDivider)

    local lastTotalHeight = -1
    local destroyed = false

    local function ResolvePaneHeight(entry)
        if not entry then
            return 0
        end
        if entry.getHeight then
            return math.max(entry.getHeight() or 0, 0)
        end
        return math.max(entry.height or 0, 0)
    end

    local function UpdateHeight(notify)
        local active = panes[selectedTab]
        local innerHeight = ResolvePaneHeight(active)
        if active then
            active.frame:SetHeight(math.max(innerHeight, 1))
        end
        stack:SetEntryHeight(paneHost, innerHeight + 2 * CARD_PADDING_Y)
        local total = stack:GetHeight()
        card:SetHeight(total)
        if notify and total ~= lastTotalHeight then
            lastTotalHeight = total
            if options.onHeightChanged then
                options.onHeightChanged(total)
            end
        else
            lastTotalHeight = total
        end
    end

    local function ApplySelectedTab(notifyHeight)
        tabBar:SetSelected(selectedTab)
        for value, entry in pairs(panes) do
            entry.frame:SetShown(value == selectedTab)
        end
        UpdateHeight(notifyHeight)
    end

    function card:GetPane(value)
        local entry = panes[value]
        assert(entry ~= nil, "Unknown TabbedCard tab value")
        return entry.frame
    end

    function card:SetPaneHeight(value, heightOrGetter)
        local entry = panes[value]
        assert(entry ~= nil, "Unknown TabbedCard tab value")
        if type(heightOrGetter) == "function" then
            entry.getHeight = heightOrGetter
            entry.height = 0
        else
            assert(type(heightOrGetter) == "number" and heightOrGetter >= 0, "Bad pane height")
            entry.getHeight = nil
            entry.height = heightOrGetter
        end
        if value == selectedTab then
            UpdateHeight(true)
        end
    end

    function card:RefreshHeight()
        UpdateHeight(true)
    end

    function card:GetSelectedTab()
        return selectedTab
    end

    function card:SetSelectedTab(value, silent)
        if not panes[value] then
            value = options.tabs[1].value
        end
        local changed = value ~= selectedTab
        selectedTab = value
        ApplySelectedTab(true)
        if changed and not silent and options.onTabSelected then
            options.onTabSelected(selectedTab)
        end
    end

    function card:SetTabDotActive(value, active)
        tabBar:SetDotActive(value, active == true)
    end

    function card:GetHeight()
        return stack:GetHeight()
    end

    local function SyncClipVisibility()
        if not stickyRegistry then
            return
        end
        for registered in pairs(stickyRegistry.cards) do
            if registered._stickyHeaderShown then
                stickyRegistry.clip:Show()
                return
            end
        end
        stickyRegistry.clip:Hide()
    end

    function card:SyncStickyHeader()
        if not stickyRegistry then
            return
        end
        if destroyed or not sticky.isShown() then
            self._stickyHeaderShown = false
            header:Hide()
            SyncClipVisibility()
            return
        end
        local scroll = sticky.scroll
        local inset = sticky.getInset and sticky.getInset() or 0
        local layoutOffset = sticky.getOffset()
        local y = scroll:GetVerticalScroll() - layoutOffset
        local pinned = y >= 0
        if pinned then
            y = 0
        end
        header:ClearAllPoints()
        header:SetPoint("TOPLEFT", stickyRegistry.clip, "TOPLEFT", inset, y)
        header:SetPoint("TOPRIGHT", stickyRegistry.clip, "TOPRIGHT", -inset, y)
        headerDivider:SetColorTexture(Widgets.UnpackColor(pinned and Colors.Border.CARD or Colors.Border.DEFAULT))
        if sticky.getAlpha then
            header:SetAlpha(sticky.getAlpha())
        end
        self._stickyHeaderShown = true
        stickyRegistry.clip:Show()
        header:Show()
    end

    function card:Destroy()
        if destroyed then
            return
        end
        destroyed = true
        self._stickyHeaderShown = false
        if stickyRegistry then
            stickyRegistry.cards[self] = nil
            header:Hide()
            header:SetParent(nil)
            SyncClipVisibility()
        end
    end

    if stickyRegistry then
        stickyRegistry.cards[card] = true
    end

    ApplySelectedTab(false)
    card:SyncStickyHeader()
    return card
end
