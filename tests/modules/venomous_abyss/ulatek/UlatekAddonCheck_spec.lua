local Loader = require("helpers.loader")

describe("Ulatek AddonCheck", function()
    local ns
    local Ulatek
    local AddonCheck
    local Player
    local Group
    local L

    local function InspectConfig()
        return AddonCheck.GetConfig(Ulatek.ADDON_CHECK_MODULE_ID)
    end

    before_each(function()
        ns = Loader.Load()
        ns.Modules.Start(ns.Database.Load(nil))
        Ulatek = ns.Modules.Get("Ulatek")
        AddonCheck = ns.AddonCheck
        Player = ns.Api.Player
        Group = ns.Api.Group
        L = ns.L
    end)

    it("registers on module init without opening the settings UI", function()
        assert.is_true(AddonCheck.IsRegistered(Ulatek.ADDON_CHECK_MODULE_ID))
        assert.equals("Ulatek", Ulatek.ADDON_CHECK_MODULE_ID)
        assert.is_true(AddonCheck.IsRegistered("Sszorak"))
    end)

    describe("assignment snapshot", function()
        it("reports the selected P2 group, P2.5 soak group, and soak encoding", function()
            Ulatek:SetP2Group(Ulatek.P2_GROUP_RIGHT)
            Ulatek:SetP25SoakGroup(Ulatek.P25_SOAK_C)
            Ulatek:SetP25SoakEncoding(Ulatek.P25_SOAK_ENCODING_DFT)
            local config = InspectConfig()
            assert.equals(Ulatek.P2_GROUP_RIGHT, config.p2Group)
            assert.equals(Ulatek.P25_SOAK_C, config.p25SoakGroup)
            assert.equals(Ulatek.P25_SOAK_ENCODING_DFT, config.p25SoakEncoding)
        end)

        it("does not mutate saved assignments", function()
            Ulatek:SetP2Group(Ulatek.P2_GROUP_RIGHT)
            local snapshot = InspectConfig()
            snapshot.p2Group = Ulatek.P2_GROUP_LEFT
            assert.equals(Ulatek.P2_GROUP_RIGHT, Ulatek:GetP2Group())
            assert.equals(Ulatek.P2_GROUP_RIGHT, InspectConfig().p2Group)
        end)

        it("fails safely on invalid assignments", function()
            Ulatek.db.p2Group = "middle"
            local config, err = InspectConfig()
            assert.is_nil(config)
            assert.equals("provider_failed", err)
            Ulatek.db.p2Group = Ulatek.P2_GROUP_LEFT
            Ulatek.db.p25SoakGroup = "left"
            config, err = InspectConfig()
            assert.is_nil(config)
            assert.equals("provider_failed", err)
            Ulatek.db.p25SoakGroup = Ulatek.P25_SOAK_A
            Ulatek.db.p25SoakEncoding = "unknown"
            config, err = InspectConfig()
            assert.is_nil(config)
            assert.equals("provider_failed", err)
        end)
    end)

    describe("serialization and request handling", function()
        it("encodes a complete snapshot within the 255-byte MessageProtocol limit", function()
            Ulatek:SetP2Group(Ulatek.P2_GROUP_RIGHT)
            Ulatek:SetP25SoakGroup(Ulatek.P25_SOAK_B)
            local config = InspectConfig()
            local body = assert(ns.AddonCheckCodec.EncodeValue(config))
            local payload = assert(
                ns.AddonCheckCodec.EncodeResponsePayload(
                    "ok",
                    Ulatek.ADDON_CHECK_MODULE_ID,
                    AddonCheck.GetVersion(),
                    body
                )
            )
            local wire =
                assert(ns.MessageProtocol.Encode(ns.MessageProtocol.TYPE_RESPONSE, AddonCheck.TOPIC, "ac1", payload))
            assert.is_true(#wire <= ns.MessageProtocol.MAX_MESSAGE_LENGTH)
            local decoded = assert(ns.AddonCheckCodec.DecodeValue(body, 1))
            assert.same(config, decoded)
        end)

        it("round-trips extra future fields without changing local settings", function()
            local config = InspectConfig()
            config.futureFlag = true
            config.futureGroup = "D"
            local body = assert(ns.AddonCheckCodec.EncodeValue(config))
            local decoded = assert(ns.AddonCheckCodec.DecodeValue(body, 1))
            assert.equals(true, decoded.futureFlag)
            assert.equals("D", decoded.futureGroup)
            assert.equals(Ulatek.P2_GROUP_LEFT, decoded.p2Group)
            assert.is_nil(Ulatek.ValidateAddonCheckConfig(decoded, InspectConfig()))
        end)

        it("answers a raid-leader Ulatek request without changing local settings", function()
            local AddonMessage = ns.Api.AddonMessage
            local MessageProtocol = ns.MessageProtocol
            ns.Api.MessageProtocolComm.Enable()
            Player.fullName = "Member-TestRealm"
            Group.raidLeaderFullName = "Leader-TestRealm"
            Ulatek:SetP2Group(Ulatek.P2_GROUP_RIGHT)
            Ulatek:SetP25SoakGroup(Ulatek.P25_SOAK_B)

            local requestWire = assert(
                MessageProtocol.Encode(
                    MessageProtocol.TYPE_REQUEST,
                    AddonCheck.TOPIC,
                    "ul1",
                    "1|" .. Ulatek.ADDON_CHECK_MODULE_ID
                )
            )
            AddonMessage.Deliver(ns.Api.MessageProtocolComm.PREFIX.CONTROL, requestWire, "RAID", "Leader-TestRealm")
            assert.equals(1, #AddonMessage.sent)
            local decoded = assert(MessageProtocol.Decode(AddonMessage.sent[1].message))
            assert.equals(AddonCheck.TOPIC, decoded.topic)
            local response = assert(ns.AddonCheckCodec.DecodeResponsePayload(decoded.payload))
            assert.equals("ok", response.status)
            assert.equals(Ulatek.ADDON_CHECK_MODULE_ID, response.moduleId)
            assert.equals(AddonCheck.GetVersion(), response.version)
            local config = assert(ns.AddonCheckCodec.DecodeValue(response.body, 1))
            assert.equals(Ulatek.P2_GROUP_RIGHT, config.p2Group)
            assert.equals(Ulatek.P25_SOAK_B, config.p25SoakGroup)
            assert.equals(Ulatek.P2_GROUP_RIGHT, Ulatek:GetP2Group())
            assert.equals(Ulatek.P25_SOAK_B, Ulatek:GetP25SoakGroup())
        end)
    end)

    describe("StartCheck permissions, timeout, and leavers", function()
        local function RaidAsLeader()
            ns.Api.MessageProtocolComm.Enable()
            Group.isRaidLeader = true
            Group.raidLeaderFullName = Player.GetFullName()
            Group.raidChatType = "RAID"
            Group.members = {
                {
                    name = "Player",
                    fullName = Player.GetFullName(),
                    guid = Player.GetGUID(),
                    subgroup = 1,
                    classFile = "DRUID",
                    role = "HEALER",
                },
                {
                    name = "Alpha",
                    fullName = "Alpha-TestRealm",
                    guid = "Player-1-AAAA0002",
                    subgroup = 1,
                    classFile = "MAGE",
                    role = "DAMAGER",
                },
            }
        end

        it("refuses to start when the player is not raid leader", function()
            Group.isRaidLeader = false
            Group.raidChatType = "RAID"
            local session, reason = AddonCheck.StartCheck(Ulatek.ADDON_CHECK_MODULE_ID)
            assert.is_nil(session)
            assert.equals("not_raid_leader", reason)
            assert.equals(0, #ns.Api.AddonMessage.sent)
        end)

        it("times out missing remotes and keeps a leaver on the fixed roster", function()
            RaidAsLeader()
            local session = assert(AddonCheck.StartCheck(Ulatek.ADDON_CHECK_MODULE_ID, { timeout = 1 }))
            assert.equals(AddonCheck.SessionStatus.RUNNING, session.status)
            assert.equals(AddonCheck.State.RESPONDED, session.results[Player.GetGUID()].state)
            assert.equals(AddonCheck.State.PENDING, session.results["Player-1-AAAA0002"].state)

            Group.members = { Group.members[1] }
            ns.Api.Timer.Advance(1)
            assert.equals(AddonCheck.SessionStatus.COMPLETED, session.status)
            assert.equals(AddonCheck.State.TIMED_OUT, session.results["Player-1-AAAA0002"].state)
            assert.equals(2, #session.roster)
        end)
    end)

    describe("result display", function()
        local AddonCheckPanel

        local function LoadPanel()
            ns.CollapsibleSection = ns.CollapsibleSection or {}
            ns.Layout = ns.Layout or {}
            ns.Widgets = ns.Widgets or {}
            assert(loadfile("ui/AddonCheckPanelModel.lua"))(Loader.ADDON_NAME, ns)
            assert(loadfile("ui/AddonCheckPanel.lua"))(Loader.ADDON_NAME, ns)
            AddonCheckPanel = ns.AddonCheckPanel
        end

        local function Result(state, extras)
            local result = { state = state }
            for key, value in pairs(extras or {}) do
                result[key] = value
            end
            return result
        end

        before_each(function()
            LoadPanel()
        end)

        it("formats P2 group, P2.5 soak, and encoding labels", function()
            assert.equals(L.COMMON_LEFT, Ulatek.FormatAddonCheckP2Group(Ulatek.P2_GROUP_LEFT))
            assert.equals(L.COMMON_RIGHT, Ulatek.FormatAddonCheckP2Group(Ulatek.P2_GROUP_RIGHT))
            assert.is_nil(Ulatek.FormatAddonCheckP2Group(nil))
            assert.equals(L.ULATEK_P25_SOAK_A, Ulatek.FormatAddonCheckP25Soak(Ulatek.P25_SOAK_A))
            assert.equals(L.ULATEK_P25_SOAK_B, Ulatek.FormatAddonCheckP25Soak(Ulatek.P25_SOAK_B))
            assert.equals(L.ULATEK_P25_SOAK_C, Ulatek.FormatAddonCheckP25Soak(Ulatek.P25_SOAK_C))
            assert.is_nil(Ulatek.FormatAddonCheckP25Soak("D"))
            assert.equals(L.COMMON_DEFAULT, Ulatek.FormatAddonCheckP25SoakEncoding(Ulatek.P25_SOAK_ENCODING_DEFAULT))
            assert.equals(
                L.ULATEK_P25_SOAK_ENCODING_DFT,
                Ulatek.FormatAddonCheckP25SoakEncoding(Ulatek.P25_SOAK_ENCODING_DFT)
            )
            assert.equals(
                L.ULATEK_P25_SOAK_ENCODING_NSRT,
                Ulatek.FormatAddonCheckP25SoakEncoding(Ulatek.P25_SOAK_ENCODING_NSRT)
            )
            assert.is_nil(Ulatek.FormatAddonCheckP25SoakEncoding("other"))
        end)

        it("does not flag personal assignments against the commander", function()
            local commander = InspectConfig()
            assert.is_nil(Ulatek.ValidateAddonCheckConfig({
                schema = 2,
                p2Group = Ulatek.P2_GROUP_RIGHT,
                p25SoakGroup = Ulatek.P25_SOAK_C,
                p25SoakEncoding = Ulatek.P25_SOAK_ENCODING_NSRT,
            }, commander))
            assert.same(
                { "p2Group" },
                Ulatek.ValidateAddonCheckConfig({
                    schema = 1,
                    p2Group = "middle",
                    p25SoakGroup = Ulatek.P25_SOAK_A,
                }, commander)
            )
            assert.same(
                { "p25SoakGroup" },
                Ulatek.ValidateAddonCheckConfig({
                    schema = 1,
                    p2Group = Ulatek.P2_GROUP_LEFT,
                    p25SoakGroup = "D",
                }, commander)
            )
            assert.same(
                { "p25SoakEncoding" },
                Ulatek.ValidateAddonCheckConfig({
                    schema = 2,
                    p2Group = Ulatek.P2_GROUP_LEFT,
                    p25SoakGroup = Ulatek.P25_SOAK_A,
                    p25SoakEncoding = "other",
                }, commander)
            )
        end)

        it("ignores unknown keys and does not require fields newer than the peer schema", function()
            assert.is_nil(Ulatek.ValidateAddonCheckConfig({
                schema = 1,
                p2Group = Ulatek.P2_GROUP_LEFT,
                p25SoakGroup = Ulatek.P25_SOAK_A,
                extra = "ignored",
            }))
            assert.is_nil(Ulatek.ValidateAddonCheckConfig({
                p2Group = Ulatek.P2_GROUP_LEFT,
                p25SoakGroup = Ulatek.P25_SOAK_A,
            }))
        end)

        it("shows complete, missing, and version-differing responses", function()
            local moduleId = Ulatek.ADDON_CHECK_MODULE_ID
            local columns = Ulatek.AddonCheckColumns()
            local session = {
                id = 1,
                version = AddonCheck.GetVersion(),
                localConfigs = { [moduleId] = InspectConfig() },
                moduleId = moduleId,
                status = AddonCheck.SessionStatus.COMPLETED,
                roster = {
                    {
                        key = "ok",
                        name = "Ok",
                        fullName = "Ok-TestRealm",
                        subgroup = 1,
                    },
                    {
                        key = "missing",
                        name = "Missing",
                        fullName = "Missing-TestRealm",
                        subgroup = 1,
                    },
                    {
                        key = "bad",
                        name = "Bad",
                        fullName = "Bad-TestRealm",
                        subgroup = 2,
                    },
                    {
                        key = "old",
                        name = "Old",
                        fullName = "Old-TestRealm",
                        subgroup = 2,
                    },
                },
                results = {
                    ok = Result(AddonCheck.State.RESPONDED, {
                        playerName = "Ok-TestRealm",
                        version = AddonCheck.GetVersion(),
                        configs = {
                            [moduleId] = {
                                schema = 2,
                                p2Group = Ulatek.P2_GROUP_RIGHT,
                                p25SoakGroup = Ulatek.P25_SOAK_B,
                                p25SoakEncoding = Ulatek.P25_SOAK_ENCODING_DFT,
                            },
                        },
                    }),
                    missing = Result(AddonCheck.State.TIMED_OUT, { playerName = "Missing-TestRealm" }),
                    bad = Result(AddonCheck.State.RESPONDED, {
                        playerName = "Bad-TestRealm",
                        version = AddonCheck.GetVersion(),
                        configs = {
                            [moduleId] = {
                                schema = 1,
                                p2Group = Ulatek.P2_GROUP_LEFT,
                            },
                        },
                    }),
                    old = Result(AddonCheck.State.RESPONDED, {
                        playerName = "Old-TestRealm",
                        version = "0.0.1",
                        configs = {
                            [moduleId] = {
                                schema = 1,
                                p2Group = Ulatek.P2_GROUP_LEFT,
                                p25SoakGroup = Ulatek.P25_SOAK_A,
                            },
                        },
                    }),
                },
            }
            local model = AddonCheckPanel.BuildViewModel(session, {
                moduleId = moduleId,
                columns = columns,
                validator = Ulatek.ValidateAddonCheckConfig,
            })
            local byKey = AddonCheckPanel.IndexRowsByKey(model.rows)
            assert.equals(AddonCheckPanel.Category.OK, byKey.ok.category)
            assert.equals(L.COMMON_RIGHT, byKey.ok.configValues[1])
            assert.equals(L.ULATEK_P25_SOAK_B, byKey.ok.configValues[2])
            assert.equals(L.ULATEK_P25_SOAK_ENCODING_DFT, byKey.ok.configValues[3])

            assert.equals(AddonCheckPanel.Category.NO_RESPONSE, byKey.missing.category)
            assert.equals(L.ADDONCHECK_EM_DASH, byKey.missing.configValues[1])
            assert.equals(L.ADDONCHECK_EM_DASH, byKey.missing.version)

            assert.equals(AddonCheckPanel.Category.ATTENTION, byKey.bad.category)
            assert.same({ "p25SoakGroup" }, byKey.bad.invalidColumns)

            assert.equals(AddonCheckPanel.Category.ATTENTION, byKey.old.category)
            assert.equals(L.ADDONCHECK_STATUS_VERSION_DIFFERS, byKey.old.statusLabel)
        end)
    end)
end)
