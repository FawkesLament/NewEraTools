local _, ns = ...
local Internals = ns.Modules.Internals("AuraTracker")
local L = ns.L
local FeatureSection = ns.FeatureSection
local Layout = ns.Layout
local WarningWindow = ns.WarningWindow
local Checkbox = ns.Checkbox
local Widgets = ns.Widgets
local AuraTrackerBarUI = Internals.BarUI
local Profile = Internals.Profile

local Theme = ns.Theme
local Fonts = Theme.Fonts
local Sizes = Theme.Sizes
local Spacing = Theme.Spacing

local AuraTracker = ns.Modules.Get("AuraTracker")

---@class AuraTrackerUI
local UI = Internals.UI

---Builds a module-level labeled checkbox into `parent`.
---@param parent Frame
---@param text string
---@param getChecked fun(): boolean
---@param setChecked fun(checked: boolean)
---@return CheckButton
local function AddModuleCheckbox(parent, text, getChecked, setChecked)
    local box = Checkbox.Create(parent)
    box:SetChecked(getChecked())
    box:SetScript("OnClick", function(self)
        if UI.refreshingControls then
            self:SetChecked(getChecked())
            return
        end
        setChecked(self:GetChecked())
        self:SetChecked(getChecked())
    end)

    local label = Widgets.CreateLabel(parent, Fonts.BODY, text)
    label:SetJustifyH("LEFT")
    label:SetWordWrap(false)
    Layout.Row(parent, { box, label }, Spacing.SMALL)
    box:SetHitRectInsets(0, -(label:GetStringWidth() + Spacing.SMALL), 0, 0)
    return box
end

---@param content Frame
---@return number
local function BuildVisibilityContent(content)
    local body = Layout.Stack(content, { spacing = Spacing.SMALL })

    local hideRow = body:AddRow(Sizes.CONTROL_HEIGHT)
    local skyridingCell, petBattleCell = Layout.SplitRow(hideRow, Spacing.MEDIUM)
    UI.hideSkyridingCheckbox = AddModuleCheckbox(skyridingCell, L.AURA_TRACKER_HIDE_SKYRIDING, function()
        return AuraTracker:GetHideDuringSkyriding()
    end, function(checked)
        AuraTracker:SetHideDuringSkyriding(checked)
    end)
    UI.hidePetBattlesCheckbox = AddModuleCheckbox(petBattleCell, L.AURA_TRACKER_HIDE_PET_BATTLES, function()
        return AuraTracker:GetHideDuringPetBattles()
    end, function(checked)
        AuraTracker:SetHideDuringPetBattles(checked)
    end)

    local cinematicRow = body:AddRow(Sizes.CONTROL_HEIGHT)
    local cinematicCell = Layout.SplitRow(cinematicRow, Spacing.MEDIUM)
    UI.hideCinematicsCheckbox = AddModuleCheckbox(cinematicCell, L.AURA_TRACKER_HIDE_CINEMATICS, function()
        return AuraTracker:GetHideDuringCinematics()
    end, function(checked)
        AuraTracker:SetHideDuringCinematics(checked)
    end)

    return body:GetHeight()
end

function UI.RefreshVisibilityControls()
    if not UI.hideSkyridingCheckbox then
        return
    end
    UI.refreshingControls = true
    UI.hideSkyridingCheckbox:SetChecked(AuraTracker:GetHideDuringSkyriding())
    UI.hidePetBattlesCheckbox:SetChecked(AuraTracker:GetHideDuringPetBattles())
    UI.hideCinematicsCheckbox:SetChecked(AuraTracker:GetHideDuringCinematics())
    UI.refreshingControls = false
end

---@type WarningWindow|nil
local deleteConfirmWindow
---@type integer|nil
local pendingDeleteTrackerId

local function HideDeleteConfirm()
    pendingDeleteTrackerId = nil
    if deleteConfirmWindow then
        deleteConfirmWindow:Hide()
    end
end

