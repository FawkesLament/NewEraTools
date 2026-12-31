-- Tactical Note general settings tab: FeatureSection cards for large callout and scrolling preview options.
local _, ns = ...
local L = ns.L
local Theme = ns.Theme
local Checkbox = ns.Checkbox
local Dropdown = ns.Dropdown
local FeatureSection = ns.FeatureSection
local Layout = ns.Layout
local NumberStepper = ns.NumberStepper
local Slider = ns.Slider
local Widgets = ns.Widgets

local Fonts = Theme.Fonts
local Sizes = Theme.Sizes
local Spacing = Theme.Spacing

local TacticalNote = ns.Modules.Get("TacticalNote")
local Internals = ns.Modules.Internals("TacticalNote")

local SettingsTab = {}
Internals.SettingsTab = SettingsTab

local LEAD_TIME_DIGITS = 4

---@class TacticalNoteSettingsTab
---@field GetHeight fun(self: TacticalNoteSettingsTab): number
---@field Refresh fun(self: TacticalNoteSettingsTab)

---Builds the General Settings tab inside `container` using FeatureSection cards.
---@param container Frame
---@return TacticalNoteSettingsTab
function SettingsTab.Build(container)
    local refreshing = false

    local stack = Layout.Stack(container, {
        paddingX = 0,
        paddingY = Spacing.SMALL,
        spacing = Spacing.MEDIUM,
    })

    local calloutCard = FeatureSection.Create(stack, {
        title = L.CALLOUT_TITLE,
        enabled = TacticalNote:IsCalloutEnabled(),
        onEnabledChanged = function(enabled)
            if not refreshing then
                TacticalNote:SetCalloutEnabled(enabled)
            end
        end,
    })
    local moreSettingsButton =
        Widgets.CreateMoreSettingsButton(calloutCard, "boss_alert", L.BOSS_ALERT_MORE_SETTINGS_TOOLTIP)
    calloutCard:SetHeaderAction(moreSettingsButton)

    local calloutStack = Layout.Stack(calloutCard.content, {
        paddingX = 0,
        paddingY = 0,
        spacing = Spacing.SMALL,
    })

    local leadRow = calloutStack:AddRow(Sizes.CONTROL_ROW_HEIGHT)
    local leadLabel = Widgets.CreateLabel(leadRow, Fonts.BODY, L.TACTICAL_NOTE_DEFAULT_LEAD_TIME)
    leadLabel:SetJustifyH("LEFT")
    leadLabel:SetWordWrap(false)
    leadLabel:SetPoint("LEFT", leadRow, "LEFT")

    local leadTimeBox = Widgets.CreateNumberBox(leadRow, LEAD_TIME_DIGITS, { decimal = true })
    leadTimeBox:SetPoint("LEFT", leadLabel, "RIGHT", Spacing.MEDIUM, 0)
    leadTimeBox:SetText(TacticalNote.FormatLeadTime(TacticalNote:GetDefaultLeadTime()))

    local leadUnitLabel = Widgets.CreateLabel(leadRow, Fonts.BODY, L.SECONDS_SUFFIX)
    leadUnitLabel:SetJustifyH("LEFT")
    leadUnitLabel:SetWordWrap(false)
    leadUnitLabel:SetPoint("LEFT", leadTimeBox, "RIGHT", Spacing.TINY, 0)

    local function CommitLeadTime()
        local _, currentValue = TacticalNote:SetDefaultLeadTime(leadTimeBox:GetText())
        leadTimeBox:SetText(TacticalNote.FormatLeadTime(currentValue))
    end
    leadTimeBox:HookScript("OnEnterPressed", CommitLeadTime)
    leadTimeBox:HookScript("OnEditFocusLost", CommitLeadTime)

    calloutCard:SetContentHeight(calloutStack:GetHeight())
    calloutCard:RefreshContentInteractive()

    local previewCard = FeatureSection.Create(stack, {
        title = L.TACTICAL_NOTE_SETTINGS_PREVIEW_TITLE,
        enabled = TacticalNote:IsPreviewEnabled(),
        onEnabledChanged = function(enabled)
            if not refreshing then
                TacticalNote:SetPreviewEnabled(enabled)
            end
        end,
    })

    local previewStack = Layout.Stack(previewCard.content, {
        paddingX = 0,
        paddingY = 0,
        spacing = Spacing.SMALL,
    })

    -- Row 1: Content settings (max visible lines + only show mine).
    local contentRow = previewStack:AddRow(Sizes.CONTROL_ROW_HEIGHT)
    local maxLinesCell, onlyMineCell = Layout.SplitRow(contentRow, Spacing.MEDIUM)

    local maxLinesLabel = Widgets.CreateLabel(maxLinesCell, Fonts.BODY, L.TACTICAL_NOTE_SETTINGS_PREVIEW_MAX_LINES)
    maxLinesLabel:SetJustifyH("LEFT")
    maxLinesLabel:SetWordWrap(false)
    local maxLinesStepper = NumberStepper.Create(
        maxLinesCell,
        TacticalNote.PREVIEW_MAX_LINES_MIN,
        TacticalNote.PREVIEW_MAX_LINES_MAX,
        1,
        function(value)
            if not refreshing then
                TacticalNote:SetPreviewMaxLines(value)
            end
        end
    )
    maxLinesStepper:SetValue(TacticalNote:GetPreviewMaxLines())
    Layout.Row(maxLinesCell, { maxLinesLabel, maxLinesStepper }, Spacing.MEDIUM)

    local onlyMineBox = Checkbox.Create(onlyMineCell)
    onlyMineBox:SetChecked(TacticalNote:IsPreviewOnlyMine())
    local onlyMineLabel = Widgets.CreateLabel(onlyMineCell, Fonts.BODY, L.TACTICAL_NOTE_SETTINGS_PREVIEW_ONLY_MINE)
    onlyMineLabel:SetJustifyH("LEFT")
    onlyMineLabel:SetWordWrap(false)
    Layout.Row(onlyMineCell, { onlyMineBox, onlyMineLabel }, Spacing.SMALL)
    onlyMineBox:SetHitRectInsets(0, -(onlyMineLabel:GetStringWidth() + Spacing.SMALL), 0, 0)
    onlyMineBox:SetScript("OnClick", function(self)
        if not refreshing then
            TacticalNote:SetPreviewOnlyMine(self:GetChecked())
            self:SetChecked(TacticalNote:IsPreviewOnlyMine())
        end
    end)

    -- Row 2: Persistence (always show out of combat inside raid).
    local persistRow = previewStack:AddRow(Sizes.CONTROL_ROW_HEIGHT)
    local alwaysShowBox = Checkbox.Create(persistRow)
    alwaysShowBox:SetChecked(TacticalNote:IsPreviewAlwaysShowInRaid())
    local alwaysShowLabel =
        Widgets.CreateLabel(persistRow, Fonts.BODY, L.TACTICAL_NOTE_SETTINGS_PREVIEW_ALWAYS_SHOW_IN_RAID)
    alwaysShowLabel:SetJustifyH("LEFT")
    alwaysShowLabel:SetWordWrap(false)
    Layout.Row(persistRow, { alwaysShowBox, alwaysShowLabel }, Spacing.SMALL)
    alwaysShowBox:SetHitRectInsets(0, -(alwaysShowLabel:GetStringWidth() + Spacing.SMALL), 0, 0)
    alwaysShowBox:SetScript("OnClick", function(self)
        if not refreshing then
            TacticalNote:SetPreviewAlwaysShowInRaid(self:GetChecked())
            self:SetChecked(TacticalNote:IsPreviewAlwaysShowInRaid())
        end
    end)
    alwaysShowBox:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L.TACTICAL_NOTE_SETTINGS_PREVIEW_ALWAYS_SHOW_IN_RAID_TOOLTIP)
        GameTooltip:Show()
    end)
    alwaysShowBox:HookScript("OnLeave", function()
        GameTooltip:Hide()
    end)

    -- Row 3: Dimensions (row width + row height).
    local sizeRow = previewStack:AddRow(Sizes.CONTROL_ROW_HEIGHT)
    local rowWidthCell, rowHeightCell = Layout.SplitRow(sizeRow, Spacing.MEDIUM)

    local rowWidthLabel = Widgets.CreateLabel(rowWidthCell, Fonts.BODY, L.TACTICAL_NOTE_SETTINGS_PREVIEW_ROW_WIDTH)
    rowWidthLabel:SetJustifyH("LEFT")
    local rowWidthSlider = Slider.Create(
        rowWidthCell,
        TacticalNote.PREVIEW_ROW_WIDTH_MIN,
        TacticalNote.PREVIEW_ROW_WIDTH_MAX,
        TacticalNote.PREVIEW_ROW_WIDTH_STEP
    )
    rowWidthSlider:SetValue(TacticalNote:GetPreviewRowWidth())
    rowWidthSlider:SetScript("OnValueChanged", function(_, rawValue)
        if not refreshing then
            TacticalNote:SetPreviewRowWidth(rawValue)
            rowWidthSlider:SetValue(TacticalNote:GetPreviewRowWidth())
        end
    end)
    Layout.PlaceSlider(rowWidthCell, rowWidthLabel, rowWidthSlider)

    local rowHeightLabel = Widgets.CreateLabel(rowHeightCell, Fonts.BODY, L.TACTICAL_NOTE_SETTINGS_PREVIEW_ROW_HEIGHT)
    rowHeightLabel:SetJustifyH("LEFT")
    local rowHeightSlider = Slider.Create(
        rowHeightCell,
        TacticalNote.PREVIEW_ROW_HEIGHT_MIN,
        TacticalNote.PREVIEW_ROW_HEIGHT_MAX,
        TacticalNote.PREVIEW_ROW_HEIGHT_STEP
    )
    rowHeightSlider:SetValue(TacticalNote:GetPreviewRowHeight())
    rowHeightSlider:SetScript("OnValueChanged", function(_, rawValue)
        if not refreshing then
            TacticalNote:SetPreviewRowHeight(rawValue)
            rowHeightSlider:SetValue(TacticalNote:GetPreviewRowHeight())
        end
    end)
    Layout.PlaceSlider(rowHeightCell, rowHeightLabel, rowHeightSlider)

    -- Row 3: Typography (body font + unified font size).
    local fontRow = previewStack:AddRow(Sizes.CONTROL_ROW_HEIGHT)
    local fontCell, fontSizeCell = Layout.SplitRow(fontRow, Spacing.MEDIUM)

    local fontDropdown
    fontDropdown = Dropdown.CreateFont(fontCell, L.COMMON_FONT, function(font)
        if not refreshing then
            TacticalNote:SetPreviewFont(font)
            fontDropdown:SetSelected(TacticalNote:GetPreviewFont())
        end
    end)
    fontDropdown:SetSelected(TacticalNote:GetPreviewFont())

    local fontSizeLabel = Widgets.CreateLabel(fontSizeCell, Fonts.BODY, L.COMMON_FONT_SIZE)
    fontSizeLabel:SetJustifyH("LEFT")
    local fontSizeSlider = Slider.Create(
        fontSizeCell,
        TacticalNote.PREVIEW_FONT_SIZE_MIN,
        TacticalNote.PREVIEW_FONT_SIZE_MAX,
        TacticalNote.PREVIEW_FONT_SIZE_STEP
    )
    fontSizeSlider:SetValue(TacticalNote:GetPreviewFontSize())
    fontSizeSlider:SetScript("OnValueChanged", function(_, rawValue)
        if not refreshing then
            TacticalNote:SetPreviewFontSize(rawValue)
            fontSizeSlider:SetValue(TacticalNote:GetPreviewFontSize())
        end
    end)
    Layout.PlaceSlider(fontSizeCell, fontSizeLabel, fontSizeSlider)

    -- Row 4: Readability (background opacity + text outline).
    local styleRow = previewStack:AddRow(Sizes.CONTROL_ROW_HEIGHT)
    local bgOpacityCell, fontOutlineCell = Layout.SplitRow(styleRow, Spacing.MEDIUM)

    local bgOpacityLabel = Widgets.CreateLabel(bgOpacityCell, Fonts.BODY, L.TACTICAL_NOTE_SETTINGS_PREVIEW_BG_OPACITY)
    bgOpacityLabel:SetJustifyH("LEFT")
    local bgOpacitySlider = Slider.Create(
        bgOpacityCell,
        TacticalNote.PREVIEW_BG_OPACITY_MIN,
        TacticalNote.PREVIEW_BG_OPACITY_MAX,
        TacticalNote.PREVIEW_BG_OPACITY_STEP,
        { percentage = true }
    )
    bgOpacitySlider:SetValue(TacticalNote:GetPreviewBgOpacity())
    bgOpacitySlider:SetScript("OnValueChanged", function(_, rawValue)
        if not refreshing then
            TacticalNote:SetPreviewBgOpacity(rawValue)
            bgOpacitySlider:SetValue(TacticalNote:GetPreviewBgOpacity())
        end
    end)
    Layout.PlaceSlider(bgOpacityCell, bgOpacityLabel, bgOpacitySlider)

    local fontOutlineBox = Checkbox.Create(fontOutlineCell)
    fontOutlineBox:SetChecked(TacticalNote:IsPreviewFontOutline())
    local fontOutlineLabel =
        Widgets.CreateLabel(fontOutlineCell, Fonts.BODY, L.TACTICAL_NOTE_SETTINGS_PREVIEW_FONT_OUTLINE)
    fontOutlineLabel:SetJustifyH("LEFT")
    fontOutlineLabel:SetWordWrap(false)
    Layout.Row(fontOutlineCell, { fontOutlineBox, fontOutlineLabel }, Spacing.SMALL)
    fontOutlineBox:SetHitRectInsets(0, -(fontOutlineLabel:GetStringWidth() + Spacing.SMALL), 0, 0)
    fontOutlineBox:SetScript("OnClick", function(self)
        if not refreshing then
            TacticalNote:SetPreviewFontOutline(self:GetChecked())
            self:SetChecked(TacticalNote:IsPreviewFontOutline())
        end
    end)

    ns.SharedMedia.OnFontsRegistered(function()
        fontDropdown:RefreshItems()
        fontDropdown:SetSelected(TacticalNote:GetPreviewFont())
    end)

    previewCard:SetContentHeight(previewStack:GetHeight())
    previewCard:RefreshContentInteractive()

    ---@type TacticalNoteSettingsTab
    local instance = {}

    local resetPreviewButton = Widgets.CreateTextButton(previewCard, L.COMMON_RESTORE_DEFAULTS, function()
        TacticalNote:ResetPreviewSettings()
        instance:Refresh()
    end)
    previewCard:SetHeaderAction(resetPreviewButton)

    instance.GetHeight = function(_)
        return stack:GetHeight()
    end

    instance.Refresh = function(_)
        refreshing = true
        calloutCard:SetEnabled(TacticalNote:IsCalloutEnabled())
        previewCard:SetEnabled(TacticalNote:IsPreviewEnabled())
        leadTimeBox:SetText(TacticalNote.FormatLeadTime(TacticalNote:GetDefaultLeadTime()))
        maxLinesStepper:SetValue(TacticalNote:GetPreviewMaxLines())
        onlyMineBox:SetChecked(TacticalNote:IsPreviewOnlyMine())
        alwaysShowBox:SetChecked(TacticalNote:IsPreviewAlwaysShowInRaid())
        rowWidthSlider:SetValue(TacticalNote:GetPreviewRowWidth())
        rowHeightSlider:SetValue(TacticalNote:GetPreviewRowHeight())
        fontDropdown:RefreshItems()
        fontDropdown:SetSelected(TacticalNote:GetPreviewFont())
        fontSizeSlider:SetValue(TacticalNote:GetPreviewFontSize())
        bgOpacitySlider:SetValue(TacticalNote:GetPreviewBgOpacity())
        fontOutlineBox:SetChecked(TacticalNote:IsPreviewFontOutline())
        refreshing = false
    end

    return instance
end
