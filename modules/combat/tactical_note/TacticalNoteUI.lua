-- Tactical Note settings UI: encounter selector, mode toggles, syntax-highlighted editor, and status bar.
local _, ns = ...
local L = ns.L
local Assets = ns.Assets
local Theme = ns.Theme
local Group = ns.Api.Group
local Timer = ns.Api.Timer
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
local Autocomplete = Internals.Autocomplete
local AutocompletePopup = Internals.AutocompletePopup

local MIN_EDITOR_HEIGHT = 240
local STATUS_BAR_HEIGHT = 24
local EDITOR_INSET = Spacing.SMALL
local TEXT_INSET = Spacing.SMALL
local SCROLL_GUTTER = Sizes.SCROLL_BAR_WIDTH + Spacing.SMALL
local WHEEL_STEP = 24
local LEAD_TIME_DIGITS = 4
local HIGHLIGHT_DEBOUNCE_SECONDS = 0.18

---@type integer
local currentEncounterID = TacticalNote.DEFAULT_ENCOUNTER_ID
---@type boolean
local hasPendingChanges = false
---@type boolean
local suppressTextChanged = false
---@type boolean
local isRenderingHighlight = false
---@type boolean
local suppressCursorScroll = false
---@type string|nil
local renderingRawText = nil
---@type table|nil
local debounceTimer = nil

---@type boolean
local highlightPending = false
---@type number
local highlightElapsed = 0
---@type number
local highlightDelay = HIGHLIGHT_DEBOUNCE_SECONDS
---@type integer|nil
local activeEditLine = nil
---@type integer|nil
local pendingNormalizeLine = nil
---@type integer|nil
local mouseDragStartCaret = nil
---@type boolean
local mouseDragMoved = false

---@type EditBox|nil
local editorBox = nil
---@type fun(box: EditBox): string
local nativeGetText = nil
---@type fun(box: EditBox, text: string)
local nativeSetText = nil
---@type fun(box: EditBox, text: string)
local nativeInsert = nil
---@type fun(box: EditBox): integer
local nativeGetCursor = nil
---@type fun(box: EditBox, pos: integer)
local nativeSetCursor = nil
---@type fun(box: EditBox, first?: integer, last?: integer)
local nativeHighlight = nil

---@type ScrollFrame|nil
local editorScroll = nil
---@type FontString|nil
local measureText = nil
---@type Button|nil
local clearButton = nil
---@type FontString|nil
local statusLabel = nil
---@type WarningWindow|nil
local clearConfirmWindow = nil
---@type integer|nil
local pendingClearEncounterID = nil

---@type TacticalNoteAutocompletePopup|nil
local autocompletePopup = nil
---@type TacticalNoteAutocompleteContext|nil
local autocompleteContext = nil
---@type string|nil
local dismissedTokenKey = nil
---@type integer|nil
local pendingArrowCaret = nil
---@type number
local lastCursorX = 0
---@type number
local lastCursorY = 0
---@type number
local lastCursorHeight = 16
---@type table|nil
local focusLostTimer = nil

local function CancelDebounceTimer()
    if debounceTimer then
        debounceTimer:Cancel()
        debounceTimer = nil
    end
end

local function CancelFocusLostTimer()
    if focusLostTimer then
        focusLostTimer:Cancel()
        focusLostTimer = nil
    end
end

local function DetachHighlightUpdate()
    highlightPending = false
    highlightElapsed = 0
    if editorBox then
        editorBox:SetScript("OnUpdate", nil)
    end
end

---@return boolean
local function IsEditorComposing()
    return editorBox ~= nil and editorBox.IsInIMECompositionMode ~= nil and editorBox:IsInIMECompositionMode() == true
end

---@return boolean
local function CanRehighlightFocused()
    if not editorBox then
        return false
    end
    if IsEditorComposing() then
        return false
    end
    if editorBox:HasFocus() and (IsMouseButtonDown("LeftButton") or IsShiftKeyDown()) then
        return false
    end
    return true
end

local function UpdateClearButtonState()
    if not clearButton or not editorBox then
        return
    end
    clearButton:SetEnabled((editorBox:GetText() or "") ~= "")
end

---@param summaryText string
---@param isError boolean|nil
local function RenderStatusBar(summaryText, isError)
    if not statusLabel then
        return
    end
    statusLabel:SetText(summaryText or "")
    local color = isError and Colors.Status.ERROR or Colors.Text.MUTED
    statusLabel:SetTextColor(Widgets.UnpackColor(color))
