local Loader = require("helpers.loader")

describe("CalloutManager", function()
    local ns, CalloutManager, Timer

    before_each(function()
        ns = Loader.Load()
        ns.Modules.Start(ns.Database.Load(nil))
        CalloutManager = ns.CalloutManager
        Timer = ns.Api.Timer
    end)

    local function Show(overrides)
        local options = {
            source = "alpha",
            text = "First",
            duration = 5,
        }
        for key, value in pairs(overrides or {}) do
            options[key] = value
        end
        return CalloutManager.Show(options)
    end

    it("hides a message when its duration elapses", function()
        Show({ duration = 3 })
        assert.equals("First", CalloutManager.GetDisplayed())
        assert.equals(Timer.GetTime() + 3, CalloutManager.GetExpiresAt())
        Timer.Advance(2.99)
        assert.equals("First", CalloutManager.GetDisplayed())
        Timer.Advance(0.01)
        assert.is_nil(CalloutManager.GetDisplayed())
        assert.is_nil(CalloutManager.GetExpiresAt())
    end)

    it("replaces an older message with a newer one", function()
        Show({ text = "First", duration = 5 })
        Show({ text = "Second", duration = 5 })
        assert.equals("Second", CalloutManager.GetDisplayed())
        assert.equals("alpha", CalloutManager.GetCurrent().source)
    end)

    it("ignores an old expire timer after a newer message replaced it", function()
        Show({ text = "First", duration = 5 })
        Timer.Advance(3)
        Show({ text = "Second", duration = 5 })
        Timer.Advance(2)
        assert.equals("Second", CalloutManager.GetDisplayed())
        Timer.Advance(3)
        assert.is_nil(CalloutManager.GetDisplayed())
    end)

    it("ignores dismissing an older handle after replacement", function()
        local first = Show({ text = "First", duration = 8 })
        local second = Show({ text = "Second", duration = 8 })
        first:Dismiss()
        assert.equals("Second", CalloutManager.GetDisplayed())
        second:Dismiss()
        assert.is_nil(CalloutManager.GetDisplayed())
    end)

    it("dismisses the current message early", function()
        local handle = Show({ duration = 10 })
        handle:Dismiss()
        assert.is_nil(CalloutManager.GetDisplayed())
        Timer.Advance(10)
        assert.is_nil(CalloutManager.GetDisplayed())
    end)

    it("gives consecutive messages distinct handles even when the text matches", function()
        local first = Show({ text = "Same", duration = 5 })
        local second = Show({ text = "Same", duration = 5 })
        assert.is_true(first ~= second)
        first:Dismiss()
        assert.equals("Same", CalloutManager.GetDisplayed())
        second:Dismiss()
        assert.is_nil(CalloutManager.GetDisplayed())
    end)

    it("clears only the current source and leaves another source's message", function()
        Show({ source = "alpha", text = "A", duration = 5 })
        Show({ source = "beta", text = "B", duration = 5 })
        CalloutManager.ClearSource("alpha")
        assert.equals("B", CalloutManager.GetDisplayed())
        CalloutManager.ClearSource("beta")
        assert.is_nil(CalloutManager.GetDisplayed())
    end)

    it("does not show an already-expired message and drops whatever was visible", function()
        Show({ text = "First", duration = 5 })
        Show({ text = "Late", expiresAt = Timer.GetTime() })
        assert.is_nil(CalloutManager.GetDisplayed())
    end)

    it("notifies listeners on show, replace, dismiss, and expire", function()
        local changes = 0
        local stop = CalloutManager.OnChanged(function()
            changes = changes + 1
        end)
        local handle = Show({ duration = 2 })
        assert.equals(1, changes)
        Show({ text = "Second", duration = 2 })
        assert.equals(2, changes)
        handle:Dismiss()
        assert.equals(2, changes)
        local current = Show({ text = "Third", duration = 2 })
        assert.equals(3, changes)
        current:Dismiss()
        assert.equals(4, changes)
        Show({ text = "Fourth", duration = 1 })
        assert.equals(5, changes)
        Timer.Advance(1)
        assert.equals(6, changes)
        stop()
        Show({ text = "Quiet", duration = 1 })
        assert.equals(6, changes)
    end)

    it("stacks distinct keys and promotes when the sooner one expires", function()
        Show({ source = "alpha", key = "a", text = "Soon", duration = 2 })
        Show({ source = "beta", key = "b", text = "Later", duration = 8 })
        local active = CalloutManager.GetActive()
        assert.equals(2, #active)
        assert.equals("Soon", CalloutManager.GetDisplayed())
        assert.equals("a", CalloutManager.GetCurrent().key)
        assert.equals("Later", active[2].text)
        Timer.Advance(2)
        assert.equals("Later", CalloutManager.GetDisplayed())
        assert.equals(1, #CalloutManager.GetActive())
    end)

    it("prefers the later key when two messages expire together", function()
        Show({ source = "alpha", key = "a", text = "First", duration = 5 })
        Show({ source = "beta", key = "b", text = "Second", duration = 5 })
        local active = CalloutManager.GetActive()
        assert.equals(2, #active)
        assert.equals("Second", CalloutManager.GetDisplayed())
        assert.equals("First", active[2].text)
    end)

    it("upserts the same key without dropping a different key", function()
        Show({ source = "alpha", key = "a", text = "A", duration = 5 })
        Show({ source = "beta", key = "b", text = "B", duration = 8 })
        Show({ source = "alpha", key = "a", text = "A2", duration = 5 })
        local active = CalloutManager.GetActive()
        assert.equals(2, #active)
        assert.equals("A2", CalloutManager.GetDisplayed())
        assert.equals("B", active[2].text)
    end)

    it("expired show drops only that key", function()
        Show({ source = "alpha", key = "a", text = "Keep", duration = 5 })
        Show({ source = "beta", key = "b", text = "Late", expiresAt = Timer.GetTime() })
        assert.equals("Keep", CalloutManager.GetDisplayed())
        assert.equals(1, #CalloutManager.GetActive())
    end)

    it("stores wrap, appendTimer, priority, id, and order on the current message", function()
        Show({
            text = "X",
            duration = 4,
            appendTimer = true,
            wrap = "Go %s drop",
            priority = 2,
        })
        local current = CalloutManager.GetCurrent()
        assert.equals("X", current.text)
        assert.is_true(current.appendTimer)
        assert.equals("Go %s drop", current.wrap)
        assert.equals(2, current.priority)
        assert.is_true(type(current.id) == "number")
        assert.is_true(type(current.order) == "number")
        assert.is_true(CalloutManager.GetAppendTimer())
    end)

    it("defaults priority to NORMAL and keeps visual order by expiresAt across buckets", function()
        assert.is_true(CalloutManager.PRIORITY.LOW < CalloutManager.PRIORITY.NORMAL)
        assert.is_true(CalloutManager.PRIORITY.NORMAL < CalloutManager.PRIORITY.HIGH)
        assert.is_true(CalloutManager.PRIORITY.HIGH < CalloutManager.PRIORITY.CRITICAL)

        Show({ source = "alpha", key = "low", text = "SoonLow", duration = 2 })
        Show({
            source = "beta",
            key = "high",
            text = "LaterHigh",
            duration = 8,
            priority = CalloutManager.PRIORITY.HIGH,
        })
        local active = CalloutManager.GetActive()
        assert.equals("SoonLow", active[1].text)
        assert.equals(CalloutManager.PRIORITY.NORMAL, active[1].priority)
        assert.equals("LaterHigh", active[2].text)
        assert.equals(CalloutManager.PRIORITY.HIGH, active[2].priority)
    end)

    it("defaults nil priority to CRITICAL when voiceCountdown is set and respects explicit overrides", function()
        Show({ key = "cd", text = "Countdown", duration = 6, voiceCountdown = 3 })
        assert.equals(CalloutManager.PRIORITY.CRITICAL, CalloutManager.GetCurrent().priority)

        Show({
            key = "cd",
            text = "CountdownLow",
            duration = 6,
            voiceCountdown = 3,
            priority = CalloutManager.PRIORITY.LOW,
        })
        assert.equals(CalloutManager.PRIORITY.LOW, CalloutManager.GetCurrent().priority)
    end)

    it("breaks exact and near-simultaneous expiry ties by priority", function()
        Show({
            source = "alpha",
            key = "normal",
            text = "Normal",
            duration = 5.0,
            priority = CalloutManager.PRIORITY.NORMAL,
        })
        Show({
            source = "beta",
            key = "critical",
            text = "Critical",
            duration = 5.2,
            priority = CalloutManager.PRIORITY.CRITICAL,
        })
        Show({
            source = "gamma",
            key = "low",
            text = "Low",
            duration = 5.0,
            priority = CalloutManager.PRIORITY.LOW,
        })
        local active = CalloutManager.GetActive()
        assert.equals("Critical", active[1].text)
        assert.equals("Normal", active[2].text)
        assert.equals("Low", active[3].text)
    end)

    it("stores valid voiceCountdown values (3, 4, 5), clears on upsert, and rejects invalid values", function()
        for _, seconds in ipairs({ 3, 4, 5 }) do
            Show({ key = "cd", text = "Count", duration = 6, voiceCountdown = seconds })
            assert.equals(seconds, CalloutManager.GetCurrent().voiceCountdown)
        end

        Show({ key = "cd", text = "Count", duration = 6 })
        assert.is_nil(CalloutManager.GetCurrent().voiceCountdown)

        for _, invalid in ipairs({ 0, 2, 6, 3.5, "3", true, false }) do
            assert.is_false(pcall(Show, { text = "Bad", duration = 5, voiceCountdown = invalid }))
        end
    end)

    describe("NewChannel", function()
        it("validates source and returns a read-only handle", function()
            assert.is_false(pcall(CalloutManager.NewChannel, nil))
            assert.is_false(pcall(CalloutManager.NewChannel, ""))
            assert.is_false(pcall(CalloutManager.NewChannel, 123))

            local channel = CalloutManager.NewChannel("boss")
            local ok = pcall(function()
                channel.extra = true
            end)
            assert.is_false(ok)
        end)

        it("prefixes named keys with source and defaults omitted key to source", function()
            local channel = CalloutManager.NewChannel("boss")
            channel:Show({ text = "Default", duration = 5 })
            assert.equals("boss", CalloutManager.GetCurrent().key)

            channel:Show({
                key = "soak",
                text = "Soak",
                duration = 3,
                appendTimer = true,
                wrap = "[%s]",
                voiceCountdown = 3,
            })
            local current = CalloutManager.GetCurrent()
            assert.equals("boss:soak", current.key)
            assert.equals("Soak", current.text)
            assert.is_true(current.appendTimer)
            assert.equals("[%s]", current.wrap)
            assert.equals(3, current.voiceCountdown)
            assert.equals(2, #CalloutManager.GetActive())
        end)

        it("dismisses default slot, named slot, and key lists", function()
            local channel = CalloutManager.NewChannel("boss")
            channel:Show({ text = "Default", duration = 10 })
            channel:Show({ key = "a", text = "A", duration = 2 })
            channel:Show({ key = "b", text = "B", duration = 4 })
            channel:Show({ key = "c", text = "C", duration = 6 })

            channel:Dismiss()
            assert.equals(3, #CalloutManager.GetActive())

            channel:Dismiss("a")
            assert.equals("B", CalloutManager.GetDisplayed())

            channel:DismissKeys({ "b", "c", "missing" })
            assert.is_nil(CalloutManager.GetDisplayed())
            assert.equals(0, #CalloutManager.GetActive())
        end)

        it("dismisses tracked slots matching tag without affecting other tags", function()
            local channel = CalloutManager.NewChannel("boss")
            channel:Show({ key = "k1", tag = "groupA", text = "A1", duration = 3 })
            channel:Show({ key = "k2", tag = "groupA", text = "A2", duration = 4 })
            channel:Show({ key = "k3", tag = "groupB", text = "B1", duration = 5 })
            channel:Show({ text = "Untagged", duration = 6 })

            -- Replacing k2 with a different tag updates its tracked tag.
            channel:Show({ key = "k2", tag = "groupB", text = "A2->B", duration = 4 })

            channel:DismissTag("groupA")
            local active = CalloutManager.GetActive()
            assert.equals(3, #active)
            assert.equals("A2->B", active[1].text)
            assert.equals("B1", active[2].text)
            assert.equals("Untagged", active[3].text)

            channel:DismissTag("groupB")
            assert.equals("Untagged", CalloutManager.GetDisplayed())
            assert.equals(1, #CalloutManager.GetActive())
        end)

        it("clears only its own source and supports Bind(scope)", function()
            local alpha = CalloutManager.NewChannel("alpha")
            local beta = CalloutManager.NewChannel("beta")
            local scope = ns.ResourceScope.New()

            alpha:Bind(scope)
            alpha:Show({ key = "one", text = "A1", duration = 5 })
            alpha:Show({ key = "two", text = "A2", duration = 6 })
            beta:Show({ text = "B1", duration = 8 })

            scope:Dispose()
            assert.equals("B1", CalloutManager.GetDisplayed())
            assert.equals(1, #CalloutManager.GetActive())

            beta:Clear()
            assert.is_nil(CalloutManager.GetDisplayed())
        end)

        it("isolates GetCurrent from sooner callouts belonging to other sources", function()
            local alpha = CalloutManager.NewChannel("alpha")
            local beta = CalloutManager.NewChannel("beta")

            alpha:Show({ key = "sooner", text = "AlphaSoon", duration = 2 })
            beta:Show({ key = "later", text = "BetaLater", duration = 8 })
            beta:Show({ key = "sooner", text = "BetaSoon", duration = 5 })

            assert.equals("AlphaSoon", CalloutManager.GetDisplayed())
            local betaCurrent = beta:GetCurrent()
            assert.is_true(betaCurrent ~= nil)
            assert.equals("BetaSoon", betaCurrent.text)
            assert.equals("beta:sooner", betaCurrent.key)

            beta:Clear()
            assert.is_nil(beta:GetCurrent())
            assert.equals("AlphaSoon", alpha:GetCurrent().text)
        end)

        it("UpdateExpiresAt adjusts expiry in place without changing entry id or prematurely expiring", function()
            local channel = CalloutManager.NewChannel("boss")
            local notifications = 0
            local unsub = CalloutManager.OnChanged(function()
                notifications = notifications + 1
            end)

            channel:Show({ key = "aoe", text = "Wretch AoE", duration = 5 })
            local initial = channel:GetCurrent()
            assert(initial ~= nil)
            local initialId = initial.id
            assert.equals(5, initial.expiresAt)

            Timer.Advance(3)
            -- Extend from t=5 to t=9.
            local updated = channel:UpdateExpiresAt("aoe", 9)
            assert.is_true(updated)
            local afterUpdate = channel:GetCurrent()
            assert(afterUpdate ~= nil)
            assert.equals(initialId, afterUpdate.id)
            assert.equals(9, afterUpdate.expiresAt)
            assert.equals(2, notifications)

            -- Passing the old expiry (t=5) must not hide the extended entry.
            Timer.Advance(3)
            assert.equals("Wretch AoE", CalloutManager.GetDisplayed())
            assert.equals(9, CalloutManager.GetExpiresAt())

            -- Reaching the new expiry (t=9) hides it.
            Timer.Advance(3)
            assert.is_nil(CalloutManager.GetDisplayed())

            -- Updating an inactive key returns false.
            assert.is_false(channel:UpdateExpiresAt("aoe", 20))
            unsub()
        end)

        it("supports muteSpeech and an isolated conditional overlay slot", function()
            local alpha = CalloutManager.NewChannel("alpha")
            local beta = CalloutManager.NewChannel("beta")
            local secretBool = setmetatable({}, {
                __eq = function()
                    error("secret compared")
                end,
            })

            alpha:Show({ key = "reg", text = "Regular", duration = 10, muteSpeech = true })
            assert.is_true(CalloutManager.GetCurrent().muteSpeech)

            alpha:ShowOverlay({
                key = "kick",
                text = "Kick 1!",
                duration = 2.5,
                appendTimer = true,
                priority = CalloutManager.PRIORITY.CRITICAL,
                muteSpeech = true,
                hideWhen = secretBool,
            })

            -- Overlay does not pollute regular queue.
            assert.equals(1, #CalloutManager.GetActive())
            assert.equals("Regular", CalloutManager.GetDisplayed())

            local ov = CalloutManager.GetOverlay()
            assert.is_true(ov ~= nil)
            assert.equals("Kick 1!", ov.text)
            assert.equals("alpha:kick", ov.key)
            assert.is_true(ov.muteSpeech)
            assert.equals(secretBool, ov.hideWhen)
            assert.equals(CalloutManager.PRIORITY.CRITICAL, ov.priority)

            -- Unrelated source clear does not dismiss alpha's overlay.
            beta:Clear()
            assert.is_true(CalloutManager.GetOverlay() ~= nil)

            -- DismissOverlay clears only overlay, leaving regular entry intact.
            alpha:DismissOverlay()
            assert.is_nil(CalloutManager.GetOverlay())
            assert.equals("Regular", CalloutManager.GetDisplayed())

            -- Overlay auto-expires after its duration.
            alpha:ShowOverlay({ text = "Kick 2!", duration = 2.5 })
            assert.is_true(CalloutManager.GetOverlay() ~= nil)
            Timer.Advance(2.5)
            assert.is_nil(CalloutManager.GetOverlay())

            -- ClearSource clears owned overlay as well.
            alpha:ShowOverlay({ text = "Kick 3!", duration = 2.5 })
            alpha:Clear()
            assert.is_nil(CalloutManager.GetOverlay())
            assert.is_nil(CalloutManager.GetDisplayed())
        end)
    end)
end)
