local _, ns = ...
local Timer = ns.Api.Timer

local DEFAULT_DURATION = 10
local PRIORITY_TIE_WINDOW = 0.5

local CalloutManager = {}
ns.CalloutManager = CalloutManager

---@enum CalloutPriority
CalloutManager.PRIORITY = {
    LOW = -10,
    NORMAL = 0,
    HIGH = 10,
    CRITICAL = 20,
}

---@class CalloutManagerShowOptions
---@field source string  Caller id; ClearSource only affects this source.
---@field key string|nil  Stack identity. Defaults to source. Same key upserts; different keys stack.
---@field text any  Opaque message body.
---@field expiresAt number|nil  Absolute Timer.GetTime() when the message hides. Preferred over duration.
---@field duration number|nil  Seconds from now; used when expiresAt is omitted.
---@field appendTimer boolean|nil  When true, the HUD appends a countdown.
---@field wrap string|nil  Optional SetFormattedText pattern with one `%s` for the message body.
---@field speechRateOffset number|nil  Optional TTS rate delta added to the client setting.
---@field priority CalloutPriority|number|nil  HUD/TTS priority (defaults to CRITICAL with voiceCountdown, else NORMAL).
---@field voiceCountdown 3|4|5|nil  Optional voice countdown length in seconds (3, 4, or 5).
---@field muteSpeech boolean|nil  When true, skips TTS playback while still rendering on HUD.

---@class CalloutManagerMessage
---@field id integer
---@field order integer
---@field source string
---@field key string
---@field text any
---@field expiresAt number
---@field appendTimer boolean
---@field wrap string|nil
---@field speechRateOffset number|nil
---@field priority number
---@field voiceCountdown 3|4|5|nil
---@field muteSpeech boolean

---@class CalloutManagerOverlayOptions
---@field source string  Caller id; ClearSource only affects this source.
---@field key string|nil  Optional overlay identity; defaults to `source .. ":overlay"`.
---@field text any  Opaque message body.
---@field expiresAt number|nil  Absolute Timer.GetTime() when the overlay hides. Preferred over duration.
---@field duration number|nil  Seconds from now; used when expiresAt is omitted.
---@field appendTimer boolean|nil  When true, the HUD appends a countdown.
---@field wrap string|nil  Optional SetFormattedText pattern with one `%s` for the message body.
---@field speechRateOffset number|nil  Optional TTS rate delta added to the client setting.
---@field priority CalloutPriority|number|nil  TTS priority (defaults to NORMAL).
---@field muteSpeech boolean|nil  When true, skips TTS playback while still rendering on HUD.
---@field hideWhen any|nil  Optional plain or secret boolean; hides overlay (and shows regular rows) when true.

---@class CalloutManagerOverlay: CalloutManagerMessage
---@field hideWhen any|nil

---@class CalloutManagerHandle
---@field Dismiss fun(self: CalloutManagerHandle)

---@class CalloutChannelShowOptions
---@field key string|nil  Optional slot suffix (`source .. ":" .. key`); defaults to `source`.
---@field tag string|nil  Optional logical owner tag for `DismissTag`.
---@field text any  Opaque message body.
---@field expiresAt number|nil  Absolute Timer.GetTime() when the message hides. Preferred over duration.
---@field duration number|nil  Seconds from now; used when expiresAt is omitted.
---@field appendTimer boolean|nil  When true, the HUD appends a countdown.
---@field wrap string|nil  Optional SetFormattedText pattern with one `%s` for the message body.
---@field speechRateOffset number|nil  Optional TTS rate delta added to the client setting.
---@field priority CalloutPriority|number|nil  HUD/TTS priority (defaults to CRITICAL with voiceCountdown, else NORMAL).
---@field voiceCountdown 3|4|5|nil  Optional voice countdown length in seconds (3, 4, or 5).
---@field muteSpeech boolean|nil  When true, skips TTS playback while still rendering on HUD.

