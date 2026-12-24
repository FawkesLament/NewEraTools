local Loader = require("helpers.loader")

describe("TacticalNote Syntax", function()
    local ns, Syntax

    before_each(function()
        ns = Loader.Load()
        ns.Modules.Start(ns.Database.Load(nil))
        Syntax = ns.Modules.Internals("TacticalNote").Syntax
        Syntax.ClearCache()
    end)

    describe("codec and cursor mapping", function()
        it("round-trips pipes, UTF-8 text, and decorative colors", function()
            local raw = "{time:2:39,p1,lead:5} @tank A|B 测试"
            local rendered = Syntax.ColorLine(raw)
            assert.equals(raw, Syntax.Decode(rendered))
            assert.is_true(rendered:find("A||B", 1, true) ~= nil)
        end)

        it("maps raw byte offsets to display offsets and back across UTF-8 and colors", function()
            local raw = "{time:1:30,p2} @healer 抬血|减伤"
            local display = Syntax.ColorLine(raw)
            for rawPos = 0, #raw do
                local displayPos = Syntax.SourceToDisplay(display, rawPos)
                assert.equals(rawPos, Syntax.DisplayToSource(display, displayPos))
            end
        end)

        it("computes 1-based line index from 0-based byte position", function()
            local text = "line1\nline2\nline3"
            assert.equals(1, Syntax.GetLineIndexAtByte(text, 0))
            assert.equals(1, Syntax.GetLineIndexAtByte(text, 5))
            assert.equals(2, Syntax.GetLineIndexAtByte(text, 6))
            assert.equals(3, Syntax.GetLineIndexAtByte(text, #text))
        end)
    end)

    describe("lexical coloring rules", function()
        it("colors -- and # comment lines with leading whitespace", function()
            assert.equals("|cff5c6370  -- P1 减伤安排|r", Syntax.ColorLine("  -- P1 减伤安排"))
            assert.equals("|cff5c6370  # P2 阶段说明|r", Syntax.ColorLine("  # P2 阶段说明"))
        end)

        it("colors time block punctuation, time values, phases (pN & iN), and lead params (EN & ZH commas)", function()
            local raw = "{time:2:39，P1,p2,P3,p4,i1,I2,i3,lead:5,L:2.5,unknown} 开减伤"
            local rendered = Syntax.ColorLine(raw)
            assert.is_true(rendered:find("|cff6e7681{time:|r", 1, true) ~= nil)
            assert.is_true(rendered:find("|cffe0b4502:39|r", 1, true) ~= nil)
            assert.is_true(rendered:find("|cff6e7681，|r", 1, true) ~= nil)
            assert.is_true(rendered:find("|cff688fa0P1|r", 1, true) ~= nil)
            assert.is_true(rendered:find("|cffb0825cp2|r", 1, true) ~= nil)
            assert.is_true(rendered:find("|cff8d78a1P3|r", 1, true) ~= nil)
            assert.is_true(rendered:find("|cff8d78a1p4|r", 1, true) ~= nil)
            assert.is_true(rendered:find("|cffa87b82i1|r", 1, true) ~= nil)
            assert.is_true(rendered:find("|cffa87b82I2|r", 1, true) ~= nil)
            assert.is_true(rendered:find("|cffa87b82i3|r", 1, true) ~= nil)
            assert.is_true(rendered:find("|cff7d9384lead:5|r", 1, true) ~= nil)
            assert.is_true(rendered:find("|cff7d9384L:2.5|r", 1, true) ~= nil)
            assert.is_true(rendered:find("|cff6e7681,|runknown|cff6e7681}|r", 1, true) ~= nil)
            assert.equals(raw, Syntax.Decode(rendered))
        end)

        it("leaves unclosed time blocks as plain body text", function()
            local raw = "{time:1:30 @tank 减伤"
            assert.equals(raw, Syntax.ColorLine(raw))
        end)

        it("colors audience tags by role, distance, group, player fallback, and exclusion priority", function()
            local raw = "{time:159}@Tank @t @healer @H @dps @d @melee @m @ranged @R"
                .. " @all @g1 @G8 !@tank !@小王 @张三 找 @李四 集合"
            local rendered = Syntax.ColorLine(raw)
            assert.is_true(rendered:find("|cffe0b450159|r", 1, true) ~= nil)
            assert.is_true(rendered:find("|cff6c9bc9@Tank|r", 1, true) ~= nil)
            assert.is_true(rendered:find("|cff6c9bc9@t|r", 1, true) ~= nil)
            assert.is_true(rendered:find("|cff6faf84@healer|r", 1, true) ~= nil)
            assert.is_true(rendered:find("|cff6faf84@H|r", 1, true) ~= nil)
            assert.is_true(rendered:find("|cffc98a63@dps|r", 1, true) ~= nil)
            assert.is_true(rendered:find("|cffc98a63@d|r", 1, true) ~= nil)
            assert.is_true(rendered:find("|cff9d8bbf@melee|r", 1, true) ~= nil)
            assert.is_true(rendered:find("|cff9d8bbf@m|r", 1, true) ~= nil)
            assert.is_true(rendered:find("|cff9d8bbf@ranged|r", 1, true) ~= nil)
            assert.is_true(rendered:find("|cff9d8bbf@R|r", 1, true) ~= nil)
            assert.is_true(rendered:find("|cff7d8590@all|r", 1, true) ~= nil)
            assert.is_true(rendered:find("|cff76a3ad@g1|r", 1, true) ~= nil)
            assert.is_true(rendered:find("|cff76a3ad@G8|r", 1, true) ~= nil)
            assert.is_true(rendered:find("|cffcc6666!@tank|r", 1, true) ~= nil)
            assert.is_true(rendered:find("|cffcc6666!@小王|r", 1, true) ~= nil)
            assert.is_true(rendered:find("|cffc9bd8c@张三|r", 1, true) ~= nil)
            assert.is_true(rendered:find("|cffc9bd8c@李四|r", 1, true) ~= nil)
            assert.equals(raw, Syntax.Decode(rendered))
        end)

        it("colors multiple audience groups on the same line without coloring embedded @", function()
            local raw = "{time:1:30,p1} @张三 信息1|A @李四 !@小王 信息2 @healer 抬血 foo@bar"
            local resolvedCalls = {}
            local rendered = Syntax.ColorLine(raw, function(name)
                resolvedCalls[#resolvedCalls + 1] = name
                if name == "张三" then
                    return "#3FC7EB"
                end
                if name == "李四" then
                    return "#C79C6E"
                end
                return nil
            end)
            assert.is_true(rendered:find("|cff3fc7eb@张三|r 信息1||A ", 1, true) ~= nil)
            assert.is_true(rendered:find("|cffc79c6e@李四|r |cffcc6666!@小王|r 信息2 ", 1, true) ~= nil)
            assert.is_true(rendered:find("|cff6faf84@healer|r 抬血 foo@bar", 1, true) ~= nil)
            assert.same({ "张三", "李四" }, resolvedCalls)
            assert.equals(raw, Syntax.Decode(rendered))
            for rawPos = 0, #raw do
                assert.equals(rawPos, Syntax.DisplayToSource(rendered, Syntax.SourceToDisplay(rendered, rawPos)))
            end
        end)

        it("uses resolvePlayerColor for @player, keeps !@player excluded, and falls back to #C9BD8C", function()
            local raw = "{time:0:45} @张三 !@张三 @路人 集合"
            local noCallback = Syntax.ColorLine(raw)
            assert.is_true(noCallback:find("|cffc9bd8c@张三|r", 1, true) ~= nil)
            assert.is_true(noCallback:find("|cffcc6666!@张三|r", 1, true) ~= nil)
            assert.is_true(noCallback:find("|cffc9bd8c@路人|r", 1, true) ~= nil)

            local calls = {}
            local function resolvePlayerColor(name)
                calls[#calls + 1] = name
                if name == "张三" then
                    return "#3FC7EB"
                end
                return nil
            end

            local withCallback = Syntax.ColorLine(raw, resolvePlayerColor)
            assert.is_true(withCallback:find("|cff3fc7eb@张三|r", 1, true) ~= nil)
            assert.is_true(withCallback:find("|cffcc6666!@张三|r", 1, true) ~= nil)
            assert.is_true(withCallback:find("|cffc9bd8c@路人|r", 1, true) ~= nil)
            -- !@张三 must not query resolvePlayerColor.
            assert.same({ "张三", "路人" }, calls)
            assert.equals(raw, Syntax.Decode(withCallback))

            -- Default resolver via SetPlayerColorResolver also applies to RenderText and invalidates cache.
            Syntax.SetPlayerColorResolver(resolvePlayerColor)
            local rendered = Syntax.RenderText(raw)
            assert.is_true(rendered:find("|cff3fc7eb@张三|r", 1, true) ~= nil)
            assert.is_true(rendered:find("|cffcc6666!@张三|r", 1, true) ~= nil)
            assert.is_true(rendered:find("|cffc9bd8c@路人|r", 1, true) ~= nil)

            Syntax.SetPlayerColorResolver(nil)
            local cleared = Syntax.RenderText(raw)
            assert.is_true(cleared:find("|cffc9bd8c@张三|r", 1, true) ~= nil)
        end)

        it("does not color isolated @ or !@ tokens while still coloring subsequent audience tags", function()
            local raw = "{time:0:30} @ !@ @tank 集合"
            local rendered = Syntax.ColorLine(raw)
            assert.is_true(rendered:find(" @ !@ |cff6c9bc9@tank|r 集合", 1, true) ~= nil)
            assert.equals(raw, Syntax.Decode(rendered))
        end)

        it("exempts the active editing line in RenderText", function()
            local raw = "-- 注释\n{time:0:30} @tank 减伤\n{time:1:00} @healer 抬血"
            local rendered = Syntax.RenderText(raw, 2)
            local lines = Syntax.SplitLines(rendered)
            assert.equals("|cff5c6370-- 注释|r", lines[1])
            assert.equals("{time:0:30} @tank 减伤", lines[2])
            assert.is_true(lines[3]:find("|cff6faf84@healer|r", 1, true) ~= nil)
            assert.equals(raw, Syntax.Decode(rendered))
        end)
    end)

    describe("line normalization", function()
        it("normalizes p<N> and i<N> phase keys to lowercase without matching lead params or zero", function()
            assert.equals("p1", Syntax.NormalizePhaseKey("P1"))
            assert.equals("p2", Syntax.NormalizePhaseKey("p2"))
            assert.equals("i1", Syntax.NormalizePhaseKey("I1"))
            assert.equals("i2", Syntax.NormalizePhaseKey("i2"))
            assert.equals("i3", Syntax.NormalizePhaseKey("I3"))
            assert.is_nil(Syntax.NormalizePhaseKey("p0"))
            assert.is_nil(Syntax.NormalizePhaseKey("i0"))
            assert.is_nil(Syntax.NormalizePhaseKey("l:5"))
            assert.is_nil(Syntax.NormalizePhaseKey("lead:5"))
        end)

        it("normalizes Chinese commas and time block keywords without touching body or player names", function()
            local line = "  {TIME:2:39，P1，I2，LEAD:5,L:3} @PlayerName 提醒，注意"
            local normalized, changed = Syntax.NormalizeLine(line)
            assert.is_true(changed)
            assert.equals("  {time:2:39,p1,i2,lead:5,l:3} @PlayerName 提醒，注意", normalized)
        end)

        it("does not modify comments or plain lines", function()
            local comment = "-- {TIME:1:00，P1}"
            local normalized, changed = Syntax.NormalizeLine(comment)
            assert.is_false(changed)
            assert.equals(comment, normalized)
        end)

        it("adjusts caret byte offset when normalizing a line before the caret", function()
            local raw = "{TIME:1:00，LEAD:5} A\nnext"
            -- Caret sits at the end of "next".
            local nextText, nextCaret, changed = Syntax.NormalizeLineInText(raw, 1, #raw)
            assert.is_true(changed)
            assert.equals("{time:1:00,lead:5} A\nnext", nextText)
            -- Chinese comma (3 bytes) -> English comma (1 byte): delta = -2.
            assert.equals(#nextText, nextCaret)
        end)
    end)
end)
