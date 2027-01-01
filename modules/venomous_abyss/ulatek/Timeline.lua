local _, ns = ...
local Internals = ns.Modules.Internals("Ulatek")
local Instance = ns.Api.Instance

-- Pull-relative hit times and callout lead times for Ulatek mechanics.

---@alias UlatekMechanicId "causticWaves"|"wretchAoe"|"blockLineP1First"|"blockLineP1Second"|"blockLineP3"|"p2Gateway"|"p25Soak"|"p2PullWarden"|"p2PullLine"|"p2BigEggs"|"p2BigEggsPickup"|"p2BigEggsDeposit"|"p2SerpentInterrupt"|"damageAmpPrepare"|"damageAmp"|"potionPrepare"|"bloodlust"|"p3DestroyPlatform"|"p3SerpentsBite"|"p3SoakPlatform1"|"p3SoakPlatform2"|"p3SoakPlatform4"
---@alias UlatekPadGroupId "wave"|"boss"|"markers"

---@class UlatekPadWindow
---@field group UlatekPadGroupId
---@field openAt number  Pull-elapsed seconds when the group unlocks and fades in.
---@field closeAt number  Pull-elapsed seconds when the group locks and fades out.

---@class UlatekVolatilePurgeWindow
---@field openAt number  Pull-elapsed seconds when the Volatile Purge aura callout activates.
---@field closeAt number  Pull-elapsed seconds when the Volatile Purge aura callout deactivates.

---@class UlatekMechanicTimeline
---@field leadTime number  Seconds before the hit to show the callout.
---@field hits number[]  Pull-elapsed seconds when the mechanic hits.

---@class UlatekTimelineSchedule
---@field causticWaves UlatekMechanicTimeline
---@field wretchAoe UlatekMechanicTimeline
---@field blockLineP1First UlatekMechanicTimeline
---@field blockLineP1Second UlatekMechanicTimeline
---@field blockLineP3 UlatekMechanicTimeline
---@field p2PullWarden UlatekMechanicTimeline
---@field p2PullLine UlatekMechanicTimeline
---@field p2BigEggsPickup UlatekMechanicTimeline
---@field p2BigEggsDeposit UlatekMechanicTimeline
---@field damageAmpPrepare UlatekMechanicTimeline
---@field damageAmp UlatekMechanicTimeline
---@field potionPrepare UlatekMechanicTimeline
---@field bloodlust UlatekMechanicTimeline
---@field p3DestroyPlatform UlatekMechanicTimeline
---@field p3SoakPlatform1 UlatekMechanicTimeline
---@field p3SoakPlatform2 UlatekMechanicTimeline
---@field p3SoakPlatform4 UlatekMechanicTimeline

