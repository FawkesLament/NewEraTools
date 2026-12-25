-- Tactical Note collapsible condition rules card: note name, difficulty, and personal role/class/spec scope controls.
local _, ns = ...
local L = ns.L
local Theme = ns.Theme
local Player = ns.Api.Player
local Unit = ns.Api.Unit
local Dropdown = ns.Dropdown
local Widgets = ns.Widgets

local Colors = Theme.Colors
local Fonts = Theme.Fonts
local Sizes = Theme.Sizes
local Spacing = Theme.Spacing

local TacticalNote = ns.Modules.Get("TacticalNote")
local Internals = ns.Modules.Internals("TacticalNote")

local ConditionCard = {}
Internals.ConditionCard = ConditionCard

local CFG = {
    CARD_PADDING = Spacing.SMALL,
    CARD_ROW_GAP = 6,
    COND_ROW_HEIGHT = Sizes.CONTROL_HEIGHT,
}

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

---@class TacticalNoteConditionCardCallbacks
---@field onNameChanged fun(trimmedName: string)
---@field onUpdateNote fun(patch: table, silent: boolean|nil)

---@class TacticalNoteConditionCard
---@field Refresh fun(self: TacticalNoteConditionCard, entry: TacticalNoteEntry|nil, expanded: boolean)
---@field GetDesiredHeight fun(self: TacticalNoteConditionCard, entry: TacticalNoteEntry|nil, expanded: boolean): number

