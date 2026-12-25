-- Tactical Note inline placeholder parser and resolver: note-scoped `@placeholder = PlayerA PlayerB` mappings.
local _, ns = ...
local Internals = ns.Modules.Internals("TacticalNote")

local Placeholders = {}
Internals.Placeholders = Placeholders

local BUILTIN_TAGS = {
    tank = true,
    t = true,
    healer = true,
    h = true,
    dps = true,
    d = true,
    melee = true,
    m = true,
    ranged = true,
    r = true,
    all = true,
}

---@class TacticalNotePlaceholderLine
---@field name string
---@field key string
---@field players string[]
---@field leadSpace string
---@field tagStart integer
---@field preEqSpace string
---@field eqPos integer
---@field rhsStart integer

---@class TacticalNotePlaceholderDef
---@field name string
---@field key string
---@field players string[]

---@class TacticalNotePlaceholderMap
---@field byKey table<string, TacticalNotePlaceholderDef>
---@field ordered TacticalNotePlaceholderDef[]

---Returns true when `name` (without leading `@`) collides with a built-in audience tag.
---@param name any
---@return boolean
function Placeholders.IsBuiltinTag(name)
    if type(name) ~= "string" or name == "" then
        return false
    end
    local lower = name:lower()
    if BUILTIN_TAGS[lower] then
        return true
    end
    return lower:match("^g[1-8]$") ~= nil
end

---Parses a single inline placeholder mapping line (`@placeholder = PlayerA PlayerB`).
---Returns nil for comments, non-mapping lines, or attempts to redefine built-in tags.
---@param rawLine any
---@return TacticalNotePlaceholderLine|nil
function Placeholders.ParseMappingLine(rawLine)
    if type(rawLine) ~= "string" or rawLine == "" then
        return nil
    end
    if rawLine:match("^%s*%-%-") or rawLine:match("^%s*#") then
        return nil
    end

    local leadSpace, tagStart, name, preEqSpace, eqPos, rhsStart =
        rawLine:match("^([ \t]*)()@([^ \t=\r]+)([ \t]*)()=()")
    if not name or Placeholders.IsBuiltinTag(name) then
        return nil
    end

    local players = {}
    local rhs = rawLine:sub(rhsStart)
    for token in rhs:gmatch("[^ \t\r]+") do
        players[#players + 1] = token
    end

    return {
        name = name,
        key = name:lower(),
        players = players,
        leadSpace = leadSpace,
        tagStart = tagStart,
        preEqSpace = preEqSpace,
        eqPos = eqPos,
        rhsStart = rhsStart,
    }
end

---Parses all inline placeholder definitions from a raw note string (last definition wins per key).
---@param rawText any
---@return TacticalNotePlaceholderMap
function Placeholders.ParseNote(rawText)
    local byKey = {}
    local ordered = {}
    if type(rawText) ~= "string" or rawText == "" then
        return { byKey = byKey, ordered = ordered }
    end

    local start = 1
    while true do
        local pos = rawText:find("\n", start, true)
        local line = pos and rawText:sub(start, pos - 1) or rawText:sub(start)
        local parsed = Placeholders.ParseMappingLine(line)
        if parsed then
            local existing = byKey[parsed.key]
            if existing then
                existing.name = parsed.name
                existing.players = parsed.players
            else
                local def = {
                    name = parsed.name,
                    key = parsed.key,
                    players = parsed.players,
                }
                byKey[parsed.key] = def
                ordered[#ordered + 1] = def
            end
        end
        if not pos then
            break
        end
        start = pos + 1
    end

    return {
        byKey = byKey,
        ordered = ordered,
    }
end

---Resolves a placeholder tag name (without leading `@`, case-insensitive) against `placeholderMap`.
---Returns nil for built-in tags or unknown names.
---@param placeholderMap TacticalNotePlaceholderMap|nil
---@param name any
---@return TacticalNotePlaceholderDef|nil
function Placeholders.Resolve(placeholderMap, name)
    if type(placeholderMap) ~= "table" or type(placeholderMap.byKey) ~= "table" then
        return nil
    end
    if type(name) ~= "string" or name == "" or Placeholders.IsBuiltinTag(name) then
        return nil
    end
    return placeholderMap.byKey[name:lower()]
end

---Counts how many defined placeholders in `placeholderMap` have no players assigned.
---@param placeholderMap TacticalNotePlaceholderMap|nil
---@return integer
function Placeholders.CountUnassigned(placeholderMap)
    if type(placeholderMap) ~= "table" or type(placeholderMap.ordered) ~= "table" then
        return 0
    end
    local count = 0
    for _, def in ipairs(placeholderMap.ordered) do
        if #def.players == 0 then
            count = count + 1
        end
    end
    return count
end
