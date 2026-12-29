-- Tactical Note general settings tab: FeatureSection cards for large callout and scrolling preview options.
local _, ns = ...
local L = ns.L
local Theme = ns.Theme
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

    local placeholderRow = previewStack:AddRow(Sizes.CONTROL_ROW_HEIGHT)
    local placeholderLabel =
        Widgets.CreateLabel(placeholderRow, Fonts.MUTED, L.TACTICAL_NOTE_SETTINGS_PREVIEW_COMING_SOON)
    placeholderLabel:SetJustifyH("LEFT")
    placeholderLabel:SetWordWrap(false)
    placeholderLabel:SetPoint("LEFT", placeholderRow, "LEFT")

    previewCard:SetContentHeight(previewStack:GetHeight())

    ---@type TacticalNoteSettingsTab
    local instance = {}

    instance.GetHeight = function(_)
        return stack:GetHeight()
    end

    instance.Refresh = function(_)
        refreshing = true
        calloutCard:SetEnabled(TacticalNote:IsCalloutEnabled())
        previewCard:SetEnabled(TacticalNote:IsPreviewEnabled())
        leadTimeBox:SetText(TacticalNote.FormatLeadTime(TacticalNote:GetDefaultLeadTime()))
        refreshing = false
    end

    return instance
end