end

TacticalNote.RenderStatusBar = RenderStatusBar

local function SyncEditorGeometry()
    if not editorBox or not editorScroll or not measureText then
        return
    end
    local scrollWidth = editorScroll:GetWidth() or 0
    if scrollWidth < 1 then
        return
    end
    local scrollHeight = math.max(editorScroll:GetHeight() or 0, 1)
    editorBox:SetWidth(scrollWidth)

    local text = editorBox:GetText() or ""
    local innerWidth = math.max(scrollWidth - TEXT_INSET * 2, 1)
    measureText:SetWidth(innerWidth)
    -- Trailing newline adds a blank visual line that FontString:GetStringHeight ignores unless padded.
    local measured = Syntax.Encode(text)
    if text:sub(-1) == "\n" then
        measured = measured .. " "
    end
    measureText:SetText(measured)

    local textHeight = measureText:GetStringHeight() or 0
    if textHeight < 1 and text ~= "" then
        local _, fontSize = editorBox:GetFont()
        textHeight = TacticalNote.CountLines(text) * (fontSize or 13)
    end
    editorBox:SetHeight(math.max(textHeight + TEXT_INSET * 2, scrollHeight))
    if editorScroll.UpdateScrollChildRect then
        editorScroll:UpdateScrollChildRect()
    end
end

local function CommitEditorText()
    CancelDebounceTimer()
    if not editorBox then
        hasPendingChanges = false
        return
    end
    local rawText = editorBox:GetText() or ""
    hasPendingChanges = false
    TacticalNote:UpdateStatusBar(TacticalNote.FormatSavedStatus(rawText), false)
    TacticalNote:SaveNote(currentEncounterID, rawText)
    UpdateClearButtonState()
end

local function FlushPendingSave()
    if not hasPendingChanges then
        CancelDebounceTimer()
        return
    end
    CommitEditorText()
end

local function ScheduleDebouncedSave()
    CancelDebounceTimer()
    hasPendingChanges = true
    TacticalNote:UpdateStatusBar(L.TACTICAL_NOTE_STATUS_UNSAVED, false)
    debounceTimer = Timer.NewTimer(TacticalNote.DEBOUNCE_SECONDS, function()
        debounceTimer = nil
        if not hasPendingChanges then
            return
        end
        if IsEditorComposing() then
            ScheduleDebouncedSave()
            return
        end
        CommitEditorText()
    end)
end

---Applies syntax highlighting to the editor while preserving caret byte position and scroll offset.
---When `exemptLine` is set, that 1-based line stays plain text to keep active editing free of control codes.
---@param exemptLine integer|nil
---@param normalizeLine integer|nil
local function ApplySyntaxHighlight(exemptLine, normalizeLine)
    if not editorBox or not nativeGetText or not nativeSetText then
        return
    end
    local rawText = editorBox:GetText() or ""
    local rawCaret = editorBox:GetCursorPosition()
    local normalizedChanged = false

    if normalizeLine then
        rawText, rawCaret, normalizedChanged = Syntax.NormalizeLineInText(rawText, normalizeLine, rawCaret)
    end

    local rendered = Syntax.RenderText(rawText, exemptLine)
    local currentDisplay = nativeGetText(editorBox) or ""
    if currentDisplay == rendered and not normalizedChanged then
        return
    end

    local savedScroll = editorScroll and (editorScroll:GetVerticalScroll() or 0) or 0
    isRenderingHighlight = true
    suppressCursorScroll = true
    renderingRawText = rawText
    nativeSetText(editorBox, rendered)
    nativeSetCursor(editorBox, Syntax.SourceToDisplay(rendered, rawCaret))
    renderingRawText = nil
    suppressCursorScroll = false
    isRenderingHighlight = false

    SyncEditorGeometry()
    if editorScroll then
        local range = editorScroll:GetVerticalScrollRange() or 0
        editorScroll:SetVerticalScroll(math.min(math.max(savedScroll, 0), range))
    end
    if normalizedChanged then
        ScheduleDebouncedSave()
    end
end

local function OnHighlightUpdate(self, elapsed)
    if not highlightPending then
        self:SetScript("OnUpdate", nil)
        return
    end
    if not CanRehighlightFocused() then
        highlightElapsed = 0
        return
    end
    highlightElapsed = highlightElapsed + (elapsed or 0)
    if highlightElapsed < highlightDelay then
        return
    end
    DetachHighlightUpdate()
    local lineToNormalize = pendingNormalizeLine
    pendingNormalizeLine = nil
    local exemptLine = self:HasFocus() and activeEditLine or nil
    ApplySyntaxHighlight(exemptLine, lineToNormalize)
