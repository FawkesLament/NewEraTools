-- Tactical Note scrolling preview HUD window: pure view host and LayoutEditor integration.
local _, ns = ...
local L = ns.L
local Assets = ns.Assets
local FloatingWindow = ns.FloatingWindow
local LayoutEditor = ns.LayoutEditor
local SharedMedia = ns.SharedMedia
local Theme = ns.Theme
local Widgets = ns.Widgets
local Timer = ns.Api.Timer

local Colors = Theme.Colors
local Fonts = Theme.Fonts

local Internals = ns.Modules.Internals("TacticalNote")

local PreviewWindow = {}
Internals.PreviewWindow = PreviewWindow

---@alias TacticalNotePreviewSource "raid"|"personal"
---@alias TacticalNotePreviewMode "live"|"test"|"standby"

---@class TacticalNotePreviewRow
---@field key string
---@field source TacticalNotePreviewSource
---@field isMine boolean
---@field text string
---@field expiresAt number|nil  GetTime() timestamp in seconds (live/test; mutually exclusive with previewRemaining).
---@field previewRemaining number|nil  Static remaining seconds for edit preview (mutually exclusive with expiresAt).
---@field leadSeconds number
---@field graceSeconds number

---@class TacticalNotePreviewState
---@field mode TacticalNotePreviewMode
---@field rows TacticalNotePreviewRow[]  Pre-sorted ascending by expiresAt and pre-sliced to at most maxLines.

---@class TacticalNotePreviewWindowOptions
---@field layoutId string
---@field layoutLabel string
---@field maxLines integer
---@field appearance TacticalNotePreviewAppearance|nil
---@field isEnabled fun(): boolean  Used by LayoutEditor to decide whether this element participates in layout editing.
---@field getPosition fun(): FloatingWindowPosition
---@field setPosition fun(position: FloatingWindowPosition)
---@field getDefaultPosition fun(): FloatingWindowPosition
---@field buildEditPreviewRows (fun(maxLines: integer): TacticalNotePreviewRow[])|nil
---@field onEditModeChanged (fun(editing: boolean))|nil
---@field onStopTest (fun())|nil

---@class TacticalNotePreviewWindow
---@field Ensure fun(self: TacticalNotePreviewWindow): FloatingWindow|nil
---  No-op while IsEditing(); rows must be pre-sorted ascending by expiresAt and <= maxLines.
---@field ApplyState fun(self: TacticalNotePreviewWindow, state: TacticalNotePreviewState)
---  No-op while IsEditing(); leaving edit mode delegates re-sync via onEditModeChanged(false).
---@field Clear fun(self: TacticalNotePreviewWindow)
---@field SetMaxLines fun(self: TacticalNotePreviewWindow, maxLines: integer)
---@field SetAppearance fun(self: TacticalNotePreviewWindow, appearance: TacticalNotePreviewAppearance|nil)
---@field SetPosition fun(self: TacticalNotePreviewWindow, position: FloatingWindowPosition)
---@field IsEditing fun(self: TacticalNotePreviewWindow): boolean
---@field IsShown fun(self: TacticalNotePreviewWindow): boolean
---@field GetFrame fun(self: TacticalNotePreviewWindow): FloatingWindow|nil

local CFG = {
    WINDOW_WIDTH = 250,
    ROW_HEIGHT = 23,
    ROW_GAP = 0,
    STRIPE_WIDTH = 2,
    STRIPE_INSET_Y = 2,
    TIME_WIDTH = 30,
    TIME_PAD_LEFT = 2,
    TEXT_PAD_LEFT = 8,
    TEXT_PAD_RIGHT = 8,
    PROGRESS_HEIGHT = 2,
    TIME_FONT_SIZE = 12,
    TEXT_FONT_SIZE = 12,
    DECIMAL_THRESHOLD = 10,
    FAST_TICK_INTERVAL = 0.1,
    SLOW_TICK_INTERVAL = 0.25,
    TEST_BADGE_FONT_SIZE = 11,
    TEST_BADGE_HEIGHT = 18,
    TEST_BADGE_PAD_X = 6,
    TEST_BADGE_GAP_Y = 3,
    EXPIRED_LABEL = "NOW",
}

local function Rgb(r, g, b, a)
    return { r = r / 255, g = g / 255, b = b / 255, a = a or 1 }
end

local TIER_RAID_MINE = {
    stripe = Rgb(0xE5, 0xB8, 0x5B, 1),
    bg = Rgb(0x14, 0x16, 0x1A, 0.82),
    bgRatio = 1,
    imminentGlow = { r = 0.90, g = 0.72, b = 0.36, a = 0.10 },
    textNormal = { r = 0.82, g = 0.85, b = 0.89, a = 1 },
    textImminent = { r = 1, g = 1, b = 1, a = 1 },
    primaryTimer = true,
    bar = Rgb(0xE5, 0xB8, 0x5B, 0.82),
}

local TIER_PERSONAL = {
    stripe = Rgb(0x89, 0xB4, 0xD8, 1),
    bg = Rgb(0x12, 0x15, 0x1A, 0.76),
    bgRatio = 0.76 / 0.82,
    imminentGlow = { r = 0.54, g = 0.71, b = 0.85, a = 0.10 },
    textNormal = { r = 0.82, g = 0.85, b = 0.89, a = 1 },
    textImminent = { r = 1, g = 1, b = 1, a = 1 },
    primaryTimer = true,
    bar = Rgb(0x89, 0xB4, 0xD8, 0.82),
}

