local _, ns = ...
local Internals = ns.Modules.Internals("AuraTracker")
local L = ns.L
local Theme = ns.Theme
local Layout = ns.Layout
local Aura = ns.Api.Aura
local Player = ns.Api.Player
local Unit = ns.Api.Unit
local Dropdown = ns.Dropdown
local Widgets = ns.Widgets
local Activation = Internals.Activation
local Schema = Internals.Schema

local Fonts = Theme.Fonts
local Sizes = Theme.Sizes
local Spacing = Theme.Spacing

local AuraTracker = ns.Modules.Get("AuraTracker")

local SPELL_IDS_BOX_WIDTH = 220
local SCOPE_DROPDOWN_WIDTH = 130

---@class AuraTrackerUI
local UI = Internals.UI

local Controls = UI.Controls

---@return DropdownItem[]
local function BuildClassDropdownItems()
    local items = {}
    for _, info in ipairs(Player.ListAllClasses()) do
        items[#items + 1] = {
            value = info.classFile,
            text = info.name,
            color = Unit.GetClassColor(info.classFile),
        }
    end
    return items
end

---@param classFile string|nil
---@return DropdownItem[]
local function BuildSpecDropdownItems(classFile)
    local items = {}
    if not classFile then
        return items
    end
    for _, spec in ipairs(Player.ListSpecializationsForClass(classFile)) do
        items[#items + 1] = {
            value = spec.id,
            text = spec.name,
        }
    end
    return items
end

---@param trackerId integer
---@return string|nil
local function ResolveDisplayedClassForSpec(trackerId)
    local specId = AuraTracker:GetScopeSpecID(trackerId)
    local fromSpec = Player.GetClassFileForSpecialization(specId)
    if fromSpec then
        return fromSpec
    end
    local savedClass = AuraTracker:GetScopeClassFile(trackerId)
    if savedClass then
        return savedClass
    end
    return Player.GetClassFile()
end

---@param classFile string|nil
local function SyncSpecDropdownItems(classFile)
    if not UI.scopeSpecDropdown then
        return
    end
    if UI.scopeSpecDropdownClass == classFile then
        return
    end
    UI.scopeSpecDropdownClass = classFile
    UI.scopeSpecDropdown:SetItems(BuildSpecDropdownItems(classFile))
end

function UI.RefreshActivationScopeControl()
    if not UI.activationScopeControl then
        return
    end
    local trackerId = UI.ResolveSelectedTrackerId()
    if not trackerId then
        return
    end
    local scopeType = AuraTracker:GetScopeType(trackerId)
    UI.activationScopeControl:SetSelected(scopeType)

    local isSpec = scopeType == Activation.SPEC
    local isClass = scopeType == Activation.CLASS
    local isRole = scopeType == Activation.ROLE
    local isAlways = scopeType == Activation.ALWAYS

    if UI.scopeClassDropdown then
        UI.scopeClassDropdown:SetShown(isSpec or isClass)
        if not (isSpec or isClass) then
            UI.scopeClassDropdown:Close()
        end
    end
    if UI.scopeSpecDropdown then
        UI.scopeSpecDropdown:SetShown(isSpec)
        if not isSpec then
            UI.scopeSpecDropdown:Close()
        end
    end
    if UI.scopeRoleControl then
        UI.scopeRoleControl:SetShown(isRole)
    end
    if UI.scopeAlwaysHint then
        UI.scopeAlwaysHint:SetShown(isAlways)
    end

    if isSpec then
        local classFile = ResolveDisplayedClassForSpec(trackerId)
        if UI.scopeClassDropdown then
            UI.scopeClassDropdown:SetSelected(classFile or "")
        end
        SyncSpecDropdownItems(classFile)
        if UI.scopeSpecDropdown then
            local specId = AuraTracker:GetScopeSpecID(trackerId)
            UI.scopeSpecDropdown:SetSelected(specId or "")
        end
    elseif isClass then
        if UI.scopeClassDropdown then
            local classFile = AuraTracker:GetScopeClassFile(trackerId)
            UI.scopeClassDropdown:SetSelected(classFile or "")
        end
    elseif isRole then
        if UI.scopeRoleControl then
            UI.scopeRoleControl:SetSelected(AuraTracker:GetScopeRole(trackerId))
        end
    end

    if UI.scopeSetCurrentButton then
        if isAlways then
            UI.scopeSetCurrentButton:Hide()
        else
            local anchor = isSpec and UI.scopeSpecDropdown or (isClass and UI.scopeClassDropdown or UI.scopeRoleControl)
            UI.scopeSetCurrentButton:ClearAllPoints()
            if anchor then
                UI.scopeSetCurrentButton:SetPoint("LEFT", anchor, "RIGHT", Spacing.SMALL, 0)
            end
            UI.scopeSetCurrentButton:Show()
        end
    end
