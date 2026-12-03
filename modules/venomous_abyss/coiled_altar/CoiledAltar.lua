local _, ns = ...
local Internals = ns.Modules.Internals("CoiledAltar")
local Util = ns.Util

-- Stable AddonCheck provider id; version is owned by AddonCheck, not this snapshot.
local ADDON_CHECK_MODULE_ID = "CoiledAltar"

-- The Coiled Altar, the seventh boss of The Venomous Abyss.
-- There is no module-wide enable. Each reminder keeps its own saved settings.
local SCALE_MIN = 0.8
local SCALE_MAX = 1.8
local SCALE_STEP = 0.05
local NUMBER_FONT_SIZE = 13
local NUMBER_FONT_SIZE_MIN = 8
local NUMBER_FONT_SIZE_MAX = 16
local NUMBER_FONT_SIZE_STEP = 1
local NAME_FONT_SIZE = 14
local NAME_FONT_SIZE_MIN = 8
local NAME_FONT_SIZE_MAX = 16
local NAME_FONT_SIZE_STEP = 1
local OFFSET_MIN = -100
local OFFSET_MAX = 100
local OFFSET_STEP = 1
local SIDE_TOP = "top"
local SIDE_BOTTOM = "bottom"
local GHOST_CHASE_COLOR_DEFAULT = { r = 0.545, g = 0, b = 0.545 }
local GHOST_CHASE_FREQUENCY_DEFAULT = 1.2
local GHOST_CHASE_FREQUENCY_MIN = 0.5
local GHOST_CHASE_FREQUENCY_MAX = 3.0
local GHOST_CHASE_FREQUENCY_STEP = 0.1
local GHOST_CHASE_INTENSITY_DEFAULT = 0.25
local GHOST_CHASE_INTENSITY_MIN = 0.25
local GHOST_CHASE_INTENSITY_MAX = 0.75
local GHOST_CHASE_INTENSITY_STEP = 0.05

---@class CoiledAltarNameplateHint
---@field enabled boolean
---@field side "top"|"bottom"
---@field scale number
---@field numberFontSize number
---@field nameFontSize number
---@field offsetX number
---@field offsetY number

---@class CoiledAltarMechanicReminder
---@field interrupt boolean
---@field ghostChase boolean
---@field vulnerability boolean
---@field orbCarryOdd boolean
---@field orbCarryEven boolean
---@field orbCarryP3 boolean
---@field soakP1First boolean
---@field soakP1Second boolean
---@field soakP3First boolean
---@field soakP3Second boolean
---@field soakP3Third boolean
---@field collectSouls boolean

---@class CoiledAltarGhostChaseVignette
---@field color { r: number, g: number, b: number }
---@field frequency number
---@field maxAlpha number

---@class CoiledAltarSettings
---@field nameplateHint CoiledAltarNameplateHint
---@field mechanicReminder CoiledAltarMechanicReminder
---@field ghostChaseVignette CoiledAltarGhostChaseVignette
---@field assignments CoiledAltarInterruptAssignments
---@field markedChain CoiledAltarInterruptChainId

