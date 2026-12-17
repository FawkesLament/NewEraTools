---AuraContainer creation, flow layout configuration, and group/slot sync adapters for CalloutMessage.
local _, ns = ...
local Internal = ns._CalloutMessageInternal

local SLOT_SPACING = Internal.SLOT_SPACING
local LayoutAuraButton = Internal.LayoutAuraButton
local BindAuraDurationText = Internal.BindAuraDurationText
local BindAuraApplicationCount = Internal.BindAuraApplicationCount

---@class CalloutMessageAppliedAuraSlot
---@field candidateFilters table
---@field filter string
---@field enabled boolean
---@field isGroup boolean

---@return table|nil
local function AuraApi()
    return ns.Api and ns.Api.Aura or nil
end

---@param sortMethod AuraSortMethod|nil
---@param sortDirection AuraSortDirection|nil
---@return unknown|nil sortMethod
---@return unknown|nil sortDirection
local function GetSortOptions(sortMethod, sortDirection)
    local aura = AuraApi()
    if not aura or type(aura.ResolveSort) ~= "function" then
        return nil, nil
    end
    local methodKey = sortMethod or (aura.SORT_METHOD and aura.SORT_METHOD.EXPIRATION) or "Expiration"
    local directionKey = sortDirection or (aura.SORT_DIRECTION and aura.SORT_DIRECTION.NORMAL) or "Normal"
    local ok, method, direction = pcall(aura.ResolveSort, methodKey, directionKey)
    if ok then
        return method, direction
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

---@param parentFrame Frame
---@param defaultWidth number
---@param defaultHeight number
---@return Frame|nil
local function CreateAuraContainer(parentFrame, defaultWidth, defaultHeight)
    local aura = AuraApi()
    if aura and type(aura.EnsureLoaded) == "function" then
        aura.EnsureLoaded()
    end

    local ok, created = pcall(CreateFrame, "AuraContainer", nil, parentFrame, "CustomAuraContainerTemplate")
    if not ok or not created then
        return nil
    end

    created:SetFrameStrata("MEDIUM")
    if created.SetToplevel then
        created:SetToplevel(true)
    end
    if created.EnableMouse then
        created:EnableMouse(false)
    end
    created:SetSize(defaultWidth, defaultHeight)
    created:ClearAllPoints()
    created:SetPoint("BOTTOM", parentFrame, "BOTTOM", 0, 0)

    if created.SetFlowLayoutAnchorPoint then
        pcall(created.SetFlowLayoutAnchorPoint, created, "BOTTOM")
    end
    local verticalAxis = GetFlowLayoutVerticalAxis()
    if verticalAxis ~= nil and created.SetFlowLayoutAxis then
        pcall(created.SetFlowLayoutAxis, created, verticalAxis)
    end
    if created.SetFlowLayoutGrowthDirection then
        pcall(created.SetFlowLayoutGrowthDirection, created, 1, 1)
    end
    if created.SetFlowLayoutMaximumLineSize then
        pcall(created.SetFlowLayoutMaximumLineSize, created, 9999)
    end
    if created.SetFlowLayoutPadding then
        pcall(created.SetFlowLayoutPadding, created, 0, 0, SLOT_SPACING, 0)
    end

    created:Hide()
    return created
end

---@param target Frame
---@param applied CalloutMessageAppliedAuraSlot|nil
---@param key string
---@param enabled boolean
local function SetSlotEnabled(target, applied, key, enabled)
    if not applied then
        return
    end
    if applied.isGroup and target.SetAuraGroupEnabled then
        pcall(target.SetAuraGroupEnabled, target, key, enabled)
        applied.enabled = enabled
    elseif not applied.isGroup and target.SetAuraSlotEnabled then
        pcall(target.SetAuraSlotEnabled, target, key, enabled)
        applied.enabled = enabled
    elseif not enabled then
        applied.enabled = false
    end
end

