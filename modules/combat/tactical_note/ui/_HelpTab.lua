-- Tactical Note help tab: progressive, example-driven guide for `{time:...}` blocks and `@`-tag audience rules.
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
    EXAMPLE_GAP = Spacing.SMALL,
    ITEM_SPACING = Spacing.LARGE,
}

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

---@alias HelpTabLayoutFn fun(contentWidth: number)

---@param cardStack LayoutStack
---@param text string
---@param bg table
---@param border table
---@param font string
---@param color table|nil
---@param padX number
---@param padY number
---@return HelpTabLayoutFn
local function AddNoticeBox(cardStack, text, bg, border, font, color, padX, padY)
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
    return function(contentWidth)
        local textWidth = math.max(contentWidth - padX * 2, 80)
        label:SetWidth(textWidth)
        local textHeight = math.max(math.ceil(label:GetStringHeight()), 14)
        cardStack:SetEntryHeight(box, textHeight + padY * 2)
    end
end

---@param cardStack LayoutStack
---@param caption string
---@param code string
---@return HelpTabLayoutFn
local function AddExample(cardStack, caption, code)
    local row = cardStack:AddRow(40)
    local captionLabel = Widgets.CreateLabel(row, Fonts.SMALL_MUTED, caption)
    captionLabel:SetTextColor(Widgets.UnpackColor(Colors.Text.BODY))
    captionLabel:SetJustifyH("LEFT")
    captionLabel:SetWordWrap(true)
    captionLabel:SetSpacing(CFG.LINE_SPACING)
    captionLabel:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
    captionLabel:SetPoint("TOPRIGHT", row, "TOPRIGHT", 0, 0)

    local codeBox = Widgets.CreateSurface(row, Colors.Surface.WELL, Colors.Border.HAIRLINE)
    codeBox:SetPoint("TOPLEFT", captionLabel, "BOTTOMLEFT", 0, -CFG.EXAMPLE_GAP)
    codeBox:SetPoint("TOPRIGHT", captionLabel, "BOTTOMRIGHT", 0, -CFG.EXAMPLE_GAP)

    local codeLabel = Widgets.CreateLabel(
        codeBox,
        Fonts.BODY,
        Syntax.RenderText(code, nil, ResolveExamplePlayerColor)
    )
    codeLabel:SetTextColor(Widgets.UnpackColor(Colors.Text.BODY))
    codeLabel:SetJustifyH("LEFT")
    codeLabel:SetWordWrap(true)
    codeLabel:SetSpacing(CFG.LINE_SPACING)
    codeLabel:SetPoint("TOPLEFT", codeBox, "TOPLEFT", CFG.CODE_PAD_X, -CFG.CODE_PAD_Y)
    codeLabel:SetPoint("TOPRIGHT", codeBox, "TOPRIGHT", -CFG.CODE_PAD_X, -CFG.CODE_PAD_Y)

    return function(contentWidth)
        captionLabel:SetWidth(contentWidth)
        local captionHeight = math.max(math.ceil(captionLabel:GetStringHeight()), 14)
        local codeWidth = math.max(contentWidth - CFG.CODE_PAD_X * 2, 80)
        codeLabel:SetWidth(codeWidth)
        local codeTextHeight = math.max(math.ceil(codeLabel:GetStringHeight()), 14)
        local codeBoxHeight = codeTextHeight + CFG.CODE_PAD_Y * 2
        codeBox:SetHeight(codeBoxHeight)
        cardStack:SetEntryHeight(row, captionHeight + CFG.EXAMPLE_GAP + codeBoxHeight)
    end
end

---@param stack LayoutStack
---@param title string
---@param buildItems fun(cardStack: LayoutStack): HelpTabLayoutFn[]
---@return { card: FeatureSection, cardStack: LayoutStack, layoutFns: HelpTabLayoutFn[] }
local function CreateCard(stack, title, buildItems)
    local card = FeatureSection.Create(stack, {
        title = title,
        toggle = false,
    })
    local cardStack = Layout.Stack(card.content, {
        paddingX = 0,
        paddingY = 0,
        spacing = CFG.ITEM_SPACING,
    })
    return {
        card = card,
        cardStack = cardStack,
        layoutFns = buildItems(cardStack),
    }
