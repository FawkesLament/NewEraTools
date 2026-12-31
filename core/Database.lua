local _, ns = ...

local Database = {}
ns.Database = Database

local SCHEMA_VERSION = 36
-- SavedVariables at or below this version skip retired 7–12 transforms and continue from 13.
local MIN_MIGRATED_VERSION = 12

-- migrations[n] upgrades saved data from version n - 1 to version n, in place.
local migrations = {}

-- Coiled Altar mechanic reminders are always on; drop the leftover section toggle.
migrations[13] = function(saved)
    local modules = saved.modules
    local settings = type(modules) == "table" and modules.CoiledAltar or nil
    local reminder = type(settings) == "table" and settings.mechanicReminder or nil
    if type(reminder) == "table" then
        reminder.enabled = nil
    end
end

-- Boss Alert fontSize used to size the alert body; the countdown was 1.2x that. Store countdown size.
migrations[14] = function(saved)
    local modules = saved.modules
    local settings = type(modules) == "table" and modules.BossAlert or nil
    local callout = type(settings) == "table" and settings.callout or nil
    if type(callout) ~= "table" then
        return
    end
    local size = tonumber(callout.fontSize)
    if not size then
        return
    end
    callout.fontSize = math.floor(size * 1.2 + 0.5)
end

local function RenameCalloutKey(callout, from, to)
    if callout[to] == nil and callout[from] ~= nil then
        callout[to] = callout[from]
    end
    callout[from] = nil
end

-- Boss Alert callout keys: alert body face/color vs countdown size.
migrations[15] = function(saved)
    local modules = saved.modules
    local settings = type(modules) == "table" and modules.BossAlert or nil
    local callout = type(settings) == "table" and settings.callout or nil
    if type(callout) ~= "table" then
        return
    end
    RenameCalloutKey(callout, "font", "alertFont")
    RenameCalloutKey(callout, "fontSize", "countdownFontSize")
    RenameCalloutKey(callout, "fontColor", "alertFontColor")
end

local function ChainHasEntries(chain)
    if type(chain) ~= "table" then
        return false
    end
    for index = 1, 6 do
        local slot = chain[index]
        if type(slot) == "table" and (slot.type == "player" or slot.type == "text") then
            return true
        end
    end
    return false
end

-- Coiled Altar now has 1 unmarked shadow per wave: keep the single rotation in RANGED with markedChain = MELEE
-- so v1 Sync payloads remain compatible with older clients.
migrations[16] = function(saved)
    local modules = saved.modules
    local settings = type(modules) == "table" and modules.CoiledAltar or nil
    if type(settings) ~= "table" then
        return
    end
    local assignments = settings.assignments
    if type(assignments) == "table" then
        local meleeHas = ChainHasEntries(assignments.MELEE)
        local rangedHas = ChainHasEntries(assignments.RANGED)
        if (not rangedHas and meleeHas) or (rangedHas and meleeHas and settings.markedChain == "RANGED") then
            assignments.RANGED = assignments.MELEE
        end
        assignments.MELEE = {}
    end
    settings.markedChain = "MELEE"
end

local function RenameSavedKey(tbl, from, to)
    if tbl[to] == nil and tbl[from] ~= nil then
        tbl[to] = tbl[from]
    end
    tbl[from] = nil
end

-- Twin Fangs venom roster: rowSpacing was row height; columnSpacing was the gap between columns.
migrations[17] = function(saved)
    local modules = saved.modules
    local settings = type(modules) == "table" and modules.TwinFangs or nil
    local roster = type(settings) == "table" and settings.venomRoster or nil
    if type(roster) ~= "table" then
        return
    end
    RenameSavedKey(roster, "rowSpacing", "rowHeight")
    RenameSavedKey(roster, "columnSpacing", "columnGap")
end

