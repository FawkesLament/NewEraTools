-- Tactical Note module: per-encounter note persistence, settings validation, and status/save hooks.
local _, ns = ...
local L = ns.L
local EncounterCatalog = ns.EncounterCatalog
local Group = ns.Api.Group
local Unit = ns.Api.Unit

local DEFAULT_LEAD_TIME = 5
local LEAD_TIME_MIN = 0
local LEAD_TIME_MAX = 30
local DEFAULT_ENCOUNTER_ID = 0
local DEFAULT_PREVIEW_MAX_LINES = 6
local DEBOUNCE_SECONDS = 0.3

---@class TacticalNote: Module
---@field RenderStatusBar fun(summaryText: string, isError: boolean|nil)|nil  Bound by TacticalNoteUI.
local TacticalNote = ns.Modules.New("TacticalNote", {
    defaults = {
        -- Mode 1: large callout alert toggle.
        enableCallout = true,
        -- Mode 2: scrolling preview window toggle.
        enablePreview = false,
        -- Global default lead time in seconds.
        defaultLeadTime = DEFAULT_LEAD_TIME,
        -- Reserved for Phase 3 raid-sync overwrite protection.
        lockLocalNote = false,
        -- Reserved for Phase 3 scrolling preview window layout.
        preview = {
            maxLines = DEFAULT_PREVIEW_MAX_LINES,
        },
        -- Per-encounter raw note text: [encounterID] = rawText.
        notes = {},
        -- Remembers the last edited encounter across reloads.
        lastSelectedEncounterID = DEFAULT_ENCOUNTER_ID,
    },
})

TacticalNote.DEFAULT_LEAD_TIME = DEFAULT_LEAD_TIME
TacticalNote.LEAD_TIME_MIN = LEAD_TIME_MIN
TacticalNote.LEAD_TIME_MAX = LEAD_TIME_MAX
TacticalNote.DEFAULT_ENCOUNTER_ID = DEFAULT_ENCOUNTER_ID
TacticalNote.DEBOUNCE_SECONDS = DEBOUNCE_SECONDS

---@type fun(encounterID: integer, rawText: string)|nil
local noteSavedHandler = nil
---@type { byExact: table<string, string>, byShort: table<string, string> }|nil
local rosterColorCache = nil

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

---@return { byExact: table<string, string>, byShort: table<string, string> }
local function EnsureRosterColorCache()
    if rosterColorCache then
        return rosterColorCache
    end
    local byExact = {}
    local byShort = {}
    for _, member in ipairs(Group.GetGroupMembers()) do
        local color = Unit.GetClassColor(member.classFile)
        if color then
            local hex = FormatRgbHex(color)
            if type(member.fullName) == "string" and member.fullName ~= "" then
                byExact[member.fullName:lower()] = hex
            end
            if type(member.name) == "string" and member.name ~= "" then
                local lowerName = member.name:lower()
                byExact[lowerName] = hex
                local shortName = lowerName:match("^([^%-]+)")
                if shortName and byShort[shortName] == nil then
                    byShort[shortName] = hex
                end
            end
        end
    end
    rosterColorCache = {
        byExact = byExact,
        byShort = byShort,
    }
    return rosterColorCache
end

---Clears the cached raid/party player class-color lookup table.
function TacticalNote.InvalidateRosterColorCache()
    rosterColorCache = nil
end

---Resolves a `@player` name against the current raid/party roster to a 6-char WoW native class color hex.
---Returns nil when solo or when no matching member is found.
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

---@param value any
---@return boolean
local function IsValidLeadTime(value)
    return type(value) == "number"
        and value == value
        and value ~= math.huge
        and value ~= -math.huge
        and value >= LEAD_TIME_MIN
        and value <= LEAD_TIME_MAX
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

---@return boolean
function TacticalNote:IsCalloutEnabled()
    return self.db.enableCallout == true
end

---@param enabled boolean
function TacticalNote:SetCalloutEnabled(enabled)
    self.db.enableCallout = enabled == true
end

---@return boolean
function TacticalNote:IsPreviewEnabled()
    return self.db.enablePreview == true
end

---@param enabled boolean
function TacticalNote:SetPreviewEnabled(enabled)
    self.db.enablePreview = enabled == true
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

---@param encounterID integer
---@return string
function TacticalNote:GetNote(encounterID)
    local notes = self.db.notes
    if type(notes) ~= "table" then
        return ""
    end
    local text = notes[encounterID]
    return type(text) == "string" and text or ""
end

---Persists raw note text for `encounterID` and triggers the post-save hook.
---@param encounterID integer
---@param rawText string|nil
function TacticalNote:SaveNote(encounterID, rawText)
    assert(type(encounterID) == "number", "Bad encounterID")
    local text = type(rawText) == "string" and rawText or ""
    if type(self.db.notes) ~= "table" then
        self.db.notes = {}
    end
    self.db.notes[encounterID] = text
    self:OnNoteSaved(encounterID, text)
end

---Clears and persists the note for `encounterID`.
---@param encounterID integer
function TacticalNote:ClearNote(encounterID)
    self:SaveNote(encounterID, "")
end

---Formats the default saved status line for a raw note.
---@param rawText string
---@return string
function TacticalNote.FormatSavedStatus(rawText)
    return string.format(L.TACTICAL_NOTE_STATUS_SAVED, TacticalNote.CountLines(rawText))
end

---Registers an optional callback invoked after every persisted note save (reserved for Phase 2 parser).
---@param handler fun(encounterID: integer, rawText: string)|nil
function TacticalNote:SetNoteSavedHandler(handler)
    assert(handler == nil or type(handler) == "function", "Bad noteSavedHandler")
    noteSavedHandler = handler
end

---Post-save hook for Phase 2 syntax validation; calls the registered handler if present.
---@param encounterID integer
---@param rawText string
function TacticalNote:OnNoteSaved(encounterID, rawText)
    if noteSavedHandler then
        noteSavedHandler(encounterID, rawText)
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

function TacticalNote:OnInit()
    self.db.enableCallout = self.db.enableCallout == true
    self.db.enablePreview = self.db.enablePreview == true
    self.db.lockLocalNote = self.db.lockLocalNote == true
    self.db.defaultLeadTime = self:GetDefaultLeadTime()
    if type(self.db.preview) ~= "table" then
        self.db.preview = { maxLines = DEFAULT_PREVIEW_MAX_LINES }
    elseif type(self.db.preview.maxLines) ~= "number" or self.db.preview.maxLines < 1 then
        self.db.preview.maxLines = DEFAULT_PREVIEW_MAX_LINES
    end
    if type(self.db.notes) ~= "table" then
        self.db.notes = {}
    end
    self.db.lastSelectedEncounterID = self:GetSelectedEncounterID()
end
