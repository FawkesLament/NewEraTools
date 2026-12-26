---Raid/party frame tracking, imperative GUID highlights, global style resolution, and settings preview.
local _, ns = ...

local Combat = ns.Api.Combat
local Group = ns.Api.Group
local Instance = ns.Api.Instance
local Timer = ns.Api.Timer
local Unit = ns.Api.Unit
local Util = ns.Util
local L = ns.L
local FrameHighlight = ns.FrameHighlight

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

local PREVIEW_KEY = "PREVIEW"
local PREVIEW_PRIORITY = 999
local PREVIEW_MIN_COUNT = 3
local PREVIEW_MAX_COUNT = 5

local RAID_UNIT_COUNT = 40

local RAID_UNITS = {}
local RAID_UNIT_INDEX = {}
for i = 1, RAID_UNIT_COUNT do
    local unit = "raid" .. i
    RAID_UNITS[i] = unit
    RAID_UNIT_INDEX[unit] = i
end

local PARTY_UNITS = { "player", "party1", "party2", "party3", "party4" }
local IS_PARTY_UNIT = {}
for i = 1, #PARTY_UNITS do
    IS_PARTY_UNIT[PARTY_UNITS[i]] = true
end

---@class RaidFrameHighlightEntry
---@field color { r: number, g: number, b: number }|nil
---@field priority number
---@field seq integer
---@field styleOverride table|nil

---@class RaidFrameHighlightSettingsHandler
---@field OnStyleChanged fun()
---@field TogglePreview fun(): boolean, string|nil
---@field StopPreview fun()
---@field IsPreviewing fun(): boolean
---@field SetPreviewStateListener fun(fn: (fun(isPreviewing: boolean))|nil)
---@field WarmUp fun()

---@type table<string, table<string, RaidFrameHighlightEntry>>
local activeByGuid = {}
---@type table<string, Frame>
local guidToFrame = {}
-- Weak-keyed reverse map; never writes custom fields onto host frames.
---@type table<Frame, string>
local frameToGuid = setmetatable({}, { __mode = "k" })
-- Incremental unit -> frame cache maintained by LibGetFrame callbacks; weak values avoid pinning frames.
---@type table<string, Frame>
local unitFrameCache = setmetatable({}, { __mode = "v" })
---@type table<Frame, string>
local frameToCachedUnit = setmetatable({}, { __mode = "k" })

local nextSeq = 0
local baseStyle = nil
local styleProvider = nil
local initialized = false
local lgfRegistered = false
local warmedUp = false
local reconcilePending = false
local frameBatchPending = false
local previewing = false
---@type any
local previewOwner = nil
---@type (fun(isPreviewing: boolean))|nil
local previewStateListener = nil
---@type (fun(isPreviewing: boolean))[]
local previewStateListeners = {}
local callbackOwner = {}

-- Reusable scratch tables for roster reconciliation and deferred FRAME_UNIT_* batching.
---@type table<string, string>
local rosterGuidMapScratch = {}
---@type string[]
local staleGuidsScratch = {}
---@type table<string, boolean>
local dirtyAddedUnits = {}
---@type table<Frame, { unit: string|nil, oldUnit: string|nil }>
local dirtyUpdatedFrames = {}
---@type table<Frame, string|false>
local dirtyRemovedFrames = {}

-- Internal subscriber lists for decoupled listeners within ui/raid_frame_highlight/.
---@type (fun(unit: string|nil))[]
local frameUnitAddedListeners = {}
---@type (fun(frame: Frame|nil, unit: string|nil, oldUnit: string|nil))[]
local frameUnitUpdateListeners = {}
---@type (fun(frame: Frame|nil, unit: string|nil))[]
local frameUnitRemovedListeners = {}
---@type (fun())[]
local rosterSyncListeners = {}
---@type (fun())[]
local combatLeaveListeners = {}
---@type (fun())[]
local styleRefreshListeners = {}

local FrameTracker = {}

---@param listeners function[]
---@param ... any
local function NotifyListeners(listeners, ...)
    for i = 1, #listeners do
        listeners[i](...)
    end
end

