-- Tactical Note scrolling preview timeline model: phase-aware filtering, merging, and visible-row slicing.
local _, ns = ...

local TacticalNote = ns.Modules.Get("TacticalNote")
local Internals = ns.Modules.Internals("TacticalNote")

local PreviewTimeline = {}
Internals.PreviewTimeline = PreviewTimeline

local SOURCE_ORDER = {
    raid = 1,
    personal = 2,
}

---@class TacticalNotePreviewGroup
---@field prefix string
---@field source TacticalNotePreviewSource
---@field events TacticalNoteAlertEvent[]

---@class TacticalNotePreviewTimelineOptions
---@field graceSeconds number|nil

---@class TacticalNotePreviewTemplate
---@field key string
---@field source TacticalNotePreviewSource
---@field sourceOrder integer
---@field line integer
---@field eventIndex integer
---@field seconds number
---@field leadSeconds number
---@field phaseId string|nil
---@field persistPhase boolean
---@field isMine boolean
---@field fullText string
---@field matchedText string|nil

---@class TacticalNotePreviewActiveEntry
---@field key string
---@field source TacticalNotePreviewSource
---@field sourceOrder integer
---@field line integer
---@field eventIndex integer
---@field expiresAt number
---@field leadSeconds number
---@field graceSeconds number
---@field phaseId string|nil
---@field persistPhase boolean
---@field isMine boolean
---@field fullText string
---@field matchedText string|nil

---@class TacticalNotePreviewTimeline
---@field ActivateGlobal fun(self: TacticalNotePreviewTimeline, pull: EncounterPull)
---@field EnterPhase fun(self: TacticalNotePreviewTimeline, phaseId: string, phase: EncounterPhase)
---@field LeavePhase fun(self: TacticalNotePreviewTimeline, phaseId: string)
---@field BuildVisibleRows fun(self: TacticalNotePreviewTimeline, now: number, maxLines: integer, onlyMine: boolean):
---    TacticalNotePreviewRow[], number|nil

---@param a TacticalNotePreviewActiveEntry
---@param b TacticalNotePreviewActiveEntry
---@return boolean
local function CompareActiveEntries(a, b)
    if a.expiresAt ~= b.expiresAt then
        return a.expiresAt < b.expiresAt
    end
    if a.sourceOrder ~= b.sourceOrder then
        return a.sourceOrder < b.sourceOrder
    end
    if a.line ~= b.line then
        return a.line < b.line
    end
    return a.eventIndex < b.eventIndex
end

---@param a TacticalNotePreviewTemplate
---@param b TacticalNotePreviewTemplate
---@return boolean
local function CompareTemplates(a, b)
    if a.seconds ~= b.seconds then
        return a.seconds < b.seconds
    end
    if a.sourceOrder ~= b.sourceOrder then
        return a.sourceOrder < b.sourceOrder
    end
    if a.line ~= b.line then
        return a.line < b.line
    end
    return a.eventIndex < b.eventIndex
end

