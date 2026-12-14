---Thin adapter for playing bundled addon audio files via PlaySoundFile.
local _, ns = ...

local Sound = {}
ns.Api.Sound = Sound

local DEFAULT_CHANNEL = "Master"

---Plays an audio file on `channel` (defaults to `"Master"`). Returns willPlay and handle, or nil when unavailable.
---@param path string
---@param channel string|nil
---@return boolean|nil
---@return integer|nil
function Sound.PlayFile(path, channel)
    if type(path) ~= "string" or path == "" then
        return nil, nil
    end
    if type(PlaySoundFile) ~= "function" then
        return nil, nil
    end
    return PlaySoundFile(path, channel or DEFAULT_CHANNEL)
end
