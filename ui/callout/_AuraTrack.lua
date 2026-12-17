---Declarative AuraContainer track for non-private player aura callouts with combat-safe registration.
local _, ns = ...
local Internal = ns._CalloutMessageInternal

local DEFAULT_WIDTH = Internal.DEFAULT_WIDTH
local DEFAULT_HEIGHT = Internal.DEFAULT_HEIGHT
local MESSAGE_ONLY = Internal.MESSAGE_ONLY
local SLOT_SPACING = Internal.SLOT_SPACING
local ResolveAppearance = Internal.ResolveAppearance
local CanAccessAuraObject = Internal.CanAccessAuraObject
local AuraPrimaryRowHeight = Internal.AuraPrimaryRowHeight
local LayoutAuraButton = Internal.LayoutAuraButton
local InitializeAuraButton = Internal.InitializeAuraButton
local CreateAuraContainer = Internal.CreateAuraContainer
local SetAuraContainerSlotEnabled = Internal.SetAuraContainerSlotEnabled
local ActivateAuraContainer = Internal.ActivateAuraContainer
local DeactivateAuraContainer = Internal.DeactivateAuraContainer
local ApplyAuraSlotToContainer = Internal.ApplyAuraSlotToContainer

-- Wide enough that callout text is never clipped horizontally while height clips
-- any second stacked AuraGroup cleanly above the single visible aura row.
local CLIP_WIDTH = 1600

---@class CalloutMessageAuraSlot
---@field key string
---@field filter "HARMFUL"|"HELPFUL"|nil -- Defaults to "HARMFUL"
---@field candidateFilters table -- Filter table passed through to AddAuraGroup / AddAuraSlot
---@field message string
---@field color RgbColor|nil
---@field appendTimer boolean|nil
---@field showIcon boolean|nil
---@field showStacks boolean|nil -- Defaults to false; when true, shows the engine-managed stack count to the left of the message
---@field visible boolean|nil -- When boolean, gives the slot its own unprotected host + AuraContainer so SetSlotVisible can toggle visibility in combat
---@field sortMethod AuraSortMethod|nil -- Defaults to `ns.Api.Aura.SORT_METHOD.EXPIRATION`
---@field sortDirection AuraSortDirection|nil -- Defaults to `ns.Api.Aura.SORT_DIRECTION.NORMAL`

---@class CalloutMessageAuraTrackOptions
---@field parent Frame|nil
---@field primaryRowFrame Frame|nil
---@field font string
---@field messageFormat string|nil
---@field width number|nil
---@field height number|nil

---@class CalloutMessageAuraTrack
---@field RegisterSlot fun(self: CalloutMessageAuraTrack, slot: CalloutMessageAuraSlot)
---@field UnregisterSlot fun(self: CalloutMessageAuraTrack, key: string)
---@field SetSlots fun(self: CalloutMessageAuraTrack, slots: CalloutMessageAuraSlot[]|nil)
---@field SetSlotVisible fun(self: CalloutMessageAuraTrack, key: string, visible: boolean)
---@field SetStackedAboveRegular fun(self: CalloutMessageAuraTrack, stacked: boolean)
---@field ApplyAppearance fun(self: CalloutMessageAuraTrack, scale: number, fontPath: string, messageFontSize: number, timerFontSize: number, flags: string, fontColor: RgbColor)
---@field HasSlots fun(self: CalloutMessageAuraTrack): boolean

---@return table|nil
local function CombatApi()
    return ns.Api and ns.Api.Combat or nil
end

---@return boolean
local function IsCombatLockedDown()
    local combat = CombatApi()
    return combat ~= nil and type(combat.IsLockedDown) == "function" and combat.IsLockedDown() == true
end