---Creates the collapsible condition rules card inside the given slot frame.
---@param slot Frame
---@param callbacks TacticalNoteConditionCardCallbacks
---@return TacticalNoteConditionCard
function ConditionCard.Create(slot, callbacks)
    local suppressNameChanged = false
    local specDropdownClass = nil
    local currentEntry = nil

    local condCard = Widgets.CreateSurface(slot, Colors.Surface.CARD, Colors.Border.CARD)
    condCard:SetPoint("TOPLEFT", slot, "TOPLEFT", 0, -Spacing.SMALL)
    condCard:SetPoint("BOTTOMRIGHT", slot, "BOTTOMRIGHT", 0, 0)
    condCard:Hide()

    -- Condition Row 1: Name + Difficulty + (Personal only) Scope.
    local condRow1 = CreateFrame("Frame", nil, condCard)
    condRow1:SetHeight(CFG.COND_ROW_HEIGHT)
    condRow1:SetPoint("TOPLEFT", condCard, "TOPLEFT", CFG.CARD_PADDING, -CFG.CARD_PADDING)
    condRow1:SetPoint("TOPRIGHT", condCard, "TOPRIGHT", -CFG.CARD_PADDING, -CFG.CARD_PADDING)

    local nameLabel = Widgets.CreateLabel(condRow1, Fonts.BODY, L.COMMON_NAME)
    nameLabel:SetPoint("LEFT", condRow1, "LEFT")

    local nameBox = Widgets.CreateTextBox(condRow1, 132, 48)
    nameBox:SetPoint("LEFT", nameLabel, "RIGHT", Spacing.SMALL, 0)
    nameBox:SetScript("OnTextChanged", function(self, userInput)
        if suppressNameChanged or not userInput or not currentEntry then
            return
        end
        local trimmed = (self:GetText() or ""):match("^%s*(.-)%s*$")
        if trimmed ~= "" then
            callbacks.onNameChanged(trimmed)
        end
    end)

    local diffLabel = Widgets.CreateLabel(condRow1, Fonts.BODY, L.COMMON_DIFFICULTY)
    diffLabel:SetPoint("LEFT", nameBox, "RIGHT", Spacing.SMALL, 0)

    local noteDiffItems = {
        { value = TacticalNote.DIFF_ANY, text = L.DIFFICULTY_ANY },
        { value = TacticalNote.DIFF_MYTHIC, text = L.DIFFICULTY_MYTHIC },
        { value = TacticalNote.DIFF_HEROIC, text = L.DIFFICULTY_HEROIC },
        { value = TacticalNote.DIFF_NORMAL, text = L.DIFFICULTY_NORMAL },
    }
    local diffDropdown = Dropdown.Create(condRow1, noteDiffItems, function(nextDiff)
        if not currentEntry then
            return
        end
        callbacks.onUpdateNote({ difficulty = nextDiff })
    end)
    diffDropdown:SetAutoWidth(false)
    diffDropdown:SetWidth(84)
    diffDropdown:SetPoint("LEFT", diffLabel, "RIGHT", Spacing.SMALL, 0)

    local scopeLabel = Widgets.CreateLabel(condRow1, Fonts.BODY, L.TACTICAL_NOTE_SCOPE)
    scopeLabel:SetPoint("LEFT", diffDropdown, "RIGHT", Spacing.SMALL, 0)

    local scopeItems = {
        { value = TacticalNote.SCOPE_ALWAYS, text = L.COMMON_ALL },
        { value = TacticalNote.SCOPE_ROLE, text = L.COMMON_ROLE },
        { value = TacticalNote.SCOPE_CLASS, text = L.COMMON_CLASS },
        { value = TacticalNote.SCOPE_SPEC, text = L.COMMON_SPEC },
    }
    local scopeDropdown = Dropdown.Create(condRow1, scopeItems, function(nextScope)
        if not currentEntry then
            return
        end
        callbacks.onUpdateNote({ scopeType = nextScope })
    end)
    scopeDropdown:SetAutoWidth(false)
    scopeDropdown:SetWidth(70)
    scopeDropdown:SetPoint("LEFT", scopeLabel, "RIGHT", Spacing.SMALL, 0)

    -- Condition Row 2: Personal scope target (Role / Class / Class+Spec) + Use Current button.
    local condRow2 = CreateFrame("Frame", nil, condCard)
    condRow2:SetHeight(CFG.COND_ROW_HEIGHT)
    condRow2:SetPoint("TOPLEFT", condRow1, "BOTTOMLEFT", 0, -CFG.CARD_ROW_GAP)
    condRow2:SetPoint("TOPRIGHT", condRow1, "BOTTOMRIGHT", 0, -CFG.CARD_ROW_GAP)

    local roleLabel = Widgets.CreateLabel(condRow2, Fonts.BODY, L.COMMON_ROLE)
    roleLabel:SetPoint("LEFT", condRow2, "LEFT")

    local roleControl = Widgets.CreateSegmentedControl(condRow2, {
        { value = "TANK", text = L.ROLE_TANK },
        { value = "HEALER", text = L.ROLE_HEALER },
        { value = "DAMAGER", text = L.ROLE_DAMAGER },
    }, function(nextRole)
        if not currentEntry then
            return
        end
        callbacks.onUpdateNote({ scopeRole = nextRole })
    end)
    roleControl:SetPoint("LEFT", roleLabel, "RIGHT", Spacing.SMALL, 0)

    local classLabel = Widgets.CreateLabel(condRow2, Fonts.BODY, L.COMMON_CLASS)
    classLabel:SetPoint("LEFT", condRow2, "LEFT")

    local classDropdown = Dropdown.Create(condRow2, BuildClassDropdownItems(), function(nextClass)
        if not currentEntry then
            return
        end
        local patch = { scopeClassFile = nextClass }
        if currentEntry.scopeType == TacticalNote.SCOPE_SPEC then
            local specs = Player.ListSpecializationsForClass(nextClass)
            patch.scopeSpecID = specs[1] and specs[1].id or nil
        end
        callbacks.onUpdateNote(patch)
    end)
    classDropdown:SetAutoWidth(false)
    classDropdown:SetWidth(112)
    classDropdown:SetJustifyH("LEFT")
    classDropdown:SetPoint("LEFT", classLabel, "RIGHT", Spacing.SMALL, 0)

    local specLabel = Widgets.CreateLabel(condRow2, Fonts.BODY, L.COMMON_SPEC)
    specLabel:SetPoint("LEFT", classDropdown, "RIGHT", Spacing.MEDIUM, 0)

    local specDropdown = Dropdown.Create(condRow2, {}, function(nextSpecID)
        if not currentEntry then
            return
        end
        callbacks.onUpdateNote({ scopeSpecID = nextSpecID })
    end)
    specDropdown:SetAutoWidth(false)
    specDropdown:SetWidth(112)
    specDropdown:SetJustifyH("LEFT")
    specDropdown:SetPoint("LEFT", specLabel, "RIGHT", Spacing.SMALL, 0)

    local setCurrentButton = Widgets.CreateButton(condRow2, L.COMMON_SET_CURRENT, function()
        if not currentEntry then
            return
        end
        local ctx = Player.GetActivationContext()
        callbacks.onUpdateNote({
            scopeRole = ctx.role,
            scopeClassFile = ctx.classFile,
            scopeSpecID = ctx.specializationId,
        })
    end, "secondary")
    setCurrentButton:SetPoint("RIGHT", condRow2, "RIGHT")

    ---@param classFile string|nil
    local function SyncSpecDropdownItems(classFile)
        if specDropdownClass == classFile then
            return
        end
        specDropdownClass = classFile
        specDropdown:SetItems(BuildSpecDropdownItems(classFile))
    end

    ---@type TacticalNoteConditionCard
    local instance = {}

    instance.GetDesiredHeight = function(_, entry, expanded)
        if not expanded or not entry then
            return 0
        end
        local cardHeight = CFG.CARD_PADDING * 2 + CFG.COND_ROW_HEIGHT
        if entry.kind == TacticalNote.KIND_PERSONAL and entry.scopeType ~= TacticalNote.SCOPE_ALWAYS then
            cardHeight = cardHeight + CFG.CARD_ROW_GAP + CFG.COND_ROW_HEIGHT
        end
        return cardHeight + Spacing.SMALL
    end

    instance.Refresh = function(_, entry, expanded)
        currentEntry = entry
        local showCard = expanded == true and entry ~= nil
        condCard:SetShown(showCard)
        if not showCard then
            diffDropdown:Close()
            scopeDropdown:Close()
            classDropdown:Close()
            specDropdown:Close()
            return
        end

        suppressNameChanged = true
        if nameBox:GetText() ~= entry.name then
            nameBox:SetText(entry.name)
        end
        suppressNameChanged = false

        diffDropdown:SetSelected(entry.difficulty)

        local isPersonal = entry.kind == TacticalNote.KIND_PERSONAL
        scopeLabel:SetShown(isPersonal)
        scopeDropdown:SetShown(isPersonal)
        if isPersonal then
            scopeDropdown:SetSelected(entry.scopeType)
        else
            scopeDropdown:Close()
        end

        local showRow2 = isPersonal and entry.scopeType ~= TacticalNote.SCOPE_ALWAYS
        condRow2:SetShown(showRow2)
        if showRow2 then
            local isRole = entry.scopeType == TacticalNote.SCOPE_ROLE
            local isClass = entry.scopeType == TacticalNote.SCOPE_CLASS
            local isSpec = entry.scopeType == TacticalNote.SCOPE_SPEC

            roleLabel:SetShown(isRole)
            roleControl:SetShown(isRole)
            if isRole then
                roleControl:SetSelected(entry.scopeRole or "DAMAGER")
            end

            classLabel:SetShown(isClass or isSpec)
            classDropdown:SetShown(isClass or isSpec)
            if isClass or isSpec then
                local classFile = entry.scopeClassFile
                    or Player.GetClassFileForSpecialization(entry.scopeSpecID)
                    or Player.GetClassFile()
                if classFile ~= entry.scopeClassFile then
                    callbacks.onUpdateNote({ scopeClassFile = classFile }, true)
                end
                classDropdown:SetSelected(classFile or "")
                if isSpec then
                    SyncSpecDropdownItems(classFile)
                end
            else
                classDropdown:Close()
            end

            specLabel:SetShown(isSpec)
            specDropdown:SetShown(isSpec)
            if isSpec then
                if not entry.scopeSpecID then
                    local specs = Player.ListSpecializationsForClass(entry.scopeClassFile)
                    local fallbackSpec = specs[1] and specs[1].id or Player.GetSpecializationId()
                    if fallbackSpec then
                        callbacks.onUpdateNote({ scopeSpecID = fallbackSpec }, true)
                    end
                end
                specDropdown:SetSelected(entry.scopeSpecID or "")
            else
                specDropdown:Close()
            end

            setCurrentButton:SetShown(true)
        else
            classDropdown:Close()
            specDropdown:Close()
        end
    end

    return instance
end
