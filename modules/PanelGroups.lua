local _, ns = ...
local L = ns.L

-- Sidebar groups that feature modules file their sections under. Shared by all features,
-- so the list and its order live here rather than in any one module.
---@type table<string, PanelGroup>
local PanelGroups = {
    COMBAT = { order = 1, title = L.PANEL_GROUP_COMBAT },
    UTILITY_TOOLS = { order = 2, title = L.PANEL_GROUP_UTILITY_TOOLS },
    RAID_LEADER = { order = 3, title = L.PANEL_GROUP_RAID_LEADER },
    VENOMOUS_ABYSS = { order = 4, title = L.PANEL_GROUP_VENOMOUS_ABYSS },
    DEV_TOOLS = { order = 5, title = L.PANEL_GROUP_DEV_TOOLS },
}
ns.PanelGroups = PanelGroups
