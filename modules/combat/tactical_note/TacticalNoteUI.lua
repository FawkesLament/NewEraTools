-- Tactical Note UI: header underline tabs (Raid/Personal/Settings/Help), toolbar, notice bar, and syntax editor.
local _, ns = ...
local L = ns.L
local EncounterPhases = ns.EncounterPhases
local Theme = ns.Theme
local Util = ns.Util
local Group = ns.Api.Group
local Instance = ns.Api.Instance
local Player = ns.Api.Player
local Unit = ns.Api.Unit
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
local Diagnostics = Internals.Diagnostics
local PreviewController = Internals.PreviewController
local Runner = Internals.Runner
local Sync = Internals.Sync
local Syntax = Internals.Syntax
local Editor = Internals.Editor
local NameDialog = Internals.NameDialog
local ActionMenu = Internals.ActionMenu
local PreviewWindow = Internals.PreviewWindow
local SettingsTab = Internals.SettingsTab
local HelpTab = Internals.HelpTab

local TAB_RAID = TacticalNote.KIND_RAID
local TAB_PERSONAL = TacticalNote.KIND_PERSONAL
local TAB_SETTINGS = "settings"
local TAB_HELP = "help"

local CFG = {
    MIN_EDITOR_HEIGHT = 240,
    PHASE_BAR_HEIGHT = 22,
    PHASE_PILL_HEIGHT = 18,
    PHASE_PILL_PAD_X = 7,
    MESSAGE_ROW_HEIGHT = 20,
    MESSAGE_PAD_Y = 2,
    MAX_VISIBLE_MESSAGES = 3,
    MAX_TOOLTIP_MESSAGES = 12,
    STATUS_BAR_HEIGHT = 24,
    DIFF_DROPDOWN_WIDTH = 96,
    SPEC_DROPDOWN_WIDTH = 120,
    ICON_BUTTON_WIDTH = 26,
    MORE_BUTTON_WIDTH = 28,
}

local ACTIVE_BUTTON_FILL = Theme.Mix(Colors.Surface.RAISED, Colors.Status.SUCCESS, 0.22)
local TESTING_BUTTON_FILL = Theme.Mix(Colors.Surface.RAISED, Colors.Status.WARNING, 0.24)
local NOTICE_BG = Theme.Mix(Colors.Surface.WELL, Colors.Status.WARNING, 0.12)
local NOTICE_BORDER = Theme.WithAlpha(Colors.Status.WARNING, 0.45)
local ERROR_BG = Theme.Mix(Colors.Surface.WELL, Colors.Status.ERROR, 0.14)
local ERROR_BORDER = Theme.WithAlpha(Colors.Status.ERROR, 0.55)

local state = {
    tab = TAB_RAID,
    encounterID = TacticalNote.DEFAULT_ENCOUNTER_ID,
    difficulty = TacticalNote.DIFF_MYTHIC,
    specID = nil,
    noteID = nil,
    pendingDeleteNoteID = nil,
    lastMatchSummary = "",
    diagnostics = {},
    phaseBarHeight = 0,
    messageBarHeight = 0,
}

local ui = {
    container = nil,
    topTabs = nil,
    editorView = nil,
    settingsView = nil,
    settingsTab = nil,
    helpView = nil,
    helpTab = nil,
    locationRow = nil,
    encounterDropdown = nil,
    encounterItems = nil,
    diffDropdown = nil,
    diffItems = nil,
    specDropdown = nil,
    specItems = nil,
    currentSpecButton = nil,
    planRow = nil,
    planDropdown = nil,
    newButton = nil,
    moreButton = nil,
    testButton = nil,
    activateButton = nil,
    syncButton = nil,
    phaseSlot = nil,
    phaseBar = nil,
    phaseTitleLabel = nil,
    phasePills = nil,
    noticeSlot = nil,
    noticeBar = nil,
    messageRows = nil,
    editorSurface = nil,
    editor = nil,
    statusLabel = nil,
    matchSummaryLabel = nil,
    nameDialog = nil,
    actionMenu = nil,
    deleteConfirmWindow = nil,
    previewWindow = nil,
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

---@return integer|nil
local function GetLiveRaidDifficultyID()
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

---Returns the player's current raid difficulty, defaulting to Mythic in open world / non-raid zones.
---@return integer
local function GetCurrentEnvironmentDifficulty()
    return GetLiveRaidDifficultyID() or TacticalNote.DIFF_MYTHIC
end

---@return integer|nil
local function GetFallbackSpecID()
    local current = Player.GetSpecializationId()
    if current then
        return current
    end
    local ownSpecs = Player.ListSpecializations()
    if ownSpecs[1] then
        return ownSpecs[1].id
    end
    for _, cls in ipairs(Player.ListAllClasses()) do
        local specs = Player.ListSpecializationsForClass(cls.classFile)
        if specs[1] then
            return specs[1].id
        end
    end
    return nil
end

---@param specID integer|nil
---@return string
local function FormatSpecDisplayName(specID)
    if not specID then
        return L.COMMON_SPEC
    end
    local specName = Player.GetSpecializationName(specID)
    local classFile = Player.GetClassFileForSpecialization(specID)
    local className = classFile and Player.GetClassName(classFile) or nil
    if className and specName then
        return className .. " · " .. specName
    end
    return specName or tostring(specID)
end

---@param count integer|nil
---@return string
local function FormatCountSuffix(count)
    if type(count) ~= "number" or count < 1 then
        return ""
    end
    return string.format(" |cff%s(%d)|r", ColorToHex(Colors.Text.MUTED), count)
end

---@param a DropdownItem[]|nil
---@param b DropdownItem[]
---@return boolean
local function DropdownItemsEqual(a, b)
    if type(a) ~= "table" or #a ~= #b then
        return false
    end
    for index = 1, #a do
        local left = a[index]
        local right = b[index]
        if
            left.value ~= right.value
            or left.text ~= right.text
            or left.menuText ~= right.menuText
            or left.isHeader ~= right.isHeader
        then
            return false
        end
    end
    return true
end

---@param kind "raid"|"personal"
---@return DropdownItem[]
local function BuildEncounterDropdownItems(kind)
    local counts = TacticalNote:CountNotesByEncounter(kind)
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
        local countSuffix = FormatCountSuffix(counts[encounter.id])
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
                    .. countSuffix
            else
                triggerText = string.format("|cff%s%s · |r|cff%s%s|r", bodyHex, instanceName, primaryHex, bossName)
                menuText = string.format("|cff%s%s|r", headingHex, bossName) .. countSuffix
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
                menuText = encounter.name .. countSuffix,
            }
        end
    end
    return items
end

