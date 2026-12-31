-- Tactical Note unified diagnostics engine: extensible rule pipeline for note errors, warnings, and notices.
local _, ns = ...
local L = ns.L
local EncounterPhases = ns.EncounterPhases
local TacticalNote = ns.Modules.Get("TacticalNote")
local Internals = ns.Modules.Internals("TacticalNote")
local Comments = Internals.Comments
local Placeholders = Internals.Placeholders
local TimeBlock = Internals.TimeBlock

local Diagnostics = {}
Internals.Diagnostics = Diagnostics

---@alias TacticalNoteDiagnosticSeverity "error"|"warning"|"info"

---@class TacticalNoteDiagnostic
---@field severity TacticalNoteDiagnosticSeverity
---@field code string
---@field line integer|nil
---@field byteStart integer|nil
---@field byteEnd integer|nil
---@field token string|nil
---@field message string

---@class TacticalNoteDiagnosticContext
---@field rawText string
---@field lines string[]
---@field lineStarts integer[]
---@field encounterID integer|nil
---@field placeholderMap TacticalNotePlaceholderMap
---@field hasRoster boolean
---@field isPlayerInRoster (fun(playerName: string): boolean)|nil

---@class TacticalNoteDiagnosticReport
---@field items TacticalNoteDiagnostic[]
---@field errorCount integer
---@field warningCount integer
---@field infoCount integer

---@alias TacticalNoteDiagnosticRule fun(ctx: TacticalNoteDiagnosticContext, out: TacticalNoteDiagnostic[])

local SEVERITY_RANK = {
    error = 1,
    warning = 2,
    info = 3,
}

---@type { name: string, fn: TacticalNoteDiagnosticRule }[]
local registeredRules = {}

