-- Vertical light beam and reticle overlay attached to a tracked unit's nameplate.
local _, ns = ...
local Internals = ns.Modules.Internals("Ulatek")
local Assets = ns.Assets
local Encounter = ns.Api.Encounter
local Nameplate = ns.Api.Nameplate
local Player = ns.Api.Player
local Timer = ns.Api.Timer
local Unit = ns.Api.Unit
local Ulatek = ns.Modules.Get("Ulatek")
local Timeline = Internals.Timeline

local BEAM_TEXTURE = Assets.Textures.SOFT_BEAM
local FLARE_TEXTURE = Assets.Textures.CASTING_SPARK
local RETICLE_ATLAS = "Navigation-Tracked-Icon"

local ANCHOR_OFFSET_Y = -8

local OUTER_AURA_WIDTH = 64
local INNER_CORE_WIDTH = 16

local BEAM_UP_HEIGHT = 200
local BEAM_DOWN_HEIGHT = 420
local CORE_UP_HEIGHT = 170
local CORE_DOWN_HEIGHT = 360

local BASE_FLARE_WIDTH = 64
local BASE_FLARE_HEIGHT = 28
local RETICLE_SIZE = 32

local PULSE_FROM_ALPHA = 1.0
local PULSE_TO_ALPHA = 0.55
local PULSE_DURATION = 1.2

local FRAME_LEVEL_OFFSET = 20

local BOSS_LEVEL_UNKNOWN = -1
-- Ulatek main body uses Energy (3); Bloodied Rattle (tail) uses Rage (1).
local TAIL_POWER_TYPE = 1
local MAX_NAMEPLATE_SLOTS = 40

local TailBeam = {}
Internals.TailBeam = TailBeam

---@type Frame|nil
local overlay
---@type { region: Texture, group: AnimationGroup|nil }[]
local pulseEntries = {}
---@type Texture[]
local outerTextures = {}
---@type Texture[]
local coreTextures = {}
---@type Texture|nil
local flareTexture
---@type Texture|nil
local reticleTexture

---@type "preview"|"combat"|nil
local mode
---@type (fun(): string|nil)|nil
local unitFinder
---@type string|nil
local attachedUnit
---@type Frame|nil
local attachedNameplate
---@type fun()[]
local unsubscribes = {}
---@type table|nil
local combatTimer
---@type fun()|nil
local onPreviewStopped
---@type table<string, boolean>
local visibleNameplates = {}

local function SeedVisibleNameplates()
    visibleNameplates = {}
    Nameplate.ForEachVisible(function(unit)
        if Nameplate.IsUnitToken(unit) then
            visibleNameplates[unit] = true
        end
    end)
    for index = 1, MAX_NAMEPLATE_SLOTS do
        local unit = "nameplate" .. index
        if not visibleNameplates[unit] and Nameplate.GetFrame(unit) then
            visibleNameplates[unit] = true
        end
    end
end

---@param nameplate Frame|nil
---@return boolean
local function IsValidNameplate(nameplate)
    return nameplate ~= nil
        and not (nameplate.IsForbidden and nameplate:IsForbidden())
        and not (nameplate.IsShown and not nameplate:IsShown())
end

---@param unit string
---@param skipTokenCheck boolean|nil
---@return boolean
local function IsTailUnit(unit, skipTokenCheck)
    return (skipTokenCheck or Nameplate.IsUnitToken(unit))
        and Unit.GetLevel(unit) == BOSS_LEVEL_UNKNOWN
        and Unit.IsBossMob(unit) == true
        and Unit.GetPowerType(unit) == TAIL_POWER_TYPE
end

---Scans visible nameplates because C_NamePlate.GetNamePlateForUnit rejects boss<n> tokens in 12.x.
---@return string|nil
local function FindTailUnit()
    -- Keep the visible set fresh when called directly (e.g. before StartCombat or in tests).
    if mode ~= "combat" then
        SeedVisibleNameplates()
    end
    for unit in pairs(visibleNameplates) do
        if Nameplate.GetFrame(unit) then
            if IsTailUnit(unit, true) then
                return unit
            end
        else
            visibleNameplates[unit] = nil
        end
    end
    return nil
