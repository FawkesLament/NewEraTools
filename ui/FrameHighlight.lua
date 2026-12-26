-- Generic frame highlight overlay renderer supporting imperative targeting and decoupled parent/anchor handles.
local _, ns = ...

local Assets = ns.Assets
local Util = ns.Util

local Textures = Assets.Textures
local Clamp = Util.Clamp

local FrameHighlight = {}
ns.FrameHighlight = FrameHighlight

local DEFAULT_FRAME_LEVEL_OFFSET = 15
local BASE_BORDER_ALPHA = 0.65
local OUTER_BORDER_ALPHA = 0.8
local SHADOW_MAX_PIXELS = 10
local SHADOW_MAX_RATIO = 0.22
local CORNER_ARM_PIXELS = 8
local CORNER_BRIGHTEN = 0.30
local SHEEN_DIAGONAL_PAD = 4

local THICKNESS_MIN = 1
local THICKNESS_MAX = 5
local INSET_MIN = -4
local INSET_MAX = 4
local SHADOW_ALPHA_MIN = 0
local SHADOW_ALPHA_MAX = 0.85
local CYCLE_DURATION_MIN = 1.2
local CYCLE_DURATION_MAX = 4.0

local DEFAULT_STYLE = {
    color = { 1, 0.84, 0 },
    thickness = 2,
    inset = 0,
    shadowAlpha = 0.60,
    cycleDuration = 2.2,
    cornerAccents = false,
    ignoreRangeAlpha = true,
    frameLevelOffset = DEFAULT_FRAME_LEVEL_OFFSET,
}

---@class FrameHighlightColor
---@field r number
---@field g number
---@field b number

---@class FrameHighlightStyle
---@field color FrameHighlightColor
---@field thickness number
---@field inset number
---@field shadowAlpha number
---@field cycleDuration number
---@field cornerAccents boolean
---@field ignoreRangeAlpha boolean
---@field frameLevelOffset number

---@class FrameHighlightHandle
---@field SetAnchor fun(self: FrameHighlightHandle, newAnchorFrame: Frame|nil): boolean
---@field UpdateStyle fun(self: FrameHighlightHandle, newStyleConfig: table|nil): boolean
---@field GetAnchor fun(self: FrameHighlightHandle): Frame|nil
---@field Release fun(self: FrameHighlightHandle)

-- Weak-keyed map of targetFrame -> overlay state for imperative mode; never writes fields onto targetFrame.
-- State tables never hold a strong reference back to targetFrame (Lua 5.1 weak-key safety).
local activeOverlays = setmetatable({}, { __mode = "k" })
local overlayPool = {}

---@param object table|nil
---@return boolean
local function CanAccessObject(object)
    if type(object) ~= "table" then
        return false
    end
    local aura = ns.Api and ns.Api.Aura or nil
    if aura and type(aura.CanAccessObject) == "function" then
        return aura.CanAccessObject(object)
    end
    return true
end

---@param texture Texture
---@param snap boolean
local function ConfigurePixelSnap(texture, snap)
    if texture.SetSnapToPixelGrid then
        texture:SetSnapToPixelGrid(snap)
        texture:SetTexelSnappingBias(0)
    end
end

---@param frame Frame
---@return number
local function GetPixelSize(frame)
    local scale = (frame and frame.GetEffectiveScale and frame:GetEffectiveScale()) or 1
    if type(scale) ~= "number" or scale <= 0 then
        scale = 1
    end
    if GetPhysicalScreenSize then
        local _, physicalHeight = GetPhysicalScreenSize()
        if type(physicalHeight) == "number" and physicalHeight > 0 then
            return (768 / physicalHeight) / scale
        end
    end
    return 1 / scale
end

---@param color any
---@param fallback FrameHighlightColor
---@return FrameHighlightColor
local function NormalizeColor(color, fallback)
    if type(color) == "table" then
        local r = color.r ~= nil and color.r or color[1]
        local g = color.g ~= nil and color.g or color[2]
        local b = color.b ~= nil and color.b or color[3]
        if type(r) == "number" and type(g) == "number" and type(b) == "number" then
            return {
                r = Clamp(r, 0, 1),
                g = Clamp(g, 0, 1),
                b = Clamp(b, 0, 1),
            }
        end
    end
    return { r = fallback.r, g = fallback.g, b = fallback.b }
end

