---Primary and secondary message row rendering, countdown formatting, and progress bar for CalloutMessage.
local _, ns = ...
local Widgets = ns.Widgets
local Internal = ns._CalloutMessageInternal

local SECONDARY_SCALE = Internal.SECONDARY_SCALE
local PRIMARY_BG_ALPHA = Internal.PRIMARY_BG_ALPHA
local SECONDARY_BG_ALPHA = Internal.SECONDARY_BG_ALPHA
local PULSE_DURATION = Internal.PULSE_DURATION
local PULSE_PEAK_SCALE = Internal.PULSE_PEAK_SCALE
local SetHorizontalBlackGradient = Internal.SetHorizontalBlackGradient
local GetStageColor = Internal.GetStageColor
local GetSecondaryMessageColor = Internal.GetSecondaryMessageColor
local ScaledFontSize = Internal.ScaledFontSize
local TimerDisplay = Internal.TimerDisplay

---@class CalloutMessageRow
---@field frame Frame
---@field isPrimary boolean
---@field boundKey string|nil
---@field shownRemaining number|nil
---@field lastWholeSecond number|nil
---@field pulseStartTime number|nil
---@field ApplyAppearance fun(self: CalloutMessageRow, fontPath: string, messageFontSize: number, timerFontSize: number, flags: string, fontColor: RgbColor)
---@field ShowIdle fun(self: CalloutMessageRow)
---@field Hide fun(self: CalloutMessageRow)
---@field Render fun(self: CalloutMessageRow, entry: CalloutMessageEntry, now: number)