---@param groups TacticalNotePreviewGroup[]|nil
---@return TacticalNotePreviewTemplate[] globalTemplates
---@return table<string, TacticalNotePreviewTemplate[]> phaseTemplates
local function CollectTemplates(groups)
    ---@type TacticalNotePreviewTemplate[]
    local globalTemplates = {}
    ---@type table<string, TacticalNotePreviewTemplate[]>
    local phaseTemplates = {}

    for _, group in ipairs(groups or {}) do
        local source = group.source == TacticalNote.KIND_PERSONAL and TacticalNote.KIND_PERSONAL
            or TacticalNote.KIND_RAID
        local sourceOrder = SOURCE_ORDER[source] or 1
        local prefix = group.prefix or source

        for eventIndex, event in ipairs(group.events or {}) do
            local fullText = event.fullText or event.text or ""
            local validSeconds = type(event.seconds) == "number" and event.seconds > 0
            if fullText ~= "" and validSeconds then
                local isMine = event.isMine == true
                local matchedText = isMine and (event.matchedText or event.text or fullText) or nil
                local leadSeconds = (type(event.leadSeconds) == "number" and event.leadSeconds >= 0)
                        and event.leadSeconds
                    or 0
                ---@type TacticalNotePreviewTemplate
                local tpl = {
                    key = prefix .. ":" .. tostring(eventIndex),
                    source = source,
                    sourceOrder = sourceOrder,
                    line = event.line or eventIndex,
                    eventIndex = eventIndex,
                    seconds = event.seconds,
                    leadSeconds = leadSeconds,
                    phaseId = event.phaseId,
                    persistPhase = event.persistPhase == true,
                    isMine = isMine,
                    fullText = fullText,
                    matchedText = matchedText,
                }
                if tpl.phaseId == nil then
                    globalTemplates[#globalTemplates + 1] = tpl
                else
                    local bucket = phaseTemplates[tpl.phaseId]
                    if not bucket then
                        bucket = {}
                        phaseTemplates[tpl.phaseId] = bucket
                    end
                    bucket[#bucket + 1] = tpl
                end
            end
        end
    end

    return globalTemplates, phaseTemplates
end

---@param tpl TacticalNotePreviewTemplate
---@param expiresAt number
---@param graceSeconds number
---@return TacticalNotePreviewActiveEntry
local function InstantiateEntry(tpl, expiresAt, graceSeconds)
    return {
        key = tpl.key,
        source = tpl.source,
        sourceOrder = tpl.sourceOrder,
        line = tpl.line,
        eventIndex = tpl.eventIndex,
        expiresAt = expiresAt,
        leadSeconds = tpl.leadSeconds,
        graceSeconds = graceSeconds,
        phaseId = tpl.phaseId,
        persistPhase = tpl.persistPhase,
        isMine = tpl.isMine,
        fullText = tpl.fullText,
        matchedText = tpl.matchedText,
    }
end

---Creates a pure timeline model for one combat or simulation session.
---Contract: within a single session, any phaseId is entered at most once.
---@param groups TacticalNotePreviewGroup[]
---@param opts TacticalNotePreviewTimelineOptions|nil
---@return TacticalNotePreviewTimeline
function PreviewTimeline.New(groups, opts)
    opts = opts or {}
    local graceSeconds = type(opts.graceSeconds) == "number" and opts.graceSeconds >= 0 and opts.graceSeconds
        or TacticalNote.DEFAULT_PREVIEW_GRACE_SECONDS

    local globalTemplates, phaseTemplates = CollectTemplates(groups)
    ---@type TacticalNotePreviewActiveEntry[]
    local activeEntries = {}
    local globalActivated = false
    ---@type table<string, boolean>
    local enteredPhases = {}

    ---@type TacticalNotePreviewTimeline
    local instance = {}

    instance.ActivateGlobal = function(_, pull)
        if globalActivated then
            return
        end
        globalActivated = true
        for _, tpl in ipairs(globalTemplates) do
            activeEntries[#activeEntries + 1] = InstantiateEntry(tpl, pull:ToWallTime(tpl.seconds), graceSeconds)
        end
    end

    instance.EnterPhase = function(_, phaseId, phase)
        if enteredPhases[phaseId] then
            return
        end
        enteredPhases[phaseId] = true
        local bucket = phaseTemplates[phaseId]
        if not bucket then
            return
        end
        for _, tpl in ipairs(bucket) do
            activeEntries[#activeEntries + 1] = InstantiateEntry(tpl, phase:ToWallTime(tpl.seconds), graceSeconds)
        end
    end

    instance.LeavePhase = function(_, phaseId)
        local writeIdx = 1
        for readIdx = 1, #activeEntries do
            local entry = activeEntries[readIdx]
            if not (entry.phaseId == phaseId and not entry.persistPhase) then
                activeEntries[writeIdx] = entry
                writeIdx = writeIdx + 1
            end
        end
        for clearIdx = writeIdx, #activeEntries do
            activeEntries[clearIdx] = nil
        end
    end

    instance.BuildVisibleRows = function(_, now, maxLines, onlyMine)
        local limit = type(maxLines) == "number" and maxLines >= 1 and math.floor(maxLines) or 0
        if limit == 0 then
            return {}, nil
        end

        -- Prune entries past their grace period and collect eligible candidates.
        local writeIdx = 1
        local candidates = {}
        for readIdx = 1, #activeEntries do
            local entry = activeEntries[readIdx]
            if now < entry.expiresAt + entry.graceSeconds then
                activeEntries[writeIdx] = entry
                writeIdx = writeIdx + 1
                if not onlyMine or entry.isMine then
                    candidates[#candidates + 1] = entry
                end
            end
        end
        for clearIdx = writeIdx, #activeEntries do
            activeEntries[clearIdx] = nil
        end

        if #candidates == 0 then
            return {}, nil
        end

        table.sort(candidates, CompareActiveEntries)

        local count = math.min(limit, #candidates)
        ---@type TacticalNotePreviewRow[]
        local rows = {}
        local nextExpireAt = nil
        for index = 1, count do
            local entry = candidates[index]
            local expireAt = entry.expiresAt + entry.graceSeconds
            if nextExpireAt == nil or expireAt < nextExpireAt then
                nextExpireAt = expireAt
            end
            rows[index] = {
                key = entry.key,
                source = entry.source,
                isMine = entry.isMine,
                text = onlyMine and (entry.matchedText or entry.fullText) or entry.fullText,
                expiresAt = entry.expiresAt,
                previewRemaining = nil,
                leadSeconds = entry.leadSeconds,
                graceSeconds = entry.graceSeconds,
            }
        end

        return rows, nextExpireAt
    end

    return instance
end

---Builds static pre-pull preview rows (t = 0) for global and `initialPhaseId` events.
---@param groups TacticalNotePreviewGroup[]
---@param initialPhaseId string|nil
---@param maxLines integer
---@param onlyMine boolean
---@param opts TacticalNotePreviewTimelineOptions|nil
---@return TacticalNotePreviewRow[]
function PreviewTimeline.BuildStaticRows(groups, initialPhaseId, maxLines, onlyMine, opts)
    local limit = type(maxLines) == "number" and maxLines >= 1 and math.floor(maxLines) or 0
    if limit == 0 then
        return {}
    end

    opts = opts or {}
    local graceSeconds = type(opts.graceSeconds) == "number" and opts.graceSeconds >= 0 and opts.graceSeconds
        or TacticalNote.DEFAULT_PREVIEW_GRACE_SECONDS

    local globalTemplates, phaseTemplates = CollectTemplates(groups)
    local candidates = {}

    for index = 1, #globalTemplates do
        local tpl = globalTemplates[index]
        if not onlyMine or tpl.isMine then
            candidates[#candidates + 1] = tpl
        end
    end

    local phaseBucket = initialPhaseId and phaseTemplates[initialPhaseId] or nil
    if phaseBucket then
        for index = 1, #phaseBucket do
            local tpl = phaseBucket[index]
            if not onlyMine or tpl.isMine then
                candidates[#candidates + 1] = tpl
            end
        end
    end

    if #candidates == 0 then
        return {}
    end

    table.sort(candidates, CompareTemplates)

    local count = math.min(limit, #candidates)
    ---@type TacticalNotePreviewRow[]
    local rows = {}
    for index = 1, count do
        local tpl = candidates[index]
        rows[index] = {
            key = tpl.key,
            source = tpl.source,
            isMine = tpl.isMine,
            text = onlyMine and (tpl.matchedText or tpl.fullText) or tpl.fullText,
            expiresAt = nil,
            previewRemaining = tpl.seconds,
            leadSeconds = tpl.leadSeconds,
            graceSeconds = graceSeconds,
        }
    end

    return rows
end
