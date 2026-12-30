---Declarative raid/party AuraContainer highlight rule management for RaidFrameHighlight.
local _, ns = ...

local Aura = ns.Api.Aura
local Combat = ns.Api.Combat
local Group = ns.Api.Group
local Timer = ns.Api.Timer
local FrameHighlight = ns.FrameHighlight
local Internal = ns._RaidFrameHighlightInternal

local DEFAULT_BASE_STYLE = Internal.DEFAULT_BASE_STYLE
local RAID_UNITS = Internal.RAID_UNITS
local PARTY_UNITS = Internal.PARTY_UNITS
local CopyColor = Internal.CopyColor
local ParseHighlightOptions = Internal.ParseHighlightOptions
local ResolveBaseStyle = Internal.ResolveBaseStyle
local MergeStyleFields = Internal.MergeStyleFields
local IsUnitActiveInCurrentGroup = Internal.IsUnitActiveInCurrentGroup
local EnsureInitialized = Internal.EnsureInitialized
local FrameTracker = Internal.FrameTracker

local DEFAULT_AURA_FRAME_LEVEL_OFFSET = 15
local AURA_CONTAINER_TEMPLATE = "CustomAuraContainerTemplate"
local AURA_BUTTON_DEFAULT_REGIONS = {
    "Icon",
    "icon",
    "Border",
    "DebuffBorder",
    "Overlay",
    "Count",
    "Cooldown",
    "Duration",
    "Stealable",
    "Symbol",
}

---@class PooledAuraContainerSlot
---@field button Frame|nil
---@field onInit (fun(auraButton: Frame))|nil

---@class PooledAuraContainerEntry
---@field host Frame
---@field container Frame
---@field unit string
---@field slots table<string, PooledAuraContainerSlot>

---@class RaidFrameHighlightAuraUnitEntry
---@field rule RaidFrameHighlightAuraRule
---@field unit string
---@field host Frame
---@field container Frame
---@field pooledEntry PooledAuraContainerEntry
---@field auraButton Frame|nil
---@field handle FrameHighlightHandle|nil
---@field anchorFrame Frame|nil
---@field released boolean

---@class RaidFrameHighlightAuraRule
---@field key string
---@field color { r: number, g: number, b: number }|nil
---@field priority number
---@field styleOverride table|nil
---@field includeParty boolean
---@field visible boolean
---@field userInitializeFrame (fun(auraButton: Frame))|nil
---@field units table<string, RaidFrameHighlightAuraUnitEntry>

-- Declarative AuraContainer rules indexed by ruleKey.
---@type table<string, RaidFrameHighlightAuraRule>
local auraRules = {}
-- Weak-keyed reverse map of hostFrame -> set of anchored declarative unit entries.
---@type table<Frame, table<RaidFrameHighlightAuraUnitEntry, boolean>>
local auraHandlesByFrame = setmetatable({}, { __mode = "k" })
---@class PendingAuraContainerCleanup
---@field container Frame|nil
---@field slotKey string
---@field pooledEntry PooledAuraContainerEntry|nil
---@field handle FrameHighlightHandle|nil

-- Deferred container disables queued when UnbindAuraRule runs during combat lockdown.
---@type PendingAuraContainerCleanup[]
local pendingContainerCleanups = {}
-- Reusable host + AuraContainer pool indexed by unit so rebinding never leaks frames.
---@type table<string, PooledAuraContainerEntry[]>
local containerPoolByUnit = {}
-- Pending delayed-unbind timers indexed by ruleKey.
---@type table<string, table>
local pendingUnbindTimers = {}
-- Deferred anchor/style sync flags set when AuraContainer slots deny tainted access during secret auras.
local pendingAuraSync = false
local pendingStyleRefresh = false

local AuraRuleManager = {}
local SyncAllAuraRules
local RefreshAllAuraRuleStyles

---@param object table|nil
---@return boolean
local function CanAccessAuraObject(object)
    if type(object) ~= "table" then
        return false
    end
    if Aura and type(Aura.CanAccessObject) == "function" then
        return Aura.CanAccessObject(object)
    end
    return true
end

---@param value any
---@param seen table<table, table>|nil
---@return any
local function DeepCopyValue(value, seen)
    if type(value) ~= "table" then
        return value
    end
    seen = seen or {}
    if seen[value] then
        return seen[value]
    end
    local copy = {}
    seen[value] = copy
    for k, v in pairs(value) do
        copy[DeepCopyValue(k, seen)] = DeepCopyValue(v, seen)
    end
    return copy
