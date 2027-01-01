local _, ns = ...
local Internals = ns.Modules.Internals("Ulatek")
local Util = ns.Util

-- Same range as the Sszorak arena map and the main panel scale control.
local PAD_SCALE_MIN = 0.8
local PAD_SCALE_MAX = 1.5
local PAD_SCALE_STEP = 0.05

-- Pad-test timeline speed relative to a live pull. Matches Timeline.PAD_TEST_RATE by default.
local PAD_TEST_RATE_MIN = 1
local PAD_TEST_RATE_MAX = 4
local PAD_TEST_RATE_STEP = 0.5
local PAD_TEST_RATE_DEFAULT = 3

local P2_GROUP_LEFT = "left"
local P2_GROUP_RIGHT = "right"
local P25_SOAK_A = "A"
local P25_SOAK_B = "B"
local P25_SOAK_C = "C"
local SIGNAL_ENCODING_DEFAULT = "default"
local SIGNAL_ENCODING_DFT = "dft"
local SIGNAL_ENCODING_NSRT = "nsrt"

local P2_GROUPS = {
    [P2_GROUP_LEFT] = true,
    [P2_GROUP_RIGHT] = true,
}

local P25_SOAK_GROUPS = {
    [P25_SOAK_A] = true,
    [P25_SOAK_B] = true,
    [P25_SOAK_C] = true,
}

local SIGNAL_ENCODINGS = {
    [SIGNAL_ENCODING_DEFAULT] = true,
    [SIGNAL_ENCODING_DFT] = true,
    [SIGNAL_ENCODING_NSRT] = true,
}

local CAUSTIC_WAVE_CUSTOM_MAX_LETTERS = 20
local CAUSTIC_WAVE_CUSTOM_SLOT_IDS = { "left_left", "left_right", "right_left", "right_right" }
local CAUSTIC_WAVE_CUSTOM_SLOTS = {
    left_left = true,
    left_right = true,
    right_left = true,
    right_right = true,
}

-- Stable AddonCheck provider id; version is owned by AddonCheck, not this snapshot.
local ADDON_CHECK_MODULE_ID = "Ulatek"

local TAIL_LOCATOR_COLOR_DEFAULT = { r = 0.95, g = 0.05, b = 0.85 }
local TAIL_LOCATOR_WIDTH_MIN = 0.5
local TAIL_LOCATOR_WIDTH_MAX = 2
local TAIL_LOCATOR_WIDTH_STEP = 0.1
local TAIL_LOCATOR_WIDTH_DEFAULT = 1

-- Mythic P2 big-eggs pickup hit time bounds in pull-elapsed seconds (4:10..4:30; default 4:16).
local P2_BIG_EGGS_PICKUP_AT_MIN = 250
local P2_BIG_EGGS_PICKUP_AT_MAX = 270
local P2_BIG_EGGS_PICKUP_AT_DEFAULT = 256

-- Ulatek, the eighth boss of The Venomous Abyss.
-- There is no module-wide enable. Each reminder keeps its own saved settings.

---@class UlatekMechanicReminder
---@field causticWaves boolean
---@field wretchAoe boolean
---@field p2Gateway boolean
---@field p25Soak boolean
---@field p2BigEggs boolean
---@field p2PullLine boolean
---@field p2SerpentInterrupt boolean
---@field damageAmp boolean
---@field blockLineP1First boolean
---@field blockLineP1Second boolean
---@field blockLineP3 boolean
---@field p3DestroyPlatform boolean
---@field p3SerpentsBite boolean

---@class UlatekP3SoakTasks
---@field platform1 boolean
---@field platform2 boolean
---@field platform4 boolean

---@class UlatekPadPosition
---@field point string  e.g. "CENTER".
---@field relativePoint string
---@field x number
---@field y number

---@alias UlatekCausticWaveCustomSlot "left_left"|"left_right"|"right_left"|"right_right"

---@alias UlatekSignalEncoding "default"|"dft"|"nsrt"

---@class UlatekSettings
---@field mechanicReminder UlatekMechanicReminder
---@field causticWaveCustom table<UlatekCausticWaveCustomSlot, string>
---@field p2BigEggsPickupAt integer|nil
---@field cornerMarkers table<integer, WorldMarker>
---@field p2Group "left"|"right"
---@field p25SoakGroup "A"|"B"|"C"
---@field signalEncoding UlatekSignalEncoding
---@field p3SoakTasks UlatekP3SoakTasks
---@field p25SoakTimelinePosition UlatekPadPosition
---@field tacticalPadPosition UlatekPadPosition
---@field tacticalPadScale number
---@field tacticalPadTestRate number
---@field autoRelease boolean
---@field serpentsBiteHighlight boolean
---@field serpentsBiteHighlightColor { r: number, g: number, b: number }|nil
---@field tailLocator boolean
---@field tailLocatorColor { r: number, g: number, b: number }
---@field tailLocatorWidth number

