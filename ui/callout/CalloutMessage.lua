---Public CalloutMessage HUD widget and layout-editor binding with queued rows and declarative aura track.
local _, ns = ...
local Theme = ns.Theme
local Timer = ns.Api.Timer
local CalloutMessage = ns.CalloutMessage
local Internal = ns._CalloutMessageInternal

local DEFAULT_DURATION = Internal.DEFAULT_DURATION
local DEFAULT_WIDTH = Internal.DEFAULT_WIDTH
local DEFAULT_HEIGHT = Internal.DEFAULT_HEIGHT
local MESSAGE_ONLY = Internal.MESSAGE_ONLY
local MAX_VISIBLE_SLOTS = Internal.MAX_VISIBLE_SLOTS
local PRIORITY_TIE_WINDOW = Internal.PRIORITY_TIE_WINDOW
local DEFAULT_PRIORITY = Internal.DEFAULT_PRIORITY
local VOICE_COUNTDOWN_DEFAULT_PRIORITY = Internal.VOICE_COUNTDOWN_DEFAULT_PRIORITY
local SLOT_SPACING = Internal.SLOT_SPACING
local DEFAULT_ENTRY_KEY = Internal.DEFAULT_ENTRY_KEY
local PREVIEW_ENTRY_KEY = Internal.PREVIEW_ENTRY_KEY
local ResolveAppearance = Internal.ResolveAppearance
local CreateRow = Internal.CreateRow
local CreateAuraTrack = Internal.CreateAuraTrack
local CreateVoiceCountdown = Internal.CreateVoiceCountdown
local IsValidVoiceCountdown = Internal.IsValidVoiceCountdown
local instances = Internal.instances

---@class CalloutMessageOptions
---@field name string|nil  Global frame name; must start with the addon name.
---@field parent Frame|nil  Defaults to UIParent.
---@field width number|nil
---@field height number|nil
---@field font string|nil  Defaults to Theme.Fonts.CALLOUT.
---@field wrap string|nil  Optional SetFormattedText pattern with one `%s` for the message body (e.g. "Go %s drop ball").

---@class CalloutMessageShowOptions
---@field key string|nil  Stable identity for stacking; omitting replaces the whole queue (legacy).
---@field expiresAt number|nil  Absolute Timer.GetTime() when the message hides. Preferred over duration.
---@field duration number|nil  Seconds from now; used when expiresAt is omitted.
---@field appendTimer boolean|nil  When true, shows a separate countdown and progress bar.
---@field priority number|nil  HUD priority (defaults to 20 with voiceCountdown, else 0).
---@field voiceCountdown 3|4|5|nil  Optional voice countdown length in seconds (3, 4, or 5); skips if locale audio is missing.

---@class CalloutMessageOverlayOptions
---@field key string|nil  Optional overlay identity.
---@field expiresAt number|nil  Absolute Timer.GetTime() when the overlay hides. Preferred over duration.
---@field duration number|nil  Seconds from now; used when expiresAt is omitted.
---@field appendTimer boolean|nil  When true, shows a separate countdown and progress bar.
---@field hideWhen any|nil  Optional plain or secret boolean; hides overlay (and shows regular rows) when true.

---@class CalloutMessage: Frame
---@field SetMessage fun(self: CalloutMessage, message: any, options: CalloutMessageShowOptions|nil)
---@field SetConditionalOverlay fun(self: CalloutMessage, message: any, options: CalloutMessageOverlayOptions|nil)
---@field ClearConditionalOverlay fun(self: CalloutMessage)
---@field ClearRegular fun(self: CalloutMessage)
---@field ShowPreview fun(self: CalloutMessage, message: any, remainingSeconds: integer, appendTimer: boolean|nil)
---@field ShowSampledPreview fun(self: CalloutMessage, sampler: fun(): (any, number)|nil)
---@field Clear fun(self: CalloutMessage, key: string|nil)
---@field ApplyAppearance fun(self: CalloutMessage): boolean|nil  Re-applies the current shared appearance. True when scale changed.
---@field RegisterAuraSlot fun(self: CalloutMessage, slot: CalloutMessageAuraSlot)
---@field UnregisterAuraSlot fun(self: CalloutMessage, key: string)
---@field SetAuraSlots fun(self: CalloutMessage, slots: CalloutMessageAuraSlot[]|nil)
---@field SetAuraSlotVisible fun(self: CalloutMessage, key: string, visible: boolean)

