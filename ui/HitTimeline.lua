-- Reusable floating multi-hit timeline bar with LayoutEditor registration and Edit Mode preview.
local _, ns = ...
local Assets = ns.Assets
local Theme = ns.Theme
local Widgets = ns.Widgets
local Timer = ns.Api.Timer

local Colors = Theme.Colors
local Fonts = Theme.Fonts

local WINDOW_PADDING_X = 48
local WINDOW_HEIGHT = 52
local BAR_HEIGHT = 6
local BAR_OFFSET_Y = -4
local NODE_SIZE = 22
local NODE_ASSIGNED_SIZE = 24
local DIGIT_SIZE = 14
local GLOW_SIZE = 30
local GLOW_ASSIGNED_SIZE = 34
local RING_SIZE = 30
local ARROW_SIZE = 10
local ARROW_GAP = 0
local PULSE_SPEED = 8

-- Cool ice-blue fills with gold accents on assigned hits.
local COLOR_FILL = { r = 125 / 255, g = 214 / 255, b = 1, a = 1 }
local COLOR_COMPLETED = { r = 0.86, g = 0.92, b = 0.98, a = 1 }
local COLOR_PENDING = { r = 0.28, g = 0.30, b = 0.34, a = 1 }
local COLOR_BAR_BG = { r = 0.16, g = 0.17, b = 0.20, a = 1 }
local COLOR_FLASH = { r = 0.95, g = 0.98, b = 1, a = 1 }
local COLOR_GLOW = { r = 0.55, g = 0.82, b = 1, a = 1 }
local COLOR_ASSIGNED_RING = { r = 0.93, g = 0.70, b = 0.22, a = 1 }
local COLOR_NODE_TEXT = { r = 0.95, g = 0.98, b = 1, a = 1 }
local COLOR_NODE_TEXT_PENDING = { r = 0.55, g = 0.58, b = 0.62, a = 1 }
local COLOR_NODE_TEXT_DONE = { r = 0.22, g = 0.32, b = 0.42, a = 1 }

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
---@field glowFrame Frame
---@field glow Texture
---@field ringFrame Frame
---@field ring Texture
---@field nodeFrame Frame
---@field fill Texture
---@field label FontString
---@field arrow FontString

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

---@return number
local function MainPanelScale()
    local mainPanel = ns.MainPanel
    if mainPanel and mainPanel.GetScale then
        return mainPanel.GetScale()
    end
    return 1
end

