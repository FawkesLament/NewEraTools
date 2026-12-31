-- Tactical Note module: multi-note Raid/Personal persistence, deterministic matching, and room/encounter preloading.
local _, ns = ...
local L = ns.L
local EncounterCatalog = ns.EncounterCatalog
local SharedMedia = ns.SharedMedia
local Util = ns.Util
local Encounter = ns.Api.Encounter
local Group = ns.Api.Group
local Instance = ns.Api.Instance
local Player = ns.Api.Player
local Unit = ns.Api.Unit

local DEFAULT_LEAD_TIME = 5
local LEAD_TIME_MIN = 0
local LEAD_TIME_MAX = 30
local DEFAULT_ENCOUNTER_ID = 0
local DEFAULT_PREVIEW_MAX_LINES = 5
local PREVIEW_MAX_LINES_MIN = 1
local PREVIEW_MAX_LINES_MAX = 7
local PREVIEW_ROW_WIDTH_DEFAULT = 250
local PREVIEW_ROW_WIDTH_MIN = 180
local PREVIEW_ROW_WIDTH_MAX = 500
local PREVIEW_ROW_WIDTH_STEP = 5
local PREVIEW_ROW_HEIGHT_DEFAULT = 23
local PREVIEW_ROW_HEIGHT_MIN = 16
local PREVIEW_ROW_HEIGHT_MAX = 36
local PREVIEW_ROW_HEIGHT_STEP = 1
local PREVIEW_FONT_SIZE_DEFAULT = 12
local PREVIEW_FONT_SIZE_MIN = 10
local PREVIEW_FONT_SIZE_MAX = 22
local PREVIEW_FONT_SIZE_STEP = 1
local PREVIEW_FONT_DEFAULT = SharedMedia.FONT_DEFAULT
local PREVIEW_FONT_OUTLINE_DEFAULT = false
local PREVIEW_BG_OPACITY_DEFAULT = 0.82
local PREVIEW_BG_OPACITY_MIN = 0
local PREVIEW_BG_OPACITY_MAX = 1
local PREVIEW_BG_OPACITY_STEP = 0.01
local DEFAULT_PREVIEW_GRACE_SECONDS = 1.5
local DEFAULT_PREVIEW_POSITION = {
    point = "CENTER",
    relativePoint = "CENTER",
    x = 360,
    y = 80,
}
local DEBOUNCE_SECONDS = 0.3

local KIND_RAID = "raid"
local KIND_PERSONAL = "personal"

local DIFF_ANY = 0
local DIFF_NORMAL = Instance.DIFFICULTY_NORMAL_RAID or 14
local DIFF_HEROIC = Instance.DIFFICULTY_HEROIC_RAID or 15
local DIFF_MYTHIC = Instance.DIFFICULTY_MYTHIC_RAID or 16

local VALID_DIFFICULTIES = {
    [DIFF_ANY] = true,
    [DIFF_NORMAL] = true,
    [DIFF_HEROIC] = true,
    [DIFF_MYTHIC] = true,
}

local SCOPE_ALWAYS = "always"
local SCOPE_ROLE = "role"
local SCOPE_CLASS = "class"
local SCOPE_SPEC = "spec"

local VALID_SCOPES = {
    [SCOPE_ALWAYS] = true,
    [SCOPE_ROLE] = true,
    [SCOPE_CLASS] = true,
    [SCOPE_SPEC] = true,
}

local VALID_ROLES = {
    TANK = true,
    HEALER = true,
    DAMAGER = true,
}

---@class TacticalNoteEntry
---@field id string
---@field encounterID integer
---@field kind "raid"|"personal"
---@field name string
---@field enabled boolean
---@field difficulty integer  0 = any, 14 = Normal, 15 = Heroic, 16 = Mythic, 17 = LFR.
---@field scopeType "always"|"role"|"class"|"spec"
---@field scopeRole PlayerRole|nil
---@field scopeClassFile string|nil
---@field scopeSpecID integer|nil
---@field text string
---@field synced boolean|nil

---@class TacticalNoteResolved
---@field raid TacticalNoteEntry|nil
---@field personal TacticalNoteEntry[]
---@field activeById table<string, boolean>

---@class TacticalNoteActiveContext
---@field encounterID integer|nil
---@field difficultyID integer
---@field locked boolean
---@field raid TacticalNoteEntry|nil
---@field personal TacticalNoteEntry[]
---@field activeById table<string, boolean>

---@class TacticalNote: Module
---@field RenderStatusBar fun(summaryText: string, isError: boolean|nil)|nil  Bound by TacticalNoteUI.
local TacticalNote = ns.Modules.New("TacticalNote", {
    defaults = {
        -- Master module toggle.
        enabled = true,
        -- Mode 1: large callout alert toggle.
        enableCallout = true,
        -- Mode 2: scrolling preview window toggle.
        enablePreview = false,
        -- Global default lead time in seconds.
        defaultLeadTime = DEFAULT_LEAD_TIME,
        -- Reserved for Phase 3 raid-sync overwrite protection.
        lockLocalNote = false,
        -- Scrolling preview window layout, appearance, and filter settings.
        preview = {
            maxLines = DEFAULT_PREVIEW_MAX_LINES,
            onlyMine = false,
            alwaysShowInRaid = false,
            rowWidth = PREVIEW_ROW_WIDTH_DEFAULT,
            rowHeight = PREVIEW_ROW_HEIGHT_DEFAULT,
            fontSize = PREVIEW_FONT_SIZE_DEFAULT,
            font = PREVIEW_FONT_DEFAULT,
            fontOutline = PREVIEW_FONT_OUTLINE_DEFAULT,
            bgOpacity = PREVIEW_BG_OPACITY_DEFAULT,
            position = {
                point = DEFAULT_PREVIEW_POSITION.point,
                relativePoint = DEFAULT_PREVIEW_POSITION.relativePoint,
                x = DEFAULT_PREVIEW_POSITION.x,
                y = DEFAULT_PREVIEW_POSITION.y,
            },
        },
        -- Per-encounter note arrays: [encounterID] = TacticalNoteEntry[].
        notes = {},
        -- Monotonic sequence for generating unique note IDs.
        nextNoteSeq = 1,
        -- Remembers the last edited encounter, tab, and note across reloads.
        lastSelectedEncounterID = DEFAULT_ENCOUNTER_ID,
        lastSelectedKind = KIND_RAID,
        lastSelectedNoteID = nil,
    },
})

TacticalNote.DEFAULT_LEAD_TIME = DEFAULT_LEAD_TIME
TacticalNote.LEAD_TIME_MIN = LEAD_TIME_MIN
TacticalNote.LEAD_TIME_MAX = LEAD_TIME_MAX
TacticalNote.DEFAULT_ENCOUNTER_ID = DEFAULT_ENCOUNTER_ID
TacticalNote.DEFAULT_PREVIEW_MAX_LINES = DEFAULT_PREVIEW_MAX_LINES
TacticalNote.PREVIEW_MAX_LINES_MIN = PREVIEW_MAX_LINES_MIN
TacticalNote.PREVIEW_MAX_LINES_MAX = PREVIEW_MAX_LINES_MAX
TacticalNote.PREVIEW_ROW_WIDTH_DEFAULT = PREVIEW_ROW_WIDTH_DEFAULT
TacticalNote.PREVIEW_ROW_WIDTH_MIN = PREVIEW_ROW_WIDTH_MIN
TacticalNote.PREVIEW_ROW_WIDTH_MAX = PREVIEW_ROW_WIDTH_MAX
TacticalNote.PREVIEW_ROW_WIDTH_STEP = PREVIEW_ROW_WIDTH_STEP
TacticalNote.PREVIEW_ROW_HEIGHT_DEFAULT = PREVIEW_ROW_HEIGHT_DEFAULT
TacticalNote.PREVIEW_ROW_HEIGHT_MIN = PREVIEW_ROW_HEIGHT_MIN
TacticalNote.PREVIEW_ROW_HEIGHT_MAX = PREVIEW_ROW_HEIGHT_MAX
TacticalNote.PREVIEW_ROW_HEIGHT_STEP = PREVIEW_ROW_HEIGHT_STEP
TacticalNote.PREVIEW_FONT_SIZE_DEFAULT = PREVIEW_FONT_SIZE_DEFAULT
TacticalNote.PREVIEW_FONT_SIZE_MIN = PREVIEW_FONT_SIZE_MIN
TacticalNote.PREVIEW_FONT_SIZE_MAX = PREVIEW_FONT_SIZE_MAX
TacticalNote.PREVIEW_FONT_SIZE_STEP = PREVIEW_FONT_SIZE_STEP
TacticalNote.PREVIEW_FONT_DEFAULT = PREVIEW_FONT_DEFAULT
TacticalNote.PREVIEW_FONT_OUTLINE_DEFAULT = PREVIEW_FONT_OUTLINE_DEFAULT
TacticalNote.PREVIEW_BG_OPACITY_DEFAULT = PREVIEW_BG_OPACITY_DEFAULT
TacticalNote.PREVIEW_BG_OPACITY_MIN = PREVIEW_BG_OPACITY_MIN
TacticalNote.PREVIEW_BG_OPACITY_MAX = PREVIEW_BG_OPACITY_MAX
TacticalNote.PREVIEW_BG_OPACITY_STEP = PREVIEW_BG_OPACITY_STEP
TacticalNote.DEFAULT_PREVIEW_GRACE_SECONDS = DEFAULT_PREVIEW_GRACE_SECONDS
TacticalNote.DEBOUNCE_SECONDS = DEBOUNCE_SECONDS