end

---@param delay number|nil
local function ScheduleHighlight(delay)
    if not editorBox then
        return
    end
    local nextDelay = delay ~= nil and delay or HIGHLIGHT_DEBOUNCE_SECONDS
    if not highlightPending or nextDelay < highlightDelay then
        highlightDelay = nextDelay
    end
    highlightPending = true
    highlightElapsed = 0
    editorBox:SetScript("OnUpdate", OnHighlightUpdate)
end

---@param rawText string
---@param rawCaret integer
---@return boolean
local function ShouldHighlightImmediately(rawText, rawCaret)
    if rawCaret <= 0 or rawCaret > #rawText then
        return false
    end
    local prevChar = rawText:sub(rawCaret, rawCaret)
    return prevChar == "\n" or prevChar == "}" or prevChar == " " or prevChar == "\t"
end

local function DismissAutocomplete(rememberDismissed)
    CancelFocusLostTimer()
    if rememberDismissed and autocompleteContext and editorBox then
        local rawText = editorBox:GetText() or ""
        local lineIdx = Syntax.GetLineIndexAtByte(rawText, autocompleteContext.replaceStart)
        dismissedTokenKey = lineIdx .. ":" .. autocompleteContext.replaceStart
    end
    autocompleteContext = nil
    pendingArrowCaret = nil
    if autocompletePopup then
        autocompletePopup:HidePopup()
    end
end

---@param candidate TacticalNoteAutocompleteCandidate
local function CommitAutocompleteCandidate(candidate)
    if not editorBox or not autocompleteContext or not candidate then
        return
    end
    local rawText = editorBox:GetText() or ""
    local nextText, nextCaret = Autocomplete.ApplyCompletion(rawText, autocompleteContext, candidate.insertValue)
    DismissAutocomplete(false)
    dismissedTokenKey = nil

    activeEditLine = Syntax.GetLineIndexAtByte(nextText, nextCaret)
    local rendered = Syntax.RenderText(nextText, activeEditLine)
    isRenderingHighlight = true
    suppressCursorScroll = true
    renderingRawText = nextText
    nativeSetText(editorBox, rendered)
    nativeSetCursor(editorBox, Syntax.SourceToDisplay(rendered, nextCaret))
    renderingRawText = nil
    suppressCursorScroll = false
    isRenderingHighlight = false

    editorBox:SetFocus()
    SyncEditorGeometry()
    UpdateClearButtonState()
    ScheduleDebouncedSave()
end

local function RefreshAutocomplete()
    if
        not editorBox
        or not editorScroll
        or not editorBox:HasFocus()
        or IsEditorComposing()
        or isRenderingHighlight
        or suppressTextChanged
    then
        DismissAutocomplete(false)
        return
    end
    local rawText = editorBox:GetText() or ""
    local rawCaret = editorBox:GetCursorPosition()
    local context = Autocomplete.ExtractContext(rawText, rawCaret)
    if not context then
        dismissedTokenKey = nil
        DismissAutocomplete(false)
        return
    end
    local tokenKey = Syntax.GetLineIndexAtByte(rawText, context.replaceStart) .. ":" .. context.replaceStart
    if dismissedTokenKey == tokenKey then
        return
    end
    dismissedTokenKey = nil

    local candidates = Autocomplete.GetCandidates(context.query, context.prefix)
    if #candidates == 0 then
        DismissAutocomplete(false)
        return
    end

    autocompleteContext = context
    if not autocompletePopup then
        autocompletePopup = AutocompletePopup.Create(CommitAutocompleteCandidate)
    end
    local _, fontSize = editorBox:GetFont()
    local lineHeight = math.max(lastCursorHeight or 0, (fontSize or 13) + 4, 18)
    local visX = lastCursorX + TEXT_INSET
    local visTopY = lastCursorY - TEXT_INSET + (editorScroll:GetVerticalScroll() or 0)
    autocompletePopup:ShowCandidates(candidates, editorScroll, visX, visTopY, lineHeight)
end

