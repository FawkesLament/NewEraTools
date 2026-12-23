---Per-row AuraContainer creation, slot configuration, native progress binding, and lifecycle for DebuffMonitor.
local _, ns = ...

local Internal = ns._DebuffMonitorInternal
local Constants = Internal.Constants
local Row = Internal.Row

local DISPLAY_DURATION = Constants.DISPLAY_DURATION
local DISPLAY_STACKS = Constants.DISPLAY_STACKS
local DEFAULT_MAX_STACKS = Constants.DEFAULT_MAX_STACKS

local AuraBinding = {}

---@param row DebuffMonitorRow
---@return number
local function GetMinTextLevel(row)
    local level = 0
    if row.container and row.container.GetFrameLevel then
        level = math.max(level, row.container:GetFrameLevel() or 0)
    end
    if row.auraButton and row.auraButton.GetFrameLevel then
        level = math.max(level, row.auraButton:GetFrameLevel() or 0)
    end
    return level
end

---@param container Frame|nil
---@return boolean
local function CanConfigureAura(container)
    local Combat = ns.Api.Combat
    if Combat and Combat.IsLockedDown and Combat.IsLockedDown() then
        return false
    end
    if container and container.CanChangeProtectedState and not container:CanChangeProtectedState() then
        return false
    end
    return true
end

---@param config DebuffMonitorConfig
---@return boolean
local function CanCreateContainer(config)
    local Aura = ns.Api.Aura
    if not Aura then
        return false
    end
    if config.displayMode == DISPLAY_DURATION then
        return Aura.IsSupported and Aura.IsSupported()
    end
    if Aura.HasSort and Aura.HasSort(Aura.SORT_METHOD.EXPIRATION_ONLY, Aura.SORT_DIRECTION.REVERSE) then
        return true
    end
    return Aura.IsSupported and Aura.IsSupported()
end

---@param config DebuffMonitorConfig
---@return unknown|nil
---@return unknown|nil
local function SortPair(config)
    local Aura = ns.Api.Aura
    if not Aura or type(Aura.ResolveSort) ~= "function" then
        return nil, nil
    end
    if config.displayMode == DISPLAY_DURATION then
        return Aura.ResolveSort(Aura.SORT_METHOD.EXPIRATION, Aura.SORT_DIRECTION.NORMAL)
    end
    if Aura.HasSort and Aura.HasSort(Aura.SORT_METHOD.EXPIRATION_ONLY, Aura.SORT_DIRECTION.REVERSE) then
        return Aura.ResolveSort(Aura.SORT_METHOD.EXPIRATION_ONLY, Aura.SORT_DIRECTION.REVERSE)
    end
    return Aura.ResolveSort(Aura.SORT_METHOD.EXPIRATION, Aura.SORT_DIRECTION.NORMAL)
end

---@param config DebuffMonitorConfig
---@return table
local function CandidateFilters(config)
    if type(config.candidateFilters) == "table" then
        return config.candidateFilters
    end
    local filters = {
        isFromPlayerOrPlayerPet = false,
        isBossOrRoleAura = false,
    }
    local Aura = ns.Api.Aura
    if config.spellId and Aura and Aura.BuildIncludeSpellFilters then
        local include = Aura.BuildIncludeSpellFilters(config.spellId)
        if include and include.includeSpellIDs then
            filters.includeSpellIDs = include.includeSpellIDs
        end
    end
    return filters
end

---@param row DebuffMonitorRow
---@param config DebuffMonitorConfig
local function BindNativeProgress(row, config)
    local button = row.auraButton
    local Aura = ns.Api.Aura
    if not button or not Aura then
        return
    end
    local liveStackText = Row.EnsureLiveStackText(row)
    if config.displayMode == DISPLAY_DURATION then
        if not row.durationTextBound and button.SetDurationText then
            local bound = pcall(function()
                button:SetDurationText(
                    liveStackText,
                    Aura.GetDurationTextOptions and Aura.GetDurationTextOptions() or {}
                )
            end)
            if bound then
                row.durationTextBound = true
            end
        end
        if row.barBoundMode ~= DISPLAY_DURATION and button.SetDurationBar then
            local bound = pcall(function()
                button:SetDurationBar(row.bar, Aura.GetDurationBarOptions and Aura.GetDurationBarOptions() or {})
            end)
            if bound then
                row.barBoundMode = DISPLAY_DURATION
            end
        end
        return
    end
    if not row.applicationCountBound and button.SetApplicationCount then
        local options = Aura.GetApplicationCountOptions and Aura.GetApplicationCountOptions() or {}
        local bound = pcall(function()
            button:SetApplicationCount(liveStackText, options)
        end)
        if bound then
            row.applicationCountBound = true
        end
    end
    if row.barBoundMode ~= DISPLAY_STACKS and button.SetApplicationBar then
        local maxStacks = config.maxStacks or DEFAULT_MAX_STACKS
        local bound = pcall(function()
            local barOptions = {}
            if Aura.GetApplicationBarOptions then
                barOptions = Aura.GetApplicationBarOptions(maxStacks)
            end
            button:SetApplicationBar(row.bar, barOptions)
        end)
        if bound then
            row.barBoundMode = DISPLAY_STACKS
        end
    end