local function ConfirmPendingDelete()
    local trackerId = pendingDeleteTrackerId
    HideDeleteConfirm()
    if not trackerId or not AuraTracker:HasTracker(trackerId) then
        return
    end
    AuraTracker:RemoveTracker(trackerId)
    UI.selectedTrackerId = nil
    local nextId = UI.ResolveSelectedTrackerId()
    if nextId then
        UI.SyncTrackerRow(nextId)
    end
    UI.RefreshSelectedEditor()
end

local function EnsureDeleteConfirmWindow()
    if deleteConfirmWindow then
        return deleteConfirmWindow
    end

    deleteConfirmWindow = WarningWindow.Create({
        name = ns.ADDON_NAME .. "AuraTrackerDeleteConfirm",
        title = L.AURA_TRACKER_DELETE_CONFIRM_TITLE,
        hint = "",
        actionText = L.AURA_TRACKER_DELETE_CONFIRM,
        onAction = ConfirmPendingDelete,
        closable = true,
        onClose = HideDeleteConfirm,
        draggable = true,
        -- Absorb body clicks so they don't fall through to the main panel.
        onClick = function() end,
    })
    -- Main panel is HIGH; keep the confirm prompt above it.
    deleteConfirmWindow:SetFrameStrata("DIALOG")
    return deleteConfirmWindow
end

---Shows a confirm warning before permanently removing a tracker.
---@param trackerId integer
function UI.PromptDeleteTracker(trackerId)
    assert(type(trackerId) == "number", "Bad tracker id")
    if not AuraTracker:HasTracker(trackerId) then
        return
    end

    pendingDeleteTrackerId = trackerId
    local window = EnsureDeleteConfirmWindow()
    local panelScale = (ns.MainPanel and ns.MainPanel.db and ns.MainPanel.db.scale) or 1
    window:SetWindowScale(panelScale)
    window:SetWarningText(
        L.AURA_TRACKER_DELETE_CONFIRM_TITLE,
        string.format(L.AURA_TRACKER_DELETE_CONFIRM_HINT, AuraTracker:GetDisplayName(trackerId))
    )
    window:Show()
    window:Raise()
end

local function ResetPageScroll()
    local scroll = UI.PageScrollFrame(UI.settingsContainer)
    if scroll and scroll.SetVerticalScroll then
        scroll:SetVerticalScroll(0)
    end
end

---@param nextTab string
local function SelectTab(nextTab)
    if nextTab ~= UI.TAB_AURAS and nextTab ~= UI.TAB_SETTINGS then
        nextTab = UI.TAB_AURAS
    end
    if nextTab == UI.activeTab then
        return
    end
    HideDeleteConfirm()
    UI.activeTab = nextTab
    if UI.topTabs then
        UI.topTabs:SetSelected(nextTab)
    end
    local isSettings = nextTab == UI.TAB_SETTINGS
    if UI.aurasView then
        UI.aurasView:SetShown(not isSettings)
    end
    if UI.settingsView then
        UI.settingsView:SetShown(isSettings)
    end
    if isSettings then
        UI.RefreshVisibilityControls()
    end
    ResetPageScroll()
    UI.RelayoutSettings()
    if UI.settingsContainer and UI.settingsContainer.RefreshContentInteractive then
        UI.settingsContainer:RefreshContentInteractive()
    end
end

