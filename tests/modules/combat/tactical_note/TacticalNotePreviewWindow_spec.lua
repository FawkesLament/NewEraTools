local Loader = require("helpers.loader")

local function MakeFontString()
    local fs = {
        text = "",
        shown = true,
        color = nil,
        wordWrap = true,
        nonSpaceWrap = true,
        maxLines = 0,
        objectType = "FontString",
    }
    function fs:GetObjectType()
        return self.objectType
    end
    function fs:SetFont(path, size, flags)
        self.fontPath = path
        self.fontSize = size
        self.fontFlags = flags
    end
    fs.ClearAllPoints = function() end
    fs.SetPoint = function() end
    fs.SetJustifyH = function() end
    fs.SetJustifyV = function() end
    function fs:SetWordWrap(v)
        self.wordWrap = v
    end
    function fs:SetNonSpaceWrap(v)
        self.nonSpaceWrap = v
    end
    function fs:SetMaxLines(n)
        self.maxLines = n
    end
    fs.SetShadowOffset = function() end
    fs.SetShadowColor = function() end
    function fs:SetTextColor(r, g, b, a)
        self.color = { r = r, g = g, b = b, a = a }
    end
    function fs:SetText(t)
        self.text = t or ""
    end
    function fs:GetText()
        return self.text
    end
    function fs:GetStringWidth()
        return #self.text * 7
    end
    function fs:Show()
        self.shown = true
    end
    function fs:Hide()
        self.shown = false
    end
    function fs:IsShown()
        return self.shown
    end
    return fs
end

