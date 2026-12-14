-- Core logic for automatic battle pet summoning (daily random pets and profession utility pets).
local _, ns = ...
local L = ns.L
local ResourceScope = ns.ResourceScope
local Util = ns.Util
local Combat = ns.Api.Combat
local Instance = ns.Api.Instance
local PetJournal = ns.Api.PetJournal
local Player = ns.Api.Player
local Profession = ns.Api.Profession
local Timer = ns.Api.Timer

local COOLDOWN_MINUTES_MIN = 1
local COOLDOWN_MINUTES_MAX = 15
local COOLDOWN_MINUTES_STEP = 1
local DEFAULT_COOLDOWN_MINUTES = 3
local SECONDS_PER_MINUTE = 60
local DELAYED_SUMMON_SECONDS = 1
local RANDOM_ANNOUNCE_TIMEOUT = 2

---@alias CompanionPetPetPool "ALL"|"FAVORITES"|"SPECIFIC"
---@alias CompanionPetSpecificPetStatus "EMPTY"|"INVALID_ID"|"INVALID_NAME"|"NOT_OWNED"|"OK"

local POOL_ALL = "ALL"
local POOL_FAVORITES = "FAVORITES"
local POOL_SPECIFIC = "SPECIFIC"

---@class ProfessionPetEntry
---@field profession integer
---@field professionLabel string
---@field speciesIDs integer[]  Priority-ordered battle pet speciesIDs; first owned & summonable wins.
---@field petLabels string[]  Localized display names matching `speciesIDs` for UI rules display.
---@field message string|nil

-- Extensible ordered profession -> battle pet rules (single source of truth for logic and UI).
---@type ProfessionPetEntry[]
local PROFESSION_PET_RULES = {
    {
        profession = Profession.COOKING,
        professionLabel = L.COMPANION_PET_PROFESSION_COOKING,
        speciesIDs = {
            297, -- Lil' Ragnaros
            1204, -- Pierre
        },
        petLabels = {
            L.COMPANION_PET_PET_LIL_RAGNAROS,
            L.COMPANION_PET_PET_PIERRE,
        },
        message = L.COMPANION_PET_SUMMON_COOKING,
    },
    {
        profession = Profession.BLACKSMITHING,
        professionLabel = L.COMPANION_PET_PROFESSION_BLACKSMITHING,
        speciesIDs = {
            3274, -- Alvin the Anvil
        },
        petLabels = {
            L.COMPANION_PET_PET_ALVIN,
        },
        message = L.COMPANION_PET_SUMMON_BLACKSMITHING,
    },
}

---@type table<integer, ProfessionPetEntry>
local PROFESSION_PETS = {}
for i = 1, #PROFESSION_PET_RULES do
    local rule = PROFESSION_PET_RULES[i]
    PROFESSION_PETS[rule.profession] = rule
end

---@class CompanionPet: Module
local CompanionPet = ns.Modules.New("CompanionPet", {
    defaults = {
        casualEnabled = false,
        ---@type CompanionPetPetPool
        petPool = POOL_ALL,
        ---@type integer|nil
        specificSpeciesID = nil,
        cooldownMinutes = DEFAULT_COOLDOWN_MINUTES,
        disableInInstance = true,
        utilityEnabled = false,
    },
})

CompanionPet.POOL_ALL = POOL_ALL
CompanionPet.POOL_FAVORITES = POOL_FAVORITES
CompanionPet.POOL_SPECIFIC = POOL_SPECIFIC
CompanionPet.COOLDOWN_MINUTES_MIN = COOLDOWN_MINUTES_MIN
CompanionPet.COOLDOWN_MINUTES_MAX = COOLDOWN_MINUTES_MAX
CompanionPet.COOLDOWN_MINUTES_STEP = COOLDOWN_MINUTES_STEP
CompanionPet.DELAYED_SUMMON_SECONDS = DELAYED_SUMMON_SECONDS
CompanionPet.PROFESSION_PET_RULES = PROFESSION_PET_RULES
CompanionPet.PROFESSION_PETS = PROFESSION_PETS

---@type number|nil
local lastRandomSummonTime = nil
---@type table|nil
local pendingRandomTimer = nil
---@type fun()|nil
local randomAnnounceUnsub = nil
---@type table|nil
local randomAnnounceTimer = nil
---@type ResourceScope|nil
local casualScope = nil
---@type ResourceScope|nil
local utilityScope = nil

