-- Twin Fangs triple-soak timeline binding on the shared HitTimeline widget.
local _, ns = ...
local Internals = ns.Modules.Internals("TwinFangs")
local L = ns.L

local TwinFangs = ns.Modules.Get("TwinFangs")
local SoakTimeline = Internals.SoakTimeline

local LAYOUT_ID = "TwinFangs:soakTimeline"
local BAR_WIDTH = 220

---@return integer|nil
local function PreviewAssignedHit()
    return SoakTimeline.AssignedHitForGroup(TwinFangs:GetSoakGroup())
end

local binding = ns.HitTimeline.Bind({
    layoutId = LAYOUT_ID,
    label = L.TWIN_FANGS_SOAK_TIMELINE,
    name = ns.ADDON_NAME .. "TwinFangsSoakTimeline",
    barWidth = BAR_WIDTH,
    hitCount = SoakTimeline.HIT_COUNT,
    hitFraction = SoakTimeline.HitFraction,
    duration = SoakTimeline.DURATION,
    isEnabled = function()
        return TwinFangs:IsSoakReminderEnabled() and TwinFangs:IsSoakTimelineEnabled()
    end,
    getPosition = function()
        return TwinFangs:GetSoakTimelinePosition()
    end,
    setPosition = function(position)
        TwinFangs:SetSoakTimelinePosition(position)
    end,
    getLiveState = SoakTimeline.SequenceState,
    getPreviewState = function(loopElapsed)
        return SoakTimeline.StateAt(loopElapsed, PreviewAssignedHit())
    end,
    beginPreviewClock = SoakTimeline.BeginPreviewClock,
    getPreviewElapsed = SoakTimeline.PreviewElapsed,
    endPreviewClock = SoakTimeline.EndPreviewClock,
})

Internals.SoakTimelineUI = {
    LAYOUT_ID = binding.LAYOUT_ID,
    Ensure = binding.Ensure,
    Update = binding.Update,
}

---@param beginAt number
---@param assignedHit integer|nil
function TwinFangs:StartSoakTimeline(beginAt, assignedHit)
    binding.Start(beginAt, assignedHit or PreviewAssignedHit())
end

function TwinFangs:StopSoakTimeline()
    binding.Stop()
end
