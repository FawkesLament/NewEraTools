local _, ns = ...
local Internals = ns.Modules.Internals("AuraTracker")
local L = ns.L
local Theme = ns.Theme
local FeatureSection = ns.FeatureSection
local Layout = ns.Layout
local Dropdown = ns.Dropdown
local Schema = Internals.Schema

local Sizes = Theme.Sizes
local Spacing = Theme.Spacing

local AuraTracker = ns.Modules.Get("AuraTracker")

---@class AuraTrackerUI
local UI = Internals.UI

local Controls = UI.Controls

---@class AuraTrackerTextDisplayEditor
---@field kind string
---@field feature FeatureSection
---@field fontDropdown FontDropdown
---@field fontSizeSlider Slider
---@field colorSwatch ColorSwatch
---@field outlineDropdown Dropdown
---@field offsetXStepper NumberStepper
---@field offsetYStepper NumberStepper

---@type table<string, AuraTrackerTextDisplayEditor>
local textDisplayEditors = {}

function UI.RefreshTextFontDropdowns()
    local trackerId = UI.ResolveSelectedTrackerId()
    for _, editor in pairs(textDisplayEditors) do
        if editor.fontDropdown then
            editor.fontDropdown:RefreshItems()
            if trackerId then
                editor.fontDropdown:SetSelected(AuraTracker:GetTextDisplayFont(trackerId, editor.kind))
            end
        end
    end
end

function UI.RefreshTextDisplayControls()
    local trackerId = UI.ResolveSelectedTrackerId()
    if not trackerId then
        return
    end
    for _, editor in pairs(textDisplayEditors) do
        if editor.feature then
            editor.feature:SetEnabled(AuraTracker:IsTextDisplayEnabled(trackerId, editor.kind))
        end
        if editor.fontDropdown then
            editor.fontDropdown:SetSelected(AuraTracker:GetTextDisplayFont(trackerId, editor.kind))
        end
        Controls.SyncSlider(editor.fontSizeSlider, trackerId)
        if editor.colorSwatch then
            editor.colorSwatch:SetColor(AuraTracker:GetTextDisplayColor(trackerId, editor.kind))
        end
        if editor.outlineDropdown then
            editor.outlineDropdown:SetSelected(AuraTracker:GetTextDisplayOutline(trackerId, editor.kind))
        end
        Controls.SyncOffsetStepper(editor.offsetXStepper, trackerId)
        Controls.SyncOffsetStepper(editor.offsetYStepper, trackerId)
    end
end

