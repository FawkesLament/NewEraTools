---Aura button visual construction, layout, and engine-managed text/animation bindings for CalloutMessage.
local _, ns = ...
local Widgets = ns.Widgets
local Internal = ns._CalloutMessageInternal

local PRIMARY_BG_ALPHA = Internal.PRIMARY_BG_ALPHA
local PULSE_DURATION = Internal.PULSE_DURATION
local PULSE_PEAK_SCALE = Internal.PULSE_PEAK_SCALE
local ResolveAppearance = Internal.ResolveAppearance
local SetHorizontalBlackGradient = Internal.SetHorizontalBlackGradient
local GetStackCountColor = Internal.GetStackCountColor

local STACK_FONT_SCALE = 0.95

---@return table|nil
local function AuraApi()
    return ns.Api and ns.Api.Aura or nil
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

---@return table
local function GetApplicationCountOptions()
    local aura = AuraApi()
    if aura and type(aura.GetCalloutApplicationCountOptions) == "function" then
        return aura.GetCalloutApplicationCountOptions() or {}
    end
    if aura and type(aura.GetApplicationCountOptions) == "function" then
        return aura.GetApplicationCountOptions() or {}
    end
    return {}
end

---@param messageFontSize number
---@return number
local function StackFontSize(messageFontSize)
    return math.max(12, math.floor(messageFontSize * STACK_FONT_SCALE + 0.5))
end

---@param messageFontSize number
---@param timerFontSize number
---@return number
local function PrimaryRowHeight(messageFontSize, timerFontSize)
    local layoutSize = math.max(messageFontSize, timerFontSize)
    return math.max(32, math.floor(layoutSize * 1.35 + 0.5))
end

-- Callout text is addon-owned. Size chrome from that string; do not measure
-- AuraContainer FontStrings (their geometry is secret during encounters).
---@param text string
---@param fontSize number
---@return number
local function EstimateStringWidth(text, fontSize)
    local n = 0
    local i = 1
    local len = #text
    while i <= len do
        local c = text:byte(i)
        if c < 192 then
            i = i + 1
        elseif c < 224 then
            i = i + 2
        elseif c < 240 then
            i = i + 3
        else
            i = i + 4
        end
        n = n + 1
    end
    if n <= 0 then
        return 0
    end
    return math.floor(n * fontSize + 0.5)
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

---@param visual table
---@return FontString
local function EnsureStackLabel(visual)
    if visual.stackLabel then
        return visual.stackLabel
    end
    local stackLabel = Widgets.CreateLabel(visual.frame, visual.font)
    stackLabel:SetJustifyH("RIGHT")
    stackLabel:SetJustifyV("MIDDLE")
    stackLabel:SetWordWrap(false)
    visual.stackLabel = stackLabel
    return stackLabel
end

---@param visual table
---@param slot CalloutMessageAuraSlot
local function BindDurationText(visual, slot)
    if slot.appendTimer == false or visual.durationTextBound then
        return
    end
    local button = visual.frame
    if type(button.SetDurationText) ~= "function" then
        return
    end
    if not CanAccessObject(button) then
        return
    end
    local ok = pcall(button.SetDurationText, button, visual.timerLabel, GetDurationTextOptions())
    if ok then
        visual.durationTextBound = true
    end
end

---@param visual table
---@param slot CalloutMessageAuraSlot
local function BindApplicationCount(visual, slot)
    if slot.showStacks ~= true or visual.stacksTextBound then
        return
    end
    local button = visual.frame
    if type(button.SetApplicationCount) ~= "function" or not visual.stackLabel then
        return
    end
    if not CanAccessObject(button) then
        return
    end
    local ok = pcall(button.SetApplicationCount, button, visual.stackLabel, GetApplicationCountOptions())
    if ok then
        visual.stacksTextBound = true
    end
end