local TIER_RAID_OTHER = {
    stripe = Rgb(0xFF, 0xFF, 0xFF, 0.12),
    bg = Rgb(0x0B, 0x0D, 0x10, 0.66),
    bgRatio = 0.66 / 0.82,
    imminentGlow = nil,
    textNormal = Rgb(0xAC, 0xB3, 0xBD, 1),
    textImminent = Rgb(0xC2, 0xC8, 0xD1, 1),
    primaryTimer = false,
    bar = Rgb(0xAE, 0xB6, 0xC2, 0.45),
}

local DEFAULT_BG_OPACITY = 0.82

local TEST_BADGE_BG = Rgb(0x14, 0x16, 0x1A, 0.78)
local TEST_BADGE_BG_HOVER = Rgb(0x22, 0x26, 0x2E, 0.92)
local TEST_BADGE_TEXT = { r = 0.945, g = 0.643, b = 0.267, a = 0.9 }
local TEST_BADGE_TEXT_HOVER = { r = 1, g = 0.82, b = 0.45, a = 1 }

local DEFAULT_EDIT_ROWS = {
    {
        key = "edit:1",
        source = "raid",
        isMine = true,
        text = "@all 集合分摊",
        previewRemaining = 0,
        leadSeconds = 5,
        graceSeconds = 1.5,
    },
    {
        key = "edit:2",
        source = "raid",
        isMine = true,
        text = "@healer 团队减伤",
        previewRemaining = 3.2,
        leadSeconds = 5,
        graceSeconds = 1.5,
    },
    {
        key = "edit:3",
        source = "personal",
        isMine = true,
        text = "个人爆发药水",
        previewRemaining = 8.4,
        leadSeconds = 5,
        graceSeconds = 1.5,
    },
    {
        key = "edit:4",
        source = "raid",
        isMine = false,
        text = "@tank 换嘲",
        previewRemaining = 14,
        leadSeconds = 5,
        graceSeconds = 1.5,
    },
    {
        key = "edit:5",
        source = "raid",
        isMine = true,
        text = "@all 分散躲圈",
        previewRemaining = 24,
        leadSeconds = 5,
        graceSeconds = 1.5,
    },
    {
        key = "edit:6",
        source = "personal",
        isMine = true,
        text = "留位移准备转阶段",
        previewRemaining = 35,
        leadSeconds = 5,
        graceSeconds = 1.5,
    },
    {
        key = "edit:7",
        source = "raid",
        isMine = false,
        text = "@dps 转火小怪",
        previewRemaining = 48,
        leadSeconds = 5,
        graceSeconds = 1.5,
    },
}

---@param value any
---@return integer
local function NormalizeMaxLines(value)
    if type(value) ~= "number" or value ~= value or value < 1 then
        return 1
    end
    return math.floor(value + 0.5)
end

---@param value any
---@param fallback number
---@return number
local function PositiveNumberOr(value, fallback)
    if type(value) ~= "number" or value ~= value or value <= 0 then
        return fallback
    end
    return value
end

---@param raw TacticalNotePreviewAppearance|nil
---@return TacticalNotePreviewAppearance
local function NormalizeAppearance(raw)
    raw = type(raw) == "table" and raw or {}
    local bgOpacity = type(raw.bgOpacity) == "number" and raw.bgOpacity == raw.bgOpacity and raw.bgOpacity
        or DEFAULT_BG_OPACITY
    if bgOpacity < 0 then
        bgOpacity = 0
    elseif bgOpacity > 1 then
        bgOpacity = 1
    end
    local font = type(raw.font) == "string" and raw.font ~= "" and raw.font
        or (SharedMedia and SharedMedia.FONT_DEFAULT or "default")
    return {
        rowWidth = PositiveNumberOr(raw.rowWidth, CFG.WINDOW_WIDTH),
        rowHeight = PositiveNumberOr(raw.rowHeight, CFG.ROW_HEIGHT),
        fontSize = PositiveNumberOr(raw.fontSize, CFG.TEXT_FONT_SIZE),
        font = font,
        fontOutline = raw.fontOutline == true,
        bgOpacity = bgOpacity,
    }
end

---@param fontSize number
---@return number
local function ComputeTimeWidth(fontSize)
    return math.max(CFG.TIME_WIDTH, math.floor(fontSize * 2.5 + 0.5))
end

---@param fontId string
---@return string
local function ResolveBodyFontPath(fontId)
    return (SharedMedia and SharedMedia.ResolveFontPath(fontId)) or STANDARD_TEXT_FONT
end

---@param row table
---@param appearance TacticalNotePreviewAppearance
local function PaintRowBackground(row, appearance)
    local bg = row.tier.bg
    local alpha = math.min(1, math.max(0, appearance.bgOpacity * row.tier.bgRatio))
    row.bg:SetVertexColor(bg.r, bg.g, bg.b, alpha)
end

---@param row table
---@param parent Frame
---@param index integer
---@param appearance TacticalNotePreviewAppearance
local function ApplyRowLayoutAndStyle(row, parent, index, appearance)
    local rowHeight = appearance.rowHeight
    local offsetY = -((index - 1) * (rowHeight + CFG.ROW_GAP))
    row.frame:SetHeight(rowHeight)
    row.frame:ClearAllPoints()
    row.frame:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, offsetY)
    row.frame:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, offsetY)

    row.timeSlot:SetWidth(ComputeTimeWidth(appearance.fontSize))

    local flags = appearance.fontOutline and "OUTLINE" or ""
    local timeFontPath = DAMAGE_TEXT_FONT or STANDARD_TEXT_FONT
    row.timeText:SetFont(timeFontPath, appearance.fontSize, flags)
    row.textLabel:SetFont(ResolveBodyFontPath(appearance.font), appearance.fontSize, flags)
    PaintRowBackground(row, appearance)