end

---@return boolean
local function IsCombatLockedDown()
    return Combat ~= nil and type(Combat.IsLockedDown) == "function" and Combat.IsLockedDown() == true
end

---@param rule RaidFrameHighlightAuraRule
---@return table
local function BuildAuraRuleStyle(rule)
    local merged = {
        color = CopyColor(DEFAULT_BASE_STYLE.color),
        thickness = DEFAULT_BASE_STYLE.thickness,
        inset = DEFAULT_BASE_STYLE.inset,
        shadowAlpha = DEFAULT_BASE_STYLE.shadowAlpha,
        cycleDuration = DEFAULT_BASE_STYLE.cycleDuration,
        cornerAccents = DEFAULT_BASE_STYLE.cornerAccents,
        ignoreRangeAlpha = DEFAULT_BASE_STYLE.ignoreRangeAlpha,
        frameLevelOffset = DEFAULT_AURA_FRAME_LEVEL_OFFSET + rule.priority,
    }
    MergeStyleFields(merged, ResolveBaseStyle())
    merged.frameLevelOffset = DEFAULT_AURA_FRAME_LEVEL_OFFSET + rule.priority
    MergeStyleFields(merged, rule.styleOverride)
    if rule.color then
        merged.color = CopyColor(rule.color)
    end
    return merged
end

---@param frame Frame
---@param shown boolean
local function SetFrameShown(frame, shown)
    if not frame then
        return
    end
    if frame.SetShown then
        frame:SetShown(shown)
    elseif shown and frame.Show then
        frame:Show()
    elseif not shown and frame.Hide then
        frame:Hide()
    end
end

---@param unitEntry RaidFrameHighlightAuraUnitEntry
local function UntrackAuraEntryAnchor(unitEntry)
    local oldFrame = unitEntry.anchorFrame
    if not oldFrame then
        return
    end
    unitEntry.anchorFrame = nil
    local entries = auraHandlesByFrame[oldFrame]
    if entries then
        entries[unitEntry] = nil
        if next(entries) == nil then
            auraHandlesByFrame[oldFrame] = nil
        end
    end
end

---@param unitEntry RaidFrameHighlightAuraUnitEntry
---@param newFrame Frame|nil
local function SetAuraEntryAnchor(unitEntry, newFrame)
    local handle = unitEntry.handle
    if not handle then
        UntrackAuraEntryAnchor(unitEntry)
        return
    end
    if unitEntry.anchorFrame == newFrame then
        return
    end
    if handle:SetAnchor(newFrame) == false then
        pendingAuraSync = true
        return
    end
    UntrackAuraEntryAnchor(unitEntry)
    if newFrame then
        unitEntry.anchorFrame = newFrame
        local entries = auraHandlesByFrame[newFrame]
        if not entries then
            entries = {}
            auraHandlesByFrame[newFrame] = entries
        end
        entries[unitEntry] = true
    end
end

---@param auraButton Frame
local function CleanAuraButton(auraButton)
    if auraButton.EnableMouse then
        pcall(auraButton.EnableMouse, auraButton, false)
    end
    for i = 1, #AURA_BUTTON_DEFAULT_REGIONS do
        local region = auraButton[AURA_BUTTON_DEFAULT_REGIONS[i]]
        if region then
            if region.Hide then
                pcall(region.Hide, region)
            elseif region.SetAlpha then
                pcall(region.SetAlpha, region, 0)
            end
        end
    end
end

---@param container Frame|nil
---@param slotKey string
---@param pooledEntry PooledAuraContainerEntry|nil
local function DisableAuraContainer(container, slotKey, pooledEntry)
    if pooledEntry and pooledEntry.slots then
        local slotState = pooledEntry.slots[slotKey]
        if slotState then
            slotState.onInit = nil
        end
    end
    if not container then
        return
    end
    pcall(function()
        if container.SetAuraSlotEnabled then
            container:SetAuraSlotEnabled(slotKey, false)
        end
        if container.RemoveAuraSlot then
            container:RemoveAuraSlot(slotKey)
            if pooledEntry and pooledEntry.slots then
                pooledEntry.slots[slotKey] = nil
            end
        end
        if container.SetEnabled then
            container:SetEnabled(false)
        end
        if container.Hide then
            container:Hide()
        end
    end)