end

---@param trackerId integer
local function ApplyCurrentPlayerToActiveScope(trackerId)
    local scopeType = AuraTracker:GetScopeType(trackerId)
    if scopeType == Activation.SPEC then
        local specId = Player.GetSpecializationId()
        if specId then
            AuraTracker:SetScopeSpecID(trackerId, specId)
        end
    elseif scopeType == Activation.CLASS then
        local classFile = Player.GetClassFile()
        if classFile then
            AuraTracker:SetScopeClassFile(trackerId, classFile)
        end
    elseif scopeType == Activation.ROLE then
        local role = Player.GetRole()
        if role then
            AuraTracker:SetScopeRole(trackerId, role)
        end
    end
end

---Keeps the current type when the new unit still supports it; otherwise the one type that unit allows.
---@param unit string
---@param current string
---@return string
local function PreferredAuraType(unit, current)
    if Aura.IsSupportedSource(unit, current) then
        return current
    end
    if Aura.IsSupportedSource(unit, Schema.AURA_HELPFUL) then
        return Schema.AURA_HELPFUL
    end
    return Schema.AURA_HARMFUL
end

---@param unit string
---@return string
local function SourceLimitationHint(unit)
    if unit == Schema.UNIT_PLAYER then
        return L.AURA_TRACKER_SOURCE_HINT_PLAYER
    end
    return L.AURA_TRACKER_SOURCE_HINT_EXTERNAL
end

---Shows this bar's unit and aura type, and locks aura types the tracker does not implement yet.
function UI.RefreshSourceControls()
    local trackerId = UI.ResolveSelectedTrackerId()
    if not trackerId or not UI.unitControl then
        return
    end
    local unit = AuraTracker:GetUnit(trackerId)
    local auraType = AuraTracker:GetAuraType(trackerId)
    UI.unitControl:SetSelected(unit)
    if UI.auraTypeControl then
        UI.auraTypeControl:SetSegmentEnabled(Schema.AURA_HELPFUL, Aura.IsSupportedSource(unit, Schema.AURA_HELPFUL))
        UI.auraTypeControl:SetSegmentEnabled(Schema.AURA_HARMFUL, Aura.IsSupportedSource(unit, Schema.AURA_HARMFUL))
        UI.auraTypeControl:SetSelected(auraType)
    end
    if UI.sourceHintLabel then
        UI.sourceHintLabel:SetText(SourceLimitationHint(unit))
    end
end

local function CommitSpellIdsFromBox()
    if UI.refreshingControls or not UI.spellIdsBox then
        return
    end
    local trackerId = UI.ResolveSelectedTrackerId()
    if not trackerId then
        return
    end
    local spellIds = AuraTracker.ParseSpellIdsText(UI.spellIdsBox:GetText())
    AuraTracker:SetSpellIds(trackerId, spellIds)
    UI.spellIdsBox:SetText(AuraTracker.FormatSpellIds(AuraTracker:GetSpellIds(trackerId)))
    UI.RefreshEditorHeader(trackerId)
    UI.SyncTrackerRow(trackerId)
end

