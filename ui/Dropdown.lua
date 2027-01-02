local _, ns = ...
local Assets = ns.Assets
local Theme = ns.Theme
local L = ns.L
local Widgets = ns.Widgets

local Colors = Theme.Colors
local Fonts = Theme.Fonts
local Sizes = Theme.Sizes
local Spacing = Theme.Spacing

local Dropdown = {}
ns.Dropdown = Dropdown

local DISABLED_ALPHA = 0.4
-- Flatter down-chevron for dropdown triggers (wider tip angle than the expand-button chevron).
local DROPDOWN_CARET = { { 1, 3 }, { 5, 5 }, { 9, 3 } }
local CARET_SIZE = 10
local CARET_THICKNESS = 2
-- Left text inset plus room for the caret on the right.
local TEXT_PADDING = 28
-- Visible rows before the popup scrolls on its own (keeps LSM lists usable).
local MAX_VISIBLE_ROWS = 8
local HEADER_ROW_HEIGHT = 22
local SELECTED_BAR_WIDTH = 2
-- Above MainPanel (HIGH) and layout-edit chrome (FULLSCREEN_DIALOG) so popups are never covered.
local DROPDOWN_MENU_STRATA = "TOOLTIP"
-- Minimum room between the bottom of the popup and the bottom of the screen before flipping upward.
local SCREEN_EDGE_MARGIN = 12

---Returns true when the popup would overflow the bottom of the screen and there is more room above.
---All coordinates are converted to screen space via each frame's effective scale so scaled panels
---(e.g. 150% window scale) compute remaining space accurately.
---@param trigger Frame
---@param popup Frame
---@return boolean
local function ShouldOpenUpward(trigger, popup)
    local uiScale = UIParent:GetEffectiveScale()
    local triggerScale = trigger:GetEffectiveScale()
    local popupScale = popup:GetEffectiveScale()
    if not (uiScale and uiScale > 0 and triggerScale and triggerScale > 0 and popupScale and popupScale > 0) then
        return false
    end
    local triggerBottom = trigger:GetBottom()
    local triggerTop = trigger:GetTop()
    local uiTop = UIParent:GetTop()
    if not (triggerBottom and triggerTop and uiTop) then
        return false
    end
    local uiBottom = UIParent:GetBottom() or 0
    local spaceBelow = triggerBottom * triggerScale - uiBottom * uiScale
    local spaceAbove = uiTop * uiScale - triggerTop * triggerScale
    local menuHeight = popup:GetHeight() or 0
    local requiredBelow = (menuHeight + Spacing.TINY) * popupScale + SCREEN_EDGE_MARGIN * uiScale
    return spaceBelow < requiredBelow and spaceAbove > spaceBelow
end

---@class DropdownItem
---@field value any
---@field text string
---@field menuText string|nil  Optional alternate label shown inside the popup list.
---@field isHeader boolean|nil  When true, renders a non-selectable section header row.
---@field indent number|nil  Optional extra left text inset inside the popup list.
---@field color { r: number, g: number, b: number, a: number|nil }|nil

---@class Dropdown: Frame
---@field SetSelected fun(self: Dropdown, value: any)  Updates the trigger label for `value`.
---@field SetItems fun(self: Dropdown, items: DropdownItem[])  Replaces the choice list; recreates the popup on next open.
---@field SetAutoWidth fun(self: Dropdown, enabled: boolean)  When false, width comes from anchors/SetWidth; popup still matches.
---@field SetJustifyH fun(self: Dropdown, justifyH: string)  Horizontal alignment of trigger and popup labels. Defaults to CENTER.
---@field SetMaxVisibleRows fun(self: Dropdown, rows: integer)  Maximum visible rows before the popup scrolls.
---@field SetEnabled fun(self: Dropdown, enabled: boolean)
---@field IsEnabled fun(self: Dropdown): boolean
---@field Close fun(self: Dropdown)  Hides the popup and its outside-click catcher.

