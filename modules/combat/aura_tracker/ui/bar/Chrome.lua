local _, ns = ...
local Internals = ns.Modules.Internals("AuraTracker")
local Assets = ns.Assets

local AuraTracker = ns.Modules.Get("AuraTracker")
local Schema = Internals.Schema

local TEXT_ONLY_MIN_WIDTH = 48
local TEXT_ONLY_MIN_HEIGHT = 32

local OUTLINE_FLAGS = {
    [Schema.TEXT_OUTLINE_NONE] = "",
    [Schema.TEXT_OUTLINE_OUTLINE] = "OUTLINE",
    [Schema.TEXT_OUTLINE_THICK] = "THICKOUTLINE",
}

local Chrome = {}
Internals.BarChromeUI = Chrome

---@param thickness number
---@return table
function Chrome.LineBackdrop(thickness)
    return {
        edgeFile = Assets.Textures.WHITE,
        edgeSize = thickness,
        insets = { left = 0, right = 0, top = 0, bottom = 0 },
    }
end

---@param trackerId integer
---@return number width, number height
function Chrome.BarSize(trackerId)
    if not AuraTracker:GetShowBar(trackerId) then
        local maxFontSize = 0
        for _, kind in ipairs({ Schema.TEXT_DURATION, Schema.TEXT_STACKS }) do
            if AuraTracker:IsTextDisplayEnabled(trackerId, kind) then
                maxFontSize = math.max(maxFontSize, AuraTracker:GetTextDisplayFontSize(trackerId, kind))
            end
        end
        local width = math.max(TEXT_ONLY_MIN_WIDTH, math.ceil(maxFontSize * 2.5))
        local height = math.max(TEXT_ONLY_MIN_HEIGHT, math.ceil(maxFontSize * 1.25))
        return width, height
    end
    local width = AuraTracker:GetWidth(trackerId)
    local height = AuraTracker:GetHeight(trackerId)
    if AuraTracker:GetVertical(trackerId) then
        width, height = height, width
    end
    return width, height
end

---Anchors a value FontString at the bar center plus pixel offsets.
---No width clamp, so the string may extend past the bar.
---@param fontString FontString
---@param offsetX number
---@param offsetY number
function Chrome.ApplyTextOffsetLayout(fontString, offsetX, offsetY)
    fontString:ClearAllPoints()
    fontString:SetJustifyH("CENTER")
    fontString:SetJustifyV("MIDDLE")
    fontString:SetPoint("CENTER", offsetX, offsetY)
end

---Font + independent offset for one text kind. Style before AuraButton binding.
---@param trackerId integer
---@param kind string
---@param fontString FontString
function Chrome.ApplyTextDisplayAppearance(trackerId, kind, fontString)
    local fontPath = AuraTracker:GetTextDisplayFontPath(trackerId, kind) or STANDARD_TEXT_FONT
    local outline = OUTLINE_FLAGS[AuraTracker:GetTextDisplayOutline(trackerId, kind)] or "OUTLINE"
    fontString:SetFont(fontPath, AuraTracker:GetTextDisplayFontSize(trackerId, kind), outline)
    local color = AuraTracker:GetTextDisplayColor(trackerId, kind)
    fontString:SetTextColor(color.r, color.g, color.b, 1)
    Chrome.ApplyTextOffsetLayout(
        fontString,
        AuraTracker:GetTextDisplayOffsetX(trackerId, kind),
        AuraTracker:GetTextDisplayOffsetY(trackerId, kind)
    )
end

---Ensures a host above the fill for fixed stack-boundary separators.
---@param parent Frame
---@param existing Frame|nil
---@return Frame
function Chrome.EnsureStackDividerHost(parent, existing)
    if existing then
        return existing
    end
    local host = CreateFrame("Frame", nil, parent)
    host:SetAllPoints(parent)
    host:EnableMouse(false)
    return host
end