---@param nextState boolean
local function SetPreviewState(nextState)
    local normalized = nextState == true
    if previewing == normalized then
        return
    end
    previewing = normalized
    if previewStateListener then
        previewStateListener(previewing)
    end
    for i = 1, #previewStateListeners do
        previewStateListeners[i](previewing)
    end
end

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
    if source.frameLevelOffset ~= nil then
        target.frameLevelOffset = source.frameLevelOffset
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

---@param includeParty boolean
---@param unit string
---@param inRaid boolean|nil
---@param raidMemberCount integer|nil
---@return boolean
local function IsUnitActiveInCurrentGroup(includeParty, unit, inRaid, raidMemberCount)
    local raidActive = inRaid
    if raidActive == nil then
        raidActive = Group.IsInRaid() == true
    end
    if raidActive then
        local index = RAID_UNIT_INDEX[unit]
        if not index then
            return false
        end
        local memberCount = raidMemberCount
        if memberCount == nil then
            memberCount = Group.GetNumMembers() or 0
        end
        return index <= memberCount
    end
    return includeParty and IS_PARTY_UNIT[unit] == true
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

---@param unit string
---@param frame Frame
local function SetCachedUnitFrame(unit, frame)
    local previousUnit = frameToCachedUnit[frame]
    if previousUnit and previousUnit ~= unit and unitFrameCache[previousUnit] == frame then
        unitFrameCache[previousUnit] = nil
    end
    local previousFrame = unitFrameCache[unit]
    if previousFrame and previousFrame ~= frame and frameToCachedUnit[previousFrame] == unit then
        frameToCachedUnit[previousFrame] = nil
    end
    unitFrameCache[unit] = frame
    frameToCachedUnit[frame] = unit
end

---@param frame Frame|nil
---@param unit string|nil
local function ClearCachedFrame(frame, unit)
    if frame then
        local cachedUnit = frameToCachedUnit[frame]
        if cachedUnit then
            frameToCachedUnit[frame] = nil
            if unitFrameCache[cachedUnit] == frame then
                unitFrameCache[cachedUnit] = nil
            end
        end
    end
    if unit and (not frame or unitFrameCache[unit] == frame) then
        local previousFrame = unitFrameCache[unit]
        unitFrameCache[unit] = nil
        if previousFrame and frameToCachedUnit[previousFrame] == unit then
            frameToCachedUnit[previousFrame] = nil
        end
    end
end

local function ClearUnitFrameCache()
    Util.Wipe(unitFrameCache)
    Util.Wipe(frameToCachedUnit)
end

---@return table<string, string>
local function BuildRosterGuidMap()
    local map = rosterGuidMapScratch
    Util.Wipe(map)
    if Group.IsInRaid() then
        local count = Group.GetNumMembers()
        for index = 1, count do
            local unit = RAID_UNITS[index] or ("raid" .. index)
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
            local unit = PARTY_UNITS[index + 1]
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
        FrameHighlight.Clear(oldFrame)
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
---@param rosterMap table<string, string>|nil
local function SyncGuid(guid, unit, excludedFrame, rosterMap)
    local winner = GetWinningEntry(guid)
    if not winner then
        RemoveGuid(guid)
        return
    end

    local newFrame = nil
    if unit then
        newFrame = FrameTracker.GetUnitFrame(unit)
        if excludedFrame and newFrame == excludedFrame then
            newFrame = nil
        end
    end
    if not newFrame then
        local map = rosterMap or BuildRosterGuidMap()
        local rosterUnit = map[guid]
        if rosterUnit and rosterUnit ~= unit then
            newFrame = FrameTracker.GetUnitFrame(rosterUnit)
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
    FrameHighlight.Apply(newFrame, BuildMergedStyle(winner))
end