---@param visual table
---@param slot CalloutMessageAuraSlot
---@param fontPath string
---@param messageFontSize number
---@param timerFontSize number
---@param flags string
---@param fontColor RgbColor
---@return number
---@return number
local function LayoutVisual(visual, slot, fontPath, messageFontSize, timerFontSize, flags, fontColor)
    local showTimer = slot.appendTimer ~= false
    local showIcon = slot.showIcon == true and visual.icon ~= nil
    local showStacks = slot.showStacks == true
    local overlayStacks = showStacks and showIcon
    local color = slot.color or fontColor
    local displayed = visual.messageFormat:format(slot.message)

    local msgWidth = EstimateStringWidth(displayed, messageFontSize)
    local layoutSize = math.max(messageFontSize, timerFontSize)
    local gap = math.max(8, math.floor(layoutSize * 0.22 + 0.5))
    local timerSlotWidth = showTimer and math.floor(timerFontSize * 1.9 + 0.5) or 0
    local iconSize = showIcon and messageFontSize or 0
    local iconGap = showIcon and math.max(6, math.floor(layoutSize * 0.16 + 0.5)) or 0
    local iconBlock = showIcon and (iconSize + iconGap) or 0
    local timerBlock = showTimer and (gap + timerSlotWidth) or 0
    local stackFontSize = StackFontSize(messageFontSize)
    local stackGap = math.max(6, math.floor(layoutSize * 0.16 + 0.5))
    local stackSlotWidth = math.floor(stackFontSize * 2.2 + 0.5)
    local stackBlock = (showStacks and not overlayStacks) and (stackSlotWidth + stackGap) or 0
    local totalContentWidth = stackBlock + iconBlock + msgWidth + timerBlock
    local bgHalfWidth = math.max(120, math.floor(totalContentWidth * 0.5 + layoutSize * 1.2))
    local bgHeight = math.max(32, math.floor(layoutSize * 1.35 + 0.5))

    if not CanAccessObject(visual.frame) or not CanAccessObject(visual.messageLabel) then
        return bgHalfWidth * 2, bgHeight
    end

    visual.messageLabel:SetFont(fontPath, messageFontSize, flags)
    visual.messageLabel:SetTextColor(color.r or 1, color.g or 1, color.b or 1, color.a or 1)
    visual.messageLabel:SetShadowColor(0, 0, 0, 0.85)
    visual.messageLabel:SetShadowOffset(2, -2)
    visual.messageLabel:SetText(displayed)

    local timerFontPath = DAMAGE_TEXT_FONT or STANDARD_TEXT_FONT
    if CanAccessObject(visual.timerLabel) then
        visual.timerLabel:SetFont(timerFontPath, timerFontSize, flags)
        visual.timerLabel:SetTextColor(1, 1, 1, 1)
        visual.timerLabel:SetShadowColor(0, 0, 0, 0.85)
        visual.timerLabel:SetShadowOffset(2, -2)
    end

    local msgCenterOffsetX = math.floor((stackBlock + iconBlock - timerBlock) * 0.5 + 0.5)
    visual.messageLabel:ClearAllPoints()
    visual.messageLabel:SetPoint("CENTER", visual.frame, "CENTER", msgCenterOffsetX, 0)

    if visual.icon and CanAccessObject(visual.icon) then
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

    if showStacks then
        local stackLabel = EnsureStackLabel(visual)
        if CanAccessObject(stackLabel) then
            stackLabel:SetFont(timerFontPath, stackFontSize, flags)
            stackLabel:SetTextColor(GetStackCountColor(color))
            stackLabel:SetShadowColor(0, 0, 0, 0.85)
            stackLabel:SetShadowOffset(2, -2)
            stackLabel:ClearAllPoints()
            if overlayStacks then
                stackLabel:SetPoint("BOTTOMRIGHT", visual.icon, "BOTTOMRIGHT", 0, 0)
            else
                stackLabel:SetWidth(stackSlotWidth)
                stackLabel:SetPoint("RIGHT", visual.messageLabel, "LEFT", -stackGap, 0)
            end
            stackLabel:Show()
        end
    elseif visual.stackLabel and CanAccessObject(visual.stackLabel) then
        visual.stackLabel:Hide()
    end

    if CanAccessObject(visual.timerLabel) then
        if showTimer then
            visual.timerLabel:ClearAllPoints()
            visual.timerLabel:SetPoint("LEFT", visual.messageLabel, "RIGHT", gap, 0)
            visual.timerLabel:Show()
        else
            visual.timerLabel:Hide()
        end
    end

    if CanAccessObject(visual.bgLeft) then
        visual.bgLeft:ClearAllPoints()
        visual.bgLeft:SetPoint("RIGHT", visual.frame, "CENTER", 0, 0)
        visual.bgLeft:SetSize(bgHalfWidth, bgHeight)
        visual.bgLeft:Show()
    end

    if CanAccessObject(visual.bgRight) then
        visual.bgRight:ClearAllPoints()
        visual.bgRight:SetPoint("LEFT", visual.frame, "CENTER", 0, 0)
        visual.bgRight:SetSize(bgHalfWidth, bgHeight)
        visual.bgRight:Show()
    end

    pcall(visual.frame.SetSize, visual.frame, bgHalfWidth * 2, bgHeight)

    return bgHalfWidth * 2, bgHeight
end

---@param button Frame
---@param slot CalloutMessageAuraSlot|nil
---@param font string
---@param messageFormat string
---@param isGroup boolean|nil
---@param anchorTarget Frame|nil
---@return table
local function InitializeButton(button, slot, font, messageFormat, isGroup, anchorTarget)
    if button.EnableMouse then
        button:EnableMouse(false)
    end
    HideNativeBorders(button)

    -- Flow layout anchors AuraGroup buttons automatically; only standalone AuraSlot
    -- buttons need manual anchoring inside initializeFrame.
    if not isGroup and anchorTarget and button.ClearAllPoints and button.SetPoint then
        pcall(function()
            button:ClearAllPoints()
            button:SetPoint("BOTTOM", anchorTarget, "BOTTOM", 0, 0)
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
        font = font,
        messageFormat = messageFormat,
        durationTextBound = false,
        stacksTextBound = false,
    }

    if slot then
        local _, fontPath, messageFontSize, timerFontSize, flags, fontColor = ResolveAppearance()
        LayoutVisual(visual, slot, fontPath, messageFontSize, timerFontSize, flags, fontColor)
        BindDurationText(visual, slot)
        BindApplicationCount(visual, slot)
        AttachPandemicPulse(button, timerLabel)
    end

    return visual
end

Internal.CanAccessAuraObject = CanAccessObject
Internal.AuraPrimaryRowHeight = PrimaryRowHeight
Internal.BindAuraDurationText = BindDurationText
Internal.BindAuraApplicationCount = BindApplicationCount
Internal.LayoutAuraButton = LayoutVisual
Internal.InitializeAuraButton = InitializeButton
