local Loader = require("helpers.loader")

describe("AuraSoundBinding", function()
    local ns, AuraSoundBinding, GameEvents
    local savedGlobals
    local addedSounds
    local removedSounds
    local nextSoundID
    local soundRestricted

    before_each(function()
        addedSounds = {}
        removedSounds = {}
        nextSoundID = 0
        soundRestricted = false
        savedGlobals = {
            C_UnitAuras = _G.C_UnitAuras,
            C_RestrictedActions = _G.C_RestrictedActions,
        }
        _G.C_UnitAuras = {
            AddAuraSound = function(trigger, soundInfo)
                nextSoundID = nextSoundID + 1
                addedSounds[#addedSounds + 1] = {
                    id = nextSoundID,
                    trigger = trigger,
                    soundInfo = soundInfo,
                }
                return nextSoundID
            end,
            RemoveAuraSound = function(id)
                removedSounds[#removedSounds + 1] = id
            end,
        }
        _G.C_RestrictedActions = {
            IsAddOnRestrictionActive = function()
                return soundRestricted == true
            end,
        }

        ns = Loader.Load()
        AuraSoundBinding = ns.AuraSoundBinding
        GameEvents = ns.Api.GameEvents
    end)

    after_each(function()
        if savedGlobals then
            _G.C_UnitAuras = savedGlobals.C_UnitAuras
            _G.C_RestrictedActions = savedGlobals.C_RestrictedActions
            savedGlobals = nil
        end
    end)

    it("adds, deduplicates, replaces, and removes the aura sound on Sync", function()
        local desired = "sound_a.ogg"
        local binding = AuraSoundBinding.New({
            spellID = 123456,
            getSound = function()
                return desired
            end,
        })

        binding:Sync()
        assert.equals(1, #addedSounds)
        assert.equals(123456, addedSounds[1].soundInfo.spellID)
        assert.equals("player", addedSounds[1].soundInfo.unitToken)
        assert.equals("sound_a.ogg", addedSounds[1].soundInfo.soundFileName)

        -- Repeated Sync with the same sound is a no-op.
        binding:Sync()
        assert.equals(1, #addedSounds)
        assert.equals(0, #removedSounds)

        -- Switching to a different sound removes the old one and adds the new one.
        desired = "sound_b.ogg"
        binding:Sync()
        assert.same({ 1 }, removedSounds)
        assert.equals(2, #addedSounds)
        assert.equals("sound_b.ogg", addedSounds[2].soundInfo.soundFileName)

        -- Returning nil removes the registered sound.
        desired = nil
        binding:Sync()
        assert.same({ 1, 2 }, removedSounds)
    end)

    it("defers add and remove while restricted and completes once restrictions lift", function()
        local desired = "sound_a.ogg"
        local binding = AuraSoundBinding.New({
            spellID = 123456,
            getSound = function()
                return desired
            end,
        })

        soundRestricted = true
        binding:Sync()
        assert.equals(0, #addedSounds)

        -- Still restricted when event fires: stays deferred.
        GameEvents.Fire("ADDON_RESTRICTION_STATE_CHANGED")
        assert.equals(0, #addedSounds)

        -- Restrictions lift: registers once and unsubscribes.
        soundRestricted = false
        GameEvents.Fire("ADDON_RESTRICTION_STATE_CHANGED")
        assert.equals(1, #addedSounds)

        soundRestricted = true
        desired = nil
        binding:Sync()
        assert.equals(0, #removedSounds)

        soundRestricted = false
        GameEvents.Fire("ADDON_RESTRICTION_STATE_CHANGED")
        assert.same({ 1 }, removedSounds)
    end)

    it("removes the sound on Dispose and defers removal if restricted", function()
        local binding = AuraSoundBinding.New({
            spellID = 123456,
            getSound = function()
                return "sound_a.ogg"
            end,
        })

        binding:Sync()
        assert.equals(1, #addedSounds)

        soundRestricted = true
        binding:Dispose()
        assert.equals(0, #removedSounds)

        soundRestricted = false
        GameEvents.Fire("ADDON_RESTRICTION_STATE_CHANGED")
        assert.same({ 1 }, removedSounds)

        -- Further Sync calls after Dispose do not re-register.
        binding:Sync()
        assert.equals(1, #addedSounds)
    end)
end)
