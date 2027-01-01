---Arbitrates single-channel callout TTS playback by priority, expiry urgency, and playback completion.
local _, ns = ...

local CalloutSpeechScheduler = {}
CalloutSpeechScheduler.__index = CalloutSpeechScheduler
ns.CalloutSpeechScheduler = CalloutSpeechScheduler

CalloutSpeechScheduler.PREEMPT_REMAINING_THRESHOLD = 8
CalloutSpeechScheduler.MIN_REMAINING = 0

local EPSILON = 1e-6
local FALLBACK_TIMEOUT_MIN = 5
local FALLBACK_TIMEOUT_MAX = 15
local FALLBACK_TIMEOUT_BASE = 3
local FALLBACK_TIMEOUT_PER_BYTE = 0.12
local FALLBACK_TIMEOUT_SECRET = 8

---@class CalloutSpeechSchedulerOptions
---@field isEnabled (fun(): boolean)|nil  Gate checked before speaking; defaults to always enabled.
---@field preemptRemainingThreshold number|nil  Seconds remaining below which a higher-priority callout preempts; defaults to 8.
---@field minRemaining number|nil  Minimum remaining seconds required to start speaking; defaults to 0.
---@field fallbackTimeout (fun(payload: any, isSecret: boolean): number)|nil  Safety timeout if playback-finished never fires.
---@field calloutManager table|nil
---@field speech table|nil
---@field timer table|nil
---@field secrets table|nil

---@class CalloutSpeechSpeaking
---@field id integer
---@field key string
---@field priority number
---@field expiresAt number

---@class CalloutSpeechCandidate
---@field entry CalloutManagerMessage
---@field payload any
---@field isSecret boolean

---@param payload any
---@param isSecret boolean
---@return number
local function DefaultFallbackTimeout(payload, isSecret)
    if isSecret or type(payload) ~= "string" then
        return FALLBACK_TIMEOUT_SECRET
    end
    local estimated = FALLBACK_TIMEOUT_BASE + #payload * FALLBACK_TIMEOUT_PER_BYTE
    return math.max(FALLBACK_TIMEOUT_MIN, math.min(FALLBACK_TIMEOUT_MAX, estimated))
end

---@param a CalloutSpeechCandidate
---@param b CalloutSpeechCandidate
---@return boolean
local function CompareCandidates(a, b)
    local priorityA = a.entry.priority or 0
    local priorityB = b.entry.priority or 0
    if priorityA ~= priorityB then
        return priorityA > priorityB
    end
    if a.entry.expiresAt ~= b.entry.expiresAt then
        return a.entry.expiresAt < b.entry.expiresAt
    end
    return (a.entry.order or 0) > (b.entry.order or 0)
end

---@param options CalloutSpeechSchedulerOptions|nil
---@return CalloutSpeechScheduler
function CalloutSpeechScheduler.New(options)
    options = options or {}
    if options.isEnabled ~= nil then
        assert(type(options.isEnabled) == "function", "CalloutSpeechScheduler isEnabled must be a function")
    end
    if options.preemptRemainingThreshold ~= nil then
        assert(
            type(options.preemptRemainingThreshold) == "number" and options.preemptRemainingThreshold >= 0,
            "CalloutSpeechScheduler preemptRemainingThreshold must be a non-negative number"
        )
    end
    if options.minRemaining ~= nil then
        assert(
            type(options.minRemaining) == "number" and options.minRemaining >= 0,
            "CalloutSpeechScheduler minRemaining must be a non-negative number"
        )
    end
    if options.fallbackTimeout ~= nil then
        assert(type(options.fallbackTimeout) == "function", "CalloutSpeechScheduler fallbackTimeout must be a function")
    end

    local self = setmetatable({
        calloutManager = options.calloutManager or ns.CalloutManager,
        speech = options.speech or ns.Api.Speech,
        timer = options.timer or ns.Api.Timer,
        secrets = options.secrets or (ns.Api and ns.Api.Secrets),
        isEnabledFn = options.isEnabled,
        preemptRemainingThreshold = options.preemptRemainingThreshold
            or CalloutSpeechScheduler.PREEMPT_REMAINING_THRESHOLD,
        minRemaining = options.minRemaining or CalloutSpeechScheduler.MIN_REMAINING,
        fallbackTimeoutFn = options.fallbackTimeout or DefaultFallbackTimeout,
        started = false,
        unsubChanged = nil,
        unsubPlayback = nil,
        ---@type CalloutSpeechSpeaking|nil
        speaking = nil,
        ---@type table<string, integer>
        spoken = {},
        preemptTimer = nil,
        preemptToken = 0,
        fallbackTimer = nil,
        fallbackToken = 0,
    }, CalloutSpeechScheduler)
    return self