end

---@param region Texture
---@return AnimationGroup|nil
local function CreatePulseAnimation(region)
    if not region.CreateAnimationGroup then
        return nil
    end
    local group = region:CreateAnimationGroup()
    group:SetLooping("BOUNCE")
    local alpha = group:CreateAnimation("Alpha")
    alpha:SetFromAlpha(PULSE_FROM_ALPHA)
    alpha:SetToAlpha(PULSE_TO_ALPHA)
    alpha:SetDuration(PULSE_DURATION)
    alpha:SetSmoothing("IN_OUT")
    return group
end

---@param region Texture
local function RegisterPulse(region)
    pulseEntries[#pulseEntries + 1] = {
        region = region,
        group = CreatePulseAnimation(region),
    }
end

---@param parent Frame
---@param layer string
---@param sublevel integer|nil
---@param blendMode string
---@param width number
---@param height number
---@param anchorPoint "BOTTOM"|"TOP"
---@param flipVertical boolean
---@param color table
---@return Texture
local function CreateBeamSegment(parent, layer, sublevel, blendMode, width, height, anchorPoint, flipVertical, color)
    local texture = parent:CreateTexture(nil, layer, nil, sublevel)
    texture:SetTexture(BEAM_TEXTURE)
    texture:SetBlendMode(blendMode)
    texture:SetSize(width, height)
    texture:SetPoint(anchorPoint, parent, "BOTTOM", 0, ANCHOR_OFFSET_Y)
    if flipVertical and texture.SetTexCoord then
        texture:SetTexCoord(0, 1, 1, 0)
    end
    texture:SetVertexColor(color[1], color[2], color[3], color[4])
    return texture
end

---@param channel number
---@param lift number
---@return number
local function LiftChannel(channel, lift)
    return channel + (1 - channel) * lift
end

---Applies the saved tail-locator color and width to the beam, flare, and reticle textures.
function TailBeam.ApplyAppearance()
    if not overlay then
        return
    end
    local color = Ulatek:GetTailLocatorColor()
    local widthScale = Ulatek:GetTailLocatorWidth()
    local r, g, b = color.r, color.g, color.b
    local outerWidth = OUTER_AURA_WIDTH * widthScale
    local coreWidth = INNER_CORE_WIDTH * widthScale
    for index = 1, #outerTextures do
        outerTextures[index]:SetWidth(outerWidth)
        outerTextures[index]:SetVertexColor(r, g, b, 0.85)
    end
    local coreR, coreG, coreB = LiftChannel(r, 0.25), LiftChannel(g, 0.25), LiftChannel(b, 0.25)
    for index = 1, #coreTextures do
        coreTextures[index]:SetWidth(coreWidth)
        coreTextures[index]:SetVertexColor(coreR, coreG, coreB, 0.95)
    end
    if flareTexture then
        flareTexture:SetWidth(BASE_FLARE_WIDTH * widthScale)
        flareTexture:SetVertexColor(LiftChannel(r, 0.15), LiftChannel(g, 0.15), LiftChannel(b, 0.15), 0.9)
    end
    if reticleTexture then
        reticleTexture:SetVertexColor(r, g, b, 1)
    end
end

