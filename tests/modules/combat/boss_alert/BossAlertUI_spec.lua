local Loader = require("helpers.loader")

local UI_PATH = "modules/combat/boss_alert/BossAlertUI.lua"
local RAID_HIGHLIGHT_PATHS = {
    "ui/raid_frame_highlight/_FrameTracker.lua",
    "ui/raid_frame_highlight/_AuraRuleManager.lua",
    "ui/raid_frame_highlight/RaidFrameHighlight.lua",
}

local function FakeFrame()
    local frame = {
        scripts = {},
        hooks = {},
        shown = true,
        width = 0,
        height = 0,
        text = "",
        checked = false,
        value = 0,
        enabled = true,
    }
    function frame:SetPoint() end
    function frame:ClearAllPoints() end
    function frame:SetSize(w, h)
        self.width = w or self.width
        self.height = h or self.height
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
    function frame:SetShown(shown)
        self.shown = shown == true
    end
    function frame:Show()
        self.shown = true
    end
    function frame:Hide()
        self.shown = false
        frame:Fire("OnHide")
    end
    function frame:IsVisible()
        return self.shown == true
    end
    function frame:SetEnabled(enabled)
        self.enabled = enabled == true
    end
    function frame:SetHitRectInsets() end
    function frame:SetJustifyH() end
    function frame:SetWordWrap() end
    function frame:GetStringWidth()
        return 40
    end
    function frame:GetTextWidth()
        return #self.text * 6
    end
    function frame:SetText(text)
        self.text = text or ""
    end
    function frame:GetText()
        return self.text
    end
    function frame:SetValue(v)
        self.value = v
    end
    function frame:GetValue()
        return self.value
    end
    function frame:SetChecked(checked)
        self.checked = checked == true
    end
    function frame:GetChecked()
        return self.checked
    end
    function frame:GetParent()
        return self.parent
    end
    function frame:SetScript(event, fn)
        self.scripts[event] = fn
    end
    function frame:HookScript(event, fn)
        self.hooks[event] = self.hooks[event] or {}
        table.insert(self.hooks[event], fn)
    end
    function frame:Fire(event, ...)
        if self.scripts[event] then
            self.scripts[event](self, ...)
        end
        if self.hooks[event] then
            for _, fn in ipairs(self.hooks[event]) do
                fn(self, ...)
            end
        end
    end
    return frame
end

