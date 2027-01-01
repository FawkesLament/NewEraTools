-- Settings page for Ulatek tactics, mechanic reminders, and arena corner markers.
local _, ns = ...
local Internals = ns.Modules.Internals("Ulatek")
local L = ns.L
local Assets = ns.Assets
local Theme = ns.Theme
local Checkbox = ns.Checkbox
local ColorSwatch = ns.ColorSwatch
local FeatureSection = ns.FeatureSection
local Layout = ns.Layout
local LayoutEditor = ns.LayoutEditor
local RaidFrameHighlight = ns.RaidFrameHighlight
local Slider = ns.Slider
local Widgets = ns.Widgets
local BossPanelHeader = ns.BossPanelHeader

local Colors = Theme.Colors
local Fonts = Theme.Fonts
local Sizes = Theme.Sizes
local Spacing = Theme.Spacing

local Ulatek = ns.Modules.Get("Ulatek")
local Map = Internals.Map
local SoakTimelineUI = Internals.SoakTimelineUI
local TailBeam = Internals.TailBeam
local Timeline = Internals.Timeline
local WavesCustomDrawer = Internals.WavesCustomDrawer
local Window = Internals.Window
local Instance = ns.Api.Instance
local Spell = ns.Api.Spell

local SCOPE_ID = "ulatek"

local CAUSTIC_WAVES_SPELL_ID = 1298570
local WRETCH_AOE_SPELL_ID = 1310763
local P25_SOAK_SPELL_ID = 1300012
local P2_BIG_EGGS_SPELL_ID = 1306862
local P2_PULL_LINE_SPELL_ID = 1301117
local P2_SERPENT_INTERRUPT_SPELL_ID = 1305650
local DAMAGE_AMP_SPELL_ID = 1299526
local BLOCK_LINE_SPELL_ID = 1299759
local P3_DESTROY_PLATFORM_SPELL_ID = 1315341
local P3_SERPENTS_BITE_SPELL_ID = 1295905
-- Demonic Gateway icon; not a spell, so the reminder label has no tooltip.
local P2_GATEWAY_ICON = 607512
-- 20px icon + 8px gap + name; matches Coiled Altar's reminder row rhythm.
local SPELL_ICON_SIZE = 20
local SPELL_ICON_CROP = 0.08
local SPELL_HINT_GAP = 8
local REMINDER_LABEL_WIDTH = 100
local CHECKBOX_TEXT_GAP = 10
local PHASE_GROUP_GAP = 20
-- Phase caption sits in a gap in the card's hairline; keep the row as tall as BODY.
local PHASE_DIVIDER_HEIGHT = 14
local BIG_EGGS_TIME_INPUT_WIDTH = 72
local BIG_EGGS_CLEAR_SIZE = 14
local BIG_EGGS_DISABLED_ALPHA = 0.4
local BIG_EGGS_TIME_MAX_LETTERS = 5

-- Distance between opposite edges of the octagon in the panel's marker editor.
local EDITOR_ARENA_SIZE = 160
local PICKER_COLUMNS = 5
local PICKER_ICON_SIZE = 20
local PICKER_CELL_SIZE = PICKER_ICON_SIZE + 2 * Spacing.SMALL
local PICKER_CELL_STEP = PICKER_CELL_SIZE + Spacing.TINY
-- Markers on other corners stay clickable (picking one swaps), but recede so the free ones stand out.
local PICKER_IN_USE_ALPHA = 0.45

local MARKER_NAMES = Map.MARKER_NAMES

local picker
local resetButton
local syncButton
local markersHeaderActions
---@type BossPanelHeader|nil
local pageHeader
local panelBody
local panelContainer
local tacticalPad
local tacticalPadGap
local reminderSection
local reminderBody
local wavesDrawerGap
local wavesDrawerRow
local tailLocatorHeaderActions
local tailLocatorResetButton
local tailLocatorPreviewButton

---@param holder Frame
---@param texture Texture
local function ApplyCroppedSpellIcon(holder, texture)
    texture:SetAllPoints()
    texture:SetTexCoord(SPELL_ICON_CROP, 1 - SPELL_ICON_CROP, SPELL_ICON_CROP, 1 - SPELL_ICON_CROP)
    local r, g, b, a = Widgets.UnpackColor(Colors.Border.DEFAULT)
    local thickness = Sizes.BORDER
    local edges = {
        { height = thickness, p1 = "TOPLEFT", p2 = "TOPRIGHT" },
        { height = thickness, p1 = "BOTTOMLEFT", p2 = "BOTTOMRIGHT" },
        { width = thickness, p1 = "TOPLEFT", p2 = "BOTTOMLEFT" },
        { width = thickness, p1 = "TOPRIGHT", p2 = "BOTTOMRIGHT" },
    }
    for _, spec in ipairs(edges) do
        local edge = holder:CreateTexture(nil, "OVERLAY")
        if spec.width then
            edge:SetWidth(spec.width)
        else
            edge:SetHeight(spec.height)
        end
        edge:SetPoint(spec.p1)
        edge:SetPoint(spec.p2)
        edge:SetColorTexture(r, g, b, a)
    end
end

---@class UlatekReminderHintOptions
---@field spellId integer|nil  Shows a spell tooltip on hover.
---@field icon number|string|nil  Texture FileID or path when there is no spell.

---@param parent Frame
---@param labelText string
---@param options UlatekReminderHintOptions|nil
---@return Button
local function CreateReminderHint(parent, labelText, options)
    options = options or {}
    local hit = CreateFrame("Button", nil, parent)
    hit:RegisterForClicks("LeftButtonUp")
    local iconHolder = CreateFrame("Frame", nil, hit)
    iconHolder:SetSize(SPELL_ICON_SIZE, SPELL_ICON_SIZE)
    iconHolder:SetPoint("LEFT")
    local icon = iconHolder:CreateTexture(nil, "ARTWORK")
    local texture = options.icon
    if not texture and options.spellId then
        texture = Spell.GetTexture(options.spellId)
    end
    icon:SetTexture(texture or Assets.Icons.QUESTION_MARK)
    ApplyCroppedSpellIcon(iconHolder, icon)
    local label = Widgets.CreateLabel(hit, Fonts.BODY, labelText)
    label:SetJustifyH("LEFT")
    label:SetWordWrap(false)
    label:SetWidth(REMINDER_LABEL_WIDTH - SPELL_ICON_SIZE - SPELL_HINT_GAP)
    label:SetPoint("LEFT", iconHolder, "RIGHT", SPELL_HINT_GAP, 0)
    hit:SetSize(REMINDER_LABEL_WIDTH, Sizes.CONTROL_ROW_HEIGHT)
    local spellId = options.spellId
    if spellId then
        hit:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetSpellByID(spellId)
            GameTooltip:Show()
        end)
        hit:SetScript("OnLeave", function()
            GameTooltip:Hide()
        end)
    end
    return hit
end

---@param texture Texture
local function SnapHairline(texture)
    if texture.SetSnapToPixelGrid then
        texture:SetSnapToPixelGrid(true)
        texture:SetTexelSnappingBias(0)
    end
end

---Hairline split at 15% from the left by a phase caption (P2 / P2.5 / P3).
---@param parent Frame
---@param labelText string
local function CreatePhaseDivider(parent, labelText)
    local label = Widgets.CreateLabel(parent, Fonts.BODY, labelText)
    local function PlaceLabel(width)
        label:ClearAllPoints()
        label:SetPoint("CENTER", parent, "LEFT", width * 0.15, 0)
    end
    Layout.OnWidth(parent, PlaceLabel)
    local left = parent:CreateTexture(nil, "ARTWORK")
    left:SetHeight(Sizes.BORDER)
    left:SetPoint("LEFT")
    left:SetPoint("RIGHT", label, "LEFT", -Spacing.SMALL, 0)
    left:SetColorTexture(Widgets.UnpackColor(Colors.Border.DEFAULT))
    SnapHairline(left)
    local right = parent:CreateTexture(nil, "ARTWORK")
    right:SetHeight(Sizes.BORDER)
    right:SetPoint("LEFT", label, "RIGHT", Spacing.SMALL, 0)
    right:SetPoint("RIGHT")
    right:SetColorTexture(Widgets.UnpackColor(Colors.Border.DEFAULT))
    SnapHairline(right)
