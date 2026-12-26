# Boss Encounter Helpers

Boss modules are built from three small, composable services. For exact signatures and options, see the LuaLS annotations in each file.

| Service | Role |
| --- | --- |
| `services/BossEncounter.lua` | Boss metadata, room detection, live pull lifecycle, and synthetic test pulls. |
| `services/PhaseMachine.lua` | Optional pull-scoped phase state machine. |
| `services/EncounterPhases.lua` | Shared registry of canonical lowercase phase IDs and per-encounter phase transition rules (`services/phases/`). |
| `services/CalloutManager.lua` (`NewChannel`) | Source-scoped HUD callout channel with selective dismiss and cleanup. |

## The Core Idea

Everything composes around two shared primitives:

1. **Nested `ResourceScope`s:** Every pull owns a scope (`pull.scope`), and every phase owns a child scope (`phase.scope`). Attach timers, event listeners, and callout channels to the narrowest scope so teardown is automatic when a phase transitions or a pull ends.
2. **Uniform `EncounterClock`:** Both a pull (`EncounterPull`) and a phase (`EncounterPhase`) expose the same clock interface (`scope`, elapsed time, wall-time conversion, and `At`). Any timeline helper works identically for pull-relative and phase-relative mechanics—and scales automatically during fast-forward test pulls.
3. **Closure-owned state:** Keep per-pull and per-phase mechanic state in a fresh `local state = { ... }` created inside `onPullStart(pull)` or `phases:OnEnter(...)` rather than in module-level locals or on `pull`/`phase`. Each pull or phase gets clean, typed state that resets automatically without manual `Reset*` cleanups.

```text
BossEncounter  (metadata + room detection + pull lifecycle)
  ├── Room events   ──► prewarm LazyEncounterUI, show floating UI, mount AuraContainer
  └── EncounterPull (pull.scope + pull clock; live or test)
        ├── PhaseMachine ──► EncounterPhase (phase.scope + phase clock)
        └── CalloutChannel (keyed stacking or tag-based single-slot dismiss)
```

## How They Fit Together

### 1. Define the boss handle once, enable in `OnEnable`
Keep a single `BossEncounter` handle in `Internals.Encounter` (never on `ns` or mixed into the module's public API). Register metadata (`encounterID`, `instanceID`, localized `subzones`) at load time, and subscribe to live pulls in `OnEnable`.

- **Room lifecycle** (`IsInRoom`, `OnRoomChanged` / `OnRoomEnter` / `OnRoomLeave`) is separate from pull lifecycle and handles out-of-combat prep: prewarming `LazyEncounterUI`, showing floating tactical windows, or mounting `AuraContainer` slots.
- **Pull lifecycle** (`onPullStart`, `onPullEnd`, `onEncounterEnd`) runs mechanic logic against `pull.scope`. Use `onEncounterEnd` only for actions that must outlive the pull (e.g. post-wipe auto-release).

### 2. Opt into `EncounterPhases` / `PhaseMachine` for phased fights
Define encounter phase transition rules in `services/phases/<Boss>.lua` via `ns.EncounterPhases.Register(...)` using canonical lowercase phase IDs (`"p1"`, `"p2"`, `"i2"`, `"p3"`, etc.) and closure-owned detector state inside `attach(pull, machine)`. Inside `onPullStart(pull)`, call `ns.EncounterPhases.Start(pull)` to obtain the pull-scoped `PhaseMachine` (encounters without registered rules default to a single `"p1"` phase). Mechanics subscribe with `phases:OnEnter(phaseId, ...)` and attach their timers/callouts to `phase.scope`, so phase transitions clean up the previous phase automatically.

### 3. Route boss HUD callouts through a `CalloutChannel`
Create one channel per logical callout source via `CalloutManager.NewChannel(source)` and bind it to the owning scope (`channel:Bind(scope)`).

- Use **`key`** when different mechanics should stack independently on the HUD.
- Use **`tag`** (with a single default slot) when new reminders replace old ones, but toggling a specific settings checkbox off should only dismiss the HUD if that checkbox owns what's currently shown.

### 4. Reuse live pull logic for test previews
`StartTestPull` runs the same `onPullStart`/`onPullEnd` handlers as a real pull with a scaled clock (`pull.rate`). Real `ENCOUNTER_START` events automatically preempt any active test pull, so preview code never needs separate teardown logic.
