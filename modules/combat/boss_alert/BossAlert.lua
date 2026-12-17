local _, ns = ...
local Assets = ns.Assets
local Theme = ns.Theme
local Color = ns.Color
local SharedMedia = ns.SharedMedia
local Util = ns.Util

-- Same range as the combat timer window scale control.
local CALLOUT_SCALE_MIN = 0.8
local CALLOUT_SCALE_MAX = 1.5
local CALLOUT_SCALE_STEP = 0.05

local CALLOUT_COUNTDOWN_FONT_SIZE_MIN = 24
local CALLOUT_COUNTDOWN_FONT_SIZE_MAX = 80
local CALLOUT_COUNTDOWN_FONT_SIZE_STEP = 1

local DEBUFF_MONITOR_ROW_HEIGHT_DEFAULT = 20
local DEBUFF_MONITOR_ROW_HEIGHT_MIN = 16
local DEBUFF_MONITOR_ROW_HEIGHT_MAX = 32
local DEBUFF_MONITOR_ROW_HEIGHT_STEP = 1
local DEBUFF_MONITOR_ROW_GAP_DEFAULT = 2
local DEBUFF_MONITOR_ROW_GAP_MIN = 0
local DEBUFF_MONITOR_ROW_GAP_MAX = 5
local DEBUFF_MONITOR_ROW_GAP_STEP = 1
local DEBUFF_MONITOR_COLUMN_GAP_DEFAULT = 4
local DEBUFF_MONITOR_COLUMN_GAP_MIN = 0
local DEBUFF_MONITOR_COLUMN_GAP_MAX = 24
local DEBUFF_MONITOR_COLUMN_GAP_STEP = 1
local DEBUFF_MONITOR_NAME_COLUMN_WIDTH_DEFAULT = 140
local DEBUFF_MONITOR_NAME_COLUMN_WIDTH_MIN = 64
local DEBUFF_MONITOR_NAME_COLUMN_WIDTH_MAX = 200
local DEBUFF_MONITOR_NAME_COLUMN_WIDTH_STEP = 1
local DEBUFF_MONITOR_NAME_FONT_SIZE_DEFAULT = 15
local DEBUFF_MONITOR_NAME_FONT_SIZE_MIN = 8
local DEBUFF_MONITOR_NAME_FONT_SIZE_MAX = 20
local DEBUFF_MONITOR_NAME_FONT_SIZE_STEP = 1
local DEBUFF_MONITOR_VALUE_FONT_SIZE_DEFAULT = 15
local DEBUFF_MONITOR_VALUE_FONT_SIZE_MIN = 10
local DEBUFF_MONITOR_VALUE_FONT_SIZE_MAX = 28
local DEBUFF_MONITOR_VALUE_FONT_SIZE_STEP = 1
local DEBUFF_MONITOR_BAR_TEXTURE_DEFAULT = Assets.STATUS_BAR_TEXTURE_DEFAULT
local DEBUFF_MONITOR_BACKGROUND_OPACITY_DEFAULT = 0.03
local DEBUFF_MONITOR_BACKGROUND_OPACITY_MIN = 0
local DEBUFF_MONITOR_BACKGROUND_OPACITY_MAX = 1
local DEBUFF_MONITOR_BACKGROUND_OPACITY_STEP = 0.01
local DEBUFF_MONITOR_BAR_OPACITY_DEFAULT = 0.24
local DEBUFF_MONITOR_BAR_OPACITY_MIN = 0
local DEBUFF_MONITOR_BAR_OPACITY_MAX = 1
local DEBUFF_MONITOR_BAR_OPACITY_STEP = 0.01

local RAID_FRAME_HIGHLIGHT_THICKNESS_DEFAULT = 2
local RAID_FRAME_HIGHLIGHT_THICKNESS_MIN = 1
local RAID_FRAME_HIGHLIGHT_THICKNESS_MAX = 5
local RAID_FRAME_HIGHLIGHT_THICKNESS_STEP = 1
local RAID_FRAME_HIGHLIGHT_INSET_DEFAULT = 0
local RAID_FRAME_HIGHLIGHT_INSET_MIN = -4
local RAID_FRAME_HIGHLIGHT_INSET_MAX = 4
local RAID_FRAME_HIGHLIGHT_INSET_STEP = 1
local RAID_FRAME_HIGHLIGHT_SHADOW_ALPHA_DEFAULT = 0.60
local RAID_FRAME_HIGHLIGHT_SHADOW_ALPHA_MIN = 0
local RAID_FRAME_HIGHLIGHT_SHADOW_ALPHA_MAX = 0.85
local RAID_FRAME_HIGHLIGHT_SHADOW_ALPHA_STEP = 0.05
local RAID_FRAME_HIGHLIGHT_CYCLE_DURATION_DEFAULT = 2.2
local RAID_FRAME_HIGHLIGHT_CYCLE_DURATION_MIN = 1.2
local RAID_FRAME_HIGHLIGHT_CYCLE_DURATION_MAX = 4.0
local RAID_FRAME_HIGHLIGHT_CYCLE_DURATION_STEP = 0.1
local RAID_FRAME_HIGHLIGHT_CORNER_ACCENTS_DEFAULT = false
local RAID_FRAME_HIGHLIGHT_IGNORE_RANGE_ALPHA_DEFAULT = true

local function CalloutStyle()
    return Theme.FontStyles[Theme.Fonts.CALLOUT]
end

local function DefaultCalloutAlertFontColor()
    local color = CalloutStyle().color
    return { r = color.r, g = color.g, b = color.b }
end

---@return RgbColor
local function DefaultRaidFrameHighlightPreviewColor()
    return { r = 1, g = 0.84, b = 0 }
end

---Accepts either `{ r, g, b }` or `{ [1], [2], [3] }` RGB tables and clamps channels to 0–1.
---@param color any
---@return RgbColor|nil
local function NormalizeHighlightColor(color)
    if
        type(color) == "table"
        and type(color[1]) == "number"
        and type(color[2]) == "number"
        and type(color[3]) == "number"
    then
        return Color.Normalize({ r = color[1], g = color[2], b = color[3] })
    end
    return Color.Normalize(color)
end

---@return number
local function DefaultCalloutCountdownFontSize()
    return 50
end

---@class BossAlertCallout
---@field scale number
---@field alertFont string
---@field countdownFontSize number
---@field alertFontColor RgbColor
---@field tts boolean

---A fresh callout-feature record, including a new color table, on every call.
---@return BossAlertCallout
local function NewCalloutSettings()
    return {
        -- Scale of the callout message. 1 matches the existing HUD.
        scale = 1,
        alertFont = SharedMedia.FONT_DEFAULT,
        -- Point size of the countdown. The alert body uses the CALLOUT face size and the scale slider.
        countdownFontSize = DefaultCalloutCountdownFontSize(),
        alertFontColor = DefaultCalloutAlertFontColor(),
        -- When true, a new callout message is spoken with the client's TTS voice.
        tts = false,
    }
