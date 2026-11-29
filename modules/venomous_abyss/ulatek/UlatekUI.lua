-- Settings page for Ulatek tactics, mechanic reminders, and arena corner markers.
local _, ns = ...
local Internals = ns.Modules.Internals("Ulatek")
local L = ns.L
local Assets = ns.Assets
local Combat = ns.Api.Combat
local Checkbox = ns.Checkbox
local FeatureSection = ns.FeatureSection
local Layout = ns.Layout
local LayoutEditor = ns.LayoutEditor
local Slider = ns.Slider
local Widgets = ns.Widgets
local AddonCheckPanel = ns.AddonCheckPanel

local Colors = Assets.Colors
local Fonts = Assets.Fonts
local Sizes = Assets.Sizes
local Spacing = Assets.Spacing

local Ulatek = ns.Modules.Get("Ulatek")
local Map = Internals.Map
local Timeline = Internals.Timeline
local Window = Internals.Window
local Instance = ns.Api.Instance
local Spell = ns.Api.Spell

local SCOPE_ID = "ulatek"

local CAUSTIC_WAVES_SPELL_ID = 1298570
local WRETCH_AOE_SPELL_ID = 1310763
local P25_SOAK_SPELL_ID = 1300012
-- Demonic Gateway icon; not a spell, so the reminder label has no tooltip.
local P2_GATEWAY_ICON = 607512
-- 20px icon + 8px gap + name; matches Coiled Altar's reminder row rhythm.
local SPELL_ICON_SIZE = 20
local SPELL_ICON_CROP = 0.08
local SPELL_HINT_GAP = 8
local REMINDER_LABEL_WIDTH = 100
local WAVE_CUSTOM_CLEAR_SIZE = 14
-- Matches Widgets / FeatureSection fade for locked text buttons.
local WAVE_CUSTOM_DISABLED_ALPHA = 0.4
local WAVE_MATRIX_HEADER_HEIGHT = Sizes.CONTROL_HEIGHT
local WAVE_CUSTOM_SLOTS = Ulatek.CAUSTIC_WAVE_CUSTOM_SLOTS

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
local roleLabel
local roleStatus
local createMacrosButton
local addonCheckButton
---@type AddonCheckPanel|nil
local addonCheckPanel
local panelBody
local panelContainer
local tacticsSection
local tacticsBody
local createMacrosRow
local macrosGap
local tacticalPad
local tacticalPadGap
local reminderSection
local reminderBody
local wavesDrawerGap
local wavesDrawerRow
local wavesDrawer
local wavesDrawerHeight = 0
local wavesDrawerOpen = false
local wavesReminderOn = false
local waveToggleButton
local waveResetAllButton
---@type table<string, EditBox>
local waveCustomFields = {}

---@param holder Frame
---@param texture Texture
local function ApplyCroppedSpellIcon(holder, texture)
    texture:SetAllPoints()
    texture:SetTexCoord(SPELL_ICON_CROP, 1 - SPELL_ICON_CROP, SPELL_ICON_CROP, 1 - SPELL_ICON_CROP)
    local r, g, b, a = Widgets.UnpackColor(Colors.BORDER)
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
---@param options UlatekReminderHintOptions
---@return Button
local function CreateReminderHint(parent, labelText, options)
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
            tooltip:AddLine(L.ULATEK_MARKER_SWAP, Widgets.UnpackColor(Colors.TEXT_MUTED))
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

    local frame = Widgets.CreateSurface(blocker, Colors.SURFACE_RAISED, Colors.BORDER)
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
        Widgets.ApplyBackdrop(cell, Colors.SURFACE, cell.marker == current and Colors.MENU_ACCENT or Colors.BORDER)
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

---Macro status beside the create button: green when macros exist, red on create failure, empty otherwise.
---@param message string|nil
---@param color table|nil  Assets color; defaults to ERROR when message is set.
local function SetRoleStatus(message, color)
    if not roleStatus then
        return
    end
    roleStatus:SetText(message or "")
    if message and message ~= "" then
        roleStatus:SetTextColor(Widgets.UnpackColor(color or Colors.ERROR))
    end
end