-- Ulatek Wretch AoE reminder was stored as addSoak.
migrations[18] = function(saved)
    local modules = saved.modules
    local settings = type(modules) == "table" and modules.Ulatek or nil
    local reminder = type(settings) == "table" and settings.mechanicReminder or nil
    if type(reminder) == "table" then
        RenameSavedKey(reminder, "addSoak", "wretchAoe")
    end
end

-- Ulatek egg-deadline reminder was removed.
migrations[19] = function(saved)
    local modules = saved.modules
    local settings = type(modules) == "table" and modules.Ulatek or nil
    local reminder = type(settings) == "table" and settings.mechanicReminder or nil
    if type(reminder) == "table" then
        reminder.eggDeadline = nil
    end
end

-- Sszorak fight overlay can be hidden independently of auto drop-ball assignment.
migrations[20] = function(saved)
    local modules = saved.modules
    local settings = type(modules) == "table" and modules.Sszorak or nil
    if type(settings) == "table" and settings.minimapEnabled == nil then
        settings.minimapEnabled = true
    end
end

-- The Lost Explorers feed-fish reminder is a page section, not a page-level toggle.
migrations[21] = function(saved)
    local modules = saved.modules
    local settings = type(modules) == "table" and modules.TheLostExplorers or nil
    if type(settings) ~= "table" then
        return
    end
    local feedFish = settings.feedFish
    if type(feedFish) ~= "table" then
        feedFish = {}
        settings.feedFish = feedFish
    end
    if feedFish.enabled == nil and settings.enabled ~= nil then
        feedFish.enabled = settings.enabled == true
    end
    settings.enabled = nil
    if feedFish.feedOrder == nil and type(settings.feedOrder) == "table" then
        feedFish.feedOrder = settings.feedOrder
    end
    settings.feedOrder = nil
end

local DEBUFF_MONITOR_MIGRATION_KEYS = {
    { "rowHeight", "rowHeight" },
    { "rowGap", "rowGap" },
    { "columnGap", "columnGap" },
    { "nameColumnWidth", "nameColumnWidth" },
    { "nameFontSize", "nameFontSize" },
    { "stackFontSize", "valueFontSize" },
    { "barTexture", "barTexture" },
    { "backgroundOpacity", "backgroundOpacity" },
    { "barOpacity", "barOpacity" },
}

-- Shared DebuffMonitor look settings moved from TwinFangs.venomRoster to BossAlert.debuffMonitor.
migrations[22] = function(saved)
    local modules = saved.modules
    local twinFangs = type(modules) == "table" and modules.TwinFangs or nil
    local roster = type(twinFangs) == "table" and twinFangs.venomRoster or nil
    if type(roster) ~= "table" then
        return
    end
    local bossAlert = modules.BossAlert
    if type(bossAlert) ~= "table" then
        bossAlert = {}
        modules.BossAlert = bossAlert
    end
    local monitor = bossAlert.debuffMonitor
    if type(monitor) ~= "table" then
        monitor = {}
        bossAlert.debuffMonitor = monitor
    end
    for _, pair in ipairs(DEBUFF_MONITOR_MIGRATION_KEYS) do
        local from, to = pair[1], pair[2]
        if monitor[to] == nil and roster[from] ~= nil then
            monitor[to] = roster[from]
        end
        roster[from] = nil
    end
end

-- Chore Buddy pet pool expanded from boolean onlyFavorites to petPool ("ALL"|"FAVORITES"|"SPECIFIC").
migrations[23] = function(saved)
    local modules = saved.modules
    local settings = type(modules) == "table" and modules.ChoreBuddy or nil
    if type(settings) ~= "table" then
        return
    end
    if settings.petPool == nil and settings.onlyFavorites ~= nil then
        settings.petPool = settings.onlyFavorites == true and "FAVORITES" or "ALL"
    end
    settings.onlyFavorites = nil
end

-- Rename ChoreBuddy module settings to CompanionPet.
migrations[24] = function(saved)
    local modules = saved.modules
    if type(modules) ~= "table" or type(modules.ChoreBuddy) ~= "table" then
        return
    end
    if modules.CompanionPet == nil then
        modules.CompanionPet = modules.ChoreBuddy
    end
    modules.ChoreBuddy = nil
