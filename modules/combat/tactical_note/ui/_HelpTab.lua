-- Tactical Note help tab: concise syntax reference for `{time:...}` blocks and `@`-tag audience rules.
local _, ns = ...
local L = ns.L
local Theme = ns.Theme
local FeatureSection = ns.FeatureSection
local Layout = ns.Layout
local Widgets = ns.Widgets

local Colors = Theme.Colors
local Fonts = Theme.Fonts
local Spacing = Theme.Spacing

local Internals = ns.Modules.Internals("TacticalNote")
local Syntax = Internals.Syntax

local HelpTab = {}
Internals.HelpTab = HelpTab

local CFG = {
    CODE_PAD_X = Spacing.MEDIUM,
    CODE_PAD_Y = Spacing.SMALL,
    NOTICE_PAD_X = Spacing.MEDIUM,
    NOTICE_PAD_Y = Spacing.SMALL,
    LINE_SPACING = 5,
    PARAGRAPH_SPACING = Spacing.MEDIUM,
}

local NOTICE_BG = Theme.Mix(Colors.Surface.WELL, Colors.Status.WARNING, 0.12)
local NOTICE_BORDER = Theme.WithAlpha(Colors.Status.WARNING, 0.45)

-- Sample player class colors used only to render the syntax-highlighted examples without offline warnings.
local EXAMPLE_PLAYER_COLORS = {
    ["蓝蓝的浅风"] = "f48cba", -- Paladin
    ["薄荷味的糖"] = "c41e3a", -- Death Knight
    ["猫小小"] = "ff7c0a", -- Druid
    alice = "3fc7eb",
    bob = "c79c6e",
    charlie = "ff7c0a",
}

---@param playerName string
---@return string|nil
local function ResolveExamplePlayerColor(playerName)
    if type(playerName) ~= "string" then
        return nil
    end
    return EXAMPLE_PLAYER_COLORS[playerName] or EXAMPLE_PLAYER_COLORS[playerName:lower()]
end

---@class TacticalNoteHelpTab
---@field GetHeight fun(self: TacticalNoteHelpTab): number

---@param cardStack LayoutStack
---@param text string
---@param font string
---@param color table|nil
---@return { frame: Frame, label: FontString, padX: number, padY: number }
local function AddParagraph(cardStack, text, font, color)
    local row = cardStack:AddRow(16)
    local label = Widgets.CreateLabel(row, font, text)
    if color then
        label:SetTextColor(Widgets.UnpackColor(color))
    end
    label:SetJustifyH("LEFT")
    label:SetWordWrap(true)
    label:SetSpacing(CFG.LINE_SPACING)
    label:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
    label:SetPoint("TOPRIGHT", row, "TOPRIGHT", 0, 0)
    return {
        frame = row,
        label = label,
        padX = 0,
        padY = 0,
    }
end

---@param cardStack LayoutStack
---@param text string
---@param bg table
---@param border table
---@param font string
---@param color table|nil
---@param padX number
---@param padY number
---@return { frame: Frame, label: FontString, padX: number, padY: number }
local function AddBox(cardStack, text, bg, border, font, color, padX, padY)
    local box = Widgets.CreateSurface(cardStack.container, bg, border)
    cardStack:Add(box, 24)
    local label = Widgets.CreateLabel(box, font, text)
    if color then
        label:SetTextColor(Widgets.UnpackColor(color))
    end
    label:SetJustifyH("LEFT")
    label:SetWordWrap(true)
    label:SetSpacing(CFG.LINE_SPACING)
    label:SetPoint("TOPLEFT", box, "TOPLEFT", padX, -padY)
    label:SetPoint("TOPRIGHT", box, "TOPRIGHT", -padX, -padY)
    return {
        frame = box,
        label = label,
        padX = padX,
        padY = padY,
    }
end

