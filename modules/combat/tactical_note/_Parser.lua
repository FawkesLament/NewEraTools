-- Tactical Note runtime parser: compiles `{time:...}` lines and evaluates `@`-tag audience rules for the local player.
local _, ns = ...
local Group = ns.Api.Group
local Player = ns.Api.Player
local TacticalNote = ns.Modules.Get("TacticalNote")
local Internals = ns.Modules.Internals("TacticalNote")
local Comments = Internals.Comments
local Placeholders = Internals.Placeholders
local TimeBlock = Internals.TimeBlock

local Parser = {}
Internals.Parser = Parser

local SEGMENT_JOINER = " / "

-- Retail WoW specialization distance classification: all tanks and melee healers (Holy Paladin, Mistweaver Monk)
-- are classified as "melee"; all other healers and ranged DPS specs are classified as "ranged".
local SPEC_DISTANCE = {
    -- Death Knight
    [250] = "melee", -- Blood
    [251] = "melee", -- Frost
    [252] = "melee", -- Unholy
    -- Demon Hunter
    [577] = "melee", -- Havoc
    [581] = "melee", -- Vengeance
    [1480] = "ranged", -- Devourer
    -- Druid
    [102] = "ranged", -- Balance
    [103] = "melee", -- Feral
    [104] = "melee", -- Guardian
    [105] = "ranged", -- Restoration
    -- Evoker
    [1467] = "ranged", -- Devastation
    [1468] = "ranged", -- Preservation
    [1473] = "ranged", -- Augmentation
    -- Hunter
    [253] = "ranged", -- Beast Mastery
    [254] = "ranged", -- Marksmanship
    [255] = "melee", -- Survival
    -- Mage
    [62] = "ranged", -- Arcane
    [63] = "ranged", -- Fire
    [64] = "ranged", -- Frost
    -- Monk
    [268] = "melee", -- Brewmaster
    [269] = "melee", -- Windwalker
    [270] = "melee", -- Mistweaver
    -- Paladin
    [65] = "melee", -- Holy
    [66] = "melee", -- Protection
    [70] = "melee", -- Retribution
    -- Priest
    [256] = "ranged", -- Discipline
    [257] = "ranged", -- Holy
    [258] = "ranged", -- Shadow
    -- Rogue
    [259] = "melee", -- Assassination
    [260] = "melee", -- Outlaw
    [261] = "melee", -- Subtlety
    -- Shaman
    [262] = "ranged", -- Elemental
    [263] = "melee", -- Enhancement
    [264] = "ranged", -- Restoration
    -- Warlock
    [265] = "ranged", -- Affliction
    [266] = "ranged", -- Demonology
    [267] = "ranged", -- Destruction
    -- Warrior
    [71] = "melee", -- Arms
    [72] = "melee", -- Fury
    [73] = "melee", -- Protection
}

local MELEE_CLASSES = {
    DEATHKNIGHT = true,
    DEMONHUNTER = true,
    MONK = true,
    PALADIN = true,
    ROGUE = true,
    WARRIOR = true,
}

local RANGED_CLASSES = {
    EVOKER = true,
    HUNTER = true,
    MAGE = true,
    PRIEST = true,
    WARLOCK = true,
}

---@class TacticalNotePlayerContext
---@field fullName string|nil
---@field shortName string|nil
---@field fullNameLower string|nil
---@field shortNameLower string|nil
---@field role PlayerRole|nil
---@field classFile string|nil
---@field specializationId integer|nil
---@field distance "melee"|"ranged"|nil
---@field subgroup integer|nil

---@class TacticalNoteAlertEvent
---@field line integer
---@field seconds number
---@field phaseId string|nil
---@field persistPhase boolean
---@field leadSeconds number
---@field voiceCountdown 3|4|5|nil
---@field text string
---@field fullText string
---@field matchedText string|nil
---@field isMine boolean

---@class TacticalNoteParseOptions
---@field encounterID integer|nil
---@field defaultLeadTime number|nil
---@field playerContext TacticalNotePlayerContext|nil
---@field includeAll boolean|nil