---@class Ulatek: Module
---@field db UlatekSettings
---@field OnCornerMarkersChanged fun(self: Ulatek)|nil  Defined by the UI; called after the assignment changes.
---@field OnSignalEncodingChanged fun(self: Ulatek)|nil  Defined by the UI; called after the signal encoding changes.
---@field OnEncounterChanged fun(self: Ulatek)|nil  Defined by the UI; fight start/end ends the 3x pad test.
local Ulatek = ns.Modules.New("Ulatek", {
    defaults = {
        mechanicReminder = {
            -- When true, the caustic-waves reminder is shown.
            causticWaves = false,
            -- When true, the Wretch AoE reminder is shown.
            wretchAoe = false,
            -- When true, the P2 Demonic Gateway reminder is shown.
            p2Gateway = true,
            -- When true, the P2.5 soak reminder is shown.
            p25Soak = true,
            -- When true, the P2 big-eggs reminder is shown.
            p2BigEggs = false,
            -- When true, the P2 pull-line reminder is shown.
            p2PullLine = true,
            -- When true, the P2 Feathered Serpent focus interrupt reminder is shown.
            p2SerpentInterrupt = true,
            -- When true, the damage-amp reminder is shown.
            damageAmp = false,
            -- When true, the P1 1st block-line reminder is shown.
            blockLineP1First = false,
            -- When true, the P1 2nd block-line reminder is shown.
            blockLineP1Second = false,
            -- When true, the P3 block-line reminder is shown.
            blockLineP3 = false,
            -- When true, the P3 destroy-platform reminder is shown.
            p3DestroyPlatform = true,
            -- When true, the P3 Serpent's Bite reminder is shown.
            p3SerpentsBite = true,
        },
        -- Non-empty custom callout text for the second caustic wave, keyed by first-wave × tail.
        causticWaveCustom = {},
        -- Phase 2 wave-side assignment.
        p2Group = P2_GROUP_LEFT,
        -- Phase 2.5 soak-group assignment.
        p25SoakGroup = P25_SOAK_A,
        -- Chat-channel signal encoding ("default" = NET, "dft" = DFT, "nsrt" = NSRT).
        signalEncoding = SIGNAL_ENCODING_DEFAULT,
        -- Phase 3 platform soak assignments (Platform 1 / 2 / 4).
        p3SoakTasks = {
            platform1 = false,
            platform2 = false,
            platform4 = false,
        },
        -- Anchor of the P2.5 8-hit soak timeline bar.
        ---@type UlatekPadPosition
        p25SoakTimelinePosition = ns.Position.DefaultHitTimeline(),
        ---@type table<integer, WorldMarker>  Corner index to marker; every vertex is marked.
        cornerMarkers = {
            [1] = "STAR",
            [2] = "CIRCLE",
            [3] = "DIAMOND",
            [4] = "TRIANGLE",
            [5] = "MOON",
            [6] = "SQUARE",
            [7] = "CROSS",
            [8] = "SKULL",
        },
        -- Unset factory default (center). The window places this at 80% of max X, y = 0.
        ---@type UlatekPadPosition
        tacticalPadPosition = { point = "CENTER", relativePoint = "CENTER", x = 0, y = 0 },
        -- Scale of the floating tactical pad.
        tacticalPadScale = 1,
        -- Pad-test timeline speed relative to a live pull.
        tacticalPadTestRate = PAD_TEST_RATE_DEFAULT,
        -- When true, release spirit shortly after this boss's encounter ends.
        autoRelease = true,
        -- When true, highlight raid frames of players affected by Serpent's Bite.
        serpentsBiteHighlight = false,
        -- When true, the tail locator feature is enabled.
        tailLocator = false,
        -- RGB tint for the tail locator beam and reticle.
        tailLocatorColor = {
            r = TAIL_LOCATOR_COLOR_DEFAULT.r,
            g = TAIL_LOCATOR_COLOR_DEFAULT.g,
            b = TAIL_LOCATOR_COLOR_DEFAULT.b,
        },
        -- Horizontal width multiplier for the tail locator beam (0.5..2.0).
        tailLocatorWidth = TAIL_LOCATOR_WIDTH_DEFAULT,
    },
})

