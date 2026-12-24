-- Shared raid encounter metadata catalog: merges Encounter Journal raid bosses with static room definitions.
local _, ns = ...
local Instance = ns.Api.Instance

local EncounterCatalog = {}
ns.EncounterCatalog = EncounterCatalog

---@class RaidCatalogEntry
---@field instanceID integer

---@class StaticEncounterDef
---@field encounterID integer
---@field instanceID integer
---@field order integer|nil
---@field subzones string[]|nil

---@class EncounterMetadata
---@field encounterID integer
---@field instanceID integer
---@field instanceName string
---@field name string
---@field subzones string[]|nil
---@field journalEncounterID integer|nil
---@field order integer|nil

---@type table<string, RaidCatalogEntry>
local RAIDS = {
    VENOMOUS_ABYSS = {
        instanceID = 3004,
    },
    TIDEBOUND_GROTTO = {
        instanceID = 2987,
    },
    UNBINDING_OF_KITHIX = {
        instanceID = 1324,
    },
}
EncounterCatalog.RAIDS = RAIDS

local ID = {
    NEKZALI_THE_SOULCOILER = 3470,
    ENTOMBED_SENTINELS = 3445,
    VASHNIK_THE_MAGLIGNANT = 3455,
    THE_LOST_EXPLORERS = 3497,
    SSZORAK = 3420,
    TWIN_FANGS = 3421,
    COILED_ALTAR = 3429,
    ULATEK = 3492,
    NYMRISSA_WAVECALLER = 3379,
    KITHIX = 3513,
}
EncounterCatalog.ID = ID

---@type StaticEncounterDef[]
local STATIC_ENCOUNTERS = {
    {
        encounterID = ID.NEKZALI_THE_SOULCOILER,
        instanceID = RAIDS.VENOMOUS_ABYSS.instanceID,
        order = 1,
        subzones = { "The Soulcoil Well", "盘魂之井" },
    },
    {
        encounterID = ID.ENTOMBED_SENTINELS,
        instanceID = RAIDS.VENOMOUS_ABYSS.instanceID,
        order = 2,
        subzones = { "The Venomducts", "毒瀑回廊" },
    },
    {
        encounterID = ID.THE_LOST_EXPLORERS,
        instanceID = RAIDS.VENOMOUS_ABYSS.instanceID,
        order = 3,
        subzones = { "Mor'zahi's Tomb", "莫尔扎希之墓" },
    },
    {
        encounterID = ID.VASHNIK_THE_MAGLIGNANT,
        instanceID = RAIDS.VENOMOUS_ABYSS.instanceID,
        order = 4,
        subzones = { "The Chamber of Virulence", "邪毒密室" },
    },
    {
        encounterID = ID.SSZORAK,
        instanceID = RAIDS.VENOMOUS_ABYSS.instanceID,
        order = 5,
        subzones = { "Altar of the Six Winds", "六风祭坛" },
    },
    {
        encounterID = ID.TWIN_FANGS,
        instanceID = RAIDS.VENOMOUS_ABYSS.instanceID,
        order = 6,
        subzones = { "Pit of Fangs", "毒牙深渊" },
    },
    {
        encounterID = ID.COILED_ALTAR,
        instanceID = RAIDS.VENOMOUS_ABYSS.instanceID,
        order = 7,
        subzones = { "The Coiled Altar", "盘卷祭坛" },
    },
    {
        encounterID = ID.ULATEK,
        instanceID = RAIDS.VENOMOUS_ABYSS.instanceID,
        order = 8,
        subzones = { "The Tomb of Ula'tek", "乌拉特克之墓" },
    },
    {
        encounterID = ID.NYMRISSA_WAVECALLER,
        instanceID = RAIDS.TIDEBOUND_GROTTO.instanceID,
        order = 1,
        subzones = { "The Tidebound Grotto", "潮缚石窟" },
    },
    {
        encounterID = ID.KITHIX,
        instanceID = RAIDS.UNBINDING_OF_KITHIX.instanceID,
        order = 1,
        subzones = {"The Unbinding of Kith'ix", "基希克斯破封"}
    },
}

---@type table<integer, StaticEncounterDef>
local STATIC_BY_ID = {}
for _, def in ipairs(STATIC_ENCOUNTERS) do
    STATIC_BY_ID[def.encounterID] = def
end

---@param subzones string[]|nil
---@return string[]|nil
local function CopySubzones(subzones)
    if type(subzones) ~= "table" then
        return nil
    end
    local copy = {}
    for index = 1, #subzones do
        copy[index] = subzones[index]
    end
    return copy