end

---@param source TacticalNotePreviewSource
---@param isMine boolean
---@return table
local function ResolveTier(source, isMine)
    if source == "personal" then
        return TIER_PERSONAL
    end
    if isMine then
        return TIER_RAID_MINE
    end
    return TIER_RAID_OTHER
end

---@param tex Texture
---@param color { r: number, g: number, b: number, a: number }
local function PaintTexture(tex, color)
    tex:SetVertexColor(color.r, color.g, color.b, color.a)
end

---Matches CalloutMessage's < 10s / < 3s urgency colors, with cool silver-gray at >= 10s to separate from body text.
---@param remaining number
---@param isPrimary boolean
---@return number r
---@return number g
---@return number b
local function GetCountdownStageColor(remaining, isPrimary)
    if isPrimary then
        if remaining < 3 then
            return 1.0, 0.28, 0.28
        elseif remaining < 10 then
            return 1.0, 0.65, 0.15
        else
            return 0.62, 0.68, 0.75
        end
    else
        if remaining < 3 then
            return 0.92, 0.34, 0.34
        elseif remaining < 10 then
            return 0.90, 0.62, 0.23
        else
            return 0.55, 0.60, 0.67
        end
    end
end

---@param label FontString|nil
---@param color { r: number, g: number, b: number, a: number|nil }
local function PaintText(label, color)
    if label then
        label:SetTextColor(color.r, color.g, color.b, color.a or 1)
    end
end

---Formats countdown: "NOW" at <= 0, floored tenths below 10s, "%d" for 10s..59s, and "m:ss" at >= 60s.
---@param remaining number
---@return number displayKey
---@return string formatted
local function FormatCountdown(remaining)
    if remaining <= 0 then
        return -1, CFG.EXPIRED_LABEL
    end
    if remaining < CFG.DECIMAL_THRESHOLD then
        local tenths = math.floor(remaining * 10 + 1e-6) / 10
        return tenths, string.format("%.1f", tenths)
    end
    local whole = math.ceil(remaining)
    if whole >= 60 then
        local minutes = math.floor(whole / 60)
        local seconds = whole % 60
        return whole, string.format("%d:%02d", minutes, seconds)
    end
    return whole, string.format("%d", whole)
end

---@param count integer
---@param rowHeight number
---@return number
local function ComputeWindowHeight(count, rowHeight)
    return count * rowHeight + math.max(0, count - 1) * CFG.ROW_GAP
end

---@param maxLines integer
---@return TacticalNotePreviewRow[]
local function BuildFallbackEditRows(maxLines)
    local result = {}
    local count = math.min(maxLines, #DEFAULT_EDIT_ROWS)
    for index = 1, count do
        result[index] = DEFAULT_EDIT_ROWS[index]
    end
    return result
end

---@param parent Frame
---@param index integer
---@param appearance TacticalNotePreviewAppearance
---@return table
local function CreateRowSlot(parent, index, appearance)
    local frame = CreateFrame("Frame", nil, parent)
    frame:EnableMouse(false)
    frame:Hide()

    local bg = frame:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture(Assets.Textures.WHITE)
    bg:SetAllPoints(frame)

    local imminentGlow = frame:CreateTexture(nil, "BACKGROUND", nil, 1)
    imminentGlow:SetTexture(Assets.Textures.WHITE)
    imminentGlow:SetAllPoints(frame)
    imminentGlow:Hide()

    local stripe = frame:CreateTexture(nil, "ARTWORK")
    stripe:SetTexture(Assets.Textures.WHITE)
    stripe:SetWidth(CFG.STRIPE_WIDTH)
    stripe:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -CFG.STRIPE_INSET_Y)
    stripe:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, CFG.STRIPE_INSET_Y)

    local timeSlot = CreateFrame("Frame", nil, frame)
    timeSlot:EnableMouse(false)
    timeSlot:SetWidth(CFG.TIME_WIDTH)
    timeSlot:SetPoint("TOPLEFT", frame, "TOPLEFT", CFG.STRIPE_WIDTH + CFG.TIME_PAD_LEFT, 0)
    timeSlot:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", CFG.STRIPE_WIDTH + CFG.TIME_PAD_LEFT, 0)

    local timeFontPath = DAMAGE_TEXT_FONT or STANDARD_TEXT_FONT
    local timeText = timeSlot:CreateFontString(nil, "OVERLAY")
    timeText:SetFont(timeFontPath, CFG.TIME_FONT_SIZE, "")
    timeText:SetPoint("RIGHT", timeSlot, "RIGHT", 0, 0)
    timeText:SetJustifyH("RIGHT")
    timeText:SetJustifyV("MIDDLE")
    timeText:SetWordWrap(false)
    if timeText.SetShadowOffset then
        timeText:SetShadowOffset(1, -1)
    end
    if timeText.SetShadowColor then
        timeText:SetShadowColor(0, 0, 0, 0.8)
    end

    local textLabel = Widgets.CreateLabel(frame, Fonts.BODY, "")
    textLabel:SetFont(STANDARD_TEXT_FONT, CFG.TEXT_FONT_SIZE, "")
    textLabel:SetJustifyH("LEFT")
    textLabel:SetJustifyV("MIDDLE")
    textLabel:SetWordWrap(false)
    if textLabel.SetNonSpaceWrap then
        textLabel:SetNonSpaceWrap(false)
    end
    if textLabel.SetMaxLines then
        textLabel:SetMaxLines(1)
    end
    if textLabel.SetShadowOffset then
        textLabel:SetShadowOffset(1, -1)
    end
    if textLabel.SetShadowColor then
        textLabel:SetShadowColor(0, 0, 0, 0.8)
    end
    textLabel:SetPoint("TOPLEFT", timeSlot, "TOPRIGHT", CFG.TEXT_PAD_LEFT, 0)
    textLabel:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -CFG.TEXT_PAD_RIGHT, 0)

    local barClip = CreateFrame("Frame", nil, frame)
    barClip:EnableMouse(false)
    barClip:SetClipsChildren(true)
    barClip:SetHeight(CFG.PROGRESS_HEIGHT)
    barClip:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
    barClip:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
    barClip:Hide()

    local barFill = barClip:CreateTexture(nil, "OVERLAY")
    barFill:SetTexture(Assets.Textures.WHITE)
    barFill:SetHeight(CFG.PROGRESS_HEIGHT)
    barFill:SetWidth(appearance.rowWidth)
    barFill:SetPoint("BOTTOMLEFT", barClip, "BOTTOMLEFT", 0, 0)

    local barAnimGroup = barFill:CreateAnimationGroup()
    local barAnim = barAnimGroup:CreateAnimation("Translation")
    barAnim:SetOrder(1)

    local fadeAnimGroup = frame:CreateAnimationGroup()
    local fadeAnim = fadeAnimGroup:CreateAnimation("Alpha")
    fadeAnim:SetOrder(1)

    local row = {
        frame = frame,
        bg = bg,
        imminentGlow = imminentGlow,
        stripe = stripe,
        timeSlot = timeSlot,
        timeText = timeText,
        textLabel = textLabel,
        barClip = barClip,
        barFill = barFill,
        barAnimGroup = barAnimGroup,
        barAnim = barAnim,
        fadeAnimGroup = fadeAnimGroup,
        fadeAnim = fadeAnim,
        generation = 0,
        phaseTimer = nil,
        boundMode = nil,
        boundKey = nil,
        boundExpiresAt = nil,
        boundLeadSeconds = nil,
        boundGraceSeconds = nil,
        currentPhase = nil,
        shownTimeKey = nil,
        lastRemaining = nil,
        tier = TIER_RAID_MINE,
    }
    ApplyRowLayoutAndStyle(row, parent, index, appearance)
    return row
