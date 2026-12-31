local Loader = require("helpers.loader")

describe("TacticalNote Diagnostics", function()
    local ns, Diagnostics

    before_each(function()
        ns = Loader.Load()
        ns.Modules.Start(ns.Database.Load(nil))
        Diagnostics = ns.Modules.Internals("TacticalNote").Diagnostics
    end)

    describe("solo / static rules", function()
        it("reports built-in redefinitions as errors and unassigned placeholders once at last definition", function()
            local raw = table.concat({
                "@orb1 =",
                "@tank = Alice",
                "{time:0:30} @orb1 接球",
                "{time:1:00} @orb1 再接球 @unknownWhenSolo",
            }, "\n")

            local report = Diagnostics.Collect(raw, { hasRoster = false })
            assert.equals(1, report.errorCount)
            assert.equals(1, report.warningCount)
            assert.equals(0, report.infoCount)
            assert.equals(2, #report.items)

            -- Error sorts ahead of warning.
            assert.equals("error", report.items[1].severity)
            assert.equals("BUILTIN_REDEFINITION", report.items[1].code)
            assert.equals(2, report.items[1].line)
            assert.equals("@tank", report.items[1].token)
            assert.equals(#"@orb1 =\n", report.items[1].byteStart)

            -- Unassigned placeholder reported once at definition line (not repeated per time line).
            assert.equals("warning", report.items[2].severity)
            assert.equals("UNASSIGNED_PLACEHOLDER", report.items[2].code)
            assert.equals(1, report.items[2].line)
            assert.equals("@orb1", report.items[2].token)
            assert.equals(0, report.items[2].byteStart)
        end)

        it("respects last-definition-wins when a placeholder is later assigned", function()
            local raw = "@orb1 =\n@orb1 = Alice\n{time:0:30} @orb1 接球"
            local report = Diagnostics.Collect(raw, { hasRoster = false })
            assert.equals(0, #report.items)
        end)
    end)

    describe("roster-aware rules", function()
        local function IsInRoster(name)
            return name == "Alice" or name == "Bob"
        end

        it("reports out-of-raid placeholders, partially offline members, and deduplicated unknown tags", function()
            local raw = table.concat({
                "@offline = Ghost",
                "@soak = Alice MissingPlayer",
                "{time:0:30} @offline @soak @Alcie 集合",
                "{time:1:00} @Alcie @tank !@Ghost 集合",
            }, "\n")

            local report = Diagnostics.Collect(raw, {
                hasRoster = true,
                isPlayerInRoster = IsInRoster,
            })

            assert.equals(0, report.errorCount)
            assert.equals(3, report.warningCount)

            assert.equals("OUT_OF_RAID_PLACEHOLDER", report.items[1].code)
            assert.equals(1, report.items[1].line)
            assert.equals("@offline", report.items[1].token)

            assert.equals("OUT_OF_RAID_PLAYER", report.items[2].code)
            assert.equals(2, report.items[2].line)
            assert.equals("MissingPlayer", report.items[2].token)

            -- @Alcie is deduplicated across lines 3 and 4; !@Ghost is not flagged.
            assert.equals("UNRECOGNIZED_TAG", report.items[3].code)
            assert.equals(3, report.items[3].line)
            assert.equals("@Alcie", report.items[3].token)
        end)

        it("ignores tokens inside end-of-line -- comments while still diagnosing code before --", function()
            local raw = table.concat({
                "@soak = Alice -- Ghost",
                "{time:0:30} @soak 减伤 -- @UnknownTag",
                "@tank = Alice -- 备注",
                "{time:0:45 -- }",
            }, "\n")

            local report = Diagnostics.Collect(raw, {
                hasRoster = true,
                isPlayerInRoster = IsInRoster,
            })

            assert.equals(2, report.errorCount)
            assert.equals(0, report.warningCount)
            assert.equals("BUILTIN_REDEFINITION", report.items[1].code)
            assert.equals(3, report.items[1].line)
            assert.equals("UNCLOSED_TIME", report.items[2].code)
            assert.equals(4, report.items[2].line)
        end)
    end)

    describe("time block and phase rules", function()
        it("accepts pull-relative, phase-scoped, phase-persisting, and flexible-order phase/lead timers", function()
            local coiledAltar = ns.EncounterCatalog.ID.COILED_ALTAR
            local raw = table.concat({
                "{time:0:00} 开怪",
                "{time:0:30,p1} P1 减伤",
                "{time:0:30,p2,lead:5} P2 减伤",
                "{time:1:12,p2+} P2 跨阶段提醒",
                "{time:1:05.5,l:0.5,i2+,countdown:3} 易伤爆发",
                "{time:90,lead:30,P3+,CNT:4} P3 减伤",
                "{time:1:30,countdown} 默认五秒倒数",
                "{time:1:45,lead:3,cnt} 倒数长于提前量不报错",
            }, "\n")

            local report = Diagnostics.Collect(raw, { encounterID = coiledAltar })
            assert.equals(0, #report.items)

            local TimeBlock = ns.Modules.Internals("TacticalNote").TimeBlock
            local scoped = TimeBlock.ParseLine("{time:1:12,p2} A", coiledAltar)
            local persisted = TimeBlock.ParseLine("{time:1:12,p2+} B", coiledAltar)
            assert.equals("p2", scoped.params[2].phaseId)
            assert.is_false(scoped.params[2].persistPhase)
            assert.equals("p2", persisted.params[2].phaseId)
            assert.is_true(persisted.params[2].persistPhase)
        end)

        it("reports syntax errors per line for malformed {time:...} blocks", function()
            local raw = table.concat({
                "{time:0:30 缺少右括号",
                "{time:} 空时间",
                "{time:p2,0:30} 阶段在前",
                "{time:1:75} 秒数越界",
                "{time:0:30,p1,p2} 重复阶段",
                "{time:0:30,p1+,p2+} 重复跨阶段",
                "{time:0:30,p2++} 双加号",
                "{time:0:30,lead:5,l:3} 重复提前量",
                "{time:0:30,lead:35} 提前量超限",
                "{time:0:30,l:0} 提前量为零",
                "{time:0:30,foo} 未知参数",
                "{time:0:30,} 尾部逗号",
                "{time:cnt:3,0:30} 倒数在前",
                "{time:0:30,countdown:3,cnt:5} 重复倒数",
                "{time:0:30,countdown:2} 倒数过小",
                "{time:0:30,cnt:6} 倒数过大",
                "{time:0:30,cnt:3.5} 倒数小数",
                "{time:0:30,countdown:} 倒数空值",
            }, "\n")

            local report = Diagnostics.Collect(raw, { encounterID = 0 })
            assert.equals(0, report.warningCount)
            assert.equals(20, report.errorCount)

            local codes = {}
            for index, item in ipairs(report.items) do
                codes[index] = item.line .. ":" .. item.code
            end
            assert.same({
                "1:UNCLOSED_TIME",
                "2:MISSING_TIME",
                "3:MISSING_TIME",
                "3:DUPLICATE_TIME",
                "4:INVALID_TIME",
                "5:DUPLICATE_PHASE",
                "6:DUPLICATE_PHASE",
                "7:UNKNOWN_PARAM",
                "8:DUPLICATE_LEAD",
                "9:INVALID_LEAD",
                "10:INVALID_LEAD",
                "11:UNKNOWN_PARAM",
                "12:UNKNOWN_PARAM",
                "13:MISSING_TIME",
                "13:DUPLICATE_TIME",
                "14:DUPLICATE_COUNTDOWN",
                "15:INVALID_COUNTDOWN",
                "16:INVALID_COUNTDOWN",
                "17:INVALID_COUNTDOWN",
                "18:INVALID_COUNTDOWN",
            }, codes)
        end)

        it("reports unsupported phases on registered bosses as deduplicated errors", function()
            local coiledAltar = ns.EncounterCatalog.ID.COILED_ALTAR
            local raw = table.concat({
                "{time:0:20,p2} OK",
                "{time:0:30,i1} 不存在的转阶段",
                "{time:0:45,I1} 重复的不存在转阶段",
                "{time:1:00,p4} 不存在的P4",
            }, "\n")

            local report = Diagnostics.Collect(raw, { encounterID = coiledAltar })
            assert.equals(2, report.errorCount)
            assert.equals(0, report.warningCount)
            assert.equals("UNSUPPORTED_PHASE", report.items[1].code)
            assert.equals(2, report.items[1].line)
            assert.equals("i1", report.items[1].token)
            assert.equals("UNSUPPORTED_PHASE", report.items[2].code)
            assert.equals(4, report.items[2].line)
            assert.equals("p4", report.items[2].token)
        end)

        it("warns once per non-p1 phase on unregistered bosses, while allowing p1 and General silently", function()
            local raw = table.concat({
                "{time:0:20,p1} P1 OK",
                "{time:0:30,p2} P2 1",
                "{time:0:45,P2} P2 2",
                "{time:1:00,i1} I1",
            }, "\n")

            local unregistered = Diagnostics.Collect(raw, { encounterID = 999999 })
            assert.equals(0, unregistered.errorCount)
            assert.equals(2, unregistered.warningCount)
            assert.equals("UNREGISTERED_ENCOUNTER_PHASE", unregistered.items[1].code)
            assert.equals(2, unregistered.items[1].line)
            assert.equals("p2", unregistered.items[1].token)
            assert.equals("UNREGISTERED_ENCOUNTER_PHASE", unregistered.items[2].code)
            assert.equals(4, unregistered.items[2].line)
            assert.equals("i1", unregistered.items[2].token)

            local general = Diagnostics.Collect(raw, { encounterID = 0 })
            assert.equals(0, #general.items)
        end)
    end)

    describe("extensible rules and severity sorting", function()
        it("runs registered rules alongside extra notices and sorts error > warning > info", function()
            Diagnostics.RegisterRule("test_phase_rule", function(ctx, out)
                if ctx.encounterID == 0 and ctx.rawText:find(",p2}", 1, true) then
                    out[#out + 1] = {
                        severity = "error",
                        code = "INVALID_PHASE",
                        line = 2,
                        byteStart = ctx.lineStarts[2],
                        byteEnd = ctx.lineStarts[2] + 12,
                        token = "p2",
                        message = "Line 2: Boss has no phase p2",
                    }
                end
            end)

            local raw = "@orb1 =\n{time:0:30,p2} @orb1 集合"
            local report = Diagnostics.Collect(raw, {
                encounterID = 0,
                extraNotices = {
                    {
                        severity = "info",
                        code = "ENV_NOTICE",
                        message = "Editing standby plan",
                    },
                },
            })

            Diagnostics.UnregisterRule("test_phase_rule")

            assert.equals(1, report.errorCount)
            assert.equals(1, report.warningCount)
            assert.equals(1, report.infoCount)
            assert.equals("error", report.items[1].severity)
            assert.equals("INVALID_PHASE", report.items[1].code)
            assert.equals("warning", report.items[2].severity)
            assert.equals("UNASSIGNED_PLACEHOLDER", report.items[2].code)
            assert.equals("info", report.items[3].severity)
            assert.equals("ENV_NOTICE", report.items[3].code)
        end)
    end)
end)