---@param encounterID integer
local function LoadEncounterNote(encounterID)
    currentEncounterID = encounterID
    local rawText = TacticalNote:GetNote(encounterID)
    DetachHighlightUpdate()
    DismissAutocomplete(false)
    dismissedTokenKey = nil
    pendingNormalizeLine = nil
    if editorBox then
        suppressTextChanged = true
        local rendered = Syntax.RenderText(rawText, nil)
        isRenderingHighlight = true
        suppressCursorScroll = true
        renderingRawText = rawText
        nativeSetText(editorBox, rendered)
        renderingRawText = nil
        suppressCursorScroll = false
        isRenderingHighlight = false
        suppressTextChanged = false
        activeEditLine = editorBox:HasFocus() and 1 or nil
        SyncEditorGeometry()
    end
    if editorScroll then
        editorScroll:SetVerticalScroll(0)
    end
    hasPendingChanges = false
    CancelDebounceTimer()
    TacticalNote:UpdateStatusBar(TacticalNote.FormatSavedStatus(rawText), false)
    UpdateClearButtonState()
end

local function HideClearConfirm()
    pendingClearEncounterID = nil
    if clearConfirmWindow then
        clearConfirmWindow:Hide()
    end
end

local function ConfirmPendingClear()
    local targetID = pendingClearEncounterID
    HideClearConfirm()
    if not targetID then
        return
    end
    CancelDebounceTimer()
    DetachHighlightUpdate()
    DismissAutocomplete(false)
    dismissedTokenKey = nil
    pendingNormalizeLine = nil
    hasPendingChanges = false
    if targetID == currentEncounterID and editorBox then
        suppressTextChanged = true
        isRenderingHighlight = true
        suppressCursorScroll = true
        renderingRawText = ""
        nativeSetText(editorBox, "")
        renderingRawText = nil
        suppressCursorScroll = false
        isRenderingHighlight = false
        suppressTextChanged = false
        SyncEditorGeometry()
        if editorScroll then
            editorScroll:SetVerticalScroll(0)
        end
    end
    TacticalNote:UpdateStatusBar(TacticalNote.FormatSavedStatus(""), false)
    TacticalNote:ClearNote(targetID)
    UpdateClearButtonState()
end

local function EnsureClearConfirmWindow()
    if clearConfirmWindow then
        return clearConfirmWindow
    end
    clearConfirmWindow = WarningWindow.Create({
        name = ns.ADDON_NAME .. "TacticalNoteClearConfirm",
        title = L.TACTICAL_NOTE_CLEAR_CONFIRM_TITLE,
        hint = "",
        actionText = L.TACTICAL_NOTE_CLEAR_CONFIRM_ACTION,
        onAction = ConfirmPendingClear,
        closable = true,
        onClose = HideClearConfirm,
        draggable = true,
        onClick = function() end,
    })
    clearConfirmWindow:SetFrameStrata("DIALOG")
    return clearConfirmWindow
end