end

-- AuraTracker: add showBar toggle and per-text color/outline defaults.
migrations[25] = function(saved)
    local modules = saved.modules
    local settings = type(modules) == "table" and modules.AuraTracker or nil
    local trackers = type(settings) == "table" and settings.trackers or nil
    if type(trackers) ~= "table" then
        return
    end
    for _, tracker in ipairs(trackers) do
        if type(tracker) == "table" then
            if tracker.showBar == nil then
                tracker.showBar = true
            end
            if type(tracker.textDisplays) == "table" then
                for _, kind in ipairs({ "duration", "stacks" }) do
                    local display = tracker.textDisplays[kind]
                    if type(display) == "table" then
                        if display.color == nil then
                            display.color = { r = 0.902, g = 0.910, b = 0.922 }
                        end
                        if display.outline == nil then
                            display.outline = "outline"
                        end
                    end
                end
            end
        end
    end
end

-- AuraTracker: replace single spellId with spellIds list.
migrations[26] = function(saved)
    local modules = saved.modules
    local settings = type(modules) == "table" and modules.AuraTracker or nil
    local trackers = type(settings) == "table" and settings.trackers or nil
    if type(trackers) ~= "table" then
        return
    end
    for _, tracker in ipairs(trackers) do
        if type(tracker) == "table" then
            if tracker.spellIds == nil then
                local spellId = tracker.spellId
                if type(spellId) == "number" and spellId > 0 and spellId == math.floor(spellId) then
                    tracker.spellIds = { spellId }
                else
                    tracker.spellIds = {}
                end
            end
            tracker.spellId = nil
        end
    end
end

-- AuraTracker: decouple activation scope into scopeType + independent per-dimension fields.
migrations[27] = function(saved)
    local modules = saved.modules
    local settings = type(modules) == "table" and modules.AuraTracker or nil
    local trackers = type(settings) == "table" and settings.trackers or nil
    if type(trackers) ~= "table" then
        return
    end
    for _, tracker in ipairs(trackers) do
        if type(tracker) == "table" then
            if tracker.scopeType == nil and tracker.activationScope ~= nil then
                local oldScope = tracker.activationScope
                local oldTarget = tracker.activationTarget
                if oldScope == "specialization" or oldScope == "spec" then
                    tracker.scopeType = "spec"
                    if type(oldTarget) == "number" and oldTarget >= 1 and oldTarget == math.floor(oldTarget) then
                        tracker.scopeSpecID = oldTarget
                    end
                elseif oldScope == "class" then
                    tracker.scopeType = "class"
                    if type(oldTarget) == "string" and oldTarget ~= "" then
                        tracker.scopeClassFile = oldTarget
                    end
                elseif oldScope == "role" then
                    tracker.scopeType = "role"
                    if oldTarget == "TANK" or oldTarget == "HEALER" or oldTarget == "DAMAGER" then
                        tracker.scopeRole = oldTarget
                    end
                elseif oldScope == "always" then
                    tracker.scopeType = "always"
                end
            end
            tracker.activationScope = nil
            tracker.activationTarget = nil
        end
    end
end

-- Ulatek damage-amp reminder was stored as vulnerability.
migrations[28] = function(saved)
    local modules = saved.modules
    local settings = type(modules) == "table" and modules.Ulatek or nil
    local reminder = type(settings) == "table" and settings.mechanicReminder or nil
    if type(reminder) == "table" then
        RenameSavedKey(reminder, "vulnerability", "damageAmp")
    end
end

-- Ulatek Bloodlust reminder checkbox was removed; Bloodlust callouts are controlled by damageAmp.
migrations[29] = function(saved)
    local modules = saved.modules
    local settings = type(modules) == "table" and modules.Ulatek or nil
    local reminder = type(settings) == "table" and settings.mechanicReminder or nil
    if type(reminder) == "table" then
        reminder.bloodlust = nil
    end
