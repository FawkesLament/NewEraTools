-- Reusable floating multi-hit timeline ruler with LayoutEditor registration and Edit Mode preview.
local _, ns = ...
local Assets = ns.Assets
local Theme = ns.Theme
local Widgets = ns.Widgets
local Timer = ns.Api.Timer

local Colors = Theme.Colors
local Fonts = Theme.Fonts

local STYLE = {
    WINDOW_PADDING_X = 48,
    WINDOW_HEIGHT = 40,
    BAR_HEIGHT = 3,
    BAR_OFFSET_Y = -4,
    BACKDROP_PAD_X = 40,
    BACKDROP_HALF_HEIGHT = 17,

    TICK_NORMAL_W = 2,
    TICK_NORMAL_H = 11,
    TICK_ASSIGNED_W = 4,
    TICK_ASSIGNED_H = 19,

    DIGIT_SIZE = 14,
    DIGIT_GAP = 2,

    PLAYHEAD_TRAIL_WIDTH = 18,
    PLAYHEAD_HALO_W = 6,
    PLAYHEAD_HALO_H = 24,
    PLAYHEAD_GLOW_W = 4,
    PLAYHEAD_GLOW_H = 22,
    PLAYHEAD_CORE_W = 2,
    PLAYHEAD_CORE_H = 20,
    PLAYHEAD_CARET_SIZE = 8,
    PLAYHEAD_CARET_GAP = 1,

    PULSE_SPEED = 8,
    COMPLETED_NORMAL_ALPHA = 0.18,
    COMPLETED_ASSIGNED_ALPHA = 0.18,
}

---@param r number
---@param g number
---@param b number
---@param a number
---@return table|nil
local function PrecreateColor(r, g, b, a)
    if CreateColor then
        return CreateColor(r, g, b, a)
    end
    return nil
end

-- Pre-created colors so ApplyState never allocates tables or ColorMixin objects per frame.
local PALETTE = {
    BAR_SWEPT = { r = 0.85, g = 0.90, b = 0.95, a = 0.18 },
    BAR_UNSWEPT = { r = 0.92, g = 0.95, b = 0.98, a = 0.80 },

    TICK_NORMAL = { r = 0.95, g = 0.97, b = 1.0, a = 0.85 },
    TICK_NORMAL_ACTIVE = { r = 0.98, g = 0.99, b = 1.0, a = 0.95 },
    TICK_ASSIGNED = { r = 1.0, g = 0.84, b = 0.22, a = 1.0 },
    TICK_ASSIGNED_ACTIVE = { r = 1.0, g = 0.96, b = 0.72, a = 1.0 },
    DIGIT_ASSIGNED = { r = 1.0, g = 0.90, b = 0.45, a = 1.0 },
    FLASH = { r = 1.0, g = 1.0, b = 1.0, a = 1.0 },

    PLAYHEAD_HALO = { r = 0, g = 0, b = 0, a = 0.28 },
    PLAYHEAD_GLOW = { r = 1.0, g = 1.0, b = 1.0, a = 0.25 },
    PLAYHEAD_CORE = { r = 1.0, g = 1.0, b = 1.0, a = 1.0 },

    GRADIENT_BACKDROP_CENTER = PrecreateColor(0, 0, 0, 0.48),
    GRADIENT_BACKDROP_EDGE = PrecreateColor(0, 0, 0, 0),
    GRADIENT_TRAIL_START = PrecreateColor(1, 1, 1, 0),
    GRADIENT_TRAIL_END = PrecreateColor(1, 1, 1, 0.40),
}

---@class HitTimelineNodeState
---@field hit integer
---@field status "pending"|"active"|"completed"
---@field flashing boolean
---@field assigned boolean

---@class HitTimelineState
---@field elapsed number
---@field progress number
---@field activeHit integer|nil
---@field nodes HitTimelineNodeState[]

---@class HitTimelineNodeFrames
---@field tickFrame Frame
---@field core Texture
---@field label FontString

---@class HitTimelineBindOptions
---@field layoutId string
---@field label string
---@field name string
---@field barWidth number
---@field hitCount integer
---@field hitFraction fun(index: integer): number
---@field duration number
---@field isEnabled fun(): boolean
---@field getPosition fun(): FloatingWindowPosition
---@field setPosition fun(position: FloatingWindowPosition)
---@field getDefaultPosition (fun(): FloatingWindowPosition)|nil  Defaults to HitTimeline.DefaultPosition.
---@field getLiveState fun(elapsed: number, assigned: any): HitTimelineState
---@field getPreviewState fun(loopElapsed: number): HitTimelineState
---@field beginPreviewClock fun()
---@field getPreviewElapsed fun(): number
---@field endPreviewClock fun()

