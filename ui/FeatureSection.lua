local _, ns = ...
local Assets = ns.Assets
local Layout = ns.Layout
local Widgets = ns.Widgets

local Colors = Assets.Colors
local Fonts = Assets.Fonts
local Sizes = Assets.Sizes
local Spacing = Assets.Spacing

-- Matches Widgets' disabled button fade.
local DISABLED_ALPHA = 0.4

local FeatureSection = {}
ns.FeatureSection = FeatureSection

---@class FeatureSectionOptions
---@field title string  Shown in the header to the left of the On/Off toggle.
---@field titleFont string|nil  Font object name from Assets.Fonts. Defaults to SUBTITLE on cards; nested non-cards use SUBTITLE with `divider`, otherwise BODY.
---@field tooltip string|nil  Shown when hovering the title.
---@field enabled boolean|nil  Whether the feature starts enabled. Defaults to true.
---@field toggle boolean|nil  When false, the header has no On/Off control. Defaults to true.
---@field onEnabledChanged fun(enabled: boolean)|nil  After the enabled state changes via the toggle or SetEnabled.
---@field divider boolean|nil  Draw a line under the title row, as a subsection header does.
---@field card boolean|nil  Draw a raised card chrome. Defaults to true at the top level and false when nested in another FeatureSection.
---@field spacingBefore number|nil  Gap above this section in the stack; defaults to the stack's spacing.
---@field onStackHeightChanged fun(stackHeight: number)|nil  After the stack's total height changes.

---@class FeatureSection: Frame
---@field content Frame  Parent for feature-specific widgets; dimmed and non-interactive when disabled.
---@field titleLabel FontString  Header title; callers may anchor a marker beside it.
---@field isFeatureSection boolean
---@field SetEnabled fun(self: FeatureSection, enabled: boolean)
---@field IsEnabled fun(self: FeatureSection): boolean
---@field SetParentFeatureEnabled fun(self: FeatureSection, parentEnabled: boolean)  Nested gating; does not change On/Off.
---@field SetHeaderAction fun(self: FeatureSection, frame: Frame)  Places one compact control to the left of the On/Off toggle, or at the header's right when there is no toggle.
---@field SetToggleEnabled fun(self: FeatureSection, enabled: boolean)  Enables or disables the On/Off switch; no-op when the section has no toggle.
---@field SetToggleTooltip fun(self: FeatureSection, populate: fun(tooltip: GameTooltip))  Hover text for the On/Off switch; uses a mouse catcher while the switch is locked.
---@field SetContentHeight fun(self: FeatureSection, height: number)  Height of `content`.
---@field GetHeight fun(self: FeatureSection): number
---@field RefreshContentInteractive fun(self: FeatureSection)  Re-applies enable/disable to content after the caller changes controls.

---Disables clickable descendants without stacking another fade on top of a dimmed parent.
---Nested FeatureSections are gated via SetParentFeatureEnabled so their own On/Off is preserved.
---
---Alpha policy: while the feature is off, interactive children are forced opaque so only
---`content`'s dim shows. While on, enabled children are opaque; children that stay disabled
---(custom SetEnabled locks) get DISABLED_ALPHA. Walking into a locked child uses `enabled=false`
---so nested SetEnabled targets (e.g. dropdown triggers) stay gated but opaque under that fade.
---@param frame Frame
---@param enabled boolean
function FeatureSection.SetSubtreeInteractive(frame, enabled)
    local children = { frame:GetChildren() }
    for _, child in ipairs(children) do
        if child.isFeatureSection then
            child:SetParentFeatureEnabled(enabled)
        elseif child.SetEnabled then
            child:SetEnabled(enabled)
            if not enabled then
                child:SetAlpha(1)
                FeatureSection.SetSubtreeInteractive(child, false)
            elseif not child.IsEnabled or child:IsEnabled() then
                child:SetAlpha(1)
                FeatureSection.SetSubtreeInteractive(child, true)
            else
                child:SetAlpha(DISABLED_ALPHA)
                FeatureSection.SetSubtreeInteractive(child, false)
            end
        else
            FeatureSection.SetSubtreeInteractive(child, enabled)
        end
    end
end

---True when an ancestor frame is a FeatureSection (the frame itself is not checked).
---@param frame Frame
---@return boolean
local function IsNestedInFeatureSection(frame)
    local ancestor = frame
    while ancestor do
        ancestor = ancestor.GetParent and ancestor:GetParent()
        if ancestor and ancestor.isFeatureSection then
            return true
        end
    end
    return false
end

---@param texture Texture
local function SnapHairline(texture)
    if texture.SetSnapToPixelGrid then
        texture:SetSnapToPixelGrid(true)
        texture:SetTexelSnappingBias(0)
    end
end