local CAUSTIC_WAVES = "causticWaves"
local WRETCH_AOE = "wretchAoe"
local BLOCK_LINE_P1_FIRST = "blockLineP1First"
local BLOCK_LINE_P1_SECOND = "blockLineP1Second"
local BLOCK_LINE_P3 = "blockLineP3"
local P2_PULL_WARDEN = "p2PullWarden"
local P2_PULL_LINE = "p2PullLine"
local P2_BIG_EGGS = "p2BigEggs"
local P2_BIG_EGGS_PICKUP = "p2BigEggsPickup"
local P2_BIG_EGGS_DEPOSIT = "p2BigEggsDeposit"
local DAMAGE_AMP_PREPARE = "damageAmpPrepare"
local DAMAGE_AMP = "damageAmp"
local POTION_PREPARE = "potionPrepare"
local BLOODLUST = "bloodlust"
local P3_DESTROY_PLATFORM = "p3DestroyPlatform"
local P3_SERPENTS_BITE = "p3SerpentsBite"
local P3_SOAK_PLATFORM_1 = "p3SoakPlatform1"
local P3_SOAK_PLATFORM_2 = "p3SoakPlatform2"
local P3_SOAK_PLATFORM_4 = "p3SoakPlatform4"
local PAD_WAVE = "wave"
local PAD_BOSS = "boss"
local PAD_MARKERS = "markers"
-- Mythic block-line hits (0:15.1, 1:24.12, 7:23.29); 11s lead.
-- P1 2nd shows "prepare" at -11s and switches to "go" at -6s. Heroic has no hits.
local BLOCK_LINE_P1_FIRST_AT = 15.1
local BLOCK_LINE_P1_SECOND_AT = 84.12
local BLOCK_LINE_P3_AT = 443.29
local BLOCK_LINE_LEAD = 11
local BLOCK_LINE_P1_SECOND_SWITCH_LEAD = 6
-- Mythic P2 warden-pull hit (3:15); 5s lead. Heroic has no hits.
local P2_PULL_WARDEN_AT = 195
local P2_PULL_WARDEN_LEAD = 5
-- Mythic P2 pull-line hit (3:33); 8s lead. Heroic has no hits.
local P2_PULL_LINE_AT = 213
local P2_PULL_LINE_LEAD = 8
-- Mythic P2 big-eggs pickup (4:01 -> 4:16) and deposit (4:16 -> 4:32). Heroic has no hits.
local P2_BIG_EGGS_PICKUP_AT = 256
local P2_BIG_EGGS_PICKUP_LEAD = 15
local P2_BIG_EGGS_DEPOSIT_AT = 272
local P2_BIG_EGGS_DEPOSIT_LEAD = P2_BIG_EGGS_DEPOSIT_AT - P2_BIG_EGGS_PICKUP_AT
-- Damage-amp prepare hits (Heroic: 2:15.5, 4:44.5, 9:33.6; Mythic: 2:25.5, 4:54.5, 9:43.7);
-- actual damage amp is DAMAGE_AMP_LEAD seconds later.
local DAMAGE_AMP_PREPARE_HEROIC_HITS = { 135.5, 284.5, 573.6 }
local DAMAGE_AMP_PREPARE_MYTHIC_HITS = { 145.5, 294.5, 583.7 }
local DAMAGE_AMP_PREPARE_LEAD = 5
local DAMAGE_AMP_LEAD = 20
-- Potion-prepare hits (Heroic 2:05.5 -> 2:15.5, Mythic 4:39.5 -> 4:44.5).
local POTION_PREPARE_HEROIC_AT = 135.5
local POTION_PREPARE_HEROIC_LEAD = 10
local POTION_PREPARE_MYTHIC_AT = 284.5
local POTION_PREPARE_MYTHIC_LEAD = 5
-- Bloodlust-prepare hit (Heroic 1:50.5 -> 1:55.5); 5s lead. Mythic merges Bloodlust into potionPrepare.
local BLOODLUST_HEROIC_AT = 115.5
local BLOODLUST_LEAD = 5
-- Mythic P3 destroy-platform hits (7:20.2, 8:11.1, 9:12.1); 8s lead. Heroic has no hits.
local P3_DESTROY_PLATFORM_MYTHIC_HITS = { 440.2, 491.1, 552.1 }
local P3_DESTROY_PLATFORM_LEAD = 8
-- Mythic P3 platform soak hits (Platform 1: 6:42.1, Platform 2: 7:46.2, Platform 4: 9:30.1); 10s lead. Heroic has no hits.
local P3_SOAK_PLATFORM_1_AT = 402.1
local P3_SOAK_PLATFORM_2_AT = 466.2
local P3_SOAK_PLATFORM_4_AT = 570.1
local P3_SOAK_PLATFORM_LEAD = 10
-- Pull-elapsed seconds when the tail locator stops tracking the boss tail (Mythic 2:23, Heroic 2:13).
local TAIL_LOCATOR_MYTHIC_DURATION = 143
local TAIL_LOCATOR_HEROIC_DURATION = 133

---@param hits number[]
---@param delta number
---@return number[]
local function OffsetHits(hits, delta)
    local offset = {}
    for index = 1, #hits do
        offset[index] = hits[index] + delta
    end
    return offset
end

---@param leadTime number
---@param hits number[]
---@return UlatekMechanicTimeline
local function Mechanic(leadTime, hits)
    return { leadTime = leadTime, hits = hits }
end

