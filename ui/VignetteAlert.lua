---Persistent status visual alert (full-screen breathing vignette and optional center-top badge) driven by a lightweight root frame for AuraContainer compatibility.
local _, ns = ...
local Assets = ns.Assets

local Textures = Assets.Textures

local VignetteAlert = {}
ns.VignetteAlert = VignetteAlert

local DEFAULT_VIGNETTE = {
    enabled = true,
    texture = Textures.LOW_HEALTH,
    minAlpha = 0.15,
    maxAlpha = 0.75,
    pulseDuration = 0.4,
}

local DEFAULT_BADGE = {
    enabled = true,
    xOffset = 0,
    yOffset = 200,
    iconTexture = nil,
    iconSize = 44,
    iconAlpha = 0.85,
    ringTexture = nil,
    ringSize = 56,
    ringDuration = 8.0,
}

---@class VignetteAlertColor
---@field r number
---@field g number
---@field b number
---@field a number|nil

---@class VignetteAlertVignetteConfig
---@field enabled boolean|nil
---@field texture string|nil
---@field minAlpha number|nil
---@field maxAlpha number|nil
---@field pulseDuration number|nil

---@class VignetteAlertBadgeConfig
---@field enabled boolean|nil
---@field xOffset number|nil
---@field yOffset number|nil
---@field iconTexture string|boolean|nil  Phase 1B slot; empty string or false hides the icon.
---@field iconSize number|nil
---@field iconAlpha number|nil
---@field ringTexture string|boolean|nil  Phase 1B slot; empty string or false hides the ring.
---@field ringSize number|nil
---@field ringDuration number|nil

---@class VignetteAlertConfig
---@field color VignetteAlertColor  Required on Create; optional on ApplyConfig.
---@field vignette VignetteAlertVignetteConfig|nil
---@field badge VignetteAlertBadgeConfig|nil

---@class VignetteAlertInstance
---@field GetFrame fun(self: VignetteAlertInstance): Frame
---@field Show fun(self: VignetteAlertInstance)
---@field Hide fun(self: VignetteAlertInstance)
---@field SetShown fun(self: VignetteAlertInstance, shown: boolean)
---@field IsShown fun(self: VignetteAlertInstance): boolean
---@field ApplyConfig fun(self: VignetteAlertInstance, newConfig: VignetteAlertConfig|nil): boolean

---@return boolean
local function IsCombatLockedDown()
    local combat = ns.Api and ns.Api.Combat
    return combat ~= nil and type(combat.IsLockedDown) == "function" and combat.IsLockedDown() == true
end

---@param color any
---@return VignetteAlertColor
local function ValidateColor(color)
    assert(
        type(color) == "table" and type(color.r) == "number" and type(color.g) == "number" and type(color.b) == "number",
        "VignetteAlert requires an explicit color { r, g, b }"
    )
    return {
        r = color.r,
        g = color.g,
        b = color.b,
        a = color.a or 1,
    }
end

---@param value string|boolean|nil
---@return string|nil
local function NormalizeOptionalText(value)
    if type(value) ~= "string" or value == "" then
        return nil
    end
    return value
end