end

---@class BossAlertDebuffMonitor
---@field rowHeight number
---@field rowGap number
---@field columnGap number
---@field nameColumnWidth number
---@field nameFontSize number
---@field valueFontSize number
---@field barTexture string
---@field backgroundOpacity number
---@field barOpacity number

---A fresh debuff-monitor appearance record on every call.
---@return BossAlertDebuffMonitor
local function NewDebuffMonitorSettings()
    return {
        rowHeight = DEBUFF_MONITOR_ROW_HEIGHT_DEFAULT,
        rowGap = DEBUFF_MONITOR_ROW_GAP_DEFAULT,
        columnGap = DEBUFF_MONITOR_COLUMN_GAP_DEFAULT,
        nameColumnWidth = DEBUFF_MONITOR_NAME_COLUMN_WIDTH_DEFAULT,
        nameFontSize = DEBUFF_MONITOR_NAME_FONT_SIZE_DEFAULT,
        valueFontSize = DEBUFF_MONITOR_VALUE_FONT_SIZE_DEFAULT,
        barTexture = DEBUFF_MONITOR_BAR_TEXTURE_DEFAULT,
        backgroundOpacity = DEBUFF_MONITOR_BACKGROUND_OPACITY_DEFAULT,
        barOpacity = DEBUFF_MONITOR_BAR_OPACITY_DEFAULT,
    }
end

---@class BossAlertRaidFrameHighlight
---@field thickness number
---@field inset number
---@field shadowAlpha number
---@field cycleDuration number
---@field cornerAccents boolean
---@field ignoreRangeAlpha boolean
---@field previewColor RgbColor

---A fresh raid-frame highlight style record, including a new color table, on every call.
---@return BossAlertRaidFrameHighlight
local function NewRaidFrameHighlightSettings()
    return {
        thickness = RAID_FRAME_HIGHLIGHT_THICKNESS_DEFAULT,
        inset = RAID_FRAME_HIGHLIGHT_INSET_DEFAULT,
        shadowAlpha = RAID_FRAME_HIGHLIGHT_SHADOW_ALPHA_DEFAULT,
        cycleDuration = RAID_FRAME_HIGHLIGHT_CYCLE_DURATION_DEFAULT,
        cornerAccents = RAID_FRAME_HIGHLIGHT_CORNER_ACCENTS_DEFAULT,
        ignoreRangeAlpha = RAID_FRAME_HIGHLIGHT_IGNORE_RANGE_ALPHA_DEFAULT,
        previewColor = DefaultRaidFrameHighlightPreviewColor(),
    }
end

---@class BossAlert: Module
---@field OnCalloutAppearanceChanged fun(self: BossAlert)|nil  Defined by the UI file; called when callout look settings change.
---@field OnDebuffMonitorAppearanceChanged fun(self: BossAlert)|nil  Defined by the UI file; called when global DebuffMonitor settings change.
---@field OnDebuffMonitorPreviewChanged fun(self: BossAlert)|nil  Defined by the UI file; called when DebuffMonitor preview toggles.
---@field OnRaidFrameHighlightStyleChanged fun(self: BossAlert)|nil  Defined by the UI file; called when raid frame highlight settings change.
local BossAlert = ns.Modules.New("BossAlert", {
    defaults = {
        callout = NewCalloutSettings(),
        debuffMonitor = NewDebuffMonitorSettings(),
        raidFrameHighlight = NewRaidFrameHighlightSettings(),
    },
})

BossAlert.CALLOUT_SCALE_MIN = CALLOUT_SCALE_MIN
BossAlert.CALLOUT_SCALE_MAX = CALLOUT_SCALE_MAX
BossAlert.CALLOUT_SCALE_STEP = CALLOUT_SCALE_STEP
BossAlert.CALLOUT_COUNTDOWN_FONT_SIZE_MIN = CALLOUT_COUNTDOWN_FONT_SIZE_MIN
BossAlert.CALLOUT_COUNTDOWN_FONT_SIZE_MAX = CALLOUT_COUNTDOWN_FONT_SIZE_MAX
BossAlert.CALLOUT_COUNTDOWN_FONT_SIZE_STEP = CALLOUT_COUNTDOWN_FONT_SIZE_STEP
BossAlert.CALLOUT_ALERT_FONT_DEFAULT = SharedMedia.FONT_DEFAULT

