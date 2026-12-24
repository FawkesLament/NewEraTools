-- Tactical Note @-tag autocomplete popup: cursor-anchored virtualized candidate list for the editor.
local _, ns = ...
local Theme = ns.Theme
local Widgets = ns.Widgets
local Internals = ns.Modules.Internals("TacticalNote")

local Colors = Theme.Colors
local Fonts = Theme.Fonts
local Sizes = Theme.Sizes
local Spacing = Theme.Spacing

local AutocompletePopup = {}
Internals.AutocompletePopup = AutocompletePopup

local POPUP_WIDTH = 224
local ROW_HEIGHT = Sizes.CONTROL_HEIGHT
local MAX_VISIBLE_ROWS = 8
local POPUP_STRATA = "TOOLTIP"
local ROW_PAD_X = Spacing.MEDIUM
local ACCENT_BAR_WIDTH = 2
local SELECTED_BG = Theme.WithAlpha(Colors.Accent.MENU, 0.22)
local CURSOR_GAP = 6
local SCREEN_EDGE_MARGIN = 4

---@class TacticalNoteAutocompletePopup: Frame
---@field ShowCandidates fun(self: Frame, list: table[], anchor: Frame, x: number, y: number, h: number)
---@field SelectOffset fun(self: Frame, delta: integer)
---@field GetSelectedCandidate fun(self: Frame): TacticalNoteAutocompleteCandidate|nil
---@field HidePopup fun(self: Frame)
---@field IsPopupShown fun(self: Frame): boolean

