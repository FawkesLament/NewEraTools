-- Production api/Player.lua. Feature specs keep tests/helpers/fakes/Player.lua.

describe("Player production", function()
    local saved = {}

    local function SaveGlobals()
        saved.C_SpecializationInfo = C_SpecializationInfo
        saved.GetSpecializationInfoByID = GetSpecializationInfoByID
        saved.GetNumClasses = GetNumClasses
        saved.GetClassInfo = GetClassInfo
        saved.GetNumSpecializationsForClassID = GetNumSpecializationsForClassID
        saved.GetSpecializationInfoForClassID = GetSpecializationInfoForClassID
        saved.RepopMe = RepopMe
    end

    local function Load()
        local ns = { Api = {} }
        assert(loadfile("api/Player.lua"))("NewEraTools", ns)
        return ns.Api.Player
    end

    before_each(function()
        SaveGlobals()
        C_SpecializationInfo = nil
        GetSpecializationInfoByID = nil
        GetNumClasses = nil
        GetClassInfo = nil
        GetNumSpecializationsForClassID = nil
        GetSpecializationInfoForClassID = nil
        RepopMe = nil
    end)

    after_each(function()
        C_SpecializationInfo = saved.C_SpecializationInfo
        GetSpecializationInfoByID = saved.GetSpecializationInfoByID
        GetNumClasses = saved.GetNumClasses
        GetClassInfo = saved.GetClassInfo
        GetNumSpecializationsForClassID = saved.GetNumSpecializationsForClassID
        GetSpecializationInfoForClassID = saved.GetSpecializationInfoForClassID
        RepopMe = saved.RepopMe
    end)

    it("returns the specialization icon from the client", function()
        GetSpecializationInfoByID = function(specId)
            if specId == 105 then
                return specId, "Restoration", "desc", 136041, "HEALER"
            end
        end
        local Player = Load()

        assert.equals(136041, Player.GetSpecializationIcon(105))
    end)

    it("returns nil when the specialization or its icon is missing", function()
        GetSpecializationInfoByID = function()
            return 105, "Restoration", "desc", "", "HEALER"
        end
        local Player = Load()

        assert.is_nil(Player.GetSpecializationIcon(nil))
        assert.is_nil(Player.GetSpecializationIcon(0))
        assert.is_nil(Player.GetSpecializationIcon(105))

        GetSpecializationInfoByID = nil
        Player = Load()
        assert.is_nil(Player.GetSpecializationIcon(105))
    end)

    it("releases the spirit through RepopMe", function()
        local calls = 0
        RepopMe = function()
            calls = calls + 1
        end
        local Player = Load()
        Player.ReleaseSpirit()
        assert.equals(1, calls)
    end)

    it("does nothing when RepopMe is missing", function()
        RepopMe = nil
        local Player = Load()
        Player.ReleaseSpirit()
    end)

    it("resolves classFile and role from GetSpecializationInfoByID", function()
        GetSpecializationInfoByID = function(specId)
            if specId == 62 then
                return 62, "Arcane", "desc", 135932, "DAMAGER", "MAGE", "Mage"
            end
        end
        local Player = Load()

        assert.equals("MAGE", Player.GetClassFileForSpecialization(62))
        assert.equals("DAMAGER", Player.GetRoleForSpecialization(62))
        assert.is_nil(Player.GetClassFileForSpecialization(999))
        assert.is_nil(Player.GetRoleForSpecialization(nil))
    end)

    it("lists all classes and specializations for a class", function()
        GetNumClasses = function()
            return 2
        end
        GetClassInfo = function(index)
            if index == 1 then
                return "Warrior", "WARRIOR", 1
            elseif index == 2 then
                return "Mage", "MAGE", 8
            end
        end
        GetNumSpecializationsForClassID = function(classId)
            return classId == 8 and 2 or 0
        end
        GetSpecializationInfoForClassID = function(classId, specIndex)
            if classId == 8 and specIndex == 1 then
                return 62, "Arcane", "desc", 1, "DAMAGER"
            elseif classId == 8 and specIndex == 2 then
                return 63, "Fire", "desc", 2, "DAMAGER"
            end
        end
        local Player = Load()

        assert.same({
            { classId = 1, classFile = "WARRIOR", name = "Warrior" },
            { classId = 8, classFile = "MAGE", name = "Mage" },
        }, Player.ListAllClasses())
        assert.same({
            { id = 62, name = "Arcane", role = "DAMAGER" },
            { id = 63, name = "Fire", role = "DAMAGER" },
        }, Player.ListSpecializationsForClass("MAGE"))
        assert.same({}, Player.ListSpecializationsForClass("UNKNOWN"))
    end)
end)