BossAlert.DEBUFF_MONITOR_ROW_HEIGHT_DEFAULT = DEBUFF_MONITOR_ROW_HEIGHT_DEFAULT
BossAlert.DEBUFF_MONITOR_ROW_HEIGHT_MIN = DEBUFF_MONITOR_ROW_HEIGHT_MIN
BossAlert.DEBUFF_MONITOR_ROW_HEIGHT_MAX = DEBUFF_MONITOR_ROW_HEIGHT_MAX
BossAlert.DEBUFF_MONITOR_ROW_HEIGHT_STEP = DEBUFF_MONITOR_ROW_HEIGHT_STEP
BossAlert.DEBUFF_MONITOR_ROW_GAP_DEFAULT = DEBUFF_MONITOR_ROW_GAP_DEFAULT
BossAlert.DEBUFF_MONITOR_ROW_GAP_MIN = DEBUFF_MONITOR_ROW_GAP_MIN
BossAlert.DEBUFF_MONITOR_ROW_GAP_MAX = DEBUFF_MONITOR_ROW_GAP_MAX
BossAlert.DEBUFF_MONITOR_ROW_GAP_STEP = DEBUFF_MONITOR_ROW_GAP_STEP
BossAlert.DEBUFF_MONITOR_COLUMN_GAP_DEFAULT = DEBUFF_MONITOR_COLUMN_GAP_DEFAULT
BossAlert.DEBUFF_MONITOR_COLUMN_GAP_MIN = DEBUFF_MONITOR_COLUMN_GAP_MIN
BossAlert.DEBUFF_MONITOR_COLUMN_GAP_MAX = DEBUFF_MONITOR_COLUMN_GAP_MAX
BossAlert.DEBUFF_MONITOR_COLUMN_GAP_STEP = DEBUFF_MONITOR_COLUMN_GAP_STEP
BossAlert.DEBUFF_MONITOR_NAME_COLUMN_WIDTH_DEFAULT = DEBUFF_MONITOR_NAME_COLUMN_WIDTH_DEFAULT
BossAlert.DEBUFF_MONITOR_NAME_COLUMN_WIDTH_MIN = DEBUFF_MONITOR_NAME_COLUMN_WIDTH_MIN
BossAlert.DEBUFF_MONITOR_NAME_COLUMN_WIDTH_MAX = DEBUFF_MONITOR_NAME_COLUMN_WIDTH_MAX
BossAlert.DEBUFF_MONITOR_NAME_COLUMN_WIDTH_STEP = DEBUFF_MONITOR_NAME_COLUMN_WIDTH_STEP
BossAlert.DEBUFF_MONITOR_NAME_FONT_SIZE_DEFAULT = DEBUFF_MONITOR_NAME_FONT_SIZE_DEFAULT
BossAlert.DEBUFF_MONITOR_NAME_FONT_SIZE_MIN = DEBUFF_MONITOR_NAME_FONT_SIZE_MIN
BossAlert.DEBUFF_MONITOR_NAME_FONT_SIZE_MAX = DEBUFF_MONITOR_NAME_FONT_SIZE_MAX
BossAlert.DEBUFF_MONITOR_NAME_FONT_SIZE_STEP = DEBUFF_MONITOR_NAME_FONT_SIZE_STEP
BossAlert.DEBUFF_MONITOR_VALUE_FONT_SIZE_DEFAULT = DEBUFF_MONITOR_VALUE_FONT_SIZE_DEFAULT
BossAlert.DEBUFF_MONITOR_VALUE_FONT_SIZE_MIN = DEBUFF_MONITOR_VALUE_FONT_SIZE_MIN
BossAlert.DEBUFF_MONITOR_VALUE_FONT_SIZE_MAX = DEBUFF_MONITOR_VALUE_FONT_SIZE_MAX
BossAlert.DEBUFF_MONITOR_VALUE_FONT_SIZE_STEP = DEBUFF_MONITOR_VALUE_FONT_SIZE_STEP
BossAlert.DEBUFF_MONITOR_BAR_TEXTURE_DEFAULT = DEBUFF_MONITOR_BAR_TEXTURE_DEFAULT
BossAlert.DEBUFF_MONITOR_BACKGROUND_OPACITY_DEFAULT = DEBUFF_MONITOR_BACKGROUND_OPACITY_DEFAULT
BossAlert.DEBUFF_MONITOR_BACKGROUND_OPACITY_MIN = DEBUFF_MONITOR_BACKGROUND_OPACITY_MIN
BossAlert.DEBUFF_MONITOR_BACKGROUND_OPACITY_MAX = DEBUFF_MONITOR_BACKGROUND_OPACITY_MAX
BossAlert.DEBUFF_MONITOR_BACKGROUND_OPACITY_STEP = DEBUFF_MONITOR_BACKGROUND_OPACITY_STEP
BossAlert.DEBUFF_MONITOR_BAR_OPACITY_DEFAULT = DEBUFF_MONITOR_BAR_OPACITY_DEFAULT
BossAlert.DEBUFF_MONITOR_BAR_OPACITY_MIN = DEBUFF_MONITOR_BAR_OPACITY_MIN
BossAlert.DEBUFF_MONITOR_BAR_OPACITY_MAX = DEBUFF_MONITOR_BAR_OPACITY_MAX
BossAlert.DEBUFF_MONITOR_BAR_OPACITY_STEP = DEBUFF_MONITOR_BAR_OPACITY_STEP

BossAlert.RAID_FRAME_HIGHLIGHT_THICKNESS_DEFAULT = RAID_FRAME_HIGHLIGHT_THICKNESS_DEFAULT
BossAlert.RAID_FRAME_HIGHLIGHT_THICKNESS_MIN = RAID_FRAME_HIGHLIGHT_THICKNESS_MIN
BossAlert.RAID_FRAME_HIGHLIGHT_THICKNESS_MAX = RAID_FRAME_HIGHLIGHT_THICKNESS_MAX
BossAlert.RAID_FRAME_HIGHLIGHT_THICKNESS_STEP = RAID_FRAME_HIGHLIGHT_THICKNESS_STEP
BossAlert.RAID_FRAME_HIGHLIGHT_INSET_DEFAULT = RAID_FRAME_HIGHLIGHT_INSET_DEFAULT
BossAlert.RAID_FRAME_HIGHLIGHT_INSET_MIN = RAID_FRAME_HIGHLIGHT_INSET_MIN
BossAlert.RAID_FRAME_HIGHLIGHT_INSET_MAX = RAID_FRAME_HIGHLIGHT_INSET_MAX
BossAlert.RAID_FRAME_HIGHLIGHT_INSET_STEP = RAID_FRAME_HIGHLIGHT_INSET_STEP
BossAlert.RAID_FRAME_HIGHLIGHT_SHADOW_ALPHA_DEFAULT = RAID_FRAME_HIGHLIGHT_SHADOW_ALPHA_DEFAULT
BossAlert.RAID_FRAME_HIGHLIGHT_SHADOW_ALPHA_MIN = RAID_FRAME_HIGHLIGHT_SHADOW_ALPHA_MIN
BossAlert.RAID_FRAME_HIGHLIGHT_SHADOW_ALPHA_MAX = RAID_FRAME_HIGHLIGHT_SHADOW_ALPHA_MAX
BossAlert.RAID_FRAME_HIGHLIGHT_SHADOW_ALPHA_STEP = RAID_FRAME_HIGHLIGHT_SHADOW_ALPHA_STEP
BossAlert.RAID_FRAME_HIGHLIGHT_CYCLE_DURATION_DEFAULT = RAID_FRAME_HIGHLIGHT_CYCLE_DURATION_DEFAULT
BossAlert.RAID_FRAME_HIGHLIGHT_CYCLE_DURATION_MIN = RAID_FRAME_HIGHLIGHT_CYCLE_DURATION_MIN
BossAlert.RAID_FRAME_HIGHLIGHT_CYCLE_DURATION_MAX = RAID_FRAME_HIGHLIGHT_CYCLE_DURATION_MAX
BossAlert.RAID_FRAME_HIGHLIGHT_CYCLE_DURATION_STEP = RAID_FRAME_HIGHLIGHT_CYCLE_DURATION_STEP
BossAlert.RAID_FRAME_HIGHLIGHT_CORNER_ACCENTS_DEFAULT = RAID_FRAME_HIGHLIGHT_CORNER_ACCENTS_DEFAULT
BossAlert.RAID_FRAME_HIGHLIGHT_IGNORE_RANGE_ALPHA_DEFAULT = RAID_FRAME_HIGHLIGHT_IGNORE_RANGE_ALPHA_DEFAULT

local function NotifyCalloutAppearanceChanged()
    if BossAlert.OnCalloutAppearanceChanged then
        BossAlert:OnCalloutAppearanceChanged()
    end
end

local function NotifyDebuffMonitorAppearanceChanged()
    if BossAlert.OnDebuffMonitorAppearanceChanged then
        BossAlert:OnDebuffMonitorAppearanceChanged()
    end