---@param specID integer|nil
---@param role PlayerRole|nil
---@param classFile string|nil
---@return "melee"|"ranged"|nil
function Parser.ResolveDistance(specID, role, classFile)
    if type(specID) == "number" and SPEC_DISTANCE[specID] then
        return SPEC_DISTANCE[specID]
    end
    if role == "TANK" then
        return "melee"
    end
    if role == "HEALER" then
        if classFile == "PALADIN" or classFile == "MONK" then
            return "melee"
        end
        return "ranged"
    end
    if type(classFile) == "string" then
        if MELEE_CLASSES[classFile] then
            return "melee"
        end
        if RANGED_CLASSES[classFile] then
            return "ranged"
        end
    end
    return nil
end

---@param fullName string|nil
---@return string|nil shortName
local function ExtractShortName(fullName)
    if type(fullName) ~= "string" or fullName == "" then
        return nil
    end
    return fullName:match("^([^%-]+)") or fullName
end

---@param playerFullName string|nil
---@param playerGUID string|nil
---@return integer|nil
local function ResolvePlayerSubgroup(playerFullName, playerGUID)
    local fullLower = type(playerFullName) == "string" and playerFullName:lower() or nil
    for _, member in ipairs(Group.GetGroupMembers()) do
        if playerGUID and member.guid and member.guid == playerGUID then
            return member.subgroup
        end
        if fullLower and type(member.fullName) == "string" and member.fullName:lower() == fullLower then
            return member.subgroup
        end
    end
    return nil
end

---Captures the local player's identity, role, distance classification, and raid subgroup for audience matching.
---@return TacticalNotePlayerContext
function Parser.BuildPlayerContext()
    local fullName = Player.GetFullName()
    local shortName = ExtractShortName(fullName)
    local role = Player.GetRole()
    local classFile = Player.GetClassFile()
    local specID = Player.GetSpecializationId()
    local subgroup = ResolvePlayerSubgroup(fullName, Player.GetGUID())

    return {
        fullName = fullName,
        shortName = shortName,
        fullNameLower = fullName and fullName:lower() or nil,
        shortNameLower = shortName and shortName:lower() or nil,
        role = role,
        classFile = classFile,
        specializationId = specID,
        distance = Parser.ResolveDistance(specID, role, classFile),
        subgroup = subgroup,
    }
end

---@param raw table
---@return TacticalNotePlayerContext
local function NormalizePlayerContext(raw)
    local fullName = type(raw.fullName) == "string" and raw.fullName ~= "" and raw.fullName or nil
    local shortName = type(raw.shortName) == "string" and raw.shortName ~= "" and raw.shortName
        or ExtractShortName(fullName)
    local distance = raw.distance
    if distance == nil then
        distance = Parser.ResolveDistance(raw.specializationId, raw.role, raw.classFile)
    end
    return {
        fullName = fullName,
        shortName = shortName,
        fullNameLower = fullName and fullName:lower() or nil,
        shortNameLower = shortName and shortName:lower() or nil,
        role = raw.role,
        classFile = raw.classFile,
        specializationId = raw.specializationId,
        distance = distance,
        subgroup = type(raw.subgroup) == "number" and raw.subgroup or nil,
    }
end

---@param playerName string
---@param playerCtx TacticalNotePlayerContext
---@return boolean
local function MatchesPlayerName(playerName, playerCtx)
    if type(playerName) ~= "string" or playerName == "" then
        return false
    end
    local target = playerName:lower()
    if target:find("-", 1, true) then
        return playerCtx.fullNameLower ~= nil and playerCtx.fullNameLower == target
    end
    return (playerCtx.shortNameLower ~= nil and playerCtx.shortNameLower == target)
        or (playerCtx.fullNameLower ~= nil and playerCtx.fullNameLower == target)
end

