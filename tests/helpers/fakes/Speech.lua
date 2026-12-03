return function()
    local Speech = {
        ---@type string[]
        spoken = {},
        stops = 0,
        dialogSoundEnabled = true,
    }

    ---@return boolean
    function Speech.IsDialogSoundEnabled()
        return Speech.dialogSoundEnabled ~= false
    end

    function Speech.EnableDialogSound()
        Speech.dialogSoundEnabled = true
    end

    ---@param text any
    ---@return boolean
    function Speech.IsPlainText(text)
        if issecretvalue and issecretvalue(text) then
            return false
        end
        return type(text) == "string" and text ~= ""
    end

    function Speech.Stop()
        Speech.stops = Speech.stops + 1
    end

    ---@param text string
    function Speech.Say(text)
        if not Speech.IsPlainText(text) then
            return
        end
        Speech.spoken[#Speech.spoken + 1] = text
    end

    return Speech
end
