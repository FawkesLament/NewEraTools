local Loader = require("helpers.loader")

describe("TacticalNote Placeholders", function()
    local ns, Placeholders, TacticalNote

    before_each(function()
        ns = Loader.Load()
        ns.Modules.Start(ns.Database.Load(nil))
        TacticalNote = ns.Modules.Get("TacticalNote")
        Placeholders = ns.Modules.Internals("TacticalNote").Placeholders
    end)

    describe("ParseMappingLine", function()
        it("parses single-player, multi-player, empty, and Unicode placeholder lines", function()
            local single = Placeholders.ParseMappingLine("  @orbCarrier1 = Alice  ")
            assert.is_true(single ~= nil)
            assert.equals("orbCarrier1", single.name)
            assert.equals("orbcarrier1", single.key)
            assert.same({ "Alice" }, single.players)

            local multi = Placeholders.ParseMappingLine("@soakTeamA=Alice Bob-Area52   Charlie")
            assert.is_true(multi ~= nil)
            assert.equals("soakTeamA", multi.name)
            assert.same({ "Alice", "Bob-Area52", "Charlie" }, multi.players)

            local empty = Placeholders.ParseMappingLine("@DeathKnight1 =   ")
            assert.is_true(empty ~= nil)
            assert.equals("DeathKnight1", empty.name)
            assert.same({}, empty.players)

            local zh = Placeholders.ParseMappingLine("@搬球1 = 张三 李四")
            assert.is_true(zh ~= nil)
            assert.equals("搬球1", zh.name)
            assert.same({ "张三", "李四" }, zh.players)

            local withComment = Placeholders.ParseMappingLine("@soak = Alice Bob -- 分摊组")
            assert.is_true(withComment ~= nil)
            assert.equals("soak", withComment.name)
            assert.same({ "Alice", "Bob" }, withComment.players)

            local emptyWithComment = Placeholders.ParseMappingLine("@empty = -- 暂未分配")
            assert.is_true(emptyWithComment ~= nil)
            assert.equals("empty", emptyWithComment.name)
            assert.same({}, emptyWithComment.players)
        end)

        it("rejects comments, non-mapping lines, and built-in tag names", function()
            assert.is_nil(Placeholders.ParseMappingLine("-- @orbCarrier1 = Alice"))
            assert.is_nil(Placeholders.ParseMappingLine("# @orbCarrier1 = Alice"))
            assert.is_nil(Placeholders.ParseMappingLine("@orbCarrier1--x = Alice"))
            assert.is_nil(Placeholders.ParseMappingLine("{time:0:30} @orbCarrier1 集合"))
            assert.is_nil(Placeholders.ParseMappingLine("orbCarrier1 = Alice"))
            assert.is_nil(Placeholders.ParseMappingLine("@ = Alice"))

            for _, builtin in ipairs({
                "@tank = Alice",
                "@T = Alice",
                "@healer = Alice",
                "@H = Alice",
                "@dps = Alice",
                "@d = Alice",
                "@melee = Alice",
                "@m = Alice",
                "@ranged = Alice",
                "@r = Alice",
                "@all = Alice",
                "@g1 = Alice",
                "@G8 = Alice",
            }) do
                assert.is_nil(Placeholders.ParseMappingLine(builtin))
            end
        end)
    end)

    describe("ParseNote, Resolve, and CountUnassigned", function()
        it("collects directives anywhere in the note with last-definition-wins and case-insensitive lookup", function()
            local raw = table.concat({
                "@orbCarrier1 = Alice",
                "{time:0:30} @orbCarrier1 接球",
                "@DeathKnight1 =",
                "@ORBCARRIER1 = Bob Charlie",
                "@搬球2 =",
            }, "\n")

            local map = Placeholders.ParseNote(raw)
            assert.equals(3, #map.ordered)
            assert.equals("ORBCARRIER1", map.ordered[1].name)
            assert.same({ "Bob", "Charlie" }, map.ordered[1].players)
            assert.equals("DeathKnight1", map.ordered[2].name)
            assert.same({}, map.ordered[2].players)
            assert.equals("搬球2", map.ordered[3].name)

            local resolved = Placeholders.Resolve(map, "orbCarrier1")
            assert.is_true(resolved ~= nil)
            assert.same({ "Bob", "Charlie" }, resolved.players)

            assert.is_nil(Placeholders.Resolve(map, "tank"))
            assert.is_nil(Placeholders.Resolve(map, "unknown"))
            assert.equals(2, Placeholders.CountUnassigned(map))
        end)
    end)

    describe("FormatSavedStatus", function()
        it("formats saved line count", function()
            local raw = "@orbCarrier1 = Alice\n{time:0:30} @orbCarrier1 接球"
            assert.equals(string.format(ns.L.TACTICAL_NOTE_STATUS_SAVED, 2), TacticalNote.FormatSavedStatus(raw))
        end)
    end)
end)
