return function()
    local Speech = {
        ---@type string[]
        spoken = {},
        ---@type { text: string, rateOffset: number|nil }[]
        calls = {},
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
    ---@param rateOffset number|nil
    function Speech.Say(text, rateOffset)
        if not Speech.IsPlainText(text) then
            return
        end
        Speech.spoken[#Speech.spoken + 1] = text
        Speech.calls[#Speech.calls + 1] = { text = text, rateOffset = rateOffset }
    end

    return Speech
end
