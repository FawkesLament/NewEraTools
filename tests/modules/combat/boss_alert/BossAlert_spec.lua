local Loader = require("helpers.loader")

local EPSILON = 1e-9

local function AssertNear(expected, actual)
    if math.abs(expected - actual) >= EPSILON then
        error(string.format("expected %.12f, got %.12f", expected, actual), 2)
    end
end

describe("BossAlert", function()
    local ns, BossAlert

    before_each(function()
        ns = Loader.Load()
        ns.Modules.Start(ns.Database.Load(nil))
        BossAlert = ns.Modules.Get("BossAlert")
    end)

    it("is registered with callout settings that match the existing look", function()
        assert.is_false(BossAlert == nil)
        assert.equals("table", type(BossAlert.db.callout))
        AssertNear(1, BossAlert:GetCalloutScale())
        assert.equals(ns.SharedMedia.FONT_DEFAULT, BossAlert:GetCalloutAlertFont())
        assert.equals(50, BossAlert:GetCalloutCountdownFontSize())
        local color = BossAlert:GetCalloutAlertFontColor()
        local expected = ns.Assets.FontStyles[ns.Assets.Fonts.CALLOUT].color
        assert.equals(expected.r, color.r)
        assert.equals(expected.g, color.g)
        assert.equals(expected.b, color.b)
    end)

    describe("callout scale", function()
        it("is saved and snapped to the step", function()
            BossAlert:SetCalloutScale(1.22)
            AssertNear(1.2, BossAlert:GetCalloutScale())
            AssertNear(1.2, BossAlert.db.callout.scale)
        end)

        it("clamps to the allowed range", function()
            BossAlert:SetCalloutScale(0.1)
            AssertNear(BossAlert.CALLOUT_SCALE_MIN, BossAlert:GetCalloutScale())
            BossAlert:SetCalloutScale(3)
            AssertNear(BossAlert.CALLOUT_SCALE_MAX, BossAlert:GetCalloutScale())
        end)

        it("rejects non-numbers", function()
            assert.is_false(pcall(BossAlert.SetCalloutScale, BossAlert, "big"))
            AssertNear(1, BossAlert:GetCalloutScale())
        end)
    end)

    describe("callout font", function()
        it("stores a typeface id", function()
            BossAlert:SetCalloutAlertFont("Custom Font")
            assert.equals("Custom Font", BossAlert:GetCalloutAlertFont())
        end)

        it("falls back to the built-in default when unset", function()
            BossAlert.db.callout.alertFont = ""
            assert.equals(ns.SharedMedia.FONT_DEFAULT, BossAlert:GetCalloutAlertFont())
            BossAlert.db.callout.alertFont = nil
            assert.equals(ns.SharedMedia.FONT_DEFAULT, BossAlert:GetCalloutAlertFont())
        end)

        it("rejects an empty typeface", function()
            assert.is_false(pcall(BossAlert.SetCalloutAlertFont, BossAlert, ""))
            assert.equals(ns.SharedMedia.FONT_DEFAULT, BossAlert:GetCalloutAlertFont())
        end)

        it("uses the existing CALLOUT face when the typeface is unset", function()
            assert.equals(ns.Assets.FontStyles[ns.Assets.Fonts.CALLOUT].path, BossAlert:GetCalloutAlertFontPath())
        end)
    end)

    describe("callout font size", function()
        it("is saved and snapped to the step", function()
            BossAlert:SetCalloutCountdownFontSize(40.4)
            assert.equals(40, BossAlert:GetCalloutCountdownFontSize())
        end)

        it("clamps to the allowed range", function()
            BossAlert:SetCalloutCountdownFontSize(2)
            assert.equals(BossAlert.CALLOUT_COUNTDOWN_FONT_SIZE_MIN, BossAlert:GetCalloutCountdownFontSize())
            BossAlert:SetCalloutCountdownFontSize(200)
            assert.equals(BossAlert.CALLOUT_COUNTDOWN_FONT_SIZE_MAX, BossAlert:GetCalloutCountdownFontSize())
        end)

        it("rejects non-numbers", function()
            local defaultSize = 50
            assert.is_false(pcall(BossAlert.SetCalloutCountdownFontSize, BossAlert, "big"))
            assert.equals(defaultSize, BossAlert:GetCalloutCountdownFontSize())
        end)
    end)

    describe("callout font color", function()
        it("stores a normalized RGB color", function()
            BossAlert:SetCalloutAlertFontColor({ r = 0.2, g = 0.4, b = 0.8 })
            local color = BossAlert:GetCalloutAlertFontColor()
            assert.equals(0.2, color.r)
            assert.equals(0.4, color.g)
            assert.equals(0.8, color.b)
        end)

        it("clamps out-of-range channels", function()
            BossAlert:SetCalloutAlertFontColor({ r = 2, g = -1, b = 0.5 })
            local color = BossAlert:GetCalloutAlertFontColor()
            assert.equals(1, color.r)
            assert.equals(0, color.g)
            assert.equals(0.5, color.b)
        end)

        it("rejects an incomplete color", function()
            assert.is_false(pcall(BossAlert.SetCalloutAlertFontColor, BossAlert, nil))
            assert.is_false(pcall(BossAlert.SetCalloutAlertFontColor, BossAlert, { r = 1, g = 1 }))
        end)
    end)

    describe("callout appearance", function()
        it("notifies the UI hook only when a setting changes", function()
            local seen = 0
            function BossAlert:OnCalloutAppearanceChanged()
                seen = seen + 1
            end
            BossAlert:SetCalloutScale(1.1)
            BossAlert:SetCalloutScale(1.1)
            BossAlert:SetCalloutCountdownFontSize(40)
            BossAlert:SetCalloutCountdownFontSize(40)
            BossAlert:SetCalloutAlertFont("Custom Font")
            BossAlert:SetCalloutAlertFont("Custom Font")
            BossAlert:SetCalloutAlertFontColor({ r = 1, g = 0, b = 0 })
            BossAlert:SetCalloutAlertFontColor({ r = 1, g = 0, b = 0 })
            assert.equals(4, seen)
        end)

        it("resolves the look CalloutMessage should apply", function()
            BossAlert:SetCalloutScale(1.1)
            BossAlert:SetCalloutCountdownFontSize(40)
            BossAlert:SetCalloutAlertFontColor({ r = 0, g = 1, b = 0 })
            local appearance = BossAlert:GetCalloutAppearance()
            AssertNear(1.1, appearance.scale)
            assert.equals(ns.Assets.FontStyles[ns.Assets.Fonts.CALLOUT].path, appearance.fontPath)
            assert.equals(40, appearance.fontSize)
            assert.equals(0, appearance.fontColor.r)
            assert.equals(1, appearance.fontColor.g)
            assert.equals(0, appearance.fontColor.b)
        end)
    end)

    describe("callout reset", function()
        it("restores the existing callout look and notifies once", function()
            local seen = 0
            function BossAlert:OnCalloutAppearanceChanged()
                seen = seen + 1
            end
            BossAlert:SetCalloutScale(1.2)
            BossAlert:SetCalloutAlertFont("Custom Font")
            BossAlert:SetCalloutCountdownFontSize(40)
            BossAlert:SetCalloutAlertFontColor({ r = 0, g = 1, b = 0 })
            seen = 0
            BossAlert:ResetCalloutAppearance()
            assert.equals(1, seen)
            AssertNear(1, BossAlert:GetCalloutScale())
            assert.equals(ns.SharedMedia.FONT_DEFAULT, BossAlert:GetCalloutAlertFont())
            assert.equals(50, BossAlert:GetCalloutCountdownFontSize())
            local color = BossAlert:GetCalloutAlertFontColor()
            local expected = ns.Assets.FontStyles[ns.Assets.Fonts.CALLOUT].color
            assert.equals(expected.r, color.r)
            assert.equals(expected.g, color.g)
            assert.equals(expected.b, color.b)
        end)
    end)

    describe("callout TTS", function()
        local Speech, CalloutManager, Timer, savedIsSecret

        before_each(function()
            savedIsSecret = issecretvalue
            Speech = ns.Api.Speech
            CalloutManager = ns.CalloutManager
            Timer = ns.Api.Timer
            BossAlert:ListenForCalloutTts()
        end)

        after_each(function()
            issecretvalue = savedIsSecret
        end)

        it("is off by default", function()
            assert.is_false(BossAlert:IsCalloutTtsEnabled())
        end)

        it("toggles and persists on the callout settings", function()
            BossAlert:SetCalloutTtsEnabled(true)
            assert.is_true(BossAlert:IsCalloutTtsEnabled())
            assert.is_true(BossAlert.db.callout.tts)
            BossAlert:SetCalloutTtsEnabled(true)
            BossAlert:SetCalloutTtsEnabled(false)
            assert.is_false(BossAlert:IsCalloutTtsEnabled())
        end)

        it("does not speak when TTS is off", function()
            CalloutManager.Show({ source = "test", text = "Soak", duration = 5 })
            assert.same({}, Speech.spoken)
            assert.equals(0, Speech.stops)
        end)

        it("speaks the displayed message when a new callout is shown", function()
            BossAlert:SetCalloutTtsEnabled(true)
            CalloutManager.Show({ source = "test", text = "Soak", duration = 5 })
            assert.equals(1, Speech.stops)
            assert.same({ "Soak" }, Speech.spoken)
        end)

        it("forwards an optional speechRateOffset to Speech.Say", function()
            BossAlert:SetCalloutTtsEnabled(true)
            CalloutManager.Show({ source = "test", text = "Waves", duration = 5, speechRateOffset = 3 })
            assert.same({ { text = "Waves", rateOffset = 3 } }, Speech.calls)
        end)

        it("applies wrap and omits the countdown", function()
            BossAlert:SetCalloutTtsEnabled(true)
            CalloutManager.Show({
                source = "test",
                text = "X",
                wrap = "Go %s drop",
                duration = 15,
                appendTimer = true,
            })
            assert.same({ "Go X drop" }, Speech.spoken)
        end)

        it("speaks again when a newer message replaces the current one", function()
            BossAlert:SetCalloutTtsEnabled(true)
            CalloutManager.Show({ source = "test", text = "First", duration = 5 })
            CalloutManager.Show({ source = "test", text = "Second", duration = 5 })
            assert.equals(2, Speech.stops)
            assert.same({ "First", "Second" }, Speech.spoken)
        end)

        it("stops current speech when a sooner keyed callout takes over and when the earlier one returns", function()
            BossAlert:SetCalloutTtsEnabled(true)
            CalloutManager.Show({ source = "a", key = "a", text = "First", duration = 8 })
            CalloutManager.Show({ source = "b", key = "b", text = "Soon", duration = 2 })
            assert.equals(2, Speech.stops)
            assert.same({ "First", "Soon" }, Speech.spoken)
            Timer.Advance(2)
            assert.equals(3, Speech.stops)
            assert.same({ "First", "Soon", "First" }, Speech.spoken)
        end)

        it("does not re-speak when a later-expiring callout stacks under the primary", function()
            BossAlert:SetCalloutTtsEnabled(true)
            CalloutManager.Show({ source = "a", key = "a", text = "First", duration = 5 })
            CalloutManager.Show({ source = "b", key = "b", text = "Later", duration = 12 })
            assert.equals(1, Speech.stops)
            assert.same({ "First" }, Speech.spoken)
            Timer.Advance(5)
            assert.equals(2, Speech.stops)
            assert.same({ "First", "Later" }, Speech.spoken)
        end)

        it("speaks the later keyed callout when both expire together", function()
            BossAlert:SetCalloutTtsEnabled(true)
            CalloutManager.Show({ source = "a", key = "a", text = "First", duration = 5 })
            CalloutManager.Show({ source = "b", key = "b", text = "Second", duration = 5 })
            assert.equals(2, Speech.stops)
            assert.same({ "First", "Second" }, Speech.spoken)
        end)

        it("does not speak a secret callout", function()
            local secret = {}
            issecretvalue = function(value)
                return value == secret
            end
            BossAlert:SetCalloutTtsEnabled(true)
            CalloutManager.Show({ source = "test", text = secret, duration = 5, wrap = "Go %s drop" })
            assert.equals(1, Speech.stops)
            assert.same({}, Speech.spoken)
        end)

        it("does not speak when a message hides", function()
            BossAlert:SetCalloutTtsEnabled(true)
            CalloutManager.Show({ source = "test", text = "Soak", duration = 3 })
            Timer.Advance(3)
            assert.equals(2, Speech.stops)
            assert.same({ "Soak" }, Speech.spoken)
        end)

        it("keeps TTS on when appearance is reset", function()
            BossAlert:SetCalloutTtsEnabled(true)
            BossAlert:ResetCalloutAppearance()
            assert.is_true(BossAlert:IsCalloutTtsEnabled())
        end)
    end)

    it("sanitizes saved callout values on init", function()
        ns = Loader.Load()
        ns.Modules.Start(ns.Database.Load({
            modules = {
                BossAlert = {
                    callout = {
                        scale = 9,
                        alertFont = "",
                        countdownFontSize = 2,
                        alertFontColor = { r = 5, g = -2, b = 0.3 },
                        tts = "yes",
                    },
                },
            },
        }))
        BossAlert = ns.Modules.Get("BossAlert")
        AssertNear(BossAlert.CALLOUT_SCALE_MAX, BossAlert:GetCalloutScale())
        assert.equals(ns.SharedMedia.FONT_DEFAULT, BossAlert:GetCalloutAlertFont())
        assert.equals(BossAlert.CALLOUT_COUNTDOWN_FONT_SIZE_MIN, BossAlert:GetCalloutCountdownFontSize())
        local color = BossAlert:GetCalloutAlertFontColor()
        assert.equals(1, color.r)
        assert.equals(0, color.g)
        assert.equals(0.3, color.b)
        assert.is_false(BossAlert:IsCalloutTtsEnabled())
    end)

    describe("global debuff monitor appearance", function()
        it("exposes defaults and resolves the shared appearance table", function()
            assert.equals(BossAlert.DEBUFF_MONITOR_ROW_HEIGHT_DEFAULT, BossAlert:GetDebuffMonitorRowHeight())
            assert.equals(BossAlert.DEBUFF_MONITOR_ROW_GAP_DEFAULT, BossAlert:GetDebuffMonitorRowGap())
            assert.equals(BossAlert.DEBUFF_MONITOR_COLUMN_GAP_DEFAULT, BossAlert:GetDebuffMonitorColumnGap())
            assert.equals(
                BossAlert.DEBUFF_MONITOR_NAME_COLUMN_WIDTH_DEFAULT,
                BossAlert:GetDebuffMonitorNameColumnWidth()
            )
            assert.equals(BossAlert.DEBUFF_MONITOR_NAME_FONT_SIZE_DEFAULT, BossAlert:GetDebuffMonitorNameFontSize())
            assert.equals(BossAlert.DEBUFF_MONITOR_VALUE_FONT_SIZE_DEFAULT, BossAlert:GetDebuffMonitorValueFontSize())
            assert.equals(BossAlert.DEBUFF_MONITOR_BAR_TEXTURE_DEFAULT, BossAlert:GetDebuffMonitorBarTexture())
            assert.equals(ns.Assets.Textures.WHITE, BossAlert:GetDebuffMonitorBarTexturePath())
            AssertNear(
                BossAlert.DEBUFF_MONITOR_BACKGROUND_OPACITY_DEFAULT,
                BossAlert:GetDebuffMonitorBackgroundOpacity()
            )
            AssertNear(BossAlert.DEBUFF_MONITOR_BAR_OPACITY_DEFAULT, BossAlert:GetDebuffMonitorBarOpacity())

            local appearance = BossAlert:GetDebuffMonitorAppearance()
            assert.equals(BossAlert:GetDebuffMonitorRowHeight(), appearance.rowHeight)
            assert.equals(BossAlert:GetDebuffMonitorBarTexturePath(), appearance.barTexture)
            assert.is_nil(appearance.barColor)
            assert.is_nil(appearance.valueColor)
        end)

        it("persists changes, clamps ranges, rejects bad inputs, and notifies only on change", function()
            local seen = 0
            function BossAlert:OnDebuffMonitorAppearanceChanged()
                seen = seen + 1
            end

            BossAlert:SetDebuffMonitorRowHeight(24)
            BossAlert:SetDebuffMonitorRowHeight(24)
            BossAlert:SetDebuffMonitorRowGap(4)
            BossAlert:SetDebuffMonitorColumnGap(12)
            BossAlert:SetDebuffMonitorNameColumnWidth(110)
            BossAlert:SetDebuffMonitorNameFontSize(13)
            BossAlert:SetDebuffMonitorValueFontSize(19)
            BossAlert:SetDebuffMonitorBarTexture("raid")
            BossAlert:SetDebuffMonitorBackgroundOpacity(0.5)
            BossAlert:SetDebuffMonitorBarOpacity(0.75)
            assert.equals(9, seen)

            assert.is_false(pcall(BossAlert.SetDebuffMonitorRowHeight, BossAlert, "tall"))
            assert.is_false(pcall(BossAlert.SetDebuffMonitorBarTexture, BossAlert, "missing"))

            assert.equals(24, BossAlert:GetDebuffMonitorRowHeight())
            assert.equals(4, BossAlert:GetDebuffMonitorRowGap())
            assert.equals(12, BossAlert:GetDebuffMonitorColumnGap())
            assert.equals(110, BossAlert:GetDebuffMonitorNameColumnWidth())
            assert.equals(13, BossAlert:GetDebuffMonitorNameFontSize())
            assert.equals(19, BossAlert:GetDebuffMonitorValueFontSize())
            assert.equals("raid", BossAlert:GetDebuffMonitorBarTexture())
            assert.equals(ns.Assets.Textures.RAID_BAR, BossAlert:GetDebuffMonitorBarTexturePath())
            AssertNear(0.5, BossAlert:GetDebuffMonitorBackgroundOpacity())
            AssertNear(0.75, BossAlert:GetDebuffMonitorBarOpacity())

            seen = 0
            BossAlert:ResetDebuffMonitorAppearance()
            assert.equals(1, seen)
            assert.equals(BossAlert.DEBUFF_MONITOR_ROW_HEIGHT_DEFAULT, BossAlert:GetDebuffMonitorRowHeight())
            assert.equals(BossAlert.DEBUFF_MONITOR_BAR_TEXTURE_DEFAULT, BossAlert:GetDebuffMonitorBarTexture())
            AssertNear(BossAlert.DEBUFF_MONITOR_BAR_OPACITY_DEFAULT, BossAlert:GetDebuffMonitorBarOpacity())
        end)

        it("sanitizes invalid saved debuff monitor values on init", function()
            local fresh = Loader.Load()
            fresh.Modules.Start(fresh.Database.Load({
                modules = {
                    BossAlert = {
                        debuffMonitor = {
                            rowHeight = 1,
                            rowGap = 99,
                            columnGap = -5,
                            nameColumnWidth = 1,
                            nameFontSize = 0,
                            valueFontSize = 100,
                            barTexture = "missing",
                            backgroundOpacity = 2,
                            barOpacity = -1,
                        },
                    },
                },
            }))
            local loaded = fresh.Modules.Get("BossAlert")
            assert.equals(loaded.DEBUFF_MONITOR_ROW_HEIGHT_MIN, loaded:GetDebuffMonitorRowHeight())
            assert.equals(loaded.DEBUFF_MONITOR_ROW_GAP_MAX, loaded:GetDebuffMonitorRowGap())
            assert.equals(loaded.DEBUFF_MONITOR_COLUMN_GAP_MIN, loaded:GetDebuffMonitorColumnGap())
            assert.equals(loaded.DEBUFF_MONITOR_NAME_COLUMN_WIDTH_MIN, loaded:GetDebuffMonitorNameColumnWidth())
            assert.equals(loaded.DEBUFF_MONITOR_NAME_FONT_SIZE_MIN, loaded:GetDebuffMonitorNameFontSize())
            assert.equals(loaded.DEBUFF_MONITOR_VALUE_FONT_SIZE_MAX, loaded:GetDebuffMonitorValueFontSize())
            assert.equals(loaded.DEBUFF_MONITOR_BAR_TEXTURE_DEFAULT, loaded:GetDebuffMonitorBarTexture())
            AssertNear(loaded.DEBUFF_MONITOR_BACKGROUND_OPACITY_MAX, loaded:GetDebuffMonitorBackgroundOpacity())
            AssertNear(loaded.DEBUFF_MONITOR_BAR_OPACITY_MIN, loaded:GetDebuffMonitorBarOpacity())
        end)

        it("toggles debuff monitor preview as session-only state and notifies on change", function()
            local seen = {}
            function BossAlert:OnDebuffMonitorPreviewChanged()
                seen[#seen + 1] = BossAlert:IsDebuffMonitorPreviewing()
            end
            assert.is_false(BossAlert:IsDebuffMonitorPreviewing())
            BossAlert:SetDebuffMonitorPreviewing(true)
            BossAlert:SetDebuffMonitorPreviewing(true)
            BossAlert:SetDebuffMonitorPreviewing(false)
            BossAlert:SetDebuffMonitorPreviewing(false)
            assert.same({ true, false }, seen)
        end)
    end)
end)