---@class HitTimelineBinding
---@field LAYOUT_ID string
---@field Ensure fun(): Frame
---@field Update fun()
---@field Start fun(beginAt: number, assigned: any, rate: number|nil)
---@field SetAssigned fun(assigned: any)
---@field Stop fun()

local HitTimeline = {}
ns.HitTimeline = HitTimeline

---Factory anchor shared by HitTimeline instances. Returns a fresh table on every call.
---@return FloatingWindowPosition
function HitTimeline.DefaultPosition()
    return ns.Position.DefaultHitTimeline()
end

local function PaintTexture(texture, color, alpha)
    texture:SetVertexColor(color.r, color.g, color.b, alpha or color.a or 1)
end

local function ApplyGradient(texture, orientation, minColor, maxColor, minR, minG, minB, minA, maxR, maxG, maxB, maxA)
    if texture.SetGradient and minColor and maxColor then
        texture:SetGradient(orientation, minColor, maxColor)
    elseif texture.SetGradientAlpha then
        texture:SetGradientAlpha(orientation, minR, minG, minB, minA, maxR, maxG, maxB, maxA)
    else
        texture:SetVertexColor((minR + maxR) * 0.5, (minG + maxG) * 0.5, (minB + maxB) * 0.5, (minA + maxA) * 0.5)
    end
end

---@return number
local function MainPanelScale()
    local mainPanel = ns.MainPanel
    if mainPanel and mainPanel.GetScale then
        return mainPanel.GetScale()
    end
    return 1
end

