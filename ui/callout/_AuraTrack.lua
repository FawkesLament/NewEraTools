---Declarative AuraContainer track for non-private player aura callouts with combat-safe registration.
local _, ns = ...
local Widgets = ns.Widgets
local Internal = ns._CalloutMessageInternal

local DEFAULT_WIDTH = Internal.DEFAULT_WIDTH
local DEFAULT_HEIGHT = Internal.DEFAULT_HEIGHT
local MESSAGE_ONLY = Internal.MESSAGE_ONLY
local SLOT_SPACING = Internal.SLOT_SPACING
local PRIMARY_BG_ALPHA = Internal.PRIMARY_BG_ALPHA
local PULSE_DURATION = Internal.PULSE_DURATION
local PULSE_PEAK_SCALE = Internal.PULSE_PEAK_SCALE
local ResolveAppearance = Internal.ResolveAppearance
local SetHorizontalBlackGradient = Internal.SetHorizontalBlackGradient

local PREVIEW_SAMPLE_TIMER = "8.0"
-- Wide enough that callout text is never clipped horizontally while height clips
-- any second stacked AuraGroup cleanly above the single visible aura row.
local CLIP_WIDTH = 1600

---@class CalloutMessageAuraSlot
---@field key string
---@field spellID number
---@field filter "HARMFUL"|"HELPFUL"|nil
---@field message string
---@field color RgbColor|nil
---@field appendTimer boolean|nil
---@field showIcon boolean|nil
---@field sound string|number|nil

---@class CalloutMessageAuraTrackOptions
---@field parent Frame|nil
---@field primaryRowFrame Frame|nil
---@field font string
---@field messageFormat string|nil
---@field width number|nil
---@field height number|nil

---@class CalloutMessageAuraTrack
---@field RegisterSlot fun(self: CalloutMessageAuraTrack, slot: CalloutMessageAuraSlot)
---@field SetSlots fun(self: CalloutMessageAuraTrack, slots: CalloutMessageAuraSlot[]|nil)
---@field SetStackedAboveRegular fun(self: CalloutMessageAuraTrack, stacked: boolean)
---@field ApplyAppearance fun(self: CalloutMessageAuraTrack, scale: number, fontPath: string, messageFontSize: number, timerFontSize: number, flags: string, fontColor: RgbColor)
---@field ShowPreview fun(self: CalloutMessageAuraTrack)
---@field HidePreview fun(self: CalloutMessageAuraTrack)
---@field HasSlots fun(self: CalloutMessageAuraTrack): boolean

local function AuraApi()
    return ns.Api and ns.Api.Aura or nil
end

local function CombatApi()
    return ns.Api and ns.Api.Combat or nil
end

---@return boolean
local function IsCombatLockedDown()
    local combat = CombatApi()
    return combat ~= nil and type(combat.IsLockedDown) == "function" and combat.IsLockedDown() == true
end

---@param object table|nil
---@return boolean
local function CanAccessObject(object)
    if type(object) ~= "table" then
        return false
    end
    local aura = AuraApi()
    if aura and type(aura.CanAccessObject) == "function" then
        return aura.CanAccessObject(object)
    end
    return true
end

---@return table
local function GetDurationTextOptions()
    local aura = AuraApi()
    if aura and type(aura.GetCalloutDurationTextOptions) == "function" then
        return aura.GetCalloutDurationTextOptions() or {}
    end
    if aura and type(aura.GetDurationTextOptions) == "function" then
        return aura.GetDurationTextOptions() or {}
    end
    return {}
end

---@param spellID number
---@return table
local function BuildCandidateFilters(spellID)
    local aura = AuraApi()
    if aura and type(aura.BuildIncludeSpellFilters) == "function" then
        return aura.BuildIncludeSpellFilters(spellID)
    end
    return {
        includeSpellIDs = { [spellID] = true },
    }
end