end

local function NotifyRaidFrameHighlightStyleChanged()
    if BossAlert.OnRaidFrameHighlightStyleChanged then
        BossAlert:OnRaidFrameHighlightStyleChanged()
    end
end

local debuffMonitorPreviewing = false

local function NotifyDebuffMonitorPreviewChanged()
    if BossAlert.OnDebuffMonitorPreviewChanged then
        BossAlert:OnDebuffMonitorPreviewChanged()
    end
end

---@return boolean
function BossAlert:IsDebuffMonitorPreviewing()
    return debuffMonitorPreviewing == true
end

---@param enabled boolean
function BossAlert:SetDebuffMonitorPreviewing(enabled)
    enabled = enabled == true
    if debuffMonitorPreviewing == enabled then
        return
    end
    debuffMonitorPreviewing = enabled
    NotifyDebuffMonitorPreviewChanged()
end

---@return BossAlertDebuffMonitor
local function DebuffMonitorSettings(self)
    local settings = self.db.debuffMonitor
    if type(settings) ~= "table" then
        settings = NewDebuffMonitorSettings()
        self.db.debuffMonitor = settings
    end
    return settings
end

---@return BossAlertRaidFrameHighlight
local function RaidFrameHighlightSettings(self)
    local settings = self.db.raidFrameHighlight
    if type(settings) ~= "table" then
        settings = NewRaidFrameHighlightSettings()
        self.db.raidFrameHighlight = settings
    end
    return settings
end

---@return BossAlertCallout
local function CalloutSettings(self)
    local settings = self.db.callout
    if type(settings) ~= "table" then
        settings = NewCalloutSettings()
        self.db.callout = settings
    end
    return settings
end

local function SanitizeCalloutAlertFontColor(settings)
    local alertFontColor = Color.Normalize(settings.alertFontColor) or DefaultCalloutAlertFontColor()
    if type(settings.alertFontColor) ~= "table" then
        settings.alertFontColor = { r = alertFontColor.r, g = alertFontColor.g, b = alertFontColor.b }
        return
    end
    Color.Copy(settings.alertFontColor, alertFontColor)
end

---@return number
function BossAlert:GetCalloutScale()
    return Util.Snap(CalloutSettings(self).scale, CALLOUT_SCALE_MIN, CALLOUT_SCALE_MAX, CALLOUT_SCALE_STEP)
end

---@param scale number
function BossAlert:SetCalloutScale(scale)
    assert(type(scale) == "number", "Bad callout scale")
    scale = Util.Snap(scale, CALLOUT_SCALE_MIN, CALLOUT_SCALE_MAX, CALLOUT_SCALE_STEP)
    local settings = CalloutSettings(self)
    if settings.scale == scale then
        return
    end
    settings.scale = scale
    NotifyCalloutAppearanceChanged()
end

---@return string
function BossAlert:GetCalloutAlertFont()
    local font = CalloutSettings(self).alertFont
    if type(font) ~= "string" or font == "" then
        return SharedMedia.FONT_DEFAULT
    end
    return font
end

---@param font string
function BossAlert:SetCalloutAlertFont(font)
    assert(type(font) == "string" and font ~= "", "Bad callout alert font")
    local settings = CalloutSettings(self)
    if settings.alertFont == font then
        return
    end
    settings.alertFont = font
    NotifyCalloutAppearanceChanged()
end

---@return number
function BossAlert:GetCalloutCountdownFontSize()
    return Util.Snap(
        CalloutSettings(self).countdownFontSize,
        CALLOUT_COUNTDOWN_FONT_SIZE_MIN,
        CALLOUT_COUNTDOWN_FONT_SIZE_MAX,
        CALLOUT_COUNTDOWN_FONT_SIZE_STEP
    )
end

---@param size number
function BossAlert:SetCalloutCountdownFontSize(size)
    assert(type(size) == "number", "Bad callout countdown font size")
    size = Util.Snap(
        size,
        CALLOUT_COUNTDOWN_FONT_SIZE_MIN,
        CALLOUT_COUNTDOWN_FONT_SIZE_MAX,
        CALLOUT_COUNTDOWN_FONT_SIZE_STEP
    )
    local settings = CalloutSettings(self)
    if settings.countdownFontSize == size then
        return
    end
    settings.countdownFontSize = size
    NotifyCalloutAppearanceChanged()
end

---@return RgbColor
function BossAlert:GetCalloutAlertFontColor()
    return Color.Normalize(CalloutSettings(self).alertFontColor) or DefaultCalloutAlertFontColor()
end

---@param color RgbColor
function BossAlert:SetCalloutAlertFontColor(color)
    local next = Color.Normalize(color)
    assert(next ~= nil, "Bad callout alert font color")
    local settings = CalloutSettings(self)
    local saved = settings.alertFontColor
    if type(saved) ~= "table" then
        settings.alertFontColor = { r = next.r, g = next.g, b = next.b }
        NotifyCalloutAppearanceChanged()
        return
    end
    if Color.Equal(saved, next) then
        return
    end
    Color.Copy(saved, next)
    NotifyCalloutAppearanceChanged()
end

---File path for the selected alert-body face. Unset or "default" keeps the existing CALLOUT face.
---@return string
function BossAlert:GetCalloutAlertFontPath()
    return SharedMedia.ResolveFontPath(self:GetCalloutAlertFont()) or CalloutStyle().path
end

function BossAlert:ResetCalloutAppearance()
    local settings = CalloutSettings(self)
    local defaults = NewCalloutSettings()
    settings.scale = defaults.scale
    settings.alertFont = defaults.alertFont
    settings.countdownFontSize = defaults.countdownFontSize
    if type(settings.alertFontColor) ~= "table" then
        settings.alertFontColor = defaults.alertFontColor
    else
        Color.Copy(settings.alertFontColor, defaults.alertFontColor)
    end
    NotifyCalloutAppearanceChanged()
end

---@return boolean
function BossAlert:IsCalloutTtsEnabled()
    return CalloutSettings(self).tts == true
end

---@type CalloutSpeechScheduler|nil
local calloutSpeechScheduler

---@return CalloutSpeechScheduler
local function SpeechScheduler()
    if not calloutSpeechScheduler then
        calloutSpeechScheduler = ns.CalloutSpeechScheduler.New({
            isEnabled = function()
                return BossAlert:IsCalloutTtsEnabled()
            end,
        })
    end
    return calloutSpeechScheduler
end

---@param enabled boolean
function BossAlert:SetCalloutTtsEnabled(enabled)
    enabled = enabled == true
    local settings = CalloutSettings(self)
    if settings.tts == enabled then
        return
    end
    settings.tts = enabled
    if calloutSpeechScheduler then
        calloutSpeechScheduler:Sync()
    end
end