local function CancelPendingRandomTimer()
    if pendingRandomTimer then
        pendingRandomTimer:Cancel()
        pendingRandomTimer = nil
    end
end

local function CancelRandomAnnounceWatcher()
    if randomAnnounceUnsub then
        randomAnnounceUnsub()
        randomAnnounceUnsub = nil
    end
    if randomAnnounceTimer then
        randomAnnounceTimer:Cancel()
        randomAnnounceTimer = nil
    end
end

---@param template string
---@param petGUID string|nil
local function AnnounceSummon(template, petGUID)
    local petLink = PetJournal.GetPetLink(petGUID)
    if petLink then
        Util.Print(string.format(template, petLink))
    end
end

---@param previousGUID string|nil
local function WatchRandomSummonAnnouncement(previousGUID)
    CancelRandomAnnounceWatcher()
    local currentGUID = PetJournal.GetSummonedPetGUID()
    if currentGUID ~= nil and currentGUID ~= previousGUID then
        AnnounceSummon(L.COMPANION_PET_SUMMON_RANDOM, currentGUID)
        return
    end
    randomAnnounceUnsub = PetJournal.OnSummonedPetChanged(function()
        local summonedGUID = PetJournal.GetSummonedPetGUID()
        if summonedGUID ~= nil and summonedGUID ~= previousGUID then
            CancelRandomAnnounceWatcher()
            AnnounceSummon(L.COMPANION_PET_SUMMON_RANDOM, summonedGUID)
        end
    end)
    randomAnnounceTimer = Timer.NewTimer(RANDOM_ANNOUNCE_TIMEOUT, function()
        CancelRandomAnnounceWatcher()
    end)
end

---@return boolean
local function CanSummonRandomPet()
    if CompanionPet:IsDisableInInstance() and Instance.IsInInstance() then
        return false
    end
    if Combat.IsLockedDown() or Combat.IsInCombat() then
        return false
    end
    if Player.IsStealthed() then
        return false
    end
    if Player.IsDeadOrGhost() or Player.IsFlying() or Player.IsOnTaxi() then
        return false
    end
    if Player.IsCastingOrChanneling() then
        return false
    end
    return true
end

---@param pool any
---@return boolean
local function IsValidPetPool(pool)
    return pool == POOL_ALL or pool == POOL_FAVORITES or pool == POOL_SPECIFIC
end

---@param value any
---@return integer|nil
local function NormalizeSpeciesID(value)
    local num = tonumber(value)
    if type(num) ~= "number" or num < 1 or math.floor(num) ~= num then
        return nil
    end
    return num
end

---Attempts to summon a battle pet according to the configured pet pool, honoring cooldown and safety guards.
---@return boolean  True when a pet summon was requested.
local function TrySummonRandomPet()
    if not CompanionPet:IsCasualEnabled() then
        return false
    end
    local now = Timer.GetTime()
    local cooldownSeconds = CompanionPet:GetCooldownMinutes() * SECONDS_PER_MINUTE
    if lastRandomSummonTime ~= nil and (now - lastRandomSummonTime) < cooldownSeconds then
        return false
    end
    if not CanSummonRandomPet() then
        return false
    end
    local pool = CompanionPet:GetPetPool()
    if pool == POOL_SPECIFIC then
        local speciesID = CompanionPet:GetSpecificSpeciesID()
        if not speciesID then
            return false
        end
        local petGUID = PetJournal.FindOwnedPetGUID(speciesID)
        if not petGUID then
            return false
        end
        local summonedGUID = PetJournal.GetSummonedPetGUID()
        if summonedGUID == petGUID then
            return false
        end
        if summonedGUID ~= nil and PetJournal.GetSpeciesIdByPetGUID(summonedGUID) == speciesID then
            return false
        end
        if not PetJournal.IsPetSummonable(petGUID) then
            return false
        end
        if PetJournal.SummonPetByGUID(petGUID) then
            lastRandomSummonTime = now
            AnnounceSummon(L.COMPANION_PET_SUMMON_RANDOM, petGUID)
            return true
        end
        return false
    end
    local previousGUID = PetJournal.GetSummonedPetGUID()
    if PetJournal.SummonRandomPet(pool == POOL_FAVORITES) then
        lastRandomSummonTime = now
        WatchRandomSummonAnnouncement(previousGUID)
        return true
    end
    return false