local DEFAULT_COLOR = { r = DEFAULT_STYLE.color[1], g = DEFAULT_STYLE.color[2], b = DEFAULT_STYLE.color[3] }

---@param styleConfig table|nil
---@param base FrameHighlightStyle|nil
---@return FrameHighlightStyle
local function ResolveStyle(styleConfig, base)
    local cfg = type(styleConfig) == "table" and styleConfig or nil
    local fallbackColor = base and base.color or DEFAULT_COLOR
    local fallbackThickness = base and base.thickness or DEFAULT_STYLE.thickness
    local fallbackInset = base and base.inset or DEFAULT_STYLE.inset
    local fallbackShadowAlpha = base and base.shadowAlpha or DEFAULT_STYLE.shadowAlpha
    local fallbackCycleDuration = base and base.cycleDuration or DEFAULT_STYLE.cycleDuration
    local fallbackCornerAccents = base and base.cornerAccents
    if fallbackCornerAccents == nil then
        fallbackCornerAccents = DEFAULT_STYLE.cornerAccents
    end
    local fallbackIgnoreRangeAlpha = base and base.ignoreRangeAlpha
    if fallbackIgnoreRangeAlpha == nil then
        fallbackIgnoreRangeAlpha = DEFAULT_STYLE.ignoreRangeAlpha
    end
    local fallbackFrameLevelOffset = base and base.frameLevelOffset or DEFAULT_STYLE.frameLevelOffset

    local thickness = cfg and type(cfg.thickness) == "number" and cfg.thickness or fallbackThickness
    local inset = cfg and type(cfg.inset) == "number" and cfg.inset or fallbackInset
    local shadowAlpha = cfg and type(cfg.shadowAlpha) == "number" and cfg.shadowAlpha or fallbackShadowAlpha
    local cycleDuration = cfg and type(cfg.cycleDuration) == "number" and cfg.cycleDuration or fallbackCycleDuration
    local frameLevelOffset = cfg and type(cfg.frameLevelOffset) == "number" and cfg.frameLevelOffset
        or fallbackFrameLevelOffset

    local cornerAccents = fallbackCornerAccents
    if cfg and cfg.cornerAccents ~= nil then
        cornerAccents = cfg.cornerAccents == true
    end

    local ignoreRangeAlpha = fallbackIgnoreRangeAlpha
    if cfg and cfg.ignoreRangeAlpha ~= nil then
        ignoreRangeAlpha = cfg.ignoreRangeAlpha == true
    end

    return {
        color = NormalizeColor(cfg and cfg.color, fallbackColor),
        thickness = Clamp(thickness, THICKNESS_MIN, THICKNESS_MAX),
        inset = Clamp(inset, INSET_MIN, INSET_MAX),
        shadowAlpha = Clamp(shadowAlpha, SHADOW_ALPHA_MIN, SHADOW_ALPHA_MAX),
        cycleDuration = Clamp(cycleDuration, CYCLE_DURATION_MIN, CYCLE_DURATION_MAX),
        cornerAccents = cornerAccents,
        ignoreRangeAlpha = ignoreRangeAlpha,
        frameLevelOffset = frameLevelOffset,
    }
end

---@param tex Texture
---@param orientation "VERTICAL"|"HORIZONTAL"
---@param minAlpha number
---@param maxAlpha number
local function ApplyBlackGradient(tex, orientation, minAlpha, maxAlpha)
    if tex.SetGradient and CreateColor then
        tex:SetGradient(orientation, CreateColor(0, 0, 0, minAlpha), CreateColor(0, 0, 0, maxAlpha))
    elseif tex.SetGradientAlpha then
        tex:SetGradientAlpha(orientation, 0, 0, 0, minAlpha, 0, 0, 0, maxAlpha)
    end
end