---@param encounterID integer
---@param kind "raid"|"personal"
---@return DropdownItem[]
local function BuildDifficultyDropdownItems(encounterID, kind)
    local counts = TacticalNote:CountNotesByDifficulty(encounterID, kind)
    local entries = {
        { value = TacticalNote.DIFF_MYTHIC, label = L.DIFFICULTY_MYTHIC },
        { value = TacticalNote.DIFF_HEROIC, label = L.DIFFICULTY_HEROIC },
        { value = TacticalNote.DIFF_NORMAL, label = L.DIFFICULTY_NORMAL },
        { value = TacticalNote.DIFF_ANY, label = L.DIFFICULTY_ANY },
    }
    local items = {}
    for _, entry in ipairs(entries) do
        items[#items + 1] = {
            value = entry.value,
            text = entry.label,
            menuText = entry.label .. FormatCountSuffix(counts[entry.value]),
        }
    end
    return items
end

---@param encounterID integer
---@param difficulty integer
---@return DropdownItem[]
local function BuildSpecDropdownItems(encounterID, difficulty)
    local counts = TacticalNote:CountPersonalNotesBySpec(encounterID, difficulty)
    local items = {}
    for _, cls in ipairs(Player.ListAllClasses()) do
        local specs = Player.ListSpecializationsForClass(cls.classFile)
        if #specs > 0 then
            local classColor = Unit.GetClassColor(cls.classFile)
            items[#items + 1] = {
                isHeader = true,
                text = cls.name,
                color = classColor,
            }
            for _, spec in ipairs(specs) do
                items[#items + 1] = {
                    value = spec.id,
                    text = spec.name,
                    menuText = spec.name .. FormatCountSuffix(counts[spec.id]),
                    color = classColor,
                    indent = Spacing.SMALL,
                }
            end
        end
    end
    return items
end

---@return TacticalNoteEntry[]
local function ListCurrentSlotNotes()
    if state.tab ~= TAB_RAID and state.tab ~= TAB_PERSONAL then
        return {}
    end
    return TacticalNote:ListNotesForSlot(state.encounterID, state.tab, state.difficulty, state.specID)
end

---@return TacticalNoteEntry|nil
local function GetCurrentSelectedNote()
    if state.tab ~= TAB_RAID and state.tab ~= TAB_PERSONAL then
        return nil
    end
    for _, entry in ipairs(ListCurrentSlotNotes()) do
        if entry.id == state.noteID then
            return entry
        end
    end
    return nil
end

---Selects the active note in the current slot, falling back to the first note in the slot or nil.
local function SelectDefaultNoteForCurrentSlot()
    local notes = ListCurrentSlotNotes()
    for _, entry in ipairs(notes) do
        if entry.enabled then
            state.noteID = entry.id
            return
        end
    end
    state.noteID = notes[1] and notes[1].id or nil
end

---@param entry TacticalNoteEntry|nil
local function LoadNoteIntoEditor(entry)
    state.noteID = entry and entry.id or nil
    TacticalNote:SetSelectedNoteID(state.noteID)
    local rawText = entry and entry.text or ""
    if ui.editor then
        ui.editor:LoadText(rawText, entry ~= nil, state.encounterID)
    end
    TacticalNote:UpdateStatusBar(TacticalNote.FormatSavedStatus(rawText), false)
end

local RefreshAll

local function HidePopups()
    state.pendingDeleteNoteID = nil
    if ui.deleteConfirmWindow then
        ui.deleteConfirmWindow:Hide()
    end
    if ui.nameDialog then
        ui.nameDialog:Close()
    end
    if ui.actionMenu then
        ui.actionMenu:Close()
    end
    if ui.encounterDropdown then
        ui.encounterDropdown:Close()
    end
    if ui.diffDropdown then
        ui.diffDropdown:Close()
    end
    if ui.specDropdown then
        ui.specDropdown:Close()
    end
    if ui.planDropdown then
        ui.planDropdown:Close()
    end
end

---@param targetID string
local function ExecuteDeleteNote(targetID)
    TacticalNote:DeleteNote(state.encounterID, targetID)
    if state.noteID == targetID then
        state.noteID = nil
        SelectDefaultNoteForCurrentSlot()
    end
    RefreshAll(true)
end

local function ConfirmPendingDelete()
    local targetID = state.pendingDeleteNoteID
    state.pendingDeleteNoteID = nil
    if ui.deleteConfirmWindow then
        ui.deleteConfirmWindow:Hide()
    end
    if targetID then
        ExecuteDeleteNote(targetID)
    end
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
        onClose = function()
            state.pendingDeleteNoteID = nil
            if ui.deleteConfirmWindow then
                ui.deleteConfirmWindow:Hide()
            end
        end,
        draggable = true,
        onClick = function() end,
    })
    ui.deleteConfirmWindow:SetFrameStrata("DIALOG")
    return ui.deleteConfirmWindow
end

local function PromptDeleteCurrentNote()
    if ui.editor then
        ui.editor:Flush()
    end
    local entry = GetCurrentSelectedNote()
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

local function EnsureNameDialog()
    if not ui.nameDialog then
        ui.nameDialog = NameDialog.Create()
    end
    return ui.nameDialog
end

local function PromptCreateNote()
    if state.tab ~= TAB_RAID and state.tab ~= TAB_PERSONAL then
        return
    end
    if ui.editor then
        ui.editor:FinalizeAndFlush()
    end
    local slotNotes = ListCurrentSlotNotes()
    local suggestedName = string.format(
        state.tab == TAB_RAID and L.TACTICAL_NOTE_NEW_RAID or L.TACTICAL_NOTE_NEW_PERSONAL,
        #slotNotes + 1
    )
    EnsureNameDialog():Open(L.TACTICAL_NOTE_DIALOG_NEW_TITLE, suggestedName, function(name)
        local hasActive = TacticalNote:GetActiveNoteForSlot(
            state.encounterID,
            state.tab,
            state.difficulty,
            state.specID
        ) ~= nil
        local created = TacticalNote:CreateNote(state.encounterID, {
            kind = state.tab,
            name = name,
            difficulty = state.difficulty,
            enabled = not hasActive,
            scopeType = state.tab == TAB_PERSONAL and TacticalNote.SCOPE_SPEC or TacticalNote.SCOPE_ALWAYS,
            scopeSpecID = state.tab == TAB_PERSONAL and state.specID or nil,
        })
        state.noteID = created.id
        RefreshAll(true)
    end)
end

local function PromptRenameCurrentNote()
    local entry = GetCurrentSelectedNote()
    if not entry then
        return
    end
    EnsureNameDialog():Open(L.TACTICAL_NOTE_DIALOG_RENAME_TITLE, entry.name, function(newName)
        TacticalNote:UpdateNote(state.encounterID, entry.id, { name = newName })
        RefreshAll(false)
    end)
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