end

---@param row table
local function CancelRowTimer(row)
    if row.phaseTimer then
        row.phaseTimer:Cancel()
        row.phaseTimer = nil
    end
end

---@param row table
---@param remaining number
local function UpdateRowCountdownText(row, remaining)
    row.lastRemaining = remaining
    local displayKey, formatted = FormatCountdown(remaining)
    if displayKey ~= row.shownTimeKey then
        row.shownTimeKey = displayKey
        row.timeText:SetText(formatted)
        local r, g, b = GetCountdownStageColor(remaining, row.tier.primaryTimer)
        row.timeText:SetTextColor(r, g, b, 1)
    end
end

---@param row table
local function ResetRowTiming(row)
    row.generation = row.generation + 1
    CancelRowTimer(row)
    row.barAnimGroup:SetScript("OnFinished", nil)
    row.barAnimGroup:Stop()
    row.barClip:Hide()
    row.imminentGlow:Hide()
    row.fadeAnimGroup:SetScript("OnFinished", nil)
    row.fadeAnimGroup:Stop()
    row.frame:SetAlpha(1)
    row.shownTimeKey = nil
    row.lastRemaining = nil
    row.boundMode = nil
    row.boundKey = nil
    row.boundExpiresAt = nil
    row.boundLeadSeconds = nil
    row.boundGraceSeconds = nil
    row.currentPhase = nil
end

---@param row table
local function ClearRow(row)
    ResetRowTiming(row)
    row.timeText:SetText("")
    row.textLabel:SetText("")
    row.frame:Hide()
end

---@param row table
local function ApplyRowPhaseVisuals(row)
    local tier = row.tier
    local isHighlighted = row.currentPhase == "imminent" or row.currentPhase == "expired"
    if row.lastRemaining ~= nil then
        local r, g, b = GetCountdownStageColor(row.lastRemaining, tier.primaryTimer)
        row.timeText:SetTextColor(r, g, b, 1)
    end
    PaintText(row.textLabel, isHighlighted and tier.textImminent or tier.textNormal)
    if row.currentPhase == "imminent" and tier.imminentGlow then
        PaintTexture(row.imminentGlow, tier.imminentGlow)
        row.imminentGlow:Show()
    else
        row.imminentGlow:Hide()
    end
end

---@param row table
---@param data TacticalNotePreviewRow
---@param appearance TacticalNotePreviewAppearance
local function ApplyRowAppearance(row, data, appearance)
    local tier = ResolveTier(data.source, data.isMine == true)
    row.tier = tier
    PaintRowBackground(row, appearance)
    PaintTexture(row.stripe, tier.stripe)
    PaintTexture(row.barFill, tier.bar)
    row.textLabel:SetText(data.text or "")
    ApplyRowPhaseVisuals(row)
end

