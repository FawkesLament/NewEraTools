local _, ns = ...
local Internals = ns.Modules.Internals("AuraTracker")
local L = ns.L
local Theme = ns.Theme
local FeatureSection = ns.FeatureSection
local TabbedCard = ns.TabbedCard
local Layout = ns.Layout
local Widgets = ns.Widgets
local Schema = Internals.Schema

local Fonts = Theme.Fonts
local Sizes = Theme.Sizes
local Spacing = Theme.Spacing

local AuraTracker = ns.Modules.Get("AuraTracker")

local EDITOR_HEADER_ICON_SIZE = 32
local EDITOR_HEADER_TITLE_HEIGHT = 22
local EDITOR_HEADER_SUBTITLE_HEIGHT = 14
local EDITOR_HEADER_BODY_HEIGHT =
    math.max(EDITOR_HEADER_ICON_SIZE, EDITOR_HEADER_TITLE_HEIGHT + EDITOR_HEADER_SUBTITLE_HEIGHT)

---@class AuraTrackerUI
local UI = Internals.UI

local Controls = UI.Controls

local sharedMediaListening = false
local fontListListening = false

---Keeps the sticky editor header + sub-tab bar aligned with the scroll viewport.
function UI.SyncEditorHeaderPosition()
    if UI.editorCard then
        UI.editorCard:SyncStickyHeader()
    end
end

---@return boolean
function UI.CanEditSelected()
    return AuraTracker:IsEnabled() and UI.ResolveSelectedTrackerId() ~= nil
end

---LibSharedMedia fires this after a successful Register; refresh the texture picker list.
---@param _ any
---@param mediaType string
local function OnSharedMediaRegistered(_, mediaType)
    if mediaType == "statusbar" then
        UI.RefreshTextureDropdown()
    end
end

function UI.ListenForSharedMedia()
    if not fontListListening then
        fontListListening = true
        ns.SharedMedia.OnFontsRegistered(function()
            UI.RefreshTextFontDropdowns()
        end)
    end
    if sharedMediaListening or LibStub == nil then
        return
    end
    local ok, lsm = pcall(LibStub, "LibSharedMedia-3.0", true)
    if not ok or not lsm or not lsm.RegisterCallback then
        return
    end
    sharedMediaListening = true
    lsm.RegisterCallback(AuraTracker, "LibSharedMedia_Registered", OnSharedMediaRegistered)
end

---@param trackerId integer
function UI.RefreshEditorHeader(trackerId)
    local spellIds = AuraTracker:GetSpellIds(trackerId)
    if UI.editorSpellIcon then
        UI.ApplySpellIcon(UI.editorSpellIcon, AuraTracker:GetPrimarySpellId(trackerId))
    end
    if UI.editorNameLabel then
        UI.editorNameLabel:SetText(AuraTracker:GetDisplayName(trackerId))
    end
    if UI.editorSubtitleLabel then
        local formatted = AuraTracker.FormatSpellIds(spellIds)
        local spellText = formatted ~= "" and formatted or "-"
        UI.editorSubtitleLabel:SetText(string.format(L.AURA_TRACKER_EDITOR_SUBTITLE, spellText))
    end
end

---Syncs the 3 circular status indicator dots (Progress Bar, Duration Text, Stacks Text) to `trackerId`.
---@param trackerId integer|nil
function UI.RefreshEditorSubTabDots(trackerId)
    if not UI.editorCard then
        return
    end
    local hasTracker = trackerId ~= nil and AuraTracker:HasTracker(trackerId)
    UI.editorCard:SetTabDotActive(UI.EDITOR_TAB_BAR, hasTracker and AuraTracker:GetShowBar(trackerId))
    UI.editorCard:SetTabDotActive(
        UI.EDITOR_TAB_DURATION,
        hasTracker and AuraTracker:IsTextDisplayEnabled(trackerId, Schema.TEXT_DURATION)
    )
    UI.editorCard:SetTabDotActive(
        UI.EDITOR_TAB_STACKS,
        hasTracker and AuraTracker:IsTextDisplayEnabled(trackerId, Schema.TEXT_STACKS)
    )