end

---@param ejEntry RaidEncounterInfo|nil
---@param staticDef StaticEncounterDef|nil
---@return EncounterMetadata
local function BuildMetadata(ejEntry, staticDef)
    local encounterID = (ejEntry and ejEntry.encounterID) or staticDef.encounterID
    local instanceID = (ejEntry and ejEntry.instanceID) or staticDef.instanceID
    local name = (ejEntry and type(ejEntry.name) == "string" and ejEntry.name ~= "" and ejEntry.name)
        or tostring(encounterID)
    local instanceName = (
        ejEntry
        and type(ejEntry.instanceName) == "string"
        and ejEntry.instanceName ~= ""
        and ejEntry.instanceName
    ) or ""
    return {
        encounterID = encounterID,
        instanceID = instanceID,
        instanceName = instanceName,
        name = name,
        subzones = staticDef and CopySubzones(staticDef.subzones) or nil,
        journalEncounterID = ejEntry and ejEntry.journalEncounterID or nil,
        order = (ejEntry and ejEntry.order) or (staticDef and staticDef.order) or nil,
    }
end

---Returns all known raid encounters: Encounter Journal current-tier bosses merged with static metadata,
---followed by any static-only entries not returned by the Encounter Journal.
---@return EncounterMetadata[]
function EncounterCatalog.List()
    local result = {}
    local seen = {}

    for _, ejEntry in ipairs(Instance.ListCurrentTierRaidEncounters()) do
        if type(ejEntry.encounterID) == "number" and not seen[ejEntry.encounterID] then
            seen[ejEntry.encounterID] = true
            result[#result + 1] = BuildMetadata(ejEntry, STATIC_BY_ID[ejEntry.encounterID])
        end
    end

    for _, staticDef in ipairs(STATIC_ENCOUNTERS) do
        if not seen[staticDef.encounterID] then
            seen[staticDef.encounterID] = true
            result[#result + 1] = BuildMetadata(nil, staticDef)
        end
    end

    return result
end

---Returns metadata for `encounterID` from the Encounter Journal or static catalog, or nil if unknown.
---@param encounterID any
---@return EncounterMetadata|nil
function EncounterCatalog.Get(encounterID)
    if type(encounterID) ~= "number" then
        return nil
    end
    local staticDef = STATIC_BY_ID[encounterID]
    for _, ejEntry in ipairs(Instance.ListCurrentTierRaidEncounters()) do
        if ejEntry.encounterID == encounterID then
            return BuildMetadata(ejEntry, staticDef)
        end
    end
    if staticDef then
        return BuildMetadata(nil, staticDef)
    end
    return nil
end

---Returns metadata for `encounterID`, asserting that it exists in the catalog.
---@param encounterID integer
---@return EncounterMetadata
function EncounterCatalog.Require(encounterID)
    local entry = EncounterCatalog.Get(encounterID)
    assert(entry ~= nil, "Unknown encounterID: " .. tostring(encounterID))
    return entry
end

---Whether `encounterID` is present in the Encounter Journal or static catalog.
---@param encounterID any
---@return boolean
function EncounterCatalog.IsKnown(encounterID)
    return EncounterCatalog.Get(encounterID) ~= nil
end

---Returns the localized display name for `encounterID`, falling back to `tostring(encounterID)`.
---@param encounterID integer
---@return string
function EncounterCatalog.GetName(encounterID)
    local entry = EncounterCatalog.Get(encounterID)
    if entry then
        return entry.name
    end
    return tostring(encounterID)
end

---Finds the catalog encounter matching `instanceID` and `subzone` (defaults to the player's current location).
---@param instanceID integer|nil
---@param subzone string|nil
---@return EncounterMetadata|nil
function EncounterCatalog.FindByRoom(instanceID, subzone)
    local targetInstanceID = instanceID
    if targetInstanceID == nil then
        targetInstanceID = Instance.GetInfo().instanceID
    end
    local targetSubzone = subzone
    if targetSubzone == nil then
        targetSubzone = Instance.GetSubZoneText()
    end
    if type(targetSubzone) ~= "string" or targetSubzone == "" then
        return nil
    end

    for _, staticDef in ipairs(STATIC_ENCOUNTERS) do
        if staticDef.instanceID == targetInstanceID and type(staticDef.subzones) == "table" then
            for index = 1, #staticDef.subzones do
                if staticDef.subzones[index] == targetSubzone then
                    return EncounterCatalog.Get(staticDef.encounterID)
                end
            end
        end
    end
    return nil
end