---Restores lasting macro status for the raid leader (drops transient create errors).
local function UpdateRoleStatus()
    if not Ulatek:IsRaidCommander() then
        SetRoleStatus(nil)
        return
    end
    if Ulatek:HasAllSignalMacros() then
        SetRoleStatus(L.ULATEK_MACROS_READY, Colors.SUCCESS)
    else
        SetRoleStatus(L.ULATEK_MACROS_NEEDED, Colors.WARNING)
    end
end

local function SyncPanelContentHeight()
    if panelContainer and panelBody then
        panelContainer:SetContentHeight(panelBody:GetHeight())
    end
end

---Shows or collapses the commander-only macros row inside Tactics and refreshes heights.
local function SyncCommanderActions()
    if not tacticsSection or not tacticsBody or not createMacrosRow then
        return
    end
    local shown = Ulatek:IsRaidCommander()
    createMacrosRow:SetShown(shown)
    tacticsBody:SetEntryHeight(createMacrosRow, shown and Sizes.CONTROL_ROW_HEIGHT or 0)
    if macrosGap then
        macrosGap:SetShown(shown)
        tacticsBody:SetEntryHeight(macrosGap, shown and Spacing.SMALL or 0)
    end
    tacticsSection:SetContentHeight(tacticsBody:GetHeight())
    tacticsSection:RefreshContentInteractive()
    SyncPanelContentHeight()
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

local function HideAddonCheckPanel()
    if addonCheckPanel then
        addonCheckPanel:Hide()
    end
end

local function EnsureAddonCheckPanel()
    if addonCheckPanel then
        return addonCheckPanel
    end
    addonCheckPanel = AddonCheckPanel.Create({
        moduleId = Ulatek.ADDON_CHECK_MODULE_ID,
        name = "NewEraToolsUlatekAddonCheck",
        title = L.ADDONCHECK_TITLE,
        columns = Ulatek.AddonCheckColumns(),
        validator = Ulatek.ValidateAddonCheckConfig,
    })
    return addonCheckPanel
end

local function ShowAddonCheckPanel()
    if not Ulatek:IsRaidCommander() then
        return
    end
    EnsureAddonCheckPanel():Show()
end

local function UpdateCommanderControls()
    if roleLabel then
        ns.RaidRoleModeLabel.Update(roleLabel)
    end
    LayoutMarkersHeaderActions()
    SyncCommanderActions()
    local isCommander = Ulatek:IsRaidCommander()
    if not isCommander then
        HideAddonCheckPanel()
    end
    if createMacrosButton then
        createMacrosButton:SetEnabled(isCommander)
        createMacrosButton:SetAlpha(1)
    end
    if addonCheckButton then
        addonCheckButton:SetEnabled(isCommander)
        addonCheckButton:SetAlpha(1)
    end
    UpdateRoleStatus()
    SyncTacticalPadVisibility()
    Window.Update()
    Window.UpdateMacroClicks()
    if LayoutEditor.IsEditing() then
        LayoutEditor.Refresh()
    end
end

---@param slot string
---@return string|nil
local function GetWaveCustomText(slot)
    return Ulatek:GetCausticWaveCustomText(slot)
end

---@param slot string
---@param text string|nil
local function SetWaveCustomText(slot, text)
    Ulatek:SetCausticWaveCustomText(slot, text)
end

---@return integer
local function CountWaveCustomTexts()
    local count = 0
    for _, slot in ipairs(WAVE_CUSTOM_SLOTS) do
        if GetWaveCustomText(slot) then
            count = count + 1
        end
    end
    return count
end

---@param button Button
---@param allowed fun(): boolean
local function LockButtonEnabled(button, allowed)
    function button:SetEnabled(enabled)
        local interact = enabled == true and allowed()
        if interact then
            self:Enable()
            self:SetAlpha(1)
        else
            self:Disable()
            self:SetAlpha(WAVE_CUSTOM_DISABLED_ALPHA)
        end
    end
end

---@param slot UlatekCausticWaveCustomSlot
---@return string
local function WaveCustomPlaceholderText(slot)
    local dodge = L.ULATEK_CAUSTIC_WAVES_LEFT_THEN_RIGHT
    if slot == "left_left" or slot == "left_right" then
        dodge = L.ULATEK_CAUSTIC_WAVES_RIGHT_THEN_LEFT
    end
    return string.format(L.ULATEK_CAUSTIC_CUSTOM_PLACEHOLDER, dodge)
end

