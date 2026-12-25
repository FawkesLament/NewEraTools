-- Tactical Note settings UI: header options, Boss/Raid/Personal selector, collapsible rules, and syntax editor.
local _, ns = ...
local L = ns.L
local Theme = ns.Theme
local Group = ns.Api.Group
local Instance = ns.Api.Instance
local Player = ns.Api.Player
local Checkbox = ns.Checkbox
local Dropdown = ns.Dropdown
local Layout = ns.Layout
local WarningWindow = ns.WarningWindow
local Widgets = ns.Widgets

local Colors = Theme.Colors
local Fonts = Theme.Fonts
local Sizes = Theme.Sizes
local Spacing = Theme.Spacing

local TacticalNote = ns.Modules.Get("TacticalNote")
local Internals = ns.Modules.Internals("TacticalNote")
local Syntax = Internals.Syntax
local Editor = Internals.Editor
local ConditionCard = Internals.ConditionCard

local CFG = {
    MIN_EDITOR_HEIGHT = 240,
    STATUS_BAR_HEIGHT = 24,
    LEAD_TIME_DIGITS = 4,
}

local state = {
    encounterID = TacticalNote.DEFAULT_ENCOUNTER_ID,
    kind = TacticalNote.KIND_RAID,
    noteID = nil,
    conditionsExpanded = false,
    pendingDeleteNoteID = nil,
    lastMatchSummary = "",
    lastMatchLines = {},
}

local ui = {
    editor = nil,
    conditionCard = nil,
    statusLabel = nil,
    matchSummaryLabel = nil,
    deleteConfirmWindow = nil,
    kindTabs = nil,
    noteEnabledBox = nil,
    noteDropdown = nil,
    condToggleButton = nil,
    deleteButton = nil,
    condSlot = nil,
    refreshLayoutHeights = nil,
}

---@param color { r: number, g: number, b: number }
---@return string
local function ColorToHex(color)
    return string.format(
        "%02x%02x%02x",
        math.floor(math.min(math.max(color.r, 0), 1) * 255 + 0.5),
        math.floor(math.min(math.max(color.g, 0), 1) * 255 + 0.5),
        math.floor(math.min(math.max(color.b, 0), 1) * 255 + 0.5)
    )
end

---@param summaryText string
---@param isError boolean|nil
local function RenderStatusBar(summaryText, isError)
    if not ui.statusLabel then
        return
    end
    ui.statusLabel:SetText(summaryText or "")
    local color = isError and Colors.Status.ERROR or Colors.Text.MUTED
    ui.statusLabel:SetTextColor(Widgets.UnpackColor(color))
end

TacticalNote.RenderStatusBar = RenderStatusBar

---@param entry TacticalNoteEntry|nil
local function LoadNoteIntoEditor(entry)
    state.noteID = entry and entry.id or nil
    TacticalNote:SetSelectedNoteID(state.noteID)
    local rawText = entry and entry.text or ""
    if ui.editor then
        ui.editor:LoadText(rawText, entry ~= nil)
    end
    TacticalNote:UpdateStatusBar(TacticalNote.FormatSavedStatus(rawText), false)
end

local RefreshAll

local function HideDeleteConfirm()
    state.pendingDeleteNoteID = nil
    if ui.deleteConfirmWindow then
        ui.deleteConfirmWindow:Hide()
    end
end

---@param targetID string
local function ExecuteDeleteNote(targetID)
    TacticalNote:DeleteNote(state.encounterID, targetID)
    if state.noteID == targetID then
        state.noteID = nil
    end
    RefreshAll(true)
end

local function ConfirmPendingDelete()
    local targetID = state.pendingDeleteNoteID
    HideDeleteConfirm()
    if not targetID then
        return
    end
    ExecuteDeleteNote(targetID)
end

local function EnsureDeleteConfirmWindow()
    if ui.deleteConfirmWindow then
        return ui.deleteConfirmWindow
    end
    ui.deleteConfirmWindow = WarningWindow.Create({
        name = ns.ADDON_NAME .. "TacticalNoteDeleteConfirm",
        title = L.TACTICAL_NOTE_DELETE_CONFIRM_TITLE,
        hint = "",
        actionText = L.TACTICAL_NOTE_DELETE_CONFIRM_ACTION,
        onAction = ConfirmPendingDelete,
        closable = true,
        onClose = HideDeleteConfirm,
        draggable = true,
        onClick = function() end,
    })
    ui.deleteConfirmWindow:SetFrameStrata("DIALOG")
    return ui.deleteConfirmWindow