end

---@return boolean
function CalloutSpeechScheduler:IsEnabled()
    if self.isEnabledFn then
        return self.isEnabledFn() == true
    end
    return true
end

---@param value any
---@return boolean
function CalloutSpeechScheduler:IsSecret(value)
    return self.secrets ~= nil and type(self.secrets.IsSecret) == "function" and self.secrets.IsSecret(value) == true
end

---Returns speakable payload and whether it is a secret value. Never compares or formats secrets.
---@param entry CalloutManagerMessage|nil
---@return any|nil
---@return boolean
function CalloutSpeechScheduler:ResolvePayload(entry)
    if not entry or entry.text == nil then
        return nil, false
    end
    if self:IsSecret(entry.text) then
        if self.speech.SupportsSecret == true then
            return entry.text, true
        end
        return nil, true
    end
    if not self.speech.IsPlainText(entry.text) then
        return nil, false
    end
    local text = entry.text
    if entry.wrap then
        text = entry.wrap:format(text)
    end
    if not self.speech.IsPlainText(text) then
        return nil, false
    end
    return text, false
end

---@param entry CalloutManagerMessage
---@return boolean
function CalloutSpeechScheduler:IsAlreadySpoken(entry)
    return self.spoken[entry.key] == entry.id
end

function CalloutSpeechScheduler:CancelPreemptTimer()
    self.preemptToken = self.preemptToken + 1
    if self.preemptTimer then
        self.preemptTimer:Cancel()
        self.preemptTimer = nil
    end
end

function CalloutSpeechScheduler:CancelFallbackTimer()
    self.fallbackToken = self.fallbackToken + 1
    if self.fallbackTimer then
        self.fallbackTimer:Cancel()
        self.fallbackTimer = nil
    end
end

---@param delay number
function CalloutSpeechScheduler:ArmPreemptTimer(delay)
    self:CancelPreemptTimer()
    if delay <= 0 then
        return
    end
    local token = self.preemptToken
    self.preemptTimer = self.timer.NewTimer(delay, function()
        if token ~= self.preemptToken then
            return
        end
        self.preemptTimer = nil
        self:Sync()
    end)
end

---@param payload any
---@param isSecret boolean
function CalloutSpeechScheduler:ArmFallbackTimer(payload, isSecret)
    self:CancelFallbackTimer()
    local timeout = self.fallbackTimeoutFn(payload, isSecret)
    if type(timeout) ~= "number" or timeout <= 0 then
        return
    end
    local token = self.fallbackToken
    self.fallbackTimer = self.timer.NewTimer(timeout, function()
        if token ~= self.fallbackToken then
            return
        end
        self.fallbackTimer = nil
        self:OnPlaybackFinished()
    end)
end

---@param stopSpeech boolean
function CalloutSpeechScheduler:ClearSpeaking(stopSpeech)
    self:CancelPreemptTimer()
    self:CancelFallbackTimer()
    local wasSpeaking = self.speaking ~= nil
    self.speaking = nil
    if stopSpeech and wasSpeaking then
        self.speech.Stop()
    end
end

---@param candidate CalloutSpeechCandidate
function CalloutSpeechScheduler:BeginSpeaking(candidate)
    local entry = candidate.entry
    self:CancelPreemptTimer()
    self.speaking = {
        id = entry.id,
        key = entry.key,
        priority = entry.priority or 0,
        expiresAt = entry.expiresAt,
    }
    self.spoken[entry.key] = entry.id
    self:ArmFallbackTimer(candidate.payload, candidate.isSecret)
    self.speech.Say(candidate.payload, entry.speechRateOffset)
end

---@param active CalloutManagerMessage[]
---@param now number
---@return CalloutSpeechCandidate|nil
function CalloutSpeechScheduler:SelectTopCandidate(active, now)
    ---@type CalloutSpeechCandidate[]
    local candidates = {}
    for index = 1, #active do
        local entry = active[index]
        local remaining = entry.expiresAt - now
        if entry.muteSpeech ~= true and remaining > self.minRemaining + EPSILON and not self:IsAlreadySpoken(entry) then
            local payload, isSecret = self:ResolvePayload(entry)
            if payload ~= nil then
                candidates[#candidates + 1] = {
                    entry = entry,
                    payload = payload,
                    isSecret = isSecret,
                }
            end
        end
    end
    if #candidates == 0 then
        return nil
    end
    table.sort(candidates, CompareCandidates)
    return candidates[1]