---@param field EditBox
local function RefreshWaveCustomField(field)
    local value = GetWaveCustomText(field.slot)
    local focused = field.HasFocus and field:HasFocus()
    if not focused then
        field:SetText(value or "")
    end
    local customized = value ~= nil
    if focused then
        field:SetBackdropBorderColor(Widgets.UnpackColor(Colors.MENU_ACCENT))
        field.placeholder:Hide()
    elseif customized then
        field:SetBackdropBorderColor(Widgets.UnpackColor(Colors.MENU_ACCENT))
        field.placeholder:Hide()
    else
        field:SetBackdropBorderColor(Widgets.UnpackColor(Colors.BORDER))
        field.placeholder:Show()
    end
    field:SetTextColor(Widgets.UnpackColor(customized and Colors.TEXT_PRIMARY or Colors.TEXT_HINT))
    if field.clearButton then
        field.clearButton:SetShown(customized)
    end
end

local function RefreshWaveCustomChrome()
    local count = CountWaveCustomTexts()
    if waveToggleButton then
        local label = count > 0 and string.format(L.ULATEK_CAUSTIC_CUSTOM_COUNT, count) or L.ULATEK_CAUSTIC_CUSTOM
        waveToggleButton:SetText(label)
        waveToggleButton:SetSize(waveToggleButton:GetTextWidth() + 2 * Spacing.SMALL, Sizes.CONTROL_HEIGHT)
        waveToggleButton:SetEnabled(true)
    end
    if waveResetAllButton then
        waveResetAllButton:SetEnabled(true)
    end
    for _, field in pairs(waveCustomFields) do
        RefreshWaveCustomField(field)
    end
end

local function SyncReminderLayout()
    if not reminderSection or not reminderBody then
        return
    end
    if wavesDrawerGap then
        reminderBody:SetEntryHeight(wavesDrawerGap, wavesDrawerOpen and Spacing.MEDIUM or 0)
    end
    if wavesDrawerRow then
        reminderBody:SetEntryHeight(wavesDrawerRow, (wavesDrawerOpen and wavesDrawerHeight) or 0)
    end
    reminderSection:SetContentHeight(reminderBody:GetHeight())
    reminderSection:RefreshContentInteractive()
    RefreshWaveCustomChrome()
    SyncPanelContentHeight()
end

---@param open boolean
local function SetWavesDrawerOpen(open)
    wavesDrawerOpen = open == true and wavesReminderOn
    if wavesDrawer then
        wavesDrawer:SetShown(wavesDrawerOpen)
        if not wavesDrawerOpen then
            for _, field in pairs(waveCustomFields) do
                if field.HasFocus and field:HasFocus() then
                    field:ClearFocus()
                end
            end
        end
    end
    SyncReminderLayout()
end

---@param slot string
---@param raw string|nil
local function CommitWaveCustomText(slot, raw)
    SetWaveCustomText(slot, raw)
    RefreshWaveCustomChrome()
end