---@param row table
---@param expiresAt number
---@param graceSeconds number
---@param now number
---@param onPhaseChanged fun()
local function EnterExpired(row, expiresAt, graceSeconds, now, onPhaseChanged)
    CancelRowTimer(row)
    row.barAnimGroup:SetScript("OnFinished", nil)
    row.barAnimGroup:Stop()
    row.barClip:Hide()

    local remainingGrace = (expiresAt + graceSeconds) - now
    if remainingGrace <= 0 then
        ClearRow(row)
        onPhaseChanged()
        return
    end

    row.currentPhase = "expired"
    UpdateRowCountdownText(row, 0)
    ApplyRowPhaseVisuals(row)

    row.fadeAnimGroup:SetScript("OnFinished", nil)
    row.fadeAnimGroup:Stop()
    row.frame:SetAlpha(1)
    row.fadeAnim:SetFromAlpha(1)
    row.fadeAnim:SetToAlpha(0)
    row.fadeAnim:SetDuration(remainingGrace)

    local gen = row.generation
    row.fadeAnimGroup:SetScript("OnFinished", function()
        if row.generation == gen then
            row.frame:Hide()
            row.frame:SetAlpha(1)
        end
    end)
    row.fadeAnimGroup:Play()
    onPhaseChanged()
end

---@param row table
---@param expiresAt number
---@param leadSeconds number
---@param graceSeconds number
---@param now number
---@param getAppearance fun(): TacticalNotePreviewAppearance
---@param onPhaseChanged fun()
local function EnterImminent(row, expiresAt, leadSeconds, graceSeconds, now, getAppearance, onPhaseChanged)
    CancelRowTimer(row)
    local remaining = expiresAt - now
    if remaining <= 0 then
        EnterExpired(row, expiresAt, graceSeconds, now, onPhaseChanged)
        return
    end

    row.currentPhase = "imminent"
    UpdateRowCountdownText(row, remaining)
    ApplyRowPhaseVisuals(row)

    local ratio = leadSeconds > 0 and math.min(math.max(remaining / leadSeconds, 0), 1) or 0
    if ratio > 0 then
        local barWidth = getAppearance().rowWidth
        local startOffsetX = -(1 - ratio) * barWidth
        local travelX = -(ratio * barWidth)

        row.barAnimGroup:SetScript("OnFinished", nil)
        row.barAnimGroup:Stop()
        row.barFill:ClearAllPoints()
        row.barFill:SetWidth(barWidth)
        row.barFill:SetPoint("BOTTOMLEFT", row.barClip, "BOTTOMLEFT", startOffsetX, 0)
        PaintTexture(row.barFill, row.tier.bar)
        row.barAnim:SetOffset(travelX, 0)
        row.barAnim:SetDuration(remaining)

        local gen = row.generation
        row.barAnimGroup:SetScript("OnFinished", function()
            if row.generation == gen then
                row.barClip:Hide()
            end
        end)
        row.barClip:Show()
        row.barAnimGroup:Play()
    else
        row.barClip:Hide()
    end

    local gen = row.generation
    row.phaseTimer = Timer.NewTimer(remaining, function()
        if row.generation ~= gen then
            return
        end
        row.phaseTimer = nil
        EnterExpired(row, expiresAt, graceSeconds, Timer.GetTime(), onPhaseChanged)
    end)
    onPhaseChanged()
end

---@param row table
---@param expiresAt number
---@param leadSeconds number
---@param graceSeconds number
---@param now number
---@param getAppearance fun(): TacticalNotePreviewAppearance
---@param onPhaseChanged fun()
local function EnterUpcoming(row, expiresAt, leadSeconds, graceSeconds, now, getAppearance, onPhaseChanged)
    CancelRowTimer(row)
    local remaining = expiresAt - now
    if remaining <= 0 then
        EnterExpired(row, expiresAt, graceSeconds, now, onPhaseChanged)
        return
    end
    if leadSeconds > 0 and remaining <= leadSeconds then
        EnterImminent(row, expiresAt, leadSeconds, graceSeconds, now, getAppearance, onPhaseChanged)
        return
    end

    row.currentPhase = "upcoming"
    row.barClip:Hide()
    UpdateRowCountdownText(row, remaining)
    ApplyRowPhaseVisuals(row)

    local gen = row.generation
    if leadSeconds > 0 then
        local delay = remaining - leadSeconds
        row.phaseTimer = Timer.NewTimer(delay, function()
            if row.generation ~= gen then
                return
            end
            row.phaseTimer = nil
            EnterImminent(row, expiresAt, leadSeconds, graceSeconds, Timer.GetTime(), getAppearance, onPhaseChanged)
        end)
    else
        row.phaseTimer = Timer.NewTimer(remaining, function()
            if row.generation ~= gen then
                return
            end
            row.phaseTimer = nil
            EnterExpired(row, expiresAt, graceSeconds, Timer.GetTime(), onPhaseChanged)
        end)
    end
end

