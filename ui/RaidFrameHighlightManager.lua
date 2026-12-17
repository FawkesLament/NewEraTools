-- Maps unit highlights to raid/party frames with GUID indexing, priority arbitration, and live style refresh.
local _, ns = ...

local Group = ns.Api.Group
local Instance = ns.Api.Instance
local Timer = ns.Api.Timer
local Unit = ns.Api.Unit
local RaidFrameHighlight = ns.RaidFrameHighlight

local RaidFrameHighlightManager = {}
ns.RaidFrameHighlightManager = RaidFrameHighlightManager

local LGF_OPTIONS = {
    ignorePlayerFrame = true,
    ignoreTargetFrame = true,
    ignoreTargettargetFrame = true,
}

local DEFAULT_BASE_STYLE = {
    color = { r = 1, g = 0.84, b = 0 },
    thickness = 2,
    inset = 0,
    shadowAlpha = 0.60,
    cycleDuration = 2.2,
    cornerAccents = false,
    ignoreRangeAlpha = true,
}

---@class RaidFrameHighlightEntry
---@field color { r: number, g: number, b: number }|nil
---@field priority number
---@field seq integer
---@field styleOverride table|nil

---@type table<string, table<string, RaidFrameHighlightEntry>>
local activeByGuid = {}
---@type table<string, Frame>
local guidToFrame = {}
-- Weak-keyed reverse map; never writes custom fields onto host frames.
---@type table<Frame, string>
local frameToGuid = setmetatable({}, { __mode = "k" })

local nextSeq = 0
local baseStyle = nil
local styleProvider = nil
local initialized = false
local lgfRegistered = false
local warmedUp = false
local reconcilePending = false
local callbackOwner = {}

---@return table|nil
local function GetLibGetFrame()
    if LibStub == nil then
        return nil
    end
    local ok, lgf = pcall(LibStub, "LibGetFrame-1.0", true)
    if ok and type(lgf) == "table" then
        return lgf
    end
    return nil
end

---@param tbl any
---@return { r: number, g: number, b: number }|nil
local function CopyColor(tbl)
    if type(tbl) ~= "table" then
        return nil
    end
    local r = tbl.r ~= nil and tbl.r or tbl[1]
    local g = tbl.g ~= nil and tbl.g or tbl[2]
    local b = tbl.b ~= nil and tbl.b or tbl[3]
    if type(r) == "number" and type(g) == "number" and type(b) == "number" then
        return { r = r, g = g, b = b }
    end
    return nil
end

---@param tbl any
---@return table|nil
local function CopyShallow(tbl)
    if type(tbl) ~= "table" then
        return nil
    end
    local copy = {}
    for k, v in pairs(tbl) do
        if k == "color" then
            copy[k] = CopyColor(v)
        else
            copy[k] = v
        end
    end
    return copy
end

---@param options any
---@return { r: number, g: number, b: number }|nil, number, table|nil
local function ParseHighlightOptions(options)
    if type(options) ~= "table" then
        return nil, 0, nil
    end
    if options.color == nil and options.priority == nil and options.styleOverride == nil then
        local directColor = CopyColor(options)
        if directColor then
            return directColor, 0, nil
        end
    end
    local color = CopyColor(options.color)
    local priority = type(options.priority) == "number" and options.priority or 0
    local styleOverride = CopyShallow(options.styleOverride)
    return color, priority, styleOverride
end

---@return table|nil
local function ResolveBaseStyle()
    if type(styleProvider) == "function" then
        local provided = styleProvider()
        if type(provided) == "table" then
            return provided
        end
    end
    return baseStyle
end

---@param target table
---@param source table|nil
local function MergeStyleFields(target, source)
    if type(source) ~= "table" then
        return
    end
    if source.color ~= nil then
        local c = CopyColor(source.color)
        if c then
            target.color = c
        end
    end
    if source.thickness ~= nil then
        target.thickness = source.thickness
    end
    if source.inset ~= nil then
        target.inset = source.inset
    end
    if source.shadowAlpha ~= nil then
        target.shadowAlpha = source.shadowAlpha
    end
    if source.cycleDuration ~= nil then
        target.cycleDuration = source.cycleDuration
    end
    if source.cornerAccents ~= nil then
        target.cornerAccents = source.cornerAccents
    end
    if source.ignoreRangeAlpha ~= nil then
        target.ignoreRangeAlpha = source.ignoreRangeAlpha
    end