end

---Builds the Help tab inside `container` using FeatureSection cards and progressive syntax-colored examples.
---@param container Frame
---@param opts { noticeBg: table, noticeBorder: table, onHeightChanged: (fun())|nil }
---@return TacticalNoteHelpTab
function HelpTab.Build(container, opts)
    local onHeightChanged = opts and opts.onHeightChanged or nil
    local stack = Layout.Stack(container, {
        paddingX = 0,
        paddingY = Spacing.SMALL,
        spacing = Spacing.MEDIUM,
    })

    local cards = {
        -- Card 1: Basics (time + audience targeting).
        CreateCard(stack, L.TACTICAL_NOTE_HELP_BASIC_TITLE, function(cardStack)
            return {
                AddNoticeBox(
                    cardStack,
                    L.TACTICAL_NOTE_HELP_AUDIENCE_SCOPE_NOTE,
                    opts.noticeBg,
                    opts.noticeBorder,
                    Fonts.SMALL_MUTED,
                    Colors.Status.WARNING,
                    CFG.NOTICE_PAD_X,
                    CFG.NOTICE_PAD_Y
                ),
                AddExample(cardStack, L.TACTICAL_NOTE_HELP_EX_ALL_DESC, L.TACTICAL_NOTE_HELP_EX_ALL_CODE),
                AddExample(cardStack, L.TACTICAL_NOTE_HELP_EX_PLAYERS_DESC, L.TACTICAL_NOTE_HELP_EX_PLAYERS_CODE),
                AddExample(cardStack, L.TACTICAL_NOTE_HELP_EX_ROLES_DESC, L.TACTICAL_NOTE_HELP_EX_ROLES_CODE),
                AddExample(cardStack, L.TACTICAL_NOTE_HELP_EX_EXCLUDE_DESC, L.TACTICAL_NOTE_HELP_EX_EXCLUDE_CODE),
                AddExample(cardStack, L.TACTICAL_NOTE_HELP_EX_SEGMENTS_DESC, L.TACTICAL_NOTE_HELP_EX_SEGMENTS_CODE),
            }
        end),

        -- Card 2: Advanced timing (phases, lead time, voice countdown).
        CreateCard(stack, L.TACTICAL_NOTE_HELP_TIMING_TITLE, function(cardStack)
            return {
                AddExample(cardStack, L.TACTICAL_NOTE_HELP_EX_PHASE_DESC, L.TACTICAL_NOTE_HELP_EX_PHASE_CODE),
                AddExample(
                    cardStack,
                    L.TACTICAL_NOTE_HELP_EX_PHASE_PERSIST_DESC,
                    L.TACTICAL_NOTE_HELP_EX_PHASE_PERSIST_CODE
                ),
                AddExample(cardStack, L.TACTICAL_NOTE_HELP_EX_LEAD_DESC, L.TACTICAL_NOTE_HELP_EX_LEAD_CODE),
                AddExample(cardStack, L.TACTICAL_NOTE_HELP_EX_COUNTDOWN_DESC, L.TACTICAL_NOTE_HELP_EX_COUNTDOWN_CODE),
            }
        end),

        -- Card 3: Organization & reuse (aliases and comments).
        CreateCard(stack, L.TACTICAL_NOTE_HELP_ORG_TITLE, function(cardStack)
            return {
                AddExample(cardStack, L.TACTICAL_NOTE_HELP_EX_ALIAS_DESC, L.TACTICAL_NOTE_HELP_EX_ALIAS_CODE),
                AddExample(cardStack, L.TACTICAL_NOTE_HELP_EX_COMMENT_DESC, L.TACTICAL_NOTE_HELP_EX_COMMENT_CODE),
            }
        end),
    }

    local function Relayout(containerWidth)
        local contentWidth = math.max(containerWidth - Spacing.LARGE * 2, 120)
        stack:BeginUpdate()
        for _, item in ipairs(cards) do
            item.cardStack:BeginUpdate()
            for _, layoutFn in ipairs(item.layoutFns) do
                layoutFn(contentWidth)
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