Ulatek.PAD_SCALE_MIN = PAD_SCALE_MIN
Ulatek.PAD_SCALE_MAX = PAD_SCALE_MAX
Ulatek.PAD_SCALE_STEP = PAD_SCALE_STEP
Ulatek.PAD_TEST_RATE_MIN = PAD_TEST_RATE_MIN
Ulatek.PAD_TEST_RATE_MAX = PAD_TEST_RATE_MAX
Ulatek.PAD_TEST_RATE_STEP = PAD_TEST_RATE_STEP
Ulatek.P2_GROUP_LEFT = P2_GROUP_LEFT
Ulatek.P2_GROUP_RIGHT = P2_GROUP_RIGHT
Ulatek.P25_SOAK_A = P25_SOAK_A
Ulatek.P25_SOAK_B = P25_SOAK_B
Ulatek.P25_SOAK_C = P25_SOAK_C
Ulatek.SIGNAL_ENCODING_DEFAULT = SIGNAL_ENCODING_DEFAULT
Ulatek.SIGNAL_ENCODING_DFT = SIGNAL_ENCODING_DFT
Ulatek.SIGNAL_ENCODING_NSRT = SIGNAL_ENCODING_NSRT
Ulatek.CAUSTIC_WAVE_CUSTOM_SLOTS = CAUSTIC_WAVE_CUSTOM_SLOT_IDS
Ulatek.CAUSTIC_WAVE_CUSTOM_MAX_LETTERS = CAUSTIC_WAVE_CUSTOM_MAX_LETTERS
Ulatek.ADDON_CHECK_MODULE_ID = ADDON_CHECK_MODULE_ID
Ulatek.TAIL_LOCATOR_WIDTH_MIN = TAIL_LOCATOR_WIDTH_MIN
Ulatek.TAIL_LOCATOR_WIDTH_MAX = TAIL_LOCATOR_WIDTH_MAX
Ulatek.TAIL_LOCATOR_WIDTH_STEP = TAIL_LOCATOR_WIDTH_STEP
Ulatek.P2_BIG_EGGS_PICKUP_AT_MIN = P2_BIG_EGGS_PICKUP_AT_MIN
Ulatek.P2_BIG_EGGS_PICKUP_AT_MAX = P2_BIG_EGGS_PICKUP_AT_MAX
Ulatek.P2_BIG_EGGS_PICKUP_AT_DEFAULT = P2_BIG_EGGS_PICKUP_AT_DEFAULT

ns.RaidRole.Attach(Ulatek)

---@param settings any
---@return UlatekMechanicReminder
local function SanitizeMechanicReminder(settings)
    if type(settings) ~= "table" then
        return {
            causticWaves = false,
            wretchAoe = false,
            p2Gateway = true,
            p25Soak = true,
            p2BigEggs = false,
            p2PullLine = true,
            p2SerpentInterrupt = true,
            damageAmp = false,
            blockLineP1First = false,
            blockLineP1Second = false,
            blockLineP3 = false,
            p3DestroyPlatform = true,
            p3SerpentsBite = true,
        }
    end
    settings.eggDeadline = nil
    settings.causticWaves = settings.causticWaves == true
    settings.wretchAoe = settings.wretchAoe == true
    settings.p2Gateway = settings.p2Gateway == true
    settings.p25Soak = settings.p25Soak == true
    settings.p2BigEggs = settings.p2BigEggs == true
    -- New default-on flags: missing values stay on; explicit non-booleans become off.
    settings.p2PullLine = settings.p2PullLine == nil or settings.p2PullLine == true
    settings.p2SerpentInterrupt = settings.p2SerpentInterrupt == nil or settings.p2SerpentInterrupt == true
    settings.damageAmp = settings.damageAmp == true
    settings.blockLine = nil
    settings.blockLineP1First = settings.blockLineP1First == true
    settings.blockLineP1Second = settings.blockLineP1Second == true
    settings.blockLineP3 = settings.blockLineP3 == true
    settings.p3DestroyPlatform = settings.p3DestroyPlatform == nil or settings.p3DestroyPlatform == true
    settings.p3SerpentsBite = settings.p3SerpentsBite == nil or settings.p3SerpentsBite == true
    settings.p3SerpentsBiteRedCircle = nil
    settings.p3SerpentsBiteSoak1 = nil
    settings.p3SerpentsBiteSoak2 = nil
    settings.p3SerpentsBiteSoak3 = nil
    settings.bloodlust = nil
    settings.addSoak = nil
    settings.vulnerability = nil
    return settings
end