---@param state table
---@param width number
---@param height number
local function UpdateGeometry(state, width, height)
    local style = state.style
    if not style then
        return
    end

    local overlay = state.overlay
    local pixel = GetPixelSize(overlay)
    local outlinePx = pixel
    local thicknessPx = style.thickness * pixel

    -- Layer 1: shadow vignette widths.
    local shadowWidth = SHADOW_MAX_PIXELS * pixel
    if width > 0 and height > 0 then
        local maxByFrame = math.min(width, height) * SHADOW_MAX_RATIO
        if maxByFrame < shadowWidth then
            shadowWidth = maxByFrame
        end
    end
    local shadows = state.shadows
    shadows.top:SetHeight(shadowWidth)
    shadows.bottom:SetHeight(shadowWidth)
    shadows.left:SetWidth(shadowWidth)
    shadows.right:SetWidth(shadowWidth)

    -- Layer 2: outer 1px black outline + inner colored base border.
    local outer = state.outerBorder
    outer.top:SetHeight(outlinePx)
    outer.bottom:SetHeight(outlinePx)
    outer.left:SetWidth(outlinePx)
    outer.right:SetWidth(outlinePx)

    local base = state.baseBorder
    base.top:ClearAllPoints()
    base.top:SetPoint("TOPLEFT", overlay, "TOPLEFT", outlinePx, -outlinePx)
    base.top:SetPoint("TOPRIGHT", overlay, "TOPRIGHT", -outlinePx, -outlinePx)
    base.top:SetHeight(thicknessPx)

    base.bottom:ClearAllPoints()
    base.bottom:SetPoint("BOTTOMLEFT", overlay, "BOTTOMLEFT", outlinePx, outlinePx)
    base.bottom:SetPoint("BOTTOMRIGHT", overlay, "BOTTOMRIGHT", -outlinePx, outlinePx)
    base.bottom:SetHeight(thicknessPx)

    base.left:ClearAllPoints()
    base.left:SetPoint("TOPLEFT", base.top, "BOTTOMLEFT", 0, 0)
    base.left:SetPoint("BOTTOMLEFT", base.bottom, "TOPLEFT", 0, 0)
    base.left:SetWidth(thicknessPx)

    base.right:ClearAllPoints()
    base.right:SetPoint("TOPRIGHT", base.top, "BOTTOMRIGHT", 0, 0)
    base.right:SetPoint("BOTTOMRIGHT", base.bottom, "TOPRIGHT", 0, 0)
    base.right:SetWidth(thicknessPx)

    -- Layer 3: clipping frames and diagonal sheen textures.
    local clips = state.clips
    clips.top:ClearAllPoints()
    clips.top:SetPoint("TOPLEFT", overlay, "TOPLEFT", outlinePx, -outlinePx)
    clips.top:SetPoint("TOPRIGHT", overlay, "TOPRIGHT", -outlinePx, -outlinePx)
    clips.top:SetHeight(thicknessPx)

    clips.bottom:ClearAllPoints()
    clips.bottom:SetPoint("BOTTOMLEFT", overlay, "BOTTOMLEFT", outlinePx, outlinePx)
    clips.bottom:SetPoint("BOTTOMRIGHT", overlay, "BOTTOMRIGHT", -outlinePx, outlinePx)
    clips.bottom:SetHeight(thicknessPx)

    clips.left:ClearAllPoints()
    clips.left:SetPoint("TOPLEFT", clips.top, "BOTTOMLEFT", 0, 0)
    clips.left:SetPoint("BOTTOMLEFT", clips.bottom, "TOPLEFT", 0, 0)
    clips.left:SetWidth(thicknessPx)

    clips.right:ClearAllPoints()
    clips.right:SetPoint("TOPRIGHT", clips.top, "BOTTOMRIGHT", 0, 0)
    clips.right:SetPoint("BOTTOMRIGHT", clips.bottom, "TOPRIGHT", 0, 0)
    clips.right:SetWidth(thicknessPx)

    if width > 0 and height > 0 then
        local diag = math.ceil(math.sqrt(width * width + height * height)) + SHEEN_DIAGONAL_PAD
        for i = 1, 4 do
            state.sheenTextures[i]:SetSize(diag, diag)
        end
    end

    -- Layer 4: optional tactical corner accents.
    local cornerThicknessPx = (style.thickness + 1) * pixel
    local armPx = CORNER_ARM_PIXELS * pixel
    if width > 0 and height > 0 then
        local maxArm = math.min(width, height) * 0.45
        if maxArm < armPx then
            armPx = maxArm
        end
    end
    local vArmPx = math.max(armPx - cornerThicknessPx, pixel)
    local corners = state.corners

    corners.topLeftH:SetSize(armPx, cornerThicknessPx)
    corners.topLeftV:ClearAllPoints()
    corners.topLeftV:SetPoint("TOPLEFT", overlay, "TOPLEFT", 0, -cornerThicknessPx)
    corners.topLeftV:SetSize(cornerThicknessPx, vArmPx)

    corners.topRightH:SetSize(armPx, cornerThicknessPx)
    corners.topRightV:ClearAllPoints()
    corners.topRightV:SetPoint("TOPRIGHT", overlay, "TOPRIGHT", 0, -cornerThicknessPx)
    corners.topRightV:SetSize(cornerThicknessPx, vArmPx)

    corners.bottomLeftH:SetSize(armPx, cornerThicknessPx)
    corners.bottomLeftV:ClearAllPoints()
    corners.bottomLeftV:SetPoint("BOTTOMLEFT", overlay, "BOTTOMLEFT", 0, cornerThicknessPx)
    corners.bottomLeftV:SetSize(cornerThicknessPx, vArmPx)

    corners.bottomRightH:SetSize(armPx, cornerThicknessPx)
    corners.bottomRightV:ClearAllPoints()
    corners.bottomRightV:SetPoint("BOTTOMRIGHT", overlay, "BOTTOMRIGHT", 0, cornerThicknessPx)
    corners.bottomRightV:SetSize(cornerThicknessPx, vArmPx)