---@param rawText string
---@return string[] lines, integer[] lineStarts
local function SplitLinesWithOffsets(rawText)
    local lines = {}
    local lineStarts = {}
    local source = type(rawText) == "string" and rawText or ""
    local start = 1
    while true do
        local pos = source:find("\n", start, true)
        lineStarts[#lineStarts + 1] = start - 1
        if not pos then
            lines[#lines + 1] = source:sub(start)
            break
        end
        lines[#lines + 1] = source:sub(start, pos - 1)
        start = pos + 1
    end
    return lines, lineStarts
end

---Built-in rule: flags attempts to redefine built-in tags (`@tank = ...`) as errors.
---@param ctx TacticalNoteDiagnosticContext
---@param out TacticalNoteDiagnostic[]
local function RuleBuiltinRedefinition(ctx, out)
    for lineIndex, line in ipairs(ctx.lines) do
        local code = Comments.StripLine(line)
        if code ~= "" then
            local tagStart, name = code:match("^[ \t]*()@([^ \t=\r]+)[ \t]*=")
            if name and Placeholders.IsBuiltinTag(name) then
                local token = "@" .. name
                local byteStart = ctx.lineStarts[lineIndex] + tagStart - 1
                out[#out + 1] = {
                    severity = "error",
                    code = "BUILTIN_REDEFINITION",
                    line = lineIndex,
                    byteStart = byteStart,
                    byteEnd = byteStart + #token,
                    token = token,
                    message = string.format(L.TACTICAL_NOTE_DIAG_BUILTIN_REDEF, lineIndex, token),
                }
            end
        end
    end
end

---Built-in rule: flags unassigned placeholders (always) and out-of-raid placeholder mappings (when in group).
---@param ctx TacticalNoteDiagnosticContext
---@param out TacticalNoteDiagnostic[]
local function RulePlaceholderDefinitions(ctx, out)
    local lastDefByKey = {}
    for lineIndex, line in ipairs(ctx.lines) do
        local parsed = Placeholders.ParseMappingLine(line)
        if parsed then
            lastDefByKey[parsed.key] = {
                lineIndex = lineIndex,
                line = line,
                parsed = parsed,
            }
        end
    end

    for _, def in ipairs(ctx.placeholderMap.ordered) do
        local info = lastDefByKey[def.key]
        if info then
            local lineStart = ctx.lineStarts[info.lineIndex]
            local token = "@" .. def.name
            local byteStart = lineStart + info.parsed.tagStart - 1
            if #def.players == 0 then
                out[#out + 1] = {
                    severity = "warning",
                    code = "UNASSIGNED_PLACEHOLDER",
                    line = info.lineIndex,
                    byteStart = byteStart,
                    byteEnd = byteStart + #token,
                    token = token,
                    message = string.format(L.TACTICAL_NOTE_DIAG_UNASSIGNED, info.lineIndex, token),
                }
            elseif ctx.hasRoster and ctx.isPlayerInRoster then
                local presentCount = 0
                local missing = {}
                local seenMissing = {}
                local code = Comments.StripLine(info.line)
                local pos = info.parsed.rhsStart
                local len = #code
                while pos <= len do
                    local wsEnd = code:match("^[ \t\r]*()", pos) or pos
                    local tokenEnd = code:match("^[^ \t\r]+()", wsEnd)
                    if not tokenEnd then
                        break
                    end
                    local playerName = code:sub(wsEnd, tokenEnd - 1)
                    if ctx.isPlayerInRoster(playerName) then
                        presentCount = presentCount + 1
                    else
                        local lower = playerName:lower()
                        if not seenMissing[lower] then
                            seenMissing[lower] = true
                            missing[#missing + 1] = {
                                name = playerName,
                                byteStart = lineStart + wsEnd - 1,
                                byteEnd = lineStart + tokenEnd - 1,
                            }
                        end
                    end
                    pos = tokenEnd
                end

                if presentCount == 0 then
                    out[#out + 1] = {
                        severity = "warning",
                        code = "OUT_OF_RAID_PLACEHOLDER",
                        line = info.lineIndex,
                        byteStart = byteStart,
                        byteEnd = byteStart + #token,
                        token = token,
                        message = string.format(L.TACTICAL_NOTE_DIAG_PLACEHOLDER_OFFLINE, info.lineIndex, token),
                    }
                else
                    for _, entry in ipairs(missing) do
                        out[#out + 1] = {
                            severity = "warning",
                            code = "OUT_OF_RAID_PLAYER",
                            line = info.lineIndex,
                            byteStart = entry.byteStart,
                            byteEnd = entry.byteEnd,
                            token = entry.name,
                            message = string.format(L.TACTICAL_NOTE_DIAG_PLAYER_OFFLINE, info.lineIndex, entry.name),
                        }
                    end
                end
            end
        end
    end
end

---Built-in rule: flags unrecognized `@`-tags on `{time:...}` lines when in a group/raid (deduplicated per tag).
---@param ctx TacticalNoteDiagnosticContext
---@param out TacticalNoteDiagnostic[]
local function RuleAudienceTags(ctx, out)
    if not ctx.hasRoster or not ctx.isPlayerInRoster then
        return
    end

    local seenUnknown = {}
    for lineIndex, line in ipairs(ctx.lines) do
        local code = Comments.StripLine(line)
        if code ~= "" then
            local innerStart = code:match("^%s*{[Tt][Ii][Mm][Ee]:()")
            if innerStart then
                local closePos = code:find("}", innerStart, true)
                if closePos then
                    local lineStart = ctx.lineStarts[lineIndex]
                    local pos = closePos + 1
                    local len = #code
                    while pos <= len do
                        local wsEnd = code:match("^[ \t]*()", pos) or pos
                        local tokenEnd = code:match("^[^ \t\r]+()", wsEnd)
                        if not tokenEnd then
                            break
                        end
                        local token = code:sub(wsEnd, tokenEnd - 1)
                        if token:sub(1, 1) == "@" and #token > 1 then
                            local tagName = token:sub(2)
                            if
                                not Placeholders.IsBuiltinTag(tagName)
                                and not Placeholders.Resolve(ctx.placeholderMap, tagName)
                                and not ctx.isPlayerInRoster(tagName)
                            then
                                local lower = tagName:lower()
                                if not seenUnknown[lower] then
                                    seenUnknown[lower] = true
                                    out[#out + 1] = {
                                        severity = "warning",
                                        code = "UNRECOGNIZED_TAG",
                                        line = lineIndex,
                                        byteStart = lineStart + wsEnd - 1,
                                        byteEnd = lineStart + tokenEnd - 1,
                                        token = token,
                                        message = string.format(
                                            L.TACTICAL_NOTE_DIAG_UNRECOGNIZED_TAG,
                                            lineIndex,
                                            token
                                        ),
                                    }
                                end
                            end
                        end
                        pos = tokenEnd
                    end
                end
            end
        end
    end
end

---Built-in rule: validates `{time:...}` blocks and encounter phase tags.
---@param ctx TacticalNoteDiagnosticContext
---@param out TacticalNoteDiagnostic[]
local function RuleTimeBlocks(ctx, out)
    local seenPhaseCodes = {}
    local supportedListText = nil
    if type(ctx.encounterID) == "number" and EncounterPhases.HasRules(ctx.encounterID) then
        local phases = EncounterPhases.GetPhases(ctx.encounterID)
        if phases then
            supportedListText = table.concat(phases, ", ")
        end
    end

    for lineIndex, line in ipairs(ctx.lines) do
        local parsed = TimeBlock.ParseLine(line, ctx.encounterID)
        if parsed then
            local lineStart = ctx.lineStarts[lineIndex]
            if parsed.unclosed then
                local code = Comments.StripLine(line)
                out[#out + 1] = {
                    severity = "error",
                    code = "UNCLOSED_TIME",
                    line = lineIndex,
                    byteStart = lineStart + parsed.openStart - 1,
                    byteEnd = lineStart + #code,
                    token = parsed.openTag,
                    message = string.format(L.TACTICAL_NOTE_DIAG_UNCLOSED_TIME, lineIndex),
                }
            else
                for _, param in ipairs(parsed.params) do
                    if not param.valid and param.errorCode then
                        local byteStart = lineStart + (param.core ~= "" and param.coreStart or param.rawStart) - 1
                        local byteEnd = param.core ~= "" and (lineStart + param.coreEnd) or byteStart
                        local token = param.core ~= "" and param.core or ","

                        if param.errorCode == "UNSUPPORTED_PHASE" then
                            local key = "UNSUPPORTED:" .. param.phaseId
                            if not seenPhaseCodes[key] then
                                seenPhaseCodes[key] = true
                                out[#out + 1] = {
                                    severity = "error",
                                    code = "UNSUPPORTED_PHASE",
                                    line = lineIndex,
                                    byteStart = byteStart,
                                    byteEnd = byteEnd,
                                    token = param.core,
                                    message = string.format(
                                        L.TACTICAL_NOTE_DIAG_UNSUPPORTED_PHASE,
                                        lineIndex,
                                        param.phaseId,
                                        supportedListText or ""
                                    ),
                                }
                            end
                        elseif param.errorCode == "UNREGISTERED_ENCOUNTER_PHASE" then
                            local key = "UNREGISTERED:" .. param.phaseId
                            if not seenPhaseCodes[key] then
                                seenPhaseCodes[key] = true
                                out[#out + 1] = {
                                    severity = "warning",
                                    code = "UNREGISTERED_ENCOUNTER_PHASE",
                                    line = lineIndex,
                                    byteStart = byteStart,
                                    byteEnd = byteEnd,
                                    token = param.core,
                                    message = string.format(
                                        L.TACTICAL_NOTE_DIAG_UNREGISTERED_PHASE,
                                        lineIndex,
                                        param.phaseId
                                    ),
                                }
                            end
                        elseif param.errorCode == "MISSING_TIME" then
                            out[#out + 1] = {
                                severity = "error",
                                code = "MISSING_TIME",
                                line = lineIndex,
                                byteStart = param.core ~= "" and byteStart or (lineStart + parsed.openStart - 1),
                                byteEnd = param.core ~= "" and byteEnd or (lineStart + parsed.closePos),
                                token = param.core ~= "" and param.core or parsed.openTag,
                                message = string.format(L.TACTICAL_NOTE_DIAG_MISSING_TIME, lineIndex),
                            }
                        elseif param.errorCode == "INVALID_TIME" then
                            out[#out + 1] = {
                                severity = "error",
                                code = "INVALID_TIME",
                                line = lineIndex,
                                byteStart = byteStart,
                                byteEnd = byteEnd,
                                token = token,
                                message = string.format(L.TACTICAL_NOTE_DIAG_INVALID_TIME, lineIndex, token),
                            }
                        elseif param.errorCode == "DUPLICATE_TIME" then
                            out[#out + 1] = {
                                severity = "error",
                                code = "DUPLICATE_TIME",
                                line = lineIndex,
                                byteStart = byteStart,
                                byteEnd = byteEnd,
                                token = token,
                                message = string.format(L.TACTICAL_NOTE_DIAG_DUPLICATE_TIME, lineIndex, token),
                            }
                        elseif param.errorCode == "DUPLICATE_PHASE" then
                            out[#out + 1] = {
                                severity = "error",
                                code = "DUPLICATE_PHASE",
                                line = lineIndex,
                                byteStart = byteStart,
                                byteEnd = byteEnd,
                                token = token,
                                message = string.format(L.TACTICAL_NOTE_DIAG_DUPLICATE_PHASE, lineIndex, token),
                            }
                        elseif param.errorCode == "DUPLICATE_LEAD" then
                            out[#out + 1] = {
                                severity = "error",
                                code = "DUPLICATE_LEAD",
                                line = lineIndex,
                                byteStart = byteStart,
                                byteEnd = byteEnd,
                                token = token,
                                message = string.format(L.TACTICAL_NOTE_DIAG_DUPLICATE_LEAD, lineIndex, token),
                            }
                        elseif param.errorCode == "INVALID_LEAD" then
                            out[#out + 1] = {
                                severity = "error",
                                code = "INVALID_LEAD",
                                line = lineIndex,
                                byteStart = byteStart,
                                byteEnd = byteEnd,
                                token = token,
                                message = string.format(
                                    L.TACTICAL_NOTE_DIAG_INVALID_LEAD,
                                    lineIndex,
                                    token,
                                    TacticalNote.LEAD_TIME_MIN,
                                    TacticalNote.LEAD_TIME_MAX
                                ),
                            }
                        elseif param.errorCode == "DUPLICATE_COUNTDOWN" then
                            out[#out + 1] = {
                                severity = "error",
                                code = "DUPLICATE_COUNTDOWN",
                                line = lineIndex,
                                byteStart = byteStart,
                                byteEnd = byteEnd,
                                token = token,
                                message = string.format(L.TACTICAL_NOTE_DIAG_DUPLICATE_COUNTDOWN, lineIndex, token),
                            }
                        elseif param.errorCode == "INVALID_COUNTDOWN" then
                            out[#out + 1] = {
                                severity = "error",
                                code = "INVALID_COUNTDOWN",
                                line = lineIndex,
                                byteStart = byteStart,
                                byteEnd = byteEnd,
                                token = token,
                                message = string.format(L.TACTICAL_NOTE_DIAG_INVALID_COUNTDOWN, lineIndex, token),
                            }
                        else
                            out[#out + 1] = {
                                severity = "error",
                                code = "UNKNOWN_PARAM",
                                line = lineIndex,
                                byteStart = byteStart,
                                byteEnd = byteEnd,
                                token = token,
                                message = string.format(L.TACTICAL_NOTE_DIAG_UNKNOWN_PARAM, lineIndex, token),
                            }
                        end
                    end
                end
            end
        end
    end
end

local BUILTIN_RULES = {
    RuleTimeBlocks,
    RuleBuiltinRedefinition,
    RulePlaceholderDefinitions,
    RuleAudienceTags,
}

---Registers an additional diagnostic rule by unique name (replaces existing rule with same name).
---@param name string
---@param fn TacticalNoteDiagnosticRule
function Diagnostics.RegisterRule(name, fn)
    assert(type(name) == "string" and name ~= "", "Bad rule name")
    assert(type(fn) == "function", "Bad rule function")
    for _, entry in ipairs(registeredRules) do
        if entry.name == name then
            entry.fn = fn
            return
        end
    end
    registeredRules[#registeredRules + 1] = { name = name, fn = fn }
end

---Removes a previously registered diagnostic rule by name.
---@param name string
function Diagnostics.UnregisterRule(name)
    for index, entry in ipairs(registeredRules) do
        if entry.name == name then
            table.remove(registeredRules, index)
            return
        end
    end
end

---@class TacticalNoteDiagnosticOptions
---@field encounterID integer|nil
---@field hasRoster boolean|nil
---@field isPlayerInRoster (fun(playerName: string): boolean)|nil
---@field extraNotices TacticalNoteDiagnostic[]|nil

---Collects and sorts all diagnostics for `rawText` across built-in rules, registered rules, and optional notices.
---@param rawText string|nil
---@param opts TacticalNoteDiagnosticOptions|nil
---@return TacticalNoteDiagnosticReport
function Diagnostics.Collect(rawText, opts)
    opts = opts or {}
    local source = type(rawText) == "string" and rawText or ""
    local lines, lineStarts = SplitLinesWithOffsets(source)
    local placeholderMap = Placeholders.ParseNote(source)

    ---@type TacticalNoteDiagnosticContext
    local ctx = {
        rawText = source,
        lines = lines,
        lineStarts = lineStarts,
        encounterID = opts.encounterID,
        placeholderMap = placeholderMap,
        hasRoster = opts.hasRoster == true,
        isPlayerInRoster = opts.isPlayerInRoster,
    }

    local rawItems = {}
    for _, rule in ipairs(BUILTIN_RULES) do
        rule(ctx, rawItems)
    end
    for _, entry in ipairs(registeredRules) do
        entry.fn(ctx, rawItems)
    end
    if type(opts.extraNotices) == "table" then
        for _, notice in ipairs(opts.extraNotices) do
            rawItems[#rawItems + 1] = notice
        end
    end

    local indexed = {}
    local errorCount = 0
    local warningCount = 0
    local infoCount = 0
    for order, item in ipairs(rawItems) do
        if item.severity == "error" then
            errorCount = errorCount + 1
        elseif item.severity == "warning" then
            warningCount = warningCount + 1
        else
            infoCount = infoCount + 1
        end
        indexed[order] = { order = order, item = item }
    end

    table.sort(indexed, function(a, b)
        local rankA = SEVERITY_RANK[a.item.severity] or 99
        local rankB = SEVERITY_RANK[b.item.severity] or 99
        if rankA ~= rankB then
            return rankA < rankB
        end
        local lineA = a.item.line or math.huge
        local lineB = b.item.line or math.huge
        if lineA ~= lineB then
            return lineA < lineB
        end
        local byteA = a.item.byteStart or math.huge
        local byteB = b.item.byteStart or math.huge
        if byteA ~= byteB then
            return byteA < byteB
        end
        return a.order < b.order
    end)

    local items = {}
    for index = 1, #indexed do
        items[index] = indexed[index].item
    end

    return {
        items = items,
        errorCount = errorCount,
        warningCount = warningCount,
        infoCount = infoCount,
    }
end
