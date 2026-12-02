-- Tests for the shared BossPanelHeader component (role mode label, action layout, lazy AddonCheckPanel).
local Loader = require("helpers.loader")

local HEADER_PATH = "ui/BossPanelHeader.lua"

local function FakeFrame(parent, width)
    local frame = {
        parent = parent,
        width = width or 0,
        height = 0,
        shown = true,
        enabled = true,
        alpha = 1,
        points = {},
        text = nil,
        tooltip = nil,
    }
    function frame:SetParent(newParent)
        self.parent = newParent
    end
    function frame:SetWidth(w)
        self.width = w
    end
    function frame:GetWidth()
        return self.width
    end
    function frame:SetHeight(h)
        self.height = h
    end
    function frame:SetSize(w, h)
        self.width = w
        self.height = h
    end
    function frame:ClearAllPoints()
        self.points = {}
    end
    function frame:SetPoint(...)
        self.points[#self.points + 1] = { ... }
    end
    function frame:Show()
        self.shown = true
    end
    function frame:Hide()
        self.shown = false
    end
    function frame:SetShown(shown)
        self.shown = shown == true
    end
    function frame:IsShown()
        return self.shown
    end
    function frame:EnableMouse() end
    function frame:SetEnabled(isEnabled)
        self.enabled = isEnabled == true
    end
    function frame:SetAlpha(alpha)
        self.alpha = alpha
    end
    function frame:SetText(text)
        self.text = text
    end
    function frame:GetText()
        return self.text
    end
    return frame
end

describe("BossPanelHeader", function()
    local ns
    local L
    local Spacing
    local isCommander
    local originalCreateFrame
    local mountedDescriptions
    local beginScopeCalls
    local addonCheckCreateCalls

    local function MakeContainer()
        local container = FakeFrame()
        container.header = FakeFrame(container)
        function container:SetHeaderAction(frame)
            self.headerAction = frame
        end
        return container
    end

    before_each(function()
        originalCreateFrame = CreateFrame
        isCommander = false
        mountedDescriptions = {}
        beginScopeCalls = {}
        addonCheckCreateCalls = {}

        ns = Loader.Load()
        L = ns.L
        Spacing = ns.Assets.Spacing

        CreateFrame = function(_, _, parent)
            return FakeFrame(parent)
        end

        ns.RaidRole = {
            IsCommander = function()
                return isCommander
            end,
        }
        ns.MainPanel = {
            MountPageDescription = function(header, label)
                mountedDescriptions[#mountedDescriptions + 1] = { header = header, label = label }
            end,
        }
        ns.LayoutEditor = {
            BeginScope = function(scopeId)
                beginScopeCalls[#beginScopeCalls + 1] = scopeId
            end,
        }
        ns.Widgets = {
            UnpackColor = function(color)
                return color.r, color.g, color.b, color.a or 1
            end,
            CreateLabel = function(parent)
                return FakeFrame(parent)
            end,
            CreateLayoutEditButton = function(parent, label, onClick)
                local button = FakeFrame(parent, 80)
                button.label = label
                button.onClick = onClick
                return button
            end,
            CreateButton = function(parent, label, onClick, variant)
                local button = FakeFrame(parent, 90)
                button.label = label
                button.onClick = onClick
                button.variant = variant
                return button
            end,
            AttachTooltip = function(frame, anchor, builder)
                frame.tooltip = { anchor = anchor, builder = builder }
            end,
        }
        ns.AddonCheckPanel = {
            Create = function(opts)
                local panel = {
                    opts = opts,
                    shown = false,
                    showCount = 0,
                    hideCount = 0,
                }
                function panel:Show()
                    self.shown = true
                    self.showCount = self.showCount + 1
                end
                function panel:Hide()
                    self.shown = false
                    self.hideCount = self.hideCount + 1
                end
                addonCheckCreateCalls[#addonCheckCreateCalls + 1] = panel
                return panel
            end,
        }

        assert(loadfile(HEADER_PATH))(Loader.ADDON_NAME, ns)
    end)

    after_each(function()
        CreateFrame = originalCreateFrame
    end)

    it("mounts the role mode label by default and updates it when role changes", function()
        local container = MakeContainer()
        local header = ns.BossPanelHeader.Create(container, {})

        assert.is_nil(header.actionsFrame)
        assert.is_nil(container.headerAction)
        assert.equals(1, #mountedDescriptions)
        assert.equals(ns.BossPanelHeader.FormatRoleMode(false), header.roleLabel:GetText())

        isCommander = true
        header:Update()
        assert.equals(ns.BossPanelHeader.FormatRoleMode(true), header.roleLabel:GetText())
    end)

    it("omits the role mode label when roleMode is false", function()
        local container = MakeContainer()
        local header = ns.BossPanelHeader.Create(container, { roleMode = false })

        assert.is_nil(header.roleLabel)
        assert.equals(0, #mountedDescriptions)
    end)

    it("lays out visible actions right-to-left and recalculates width on Update", function()
        local container = MakeContainer()
        local extraVisible = true
        local extraButton
        local header = ns.BossPanelHeader.Create(container, {
            editLayout = {
                label = "Edit",
                scopeId = "test_scope",
            },
            addonCheck = {
                moduleId = "test_mod",
                name = "NewEraToolsTestAddonCheck",
                columns = {},
                validator = function() end,
            },
            extraActions = {
                {
                    create = function(parent)
                        extraButton = FakeFrame(parent, 60)
                        return extraButton
                    end,
                    isVisible = function()
                        return extraVisible
                    end,
                },
            },
        })

        assert.is_true(header.actionsFrame == container.headerAction)
        -- Member mode: editLayout (80) + gap + extraButton (60), addonCheck hidden.
        assert.equals(80 + Spacing.MEDIUM + 60, header.actionsFrame:GetWidth())

        -- Commander mode: editLayout (80) + gap + addonCheck (90) + gap + extraButton (60).
        isCommander = true
        header:Update()
        assert.equals(80 + Spacing.MEDIUM + 90 + Spacing.MEDIUM + 60, header.actionsFrame:GetWidth())

        -- Hide extra action: editLayout (80) + gap + addonCheck (90).
        extraVisible = false
        header:Update()
        assert.is_false(extraButton:IsShown())
        assert.equals(80 + Spacing.MEDIUM + 90, header.actionsFrame:GetWidth())
    end)

    it("forwards SetEnabled to every action button while keeping actionsFrame alpha at 1", function()
        local container = MakeContainer()
        local extraButton
        local header = ns.BossPanelHeader.Create(container, {
            editLayout = { label = "Edit", scopeId = "test_scope" },
            extraActions = {
                {
                    create = function(parent)
                        extraButton = FakeFrame(parent, 50)
                        return extraButton
                    end,
                },
            },
        })

        header.actionsFrame:SetAlpha(0.4)
        header.actionsFrame:SetEnabled(false)
        assert.is_false(extraButton.enabled)
        assert.equals(1, header.actionsFrame.alpha)

        header.actionsFrame:SetEnabled(true)
        assert.is_true(extraButton.enabled)
        assert.equals(1, header.actionsFrame.alpha)
    end)

    it("calls LayoutEditor.BeginScope by default and respects editLayout.onClick override", function()
        local containerA = MakeContainer()
        local createdEditButtons = {}
        local baseCreateEdit = ns.Widgets.CreateLayoutEditButton
        ns.Widgets.CreateLayoutEditButton = function(parent, label, onClick)
            local btn = baseCreateEdit(parent, label, onClick)
            createdEditButtons[#createdEditButtons + 1] = btn
            return btn
        end

        ns.BossPanelHeader.Create(containerA, {
            editLayout = { label = "Edit A", scopeId = "scope_a" },
        })
        createdEditButtons[1].onClick()
        assert.same({ "scope_a" }, beginScopeCalls)

        local customClicks = 0
        local containerB = MakeContainer()
        ns.BossPanelHeader.Create(containerB, {
            editLayout = {
                label = "Edit B",
                scopeId = "scope_b",
                onClick = function()
                    customClicks = customClicks + 1
                end,
            },
        })
        createdEditButtons[2].onClick()
        assert.equals(1, customClicks)
        assert.same({ "scope_a" }, beginScopeCalls)
    end)

    it("lazily creates, caches by name across rebuilds, and hides AddonCheckPanel when not commander", function()
        local addonCheckButtons = {}
        local baseCreateButton = ns.Widgets.CreateButton
        ns.Widgets.CreateButton = function(parent, label, onClick, variant)
            local btn = baseCreateButton(parent, label, onClick, variant)
            addonCheckButtons[#addonCheckButtons + 1] = btn
            return btn
        end

        local opts = {
            addonCheck = {
                moduleId = "sszorak",
                name = "NewEraToolsCachedAddonCheck",
                columns = {},
                validator = function() end,
                rowHeight = 32,
                listRows = 7,
            },
        }

        local header1 = ns.BossPanelHeader.Create(MakeContainer(), opts)
        assert.equals(0, #addonCheckCreateCalls)

        -- Clicking as member does not create or show the panel.
        addonCheckButtons[1].onClick()
        assert.equals(0, #addonCheckCreateCalls)

        -- Clicking as commander creates and shows the panel once.
        isCommander = true
        header1:Update()
        addonCheckButtons[1].onClick()
        assert.equals(1, #addonCheckCreateCalls)
        local panel = addonCheckCreateCalls[1]
        assert.is_true(panel.shown)
        assert.equals(L.ADDONCHECK_TITLE, panel.opts.title)
        assert.equals(32, panel.opts.rowHeight)
        assert.equals(7, panel.opts.listRows)

        -- Rebuilding with the same addonCheck.name reuses the cached panel.
        local header2 = ns.BossPanelHeader.Create(MakeContainer(), opts)
        addonCheckButtons[2].onClick()
        assert.equals(1, #addonCheckCreateCalls)
        assert.equals(2, panel.showCount)

        -- Losing commander role hides the cached panel on Update().
        isCommander = false
        header2:Update()
        assert.is_false(panel.shown)
    end)
end)