end

---@param state table
local function StartAnimations(state)
    local style = state.style
    if not style then
        return
    end
    if state.activeDuration ~= style.cycleDuration or not state.animating then
        for i = 1, 4 do
            state.sheenRotations[i]:SetDuration(style.cycleDuration)
            state.sheenAnimGroups[i]:Stop()
        end
        for i = 1, 4 do
            state.sheenAnimGroups[i]:Play()
        end
        state.activeDuration = style.cycleDuration
        state.animating = true
    end
end

---@param state table
local function StopAnimations(state)
    if not state.animating then
        return
    end
    for i = 1, 4 do
        state.sheenAnimGroups[i]:Stop()
    end
    state.animating = false
end

---@param state table
---@param shouldAnimate boolean|nil
local function UpdateAppearance(state, shouldAnimate)
    local style = state.style
    local r, g, b = style.color.r, style.color.g, style.color.b

    -- Layer 1: shadow vignette.
    local shadows = state.shadows
    if style.shadowAlpha <= 0 then
        shadows.top:Hide()
        shadows.bottom:Hide()
        shadows.left:Hide()
        shadows.right:Hide()
    else
        local a = style.shadowAlpha
        shadows.top:Show()
        shadows.bottom:Show()
        shadows.left:Show()
        shadows.right:Show()
        ApplyBlackGradient(shadows.top, "VERTICAL", 0, a)
        ApplyBlackGradient(shadows.bottom, "VERTICAL", a, 0)
        ApplyBlackGradient(shadows.left, "HORIZONTAL", a, 0)
        ApplyBlackGradient(shadows.right, "HORIZONTAL", a, 0)
    end

    -- Layer 2: base colored border.
    local base = state.baseBorder
    base.top:SetColorTexture(r, g, b, BASE_BORDER_ALPHA)
    base.bottom:SetColorTexture(r, g, b, BASE_BORDER_ALPHA)
    base.left:SetColorTexture(r, g, b, BASE_BORDER_ALPHA)
    base.right:SetColorTexture(r, g, b, BASE_BORDER_ALPHA)

    -- Layer 3: sheen tint and synchronized rotation animation.
    for i = 1, 4 do
        state.sheenTextures[i]:SetVertexColor(r, g, b, 1)
    end

    if shouldAnimate ~= false then
        StartAnimations(state)
    else
        for i = 1, 4 do
            state.sheenRotations[i]:SetDuration(style.cycleDuration)
        end
        StopAnimations(state)
    end

    -- Layer 4: optional tactical corner accents (brightened toward white).
    if style.cornerAccents then
        local cr = r + (1 - r) * CORNER_BRIGHTEN
        local cg = g + (1 - g) * CORNER_BRIGHTEN
        local cb = b + (1 - b) * CORNER_BRIGHTEN
        for i = 1, #state.cornerTextures do
            state.cornerTextures[i]:SetColorTexture(cr, cg, cb, 1)
        end
        state.cornerFrame:Show()
    else
        state.cornerFrame:Hide()
    end

    if state.overlay.SetIgnoreParentAlpha then
        state.overlay:SetIgnoreParentAlpha(style.ignoreRangeAlpha)
    end
end

