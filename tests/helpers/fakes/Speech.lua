return function()
    local playbackListeners = {}
    local awaitingFinish = false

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
        awaitingFinish = false
        Speech.stops = Speech.stops + 1
    end

    ---@param callback fun()
    ---@return fun()
    function Speech.OnPlaybackFinished(callback)
        assert(type(callback) == "function", "Speech.OnPlaybackFinished requires a callback")
        playbackListeners[#playbackListeners + 1] = callback
        local removed = false
        return function()
            if removed then
                return
            end
            removed = true
            for index = 1, #playbackListeners do
                if playbackListeners[index] == callback then
                    table.remove(playbackListeners, index)
                    return
                end
            end
        end
    end

    ---Test helper: simulates VOICE_CHAT_TTS_PLAYBACK_FINISHED for the active utterance.
    function Speech.FinishPlayback()
        if not awaitingFinish then
            return
        end
        awaitingFinish = false
        for index = 1, #playbackListeners do
            playbackListeners[index]()
        end
    end

    ---@param text string
    ---@param rateOffset number|nil
    function Speech.Say(text, rateOffset)
        if not Speech.IsPlainText(text) then
            return
        end
        awaitingFinish = true
        Speech.spoken[#Speech.spoken + 1] = text
        Speech.calls[#Speech.calls + 1] = { text = text, rateOffset = rateOffset }
    end

    return Speech
end