---Builds the Help tab inside `container` using FeatureSection cards and syntax-colored examples.
---@param container Frame
---@param onHeightChanged fun()|nil
---@return TacticalNoteHelpTab
function HelpTab.Build(container, onHeightChanged)
    local stack = Layout.Stack(container, {
        paddingX = 0,
        paddingY = Spacing.SMALL,
        spacing = Spacing.MEDIUM,
    })

    ---@alias HelpTabEntry { frame: Frame, label: FontString, padX: number, padY: number }
    ---@type { card: FeatureSection, cardStack: LayoutStack, entries: HelpTabEntry[] }[]
    local cards = {}

    -- Card 1: {time:...} timeline syntax.
    do
        local card = FeatureSection.Create(stack, {
            title = L.TACTICAL_NOTE_HELP_TIME_TITLE,
            toggle = false,
        })
        local cardStack = Layout.Stack(card.content, {
            paddingX = 0,
            paddingY = 0,
            spacing = CFG.PARAGRAPH_SPACING,
        })
        local entries = {
            AddParagraph(cardStack, L.TACTICAL_NOTE_HELP_TIME_FORMAT, Fonts.SMALL_MUTED, Colors.Text.MUTED),
            AddParagraph(cardStack, L.TACTICAL_NOTE_HELP_TIME_PHASE, Fonts.SMALL_MUTED, Colors.Text.MUTED),
            AddParagraph(cardStack, L.TACTICAL_NOTE_HELP_TIME_LEAD, Fonts.SMALL_MUTED, Colors.Text.MUTED),
            AddParagraph(cardStack, L.TACTICAL_NOTE_HELP_TIME_COUNTDOWN, Fonts.SMALL_MUTED, Colors.Text.MUTED),
            AddParagraph(cardStack, L.TACTICAL_NOTE_HELP_TIME_COMMENT, Fonts.SMALL_MUTED, Colors.Text.MUTED),
            AddBox(
                cardStack,
                Syntax.RenderText(L.TACTICAL_NOTE_HELP_TIME_EXAMPLE, nil, ResolveExamplePlayerColor),
                Colors.Surface.WELL,
                Colors.Border.HAIRLINE,
                Fonts.BODY,
                Colors.Text.BODY,
                CFG.CODE_PAD_X,
                CFG.CODE_PAD_Y
            ),
        }
        cards[#cards + 1] = { card = card, cardStack = cardStack, entries = entries }
    end

    -- Card 2: @-tag audience filtering and placeholders.
    do
        local card = FeatureSection.Create(stack, {
            title = L.TACTICAL_NOTE_HELP_AUDIENCE_TITLE,
            toggle = false,
        })
        local cardStack = Layout.Stack(card.content, {
            paddingX = 0,
            paddingY = 0,
            spacing = CFG.PARAGRAPH_SPACING,
        })
        local entries = {
            AddBox(
                cardStack,
                L.TACTICAL_NOTE_HELP_AUDIENCE_SCOPE_NOTE,
                NOTICE_BG,
                NOTICE_BORDER,
                Fonts.SMALL_MUTED,
                Colors.Status.WARNING,
                CFG.NOTICE_PAD_X,
                CFG.NOTICE_PAD_Y
            ),
            AddParagraph(cardStack, L.TACTICAL_NOTE_HELP_AUDIENCE_BUILTIN, Fonts.SMALL_MUTED, Colors.Text.MUTED),
            AddParagraph(cardStack, L.TACTICAL_NOTE_HELP_AUDIENCE_EXCLUDE, Fonts.SMALL_MUTED, Colors.Text.MUTED),
            AddParagraph(cardStack, L.TACTICAL_NOTE_HELP_AUDIENCE_PLACEHOLDER, Fonts.SMALL_MUTED, Colors.Text.MUTED),
            AddBox(
                cardStack,
                Syntax.RenderText(L.TACTICAL_NOTE_HELP_AUDIENCE_EXAMPLE, nil, ResolveExamplePlayerColor),
                Colors.Surface.WELL,
                Colors.Border.HAIRLINE,
                Fonts.BODY,
                Colors.Text.BODY,
                CFG.CODE_PAD_X,
                CFG.CODE_PAD_Y
            ),
        }
        cards[#cards + 1] = { card = card, cardStack = cardStack, entries = entries }
    end

    local function Relayout(containerWidth)
        local contentWidth = math.max(containerWidth - Spacing.LARGE * 2, 120)
        stack:BeginUpdate()
        for _, item in ipairs(cards) do
            item.cardStack:BeginUpdate()
            for _, entry in ipairs(item.entries) do
                local textWidth = math.max(contentWidth - entry.padX * 2, 80)
                entry.label:SetWidth(textWidth)
                local textHeight = math.max(math.ceil(entry.label:GetStringHeight()), 14)
                item.cardStack:SetEntryHeight(entry.frame, textHeight + entry.padY * 2)
            end
            item.cardStack:EndUpdate()
            item.card:SetContentHeight(item.cardStack:GetHeight())
        end
        stack:EndUpdate()
        if onHeightChanged then
            onHeightChanged()
        end
    end

    Layout.OnWidth(container, Relayout)

    ---@type TacticalNoteHelpTab
    local instance = {}

    instance.GetHeight = function(_)
        return stack:GetHeight()
    end

    return instance
end