---@return unknown|nil sortMethod
---@return unknown|nil sortDirection
local function GetSortOptions()
    local aura = AuraApi()
    if aura and type(aura.GetExpirationSort) == "function" then
        local ok, method, direction = pcall(aura.GetExpirationSort)
        if ok then
            return method, direction
        end
    end
    return nil, nil
end

---@return unknown|nil
local function GetFlowLayoutVerticalAxis()
    local aura = AuraApi()
    if aura and type(aura.GetFlowLayoutVerticalAxis) == "function" then
        local ok, axis = pcall(aura.GetFlowLayoutVerticalAxis)
        if ok then
            return axis
        end
    end
    return nil
end

---@param slot CalloutMessageAuraSlot
---@return CalloutMessageAuraSlot
local function NormalizeSlot(slot)
    assert(type(slot) == "table", "CalloutMessage aura slot must be a table")
    assert(type(slot.key) == "string" and slot.key ~= "", "CalloutMessage aura slot requires a non-empty key")
    assert(type(slot.spellID) == "number", "CalloutMessage aura slot requires a numeric spellID")
    assert(type(slot.message) == "string", "CalloutMessage aura slot requires a string message")
    return {
        key = slot.key,
        spellID = slot.spellID,
        filter = slot.filter or "HARMFUL",
        message = slot.message,
        color = slot.color,
        appendTimer = slot.appendTimer ~= false,
        showIcon = slot.showIcon == true,
        sound = slot.sound,
    }
end

---@param button Frame
local function HideNativeBorders(button)
    for _, field in ipairs({ "Border", "DebuffBorder", "Overlay", "Count" }) do
        local region = button[field]
        if region and region.Hide then
            region:Hide()
        end
    end
end

---@param button Frame
---@param timerLabel FontString
local function AttachPandemicPulse(button, timerLabel)
    if type(button.AddPandemicActiveAnimation) ~= "function" then
        return
    end
    if type(timerLabel.CreateAnimationGroup) ~= "function" then
        return
    end
    pcall(function()
        local animGroup = timerLabel:CreateAnimationGroup()
        if animGroup.SetLooping then
            animGroup:SetLooping("REPEAT")
        end
        local scaleUp = animGroup:CreateAnimation("Scale")
        scaleUp:SetScale(PULSE_PEAK_SCALE, PULSE_PEAK_SCALE)
        scaleUp:SetDuration(PULSE_DURATION)
        scaleUp:SetOrder(1)

        local scaleDown = animGroup:CreateAnimation("Scale")
        scaleDown:SetScale(1 / PULSE_PEAK_SCALE, 1 / PULSE_PEAK_SCALE)
        scaleDown:SetDuration(PULSE_DURATION)
        scaleDown:SetOrder(2)

        button:AddPandemicActiveAnimation(animGroup)
    end)
end