TacticalNote.KIND_RAID = KIND_RAID
TacticalNote.KIND_PERSONAL = KIND_PERSONAL
TacticalNote.DIFF_ANY = DIFF_ANY
TacticalNote.DIFF_NORMAL = DIFF_NORMAL
TacticalNote.DIFF_HEROIC = DIFF_HEROIC
TacticalNote.DIFF_MYTHIC = DIFF_MYTHIC
TacticalNote.SCOPE_ALWAYS = SCOPE_ALWAYS
TacticalNote.SCOPE_ROLE = SCOPE_ROLE
TacticalNote.SCOPE_CLASS = SCOPE_CLASS
TacticalNote.SCOPE_SPEC = SCOPE_SPEC

---@type fun(encounterID: integer, rawText: string, noteID: string|nil)|nil
local noteSavedHandler = nil
---@type fun(entry: TacticalNoteEntry): boolean, string|nil
local syncHandler = nil
---@type { byExact: table<string, string>, byShort: table<string, string>, hasRoster: boolean }|nil
local rosterColorCache = nil

local contextTrackingEnabled = false
---@type TacticalNoteActiveContext
local activeContext = {
    encounterID = nil,
    difficultyID = DIFF_ANY,
    locked = false,
    raid = nil,
    personal = {},
    activeById = {},
}
---@type { callback: fun(ctx: TacticalNoteActiveContext), active: boolean }[]
local contextListeners = {}
---@type { callback: fun(), active: boolean }[]
local settingsListeners = {}
---@type { callback: fun(entry: TacticalNoteEntry, sender: string|nil), active: boolean }[]
local syncedNoteListeners = {}

local function NotifySyncedNoteApplied(entry, sender)
    local snapshot = {}
    for index = 1, #syncedNoteListeners do
        snapshot[index] = syncedNoteListeners[index]
    end
    for index = 1, #snapshot do
        local listener = snapshot[index]
        if listener.active then
            listener.callback(entry, sender)
        end
    end
end

local function NotifySettingsChanged()
    local snapshot = {}
    for index = 1, #settingsListeners do
        snapshot[index] = settingsListeners[index]
    end
    for index = 1, #snapshot do
        local listener = snapshot[index]
        if listener.active then
            listener.callback()
        end
    end
end

---@param color { r: number, g: number, b: number }
---@return string
local function FormatRgbHex(color)
    return string.format(
        "%02x%02x%02x",
        math.floor(math.min(math.max(color.r, 0), 1) * 255 + 0.5),
        math.floor(math.min(math.max(color.g, 0), 1) * 255 + 0.5),
        math.floor(math.min(math.max(color.b, 0), 1) * 255 + 0.5)
    )
end

---@param byExact table<string, string>
---@param byShort table<string, string>
---@param name string|nil
---@param fullName string|nil
---@param classFile string|nil
local function AddMemberColorToCache(byExact, byShort, name, fullName, classFile)
    local color = Unit.GetClassColor(classFile)
    if not color then
        return
    end
    local hex = FormatRgbHex(color)
    if type(fullName) == "string" and fullName ~= "" then
        local lowerFull = fullName:lower()
        byExact[lowerFull] = hex
        local shortFromFull = lowerFull:match("^([^%-]+)")
        if shortFromFull and byShort[shortFromFull] == nil then
            byShort[shortFromFull] = hex
        end
    end
    if type(name) == "string" and name ~= "" then
        local lowerName = name:lower()
        byExact[lowerName] = hex
        local shortName = lowerName:match("^([^%-]+)")
        if shortName and byShort[shortName] == nil then
            byShort[shortName] = hex
        end
    end
end

---@return { byExact: table<string, string>, byShort: table<string, string>, hasRoster: boolean }
local function EnsureRosterColorCache()
    if rosterColorCache then
        return rosterColorCache
    end
    local byExact = {}
    local byShort = {}
    local groupMembers = Group.GetGroupMembers()
    local hasRoster = #groupMembers > 0
    if hasRoster then
        for _, member in ipairs(groupMembers) do
            AddMemberColorToCache(byExact, byShort, member.name, member.fullName, member.classFile)
        end
    else
        local fullName = Player.GetFullName()
        if type(fullName) == "string" and fullName ~= "" then
            local shortName = fullName:match("^([^%-]+)") or fullName
            AddMemberColorToCache(byExact, byShort, shortName, fullName, Player.GetClassFile())
        end
    end
    rosterColorCache = {
        byExact = byExact,
        byShort = byShort,
        hasRoster = hasRoster,
    }
    return rosterColorCache
end

---Clears the cached raid/party player class-color lookup table.
function TacticalNote.InvalidateRosterColorCache()
    rosterColorCache = nil
end

---Resolves a `@player` name against the current raid/party roster (or the player themselves when solo)
---to a 6-char WoW native class color hex. Returns nil when no matching player is found.
---@param playerName string
---@return string|nil
function TacticalNote.ResolveRosterPlayerColor(playerName)
    if type(playerName) ~= "string" or playerName == "" then
        return nil
    end
    local cache = EnsureRosterColorCache()
    local key = playerName:lower()
    return cache.byExact[key] or cache.byShort[key]
end

---Returns true when the player is currently in a party or raid with at least one cached roster member.
---@return boolean
function TacticalNote.HasRoster()
    local cache = EnsureRosterColorCache()
    return cache.hasRoster == true
end

---Returns true when `playerName` matches a member of the current party/raid roster.
---@param playerName string
---@return boolean
function TacticalNote.IsRosterPlayerPresent(playerName)
    if not TacticalNote.HasRoster() then
        return false
    end
    return TacticalNote.ResolveRosterPlayerColor(playerName) ~= nil
end

---@param value any
---@return boolean
local function IsValidLeadTime(value)
    return type(value) == "number"
        and value == value
        and value ~= math.huge
        and value ~= -math.huge
        and value > LEAD_TIME_MIN
        and value <= LEAD_TIME_MAX
end

---@param kind any
---@return "raid"|"personal"
local function NormalizeKind(kind)
    if kind == KIND_PERSONAL then
        return KIND_PERSONAL
    end
    return KIND_RAID
end

---@param difficulty any
---@return integer
local function NormalizeDifficulty(difficulty)
    if type(difficulty) == "number" and VALID_DIFFICULTIES[difficulty] then
        return difficulty
    end
    return DIFF_ANY
end

---@param scopeType any
---@return "always"|"role"|"class"|"spec"
local function NormalizeScopeType(scopeType)
    if type(scopeType) == "string" and VALID_SCOPES[scopeType] then
        return scopeType
    end
    return SCOPE_ALWAYS