---Creates a reusable cursor-anchored autocomplete popup frame.
---@param onSelect fun(candidate: TacticalNoteAutocompleteCandidate)
---@return TacticalNoteAutocompletePopup
function AutocompletePopup.Create(onSelect)
    local surface = Widgets.CreateSurface(UIParent, Colors.Surface.RAISED, Colors.Border.CARD)
    local popup = surface --[[@as TacticalNoteAutocompletePopup]]
    popup:SetFrameStrata(POPUP_STRATA)
    popup:SetWidth(POPUP_WIDTH)
    popup:EnableMouse(true)
    popup:EnableMouseWheel(true)
    popup:Hide()

    local candidates = {}
    local selectedIndex = 1
    local scrollOffset = 0
    local rows = {}

    local function RenderRows()
        local total = #candidates
        local visibleCount = math.min(total, MAX_VISIBLE_ROWS)
        local maxOffset = math.max(total - visibleCount, 0)
        scrollOffset = math.max(0, math.min(scrollOffset, maxOffset))

        for slot = 1, MAX_VISIBLE_ROWS do
            local row = rows[slot]
            if slot <= visibleCount then
                local itemIndex = scrollOffset + slot
                local item = candidates[itemIndex]
                row.itemIndex = itemIndex
                row.label:SetText(item.displayText)
                row.label:SetTextColor(item.r, item.g, item.b, 1)
                row.badge:SetText(item.badge or "")

                local isSelected = itemIndex == selectedIndex
                if isSelected then
                    row.bg:SetColorTexture(Widgets.UnpackColor(SELECTED_BG))
                    row.bg:Show()
                    row.accent:Show()
                else
                    row.bg:Hide()
                    row.accent:Hide()
                end
                row:Show()
            elseif row then
                row.itemIndex = nil
                row:Hide()
            end
        end
    end

    local function EnsureRows(count)
        for slot = #rows + 1, count do
            local row = CreateFrame("Button", nil, popup)
            row:SetHeight(ROW_HEIGHT)
            row:SetPoint("TOPLEFT", popup, "TOPLEFT", Sizes.BORDER, -Sizes.BORDER - (slot - 1) * ROW_HEIGHT)
            row:SetPoint("TOPRIGHT", popup, "TOPRIGHT", -Sizes.BORDER, -Sizes.BORDER - (slot - 1) * ROW_HEIGHT)

            local bg = row:CreateTexture(nil, "BACKGROUND")
            bg:SetAllPoints()
            bg:Hide()
            row.bg = bg

            local accent = row:CreateTexture(nil, "ARTWORK")
            accent:SetWidth(ACCENT_BAR_WIDTH)
            accent:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
            accent:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 0)
            accent:SetColorTexture(Widgets.UnpackColor(Colors.Accent.MENU))
            accent:Hide()
            row.accent = accent

            local badge = Widgets.CreateLabel(row, Fonts.SMALL_MUTED, "")
            badge:SetJustifyH("RIGHT")
            badge:SetWordWrap(false)
            badge:SetPoint("RIGHT", row, "RIGHT", -ROW_PAD_X, 0)
            row.badge = badge

            local label = Widgets.CreateLabel(row, Fonts.BODY, "")
            label:SetJustifyH("LEFT")
            label:SetWordWrap(false)
            label:SetPoint("LEFT", row, "LEFT", ROW_PAD_X, 0)
            label:SetPoint("RIGHT", badge, "LEFT", -Spacing.SMALL, 0)
            row.label = label

            row:SetScript("OnEnter", function(self)
                if self.itemIndex and self.itemIndex ~= selectedIndex then
                    selectedIndex = self.itemIndex
                    RenderRows()
                end
            end)
            -- Use OnMouseDown so selection commits before EditBox loses focus.
            row:SetScript("OnMouseDown", function(self, button)
                if button ~= "LeftButton" or not self.itemIndex then
                    return
                end
                selectedIndex = self.itemIndex
                local item = candidates[selectedIndex]
                if item and onSelect then
                    onSelect(item)
                end
            end)

            rows[slot] = row
        end
    end

    popup:SetScript("OnMouseWheel", function(_, delta)
        local total = #candidates
        if total <= MAX_VISIBLE_ROWS then
            return
        end
        local maxOffset = total - MAX_VISIBLE_ROWS
        scrollOffset = math.max(0, math.min(scrollOffset - delta, maxOffset))
        RenderRows()
    end)

    function popup:ShowCandidates(nextCandidates, anchorFrame, cursorX, cursorY, cursorHeight)
        if type(nextCandidates) ~= "table" or #nextCandidates == 0 then
            self:HidePopup()
            return
        end

        local previousSelected = candidates[selectedIndex]
        local previousValue = previousSelected and previousSelected.displayText or nil
        candidates = nextCandidates

        local nextSelected = 1
        if previousValue then
            for index, item in ipairs(candidates) do
                if item.displayText == previousValue then
                    nextSelected = index
                    break
                end
            end
        end
        selectedIndex = nextSelected

        local visibleCount = math.min(#candidates, MAX_VISIBLE_ROWS)
        EnsureRows(visibleCount)
        if selectedIndex <= scrollOffset then
            scrollOffset = selectedIndex - 1
        elseif selectedIndex > scrollOffset + visibleCount then
            scrollOffset = selectedIndex - visibleCount
        end

        local popupHeight = visibleCount * ROW_HEIGHT + 2 * Sizes.BORDER
        self:SetHeight(popupHeight)
        RenderRows()

        local uiScale = UIParent:GetEffectiveScale()
        local anchorScale = anchorFrame and anchorFrame:GetEffectiveScale()
        if uiScale and uiScale > 0 and anchorScale and anchorScale > 0 then
            self:SetScale(anchorScale / uiScale)
        end

        local scrollWidth = (anchorFrame and anchorFrame:GetWidth()) or POPUP_WIDTH
        local clampedX = math.max(0, math.min(cursorX or 0, math.max(scrollWidth - POPUP_WIDTH, 0)))
        local lineHeight = math.max(cursorHeight or 18, 16)
        local visTopY = cursorY or 0
        local belowY = visTopY - lineHeight - CURSOR_GAP

        local anchorTop = anchorFrame and anchorFrame:GetTop()
        local overflowsScreenBottom = anchorTop ~= nil and (anchorTop + belowY - popupHeight) < SCREEN_EDGE_MARGIN

        self:ClearAllPoints()
        if overflowsScreenBottom then
            self:SetPoint("BOTTOMLEFT", anchorFrame, "TOPLEFT", clampedX, visTopY + CURSOR_GAP)
        else
            self:SetPoint("TOPLEFT", anchorFrame, "TOPLEFT", clampedX, belowY)
        end

        self:SetFrameStrata(POPUP_STRATA)
        self:Show()
        self:Raise()
    end

    popup.SelectOffset = function(_, delta)
        local total = #candidates
        if total == 0 then
            return
        end
        selectedIndex = ((selectedIndex - 1 + delta) % total) + 1
        local visibleCount = math.min(total, MAX_VISIBLE_ROWS)
        if selectedIndex <= scrollOffset then
            scrollOffset = selectedIndex - 1
        elseif selectedIndex > scrollOffset + visibleCount then
            scrollOffset = selectedIndex - visibleCount
        end
        RenderRows()
    end

    popup.GetSelectedCandidate = function(_)
        return candidates[selectedIndex]
    end

    function popup:HidePopup()
        candidates = {}
        selectedIndex = 1
        scrollOffset = 0
        self:Hide()
    end

    function popup:IsPopupShown()
        return self:IsShown() == true
    end

    return popup
end