---@param settings any
---@return UlatekP3SoakTasks
local function SanitizeP3SoakTasks(settings)
    if type(settings) ~= "table" then
        return {
            platform1 = false,
            platform2 = false,
            platform4 = false,
        }
    end
    return {
        platform1 = settings.platform1 == true,
        platform2 = settings.platform2 == true,
        platform4 = settings.platform4 == true,
    }
end

---@param text string
---@param maxChars integer
---@return string
local function Utf8Prefix(text, maxChars)
    local count = 0
    local index = 1
    local length = #text
    while index <= length and count < maxChars do
        local byte = text:byte(index)
        local size = 1
        if byte >= 240 then
            size = 4
        elseif byte >= 224 then
            size = 3
        elseif byte >= 192 then
            size = 2
        end
        if index + size - 1 > length then
            break
        end
        index = index + size
        count = count + 1
    end
    return text:sub(1, index - 1)
end

---@param text any
---@return string|nil
local function SanitizeCausticWaveCustomText(text)
    if type(text) ~= "string" then
        return nil
    end
    text = text:gsub("^%s+", ""):gsub("%s+$", "")
    if text == "" or text:find("[%z\1-\31\127]") then
        return nil
    end
    return Utf8Prefix(text, CAUSTIC_WAVE_CUSTOM_MAX_LETTERS)
end

---@param settings any
---@return table<UlatekCausticWaveCustomSlot, string>
local function SanitizeCausticWaveCustom(settings)
    local custom = {}
    if type(settings) ~= "table" then
        return custom
    end
    for _, slot in ipairs(CAUSTIC_WAVE_CUSTOM_SLOT_IDS) do
        custom[slot] = SanitizeCausticWaveCustomText(settings[slot])
    end
    return custom
end

---@param value any
---@return integer|nil
local function SanitizeP2BigEggsPickupAt(value)
    local n = tonumber(value)
    if not n or n ~= n or n == math.huge or n == -math.huge then
        return nil
    end
    local snapped = Util.Snap(n, P2_BIG_EGGS_PICKUP_AT_MIN, P2_BIG_EGGS_PICKUP_AT_MAX, 1)
    if snapped == P2_BIG_EGGS_PICKUP_AT_DEFAULT then
        return nil
    end
    return snapped
end

---@param value any
---@param fallback number
---@return number
local function SanitizeChannel(value, fallback)
    local n = tonumber(value)
    if not n or n ~= n then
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
---@return { r: number, g: number, b: number }|nil
local function SanitizeOptionalColor(color)
    if type(color) ~= "table" then
        return nil
    end
    local r = tonumber(color.r)
    local g = tonumber(color.g)
    local b = tonumber(color.b)
    if not r or not g or not b or r ~= r or g ~= g or b ~= b then
        return nil
    end
    return {
        r = SanitizeChannel(r, 0),
        g = SanitizeChannel(g, 0),
        b = SanitizeChannel(b, 0),
    }
end

---@param color any
---@return { r: number, g: number, b: number }
local function SanitizeTailLocatorColor(color)
    if type(color) ~= "table" then
        return {
            r = TAIL_LOCATOR_COLOR_DEFAULT.r,
            g = TAIL_LOCATOR_COLOR_DEFAULT.g,
            b = TAIL_LOCATOR_COLOR_DEFAULT.b,
        }
    end
    return {
        r = SanitizeChannel(color.r, TAIL_LOCATOR_COLOR_DEFAULT.r),
        g = SanitizeChannel(color.g, TAIL_LOCATOR_COLOR_DEFAULT.g),
        b = SanitizeChannel(color.b, TAIL_LOCATOR_COLOR_DEFAULT.b),
    }
end

---@param key string
---@return boolean
local function ReminderEnabled(key)
    return Ulatek.db.mechanicReminder[key] == true
end

---@param key string
---@param enabled boolean
---@return boolean changed
local function SetReminderEnabled(key, enabled)
    enabled = enabled == true
    if Ulatek.db.mechanicReminder[key] == enabled then
        return false
    end
    Ulatek.db.mechanicReminder[key] = enabled
    if not enabled then
        Internals.HideMechanicCallout(key)
    end
    return true
end