function BossAlert:SpeakCurrentCallout()
    SpeechScheduler():Sync()
end

---Starts callout TTS scheduling. Called from OnEnable.
function BossAlert:ListenForCalloutTts()
    SpeechScheduler():Start()
end

---Resolved callout look for CalloutMessage. Unset fields match the existing CALLOUT setup.
---@return CalloutMessageAppearance
function BossAlert:GetCalloutAppearance()
    local color = self:GetCalloutAlertFontColor()
    return {
        scale = self:GetCalloutScale(),
        fontPath = self:GetCalloutAlertFontPath(),
        fontSize = self:GetCalloutCountdownFontSize(),
        fontColor = { r = color.r, g = color.g, b = color.b },
    }
end

---@return number
function BossAlert:GetDebuffMonitorRowHeight()
    return Util.Snap(
        DebuffMonitorSettings(self).rowHeight,
        DEBUFF_MONITOR_ROW_HEIGHT_MIN,
        DEBUFF_MONITOR_ROW_HEIGHT_MAX,
        DEBUFF_MONITOR_ROW_HEIGHT_STEP
    )
end

---@param height number
function BossAlert:SetDebuffMonitorRowHeight(height)
    assert(type(height) == "number", "Bad debuff monitor row height")
    height = Util.Snap(
        height,
        DEBUFF_MONITOR_ROW_HEIGHT_MIN,
        DEBUFF_MONITOR_ROW_HEIGHT_MAX,
        DEBUFF_MONITOR_ROW_HEIGHT_STEP
    )
    local settings = DebuffMonitorSettings(self)
    if settings.rowHeight == height then
        return
    end
    settings.rowHeight = height
    NotifyDebuffMonitorAppearanceChanged()
end

---@return number
function BossAlert:GetDebuffMonitorRowGap()
    return Util.Snap(
        DebuffMonitorSettings(self).rowGap,
        DEBUFF_MONITOR_ROW_GAP_MIN,
        DEBUFF_MONITOR_ROW_GAP_MAX,
        DEBUFF_MONITOR_ROW_GAP_STEP
    )
end

---@param gap number
function BossAlert:SetDebuffMonitorRowGap(gap)
    assert(type(gap) == "number", "Bad debuff monitor row gap")
    gap = Util.Snap(gap, DEBUFF_MONITOR_ROW_GAP_MIN, DEBUFF_MONITOR_ROW_GAP_MAX, DEBUFF_MONITOR_ROW_GAP_STEP)
    local settings = DebuffMonitorSettings(self)
    if settings.rowGap == gap then
        return
    end
    settings.rowGap = gap
    NotifyDebuffMonitorAppearanceChanged()
end

---@return number
function BossAlert:GetDebuffMonitorColumnGap()
    return Util.Snap(
        DebuffMonitorSettings(self).columnGap,
        DEBUFF_MONITOR_COLUMN_GAP_MIN,
        DEBUFF_MONITOR_COLUMN_GAP_MAX,
        DEBUFF_MONITOR_COLUMN_GAP_STEP
    )
end

---@param gap number
function BossAlert:SetDebuffMonitorColumnGap(gap)
    assert(type(gap) == "number", "Bad debuff monitor column gap")
    gap = Util.Snap(
        gap,
        DEBUFF_MONITOR_COLUMN_GAP_MIN,
        DEBUFF_MONITOR_COLUMN_GAP_MAX,
        DEBUFF_MONITOR_COLUMN_GAP_STEP
    )
    local settings = DebuffMonitorSettings(self)
    if settings.columnGap == gap then
        return
    end
    settings.columnGap = gap
    NotifyDebuffMonitorAppearanceChanged()
end

---@return number
function BossAlert:GetDebuffMonitorNameColumnWidth()
    return Util.Snap(
        DebuffMonitorSettings(self).nameColumnWidth,
        DEBUFF_MONITOR_NAME_COLUMN_WIDTH_MIN,
        DEBUFF_MONITOR_NAME_COLUMN_WIDTH_MAX,
        DEBUFF_MONITOR_NAME_COLUMN_WIDTH_STEP
    )
end

---@param width number
function BossAlert:SetDebuffMonitorNameColumnWidth(width)
    assert(type(width) == "number", "Bad debuff monitor name column width")
    width = Util.Snap(
        width,
        DEBUFF_MONITOR_NAME_COLUMN_WIDTH_MIN,
        DEBUFF_MONITOR_NAME_COLUMN_WIDTH_MAX,
        DEBUFF_MONITOR_NAME_COLUMN_WIDTH_STEP
    )
    local settings = DebuffMonitorSettings(self)
    if settings.nameColumnWidth == width then
        return
    end
    settings.nameColumnWidth = width
    NotifyDebuffMonitorAppearanceChanged()
end

---@return number
function BossAlert:GetDebuffMonitorNameFontSize()
    return Util.Snap(
        DebuffMonitorSettings(self).nameFontSize,
        DEBUFF_MONITOR_NAME_FONT_SIZE_MIN,
        DEBUFF_MONITOR_NAME_FONT_SIZE_MAX,
        DEBUFF_MONITOR_NAME_FONT_SIZE_STEP
    )
end

---@param size number
function BossAlert:SetDebuffMonitorNameFontSize(size)
    assert(type(size) == "number", "Bad debuff monitor name font size")
    size = Util.Snap(
        size,
        DEBUFF_MONITOR_NAME_FONT_SIZE_MIN,
        DEBUFF_MONITOR_NAME_FONT_SIZE_MAX,
        DEBUFF_MONITOR_NAME_FONT_SIZE_STEP
    )
    local settings = DebuffMonitorSettings(self)
    if settings.nameFontSize == size then
        return
    end
    settings.nameFontSize = size
    NotifyDebuffMonitorAppearanceChanged()
end

---@return number
function BossAlert:GetDebuffMonitorValueFontSize()
    return Util.Snap(
        DebuffMonitorSettings(self).valueFontSize,
        DEBUFF_MONITOR_VALUE_FONT_SIZE_MIN,
        DEBUFF_MONITOR_VALUE_FONT_SIZE_MAX,
        DEBUFF_MONITOR_VALUE_FONT_SIZE_STEP
    )
end

---@param size number
function BossAlert:SetDebuffMonitorValueFontSize(size)
    assert(type(size) == "number", "Bad debuff monitor value font size")
    size = Util.Snap(
        size,
        DEBUFF_MONITOR_VALUE_FONT_SIZE_MIN,
        DEBUFF_MONITOR_VALUE_FONT_SIZE_MAX,
        DEBUFF_MONITOR_VALUE_FONT_SIZE_STEP
    )
    local settings = DebuffMonitorSettings(self)
    if settings.valueFontSize == size then
        return
    end
    settings.valueFontSize = size
    NotifyDebuffMonitorAppearanceChanged()
