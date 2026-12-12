# NewEraTools: Project Rules

A World of Warcraft (retail) addon written in Lua 5.1. These rules apply to both developers and AI agents.

## Project Layout

```
NewEraTools.toc         Loads layer manifests, then Main.lua.
<folder>.xml            Lists Lua files and sub-folder manifests in load order.
Main.lua                Initializes saved variables, starts modules, and enables comm.
core/                   Namespace, utilities, database, module registry, ResourceScope, extensions, protocols.
api/                    Blizzard API adapters and game event subscriptions.
locales/                Translations; zhCN.lua defines all keys, enUS.lua provides English translations.
services/               Shared non-UI services.
ui/                     Shared UI components, layout, editor, main panel.
modules/<group>/        Feature groups matching PanelGroups keys (and optional group metadata).
modules/<group>/<name>/ Feature logic and feature-specific UI.
modules/PanelGroups.lua Shared group metadata.
media/                  Textures, icons, fonts, and audio assets.
docs/                   Design and subsystem guides.
tests/                  Out-of-game Lua tests; never loaded by WoW.
```

## WoW Constraints

- Lua 5.1 only; no `require`, `io`, or `os` in addon code. Files share cross-component state through `ns`.
- Respect secret values, combat lockdown, and protected UI boundaries. Never reanchor or perform prohibited operations on protected frames in combat, and do not assume data readable outside combat remains readable during encounters.
- Never hardcode `Interface\AddOns\...` paths; use `ns.Assets`.

## Architecture

1. **Layering:** Load order is `core → api → locales → services → ui → modules → Main.lua`. Files may depend only on earlier layers (`services/` must not depend on `ui/` or `modules/`; shared `ui/` must not depend on `modules/`). Extract shared components only when genuinely reusable.
2. **Manifests:** Use `<folder>.xml` manifests with relative `<Script>` and `<Include>` paths to keep each manifest a reasonable size without proliferating tiny manifest files; placing a manifest in either a leaf folder or its direct parent (listing nested Lua files directly) is fine. Every `.lua` and `.xml` file outside `tests/` must be loaded by the TOC or a manifest (no orphaned files). XML controls loading only; UI is built in Lua.
3. **Game APIs:** Only `api/` calls Blizzard game functions, accesses game state, or subscribes to game events. Expose thin adapters, plain data, and callbacks rather than raw events, handle API version differences at load time, and avoid unnecessary allocations in hot wrappers. New `api/` files require a matching fake in `tests/helpers/fakes/` and `.luacheckrc` entries.
4. **UI boundaries:** Direct frame/widget APIs (`CreateFrame`, `GameTooltip`, etc.) belong only in shared or feature-local `ui/`, `*UI.lua`, and `api/`. Logic files use plain Lua and `ns`. Shared visual tokens belong in `ui/Theme.lua`; media paths/icons belong in `ui/Assets.lua`. Prefer `ui/Layout.lua` over fixed positioning and let buttons size to their text.
5. **Modules:** Register features with `ns.Modules.New(name, { defaults = ... })` (`self.db` holds saved settings). `OnInit` runs for all modules before `OnEnable`. Use `ns.Modules.BeforeInit(callback)` for saved data read by multiple modules. Shared UI may also register a module when it needs settings or lifecycle hooks; shared data like `PanelGroups` is not a module. Feature modules must not reference one another—use shared services or public UI interfaces, and use `ns.Modules.Get(name)` only from a module's own UI file.
6. **Initialization:** File load only defines functions, tables, and registrations. Runtime initialization (frames, event subscriptions, slash commands) happens in `OnEnable`. Register persistent resources once.
7. **State ownership:**
   - Expose cross-component state on `ns`; keep private runtime state local. Mark folder-private implementation files in multi-file components with a leading underscore (`_FileName.lua`, e.g., `ui/callout/_Row.lua`); external code must not depend on them.
   - Feature files must not add keys directly to `ns`. Share feature-private parts via `ns.Modules.Internals("<ModuleName>")`, where `<ModuleName>` converts via `CamelCase → snake_case` to match the feature folder name (enforced by meta-tests). Each key has a single defining file; premature access raises.
   - Globals are restricted to `NewEraToolsDB`, `NewEraToolsAPI`, slash commands, and named frames, all using the `NewEraTools` prefix. Never expose `ns` or feature modules through `NewEraToolsAPI`.
