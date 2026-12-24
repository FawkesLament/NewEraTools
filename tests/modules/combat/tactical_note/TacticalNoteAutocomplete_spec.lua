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
            assert.is_nil(Autocomplete.ExtractContext("@张三", #"@张三"))
            assert.is_nil(Autocomplete.ExtractContext("{time:0:30 @张", #"{time:0:30 @张"))
            assert.is_nil(Autocomplete.ExtractContext("{time:@张}", #"{time:@张"))
            assert.is_nil(Autocomplete.ExtractContext("{time:0:30} foo@bar", #"{time:0:30} foo@bar"))
            assert.is_nil(Autocomplete.ExtractContext("{time:0:30} @张三 集合", #"{time:0:30} @张"))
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

        it("returns built-in tags when solo", function()
            local candidates = Autocomplete.GetCandidates("", "@", {})
            assert.is_true(#candidates >= 14)
            assert.equals("@tank", candidates[1].displayText)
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
        end)
    end)
end)