---@param parent Frame
---@param color table
---@return Texture[]
local function CreateCardBorder(parent, color)
    local r, g, b, a = Widgets.UnpackColor(color)
    local thickness = Sizes.BORDER
    local edges = {
        { height = thickness, p1 = "TOPLEFT", p2 = "TOPRIGHT" },
        { height = thickness, p1 = "BOTTOMLEFT", p2 = "BOTTOMRIGHT" },
        { width = thickness, p1 = "TOPLEFT", p2 = "BOTTOMLEFT" },
        { width = thickness, p1 = "TOPRIGHT", p2 = "BOTTOMRIGHT" },
    }
    ---@type Texture[]
    local textures = {}
    for index, spec in ipairs(edges) do
        local texture = parent:CreateTexture(nil, "BORDER")
        if spec.width then
            texture:SetWidth(spec.width)
        else
            texture:SetHeight(spec.height)
        end
        texture:SetPoint(spec.p1)
        texture:SetPoint(spec.p2)
        texture:SetColorTexture(r, g, b, a)
        SnapHairline(texture)
        textures[index] = texture
    end
    return textures
end

---@param textures Texture[]
---@param color table
local function SetTexturesColor(textures, color)
    local r, g, b, a = Widgets.UnpackColor(color)
    for _, texture in ipairs(textures) do
        texture:SetColorTexture(r, g, b, a)
    end
end

