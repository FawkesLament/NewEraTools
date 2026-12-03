-- AuraContainer-driven VignetteAlert overlay for Coiled Altar ghost-chase debuff.
local _, ns = ...
local Internals = ns.Modules.Internals("CoiledAltar")
local CoiledAltar = ns.Modules.Get("CoiledAltar")

local GhostChaseVignetteUI = {}
Internals.GhostChaseVignetteUI = GhostChaseVignetteUI

local NATIVE_BUTTON_REGIONS = {
    "Icon",
    "icon",
    "Border",
    "DebuffBorder",
    "Overlay",
    "Count",
    "Cooldown",
    "Duration",
    "TempEnchantBorder",
}

---@type Frame|nil
local phaseHost = nil
---@type Frame|nil
local container = nil
local containerFailed = false
local groupRegistered = false
local usesGroup = true
local bound = false
local pendingSync = false
---@type fun()|nil
local leaveCombatUnsub = nil
---@type table<Frame, VignetteAlertInstance>
local alertsByButton = {}
---@type VignetteAlertInstance[]
local alerts = {}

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

local function UnsubscribeCombatLeave()
    if leaveCombatUnsub then
        local unsub = leaveCombatUnsub
        leaveCombatUnsub = nil
        unsub()
    end
end

---@return unknown|nil sortMethod
---@return unknown|nil sortDirection
local function GetSortOptions()
    local aura = AuraApi()
    if not aura then
        return nil, nil
    end
    if type(aura.HasExpirationReverseSort) == "function" and aura.HasExpirationReverseSort() then
        local ok, method, direction = pcall(aura.GetExpirationReverseSort)
        if ok then
            return method, direction
        end
    end
    if type(aura.GetExpirationSort) == "function" then
        local ok, method, direction = pcall(aura.GetExpirationSort)
        if ok then
            return method, direction
        end
    end
    return nil, nil
end

---@param button Frame
local function HideNativeButtonVisuals(button)
    if button.EnableMouse then
        button:EnableMouse(false)
    end
    for index = 1, #NATIVE_BUTTON_REGIONS do
        local region = button[NATIVE_BUTTON_REGIONS[index]]
        if region and region.Hide then
            region:Hide()
        end
    end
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

---@return Frame
local function EnsurePhaseHost()
    if phaseHost then
        return phaseHost
    end
    -- Unprotected parent above AuraContainer: toggling this frame in combat gates P2/P3
    -- visibility without ever calling Show/Hide/SetShown on forbidden AuraContainer descendants.
    local host = CreateFrame("Frame", nil, UIParent)
    host:SetFrameStrata("MEDIUM")
    if host.EnableMouse then
        host:EnableMouse(false)
    end
    host:SetSize(1, 1)
    host:ClearAllPoints()
    host:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    host:Hide()
    phaseHost = host
    return host
end

