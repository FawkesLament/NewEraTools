-- Ulatek AddonCheck snapshot, validator, and result columns.
-- The wire payload is a versioned table: add fields to SCHEMA_FIELDS, bump SCHEMA, and keep older keys.
local _, ns = ...
local L = ns.L

local Ulatek = ns.Modules.Get("Ulatek")

-- Increment when a new check field is added. Receivers ignore unknown keys; missing older keys still validate.
local SCHEMA = 2

Ulatek.ADDON_CHECK_SCHEMA = SCHEMA

local P2_GROUPS = {
    [Ulatek.P2_GROUP_LEFT] = true,
    [Ulatek.P2_GROUP_RIGHT] = true,
}

local P25_SOAK_GROUPS = {
    [Ulatek.P25_SOAK_A] = true,
    [Ulatek.P25_SOAK_B] = true,
    [Ulatek.P25_SOAK_C] = true,
}

local P25_SOAK_ENCODINGS = {
    [Ulatek.P25_SOAK_ENCODING_DEFAULT] = true,
    [Ulatek.P25_SOAK_ENCODING_DFT] = true,
    [Ulatek.P25_SOAK_ENCODING_NSRT] = true,
}

---@class UlatekAddonCheckField
---@field key string  Snapshot table key and AddonCheck panel column key.
---@field schema integer  Schema version that introduced this field.
---@field valid fun(value: any): boolean

-- Ordered check fields. Future fields append here with a higher `schema`.
---@type UlatekAddonCheckField[]
local SCHEMA_FIELDS = {
    {
        key = "p2Group",
        schema = 1,
        valid = function(value)
            return P2_GROUPS[value] == true
        end,
    },
    {
        key = "p25SoakGroup",
        schema = 1,
        valid = function(value)
            return P25_SOAK_GROUPS[value] == true
        end,
    },
    {
        key = "p25SoakEncoding",
        schema = 2,
        valid = function(value)
            return P25_SOAK_ENCODINGS[value] == true
        end,
    },
}

---@class UlatekAddonCheckConfig
---@field schema integer  Snapshot schema; extra keys from newer clients must be ignored.
---@field p2Group "left"|"right"
---@field p25SoakGroup "A"|"B"|"C"
---@field p25SoakEncoding UlatekP25SoakEncoding

---@param value any
---@return integer
local function SnapshotSchema(value)
    if type(value) ~= "number" or value ~= math.floor(value) or value < 1 then
        return 1
    end
    return value
end

---Live AddonCheck snapshot. Reads current settings; does not mutate them.
---Invalid values error so AddonCheck reports `provider_failed` instead of a fake default.
---@return UlatekAddonCheckConfig
function Ulatek:GetAddonCheckConfig()
    local p2Group = self.db.p2Group
    if not P2_GROUPS[p2Group] then
        error("Ulatek AddonCheck: invalid p2Group")
    end
    local p25SoakGroup = self.db.p25SoakGroup
    if not P25_SOAK_GROUPS[p25SoakGroup] then
        error("Ulatek AddonCheck: invalid p25SoakGroup")
    end
    local p25SoakEncoding = self.db.p25SoakEncoding
    if not P25_SOAK_ENCODINGS[p25SoakEncoding] then
        error("Ulatek AddonCheck: invalid p25SoakEncoding")
    end
    return {
        schema = SCHEMA,
        p2Group = p2Group,
        p25SoakGroup = p25SoakGroup,
        p25SoakEncoding = p25SoakEncoding,
    }
end

---AddonCheck panel validator: column keys to highlight, or nil when ok.
---Personal P2 / P2.5 assignments are displayed, not compared to the commander.
---Unknown keys (newer clients) are ignored. Fields newer than the peer's schema are not required.
---@param config any
---@param _localConfig any
---@return string[]|nil
function Ulatek.ValidateAddonCheckConfig(config, _localConfig)
    if type(config) ~= "table" then
        local flagged = {}
        for index = 1, #SCHEMA_FIELDS do
            flagged[index] = SCHEMA_FIELDS[index].key
        end
        return flagged
    end
    local schema = SnapshotSchema(config.schema)
    local flagged = {}
    for index = 1, #SCHEMA_FIELDS do
        local field = SCHEMA_FIELDS[index]
        if field.schema <= schema and not field.valid(config[field.key]) then
            flagged[#flagged + 1] = field.key
        end
    end
    if #flagged == 0 then
        return nil
    end
    return flagged
end

---@param value any
---@return string|nil
function Ulatek.FormatAddonCheckP2Group(value)
    if value == Ulatek.P2_GROUP_LEFT then
        return L.COMMON_LEFT
    end
    if value == Ulatek.P2_GROUP_RIGHT then
        return L.COMMON_RIGHT
    end
end

---@param value any
---@return string|nil
function Ulatek.FormatAddonCheckP25Soak(value)
    if value == Ulatek.P25_SOAK_A then
        return L.ULATEK_P25_SOAK_A
    end
    if value == Ulatek.P25_SOAK_B then
        return L.ULATEK_P25_SOAK_B
    end
    if value == Ulatek.P25_SOAK_C then
        return L.ULATEK_P25_SOAK_C
    end
end

---@param value any
---@return string|nil
function Ulatek.FormatAddonCheckP25SoakEncoding(value)
    if value == Ulatek.P25_SOAK_ENCODING_DEFAULT then
        return L.COMMON_DEFAULT
    end
    if value == Ulatek.P25_SOAK_ENCODING_DFT then
        return L.ULATEK_P25_SOAK_ENCODING_DFT
    end
    if value == Ulatek.P25_SOAK_ENCODING_NSRT then
        return L.ULATEK_P25_SOAK_ENCODING_NSRT
    end
end

---@return AddonCheckPanelColumn[]
function Ulatek.AddonCheckColumns()
    return {
        {
            key = "p2Group",
            title = L.ULATEK_P2_GROUP,
            format = Ulatek.FormatAddonCheckP2Group,
        },
        {
            key = "p25SoakGroup",
            title = L.ULATEK_P25_SOAK_GROUP,
            format = Ulatek.FormatAddonCheckP25Soak,
        },
        {
            key = "p25SoakEncoding",
            title = L.ULATEK_P25_SOAK_ENCODING,
            format = Ulatek.FormatAddonCheckP25SoakEncoding,
        },
    }
end
