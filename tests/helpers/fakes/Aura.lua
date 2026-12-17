return function()
    local Aura = {
        UNIT_PLAYER = "player",
        UNIT_TARGET = "target",
        UNIT_FOCUS = "focus",
        FILTER_HELPFUL = "HELPFUL",
        FILTER_HARMFUL = "HARMFUL",
        supported = true,
    }

    local supported = {
        player = { HELPFUL = true },
        target = { HARMFUL = true },
        focus = { HARMFUL = true },
    }

    function Aura.IsSupportedSource(unit, auraType)
        local auraTypes = supported[unit]
        return auraTypes ~= nil and auraTypes[auraType] == true
    end

    -- Tests load api/Aura.lua (see REAL_API_FILES). These stay so the fake file still defines the API.
    function Aura.CanApplyIncludeSpellFilter(unit, auraType)
        return Aura.IsSupportedSource(unit, auraType) and unit == Aura.UNIT_PLAYER
    end

    function Aura.OnUnitContextChanged(_callback) end

    function Aura.EnsureLoaded()
        return true
    end

    function Aura.IsSupported()
        return Aura.supported == true
    end

    ---@param spellId integer
    ---@return table
    function Aura.BuildIncludeSpellFilters(spellId)
        return {
            includeSpellIDs = { [spellId] = true },
        }
    end

    Aura.SORT_METHOD = {
        DEFAULT = "Default",
        EXPIRATION = "Expiration",
        EXPIRATION_ONLY = "ExpirationOnly",
        NAME = "Name",
        BIG_DEFENSIVE = "BigDefensive",
        UNSORTED = "Unsorted",
    }

    Aura.SORT_DIRECTION = {
        NORMAL = "Normal",
        REVERSE = "Reverse",
    }

    function Aura.HasSort(method, direction)
        return Aura.supported == true and type(method) == "string" and type(direction) == "string"
    end

    function Aura.ResolveSort(method, direction)
        return method, direction
    end

    function Aura.GetDurationBarOptions()
        return { direction = 1 }
    end

    ---@param maxApplications integer
    ---@return table
    function Aura.GetApplicationBarOptions(maxApplications)
        return { maxApplications = maxApplications }
    end

    function Aura.GetDurationTextOptions()
        return { textFormatter = "fake" }
    end

    function Aura.GetCalloutDurationTextOptions()
        return { textFormatter = "fake" }
    end

    local nextSoundId = 0

    function Aura.CanModifyAuraSounds()
        return true
    end

    function Aura.OnRestrictionChanged(_callback)
        return function() end
    end

    Aura.SOUND_TRIGGER_ADDED = "Added"
    Aura.SOUND_TRIGGER_REMOVED = "Removed"

    function Aura.AddAuraSound(_spellId, _sound, _unitToken, _trigger)
        nextSoundId = nextSoundId + 1
        return nextSoundId
    end

    function Aura.RemoveAuraSound(_auraSoundID)
        return true
    end

    function Aura.GetFlowLayoutVerticalAxis()
        return "Vertical"
    end

    function Aura.GetApplicationCountOptions()
        return { formatter = "fake" }
    end

    function Aura.GetCalloutApplicationCountOptions()
        return { formatter = "fake-x" }
    end

    return Aura
end