---@param row table
---@param data TacticalNotePreviewRow
---@param mode TacticalNotePreviewMode
---@param now number
---@param getAppearance fun(): TacticalNotePreviewAppearance
---@param onPhaseChanged fun()
local function BindLiveRow(row, data, mode, now, getAppearance, onPhaseChanged)
    local expiresAt = data.expiresAt
    if type(expiresAt) ~= "number" then
        ClearRow(row)
        return
    end
    local leadSeconds = type(data.leadSeconds) == "number" and data.leadSeconds > 0 and data.leadSeconds or 0
    local graceSeconds = type(data.graceSeconds) == "number" and data.graceSeconds > 0 and data.graceSeconds or 0

    if now >= expiresAt + graceSeconds then
        ClearRow(row)
        return
    end

    -- Incremental update: preserve running AnimationGroup and phaseTimer when timing is unchanged.
    if
        row.boundMode == mode
        and row.boundKey == data.key
        and row.boundExpiresAt == expiresAt
        and row.boundLeadSeconds == leadSeconds
        and row.boundGraceSeconds == graceSeconds
    then
        ApplyRowAppearance(row, data, getAppearance())
        return
    end

    ResetRowTiming(row)
    row.boundMode = mode
    row.boundKey = data.key
    row.boundExpiresAt = expiresAt
    row.boundLeadSeconds = leadSeconds
    row.boundGraceSeconds = graceSeconds

    ApplyRowAppearance(row, data, getAppearance())
    row.frame:Show()

    local remaining = expiresAt - now
    if remaining <= 0 then
        EnterExpired(row, expiresAt, graceSeconds, now, onPhaseChanged)
    elseif leadSeconds > 0 and remaining <= leadSeconds then
        EnterImminent(row, expiresAt, leadSeconds, graceSeconds, now, getAppearance, onPhaseChanged)
    else
        EnterUpcoming(row, expiresAt, leadSeconds, graceSeconds, now, getAppearance, onPhaseChanged)
    end
end

---@param row table
---@param data TacticalNotePreviewRow
---@param appearance TacticalNotePreviewAppearance
local function BindStandbyRow(row, data, appearance)
    ResetRowTiming(row)
    row.boundMode = "standby"
    row.boundKey = data.key

    local remaining = type(data.previewRemaining) == "number" and data.previewRemaining or 0
    row.currentPhase = "upcoming"

    ApplyRowAppearance(row, data, appearance)
    UpdateRowCountdownText(row, remaining)
    row.barClip:Hide()
    row.imminentGlow:Hide()
    row.frame:SetAlpha(1)
    row.frame:Show()
end

---@param row table
---@param data TacticalNotePreviewRow
---@param appearance TacticalNotePreviewAppearance
local function BindEditRow(row, data, appearance)
    ResetRowTiming(row)
    row.boundMode = "edit"
    row.boundKey = data.key

    local remaining = type(data.previewRemaining) == "number" and data.previewRemaining or 0
    local leadSeconds = type(data.leadSeconds) == "number" and data.leadSeconds > 0 and data.leadSeconds or 0

    if remaining <= 0 then
        row.currentPhase = "expired"
    elseif leadSeconds > 0 and remaining <= leadSeconds then
        row.currentPhase = "imminent"
    else
        row.currentPhase = "upcoming"
    end

    ApplyRowAppearance(row, data, appearance)
    UpdateRowCountdownText(row, remaining)

    if row.currentPhase == "imminent" then
        local ratio = math.min(math.max(remaining / leadSeconds, 0), 1)
        row.barFill:ClearAllPoints()
        row.barFill:SetWidth(math.max(1, ratio * appearance.rowWidth))
        row.barFill:SetPoint("BOTTOMLEFT", row.barClip, "BOTTOMLEFT", 0, 0)
        row.barClip:Show()
    else
        row.barClip:Hide()
    end

    row.frame:SetAlpha(row.currentPhase == "expired" and 0.65 or 1)
    row.frame:Show()
end

---@return number
local function MainPanelScale()
    local mainPanel = ns.MainPanel
    if mainPanel and mainPanel.GetScale then
        return mainPanel.GetScale()
    end
    return 1
end