---@class CalloutChannelOverlayOptions
---@field key string|nil  Optional overlay suffix (`source .. ":" .. key`); defaults to `source .. ":overlay"`.
---@field text any  Opaque message body.
---@field expiresAt number|nil  Absolute Timer.GetTime() when the overlay hides. Preferred over duration.
---@field duration number|nil  Seconds from now; used when expiresAt is omitted.
---@field appendTimer boolean|nil  When true, the HUD appends a countdown.
---@field wrap string|nil  Optional SetFormattedText pattern with one `%s` for the message body.
---@field speechRateOffset number|nil  Optional TTS rate delta added to the client setting.
---@field priority CalloutPriority|number|nil  TTS priority (defaults to NORMAL).
---@field muteSpeech boolean|nil  When true, skips TTS playback while still rendering on HUD.
---@field hideWhen any|nil  Optional plain or secret boolean; hides overlay (and shows regular rows) when true.

---@class CalloutChannel
---@field Show fun(self: CalloutChannel, options: CalloutChannelShowOptions): CalloutManagerHandle
---@field ShowOverlay fun(self: CalloutChannel, options: CalloutChannelOverlayOptions): CalloutManagerHandle
---@field UpdateExpiresAt fun(self: CalloutChannel, key: string|nil, expiresAt: number): boolean
---@field Dismiss fun(self: CalloutChannel, key: string|nil)
---@field DismissOverlay fun(self: CalloutChannel)
---@field DismissKeys fun(self: CalloutChannel, keys: string[])
---@field DismissTag fun(self: CalloutChannel, tag: string)
---@field Clear fun(self: CalloutChannel)
---@field Bind fun(self: CalloutChannel, scope: ResourceScope)
---@field GetCurrent fun(self: CalloutChannel): CalloutManagerMessage|nil

local nextId = 0
local nextOrder = 0
local nextExpireToken = 0
---@type { id: integer, order: integer, expireToken: integer, source: string, key: string, text: any, expiresAt: number, appendTimer: boolean, wrap: string|nil, speechRateOffset: number|nil, priority: number, voiceCountdown: 3|4|5|nil, muteSpeech: boolean }[]
local entries = {}
---@type { id: integer, order: integer, expireToken: integer, source: string, key: string, text: any, expiresAt: number, appendTimer: boolean, wrap: string|nil, speechRateOffset: number|nil, priority: number, voiceCountdown: nil, muteSpeech: boolean, hideWhen: any|nil }|nil
local overlay = nil
local listeners = {}

local function Notify()
    for index = 1, #listeners do
        listeners[index]()
    end
end

---@param options CalloutManagerShowOptions
---@return string
local function EntryKey(options)
    local key = options.key
    if key == nil then
        return options.source
    end
    assert(type(key) == "string" and key ~= "", "CalloutManager.Show key must be a non-empty string")
    return key
end

---@param entry { id: integer, order: integer, source: string, key: string, text: any, expiresAt: number, appendTimer: boolean, wrap: string|nil, speechRateOffset: number|nil, priority: number, voiceCountdown: 3|4|5|nil, muteSpeech: boolean }
---@return CalloutManagerMessage
local function PublicCopy(entry)
    return {
        id = entry.id,
        order = entry.order,
        source = entry.source,
        key = entry.key,
        text = entry.text,
        expiresAt = entry.expiresAt,
        appendTimer = entry.appendTimer,
        wrap = entry.wrap,
        speechRateOffset = entry.speechRateOffset,
        priority = entry.priority,
        voiceCountdown = entry.voiceCountdown,
        muteSpeech = entry.muteSpeech == true,
    }
end

---@param entry { id: integer, order: integer, source: string, key: string, text: any, expiresAt: number, appendTimer: boolean, wrap: string|nil, speechRateOffset: number|nil, priority: number, muteSpeech: boolean, hideWhen: any|nil }
---@return CalloutManagerOverlay
local function PublicOverlayCopy(entry)
    return {
        id = entry.id,
        order = entry.order,
        source = entry.source,
        key = entry.key,
        text = entry.text,
        expiresAt = entry.expiresAt,
        appendTimer = entry.appendTimer,
        wrap = entry.wrap,
        speechRateOffset = entry.speechRateOffset,
        priority = entry.priority,
        voiceCountdown = nil,
        muteSpeech = entry.muteSpeech == true,
        hideWhen = entry.hideWhen,
    }
