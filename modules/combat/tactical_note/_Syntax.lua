-- Tactical Note syntax highlighter: bidirectional codec, cursor byte mapping, lexical coloring, and line normalization.
local _, ns = ...
local EncounterPhases = ns.EncounterPhases
local Internals = ns.Modules.Internals("TacticalNote")
local Comments = Internals.Comments
local Placeholders = Internals.Placeholders
local TimeBlock = Internals.TimeBlock

local Syntax = {}
Internals.Syntax = Syntax

local CHINESE_COMMA = "\239\188\140"
local CHINESE_COLON = "\239\188\154"
local CHINESE_EXCLAMATION = "\239\188\129"
local CHINESE_EXCLUDE_PREFIX = CHINESE_EXCLAMATION .. "@"
local MAX_CACHE_ENTRIES = 1000

-- Hex RGB color palette (RRGGBB) for tactical note tokens (low-saturation balanced palette).
local COLORS = {
    COMMENT = "5c6370",
    PUNCTUATION = "6e7681",
    TIME_VALUE = "e0b450",
    LEAD = "7d9384",
    COUNTDOWN = "72a8b8",
    ALL = "7d8590",
    EXCLUDE = "cc6666",
    TANK = "6c9bc9",
    HEALER = "6faf84",
    DPS = "c98a63",
    DISTANCE = "9d8bbf",
    GROUP = "76a3ad",
    PLAYER = "c9bd8c",
    WARNING = "ff5c8a",
    BODY = "dce1e7",
}
Syntax.COLORS = COLORS

-- Indexed low-saturation palettes so every p<N> and i<N> within an encounter gets a distinct hue.
local PHASE_PALETTE = {
    "688fa0", -- p1: steel blue
    "b0825c", -- p2: terracotta
    "8d78a1", -- p3: lavender
    "73a67c", -- p4: sage green
    "a69864", -- p5: muted olive-gold
    "7b84b3", -- p6: slate indigo
}

local INTERMISSION_PALETTE = {
    "a87b82", -- i1: dusty rose
    "b57995", -- i2: muted mauve
    "9e8476", -- i3: warm taupe
    "6e9999", -- i4: muted teal
}