---@param button Button
---@param isActive boolean
---@param hasEntry boolean
local function StyleActivateButton(button, isActive, hasEntry)
    button:SetEnabled(hasEntry)
    if not hasEntry then
        Widgets.ApplyBackdrop(button, Colors.Surface.RAISED, Colors.Border.DEFAULT)
        button:SetText(L.TACTICAL_NOTE_BTN_SET_ENABLED)
        local label = button:GetFontString()
        if label then
            label:SetTextColor(Widgets.UnpackColor(Colors.Text.MUTED))
        end
        return
    end
    if isActive then
        Widgets.ApplyBackdrop(button, ACTIVE_BUTTON_FILL, Colors.Status.SUCCESS)
        button:SetText(L.TACTICAL_NOTE_BTN_ENABLED)
        local label = button:GetFontString()
        if label then
            label:SetTextColor(Widgets.UnpackColor(Colors.Status.SUCCESS))
        end
    else
        Widgets.ApplyBackdrop(button, Colors.Surface.RAISED, Colors.Border.DEFAULT)
        button:SetText(L.TACTICAL_NOTE_BTN_SET_ENABLED)
        local label = button:GetFontString()
        if label then
            label:SetTextColor(Widgets.UnpackColor(Colors.Text.HEADING))
        end
    end
end

---@param button Button
---@param isTesting boolean
---@param hasEntry boolean
local function StyleTestButton(button, isTesting, hasEntry)
    if isTesting then
        button:SetEnabled(true)
        Widgets.ApplyBackdrop(button, TESTING_BUTTON_FILL, Colors.Status.WARNING)
        button:SetText(L.TACTICAL_NOTE_BTN_STOP_TEST)
        local label = button:GetFontString()
        if label then
            label:SetTextColor(Widgets.UnpackColor(Colors.Status.WARNING))
        end
        return
    end
    local canStart = hasEntry and not Runner.IsLiveActive()
    button:SetEnabled(canStart)
    Widgets.ApplyBackdrop(button, Colors.Surface.RAISED, Colors.Border.DEFAULT)
    button:SetText(L.TACTICAL_NOTE_BTN_TEST)
    local label = button:GetFontString()
    if label then
        label:SetTextColor(Widgets.UnpackColor(canStart and Colors.Text.HEADING or Colors.Text.MUTED))
    end
end

