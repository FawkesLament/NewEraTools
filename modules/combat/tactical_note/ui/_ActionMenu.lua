-- Tactical Note compact popup menu for secondary plan actions (Rename, Duplicate, Delete).
local _, ns = ...
local Theme = ns.Theme
local Widgets = ns.Widgets

local Colors = Theme.Colors
local Fonts = Theme.Fonts
local Sizes = Theme.Sizes
local Spacing = Theme.Spacing

local Internals = ns.Modules.Internals("TacticalNote")

local ActionMenu = {}
Internals.ActionMenu = ActionMenu

local MENU_STRATA = "TOOLTIP"
local MIN_MENU_WIDTH = 116
local ITEM_HEIGHT = Sizes.CONTROL_HEIGHT

---@class TacticalNoteActionMenuItem
---@field text string
---@field danger boolean|nil
---@field onClick fun()

---@class TacticalNoteActionMenu
---@field Toggle fun(self: TacticalNoteActionMenu, anchor: Frame, items: TacticalNoteActionMenuItem[])
---@field Close fun(self: TacticalNoteActionMenu)

---Creates a lightweight dropdown action menu anchored below a trigger button.
---@return TacticalNoteActionMenu
function ActionMenu.Create()
    local menu = nil
    local catcher = nil

    local function Close()
        if menu then
            menu:Hide()
        end
        if catcher then
            catcher:Hide()
        end
    end

    local function DiscardMenu()
        Close()
        if menu then
            menu:SetParent(nil)
            menu = nil
        end
    end

    ---@type TacticalNoteActionMenu
    local instance = {}

    instance.Close = function(_)
        Close()
    end

    instance.Toggle = function(_, anchor, items)
        if menu and menu:IsShown() then
            Close()
            return
        end
        DiscardMenu()
        if not items or #items == 0 then
            return
        end

        if not catcher then
            catcher = CreateFrame("Button", nil, UIParent)
            catcher:SetFrameStrata(MENU_STRATA)
            catcher:SetAllPoints()
            catcher:EnableMouse(true)
            catcher:EnableMouseWheel(true)
            catcher:SetScript("OnMouseWheel", function() end)
            catcher:SetScript("OnClick", Close)
            catcher:Hide()
        end

        menu = Widgets.CreateSurface(UIParent, Colors.Surface.RAISED, Colors.Border.DEFAULT)
        menu:SetFrameStrata(MENU_STRATA)
        menu:SetFrameLevel(catcher:GetFrameLevel() + 1)
        menu:EnableMouse(true)

        local defaultColor = (Theme.FontStyles[Fonts.SUBTITLE] and Theme.FontStyles[Fonts.SUBTITLE].color)
            or Colors.Text.HEADING
        local maxTextWidth = 0
        local rowButtons = {}

        for index, item in ipairs(items) do
            local btn = CreateFrame("Button", nil, menu)
            btn:SetHeight(ITEM_HEIGHT)
            btn:SetPoint("TOPLEFT", menu, "TOPLEFT", Sizes.BORDER, -(Sizes.BORDER + (index - 1) * ITEM_HEIGHT))

            local hoverBg = btn:CreateTexture(nil, "BACKGROUND")
            hoverBg:SetAllPoints()
            hoverBg:SetColorTexture(Widgets.UnpackColor(Colors.Surface.HOVER))
            hoverBg:Hide()

            local label = Widgets.CreateLabel(btn, Fonts.SUBTITLE, item.text)
            label:SetJustifyH("LEFT")
            label:SetWordWrap(false)
            label:SetPoint("LEFT", btn, "LEFT", Spacing.MEDIUM, 0)
            label:SetPoint("RIGHT", btn, "RIGHT", -Spacing.MEDIUM, 0)
            local baseColor = item.danger and Colors.Status.DANGER or defaultColor
            label:SetTextColor(Widgets.UnpackColor(baseColor))

            maxTextWidth = math.max(maxTextWidth, label:GetStringWidth())

            btn:SetScript("OnEnter", function()
                hoverBg:Show()
                if not item.danger then
                    label:SetTextColor(Widgets.UnpackColor(Colors.Text.PRIMARY))
                end
            end)
            btn:SetScript("OnLeave", function()
                hoverBg:Hide()
                label:SetTextColor(Widgets.UnpackColor(baseColor))
            end)
            btn:SetScript("OnClick", function()
                Close()
                item.onClick()
            end)
            rowButtons[index] = btn
        end

        local width = math.max(maxTextWidth + Spacing.MEDIUM * 2 + Sizes.BORDER * 2, MIN_MENU_WIDTH)
        local height = #items * ITEM_HEIGHT + Sizes.BORDER * 2
        menu:SetSize(width, height)
        for _, btn in ipairs(rowButtons) do
            btn:SetWidth(width - Sizes.BORDER * 2)
        end

        local uiScale = UIParent:GetEffectiveScale()
        if uiScale and uiScale > 0 then
            menu:SetScale(anchor:GetEffectiveScale() / uiScale)
        end
        menu:ClearAllPoints()
        menu:SetPoint("TOPRIGHT", anchor, "BOTTOMRIGHT", 0, -Spacing.TINY)

        catcher:Show()
        catcher:SetFrameStrata(MENU_STRATA)
        catcher:Raise()
        menu:Show()
        menu:SetFrameStrata(MENU_STRATA)
        menu:Raise()
    end

    return instance
end
