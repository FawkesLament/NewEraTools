local Loader = require("helpers.loader")

describe("TacticalNote Autocomplete", function()
    local ns, Autocomplete

    before_each(function()
        ns = Loader.Load()
        ns.Modules.Start(ns.Database.Load(nil))
        Autocomplete = ns.Modules.Internals("TacticalNote").Autocomplete
    end)

    describe("ExtractContext", function()
        it("detects @ and !@ triggers after a closed time block including multiple groups on one line", function()
            local line1 = "{time:0:30} @"
            local ctx1 = Autocomplete.ExtractContext(line1, #line1)
            assert.same({
                prefix = "@",
                query = "",
                replaceStart = #"{time:0:30} ",
                replaceEnd = #line1,
            }, ctx1)

            local line2 = "{time:1:30,p1} @张三 信息1 !@小"
            local ctx2 = Autocomplete.ExtractContext(line2, #line2)
            assert.same({
                prefix = "!@",
                query = "小",
                replaceStart = #"{time:1:30,p1} @张三 信息1 ",
                replaceEnd = #line2,
            }, ctx2)

            local line3 = "{time:0:45}@t"
            local ctx3 = Autocomplete.ExtractContext(line3, #line3)
            assert.same({
                prefix = "@",
                query = "t",
                replaceStart = #"{time:0:45}",
                replaceEnd = #line3,
            }, ctx3)
        end)

        it("ignores comments, plain lines, carets inside time blocks, embedded @, and mid-token carets", function()
            assert.is_nil(Autocomplete.ExtractContext("-- {time:0:30} @张", #"-- {time:0:30} @张"))
            assert.is_nil(Autocomplete.ExtractContext("# {time:0:30} @张", #"# {time:0:30} @张"))
            assert.is_nil(Autocomplete.ExtractContext("{time:0:30} @all -- @张", #"{time:0:30} @all -- @张"))
            assert.is_nil(Autocomplete.ExtractContext("@orbCarrier1 = Alice -- Al", #"@orbCarrier1 = Alice -- Al"))
            assert.is_nil(Autocomplete.ExtractContext("@张三", #"@张三"))
            assert.is_nil(Autocomplete.ExtractContext("{time:0:30 @张", #"{time:0:30 @张"))
            assert.is_nil(Autocomplete.ExtractContext("{time:@张}", #"{time:@张"))
            assert.is_nil(Autocomplete.ExtractContext("{time:0:30} foo@bar", #"{time:0:30} foo@bar"))
            assert.is_nil(Autocomplete.ExtractContext("{time:0:30} @张三 集合", #"{time:0:30} @张"))

            -- Still triggers before an end-of-line comment on the same line.
            local beforeComment = "{time:0:30} @t -- 备注"
            assert.same({
                prefix = "@",
                query = "t",
                replaceStart = #"{time:0:30} ",
                replaceEnd = #"{time:0:30} @t",
            }, Autocomplete.ExtractContext(beforeComment, #"{time:0:30} @t"))

            local mappingBeforeComment = "@orbCarrier1 = Al -- 备注"
            assert.same({
                prefix = "",
                query = "Al",
                replaceStart = #"@orbCarrier1 = ",
                replaceEnd = #"@orbCarrier1 = Al",
            }, Autocomplete.ExtractContext(mappingBeforeComment, #"@orbCarrier1 = Al"))
        end)

        it("detects mapping-line RHS triggers after = and ignores LHS, bare =, or built-in mappings", function()
            local line1 = "@orbCarrier1 = "
            assert.same({
                prefix = "",
                query = "",
                replaceStart = #line1,
                replaceEnd = #line1,
            }, Autocomplete.ExtractContext(line1, #line1))

            local line2 = "@orbCarrier1 = Alice Bo"
            assert.same({
                prefix = "",
                query = "Bo",
                replaceStart = #"@orbCarrier1 = Alice ",
                replaceEnd = #line2,
            }, Autocomplete.ExtractContext(line2, #line2))

            assert.is_nil(Autocomplete.ExtractContext("@orbCarrier1 =", #"@orbCarrier1 ="))
            assert.is_nil(Autocomplete.ExtractContext("@orbCarrier1 = Alice", #"@orbCarrier1"))
            assert.is_nil(Autocomplete.ExtractContext("@tank = Al", #"@tank = Al"))
            assert.is_nil(Autocomplete.ExtractContext("-- @orbCarrier1 = Al", #"-- @orbCarrier1 = Al"))
        end)
    end)

    describe("GetCandidates", function()
        it("orders roster members by role and subgroup ahead of built-in tags and disambiguates duplicates", function()
            ns.Api.Unit.GetClassColor = function(classFile)
                local map = {
                    WARRIOR = { r = 0.78, g = 0.61, b = 0.43 },
                    PRIEST = { r = 1.0, g = 1.0, b = 1.0 },
                    MAGE = { r = 0.25, g = 0.78, b = 0.92 },
                }
                return map[classFile]
            end

            local members = {
                { name = "法神-安苏", fullName = "法神-安苏", classFile = "MAGE", role = "DAMAGER", subgroup = 2 },
                { name = "牧师甲", fullName = "牧师甲-白银之手", classFile = "PRIEST", role = "HEALER", subgroup = 1 },
                { name = "重名-白银之手", fullName = "重名-白银之手", classFile = "WARRIOR", role = "TANK", subgroup = 1 },
                { name = "重名-安苏", fullName = "重名-安苏", classFile = "MAGE", role = "DAMAGER", subgroup = 3 },
            }

            local candidates = Autocomplete.GetCandidates("", "@", members)
            assert.equals("重名-白银之手", candidates[1].insertValue)
            assert.equals("@重名-白银之手", candidates[1].displayText)
            assert.equals("member", candidates[1].kind)
            assert.equals(0.78, candidates[1].r)

            assert.equals("牧师甲", candidates[2].insertValue)
            assert.equals("法神", candidates[3].insertValue)
            assert.equals("重名-安苏", candidates[4].insertValue)
            assert.equals("tank", candidates[5].insertValue)
            assert.equals("tag", candidates[5].kind)
        end)

        it("filters by prefix before substring, matches localized tag labels, and preserves !@ prefix", function()
            local members = {
                { name = "Alice", fullName = "Alice-Realm", classFile = "PRIEST", role = "HEALER", subgroup = 1 },
                { name = "Malice", fullName = "Malice-Realm", classFile = "MAGE", role = "DAMAGER", subgroup = 1 },
            }

            local filtered = Autocomplete.GetCandidates("ali", "!@", members)
            assert.equals(2, #filtered)
            assert.equals("!@Alice", filtered[1].displayText)
            assert.equals("!@Malice", filtered[2].displayText)

            local zhTag = Autocomplete.GetCandidates("坦", "@", {})
            assert.equals(1, #zhTag)
            assert.equals("@tank", zhTag[1].displayText)
        end)

        it("returns built-in tags when roster override is empty", function()
            local candidates = Autocomplete.GetCandidates("", "@", {})
            assert.is_true(#candidates >= 14)
            assert.equals("@tank", candidates[1].displayText)
        end)

        it("includes the player's own name when not in a group", function()
            ns.Api.Player.fullName = "小明-白银之手"
            ns.Api.Player.classFile = "DRUID"
            ns.Api.Player.role = "HEALER"
            ns.Api.Unit.GetClassColor = function(classFile)
                if classFile == "DRUID" then
                    return { r = 1.0, g = 0.49, b = 0.04 }
                end
            end

            -- Audience line: solo player appears ahead of built-in tags with class color and role badge.
            local audience = Autocomplete.GetCandidates("", "@", nil)
            assert.equals("member", audience[1].kind)
            assert.equals("小明", audience[1].insertValue)
            assert.equals("@小明", audience[1].displayText)
            assert.equals(ns.L.ROLE_HEALER, audience[1].badge)
            assert.equals(1.0, audience[1].r)
            assert.equals("tag", audience[2].kind)
            assert.equals("@tank", audience[2].displayText)

            -- Mapping-line RHS: returns the solo player without @ prefix.
            local rhs = Autocomplete.GetCandidates("", "", nil)
            assert.equals(1, #rhs)
            assert.equals("小明", rhs[1].insertValue)
            assert.equals("小明", rhs[1].displayText)

            -- Querying by player name or !@ prefix matches the solo player.
            local queried = Autocomplete.GetCandidates("小", "!@", nil)
            assert.equals(1, #queried)
            assert.equals("!@小明", queried[1].displayText)

            -- Placeholders mapped to other players stay neutral while a single mapping to self gets class color.
            local withPlaceholder = Autocomplete.GetCandidates(
                "",
                "@",
                nil,
                "@orbCarrier1 = Alice\n@selfRole = 小明\n{time:0:30} @"
            )
            assert.equals("placeholder", withPlaceholder[1].kind)
            assert.equals("@orbCarrier1", withPlaceholder[1].displayText)
            assert.equals(0xc9 / 255, withPlaceholder[1].r)
            assert.equals(0xbd / 255, withPlaceholder[1].g)
            assert.equals(0x8c / 255, withPlaceholder[1].b)
            assert.equals("placeholder", withPlaceholder[2].kind)
            assert.equals("@selfRole", withPlaceholder[2].displayText)
            assert.equals(1.0, withPlaceholder[2].r)
            assert.equals(0.49, withPlaceholder[2].g)
            assert.equals(0.04, withPlaceholder[2].b)
            assert.equals("member", withPlaceholder[3].kind)
            assert.equals("@小明", withPlaceholder[3].displayText)

            -- Gracefully falls back to built-in tags if player name is unavailable.
            ns.Api.Player.fullName = nil
            local noName = Autocomplete.GetCandidates("", "@", nil)
            assert.equals("tag", noName[1].kind)
            assert.equals("@tank", noName[1].displayText)
        end)

        it("ranks placeholders ahead of members on audience lines and returns members on mapping RHS", function()
            local members = {
                { name = "Alice", fullName = "Alice-Realm", classFile = "PRIEST", role = "HEALER", subgroup = 1 },
                { name = "Bob", fullName = "Bob-Realm", classFile = "MAGE", role = "DAMAGER", subgroup = 2 },
            }
            local rawNote = "@orbCarrier1 = Alice\n@soakTeam =\n{time:0:30} @"

            local audience = Autocomplete.GetCandidates("", "@", members, rawNote)
            assert.equals("placeholder", audience[1].kind)
            assert.equals("@orbCarrier1", audience[1].displayText)
            assert.equals("Alice", audience[1].badge)
            assert.equals("placeholder", audience[2].kind)
            assert.equals("@soakTeam", audience[2].displayText)
            assert.equals(ns.L.TACTICAL_NOTE_PLACEHOLDER_UNASSIGNED, audience[2].badge)
            assert.equals("member", audience[3].kind)

            -- Matches placeholder by mapped player name and preserves !@ prefix.
            local byMappedPlayer = Autocomplete.GetCandidates("ali", "!@", members, rawNote)
            assert.equals("!@orbCarrier1", byMappedPlayer[1].displayText)
            assert.equals("!@Alice", byMappedPlayer[2].displayText)

            -- Mapping-line RHS (prefix = "") returns roster members only without @ prefix.
            local rhs = Autocomplete.GetCandidates("", "", members, rawNote)
            assert.equals(2, #rhs)
            assert.equals("Alice", rhs[1].displayText)
            assert.equals("Alice", rhs[1].insertValue)
            assert.equals("Bob", rhs[2].displayText)
        end)
    end)

    describe("ApplyCompletion", function()
        it("replaces the active token, appends a space when needed, and avoids double spaces", function()
            local raw1 = "line1\n{time:0:30} @张"
            local ctx1 = Autocomplete.ExtractContext(raw1, #raw1)
            local nextText1, nextCaret1 = Autocomplete.ApplyCompletion(raw1, ctx1, "张三")
            assert.equals("line1\n{time:0:30} @张三 ", nextText1)
            assert.equals(#nextText1, nextCaret1)

            local raw2 = "{time:0:30} !@t 减伤"
            local ctx2 = Autocomplete.ExtractContext(raw2, #"{time:0:30} !@t")
            local nextText2, nextCaret2 = Autocomplete.ApplyCompletion(raw2, ctx2, "tank")
            assert.equals("{time:0:30} !@tank 减伤", nextText2)
            assert.equals(#"{time:0:30} !@tank", nextCaret2)

            local raw3 = "@orbCarrier1 = Al"
            local ctx3 = Autocomplete.ExtractContext(raw3, #raw3)
            local nextText3, nextCaret3 = Autocomplete.ApplyCompletion(raw3, ctx3, "Alice")
            assert.equals("@orbCarrier1 = Alice ", nextText3)
            assert.equals(#nextText3, nextCaret3)
        end)
    end)
end)
