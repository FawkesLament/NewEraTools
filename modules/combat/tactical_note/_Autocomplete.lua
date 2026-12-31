-- Tactical Note @-tag autocomplete logic: trigger detection, roster/tag candidate filtering, and text insertion.
local _, ns = ...
local L = ns.L
local Group = ns.Api.Group
local Player = ns.Api.Player
local Unit = ns.Api.Unit
local Internals = ns.Modules.Internals("TacticalNote")
local Comments = Internals.Comments
local Placeholders = Internals.Placeholders
local Syntax = Internals.Syntax

local Autocomplete = {}
Internals.Autocomplete = Autocomplete

---@class TacticalNoteAutocompleteContext
---@field prefix "@"| "!@"| ""
---@field query string
---@field replaceStart integer  0-based byte offset of the replaced token start.
---@field replaceEnd integer  0-based byte offset of the cursor (end of query).

---@class TacticalNoteAutocompleteCandidate
---@field kind "member"|"placeholder"|"tag"
---@field insertValue string
---@field displayText string
---@field badge string
---@field r number
---@field g number
---@field b number

local ROLE_ORDER = {
    TANK = 1,
    HEALER = 2,
    DAMAGER = 3,
    NONE = 4,
}

---@param hex string
---@return { r: number, g: number, b: number }
local function HexToRgb(hex)
    return {
        r = tonumber(hex:sub(1, 2), 16) / 255,
        g = tonumber(hex:sub(3, 4), 16) / 255,
        b = tonumber(hex:sub(5, 6), 16) / 255,
    }
end

local COLORS = Syntax.COLORS
local COLOR_RGB = {
    TANK = HexToRgb(COLORS.TANK),
    HEALER = HexToRgb(COLORS.HEALER),
    DPS = HexToRgb(COLORS.DPS),
    DISTANCE = HexToRgb(COLORS.DISTANCE),
    ALL = HexToRgb(COLORS.ALL),
    GROUP = HexToRgb(COLORS.GROUP),
    PLAYER = HexToRgb(COLORS.PLAYER),
    WARNING = HexToRgb(COLORS.WARNING),
}

local BUILTIN_TAGS = {
    { key = "tank", alias = "t", color = COLOR_RGB.TANK, labelKey = "ROLE_TANK" },
    { key = "healer", alias = "h", color = COLOR_RGB.HEALER, labelKey = "ROLE_HEALER" },
    { key = "dps", alias = "d", color = COLOR_RGB.DPS, labelKey = "ROLE_DAMAGER" },
    { key = "melee", alias = "m", color = COLOR_RGB.DISTANCE, labelKey = "ROLE_MELEE" },
    { key = "ranged", alias = "r", color = COLOR_RGB.DISTANCE, labelKey = "ROLE_RANGED" },
    { key = "all", alias = nil, color = COLOR_RGB.ALL, labelKey = "TACTICAL_NOTE_TAG_ALL" },
}
for groupIndex = 1, 8 do
    BUILTIN_TAGS[#BUILTIN_TAGS + 1] = {
        key = "g" .. groupIndex,
        alias = nil,
        color = COLOR_RGB.GROUP,
        groupIndex = groupIndex,
    }
end

---@param role string|nil
---@return string|nil
local function GetRoleLabel(role)
    if role == "TANK" then
        return L.ROLE_TANK
    end
    if role == "HEALER" then
        return L.ROLE_HEALER
    end
    if role == "DAMAGER" then
        return L.ROLE_DAMAGER
    end
    return nil
end

---@param role string|nil
---@param subgroup number|nil
---@return string
local function FormatMemberBadge(role, subgroup)
    local roleLabel = GetRoleLabel(role)
    local hasSubgroup = type(subgroup) == "number" and subgroup >= 1
    if roleLabel and hasSubgroup then
        return string.format(L.TACTICAL_NOTE_MEMBER_BADGE, roleLabel, subgroup)
    end
    if roleLabel then
        return roleLabel
    end
    if hasSubgroup then
        return string.format(L.TACTICAL_NOTE_TAG_GROUP, subgroup)
    end
    return ""
