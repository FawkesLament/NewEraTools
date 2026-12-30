return function()
    local Instance = {
        DIFFICULTY_MYTHIC_KEYSTONE = 8,
        DIFFICULTY_MYTHIC_DUNGEON = 23,
        DIFFICULTY_NORMAL_RAID = 14,
        DIFFICULTY_HEROIC_RAID = 15,
        DIFFICULTY_MYTHIC_RAID = 16,
        DIFFICULTY_LFR_RAID = 17,
        info = {
            name = "",
            instanceType = "none",
            difficultyID = 0,
            instanceID = 0,
        },
        challengeModeActive = false,
        inInstance = false,
        currentRaidIds = {},
        currentDungeonIds = {},
        currentTierRaidEncounters = {},
        seasonalMythicIds = {},
        seasonalMythicNames = {},
        enteringWorldCallbacks = {},
        zoneChangedCallbacks = {},
        zoneChangedIndoorsCallbacks = {},
        zoneChangedNewAreaCallbacks = {},
        difficultyChangedCallbacks = {},
        challengeModeStartCallbacks = {},
        challengeModeCompletedCallbacks = {},
        challengeModeResetCallbacks = {},
        subZoneText = "",
    }

    function Instance.IsInInstance()
        return Instance.inInstance == true or Instance.info.instanceType ~= "none"
    end

    function Instance.GetInfo()
        return {
            name = Instance.info.name,
            instanceType = Instance.info.instanceType,
            difficultyID = Instance.info.difficultyID,
            instanceID = Instance.info.instanceID,
        }
    end

    function Instance.GetSubZoneText()
        return Instance.subZoneText or ""
    end

    function Instance.IsChallengeModeActive()
        return Instance.challengeModeActive == true
    end

    function Instance.IsCurrentExpansionRaid(instanceID)
        return Instance.currentRaidIds[instanceID] == true
    end

    function Instance.ListCurrentTierRaidEncounters()
        local copy = {}
        for index, entry in ipairs(Instance.currentTierRaidEncounters) do
            copy[index] = {
                encounterID = entry.encounterID,
                journalEncounterID = entry.journalEncounterID,
                name = entry.name,
                instanceID = entry.instanceID,
                instanceName = entry.instanceName,
                order = entry.order,
            }
        end
        return copy
    end

    function Instance.IsCurrentExpansionDungeon(instanceID)
        return Instance.currentDungeonIds[instanceID] == true
    end

    function Instance.IsSeasonalMythicDungeon(instanceID, instanceName)
        if Instance.seasonalMythicIds[instanceID] then
            return true
        end
        return type(instanceName) == "string" and Instance.seasonalMythicNames[instanceName] == true
    end

    function Instance.IsMythicDungeonDifficulty(difficultyID)
        return difficultyID == Instance.DIFFICULTY_MYTHIC_DUNGEON or difficultyID == Instance.DIFFICULTY_MYTHIC_KEYSTONE
    end

    function Instance.RefreshCaches() end

    local function SubscribeList(list, callback)
        table.insert(list, callback)
        local removed = false
        return function()
            if removed then
                return
            end
            removed = true
            for index, candidate in ipairs(list) do
                if candidate == callback then
                    table.remove(list, index)
                    return
                end
            end
        end
    end

    function Instance.OnEnteringWorld(callback)
        return SubscribeList(Instance.enteringWorldCallbacks, callback)
    end

    function Instance.OnZoneChanged(callback)
        return SubscribeList(Instance.zoneChangedCallbacks, callback)
    end

    function Instance.OnZoneChangedIndoors(callback)
        return SubscribeList(Instance.zoneChangedIndoorsCallbacks, callback)
    end

    function Instance.OnZoneChangedNewArea(callback)
        return SubscribeList(Instance.zoneChangedNewAreaCallbacks, callback)
    end

    function Instance.OnDifficultyChanged(callback)
        return SubscribeList(Instance.difficultyChangedCallbacks, callback)
    end

    function Instance.OnChallengeModeStart(callback)
        table.insert(Instance.challengeModeStartCallbacks, callback)
    end

    function Instance.OnChallengeModeCompleted(callback)
        table.insert(Instance.challengeModeCompletedCallbacks, callback)
    end

    function Instance.OnChallengeModeReset(callback)
        table.insert(Instance.challengeModeResetCallbacks, callback)
    end

    function Instance.FireEnteringWorld()
        for _, callback in ipairs(Instance.enteringWorldCallbacks) do
            callback()
        end
    end

    function Instance.FireZoneChanged()
        for _, callback in ipairs(Instance.zoneChangedCallbacks) do
            callback()
        end
    end

    function Instance.FireZoneChangedIndoors()
        for _, callback in ipairs(Instance.zoneChangedIndoorsCallbacks) do
            callback()
        end
    end

    function Instance.FireZoneChangedNewArea()
        for _, callback in ipairs(Instance.zoneChangedNewAreaCallbacks) do
            callback()
        end
    end

    function Instance.FireDifficultyChanged()
        for _, callback in ipairs(Instance.difficultyChangedCallbacks) do
            callback()
        end
    end

    function Instance.FireChallengeModeStart()
        Instance.challengeModeActive = true
        for _, callback in ipairs(Instance.challengeModeStartCallbacks) do
            callback()
        end
    end

    function Instance.FireChallengeModeCompleted()
        Instance.challengeModeActive = false
        for _, callback in ipairs(Instance.challengeModeCompletedCallbacks) do
            callback()
        end
    end

    function Instance.FireChallengeModeReset()
        Instance.challengeModeActive = false
        for _, callback in ipairs(Instance.challengeModeResetCallbacks) do
            callback()
        end
    end

    return Instance
end