---@param parent Frame
---@param size number
---@param drawLayer string
---@return Frame, Texture
local function CreateCircle(parent, size, drawLayer)
    local frame = CreateFrame("Frame", nil, parent)
    frame:SetSize(size, size)
    frame:EnableMouse(false)
    local texture = frame:CreateTexture(nil, drawLayer)
    texture:SetAllPoints()
    texture:SetTexture(Assets.Textures.WHITE)
    local mask = frame:CreateMaskTexture()
    mask:SetAllPoints()
    mask:SetTexture(Assets.Textures.CIRCLE_MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    texture:AddMaskTexture(mask)
    return frame, texture
end

---Creates an independent boss-owned hit-timeline instance registered with LayoutEditor.
---@param options HitTimelineBindOptions
---@return HitTimelineBinding
function HitTimeline.Bind(options)
    local barWidth = options.barWidth
    local windowWidth = barWidth + WINDOW_PADDING_X
    local hitCount = options.hitCount
    local duration = options.duration

    local window
    local fill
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
        if not window or not fill or not nodes then
            return
        end
        local fillWidth = state.progress * barWidth
        if fillWidth <= 0 then
            fill:Hide()
        else
            fill:SetWidth(math.max(fillWidth, 1))
            fill:Show()
        end

        local pulseClock = liveBeginAt and ((Timer.GetTime() - liveBeginAt) * liveRate) or options.getPreviewElapsed()
        local pulse = 0.4 + 0.6 * (0.5 + 0.5 * math.sin(pulseClock * PULSE_SPEED))
        for index = 1, hitCount do
            local node = nodes[index]
            local nodeState = state.nodes[index]
            node.label:SetText(tostring(index))
            if nodeState.assigned then
                node.glowFrame:SetSize(GLOW_ASSIGNED_SIZE, GLOW_ASSIGNED_SIZE)
                node.ringFrame:SetSize(RING_SIZE, RING_SIZE)
                node.nodeFrame:SetSize(NODE_ASSIGNED_SIZE, NODE_ASSIGNED_SIZE)
                PaintTexture(node.ring, COLOR_ASSIGNED_RING)
                node.ringFrame:Show()
                node.arrow:Show()
            else
                node.glowFrame:SetSize(GLOW_SIZE, GLOW_SIZE)
                node.nodeFrame:SetSize(NODE_SIZE, NODE_SIZE)
                node.ringFrame:Hide()
                node.arrow:Hide()
            end
            if nodeState.flashing then
                PaintTexture(node.fill, COLOR_FLASH)
                PaintTexture(node.glow, COLOR_GLOW, 0.9)
                node.label:SetTextColor(Widgets.UnpackColor(COLOR_NODE_TEXT_DONE))
            elseif nodeState.status == "completed" then
                -- Keep the digit; a checkmark glyph is missing from the overlay font and draws as a box.
                PaintTexture(node.fill, COLOR_COMPLETED)
                PaintTexture(node.glow, COLOR_GLOW, 0)
                node.label:SetTextColor(Widgets.UnpackColor(COLOR_NODE_TEXT_DONE))
            elseif nodeState.status == "active" then
                PaintTexture(node.fill, COLOR_FILL)
                PaintTexture(node.glow, COLOR_GLOW, pulse)
                node.label:SetTextColor(Widgets.UnpackColor(COLOR_NODE_TEXT))
            else
                PaintTexture(node.fill, COLOR_PENDING)
                PaintTexture(node.glow, COLOR_GLOW, 0)
                node.label:SetTextColor(Widgets.UnpackColor(COLOR_NODE_TEXT_PENDING))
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
        frame:SetSize(windowWidth, WINDOW_HEIGHT)
        frame:SetScale(MainPanelScale())
        ns.LayoutEditor.ApplyPosition(frame, options.getPosition())
        frame:Hide()

        local bar = frame:CreateTexture(nil, "BACKGROUND")
        bar:SetTexture(Assets.Textures.WHITE)
        bar:SetSize(barWidth, BAR_HEIGHT)
        bar:SetPoint("CENTER", frame, "CENTER", 0, BAR_OFFSET_Y)
        PaintTexture(bar, COLOR_BAR_BG)

        fill = frame:CreateTexture(nil, "ARTWORK")
        fill:SetTexture(Assets.Textures.WHITE)
        fill:SetHeight(BAR_HEIGHT)
        fill:SetPoint("LEFT", bar, "LEFT")
        PaintTexture(fill, COLOR_FILL)
        fill:Hide()

        nodes = {}
        for index = 1, hitCount do
            local glowFrame, glow = CreateCircle(frame, GLOW_SIZE, "BACKGROUND")
            glowFrame:SetFrameLevel(frame:GetFrameLevel() + 1)
            local ringFrame, ring = CreateCircle(frame, RING_SIZE, "ARTWORK")
            ringFrame:SetFrameLevel(frame:GetFrameLevel() + 2)
            ringFrame:Hide()
            local nodeFrame, nodeFill = CreateCircle(frame, NODE_SIZE, "ARTWORK")
            nodeFrame:SetFrameLevel(frame:GetFrameLevel() + 3)
            local x = options.hitFraction(index) * barWidth
            glowFrame:SetPoint("CENTER", bar, "LEFT", x, 0)
            ringFrame:SetPoint("CENTER", bar, "LEFT", x, 0)
            nodeFrame:SetPoint("CENTER", bar, "LEFT", x, 0)
            local arrow = Widgets.CreateLabel(frame, Fonts.GLYPH, Assets.Glyphs.SORT_DESC)
            local glyphStyle = Theme.FontStyles[Fonts.GLYPH]
            arrow:SetFont(glyphStyle.path or STANDARD_TEXT_FONT, ARROW_SIZE, glyphStyle.flags or "OUTLINE")
            arrow:SetTextColor(Widgets.UnpackColor(COLOR_ASSIGNED_RING))
            arrow:SetJustifyH("CENTER")
            arrow:SetPoint("BOTTOM", nodeFrame, "TOP", 0, ARROW_GAP)
            arrow:Hide()
            local digitStyle = Theme.FontStyles[Fonts.OVERLAY_DIGIT]
            local label = Widgets.CreateLabel(nodeFrame, Fonts.OVERLAY_DIGIT, tostring(index))
            label:SetFont(digitStyle.path or STANDARD_TEXT_FONT, DIGIT_SIZE, digitStyle.flags or "OUTLINE")
            label:SetJustifyH("CENTER")
            label:SetPoint("CENTER")
            nodes[index] = {
                glowFrame = glowFrame,
                glow = glow,
                ringFrame = ringFrame,
                ring = ring,
                nodeFrame = nodeFrame,
                fill = nodeFill,
                label = label,
                arrow = arrow,
            }
        end
        frame.hitNodes = nodes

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