end

---@param value string|nil
---@param queryLower string
---@return integer|nil  1 = prefix match, 2 = substring match, nil = no match.
local function MatchTier(value, queryLower)
    if type(value) ~= "string" or value == "" then
        return nil
    end
    local lower = value:lower()
    if lower:sub(1, #queryLower) == queryLower then
        return 1
    end
    if lower:find(queryLower, 1, true) ~= nil then
        return 2
    end
    return nil
end

---@param best integer|nil
---@param candidate integer|nil
---@return integer|nil
local function MinTier(best, candidate)
    if not candidate then
        return best
    end
    if not best or candidate < best then
        return candidate
    end
    return best
end

---Extracts an active `@` / `!@` autocomplete context at `rawCaret` (0-based byte offset).
---Triggers only after a closed leading `{time:...}` block on non-comment lines when the caret is at token end.
---@param rawText string
---@param rawCaret integer
---@return TacticalNoteAutocompleteContext|nil
function Autocomplete.ExtractContext(rawText, rawCaret)
    if type(rawText) ~= "string" or rawText == "" then
        return nil
    end
    local caret = math.max(0, math.min(tonumber(rawCaret) or 0, #rawText))
    if caret == 0 then
        return nil
    end
    local nextChar = rawText:sub(caret + 1, caret + 1)
    if nextChar ~= "" and not nextChar:match("^[ \t\r\n]$") then
        return nil
    end

    local lineStart = 1
    for i = caret, 1, -1 do
        if rawText:byte(i) == 10 then
            lineStart = i + 1
            break
        end
    end
    local nextNewline = rawText:find("\n", caret + 1, true)
    local lineEnd = nextNewline and (nextNewline - 1) or #rawText
    local lineText = rawText:sub(lineStart, lineEnd)

    local code, _, commentStart = Comments.SplitLine(lineText)
    local caretInLine = caret - (lineStart - 1)
    if commentStart and caretInLine >= commentStart then
        return nil
    end

    local mapping = Placeholders.ParseMappingLine(code)
    if mapping then
        if caretInLine < mapping.rhsStart then
            return nil
        end
        local afterEq = code:sub(mapping.rhsStart, caretInLine)
        if afterEq == "" then
            return nil
        end
        local token = afterEq:match("([^ \t]+)$")
        if token then
            return {
                prefix = "",
                query = token,
                replaceStart = caret - #token,
                replaceEnd = caret,
            }
        end
        return {
            prefix = "",
            query = "",
            replaceStart = caret,
            replaceEnd = caret,
        }
    end

    local innerStart = code:match("^%s*{[Tt][Ii][Mm][Ee]:()")
    if not innerStart then
        return nil
    end
    local closePos = code:find("}", innerStart, true)
    if not closePos then
        return nil
    end
    if caretInLine <= closePos then
        return nil
    end

    local afterTime = code:sub(closePos + 1, caretInLine)
    local token = afterTime:match("([^ \t]+)$")
    if not token then
        return nil
    end

    local prefix, query
    if token:sub(1, 2) == "!@" then
        prefix = "!@"
        query = token:sub(3)
    elseif token:sub(1, 1) == "@" then
        prefix = "@"
        query = token:sub(2)
    else
        return nil
    end

    return {
        prefix = prefix,
        query = query,
        replaceStart = caret - #token,
        replaceEnd = caret,
    }
end

---@return table[]
local function BuildSoloPlayerMembers()
    local fullName = Player.GetFullName()
    if type(fullName) ~= "string" or fullName == "" then
        return {}
    end
    local shortName = fullName:match("^([^%-]+)") or fullName
    return {
        {
            name = shortName,
            fullName = fullName,
            classFile = Player.GetClassFile(),
            role = Player.GetRole(),
            subgroup = nil,
        },
    }
end

---Builds filtered and ranked autocomplete candidates from note placeholders, group members, and built-in tags.
---When solo (not in a group and no `membersOverride`), includes the player themselves as a member candidate.
---When `prefix == ""` (mapping-line RHS), returns roster members only.
---@param query string|nil
---@param prefix "@"| "!@"| ""|nil
---@param membersOverride table[]|nil  Optional roster list for testing; defaults to group or solo player.
---@param rawText string|nil  Optional raw note text for resolving note-defined placeholders.
---@return TacticalNoteAutocompleteCandidate[]
function Autocomplete.GetCandidates(query, prefix, membersOverride, rawText)
    local activePrefix = (prefix == "!@" or prefix == "") and prefix or "@"
    local queryLower = type(query) == "string" and query:lower() or ""
    local hasQuery = queryLower ~= ""
    local members
    local hasRoster
    if membersOverride ~= nil then
        members = membersOverride
        hasRoster = #members > 0
    else
        members = Group.GetGroupMembers()
        hasRoster = #members > 0
        if not hasRoster then
            members = BuildSoloPlayerMembers()
        end
    end

    local shortCounts = {}
    for _, member in ipairs(members) do
        if type(member.name) == "string" and member.name ~= "" then
            local shortName = member.name:match("^([^%-]+)") or member.name
            local key = shortName:lower()
            shortCounts[key] = (shortCounts[key] or 0) + 1
        end
    end

    local memberColorByKey = {}
    local memberEntries = {}
    for _, member in ipairs(members) do
        if type(member.name) == "string" and member.name ~= "" then
            local shortName = member.name:match("^([^%-]+)") or member.name
            local isDuplicate = (shortCounts[shortName:lower()] or 0) > 1
            local insertValue
            if isDuplicate and type(member.fullName) == "string" and member.fullName ~= "" then
                insertValue = member.fullName
            elseif isDuplicate then
                insertValue = member.name
            else
                insertValue = shortName
            end

            local color = Unit.GetClassColor(member.classFile) or COLOR_RGB.PLAYER
            if type(member.fullName) == "string" and member.fullName ~= "" then
                memberColorByKey[member.fullName:lower()] = color
            end
            memberColorByKey[member.name:lower()] = color
            local shortKey = shortName:lower()
            if memberColorByKey[shortKey] == nil then
                memberColorByKey[shortKey] = color
            end

            local tier = 1
            if hasQuery then
                tier = MinTier(nil, MatchTier(insertValue, queryLower))
                tier = MinTier(tier, MatchTier(member.name, queryLower))
                tier = MinTier(tier, MatchTier(member.fullName, queryLower))
            end

            if tier then
                memberEntries[#memberEntries + 1] = {
                    tier = tier,
                    roleOrder = ROLE_ORDER[member.role] or ROLE_ORDER.NONE,
                    subgroup = type(member.subgroup) == "number" and member.subgroup or 99,
                    classFile = type(member.classFile) == "string" and member.classFile or "",
                    sortName = insertValue:lower(),
                    candidate = {
                        kind = "member",
                        insertValue = insertValue,
                        displayText = activePrefix .. insertValue,
                        badge = FormatMemberBadge(member.role, member.subgroup),
                        r = color.r,
                        g = color.g,
                        b = color.b,
                    },
                }
            end
        end
    end

    table.sort(memberEntries, function(a, b)
        if a.tier ~= b.tier then
            return a.tier < b.tier
        end
        if a.roleOrder ~= b.roleOrder then
            return a.roleOrder < b.roleOrder
        end
        if a.subgroup ~= b.subgroup then
            return a.subgroup < b.subgroup
        end
        if a.classFile ~= b.classFile then
            return a.classFile < b.classFile
        end
        return a.sortName < b.sortName
    end)

    if activePrefix == "" then
        local results = {}
        for targetTier = 1, 2 do
            for _, entry in ipairs(memberEntries) do
                if entry.tier == targetTier then
                    results[#results + 1] = entry.candidate
                end
            end
        end
        return results
    end

    local placeholderEntries = {}
    if type(rawText) == "string" and rawText ~= "" then
        local placeholderMap = Placeholders.ParseNote(rawText)
        for _, def in ipairs(placeholderMap.ordered) do
            local tier = 1
            if hasQuery then
                tier = MinTier(nil, MatchTier(def.name, queryLower))
                for _, playerName in ipairs(def.players) do
                    tier = MinTier(tier, MatchTier(playerName, queryLower))
                end
            end
            if tier then
                local color
                local badge
                if #def.players == 0 then
                    color = COLOR_RGB.WARNING
                    badge = L.TACTICAL_NOTE_PLACEHOLDER_UNASSIGNED
                else
                    badge = table.concat(def.players, " ")
                    if not hasRoster then
                        if #def.players == 1 then
                            color = memberColorByKey[def.players[1]:lower()] or COLOR_RGB.PLAYER
                        else
                            color = COLOR_RGB.PLAYER
                        end
                    elseif #def.players == 1 then
                        color = memberColorByKey[def.players[1]:lower()] or COLOR_RGB.WARNING
                    else
                        color = COLOR_RGB.WARNING
                        for _, playerName in ipairs(def.players) do
                            if memberColorByKey[playerName:lower()] then
                                color = COLOR_RGB.PLAYER
                                break
                            end
                        end
                    end
                end
                placeholderEntries[#placeholderEntries + 1] = {
                    tier = tier,
                    candidate = {
                        kind = "placeholder",
                        insertValue = def.name,
                        displayText = activePrefix .. def.name,
                        badge = badge,
                        r = color.r,
                        g = color.g,
                        b = color.b,
                    },
                }
            end
        end
    end

    local tagEntries = {}
    for index, tag in ipairs(BUILTIN_TAGS) do
        local badge = tag.groupIndex and string.format(L.TACTICAL_NOTE_TAG_GROUP, tag.groupIndex) or L[tag.labelKey]
        local tier = 1
        if hasQuery then
            tier = MinTier(nil, MatchTier(tag.key, queryLower))
            tier = MinTier(tier, MatchTier(tag.alias, queryLower))
            tier = MinTier(tier, MatchTier(badge, queryLower))
        end
        if tier then
            tagEntries[#tagEntries + 1] = {
                tier = tier,
                order = index,
                candidate = {
                    kind = "tag",
                    insertValue = tag.key,
                    displayText = activePrefix .. tag.key,
                    badge = badge,
                    r = tag.color.r,
                    g = tag.color.g,
                    b = tag.color.b,
                },
            }
        end
    end

    local results = {}
    for targetTier = 1, 2 do
        for _, entry in ipairs(placeholderEntries) do
            if entry.tier == targetTier then
                results[#results + 1] = entry.candidate
            end
        end
        for _, entry in ipairs(memberEntries) do
            if entry.tier == targetTier then
                results[#results + 1] = entry.candidate
            end
        end
        for _, entry in ipairs(tagEntries) do
            if entry.tier == targetTier then
                results[#results + 1] = entry.candidate
            end
        end
    end
    return results
end

---Replaces the active `@` / `!@` token in `rawText` with `insertValue`, adding a trailing space when needed.
---@param rawText string
---@param context TacticalNoteAutocompleteContext
---@param insertValue string
---@return string nextText, integer nextCaret
function Autocomplete.ApplyCompletion(rawText, context, insertValue)
    local before = rawText:sub(1, context.replaceStart)
    local after = rawText:sub(context.replaceEnd + 1)
    local inserted = context.prefix .. insertValue
    local nextChar = after:sub(1, 1)
    local trailingSpace = (nextChar == " " or nextChar == "\t") and "" or " "
    local nextText = before .. inserted .. trailingSpace .. after
    local nextCaret = #before + #inserted + #trailingSpace
    return nextText, nextCaret
end