end

---@param row DebuffMonitorRow
---@param relayout fun()
local function HookCollapse(row, relayout)
    if row.collapseHooked or not row.collapseEmpty then
        return
    end
    local button = row.auraButton
    if not button or not button.HookScript then
        return
    end
    row.collapseHooked = true
    pcall(button.HookScript, button, "OnShow", function()
        row.engineShown = true
        relayout()
    end)
    pcall(button.HookScript, button, "OnHide", function()
        row.engineShown = false
        relayout()
    end)
end

---@param row DebuffMonitorRow
---@param config DebuffMonitorConfig
---@param relayout fun()
---@return Frame|nil
local function EnsureAuraContainer(row, config, relayout)
    if row.container then
        return row.container
    end
    if not CanCreateContainer(config) then
        return nil
    end
    if not CanConfigureAura() then
        row.auraPending = true
        return nil
    end
    local Aura = ns.Api.Aura
    local filter = config.auraFilter or Aura.FILTER_HARMFUL
    local ok, container = pcall(CreateFrame, "AuraContainer", nil, row.frame, "CustomAuraContainerTemplate")
    if not ok or not container then
        row.auraPending = true
        return nil
    end
    container:SetAllPoints(row.frame)
    container:EnableMouse(false)
    if container.SetFrameLevel and row.bar and row.bar.GetFrameLevel then
        pcall(container.SetFrameLevel, container, (row.bar:GetFrameLevel() or 0) + 1)
    end
    local sortMethod, sortDirection = SortPair(config)
    local auraButton
    local configured = pcall(function()
        auraButton = container:AddAuraSlot(config.slotKey, filter, {
            filterString = filter,
            candidateFilters = CandidateFilters(config),
            sortMethod = sortMethod,
            sortDirection = sortDirection,
            initializeFrame = function(button)
                row.auraButton = button
                if button.EnableMouse then
                    button:EnableMouse(false)
                end
                local icon = button.Icon or button.icon
                if icon and icon.Hide then
                    icon:Hide()
                end
                Row.EnsureLiveStackText(row)
                BindNativeProgress(row, config)
                HookCollapse(row, relayout)
            end,
        })
        if not auraButton then
            error("AddAuraSlot returned nil")
        end
        row.auraButton = auraButton
        BindNativeProgress(row, config)
        HookCollapse(row, relayout)
        if container.SetAuraSlotEnabled then
            container:SetAuraSlotEnabled(config.slotKey, false)
        end
        container:SetEnabled(false)
        container:Hide()
    end)
    if not configured then
        row.auraPending = true
        return nil
    end
    row.container = container
    row.auraPending = nil
    Row.RaiseTextLayer(row, GetMinTextLevel(row))
    return container
end

---@param row DebuffMonitorRow
---@param config DebuffMonitorConfig
---@param clearBinding boolean|nil
local function DisableAuraContainer(row, config, clearBinding)
    local container = row.container
    if container then
        if container.SetAuraSlotEnabled then
            pcall(container.SetAuraSlotEnabled, container, config.slotKey, false)
        end
        if container.SetEnabled then
            pcall(container.SetEnabled, container, false)
        end
        if container.Hide then
            pcall(container.Hide, container)
        end
    end
    if clearBinding ~= false then
        row.boundUnit = nil
    end
    Row.HideLiveStack(row)
end

---@param row DebuffMonitorRow
---@param unit string
---@param config DebuffMonitorConfig
---@param enable boolean|nil
---@param relayout fun()
local function BindAuraUnit(row, unit, config, enable, relayout)
    local container = EnsureAuraContainer(row, config, relayout)
    if not container then
        row.stackText:SetText("")
        Row.HideLiveStack(row)
        return
    end
    if row.boundUnit ~= unit then
        if container.SetUnit then
            pcall(container.SetUnit, container, unit)
        end
        row.boundUnit = unit
    end
    if enable == false then
        DisableAuraContainer(row, config, false)
        return
    end
    if not CanConfigureAura(container) then
        Row.ShowLiveStack(row)
        return
    end
    if container.SetAuraSlotEnabled then
        pcall(container.SetAuraSlotEnabled, container, config.slotKey, true)
    end
    if container.SetEnabled then
        pcall(container.SetEnabled, container, true)
    end
    if container.Show then
        pcall(container.Show, container)
    end
    Row.RaiseTextLayer(row, GetMinTextLevel(row))
    Row.ShowLiveStack(row)
end

---@param instance DebuffMonitor
local function DisableAllAuras(instance)
    local config = instance.config
    for _, column in ipairs(instance.columns) do
        for _, row in ipairs(column.rows) do
            DisableAuraContainer(row, config, false)
        end
    end
    instance.liveDisplay = false
end

AuraBinding.GetMinTextLevel = GetMinTextLevel
AuraBinding.EnsureAuraContainer = EnsureAuraContainer
AuraBinding.DisableAuraContainer = DisableAuraContainer
AuraBinding.BindAuraUnit = BindAuraUnit
AuraBinding.DisableAllAuras = DisableAllAuras

Internal.AuraBinding = AuraBinding