end

---@param content Frame
---@return number
function UI.BuildEditorContent(content)
    local scroll = UI.PageScrollFrame(UI.settingsContainer)
    local card = TabbedCard.Create(content, {
        headerContentHeight = EDITOR_HEADER_BODY_HEIGHT,
        selectedTab = UI.activeEditorTab,
        tabs = {
            { value = UI.EDITOR_TAB_RULES, text = L.AURA_TRACKER_SECTION_BASIC },
            { value = UI.EDITOR_TAB_BAR, text = L.AURA_TRACKER_SECTION_TRACKING, hasDot = true },
            { value = UI.EDITOR_TAB_DURATION, text = L.AURA_TRACKER_SECTION_DURATION_TEXT, hasDot = true },
            { value = UI.EDITOR_TAB_STACKS, text = L.AURA_TRACKER_SECTION_STACKS_TEXT, hasDot = true },
        },
        onTabSelected = function(tabKey)
            UI.activeEditorTab = tabKey
        end,
        onHeightChanged = function()
            UI.RelayoutSettings()
        end,
        sticky = scroll and {
            scroll = scroll,
            getOffset = function()
                return UI.contentBody and UI.editorHost and UI.contentBody:GetOffset(UI.editorHost) or 0
            end,
            getInset = function()
                return UI.contentBody and UI.contentBody.paddingX or 0
            end,
            isShown = function()
                local container = UI.settingsContainer
                return UI.activeTab == UI.TAB_AURAS
                    and (not UI.aurasView or UI.aurasView:IsShown())
                    and UI.editorHost ~= nil
                    and UI.editorHost:IsShown()
                    and container ~= nil
                    and container:IsVisible()
            end,
            getAlpha = function()
                return UI.settingsContainer and UI.settingsContainer:GetAlpha() or 1
            end,
        } or nil,
    })
    card:SetPoint("TOPLEFT", content, "TOPLEFT")
    card:SetPoint("TOPRIGHT", content, "TOPRIGHT")
    UI.editorCard = card

    local header = card.headerContent
    UI.editorSpellIcon = header:CreateTexture(nil, "ARTWORK")
    UI.editorSpellIcon:SetSize(EDITOR_HEADER_ICON_SIZE, EDITOR_HEADER_ICON_SIZE)
    UI.editorSpellIcon:SetPoint("TOPLEFT", header, "TOPLEFT")
    UI.ApplySpellIcon(UI.editorSpellIcon, 0)

    UI.editorNameLabel = Widgets.CreateLabel(header, Fonts.TITLE, L.AURA_TRACKER_UNTITLED)
    UI.editorNameLabel:SetJustifyH("LEFT")
    UI.editorNameLabel:SetWordWrap(false)
    UI.editorNameLabel:SetPoint("TOPLEFT", UI.editorSpellIcon, "TOPRIGHT", Spacing.SMALL, 0)
    UI.editorNameLabel:SetHeight(EDITOR_HEADER_TITLE_HEIGHT)

    local deleteButton = Widgets.CreateTextButton(header, L.AURA_TRACKER_DELETE, function()
        if not UI.CanEditSelected() then
            return
        end
        local trackerId = UI.ResolveSelectedTrackerId()
        if not trackerId then
            return
        end
        UI.PromptDeleteTracker(trackerId)
    end, Fonts.LINK_DANGER)
    deleteButton:SetPoint("TOPRIGHT", header, "TOPRIGHT", 0, -(EDITOR_HEADER_TITLE_HEIGHT - Sizes.CONTROL_HEIGHT) / 2)

    -- No dedicated copy icon in shared widgets; match Delete as a compact text action.
    local duplicateButton = Widgets.CreateTextButton(header, L.AURA_TRACKER_DUPLICATE, function()
        if not UI.CanEditSelected() then
            return
        end
        local trackerId = UI.ResolveSelectedTrackerId()
        if not trackerId then
            return
        end
        local newId = AuraTracker:DuplicateTracker(trackerId)
        UI.SelectTracker(newId)
    end)
    duplicateButton:SetPoint("RIGHT", deleteButton, "LEFT", -Spacing.MEDIUM, 0)
    UI.editorNameLabel:SetPoint("RIGHT", duplicateButton, "LEFT", -Spacing.MEDIUM, 0)

    UI.editorSubtitleLabel = Widgets.CreateLabel(header, Fonts.SMALL_MUTED, "")
    UI.editorSubtitleLabel:SetJustifyH("LEFT")
    UI.editorSubtitleLabel:SetWordWrap(false)
    UI.editorSubtitleLabel:SetPoint("TOPLEFT", UI.editorNameLabel, "BOTTOMLEFT")
    UI.editorSubtitleLabel:SetPoint("TOPRIGHT", header, "TOPRIGHT")
    UI.editorSubtitleLabel:SetHeight(EDITOR_HEADER_SUBTITLE_HEIGHT)

    local function OnPaneHeightChanged()
        card:RefreshHeight()
    end

    -- Sub-tab 1: Tracking Rules (flat controls, no collapsible arrow or toggle header).
    local rulesPane = card:GetPane(UI.EDITOR_TAB_RULES)
    card:SetPaneHeight(UI.EDITOR_TAB_RULES, UI.BuildBasicSection(rulesPane))

    -- Sub-tab 2: Progress Bar (compact Show toggle header + Tracking / Appearance / Border).
    local barPane = card:GetPane(UI.EDITOR_TAB_BAR)
    local barPaneStack = Layout.Stack(barPane, { spacing = 0 })
    local selectedId = UI.ResolveSelectedTrackerId()
    local showBar = selectedId ~= nil and AuraTracker:GetShowBar(selectedId) or false
    UI.progressBarFeature = FeatureSection.Create(barPaneStack, {
        title = L.AURA_TRACKER_SHOW_BAR,
        card = false,
        divider = true,
        enabled = showBar,
        onStackHeightChanged = OnPaneHeightChanged,
        onEnabledChanged = function(enabled)
            if UI.refreshingControls or not UI.CanEditSelected() then
                return
            end
            local trackerId = UI.ResolveSelectedTrackerId()
            if trackerId then
                AuraTracker:SetShowBar(trackerId, enabled)
                UI.RefreshEditorSubTabDots(trackerId)
            end
        end,
    })
    local barContentStack = Layout.Stack(UI.progressBarFeature.content, {
        paddingY = Spacing.SMALL,
        spacing = Spacing.MEDIUM,
    })
    local trackingHost = CreateFrame("Frame", nil, UI.progressBarFeature.content)
    barContentStack:Add(trackingHost, UI.BuildTrackingSection(trackingHost))
    local appearanceHost = CreateFrame("Frame", nil, UI.progressBarFeature.content)
    barContentStack:Add(appearanceHost, UI.BuildAppearanceSection(appearanceHost))
    local borderHost = CreateFrame("Frame", nil, UI.progressBarFeature.content)
    barContentStack:Add(borderHost, UI.BuildBorderSection(borderHost))
    UI.progressBarFeature:SetContentHeight(barContentStack:GetHeight())
    if UI.progressBarFeature.titleLabel then
        Controls.AttachPendingClock(UI.progressBarFeature.titleLabel, "showBar")
    end
    UI.progressBarFeature:RefreshContentInteractive()
    card:SetPaneHeight(UI.EDITOR_TAB_BAR, function()
        return barPaneStack:GetHeight()
    end)

    -- Sub-tab 3: Duration Text.
    local durationPane = card:GetPane(UI.EDITOR_TAB_DURATION)
    card:SetPaneHeight(
        UI.EDITOR_TAB_DURATION,
        UI.BuildTextTabPane(durationPane, Schema.TEXT_DURATION, L.AURA_TRACKER_SHOW_DURATION_TEXT, OnPaneHeightChanged)
    )

    -- Sub-tab 4: Stacks Text.
    local stacksPane = card:GetPane(UI.EDITOR_TAB_STACKS)
    card:SetPaneHeight(
        UI.EDITOR_TAB_STACKS,
        UI.BuildTextTabPane(stacksPane, Schema.TEXT_STACKS, L.AURA_TRACKER_SHOW_STACKS_TEXT, OnPaneHeightChanged)
    )

    UI.RefreshEditorSubTabDots(selectedId)
    UI.RefreshTrackingModeControls()
    UI.SyncEditorHeaderPosition()

    return card:GetHeight()
