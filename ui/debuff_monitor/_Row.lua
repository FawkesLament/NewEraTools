---Visual row widgets, text truncation, spark placement, and styling helpers for DebuffMonitor.
local _, ns = ...

local Assets = ns.Assets
local Theme = ns.Theme
local Widgets = ns.Widgets
local Internal = ns._DebuffMonitorInternal

local Colors = Theme.Colors
local Fonts = Theme.Fonts

local SPLIT_BY_PLAYER = "player"
local SPLIT_BY_SUBGROUP = "subgroup"
local DISPLAY_DURATION = "duration"
local DISPLAY_STACKS = "stacks"

local ACCENT_WIDTH = 3
local NAME_PAD = 6
local VALUE_GAP = 4
local VALUE_PAD = 5
local SPARK_CORE_WIDTH = 1
local SPARK_GLOW_WIDTH = 8
local SPARK_CORE_ALPHA = 0.40
local SPARK_GLOW_ALPHA = 0.35
local SPARK_BRIGHTEN = 0.45
local DEFAULT_VALUE_WIDTH = 20
local DEFAULT_ROW_HEIGHT = 22
local DEFAULT_COLUMN_GAP = 8
local DEFAULT_NAME_WIDTH = 120
local DEFAULT_NAME_FONT = 12
local DEFAULT_VALUE_FONT = 16
local DEFAULT_HEADER_HEIGHT = 16
local DEFAULT_TITLE_HEIGHT = 18
local DEFAULT_MAX_STACKS = 10
local DEFAULT_MAX_DURATION = 20
local DEFAULT_MAX_GROUP_SIZE = 5
local ELLIPSIS = "…"

local BAR_COLOR = { r = Colors.Status.DANGER.r, g = Colors.Status.DANGER.g, b = Colors.Status.DANGER.b, a = 1 }
local ROW_BG = { r = Colors.Overlay.BG.r, g = Colors.Overlay.BG.g, b = Colors.Overlay.BG.b, a = 0.82 }
local TITLE_COLOR = Colors.Text.PRIMARY
local HEADER_COLOR = Colors.Text.MUTED
local VALUE_COLOR = { r = 0.94, g = 0.96, b = 0.98, a = 1 }
local NAME_SHADOW_ALPHA = 0.9

local Constants = {
    SPLIT_BY_PLAYER = SPLIT_BY_PLAYER,
    SPLIT_BY_SUBGROUP = SPLIT_BY_SUBGROUP,
    DISPLAY_DURATION = DISPLAY_DURATION,
    DISPLAY_STACKS = DISPLAY_STACKS,
    ACCENT_WIDTH = ACCENT_WIDTH,
    NAME_PAD = NAME_PAD,
    VALUE_GAP = VALUE_GAP,
    VALUE_PAD = VALUE_PAD,
    DEFAULT_VALUE_WIDTH = DEFAULT_VALUE_WIDTH,
    DEFAULT_ROW_HEIGHT = DEFAULT_ROW_HEIGHT,
    DEFAULT_COLUMN_GAP = DEFAULT_COLUMN_GAP,
    DEFAULT_NAME_WIDTH = DEFAULT_NAME_WIDTH,
    DEFAULT_NAME_FONT = DEFAULT_NAME_FONT,
    DEFAULT_VALUE_FONT = DEFAULT_VALUE_FONT,
    DEFAULT_HEADER_HEIGHT = DEFAULT_HEADER_HEIGHT,
    DEFAULT_TITLE_HEIGHT = DEFAULT_TITLE_HEIGHT,
    DEFAULT_MAX_STACKS = DEFAULT_MAX_STACKS,
    DEFAULT_MAX_DURATION = DEFAULT_MAX_DURATION,
    DEFAULT_MAX_GROUP_SIZE = DEFAULT_MAX_GROUP_SIZE,
    BAR_COLOR = BAR_COLOR,
    ROW_BG = ROW_BG,
    TITLE_COLOR = TITLE_COLOR,
    HEADER_COLOR = HEADER_COLOR,
    VALUE_COLOR = VALUE_COLOR,
}

local Row = {}

---@param value number|nil
---@param fallback number
---@return number
local function CoalesceNumber(value, fallback)
    if type(value) == "number" then
        return value
    end
    return fallback