function Ulatek:OnInit()
    self.db.mechanicReminder = SanitizeMechanicReminder(self.db.mechanicReminder)
    self.db.causticWaveCustom = SanitizeCausticWaveCustom(self.db.causticWaveCustom)
    self.db.p2BigEggsPickupAt = SanitizeP2BigEggsPickupAt(self.db.p2BigEggsPickupAt)
    if not P2_GROUPS[self.db.p2Group] then
        self.db.p2Group = P2_GROUP_LEFT
    end
    if not P25_SOAK_GROUPS[self.db.p25SoakGroup] then
        self.db.p25SoakGroup = P25_SOAK_A
    end
    if not SIGNAL_ENCODINGS[self.db.signalEncoding] then
        self.db.signalEncoding = SIGNAL_ENCODING_DEFAULT
    end
    self.db.p3SoakTasks = SanitizeP3SoakTasks(self.db.p3SoakTasks)
    if not ns.Position.IsValid(self.db.p25SoakTimelinePosition) then
        self.db.p25SoakTimelinePosition = Ulatek.DefaultSoakTimelinePosition()
    end
    self:RepairCornerMarkers()
    if not ns.Position.IsValid(self.db.tacticalPadPosition) then
        self.db.tacticalPadPosition = { point = "CENTER", relativePoint = "CENTER", x = 0, y = 0 }
    end
    self.db.tacticalPadScale =
        Util.Snap(tonumber(self.db.tacticalPadScale) or 1, PAD_SCALE_MIN, PAD_SCALE_MAX, PAD_SCALE_STEP)
    self.db.tacticalPadTestRate = Util.Snap(
        tonumber(self.db.tacticalPadTestRate) or PAD_TEST_RATE_DEFAULT,
        PAD_TEST_RATE_MIN,
        PAD_TEST_RATE_MAX,
        PAD_TEST_RATE_STEP
    )
    if type(self.db.autoRelease) ~= "boolean" then
        self.db.autoRelease = true
    end
    self.db.serpentsBiteHighlight = self.db.serpentsBiteHighlight == true
    self.db.serpentsBiteHighlightColor = SanitizeOptionalColor(self.db.serpentsBiteHighlightColor)
    self.db.tailLocator = self.db.tailLocator == true
    self.db.tailLocatorColor = SanitizeTailLocatorColor(self.db.tailLocatorColor)
    self.db.tailLocatorWidth = Util.Snap(
        tonumber(self.db.tailLocatorWidth) or TAIL_LOCATOR_WIDTH_DEFAULT,
        TAIL_LOCATOR_WIDTH_MIN,
        TAIL_LOCATOR_WIDTH_MAX,
        TAIL_LOCATOR_WIDTH_STEP
    )
    -- Raid members must answer config checks; register regardless of UI, role, or encounter.
    ns.AddonCheck.Register(ADDON_CHECK_MODULE_ID, function()
        return Ulatek:GetAddonCheckConfig()
    end)
end

---@return boolean
function Ulatek:IsCausticWavesReminderEnabled()
    return ReminderEnabled("causticWaves")
end

---@param enabled boolean
function Ulatek:SetCausticWavesReminderEnabled(enabled)
    SetReminderEnabled("causticWaves", enabled)
end

---@param slot UlatekCausticWaveCustomSlot
---@return string|nil
function Ulatek:GetCausticWaveCustomText(slot)
    assert(CAUSTIC_WAVE_CUSTOM_SLOTS[slot], "Bad caustic wave custom slot")
    local text = self.db.causticWaveCustom[slot]
    if type(text) ~= "string" or text == "" then
        return nil
    end
    return text
end

---@param slot UlatekCausticWaveCustomSlot
---@param text string|nil
function Ulatek:SetCausticWaveCustomText(slot, text)
    assert(CAUSTIC_WAVE_CUSTOM_SLOTS[slot], "Bad caustic wave custom slot")
    local sanitized = SanitizeCausticWaveCustomText(text)
    if self.db.causticWaveCustom[slot] == sanitized then
        return
    end
    self.db.causticWaveCustom[slot] = sanitized
end

---@return boolean
function Ulatek:IsWretchAoeReminderEnabled()
    return ReminderEnabled("wretchAoe")
end

---@param enabled boolean
function Ulatek:SetWretchAoeReminderEnabled(enabled)
    SetReminderEnabled("wretchAoe", enabled)
end

---@return boolean
function Ulatek:IsP2GatewayReminderEnabled()
    return ReminderEnabled("p2Gateway")
end

---@param enabled boolean
function Ulatek:SetP2GatewayReminderEnabled(enabled)
    SetReminderEnabled("p2Gateway", enabled)
end

---@return boolean
function Ulatek:IsP2SerpentInterruptReminderEnabled()
    return ReminderEnabled("p2SerpentInterrupt")
end

---@param enabled boolean
function Ulatek:SetP2SerpentInterruptReminderEnabled(enabled)
    SetReminderEnabled("p2SerpentInterrupt", enabled)
