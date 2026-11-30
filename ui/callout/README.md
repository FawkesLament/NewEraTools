# Callout UI

`ui/callout/` provides the shared center-screen HUD callout component, supporting both **queued countdown callouts** and declarative **WoW 12.1+ `AuraContainer` aura callouts**.

## Public Entry Points

- **`CalloutMessage.lua` (`ns.CalloutMessage`)**: Core callout widget (`Create`, `Bind`, `SetAppearance`).
- **`Callout.lua` (`ns.Callout`)**: Shared HUD facade backed by `ns.CalloutManager` (`Ensure`, `SetScopePreview`, `LAYOUT_ID`).
- **`CalloutAnchor.lua` (`ns.CalloutAnchor`)**: Shared saved anchor (`GetPosition`, `SetPosition`, `DefaultPosition`).

## Queued Callouts vs. Aura Callouts

- **Queued callouts** (`CalloutManager` or `callout:SetMessage`): For timeline-, comm-, or state-driven countdown alerts; stacks up to 3 rows.
- **Aura callouts** (`callout:RegisterAuraSlot` / `callout:SetAuraSlots`): For tracking `player` auras (`HELPFUL` / `HARMFUL`) that must **hide immediately when the aura drops**, without reading `UNIT_AURA` under combat secret-value restrictions. Match with `candidateFilters`, or with `spellID` sugar for known spells (also required for engine-managed sounds).

## Aura Callout Usage

### 1. On an Existing Instance

```lua
local callout = ns.Callout.Ensure()

-- Replace the full slot list (pass nil or {} to clear)
callout:SetAuraSlots({
    -- Array order is registration order; list higher-precision heuristics first.
    {
        key = "my_boss_debuff",     -- Unique slot ID (idempotent updates)
        -- Passed through to AddAuraSlot (takes priority over spellID). Use this
        -- when raid boss auras cannot be matched by spellID.
        candidateFilters = { isBossAura = true, isBossOrRoleAura = true },
        filter = "HARMFUL",         -- "HARMFUL" (default) or "HELPFUL"
        message = L.MY_DEBUFF_TEXT, -- Fixed alert text (uses instance wrap if set)
        color = nil,                -- Optional text color override
        appendTimer = true,         -- Default true; engine-managed countdown
        showIcon = false,           -- Default false; show compact icon on the left
        showStacks = false,         -- Default false; engine-managed stack count on the left (e.g. "x3 Go soak 9.8")
    },
    {
        key = "my_known_spell",
        spellID = 123456,           -- Optional sugar → { includeSpellIDs = { [123456] = true } }
        message = L.MY_SPELL_TEXT,  -- Also required for engine-managed sounds
        sound = 567394,             -- Optional; play when the aura is applied
        removeSound = 567394,       -- Optional; play when the aura drops
    },
})

-- Register or update a single slot
callout:RegisterAuraSlot(slot)

-- Clear when leaving the encounter/zone or disabling the feature (also unregisters sounds)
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

1. **Register before combat**: Call `SetAuraSlots` / `RegisterAuraSlot` out of combat (e.g., on zone-in, `OnEnable`, or settings change). Calls made during combat or active addon restrictions are safely deferred until combat/restrictions end, so they will not take effect for the current pull.
2. **Matching rules**: Each slot must provide `candidateFilters` and/or a numeric `spellID`. When `candidateFilters` is set, it is passed through unchanged. Otherwise `spellID` becomes `{ includeSpellIDs = { [spellID] = true } }` (or `ns.Api.Aura.BuildIncludeSpellFilters` when available). Existing spellID-only callers are unchanged. `SetAuraSlots` registers in array order (`1 .. #slots`); put more specific heuristics before broader ones so they are not preempted.
3. **Sound configuration & cleanup**:
   - Numeric `sound` / `removeSound` values must be **FileDataIDs** (e.g., `567394` for Raid Boss Warning, `566558` for Night Elf Bell), **not** SoundKitIDs (e.g., `8959`). File path strings are also supported.
   - `sound` plays when the aura is **newly applied** (not on duration refresh). `removeSound` plays when the aura **drops**.
   - Engine-managed sounds bind through `C_UnitAuras.AddAuraSound` and **require a numeric `spellID`**. Heuristic-only slots skip sound registration rather than passing `nil`. A slot can use `candidateFilters` for display and still set `spellID` solely to bind sounds.
   - Call `SetAuraSlots(nil)` when leaving the relevant context or disabling the feature so registered aura sounds are removed.
4. **Multiple active auras**: Only 1 aura row is displayed at a time (earlier slots take priority, with no text overlap). When the displayed aura ends, the next active aura immediately appears in its place.
5. **Positioning & Edit Mode**:
   - When no queued callout is active, the aura row centers on the primary callout position.
   - When a queued callout is active or Edit Mode is open, the aura row automatically shifts above the primary row.
   - Edit Mode shows an extra aura preview row above the primary row only when at least one aura slot is registered.
