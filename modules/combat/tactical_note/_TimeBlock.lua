-- Tactical Note `{time:...}` block parser and validator shared by syntax highlighting and diagnostics.
local _, ns = ...
local EncounterPhases = ns.EncounterPhases
local TacticalNote = ns.Modules.Get("TacticalNote")
local Internals = ns.Modules.Internals("TacticalNote")

local TimeBlock = {}
Internals.TimeBlock = TimeBlock

local CHINESE_COMMA = "\239\188\140"

---@alias TacticalNoteTimeParamKind "time"|"phase"|"lead"|"countdown"|"empty"|"unknown"
---@alias TacticalNoteTimeErrorCode
---| "MISSING_TIME"
---| "INVALID_TIME"
---| "DUPLICATE_TIME"
---| "DUPLICATE_PHASE"
---| "DUPLICATE_LEAD"
---| "INVALID_LEAD"
---| "DUPLICATE_COUNTDOWN"
---| "INVALID_COUNTDOWN"
---| "UNKNOWN_PARAM"
---| "UNSUPPORTED_PHASE"
---| "UNREGISTERED_ENCOUNTER_PHASE"

---@class TacticalNoteTimeParam
---@field index integer
---@field raw string
---@field leadSpaces string
---@field core string
---@field trailSpaces string
---@field rawStart integer  1-based byte offset in rawLine.
---@field coreStart integer  1-based byte offset in rawLine.
---@field coreEnd integer  1-based byte offset in rawLine (inclusive; coreStart - 1 when core is empty).
---@field sep string|nil  Comma separator immediately following this param, or nil for the last param.
---@field kind TacticalNoteTimeParamKind
---@field valid boolean
---@field errorCode TacticalNoteTimeErrorCode|nil
---@field severity "error"|"warning"|nil
---@field seconds number|nil
---@field phaseId string|nil
---@field persistPhase boolean|nil
---@field leadSeconds number|nil
---@field voiceCountdown 3|4|5|nil

---@class TacticalNoteTimeBlock
---@field unclosed boolean
---@field leadingSpace string
---@field openStart integer  1-based byte offset of `{time:` in rawLine.
---@field openTag string
---@field closePos integer|nil  1-based byte offset of `}` in rawLine, or nil when unclosed.
---@field params TacticalNoteTimeParam[]

---@param rawLine string
---@return boolean
local function IsCommentLine(rawLine)
    return rawLine:match("^%s*%-%-") ~= nil or rawLine:match("^%s*#") ~= nil
end

---Parses a time token (`mm:ss`, `mm:ss.d`, `ss`, or `ss.d`).
---Returns `(seconds, nil)` when valid, `(nil, "INVALID_TIME")` when malformed `mm:ss` (e.g. `ss >= 60`),
---or `(nil, nil)` when the token does not look like a time value.
---@param core string
---@return number|nil seconds, string|nil errCode
function TimeBlock.ParseTimeValue(core)
    if type(core) ~= "string" or core == "" then
        return nil, nil
    end
    local minsStr, secsStr = core:match("^(%d+):(%d+)$")
    if not minsStr then
        minsStr, secsStr = core:match("^(%d+):(%d+%.%d+)$")
    end
    if minsStr then
        local mins = tonumber(minsStr)
        local secs = tonumber(secsStr)
        if not mins or not secs or secs >= 60 then
            return nil, "INVALID_TIME"
        end
        return mins * 60 + secs, nil
    end
    if core:match("^%d+$") or core:match("^%d+%.%d+$") then
        local secs = tonumber(core)
        if secs then
            return secs, nil
        end
    end
    return nil, nil
end

---Parses a phase token (`p<N>`, `i<N>`, or with trailing `+` to persist past phase end; case-insensitive).
---Returns `(phaseId, persistPhase)` when valid, or `(nil, false)` otherwise.
---@param core string
---@return string|nil phaseId, boolean persistPhase
function TimeBlock.ParsePhaseParam(core)
    if type(core) ~= "string" or core == "" then
        return nil, false
    end
    local base, plus = core:match("^(.-)(%+?)$")
    local phaseId = EncounterPhases.NormalizePhaseId(base)
    if not phaseId then
        return nil, false
    end
    return phaseId, plus == "+"
end