end

---@param activeByKey table<string, CalloutManagerMessage>
function CalloutSpeechScheduler:PruneSpoken(activeByKey)
    for key in pairs(self.spoken) do
        if activeByKey[key] == nil then
            self.spoken[key] = nil
        end
    end
end

---@param entry CalloutManagerMessage|nil
---@param now number
---@return boolean
function CalloutSpeechScheduler:IsSpeakingEntryStillValid(entry, now)
    local speaking = self.speaking
    if not speaking or not entry or entry.expiresAt <= now + EPSILON then
        return false
    end
    if entry.id ~= speaking.id then
        return false
    end
    speaking.priority = entry.priority or 0
    speaking.expiresAt = entry.expiresAt
    return true
end

---Reconciles active callouts against the single-slot TTS channel.
function CalloutSpeechScheduler:Sync()
    if not self:IsEnabled() then
        self.spoken = {}
        self:ClearSpeaking(true)
        return
    end

    local active = self.calloutManager.GetActive()
    if type(self.calloutManager.GetOverlay) == "function" then
        local activeOverlay = self.calloutManager.GetOverlay()
        if activeOverlay ~= nil then
            local merged = {}
            for index = 1, #active do
                merged[index] = active[index]
            end
            merged[#merged + 1] = activeOverlay
            active = merged
        end
    end
    local now = self.timer.GetTime()

    ---@type table<string, CalloutManagerMessage>
    local activeByKey = {}
    for index = 1, #active do
        local entry = active[index]
        activeByKey[entry.key] = entry
    end
    self:PruneSpoken(activeByKey)

    if #active == 0 then
        self:ClearSpeaking(true)
        return
    end

    if self.speaking ~= nil then
        local currentEntry = activeByKey[self.speaking.key]
        if not self:IsSpeakingEntryStillValid(currentEntry, now) then
            self:ClearSpeaking(true)
        end
    end

    local top = self:SelectTopCandidate(active, now)
    if self.speaking == nil then
        self:CancelPreemptTimer()
        if top then
            self:BeginSpeaking(top)
        end
        return
    end

    self:CancelPreemptTimer()
    if top and (top.entry.priority or 0) > self.speaking.priority then
        local remaining = top.entry.expiresAt - now
        if remaining <= self.preemptRemainingThreshold + EPSILON then
            self:ClearSpeaking(true)
            self:BeginSpeaking(top)
        else
            self:ArmPreemptTimer(remaining - self.preemptRemainingThreshold)
        end
    end
end

---Advances the queue when the active utterance finishes or fails.
function CalloutSpeechScheduler:OnPlaybackFinished()
    if not self.speaking then
        return
    end
    self:ClearSpeaking(false)
    self:Sync()
end

---Returns a shallow copy of the currently speaking state, or nil when idle.
---@return CalloutSpeechSpeaking|nil
function CalloutSpeechScheduler:GetSpeaking()
    if not self.speaking then
        return nil
    end
    return {
        id = self.speaking.id,
        key = self.speaking.key,
        priority = self.speaking.priority,
        expiresAt = self.speaking.expiresAt,
    }
end

---Subscribes to CalloutManager and Speech playback events. Idempotent.
function CalloutSpeechScheduler:Start()
    if self.started then
        return
    end
    self.started = true
    self.unsubChanged = self.calloutManager.OnChanged(function()
        self:Sync()
    end)
    if type(self.speech.OnPlaybackFinished) == "function" then
        self.unsubPlayback = self.speech.OnPlaybackFinished(function()
            self:OnPlaybackFinished()
        end)
    end
    self:Sync()
end

---Unsubscribes and resets active playback state.
function CalloutSpeechScheduler:Stop()
    if not self.started then
        return
    end
    self.started = false
    if self.unsubChanged then
        self.unsubChanged()
        self.unsubChanged = nil
    end
    if self.unsubPlayback then
        self.unsubPlayback()
        self.unsubPlayback = nil
    end
    self.spoken = {}
    self:ClearSpeaking(true)
end