---@param slot CalloutMessageAuraSlot
---@return CalloutMessageAuraSlot
local function NormalizeSlot(slot)
    assert(type(slot) == "table", "CalloutMessage aura slot must be a table")
    assert(type(slot.key) == "string" and slot.key ~= "", "CalloutMessage aura slot requires a non-empty key")
    assert(type(slot.candidateFilters) == "table", "CalloutMessage aura slot requires a candidateFilters table")
    assert(type(slot.message) == "string", "CalloutMessage aura slot requires a string message")
    assert(slot.visible == nil or type(slot.visible) == "boolean", "CalloutMessage aura slot visible must be boolean or nil")
    assert(
        slot.sortMethod == nil or type(slot.sortMethod) == "string",
        "CalloutMessage aura slot sortMethod must be string or nil"
    )
    assert(
        slot.sortDirection == nil or type(slot.sortDirection) == "string",
        "CalloutMessage aura slot sortDirection must be string or nil"
    )
    return {
        key = slot.key,
        candidateFilters = slot.candidateFilters,
        filter = slot.filter or "HARMFUL",
        message = slot.message,
        color = slot.color,
        appendTimer = slot.appendTimer ~= false,
        showIcon = slot.showIcon == true,
        showStacks = slot.showStacks == true,
        visible = slot.visible,
        sortMethod = slot.sortMethod,
        sortDirection = slot.sortDirection,
    }
end

---@param targetFrame Frame
---@param shown boolean
local function SetFrameShown(targetFrame, shown)
    if targetFrame.SetShown then
        targetFrame:SetShown(shown)
    elseif shown then
        targetFrame:Show()
    else
        targetFrame:Hide()
    end
end