---@param selectedEntry TacticalNoteEntry|nil
---@return string|nil
local function ComputeNoticeText(selectedEntry)
    if state.tab ~= TAB_RAID and state.tab ~= TAB_PERSONAL then
        return nil
    end
    local envDiff = GetCurrentEnvironmentDifficulty()
    local diffMismatch = state.difficulty ~= TacticalNote.DIFF_ANY and state.difficulty ~= envDiff
    local playerSpecID = Player.GetSpecializationId()
    local specMismatch = state.tab == TAB_PERSONAL
        and state.specID ~= nil
        and playerSpecID ~= nil
        and state.specID ~= playerSpecID

    if diffMismatch or specMismatch then
        local parts = {}
        if diffMismatch then
            parts[#parts + 1] = TacticalNote.GetDifficultyLabel(state.difficulty)
        end
        if specMismatch then
            parts[#parts + 1] = FormatSpecDisplayName(state.specID)
        end
        return string.format(L.TACTICAL_NOTE_NOTICE_MISMATCH, table.concat(parts, " · "))
    end

    if selectedEntry and not selectedEntry.enabled then
        local active = TacticalNote:GetActiveNoteForSlot(
            state.encounterID,
            state.tab,
            state.difficulty,
            state.specID
        )
        if active then
            return string.format(L.TACTICAL_NOTE_NOTICE_STANDBY, active.name)
        end
        return L.TACTICAL_NOTE_NOTICE_STANDBY_NONE
    end

    return nil
end

local function RefreshMatchSummary()
    local ctx = Player.GetActivationContext()
    local envDiff = GetCurrentEnvironmentDifficulty()
    local resolved = TacticalNote:ResolveActiveNotes(state.encounterID, envDiff, ctx)
    local diffLabel = TacticalNote.GetDifficultyLabel(envDiff)
    local specLabel = Player.GetSpecializationName(ctx.specializationId)
        or Player.GetClassName(ctx.classFile)
        or L.COMMON_ALL
    local raidName = resolved.raid and resolved.raid.name or L.TACTICAL_NOTE_NONE
    local personalName = resolved.personal[1] and resolved.personal[1].name or L.TACTICAL_NOTE_NONE

    local summaryText = string.format(
        L.TACTICAL_NOTE_EFFECTIVE_SUMMARY,
        diffLabel,
        specLabel,
        raidName,
        personalName
    )
    state.lastMatchSummary = summaryText

    if ui.matchSummaryLabel then
        ui.matchSummaryLabel:SetText(summaryText)
        local hasAny = resolved.raid ~= nil or resolved.personal[1] ~= nil
        local color = hasAny and Colors.Text.ACCENT_MUTED_HOVER or Colors.Text.MUTED
        ui.matchSummaryLabel:SetTextColor(Widgets.UnpackColor(color))
    end
end

local function RefreshLocationRowLayout()
    local isPersonal = state.tab == TAB_PERSONAL
    ui.specDropdown:SetShown(isPersonal)
    ui.currentSpecButton:SetShown(isPersonal)

    ui.encounterDropdown:ClearAllPoints()
    ui.diffDropdown:ClearAllPoints()

    if isPersonal then
        ui.currentSpecButton:ClearAllPoints()
        ui.currentSpecButton:SetPoint("RIGHT", ui.locationRow, "RIGHT")
        ui.specDropdown:ClearAllPoints()
        ui.specDropdown:SetPoint("RIGHT", ui.currentSpecButton, "LEFT", -Spacing.TINY, 0)
        ui.diffDropdown:SetPoint("RIGHT", ui.specDropdown, "LEFT", -Spacing.SMALL, 0)
        ui.encounterDropdown:SetPoint("LEFT", ui.locationRow, "LEFT")
        ui.encounterDropdown:SetPoint("RIGHT", ui.diffDropdown, "LEFT", -Spacing.SMALL, 0)
    else
        ui.specDropdown:Close()
        ui.diffDropdown:SetPoint("RIGHT", ui.locationRow, "RIGHT")
        ui.encounterDropdown:SetPoint("LEFT", ui.locationRow, "LEFT")
        ui.encounterDropdown:SetPoint("RIGHT", ui.diffDropdown, "LEFT", -Spacing.SMALL, 0)
    end
end

local function RefreshPlanRowLayout()
    local isRaid = state.tab == TAB_RAID
    ui.syncButton:SetShown(isRaid)

    ui.activateButton:ClearAllPoints()
    if isRaid then
        ui.syncButton:ClearAllPoints()
        ui.syncButton:SetPoint("RIGHT", ui.planRow, "RIGHT")
        ui.activateButton:SetPoint("RIGHT", ui.syncButton, "LEFT", -Spacing.TINY, 0)
    else
        ui.activateButton:SetPoint("RIGHT", ui.planRow, "RIGHT")
    end

    ui.testButton:ClearAllPoints()
    ui.testButton:SetPoint("RIGHT", ui.activateButton, "LEFT", -Spacing.TINY, 0)

    ui.moreButton:ClearAllPoints()
    ui.moreButton:SetPoint("RIGHT", ui.testButton, "LEFT", -Spacing.TINY, 0)

    ui.newButton:ClearAllPoints()
    ui.newButton:SetPoint("RIGHT", ui.moreButton, "LEFT", -Spacing.TINY, 0)

    ui.planDropdown:ClearAllPoints()
    ui.planDropdown:SetPoint("LEFT", ui.planRow, "LEFT")
    ui.planDropdown:SetPoint("RIGHT", ui.newButton, "LEFT", -Spacing.SMALL, 0)
end

---@param severity TacticalNoteDiagnosticSeverity
---@return table
local function GetSeverityColor(severity)
    if severity == "error" then
        return Colors.Status.ERROR
    end
    return Colors.Status.WARNING
end

---@param selectedEntry TacticalNoteEntry|nil
---@param rawTextOverride string|nil
local function RefreshDiagnosticsBar(selectedEntry, rawTextOverride)
    if not ui.noticeBar or not ui.messageRows then
        return
    end

    local extraNotices = nil
    local noticeText = ComputeNoticeText(selectedEntry)
    if noticeText then
        extraNotices = {
            {
                severity = "info",
                code = "ENV_NOTICE",
                message = noticeText,
            },
        }
    end

    local report
    if selectedEntry then
        local text = rawTextOverride ~= nil and rawTextOverride or selectedEntry.text
        report = Diagnostics.Collect(text, {
            encounterID = state.encounterID,
            hasRoster = TacticalNote.HasRoster(),
            isPlayerInRoster = TacticalNote.IsRosterPlayerPresent,
            extraNotices = extraNotices,
        })
    else
        local items = extraNotices or {}
        report = {
            items = items,
            errorCount = 0,
            warningCount = 0,
            infoCount = #items,
        }
    end

    local items = report.items
    state.diagnostics = items
    local total = #items
    local prevHeight = state.messageBarHeight

    if total == 0 then
        state.messageBarHeight = 0
        for _, row in ipairs(ui.messageRows) do
            row.byteStart = nil
            row:Hide()
        end
        ui.noticeBar:Hide()
    else
        local bg = report.errorCount > 0 and ERROR_BG or NOTICE_BG
        local border = report.errorCount > 0 and ERROR_BORDER or NOTICE_BORDER
        Widgets.ApplyBackdrop(ui.noticeBar, bg, border)

        local visibleItems = math.min(total, CFG.MAX_VISIBLE_MESSAGES)
        local overflow = total - visibleItems
        local renderedRows = overflow > 0 and (visibleItems + 1) or visibleItems

        for slot = 1, CFG.MAX_VISIBLE_MESSAGES + 1 do
            local row = ui.messageRows[slot]
            if slot <= visibleItems then
                local item = items[slot]
                row.byteStart = item.byteStart
                row.label:SetText("● " .. item.message)
                row.label:SetTextColor(Widgets.UnpackColor(GetSeverityColor(item.severity)))
                row:Show()
            elseif overflow > 0 and slot == visibleItems + 1 then
                row.byteStart = nil
                row.label:SetText(string.format(L.TACTICAL_NOTE_DIAG_MORE, overflow))
                row.label:SetTextColor(Widgets.UnpackColor(Colors.Text.MUTED))
                row:Show()
            else
                row.byteStart = nil
                row:Hide()
            end
        end

        state.messageBarHeight = renderedRows * CFG.MESSAGE_ROW_HEIGHT + CFG.MESSAGE_PAD_Y * 2
        ui.noticeBar:Show()
    end

    if state.messageBarHeight ~= prevHeight and ui.refreshLayoutHeights then
        ui.refreshLayoutHeights()
    end
end

local function PopulateDiagnosticsTooltip(tooltip)
    local items = state.diagnostics
    if type(items) ~= "table" or #items == 0 then
        return
    end
    local limit = math.min(#items, CFG.MAX_TOOLTIP_MESSAGES)
    for index = 1, limit do
        local item = items[index]
        local color = GetSeverityColor(item.severity)
        tooltip:AddLine("● " .. item.message, color.r, color.g, color.b, true)
    end
    if #items > limit then
        local muted = Colors.Text.MUTED
        tooltip:AddLine(string.format(L.TACTICAL_NOTE_DIAG_MORE, #items - limit), muted.r, muted.g, muted.b, true)
    end
end

---@param index integer
---@return Button
local function EnsurePhasePill(index)
    local pill = ui.phasePills[index]
    if pill then
        return pill
    end
    pill = CreateFrame("Button", nil, ui.phaseBar, "BackdropTemplate")
    pill:SetHeight(CFG.PHASE_PILL_HEIGHT)
    pill:EnableMouse(true)
    local label = Widgets.CreateLabel(pill, Fonts.SMALL_MUTED, "")
    label:SetJustifyH("CENTER")
    label:SetPoint("CENTER", pill, "CENTER", 0, 0)
    pill.label = label
    pill:SetScript("OnClick", function(self)
        if not self.phaseInfo then
            return
        end
        local testState = Runner.GetTestState()
        if testState.active and testState.encounterID == state.encounterID then
            Runner.EnterTestPhase(self.phaseInfo.id)
        end
    end)
    Widgets.AttachTooltip(pill, "ANCHOR_TOP", function(tooltip)
        local info = pill.phaseInfo
        if not info then
            return
        end
        local rgb = pill.phaseRgb or Colors.Text.HEADING
        local header = info.label or info.id
        tooltip:SetText(header, rgb.r, rgb.g, rgb.b)
        if type(info.description) == "string" and info.description ~= "" then
            local body = Colors.Text.BODY
            tooltip:AddLine(info.description, body.r, body.g, body.b, true)
        end
    end)
    ui.phasePills[index] = pill
    return pill
end

local function RefreshPhaseReferenceBar()
    if not ui.phaseBar or not ui.phasePills then
        return
    end
    local prevHeight = state.phaseBarHeight
    local phaseInfos = EncounterPhases.GetPhaseInfos(state.encounterID)
    if not phaseInfos or #phaseInfos == 0 then
        state.phaseBarHeight = 0
        for _, pill in ipairs(ui.phasePills) do
            pill.phaseInfo = nil
            pill:Hide()
        end
        ui.phaseBar:Hide()
    else
        local testState = Runner.GetTestState()
        local isTestingEncounter = testState.active and testState.encounterID == state.encounterID
        ui.phaseTitleLabel:SetText(
            isTestingEncounter and L.TACTICAL_NOTE_PHASES_TEST_LABEL or L.TACTICAL_NOTE_PHASES_LABEL
        )
        ui.phaseTitleLabel:SetTextColor(
            Widgets.UnpackColor(isTestingEncounter and Colors.Status.WARNING or Colors.Text.MUTED)
        )

        local anchor = ui.phaseTitleLabel
        for index, info in ipairs(phaseInfos) do
            local pill = EnsurePhasePill(index)
            local rgb = Syntax.GetPhaseRgb(info.id) or Colors.Text.HEADING
            local isCurrentTestPhase = isTestingEncounter and testState.currentPhase == info.id
            pill.phaseInfo = info
            pill.phaseRgb = rgb
            pill.label:SetText(isCurrentTestPhase and ("● " .. info.id) or info.id)
            pill.label:SetTextColor(rgb.r, rgb.g, rgb.b)
            Widgets.ApplyBackdrop(
                pill,
                Theme.Mix(Colors.Surface.WELL, rgb, isCurrentTestPhase and 0.36 or 0.16),
                Theme.WithAlpha(rgb, isCurrentTestPhase and 1.0 or 0.55)
            )
            local width = math.max(math.ceil(pill.label:GetStringWidth()) + CFG.PHASE_PILL_PAD_X * 2, 26)
            pill:SetWidth(width)
            pill:ClearAllPoints()
            local gap = index == 1 and Spacing.SMALL or Spacing.TINY
            pill:SetPoint("LEFT", anchor, "RIGHT", gap, 0)
            pill:Show()
            anchor = pill
        end
        for index = #phaseInfos + 1, #ui.phasePills do
            ui.phasePills[index].phaseInfo = nil
            ui.phasePills[index]:Hide()
        end
        state.phaseBarHeight = CFG.PHASE_BAR_HEIGHT
        ui.phaseBar:Show()
    end

    if state.phaseBarHeight ~= prevHeight and ui.refreshLayoutHeights then
        ui.refreshLayoutHeights()
    end
end

---@return boolean
local function CanSyncCurrentRaidNote()
    if state.tab ~= TAB_RAID or not Group.IsPlayerRaidLeader() then
        return false
    end
    return TacticalNote:GetActiveNoteForSlot(state.encounterID, TAB_RAID, state.difficulty) ~= nil
end

local function RefreshSyncButtonState()
    if not ui.syncButton or state.tab ~= TAB_RAID then
        return
    end
    if TacticalNote:IsEnabled() then
        ui.syncButton:SetEnabled(true)
    end
end

local function RefreshEditorHeaderAndNotice()
    RefreshLocationRowLayout()
    RefreshPlanRowLayout()
    RefreshPhaseReferenceBar()

    local encounterItems = BuildEncounterDropdownItems(state.tab)
    if not DropdownItemsEqual(ui.encounterItems, encounterItems) then
        ui.encounterItems = encounterItems
        ui.encounterDropdown:SetItems(encounterItems)
    end
    ui.encounterDropdown:SetSelected(state.encounterID)

    local diffItems = BuildDifficultyDropdownItems(state.encounterID, state.tab)
    if not DropdownItemsEqual(ui.diffItems, diffItems) then
        ui.diffItems = diffItems
        ui.diffDropdown:SetItems(diffItems)
    end
    ui.diffDropdown:SetSelected(state.difficulty)

    if state.tab == TAB_PERSONAL then
        local specItems = BuildSpecDropdownItems(state.encounterID, state.difficulty)
        if not DropdownItemsEqual(ui.specItems, specItems) then
            ui.specItems = specItems
            ui.specDropdown:SetItems(specItems)
        end
        if not state.specID then
            state.specID = GetFallbackSpecID()
        end
        if state.specID then
            ui.specDropdown:SetSelected(state.specID)
        end
    end

    local slotNotes = ListCurrentSlotNotes()
    local selectedEntry = nil
    for _, entry in ipairs(slotNotes) do
        if entry.id == state.noteID then
            selectedEntry = entry
            break
        end
    end
    if not selectedEntry then
        SelectDefaultNoteForCurrentSlot()
        selectedEntry = GetCurrentSelectedNote()
    end

    local successHex = ColorToHex(Colors.Status.SUCCESS)
    local items = {}
    for _, entry in ipairs(slotNotes) do
        if entry.enabled then
            items[#items + 1] = {
                value = entry.id,
                text = "|cff" .. successHex .. "●|r " .. entry.name,
                menuText = string.format(
                    "|cff%s●|r %s  |cff%s(%s)|r",
                    successHex,
                    entry.name,
                    successHex,
                    L.TACTICAL_NOTE_STATUS_ENABLED_TAG
                ),
            }
        else
            items[#items + 1] = {
                value = entry.id,
                text = entry.name,
                menuText = "   " .. entry.name,
            }
        end
    end

    if #items == 0 then
        items[1] = {
            value = "__empty__",
            text = L.TACTICAL_NOTE_EMPTY_SLOT,
            color = Colors.Text.HINT,
        }
        ui.planDropdown:SetItems(items)
        ui.planDropdown:SetSelected("__empty__")
        ui.planDropdown:SetEnabled(false)
    else
        ui.planDropdown:SetItems(items)
        ui.planDropdown:SetSelected(state.noteID)
        ui.planDropdown:SetEnabled(true)
    end

    ui.moreButton:SetEnabled(selectedEntry ~= nil)
    StyleTestButton(ui.testButton, Runner.IsTestActive(), selectedEntry ~= nil)
    StyleActivateButton(ui.activateButton, selectedEntry ~= nil and selectedEntry.enabled == true, selectedEntry ~= nil)

    RefreshSyncButtonState()

    RefreshDiagnosticsBar(selectedEntry)
end

local function AutoLocateOnOpen()
    state.difficulty = GetCurrentEnvironmentDifficulty()
    state.specID = Player.GetSpecializationId() or GetFallbackSpecID()
    if state.tab == TAB_RAID or state.tab == TAB_PERSONAL then
        SelectDefaultNoteForCurrentSlot()
    end
end

---@param reloadEditor boolean
RefreshAll = function(reloadEditor)
    if ui.topTabs then
        ui.topTabs:SetSelected(state.tab)
    end
    local isSettings = state.tab == TAB_SETTINGS
    local isHelp = state.tab == TAB_HELP
    local isEditor = not isSettings and not isHelp
    if ui.editorView then
        ui.editorView:SetShown(isEditor)
    end
    if ui.settingsView then
        ui.settingsView:SetShown(isSettings)
    end
    if ui.helpView then
        ui.helpView:SetShown(isHelp)
    end

    if isSettings then
        if ui.settingsTab then
            ui.settingsTab:Refresh()
        end
    elseif isEditor then
        RefreshEditorHeaderAndNotice()
        RefreshMatchSummary()
        if reloadEditor then
            LoadNoteIntoEditor(GetCurrentSelectedNote())
        end
    end

    if ui.refreshLayoutHeights then
        ui.refreshLayoutHeights()
    end
    if ui.container and ui.container.RefreshContentInteractive then
        ui.container:RefreshContentInteractive()
    end
end

---@param container Frame
---@return number
local function Build(container)
    ui.container = container
    state.encounterID = TacticalNote:GetSelectedEncounterID()
    state.tab = TacticalNote:GetSelectedKind()
    AutoLocateOnOpen()

    local outerStack = Layout.Stack(container, {
        paddingX = Spacing.SMALL,
        paddingY = Spacing.SMALL,
        spacing = Spacing.SMALL,
    })

    -- Bind the 4 header underline tabs (Raid / Personal / General Settings / Help).
    ui.topTabs = container.tabBar
    if ui.topTabs then
        ui.topTabs:SetOnSelect(function(nextTab)
            if nextTab == state.tab then
                return
            end
            if ui.editor and (state.tab == TAB_RAID or state.tab == TAB_PERSONAL) then
                ui.editor:FinalizeAndFlush()
            end
            HidePopups()
            state.tab = nextTab
            if nextTab == TAB_RAID or nextTab == TAB_PERSONAL then
                TacticalNote:SetSelectedKind(nextTab)
                SelectDefaultNoteForCurrentSlot()
            end
            RefreshAll(true)
        end)
    end

    -- Content host for mutually exclusive views (Editor vs General Settings).
    local viewHost = CreateFrame("Frame", nil, container)
    outerStack:Add(viewHost, CFG.MIN_EDITOR_HEIGHT)

    -- View 1: Raid / Personal editor view.
    ui.editorView = CreateFrame("Frame", nil, viewHost)
    ui.editorView:SetAllPoints(viewHost)

    local editorStack = Layout.Stack(ui.editorView, {
        paddingX = 0,
        paddingY = 0,
        spacing = Spacing.SMALL,
    })

    -- Row 1 (Location bar): Boss + Difficulty [+ Spec + Current].
    ui.locationRow = editorStack:AddRow(Sizes.CONTROL_ROW_HEIGHT)

    ui.currentSpecButton = Widgets.CreateButton(ui.locationRow, L.TACTICAL_NOTE_BTN_CURRENT, function()
        local currentSpec = Player.GetSpecializationId()
        if not currentSpec or currentSpec == state.specID then
            return
        end
        if ui.editor then
            ui.editor:FinalizeAndFlush()
        end
        state.specID = currentSpec
        SelectDefaultNoteForCurrentSlot()
        RefreshAll(true)
    end, "secondary")
    ui.currentSpecButton:SetWidth(math.max(ui.currentSpecButton:GetTextWidth() + 14, 44))
    Widgets.AttachTooltip(ui.currentSpecButton, "ANCHOR_TOP", function(tooltip)
        tooltip:SetText(L.TACTICAL_NOTE_BTN_CURRENT_TOOLTIP)
    end)

    ui.specItems = BuildSpecDropdownItems(state.encounterID, state.difficulty)
    ui.specDropdown = Dropdown.Create(ui.locationRow, ui.specItems, function(nextSpecID)
        if nextSpecID == state.specID then
            return
        end
        if ui.editor then
            ui.editor:FinalizeAndFlush()
        end
        state.specID = nextSpecID
        SelectDefaultNoteForCurrentSlot()
        RefreshAll(true)
    end)
    ui.specDropdown:SetAutoWidth(false)
    ui.specDropdown:SetWidth(CFG.SPEC_DROPDOWN_WIDTH)
    ui.specDropdown:SetJustifyH("LEFT")
    ui.specDropdown:SetMaxVisibleRows(14)

    ui.diffItems = BuildDifficultyDropdownItems(state.encounterID, state.tab)
    ui.diffDropdown = Dropdown.Create(ui.locationRow, ui.diffItems, function(nextDiff)
        if nextDiff == state.difficulty then
            return
        end
        if ui.editor then
            ui.editor:FinalizeAndFlush()
        end
        state.difficulty = nextDiff
        SelectDefaultNoteForCurrentSlot()
        RefreshAll(true)
    end)
    ui.diffDropdown:SetAutoWidth(false)
    ui.diffDropdown:SetWidth(CFG.DIFF_DROPDOWN_WIDTH)
    ui.diffDropdown:SetJustifyH("CENTER")

    ui.encounterItems = BuildEncounterDropdownItems(state.tab)
    ui.encounterDropdown = Dropdown.Create(ui.locationRow, ui.encounterItems, function(nextEncounterID)
        if nextEncounterID == state.encounterID then
            return
        end
        if ui.editor then
            ui.editor:FinalizeAndFlush()
        end
        state.encounterID = nextEncounterID
        TacticalNote:SetSelectedEncounterID(nextEncounterID)
        SelectDefaultNoteForCurrentSlot()
        RefreshAll(true)
    end)
    ui.encounterDropdown:SetAutoWidth(false)
    ui.encounterDropdown:SetJustifyH("LEFT")
    ui.encounterDropdown:SetMaxVisibleRows(14)
    Widgets.AttachTooltip(ui.encounterDropdown, "ANCHOR_TOP", function(tooltip)
        tooltip:SetText(L.TACTICAL_NOTE_ENCOUNTER)
    end)

    -- Row 2 (Plan management bar): Plan dropdown + [+] + [...] + [Active / Set Active] + [Sync Raid].
    ui.planRow = editorStack:AddRow(Sizes.CONTROL_ROW_HEIGHT)

    ui.syncButton = Widgets.CreateButton(ui.planRow, L.TACTICAL_NOTE_BTN_SYNC_RAID, function()
        if ui.editor then
            ui.editor:Flush()
        end
        local ok, msg = TacticalNote:SyncActiveRaidNote(state.encounterID, state.difficulty)
        if msg then
            if ok then
                TacticalNote:UpdateStatusBar(msg, false)
            else
                Util.Print(msg)
            end
        end
    end, "secondary")
    local rawSyncSetEnabled = ui.syncButton.SetEnabled
    function ui.syncButton:SetEnabled(enabled)
        rawSyncSetEnabled(self, enabled == true and CanSyncCurrentRaidNote())
    end
    if ui.syncButton.SetMotionScriptsWhileDisabled then
        ui.syncButton:SetMotionScriptsWhileDisabled(true)
    end
    Widgets.AttachTooltip(ui.syncButton, "ANCHOR_TOP", function(tooltip)
        if not Group.IsPlayerRaidLeader() then
            tooltip:SetText(L.TACTICAL_NOTE_SYNC_LEADER_ONLY)
        end
    end)

    ui.activateButton = Widgets.CreateFlatButton(ui.planRow, "secondary", function()
        local entry = GetCurrentSelectedNote()
        if not entry then
            return
        end
        TacticalNote:UpdateNote(state.encounterID, entry.id, { enabled = not entry.enabled })
        RefreshAll(false)
    end)
    ui.activateButton:SetText(L.TACTICAL_NOTE_BTN_ENABLED)
    local activeWidth = ui.activateButton:GetTextWidth()
    ui.activateButton:SetText(L.TACTICAL_NOTE_BTN_SET_ENABLED)
    local standbyWidth = ui.activateButton:GetTextWidth()
    ui.activateButton:SetSize(
        math.max(activeWidth, standbyWidth) + Sizes.BUTTON_TEXT_PADDING,
        Sizes.CONTROL_HEIGHT
    )
    Widgets.AttachTooltip(ui.activateButton, "ANCHOR_TOP", function(tooltip)
        local entry = GetCurrentSelectedNote()
        if not entry then
            return
        end
        tooltip:SetText(
            entry.enabled and L.TACTICAL_NOTE_BTN_ENABLED_TOOLTIP or L.TACTICAL_NOTE_BTN_SET_ENABLED_TOOLTIP
        )
    end)

    ui.testButton = Widgets.CreateFlatButton(ui.planRow, "secondary", function()
        if Runner.IsTestActive() then
            Runner.StopTest()
            return
        end
        if ui.editor then
            ui.editor:Flush()
        end
        local entry = GetCurrentSelectedNote()
        if not entry then
            return
        end
        Runner.StartTest({
            encounterID = state.encounterID,
            noteID = entry.id,
            kind = entry.kind,
            text = entry.text,
        })
    end)
    ui.testButton:SetText(L.TACTICAL_NOTE_BTN_TEST)
    local testStartWidth = ui.testButton:GetTextWidth()
    ui.testButton:SetText(L.TACTICAL_NOTE_BTN_STOP_TEST)
    local testStopWidth = ui.testButton:GetTextWidth()
    ui.testButton:SetSize(
        math.max(testStartWidth, testStopWidth) + Sizes.BUTTON_TEXT_PADDING,
        Sizes.CONTROL_HEIGHT
    )
    Widgets.AttachTooltip(ui.testButton, "ANCHOR_TOP", function(tooltip)
        if not Runner.IsTestActive() then
            tooltip:SetText(L.TACTICAL_NOTE_BTN_TEST_TOOLTIP)
        end
    end)

    ui.actionMenu = ActionMenu.Create()
    ui.moreButton = Widgets.CreateButton(ui.planRow, "...", function(btn)
        local entry = GetCurrentSelectedNote()
        if not entry then
            return
        end
        ui.actionMenu:Toggle(btn, {
            { text = L.TACTICAL_NOTE_ACTION_RENAME, onClick = PromptRenameCurrentNote },
            { text = L.COMMON_DELETE, danger = true, onClick = PromptDeleteCurrentNote },
        })
    end, "secondary")
    ui.moreButton:SetWidth(CFG.MORE_BUTTON_WIDTH)
    Widgets.AttachTooltip(ui.moreButton, "ANCHOR_TOP", function(tooltip)
        tooltip:SetText(L.TACTICAL_NOTE_BTN_MORE_TOOLTIP)
    end)

    ui.newButton = Widgets.CreateButton(ui.planRow, "+", PromptCreateNote, "accent")
    ui.newButton:SetWidth(CFG.ICON_BUTTON_WIDTH)
    Widgets.AttachTooltip(ui.newButton, "ANCHOR_TOP", function(tooltip)
        tooltip:SetText(L.TACTICAL_NOTE_BTN_NEW_TOOLTIP)
    end)

    ui.planDropdown = Dropdown.Create(ui.planRow, {}, function(nextNoteID)
        if nextNoteID == "__empty__" or nextNoteID == state.noteID then
            return
        end
        if ui.editor then
            ui.editor:FinalizeAndFlush()
        end
        state.noteID = nextNoteID
        RefreshAll(true)
    end)
    ui.planDropdown:SetAutoWidth(false)
    ui.planDropdown:SetJustifyH("LEFT")

    -- Compact encounter phase reference strip (hidden with 0 height when encounter has no registered phase rules).
    ui.phaseSlot = CreateFrame("Frame", nil, ui.editorView)
    editorStack:Add(ui.phaseSlot, 0, 0)
    ui.phaseBar = CreateFrame("Frame", nil, ui.phaseSlot)
    ui.phaseBar:SetAllPoints(ui.phaseSlot)
    ui.phaseTitleLabel = Widgets.CreateLabel(ui.phaseBar, Fonts.SMALL_MUTED, L.TACTICAL_NOTE_PHASES_LABEL)
    ui.phaseTitleLabel:SetPoint("LEFT", ui.phaseBar, "LEFT", 0, 0)
    ui.phasePills = {}
    ui.phaseBar:Hide()

    -- Unified stacked message bar (errors, warnings, and activation notices; 0 height when hidden).
    ui.noticeSlot = CreateFrame("Frame", nil, ui.editorView)
    editorStack:Add(ui.noticeSlot, 0, 0)
    ui.noticeBar = Widgets.CreateSurface(ui.noticeSlot, NOTICE_BG, NOTICE_BORDER)
    ui.noticeBar:SetAllPoints(ui.noticeSlot)
    ui.noticeBar:EnableMouse(true)
    Widgets.AttachTooltip(ui.noticeBar, "ANCHOR_TOP", PopulateDiagnosticsTooltip)
    ui.noticeBar:Hide()

    ui.messageRows = {}
    for slot = 1, CFG.MAX_VISIBLE_MESSAGES + 1 do
        local row = CreateFrame("Button", nil, ui.noticeBar)
        row:SetHeight(CFG.MESSAGE_ROW_HEIGHT)
        row:SetPoint(
            "TOPLEFT",
            ui.noticeBar,
            "TOPLEFT",
            Spacing.SMALL,
            -(CFG.MESSAGE_PAD_Y + (slot - 1) * CFG.MESSAGE_ROW_HEIGHT)
        )
        row:SetPoint(
            "TOPRIGHT",
            ui.noticeBar,
            "TOPRIGHT",
            -Spacing.SMALL,
            -(CFG.MESSAGE_PAD_Y + (slot - 1) * CFG.MESSAGE_ROW_HEIGHT)
        )
        local label = Widgets.CreateLabel(row, Fonts.SMALL_MUTED, "")
        label:SetJustifyH("LEFT")
        label:SetWordWrap(false)
        label:SetAllPoints(row)
        row.label = label
        row:SetScript("OnClick", function(self)
            if self.byteStart ~= nil and ui.editor then
                ui.editor:JumpToByte(self.byteStart)
            end
        end)
        Widgets.AttachTooltip(row, "ANCHOR_TOP", PopulateDiagnosticsTooltip)
        row:Hide()
        ui.messageRows[slot] = row
    end

    -- Main full-width syntax-highlighted editor (unchanged core behavior).
    ui.editorSurface = Widgets.CreateSurface(ui.editorView, Colors.Surface.WELL, Colors.Border.DEFAULT)
    editorStack:Add(ui.editorSurface, CFG.MIN_EDITOR_HEIGHT)
    ui.editor = Editor.Create(ui.editorSurface, {
        debounceSeconds = TacticalNote.DEBOUNCE_SECONDS,
        onDirty = function()
            TacticalNote:UpdateStatusBar(L.TACTICAL_NOTE_STATUS_UNSAVED, false)
        end,
        onCommit = function(rawText)
            if state.noteID then
                TacticalNote:UpdateStatusBar(TacticalNote.FormatSavedStatus(rawText), false)
                TacticalNote:SaveNoteText(state.encounterID, state.noteID, rawText)
                RefreshDiagnosticsBar(GetCurrentSelectedNote(), rawText)
            end
        end,
    })

    -- Bottom status bar: save status (left) + current effective notes summary (right).
    local statusBar = Widgets.CreateSurface(ui.editorView, Colors.Surface.CARD, Colors.Border.HAIRLINE)
    editorStack:Add(statusBar, CFG.STATUS_BAR_HEIGHT)

    statusBar:EnableMouse(true)
    Widgets.AttachTooltip(statusBar, "ANCHOR_TOP", function(tooltip)
        if state.lastMatchSummary ~= "" then
            tooltip:SetText(state.lastMatchSummary)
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

    -- View 2: General Settings view.
    ui.settingsView = CreateFrame("Frame", nil, viewHost)
    ui.settingsView:SetAllPoints(viewHost)
    ui.settingsView:Hide()
    ui.settingsTab = SettingsTab.Build(ui.settingsView)

    -- View 3: Help view.
    ui.helpView = CreateFrame("Frame", nil, viewHost)
    ui.helpView:SetAllPoints(viewHost)
    ui.helpView:Hide()

    local pageScroll = FindPageScrollFrame(container)

    local function SyncViewportHeight()
        if state.tab == TAB_SETTINGS then
            local settingsHeight = ui.settingsTab and ui.settingsTab:GetHeight() or 0
            outerStack:SetEntryHeight(viewHost, settingsHeight)
        elseif state.tab == TAB_HELP then
            local helpHeight = ui.helpTab and ui.helpTab:GetHeight() or 0
            outerStack:SetEntryHeight(viewHost, helpHeight)
        else
            local phaseHeight = ui.phaseBar:IsShown() and state.phaseBarHeight or 0
            editorStack:SetEntryHeight(ui.phaseSlot, phaseHeight)

            local noticeHeight = ui.noticeBar:IsShown() and state.messageBarHeight or 0
            editorStack:SetEntryHeight(ui.noticeSlot, noticeHeight)

            local viewHeight = pageScroll and (pageScroll:GetHeight() or 0) or 0
            if viewHeight > 0 then
                local currentViewHeight = viewHost:GetHeight() or 0
                local outerOverhead = outerStack:GetHeight() - currentViewHeight
                local currentEditorHeight = ui.editorSurface:GetHeight() or CFG.MIN_EDITOR_HEIGHT
                local innerOverhead = editorStack:GetHeight() - currentEditorHeight
                local targetEditorHeight =
                    math.max(math.floor(viewHeight - outerOverhead - innerOverhead), CFG.MIN_EDITOR_HEIGHT)
                editorStack:SetEntryHeight(ui.editorSurface, targetEditorHeight)
            end
            outerStack:SetEntryHeight(viewHost, editorStack:GetHeight())
        end

        if container.SetContentHeight then
            container:SetContentHeight(outerStack:GetHeight())
        end
        if (state.tab == TAB_RAID or state.tab == TAB_PERSONAL) and ui.editor then
            ui.editor:SyncGeometry()
        end
    end

    ui.helpTab = HelpTab.Build(ui.helpView, function()
        if state.tab == TAB_HELP then
            SyncViewportHeight()
        end
    end)

    ui.refreshLayoutHeights = SyncViewportHeight

    if pageScroll then
        pageScroll:HookScript("OnSizeChanged", SyncViewportHeight)
    end

    container:HookScript("OnShow", function()
        AutoLocateOnOpen()
        RefreshAll(true)
        if (state.tab == TAB_RAID or state.tab == TAB_PERSONAL) and ui.editor then
            ui.editor:OnShow()
        end
    end)

    container:HookScript("OnHide", function()
        if ui.editor then
            ui.editor:OnHide()
        end
        HidePopups()
    end)

    RefreshAll(true)
    SyncViewportHeight()
    return outerStack:GetHeight()
end

function TacticalNote:OnEnable()
    Syntax.SetPlayerColorResolver(TacticalNote.ResolveRosterPlayerColor)
    self:EnableContextTracking()
    Runner.Enable()
    if not ui.previewWindow then
        ui.previewWindow = PreviewWindow.Create({
            layoutId = "TacticalNote:preview",
            layoutLabel = L.TACTICAL_NOTE_PREVIEW_LAYOUT_LABEL,
            maxLines = self:GetPreviewMaxLines(),
            appearance = self:GetPreviewAppearance(),
            isEnabled = function()
                return self:IsEnabled() and self:IsPreviewEnabled()
            end,
            getPosition = function()
                return self:GetPreviewPosition()
            end,
            setPosition = function(position)
                self:SetPreviewPosition(position)
            end,
            getDefaultPosition = function()
                return self:GetDefaultPreviewPosition()
            end,
            onEditModeChanged = function(editing)
                if not editing then
                    PreviewController.Sync()
                end
            end,
            onStopTest = Runner.StopTest,
        })
        ui.previewWindow:Ensure()
    end
    PreviewController.SetWindow(ui.previewWindow)
    PreviewController.Enable()
    Sync.Enable()
    self:OnSyncedNoteApplied(function(entry)
        if not ui.container or not ui.container:IsVisible() then
            return
        end
        if
            state.tab == TAB_RAID
            and state.encounterID == entry.encounterID
            and state.difficulty == entry.difficulty
        then
            state.noteID = entry.id
            RefreshAll(true)
        else
            RefreshAll(false)
        end
    end)
    Runner.OnTestStateChanged(function(testState)
        if ui.testButton then
            StyleTestButton(ui.testButton, testState.active, GetCurrentSelectedNote() ~= nil)
        end
        RefreshPhaseReferenceBar()
        if testState.active then
            TacticalNote:UpdateStatusBar(L.TACTICAL_NOTE_STATUS_TESTING, false)
        else
            local entry = GetCurrentSelectedNote()
            TacticalNote:UpdateStatusBar(TacticalNote.FormatSavedStatus(entry and entry.text or ""), false)
        end
    end)
    Group.OnChanged(function()
        if ui.container and ui.container:IsVisible() and state.tab == TAB_RAID then
            RefreshSyncButtonState()
        end
    end)
    Group.OnRosterChanged(function()
        TacticalNote.InvalidateRosterColorCache()
        Syntax.ClearCache()
        if ui.editor then
            ui.editor:OnRosterChanged()
        end
        if ui.container and ui.container:IsVisible() and (state.tab == TAB_RAID or state.tab == TAB_PERSONAL) then
            RefreshDiagnosticsBar(GetCurrentSelectedNote())
        end
    end)
    local function RefreshIfVisible()
        if ui.container and ui.container:IsVisible() then
            RefreshAll(false)
        end
    end
    Player.OnChanged(RefreshIfVisible)
    Instance.OnDifficultyChanged(RefreshIfVisible)
    ns.MainPanel:RegisterSection({
        title = L.TACTICAL_NOTE_TITLE,
        group = ns.PanelGroups.COMBAT,
        enabled = self:IsEnabled(),
        onEnabledChanged = function(enabled)
            self:SetEnabled(enabled)
        end,
        tabs = {
            { value = TAB_RAID, text = L.TACTICAL_NOTE_TAB_RAID },
            { value = TAB_PERSONAL, text = L.TACTICAL_NOTE_TAB_PERSONAL },
            { value = TAB_SETTINGS, text = L.TACTICAL_NOTE_TAB_SETTINGS },
            { value = TAB_HELP, text = L.TACTICAL_NOTE_TAB_HELP },
        },
        initialTab = self:GetSelectedKind(),
        build = Build,
    })
end