---@param parent Frame
---@param slot string
---@return EditBox
local function CreateWaveCustomField(parent, slot)
    local box = CreateFrame("EditBox", nil, parent, Assets.Templates.BACKDROP) --[[@as EditBox]]
    Widgets.ApplyBackdrop(box, Colors.SURFACE, Colors.BORDER)
    Widgets.EnsureFonts()
    box:SetFontObject(Fonts.SUBTITLE)
    box:SetHeight(Sizes.INPUT_HEIGHT)
    box:SetAutoFocus(false)
    box:SetMaxLetters(Ulatek.CAUSTIC_WAVE_CUSTOM_MAX_LETTERS)
    box:SetJustifyH("LEFT")
    box:SetTextInsets(Spacing.MEDIUM, WAVE_CUSTOM_CLEAR_SIZE + Spacing.SMALL, 0, 0)
    box.slot = slot

    local placeholder = Widgets.CreateLabel(box, Fonts.SMALL_MUTED, WaveCustomPlaceholderText(slot))
    placeholder:SetJustifyH("LEFT")
    placeholder:SetWordWrap(false)
    placeholder:SetPoint("LEFT", box, "LEFT", Spacing.MEDIUM, 0)
    placeholder:SetPoint("RIGHT", box, "RIGHT", -(WAVE_CUSTOM_CLEAR_SIZE + Spacing.SMALL), 0)
    box.placeholder = placeholder

    local clearButton = CreateFrame("Button", nil, box)
    clearButton:SetSize(WAVE_CUSTOM_CLEAR_SIZE, WAVE_CUSTOM_CLEAR_SIZE)
    clearButton:SetPoint("RIGHT", box, "RIGHT", -Spacing.TINY, 0)
    local clearLabel = Widgets.CreateLabel(clearButton, Fonts.SMALL_MUTED, Assets.Glyphs.CLOSE)
    clearLabel:SetPoint("CENTER")
    clearButton:SetScript("OnClick", function()
        SetWaveCustomText(slot, nil)
        box:SetText("")
        if box.HasFocus and box:HasFocus() then
            box:ClearFocus()
        end
        RefreshWaveCustomChrome()
    end)
    box.clearButton = clearButton

    local function Commit()
        CommitWaveCustomText(slot, box:GetText())
        RefreshWaveCustomField(box)
    end

    box:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
    end)
    box:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
    end)
    box:SetScript("OnEditFocusGained", function(self)
        self.placeholder:Hide()
        self:SetBackdropBorderColor(Widgets.UnpackColor(Colors.MENU_ACCENT))
        self:SetTextColor(Widgets.UnpackColor(Colors.TEXT_PRIMARY))
    end)
    box:SetScript("OnEditFocusLost", function()
        Commit()
    end)
    box:SetScript("OnTextChanged", function(self, userInput)
        if userInput then
            CommitWaveCustomText(slot, self:GetText())
        end
    end)
    function box:SetEnabled(enabled)
        if enabled then
            self:Enable()
        else
            self:Disable()
            if self.HasFocus and self:HasFocus() then
                self:ClearFocus()
            end
        end
    end
    waveCustomFields[slot] = box
    RefreshWaveCustomField(box)
    return box
end

---@param host Frame
---@return Frame drawer, number height
local function CreateWavesCustomDrawer(host)
    local drawer = Widgets.CreateSurface(host, Colors.SURFACE, Colors.BORDER)
    drawer:EnableMouse(true)
    drawer:SetPoint("TOPLEFT")
    drawer:SetPoint("TOPRIGHT")
    local stack = Layout.Stack(drawer, {
        paddingX = Spacing.MEDIUM,
        paddingY = Spacing.SMALL,
        spacing = Spacing.SMALL,
    })

    local headerRow = stack:AddRow(WAVE_MATRIX_HEADER_HEIGHT)
    local gridTop = stack:AddRow(Sizes.CONTROL_ROW_HEIGHT)
    local gridBottom = stack:AddRow(Sizes.CONTROL_ROW_HEIGHT)

    waveResetAllButton = Widgets.CreateTextButton(headerRow, L.ULATEK_CAUSTIC_CUSTOM_RESET_ALL, function()
        if CountWaveCustomTexts() == 0 then
            return
        end
        for _, slot in ipairs(WAVE_CUSTOM_SLOTS) do
            SetWaveCustomText(slot, nil)
        end
        for _, field in pairs(waveCustomFields) do
            field:SetText("")
            if field.HasFocus and field:HasFocus() then
                field:ClearFocus()
            end
        end
        RefreshWaveCustomChrome()
    end)
    LockButtonEnabled(waveResetAllButton, function()
        return wavesReminderOn and CountWaveCustomTexts() > 0
    end)

    local tailLeft = Widgets.CreateLabel(headerRow, Fonts.BODY, L.ULATEK_CAUSTIC_TAIL_LEFT)
    local tailRight = Widgets.CreateLabel(headerRow, Fonts.BODY, L.ULATEK_CAUSTIC_TAIL_RIGHT)
    tailLeft:SetJustifyH("CENTER")
    tailRight:SetJustifyH("CENTER")
    tailLeft:SetWordWrap(false)
    tailRight:SetWordWrap(false)

    local firstLeft = Widgets.CreateLabel(gridTop, Fonts.BODY, L.ULATEK_CAUSTIC_FIRST_LEFT)
    local firstRight = Widgets.CreateLabel(gridBottom, Fonts.BODY, L.ULATEK_CAUSTIC_FIRST_RIGHT)
    firstLeft:SetJustifyH("LEFT")
    firstRight:SetJustifyH("LEFT")
    firstLeft:SetWordWrap(false)
    firstRight:SetWordWrap(false)

    local fieldLeftLeft = CreateWaveCustomField(gridTop, "left_left")
    local fieldLeftRight = CreateWaveCustomField(gridTop, "left_right")
    local fieldRightLeft = CreateWaveCustomField(gridBottom, "right_left")
    local fieldRightRight = CreateWaveCustomField(gridBottom, "right_right")

    local function LayoutMatrix(width)
        if not width or width <= 0 then
            return
        end
        local rowLabelWidth = math.max(
            firstLeft:GetStringWidth() or 0,
            firstRight:GetStringWidth() or 0,
            waveResetAllButton:GetWidth() or 0,
            1
        )
        local gap = Spacing.SMALL
        local usable = math.max(width - rowLabelWidth - gap * 2, 2)
        local colWidth = usable / 2
        local function PlaceHeader(label, col)
            local x = rowLabelWidth + gap + (col - 1) * (colWidth + gap)
            label:ClearAllPoints()
            label:SetWidth(colWidth)
            label:SetPoint("CENTER", headerRow, "LEFT", x + colWidth / 2, 0)
        end
        local function PlaceField(field, row, col)
            local x = rowLabelWidth + gap + (col - 1) * (colWidth + gap)
            field:ClearAllPoints()
            field:SetPoint("LEFT", row, "LEFT", x, 0)
            field:SetSize(colWidth, Sizes.INPUT_HEIGHT)
        end
        waveResetAllButton:ClearAllPoints()
        waveResetAllButton:SetPoint("LEFT", headerRow, "LEFT")
        firstLeft:ClearAllPoints()
        firstLeft:SetPoint("LEFT", gridTop, "LEFT")
        firstLeft:SetWidth(rowLabelWidth)
        firstRight:ClearAllPoints()
        firstRight:SetPoint("LEFT", gridBottom, "LEFT")
        firstRight:SetWidth(rowLabelWidth)
        PlaceHeader(tailLeft, 1)
        PlaceHeader(tailRight, 2)
        PlaceField(fieldLeftLeft, gridTop, 1)
        PlaceField(fieldLeftRight, gridTop, 2)
        PlaceField(fieldRightLeft, gridBottom, 1)
        PlaceField(fieldRightRight, gridBottom, 2)
    end

    Layout.OnWidth(gridTop, LayoutMatrix)
    local height = stack:GetHeight()
    drawer:SetHeight(height)
    drawer:Hide()
    return drawer, height