local function ReconcileRoster()
    reconcilePending = false
    NotifyListeners(rosterSyncListeners)
    if next(activeByGuid) == nil then
        return
    end
    local rosterMap = BuildRosterGuidMap()
    local staleCount = 0
    for guid in pairs(activeByGuid) do
        if not rosterMap[guid] then
            staleCount = staleCount + 1
            staleGuidsScratch[staleCount] = guid
        end
    end
    for i = 1, staleCount do
        local staleGuid = staleGuidsScratch[i]
        staleGuidsScratch[i] = nil
        RemoveGuid(staleGuid)
    end
    for guid in pairs(activeByGuid) do
        local unit = rosterMap[guid]
        local newFrame = unit and FrameTracker.GetUnitFrame(unit) or nil
        local oldFrame = guidToFrame[guid]
        if newFrame ~= oldFrame then
            SyncGuid(guid, unit, nil, rosterMap)
        end
    end
end

local function ScheduleRosterReconcile()
    if reconcilePending then
        return
    end
    if next(activeByGuid) == nil and #rosterSyncListeners == 0 then
        return
    end
    reconcilePending = true
    Timer.After(0, ReconcileRoster)
end

local function OnRosterChanged()
    if previewing and not Group.IsInRaid() then
        FrameTracker.StopPreview()
    end
    ScheduleRosterReconcile()
end

local function OnEnteringWorld()
    ClearUnitFrameCache()
    ScheduleRosterReconcile()
end

local function OnCombatEnter()
    if previewing then
        FrameTracker.StopPreview()
    end
end

local function OnCombatLeave()
    NotifyListeners(combatLeaveListeners)
end

---@param unit string|nil
---@param rosterMap table<string, string>|nil
local function ProcessFrameUnitAdded(unit, rosterMap)
    NotifyListeners(frameUnitAddedListeners, unit)
    if next(activeByGuid) == nil or not unit then
        return
    end
    local newGuid = Unit.GetGUID(unit)
    if newGuid and activeByGuid[newGuid] then
        SyncGuid(newGuid, unit, nil, rosterMap)
    end
end

---@param frame Frame
---@param unit string|nil
---@param oldUnit string|nil
---@param rosterMap table<string, string>|nil
local function ProcessFrameUnitUpdate(frame, unit, oldUnit, rosterMap)
    NotifyListeners(frameUnitUpdateListeners, frame, unit, oldUnit)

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
        FrameHighlight.Clear(frame)
        if activeByGuid[oldGuid] then
            SyncGuid(oldGuid, nil, nil, rosterMap)
        end
    end

    if newGuid and activeByGuid[newGuid] then
        SyncGuid(newGuid, unit, nil, rosterMap)
    end
end

---@param frame Frame
---@param unit string|nil
---@param rosterMap table<string, string>|nil
local function ProcessFrameUnitRemoved(frame, unit, rosterMap)
    NotifyListeners(frameUnitRemovedListeners, frame, unit)

    local oldGuid = frame and frameToGuid[frame] or nil
    if oldGuid then
        frameToGuid[frame] = nil
        if guidToFrame[oldGuid] == frame then
            guidToFrame[oldGuid] = nil
        end
        FrameHighlight.Clear(frame)
        if activeByGuid[oldGuid] then
            SyncGuid(oldGuid, nil, frame, rosterMap)
        end
        return
    end

    if unit and next(activeByGuid) ~= nil then
        local unitGuid = Unit.GetGUID(unit)
        if unitGuid and activeByGuid[unitGuid] then
            SyncGuid(unitGuid, unit, frame, rosterMap)
        end
    end
end

local function FlushFrameBatch()
    frameBatchPending = false
    local rosterMap = nil
    if next(activeByGuid) ~= nil then
        rosterMap = BuildRosterGuidMap()
    end

    for frame, unitOrFalse in pairs(dirtyRemovedFrames) do
        dirtyRemovedFrames[frame] = nil
        local unit = unitOrFalse ~= false and unitOrFalse or nil
        ProcessFrameUnitRemoved(frame, unit, rosterMap)
    end

    for frame, rec in pairs(dirtyUpdatedFrames) do
        dirtyUpdatedFrames[frame] = nil
        ProcessFrameUnitUpdate(frame, rec.unit, rec.oldUnit, rosterMap)
    end

    for unit in pairs(dirtyAddedUnits) do
        dirtyAddedUnits[unit] = nil
        ProcessFrameUnitAdded(unit, rosterMap)
    end
