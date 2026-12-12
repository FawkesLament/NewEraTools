local _, ns = ...
local L = ns.L

-- Sidebar groups that feature modules file their sections under. Shared by all features,
-- so the list and its order live here rather than in any one module.
---@type table<string, PanelGroup>
local PanelGroups = {
    COMBAT = { id = "COMBAT", order = 1, title = L.PANEL_GROUP_COMBAT },
    UTILITY_TOOLS = { id = "UTILITY_TOOLS", order = 2, title = L.PANEL_GROUP_UTILITY_TOOLS },
    VENOMOUS_ABYSS = { id = "VENOMOUS_ABYSS", order = 3, title = L.PANEL_GROUP_VENOMOUS_ABYSS },
    RAID_LEADER = { id = "RAID_LEADER", order = 4, title = L.PANEL_GROUP_RAID_LEADER },
    OFF_DUTY = { id = "OFF_DUTY", order = 5, title = L.PANEL_GROUP_OFF_DUTY },
    DEV_TOOLS = { id = "DEV_TOOLS", order = 6, title = L.PANEL_GROUP_DEV_TOOLS, defaultCollapsed = true },
}
ns.PanelGroups = PanelGroups
