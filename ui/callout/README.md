# Callout UI

`ui/callout/` provides the shared center-screen HUD callout component, supporting both **queued countdown callouts** and declarative **WoW 12.1+ `AuraContainer` aura callouts**.

## Public Entry Points

- **`CalloutMessage.lua` (`ns.CalloutMessage`)**: Core callout widget (`Create`, `Bind`, `SetAppearance`).
- **`Callout.lua` (`ns.Callout`)**: Shared HUD facade backed by `ns.CalloutManager` (`Ensure`, `SetScopePreview`, `LAYOUT_ID`).
- **`CalloutAnchor.lua` (`ns.CalloutAnchor`)**: Shared saved anchor (`GetPosition`, `SetPosition`, `DefaultPosition`).

## Queued Callouts vs. Aura Callouts

- **Queued callouts** (`CalloutManager` or `callout:SetMessage`): For timeline-, comm-, or state-driven countdown alerts; stacks up to 3 rows.
- **Aura callouts** (`callout:RegisterAuraSlot` / `callout:SetAuraSlots`): For tracking `player` auras (`HELPFUL` / `HARMFUL`) that must **hide immediately when the aura drops**, without reading `UNIT_AURA` under combat secret-value restrictions. Match with `candidateFilters`.

## Aura Callout Usage

### 1. On an Existing Instance

```lua
local callout = ns.Callout.Ensure()

-- Replace the full slot list (pass nil or {} to clear)
callout:SetAuraSlots({
    -- Array order is registration order; list higher-precision heuristics first.
    {
        key = "my_boss_debuff",     -- Unique slot ID (idempotent updates)
        -- Passed through to AddAuraGroup / AddAuraSlot (e.g. heuristics or { includeSpellIDs = { [id] = true } }).
        candidateFilters = { isBossAura = true, isBossOrRoleAura = true },
        filter = "HARMFUL",         -- "HARMFUL" (default) or "HELPFUL"
        message = L.MY_DEBUFF_TEXT, -- Fixed alert text (uses instance wrap if set)
        color = nil,                -- Optional text color override
        appendTimer = true,         -- Default true; engine-managed countdown
        showIcon = false,           -- Default false; show compact icon on the left
        showStacks = false,         -- Default false; engine-managed stack count on the left (e.g. "x3 Go soak 9.8")
        visible = nil,              -- Optional boolean; gives the slot an unprotected host for combat-safe SetAuraSlotVisible
    },
})

-- Register, toggle visibility (combat-safe for slots with boolean visible), or remove a single slot
callout:RegisterAuraSlot(slot)
callout:SetAuraSlotVisible("my_boss_debuff", true)
callout:UnregisterAuraSlot("my_boss_debuff")

-- Clear when leaving the encounter/zone or disabling the feature
callout:SetAuraSlots(nil)
```

### 2. Via `CalloutMessage.Bind`

```lua
local binding = ns.CalloutMessage.Bind({
    -- ...existing bind options...
    auraSlots = MY_STATIC_SLOTS,       -- Static list, or:
    getAuraSlots = function() ... end, -- Dynamic list (synced on Create and out-of-combat Update)
})
```

## Important Usage Notes

1. **Register before combat**: Call `SetAuraSlots` / `RegisterAuraSlot` out of combat (e.g., on zone-in, `OnEnable`, or settings change). Calls made during combat are safely deferred until combat ends, so they will not take effect for the current pull.
2. **Matching rules**: Each slot must provide a `candidateFilters` table, which is passed through unchanged. `SetAuraSlots` registers in array order (`1 .. #slots`); put more specific heuristics before broader ones so they are not preempted.
3. **Engine-managed aura sounds**: Bind sounds separately through `ns.AuraSoundBinding` (`services/AuraSoundBinding.lua`) rather than through aura slots.
4. **Multiple active auras**:
   - **Shared slots (`visible == nil`)**: Only 1 aura row is displayed at a time (earlier slots take priority, with no text overlap). When the displayed aura ends, the next active aura immediately appears in its place.
   - **Gated slots (`visible` is a boolean)**: Each gated slot uses its own `AuraContainer` anchored to the same row and does not share flow layout with other gated slots or with shared slots. If a visible gated slot matches at the same time as another visible gated slot or a shared slot, their rows will overlap. Only use `visible` when the gated slot is mutually exclusive with other active aura slots.
5. **Positioning & Edit Mode**:
   - When no queued callout is active, the aura row centers on the primary callout position.
   - When a queued callout is active or Edit Mode is open, the aura row automatically shifts above the primary row.
   - Edit Mode does not display synthetic aura preview rows, even when aura slots are registered.