---Creates a scrolling preview HUD window handle; frames are lazily created on Ensure().
---@param opts TacticalNotePreviewWindowOptions
---@return TacticalNotePreviewWindow
function PreviewWindow.Create(opts)
    assert(type(opts) == "table", "PreviewWindow.Create requires options")

    local maxLines = NormalizeMaxLines(opts.maxLines)
    local appearance = NormalizeAppearance(opts.appearance)
    ---@type FloatingWindow|nil
    local window = nil
    ---@type Frame|nil
    local testBadge = nil
    ---@type table[]
    local rowPool = {}
    local layoutRegistered = false
    local scaleListening = false
    local fontListening = false
    local editing = false
    local clockTicker = nil
    local clockTickerInterval = nil

    local function GetAppearance()
        return appearance
    end

    local function StopClockTicker()
        if clockTicker then
            clockTicker:Cancel()
            clockTicker = nil
        end
        clockTickerInterval = nil
    end

    local SyncClockTicker

    local function TickCountdowns()
        if editing or not window or not window:IsShown() then
            StopClockTicker()
            return
        end
        local now = Timer.GetTime()
        local hasCounting = false
        local needsFast = false

        for index = 1, maxLines do
            local row = rowPool[index]
            if
                row
                and row.frame:IsShown()
                and row.boundExpiresAt ~= nil
                and (row.currentPhase == "upcoming" or row.currentPhase == "imminent")
            then
                local remaining = row.boundExpiresAt - now
                if remaining > 0 then
                    UpdateRowCountdownText(row, remaining)
                    hasCounting = true
                    if remaining < CFG.DECIMAL_THRESHOLD then
                        needsFast = true
                    end
                end
            end
        end

        if not hasCounting then
            StopClockTicker()
            return
        end
        local desiredInterval = needsFast and CFG.FAST_TICK_INTERVAL or CFG.SLOW_TICK_INTERVAL
        if desiredInterval ~= clockTickerInterval then
            StopClockTicker()
            clockTickerInterval = desiredInterval
            clockTicker = Timer.NewTicker(desiredInterval, TickCountdowns)
        end
    end

    SyncClockTicker = function()
        if editing or not window or not window:IsShown() then
            StopClockTicker()
            return
        end
        local now = Timer.GetTime()
        local hasCounting = false
        local needsFast = false
        for index = 1, maxLines do
            local row = rowPool[index]
            if
                row
                and row.frame:IsShown()
                and row.boundExpiresAt ~= nil
                and (row.currentPhase == "upcoming" or row.currentPhase == "imminent")
            then
                local remaining = row.boundExpiresAt - now
                if remaining > 0 then
                    hasCounting = true
                    if remaining < CFG.DECIMAL_THRESHOLD then
                        needsFast = true
                    end
                end
            end
        end
        if not hasCounting then
            StopClockTicker()
            return
        end
        local desiredInterval = needsFast and CFG.FAST_TICK_INTERVAL or CFG.SLOW_TICK_INTERVAL
        if desiredInterval ~= clockTickerInterval then
            StopClockTicker()
            clockTickerInterval = desiredInterval
            clockTicker = Timer.NewTicker(desiredInterval, TickCountdowns)
        end
    end

    local function EnsureRowPool(targetCount)
        if not window then
            return
        end
        for index = #rowPool + 1, targetCount do
            rowPool[index] = CreateRowSlot(window, index, appearance)
        end
    end

    local function ResizeWindow()
        if not window then
            return
        end
        window:SetSize(appearance.rowWidth, ComputeWindowHeight(maxLines, appearance.rowHeight))
    end

    local function ApplyAppearanceToAllRows()
        if not window then
            return
        end
        ResizeWindow()
        for index = 1, #rowPool do
            ApplyRowLayoutAndStyle(rowPool[index], window, index, appearance)
        end
    end

    local function ClearAllRows()
        StopClockTicker()
        for index = 1, #rowPool do
            ClearRow(rowPool[index])
        end
    end

    local function SetTestBadgeShown(shown)
        if not testBadge then
            return
        end
        local visible = shown == true
        testBadge:EnableMouse(visible)
        testBadge:SetShown(visible)
    end

    local function RenderEditPreview()
        if not window then
            return
        end
        StopClockTicker()
        EnsureRowPool(maxLines)
        ResizeWindow()
        SetTestBadgeShown(false)

        local previewRows = opts.buildEditPreviewRows and opts.buildEditPreviewRows(maxLines)
            or BuildFallbackEditRows(maxLines)
        local count = math.min(maxLines, #previewRows)
        for index = 1, count do
            BindEditRow(rowPool[index], previewRows[index], appearance)
        end
        for index = count + 1, #rowPool do
            ClearRow(rowPool[index])
        end

        window:Show()
    end

    local function ApplyScale(frame)
        local scale = MainPanelScale()
        local oldScale = frame:GetScale() or 1
        if math.abs(oldScale - scale) < 0.001 then
            return
        end
        frame:SetScale(scale)
        LayoutEditor.ApplyPosition(frame, opts.getPosition())
    end

    local function ListenForScale()
        if scaleListening then
            return
        end
        local mainPanel = ns.MainPanel
        if not mainPanel or not mainPanel.OnScaleChanged then
            return
        end
        scaleListening = true
        mainPanel.OnScaleChanged(function(scale)
            if not window then
                return
            end
            window:SetScale(scale)
            LayoutEditor.ApplyPosition(window, opts.getPosition())
        end)
    end

    local function ListenForFonts()
        if fontListening or not SharedMedia or not SharedMedia.OnFontsRegistered then
            return
        end
        fontListening = true
        SharedMedia.OnFontsRegistered(function()
            if not window then
                return
            end
            ApplyAppearanceToAllRows()
        end)
    end

    local function CreateTestBadge(parent)
        local badge = CreateFrame("Button", nil, parent)
        badge:EnableMouse(false)
        badge:SetHeight(CFG.TEST_BADGE_HEIGHT)
        badge:SetPoint("BOTTOMLEFT", parent, "TOPLEFT", 0, CFG.TEST_BADGE_GAP_Y)

        local bg = badge:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints(badge)
        bg:SetTexture(Assets.Textures.WHITE)
        bg:SetVertexColor(TEST_BADGE_BG.r, TEST_BADGE_BG.g, TEST_BADGE_BG.b, TEST_BADGE_BG.a)

        local label = Widgets.CreateLabel(badge, Fonts.SMALL_MUTED, L.TACTICAL_NOTE_BTN_STOP_TEST)
        label:SetFont(STANDARD_TEXT_FONT, CFG.TEST_BADGE_FONT_SIZE, "")
        label:SetPoint("CENTER", badge, "CENTER", 0, 0)
        label:SetJustifyH("CENTER")
        label:SetWordWrap(false)
        if label.SetShadowOffset then
            label:SetShadowOffset(1, -1)
        end
        if label.SetShadowColor then
            label:SetShadowColor(0, 0, 0, 0.8)
        end
        PaintText(label, TEST_BADGE_TEXT)

        badge:SetScript("OnEnter", function()
            bg:SetVertexColor(
                TEST_BADGE_BG_HOVER.r,
                TEST_BADGE_BG_HOVER.g,
                TEST_BADGE_BG_HOVER.b,
                TEST_BADGE_BG_HOVER.a
            )
            PaintText(label, TEST_BADGE_TEXT_HOVER)
        end)
        badge:SetScript("OnLeave", function()
            bg:SetVertexColor(TEST_BADGE_BG.r, TEST_BADGE_BG.g, TEST_BADGE_BG.b, TEST_BADGE_BG.a)
            PaintText(label, TEST_BADGE_TEXT)
        end)
        badge:SetScript("OnClick", function()
            if opts.onStopTest then
                opts.onStopTest()
            end
        end)

        badge:SetWidth(math.max(24, math.ceil(label:GetStringWidth() or 24) + CFG.TEST_BADGE_PAD_X * 2))
        badge:Hide()
        return badge
    end

    ---@type TacticalNotePreviewWindow
    local instance = {}

    local function RegisterLayout(frame)
        if layoutRegistered then
            return
        end
        layoutRegistered = true
        LayoutEditor.Register({
            id = opts.layoutId,
            label = opts.layoutLabel,
            frame = frame,
            global = true,
            isEnabled = opts.isEnabled,
            getPosition = opts.getPosition,
            setPosition = opts.setPosition,
            getDefaultPosition = opts.getDefaultPosition,
            onEditBegin = function()
                editing = true
                instance:Ensure()
                RenderEditPreview()
                if opts.onEditModeChanged then
                    opts.onEditModeChanged(true)
                end
            end,
            onEditEnd = function()
                editing = false
                ClearAllRows()
                SetTestBadgeShown(false)
                if window then
                    window:Hide()
                end
                if opts.onEditModeChanged then
                    opts.onEditModeChanged(false)
                end
            end,
        })
    end

    instance.Ensure = function(_)
        if not window then
            local frame = FloatingWindow.Create({
                name = ns.ADDON_NAME .. "TacticalNotePreview",
                fill = Colors.Overlay.TRANSPARENT,
                position = opts.getPosition(),
                draggable = false,
                closable = false,
            })
            frame:SetBackdropBorderColor(0, 0, 0, 0)
            frame:EnableMouse(false)
            if frame.header then
                frame.header:EnableMouse(false)
            end
            frame:SetScale(MainPanelScale())
            LayoutEditor.ApplyPosition(frame, opts.getPosition())
            window = frame
            testBadge = CreateTestBadge(frame)
            EnsureRowPool(maxLines)
            ResizeWindow()
            ListenForScale()
            ListenForFonts()
            RegisterLayout(frame)
        else
            ApplyScale(window)
        end
        return window
    end

    instance.ApplyState = function(_, state)
        if editing then
            return
        end
        if type(state) ~= "table" or type(state.rows) ~= "table" or #state.rows == 0 then
            instance:Clear()
            return
        end

        instance:Ensure()
        if not window then
            return
        end

        local now = Timer.GetTime()
        local mode
        if state.mode == "test" then
            mode = "test"
        elseif state.mode == "standby" then
            mode = "standby"
        else
            mode = "live"
        end
        local count = math.min(maxLines, #state.rows)
        local anyVisible = false

        for index = 1, count do
            local row = rowPool[index]
            if mode == "standby" then
                BindStandbyRow(row, state.rows[index], appearance)
            else
                BindLiveRow(row, state.rows[index], mode, now, GetAppearance, SyncClockTicker)
            end
            if row.frame:IsShown() then
                anyVisible = true
            end
        end
        for index = count + 1, #rowPool do
            ClearRow(rowPool[index])
        end

        SetTestBadgeShown(anyVisible and mode == "test")

        if anyVisible then
            window:Show()
            if mode == "standby" then
                StopClockTicker()
            else
                SyncClockTicker()
            end
        else
            StopClockTicker()
            window:Hide()
        end
    end

    instance.Clear = function(_)
        if editing then
            return
        end
        ClearAllRows()
        SetTestBadgeShown(false)
        if window then
            window:Hide()
        end
    end

    instance.SetMaxLines = function(_, nextMaxLines)
        local normalized = NormalizeMaxLines(nextMaxLines)
        if normalized == maxLines then
            return
        end
        maxLines = normalized
        if not window then
            return
        end
        EnsureRowPool(maxLines)
        ResizeWindow()
        for index = maxLines + 1, #rowPool do
            ClearRow(rowPool[index])
        end
        if editing then
            RenderEditPreview()
        else
            SyncClockTicker()
        end
    end

    instance.SetAppearance = function(_, nextAppearance)
        local previousWidth = appearance.rowWidth
        appearance = NormalizeAppearance(nextAppearance)
        if not window then
            return
        end
        ApplyAppearanceToAllRows()
        if editing then
            RenderEditPreview()
        elseif appearance.rowWidth ~= previousWidth and window:IsShown() then
            local now = Timer.GetTime()
            for index = 1, maxLines do
                local row = rowPool[index]
                if
                    row
                    and row.frame:IsShown()
                    and row.currentPhase == "imminent"
                    and row.boundExpiresAt ~= nil
                    and row.boundLeadSeconds ~= nil
                    and row.boundGraceSeconds ~= nil
                then
                    EnterImminent(
                        row,
                        row.boundExpiresAt,
                        row.boundLeadSeconds,
                        row.boundGraceSeconds,
                        now,
                        GetAppearance,
                        SyncClockTicker
                    )
                end
            end
        end
    end

    instance.SetPosition = function(_, position)
        if window and position then
            LayoutEditor.ApplyPosition(window, position)
        end
    end

    instance.IsEditing = function(_)
        return editing
    end

    instance.IsShown = function(_)
        return window ~= nil and window:IsShown() == true
    end

    instance.GetFrame = function(_)
        return window
    end

    return instance
end