end

function UI.RefreshPendingClocks()
    local trackerId = UI.ResolveSelectedTrackerId()
    local pending = trackerId and Internals.BarUI.PendingAppearanceKeys(trackerId) or {}
    for key, clock in pairs(UI.pendingClocks or {}) do
        clock:SetShown(pending[key] == true)
    end
end

function UI.RefreshSelectedEditor()
    local trackerId = UI.ResolveSelectedTrackerId()
    if not trackerId then
        UI.RefreshPendingClocks()
        UI.RelayoutSettings()
        return
    end

    if not UI.editorBuilt then
        UI.BuildEditorContent(UI.editorHost)
        UI.editorBuilt = true
    end

    UI.refreshingControls = true

    UI.RefreshEditorHeader(trackerId)
    if UI.spellIdsBox then
        UI.spellIdsBox:SetText(AuraTracker.FormatSpellIds(AuraTracker:GetSpellIds(trackerId)))
    end
    UI.RefreshSourceControls()
    UI.RefreshActivationScopeControl()
    local showBar = AuraTracker:GetShowBar(trackerId)
    if UI.progressBarFeature then
        UI.progressBarFeature:SetEnabled(showBar)
    end
    if UI.fillSwatch then
        UI.fillSwatch:SetColor(AuraTracker:GetFillColor(trackerId))
    end
    if UI.backgroundSwatch then
        UI.backgroundSwatch:SetColor(AuraTracker:GetBackgroundColor(trackerId))
    end
    if UI.lineSwatch then
        UI.lineSwatch:SetColor(AuraTracker:GetLineColor(trackerId))
    end
    if UI.textureDropdown then
        UI.textureDropdown:SetSelected(AuraTracker:GetTexture(trackerId))
    end
    Controls.SyncSlider(UI.widthSlider, trackerId)
    Controls.SyncSlider(UI.heightSlider, trackerId)
    Controls.SyncSlider(UI.opacitySlider, trackerId)
    Controls.SyncSlider(UI.lineThicknessSlider, trackerId)
    if UI.reverseCheckbox then
        UI.reverseCheckbox:SetChecked(AuraTracker:GetReverseFill(trackerId))
    end
    if UI.verticalCheckbox then
        UI.verticalCheckbox:SetChecked(AuraTracker:GetVertical(trackerId))
    end
    if UI.borderCheckbox then
        UI.borderCheckbox:SetChecked(AuraTracker:GetShowBorder(trackerId))
    end
    if UI.stackDividerCheckbox then
        UI.stackDividerCheckbox:SetChecked(AuraTracker:GetShowStackDividers(trackerId))
    end
    UI.RefreshTrackingModeControls()
    UI.RefreshTextDisplayControls()
    UI.RefreshEditorSubTabDots(trackerId)
    UI.RefreshSizeLabels()

    UI.refreshingControls = false
    UI.RefreshPendingClocks()
    UI.RelayoutSettings()
end