end

---@param entry RaidFrameHighlightEntry
---@return table
local function BuildMergedStyle(entry)
    local merged = {
        color = CopyColor(DEFAULT_BASE_STYLE.color),
        thickness = DEFAULT_BASE_STYLE.thickness,
        inset = DEFAULT_BASE_STYLE.inset,
        shadowAlpha = DEFAULT_BASE_STYLE.shadowAlpha,
        cycleDuration = DEFAULT_BASE_STYLE.cycleDuration,
        cornerAccents = DEFAULT_BASE_STYLE.cornerAccents,
        ignoreRangeAlpha = DEFAULT_BASE_STYLE.ignoreRangeAlpha,
    }
    MergeStyleFields(merged, ResolveBaseStyle())
    MergeStyleFields(merged, entry.styleOverride)
    if entry.color then
        merged.color = CopyColor(entry.color)
    end
    return merged
end

---@param guid string
---@return RaidFrameHighlightEntry|nil
local function GetWinningEntry(guid)
    local entries = activeByGuid[guid]
    if not entries then
        return nil
    end
    local best = nil
    for _, entry in pairs(entries) do
        if not best or entry.priority > best.priority or (entry.priority == best.priority and entry.seq > best.seq) then
            best = entry
        end
    end
    return best
end

---@return table<string, string>
local function BuildRosterGuidMap()
    local map = {}
    if Group.IsInRaid() then
        local count = Group.GetNumMembers()
        for index = 1, count do
            local unit = "raid" .. index
            local guid = Unit.GetGUID(unit)
            if guid then
                map[guid] = unit
            end
        end
        local playerGuid = Unit.GetGUID("player")
        if playerGuid and not map[playerGuid] then
            map[playerGuid] = "player"
        end
    elseif Group.IsInGroup() then
        local playerGuid = Unit.GetGUID("player")
        if playerGuid then
            map[playerGuid] = "player"
        end
        for index = 1, 4 do
            local unit = "party" .. index
            local guid = Unit.GetGUID(unit)
            if guid then
                map[guid] = unit
            end
        end
    else
        local playerGuid = Unit.GetGUID("player")
        if playerGuid then
            map[playerGuid] = "player"
        end
    end
    return map
end

---@param guid string
local function UnbindGuidFrame(guid)
    local oldFrame = guidToFrame[guid]
    if not oldFrame then
        return
    end
    guidToFrame[guid] = nil
    if frameToGuid[oldFrame] == guid then
        frameToGuid[oldFrame] = nil
        RaidFrameHighlight.Clear(oldFrame)
    end
end

---@param guid string
local function RemoveGuid(guid)
    activeByGuid[guid] = nil
    UnbindGuidFrame(guid)
end

---@param guid string
---@param unit string|nil
---@param excludedFrame Frame|nil
local function SyncGuid(guid, unit, excludedFrame)
    local winner = GetWinningEntry(guid)
    if not winner then
        RemoveGuid(guid)
        return
    end

    local newFrame = nil
    if unit then
        newFrame = RaidFrameHighlightManager.GetUnitFrame(unit)
        if excludedFrame and newFrame == excludedFrame then
            newFrame = nil
        end
    end
    if not newFrame then
        local rosterMap = BuildRosterGuidMap()
        local rosterUnit = rosterMap[guid]
        if rosterUnit and rosterUnit ~= unit then
            newFrame = RaidFrameHighlightManager.GetUnitFrame(rosterUnit)
            if excludedFrame and newFrame == excludedFrame then
                newFrame = nil
            end
        end
    end

    local oldFrame = guidToFrame[guid]
    if oldFrame and oldFrame ~= newFrame then
        UnbindGuidFrame(guid)
    end

    if not newFrame then
        return
    end

    local previousOwner = frameToGuid[newFrame]
    if previousOwner and previousOwner ~= guid then
        if guidToFrame[previousOwner] == newFrame then
            guidToFrame[previousOwner] = nil
        end
    end

    guidToFrame[guid] = newFrame
    frameToGuid[newFrame] = guid
    RaidFrameHighlight.Apply(newFrame, BuildMergedStyle(winner))
end