---Shows maxStacks-1 separators (no outer edges); hides the pool when off or in duration mode.
---@param trackerId integer
---@param host Frame
---@param pool Texture[]
---@param bar StatusBar
---@return Texture[]
function Chrome.ApplyStackDividers(trackerId, host, pool, bar)
    host:SetFrameLevel(bar:GetFrameLevel() + 1)
    if
        not AuraTracker:GetShowBar(trackerId)
        or not AuraTracker:IsStacksMode(trackerId)
        or not AuraTracker:GetShowStackDividers(trackerId)
    then
        for i = 1, #pool do
            pool[i]:Hide()
        end
        return pool
    end

    local maxStacks = AuraTracker:GetMaxStacks(trackerId)
    local needed = maxStacks - 1
    if needed < 1 then
        for i = 1, #pool do
            pool[i]:Hide()
        end
        return pool
    end

    local width, height = Chrome.BarSize(trackerId)
    local vertical = AuraTracker:GetVertical(trackerId)
    local lineColor = AuraTracker:GetLineColor(trackerId)
    local thickness = AuraTracker:GetLineThickness(trackerId)
    for i = 1, needed do
        local tex = pool[i]
        if not tex then
            tex = host:CreateTexture(nil, "ARTWORK")
            tex:SetTexture(Assets.Textures.WHITE)
            pool[i] = tex
        end
        tex:SetVertexColor(lineColor.r, lineColor.g, lineColor.b, 1)
        tex:ClearAllPoints()
        if vertical then
            -- Equal segments along the bar height; line spans the full width.
            local y = height * i / maxStacks
            tex:SetSize(width, thickness)
            tex:SetPoint("BOTTOMLEFT", host, "BOTTOMLEFT", 0, y)
        else
            local x = width * i / maxStacks
            tex:SetSize(thickness, height)
            tex:SetPoint("TOPLEFT", host, "TOPLEFT", x, 0)
        end
        tex:Show()
    end
    for i = needed + 1, #pool do
        pool[i]:Hide()
    end
    return pool
end

---Paints shared StatusBar chrome for preview and live bars.
---@param trackerId integer
---@param bar StatusBar
---@param background Texture
---@param border Frame
---@param durationText FontString|nil  Preview duration; live binds via ApplyValueText.
---@param stacksText FontString|nil  Preview stacks; live binds via ApplyValueText.
function Chrome.ApplyBarChrome(trackerId, bar, background, border, durationText, stacksText)
    if AuraTracker:GetShowBar(trackerId) then
        local fill = AuraTracker:GetFillColor(trackerId)
        local vertical = AuraTracker:GetVertical(trackerId)
        -- Texture first, then color, so tint applies to whatever fill is selected.
        bar:SetStatusBarTexture(AuraTracker:GetTexturePath(trackerId))
        bar:SetStatusBarColor(fill.r, fill.g, fill.b, 1)
        bar:SetOrientation(vertical and "VERTICAL" or "HORIZONTAL")
        -- Rotate the fill texture with the bar; otherwise vertical bars stretch the texture sideways.
        bar:SetRotatesTexture(vertical)
        bar:SetReverseFill(AuraTracker:GetReverseFill(trackerId))

        local backgroundColor = AuraTracker:GetBackgroundColor(trackerId)
        background:SetColorTexture(
            backgroundColor.r,
            backgroundColor.g,
            backgroundColor.b,
            AuraTracker:GetBackgroundOpacity(trackerId)
        )
        bar:Show()

        border:SetFrameLevel(bar:GetFrameLevel() + 1)
        if AuraTracker:GetShowBorder(trackerId) then
            local lineColor = AuraTracker:GetLineColor(trackerId)
            -- Fresh backdrop table: BackdropTemplate ignores in-place edgeSize edits.
            border:SetBackdrop(Chrome.LineBackdrop(AuraTracker:GetLineThickness(trackerId)))
            border:SetBackdropColor(0, 0, 0, 0)
            border:SetBackdropBorderColor(lineColor.r, lineColor.g, lineColor.b, 1)
            border:Show()
        else
            border:Hide()
        end
    else
        bar:Hide()
        border:Hide()
    end

    if durationText then
        Chrome.ApplyTextDisplayAppearance(trackerId, Schema.TEXT_DURATION, durationText)
        if AuraTracker:IsTextDisplayEnabled(trackerId, Schema.TEXT_DURATION) then
            durationText:Show()
        else
            durationText:Hide()
        end
    end
    if stacksText then
        Chrome.ApplyTextDisplayAppearance(trackerId, Schema.TEXT_STACKS, stacksText)
        if AuraTracker:IsTextDisplayEnabled(trackerId, Schema.TEXT_STACKS) then
            stacksText:Show()
        else
            stacksText:Hide()
        end
    end
end
