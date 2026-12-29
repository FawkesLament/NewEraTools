-- Tactical Note syntax editor: source codec proxy, deferred highlighting, autocomplete wiring, and debounced save.
local _, ns = ...
local Assets = ns.Assets
local Theme = ns.Theme
local Timer = ns.Api.Timer
local Widgets = ns.Widgets

local Colors = Theme.Colors
local Fonts = Theme.Fonts
local Sizes = Theme.Sizes
local Spacing = Theme.Spacing

local Internals = ns.Modules.Internals("TacticalNote")
local Syntax = Internals.Syntax
local Autocomplete = Internals.Autocomplete
local AutocompletePopup = Internals.AutocompletePopup

local Editor = {}
Internals.Editor = Editor

local CFG = {
    EDITOR_INSET = Spacing.SMALL,
    TEXT_INSET = Spacing.SMALL,
    SCROLL_GUTTER = Sizes.SCROLL_BAR_WIDTH + Spacing.SMALL,
    WHEEL_STEP = 24,
    HIGHLIGHT_DEBOUNCE_SECONDS = 0.18,
}

---@class TacticalNoteEditorCallbacks
---@field debounceSeconds number
---@field onDirty fun()
---@field onCommit fun(rawText: string)

---@class TacticalNoteEditor
---@field LoadText fun(self: TacticalNoteEditor, rawText: string, enabled: boolean, encounterID: integer|nil)
---@field Flush fun(self: TacticalNoteEditor)
---@field FinalizeAndFlush fun(self: TacticalNoteEditor)
---@field SyncGeometry fun(self: TacticalNoteEditor)
---@field OnShow fun(self: TacticalNoteEditor)
---@field OnHide fun(self: TacticalNoteEditor)
---@field OnRosterChanged fun(self: TacticalNoteEditor)
---@field JumpToByte fun(self: TacticalNoteEditor, rawBytePos: integer)