8. **Resource lifecycle:** Every temporary subscription, timer, or ticker must have a clear owner and cleanup path. Use `ns.ResourceScope` (`core/ResourceScope.lua`) for scoped teardown rather than ad-hoc cleanup arrays or new lifecycle abstractions. Register low-frequency global listeners once; cancel pending timers or guard stale callbacks; reuse UI frames (hiding does not unregister events); avoid unnecessary `OnUpdate` handlers and polling.
9. **Localization:** No user-visible string literals in code. Define keys in `locales/zhCN.lua`, translate in `locales/enUS.lua`, reference via `L.KEY`, and prune unused keys (meta-tests reject unused base keys and unknown translations).
10. **Persistence:** Increment `SCHEMA_VERSION` in `core/Database.lua` and add a migration whenever changing saved-data structure or renaming modules/saved variables.
11. **Optional dependencies:** Access `LibSharedMedia-3.0` through `services/SharedMedia.lua` rather than calling `LibStub` directly from logic files.

## Adding Features

- Put logic in `modules/<group>/<snake_name>/<Name>.lua`, UI in `<Name>UI.lua` or a local `ui/` folder, and list files (logic before UI) in `modules/<group>/<group>.xml`.
- New groups need a unique `order` in `modules/PanelGroups.lua`, a group manifest, and an include in `modules/modules.xml`.
- Register settings UI via `ns.MainPanel:RegisterSection` in `OnEnable`.

## Code Style

- Format with `stylua .` (`.stylua.toml`) and lint with `luacheck .` (`.luacheckrc`).
- Name new folder-private implementation files with a leading underscore (`_FileName.lua`); existing files do not need migration.
- Library tables (`Util`, `Api.*`) use dot functions; modules use colon methods.
- Add LuaLS annotations for public APIs and non-obvious data shapes.
- Start new files with a 1-sentence comment doc defining their responsibility and scope.

## Testing

- **Verification:** Run `luajit tests/run.lua` (Lua 5.1; in-repo busted-compatible subset) and `luacheck .` from the addon folder after changes, and format modified Lua files with `stylua .`. All tests and lint checks must pass.
- **Scope & quality:** Test observable contracts, state transitions, edge cases, and regressions (prefer a failing-first regression test for significant bug fixes); default to not adding tests for constants, defaults, labels, styling, layout, or straightforward refactoring. Group specs by behavior and extend existing specs where appropriate. Reset state and restore mocked globals between tests; mocks must reflect real API contracts.
- **Lifecycle:** For lifecycle-sensitive code, test repeated activation/deactivation, cleanup, and stale-callback guards, verifying subscriptions and timers do not accumulate.
- **WoW test loader:** Most `api/` adapters are replaced with fakes; `Aura`, `Encounter`, `EncounterTimeline`, and `MessageProtocolComm` use production implementations (with `Encounter` and `EncounterTimeline` augmented by their fakes). The loader skips `Main.lua`, `*UI.lua`, feature-local `ui/`, and frame-building `ui/` files while loading pure-data/helper `ui/` files (`Assets`, `Theme`, `Position`, `Color`, `CalloutAnchor`, `InterruptRotationTrackerAnchor`, `LazyEncounterUI`). UI specs may load selected files with frame stubs. Meta-tests verify manifests, locale keys, and architectural boundaries.
- **In-game validation & reporting:** Secret values, combat lockdown, protected UI, and visual changes require in-game testing (`/reload`, `/nets` or `/netools`, and relevant encounter scenarios). Summarize tests run, behaviors verified, and remaining in-game validation; if no tests were added, briefly explain why.

## Subsystem Guides

Read the relevant guide before working in these areas:

| Area | Rule / Summary | Guide |
| --- | --- | --- |
| Boss encounters | Build on `BossEncounter`, `PhaseMachine`, and `CalloutManager.NewChannel`. | [docs/boss_encounters.md](docs/boss_encounters.md) |
| Floating UI | Build on `ui/FloatingWindow.lua` and `ns.LayoutEditor` (no separate editing systems). | [docs/floating_ui.md](docs/floating_ui.md) |
| Inter-addon messaging | Use `MessageProtocol` + `MessageProtocolComm`; do not create per-feature prefixes. | [docs/message_protocol.md](docs/message_protocol.md) |
| Extensions | Host must work without extensions and must not reference external extension addons directly. | [docs/extensions/](docs/extensions/) |
