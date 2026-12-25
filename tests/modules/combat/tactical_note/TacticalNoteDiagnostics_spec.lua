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
    end)

    describe("extensible rules and severity sorting", function()
        it("runs registered rules alongside extra notices and sorts error > warning > info", function()
            Diagnostics.RegisterRule("test_phase_rule", function(ctx, out)
                if ctx.encounterID == 9999 and ctx.rawText:find(",p2}", 1, true) then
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
                encounterID = 9999,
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