local function MakeAnimGroup()
    local group = {
        playing = false,
        playCount = 0,
        stopCount = 0,
        scripts = {},
        anims = {},
    }
    function group:CreateAnimation(kind)
        local anim = { kind = kind, duration = 0, offsetX = 0, offsetY = 0, fromAlpha = 1, toAlpha = 1 }
        anim.SetOrder = function() end
        anim.SetDuration = function(a, d)
            a.duration = d
        end
        anim.SetOffset = function(a, x, y)
            a.offsetX = x
            a.offsetY = y
        end
        anim.SetFromAlpha = function(a, v)
            a.fromAlpha = v
        end
        anim.SetToAlpha = function(a, v)
            a.toAlpha = v
        end
        self.anims[#self.anims + 1] = anim
        return anim
    end
    function group:SetScript(name, fn)
        self.scripts[name] = fn
    end
    function group:Play()
        self.playing = true
        self.playCount = self.playCount + 1
    end
    function group:Stop()
        self.playing = false
        self.stopCount = self.stopCount + 1
    end
    function group:FireFinished()
        self.playing = false
        if self.scripts.OnFinished then
            self.scripts.OnFinished(self)
        end
    end
    return group
end

local function MakeTexture()
    local tex = {
        width = 0,
        height = 0,
        shown = true,
        color = nil,
        animGroups = {},
    }
    tex.SetTexture = function() end
    tex.SetAllPoints = function() end
    tex.ClearAllPoints = function() end
    tex.SetPoint = function() end
    function tex:SetWidth(w)
        self.width = w
    end
    function tex:SetHeight(h)
        self.height = h
    end
    function tex:SetVertexColor(r, g, b, a)
        self.color = { r = r, g = g, b = b, a = a }
    end
    function tex:Show()
        self.shown = true
    end
    function tex:Hide()
        self.shown = false
    end
    function tex:SetShown(v)
        self.shown = v == true
    end
    function tex:IsShown()
        return self.shown
    end
    function tex:CreateAnimationGroup()
        local g = MakeAnimGroup()
        self.animGroups[#self.animGroups + 1] = g
        return g
    end
    return tex
end

local function MakeFrame(frameType, allFrames)
    local frame = {
        frameType = frameType,
        shown = true,
        alpha = 1,
        width = 0,
        height = 0,
        scale = 1,
        mouseEnabled = nil,
        clipsChildren = false,
        scripts = {},
        points = {},
        textures = {},
        fontStrings = {},
        animGroups = {},
        cooldownCalls = 0,
        cooldownClears = 0,
        lastCooldownStart = nil,
        lastCooldownDuration = nil,
        cdRegion = frameType == "Cooldown" and MakeFontString() or nil,
    }
    function frame:EnableMouse(v)
        self.mouseEnabled = v == true
    end
    function frame:SetClipsChildren(v)
        self.clipsChildren = v == true
    end
    function frame:SetSize(w, h)
        self.width = w
        self.height = h
    end
    function frame:SetWidth(w)
        self.width = w
    end
    function frame:SetHeight(h)
        self.height = h
    end
    function frame:GetWidth()
        return self.width
    end
    function frame:GetHeight()
        return self.height
    end
    function frame:SetScale(s)
        self.scale = s
    end
    function frame:GetScale()
        return self.scale
    end
    function frame:SetAlpha(a)
        self.alpha = a
    end
    function frame:GetAlpha()
        return self.alpha
    end
    function frame:SetBackdropBorderColor(r, g, b, a)
        self.borderColor = { r = r, g = g, b = b, a = a }
    end
    function frame:SetPoint(point, relativeTo, relativePoint, x, y)
        self.points[#self.points + 1] = {
            point = point,
            relativeTo = relativeTo,
            relativePoint = relativePoint,
            x = x,
            y = y,
        }
    end
    frame.SetAllPoints = function() end
    function frame:ClearAllPoints()
        self.points = {}
    end
    function frame:Show()
        self.shown = true
    end
    function frame:Hide()
        self.shown = false
    end
    function frame:SetShown(v)
        self.shown = v == true
    end
    function frame:IsShown()
        return self.shown
    end
    function frame:SetScript(name, fn)
        self.scripts[name] = fn
    end
    function frame:CreateTexture()
        local t = MakeTexture()
        self.textures[#self.textures + 1] = t
        return t
    end
    function frame:CreateFontString()
        local fs = MakeFontString()
        self.fontStrings[#self.fontStrings + 1] = fs
        return fs
    end
    function frame:CreateAnimationGroup()
        local g = MakeAnimGroup()
        self.animGroups[#self.animGroups + 1] = g
        return g
    end
    if frameType == "Cooldown" then
        function frame:SetDrawSwipe(v)
            self.drawSwipe = v
        end
        function frame:SetDrawEdge(v)
            self.drawEdge = v
        end
        function frame:SetDrawBling(v)
            self.drawBling = v
        end
        function frame:SetUseCircularEdge(v)
            self.useCircularEdge = v
        end
        function frame:SetHideCountdownNumbers(v)
            self.hideCountdownNumbers = v
        end
        function frame:GetRegions()
            return self.cdRegion
        end
        function frame:SetCooldown(start, duration)
            self.cooldownCalls = self.cooldownCalls + 1
            self.lastCooldownStart = start
            self.lastCooldownDuration = duration
        end
        function frame:Clear()
            self.cooldownClears = self.cooldownClears + 1
        end
    end
    allFrames[#allFrames + 1] = frame
    return frame
end

describe("TacticalNote PreviewWindow", function()
    local ns, PreviewWindow, Timer
    local allFrames, registeredDef, editModeEvents, savedPosition
    local origCreateFrame, origStandardFont

    before_each(function()
        ns = Loader.Load()
        ns.Modules.Start(ns.Database.Load(nil))
        Timer = ns.Api.Timer

        allFrames = {}
        registeredDef = nil
        editModeEvents = {}
        savedPosition = { point = "CENTER", relativePoint = "CENTER", x = 360, y = 80 }

        origCreateFrame = _G.CreateFrame
        origStandardFont = _G.STANDARD_TEXT_FONT
        _G.STANDARD_TEXT_FONT = "Fonts\\FRIZQT__.TTF"
        _G.CreateFrame = function(frameType)
            return MakeFrame(frameType, allFrames)
        end

        ns.FloatingWindow = {
            Create = function()
                local f = MakeFrame("Frame", allFrames)
                f.header = MakeFrame("Frame", allFrames)
                f.shown = false
                return f
            end,
        }
        ns.LayoutEditor = {
            Register = function(def)
                registeredDef = def
            end,
            ApplyPosition = function(frame, pos)
                frame.appliedPosition = pos
            end,
        }
        ns.Widgets = {
            CreateLabel = function(parent, _font, text)
                local fs = parent:CreateFontString()
                fs:SetText(text or "")
                return fs
            end,
        }

        local chunk = assert(loadfile("modules/combat/tactical_note/ui/_PreviewWindow.lua"))
        chunk("NewEraTools", ns)
        PreviewWindow = ns.Modules.Internals("TacticalNote").PreviewWindow
    end)

    after_each(function()
        _G.CreateFrame = origCreateFrame
        _G.STANDARD_TEXT_FONT = origStandardFont
    end)

    local function CreateWindow(overrides)
        overrides = overrides or {}
        return PreviewWindow.Create({
            layoutId = "TacticalNote:preview",
            layoutLabel = "滚动预览窗",
            maxLines = overrides.maxLines or 3,
            isEnabled = function()
                return true
            end,
            getPosition = function()
                return savedPosition
            end,
            setPosition = function(pos)
                savedPosition = pos
            end,
            getDefaultPosition = function()
                return { point = "CENTER", relativePoint = "CENTER", x = 360, y = 80 }
            end,
            buildEditPreviewRows = overrides.buildEditPreviewRows,
            onEditModeChanged = function(editing)
                editModeEvents[#editModeEvents + 1] = editing
            end,
            onStopTest = overrides.onStopTest,
        })
    end

    it("lazily creates click-through frames, registers with LayoutEditor, and never attaches OnUpdate", function()
        local pw = CreateWindow({ maxLines = 3 })
        assert.is_nil(pw:GetFrame())
        assert.is_nil(registeredDef)

        local frame = pw:Ensure()
        assert.is_true(frame ~= nil)
        assert.is_true(registeredDef ~= nil)
        assert.equals("TacticalNote:preview", registeredDef.id)
        assert.is_true(registeredDef.global)
        assert.equals(250, frame:GetWidth())
        assert.equals(3 * 23, frame:GetHeight())

        for _, f in ipairs(allFrames) do
            assert.is_false(f.mouseEnabled == true)
            assert.is_nil(f.scripts.OnUpdate)
        end
    end)

    it("formats >= 60s as m:ss, 10s..59s as whole seconds, < 10s with one decimal place, and NOW on expiry", function()
        local pw = CreateWindow({ maxLines = 2 })
        pw:Ensure()

        -- Find row 1's timeText FontString (the FontString created inside timeSlot, width = 30).
        local timeSlots = {}
        for _, f in ipairs(allFrames) do
            if f.width == 30 and #f.fontStrings == 1 then
                timeSlots[#timeSlots + 1] = f.fontStrings[1]
            end
        end
        assert.equals(2, #timeSlots)
        local timeText1 = timeSlots[1]

        -- At t = 0: event at 65s, lead = 4s, grace = 1.5s -> >= 60s displays m:ss.
        pw:ApplyState({
            mode = "live",
            rows = {
                {
                    key = "raid:1",
                    source = "raid",
                    isMine = true,
                    text = "@all 集合",
                    expiresAt = 65,
                    leadSeconds = 4,
                    graceSeconds = 1.5,
                },
            },
        })
        assert.is_true(pw:IsShown())
        assert.equals("1:05", timeText1:GetText())

        -- At t = 5s (remaining = 60s) -> 1:00; at t = 6s (remaining = 59s) -> 59.
        Timer.Advance(5)
        assert.equals("1:00", timeText1:GetText())
        Timer.Advance(1)
        assert.equals("59", timeText1:GetText())

        -- Advance to t = 55.25s (remaining = 9.75s < 10s) -> switches to 1 decimal place (floored: 9.7).
        Timer.Advance(49.25)
        assert.equals("9.7", timeText1:GetText())

        -- Advance 0.1s (remaining = 9.65s) -> fast 0.1s ticker updates to 9.6.
        Timer.Advance(0.1)
        assert.equals("9.6", timeText1:GetText())

        -- Advance to t = 61s (remaining = 4.0s -> enters imminent, still 1 decimal place).
        Timer.Advance(5.65)
        assert.equals("4.0", timeText1:GetText())

        -- Advance to t = 65s (remaining = 0 -> enters expired, shows NOW).
        Timer.Advance(4.0)
        assert.equals("NOW", timeText1:GetText())
    end)

    it("isolates edit mode from ApplyState/Clear and delegates re-sync via onEditModeChanged(false)", function()
        local pw = CreateWindow({
            maxLines = 2,
            buildEditPreviewRows = function()
                return {
                    {
                        key = "e1",
                        source = "raid",
                        isMine = true,
                        text = "编辑预览1",
                        previewRemaining = 2.5,
                        leadSeconds = 5,
                        graceSeconds = 1.5,
                    },
                    {
                        key = "e2",
                        source = "personal",
                        isMine = true,
                        text = "编辑预览2",
                        previewRemaining = 0,
                        leadSeconds = 5,
                        graceSeconds = 1.5,
                    },
                }
            end,
        })
        pw:Ensure()

        registeredDef.onEditBegin()
        assert.is_true(pw:IsEditing())
        assert.is_true(pw:IsShown())
        assert.same({ true }, editModeEvents)

        -- Clear and ApplyState are no-ops while editing.
        pw:Clear()
        assert.is_true(pw:IsShown())
        pw:ApplyState({
            mode = "live",
            rows = {},
        })
        assert.is_true(pw:IsShown())

        -- SetMaxLines resizes window while editing without throwing.
        pw:SetMaxLines(4)
        assert.equals(4 * 23, pw:GetFrame():GetHeight())

        registeredDef.onEditEnd()
        assert.is_false(pw:IsEditing())
        assert.is_false(pw:IsShown())
        assert.same({ true, false }, editModeEvents)
    end)

    it("handles boundary cases: zero leadSeconds, zero graceSeconds, and already-expired rows", function()
        local pw = CreateWindow({ maxLines = 2 })
        pw:Ensure()

        -- Already past expiresAt + graceSeconds -> window stays hidden.
        Timer.Advance(20)
        pw:ApplyState({
            mode = "test",
            rows = {
                {
                    key = "old:1",
                    source = "raid",
                    isMine = true,
                    text = "已彻底过期",
                    expiresAt = 10,
                    leadSeconds = 5,
                    graceSeconds = 1.5,
                },
            },
        })
        assert.is_false(pw:IsShown())

        -- leadSeconds = 0, graceSeconds = 0: runs upcoming directly to immediate hide at expiresAt.
        pw:ApplyState({
            mode = "live",
            rows = {
                {
                    key = "zero:1",
                    source = "personal",
                    isMine = true,
                    text = "零缓冲",
                    expiresAt = 25,
                    leadSeconds = 0,
                    graceSeconds = 0,
                },
            },
        })
        assert.is_true(pw:IsShown())
        Timer.Advance(5)
        -- Clearing hides cleanly.
        pw:Clear()
        assert.is_false(pw:IsShown())
    end)

    it("applies appearance settings: size, body-only font, shared fontSize/outline, and bgOpacity", function()
        local origResolve = ns.SharedMedia.ResolveFontPath
        ns.SharedMedia.ResolveFontPath = function(fontId)
            if fontId == "CustomBodyFont" then
                return "Fonts\\CUSTOM_BODY.TTF"
            end
            return nil
        end

        local ok, err = pcall(function()
            local pw = CreateWindow({ maxLines = 2 })
            pw:Ensure()
            pw:ApplyState({
                mode = "live",
                rows = {
                    {
                        key = "a:1",
                        source = "raid",
                        isMine = true,
                        text = "团本主行",
                        expiresAt = 20,
                        leadSeconds = 5,
                        graceSeconds = 1.5,
                    },
                    {
                        key = "a:2",
                        source = "raid",
                        isMine = false,
                        text = "非本人行",
                        expiresAt = 25,
                        leadSeconds = 5,
                        graceSeconds = 1.5,
                    },
                },
            })

            pw:SetAppearance({
                rowWidth = 400,
                rowHeight = 30,
                fontSize = 18,
                font = "CustomBodyFont",
                fontOutline = true,
                bgOpacity = 0.5,
            })

            local win = pw:GetFrame()
            assert.equals(400, win:GetWidth())
            assert.equals(60, win:GetHeight())

            local timeLabel, bodyLabel
            for _, f in ipairs(allFrames) do
                for _, fs in ipairs(f.fontStrings) do
                    if fs:GetText() == "团本主行" then
                        bodyLabel = fs
                    elseif fs:GetText() == "20" then
                        timeLabel = fs
                    end
                end
            end
            assert.is_true(bodyLabel ~= nil)
            assert.is_true(timeLabel ~= nil)

            -- Body text uses selected LSM font; countdown stays on DAMAGE_TEXT_FONT/STANDARD_TEXT_FONT.
            assert.equals("Fonts\\CUSTOM_BODY.TTF", bodyLabel.fontPath)
            assert.is_true(timeLabel.fontPath ~= "Fonts\\CUSTOM_BODY.TTF")

            -- Font size and outline apply to both countdown and body text.
            assert.equals(18, bodyLabel.fontSize)
            assert.equals(18, timeLabel.fontSize)
            assert.equals("OUTLINE", bodyLabel.fontFlags)
            assert.equals("OUTLINE", timeLabel.fontFlags)

            -- Background opacity scales proportionally across tiers (raid-mine = 0.5, raid-other = 0.5 * 0.66 / 0.82).
            local row1Bg, row2Bg
            for _, f in ipairs(allFrames) do
                if f:GetHeight() == 30 and #f.textures >= 1 then
                    for _, fs in ipairs(f.fontStrings) do
                        if fs:GetText() == "团本主行" then
                            row1Bg = f.textures[1]
                        elseif fs:GetText() == "非本人行" then
                            row2Bg = f.textures[1]
                        end
                    end
                end
            end
            assert.is_true(row1Bg ~= nil)
            assert.is_true(row2Bg ~= nil)
            assert.is_true(math.abs(row1Bg.color.a - 0.5) < 0.001)
            assert.is_true(math.abs(row2Bg.color.a - (0.5 * 0.66 / 0.82)) < 0.001)
        end)

        ns.SharedMedia.ResolveFontPath = origResolve
        if not ok then
            error(err, 0)
        end
    end)

    it("renders standby mode statically without ticking countdowns and transitions cleanly to live mode", function()
        local pw = CreateWindow({ maxLines = 2 })
        pw:Ensure()

        local timeSlots = {}
        for _, f in ipairs(allFrames) do
            if f.width == 30 and #f.fontStrings == 1 then
                timeSlots[#timeSlots + 1] = f.fontStrings[1]
            end
        end
        local timeText1 = timeSlots[1]

        pw:ApplyState({
            mode = "standby",
            rows = {
                {
                    key = "raid:1",
                    source = "raid",
                    isMine = true,
                    text = "@all 开怪分散",
                    previewRemaining = 12,
                    leadSeconds = 5,
                    graceSeconds = 1.5,
                },
            },
        })
        assert.is_true(pw:IsShown())
        assert.equals("12", timeText1:GetText())

        -- Advancing time in standby mode must not tick down or hide the row.
        Timer.Advance(30)
        assert.is_true(pw:IsShown())
        assert.equals("12", timeText1:GetText())

        -- Transitioning to live mode starts counting down from the new expiresAt.
        pw:ApplyState({
            mode = "live",
            rows = {
                {
                    key = "raid:1",
                    source = "raid",
                    isMine = true,
                    text = "@all 开怪分散",
                    expiresAt = 42,
                    leadSeconds = 5,
                    graceSeconds = 1.5,
                },
            },
        })
        assert.equals("12", timeText1:GetText())
        Timer.Advance(5)
        assert.equals("7.0", timeText1:GetText())
    end)

    it("shows a top-left clickable stop-test button only in test mode and invokes onStopTest", function()
        local stopCount = 0
        local pw = CreateWindow({
            maxLines = 2,
            onStopTest = function()
                stopCount = stopCount + 1
            end,
        })
        local win = pw:Ensure()

        local stopButton
        for _, f in ipairs(allFrames) do
            if f.frameType == "Button" then
                stopButton = f
                break
            end
        end
        assert.is_true(stopButton ~= nil)
        assert.equals(ns.L.TACTICAL_NOTE_BTN_STOP_TEST, stopButton.fontStrings[1]:GetText())
        assert.equals("BOTTOMLEFT", stopButton.points[1].point)
        assert.equals(win, stopButton.points[1].relativeTo)
        assert.equals("TOPLEFT", stopButton.points[1].relativePoint)
        assert.is_false(stopButton:IsShown())
        assert.is_false(stopButton.mouseEnabled)

        pw:ApplyState({
            mode = "test",
            rows = {
                {
                    key = "test:1",
                    source = "raid",
                    isMine = true,
                    text = "@all 测试",
                    expiresAt = 20,
                    leadSeconds = 5,
                    graceSeconds = 1.5,
                },
            },
        })
        assert.is_true(stopButton:IsShown())
        assert.is_true(stopButton.mouseEnabled)

        stopButton.scripts.OnClick(stopButton)
        assert.equals(1, stopCount)

        pw:Clear()
        assert.is_false(stopButton:IsShown())
        assert.is_false(stopButton.mouseEnabled)
    end)
end)
