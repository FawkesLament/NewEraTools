local _, ns = ...
local Internals = ns.Modules.Internals("CoiledAltar")
local BossEncounter = ns.BossEncounter

local CoiledAltar = ns.Modules.Get("CoiledAltar")

-- The Coiled Altar in The Venomous Abyss.
local ENCOUNTER_ID = 3429
local INSTANCE_ID = ns.PanelGroups.VENOMOUS_ABYSS.instanceID

CoiledAltar.ENCOUNTER_ID = ENCOUNTER_ID

Internals.Encounter = BossEncounter.New({
    encounterID = ENCOUNTER_ID,
    instanceID = INSTANCE_ID,
    subzones = { "The Coiled Altar", "盘卷祭坛" },
})

---Refreshes interrupt presentation: Callout, nameplate indicators, then encounter HUD consumers.
function Internals.NotifyEncounterState()
    Internals.SyncInterruptCallout()
    Internals.SyncNameplateIndicators()
    if CoiledAltar.OnInterruptStateChanged then
        CoiledAltar:OnInterruptStateChanged()
    end
end

---Starts watching this boss fight. Called from OnEnable.
function CoiledAltar:ListenForEncounter()
    Internals.Encounter:Enable({
        onPullStart = function(pull)
            local scope = pull.scope
            Internals.PhaseDetector.Start(scope)
            Internals.StartGhostChase(scope, pull.difficultyID)
            Internals.StartOrbCarry(scope)
            Internals.StartSoak(scope)
            Internals.StartVulnerability(scope)
            if CoiledAltar:HasInterruptAssignments() then
                Internals.InterruptStates.Start(scope, Internals.NotifyEncounterState)
            end
        end,
        onPullEnd = function()
            -- Runs after pull-scoped combat subscriptions and InterruptStates are disposed.
            Internals.NotifyEncounterState()
        end,
    })
end