---@class CoiledAltar: Module
---@field db CoiledAltarSettings
---@field OnInterruptAssignmentsChanged fun(self: CoiledAltar)|nil  Defined by the assignment editor.
---@field OnInterruptStateChanged fun(self: CoiledAltar)|nil  Defined by the UI; encounter HUD consumers refresh.
---@field OnGhostChaseStateChanged fun(self: CoiledAltar)|nil  Defined by the UI; ghost-chase AuraContainer and vignette refresh.
---@field OnNameplateHintChanged fun(self: CoiledAltar)|nil  Defined by the UI; nameplate preview button enabled or blocked.
---@field OnNameplateHintPreviewChanged fun(self: CoiledAltar)|nil  Defined by the UI; nameplate indicators shown or hidden.
---@field OnNameplateHintAppearanceChanged fun(self: CoiledAltar)|nil  Defined by the UI; visible indicators restyled.
---@field OnNameplateHintShow fun(self: CoiledAltar, unit: string, number: integer, playerName: string, classFile: string|nil)|nil
---@field OnNameplateHintHide fun(self: CoiledAltar, unit: string)|nil
---@field OnNameplateHintCleared fun(self: CoiledAltar)|nil
---@field OnNameplateHintApply fun(self: CoiledAltar, views: table<string, CoiledAltarNameplateIndicatorView>)|nil
local CoiledAltar = ns.Modules.New("CoiledAltar", {
    defaults = {
        mechanicReminder = {
            -- When true, the interrupt callout and rotation tracker are shown.
            interrupt = true,
            -- When true, the AuraContainer-driven ghost-chase vignette is active in P2/P3.
            ghostChase = false,
            -- When true, vulnerability reminders are shown.
            vulnerability = false,
            -- When true, P1 odd-wave orb-carry reminders are shown.
            orbCarryOdd = false,
            -- When true, P1 even-wave orb-carry reminders are shown.
            orbCarryEven = false,
            -- When true, P3 orb-carry reminders are shown.
            orbCarryP3 = false,
            -- When true, the matching soak (share-damage) reminder is shown.
            soakP1First = false,
            soakP1Second = false,
            soakP3First = false,
            soakP3Second = false,
            soakP3Third = false,
            -- When true, collect-souls reminders are shown.
            collectSouls = false,
        },
        nameplateHint = {
            -- When true, interrupt assignments are shown on nameplates.
            enabled = false,
            side = SIDE_BOTTOM,
            scale = 1,
            numberFontSize = NUMBER_FONT_SIZE,
            nameFontSize = NAME_FONT_SIZE,
            offsetX = 0,
            offsetY = 0,
        },
        ghostChaseVignette = {
            color = {
                r = GHOST_CHASE_COLOR_DEFAULT.r,
                g = GHOST_CHASE_COLOR_DEFAULT.g,
                b = GHOST_CHASE_COLOR_DEFAULT.b,
            },
            frequency = GHOST_CHASE_FREQUENCY_DEFAULT,
            maxAlpha = GHOST_CHASE_INTENSITY_DEFAULT,
        },
        -- Encounter-wide interrupt chains. Sanitized to six slots per chain in OnInit.
        assignments = {},
        -- Raid-marked shadows belong to this interrupt chain; the unmarked pair is the other.
        markedChain = "MELEE",
    },
})

CoiledAltar.SCALE_MIN = SCALE_MIN
CoiledAltar.SCALE_MAX = SCALE_MAX
CoiledAltar.SCALE_STEP = SCALE_STEP
CoiledAltar.NUMBER_FONT_SIZE_MIN = NUMBER_FONT_SIZE_MIN
CoiledAltar.NUMBER_FONT_SIZE_MAX = NUMBER_FONT_SIZE_MAX
CoiledAltar.NUMBER_FONT_SIZE_STEP = NUMBER_FONT_SIZE_STEP
CoiledAltar.NAME_FONT_SIZE_MIN = NAME_FONT_SIZE_MIN
CoiledAltar.NAME_FONT_SIZE_MAX = NAME_FONT_SIZE_MAX
CoiledAltar.NAME_FONT_SIZE_STEP = NAME_FONT_SIZE_STEP
CoiledAltar.OFFSET_MIN = OFFSET_MIN
CoiledAltar.OFFSET_MAX = OFFSET_MAX
CoiledAltar.OFFSET_STEP = OFFSET_STEP
CoiledAltar.SIDE_TOP = SIDE_TOP
CoiledAltar.SIDE_BOTTOM = SIDE_BOTTOM
CoiledAltar.GHOST_CHASE_FREQUENCY_MIN = GHOST_CHASE_FREQUENCY_MIN
CoiledAltar.GHOST_CHASE_FREQUENCY_MAX = GHOST_CHASE_FREQUENCY_MAX
CoiledAltar.GHOST_CHASE_FREQUENCY_STEP = GHOST_CHASE_FREQUENCY_STEP
CoiledAltar.GHOST_CHASE_INTENSITY_MIN = GHOST_CHASE_INTENSITY_MIN
CoiledAltar.GHOST_CHASE_INTENSITY_MAX = GHOST_CHASE_INTENSITY_MAX
CoiledAltar.GHOST_CHASE_INTENSITY_STEP = GHOST_CHASE_INTENSITY_STEP
CoiledAltar.ADDON_CHECK_MODULE_ID = ADDON_CHECK_MODULE_ID
-- Raid leader is commander for interrupt assignments; everyone else is a member.
ns.RaidRole.Attach(CoiledAltar)