end

---@param role any
---@return PlayerRole|nil
local function NormalizeRole(role)
    if type(role) == "string" and VALID_ROLES[role] then
        return role
    end
    return nil
end

---@param classFile any
---@return string|nil
local function NormalizeClassFile(classFile)
    if type(classFile) == "string" and classFile ~= "" then
        return classFile
    end
    return nil
end

---@param specID any
---@return integer|nil
local function NormalizeSpecID(specID)
    if type(specID) ~= "number" then
        return nil
    end
    local id = math.floor(specID)
    if id < 1 or id ~= specID then
        return nil
    end
    return id
end

---Counts lines in a raw note string; empty text has 0 lines.
---@param text any
---@return integer
function TacticalNote.CountLines(text)
    if type(text) ~= "string" or text == "" then
        return 0
    end
    local lines = 1
    for _ in string.gmatch(text, "\n") do
        lines = lines + 1
    end
    return lines
end

---@param difficulty integer
---@return string
function TacticalNote.GetDifficultyLabel(difficulty)
    if difficulty == DIFF_MYTHIC then
        return L.DIFFICULTY_MYTHIC
    elseif difficulty == DIFF_HEROIC then
        return L.DIFFICULTY_HEROIC
    elseif difficulty == DIFF_NORMAL then
        return L.DIFFICULTY_NORMAL
    end
    return L.DIFFICULTY_ANY
end

---@param role PlayerRole|nil
---@return string
function TacticalNote.GetRoleLabel(role)
    if role == "TANK" then
        return L.ROLE_TANK
    elseif role == "HEALER" then
        return L.ROLE_HEALER
    end
    return L.ROLE_DAMAGER
end

---@param entry TacticalNoteEntry
---@return string
function TacticalNote.GetScopeBadge(entry)
    if entry.kind == KIND_RAID then
        return ""
    end
    if entry.scopeType == SCOPE_SPEC then
        return Player.GetSpecializationName(entry.scopeSpecID) or L.COMMON_SPEC
    elseif entry.scopeType == SCOPE_CLASS then
        return Player.GetClassName(entry.scopeClassFile) or (entry.scopeClassFile or L.COMMON_CLASS)
    elseif entry.scopeType == SCOPE_ROLE then
        return TacticalNote.GetRoleLabel(entry.scopeRole)
    end
    return L.COMMON_ALL
end

---@param entry EncounterMetadata
---@return string
local function FormatEncounterLabel(entry)
    local hasInstance = type(entry.instanceName) == "string" and entry.instanceName ~= ""
    local hasOrder = type(entry.order) == "number" and entry.order > 0
    if hasInstance and hasOrder then
        return string.format("[%s #%d] %s", entry.instanceName, entry.order, entry.name)
    end
    if hasInstance then
        return string.format("[%s] %s", entry.instanceName, entry.name)
    end
    if hasOrder then
        return string.format("#%d %s", entry.order, entry.name)
    end
    return entry.name
end

---Returns the ordered encounter choices with localized display names:
---general/test placeholder followed by all encounters from `EncounterCatalog`.
---@return { id: integer, name: string, bossName: string|nil, instanceID: integer|nil, instanceName: string|nil, order: integer|nil }[]
function TacticalNote:GetEncounters()
    local list = {
        {
            id = DEFAULT_ENCOUNTER_ID,
            name = L.TACTICAL_NOTE_ENCOUNTER_GENERAL,
        },
    }
    for _, entry in ipairs(EncounterCatalog.List()) do
        list[#list + 1] = {
            id = entry.encounterID,
            name = FormatEncounterLabel(entry),
            bossName = entry.name,
            instanceID = entry.instanceID,
            instanceName = entry.instanceName,
            order = entry.order,
        }
    end
    return list
end

---@param encounterID any
---@return boolean
function TacticalNote:IsKnownEncounter(encounterID)
    if encounterID == DEFAULT_ENCOUNTER_ID then
        return true
    end
    return EncounterCatalog.IsKnown(encounterID)
end

---@param encounterID integer
---@return string
function TacticalNote:GetEncounterName(encounterID)
    if encounterID == DEFAULT_ENCOUNTER_ID then
        return L.TACTICAL_NOTE_ENCOUNTER_GENERAL
    end
    local entry = EncounterCatalog.Get(encounterID)
    if entry then
        return FormatEncounterLabel(entry)
    end
    return tostring(encounterID)
end

---@return integer
function TacticalNote:GetSelectedEncounterID()
    local saved = self.db.lastSelectedEncounterID
    if self:IsKnownEncounter(saved) then
        return saved
    end
    return DEFAULT_ENCOUNTER_ID
end

---@param encounterID integer
function TacticalNote:SetSelectedEncounterID(encounterID)
    assert(self:IsKnownEncounter(encounterID), "Unknown encounterID: " .. tostring(encounterID))
    self.db.lastSelectedEncounterID = encounterID
end

---@return "raid"|"personal"
function TacticalNote:GetSelectedKind()
    return NormalizeKind(self.db.lastSelectedKind)
end

---@param kind "raid"|"personal"
function TacticalNote:SetSelectedKind(kind)
    self.db.lastSelectedKind = NormalizeKind(kind)
end

---@return string|nil
function TacticalNote:GetSelectedNoteID()
    local id = self.db.lastSelectedNoteID
    return type(id) == "string" and id ~= "" and id or nil
end

---@param noteID string|nil
function TacticalNote:SetSelectedNoteID(noteID)
    self.db.lastSelectedNoteID = (type(noteID) == "string" and noteID ~= "") and noteID or nil
end

---@return boolean
function TacticalNote:IsEnabled()
    return self.db.enabled ~= false
end

---@param enabled boolean
function TacticalNote:SetEnabled(enabled)
    self.db.enabled = enabled == true
    self:RefreshActiveContext()
    NotifySettingsChanged()
end

---@return boolean
function TacticalNote:IsCalloutEnabled()
    return self.db.enableCallout == true
end

---@param enabled boolean
function TacticalNote:SetCalloutEnabled(enabled)
    self.db.enableCallout = enabled == true
    NotifySettingsChanged()
end