---@param parent Frame
---@param isPrimary boolean
---@param font string
---@param messageFormat string
---@return CalloutMessageRow
local function CreateRow(parent, isPrimary, font, messageFormat)
    local rowScale = isPrimary and 1 or SECONDARY_SCALE
    local bgAlpha = isPrimary and PRIMARY_BG_ALPHA or SECONDARY_BG_ALPHA
    local rowFrame = CreateFrame("Frame", nil, parent)
    rowFrame:Hide()

    local bgLeft = rowFrame:CreateTexture(nil, "BACKGROUND")
    SetHorizontalBlackGradient(bgLeft, 0, bgAlpha)

    local bgRight = rowFrame:CreateTexture(nil, "BACKGROUND")
    SetHorizontalBlackGradient(bgRight, bgAlpha, 0)

    local messageLabel = Widgets.CreateLabel(rowFrame, font)
    messageLabel:SetJustifyH("RIGHT")
    messageLabel:SetJustifyV("MIDDLE")
    messageLabel:SetWordWrap(false)

    local timerLabel = Widgets.CreateLabel(rowFrame, font)
    timerLabel:SetJustifyH("LEFT")
    timerLabel:SetJustifyV("MIDDLE")
    timerLabel:SetWordWrap(false)

    local barTrack, barFill
    if isPrimary then
        barTrack = rowFrame:CreateTexture(nil, "BORDER")
        barTrack:SetColorTexture(0, 0, 0, 0.35)

        barFill = rowFrame:CreateTexture(nil, "ARTWORK")
        barFill:SetColorTexture(1, 1, 1, 0.95)
    end

    local row = {
        frame = rowFrame,
        isPrimary = isPrimary,
        boundKey = nil,
        lastLayoutText = nil,
        lastLayoutWithTimer = nil,
        shownRemaining = nil,
        lastWholeSecond = nil,
        pulseStartTime = nil,
        currentPulseScale = 1,
        currentFontPath = STANDARD_TEXT_FONT,
        currentFontSize = 56,
        currentFontFlags = "",
        currentMessageFontSize = 56,
        currentBarMaxWidth = 200,
    }

    local function ResetPulseFont()
        timerLabel:SetFont(row.currentFontPath, row.currentFontSize, row.currentFontFlags)
        row.currentPulseScale = 1
    end

    local function ResetBinding()
        row.shownRemaining = nil
        row.lastWholeSecond = nil
        row.pulseStartTime = nil
        ResetPulseFont()
    end

    ---@param force boolean
    ---@param showTimer boolean
    local function UpdateLayout(force, showTimer)
        if not force and row.lastLayoutText == messageLabel:GetText() and row.lastLayoutWithTimer == showTimer then
            return
        end
        row.lastLayoutText = messageLabel:GetText()
        row.lastLayoutWithTimer = showTimer

        local msgWidth = messageLabel:GetStringWidth() or 0
        local layoutSize = math.max(row.currentMessageFontSize, row.currentFontSize)
        local gap = math.max(8, math.floor(layoutSize * 0.22 + 0.5))
        local timerSlotWidth = showTimer and math.floor(row.currentFontSize * 1.9 + 0.5) or 0
        local totalContentWidth = msgWidth + (showTimer and (gap + timerSlotWidth) or 0)
        local bgHalfWidth = math.max(120, math.floor(totalContentWidth * 0.5 + layoutSize * 1.2))
        local bgHeight = math.max(32, math.floor(layoutSize * 1.35 + 0.5))
        local barOffsetY = -math.floor(layoutSize * 0.68 + 0.5)
        row.currentBarMaxWidth = math.max(140, math.floor(totalContentWidth + layoutSize * 0.6))

        messageLabel:ClearAllPoints()
        if showTimer then
            local msgCenterOffsetX = -math.floor((gap + timerSlotWidth) * 0.5 + 0.5)
            messageLabel:SetPoint("CENTER", rowFrame, "CENTER", msgCenterOffsetX, 0)
            timerLabel:ClearAllPoints()
            timerLabel:SetPoint("LEFT", messageLabel, "RIGHT", gap, 0)
            timerLabel:Show()
        else
            messageLabel:SetPoint("CENTER", rowFrame, "CENTER", 0, 0)
            timerLabel:Hide()
        end

        bgLeft:ClearAllPoints()
        bgLeft:SetPoint("RIGHT", rowFrame, "CENTER", 0, 0)
        bgLeft:SetSize(bgHalfWidth, bgHeight)
        bgLeft:Show()

        bgRight:ClearAllPoints()
        bgRight:SetPoint("LEFT", rowFrame, "CENTER", 0, 0)
        bgRight:SetSize(bgHalfWidth, bgHeight)
        bgRight:Show()

        local extraHeight = 0
        if isPrimary and showTimer then
            extraHeight = 4
            barTrack:ClearAllPoints()
            barTrack:SetPoint("CENTER", rowFrame, "CENTER", 0, barOffsetY)
            barTrack:SetSize(row.currentBarMaxWidth, 3)
            barTrack:Show()

            barFill:ClearAllPoints()
            barFill:SetPoint("CENTER", barTrack, "CENTER", 0, 0)
            barFill:SetHeight(3)
            barFill:Show()
        elseif barTrack then
            barTrack:Hide()
            barFill:Hide()
        end

        rowFrame:SetSize(bgHalfWidth * 2, bgHeight + extraHeight)
    end

    ---@param fontPath string
    ---@param messageFontSize number
    ---@param timerFontSize number
    ---@param flags string
    ---@param fontColor RgbColor
    function row:ApplyAppearance(fontPath, messageFontSize, timerFontSize, flags, fontColor)
        self.currentMessageFontSize = ScaledFontSize(messageFontSize, rowScale)
        local scaledTimerSize = ScaledFontSize(timerFontSize, rowScale)
        messageLabel:SetFont(fontPath, self.currentMessageFontSize, flags)
        if isPrimary then
            messageLabel:SetTextColor(fontColor.r, fontColor.g, fontColor.b, fontColor.a or 1)
        else
            messageLabel:SetTextColor(GetSecondaryMessageColor(fontColor))
        end
        messageLabel:SetShadowColor(0, 0, 0, 0.85)
        messageLabel:SetShadowOffset(2, -2)

        -- Countdown always uses the outlined damage face; appearance.fontPath is message-only.
        local timerFontPath = DAMAGE_TEXT_FONT or STANDARD_TEXT_FONT
        self.currentFontPath, self.currentFontSize, self.currentFontFlags = timerFontPath, scaledTimerSize, flags
        timerLabel:SetFont(timerFontPath, scaledTimerSize, flags)
        timerLabel:SetShadowColor(0, 0, 0, 0.85)
        timerLabel:SetShadowOffset(2, -2)
        self.currentPulseScale = 1

        local messageText = messageLabel:GetText()
        if messageText and messageText ~= "" then
            messageLabel:SetText(messageText)
        end
        local timerText = timerLabel:GetText()
        if timerText and timerText ~= "" then
            timerLabel:SetText(timerText)
        end
        UpdateLayout(true, self.lastLayoutWithTimer == true)
    end

    function row:ShowIdle()
        self.boundKey = nil
        ResetBinding()
        bgLeft:Hide()
        bgRight:Hide()
        if barTrack then
            barTrack:Hide()
            barFill:Hide()
        end
        timerLabel:Hide()
        messageLabel:SetText("")
        self.lastLayoutText = nil
        self.lastLayoutWithTimer = nil
        rowFrame:Show()
    end

    function row:Hide()
        self.boundKey = nil
        ResetBinding()
        self.lastLayoutText = nil
        self.lastLayoutWithTimer = nil
        rowFrame:Hide()
    end

    ---@param entry CalloutMessageEntry
    ---@param now number
    function row:Render(entry, now)
        if entry.key ~= self.boundKey then
            self.boundKey = entry.key
            ResetBinding()
        end

        local text = messageFormat:format(entry.message)
        messageLabel:SetText(text)
        local showTimer = entry.appendTimer == true
        UpdateLayout(false, showTimer)
        if not showTimer then
            self.shownRemaining = nil
            self.lastWholeSecond = nil
            self.pulseStartTime = nil
            return
        end

        local remaining = math.max(0, entry.expiresAt - now)
        if entry.totalDuration == nil or entry.totalDuration <= 0 or remaining > entry.totalDuration then
            entry.totalDuration = remaining
        end

        local display, timerText = TimerDisplay(remaining)
        if display ~= self.shownRemaining then
            self.shownRemaining = display
            timerLabel:SetText(timerText)
            local r, g, b = GetStageColor(remaining, isPrimary)
            timerLabel:SetTextColor(r, g, b, 1)
            if barFill then
                barFill:SetColorTexture(r, g, b, 0.95)
            end
        end

        if isPrimary then
            local whole = math.ceil(remaining)
            if remaining < 3 and whole >= 1 and whole ~= self.lastWholeSecond then
                self.lastWholeSecond = whole
                self.pulseStartTime = now
            elseif remaining >= 3 then
                self.lastWholeSecond = whole
            end

            local targetScale = 1
            if self.pulseStartTime then
                local elapsed = now - self.pulseStartTime
                if elapsed < PULSE_DURATION then
                    local progress = elapsed / PULSE_DURATION
                    targetScale = PULSE_PEAK_SCALE - (PULSE_PEAK_SCALE - 1) * progress
                else
                    self.pulseStartTime = nil
                end
            end
            if math.abs(targetScale - self.currentPulseScale) > 0.01 then
                self.currentPulseScale = targetScale
                local pulsedSize = math.floor(self.currentFontSize * self.currentPulseScale + 0.5)
                timerLabel:SetFont(self.currentFontPath, pulsedSize, self.currentFontFlags)
            end

            local progress = math.max(0, math.min(1, remaining / math.max(0.1, entry.totalDuration)))
            local fillWidth = math.max(1, self.currentBarMaxWidth * progress)
            barFill:SetWidth(fillWidth)
        end
    end

    return row --[[@as CalloutMessageRow]]
end

Internal.CreateRow = CreateRow
