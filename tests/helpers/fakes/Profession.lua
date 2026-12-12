-- Fake Profession API adapter for out-of-game unit tests.
return function()
    local Profession = {
        COOKING = 5,
        BLACKSMITHING = 2,
        currentProfession = nil,
        tradeSkillShowCallbacks = {},
    }

    function Profession.GetCurrentBaseProfession()
        return Profession.currentProfession
    end

    function Profession.OnTradeSkillShow(callback)
        table.insert(Profession.tradeSkillShowCallbacks, callback)
        local removed = false
        return function()
            if removed then
                return
            end
            removed = true
            for index, candidate in ipairs(Profession.tradeSkillShowCallbacks) do
                if candidate == callback then
                    table.remove(Profession.tradeSkillShowCallbacks, index)
                    return
                end
            end
        end
    end

    function Profession.FireTradeSkillShow(profession)
        if profession ~= nil then
            Profession.currentProfession = profession
        end
        local snapshot = {}
        for index = 1, #Profession.tradeSkillShowCallbacks do
            snapshot[index] = Profession.tradeSkillShowCallbacks[index]
        end
        for index = 1, #snapshot do
            snapshot[index]()
        end
    end

    return Profession
end