---Creates the syntax-highlighted editor inside the given surface frame.
---@param editorSurface Frame
---@param opts TacticalNoteEditorCallbacks
---@return TacticalNoteEditor
function Editor.Create(editorSurface, opts)
    local state = {
        enabled = false,
        encounterID = 0,
        hasPendingChanges = false,
        suppressTextChanged = false,
        isRenderingHighlight = false,
        suppressCursorScroll = false,
        renderingRawText = nil,
        debounceTimer = nil,
        focusLostTimer = nil,
        highlightPending = false,
        highlightElapsed = 0,
        highlightDelay = CFG.HIGHLIGHT_DEBOUNCE_SECONDS,
        activeEditLine = nil,
        pendingNormalizeLine = nil,
        mouseDragStartCaret = nil,
        mouseDragMoved = false,
        autocompleteContext = nil,
        dismissedTokenKey = nil,
        pendingArrowCaret = nil,
        lastCursorX = 0,
        lastCursorY = 0,
        lastCursorHeight = 16,
        lastScrollWidth = 0,
    }

    local editorScroll = CreateFrame("ScrollFrame", nil, editorSurface)
    editorScroll:SetPoint("TOPLEFT", CFG.EDITOR_INSET, -CFG.EDITOR_INSET)
    editorScroll:SetPoint("BOTTOMRIGHT", -(CFG.EDITOR_INSET + CFG.SCROLL_GUTTER), CFG.EDITOR_INSET)

    local scrollBar = CreateFrame("EventFrame", nil, editorSurface, Assets.Templates.SCROLL_BAR)
    scrollBar:SetPoint("TOPRIGHT", -CFG.EDITOR_INSET, -CFG.EDITOR_INSET)
    scrollBar:SetPoint("BOTTOMRIGHT", -CFG.EDITOR_INSET, CFG.EDITOR_INSET)
    ScrollUtil.InitScrollFrameWithScrollBar(editorScroll, scrollBar)

    local editorBox = CreateFrame("EditBox", nil, editorScroll)
    editorBox:SetMultiLine(true)
    editorBox:SetAutoFocus(false)
    editorBox:SetMaxLetters(0)
    if editorBox.SetMaxBytes then
        editorBox:SetMaxBytes(0)
    end
    editorBox:SetFontObject(Fonts.SUBTITLE)
    editorBox:SetTextColor(Syntax.BODY_RGB[1], Syntax.BODY_RGB[2], Syntax.BODY_RGB[3])
    editorBox:SetTextInsets(CFG.TEXT_INSET, CFG.TEXT_INSET, CFG.TEXT_INSET, CFG.TEXT_INSET)
    editorScroll:SetScrollChild(editorBox)

    local nativeGetText = editorBox.GetText
    local nativeSetText = editorBox.SetText
    local nativeInsert = editorBox.Insert
    local nativeGetCursor = editorBox.GetCursorPosition
    local nativeSetCursor = editorBox.SetCursorPosition
    local nativeHighlight = editorBox.HighlightText

    editorBox.GetText = function(self)
        if state.renderingRawText ~= nil then
            return state.renderingRawText
        end
        return Syntax.Decode(nativeGetText(self) or "")
    end

    editorBox.SetText = function(self, text)
        nativeSetText(self, Syntax.Encode(text or ""))
    end

    editorBox.Insert = function(self, text)
        nativeInsert(self, Syntax.Encode(text or ""))
    end

    editorBox.GetCursorPosition = function(self)
        return Syntax.DisplayToSource(nativeGetText(self) or "", nativeGetCursor(self))
    end

    editorBox.SetCursorPosition = function(self, rawPos)
        nativeSetCursor(self, Syntax.SourceToDisplay(nativeGetText(self) or "", rawPos))
    end

    editorBox.HighlightText = function(self, first, last)
        local display = nativeGetText(self) or ""
        local startPos = Syntax.SourceToDisplay(display, first or 0)
        local endPos = (last == nil or last < 0) and #display or Syntax.SourceToDisplay(display, last)
        nativeHighlight(self, startPos, endPos)
    end

    local autocompletePopup = nil

    local function CancelDebounceTimer()
        if state.debounceTimer then
            state.debounceTimer:Cancel()
            state.debounceTimer = nil
        end
    end

    local function CancelFocusLostTimer()
        if state.focusLostTimer then
            state.focusLostTimer:Cancel()
            state.focusLostTimer = nil
        end
    end

    local function DetachHighlightUpdate()
        state.highlightPending = false
        state.highlightElapsed = 0
        editorBox:SetScript("OnUpdate", nil)
    end

    ---@return boolean
    local function IsEditorComposing()
        return editorBox.IsInIMECompositionMode ~= nil and editorBox:IsInIMECompositionMode() == true
    end

    ---@return boolean
    local function CanRehighlightFocused()
        if IsEditorComposing() then
            return false
        end
        if editorBox:HasFocus() and (IsMouseButtonDown("LeftButton") or IsShiftKeyDown()) then
            return false
        end
        return true
    end

    local function SyncGeometry()
        local scrollWidth = editorScroll:GetWidth() or 0
        if scrollWidth < 1 then
            return
        end
        -- Only update width when it actually changes; let the multi-line EditBox manage its own height
        -- (forcing SetHeight > text height on a multi-line EditBox suppresses the caret until scrollRange > 0).
        if math.abs(scrollWidth - state.lastScrollWidth) > 0.5 then
            state.lastScrollWidth = scrollWidth
            editorBox:SetWidth(scrollWidth)
        end
        if editorScroll.UpdateScrollChildRect then
            editorScroll:UpdateScrollChildRect()
        end
    end

    local function CommitText()
        CancelDebounceTimer()
        local rawText = editorBox:GetText() or ""
        state.hasPendingChanges = false
        if state.enabled then
            opts.onCommit(rawText)
        end
    end

    local function FlushPendingSave()
        if not state.hasPendingChanges then
            CancelDebounceTimer()
            return
        end
        CommitText()
    end

    local function ScheduleDebouncedSave()
        CancelDebounceTimer()
        if not state.enabled then
            return
        end
        state.hasPendingChanges = true
        opts.onDirty()
        state.debounceTimer = Timer.NewTimer(opts.debounceSeconds, function()
            state.debounceTimer = nil
            if not state.hasPendingChanges then
                return
            end
            if IsEditorComposing() then
                ScheduleDebouncedSave()
                return
            end
            CommitText()
        end)
    end

    ---@param exemptLine integer|nil
    ---@param normalizeLine integer|nil
    local function ApplySyntaxHighlight(exemptLine, normalizeLine)
        local rawText = editorBox:GetText() or ""
        local rawCaret = editorBox:GetCursorPosition()
        local normalizedChanged = false

        if normalizeLine then
            rawText, rawCaret, normalizedChanged = Syntax.NormalizeLineInText(rawText, normalizeLine, rawCaret)
        end

        local rendered = Syntax.RenderText(rawText, exemptLine, nil, state.encounterID)
        local currentDisplay = nativeGetText(editorBox) or ""
        if currentDisplay == rendered and not normalizedChanged then
            return
        end

        local savedScroll = editorScroll:GetVerticalScroll() or 0
        state.isRenderingHighlight = true
        state.suppressCursorScroll = true
        state.renderingRawText = rawText
        nativeSetText(editorBox, rendered)
        nativeSetCursor(editorBox, Syntax.SourceToDisplay(rendered, rawCaret))
        state.renderingRawText = nil
        state.suppressCursorScroll = false
        state.isRenderingHighlight = false

        SyncGeometry()
        local range = editorScroll:GetVerticalScrollRange() or 0
        editorScroll:SetVerticalScroll(math.min(math.max(savedScroll, 0), range))
        if normalizedChanged then
            ScheduleDebouncedSave()
        end
    end

    local function OnHighlightUpdate(self, elapsed)
        if not state.highlightPending then
            self:SetScript("OnUpdate", nil)
            return
        end
        if not CanRehighlightFocused() then
            state.highlightElapsed = 0
            return
        end
        state.highlightElapsed = state.highlightElapsed + (elapsed or 0)
        if state.highlightElapsed < state.highlightDelay then
            return
        end
        DetachHighlightUpdate()
        local lineToNormalize = state.pendingNormalizeLine
        state.pendingNormalizeLine = nil
        local exemptLine = self:HasFocus() and state.activeEditLine or nil
        ApplySyntaxHighlight(exemptLine, lineToNormalize)
    end

    ---@param delay number|nil
    local function ScheduleHighlight(delay)
        local nextDelay = delay ~= nil and delay or CFG.HIGHLIGHT_DEBOUNCE_SECONDS
        if not state.highlightPending or nextDelay < state.highlightDelay then
            state.highlightDelay = nextDelay
        end
        state.highlightPending = true
        state.highlightElapsed = 0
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
        return prevChar == "\n" or prevChar == "}" or prevChar == " " or prevChar == "\t" or prevChar == "="
    end

    local function DismissAutocomplete(rememberDismissed)
        if rememberDismissed and state.autocompleteContext then
            local rawText = editorBox:GetText() or ""
            local lineIdx = Syntax.GetLineIndexAtByte(rawText, state.autocompleteContext.replaceStart)
            state.dismissedTokenKey = lineIdx .. ":" .. state.autocompleteContext.replaceStart
        end
        state.autocompleteContext = nil
        state.pendingArrowCaret = nil
        if autocompletePopup then
            autocompletePopup:HidePopup()
        end
    end

    ---@param candidate TacticalNoteAutocompleteCandidate
    local function CommitAutocompleteCandidate(candidate)
        if not state.autocompleteContext or not candidate then
            return
        end
        local rawText = editorBox:GetText() or ""
        local nextText, nextCaret =
            Autocomplete.ApplyCompletion(rawText, state.autocompleteContext, candidate.insertValue)
        DismissAutocomplete(false)
        state.dismissedTokenKey = nil

        state.activeEditLine = Syntax.GetLineIndexAtByte(nextText, nextCaret)
        local rendered = Syntax.RenderText(nextText, state.activeEditLine, nil, state.encounterID)
        state.isRenderingHighlight = true
        state.suppressCursorScroll = true
        state.renderingRawText = nextText
        nativeSetText(editorBox, rendered)
        nativeSetCursor(editorBox, Syntax.SourceToDisplay(rendered, nextCaret))
        state.renderingRawText = nil
        state.suppressCursorScroll = false
        state.isRenderingHighlight = false

        editorBox:SetFocus()
        SyncGeometry()
        ScheduleDebouncedSave()
    end

    local function RefreshAutocomplete()
        if
            not editorBox:HasFocus()
            or IsEditorComposing()
            or state.isRenderingHighlight
            or state.suppressTextChanged
        then
            DismissAutocomplete(false)
            return
        end
        local rawText = editorBox:GetText() or ""
        local rawCaret = editorBox:GetCursorPosition()
        local context = Autocomplete.ExtractContext(rawText, rawCaret)
        if not context then
            state.dismissedTokenKey = nil
            DismissAutocomplete(false)
            return
        end
        local tokenKey = Syntax.GetLineIndexAtByte(rawText, context.replaceStart) .. ":" .. context.replaceStart
        if state.dismissedTokenKey == tokenKey then
            return
        end
        state.dismissedTokenKey = nil

        local candidates = Autocomplete.GetCandidates(context.query, context.prefix, nil, rawText)
        if #candidates == 0 then
            DismissAutocomplete(false)
            return
        end

        state.autocompleteContext = context
        if not autocompletePopup then
            autocompletePopup = AutocompletePopup.Create(CommitAutocompleteCandidate)
        end
        local _, fontSize = editorBox:GetFont()
        local lineHeight = math.max(state.lastCursorHeight or 0, (fontSize or 13) + 4, 18)
        local visX = state.lastCursorX + CFG.TEXT_INSET
        local visTopY = state.lastCursorY - CFG.TEXT_INSET + (editorScroll:GetVerticalScroll() or 0)
        autocompletePopup:ShowCandidates(candidates, editorScroll, visX, visTopY, lineHeight)
    end

    local function ScrollByDelta(delta)
        local range = editorScroll:GetVerticalScrollRange() or 0
        if range <= 0 then
            return
        end
        local nextScroll = (editorScroll:GetVerticalScroll() or 0) - delta * CFG.WHEEL_STEP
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
        if state.enabled then
            editorBox:SetFocus()
        end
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
            state.mouseDragStartCaret = nil
            state.mouseDragMoved = false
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
        if not autocompletePopup or not autocompletePopup:IsPopupShown() or not state.autocompleteContext then
            return
        end
        if key == "UP" then
            state.pendingArrowCaret = state.autocompleteContext.replaceEnd
            autocompletePopup:SelectOffset(-1)
            self:SetCursorPosition(state.pendingArrowCaret)
        elseif key == "DOWN" then
            state.pendingArrowCaret = state.autocompleteContext.replaceEnd
            autocompletePopup:SelectOffset(1)
            self:SetCursorPosition(state.pendingArrowCaret)
        end
    end)

    local function FinishFocusLost()
        CancelFocusLostTimer()
        editorSurface:SetBackdropBorderColor(Widgets.UnpackColor(Colors.Border.DEFAULT))
        DetachHighlightUpdate()
        DismissAutocomplete(false)
        state.dismissedTokenKey = nil
        state.mouseDragStartCaret = nil
        state.mouseDragMoved = false
        local lineToNormalize = state.activeEditLine or state.pendingNormalizeLine
        state.activeEditLine = nil
        state.pendingNormalizeLine = nil
        if not IsEditorComposing() then
            ApplySyntaxHighlight(nil, lineToNormalize)
        end
        FlushPendingSave()
    end

    editorBox:SetScript("OnEditFocusGained", function(self)
        CancelFocusLostTimer()
        editorSurface:SetBackdropBorderColor(Widgets.UnpackColor(Colors.Accent.MENU))
        state.mouseDragStartCaret = nil
        state.mouseDragMoved = false
        local rawText = self:GetText() or ""
        state.activeEditLine = Syntax.GetLineIndexAtByte(rawText, self:GetCursorPosition())
        ScheduleHighlight(0)
    end)
    editorBox:SetScript("OnEditFocusLost", function()
        if autocompletePopup and autocompletePopup:IsPopupShown() and autocompletePopup:IsMouseOver() then
            CancelFocusLostTimer()
            state.focusLostTimer = Timer.NewTimer(0, function()
                state.focusLostTimer = nil
                if editorBox:HasFocus() then
                    return
                end
                FinishFocusLost()
            end)
            return
        end
        FinishFocusLost()
    end)
    editorBox:SetScript("OnCursorChanged", function(self, x, y, _, height)
        if state.pendingArrowCaret ~= nil then
            local restoreCaret = state.pendingArrowCaret
            state.pendingArrowCaret = nil
            if self:GetCursorPosition() ~= restoreCaret then
                self:SetCursorPosition(restoreCaret)
            end
            return
        end
        state.lastCursorX = x or 0
        state.lastCursorY = y or 0
        state.lastCursorHeight = height or 16
        if not state.suppressCursorScroll then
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
        if state.isRenderingHighlight or state.suppressTextChanged or not self:HasFocus() then
            return
        end
        local rawText = self:GetText() or ""
        local rawCaret = self:GetCursorPosition()
        if IsMouseButtonDown("LeftButton") then
            if state.mouseDragStartCaret == nil then
                state.mouseDragStartCaret = rawCaret
            elseif rawCaret ~= state.mouseDragStartCaret then
                state.mouseDragMoved = true
                DetachHighlightUpdate()
                DismissAutocomplete(false)
            end
        else
            state.mouseDragStartCaret = nil
            state.mouseDragMoved = false
        end
        local nextLine = Syntax.GetLineIndexAtByte(rawText, rawCaret)
        if state.activeEditLine and nextLine ~= state.activeEditLine then
            state.pendingNormalizeLine = state.activeEditLine
            state.activeEditLine = nextLine
            if not state.mouseDragMoved then
                ScheduleHighlight(0)
            end
        elseif not state.activeEditLine then
            state.activeEditLine = nextLine
        end
        if not state.mouseDragMoved then
            RefreshAutocomplete()
        end
    end)
    editorBox:SetScript("OnTextChanged", function(self, userInput)
        if state.isRenderingHighlight then
            return
        end
        SyncGeometry()
        if not userInput or state.suppressTextChanged then
            return
        end
        state.pendingArrowCaret = nil
        state.dismissedTokenKey = nil
        state.mouseDragStartCaret = nil
        state.mouseDragMoved = false
        ScheduleDebouncedSave()

        local rawText = self:GetText() or ""
        local rawCaret = self:GetCursorPosition()
        local nextLine = Syntax.GetLineIndexAtByte(rawText, rawCaret)
        if state.activeEditLine and nextLine ~= state.activeEditLine then
            state.pendingNormalizeLine = state.activeEditLine
            state.activeEditLine = nextLine
            ScheduleHighlight(0)
        else
            state.activeEditLine = nextLine
            local delay = ShouldHighlightImmediately(rawText, rawCaret) and 0 or CFG.HIGHLIGHT_DEBOUNCE_SECONDS
            ScheduleHighlight(delay)
        end
        RefreshAutocomplete()
    end)

    editorScroll:HookScript("OnSizeChanged", SyncGeometry)

    ---@type TacticalNoteEditor
    local instance = {}

    instance.LoadText = function(_, rawText, enabled, encounterID)
        state.enabled = enabled == true
        state.encounterID = type(encounterID) == "number" and encounterID or 0
        DetachHighlightUpdate()
        DismissAutocomplete(false)
        state.dismissedTokenKey = nil
        state.pendingNormalizeLine = nil

        if state.enabled then
            editorBox:Enable()
        else
            editorBox:ClearFocus()
            editorBox:Disable()
        end

        state.suppressTextChanged = true
        local rendered = Syntax.RenderText(rawText or "", nil, nil, state.encounterID)
        state.isRenderingHighlight = true
        state.suppressCursorScroll = true
        state.renderingRawText = rawText or ""
        nativeSetText(editorBox, rendered)
        nativeSetCursor(editorBox, 0)
        state.renderingRawText = nil
        state.suppressCursorScroll = false
        state.isRenderingHighlight = false
        state.suppressTextChanged = false
        state.activeEditLine = (state.enabled and editorBox:HasFocus()) and 1 or nil
        SyncGeometry()
        editorScroll:SetVerticalScroll(0)
        state.hasPendingChanges = false
        CancelDebounceTimer()
    end

    instance.Flush = function(_)
        FlushPendingSave()
    end

    instance.FinalizeAndFlush = function(_)
        if state.activeEditLine then
            ApplySyntaxHighlight(nil, state.activeEditLine)
            state.activeEditLine = nil
        end
        FlushPendingSave()
    end

    instance.SyncGeometry = function(_)
        SyncGeometry()
    end

    instance.OnShow = function(_)
        if not state.isRenderingHighlight and not IsEditorComposing() then
            ScheduleHighlight(0)
        end
    end

    instance.OnHide = function(_)
        CancelFocusLostTimer()
        DetachHighlightUpdate()
        DismissAutocomplete(false)
        state.dismissedTokenKey = nil
        if state.activeEditLine then
            ApplySyntaxHighlight(nil, state.activeEditLine)
            state.activeEditLine = nil
        end
        state.pendingNormalizeLine = nil
        FlushPendingSave()
    end

    instance.OnRosterChanged = function(_)
        if editorBox:IsVisible() and not state.isRenderingHighlight and not IsEditorComposing() then
            ScheduleHighlight(0)
            if autocompletePopup and autocompletePopup:IsPopupShown() then
                RefreshAutocomplete()
            end
        end
    end

    instance.JumpToByte = function(_, rawBytePos)
        if not state.enabled then
            return
        end
        DismissAutocomplete(false)
        editorBox:SetFocus()
        editorBox:SetCursorPosition(math.max(0, tonumber(rawBytePos) or 0))
    end

    return instance
end
