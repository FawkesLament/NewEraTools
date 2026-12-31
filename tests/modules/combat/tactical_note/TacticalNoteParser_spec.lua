local Loader = require("helpers.loader")

describe("TacticalNote Parser", function()
    local ns, Parser

    before_each(function()
        ns = Loader.Load()
        ns.Modules.Start(ns.Database.Load(nil))
        Parser = ns.Modules.Internals("TacticalNote").Parser
    end)

    describe("distance classification", function()
        it("classifies tanks and melee healers as melee and ranged healers as ranged", function()
            -- Tanks
            assert.equals("melee", Parser.ResolveDistance(73, "TANK", "WARRIOR"))
            assert.equals("melee", Parser.ResolveDistance(250, "TANK", "DEATHKNIGHT"))
            -- Melee healers (Holy Paladin, Mistweaver Monk)
            assert.equals("melee", Parser.ResolveDistance(65, "HEALER", "PALADIN"))
            assert.equals("melee", Parser.ResolveDistance(270, "HEALER", "MONK"))
            -- Ranged healers
            assert.equals("ranged", Parser.ResolveDistance(105, "HEALER", "DRUID"))
            assert.equals("ranged", Parser.ResolveDistance(256, "HEALER", "PRIEST"))
            assert.equals("ranged", Parser.ResolveDistance(1468, "HEALER", "EVOKER"))
            -- Melee vs ranged DPS
            assert.equals("melee", Parser.ResolveDistance(255, "DAMAGER", "HUNTER"))
            assert.equals("ranged", Parser.ResolveDistance(253, "DAMAGER", "HUNTER"))
            assert.equals("melee", Parser.ResolveDistance(263, "DAMAGER", "SHAMAN"))
            assert.equals("ranged", Parser.ResolveDistance(262, "DAMAGER", "SHAMAN"))
            assert.equals("ranged", Parser.ResolveDistance(1480, "DAMAGER", "DEMONHUNTER"))
        end)
    end)

    describe("line compilation and audience matching", function()
        it("skips comments, strips end-of-line -- comments, and keeps # in body text", function()
            local raw = table.concat({
                "-- comment",
                "@soak = Alice Bob -- 分摊组",
                "plain text line",
                "{time:0:00} @all 开怪零秒跳过",
                "{time:0:30} 无标签不弹大字",
                "{time:0:40} @all -- 只有注释没有正文",
                "{time:0:45} @all 有效提醒 -- 剧毒喷射",
                "{time:0:55} @soak 分摊#1--无空格注释",
            }, "\n")

            local events = Parser.ParseNote(raw, {
                playerContext = { fullName = "Alice-Realm", role = "DAMAGER", specializationId = 62 },
            })
            assert.equals(2, #events)
            assert.equals(45, events[1].seconds)
            assert.is_nil(events[1].phaseId)
            assert.is_false(events[1].persistPhase)
            assert.equals(5, events[1].leadSeconds)
            assert.equals("有效提醒", events[1].text)
            assert.equals("@all 有效提醒", events[1].fullText)

            assert.equals(55, events[2].seconds)
            assert.equals("分摊#1", events[2].text)
        end)

        it("parses phase, persistPhase (+), lead overrides, and voice countdown", function()
            local coiledAltar = ns.EncounterCatalog.ID.COILED_ALTAR
            local raw = table.concat({
                "{time:0:30} @all 整场计时",
                "{time:1:12,p2,lead:8,countdown:3} @all P2 阶段计时",
                "{time:0:20,i2+,l:2.5,CNT:4} @all 转阶段延续",
                "{time:0:45,countdown} @all 默认五秒",
                "{time:0:55,CNT} @all 简写五秒",
                "{time:1:05,cnt:9} @all 非法倒数忽略",
            }, "\n")

            local events = Parser.ParseNote(raw, {
                encounterID = coiledAltar,
                defaultLeadTime = 6,
                playerContext = { fullName = "Alice-Realm", role = "HEALER", specializationId = 105 },
            })
            assert.equals(6, #events)

            assert.is_nil(events[1].phaseId)
            assert.is_false(events[1].persistPhase)
            assert.equals(6, events[1].leadSeconds)
            assert.is_nil(events[1].voiceCountdown)

            assert.equals("p2", events[2].phaseId)
            assert.is_false(events[2].persistPhase)
            assert.equals(8, events[2].leadSeconds)
            assert.equals(3, events[2].voiceCountdown)

            assert.equals("i2", events[3].phaseId)
            assert.is_true(events[3].persistPhase)
            assert.equals(2.5, events[3].leadSeconds)
            assert.equals(4, events[3].voiceCountdown)

            assert.equals(5, events[4].voiceCountdown)
            assert.equals(5, events[5].voiceCountdown)
            assert.is_nil(events[6].voiceCountdown)
        end)

        it("skips lines with unsupported or unregistered phases instead of falling back to pull start", function()
            local nekzali = ns.EncounterCatalog.ID.NEKZALI_THE_SOULCOILER
            local raw = table.concat({
                "{time:0:14,p1,countdown} @all 贴边放水",
                "{time:0:18,p3} @all 火圈",
                "{time:0:28,i1} @all 转阶段火圈",
            }, "\n")

            local events = Parser.ParseNote(raw, {
                encounterID = nekzali,
                playerContext = { fullName = "Dragonglass-Realm", role = "DAMAGER", specializationId = 63 },
            })
            assert.equals(2, #events)
            assert.equals("p1", events[1].phaseId)
            assert.equals("贴边放水", events[1].text)
            assert.equals("i1", events[2].phaseId)
            assert.equals("转阶段火圈", events[2].text)

            -- Unregistered encounter: p1 works, non-p1 phases are skipped rather than treated as pull-relative.
            local unregisteredEvents = Parser.ParseNote(
                table.concat({
                    "{time:0:10,p1} @all 初始阶段",
                    "{time:0:15,p2} @all 未注册阶段",
                }, "\n"),
                {
                    encounterID = 999998,
                    playerContext = { fullName = "Dragonglass-Realm", role = "DAMAGER", specializationId = 63 },
                }
            )
            assert.equals(1, #unregisteredEvents)
            assert.equals("p1", unregisteredEvents[1].phaseId)
            assert.equals("初始阶段", unregisteredEvents[1].text)
        end)

        it("matches roles, melee/ranged, subgroups, placeholders, player names, and exclusions", function()
            local raw = table.concat({
                "@分摊 = Alice Bob",
                "{time:0:10} @tank 换嘲",
                "{time:0:20} @healer @melee 治疗或近战",
                "{time:0:30} @ranged 远程分散",
                "{time:0:40} @g2 二队集合",
                "{time:0:50} @g3 三队集合",
                "{time:1:00} @分摊 去分摊",
                "{time:1:10} !@Alice 除了Alice都要动",
                "{time:1:20} !@Bob 除了Bob都要动",
                "{time:1:30} @healer !@Alice 非Alice治疗",
                "{time:1:40} @Alice-Realm 全名精准匹配",
            }, "\n")

            local events = Parser.ParseNote(raw, {
                playerContext = {
                    fullName = "Alice-Realm",
                    role = "HEALER",
                    specializationId = 65, -- Holy Paladin = melee healer
                    classFile = "PALADIN",
                    subgroup = 2,
                },
            })

            local texts = {}
            for _, e in ipairs(events) do
                texts[#texts + 1] = e.text
            end
            assert.same({
                "治疗或近战",
                "二队集合",
                "去分摊",
                "除了Bob都要动",
                "全名精准匹配",
            }, texts)
        end)

        it("merges multiple matching segments on the same line with ' / '", function()
            local raw = "{time:0:45} @tank 换嘲 @healer 抬血 @Alice 交大招 @g2 二队站位"
            local events = Parser.ParseNote(raw, {
                playerContext = {
                    fullName = "Alice-Realm",
                    role = "HEALER",
                    specializationId = 105,
                    subgroup = 2,
                },
            })

            assert.equals(1, #events)
            assert.equals("抬血 / 交大招 / 二队站位", events[1].text)
        end)
    end)
end)
