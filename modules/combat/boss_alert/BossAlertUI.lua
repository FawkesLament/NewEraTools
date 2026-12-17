local _, ns = ...
local L = ns.L
local Theme = ns.Theme
local Util = ns.Util
local ColorSwatch = ns.ColorSwatch
local Dropdown = ns.Dropdown
local FeatureSection = ns.FeatureSection
local Layout = ns.Layout
local Slider = ns.Slider
local Checkbox = ns.Checkbox
local Widgets = ns.Widgets

local Fonts = Theme.Fonts
local Sizes = Theme.Sizes
local Spacing = Theme.Spacing

local BossAlert = ns.Modules.Get("BossAlert")

local PREVIEW_MEMBER_COUNT = 10
local PREVIEW_COLUMNS = 2
local PREVIEW_GAP = 12

local RAID_FRAME_HIGHLIGHT_PREVIEW_KEY = "PREVIEW"
local RAID_FRAME_HIGHLIGHT_PREVIEW_PRIORITY = 999
local RAID_FRAME_HIGHLIGHT_PREVIEW_MIN_COUNT = 3
local RAID_FRAME_HIGHLIGHT_PREVIEW_MAX_COUNT = 5

---@type DebuffMonitor|nil
local previewMonitor
local syncPreviewButton
local raidFrameHighlightPreviewing = false
local syncHighlightPreviewButton
local previewListenersRegistered = false

local function ApplyCalloutAppearance()
    ns.CalloutMessage.SetAppearance(BossAlert:GetCalloutAppearance())
end

local function ApplyDebuffMonitorAppearance()
    ns.DebuffMonitor.SetGlobalAppearance(BossAlert:GetDebuffMonitorAppearance())
end

local function ApplyRaidFrameHighlightStyle()
    if ns.RaidFrameHighlightManager then
        ns.RaidFrameHighlightManager.RefreshAllStyles()
    end
end

local function StopRaidFrameHighlightPreview()
    if not raidFrameHighlightPreviewing then
        return
    end
    raidFrameHighlightPreviewing = false
    if ns.RaidFrameHighlightManager then
        ns.RaidFrameHighlightManager.ClearByKey(RAID_FRAME_HIGHLIGHT_PREVIEW_KEY)
    end
    if syncHighlightPreviewButton then
        syncHighlightPreviewButton()
    end
end