end

---@param expiresAt number
---@return integer
local function ExpiryBucket(expiresAt)
    return math.floor(expiresAt / PRIORITY_TIE_WINDOW + 0.5)
end

local function SortEntries()
    table.sort(entries, function(a, b)
        local bucketA = ExpiryBucket(a.expiresAt)
        local bucketB = ExpiryBucket(b.expiresAt)
        if bucketA ~= bucketB then
            return bucketA < bucketB
        end
        if a.priority ~= b.priority then
            return a.priority > b.priority
        end
        if a.expiresAt ~= b.expiresAt then
            return a.expiresAt < b.expiresAt
        end
        -- Same expiry and priority: the later Show wins so a stacked replacement can take the primary slot.
        return a.order > b.order
    end)
end

---@param key string
---@return integer|nil
---@return table|nil
local function FindByKey(key)
    for index = 1, #entries do
        local entry = entries[index]
        if entry.key == key then
            return index, entry
        end
    end
end

---@param id integer
---@return integer|nil
local function FindIndexById(id)
    for index = 1, #entries do
        if entries[index].id == id then
            return index
        end
    end
end

---@return table|nil
local function Primary()
    if #entries == 0 then
        return nil
    end
    SortEntries()
    return entries[1]
end

local function HideId(id)
    local index = FindIndexById(id)
    if not index then
        return
    end
    table.remove(entries, index)
    Notify()
end

---@param id integer
---@param token integer
local function HideIdIfToken(id, token)
    local index = FindIndexById(id)
    if not index or entries[index].expireToken ~= token then
        return
    end
    table.remove(entries, index)
    Notify()
end

---@param id integer
---@return CalloutManagerHandle
local function NewHandle(id)
    local handle = {}
    function handle:Dismiss()
        HideId(id)
    end
    return handle
end

---@param id integer
local function HideOverlayId(id)
    if not overlay or overlay.id ~= id then
        return
    end
    overlay = nil
    Notify()
end

---@param id integer
---@param token integer
local function HideOverlayIdIfToken(id, token)
    if not overlay or overlay.id ~= id or overlay.expireToken ~= token then
        return
    end
    overlay = nil
    Notify()
end

---@param id integer
---@return CalloutManagerHandle
local function NewOverlayHandle(id)
    local handle = {}
    function handle:Dismiss()
        HideOverlayId(id)
    end
    return handle
end

---Shows `options.text` until it expires or is dismissed. Same `key` (or `source`) upserts; other keys stack.
---Sooner expiry is primary; equal expiry prefers the later Show.
---@param options CalloutManagerShowOptions
---@return CalloutManagerHandle
function CalloutManager.Show(options)
    assert(type(options) == "table", "CalloutManager.Show requires options")
    assert(type(options.source) == "string" and options.source ~= "", "CalloutManager.Show requires source")
    assert(options.text ~= nil, "CalloutManager.Show requires text")
    if options.wrap ~= nil then
        assert(type(options.wrap) == "string", "CalloutManager.Show wrap must be a string")
    end
    if options.speechRateOffset ~= nil then
        assert(type(options.speechRateOffset) == "number", "CalloutManager.Show speechRateOffset must be a number")
    end
    if options.priority ~= nil then
        assert(type(options.priority) == "number", "CalloutManager.Show priority must be a number")
    end
    if options.voiceCountdown ~= nil then
        assert(
            options.voiceCountdown == 3 or options.voiceCountdown == 4 or options.voiceCountdown == 5,
            "CalloutManager.Show voiceCountdown must be 3, 4, or 5"
        )
    end

    local now = Timer.GetTime()
    local expiresAt = options.expiresAt
    if expiresAt == nil then
        local duration = options.duration or DEFAULT_DURATION
        assert(type(duration) == "number", "CalloutManager duration must be a number")
        expiresAt = now + duration
    else
        assert(type(expiresAt) == "number", "CalloutManager expiresAt must be a number")
    end

    local key = EntryKey(options)
    nextId = nextId + 1
    local id = nextId
    if expiresAt <= now then
        local index = FindByKey(key)
        if index then
            table.remove(entries, index)
            Notify()
        end
        return NewHandle(id)
    end

    local _, existing = FindByKey(key)
    local priority = options.priority
    if priority == nil then
        priority = options.voiceCountdown ~= nil and CalloutManager.PRIORITY.CRITICAL or CalloutManager.PRIORITY.NORMAL
    end
    nextExpireToken = nextExpireToken + 1
    local expireToken = nextExpireToken
    if existing then
        existing.id = id
        existing.expireToken = expireToken
        existing.source = options.source
        existing.text = options.text
        existing.expiresAt = expiresAt
        existing.appendTimer = options.appendTimer == true
        existing.wrap = options.wrap
        existing.speechRateOffset = options.speechRateOffset
        existing.priority = priority
        existing.voiceCountdown = options.voiceCountdown
        existing.muteSpeech = options.muteSpeech == true
    else
        nextOrder = nextOrder + 1
        entries[#entries + 1] = {
            id = id,
            order = nextOrder,
            expireToken = expireToken,
            source = options.source,
            key = key,
            text = options.text,
            expiresAt = expiresAt,
            appendTimer = options.appendTimer == true,
            wrap = options.wrap,
            speechRateOffset = options.speechRateOffset,
            priority = priority,
            voiceCountdown = options.voiceCountdown,
            muteSpeech = options.muteSpeech == true,
        }
    end
    Notify()
    Timer.After(expiresAt - now, function()
        HideIdIfToken(id, expireToken)
    end)
    return NewHandle(id)
