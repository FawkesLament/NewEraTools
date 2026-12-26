---Public facade for RaidFrameHighlight combining frame tracking, imperative highlights, preview, and declarative aura rules.
local _, ns = ...

local Internal = ns._RaidFrameHighlightInternal
local FrameTracker = Internal.FrameTracker
local AuraRuleManager = Internal.AuraRuleManager

local RaidFrameHighlight = {}
ns.RaidFrameHighlight = RaidFrameHighlight

RaidFrameHighlight.WarmUp = FrameTracker.WarmUp
RaidFrameHighlight.GetUnitFrame = FrameTracker.GetUnitFrame
RaidFrameHighlight.HighlightUnit = FrameTracker.HighlightUnit
RaidFrameHighlight.ClearUnit = FrameTracker.ClearUnit
RaidFrameHighlight.ClearByKey = FrameTracker.ClearByKey
RaidFrameHighlight.ClearAll = FrameTracker.ClearAll
RaidFrameHighlight.SetBaseStyle = FrameTracker.SetBaseStyle
RaidFrameHighlight.SetStyleProvider = FrameTracker.SetStyleProvider
RaidFrameHighlight.RefreshAllStyles = FrameTracker.RefreshAllStyles
RaidFrameHighlight.GetDefaultColor = FrameTracker.GetDefaultColor
RaidFrameHighlight.GetActiveCount = FrameTracker.GetActiveCount
RaidFrameHighlight.IsPreviewing = FrameTracker.IsPreviewing
RaidFrameHighlight.SetPreviewStateListener = FrameTracker.SetPreviewStateListener
RaidFrameHighlight.AddPreviewStateListener = FrameTracker.AddPreviewStateListener
RaidFrameHighlight.StopPreview = FrameTracker.StopPreview
RaidFrameHighlight.StartPreview = FrameTracker.StartPreview
RaidFrameHighlight.TogglePreview = FrameTracker.TogglePreview
RaidFrameHighlight.UpdatePreviewColor = FrameTracker.UpdatePreviewColor
RaidFrameHighlight.CreateSettingsHandler = FrameTracker.CreateSettingsHandler
if Internal.PreviewButton then
    RaidFrameHighlight.CreatePreviewButton = Internal.PreviewButton.Create
end

RaidFrameHighlight.BindAuraRule = AuraRuleManager.BindAuraRule
RaidFrameHighlight.UnbindAuraRule = AuraRuleManager.UnbindAuraRule
RaidFrameHighlight.CancelAuraRuleUnbind = AuraRuleManager.CancelAuraRuleUnbind
RaidFrameHighlight.ClearAllAuraRules = AuraRuleManager.ClearAllAuraRules
RaidFrameHighlight.HasAuraRule = AuraRuleManager.HasAuraRule
RaidFrameHighlight.SetAuraRuleVisible = AuraRuleManager.SetAuraRuleVisible
RaidFrameHighlight.SetAuraRuleColor = AuraRuleManager.SetAuraRuleColor
if Internal.RoomBinding then
    RaidFrameHighlight.CreateRoomRule = Internal.RoomBinding.Create
end
