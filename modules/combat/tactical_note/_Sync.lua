-- Tactical Note raid sync: Raid-Leader-authorized multipart broadcast and silent apply over MessageProtocol.
local _, ns = ...
local L = ns.L
local Util = ns.Util
local Group = ns.Api.Group
local Player = ns.Api.Player
local Timer = ns.Api.Timer
local MessageProtocol = ns.MessageProtocol
local MessageProtocolComm = ns.Api.MessageProtocolComm

local TacticalNote = ns.Modules.Get("TacticalNote")
local Internals = ns.Modules.Internals("TacticalNote")

local Sync = {}
Internals.Sync = Sync

Sync.TOPIC = "tactical_note.sync"
Sync.PAYLOAD_VERSION = "1"
Sync.REASSEMBLY_TIMEOUT = 15
Sync.MAX_PENDING_SENDERS = 8
Sync.MAX_TOTAL_PARTS = 99
Sync.CHUNK_INTERVAL = 0.05
Sync.THROTTLE_RETRY_DELAY = 0.25
Sync.MAX_THROTTLE_RETRIES = 2

local SID_ALPHABET = "0123456789abcdefghijklmnopqrstuvwxyz"

local VALID_DIFFICULTIES = {
    [TacticalNote.DIFF_ANY] = true,
    [TacticalNote.DIFF_NORMAL] = true,
    [TacticalNote.DIFF_HEROIC] = true,
    [TacticalNote.DIFF_MYTHIC] = true,
}

local ESCAPE_MAP = {
    ["%"] = "%%",
    ["\n"] = "%n",
    ["\r"] = "%r",
    ["\0"] = "%0",
    ["|"] = "%p",
}

local UNESCAPE_MAP = {
    ["%"] = "%",
    ["n"] = "\n",
    ["r"] = "\r",
    ["0"] = "\0",
    ["p"] = "|",
}

local listening = false
local publishing = false
local sendGeneration = 0
local sendTimer = nil
local nextSid = 0
---@type table<string, TacticalNoteSyncPending>
local pendingBySender = {}
---@type string[]
local pendingOrder = {}

---@class TacticalNoteSyncSnapshot
---@field encounterID integer
---@field difficulty integer
---@field name string
---@field text string

---@class TacticalNoteSyncPart
---@field sid string
---@field part integer
---@field total integer
---@field chunk string

---@class TacticalNoteSyncPending
---@field sid string
---@field total integer
---@field chunks table<integer, string>
---@field received integer
---@field timer { Cancel: fun(self: unknown) }|nil

---@param text string
---@return string
local function EscapeField(text)
    return (text:gsub("[%%\n\r%z|]", ESCAPE_MAP))
end