local function StartRaidFrameHighlightPreview()
    if not ns.Api.Group.IsInRaid() then
        Util.Print(L.BOSS_ALERT_RAID_FRAME_HIGHLIGHT_PREVIEW_NOT_IN_RAID)
        return
    end
    local manager = ns.RaidFrameHighlightManager
    if not manager then
        Util.Print(L.BOSS_ALERT_RAID_FRAME_HIGHLIGHT_PREVIEW_NO_FRAMES)
        return
    end
    local candidates = {}
    local memberCount = ns.Api.Group.GetNumMembers()
    for index = 1, memberCount do
        local unit = "raid" .. index
        local frame = manager.GetUnitFrame(unit)
        if frame and frame.IsVisible and frame:IsVisible() then
            candidates[#candidates + 1] = unit
        end
    end
    if #candidates == 0 then
        Util.Print(L.BOSS_ALERT_RAID_FRAME_HIGHLIGHT_PREVIEW_NO_FRAMES)
        return
    end
    for i = #candidates, 2, -1 do
        local j = math.random(1, i)
        candidates[i], candidates[j] = candidates[j], candidates[i]
    end
    local targetCount = math.min(
        math.random(RAID_FRAME_HIGHLIGHT_PREVIEW_MIN_COUNT, RAID_FRAME_HIGHLIGHT_PREVIEW_MAX_COUNT),
        #candidates
    )
    local highlighted = 0
    for i = 1, targetCount do
        if
            manager.HighlightUnit(candidates[i], RAID_FRAME_HIGHLIGHT_PREVIEW_KEY, {
                priority = RAID_FRAME_HIGHLIGHT_PREVIEW_PRIORITY,
            })
        then
            highlighted = highlighted + 1
        end
    end
    if highlighted == 0 then
        Util.Print(L.BOSS_ALERT_RAID_FRAME_HIGHLIGHT_PREVIEW_NO_FRAMES)
        return
    end
    raidFrameHighlightPreviewing = true
    if syncHighlightPreviewButton then
        syncHighlightPreviewButton()
    end
end

local function AnchorPreviewMonitor(monitor)
    monitor.root:ClearAllPoints()
    local getFrame = ns.MainPanel and ns.MainPanel.GetFrame
    local mainPanel = getFrame and ns.MainPanel:GetFrame()
    if mainPanel then
        monitor.root:SetPoint("TOPLEFT", mainPanel, "TOPRIGHT", PREVIEW_GAP, 0)
        return
    end
    monitor.root:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
end

local function EnsurePreviewMonitor()
    if previewMonitor then
        return previewMonitor
    end
    previewMonitor = ns.DebuffMonitor.Create({
        name = ns.ADDON_NAME .. "BossAlertDebuffMonitorPreview",
        splitBy = ns.DebuffMonitor.SPLIT_BY_PLAYER,
        columns = PREVIEW_COLUMNS,
        collapseEmpty = false,
        displayMode = ns.DebuffMonitor.DISPLAY_STACKS,
        slotKey = "preview",
        showSubgroupHeaders = false,
        showTitle = false,
        spark = true,
        maxStacks = 10,
    })
    return previewMonitor
end

local function SyncPreviewMonitor()
    if BossAlert:IsDebuffMonitorPreviewing() then
        local monitor = EnsurePreviewMonitor()
        local members = ns.DebuffMonitor.BuildPreviewMembers(PREVIEW_MEMBER_COUNT)
        local values = ns.DebuffMonitor.PreviewValues(members, ns.DebuffMonitor.DISPLAY_STACKS)
        AnchorPreviewMonitor(monitor)
        monitor:Apply(members, { live = false, values = values })
        monitor.root:Show()
        monitor.root:Raise()
    elseif previewMonitor then
        previewMonitor:Apply({}, { live = false })
        previewMonitor.root:Hide()
    end
    if syncPreviewButton then
        syncPreviewButton()
    end
end

local function RegisterPreviewAutoStop()
    if previewListenersRegistered then
        return
    end
    previewListenersRegistered = true
    ns.Api.Combat.OnEnter(function()
        BossAlert:SetDebuffMonitorPreviewing(false)
        StopRaidFrameHighlightPreview()
    end)
    ns.Api.Group.OnRosterChanged(function()
        if not ns.Api.Group.IsInRaid() then
            StopRaidFrameHighlightPreview()
        end
    end)
    if ns.LayoutEditor and ns.LayoutEditor.OnEditingChanged then
        ns.LayoutEditor.OnEditingChanged(function(editing)
            if editing then
                BossAlert:SetDebuffMonitorPreviewing(false)
            end
        end)
    end
end

---Fills the feature body. Returns the content height.
---@param content Frame
---@return number
local function BuildContent(content)
    local body = Layout.Stack(content, {
        paddingX = Spacing.SMALL,
        paddingY = Spacing.SMALL,
        spacing = Spacing.MEDIUM,
    })

    local callout = FeatureSection.Create(body, {
        title = L.CALLOUT_TITLE,
        toggle = false,
        divider = true,
    })
    local calloutSubtitle =
        Widgets.CreateLabel(callout.titleLabel:GetParent(), Fonts.SMALL_MUTED, L.BOSS_ALERT_CALLOUT_SUBTITLE)
    calloutSubtitle:SetJustifyH("LEFT")
    calloutSubtitle:SetPoint("LEFT", callout.titleLabel, "RIGHT", Spacing.MEDIUM, 0)
    local calloutBody = Layout.Stack(callout.content, { paddingY = Spacing.SMALL, spacing = Spacing.SMALL })

    local scaleRow = calloutBody:AddRow(Sizes.CONTROL_ROW_HEIGHT)
    local scaleLabel = Widgets.CreateLabel(scaleRow, Fonts.BODY, L.COMMON_SCALE)
    local scaleSlider = Slider.Create(
        scaleRow,
        BossAlert.CALLOUT_SCALE_MIN,
        BossAlert.CALLOUT_SCALE_MAX,
        BossAlert.CALLOUT_SCALE_STEP,
        { percentage = true }
    )
    scaleSlider:SetValue(BossAlert:GetCalloutScale())
    scaleSlider:SetScript("OnValueChanged", function(_, rawValue)
        BossAlert:SetCalloutScale(rawValue)
    end)
    Layout.PlaceSlider(scaleRow, scaleLabel, scaleSlider)

    local fontRow = calloutBody:AddRow(Sizes.CONTROL_ROW_HEIGHT)
    local fontCell, fontColorCell = Layout.SplitRow(fontRow, Spacing.MEDIUM)
    local alertFontDropdown
    alertFontDropdown = Dropdown.CreateFont(fontCell, L.BOSS_ALERT_CALLOUT_ALERT_FONT, function(font)
        BossAlert:SetCalloutAlertFont(font)
        alertFontDropdown:SetSelected(font)
    end)
    alertFontDropdown:SetSelected(BossAlert:GetCalloutAlertFont())

    local alertFontColorLabel = Widgets.CreateLabel(fontColorCell, Fonts.BODY, L.BOSS_ALERT_CALLOUT_ALERT_FONT_COLOR)
    alertFontColorLabel:SetJustifyH("LEFT")
    local alertFontColorSwatch
    alertFontColorSwatch = ColorSwatch.Create(fontColorCell, BossAlert:GetCalloutAlertFontColor(), function(color)
        BossAlert:SetCalloutAlertFontColor(color)
        alertFontColorSwatch:SetColor(BossAlert:GetCalloutAlertFontColor())
    end)
    Layout.Row(fontColorCell, { alertFontColorLabel, alertFontColorSwatch }, Spacing.LARGE)

    local countdownFontSizeRow = calloutBody:AddRow(Sizes.CONTROL_ROW_HEIGHT)
    local countdownFontSizeLabel =
        Widgets.CreateLabel(countdownFontSizeRow, Fonts.BODY, L.BOSS_ALERT_CALLOUT_COUNTDOWN_FONT_SIZE)
    local countdownFontSizeSlider = Slider.Create(
        countdownFontSizeRow,
        BossAlert.CALLOUT_COUNTDOWN_FONT_SIZE_MIN,
        BossAlert.CALLOUT_COUNTDOWN_FONT_SIZE_MAX,
        BossAlert.CALLOUT_COUNTDOWN_FONT_SIZE_STEP
    )
    countdownFontSizeSlider:SetValue(BossAlert:GetCalloutCountdownFontSize())
    countdownFontSizeSlider:SetScript("OnValueChanged", function(_, rawValue)
        BossAlert:SetCalloutCountdownFontSize(rawValue)
    end)
    Layout.PlaceSlider(countdownFontSizeRow, countdownFontSizeLabel, countdownFontSizeSlider)

    local ttsRow = calloutBody:AddRow(Sizes.CONTROL_ROW_HEIGHT)
    local ttsBox = Checkbox.Create(ttsRow)
    ttsBox:SetChecked(BossAlert:IsCalloutTtsEnabled())
    local ttsLabel = Widgets.CreateLabel(ttsRow, Fonts.BODY, L.BOSS_ALERT_CALLOUT_TTS)
    ttsLabel:SetJustifyH("LEFT")
    ttsLabel:SetWordWrap(false)
    Layout.Row(ttsRow, { ttsBox, ttsLabel }, Spacing.SMALL)
    ttsBox:SetHitRectInsets(0, -(ttsLabel:GetStringWidth() + Spacing.SMALL), 0, 0)

    local ttsDialogWarning
    local function SyncTtsDialogWarning()
        ttsDialogWarning:SetShown(BossAlert:IsCalloutTtsEnabled() and not ns.Api.Speech.IsDialogSoundEnabled())
    end
    ttsDialogWarning = Widgets.CreateTextButton(ttsRow, L.BOSS_ALERT_CALLOUT_TTS_DIALOG_OFF, function()
        ns.Api.Speech.EnableDialogSound()
        SyncTtsDialogWarning()
    end, Fonts.LINK_DANGER)
    ttsDialogWarning:SetPoint("LEFT", ttsLabel, "RIGHT", Spacing.MEDIUM, 0)

    ttsBox:SetScript("OnClick", function(self)
        BossAlert:SetCalloutTtsEnabled(self:GetChecked())
        self:SetChecked(BossAlert:IsCalloutTtsEnabled())
        SyncTtsDialogWarning()
    end)

    content:HookScript("OnShow", SyncTtsDialogWarning)
    SyncTtsDialogWarning()

    ns.SharedMedia.OnFontsRegistered(function()
        alertFontDropdown:RefreshItems()
        alertFontDropdown:SetSelected(BossAlert:GetCalloutAlertFont())
        ApplyCalloutAppearance()
    end)

    local resetButton = Widgets.CreateTextButton(callout, L.COMMON_RESTORE_DEFAULTS, function()
        BossAlert:ResetCalloutAppearance()
        scaleSlider:SetValue(BossAlert:GetCalloutScale())
        countdownFontSizeSlider:SetValue(BossAlert:GetCalloutCountdownFontSize())
        alertFontDropdown:RefreshItems()
        alertFontDropdown:SetSelected(BossAlert:GetCalloutAlertFont())
        alertFontColorSwatch:SetColor(BossAlert:GetCalloutAlertFontColor())
    end)
    callout:SetHeaderAction(resetButton)

    callout:SetContentHeight(calloutBody:GetHeight())

    local debuffMonitor = FeatureSection.Create(body, {
        title = L.BOSS_ALERT_DEBUFF_MONITOR,
        toggle = false,
        divider = true,
    })
    local monitorBody = Layout.Stack(debuffMonitor.content, { paddingY = Spacing.SMALL, spacing = Spacing.SMALL })

    local rowHeightRow = monitorBody:AddRow(Sizes.CONTROL_ROW_HEIGHT)
    local rowHeightCell, rowGapCell = Layout.SplitRow(rowHeightRow, Spacing.MEDIUM)
    local rowHeightLabel = Widgets.CreateLabel(rowHeightCell, Fonts.BODY, L.BOSS_ALERT_DEBUFF_MONITOR_ROW_HEIGHT)
    rowHeightLabel:SetJustifyH("LEFT")
    local rowHeightSlider = Slider.Create(
        rowHeightCell,
        BossAlert.DEBUFF_MONITOR_ROW_HEIGHT_MIN,
        BossAlert.DEBUFF_MONITOR_ROW_HEIGHT_MAX,
        BossAlert.DEBUFF_MONITOR_ROW_HEIGHT_STEP
    )
    rowHeightSlider:SetValue(BossAlert:GetDebuffMonitorRowHeight())
    rowHeightSlider:SetScript("OnValueChanged", function(_, rawValue)
        BossAlert:SetDebuffMonitorRowHeight(rawValue)
        rowHeightSlider:SetValue(BossAlert:GetDebuffMonitorRowHeight())
    end)
    Layout.PlaceSlider(rowHeightCell, rowHeightLabel, rowHeightSlider)

    local rowGapLabel = Widgets.CreateLabel(rowGapCell, Fonts.BODY, L.BOSS_ALERT_DEBUFF_MONITOR_ROW_GAP)
    rowGapLabel:SetJustifyH("LEFT")
    local rowGapSlider = Slider.Create(
        rowGapCell,
        BossAlert.DEBUFF_MONITOR_ROW_GAP_MIN,
        BossAlert.DEBUFF_MONITOR_ROW_GAP_MAX,
        BossAlert.DEBUFF_MONITOR_ROW_GAP_STEP
    )
    rowGapSlider:SetValue(BossAlert:GetDebuffMonitorRowGap())
    rowGapSlider:SetScript("OnValueChanged", function(_, rawValue)
        BossAlert:SetDebuffMonitorRowGap(rawValue)
        rowGapSlider:SetValue(BossAlert:GetDebuffMonitorRowGap())
    end)
    Layout.PlaceSlider(rowGapCell, rowGapLabel, rowGapSlider)

    local columnRow = monitorBody:AddRow(Sizes.CONTROL_ROW_HEIGHT)
    local nameColumnWidthCell, columnGapCell = Layout.SplitRow(columnRow, Spacing.MEDIUM)
    local nameColumnWidthLabel =
        Widgets.CreateLabel(nameColumnWidthCell, Fonts.BODY, L.BOSS_ALERT_DEBUFF_MONITOR_NAME_COLUMN_WIDTH)
    nameColumnWidthLabel:SetJustifyH("LEFT")
    local nameColumnWidthSlider = Slider.Create(
        nameColumnWidthCell,
        BossAlert.DEBUFF_MONITOR_NAME_COLUMN_WIDTH_MIN,
        BossAlert.DEBUFF_MONITOR_NAME_COLUMN_WIDTH_MAX,
        BossAlert.DEBUFF_MONITOR_NAME_COLUMN_WIDTH_STEP
    )
    nameColumnWidthSlider:SetValue(BossAlert:GetDebuffMonitorNameColumnWidth())
    nameColumnWidthSlider:SetScript("OnValueChanged", function(_, rawValue)
        BossAlert:SetDebuffMonitorNameColumnWidth(rawValue)
        nameColumnWidthSlider:SetValue(BossAlert:GetDebuffMonitorNameColumnWidth())
    end)
    Layout.PlaceSlider(nameColumnWidthCell, nameColumnWidthLabel, nameColumnWidthSlider)

    local columnGapLabel = Widgets.CreateLabel(columnGapCell, Fonts.BODY, L.BOSS_ALERT_DEBUFF_MONITOR_COLUMN_GAP)
    columnGapLabel:SetJustifyH("LEFT")
    local columnGapSlider = Slider.Create(
        columnGapCell,
        BossAlert.DEBUFF_MONITOR_COLUMN_GAP_MIN,
        BossAlert.DEBUFF_MONITOR_COLUMN_GAP_MAX,
        BossAlert.DEBUFF_MONITOR_COLUMN_GAP_STEP
    )
    columnGapSlider:SetValue(BossAlert:GetDebuffMonitorColumnGap())
    columnGapSlider:SetScript("OnValueChanged", function(_, rawValue)
        BossAlert:SetDebuffMonitorColumnGap(rawValue)
        columnGapSlider:SetValue(BossAlert:GetDebuffMonitorColumnGap())
    end)
    Layout.PlaceSlider(columnGapCell, columnGapLabel, columnGapSlider)

    local monitorFontRow = monitorBody:AddRow(Sizes.CONTROL_ROW_HEIGHT)
    local nameFontCell, valueFontCell = Layout.SplitRow(monitorFontRow, Spacing.MEDIUM)
    local nameFontLabel = Widgets.CreateLabel(nameFontCell, Fonts.BODY, L.BOSS_ALERT_DEBUFF_MONITOR_NAME_FONT_SIZE)
    nameFontLabel:SetJustifyH("LEFT")
    local nameFontSlider = Slider.Create(
        nameFontCell,
        BossAlert.DEBUFF_MONITOR_NAME_FONT_SIZE_MIN,
        BossAlert.DEBUFF_MONITOR_NAME_FONT_SIZE_MAX,
        BossAlert.DEBUFF_MONITOR_NAME_FONT_SIZE_STEP
    )
    nameFontSlider:SetValue(BossAlert:GetDebuffMonitorNameFontSize())
    nameFontSlider:SetScript("OnValueChanged", function(_, rawValue)
        BossAlert:SetDebuffMonitorNameFontSize(rawValue)
        nameFontSlider:SetValue(BossAlert:GetDebuffMonitorNameFontSize())
    end)
    Layout.PlaceSlider(nameFontCell, nameFontLabel, nameFontSlider)

    local valueFontLabel = Widgets.CreateLabel(valueFontCell, Fonts.BODY, L.BOSS_ALERT_DEBUFF_MONITOR_VALUE_FONT_SIZE)
    valueFontLabel:SetJustifyH("LEFT")
    local valueFontSlider = Slider.Create(
        valueFontCell,
        BossAlert.DEBUFF_MONITOR_VALUE_FONT_SIZE_MIN,
        BossAlert.DEBUFF_MONITOR_VALUE_FONT_SIZE_MAX,
        BossAlert.DEBUFF_MONITOR_VALUE_FONT_SIZE_STEP
    )
    valueFontSlider:SetValue(BossAlert:GetDebuffMonitorValueFontSize())
    valueFontSlider:SetScript("OnValueChanged", function(_, rawValue)
        BossAlert:SetDebuffMonitorValueFontSize(rawValue)
        valueFontSlider:SetValue(BossAlert:GetDebuffMonitorValueFontSize())
    end)
    Layout.PlaceSlider(valueFontCell, valueFontLabel, valueFontSlider)

    local opacityRow = monitorBody:AddRow(Sizes.CONTROL_ROW_HEIGHT)
    local backgroundCell, barOpacityCell = Layout.SplitRow(opacityRow, Spacing.MEDIUM)
    local backgroundOpacityLabel =
        Widgets.CreateLabel(backgroundCell, Fonts.BODY, L.BOSS_ALERT_DEBUFF_MONITOR_BACKGROUND_OPACITY)
    backgroundOpacityLabel:SetJustifyH("LEFT")
    local backgroundOpacitySlider = Slider.Create(
        backgroundCell,
        BossAlert.DEBUFF_MONITOR_BACKGROUND_OPACITY_MIN,
        BossAlert.DEBUFF_MONITOR_BACKGROUND_OPACITY_MAX,
        BossAlert.DEBUFF_MONITOR_BACKGROUND_OPACITY_STEP,
        { percentage = true }
    )
    backgroundOpacitySlider:SetValue(BossAlert:GetDebuffMonitorBackgroundOpacity())
    backgroundOpacitySlider:SetScript("OnValueChanged", function(_, rawValue)
        BossAlert:SetDebuffMonitorBackgroundOpacity(rawValue)
        backgroundOpacitySlider:SetValue(BossAlert:GetDebuffMonitorBackgroundOpacity())
    end)
    Layout.PlaceSlider(backgroundCell, backgroundOpacityLabel, backgroundOpacitySlider)

    local barOpacityLabel = Widgets.CreateLabel(barOpacityCell, Fonts.BODY, L.BOSS_ALERT_DEBUFF_MONITOR_BAR_OPACITY)
    barOpacityLabel:SetJustifyH("LEFT")
    local barOpacitySlider = Slider.Create(
        barOpacityCell,
        BossAlert.DEBUFF_MONITOR_BAR_OPACITY_MIN,
        BossAlert.DEBUFF_MONITOR_BAR_OPACITY_MAX,
        BossAlert.DEBUFF_MONITOR_BAR_OPACITY_STEP,
        { percentage = true }
    )
    barOpacitySlider:SetValue(BossAlert:GetDebuffMonitorBarOpacity())
    barOpacitySlider:SetScript("OnValueChanged", function(_, rawValue)
        BossAlert:SetDebuffMonitorBarOpacity(rawValue)
        barOpacitySlider:SetValue(BossAlert:GetDebuffMonitorBarOpacity())
    end)
    Layout.PlaceSlider(barOpacityCell, barOpacityLabel, barOpacitySlider)

    local textureRow = monitorBody:AddRow(Sizes.CONTROL_ROW_HEIGHT)
    local textureCell = Layout.SplitRow(textureRow, Spacing.MEDIUM)
    local textureDropdown
    textureDropdown = Dropdown.CreateStatusBarTexture(
        textureCell,
        L.BOSS_ALERT_DEBUFF_MONITOR_BAR_TEXTURE,
        function(textureId)
            BossAlert:SetDebuffMonitorBarTexture(textureId)
            textureDropdown:SetSelected(BossAlert:GetDebuffMonitorBarTexture())
        end
    )
    textureDropdown:SetSelected(BossAlert:GetDebuffMonitorBarTexture())

    ns.SharedMedia.OnStatusBarsRegistered(function()
        textureDropdown:RefreshItems()
        textureDropdown:SetSelected(BossAlert:GetDebuffMonitorBarTexture())
        ApplyDebuffMonitorAppearance()
    end)

    local monitorHeaderActions = CreateFrame("Frame", nil, debuffMonitor)
    monitorHeaderActions:SetHeight(Sizes.CONTROL_HEIGHT)
    local monitorResetButton =
        Widgets.CreateTextButton(monitorHeaderActions, L.COMMON_RESTORE_DEFAULTS, function()
            BossAlert:ResetDebuffMonitorAppearance()
            rowHeightSlider:SetValue(BossAlert:GetDebuffMonitorRowHeight())
            rowGapSlider:SetValue(BossAlert:GetDebuffMonitorRowGap())
            nameColumnWidthSlider:SetValue(BossAlert:GetDebuffMonitorNameColumnWidth())
            columnGapSlider:SetValue(BossAlert:GetDebuffMonitorColumnGap())
            nameFontSlider:SetValue(BossAlert:GetDebuffMonitorNameFontSize())
            valueFontSlider:SetValue(BossAlert:GetDebuffMonitorValueFontSize())
            backgroundOpacitySlider:SetValue(BossAlert:GetDebuffMonitorBackgroundOpacity())
            barOpacitySlider:SetValue(BossAlert:GetDebuffMonitorBarOpacity())
            textureDropdown:RefreshItems()
            textureDropdown:SetSelected(BossAlert:GetDebuffMonitorBarTexture())
        end)
    local monitorPreviewButton = Widgets.CreateButton(
        monitorHeaderActions,
        L.COMMON_PREVIEW,
        function()
            if ns.Api.Combat.IsInCombat() or (ns.LayoutEditor and ns.LayoutEditor.IsEditing()) then
                BossAlert:SetDebuffMonitorPreviewing(false)
                return
            end
            BossAlert:SetDebuffMonitorPreviewing(not BossAlert:IsDebuffMonitorPreviewing())
        end
    )
    local function SyncPreviewButton()
        monitorPreviewButton:SetText(
            BossAlert:IsDebuffMonitorPreviewing() and L.COMMON_END_PREVIEW
                or L.COMMON_PREVIEW
        )
        monitorPreviewButton:SetSize(
            math.max(monitorPreviewButton:GetTextWidth() + Sizes.BUTTON_TEXT_PADDING, Sizes.BUTTON_MIN_WIDTH),
            Sizes.CONTROL_HEIGHT
        )
        monitorHeaderActions:SetWidth(
            monitorPreviewButton:GetWidth() + Spacing.MEDIUM + monitorResetButton:GetWidth()
        )
    end
    syncPreviewButton = SyncPreviewButton
    function monitorHeaderActions:SetEnabled(enabled)
        monitorPreviewButton:SetEnabled(enabled)
        monitorResetButton:SetEnabled(enabled)
    end
    monitorResetButton:SetPoint("RIGHT", monitorHeaderActions, "RIGHT")
    monitorPreviewButton:SetPoint("RIGHT", monitorResetButton, "LEFT", -Spacing.MEDIUM, 0)
    debuffMonitor:SetHeaderAction(monitorHeaderActions)
    SyncPreviewButton()

    local getFrame = ns.MainPanel and ns.MainPanel.GetFrame
    local mainPanel = getFrame and ns.MainPanel:GetFrame()
    if mainPanel then
        mainPanel:HookScript("OnHide", function()
            BossAlert:SetDebuffMonitorPreviewing(false)
            StopRaidFrameHighlightPreview()
        end)
    end

    debuffMonitor:SetContentHeight(monitorBody:GetHeight())

    local raidFrameHighlight = FeatureSection.Create(body, {
        title = L.BOSS_ALERT_RAID_FRAME_HIGHLIGHT,
        toggle = false,
        divider = true,
    })
    local highlightBody =
        Layout.Stack(raidFrameHighlight.content, { paddingY = Spacing.SMALL, spacing = Spacing.SMALL })

    local borderRow = highlightBody:AddRow(Sizes.CONTROL_ROW_HEIGHT)
    local thicknessCell, insetCell = Layout.SplitRow(borderRow, Spacing.MEDIUM)
    local thicknessLabel = Widgets.CreateLabel(thicknessCell, Fonts.BODY, L.BOSS_ALERT_RAID_FRAME_HIGHLIGHT_THICKNESS)
    thicknessLabel:SetJustifyH("LEFT")
    local thicknessSlider = Slider.Create(
        thicknessCell,
        BossAlert.RAID_FRAME_HIGHLIGHT_THICKNESS_MIN,
        BossAlert.RAID_FRAME_HIGHLIGHT_THICKNESS_MAX,
        BossAlert.RAID_FRAME_HIGHLIGHT_THICKNESS_STEP,
        { suffix = L.PX_SUFFIX }
    )
    thicknessSlider:SetValue(BossAlert:GetRaidFrameHighlightThickness())
    thicknessSlider:SetScript("OnValueChanged", function(_, rawValue)
        BossAlert:SetRaidFrameHighlightThickness(rawValue)
        thicknessSlider:SetValue(BossAlert:GetRaidFrameHighlightThickness())
    end)
    Layout.PlaceSlider(thicknessCell, thicknessLabel, thicknessSlider)

    local insetLabel = Widgets.CreateLabel(insetCell, Fonts.BODY, L.BOSS_ALERT_RAID_FRAME_HIGHLIGHT_INSET)
    insetLabel:SetJustifyH("LEFT")
    local insetSlider = Slider.Create(
        insetCell,
        BossAlert.RAID_FRAME_HIGHLIGHT_INSET_MIN,
        BossAlert.RAID_FRAME_HIGHLIGHT_INSET_MAX,
        BossAlert.RAID_FRAME_HIGHLIGHT_INSET_STEP,
        { suffix = L.PX_SUFFIX }
    )
    insetSlider:SetValue(BossAlert:GetRaidFrameHighlightInset())
    insetSlider:SetScript("OnValueChanged", function(_, rawValue)
        BossAlert:SetRaidFrameHighlightInset(rawValue)
        insetSlider:SetValue(BossAlert:GetRaidFrameHighlightInset())
    end)
    Layout.PlaceSlider(insetCell, insetLabel, insetSlider)
    if Widgets.AttachTooltip then
        Widgets.AttachTooltip(insetSlider, "ANCHOR_TOP", function(tooltip)
            tooltip:SetText(L.BOSS_ALERT_RAID_FRAME_HIGHLIGHT_INSET_HINT)
        end)
    end

    local sheenRow = highlightBody:AddRow(Sizes.CONTROL_ROW_HEIGHT)
    local shadowCell, cycleCell = Layout.SplitRow(sheenRow, Spacing.MEDIUM)
    local shadowLabel = Widgets.CreateLabel(shadowCell, Fonts.BODY, L.BOSS_ALERT_RAID_FRAME_HIGHLIGHT_SHADOW_ALPHA)
    shadowLabel:SetJustifyH("LEFT")
    local shadowSlider = Slider.Create(
        shadowCell,
        BossAlert.RAID_FRAME_HIGHLIGHT_SHADOW_ALPHA_MIN,
        BossAlert.RAID_FRAME_HIGHLIGHT_SHADOW_ALPHA_MAX,
        BossAlert.RAID_FRAME_HIGHLIGHT_SHADOW_ALPHA_STEP,
        { percentage = true }
    )
    shadowSlider:SetValue(BossAlert:GetRaidFrameHighlightShadowAlpha())
    shadowSlider:SetScript("OnValueChanged", function(_, rawValue)
        BossAlert:SetRaidFrameHighlightShadowAlpha(rawValue)
        shadowSlider:SetValue(BossAlert:GetRaidFrameHighlightShadowAlpha())
    end)
    Layout.PlaceSlider(shadowCell, shadowLabel, shadowSlider)

    local cycleLabel = Widgets.CreateLabel(cycleCell, Fonts.BODY, L.BOSS_ALERT_RAID_FRAME_HIGHLIGHT_CYCLE_DURATION)
    cycleLabel:SetJustifyH("LEFT")
    local cycleSlider = Slider.Create(
        cycleCell,
        BossAlert.RAID_FRAME_HIGHLIGHT_CYCLE_DURATION_MIN,
        BossAlert.RAID_FRAME_HIGHLIGHT_CYCLE_DURATION_MAX,
        BossAlert.RAID_FRAME_HIGHLIGHT_CYCLE_DURATION_STEP,
        { suffix = L.SECONDS_SUFFIX }
    )
    cycleSlider:SetValue(BossAlert:GetRaidFrameHighlightCycleDuration())
    cycleSlider:SetScript("OnValueChanged", function(_, rawValue)
        BossAlert:SetRaidFrameHighlightCycleDuration(rawValue)
        cycleSlider:SetValue(BossAlert:GetRaidFrameHighlightCycleDuration())
    end)
    Layout.PlaceSlider(cycleCell, cycleLabel, cycleSlider)

    local optionsRow = highlightBody:AddRow(Sizes.CONTROL_ROW_HEIGHT)
    local cornerCell, rangeAlphaCell = Layout.SplitRow(optionsRow, Spacing.MEDIUM)
    local cornerBox = Checkbox.Create(cornerCell)
    cornerBox:SetChecked(BossAlert:IsRaidFrameHighlightCornerAccentsEnabled())
    local cornerLabel = Widgets.CreateLabel(cornerCell, Fonts.BODY, L.BOSS_ALERT_RAID_FRAME_HIGHLIGHT_CORNER_ACCENTS)
    cornerLabel:SetJustifyH("LEFT")
    cornerLabel:SetWordWrap(false)
    Layout.Row(cornerCell, { cornerBox, cornerLabel }, Spacing.SMALL)
    cornerBox:SetHitRectInsets(0, -(cornerLabel:GetStringWidth() + Spacing.SMALL), 0, 0)
    cornerBox:SetScript("OnClick", function(self)
        BossAlert:SetRaidFrameHighlightCornerAccentsEnabled(self:GetChecked())
        self:SetChecked(BossAlert:IsRaidFrameHighlightCornerAccentsEnabled())
    end)

    local rangeAlphaBox = Checkbox.Create(rangeAlphaCell)
    rangeAlphaBox:SetChecked(BossAlert:IsRaidFrameHighlightIgnoreRangeAlphaEnabled())
    local rangeAlphaLabel =
        Widgets.CreateLabel(rangeAlphaCell, Fonts.BODY, L.BOSS_ALERT_RAID_FRAME_HIGHLIGHT_IGNORE_RANGE_ALPHA)
    rangeAlphaLabel:SetJustifyH("LEFT")
    rangeAlphaLabel:SetWordWrap(false)
    Layout.Row(rangeAlphaCell, { rangeAlphaBox, rangeAlphaLabel }, Spacing.SMALL)
    rangeAlphaBox:SetHitRectInsets(0, -(rangeAlphaLabel:GetStringWidth() + Spacing.SMALL), 0, 0)
    rangeAlphaBox:SetScript("OnClick", function(self)
        BossAlert:SetRaidFrameHighlightIgnoreRangeAlphaEnabled(self:GetChecked())
        self:SetChecked(BossAlert:IsRaidFrameHighlightIgnoreRangeAlphaEnabled())
    end)
    if Widgets.AttachTooltip then
        Widgets.AttachTooltip(rangeAlphaBox, "ANCHOR_TOP", function(tooltip)
            tooltip:SetText(L.BOSS_ALERT_RAID_FRAME_HIGHLIGHT_IGNORE_RANGE_ALPHA_HINT)
        end)
    end

    local previewColorRow = highlightBody:AddRow(Sizes.CONTROL_ROW_HEIGHT)
    local previewColorLabel =
        Widgets.CreateLabel(previewColorRow, Fonts.BODY, L.BOSS_ALERT_RAID_FRAME_HIGHLIGHT_PREVIEW_COLOR)
    previewColorLabel:SetJustifyH("LEFT")
    local previewColorSwatch
    previewColorSwatch = ColorSwatch.Create(
        previewColorRow,
        BossAlert:GetRaidFrameHighlightPreviewColor(),
        function(color)
            BossAlert:SetRaidFrameHighlightPreviewColor(color)
            previewColorSwatch:SetColor(BossAlert:GetRaidFrameHighlightPreviewColor())
        end
    )
    Layout.Row(previewColorRow, { previewColorLabel, previewColorSwatch }, Spacing.LARGE)

    local highlightHeaderActions = CreateFrame("Frame", nil, raidFrameHighlight)
    highlightHeaderActions:SetHeight(Sizes.CONTROL_HEIGHT)
    local highlightResetButton = Widgets.CreateTextButton(highlightHeaderActions, L.COMMON_RESTORE_DEFAULTS, function()
        BossAlert:ResetRaidFrameHighlightStyle()
        thicknessSlider:SetValue(BossAlert:GetRaidFrameHighlightThickness())
        insetSlider:SetValue(BossAlert:GetRaidFrameHighlightInset())
        shadowSlider:SetValue(BossAlert:GetRaidFrameHighlightShadowAlpha())
        cycleSlider:SetValue(BossAlert:GetRaidFrameHighlightCycleDuration())
        cornerBox:SetChecked(BossAlert:IsRaidFrameHighlightCornerAccentsEnabled())
        rangeAlphaBox:SetChecked(BossAlert:IsRaidFrameHighlightIgnoreRangeAlphaEnabled())
        previewColorSwatch:SetColor(BossAlert:GetRaidFrameHighlightPreviewColor())
    end)
    local highlightPreviewButton = Widgets.CreateButton(highlightHeaderActions, L.COMMON_PREVIEW, function()
        if raidFrameHighlightPreviewing then
            StopRaidFrameHighlightPreview()
        else
            StartRaidFrameHighlightPreview()
        end
    end)
    if Widgets.AttachTooltip then
        Widgets.AttachTooltip(highlightPreviewButton, "ANCHOR_TOP", function(tooltip)
            tooltip:SetText(L.BOSS_ALERT_RAID_FRAME_HIGHLIGHT_PREVIEW_TOOLTIP)
        end)
    end
    local function SyncHighlightPreviewButton()
        highlightPreviewButton:SetText(
            raidFrameHighlightPreviewing and L.BOSS_ALERT_RAID_FRAME_HIGHLIGHT_STOP_PREVIEW or L.COMMON_PREVIEW
        )
        highlightPreviewButton:SetSize(
            math.max(highlightPreviewButton:GetTextWidth() + Sizes.BUTTON_TEXT_PADDING, Sizes.BUTTON_MIN_WIDTH),
            Sizes.CONTROL_HEIGHT
        )
        highlightHeaderActions:SetWidth(
            highlightPreviewButton:GetWidth() + Spacing.MEDIUM + highlightResetButton:GetWidth()
        )
    end
    syncHighlightPreviewButton = SyncHighlightPreviewButton
    function highlightHeaderActions:SetEnabled(enabled)
        highlightPreviewButton:SetEnabled(enabled)
        highlightResetButton:SetEnabled(enabled)
    end
    highlightResetButton:SetPoint("RIGHT", highlightHeaderActions, "RIGHT")
    highlightPreviewButton:SetPoint("RIGHT", highlightResetButton, "LEFT", -Spacing.MEDIUM, 0)
    raidFrameHighlight:SetHeaderAction(highlightHeaderActions)
    SyncHighlightPreviewButton()

    content:HookScript("OnShow", function()
        if ns.RaidFrameHighlightManager and ns.RaidFrameHighlightManager.WarmUp then
            ns.RaidFrameHighlightManager.WarmUp()
        end
    end)
    content:HookScript("OnHide", StopRaidFrameHighlightPreview)
    raidFrameHighlight:HookScript("OnHide", StopRaidFrameHighlightPreview)

    raidFrameHighlight:SetContentHeight(highlightBody:GetHeight())
    return body:GetHeight()
end

---@param container Frame
---@return number
local function Build(container)
    return BuildContent(container)
end

function BossAlert:OnCalloutAppearanceChanged()
    ApplyCalloutAppearance()
end

function BossAlert:OnDebuffMonitorAppearanceChanged()
    ApplyDebuffMonitorAppearance()
end

function BossAlert:OnDebuffMonitorPreviewChanged()
    SyncPreviewMonitor()
end

function BossAlert:OnRaidFrameHighlightStyleChanged()
    ApplyRaidFrameHighlightStyle()
end

function BossAlert:OnEnable()
    ns.MainPanel:RegisterSection({
        id = "boss_alert",
        title = L.BOSS_ALERT_TITLE,
        group = ns.PanelGroups.COMBAT,
        build = Build,
    })
    RegisterPreviewAutoStop()
    ApplyCalloutAppearance()
    ApplyDebuffMonitorAppearance()
    if ns.RaidFrameHighlightManager then
        ns.RaidFrameHighlightManager.SetStyleProvider(function()
            return BossAlert:GetRaidFrameHighlightStyle()
        end)
        if ns.RaidFrameHighlightManager.WarmUp then
            ns.RaidFrameHighlightManager.WarmUp()
        end
        ApplyRaidFrameHighlightStyle()
    end
    self:ListenForCalloutTts()
end