end

---@return string
function BossAlert:GetDebuffMonitorBarTexture()
    local textureId = DebuffMonitorSettings(self).barTexture
    if SharedMedia.IsKnownStatusBarTexture(textureId) then
        return textureId
    end
    return DEBUFF_MONITOR_BAR_TEXTURE_DEFAULT
end

---@return string
function BossAlert:GetDebuffMonitorBarTexturePath()
    return SharedMedia.ResolveStatusBarTexturePath(self:GetDebuffMonitorBarTexture())
end

---@param textureId string
function BossAlert:SetDebuffMonitorBarTexture(textureId)
    assert(SharedMedia.IsKnownStatusBarTexture(textureId), "Unknown texture: " .. tostring(textureId))
    local settings = DebuffMonitorSettings(self)
    if settings.barTexture == textureId then
        return
    end
    settings.barTexture = textureId
    NotifyDebuffMonitorAppearanceChanged()
end

---@return number
function BossAlert:GetDebuffMonitorBackgroundOpacity()
    return Util.Snap(
        DebuffMonitorSettings(self).backgroundOpacity,
        DEBUFF_MONITOR_BACKGROUND_OPACITY_MIN,
        DEBUFF_MONITOR_BACKGROUND_OPACITY_MAX,
        DEBUFF_MONITOR_BACKGROUND_OPACITY_STEP
    )
end

---@param opacity number
function BossAlert:SetDebuffMonitorBackgroundOpacity(opacity)
    assert(type(opacity) == "number", "Bad debuff monitor background opacity")
    opacity = Util.Snap(
        opacity,
        DEBUFF_MONITOR_BACKGROUND_OPACITY_MIN,
        DEBUFF_MONITOR_BACKGROUND_OPACITY_MAX,
        DEBUFF_MONITOR_BACKGROUND_OPACITY_STEP
    )
    local settings = DebuffMonitorSettings(self)
    if settings.backgroundOpacity == opacity then
        return
    end
    settings.backgroundOpacity = opacity
    NotifyDebuffMonitorAppearanceChanged()
end

---@return number
function BossAlert:GetDebuffMonitorBarOpacity()
    return Util.Snap(
        DebuffMonitorSettings(self).barOpacity,
        DEBUFF_MONITOR_BAR_OPACITY_MIN,
        DEBUFF_MONITOR_BAR_OPACITY_MAX,
        DEBUFF_MONITOR_BAR_OPACITY_STEP
    )
end

---@param opacity number
function BossAlert:SetDebuffMonitorBarOpacity(opacity)
    assert(type(opacity) == "number", "Bad debuff monitor bar opacity")
    opacity = Util.Snap(
        opacity,
        DEBUFF_MONITOR_BAR_OPACITY_MIN,
        DEBUFF_MONITOR_BAR_OPACITY_MAX,
        DEBUFF_MONITOR_BAR_OPACITY_STEP
    )
    local settings = DebuffMonitorSettings(self)
    if settings.barOpacity == opacity then
        return
    end
    settings.barOpacity = opacity
    NotifyDebuffMonitorAppearanceChanged()
end

function BossAlert:ResetDebuffMonitorAppearance()
    local settings = DebuffMonitorSettings(self)
    local defaults = NewDebuffMonitorSettings()
    settings.rowHeight = defaults.rowHeight
    settings.rowGap = defaults.rowGap
    settings.columnGap = defaults.columnGap
    settings.nameColumnWidth = defaults.nameColumnWidth
    settings.nameFontSize = defaults.nameFontSize
    settings.valueFontSize = defaults.valueFontSize
    settings.barTexture = defaults.barTexture
    settings.backgroundOpacity = defaults.backgroundOpacity
    settings.barOpacity = defaults.barOpacity
    NotifyDebuffMonitorAppearanceChanged()
end

---Resolved shared look for DebuffMonitor. Per-instance fields (barColor, valueColor, layout, displayMode) are omitted.
---@return DebuffMonitorAppearance
function BossAlert:GetDebuffMonitorAppearance()
    return {
        rowHeight = self:GetDebuffMonitorRowHeight(),
        rowGap = self:GetDebuffMonitorRowGap(),
        columnGap = self:GetDebuffMonitorColumnGap(),
        nameColumnWidth = self:GetDebuffMonitorNameColumnWidth(),
        nameFontSize = self:GetDebuffMonitorNameFontSize(),
        valueFontSize = self:GetDebuffMonitorValueFontSize(),
        barTexture = self:GetDebuffMonitorBarTexturePath(),
        backgroundOpacity = self:GetDebuffMonitorBackgroundOpacity(),
        barOpacity = self:GetDebuffMonitorBarOpacity(),
    }
end

---@param settings BossAlertDebuffMonitor
local function SanitizeDebuffMonitor(settings)
    settings.rowHeight = Util.Snap(
        tonumber(settings.rowHeight) or DEBUFF_MONITOR_ROW_HEIGHT_DEFAULT,
        DEBUFF_MONITOR_ROW_HEIGHT_MIN,
        DEBUFF_MONITOR_ROW_HEIGHT_MAX,
        DEBUFF_MONITOR_ROW_HEIGHT_STEP
    )
    settings.rowGap = Util.Snap(
        tonumber(settings.rowGap) or DEBUFF_MONITOR_ROW_GAP_DEFAULT,
        DEBUFF_MONITOR_ROW_GAP_MIN,
        DEBUFF_MONITOR_ROW_GAP_MAX,
        DEBUFF_MONITOR_ROW_GAP_STEP
    )
    settings.columnGap = Util.Snap(
        tonumber(settings.columnGap) or DEBUFF_MONITOR_COLUMN_GAP_DEFAULT,
        DEBUFF_MONITOR_COLUMN_GAP_MIN,
        DEBUFF_MONITOR_COLUMN_GAP_MAX,
        DEBUFF_MONITOR_COLUMN_GAP_STEP
    )
    settings.nameColumnWidth = Util.Snap(
        tonumber(settings.nameColumnWidth) or DEBUFF_MONITOR_NAME_COLUMN_WIDTH_DEFAULT,
        DEBUFF_MONITOR_NAME_COLUMN_WIDTH_MIN,
        DEBUFF_MONITOR_NAME_COLUMN_WIDTH_MAX,
        DEBUFF_MONITOR_NAME_COLUMN_WIDTH_STEP
    )
    settings.nameFontSize = Util.Snap(
        tonumber(settings.nameFontSize) or DEBUFF_MONITOR_NAME_FONT_SIZE_DEFAULT,
        DEBUFF_MONITOR_NAME_FONT_SIZE_MIN,
        DEBUFF_MONITOR_NAME_FONT_SIZE_MAX,
        DEBUFF_MONITOR_NAME_FONT_SIZE_STEP
    )
    settings.valueFontSize = Util.Snap(
        tonumber(settings.valueFontSize) or DEBUFF_MONITOR_VALUE_FONT_SIZE_DEFAULT,
        DEBUFF_MONITOR_VALUE_FONT_SIZE_MIN,
        DEBUFF_MONITOR_VALUE_FONT_SIZE_MAX,
        DEBUFF_MONITOR_VALUE_FONT_SIZE_STEP
    )
    if not SharedMedia.IsKnownStatusBarTexture(settings.barTexture) then
        settings.barTexture = DEBUFF_MONITOR_BAR_TEXTURE_DEFAULT
    end
    settings.backgroundOpacity = Util.Snap(
        tonumber(settings.backgroundOpacity) or DEBUFF_MONITOR_BACKGROUND_OPACITY_DEFAULT,
        DEBUFF_MONITOR_BACKGROUND_OPACITY_MIN,
        DEBUFF_MONITOR_BACKGROUND_OPACITY_MAX,
        DEBUFF_MONITOR_BACKGROUND_OPACITY_STEP
    )
    settings.barOpacity = Util.Snap(
        tonumber(settings.barOpacity) or DEBUFF_MONITOR_BAR_OPACITY_DEFAULT,
        DEBUFF_MONITOR_BAR_OPACITY_MIN,
        DEBUFF_MONITOR_BAR_OPACITY_MAX,
        DEBUFF_MONITOR_BAR_OPACITY_STEP
    )