---@param target Frame
---@param enableSlots fun()|nil
local function ActivateContainer(target, enableSlots)
    if target.SetUnit then
        pcall(target.SetUnit, target, "player")
    end
    if target.SetEnabled then
        pcall(target.SetEnabled, target, true)
    end
    if enableSlots then
        enableSlots()
    end
    target:Show()
    if target.UpdateAllAuras then
        pcall(target.UpdateAllAuras, target)
    end
end

---@param target Frame
local function DeactivateContainer(target)
    if target.SetEnabled then
        pcall(target.SetEnabled, target, false)
    end
    target:Hide()
end

---@param target Frame
---@param key string
---@param slot CalloutMessageAuraSlot
---@param applied CalloutMessageAppliedAuraSlot|nil
---@param visual table|nil
---@param onInitializeButton fun(key: string, button: Frame, isGroup: boolean, ownerContainer: Frame)
---@param fontPath string
---@param messageFontSize number
---@param timerFontSize number
---@param flags string
---@param fontColor RgbColor
---@param defaultWidth number
---@param defaultHeight number
---@return CalloutMessageAppliedAuraSlot|nil
---@return number
---@return number
local function ApplySlotToContainer(
    target,
    key,
    slot,
    applied,
    visual,
    onInitializeButton,
    fontPath,
    messageFontSize,
    timerFontSize,
    flags,
    fontColor,
    defaultWidth,
    defaultHeight
)
    local useGroups = type(target.AddAuraGroup) == "function"
    local slotWidth = defaultWidth
    local slotHeight = defaultHeight

    if applied == nil then
        local sortMethod, sortDirection = GetSortOptions(slot.sortMethod, slot.sortDirection)
        if useGroups then
            local ok = pcall(function()
                target:AddAuraGroup(slot.key, slot.filter, {
                    maxFrameCount = 1,
                    candidateFilters = slot.candidateFilters,
                    sortMethod = sortMethod,
                    sortDirection = sortDirection,
                    initializeFrame = function(button)
                        onInitializeButton(slot.key, button, true, target)
                    end,
                })
            end)
            if ok then
                applied = {
                    candidateFilters = slot.candidateFilters,
                    filter = slot.filter,
                    enabled = true,
                    isGroup = true,
                }
            end
        else
            local auraButton
            local ok = pcall(function()
                auraButton = target:AddAuraSlot(slot.key, slot.filter, {
                    candidateFilters = slot.candidateFilters,
                    sortMethod = sortMethod,
                    sortDirection = sortDirection,
                    initializeFrame = function(button)
                        onInitializeButton(slot.key, button, false, target)
                    end,
                })
            end)
            if ok then
                if auraButton then
                    onInitializeButton(slot.key, auraButton, false, target)
                end
                applied = {
                    candidateFilters = slot.candidateFilters,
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
        if applied.candidateFilters ~= slot.candidateFilters then
            if applied.isGroup and target.SetAuraGroupCandidateFilters then
                pcall(target.SetAuraGroupCandidateFilters, target, key, slot.candidateFilters)
            elseif not applied.isGroup and target.SetAuraSlotCandidateFilters then
                pcall(target.SetAuraSlotCandidateFilters, target, key, slot.candidateFilters)
            end
            applied.candidateFilters = slot.candidateFilters
        end
        if not applied.enabled then
            SetSlotEnabled(target, applied, key, true)
        end
        if visual then
            slotWidth, slotHeight =
                LayoutAuraButton(visual, slot, fontPath, messageFontSize, timerFontSize, flags, fontColor)
            BindAuraDurationText(visual, slot)
            BindAuraApplicationCount(visual, slot)
        end
    end

    return applied, slotWidth, slotHeight
end

Internal.CreateAuraContainer = CreateAuraContainer
Internal.SetAuraContainerSlotEnabled = SetSlotEnabled
Internal.ActivateAuraContainer = ActivateContainer
Internal.DeactivateAuraContainer = DeactivateContainer
Internal.ApplyAuraSlotToContainer = ApplySlotToContainer
