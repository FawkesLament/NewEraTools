-- Main panel section registration and settings UI for the Companion Pet feature.
local _, ns = ...
local L = ns.L
local Theme = ns.Theme
local Checkbox = ns.Checkbox
local FeatureSection = ns.FeatureSection
local Layout = ns.Layout
local Slider = ns.Slider
local Widgets = ns.Widgets

local Colors = Theme.Colors
local Fonts = Theme.Fonts
local Sizes = Theme.Sizes
local Spacing = Theme.Spacing

local CompanionPet = ns.Modules.Get("CompanionPet")

local DESC_FALLBACK_HEIGHT = Theme.FontStyles[Fonts.SMALL_MUTED].size + Spacing.TINY
local RULE_LINE_HEIGHT = Theme.FontStyles[Fonts.BODY].size + Spacing.SMALL
local SPECIFIC_PET_INPUT_WIDTH = 140
local SPECIFIC_PET_MAX_LETTERS = 64

---Fills the feature body with grouped settings cards. Returns the content height.
---@param content Frame
---@return number
local function BuildContent(content)
    local body = Layout.Stack(content, {
        paddingX = Spacing.SMALL,
        paddingY = Spacing.SMALL,
        spacing = Spacing.MEDIUM,
    })

    -- Card 1: Casual Companion (independent header toggle controls casualEnabled)
    local casualSection = FeatureSection.Create(body, {
        title = L.COMPANION_PET_SECTION_CASUAL,
        enabled = CompanionPet:IsCasualEnabled(),
        onEnabledChanged = function(enabled)
            CompanionPet:SetCasualEnabled(enabled)
        end,
    })
    local casualBody = Layout.Stack(casualSection.content, {
        spacing = Spacing.SMALL,
    })

    local casualDescRow = casualBody:AddRow(DESC_FALLBACK_HEIGHT)
    local casualDescLabel = Widgets.CreateLabel(casualDescRow, Fonts.SMALL_MUTED, L.COMPANION_PET_CASUAL_DESC)
    casualDescLabel:SetJustifyH("LEFT")
    casualDescLabel:SetJustifyV("TOP")
    casualDescLabel:SetWordWrap(true)
    casualDescLabel:SetPoint("TOPLEFT", casualDescRow, "TOPLEFT")
    casualDescLabel:SetPoint("TOPRIGHT", casualDescRow, "TOPRIGHT")

    local poolRow = casualBody:AddRow(Sizes.CONTROL_ROW_HEIGHT, Spacing.MEDIUM)

    local poolLabel = Widgets.CreateLabel(poolRow, Fonts.BODY, L.COMPANION_PET_PET_POOL)
    poolLabel:SetJustifyH("LEFT")

    local speciesBox = Widgets.CreateTextBox(poolRow, SPECIFIC_PET_INPUT_WIDTH, SPECIFIC_PET_MAX_LETTERS)
    local speciesPlaceholder = Widgets.CreateLabel(speciesBox, Fonts.SMALL_MUTED, L.COMPANION_PET_SPECIES_ID_PLACEHOLDER)
    speciesPlaceholder:SetPoint("CENTER", speciesBox, "CENTER")
    Widgets.AttachTooltip(speciesBox, "ANCHOR_TOP", function(tooltip)
        tooltip:SetText(L.COMPANION_PET_SPECIES_ID_TOOLTIP)
    end)

    local speciesStatus = Widgets.CreateLabel(poolRow, Fonts.BODY, "")
    speciesStatus:SetJustifyH("LEFT")
    speciesStatus:SetWordWrap(false)

    local function UpdatePlaceholder()
        local hasText = (speciesBox:GetText() or "") ~= ""
        if hasText or speciesBox:HasFocus() then
            speciesPlaceholder:Hide()
        else
            speciesPlaceholder:Show()
        end
    end

    local function ApplySpeciesStatus(status, petLink)
        if status == "OK" then
            speciesStatus:SetText(petLink or "")
            speciesStatus:SetTextColor(Widgets.UnpackColor(Colors.Text.PRIMARY))
        elseif status == "INVALID_ID" then
            speciesStatus:SetText(L.COMPANION_PET_SPECIES_ID_INVALID)
            speciesStatus:SetTextColor(Widgets.UnpackColor(Colors.Status.DANGER))
        elseif status == "INVALID_NAME" then
            speciesStatus:SetText(L.COMPANION_PET_SPECIES_NAME_INVALID)
            speciesStatus:SetTextColor(Widgets.UnpackColor(Colors.Status.DANGER))
        elseif status == "NOT_OWNED" then
            speciesStatus:SetText(L.COMPANION_PET_SPECIES_NOT_OWNED)
            speciesStatus:SetTextColor(Widgets.UnpackColor(Colors.Status.DANGER))
        else
            speciesStatus:SetText("")
        end
    end

    local function SyncSpecificControls()
        local isSpecific = CompanionPet:GetPetPool() == CompanionPet.POOL_SPECIFIC
        speciesBox:SetShown(isSpecific)
        speciesStatus:SetShown(isSpecific)
        if isSpecific then
            UpdatePlaceholder()
            local status, petLink = CompanionPet:ResolveSpecificPet(speciesBox:GetText())
            ApplySpeciesStatus(status, petLink)
        end
    end

    local savedSpeciesID = CompanionPet:GetSpecificSpeciesID()
    if savedSpeciesID then
        speciesBox:SetText(tostring(savedSpeciesID))
    end
    speciesBox:HookScript("OnEditFocusGained", UpdatePlaceholder)
    speciesBox:HookScript("OnTextChanged", UpdatePlaceholder)
    speciesBox:HookScript("OnEditFocusLost", function(self)
        local text = self:GetText() or ""
        local status, petLink, resolvedSpeciesID = CompanionPet:ResolveSpecificPet(text)
        if resolvedSpeciesID then
            local idText = tostring(resolvedSpeciesID)
            if text ~= idText then
                self:SetText(idText)
            end
            CompanionPet:SetSpecificSpeciesID(resolvedSpeciesID)
        else
            CompanionPet:SetSpecificSpeciesID(text)
        end
        UpdatePlaceholder()
        ApplySpeciesStatus(status, petLink)
    end)

    local poolControl
    poolControl = Widgets.CreateSegmentedControl(poolRow, {
        { value = CompanionPet.POOL_ALL, text = L.COMPANION_PET_PET_POOL_ALL },
        { value = CompanionPet.POOL_FAVORITES, text = L.COMPANION_PET_PET_POOL_FAVORITES },
        { value = CompanionPet.POOL_SPECIFIC, text = L.COMPANION_PET_PET_POOL_SPECIFIC },
    }, function(poolValue)
        if not CompanionPet:IsCasualEnabled() then
            return
        end
        CompanionPet:SetPetPool(poolValue)
        poolControl:SetSelected(CompanionPet:GetPetPool())
        SyncSpecificControls()
    end)
    poolControl:SetSelected(CompanionPet:GetPetPool())

    Layout.Row(poolRow, { poolLabel, poolControl }, Spacing.LARGE)
    speciesBox:ClearAllPoints()
    speciesBox:SetPoint("LEFT", poolControl, "RIGHT", Spacing.MEDIUM, 0)
    speciesStatus:ClearAllPoints()
    speciesStatus:SetPoint("LEFT", speciesBox, "RIGHT", Spacing.MEDIUM, 0)
    speciesStatus:SetPoint("RIGHT", poolRow, "RIGHT")
    SyncSpecificControls()

    local cooldownRow = casualBody:AddRow(Sizes.CONTROL_ROW_HEIGHT)
    local cooldownCell, instanceCell = Layout.SplitRow(cooldownRow, Spacing.XLARGE)

    local cooldownLabel = Widgets.CreateLabel(cooldownCell, Fonts.BODY, L.COMPANION_PET_COOLDOWN)
    cooldownLabel:SetJustifyH("LEFT")
    local cooldownSlider = Slider.Create(
        cooldownCell,
        CompanionPet.COOLDOWN_MINUTES_MIN,
        CompanionPet.COOLDOWN_MINUTES_MAX,
        CompanionPet.COOLDOWN_MINUTES_STEP,
        { suffix = L.COMPANION_PET_MINUTES_SUFFIX }
    )
    cooldownSlider:SetValue(CompanionPet:GetCooldownMinutes())
    cooldownSlider:SetScript("OnValueChanged", function(_, rawValue)
        CompanionPet:SetCooldownMinutes(rawValue)
    end)
    Layout.PlaceSlider(cooldownCell, cooldownLabel, cooldownSlider)

    local instanceBox = Checkbox.Create(instanceCell)
    instanceBox:SetChecked(CompanionPet:IsDisableInInstance())
    instanceBox:SetScript("OnClick", function(self)
        if not CompanionPet:IsCasualEnabled() then
            self:SetChecked(CompanionPet:IsDisableInInstance())
            return
        end
        CompanionPet:SetDisableInInstance(self:GetChecked())
        self:SetChecked(CompanionPet:IsDisableInInstance())
    end)
    local instanceLabel = Widgets.CreateLabel(instanceCell, Fonts.BODY, L.COMPANION_PET_DISABLE_IN_INSTANCE)
    instanceLabel:SetJustifyH("LEFT")
    instanceLabel:SetWordWrap(false)
    Layout.Row(instanceCell, { instanceBox, instanceLabel }, Spacing.SMALL)
    instanceBox:SetHitRectInsets(0, -(instanceLabel:GetStringWidth() + Spacing.SMALL), 0, 0)

    local function SyncCasualHeight()
        local measured = casualDescLabel:GetStringHeight()
        local descHeight = (type(measured) == "number" and measured > 0) and math.ceil(measured) or DESC_FALLBACK_HEIGHT
        casualBody:SetEntryHeight(casualDescRow, descHeight)
        casualSection:SetContentHeight(casualBody:GetHeight())
        if content.SetContentHeight then
            content:SetContentHeight(body:GetHeight())
        end
    end

    Layout.OnWidth(casualSection.content, SyncCasualHeight)
    SyncCasualHeight()
    casualSection:RefreshContentInteractive()

    -- Card 2: Utility Companion (independent header toggle controls utilityEnabled)
    local utilitySection = FeatureSection.Create(body, {
        title = L.COMPANION_PET_SECTION_UTILITY,
        enabled = CompanionPet:IsUtilityEnabled(),
        onEnabledChanged = function(enabled)
            CompanionPet:SetUtilityEnabled(enabled)
        end,
    })
    local utilityBody = Layout.Stack(utilitySection.content, {
        spacing = Spacing.TINY,
    })

    local descRow = utilityBody:AddRow(DESC_FALLBACK_HEIGHT)
    local descLabel = Widgets.CreateLabel(descRow, Fonts.SMALL_MUTED, L.COMPANION_PET_UTILITY_DESC)
    descLabel:SetJustifyH("LEFT")
    descLabel:SetJustifyV("TOP")
    descLabel:SetWordWrap(true)
    descLabel:SetPoint("TOPLEFT", descRow, "TOPLEFT")
    descLabel:SetPoint("TOPRIGHT", descRow, "TOPRIGHT")

    local rules = CompanionPet.PROFESSION_PET_RULES
    for i = 1, #rules do
        local rule = rules[i]
        local ruleRow = utilityBody:AddRow(RULE_LINE_HEIGHT, i == 1 and Spacing.LARGE or Spacing.TINY)
        local petList = table.concat(rule.petLabels, L.COMPANION_PET_PET_SEPARATOR)
        local lineText = string.format(L.COMPANION_PET_UTILITY_RULE_LINE, rule.professionLabel, petList)
        local ruleLabel = Widgets.CreateLabel(ruleRow, Fonts.BODY, lineText)
        ruleLabel:SetJustifyH("LEFT")
        ruleLabel:SetWordWrap(false)
        ruleLabel:SetPoint("LEFT", ruleRow, "LEFT", Spacing.SMALL, 0)
        ruleLabel:SetPoint("RIGHT", ruleRow, "RIGHT")
    end

    local function SyncUtilityHeight()
        local measured = descLabel:GetStringHeight()
        local descHeight = (type(measured) == "number" and measured > 0) and math.ceil(measured) or DESC_FALLBACK_HEIGHT
        utilityBody:SetEntryHeight(descRow, descHeight)
        utilitySection:SetContentHeight(utilityBody:GetHeight())
        if content.SetContentHeight then
            content:SetContentHeight(body:GetHeight())
        end
    end

    Layout.OnWidth(utilitySection.content, SyncUtilityHeight)
    SyncUtilityHeight()
    utilitySection:RefreshContentInteractive()

    return body:GetHeight()
end

---@param container Frame
---@return number
local function Build(container)
    return BuildContent(container)
end

function CompanionPet:OnEnable()
    ns.MainPanel:RegisterSection({
        title = L.COMPANION_PET_TITLE,
        group = ns.PanelGroups.OFF_DUTY,
        subtitle = L.COMPANION_PET_SUBTITLE,
        build = Build,
    })
    self:StartMonitoring()
end