end

---@param settings BossAlertRaidFrameHighlight
local function SanitizeRaidFrameHighlight(settings)
    settings.thickness = Util.Snap(
        tonumber(settings.thickness) or RAID_FRAME_HIGHLIGHT_THICKNESS_DEFAULT,
        RAID_FRAME_HIGHLIGHT_THICKNESS_MIN,
        RAID_FRAME_HIGHLIGHT_THICKNESS_MAX,
        RAID_FRAME_HIGHLIGHT_THICKNESS_STEP
    )
    settings.inset = Util.Snap(
        tonumber(settings.inset) or RAID_FRAME_HIGHLIGHT_INSET_DEFAULT,
        RAID_FRAME_HIGHLIGHT_INSET_MIN,
        RAID_FRAME_HIGHLIGHT_INSET_MAX,
        RAID_FRAME_HIGHLIGHT_INSET_STEP
    )
    settings.shadowAlpha = Util.Snap(
        tonumber(settings.shadowAlpha) or RAID_FRAME_HIGHLIGHT_SHADOW_ALPHA_DEFAULT,
        RAID_FRAME_HIGHLIGHT_SHADOW_ALPHA_MIN,
        RAID_FRAME_HIGHLIGHT_SHADOW_ALPHA_MAX,
        RAID_FRAME_HIGHLIGHT_SHADOW_ALPHA_STEP
    )
    settings.cycleDuration = Util.Snap(
        tonumber(settings.cycleDuration) or RAID_FRAME_HIGHLIGHT_CYCLE_DURATION_DEFAULT,
        RAID_FRAME_HIGHLIGHT_CYCLE_DURATION_MIN,
        RAID_FRAME_HIGHLIGHT_CYCLE_DURATION_MAX,
        RAID_FRAME_HIGHLIGHT_CYCLE_DURATION_STEP
    )
    if type(settings.cornerAccents) ~= "boolean" then
        settings.cornerAccents = RAID_FRAME_HIGHLIGHT_CORNER_ACCENTS_DEFAULT
    end
    if type(settings.ignoreRangeAlpha) ~= "boolean" then
        settings.ignoreRangeAlpha = RAID_FRAME_HIGHLIGHT_IGNORE_RANGE_ALPHA_DEFAULT
    end
    local previewColor = NormalizeHighlightColor(settings.previewColor) or DefaultRaidFrameHighlightPreviewColor()
    settings.previewColor = { r = previewColor.r, g = previewColor.g, b = previewColor.b }
end

---@return number
function BossAlert:GetRaidFrameHighlightThickness()
    return Util.Snap(
        tonumber(RaidFrameHighlightSettings(self).thickness) or RAID_FRAME_HIGHLIGHT_THICKNESS_DEFAULT,
        RAID_FRAME_HIGHLIGHT_THICKNESS_MIN,
        RAID_FRAME_HIGHLIGHT_THICKNESS_MAX,
        RAID_FRAME_HIGHLIGHT_THICKNESS_STEP
    )
end

---@param thickness number
function BossAlert:SetRaidFrameHighlightThickness(thickness)
    assert(type(thickness) == "number", "Bad raid frame highlight thickness")
    thickness = Util.Snap(
        thickness,
        RAID_FRAME_HIGHLIGHT_THICKNESS_MIN,
        RAID_FRAME_HIGHLIGHT_THICKNESS_MAX,
        RAID_FRAME_HIGHLIGHT_THICKNESS_STEP
    )
    local settings = RaidFrameHighlightSettings(self)
    if settings.thickness == thickness then
        return
    end
    settings.thickness = thickness
    NotifyRaidFrameHighlightStyleChanged()
end

---@return number
function BossAlert:GetRaidFrameHighlightInset()
    return Util.Snap(
        tonumber(RaidFrameHighlightSettings(self).inset) or RAID_FRAME_HIGHLIGHT_INSET_DEFAULT,
        RAID_FRAME_HIGHLIGHT_INSET_MIN,
        RAID_FRAME_HIGHLIGHT_INSET_MAX,
        RAID_FRAME_HIGHLIGHT_INSET_STEP
    )
end

---@param inset number
function BossAlert:SetRaidFrameHighlightInset(inset)
    assert(type(inset) == "number", "Bad raid frame highlight inset")
    inset = Util.Snap(
        inset,
        RAID_FRAME_HIGHLIGHT_INSET_MIN,
        RAID_FRAME_HIGHLIGHT_INSET_MAX,
        RAID_FRAME_HIGHLIGHT_INSET_STEP
    )
    local settings = RaidFrameHighlightSettings(self)
    if settings.inset == inset then
        return
    end
    settings.inset = inset
    NotifyRaidFrameHighlightStyleChanged()
end

---@return number
function BossAlert:GetRaidFrameHighlightShadowAlpha()
    return Util.Snap(
        tonumber(RaidFrameHighlightSettings(self).shadowAlpha) or RAID_FRAME_HIGHLIGHT_SHADOW_ALPHA_DEFAULT,
        RAID_FRAME_HIGHLIGHT_SHADOW_ALPHA_MIN,
        RAID_FRAME_HIGHLIGHT_SHADOW_ALPHA_MAX,
        RAID_FRAME_HIGHLIGHT_SHADOW_ALPHA_STEP
    )
end