---@param content Frame
---@return number
function UI.BuildBasicSection(content)
    local body = Layout.Stack(content, { spacing = Spacing.SMALL })

    local spellRow = body:AddRow(Sizes.CONTROL_ROW_HEIGHT)
    local spellLabel = Widgets.CreateLabel(spellRow, Fonts.BODY, L.AURA_TRACKER_SPELL_ID)
    spellLabel:SetJustifyH("LEFT")
    UI.spellIdsBox = Widgets.CreateTextBox(spellRow, SPELL_IDS_BOX_WIDTH)
    Widgets.AttachTooltip(UI.spellIdsBox, "ANCHOR_TOP", function(tooltip)
        tooltip:SetText(L.AURA_TRACKER_SPELL_ID_TOOLTIP)
    end)
    UI.spellIdsBox:SetScript("OnEnterPressed", function(self)
        CommitSpellIdsFromBox()
        self:ClearFocus()
    end)
    UI.spellIdsBox:HookScript("OnEditFocusLost", function()
        CommitSpellIdsFromBox()
    end)
    Layout.Row(spellRow, { spellLabel, UI.spellIdsBox }, Spacing.LARGE)

    local unitRow = body:AddRow(Sizes.CONTROL_ROW_HEIGHT)
    UI.unitControl = Controls.AddSegmentedRow(unitRow, L.AURA_TRACKER_UNIT, {
        { value = Schema.UNIT_PLAYER, text = L.AURA_TRACKER_UNIT_PLAYER },
        { value = Schema.UNIT_TARGET, text = L.AURA_TRACKER_UNIT_TARGET },
        { value = Schema.UNIT_FOCUS, text = L.AURA_TRACKER_UNIT_FOCUS },
    }, function(unit)
        if UI.refreshingControls or not UI.CanEditSelected() then
            return
        end
        local trackerId = UI.ResolveSelectedTrackerId()
        if not trackerId then
            return
        end
        local auraType = PreferredAuraType(unit, AuraTracker:GetAuraType(trackerId))
        AuraTracker:SetSource(trackerId, unit, auraType)
        UI.RefreshSourceControls()
    end)

    -- Both types stay visible so the model can grow; unsupported ones cannot be clicked.
    local auraTypeRow = body:AddRow(Sizes.CONTROL_ROW_HEIGHT)
    UI.auraTypeControl = Controls.AddSegmentedRow(auraTypeRow, L.AURA_TRACKER_AURA_TYPE, {
        { value = Schema.AURA_HELPFUL, text = L.AURA_TRACKER_AURA_HELPFUL },
        { value = Schema.AURA_HARMFUL, text = L.AURA_TRACKER_AURA_HARMFUL },
    }, function(auraType)
        if UI.refreshingControls or not UI.CanEditSelected() then
            return
        end
        local trackerId = UI.ResolveSelectedTrackerId()
        if not trackerId or not Aura.IsSupportedSource(AuraTracker:GetUnit(trackerId), auraType) then
            return
        end
        AuraTracker:SetAuraType(trackerId, auraType)
    end)
    UI.sourceHintLabel = Widgets.CreateLabel(auraTypeRow, Fonts.SMALL_MUTED, "")
    UI.sourceHintLabel:SetJustifyH("LEFT")
    UI.sourceHintLabel:SetWordWrap(false)
    UI.sourceHintLabel:SetPoint("LEFT", UI.auraTypeControl, "RIGHT", Spacing.LARGE, 0)
    UI.sourceHintLabel:SetPoint("RIGHT", auraTypeRow, "RIGHT")

    -- Tier 1: fixed 4-way scope type selector.
    local scopeRow = body:AddRow(Sizes.CONTROL_ROW_HEIGHT)
    local scopeLabel = Widgets.CreateLabel(scopeRow, Fonts.BODY, L.AURA_TRACKER_ACTIVATION_SCOPE)
    scopeLabel:SetJustifyH("LEFT")
    scopeLabel:SetPoint("LEFT", scopeRow, "LEFT")
    UI.activationScopeControl = Widgets.CreateSegmentedControl(scopeRow, {
        { value = Activation.SPEC, text = L.AURA_TRACKER_SCOPE_SPEC },
        { value = Activation.CLASS, text = L.AURA_TRACKER_SCOPE_CLASS },
        { value = Activation.ROLE, text = L.AURA_TRACKER_SCOPE_ROLE },
        { value = Activation.ALWAYS, text = L.AURA_TRACKER_SCOPE_ALWAYS },
    }, function(scopeType)
        if UI.refreshingControls or not UI.CanEditSelected() then
            return
        end
        local trackerId = UI.ResolveSelectedTrackerId()
        if not trackerId then
            return
        end
        AuraTracker:SetScopeType(trackerId, scopeType)
        UI.RefreshActivationScopeControl()
    end)
    UI.activationScopeControl:SetPoint("LEFT", scopeLabel, "RIGHT", Spacing.LARGE, 0)

    -- Tier 2: dimension-specific selector + quick "Use Current" button, aligned under Tier 1.
    local scopeDetailRow = body:AddRow(Sizes.CONTROL_ROW_HEIGHT)
    local detailOffset = scopeLabel:GetStringWidth() + Spacing.LARGE
    local scopeDetailHost = CreateFrame("Frame", nil, scopeDetailRow)
    scopeDetailHost:SetPoint("TOPLEFT", scopeDetailRow, "TOPLEFT", detailOffset, 0)
    scopeDetailHost:SetPoint("BOTTOMRIGHT", scopeDetailRow, "BOTTOMRIGHT")

    UI.scopeClassDropdown = Dropdown.Create(scopeDetailHost, BuildClassDropdownItems(), function(classFile)
        if UI.refreshingControls or not UI.CanEditSelected() then
            return
        end
        local trackerId = UI.ResolveSelectedTrackerId()
        if not trackerId then
            return
        end
        local scopeType = AuraTracker:GetScopeType(trackerId)
        if scopeType == Activation.SPEC then
            local specs = Player.ListSpecializationsForClass(classFile)
            if specs[1] then
                AuraTracker:SetScopeSpecID(trackerId, specs[1].id)
            end
        elseif scopeType == Activation.CLASS then
            AuraTracker:SetScopeClassFile(trackerId, classFile)
        end
        UI.RefreshActivationScopeControl()
    end)
    UI.scopeClassDropdown:SetAutoWidth(false)
    UI.scopeClassDropdown:SetWidth(SCOPE_DROPDOWN_WIDTH)
    UI.scopeClassDropdown:SetPoint("LEFT", scopeDetailHost, "LEFT")

    UI.scopeSpecDropdownClass = nil
    UI.scopeSpecDropdown = Dropdown.Create(scopeDetailHost, {}, function(specId)
        if UI.refreshingControls or not UI.CanEditSelected() then
            return
        end
        local trackerId = UI.ResolveSelectedTrackerId()
        if not trackerId then
            return
        end
        AuraTracker:SetScopeSpecID(trackerId, specId)
        UI.RefreshActivationScopeControl()
    end)
    UI.scopeSpecDropdown:SetAutoWidth(false)
    UI.scopeSpecDropdown:SetWidth(SCOPE_DROPDOWN_WIDTH)
    UI.scopeSpecDropdown:SetPoint("LEFT", UI.scopeClassDropdown, "RIGHT", Spacing.SMALL, 0)

    UI.scopeRoleControl = Widgets.CreateSegmentedControl(scopeDetailHost, {
        { value = "TANK", text = L.ROLE_TANK },
        { value = "HEALER", text = L.ROLE_HEALER },
        { value = "DAMAGER", text = L.ROLE_DAMAGER },
    }, function(role)
        if UI.refreshingControls or not UI.CanEditSelected() then
            return
        end
        local trackerId = UI.ResolveSelectedTrackerId()
        if not trackerId then
            return
        end
        AuraTracker:SetScopeRole(trackerId, role)
        UI.RefreshActivationScopeControl()
    end)
    UI.scopeRoleControl:SetPoint("LEFT", scopeDetailHost, "LEFT")

    UI.scopeAlwaysHint = Widgets.CreateLabel(scopeDetailHost, Fonts.SMALL_MUTED, L.AURA_TRACKER_SCOPE_ALWAYS_HINT)
    UI.scopeAlwaysHint:SetJustifyH("LEFT")
    UI.scopeAlwaysHint:SetWordWrap(false)
    UI.scopeAlwaysHint:SetPoint("LEFT", scopeDetailHost, "LEFT")

    UI.scopeSetCurrentButton = Widgets.CreateTextButton(scopeDetailHost, L.AURA_TRACKER_SCOPE_SET_CURRENT, function()
        if UI.refreshingControls or not UI.CanEditSelected() then
            return
        end
        local trackerId = UI.ResolveSelectedTrackerId()
        if not trackerId then
            return
        end
        ApplyCurrentPlayerToActiveScope(trackerId)
        UI.RefreshActivationScopeControl()
    end)

    UI.RefreshSourceControls()
    UI.RefreshActivationScopeControl()

    return body:GetHeight()
end