---Creates an independent boss-owned hit-timeline instance registered with LayoutEditor.
---@param options HitTimelineBindOptions
---@return HitTimelineBinding
function HitTimeline.Bind(options)
    local barWidth = options.barWidth
    local windowWidth = barWidth + STYLE.WINDOW_PADDING_X
    local hitCount = options.hitCount
    local duration = options.duration

    local window
    local bar
    local remainingFill
    local playheadFrame
    local playheadTrail
    ---@type HitTimelineNodeFrames[]
    local nodes
    local layoutRegistered = false
    local layoutEditing = false
    ---@type number|nil
    local liveBeginAt
    local liveRate = 1
    local liveAssigned
    local scaleListening = false

    ---@param frame Frame
    local function ApplyScale(frame)
        local scale = MainPanelScale()
        local oldScale = frame:GetScale() or 1
        if math.abs(oldScale - scale) < 0.001 then
            return
        end
        frame:SetScale(scale)
        ns.LayoutEditor.ApplyPosition(frame, options.getPosition())
    end

    local function ListenForScale()
        if scaleListening then
            return
        end
        local mainPanel = ns.MainPanel
        if not mainPanel or not mainPanel.OnScaleChanged then
            return
        end
        scaleListening = true
        mainPanel.OnScaleChanged(function(scale)
            if not window then
                return
            end
            window:SetScale(scale)
            ns.LayoutEditor.ApplyPosition(window, options.getPosition())
        end)
    end

    ---@param state HitTimelineState
    local function ApplyState(state)
        if not window or not bar or not remainingFill or not nodes or not playheadFrame then
            return
        end

        local progress = state.progress
        if progress >= 1 then
            remainingFill:Hide()
        else
            local clampedProgress = progress > 0 and progress or 0
            local remainingWidth = (1 - clampedProgress) * barWidth
            if remainingWidth <= 0 then
                remainingFill:Hide()
            else
                remainingFill:SetWidth(remainingWidth)
                remainingFill:Show()
            end
        end

        if progress <= 0 or progress >= 1 then
            playheadFrame:Hide()
        else
            local playheadX = progress * barWidth
            playheadFrame:ClearAllPoints()
            playheadFrame:SetPoint("CENTER", bar, "LEFT", playheadX, 0)
            local trailWidth = math.min(STYLE.PLAYHEAD_TRAIL_WIDTH, playheadX)
            if trailWidth <= 0 then
                playheadTrail:Hide()
            else
                playheadTrail:SetWidth(trailWidth)
                playheadTrail:Show()
            end
            playheadFrame:Show()
        end

        local pulseClock = liveBeginAt and ((Timer.GetTime() - liveBeginAt) * liveRate) or options.getPreviewElapsed()
        local pulse = 0.5 + 0.5 * math.sin(pulseClock * STYLE.PULSE_SPEED)
        local invPulse = 1 - pulse

        for index = 1, hitCount do
            local node = nodes[index]
            local nodeState = state.nodes[index]
            local assigned = nodeState.assigned == true

            if assigned then
                node.core:SetSize(STYLE.TICK_ASSIGNED_W, STYLE.TICK_ASSIGNED_H)
                node.label:Show()
            else
                node.core:SetSize(STYLE.TICK_NORMAL_W, STYLE.TICK_NORMAL_H)
                node.label:Hide()
            end

            if nodeState.flashing then
                PaintTexture(node.core, PALETTE.FLASH)
                if assigned then
                    node.label:SetTextColor(Widgets.UnpackColor(PALETTE.FLASH))
                end
            elseif nodeState.status == "completed" then
                if assigned then
                    PaintTexture(node.core, PALETTE.TICK_ASSIGNED, STYLE.COMPLETED_ASSIGNED_ALPHA)
                    node.label:SetTextColor(
                        PALETTE.DIGIT_ASSIGNED.r,
                        PALETTE.DIGIT_ASSIGNED.g,
                        PALETTE.DIGIT_ASSIGNED.b,
                        STYLE.COMPLETED_ASSIGNED_ALPHA
                    )
                else
                    PaintTexture(node.core, PALETTE.TICK_NORMAL, STYLE.COMPLETED_NORMAL_ALPHA)
                end
            elseif nodeState.status == "active" then
                if assigned then
                    local base = PALETTE.TICK_ASSIGNED
                    local hi = PALETTE.TICK_ASSIGNED_ACTIVE
                    node.core:SetVertexColor(
                        base.r * invPulse + hi.r * pulse,
                        base.g * invPulse + hi.g * pulse,
                        base.b * invPulse + hi.b * pulse,
                        1
                    )
                    node.label:SetTextColor(Widgets.UnpackColor(PALETTE.DIGIT_ASSIGNED))
                else
                    PaintTexture(node.core, PALETTE.TICK_NORMAL_ACTIVE)
                end
            else
                if assigned then
                    PaintTexture(node.core, PALETTE.TICK_ASSIGNED)
                    node.label:SetTextColor(Widgets.UnpackColor(PALETTE.DIGIT_ASSIGNED))
                else
                    PaintTexture(node.core, PALETTE.TICK_NORMAL)
                end
            end
        end
    end

    local function HideWindow()
        if window then
            window:SetScript("OnUpdate", nil)
            window:Hide()
        end
    end

    local function TickLive()
        if not liveBeginAt then
            HideWindow()
            return
        end
        local elapsed = (Timer.GetTime() - liveBeginAt) * liveRate
        if elapsed >= duration then
            liveBeginAt = nil
            liveRate = 1
            liveAssigned = nil
            HideWindow()
            return
        end
        ApplyState(options.getLiveState(elapsed, liveAssigned))
    end

    local function ShowLive()
        if not window then
            return
        end
        ApplyScale(window)
        window:Show()
        window:Raise()
        window:SetScript("OnUpdate", function()
            TickLive()
        end)
        TickLive()
    end

    local function StartPreview()
        options.beginPreviewClock()
        ApplyState(options.getPreviewState(options.getPreviewElapsed()))
        window:Show()
        window:Raise()
        window:SetScript("OnUpdate", function()
            ApplyState(options.getPreviewState(options.getPreviewElapsed()))
        end)
    end

    ---@type HitTimelineBinding
    local binding = {
        LAYOUT_ID = options.layoutId,
    }

    local function Register(frame)
        if layoutRegistered then
            return
        end
        layoutRegistered = true
        ns.LayoutEditor.Register({
            id = options.layoutId,
            label = options.label,
            frame = frame,
            global = false,
            isEnabled = options.isEnabled,
            getPosition = options.getPosition,
            setPosition = options.setPosition,
            getDefaultPosition = options.getDefaultPosition or HitTimeline.DefaultPosition,
            onEditBegin = function()
                layoutEditing = true
                binding.Ensure()
                StartPreview()
            end,
            onEditEnd = function()
                layoutEditing = false
                options.endPreviewClock()
                binding.Update()
            end,
        })
    end

    local function CreateWindow()
        local frame = Widgets.CreateSurface(UIParent, Colors.Overlay.TRANSPARENT, nil, options.name)
        frame:SetFrameStrata("MEDIUM")
        frame:SetToplevel(true)
        frame:SetClampedToScreen(true)
        frame:EnableMouse(false)
        frame:SetSize(windowWidth, STYLE.WINDOW_HEIGHT)
        frame:SetScale(MainPanelScale())
        ns.LayoutEditor.ApplyPosition(frame, options.getPosition())
        frame:Hide()

        -- Layer B: Borderless lightweight track (faded swept base + bright unswept overlay).
        bar = frame:CreateTexture(nil, "BORDER", nil, 0)
        bar:SetTexture(Assets.Textures.WHITE)
        bar:SetSize(barWidth, STYLE.BAR_HEIGHT)
        bar:SetPoint("CENTER", frame, "CENTER", 0, STYLE.BAR_OFFSET_Y)
        PaintTexture(bar, PALETTE.BAR_SWEPT)

        remainingFill = frame:CreateTexture(nil, "BORDER", nil, 1)
        remainingFill:SetTexture(Assets.Textures.WHITE)
        remainingFill:SetSize(barWidth, STYLE.BAR_HEIGHT)
        remainingFill:SetPoint("RIGHT", bar, "RIGHT")
        PaintTexture(remainingFill, PALETTE.BAR_UNSWEPT)

        -- Layer A: Soft borderless feathered dark band carrying contrast over bright ground effects.
        local backdropWidth = barWidth + STYLE.BACKDROP_PAD_X
        local backdropTop = frame:CreateTexture(nil, "BACKGROUND", nil, -2)
        backdropTop:SetTexture(Assets.Textures.WHITE)
        backdropTop:SetSize(backdropWidth, STYLE.BACKDROP_HALF_HEIGHT)
        backdropTop:SetPoint("BOTTOM", bar, "CENTER", 0, 0)
        ApplyGradient(
            backdropTop,
            "VERTICAL",
            PALETTE.GRADIENT_BACKDROP_CENTER,
            PALETTE.GRADIENT_BACKDROP_EDGE,
            0,
            0,
            0,
            0.48,
            0,
            0,
            0,
            0
        )

        local backdropBottom = frame:CreateTexture(nil, "BACKGROUND", nil, -2)
        backdropBottom:SetTexture(Assets.Textures.WHITE)
        backdropBottom:SetSize(backdropWidth, STYLE.BACKDROP_HALF_HEIGHT)
        backdropBottom:SetPoint("TOP", bar, "CENTER", 0, 0)
        ApplyGradient(
            backdropBottom,
            "VERTICAL",
            PALETTE.GRADIENT_BACKDROP_EDGE,
            PALETTE.GRADIENT_BACKDROP_CENTER,
            0,
            0,
            0,
            0,
            0,
            0,
            0,
            0.48
        )

        -- Layer C: Clean borderless vertical hit ticks.
        local digitStyle = Theme.FontStyles[Fonts.OVERLAY_DIGIT]
        nodes = {}
        for index = 1, hitCount do
            local tickFrame = CreateFrame("Frame", nil, frame)
            tickFrame:SetSize(STYLE.TICK_ASSIGNED_W, STYLE.TICK_ASSIGNED_H)
            tickFrame:SetFrameLevel(frame:GetFrameLevel() + 1)
            tickFrame:EnableMouse(false)
            local x = options.hitFraction(index) * barWidth
            tickFrame:SetPoint("CENTER", bar, "LEFT", x, 0)

            local core = tickFrame:CreateTexture(nil, "ARTWORK", nil, 0)
            core:SetTexture(Assets.Textures.WHITE)
            core:SetSize(STYLE.TICK_NORMAL_W, STYLE.TICK_NORMAL_H)
            core:SetPoint("CENTER", tickFrame, "CENTER", 0, 0)
            PaintTexture(core, PALETTE.TICK_NORMAL)

            local label = Widgets.CreateLabel(tickFrame, Fonts.OVERLAY_DIGIT, tostring(index))
            label:SetFont(digitStyle.path or STANDARD_TEXT_FONT, STYLE.DIGIT_SIZE, "OUTLINE")
            label:SetTextColor(Widgets.UnpackColor(PALETTE.DIGIT_ASSIGNED))
            if label.SetShadowOffset then
                label:SetShadowOffset(1, -1)
            end
            if label.SetShadowColor then
                label:SetShadowColor(0, 0, 0, 0.85)
            end
            label:SetJustifyH("CENTER")
            label:SetPoint("BOTTOM", core, "TOP", 0, STYLE.DIGIT_GAP)
            label:Hide()

            nodes[index] = {
                tickFrame = tickFrame,
                core = core,
                label = label,
            }
        end
        frame.hitNodes = nodes

        -- Layer D: Borderless crisp scanning playhead above all ticks.
        playheadFrame = CreateFrame("Frame", nil, frame)
        playheadFrame:SetSize(STYLE.PLAYHEAD_HALO_W, STYLE.PLAYHEAD_HALO_H)
        playheadFrame:SetFrameLevel(frame:GetFrameLevel() + 2)
        playheadFrame:EnableMouse(false)
        playheadFrame:SetPoint("CENTER", bar, "LEFT", 0, 0)
        playheadFrame:Hide()

        playheadTrail = playheadFrame:CreateTexture(nil, "OVERLAY", nil, 0)
        playheadTrail:SetTexture(Assets.Textures.WHITE)
        playheadTrail:SetSize(STYLE.PLAYHEAD_TRAIL_WIDTH, STYLE.BAR_HEIGHT)
        playheadTrail:SetPoint("RIGHT", playheadFrame, "CENTER", 0, 0)
        ApplyGradient(
            playheadTrail,
            "HORIZONTAL",
            PALETTE.GRADIENT_TRAIL_START,
            PALETTE.GRADIENT_TRAIL_END,
            1,
            1,
            1,
            0,
            1,
            1,
            1,
            0.40
        )
        playheadTrail:Hide()

        local playheadHalo = playheadFrame:CreateTexture(nil, "OVERLAY", nil, 1)
        playheadHalo:SetTexture(Assets.Textures.WHITE)
        playheadHalo:SetSize(STYLE.PLAYHEAD_HALO_W, STYLE.PLAYHEAD_HALO_H)
        playheadHalo:SetPoint("CENTER", playheadFrame, "CENTER", 0, 0)
        PaintTexture(playheadHalo, PALETTE.PLAYHEAD_HALO)

        local playheadGlow = playheadFrame:CreateTexture(nil, "OVERLAY", nil, 2)
        playheadGlow:SetTexture(Assets.Textures.WHITE)
        if playheadGlow.SetBlendMode then
            playheadGlow:SetBlendMode("ADD")
        end
        playheadGlow:SetSize(STYLE.PLAYHEAD_GLOW_W, STYLE.PLAYHEAD_GLOW_H)
        playheadGlow:SetPoint("CENTER", playheadFrame, "CENTER", 0, 0)
        PaintTexture(playheadGlow, PALETTE.PLAYHEAD_GLOW)

        local playheadCore = playheadFrame:CreateTexture(nil, "OVERLAY", nil, 3)
        playheadCore:SetTexture(Assets.Textures.WHITE)
        playheadCore:SetSize(STYLE.PLAYHEAD_CORE_W, STYLE.PLAYHEAD_CORE_H)
        playheadCore:SetPoint("CENTER", playheadFrame, "CENTER", 0, 0)
        PaintTexture(playheadCore, PALETTE.PLAYHEAD_CORE)

        local glyphStyle = Theme.FontStyles[Fonts.GLYPH]
        local playheadCaret = Widgets.CreateLabel(playheadFrame, Fonts.GLYPH, Assets.Glyphs.SORT_DESC)
        playheadCaret:SetFont(glyphStyle.path or STANDARD_TEXT_FONT, STYLE.PLAYHEAD_CARET_SIZE, "OUTLINE")
        playheadCaret:SetTextColor(Widgets.UnpackColor(PALETTE.PLAYHEAD_CORE))
        playheadCaret:SetJustifyH("CENTER")
        playheadCaret:SetPoint("BOTTOM", playheadCore, "TOP", 0, STYLE.PLAYHEAD_CARET_GAP)

        frame.remainingFill = remainingFill
        frame.playhead = {
            frame = playheadFrame,
            trail = playheadTrail,
            halo = playheadHalo,
            glow = playheadGlow,
            core = playheadCore,
            caret = playheadCaret,
        }

        ListenForScale()
        Register(frame)
        return frame
    end

    function binding.Ensure()
        window = window or CreateWindow()
        ApplyScale(window)
        return window
    end

    function binding.Update()
        if layoutEditing then
            return
        end
        if liveBeginAt then
            ShowLive()
            return
        end
        HideWindow()
    end

    ---@param beginAt number
    ---@param assigned any
    ---@param rate number|nil
    function binding.Start(beginAt, assigned, rate)
        liveBeginAt = beginAt
        liveRate = (type(rate) == "number" and rate > 0) and rate or 1
        liveAssigned = assigned
        if layoutEditing then
            return
        end
        if not options.isEnabled() then
            liveBeginAt = nil
            liveRate = 1
            liveAssigned = nil
            HideWindow()
            return
        end
        binding.Ensure()
        ShowLive()
    end

    ---@param assigned any
    function binding.SetAssigned(assigned)
        liveAssigned = assigned
        if layoutEditing or not liveBeginAt or not window or not window:IsShown() then
            return
        end
        TickLive()
    end

    function binding.Stop()
        liveBeginAt = nil
        liveRate = 1
        liveAssigned = nil
        if layoutEditing then
            return
        end
        HideWindow()
    end

    return binding
end