---Font / size / position controls for one text kind; greyed out while the FeatureSection is off.
---@param content Frame
---@param editor AuraTrackerTextDisplayEditor
---@return number
local function BuildTextDisplayStyleContent(content, editor)
    local kind = editor.kind
    local body = Layout.Stack(content, { paddingY = Spacing.SMALL, spacing = Spacing.SMALL })

    local fontRow = body:AddRow(Sizes.CONTROL_ROW_HEIGHT)
    local fontCell, sizeCell = Layout.SplitRow(fontRow, Spacing.MEDIUM)
    editor.fontDropdown = Dropdown.CreateFont(fontCell, L.COMMON_FONT, function(fontId)
        if UI.refreshingControls or not UI.CanEditSelected() then
            return
        end
        local trackerId = UI.ResolveSelectedTrackerId()
        if not trackerId then
            return
        end
        AuraTracker:SetTextDisplayFont(trackerId, kind, fontId)
        editor.fontDropdown:SetSelected(AuraTracker:GetTextDisplayFont(trackerId, kind))
    end)
    Controls.AttachPendingClock(editor.fontDropdown.label, "text." .. kind .. ".font")
    local selectedId = UI.ResolveSelectedTrackerId()
    if selectedId then
        editor.fontDropdown:SetSelected(AuraTracker:GetTextDisplayFont(selectedId, kind))
    end
    editor.fontSizeSlider = Controls.AddSlider(
        sizeCell,
        L.COMMON_FONT_SIZE,
        Schema.FONT_SIZE_MIN,
        Schema.FONT_SIZE_MAX,
        Schema.FONT_SIZE_STEP,
        function(trackerId)
            return AuraTracker:GetTextDisplayFontSize(trackerId, kind)
        end,
        function(trackerId, value)
            AuraTracker:SetTextDisplayFontSize(trackerId, kind, value)
        end,
        nil,
        "text." .. kind .. ".fontSize"
    )

    local styleRow = body:AddRow(Sizes.CONTROL_ROW_HEIGHT)
    local colorCell, outlineCell = Layout.SplitRow(styleRow, Spacing.MEDIUM)
    editor.colorSwatch = Controls.AddColor(colorCell, L.AURA_TRACKER_TEXT_COLOR, function(trackerId)
        return AuraTracker:GetTextDisplayColor(trackerId, kind)
    end, function(trackerId, color)
        AuraTracker:SetTextDisplayColor(trackerId, kind, color)
    end, "text." .. kind .. ".color")
    editor.outlineDropdown = Controls.AddDropdown(outlineCell, L.AURA_TRACKER_TEXT_OUTLINE, {
        { value = Schema.TEXT_OUTLINE_NONE, text = L.AURA_TRACKER_TEXT_OUTLINE_NONE },
        { value = Schema.TEXT_OUTLINE_OUTLINE, text = L.AURA_TRACKER_TEXT_OUTLINE_OUTLINE },
        { value = Schema.TEXT_OUTLINE_THICK, text = L.AURA_TRACKER_TEXT_OUTLINE_THICK },
    }, function(trackerId)
        return AuraTracker:GetTextDisplayOutline(trackerId, kind)
    end, function(trackerId, outline)
        AuraTracker:SetTextDisplayOutline(trackerId, kind, outline)
    end, "text." .. kind .. ".outline")

    local offsetRow = body:AddRow(Sizes.CONTROL_ROW_HEIGHT)
    local offsetXCell, offsetYCell = Layout.SplitRow(offsetRow, Spacing.MEDIUM)
    editor.offsetXStepper = Controls.AddOffsetStepper(offsetXCell, L.AURA_TRACKER_TEXT_OFFSET_X, function(trackerId)
        return AuraTracker:GetTextDisplayOffsetX(trackerId, kind)
    end, function(trackerId, value)
        AuraTracker:SetTextDisplayOffsetX(trackerId, kind, value)
    end, "text." .. kind .. ".offsetX")
    editor.offsetYStepper = Controls.AddOffsetStepper(offsetYCell, L.AURA_TRACKER_TEXT_OFFSET_Y, function(trackerId)
        return AuraTracker:GetTextDisplayOffsetY(trackerId, kind)
    end, function(trackerId, value)
        AuraTracker:SetTextDisplayOffsetY(trackerId, kind, value)
    end, "text." .. kind .. ".offsetY")

    return body:GetHeight()
end

---Builds one text display sub-tab pane: a compact Show toggle header with divider, then style controls.
---@param pane Frame
---@param kind string
---@param title string
---@param onEditorHeightChanged fun()
---@return fun(): number getHeight
function UI.BuildTextTabPane(pane, kind, title, onEditorHeightChanged)
    ---@type AuraTrackerTextDisplayEditor
    local editor = { kind = kind }
    textDisplayEditors[kind] = editor

    local selectedId = UI.ResolveSelectedTrackerId()
    local enabled = selectedId ~= nil and AuraTracker:IsTextDisplayEnabled(selectedId, kind) or false
    local body = Layout.Stack(pane, { spacing = 0 })
    editor.feature = FeatureSection.Create(body, {
        title = title,
        card = false,
        divider = true,
        enabled = enabled,
        onStackHeightChanged = onEditorHeightChanged,
        onEnabledChanged = function(isEnabled)
            if UI.refreshingControls or not UI.CanEditSelected() then
                return
            end
            local trackerId = UI.ResolveSelectedTrackerId()
            if trackerId then
                AuraTracker:SetTextDisplayEnabled(trackerId, kind, isEnabled)
                if UI.RefreshEditorSubTabDots then
                    UI.RefreshEditorSubTabDots(trackerId)
                end
            end
        end,
    })
    editor.feature:SetContentHeight(BuildTextDisplayStyleContent(editor.feature.content, editor))
    if editor.feature.titleLabel then
        Controls.AttachPendingClock(editor.feature.titleLabel, "text." .. kind .. ".enabled")
    end
    editor.feature:RefreshContentInteractive()

    return function()
        return body:GetHeight()
    end
end
