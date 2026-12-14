return function()
    local Sound = {
        ---@type string[]
        played = {},
        ---@type { path: string, channel: string }[]
        calls = {},
        nextHandle = 0,
    }

    ---@param path string
    ---@param channel string|nil
    ---@return boolean|nil
    ---@return integer|nil
    function Sound.PlayFile(path, channel)
        if type(path) ~= "string" or path == "" then
            return nil, nil
        end
        local resolvedChannel = channel or "Master"
        Sound.nextHandle = Sound.nextHandle + 1
        Sound.played[#Sound.played + 1] = path
        Sound.calls[#Sound.calls + 1] = { path = path, channel = resolvedChannel }
        return true, Sound.nextHandle
    end

    return Sound
end