end

---@param text string
---@return number
local function Utf8Len(text)
    local n = 0
    local i = 1
    local len = #text
    while i <= len do
        local c = text:byte(i)
        if c < 192 then
            i = i + 1
        elseif c < 224 then
            i = i + 2
        elseif c < 240 then
            i = i + 3
        else
            i = i + 4
        end
        n = n + 1
    end
    return n
end

---@param text string
---@param charCount number
---@return string
local function Utf8Prefix(text, charCount)
    if charCount <= 0 then
        return ""
    end
    local i = 1
    local n = 0
    local len = #text
    while i <= len and n < charCount do
        local c = text:byte(i)
        if c < 192 then
            i = i + 1
        elseif c < 224 then
            i = i + 2
        elseif c < 240 then
            i = i + 3
        else
            i = i + 4
        end
        n = n + 1
    end
    return text:sub(1, i - 1)
end

---@param fontString FontString
---@param text string
local function SetTruncatedText(fontString, text)
    fontString:SetText(text)
    local maxWidth = fontString:GetWidth()
    if type(maxWidth) ~= "number" or maxWidth <= 0 or not fontString.GetStringWidth then
        return
    end
    if fontString:GetStringWidth() <= maxWidth then
        return
    end
    local low, high = 0, Utf8Len(text)
    while low < high do
        local mid = math.floor((low + high + 1) / 2)
        fontString:SetText(Utf8Prefix(text, mid) .. ELLIPSIS)
        if fontString:GetStringWidth() <= maxWidth then
            low = mid
        else
            high = mid - 1
        end
    end
    if low <= 0 then
        fontString:SetText(ELLIPSIS)
        return
    end
    fontString:SetText(Utf8Prefix(text, low) .. ELLIPSIS)
end

---@param parent Frame
---@param layer string
---@param color table
---@return Texture
local function ColorTex(parent, layer, color)
    local texture = parent:CreateTexture(nil, layer)
    texture:SetColorTexture(Widgets.UnpackColor(color))
    return texture
end

---@param fontString FontString
local function ApplyTextShadow(fontString)
    if fontString.SetShadowOffset then
        fontString:SetShadowOffset(1, -1)
    end
    if fontString.SetShadowColor then
        fontString:SetShadowColor(0, 0, 0, NAME_SHADOW_ALPHA)
    end
end

---@param fontString FontString
---@param fontName string
---@param size number
---@param color table|nil
local function ApplyFont(fontString, fontName, size, color)
    local style = Theme.FontStyles[fontName]
    fontString:SetFont(style.path or STANDARD_TEXT_FONT, size, style.flags or "")
    if color then
        fontString:SetTextColor(Widgets.UnpackColor(color))
    end
    ApplyTextShadow(fontString)
end

---@param values table<number|string, number>|nil
---@param member DebuffMonitorMember|nil
---@return number|nil
local function MockValue(values, member)
    if type(values) ~= "table" or not member then
        return nil
    end
    if member.index ~= nil and values[member.index] ~= nil then
        return values[member.index]
    end
    if member.unit and values[member.unit] ~= nil then
        return values[member.unit]
    end
    return nil
end

---@param displayMode string
---@param value number
---@return string
local function FormatMockValue(displayMode, value)
    if displayMode == DISPLAY_DURATION then
        if value >= 60 then
            local minutes = math.floor(value / 60)
            local seconds = math.floor(value % 60)
            return string.format("%d:%02d", minutes, seconds)
        end
        if value >= 10 then
            return tostring(math.floor(value))
        end
        return string.format("%.1f", value)
    end
    return tostring(math.floor(value))
end

---@param displayMode string
---@param value number
---@param appearance DebuffMonitorAppearance
---@return number
local function MockRatio(displayMode, value, appearance)
    local maxValue = appearance.maxStacks
    if displayMode == DISPLAY_DURATION then
        maxValue = appearance.maxDuration
    end
    if type(maxValue) ~= "number" or maxValue <= 0 then
        return 0
    end
    local ratio = value / maxValue
    if ratio < 0 then
        return 0
    end
    if ratio > 1 then
        return 1
    end
    return ratio