---@param messageFontSize number
---@param timerFontSize number
---@return number
local function PrimaryRowHeight(messageFontSize, timerFontSize)
    local layoutSize = math.max(messageFontSize, timerFontSize)
    return math.max(32, math.floor(layoutSize * 1.35 + 0.5))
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
        auraAnchor:SetSize(CLIP_WIDTH, PrimaryRowHeight(messageFontSize, timerFontSize) + 2)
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
    ---@type table<string, { spellID: number, filter: string, enabled: boolean, isGroup: boolean }>
    local appliedSlots = {}
    ---@type table<string, table>
    local buttonsByKey = {}
    ---@type table<number, integer>
    local registeredSounds = {}

    local pendingSync = false
    ---@type fun()|nil
    local leaveCombatUnsub = nil
    local pendingSoundSync = false
    ---@type fun()|nil
    local restrictionUnsub = nil

    ---@type table|nil
    local previewState = nil
    local previewVisible = false

    local function UnsubscribeCombatLeave()
        if leaveCombatUnsub then
            local unsub = leaveCombatUnsub
            leaveCombatUnsub = nil
            unsub()
        end
    end

    local function UnsubscribeRestriction()
        if restrictionUnsub then
            local unsub = restrictionUnsub
            restrictionUnsub = nil
            unsub()
        end
    end

    ---@param visual table
    ---@param slot CalloutMessageAuraSlot
    ---@param fontPath string
    ---@param messageFontSize number
    ---@param timerFontSize number
    ---@param flags string
    ---@param fontColor RgbColor
    ---@param isPreview boolean
    local function LayoutVisual(visual, slot, fontPath, messageFontSize, timerFontSize, flags, fontColor, isPreview)
        local showTimer = slot.appendTimer ~= false
        local showIcon = slot.showIcon == true and visual.icon ~= nil
        local color = slot.color or fontColor

        visual.messageLabel:SetFont(fontPath, messageFontSize, flags)
        visual.messageLabel:SetTextColor(color.r or 1, color.g or 1, color.b or 1, color.a or 1)
        visual.messageLabel:SetShadowColor(0, 0, 0, 0.85)
        visual.messageLabel:SetShadowOffset(2, -2)
        visual.messageLabel:SetText(messageFormat:format(slot.message))

        local timerFontPath = DAMAGE_TEXT_FONT or STANDARD_TEXT_FONT
        visual.timerLabel:SetFont(timerFontPath, timerFontSize, flags)
        visual.timerLabel:SetTextColor(1, 1, 1, 1)
        visual.timerLabel:SetShadowColor(0, 0, 0, 0.85)
        visual.timerLabel:SetShadowOffset(2, -2)
        if isPreview and showTimer then
            visual.timerLabel:SetText(PREVIEW_SAMPLE_TIMER)
        end

        local msgWidth = visual.messageLabel:GetStringWidth() or 0
        local layoutSize = math.max(messageFontSize, timerFontSize)
        local gap = math.max(8, math.floor(layoutSize * 0.22 + 0.5))
        local timerSlotWidth = showTimer and math.floor(timerFontSize * 1.9 + 0.5) or 0
        local iconSize = showIcon and messageFontSize or 0
        local iconGap = showIcon and math.max(6, math.floor(layoutSize * 0.16 + 0.5)) or 0
        local iconBlock = showIcon and (iconSize + iconGap) or 0
        local timerBlock = showTimer and (gap + timerSlotWidth) or 0
        local totalContentWidth = iconBlock + msgWidth + timerBlock
        local bgHalfWidth = math.max(120, math.floor(totalContentWidth * 0.5 + layoutSize * 1.2))
        local bgHeight = math.max(32, math.floor(layoutSize * 1.35 + 0.5))

        local msgCenterOffsetX = math.floor((iconBlock - timerBlock) * 0.5 + 0.5)
        visual.messageLabel:ClearAllPoints()
        visual.messageLabel:SetPoint("CENTER", visual.frame, "CENTER", msgCenterOffsetX, 0)

        if visual.icon then
            if showIcon then
                visual.icon:ClearAllPoints()
                visual.icon:SetSize(iconSize, iconSize)
                visual.icon:SetPoint("RIGHT", visual.messageLabel, "LEFT", -iconGap, 0)
                if visual.icon.SetTexCoord then
                    visual.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
                end
                if visual.icon.SetAlpha then
                    visual.icon:SetAlpha(1)
                end
                if visual.icon.Show then
                    visual.icon:Show()
                end
            else
                if visual.icon.Hide then
                    visual.icon:Hide()
                elseif visual.icon.SetAlpha then
                    visual.icon:SetAlpha(0)
                end
            end
        end

        if showTimer then
            visual.timerLabel:ClearAllPoints()
            visual.timerLabel:SetPoint("LEFT", visual.messageLabel, "RIGHT", gap, 0)
            visual.timerLabel:Show()
        else
            visual.timerLabel:Hide()
        end

        visual.bgLeft:ClearAllPoints()
        visual.bgLeft:SetPoint("RIGHT", visual.frame, "CENTER", 0, 0)
        visual.bgLeft:SetSize(bgHalfWidth, bgHeight)
        visual.bgLeft:Show()

        visual.bgRight:ClearAllPoints()
        visual.bgRight:SetPoint("LEFT", visual.frame, "CENTER", 0, 0)
        visual.bgRight:SetSize(bgHalfWidth, bgHeight)
        visual.bgRight:Show()

        if isPreview or CanAccessObject(visual.frame) then
            pcall(visual.frame.SetSize, visual.frame, bgHalfWidth * 2, bgHeight)
        end

        return bgHalfWidth * 2, bgHeight
    end

    ---@param key string
    ---@param button Frame
    ---@param isGroup boolean|nil
    local function InitializeButton(key, button, isGroup)
        if not button then
            return
        end
        local existing = buttonsByKey[key]
        if existing and existing.frame == button then
            return
        end

        if button.EnableMouse then
            button:EnableMouse(false)
        end
        HideNativeBorders(button)

        -- Flow layout anchors AuraGroup buttons automatically; only standalone AuraSlot
        -- buttons need manual anchoring inside initializeFrame.
        if not isGroup and container and button.ClearAllPoints and button.SetPoint then
            pcall(function()
                button:ClearAllPoints()
                button:SetPoint("BOTTOM", container, "BOTTOM", 0, 0)
            end)
        end

        local bgLeft = button:CreateTexture(nil, "BACKGROUND")
        SetHorizontalBlackGradient(bgLeft, 0, PRIMARY_BG_ALPHA)

        local bgRight = button:CreateTexture(nil, "BACKGROUND")
        SetHorizontalBlackGradient(bgRight, PRIMARY_BG_ALPHA, 0)

        local messageLabel = Widgets.CreateLabel(button, font)
        messageLabel:SetJustifyH("RIGHT")
        messageLabel:SetJustifyV("MIDDLE")
        messageLabel:SetWordWrap(false)

        local timerLabel = Widgets.CreateLabel(button, font)
        timerLabel:SetJustifyH("LEFT")
        timerLabel:SetJustifyV("MIDDLE")
        timerLabel:SetWordWrap(false)

        local visual = {
            frame = button,
            bgLeft = bgLeft,
            bgRight = bgRight,
            messageLabel = messageLabel,
            timerLabel = timerLabel,
            icon = button.Icon or button.icon,
            durationTextBound = false,
        }
        buttonsByKey[key] = visual

        local slot = slotsByKey[key]
        if slot then
            local _, fontPath, messageFontSize, timerFontSize, flags, fontColor = ResolveAppearance()
            LayoutVisual(visual, slot, fontPath, messageFontSize, timerFontSize, flags, fontColor, false)
            if slot.appendTimer ~= false and type(button.SetDurationText) == "function" then
                local ok = pcall(button.SetDurationText, button, timerLabel, GetDurationTextOptions())
                if ok then
                    visual.durationTextBound = true
                end
            end
            AttachPandemicPulse(button, timerLabel)
        end
    end

    ---@return Frame|nil
    local function EnsureContainer()
        if container then
            return container
        end
        if containerFailed then
            return nil
        end
        local aura = AuraApi()
        if aura and type(aura.EnsureLoaded) == "function" then
            aura.EnsureLoaded()
        end

        -- Parent to auraAnchor (whose parent is options.parent/UIParent, not hostFrame) so
        -- hiding hostFrame never hides active aura alerts, scale is inherited once without
        -- double-scaling, and auraAnchor:SetClipsChildren clips simultaneous overflow rows.
        local ok, created = pcall(CreateFrame, "AuraContainer", nil, auraAnchor, "CustomAuraContainerTemplate")
        if not ok or not created then
            containerFailed = true
            return nil
        end

        container = created
        container:SetFrameStrata("MEDIUM")
        if container.SetToplevel then
            container:SetToplevel(true)
        end
        if container.EnableMouse then
            container:EnableMouse(false)
        end
        container:SetSize(defaultWidth, defaultHeight)
        container:ClearAllPoints()
        container:SetPoint("BOTTOM", auraAnchor, "BOTTOM", 0, 0)

        if container.SetFlowLayoutAnchorPoint then
            pcall(container.SetFlowLayoutAnchorPoint, container, "BOTTOM")
        end
        local verticalAxis = GetFlowLayoutVerticalAxis()
        if verticalAxis ~= nil and container.SetFlowLayoutAxis then
            pcall(container.SetFlowLayoutAxis, container, verticalAxis)
        end
        if container.SetFlowLayoutGrowthDirection then
            pcall(container.SetFlowLayoutGrowthDirection, container, 1, 1)
        end
        if container.SetFlowLayoutMaximumLineSize then
            pcall(container.SetFlowLayoutMaximumLineSize, container, 9999)
        end
        if container.SetFlowLayoutPadding then
            pcall(container.SetFlowLayoutPadding, container, 0, 0, SLOT_SPACING, 0)
        end

        container:Hide()
        return container
    end

    local SyncSounds

    local function DeferSoundSyncUntilUnrestricted()
        pendingSoundSync = true
        if restrictionUnsub then
            return
        end
        local aura = AuraApi()
        if aura and type(aura.OnRestrictionChanged) == "function" then
            restrictionUnsub = aura.OnRestrictionChanged(function()
                if pendingSoundSync and (not aura.CanModifyAuraSounds or aura.CanModifyAuraSounds()) then
                    UnsubscribeRestriction()
                    SyncSounds()
                end
            end)
        end
    end

    SyncSounds = function()
        pendingSoundSync = false
        local aura = AuraApi()
        if not aura then
            UnsubscribeRestriction()
            return
        end
        local canModify = type(aura.CanModifyAuraSounds) ~= "function" or aura.CanModifyAuraSounds()
        local activeSpells = {}
        for i = 1, #slotOrder do
            local slot = slotsByKey[slotOrder[i]]
            if slot and slot.sound ~= nil then
                activeSpells[slot.spellID] = slot
            end
        end

        local deferred = false
        for spellID, soundID in pairs(registeredSounds) do
            if not activeSpells[spellID] then
                if not canModify then
                    deferred = true
                elseif type(aura.RemoveAuraSound) == "function" then
                    if aura.RemoveAuraSound(soundID) then
                        registeredSounds[spellID] = nil
                    else
                        deferred = true
                    end
                else
                    registeredSounds[spellID] = nil
                end
            end
        end

        for spellID, slot in pairs(activeSpells) do
            if registeredSounds[spellID] == nil then
                if not canModify then
                    deferred = true
                elseif type(aura.AddAuraSound) == "function" then
                    local soundID = aura.AddAuraSound(spellID, slot.sound, "player")
                    if soundID ~= nil then
                        registeredSounds[spellID] = soundID
                    else
                        deferred = true
                    end
                end
            end
        end

        if deferred then
            DeferSoundSyncUntilUnrestricted()
        else
            UnsubscribeRestriction()
        end
    end

    local function UpdatePreviewVisual()
        if not previewState or not previewVisible then
            return
        end
        local firstKey = slotOrder[1]
        local slot = firstKey and slotsByKey[firstKey] or nil
        if not slot then
            previewState.frame:Hide()
            return
        end
        local _, fontPath, messageFontSize, timerFontSize, flags, fontColor = ResolveAppearance()
        LayoutVisual(previewState, slot, fontPath, messageFontSize, timerFontSize, flags, fontColor, true)
        previewState.frame:Show()
    end

    local function SyncSlots()
        pendingSync = false
        UnsubscribeCombatLeave()

        if #slotOrder == 0 and not container then
            return
        end

        local target = EnsureContainer()
        if not target then
            return
        end

        for key, applied in pairs(appliedSlots) do
            if not slotsByKey[key] and applied.enabled then
                if applied.isGroup and target.SetAuraGroupEnabled then
                    pcall(target.SetAuraGroupEnabled, target, key, false)
                elseif not applied.isGroup and target.SetAuraSlotEnabled then
                    pcall(target.SetAuraSlotEnabled, target, key, false)
                end
                applied.enabled = false
            end
        end

        SyncSounds()

        local _, fontPath, messageFontSize, timerFontSize, flags, fontColor = ResolveAppearance()
        local maxWidth = defaultWidth
        local maxHeight = defaultHeight
        local useGroups = type(target.AddAuraGroup) == "function"

        for i = 1, #slotOrder do
            local key = slotOrder[i]
            local slot = slotsByKey[key]

            local applied = appliedSlots[key]
            if applied == nil then
                local sortMethod, sortDirection = GetSortOptions()
                if useGroups then
                    local ok = pcall(function()
                        target:AddAuraGroup(slot.key, slot.filter, {
                            maxFrameCount = 1,
                            candidateFilters = BuildCandidateFilters(slot.spellID),
                            sortMethod = sortMethod,
                            sortDirection = sortDirection,
                            initializeFrame = function(button)
                                InitializeButton(slot.key, button, true)
                            end,
                        })
                    end)
                    if ok then
                        appliedSlots[key] = {
                            spellID = slot.spellID,
                            filter = slot.filter,
                            enabled = true,
                            isGroup = true,
                        }
                    end
                else
                    local auraButton
                    local ok = pcall(function()
                        auraButton = target:AddAuraSlot(slot.key, slot.filter, {
                            candidateFilters = BuildCandidateFilters(slot.spellID),
                            sortMethod = sortMethod,
                            sortDirection = sortDirection,
                            initializeFrame = function(button)
                                InitializeButton(slot.key, button, false)
                            end,
                        })
                    end)
                    if ok then
                        if auraButton and not buttonsByKey[slot.key] then
                            InitializeButton(slot.key, auraButton, false)
                        end
                        appliedSlots[key] = {
                            spellID = slot.spellID,
                            filter = slot.filter,
                            enabled = true,
                            isGroup = false,
                        }
                    end
                end
            else
                if applied.filter ~= slot.filter then
                    if applied.isGroup and target.SetAuraGroupFilterString then
                        pcall(target.SetAuraGroupFilterString, target, key, slot.filter)
                    elseif not applied.isGroup and target.SetAuraSlotFilterString then
                        pcall(target.SetAuraSlotFilterString, target, key, slot.filter)
                    end
                    applied.filter = slot.filter
                end
                if applied.spellID ~= slot.spellID then
                    if applied.isGroup and target.SetAuraGroupCandidateFilters then
                        pcall(target.SetAuraGroupCandidateFilters, target, key, BuildCandidateFilters(slot.spellID))
                    elseif not applied.isGroup and target.SetAuraSlotCandidateFilters then
                        pcall(target.SetAuraSlotCandidateFilters, target, key, BuildCandidateFilters(slot.spellID))
                    end
                    applied.spellID = slot.spellID
                end
                if not applied.enabled then
                    if applied.isGroup and target.SetAuraGroupEnabled then
                        pcall(target.SetAuraGroupEnabled, target, key, true)
                        applied.enabled = true
                    elseif not applied.isGroup and target.SetAuraSlotEnabled then
                        pcall(target.SetAuraSlotEnabled, target, key, true)
                        applied.enabled = true
                    end
                end
                local visual = buttonsByKey[key]
                if visual then
                    local width, height =
                        LayoutVisual(visual, slot, fontPath, messageFontSize, timerFontSize, flags, fontColor, false)
                    if width > maxWidth then
                        maxWidth = width
                    end
                    if height > maxHeight then
                        maxHeight = height
                    end
                    if
                        slot.appendTimer ~= false
                        and not visual.durationTextBound
                        and type(visual.frame.SetDurationText) == "function"
                        and CanAccessObject(visual.frame)
                    then
                        local ok = pcall(
                            visual.frame.SetDurationText,
                            visual.frame,
                            visual.timerLabel,
                            GetDurationTextOptions()
                        )
                        if ok then
                            visual.durationTextBound = true
                        end
                    end
                end
            end
        end

        if not useGroups and CanAccessObject(target) then
            pcall(target.SetSize, target, maxWidth, maxHeight)
        end

        if #slotOrder > 0 then
            if target.SetUnit then
                pcall(target.SetUnit, target, "player")
            end
            if target.SetEnabled then
                pcall(target.SetEnabled, target, true)
            end
            for i = 1, #slotOrder do
                local key = slotOrder[i]
                local applied = appliedSlots[key]
                if applied then
                    if applied.isGroup and target.SetAuraGroupEnabled then
                        pcall(target.SetAuraGroupEnabled, target, key, true)
                        applied.enabled = true
                    elseif not applied.isGroup and target.SetAuraSlotEnabled then
                        pcall(target.SetAuraSlotEnabled, target, key, true)
                        applied.enabled = true
                    end
                end
            end
            target:Show()
            if target.UpdateAllAuras then
                pcall(target.UpdateAllAuras, target)
            end
        else
            if target.SetEnabled then
                pcall(target.SetEnabled, target, false)
            end
            target:Hide()
        end

        UpdatePreviewVisual()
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

    ---@return table
    local function EnsurePreview()
        if previewState then
            return previewState
        end
        local previewFrame = CreateFrame("Frame", nil, auraAnchor)
        previewFrame:ClearAllPoints()
        previewFrame:SetPoint("BOTTOM", auraAnchor, "BOTTOM", 0, 0)
        previewFrame:Hide()

        local bgLeft = previewFrame:CreateTexture(nil, "BACKGROUND")
        SetHorizontalBlackGradient(bgLeft, 0, PRIMARY_BG_ALPHA)

        local bgRight = previewFrame:CreateTexture(nil, "BACKGROUND")
        SetHorizontalBlackGradient(bgRight, PRIMARY_BG_ALPHA, 0)

        local messageLabel = Widgets.CreateLabel(previewFrame, font)
        messageLabel:SetJustifyH("RIGHT")
        messageLabel:SetJustifyV("MIDDLE")
        messageLabel:SetWordWrap(false)

        local timerLabel = Widgets.CreateLabel(previewFrame, font)
        timerLabel:SetJustifyH("LEFT")
        timerLabel:SetJustifyV("MIDDLE")
        timerLabel:SetWordWrap(false)

        previewState = {
            frame = previewFrame,
            bgLeft = bgLeft,
            bgRight = bgRight,
            messageLabel = messageLabel,
            timerLabel = timerLabel,
            icon = nil,
        }
        return previewState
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

        slotsByKey = nextByKey
        slotOrder = nextOrder

        if #slotOrder == 0 and not container then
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
        auraAnchor:SetSize(CLIP_WIDTH, PrimaryRowHeight(messageFontSize, timerFontSize) + 2)
        if auraAnchor.SetScale then
            auraAnchor:SetScale(scale)
        end
        for key, visual in pairs(buttonsByKey) do
            local slot = slotsByKey[key]
            if slot then
                LayoutVisual(visual, slot, fontPath, messageFontSize, timerFontSize, flags, fontColor, false)
            end
        end
        if previewState and previewVisible then
            UpdatePreviewVisual()
        end
    end

    function track:ShowPreview()
        if #slotOrder == 0 then
            previewVisible = false
            if previewState then
                previewState.frame:Hide()
            end
            return
        end
        previewVisible = true
        EnsurePreview()
        UpdatePreviewVisual()
    end

    function track:HidePreview()
        previewVisible = false
        if previewState then
            previewState.frame:Hide()
        end
    end

    ---@return boolean
    function track:HasSlots()
        return #slotOrder > 0
    end

    return track
end

Internal.CreateAuraTrack = CreateAuraTrack