end

---Shows a single-slot conditional overlay outside the regular callout queue.
---`options.hideWhen` may be a secret boolean and is passed through untouched to the HUD.
---@param options CalloutManagerOverlayOptions
---@return CalloutManagerHandle
function CalloutManager.ShowOverlay(options)
    assert(type(options) == "table", "CalloutManager.ShowOverlay requires options")
    assert(type(options.source) == "string" and options.source ~= "", "CalloutManager.ShowOverlay requires source")
    assert(options.text ~= nil, "CalloutManager.ShowOverlay requires text")
    if options.wrap ~= nil then
        assert(type(options.wrap) == "string", "CalloutManager.ShowOverlay wrap must be a string")
    end
    if options.speechRateOffset ~= nil then
        assert(
            type(options.speechRateOffset) == "number",
            "CalloutManager.ShowOverlay speechRateOffset must be a number"
        )
    end
    if options.priority ~= nil then
        assert(type(options.priority) == "number", "CalloutManager.ShowOverlay priority must be a number")
    end

    local now = Timer.GetTime()
    local expiresAt = options.expiresAt
    if expiresAt == nil then
        local duration = options.duration or DEFAULT_DURATION
        assert(type(duration) == "number", "CalloutManager overlay duration must be a number")
        expiresAt = now + duration
    else
        assert(type(expiresAt) == "number", "CalloutManager overlay expiresAt must be a number")
    end

    local key = options.key
    if key == nil then
        key = options.source .. ":overlay"
    else
        assert(type(key) == "string" and key ~= "", "CalloutManager.ShowOverlay key must be a non-empty string")
    end

    nextId = nextId + 1
    local id = nextId
    if expiresAt <= now then
        if overlay ~= nil then
            overlay = nil
            Notify()
        end
        return NewOverlayHandle(id)
    end

    nextOrder = nextOrder + 1
    nextExpireToken = nextExpireToken + 1
    local expireToken = nextExpireToken
    overlay = {
        id = id,
        order = nextOrder,
        expireToken = expireToken,
        source = options.source,
        key = key,
        text = options.text,
        expiresAt = expiresAt,
        appendTimer = options.appendTimer == true,
        wrap = options.wrap,
        speechRateOffset = options.speechRateOffset,
        priority = options.priority ~= nil and options.priority or CalloutManager.PRIORITY.NORMAL,
        voiceCountdown = nil,
        muteSpeech = options.muteSpeech == true,
        hideWhen = options.hideWhen,
    }
    Notify()
    Timer.After(expiresAt - now, function()
        HideOverlayIdIfToken(id, expireToken)
    end)
    return NewOverlayHandle(id)