end

local function ScheduleFrameBatch()
    if frameBatchPending then
        return
    end
    frameBatchPending = true
    Timer.After(0, FlushFrameBatch)
end

---@param _ string
---@param frame Frame
---@param unit string|nil
local function OnFrameUnitAdded(_, frame, unit)
    -- Invalidate only; FRAME_UNIT_* skips LibGetFrame's priority, ignoreFrames, and Cell/ElvUI rules.
    ClearCachedFrame(frame, nil)
    if unit then
        ClearCachedFrame(nil, unit)
    end
    if frame then
        dirtyRemovedFrames[frame] = nil
    end
    if unit then
        dirtyAddedUnits[unit] = true
        ScheduleFrameBatch()
    end
end

---@param _ string
---@param frame Frame
---@param unit string|nil
---@param oldUnit string|nil
local function OnFrameUnitUpdate(_, frame, unit, oldUnit)
    ClearCachedFrame(frame, oldUnit)
    if unit and unit ~= oldUnit then
        ClearCachedFrame(nil, unit)
    end
    if frame then
        dirtyRemovedFrames[frame] = nil
        local existing = dirtyUpdatedFrames[frame]
        if existing then
            existing.unit = unit
        else
            dirtyUpdatedFrames[frame] = { unit = unit, oldUnit = oldUnit }
        end
        ScheduleFrameBatch()
    end
end

---@param _ string
---@param frame Frame
---@param unit string|nil
local function OnFrameUnitRemoved(_, frame, unit)
    ClearCachedFrame(frame, unit)
    if frame then
        dirtyUpdatedFrames[frame] = nil
        dirtyRemovedFrames[frame] = unit or false
        ScheduleFrameBatch()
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
    Group.OnRosterChanged(OnRosterChanged)
    Instance.OnEnteringWorld(OnEnteringWorld)
    Combat.OnEnter(OnCombatEnter)
    if type(Combat.OnLeave) == "function" then
        Combat.OnLeave(OnCombatLeave)
    end
end

---Warms up LibGetFrame-1.0's frame cache and callbacks ahead of the first highlight or preview.
function FrameTracker.WarmUp()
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

---Returns the visible raid/party frame matching `unit` via the incremental cache or LibGetFrame-1.0.
---@param unit string|nil
---@return Frame|nil
function FrameTracker.GetUnitFrame(unit)
    if type(unit) ~= "string" or unit == "" then
        return nil
    end
    local cached = unitFrameCache[unit]
    if cached then
        if not cached.IsVisible or cached:IsVisible() then
            return cached
        end
        ClearCachedFrame(cached, unit)
    end
    local lgf = GetLibGetFrame()
    if not lgf or type(lgf.GetUnitFrame) ~= "function" then
        return nil
    end
    local frame = lgf.GetUnitFrame(unit, LGF_OPTIONS)
    if frame then
        SetCachedUnitFrame(unit, frame)
    end
    return frame
end

---Highlights `unit` under source `key` with optional color/priority/styleOverride options.
---@param unit string
---@param key string
---@param options table|nil
---@return boolean
function FrameTracker.HighlightUnit(unit, key, options)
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
function FrameTracker.ClearUnit(unit, key)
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
function FrameTracker.ClearByKey(key)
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
                        FrameHighlight.Apply(boundFrame, BuildMergedStyle(winner))
                    end
                end
            end
        end
    end
    if key == PREVIEW_KEY then
        previewOwner = nil
        SetPreviewState(false)
    end
end

---Clears all active highlight entries and removes all active highlight overlays.
function FrameTracker.ClearAll()
    for guid in pairs(activeByGuid) do
        activeByGuid[guid] = nil
    end
    for guid in pairs(guidToFrame) do
        guidToFrame[guid] = nil
    end
    for frame in pairs(frameToGuid) do
        frameToGuid[frame] = nil
    end
    FrameHighlight.ClearAll()
    previewOwner = nil
    SetPreviewState(false)
end