---Parses a `lead:<n>` / `l:<n>` token (case-insensitive) and validates against `(LEAD_TIME_MIN, LEAD_TIME_MAX]`.
---@param core string
---@return boolean isLead, number|nil leadSeconds, string|nil errCode
function TimeBlock.ParseLeadParam(core)
    if type(core) ~= "string" or core == "" then
        return false, nil, nil
    end
    local lower = core:lower()
    local rawValue = lower:match("^lead:(.*)$") or lower:match("^l:(.*)$")
    if rawValue == nil then
        return false, nil, nil
    end
    if rawValue:match("^%d+$") or rawValue:match("^%d+%.%d+$") then
        local value = tonumber(rawValue)
        if value and value > TacticalNote.LEAD_TIME_MIN and value <= TacticalNote.LEAD_TIME_MAX then
            return true, value, nil
        end
    end
    return true, nil, "INVALID_LEAD"
end

local DEFAULT_VOICE_COUNTDOWN = 5

---Parses a `countdown[:<n>]` / `cnt[:<n>]` token (case-insensitive).
---Bare `countdown` / `cnt` defaults to 5 seconds; explicit `<n>` must be 3, 4, or 5.
---@param core string
---@return boolean isCountdown, 3|4|5|nil voiceCountdown, string|nil errCode
function TimeBlock.ParseCountdownParam(core)
    if type(core) ~= "string" or core == "" then
        return false, nil, nil
    end
    local lower = core:lower()
    if lower == "countdown" or lower == "cnt" then
        return true, DEFAULT_VOICE_COUNTDOWN, nil
    end
    local rawValue = lower:match("^countdown:(.*)$") or lower:match("^cnt:(.*)$")
    if rawValue == nil then
        return false, nil, nil
    end
    if rawValue == "3" or rawValue == "4" or rawValue == "5" then
        return true, tonumber(rawValue) --[[@as 3|4|5]], nil
    end
    return true, nil, "INVALID_COUNTDOWN"
end

---@param inner string
---@param innerStart integer
---@return { raw: string, rawStart: integer, sep: string|nil }[]
local function SplitRawParams(inner, innerStart)
    local slices = {}
    local len = #inner
    if len == 0 then
        slices[1] = { raw = "", rawStart = innerStart, sep = nil }
        return slices
    end
    local pos = 1
    while pos <= len do
        local enPos = inner:find(",", pos, true)
        local zhPos = inner:find(CHINESE_COMMA, pos, true)
        local sepPos, sepLen
        if enPos and (not zhPos or enPos < zhPos) then
            sepPos, sepLen = enPos, 1
        elseif zhPos then
            sepPos, sepLen = zhPos, #CHINESE_COMMA
        end
        if not sepPos then
            slices[#slices + 1] = {
                raw = inner:sub(pos),
                rawStart = innerStart + pos - 1,
                sep = nil,
            }
            break
        end
        local sep = inner:sub(sepPos, sepPos + sepLen - 1)
        slices[#slices + 1] = {
            raw = inner:sub(pos, sepPos - 1),
            rawStart = innerStart + pos - 1,
            sep = sep,
        }
        pos = sepPos + sepLen
        if pos > len then
            slices[#slices + 1] = {
                raw = "",
                rawStart = innerStart + pos - 1,
                sep = nil,
            }
        end
    end
    return slices
end

