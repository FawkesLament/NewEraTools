---Schedules and cancels per-entry locale voice countdown audio cues for CalloutMessage.
local _, ns = ...
local Timer = ns.Api.Timer
local Internal = ns._CalloutMessageInternal

local EPSILON = 1e-6
local CUE_LEAD_OFFSET = 0.1

local COUNTDOWN_AUDIO_IDS = {
    [1] = "one",
    [2] = "two",
    [3] = "three",
    [4] = "four",
    [5] = "five",
}

---@class CalloutMessageVoiceCountdown
---@field Schedule fun(self: CalloutMessageVoiceCountdown, key: string, expiresAt: number, seconds: 3|4|5|nil, now: number)
---@field Cancel fun(self: CalloutMessageVoiceCountdown, key: string)
---@field CancelExcept fun(self: CalloutMessageVoiceCountdown, keepKey: string)
---@field CancelAll fun(self: CalloutMessageVoiceCountdown)

---@param seconds any
---@return boolean
local function IsValidCountdown(seconds)
    return seconds == 3 or seconds == 4 or seconds == 5
end

---@param seconds 3|4|5
---@return { at: number, path: string }[]|nil
local function ResolveCues(seconds)
    local assets = ns.Assets
    if not assets or type(assets.LocaleAudioPath) ~= "function" then
        return nil
    end
    local cues = {}
    for second = seconds, 1, -1 do
        local path = assets.LocaleAudioPath(COUNTDOWN_AUDIO_IDS[second])
        if path == nil then
            return nil
        end
        cues[#cues + 1] = { at = second + CUE_LEAD_OFFSET, path = path }
    end
    local goPath = assets.LocaleAudioPath("go")
    if goPath == nil then
        return nil
    end
    cues[#cues + 1] = { at = CUE_LEAD_OFFSET, path = goPath }
    return cues
end

---@param path string
local function PlayFile(path)
    local sound = ns.Api and ns.Api.Sound
    if sound and type(sound.PlayFile) == "function" then
        sound.PlayFile(path)
    end
end

---@return CalloutMessageVoiceCountdown
local function CreateVoiceCountdown()
    local nextToken = 0
    ---@type table<string, { expiresAt: number, seconds: 3|4|5, token: integer, timers: TimerHandle[] }>
    local activeByKey = {}

    local controller = {}

    ---@param key string
    function controller:Cancel(key)
        local slot = activeByKey[key]
        if not slot then
            return
        end
        activeByKey[key] = nil
        slot.token = 0
        for index = 1, #slot.timers do
            slot.timers[index]:Cancel()
        end
    end

    ---@param keepKey string
    function controller:CancelExcept(keepKey)
        local keys = {}
        for key in pairs(activeByKey) do
            if key ~= keepKey then
                keys[#keys + 1] = key
            end
        end
        for index = 1, #keys do
            self:Cancel(keys[index])
        end
    end

    function controller:CancelAll()
        local keys = {}
        for key in pairs(activeByKey) do
            keys[#keys + 1] = key
        end
        for index = 1, #keys do
            self:Cancel(keys[index])
        end
    end

    ---@param key string
    ---@param expiresAt number
    ---@param seconds 3|4|5|nil
    ---@param now number
    function controller:Schedule(key, expiresAt, seconds, now)
        if seconds == nil then
            self:Cancel(key)
            return
        end
        assert(IsValidCountdown(seconds), "CalloutMessage voiceCountdown must be 3, 4, or 5")

        local existing = activeByKey[key]
        if existing and existing.seconds == seconds and math.abs(existing.expiresAt - expiresAt) <= EPSILON then
            return
        end

        self:Cancel(key)

        local cues = ResolveCues(seconds)
        if not cues then
            return
        end

        nextToken = nextToken + 1
        local token = nextToken
        local slot = {
            expiresAt = expiresAt,
            seconds = seconds,
            token = token,
            timers = {},
        }
        activeByKey[key] = slot

        local remaining = expiresAt - now
        for index = 1, #cues do
            local cue = cues[index]
            if remaining >= cue.at - EPSILON then
                local delay = remaining - cue.at
                if delay <= EPSILON then
                    PlayFile(cue.path)
                else
                    slot.timers[#slot.timers + 1] = Timer.NewTimer(delay, function()
                        if activeByKey[key] ~= slot or slot.token ~= token then
                            return
                        end
                        PlayFile(cue.path)
                    end)
                end
            end
        end
    end

    return controller --[[@as CalloutMessageVoiceCountdown]]
end

Internal.IsValidVoiceCountdown = IsValidCountdown
Internal.CreateVoiceCountdown = CreateVoiceCountdown