---Injects a static base style table (clears any dynamic style provider). Pass nil to use renderer defaults.
---@param tbl table|nil
function FrameTracker.SetBaseStyle(tbl)
    styleProvider = nil
    baseStyle = CopyShallow(tbl)
end

---Injects a dynamic provider function returning the base style table. Pass nil to clear.
---@param fn (fun(): table|nil)|nil
function FrameTracker.SetStyleProvider(fn)
    if fn ~= nil and type(fn) ~= "function" then
        return
    end
    styleProvider = fn
end

---Hot-updates global base style across all currently bound highlight overlays while preserving per-unit colors.
function FrameTracker.RefreshAllStyles()
    for guid, frame in pairs(guidToFrame) do
        local winner = GetWinningEntry(guid)
        if winner then
            FrameHighlight.UpdateStyle(frame, BuildMergedStyle(winner))
        end
    end
    NotifyListeners(styleRefreshListeners)
end

---Returns a copy of the current default highlight color (from the global style provider or fallback defaults).
---@return { r: number, g: number, b: number }
function FrameTracker.GetDefaultColor()
    local resolved = ResolveBaseStyle()
    local color = resolved and CopyColor(resolved.color) or nil
    return color or CopyColor(DEFAULT_BASE_STYLE.color) --[[@as { r: number, g: number, b: number }]]
end

---Returns the number of units currently carrying at least one active highlight source.
---@return integer
function FrameTracker.GetActiveCount()
    local count = 0
    for _ in pairs(activeByGuid) do
        count = count + 1
    end
    return count
end

---Returns whether raid-frame highlight preview mode is currently active (optionally scoped to `owner`).
---@param owner any
---@return boolean
function FrameTracker.IsPreviewing(owner)
    if not previewing then
        return false
    end
    if owner ~= nil then
        return previewOwner == owner
    end
    return true
end

---Registers a listener notified whenever preview state changes (including combat/leave-raid auto-stop).
---@param fn (fun(isPreviewing: boolean))|nil
function FrameTracker.SetPreviewStateListener(fn)
    if fn ~= nil and type(fn) ~= "function" then
        return
    end
    previewStateListener = fn
end

