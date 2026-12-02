-- Shared boss settings page header chrome (role mode label, layout edit, AddonCheck, and custom actions).
local _, ns = ...
local L = ns.L
local Assets = ns.Assets
local Widgets = ns.Widgets

local Colors = Assets.Colors
local Fonts = Assets.Fonts
local Sizes = Assets.Sizes
local Spacing = Assets.Spacing

local BossPanelHeader = {}
ns.BossPanelHeader = BossPanelHeader

---Cached AddonCheckPanel instances keyed by global frame name so rebuilding a page never creates duplicates.
---@type table<string, AddonCheckPanel>
local addonCheckPanels = {}

---@class BossPanelHeaderEditLayoutOptions
---@field label string
---@field scopeId string|nil           -- Default click calls LayoutEditor.BeginScope(scopeId).
---@field onClick fun()|nil            -- Optional override (e.g. Sszorak's combat/enabled checks).

---@class BossPanelHeaderAddonCheckOptions
---@field moduleId string
---@field name string
---@field title string|nil             -- Defaults to L.ADDONCHECK_TITLE.
---@field columns AddonCheckPanelColumn[]
---@field validator fun(config: any, localConfig: any): string[]|nil
---@field rowHeight number|nil
---@field listRows number|nil

---@class BossPanelHeaderExtraAction
---@field create fun(parent: Frame): Frame
---@field isVisible (fun(isCommander: boolean): boolean)|nil  -- Defaults to always visible.

---@class BossPanelHeaderOptions
---@field roleMode boolean|nil                       -- Defaults to true.
---@field editLayout BossPanelHeaderEditLayoutOptions|nil
---@field addonCheck BossPanelHeaderAddonCheckOptions|nil
---@field extraActions BossPanelHeaderExtraAction[]|nil

---@class BossPanelHeader
---@field Update fun(self: BossPanelHeader)          -- Refreshes role label, action visibility/width, and hides AddonCheckPanel when not commander.
---@field HideAddonCheck fun(self: BossPanelHeader)  -- Hides AddonCheckPanel if open.
---@field actionsFrame Frame|nil
---@field roleLabel FontString|nil

---Wraps `text` in the accent color escape so it stands out inside a muted FontString.
---@param text string
---@return string
local function AccentText(text)
    local r, g, b = Widgets.UnpackColor(Colors.MENU_ACCENT)
    return string.format(
        "|cff%02x%02x%02x%s|r",
        math.floor(r * 255 + 0.5),
        math.floor(g * 255 + 0.5),
        math.floor(b * 255 + 0.5),
        text
    )
end

---@param isCommander boolean
---@return string
function BossPanelHeader.FormatRoleMode(isCommander)
    local roleName = isCommander and L.RAID_ROLE_COMMANDER or L.RAID_ROLE_MEMBER
    return string.format(L.RAID_ROLE_MODE, AccentText(roleName))
end

---@param container Frame
---@param options BossPanelHeaderOptions|nil
---@return BossPanelHeader
function BossPanelHeader.Create(container, options)
    options = options or {}

    local addonCheck = options.addonCheck
    ---@type AddonCheckPanel|nil
    local addonCheckPanel

    local function GetAddonCheckPanel()
        if addonCheckPanel then
            return addonCheckPanel
        end
        if addonCheck and addonCheck.name and addonCheckPanels[addonCheck.name] then
            addonCheckPanel = addonCheckPanels[addonCheck.name]
            return addonCheckPanel
        end
        return nil
    end

    local function EnsureAddonCheckPanel()
        local existing = GetAddonCheckPanel()
        if existing then
            return existing
        end
        addonCheckPanel = ns.AddonCheckPanel.Create({
            moduleId = addonCheck.moduleId,
            name = addonCheck.name,
            title = addonCheck.title or L.ADDONCHECK_TITLE,
            columns = addonCheck.columns,
            validator = addonCheck.validator,
            rowHeight = addonCheck.rowHeight,
            listRows = addonCheck.listRows,
        })
        if addonCheck.name then
            addonCheckPanels[addonCheck.name] = addonCheckPanel
        end
        return addonCheckPanel
    end

    local roleLabel
    if options.roleMode ~= false then
        roleLabel = Widgets.CreateLabel(container.header, Fonts.SMALL_MUTED)
        local hit = CreateFrame("Frame", nil, container.header)
        hit:SetPoint("TOPLEFT", roleLabel, "TOPLEFT")
        hit:SetPoint("BOTTOMRIGHT", roleLabel, "BOTTOMRIGHT")
        hit:EnableMouse(true)
        Widgets.AttachTooltip(hit, "ANCHOR_TOP", function(tip)
            tip:SetText(L.RAID_ROLE_MODE_TOOLTIP)
        end)
        roleLabel:SetText(BossPanelHeader.FormatRoleMode(ns.RaidRole.IsCommander()))
        ns.MainPanel.MountPageDescription(container.header, roleLabel)
    end

    local hasExtraActions = type(options.extraActions) == "table" and #options.extraActions > 0
    local hasActions = options.editLayout ~= nil or addonCheck ~= nil or hasExtraActions
    local actionsFrame
    ---@type { frame: Frame, isVisible: (fun(isCommander: boolean): boolean)|nil }[]
    local actions = {}

    if hasActions then
        actionsFrame = CreateFrame("Frame", nil, container.header)
        actionsFrame:SetHeight(Sizes.CONTROL_HEIGHT)

        if options.editLayout then
            local editLayout = options.editLayout
            local onClick = editLayout.onClick
            if not onClick and editLayout.scopeId then
                local scopeId = editLayout.scopeId
                onClick = function()
                    ns.LayoutEditor.BeginScope(scopeId)
                end
            end
            local editButton = Widgets.CreateLayoutEditButton(actionsFrame, editLayout.label, onClick)
            actions[#actions + 1] = {
                frame = editButton,
            }
        end

        if addonCheck then
            local addonCheckButton = Widgets.CreateButton(actionsFrame, L.ADDONCHECK_BUTTON, function()
                if not ns.RaidRole.IsCommander() then
                    return
                end
                EnsureAddonCheckPanel():Show()
            end, "secondary")
            Widgets.AttachTooltip(addonCheckButton, "ANCHOR_TOP", function(tooltip)
                tooltip:SetText(L.ADDONCHECK_BUTTON_TOOLTIP)
            end)
            actions[#actions + 1] = {
                frame = addonCheckButton,
                isVisible = function(isCommander)
                    return isCommander
                end,
            }
        end

        if hasExtraActions then
            for i = 1, #options.extraActions do
                local extra = options.extraActions[i]
                local frame = extra.create(actionsFrame)
                actions[#actions + 1] = {
                    frame = frame,
                    isVisible = extra.isVisible,
                }
            end
        end

        function actionsFrame:SetEnabled(isEnabled)
            for i = 1, #actions do
                local actionFrame = actions[i].frame
                if actionFrame.SetEnabled then
                    actionFrame:SetEnabled(isEnabled)
                elseif isEnabled and actionFrame.Enable then
                    actionFrame:Enable()
                elseif not isEnabled and actionFrame.Disable then
                    actionFrame:Disable()
                end
            end
            self:SetAlpha(1)
        end

        container:SetHeaderAction(actionsFrame)
    end

    local function LayoutActions(isCommander)
        if not actionsFrame then
            return
        end
        local previous
        local totalWidth = 0
        for i = 1, #actions do
            local entry = actions[i]
            local visible = entry.isVisible == nil or entry.isVisible(isCommander) == true
            entry.frame:SetShown(visible)
            if visible then
                entry.frame:ClearAllPoints()
                if not previous then
                    entry.frame:SetPoint("RIGHT", actionsFrame, "RIGHT")
                else
                    entry.frame:SetPoint("RIGHT", previous, "LEFT", -Spacing.MEDIUM, 0)
                    totalWidth = totalWidth + Spacing.MEDIUM
                end
                totalWidth = totalWidth + (entry.frame:GetWidth() or 0)
                previous = entry.frame
            end
        end
        actionsFrame:SetWidth(totalWidth)
    end

    ---@type BossPanelHeader
    local header = {
        actionsFrame = actionsFrame,
        roleLabel = roleLabel,
    }

    function header:HideAddonCheck()
        local panel = GetAddonCheckPanel()
        if panel then
            panel:Hide()
        end
    end

    function header:Update()
        local isCommander = ns.RaidRole.IsCommander()
        if roleLabel then
            roleLabel:SetText(BossPanelHeader.FormatRoleMode(isCommander))
        end
        LayoutActions(isCommander)
        if not isCommander then
            self:HideAddonCheck()
        end
    end

    header:Update()
    return header
end