---Creates a feature block parented to `stack.container` and mounted in `stack` immediately.
---SetContentHeight keeps that stack entry in sync. The frame parent is always the stack container.
---@param stack LayoutStack
---@param options FeatureSectionOptions
---@return FeatureSection
function FeatureSection.Create(stack, options)
    assert(
        type(stack) == "table" and type(stack.Add) == "function" and type(stack.SetEntryHeight) == "function",
        "FeatureSection.Create requires a Layout.Stack"
    )
    assert(stack.container ~= nil, "FeatureSection.Create requires stack.container")
    assert(type(options) == "table" and type(options.title) == "string", "FeatureSection requires a title")

    local parent = stack.container
    local isCard = options.card
    if isCard == nil then
        isCard = not IsNestedInFeatureSection(parent)
    end

    local section = CreateFrame("Frame", nil, parent) --[[@as FeatureSection]]
    section.isFeatureSection = true

    -- Stack spacing is applied even when an entry's height is 0, so card mode keeps
    -- default spacing at 0 and only opens a gap once content is taller than 0.
    local inner = Layout.Stack(section, isCard and {
        paddingX = Spacing.LARGE,
        paddingY = Spacing.MEDIUM,
    } or nil)
    local header = inner:AddRow(Sizes.CONTROL_ROW_HEIGHT)
    local headerGap
    if isCard then
        headerGap = inner:AddRow(0)
    end
    local content = inner:Add(CreateFrame("Frame", nil, section), 0)
    section.content = content

    local enabled = options.enabled ~= false
    -- When nested under another FeatureSection, the parent gates interaction without changing On/Off.
    local parentFeatureEnabled = true
    local contentHeight = 0
    local toggle
    local toggleInteractive = true
    local toggleCatcher
    local headerAction
    local cardBorders
    local headerDivider

    if isCard then
        local bg = section:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(Widgets.UnpackColor(Colors.FEATURE_CARD_BG))
        cardBorders = CreateCardBorder(section, Colors.FEATURE_CARD_BORDER)
    end

    local function NotifyHeight()
        stack:SetEntryHeight(section, inner:GetHeight())
        if options.onStackHeightChanged then
            options.onStackHeightChanged(stack:GetHeight())
        end
    end

    local function SetHeaderActionEnabled(isEnabled)
        if not headerAction then
            return
        end
        if headerAction.SetEnabled then
            headerAction:SetEnabled(isEnabled)
        elseif isEnabled then
            headerAction:Enable()
        else
            headerAction:Disable()
        end
    end

    local function ApplyCardChrome()
        if not isCard then
            return
        end
        local active = enabled and parentFeatureEnabled
        SetTexturesColor(cardBorders, active and Colors.FEATURE_CARD_BORDER or Colors.FEATURE_CARD_BORDER_DISABLED)
    end

    local function ApplyToggleInteractive()
        if not toggle then
            return
        end
        local toggleOn = parentFeatureEnabled and toggleInteractive
        toggle:SetEnabled(toggleOn)
        toggle:SetAlpha(toggleOn and 1 or DISABLED_ALPHA)
        if toggleCatcher then
            -- Disabled buttons do not receive mouse; the catcher keeps hover tooltips working.
            toggleCatcher:SetShown(not toggleOn)
            toggleCatcher:EnableMouse(not toggleOn)
        end
    end

    local function ApplyContentInteractive()
        local interactive = enabled and parentFeatureEnabled
        content:SetAlpha(enabled and 1 or DISABLED_ALPHA)
        FeatureSection.SetSubtreeInteractive(content, interactive)
        SetHeaderActionEnabled(interactive)
        if toggle then
            ApplyToggleInteractive()
        end
        ApplyCardChrome()
    end

    local function ApplyContentHeight()
        if headerGap then
            inner:SetEntryHeight(headerGap, contentHeight > 0 and Spacing.SMALL or 0)
        end
        inner:SetEntryHeight(content, contentHeight)
        if isCard and headerDivider then
            headerDivider:SetShown(contentHeight > 0)
        end
        NotifyHeight()
    end

    local titleFont = options.titleFont
    if not titleFont then
        if isCard or options.divider then
            titleFont = Fonts.SUBTITLE
        else
            titleFont = Fonts.BODY
        end
    end
    assert(type(titleFont) == "string", "FeatureSection titleFont must be a font object name")
    local title = Widgets.CreateLabel(header, titleFont, options.title)
    title:SetJustifyH("LEFT")
    title:SetPoint("LEFT", header, "LEFT")
    section.titleLabel = title
    if options.tooltip then
        -- FontStrings can't take mouse; a matching hit frame carries the tooltip.
        local hit = CreateFrame("Frame", nil, header)
        hit:SetPoint("TOPLEFT", title, "TOPLEFT")
        hit:SetPoint("BOTTOMRIGHT", title, "BOTTOMRIGHT")
        hit:EnableMouse(true)
        Widgets.AttachTooltip(hit, "ANCHOR_TOP", function(tooltip)
            tooltip:SetText(options.tooltip)
        end)
    end

    if options.toggle ~= false then
        toggle = Widgets.CreateToggleSwitch(header, function(value)
            section:SetEnabled(value)
        end)
        toggle:SetPoint("RIGHT", header, "RIGHT")
        toggle:SetChecked(enabled)
        toggleCatcher = CreateFrame("Frame", nil, header)
        toggleCatcher:SetAllPoints(toggle)
        toggleCatcher:SetFrameLevel(toggle:GetFrameLevel() + 1)
        toggleCatcher:EnableMouse(false)
        toggleCatcher:Hide()
    end

    if isCard or options.divider then
        headerDivider = header:CreateTexture(nil, "ARTWORK")
        headerDivider:SetHeight(Sizes.BORDER)
        headerDivider:SetPoint("BOTTOMLEFT")
        headerDivider:SetPoint("BOTTOMRIGHT")
        headerDivider:SetColorTexture(Widgets.UnpackColor(Colors.DIVIDER))
        SnapHairline(headerDivider)
        if isCard then
            headerDivider:Hide()
        end
    end

    function section:IsEnabled()
        return enabled
    end

    function section:SetEnabled(value)
        value = value == true
        if enabled == value then
            ApplyContentInteractive()
            return
        end
        enabled = value
        if toggle then
            toggle:SetChecked(enabled)
        end
        ApplyContentInteractive()
        if options.onEnabledChanged then
            options.onEnabledChanged(enabled)
        end
    end

    ---Places `frame` immediately left of the On/Off toggle, or at the header's right when there is no toggle.
    ---One action at a time; a later call replaces the anchor. Disabled with the feature content; the toggle stays available.
    ---@param frame Frame
    function section:SetHeaderAction(frame)
        assert(
            type(frame) == "table" and type(frame.SetPoint) == "function",
            "FeatureSection header action must be a frame"
        )
        frame:SetParent(header)
        frame:ClearAllPoints()
        if toggle then
            frame:SetPoint("RIGHT", toggle, "LEFT", -Spacing.MEDIUM, 0)
        else
            frame:SetPoint("RIGHT", header, "RIGHT")
        end
        headerAction = frame
        ApplyContentInteractive()
    end

    ---Locks or unlocks the header On/Off switch without changing the feature state.
    ---@param isEnabled boolean
    function section:SetToggleEnabled(isEnabled)
        toggleInteractive = isEnabled == true
        ApplyToggleInteractive()
    end

    ---Hover text for the On/Off switch. Shown while the switch is locked (catcher is on top).
    ---@param populate fun(tooltip: GameTooltip)
    function section:SetToggleTooltip(populate)
        assert(type(populate) == "function", "FeatureSection toggle tooltip requires a populate function")
        if not toggleCatcher then
            return
        end
        Widgets.AttachTooltip(toggleCatcher, "ANCHOR_TOP", populate)
    end

    ---Called by a parent FeatureSection so nesting does not overwrite this section's On/Off.
    ---@param parentEnabled boolean
    function section:SetParentFeatureEnabled(parentEnabled)
        parentFeatureEnabled = parentEnabled == true
        ApplyContentInteractive()
    end

    function section:SetContentHeight(height)
        assert(type(height) == "number" and height >= 0, "Bad content height")
        contentHeight = height
        ApplyContentHeight()
    end

    function section:GetHeight()
        return inner:GetHeight()
    end

    function section:RefreshContentInteractive()
        ApplyContentInteractive()
    end

    -- Mount before the first NotifyHeight so SetEntryHeight is always valid.
    stack:Add(section, inner:GetHeight(), options.spacingBefore)

    ApplyContentInteractive()
    ApplyContentHeight()
    return section
end