---@param base VignetteAlertConfig
---@param patch VignetteAlertConfig|nil
---@return VignetteAlertConfig
local function MergeConfig(base, patch)
    local nextColor
    if patch and patch.color ~= nil then
        nextColor = ValidateColor(patch.color)
    else
        nextColor = ValidateColor(base.color)
    end

    local patchVignette = patch and type(patch.vignette) == "table" and patch.vignette or nil
    local nextVignette = {
        enabled = base.vignette.enabled,
        texture = base.vignette.texture,
        minAlpha = base.vignette.minAlpha,
        maxAlpha = base.vignette.maxAlpha,
        pulseDuration = base.vignette.pulseDuration,
    }
    if patchVignette then
        if patchVignette.enabled ~= nil then
            nextVignette.enabled = patchVignette.enabled == true
        end
        if type(patchVignette.texture) == "string" and patchVignette.texture ~= "" then
            nextVignette.texture = patchVignette.texture
        end
        if type(patchVignette.minAlpha) == "number" then
            nextVignette.minAlpha = patchVignette.minAlpha
        end
        if type(patchVignette.maxAlpha) == "number" then
            nextVignette.maxAlpha = patchVignette.maxAlpha
        end
        if type(patchVignette.pulseDuration) == "number" and patchVignette.pulseDuration > 0 then
            nextVignette.pulseDuration = patchVignette.pulseDuration
        end
    end

    local patchBadge = patch and type(patch.badge) == "table" and patch.badge or nil
    local nextBadge = {
        enabled = base.badge.enabled,
        xOffset = base.badge.xOffset,
        yOffset = base.badge.yOffset,
        iconTexture = base.badge.iconTexture,
        iconSize = base.badge.iconSize,
        iconAlpha = base.badge.iconAlpha,
        ringTexture = base.badge.ringTexture,
        ringSize = base.badge.ringSize,
        ringDuration = base.badge.ringDuration,
    }
    if patchBadge then
        if patchBadge.enabled ~= nil then
            nextBadge.enabled = patchBadge.enabled == true
        end
        if type(patchBadge.xOffset) == "number" then
            nextBadge.xOffset = patchBadge.xOffset
        end
        if type(patchBadge.yOffset) == "number" then
            nextBadge.yOffset = patchBadge.yOffset
        end
        if patchBadge.iconTexture ~= nil then
            nextBadge.iconTexture = NormalizeOptionalText(patchBadge.iconTexture)
        end
        if type(patchBadge.iconSize) == "number" and patchBadge.iconSize > 0 then
            nextBadge.iconSize = patchBadge.iconSize
        end
        if type(patchBadge.iconAlpha) == "number" then
            nextBadge.iconAlpha = patchBadge.iconAlpha
        end
        if patchBadge.ringTexture ~= nil then
            nextBadge.ringTexture = NormalizeOptionalText(patchBadge.ringTexture)
        end
        if type(patchBadge.ringSize) == "number" and patchBadge.ringSize > 0 then
            nextBadge.ringSize = patchBadge.ringSize
        end
        if type(patchBadge.ringDuration) == "number" and patchBadge.ringDuration > 0 then
            nextBadge.ringDuration = patchBadge.ringDuration
        end
    end

    return {
        color = nextColor,
        vignette = nextVignette,
        badge = nextBadge,
    }
end

---@param color VignetteAlertColor
---@return VignetteAlertConfig
local function BaseConfig(color)
    return {
        color = ValidateColor(color),
        vignette = DEFAULT_VIGNETTE,
        badge = DEFAULT_BADGE,
    }
end

---@param group AnimationGroup|nil
---@return boolean
local function IsPlaying(group)
    return group ~= nil and group.IsPlaying ~= nil and group:IsPlaying() == true
end

---@param frame Frame
local function DisableMouse(frame)
    if frame.EnableMouse then
        frame:EnableMouse(false)
    end
end