---@class CalloutMessageBindEntry
---@field key string
---@field text any
---@field expiresAt number
---@field appendTimer boolean|nil
---@field priority number|nil
---@field voiceCountdown 3|4|5|nil

---@class CalloutMessageOverlayEntry
---@field key string|nil
---@field text any
---@field expiresAt number
---@field appendTimer boolean|nil
---@field hideWhen any|nil

---@class CalloutMessageBindOptions
---@field layoutId string
---@field label string
---@field name string
---@field isEnabled fun(): boolean
---@field getText fun(): any|nil
---@field getExpiresAt fun(): number|nil
---@field getEntries (fun(): CalloutMessageBindEntry[])|nil  When set, paints a keyed stack instead of a single message.
---@field getOverlay (fun(): CalloutMessageOverlayEntry|nil)|nil  When set, paints an independent single-slot conditional overlay.
---@field getPosition fun(): CalloutAnchor
---@field setPosition fun(position: CalloutAnchor)
---@field getDefaultPosition fun(): CalloutAnchor
---@field previewText any|fun(): any
---@field previewDuration number|fun(): number|nil|nil
---@field previewTick (fun(): (any, number)|nil)|nil  When set, Edit Mode samples this instead of a looping static preview.
---@field hasPreviewTick (fun(): boolean)|nil
---@field getAppendTimer fun(): boolean|nil
---@field getPriority (fun(): number|nil)|nil
---@field getVoiceCountdown (fun(): 3|4|5|nil)|nil
---@field auraSlots CalloutMessageAuraSlot[]|nil
---@field getAuraSlots (fun(): CalloutMessageAuraSlot[])|nil
---@field wrap string|nil
---@field global boolean|nil  When true, participates in the common UI editing scope.
---@field width number|nil
---@field height number|nil
---@field parent Frame|nil
---@field onEditBegin fun()|nil
---@field onEditEnd fun()|nil

---@class CalloutMessageBinding
---@field LAYOUT_ID string
---@field Create fun(): CalloutMessage
---@field Ensure fun(): CalloutMessage
---@field Update fun()

---@return boolean
local function IsCombatLockedDown()
    local combat = ns.Api and ns.Api.Combat
    return combat ~= nil and type(combat.IsLockedDown) == "function" and combat.IsLockedDown() == true
end