---@type UlatekTimelineSchedule
local HEROIC = {
    causticWaves = Mechanic(5, { 48, 100, 416.7, 471.7, 521.7, 566.7 }),
    wretchAoe = Mechanic(8, {}),
    blockLineP1First = Mechanic(BLOCK_LINE_LEAD, {}),
    blockLineP1Second = Mechanic(BLOCK_LINE_LEAD, {}),
    blockLineP3 = Mechanic(BLOCK_LINE_LEAD, {}),
    p2PullWarden = Mechanic(P2_PULL_WARDEN_LEAD, {}),
    p2PullLine = Mechanic(P2_PULL_LINE_LEAD, {}),
    p2BigEggsPickup = Mechanic(P2_BIG_EGGS_PICKUP_LEAD, {}),
    p2BigEggsDeposit = Mechanic(P2_BIG_EGGS_DEPOSIT_LEAD, {}),
    damageAmpPrepare = Mechanic(DAMAGE_AMP_PREPARE_LEAD, DAMAGE_AMP_PREPARE_HEROIC_HITS),
    damageAmp = Mechanic(DAMAGE_AMP_LEAD, OffsetHits(DAMAGE_AMP_PREPARE_HEROIC_HITS, DAMAGE_AMP_LEAD)),
    potionPrepare = Mechanic(POTION_PREPARE_HEROIC_LEAD, { POTION_PREPARE_HEROIC_AT }),
    bloodlust = Mechanic(BLOODLUST_LEAD, { BLOODLUST_HEROIC_AT }),
    p3DestroyPlatform = Mechanic(P3_DESTROY_PLATFORM_LEAD, {}),
    p3SoakPlatform1 = Mechanic(P3_SOAK_PLATFORM_LEAD, {}),
    p3SoakPlatform2 = Mechanic(P3_SOAK_PLATFORM_LEAD, {}),
    p3SoakPlatform4 = Mechanic(P3_SOAK_PLATFORM_LEAD, {}),
}

---@type UlatekTimelineSchedule
local MYTHIC = {
    causticWaves = Mechanic(5, { 56, 113, 426.7, 481.6, 531.7, 575.7 }),
    wretchAoe = Mechanic(8, { 38.4, 70.5, 107.8, 140.3, 464.9, 497 }),
    blockLineP1First = Mechanic(BLOCK_LINE_LEAD, { BLOCK_LINE_P1_FIRST_AT }),
    blockLineP1Second = Mechanic(BLOCK_LINE_LEAD, { BLOCK_LINE_P1_SECOND_AT }),
    blockLineP3 = Mechanic(BLOCK_LINE_LEAD, { BLOCK_LINE_P3_AT }),
    p2PullWarden = Mechanic(P2_PULL_WARDEN_LEAD, { P2_PULL_WARDEN_AT }),
    p2PullLine = Mechanic(P2_PULL_LINE_LEAD, { P2_PULL_LINE_AT }),
    p2BigEggsPickup = Mechanic(P2_BIG_EGGS_PICKUP_LEAD, { P2_BIG_EGGS_PICKUP_AT }),
    p2BigEggsDeposit = Mechanic(P2_BIG_EGGS_DEPOSIT_LEAD, { P2_BIG_EGGS_DEPOSIT_AT }),
    damageAmpPrepare = Mechanic(DAMAGE_AMP_PREPARE_LEAD, DAMAGE_AMP_PREPARE_MYTHIC_HITS),
    damageAmp = Mechanic(DAMAGE_AMP_LEAD, OffsetHits(DAMAGE_AMP_PREPARE_MYTHIC_HITS, DAMAGE_AMP_LEAD)),
    potionPrepare = Mechanic(POTION_PREPARE_MYTHIC_LEAD, { POTION_PREPARE_MYTHIC_AT }),
    bloodlust = Mechanic(BLOODLUST_LEAD, {}),
    p3DestroyPlatform = Mechanic(P3_DESTROY_PLATFORM_LEAD, P3_DESTROY_PLATFORM_MYTHIC_HITS),
    p3SoakPlatform1 = Mechanic(P3_SOAK_PLATFORM_LEAD, { P3_SOAK_PLATFORM_1_AT }),
    p3SoakPlatform2 = Mechanic(P3_SOAK_PLATFORM_LEAD, { P3_SOAK_PLATFORM_2_AT }),
    p3SoakPlatform4 = Mechanic(P3_SOAK_PLATFORM_LEAD, { P3_SOAK_PLATFORM_4_AT }),
}

---@type table<integer, UlatekTimelineSchedule>
local schedules = {
    [Instance.DIFFICULTY_HEROIC_RAID] = HEROIC,
    [Instance.DIFFICULTY_MYTHIC_RAID] = MYTHIC,
}

