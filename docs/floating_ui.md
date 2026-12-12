# Floating UI & Layout Editing

Conventions for movable HUD windows and their integration with `ns.LayoutEditor`.

- **Positioning:** Prefer `ui/FloatingWindow.lua`, or a plain layout host for protected/secret-sensitive content such as `AuraContainer`. Use `MEDIUM` strata so Blizzard menus remain on top. Persist `{ point, relativePoint, x, y }` in module defaults and reuse the existing drag/save infrastructure.
- **Layout editing:** Register elements through `ns.LayoutEditor.Register` with stable IDs (`Feature:instance`). Use `global = true` for common UI. Boss-specific elements use `global = false` and a dedicated `LayoutEditor.RegisterScope` (`id`, `label`, `elementIds`, optional `prepare`), entered through `LayoutEditor.BeginScope(id)`. Do not create separate editing systems.
- **Preview:** Implement `onEditBegin` / `onEditEnd` to show preview content independently of normal activation, then restore visibility and mouse behavior. Stop any preview animation or timer when editing ends. The editor controls position only; appearance and dimensions remain feature-owned.
- **Interaction and combat:** Floating chrome must not intercept normal clicks outside edit mode. Keep intentional interactive controls functional. Never reanchor or perform prohibited changes on protected frames in combat. Layout editing is out-of-combat only and exits when combat begins.
- **Lifetime:** Create persistent frames once and reuse them. Separate frame existence from feature activation and visibility; clean up temporary handlers, timers, and interaction state when inactive.