---@param hostFrame Frame
---@param options CalloutMessageAuraTrackOptions
---@return CalloutMessageAuraTrack
local function CreateAuraTrack(hostFrame, options)
    local parent = options.parent or UIParent
    local primaryRowFrame = options.primaryRowFrame or hostFrame
    local font = options.font
    local messageFormat = options.messageFormat or MESSAGE_ONLY
    local defaultWidth = options.width or DEFAULT_WIDTH
    local defaultHeight = options.height or DEFAULT_HEIGHT

    -- Lightweight unprotected relay anchor so combat-safe repositioning never touches
    -- AuraContainer anchors directly, hiding hostFrame never hides active aura alerts,
    -- and SetClipsChildren limits simultaneous AuraGroups to a single visible row.
    local auraAnchor = CreateFrame("Frame", nil, parent)
    auraAnchor:SetFrameStrata("MEDIUM")
    if auraAnchor.EnableMouse then
        auraAnchor:EnableMouse(false)
    end
    if auraAnchor.SetClipsChildren then
        auraAnchor:SetClipsChildren(true)
    end
    do
        local scale, _, messageFontSize, timerFontSize = ResolveAppearance()
        auraAnchor:SetSize(CLIP_WIDTH, AuraPrimaryRowHeight(messageFontSize, timerFontSize) + 2)
        if auraAnchor.SetScale then
            auraAnchor:SetScale(scale)
        end
    end
    auraAnchor:Show()

    ---@type boolean|nil
    local isStacked = nil

    ---@type Frame|nil
    local container = nil
    local containerFailed = false

    ---@type table<string, CalloutMessageAuraSlot>
    local slotsByKey = {}
    ---@type string[]
    local slotOrder = {}
    ---@type table<string, CalloutMessageAppliedAuraSlot>
    local appliedSlots = {}
    ---@type table<string, { host: Frame, container: Frame|nil, failed: boolean, applied: CalloutMessageAppliedAuraSlot|nil }>
    local gatedByKey = {}
    ---@type table<string, boolean>
    local slotVisibility = {}
    ---@type table<string, table>
    local buttonsByKey = {}

    local pendingSync = false
    ---@type fun()|nil
    local leaveCombatUnsub = nil

    local function UnsubscribeCombatLeave()
        if leaveCombatUnsub then
            local unsub = leaveCombatUnsub
            leaveCombatUnsub = nil
            unsub()
        end
    end

    ---@param key string
    ---@param button Frame
    ---@param isGroup boolean|nil
    ---@param ownerContainer Frame|nil
    local function OnInitializeButton(key, button, isGroup, ownerContainer)
        if not button then
            return
        end
        local existing = buttonsByKey[key]
        if existing and existing.frame == button then
            return
        end
        buttonsByKey[key] = InitializeAuraButton(
            button,
            slotsByKey[key],
            font,
            messageFormat,
            isGroup,
            ownerContainer or container
        )
    end

    ---@return Frame|nil
    local function EnsureContainer()
        if container then
            return container
        end
        if containerFailed then
            return nil
        end
        -- Parent to auraAnchor (whose parent is options.parent/UIParent, not hostFrame) so
        -- hiding hostFrame never hides active aura alerts, scale is inherited once without
        -- double-scaling, and auraAnchor:SetClipsChildren clips simultaneous overflow rows.
        local created = CreateAuraContainer(auraAnchor, defaultWidth, defaultHeight)
        if not created then
            containerFailed = true
            return nil
        end
        container = created
        return container
    end

    ---@param key string
    ---@return { host: Frame, container: Frame|nil, failed: boolean, applied: CalloutMessageAppliedAuraSlot|nil }
    local function EnsureGatedEntry(key)
        local entry = gatedByKey[key]
        if entry then
            return entry
        end
        -- Unprotected host above a dedicated AuraContainer so SetSlotVisible can Show/Hide
        -- in combat without touching forbidden AuraContainer descendants.
        local host = CreateFrame("Frame", nil, auraAnchor)
        host:SetFrameStrata("MEDIUM")
        if host.EnableMouse then
            host:EnableMouse(false)
        end
        if host.SetAllPoints then
            host:SetAllPoints(auraAnchor)
        else
            host:SetSize(defaultWidth, defaultHeight)
            host:ClearAllPoints()
            host:SetPoint("BOTTOM", auraAnchor, "BOTTOM", 0, 0)
        end
        SetFrameShown(host, slotVisibility[key] == true)
        entry = {
            host = host,
            container = nil,
            failed = false,
            applied = nil,
        }
        gatedByKey[key] = entry
        return entry
    end

    local function SyncSlots()
        pendingSync = false
        UnsubscribeCombatLeave()

        local sharedKeys = {}
        local gatedKeys = {}
        for i = 1, #slotOrder do
            local key = slotOrder[i]
            local slot = slotsByKey[key]
            if slot.visible ~= nil then
                gatedKeys[#gatedKeys + 1] = key
            else
                sharedKeys[#sharedKeys + 1] = key
            end
        end

        local _, fontPath, messageFontSize, timerFontSize, flags, fontColor = ResolveAppearance()

        -- Sync shared (ungated) AuraContainer.
        if #sharedKeys > 0 or container then
            local target = EnsureContainer()
            if target then
                for key, applied in pairs(appliedSlots) do
                    local slot = slotsByKey[key]
                    if (not slot or slot.visible ~= nil) and applied.enabled then
                        SetAuraContainerSlotEnabled(target, applied, key, false)
                    end
                end

                local maxWidth = defaultWidth
                local maxHeight = defaultHeight
                local useGroups = type(target.AddAuraGroup) == "function"

                for i = 1, #sharedKeys do
                    local key = sharedKeys[i]
                    local slot = slotsByKey[key]
                    local nextApplied, width, height = ApplyAuraSlotToContainer(
                        target,
                        key,
                        slot,
                        appliedSlots[key],
                        buttonsByKey[key],
                        OnInitializeButton,
                        fontPath,
                        messageFontSize,
                        timerFontSize,
                        flags,
                        fontColor,
                        defaultWidth,
                        defaultHeight
                    )
                    appliedSlots[key] = nextApplied
                    if width > maxWidth then
                        maxWidth = width
                    end
                    if height > maxHeight then
                        maxHeight = height
                    end
                end

                if not useGroups and CanAccessAuraObject(target) then
                    pcall(target.SetSize, target, maxWidth, maxHeight)
                end

                if #sharedKeys > 0 then
                    ActivateAuraContainer(target, function()
                        for i = 1, #sharedKeys do
                            local key = sharedKeys[i]
                            SetAuraContainerSlotEnabled(target, appliedSlots[key], key, true)
                        end
                    end)
                else
                    DeactivateAuraContainer(target)
                end
            end
        end

        -- Disable removed gated AuraContainers.
        for key, entry in pairs(gatedByKey) do
            local slot = slotsByKey[key]
            if not slot or slot.visible == nil then
                SetFrameShown(entry.host, false)
                local target = entry.container
                if target then
                    if entry.applied and entry.applied.enabled then
                        SetAuraContainerSlotEnabled(target, entry.applied, key, false)
                    end
                    DeactivateAuraContainer(target)
                end
            end
        end

        -- Sync active gated AuraContainers.
        for i = 1, #gatedKeys do
            local key = gatedKeys[i]
            local slot = slotsByKey[key]
            local entry = EnsureGatedEntry(key)
            local target = entry.container
            if not target and not entry.failed then
                target = CreateAuraContainer(entry.host, defaultWidth, defaultHeight)
                if target then
                    entry.container = target
                else
                    entry.failed = true
                end
            end
            if target then
                local useGroups = type(target.AddAuraGroup) == "function"
                local nextApplied, width, height = ApplyAuraSlotToContainer(
                    target,
                    key,
                    slot,
                    entry.applied,
                    buttonsByKey[key],
                    OnInitializeButton,
                    fontPath,
                    messageFontSize,
                    timerFontSize,
                    flags,
                    fontColor,
                    defaultWidth,
                    defaultHeight
                )
                entry.applied = nextApplied
                if not useGroups and CanAccessAuraObject(target) then
                    pcall(target.SetSize, target, width, height)
                end
                ActivateAuraContainer(target, function()
                    SetAuraContainerSlotEnabled(target, nextApplied, key, true)
                end)
            end
            local isVisible = slotVisibility[key]
            if isVisible == nil then
                isVisible = slot.visible == true
            end
            SetFrameShown(entry.host, isVisible)
        end
    end

    local function DeferSyncUntilCombatEnd()
        pendingSync = true
        if leaveCombatUnsub then
            return
        end
        local combat = CombatApi()
        if combat and type(combat.OnLeave) == "function" then
            leaveCombatUnsub = combat.OnLeave(function()
                UnsubscribeCombatLeave()
                if pendingSync and not IsCombatLockedDown() then
                    SyncSlots()
                end
            end)
        end
    end

    ---@type CalloutMessageAuraTrack
    local track = {}

    ---@param slot CalloutMessageAuraSlot
    function track:RegisterSlot(slot)
        local normalized = NormalizeSlot(slot)
        if not slotsByKey[normalized.key] then
            slotOrder[#slotOrder + 1] = normalized.key
        end
        slotsByKey[normalized.key] = normalized
        if normalized.visible ~= nil then
            slotVisibility[normalized.key] = normalized.visible == true
            local gated = gatedByKey[normalized.key]
            if gated then
                SetFrameShown(gated.host, normalized.visible == true)
            end
        else
            slotVisibility[normalized.key] = nil
        end
        if IsCombatLockedDown() then
            DeferSyncUntilCombatEnd()
            return
        end
        SyncSlots()
    end

    ---@param key string
    function track:UnregisterSlot(key)
        assert(type(key) == "string" and key ~= "", "CalloutMessage.UnregisterAuraSlot requires a non-empty key")
        local gated = gatedByKey[key]
        if gated then
            SetFrameShown(gated.host, false)
        end
        slotVisibility[key] = nil
        if not slotsByKey[key] then
            return
        end
        slotsByKey[key] = nil
        for i = 1, #slotOrder do
            if slotOrder[i] == key then
                table.remove(slotOrder, i)
                break
            end
        end
        if #slotOrder == 0 and not container and next(gatedByKey) == nil then
            pendingSync = false
            UnsubscribeCombatLeave()
            return
        end
        if IsCombatLockedDown() then
            DeferSyncUntilCombatEnd()
            return
        end
        SyncSlots()
    end

    ---@param slots CalloutMessageAuraSlot[]|nil
    function track:SetSlots(slots)
        if slots ~= nil then
            assert(type(slots) == "table", "CalloutMessage.SetAuraSlots requires a table or nil")
        end

        local nextByKey = {}
        local nextOrder = {}
        if slots then
            for i = 1, #slots do
                local normalized = NormalizeSlot(slots[i])
                if not nextByKey[normalized.key] then
                    nextOrder[#nextOrder + 1] = normalized.key
                end
                nextByKey[normalized.key] = normalized
            end
        end

        for key, entry in pairs(gatedByKey) do
            local nextSlot = nextByKey[key]
            if not nextSlot or nextSlot.visible == nil then
                SetFrameShown(entry.host, false)
                slotVisibility[key] = nil
            end
        end
        for key, normalized in pairs(nextByKey) do
            if normalized.visible ~= nil then
                slotVisibility[key] = normalized.visible == true
                local gated = gatedByKey[key]
                if gated then
                    SetFrameShown(gated.host, normalized.visible == true)
                end
            else
                slotVisibility[key] = nil
            end
        end

        slotsByKey = nextByKey
        slotOrder = nextOrder

        if #slotOrder == 0 and not container and next(gatedByKey) == nil then
            pendingSync = false
            UnsubscribeCombatLeave()
            return
        end
        if IsCombatLockedDown() then
            DeferSyncUntilCombatEnd()
            return
        end
        SyncSlots()
    end

    ---@param key string
    ---@param visible boolean
    function track:SetSlotVisible(key, visible)
        assert(type(key) == "string" and key ~= "", "CalloutMessage.SetAuraSlotVisible requires a non-empty key")
        local shown = visible == true
        slotVisibility[key] = shown
        local slot = slotsByKey[key]
        if slot and slot.visible ~= nil then
            slot.visible = shown
        end
        local gated = gatedByKey[key]
        if gated then
            SetFrameShown(gated.host, shown)
        end
    end

    ---@param stacked boolean
    function track:SetStackedAboveRegular(stacked)
        local nextStacked = stacked == true
        if nextStacked == isStacked then
            return
        end
        isStacked = nextStacked
        auraAnchor:ClearAllPoints()
        if isStacked then
            auraAnchor:SetPoint("BOTTOM", primaryRowFrame, "TOP", 0, SLOT_SPACING)
        else
            auraAnchor:SetPoint("CENTER", hostFrame, "CENTER", 0, 0)
        end
    end

    track:SetStackedAboveRegular(false)

    ---@param scale number
    ---@param fontPath string
    ---@param messageFontSize number
    ---@param timerFontSize number
    ---@param flags string
    ---@param fontColor RgbColor
    function track:ApplyAppearance(scale, fontPath, messageFontSize, timerFontSize, flags, fontColor)
        auraAnchor:SetSize(CLIP_WIDTH, AuraPrimaryRowHeight(messageFontSize, timerFontSize) + 2)
        if auraAnchor.SetScale then
            auraAnchor:SetScale(scale)
        end
        for key, visual in pairs(buttonsByKey) do
            local slot = slotsByKey[key]
            if slot then
                LayoutAuraButton(visual, slot, fontPath, messageFontSize, timerFontSize, flags, fontColor)
            end
        end
    end

    ---@return boolean
    function track:HasSlots()
        return #slotOrder > 0
    end

    return track
end

Internal.CreateAuraTrack = CreateAuraTrack