end

local function HidePicker()
    if picker then
        picker:Hide()
    end
end

local function AddPickerCellTooltip(cell)
    Widgets.AttachTooltip(cell, "ANCHOR_TOP", function(tooltip)
        tooltip:SetText(MARKER_NAMES[cell.marker])
        local owner = Ulatek:FindCornerWithMarker(cell.marker)
        if owner and owner ~= picker.corner then
            tooltip:AddLine(L.ULATEK_MARKER_SWAP, Widgets.UnpackColor(Colors.Text.MUTED))
        end
    end)
end

local function CreatePickerCell(frame, index, marker, columns)
    local cell = CreateFrame("Button", nil, frame, Assets.Templates.BACKDROP)
    cell:SetSize(PICKER_CELL_SIZE, PICKER_CELL_SIZE)
    local x, y = Layout.GridCell(index, columns, PICKER_CELL_STEP, PICKER_CELL_STEP)
    cell:SetPoint("TOPLEFT", frame, "TOPLEFT", Spacing.SMALL + x, y - Spacing.SMALL)
    Widgets.AddHoverHighlight(cell)
    cell.marker = marker

    local icon = cell:CreateTexture(nil, "ARTWORK")
    icon:SetSize(PICKER_ICON_SIZE, PICKER_ICON_SIZE)
    icon:SetPoint("CENTER")
    icon:SetTexture(Assets.WORLD_MARKER_ICONS[marker])

    cell:SetScript("OnClick", function()
        Ulatek:SetCornerMarker(picker.corner, marker)
        HidePicker()
    end)
    AddPickerCellTooltip(cell)
    return cell
end

