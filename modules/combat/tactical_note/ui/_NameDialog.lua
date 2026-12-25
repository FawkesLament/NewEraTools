-- Tactical Note modal dialog for naming a newly created or renamed plan.
local _, ns = ...
local L = ns.L
local Theme = ns.Theme
local Layout = ns.Layout
local Widgets = ns.Widgets

local Colors = Theme.Colors
local Fonts = Theme.Fonts
local Sizes = Theme.Sizes
local Spacing = Theme.Spacing

local Internals = ns.Modules.Internals("TacticalNote")

local NameDialog = {}
Internals.NameDialog = NameDialog

local DIALOG_WIDTH = 280
local DIALOG_STRATA = "DIALOG"
local MAX_NAME_LETTERS = 48

---@class TacticalNoteNameDialog
---@field Open fun(self: TacticalNoteNameDialog, title: string, initialText: string, onConfirm: fun(name: string))
---@field Close fun(self: TacticalNoteNameDialog)

---Creates a reusable modal input dialog for creating or renaming a tactical note plan.
---@return TacticalNoteNameDialog
function NameDialog.Create()
    local currentConfirm = nil

    local catcher = CreateFrame("Button", nil, UIParent)
    catcher:SetFrameStrata(DIALOG_STRATA)
    catcher:SetAllPoints()
    catcher:EnableMouse(true)
    catcher:Hide()

    local frame = Widgets.CreateSurface(
        UIParent,
        Colors.Surface.CARD,
        Colors.Accent.MENU,
        ns.ADDON_NAME .. "TacticalNoteNameDialog"
    )
    frame:SetFrameStrata(DIALOG_STRATA)
    frame:SetFrameLevel(catcher:GetFrameLevel() + 2)
    frame:SetWidth(DIALOG_WIDTH)
    frame:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
    frame:EnableMouse(true)
    frame:Hide()

    local stack = Layout.Stack(frame, {
        paddingX = Spacing.LARGE,
        paddingY = Spacing.LARGE,
        spacing = Spacing.MEDIUM,
    })

    local titleRow = stack:AddRow(Sizes.CONTROL_HEIGHT)
    local titleLabel = Widgets.CreateLabel(titleRow, Fonts.SUBTITLE, "")
    titleLabel:SetJustifyH("LEFT")
    titleLabel:SetWordWrap(false)
    titleLabel:SetPoint("LEFT", titleRow, "LEFT")
    titleLabel:SetPoint("RIGHT", titleRow, "RIGHT", -Sizes.CLOSE_BUTTON, 0)

    local function Close()
        currentConfirm = nil
        frame:Hide()
        catcher:Hide()
    end

    local closeBtn = Widgets.CreateCloseButton(titleRow, Close)
    closeBtn:SetPoint("RIGHT", titleRow, "RIGHT")

    local inputRow = stack:AddRow(Sizes.INPUT_HEIGHT)
    local nameLabel = Widgets.CreateLabel(inputRow, Fonts.BODY, L.TACTICAL_NOTE_DIALOG_NAME_LABEL)
    nameLabel:SetJustifyH("LEFT")
    nameLabel:SetWordWrap(false)
    nameLabel:SetPoint("LEFT", inputRow, "LEFT")

    local nameBox = Widgets.CreateTextBox(inputRow, 160, MAX_NAME_LETTERS)
    nameBox:SetPoint("LEFT", nameLabel, "RIGHT", Spacing.MEDIUM, 0)
    nameBox:SetPoint("RIGHT", inputRow, "RIGHT")

    local buttonRow = stack:AddRow(Sizes.CONTROL_HEIGHT)

    local function Confirm()
        local trimmed = (nameBox:GetText() or ""):match("^%s*(.-)%s*$")
        if trimmed == "" then
            nameBox:SetFocus()
            return
        end
        local callback = currentConfirm
        Close()
        if callback then
            callback(trimmed)
        end
    end

    local confirmBtn = Widgets.CreateButton(buttonRow, L.TACTICAL_NOTE_DIALOG_CONFIRM, Confirm, "primary")
    confirmBtn:SetPoint("RIGHT", buttonRow, "RIGHT")

    local cancelBtn = Widgets.CreateButton(buttonRow, L.TACTICAL_NOTE_DIALOG_CANCEL, Close, "secondary")
    cancelBtn:SetPoint("RIGHT", confirmBtn, "LEFT", -Spacing.SMALL, 0)

    nameBox:SetScript("OnEnterPressed", Confirm)
    nameBox:SetScript("OnEscapePressed", Close)
    catcher:SetScript("OnClick", Close)

    frame:SetHeight(stack:GetHeight())

    ---@type TacticalNoteNameDialog
    local instance = {}

    instance.Open = function(_, title, initialText, onConfirm)
        currentConfirm = onConfirm
        local panelScale = (ns.MainPanel and ns.MainPanel.GetScale and ns.MainPanel.GetScale()) or 1
        frame:SetScale(panelScale)
        titleLabel:SetText(title or "")
        nameBox:SetText(initialText or "")
        catcher:Show()
        frame:Show()
        frame:Raise()
        nameBox:SetFocus()
        nameBox:HighlightText()
    end

    instance.Close = function(_)
        Close()
    end

    return instance
end