---@type table<integer, number>
local tailLocatorDurations = {
    [Instance.DIFFICULTY_HEROIC_RAID] = TAIL_LOCATOR_HEROIC_DURATION,
    [Instance.DIFFICULTY_MYTHIC_RAID] = TAIL_LOCATOR_MYTHIC_DURATION,
}

-- P3 Serpent's Bite debuff activation times (from ENCOUNTER_START).
-- Debuff must be soaked within 0..15s, applying a 5s Volatile Purge debuff;
-- Volatile Purge callout windows cover [anchor - 2s, anchor + 23s] and
-- Serpent's Bite raid-frame highlight windows cover [anchor - 2s, anchor + 18s].
local VOLATILE_PURGE_WINDOW_BEFORE = 2
local VOLATILE_PURGE_WINDOW_AFTER = 23
local SERPENTS_BITE_HIGHLIGHT_WINDOW_BEFORE = 2
local SERPENTS_BITE_HIGHLIGHT_WINDOW_AFTER = 18

---@param anchors number[]
---@param before number
---@param after number
---@return UlatekVolatilePurgeWindow[]
local function BuildTimeWindows(anchors, before, after)
    local windows = {}
    for index = 1, #anchors do
        local anchor = anchors[index]
        windows[index] = {
            openAt = anchor - before,
            closeAt = anchor + after,
        }
    end
    return windows
end

local MYTHIC_SERPENTS_BITE_ANCHORS = {
    402.6, -- 6:42.6
    466.6, -- 7:46.6
    570.6, -- 9:30.6
}

local HEROIC_SERPENTS_BITE_ANCHORS = {
    392.7, -- 6:32.7
    463.6, -- 7:43.6
    500.7, -- 8:20.7
    560.7, -- 9:20.7
}

---@type table<integer, UlatekVolatilePurgeWindow[]>
local volatilePurgeCalloutWindows = {
    [Instance.DIFFICULTY_HEROIC_RAID] = BuildTimeWindows(
        HEROIC_SERPENTS_BITE_ANCHORS,
        VOLATILE_PURGE_WINDOW_BEFORE,
        VOLATILE_PURGE_WINDOW_AFTER
    ),
    [Instance.DIFFICULTY_MYTHIC_RAID] = BuildTimeWindows(
        MYTHIC_SERPENTS_BITE_ANCHORS,
        VOLATILE_PURGE_WINDOW_BEFORE,
        VOLATILE_PURGE_WINDOW_AFTER
    ),
}

---@type table<integer, UlatekVolatilePurgeWindow[]>
local serpentsBiteHighlightWindows = {
    [Instance.DIFFICULTY_HEROIC_RAID] = BuildTimeWindows(
        HEROIC_SERPENTS_BITE_ANCHORS,
        SERPENTS_BITE_HIGHLIGHT_WINDOW_BEFORE,
        SERPENTS_BITE_HIGHLIGHT_WINDOW_AFTER
    ),
    [Instance.DIFFICULTY_MYTHIC_RAID] = BuildTimeWindows(
        MYTHIC_SERPENTS_BITE_ANCHORS,
        SERPENTS_BITE_HIGHLIGHT_WINDOW_BEFORE,
        SERPENTS_BITE_HIGHLIGHT_WINDOW_AFTER
    ),
}

-- Mythic tactical-pad click windows, from ENCOUNTER_START.
---@type UlatekPadWindow[]
local MYTHIC_PAD_WINDOWS = {
    { group = PAD_WAVE, openAt = 50, closeAt = 62 },
    { group = PAD_BOSS, openAt = 73.4, closeAt = 85.4 },
    { group = PAD_WAVE, openAt = 107, closeAt = 119 },
    { group = PAD_MARKERS, openAt = 325, closeAt = 340 },
}