local function EnsureOverlay()
    if overlay then
        return
    end
    overlay = CreateFrame("Frame", nil, UIParent)
    overlay:EnableMouse(false)
    overlay:SetIgnoreParentAlpha(true)
    overlay:SetIgnoreParentScale(true)
    overlay:Hide()

    local white = { 1, 1, 1, 1 }

    -- BLEND outer aura preserves rich color over bright green floors; ADD core adds neon punch.
    local outerUp =
        CreateBeamSegment(overlay, "ARTWORK", 0, "BLEND", OUTER_AURA_WIDTH, BEAM_UP_HEIGHT, "BOTTOM", false, white)
    local outerDown =
        CreateBeamSegment(overlay, "ARTWORK", 0, "BLEND", OUTER_AURA_WIDTH, BEAM_DOWN_HEIGHT, "TOP", true, white)
    outerTextures = { outerUp, outerDown }
    RegisterPulse(outerUp)
    RegisterPulse(outerDown)

    local coreUp =
        CreateBeamSegment(overlay, "OVERLAY", 0, "ADD", INNER_CORE_WIDTH, CORE_UP_HEIGHT, "BOTTOM", false, white)
    local coreDown =
        CreateBeamSegment(overlay, "OVERLAY", 0, "ADD", INNER_CORE_WIDTH, CORE_DOWN_HEIGHT, "TOP", true, white)
    coreTextures = { coreUp, coreDown }

    flareTexture = overlay:CreateTexture(nil, "OVERLAY", nil, 1)
    flareTexture:SetTexture(FLARE_TEXTURE)
    flareTexture:SetBlendMode("ADD")
    flareTexture:SetSize(BASE_FLARE_WIDTH, BASE_FLARE_HEIGHT)
    flareTexture:SetPoint("CENTER", overlay, "BOTTOM", 0, ANCHOR_OFFSET_Y)
    RegisterPulse(flareTexture)

    reticleTexture = overlay:CreateTexture(nil, "OVERLAY", nil, 2)
    reticleTexture:SetSize(RETICLE_SIZE, RETICLE_SIZE)
    reticleTexture:SetAtlas(RETICLE_ATLAS)
    reticleTexture:SetDesaturated(true)
    reticleTexture:SetPoint("CENTER", overlay, "BOTTOM", 0, ANCHOR_OFFSET_Y)

    TailBeam.ApplyAppearance()
end

local function PlayPulse()
    for index = 1, #pulseEntries do
        local group = pulseEntries[index].group
        if group and not group:IsPlaying() then
            group:Play()
        end
    end
end

local function StopPulse()
    for index = 1, #pulseEntries do
        local entry = pulseEntries[index]
        if entry.group and entry.group:IsPlaying() then
            entry.group:Stop()
        end
        entry.region:SetAlpha(1)
    end
end

local function DetachOverlay()
    attachedUnit = nil
    attachedNameplate = nil
    if not overlay or not overlay:IsShown() then
        return
    end
    StopPulse()
    overlay:Hide()
    overlay:ClearAllPoints()
    overlay:SetParent(UIParent)
end

---@param nameplate Frame
---@param unit string|nil
local function AttachOverlay(nameplate, unit)
    EnsureOverlay()
    if attachedNameplate == nameplate and overlay:IsShown() then
        attachedUnit = unit
        return
    end
    attachedUnit = unit
    attachedNameplate = nameplate
    overlay:SetParent(nameplate)
    overlay:ClearAllPoints()
    overlay:SetAllPoints(nameplate)
    if UIParent and UIParent.GetEffectiveScale then
        overlay:SetScale(UIParent:GetEffectiveScale())
    end
    if nameplate.GetFrameLevel then
        overlay:SetFrameLevel(nameplate:GetFrameLevel() + FRAME_LEVEL_OFFSET)
    end
    overlay:Show()
    -- WoW ignores AnimationGroup:Play() while hidden, so start pulsing after Show().
    PlayPulse()
end

local function Refresh()
    if not mode or not unitFinder then
        DetachOverlay()
        return
    end
    local unit = unitFinder()
    if not unit then
        DetachOverlay()
        return
    end
    local nameplate = Nameplate.GetFrame(unit)
    if not IsValidNameplate(nameplate) then
        DetachOverlay()
        return
    end
    AttachOverlay(nameplate, unit)
end

local function Unsubscribe()
    for index = #unsubscribes, 1, -1 do
        unsubscribes[index]()
        unsubscribes[index] = nil
    end
end

local function SubscribePreview()
    Unsubscribe()
    unsubscribes[1] = Player.OnTargetChanged(Refresh)
    unsubscribes[2] = Nameplate.OnAdded(Refresh)
    unsubscribes[3] = Nameplate.OnRemoved(Refresh)
end