---@param state table
---@param anchorFrame Frame
local function AnchorOverlay(state, anchorFrame)
    local overlay = state.overlay
    local insetPx = state.style.inset * GetPixelSize(overlay)

    overlay:ClearAllPoints()
    overlay:SetPoint("TOPLEFT", anchorFrame, "TOPLEFT", insetPx, -insetPx)
    overlay:SetPoint("BOTTOMRIGHT", anchorFrame, "BOTTOMRIGHT", -insetPx, insetPx)
end

---@param state table
---@param anchorFrame Frame
local function SyncFrameLayering(state, anchorFrame)
    local overlay = state.overlay
    local strata = anchorFrame.GetFrameStrata and anchorFrame:GetFrameStrata() or nil
    local baseLevel = (anchorFrame.GetFrameLevel and anchorFrame:GetFrameLevel()) or 0
    local levelOffset = (state.style and state.style.frameLevelOffset) or DEFAULT_FRAME_LEVEL_OFFSET
    local overlayLevel = baseLevel + levelOffset

    if strata and overlay.SetFrameStrata then
        overlay:SetFrameStrata(strata)
    end
    if overlay.SetFrameLevel then
        overlay:SetFrameLevel(overlayLevel)
    end

    local clipLevel = overlayLevel + 1
    for i = 1, 4 do
        local clip = state.clipList[i]
        if strata and clip.SetFrameStrata then
            clip:SetFrameStrata(strata)
        end
        if clip.SetFrameLevel then
            clip:SetFrameLevel(clipLevel)
        end
    end

    if strata and state.cornerFrame.SetFrameStrata then
        state.cornerFrame:SetFrameStrata(strata)
    end
    if state.cornerFrame.SetFrameLevel then
        state.cornerFrame:SetFrameLevel(overlayLevel + 2)
    end
end

---@param parent Frame
---@param layer string
---@param sublevel integer
---@return Texture
local function CreateEdgeTexture(parent, layer, sublevel)
    local tex = parent:CreateTexture(nil, layer, nil, sublevel)
    ConfigurePixelSnap(tex, true)
    return tex
end