end

---@param entry PooledAuraContainerEntry|nil
local function ReturnPooledContainer(entry)
    if not entry then
        return
    end
    local pool = containerPoolByUnit[entry.unit]
    if not pool then
        pool = {}
        containerPoolByUnit[entry.unit] = pool
    end
    pool[#pool + 1] = entry
end

---@param unit string
---@return PooledAuraContainerEntry|nil
local function AcquirePooledContainer(unit)
    local pool = containerPoolByUnit[unit]
    if pool and #pool > 0 then
        local entry = pool[#pool]
        pool[#pool] = nil
        return entry
    end
    local host = CreateFrame("Frame", nil, UIParent)
    if not host then
        return nil
    end
    if host.EnableMouse then
        host:EnableMouse(false)
    end
    if host.SetSize then
        host:SetSize(1, 1)
    end
    if host.SetPoint and UIParent then
        host:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    end

    local ok, container = pcall(CreateFrame, "AuraContainer", nil, host, AURA_CONTAINER_TEMPLATE)
    if not ok or not container then
        SetFrameShown(host, false)
        return nil
    end
    if container.EnableMouse then
        pcall(container.EnableMouse, container, false)
    end
    if container.SetAllPoints then
        pcall(container.SetAllPoints, container, host)
    end

    return {
        host = host,
        container = container,
        unit = unit,
        slots = {},
    }
end

local function DrainPendingContainerCleanups()
    if IsCombatLockedDown() then
        return
    end
    if #pendingContainerCleanups > 0 then
        local items = pendingContainerCleanups
        pendingContainerCleanups = {}
        for i = 1, #items do
            local item = items[i]
            if item.handle then
                item.handle:Release()
            end
            DisableAuraContainer(item.container, item.slotKey, item.pooledEntry)
            ReturnPooledContainer(item.pooledEntry)
        end
    end
    if pendingAuraSync then
        pendingAuraSync = false
        SyncAllAuraRules()
    end
    if pendingStyleRefresh then
        pendingStyleRefresh = false
        RefreshAllAuraRuleStyles()
    end
end

---@param rule RaidFrameHighlightAuraRule
---@param unitEntry RaidFrameHighlightAuraUnitEntry
---@param auraButton Frame
local function AttachToAuraButton(rule, unitEntry, auraButton)
    if unitEntry.released or not auraButton then
        return
    end
    if unitEntry.handle and unitEntry.auraButton == auraButton then
        return
    end
    if unitEntry.handle then
        UntrackAuraEntryAnchor(unitEntry)
        unitEntry.handle:Release()
        unitEntry.handle = nil
    end

    unitEntry.auraButton = auraButton
    CleanAuraButton(auraButton)

    local hostFrame = nil
    if IsUnitActiveInCurrentGroup(rule.includeParty, unitEntry.unit) then
        hostFrame = FrameTracker.GetUnitFrame(unitEntry.unit)
    end

    local handle = FrameHighlight.Attach(auraButton, hostFrame, BuildAuraRuleStyle(rule))
    unitEntry.handle = handle
    if handle and hostFrame and handle:GetAnchor() == hostFrame then
        unitEntry.anchorFrame = hostFrame
        local entries = auraHandlesByFrame[hostFrame]
        if not entries then
            entries = {}
            auraHandlesByFrame[hostFrame] = entries
        end
        entries[unitEntry] = true
    end

    if rule.userInitializeFrame then
        pcall(rule.userInitializeFrame, auraButton)
    end
end

---@param rule RaidFrameHighlightAuraRule
---@param unitEntry RaidFrameHighlightAuraUnitEntry
---@param inRaid boolean
---@param raidMemberCount integer|nil
local function SyncAuraUnitActivation(rule, unitEntry, inRaid, raidMemberCount)
    local isActive = IsUnitActiveInCurrentGroup(rule.includeParty, unitEntry.unit, inRaid, raidMemberCount)
    if isActive then
        SetFrameShown(unitEntry.host, rule.visible)
        if unitEntry.handle then
            local hostFrame = FrameTracker.GetUnitFrame(unitEntry.unit)
            SetAuraEntryAnchor(unitEntry, hostFrame)
        end
    else
        if unitEntry.handle then
            SetAuraEntryAnchor(unitEntry, nil)
        end
        SetFrameShown(unitEntry.host, false)
    end
end

SyncAllAuraRules = function()
    if next(auraRules) == nil then
        return
    end
    local inRaid = Group.IsInRaid() == true
    local raidMemberCount = inRaid and (Group.GetNumMembers() or 0) or 0
    for _, rule in pairs(auraRules) do
        for _, unitEntry in pairs(rule.units) do
            SyncAuraUnitActivation(rule, unitEntry, inRaid, raidMemberCount)
        end
    end
end

---@param unit string|nil
---@param excludedFrame Frame|nil
local function ReanchorAuraRulesForUnit(unit, excludedFrame)
    if not unit or next(auraRules) == nil then
        return
    end
    local inRaid = Group.IsInRaid() == true
    for _, rule in pairs(auraRules) do
        local unitEntry = rule.units[unit]
        if unitEntry and unitEntry.handle then
            if IsUnitActiveInCurrentGroup(rule.includeParty, unit, inRaid) then
                local targetFrame = FrameTracker.GetUnitFrame(unit)
                if excludedFrame and targetFrame == excludedFrame then
                    targetFrame = nil
                end
                SetAuraEntryAnchor(unitEntry, targetFrame)
            else
                SetAuraEntryAnchor(unitEntry, nil)
            end
        end
    end
end

---@param frame Frame|nil
---@param unit string|nil
---@param oldUnit string|nil
local function ReanchorAuraRulesForFrameUpdate(frame, unit, oldUnit)
    if next(auraRules) == nil then
        return
    end
    local inRaid = Group.IsInRaid() == true
    local anchoredSet = frame and auraHandlesByFrame[frame] or nil
    if anchoredSet then
        local toUpdate = {}
        for unitEntry in pairs(anchoredSet) do
            if unitEntry.unit ~= unit then
                toUpdate[#toUpdate + 1] = unitEntry
            end
        end
        for i = 1, #toUpdate do
            local unitEntry = toUpdate[i]
            SetAuraEntryAnchor(unitEntry, nil)
            if IsUnitActiveInCurrentGroup(unitEntry.rule.includeParty, unitEntry.unit, inRaid) then
                local newFrame = FrameTracker.GetUnitFrame(unitEntry.unit)
                if newFrame and newFrame ~= frame then
                    SetAuraEntryAnchor(unitEntry, newFrame)
                end
            end
        end
    end

    if oldUnit and oldUnit ~= unit then
        ReanchorAuraRulesForUnit(oldUnit, frame)
    end
    if unit then
        ReanchorAuraRulesForUnit(unit, nil)
    end
end

---@param frame Frame|nil
---@param unit string|nil
local function ReanchorAuraRulesForFrameRemoved(frame, unit)
    if next(auraRules) == nil then
        return
    end
    local inRaid = Group.IsInRaid() == true
    local anchoredSet = frame and auraHandlesByFrame[frame] or nil
    if anchoredSet then
        local detached = {}
        for unitEntry in pairs(anchoredSet) do
            detached[#detached + 1] = unitEntry
        end
        for i = 1, #detached do
            local unitEntry = detached[i]
            SetAuraEntryAnchor(unitEntry, nil)
            if IsUnitActiveInCurrentGroup(unitEntry.rule.includeParty, unitEntry.unit, inRaid) then
                local newFrame = FrameTracker.GetUnitFrame(unitEntry.unit)
                if newFrame and newFrame ~= frame then
                    SetAuraEntryAnchor(unitEntry, newFrame)
                end
            end
        end
    end

    if unit then
        ReanchorAuraRulesForUnit(unit, frame)
    end
end

RefreshAllAuraRuleStyles = function()
    for _, rule in pairs(auraRules) do
        local merged = BuildAuraRuleStyle(rule)
        for _, unitEntry in pairs(rule.units) do
            if unitEntry.handle and unitEntry.handle:UpdateStyle(merged) == false then
                pendingStyleRefresh = true
            end
        end
    end
end

---@param slotConfig table
---@return unknown|nil sortMethod
---@return unknown|nil sortDirection
local function ResolveAuraSort(slotConfig)
    local rawMethod = slotConfig.sortMethod
    local rawDirection = slotConfig.sortDirection
    if rawMethod ~= nil and type(rawMethod) ~= "string" and rawDirection ~= nil and type(rawDirection) ~= "string" then
        return rawMethod, rawDirection
    end

    local resolvedMethod = rawMethod
    local resolvedDirection = rawDirection
    if Aura and type(Aura.ResolveSort) == "function" then
        local methodKey = type(rawMethod) == "string" and rawMethod
            or (Aura.SORT_METHOD and Aura.SORT_METHOD.EXPIRATION)
            or "Expiration"
        local directionKey = type(rawDirection) == "string" and rawDirection
            or (Aura.SORT_DIRECTION and Aura.SORT_DIRECTION.NORMAL)
            or "Normal"
        local ok, m, d = pcall(Aura.ResolveSort, methodKey, directionKey)
        if ok then
            if rawMethod == nil or type(rawMethod) == "string" then
                resolvedMethod = m
            end
            if rawDirection == nil or type(rawDirection) == "string" then
                resolvedDirection = d
            end
        end
    end
    return resolvedMethod, resolvedDirection
end

---@param slotConfig table
---@param filterString string
---@param onInit fun(auraButton: Frame)
---@return table
local function BuildUnitSlotConfig(slotConfig, filterString, onInit)
    local cfg = {}
    for k, v in pairs(slotConfig) do
        if
            k ~= "filter"
            and k ~= "initializeFrame"
            and k ~= "candidateFilters"
            and k ~= "sortMethod"
            and k ~= "sortDirection"
        then
            cfg[k] = v
        end
    end
    cfg.filterString = filterString
    if type(slotConfig.candidateFilters) == "table" then
        cfg.candidateFilters = DeepCopyValue(slotConfig.candidateFilters)
    end
    local sortMethod, sortDirection = ResolveAuraSort(slotConfig)
    if sortMethod ~= nil then
        cfg.sortMethod = sortMethod
    end
    if sortDirection ~= nil then
        cfg.sortDirection = sortDirection
    end
    cfg.initializeFrame = onInit
    return cfg
end

---@param ruleKey string
local function CancelPendingUnbindTimer(ruleKey)
    local timer = pendingUnbindTimers[ruleKey]
    if not timer then
        return
    end
    pendingUnbindTimers[ruleKey] = nil
    timer:Cancel()
end

---Binds a declarative AuraContainer highlight rule across all raid (and optional party/solo) units.
---Replaces any existing rule with the same `ruleKey`.
---@param ruleKey string
---@param slotConfig table
---@param options table|nil
---@return boolean
function AuraRuleManager.BindAuraRule(ruleKey, slotConfig, options)
    if type(ruleKey) ~= "string" or ruleKey == "" or type(slotConfig) ~= "table" then
        return false
    end
    if type(CreateFrame) ~= "function" then
        return false
    end

    CancelPendingUnbindTimer(ruleKey)
    if auraRules[ruleKey] then
        AuraRuleManager.UnbindAuraRule(ruleKey)
    end

    EnsureInitialized()
    if Aura and type(Aura.EnsureLoaded) == "function" then
        Aura.EnsureLoaded()
    end

    local color, priority, styleOverride = ParseHighlightOptions(options)
    local includeParty = true
    local visible = true
    if type(options) == "table" then
        if options.includeParty == false then
            includeParty = false
        end
        if options.visible == false then
            visible = false
        end
    end
    local filterString = slotConfig.filter or slotConfig.filterString or (Aura and Aura.FILTER_HARMFUL) or "HARMFUL"

    ---@type RaidFrameHighlightAuraRule
    local rule = {
        key = ruleKey,
        color = color,
        priority = priority,
        styleOverride = styleOverride,
        includeParty = includeParty,
        visible = visible,
        userInitializeFrame = type(slotConfig.initializeFrame) == "function" and slotConfig.initializeFrame or nil,
        units = {},
    }

    local unitList = {}
    for i = 1, #RAID_UNITS do
        unitList[#unitList + 1] = RAID_UNITS[i]
    end
    if includeParty then
        for i = 1, #PARTY_UNITS do
            unitList[#unitList + 1] = PARTY_UNITS[i]
        end
    end

    local inRaid = Group.IsInRaid() == true
    local raidMemberCount = inRaid and (Group.GetNumMembers() or 0) or 0
    local createdCount = 0

    for i = 1, #unitList do
        local unit = unitList[i]
        local pooledEntry = AcquirePooledContainer(unit)
        if pooledEntry then
            local host = pooledEntry.host
            local container = pooledEntry.container

            ---@type RaidFrameHighlightAuraUnitEntry
            local unitEntry = {
                rule = rule,
                unit = unit,
                host = host,
                container = container,
                pooledEntry = pooledEntry,
                auraButton = nil,
                handle = nil,
                anchorFrame = nil,
                released = false,
            }
            rule.units[unit] = unitEntry

            local existingSlot = pooledEntry.slots[ruleKey]
            local auraButton = nil
            local configured

            if existingSlot then
                existingSlot.onInit = function(button)
                    existingSlot.button = button
                    AttachToAuraButton(rule, unitEntry, button)
                end
                local unitSlotConfig = BuildUnitSlotConfig(slotConfig, filterString, existingSlot.onInit)
                configured = pcall(function()
                    if container.SetAuraSlotFilterString then
                        container:SetAuraSlotFilterString(ruleKey, filterString)
                    end
                    if container.SetAuraSlotCandidateFilters then
                        container:SetAuraSlotCandidateFilters(ruleKey, unitSlotConfig.candidateFilters)
                    end
                    if unitSlotConfig.sortMethod ~= nil and container.SetAuraSlotSortMethod then
                        container:SetAuraSlotSortMethod(ruleKey, unitSlotConfig.sortMethod)
                    end
                    if unitSlotConfig.sortDirection ~= nil and container.SetAuraSlotSortDirection then
                        container:SetAuraSlotSortDirection(ruleKey, unitSlotConfig.sortDirection)
                    end
                end)
                auraButton = existingSlot.button
            else
                ---@type PooledAuraContainerSlot
                local slotState = {
                    button = nil,
                    onInit = nil,
                }
                slotState.onInit = function(button)
                    slotState.button = button
                    AttachToAuraButton(rule, unitEntry, button)
                end
                local unitSlotConfig = BuildUnitSlotConfig(slotConfig, filterString, function(button)
                    slotState.button = button
                    if slotState.onInit then
                        slotState.onInit(button)
                    end
                end)
                configured = pcall(function()
                    auraButton = container:AddAuraSlot(ruleKey, filterString, unitSlotConfig)
                end)
                if configured then
                    if auraButton then
                        slotState.button = auraButton
                    end
                    pooledEntry.slots[ruleKey] = slotState
                end
            end

            if configured then
                if auraButton and not unitEntry.handle then
                    AttachToAuraButton(rule, unitEntry, auraButton)
                end
                pcall(function()
                    if container.SetUnit then
                        container:SetUnit(unit)
                    end
                    if container.SetAuraSlotEnabled then
                        container:SetAuraSlotEnabled(ruleKey, true)
                    end
                    if container.SetEnabled then
                        container:SetEnabled(true)
                    end
                    if container.Show then
                        container:Show()
                    end
                    if container.UpdateAllAuras then
                        container:UpdateAllAuras()
                    end
                end)
                SyncAuraUnitActivation(rule, unitEntry, inRaid, raidMemberCount)
                createdCount = createdCount + 1
            else
                rule.units[unit] = nil
                unitEntry.released = true
                if unitEntry.handle then
                    UntrackAuraEntryAnchor(unitEntry)
                    unitEntry.handle:Release()
                    unitEntry.handle = nil
                end
                DisableAuraContainer(container, ruleKey, pooledEntry)
                SetFrameShown(host, false)
                ReturnPooledContainer(pooledEntry)
            end
        end
    end

    if createdCount == 0 then
        return false
    end

    auraRules[ruleKey] = rule
    return true
end

---Cancels a scheduled delayed unbind for `ruleKey` so the existing bound rule stays active.
---@param ruleKey string
function AuraRuleManager.CancelAuraRuleUnbind(ruleKey)
    if type(ruleKey) ~= "string" or ruleKey == "" then
        return
    end
    CancelPendingUnbindTimer(ruleKey)
end

---Unbinds a declarative AuraContainer highlight rule, releasing all handles and disabling its containers.
---When `options.delay` (> 0) is provided, hides the rule immediately and defers unbinding until the delay elapses.
---@param ruleKey string
---@param options { delay?: number }|nil
function AuraRuleManager.UnbindAuraRule(ruleKey, options)
    if type(ruleKey) ~= "string" or ruleKey == "" then
        return
    end
    local rule = auraRules[ruleKey]
    if not rule then
        CancelPendingUnbindTimer(ruleKey)
        return
    end

    local delay = type(options) == "table" and tonumber(options.delay) or nil
    if delay and delay > 0 then
        AuraRuleManager.SetAuraRuleVisible(ruleKey, false)
        if not pendingUnbindTimers[ruleKey] then
            pendingUnbindTimers[ruleKey] = Timer.NewTimer(delay, function()
                pendingUnbindTimers[ruleKey] = nil
                AuraRuleManager.UnbindAuraRule(ruleKey)
            end)
        end
        return
    end

    CancelPendingUnbindTimer(ruleKey)
    auraRules[ruleKey] = nil

    local inCombat = IsCombatLockedDown()
    for _, unitEntry in pairs(rule.units) do
        unitEntry.released = true
        local deferredHandle = nil
        if unitEntry.handle then
            UntrackAuraEntryAnchor(unitEntry)
            if unitEntry.auraButton and not CanAccessAuraObject(unitEntry.auraButton) then
                deferredHandle = unitEntry.handle
            else
                unitEntry.handle:Release()
            end
            unitEntry.handle = nil
        end
        SetFrameShown(unitEntry.host, false)
        if unitEntry.container then
            if inCombat or deferredHandle ~= nil then
                pendingContainerCleanups[#pendingContainerCleanups + 1] = {
                    container = unitEntry.container,
                    slotKey = ruleKey,
                    pooledEntry = unitEntry.pooledEntry,
                    handle = deferredHandle,
                }
            else
                DisableAuraContainer(unitEntry.container, ruleKey, unitEntry.pooledEntry)
                ReturnPooledContainer(unitEntry.pooledEntry)
            end
        elseif deferredHandle then
            pendingContainerCleanups[#pendingContainerCleanups + 1] = {
                container = nil,
                slotKey = ruleKey,
                pooledEntry = nil,
                handle = deferredHandle,
            }
        end
    end
end

---Unbinds all registered declarative AuraContainer highlight rules.
function AuraRuleManager.ClearAllAuraRules()
    local keys = {}
    for ruleKey in pairs(auraRules) do
        keys[#keys + 1] = ruleKey
    end
    for i = 1, #keys do
        AuraRuleManager.UnbindAuraRule(keys[i])
    end
end

---Returns whether a declarative AuraContainer highlight rule is currently bound under `ruleKey`.
---@param ruleKey string|nil
---@return boolean
function AuraRuleManager.HasAuraRule(ruleKey)
    return type(ruleKey) == "string" and auraRules[ruleKey] ~= nil
end

---Shows or hides a bound declarative AuraContainer highlight rule without unbinding it (combat-safe).
---@param ruleKey string
---@param visible boolean
function AuraRuleManager.SetAuraRuleVisible(ruleKey, visible)
    if type(ruleKey) ~= "string" or ruleKey == "" then
        return
    end
    local rule = auraRules[ruleKey]
    if not rule then
        return
    end
    local nextVisible = visible == true
    if rule.visible == nextVisible then
        return
    end
    rule.visible = nextVisible
    local inRaid = Group.IsInRaid() == true
    local raidMemberCount = inRaid and (Group.GetNumMembers() or 0) or 0
    for _, unitEntry in pairs(rule.units) do
        SyncAuraUnitActivation(rule, unitEntry, inRaid, raidMemberCount)
    end
end

---Updates the override color of a bound declarative AuraContainer highlight rule in place (pass nil for global default).
---@param ruleKey string
---@param color { r: number, g: number, b: number }|nil
function AuraRuleManager.SetAuraRuleColor(ruleKey, color)
    if type(ruleKey) ~= "string" or ruleKey == "" then
        return
    end
    local rule = auraRules[ruleKey]
    if not rule then
        return
    end
    rule.color = CopyColor(color)
    local merged = BuildAuraRuleStyle(rule)
    for _, unitEntry in pairs(rule.units) do
        if unitEntry.handle and unitEntry.handle:UpdateStyle(merged) == false then
            pendingStyleRefresh = true
        end
    end
end

Internal.OnFrameUnitAdded(function(unit)
    if unit then
        ReanchorAuraRulesForUnit(unit, nil)
    end
end)
Internal.OnFrameUnitUpdate(ReanchorAuraRulesForFrameUpdate)
Internal.OnFrameUnitRemoved(ReanchorAuraRulesForFrameRemoved)
Internal.OnRosterSync(SyncAllAuraRules)
Internal.OnCombatLeave(DrainPendingContainerCleanups)
Internal.OnStyleRefresh(RefreshAllAuraRuleStyles)

Internal.AuraRuleManager = AuraRuleManager