---@class UlatekTimeline
local Timeline = {
    CAUSTIC_WAVES = CAUSTIC_WAVES,
    WRETCH_AOE = WRETCH_AOE,
    BLOCK_LINE_P1_FIRST = BLOCK_LINE_P1_FIRST,
    BLOCK_LINE_P1_SECOND = BLOCK_LINE_P1_SECOND,
    BLOCK_LINE_P3 = BLOCK_LINE_P3,
    BLOCK_LINE_P1_FIRST_AT = BLOCK_LINE_P1_FIRST_AT,
    BLOCK_LINE_P1_SECOND_AT = BLOCK_LINE_P1_SECOND_AT,
    BLOCK_LINE_P3_AT = BLOCK_LINE_P3_AT,
    BLOCK_LINE_LEAD = BLOCK_LINE_LEAD,
    BLOCK_LINE_P1_SECOND_SWITCH_LEAD = BLOCK_LINE_P1_SECOND_SWITCH_LEAD,
    PAD_WAVE = PAD_WAVE,
    PAD_BOSS = PAD_BOSS,
    PAD_MARKERS = PAD_MARKERS,
    -- Preview plays the pad click windows this many times faster than a real pull.
    PAD_TEST_RATE = 3,
    -- Pad-test clock time when preview stops (11:00 of pull-elapsed time).
    PAD_TEST_DURATION = 660,
    -- Extra seconds after a pad window closes to accept yell / raid-warning signals.
    PAD_SIGNAL_GRACE = 3,
    P2_GATEWAY = "p2Gateway",
    -- Pull-elapsed seconds when the P2 gateway reminder is shown.
    P2_GATEWAY_AT = 166,
    -- Countdown length of the P2 gateway reminder.
    P2_GATEWAY_COUNTDOWN = 7,
    P2_PULL_WARDEN = P2_PULL_WARDEN,
    P2_PULL_WARDEN_AT = P2_PULL_WARDEN_AT,
    P2_PULL_WARDEN_LEAD = P2_PULL_WARDEN_LEAD,
    P2_PULL_LINE = P2_PULL_LINE,
    P2_PULL_LINE_AT = P2_PULL_LINE_AT,
    P2_PULL_LINE_LEAD = P2_PULL_LINE_LEAD,
    P2_BIG_EGGS = P2_BIG_EGGS,
    P2_BIG_EGGS_PICKUP = P2_BIG_EGGS_PICKUP,
    P2_BIG_EGGS_PICKUP_AT = P2_BIG_EGGS_PICKUP_AT,
    P2_BIG_EGGS_PICKUP_LEAD = P2_BIG_EGGS_PICKUP_LEAD,
    P2_BIG_EGGS_DEPOSIT = P2_BIG_EGGS_DEPOSIT,
    P2_BIG_EGGS_DEPOSIT_AT = P2_BIG_EGGS_DEPOSIT_AT,
    P2_BIG_EGGS_DEPOSIT_LEAD = P2_BIG_EGGS_DEPOSIT_LEAD,
    P2_SERPENT_INTERRUPT = "p2SerpentInterrupt",
    DAMAGE_AMP_PREPARE = DAMAGE_AMP_PREPARE,
    DAMAGE_AMP = DAMAGE_AMP,
    POTION_PREPARE = POTION_PREPARE,
    BLOODLUST = BLOODLUST,
    DAMAGE_AMP_PREPARE_HEROIC_HITS = DAMAGE_AMP_PREPARE_HEROIC_HITS,
    DAMAGE_AMP_PREPARE_MYTHIC_HITS = DAMAGE_AMP_PREPARE_MYTHIC_HITS,
    DAMAGE_AMP_PREPARE_LEAD = DAMAGE_AMP_PREPARE_LEAD,
    DAMAGE_AMP_LEAD = DAMAGE_AMP_LEAD,
    POTION_PREPARE_HEROIC_AT = POTION_PREPARE_HEROIC_AT,
    POTION_PREPARE_HEROIC_LEAD = POTION_PREPARE_HEROIC_LEAD,
    POTION_PREPARE_MYTHIC_AT = POTION_PREPARE_MYTHIC_AT,
    POTION_PREPARE_MYTHIC_LEAD = POTION_PREPARE_MYTHIC_LEAD,
    BLOODLUST_HEROIC_AT = BLOODLUST_HEROIC_AT,
    BLOODLUST_LEAD = BLOODLUST_LEAD,
    P3_DESTROY_PLATFORM = P3_DESTROY_PLATFORM,
    P3_DESTROY_PLATFORM_MYTHIC_HITS = P3_DESTROY_PLATFORM_MYTHIC_HITS,
    P3_DESTROY_PLATFORM_LEAD = P3_DESTROY_PLATFORM_LEAD,
    P3_SERPENTS_BITE = P3_SERPENTS_BITE,
    P3_SOAK_PLATFORM_1 = P3_SOAK_PLATFORM_1,
    P3_SOAK_PLATFORM_2 = P3_SOAK_PLATFORM_2,
    P3_SOAK_PLATFORM_4 = P3_SOAK_PLATFORM_4,
    P3_SOAK_PLATFORM_1_AT = P3_SOAK_PLATFORM_1_AT,
    P3_SOAK_PLATFORM_2_AT = P3_SOAK_PLATFORM_2_AT,
    P3_SOAK_PLATFORM_4_AT = P3_SOAK_PLATFORM_4_AT,
    P3_SOAK_PLATFORM_LEAD = P3_SOAK_PLATFORM_LEAD,
    P25_SOAK = "p25Soak",
    -- Pull-elapsed seconds when the pre-signal P2.5 soak prepare reminder activates (end of 2nd damage amp, 5:14.5).
    P25_SOAK_PREPARE_AT = DAMAGE_AMP_PREPARE_MYTHIC_HITS[2] + DAMAGE_AMP_LEAD,
    -- Pre-signal staging corner per soak group (A: upper-left, B: lower-right, C: lower-left).
    P25_SOAK_PREPARE_CORNERS = {
        A = 4,
        B = 8,
        C = 6,
    },
    -- Pull-elapsed seconds when each P2.5 rattle hits.
    P25_SOAK_HITS = { 336.3, 338.3, 342.4, 344.4, 348.4, 350.9, 352.9, 354.5 },
    -- Hit indices owned by each soak group per first-hit corner (1-based in P25_SOAK_HITS).
    -- Each group owns adjacent arena corners regardless of which sequence rolls.
    P25_SOAK_GROUP_HITS = {
        [4] = {
            A = { 1, 4, 6 },
            B = { 2, 5, 8 },
            C = { 3, 7 },
        },
        [5] = {
            A = { 1, 4, 7 },
            B = { 2, 5, 8 },
            C = { 3, 6 },
        },
        [7] = {
            A = { 2, 5, 8 },
            B = { 1, 4, 6 },
            C = { 3, 7 },
        },
    },
    -- Corner of Hit 1 for each commander signal under the default NET encoding. Orders are 8 arena corners.
    P25_SOAK_YELL_CORNER = 4,
    P25_SOAK_RAID_WARNING_CORNER = 5,
    P25_SOAK_RAID_LEADER_CORNER = 7,
    -- Signal-channel to Hit 1 corner mapping per encoding preset (default = NET, dft = DFT, nsrt = NSRT).
    P25_SOAK_SIGNAL_CORNERS = {
        default = { yell = 4, raidWarning = 5, raidLeader = 7 },
        dft = { yell = 5, raidWarning = 4, raidLeader = 7 },
        nsrt = { yell = 5, raidWarning = 7, raidLeader = 4 },
    },
    P25_SOAK_ORDERS = {
        [4] = { 4, 8, 6, 2, 7, 3, 5, 1 },
        [5] = { 5, 8, 7, 3, 2, 6, 4, 1 },
        [7] = { 7, 3, 5, 1, 4, 8, 6, 2 },
    },
    MECHANICS = {
        CAUSTIC_WAVES,
        WRETCH_AOE,
        BLOCK_LINE_P1_FIRST,
        BLOCK_LINE_P1_SECOND,
        BLOCK_LINE_P3,
        P2_PULL_WARDEN,
        P2_PULL_LINE,
        P2_BIG_EGGS_PICKUP,
        P2_BIG_EGGS_DEPOSIT,
        DAMAGE_AMP_PREPARE,
        DAMAGE_AMP,
        POTION_PREPARE,
        BLOODLUST,
        P3_DESTROY_PLATFORM,
        P3_SOAK_PLATFORM_1,
        P3_SOAK_PLATFORM_2,
        P3_SOAK_PLATFORM_4,
    },
    -- First two caustic-wave callouts stay this many extra seconds after the hit.
    CAUSTIC_WAVES_EARLY_COUNT = 2,
    CAUSTIC_WAVES_EARLY_HOLD = 9,
    TAIL_LOCATOR_MYTHIC_DURATION = TAIL_LOCATOR_MYTHIC_DURATION,
    TAIL_LOCATOR_HEROIC_DURATION = TAIL_LOCATOR_HEROIC_DURATION,
}

