return function()
    local Group = {
        members = {},
        rosterComplete = nil,
        inRaid = false,
        inGroup = false,
        numMembers = 0,
        raidChatType = nil,
        isRaidLeader = false,
        isLeaderOrAssistant = false,
        raidLeaderFullName = nil,
        changeCallbacks = {},
        rosterCallbacks = {},
        readyChecks = 0,
        countdowns = {},
        cancels = 0,
    }

    function Group.IsInRaid()
        return Group.inRaid == true
    end

    function Group.IsInGroup()
        return Group.inGroup == true or Group.inRaid == true
    end

    function Group.GetNumMembers()
        if Group.numMembers > 0 then
            return Group.numMembers
        end
        if Group.inRaid then
            return #Group.members
        end
        if Group.inGroup then
            return Group.numMembers
        end
        return 0
    end

    function Group.GetRaidMembers()
        local copy = {}
        for index, member in ipairs(Group.members) do
            copy[index] = member
        end
        return copy
    end

    function Group.GetGroupMembers()
        if Group.inRaid then
            return Group.GetRaidMembers()
        end
        if not Group.inGroup then
            return {}
        end
        local copy = {}
        for index, member in ipairs(Group.members) do
            copy[index] = member
        end
        return copy
    end

    function Group.GetRaidChatType()
        return Group.raidChatType
    end

    function Group.HasCompleteRaidRoster()
        if Group.rosterComplete ~= nil then
            return Group.rosterComplete
        end
        return Group.raidChatType ~= nil and #Group.members > 0
    end

    function Group.IsPlayerRaidLeader()
        return Group.isRaidLeader
    end

    function Group.IsPlayerRaidLeaderOrAssistant()
        return Group.isRaidLeader or Group.isLeaderOrAssistant
    end

    function Group.GetRaidLeaderFullName()
        return Group.raidLeaderFullName
    end

    function Group.OnChanged(callback)
        table.insert(Group.changeCallbacks, callback)
    end

    function Group.FireChanged()
        for _, callback in ipairs(Group.changeCallbacks) do
            callback()
        end
    end

    function Group.OnRosterChanged(callback)
        table.insert(Group.rosterCallbacks, callback)
    end

    ---Simulates GROUP_ROSTER_UPDATE, which also reaches OnChanged listeners.
    function Group.FireRosterChanged()
        for _, callback in ipairs(Group.rosterCallbacks) do
            callback()
        end
        Group.FireChanged()
    end

    function Group.DoReadyCheck()
        Group.readyChecks = Group.readyChecks + 1
    end

    function Group.DoCountdown(seconds)
        table.insert(Group.countdowns, seconds)
        return true
    end

    function Group.CancelCountdown()
        Group.cancels = Group.cancels + 1
    end

    return Group
end