---Creates a persistent status visual alert whose visibility is driven solely by its root frame.
---Starts hidden; callers mounting onto an AuraSlot should call `:Show()` once during setup so the
---slot's engine-managed visibility drives the vignette and badge with zero combat Lua.
---@param parent Frame|nil  Defaults to UIParent.
---@param config VignetteAlertConfig
---@return VignetteAlertInstance
function VignetteAlert.Create(parent, config)
    assert(type(config) == "table", "VignetteAlert.Create requires config with an explicit color")
    local hostParent = parent or UIParent
    local state = MergeConfig(BaseConfig(config.color), config)

    -- Lightweight root frame: visibility of all visual layers follows this frame (and its parent AuraSlot).
    local rootFrame = CreateFrame("Frame", nil, hostParent)
    rootFrame:SetSize(1, 1)
    rootFrame:SetPoint("CENTER")
    DisableMouse(rootFrame)
    rootFrame:Hide()

    -- Full-screen edge vignette: parented to rootFrame for AuraSlot Show/Hide, anchored to UIParent.
    local vignetteFrame = CreateFrame("Frame", nil, rootFrame)
    vignetteFrame:SetFrameStrata("BACKGROUND")
    DisableMouse(vignetteFrame)
    vignetteFrame:SetAllPoints(UIParent)

    -- LowHealth is a red-only texture; desaturating drops its luminance to ~0.30 (Rec.601 R weight),
    -- so two extra ADD passes compensate when using the built-in LowHealth asset.
    local vignetteTextures = {}
    for index = 1, 3 do
        local tex = vignetteFrame:CreateTexture(nil, "BACKGROUND")
        tex:SetAllPoints(vignetteFrame)
        tex:SetBlendMode("ADD")
        if tex.SetDesaturated then
            tex:SetDesaturated(true)
        end
        vignetteTextures[index] = tex
    end

    ---@type AnimationGroup|nil
    local vignetteAnimGroup = nil
    ---@type Alpha|nil
    local vignetteAlphaAnim = nil
    if vignetteFrame.CreateAnimationGroup then
        vignetteAnimGroup = vignetteFrame:CreateAnimationGroup()
        if vignetteAnimGroup.SetLooping then
            vignetteAnimGroup:SetLooping("BOUNCE")
        end
        vignetteAlphaAnim = vignetteAnimGroup:CreateAnimation("Alpha")
        if vignetteAlphaAnim.SetSmoothing then
            vignetteAlphaAnim:SetSmoothing("IN_OUT")
        end
    end

    -- Floating badge container: parented to rootFrame, anchored above screen center (Phase 1B icon/ring slots).
    local badgeFrame = CreateFrame("Frame", nil, rootFrame)
    badgeFrame:SetFrameStrata("MEDIUM")
    DisableMouse(badgeFrame)

    -- Phase 1B optional visual slots (created lazily only when a texture path is supplied).
    ---@type Texture|nil
    local iconTexture = nil
    ---@type Texture|nil
    local ringTexture = nil
    ---@type AnimationGroup|nil
    local ringAnimGroup = nil
    ---@type Rotation|nil
    local ringRotateAnim = nil

    local function EnsureVignettePlaying()
        if state.vignette.enabled and vignetteAnimGroup and not IsPlaying(vignetteAnimGroup) then
            vignetteAnimGroup:Play()
        end
    end

    local function EnsureRingPlaying()
        if
            state.badge.enabled
            and state.badge.ringTexture ~= nil
            and ringAnimGroup
            and not IsPlaying(ringAnimGroup)
        then
            ringAnimGroup:Play()
        end
    end

    -- WoW ignores AnimationGroup:Play() while an ancestor frame is hidden; resume on Show so both
    -- standalone previews and engine-driven AuraSlot visibility always animate smoothly.
    if vignetteFrame.SetScript then
        vignetteFrame:SetScript("OnShow", EnsureVignettePlaying)
    end
    if badgeFrame.SetScript then
        badgeFrame:SetScript("OnShow", EnsureRingPlaying)
    end

    local function EnsureIconTexture()
        if not iconTexture then
            iconTexture = badgeFrame:CreateTexture(nil, "ARTWORK")
            iconTexture:SetPoint("CENTER", badgeFrame, "CENTER", 0, 0)
        end
        return iconTexture
    end

    local function EnsureRingTexture()
        if not ringTexture then
            ringTexture = badgeFrame:CreateTexture(nil, "OVERLAY")
            ringTexture:SetPoint("CENTER", badgeFrame, "CENTER", 0, 0)
            if ringTexture.CreateAnimationGroup then
                ringAnimGroup = ringTexture:CreateAnimationGroup()
                if ringAnimGroup.SetLooping then
                    ringAnimGroup:SetLooping("REPEAT")
                end
                ringRotateAnim = ringAnimGroup:CreateAnimation("Rotation")
                ringRotateAnim:SetDegrees(-360)
            end
        end
        return ringTexture
    end

    ---@param previous VignetteAlertConfig|nil
    local function ApplyState(previous)
        local color = state.color
        local vignette = state.vignette
        local badge = state.badge

        -- 1. Full-screen vignette
        local useBoostPasses = vignette.texture == Textures.LOW_HEALTH
        for index = 1, #vignetteTextures do
            local tex = vignetteTextures[index]
            local active = index == 1 or useBoostPasses
            if active then
                tex:SetTexture(vignette.texture)
                tex:SetBlendMode("ADD")
                if tex.SetDesaturated then
                    tex:SetDesaturated(true)
                end
                tex:SetVertexColor(color.r, color.g, color.b, 1)
                tex:Show()
            else
                tex:Hide()
            end
        end
        if vignetteFrame.SetAlpha then
            vignetteFrame:SetAlpha(vignette.minAlpha)
        end

        local vignetteTimingChanged = previous == nil
            or previous.vignette.minAlpha ~= vignette.minAlpha
            or previous.vignette.maxAlpha ~= vignette.maxAlpha
            or previous.vignette.pulseDuration ~= vignette.pulseDuration

        if vignetteAlphaAnim then
            vignetteAlphaAnim:SetFromAlpha(vignette.minAlpha)
            vignetteAlphaAnim:SetToAlpha(vignette.maxAlpha)
            vignetteAlphaAnim:SetDuration(vignette.pulseDuration)
        end

        if vignette.enabled then
            vignetteFrame:Show()
            if vignetteAnimGroup then
                if vignetteTimingChanged and IsPlaying(vignetteAnimGroup) then
                    vignetteAnimGroup:Stop()
                end
                EnsureVignettePlaying()
            end
        else
            if vignetteAnimGroup and IsPlaying(vignetteAnimGroup) then
                vignetteAnimGroup:Stop()
            end
            vignetteFrame:Hide()
        end

        -- 2. Floating badge
        badgeFrame:ClearAllPoints()
        badgeFrame:SetPoint("CENTER", UIParent, "CENTER", badge.xOffset, badge.yOffset)

        local hasIcon = badge.iconTexture ~= nil
        local hasRing = badge.ringTexture ~= nil
        local visualSize = 1
        if hasIcon then
            visualSize = math.max(visualSize, badge.iconSize)
        end
        if hasRing then
            visualSize = math.max(visualSize, badge.ringSize)
        end
        badgeFrame:SetSize(visualSize, visualSize)

        if hasIcon then
            local icon = EnsureIconTexture()
            icon:SetTexture(badge.iconTexture)
            icon:SetSize(badge.iconSize, badge.iconSize)
            icon:SetVertexColor(color.r, color.g, color.b, 1)
            icon:SetAlpha(badge.iconAlpha)
            icon:Show()
        elseif iconTexture then
            iconTexture:Hide()
        end

        local ringTimingChanged = previous == nil or previous.badge.ringDuration ~= badge.ringDuration
        if hasRing then
            local ring = EnsureRingTexture()
            ring:SetTexture(badge.ringTexture)
            ring:SetSize(badge.ringSize, badge.ringSize)
            ring:SetVertexColor(color.r, color.g, color.b, 1)
            ring:Show()
            if ringRotateAnim then
                ringRotateAnim:SetDegrees(-360)
                ringRotateAnim:SetDuration(badge.ringDuration)
            end
            if ringAnimGroup then
                if badge.enabled then
                    if ringTimingChanged and IsPlaying(ringAnimGroup) then
                        ringAnimGroup:Stop()
                    end
                    if not IsPlaying(ringAnimGroup) then
                        ringAnimGroup:Play()
                    end
                elseif IsPlaying(ringAnimGroup) then
                    ringAnimGroup:Stop()
                end
            end
        else
            if ringAnimGroup and IsPlaying(ringAnimGroup) then
                ringAnimGroup:Stop()
            end
            if ringTexture then
                ringTexture:Hide()
            end
        end

        if badge.enabled and (hasIcon or hasRing) then
            badgeFrame:Show()
        else
            badgeFrame:Hide()
        end
    end

    ApplyState(nil)

    ---@type VignetteAlertInstance
    local instance = {}

    function instance:GetFrame()
        return rootFrame
    end

    function instance:Show()
        rootFrame:Show()
        EnsureVignettePlaying()
        EnsureRingPlaying()
    end

    function instance:Hide()
        rootFrame:Hide()
    end

    function instance:SetShown(shown)
        if rootFrame.SetShown then
            rootFrame:SetShown(shown == true)
        elseif shown then
            rootFrame:Show()
        else
            rootFrame:Hide()
        end
        if shown then
            EnsureVignettePlaying()
            EnsureRingPlaying()
        end
    end

    function instance:IsShown()
        return rootFrame.IsShown ~= nil and rootFrame:IsShown() == true
    end

    function instance:ApplyConfig(newConfig)
        if IsCombatLockedDown() then
            return false
        end
        local previous = state
        state = MergeConfig(state, newConfig)
        ApplyState(previous)
        return true
    end

    return instance