---@param text string
---@return string|nil
---@return string|nil
local function UnescapeField(text)
    if type(text) ~= "string" then
        return nil, "malformed"
    end
    local out = {}
    local pos = 1
    local len = #text
    while pos <= len do
        local escPos = text:find("%", pos, true)
        if not escPos then
            out[#out + 1] = text:sub(pos)
            break
        end
        if escPos > pos then
            out[#out + 1] = text:sub(pos, escPos - 1)
        end
        if escPos >= len then
            return nil, "malformed"
        end
        local code = text:sub(escPos + 1, escPos + 1)
        local decoded = UNESCAPE_MAP[code]
        if not decoded then
            return nil, "malformed"
        end
        out[#out + 1] = decoded
        pos = escPos + 2
    end
    return table.concat(out)
end

---@param text string
---@param sep string
---@return string[]
local function SplitExact(text, sep)
    local parts = {}
    local start = 1
    while true do
        local index = text:find(sep, start, true)
        if not index then
            parts[#parts + 1] = text:sub(start)
            break
        end
        parts[#parts + 1] = text:sub(start, index - 1)
        start = index + 1
    end
    return parts
end

---@param sid string
---@param part integer
---@param total integer
---@return string
local function PartHeader(sid, part, total)
    return table.concat({ Sync.PAYLOAD_VERSION, sid, tostring(part), tostring(total), "" }, "|")
end

---@return string
local function NextSid()
    nextSid = (nextSid % 1296) + 1
    local n = nextSid - 1
    local high = math.floor(n / 36)
    local low = n % 36
    return SID_ALPHABET:sub(high + 1, high + 1) .. SID_ALPHABET:sub(low + 1, low + 1)
end

---@param reason string|nil
---@return string
local function FormatSendError(reason)
    if reason == "AddOnMessageLockdown" then
        return L.TACTICAL_NOTE_SYNC_LOCKED
    end
    if reason == "too_large" then
        return L.TACTICAL_NOTE_SYNC_TOO_LARGE
    end
    if type(reason) == "string" and reason ~= "" then
        return string.format(L.TACTICAL_NOTE_SYNC_FAILED, reason)
    end
    return L.TACTICAL_NOTE_SYNC_FAILED_GENERIC
end

---@param sender string
---@return string
local function ShortSenderName(sender)
    return sender:match("^([^%-]+)") or sender
end

---Encodes a Raid note entry into an escaped single-line snapshot body.
---@param entry TacticalNoteEntry
---@return string|nil body
---@return string|nil reason
function Sync.EncodeSnapshot(entry)
    if type(entry) ~= "table" then
        return nil, "malformed"
    end
    if type(entry.encounterID) ~= "number" or not TacticalNote:IsKnownEncounter(entry.encounterID) then
        return nil, "invalid_encounter"
    end
    if type(entry.difficulty) ~= "number" or not VALID_DIFFICULTIES[entry.difficulty] then
        return nil, "invalid_difficulty"
    end
    local name = type(entry.name) == "string" and entry.name or ""
    local text = type(entry.text) == "string" and entry.text or ""
    return table.concat({
        tostring(entry.encounterID),
        tostring(entry.difficulty),
        EscapeField(name),
        EscapeField(text),
    }, "|")
end

---Decodes a reassembled snapshot body into encounter, difficulty, name, and text.
---@param body string
---@return TacticalNoteSyncSnapshot|nil snapshot
---@return string|nil reason
function Sync.DecodeSnapshot(body)
    if type(body) ~= "string" or body == "" then
        return nil, "malformed"
    end
    local fields = SplitExact(body, "|")
    if #fields ~= 4 then
        return nil, "malformed"
    end
    local encText, diffText, rawName, rawText = fields[1], fields[2], fields[3], fields[4]
    if not encText:find("^%d+$") or not diffText:find("^%d+$") then
        return nil, "malformed"
    end
    local encounterID = tonumber(encText)
    local difficulty = tonumber(diffText)
    if not encounterID or not TacticalNote:IsKnownEncounter(encounterID) then
        return nil, "invalid_encounter"
    end
    if not difficulty or not VALID_DIFFICULTIES[difficulty] then
        return nil, "invalid_difficulty"
    end
    local name, nameErr = UnescapeField(rawName)
    if not name then
        return nil, nameErr
    end
    local text, textErr = UnescapeField(rawText)
    if not text then
        return nil, textErr
    end
    return {
        encounterID = encounterID,
        difficulty = difficulty,
        name = name,
        text = text,
    }
end

---Splits a snapshot body into one or more MessageProtocol-safe feature payloads.
---@param body string
---@param sid string|nil
---@return string[]|nil payloads
---@return string|nil reason
function Sync.WrapSnapshot(body, sid)
    if type(body) ~= "string" or body == "" then
        return nil, "malformed"
    end
    sid = sid or NextSid()
    if type(sid) ~= "string" or #sid ~= 2 or not sid:find("^[0-9a-z]+$") then
        return nil, "malformed"
    end

    local maxHeader = PartHeader(sid, Sync.MAX_TOTAL_PARTS, Sync.MAX_TOTAL_PARTS)
    local sampleWire = MessageProtocol.Encode(
        MessageProtocol.TYPE_EVENT,
        Sync.TOPIC,
        MessageProtocol.EVENT_CORRELATION_ID,
        maxHeader
    )
    if not sampleWire then
        return nil, "too_large"
    end
    local maxChunkBytes = MessageProtocol.MAX_MESSAGE_LENGTH - #sampleWire
    if maxChunkBytes < 1 then
        return nil, "too_large"
    end

    local chunks = {}
    local pos = 1
    local totalLen = #body
    while pos <= totalLen do
        local finish = math.min(pos + maxChunkBytes - 1, totalLen)
        chunks[#chunks + 1] = body:sub(pos, finish)
        if #chunks > Sync.MAX_TOTAL_PARTS then
            return nil, "too_large"
        end
        pos = finish + 1
    end

    local total = #chunks
    local payloads = {}
    for part, chunk in ipairs(chunks) do
        local payload = PartHeader(sid, part, total) .. chunk
        if
            not MessageProtocol.Encode(
                MessageProtocol.TYPE_EVENT,
                Sync.TOPIC,
                MessageProtocol.EVENT_CORRELATION_ID,
                payload
            )
        then
            return nil, "too_large"
        end
        payloads[part] = payload
    end
    return payloads
end

---Parses a single multipart feature payload header and chunk.
---@param payload string
---@return TacticalNoteSyncPart|nil part
---@return string|nil reason
function Sync.ParsePart(payload)
    if type(payload) ~= "string" then
        return nil, "malformed"
    end
    local fields = SplitExact(payload, "|")
    if #fields < 5 then
        return nil, "malformed"
    end
    local version, sid, partText, totalText = fields[1], fields[2], fields[3], fields[4]
    if version ~= Sync.PAYLOAD_VERSION then
        return nil, "unsupported_version"
    end
    if type(sid) ~= "string" or #sid ~= 2 or not sid:find("^[0-9a-z]+$") then
        return nil, "malformed"
    end
    if not partText:find("^%d+$") or not totalText:find("^%d+$") then
        return nil, "malformed"
    end
    local part = tonumber(partText)
    local total = tonumber(totalText)
    if not part or not total or part < 1 or total < 1 or part > total or total > Sync.MAX_TOTAL_PARTS then
        return nil, "malformed"
    end
    local header = PartHeader(sid, part, total)
    if payload:sub(1, #header) ~= header then
        return nil, "malformed"
    end
    return {
        sid = sid,
        part = part,
        total = total,
        chunk = payload:sub(#header + 1),
    }
end

---@param entry TacticalNoteSyncPending|nil
local function CancelPending(entry)
    if entry and entry.timer then
        entry.timer:Cancel()
        entry.timer = nil
    end
end

---@param sender string
local function DropSender(sender)
    local entry = pendingBySender[sender]
    if not entry then
        return
    end
    CancelPending(entry)
    pendingBySender[sender] = nil
    for index, name in ipairs(pendingOrder) do
        if name == sender then
            table.remove(pendingOrder, index)
            break
        end
    end
end

---@param sender string
local function TouchSender(sender)
    for index, name in ipairs(pendingOrder) do
        if name == sender then
            table.remove(pendingOrder, index)
            break
        end
    end
    pendingOrder[#pendingOrder + 1] = sender
    while #pendingOrder > Sync.MAX_PENDING_SENDERS do
        DropSender(pendingOrder[1])
    end
end

---Feeds one feature payload into per-sender reassembly. Returns the full body when all parts arrive.
---@param sender string
---@param payload string
---@return string|nil body
---@return string|nil reason
function Sync.Collect(sender, payload)
    local part, parseReason = Sync.ParsePart(payload)
    if not part then
        return nil, parseReason
    end
    if type(sender) ~= "string" or sender == "" then
        return nil, "malformed"
    end

    local existing = pendingBySender[sender]
    if existing and existing.sid ~= part.sid then
        DropSender(sender)
        existing = nil
    end

    if part.total == 1 then
        if existing then
            DropSender(sender)
        end
        if part.part ~= 1 then
            return nil, "malformed"
        end
        return part.chunk
    end

    if not existing then
        existing = {
            sid = part.sid,
            total = part.total,
            chunks = {},
            received = 0,
        }
        pendingBySender[sender] = existing
        TouchSender(sender)
        existing.timer = Timer.NewTimer(Sync.REASSEMBLY_TIMEOUT, function()
            DropSender(sender)
        end)
    elseif existing.total ~= part.total then
        DropSender(sender)
        return nil, "malformed"
    else
        TouchSender(sender)
    end

    local previous = existing.chunks[part.part]
    if previous then
        if previous ~= part.chunk then
            DropSender(sender)
            return nil, "malformed"
        end
        return nil
    end

    existing.chunks[part.part] = part.chunk
    existing.received = existing.received + 1
    if existing.received < existing.total then
        return nil
    end

    local pieces = {}
    for index = 1, existing.total do
        local chunk = existing.chunks[index]
        if type(chunk) ~= "string" then
            DropSender(sender)
            return nil, "malformed"
        end
        pieces[index] = chunk
    end
    DropSender(sender)
    return table.concat(pieces)
end

local function CancelActiveSend()
    sendGeneration = sendGeneration + 1
    publishing = false
    if sendTimer then
        sendTimer:Cancel()
        sendTimer = nil
    end
end

---Cancels any in-flight send and clears pending reassembly state.
function Sync.Reset()
    CancelActiveSend()
    while #pendingOrder > 0 do
        DropSender(pendingOrder[1])
    end
end

---Returns whether a multipart raid sync send is currently in progress.
---@return boolean
function Sync.IsPublishing()
    return publishing == true
end

---Broadcasts a Raid note entry to the raid (Raid Leader only).
---@param entry TacticalNoteEntry
---@return boolean ok
---@return string|nil message
function Sync.SendNote(entry)
    if type(entry) ~= "table" or entry.kind ~= TacticalNote.KIND_RAID then
        return false, L.TACTICAL_NOTE_SYNC_NO_ACTIVE
    end
    local channel = Group.GetRaidChatType()
    if not channel then
        return false, L.COMMON_NOT_IN_RAID
    end
    if not Group.IsPlayerRaidLeader() then
        return false, L.TACTICAL_NOTE_SYNC_NO_PERMISSION
    end
    if publishing then
        return false, L.TACTICAL_NOTE_SYNC_IN_PROGRESS
    end

    local body, encodeReason = Sync.EncodeSnapshot(entry)
    if not body then
        return false, FormatSendError(encodeReason)
    end
    local payloads, wrapReason = Sync.WrapSnapshot(body)
    if not payloads then
        return false, FormatSendError(wrapReason)
    end

    local total = #payloads
    local noteName = entry.name or L.TACTICAL_NOTE_DEFAULT_RAID_NAME

    local firstOk, firstReason = MessageProtocolComm.Send(
        MessageProtocol.TYPE_EVENT,
        Sync.TOPIC,
        MessageProtocol.EVENT_CORRELATION_ID,
        payloads[1],
        channel,
        { trafficClass = MessageProtocolComm.TrafficClass.CONTROL }
    )
    if not firstOk then
        return false, FormatSendError(firstReason)
    end

    if total == 1 then
        return true, string.format(L.TACTICAL_NOTE_SYNC_SENT, noteName)
    end

    sendGeneration = sendGeneration + 1
    local generation = sendGeneration
    publishing = true
    local nextIndex = 2
    local throttleRetries = 0

    local function SendNext()
        if generation ~= sendGeneration or not publishing then
            return
        end
        sendTimer = nil
        local liveChannel = Group.GetRaidChatType()
        if not liveChannel then
            CancelActiveSend()
            TacticalNote:UpdateStatusBar(L.COMMON_NOT_IN_RAID, true)
            Util.Print(L.COMMON_NOT_IN_RAID)
            return
        end

        local ok, reason = MessageProtocolComm.Send(
            MessageProtocol.TYPE_EVENT,
            Sync.TOPIC,
            MessageProtocol.EVENT_CORRELATION_ID,
            payloads[nextIndex],
            liveChannel,
            { trafficClass = MessageProtocolComm.TrafficClass.CONTROL }
        )
        if not ok then
            if reason == "AddonMessageThrottle" and throttleRetries < Sync.MAX_THROTTLE_RETRIES then
                throttleRetries = throttleRetries + 1
                sendTimer = Timer.NewTimer(Sync.THROTTLE_RETRY_DELAY, SendNext)
                return
            end
            CancelActiveSend()
            local errMsg = FormatSendError(reason)
            TacticalNote:UpdateStatusBar(errMsg, true)
            Util.Print(errMsg)
            return
        end

        throttleRetries = 0
        if nextIndex >= total then
            CancelActiveSend()
            local doneMsg = string.format(L.TACTICAL_NOTE_SYNC_SENT, noteName)
            TacticalNote:UpdateStatusBar(doneMsg, false)
            Util.Print(doneMsg)
            return
        end

        TacticalNote:UpdateStatusBar(string.format(L.TACTICAL_NOTE_SYNC_SENDING, nextIndex, total), false)
        nextIndex = nextIndex + 1
        sendTimer = Timer.NewTimer(Sync.CHUNK_INTERVAL, SendNext)
    end

    sendTimer = Timer.NewTimer(Sync.CHUNK_INTERVAL, SendNext)
    return true, string.format(L.TACTICAL_NOTE_SYNC_SENDING, 1, total)
end

---@param msg MessageProtocolMessage
local function OnSyncMessage(msg)
    if msg.type ~= MessageProtocol.TYPE_EVENT then
        return
    end
    local raidChannel = Group.GetRaidChatType()
    if not raidChannel or msg.channel ~= raidChannel then
        return
    end
    if msg.sender == Player.GetFullName() then
        return
    end
    local leader = Group.GetRaidLeaderFullName()
    if type(leader) ~= "string" or leader == "" or msg.sender ~= leader then
        return
    end

    local body, collectReason = Sync.Collect(msg.sender, msg.payload)
    if collectReason then
        if collectReason == "unsupported_version" then
            Util.Print(L.TACTICAL_NOTE_SYNC_RECEIVE_VERSION)
        else
            Util.Print(L.TACTICAL_NOTE_SYNC_RECEIVE_FAILED)
        end
        return
    end
    if not body then
        return
    end

    local snapshot = Sync.DecodeSnapshot(body)
    if not snapshot then
        Util.Print(L.TACTICAL_NOTE_SYNC_RECEIVE_FAILED)
        return
    end

    local applied = TacticalNote:ApplySyncedRaidNote(
        snapshot.encounterID,
        snapshot.difficulty,
        snapshot.name,
        snapshot.text,
        msg.sender
    )
    if not applied then
        Util.Print(L.TACTICAL_NOTE_SYNC_RECEIVE_FAILED)
        return
    end

    Util.Print(
        string.format(
            L.TACTICAL_NOTE_SYNC_RECEIVED,
            ShortSenderName(msg.sender),
            TacticalNote:GetEncounterName(snapshot.encounterID),
            TacticalNote.GetDifficultyLabel(snapshot.difficulty),
            applied.name
        )
    )
end

---Registers the raid sync MessageProtocol listener and binds the TacticalNote sync handler once.
function Sync.Enable()
    TacticalNote:SetSyncHandler(Sync.SendNote)
    if listening then
        return
    end
    listening = true
    MessageProtocol.RegisterHandler(Sync.TOPIC, OnSyncMessage)
end