-- Session-only; the settings toggle does not show indicators until the player starts a preview.
local nameplateHintPreviewing = false

local function NotifyNameplateHintChanged()
    if CoiledAltar.OnNameplateHintChanged then
        CoiledAltar:OnNameplateHintChanged()
    end
end

local function NotifyNameplateHintPreviewChanged()
    if CoiledAltar.OnNameplateHintPreviewChanged then
        CoiledAltar:OnNameplateHintPreviewChanged()
    end
end

local function NotifyNameplateHintAppearanceChanged()
    if CoiledAltar.OnNameplateHintAppearanceChanged then
        CoiledAltar:OnNameplateHintAppearanceChanged()
    end
end

local function IsSide(side)
    return side == SIDE_TOP or side == SIDE_BOTTOM
end

---@param settings any
---@return CoiledAltarNameplateHint
local function SanitizeNameplateHint(settings)
    if type(settings) ~= "table" then
        return {
            enabled = settings == true,
            side = SIDE_BOTTOM,
            scale = 1,
            numberFontSize = NUMBER_FONT_SIZE,
            nameFontSize = NAME_FONT_SIZE,
            offsetX = 0,
            offsetY = 0,
        }
    end
    settings.enabled = settings.enabled == true
    if not IsSide(settings.side) then
        settings.side = SIDE_BOTTOM
    end
    settings.scale = Util.Snap(tonumber(settings.scale) or 1, SCALE_MIN, SCALE_MAX, SCALE_STEP)
    settings.numberFontSize = Util.Snap(
        tonumber(settings.numberFontSize) or NUMBER_FONT_SIZE,
        NUMBER_FONT_SIZE_MIN,
        NUMBER_FONT_SIZE_MAX,
        NUMBER_FONT_SIZE_STEP
    )
    settings.nameFontSize = Util.Snap(
        tonumber(settings.nameFontSize) or NAME_FONT_SIZE,
        NAME_FONT_SIZE_MIN,
        NAME_FONT_SIZE_MAX,
        NAME_FONT_SIZE_STEP
    )
    settings.offsetX = Util.Snap(tonumber(settings.offsetX) or 0, OFFSET_MIN, OFFSET_MAX, OFFSET_STEP)
    settings.offsetY = Util.Snap(tonumber(settings.offsetY) or 0, OFFSET_MIN, OFFSET_MAX, OFFSET_STEP)
    return settings
end

---@param settings any
---@return CoiledAltarMechanicReminder
local function SanitizeMechanicReminder(settings)
    if type(settings) ~= "table" then
        return {
            interrupt = true,
            ghostChase = false,
            vulnerability = false,
            orbCarryOdd = false,
            orbCarryEven = false,
            orbCarryP3 = false,
            soakP1First = false,
            soakP1Second = false,
            soakP3First = false,
            soakP3Second = false,
            soakP3Third = false,
            collectSouls = false,
        }
    end
    settings.enabled = nil
    settings.interrupt = settings.interrupt == true
    settings.ghostChase = settings.ghostChase == true
    settings.vulnerability = settings.vulnerability == true
    settings.orbCarryOdd = settings.orbCarryOdd == true
    settings.orbCarryEven = settings.orbCarryEven == true
    settings.orbCarryP3 = settings.orbCarryP3 == true
    settings.soakP1First = settings.soakP1First == true
    settings.soakP1Second = settings.soakP1Second == true
    settings.soakP3First = settings.soakP3First == true
    settings.soakP3Second = settings.soakP3Second == true
    settings.soakP3Third = settings.soakP3Third == true
    settings.collectSouls = settings.collectSouls == true
    return settings
end

---@param chainId any
---@return CoiledAltarInterruptChainId
local function SanitizeMarkedChain(chainId)
    if Internals.InterruptAssignments.IsChain(chainId) then
        return chainId
    end
    return Internals.InterruptAssignments.MELEE
end

---@param value any
---@param fallback number
---@return number
local function SanitizeChannel(value, fallback)
    local n = tonumber(value)
    if not n then
        return fallback
    end
    if n < 0 then
        return 0
    end
    if n > 1 then
        return 1
    end
    return n