end

local function BeginEditPosition()
    LayoutEditor.BeginScope(SCOPE_ID)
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

    local editLayout = Widgets.CreateLayoutEditButton(content.header, L.ULATEK_EDIT_POSITION, BeginEditPosition)
    content:SetHeaderAction(editLayout)

    local roleRow = body:AddRow(ns.RaidRoleModeLabel.HEIGHT)
    roleLabel = ns.RaidRoleModeLabel.Create(roleRow, L.ULATEK_RAID_ROLE_MODE_TOOLTIP)

    tacticsSection = FeatureSection.Create(body, {
        title = L.ULATEK_SECTION_TACTICS,
        divider = true,
        toggle = false,
        onStackHeightChanged = SyncPanelContentHeight,
    })
    tacticsBody = Layout.Stack(tacticsSection.content, { paddingY = Spacing.SMALL, spacing = 0 })

    createMacrosRow = tacticsBody:AddRow(Sizes.CONTROL_ROW_HEIGHT, 0)
    local macrosCell, addonCheckCell = Layout.SplitRow(createMacrosRow, Spacing.MEDIUM)
    createMacrosButton = Widgets.CreateButton(macrosCell, L.ULATEK_CREATE_MACROS, function()
        if not Ulatek:IsRaidCommander() then
            return
        end
        if Combat.IsInCombat() or Combat.IsLockedDown() then
            SetRoleStatus(L.ULATEK_RAID_ROLE_IN_COMBAT, Colors.ERROR)
            return
        end
        local ok, createReason = Ulatek:CreateSignalMacros()
        if not ok then
            SetRoleStatus(
                createReason == "combat" and L.ULATEK_RAID_ROLE_IN_COMBAT or L.ULATEK_MACROS_FAILED,
                Colors.ERROR
            )
            return
        end
        SetRoleStatus(L.ULATEK_MACROS_READY, Colors.SUCCESS)
    end, "primary")
    roleStatus = Widgets.CreateLabel(macrosCell, Fonts.SMALL_MUTED)
    roleStatus:SetJustifyH("LEFT")
    createMacrosButton:SetPoint("LEFT", macrosCell, "LEFT")
    roleStatus:SetPoint("LEFT", createMacrosButton, "RIGHT", Spacing.MEDIUM, 0)
    roleStatus:SetPoint("RIGHT", macrosCell, "RIGHT")
    addonCheckButton = Widgets.CreateButton(addonCheckCell, L.ADDONCHECK_BUTTON, function()
        if not Ulatek:IsRaidCommander() then
            return
        end
        ShowAddonCheckPanel()
    end, "primary")
    Widgets.AttachTooltip(addonCheckButton, "ANCHOR_TOP", function(tooltip)
        tooltip:SetText(L.ADDONCHECK_BUTTON_TOOLTIP)
    end)
    addonCheckButton:SetPoint("LEFT", addonCheckCell, "LEFT")

    macrosGap = tacticsBody:AddRow(Spacing.SMALL, 0)
    local groupRow = tacticsBody:AddRow(Sizes.CONTROL_ROW_HEIGHT, 0)
    local p2Cell, soakCell = Layout.SplitRow(groupRow, Spacing.MEDIUM)
    local p2Label = Widgets.CreateLabel(p2Cell, Fonts.BODY, L.ULATEK_P2_GROUP)
    p2Label:SetJustifyH("LEFT")
    local p2Control
    p2Control = Widgets.CreateSegmentedControl(p2Cell, {
        { value = Ulatek.P2_GROUP_LEFT, text = L.ULATEK_P2_GROUP_LEFT },
        { value = Ulatek.P2_GROUP_RIGHT, text = L.ULATEK_P2_GROUP_RIGHT },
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
    wavesReminderOn = Ulatek:IsCausticWavesReminderEnabled()
    wavesBox:SetChecked(wavesReminderOn)
    wavesBox:SetScript("OnClick", function(self)
        Ulatek:SetCausticWavesReminderEnabled(self:GetChecked())
        wavesReminderOn = Ulatek:IsCausticWavesReminderEnabled()
        self:SetChecked(wavesReminderOn)
        if not wavesReminderOn then
            SetWavesDrawerOpen(false)
        else
            RefreshWaveCustomChrome()
        end
    end)
    local wavesHint = CreateReminderHint(wavesCell, L.ULATEK_CAUSTIC_WAVES, { spellId = CAUSTIC_WAVES_SPELL_ID })
    wavesHint:SetScript("OnClick", function()
        wavesBox:Click()
    end)
    waveToggleButton = Widgets.CreateTextButton(wavesCell, L.ULATEK_CAUSTIC_CUSTOM, function()
        if not wavesReminderOn then
            return
        end
        SetWavesDrawerOpen(not wavesDrawerOpen)
    end)
    Widgets.AttachTooltip(waveToggleButton, "ANCHOR_TOP", function(tooltip)
        tooltip:SetText(L.ULATEK_CAUSTIC_CUSTOM_TOOLTIP)
    end)
    LockButtonEnabled(waveToggleButton, function()
        return wavesReminderOn
    end)
    Layout.Row(wavesCell, { wavesHint, wavesBox }, 0)
    waveToggleButton:SetPoint("LEFT", wavesBox, "RIGHT", Spacing.SMALL, 0)

    AddReminderCheckbox(wretchCell, function()
        return Ulatek:IsWretchAoeReminderEnabled()
    end, function(enabled)
        Ulatek:SetWretchAoeReminderEnabled(enabled)
    end, L.ULATEK_WRETCH_AOE, { spellId = WRETCH_AOE_SPELL_ID })

    local secondRow = reminderBody:AddRow(Sizes.CONTROL_ROW_HEIGHT)
    local gatewayCell, soakReminderCell = Layout.SplitRow(secondRow, Spacing.MEDIUM)
    AddReminderCheckbox(gatewayCell, function()
        return Ulatek:IsP2GatewayReminderEnabled()
    end, function(enabled)
        Ulatek:SetP2GatewayReminderEnabled(enabled)
    end, L.ULATEK_P2_GATEWAY, { icon = P2_GATEWAY_ICON })
    AddReminderCheckbox(soakReminderCell, function()
        return Ulatek:IsP25SoakReminderEnabled()
    end, function(enabled)
        Ulatek:SetP25SoakReminderEnabled(enabled)
    end, L.ULATEK_P25_SOAK, { spellId = P25_SOAK_SPELL_ID })

    wavesDrawerGap = reminderBody:AddRow(0, 0)
    wavesDrawerRow = reminderBody:AddRow(0, 0)
    wavesDrawer, wavesDrawerHeight = CreateWavesCustomDrawer(wavesDrawerRow)

    reminderSection:SetContentHeight(reminderBody:GetHeight())
    reminderSection:RefreshContentInteractive()
    RefreshWaveCustomChrome()

    local markersSection = FeatureSection.Create(body, {
        title = L.ULATEK_SECTION_MARKERS,
        divider = true,
        toggle = false,
    })
    local headerActions = CreateFrame("Frame", nil, markersSection)
    headerActions:SetHeight(Sizes.CONTROL_HEIGHT)
    syncButton = Widgets.CreateButton(headerActions, L.ULATEK_BROADCAST, function()
        Ulatek:BroadcastCornerMarkers()
    end, "accent")
    resetButton = Widgets.CreateTextButton(headerActions, L.ULATEK_MARKERS_RESET, function()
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
    local startTest = Widgets.CreateButton(tacticalPad, L.ULATEK_START_TEST, Window.StartPreview)
    tacticalPad:SetHeaderAction(startTest)

    local padHint =
        Widgets.CreateLabel(tacticalPad.titleLabel:GetParent(), Fonts.SMALL_MUTED, L.ULATEK_TACTICAL_PAD_HINT)
    padHint:SetJustifyH("LEFT")
    padHint:SetWordWrap(false)
    padHint:SetPoint("LEFT", tacticalPad.titleLabel, "RIGHT", Spacing.MEDIUM, 0)
    padHint:SetPoint("RIGHT", startTest, "LEFT", -Spacing.MEDIUM, 0)

    local padBody = Layout.Stack(tacticalPad.content, { paddingY = Spacing.SMALL, spacing = Spacing.SMALL })
    local scaleRow = padBody:AddRow(Sizes.CONTROL_ROW_HEIGHT)
    local scaleLabel = Widgets.CreateLabel(scaleRow, Fonts.BODY, L.ULATEK_TACTICAL_PAD_SCALE)
    local scaleSlider = Slider.Create(
        scaleRow,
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
    Layout.PlaceSlider(scaleRow, scaleLabel, scaleSlider)

    local rateRow = padBody:AddRow(Sizes.CONTROL_ROW_HEIGHT)
    local rateLabel = Widgets.CreateLabel(rateRow, Fonts.BODY, L.ULATEK_TACTICAL_PAD_TEST_RATE)
    local rateSlider = Slider.Create(rateRow, Ulatek.PAD_TEST_RATE_MIN, Ulatek.PAD_TEST_RATE_MAX, Ulatek.PAD_TEST_RATE_STEP)
    Widgets.AttachTooltip(rateSlider, "ANCHOR_BOTTOM", function(tooltip)
        tooltip:SetText(L.ULATEK_TACTICAL_PAD_TEST_RATE_TOOLTIP)
    end)
    rateSlider:SetValue(Ulatek:GetTacticalPadTestRate())
    rateSlider:SetScript("OnValueChanged", function(_, rawValue)
        Ulatek:SetTacticalPadTestRate(rawValue)
    end)
    Layout.PlaceSlider(rateRow, rateLabel, rateSlider)

    tacticalPad:SetContentHeight(padBody:GetHeight())
    tacticalPad:RefreshContentInteractive()

    SyncCommanderActions()
    SyncTacticalPadVisibility()
    return body:GetHeight()
end

function Ulatek:OnEnable()
    LayoutEditor.RegisterScope({
        id = SCOPE_ID,
        label = L.ULATEK_LAYOUT_SCOPE,
        order = 8,
        elementIds = { Window.LAYOUT_ID, ns.Callout.LAYOUT_ID },
        prepare = function()
            Window.Ensure()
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
    self:ListenForMacroSync()
    -- Secure callout buttons must be created out of combat; OnEnable runs before pulls.
    Window.Ensure()
    Window.ListenForCombatDeferral()
end

function Ulatek:OnCornerMarkersChanged()
    Map.RefreshCornerMarkers()
    UpdateResetButton()
end

function Ulatek:OnMacrosChanged()
    UpdateRoleStatus()
end