end

---Schedules a short deferred random-pet summon (for loading screens and popup events).
local function ScheduleRandomSummon()
    if not CompanionPet:IsCasualEnabled() then
        return
    end
    CancelPendingRandomTimer()
    pendingRandomTimer = Timer.NewTimer(DELAYED_SUMMON_SECONDS, function()
        pendingRandomTimer = nil
        TrySummonRandomPet()
    end)
end

---@param speciesIDs integer[]
---@param targetSpeciesID integer|nil
---@return boolean
local function ContainsSpecies(speciesIDs, targetSpeciesID)
    if targetSpeciesID == nil then
        return false
    end
    for i = 1, #speciesIDs do
        if speciesIDs[i] == targetSpeciesID then
            return true
        end
    end
    return false
end

---Attempts to summon the utility pet mapped to the currently open profession window.
---Ignores random-summon cooldown and instance restrictions, and does not refresh random cooldown.
---@return boolean  True when a profession pet summon was requested.
local function TrySummonProfessionPet()
    if not CompanionPet:IsUtilityEnabled() then
        return false
    end
    if Combat.IsLockedDown() then
        return false
    end
    local profession = Profession.GetCurrentBaseProfession()
    local entry = profession and PROFESSION_PETS[profession] or nil
    if not entry then
        return false
    end

    local summonedGUID = PetJournal.GetSummonedPetGUID()
    local summonedSpeciesID = summonedGUID and PetJournal.GetSpeciesIdByPetGUID(summonedGUID) or nil
    -- Already have a matching utility pet for this profession summoned; never dismiss or swap it.
    if ContainsSpecies(entry.speciesIDs, summonedSpeciesID) then
        return false
    end

    for i = 1, #entry.speciesIDs do
        local petGUID = PetJournal.FindOwnedPetGUID(entry.speciesIDs[i])
        if petGUID then
            -- SummonPetByGUID toggles the pet off if it is already active; skip if already out.
            if summonedGUID == petGUID then
                return false
            end
            if PetJournal.IsPetSummonable(petGUID) then
                if PetJournal.SummonPetByGUID(petGUID) then
                    AnnounceSummon(entry.message or L.COMPANION_PET_SUMMON_PROFESSION, petGUID)
                    return true
                end
                return false
            end
        end
    end
    return false
end

local function SubscribeCasualEvents()
    if casualScope then
        return
    end
    local scope = ResourceScope.New()
    scope:Subscribe(Player.OnQuestTurnedIn, TrySummonRandomPet)
    scope:Subscribe(Player.OnAchievementEarned, ScheduleRandomSummon)
    scope:Subscribe(Instance.OnEnteringWorld, ScheduleRandomSummon)
    scope:Subscribe(Instance.OnZoneChangedNewArea, ScheduleRandomSummon)
    scope:Subscribe(Player.OnTradeCompleted, TrySummonRandomPet)
    scope:Add(CancelPendingRandomTimer)
    scope:Add(CancelRandomAnnounceWatcher)
    casualScope = scope
end

local function UnsubscribeCasualEvents()
    if not casualScope then
        CancelPendingRandomTimer()
        CancelRandomAnnounceWatcher()
        return
    end
    local scope = casualScope
    casualScope = nil
    scope:Dispose()
end

local function SubscribeUtilityEvents()
    if utilityScope then
        return
    end
    local scope = ResourceScope.New()
    scope:Subscribe(Profession.OnTradeSkillShow, TrySummonProfessionPet)
    utilityScope = scope
end

local function UnsubscribeUtilityEvents()
    if not utilityScope then
        return
    end
    local scope = utilityScope
    utilityScope = nil
    scope:Dispose()
end

---@return boolean
function CompanionPet:IsCasualEnabled()
    return self.db.casualEnabled == true
end

---@param enabled boolean
function CompanionPet:SetCasualEnabled(enabled)
    enabled = enabled == true
    if self.db.casualEnabled == enabled then
        return
    end
    self.db.casualEnabled = enabled
    if enabled then
        SubscribeCasualEvents()
    else
        UnsubscribeCasualEvents()
    end