---@param parentFrame Frame
---@return table
local function CreateOverlayState(parentFrame)
    local overlay = CreateFrame("Frame", nil, parentFrame)
    overlay:EnableMouse(false)

    -- Layer 1: shadow vignette (BORDER, sublevel -2).
    local shadowTop = CreateEdgeTexture(overlay, "BORDER", -2)
    shadowTop:SetTexture(Textures.WHITE)
    shadowTop:SetPoint("TOPLEFT", overlay, "TOPLEFT", 0, 0)
    shadowTop:SetPoint("TOPRIGHT", overlay, "TOPRIGHT", 0, 0)

    local shadowBottom = CreateEdgeTexture(overlay, "BORDER", -2)
    shadowBottom:SetTexture(Textures.WHITE)
    shadowBottom:SetPoint("BOTTOMLEFT", overlay, "BOTTOMLEFT", 0, 0)
    shadowBottom:SetPoint("BOTTOMRIGHT", overlay, "BOTTOMRIGHT", 0, 0)

    local shadowLeft = CreateEdgeTexture(overlay, "BORDER", -2)
    shadowLeft:SetTexture(Textures.WHITE)
    shadowLeft:SetPoint("TOPLEFT", overlay, "TOPLEFT", 0, 0)
    shadowLeft:SetPoint("BOTTOMLEFT", overlay, "BOTTOMLEFT", 0, 0)

    local shadowRight = CreateEdgeTexture(overlay, "BORDER", -2)
    shadowRight:SetTexture(Textures.WHITE)
    shadowRight:SetPoint("TOPRIGHT", overlay, "TOPRIGHT", 0, 0)
    shadowRight:SetPoint("BOTTOMRIGHT", overlay, "BOTTOMRIGHT", 0, 0)

    -- Layer 2: outer 1px black anti-clash outline + inner base border (BORDER, sublevel 0).
    local outerTop = CreateEdgeTexture(overlay, "BORDER", 0)
    outerTop:SetColorTexture(0, 0, 0, OUTER_BORDER_ALPHA)
    outerTop:SetPoint("TOPLEFT", overlay, "TOPLEFT", 0, 0)
    outerTop:SetPoint("TOPRIGHT", overlay, "TOPRIGHT", 0, 0)

    local outerBottom = CreateEdgeTexture(overlay, "BORDER", 0)
    outerBottom:SetColorTexture(0, 0, 0, OUTER_BORDER_ALPHA)
    outerBottom:SetPoint("BOTTOMLEFT", overlay, "BOTTOMLEFT", 0, 0)
    outerBottom:SetPoint("BOTTOMRIGHT", overlay, "BOTTOMRIGHT", 0, 0)

    local outerLeft = CreateEdgeTexture(overlay, "BORDER", 0)
    outerLeft:SetColorTexture(0, 0, 0, OUTER_BORDER_ALPHA)
    outerLeft:SetPoint("TOPLEFT", outerTop, "BOTTOMLEFT", 0, 0)
    outerLeft:SetPoint("BOTTOMLEFT", outerBottom, "TOPLEFT", 0, 0)

    local outerRight = CreateEdgeTexture(overlay, "BORDER", 0)
    outerRight:SetColorTexture(0, 0, 0, OUTER_BORDER_ALPHA)
    outerRight:SetPoint("TOPRIGHT", outerTop, "BOTTOMRIGHT", 0, 0)
    outerRight:SetPoint("BOTTOMRIGHT", outerBottom, "TOPRIGHT", 0, 0)

    local baseTop = CreateEdgeTexture(overlay, "BORDER", 0)
    local baseBottom = CreateEdgeTexture(overlay, "BORDER", 0)
    local baseLeft = CreateEdgeTexture(overlay, "BORDER", 0)
    local baseRight = CreateEdgeTexture(overlay, "BORDER", 0)

    -- Layer 3: 4 clipped sheen frames with synchronized rotating textures.
    local clipNames = { "top", "bottom", "left", "right" }
    local clips = {}
    local clipList = {}
    local sheenTextures = {}
    local sheenAnimGroups = {}
    local sheenRotations = {}

    for i = 1, 4 do
        local clip = CreateFrame("Frame", nil, overlay)
        clip:EnableMouse(false)
        clip:SetClipsChildren(true)

        local tex = clip:CreateTexture(nil, "ARTWORK")
        ConfigurePixelSnap(tex, false)
        tex:SetTexture(Textures.FRAME_SHEEN)
        tex:SetBlendMode("ADD")
        tex:SetPoint("CENTER", overlay, "CENTER", 0, 0)

        local ag = tex:CreateAnimationGroup()
        ag:SetLooping("REPEAT")
        local rot = ag:CreateAnimation("Rotation")
        rot:SetDegrees(-360)
        rot:SetDuration(DEFAULT_STYLE.cycleDuration)

        clips[clipNames[i]] = clip
        clipList[i] = clip
        sheenTextures[i] = tex
        sheenAnimGroups[i] = ag
        sheenRotations[i] = rot
    end

    -- Layer 4: optional tactical corner accents (OVERLAY).
    local cornerFrame = CreateFrame("Frame", nil, overlay)
    cornerFrame:EnableMouse(false)
    cornerFrame:SetAllPoints(overlay)
    cornerFrame:Hide()

    local topLeftH = CreateEdgeTexture(cornerFrame, "OVERLAY", 0)
    topLeftH:SetPoint("TOPLEFT", overlay, "TOPLEFT", 0, 0)
    local topLeftV = CreateEdgeTexture(cornerFrame, "OVERLAY", 0)

    local topRightH = CreateEdgeTexture(cornerFrame, "OVERLAY", 0)
    topRightH:SetPoint("TOPRIGHT", overlay, "TOPRIGHT", 0, 0)
    local topRightV = CreateEdgeTexture(cornerFrame, "OVERLAY", 0)

    local bottomLeftH = CreateEdgeTexture(cornerFrame, "OVERLAY", 0)
    bottomLeftH:SetPoint("BOTTOMLEFT", overlay, "BOTTOMLEFT", 0, 0)
    local bottomLeftV = CreateEdgeTexture(cornerFrame, "OVERLAY", 0)

    local bottomRightH = CreateEdgeTexture(cornerFrame, "OVERLAY", 0)
    bottomRightH:SetPoint("BOTTOMRIGHT", overlay, "BOTTOMRIGHT", 0, 0)
    local bottomRightV = CreateEdgeTexture(cornerFrame, "OVERLAY", 0)

    local state = {
        overlay = overlay,
        shadows = {
            top = shadowTop,
            bottom = shadowBottom,
            left = shadowLeft,
            right = shadowRight,
        },
        outerBorder = {
            top = outerTop,
            bottom = outerBottom,
            left = outerLeft,
            right = outerRight,
        },
        baseBorder = {
            top = baseTop,
            bottom = baseBottom,
            left = baseLeft,
            right = baseRight,
        },
        clips = clips,
        clipList = clipList,
        sheenTextures = sheenTextures,
        sheenAnimGroups = sheenAnimGroups,
        sheenRotations = sheenRotations,
        cornerFrame = cornerFrame,
        corners = {
            topLeftH = topLeftH,
            topLeftV = topLeftV,
            topRightH = topRightH,
            topRightV = topRightV,
            bottomLeftH = bottomLeftH,
            bottomLeftV = bottomLeftV,
            bottomRightH = bottomRightH,
            bottomRightV = bottomRightV,
        },
        cornerTextures = {
            topLeftH,
            topLeftV,
            topRightH,
            topRightV,
            bottomLeftH,
            bottomLeftV,
            bottomRightH,
            bottomRightV,
        },
        style = nil,
        activeDuration = nil,
        animating = false,
    }

    overlay:SetScript("OnSizeChanged", function(_, w, h)
        if not CanAccessObject(overlay) then
            return
        end
        if type(w) == "number" and type(h) == "number" and w > 0 and h > 0 then
            UpdateGeometry(state, w, h)
        end
    end)

    return state