end

---Dismisses the active overlay, optionally scoped to `source`.
---@param source string|nil
function CalloutManager.DismissOverlay(source)
    if not overlay then
        return
    end
    if source ~= nil and overlay.source ~= source then
        return
    end
    overlay = nil
    Notify()
end

---The active conditional overlay, or nil when none is active.
---@return CalloutManagerOverlay|nil
function CalloutManager.GetOverlay()
    if not overlay then
        return nil
    end
    return PublicOverlayCopy(overlay)
end

---Updates `expiresAt` on an active entry in place without changing its `id` (so TTS does not replay).
---Returns true if an active entry with `key` was updated or expired, false if no such entry exists.
---@param key string
---@param expiresAt number
---@return boolean
function CalloutManager.UpdateExpiresAt(key, expiresAt)
    assert(type(key) == "string" and key ~= "", "CalloutManager.UpdateExpiresAt requires key")
    assert(type(expiresAt) == "number", "CalloutManager.UpdateExpiresAt requires expiresAt")
    local index, existing = FindByKey(key)
    if not existing then
        return false
    end
    local now = Timer.GetTime()
    if expiresAt <= now then
        table.remove(entries, index)
        Notify()
        return true
    end
    nextExpireToken = nextExpireToken + 1
    local expireToken = nextExpireToken
    existing.expiresAt = expiresAt
    existing.expireToken = expireToken
    local id = existing.id
    Notify()
    Timer.After(expiresAt - now, function()
        HideIdIfToken(id, expireToken)
    end)
    return true
end

---Hides messages that belong to `source`. Other sources are left alone.
---@param source string
function CalloutManager.ClearSource(source)
    assert(type(source) == "string" and source ~= "", "CalloutManager.ClearSource requires source")
    local write = 1
    local removed = false
    for index = 1, #entries do
        local entry = entries[index]
        if entry.source == source then
            removed = true
        else
            entries[write] = entry
            write = write + 1
        end
    end
    for index = write, #entries do
        entries[index] = nil
    end
    if overlay and overlay.source == source then
        overlay = nil
        removed = true
    end
    if removed then
        Notify()
    end
end

---The soonest-expiring message, or nil when nothing is shown.
---@return CalloutManagerMessage|nil
function CalloutManager.GetCurrent()
    local entry = Primary()
    if not entry then
        return nil
    end
    return PublicCopy(entry)
end

---Active messages, soonest expiry first.
---@return CalloutManagerMessage[]
function CalloutManager.GetActive()
    SortEntries()
    local active = {}
    for index = 1, #entries do
        active[index] = PublicCopy(entries[index])
    end
    return active
end

---The current message body, or nil when nothing is shown.
---@return any|nil
function CalloutManager.GetDisplayed()
    local entry = Primary()
    return entry and entry.text or nil
end

---Absolute Timer.GetTime() when the current message hides, or nil when nothing is shown.
---@return number|nil
function CalloutManager.GetExpiresAt()
    local entry = Primary()
    return entry and entry.expiresAt or nil
end

---Whether the HUD should append a countdown to the current message.
---@return boolean
function CalloutManager.GetAppendTimer()
    local entry = Primary()
    return entry ~= nil and entry.appendTimer == true
end

---Subscribes to show, replace, dismiss, and expire. Returns an unsubscribe function.
---@param callback fun()
---@return fun()
function CalloutManager.OnChanged(callback)
    assert(type(callback) == "function", "CalloutManager.OnChanged requires a callback")
    table.insert(listeners, callback)
    local removed = false
    return function()
        if removed then
            return
        end
        removed = true
        for index, candidate in ipairs(listeners) do
            if candidate == callback then
                table.remove(listeners, index)
                return
            end
        end
    end
end