---@param tagName string
---@param playerCtx TacticalNotePlayerContext
---@param placeholderMap TacticalNotePlaceholderMap
---@return boolean
local function MatchesTag(tagName, playerCtx, placeholderMap)
    if type(tagName) ~= "string" or tagName == "" then
        return false
    end
    local lower = tagName:lower()
    if lower == "all" then
        return true
    end
    if lower == "tank" or lower == "t" then
        return playerCtx.role == "TANK"
    end
    if lower == "healer" or lower == "h" then
        return playerCtx.role == "HEALER"
    end
    if lower == "dps" or lower == "d" then
        return playerCtx.role == "DAMAGER"
    end
    if lower == "melee" or lower == "m" then
        return playerCtx.distance == "melee"
    end
    if lower == "ranged" or lower == "r" then
        return playerCtx.distance == "ranged"
    end
    local groupNum = lower:match("^g([1-8])$")
    if groupNum then
        return playerCtx.subgroup == tonumber(groupNum)
    end

    local placeholder = Placeholders.Resolve(placeholderMap, tagName)
    if placeholder then
        for _, memberName in ipairs(placeholder.players) do
            if MatchesPlayerName(memberName, playerCtx) then
                return true
            end
        end
        return false
    end

    return MatchesPlayerName(tagName, playerCtx)
end

