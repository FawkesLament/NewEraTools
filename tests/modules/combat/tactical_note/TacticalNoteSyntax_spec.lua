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
            assert.is_truthy(rendered:find("A||B", 1, true))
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
        it("colors comment lines with leading whitespace", function()
            local rendered = Syntax.ColorLine("  -- P1 减伤安排")
            assert.equals("|cff6e7681  -- P1 减伤安排|r", rendered)
        end)

        it("colors time block punctuation, time values, phases, and lead params (EN & ZH commas)", function()
            local raw = "{time:2:39，P1,p2,P3,lead:5,L:2.5,unknown} 开减伤"
            local rendered = Syntax.ColorLine(raw)
            assert.is_truthy(rendered:find("|cff7d8590{time:|r", 1, true))
            assert.is_truthy(rendered:find("|cfff5c04c2:39|r", 1, true))
            assert.is_truthy(rendered:find("|cff7d8590，|r", 1, true))
            assert.is_truthy(rendered:find("|cff58c4ddP1|r", 1, true))
            assert.is_truthy(rendered:find("|cfff2994ap2|r", 1, true))
            assert.is_truthy(rendered:find("|cffc084fcP3|r", 1, true))
            assert.is_truthy(rendered:find("|cff7ee787lead:5|r", 1, true))
            assert.is_truthy(rendered:find("|cff7ee787L:2.5|r", 1, true))
            assert.is_truthy(rendered:find("|cff7d8590,|runknown|cff7d8590}|r", 1, true))
            assert.equals(raw, Syntax.Decode(rendered))
        end)

        it("leaves unclosed time blocks as plain body text", function()
            local raw = "{time:1:30 @tank 减伤"
            assert.equals(raw, Syntax.ColorLine(raw))
        end)

        it("colors audience tags by role, distance, group, player, and exclusion priority", function()
            local raw = "{time:159}@Tank @t @H @dps @melee @R @all @g1 @G8 !@tank !@小王 @张三 找 @李四 集合"
            local rendered = Syntax.ColorLine(raw)
            assert.is_truthy(rendered:find("|cff60a5fa@Tank|r", 1, true))
            assert.is_truthy(rendered:find("|cff60a5fa@t|r", 1, true))
            assert.is_truthy(rendered:find("|cff4ade80@H|r", 1, true))
            assert.is_truthy(rendered:find("|cfffb923c@dps|r", 1, true))
            assert.is_truthy(rendered:find("|cffc084fc@melee|r", 1, true))
            assert.is_truthy(rendered:find("|cffc084fc@R|r", 1, true))
            assert.is_truthy(rendered:find("|cff8be9fd@all|r", 1, true))
            assert.is_truthy(rendered:find("|cff8be9fd@g1|r", 1, true))
            assert.is_truthy(rendered:find("|cff8be9fd@G8|r", 1, true))
            assert.is_truthy(rendered:find("|cffff6b6b!@tank|r", 1, true))
            assert.is_truthy(rendered:find("|cffff6b6b!@小王|r", 1, true))
            assert.is_truthy(rendered:find("|cfffde047@张三|r", 1, true))
            -- @李四 inside body text stays plain body color (not wrapped in player color).
            assert.is_nil(rendered:find("|cfffde047@李四|r", 1, true))
            assert.is_truthy(rendered:find(" 找 @李四 集合", 1, true))
            assert.equals(raw, Syntax.Decode(rendered))
        end)

        it("does not color isolated @ or !@ tokens and stops audience scanning there", function()
            local raw = "{time:0:30} @ @tank 集合"
            local rendered = Syntax.ColorLine(raw)
            assert.is_nil(rendered:find("|cff60a5fa@tank|r", 1, true))
            assert.equals(raw, Syntax.Decode(rendered))
        end)

        it("exempts the active editing line in RenderText", function()
            local raw = "-- 注释\n{time:0:30} @tank 减伤\n{time:1:00} @healer 抬血"
            local rendered = Syntax.RenderText(raw, 2)
            local lines = Syntax.SplitLines(rendered)
            assert.equals("|cff6e7681-- 注释|r", lines[1])
            assert.equals("{time:0:30} @tank 减伤", lines[2])
            assert.is_truthy(lines[3]:find("|cff4ade80@healer|r", 1, true))
            assert.equals(raw, Syntax.Decode(rendered))
        end)
    end)

    describe("line normalization", function()
        it("normalizes Chinese commas and time block keywords without touching body or player names", function()
            local line = "  {TIME:2:39，P1，LEAD:5,L:3} @PlayerName 提醒，注意"
            local normalized, changed = Syntax.NormalizeLine(line)
            assert.is_true(changed)
            assert.equals("  {time:2:39,p1,lead:5,l:3} @PlayerName 提醒，注意", normalized)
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