end

---@return boolean
function Ulatek:IsP25SoakReminderEnabled()
    return ReminderEnabled("p25Soak")
end

---@param enabled boolean
function Ulatek:SetP25SoakReminderEnabled(enabled)
    SetReminderEnabled("p25Soak", enabled)
end

---@return boolean
function Ulatek:IsP2BigEggsReminderEnabled()
    return ReminderEnabled("p2BigEggs")
end

---@param enabled boolean
function Ulatek:SetP2BigEggsReminderEnabled(enabled)
    SetReminderEnabled("p2BigEggs", enabled)
end

---Pull-elapsed seconds when P2 big-eggs pickup hits (default 256 / 4:16).
---@return integer
function Ulatek:GetP2BigEggsPickupAt()
    return self.db.p2BigEggsPickupAt or P2_BIG_EGGS_PICKUP_AT_DEFAULT
end

---Whether the player has customized the P2 big-eggs pickup hit time away from default.
---@return boolean
function Ulatek:IsP2BigEggsPickupAtCustom()
    return self.db.p2BigEggsPickupAt ~= nil
end

---Sets a custom P2 big-eggs pickup hit time in seconds (clamped to 250..270), or clears to default when nil or 256.
---@param seconds number|nil
function Ulatek:SetP2BigEggsPickupAt(seconds)
    if seconds == nil then
        self.db.p2BigEggsPickupAt = nil
        return
    end
    assert(type(seconds) == "number", "Bad P2 big-eggs pickup time")
    self.db.p2BigEggsPickupAt = SanitizeP2BigEggsPickupAt(seconds)
end

---Resets the P2 big-eggs pickup hit time to the factory default.
function Ulatek:ResetP2BigEggsPickupAt()
    self.db.p2BigEggsPickupAt = nil
end

---Formats pull-elapsed seconds as `m:ss` (e.g. 256 -> "4:16").
---@param seconds number
---@return string
function Ulatek.FormatPullTime(seconds)
    local whole = math.floor(seconds + 0.5)
    local minutes = math.floor(whole / 60)
    local remainder = whole % 60
    return string.format("%d:%02d", minutes, remainder)
end

---Parses `m:ss` / `mm:ss` (seconds 00..59) into integer seconds, or returns nil when malformed.
---@param text any
---@return integer|nil
function Ulatek.ParsePullTime(text)
    if type(text) ~= "string" then
        return nil
    end
    local trimmed = text:gsub("^%s+", ""):gsub("%s+$", "")
    local minStr, secStr = trimmed:match("^(%d+):(%d%d)$")
    if not minStr or not secStr then
        return nil
    end
    local seconds = tonumber(secStr)
    if not seconds or seconds >= 60 then
        return nil
    end
    local minutes = tonumber(minStr)
    if not minutes then
        return nil
    end
    return minutes * 60 + seconds
end

---@return boolean
function Ulatek:IsP2PullLineReminderEnabled()
    return ReminderEnabled("p2PullLine")
end

---@param enabled boolean
function Ulatek:SetP2PullLineReminderEnabled(enabled)
    SetReminderEnabled("p2PullLine", enabled)
end

---@return boolean
function Ulatek:IsDamageAmpReminderEnabled()
    return ReminderEnabled("damageAmp")
end

---@param enabled boolean
function Ulatek:SetDamageAmpReminderEnabled(enabled)
    SetReminderEnabled("damageAmp", enabled)
end

---@return boolean
function Ulatek:IsBlockLineP1FirstReminderEnabled()
    return ReminderEnabled("blockLineP1First")
end

---@param enabled boolean
function Ulatek:SetBlockLineP1FirstReminderEnabled(enabled)
    SetReminderEnabled("blockLineP1First", enabled)
end

---@return boolean
function Ulatek:IsBlockLineP1SecondReminderEnabled()
    return ReminderEnabled("blockLineP1Second")
end

---@param enabled boolean
function Ulatek:SetBlockLineP1SecondReminderEnabled(enabled)
    SetReminderEnabled("blockLineP1Second", enabled)
end

---@return boolean
function Ulatek:IsBlockLineP3ReminderEnabled()
    return ReminderEnabled("blockLineP3")
end

---@param enabled boolean
function Ulatek:SetBlockLineP3ReminderEnabled(enabled)
    SetReminderEnabled("blockLineP3", enabled)
end

---@return boolean
function Ulatek:IsP3DestroyPlatformReminderEnabled()
    return ReminderEnabled("p3DestroyPlatform")
end