---@param button Frame
local function InitializeButton(button)
    if not button or alertsByButton[button] then
        return
    end
    HideNativeButtonVisuals(button)
    local vignetteAlert = ns.VignetteAlert
    if not vignetteAlert or type(vignetteAlert.Create) ~= "function" then
        return
    end
    local alert = vignetteAlert.Create(button, Internals.BuildGhostChaseVignetteConfig())
    -- Show once inside initializeFrame before AuraContainer restricts tainted access;
    -- engine button visibility and phaseHost then drive visibility with zero combat Lua on alert.
    alert:Show()
    alertsByButton[button] = alert
    alerts[#alerts + 1] = alert
end

---@param spec CoiledAltarGhostChaseAuraSpec
---@return Frame|nil
local function EnsureContainer(spec)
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

    local host = EnsurePhaseHost()
    local ok, created = pcall(CreateFrame, "AuraContainer", nil, host, "CustomAuraContainerTemplate")
    if not ok or not created then
        containerFailed = true
        return nil
    end

    container = created
    container:SetFrameStrata("MEDIUM")
    if container.EnableMouse then
        container:EnableMouse(false)
    end
    container:SetSize(1, 1)
    container:ClearAllPoints()
    container:SetPoint("CENTER", host, "CENTER", 0, 0)
    if container.SetShowDebuffs then
        pcall(container.SetShowDebuffs, container, spec.showDebuffs)
    end
    if container.SetShowBuffs then
        pcall(container.SetShowBuffs, container, spec.showBuffs)
    end
    if container.SetFlowLayoutMaximumLineSize then
        pcall(container.SetFlowLayoutMaximumLineSize, container, spec.perRow)
    end
    container:Hide()

    local sortMethod, sortDirection = GetSortOptions()
    if type(container.AddAuraGroup) == "function" then
        local added = pcall(function()
            container:AddAuraGroup(spec.groupKey, spec.filter, {
                maxFrameCount = spec.maxCount,
                candidateFilters = spec.candidateFilters,
                sortMethod = sortMethod,
                sortDirection = sortDirection,
                initializeFrame = InitializeButton,
            })
        end)
        if added then
            groupRegistered = true
            usesGroup = true
        end
    elseif type(container.AddAuraSlot) == "function" then
        local auraButton
        local added = pcall(function()
            auraButton = container:AddAuraSlot(spec.groupKey, spec.filter, {
                candidateFilters = spec.candidateFilters,
                sortMethod = sortMethod,
                sortDirection = sortDirection,
                initializeFrame = InitializeButton,
            })
        end)
        if added then
            groupRegistered = true
            usesGroup = false
            if auraButton then
                InitializeButton(auraButton)
            end
        end
    end

    return container
end

local function SyncVisibility()
    if not phaseHost then
        return
    end
    local shown = Internals.ShouldShowGhostChaseVignette()
    if phaseHost.SetShown then
        phaseHost:SetShown(shown)
    elseif shown then
        phaseHost:Show()
    else
        phaseHost:Hide()
    end
end

local function SyncAppearance()
    if #alerts == 0 then
        return
    end
    local config = Internals.BuildGhostChaseVignetteConfig()
    for index = 1, #alerts do
        local alert = alerts[index]
        local frame = alert.GetFrame and alert:GetFrame() or nil
        if frame == nil or CanAccessObject(frame) then
            alert:ApplyConfig(config)
        end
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
                GhostChaseVignetteUI.Sync()
            end
        end)
    end
end

---@param target Frame
---@param groupKey string
---@param enabled boolean
local function SetRegisteredGroupEnabled(target, groupKey, enabled)
    if not groupRegistered then
        return
    end
    if usesGroup and target.SetAuraGroupEnabled then
        pcall(target.SetAuraGroupEnabled, target, groupKey, enabled)
    elseif not usesGroup and target.SetAuraSlotEnabled then
        pcall(target.SetAuraSlotEnabled, target, groupKey, enabled)
    end
end

---Synchronizes vignette visibility (combat-safe) and AuraContainer binding/appearance (deferred if in combat).
function GhostChaseVignetteUI.Sync()
    SyncVisibility()

    local shouldBind = Internals.ShouldBindGhostChase()
    if not shouldBind and not container then
        pendingSync = false
        UnsubscribeCombatLeave()
        return
    end

    if IsCombatLockedDown() then
        DeferSyncUntilCombatEnd()
        return
    end

    pendingSync = false
    UnsubscribeCombatLeave()

    local spec = Internals.GhostChaseAuraSpec()
    if shouldBind then
        local target = EnsureContainer(spec)
        if not target then
            return
        end
        if not bound then
            if target.SetUnit then
                pcall(target.SetUnit, target, spec.unit)
            end
            if target.SetEnabled then
                pcall(target.SetEnabled, target, true)
            end
            SetRegisteredGroupEnabled(target, spec.groupKey, true)
            target:Show()
            if target.UpdateAllAuras then
                pcall(target.UpdateAllAuras, target)
            end
            bound = true
        end
        SyncAppearance()
        SyncVisibility()
    elseif container then
        if bound then
            SetRegisteredGroupEnabled(container, spec.groupKey, false)
            if container.SetEnabled then
                pcall(container.SetEnabled, container, false)
            end
            container:Hide()
            bound = false
        end
    end
end

function CoiledAltar:OnGhostChaseStateChanged()
    GhostChaseVignetteUI.Sync()
end
