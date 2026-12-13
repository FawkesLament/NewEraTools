local _, ns = ...
local Internals = ns.Modules.Internals("AuraTracker")
local Color = ns.Color
local Position = ns.Position
local Util = ns.Util
local Media = Internals.Media
local SharedMedia = ns.SharedMedia
local Activation = Internals.Activation
local Schema = Internals.Schema

local AuraTracker = ns.Modules.Get("AuraTracker")

local Settings = {}
Internals.Settings = Settings

-- Field writes notify through the same module callbacks the policy file uses.
---@param trackerId integer|nil
local function NotifyTrackerChanged(trackerId)
    if AuraTracker.OnTrackerChanged then
        AuraTracker:OnTrackerChanged(trackerId)
    end
end

---@param trackerId integer
local function NotifyAppearanceChanged(trackerId)
    if AuraTracker.OnAppearanceChanged then
        AuraTracker:OnAppearanceChanged(trackerId)
    end
end

---@param spellId any
---@return integer|nil
local function NormalizePositiveSpellId(spellId)
    if type(spellId) ~= "number" then
        return nil
    end
    local id = math.floor(spellId)
    if id < 1 or id ~= spellId then
        return nil
    end
    return id
end

---Returns a fresh deduplicated array of positive integer spell IDs, preserving order.
---@param spellIds any
---@return integer[]
local function NormalizeSpellIds(spellIds)
    local result = {}
    if type(spellIds) ~= "table" then
        return result
    end
    local seen = {}
    for _, raw in ipairs(spellIds) do
        local id = NormalizePositiveSpellId(raw)
        if id and not seen[id] then
            seen[id] = true
            result[#result + 1] = id
        end
    end
    return result
end

---@param left integer[]
---@param right integer[]
---@return boolean
local function SameSpellIds(left, right)
    if #left ~= #right then
        return false
    end
    for index = 1, #left do
        if left[index] ~= right[index] then
            return false
        end
    end
    return true
end

---@param unit any
---@return string
local function NormalizeUnit(unit)
    if Schema.UNITS[unit] then
        return unit
    end
    return Schema.UNIT_PLAYER
end

---@param auraType any
---@return string
local function NormalizeAuraType(auraType)
    if Schema.AURA_TYPES[auraType] then
        return auraType
    end
    return Schema.AURA_HELPFUL
end

---@param mode any
---@return string
local function NormalizeProgressMode(mode)
    if mode == Schema.PROGRESS_MODE_STACKS then
        return Schema.PROGRESS_MODE_STACKS
    end
    return Schema.PROGRESS_MODE_DURATION
end

---@param outline any
---@return string
local function NormalizeTextOutline(outline)
    if Schema.TEXT_OUTLINES[outline] then
        return outline
    end
    return Schema.TEXT_OUTLINE_DEFAULT
end

---@param kind any
---@return string
local function RequireTextKind(kind)
    assert(Schema.TEXT_KINDS[kind], "Bad text display kind: " .. tostring(kind))
    return kind
end

---@param tracker AuraTrackerInstance
---@param kind string
---@return AuraTrackerTextDisplay
local function RequireTextDisplay(tracker, kind)
    kind = RequireTextKind(kind)
    local displays = tracker.textDisplays
    if type(displays) ~= "table" then
        displays = {}
        tracker.textDisplays = displays
    end
    local display = displays[kind]
    if type(display) ~= "table" then
        display = {}
        displays[kind] = display
    end
    return display
end

---@param trackers AuraTrackerInstance[]
---@param trackerId integer
---@return AuraTrackerInstance|nil
---@return integer|nil
local function FindTracker(trackers, trackerId)
    for index, tracker in ipairs(trackers) do
        if tracker.id == trackerId then
            return tracker, index
        end
    end
    return nil
end

---@param self AuraTracker
---@param trackerId integer
---@return AuraTrackerInstance
local function RequireTracker(self, trackerId)
    local tracker = FindTracker(self.db.trackers, trackerId)
    assert(tracker ~= nil, "Unknown tracker: " .. tostring(trackerId))
    return tracker
end

---@param tracker AuraTrackerInstance
---@param field string
---@param color any
---@param fallback AuraTrackerColor
local function EnsureColorField(tracker, field, color, fallback)
    local normalized = Color.Normalize(color) or fallback
    if type(tracker[field]) ~= "table" then
        tracker[field] = { r = normalized.r, g = normalized.g, b = normalized.b }
    else
        Color.Copy(tracker[field], normalized)
    end
end

---Repairs one saved tracker. Add, duplicate, and OnInit call this.
---@param tracker AuraTrackerInstance
function Settings.Normalize(tracker)
    local defaults = Schema.NewTracker()
    Util.ApplyDefaults(tracker, defaults)

    tracker.enabled = tracker.enabled == true
    tracker.spellIds = NormalizeSpellIds(tracker.spellIds)
    tracker.spellId = nil
    tracker.unit = NormalizeUnit(tracker.unit)
    tracker.auraType = NormalizeAuraType(tracker.auraType)
    Activation.Normalize(tracker)
    tracker.showBar = tracker.showBar ~= false
    tracker.progressMode = NormalizeProgressMode(tracker.progressMode)
    tracker.maxStacks = Util.Snap(
        tracker.maxStacks or defaults.maxStacks,
        Schema.MAX_STACKS_MIN,
        Schema.MAX_STACKS_MAX,
        Schema.MAX_STACKS_STEP
    )
    tracker.width = Util.Snap(tracker.width or defaults.width, Schema.WIDTH_MIN, Schema.WIDTH_MAX, Schema.WIDTH_STEP)
    tracker.height =
        Util.Snap(tracker.height or defaults.height, Schema.HEIGHT_MIN, Schema.HEIGHT_MAX, Schema.HEIGHT_STEP)
    EnsureColorField(tracker, "fillColor", tracker.fillColor, defaults.fillColor)
    EnsureColorField(tracker, "backgroundColor", tracker.backgroundColor, defaults.backgroundColor)
    if type(tracker.texture) ~= "string" or tracker.texture == "" then
        tracker.texture = Schema.DEFAULT_TEXTURE
    end
    tracker.backgroundOpacity =
        Util.Snap(tracker.backgroundOpacity or 1, Schema.OPACITY_MIN, Schema.OPACITY_MAX, Schema.OPACITY_STEP)
    tracker.reverseFill = tracker.reverseFill == true
    tracker.vertical = tracker.vertical == true
    tracker.showBorder = tracker.showBorder == true
    EnsureColorField(tracker, "lineColor", tracker.lineColor, defaults.lineColor)
    tracker.lineThickness = Util.Snap(
        tracker.lineThickness or defaults.lineThickness,
        Schema.LINE_THICKNESS_MIN,
        Schema.LINE_THICKNESS_MAX,
        Schema.LINE_THICKNESS_STEP
    )
    tracker.showStackDividers = tracker.showStackDividers == true
    for kind, kindDefaults in pairs(defaults.textDisplays) do
        local display = RequireTextDisplay(tracker, kind)
        display.enabled = display.enabled == true
        if type(display.font) ~= "string" or display.font == "" then
            display.font = kindDefaults.font
        end
        display.fontSize = Util.Snap(
            display.fontSize or kindDefaults.fontSize,
            Schema.FONT_SIZE_MIN,
            Schema.FONT_SIZE_MAX,
            Schema.FONT_SIZE_STEP
        )
        local normalizedColor = Color.Normalize(display.color) or kindDefaults.color
        if type(display.color) ~= "table" then
            display.color = { r = normalizedColor.r, g = normalizedColor.g, b = normalizedColor.b }
        else
            Color.Copy(display.color, normalizedColor)
        end
        display.outline = NormalizeTextOutline(display.outline)
        display.offsetX = Util.Snap(
            display.offsetX or kindDefaults.offsetX,
            Schema.TEXT_OFFSET_MIN,
            Schema.TEXT_OFFSET_MAX,
            Schema.TEXT_OFFSET_STEP
        )
        display.offsetY = Util.Snap(
            display.offsetY or kindDefaults.offsetY,
            Schema.TEXT_OFFSET_MIN,
            Schema.TEXT_OFFSET_MAX,
            Schema.TEXT_OFFSET_STEP
        )
    end
    if not Position.IsValid(tracker.position) then
        tracker.position = {
            point = defaults.position.point,
            relativePoint = defaults.position.relativePoint,
            x = defaults.position.x,
            y = defaults.position.y,
        }
    end
end

---Numeric appearance field: get snaps the stored value.
---@param self AuraTracker
---@param trackerId integer
---@param field string
---@param fallback number
---@param min number
---@param max number
---@param step number
---@return number
local function GetSnapped(self, trackerId, field, fallback, min, max, step)
    return Util.Snap(RequireTracker(self, trackerId)[field] or fallback, min, max, step)
end

---Numeric appearance field: set snaps, no-ops when unchanged, notifies appearance.
---@param self AuraTracker
---@param trackerId integer
---@param field string
---@param value number
---@param min number
---@param max number
---@param step number
---@param badMessage string
local function SetSnapped(self, trackerId, field, value, min, max, step, badMessage)
    assert(type(value) == "number", badMessage)
    local tracker = RequireTracker(self, trackerId)
    local next = Util.Snap(value, min, max, step)
    if tracker[field] == next then
        return
    end
    tracker[field] = next
    NotifyAppearanceChanged(trackerId)
end

---Boolean appearance field.
---@param self AuraTracker
---@param trackerId integer
---@param field string
---@param value boolean
local function SetFlag(self, trackerId, field, value)
    local tracker = RequireTracker(self, trackerId)
    value = value == true
    if tracker[field] == value then
        return
    end
    tracker[field] = value
    NotifyAppearanceChanged(trackerId)
end

---@param self AuraTracker
---@param trackerId integer
---@param field string
---@param color any
---@param badMessage string
local function SetColorField(self, trackerId, field, color, badMessage)
    local next = Color.Normalize(color)
    assert(next ~= nil, badMessage)
    local tracker = RequireTracker(self, trackerId)
    local saved = tracker[field]
    if type(saved) ~= "table" then
        tracker[field] = { r = next.r, g = next.g, b = next.b }
        NotifyAppearanceChanged(trackerId)
        return
    end
    if Color.Equal(saved, next) then
        return
    end
    Color.Copy(saved, next)
    NotifyAppearanceChanged(trackerId)
end

---Fields the live bar paints in one appearance pass. Spell, unit, and activation are not included:
---those retarget an existing slot during combat instead of waiting on this snapshot.
---@param trackerId integer
---@return table
function AuraTracker:CaptureDeferredAppearance(trackerId)
    local fill = self:GetFillColor(trackerId)
    local background = self:GetBackgroundColor(trackerId)
    local line = self:GetLineColor(trackerId)
    local textDisplays = {}
    for _, kind in ipairs({ Schema.TEXT_DURATION, Schema.TEXT_STACKS }) do
        local textColor = self:GetTextDisplayColor(trackerId, kind)
        textDisplays[kind] = {
            enabled = self:IsTextDisplayEnabled(trackerId, kind),
            font = self:GetTextDisplayFont(trackerId, kind),
            fontSize = self:GetTextDisplayFontSize(trackerId, kind),
            color = { r = textColor.r, g = textColor.g, b = textColor.b },
            outline = self:GetTextDisplayOutline(trackerId, kind),
            offsetX = self:GetTextDisplayOffsetX(trackerId, kind),
            offsetY = self:GetTextDisplayOffsetY(trackerId, kind),
        }
    end
    return {
        showBar = self:GetShowBar(trackerId),
        width = self:GetWidth(trackerId),
        height = self:GetHeight(trackerId),
        vertical = self:GetVertical(trackerId),
        fillColor = { r = fill.r, g = fill.g, b = fill.b },
        texture = self:GetTexture(trackerId),
        backgroundColor = { r = background.r, g = background.g, b = background.b },
        backgroundOpacity = self:GetBackgroundOpacity(trackerId),
        reverseFill = self:GetReverseFill(trackerId),
        showBorder = self:GetShowBorder(trackerId),
        lineColor = { r = line.r, g = line.g, b = line.b },
        lineThickness = self:GetLineThickness(trackerId),
        showStackDividers = self:GetShowStackDividers(trackerId),
        progressMode = self:GetProgressMode(trackerId),
        maxStacks = self:GetMaxStacks(trackerId),
        textDisplays = textDisplays,
    }
end

---Keys whose saved values differ from the last successful live paint. Empty when nothing is waiting.
---@param applied table|nil
---@param current table|nil
---@return table<string, boolean>
function AuraTracker.DiffDeferredAppearance(applied, current)
    local pending = {}
    if type(applied) ~= "table" or type(current) ~= "table" then
        return pending
    end
    local function Mark(key, differs)
        if differs then
            pending[key] = true
        end
    end
    Mark("showBar", applied.showBar ~= current.showBar)
    Mark("width", applied.width ~= current.width)
    Mark("height", applied.height ~= current.height)
    Mark("vertical", applied.vertical ~= current.vertical)
    Mark("fillColor", not Color.Equal(applied.fillColor, current.fillColor))
    Mark("texture", applied.texture ~= current.texture)
    Mark("backgroundColor", not Color.Equal(applied.backgroundColor, current.backgroundColor))
    Mark("backgroundOpacity", applied.backgroundOpacity ~= current.backgroundOpacity)
    Mark("reverseFill", applied.reverseFill ~= current.reverseFill)
    Mark("showBorder", applied.showBorder ~= current.showBorder)
    Mark("lineColor", not Color.Equal(applied.lineColor, current.lineColor))
    Mark("lineThickness", applied.lineThickness ~= current.lineThickness)
    Mark("showStackDividers", applied.showStackDividers ~= current.showStackDividers)
    Mark("progressMode", applied.progressMode ~= current.progressMode)
    Mark("maxStacks", applied.maxStacks ~= current.maxStacks)
    for _, kind in ipairs({ Schema.TEXT_DURATION, Schema.TEXT_STACKS }) do
        local previous = applied.textDisplays and applied.textDisplays[kind]
        local saved = current.textDisplays and current.textDisplays[kind]
        local prefix = "text." .. kind .. "."
        if type(previous) ~= "table" or type(saved) ~= "table" then
            Mark(prefix .. "enabled", true)
        else
            Mark(prefix .. "enabled", previous.enabled ~= saved.enabled)
            Mark(prefix .. "font", previous.font ~= saved.font)
            Mark(prefix .. "fontSize", previous.fontSize ~= saved.fontSize)
            Mark(prefix .. "color", not Color.Equal(previous.color, saved.color))
            Mark(prefix .. "outline", previous.outline ~= saved.outline)
            Mark(prefix .. "offsetX", previous.offsetX ~= saved.offsetX)
            Mark(prefix .. "offsetY", previous.offsetY ~= saved.offsetY)
        end
    end
    return pending
end

-- ---------------------------------------------------------------------------
-- Per-tracker spell / appearance / position
-- ---------------------------------------------------------------------------

---Parses comma- or whitespace-separated positive spell IDs (also accepts full-width `，`).
---Drops invalid or non-positive tokens and deduplicates while preserving first-seen order.
---@param text string|nil
---@return integer[]
function AuraTracker.ParseSpellIdsText(text)
    local result = {}
    if type(text) ~= "string" then
        return result
    end
    local normalized = text:gsub("，", ",")
    local seen = {}
    for token in normalized:gmatch("[^%s,]+") do
        if token:match("^%d+$") then
            local id = tonumber(token)
            if id and id > 0 and id == math.floor(id) and not seen[id] then
                seen[id] = true
                result[#result + 1] = id
            end
        end
    end
    return result
end

---Formats a spell ID list as a comma-separated string (`"48518, 48517"`), or `""` when empty.
---@param spellIds integer[]|nil
---@return string
function AuraTracker.FormatSpellIds(spellIds)
    local normalized = NormalizeSpellIds(spellIds)
    if #normalized == 0 then
        return ""
    end
    local parts = {}
    for index, id in ipairs(normalized) do
        parts[index] = tostring(id)
    end
    return table.concat(parts, ", ")
end

---@param trackerId integer
---@return integer[]
function AuraTracker:GetSpellIds(trackerId)
    return NormalizeSpellIds(RequireTracker(self, trackerId).spellIds)
end

---First tracked spell ID for icon lookup, or 0 when empty.
---@param trackerId integer
---@return integer
function AuraTracker:GetPrimarySpellId(trackerId)
    local spellIds = RequireTracker(self, trackerId).spellIds
    if type(spellIds) ~= "table" then
        return 0
    end
    for _, raw in ipairs(spellIds) do
        local id = NormalizePositiveSpellId(raw)
        if id then
            return id
        end
    end
    return 0
end

---Persists a list of positive integer spell IDs (deduplicated, preserving order).
---Tracker reconfiguration is handled by the UI.
---@param trackerId integer
---@param spellIds integer[]
function AuraTracker:SetSpellIds(trackerId, spellIds)
    assert(type(spellIds) == "table", "Bad spell ID list")
    local tracker = RequireTracker(self, trackerId)
    local nextIds = {}
    local seen = {}
    for _, raw in ipairs(spellIds) do
        local id = NormalizePositiveSpellId(raw)
        assert(id ~= nil, "Bad spell ID")
        if not seen[id] then
            seen[id] = true
            nextIds[#nextIds + 1] = id
        end
    end
    local current = NormalizeSpellIds(tracker.spellIds)
    if SameSpellIds(current, nextIds) then
        return
    end
    tracker.spellIds = nextIds
    NotifyTrackerChanged(trackerId)
end

---@param trackerId integer
---@return string
function AuraTracker:GetUnit(trackerId)
    return NormalizeUnit(RequireTracker(self, trackerId).unit)
end

---`player`, `target`, or `focus`. Independent of aura type; unsupported pairs do not display.
---@param trackerId integer
---@param unit string
function AuraTracker:SetUnit(trackerId, unit)
    assert(Schema.UNITS[unit] == true, "Bad aura unit")
    local tracker = RequireTracker(self, trackerId)
    if tracker.unit == unit then
        return
    end
    tracker.unit = unit
    NotifyTrackerChanged(trackerId)
end

---Writes unit and aura type, then notifies once.
---Separate setters would refresh on the intermediate pair (for example target + helpful), which
---is not a supported source and hides the bar before the real pair is stored.
---@param trackerId integer
---@param unit string
---@param auraType string
function AuraTracker:SetSource(trackerId, unit, auraType)
    assert(Schema.UNITS[unit] == true, "Bad aura unit")
    assert(Schema.AURA_TYPES[auraType] == true, "Bad aura type")
    local tracker = RequireTracker(self, trackerId)
    if tracker.unit == unit and tracker.auraType == auraType then
        return
    end
    tracker.unit = unit
    tracker.auraType = auraType
    NotifyTrackerChanged(trackerId)
end

---@param trackerId integer
---@return string
function AuraTracker:GetAuraType(trackerId)
    return NormalizeAuraType(RequireTracker(self, trackerId).auraType)
end

---`HELPFUL` or `HARMFUL`. Independent of unit; unsupported pairs do not display.
---@param trackerId integer
---@param auraType string
function AuraTracker:SetAuraType(trackerId, auraType)
    assert(Schema.AURA_TYPES[auraType] == true, "Bad aura type")
    local tracker = RequireTracker(self, trackerId)
    if tracker.auraType == auraType then
        return
    end
    tracker.auraType = auraType
    NotifyTrackerChanged(trackerId)
end

---@param trackerId integer
---@return string scopeType
---@return integer|string|nil target
function AuraTracker:GetActivationScope(trackerId)
    local tracker = RequireTracker(self, trackerId)
    return tracker.scopeType, Activation.GetActiveTarget(tracker)
end

---@param trackerId integer
---@return string
function AuraTracker:GetScopeType(trackerId)
    return RequireTracker(self, trackerId).scopeType
end

---@param trackerId integer
---@return integer|nil
function AuraTracker:GetScopeSpecID(trackerId)
    return RequireTracker(self, trackerId).scopeSpecID
end

---@param trackerId integer
---@return string|nil
function AuraTracker:GetScopeClassFile(trackerId)
    return RequireTracker(self, trackerId).scopeClassFile
end

---@param trackerId integer
---@return PlayerRole|nil
function AuraTracker:GetScopeRole(trackerId)
    return RequireTracker(self, trackerId).scopeRole
end

---Switches `scopeType` without clearing saved targets for other dimensions.
---Derives a missing target for the newly selected dimension from sibling fields or the live player.
---@param trackerId integer
---@param scopeType string
function AuraTracker:SetScopeType(trackerId, scopeType)
    local normalizedScope = Activation.NormalizeScopeType(scopeType)
    assert(normalizedScope ~= nil, "Bad activation scope")
    local tracker = RequireTracker(self, trackerId)
    local prevScope = tracker.scopeType
    local prevTarget = Activation.GetActiveTarget(tracker)
    Activation.EnsureTargetForScope(tracker, normalizedScope)
    tracker.scopeType = normalizedScope
    local nextTarget = Activation.GetActiveTarget(tracker)
    if prevScope == normalizedScope and prevTarget == nextTarget then
        return
    end
    NotifyTrackerChanged(trackerId)
end

---@param trackerId integer
---@param specId integer
function AuraTracker:SetScopeSpecID(trackerId, specId)
    local normalized = Activation.NormalizeSpecID(specId)
    assert(normalized ~= nil, "Bad specialization ID")
    local tracker = RequireTracker(self, trackerId)
    if tracker.scopeSpecID == normalized then
        return
    end
    tracker.scopeSpecID = normalized
    NotifyTrackerChanged(trackerId)
end

---@param trackerId integer
---@param classFile string
function AuraTracker:SetScopeClassFile(trackerId, classFile)
    local normalized = Activation.NormalizeClassFile(classFile)
    assert(normalized ~= nil, "Bad class file")
    local tracker = RequireTracker(self, trackerId)
    if tracker.scopeClassFile == normalized then
        return
    end
    tracker.scopeClassFile = normalized
    NotifyTrackerChanged(trackerId)
end

---@param trackerId integer
---@param role PlayerRole
function AuraTracker:SetScopeRole(trackerId, role)
    local normalized = Activation.NormalizeRole(role)
    assert(normalized ~= nil, "Bad role")
    local tracker = RequireTracker(self, trackerId)
    if tracker.scopeRole == normalized then
        return
    end
    tracker.scopeRole = normalized
    NotifyTrackerChanged(trackerId)
end

---Stores a concrete scope target for `scopeType` while retaining saved targets for other dimensions.
---@param trackerId integer
---@param scopeType string
---@param target integer|string|nil
function AuraTracker:SetActivationScope(trackerId, scopeType, target)
    local normalizedScope, normalizedTarget = Activation.Require(scopeType, target)
    local tracker = RequireTracker(self, trackerId)
    local prevScope = tracker.scopeType
    local prevTarget = Activation.GetActiveTarget(tracker)
    if prevScope == normalizedScope and prevTarget == normalizedTarget then
        return
    end
    tracker.scopeType = normalizedScope
    if normalizedScope == Activation.SPEC then
        tracker.scopeSpecID = normalizedTarget --[[@as integer]]
    elseif normalizedScope == Activation.CLASS then
        tracker.scopeClassFile = normalizedTarget --[[@as string]]
    elseif normalizedScope == Activation.ROLE then
        tracker.scopeRole = normalizedTarget --[[@as PlayerRole]]
    end
    NotifyTrackerChanged(trackerId)
end

---@param trackerId integer
---@return boolean
function AuraTracker:GetShowBar(trackerId)
    return RequireTracker(self, trackerId).showBar ~= false
end

---@param trackerId integer
---@param show boolean
function AuraTracker:SetShowBar(trackerId, show)
    SetFlag(self, trackerId, "showBar", show)
end

---`duration` (SetDurationBar) or `stacks` (SetApplicationBar). Controls progress fill only.
---@param trackerId integer
---@return string
function AuraTracker:GetProgressMode(trackerId)
    return NormalizeProgressMode(RequireTracker(self, trackerId).progressMode)
end

---@param trackerId integer
---@return boolean
function AuraTracker:IsStacksMode(trackerId)
    return self:GetProgressMode(trackerId) == Schema.PROGRESS_MODE_STACKS
end

---Switches native progress-bar binding; appearance-only notify so combat can defer safely.
---@param trackerId integer
---@param mode string
function AuraTracker:SetProgressMode(trackerId, mode)
    assert(mode == Schema.PROGRESS_MODE_DURATION or mode == Schema.PROGRESS_MODE_STACKS, "Bad progress mode")
    local tracker = RequireTracker(self, trackerId)
    local next = NormalizeProgressMode(mode)
    if tracker.progressMode == next then
        return
    end
    tracker.progressMode = next
    NotifyAppearanceChanged(trackerId)
end

---@param trackerId integer
---@return integer
function AuraTracker:GetMaxStacks(trackerId)
    return GetSnapped(
        self,
        trackerId,
        "maxStacks",
        Schema.DEFAULT_MAX_STACKS,
        Schema.MAX_STACKS_MIN,
        Schema.MAX_STACKS_MAX,
        Schema.MAX_STACKS_STEP
    )
end

---Upper scale for stacks-mode SetApplicationBar (`maxApplications`).
---@param trackerId integer
---@param maxStacks integer
function AuraTracker:SetMaxStacks(trackerId, maxStacks)
    SetSnapped(
        self,
        trackerId,
        "maxStacks",
        maxStacks,
        Schema.MAX_STACKS_MIN,
        Schema.MAX_STACKS_MAX,
        Schema.MAX_STACKS_STEP,
        "Bad max stacks"
    )
end

---@param trackerId integer
---@return number
function AuraTracker:GetWidth(trackerId)
    return GetSnapped(
        self,
        trackerId,
        "width",
        Schema.DEFAULT_BAR_WIDTH,
        Schema.WIDTH_MIN,
        Schema.WIDTH_MAX,
        Schema.WIDTH_STEP
    )
end

---@param trackerId integer
---@param width number
function AuraTracker:SetWidth(trackerId, width)
    SetSnapped(self, trackerId, "width", width, Schema.WIDTH_MIN, Schema.WIDTH_MAX, Schema.WIDTH_STEP, "Bad width")
end

---@param trackerId integer
---@return number
function AuraTracker:GetHeight(trackerId)
    return GetSnapped(
        self,
        trackerId,
        "height",
        Schema.DEFAULT_BAR_HEIGHT,
        Schema.HEIGHT_MIN,
        Schema.HEIGHT_MAX,
        Schema.HEIGHT_STEP
    )
end

---@param trackerId integer
---@param height number
function AuraTracker:SetHeight(trackerId, height)
    SetSnapped(
        self,
        trackerId,
        "height",
        height,
        Schema.HEIGHT_MIN,
        Schema.HEIGHT_MAX,
        Schema.HEIGHT_STEP,
        "Bad height"
    )
end

---@param trackerId integer
---@return AuraTrackerColor
function AuraTracker:GetFillColor(trackerId)
    return Color.Normalize(RequireTracker(self, trackerId).fillColor)
        or {
            r = Schema.DEFAULT_FILL.r,
            g = Schema.DEFAULT_FILL.g,
            b = Schema.DEFAULT_FILL.b,
        }
end

---@param trackerId integer
---@param color AuraTrackerColor
function AuraTracker:SetFillColor(trackerId, color)
    SetColorField(self, trackerId, "fillColor", color, "Bad fill color")
end

---Stable texture id (built-in or LSM statusbar handle). Falls back when the saved id is unavailable.
---@param trackerId integer
---@return string
function AuraTracker:GetTexture(trackerId)
    local textureId = RequireTracker(self, trackerId).texture
    return Media.IsKnownTexture(textureId) and textureId or Schema.DEFAULT_TEXTURE
end

---File path for the selected fill texture; independent of fill color tinting.
---@param trackerId integer
---@return string
function AuraTracker:GetTexturePath(trackerId)
    return Media.ResolveTexturePath(self:GetTexture(trackerId))
end

---@param trackerId integer
---@param textureId string
function AuraTracker:SetTexture(trackerId, textureId)
    assert(Media.IsKnownTexture(textureId), "Unknown texture: " .. tostring(textureId))
    local tracker = RequireTracker(self, trackerId)
    if tracker.texture == textureId then
        return
    end
    tracker.texture = textureId
    NotifyAppearanceChanged(trackerId)
end

---@param trackerId integer
---@return AuraTrackerColor
function AuraTracker:GetBackgroundColor(trackerId)
    return Color.Normalize(RequireTracker(self, trackerId).backgroundColor)
        or {
            r = Schema.DEFAULT_BACKGROUND.r,
            g = Schema.DEFAULT_BACKGROUND.g,
            b = Schema.DEFAULT_BACKGROUND.b,
        }
end

---@param trackerId integer
---@param color AuraTrackerColor
function AuraTracker:SetBackgroundColor(trackerId, color)
    SetColorField(self, trackerId, "backgroundColor", color, "Bad background color")
end

---@param trackerId integer
---@return number
function AuraTracker:GetBackgroundOpacity(trackerId)
    return GetSnapped(
        self,
        trackerId,
        "backgroundOpacity",
        1,
        Schema.OPACITY_MIN,
        Schema.OPACITY_MAX,
        Schema.OPACITY_STEP
    )
end

---@param trackerId integer
---@param opacity number
function AuraTracker:SetBackgroundOpacity(trackerId, opacity)
    SetSnapped(
        self,
        trackerId,
        "backgroundOpacity",
        opacity,
        Schema.OPACITY_MIN,
        Schema.OPACITY_MAX,
        Schema.OPACITY_STEP,
        "Bad background opacity"
    )
end

---@param trackerId integer
---@return boolean
function AuraTracker:GetReverseFill(trackerId)
    return RequireTracker(self, trackerId).reverseFill == true
end

---@param trackerId integer
---@param reverse boolean
function AuraTracker:SetReverseFill(trackerId, reverse)
    SetFlag(self, trackerId, "reverseFill", reverse)
end

---@param trackerId integer
---@return boolean
function AuraTracker:GetVertical(trackerId)
    return RequireTracker(self, trackerId).vertical == true
end

---@param trackerId integer
---@param vertical boolean
function AuraTracker:SetVertical(trackerId, vertical)
    SetFlag(self, trackerId, "vertical", vertical)
end

---@param trackerId integer
---@return boolean
function AuraTracker:GetShowBorder(trackerId)
    return RequireTracker(self, trackerId).showBorder == true
end

---@param trackerId integer
---@param show boolean
function AuraTracker:SetShowBorder(trackerId, show)
    SetFlag(self, trackerId, "showBorder", show)
end

---Shared border / stack-divider color.
---@param trackerId integer
---@return AuraTrackerColor
function AuraTracker:GetLineColor(trackerId)
    return Color.Normalize(RequireTracker(self, trackerId).lineColor)
        or {
            r = Schema.DEFAULT_LINE.r,
            g = Schema.DEFAULT_LINE.g,
            b = Schema.DEFAULT_LINE.b,
        }
end

---@param trackerId integer
---@param color AuraTrackerColor
function AuraTracker:SetLineColor(trackerId, color)
    SetColorField(self, trackerId, "lineColor", color, "Bad line color")
end

---Shared border / stack-divider thickness in pixels.
---@param trackerId integer
---@return number
function AuraTracker:GetLineThickness(trackerId)
    return GetSnapped(
        self,
        trackerId,
        "lineThickness",
        Schema.DEFAULT_LINE_THICKNESS,
        Schema.LINE_THICKNESS_MIN,
        Schema.LINE_THICKNESS_MAX,
        Schema.LINE_THICKNESS_STEP
    )
end

---@param trackerId integer
---@param thickness number
function AuraTracker:SetLineThickness(trackerId, thickness)
    SetSnapped(
        self,
        trackerId,
        "lineThickness",
        thickness,
        Schema.LINE_THICKNESS_MIN,
        Schema.LINE_THICKNESS_MAX,
        Schema.LINE_THICKNESS_STEP,
        "Bad line thickness"
    )
end

---@param trackerId integer
---@return boolean
function AuraTracker:GetShowStackDividers(trackerId)
    return RequireTracker(self, trackerId).showStackDividers == true
end

---@param trackerId integer
---@param show boolean
function AuraTracker:SetShowStackDividers(trackerId, show)
    SetFlag(self, trackerId, "showStackDividers", show)
end

---@param trackerId integer
---@param kind string
---@return boolean
function AuraTracker:IsTextDisplayEnabled(trackerId, kind)
    return RequireTextDisplay(RequireTracker(self, trackerId), kind).enabled == true
end

---@param trackerId integer
---@param kind string
---@param enabled boolean
function AuraTracker:SetTextDisplayEnabled(trackerId, kind, enabled)
    local display = RequireTextDisplay(RequireTracker(self, trackerId), kind)
    enabled = enabled == true
    if display.enabled == enabled then
        return
    end
    display.enabled = enabled
    NotifyAppearanceChanged(trackerId)
end

---Stable font id (`default` or an LSM font handle). Falls back when the saved id is unavailable.
---@param trackerId integer
---@param kind string
---@return string
function AuraTracker:GetTextDisplayFont(trackerId, kind)
    local fontId = RequireTextDisplay(RequireTracker(self, trackerId), kind).font
    return SharedMedia.IsKnownFont(fontId) and fontId or Schema.TEXT_FONT_DEFAULT
end

---File path for the selected text font, or nil to use the game's locale font in UI code.
---@param trackerId integer
---@param kind string
---@return string|nil
function AuraTracker:GetTextDisplayFontPath(trackerId, kind)
    return SharedMedia.ResolveFontPath(self:GetTextDisplayFont(trackerId, kind))
end

---@param trackerId integer
---@param kind string
---@param fontId string
function AuraTracker:SetTextDisplayFont(trackerId, kind, fontId)
    assert(SharedMedia.IsKnownFont(fontId), "Unknown font: " .. tostring(fontId))
    local display = RequireTextDisplay(RequireTracker(self, trackerId), kind)
    if display.font == fontId then
        return
    end
    display.font = fontId
    NotifyAppearanceChanged(trackerId)
end

---@param trackerId integer
---@param kind string
---@return number
function AuraTracker:GetTextDisplayFontSize(trackerId, kind)
    local display = RequireTextDisplay(RequireTracker(self, trackerId), kind)
    return Util.Snap(
        display.fontSize or Schema.DEFAULT_FONT_SIZE,
        Schema.FONT_SIZE_MIN,
        Schema.FONT_SIZE_MAX,
        Schema.FONT_SIZE_STEP
    )
end

---@param trackerId integer
---@param kind string
---@param size number
function AuraTracker:SetTextDisplayFontSize(trackerId, kind, size)
    assert(type(size) == "number", "Bad font size")
    local display = RequireTextDisplay(RequireTracker(self, trackerId), kind)
    local next = Util.Snap(size, Schema.FONT_SIZE_MIN, Schema.FONT_SIZE_MAX, Schema.FONT_SIZE_STEP)
    if display.fontSize == next then
        return
    end
    display.fontSize = next
    NotifyAppearanceChanged(trackerId)
end

---@param trackerId integer
---@param kind string
---@return AuraTrackerColor
function AuraTracker:GetTextDisplayColor(trackerId, kind)
    local display = RequireTextDisplay(RequireTracker(self, trackerId), kind)
    return Color.Normalize(display.color)
        or {
            r = Schema.DEFAULT_TEXT_COLOR.r,
            g = Schema.DEFAULT_TEXT_COLOR.g,
            b = Schema.DEFAULT_TEXT_COLOR.b,
        }
end

---@param trackerId integer
---@param kind string
---@param color AuraTrackerColor
function AuraTracker:SetTextDisplayColor(trackerId, kind, color)
    local next = Color.Normalize(color)
    assert(next ~= nil, "Bad text color")
    local display = RequireTextDisplay(RequireTracker(self, trackerId), kind)
    local saved = display.color
    if type(saved) ~= "table" then
        display.color = { r = next.r, g = next.g, b = next.b }
        NotifyAppearanceChanged(trackerId)
        return
    end
    if Color.Equal(saved, next) then
        return
    end
    Color.Copy(saved, next)
    NotifyAppearanceChanged(trackerId)
end

---@param trackerId integer
---@param kind string
---@return string
function AuraTracker:GetTextDisplayOutline(trackerId, kind)
    local display = RequireTextDisplay(RequireTracker(self, trackerId), kind)
    return NormalizeTextOutline(display.outline)
end

---@param trackerId integer
---@param kind string
---@param outline string
function AuraTracker:SetTextDisplayOutline(trackerId, kind, outline)
    assert(Schema.TEXT_OUTLINES[outline] == true, "Bad text outline")
    local display = RequireTextDisplay(RequireTracker(self, trackerId), kind)
    if display.outline == outline then
        return
    end
    display.outline = outline
    NotifyAppearanceChanged(trackerId)
end

---@param trackerId integer
---@param kind string
---@param field "offsetX"|"offsetY"
---@param fallback number
---@return number
local function GetTextOffset(self, trackerId, kind, field, fallback)
    local display = RequireTextDisplay(RequireTracker(self, trackerId), kind)
    return Util.Snap(
        display[field] or fallback,
        Schema.TEXT_OFFSET_MIN,
        Schema.TEXT_OFFSET_MAX,
        Schema.TEXT_OFFSET_STEP
    )
end

---@param trackerId integer
---@param kind string
---@param field "offsetX"|"offsetY"
---@param value number
local function SetTextOffset(self, trackerId, kind, field, value)
    assert(type(value) == "number", "Bad text offset")
    local display = RequireTextDisplay(RequireTracker(self, trackerId), kind)
    local next = Util.Snap(value, Schema.TEXT_OFFSET_MIN, Schema.TEXT_OFFSET_MAX, Schema.TEXT_OFFSET_STEP)
    if display[field] == next then
        return
    end
    display[field] = next
    NotifyAppearanceChanged(trackerId)
end

---Horizontal offset from the bar center. Positive moves right.
---@param trackerId integer
---@param kind string
---@return number
function AuraTracker:GetTextDisplayOffsetX(trackerId, kind)
    local defaults = Schema.NewTracker().textDisplays[RequireTextKind(kind)]
    return GetTextOffset(self, trackerId, kind, "offsetX", defaults.offsetX)
end

---@param trackerId integer
---@param kind string
---@param offset number
function AuraTracker:SetTextDisplayOffsetX(trackerId, kind, offset)
    SetTextOffset(self, trackerId, kind, "offsetX", offset)
end

---Vertical offset from the bar center. Positive moves up.
---@param trackerId integer
---@param kind string
---@return number
function AuraTracker:GetTextDisplayOffsetY(trackerId, kind)
    local defaults = Schema.NewTracker().textDisplays[RequireTextKind(kind)]
    return GetTextOffset(self, trackerId, kind, "offsetY", defaults.offsetY)
end

---@param trackerId integer
---@param kind string
---@param offset number
function AuraTracker:SetTextDisplayOffsetY(trackerId, kind, offset)
    SetTextOffset(self, trackerId, kind, "offsetY", offset)
end

---@param trackerId integer
---@return AuraTrackerPosition
function AuraTracker:GetPosition(trackerId)
    return RequireTracker(self, trackerId).position
end

---@param trackerId integer
---@param position AuraTrackerPosition
function AuraTracker:SetPosition(trackerId, position)
    assert(Position.IsValid(position), "Bad bar position")
    local saved = RequireTracker(self, trackerId).position
    saved.point, saved.relativePoint = position.point, position.relativePoint
    saved.x, saved.y = position.x, position.y
end

---Applies a partial settings table to one tracker (enable, spell, appearance, position).
---@param trackerId integer
---@param settings table
function AuraTracker:UpdateTracker(trackerId, settings)
    assert(type(settings) == "table", "Bad tracker settings")
    RequireTracker(self, trackerId)

    if settings.enabled ~= nil then
        self:SetTrackerEnabled(trackerId, settings.enabled)
    end
    if settings.spellIds ~= nil then
        self:SetSpellIds(trackerId, settings.spellIds)
    end
    if settings.unit ~= nil or settings.auraType ~= nil then
        local tracker = RequireTracker(self, trackerId)
        local unit = settings.unit ~= nil and settings.unit or tracker.unit
        local auraType = settings.auraType ~= nil and settings.auraType or tracker.auraType
        self:SetSource(trackerId, unit, auraType)
    end
    if settings.scopeSpecID ~= nil then
        self:SetScopeSpecID(trackerId, settings.scopeSpecID)
    end
    if settings.scopeClassFile ~= nil then
        self:SetScopeClassFile(trackerId, settings.scopeClassFile)
    end
    if settings.scopeRole ~= nil then
        self:SetScopeRole(trackerId, settings.scopeRole)
    end
    if settings.scopeType ~= nil then
        self:SetScopeType(trackerId, settings.scopeType)
    end
    if settings.activationScope ~= nil or settings.activationTarget ~= nil then
        local tracker = RequireTracker(self, trackerId)
        local scope = settings.activationScope
        if scope == "specialization" then
            scope = Activation.SPEC
        elseif scope == nil then
            scope = tracker.scopeType
        end
        local target = settings.activationTarget
        if target == nil and settings.activationScope == nil then
            target = Activation.GetActiveTarget(tracker)
        end
        self:SetActivationScope(trackerId, scope, target)
    end
    if settings.showBar ~= nil then
        self:SetShowBar(trackerId, settings.showBar)
    end
    if settings.progressMode ~= nil then
        self:SetProgressMode(trackerId, settings.progressMode)
    end
    if settings.maxStacks ~= nil then
        self:SetMaxStacks(trackerId, settings.maxStacks)
    end
    if settings.width ~= nil then
        self:SetWidth(trackerId, settings.width)
    end
    if settings.height ~= nil then
        self:SetHeight(trackerId, settings.height)
    end
    if settings.fillColor ~= nil then
        self:SetFillColor(trackerId, settings.fillColor)
    end
    if settings.backgroundColor ~= nil then
        self:SetBackgroundColor(trackerId, settings.backgroundColor)
    end
    if settings.texture ~= nil then
        self:SetTexture(trackerId, settings.texture)
    end
    if settings.backgroundOpacity ~= nil then
        self:SetBackgroundOpacity(trackerId, settings.backgroundOpacity)
    end
    if settings.reverseFill ~= nil then
        self:SetReverseFill(trackerId, settings.reverseFill)
    end
    if settings.vertical ~= nil then
        self:SetVertical(trackerId, settings.vertical)
    end
    if settings.showBorder ~= nil then
        self:SetShowBorder(trackerId, settings.showBorder)
    end
    if settings.lineColor ~= nil then
        self:SetLineColor(trackerId, settings.lineColor)
    end
    if settings.lineThickness ~= nil then
        self:SetLineThickness(trackerId, settings.lineThickness)
    end
    if settings.showStackDividers ~= nil then
        self:SetShowStackDividers(trackerId, settings.showStackDividers)
    end
    if type(settings.textDisplays) == "table" then
        for kind, displaySettings in pairs(settings.textDisplays) do
            if Schema.TEXT_KINDS[kind] and type(displaySettings) == "table" then
                if displaySettings.enabled ~= nil then
                    self:SetTextDisplayEnabled(trackerId, kind, displaySettings.enabled)
                end
                if displaySettings.font ~= nil then
                    self:SetTextDisplayFont(trackerId, kind, displaySettings.font)
                end
                if displaySettings.fontSize ~= nil then
                    self:SetTextDisplayFontSize(trackerId, kind, displaySettings.fontSize)
                end
                if displaySettings.color ~= nil then
                    self:SetTextDisplayColor(trackerId, kind, displaySettings.color)
                end
                if displaySettings.outline ~= nil then
                    self:SetTextDisplayOutline(trackerId, kind, displaySettings.outline)
                end
                if displaySettings.offsetX ~= nil then
                    self:SetTextDisplayOffsetX(trackerId, kind, displaySettings.offsetX)
                end
                if displaySettings.offsetY ~= nil then
                    self:SetTextDisplayOffsetY(trackerId, kind, displaySettings.offsetY)
                end
            end
        end
    end
    if settings.position ~= nil then
        self:SetPosition(trackerId, settings.position)
    end
end
