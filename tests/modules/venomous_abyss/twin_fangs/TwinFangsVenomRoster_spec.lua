local Loader = require("helpers.loader")

local function Names(column)
    local names = {}
    for index, member in ipairs(column.members) do
        names[index] = member.name
    end
    return names
end

local function Groups(columns)
    local groups = {}
    for index, column in ipairs(columns) do
        groups[index] = column.group
    end
    return groups
end

local function Member(name, subgroup, index, extras)
    local member = {
        name = name,
        subgroup = subgroup,
        index = index,
        classFile = "MAGE",
        unit = "raid" .. index,
    }
    if extras then
        for key, value in pairs(extras) do
            member[key] = value
        end
    end
    return member
end

describe("TwinFangs venom roster", function()
    local ns, Module, Schema, VenomRoster

    before_each(function()
        ns = Loader.Load()
        ns.Modules.Start(ns.Database.Load(nil))
        Module = ns.Modules.Get("TwinFangs")
        Schema = ns.Modules.Internals("TwinFangs").Schema
        VenomRoster = ns.Modules.Internals("TwinFangs").VenomRoster
    end)

    it("places a single player in one group-1 column", function()
        local columns = VenomRoster.Organize({ Member("A", 1, 1) })
        assert.equals(1, #columns)
        assert.equals(1, columns[1].group)
        assert.same({ "A" }, Names(columns[1]))
    end)

    it("maps raid sizes 1 through 30 onto populated subgroups", function()
        for size = 1, 30 do
            local members = VenomRoster.BuildPreviewMembers(size)
            assert.equals(size, #members)
            local columns = VenomRoster.Organize(members)
            local expectedGroups = math.ceil(size / VenomRoster.MAX_GROUP_SIZE)
            assert.equals(expectedGroups, #columns, "size " .. size)
            local counted = 0
            for slot, column in ipairs(columns) do
                assert.equals(slot, column.group)
                counted = counted + #column.members
                if slot < expectedGroups then
                    assert.equals(VenomRoster.MAX_GROUP_SIZE, #column.members)
                else
                    local remainder = size % VenomRoster.MAX_GROUP_SIZE
                    if remainder == 0 then
                        remainder = VenomRoster.MAX_GROUP_SIZE
                    end
                    assert.equals(remainder, #column.members)
                end
            end
            assert.equals(size, counted)
        end
    end)

    it("uses subgroup membership rather than raid token order", function()
        local columns = VenomRoster.Organize({
            Member("LateGroup1", 1, 12),
            Member("Group3", 3, 2),
            Member("EarlyGroup1", 1, 4),
            Member("Group2", 2, 7),
        })
        assert.same({ 1, 2, 3 }, Groups(columns))
        assert.same({ "EarlyGroup1", "LateGroup1" }, Names(columns[1]))
        assert.same({ "Group2" }, Names(columns[2]))
        assert.same({ "Group3" }, Names(columns[3]))
    end)

    it("keeps uneven subgroup sizes and omits empty groups", function()
        local columns = VenomRoster.Organize({
            Member("G1a", 1, 1),
            Member("G3a", 3, 2),
            Member("G3b", 3, 3),
            Member("G3c", 3, 4),
            Member("G5a", 5, 5),
            Member("G5b", 5, 6),
        })
        assert.same({ 1, 3, 5 }, Groups(columns))
        assert.equals(1, #columns[1].members)
        assert.equals(3, #columns[2].members)
        assert.equals(2, #columns[3].members)
    end)

    it("ignores empty subgroups even when later groups are filled", function()
        local columns = VenomRoster.Organize({
            Member("G1", 1, 1),
            Member("G6", 6, 2),
        })
        assert.same({ 1, 6 }, Groups(columns))
        assert.equals(2, #columns)
    end)

    it("orders members by roster index, not input order or stack counts", function()
        local columns = VenomRoster.Organize({
            Member("Third", 1, 30, { stacks = 9 }),
            Member("First", 1, 2, { stacks = 1 }),
            Member("Second", 1, 11, { stacks = 0 }),
        })
        assert.same({ "First", "Second", "Third" }, Names(columns[1]))
    end)

    it("reassigns a player when their subgroup changes", function()
        local alpha = Member("Alpha", 1, 1)
        local beta = Member("Beta", 1, 2)
        local gamma = Member("Gamma", 2, 3)
        local before = VenomRoster.Organize({ alpha, beta, gamma })
        assert.same({ 1, 2 }, Groups(before))
        assert.same({ "Alpha", "Beta" }, Names(before[1]))
        assert.same({ "Gamma" }, Names(before[2]))

        beta.subgroup = 3
        local after = VenomRoster.Organize({ alpha, beta, gamma })
        assert.same({ 1, 2, 3 }, Groups(after))
        assert.same({ "Alpha" }, Names(after[1]))
        assert.same({ "Gamma" }, Names(after[2]))
        assert.same({ "Beta" }, Names(after[3]))
    end)

    it("drops members outside groups 1-6 and caps a group at five", function()
        local members = {}
        for index = 1, 7 do
            members[index] = Member("G1-" .. index, 1, index)
        end
        members[8] = Member("G7", 7, 8)
        members[9] = Member("G8", 8, 9)
        local columns = VenomRoster.Organize(members)
        assert.equals(1, #columns)
        assert.equals(5, #columns[1].members)
        assert.same({ "G1-1", "G1-2", "G1-3", "G1-4", "G1-5" }, Names(columns[1]))
    end)

    it("keeps mock stacks on a side channel instead of reordering the roster", function()
        local members = VenomRoster.BuildPreviewMembers(10)
        local stacks = VenomRoster.PreviewStacksByIndex(members)
        members[5].subgroup = 2
        local shuffled = { members[10], members[1], members[5], members[2] }
        local columns = VenomRoster.Organize(shuffled)
        assert.same({ "Player1", "Player2" }, Names(columns[1]))
        assert.same({ "Player5", "Player10" }, Names(columns[2]))
        assert.equals(0, stacks[1])
        assert.equals(9, stacks[10])
        assert.equals(4, stacks[5])
    end)

    it("builds named preview sizes and gapped/uneven group layouts", function()
        assert.equals(1, #VenomRoster.BuildPreviewMembers(1))
        assert.equals(5, #VenomRoster.BuildPreviewMembers("5"))
        assert.equals(20, #VenomRoster.BuildPreviewMembers(nil))
        local gaps = VenomRoster.Organize(VenomRoster.BuildPreviewMembers("gaps"))
        assert.same({ 1, 3, 5 }, Groups(gaps))
        local uneven = VenomRoster.Organize(VenomRoster.BuildPreviewMembers("uneven"))
        assert.same({ 1, 2, 4 }, Groups(uneven))
        assert.equals(5, #uneven[1].members)
        assert.equals(1, #uneven[2].members)
        assert.equals(3, #uneven[3].members)
        local custom = VenomRoster.Organize(VenomRoster.BuildPreviewMembers({ groups = { 6, 6, 1 } }))
        assert.same({ 1, 6 }, Groups(custom))
        assert.equals(1, #custom[1].members)
        assert.equals(2, #custom[2].members)
    end)

    it("defaults the venom roster off and restores appearance from SavedVariables", function()
        assert.is_false(Module:IsVenomRosterEnabled())
        assert.equals(Schema.VENOM_ROSTER_COLUMNS_DEFAULT, Module:GetVenomRosterColumns())
        assert.equals(Schema.VENOM_ROSTER_ROW_HEIGHT_DEFAULT, Module:GetVenomRosterRowHeight())
        assert.equals(Schema.VENOM_ROSTER_ROW_GAP_DEFAULT, Module:GetVenomRosterRowGap())
        assert.equals(Schema.VENOM_ROSTER_COLUMN_GAP_DEFAULT, Module:GetVenomRosterColumnGap())
        assert.equals(Schema.VENOM_ROSTER_BACKGROUND_OPACITY_DEFAULT, Module:GetVenomRosterBackgroundOpacity())
        assert.equals(Schema.VENOM_ROSTER_BAR_OPACITY_DEFAULT, Module:GetVenomRosterBarOpacity())
        assert.equals(Schema.VENOM_ROSTER_NAME_FONT_SIZE_DEFAULT, Module:GetVenomRosterNameFontSize())
        assert.equals(Schema.VENOM_ROSTER_STACK_FONT_SIZE_DEFAULT, Module:GetVenomRosterStackFontSize())
        assert.equals(Schema.VENOM_ROSTER_NAME_COLUMN_WIDTH_DEFAULT, Module:GetVenomRosterNameColumnWidth())
        assert.equals("flat", Module:GetVenomRosterBarTexture())
        assert.equals(ns.Assets.Textures.WHITE, Module:GetVenomRosterBarTexturePath())
        assert.same(Schema.VENOM_ROSTER_BAR_COLOR_DEFAULT, Module:GetVenomRosterBarColor())
        assert.same(Schema.VENOM_ROSTER_NUMBER_COLOR_DEFAULT, Module:GetVenomRosterNumberColor())
        assert.same(Schema.DefaultVenomRosterPosition(), Module:GetVenomRosterPosition())

        Module:SetVenomRosterEnabled(true)
        Module:SetVenomRosterColumns(2)
        Module:SetVenomRosterRowHeight(24)
        Module:SetVenomRosterRowGap(3)
        Module:SetVenomRosterColumnGap(0)
        Module:SetVenomRosterBackgroundOpacity(0.4)
        Module:SetVenomRosterBarOpacity(0.25)
        Module:SetVenomRosterNameColumnWidth(80)
        Module:SetVenomRosterNameFontSize(14)
        Module:SetVenomRosterStackFontSize(18)
        Module:SetVenomRosterBarTexture("raid")
        assert.is_false(pcall(Module.SetVenomRosterBarTexture, Module, "missing"))
        Module:SetVenomRosterBarColor({ r = 0.2, g = 0.8, b = 0.3 })
        assert.is_false(pcall(Module.SetVenomRosterBarColor, Module, { r = 1 }))
        Module:SetVenomRosterNumberColor({ r = 1, g = 0.5, b = 0.2 })
        assert.is_false(pcall(Module.SetVenomRosterNumberColor, Module, { r = 1 }))
        local position = { point = "TOP", relativePoint = "TOP", x = 12, y = -8 }
        Module:SetVenomRosterPosition(position)

        local reloaded = Loader.Load()
        reloaded.Modules.Start(reloaded.Database.Load({
            modules = {
                TwinFangs = {
                    venomRoster = {
                        enabled = true,
                        columns = 2,
                        rowHeight = 24,
                        rowGap = 3,
                        columnGap = 0,
                        backgroundOpacity = 0.4,
                        barOpacity = 0.25,
                        nameColumnWidth = 80,
                        nameFontSize = 14,
                        stackFontSize = 18,
                        barTexture = "raid",
                        barColor = { r = 0.2, g = 0.8, b = 0.3 },
                        numberColor = { r = 1, g = 0.5, b = 0.2 },
                    },
                    venomRosterPosition = position,
                },
            },
        }))
        local loaded = reloaded.Modules.Get("TwinFangs")
        assert.is_true(loaded:IsVenomRosterEnabled())
        assert.equals(2, loaded:GetVenomRosterColumns())
        assert.equals(24, loaded:GetVenomRosterRowHeight())
        assert.equals(3, loaded:GetVenomRosterRowGap())
        assert.equals(0, loaded:GetVenomRosterColumnGap())
        assert.equals(0.4, loaded:GetVenomRosterBackgroundOpacity())
        assert.equals(0.25, loaded:GetVenomRosterBarOpacity())
        assert.equals(80, loaded:GetVenomRosterNameColumnWidth())
        assert.equals(14, loaded:GetVenomRosterNameFontSize())
        assert.equals(18, loaded:GetVenomRosterStackFontSize())
        assert.equals("raid", loaded:GetVenomRosterBarTexture())
        assert.equals(reloaded.Assets.Textures.RAID_BAR, loaded:GetVenomRosterBarTexturePath())
        assert.same({ r = 0.2, g = 0.8, b = 0.3 }, loaded:GetVenomRosterBarColor())
        assert.same({ r = 1, g = 0.5, b = 0.2 }, loaded:GetVenomRosterNumberColor())
        assert.same(position, loaded:GetVenomRosterPosition())
    end)

    it("restores appearance without turning the roster off", function()
        Module:SetVenomRosterEnabled(true)
        Module:SetVenomRosterColumns(1)
        Module:SetVenomRosterRowHeight(24)
        Module:SetVenomRosterRowGap(5)
        Module:SetVenomRosterColumnGap(20)
        Module:SetVenomRosterNameColumnWidth(160)
        Module:SetVenomRosterNameFontSize(10)
        Module:SetVenomRosterStackFontSize(20)
        Module:SetVenomRosterBarTexture("raid")
        Module:SetVenomRosterBarColor({ r = 1, g = 0, b = 0 })
        Module:SetVenomRosterNumberColor({ r = 0, g = 1, b = 0 })
        Module:SetVenomRosterBackgroundOpacity(0.9)
        Module:SetVenomRosterBarOpacity(0.5)
        Module:ResetVenomRosterAppearance()
        assert.is_true(Module:IsVenomRosterEnabled())
        assert.equals(Schema.VENOM_ROSTER_COLUMNS_DEFAULT, Module:GetVenomRosterColumns())
        assert.equals(Schema.VENOM_ROSTER_ROW_HEIGHT_DEFAULT, Module:GetVenomRosterRowHeight())
        assert.equals(Schema.VENOM_ROSTER_ROW_GAP_DEFAULT, Module:GetVenomRosterRowGap())
        assert.equals(Schema.VENOM_ROSTER_COLUMN_GAP_DEFAULT, Module:GetVenomRosterColumnGap())
        assert.equals(Schema.VENOM_ROSTER_NAME_COLUMN_WIDTH_DEFAULT, Module:GetVenomRosterNameColumnWidth())
        assert.equals(Schema.VENOM_ROSTER_NAME_FONT_SIZE_DEFAULT, Module:GetVenomRosterNameFontSize())
        assert.equals(Schema.VENOM_ROSTER_STACK_FONT_SIZE_DEFAULT, Module:GetVenomRosterStackFontSize())
        assert.equals(Schema.VENOM_ROSTER_BAR_TEXTURE_DEFAULT, Module:GetVenomRosterBarTexture())
        assert.same(Schema.VENOM_ROSTER_BAR_COLOR_DEFAULT, Module:GetVenomRosterBarColor())
        assert.same(Schema.VENOM_ROSTER_NUMBER_COLOR_DEFAULT, Module:GetVenomRosterNumberColor())
        assert.equals(Schema.VENOM_ROSTER_BACKGROUND_OPACITY_DEFAULT, Module:GetVenomRosterBackgroundOpacity())
        assert.equals(Schema.VENOM_ROSTER_BAR_OPACITY_DEFAULT, Module:GetVenomRosterBarOpacity())
    end)

    it("detects Pit of Fangs in instance 3004 for either locale name", function()
        local Instance = ns.Api.Instance
        local Encounter = ns.Modules.Internals("TwinFangs").Encounter
        Instance.info.instanceID = 3004
        Instance.subZoneText = "Pit of Fangs"
        assert.is_true(Encounter:IsInRoom())
        Instance.subZoneText = "毒牙深渊"
        assert.is_true(Encounter:IsInRoom())
        Instance.subZoneText = "Altar of the Six Winds"
        assert.is_false(Encounter:IsInRoom())
        Instance.subZoneText = "Pit of Fangs"
        Instance.info.instanceID = 0
        assert.is_false(Encounter:IsInRoom())
    end)

    it("maps raid roster slots onto raid unit tokens and subgroup order", function()
        local Group = ns.Api.Group
        Group.inRaid = true
        Group.members = {
            Member("LateGroup1", 1, 12),
            Member("Group3", 3, 2),
            Member("EarlyGroup1", 1, 4),
        }
        Group.members[1].unit = nil
        Group.members[2].unit = nil
        Group.members[3].unit = nil
        local members = VenomRoster.CollectLiveMembers()
        assert.equals("raid12", members[1].unit)
        assert.equals("raid2", members[2].unit)
        assert.equals("raid4", members[3].unit)
        local columns = VenomRoster.Organize(members)
        assert.same({ "EarlyGroup1", "LateGroup1" }, Names(columns[1]))
        assert.same({ "Group3" }, Names(columns[2]))
        assert.equals("raid4", columns[1].members[1].unit)
        assert.equals("raid12", columns[1].members[2].unit)
        assert.equals("raid2", columns[2].members[1].unit)
    end)

    it("uses player and party tokens when not in a raid", function()
        local Group = ns.Api.Group
        local Unit = ns.Api.Unit
        Group.inRaid = false
        Group.inGroup = true
        Group.numMembers = 3
        Unit.SetForTests("player", { exists = true, name = "You", guid = "Player-1" })
        Unit.SetForTests("party1", { exists = true, name = "Ally", guid = "Player-2" })
        Unit.SetForTests("party2", { exists = true, name = "Friend", guid = "Player-3" })
        local members = VenomRoster.CollectLiveMembers()
        assert.equals(3, #members)
        assert.equals("player", members[1].unit)
        assert.equals("party1", members[2].unit)
        assert.equals("party2", members[3].unit)
        assert.equals(1, members[1].subgroup)
        assert.equals(1, members[3].subgroup)
    end)

    it("clamps invalid venom roster saved values without a migration", function()
        local fresh = Loader.Load()
        fresh.Modules.Start(fresh.Database.Load({
            modules = {
                TwinFangs = {
                    venomRoster = {
                        columns = 9,
                        rowHeight = 1,
                        rowGap = 9,
                        columnGap = -1,
                        backgroundOpacity = 2,
                        barOpacity = -1,
                        nameColumnWidth = 1,
                        nameFontSize = 0,
                        stackFontSize = 100,
                        barTexture = "missing",
                        barColor = { r = "bad", g = 0, b = 0 },
                        numberColor = { r = "bad", g = 0, b = 0 },
                    },
                    venomRosterPosition = { point = "CENTER", relativePoint = "CENTER", x = "bad", y = 0 },
                },
            },
        }))
        local loaded = fresh.Modules.Get("TwinFangs")
        local loadedSchema = fresh.Modules.Internals("TwinFangs").Schema
        assert.is_false(loaded:IsVenomRosterEnabled())
        assert.is_nil(loaded.db.venomRoster.scale)
        assert.equals(loadedSchema.VENOM_ROSTER_COLUMNS_MAX, loaded:GetVenomRosterColumns())
        assert.equals(loadedSchema.VENOM_ROSTER_ROW_HEIGHT_MIN, loaded:GetVenomRosterRowHeight())
        assert.equals(loadedSchema.VENOM_ROSTER_ROW_GAP_MAX, loaded:GetVenomRosterRowGap())
        assert.equals(loadedSchema.VENOM_ROSTER_COLUMN_GAP_MIN, loaded:GetVenomRosterColumnGap())
        assert.equals(loadedSchema.VENOM_ROSTER_BACKGROUND_OPACITY_MAX, loaded:GetVenomRosterBackgroundOpacity())
        assert.equals(loadedSchema.VENOM_ROSTER_BAR_OPACITY_MIN, loaded:GetVenomRosterBarOpacity())
        assert.equals(loadedSchema.VENOM_ROSTER_NAME_COLUMN_WIDTH_MIN, loaded:GetVenomRosterNameColumnWidth())
        assert.equals(loadedSchema.VENOM_ROSTER_NAME_FONT_SIZE_MIN, loaded:GetVenomRosterNameFontSize())
        assert.equals(loadedSchema.VENOM_ROSTER_STACK_FONT_SIZE_MAX, loaded:GetVenomRosterStackFontSize())
        assert.equals(loadedSchema.VENOM_ROSTER_BAR_TEXTURE_DEFAULT, loaded:GetVenomRosterBarTexture())
        assert.same(loadedSchema.VENOM_ROSTER_BAR_COLOR_DEFAULT, loaded:GetVenomRosterBarColor())
        assert.same(loadedSchema.VENOM_ROSTER_NUMBER_COLOR_DEFAULT, loaded:GetVenomRosterNumberColor())
        assert.same(loadedSchema.DefaultVenomRosterPosition(), loaded:GetVenomRosterPosition())
    end)
end)