---@param enabled boolean
function Ulatek:SetP3DestroyPlatformReminderEnabled(enabled)
    SetReminderEnabled("p3DestroyPlatform", enabled)
end

---@return boolean
function Ulatek:IsP3SerpentsBiteReminderEnabled()
    return ReminderEnabled("p3SerpentsBite")
end

---@param enabled boolean
function Ulatek:SetP3SerpentsBiteReminderEnabled(enabled)
    if SetReminderEnabled("p3SerpentsBite", enabled) then
        Internals.SyncSerpentsBite()
    end
end

---@param key "platform1"|"platform2"|"platform4"
---@param calloutKey string
---@param enabled boolean
local function SetP3SoakTaskEnabled(key, calloutKey, enabled)
    enabled = enabled == true
    if Ulatek.db.p3SoakTasks[key] == enabled then
        return
    end
    Ulatek.db.p3SoakTasks[key] = enabled
    if not enabled then
        Internals.HideMechanicCallout(calloutKey)
    end
end

---@return boolean
function Ulatek:IsP3SoakPlatform1Enabled()
    return self.db.p3SoakTasks.platform1 == true
end

---@param enabled boolean
function Ulatek:SetP3SoakPlatform1Enabled(enabled)
    SetP3SoakTaskEnabled("platform1", "p3SoakPlatform1", enabled)
end

---@return boolean
function Ulatek:IsP3SoakPlatform2Enabled()
    return self.db.p3SoakTasks.platform2 == true
end

---@param enabled boolean
function Ulatek:SetP3SoakPlatform2Enabled(enabled)
    SetP3SoakTaskEnabled("platform2", "p3SoakPlatform2", enabled)
end

---@return boolean
function Ulatek:IsP3SoakPlatform4Enabled()
    return self.db.p3SoakTasks.platform4 == true
end

---@param enabled boolean
function Ulatek:SetP3SoakPlatform4Enabled(enabled)
    SetP3SoakTaskEnabled("platform4", "p3SoakPlatform4", enabled)
end

---@return "left"|"right"
function Ulatek:GetP2Group()
    return self.db.p2Group
end

---@param group "left"|"right"
function Ulatek:SetP2Group(group)
    assert(P2_GROUPS[group], "Bad P2 group")
    self.db.p2Group = group
end

---@return "A"|"B"|"C"
function Ulatek:GetP25SoakGroup()
    return self.db.p25SoakGroup
end

---@param group "A"|"B"|"C"
function Ulatek:SetP25SoakGroup(group)
    assert(P25_SOAK_GROUPS[group], "Bad P2.5 soak group")
    self.db.p25SoakGroup = group
end

---@return UlatekSignalEncoding
function Ulatek:GetSignalEncoding()
    return self.db.signalEncoding
end

---@param encoding UlatekSignalEncoding
function Ulatek:SetSignalEncoding(encoding)
    assert(SIGNAL_ENCODINGS[encoding], "Bad signal encoding")
    if self.db.signalEncoding == encoding then
        return
    end
    self.db.signalEncoding = encoding
    if self.OnSignalEncodingChanged then
        self:OnSignalEncodingChanged()
    end
end

---@return UlatekPadPosition
function Ulatek.DefaultSoakTimelinePosition()
    return ns.Position.DefaultHitTimeline()
end

---@return UlatekPadPosition
function Ulatek:GetSoakTimelinePosition()
    return self.db.p25SoakTimelinePosition
end

---@param position UlatekPadPosition
function Ulatek:SetSoakTimelinePosition(position)
    assert(ns.Position.IsValid(position), "Bad position")
    local saved = self.db.p25SoakTimelinePosition
    saved.point, saved.relativePoint = position.point, position.relativePoint
    saved.x, saved.y = position.x, position.y
end

---@return UlatekPadPosition
function Ulatek:GetTacticalPadPosition()
    return self.db.tacticalPadPosition
end

---@param position UlatekPadPosition
function Ulatek:SetTacticalPadPosition(position)
    assert(ns.Position.IsValid(position), "Bad position")
    local saved = self.db.tacticalPadPosition
    saved.point, saved.relativePoint = position.point, position.relativePoint
    saved.x, saved.y = position.x, position.y
end

---@return number
function Ulatek:GetTacticalPadScale()
    return Util.Snap(self.db.tacticalPadScale, PAD_SCALE_MIN, PAD_SCALE_MAX, PAD_SCALE_STEP)
end

