describe("Api.Sound", function()
    local savedPlaySoundFile

    local function Load()
        local ns = { Api = {} }
        assert(loadfile("api/Sound.lua"))("NewEraTools", ns)
        return ns.Api.Sound
    end

    before_each(function()
        savedPlaySoundFile = PlaySoundFile
        PlaySoundFile = nil
    end)

    after_each(function()
        PlaySoundFile = savedPlaySoundFile
    end)

    it("plays a file on the Master channel by default and forwards return values", function()
        local calls = {}
        PlaySoundFile = function(path, channel)
            calls[#calls + 1] = { path = path, channel = channel }
            return true, 42
        end

        local Sound = Load()
        local willPlay, handle = Sound.PlayFile("Interface\\AddOns\\NewEraTools\\media\\audio\\zhCN_three.mp3")
        assert.is_true(willPlay)
        assert.equals(42, handle)
        assert.same({
            { path = "Interface\\AddOns\\NewEraTools\\media\\audio\\zhCN_three.mp3", channel = "Master" },
        }, calls)
    end)

    it("forwards an explicit channel override", function()
        local calls = {}
        PlaySoundFile = function(path, channel)
            calls[#calls + 1] = { path = path, channel = channel }
            return true, 7
        end

        local Sound = Load()
        Sound.PlayFile("sound.mp3", "Dialog")
        assert.same({ { path = "sound.mp3", channel = "Dialog" } }, calls)
    end)

    it("no-ops when path is empty/non-string or PlaySoundFile is unavailable", function()
        local Sound = Load()
        local willPlay, handle = Sound.PlayFile("sound.mp3")
        assert.is_nil(willPlay)
        assert.is_nil(handle)

        local called = false
        PlaySoundFile = function()
            called = true
            return true, 1
        end
        Sound.PlayFile("")
        Sound.PlayFile(nil)
        assert.is_false(called)
    end)
end)
