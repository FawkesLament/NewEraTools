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
        it("colors -- full-line and end-of-line comments across all line types and ignores #", function()
            assert.equals("|cff5c6370  -- P1 减伤安排|r", Syntax.ColorLine("  -- P1 减伤安排"))
            -- `#` is no longer a comment prefix and stays plain text.
            assert.equals("  # P2 阶段说明", Syntax.ColorLine("  # P2 阶段说明"))

            -- End-of-line comment on a `{time:...}` line (ignoring `@` and escaping `|` inside comment).
            local timeLine = "{time:4:12} @all 减伤 --剧毒喷射 @tank A|B"
            local renderedTime = Syntax.ColorLine(timeLine)
            assert.equals(
                "|cff6e7681{time:|r|cffe0b4504:12|r|cff6e7681}|r |cff7d8590@all|r 减伤 |cff5c6370--剧毒喷射 @tank A||B|r",
                renderedTime
            )
            assert.equals(timeLine, Syntax.Decode(renderedTime))

            -- End-of-line comment on a placeholder mapping line.
            local mappingLine = "@soak = Alice -- 分摊组"
            local renderedMapping = Syntax.ColorLine(mappingLine, function(name)
                return name == "Alice" and "#3FC7EB" or nil
            end)
            assert.equals(
                "|cff3fc7eb@soak|r |cff6e7681=|r |cff3fc7ebAlice|r |cff5c6370-- 分摊组|r",
                renderedMapping
            )
            assert.equals(mappingLine, Syntax.Decode(renderedMapping))

            -- End-of-line comment on a plain text line and an unclosed time block line.
            local plainLine = "普通备注 -- 行尾注释"
            assert.equals("普通备注 |cff5c6370-- 行尾注释|r", Syntax.ColorLine(plainLine))
            local unclosedLine = "{time:1:30 -- 未闭合注释"
            assert.equals("{time:1:30 |cff5c6370-- 未闭合注释|r", Syntax.ColorLine(unclosedLine))
        end)

        it("colors time block punctuation, time values, phases (pN & iN), and lead params (EN & ZH commas)", function()
            local cases = {
                {
                    raw = "{time:2:39，P1,lead:5} 开减伤",
                    expected = {
                        "|cff6e7681{time:|r",
                        "|cffe0b4502:39|r",
                        "|cff6e7681，|r",
                        "|cff688fa0P1|r",
                        "|cff7d9384lead:5|r",
                    },
                },
                {
                    raw = "{time:0:30,L:2.5,p2} 开减伤",
                    expected = { "|cffe0b4500:30|r", "|cff7d9384L:2.5|r", "|cffb0825cp2|r" },
                },
                { raw = "{time:0:40,P3} 开减伤", expected = { "|cff8d78a1P3|r" } },
                { raw = "{time:0:40,p4} 开减伤", expected = { "|cff73a67cp4|r" } },
                { raw = "{time:0:40,i1} 开减伤", expected = { "|cffa87b82i1|r" } },
                { raw = "{time:0:40,I2} 开减伤", expected = { "|cffb57995I2|r" } },
                { raw = "{time:0:40,i3} 开减伤", expected = { "|cff9e8476i3|r" } },
                { raw = "{time:1:12,p2+} 开减伤", expected = { "|cffb0825cp2+|r" } },
                { raw = "{time:0:40,I1+,lead:5} 开减伤", expected = { "|cffa87b82I1+|r", "|cff7d9384lead:5|r" } },
                {
                    raw = "{time:0:40,countdown:3,lead:8} 开减伤",
                    expected = { "|cff72a8b8countdown:3|r", "|cff7d9384lead:8|r" },
                },
                { raw = "{time:0:40,CNT:4} 开减伤", expected = { "|cff72a8b8CNT:4|r" } },
                { raw = "{time:0:40,countdown} 开减伤", expected = { "|cff72a8b8countdown|r" } },
                { raw = "{time:0:40,CNT} 开减伤", expected = { "|cff72a8b8CNT|r" } },
            }
            for _, item in ipairs(cases) do
                local rendered = Syntax.ColorLine(item.raw)
                for _, token in ipairs(item.expected) do
                    assert.is_true(rendered:find(token, 1, true) ~= nil, "Missing " .. token .. " in " .. rendered)
                end
                assert.equals(item.raw, Syntax.Decode(rendered))
            end

            -- Distinct colors across all phases in each registered encounter.
            local ids = { "p1", "p2", "p3", "p4", "i1", "i2", "i3" }
            local seenColors = {}
            for _, id in ipairs(ids) do
                local hex = Syntax.GetPhaseColor(id)
                assert.is_nil(seenColors[hex], "Duplicate phase color for " .. id .. ": " .. tostring(hex))
                seenColors[hex] = id
            end
        end)

        it("highlights invalid/unknown time params and encounter-invalid phases in WARNING color", function()
            local coiledAltar = ns.EncounterCatalog.ID.COILED_ALTAR

            -- Invalid/unknown params highlight in WARNING.
            local invalidParams = "{time:1:75,p1,p2,lead:40,countdown:2,cnt:5,unknown} 开减伤"
            local renderedInvalid = Syntax.ColorLine(invalidParams)
            assert.is_true(renderedInvalid:find("|cffff5c8a1:75|r", 1, true) ~= nil)
            assert.is_true(renderedInvalid:find("|cff688fa0p1|r", 1, true) ~= nil)
            assert.is_true(renderedInvalid:find("|cffff5c8ap2|r", 1, true) ~= nil)
            assert.is_true(renderedInvalid:find("|cffff5c8alead:40|r", 1, true) ~= nil)
            assert.is_true(renderedInvalid:find("|cffff5c8acountdown:2|r", 1, true) ~= nil)
            assert.is_true(renderedInvalid:find("|cffff5c8acnt:5|r", 1, true) ~= nil)
            assert.is_true(renderedInvalid:find("|cffff5c8aunknown|r", 1, true) ~= nil)
            assert.equals(invalidParams, Syntax.Decode(renderedInvalid))

            -- Encounter-aware phase highlighting and cache isolation across encounters.
            local phaseLine = "{time:0:30,i1} 转阶段"
            local onGeneral = Syntax.ColorLine(phaseLine, nil, nil, 0)
            local onCoiledAltar = Syntax.ColorLine(phaseLine, nil, nil, coiledAltar)
            local onUnregistered = Syntax.ColorLine(phaseLine, nil, nil, 999999)
            assert.is_true(onGeneral:find("|cffa87b82i1|r", 1, true) ~= nil)
            assert.is_true(onCoiledAltar:find("|cffff5c8ai1|r", 1, true) ~= nil)
            assert.is_true(onUnregistered:find("|cffff5c8ai1|r", 1, true) ~= nil)

            local p2OnCoiled = Syntax.ColorLine("{time:0:30,p2} P2", nil, nil, coiledAltar)
            local p2PersistOnCoiled = Syntax.ColorLine("{time:1:12,p2+} P2+", nil, nil, coiledAltar)
            local i1PersistOnCoiled = Syntax.ColorLine("{time:0:30,i1+} I1+", nil, nil, coiledAltar)
            local p2OnUnregistered = Syntax.ColorLine("{time:0:30,p2} P2", nil, nil, 999999)
            local p1OnUnregistered = Syntax.ColorLine("{time:0:30,p1} P1", nil, nil, 999999)
            assert.is_true(p2OnCoiled:find("|cffb0825cp2|r", 1, true) ~= nil)
            assert.is_true(p2PersistOnCoiled:find("|cffb0825cp2+|r", 1, true) ~= nil)
            assert.is_true(i1PersistOnCoiled:find("|cffff5c8ai1+|r", 1, true) ~= nil)
            assert.is_true(p2OnUnregistered:find("|cffff5c8ap2|r", 1, true) ~= nil)
            assert.is_true(p1OnUnregistered:find("|cff688fa0p1|r", 1, true) ~= nil)
        end)

        it("leaves unclosed time blocks as plain body text", function()
            local raw = "{time:1:30 @tank 减伤"
            assert.equals(raw, Syntax.ColorLine(raw))
        end)

        it("colors audience tags by role, distance, group, unresolved warning, and exclusion priority", function()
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
            assert.is_true(rendered:find("|cffff5c8a@张三|r", 1, true) ~= nil)
            assert.is_true(rendered:find("|cffff5c8a@李四|r", 1, true) ~= nil)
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

        it("uses resolvePlayerColor for @player, keeps !@player excluded, and warns on unresolved tags", function()
            local raw = "{time:0:45} @张三 !@张三 @路人 集合"
            local noCallback = Syntax.ColorLine(raw)
            assert.is_true(noCallback:find("|cffff5c8a@张三|r", 1, true) ~= nil)
            assert.is_true(noCallback:find("|cffcc6666!@张三|r", 1, true) ~= nil)
            assert.is_true(noCallback:find("|cffff5c8a@路人|r", 1, true) ~= nil)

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
            assert.is_true(withCallback:find("|cffff5c8a@路人|r", 1, true) ~= nil)
            -- !@张三 must not query resolvePlayerColor.
            assert.same({ "张三", "路人" }, calls)
            assert.equals(raw, Syntax.Decode(withCallback))

            -- Default resolver via SetPlayerColorResolver also applies to RenderText and invalidates cache.
            Syntax.SetPlayerColorResolver(resolvePlayerColor)
            local rendered = Syntax.RenderText(raw)
            assert.is_true(rendered:find("|cff3fc7eb@张三|r", 1, true) ~= nil)
            assert.is_true(rendered:find("|cffcc6666!@张三|r", 1, true) ~= nil)
            assert.is_true(rendered:find("|cffff5c8a@路人|r", 1, true) ~= nil)

            Syntax.SetPlayerColorResolver(nil)
            local cleared = Syntax.RenderText(raw)
            assert.is_true(cleared:find("|cffff5c8a@张三|r", 1, true) ~= nil)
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

        it("colors placeholder mapping lines and resolves placeholder tags on time lines", function()
            local raw = table.concat({
                "@orb1 = Alice",
                "@mages = Alice Carol",
                "@partial = Alice Ghost",
                "@soak = Alice Bob",
                "@empty =",
                "@offline = Ghost",
                "@tank = Alice",
                "{time:0:30} @ORB1 @mages @partial @soak @empty @offline !@orb1 @tank 集合",
            }, "\n")

            local rendered = Syntax.RenderText(raw, nil, function(name)
                if name == "Alice" then
                    return "#3FC7EB"
                end
                if name == "Carol" then
                    return "3fc7eb"
                end
                if name == "Bob" then
                    return "#C79C6E"
                end
                return nil
            end)

            local lines = Syntax.SplitLines(rendered)
            -- Single-player in-raid placeholder adopts that player's class color.
            assert.equals("|cff3fc7eb@orb1|r |cff6e7681=|r |cff3fc7ebAlice|r", lines[1])
            -- Multi-player placeholder where all players share the same class adopts that class color.
            assert.equals("|cff3fc7eb@mages|r |cff6e7681=|r |cff3fc7ebAlice|r |cff3fc7ebCarol|r", lines[2])
            -- Multi-player placeholder with unresolved member falls back to @-tag color (#C9BD8C).
            assert.equals("|cffc9bd8c@partial|r |cff6e7681=|r |cff3fc7ebAlice|r |cffff5c8aGhost|r", lines[3])
            -- Multi-player placeholder with mixed classes uses @-tag fallback color (#C9BD8C).
            assert.equals("|cffc9bd8c@soak|r |cff6e7681=|r |cff3fc7ebAlice|r |cffc79c6eBob|r", lines[4])
            -- Empty and out-of-raid placeholders (and unrecognized RHS names) share the warning color.
            assert.equals("|cffff5c8a@empty|r |cff6e7681=|r", lines[5])
            assert.equals("|cffff5c8a@offline|r |cff6e7681=|r |cffff5c8aGhost|r", lines[6])
            -- Built-in tag redefinition is ignored and stays plain text.
            assert.equals("@tank = Alice", lines[7])

            -- Time line resolves placeholders case-insensitively and preserves exclusion & built-in colors.
            assert.is_true(lines[8]:find("|cff3fc7eb@ORB1|r", 1, true) ~= nil)
            assert.is_true(lines[8]:find("|cff3fc7eb@mages|r", 1, true) ~= nil)
            assert.is_true(lines[8]:find("|cffc9bd8c@partial|r", 1, true) ~= nil)
            assert.is_true(lines[8]:find("|cffc9bd8c@soak|r", 1, true) ~= nil)
            assert.is_true(lines[8]:find("|cffff5c8a@empty|r", 1, true) ~= nil)
            assert.is_true(lines[8]:find("|cffff5c8a@offline|r", 1, true) ~= nil)
            assert.is_true(lines[8]:find("|cffcc6666!@orb1|r", 1, true) ~= nil)
            assert.is_true(lines[8]:find("|cff6c9bc9@tank|r", 1, true) ~= nil)
            assert.equals(raw, Syntax.Decode(rendered))
            local rawLine4 = "@soak = Alice Bob"
            for rawPos = 0, #rawLine4 do
                assert.equals(rawPos, Syntax.DisplayToSource(lines[4], Syntax.SourceToDisplay(lines[4], rawPos)))
            end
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
            local line = "  {TIME:2:39，P1，I2+，LEAD:5,L:3,COUNTDOWN:3,CNT} @PlayerName 提醒，注意"
            local normalized, changed = Syntax.NormalizeLine(line)
            assert.is_true(changed)
            assert.equals("  {time:2:39,p1,i2+,lead:5,l:3,countdown:3,cnt} @PlayerName 提醒，注意", normalized)
        end)

        it("normalizes full-width colons inside {time:...} without touching colons in body", function()
            local line = "{TIME：1：30，LEAD：5，L：2.5，CNT：4} @tank 注意：躲技能"
            local normalized, changed = Syntax.NormalizeLine(line)
            assert.is_true(changed)
            assert.equals("{time:1:30,lead:5,l:2.5,cnt:4} @tank 注意：躲技能", normalized)
        end)

        it("normalizes full-width exclamation before @-tags without touching isolated, embedded, or body !", function()
            local line = "{time:1:30}！@tank ！@小王 ！@ foo！@bar 躲技能！"
            local normalized, changed = Syntax.NormalizeLine(line)
            assert.is_true(changed)
            assert.equals("{time:1:30}!@tank !@小王 ！@ foo！@bar 躲技能！", normalized)
        end)

        it("does not modify comments or plain lines and preserves end-of-line comments when normalizing", function()
            local comment = "-- {TIME：1：00，P1} ！@tank"
            local normalized, changed = Syntax.NormalizeLine(comment)
            assert.is_false(changed)
            assert.equals(comment, normalized)

            local plain = "！@tank 注意：躲技能"
            local plainNormalized, plainChanged = Syntax.NormalizeLine(plain)
            assert.is_false(plainChanged)
            assert.equals(plain, plainNormalized)

            local inlineComment = "{TIME：1：30，P1} ！@tank 减伤 -- ！@healer {TIME：2：00}"
            local inlineNormalized, inlineChanged = Syntax.NormalizeLine(inlineComment)
            assert.is_true(inlineChanged)
            assert.equals("{time:1:30,p1} !@tank 减伤 -- ！@healer {TIME：2：00}", inlineNormalized)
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