---@param scale number
function Ulatek:SetTacticalPadScale(scale)
    assert(type(scale) == "number", "Bad scale")
    self.db.tacticalPadScale = Util.Snap(scale, PAD_SCALE_MIN, PAD_SCALE_MAX, PAD_SCALE_STEP)
end

---@return number
function Ulatek:GetTacticalPadTestRate()
    return Util.Snap(self.db.tacticalPadTestRate, PAD_TEST_RATE_MIN, PAD_TEST_RATE_MAX, PAD_TEST_RATE_STEP)
end

---@param rate number
function Ulatek:SetTacticalPadTestRate(rate)
    assert(type(rate) == "number", "Bad pad test rate")
    self.db.tacticalPadTestRate = Util.Snap(rate, PAD_TEST_RATE_MIN, PAD_TEST_RATE_MAX, PAD_TEST_RATE_STEP)
end

---@return boolean
function Ulatek:IsAutoReleaseEnabled()
    return self.db.autoRelease == true
end

---@param enabled boolean
function Ulatek:SetAutoReleaseEnabled(enabled)
    enabled = enabled == true
    if self.db.autoRelease == enabled then
        return
    end
    self.db.autoRelease = enabled
    if not enabled then
        Internals.CancelPendingAutoRelease()
    end
end

---@return boolean
function Ulatek:IsSerpentsBiteHighlightEnabled()
    return self.db.serpentsBiteHighlight == true
end

---@param enabled boolean
function Ulatek:SetSerpentsBiteHighlightEnabled(enabled)
    enabled = enabled == true
    if self.db.serpentsBiteHighlight == enabled then
        return
    end
    self.db.serpentsBiteHighlight = enabled
    Internals.SyncSerpentsBiteHighlight()
end

---Returns the custom highlight color override, or nil when inheriting BossAlert's default color.
---@return { r: number, g: number, b: number }|nil
function Ulatek:GetSerpentsBiteHighlightColor()
    return self.db.serpentsBiteHighlightColor
end

---Sets a custom highlight color override, or clears it when `color` is nil.
---@param color { r: number, g: number, b: number }|nil
function Ulatek:SetSerpentsBiteHighlightColor(color)
    if color == nil then
        self.db.serpentsBiteHighlightColor = nil
        Internals.SyncSerpentsBiteHighlight()
        return
    end
    assert(type(color) == "table", "Bad serpent's bite highlight color")
    local sanitized = SanitizeOptionalColor(color)
    assert(sanitized ~= nil, "Bad serpent's bite highlight color")
    self.db.serpentsBiteHighlightColor = sanitized
    Internals.SyncSerpentsBiteHighlight()
end

---Clears the custom highlight color override so the feature inherits BossAlert's default color.
function Ulatek:ResetSerpentsBiteHighlightColor()
    self.db.serpentsBiteHighlightColor = nil
    Internals.SyncSerpentsBiteHighlight()
end

---@return boolean
function Ulatek:IsTailLocatorEnabled()
    return self.db.tailLocator == true
end

---@param enabled boolean
function Ulatek:SetTailLocatorEnabled(enabled)
    enabled = enabled == true
    if self.db.tailLocator == enabled then
        return
    end
    self.db.tailLocator = enabled
    if not enabled then
        Internals.StopTailLocatorCombat()
    end
end

---@return { r: number, g: number, b: number }
function Ulatek:GetTailLocatorColor()
    return self.db.tailLocatorColor
end

---@param color { r: number, g: number, b: number }
function Ulatek:SetTailLocatorColor(color)
    assert(type(color) == "table", "Bad tail locator color")
    self.db.tailLocatorColor = SanitizeTailLocatorColor(color)
end

---@return number
function Ulatek:GetTailLocatorWidth()
    return Util.Snap(
        self.db.tailLocatorWidth,
        TAIL_LOCATOR_WIDTH_MIN,
        TAIL_LOCATOR_WIDTH_MAX,
        TAIL_LOCATOR_WIDTH_STEP
    )
end

---@param width number
function Ulatek:SetTailLocatorWidth(width)
    assert(type(width) == "number", "Bad tail locator width")
    self.db.tailLocatorWidth = Util.Snap(
        width,
        TAIL_LOCATOR_WIDTH_MIN,
        TAIL_LOCATOR_WIDTH_MAX,
        TAIL_LOCATOR_WIDTH_STEP
    )
end

---Resets the tail locator beam color and width to defaults.
function Ulatek:ResetTailLocatorAppearance()
    self.db.tailLocatorColor = SanitizeTailLocatorColor(nil)
    self.db.tailLocatorWidth = TAIL_LOCATOR_WIDTH_DEFAULT
end
