-- Tactical Note general settings tab: grouped FeatureSection cards for global alert and preview options.
local _, ns = ...
local L = ns.L
local Theme = ns.Theme
local Checkbox = ns.Checkbox
local FeatureSection = ns.FeatureSection
local Layout = ns.Layout
local Widgets = ns.Widgets

local Fonts = Theme.Fonts
local Sizes = Theme.Sizes
local Spacing = Theme.Spacing

local TacticalNote = ns.Modules.Get("TacticalNote")
local Internals = ns.Modules.Internals("TacticalNote")

local SettingsTab = {}
Internals.SettingsTab = SettingsTab

local LEAD_TIME_DIGITS = 4

---@param parent Frame
---@param text string
---@param initial boolean
---@param onChanged fun(checked: boolean)
---@return CheckButton box
local function MountCheckboxRow(parent, text, initial, onChanged)
    local box = Checkbox.Create(parent)
    box:SetChecked(initial)
    box:SetPoint("LEFT", parent, "LEFT")

    local label = Widgets.CreateLabel(parent, Fonts.BODY, text)
    label:SetJustifyH("LEFT")
    label:SetWordWrap(false)

    local hitArea = CreateFrame("Button", nil, parent)
    hitArea:SetPoint("LEFT", box, "RIGHT", Spacing.SMALL, 0)
    hitArea:SetSize(math.max(label:GetStringWidth(), 1), Sizes.CONTROL_HEIGHT)
    label:SetPoint("LEFT", hitArea, "LEFT")

    box:SetScript("OnClick", function(self)
        onChanged(self:GetChecked() == true)
    end)
    hitArea:SetScript("OnClick", function()
        local nextChecked = not box:GetChecked()
        box:SetChecked(nextChecked)
        onChanged(nextChecked)
    end)

    return box
end

---@class TacticalNoteSettingsTab
---@field GetHeight fun(self: TacticalNoteSettingsTab): number
---@field Refresh fun(self: TacticalNoteSettingsTab)

---Builds the General Settings tab inside `container` using FeatureSection cards.
---@param container Frame
---@return TacticalNoteSettingsTab
function SettingsTab.Build(container)
    local stack = Layout.Stack(container, {
        paddingX = 0,
        paddingY = Spacing.SMALL,
        spacing = Spacing.MEDIUM,
    })

    local alertCard = FeatureSection.Create(stack, {
        title = L.TACTICAL_NOTE_SETTINGS_ALERT_TITLE,
        toggle = false,
    })

    local cardStack = Layout.Stack(alertCard.content, {
        paddingX = 0,
        paddingY = 0,
        spacing = Spacing.SMALL,
    })

    local calloutRow = cardStack:AddRow(Sizes.CONTROL_ROW_HEIGHT)
    local calloutBox = MountCheckboxRow(
        calloutRow,
        L.TACTICAL_NOTE_ENABLE_CALLOUT,
        TacticalNote:IsCalloutEnabled(),
        function(checked)
            TacticalNote:SetCalloutEnabled(checked)
        end
    )

    local previewRow = cardStack:AddRow(Sizes.CONTROL_ROW_HEIGHT)
    local previewBox = MountCheckboxRow(
        previewRow,
        L.TACTICAL_NOTE_ENABLE_PREVIEW,
        TacticalNote:IsPreviewEnabled(),
        function(checked)
            TacticalNote:SetPreviewEnabled(checked)
        end
    )

    local leadRow = cardStack:AddRow(Sizes.CONTROL_ROW_HEIGHT)
    local leadLabel = Widgets.CreateLabel(leadRow, Fonts.BODY, L.TACTICAL_NOTE_DEFAULT_LEAD_TIME)
    leadLabel:SetJustifyH("LEFT")
    leadLabel:SetWordWrap(false)
    leadLabel:SetPoint("LEFT", leadRow, "LEFT")

    local leadTimeBox = Widgets.CreateNumberBox(leadRow, LEAD_TIME_DIGITS, { decimal = true })
    leadTimeBox:SetPoint("LEFT", leadLabel, "RIGHT", Spacing.MEDIUM, 0)
    leadTimeBox:SetText(TacticalNote.FormatLeadTime(TacticalNote:GetDefaultLeadTime()))

    local function CommitLeadTime()
        local _, currentValue = TacticalNote:SetDefaultLeadTime(leadTimeBox:GetText())
        leadTimeBox:SetText(TacticalNote.FormatLeadTime(currentValue))
    end
    leadTimeBox:HookScript("OnEnterPressed", CommitLeadTime)
    leadTimeBox:HookScript("OnEditFocusLost", CommitLeadTime)

    alertCard:SetContentHeight(cardStack:GetHeight())

    ---@type TacticalNoteSettingsTab
    local instance = {}

    instance.GetHeight = function(_)
        return stack:GetHeight()
    end

    instance.Refresh = function(_)
        calloutBox:SetChecked(TacticalNote:IsCalloutEnabled())
        previewBox:SetChecked(TacticalNote:IsPreviewEnabled())
        leadTimeBox:SetText(TacticalNote.FormatLeadTime(TacticalNote:GetDefaultLeadTime()))
    end

    return instance
end
