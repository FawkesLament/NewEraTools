-- Ulatek P2.5 8-hit soak timeline binding on the shared HitTimeline widget.
local _, ns = ...
local Internals = ns.Modules.Internals("Ulatek")
local L = ns.L

local Ulatek = ns.Modules.Get("Ulatek")
local SoakTimeline = Internals.SoakTimeline

local LAYOUT_ID = "Ulatek:soakTimeline"
local BAR_WIDTH = 440

---@return table<integer, boolean>|nil
local function PreviewAssignedHits()
    return SoakTimeline.PreviewAssignedHits(Ulatek:GetP25SoakGroup())
end

local binding = ns.HitTimeline.Bind({
    layoutId = LAYOUT_ID,
    label = L.ULATEK_P25_SOAK_TIMELINE,
    name = ns.ADDON_NAME .. "UlatekSoakTimeline",
    barWidth = BAR_WIDTH,
    hitCount = SoakTimeline.HIT_COUNT,
    hitFraction = SoakTimeline.HitFraction,
    duration = SoakTimeline.DURATION,
    isEnabled = function()
        return Ulatek:IsP25SoakReminderEnabled()
    end,
    getPosition = function()
        return Ulatek:GetSoakTimelinePosition()
    end,
    setPosition = function(position)
        Ulatek:SetSoakTimelinePosition(position)
    end,
    getLiveState = SoakTimeline.SequenceState,
    getPreviewState = function(loopElapsed)
        return SoakTimeline.StateAt(loopElapsed, PreviewAssignedHits())
    end,
    beginPreviewClock = SoakTimeline.BeginPreviewClock,
    getPreviewElapsed = SoakTimeline.PreviewElapsed,
    endPreviewClock = SoakTimeline.EndPreviewClock,
})

local SoakTimelineUI = {
    LAYOUT_ID = binding.LAYOUT_ID,
    Ensure = binding.Ensure,
    Update = binding.Update,
    ---@param beginAt number
    ---@param rate number|nil
    ---@param assignedHits table<integer, boolean>|nil
    Start = function(beginAt, rate, assignedHits)
        binding.Start(beginAt, assignedHits, rate)
    end,
    SetAssignedHits = binding.SetAssigned,
    Stop = binding.Stop,
}
Internals.SoakTimelineUI = SoakTimelineUI

Internals.BindSoakTimeline({
    Start = SoakTimelineUI.Start,
    SetAssignedHits = SoakTimelineUI.SetAssignedHits,
    Stop = SoakTimelineUI.Stop,
})