---@param alpha number
function BossAlert:SetRaidFrameHighlightShadowAlpha(alpha)
    assert(type(alpha) == "number", "Bad raid frame highlight shadow alpha")
    alpha = Util.Snap(
        alpha,
        RAID_FRAME_HIGHLIGHT_SHADOW_ALPHA_MIN,
        RAID_FRAME_HIGHLIGHT_SHADOW_ALPHA_MAX,
        RAID_FRAME_HIGHLIGHT_SHADOW_ALPHA_STEP
    )
    local settings = RaidFrameHighlightSettings(self)
    if settings.shadowAlpha == alpha then
        return
    end
    settings.shadowAlpha = alpha
    NotifyRaidFrameHighlightStyleChanged()
end

---@return number
function BossAlert:GetRaidFrameHighlightCycleDuration()
    return Util.Snap(
        tonumber(RaidFrameHighlightSettings(self).cycleDuration) or RAID_FRAME_HIGHLIGHT_CYCLE_DURATION_DEFAULT,
        RAID_FRAME_HIGHLIGHT_CYCLE_DURATION_MIN,
        RAID_FRAME_HIGHLIGHT_CYCLE_DURATION_MAX,
        RAID_FRAME_HIGHLIGHT_CYCLE_DURATION_STEP
    )
end

---@param duration number
function BossAlert:SetRaidFrameHighlightCycleDuration(duration)
    assert(type(duration) == "number", "Bad raid frame highlight cycle duration")
    duration = Util.Snap(
        duration,
        RAID_FRAME_HIGHLIGHT_CYCLE_DURATION_MIN,
        RAID_FRAME_HIGHLIGHT_CYCLE_DURATION_MAX,
        RAID_FRAME_HIGHLIGHT_CYCLE_DURATION_STEP
    )
    local settings = RaidFrameHighlightSettings(self)
    if settings.cycleDuration == duration then
        return
    end
    settings.cycleDuration = duration
    NotifyRaidFrameHighlightStyleChanged()
end

---@return boolean
function BossAlert:IsRaidFrameHighlightCornerAccentsEnabled()
    return RaidFrameHighlightSettings(self).cornerAccents == true
end

---@param enabled boolean
function BossAlert:SetRaidFrameHighlightCornerAccentsEnabled(enabled)
    enabled = enabled == true
    local settings = RaidFrameHighlightSettings(self)
    if settings.cornerAccents == enabled then
        return
    end
    settings.cornerAccents = enabled
    NotifyRaidFrameHighlightStyleChanged()
end

---@return boolean
function BossAlert:IsRaidFrameHighlightIgnoreRangeAlphaEnabled()
    local value = RaidFrameHighlightSettings(self).ignoreRangeAlpha
    if type(value) ~= "boolean" then
        return RAID_FRAME_HIGHLIGHT_IGNORE_RANGE_ALPHA_DEFAULT
    end
    return value
end

---@param enabled boolean
function BossAlert:SetRaidFrameHighlightIgnoreRangeAlphaEnabled(enabled)
    enabled = enabled == true
    local settings = RaidFrameHighlightSettings(self)
    if settings.ignoreRangeAlpha == enabled then
        return
    end
    settings.ignoreRangeAlpha = enabled
    NotifyRaidFrameHighlightStyleChanged()
end

---@return RgbColor
function BossAlert:GetRaidFrameHighlightPreviewColor()
    return NormalizeHighlightColor(RaidFrameHighlightSettings(self).previewColor)
        or DefaultRaidFrameHighlightPreviewColor()
end

---@param color RgbColor|number[]
function BossAlert:SetRaidFrameHighlightPreviewColor(color)
    local next = NormalizeHighlightColor(color)
    assert(next ~= nil, "Bad raid frame highlight preview color")
    local settings = RaidFrameHighlightSettings(self)
    local saved = settings.previewColor
    if type(saved) ~= "table" or saved.r == nil or saved.g == nil or saved.b == nil then
        settings.previewColor = { r = next.r, g = next.g, b = next.b }
        NotifyRaidFrameHighlightStyleChanged()
        return
    end
    if Color.Equal(saved, next) then
        return
    end
    Color.Copy(saved, next)
    NotifyRaidFrameHighlightStyleChanged()
end

function BossAlert:ResetRaidFrameHighlightStyle()
    local settings = RaidFrameHighlightSettings(self)
    local defaults = NewRaidFrameHighlightSettings()
    settings.thickness = defaults.thickness
    settings.inset = defaults.inset
    settings.shadowAlpha = defaults.shadowAlpha
    settings.cycleDuration = defaults.cycleDuration
    settings.cornerAccents = defaults.cornerAccents
    settings.ignoreRangeAlpha = defaults.ignoreRangeAlpha
    if type(settings.previewColor) ~= "table" then
        settings.previewColor = defaults.previewColor
    else
        Color.Copy(settings.previewColor, defaults.previewColor)
    end
    NotifyRaidFrameHighlightStyleChanged()
end

---Resolved base style for RaidFrameHighlightManager.SetStyleProvider.
---@return RaidFrameHighlightStyle
function BossAlert:GetRaidFrameHighlightStyle()
    local color = self:GetRaidFrameHighlightPreviewColor()
    return {
        color = { r = color.r, g = color.g, b = color.b },
        thickness = self:GetRaidFrameHighlightThickness(),
        inset = self:GetRaidFrameHighlightInset(),
        shadowAlpha = self:GetRaidFrameHighlightShadowAlpha(),
        cycleDuration = self:GetRaidFrameHighlightCycleDuration(),
        cornerAccents = self:IsRaidFrameHighlightCornerAccentsEnabled(),
        ignoreRangeAlpha = self:IsRaidFrameHighlightIgnoreRangeAlphaEnabled(),
    }
end

function BossAlert:OnInit()
    local settings = CalloutSettings(self)
    settings.scale = Util.Snap(tonumber(settings.scale) or 1, CALLOUT_SCALE_MIN, CALLOUT_SCALE_MAX, CALLOUT_SCALE_STEP)
    if type(settings.alertFont) ~= "string" or settings.alertFont == "" then
        settings.alertFont = SharedMedia.FONT_DEFAULT
    end
    settings.countdownFontSize = Util.Snap(
        tonumber(settings.countdownFontSize) or DefaultCalloutCountdownFontSize(),
        CALLOUT_COUNTDOWN_FONT_SIZE_MIN,
        CALLOUT_COUNTDOWN_FONT_SIZE_MAX,
        CALLOUT_COUNTDOWN_FONT_SIZE_STEP
    )
    SanitizeCalloutAlertFontColor(settings)
    settings.tts = settings.tts == true
    SanitizeDebuffMonitor(DebuffMonitorSettings(self))
    SanitizeRaidFrameHighlight(RaidFrameHighlightSettings(self))
end