end

---@param row DebuffMonitorRow
---@param extraMinLevel number|nil
local function RaiseTextLayer(row, extraMinLevel)
    local layer = row.textLayer
    if not layer or not layer.SetFrameLevel then
        return
    end
    local level = extraMinLevel or 0
    if row.bar and row.bar.GetFrameLevel then
        level = math.max(level, row.bar:GetFrameLevel() or 0)
    end
    pcall(layer.SetFrameLevel, layer, level + 2)
end

---@param row DebuffMonitorRow
---@param appearance DebuffMonitorAppearance
local function ApplyRowFonts(row, appearance)
    ApplyFont(row.nameText, Fonts.BODY, appearance.nameFontSize)
    local valueColor = appearance.valueColor or VALUE_COLOR
    ApplyFont(row.stackText, Fonts.OVERLAY_DIGIT, appearance.valueFontSize, valueColor)
    if row.liveStackText then
        ApplyFont(row.liveStackText, Fonts.OVERLAY_DIGIT, appearance.valueFontSize, valueColor)
    end
end

---@param color { r: number, g: number, b: number }
---@return number, number, number
local function SparkCoreColor(color)
    local lift = SPARK_BRIGHTEN
    return color.r + (1 - color.r) * lift, color.g + (1 - color.g) * lift, color.b + (1 - color.b) * lift
end

---@param texture Texture|nil
---@param shown boolean
local function SetTextureShown(texture, shown)
    if not texture then
        return
    end
    if shown then
        if texture.Show then
            texture:Show()
        end
        return
    end
    if texture.Hide then
        texture:Hide()
    end
end

---@param row DebuffMonitorRow
---@param shown boolean
local function SetSparkShown(row, shown)
    SetTextureShown(row.spark, shown)
    SetTextureShown(row.sparkGlow, shown)
end

---@param texture Texture
---@param relative Region
---@param width number
local function PinSparkToEdge(texture, relative, width)
    texture:ClearAllPoints()
    if texture.SetWidth then
        texture:SetWidth(width)
    end
    texture:SetPoint("TOP", relative, "TOPRIGHT", 0, 0)
    texture:SetPoint("BOTTOM", relative, "BOTTOMRIGHT", 0, 0)
end

---@param texture Texture
---@param bar StatusBar
---@param x number
---@param width number
local function PinSparkAtX(texture, bar, x, width)
    texture:ClearAllPoints()
    if texture.SetWidth then
        texture:SetWidth(width)
    end
    local left = x - width * 0.5
    texture:SetPoint("TOPLEFT", bar, "TOPLEFT", left, 0)
    texture:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", left, 0)
end

---@param row DebuffMonitorRow
---@param relative Region|nil
---@param x number|nil
local function PlaceSparkParts(row, relative, x)
    local spark = row.spark
    local glow = row.sparkGlow
    local bar = row.bar
    if relative then
        if glow then
            PinSparkToEdge(glow, relative, SPARK_GLOW_WIDTH)
        end
        if spark then
            PinSparkToEdge(spark, relative, SPARK_CORE_WIDTH)
        end
        return
    end
    if glow then
        PinSparkAtX(glow, bar, x, SPARK_GLOW_WIDTH)
    end
    if spark then
        PinSparkAtX(spark, bar, x, SPARK_CORE_WIDTH)
    end
end

---@param row DebuffMonitorRow
local function PlaceSpark(row)
    local spark = row.spark
    local bar = row.bar
    if not spark or not spark.ClearAllPoints or not bar then
        return
    end
    if not row.sparkEnabled then
        SetSparkShown(row, false)
        return
    end
    local fill = bar.GetStatusBarTexture and bar:GetStatusBarTexture()
    -- Live bars are secret-driven; follow the fill instead of reading GetValue.
    -- Mock bars pin to the fill as well: GetWidth is 0 until the first layout pass
    -- (hidden until edit mode), and an offset from TOPLEFT would stick on the left.
    if row.sparkFollowFill then
        if not fill then
            SetSparkShown(row, false)
            return
        end
        SetSparkShown(row, true)
        PlaceSparkParts(row, fill)
        return
    end
    local minValue, maxValue = 0, 1
    if bar.GetMinMaxValues then
        minValue, maxValue = bar:GetMinMaxValues()
    end
    local value = 0
    if bar.GetValue then
        value = bar:GetValue() or 0
    end
    local range = (maxValue or 1) - (minValue or 0)
    local ratio = 0
    if range > 0 then
        ratio = (value - (minValue or 0)) / range
    end
    if ratio <= 0 then
        SetSparkShown(row, false)
        return
    end
    SetSparkShown(row, true)
    if fill then
        PlaceSparkParts(row, fill)
        return
    end
    local width = bar.GetWidth and bar:GetWidth() or 0
    PlaceSparkParts(row, nil, width * ratio)