---Adds a listener notified whenever preview state changes; returns an unsubscribe function.
---@param fn fun(isPreviewing: boolean)
---@return fun()
function FrameTracker.AddPreviewStateListener(fn)
    assert(type(fn) == "function", "Preview state listener must be a function")
    previewStateListeners[#previewStateListeners + 1] = fn
    return function()
        for i = #previewStateListeners, 1, -1 do
            if previewStateListeners[i] == fn then
                table.remove(previewStateListeners, i)
                break
            end
        end
    end
end

---Stops an active raid-frame highlight preview and clears preview highlights.
---When `owner` is given, only stops if that owner started the active preview.
---@param owner any
function FrameTracker.StopPreview(owner)
    if not previewing then
        return
    end
    if owner ~= nil and previewOwner ~= owner then
        return
    end
    FrameTracker.ClearByKey(PREVIEW_KEY)
end

---Updates the override color of an active preview in place (pass nil to revert to the global default color).
---@param color { r: number, g: number, b: number }|nil
---@param owner any
function FrameTracker.UpdatePreviewColor(color, owner)
    if not previewing then
        return
    end
    if owner ~= nil and previewOwner ~= owner then
        return
    end
    local copied = CopyColor(color)
    for _, entries in pairs(activeByGuid) do
        local entry = entries[PREVIEW_KEY]
        if entry then
            entry.color = copied and CopyColor(copied) or nil
        end
    end
    FrameTracker.RefreshAllStyles()
end

---Starts raid-frame highlight preview on 3 to 5 randomly chosen visible raid members.
---@param options { color?: { r: number, g: number, b: number }|nil, owner?: any }|nil
---@return boolean isPreviewing
---@return string|nil errorMessage
function FrameTracker.StartPreview(options)
    EnsureInitialized()
    if previewing then
        FrameTracker.ClearByKey(PREVIEW_KEY)
    end
    if not Group.IsInRaid() then
        return false, L.BOSS_ALERT_RAID_FRAME_HIGHLIGHT_PREVIEW_NOT_IN_RAID
    end

    local candidates = {}
    local memberCount = Group.GetNumMembers()
    for index = 1, memberCount do
        local unit = "raid" .. index
        local frame = FrameTracker.GetUnitFrame(unit)
        if frame and frame.IsVisible and frame:IsVisible() then
            candidates[#candidates + 1] = unit
        end
    end
    if #candidates == 0 then
        return false, L.BOSS_ALERT_RAID_FRAME_HIGHLIGHT_PREVIEW_NO_FRAMES
    end

    local color = type(options) == "table" and CopyColor(options.color) or nil
    local owner = type(options) == "table" and options.owner or nil

    for i = #candidates, 2, -1 do
        local j = math.random(1, i)
        candidates[i], candidates[j] = candidates[j], candidates[i]
    end
    local targetCount = math.min(math.random(PREVIEW_MIN_COUNT, PREVIEW_MAX_COUNT), #candidates)
    local highlighted = 0
    for i = 1, targetCount do
        if
            FrameTracker.HighlightUnit(candidates[i], PREVIEW_KEY, {
                color = color,
                priority = PREVIEW_PRIORITY,
            })
        then
            highlighted = highlighted + 1
        end
    end
    if highlighted == 0 then
        return false, L.BOSS_ALERT_RAID_FRAME_HIGHLIGHT_PREVIEW_NO_FRAMES
    end

    previewOwner = owner
    SetPreviewState(true)
    return true, nil
end

---Toggles raid-frame highlight preview on or off.
---@param options { color?: { r: number, g: number, b: number }|nil, owner?: any }|nil
---@return boolean isPreviewing
---@return string|nil errorMessage
function FrameTracker.TogglePreview(options)
    local owner = type(options) == "table" and options.owner or nil
    if previewing and (owner == nil or previewOwner == owner) then
        FrameTracker.StopPreview()
        return false, nil
    end
    return FrameTracker.StartPreview(options)
end

---Builds a decoupled handler table for settings panels to drive style refresh and preview.
---@return RaidFrameHighlightSettingsHandler
function FrameTracker.CreateSettingsHandler()
    return {
        OnStyleChanged = function()
            FrameTracker.RefreshAllStyles()
        end,
        TogglePreview = function()
            return FrameTracker.TogglePreview()
        end,
        StopPreview = function()
            FrameTracker.StopPreview()
        end,
        IsPreviewing = function()
            return FrameTracker.IsPreviewing()
        end,
        SetPreviewStateListener = function(fn)
            FrameTracker.SetPreviewStateListener(fn)
        end,
        WarmUp = function()
            FrameTracker.WarmUp()
        end,
    }
end

local Internal = {
    DEFAULT_BASE_STYLE = DEFAULT_BASE_STYLE,
    RAID_UNITS = RAID_UNITS,
    PARTY_UNITS = PARTY_UNITS,
    CopyColor = CopyColor,
    ParseHighlightOptions = ParseHighlightOptions,
    ResolveBaseStyle = ResolveBaseStyle,
    MergeStyleFields = MergeStyleFields,
    IsUnitActiveInCurrentGroup = IsUnitActiveInCurrentGroup,
    EnsureInitialized = EnsureInitialized,
    FrameTracker = FrameTracker,
    OnFrameUnitAdded = function(fn)
        frameUnitAddedListeners[#frameUnitAddedListeners + 1] = fn
    end,
    OnFrameUnitUpdate = function(fn)
        frameUnitUpdateListeners[#frameUnitUpdateListeners + 1] = fn
    end,
    OnFrameUnitRemoved = function(fn)
        frameUnitRemovedListeners[#frameUnitRemovedListeners + 1] = fn
    end,
    OnRosterSync = function(fn)
        rosterSyncListeners[#rosterSyncListeners + 1] = fn
    end,
    OnCombatLeave = function(fn)
        combatLeaveListeners[#combatLeaveListeners + 1] = fn
    end,
    OnStyleRefresh = function(fn)
        styleRefreshListeners[#styleRefreshListeners + 1] = fn
    end,
}

ns._RaidFrameHighlightInternal = Internal