local function PromptClearCurrentNote()
    pendingClearEncounterID = currentEncounterID
    local window = EnsureClearConfirmWindow()
    local panelScale = (ns.MainPanel and ns.MainPanel.GetScale and ns.MainPanel.GetScale()) or 1
    window:SetWindowScale(panelScale)
    window:SetWarningText(
        L.TACTICAL_NOTE_CLEAR_CONFIRM_TITLE,
        string.format(L.TACTICAL_NOTE_CLEAR_CONFIRM_HINT, TacticalNote:GetEncounterName(currentEncounterID))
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

---Creates a checkbox paired with a clickable label so users can toggle by clicking either.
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

---Wraps EditBox text/cursor methods so callers always read/write plain text and raw byte offsets.
---@param box EditBox
local function InstallSourceCodecProxy(box)
    nativeGetText = box.GetText
    nativeSetText = box.SetText
    nativeInsert = box.Insert
    nativeGetCursor = box.GetCursorPosition
    nativeSetCursor = box.SetCursorPosition
    nativeHighlight = box.HighlightText

    box.GetText = function(self)
        if renderingRawText ~= nil then
            return renderingRawText
        end
        return Syntax.Decode(nativeGetText(self) or "")
    end

    box.SetText = function(self, text)
        nativeSetText(self, Syntax.Encode(text or ""))
    end

    box.Insert = function(self, text)
        nativeInsert(self, Syntax.Encode(text or ""))
    end

    box.GetCursorPosition = function(self)
        return Syntax.DisplayToSource(nativeGetText(self) or "", nativeGetCursor(self))
    end

    box.SetCursorPosition = function(self, rawPos)
        nativeSetCursor(self, Syntax.SourceToDisplay(nativeGetText(self) or "", rawPos))
    end

    box.HighlightText = function(self, first, last)
        local display = nativeGetText(self) or ""
        local startPos = Syntax.SourceToDisplay(display, first or 0)
        local endPos = (last == nil or last < 0) and #display or Syntax.SourceToDisplay(display, last)
        nativeHighlight(self, startPos, endPos)
    end
end

---@param container Frame
---@return number
local function Build(container)
    currentEncounterID = TacticalNote:GetSelectedEncounterID()

    local stack = Layout.Stack(container, {
        paddingX = Spacing.SMALL,
        paddingY = Spacing.SMALL,
        spacing = Spacing.MEDIUM,
    })

    -- Section 1: Top configuration bar (encounter selector + clear button; mode toggles + lead time).
    local encounterRow = stack:AddRow(Sizes.CONTROL_ROW_HEIGHT)
    local encounterLabel = Widgets.CreateLabel(encounterRow, Fonts.BODY, L.TACTICAL_NOTE_ENCOUNTER)
    encounterLabel:SetJustifyH("LEFT")
    encounterLabel:SetPoint("LEFT", encounterRow, "LEFT")

    clearButton = Widgets.CreateButton(encounterRow, L.TACTICAL_NOTE_CLEAR, PromptClearCurrentNote, "secondary")
    clearButton:SetPoint("RIGHT", encounterRow, "RIGHT")

    ---@param color { r: number, g: number, b: number }
    ---@return string
    local function ColorHex(color)
        return string.format(
            "%02x%02x%02x",
            math.floor(color.r * 255 + 0.5),
            math.floor(color.g * 255 + 0.5),
            math.floor(color.b * 255 + 0.5)
        )
    end

    local bodyHex = ColorHex(Colors.Text.BODY)
    local mutedHex = ColorHex(Colors.Text.MUTED)
    local headingHex = ColorHex(Colors.Text.HEADING)
    local primaryHex = ColorHex(Colors.Text.PRIMARY)

    local dropdownItems = {}
    local lastInstanceName = nil
    for _, encounter in ipairs(TacticalNote:GetEncounters()) do
        local instanceName = encounter.instanceName
        local bossName = encounter.bossName or encounter.name
        local order = encounter.order
        if type(instanceName) == "string" and instanceName ~= "" then
            if instanceName ~= lastInstanceName then
                lastInstanceName = instanceName
                dropdownItems[#dropdownItems + 1] = {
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
            dropdownItems[#dropdownItems + 1] = {
                value = encounter.id,
                text = triggerText,
                menuText = menuText,
                indent = Spacing.SMALL,
            }
        else
            dropdownItems[#dropdownItems + 1] = {
                value = encounter.id,
                text = encounter.name,
            }
        end
    end

    local encounterDropdown
    encounterDropdown = Dropdown.Create(encounterRow, dropdownItems, function(nextEncounterID)
        if nextEncounterID == currentEncounterID then
            return
        end
        if activeEditLine then
            ApplySyntaxHighlight(nil, activeEditLine)
            activeEditLine = nil
        end
        FlushPendingSave()
        TacticalNote:SetSelectedEncounterID(nextEncounterID)
        encounterDropdown:SetSelected(nextEncounterID)
        LoadEncounterNote(nextEncounterID)
    end)
    encounterDropdown:SetAutoWidth(false)
    encounterDropdown:SetJustifyH("LEFT")
    encounterDropdown:SetMaxVisibleRows(14)
    encounterDropdown:SetPoint("LEFT", encounterLabel, "RIGHT", Spacing.MEDIUM, 0)
    encounterDropdown:SetPoint("RIGHT", clearButton, "LEFT", -Spacing.MEDIUM, 0)
    encounterDropdown:SetSelected(currentEncounterID)

    local optionsRow = stack:AddRow(Sizes.CONTROL_ROW_HEIGHT)
    local calloutToggle = CreateLabeledCheckbox(
        optionsRow,
        L.TACTICAL_NOTE_ENABLE_CALLOUT,
        TacticalNote:IsCalloutEnabled(),
        function(checked)
            TacticalNote:SetCalloutEnabled(checked)
        end
    )
    local previewToggle = CreateLabeledCheckbox(
        optionsRow,
        L.TACTICAL_NOTE_ENABLE_PREVIEW,
        TacticalNote:IsPreviewEnabled(),
        function(checked)
            TacticalNote:SetPreviewEnabled(checked)
        end
    )
    Layout.Row(optionsRow, { calloutToggle, previewToggle }, Spacing.LARGE)

    local leadTimeBox = Widgets.CreateNumberBox(optionsRow, LEAD_TIME_DIGITS, { decimal = true })
    leadTimeBox:SetPoint("RIGHT", optionsRow, "RIGHT")
    leadTimeBox:SetText(TacticalNote.FormatLeadTime(TacticalNote:GetDefaultLeadTime()))

    local leadTimeLabel = Widgets.CreateLabel(optionsRow, Fonts.BODY, L.TACTICAL_NOTE_DEFAULT_LEAD_TIME)
    leadTimeLabel:SetJustifyH("RIGHT")
    leadTimeLabel:SetPoint("RIGHT", leadTimeBox, "LEFT", -Spacing.MEDIUM, 0)

    local function CommitLeadTime()
        local _, currentValue = TacticalNote:SetDefaultLeadTime(leadTimeBox:GetText())
        leadTimeBox:SetText(TacticalNote.FormatLeadTime(currentValue))
    end
    leadTimeBox:HookScript("OnEnterPressed", CommitLeadTime)
    leadTimeBox:HookScript("OnEditFocusLost", CommitLeadTime)

    -- Section 2: Middle scrollable multi-line editor.
    local editorSurface = Widgets.CreateSurface(container, Colors.Surface.WELL, Colors.Border.DEFAULT)
    stack:Add(editorSurface, MIN_EDITOR_HEIGHT)

    editorScroll = CreateFrame("ScrollFrame", nil, editorSurface)
    editorScroll:SetPoint("TOPLEFT", EDITOR_INSET, -EDITOR_INSET)
    editorScroll:SetPoint("BOTTOMRIGHT", -(EDITOR_INSET + SCROLL_GUTTER), EDITOR_INSET)

    local scrollBar = CreateFrame("EventFrame", nil, editorSurface, Assets.Templates.SCROLL_BAR)
    scrollBar:SetPoint("TOPRIGHT", -EDITOR_INSET, -EDITOR_INSET)
    scrollBar:SetPoint("BOTTOMRIGHT", -EDITOR_INSET, EDITOR_INSET)
    ScrollUtil.InitScrollFrameWithScrollBar(editorScroll, scrollBar)

    editorBox = CreateFrame("EditBox", nil, editorScroll)
    editorBox:SetMultiLine(true)
    editorBox:SetAutoFocus(false)
    editorBox:SetMaxLetters(0)
    if editorBox.SetMaxBytes then
        editorBox:SetMaxBytes(0)
    end
    editorBox:SetFontObject(Fonts.SUBTITLE)
    editorBox:SetTextColor(Syntax.BODY_RGB[1], Syntax.BODY_RGB[2], Syntax.BODY_RGB[3])
    editorBox:SetTextInsets(TEXT_INSET, TEXT_INSET, TEXT_INSET, TEXT_INSET)
    editorScroll:SetScrollChild(editorBox)
    InstallSourceCodecProxy(editorBox)

    measureText = editorSurface:CreateFontString(nil, "ARTWORK", Fonts.SUBTITLE)
    measureText:Hide()
    measureText:SetWordWrap(true)
    measureText:SetNonSpaceWrap(true)

    local function ScrollByDelta(delta)
        local range = editorScroll:GetVerticalScrollRange() or 0
        if range <= 0 then
            return
        end
        local nextScroll = (editorScroll:GetVerticalScroll() or 0) - delta * WHEEL_STEP
        if nextScroll < 0 then
            nextScroll = 0
        elseif nextScroll > range then
            nextScroll = range
        end
        editorScroll:SetVerticalScroll(nextScroll)
    end

    editorScroll:EnableMouse(true)
    editorScroll:EnableMouseWheel(true)
    editorScroll:SetScript("OnMouseDown", function()
        editorBox:SetFocus()
    end)
    editorScroll:SetScript("OnMouseWheel", function(_, delta)
        ScrollByDelta(delta)
    end)

    editorBox:EnableMouseWheel(true)
    editorBox:SetScript("OnMouseWheel", function(_, delta)
        ScrollByDelta(delta)
    end)
    editorBox:SetScript("OnMouseDown", function(_, button)
        if button == "LeftButton" then
            mouseDragStartCaret = nil
            mouseDragMoved = false
        end
    end)
    editorBox:SetScript("OnEscapePressed", function(self)
        if autocompletePopup and autocompletePopup:IsPopupShown() then
            DismissAutocomplete(true)
            return
        end
        self:ClearFocus()
    end)
    editorBox:SetScript("OnTabPressed", function()
        if autocompletePopup and autocompletePopup:IsPopupShown() then
            local selected = autocompletePopup:GetSelectedCandidate()
            if selected then
                CommitAutocompleteCandidate(selected)
            end
        end
    end)
    editorBox:SetScript("OnKeyDown", function(self, key)
        if not autocompletePopup or not autocompletePopup:IsPopupShown() or not autocompleteContext then
            return
        end
        if key == "UP" then
            pendingArrowCaret = autocompleteContext.replaceEnd
            autocompletePopup:SelectOffset(-1)
            self:SetCursorPosition(pendingArrowCaret)
        elseif key == "DOWN" then
            pendingArrowCaret = autocompleteContext.replaceEnd
            autocompletePopup:SelectOffset(1)
            self:SetCursorPosition(pendingArrowCaret)
        end
    end)
    local function FinishFocusLost()
        CancelFocusLostTimer()
        editorSurface:SetBackdropBorderColor(Widgets.UnpackColor(Colors.Border.DEFAULT))
        DetachHighlightUpdate()
        DismissAutocomplete(false)
        dismissedTokenKey = nil
        mouseDragStartCaret = nil
        mouseDragMoved = false
        local lineToNormalize = activeEditLine or pendingNormalizeLine
        activeEditLine = nil
        pendingNormalizeLine = nil
        if not IsEditorComposing() then
            ApplySyntaxHighlight(nil, lineToNormalize)
        end
        FlushPendingSave()
    end

    editorBox:SetScript("OnEditFocusGained", function(self)
        CancelFocusLostTimer()
        editorSurface:SetBackdropBorderColor(Widgets.UnpackColor(Colors.Accent.MENU))
        mouseDragStartCaret = nil
        mouseDragMoved = false
        local rawText = self:GetText() or ""
        activeEditLine = Syntax.GetLineIndexAtByte(rawText, self:GetCursorPosition())
        ScheduleHighlight(0)
    end)
    editorBox:SetScript("OnEditFocusLost", function()
        -- Clicking an autocomplete row blurs the EditBox before the row's OnMouseDown fires;
        -- defer dismissal one frame so the click can commit and restore focus first.
        if autocompletePopup and autocompletePopup:IsPopupShown() and autocompletePopup:IsMouseOver() then
            CancelFocusLostTimer()
            focusLostTimer = Timer.NewTimer(0, function()
                focusLostTimer = nil
                if editorBox and editorBox:HasFocus() then
                    return
                end
                FinishFocusLost()
            end)
            return
        end
        FinishFocusLost()
    end)
    editorBox:SetScript("OnCursorChanged", function(self, x, y, _, height)
        if pendingArrowCaret ~= nil then
            local restoreCaret = pendingArrowCaret
            pendingArrowCaret = nil
            if self:GetCursorPosition() ~= restoreCaret then
                self:SetCursorPosition(restoreCaret)
            end
            return
        end
        lastCursorX = x or 0
        lastCursorY = y or 0
        lastCursorHeight = height or 16
        if not suppressCursorScroll then
            local cursorTop = -y
            local cursorBottom = cursorTop + height
            local scrollTop = editorScroll:GetVerticalScroll() or 0
            local viewHeight = editorScroll:GetHeight() or 0
            if viewHeight > 0 then
                local scrollBottom = scrollTop + viewHeight
                if cursorTop < scrollTop then
                    editorScroll:SetVerticalScroll(math.max(cursorTop, 0))
                elseif cursorBottom > scrollBottom then
                    local range = editorScroll:GetVerticalScrollRange() or 0
                    editorScroll:SetVerticalScroll(math.min(cursorBottom - viewHeight, range))
                end
            end
        end
        if isRenderingHighlight or suppressTextChanged or not self:HasFocus() then
            return
        end
        local rawText = self:GetText() or ""
        local rawCaret = self:GetCursorPosition()
        if IsMouseButtonDown("LeftButton") then
            if mouseDragStartCaret == nil then
                mouseDragStartCaret = rawCaret
            elseif rawCaret ~= mouseDragStartCaret then
                mouseDragMoved = true
                DetachHighlightUpdate()
                DismissAutocomplete(false)
            end
        else
            mouseDragStartCaret = nil
            mouseDragMoved = false
        end
        local nextLine = Syntax.GetLineIndexAtByte(rawText, rawCaret)
        if activeEditLine and nextLine ~= activeEditLine then
            pendingNormalizeLine = activeEditLine
            activeEditLine = nextLine
            if not mouseDragMoved then
                ScheduleHighlight(0)
            end
        elseif not activeEditLine then
            activeEditLine = nextLine
        end
        if not mouseDragMoved then
            RefreshAutocomplete()
        end
    end)
    editorBox:SetScript("OnTextChanged", function(self, userInput)
        if isRenderingHighlight then
            return
        end
        SyncEditorGeometry()
        if not userInput or suppressTextChanged then
            return
        end
        pendingArrowCaret = nil
        dismissedTokenKey = nil
        mouseDragStartCaret = nil
        mouseDragMoved = false
        UpdateClearButtonState()
        ScheduleDebouncedSave()

        local rawText = self:GetText() or ""
        local rawCaret = self:GetCursorPosition()
        local nextLine = Syntax.GetLineIndexAtByte(rawText, rawCaret)
        if activeEditLine and nextLine ~= activeEditLine then
            pendingNormalizeLine = activeEditLine
            activeEditLine = nextLine
            ScheduleHighlight(0)
        else
            activeEditLine = nextLine
            local delay = ShouldHighlightImmediately(rawText, rawCaret) and 0 or HIGHLIGHT_DEBOUNCE_SECONDS
            ScheduleHighlight(delay)
        end
        RefreshAutocomplete()
    end)

    editorScroll:HookScript("OnSizeChanged", function()
        SyncEditorGeometry()
    end)

    -- Section 3: Bottom status bar.
    local statusBar = Widgets.CreateSurface(container, Colors.Surface.CARD, Colors.Border.HAIRLINE)
    stack:Add(statusBar, STATUS_BAR_HEIGHT)

    statusLabel = Widgets.CreateLabel(statusBar, Fonts.SMALL_MUTED, "")
    statusLabel:SetJustifyH("LEFT")
    statusLabel:SetWordWrap(false)
    statusLabel:SetPoint("LEFT", statusBar, "LEFT", Spacing.MEDIUM, 0)
    statusLabel:SetPoint("RIGHT", statusBar, "RIGHT", -Spacing.MEDIUM, 0)

    -- Size the middle editor to fill the remaining page viewport height cleanly.
    local pageScroll = FindPageScrollFrame(container)
    local fixedOverhead = stack:GetHeight() - MIN_EDITOR_HEIGHT

    local function SyncViewportHeight()
        if not pageScroll then
            return
        end
        local viewHeight = pageScroll:GetHeight() or 0
        if viewHeight <= 0 then
            return
        end
        local targetEditorHeight = math.max(math.floor(viewHeight - fixedOverhead), MIN_EDITOR_HEIGHT)
        stack:SetEntryHeight(editorSurface, targetEditorHeight)
        if container.SetContentHeight then
            container:SetContentHeight(stack:GetHeight())
        end
        SyncEditorGeometry()
    end

    if pageScroll then
        pageScroll:HookScript("OnSizeChanged", SyncViewportHeight)
        SyncViewportHeight()
    end

    container:HookScript("OnShow", function()
        if editorBox and not isRenderingHighlight and not IsEditorComposing() then
            ScheduleHighlight(0)
        end
    end)

    container:HookScript("OnHide", function()
        CancelFocusLostTimer()
        DetachHighlightUpdate()
        DismissAutocomplete(false)
        dismissedTokenKey = nil
        if activeEditLine then
            ApplySyntaxHighlight(nil, activeEditLine)
            activeEditLine = nil
        end
        pendingNormalizeLine = nil
        FlushPendingSave()
        HideClearConfirm()
    end)

    LoadEncounterNote(currentEncounterID)
    return stack:GetHeight()
end

function TacticalNote:OnEnable()
    Syntax.SetPlayerColorResolver(TacticalNote.ResolveRosterPlayerColor)
    Group.OnRosterChanged(function()
        TacticalNote.InvalidateRosterColorCache()
        Syntax.ClearCache()
        if editorBox and editorBox:IsVisible() and not isRenderingHighlight and not IsEditorComposing() then
            ScheduleHighlight(0)
            if autocompletePopup and autocompletePopup:IsPopupShown() then
                RefreshAutocomplete()
            end
        end
    end)
    ns.MainPanel:RegisterSection({
        title = L.TACTICAL_NOTE_TITLE,
        group = ns.PanelGroups.COMBAT,
        subtitle = L.TACTICAL_NOTE_SUBTITLE,
        build = Build,
    })
end