-- RGB tuple for EditBox default text color (#dce1e7), matching BODY so plain text needs no escape wrapper.
Syntax.BODY_RGB = { 0xdc / 255, 0xe1 / 255, 0xe7 / 255 }

local AUDIENCE_COLORS = {
    ["@tank"] = COLORS.TANK,
    ["@t"] = COLORS.TANK,
    ["@healer"] = COLORS.HEALER,
    ["@h"] = COLORS.HEALER,
    ["@dps"] = COLORS.DPS,
    ["@d"] = COLORS.DPS,
    ["@melee"] = COLORS.DISTANCE,
    ["@m"] = COLORS.DISTANCE,
    ["@ranged"] = COLORS.DISTANCE,
    ["@r"] = COLORS.DISTANCE,
    ["@all"] = COLORS.ALL,
}

---@alias TacticalNotePlayerColorResolver fun(playerName: string): string|nil

---@type table<string, string>
local lineColorCache = {}
local lineColorCacheSize = 0
---@type TacticalNotePlayerColorResolver|nil
local defaultPlayerColorResolver = nil

---Clears the per-line colored output cache.
function Syntax.ClearCache()
    lineColorCache = {}
    lineColorCacheSize = 0
end

---Sets the default callback used to resolve `@player` names to 6-char RGB hex strings.
---Clears the line color cache so subsequent renders reflect the new resolver.
---@param resolver TacticalNotePlayerColorResolver|nil
function Syntax.SetPlayerColorResolver(resolver)
    assert(resolver == nil or type(resolver) == "function", "Bad playerColorResolver")
    defaultPlayerColorResolver = resolver
    Syntax.ClearCache()
end

---Escapes user-typed vertical bars so decorative `|c...|r` codes remain distinguishable.
---@param text string
---@return string
function Syntax.Encode(text)
    if type(text) ~= "string" or text == "" then
        return ""
    end
    return (text:gsub("|", "||"))
end

---@param display string
---@param pos integer
---@return integer length, string rawValue
local function NextDisplayToken(display, pos)
    local pair = display:sub(pos, pos + 1)
    if pair == "||" then
        return 2, "|"
    end
    if pair == "|r" then
        return 2, ""
    end
    if pair == "|c" and display:sub(pos + 2, pos + 9):match("^%x%x%x%x%x%x%x%x$") then
        return 10, ""
    end
    return 1, display:sub(pos, pos)
end

---Strips decorative color codes and unescapes `||` back to raw plain text.
---@param display string
---@return string
function Syntax.Decode(display)
    if type(display) ~= "string" or display == "" then
        return ""
    end
    local out = {}
    local pos = 1
    local len = #display
    while pos <= len do
        local step, value = NextDisplayToken(display, pos)
        out[#out + 1] = value
        pos = pos + step
    end
    return table.concat(out)
end

---Maps a 0-based byte offset in raw text to the corresponding 0-based byte offset in `display`.
---@param display string
---@param rawPosition integer
---@return integer
function Syntax.SourceToDisplay(display, rawPosition)
    local target = math.max(0, tonumber(rawPosition) or 0)
    local pos = 1
    local raw = 0
    local len = #display
    while pos <= len do
        local step, value = NextDisplayToken(display, pos)
        if value ~= "" and raw >= target then
            break
        end
        raw = raw + #value
        pos = pos + step
    end
    return pos - 1
end

---Maps a 0-based byte offset in `display` to the corresponding 0-based byte offset in raw text.
---@param display string
---@param displayPosition integer
---@return integer
function Syntax.DisplayToSource(display, displayPosition)
    local limit = math.max(0, math.min(tonumber(displayPosition) or 0, #display))
    local pos = 1
    local raw = 0
    while pos <= limit do
        local step, value = NextDisplayToken(display, pos)
        if pos + step - 1 > limit then
            break
        end
        pos = pos + step
        raw = raw + #value
    end
    return raw
end

---Splits raw text on `\n`, keeping an empty trailing entry after a trailing newline.
---@param text string
---@return string[]
function Syntax.SplitLines(text)
    local lines = {}
    local source = type(text) == "string" and text or ""
    local start = 1
    while true do
        local pos = source:find("\n", start, true)
        if not pos then
            lines[#lines + 1] = source:sub(start)
            break
        end
        lines[#lines + 1] = source:sub(start, pos - 1)
        start = pos + 1
    end
    return lines
end

---Returns the 1-based line index containing `rawBytePos` (0-based).
---@param rawText string
---@param rawBytePos integer
---@return integer
function Syntax.GetLineIndexAtByte(rawText, rawBytePos)
    if type(rawText) ~= "string" or rawText == "" then
        return 1
    end
    local limit = math.max(0, math.min(tonumber(rawBytePos) or 0, #rawText))
    if limit == 0 then
        return 1
    end
    local _, newlines = rawText:sub(1, limit):gsub("\n", "")
    return newlines + 1
end

---@param hex string
---@param rawText string
---@return string
local function Wrap(hex, rawText)
    if rawText == "" then
        return ""
    end
    return "|cff" .. hex .. Syntax.Encode(rawText) .. "|r"
end

---Normalizes a phase tag (`p<N>` / `i<N>`, case-insensitive, N >= 1) to a lowercase phase key (`"p1"`, `"i1"`, ...).
---@param text string
---@return string|nil
function Syntax.NormalizePhaseKey(text)
    return EncounterPhases.NormalizePhaseId(text)
end

---Returns the 6-char hex RGB color for a canonical or case-insensitive phase tag, or nil if invalid.
---@param text string
---@return string|nil
function Syntax.GetPhaseColor(text)
    local phaseKey = Syntax.NormalizePhaseKey(text)
    if not phaseKey then
        return nil
    end
    local number = tonumber(phaseKey:sub(2))
    if not number or number < 1 then
        return nil
    end
    local palette = phaseKey:sub(1, 1) == "i" and INTERMISSION_PALETTE or PHASE_PALETTE
    return palette[((number - 1) % #palette) + 1]
end

---Returns the `{ r, g, b }` color table for a phase tag, or nil if invalid.
---@param text string
---@return { r: number, g: number, b: number }|nil
function Syntax.GetPhaseRgb(text)
    local hex = Syntax.GetPhaseColor(text)
    if not hex then
        return nil
    end
    return {
        r = tonumber(hex:sub(1, 2), 16) / 255,
        g = tonumber(hex:sub(3, 4), 16) / 255,
        b = tonumber(hex:sub(5, 6), 16) / 255,
    }
end

---@param text string
---@return boolean
local function IsLeadParam(text)
    local lower = text:lower()
    return lower:match("^lead:%d+$") ~= nil
        or lower:match("^lead:%d+%.%d+$") ~= nil
        or lower:match("^l:%d+$") ~= nil
        or lower:match("^l:%d+%.%d+$") ~= nil
end

---@param text string
---@return boolean
local function IsCountdownParam(text)
    local isCountdown, _, errCode = TimeBlock.ParseCountdownParam(text)
    return isCountdown and errCode == nil
end

---@param parsed TacticalNoteTimeBlock
---@return string
local function ColorTimeParams(parsed)
    local parts = {}
    for _, param in ipairs(parsed.params) do
        if param.core == "" then
            parts[#parts + 1] = Syntax.Encode(param.raw)
        else
            local color
            if not param.valid then
                color = COLORS.WARNING
            elseif param.kind == "time" then
                color = COLORS.TIME_VALUE
            elseif param.kind == "phase" then
                color = Syntax.GetPhaseColor(param.phaseId) or COLORS.WARNING
            elseif param.kind == "lead" then
                color = COLORS.LEAD
            elseif param.kind == "countdown" then
                color = COLORS.COUNTDOWN
            end
            if color then
                parts[#parts + 1] = Syntax.Encode(param.leadSpaces)
                    .. Wrap(color, param.core)
                    .. Syntax.Encode(param.trailSpaces)
            else
                parts[#parts + 1] = Syntax.Encode(param.raw)
            end
        end
        if param.sep then
            parts[#parts + 1] = Wrap(COLORS.PUNCTUATION, param.sep)
        end
    end
    return table.concat(parts)
end

---@param hex any
---@return string|nil
local function NormalizeHexColor(hex)
    if type(hex) ~= "string" then
        return nil
    end
    local stripped = hex:gsub("^#", "")
    if stripped:match("^%x%x%x%x%x%x$") then
        return stripped:lower()
    end
    return nil
end

---@param players string[]
---@param resolvePlayerColor TacticalNotePlayerColorResolver|nil
---@return string
local function ResolvePlaceholderColor(players, resolvePlayerColor)
    if #players == 0 then
        return COLORS.WARNING
    end
    if not resolvePlayerColor then
        return COLORS.PLAYER
    end
    local sharedColor = nil
    local allResolved = true
    for _, playerName in ipairs(players) do
        local resolved = NormalizeHexColor(resolvePlayerColor(playerName))
        if resolved then
            if sharedColor == nil then
                sharedColor = resolved
            elseif sharedColor ~= resolved then
                return COLORS.PLAYER
            end
        else
            allResolved = false
        end
    end
    if not sharedColor then
        return COLORS.WARNING
    end
    if allResolved then
        return sharedColor
    end
    return COLORS.PLAYER
end

---@param rawLine string
---@param parsed TacticalNotePlaceholderLine
---@param resolvePlayerColor TacticalNotePlayerColorResolver|nil
---@return string
local function ColorMappingLine(rawLine, parsed, resolvePlayerColor)
    local parts = {
        Syntax.Encode(parsed.leadSpace),
        Wrap(ResolvePlaceholderColor(parsed.players, resolvePlayerColor), "@" .. parsed.name),
        Syntax.Encode(parsed.preEqSpace),
        Wrap(COLORS.PUNCTUATION, "="),
    }

    local pos = parsed.rhsStart
    local len = #rawLine
    while pos <= len do
        local wsEnd = rawLine:match("^[ \t\r]*()", pos) or pos
        if wsEnd > pos then
            parts[#parts + 1] = Syntax.Encode(rawLine:sub(pos, wsEnd - 1))
            pos = wsEnd
        end
        local tokenEnd = rawLine:match("^[^ \t\r]+()", pos)
        if not tokenEnd then
            break
        end
        local token = rawLine:sub(pos, tokenEnd - 1)
        local color
        if resolvePlayerColor then
            color = NormalizeHexColor(resolvePlayerColor(token)) or COLORS.WARNING
        else
            color = COLORS.PLAYER
        end
        parts[#parts + 1] = Wrap(color, token)
        pos = tokenEnd
    end

    return table.concat(parts)
end

---@param token string
---@param resolvePlayerColor TacticalNotePlayerColorResolver|nil
---@param placeholderMap TacticalNotePlaceholderMap|nil
---@return string|nil
local function MatchAudienceColor(token, resolvePlayerColor, placeholderMap)
    if token:sub(1, 2) == "!@" then
        if #token > 2 then
            return COLORS.EXCLUDE
        end
        return nil
    end
    if token:sub(1, 1) == "@" then
        if #token <= 1 then
            return nil
        end
        local lower = token:lower()
        local fixed = AUDIENCE_COLORS[lower]
        if fixed then
            return fixed
        end
        if lower:match("^@g[1-8]$") then
            return COLORS.GROUP
        end
        local tagName = token:sub(2)
        local placeholder = Placeholders.Resolve(placeholderMap, tagName)
        if placeholder then
            return ResolvePlaceholderColor(placeholder.players, resolvePlayerColor)
        end
        if resolvePlayerColor then
            local resolved = NormalizeHexColor(resolvePlayerColor(tagName))
            if resolved then
                return resolved
            end
        end
        return COLORS.WARNING
    end
    return nil
end

---Finds a leading `{time:...}` block (case-insensitive, ASCII or full-width colon, closed with `}`).
---@param rawLine string
---@return string|nil leadingSpace, string|nil openTag, string|nil inner, integer|nil closePos
local function MatchLeadingTimeBlock(rawLine)
    local leadingSpace, openPrefix, colonStart = rawLine:match("^(%s*)({[Tt][Ii][Mm][Ee])()")
    if not openPrefix then
        return nil, nil, nil, nil
    end
    local openTag, innerStart
    if rawLine:sub(colonStart, colonStart) == ":" then
        openTag = openPrefix .. ":"
        innerStart = colonStart + 1
    elseif rawLine:sub(colonStart, colonStart + #CHINESE_COLON - 1) == CHINESE_COLON then
        openTag = openPrefix .. CHINESE_COLON
        innerStart = colonStart + #CHINESE_COLON
    else
        return nil, nil, nil, nil
    end
    local closePos = rawLine:find("}", innerStart, true)
    if not closePos then
        return nil, nil, nil, nil
    end
    return leadingSpace, openTag, rawLine:sub(innerStart, closePos - 1), closePos
end

---Computes the syntax-colored display string for a single raw line.
---Uses the per-line cache when `resolvePlayerColor` and `placeholderMap` are omitted; explicit args bypass the cache.
---@param rawLine string
---@param resolvePlayerColor TacticalNotePlayerColorResolver|nil
---@param placeholderMap TacticalNotePlaceholderMap|nil
---@param encounterID integer|nil
---@return string
function Syntax.ColorLine(rawLine, resolvePlayerColor, placeholderMap, encounterID)
    if type(rawLine) ~= "string" or rawLine == "" then
        return ""
    end
    local hasPlaceholders = type(placeholderMap) == "table" and next(placeholderMap.byKey or {}) ~= nil
    local useCache = resolvePlayerColor == nil and not hasPlaceholders
    local cacheKey
    if useCache then
        cacheKey = tostring(encounterID or 0) .. "\0" .. rawLine
        local cached = lineColorCache[cacheKey]
        if cached ~= nil then
            return cached
        end
    end

    local resolver = resolvePlayerColor or defaultPlayerColorResolver
    local code, comment = Comments.SplitLine(rawLine)
    local colored
    if comment ~= nil and code:match("^%s*$") then
        colored = Wrap(COLORS.COMMENT, rawLine)
    else
        local mapping = Placeholders.ParseMappingLine(code)
        if mapping then
            colored = ColorMappingLine(code, mapping, resolver)
        else
            local parsedTime = TimeBlock.ParseLine(code, encounterID)
            if not parsedTime or parsedTime.unclosed then
                colored = Syntax.Encode(code)
            else
                local parts = {
                    Syntax.Encode(parsedTime.leadingSpace),
                    Wrap(COLORS.PUNCTUATION, parsedTime.openTag),
                    ColorTimeParams(parsedTime),
                    Wrap(COLORS.PUNCTUATION, "}"),
                }
                local pos = parsedTime.closePos + 1
                local plainStart = pos
                local len = #code
                while pos <= len do
                    local wsEnd = code:match("^[ \t]*()", pos)
                    local tokenStart = wsEnd or pos
                    local tokenEnd = code:match("^[^ \t]+()", tokenStart)
                    if not tokenEnd then
                        break
                    end
                    local token = code:sub(tokenStart, tokenEnd - 1)
                    local tagColor = MatchAudienceColor(token, resolver, placeholderMap)
                    if tagColor then
                        if tokenStart > plainStart then
                            parts[#parts + 1] = Syntax.Encode(code:sub(plainStart, tokenStart - 1))
                        end
                        parts[#parts + 1] = Wrap(tagColor, token)
                        plainStart = tokenEnd
                    end
                    pos = tokenEnd
                end
                if plainStart <= len then
                    parts[#parts + 1] = Syntax.Encode(code:sub(plainStart))
                end
                colored = table.concat(parts)
            end
        end
        if comment ~= nil then
            colored = colored .. Wrap(COLORS.COMMENT, comment)
        end
    end

    if useCache then
        if lineColorCacheSize >= MAX_CACHE_ENTRIES then
            lineColorCache = {}
            lineColorCacheSize = 0
        end
        lineColorCache[cacheKey] = colored
        lineColorCacheSize = lineColorCacheSize + 1
    end
    return colored
end

---Renders full raw text with syntax coloring; `exemptLine` (1-based, optional) stays plain text.
---@param rawText string
---@param exemptLine integer|nil
---@param resolvePlayerColor TacticalNotePlayerColorResolver|nil
---@param encounterID integer|nil
---@return string
function Syntax.RenderText(rawText, exemptLine, resolvePlayerColor, encounterID)
    local placeholderMap = Placeholders.ParseNote(rawText)
    local lines = Syntax.SplitLines(rawText)
    for index, line in ipairs(lines) do
        if index == exemptLine then
            lines[index] = Syntax.Encode(line)
        else
            lines[index] = Syntax.ColorLine(line, resolvePlayerColor, placeholderMap, encounterID)
        end
    end
    return table.concat(lines, "\n")
end

---@param param string
---@return string
local function NormalizeTimeParam(param)
    local leadSpaces, core, trailSpaces = param:match("^(%s*)(.-)(%s*)$")
    if core == "" then
        return param
    end
    local phaseKey, persistPhase = TimeBlock.ParsePhaseParam(core)
    if phaseKey then
        return leadSpaces .. phaseKey .. (persistPhase and "+" or "") .. trailSpaces
    end
    if IsLeadParam(core) or IsCountdownParam(core) then
        return leadSpaces .. core:lower() .. trailSpaces
    end
    return param
end

---@param body string
---@return string
local function NormalizeBody(body)
    if body == "" or not body:find(CHINESE_EXCLUDE_PREFIX, 1, true) then
        return body
    end
    local parts = {}
    local pos = 1
    local plainStart = 1
    local len = #body
    local prefixLen = #CHINESE_EXCLUDE_PREFIX
    while pos <= len do
        local wsEnd = body:match("^[ \t\r]*()", pos) or pos
        local tokenEnd = body:match("^[^ \t\r]+()", wsEnd)
        if not tokenEnd then
            break
        end
        local tokenLen = tokenEnd - wsEnd
        if tokenLen > prefixLen and body:sub(wsEnd, wsEnd + prefixLen - 1) == CHINESE_EXCLUDE_PREFIX then
            if wsEnd > plainStart then
                parts[#parts + 1] = body:sub(plainStart, wsEnd - 1)
            end
            parts[#parts + 1] = "!" .. body:sub(wsEnd + #CHINESE_EXCLAMATION, tokenEnd - 1)
            plainStart = tokenEnd
        end
        pos = tokenEnd
    end
    if #parts == 0 then
        return body
    end
    if plainStart <= len then
        parts[#parts + 1] = body:sub(plainStart)
    end
    return table.concat(parts)
end

---Normalizes a leading `{time:...}` block and its body on a line
---(lowercase `time:`/`pN`/`iN`/`lead:`/`l:`, `，` -> `,`, `：` -> `:` inside `{time:...}`, `！@tag` -> `!@tag`).
---Returns the normalized line and whether any change was made.
---@param rawLine string
---@return string normalized, boolean changed
function Syntax.NormalizeLine(rawLine)
    if type(rawLine) ~= "string" or rawLine == "" then
        return rawLine or "", false
    end
    local code, comment = Comments.SplitLine(rawLine)
    if code == "" or code:match("^%s*$") then
        return rawLine, false
    end
    local leadingSpace, openTag, inner, closePos = MatchLeadingTimeBlock(code)
    if not openTag then
        return rawLine, false
    end

    inner = inner:gsub(CHINESE_COLON, ":")
    local parts = {}
    local pos = 1
    local len = #inner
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
            parts[#parts + 1] = NormalizeTimeParam(inner:sub(pos))
            break
        end
        parts[#parts + 1] = NormalizeTimeParam(inner:sub(pos, sepPos - 1))
        parts[#parts + 1] = ","
        pos = sepPos + sepLen
    end

    local body = NormalizeBody(code:sub(closePos + 1))
    local normalized = leadingSpace .. "{time:" .. table.concat(parts) .. "}" .. body .. (comment or "")
    return normalized, normalized ~= rawLine
end

---Normalizes `lineIndex` (1-based) in `rawText` and adjusts `rawCaret` (0-based byte offset).
---@param rawText string
---@param lineIndex integer
---@param rawCaret integer
---@return string nextText, integer nextCaret, boolean changed
function Syntax.NormalizeLineInText(rawText, lineIndex, rawCaret)
    local lines = Syntax.SplitLines(rawText)
    local target = lines[lineIndex]
    if not target then
        return rawText, rawCaret, false
    end
    local normalized, changed = Syntax.NormalizeLine(target)
    if not changed then
        return rawText, rawCaret, false
    end

    local lineStartByte = 0
    for i = 1, lineIndex - 1 do
        lineStartByte = lineStartByte + #lines[i] + 1
    end
    local oldLineEndByte = lineStartByte + #target
    local delta = #normalized - #target
    local nextCaret = rawCaret
    if rawCaret > oldLineEndByte then
        nextCaret = math.max(0, rawCaret + delta)
    elseif rawCaret > lineStartByte then
        nextCaret = math.min(rawCaret, lineStartByte + #normalized)
    end

    lines[lineIndex] = normalized
    return table.concat(lines, "\n"), nextCaret, true
end