end

---@param color any
---@return { r: number, g: number, b: number }
local function SanitizeGhostChaseColor(color)
    if type(color) ~= "table" then
        return {
            r = GHOST_CHASE_COLOR_DEFAULT.r,
            g = GHOST_CHASE_COLOR_DEFAULT.g,
            b = GHOST_CHASE_COLOR_DEFAULT.b,
        }
    end
    return {
        r = SanitizeChannel(color.r, GHOST_CHASE_COLOR_DEFAULT.r),
        g = SanitizeChannel(color.g, GHOST_CHASE_COLOR_DEFAULT.g),
        b = SanitizeChannel(color.b, GHOST_CHASE_COLOR_DEFAULT.b),
    }
end

---@param settings any
---@return CoiledAltarGhostChaseVignette
local function SanitizeGhostChaseVignette(settings)
    if type(settings) ~= "table" then
        return {
            color = SanitizeGhostChaseColor(nil),
            frequency = GHOST_CHASE_FREQUENCY_DEFAULT,
            maxAlpha = GHOST_CHASE_INTENSITY_DEFAULT,
        }
    end
    settings.color = SanitizeGhostChaseColor(settings.color)
    settings.frequency = Util.Snap(
        tonumber(settings.frequency) or GHOST_CHASE_FREQUENCY_DEFAULT,
        GHOST_CHASE_FREQUENCY_MIN,
        GHOST_CHASE_FREQUENCY_MAX,
        GHOST_CHASE_FREQUENCY_STEP
    )
    settings.maxAlpha = Util.Snap(
        tonumber(settings.maxAlpha) or GHOST_CHASE_INTENSITY_DEFAULT,
        GHOST_CHASE_INTENSITY_MIN,
        GHOST_CHASE_INTENSITY_MAX,
        GHOST_CHASE_INTENSITY_STEP
    )
    return settings
end

function CoiledAltar:OnInit()
    self.db.mechanicReminder = SanitizeMechanicReminder(self.db.mechanicReminder)
    self.db.interruptReminder = nil
    self.db.nameplateHint = SanitizeNameplateHint(self.db.nameplateHint)
    self.db.ghostChaseVignette = SanitizeGhostChaseVignette(self.db.ghostChaseVignette)
    self.db.assignments = Internals.InterruptAssignments.SanitizeSaved(self.db.assignments)
    self.db.markedChain = SanitizeMarkedChain(self.db.markedChain)
    -- Raid members must answer config checks; register regardless of UI, role, or encounter.
    ns.AddonCheck.Register(ADDON_CHECK_MODULE_ID, function()
        return CoiledAltar:GetAddonCheckConfig()
    end)
end

---Adopts interrupt-assignment publications from the raid. Called from OnEnable.
function CoiledAltar:ListenForInterruptSync()
    Internals.InterruptSync.Listen()
end

---@return CoiledAltarInterruptChainId
function CoiledAltar:GetMarkedChain()
    return SanitizeMarkedChain(self.db.markedChain)
end

---Raid-marked shadows' interrupt chain. Display code should read Internals.MarkedChain.
---@return CoiledAltarInterruptChainId
function Internals.MarkedChain()
    return CoiledAltar:GetMarkedChain()
end

---@param chainId CoiledAltarInterruptChainId
---@return boolean changed
function CoiledAltar:SetMarkedChain(chainId)
    local Assignments = Internals.InterruptAssignments
    assert(Assignments.IsChain(chainId), "Bad marked chain")
    if self.db.markedChain == chainId then
        return false
    end
    self.db.markedChain = chainId
    Internals.NotifyEncounterState()
    return true
end

---@return boolean
function CoiledAltar:IsInterruptReminderEnabled()
    return self.db.mechanicReminder.interrupt == true
end

---@param enabled boolean
function CoiledAltar:SetInterruptReminderEnabled(enabled)
    enabled = enabled == true
    if self.db.mechanicReminder.interrupt == enabled then
        return
    end
    self.db.mechanicReminder.interrupt = enabled
    Internals.NotifyEncounterState()
end

---@return boolean
function CoiledAltar:IsGhostChaseReminderEnabled()
    return self.db.mechanicReminder.ghostChase == true