end

---@param row DebuffMonitorRow
---@param appearance DebuffMonitorAppearance
---@param extraMinLevel number|nil
local function PaintBar(row, appearance, extraMinLevel)
    local color = appearance.barColor or BAR_COLOR
    local bar = row.bar
    if bar.SetStatusBarTexture then
        pcall(bar.SetStatusBarTexture, bar, appearance.barTexture or Assets.Textures.WHITE)
    end
    if bar.SetStatusBarColor then
        pcall(bar.SetStatusBarColor, bar, color.r, color.g, color.b, appearance.barOpacity)
    end
    row.sparkEnabled = appearance.spark == true
    if row.sparkEnabled then
        local coreR, coreG, coreB = SparkCoreColor(color)
        local sparkGlow = row.sparkGlow
        if sparkGlow then
            if sparkGlow.SetTexture then
                pcall(sparkGlow.SetTexture, sparkGlow, Assets.Textures.CASTING_SPARK)
            end
            if sparkGlow.SetTexCoord then
                pcall(sparkGlow.SetTexCoord, sparkGlow, 0.32, 0.68, 0, 1)
            end
            if sparkGlow.SetBlendMode then
                pcall(sparkGlow.SetBlendMode, sparkGlow, "ADD")
            end
            if sparkGlow.SetVertexColor then
                pcall(sparkGlow.SetVertexColor, sparkGlow, color.r, color.g, color.b, 1)
            end
            if sparkGlow.SetAlpha then
                pcall(sparkGlow.SetAlpha, sparkGlow, SPARK_GLOW_ALPHA)
            end
        end
        local spark = row.spark
        if spark then
            if spark.SetTexture then
                pcall(spark.SetTexture, spark, Assets.Textures.WHITE)
            end
            if spark.SetBlendMode then
                pcall(spark.SetBlendMode, spark, "ADD")
            end
            if spark.SetVertexColor then
                pcall(spark.SetVertexColor, spark, coreR, coreG, coreB, 1)
            end
            if spark.SetAlpha then
                pcall(spark.SetAlpha, spark, SPARK_CORE_ALPHA)
            end
        end
        PlaceSpark(row)
    else
        SetSparkShown(row, false)
    end
    RaiseTextLayer(row, extraMinLevel)
end

---@param texture Texture|nil
---@param appearance DebuffMonitorAppearance
local function PaintPanel(texture, appearance)
    if not texture or not texture.SetColorTexture then
        return
    end
    texture:SetColorTexture(ROW_BG.r, ROW_BG.g, ROW_BG.b, appearance.backgroundOpacity)
end

---@param row DebuffMonitorRow
---@param ratio number
local function SetMockBar(row, ratio)
    local bar = row.bar
    if bar.SetMinMaxValues then
        pcall(bar.SetMinMaxValues, bar, 0, 1)
    end
    if bar.SetValue then
        pcall(bar.SetValue, bar, ratio)
    end
    PlaceSpark(row)
end

---@param row DebuffMonitorRow
---@return FontString
local function EnsureLiveStackText(row)
    if row.liveStackText then
        return row.liveStackText
    end
    local liveStackText = Widgets.CreateLabel(row.stackHost, Fonts.OVERLAY_DIGIT)
    liveStackText:SetJustifyH("RIGHT")
    liveStackText:SetPoint("RIGHT", row.stackHost, "RIGHT", 0, 0)
    if liveStackText.Hide then
        liveStackText:Hide()
    end
    row.liveStackText = liveStackText
    return liveStackText
