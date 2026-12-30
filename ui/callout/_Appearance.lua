---Shared constants, appearance state, and visual helpers for CalloutMessage.
local _, ns = ...
local Theme = ns.Theme

local CalloutMessage = {}
ns.CalloutMessage = CalloutMessage

local Internal = {
    DEFAULT_DURATION = 10,
    DEFAULT_WIDTH = 420,
    DEFAULT_HEIGHT = 72,
    MESSAGE_ONLY = "%s",
    TIMER_FORMAT_WHOLE = "%d",
    TIMER_FORMAT_TENTHS = "%.1f",
    TIMER_FONT_SCALE = 1.2,
    PULSE_DURATION = 0.15,
    PULSE_PEAK_SCALE = 1.22,
    MAX_VISIBLE_SLOTS = 3,
    PRIORITY_TIE_WINDOW = 0.5,
    DEFAULT_PRIORITY = 0,
    VOICE_COUNTDOWN_DEFAULT_PRIORITY = 20,
    SECONDARY_SCALE = 0.75,
    SLOT_SPACING = 6,
    PRIMARY_BG_ALPHA = 0.42,
    SECONDARY_BG_ALPHA = 0.22,
    DEFAULT_ENTRY_KEY = "__default__",
    PREVIEW_ENTRY_KEY = "__preview__",
}
ns._CalloutMessageInternal = Internal

---@class CalloutMessageAppearance
---@field scale number|nil  Frame scale. Defaults to 1.
---@field fontPath string|nil  Alert-body face path. Defaults to the CALLOUT font style.
---@field fontSize number|nil  Countdown point size. Defaults to 1.2x the CALLOUT face size.
---@field fontColor RgbColor|nil  Alert-body fill color. Defaults to the CALLOUT font style.

---@type CalloutMessageAppearance
local appearance = {}
---@type CalloutMessage[]
local instances = {}
Internal.instances = instances

local function CalloutStyle()
    local styles = Theme.FontStyles
    return styles and styles[Theme.Fonts.CALLOUT] or {}
end

---Resolves unset fields to the existing CALLOUT look (ARHei, 56, warning, thick outline) and scale 1.
---@return number
---@return string
---@return number
---@return number
---@return string
---@return RgbColor
local function ResolveAppearance()
    local style = CalloutStyle()
    local current = appearance
    local scale = current.scale
    if type(scale) ~= "number" then
        scale = 1
    end
    local fontPath = current.fontPath
    if type(fontPath) ~= "string" or fontPath == "" then
        fontPath = style.path or STANDARD_TEXT_FONT
    end
    local messageFontSize = style.size or 56
    local timerFontSize = current.fontSize
    if type(timerFontSize) ~= "number" then
        timerFontSize = math.floor(messageFontSize * Internal.TIMER_FONT_SCALE + 0.5)
    end
    local fontColor = current.fontColor
    if type(fontColor) ~= "table" then
        fontColor = style.color or { r = 1, g = 1, b = 1 }
    end
    return scale, fontPath, messageFontSize, timerFontSize, style.flags or "", fontColor
end

---Applies shared appearance to every live callout. Nil fields keep the existing CALLOUT look.
---@param next CalloutMessageAppearance|nil
function CalloutMessage.SetAppearance(next)
    if next ~= nil then
        assert(type(next) == "table", "CalloutMessage.SetAppearance requires a table")
        appearance = {
            scale = next.scale,
            fontPath = next.fontPath,
            fontSize = next.fontSize,
            fontColor = next.fontColor,
        }
    else
        appearance = {}
    end
    for i = 1, #instances do
        instances[i]:ApplyAppearance()
    end
end

---@param tex Texture
---@param leftAlpha number
---@param rightAlpha number
local function SetHorizontalBlackGradient(tex, leftAlpha, rightAlpha)
    tex:SetColorTexture(1, 1, 1, 1)
    if tex.SetGradient and CreateColor then
        tex:SetGradient("HORIZONTAL", CreateColor(0, 0, 0, leftAlpha), CreateColor(0, 0, 0, rightAlpha))
    elseif tex.SetGradientAlpha then
        tex:SetGradientAlpha("HORIZONTAL", 0, 0, 0, leftAlpha, 0, 0, 0, rightAlpha)
    else
        tex:SetVertexColor(0, 0, 0, (leftAlpha + rightAlpha) * 0.5)
    end
end

---@param remaining number
---@param isPrimary boolean
---@return number
---@return number
---@return number
local function GetStageColor(remaining, isPrimary)
    if isPrimary then
        if remaining < 3 then
            return 1.0, 0.28, 0.28 -- Stage 3 (< 3s): Coral Red
        elseif remaining < 10 then
            return 1.0, 0.65, 0.15 -- Stage 2 (3s <= t < 10s): Bright Amber
        else
            return 1.0, 1.0, 1.0 -- Stage 1 (>= 10s): Pure White
        end
    else
        if remaining < 3 then
            return 0.85, 0.38, 0.38 -- Muted Red
        elseif remaining < 10 then
            return 0.82, 0.58, 0.28 -- Muted Amber
        else
            return 0.72, 0.72, 0.72 -- Muted Silver
        end
    end
end

---@param fontColor RgbColor
---@return number, number, number, number
local function GetSecondaryMessageColor(fontColor)
    local r = (fontColor.r or 1) * 0.55 + 0.25
    local g = (fontColor.g or 1) * 0.55 + 0.25
    local b = (fontColor.b or 1) * 0.55 + 0.25
    local a = (fontColor.a or 1) * 0.75
    return r, g, b, a
end

---@param fontColor RgbColor
---@return number, number, number, number
local function GetStackCountColor(fontColor)
    local r = fontColor.r or 1
    local g = fontColor.g or 1
    local b = fontColor.b or 1
    local a = fontColor.a or 1

    -- Mix 55% toward white: keep hue, lift value, drop saturation.
    local mix = 0.55
    return r + (1 - r) * mix, g + (1 - g) * mix, b + (1 - b) * mix, a
end

---@param size number
---@param rowScale number
---@return number
local function ScaledFontSize(size, rowScale)
    return math.max(12, math.floor(size * rowScale + 0.5))
end

---Whole seconds at 10+, one tenth below 10. Floors tenths so the readout never rounds up.
---@param remaining number
---@return number
---@return string
local function TimerDisplay(remaining)
    if remaining < 10 then
        local tenths = math.floor(remaining * 10 + 1e-6) / 10
        return tenths, Internal.TIMER_FORMAT_TENTHS:format(tenths)
    end
    local whole = math.ceil(remaining)
    return whole, Internal.TIMER_FORMAT_WHOLE:format(whole)
end

Internal.ResolveAppearance = ResolveAppearance
Internal.SetHorizontalBlackGradient = SetHorizontalBlackGradient
Internal.GetStageColor = GetStageColor
Internal.GetSecondaryMessageColor = GetSecondaryMessageColor
Internal.GetStackCountColor = GetStackCountColor
Internal.ScaledFontSize = ScaledFontSize
Internal.TimerDisplay = TimerDisplay