---Creates a compact dropdown: a trigger button and a popup list of choices.
---Selecting an item calls `onSelect`; the caller then calls SetSelected to show the new choice.
---@param parent Frame
---@param items DropdownItem[]
---@param onSelect fun(value: any)
---@return Dropdown
function Dropdown.Create(parent, items, onSelect)
    local dropdown = CreateFrame("Frame", nil, parent) --[[@as Dropdown]]
    local currentItems = items
    local textByValue = {}
    local colorByValue = {}
    local selectedValue
    local autoWidth = true
    local justifyH = "CENTER"
    local maxVisibleRows = MAX_VISIBLE_ROWS
    local menu
    local catcher
    local label
    ---@type { value: any, refresh: fun(selected: boolean) }[]
    local optionEntries = {}
    Widgets.EnsureFonts()
    local measure = dropdown:CreateFontString(nil, "OVERLAY", Fonts.SUBTITLE)
    measure:SetFontObject(Fonts.SUBTITLE)
    measure:Hide()

    local function ApplySelectedLabel()
        if not label then
            return
        end
        label:SetText(textByValue[selectedValue] or selectedValue or "")
        local color = colorByValue[selectedValue]
            or (Theme.FontStyles[Fonts.SUBTITLE] and Theme.FontStyles[Fonts.SUBTITLE].color)
        if color then
            label:SetTextColor(Widgets.UnpackColor(color))
        end
    end

    local function CloseMenu()
        if menu then
            menu:Hide()
        end
        if catcher then
            catcher:Hide()
        end
    end

    local function RefreshOptionSelection()
        for _, entry in ipairs(optionEntries) do
            entry.refresh(entry.value == selectedValue)
        end
    end

    local function DiscardMenu()
        CloseMenu()
        for key in pairs(optionEntries) do
            optionEntries[key] = nil
        end
        if menu then
            menu:SetParent(nil)
            menu = nil
        end
    end

    ---Keeps the popup above the settings panel and any later sibling sections.
    local function RaiseMenu()
        if catcher then
            catcher:SetFrameStrata(DROPDOWN_MENU_STRATA)
            catcher:Raise()
        end
        if menu then
            menu:SetFrameStrata(DROPDOWN_MENU_STRATA)
            -- Raise after the catcher so the list stays clickable above the outside-click shield.
            menu:Raise()
        end
    end

    local function ApplyItems(nextItems)
        currentItems = nextItems
        for key in pairs(textByValue) do
            textByValue[key] = nil
        end
        for key in pairs(colorByValue) do
            colorByValue[key] = nil
        end
        local maxTextWidth = 0
        for _, item in ipairs(currentItems) do
            if not item.isHeader then
                textByValue[item.value] = item.text
                colorByValue[item.value] = item.color
            end
            measure:SetText(item.text)
            maxTextWidth = math.max(maxTextWidth, measure:GetStringWidth())
        end
        if autoWidth then
            local width = math.max(maxTextWidth + TEXT_PADDING, Sizes.DROPDOWN_MIN_WIDTH)
            dropdown:SetSize(width, Sizes.CONTROL_HEIGHT)
        else
            dropdown:SetHeight(Sizes.CONTROL_HEIGHT)
        end
        DiscardMenu()
        if label and selectedValue ~= nil then
            ApplySelectedLabel()
        end
    end

    local function EnsureMenu()
        if menu then
            return
        end
        -- Full-screen catcher closes the menu on an outside click without eating other input while hidden.
        if not catcher then
            catcher = CreateFrame("Button", nil, UIParent)
            catcher:SetFrameStrata(DROPDOWN_MENU_STRATA)
            catcher:SetAllPoints()
            catcher:EnableMouse(true)
            -- Swallow wheel so the open menu cannot scroll the panel underneath.
            catcher:EnableMouseWheel(true)
            catcher:SetScript("OnMouseWheel", function() end)
            catcher:SetScript("OnClick", CloseMenu)
            catcher:Hide()
        end

        local optionHeight = Sizes.CONTROL_HEIGHT
        local contentHeight = 0
        for _, item in ipairs(currentItems) do
            contentHeight = contentHeight + (item.isHeader and HEADER_ROW_HEIGHT or optionHeight)
        end
        contentHeight = math.max(contentHeight, optionHeight)
        local viewHeight = math.min(contentHeight, maxVisibleRows * optionHeight)
        local needsScroll = contentHeight > viewHeight
        local scrollGutter = needsScroll and (Sizes.SCROLL_BAR_WIDTH + Spacing.SMALL) or 0
        local rows = {}
        for key in pairs(optionEntries) do
            optionEntries[key] = nil
        end

        -- Height only: width is locked to the trigger via left+right anchors in ToggleMenu.
        menu = Widgets.CreateSurface(UIParent, Colors.Surface.RAISED, Colors.Border.DEFAULT)
        menu:SetFrameStrata(DROPDOWN_MENU_STRATA)
        menu:SetFrameLevel(catcher:GetFrameLevel() + 1)
        menu:SetHeight(viewHeight + 2 * Sizes.BORDER)
        menu:SetClampedToScreen(true)
        menu:EnableMouse(true)
        menu:Hide()

        local scrollFrame = CreateFrame("ScrollFrame", nil, menu)
        scrollFrame:SetPoint("TOPLEFT", Sizes.BORDER, -Sizes.BORDER)
        scrollFrame:SetPoint("BOTTOMRIGHT", -(Sizes.BORDER + scrollGutter), Sizes.BORDER)

        local content = CreateFrame("Frame", nil, scrollFrame)
        content:SetHeight(contentHeight)
        scrollFrame:SetScrollChild(content)

        ---@param _ Frame
        ---@param delta number
        local function OnMenuMouseWheel(_, delta)
            local range = scrollFrame:GetVerticalScrollRange()
            if range <= 0 then
                return
            end
            local next = scrollFrame:GetVerticalScroll() - delta * optionHeight
            scrollFrame:SetVerticalScroll(math.min(math.max(next, 0), range))
        end

        -- Wheel over options hits the button, not the ScrollFrame; bind all layers so the
        -- main panel underneath never receives the event while the menu is open.
        menu:EnableMouseWheel(true)
        menu:SetScript("OnMouseWheel", OnMenuMouseWheel)
        scrollFrame:EnableMouseWheel(true)
        scrollFrame:SetScript("OnMouseWheel", OnMenuMouseWheel)
        content:EnableMouse(true)
        content:EnableMouseWheel(true)
        content:SetScript("OnMouseWheel", OnMenuMouseWheel)

        if needsScroll then
            local scrollBar = CreateFrame("EventFrame", nil, menu, Assets.Templates.SCROLL_BAR)
            scrollBar:SetPoint("TOPRIGHT", -Sizes.BORDER, -Sizes.BORDER)
            scrollBar:SetPoint("BOTTOMRIGHT", -Sizes.BORDER, Sizes.BORDER)
            ScrollUtil.InitScrollFrameWithScrollBar(scrollFrame, scrollBar)
        end

        local selectedBg = Theme.WithAlpha(Colors.Accent.MENU, 0.14)
        local selectedHoverBg = Theme.WithAlpha(Colors.Accent.MENU, 0.22)
        local defaultOptionColor = (Theme.FontStyles[Fonts.SUBTITLE] and Theme.FontStyles[Fonts.SUBTITLE].color)
            or Colors.Text.HEADING

        local yOffset = 0
        for index, item in ipairs(currentItems) do
            if item.isHeader then
                local header = CreateFrame("Frame", nil, content)
                header:SetHeight(HEADER_ROW_HEIGHT)
                header:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -yOffset)
                header:EnableMouse(true)
                header:EnableMouseWheel(true)
                header:SetScript("OnMouseWheel", OnMenuMouseWheel)

                local headerBg = header:CreateTexture(nil, "BACKGROUND")
                headerBg:SetAllPoints()
                headerBg:SetColorTexture(Widgets.UnpackColor(Colors.Surface.WELL))

                if index > 1 then
                    local divider = header:CreateTexture(nil, "BORDER")
                    divider:SetHeight(1)
                    divider:SetPoint("TOPLEFT", header, "TOPLEFT", 0, 0)
                    divider:SetPoint("TOPRIGHT", header, "TOPRIGHT", 0, 0)
                    divider:SetColorTexture(Widgets.UnpackColor(Colors.Border.HAIRLINE))
                end

                local headerLabel = Widgets.CreateLabel(header, Fonts.BODY, item.text)
                headerLabel:SetJustifyH("LEFT")
                headerLabel:SetWordWrap(false)
                headerLabel:SetTextColor(Widgets.UnpackColor(item.color or Colors.Text.ACCENT_MUTED_HOVER))
                headerLabel:SetPoint("LEFT", header, "LEFT", Spacing.MEDIUM, 0)
                headerLabel:SetPoint("RIGHT", header, "RIGHT", -Spacing.MEDIUM, 0)

                rows[#rows + 1] = header
                yOffset = yOffset + HEADER_ROW_HEIGHT
            else
                local option = CreateFrame("Button", nil, content)
                option:SetHeight(optionHeight)
                option:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -yOffset)
                option:EnableMouseWheel(true)
                option:SetScript("OnMouseWheel", OnMenuMouseWheel)

                local bg = option:CreateTexture(nil, "BACKGROUND")
                bg:SetAllPoints()
                bg:Hide()

                local accentBar = option:CreateTexture(nil, "ARTWORK")
                accentBar:SetWidth(SELECTED_BAR_WIDTH)
                accentBar:SetPoint("TOPLEFT", option, "TOPLEFT", 0, -2)
                accentBar:SetPoint("BOTTOMLEFT", option, "BOTTOMLEFT", 0, 2)
                accentBar:SetColorTexture(Widgets.UnpackColor(Colors.Accent.MENU))
                accentBar:Hide()

                local optionLabel = Widgets.CreateLabel(option, Fonts.SUBTITLE, item.menuText or item.text)
                optionLabel:SetJustifyH(justifyH)
                optionLabel:SetWordWrap(false)
                local leftPad = Spacing.MEDIUM + (item.indent or 0)
                optionLabel:SetPoint("LEFT", option, "LEFT", leftPad, 0)
                optionLabel:SetPoint("RIGHT", option, "RIGHT", -Spacing.MEDIUM, 0)
                optionLabel:SetTextColor(Widgets.UnpackColor(item.color or defaultOptionColor))

                local isSelected = false
                local isHovered = false

                local function UpdateVisual()
                    if isSelected then
                        accentBar:Show()
                        bg:SetColorTexture(Widgets.UnpackColor(isHovered and selectedHoverBg or selectedBg))
                        bg:Show()
                        if not item.color then
                            optionLabel:SetTextColor(Widgets.UnpackColor(Colors.Text.PRIMARY))
                        end
                    elseif isHovered then
                        accentBar:Hide()
                        bg:SetColorTexture(Widgets.UnpackColor(Colors.Surface.HOVER))
                        bg:Show()
                        if not item.color then
                            optionLabel:SetTextColor(Widgets.UnpackColor(Colors.Text.PRIMARY))
                        end
                    else
                        accentBar:Hide()
                        bg:Hide()
                        optionLabel:SetTextColor(Widgets.UnpackColor(item.color or defaultOptionColor))
                    end
                end

                option:SetScript("OnEnter", function()
                    isHovered = true
                    UpdateVisual()
                end)
                option:SetScript("OnLeave", function()
                    isHovered = false
                    UpdateVisual()
                end)
                option:SetScript("OnClick", function()
                    CloseMenu()
                    onSelect(item.value)
                end)

                optionEntries[#optionEntries + 1] = {
                    value = item.value,
                    refresh = function(selected)
                        isSelected = selected
                        UpdateVisual()
                    end,
                }
                rows[#rows + 1] = option
                yOffset = yOffset + optionHeight
            end
        end

        RefreshOptionSelection()

        -- Runs after TOPLEFT+TOPRIGHT pin the menu to the trigger's real laid-out width.
        menu:HookScript("OnSizeChanged", function(self, menuWidth)
            if menuWidth <= 0 then
                return
            end
            local innerWidth = math.max(menuWidth - 2 * Sizes.BORDER - scrollGutter, 1)
            content:SetWidth(innerWidth)
            for _, row in ipairs(rows) do
                row:SetWidth(innerWidth)
            end
        end)
    end

    local function ToggleMenu()
        EnsureMenu()
        if menu:IsShown() then
            CloseMenu()
            return
        end
        menu:ClearAllPoints()
        -- Match the trigger when it lives on a scaled panel (the edit toolbar, or the main panel).
        local uiScale = UIParent:GetEffectiveScale()
        if uiScale and uiScale > 0 then
            menu:SetScale(dropdown:GetEffectiveScale() / uiScale)
        end
        -- Pin both corners so the popup width always matches the trigger, including anchor-stretched triggers.
        if ShouldOpenUpward(dropdown, menu) then
            menu:SetPoint("BOTTOMLEFT", dropdown, "TOPLEFT", 0, Spacing.TINY)
            menu:SetPoint("BOTTOMRIGHT", dropdown, "TOPRIGHT", 0, Spacing.TINY)
        else
            menu:SetPoint("TOPLEFT", dropdown, "BOTTOMLEFT", 0, -Spacing.TINY)
            menu:SetPoint("TOPRIGHT", dropdown, "BOTTOMRIGHT", 0, -Spacing.TINY)
        end
        catcher:Show()
        menu:Show()
        RaiseMenu()
    end

    local trigger = Widgets.CreateFlatButton(dropdown, "secondary", ToggleMenu)
    trigger:SetAllPoints(dropdown)
    -- FeatureSection walks SetEnabled on descendants after the dropdown; keep the trigger
    -- gated by this flag so a locked/disabled dropdown cannot be re-enabled underneath.
    local dropdownEnabled = true
    local rawTriggerSetEnabled = trigger.SetEnabled
    function trigger:SetEnabled(enabled)
        rawTriggerSetEnabled(self, enabled == true and dropdownEnabled)
    end

    label = Widgets.CreateLabel(trigger, Fonts.SUBTITLE)
    label:SetJustifyH("CENTER")
    label:SetWordWrap(false)
    label:SetPoint("LEFT", Spacing.MEDIUM, 0)
    label:SetPoint("RIGHT", trigger, "RIGHT", -(Spacing.MEDIUM + Spacing.LARGE), 0)

    -- Line-drawn caret (locale fonts often lack wide-angle Unicode glyphs like ⌵).
    local caret = CreateFrame("Frame", nil, trigger)
    caret:SetSize(CARET_SIZE, CARET_SIZE)
    caret:SetPoint("RIGHT", -Spacing.MEDIUM, 0)
    local caretTip = DROPDOWN_CARET[2]
    for index = 1, 2 do
        local stroke = caret:CreateLine(nil, "ARTWORK")
        stroke:SetThickness(CARET_THICKNESS)
        stroke:SetColorTexture(Widgets.UnpackColor(Colors.Text.MUTED))
        stroke:SetSnapToPixelGrid(false)
        stroke:SetTexelSnappingBias(0)
        local outer = DROPDOWN_CARET[index == 1 and 1 or 3]
        local dx, dy = caretTip[1] - outer[1], caretTip[2] - outer[2]
        local extend = CARET_THICKNESS / 2 / math.sqrt(dx * dx + dy * dy)
        stroke:SetStartPoint("TOPLEFT", caret, outer[1], -outer[2])
        stroke:SetEndPoint("TOPLEFT", caret, caretTip[1] + dx * extend, -(caretTip[2] + dy * extend))
    end

    function dropdown:SetSelected(value)
        selectedValue = value
        ApplySelectedLabel()
        RefreshOptionSelection()
    end

    function dropdown:SetItems(nextItems)
        ApplyItems(nextItems)
    end

    ---When false, callers size the trigger with anchors or SetWidth; the popup still matches that width.
    ---@param enabled boolean
    function dropdown:SetAutoWidth(enabled)
        autoWidth = enabled == true
        ApplyItems(currentItems)
    end

    ---@param nextJustifyH string  "LEFT", "CENTER", or "RIGHT".
    function dropdown:SetJustifyH(nextJustifyH)
        justifyH = nextJustifyH
        label:SetJustifyH(nextJustifyH)
        DiscardMenu()
    end

    ---@param rows integer
    function dropdown:SetMaxVisibleRows(rows)
        assert(type(rows) == "number" and rows >= 1, "Bad maxVisibleRows")
        maxVisibleRows = math.floor(rows)
        DiscardMenu()
    end

    function dropdown:SetEnabled(enabled)
        dropdownEnabled = enabled == true
        trigger:SetEnabled(dropdownEnabled)
        -- Fade the outer frame; keep the trigger opaque so FeatureSection (or this call) does
        -- not stack DISABLED_ALPHA on both. Callers that unlock without RefreshContentInteractive
        -- still restore opacity here.
        trigger:SetAlpha(1)
        self:SetAlpha(dropdownEnabled and 1 or DISABLED_ALPHA)
        if not dropdownEnabled then
            CloseMenu()
        end
    end

    function dropdown:IsEnabled()
        return dropdownEnabled
    end

    ---Hides the popup. Safe when the menu has never been opened.
    function dropdown:Close()
        CloseMenu()
    end

    ApplyItems(items)
    return dropdown
end

---@class FontDropdown: Dropdown
---@field label FontString  Caption to the left of the trigger; callers may attach a pending clock.
---@field RefreshItems fun(self: FontDropdown)  Rebuilds the list from SharedMedia.

---Labeled dropdown of `default` plus LibSharedMedia fonts. Stretches to fill `parent`.
---@param parent Frame
---@param labelText string
---@param onSelect fun(fontId: string)
---@return FontDropdown
function Dropdown.CreateFont(parent, labelText, onSelect)
    local SharedMedia = ns.SharedMedia
    local nameLabel = Widgets.CreateLabel(parent, Fonts.BODY, labelText)
    nameLabel:SetJustifyH("LEFT")
    nameLabel:SetPoint("LEFT", parent, "LEFT")

    local function BuildItems()
        local items = {}
        for _, fontId in ipairs(SharedMedia.ListFontIds()) do
            items[#items + 1] = {
                value = fontId,
                text = fontId == SharedMedia.FONT_DEFAULT and L.COMMON_DEFAULT or fontId,
            }
        end
        return items
    end

    local dropdown = Dropdown.Create(parent, BuildItems(), onSelect) --[[@as FontDropdown]]
    dropdown.label = nameLabel
    dropdown:SetAutoWidth(false)
    dropdown:ClearAllPoints()
    dropdown:SetPoint("LEFT", nameLabel, "RIGHT", Spacing.LARGE, 0)
    dropdown:SetHeight(Sizes.CONTROL_HEIGHT)

    local function SyncWidth()
        local parentWidth = parent:GetWidth()
        if parentWidth <= 0 then
            return
        end
        local width = parentWidth - nameLabel:GetStringWidth() - Spacing.LARGE
        dropdown:SetWidth(math.max(width, Sizes.DROPDOWN_MIN_WIDTH))
    end
    parent:HookScript("OnSizeChanged", SyncWidth)
    SyncWidth()

    function dropdown:RefreshItems()
        self:SetItems(BuildItems())
    end

    SharedMedia.OnFontsRegistered(function()
        dropdown:RefreshItems()
    end)
    return dropdown
end

local STATUS_BAR_TEXTURE_LABELS = {
    flat = L.AURA_TRACKER_TEXTURE_FLAT,
    default = L.COMMON_DEFAULT,
    raid = L.AURA_TRACKER_TEXTURE_RAID,
}

---@class StatusBarTextureDropdown: Dropdown
---@field label FontString
---@field RefreshItems fun(self: StatusBarTextureDropdown)

---Labeled dropdown of built-in status-bar fills plus LibSharedMedia statusbars. Stretches to fill `parent`.
---@param parent Frame
---@param labelText string
---@param onSelect fun(textureId: string)
---@return StatusBarTextureDropdown
function Dropdown.CreateStatusBarTexture(parent, labelText, onSelect)
    local SharedMedia = ns.SharedMedia
    local nameLabel = Widgets.CreateLabel(parent, Fonts.BODY, labelText)
    nameLabel:SetJustifyH("LEFT")
    nameLabel:SetPoint("LEFT", parent, "LEFT")

    local function BuildItems()
        local items = {}
        for _, textureId in ipairs(SharedMedia.ListStatusBarTextureIds()) do
            items[#items + 1] = {
                value = textureId,
                text = STATUS_BAR_TEXTURE_LABELS[textureId] or textureId,
            }
        end
        return items
    end

    local dropdown = Dropdown.Create(parent, BuildItems(), onSelect) --[[@as StatusBarTextureDropdown]]
    dropdown.label = nameLabel
    dropdown:SetAutoWidth(false)
    dropdown:ClearAllPoints()
    dropdown:SetPoint("LEFT", nameLabel, "RIGHT", Spacing.LARGE, 0)
    dropdown:SetHeight(Sizes.CONTROL_HEIGHT)

    local function SyncWidth()
        local parentWidth = parent:GetWidth()
        if parentWidth <= 0 then
            return
        end
        local width = parentWidth - nameLabel:GetStringWidth() - Spacing.LARGE
        dropdown:SetWidth(math.max(width, Sizes.DROPDOWN_MIN_WIDTH))
    end
    parent:HookScript("OnSizeChanged", SyncWidth)
    SyncWidth()

    function dropdown:RefreshItems()
        self:SetItems(BuildItems())
    end

    SharedMedia.OnStatusBarsRegistered(function()
        dropdown:RefreshItems()
    end)
    return dropdown
end