---Parses and validates a leading `{time:...}` block on `rawLine` against `encounterID`.
---Returns nil for comments, empty lines, or lines without a leading `{time:` prefix.
---@param rawLine any
---@param encounterID integer|nil
---@return TacticalNoteTimeBlock|nil
function TimeBlock.ParseLine(rawLine, encounterID)
    if type(rawLine) ~= "string" or rawLine == "" or IsCommentLine(rawLine) then
        return nil
    end
    local leadingSpace, openStart, openTag, innerStart = rawLine:match("^(%s*)()({[Tt][Ii][Mm][Ee]:)()")
    if not openTag then
        return nil
    end
    local closePos = rawLine:find("}", innerStart, true)
    if not closePos then
        return {
            unclosed = true,
            leadingSpace = leadingSpace,
            openStart = openStart,
            openTag = openTag,
            closePos = nil,
            params = {},
        }
    end

    local inner = rawLine:sub(innerStart, closePos - 1)
    local slices = SplitRawParams(inner, innerStart)
    local params = {}
    local seenPhase = false
    local seenLead = false
    local seenCountdown = false
    local hasEncounter = type(encounterID) == "number" and encounterID ~= TacticalNote.DEFAULT_ENCOUNTER_ID
    local hasRules = hasEncounter and EncounterPhases.HasRules(encounterID)

    for index, slice in ipairs(slices) do
        local leadSpaces, core, trailSpaces = slice.raw:match("^(%s*)(.-)(%s*)$")
        local coreStart = slice.rawStart + #leadSpaces
        local coreEnd = coreStart + #core - 1

        ---@type TacticalNoteTimeParam
        local param = {
            index = index,
            raw = slice.raw,
            leadSpaces = leadSpaces,
            core = core,
            trailSpaces = trailSpaces,
            rawStart = slice.rawStart,
            coreStart = coreStart,
            coreEnd = coreEnd,
            sep = slice.sep,
            kind = "unknown",
            valid = false,
            errorCode = nil,
            severity = nil,
            seconds = nil,
            phaseId = nil,
            persistPhase = nil,
            leadSeconds = nil,
            voiceCountdown = nil,
        }

        if index == 1 then
            if core == "" then
                param.kind = "empty"
                param.errorCode = "MISSING_TIME"
                param.severity = "error"
            else
                local seconds, timeErr = TimeBlock.ParseTimeValue(core)
                if seconds ~= nil then
                    param.kind = "time"
                    param.valid = true
                    param.seconds = seconds
                elseif timeErr == "INVALID_TIME" then
                    param.kind = "time"
                    param.errorCode = "INVALID_TIME"
                    param.severity = "error"
                elseif
                    TimeBlock.ParsePhaseParam(core) ~= nil
                    or TimeBlock.ParseLeadParam(core)
                    or TimeBlock.ParseCountdownParam(core)
                then
                    param.kind = "time"
                    param.errorCode = "MISSING_TIME"
                    param.severity = "error"
                else
                    param.kind = "time"
                    param.errorCode = "INVALID_TIME"
                    param.severity = "error"
                end
            end
        else
            if core == "" then
                param.kind = "empty"
                param.errorCode = "UNKNOWN_PARAM"
                param.severity = "error"
            else
                local phaseId, persistPhase = TimeBlock.ParsePhaseParam(core)
                if phaseId then
                    param.kind = "phase"
                    param.phaseId = phaseId
                    param.persistPhase = persistPhase
                    if seenPhase then
                        param.errorCode = "DUPLICATE_PHASE"
                        param.severity = "error"
                    else
                        seenPhase = true
                        if not hasEncounter then
                            param.valid = true
                        elseif hasRules then
                            if EncounterPhases.HasPhase(encounterID, phaseId) then
                                param.valid = true
                            else
                                param.errorCode = "UNSUPPORTED_PHASE"
                                param.severity = "error"
                            end
                        else
                            if phaseId == EncounterPhases.DEFAULT_INITIAL_PHASE then
                                param.valid = true
                            else
                                param.errorCode = "UNREGISTERED_ENCOUNTER_PHASE"
                                param.severity = "warning"
                            end
                        end
                    end
                else
                    local isLead, leadSeconds, leadErr = TimeBlock.ParseLeadParam(core)
                    if isLead then
                        param.kind = "lead"
                        if seenLead then
                            param.errorCode = "DUPLICATE_LEAD"
                            param.severity = "error"
                        else
                            seenLead = true
                            if leadErr then
                                param.errorCode = "INVALID_LEAD"
                                param.severity = "error"
                            else
                                param.valid = true
                                param.leadSeconds = leadSeconds
                            end
                        end
                    else
                        local isCountdown, voiceCountdown, countdownErr = TimeBlock.ParseCountdownParam(core)
                        if isCountdown then
                            param.kind = "countdown"
                            if seenCountdown then
                                param.errorCode = "DUPLICATE_COUNTDOWN"
                                param.severity = "error"
                            else
                                seenCountdown = true
                                if countdownErr then
                                    param.errorCode = "INVALID_COUNTDOWN"
                                    param.severity = "error"
                                else
                                    param.valid = true
                                    param.voiceCountdown = voiceCountdown
                                end
                            end
                        else
                            local seconds, timeErr = TimeBlock.ParseTimeValue(core)
                            if seconds ~= nil or timeErr == "INVALID_TIME" then
                                param.kind = "time"
                                param.errorCode = "DUPLICATE_TIME"
                                param.severity = "error"
                            else
                                param.kind = "unknown"
                                param.errorCode = "UNKNOWN_PARAM"
                                param.severity = "error"
                            end
                        end
                    end
                end
            end
        end

        params[index] = param
    end

    return {
        unclosed = false,
        leadingSpace = leadingSpace,
        openStart = openStart,
        openTag = openTag,
        closePos = closePos,
        params = params,
    }
end
