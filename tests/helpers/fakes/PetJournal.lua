-- Fake PetJournal API adapter for out-of-game unit tests.
return function()
    local PetJournal = {
        summonedGUID = nil,
        ---@type table<integer, boolean>  speciesID -> exists in pet database
        validSpecies = {},
        ---@type table<string, integer>  pet name (exact or lowercased) -> speciesID
        speciesByName = {},
        ---@type table<integer, string>  speciesID -> petGUID
        ownedBySpecies = {},
        ---@type table<string, integer>  petGUID -> speciesID
        speciesByGUID = {},
        ---@type table<string, boolean>  petGUID -> summonable (defaults to true when omitted)
        summonableByGUID = {},
        ---@type table<string, string>  petGUID -> chat link
        linksByGUID = {},
        summonedPetChangedCallbacks = {},
        randomSummonCalls = {},
        guidSummonCalls = {},
    }

    function PetJournal.AddOwnedPet(speciesID, petGUID, summonable, link)
        PetJournal.validSpecies[speciesID] = true
        PetJournal.ownedBySpecies[speciesID] = petGUID
        PetJournal.speciesByGUID[petGUID] = speciesID
        PetJournal.linksByGUID[petGUID] = link or ("|Hbattlepet:" .. tostring(speciesID) .. "|h[Pet-" .. tostring(speciesID) .. "]|h")
        if summonable == nil then
            PetJournal.summonableByGUID[petGUID] = true
        else
            PetJournal.summonableByGUID[petGUID] = summonable
        end
    end

    function PetJournal.SpeciesExists(speciesID)
        return type(speciesID) == "number" and PetJournal.validSpecies[speciesID] == true
    end

    function PetJournal.FindSpeciesIDByName(petName)
        if type(petName) ~= "string" then
            return nil
        end
        local trimmed = petName:match("^%s*(.-)%s*$")
        if trimmed == "" then
            return nil
        end
        local direct = PetJournal.speciesByName[trimmed]
        if direct ~= nil then
            return direct
        end
        local needle = string.lower(trimmed)
        for name, speciesID in pairs(PetJournal.speciesByName) do
            if string.lower(name) == needle then
                return speciesID
            end
        end
        return nil
    end

    function PetJournal.GetPetLink(petGUID)
        return PetJournal.linksByGUID[petGUID]
    end

    function PetJournal.OnSummonedPetChanged(callback)
        table.insert(PetJournal.summonedPetChangedCallbacks, callback)
        local removed = false
        return function()
            if removed then
                return
            end
            removed = true
            for index, candidate in ipairs(PetJournal.summonedPetChangedCallbacks) do
                if candidate == callback then
                    table.remove(PetJournal.summonedPetChangedCallbacks, index)
                    return
                end
            end
        end
    end

    function PetJournal.FireSummonedPetChanged(newGUID)
        if newGUID ~= nil then
            PetJournal.summonedGUID = newGUID
        end
        local snapshot = {}
        for index = 1, #PetJournal.summonedPetChangedCallbacks do
            snapshot[index] = PetJournal.summonedPetChangedCallbacks[index]
        end
        for index = 1, #snapshot do
            snapshot[index]()
        end
    end

    function PetJournal.SummonRandomPet(favoriteOnly)
        table.insert(PetJournal.randomSummonCalls, favoriteOnly == true)
        return true
    end

    function PetJournal.GetSummonedPetGUID()
        return PetJournal.summonedGUID
    end

    function PetJournal.GetSpeciesIdByPetGUID(petGUID)
        return PetJournal.speciesByGUID[petGUID]
    end

    function PetJournal.FindOwnedPetGUID(speciesID)
        return PetJournal.ownedBySpecies[speciesID]
    end

    function PetJournal.IsPetSummonable(petGUID)
        return PetJournal.summonableByGUID[petGUID] == true
    end

    function PetJournal.SummonPetByGUID(petGUID)
        table.insert(PetJournal.guidSummonCalls, petGUID)
        if PetJournal.summonedGUID == petGUID then
            PetJournal.summonedGUID = nil
        else
            PetJournal.summonedGUID = petGUID
        end
        return true
    end

    return PetJournal
end