end

---@param parentFrame Frame
---@return table
local function AcquireState(parentFrame)
    local count = #overlayPool
    local state
    if count > 0 then
        state = overlayPool[count]
        overlayPool[count] = nil
        state.overlay:SetParent(parentFrame)
    else
        state = CreateOverlayState(parentFrame)
    end
    return state
end

---@param state table
local function ReleaseState(state)
    state.animating = false
    state.activeDuration = nil
    state.style = nil

    local overlay = state.overlay
    if not CanAccessObject(overlay) then
        return
    end

    for i = 1, 4 do
        state.sheenAnimGroups[i]:Stop()
    end

    overlay:ClearAllPoints()
    overlay:Hide()
    if UIParent then
        overlay:SetParent(UIParent)
    end

    overlayPool[#overlayPool + 1] = state
end

---@param targetFrame Frame
---@return table
local function AcquireManaged(targetFrame)
    local state = AcquireState(targetFrame)
    activeOverlays[targetFrame] = state
    return state
end

---@param targetFrame Frame
---@param state table
local function ReleaseManaged(targetFrame, state)
    activeOverlays[targetFrame] = nil
    ReleaseState(state)
end

---@param state table
---@param anchorFrame Frame|nil
---@return number, number
local function GetCurrentSize(state, anchorFrame)
    if anchorFrame then
        local hostW = anchorFrame.GetWidth and anchorFrame:GetWidth() or 0
        local hostH = anchorFrame.GetHeight and anchorFrame:GetHeight() or 0
        if hostW > 0 and hostH > 0 then
            local insetPx = state.style.inset * GetPixelSize(state.overlay)
            return math.max(hostW - insetPx * 2, 0), math.max(hostH - insetPx * 2, 0)
        end
    end
    local w = state.overlay.GetWidth and state.overlay:GetWidth() or 0
    local h = state.overlay.GetHeight and state.overlay:GetHeight() or 0
    return w, h
end

---Applies a highlight overlay to `targetFrame`, or hot-updates it if already active.
---@param targetFrame Frame
---@param styleConfig table|nil
function FrameHighlight.Apply(targetFrame, styleConfig)
    if not targetFrame or not CanAccessObject(targetFrame) then
        return
    end
    if activeOverlays[targetFrame] then
        FrameHighlight.UpdateStyle(targetFrame, styleConfig)
        return
    end

    local state = AcquireManaged(targetFrame)
    state.style = ResolveStyle(styleConfig, nil)
    SyncFrameLayering(state, targetFrame)
    AnchorOverlay(state, targetFrame)
    local w, h = GetCurrentSize(state, targetFrame)
    UpdateGeometry(state, w, h)
    UpdateAppearance(state)
    state.overlay:Show()
end

---Hot-updates style parameters on an already-highlighted `targetFrame`.
---Unspecified keys keep their current values; rotation animations are not restarted unless `cycleDuration` changes.
---@param targetFrame Frame
---@param styleConfig table|nil
function FrameHighlight.UpdateStyle(targetFrame, styleConfig)
    if not targetFrame or not CanAccessObject(targetFrame) then
        return
    end
    local state = activeOverlays[targetFrame]
    if not state or not CanAccessObject(state.overlay) then
        return
    end

    local previousInset = state.style and state.style.inset
    state.style = ResolveStyle(styleConfig, state.style)
    SyncFrameLayering(state, targetFrame)
    if previousInset ~= state.style.inset then
        AnchorOverlay(state, targetFrame)
    end
    local w, h = GetCurrentSize(state, targetFrame)
    UpdateGeometry(state, w, h)
    UpdateAppearance(state)
end

---Removes and recycles the highlight overlay on `targetFrame`.
---@param targetFrame Frame
function FrameHighlight.Clear(targetFrame)
    if not targetFrame then
        return
    end
    local state = activeOverlays[targetFrame]
    if not state then
        return
    end
    ReleaseManaged(targetFrame, state)
end

---Removes and recycles all active imperative highlight overlays (does not affect `Attach` handles).
function FrameHighlight.ClearAll()
    local targets = {}
    for targetFrame in pairs(activeOverlays) do
        targets[#targets + 1] = targetFrame
    end
    for i = 1, #targets do
        local targetFrame = targets[i]
        local state = activeOverlays[targetFrame]
        if state then
            ReleaseManaged(targetFrame, state)
        end
    end
end

---Returns whether `targetFrame` currently has an active imperative highlight overlay.
---@param targetFrame Frame|nil
---@return boolean
function FrameHighlight.IsHighlighted(targetFrame)
    return targetFrame ~= nil and activeOverlays[targetFrame] ~= nil
end

---Batch hot-updates all currently highlighted imperative frames. Omit `color` to preserve per-frame colors.
---@param styleConfig table|nil
function FrameHighlight.UpdateAllStyles(styleConfig)
    for targetFrame in pairs(activeOverlays) do
        FrameHighlight.UpdateStyle(targetFrame, styleConfig)
    end
end

---Attaches a pooled highlight overlay with decoupled parent (visibility) and anchor (geometry/strata).
---Animations start immediately without hooking `parentFrame`, and lifecycle is independent of imperative mode.
---@param parentFrame Frame
---@param anchorFrame Frame|nil
---@param styleConfig table|nil
---@return FrameHighlightHandle|nil
function FrameHighlight.Attach(parentFrame, anchorFrame, styleConfig)
    if not parentFrame or not CanAccessObject(parentFrame) then
        return nil
    end

    local state = AcquireState(parentFrame)
    local currentAnchor = nil
    state.style = ResolveStyle(styleConfig, nil)
    UpdateAppearance(state, false)

    local handle = {}

    function handle:SetAnchor(newAnchorFrame)
        if not state or not CanAccessObject(state.overlay) then
            return false
        end
        if newAnchorFrame and not CanAccessObject(newAnchorFrame) then
            return false
        end
        currentAnchor = newAnchorFrame
        if not newAnchorFrame then
            StopAnimations(state)
            state.overlay:ClearAllPoints()
            state.overlay:Hide()
            return true
        end
        SyncFrameLayering(state, newAnchorFrame)
        AnchorOverlay(state, newAnchorFrame)
        state.overlay:Show()
        local w, h = GetCurrentSize(state, newAnchorFrame)
        UpdateGeometry(state, w, h)
        StartAnimations(state)
        return true
    end

    function handle:UpdateStyle(newStyleConfig)
        if not state or not CanAccessObject(state.overlay) then
            return false
        end
        local previousInset = state.style and state.style.inset
        state.style = ResolveStyle(newStyleConfig, state.style)
        UpdateAppearance(state, currentAnchor ~= nil)
        if currentAnchor and CanAccessObject(currentAnchor) then
            SyncFrameLayering(state, currentAnchor)
            if previousInset ~= state.style.inset then
                AnchorOverlay(state, currentAnchor)
            end
            local w, h = GetCurrentSize(state, currentAnchor)
            UpdateGeometry(state, w, h)
        end
        return true
    end

    function handle:GetAnchor()
        return currentAnchor
    end

    function handle:Release()
        if not state then
            return
        end
        local released = state
        state = nil
        currentAnchor = nil
        ReleaseState(released)
    end

    handle:SetAnchor(anchorFrame)
    return handle
end