end

---@param enabled boolean
function CoiledAltar:SetGhostChaseReminderEnabled(enabled)
    enabled = enabled == true
    if self.db.mechanicReminder.ghostChase == enabled then
        return
    end
    self.db.mechanicReminder.ghostChase = enabled
    Internals.SyncGhostChase()
end

---@return { r: number, g: number, b: number }
function CoiledAltar:GetGhostChaseVignetteColor()
    local color = self.db.ghostChaseVignette.color
    return { r = color.r, g = color.g, b = color.b }
end

---@param color { r: number, g: number, b: number }
function CoiledAltar:SetGhostChaseVignetteColor(color)
    assert(type(color) == "table", "Bad ghost chase vignette color")
    self.db.ghostChaseVignette.color = SanitizeGhostChaseColor(color)
    Internals.SyncGhostChase()
end

---@return number  Flashes per second (Hz).
function CoiledAltar:GetGhostChaseVignetteFrequency()
    return self.db.ghostChaseVignette.frequency
end

---@param frequency number  Flashes per second (Hz).
function CoiledAltar:SetGhostChaseVignetteFrequency(frequency)
    assert(type(frequency) == "number", "Bad ghost chase vignette frequency")
    self.db.ghostChaseVignette.frequency = Util.Snap(
        frequency,
        GHOST_CHASE_FREQUENCY_MIN,
        GHOST_CHASE_FREQUENCY_MAX,
        GHOST_CHASE_FREQUENCY_STEP
    )
    Internals.SyncGhostChase()
end

---Single-leg bounce duration in seconds for the current flash frequency.
---@return number
function CoiledAltar:GetGhostChaseVignettePulseDuration()
    return 1 / (2 * self:GetGhostChaseVignetteFrequency())
end

---@return number
function CoiledAltar:GetGhostChaseVignetteMaxAlpha()
    return self.db.ghostChaseVignette.maxAlpha
end

---@param maxAlpha number
function CoiledAltar:SetGhostChaseVignetteMaxAlpha(maxAlpha)
    assert(type(maxAlpha) == "number", "Bad ghost chase vignette maxAlpha")
    self.db.ghostChaseVignette.maxAlpha = Util.Snap(
        maxAlpha,
        GHOST_CHASE_INTENSITY_MIN,
        GHOST_CHASE_INTENSITY_MAX,
        GHOST_CHASE_INTENSITY_STEP
    )
    Internals.SyncGhostChase()
end

---Resets ghost-chase vignette color, flash frequency, and intensity to defaults.
function CoiledAltar:ResetGhostChaseVignette()
    self.db.ghostChaseVignette.color = SanitizeGhostChaseColor(nil)
    self.db.ghostChaseVignette.frequency = GHOST_CHASE_FREQUENCY_DEFAULT
    self.db.ghostChaseVignette.maxAlpha = GHOST_CHASE_INTENSITY_DEFAULT
    Internals.SyncGhostChase()
end

---@return boolean
function CoiledAltar:IsVulnerabilityReminderEnabled()
    return self.db.mechanicReminder.vulnerability == true
end

---@param enabled boolean
function CoiledAltar:SetVulnerabilityReminderEnabled(enabled)
    enabled = enabled == true
    if self.db.mechanicReminder.vulnerability == enabled then
        return
    end
    self.db.mechanicReminder.vulnerability = enabled
    if not enabled then
        Internals.HideVulnerabilityCallout()
    end
end

---@return boolean
function CoiledAltar:IsOrbCarryOddReminderEnabled()
    return self.db.mechanicReminder.orbCarryOdd == true
end

---@param enabled boolean
function CoiledAltar:SetOrbCarryOddReminderEnabled(enabled)
    enabled = enabled == true
    if self.db.mechanicReminder.orbCarryOdd == enabled then
        return
    end
    self.db.mechanicReminder.orbCarryOdd = enabled
    if not enabled then
        Internals.HideOrbCarryCallout("odd")
    end
end

---@return boolean
function CoiledAltar:IsOrbCarryEvenReminderEnabled()
    return self.db.mechanicReminder.orbCarryEven == true
end