end

local function PromptDeleteCurrentNote()
    if not state.noteID then
        return
    end
    if ui.editor then
        ui.editor:Flush()
    end
    local entry = TacticalNote:GetNoteByID(state.encounterID, state.noteID)
    if not entry then
        return
    end
    if (entry.text or "") == "" then
        ExecuteDeleteNote(entry.id)
        return
    end
    state.pendingDeleteNoteID = entry.id
    local window = EnsureDeleteConfirmWindow()
    local panelScale = (ns.MainPanel and ns.MainPanel.GetScale and ns.MainPanel.GetScale()) or 1
    window:SetWindowScale(panelScale)
    window:SetWarningText(
        L.TACTICAL_NOTE_DELETE_CONFIRM_TITLE,
        string.format(L.TACTICAL_NOTE_DELETE_CONFIRM_HINT, entry.name)
    )
    window:Show()
    window:Raise()
end

---@param frame Frame
---@return ScrollFrame|nil
local function FindPageScrollFrame(frame)
    local current = frame and frame:GetParent()
    while current do
        if current.GetObjectType and current:GetObjectType() == "ScrollFrame" then
            return current
        end
        current = current:GetParent()
    end
    return nil
end

---@param parent Frame
---@param text string
---@param initial boolean
---@param onChanged fun(checked: boolean)
---@return Frame group, CheckButton box
local function CreateLabeledCheckbox(parent, text, initial, onChanged)
    local group = CreateFrame("Frame", nil, parent)
    local box = Checkbox.Create(group)
    box:SetChecked(initial)

    local label = Widgets.CreateLabel(group, Fonts.BODY, text)
    label:SetJustifyH("LEFT")
    label:SetWordWrap(false)

    local hitArea = CreateFrame("Button", nil, group)
    hitArea:SetPoint("LEFT", box, "RIGHT", Spacing.SMALL, 0)
    hitArea:SetSize(math.max(label:GetStringWidth(), 1), Sizes.CONTROL_HEIGHT)
    label:SetPoint("LEFT", hitArea, "LEFT")

    box:SetPoint("LEFT", group, "LEFT")
    box:SetScript("OnClick", function(self)
        onChanged(self:GetChecked() == true)
    end)
    hitArea:SetScript("OnClick", function()
        local nextChecked = not box:GetChecked()
        box:SetChecked(nextChecked)
        onChanged(nextChecked)
    end)

    group:SetSize(Sizes.CHECKBOX + Spacing.SMALL + label:GetStringWidth(), Sizes.CONTROL_HEIGHT)
    return group, box
end

---@return DropdownItem[]
local function BuildEncounterDropdownItems()
    local items = {}
    local bodyHex = ColorToHex(Colors.Text.BODY)
    local primaryHex = ColorToHex(Colors.Text.PRIMARY)
    local headingHex = ColorToHex(Colors.Text.HEADING)
    local mutedHex = ColorToHex(Colors.Text.MUTED)
    local lastInstanceName = nil

    for _, encounter in ipairs(TacticalNote:GetEncounters()) do
        local instanceName = encounter.instanceName
        local bossName = encounter.bossName or encounter.name
        local order = encounter.order
        if type(instanceName) == "string" and instanceName ~= "" then
            if instanceName ~= lastInstanceName then
                lastInstanceName = instanceName
                items[#items + 1] = {
                    isHeader = true,
                    text = instanceName,
                }
            end
            local triggerText
            local menuText
            if type(order) == "number" and order > 0 then
                triggerText = string.format(
                    "|cff%s%s #%d · |r|cff%s%s|r",
                    bodyHex,
                    instanceName,
                    order,
                    primaryHex,
                    bossName
                )
                menuText = string.format("|cff%s#%d|r  |cff%s%s|r", mutedHex, order, headingHex, bossName)
            else
                triggerText = string.format("|cff%s%s · |r|cff%s%s|r", bodyHex, instanceName, primaryHex, bossName)
                menuText = string.format("|cff%s%s|r", headingHex, bossName)
            end
            items[#items + 1] = {
                value = encounter.id,
                text = triggerText,
                menuText = menuText,
                indent = Spacing.SMALL,
            }
        else
            items[#items + 1] = {
                value = encounter.id,
                text = encounter.name,
            }
        end
    end
    return items