---Pull-elapsed seconds until tail locator stops tracking for `difficultyID`.
---Falls back to Heroic duration on non-Mythic difficulties.
---@param difficultyID number|nil
---@return number
function Timeline.GetTailLocatorDuration(difficultyID)
    return tailLocatorDurations[difficultyID] or TAIL_LOCATOR_HEROIC_DURATION
end

---Pull schedule for Heroic or Mythic. Nil on easier difficulties (no alerts).
---@param difficultyID number|nil
---@return UlatekTimelineSchedule|nil
function Timeline.GetSchedule(difficultyID)
    return schedules[difficultyID]
end

---Seconds after the hit to keep this mechanic's callout.
---@param mechanicId UlatekMechanicId
---@param hitIndex integer
---@return number
function Timeline.CalloutHoldAfterHit(mechanicId, hitIndex)
    if mechanicId == CAUSTIC_WAVES and hitIndex <= Timeline.CAUSTIC_WAVES_EARLY_COUNT then
        return Timeline.CAUSTIC_WAVES_EARLY_HOLD
    end
    return 0
end

---P3 Serpent's Bite follow-up Volatile Purge aura callout windows (Heroic and Mythic). Empty on other difficulties.
---@param difficultyID number|nil
---@return UlatekVolatilePurgeWindow[]
function Timeline.GetVolatilePurgeCalloutWindows(difficultyID)
    return volatilePurgeCalloutWindows[difficultyID] or {}