---@param enabled boolean
function CoiledAltar:SetOrbCarryEvenReminderEnabled(enabled)
    enabled = enabled == true
    if self.db.mechanicReminder.orbCarryEven == enabled then
        return
    end
    self.db.mechanicReminder.orbCarryEven = enabled
    if not enabled then
        Internals.HideOrbCarryCallout("even")
    end
end

---@return boolean
function CoiledAltar:IsOrbCarryP3ReminderEnabled()
    return self.db.mechanicReminder.orbCarryP3 == true
end

---@param enabled boolean
function CoiledAltar:SetOrbCarryP3ReminderEnabled(enabled)
    enabled = enabled == true
    if self.db.mechanicReminder.orbCarryP3 == enabled then
        return
    end
    self.db.mechanicReminder.orbCarryP3 = enabled
    if not enabled then
        Internals.HideOrbCarryCallout("p3")
    end
end

---@param key "soakP1First"|"soakP1Second"|"soakP3First"|"soakP3Second"|"soakP3Third"
---@return boolean
local function IsSoakReminderEnabled(self, key)
    return self.db.mechanicReminder[key] == true
end

---@param key "soakP1First"|"soakP1Second"|"soakP3First"|"soakP3Second"|"soakP3Third"
---@param kind "p1First"|"p1Second"|"p3First"|"p3Second"|"p3Third"
---@param enabled boolean
local function SetSoakReminderEnabled(self, key, kind, enabled)
    enabled = enabled == true
    if self.db.mechanicReminder[key] == enabled then
        return
    end
    self.db.mechanicReminder[key] = enabled
    if not enabled then
        Internals.HideSoakCallout(kind)
    end
end

---@return boolean
function CoiledAltar:IsSoakP1FirstReminderEnabled()
    return IsSoakReminderEnabled(self, "soakP1First")
end

---@param enabled boolean
function CoiledAltar:SetSoakP1FirstReminderEnabled(enabled)
    SetSoakReminderEnabled(self, "soakP1First", "p1First", enabled)
end

---@return boolean
function CoiledAltar:IsSoakP1SecondReminderEnabled()
    return IsSoakReminderEnabled(self, "soakP1Second")
end

---@param enabled boolean
function CoiledAltar:SetSoakP1SecondReminderEnabled(enabled)
    SetSoakReminderEnabled(self, "soakP1Second", "p1Second", enabled)
end

---@return boolean
function CoiledAltar:IsSoakP3FirstReminderEnabled()
    return IsSoakReminderEnabled(self, "soakP3First")
end

---@param enabled boolean
function CoiledAltar:SetSoakP3FirstReminderEnabled(enabled)
    SetSoakReminderEnabled(self, "soakP3First", "p3First", enabled)
end

---@return boolean
function CoiledAltar:IsSoakP3SecondReminderEnabled()
    return IsSoakReminderEnabled(self, "soakP3Second")
end

---@param enabled boolean
function CoiledAltar:SetSoakP3SecondReminderEnabled(enabled)
    SetSoakReminderEnabled(self, "soakP3Second", "p3Second", enabled)
end

---@return boolean
function CoiledAltar:IsSoakP3ThirdReminderEnabled()
    return IsSoakReminderEnabled(self, "soakP3Third")
end

---@param enabled boolean
function CoiledAltar:SetSoakP3ThirdReminderEnabled(enabled)
    SetSoakReminderEnabled(self, "soakP3Third", "p3Third", enabled)
end

---@return boolean
function CoiledAltar:IsCollectSoulsReminderEnabled()
    return self.db.mechanicReminder.collectSouls == true
end

---@param enabled boolean
function CoiledAltar:SetCollectSoulsReminderEnabled(enabled)
    enabled = enabled == true
    if self.db.mechanicReminder.collectSouls == enabled then
        return
    end
    self.db.mechanicReminder.collectSouls = enabled
    Internals.SyncCollectSoulsCallout()
end

---@return InterruptRotationTrackerAnchor
function CoiledAltar:GetInterruptRotationTrackerPosition()
    return ns.InterruptRotationTrackerAnchor.GetPosition()
end

---@param position InterruptRotationTrackerAnchor
function CoiledAltar:SetInterruptRotationTrackerPosition(position)
    ns.InterruptRotationTrackerAnchor.SetPosition(position)