-- A full-screen catcher behind the picker closes it when the player clicks anywhere else.
local function CreatePicker()
    local blocker = CreateFrame("Button", nil, UIParent)
    blocker:SetAllPoints(UIParent)
    blocker:SetFrameStrata("FULLSCREEN_DIALOG")
    blocker:RegisterForClicks("AnyUp")
    blocker:SetScript("OnClick", HidePicker)
    blocker:Hide()

    local frame = Widgets.CreateSurface(blocker, Colors.Surface.RAISED, Colors.Border.DEFAULT)
    frame:EnableMouse(true)
    blocker.frame = frame

    local markers = Ulatek.WORLD_MARKERS
    local columns = math.min(#markers, PICKER_COLUMNS)
    blocker.cells = {}
    for index, marker in ipairs(markers) do
        blocker.cells[index] = CreatePickerCell(frame, index, marker, columns)
    end
    frame:SetSize(
        2 * Spacing.SMALL + (columns - 1) * PICKER_CELL_STEP + PICKER_CELL_SIZE,
        2 * Spacing.SMALL + Layout.GridHeight(#markers, columns, PICKER_CELL_STEP) - Spacing.TINY
    )
    frame:SetClampedToScreen(true)
    return blocker
end

local function ShowPicker(anchor, corner)
    picker = picker or CreatePicker()
    picker.corner = corner

    local current = Ulatek:GetCornerMarker(corner)
    for _, cell in ipairs(picker.cells) do
        local owner = Ulatek:FindCornerWithMarker(cell.marker)
        Widgets.ApplyBackdrop(cell, Colors.Surface.WELL, cell.marker == current and Colors.Accent.MENU or Colors.Border.DEFAULT)
        cell:SetAlpha((owner and owner ~= corner) and PICKER_IN_USE_ALPHA or 1)
    end

    local frame = picker.frame
    frame:SetScale(anchor:GetEffectiveScale() / picker:GetEffectiveScale())
    frame:ClearAllPoints()
    frame:SetPoint("TOP", anchor, "BOTTOM", 0, -Spacing.SMALL)
    picker:Show()
end

local function LayoutMarkersHeaderActions()
    if not markersHeaderActions or not syncButton then
        return
    end
    local showSync = Ulatek:IsRaidCommander()
    syncButton:SetShown(showSync)
    local showReset = resetButton and resetButton:IsShown()
    if resetButton then
        resetButton:ClearAllPoints()
        if showSync then
            resetButton:SetPoint("RIGHT", syncButton, "LEFT", -Spacing.MEDIUM, 0)
        else
            resetButton:SetPoint("RIGHT", markersHeaderActions, "RIGHT")
        end
    end
    local width = 0
    if showSync then
        width = width + syncButton:GetWidth()
    end
    if showReset then
        if width > 0 then
            width = width + Spacing.MEDIUM
        end
        width = width + resetButton:GetWidth()
    end
    markersHeaderActions:SetWidth(width)
end

local function UpdateResetButton()
    if not resetButton then
        return
    end
    resetButton:SetShown(not Ulatek:IsDefaultCornerMarkers())
    LayoutMarkersHeaderActions()
end

local function SyncTailLocatorPreviewButton()
    if not tailLocatorPreviewButton then
        return
    end
    tailLocatorPreviewButton:SetText(
        TailBeam.IsPreviewing() and L.COMMON_END_PREVIEW or L.COMMON_PREVIEW
    )
    tailLocatorPreviewButton:SetSize(
        math.max(tailLocatorPreviewButton:GetTextWidth() + Sizes.BUTTON_TEXT_PADDING, Sizes.BUTTON_MIN_WIDTH),
        Sizes.CONTROL_HEIGHT
    )
    if tailLocatorHeaderActions and tailLocatorResetButton then
        tailLocatorHeaderActions:SetWidth(
            tailLocatorResetButton:GetWidth() + Spacing.MEDIUM + tailLocatorPreviewButton:GetWidth()
        )
    end
end

local function StopTailLocatorPreview()
    if TailBeam.IsPreviewing() then
        TailBeam.Stop()
    else
        SyncTailLocatorPreviewButton()
    end
end

local function SyncPanelContentHeight()
    if panelContainer and panelBody then
        panelContainer:SetContentHeight(panelBody:GetHeight())
    end
end

local function SyncTacticalPadVisibility()
    if not panelBody or not tacticalPad then
        return
    end
    local shown = Ulatek:IsRaidCommander()
    tacticalPad:SetShown(shown)
    if tacticalPadGap then
        tacticalPadGap:SetShown(shown)
        panelBody:SetEntryHeight(tacticalPadGap, shown and Spacing.MEDIUM or 0)
    end
    panelBody:SetEntryHeight(tacticalPad, shown and tacticalPad:GetHeight() or 0)
    SyncPanelContentHeight()
end

local function UpdateCommanderControls()
    if pageHeader then
        pageHeader:Update()
    end
    LayoutMarkersHeaderActions()
    SyncTacticalPadVisibility()
    Window.Update()
    Window.UpdateMacroClicks()
    if LayoutEditor.IsEditing() then
        LayoutEditor.Refresh()
    end
end

local function SyncReminderLayout()
    if not reminderSection or not reminderBody then
        return
    end
    local drawerOpen = WavesCustomDrawer.IsOpen()
    if wavesDrawerGap then
        reminderBody:SetEntryHeight(wavesDrawerGap, drawerOpen and Spacing.MEDIUM or 0)
    end
    if wavesDrawerRow then
        reminderBody:SetEntryHeight(wavesDrawerRow, (drawerOpen and WavesCustomDrawer.GetHeight()) or 0)
    end
    reminderSection:SetContentHeight(reminderBody:GetHeight())
    reminderSection:RefreshContentInteractive()
    SyncPanelContentHeight()
end

---@param row Frame
local function BuildBigEggsReminderRow(row)
    local eggsBox = Checkbox.Create(row)
    eggsBox:SetChecked(Ulatek:IsP2BigEggsReminderEnabled())
    local eggsHint = CreateReminderHint(row, L.ULATEK_P2_BIG_EGGS, { spellId = P2_BIG_EGGS_SPELL_ID })
    eggsHint:SetScript("OnClick", function()
        eggsBox:Click()
    end)

    local bigEggsTimeLabel = Widgets.CreateLabel(row, Fonts.BODY, L.ULATEK_P2_BIG_EGGS_PICKUP_TIME)
    bigEggsTimeLabel:SetJustifyH("LEFT")
    bigEggsTimeLabel:SetWordWrap(false)

    local bigEggsTimeBox = CreateFrame("EditBox", nil, row, Assets.Templates.BACKDROP) --[[@as EditBox]]
    Widgets.ApplyBackdrop(bigEggsTimeBox, Colors.Surface.WELL, Colors.Border.DEFAULT)
    Widgets.EnsureFonts()
    bigEggsTimeBox:SetFontObject(Fonts.SUBTITLE)
    bigEggsTimeBox:SetSize(BIG_EGGS_TIME_INPUT_WIDTH, Sizes.INPUT_HEIGHT)
    bigEggsTimeBox:SetAutoFocus(false)
    bigEggsTimeBox:SetMaxLetters(BIG_EGGS_TIME_MAX_LETTERS)
    bigEggsTimeBox:SetJustifyH("LEFT")
    bigEggsTimeBox:SetTextInsets(Spacing.SMALL, BIG_EGGS_CLEAR_SIZE + Spacing.SMALL, 0, 0)

    local bigEggsClearButton = CreateFrame("Button", nil, bigEggsTimeBox)
    bigEggsClearButton:SetSize(BIG_EGGS_CLEAR_SIZE, BIG_EGGS_CLEAR_SIZE)
    bigEggsClearButton:SetPoint("RIGHT", bigEggsTimeBox, "RIGHT", -Spacing.TINY, 0)
    local bigEggsClearLabel = Widgets.CreateLabel(bigEggsClearButton, Fonts.SMALL_MUTED, Assets.Glyphs.CLOSE)
    bigEggsClearLabel:SetPoint("CENTER")
    Widgets.AttachTooltip(bigEggsClearButton, "ANCHOR_TOP", function(tooltip)
        tooltip:SetText(L.COMMON_RESTORE_DEFAULTS)
    end)

    local function SyncBigEggsTimeControls()
        local enabled = Ulatek:IsP2BigEggsReminderEnabled()
        local customized = Ulatek:IsP2BigEggsPickupAtCustom()
        local focused = bigEggsTimeBox.HasFocus and bigEggsTimeBox:HasFocus()
        if not focused then
            bigEggsTimeBox:SetText(Ulatek.FormatPullTime(Ulatek:GetP2BigEggsPickupAt()))
        end
        if enabled then
            bigEggsTimeLabel:SetAlpha(1)
            bigEggsTimeBox:Enable()
            bigEggsTimeBox:SetAlpha(1)
        else
            bigEggsTimeLabel:SetAlpha(BIG_EGGS_DISABLED_ALPHA)
            bigEggsTimeBox:Disable()
            if focused then
                bigEggsTimeBox:ClearFocus()
            end
            bigEggsTimeBox:SetAlpha(BIG_EGGS_DISABLED_ALPHA)
        end
        if focused and enabled then
            bigEggsTimeBox:SetBackdropBorderColor(Widgets.UnpackColor(Colors.Accent.MENU))
            bigEggsTimeBox:SetTextColor(Widgets.UnpackColor(Colors.Text.PRIMARY))
        elseif customized then
            bigEggsTimeBox:SetBackdropBorderColor(Widgets.UnpackColor(Colors.Accent.MENU))
            bigEggsTimeBox:SetTextColor(Widgets.UnpackColor(Colors.Text.PRIMARY))
        else
            bigEggsTimeBox:SetBackdropBorderColor(Widgets.UnpackColor(Colors.Border.DEFAULT))
            bigEggsTimeBox:SetTextColor(Widgets.UnpackColor(Colors.Text.HINT))
        end
        bigEggsClearButton:SetShown(customized)
        if enabled and customized then
            bigEggsClearButton:Enable()
            bigEggsClearButton:SetAlpha(1)
        else
            bigEggsClearButton:Disable()
            bigEggsClearButton:SetAlpha(BIG_EGGS_DISABLED_ALPHA)
        end
    end

    function bigEggsTimeBox:SetEnabled(enabled)
        if enabled and Ulatek:IsP2BigEggsReminderEnabled() then
            self:Enable()
            self:SetAlpha(1)
        else
            self:Disable()
            if self.HasFocus and self:HasFocus() then
                self:ClearFocus()
            end
            self:SetAlpha(BIG_EGGS_DISABLED_ALPHA)
        end
    end

    function bigEggsClearButton:SetEnabled(enabled)
        if enabled and Ulatek:IsP2BigEggsReminderEnabled() and Ulatek:IsP2BigEggsPickupAtCustom() then
            self:Enable()
            self:SetAlpha(1)
        else
            self:Disable()
            self:SetAlpha(BIG_EGGS_DISABLED_ALPHA)
        end
    end

    bigEggsClearButton:SetScript("OnClick", function()
        if not Ulatek:IsP2BigEggsReminderEnabled() then
            return
        end
        Ulatek:ResetP2BigEggsPickupAt()
        if bigEggsTimeBox.HasFocus and bigEggsTimeBox:HasFocus() then
            bigEggsTimeBox:ClearFocus()
        end
        SyncBigEggsTimeControls()
    end)

    local cancelBigEggsTimeEdit = false
    bigEggsTimeBox:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
    end)
    bigEggsTimeBox:SetScript("OnEscapePressed", function(self)
        cancelBigEggsTimeEdit = true
        self:ClearFocus()
    end)
    bigEggsTimeBox:SetScript("OnEditFocusGained", function(self)
        cancelBigEggsTimeEdit = false
        self:SetBackdropBorderColor(Widgets.UnpackColor(Colors.Accent.MENU))
        self:SetTextColor(Widgets.UnpackColor(Colors.Text.PRIMARY))
        self:HighlightText()
    end)
    bigEggsTimeBox:SetScript("OnEditFocusLost", function(self)
        if cancelBigEggsTimeEdit then
            cancelBigEggsTimeEdit = false
            SyncBigEggsTimeControls()
            return
        end
        local trimmed = (self:GetText() or ""):gsub("^%s+", ""):gsub("%s+$", "")
        if trimmed == "" then
            Ulatek:ResetP2BigEggsPickupAt()
        else
            local parsed = Ulatek.ParsePullTime(trimmed)
            if parsed then
                Ulatek:SetP2BigEggsPickupAt(parsed)
            end
        end
        SyncBigEggsTimeControls()
    end)

    Widgets.AttachTooltip(bigEggsTimeBox, "ANCHOR_TOP", function(tooltip)
        tooltip:SetText(
            string.format(
                L.ULATEK_P2_BIG_EGGS_PICKUP_TIME_TOOLTIP,
                Ulatek.FormatPullTime(Ulatek.P2_BIG_EGGS_PICKUP_AT_MIN),
                Ulatek.FormatPullTime(Ulatek.P2_BIG_EGGS_PICKUP_AT_MAX)
            )
        )
    end)

    eggsBox:SetScript("OnClick", function(self)
        Ulatek:SetP2BigEggsReminderEnabled(self:GetChecked())
        self:SetChecked(Ulatek:IsP2BigEggsReminderEnabled())
        SyncBigEggsTimeControls()
    end)

    Layout.Row(row, { eggsHint, eggsBox }, 0)
    bigEggsTimeLabel:SetPoint("LEFT", eggsBox, "RIGHT", Spacing.LARGE, 0)
    bigEggsTimeBox:SetPoint("LEFT", bigEggsTimeLabel, "RIGHT", Spacing.MEDIUM, 0)
    SyncBigEggsTimeControls()
end

---@param content Frame
---@return number
local function BuildContent(content)
    panelContainer = content
    local body = Layout.Stack(content, {
        paddingX = Spacing.SMALL,
        paddingY = Spacing.SMALL,
        spacing = Spacing.MEDIUM,
    })
    panelBody = body

    pageHeader = BossPanelHeader.Create(content, {
        editLayout = {
            label = L.LAYOUT_EDIT_BOSS,
            scopeId = SCOPE_ID,
        },
        addonCheck = {
            moduleId = Ulatek.ADDON_CHECK_MODULE_ID,
            name = "NewEraToolsUlatekAddonCheck",
            columns = Ulatek.AddonCheckColumns(),
            validator = Ulatek.ValidateAddonCheckConfig,
        },
    })

    ---@param cell Frame
    ---@param isEnabled fun(): boolean
    ---@param setEnabled fun(enabled: boolean)
    ---@param labelText string
    ---@return Frame
    local function AddLabeledCheckbox(cell, isEnabled, setEnabled, labelText)
        local group = CreateFrame("Frame", nil, cell)
        local box = Checkbox.Create(group)
        box:SetChecked(isEnabled())
        box:SetScript("OnClick", function(self)
            setEnabled(self:GetChecked())
            self:SetChecked(isEnabled())
        end)
        local label = Widgets.CreateLabel(group, Fonts.BODY, labelText)
        label:SetJustifyH("LEFT")
        label:SetWordWrap(false)
        Layout.Row(group, { box, label }, CHECKBOX_TEXT_GAP)
        local labelWidth = label:GetStringWidth() or 0
        box:SetHitRectInsets(0, -(labelWidth + CHECKBOX_TEXT_GAP), 0, 0)
        group:SetSize(Sizes.CHECKBOX + CHECKBOX_TEXT_GAP + labelWidth, Sizes.CONTROL_ROW_HEIGHT)
        return group
    end

    local tacticsSection = FeatureSection.Create(body, {
        title = L.ULATEK_SECTION_TACTICS,
        divider = true,
        toggle = false,
        onStackHeightChanged = SyncPanelContentHeight,
    })
    local tacticsBody = Layout.Stack(tacticsSection.content, { paddingY = Spacing.SMALL, spacing = 0 })

    local groupRow = tacticsBody:AddRow(Sizes.CONTROL_ROW_HEIGHT, 0)
    local p2Cell, soakCell = Layout.SplitRow(groupRow, Spacing.MEDIUM)
    local p2Label = Widgets.CreateLabel(p2Cell, Fonts.BODY, L.ULATEK_P2_GROUP)
    p2Label:SetJustifyH("LEFT")
    local p2Control
    p2Control = Widgets.CreateSegmentedControl(p2Cell, {
        { value = Ulatek.P2_GROUP_LEFT, text = L.COMMON_LEFT },
        { value = Ulatek.P2_GROUP_RIGHT, text = L.COMMON_RIGHT },
    }, function(group)
        Ulatek:SetP2Group(group)
        p2Control:SetSelected(group)
    end)
    p2Control:SetSelected(Ulatek:GetP2Group())
    Layout.Row(p2Cell, { p2Label, p2Control }, Spacing.LARGE)

    local soakLabel = Widgets.CreateLabel(soakCell, Fonts.BODY, L.ULATEK_P25_SOAK_GROUP)
    soakLabel:SetJustifyH("LEFT")
    local soakControl
    soakControl = Widgets.CreateSegmentedControl(soakCell, {
        { value = Ulatek.P25_SOAK_A, text = L.ULATEK_P25_SOAK_A, tooltip = L.ULATEK_P25_SOAK_A_TOOLTIP },
        { value = Ulatek.P25_SOAK_B, text = L.ULATEK_P25_SOAK_B, tooltip = L.ULATEK_P25_SOAK_B_TOOLTIP },
        { value = Ulatek.P25_SOAK_C, text = L.ULATEK_P25_SOAK_C, tooltip = L.ULATEK_P25_SOAK_C_TOOLTIP },
    }, function(group)
        Ulatek:SetP25SoakGroup(group)
        soakControl:SetSelected(group)
    end)
    soakControl:SetSelected(Ulatek:GetP25SoakGroup())
    Layout.Row(soakCell, { soakLabel, soakControl }, Spacing.LARGE)

    tacticsBody:AddRow(Spacing.SMALL, 0)
    local p3SoakRow = tacticsBody:AddRow(Sizes.CONTROL_ROW_HEIGHT, 0)
    local p3SoakLabel = Widgets.CreateLabel(p3SoakRow, Fonts.BODY, L.ULATEK_P3_SOAK_TASKS)
    p3SoakLabel:SetJustifyH("LEFT")
    local p3SoakGroups = {
        AddLabeledCheckbox(p3SoakRow, function()
            return Ulatek:IsP3SoakPlatform1Enabled()
        end, function(enabled)
            Ulatek:SetP3SoakPlatform1Enabled(enabled)
        end, L.ULATEK_P3_SOAK_PLATFORM_1),
        AddLabeledCheckbox(p3SoakRow, function()
            return Ulatek:IsP3SoakPlatform2Enabled()
        end, function(enabled)
            Ulatek:SetP3SoakPlatform2Enabled(enabled)
        end, L.ULATEK_P3_SOAK_PLATFORM_2),
        AddLabeledCheckbox(p3SoakRow, function()
            return Ulatek:IsP3SoakPlatform4Enabled()
        end, function(enabled)
            Ulatek:SetP3SoakPlatform4Enabled(enabled)
        end, L.ULATEK_P3_SOAK_PLATFORM_4),
    }
    Layout.Row(p3SoakRow, { p3SoakLabel, p3SoakGroups[1] }, Spacing.LARGE)
    for index = 2, #p3SoakGroups do
        p3SoakGroups[index]:ClearAllPoints()
        p3SoakGroups[index]:SetPoint("LEFT", p3SoakGroups[index - 1], "RIGHT", PHASE_GROUP_GAP, 0)
    end

    tacticsBody:AddRow(Spacing.SMALL, 0)
    local encodingRow = tacticsBody:AddRow(Sizes.CONTROL_ROW_HEIGHT, 0)
    local encodingLabel = Widgets.CreateLabel(encodingRow, Fonts.BODY, L.ULATEK_SIGNAL_ENCODING)
    encodingLabel:SetJustifyH("LEFT")
    local encodingControl
    encodingControl = Widgets.CreateSegmentedControl(encodingRow, {
        {
            value = Ulatek.SIGNAL_ENCODING_DEFAULT,
            text = L.COMMON_DEFAULT,
            tooltip = L.ULATEK_SIGNAL_ENCODING_TOOLTIP,
        },
        {
            value = Ulatek.SIGNAL_ENCODING_DFT,
            text = L.ULATEK_SIGNAL_ENCODING_DFT,
            tooltip = L.ULATEK_SIGNAL_ENCODING_TOOLTIP,
        },
        {
            value = Ulatek.SIGNAL_ENCODING_NSRT,
            text = L.ULATEK_SIGNAL_ENCODING_NSRT,
            tooltip = L.ULATEK_SIGNAL_ENCODING_TOOLTIP,
        },
    }, function(encoding)
        Ulatek:SetSignalEncoding(encoding)
        encodingControl:SetSelected(Ulatek:GetSignalEncoding())
    end)
    encodingControl:SetSelected(Ulatek:GetSignalEncoding())
    encodingRow:EnableMouse(true)
    Widgets.AttachTooltip(encodingRow, "ANCHOR_TOP", function(tooltip)
        tooltip:SetText(L.ULATEK_SIGNAL_ENCODING_TOOLTIP)
    end)
    Layout.Row(encodingRow, { encodingLabel, encodingControl }, Spacing.LARGE)

    tacticsBody:AddRow(Spacing.SMALL, 0)
    local autoReleaseRow = tacticsBody:AddRow(Sizes.CONTROL_ROW_HEIGHT, 0)
    local autoReleaseLabel = Widgets.CreateLabel(autoReleaseRow, Fonts.BODY, L.ULATEK_AUTO_RELEASE)
    autoReleaseLabel:SetJustifyH("LEFT")
    local autoReleaseToggle
    autoReleaseToggle = Widgets.CreateToggleSwitch(autoReleaseRow, function(enabled)
        Ulatek:SetAutoReleaseEnabled(enabled)
        autoReleaseToggle:SetChecked(Ulatek:IsAutoReleaseEnabled())
    end)
    autoReleaseToggle:SetChecked(Ulatek:IsAutoReleaseEnabled())
    autoReleaseRow:EnableMouse(true)
    local function ShowAutoReleaseTooltip(tooltip)
        tooltip:SetText(L.ULATEK_AUTO_RELEASE_TOOLTIP)
    end
    Widgets.AttachTooltip(autoReleaseRow, "ANCHOR_TOP", ShowAutoReleaseTooltip)
    Widgets.AttachTooltip(autoReleaseToggle, "ANCHOR_TOP", ShowAutoReleaseTooltip)
    Layout.Row(autoReleaseRow, { autoReleaseLabel, autoReleaseToggle }, Spacing.LARGE)

    tacticsSection:SetContentHeight(tacticsBody:GetHeight())
    tacticsSection:RefreshContentInteractive()

    reminderSection = FeatureSection.Create(body, {
        title = L.ULATEK_MECHANIC_REMINDER,
        divider = true,
        toggle = false,
        onStackHeightChanged = SyncPanelContentHeight,
    })
    reminderBody = Layout.Stack(reminderSection.content, { paddingY = Spacing.SMALL, spacing = Spacing.SMALL })

    ---@param cell Frame
    ---@param isEnabled fun(): boolean
    ---@param setEnabled fun(enabled: boolean)
    ---@param labelText string
    ---@param hintOptions UlatekReminderHintOptions
    local function AddReminderCheckbox(cell, isEnabled, setEnabled, labelText, hintOptions)
        local box = Checkbox.Create(cell)
        box:SetChecked(isEnabled())
        box:SetScript("OnClick", function(self)
            setEnabled(self:GetChecked())
            self:SetChecked(isEnabled())
        end)
        local hint = CreateReminderHint(cell, labelText, hintOptions)
        hint:SetScript("OnClick", function()
            box:Click()
        end)
        Layout.Row(cell, { hint, box }, 0)
    end

    local firstRow = reminderBody:AddRow(Sizes.CONTROL_ROW_HEIGHT)
    local wavesCell, wretchCell = Layout.SplitRow(firstRow, Spacing.MEDIUM)
    local wavesBox = Checkbox.Create(wavesCell)
    local wavesReminderOn = Ulatek:IsCausticWavesReminderEnabled()
    wavesBox:SetChecked(wavesReminderOn)
    wavesBox:SetScript("OnClick", function(self)
        Ulatek:SetCausticWavesReminderEnabled(self:GetChecked())
        local enabled = Ulatek:IsCausticWavesReminderEnabled()
        self:SetChecked(enabled)
        WavesCustomDrawer.SetReminderEnabled(enabled)
    end)
    local wavesHint = CreateReminderHint(wavesCell, L.ULATEK_CAUSTIC_WAVES, { spellId = CAUSTIC_WAVES_SPELL_ID })
    wavesHint:SetScript("OnClick", function()
        wavesBox:Click()
    end)
    local waveToggleButton = Widgets.CreateTextButton(wavesCell, L.ULATEK_CAUSTIC_CUSTOM, WavesCustomDrawer.Toggle)
    Widgets.AttachTooltip(waveToggleButton, "ANCHOR_TOP", function(tooltip)
        tooltip:SetText(L.ULATEK_CAUSTIC_CUSTOM_TOOLTIP)
    end)
    Layout.Row(wavesCell, { wavesHint, wavesBox }, 0)
    waveToggleButton:SetPoint("LEFT", wavesBox, "RIGHT", Spacing.SMALL, 0)

    AddReminderCheckbox(wretchCell, function()
        return Ulatek:IsWretchAoeReminderEnabled()
    end, function(enabled)
        Ulatek:SetWretchAoeReminderEnabled(enabled)
    end, L.ULATEK_WRETCH_AOE, { spellId = WRETCH_AOE_SPELL_ID })

    local secondRow = reminderBody:AddRow(Sizes.CONTROL_ROW_HEIGHT)
    local damageAmpCell = Layout.SplitRow(secondRow, Spacing.MEDIUM)
    AddReminderCheckbox(damageAmpCell, function()
        return Ulatek:IsDamageAmpReminderEnabled()
    end, function(enabled)
        Ulatek:SetDamageAmpReminderEnabled(enabled)
    end, L.ULATEK_DAMAGE_AMP, { spellId = DAMAGE_AMP_SPELL_ID })

    local blockLineRow = reminderBody:AddRow(Sizes.CONTROL_ROW_HEIGHT)
    local blockLineHint = CreateReminderHint(blockLineRow, L.ULATEK_BLOCK_LINE, { spellId = BLOCK_LINE_SPELL_ID })
    local blockLineGroups = {
        AddLabeledCheckbox(blockLineRow, function()
            return Ulatek:IsBlockLineP1FirstReminderEnabled()
        end, function(enabled)
            Ulatek:SetBlockLineP1FirstReminderEnabled(enabled)
        end, L.ULATEK_BLOCK_LINE_P1_FIRST),
        AddLabeledCheckbox(blockLineRow, function()
            return Ulatek:IsBlockLineP1SecondReminderEnabled()
        end, function(enabled)
            Ulatek:SetBlockLineP1SecondReminderEnabled(enabled)
        end, L.ULATEK_BLOCK_LINE_P1_SECOND),
        AddLabeledCheckbox(blockLineRow, function()
            return Ulatek:IsBlockLineP3ReminderEnabled()
        end, function(enabled)
            Ulatek:SetBlockLineP3ReminderEnabled(enabled)
        end, L.ULATEK_BLOCK_LINE_P3),
    }
    Layout.Row(blockLineRow, { blockLineHint, blockLineGroups[1] }, 0)
    for index = 2, #blockLineGroups do
        blockLineGroups[index]:ClearAllPoints()
        blockLineGroups[index]:SetPoint("LEFT", blockLineGroups[index - 1], "RIGHT", PHASE_GROUP_GAP, 0)
    end

    wavesDrawerGap = reminderBody:AddRow(0, 0)
    wavesDrawerRow = reminderBody:AddRow(0, 0)
    WavesCustomDrawer.Create(wavesDrawerRow, {
        toggleButton = waveToggleButton,
        reminderEnabled = wavesReminderOn,
        onLayoutChanged = SyncReminderLayout,
    })

    CreatePhaseDivider(reminderBody:AddRow(PHASE_DIVIDER_HEIGHT), L.ULATEK_REMINDER_P2)

    local p2FirstRow = reminderBody:AddRow(Sizes.CONTROL_ROW_HEIGHT)
    local gatewayCell, pullLineCell = Layout.SplitRow(p2FirstRow, Spacing.MEDIUM)
    AddReminderCheckbox(gatewayCell, function()
        return Ulatek:IsP2GatewayReminderEnabled()
    end, function(enabled)
        Ulatek:SetP2GatewayReminderEnabled(enabled)
    end, L.ULATEK_P2_GATEWAY, { icon = P2_GATEWAY_ICON })
    AddReminderCheckbox(pullLineCell, function()
        return Ulatek:IsP2PullLineReminderEnabled()
    end, function(enabled)
        Ulatek:SetP2PullLineReminderEnabled(enabled)
    end, L.ULATEK_P2_PULL_LINE, { spellId = P2_PULL_LINE_SPELL_ID })

    local p2SecondRow = reminderBody:AddRow(Sizes.CONTROL_ROW_HEIGHT)
    BuildBigEggsReminderRow(p2SecondRow)

    local p2ThirdRow = reminderBody:AddRow(Sizes.CONTROL_ROW_HEIGHT)
    local serpentInterruptCell = Layout.SplitRow(p2ThirdRow, Spacing.MEDIUM)
    AddReminderCheckbox(serpentInterruptCell, function()
        return Ulatek:IsP2SerpentInterruptReminderEnabled()
    end, function(enabled)
        Ulatek:SetP2SerpentInterruptReminderEnabled(enabled)
    end, L.ULATEK_P2_SERPENT_INTERRUPT, { spellId = P2_SERPENT_INTERRUPT_SPELL_ID })

    CreatePhaseDivider(reminderBody:AddRow(PHASE_DIVIDER_HEIGHT), L.ULATEK_REMINDER_P25)

    local soakRow = reminderBody:AddRow(Sizes.CONTROL_ROW_HEIGHT)
    local soakReminderCell = Layout.SplitRow(soakRow, Spacing.MEDIUM)
    AddReminderCheckbox(soakReminderCell, function()
        return Ulatek:IsP25SoakReminderEnabled()
    end, function(enabled)
        Ulatek:SetP25SoakReminderEnabled(enabled)
        if LayoutEditor.IsEditing() then
            LayoutEditor.Refresh()
        end
    end, L.ULATEK_P25_SOAK, { spellId = P25_SOAK_SPELL_ID })

    CreatePhaseDivider(reminderBody:AddRow(PHASE_DIVIDER_HEIGHT), L.ULATEK_REMINDER_P3)

    local p3Row = reminderBody:AddRow(Sizes.CONTROL_ROW_HEIGHT)
    local p3DestroyCell, p3SerpentsBiteCell = Layout.SplitRow(p3Row, Spacing.MEDIUM)
    AddReminderCheckbox(p3DestroyCell, function()
        return Ulatek:IsP3DestroyPlatformReminderEnabled()
    end, function(enabled)
        Ulatek:SetP3DestroyPlatformReminderEnabled(enabled)
    end, L.ULATEK_P3_DESTROY_PLATFORM, { spellId = P3_DESTROY_PLATFORM_SPELL_ID })
    AddReminderCheckbox(p3SerpentsBiteCell, function()
        return Ulatek:IsP3SerpentsBiteReminderEnabled()
    end, function(enabled)
        Ulatek:SetP3SerpentsBiteReminderEnabled(enabled)
    end, L.ULATEK_P3_SERPENTS_BITE, { spellId = P3_SERPENTS_BITE_SPELL_ID })

    reminderSection:SetContentHeight(reminderBody:GetHeight())
    reminderSection:RefreshContentInteractive()

    local serpentsBitePreviewButton
    local serpentsBiteHighlightSection = FeatureSection.Create(body, {
        title = L.ULATEK_SECTION_SERPENTS_BITE_HIGHLIGHT,
        divider = true,
        enabled = Ulatek:IsSerpentsBiteHighlightEnabled(),
        onEnabledChanged = function(enabled)
            Ulatek:SetSerpentsBiteHighlightEnabled(enabled)
            if not enabled and serpentsBitePreviewButton then
                serpentsBitePreviewButton:StopPreview()
            end
        end,
    })
    local serpentsBiteHeaderActions = CreateFrame("Frame", nil, serpentsBiteHighlightSection)
    serpentsBiteHeaderActions:SetHeight(Sizes.CONTROL_HEIGHT)
    local serpentsBiteMoreSettingsButton = Widgets.CreateMoreSettingsButton(
        serpentsBiteHeaderActions,
        "boss_alert",
        L.BOSS_ALERT_MORE_SETTINGS_TOOLTIP
    )
    local function SyncSerpentsBiteHeaderActions()
        if serpentsBitePreviewButton then
            serpentsBiteHeaderActions:SetWidth(
                serpentsBiteMoreSettingsButton:GetWidth() + Spacing.MEDIUM + serpentsBitePreviewButton:GetWidth()
            )
        end
    end
    serpentsBitePreviewButton = RaidFrameHighlight.CreatePreviewButton(serpentsBiteHeaderActions, {
        getColor = function()
            return Ulatek:GetSerpentsBiteHighlightColor()
        end,
        isEnabled = function()
            return Ulatek:IsSerpentsBiteHighlightEnabled()
        end,
        onResized = SyncSerpentsBiteHeaderActions,
        stopOnHide = { content, serpentsBiteHighlightSection },
    })
    serpentsBitePreviewButton:SetPoint("RIGHT", serpentsBiteHeaderActions, "RIGHT")
    serpentsBiteMoreSettingsButton:SetPoint("RIGHT", serpentsBitePreviewButton, "LEFT", -Spacing.MEDIUM, 0)
    SyncSerpentsBiteHeaderActions()
    function serpentsBiteHeaderActions:SetEnabled(isEnabled)
        serpentsBitePreviewButton:SetEnabled(isEnabled)
        self:SetAlpha(1)
    end
    serpentsBiteHighlightSection:SetHeaderAction(serpentsBiteHeaderActions)

    local serpentsBiteHighlightHint = Widgets.CreateLabel(
        serpentsBiteHighlightSection.titleLabel:GetParent(),
        Fonts.SMALL_MUTED,
        L.ULATEK_SERPENTS_BITE_HIGHLIGHT_HINT
    )
    serpentsBiteHighlightHint:SetJustifyH("LEFT")
    serpentsBiteHighlightHint:SetWordWrap(false)
    serpentsBiteHighlightHint:SetPoint("LEFT", serpentsBiteHighlightSection.titleLabel, "RIGHT", Spacing.MEDIUM, 0)
    serpentsBiteHighlightHint:SetPoint("RIGHT", serpentsBiteHeaderActions, "LEFT", -Spacing.MEDIUM, 0)

    local serpentsBiteHighlightBody =
        Layout.Stack(serpentsBiteHighlightSection.content, { paddingY = Spacing.SMALL, spacing = 0 })
    local serpentsBiteColorRow = serpentsBiteHighlightBody:AddRow(Sizes.CONTROL_ROW_HEIGHT, 0)

    local function ResolveSerpentsBiteColor()
        return Ulatek:GetSerpentsBiteHighlightColor() or RaidFrameHighlight.GetDefaultColor()
    end

    local serpentsBiteColorLabel =
        Widgets.CreateLabel(serpentsBiteColorRow, Fonts.BODY, L.ULATEK_SERPENTS_BITE_HIGHLIGHT_COLOR)
    serpentsBiteColorLabel:SetJustifyH("LEFT")
    local serpentsBiteColorSwatch
    local serpentsBiteColorResetButton

    local function SyncSerpentsBiteColorControls()
        if serpentsBiteColorSwatch then
            serpentsBiteColorSwatch:SetColor(ResolveSerpentsBiteColor())
        end
        if serpentsBiteColorResetButton then
            serpentsBiteColorResetButton:SetShown(Ulatek:GetSerpentsBiteHighlightColor() ~= nil)
        end
    end

    serpentsBiteColorSwatch = ColorSwatch.Create(serpentsBiteColorRow, ResolveSerpentsBiteColor(), function(color)
        if not Ulatek:IsSerpentsBiteHighlightEnabled() then
            SyncSerpentsBiteColorControls()
            return
        end
        Ulatek:SetSerpentsBiteHighlightColor(color)
        SyncSerpentsBiteColorControls()
        serpentsBitePreviewButton:UpdatePreviewColor()
    end)
    serpentsBiteColorResetButton =
        Widgets.CreateTextButton(serpentsBiteColorRow, L.COMMON_RESTORE_DEFAULTS, function()
            if not Ulatek:IsSerpentsBiteHighlightEnabled() then
                return
            end
            Ulatek:ResetSerpentsBiteHighlightColor()
            SyncSerpentsBiteColorControls()
            serpentsBitePreviewButton:UpdatePreviewColor()
        end)
    Layout.Row(
        serpentsBiteColorRow,
        { serpentsBiteColorLabel, serpentsBiteColorSwatch, serpentsBiteColorResetButton },
        Spacing.LARGE
    )
    SyncSerpentsBiteColorControls()
    content:HookScript("OnShow", SyncSerpentsBiteColorControls)

    serpentsBiteHighlightSection:SetContentHeight(serpentsBiteHighlightBody:GetHeight())
    serpentsBiteHighlightSection:RefreshContentInteractive()

    local tailLocatorSection = FeatureSection.Create(body, {
        title = L.ULATEK_SECTION_TAIL_LOCATOR,
        divider = true,
        enabled = Ulatek:IsTailLocatorEnabled(),
        onEnabledChanged = function(enabled)
            Ulatek:SetTailLocatorEnabled(enabled)
            if not enabled then
                StopTailLocatorPreview()
            else
                SyncTailLocatorPreviewButton()
            end
        end,
    })
    local tailColorSwatch
    local tailWidthSlider

    tailLocatorHeaderActions = CreateFrame("Frame", nil, tailLocatorSection)
    tailLocatorHeaderActions:SetHeight(Sizes.CONTROL_HEIGHT)

    tailLocatorPreviewButton = Widgets.CreateButton(tailLocatorHeaderActions, L.COMMON_PREVIEW, function()
        if not Ulatek:IsTailLocatorEnabled() then
            return
        end
        if TailBeam.IsPreviewing() then
            StopTailLocatorPreview()
        else
            TailBeam.Start("target")
            SyncTailLocatorPreviewButton()
        end
    end)
    Widgets.AttachTooltip(tailLocatorPreviewButton, "ANCHOR_TOP", function(tooltip)
        tooltip:SetText(L.ULATEK_TAIL_LOCATOR_PREVIEW_TOOLTIP)
    end)

    tailLocatorResetButton = Widgets.CreateTextButton(tailLocatorHeaderActions, L.COMMON_RESTORE_DEFAULTS, function()
        if not Ulatek:IsTailLocatorEnabled() then
            return
        end
        Ulatek:ResetTailLocatorAppearance()
        if tailColorSwatch then
            tailColorSwatch:SetColor(Ulatek:GetTailLocatorColor())
        end
        if tailWidthSlider then
            tailWidthSlider:SetValue(Ulatek:GetTailLocatorWidth())
        end
        TailBeam.ApplyAppearance()
    end)

    tailLocatorPreviewButton:SetPoint("RIGHT", tailLocatorHeaderActions, "RIGHT")
    tailLocatorResetButton:SetPoint("RIGHT", tailLocatorPreviewButton, "LEFT", -Spacing.MEDIUM, 0)
    function tailLocatorHeaderActions:SetEnabled(isEnabled)
        tailLocatorResetButton:SetEnabled(isEnabled)
        tailLocatorPreviewButton:SetEnabled(isEnabled)
        self:SetAlpha(1)
    end
    tailLocatorSection:SetHeaderAction(tailLocatorHeaderActions)
    TailBeam.SetOnPreviewStopped(SyncTailLocatorPreviewButton)
    SyncTailLocatorPreviewButton()

    local tailLocatorHint =
        Widgets.CreateLabel(tailLocatorSection.titleLabel:GetParent(), Fonts.SMALL_MUTED, L.ULATEK_TAIL_LOCATOR_HINT)
    tailLocatorHint:SetJustifyH("LEFT")
    tailLocatorHint:SetWordWrap(false)
    tailLocatorHint:SetPoint("LEFT", tailLocatorSection.titleLabel, "RIGHT", Spacing.MEDIUM, 0)
    tailLocatorHint:SetPoint("RIGHT", tailLocatorHeaderActions, "LEFT", -Spacing.MEDIUM, 0)

    local tailLocatorBody = Layout.Stack(tailLocatorSection.content, { paddingY = Spacing.SMALL, spacing = 0 })
    local tailAppearanceRow = tailLocatorBody:AddRow(Sizes.CONTROL_ROW_HEIGHT, 0)
    local tailColorCell, tailWidthCell = Layout.SplitRow(tailAppearanceRow, Spacing.MEDIUM)

    local tailColorLabel = Widgets.CreateLabel(tailColorCell, Fonts.BODY, L.ULATEK_TAIL_LOCATOR_COLOR)
    tailColorLabel:SetJustifyH("LEFT")
    tailColorSwatch = ColorSwatch.Create(tailColorCell, Ulatek:GetTailLocatorColor(), function(color)
        if not Ulatek:IsTailLocatorEnabled() then
            tailColorSwatch:SetColor(Ulatek:GetTailLocatorColor())
            return
        end
        Ulatek:SetTailLocatorColor(color)
        tailColorSwatch:SetColor(Ulatek:GetTailLocatorColor())
        TailBeam.ApplyAppearance()
    end)
    Layout.Row(tailColorCell, { tailColorLabel, tailColorSwatch }, Spacing.LARGE)

    local tailWidthLabel = Widgets.CreateLabel(tailWidthCell, Fonts.BODY, L.ULATEK_TAIL_LOCATOR_WIDTH)
    tailWidthSlider = Slider.Create(
        tailWidthCell,
        Ulatek.TAIL_LOCATOR_WIDTH_MIN,
        Ulatek.TAIL_LOCATOR_WIDTH_MAX,
        Ulatek.TAIL_LOCATOR_WIDTH_STEP,
        { percentage = true }
    )
    tailWidthSlider:SetValue(Ulatek:GetTailLocatorWidth())
    tailWidthSlider:SetScript("OnValueChanged", function(_, rawValue)
        if not Ulatek:IsTailLocatorEnabled() then
            return
        end
        Ulatek:SetTailLocatorWidth(rawValue)
        TailBeam.ApplyAppearance()
    end)
    Layout.PlaceSlider(tailWidthCell, tailWidthLabel, tailWidthSlider)

    tailLocatorSection:SetContentHeight(tailLocatorBody:GetHeight())
    tailLocatorSection:RefreshContentInteractive()

    -- Collapse hides this page; only closing the settings window should end previews.
    local getFrame = ns.MainPanel and ns.MainPanel.GetFrame
    local mainPanel = getFrame and ns.MainPanel:GetFrame()
    if mainPanel then
        mainPanel:HookScript("OnHide", StopTailLocatorPreview)
    end

    local markersSection = FeatureSection.Create(body, {
        title = L.ULATEK_SECTION_MARKERS,
        divider = true,
        toggle = false,
    })
    local headerActions = CreateFrame("Frame", nil, markersSection)
    headerActions:SetHeight(Sizes.CONTROL_HEIGHT)
    syncButton = Widgets.CreateButton(headerActions, L.COMMON_SYNC_TO_RAID, function()
        Ulatek:BroadcastCornerMarkers()
    end, "accent")
    resetButton = Widgets.CreateTextButton(headerActions, L.COMMON_RESTORE_DEFAULTS, function()
        Ulatek:ResetCornerMarkers()
    end)
    syncButton:SetPoint("RIGHT", headerActions, "RIGHT")
    resetButton:SetPoint("RIGHT", syncButton, "LEFT", -Spacing.MEDIUM, 0)
    function headerActions:SetEnabled(isEnabled)
        syncButton:SetEnabled(isEnabled)
        resetButton:SetEnabled(isEnabled)
        self:SetAlpha(1)
    end
    markersHeaderActions = headerActions
    markersSection:SetHeaderAction(headerActions)
    UpdateResetButton()

    local hint = Widgets.CreateLabel(markersSection.titleLabel:GetParent(), Fonts.SMALL_MUTED, L.ULATEK_MARKERS_HINT)
    hint:SetJustifyH("LEFT")
    hint:SetWordWrap(false)
    hint:SetPoint("LEFT", markersSection.titleLabel, "RIGHT", Spacing.MEDIUM, 0)

    local markersBody = Layout.Stack(markersSection.content, { paddingY = Spacing.SMALL, spacing = Spacing.SMALL })
    local editorRow = markersBody:AddRow(Map.GetArenaRowHeight(EDITOR_ARENA_SIZE))
    local editorArena = Map.CreateArenaRow(editorRow, { size = EDITOR_ARENA_SIZE, onCornerMarkerClick = ShowPicker })
    local function CenterEditorArena()
        local width = editorRow:GetWidth()
        if width and width > 0 then
            editorArena.inset = math.max(0, (width - editorArena.width) / 2)
        end
        Map.LayoutArenaRow(editorArena)
    end
    editorRow:SetScript("OnSizeChanged", CenterEditorArena)
    CenterEditorArena()

    markersSection:SetContentHeight(markersBody:GetHeight())
    markersSection:RefreshContentInteractive()

    -- Zero default spacing so a hidden pad does not leave a gap after markers.
    tacticalPadGap = body:AddRow(0, 0)
    tacticalPad = FeatureSection.Create(body, {
        title = L.ULATEK_SECTION_TACTICAL_PAD,
        divider = true,
        toggle = false,
        spacingBefore = 0,
        onStackHeightChanged = SyncTacticalPadVisibility,
    })
    local startTest = Widgets.CreateButton(tacticalPad, L.COMMON_START_TEST, Window.StartPreview)
    tacticalPad:SetHeaderAction(startTest)

    local padHint =
        Widgets.CreateLabel(tacticalPad.titleLabel:GetParent(), Fonts.SMALL_MUTED, L.ULATEK_TACTICAL_PAD_HINT)
    padHint:SetJustifyH("LEFT")
    padHint:SetWordWrap(false)
    padHint:SetPoint("LEFT", tacticalPad.titleLabel, "RIGHT", Spacing.MEDIUM, 0)
    padHint:SetPoint("RIGHT", startTest, "LEFT", -Spacing.MEDIUM, 0)

    local padBody = Layout.Stack(tacticalPad.content, { paddingY = Spacing.SMALL, spacing = Spacing.SMALL })
    local sliderRow = padBody:AddRow(Sizes.CONTROL_ROW_HEIGHT)
    local scaleCell, rateCell = Layout.SplitRow(sliderRow, Spacing.MEDIUM)

    local scaleLabel = Widgets.CreateLabel(scaleCell, Fonts.BODY, L.COMMON_SCALE)
    local scaleSlider = Slider.Create(
        scaleCell,
        Ulatek.PAD_SCALE_MIN,
        Ulatek.PAD_SCALE_MAX,
        Ulatek.PAD_SCALE_STEP,
        { percentage = true }
    )
    Widgets.AttachTooltip(scaleSlider, "ANCHOR_BOTTOM", function(tooltip)
        tooltip:SetText(L.ULATEK_TACTICAL_PAD_SCALE_TOOLTIP)
    end)
    scaleSlider:SetValue(Ulatek:GetTacticalPadScale())
    scaleSlider:SetScript("OnValueChanged", function(_, rawValue)
        Ulatek:SetTacticalPadScale(rawValue)
        Window.ApplyScale(Ulatek:GetTacticalPadScale())
    end)
    Layout.PlaceSlider(scaleCell, scaleLabel, scaleSlider)

    local rateLabel = Widgets.CreateLabel(rateCell, Fonts.BODY, L.ULATEK_TACTICAL_PAD_TEST_RATE)
    local rateSlider =
        Slider.Create(rateCell, Ulatek.PAD_TEST_RATE_MIN, Ulatek.PAD_TEST_RATE_MAX, Ulatek.PAD_TEST_RATE_STEP)
    Widgets.AttachTooltip(rateSlider, "ANCHOR_BOTTOM", function(tooltip)
        tooltip:SetText(L.ULATEK_TACTICAL_PAD_TEST_RATE_TOOLTIP)
    end)
    rateSlider:SetValue(Ulatek:GetTacticalPadTestRate())
    rateSlider:SetScript("OnValueChanged", function(_, rawValue)
        Ulatek:SetTacticalPadTestRate(rawValue)
    end)
    Layout.PlaceSlider(rateCell, rateLabel, rateSlider)

    tacticalPad:SetContentHeight(padBody:GetHeight())
    tacticalPad:RefreshContentInteractive()

    SyncTacticalPadVisibility()
    return body:GetHeight()
end

function Ulatek:OnEnable()
    LayoutEditor.RegisterScope({
        id = SCOPE_ID,
        label = L.LAYOUT_EDIT_SCOPE_BOSS:format(L.ULATEK_TITLE),
        order = 8,
        elementIds = { Window.LAYOUT_ID, SoakTimelineUI.LAYOUT_ID, ns.Callout.LAYOUT_ID },
        prepare = function()
            Window.Ensure()
            SoakTimelineUI.Ensure()
            ns.Callout.Ensure()
        end,
    })
    ns.Callout.SetScopePreview(
        SCOPE_ID,
        L.ULATEK_WRETCH_AOE_CALLOUT,
        Timeline.GetSchedule(Instance.DIFFICULTY_MYTHIC_RAID).wretchAoe.leadTime
    )
    ns.MainPanel:RegisterSection({
        title = L.ULATEK_TITLE,
        group = ns.PanelGroups.VENOMOUS_ABYSS,
        build = function(container)
            local height = BuildContent(container)
            container:HookScript("OnShow", UpdateCommanderControls)
            container:HookScript("OnHide", HidePicker)
            return height
        end,
    })
    ns.Api.Group.OnChanged(UpdateCommanderControls)
    self:ListenForBroadcasts()
    self:ListenForEncounter()
    self:ListenForAutoRelease()
    self:ListenForSerpentsBite()
    -- Secure callout buttons must be created out of combat; OnEnable runs before pulls.
    Window.Ensure()
    Window.ListenForCombatDeferral()
end

function Ulatek:OnCornerMarkersChanged()
    Map.RefreshCornerMarkers()
    UpdateResetButton()
end

function Ulatek:OnSignalEncodingChanged()
    Window.UpdateMacroClicks()
end
