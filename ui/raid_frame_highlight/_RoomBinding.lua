---Room-scoped RaidFrameHighlight aura rule binding with combat deferral and delayed unbind.
local _, ns = ...

local Combat = ns.Api.Combat
local Instance = ns.Api.Instance
local Internal = ns._RaidFrameHighlightInternal

local DEFAULT_UNBIND_DELAY = 90

---@class RaidFrameHighlightRoomRuleSpec
---@field key string
---@field encounter BossEncounter
---@field difficulties integer[]|nil  Allowed difficultyIDs; nil allows any difficulty.
---@field unbindDelay number|nil  Seconds to defer unbind after leaving room within the same instance (default 90).
---@field isEnabled fun(): boolean
---@field isVisible fun(): boolean
---@field getColor (fun(): { r: number, g: number, b: number }|nil)|nil
---@field buildSlotConfig fun(): table
---@field includeParty boolean|nil  Defaults to false.
---@field priority number|nil
---@field styleOverride table|nil

---@class RaidFrameHighlightRoomRule
---@field Sync fun(self: RaidFrameHighlightRoomRule)
---@field SyncVisibility fun(self: RaidFrameHighlightRoomRule)
---@field Listen fun(self: RaidFrameHighlightRoomRule)
---@field Dispose fun(self: RaidFrameHighlightRoomRule)

local RoomBinding = {}
RoomBinding.DEFAULT_UNBIND_DELAY = DEFAULT_UNBIND_DELAY

---@return table|nil
local function ResolveApi()
    if Internal and Internal.AuraRuleManager then
        return Internal.AuraRuleManager
    end
    return ns.RaidFrameHighlight
end

---Creates a boss-room-scoped declarative aura rule binding on RaidFrameHighlight.
---Handles room/difficulty matching, combat-lockdown bind deferral, in-place color/visibility updates,
---and delayed unbinding when leaving a boss room within the same raid instance.
---@param spec RaidFrameHighlightRoomRuleSpec
---@return RaidFrameHighlightRoomRule
function RoomBinding.Create(spec)
    assert(type(spec) == "table", "RaidFrameHighlight.CreateRoomRule requires a spec table")
    assert(type(spec.key) == "string" and spec.key ~= "", "RaidFrameHighlight.CreateRoomRule requires key")
    assert(type(spec.encounter) == "table", "RaidFrameHighlight.CreateRoomRule requires encounter")
    assert(type(spec.isEnabled) == "function", "RaidFrameHighlight.CreateRoomRule requires isEnabled")
    assert(type(spec.isVisible) == "function", "RaidFrameHighlight.CreateRoomRule requires isVisible")
    assert(type(spec.buildSlotConfig) == "function", "RaidFrameHighlight.CreateRoomRule requires buildSlotConfig")

    local key = spec.key
    local encounter = spec.encounter
    local difficulties = spec.difficulties
    local difficultySet = nil
    if type(difficulties) == "table" and #difficulties > 0 then
        difficultySet = {}
        for index = 1, #difficulties do
            difficultySet[difficulties[index]] = true
        end
    end
    local unbindDelay = spec.unbindDelay == nil and DEFAULT_UNBIND_DELAY or spec.unbindDelay
    local includeParty = spec.includeParty == true

    local disposed = false
    local listening = false
    local pendingBind = false
    ---@type fun()|nil
    local roomUnsub = nil
    ---@type fun()|nil
    local combatLeaveUnsub = nil

    ---@return boolean
    local function IsInSupportedRoom()
        if not difficultySet then
            return encounter:IsInRoom()
        end
        for index = 1, #difficulties do
            if encounter:IsInRoom(difficulties[index]) then
                return true
            end
        end
        return false
    end

    ---@return boolean
    local function IsInSupportedInstance()
        local info = Instance.GetInfo()
        if encounter.instanceID ~= nil and info.instanceID ~= encounter.instanceID then
            return false
        end
        if not difficultySet then
            return true
        end
        return difficultySet[info.difficultyID] == true
    end

    ---@return boolean
    local function ShouldBind()
        return not disposed and spec.isEnabled() == true and IsInSupportedRoom()
    end

    ---@return boolean
    local function IsVisible()
        return not disposed and spec.isEnabled() == true and spec.isVisible() == true
    end

    local function SyncVisibility()
        local api = ResolveApi()
        if not api or type(api.SetAuraRuleVisible) ~= "function" then
            return
        end
        api.SetAuraRuleVisible(key, IsVisible())
    end

    local Sync

    local function EnsureCombatLeaveListener()
        if combatLeaveUnsub or type(Combat.OnLeave) ~= "function" then
            return
        end
        combatLeaveUnsub = Combat.OnLeave(function()
            if pendingBind and not disposed then
                pendingBind = false
                Sync()
            end
        end)
    end

    Sync = function()
        local api = ResolveApi()
        if not api then
            return
        end
        if ShouldBind() then
            if type(api.CancelAuraRuleUnbind) == "function" then
                api.CancelAuraRuleUnbind(key)
            end
            if type(api.HasAuraRule) == "function" and api.HasAuraRule(key) then
                pendingBind = false
                if spec.getColor and type(api.SetAuraRuleColor) == "function" then
                    api.SetAuraRuleColor(key, spec.getColor())
                end
                SyncVisibility()
                return
            end
            if Combat.IsLockedDown() then
                pendingBind = true
                EnsureCombatLeaveListener()
                return
            end
            pendingBind = false
            if type(api.BindAuraRule) == "function" then
                api.BindAuraRule(key, spec.buildSlotConfig(), {
                    color = spec.getColor and spec.getColor() or nil,
                    priority = spec.priority,
                    styleOverride = spec.styleOverride,
                    includeParty = includeParty,
                    visible = IsVisible(),
                })
            end
        else
            pendingBind = false
            if
                type(api.HasAuraRule) == "function"
                and api.HasAuraRule(key)
                and type(api.UnbindAuraRule) == "function"
            then
                if not disposed and spec.isEnabled() == true and unbindDelay > 0 and IsInSupportedInstance() then
                    api.UnbindAuraRule(key, { delay = unbindDelay })
                else
                    api.UnbindAuraRule(key)
                end
            end
        end
    end

    ---@type RaidFrameHighlightRoomRule
    local rule = {}

    function rule:Sync()
        Sync()
        SyncVisibility()
    end

    function rule:SyncVisibility()
        SyncVisibility()
    end

    function rule:Listen()
        if disposed then
            return
        end
        if not listening then
            listening = true
            roomUnsub = encounter:OnRoomChanged(function()
                Sync()
            end)
        end
        Sync()
    end

    function rule:Dispose()
        if disposed then
            return
        end
        disposed = true
        pendingBind = false
        if roomUnsub then
            local unsub = roomUnsub
            roomUnsub = nil
            unsub()
        end
        if combatLeaveUnsub then
            local unsub = combatLeaveUnsub
            combatLeaveUnsub = nil
            unsub()
        end
        local api = ResolveApi()
        if
            api
            and type(api.HasAuraRule) == "function"
            and api.HasAuraRule(key)
            and type(api.UnbindAuraRule) == "function"
        then
            api.UnbindAuraRule(key)
        end
    end

    return rule
end

if Internal then
    Internal.RoomBinding = RoomBinding
end
if ns.RaidFrameHighlight then
    ns.RaidFrameHighlight.CreateRoomRule = RoomBinding.Create
end