---@param content Frame
---@return number
local function BuildContent(content)
    UI.aurasView = CreateFrame("Frame", nil, content)
    UI.aurasView:SetPoint("TOPLEFT", content, "TOPLEFT")
    UI.aurasView:SetPoint("TOPRIGHT", content, "TOPRIGHT")

    UI.contentBody = Layout.Stack(UI.aurasView, {
        paddingX = Spacing.SMALL,
        paddingY = Spacing.MEDIUM,
        spacing = Spacing.MEDIUM,
    })

    UI.listHost = UI.contentBody:Add(CreateFrame("Frame", nil, UI.aurasView), 0)

    UI.emptyEditorHost = UI.contentBody:Add(CreateFrame("Frame", nil, UI.aurasView), Sizes.CONTROL_ROW_HEIGHT)
    UI.emptyEditorLabel = Widgets.CreateLabel(UI.emptyEditorHost, Fonts.MUTED, L.AURA_TRACKER_EMPTY)
    UI.emptyEditorLabel:SetJustifyH("LEFT")
    UI.emptyEditorLabel:SetPoint("LEFT", UI.emptyEditorHost, "LEFT")
    UI.editorHost = UI.contentBody:Add(CreateFrame("Frame", nil, UI.aurasView), 0)
    UI.editorHost:Hide()

    UI.settingsView = CreateFrame("Frame", nil, content)
    UI.settingsView:SetPoint("TOPLEFT", content, "TOPLEFT")
    UI.settingsView:SetPoint("TOPRIGHT", content, "TOPRIGHT")
    UI.settingsView:Hide()

    UI.settingsBody = Layout.Stack(UI.settingsView, {
        paddingX = Spacing.SMALL,
        paddingY = Spacing.MEDIUM,
        spacing = Spacing.MEDIUM,
    })

    UI.visibilityCard = FeatureSection.Create(UI.settingsBody, {
        title = L.AURA_TRACKER_SECTION_VISIBILITY,
        toggle = false,
    })
    UI.visibilityCard:SetContentHeight(BuildVisibilityContent(UI.visibilityCard.content))
    UI.visibilityCard:RefreshContentInteractive()
    UI.settingsView:SetHeight(UI.settingsBody:GetHeight())

    UI.RefreshTrackerList()
    UI.RefreshVisibilityControls()
    UI.RefreshSelectedEditor()

    return UI.contentBody:GetHeight()
end

---@param containerFrame Frame
---@return number
local function Build(containerFrame)
    -- Reset section-local state when the panel rebuilds the section.
    HideDeleteConfirm()
    UI.activeTab = UI.TAB_AURAS
    UI.selectedTrackerId = nil
    UI.listActiveExpanded = true
    UI.listInactiveExpanded = false
    UI.editorBasicExpanded = true
    UI.editorTrackingExpanded = true
    UI.editorAppearanceExpanded = true
    UI.editorBorderExpanded = false
    UI.editorValueExpanded = false
    UI.editorBuilt = false
    UI.topTabs = containerFrame.tabBar
    UI.aurasView = nil
    UI.settingsView = nil
    UI.settingsBody = nil
    UI.visibilityCard = nil
    UI.listHost = nil
    UI.listStack = nil
    UI.hideSkyridingCheckbox = nil
    UI.hidePetBattlesCheckbox = nil
    UI.hideCinematicsCheckbox = nil
    UI.editorHost = nil
    UI.editorStack = nil
    if UI.editorHeader then
        UI.editorHeader:Hide()
        UI.editorHeader:SetParent(nil)
    end
    if UI.editorHeaderClip then
        UI.editorHeaderClip:Hide()
    end
    UI.editorHeader = nil
    UI.editorHeaderPlaceholder = nil
    UI.editorHeaderBackground = nil
    UI.editorSpellIcon = nil
    UI.editorNameLabel = nil
    UI.editorSubtitleLabel = nil
    UI.pendingClocks = {}
    UI.listReady = false
    UI.trackerRows = nil
    UI.activeIds = nil
    UI.inactiveIds = nil
    UI.activeGroup = nil
    UI.inactiveGroup = nil
    UI.activeRowStack = nil
    UI.inactiveRowStack = nil
    UI.summaryLabel = nil
    UI.summaryText = nil
    UI.summaryIcon = nil
    UI.summaryIconPath = nil
    UI.summaryHeader = nil
    UI.summaryAddButton = nil
    UI.scopeClassDropdown = nil
    UI.scopeSpecDropdown = nil
    UI.scopeSpecDropdownClass = nil
    UI.scopeRoleControl = nil
    UI.scopeAlwaysHint = nil
    UI.scopeSetCurrentButton = nil
    UI.contentBody = nil
    UI.emptyEditorHost = nil
    UI.emptyEditorLabel = nil

    UI.settingsContainer = containerFrame
    if UI.topTabs then
        UI.topTabs:SetSelected(UI.activeTab)
        UI.topTabs:SetOnSelect(SelectTab)
    end
    local height = BuildContent(containerFrame)
    containerFrame:SetContentHeight(height)
    containerFrame:RefreshContentInteractive()
    -- Overlay is parented to the shared page host. Hide it with this page's body, not the
    -- scroll child (that parent stays shown when switching modules).
    containerFrame:HookScript("OnShow", function()
        UI.SelectFirstTrackerEnabledForCurrentPlayer()
        if UI.activeTab == UI.TAB_SETTINGS then
            UI.RefreshVisibilityControls()
        end
        UI.SyncEditorHeaderPosition()
    end)
    containerFrame:HookScript("OnHide", function()
        HideDeleteConfirm()
        UI.SyncEditorHeaderPosition()
    end)
    return height