end

---P3 Serpent's Bite raid-frame highlight visibility windows (Heroic and Mythic). Empty on other difficulties.
---@param difficultyID number|nil
---@return UlatekVolatilePurgeWindow[]
function Timeline.GetSerpentsBiteHighlightWindows(difficultyID)
    return serpentsBiteHighlightWindows[difficultyID] or {}
end

---Mythic pad click windows. Empty on other difficulties.
---@param difficultyID number|nil
---@return UlatekPadWindow[]
function Timeline.GetPadWindows(difficultyID)
    if difficultyID ~= Instance.DIFFICULTY_MYTHIC_RAID then
        return {}
    end
    return MYTHIC_PAD_WINDOWS
end

---@param difficultyID number|nil
---@param group UlatekPadGroupId
---@return UlatekPadWindow|nil
local function FirstPadWindow(difficultyID, group)
    local windows = Timeline.GetPadWindows(difficultyID)
    for index = 1, #windows do
        local window = windows[index]
        if window.group == group then
            return window
        end
    end
end

---Mythic wave pad windows, in timeline order. Empty on other difficulties.
---@param difficultyID number|nil
---@return UlatekPadWindow[]
function Timeline.GetWavePadWindows(difficultyID)
    local windows = Timeline.GetPadWindows(difficultyID)
    local waves = {}
    for index = 1, #windows do
        local window = windows[index]
        if window.group == PAD_WAVE then
            waves[#waves + 1] = window
        end
    end
    return waves
end

---Mythic first-wave pad window. Nil on other difficulties.
---@param difficultyID number|nil
---@return UlatekPadWindow|nil
function Timeline.GetWavePadWindow(difficultyID)
    return FirstPadWindow(difficultyID, PAD_WAVE)
end

---Mythic boss-surface pad window. Nil on other difficulties.
---@param difficultyID number|nil
---@return UlatekPadWindow|nil
function Timeline.GetBossPadWindow(difficultyID)
    return FirstPadWindow(difficultyID, PAD_BOSS)
end

---Mythic P2.5 first-hit marker window. Nil on other difficulties.
---@param difficultyID number|nil
---@return UlatekPadWindow|nil
function Timeline.GetMarkersPadWindow(difficultyID)
    return FirstPadWindow(difficultyID, PAD_MARKERS)
end

---Signal-channel to Hit 1 corner mapping for `encoding` (falls back to default NET encoding).
---@param encoding string|nil
---@return { yell: integer, raidWarning: integer, raidLeader: integer }
function Timeline.GetP25SoakSignalCorners(encoding)
    return Timeline.P25_SOAK_SIGNAL_CORNERS[encoding] or Timeline.P25_SOAK_SIGNAL_CORNERS.default
end

Internals.Timeline = Timeline