local function FakeRenderer()
    local renderer = {
        active = {},
        applyCalls = {},
        updateCalls = {},
        clearCalls = {},
    }
    function renderer.Apply(frame, style)
        renderer.active[frame] = style
        renderer.applyCalls[#renderer.applyCalls + 1] = { frame = frame, style = style }
    end
    function renderer.UpdateStyle(frame, style)
        if not renderer.active[frame] then
            return
        end
        renderer.active[frame] = style
        renderer.updateCalls[#renderer.updateCalls + 1] = { frame = frame, style = style }
    end
    function renderer.Clear(frame)
        renderer.active[frame] = nil
        renderer.clearCalls[#renderer.clearCalls + 1] = frame
    end
    function renderer.ClearAll()
        for frame in pairs(renderer.active) do
            renderer.active[frame] = nil
        end
    end
    return renderer
end

local function FakeLibGetFrame()
    local lgf = { framesByUnit = {}, callbacks = {}, getUnitFrameCalls = 0, scanCalls = 0 }
    function lgf.GetUnitFrame(unit)
        lgf.getUnitFrameCalls = lgf.getUnitFrameCalls + 1
        return lgf.framesByUnit[unit]
    end
    function lgf.ScanForUnitFrames()
        lgf.scanCalls = lgf.scanCalls + 1
    end
    function lgf.RegisterCallback(owner, event, fn)
        lgf.callbacks[event] = lgf.callbacks[event] or {}
        lgf.callbacks[event][owner] = fn
    end
    return lgf
end

describe("BossAlert UI raid frame highlight", function()
    local savedCreateFrame, savedLibStub, savedPrint
    local ns, BossAlert, Manager, Renderer, LGF
    local sectionDef, mainPanel, contentFrame
    local buttonsByText, textButtons, swatches, sliders, checkboxes, printed, featureSections

    local function SetupRaid(units)
        ns.Api.Group.inRaid = true
        ns.Api.Group.inGroup = true
        ns.Api.Group.numMembers = #units
        ns.Api.Unit.guids = {}
        ns.Api.Unit.exists = {}
        LGF.framesByUnit = {}
        for _, entry in ipairs(units) do
            ns.Api.Unit.guids[entry.unit] = entry.guid
            ns.Api.Unit.exists[entry.unit] = true
            LGF.framesByUnit[entry.unit] = entry.frame
        end
    end

    before_each(function()
        savedCreateFrame = _G.CreateFrame
        savedLibStub = _G.LibStub
        savedPrint = _G.print

        printed = {}
        _G.print = function(msg)
            printed[#printed + 1] = msg
        end
        _G.CreateFrame = function()
            return FakeFrame()
        end

        LGF = FakeLibGetFrame()
        _G.LibStub = function(name)
            if name == "LibGetFrame-1.0" then
                return LGF
            end
            return nil
        end

        ns = Loader.Load()
        Renderer = FakeRenderer()
        ns.FrameHighlight = Renderer
        for _, path in ipairs(RAID_HIGHLIGHT_PATHS) do
            assert(loadfile(path))(Loader.ADDON_NAME, ns)
        end
        Manager = ns.RaidFrameHighlight

        mainPanel = FakeFrame()
        contentFrame = FakeFrame()
        sectionDef = nil
        buttonsByText = {}
        textButtons = {}
        swatches = {}
        sliders = {}
        checkboxes = {}
        featureSections = {}

        ns.MainPanel = {
            RegisterSection = function(_, def)
                sectionDef = def
            end,
            GetFrame = function()
                return mainPanel
            end,
        }
        ns.CalloutMessage = {
            SetAppearance = function() end,
        }
        ns.DebuffMonitor = {
            SetGlobalAppearance = function() end,
        }
        ns.Layout = {
            Stack = function(container)
                return {
                    container = container,
                    AddRow = function()
                        return FakeFrame()
                    end,
                    GetHeight = function()
                        return 100
                    end,
                }
            end,
            SplitRow = function()
                return FakeFrame(), FakeFrame()
            end,
            PlaceSlider = function() end,
            Row = function() end,
        }
        ns.FeatureSection = {
            Create = function(_, opts)
                local section = FakeFrame()
                section.title = opts.title
                section.titleLabel = FakeFrame()
                section.titleLabel.parent = section
                section.content = FakeFrame()
                function section:SetHeaderAction(action)
                    self.headerAction = action
                end
                function section:SetContentHeight() end
                featureSections[#featureSections + 1] = section
                return section
            end,
        }
        ns.Slider = {
            Create = function(_, minValue, maxValue, step, opts)
                local s = FakeFrame()
                s.minValue = minValue
                s.maxValue = maxValue
                s.step = step
                s.options = opts
                sliders[#sliders + 1] = s
                return s
            end,
        }
        ns.Checkbox = {
            Create = function()
                local cb = FakeFrame()
                checkboxes[#checkboxes + 1] = cb
                return cb
            end,
        }
        ns.ColorSwatch = {
            Create = function(_, initialColor, onColorChanged)
                local sw = FakeFrame()
                sw.color = { r = initialColor.r, g = initialColor.g, b = initialColor.b }
                function sw:SetColor(c)
                    self.color = { r = c.r, g = c.g, b = c.b }
                end
                sw.onColorChanged = onColorChanged
                swatches[#swatches + 1] = sw
                return sw
            end,
        }
        ns.Dropdown = {
            CreateFont = function()
                local dd = FakeFrame()
                function dd:SetSelected() end
                function dd:RefreshItems() end
                return dd
            end,
            CreateStatusBarTexture = function()
                local dd = FakeFrame()
                function dd:SetSelected() end
                function dd:RefreshItems() end
                return dd
            end,
        }
        ns.Widgets = {
            CreateLabel = function(_, _, text)
                local label = FakeFrame()
                label:SetText(text or "")
                return label
            end,
            CreateButton = function(_, text, onClick)
                local btn = FakeFrame()
                btn:SetText(text)
                btn.onClick = onClick
                buttonsByText[text] = buttonsByText[text] or {}
                table.insert(buttonsByText[text], btn)
                return btn
            end,
            CreateTextButton = function(_, text, onClick)
                local btn = FakeFrame()
                btn:SetText(text)
                btn.onClick = onClick
                textButtons[#textButtons + 1] = btn
                return btn
            end,
            AttachTooltip = function() end,
        }

        assert(loadfile(UI_PATH))(Loader.ADDON_NAME, ns)
        ns.Modules.Start(ns.Database.Load(nil))
        BossAlert = ns.Modules.Get("BossAlert")
        Manager.SetStyleProvider(function()
            return BossAlert:GetRaidFrameHighlightStyle()
        end)
        BossAlert:SetRaidFrameHighlightHandler(Manager.CreateSettingsHandler())
        Manager.WarmUp()
        Manager.RefreshAllStyles()
        assert.is_false(sectionDef == nil)
        sectionDef.build(contentFrame)
    end)

    after_each(function()
        _G.CreateFrame = savedCreateFrame
        _G.LibStub = savedLibStub
        _G.print = savedPrint
    end)

    local function GetHighlightPreviewButton()
        local list = buttonsByText[ns.L.COMMON_PREVIEW]
        return list[#list]
    end

    local function GetHighlightResetButton()
        return textButtons[#textButtons]
    end

    local function GetHighlightColorSwatch()
        return swatches[#swatches]
    end

    local function GetHighlightSection()
        return featureSections[#featureSections]
    end

    it("warms up LibGetFrame on enable and rescans when the panel is shown", function()
        assert.is_true(LGF.getUnitFrameCalls >= 1)
        assert.equals(0, LGF.scanCalls)
        contentFrame:Fire("OnShow")
        assert.equals(1, LGF.scanCalls)
    end)

    it("binds StyleProvider on enable and hot-refreshes active highlights when settings change", function()
        local frame1 = FakeFrame()
        SetupRaid({ { unit = "raid1", guid = "Player-1", frame = frame1 } })
        Manager.HighlightUnit("raid1", "PREVIEW", { priority = 999 })

        assert.equals(3, Renderer.active[frame1].thickness)
        assert.equals(1, Renderer.active[frame1].color.r)
        assert.equals(0.84, Renderer.active[frame1].color.g)

        -- Change preview color via swatch: should update active preview frame live.
        local swatch = GetHighlightColorSwatch()
        swatch.onColorChanged({ r = 0.1, g = 0.9, b = 0.5 })
        assert.equals(0.1, Renderer.active[frame1].color.r)
        assert.equals(0.9, Renderer.active[frame1].color.g)
        assert.equals(0.5, Renderer.active[frame1].color.b)

        -- Change thickness via BossAlert setter: should refresh active frame live.
        BossAlert:SetRaidFrameHighlightThickness(4)
        assert.equals(4, Renderer.active[frame1].thickness)

        -- Reset via header button: restores defaults and refreshes live.
        GetHighlightResetButton().onClick()
        assert.equals(3, Renderer.active[frame1].thickness)
        assert.equals(1, Renderer.active[frame1].color.r)
        assert.equals(0.84, Renderer.active[frame1].color.g)
    end)

    it("refuses to start preview outside a raid and prints a clear hint", function()
        ns.Api.Group.inRaid = false
        local previewBtn = GetHighlightPreviewButton()
        previewBtn.onClick()

        assert.equals(0, Manager.GetActiveCount())
        assert.equals(ns.L.COMMON_PREVIEW, previewBtn:GetText())
        assert.equals(1, #printed)
        assert.is_true(printed[1]:find(ns.L.BOSS_ALERT_RAID_FRAME_HIGHLIGHT_PREVIEW_NOT_IN_RAID, 1, true) ~= nil)
    end)

    it("refuses to start preview when no visible raid frames are detected", function()
        local hiddenFrame = FakeFrame()
        hiddenFrame.shown = false
        SetupRaid({
            { unit = "raid1", guid = "Player-1", frame = hiddenFrame },
            { unit = "raid2", guid = "Player-2", frame = nil },
        })
        local previewBtn = GetHighlightPreviewButton()
        previewBtn.onClick()

        assert.equals(0, Manager.GetActiveCount())
        assert.equals(ns.L.COMMON_PREVIEW, previewBtn:GetText())
        assert.equals(1, #printed)
        assert.is_true(printed[1]:find(ns.L.BOSS_ALERT_RAID_FRAME_HIGHLIGHT_PREVIEW_NO_FRAMES, 1, true) ~= nil)
    end)

    it("highlights 3 to 5 visible raid units on preview and toggles off cleanly", function()
        local units = {}
        for i = 1, 8 do
            local frame = FakeFrame()
            frame.shown = i <= 6
            units[i] = { unit = "raid" .. i, guid = "Player-" .. i, frame = frame }
        end
        SetupRaid(units)

        local previewBtn = GetHighlightPreviewButton()
        previewBtn.onClick()

        local activeCount = Manager.GetActiveCount()
        assert.is_true(activeCount >= 3 and activeCount <= 5)
        assert.equals(ns.L.BOSS_ALERT_RAID_FRAME_HIGHLIGHT_STOP_PREVIEW, previewBtn:GetText())
        assert.is_nil(Renderer.active[units[7].frame])
        assert.is_nil(Renderer.active[units[8].frame])

        -- Toggle off.
        previewBtn.onClick()
        assert.equals(0, Manager.GetActiveCount())
        assert.equals(ns.L.COMMON_PREVIEW, previewBtn:GetText())
    end)

    it("auto-stops preview on combat enter, leaving raid, and panel/card hide", function()
        local units = {}
        for i = 1, 4 do
            units[i] = { unit = "raid" .. i, guid = "Player-" .. i, frame = FakeFrame() }
        end
        SetupRaid(units)
        local previewBtn = GetHighlightPreviewButton()

        -- 1. Combat enter stops preview.
        previewBtn.onClick()
        assert.is_true(Manager.GetActiveCount() >= 3)
        ns.Api.Combat.FireEnter()
        assert.equals(0, Manager.GetActiveCount())
        assert.equals(ns.L.COMMON_PREVIEW, previewBtn:GetText())

        -- 2. Roster change while still in raid keeps preview; leaving raid stops it.
        ns.Api.Combat.FireLeave()
        previewBtn.onClick()
        assert.is_true(Manager.GetActiveCount() >= 3)
        ns.Api.Group.FireRosterChanged()
        assert.is_true(Manager.GetActiveCount() >= 3)
        ns.Api.Group.inRaid = false
        ns.Api.Group.FireRosterChanged()
        assert.equals(0, Manager.GetActiveCount())
        assert.equals(ns.L.COMMON_PREVIEW, previewBtn:GetText())

        -- 3. Hiding main panel stops preview.
        ns.Api.Group.inRaid = true
        previewBtn.onClick()
        assert.is_true(Manager.GetActiveCount() >= 3)
        mainPanel:Hide()
        assert.equals(0, Manager.GetActiveCount())
        assert.equals(ns.L.COMMON_PREVIEW, previewBtn:GetText())

        -- 4. Hiding card stops preview.
        previewBtn.onClick()
        assert.is_true(Manager.GetActiveCount() >= 3)
        GetHighlightSection():Hide()
        assert.equals(0, Manager.GetActiveCount())
        assert.equals(ns.L.COMMON_PREVIEW, previewBtn:GetText())
    end)

    it("degrades safely without errors when no handler is injected", function()
        BossAlert:SetRaidFrameHighlightHandler(nil)
        local previewBtn = GetHighlightPreviewButton()

        previewBtn.onClick()
        BossAlert:SetRaidFrameHighlightThickness(4)
        contentFrame:Fire("OnShow")
        contentFrame:Hide()
        mainPanel:Hide()

        assert.equals(ns.L.COMMON_PREVIEW, previewBtn:GetText())
        assert.equals(0, Manager.GetActiveCount())
    end)
end)
