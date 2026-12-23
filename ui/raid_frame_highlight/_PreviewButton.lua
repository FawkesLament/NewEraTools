---Shared preview button controller for RaidFrameHighlight settings sections with optional color override.
local _, ns = ...

local Internal = ns._RaidFrameHighlightInternal
local FrameTracker = Internal.FrameTracker
local L = ns.L
local Util = ns.Util
local Theme = ns.Theme
local Widgets = ns.Widgets

local PreviewButton = {}

---@class RaidFrameHighlightPreviewButtonOptions
---@field getColor (fun(): { r: number, g: number, b: number }|nil)|nil  Returns an override color, or nil to use the global default.
---@field isEnabled (fun(): boolean)|nil  Optional gate; clicks are ignored when this returns false.
---@field onResized (fun(button: RaidFrameHighlightPreviewButton))|nil  Called after the button text/width updates.
---@field stopOnHide Frame[]|nil  Frames whose OnHide stops this button's preview; OnShow on the first frame warms up LibGetFrame.

---@class RaidFrameHighlightPreviewButton: Button
---@field IsPreviewing fun(self: RaidFrameHighlightPreviewButton): boolean
---@field StopPreview fun(self: RaidFrameHighlightPreviewButton)
---@field UpdatePreviewColor fun(self: RaidFrameHighlightPreviewButton)
---@field SyncPreviewText fun(self: RaidFrameHighlightPreviewButton)

---Creates a preview toggle button matching BossAlert's raid-frame highlight preview behavior.
---@param parent Frame
---@param options RaidFrameHighlightPreviewButtonOptions|nil
---@return RaidFrameHighlightPreviewButton
function PreviewButton.Create(parent, options)
    options = type(options) == "table" and options or {}
    local Sizes = Theme.Sizes
    local owner = {}
    local button

    local function ResolveColor()
        if type(options.getColor) == "function" then
            return options.getColor()
        end
        return nil
    end

    local function SyncText()
        local active = FrameTracker.IsPreviewing(owner)
        button:SetText(active and L.COMMON_END_PREVIEW or L.COMMON_PREVIEW)
        button:SetSize(
            math.max(button:GetTextWidth() + Sizes.BUTTON_TEXT_PADDING, Sizes.BUTTON_MIN_WIDTH),
            Sizes.CONTROL_HEIGHT
        )
        if type(options.onResized) == "function" then
            options.onResized(button)
        end
    end

    button = Widgets.CreateButton(parent, L.COMMON_PREVIEW, function()
        if type(options.isEnabled) == "function" and not options.isEnabled() then
            return
        end
        local _, errorMessage = FrameTracker.TogglePreview({
            color = ResolveColor(),
            owner = owner,
        })
        if errorMessage then
            Util.Print(errorMessage)
        end
        SyncText()
    end) --[[@as RaidFrameHighlightPreviewButton]]

    if Widgets.AttachTooltip then
        Widgets.AttachTooltip(button, "ANCHOR_TOP", function(tooltip)
            tooltip:SetText(L.BOSS_ALERT_RAID_FRAME_HIGHLIGHT_PREVIEW_TOOLTIP)
        end)
    end

    function button:IsPreviewing()
        return FrameTracker.IsPreviewing(owner)
    end

    function button:StopPreview()
        FrameTracker.StopPreview(owner)
        SyncText()
    end

    function button:UpdatePreviewColor()
        FrameTracker.UpdatePreviewColor(ResolveColor(), owner)
    end

    function button:SyncPreviewText()
        SyncText()
    end

    FrameTracker.AddPreviewStateListener(SyncText)

    if type(options.stopOnHide) == "table" then
        local first = options.stopOnHide[1]
        if first and first.HookScript then
            first:HookScript("OnShow", function()
                FrameTracker.WarmUp()
            end)
            if first.IsShown and first:IsShown() then
                FrameTracker.WarmUp()
            end
        end
        for i = 1, #options.stopOnHide do
            local frame = options.stopOnHide[i]
            if frame and frame.HookScript then
                frame:HookScript("OnHide", function()
                    button:StopPreview()
                end)
            end
        end
    end

    SyncText()
    return button
end

Internal.PreviewButton = PreviewButton