local function ReconcileRoster()
    reconcilePending = false
    if next(activeByGuid) == nil then
        return
    end
    local rosterMap = BuildRosterGuidMap()
    local staleGuids = {}
    for guid in pairs(activeByGuid) do
        if not rosterMap[guid] then
            staleGuids[#staleGuids + 1] = guid
        end
    end
    for i = 1, #staleGuids do
        RemoveGuid(staleGuids[i])
    end
    for guid in pairs(activeByGuid) do
        local unit = rosterMap[guid]
        local newFrame = unit and RaidFrameHighlightManager.GetUnitFrame(unit) or nil
        local oldFrame = guidToFrame[guid]
        if newFrame ~= oldFrame then
            SyncGuid(guid, unit)
        end
    end
end

local function ScheduleRosterReconcile()
    if reconcilePending or next(activeByGuid) == nil then
        return
    end
    reconcilePending = true
    Timer.After(0, ReconcileRoster)
end

---@param _ string
---@param _frame Frame
---@param unit string|nil
local function OnFrameUnitAdded(_, _frame, unit)
    if next(activeByGuid) == nil or not unit then
        return
    end
    local newGuid = Unit.GetGUID(unit)
    if newGuid and activeByGuid[newGuid] then
        SyncGuid(newGuid, unit)
    end
end

---@param _ string
---@param frame Frame
---@param unit string|nil
local function OnFrameUnitUpdate(_, frame, unit)
    local oldGuid = frame and frameToGuid[frame] or nil
    if not oldGuid and next(activeByGuid) == nil then
        return
    end
    local newGuid = unit and Unit.GetGUID(unit) or nil

    if oldGuid and oldGuid ~= newGuid then
        frameToGuid[frame] = nil
        if guidToFrame[oldGuid] == frame then
            guidToFrame[oldGuid] = nil
        end
        RaidFrameHighlight.Clear(frame)
        if activeByGuid[oldGuid] then
            SyncGuid(oldGuid, nil)
        end
    end

    if newGuid and activeByGuid[newGuid] then
        SyncGuid(newGuid, unit)
    end
end

---@param _ string
---@param frame Frame
---@param unit string|nil
local function OnFrameUnitRemoved(_, frame, unit)
    local oldGuid = frame and frameToGuid[frame] or nil
    if oldGuid then
        frameToGuid[frame] = nil
        if guidToFrame[oldGuid] == frame then
            guidToFrame[oldGuid] = nil
        end
        RaidFrameHighlight.Clear(frame)
        if activeByGuid[oldGuid] then
            SyncGuid(oldGuid, nil, frame)
        end
        return
    end

    if unit and next(activeByGuid) ~= nil then
        local unitGuid = Unit.GetGUID(unit)
        if unitGuid and activeByGuid[unitGuid] then
            SyncGuid(unitGuid, unit, frame)
        end
    end
end

local function EnsureLibGetFrameCallbacks()
    if lgfRegistered then
        return
    end
    local lgf = GetLibGetFrame()
    if not lgf or type(lgf.RegisterCallback) ~= "function" then
        return
    end
    lgfRegistered = true
    lgf.RegisterCallback(callbackOwner, "FRAME_UNIT_ADDED", OnFrameUnitAdded)
    lgf.RegisterCallback(callbackOwner, "FRAME_UNIT_UPDATE", OnFrameUnitUpdate)
    lgf.RegisterCallback(callbackOwner, "FRAME_UNIT_REMOVED", OnFrameUnitRemoved)
end

local function EnsureInitialized()
    EnsureLibGetFrameCallbacks()
    if initialized then
        return
    end
    initialized = true
    Group.OnRosterChanged(ScheduleRosterReconcile)
    Instance.OnEnteringWorld(ScheduleRosterReconcile)
end

---Warms up LibGetFrame-1.0's frame cache and callbacks ahead of the first highlight or preview.
function RaidFrameHighlightManager.WarmUp()
    EnsureInitialized()
    local lgf = GetLibGetFrame()
    if not lgf then
        return
    end
    if not warmedUp then
        warmedUp = true
        if type(lgf.GetUnitFrame) == "function" then
            lgf.GetUnitFrame("player", LGF_OPTIONS)
        end
        return
    end
    if type(lgf.ScanForUnitFrames) == "function" then
        lgf.ScanForUnitFrames()
    end
end

---Returns the visible raid/party frame matching `unit` via LibGetFrame-1.0, or nil if unavailable.
---@param unit string|nil
---@return Frame|nil
function RaidFrameHighlightManager.GetUnitFrame(unit)
    if type(unit) ~= "string" or unit == "" then
        return nil
    end
    local lgf = GetLibGetFrame()
    if not lgf or type(lgf.GetUnitFrame) ~= "function" then
        return nil
    end
    return lgf.GetUnitFrame(unit, LGF_OPTIONS)
end

---Highlights `unit` under source `key` with optional color/priority/styleOverride options.
---@param unit string
---@param key string
---@param options table|nil
---@return boolean
function RaidFrameHighlightManager.HighlightUnit(unit, key, options)
    if type(key) ~= "string" or key == "" then
        return false
    end
    local guid = Unit.GetGUID(unit)
    if not guid then
        return false
    end
    EnsureInitialized()

    local color, priority, styleOverride = ParseHighlightOptions(options)
    nextSeq = nextSeq + 1

    local entries = activeByGuid[guid]
    if not entries then
        entries = {}
        activeByGuid[guid] = entries
    end
    entries[key] = {
        color = color,
        priority = priority,
        seq = nextSeq,
        styleOverride = styleOverride,
    }

    SyncGuid(guid, unit)
    return true
end

---Clears `key` on `unit`, or clears all keys on `unit` when `key` is nil.
---@param unit string
---@param key string|nil
function RaidFrameHighlightManager.ClearUnit(unit, key)
    local guid = Unit.GetGUID(unit)
    if not guid then
        return
    end
    local entries = activeByGuid[guid]
    if not entries then
        return
    end

    if key == nil then
        RemoveGuid(guid)
        return
    end

    if entries[key] == nil then
        return
    end
    entries[key] = nil
    if next(entries) == nil then
        RemoveGuid(guid)
    else
        SyncGuid(guid, unit)
    end
end

---Clears `key` across all highlighted units, falling back to lower-priority keys when present.
---@param key string
function RaidFrameHighlightManager.ClearByKey(key)
    if type(key) ~= "string" or key == "" then
        return
    end
    local affected = {}
    for guid, entries in pairs(activeByGuid) do
        if entries[key] ~= nil then
            affected[#affected + 1] = guid
        end
    end
    for i = 1, #affected do
        local guid = affected[i]
        local entries = activeByGuid[guid]
        if entries then
            entries[key] = nil
            if next(entries) == nil then
                RemoveGuid(guid)
            else
                local boundFrame = guidToFrame[guid]
                if boundFrame then
                    local winner = GetWinningEntry(guid)
                    if winner then
                        RaidFrameHighlight.Apply(boundFrame, BuildMergedStyle(winner))
                    end
                end
            end
        end
    end
end

---Clears all active highlight entries and removes all active highlight overlays.
function RaidFrameHighlightManager.ClearAll()
    for guid in pairs(activeByGuid) do
        activeByGuid[guid] = nil
    end
    for guid in pairs(guidToFrame) do
        guidToFrame[guid] = nil
    end
    for frame in pairs(frameToGuid) do
        frameToGuid[frame] = nil
    end
    RaidFrameHighlight.ClearAll()
end

---Injects a static base style table (clears any dynamic style provider). Pass nil to use renderer defaults.
---@param tbl table|nil
function RaidFrameHighlightManager.SetBaseStyle(tbl)
    styleProvider = nil
    baseStyle = CopyShallow(tbl)
end

---Injects a dynamic provider function returning the base style table. Pass nil to clear.
---@param fn (fun(): table|nil)|nil
function RaidFrameHighlightManager.SetStyleProvider(fn)
    if fn ~= nil and type(fn) ~= "function" then
        return
    end
    styleProvider = fn
end

---Hot-updates global base style across all currently bound highlight overlays while preserving per-unit colors.
function RaidFrameHighlightManager.RefreshAllStyles()
    for guid, frame in pairs(guidToFrame) do
        local winner = GetWinningEntry(guid)
        if winner then
            RaidFrameHighlight.UpdateStyle(frame, BuildMergedStyle(winner))
        end
    end
end

---Returns the number of units currently carrying at least one active highlight source.
---@return integer
function RaidFrameHighlightManager.GetActiveCount()
    local count = 0
    for _ in pairs(activeByGuid) do
        count = count + 1
    end
    return count
end