local function OnCombatEngageUnit()
    if
        attachedUnit
        and attachedNameplate
        and overlay
        and overlay:IsShown()
        and IsValidNameplate(attachedNameplate)
        and Nameplate.GetFrame(attachedUnit) == attachedNameplate
        and IsTailUnit(attachedUnit, true)
    then
        return
    end
    Refresh()
end

---@param unit string
---@param frame Frame|nil
local function OnCombatNameplateAdded(unit, frame)
    if not Nameplate.IsUnitToken(unit) then
        return
    end
    visibleNameplates[unit] = true

    if attachedUnit and attachedNameplate and overlay and overlay:IsShown() and IsValidNameplate(attachedNameplate) then
        if unit ~= attachedUnit then
            return
        end
        local nameplate = frame or Nameplate.GetFrame(unit)
        if IsTailUnit(unit, true) and IsValidNameplate(nameplate) then
            AttachOverlay(nameplate, unit)
        else
            Refresh()
        end
        return
    end

    if IsTailUnit(unit, true) then
        local nameplate = frame or Nameplate.GetFrame(unit)
        if IsValidNameplate(nameplate) then
            AttachOverlay(nameplate, unit)
        end
    end
end

---@param unit string
local function OnCombatNameplateRemoved(unit)
    visibleNameplates[unit] = nil
    if unit ~= attachedUnit then
        return
    end
    DetachOverlay()
    Refresh()
end

local function SubscribeCombat()
    Unsubscribe()
    unsubscribes[1] = Encounter.OnEngageUnit(OnCombatEngageUnit)
    unsubscribes[2] = Nameplate.OnAdded(OnCombatNameplateAdded)
    unsubscribes[3] = Nameplate.OnRemoved(OnCombatNameplateRemoved)
end

local function CancelCombatTimer()
    local timer = combatTimer
    if not timer then
        return
    end
    combatTimer = nil
    timer:Cancel()
end

local function StopInternal()
    local wasPreview = mode == "preview"
    mode = nil
    unitFinder = nil
    visibleNameplates = {}
    CancelCombatTimer()
    Unsubscribe()
    DetachOverlay()
    if wasPreview and onPreviewStopped then
        onPreviewStopped()
    end
end

---Registers a callback invoked whenever preview mode ends (including combat takeover).
---@param callback fun()|nil
function TailBeam.SetOnPreviewStopped(callback)
    onPreviewStopped = callback
end

---Starts preview tracking `unitToken` (e.g. "target") and renders the beam on its nameplate.
---@param unitToken string
function TailBeam.Start(unitToken)
    assert(type(unitToken) == "string" and unitToken ~= "", "TailBeam.Start requires a unit token")
    local alreadyPreview = mode == "preview"
    CancelCombatTimer()
    mode = "preview"
    unitFinder = function()
        return unitToken
    end
    if not alreadyPreview then
        SubscribePreview()
    end
    Refresh()
end

---Stops tracking (preview or combat), hides and detaches the beam, stops animations, and unregisters events.
function TailBeam.Stop()
    StopInternal()
end

---Starts encounter tracking for the boss tail for `durationSeconds`.
---Automatically ends any active preview session.
---@param durationSeconds number|nil
function TailBeam.StartCombat(durationSeconds)
    StopInternal()
    local duration = durationSeconds or Timeline.GetTailLocatorDuration(nil)
    mode = "combat"
    unitFinder = FindTailUnit
    SeedVisibleNameplates()
    SubscribeCombat()
    combatTimer = Timer.NewTimer(duration, function()
        combatTimer = nil
        TailBeam.StopCombat()
    end)
    Refresh()
end

---Stops encounter tracking if active, cancelling the timer and cleaning up events and overlay.
function TailBeam.StopCombat()
    if mode ~= "combat" then
        CancelCombatTimer()
        return
    end
    StopInternal()
end

---@return boolean
function TailBeam.IsActive()
    return mode ~= nil
end

---@return boolean
function TailBeam.IsPreviewing()
    return mode == "preview"
end

---@return boolean
function TailBeam.IsCombatActive()
    return mode == "combat"
end

TailBeam.FindTailUnit = FindTailUnit

Internals.BindTailBeam(TailBeam)
