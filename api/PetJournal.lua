-- Thin adapter around Blizzard's C_PetJournal API for summoning and querying battle pets.
local _, ns = ...

local PetJournal = {}
ns.Api.PetJournal = PetJournal

---Summons a random collected battle pet (`favoriteOnly = false` includes all owned pets).
---@param favoriteOnly boolean
---@return boolean  True when the Blizzard API call was invoked.
function PetJournal.SummonRandomPet(favoriteOnly)
    if not C_PetJournal or type(C_PetJournal.SummonRandomPet) ~= "function" then
        return false
    end
    C_PetJournal.SummonRandomPet(favoriteOnly == true)
    return true
end

---GUID of the currently summoned battle pet, or nil when none is active.
---@return string|nil
function PetJournal.GetSummonedPetGUID()
    if not C_PetJournal or type(C_PetJournal.GetSummonedPetGUID) ~= "function" then
        return nil
    end
    local guid = C_PetJournal.GetSummonedPetGUID()
    if type(guid) ~= "string" or guid == "" then
        return nil
    end
    return guid
end

---Species ID for a collected pet GUID, or nil when unavailable.
---@param petGUID string|nil
---@return integer|nil
function PetJournal.GetSpeciesIdByPetGUID(petGUID)
    if type(petGUID) ~= "string" or petGUID == "" then
        return nil
    end
    if not C_PetJournal or type(C_PetJournal.GetPetInfoByPetID) ~= "function" then
        return nil
    end
    local speciesID = C_PetJournal.GetPetInfoByPetID(petGUID)
    if type(speciesID) == "number" then
        return speciesID
    end
    return nil
end

---Whether `speciesID` corresponds to a valid battle pet species in the game database.
---@param speciesID integer
---@return boolean
function PetJournal.SpeciesExists(speciesID)
    if type(speciesID) ~= "number" or speciesID < 1 or math.floor(speciesID) ~= speciesID then
        return false
    end
    if not C_PetJournal or type(C_PetJournal.GetPetInfoBySpeciesID) ~= "function" then
        return false
    end
    local speciesName = C_PetJournal.GetPetInfoBySpeciesID(speciesID)
    return type(speciesName) == "string" and speciesName ~= ""
end

---Resolves a battle pet name (localized species name, or an owned pet's custom name)
---to its numeric species ID, or nil when no matching pet is found.
---@param petName string
---@return integer|nil
function PetJournal.FindSpeciesIDByName(petName)
    if type(petName) ~= "string" or not C_PetJournal then
        return nil
    end
    local trimmed = petName:match("^%s*(.-)%s*$")
    if trimmed == "" then
        return nil
    end
    if type(C_PetJournal.FindPetIDByName) == "function" then
        local speciesID = C_PetJournal.FindPetIDByName(trimmed)
        if type(speciesID) == "number" and speciesID >= 1 and math.floor(speciesID) == speciesID then
            return speciesID
        end
    end
    if type(C_PetJournal.GetNumPets) == "function" and type(C_PetJournal.GetPetInfoByIndex) == "function" then
        local numPets = C_PetJournal.GetNumPets()
        if type(numPets) == "number" and numPets > 0 then
            local needle = string.lower(trimmed)
            for index = 1, numPets do
                local _, entrySpeciesID, _, customName, _, _, _, speciesName = C_PetJournal.GetPetInfoByIndex(index)
                if
                    type(entrySpeciesID) == "number"
                    and entrySpeciesID >= 1
                    and math.floor(entrySpeciesID) == entrySpeciesID
                then
                    if
                        (type(speciesName) == "string" and string.lower(speciesName) == needle)
                        or (type(customName) == "string" and customName ~= "" and string.lower(customName) == needle)
                    then
                        return entrySpeciesID
                    end
                end
            end
        end
    end
    return nil
end

---Finds a collected pet GUID for `speciesID`, or nil if the player does not own it.
---Tries localized species name lookup first (independent of Pet Journal UI filters),
---then falls back to scanning the journal in case the pet was renamed.
---@param speciesID integer
---@return string|nil
function PetJournal.FindOwnedPetGUID(speciesID)
    if type(speciesID) ~= "number" or not C_PetJournal then
        return nil
    end
    if
        type(C_PetJournal.GetPetInfoBySpeciesID) == "function"
        and type(C_PetJournal.FindPetIDByName) == "function"
    then
        local speciesName = C_PetJournal.GetPetInfoBySpeciesID(speciesID)
        if type(speciesName) == "string" and speciesName ~= "" then
            local foundSpeciesID, petGUID = C_PetJournal.FindPetIDByName(speciesName)
            if foundSpeciesID == speciesID and type(petGUID) == "string" and petGUID ~= "" then
                return petGUID
            end
        end
    end
    if type(C_PetJournal.GetNumPets) == "function" and type(C_PetJournal.GetPetInfoByIndex) == "function" then
        local numPets = C_PetJournal.GetNumPets()
        if type(numPets) == "number" and numPets > 0 then
            for index = 1, numPets do
                local petGUID, entrySpeciesID, owned = C_PetJournal.GetPetInfoByIndex(index)
                if owned and entrySpeciesID == speciesID and type(petGUID) == "string" and petGUID ~= "" then
                    return petGUID
                end
            end
        end
    end
    return nil
end

---Whether `petGUID` can currently be summoned (`C_PetJournal.PetIsSummonable`).
---@param petGUID string|nil
---@return boolean
function PetJournal.IsPetSummonable(petGUID)
    if type(petGUID) ~= "string" or petGUID == "" then
        return false
    end
    if not C_PetJournal or type(C_PetJournal.PetIsSummonable) ~= "function" then
        return false
    end
    return C_PetJournal.PetIsSummonable(petGUID) == true
end

---Summons (or dismisses, if already active) the pet identified by `petGUID`.
---@param petGUID string
---@return boolean  True when the Blizzard API call was invoked.
function PetJournal.SummonPetByGUID(petGUID)
    if type(petGUID) ~= "string" or petGUID == "" then
        return false
    end
    if not C_PetJournal or type(C_PetJournal.SummonPetByGUID) ~= "function" then
        return false
    end
    C_PetJournal.SummonPetByGUID(petGUID)
    return true
end

---Clickable chat hyperlink for `petGUID`, falling back to custom/species name if unavailable.
---@param petGUID string|nil
---@return string|nil
function PetJournal.GetPetLink(petGUID)
    if type(petGUID) ~= "string" or petGUID == "" or not C_PetJournal then
        return nil
    end
    if type(C_PetJournal.GetBattlePetLink) == "function" then
        local link = C_PetJournal.GetBattlePetLink(petGUID)
        if type(link) == "string" and link ~= "" then
            return link
        end
    end
    if type(C_PetJournal.GetPetInfoByPetID) == "function" then
        local _, customName, _, _, _, _, _, speciesName = C_PetJournal.GetPetInfoByPetID(petGUID)
        if type(customName) == "string" and customName ~= "" then
            return customName
        end
        if type(speciesName) == "string" and speciesName ~= "" then
            return speciesName
        end
    end
    return nil
end

---Calls `callback` when the active companion pet may have changed (`COMPANION_UPDATE` for CRITTER).
---@param callback fun()
---@return fun()  Unsubscribe; safe to call more than once.
function PetJournal.OnSummonedPetChanged(callback)
    return ns.Api.GameEvents.Listen("COMPANION_UPDATE", function(companionType)
        if companionType == nil or companionType == "CRITTER" then
            callback()
        end
    end)
end