end

---@return CompanionPetPetPool
function CompanionPet:GetPetPool()
    local pool = self.db.petPool
    if IsValidPetPool(pool) then
        return pool
    end
    return POOL_ALL
end

---@param pool CompanionPetPetPool
function CompanionPet:SetPetPool(pool)
    if not IsValidPetPool(pool) then
        return
    end
    self.db.petPool = pool
end

---@return integer|nil
function CompanionPet:GetSpecificSpeciesID()
    return NormalizeSpeciesID(self.db.specificSpeciesID)
end

---@param speciesID integer|string|nil
function CompanionPet:SetSpecificSpeciesID(speciesID)
    self.db.specificSpeciesID = NormalizeSpeciesID(speciesID)
end

---Resolves a specific pet input (numeric speciesID or pet name) for UI feedback and persistence.
---Pure-digit strings (and numbers) are resolved as speciesIDs; other non-empty strings are
---looked up by pet name and converted to their speciesID before checking ownership.
---@param input integer|string|nil
---@return CompanionPetSpecificPetStatus status
---@return string|nil petLink
---@return integer|nil speciesID
function CompanionPet:ResolveSpecificPet(input)
    if input == nil then
        return "EMPTY", nil, nil
    end

    local speciesID
    if type(input) == "number" then
        local normalized = NormalizeSpeciesID(input)
        if not normalized or not PetJournal.SpeciesExists(normalized) then
            return "INVALID_ID", nil, nil
        end
        speciesID = normalized
    elseif type(input) == "string" then
        local trimmed = input:match("^%s*(.-)%s*$")
        if trimmed == "" then
            return "EMPTY", nil, nil
        end
        if trimmed:match("^%d+$") then
            local normalized = NormalizeSpeciesID(trimmed)
            if not normalized or not PetJournal.SpeciesExists(normalized) then
                return "INVALID_ID", nil, nil
            end
            speciesID = normalized
        else
            local resolved = NormalizeSpeciesID(PetJournal.FindSpeciesIDByName(trimmed))
            if not resolved then
                return "INVALID_NAME", nil, nil
            end
            speciesID = resolved
        end
    else
        return "INVALID_ID", nil, nil
    end

    local petGUID = PetJournal.FindOwnedPetGUID(speciesID)
    if not petGUID then
        return "NOT_OWNED", nil, speciesID
    end
    return "OK", PetJournal.GetPetLink(petGUID), speciesID
end

---@return integer
function CompanionPet:GetCooldownMinutes()
    local raw = self.db.cooldownMinutes
    if type(raw) ~= "number" then
        return DEFAULT_COOLDOWN_MINUTES
    end
    return Util.Snap(raw, COOLDOWN_MINUTES_MIN, COOLDOWN_MINUTES_MAX, COOLDOWN_MINUTES_STEP)
end

---@param minutes number
function CompanionPet:SetCooldownMinutes(minutes)
    if type(minutes) ~= "number" then
        return
    end
    self.db.cooldownMinutes = Util.Snap(minutes, COOLDOWN_MINUTES_MIN, COOLDOWN_MINUTES_MAX, COOLDOWN_MINUTES_STEP)
end

---@return boolean
function CompanionPet:IsDisableInInstance()
    return self.db.disableInInstance ~= false
end

---@param disable boolean
function CompanionPet:SetDisableInInstance(disable)
    self.db.disableInInstance = disable == true
end

---@return boolean
function CompanionPet:IsUtilityEnabled()
    return self.db.utilityEnabled == true
end

---@param enabled boolean
function CompanionPet:SetUtilityEnabled(enabled)
    enabled = enabled == true
    if self.db.utilityEnabled == enabled then
        return
    end
    self.db.utilityEnabled = enabled
    if enabled then
        SubscribeUtilityEvents()
    else
        UnsubscribeUtilityEvents()
    end
end

---Applies the persisted enabled states to event subscriptions. Called from OnEnable.
function CompanionPet:StartMonitoring()
    if self:IsCasualEnabled() then
        SubscribeCasualEvents()
    else
        UnsubscribeCasualEvents()
    end
    if self:IsUtilityEnabled() then
        SubscribeUtilityEvents()
    else
        UnsubscribeUtilityEvents()
    end
end
