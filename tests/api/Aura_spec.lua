-- Production api/Aura.lua for the engine option helpers.
-- Feature specs load the same file through Loader and do not call these helpers.

local function Load()
    local ns = { Api = {} }
    assert(loadfile("api/Aura.lua"))("NewEraTools", ns)
    return ns.Api.Aura
end

describe("Aura production options", function()
    local saved = {}

    before_each(function()
        saved.Enum = Enum
        saved.C_AddOns = C_AddOns
        saved.C_StringUtil = C_StringUtil
        saved.C_UnitAuras = C_UnitAuras
        saved.AuraContainerSortMethod = AuraContainerSortMethod
        saved.AuraContainerSortDirection = AuraContainerSortDirection
    end)

    after_each(function()
        Enum = saved.Enum
        C_AddOns = saved.C_AddOns
        C_StringUtil = saved.C_StringUtil
        C_UnitAuras = saved.C_UnitAuras
        AuraContainerSortMethod = saved.AuraContainerSortMethod
        AuraContainerSortDirection = saved.AuraContainerSortDirection
    end)

    it("returns remaining-time duration bar options from Enum", function()
        Enum = {
            StatusBarTimerDirection = { RemainingTime = "remaining" },
        }
        local Aura = Load()
        local bare = Aura.GetDurationBarOptions()
        assert.equals("remaining", bare.direction)
        assert.is_nil(bare.interpolation)

        Enum.StatusBarInterpolation = { ExponentialEaseOut = "ease" }
        local eased = Aura.GetDurationBarOptions()
        assert.equals("remaining", eased.direction)
        assert.equals("ease", eased.interpolation)
    end)

    it("returns the expiration sort constants", function()
        AuraContainerSortMethod = { Expiration = "expiration" }
        AuraContainerSortDirection = { Normal = "normal" }
        local method, direction = Load().GetExpirationSort()
        assert.equals("expiration", method)
        assert.equals("normal", direction)
    end)

    it("returns expiration reverse sort when those constants exist", function()
        C_AddOns = {
            IsAddOnLoaded = function()
                return true
            end,
            LoadAddOn = function()
                return true
            end,
        }
        AuraContainerSortMethod = { Expiration = "expiration" }
        AuraContainerSortDirection = { Normal = "normal", Reverse = "reverse" }
        local Aura = Load()
        assert.is_true(Aura.HasExpirationReverseSort())
        local method, direction = Aura.GetExpirationReverseSort()
        assert.equals("expiration", method)
        assert.equals("reverse", direction)
    end)

    it("returns expiration-only reverse sort when those constants exist", function()
        C_AddOns = {
            IsAddOnLoaded = function()
                return true
            end,
            LoadAddOn = function()
                return true
            end,
        }
        AuraContainerSortMethod = { Expiration = "expiration", ExpirationOnly = "expirationOnly" }
        AuraContainerSortDirection = { Normal = "normal", Reverse = "reverse" }
        local Aura = Load()
        assert.is_true(Aura.HasExpirationOnlyReverseSort())
        local method, direction = Aura.GetExpirationOnlyReverseSort()
        assert.equals("expirationOnly", method)
        assert.equals("reverse", direction)
    end)

    it("returns false from EnsureLoaded when C_AddOns is unavailable", function()
        C_AddOns = nil
        assert.is_false(Load().EnsureLoaded())
    end)

    it("builds application bar options with maxApplications", function()
        local options = Load().GetApplicationBarOptions(12)
        assert.equals(12, options.maxApplications)
    end)

    it("clamps application count display so a single stack is 1, not 0", function()
        local breakpoints
        C_StringUtil = {
            CreateNumericRuleFormatter = function()
                return {
                    SetBreakpoints = function(_, points)
                        breakpoints = points
                    end,
                }
            end,
        }
        local options = Load().GetApplicationCountOptions()
        assert(options.formatter)
        assert.equals(0, breakpoints[1].threshold)
        assert.equals("%d", breakpoints[1].format)
        -- auraData.applications is 0 at one stack; min raises that to 1.
        assert.equals(1, breakpoints[1].min)
    end)

    it("formats callout application counts as x%d with min 1", function()
        local breakpoints
        C_StringUtil = {
            CreateNumericRuleFormatter = function()
                return {
                    SetBreakpoints = function(_, points)
                        breakpoints = points
                    end,
                }
            end,
        }
        local options = Load().GetCalloutApplicationCountOptions()
        assert(options.formatter)
        assert.equals("×%d", breakpoints[1].format)
        assert.equals(1, breakpoints[1].min)
    end)

    it("builds callout duration text options with tenths under 10s and whole seconds at 10s+", function()
        local breakpoints
        Enum = { NumericRuleFormatRounding = { Down = "down" } }
        C_StringUtil = {
            CreateNumericRuleFormatter = function()
                return {
                    SetBreakpoints = function(_, points)
                        breakpoints = points
                    end,
                }
            end,
        }
        local options = Load().GetCalloutDurationTextOptions()
        assert(options.textFormatter)
        assert.equals(2, #breakpoints)
        assert.equals(0, breakpoints[1].threshold)
        assert.equals("%.1f", breakpoints[1].format)
        assert.equals(10, breakpoints[2].threshold)
        assert.equals("%d", breakpoints[2].format)
    end)

    it("defensively wraps C_UnitAuras.AddAuraSound and RemoveAuraSound", function()
        C_UnitAuras = nil
        assert.is_nil(Load().AddAuraSound(123, 567397))

        local calledTrigger, calledInfo, removedId
        Enum = { UnitAuraSoundTrigger = { Added = 0 } }
        C_UnitAuras = {
            AddAuraSound = function(trigger, info)
                calledTrigger, calledInfo = trigger, info
                return 42
            end,
            RemoveAuraSound = function(id)
                removedId = id
            end,
        }
        local Aura = Load()
        local id = Aura.AddAuraSound(130, 567397, "player")
        assert.equals(42, id)
        assert.equals(0, calledTrigger)
        assert.equals("player", calledInfo.unitToken)
        assert.equals(130, calledInfo.spellID)
        assert.equals(567397, calledInfo.soundFileID)
        assert.equals("Master", calledInfo.outputChannel)
        assert.equals(0.5, calledInfo.throttleSeconds)

        Aura.RemoveAuraSound(id)
        assert.equals(42, removedId)

        Enum = { UnitAuraSoundTrigger = { Added = 0, Removed = 2 } }
        id = Aura.AddAuraSound(130, "gone.ogg", "player", Aura.SOUND_TRIGGER_REMOVED)
        assert.equals(2, calledTrigger)
        assert.equals("gone.ogg", calledInfo.soundFileName)
        assert.equals(42, id)
    end)
end)
