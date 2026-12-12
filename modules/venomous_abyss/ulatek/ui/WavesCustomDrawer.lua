-- Expandable settings-panel editor for per-slot caustic-wave reminder text.
local _, ns = ...
local Internals = ns.Modules.Internals("Ulatek")
local L = ns.L
local Assets = ns.Assets
local Theme = ns.Theme
local Layout = ns.Layout
local Widgets = ns.Widgets

local Colors = Theme.Colors
local Fonts = Theme.Fonts
local Sizes = Theme.Sizes
local Spacing = Theme.Spacing

local Ulatek = ns.Modules.Get("Ulatek")

local WAVE_CUSTOM_CLEAR_SIZE = 14
-- Matches Widgets / FeatureSection fade for locked text buttons.
local WAVE_CUSTOM_DISABLED_ALPHA = 0.4
local WAVE_MATRIX_HEADER_HEIGHT = Sizes.CONTROL_HEIGHT
local WAVE_CUSTOM_SLOTS = Ulatek.CAUSTIC_WAVE_CUSTOM_SLOTS

---@class UlatekWavesCustomDrawerCreateOptions
---@field toggleButton Button|nil  Header "custom" button in the reminder row.
---@field reminderEnabled boolean|nil
---@field onLayoutChanged (fun())|nil  Parent stack height sync when open state changes.

local WavesCustomDrawer = {}
Internals.WavesCustomDrawer = WavesCustomDrawer

local frame
local height = 0
local open = false
local reminderOn = false
local toggleButton
local resetAllButton
---@type table<string, EditBox>
local fields = {}
local onLayoutChanged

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
        field:SetBackdropBorderColor(Widgets.UnpackColor(Colors.Accent.MENU))
        field.placeholder:Hide()
    elseif customized then
        field:SetBackdropBorderColor(Widgets.UnpackColor(Colors.Accent.MENU))
        field.placeholder:Hide()
    else
        field:SetBackdropBorderColor(Widgets.UnpackColor(Colors.Border.DEFAULT))
        field.placeholder:Show()
    end
    field:SetTextColor(Widgets.UnpackColor(customized and Colors.Text.PRIMARY or Colors.Text.HINT))
    if field.clearButton then
        field.clearButton:SetShown(customized)
    end
end

local function RefreshChrome()
    local count = CountWaveCustomTexts()
    if toggleButton then
        local label = count > 0 and string.format(L.ULATEK_CAUSTIC_CUSTOM_COUNT, count) or L.ULATEK_CAUSTIC_CUSTOM
        toggleButton:SetText(label)
        toggleButton:SetSize(toggleButton:GetTextWidth() + 2 * Spacing.SMALL, Sizes.CONTROL_HEIGHT)
        toggleButton:SetEnabled(true)
    end
    if resetAllButton then
        resetAllButton:SetEnabled(true)
    end
    for _, field in pairs(fields) do
        RefreshWaveCustomField(field)
    end
end

local function NotifyLayoutChanged()
    if onLayoutChanged then
        onLayoutChanged()
    end
end

---@param wantOpen boolean
local function SetOpen(wantOpen)
    open = wantOpen == true and reminderOn
    if frame then
        frame:SetShown(open)
        if not open then
            for _, field in pairs(fields) do
                if field.HasFocus and field:HasFocus() then
                    field:ClearFocus()
                end
            end
        end
    end
    RefreshChrome()
    NotifyLayoutChanged()
end

---@param slot string
---@param raw string|nil
local function CommitWaveCustomText(slot, raw)
    SetWaveCustomText(slot, raw)
    RefreshChrome()
end

---@param parent Frame
---@param slot string
---@return EditBox
local function CreateWaveCustomField(parent, slot)
    local box = CreateFrame("EditBox", nil, parent, Assets.Templates.BACKDROP) --[[@as EditBox]]
    Widgets.ApplyBackdrop(box, Colors.Surface.WELL, Colors.Border.DEFAULT)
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
        RefreshChrome()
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
        self:SetBackdropBorderColor(Widgets.UnpackColor(Colors.Accent.MENU))
        self:SetTextColor(Widgets.UnpackColor(Colors.Text.PRIMARY))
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
    fields[slot] = box
    RefreshWaveCustomField(box)
    return box
end

---@return number
function WavesCustomDrawer.GetHeight()
    return height
end

---@return boolean
function WavesCustomDrawer.IsOpen()
    return open
end

---@param enabled boolean
function WavesCustomDrawer.SetReminderEnabled(enabled)
    reminderOn = enabled == true
    if not reminderOn then
        SetOpen(false)
    else
        RefreshChrome()
    end
end

function WavesCustomDrawer.Toggle()
    if not reminderOn then
        return
    end
    SetOpen(not open)
end

---@param host Frame
---@param options UlatekWavesCustomDrawerCreateOptions|nil
function WavesCustomDrawer.Create(host, options)
    options = options or {}
    onLayoutChanged = options.onLayoutChanged
    toggleButton = options.toggleButton
    reminderOn = options.reminderEnabled == true
    fields = {}
    open = false

    local drawer = Widgets.CreateSurface(host, Colors.Surface.WELL, Colors.Border.DEFAULT)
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

    resetAllButton = Widgets.CreateTextButton(headerRow, L.ULATEK_CAUSTIC_CUSTOM_RESET_ALL, function()
        if CountWaveCustomTexts() == 0 then
            return
        end
        for _, slot in ipairs(WAVE_CUSTOM_SLOTS) do
            SetWaveCustomText(slot, nil)
        end
        for _, field in pairs(fields) do
            field:SetText("")
            if field.HasFocus and field:HasFocus() then
                field:ClearFocus()
            end
        end
        RefreshChrome()
    end)
    LockButtonEnabled(resetAllButton, function()
        return reminderOn and CountWaveCustomTexts() > 0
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
            resetAllButton:GetWidth() or 0,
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
        resetAllButton:ClearAllPoints()
        resetAllButton:SetPoint("LEFT", headerRow, "LEFT")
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
    height = stack:GetHeight()
    drawer:SetHeight(height)
    drawer:Hide()
    frame = drawer

    if toggleButton then
        LockButtonEnabled(toggleButton, function()
            return reminderOn
        end)
    end
    RefreshChrome()
end
