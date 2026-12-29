local Loader = require("helpers.loader")

describe("TacticalNote _Sync", function()
    local ns, TacticalNote, Sync, AddonMessage, Group, Player, Timer
    local printed, statusCalls

    before_each(function()
        ns = Loader.Load()
        ns.Modules.Start(ns.Database.Load(nil))
        TacticalNote = ns.Modules.Get("TacticalNote")
        Sync = ns.Modules.Internals("TacticalNote").Sync
        AddonMessage = ns.Api.AddonMessage
        Group = ns.Api.Group
        Player = ns.Api.Player
        Timer = ns.Api.Timer

        printed = {}
        ns.Util.Print = function(msg)
            printed[#printed + 1] = msg
        end

        statusCalls = {}
        TacticalNote.RenderStatusBar = function(text, isError)
            statusCalls[#statusCalls + 1] = { text = text, isError = isError == true }
        end

        Player.fullName = "Leader-Realm"
        Group.inRaid = true
        Group.raidChatType = "RAID"
        Group.isRaidLeader = true
        Group.isLeaderOrAssistant = true
        Group.raidLeaderFullName = "Leader-Realm"

        ns.Api.MessageProtocolComm.Enable()
        Sync.Enable()
    end)

    after_each(function()
        Sync.Reset()
    end)

    describe("snapshot codec and multipart framing", function()
        it("round-trips multiline UTF-8 notes containing pipes, percents, and line breaks", function()
            local originalText = "@分摊 = 张三 李四\n{time:0:30} @all 100% 减伤 | 集合\r\n{time:1:10,p2} @healer 抬血"
            local body, err = Sync.EncodeSnapshot({
                encounterID = 3420,
                difficulty = TacticalNote.DIFF_MYTHIC,
                name = "史诗|开荒%轴",
                text = originalText,
            })
            assert.is_nil(err)
            assert.equals("string", type(body))
            assert.is_nil(body:find("\n", 1, true))
            assert.is_nil(body:find("\r", 1, true))

            local decoded, decodeErr = Sync.DecodeSnapshot(body)
            assert.is_nil(decodeErr)
            assert.equals(3420, decoded.encounterID)
            assert.equals(TacticalNote.DIFF_MYTHIC, decoded.difficulty)
            assert.equals("史诗|开荒%轴", decoded.name)
            assert.equals(originalText, decoded.text)
        end)

        it("rejects malformed snapshots, invalid escapes, and unknown encounters", function()
            assert.is_nil(Sync.DecodeSnapshot(""))
            assert.is_nil(Sync.DecodeSnapshot("3420|16|only_three"))
            assert.is_nil(Sync.DecodeSnapshot("999999|16|name|text"))
            assert.is_nil(Sync.DecodeSnapshot("3420|99|name|text"))
            assert.is_nil(Sync.DecodeSnapshot("3420|16|bad%|text"))
            assert.is_nil(Sync.DecodeSnapshot("3420|16|name|bad%x"))
        end)

        it("chunks long notes within 255 bytes and reassembles out-of-order parts", function()
            local longText = string.rep("{time:0:30} @all 减伤技能安排与站位说明\n", 25)
            local body = Sync.EncodeSnapshot({
                encounterID = 3420,
                difficulty = TacticalNote.DIFF_HEROIC,
                name = "长战术板",
                text = longText,
            })
            local payloads, err = Sync.WrapSnapshot(body, "a1")
            assert.is_nil(err)
            assert.is_true(#payloads > 2)

            for _, payload in ipairs(payloads) do
                local wire = ns.MessageProtocol.Encode(
                    ns.MessageProtocol.TYPE_EVENT,
                    Sync.TOPIC,
                    ns.MessageProtocol.EVENT_CORRELATION_ID,
                    payload
                )
                assert.equals("string", type(wire))
                assert.is_true(#wire <= ns.MessageProtocol.MAX_MESSAGE_LENGTH)
            end

            -- Deliver out of order with a duplicate identical chunk.
            local assembled = nil
            for i = #payloads, 1, -1 do
                local res, reason = Sync.Collect("Assist-Realm", payloads[i])
                assert.is_nil(reason)
                if i == #payloads then
                    local dupRes, dupReason = Sync.Collect("Assist-Realm", payloads[i])
                    assert.is_nil(dupRes)
                    assert.is_nil(dupReason)
                end
                if res then
                    assembled = res
                end
            end

            assert.equals(body, assembled)
        end)

        it("drops incomplete reassembly after timeout and rejects conflicting chunks", function()
            local longText = string.rep("line of tactical note text\n", 20)
            local body = Sync.EncodeSnapshot({
                encounterID = 3420,
                difficulty = TacticalNote.DIFF_MYTHIC,
                name = "Timeout",
                text = longText,
            })
            local payloads = Sync.WrapSnapshot(body, "b2")
            assert.is_true(#payloads >= 2)

            -- Start receiving part 1 then let timeout expire.
            local res, reason = Sync.Collect("Assist-Realm", payloads[1])
            assert.is_nil(res)
            assert.is_nil(reason)
            Timer.Advance(Sync.REASSEMBLY_TIMEOUT + 1)

            -- Part 2 alone after timeout does not complete.
            res, reason = Sync.Collect("Assist-Realm", payloads[2])
            assert.is_nil(res)
            assert.is_nil(reason)

            -- Conflicting duplicate chunk for the same part is rejected.
            local conflictPayload = "1|b2|2|" .. tostring(#payloads) .. "|tampered"
            res, reason = Sync.Collect("Assist-Realm", conflictPayload)
            assert.is_nil(res)
            assert.equals("malformed", reason)
        end)

        it("rejects oversized notes exceeding MAX_TOTAL_PARTS", function()
            local hugeText = string.rep("x", 30000)
            local body = Sync.EncodeSnapshot({
                encounterID = 3420,
                difficulty = TacticalNote.DIFF_MYTHIC,
                name = "Huge",
                text = hugeText,
            })
            local payloads, reason = Sync.WrapSnapshot(body)
            assert.is_nil(payloads)
            assert.equals("too_large", reason)
        end)
    end)

    describe("sender authorization and pacing", function()
        it("rejects raid assistants, regular members, and outside-raid sends", function()
            TacticalNote:CreateNote(3420, {
                kind = TacticalNote.KIND_RAID,
                difficulty = TacticalNote.DIFF_MYTHIC,
                name = "史诗轴",
                text = "{time:0:10} @all 开爆发",
                enabled = true,
            })

            -- Raid Assistant (not leader) is rejected.
            Group.isRaidLeader = false
            Group.isLeaderOrAssistant = true
            local ok, msg = TacticalNote:SyncActiveRaidNote(3420, TacticalNote.DIFF_MYTHIC)
            assert.is_false(ok)
            assert.equals(ns.L.TACTICAL_NOTE_SYNC_NO_PERMISSION, msg)
            assert.equals(0, #AddonMessage.sent)

            -- Regular member is rejected.
            Group.isLeaderOrAssistant = false
            ok, msg = TacticalNote:SyncActiveRaidNote(3420, TacticalNote.DIFF_MYTHIC)
            assert.is_false(ok)
            assert.equals(ns.L.TACTICAL_NOTE_SYNC_NO_PERMISSION, msg)
            assert.equals(0, #AddonMessage.sent)

            -- Outside raid.
            Group.inRaid = false
            Group.raidChatType = nil
            ok, msg = TacticalNote:SyncActiveRaidNote(3420, TacticalNote.DIFF_MYTHIC)
            assert.is_false(ok)
            assert.equals(ns.L.COMMON_NOT_IN_RAID, msg)
        end)

        it("allows Raid Leader to send single-part note over CONTROL traffic class", function()
            Group.isRaidLeader = true
            Group.raidChatType = "INSTANCE_CHAT"

            TacticalNote:CreateNote(3420, {
                kind = TacticalNote.KIND_RAID,
                difficulty = TacticalNote.DIFF_HEROIC,
                name = "英雄轴",
                text = "{time:0:15} @tank 换嘲",
                enabled = true,
            })

            local ok, msg = TacticalNote:SyncActiveRaidNote(3420, TacticalNote.DIFF_HEROIC)
            assert.is_true(ok)
            assert.equals(string.format(ns.L.TACTICAL_NOTE_SYNC_SENT, "英雄轴"), msg)
            assert.equals(1, #AddonMessage.sent)
            assert.equals(AddonMessage.PREFIX.CONTROL, AddonMessage.sent[1].prefix)
            assert.equals("INSTANCE_CHAT", AddonMessage.sent[1].chatType)
        end)

        it("paces multi-part sends, blocks concurrent sends, and retries throttle", function()
            TacticalNote:CreateNote(3420, {
                kind = TacticalNote.KIND_RAID,
                difficulty = TacticalNote.DIFF_MYTHIC,
                name = "长轴",
                text = string.rep("{time:0:20} @all 团减安排\n", 18),
                enabled = true,
            })

            local ok, msg = TacticalNote:SyncActiveRaidNote(3420, TacticalNote.DIFF_MYTHIC)
            assert.is_true(ok)
            assert.is_true(Sync.IsPublishing())
            assert.equals(1, #AddonMessage.sent)
            assert.is_true(msg:find("1/", 1, true) ~= nil)

            -- Concurrent sync while publishing is blocked.
            local ok2, msg2 = TacticalNote:SyncActiveRaidNote(3420, TacticalNote.DIFF_MYTHIC)
            assert.is_false(ok2)
            assert.equals(ns.L.TACTICAL_NOTE_SYNC_IN_PROGRESS, msg2)

            -- Simulate a single throttle on chunk 2, then succeed.
            AddonMessage.accepts = false
            AddonMessage.rejectReason = "AddonMessageThrottle"
            Timer.Advance(Sync.CHUNK_INTERVAL)
            assert.is_true(Sync.IsPublishing())

            AddonMessage.accepts = true
            Timer.Advance(Sync.THROTTLE_RETRY_DELAY)
            Timer.Advance(5)

            assert.is_false(Sync.IsPublishing())
            assert.is_true(#AddonMessage.sent >= 3)
            assert.equals(string.format(ns.L.TACTICAL_NOTE_SYNC_SENT, "长轴"), printed[#printed])
        end)

        it("reports AddOnMessageLockdown clearly and cleans up publishing state", function()
            TacticalNote:CreateNote(3420, {
                kind = TacticalNote.KIND_RAID,
                difficulty = TacticalNote.DIFF_MYTHIC,
                name = "史诗轴",
                text = "{time:0:10} @all 减伤",
                enabled = true,
            })

            AddonMessage.accepts = false
            AddonMessage.rejectReason = "AddOnMessageLockdown"
            local ok, msg = TacticalNote:SyncActiveRaidNote(3420, TacticalNote.DIFF_MYTHIC)
            assert.is_false(ok)
            assert.equals(ns.L.TACTICAL_NOTE_SYNC_LOCKED, msg)
            assert.is_false(Sync.IsPublishing())
        end)
    end)

    describe("receiver authorization and local note preservation", function()
        local function DeliverNote(sender, channel, entry)
            local body = Sync.EncodeSnapshot(entry)
            local payloads = Sync.WrapSnapshot(body)
            for _, payload in ipairs(payloads) do
                local wire = ns.MessageProtocol.Encode(
                    ns.MessageProtocol.TYPE_EVENT,
                    Sync.TOPIC,
                    ns.MessageProtocol.EVENT_CORRELATION_ID,
                    payload
                )
                AddonMessage.Deliver(AddonMessage.PREFIX.CONTROL, wire, channel, sender)
            end
        end

        it("ignores own echoes, non-leaders (including assistants), and non-raid channels", function()
            Player.fullName = "Member-Realm"
            Group.isRaidLeader = false
            Group.isLeaderOrAssistant = false

            local sample = {
                encounterID = 3420,
                difficulty = TacticalNote.DIFF_MYTHIC,
                name = "测试",
                text = "hello",
            }

            -- Own echo
            Group.raidLeaderFullName = "Member-Realm"
            DeliverNote("Member-Realm", "RAID", sample)
            assert.equals(0, #TacticalNote:ListNotes(3420, TacticalNote.KIND_RAID))

            -- Non-leader (including assistant / regular member)
            Group.raidLeaderFullName = "Leader-Realm"
            DeliverNote("Assist-Realm", "RAID", sample)
            DeliverNote("Random-Realm", "RAID", sample)
            assert.equals(0, #TacticalNote:ListNotes(3420, TacticalNote.KIND_RAID))

            -- Wrong channel (WHISPER instead of RAID)
            DeliverNote("Leader-Realm", "WHISPER", sample)
            assert.equals(0, #TacticalNote:ListNotes(3420, TacticalNote.KIND_RAID))
        end)

        it("creates and updates a dedicated synced plan while preserving local plans as standby", function()
            Player.fullName = "Member-Realm"
            Group.isRaidLeader = false
            Group.isLeaderOrAssistant = false

            local localPlan = TacticalNote:CreateNote(3420, {
                kind = TacticalNote.KIND_RAID,
                difficulty = TacticalNote.DIFF_MYTHIC,
                name = "我的本地方案",
                text = "local text stays intact",
                enabled = true,
            })

            local appliedEvents = {}
            local unsub = TacticalNote:OnSyncedNoteApplied(function(entry, sender)
                appliedEvents[#appliedEvents + 1] = { id = entry.id, name = entry.name, sender = sender }
            end)

            -- Sync from Raid Leader: creates synced plan, enables it, demotes local plan
            -- without modifying local text.
            DeliverNote("Leader-Realm", "RAID", {
                encounterID = 3420,
                difficulty = TacticalNote.DIFF_MYTHIC,
                name = "团长史诗轴v1",
                text = "{time:0:20} @all 第一次同步",
            })

            local slotNotes = TacticalNote:ListNotesForSlot(3420, TacticalNote.KIND_RAID, TacticalNote.DIFF_MYTHIC)
            assert.equals(2, #slotNotes)
            assert.is_false(localPlan.enabled)
            assert.equals("local text stays intact", localPlan.text)

            local active = TacticalNote:GetActiveNoteForSlot(3420, TacticalNote.KIND_RAID, TacticalNote.DIFF_MYTHIC)
            assert.is_true(active ~= nil)
            assert.is_true(active.synced)
            assert.equals("团长史诗轴v1", active.name)
            assert.equals("{time:0:20} @all 第一次同步", active.text)
            assert.equals(1, #appliedEvents)
            assert.equals("Leader-Realm", appliedEvents[1].sender)
            assert.equals(1, #printed)

            -- User switches back to local plan; next sync from Raid Leader updates the same synced entry in place.
            TacticalNote:UpdateNote(3420, localPlan.id, { enabled = true })
            assert.is_true(localPlan.enabled)
            assert.is_false(active.enabled)

            local syncedID = active.id
            DeliverNote("Leader-Realm", "RAID", {
                encounterID = 3420,
                difficulty = TacticalNote.DIFF_MYTHIC,
                name = "团长史诗轴v2",
                text = "{time:0:25} @healer 第二次同步",
            })

            slotNotes = TacticalNote:ListNotesForSlot(3420, TacticalNote.KIND_RAID, TacticalNote.DIFF_MYTHIC)
            assert.equals(2, #slotNotes)
            assert.is_false(localPlan.enabled)
            assert.equals("local text stays intact", localPlan.text)

            local updated = TacticalNote:GetActiveNoteForSlot(3420, TacticalNote.KIND_RAID, TacticalNote.DIFF_MYTHIC)
            assert.equals(syncedID, updated.id)
            assert.equals("团长史诗轴v2", updated.name)
            assert.equals("{time:0:25} @healer 第二次同步", updated.text)
            assert.equals(2, #appliedEvents)

            unsub()
        end)

        it("keeps Sync.Enable idempotent and does not duplicate message handlers", function()
            Player.fullName = "Member-Realm"
            Sync.Enable()
            Sync.Enable()

            local appliedCount = 0
            local unsub = TacticalNote:OnSyncedNoteApplied(function()
                appliedCount = appliedCount + 1
            end)

            DeliverNote("Leader-Realm", "RAID", {
                encounterID = 3420,
                difficulty = TacticalNote.DIFF_NORMAL,
                name = "普通轴",
                text = "{time:0:10} @all 集合",
            })

            assert.equals(1, appliedCount)
            unsub()
        end)
    end)
end)
