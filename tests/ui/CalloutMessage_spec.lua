describe("CalloutMessage", function()
    local ns, Timer, Combat, Aura, Client, Sound, originalCreateFrame, originalDamageTextFont
    local labels, messageLabel, timerLabel, createdContainers

    local function FakeAnimation()
        local anim = {}
        function anim:SetScale(x, y)
            self.scaleX, self.scaleY = x, y
        end
        function anim:SetDuration(duration)
            self.duration = duration
        end
        function anim:SetOrder(order)
            self.order = order
        end
        return anim
    end

    local function FakeAnimationGroup()
        local group = { animations = {} }
        function group:SetLooping(mode)
            self.looping = mode
        end
        function group:CreateAnimation(kind)
            local anim = FakeAnimation()
            anim.kind = kind
            self.animations[#self.animations + 1] = anim
            return anim
        end
        return group
    end

    local function FakeTexture()
        local texture = { shown = true }
        function texture:SetColorTexture() end
        function texture:SetGradient() end
        function texture:SetGradientAlpha() end
        function texture:SetVertexColor() end
        function texture:SetTexCoord(...)
            self.texCoord = { ... }
        end
        function texture:SetAlpha(alpha)
            self.alpha = alpha
        end
        function texture:ClearAllPoints() end
        function texture:SetPoint(point, relativeTo, relativePoint, x, y)
            self.anchor = {
                point = point,
                relativeTo = relativeTo,
                relativePoint = relativePoint,
                x = x,
                y = y,
            }
        end
        function texture:SetSize(width, height)
            self.width, self.height = width, height
        end
        function texture:SetHeight(height)
            self.height = height
        end
        function texture:SetWidth(width)
            self.width = width
        end
        function texture:Hide()
            self.shown = false
        end
        function texture:Show()
            self.shown = true
        end
        return texture
    end

    local function FakeFrame(kind, name, parent, template)
        local frame = {
            kind = kind,
            name = name,
            parent = parent,
            template = template,
            shown = false,
            scripts = {},
            setPointCalls = 0,
        }
        function frame:SetFrameStrata(strata)
            self.strata = strata
        end
        function frame:SetToplevel(val)
            self.toplevel = val
        end
        function frame:SetClampedToScreen(val)
            self.clamped = val
        end
        function frame:EnableMouse(val)
            self.mouseEnabled = val
        end
        function frame:SetClipsChildren(val)
            self.clipsChildren = val
        end
        function frame:SetSize(width, height)
            self.width, self.height = width, height
        end
        function frame:Hide()
            self.shown = false
        end
        function frame:Show()
            self.shown = true
        end
        function frame:Raise() end
        function frame:IsShown()
            return self.shown
        end
        function frame:SetScript(scriptName, handler)
            self.scripts[scriptName] = handler
        end
        function frame:SetScale(scale)
            self.scale = scale
        end
        function frame:GetScale()
            return self.scale or 1
        end
        function frame:SetAlpha(alpha)
            self.alpha = alpha
        end
        function frame:GetAlpha()
            return self.alpha == nil and 1 or self.alpha
        end
        function frame:SetAlphaFromBoolean(flag, ifTrue, ifFalse)
            self.alphaFromBoolean = { flag = flag, ifTrue = ifTrue, ifFalse = ifFalse }
        end
        function frame:SetFrameLevel(level)
            self.frameLevel = level
        end
        function frame:GetFrameLevel()
            return self.frameLevel or 1
        end
        function frame:GetCenter()
            return self.centerX, self.centerY
        end
        function frame:ClearAllPoints()
            self.anchor = nil
        end
        function frame:SetPoint(point, relativeTo, relativePoint, x, y)
            self.setPointCalls = self.setPointCalls + 1
            self.anchor = {
                point = point,
                relativeTo = relativeTo,
                relativePoint = relativePoint,
                x = x,
                y = y,
            }
        end
        function frame:CreateTexture()
            return FakeTexture()
        end
        if kind == "AuraContainer" then
            frame.slots = {}
            frame.slotEnabled = {}
            frame.addCalls = 0
            frame.addOrder = {}
            frame.flowLayout = {}
            function frame:SetFlowLayoutAnchorPoint(point)
                self.flowLayout.anchorPoint = point
            end
            function frame:SetFlowLayoutAxis(axis)
                self.flowLayout.axis = axis
            end
            function frame:SetFlowLayoutGrowthDirection(x, y)
                self.flowLayout.growthX, self.flowLayout.growthY = x, y
            end
            function frame:SetFlowLayoutMaximumLineSize(maxSize)
                self.flowLayout.maxLineSize = maxSize
            end
            function frame:SetFlowLayoutPadding(l, r, t, b)
                self.flowLayout.padding = { l, r, t, b }
            end
            local function RegisterEntry(key, filter, options)
                frame.addCalls = frame.addCalls + 1
                frame.addOrder[#frame.addOrder + 1] = key
                local button = FakeFrame("Frame", nil, frame)
                button.Icon = FakeTexture()
                button.Border = FakeTexture()
                button.durationCalls = {}
                button.applicationCalls = {}
                button.pandemicAnimations = {}
                function button:SetDurationText(fontString, durationOptions)
                    self.durationCalls[#self.durationCalls + 1] = {
                        label = fontString,
                        options = durationOptions,
                    }
                end
                function button:SetApplicationCount(fontString, countOptions)
                    self.applicationCalls[#self.applicationCalls + 1] = {
                        label = fontString,
                        options = countOptions,
                    }
                end
                function button:AddPandemicActiveAnimation(animGroup)
                    self.pandemicAnimations[#self.pandemicAnimations + 1] = animGroup
                end
                frame.slots[key] = {
                    key = key,
                    filter = filter,
                    options = options,
                    button = button,
                }
                frame.slotEnabled[key] = true
                if options and options.initializeFrame then
                    options.initializeFrame(button)
                end
                return button
            end
            function frame:AddAuraGroup(key, filter, options)
                return RegisterEntry(key, filter, options)
            end
            function frame:SetAuraGroupEnabled(key, enabled)
                self.slotEnabled[key] = enabled
            end
            function frame:SetAuraGroupCandidateFilters(key, filters)
                if self.slots[key] then
                    self.slots[key].options.candidateFilters = filters
                end
            end
            function frame:SetAuraGroupFilterString(key, filter)
                if self.slots[key] then
                    self.slots[key].filter = filter
                end
            end
            function frame:AddAuraSlot(key, filter, options)
                return RegisterEntry(key, filter, options)
            end
            function frame:SetAuraSlotEnabled(key, enabled)
                self.slotEnabled[key] = enabled
            end
            function frame:SetUnit(unit)
                self.unit = unit
            end
            function frame:SetEnabled(enabled)
                self.enabled = enabled
            end
            frame.updateAllAurasCalls = 0
            function frame:UpdateAllAuras()
                self.updateAllAurasCalls = self.updateAllAurasCalls + 1
            end
            createdContainers[#createdContainers + 1] = frame
        end
        return frame
    end

    local function FakeLabel()
        local label = { shown = true }
        function label:SetJustifyH(justify)
            self.justifyH = justify
        end
        function label:SetJustifyV(justify)
            self.justifyV = justify
        end
        function label:SetWordWrap() end
        function label:ClearAllPoints()
            self.anchor = nil
        end
        function label:SetPoint(point, relativeTo, relativePoint, x, y)
            self.anchor = {
                point = point,
                relativeTo = relativeTo,
                relativePoint = relativePoint,
                x = x,
                y = y,
            }
        end
        function label:SetWidth(width)
            self.width = width
        end
        function label:SetShadowColor() end
        function label:SetShadowOffset() end
        function label:CreateAnimationGroup()
            local group = FakeAnimationGroup()
            self.animationGroup = group
            return group
        end
        function label:Hide()
            self.shown = false
        end
        function label:Show()
            self.shown = true
        end
        function label:SetText(text)
            self.text = text
        end
        function label:GetText()
            return self.text
        end
        function label:GetStringWidth()
            if not self.text then
                return 0
            end
            return #self.text * 10
        end
        function label:SetFont(path, size, flags)
            self.font = { path = path, size = size, flags = flags }
        end
        function label:SetTextColor(r, g, b, a)
            self.color = { r = r, g = g, b = b, a = a }
        end
        return label
    end

    before_each(function()
        originalCreateFrame = CreateFrame
        originalDamageTextFont = DAMAGE_TEXT_FONT
        DAMAGE_TEXT_FONT = "Fonts\\skurri.ttf"
        Timer = dofile("tests/helpers/fakes/Timer.lua")()
        Combat = dofile("tests/helpers/fakes/Combat.lua")()
        Aura = dofile("tests/helpers/fakes/Aura.lua")()
        Client = dofile("tests/helpers/fakes/Client.lua")()
        Sound = dofile("tests/helpers/fakes/Sound.lua")()
        createdContainers = {}
        labels = {}
        messageLabel = nil
        timerLabel = nil
        ns = {
            ADDON_NAME = "NewEraTools",
            Theme = {
                Fonts = { CALLOUT = "Callout" },
                FontStyles = {
                    Callout = {
                        path = "Fonts\\ARHei.ttf",
                        size = 56,
                        color = { r = 0.945, g = 0.643, b = 0.267, a = 1 },
                        flags = "THICKOUTLINE",
                    },
                },
            },
            Api = {
                Timer = Timer,
                Combat = Combat,
                Aura = Aura,
                Client = Client,
                Sound = Sound,
            },
            Widgets = {
                CreateLabel = function(parent)
                    local label = FakeLabel()
                    label.parent = parent
                    labels[#labels + 1] = label
                    -- First pair is the primary slot; later rows are secondary.
                    if not messageLabel then
                        messageLabel = label
                    elseif not timerLabel then
                        timerLabel = label
                    end
                    return label
                end,
            },
            LayoutEditor = {
                Register = function() end,
                ApplyPosition = function() end,
            },
        }
        CreateFrame = function(kind, name, parent, template)
            return FakeFrame(kind, name, parent, template)
        end
        assert(loadfile("ui/Assets.lua"))("NewEraTools", ns)
        assert(loadfile("ui/callout/_Appearance.lua"))("NewEraTools", ns)
        assert(loadfile("ui/callout/_Row.lua"))("NewEraTools", ns)
        assert(loadfile("ui/callout/_AuraButton.lua"))("NewEraTools", ns)
        assert(loadfile("ui/callout/_AuraContainer.lua"))("NewEraTools", ns)
        assert(loadfile("ui/callout/_AuraTrack.lua"))("NewEraTools", ns)
        assert(loadfile("ui/callout/_VoiceCountdown.lua"))("NewEraTools", ns)
        assert(loadfile("ui/callout/CalloutMessage.lua"))("NewEraTools", ns)
    end)

    after_each(function()
        CreateFrame = originalCreateFrame
        DAMAGE_TEXT_FONT = originalDamageTextFont
    end)

    local function NewCallout(overrides)
        local options = { parent = FakeFrame() }
        for key, value in pairs(overrides or {}) do
            options[key] = value
        end
        return ns.CalloutMessage.Create(options)
    end

    local function Tick(frame)
        frame.scripts.OnUpdate()
    end

    local function Position()
        return { point = "CENTER", relativePoint = "CENTER", x = 0, y = 160 }
    end

    local function BindConfig(overrides)
        local config = {
            layoutId = "Feature:callout",
            label = "Callout",
            name = "NewEraToolsCallout",
            parent = FakeFrame(),
            isEnabled = function()
                return true
            end,
            getText = function()
                return nil
            end,
            getExpiresAt = function()
                return nil
            end,
            getPosition = Position,
            setPosition = function() end,
            getDefaultPosition = Position,
            previewText = "Preview",
            previewDuration = 4,
        }
        for key, value in pairs(overrides or {}) do
            config[key] = value
        end
        return config
    end

    it("rejects missing options or a non-string wrap", function()
        assert.is_false(pcall(ns.CalloutMessage.Create))
        assert.is_false(pcall(ns.CalloutMessage.Create, { wrap = 1, parent = FakeFrame() }))
    end)

    it("shows the message and hides it when the duration elapses", function()
        local frame = NewCallout()
        frame:SetMessage("Soak", { duration = 3 })
        assert.is_true(frame.shown)
        assert.equals("Soak", messageLabel.text)
        Timer.Advance(3)
        assert.is_false(frame.shown)
    end)

    it("clears on a nil message", function()
        local frame = NewCallout()
        frame:SetMessage("Soak", { duration = 5 })
        frame:SetMessage(nil)
        assert.is_false(frame.shown)
    end)

    it("replacing a message cancels the previous hide", function()
        local frame = NewCallout()
        frame:SetMessage("First", { duration = 5 })
        Timer.Advance(3)
        frame:SetMessage("Second", { duration = 5 })
        Timer.Advance(2)
        assert.is_true(frame.shown)
        assert.equals("Second", messageLabel.text)
        Timer.Advance(3)
        assert.is_false(frame.shown)
    end)

    it("does not append a countdown unless appendTimer is true", function()
        local frame = NewCallout()
        frame:SetMessage("Soak", { duration = 8, appendTimer = false })
        assert.equals("Soak", messageLabel.text)
        frame:SetMessage("Soak", { duration = 8, appendTimer = "yes" })
        assert.equals("Soak", messageLabel.text)
        Tick(frame)
        assert.equals("Soak", messageLabel.text)
    end)

    it("wraps the message body and keeps the countdown on a separate label", function()
        local frame = NewCallout({ wrap = "Go %s drop" })
        frame:SetMessage("X", { duration = 15, appendTimer = true })
        assert.equals("Go X drop", messageLabel.text)
        assert.equals("15", timerLabel.text)
    end)

    it("uses whole seconds at 10 or more remaining and tenths below 10", function()
        local frame = NewCallout()
        frame:SetMessage("Soak", { duration = 10.2, appendTimer = true })
        assert.equals("Soak", messageLabel.text)
        assert.equals("11", timerLabel.text)

        Timer.Advance(0.2)
        Tick(frame)
        assert.equals("10", timerLabel.text)

        Timer.Advance(0.01)
        Tick(frame)
        assert.equals("9.9", timerLabel.text)
    end)

    it("floors tenths so the countdown never rounds up", function()
        local frame = NewCallout()
        frame:SetMessage("Soak", { duration = 2.39, appendTimer = true })
        assert.equals("Soak", messageLabel.text)
        assert.equals("2.3", timerLabel.text)

        Timer.Advance(0.1)
        Tick(frame)
        assert.equals("2.2", timerLabel.text)
    end)

    it("counts down to the given expiry time instead of a rounded duration", function()
        Timer.Advance(10)
        local frame = NewCallout()
        frame:SetMessage("Soak", { expiresAt = 12.3, appendTimer = true })
        assert.equals("Soak", messageLabel.text)
        assert.equals("2.3", timerLabel.text)

        Timer.Advance(4.3)
        assert.is_false(frame.shown)
    end)

    it("rejects a non-table SetMessage options argument", function()
        local frame = NewCallout()
        assert.is_false(pcall(function()
            frame:SetMessage("Soak", 4)
        end))
    end)

    it("preview requires a message", function()
        local frame = NewCallout()
        assert.is_false(pcall(function()
            frame:ShowPreview(nil, 2, true)
        end))
    end)

    it("sampled preview follows changing text and remaining time", function()
        local frame = NewCallout()
        local remaining = 4.25
        local message = "Prepare"
        frame:ShowSampledPreview(function()
            if remaining <= 0 then
                message = "Now"
                remaining = 2
            end
            return message, remaining
        end)
        assert.equals("Prepare", messageLabel.text)
        assert.equals("4.2", timerLabel.text)
        remaining = 0
        Tick(frame)
        assert.equals("Now", messageLabel.text)
        assert.equals("2.0", timerLabel.text)
        frame:ShowSampledPreview(function()
            return nil
        end)
        Tick(frame)
        assert.equals("", messageLabel.text)
        assert.is_true(frame.shown)
    end)

    it("Bind uses a sampled preview when the scope supplies a tick", function()
        local registered
        ns.LayoutEditor.Register = function(def)
            registered = def
        end
        ns.CalloutMessage
            .Bind(BindConfig({
                hasPreviewTick = function()
                    return true
                end,
                previewTick = function()
                    return "Enter", 4.25
                end,
            }))
            .Ensure()
        registered.onEditBegin()
        assert.equals("Enter", messageLabel.text)
        assert.equals("4.2", timerLabel.text)
    end)

    it("preview loops the countdown instead of hiding", function()
        local frame = NewCallout()
        frame:ShowPreview("Soak", 2, true)
        assert.equals("Soak", messageLabel.text)
        assert.equals("2.0", timerLabel.text)
        Timer.Advance(2)
        assert.is_true(frame.shown)
        Tick(frame)
        assert.is_true(frame.shown)
        assert.equals("Soak", messageLabel.text)
        assert.equals("2.0", timerLabel.text)
    end)

    it("rejects incomplete Bind options", function()
        assert.is_false(pcall(ns.CalloutMessage.Bind))
        assert.is_false(pcall(ns.CalloutMessage.Bind, { layoutId = "x" }))
    end)

    it("Bind can run before LayoutEditor exists and still register on Ensure", function()
        ns.LayoutEditor = nil
        local bound = ns.CalloutMessage.Bind(BindConfig())
        local registered
        ns.LayoutEditor = {
            Register = function(def)
                registered = def
            end,
            ApplyPosition = function() end,
        }
        bound.Ensure()
        assert.equals("Feature:callout", registered.id)
    end)

    it("Bind preview can come from functions", function()
        local registered
        ns.LayoutEditor.Register = function(def)
            registered = def
        end
        ns.CalloutMessage
            .Bind(BindConfig({
                previewText = function()
                    return "Boss"
                end,
                previewDuration = function()
                    return 7
                end,
            }))
            .Ensure()
        registered.onEditBegin()
        assert.equals("Boss", messageLabel.text)
        assert.equals("7.0", timerLabel.text)
    end)

    it("Bind registers as common-scope only when global is true", function()
        local registered
        ns.LayoutEditor.Register = function(def)
            registered = def
        end
        ns.CalloutMessage.Bind(BindConfig()):Ensure()
        assert.is_false(registered.global)
        ns.CalloutMessage.Bind(BindConfig({ global = true, name = "NewEraToolsCalloutGlobal" })):Ensure()
        assert.is_true(registered.global)
    end)

    it("Bind paints keyed entries as a stack", function()
        Timer.Advance(10)
        local bound = ns.CalloutMessage.Bind(BindConfig({
            getEntries = function()
                return {
                    { key = "soon", text = "Soon", expiresAt = 15, appendTimer = true },
                    { key = "later", text = "Later", expiresAt = 22, appendTimer = true },
                }
            end,
        }))
        bound.Update()
        assert.equals("Soon", labels[1].text)
        assert.equals("Later", labels[3].text)
        bound.Update()
        assert.equals("Soon", labels[1].text)
        assert.equals("Later", labels[3].text)
    end)

    it("Bind paints from the logic expiry time", function()
        Timer.Advance(10)
        local bound = ns.CalloutMessage.Bind(BindConfig({
            getText = function()
                return "Soak"
            end,
            getExpiresAt = function()
                return 14.3
            end,
        }))
        bound.Update()
        assert.equals("Soak", messageLabel.text)
        assert.equals("4.3", timerLabel.text)

        Timer.Advance(4.3)
        assert.is_false(bound.Ensure().shown)
    end)

    it("SetAppearance updates live callouts and later creates", function()
        local first = NewCallout()
        ns.CalloutMessage.SetAppearance({
            scale = 1.2,
            fontPath = "Fonts\\FRIZQT__.TTF",
            fontSize = 40,
            fontColor = { r = 0, g = 1, b = 0 },
        })
        assert.equals(1.2, first.scale)
        assert.equals("Fonts\\FRIZQT__.TTF", messageLabel.font.path)
        assert.equals(56, messageLabel.font.size)
        assert.equals(0, messageLabel.color.r)
        assert.equals(1, messageLabel.color.g)
        assert.equals("Fonts\\skurri.ttf", timerLabel.font.path)
        assert.equals(40, timerLabel.font.size)

        local second = NewCallout()
        assert.equals(1.2, second.scale)
        assert.equals("Fonts\\FRIZQT__.TTF", messageLabel.font.path)
        assert.equals(56, messageLabel.font.size)
        assert.equals("Fonts\\skurri.ttf", timerLabel.font.path)
        assert.equals(40, timerLabel.font.size)
    end)

    it("keeps the visual center fixed when scale changes", function()
        local parent = FakeFrame()
        local frame = ns.CalloutMessage.Create({ parent = parent })
        frame.centerX, frame.centerY = 800, 400
        ns.CalloutMessage.SetAppearance({ scale = 2 })
        assert.equals(2, frame.scale)
        assert.equals("CENTER", frame.anchor.point)
        assert.equals("BOTTOMLEFT", frame.anchor.relativePoint)
        assert.equals(400, frame.anchor.x)
        assert.equals(200, frame.anchor.y)
    end)

    it("Bind saves the re-centered point after a scale change", function()
        local saved
        ns.FloatingWindow = {
            NormalizePosition = function(frame)
                return {
                    point = "CENTER",
                    relativePoint = "CENTER",
                    x = frame.anchor.x,
                    y = frame.anchor.y,
                }
            end,
        }
        local bound = ns.CalloutMessage.Bind(BindConfig({
            setPosition = function(position)
                saved = position
            end,
        }))
        local frame = bound.Ensure()
        frame.centerX, frame.centerY = 800, 400
        ns.CalloutMessage.SetAppearance({ scale = 2 })
        assert.equals(400, saved.x)
        assert.equals(200, saved.y)
    end)

    it("Bind clears when logic has no callout", function()
        local text = "Soak"
        local expiresAt = Timer.GetTime() + 5
        local bound = ns.CalloutMessage.Bind(BindConfig({
            getText = function()
                return text
            end,
            getExpiresAt = function()
                return expiresAt
            end,
        }))
        bound.Update()
        assert.is_true(bound.Ensure().shown)

        text, expiresAt = nil, nil
        bound.Update()
        assert.is_false(bound.Ensure().shown)
    end)

    it("stacks a later keyed callout under the sooner primary", function()
        local frame = NewCallout()
        frame:SetMessage("Soon", { key = "a", duration = 5, appendTimer = true })
        frame:SetMessage("Later", { key = "b", duration = 12, appendTimer = true })
        assert.is_true(frame.shown)
        assert.equals("Soon", labels[1].text)
        assert.equals("5.0", labels[2].text)
        assert.equals("Later", labels[3].text)
        assert.equals("12", labels[4].text)
    end)

    it("promotes an earlier keyed callout into the primary slot", function()
        local frame = NewCallout()
        frame:SetMessage("Later", { key = "b", duration = 12, appendTimer = true })
        frame:SetMessage("Soon", { key = "a", duration = 4, appendTimer = true })
        assert.equals("Soon", labels[1].text)
        assert.equals("Later", labels[3].text)
    end)

    it("promotes the next callout when the primary expires", function()
        local frame = NewCallout()
        frame:SetMessage("Soon", { key = "a", duration = 2, appendTimer = true })
        frame:SetMessage("Later", { key = "b", duration = 10, appendTimer = true })
        Timer.Advance(2)
        assert.is_true(frame.shown)
        assert.equals("Later", labels[1].text)
    end)

    it("replaces the whole stack when SetMessage has no key", function()
        local frame = NewCallout()
        frame:SetMessage("A", { key = "a", duration = 5 })
        frame:SetMessage("B", { key = "b", duration = 8 })
        frame:SetMessage("Only")
        assert.equals("Only", labels[1].text)
        Timer.Advance(10)
        assert.is_false(frame.shown)
    end)

    it("clears a single keyed callout without dropping the rest", function()
        local frame = NewCallout()
        frame:SetMessage("A", { key = "a", duration = 5 })
        frame:SetMessage("B", { key = "b", duration = 8 })
        frame:Clear("a")
        assert.is_true(frame.shown)
        assert.equals("B", labels[1].text)
        frame:Clear()
        assert.is_false(frame.shown)
    end)

    it("prefers the later keyed callout when both expire together", function()
        local frame = NewCallout()
        frame:SetMessage("First", { key = "a", duration = 5, appendTimer = true })
        frame:SetMessage("Second", { key = "b", duration = 5, appendTimer = true })
        assert.equals("Second", labels[1].text)
        assert.equals("First", labels[3].text)
    end)

    it("breaks near-tie expiries by priority while keeping distant expiries ordered by time", function()
        local frame = NewCallout()
        frame:SetMessage("Normal", { key = "a", duration = 5.0, appendTimer = true, priority = 0 })
        frame:SetMessage("Critical", { key = "b", duration = 5.2, appendTimer = true, priority = 20 })
        frame:SetMessage("SoonLow", { key = "c", duration = 2.0, appendTimer = true, priority = -10 })
        assert.equals("SoonLow", labels[1].text)
        assert.equals("Critical", labels[3].text)
        assert.equals("Normal", labels[5].text)
    end)

    it("evicts lowest-priority entries on overflow beyond 3 rows and orders retained rows by expiry", function()
        local frame = NewCallout()
        frame:SetMessage("LowSoon", { key = "low", duration = 2, appendTimer = true, priority = -10 })
        frame:SetMessage("Norm1", { key = "n1", duration = 3, appendTimer = true, priority = 0 })
        frame:SetMessage("Norm2", { key = "n2", duration = 4, appendTimer = true, priority = 0 })
        frame:SetMessage("CritLater", { key = "crit", duration = 8, appendTimer = true, priority = 20 })

        -- LowSoon is evicted so CritLater is never hidden; visible 3 remain ordered by expiry.
        assert.equals("Norm1", labels[1].text)
        assert.equals("Norm2", labels[3].text)
        assert.equals("CritLater", labels[5].text)

        -- When Norm1 expires while LowSoon is still active, LowSoon would promote if unexpired.
        frame:Clear("n1")
        assert.equals("LowSoon", labels[1].text)
        assert.equals("Norm2", labels[3].text)
        assert.equals("CritLater", labels[5].text)
    end)

    it("treats unset priority with voiceCountdown as CRITICAL on HUD ties and overflow", function()
        local frame = NewCallout()
        frame:SetMessage("Normal", { key = "a", duration = 5.0, appendTimer = true })
        frame:SetMessage("VoiceCD", { key = "b", duration = 5.0, appendTimer = true, voiceCountdown = 3 })
        assert.equals("VoiceCD", labels[1].text)
        assert.equals("Normal", labels[3].text)
    end)

    it("Bind forwards entry priority from getEntries", function()
        local entries = {
            { key = "low", text = "Low", expiresAt = 10.0, appendTimer = true, priority = -10 },
            { key = "crit", text = "Crit", expiresAt = 10.2, appendTimer = true, priority = 20 },
        }
        local binding = ns.CalloutMessage.Bind(BindConfig({
            getEntries = function()
                return entries
            end,
        }))
        binding.Update()
        assert.equals("Crit", labels[1].text)
        assert.equals("Low", labels[3].text)
    end)

    it("upserts a keyed callout without dropping others", function()
        local frame = NewCallout()
        frame:SetMessage("A", { key = "a", duration = 5, appendTimer = true })
        frame:SetMessage("B", { key = "b", duration = 8, appendTimer = true })
        frame:SetMessage("A2", { key = "a", duration = 5, appendTimer = true })
        assert.equals("A2", labels[1].text)
        assert.equals("B", labels[3].text)
    end)

    describe("AuraTrack", function()
        local function SpellFilters(id)
            return { includeSpellIDs = { [id] = true } }
        end

        it("does not create an AuraContainer until an aura slot is registered", function()
            local frame = NewCallout()
            frame:SetMessage("Soak", { duration = 5 })
            assert.equals(0, #createdContainers)
        end)

        it("creates a detached AuraContainer above hostFrame and keeps it shown when host hides", function()
            local parent = FakeFrame("Frame")
            local frame = NewCallout({ parent = parent, wrap = "Go %s now" })
            frame:RegisterAuraSlot({
                key = "venom",
                candidateFilters = SpellFilters(123456),
                message = "Out",
                showIcon = true,
            })

            assert.equals(1, #createdContainers)
            local container = createdContainers[1]
            assert.equals("CustomAuraContainerTemplate", container.template)
            assert.equals("MEDIUM", container.strata)
            assert.equals("BOTTOM", container.anchor.point)
            assert.equals("BOTTOM", container.anchor.relativePoint)
            assert.equals(0, container.anchor.y)
            local auraAnchor = container.anchor.relativeTo
            assert.is_true(container.parent == auraAnchor)
            assert.is_true(auraAnchor ~= frame)
            assert.equals(parent, auraAnchor.parent)
            assert.is_true(auraAnchor.shown)
            assert.is_true(auraAnchor.clipsChildren)
            assert.equals("BOTTOM", container.flowLayout.anchorPoint)
            assert.equals("Vertical", container.flowLayout.axis)
            assert.equals(1, container.flowLayout.growthY)
            assert.equals("CENTER", auraAnchor.anchor.point)
            assert.is_true(auraAnchor.anchor.relativeTo == frame)
            assert.equals("CENTER", auraAnchor.anchor.relativePoint)
            assert.equals(0, auraAnchor.anchor.y)
            assert.equals("player", container.unit)
            assert.is_true(container.shown)

            local slot = container.slots.venom
            assert.equals("HARMFUL", slot.filter)
            assert.equals(1, slot.options.maxFrameCount)
            assert.is_true(slot.options.candidateFilters.includeSpellIDs[123456])
            assert.equals("Expiration", slot.options.sortMethod)
            assert.equals("Normal", slot.options.sortDirection)
            assert.is_nil(slot.button.anchor)
            assert.equals(1, container.updateAllAurasCalls)
            assert.equals(1, #slot.button.durationCalls)
            assert.equals("fake", slot.button.durationCalls[1].options.textFormatter)
            assert.equals(1, #slot.button.pandemicAnimations)
            assert.is_true(slot.button.Icon.shown)
            assert.is_false(slot.button.Border.shown)

            -- Hiding hostFrame (empty normal queue) must not hide the AuraContainer.
            frame:Clear()
            assert.is_false(frame.shown)
            assert.is_true(container.shown)
        end)

        it("uses custom sortMethod and sortDirection when provided on the slot", function()
            local frame = NewCallout()
            frame:RegisterAuraSlot({
                key = "purge",
                candidateFilters = SpellFilters(123456),
                message = "Spread",
                sortMethod = Aura.SORT_METHOD.DEFAULT,
                sortDirection = Aura.SORT_DIRECTION.NORMAL,
            })
            local slot = createdContainers[1].slots.purge
            assert.equals("Default", slot.options.sortMethod)
            assert.equals("Normal", slot.options.sortDirection)
        end)

        it("sizes aura chrome from the known callout string, not FontString metrics", function()
            local innerCreate = ns.Widgets.CreateLabel
            ns.Widgets.CreateLabel = function()
                local label = innerCreate()
                function label:GetStringWidth()
                    return 50000
                end
                return label
            end

            local ok, err = pcall(function()
                local frame = NewCallout()
                frame:RegisterAuraSlot({
                    key = "souls",
                    candidateFilters = SpellFilters(1286837),
                    message = "快去吃魂",
                    showStacks = true,
                    appendTimer = true,
                })
            end)
            ns.Widgets.CreateLabel = innerCreate
            assert.is_true(ok, err)

            local button = createdContainers[1].slots.souls.button
            assert.is_true(type(button.width) == "number")
            -- A 50000px FontString measurement would produce a ~50k-wide button.
            assert.is_true(button.width < 2000)
            assert.is_true(button.width > 200)
        end)

        it("hides the native icon by default and propagates SetAppearance to aura buttons", function()
            local frame = NewCallout()
            frame:RegisterAuraSlot({
                key = "debuff",
                candidateFilters = SpellFilters(222222),
                message = "Move",
            })

            local container = createdContainers[1]
            local button = container.slots.debuff.button
            assert.is_false(button.Icon.shown)

            -- The aura button's messageLabel and timerLabel were created after the 3 regular rows (6 labels).
            local auraMessageLabel = labels[7]
            local auraTimerLabel = labels[8]
            assert.equals("Move", auraMessageLabel.text)
            assert.equals("Fonts\\ARHei.ttf", auraMessageLabel.font.path)
            assert.equals("Fonts\\skurri.ttf", auraTimerLabel.font.path)

            ns.CalloutMessage.SetAppearance({
                scale = 1.5,
                fontPath = "Fonts\\FRIZQT__.TTF",
                fontSize = 44,
                fontColor = { r = 0.2, g = 0.8, b = 0.4 },
            })
            assert.equals(1.5, container.anchor.relativeTo.scale)
            assert.is_nil(container.scale)
            assert.equals("Fonts\\FRIZQT__.TTF", auraMessageLabel.font.path)
            assert.equals(0.2, auraMessageLabel.color.r)
            assert.equals(0.8, auraMessageLabel.color.g)
            assert.equals(44, auraTimerLabel.font.size)
        end)

        it("registers slots idempotently and disables removed slots", function()
            local frame = NewCallout()
            local filtersA = SpellFilters(111)
            frame:RegisterAuraSlot({ key = "a", candidateFilters = filtersA, message = "First" })
            frame:RegisterAuraSlot({ key = "a", candidateFilters = filtersA, message = "Updated" })

            local container = createdContainers[1]
            assert.equals(1, container.addCalls)
            assert.equals("Updated", labels[7].text)

            frame:SetAuraSlots({
                { key = "b", candidateFilters = SpellFilters(222), message = "Second" },
            })
            assert.is_false(container.slotEnabled.a)
            assert.is_true(container.slotEnabled.b)
        end)

        it("skips mutating forbidden aura button widgets when re-registering slots or applying appearance", function()
            local forbiddenObjects = {}
            Aura.CanAccessObject = function(object)
                return type(object) == "table" and not forbiddenObjects[object]
            end

            local frame = NewCallout()
            local filters = SpellFilters(111)
            frame:RegisterAuraSlot({
                key = "gated-slot",
                candidateFilters = filters,
                message = "Spread",
                visible = false,
            })

            local container = createdContainers[1]
            local button = container.slots["gated-slot"].button
            local auraMessageLabel = labels[7]
            local auraTimerLabel = labels[8]

            forbiddenObjects[button] = true
            forbiddenObjects[auraMessageLabel] = true
            forbiddenObjects[auraTimerLabel] = true
            auraMessageLabel.SetFont = function()
                error("Attempt to access forbidden object from code tainted by an AddOn")
            end
            auraTimerLabel.SetFont = function()
                error("Attempt to access forbidden object from code tainted by an AddOn")
            end

            assert.is_true(pcall(function()
                frame:RegisterAuraSlot({
                    key = "gated-slot",
                    candidateFilters = filters,
                    message = "Spread",
                    visible = false,
                })
                frame:ApplyAppearance({
                    fontSize = 48,
                })
            end))
        end)

        it("defers aura slot registration while in combat lockdown and flushes once on combat leave", function()
            local frame = NewCallout()
            Combat.inCombat = true
            frame:RegisterAuraSlot({ key = "deferred", candidateFilters = SpellFilters(333), message = "Run" })
            frame:RegisterAuraSlot({ key = "deferred2", candidateFilters = SpellFilters(444), message = "Stack" })

            assert.equals(0, #createdContainers)
            assert.equals(1, #Combat.leaveCallbacks)

            Combat.FireLeave()
            assert.equals(1, #createdContainers)
            assert.equals(2, createdContainers[1].addCalls)
            assert.equals(0, #Combat.leaveCallbacks)
        end)

        it("switches auraAnchor idempotently between host center and above primary row without re-anchoring AuraContainer", function()
            local frame = NewCallout()
            frame:RegisterAuraSlot({ key = "aura1", candidateFilters = SpellFilters(555), message = "Spread" })

            local container = createdContainers[1]
            local auraAnchor = container.anchor.relativeTo
            assert.equals(1, container.setPointCalls)
            assert.equals("CENTER", auraAnchor.anchor.point)
            assert.is_true(auraAnchor.anchor.relativeTo == frame)

            -- Activating regular queue stacks auraAnchor above the primary row.
            frame:SetMessage("Soak", { duration = 5, appendTimer = true })
            assert.equals("BOTTOM", auraAnchor.anchor.point)
            assert.equals("TOP", auraAnchor.anchor.relativePoint)
            assert.equals(6, auraAnchor.anchor.y)
            assert.is_true(auraAnchor.anchor.relativeTo ~= frame)
            assert.equals(1, container.setPointCalls)

            -- Repeated OnUpdate ticks must not re-anchor auraAnchor.
            local anchorCallsAfterStack = auraAnchor.setPointCalls
            Timer.Advance(1)
            Tick(frame)
            Timer.Advance(1)
            Tick(frame)
            assert.equals(anchorCallsAfterStack, auraAnchor.setPointCalls)

            -- Expiring regular queue returns auraAnchor to hostFrame center.
            Timer.Advance(3)
            assert.is_false(frame.shown)
            assert.equals("CENTER", auraAnchor.anchor.point)
            assert.is_true(auraAnchor.anchor.relativeTo == frame)
            assert.equals("CENTER", auraAnchor.anchor.relativePoint)
            assert.equals(1, container.setPointCalls)

            -- Preview stacks auraAnchor above primary row, and Clear returns it to center.
            frame:ShowPreview("Main", 5, true)
            assert.equals("BOTTOM", auraAnchor.anchor.point)
            assert.equals("TOP", auraAnchor.anchor.relativePoint)
            assert.equals(6, auraAnchor.anchor.y)

            frame:Clear()
            assert.equals("CENTER", auraAnchor.anchor.point)
            assert.is_true(auraAnchor.anchor.relativeTo == frame)
        end)

        it("does not show an aura preview row in Edit Mode even when aura slots are registered", function()
            local frame = NewCallout()
            frame:RegisterAuraSlot({
                key = "aura1",
                candidateFilters = SpellFilters(555),
                message = "Spread",
                showStacks = true,
            })
            local labelCountAfterReg = #labels
            frame:ShowPreview("Main", 5, true)
            assert.equals(labelCountAfterReg, #labels)

            frame:ShowSampledPreview(function()
                return "Sampled", 4
            end)
            assert.equals(labelCountAfterReg, #labels)

            frame:Clear()
            assert.is_false(frame.shown)
        end)

        it("does not bind application count unless showStacks is true", function()
            local frame = NewCallout()
            frame:RegisterAuraSlot({ key = "plain", candidateFilters = SpellFilters(1), message = "Move" })
            local button = createdContainers[1].slots.plain.button
            assert.equals(0, #button.applicationCalls)
            assert.equals(8, #labels)
        end)

        it("binds SetApplicationCount and styles the leading stack label", function()
            local frame = NewCallout()
            frame:RegisterAuraSlot({
                key = "stacks",
                candidateFilters = SpellFilters(42),
                message = "Eat",
                showStacks = true,
            })

            local button = createdContainers[1].slots.stacks.button
            assert.equals(1, #button.applicationCalls)
            local stackLabel = button.applicationCalls[1].label
            assert.equals("fake-x", button.applicationCalls[1].options.formatter)
            assert.is_true(stackLabel == labels[9])
            assert.equals("RIGHT", stackLabel.justifyH)
            assert.equals("MIDDLE", stackLabel.justifyV)
            assert.equals("Fonts\\skurri.ttf", stackLabel.font.path)
            assert.equals(53, stackLabel.font.size)
            assert.equals("THICKOUTLINE", stackLabel.font.flags)
            local mix = 0.55
            assert.equals(0.945 + (1 - 0.945) * mix, stackLabel.color.r)
            assert.equals(0.643 + (1 - 0.643) * mix, stackLabel.color.g)
            assert.equals(0.267 + (1 - 0.267) * mix, stackLabel.color.b)
            assert.equals(1, stackLabel.color.a)
            assert.is_true(stackLabel.anchor.relativeTo == labels[7])
            assert.equals("RIGHT", stackLabel.anchor.point)
            assert.equals("LEFT", stackLabel.anchor.relativePoint)

            ns.CalloutMessage.SetAppearance({
                scale = 1,
                fontPath = "Fonts\\FRIZQT__.TTF",
                fontSize = 44,
                fontColor = { r = 0.2, g = 0.8, b = 0.4 },
            })
            assert.equals("Fonts\\skurri.ttf", stackLabel.font.path)
            assert.equals(53, stackLabel.font.size)
            assert.equals("THICKOUTLINE", stackLabel.font.flags)
            assert.equals(1, #button.applicationCalls)
            assert.equals(0.2 + (1 - 0.2) * mix, stackLabel.color.r)
            assert.equals(0.8 + (1 - 0.8) * mix, stackLabel.color.g)
            assert.equals(0.4 + (1 - 0.4) * mix, stackLabel.color.b)
        end)

        it("overlays stacks on the compact icon instead of taking left text width", function()
            local frame = NewCallout()
            frame:RegisterAuraSlot({
                key = "icon-stacks",
                candidateFilters = SpellFilters(99),
                message = "Eat",
                showIcon = true,
                showStacks = true,
            })

            local button = createdContainers[1].slots["icon-stacks"].button
            local stackLabel = button.applicationCalls[1].label
            assert.is_true(stackLabel.anchor.relativeTo == button.Icon)
            assert.equals("BOTTOMRIGHT", stackLabel.anchor.point)
            assert.equals("BOTTOMRIGHT", stackLabel.anchor.relativePoint)
        end)

        it("Bind syncs auraSlots and getAuraSlots on Create and out-of-combat Update", function()
            local dynamicSlots = {
                { key = "s1", candidateFilters = SpellFilters(777), message = "Soak" },
            }
            local bound = ns.CalloutMessage.Bind(BindConfig({
                getAuraSlots = function()
                    return dynamicSlots
                end,
            }))
            bound.Ensure()
            assert.equals(1, #createdContainers)
            assert.is_true(createdContainers[1].slotEnabled.s1)

            dynamicSlots = {
                { key = "s2", candidateFilters = SpellFilters(888), message = "Dodge" },
            }
            Combat.inCombat = true
            bound.Update()
            assert.is_nil(createdContainers[1].slots.s2)

            Combat.inCombat = false
            bound.Update()
            assert.is_false(createdContainers[1].slotEnabled.s1)
            assert.is_true(createdContainers[1].slotEnabled.s2)
        end)

        it("passes candidateFilters through in array registration order", function()
            local firstFilters = {
                isBossAura = true,
                isBossOrRoleAura = true,
            }
            local secondFilters = SpellFilters(123456)
            local frame = NewCallout()
            frame:SetAuraSlots({
                {
                    key = "precise",
                    candidateFilters = firstFilters,
                    message = "Spread",
                },
                {
                    key = "explicit",
                    candidateFilters = secondFilters,
                    message = "Soak",
                },
            })

            local container = createdContainers[1]
            assert.equals(2, container.addCalls)
            assert.equals("precise", container.addOrder[1])
            assert.equals("explicit", container.addOrder[2])
            assert.equals(firstFilters, container.slots.precise.options.candidateFilters)
            assert.equals(secondFilters, container.slots.explicit.options.candidateFilters)
        end)

        it("rejects slots without candidateFilters", function()
            local frame = NewCallout()
            assert.is_false(pcall(function()
                frame:RegisterAuraSlot({ key = "bad", message = "Nope" })
            end))
            assert.is_false(pcall(function()
                frame:RegisterAuraSlot({ key = "bad-spell-only", spellID = 123456, message = "Nope" })
            end))
        end)

        it("gates slots with boolean visible via unprotected hosts so SetAuraSlotVisible is combat-safe", function()
            local frame = NewCallout()
            frame:RegisterAuraSlot({
                key = "left",
                candidateFilters = SpellFilters(101),
                message = "Front-left",
                visible = false,
            })
            frame:RegisterAuraSlot({
                key = "right",
                candidateFilters = SpellFilters(102),
                message = "Front-right",
                visible = false,
            })

            assert.equals(2, #createdContainers)
            local leftContainer = createdContainers[1]
            local rightContainer = createdContainers[2]
            local leftHost = leftContainer.parent
            local rightHost = rightContainer.parent
            assert.is_true(leftHost ~= rightHost)
            assert.is_true(leftHost.parent == rightHost.parent)
            assert.is_false(leftHost.shown)
            assert.is_false(rightHost.shown)
            assert.is_true(leftContainer.shown)
            assert.is_true(rightContainer.shown)

            -- Toggling visibility during combat only touches the unprotected host frames.
            Combat.inCombat = true
            local leftUpdatesBefore = leftContainer.updateAllAurasCalls
            frame:SetAuraSlotVisible("left", true)
            assert.is_true(leftHost.shown)
            assert.is_false(rightHost.shown)
            assert.equals(leftUpdatesBefore, leftContainer.updateAllAurasCalls)
            assert.equals(0, #Combat.leaveCallbacks)

            frame:SetAuraSlotVisible("left", false)
            frame:SetAuraSlotVisible("right", true)
            assert.is_false(leftHost.shown)
            assert.is_true(rightHost.shown)

            -- Unregistering in combat hides the host immediately and defers container teardown until combat ends.
            frame:UnregisterAuraSlot("right")
            assert.is_false(rightHost.shown)
            assert.is_true(rightContainer.shown)
            assert.equals(1, #Combat.leaveCallbacks)

            Combat.FireLeave()
            assert.is_false(rightContainer.shown)
            assert.is_false(rightContainer.slotEnabled.right)
            assert.is_true(leftContainer.shown)
        end)

        it("unregisters a single slot without disturbing other registered slots", function()
            local frame = NewCallout()
            frame:RegisterAuraSlot({ key = "shared", candidateFilters = SpellFilters(201), message = "Shared" })
            frame:RegisterAuraSlot({
                key = "gated",
                candidateFilters = SpellFilters(202),
                message = "Gated",
                visible = true,
            })

            assert.equals(2, #createdContainers)
            frame:UnregisterAuraSlot("gated")
            assert.is_true(createdContainers[1].shown)
            assert.is_true(createdContainers[1].slotEnabled.shared)
            assert.is_false(createdContainers[2].shown)
            assert.is_false(createdContainers[2].parent.shown)
        end)
    end)

    describe("voiceCountdown", function()
        local function AudioPath(id)
            return "Interface\\AddOns\\NewEraTools\\media\\audio\\zhCN_" .. id .. ".ogg"
        end

        it("plays 3, 2, 1, go at 3.1s, 2.1s, 1.1s, and 0.1s remaining for a 3s countdown", function()
            local frame = NewCallout()
            frame:SetMessage("Move", { duration = 5, appendTimer = true, voiceCountdown = 3 })
            assert.same({}, Sound.played)

            Timer.Advance(1.75) -- 3.25s remaining
            assert.same({}, Sound.played)

            Timer.Advance(0.15) -- 3.1s remaining
            assert.same({ AudioPath("three") }, Sound.played)

            Timer.Advance(1.0) -- 2.1s remaining
            assert.same({ AudioPath("three"), AudioPath("two") }, Sound.played)

            Timer.Advance(1.0) -- 1.1s remaining
            assert.same({ AudioPath("three"), AudioPath("two"), AudioPath("one") }, Sound.played)

            Timer.Advance(0.75) -- 0.35s remaining
            assert.equals(3, #Sound.played)

            Timer.Advance(0.25) -- 0.1s remaining
            assert.same({ AudioPath("three"), AudioPath("two"), AudioPath("one"), AudioPath("go") }, Sound.played)

            Timer.Advance(1.0)
            assert.equals(4, #Sound.played)
        end)

        it("supports 4s and 5s countdown lengths", function()
            local frame = NewCallout()
            frame:SetMessage("Four", { duration = 6, voiceCountdown = 4 })
            Timer.Advance(1.8) -- 4.2s remaining
            assert.same({}, Sound.played)
            Timer.Advance(0.1 + 1e-9) -- 4.1s remaining
            assert.same({ AudioPath("four") }, Sound.played)
            Timer.Advance(4.1)
            assert.same({
                AudioPath("four"),
                AudioPath("three"),
                AudioPath("two"),
                AudioPath("one"),
                AudioPath("go"),
            }, Sound.played)

            Sound.played = {}
            frame:SetMessage("Five", { duration = 5.1, voiceCountdown = 5 })
            -- Exact 5.1s remaining plays "five" immediately.
            assert.same({ AudioPath("five") }, Sound.played)
            Timer.Advance(1.0) -- 4.1s remaining
            assert.same({ AudioPath("five"), AudioPath("four") }, Sound.played)
            Timer.Advance(4.1)
            assert.same({
                AudioPath("five"),
                AudioPath("four"),
                AudioPath("three"),
                AudioPath("two"),
                AudioPath("one"),
                AudioPath("go"),
            }, Sound.played)
        end)

        it("skips past steps when starting mid-countdown and plays exact-boundary cues immediately", function()
            local frame = NewCallout()
            frame:SetMessage("Late", { duration = 2.6, voiceCountdown = 3 })
            assert.same({}, Sound.played)

            Timer.Advance(0.5) -- 2.1s remaining
            assert.same({ AudioPath("two") }, Sound.played)

            Timer.Advance(2.1)
            assert.same({ AudioPath("two"), AudioPath("one"), AudioPath("go") }, Sound.played)
        end)

        it("skips voice countdown when locale audio files do not exist", function()
            Client.locale = "enUS"
            local frame = NewCallout()
            frame:SetMessage("Move", { duration = 5, voiceCountdown = 3 })
            Timer.Advance(6.0)
            assert.same({}, Sound.played)
        end)

        it("rejects countdown lengths other than 3, 4, or 5", function()
            local frame = NewCallout()
            for _, invalid in ipairs({ 0, 2, 6, 3.5, "3", true, false }) do
                assert.is_false(pcall(function()
                    frame:SetMessage("Bad", { duration = 5, voiceCountdown = invalid })
                end))
            end
        end)

        it("cancels pending countdown timers on Clear and Clear(key) without affecting other keys", function()
            local frame = NewCallout()
            frame:SetMessage("A", { key = "a", duration = 5, voiceCountdown = 3 })
            frame:SetMessage("B", { key = "b", duration = 5, voiceCountdown = 3 })

            Timer.Advance(1.9) -- 3.1s remaining: both play "three"
            assert.equals(2, #Sound.played)

            frame:Clear("a")
            Timer.Advance(1.0) -- 2.1s remaining: only B plays "two"
            assert.equals(3, #Sound.played)
            assert.equals(AudioPath("two"), Sound.played[3])

            frame:Clear()
            Timer.Advance(3.0) -- B cancelled too; no further cues
            assert.equals(3, #Sound.played)
        end)

        it("does not replay or duplicate cues on repeated SetMessage with the same expiresAt", function()
            local frame = NewCallout()
            local expiresAt = Timer.GetTime() + 3.1
            frame:SetMessage("Hold", { key = "a", expiresAt = expiresAt, voiceCountdown = 3 })
            assert.same({ AudioPath("three") }, Sound.played)

            -- Repeated update (as Bind does when another entry changes) must not replay "three".
            frame:SetMessage("Hold", { key = "a", expiresAt = expiresAt, voiceCountdown = 3 })
            assert.same({ AudioPath("three") }, Sound.played)

            Timer.Advance(3.1)
            assert.same({ AudioPath("three"), AudioPath("two"), AudioPath("one"), AudioPath("go") }, Sound.played)
        end)

        it("reschedules or cancels when an entry is upserted with a new expiresAt or voiceCountdown = nil", function()
            local frame = NewCallout()
            frame:SetMessage("A", { key = "a", duration = 5, voiceCountdown = 3 })
            Timer.Advance(1.0) -- 4.0s left, nothing played

            -- Disable countdown on upsert.
            frame:SetMessage("A", { key = "a", duration = 4 })
            Timer.Advance(5.0)
            assert.same({}, Sound.played)

            -- Replace with a new expiry before old cues fire.
            frame:SetMessage("B", { key = "b", duration = 4, voiceCountdown = 3 })
            Timer.Advance(0.5)
            frame:SetMessage("B", { key = "b", duration = 6, voiceCountdown = 3 })
            Timer.Advance(2.0) -- old expiry would have been at 1.5s remaining, new is at 4.0s remaining
            assert.same({}, Sound.played)
            Timer.Advance(0.9) -- new is at 3.1s remaining
            assert.same({ AudioPath("three") }, Sound.played)
        end)

        it("forwards voiceCountdown through CalloutMessage.Bind in keyed and single-entry modes", function()
            local entries = {
                { key = "soak", text = "Soak", expiresAt = 5, appendTimer = true, voiceCountdown = 3 },
            }
            local binding = ns.CalloutMessage.Bind(BindConfig({
                getEntries = function()
                    return entries
                end,
            }))
            binding.Update()
            -- Repeated Update must not duplicate cues.
            binding.Update()
            Timer.Advance(5.0)
            assert.same({ AudioPath("three"), AudioPath("two"), AudioPath("one"), AudioPath("go") }, Sound.played)

            Sound.played = {}
            local singleExpires = Timer.GetTime() + 4
            local singleBinding = ns.CalloutMessage.Bind(BindConfig({
                getText = function()
                    return "Single"
                end,
                getExpiresAt = function()
                    return singleExpires
                end,
                getVoiceCountdown = function()
                    return 3
                end,
            }))
            singleBinding.Update()
            singleBinding.Update()
            Timer.Advance(4.0)
            assert.same({ AudioPath("three"), AudioPath("two"), AudioPath("one"), AudioPath("go") }, Sound.played)
        end)
    end)

    describe("conditional overlay", function()
        it("applies mutually exclusive SetAlphaFromBoolean and resets alpha on clear or expiry", function()
            local frame = NewCallout()
            local secretBool = setmetatable({}, {
                __eq = function()
                    error("secret compared")
                end,
            })

            -- Regular row sits inside regularContainer (row1.frame.parent).
            frame:SetMessage("Damage Amp", { key = "amp", duration = 20, appendTimer = true })
            local regularContainer = labels[1].parent.parent

            frame:SetConditionalOverlay("Kick 1!", {
                key = "kick",
                duration = 2.5,
                appendTimer = true,
                hideWhen = secretBool,
            })
            local overlayMessageLabel = labels[7]
            local overlayRowFrame = overlayMessageLabel.parent

            assert.is_true(frame:IsShown())
            assert.is_true(overlayRowFrame:IsShown())
            assert.equals("Kick 1!", overlayMessageLabel.text)
            assert.equals("Damage Amp", messageLabel.text)
            assert.same({ flag = secretBool, ifTrue = 0, ifFalse = 1 }, overlayRowFrame.alphaFromBoolean)
            assert.same({ flag = secretBool, ifTrue = 1, ifFalse = 0 }, regularContainer.alphaFromBoolean)

            -- Clearing overlay restores both alphas to 1 and keeps regular message visible.
            frame:ClearConditionalOverlay()
            assert.is_false(overlayRowFrame:IsShown())
            assert.equals(1, regularContainer.alpha)
            assert.equals(1, overlayRowFrame.alpha)
            assert.is_true(frame:IsShown())
            assert.equals("Damage Amp", messageLabel.text)

            -- Overlay works alone when no regular entries exist, and hides host on expiry.
            frame:ClearRegular()
            assert.is_false(frame:IsShown())
            frame:SetConditionalOverlay("Kick 2!", { key = "kick", duration = 2.5, appendTimer = true })
            assert.is_true(frame:IsShown())
            assert.is_true(overlayRowFrame:IsShown())
            assert.equals(0, regularContainer.alpha)
            Timer.Advance(2.5)
            assert.is_false(overlayRowFrame:IsShown())
            assert.equals(1, regularContainer.alpha)
            assert.is_false(frame:IsShown())
        end)

        it("syncs getOverlay through CalloutMessage.Bind even when regular entries are empty", function()
            local entries = {}
            local overlay = {
                key = "kick",
                text = "Kick 1!",
                expiresAt = 2.5,
                appendTimer = true,
                hideWhen = false,
            }
            local binding = ns.CalloutMessage.Bind(BindConfig({
                getEntries = function()
                    return entries
                end,
                getOverlay = function()
                    return overlay
                end,
            }))
            binding.Update()
            local host = binding.Ensure()
            local overlayMessageLabel = labels[7]
            local overlayRowFrame = overlayMessageLabel.parent

            assert.is_true(host:IsShown())
            assert.is_true(overlayRowFrame:IsShown())
            assert.equals("Kick 1!", overlayMessageLabel.text)

            overlay = nil
            binding.Update()
            assert.is_false(overlayRowFrame:IsShown())
            assert.is_false(host:IsShown())
        end)
    end)
end)
