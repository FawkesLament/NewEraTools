-- Production api/Speech.lua. Feature specs keep tests/helpers/fakes/Speech.lua.

describe("Speech", function()
    local savedVoice, savedSettings, savedEnum, savedGetLocale, savedRaidTargets, savedIsSecret
    local savedCCVar, savedGetCVar, savedSetCVar

    before_each(function()
        savedVoice, savedSettings, savedEnum, savedGetLocale = C_VoiceChat, C_TTSSettings, Enum, GetLocale
        savedIsSecret = issecretvalue
        savedCCVar, savedGetCVar, savedSetCVar = C_CVar, GetCVar, SetCVar
        savedRaidTargets = {}
        for index = 1, 8 do
            local key = "RAID_TARGET_" .. index
            savedRaidTargets[key] = _G[key]
        end
    end)

    after_each(function()
        C_VoiceChat, C_TTSSettings, Enum, GetLocale = savedVoice, savedSettings, savedEnum, savedGetLocale
        issecretvalue = savedIsSecret
        C_CVar, GetCVar, SetCVar = savedCCVar, savedGetCVar, savedSetCVar
        for key, value in pairs(savedRaidTargets) do
            _G[key] = value
        end
    end)

    ---@param after fun(seconds: number, callback: fun())|nil
    ---@param gameEvents table|nil
    local function Load(after, gameEvents)
        local ns = {
            Api = {
                GameEvents = gameEvents,
                Timer = {
                    After = after or function(_, callback)
                        callback()
                    end,
                },
            },
        }
        assert(loadfile("api/Speech.lua"))("NewEraTools", ns)
        return ns.Api.Speech
    end

    ---@param voices { voiceID: number, name: string }[]|nil
    ---@param locale string
    local function CaptureSpeak(voices, locale)
        local calls = {}
        GetLocale = function()
            return locale
        end
        C_VoiceChat = {
            SpeakText = function(...)
                calls[#calls + 1] = { ... }
            end,
            GetTtsVoices = function()
                return voices
            end,
        }
        C_TTSSettings = {
            GetVoiceOptionID = function()
                return 7
            end,
            GetSpeechRate = function()
                return 2
            end,
            GetSpeechVolume = function()
                return 80
            end,
        }
        Enum = nil
        return calls
    end

    it("uses the selected voice on a non-Chinese client", function()
        local calls = CaptureSpeak({
            { voiceID = 7, name = "Microsoft Zira Desktop - English (United States)" },
            { voiceID = 3, name = "Microsoft Huihui Desktop - Chinese (Simplified, PRC)" },
        }, "enUS")
        Load().Say("准备打断")
        assert.same({ { 7, "准备打断", 2, 80 } }, calls)
    end)

    it("adds an optional rate offset and clamps to [-10, 10]", function()
        local calls = CaptureSpeak({
            { voiceID = 7, name = "Microsoft Zira Desktop - English (United States)" },
        }, "enUS")
        local Speech = Load()
        Speech.Say("先往左后往右", 3)
        C_TTSSettings.GetSpeechRate = function()
            return 8
        end
        Speech.Say("先往左后往右", 3)
        C_TTSSettings.GetSpeechRate = function()
            return -8
        end
        Speech.Say("先往左后往右", -5)
        assert.same({
            { 7, "先往左后往右", 5, 80 },
            { 7, "先往左后往右", 10, 80 },
            { 7, "先往左后往右", -10, 80 },
        }, calls)
    end)

    it("uses a Chinese voice when the Chinese client selected an English voice", function()
        local calls = CaptureSpeak({
            { voiceID = 7, name = "Microsoft Zira Desktop - English (United States)" },
            { voiceID = 3, name = "Microsoft Huihui Desktop - Chinese (Simplified, PRC)" },
        }, "zhCN")
        Load().Say("Soak now")
        assert.same({ { 3, "Soak now", 2, 80 } }, calls)
    end)

    it("keeps the selected voice when it already reads Chinese", function()
        local calls = CaptureSpeak({
            { voiceID = 7, name = "Microsoft Yaoyao Desktop - 中文(简体，中国)" },
            { voiceID = 3, name = "Microsoft Huihui Desktop - Chinese (Simplified, PRC)" },
        }, "zhTW")
        Load().Say("准备打断")
        assert.same({ { 7, "准备打断", 2, 80 } }, calls)
    end)

    it("uses Chinese voice id 0 when that is the installed Chinese voice", function()
        local calls = CaptureSpeak({
            { voiceID = 0, name = "Microsoft Huihui Desktop - Chinese (Simplified)" },
            { voiceID = 1, name = "Microsoft Zira Desktop - English (United States)" },
            { voiceID = 2, name = "Microsoft David Desktop - English (United States)" },
        }, "zhCN")
        C_TTSSettings.GetVoiceOptionID = function()
            return 1
        end
        Load().Say("准备打断")
        assert.same({ { 0, "准备打断", 2, 80 } }, calls)
    end)

    it("uses the selected voice when listing voices fails", function()
        local calls = CaptureSpeak(nil, "zhCN")
        C_VoiceChat.GetTtsVoices = function()
            error("voices unavailable")
        end
        Load().Say("准备打断")
        assert.same({ { 7, "准备打断", 2, 80 } }, calls)
    end)

    it("keeps the selected voice when no Chinese voice is installed", function()
        local calls = CaptureSpeak({
            { voiceID = 7, name = "Microsoft Zira Desktop - English (United States)" },
        }, "zhCN")
        Load().Say("准备打断")
        assert.same({ { 7, "准备打断", 2, 80 } }, calls)
    end)

    it("does nothing when the client has no text-to-speech API", function()
        GetLocale = function()
            return "zhCN"
        end
        C_VoiceChat = nil
        C_TTSSettings = nil
        Enum = nil
        Load().Say("准备打断")
    end)

    it("speaks raid target tags as the localized marker name", function()
        _G.RAID_TARGET_1 = "星形"
        _G.RAID_TARGET_3 = "菱形"
        local calls = CaptureSpeak({
            { voiceID = 0, name = "Microsoft Huihui Desktop - Chinese (Simplified)" },
        }, "zhCN")
        Load().Say("去 {rt1} 放球")
        Load().Say("去 |TInterface\\TargetingFrame\\UI-RaidTargetingIcon_3:0|t 放球")
        assert.same({
            { 0, "去 星形 放球", 2, 80 },
            { 0, "去 菱形 放球", 2, 80 },
        }, calls)
    end)

    it("does not speak leftover texture markup", function()
        _G.RAID_TARGET_1 = "Star"
        local calls = CaptureSpeak({
            { voiceID = 7, name = "Microsoft Zira Desktop - English (United States)" },
        }, "enUS")
        Load().Say("|TInterface\\AddOns\\NewEraTools\\media\\icons\\clockwise:48:48|t Go clockwise to {rt1}")
        assert.same({ { 7, "Go clockwise to Star", 2, 80 } }, calls)
    end)

    it("does not speak a secret value", function()
        local secret = {}
        issecretvalue = function(value)
            return value == secret
        end
        local calls = CaptureSpeak({
            { voiceID = 7, name = "Microsoft Zira Desktop - English (United States)" },
        }, "enUS")
        Load().Say(secret)
        assert.same({}, calls)
        assert.is_false(Load().IsPlainText(secret))
    end)

    it("ignores an empty phrase", function()
        local calls = 0
        C_VoiceChat = {
            SpeakText = function()
                calls = calls + 1
            end,
        }
        Load().Say("")
        assert.equals(0, calls)
    end)

    it("stops playback through the client API", function()
        local stops = 0
        C_VoiceChat = {
            StopSpeakingText = function()
                stops = stops + 1
            end,
        }
        Load().Stop()
        assert.equals(1, stops)
    end)

    it("does nothing when StopSpeakingText is missing", function()
        C_VoiceChat = {}
        Load().Stop()
        C_VoiceChat = nil
        Load().Stop()
    end)

    it("does not speak a replaced phrase after Stop", function()
        local pending = {}
        local calls = CaptureSpeak({
            { voiceID = 7, name = "Microsoft Zira Desktop - English (United States)" },
        }, "enUS")
        local Speech = Load(function(_, callback)
            pending[#pending + 1] = callback
        end)
        Speech.Say("准备躲波")
        Speech.Stop()
        Speech.Say("先往左后往右")
        for index = 1, #pending do
            pending[index]()
        end
        assert.same({ { 7, "先往左后往右", 2, 80 } }, calls)
    end)

    describe("dialog sound CVar", function()
        it("reads Sound_EnableDialog through C_CVar and falls back to GetCVar", function()
            local value = "0"
            local queried
            C_CVar = {
                GetCVar = function(name)
                    queried = name
                    return value
                end,
            }
            GetCVar = nil
            local Speech = Load()
            assert.is_false(Speech.IsDialogSoundEnabled())
            assert.equals("Sound_EnableDialog", queried)

            value = "1"
            assert.is_true(Speech.IsDialogSoundEnabled())

            C_CVar = nil
            GetCVar = function(name)
                queried = name
                return "0"
            end
            assert.is_false(Speech.IsDialogSoundEnabled())
            assert.equals("Sound_EnableDialog", queried)
        end)

        it("treats dialog sound as enabled when no CVar API is available", function()
            C_CVar = nil
            GetCVar = nil
            assert.is_true(Load().IsDialogSoundEnabled())
        end)

        it("enables Sound_EnableDialog by setting it to '1'", function()
            local calls = {}
            C_CVar = {
                SetCVar = function(name, value)
                    calls[#calls + 1] = { name, value }
                end,
            }
            SetCVar = nil
            Load().EnableDialogSound()
            assert.same({ { "Sound_EnableDialog", "1" } }, calls)

            C_CVar = nil
            SetCVar = function(name, value)
                calls[#calls + 1] = { name, value }
            end
            Load().EnableDialogSound()
            assert.same({
                { "Sound_EnableDialog", "1" },
                { "Sound_EnableDialog", "1" },
            }, calls)
        end)

        it("does nothing when no SetCVar API is available", function()
            C_CVar = nil
            SetCVar = nil
            Load().EnableDialogSound()
        end)
    end)

    describe("OnPlaybackFinished", function()
        local function FakeGameEvents()
            local handlers = {}
            return {
                Listen = function(event, callback)
                    handlers[event] = handlers[event] or {}
                    handlers[event][#handlers[event] + 1] = callback
                    return function() end
                end,
                Fire = function(event)
                    local list = handlers[event]
                    if not list then
                        return
                    end
                    for index = 1, #list do
                        list[index]()
                    end
                end,
            }
        end

        it("notifies on finished or failed events after Say and ignores stale events after Stop", function()
            CaptureSpeak({ { voiceID = 7, name = "Microsoft Zira Desktop - English (United States)" } }, "enUS")
            C_VoiceChat.StopSpeakingText = function() end
            local events = FakeGameEvents()
            local Speech = Load(nil, events)
            local finished = 0
            local unsub = Speech.OnPlaybackFinished(function()
                finished = finished + 1
            end)

            -- Unrelated playback event before any Say is ignored.
            events.Fire("VOICE_CHAT_TTS_PLAYBACK_FINISHED")
            assert.equals(0, finished)

            Speech.Say("First")
            events.Fire("VOICE_CHAT_TTS_PLAYBACK_FINISHED")
            assert.equals(1, finished)

            -- Duplicate finish without a new Say is ignored.
            events.Fire("VOICE_CHAT_TTS_PLAYBACK_FINISHED")
            assert.equals(1, finished)

            -- Failed playback also advances listeners.
            Speech.Say("Second")
            events.Fire("VOICE_CHAT_TTS_PLAYBACK_FAILED")
            assert.equals(2, finished)

            -- Stop suppresses a stale finish event from the stopped utterance.
            Speech.Say("Third")
            Speech.Stop()
            events.Fire("VOICE_CHAT_TTS_PLAYBACK_FINISHED")
            assert.equals(2, finished)

            unsub()
            Speech.Say("Fourth")
            events.Fire("VOICE_CHAT_TTS_PLAYBACK_FINISHED")
            assert.equals(2, finished)
        end)
    end)
end)