end

---@param entry TacticalNoteEntry
---@return string
local function FormatConditionTag(entry)
    local diffTag = TacticalNote.GetDifficultyLabel(entry.difficulty)
    local scopeTag = TacticalNote.GetScopeBadge(entry)
    if scopeTag ~= "" then
        return diffTag .. " · " .. scopeTag
    end
    return diffTag
end

---@return integer|nil
local function GetLiveInstanceDifficultyID()
    local instInfo = Instance.GetInfo()
    if
        instInfo.difficultyID == TacticalNote.DIFF_NORMAL
        or instInfo.difficultyID == TacticalNote.DIFF_HEROIC
        or instInfo.difficultyID == TacticalNote.DIFF_MYTHIC
    then
        return instInfo.difficultyID
    end
    return nil
end

---@return integer
local function GetEffectiveDifficultyID()
    local liveDiff = GetLiveInstanceDifficultyID()
    if liveDiff then
        return liveDiff
    end
    local selectedEntry = TacticalNote:GetNoteByID(state.encounterID, state.noteID)
    if selectedEntry and selectedEntry.difficulty ~= TacticalNote.DIFF_ANY then
        return selectedEntry.difficulty
    end
    return TacticalNote.DIFF_ANY
end

local function RefreshMatchSummary()
    local ctx = Player.GetActivationContext()
    local effectiveDiff = GetEffectiveDifficultyID()
    local resolved = TacticalNote:ResolveActiveNotes(state.encounterID, effectiveDiff, ctx)
    local diffLabel = TacticalNote.GetDifficultyLabel(effectiveDiff)
    local specLabelText = Player.GetSpecializationName(ctx.specializationId)
        or Player.GetClassName(ctx.classFile)
        or L.COMMON_ALL

    local parts = {}
    local lines = {}
    if resolved.raid then
        local tag = string.format(L.TACTICAL_NOTE_MATCH_RAID_TAG, resolved.raid.name)
        parts[#parts + 1] = tag
        lines[#lines + 1] = tag
    end
    for _, personal in ipairs(resolved.personal) do
        local tag = string.format(L.TACTICAL_NOTE_MATCH_PERSONAL_TAG, personal.name)
        parts[#parts + 1] = tag
        lines[#lines + 1] = tag
    end

    local summaryText
    if #parts == 0 then
        summaryText = string.format(L.TACTICAL_NOTE_MATCH_SUMMARY, diffLabel, specLabelText, L.TACTICAL_NOTE_MATCH_NONE)
    else
        summaryText =
            string.format(L.TACTICAL_NOTE_MATCH_SUMMARY, diffLabel, specLabelText, table.concat(parts, " + "))
    end
    state.lastMatchSummary = summaryText
    state.lastMatchLines = lines

    if ui.matchSummaryLabel then
        ui.matchSummaryLabel:SetText(summaryText)
        local color = #parts > 0 and Colors.Text.ACCENT_MUTED_HOVER or Colors.Text.MUTED
        ui.matchSummaryLabel:SetTextColor(Widgets.UnpackColor(color))
    end
end

local function RefreshConditionControls()
    local entry = TacticalNote:GetNoteByID(state.encounterID, state.noteID)
    if ui.conditionCard then
        ui.conditionCard:Refresh(entry, state.conditionsExpanded)
    end
    if ui.refreshLayoutHeights then
        ui.refreshLayoutHeights()
    end
end

local function RefreshNoteSelector()
    local raidCount = #TacticalNote:ListNotes(state.encounterID, TacticalNote.KIND_RAID)
    local personalCount = #TacticalNote:ListNotes(state.encounterID, TacticalNote.KIND_PERSONAL)
    if ui.kindTabs then
        ui.kindTabs:SetItems({
            { value = TacticalNote.KIND_RAID, text = string.format(L.TACTICAL_NOTE_TAB_RAID, raidCount) },
            { value = TacticalNote.KIND_PERSONAL, text = string.format(L.TACTICAL_NOTE_TAB_PERSONAL, personalCount) },
        })
        ui.kindTabs:SetSelected(state.kind)
    end

    local entries = TacticalNote:ListNotes(state.encounterID, state.kind)

    local selectedEntry = nil
    for _, entry in ipairs(entries) do
        if entry.id == state.noteID then
            selectedEntry = entry
            break
        end
    end
    if not selectedEntry and entries[1] then
        selectedEntry = entries[1]
        state.noteID = selectedEntry.id
    elseif not selectedEntry then
        state.noteID = nil
    end

    local ctx = Player.GetActivationContext()
    local resolved = TacticalNote:ResolveActiveNotes(state.encounterID, GetEffectiveDifficultyID(), ctx)

    if ui.noteDropdown then
        local items = {}
        for _, entry in ipairs(entries) do
            local statusPrefix
            local statusWord
            local color
            if not entry.enabled then
                statusPrefix = "[" .. L.TACTICAL_NOTE_STATUS_DISABLED .. "] "
                statusWord = L.TACTICAL_NOTE_STATUS_DISABLED
                color = Colors.Text.HINT
            elseif resolved.activeById[entry.id] then
                statusPrefix = "● "
                statusWord = L.TACTICAL_NOTE_STATUS_ACTIVE
                color = Colors.Status.SUCCESS
            else
                statusPrefix = "○ "
                statusWord = L.TACTICAL_NOTE_STATUS_INACTIVE
                color = Colors.Text.BODY
            end
            local condTag = FormatConditionTag(entry)
            items[#items + 1] = {
                value = entry.id,
                text = statusPrefix .. entry.name .. "  [" .. condTag .. "]",
                menuText = statusPrefix .. entry.name .. "  [" .. condTag .. "] · " .. statusWord,
                color = color,
            }
        end
        if #items == 0 then
            items[1] = {
                value = "__empty__",
                text = L.TACTICAL_NOTE_EMPTY_LIST,
                color = Colors.Text.HINT,
            }
            ui.noteDropdown:SetItems(items)
            ui.noteDropdown:SetSelected("__empty__")
            ui.noteDropdown:SetEnabled(false)
        else
            ui.noteDropdown:SetItems(items)
            ui.noteDropdown:SetSelected(state.noteID)
            ui.noteDropdown:SetEnabled(true)
        end
    end

    if ui.noteEnabledBox then
        ui.noteEnabledBox:SetEnabled(selectedEntry ~= nil)
        ui.noteEnabledBox:SetChecked(selectedEntry ~= nil and selectedEntry.enabled == true)
    end
    if ui.condToggleButton then
        ui.condToggleButton:SetEnabled(selectedEntry ~= nil)
        local arrow = (state.conditionsExpanded and selectedEntry ~= nil) and " ▲" or " ▼"
        ui.condToggleButton:SetText(L.TACTICAL_NOTE_CONDITIONS .. arrow)
    end
    if ui.deleteButton then
        ui.deleteButton:SetEnabled(selectedEntry ~= nil)
    end
end

---@param reloadEditor boolean
RefreshAll = function(reloadEditor)
    RefreshNoteSelector()
    RefreshConditionControls()
    RefreshMatchSummary()
    if reloadEditor then
        LoadNoteIntoEditor(TacticalNote:GetNoteByID(state.encounterID, state.noteID))
    end
end

---Builds the compact global options strip mounted on the page header's right shoulder.
---@param container Frame
local function BuildHeaderOptions(container)
    if not container.SetHeaderAction then
        return
    end
    local bar = CreateFrame("Frame", nil, container)
    bar:SetHeight(Sizes.CONTROL_HEIGHT)

    local calloutToggle, calloutBox = CreateLabeledCheckbox(
        bar,
        L.TACTICAL_NOTE_ENABLE_CALLOUT,
        TacticalNote:IsCalloutEnabled(),
        function(checked)
            TacticalNote:SetCalloutEnabled(checked)
        end
    )
    local previewToggle, previewBox = CreateLabeledCheckbox(
        bar,
        L.TACTICAL_NOTE_ENABLE_PREVIEW,
        TacticalNote:IsPreviewEnabled(),
        function(checked)
            TacticalNote:SetPreviewEnabled(checked)
        end
    )

    local leadGroup = CreateFrame("Frame", nil, bar)
    local leadLabel = Widgets.CreateLabel(leadGroup, Fonts.BODY, L.TACTICAL_NOTE_DEFAULT_LEAD_TIME)
    leadLabel:SetJustifyH("LEFT")
    leadLabel:SetWordWrap(false)
    leadLabel:SetPoint("LEFT", leadGroup, "LEFT")

    local leadTimeBox = Widgets.CreateNumberBox(leadGroup, CFG.LEAD_TIME_DIGITS, { decimal = true })
    leadTimeBox:SetPoint("LEFT", leadLabel, "RIGHT", Spacing.SMALL, 0)
    leadTimeBox:SetText(TacticalNote.FormatLeadTime(TacticalNote:GetDefaultLeadTime()))

    local function CommitLeadTime()
        local _, currentValue = TacticalNote:SetDefaultLeadTime(leadTimeBox:GetText())
        leadTimeBox:SetText(TacticalNote.FormatLeadTime(currentValue))
    end
    leadTimeBox:HookScript("OnEnterPressed", CommitLeadTime)
    leadTimeBox:HookScript("OnEditFocusLost", CommitLeadTime)

    leadGroup:SetSize(leadLabel:GetStringWidth() + Spacing.SMALL + leadTimeBox:GetWidth(), Sizes.CONTROL_HEIGHT)

    Layout.Row(bar, { calloutToggle, previewToggle, leadGroup }, Spacing.MEDIUM)
    local totalWidth = calloutToggle:GetWidth() + previewToggle:GetWidth() + leadGroup:GetWidth() + Spacing.MEDIUM * 2
    bar:SetSize(totalWidth, Sizes.CONTROL_HEIGHT)
    bar.SetEnabled = function(_, enabled)
        local isEnabled = enabled == true
        calloutBox:SetEnabled(isEnabled)
        previewBox:SetEnabled(isEnabled)
        leadTimeBox:SetEnabled(isEnabled)
    end
    container:SetHeaderAction(bar)
end

---@param container Frame
---@return number
local function Build(container)
    state.encounterID = TacticalNote:GetSelectedEncounterID()
    state.kind = TacticalNote:GetSelectedKind()
    state.noteID = TacticalNote:GetSelectedNoteID()

    BuildHeaderOptions(container)

    local stack = Layout.Stack(container, {
        paddingX = Spacing.SMALL,
        paddingY = Spacing.SMALL,
        spacing = Spacing.SMALL,
    })

    -- Row 1: Encounter dropdown (all catalog bosses grouped by raid) + Raid/Personal tabs.
    local contextRow = stack:AddRow(Sizes.CONTROL_ROW_HEIGHT)

    ui.kindTabs = Widgets.CreateSegmentedControl(contextRow, {
        { value = TacticalNote.KIND_RAID, text = string.format(L.TACTICAL_NOTE_TAB_RAID, 0) },
        { value = TacticalNote.KIND_PERSONAL, text = string.format(L.TACTICAL_NOTE_TAB_PERSONAL, 0) },
    }, function(nextKind)
        if nextKind == state.kind then
            return
        end
        if ui.editor then
            ui.editor:FinalizeAndFlush()
        end
        state.kind = nextKind
        TacticalNote:SetSelectedKind(nextKind)
        state.noteID = nil
        RefreshAll(true)
    end)
    ui.kindTabs:SetPoint("RIGHT", contextRow, "RIGHT")

    local encounterDropdown
    encounterDropdown = Dropdown.Create(contextRow, BuildEncounterDropdownItems(), function(nextEncounterID)
        if nextEncounterID == state.encounterID then
            return
        end
        if ui.editor then
            ui.editor:FinalizeAndFlush()
        end
        state.encounterID = nextEncounterID
        TacticalNote:SetSelectedEncounterID(nextEncounterID)
        state.noteID = nil
        encounterDropdown:SetSelected(nextEncounterID)
        RefreshAll(true)
    end)
    encounterDropdown:SetAutoWidth(false)
    encounterDropdown:SetJustifyH("LEFT")
    encounterDropdown:SetMaxVisibleRows(14)
    encounterDropdown:SetPoint("LEFT", contextRow, "LEFT")
    encounterDropdown:SetPoint("RIGHT", ui.kindTabs, "LEFT", -Spacing.SMALL, 0)
    encounterDropdown:SetSelected(state.encounterID)
    Widgets.AttachTooltip(encounterDropdown, "ANCHOR_TOP", function(tooltip)
        tooltip:SetText(L.TACTICAL_NOTE_ENCOUNTER)
    end)

    -- Row 2: Active toggle + Note selector dropdown + Rules toggle + New / Delete.
    local noteRow = stack:AddRow(Sizes.CONTROL_ROW_HEIGHT)

    ui.noteEnabledBox = Checkbox.Create(noteRow)
    ui.noteEnabledBox:SetPoint("LEFT", noteRow, "LEFT")
    ui.noteEnabledBox:SetScript("OnClick", function(self)
        if not state.noteID then
            return
        end
        TacticalNote:UpdateNote(state.encounterID, state.noteID, { enabled = self:GetChecked() == true })
        RefreshAll(false)
    end)
    Widgets.AttachTooltip(ui.noteEnabledBox, "ANCHOR_TOP", function(tooltip)
        tooltip:SetText(L.TACTICAL_NOTE_ENABLE_NOTE_TOOLTIP)
    end)

    ui.deleteButton = Widgets.CreateButton(noteRow, L.COMMON_DELETE, PromptDeleteCurrentNote, "secondary")
    ui.deleteButton:SetPoint("RIGHT", noteRow, "RIGHT")

    local newButton = Widgets.CreateButton(noteRow, L.COMMON_NEW, function()
        if ui.editor then
            ui.editor:Flush()
        end
        local defaultDifficulty = TacticalNote.DIFF_ANY
        if state.encounterID ~= TacticalNote.DEFAULT_ENCOUNTER_ID then
            defaultDifficulty = GetLiveInstanceDifficultyID() or TacticalNote.DIFF_ANY
        end
        local created = TacticalNote:CreateNote(state.encounterID, {
            kind = state.kind,
            difficulty = defaultDifficulty,
        })
        state.noteID = created.id
        state.conditionsExpanded = true
        RefreshAll(true)
    end, "accent")
    newButton:SetPoint("RIGHT", ui.deleteButton, "LEFT", -Spacing.TINY, 0)

    ui.condToggleButton = Widgets.CreateButton(noteRow, L.TACTICAL_NOTE_CONDITIONS .. " ▼", function()
        state.conditionsExpanded = not state.conditionsExpanded
        RefreshNoteSelector()
        RefreshConditionControls()
    end, "secondary")
    ui.condToggleButton:SetPoint("RIGHT", newButton, "LEFT", -Spacing.TINY, 0)

    ui.noteDropdown = Dropdown.Create(noteRow, {}, function(nextNoteID)
        if nextNoteID == "__empty__" or nextNoteID == state.noteID then
            return
        end
        if ui.editor then
            ui.editor:FinalizeAndFlush()
        end
        state.noteID = nextNoteID
        RefreshAll(true)
    end)
    ui.noteDropdown:SetAutoWidth(false)
    ui.noteDropdown:SetJustifyH("LEFT")
    ui.noteDropdown:SetPoint("LEFT", ui.noteEnabledBox, "RIGHT", Spacing.SMALL, 0)
    ui.noteDropdown:SetPoint("RIGHT", ui.condToggleButton, "LEFT", -Spacing.SMALL, 0)

    -- Collapsible condition drawer (zero height when collapsed).
    ui.condSlot = CreateFrame("Frame", nil, container)
    stack:Add(ui.condSlot, 0, 0)
    ui.conditionCard = ConditionCard.Create(ui.condSlot, {
        onNameChanged = function(trimmedName)
            if not state.noteID then
                return
            end
            TacticalNote:UpdateNote(state.encounterID, state.noteID, { name = trimmedName })
            RefreshNoteSelector()
            RefreshMatchSummary()
        end,
        onUpdateNote = function(patch, silent)
            if not state.noteID then
                return
            end
            TacticalNote:UpdateNote(state.encounterID, state.noteID, patch)
            if not silent then
                RefreshAll(false)
            end
        end,
    })

    -- Main full-width syntax-highlighted editor.
    local editorSurface = Widgets.CreateSurface(container, Colors.Surface.WELL, Colors.Border.DEFAULT)
    stack:Add(editorSurface, CFG.MIN_EDITOR_HEIGHT)
    ui.editor = Editor.Create(editorSurface, {
        debounceSeconds = TacticalNote.DEBOUNCE_SECONDS,
        countLines = TacticalNote.CountLines,
        onDirty = function()
            TacticalNote:UpdateStatusBar(L.TACTICAL_NOTE_STATUS_UNSAVED, false)
        end,
        onCommit = function(rawText)
            if state.noteID then
                TacticalNote:UpdateStatusBar(TacticalNote.FormatSavedStatus(rawText), false)
                TacticalNote:SaveNoteText(state.encounterID, state.noteID, rawText)
            end
        end,
    })

    -- Bottom status bar: save status (left) + hoverable match summary (right).
    local statusBar = Widgets.CreateSurface(container, Colors.Surface.CARD, Colors.Border.HAIRLINE)
    stack:Add(statusBar, CFG.STATUS_BAR_HEIGHT)

    statusBar:EnableMouse(true)
    Widgets.AttachTooltip(statusBar, "ANCHOR_TOP", function(tooltip)
        tooltip:SetText(state.lastMatchSummary)
        for _, line in ipairs(state.lastMatchLines) do
            tooltip:AddLine("  " .. line, 0.85, 0.9, 0.95)
        end
    end)

    ui.statusLabel = Widgets.CreateLabel(statusBar, Fonts.SMALL_MUTED, "")
    ui.statusLabel:SetJustifyH("LEFT")
    ui.statusLabel:SetWordWrap(false)
    ui.statusLabel:SetPoint("LEFT", statusBar, "LEFT", Spacing.SMALL, 0)

    ui.matchSummaryLabel = Widgets.CreateLabel(statusBar, Fonts.SMALL_MUTED, "")
    ui.matchSummaryLabel:SetJustifyH("RIGHT")
    ui.matchSummaryLabel:SetWordWrap(false)
    ui.matchSummaryLabel:SetPoint("LEFT", ui.statusLabel, "RIGHT", Spacing.MEDIUM, 0)
    ui.matchSummaryLabel:SetPoint("RIGHT", statusBar, "RIGHT", -Spacing.SMALL, 0)

    local pageScroll = FindPageScrollFrame(container)

    local function SyncViewportHeight()
        if ui.condSlot and ui.conditionCard then
            local entry = TacticalNote:GetNoteByID(state.encounterID, state.noteID)
            stack:SetEntryHeight(ui.condSlot, ui.conditionCard:GetDesiredHeight(entry, state.conditionsExpanded))
        end
        if pageScroll then
            local viewHeight = pageScroll:GetHeight() or 0
            if viewHeight > 0 then
                local currentEditorHeight = editorSurface:GetHeight() or CFG.MIN_EDITOR_HEIGHT
                local fixedOverhead = stack:GetHeight() - currentEditorHeight
                local targetEditorHeight = math.max(math.floor(viewHeight - fixedOverhead), CFG.MIN_EDITOR_HEIGHT)
                stack:SetEntryHeight(editorSurface, targetEditorHeight)
            end
        end
        if container.SetContentHeight then
            container:SetContentHeight(stack:GetHeight())
        end
        if ui.editor then
            ui.editor:SyncGeometry()
        end
    end

    ui.refreshLayoutHeights = SyncViewportHeight

    if pageScroll then
        pageScroll:HookScript("OnSizeChanged", SyncViewportHeight)
    end

    container:HookScript("OnShow", function()
        RefreshAll(false)
        if ui.editor then
            ui.editor:OnShow()
        end
    end)

    container:HookScript("OnHide", function()
        if ui.editor then
            ui.editor:OnHide()
        end
        HideDeleteConfirm()
    end)

    RefreshAll(true)
    SyncViewportHeight()
    return stack:GetHeight()
end

function TacticalNote:OnEnable()
    Syntax.SetPlayerColorResolver(TacticalNote.ResolveRosterPlayerColor)
    self:EnableContextTracking()
    Group.OnRosterChanged(function()
        TacticalNote.InvalidateRosterColorCache()
        Syntax.ClearCache()
        if ui.editor then
            ui.editor:OnRosterChanged()
        end
    end)
    local function RefreshIfVisible()
        if ui.noteDropdown and ui.noteDropdown:IsVisible() then
            RefreshAll(false)
        end
    end
    Player.OnChanged(RefreshIfVisible)
    Instance.OnDifficultyChanged(RefreshIfVisible)
    ns.MainPanel:RegisterSection({
        title = L.TACTICAL_NOTE_TITLE,
        group = ns.PanelGroups.COMBAT,
        subtitle = L.TACTICAL_NOTE_SUBTITLE,
        build = Build,
    })
end