end

---@type VignetteAlertInstance|nil
local previewAlert = nil
---@type any
local previewOwner = nil
---@type fun()|nil
local previewOnStop = nil
local previewPanelHooked = false

local function HookMainPanelForPreview()
    if previewPanelHooked then
        return
    end
    local mainPanel = ns.MainPanel
    local frame = mainPanel and mainPanel.GetFrame and mainPanel:GetFrame()
    if frame and frame.HookScript then
        previewPanelHooked = true
        frame:HookScript("OnHide", function()
            VignetteAlert.StopPreview()
        end)
    end
end

---@param config VignetteAlertConfig
---@return VignetteAlertInstance
local function EnsurePreviewAlert(config)
    if not previewAlert then
        previewAlert = VignetteAlert.Create(UIParent, config)
    end
    HookMainPanelForPreview()
    return previewAlert
end

---Stops the active shared preview. When `owner` is supplied, only stops if that owner holds the preview.
---@param owner any|nil
---@return boolean stopped
function VignetteAlert.StopPreview(owner)
    if previewOwner == nil then
        return false
    end
    if owner ~= nil and previewOwner ~= owner then
        return false
    end
    local onStop = previewOnStop
    previewOwner = nil
    previewOnStop = nil
    if previewAlert then
        previewAlert:Hide()
    end
    if onStop then
        onStop()
    end
    return true
end

---Starts (or updates) the shared full-screen preview for `owner`.
---If another owner is currently previewing, stops it first and invokes its `onStop` callback.
---@param owner any
---@param config VignetteAlertConfig
---@param onStop fun()|nil
---@return boolean started
function VignetteAlert.StartPreview(owner, config, onStop)
    assert(owner ~= nil, "VignetteAlert.StartPreview requires an owner")
    assert(type(config) == "table", "VignetteAlert.StartPreview requires config with an explicit color")
    local resolved = MergeConfig(BaseConfig(config.color), config)
    if IsCombatLockedDown() then
        return false
    end
    if previewOwner ~= nil and previewOwner ~= owner then
        VignetteAlert.StopPreview()
    end
    local alert = EnsurePreviewAlert(resolved)
    if not alert:ApplyConfig(resolved) then
        return false
    end
    previewOwner = owner
    previewOnStop = type(onStop) == "function" and onStop or nil
    alert:Show()
    return true
end

---Returns true when the shared preview is active (for `owner`, or for any owner when `owner` is nil).
---@param owner any|nil
---@return boolean
function VignetteAlert.IsPreviewing(owner)
    if owner == nil then
        return previewOwner ~= nil
    end
    return previewOwner == owner
end