---@param options CalloutMessageOptions
---@return CalloutMessage
function CalloutMessage.Create(options)
    assert(type(options) == "table", "CalloutMessage.Create requires options")
    if options.wrap ~= nil then
        assert(type(options.wrap) == "string", "CalloutMessage.Create wrap must be a string")
    end

    local wrap = options.wrap
    local messageFormat = wrap or MESSAGE_ONLY
    local font = options.font or Theme.Fonts.CALLOUT

    local parent = options.parent or UIParent
    local frame = CreateFrame("Frame", options.name, parent)
    frame:SetFrameStrata("MEDIUM")
    frame:SetToplevel(true)
    frame:SetClampedToScreen(true)
    if options.width and options.height then
        frame:SetSize(options.width, options.height)
    end
    frame:Hide()

    ---@class CalloutMessageEntry
    ---@field key string
    ---@field message any
    ---@field expiresAt number
    ---@field totalDuration number
    ---@field appendTimer boolean
    ---@field priority number
    ---@field order number

    ---@type CalloutMessageEntry[]
    local activeEntries = {}
    ---@type CalloutMessageEntry[]
    local visibleEntries = {}
    ---@type { key: string, message: any, expiresAt: number, totalDuration: number, appendTimer: boolean, hideWhen: any|nil, order: number }|nil
    local overlayEntry = nil
    local nextOrder = 0

    -- When set, countdown loops instead of hiding (layout-edit preview).
    local previewDuration = nil
    ---@type (fun(): (any, number)|nil)|nil
    local previewSampler = nil
    local previewMessage = nil
    local previewExpireTime = nil
    local previewTotalDuration = nil
    local previewAppendTimer = false

    -- SetScale keeps the region's origin (bottom-left) fixed; offsets are also in the
    -- frame's own scale. Re-anchor so the visual center stays put.
    local function SetScaleAroundCenter(scale)
        local oldScale = frame:GetScale()
        if math.abs(oldScale - scale) < 0.001 then
            return false
        end
        local x, y = frame:GetCenter()
        frame:SetScale(scale)
        if x then
            frame:ClearAllPoints()
            frame:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x * oldScale / scale, y * oldScale / scale)
        end
        return true
    end

    local regularContainer = CreateFrame("Frame", nil, frame)
    regularContainer:SetPoint("CENTER", frame, "CENTER", 0, 0)
    if options.width and options.height then
        regularContainer:SetSize(options.width, options.height)
    end
    regularContainer:Show()

    local rows = {}
    for i = 1, MAX_VISIBLE_SLOTS do
        rows[i] = CreateRow(regularContainer, i == 1, font, messageFormat)
    end
    rows[1].frame:SetPoint("CENTER", regularContainer, "CENTER", 0, 0)
    for i = 2, MAX_VISIBLE_SLOTS do
        rows[i].frame:SetPoint("TOP", rows[i - 1].frame, "BOTTOM", 0, -SLOT_SPACING)
    end

    ---@type CalloutMessageRow|nil
    local overlayRow = nil

    ---@return CalloutMessageRow
    local function EnsureOverlayRow()
        if overlayRow then
            return overlayRow
        end
        overlayRow = CreateRow(frame, true, font, messageFormat)
        overlayRow.frame:SetPoint("CENTER", frame, "CENTER", 0, 0)
        if overlayRow.frame.SetFrameLevel and regularContainer.GetFrameLevel then
            overlayRow.frame:SetFrameLevel(regularContainer:GetFrameLevel() + 2)
        end
        local _, fontPath, messageFontSize, timerFontSize, flags, fontColor = ResolveAppearance()
        overlayRow:ApplyAppearance(fontPath, messageFontSize, timerFontSize, flags, fontColor)
        return overlayRow
    end

    local function ResetOverlayAlpha()
        if regularContainer.SetAlpha then
            regularContainer:SetAlpha(1)
        end
        if overlayRow and overlayRow.frame.SetAlpha then
            overlayRow.frame:SetAlpha(1)
        end
    end

    ---@param hideWhen any|nil
    local function ApplyOverlayAlpha(hideWhen)
        local row = EnsureOverlayRow()
        if hideWhen ~= nil then
            if row.frame.SetAlphaFromBoolean then
                row.frame:SetAlphaFromBoolean(hideWhen, 0, 1)
            end
            if regularContainer.SetAlphaFromBoolean then
                regularContainer:SetAlphaFromBoolean(hideWhen, 1, 0)
            end
        else
            if row.frame.SetAlpha then
                row.frame:SetAlpha(1)
            end
            if regularContainer.SetAlpha then
                regularContainer:SetAlpha(0)
            end
        end
    end

    local function UpdateHostVisibility()
        if #activeEntries == 0 and overlayEntry == nil then
            frame:Hide()
        else
            frame:Show()
        end
    end

    ---@param now number
    local function SyncOverlay(now)
        if previewSampler or previewDuration then
            return
        end
        if overlayEntry == nil then
            if overlayRow then
                overlayRow:Hide()
            end
            ResetOverlayAlpha()
            return
        end
        if overlayEntry.expiresAt <= now then
            overlayEntry = nil
            if overlayRow then
                overlayRow:Hide()
            end
            ResetOverlayAlpha()
            return
        end
        local row = EnsureOverlayRow()
        row:Render(overlayEntry, now)
        row.frame:Show()
        ApplyOverlayAlpha(overlayEntry.hideWhen)
    end

    local auraTrack = CreateAuraTrack(frame, {
        parent = parent,
        primaryRowFrame = rows[1].frame,
        font = font,
        messageFormat = messageFormat,
        width = options.width,
        height = options.height,
    })
    local voiceCountdown = CreateVoiceCountdown()

    local function HideSecondaryRows()
        for i = 2, MAX_VISIBLE_SLOTS do
            rows[i]:Hide()
        end
    end

    local function WipeEntries()
        for i = #activeEntries, 1, -1 do
            activeEntries[i] = nil
        end
    end

    ---@param expiresAt number
    ---@return integer
    local function ExpiryBucket(expiresAt)
        return math.floor(expiresAt / PRIORITY_TIE_WINDOW + 0.5)
    end

    ---@param a CalloutMessageEntry
    ---@param b CalloutMessageEntry
    ---@return boolean
    local function CompareDisplayOrder(a, b)
        local bucketA = ExpiryBucket(a.expiresAt)
        local bucketB = ExpiryBucket(b.expiresAt)
        if bucketA ~= bucketB then
            return bucketA < bucketB
        end
        local priorityA = a.priority or DEFAULT_PRIORITY
        local priorityB = b.priority or DEFAULT_PRIORITY
        if priorityA ~= priorityB then
            return priorityA > priorityB
        end
        if a.expiresAt ~= b.expiresAt then
            return a.expiresAt < b.expiresAt
        end
        return (a.order or 0) > (b.order or 0)
    end

    ---@param a CalloutMessageEntry
    ---@param b CalloutMessageEntry
    ---@return boolean
    local function CompareRetentionOrder(a, b)
        local priorityA = a.priority or DEFAULT_PRIORITY
        local priorityB = b.priority or DEFAULT_PRIORITY
        if priorityA ~= priorityB then
            return priorityA > priorityB
        end
        if a.expiresAt ~= b.expiresAt then
            return a.expiresAt < b.expiresAt
        end
        return (a.order or 0) > (b.order or 0)
    end

    ---@param now number
    local function SyncEntries(now)
        if previewSampler or previewDuration then
            return
        end
        local write = 1
        for i = 1, #activeEntries do
            local entry = activeEntries[i]
            if entry.expiresAt > now then
                activeEntries[write] = entry
                write = write + 1
            else
                voiceCountdown:Cancel(entry.key)
            end
        end
        for i = write, #activeEntries do
            activeEntries[i] = nil
        end

        if #activeEntries == 0 then
            for i = 1, MAX_VISIBLE_SLOTS do
                rows[i]:Hide()
            end
            auraTrack:SetStackedAboveRegular(false)
            SyncOverlay(now)
            UpdateHostVisibility()
            return
        end

        local renderList = activeEntries
        if #activeEntries > MAX_VISIBLE_SLOTS then
            table.sort(activeEntries, CompareRetentionOrder)
            for i = 1, MAX_VISIBLE_SLOTS do
                visibleEntries[i] = activeEntries[i]
            end
            for i = MAX_VISIBLE_SLOTS + 1, #visibleEntries do
                visibleEntries[i] = nil
            end
            table.sort(visibleEntries, CompareDisplayOrder)
            renderList = visibleEntries
        else
            table.sort(activeEntries, CompareDisplayOrder)
        end

        for i = 1, MAX_VISIBLE_SLOTS do
            local entry = renderList[i]
            if entry then
                rows[i]:Render(entry, now)
                rows[i].frame:Show()
            else
                rows[i]:Hide()
            end
        end
        auraTrack:SetStackedAboveRegular(true)
        SyncOverlay(now)
        UpdateHostVisibility()
    end

    local function ClearPreview()
        previewDuration = nil
        previewSampler = nil
        previewMessage = nil
        previewExpireTime = nil
        previewTotalDuration = nil
        previewAppendTimer = false
    end

    function frame:ApplyAppearance()
        local scale, fontPath, messageFontSize, timerFontSize, flags, fontColor = ResolveAppearance()
        local scaled = SetScaleAroundCenter(scale)
        for i = 1, MAX_VISIBLE_SLOTS do
            rows[i]:ApplyAppearance(fontPath, messageFontSize, timerFontSize, flags, fontColor)
        end
        if overlayRow then
            overlayRow:ApplyAppearance(fontPath, messageFontSize, timerFontSize, flags, fontColor)
        end
        auraTrack:ApplyAppearance(scale, fontPath, messageFontSize, timerFontSize, flags, fontColor)
        return scaled
    end
    frame:ApplyAppearance()
    instances[#instances + 1] = frame

    ---@param slot CalloutMessageAuraSlot
    function frame:RegisterAuraSlot(slot)
        auraTrack:RegisterSlot(slot)
    end

    ---@param key string
    function frame:UnregisterAuraSlot(key)
        auraTrack:UnregisterSlot(key)
    end

    ---@param slots CalloutMessageAuraSlot[]|nil
    function frame:SetAuraSlots(slots)
        auraTrack:SetSlots(slots)
    end

    ---@param key string
    ---@param visible boolean
    function frame:SetAuraSlotVisible(key, visible)
        auraTrack:SetSlotVisible(key, visible)
    end

    local function ApplySampler()
        local sampler = previewSampler
        if not sampler then
            return
        end
        HideSecondaryRows()
        auraTrack:SetStackedAboveRegular(true)
        local message, remaining = sampler()
        if message == nil or type(remaining) ~= "number" or remaining <= 0 then
            previewMessage = nil
            previewExpireTime = nil
            rows[1]:ShowIdle()
            frame:Show()
            return
        end
        if message ~= previewMessage then
            rows[1].shownRemaining = nil
        end
        if message ~= previewMessage or previewTotalDuration == nil or remaining > previewTotalDuration then
            previewTotalDuration = remaining
        end
        previewMessage = message
        previewDuration = nil
        previewAppendTimer = true
        local now = Timer.GetTime()
        previewExpireTime = now + remaining
        rows[1]:Render({
            key = PREVIEW_ENTRY_KEY,
            message = message,
            expiresAt = previewExpireTime,
            totalDuration = previewTotalDuration,
            appendTimer = true,
            order = 0,
        }, now)
        rows[1].frame:Show()
        frame:Show()
        frame:Raise()
    end

    ---Live preview countdown (loops); used while repositioning the host frame.
    ---@param message any
    ---@param remainingSeconds integer
    ---@param withTimer boolean|nil
    function frame:ShowPreview(message, remainingSeconds, withTimer)
        assert(message ~= nil, "CalloutMessage preview requires message")
        previewSampler = nil
        local duration = remainingSeconds or DEFAULT_DURATION
        local now = Timer.GetTime()
        previewMessage = message
        previewDuration = duration
        previewAppendTimer = withTimer == true
        previewTotalDuration = duration
        previewExpireTime = now + duration
        HideSecondaryRows()
        if overlayRow then
            overlayRow:Hide()
        end
        ResetOverlayAlpha()
        rows[1].boundKey = nil
        rows[1]:Render({
            key = PREVIEW_ENTRY_KEY,
            message = message,
            expiresAt = previewExpireTime,
            totalDuration = duration,
            appendTimer = previewAppendTimer,
            order = 0,
        }, now)
        rows[1].frame:Show()
        auraTrack:SetStackedAboveRegular(true)
        frame:Show()
        frame:Raise()
    end

    ---Edit-mode preview that re-samples text and remaining time every frame.
    ---@param sampler fun(): (any, number)|nil
    function frame:ShowSampledPreview(sampler)
        assert(type(sampler) == "function", "CalloutMessage sampled preview requires a function")
        previewSampler = sampler
        previewDuration = nil
        previewAppendTimer = true
        previewTotalDuration = nil
        rows[1].shownRemaining = nil
        HideSecondaryRows()
        if overlayRow then
            overlayRow:Hide()
        end
        ResetOverlayAlpha()
        auraTrack:SetStackedAboveRegular(true)
        ApplySampler()
    end

    ---Shows `message` until `options.expiresAt` (or now + duration).
    ---Keyed calls upsert into the stack; omitting `key` replaces the whole queue.
    ---@param message any
    ---@param options CalloutMessageShowOptions|nil
    function frame:SetMessage(message, options)
        if message == nil then
            frame:Clear(options and options.key)
            return
        end
        if options ~= nil then
            assert(type(options) == "table", "CalloutMessage SetMessage options must be a table")
        else
            options = {}
        end
        if options.voiceCountdown ~= nil then
            assert(IsValidVoiceCountdown(options.voiceCountdown), "CalloutMessage voiceCountdown must be 3, 4, or 5")
        end
        if options.priority ~= nil then
            assert(type(options.priority) == "number", "CalloutMessage priority must be a number")
        end
        local priority = options.priority
        if priority == nil then
            priority = options.voiceCountdown ~= nil and VOICE_COUNTDOWN_DEFAULT_PRIORITY or DEFAULT_PRIORITY
        end
        local now = Timer.GetTime()
        local expiresAt = options.expiresAt
        if expiresAt == nil then
            local duration = options.duration or DEFAULT_DURATION
            assert(type(duration) == "number", "CalloutMessage duration must be a number")
            expiresAt = now + duration
        else
            assert(type(expiresAt) == "number", "CalloutMessage expiresAt must be a number")
        end
        ClearPreview()
        local remaining = expiresAt - now
        if remaining <= 0 then
            frame:Clear(options.key)
            return
        end

        local key = options.key
        if key ~= nil then
            local found
            for i = 1, #activeEntries do
                if activeEntries[i].key == key then
                    found = activeEntries[i]
                    break
                end
            end
            if found then
                found.message = message
                found.expiresAt = expiresAt
                found.appendTimer = options.appendTimer == true
                found.priority = priority
                if remaining > found.totalDuration then
                    found.totalDuration = remaining
                end
            else
                nextOrder = nextOrder + 1
                activeEntries[#activeEntries + 1] = {
                    key = key,
                    message = message,
                    expiresAt = expiresAt,
                    totalDuration = remaining,
                    appendTimer = options.appendTimer == true,
                    priority = priority,
                    order = nextOrder,
                }
            end
            voiceCountdown:Schedule(key, expiresAt, options.voiceCountdown, now)
        else
            WipeEntries()
            voiceCountdown:CancelExcept(DEFAULT_ENTRY_KEY)
            for i = 1, MAX_VISIBLE_SLOTS do
                rows[i].boundKey = nil
            end
            nextOrder = nextOrder + 1
            activeEntries[1] = {
                key = DEFAULT_ENTRY_KEY,
                message = message,
                expiresAt = expiresAt,
                totalDuration = remaining,
                appendTimer = options.appendTimer == true,
                priority = priority,
                order = nextOrder,
            }
            voiceCountdown:Schedule(DEFAULT_ENTRY_KEY, expiresAt, options.voiceCountdown, now)
        end

        SyncEntries(now)
        frame:Raise()
        -- Expire via SyncEntries so one finished slot can promote the next without hiding the frame.
        Timer.After(remaining, function()
            SyncEntries(Timer.GetTime())
        end)
    end

    ---Shows a single-slot conditional overlay above the regular stack without shifting regular rows.
    ---When `overlayOptions.hideWhen` is provided (plain or secret boolean), mutually exclusive alpha is applied.
    ---@param message any
    ---@param overlayOptions CalloutMessageOverlayOptions|nil
    function frame:SetConditionalOverlay(message, overlayOptions)
        if message == nil then
            frame:ClearConditionalOverlay()
            return
        end
        if overlayOptions ~= nil then
            assert(type(overlayOptions) == "table", "CalloutMessage SetConditionalOverlay options must be a table")
        else
            overlayOptions = {}
        end
        local now = Timer.GetTime()
        local expiresAt = overlayOptions.expiresAt
        if expiresAt == nil then
            local duration = overlayOptions.duration or DEFAULT_DURATION
            assert(type(duration) == "number", "CalloutMessage overlay duration must be a number")
            expiresAt = now + duration
        else
            assert(type(expiresAt) == "number", "CalloutMessage overlay expiresAt must be a number")
        end
        ClearPreview()
        local remaining = expiresAt - now
        if remaining <= 0 then
            frame:ClearConditionalOverlay()
            return
        end
        local key = overlayOptions.key or "__overlay__"
        local totalDuration = remaining
        if
            overlayEntry
            and overlayEntry.key == key
            and overlayEntry.totalDuration
            and remaining <= overlayEntry.totalDuration
        then
            totalDuration = overlayEntry.totalDuration
        end
        nextOrder = nextOrder + 1
        overlayEntry = {
            key = key,
            message = message,
            expiresAt = expiresAt,
            totalDuration = totalDuration,
            appendTimer = overlayOptions.appendTimer == true,
            hideWhen = overlayOptions.hideWhen,
            order = nextOrder,
        }
        SyncOverlay(now)
        UpdateHostVisibility()
        frame:Raise()
        Timer.After(remaining, function()
            SyncEntries(Timer.GetTime())
        end)
    end

    function frame:ClearConditionalOverlay()
        overlayEntry = nil
        if overlayRow then
            overlayRow:Hide()
        end
        ResetOverlayAlpha()
        if not previewSampler and not previewDuration then
            UpdateHostVisibility()
        end
    end

    function frame:ClearRegular()
        voiceCountdown:CancelAll()
        WipeEntries()
        for i = 1, MAX_VISIBLE_SLOTS do
            rows[i]:Hide()
        end
        auraTrack:SetStackedAboveRegular(false)
        if not previewSampler and not previewDuration then
            UpdateHostVisibility()
        end
    end

    ---@param key string|nil
    function frame:Clear(key)
        if key ~= nil then
            voiceCountdown:Cancel(key)
            for i = #activeEntries, 1, -1 do
                if activeEntries[i].key == key then
                    table.remove(activeEntries, i)
                    break
                end
            end
            SyncEntries(Timer.GetTime())
            return
        end
        ClearPreview()
        voiceCountdown:CancelAll()
        WipeEntries()
        overlayEntry = nil
        for i = 1, MAX_VISIBLE_SLOTS do
            rows[i]:Hide()
        end
        if overlayRow then
            overlayRow:Hide()
        end
        ResetOverlayAlpha()
        auraTrack:SetStackedAboveRegular(false)
        frame:Hide()
    end

    frame:SetScript("OnUpdate", function()
        if previewSampler then
            ApplySampler()
            return
        end
        if previewDuration then
            if not frame:IsShown() then
                return
            end
            if not previewAppendTimer then
                return
            end
            local now = Timer.GetTime()
            if previewExpireTime - now <= 0 then
                previewExpireTime = now + previewDuration
                previewTotalDuration = previewDuration
                rows[1].boundKey = nil
                rows[1].shownRemaining = nil
                rows[1].lastWholeSecond = nil
                rows[1].pulseStartTime = nil
            end
            rows[1]:Render({
                key = PREVIEW_ENTRY_KEY,
                message = previewMessage,
                expiresAt = previewExpireTime,
                totalDuration = previewTotalDuration,
                appendTimer = true,
                order = 0,
            }, Timer.GetTime())
            return
        end
        if #activeEntries == 0 and overlayEntry == nil then
            return
        end
        SyncEntries(Timer.GetTime())
    end)

    return frame --[[@as CalloutMessage]]
end

---Registers a layout-editable HUD callout and keeps it painted from one expiry clock.
---@param config CalloutMessageBindOptions
---@return CalloutMessageBinding
function CalloutMessage.Bind(config)
    assert(type(config) == "table", "CalloutMessage.Bind requires options")
    assert(type(config.layoutId) == "string", "CalloutMessage.Bind requires layoutId")
    assert(type(config.label) == "string", "CalloutMessage.Bind requires label")
    assert(type(config.name) == "string", "CalloutMessage.Bind requires name")
    assert(type(config.isEnabled) == "function", "CalloutMessage.Bind requires isEnabled")
    assert(type(config.getText) == "function", "CalloutMessage.Bind requires getText")
    assert(type(config.getExpiresAt) == "function", "CalloutMessage.Bind requires getExpiresAt")
    assert(type(config.getPosition) == "function", "CalloutMessage.Bind requires getPosition")
    assert(type(config.setPosition) == "function", "CalloutMessage.Bind requires setPosition")
    assert(type(config.getDefaultPosition) == "function", "CalloutMessage.Bind requires getDefaultPosition")
    assert(config.previewText ~= nil, "CalloutMessage.Bind requires previewText")
    if config.auraSlots ~= nil then
        assert(type(config.auraSlots) == "table", "CalloutMessage.Bind auraSlots must be a table")
    end
    if config.getAuraSlots ~= nil then
        assert(type(config.getAuraSlots) == "function", "CalloutMessage.Bind getAuraSlots must be a function")
    end

    local window
    local registered = false
    local layoutEditing = false
    ---@type table<string, boolean>
    local boundKeys = {}

    ---@class CalloutMessageBinding
    local binding = {
        LAYOUT_ID = config.layoutId,
    }

    local function PreviewMessage()
        local text = config.previewText
        if type(text) == "function" then
            return text()
        end
        return text
    end

    local function PreviewDuration()
        local duration = config.previewDuration
        if type(duration) == "function" then
            duration = duration()
        end
        return duration or DEFAULT_DURATION
    end

    ---@param frame CalloutMessage
    local function SyncAuraSlots(frame)
        if config.getAuraSlots ~= nil then
            frame:SetAuraSlots(config.getAuraSlots())
        elseif config.auraSlots ~= nil then
            frame:SetAuraSlots(config.auraSlots)
        end
    end

    local function Register(frame)
        if registered then
            return
        end
        registered = true
        ns.LayoutEditor.Register({
            id = config.layoutId,
            label = config.label,
            frame = frame,
            global = config.global == true,
            isEnabled = config.isEnabled,
            getPosition = config.getPosition,
            setPosition = config.setPosition,
            getDefaultPosition = config.getDefaultPosition,
            onEditBegin = function()
                layoutEditing = true
                if config.onEditBegin then
                    config.onEditBegin()
                end
                local win = binding.Ensure()
                if config.hasPreviewTick and config.hasPreviewTick() and config.previewTick then
                    win:ShowSampledPreview(config.previewTick)
                    return
                end
                win:ShowPreview(PreviewMessage(), PreviewDuration(), true)
            end,
            onEditEnd = function()
                layoutEditing = false
                if config.onEditEnd then
                    config.onEditEnd()
                end
                binding.Update()
            end,
        })
    end

    function binding.Create()
        local frame = CalloutMessage.Create({
            name = config.name,
            parent = config.parent,
            width = config.width or DEFAULT_WIDTH,
            height = config.height or DEFAULT_HEIGHT,
            wrap = config.wrap,
        })
        ns.LayoutEditor.ApplyPosition(frame, config.getPosition())
        local rawApply = frame.ApplyAppearance
        function frame:ApplyAppearance()
            local scaled = rawApply(self)
            -- Keep the saved CENTER offset in this scale so leaving edit mode does not jump.
            if scaled and ns.FloatingWindow and self:GetCenter() then
                config.setPosition(ns.FloatingWindow.NormalizePosition(self))
            end
        end
        SyncAuraSlots(frame)
        Register(frame)
        return frame
    end

    function binding.Ensure()
        window = window or binding.Create()
        return window
    end

    local function SyncOverlayBinding()
        if not config.getOverlay then
            return
        end
        local overlay = config.getOverlay()
        if overlay == nil or overlay.text == nil or overlay.expiresAt == nil then
            window:ClearConditionalOverlay()
            return
        end
        window:SetConditionalOverlay(overlay.text, {
            key = overlay.key,
            expiresAt = overlay.expiresAt,
            appendTimer = overlay.appendTimer == true,
            hideWhen = overlay.hideWhen,
        })
    end

    function binding.Update()
        if layoutEditing then
            return
        end
        window = window or binding.Create()
        ns.LayoutEditor.ApplyPosition(window, config.getPosition())
        if not IsCombatLockedDown() then
            SyncAuraSlots(window)
        end
        if config.getEntries then
            local entries = config.getEntries() or {}
            if #entries == 0 then
                boundKeys = {}
                window:ClearRegular()
                SyncOverlayBinding()
                return
            end
            local seen = {}
            for index = 1, #entries do
                local entry = entries[index]
                seen[entry.key] = true
                window:SetMessage(entry.text, {
                    key = entry.key,
                    expiresAt = entry.expiresAt,
                    appendTimer = entry.appendTimer == true,
                    priority = entry.priority,
                    voiceCountdown = entry.voiceCountdown,
                })
            end
            for key in pairs(boundKeys) do
                if not seen[key] then
                    window:Clear(key)
                end
            end
            boundKeys = seen
            SyncOverlayBinding()
            return
        end
        local text = config.getText()
        local expiresAt = config.getExpiresAt()
        if text == nil or expiresAt == nil then
            boundKeys = {}
            window:ClearRegular()
            SyncOverlayBinding()
            return
        end
        local appendTimer = true
        if config.getAppendTimer then
            appendTimer = config.getAppendTimer()
        end
        local priorityOption = config.getPriority and config.getPriority() or nil
        local voiceCountdownOption = config.getVoiceCountdown and config.getVoiceCountdown() or nil
        window:SetMessage(text, {
            expiresAt = expiresAt,
            appendTimer = appendTimer,
            priority = priorityOption,
            voiceCountdown = voiceCountdownOption,
        })
        SyncOverlayBinding()
    end

    return binding
end