---@param body string
---@return { includes: string[], excludes: string[], text: string }[]
local function ParseAudienceSegments(body)
    local segments = {}
    local current = nil
    local inTagRun = false
    local pos = 1
    local len = #body

    while pos <= len do
        local wsEnd = body:match("^[ \t\r]*()", pos) or pos
        local tokenEnd = body:match("^[^ \t\r]+()", wsEnd)
        if not tokenEnd then
            break
        end
        local token = body:sub(wsEnd, tokenEnd - 1)
        local isExclude = token:sub(1, 2) == "!@" and #token > 2
        local isInclude = (not isExclude) and token:sub(1, 1) == "@" and #token > 1

        if isExclude or isInclude then
            if not inTagRun then
                current = {
                    includes = {},
                    excludes = {},
                    textStart = nil,
                    textEnd = nil,
                }
                segments[#segments + 1] = current
                inTagRun = true
            end
            if isExclude then
                current.excludes[#current.excludes + 1] = token:sub(3)
            else
                current.includes[#current.includes + 1] = token:sub(2)
            end
        elseif current ~= nil then
            inTagRun = false
            if current.textStart == nil then
                current.textStart = wsEnd
            end
            current.textEnd = tokenEnd - 1
        end
        pos = tokenEnd
    end

    local result = {}
    for _, seg in ipairs(segments) do
        if seg.textStart ~= nil and seg.textEnd ~= nil and seg.textEnd >= seg.textStart then
            local text = body:sub(seg.textStart, seg.textEnd)
            if text ~= "" then
                result[#result + 1] = {
                    includes = seg.includes,
                    excludes = seg.excludes,
                    text = text,
                }
            end
        end
    end
    return result
end

---@param segment { includes: string[], excludes: string[], text: string }
---@param playerCtx TacticalNotePlayerContext
---@param placeholderMap TacticalNotePlaceholderMap
---@return boolean
local function MatchesSegment(segment, playerCtx, placeholderMap)
    local included = false
    if #segment.includes == 0 then
        -- Exclusion-only segment (e.g. `!@Alice ...`) implicitly targets `@all`.
        included = true
    else
        for _, tagName in ipairs(segment.includes) do
            if MatchesTag(tagName, playerCtx, placeholderMap) then
                included = true
                break
            end
        end
    end
    if not included then
        return false
    end
    for _, tagName in ipairs(segment.excludes) do
        if MatchesTag(tagName, playerCtx, placeholderMap) then
            return false
        end
    end
    return true
end

---Parses `rawText` and returns all callout alert events targeting the local player (or `opts.playerContext`).
---Skips lines without valid `{time:...}` blocks, `seconds <= 0`, or no matching `@`-segments.
---@param rawText string|nil
---@param opts TacticalNoteParseOptions|nil
---@return TacticalNoteAlertEvent[]
function Parser.ParseNote(rawText, opts)
    if type(rawText) ~= "string" or rawText == "" then
        return {}
    end
    opts = opts or {}
    local encounterID = opts.encounterID
    local defaultLeadTime = type(opts.defaultLeadTime) == "number"
            and opts.defaultLeadTime > TacticalNote.LEAD_TIME_MIN
            and opts.defaultLeadTime <= TacticalNote.LEAD_TIME_MAX
            and opts.defaultLeadTime
        or TacticalNote:GetDefaultLeadTime()
    local playerCtx = opts.playerContext and NormalizePlayerContext(opts.playerContext)
        or Parser.BuildPlayerContext()
    local placeholderMap = Placeholders.ParseNote(rawText)

    local includeAll = opts.includeAll == true
    local events = {}
    local lineIndex = 0
    local start = 1
    while true do
        lineIndex = lineIndex + 1
        local nlPos = rawText:find("\n", start, true)
        local line = nlPos and rawText:sub(start, nlPos - 1) or rawText:sub(start)
        local code = Comments.StripLine(line)
        local parsed = TimeBlock.ParseLine(code, encounterID)
        if parsed and not parsed.unclosed then
            local timeParam = parsed.params[1]
            if timeParam and timeParam.valid and type(timeParam.seconds) == "number" and timeParam.seconds > 0 then
                local phaseId = nil
                local persistPhase = false
                local leadSeconds = defaultLeadTime
                local voiceCountdown = nil
                local skipLine = false

                for index = 2, #parsed.params do
                    local param = parsed.params[index]
                    if param.valid then
                        if param.kind == "phase" and phaseId == nil then
                            phaseId = param.phaseId
                            persistPhase = param.persistPhase == true
                        elseif param.kind == "lead" and param.leadSeconds ~= nil then
                            leadSeconds = param.leadSeconds
                        elseif param.kind == "countdown" and param.voiceCountdown ~= nil then
                            voiceCountdown = param.voiceCountdown
                        end
                    elseif
                        param.kind == "phase"
                        and (
                            param.errorCode == "UNSUPPORTED_PHASE"
                            or param.errorCode == "UNREGISTERED_ENCOUNTER_PHASE"
                        )
                    then
                        -- Never fall back to pull-relative timing when a phase tag is unsupported or unregistered.
                        skipLine = true
                        break
                    end
                end

                if not skipLine then
                    local body = code:sub(parsed.closePos + 1)
                    local fullText = body:match("^[ \t\r]*(.-)[ \t\r]*$") or ""
                    local segments = ParseAudienceSegments(body)
                    local matchedTexts = {}
                    for _, segment in ipairs(segments) do
                        if MatchesSegment(segment, playerCtx, placeholderMap) then
                            matchedTexts[#matchedTexts + 1] = segment.text
                        end
                    end
                    if #matchedTexts > 0 then
                        local matchedText = table.concat(matchedTexts, SEGMENT_JOINER)
                        events[#events + 1] = {
                            line = lineIndex,
                            seconds = timeParam.seconds,
                            phaseId = phaseId,
                            persistPhase = persistPhase,
                            leadSeconds = leadSeconds,
                            voiceCountdown = voiceCountdown,
                            text = matchedText,
                            fullText = fullText,
                            matchedText = matchedText,
                            isMine = true,
                        }
                    elseif includeAll and fullText ~= "" then
                        events[#events + 1] = {
                            line = lineIndex,
                            seconds = timeParam.seconds,
                            phaseId = phaseId,
                            persistPhase = persistPhase,
                            leadSeconds = leadSeconds,
                            voiceCountdown = voiceCountdown,
                            text = fullText,
                            fullText = fullText,
                            matchedText = nil,
                            isMine = false,
                        }
                    end
                end
            end
        end

        if not nlPos then
            break
        end
        start = nlPos + 1
    end

    return events
end

---Parses `rawText` and returns all valid `{time:...}` timeline entries (both matched and unmatched).
---@param rawText string|nil
---@param opts TacticalNoteParseOptions|nil
---@return TacticalNoteAlertEvent[]
function Parser.ParseTimeline(rawText, opts)
    local merged = {
        encounterID = opts and opts.encounterID or nil,
        defaultLeadTime = opts and opts.defaultLeadTime or nil,
        playerContext = opts and opts.playerContext or nil,
        includeAll = true,
    }
    return Parser.ParseNote(rawText, merged)
end