---Subscribes to module/callout enable toggle changes.
---@param callback fun()
---@return fun() unsubscribe
function TacticalNote.OnSettingsChanged(_, callback)
    assert(type(callback) == "function", "Bad settings listener")
    local entry = { callback = callback, active = true }
    settingsListeners[#settingsListeners + 1] = entry
    return function()
        if not entry.active then
            return
        end
        entry.active = false
        for index, candidate in ipairs(settingsListeners) do
            if candidate == entry then
                table.remove(settingsListeners, index)
                break
            end
        end
    end
end

---@param pos any
---@return FloatingWindowPosition
local function ClonePositionOrDefault(pos)
    if ns.Position and ns.Position.IsValid(pos) then
        return {
            point = pos.point,
            relativePoint = pos.relativePoint,
            x = pos.x,
            y = pos.y,
        }
    end
    return {
        point = DEFAULT_PREVIEW_POSITION.point,
        relativePoint = DEFAULT_PREVIEW_POSITION.relativePoint,
        x = DEFAULT_PREVIEW_POSITION.x,
        y = DEFAULT_PREVIEW_POSITION.y,
    }
end

---@param value any
---@return integer
local function NormalizePreviewMaxLines(value)
    if type(value) ~= "number" or value ~= value or value == math.huge or value == -math.huge then
        return DEFAULT_PREVIEW_MAX_LINES
    end
    local rounded = math.floor(value + 0.5)
    if rounded < PREVIEW_MAX_LINES_MIN then
        return PREVIEW_MAX_LINES_MIN
    end
    if rounded > PREVIEW_MAX_LINES_MAX then
        return PREVIEW_MAX_LINES_MAX
    end
    return rounded
end

---@return boolean
function TacticalNote:IsPreviewEnabled()
    return self.db.enablePreview == true
end

---@param enabled boolean
function TacticalNote:SetPreviewEnabled(enabled)
    self.db.enablePreview = enabled == true
    NotifySettingsChanged()
end

---@return integer
function TacticalNote:GetPreviewMaxLines()
    local preview = self.db.preview
    return NormalizePreviewMaxLines(type(preview) == "table" and preview.maxLines or nil)
end

---@param maxLines integer
function TacticalNote:SetPreviewMaxLines(maxLines)
    if type(self.db.preview) ~= "table" then
        self.db.preview = {}
    end
    self.db.preview.maxLines = NormalizePreviewMaxLines(maxLines)
    NotifySettingsChanged()
end

---@return boolean
function TacticalNote:IsPreviewOnlyMine()
    local preview = self.db.preview
    return type(preview) == "table" and preview.onlyMine == true
end

---@param onlyMine boolean
function TacticalNote:SetPreviewOnlyMine(onlyMine)
    if type(self.db.preview) ~= "table" then
        self.db.preview = {}
    end
    self.db.preview.onlyMine = onlyMine == true
    NotifySettingsChanged()
end

---@return boolean
function TacticalNote:IsPreviewAlwaysShowInRaid()
    local preview = self.db.preview
    return type(preview) == "table" and preview.alwaysShowInRaid == true
end

---@param alwaysShow boolean
function TacticalNote:SetPreviewAlwaysShowInRaid(alwaysShow)
    if type(self.db.preview) ~= "table" then
        self.db.preview = {}
    end
    self.db.preview.alwaysShowInRaid = alwaysShow == true
    NotifySettingsChanged()
end

---@param value any
---@param defaultValue number
---@param minValue number
---@param maxValue number
---@param step number
---@return number
local function NormalizePreviewNumber(value, defaultValue, minValue, maxValue, step)
    if type(value) ~= "number" or value ~= value or value == math.huge or value == -math.huge then
        return defaultValue
    end
    return Util.Snap(value, minValue, maxValue, step)
end

---@param value any
---@return string
local function NormalizePreviewFont(value)
    if type(value) == "string" and value ~= "" then
        return value
    end
    return PREVIEW_FONT_DEFAULT
end

---@param self TacticalNote
---@return table
local function EnsurePreviewTable(self)
    if type(self.db.preview) ~= "table" then
        self.db.preview = {}
    end
    return self.db.preview
end

---@return number
function TacticalNote:GetPreviewRowWidth()
    local preview = self.db.preview
    return NormalizePreviewNumber(
        type(preview) == "table" and preview.rowWidth or nil,
        PREVIEW_ROW_WIDTH_DEFAULT,
        PREVIEW_ROW_WIDTH_MIN,
        PREVIEW_ROW_WIDTH_MAX,
        PREVIEW_ROW_WIDTH_STEP
    )
end

---@param width number
function TacticalNote:SetPreviewRowWidth(width)
    EnsurePreviewTable(self).rowWidth = NormalizePreviewNumber(
        width,
        PREVIEW_ROW_WIDTH_DEFAULT,
        PREVIEW_ROW_WIDTH_MIN,
        PREVIEW_ROW_WIDTH_MAX,
        PREVIEW_ROW_WIDTH_STEP
    )
    NotifySettingsChanged()
end

---@return number
function TacticalNote:GetPreviewRowHeight()
    local preview = self.db.preview
    return NormalizePreviewNumber(
        type(preview) == "table" and preview.rowHeight or nil,
        PREVIEW_ROW_HEIGHT_DEFAULT,
        PREVIEW_ROW_HEIGHT_MIN,
        PREVIEW_ROW_HEIGHT_MAX,
        PREVIEW_ROW_HEIGHT_STEP
    )
end

---@param height number
function TacticalNote:SetPreviewRowHeight(height)
    EnsurePreviewTable(self).rowHeight = NormalizePreviewNumber(
        height,
        PREVIEW_ROW_HEIGHT_DEFAULT,
        PREVIEW_ROW_HEIGHT_MIN,
        PREVIEW_ROW_HEIGHT_MAX,
        PREVIEW_ROW_HEIGHT_STEP
    )
    NotifySettingsChanged()
end

---@return number
function TacticalNote:GetPreviewFontSize()
    local preview = self.db.preview
    return NormalizePreviewNumber(
        type(preview) == "table" and preview.fontSize or nil,
        PREVIEW_FONT_SIZE_DEFAULT,
        PREVIEW_FONT_SIZE_MIN,
        PREVIEW_FONT_SIZE_MAX,
        PREVIEW_FONT_SIZE_STEP
    )
end

---@param size number
function TacticalNote:SetPreviewFontSize(size)
    EnsurePreviewTable(self).fontSize = NormalizePreviewNumber(
        size,
        PREVIEW_FONT_SIZE_DEFAULT,
        PREVIEW_FONT_SIZE_MIN,
        PREVIEW_FONT_SIZE_MAX,
        PREVIEW_FONT_SIZE_STEP
    )
    NotifySettingsChanged()
end

---@return string
function TacticalNote:GetPreviewFont()
    local preview = self.db.preview
    return NormalizePreviewFont(type(preview) == "table" and preview.font or nil)
end

---@param font string
function TacticalNote:SetPreviewFont(font)
    local nextFont = SharedMedia.IsKnownFont(font) and font or PREVIEW_FONT_DEFAULT
    EnsurePreviewTable(self).font = nextFont
    NotifySettingsChanged()
end

---@return boolean
function TacticalNote:IsPreviewFontOutline()
    local preview = self.db.preview
    return type(preview) == "table" and preview.fontOutline == true
end

---@param enabled boolean
function TacticalNote:SetPreviewFontOutline(enabled)
    EnsurePreviewTable(self).fontOutline = enabled == true
    NotifySettingsChanged()
end

---@return number
function TacticalNote:GetPreviewBgOpacity()
    local preview = self.db.preview
    return NormalizePreviewNumber(
        type(preview) == "table" and preview.bgOpacity or nil,
        PREVIEW_BG_OPACITY_DEFAULT,
        PREVIEW_BG_OPACITY_MIN,
        PREVIEW_BG_OPACITY_MAX,
        PREVIEW_BG_OPACITY_STEP
    )
end

---@param opacity number
function TacticalNote:SetPreviewBgOpacity(opacity)
    EnsurePreviewTable(self).bgOpacity = NormalizePreviewNumber(
        opacity,
        PREVIEW_BG_OPACITY_DEFAULT,
        PREVIEW_BG_OPACITY_MIN,
        PREVIEW_BG_OPACITY_MAX,
        PREVIEW_BG_OPACITY_STEP
    )
    NotifySettingsChanged()
end

---@class TacticalNotePreviewAppearance
---@field rowWidth number
---@field rowHeight number
---@field fontSize number
---@field font string
---@field fontOutline boolean
---@field bgOpacity number

---@return TacticalNotePreviewAppearance
function TacticalNote:GetPreviewAppearance()
    return {
        rowWidth = self:GetPreviewRowWidth(),
        rowHeight = self:GetPreviewRowHeight(),
        fontSize = self:GetPreviewFontSize(),
        font = self:GetPreviewFont(),
        fontOutline = self:IsPreviewFontOutline(),
        bgOpacity = self:GetPreviewBgOpacity(),
    }
end

---Resets scrolling preview content and appearance settings to defaults, preserving saved position.
function TacticalNote:ResetPreviewSettings()
    local preview = EnsurePreviewTable(self)
    preview.maxLines = DEFAULT_PREVIEW_MAX_LINES
    preview.onlyMine = false
    preview.alwaysShowInRaid = false
    preview.rowWidth = PREVIEW_ROW_WIDTH_DEFAULT
    preview.rowHeight = PREVIEW_ROW_HEIGHT_DEFAULT
    preview.fontSize = PREVIEW_FONT_SIZE_DEFAULT
    preview.font = PREVIEW_FONT_DEFAULT
    preview.fontOutline = PREVIEW_FONT_OUTLINE_DEFAULT
    preview.bgOpacity = PREVIEW_BG_OPACITY_DEFAULT
    NotifySettingsChanged()
end

---@return FloatingWindowPosition
function TacticalNote.GetDefaultPreviewPosition(_)
    return ClonePositionOrDefault(nil)
end

---@return FloatingWindowPosition
function TacticalNote:GetPreviewPosition()
    local preview = self.db.preview
    return ClonePositionOrDefault(type(preview) == "table" and preview.position or nil)
end

---@param position FloatingWindowPosition
function TacticalNote:SetPreviewPosition(position)
    if type(self.db.preview) ~= "table" then
        self.db.preview = {}
    end
    self.db.preview.position = ClonePositionOrDefault(position)
end

---@return number
function TacticalNote:GetDefaultLeadTime()
    local value = self.db.defaultLeadTime
    if IsValidLeadTime(value) then
        return value
    end
    return DEFAULT_LEAD_TIME
end

---Parses and validates a lead-time input string or number within [0, 30].
---@param raw any
---@return number|nil
function TacticalNote:ParseLeadTime(raw)
    local value = raw
    if type(raw) == "string" then
        local trimmed = raw:match("^%s*(.-)%s*$")
        if trimmed == "" then
            return nil
        end
        value = tonumber(trimmed)
    end
    if not IsValidLeadTime(value) then
        return nil
    end
    return value
end

---Validates and persists the global default lead time.
---Returns `true, savedValue` on success, or `false, fallbackValue` on invalid input.
---@param raw any
---@return boolean ok, number currentValue
function TacticalNote:SetDefaultLeadTime(raw)
    local parsed = self:ParseLeadTime(raw)
    if parsed == nil then
        local fallback = self:GetDefaultLeadTime()
        self.db.defaultLeadTime = fallback
        return false, fallback
    end
    self.db.defaultLeadTime = parsed
    NotifySettingsChanged()
    return true, parsed
end

---@param value number
---@return string
function TacticalNote.FormatLeadTime(value)
    if value == math.floor(value) then
        return tostring(math.floor(value))
    end
    return tostring(value)
end

---@return string
function TacticalNote:AllocateNoteID()
    local seq = type(self.db.nextNoteSeq) == "number" and self.db.nextNoteSeq >= 1 and math.floor(self.db.nextNoteSeq)
        or 1
    self.db.nextNoteSeq = seq + 1
    return "n" .. tostring(seq)
end

---@param encounterID integer
---@param createIfMissing boolean
---@return TacticalNoteEntry[]|nil
function TacticalNote:GetEncounterNoteBucket(encounterID, createIfMissing)
    if type(self.db.notes) ~= "table" then
        self.db.notes = {}
    end
    local bucket = self.db.notes[encounterID]
    if type(bucket) ~= "table" then
        if not createIfMissing then
            return nil
        end
        bucket = {}
        self.db.notes[encounterID] = bucket
    end
    return bucket
end

---Returns notes for `encounterID`, optionally filtered by `kind` ("raid" | "personal").
---@param encounterID integer
---@param kind "raid"|"personal"|nil
---@return TacticalNoteEntry[]
function TacticalNote:ListNotes(encounterID, kind)
    assert(type(encounterID) == "number", "Bad encounterID")
    local bucket = self:GetEncounterNoteBucket(encounterID, false)
    if not bucket then
        return {}
    end
    local result = {}
    for _, entry in ipairs(bucket) do
        if kind == nil or entry.kind == kind then
            result[#result + 1] = entry
        end
    end
    return result
end

---@param encounterID integer
---@param noteID string|nil
---@return TacticalNoteEntry|nil
function TacticalNote:GetNoteByID(encounterID, noteID)
    if type(encounterID) ~= "number" or type(noteID) ~= "string" or noteID == "" then
        return nil
    end
    local bucket = self:GetEncounterNoteBucket(encounterID, false)
    if not bucket then
        return nil
    end
    for _, entry in ipairs(bucket) do
        if entry.id == noteID then
            return entry
        end
    end
    return nil
end

---Returns notes for `encounterID` matching a concrete binding slot:
---`(encounterID, difficulty)` for Raid or `(encounterID, difficulty, specID)` for Personal.
---@param encounterID integer
---@param kind "raid"|"personal"
---@param difficulty integer
---@param specID integer|nil
---@return TacticalNoteEntry[]
function TacticalNote:ListNotesForSlot(encounterID, kind, difficulty, specID)
    assert(type(encounterID) == "number", "Bad encounterID")
    local normalizedKind = NormalizeKind(kind)
    local normalizedDiff = NormalizeDifficulty(difficulty)
    local normalizedSpec = NormalizeSpecID(specID)
    local bucket = self:GetEncounterNoteBucket(encounterID, false)
    if not bucket then
        return {}
    end
    local result = {}
    for _, entry in ipairs(bucket) do
        if entry.kind == normalizedKind and entry.difficulty == normalizedDiff then
            if normalizedKind == KIND_RAID then
                result[#result + 1] = entry
            elseif entry.scopeType == SCOPE_SPEC and normalizedSpec ~= nil and entry.scopeSpecID == normalizedSpec then
                result[#result + 1] = entry
            end
        end
    end
    return result
end

---@param entry TacticalNoteEntry
---@param kind "raid"|"personal"
---@return boolean
local function IsCountableNoteForKind(entry, kind)
    if entry.kind ~= kind then
        return false
    end
    if kind == KIND_PERSONAL then
        return entry.scopeType == SCOPE_SPEC and entry.scopeSpecID ~= nil
    end
    return true
end

---Counts notes of `kind` per encounterID across all difficulties and specializations.
---Excludes legacy non-spec Personal notes so counts match selectable UI slots.
---@param kind "raid"|"personal"
---@return table<integer, integer>
function TacticalNote:CountNotesByEncounter(kind)
    local normalizedKind = NormalizeKind(kind)
    local counts = {}
    if type(self.db.notes) ~= "table" then
        return counts
    end
    for encounterID, bucket in pairs(self.db.notes) do
        if type(encounterID) == "number" and type(bucket) == "table" then
            local total = 0
            for _, entry in ipairs(bucket) do
                if IsCountableNoteForKind(entry, normalizedKind) then
                    total = total + 1
                end
            end
            if total > 0 then
                counts[encounterID] = total
            end
        end
    end
    return counts
end

---Counts notes of `kind` for `encounterID` grouped by difficulty (across all specs for Personal).
---@param encounterID integer
---@param kind "raid"|"personal"
---@return table<integer, integer>
function TacticalNote:CountNotesByDifficulty(encounterID, kind)
    assert(type(encounterID) == "number", "Bad encounterID")
    local normalizedKind = NormalizeKind(kind)
    local counts = {}
    local bucket = self:GetEncounterNoteBucket(encounterID, false)
    if not bucket then
        return counts
    end
    for _, entry in ipairs(bucket) do
        if IsCountableNoteForKind(entry, normalizedKind) then
            local diff = entry.difficulty
            counts[diff] = (counts[diff] or 0) + 1
        end
    end
    return counts
end

---Counts Personal notes for `(encounterID, difficulty)` grouped by specialization ID.
---@param encounterID integer
---@param difficulty integer
---@return table<integer, integer>
function TacticalNote:CountPersonalNotesBySpec(encounterID, difficulty)
    assert(type(encounterID) == "number", "Bad encounterID")
    local normalizedDiff = NormalizeDifficulty(difficulty)
    local counts = {}
    local bucket = self:GetEncounterNoteBucket(encounterID, false)
    if not bucket then
        return counts
    end
    for _, entry in ipairs(bucket) do
        if
            entry.kind == KIND_PERSONAL
            and entry.difficulty == normalizedDiff
            and entry.scopeType == SCOPE_SPEC
            and entry.scopeSpecID ~= nil
        then
            local specID = entry.scopeSpecID
            counts[specID] = (counts[specID] or 0) + 1
        end
    end
    return counts
end

---Returns the currently enabled note for a binding slot, or nil if none is enabled.
---@param encounterID integer
---@param kind "raid"|"personal"
---@param difficulty integer
---@param specID integer|nil
---@return TacticalNoteEntry|nil
function TacticalNote:GetActiveNoteForSlot(encounterID, kind, difficulty, specID)
    for _, entry in ipairs(self:ListNotesForSlot(encounterID, kind, difficulty, specID)) do
        if entry.enabled then
            return entry
        end
    end
    return nil
end

---Enforces mutual exclusion among enabled notes sharing the same binding slot:
---`(encounterID, difficulty)` for Raid and `(encounterID, difficulty, scopeSpecID)` for Personal.
---@param encounterID integer
---@param activeEntry TacticalNoteEntry
function TacticalNote:EnforceSlotExclusivity(encounterID, activeEntry)
    if not activeEntry.enabled then
        return
    end
    local bucket = self:GetEncounterNoteBucket(encounterID, false)
    if not bucket then
        return
    end
    if activeEntry.kind == KIND_RAID then
        for _, entry in ipairs(bucket) do
            if
                entry.id ~= activeEntry.id
                and entry.kind == KIND_RAID
                and entry.difficulty == activeEntry.difficulty
            then
                entry.enabled = false
            end
        end
    elseif activeEntry.kind == KIND_PERSONAL and activeEntry.scopeType == SCOPE_SPEC and activeEntry.scopeSpecID then
        for _, entry in ipairs(bucket) do
            if
                entry.id ~= activeEntry.id
                and entry.kind == KIND_PERSONAL
                and entry.difficulty == activeEntry.difficulty
                and entry.scopeType == SCOPE_SPEC
                and entry.scopeSpecID == activeEntry.scopeSpecID
            then
                entry.enabled = false
            end
        end
    end
end

---Backwards-compatible alias for EnforceSlotExclusivity.
---@param encounterID integer
---@param activeEntry TacticalNoteEntry
function TacticalNote:EnforceRaidExclusivity(encounterID, activeEntry)
    self:EnforceSlotExclusivity(encounterID, activeEntry)
end

local function NotifyActiveContextChanged()
    local snapshot = {}
    for index = 1, #contextListeners do
        snapshot[index] = contextListeners[index]
    end
    for index = 1, #snapshot do
        local listener = snapshot[index]
        if listener.active then
            listener.callback(activeContext)
        end
    end
end

---@class TacticalNoteCreateOptions
---@field kind "raid"|"personal"|nil
---@field name string|nil
---@field difficulty integer|nil
---@field enabled boolean|nil
---@field scopeType "always"|"role"|"class"|"spec"|nil
---@field scopeRole PlayerRole|nil
---@field scopeClassFile string|nil
---@field scopeSpecID integer|nil
---@field text string
---@field synced boolean|nil|nil

---@param encounterID integer
---@param options TacticalNoteCreateOptions|nil
---@return TacticalNoteEntry
function TacticalNote:CreateNote(encounterID, options)
    assert(type(encounterID) == "number", "Bad encounterID")
    options = options or {}
    local kind = NormalizeKind(options.kind)
    local bucket = self:GetEncounterNoteBucket(encounterID, true)
    local sameKindCount = #self:ListNotes(encounterID, kind) + 1
    local ctx = Player.GetActivationContext()

    local name = type(options.name) == "string" and options.name:match("^%s*(.-)%s*$") or ""
    if name == "" then
        name = string.format(
            kind == KIND_RAID and L.TACTICAL_NOTE_NEW_RAID or L.TACTICAL_NOTE_NEW_PERSONAL,
            sameKindCount
        )
    end

    local scopeType = SCOPE_ALWAYS
    local scopeSpecID = NormalizeSpecID(options.scopeSpecID) or ctx.specializationId
    local scopeClassFile = NormalizeClassFile(options.scopeClassFile)
    if kind == KIND_PERSONAL then
        scopeType = options.scopeType ~= nil and NormalizeScopeType(options.scopeType) or SCOPE_SPEC
        if not scopeClassFile and scopeSpecID then
            scopeClassFile = Player.GetClassFileForSpecialization(scopeSpecID)
        end
        if not scopeClassFile then
            scopeClassFile = ctx.classFile
        end
    elseif not scopeClassFile then
        scopeClassFile = ctx.classFile
    end

    local entry = {
        id = self:AllocateNoteID(),
        encounterID = encounterID,
        kind = kind,
        name = name,
        enabled = options.enabled ~= false,
        difficulty = NormalizeDifficulty(options.difficulty),
        scopeType = scopeType,
        scopeRole = NormalizeRole(options.scopeRole) or ctx.role or "DAMAGER",
        scopeClassFile = scopeClassFile,
        scopeSpecID = scopeSpecID,
        text = type(options.text) == "string" and options.text or "",
    }
    bucket[#bucket + 1] = entry
    self:EnforceSlotExclusivity(encounterID, entry)
    self:RefreshActiveContext()
    return entry
end

---@param encounterID integer
---@param noteID string
---@return boolean
function TacticalNote:DeleteNote(encounterID, noteID)
    local bucket = self:GetEncounterNoteBucket(encounterID, false)
    if not bucket then
        return false
    end
    for index, entry in ipairs(bucket) do
        if entry.id == noteID then
            table.remove(bucket, index)
            if #bucket == 0 then
                self.db.notes[encounterID] = nil
            end
            if self.db.lastSelectedNoteID == noteID then
                self.db.lastSelectedNoteID = nil
            end
            self:RefreshActiveContext()
            return true
        end
    end
    return false
end

---@param encounterID integer
---@param noteID string
---@param patch table
---@return TacticalNoteEntry|nil
function TacticalNote:UpdateNote(encounterID, noteID, patch)
    assert(type(patch) == "table", "Bad patch")
    local entry = self:GetNoteByID(encounterID, noteID)
    if not entry then
        return nil
    end

    if patch.name ~= nil and type(patch.name) == "string" then
        local trimmed = patch.name:match("^%s*(.-)%s*$")
        if trimmed ~= "" then
            entry.name = trimmed
        end
    end
    if patch.enabled ~= nil then
        entry.enabled = patch.enabled == true
    end
    if patch.difficulty ~= nil then
        entry.difficulty = NormalizeDifficulty(patch.difficulty)
    end
    if entry.kind == KIND_PERSONAL then
        if patch.scopeType ~= nil then
            entry.scopeType = NormalizeScopeType(patch.scopeType)
        end
        if patch.scopeRole ~= nil then
            entry.scopeRole = NormalizeRole(patch.scopeRole) or entry.scopeRole
        end
        if patch.scopeClassFile ~= nil then
            entry.scopeClassFile = NormalizeClassFile(patch.scopeClassFile)
        end
        if patch.scopeSpecID ~= nil then
            entry.scopeSpecID = NormalizeSpecID(patch.scopeSpecID)
            if patch.scopeClassFile == nil and entry.scopeSpecID then
                entry.scopeClassFile = Player.GetClassFileForSpecialization(entry.scopeSpecID) or entry.scopeClassFile
            end
        end
    else
        entry.scopeType = SCOPE_ALWAYS
    end

    local textChanged = false
    if patch.text ~= nil then
        entry.text = type(patch.text) == "string" and patch.text or ""
        textChanged = true
    end

    if entry.enabled then
        self:EnforceSlotExclusivity(encounterID, entry)
    end

    if textChanged then
        self:OnNoteSaved(encounterID, entry.text, entry.id)
        NotifySettingsChanged()
    end
    self:RefreshActiveContext()
    return entry
end

---Persists raw note text for `(encounterID, noteID)` and triggers the post-save hook.
---@param encounterID integer
---@param noteID string
---@param rawText string|nil
---@return boolean
function TacticalNote:SaveNoteText(encounterID, noteID, rawText)
    assert(type(encounterID) == "number", "Bad encounterID")
    assert(type(noteID) == "string" and noteID ~= "", "Bad noteID")
    local updated = self:UpdateNote(encounterID, noteID, {
        text = type(rawText) == "string" and rawText or "",
    })
    return updated ~= nil
end

---Clears and persists the text for `(encounterID, noteID)`.
---@param encounterID integer
---@param noteID string
---@return boolean
function TacticalNote:ClearNoteText(encounterID, noteID)
    return self:SaveNoteText(encounterID, noteID, "")
end

---@param entry TacticalNoteEntry
---@param ctx PlayerActivationContext|nil
---@return boolean
local function MatchesPersonalSpec(entry, ctx)
    if entry.scopeType ~= SCOPE_SPEC or entry.scopeSpecID == nil then
        return false
    end
    return ctx ~= nil and ctx.specializationId == entry.scopeSpecID
end

---Deterministically resolves the active Raid note (0 or 1) and active Personal note (0 or 1, as array)
---for an encounter context. Legacy non-spec Personal notes are safely ignored.
---@param encounterID integer
---@param difficultyID integer|nil
---@param playerContext PlayerActivationContext|nil
---@return TacticalNoteResolved
function TacticalNote:ResolveActiveNotes(encounterID, difficultyID, playerContext)
    local diff = NormalizeDifficulty(difficultyID)
    local ctx = playerContext or Player.GetActivationContext()
    local bucket = self:GetEncounterNoteBucket(encounterID, false)
    local exactRaid = nil
    local fallbackRaid = nil
    local exactPersonal = nil
    local fallbackPersonal = nil
    local activeById = {}

    if bucket then
        for _, entry in ipairs(bucket) do
            if entry.enabled then
                if entry.kind == KIND_RAID then
                    if entry.difficulty == diff and diff ~= DIFF_ANY and not exactRaid then
                        exactRaid = entry
                    elseif entry.difficulty == DIFF_ANY and not fallbackRaid then
                        fallbackRaid = entry
                    end
                elseif entry.kind == KIND_PERSONAL and MatchesPersonalSpec(entry, ctx) then
                    if entry.difficulty == diff and diff ~= DIFF_ANY and not exactPersonal then
                        exactPersonal = entry
                    elseif entry.difficulty == DIFF_ANY and not fallbackPersonal then
                        fallbackPersonal = entry
                    end
                end
            end
        end
    end

    local activeRaid = exactRaid or fallbackRaid
    if activeRaid then
        activeById[activeRaid.id] = true
    end
    local activePersonal = exactPersonal or fallbackPersonal
    local personal = {}
    if activePersonal then
        personal[1] = activePersonal
        activeById[activePersonal.id] = true
    end

    return {
        raid = activeRaid,
        personal = personal,
        activeById = activeById,
    }
end

---@param a TacticalNoteActiveContext
---@param b TacticalNoteActiveContext
---@return boolean
local function SameActiveContext(a, b)
    if a.encounterID ~= b.encounterID or a.difficultyID ~= b.difficultyID or a.locked ~= b.locked then
        return false
    end
    local raidA = a.raid and a.raid.id or nil
    local raidB = b.raid and b.raid.id or nil
    if raidA ~= raidB then
        return false
    end
    if #a.personal ~= #b.personal then
        return false
    end
    for index = 1, #a.personal do
        if a.personal[index].id ~= b.personal[index].id then
            return false
        end
    end
    return true
end

---Re-evaluates the active preloaded boss room or locked combat encounter context.
---@param opts { locked: boolean, encounterID: integer|nil, difficultyID: integer|nil }|nil
---@return TacticalNoteActiveContext
function TacticalNote:RefreshActiveContext(opts)
    local targetEncounterID = activeContext.encounterID
    local targetDifficultyID = activeContext.difficultyID
    local locked = activeContext.locked

    if opts ~= nil then
        locked = opts.locked == true
        if locked then
            targetEncounterID = opts.encounterID
            targetDifficultyID = NormalizeDifficulty(opts.difficultyID)
        end
    end

    if not locked then
        local info = Instance.GetInfo()
        local room = EncounterCatalog.FindByRoom(info.instanceID, Instance.GetSubZoneText())
        targetEncounterID = room and room.encounterID or nil
        targetDifficultyID = NormalizeDifficulty(info.difficultyID)
    end

    local resolved
    if targetEncounterID and self:IsEnabled() then
        resolved = self:ResolveActiveNotes(targetEncounterID, targetDifficultyID, Player.GetActivationContext())
    else
        resolved = { raid = nil, personal = {}, activeById = {} }
    end

    local nextContext = {
        encounterID = targetEncounterID,
        difficultyID = targetDifficultyID,
        locked = locked,
        raid = resolved.raid,
        personal = resolved.personal,
        activeById = resolved.activeById,
    }

    local changed = not SameActiveContext(activeContext, nextContext)
    activeContext = nextContext
    if changed then
        NotifyActiveContextChanged()
    end
    return activeContext
end

---Returns the current live room-preloaded or combat-locked tactical note context.
---@return TacticalNoteActiveContext
function TacticalNote:GetActiveContext()
    return activeContext
end

---Subscribes to active tactical note context changes (room enter/leave, difficulty, spec, encounter start/end).
---@param callback fun(ctx: TacticalNoteActiveContext)
---@return fun() unsubscribe
function TacticalNote:OnActiveContextChanged(callback)
    assert(type(callback) == "function", "Bad context listener")
    local entry = { callback = callback, active = true }
    contextListeners[#contextListeners + 1] = entry
    return function()
        if not entry.active then
            return
        end
        entry.active = false
        for index, candidate in ipairs(contextListeners) do
            if candidate == entry then
                table.remove(contextListeners, index)
                break
            end
        end
    end
end

---Subscribes to room, difficulty, specialization, and encounter lifecycle events once (called from OnEnable).
function TacticalNote:EnableContextTracking()
    if contextTrackingEnabled then
        return
    end
    contextTrackingEnabled = true

    local function OnEnvironmentChanged()
        if activeContext.locked then
            return
        end
        self:RefreshActiveContext()
    end

    Instance.OnEnteringWorld(OnEnvironmentChanged)
    Instance.OnZoneChanged(OnEnvironmentChanged)
    Instance.OnZoneChangedIndoors(OnEnvironmentChanged)
    Instance.OnZoneChangedNewArea(OnEnvironmentChanged)
    Instance.OnDifficultyChanged(OnEnvironmentChanged)
    Player.OnChanged(OnEnvironmentChanged)

    Encounter.OnStart(function(encounterID, _, difficultyID)
        self:RefreshActiveContext({
            locked = true,
            encounterID = encounterID,
            difficultyID = difficultyID,
        })
    end)

    Encounter.OnEnd(function()
        if not activeContext.locked then
            return
        end
        self:RefreshActiveContext({
            locked = false,
        })
    end)

    self:RefreshActiveContext()
end

---Formats the default saved status line for a raw note.
---@param rawText string
---@return string
function TacticalNote.FormatSavedStatus(rawText)
    return string.format(L.TACTICAL_NOTE_STATUS_SAVED, TacticalNote.CountLines(rawText))
end

---Registers an optional callback invoked when syncing the active Raid note to the raid (Phase 3).
---@param handler (fun(entry: TacticalNoteEntry): boolean, string|nil)|nil
function TacticalNote.SetSyncHandler(_, handler)
    assert(handler == nil or type(handler) == "function", "Bad syncHandler")
    syncHandler = handler
end

---Subscribes to incoming synced Raid notes being applied locally.
---@param callback fun(entry: TacticalNoteEntry, sender: string|nil)
---@return fun() unsubscribe
function TacticalNote.OnSyncedNoteApplied(_, callback)
    assert(type(callback) == "function", "Bad synced note listener")
    local entry = { callback = callback, active = true }
    syncedNoteListeners[#syncedNoteListeners + 1] = entry
    return function()
        if not entry.active then
            return
        end
        entry.active = false
        for index, candidate in ipairs(syncedNoteListeners) do
            if candidate == entry then
                table.remove(syncedNoteListeners, index)
                break
            end
        end
    end
end

---Creates or updates the synced Raid plan for `(encounterID, difficulty)`, enables it,
---and demotes any other active local Raid plan in that slot to standby without modifying local plans.
---@param encounterID integer
---@param difficulty integer
---@param name string|nil
---@param text string|nil
---@param sender string|nil
---@return TacticalNoteEntry|nil
function TacticalNote:ApplySyncedRaidNote(encounterID, difficulty, name, text, sender)
    if type(encounterID) ~= "number" or not self:IsKnownEncounter(encounterID) then
        return nil
    end
    local normalizedDiff = NormalizeDifficulty(difficulty)
    local cleanName = type(name) == "string" and name:match("^%s*(.-)%s*$") or ""
    if cleanName == "" then
        cleanName = L.TACTICAL_NOTE_DEFAULT_RAID_NAME
    end
    local cleanText = type(text) == "string" and text or ""

    local bucket = self:GetEncounterNoteBucket(encounterID, true)
    local target = nil
    for _, candidate in ipairs(bucket) do
        if candidate.kind == KIND_RAID and candidate.difficulty == normalizedDiff and candidate.synced == true then
            target = candidate
            break
        end
    end

    if target then
        target.name = cleanName
        target.text = cleanText
        target.enabled = true
    else
        local ctx = Player.GetActivationContext()
        target = {
            id = self:AllocateNoteID(),
            encounterID = encounterID,
            kind = KIND_RAID,
            name = cleanName,
            enabled = true,
            difficulty = normalizedDiff,
            scopeType = SCOPE_ALWAYS,
            scopeRole = ctx.role or "DAMAGER",
            scopeClassFile = ctx.classFile,
            scopeSpecID = ctx.specializationId,
            text = cleanText,
            synced = true,
        }
        bucket[#bucket + 1] = target
    end

    self:EnforceSlotExclusivity(encounterID, target)
    self:OnNoteSaved(encounterID, target.text, target.id)
    NotifySettingsChanged()
    self:RefreshActiveContext()
    NotifySyncedNoteApplied(target, sender)
    return target
end

---Syncs the active Raid note for `(encounterID, difficulty)` to the raid via the registered handler.
---@param encounterID integer
---@param difficulty integer
---@return boolean ok, string|nil message
function TacticalNote:SyncActiveRaidNote(encounterID, difficulty)
    local active = self:GetActiveNoteForSlot(encounterID, KIND_RAID, difficulty)
    if not active then
        return false, L.TACTICAL_NOTE_SYNC_NO_ACTIVE
    end
    if not Group.IsInRaid() then
        return false, L.COMMON_NOT_IN_RAID
    end
    if not syncHandler then
        return false, L.TACTICAL_NOTE_SYNC_NOT_READY
    end
    return syncHandler(active)
end

---Registers an optional callback invoked after every persisted note save (reserved for Phase 2 parser).
---@param handler fun(encounterID: integer, rawText: string, noteID: string|nil)|nil
function TacticalNote:SetNoteSavedHandler(handler)
    assert(handler == nil or type(handler) == "function", "Bad noteSavedHandler")
    noteSavedHandler = handler
end

---Post-save hook for Phase 2 syntax validation; calls the registered handler if present.
---@param encounterID integer
---@param rawText string
---@param noteID string|nil
function TacticalNote:OnNoteSaved(encounterID, rawText, noteID)
    if noteSavedHandler then
        noteSavedHandler(encounterID, rawText, noteID)
    end
end

---Updates the bottom status bar text and error styling (reserved for Phase 2 parser diagnostics).
---@param summaryText string
---@param isError boolean|nil
function TacticalNote:UpdateStatusBar(summaryText, isError)
    if self.RenderStatusBar then
        self.RenderStatusBar(summaryText, isError == true)
    end
end

---@param entry table
---@param encounterID integer
---@return TacticalNoteEntry
function TacticalNote:SanitizeNoteEntry(entry, encounterID)
    local id = (type(entry.id) == "string" and entry.id ~= "") and entry.id or self:AllocateNoteID()
    local kind = NormalizeKind(entry.kind)
    local name = type(entry.name) == "string" and entry.name:match("^%s*(.-)%s*$") or ""
    if name == "" then
        name = L.TACTICAL_NOTE_DEFAULT_RAID_NAME
    end
    return {
        id = id,
        encounterID = encounterID,
        kind = kind,
        name = name,
        enabled = entry.enabled == true,
        difficulty = NormalizeDifficulty(entry.difficulty),
        scopeType = kind == KIND_PERSONAL and NormalizeScopeType(entry.scopeType) or SCOPE_ALWAYS,
        scopeRole = NormalizeRole(entry.scopeRole),
        scopeClassFile = NormalizeClassFile(entry.scopeClassFile),
        scopeSpecID = NormalizeSpecID(entry.scopeSpecID),
        text = type(entry.text) == "string" and entry.text or "",
        synced = entry.synced == true or nil,
    }
end

function TacticalNote:OnInit()
    self.db.enabled = self.db.enabled ~= false
    self.db.enableCallout = self.db.enableCallout == true
    self.db.enablePreview = self.db.enablePreview == true
    self.db.lockLocalNote = self.db.lockLocalNote == true
    self.db.defaultLeadTime = self:GetDefaultLeadTime()
    if type(self.db.preview) ~= "table" then
        self.db.preview = {
            maxLines = DEFAULT_PREVIEW_MAX_LINES,
            onlyMine = false,
            alwaysShowInRaid = false,
            rowWidth = PREVIEW_ROW_WIDTH_DEFAULT,
            rowHeight = PREVIEW_ROW_HEIGHT_DEFAULT,
            fontSize = PREVIEW_FONT_SIZE_DEFAULT,
            font = PREVIEW_FONT_DEFAULT,
            fontOutline = PREVIEW_FONT_OUTLINE_DEFAULT,
            bgOpacity = PREVIEW_BG_OPACITY_DEFAULT,
            position = ClonePositionOrDefault(nil),
        }
    else
        self.db.preview.maxLines = NormalizePreviewMaxLines(self.db.preview.maxLines)
        self.db.preview.onlyMine = self.db.preview.onlyMine == true
        self.db.preview.alwaysShowInRaid = self.db.preview.alwaysShowInRaid == true
        self.db.preview.rowWidth = self:GetPreviewRowWidth()
        self.db.preview.rowHeight = self:GetPreviewRowHeight()
        self.db.preview.fontSize = self:GetPreviewFontSize()
        self.db.preview.font = self:GetPreviewFont()
        self.db.preview.fontOutline = self.db.preview.fontOutline == true
        self.db.preview.bgOpacity = self:GetPreviewBgOpacity()
        self.db.preview.position = ClonePositionOrDefault(self.db.preview.position)
    end
    if type(self.db.nextNoteSeq) ~= "number" or self.db.nextNoteSeq < 1 then
        self.db.nextNoteSeq = 1
    else
        self.db.nextNoteSeq = math.floor(self.db.nextNoteSeq)
    end

    local sanitizedNotes = {}
    if type(self.db.notes) == "table" then
        for encounterID, bucket in pairs(self.db.notes) do
            if type(encounterID) == "number" and type(bucket) == "table" then
                local list = {}
                local seenRaidActive = {}
                local seenPersonalActive = {}
                for _, rawEntry in ipairs(bucket) do
                    if type(rawEntry) == "table" then
                        local entry = self:SanitizeNoteEntry(rawEntry, encounterID)
                        if entry.kind == KIND_PERSONAL then
                            if entry.scopeType ~= SCOPE_SPEC or entry.scopeSpecID == nil then
                                entry.enabled = false
                            elseif entry.enabled then
                                local slotKey = tostring(entry.difficulty) .. ":" .. tostring(entry.scopeSpecID)
                                if seenPersonalActive[slotKey] then
                                    entry.enabled = false
                                else
                                    seenPersonalActive[slotKey] = true
                                end
                            end
                        elseif entry.enabled then
                            if seenRaidActive[entry.difficulty] then
                                entry.enabled = false
                            else
                                seenRaidActive[entry.difficulty] = true
                            end
                        end
                        list[#list + 1] = entry
                    end
                end
                if #list > 0 then
                    sanitizedNotes[encounterID] = list
                end
            end
        end
    end
    self.db.notes = sanitizedNotes

    self.db.lastSelectedEncounterID = self:GetSelectedEncounterID()
    self.db.lastSelectedKind = self:GetSelectedKind()
    self.db.lastSelectedNoteID = self:GetSelectedNoteID()
end