end

function AuraTracker:OnEnable()
    ns.MainPanel:RegisterSection({
        title = L.AURA_TRACKER_TITLE,
        group = ns.PanelGroups.COMBAT,
        enabled = AuraTracker:IsEnabled(),
        onEnabledChanged = function(enabled)
            AuraTracker:SetEnabled(enabled)
            UI.SyncEditorHeaderPosition()
        end,
        tabs = {
            { value = UI.TAB_AURAS, text = L.AURA_TRACKER_TAB_AURAS },
            { value = UI.TAB_SETTINGS, text = L.AURA_TRACKER_TAB_SETTINGS },
        },
        initialTab = UI.TAB_AURAS,
        build = Build,
    })
    UI.ListenForSharedMedia()
    AuraTrackerBarUI.Enable()
end

function AuraTracker:OnTrackerListChanged()
    AuraTrackerBarUI.Update(nil)
    if UI.listHost then
        UI.SyncTrackerList()
    end
end

---Live target, focus, and reaction changes. The settings list and editor stay as they are.
function AuraTracker:OnTrackingRefresh()
    AuraTrackerBarUI.Update(nil)
end

---@param trackerId integer|nil
function AuraTracker:OnTrackerChanged(trackerId)
    local started = Profile.Start()
    local scrollBefore, heightBefore, pendingBefore
    if Profile.IsRecording() and trackerId == nil then
        local scroll = UI.PageScrollFrame(UI.settingsContainer)
        scrollBefore = scroll and scroll:GetVerticalScroll() or nil
        heightBefore = UI.contentBody and UI.contentBody:GetHeight() or nil
        pendingBefore = AuraTrackerBarUI.HasPendingAppearance()
    end
    AuraTrackerBarUI.Update(trackerId)
    if UI.listHost then
        UI.RefreshPendingClocks()
        if trackerId == nil then
            UI.SyncTrackerList()
            if UI.RefreshActivationScopeControl then
                UI.RefreshActivationScopeControl()
            end
        else
            UI.SyncTrackerRow(trackerId)
            if trackerId == UI.selectedTrackerId and UI.RefreshEditorHeader then
                UI.RefreshEditorHeader(trackerId)
            end
        end
    end
    if Profile.IsRecording() and trackerId == nil then
        local scroll = UI.PageScrollFrame(UI.settingsContainer)
        if scroll and scrollBefore then
            Profile.Mark("ui.scrollDeltaPx", scroll:GetVerticalScroll() - scrollBefore)
        end
        if heightBefore and UI.contentBody then
            Profile.Mark("ui.contentHeightDeltaPx", UI.contentBody:GetHeight() - heightBefore)
        end
        if pendingBefore and not AuraTrackerBarUI.HasPendingAppearance() then
            Profile.Inc("ui.pendingCleared")
        end
    end
    Profile.Stop("ui.onTrackerChanged", started)
end

---@param trackerId integer
function AuraTracker:OnAppearanceChanged(trackerId)
    AuraTrackerBarUI.ApplyAppearance(trackerId)
    if not UI.refreshingControls then
        UI.RefreshPendingClocks()
    end
end
