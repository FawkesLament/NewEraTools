return function()
    local Player = {
        fullName = "Player-TestRealm",
        guid = "Player-1-00000001",
        classFile = "DRUID",
        specializationId = 105,
        role = "HEALER",
        classNames = {
            DRUID = "Druid",
            MAGE = "Mage",
            WARRIOR = "Warrior",
        },
        allClasses = {
            { classId = 1, classFile = "WARRIOR", name = "Warrior" },
            { classId = 8, classFile = "MAGE", name = "Mage" },
            { classId = 11, classFile = "DRUID", name = "Druid" },
        },
        classSpecializations = {
            WARRIOR = {
                { id = 71, name = "Arms", role = "DAMAGER" },
                { id = 72, name = "Fury", role = "DAMAGER" },
                { id = 73, name = "Protection", role = "TANK" },
            },
            MAGE = {
                { id = 62, name = "Arcane", role = "DAMAGER" },
                { id = 63, name = "Fire", role = "DAMAGER" },
                { id = 64, name = "Frost", role = "DAMAGER" },
            },
            DRUID = {
                { id = 102, name = "Balance", role = "DAMAGER" },
                { id = 103, name = "Feral", role = "DAMAGER" },
                { id = 104, name = "Guardian", role = "TANK" },
                { id = 105, name = "Restoration", role = "HEALER" },
            },
        },
        specializationNames = {
            [62] = "Arcane",
            [63] = "Fire",
            [64] = "Frost",
            [71] = "Arms",
            [72] = "Fury",
            [73] = "Protection",
        },
        specializations = {
            { id = 102, name = "Balance", role = "DAMAGER" },
            { id = 103, name = "Feral", role = "DAMAGER" },
            { id = 104, name = "Guardian", role = "TANK" },
            { id = 105, name = "Restoration", role = "HEALER" },
        },
        changeCallbacks = {},
        targetChangeCallbacks = {},
        questTurnedInCallbacks = {},
        achievementEarnedCallbacks = {},
        tradeCompletedCallbacks = {},
        stealthed = false,
        deadOrGhost = false,
        flying = false,
        onTaxi = false,
        castingOrChanneling = false,
        releaseCount = 0,
    }

    local ROLE_ORDER = { TANK = 1, HEALER = 2, DAMAGER = 3 }

    function Player.GetFullName()
        return Player.fullName
    end

    function Player.GetGUID()
        return Player.guid
    end

    function Player.GetClassFile()
        return Player.classFile
    end

    function Player.GetClassName(classFile)
        if type(classFile) ~= "string" or classFile == "" then
            return nil
        end
        return Player.classNames[classFile]
    end

    function Player.GetSpecializationName(specializationId)
        if type(specializationId) ~= "number" then
            return nil
        end
        for _, spec in ipairs(Player.specializations) do
            if spec.id == specializationId then
                return spec.name
            end
        end
        return Player.specializationNames[specializationId]
    end

    function Player.GetSpecializationId()
        return Player.specializationId
    end

    function Player.GetSpecializationIcon(specializationId)
        if type(specializationId) ~= "number" then
            return nil
        end
        for _, spec in ipairs(Player.specializations) do
            if spec.id == specializationId then
                return spec.icon
            end
        end
        return nil
    end

    function Player.GetClassFileForSpecialization(specializationId)
        if type(specializationId) ~= "number" then
            return nil
        end
        for classFile, specs in pairs(Player.classSpecializations) do
            for _, spec in ipairs(specs) do
                if spec.id == specializationId then
                    return classFile
                end
            end
        end
        return nil
    end

    function Player.GetRoleForSpecialization(specializationId)
        if type(specializationId) ~= "number" then
            return nil
        end
        for _, specs in pairs(Player.classSpecializations) do
            for _, spec in ipairs(specs) do
                if spec.id == specializationId then
                    return spec.role
                end
            end
        end
        return nil
    end

    function Player.ListAllClasses()
        local list = {}
        for index, info in ipairs(Player.allClasses) do
            list[index] = {
                classId = info.classId,
                classFile = info.classFile,
                name = info.name,
            }
        end
        return list
    end

    function Player.ListSpecializationsForClass(classFile)
        local list = {}
        local specs = type(classFile) == "string" and Player.classSpecializations[classFile] or nil
        if not specs then
            return list
        end
        for index, spec in ipairs(specs) do
            list[index] = {
                id = spec.id,
                name = spec.name,
                role = spec.role,
            }
        end
        return list
    end

    function Player.GetRole()
        return Player.role
    end

    function Player.ListSpecializations()
        local list = {}
        for index, spec in ipairs(Player.specializations) do
            list[index] = {
                id = spec.id,
                name = spec.name,
                role = spec.role,
            }
        end
        return list
    end

    function Player.ListRoles()
        local seen = {}
        local roles = {}
        for _, spec in ipairs(Player.specializations) do
            if not seen[spec.role] then
                seen[spec.role] = true
                roles[#roles + 1] = spec.role
            end
        end
        table.sort(roles, function(a, b)
            return (ROLE_ORDER[a] or 99) < (ROLE_ORDER[b] or 99)
        end)
        return roles
    end

    function Player.GetActivationContext()
        return {
            classFile = Player.classFile,
            specializationId = Player.specializationId,
            role = Player.role,
        }
    end

    function Player.ReleaseSpirit()
        Player.releaseCount = Player.releaseCount + 1
    end

    function Player.OnChanged(callback)
        table.insert(Player.changeCallbacks, callback)
    end

    function Player.IsStealthed()
        return Player.stealthed == true
    end

    function Player.IsDeadOrGhost()
        return Player.deadOrGhost == true
    end

    function Player.IsFlying()
        return Player.flying == true
    end

    function Player.IsOnTaxi()
        return Player.onTaxi == true
    end

    function Player.IsCastingOrChanneling()
        return Player.castingOrChanneling == true
    end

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

    local function FireList(list)
        local snapshot = {}
        for index = 1, #list do
            snapshot[index] = list[index]
        end
        for index = 1, #snapshot do
            snapshot[index]()
        end
    end

    function Player.OnTargetChanged(callback)
        return SubscribeList(Player.targetChangeCallbacks, callback)
    end

    function Player.OnQuestTurnedIn(callback)
        return SubscribeList(Player.questTurnedInCallbacks, callback)
    end

    function Player.OnAchievementEarned(callback)
        return SubscribeList(Player.achievementEarnedCallbacks, callback)
    end

    function Player.OnTradeCompleted(callback)
        return SubscribeList(Player.tradeCompletedCallbacks, callback)
    end

    ---Test helper: replace the fake player's class / spec / role context.
    ---Nil fields are left alone. Use ClearContextForTests to represent a missing specialization.
    ---@param context { classFile: string|nil, specializationId: integer|nil, role: string|nil, specializations: table|nil }
    function Player.SetContextForTests(context)
        if context.classFile ~= nil then
            Player.classFile = context.classFile
        end
        if context.specializationId ~= nil then
            Player.specializationId = context.specializationId
        end
        if context.role ~= nil then
            Player.role = context.role
        end
        if context.specializations ~= nil then
            Player.specializations = context.specializations
        end
    end

    local CLEARABLE = {
        classFile = true,
        specializationId = true,
        role = true,
    }

    ---Test helper: set context fields to nil. Production getters return nil when that context is unavailable.
    ---@param fields string[]
    function Player.ClearContextForTests(fields)
        assert(type(fields) == "table", "Bad context fields")
        for _, field in ipairs(fields) do
            assert(CLEARABLE[field] == true, "Cannot clear " .. tostring(field))
            Player[field] = nil
        end
    end

    function Player.FireChanged()
        for _, callback in ipairs(Player.changeCallbacks) do
            callback()
        end
    end

    function Player.FireTargetChanged()
        FireList(Player.targetChangeCallbacks)
    end

    function Player.FireQuestTurnedIn()
        FireList(Player.questTurnedInCallbacks)
    end

    function Player.FireAchievementEarned()
        FireList(Player.achievementEarnedCallbacks)
    end

    function Player.FireTradeCompleted()
        FireList(Player.tradeCompletedCallbacks)
    end

    return Player
end