end

---@param row DebuffMonitorRow
local function HideLiveStack(row)
    if row.liveStackText and row.liveStackText.Hide then
        row.liveStackText:Hide()
    end
    if row.stackText.Show then
        row.stackText:Show()
    end
end

---@param row DebuffMonitorRow
local function ShowLiveStack(row)
    if row.stackText.Hide then
        row.stackText:Hide()
    end
    row.stackText:SetText("")
    local liveStackText = row.liveStackText
    if liveStackText and liveStackText.Show then
        liveStackText:Show()
    end
end

---@param parent Frame
---@param appearance DebuffMonitorAppearance
---@return DebuffMonitorRow
local function CreateRow(parent, appearance)
    local rowHeight = appearance.rowHeight
    local frame = CreateFrame("Frame", nil, parent)
    frame:EnableMouse(false)
    frame:SetHeight(rowHeight)

    local bg = ColorTex(frame, "BACKGROUND", ROW_BG)
    bg:SetAllPoints()

    local accent = ColorTex(frame, "ARTWORK", Colors.Text.OVERLAY)
    accent:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
    accent:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
    accent:SetWidth(ACCENT_WIDTH)

    local bar = CreateFrame("StatusBar", nil, frame)
    bar:SetPoint("TOPLEFT", frame, "TOPLEFT", ACCENT_WIDTH, 0)
    bar:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
    pcall(function()
        bar:SetMinMaxValues(0, 1)
        bar:SetValue(0)
        bar:SetStatusBarTexture(appearance.barTexture or Assets.Textures.WHITE)
        local color = appearance.barColor or BAR_COLOR
        bar:SetStatusBarColor(color.r, color.g, color.b, CoalesceNumber(appearance.barOpacity, 1))
    end)
    if bar.EnableMouse then
        bar:EnableMouse(false)
    end

    local sparkGlow = bar:CreateTexture(nil, "OVERLAY", nil, 0)
    sparkGlow:SetWidth(SPARK_GLOW_WIDTH)
    sparkGlow:SetPoint("TOP", bar, "TOPLEFT", 0, 0)
    sparkGlow:SetPoint("BOTTOM", bar, "BOTTOMLEFT", 0, 0)
    sparkGlow:Hide()

    local spark = bar:CreateTexture(nil, "OVERLAY", nil, 1)
    spark:SetWidth(SPARK_CORE_WIDTH)
    spark:SetPoint("TOP", bar, "TOPLEFT", 0, 0)
    spark:SetPoint("BOTTOM", bar, "BOTTOMLEFT", 0, 0)
    spark:Hide()

    local textLayer = CreateFrame("Frame", nil, frame)
    textLayer:EnableMouse(false)
    textLayer:SetAllPoints(frame)

    local stackHost = CreateFrame("Frame", nil, textLayer)
    stackHost:EnableMouse(false)
    stackHost:SetSize(appearance.valueColumnWidth, rowHeight)
    stackHost:SetPoint("RIGHT", textLayer, "RIGHT", -VALUE_PAD, 0)

    local stackText = Widgets.CreateLabel(stackHost, Fonts.OVERLAY_DIGIT)
    stackText:SetJustifyH("RIGHT")
    stackText:SetPoint("RIGHT", stackHost, "RIGHT", 0, 0)

    local nameText = Widgets.CreateLabel(textLayer, Fonts.BODY)
    nameText:SetJustifyH("LEFT")
    nameText:SetWordWrap(false)
    if nameText.SetMaxLines then
        nameText:SetMaxLines(1)
    end
    nameText:SetPoint("LEFT", textLayer, "LEFT", ACCENT_WIDTH + NAME_PAD, 0)
    nameText:SetWidth(appearance.nameColumnWidth)

    local row = {
        frame = frame,
        bg = bg,
        accent = accent,
        bar = bar,
        spark = spark,
        sparkGlow = sparkGlow,
        sparkEnabled = appearance.spark == true,
        sparkFollowFill = nil,
        textLayer = textLayer,
        nameText = nameText,
        stackHost = stackHost,
        stackText = stackText,
        liveStackText = nil,
        member = nil,
        collapseEmpty = nil,
    }
    ApplyRowFonts(row, appearance)
    RaiseTextLayer(row)
    pcall(function()
        bar:HookScript("OnValueChanged", function()
            PlaceSpark(row)
        end)
        bar:HookScript("OnMinMaxChanged", function()
            PlaceSpark(row)
        end)
        bar:HookScript("OnSizeChanged", function()
            PlaceSpark(row)
        end)
    end)
    return row