end

---@return boolean
function CoiledAltar:IsNameplateHintEnabled()
    return self.db.nameplateHint.enabled == true
end

---@param enabled boolean
function CoiledAltar:SetNameplateHintEnabled(enabled)
    enabled = enabled == true
    if self.db.nameplateHint.enabled == enabled then
        return
    end
    self.db.nameplateHint.enabled = enabled
    if not enabled then
        self:SetNameplateHintPreviewing(false)
    end
    NotifyNameplateHintChanged()
    Internals.SyncNameplateIndicators()
end

---@return boolean
function CoiledAltar:IsNameplateHintPreviewing()
    return nameplateHintPreviewing == true
end

---@param enabled boolean
function CoiledAltar:SetNameplateHintPreviewing(enabled)
    enabled = enabled == true and self:IsNameplateHintEnabled()
    if nameplateHintPreviewing == enabled then
        return
    end
    nameplateHintPreviewing = enabled
    NotifyNameplateHintPreviewChanged()
end

---@return "top"|"bottom"
function CoiledAltar:GetNameplateHintSide()
    local side = self.db.nameplateHint.side
    if IsSide(side) then
        return side
    end
    return SIDE_BOTTOM
end

---@param side "top"|"bottom"
function CoiledAltar:SetNameplateHintSide(side)
    assert(IsSide(side), "Bad nameplate hint side")
    if self.db.nameplateHint.side == side then
        return
    end
    self.db.nameplateHint.side = side
    NotifyNameplateHintAppearanceChanged()
end

---@return number
function CoiledAltar:GetNameplateHintScale()
    return self.db.nameplateHint.scale
end

---@param scale number
function CoiledAltar:SetNameplateHintScale(scale)
    assert(type(scale) == "number", "Bad scale")
    scale = Util.Snap(scale, SCALE_MIN, SCALE_MAX, SCALE_STEP)
    if self.db.nameplateHint.scale == scale then
        return
    end
    self.db.nameplateHint.scale = scale
    NotifyNameplateHintAppearanceChanged()
end

---@return number
function CoiledAltar:GetNameplateHintNumberFontSize()
    return self.db.nameplateHint.numberFontSize
end

---@param size number
function CoiledAltar:SetNameplateHintNumberFontSize(size)
    size = Util.Snap(size, NUMBER_FONT_SIZE_MIN, NUMBER_FONT_SIZE_MAX, NUMBER_FONT_SIZE_STEP)
    if self.db.nameplateHint.numberFontSize == size then
        return
    end
    self.db.nameplateHint.numberFontSize = size
    NotifyNameplateHintAppearanceChanged()
end

---@return number
function CoiledAltar:GetNameplateHintNameFontSize()
    return self.db.nameplateHint.nameFontSize
end

---@param size number
function CoiledAltar:SetNameplateHintNameFontSize(size)
    size = Util.Snap(size, NAME_FONT_SIZE_MIN, NAME_FONT_SIZE_MAX, NAME_FONT_SIZE_STEP)
    if self.db.nameplateHint.nameFontSize == size then
        return
    end
    self.db.nameplateHint.nameFontSize = size
    NotifyNameplateHintAppearanceChanged()
end

---@return number
function CoiledAltar:GetNameplateHintOffsetX()
    return self.db.nameplateHint.offsetX
end

---@param offset number
function CoiledAltar:SetNameplateHintOffsetX(offset)
    offset = Util.Snap(offset, OFFSET_MIN, OFFSET_MAX, OFFSET_STEP)
    if self.db.nameplateHint.offsetX == offset then
        return
    end
    self.db.nameplateHint.offsetX = offset
    NotifyNameplateHintAppearanceChanged()
end

---@return number
function CoiledAltar:GetNameplateHintOffsetY()
    return self.db.nameplateHint.offsetY
end

---@param offset number
function CoiledAltar:SetNameplateHintOffsetY(offset)
    offset = Util.Snap(offset, OFFSET_MIN, OFFSET_MAX, OFFSET_STEP)
    if self.db.nameplateHint.offsetY == offset then
        return
    end
    self.db.nameplateHint.offsetY = offset
    NotifyNameplateHintAppearanceChanged()
end
