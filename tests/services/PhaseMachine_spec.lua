local Loader = require("helpers.loader")

local EPSILON = 1e-9

local function AssertNear(expected, actual)
    if math.abs(expected - actual) >= EPSILON then
        error(string.format("expected %.12f, got %.12f", expected, actual), 2)
    end
end

describe("PhaseMachine", function()
    local ns, BossEncounter, PhaseMachine, Timer

    local function StartTestPull(rate)
        local handle = BossEncounter.New({ encounterID = 9001 })
        handle:SetHandlers({
            onPullStart = function() end,
        })
        return handle:StartTestPull({ rate = rate }), handle
    end

    before_each(function()
        ns = Loader.Load()
        BossEncounter = ns.BossEncounter
        PhaseMachine = ns.PhaseMachine
        Timer = ns.Api.Timer
    end)

    describe("initial state and read-only proxies", function()
        it("starts in initialPhase and exposes phase state via read-only proxies", function()
            Timer.Advance(10)
            local pull = StartTestPull(1)
            local startedAt = Timer.GetTime()
            local machine = PhaseMachine.New(pull, "P1")

            assert.equals("P1", machine:GetPhase())
            assert.equals(startedAt, machine:GetPhaseStartTime())
            AssertNear(0, machine:GetPhaseElapsed())

            local current = machine:GetCurrent()
            assert.equals("table", type(current))
            assert.equals("P1", current.phase)
            assert.equals(startedAt, current.startTime)
            assert.equals(1, current.rate)
            assert.is_false(current.scope:IsDisposed())

            Timer.Advance(3.5)
            AssertNear(3.5, machine:GetPhaseElapsed())
            AssertNear(3.5, current:GetElapsed())

            local okMachine = pcall(function()
                machine.extra = true
            end)
            assert.is_false(okMachine)

            local okPhase = pcall(function()
                current.phase = "P2"
            end)
            assert.is_false(okPhase)
            assert.equals("P1", current.phase)
        end)

        it("validates constructor and Enter arguments", function()
            local pull = StartTestPull(1)
            assert.is_false(pcall(PhaseMachine.New, nil, "P1"))
            assert.is_false(pcall(PhaseMachine.New, pull, ""))
            assert.is_false(pcall(PhaseMachine.New, pull, 123))

            local machine = PhaseMachine.New(pull, "P1")
            assert.is_false(pcall(machine.Enter, machine, ""))
            assert.is_false(pcall(machine.Enter, machine, "P2", "not-a-number"))
        end)

        it("starts inactive if pull.scope is already disposed", function()
            local pull = StartTestPull(1)
            pull.scope:Dispose()
            local machine = PhaseMachine.New(pull, "P1")

            assert.is_nil(machine:GetPhase())
            assert.is_nil(machine:GetCurrent())
            assert.is_nil(machine:GetPhaseStartTime())
            assert.is_nil(machine:GetPhaseElapsed())
            assert.is_nil(machine:Enter("P2"))
        end)
    end)

    describe("transitions and scope lifecycle", function()
        it("disposes previous phase scope before installing next phase and notifying listeners", function()
            local pull = StartTestPull(1)
            local machine = PhaseMachine.New(pull, "P1")
            local p1 = machine:GetCurrent()
            local log = {}

            p1.scope:Add(function()
                log[#log + 1] = "p1:dispose"
            end)
            machine:OnChanged(function(current, previousPhase)
                log[#log + 1] = string.format(
                    "changed:%s->%s:p1Disposed=%s",
                    tostring(previousPhase),
                    current.phase,
                    tostring(p1.scope:IsDisposed())
                )
            end)
            machine:OnEnter("P2", function(current)
                log[#log + 1] = "enter:" .. current.phase
            end)

            Timer.Advance(4)
            local customAt = Timer.GetTime() - 0.5
            local p2 = machine:Enter("P2", customAt)

            assert.equals(p2, machine:GetCurrent())
            assert.equals("P2", p2.phase)
            assert.equals(customAt, p2.startTime)
            assert.is_true(p1.scope:IsDisposed())
            assert.is_false(p2.scope:IsDisposed())
            assert.same({
                "p1:dispose",
                "changed:P1->P2:p1Disposed=true",
                "enter:P2",
            }, log)
        end)

        it("disposes active phase scope and clears state without firing listeners when pull.scope disposes", function()
            local pull, handle = StartTestPull(1)
            local machine = PhaseMachine.New(pull, "P1")
            local p2 = machine:Enter("P2")
            local p2Disposed = false
            local notified = false

            p2.scope:Add(function()
                p2Disposed = true
            end)
            machine:OnChanged(function()
                notified = true
            end)
            machine:OnEnter("P3", function()
                notified = true
            end)

            handle:StopTestPull()

            assert.is_true(p2Disposed)
            assert.is_true(p2.scope:IsDisposed())
            assert.is_false(notified)
            assert.is_nil(machine:GetPhase())
            assert.is_nil(machine:GetCurrent())
            assert.is_nil(machine:GetPhaseStartTime())
            assert.is_nil(machine:GetPhaseElapsed())
            assert.is_nil(machine:Enter("P3"))

            local stopChanged = machine:OnChanged(function()
                notified = true
            end)
            local stopEnter = machine:OnEnter("P2", function()
                notified = true
            end, { immediate = true })
            assert.is_false(notified)
            stopChanged()
            stopEnter()
        end)
    end)

    describe("rate inheritance and clock helpers", function()
        it("scales GetElapsed, ToWallTime, ToRealDelay, and At from pull.rate", function()
            local pull = StartTestPull(2)
            local machine = PhaseMachine.New(pull, "P1")
            local p1 = machine:GetCurrent()
            local p1Start = p1.startTime

            assert.equals(2, p1.rate)
            AssertNear(5, p1:ToRealDelay(10))
            AssertNear(p1Start + 5, p1:ToWallTime(10))

            local fired = {}
            p1:At(10, function()
                fired[#fired + 1] = { label = "at10", elapsed = p1:GetElapsed() }
            end)

            Timer.Advance(4.9)
            AssertNear(9.8, p1:GetElapsed())
            assert.equals(0, #fired)

            Timer.Advance(0.1)
            AssertNear(10, p1:GetElapsed())
            assert.equals(1, #fired)
            assert.equals("at10", fired[1].label)
            AssertNear(10, fired[1].elapsed)

            -- Past-due At runs immediately.
            p1:At(8, function()
                fired[#fired + 1] = { label = "pastDue", elapsed = p1:GetElapsed() }
            end)
            assert.equals(2, #fired)
            assert.equals("pastDue", fired[2].label)

            -- Pending At is cancelled when leaving the phase, and At on a disposed phase is a no-op.
            p1:At(20, function()
                fired[#fired + 1] = { label = "cancelled" }
            end)
            machine:Enter("P2")
            p1:At(0, function()
                fired[#fired + 1] = { label = "disposedNoop" }
            end)
            Timer.Advance(20)
            assert.equals(2, #fired)
        end)
    end)

    describe("listeners and unsubscribe semantics", function()
        it("supports OnEnter immediate option only when already in target phase", function()
            local pull = StartTestPull(1)
            local machine = PhaseMachine.New(pull, "P1")
            local seenP1 = {}
            local seenP2 = {}

            machine:OnEnter("P1", function(current)
                seenP1[#seenP1 + 1] = current.phase
            end, { immediate = true })
            machine:OnEnter("P2", function(current)
                seenP2[#seenP2 + 1] = current.phase
            end, { immediate = true })

            assert.same({ "P1" }, seenP1)
            assert.same({}, seenP2)

            machine:Enter("P2")
            assert.same({ "P1" }, seenP1)
            assert.same({ "P2" }, seenP2)
        end)

        it("handles idempotent unsubscribe during dispatch without skipping other listeners", function()
            local pull = StartTestPull(1)
            local machine = PhaseMachine.New(pull, "P1")
            local calls = {}

            local stopA, stopB
            stopA = machine:OnChanged(function(current)
                calls[#calls + 1] = "A:" .. current.phase
                stopA()
                stopA()
                stopB()
            end)
            stopB = machine:OnChanged(function(current)
                calls[#calls + 1] = "B:" .. current.phase
            end)
            machine:OnChanged(function(current)
                calls[#calls + 1] = "C:" .. current.phase
            end)

            machine:Enter("P2")
            assert.same({ "A:P2", "C:P2" }, calls)

            machine:Enter("P3")
            assert.same({ "A:P2", "C:P2", "C:P3" }, calls)
        end)
    end)
end)