end

---@param column DebuffMonitorColumnFrame
---@param row DebuffMonitorRow
---@param previous DebuffMonitorRow|nil
---@param headerHeight number
---@param rowHeight number
---@param rowGap number
---@param nameWidth number
---@param valueWidth number
---@param extraMinLevel number|nil
local function PlaceRow(
    column,
    row,
    previous,
    headerHeight,
    rowHeight,
    rowGap,
    nameWidth,
    valueWidth,
    extraMinLevel
)
    row.frame:ClearAllPoints()
    row.frame:SetHeight(rowHeight)
    if previous then
        row.frame:SetPoint("TOPLEFT", previous.frame, "BOTTOMLEFT", 0, -rowGap)
        row.frame:SetPoint("TOPRIGHT", previous.frame, "BOTTOMRIGHT", 0, -rowGap)
    else
        row.frame:SetPoint("TOPLEFT", column.frame, "TOPLEFT", 0, -headerHeight)
        row.frame:SetPoint("TOPRIGHT", column.frame, "TOPRIGHT", 0, -headerHeight)
    end
    row.stackHost:SetHeight(rowHeight)
    row.stackHost:SetWidth(valueWidth)
    row.nameText:SetWidth(nameWidth)
    local textParent = row.textLayer or row.frame
    row.nameText:ClearAllPoints()
    row.nameText:SetPoint("LEFT", textParent, "LEFT", ACCENT_WIDTH + NAME_PAD, 0)
    row.stackHost:ClearAllPoints()
    row.stackHost:SetPoint("RIGHT", textParent, "RIGHT", -VALUE_PAD, 0)
    RaiseTextLayer(row, extraMinLevel)
end

---@param row DebuffMonitorRow
---@param member DebuffMonitorMember
local function ApplyMemberVisuals(row, member)
    SetTruncatedText(row.nameText, member.name)
    local Unit = ns.Api.Unit
    local color = Colors.Text.OVERLAY
    if Unit and Unit.GetClassColor then
        color = Unit.GetClassColor(member.classFile) or color
    end
    row.nameText:SetTextColor(Widgets.UnpackColor(color))
    ApplyTextShadow(row.nameText)
    row.accent:SetColorTexture(Widgets.UnpackColor(color))
end

---@param row DebuffMonitorRow
local function ClearVisuals(row)
    row.sparkFollowFill = false
    row.nameText:SetText("")
    row.stackText:SetText("")
    SetMockBar(row, 0)
end

---@param row DebuffMonitorRow
---@param displayMode string
---@param value number|nil
---@param appearance DebuffMonitorAppearance
local function ApplyMockVisuals(row, displayMode, value, appearance)
    if value ~= nil then
        row.stackText:SetText(FormatMockValue(displayMode, value))
        SetMockBar(row, MockRatio(displayMode, value, appearance))
    else
        row.stackText:SetText("")
        SetMockBar(row, 0)
    end
end

Row.CoalesceNumber = CoalesceNumber
Row.ColorTex = ColorTex
Row.ApplyTextShadow = ApplyTextShadow
Row.ApplyFont = ApplyFont
Row.MockValue = MockValue
Row.RaiseTextLayer = RaiseTextLayer
Row.ApplyRowFonts = ApplyRowFonts
Row.PaintBar = PaintBar
Row.PaintPanel = PaintPanel
Row.EnsureLiveStackText = EnsureLiveStackText
Row.HideLiveStack = HideLiveStack
Row.ShowLiveStack = ShowLiveStack
Row.CreateRow = CreateRow
Row.PlaceRow = PlaceRow
Row.ApplyMemberVisuals = ApplyMemberVisuals
Row.ClearVisuals = ClearVisuals
Row.ApplyMockVisuals = ApplyMockVisuals

Internal.Constants = Constants
Internal.Row = Row