end

-- CompanionPet split into two independent sub-features: casual companion and utility companion.
migrations[30] = function(saved)
    local modules = saved.modules
    local settings = type(modules) == "table" and modules.CompanionPet or nil
    if type(settings) ~= "table" then
        return
    end
    if settings.enabled ~= nil or settings.enableUtilityPets ~= nil then
        local wasEnabled = settings.enabled == true
        if settings.casualEnabled == nil then
            settings.casualEnabled = wasEnabled
        end
        if settings.utilityEnabled == nil then
            settings.utilityEnabled = wasEnabled and (settings.enableUtilityPets ~= false)
        end
        settings.enabled = nil
        settings.enableUtilityPets = nil
    end
end

-- InterruptClaim: expand boolean clearFocus into 3-state emptyClickAction ("none"|"clear_focus"|"focus_target").
migrations[31] = function(saved)
    local modules = saved.modules
    local settings = type(modules) == "table" and modules.InterruptClaim or nil
    if type(settings) ~= "table" then
        return
    end
    if settings.emptyClickAction == nil and settings.clearFocus ~= nil then
        settings.emptyClickAction = settings.clearFocus == false and "none" or "clear_focus"
    end
    settings.clearFocus = nil
end

-- TacticalNote: migrate per-encounter single string notes[encounterID] into multi-note arrays (Raid/Personal).
migrations[32] = function(saved)
    local modules = saved.modules
    local settings = type(modules) == "table" and modules.TacticalNote or nil
    if type(settings) ~= "table" or type(settings.notes) ~= "table" then
        return
    end
    local encounterIDs = {}
    for encounterID in pairs(settings.notes) do
        if type(encounterID) == "number" then
            encounterIDs[#encounterIDs + 1] = encounterID
        end
    end
    table.sort(encounterIDs)

    local seq = 1
    if type(settings.nextNoteSeq) == "number" and settings.nextNoteSeq >= 1 then
        seq = math.floor(settings.nextNoteSeq)
    end
    local migrated = {}
    for _, encounterID in ipairs(encounterIDs) do
        local value = settings.notes[encounterID]
        if type(value) == "string" then
            if value ~= "" then
                local id = "n" .. tostring(seq)
                seq = seq + 1
                migrated[encounterID] = {
                    {
                        id = id,
                        encounterID = encounterID,
                        kind = "raid",
                        name = "",
                        enabled = true,
                        difficulty = 0,
                        scopeType = "always",
                        text = value,
                    },
                }
            end
        elseif type(value) == "table" then
            migrated[encounterID] = value
        end
    end
    settings.notes = migrated
    settings.nextNoteSeq = seq
end

-- TacticalNote: enforce at-most-one active note per (Boss, Difficulty) for Raid and per (Boss, Difficulty, Spec)
-- for Personal; safely disable legacy non-spec Personal notes (always/role/class) and add master enabled flag.
migrations[33] = function(saved)
    local modules = saved.modules
    local settings = type(modules) == "table" and modules.TacticalNote or nil
    if type(settings) ~= "table" then
        return
    end
    if settings.enabled == nil then
        settings.enabled = true
    end
    if type(settings.notes) ~= "table" then
        return
    end
    for _, bucket in pairs(settings.notes) do
        if type(bucket) == "table" then
            local seenRaidActive = {}
            local seenPersonalActive = {}
            for _, entry in ipairs(bucket) do
                if type(entry) == "table" then
                    local diff = entry.difficulty
                    if diff ~= 14 and diff ~= 15 and diff ~= 16 then
                        diff = 0
                    end
                    if entry.kind == "personal" then
                        local specID = entry.scopeSpecID
                        local validSpec = entry.scopeType == "spec"
                            and type(specID) == "number"
                            and specID >= 1
                            and specID == math.floor(specID)
                        if not validSpec then
                            entry.enabled = false
                        elseif entry.enabled == true then
                            local key = tostring(diff) .. ":" .. tostring(specID)
                            if seenPersonalActive[key] then
                                entry.enabled = false
                            else
                                seenPersonalActive[key] = true
                            end
                        end
                    elseif entry.enabled == true then
                        if seenRaidActive[diff] then
                            entry.enabled = false
                        else
                            seenRaidActive[diff] = true
                        end
                    end
                end
            end
        end
    end
end

-- TacticalNote: add scrolling preview filter and position settings under preview.
migrations[34] = function(saved)
    local modules = saved.modules
    local settings = type(modules) == "table" and modules.TacticalNote or nil
    if type(settings) ~= "table" then
        return
    end
    local preview = settings.preview
    if type(preview) ~= "table" then
        preview = {}
        settings.preview = preview
    end
    if type(preview.maxLines) ~= "number" or preview.maxLines < 1 then
        preview.maxLines = 6
    end
    if preview.onlyMine == nil then
        preview.onlyMine = false
    end
    if type(preview.position) ~= "table" then
        preview.position = {
            point = "CENTER",
            relativePoint = "CENTER",
            x = 360,
            y = 80,
        }
    end
end

-- TacticalNote: add scrolling preview appearance settings and tighten maxLines range to 1..7 (default 5).
migrations[35] = function(saved)
    local modules = saved.modules
    local settings = type(modules) == "table" and modules.TacticalNote or nil
    if type(settings) ~= "table" then
        return
    end
    local preview = settings.preview
    if type(preview) ~= "table" then
        preview = {}
        settings.preview = preview
    end
    if type(preview.maxLines) ~= "number" or preview.maxLines ~= preview.maxLines then
        preview.maxLines = 5
    elseif preview.maxLines < 1 then
        preview.maxLines = 1
    elseif preview.maxLines > 7 then
        preview.maxLines = 7
    else
        preview.maxLines = math.floor(preview.maxLines + 0.5)
    end
    if type(preview.rowWidth) ~= "number" then
        preview.rowWidth = 250
    end
    if type(preview.rowHeight) ~= "number" then
        preview.rowHeight = 23
    end
    if type(preview.fontSize) ~= "number" then
        preview.fontSize = 12
    end
    if type(preview.font) ~= "string" or preview.font == "" then
        preview.font = "default"
    end
    if preview.fontOutline == nil then
        preview.fontOutline = false
    end
    if type(preview.bgOpacity) ~= "number" then
        preview.bgOpacity = 0.82
    end
end

-- TacticalNote: add scrolling preview always-show-in-raid toggle under preview.
migrations[36] = function(saved)
    local modules = saved.modules
    local settings = type(modules) == "table" and modules.TacticalNote or nil
    if type(settings) ~= "table" then
        return
    end
    local preview = settings.preview
    if type(preview) ~= "table" then
        preview = {}
        settings.preview = preview
    end
    if preview.alwaysShowInRaid == nil then
        preview.alwaysShowInRaid = false
    end
end

---Upgrades saved variables to the current schema, creating them if missing.
---@param saved table|nil
---@return table
function Database.Load(saved)
    saved = saved or {}
    local version = saved.schemaVersion or SCHEMA_VERSION
    if version < MIN_MIGRATED_VERSION then
        version = MIN_MIGRATED_VERSION
    end
    for target = version + 1, SCHEMA_VERSION do
        migrations[target](saved)
    end
    saved.schemaVersion = SCHEMA_VERSION
    saved.modules = saved.modules or {}
    saved.ui = type(saved.ui) == "table" and saved.ui or {}
    return saved
end

---Returns the settings table for one module, filling in its defaults.
---@param saved table  Result of Database.Load.
---@param moduleName string
---@param defaults table|nil
---@return table
function Database.GetModuleSettings(saved, moduleName, defaults)
    saved.modules[moduleName] = saved.modules[moduleName] or {}
    local settings = saved.modules[moduleName]
    if defaults then
        ns.Util.ApplyDefaults(settings, defaults)
    end
    return settings
end
