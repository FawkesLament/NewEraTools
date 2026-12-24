local _, ns = ...
local Internals = ns.Modules.Internals("CoiledAltar")
local BossEncounter = ns.BossEncounter
local EncounterCatalog = ns.EncounterCatalog

local CoiledAltar = ns.Modules.Get("CoiledAltar")

-- The Coiled Altar in The Venomous Abyss.
local BOSS = EncounterCatalog.Require(EncounterCatalog.ID.COILED_ALTAR)
local ENCOUNTER_ID = BOSS.encounterID

CoiledAltar.ENCOUNTER_ID = ENCOUNTER_ID

Internals.Encounter = BossEncounter.New(BOSS)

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
            local phases = Internals.PhaseDetector.Start(pull)
            Internals.StartGhostChase(pull, phases)
            Internals.StartOrbCarry(pull, phases)
            Internals.StartSoak(pull, phases)
            Internals.StartVulnerability(pull, phases)
            if CoiledAltar:HasInterruptAssignments() then
                Internals.InterruptStates.Start(pull.scope, Internals.NotifyEncounterState)
            end
        end,
        onPullEnd = function()
            -- Runs after pull-scoped combat subscriptions and InterruptStates are disposed.
            Internals.NotifyEncounterState()
        end,
    })
end