---Creates a read-only channel handle scoped to a single callout `source`.
---@param source string
---@return CalloutChannel
function CalloutManager.NewChannel(source)
    assert(type(source) == "string" and source ~= "", "CalloutManager.NewChannel requires source")

    ---@type table<string, { handle: CalloutManagerHandle, tag: string|nil }>
    local slots = {}
    ---@type CalloutManagerHandle|nil
    local overlayHandle = nil

    ---@param key string|nil
    ---@return string
    local function FullKey(key)
        if key == nil then
            return source
        end
        assert(type(key) == "string" and key ~= "", "CalloutChannel key must be a non-empty string")
        return source .. ":" .. key
    end

    local methods = {}

    ---@param options CalloutChannelShowOptions
    ---@return CalloutManagerHandle
    function methods:Show(options)
        assert(type(options) == "table", "CalloutChannel:Show requires options")
        if options.tag ~= nil then
            assert(
                type(options.tag) == "string" and options.tag ~= "",
                "CalloutChannel:Show tag must be a non-empty string"
            )
        end
        local fullKey = FullKey(options.key)
        local handle = CalloutManager.Show({
            source = source,
            key = fullKey,
            text = options.text,
            expiresAt = options.expiresAt,
            duration = options.duration,
            appendTimer = options.appendTimer,
            wrap = options.wrap,
            speechRateOffset = options.speechRateOffset,
            priority = options.priority,
            voiceCountdown = options.voiceCountdown,
            muteSpeech = options.muteSpeech,
        })
        slots[fullKey] = {
            handle = handle,
            tag = options.tag,
        }
        return handle
    end

    ---@param options CalloutChannelOverlayOptions
    ---@return CalloutManagerHandle
    function methods:ShowOverlay(options)
        assert(type(options) == "table", "CalloutChannel:ShowOverlay requires options")
        local fullKey = FullKey(options.key or "overlay")
        local handle = CalloutManager.ShowOverlay({
            source = source,
            key = fullKey,
            text = options.text,
            expiresAt = options.expiresAt,
            duration = options.duration,
            appendTimer = options.appendTimer,
            wrap = options.wrap,
            speechRateOffset = options.speechRateOffset,
            priority = options.priority,
            muteSpeech = options.muteSpeech,
            hideWhen = options.hideWhen,
        })
        overlayHandle = handle
        return handle
    end

    function methods:DismissOverlay()
        local handle = overlayHandle
        overlayHandle = nil
        if handle then
            handle:Dismiss()
        else
            CalloutManager.DismissOverlay(source)
        end
    end

    ---@param key string|nil
    ---@param expiresAt number
    ---@return boolean
    function methods:UpdateExpiresAt(key, expiresAt)
        return CalloutManager.UpdateExpiresAt(FullKey(key), expiresAt)
    end

    ---@param key string|nil
    function methods:Dismiss(key)
        local fullKey = FullKey(key)
        local slot = slots[fullKey]
        slots[fullKey] = nil
        if slot then
            slot.handle:Dismiss()
        end
    end

    ---@param keys string[]
    function methods:DismissKeys(keys)
        assert(type(keys) == "table", "CalloutChannel:DismissKeys requires a keys table")
        for index = 1, #keys do
            self:Dismiss(keys[index])
        end
    end

    ---@param tag string
    function methods:DismissTag(tag)
        assert(type(tag) == "string" and tag ~= "", "CalloutChannel:DismissTag requires a non-empty tag")
        local toDismiss = {}
        for fullKey, slot in pairs(slots) do
            if slot.tag == tag then
                slots[fullKey] = nil
                toDismiss[#toDismiss + 1] = slot.handle
            end
        end
        for index = 1, #toDismiss do
            toDismiss[index]:Dismiss()
        end
    end

    function methods:Clear()
        slots = {}
        overlayHandle = nil
        CalloutManager.ClearSource(source)
    end

    ---@param scope ResourceScope
    function methods:Bind(scope)
        assert(type(scope) == "table" and type(scope.Add) == "function", "CalloutChannel:Bind requires a ResourceScope")
        scope:Add(function()
            self:Clear()
        end)
    end

    ---@return CalloutManagerMessage|nil
    function methods:GetCurrent()
        local active = CalloutManager.GetActive()
        for index = 1, #active do
            local entry = active[index]
            if entry.source == source then
                return entry
            end
        end
        return nil
    end

    return setmetatable({}, {
        __index = methods,
        __newindex = function()
            error("CalloutChannel handle is read-only", 2)
        end,
    })
end
