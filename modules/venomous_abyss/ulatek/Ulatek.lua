local _, ns = ...
local Internals = ns.Modules.Internals("Ulatek")
local Util = ns.Util

-- Same range as the Sszorak arena map and the main panel scale control.
local PAD_SCALE_MIN = 0.8
local PAD_SCALE_MAX = 1.5
local PAD_SCALE_STEP = 0.05

local P2_GROUP_LEFT = "left"
local P2_GROUP_RIGHT = "right"
local P25_SOAK_A = "A"
local P25_SOAK_B = "B"
local P25_SOAK_C = "C"

local P2_GROUPS = {
    [P2_GROUP_LEFT] = true,
    [P2_GROUP_RIGHT] = true,
}

local P25_SOAK_GROUPS = {
    [P25_SOAK_A] = true,
    [P25_SOAK_B] = true,
    [P25_SOAK_C] = true,
}

-- Stable AddonCheck provider id; version is owned by AddonCheck, not this snapshot.
local ADDON_CHECK_MODULE_ID = "Ulatek"

-- Ulatek, the eighth boss of The Venomous Abyss.
-- There is no module-wide enable. Each reminder keeps its own saved settings.

---@class UlatekMechanicReminder
---@field eggDeadline boolean
---@field causticWaves boolean
---@field wretchAoe boolean
---@field p2Gateway boolean
---@field p25Soak boolean

---@class UlatekPadPosition
---@field point string  e.g. "CENTER".
---@field relativePoint string
---@field x number
---@field y number

---@class UlatekSettings
---@field mechanicReminder UlatekMechanicReminder
---@field cornerMarkers table<integer, WorldMarker>
---@field p2Group "left"|"right"
---@field p25SoakGroup "A"|"B"|"C"
---@field tacticalPadPosition UlatekPadPosition
---@field tacticalPadScale number

---@class Ulatek: Module
---@field db UlatekSettings
---@field OnCornerMarkersChanged fun(self: Ulatek)|nil  Defined by the UI; called after the assignment changes.
---@field OnEncounterChanged fun(self: Ulatek)|nil  Defined by the UI; fight start/end ends the 3x pad test.
---@field OnMacrosChanged fun(self: Ulatek)|nil  Defined by the UI; called after the player's macros change.
local Ulatek = ns.Modules.New("Ulatek", {
    defaults = {
        mechanicReminder = {
            -- When true, the egg-deadline reminder is shown.
            eggDeadline = false,
            -- When true, the caustic-waves reminder is shown.
            causticWaves = false,
            -- When true, the Wretch AoE reminder is shown.
            wretchAoe = false,
            -- When true, the P2 Demonic Gateway reminder is shown.
            p2Gateway = true,
            -- When true, the P2.5 soak reminder is shown.
            p25Soak = true,
        },
        -- Phase 2 wave-side assignment.
        p2Group = P2_GROUP_LEFT,
        -- Phase 2.5 soak-group assignment.
        p25SoakGroup = P25_SOAK_A,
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
    },
})

Ulatek.PAD_SCALE_MIN = PAD_SCALE_MIN
Ulatek.PAD_SCALE_MAX = PAD_SCALE_MAX
Ulatek.PAD_SCALE_STEP = PAD_SCALE_STEP
Ulatek.P2_GROUP_LEFT = P2_GROUP_LEFT
Ulatek.P2_GROUP_RIGHT = P2_GROUP_RIGHT
Ulatek.P25_SOAK_A = P25_SOAK_A
Ulatek.P25_SOAK_B = P25_SOAK_B
Ulatek.P25_SOAK_C = P25_SOAK_C
Ulatek.ADDON_CHECK_MODULE_ID = ADDON_CHECK_MODULE_ID

ns.RaidRole.Attach(Ulatek)

---@param settings any
---@return UlatekMechanicReminder
local function SanitizeMechanicReminder(settings)
    if type(settings) ~= "table" then
        return {
            eggDeadline = false,
            causticWaves = false,
            wretchAoe = false,
            p2Gateway = true,
            p25Soak = true,
        }
    end
    settings.eggDeadline = settings.eggDeadline == true
    settings.causticWaves = settings.causticWaves == true
    settings.wretchAoe = settings.wretchAoe == true
    settings.p2Gateway = settings.p2Gateway == true
    settings.p25Soak = settings.p25Soak == true
    settings.addSoak = nil
    return settings
end

---@param key string
---@return boolean
local function ReminderEnabled(key)
    return Ulatek.db.mechanicReminder[key] == true
end

---@param key string
---@param enabled boolean
local function SetReminderEnabled(key, enabled)
    enabled = enabled == true
    if Ulatek.db.mechanicReminder[key] == enabled then
        return
    end
    Ulatek.db.mechanicReminder[key] = enabled
    if not enabled then
        Internals.HideMechanicCallout(key)
    end
end

function Ulatek:OnInit()
    self.db.mechanicReminder = SanitizeMechanicReminder(self.db.mechanicReminder)
    if not P2_GROUPS[self.db.p2Group] then
        self.db.p2Group = P2_GROUP_LEFT
    end
    if not P25_SOAK_GROUPS[self.db.p25SoakGroup] then
        self.db.p25SoakGroup = P25_SOAK_A
    end
    self:RepairCornerMarkers()
    if not ns.Position.IsValid(self.db.tacticalPadPosition) then
        self.db.tacticalPadPosition = { point = "CENTER", relativePoint = "CENTER", x = 0, y = 0 }
    end
    self.db.tacticalPadScale =
        Util.Snap(tonumber(self.db.tacticalPadScale) or 1, PAD_SCALE_MIN, PAD_SCALE_MAX, PAD_SCALE_STEP)
    -- Raid members must answer config checks; register regardless of UI, role, or encounter.
    ns.AddonCheck.Register(ADDON_CHECK_MODULE_ID, function()
        return Ulatek:GetAddonCheckConfig()
    end)
end

---@return boolean
function Ulatek:IsEggDeadlineReminderEnabled()
    return ReminderEnabled("eggDeadline")
end

---@param enabled boolean
function Ulatek:SetEggDeadlineReminderEnabled(enabled)
    SetReminderEnabled("eggDeadline", enabled)
end

---@return boolean
function Ulatek:IsCausticWavesReminderEnabled()
    return ReminderEnabled("causticWaves")
end

---@param enabled boolean
function Ulatek:SetCausticWavesReminderEnabled(enabled)
    SetReminderEnabled("causticWaves", enabled)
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
function Ulatek:IsP25SoakReminderEnabled()
    return ReminderEnabled("p25Soak")
end

---@param enabled boolean
function Ulatek:SetP25SoakReminderEnabled(enabled)
    SetReminderEnabled("p25Soak", enabled)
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
