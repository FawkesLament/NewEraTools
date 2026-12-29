-- Shared UI theme tokens: semantic colors, typography styles, spacing, and cross-component layout sizes.
local _, ns = ...

local Theme = {}
ns.Theme = Theme

---Copies RGB from `c` and returns a new table. Never mutates the source color.
---@param c { r: number, g: number, b: number }
---@param a number
---@return { r: number, g: number, b: number, a: number }
function Theme.WithAlpha(c, a)
    return { r = c.r, g = c.g, b = c.b, a = a }
end

---Linearly blends two colors by `t` in [0, 1]. Returns a new opaque color unless `a` is given.
---@param base { r: number, g: number, b: number }
---@param tint { r: number, g: number, b: number }
---@param t number
---@param a number|nil
---@return { r: number, g: number, b: number, a: number }
function Theme.Mix(base, tint, t, a)
    local inv = 1 - t
    return {
        r = base.r * inv + tint.r * t,
        g = base.g * inv + tint.g * t,
        b = base.b * inv + tint.b * t,
        a = a or 1,
    }
end

local WithAlpha = Theme.WithAlpha

-- Shared RGB bases. Semantic tokens copy, wrap, or mix these; do not mutate Palette entries.
local Palette = {
    OVERLAY_DARK = { r = 0.071, g = 0.075, b = 0.090, a = 1 },
    BORDER_BASE = { r = 0.180, g = 0.196, b = 0.231, a = 1 },
    -- Matte gold (#C9A65C); matches the NEW ERA logo and menu structure marks.
    GOLD = { r = 0.788, g = 0.651, b = 0.361, a = 1 },
    -- Restrained teal (#329490); menu interactive controls only.
    TEAL = { r = 0.196, g = 0.580, b = 0.565, a = 1 },
    -- Bright cyan kept for interrupt HUD / layout-edit / combat overlays.
    CYAN_BRIGHT = { r = 0.310, g = 0.765, b = 0.710, a = 1 },
    BLACK = { r = 0, g = 0, b = 0, a = 1 },
    WHITE = { r = 1, g = 1, b = 1, a = 1 },
}

local Surface = {
    -- Main settings window only. Do not reuse on HUD / overlays (those keep Overlay.BG / Surface.WELL).
    -- Title/sidebar paints are opaque so they do not composite over Surface.CONTENT.
    TITLE_BAR = { r = 0.055, g = 0.067, b = 0.086, a = 1 },
    SIDEBAR = { r = 0.075, g = 0.090, b = 0.118, a = 1 },
    -- Outer window fill and the right-hand content floor (only semi-transparent layer).
    CONTENT = { r = 0.094, g = 0.110, b = 0.141, a = 0.96 },
    -- FeatureSection card: brighter than CONTENT and WELL so nested info boxes read as inset wells.
    CARD = { r = 0.125, g = 0.149, b = 0.192, a = 1 },
    WELL = { r = 0.102, g = 0.110, b = 0.133, a = 1 },
    RAISED = { r = 0.137, g = 0.149, b = 0.180, a = 1 },
    HOVER = WithAlpha(Palette.WHITE, 0.06),
    TAB_HOVER = WithAlpha(Palette.WHITE, 0.04),
}

local Border = {
    -- 1px outer edge: brighter than Surface.TITLE_BAR, quieter than Border.DEFAULT.
    WINDOW = { r = 0.145, g = 0.160, b = 0.192, a = 0.85 },
    DEFAULT = WithAlpha(Palette.BORDER_BASE, 1),
    -- Subtle 1px white hairline for panel seams and compact card edges.
    HAIRLINE = WithAlpha(Palette.WHITE, 0.06),
    -- 1px vertical separator inside compact single-row headers and toolbars.
    SEPARATOR = WithAlpha(Palette.WHITE, 0.12),
    -- Subtle bottom indicator for hovered unselected underline tabs.
    TAB_HOVER = WithAlpha(Palette.WHITE, 0.25),
    CARD = { r = 0.220, g = 0.238, b = 0.280, a = 1 },
    -- Softer edge for compact floating overlays.
    SUBTLE = { r = 0.55, g = 0.58, b = 0.65, a = 0.55 },
}

local Accent = {
    -- Teal: settings-window toggles, sliders, checkboxes, buttons, and selected wells.
    MENU = WithAlpha(Palette.TEAL, 1),
    MENU_GOLD = WithAlpha(Palette.GOLD, 1),
    -- Bright cyan: interrupt HUD, layout-edit chrome, and combat overlays.
    HUD = WithAlpha(Palette.CYAN_BRIGHT, 1),
}

local Text = {
    -- Menu settings typography (L1–L4). HUD overlays keep Text.OVERLAY / Text.MUTED.
    PRIMARY = { r = 0.96, g = 0.97, b = 0.98 },
    HEADING = { r = 0.88, g = 0.90, b = 0.94 },
    BODY = { r = 0.68, g = 0.72, b = 0.78 },
    HINT = { r = 0.48, g = 0.52, b = 0.58 },
    MUTED = { r = 0.545, g = 0.565, b = 0.604 },
    OVERLAY = { r = 0.902, g = 0.910, b = 0.922 },
    ON_ACCENT = { r = Palette.OVERLAY_DARK.r, g = Palette.OVERLAY_DARK.g, b = Palette.OVERLAY_DARK.b },
    -- Low-saturation cool slate-teal (#6B8A8E) for category labels and quiet accents.
    ACCENT_MUTED = { r = 0.420, g = 0.541, b = 0.557 },
    ACCENT_MUTED_HOVER = { r = 0.580, g = 0.710, b = 0.730 },
    NAV = { r = 0.722, g = 0.753, b = 0.800 },
    -- Underline tab bar states: pure white active, light gray normal (#9AA0A6), brighter hover (#E0E4E8).
    TAB_ACTIVE = { r = 1, g = 1, b = 1 },
    TAB_NORMAL = { r = 0.604, g = 0.627, b = 0.651 },
    TAB_HOVER = { r = 0.878, g = 0.894, b = 0.910 },
    -- Light gold for prominent readouts (e.g. combat timers).
    GOLD = { r = 0.93, g = 0.82, b = 0.48 },
}

local Status = {
    SUCCESS = { r = 0.35, g = 0.80, b = 0.40 },
    WARNING = { r = 0.945, g = 0.643, b = 0.267, a = 1 },
    ERROR = { r = 0.898, g = 0.282, b = 0.302 },
    -- Soft coral (#e8705e); warmer and less saturated than ERROR.
    DANGER = { r = 0.910, g = 0.439, b = 0.369, a = 1 },
}

local Overlay = {
    BG = WithAlpha(Palette.OVERLAY_DARK, 0.95),
    -- For windows left open over the game world, which should stay visible through them.
    BG_TRANSLUCENT = WithAlpha(Palette.OVERLAY_DARK, 0.6),
    -- No fill; for HUD overlays that should only show their own content.
    TRANSPARENT = WithAlpha(Palette.BLACK, 0),
}

Theme.Colors = {
    Surface = Surface,
    Border = Border,
    Text = Text,
    Accent = Accent,
    Status = Status,
    Overlay = Overlay,
}

local FONT_PREFIX = ns.ADDON_NAME .. "Font"

-- Names of font objects created by ns.Widgets on first use, paired with their style definitions.
Theme.Fonts = {}
-- Default face is the game's locale font (CJK-safe). Styles may set `path` for a fixed face.
Theme.FontStyles = {}

---@param key string
---@param suffix string
---@param style { path?: string, size: number, color: table, flags?: string }
local function DefineFont(key, suffix, style)
    local name = FONT_PREFIX .. suffix
    Theme.Fonts[key] = name
    Theme.FontStyles[name] = style
end

-- Menu / Settings UI
DefineFont("TITLE", "Title", { size = 16, color = Text.PRIMARY })
DefineFont("SUBTITLE", "Subtitle", { size = 13, color = Text.HEADING })
DefineFont("BODY", "Body", { size = 12, color = Text.BODY })
DefineFont("MUTED", "Muted", { size = 12, color = Text.HINT })
DefineFont("SMALL_MUTED", "SmallMuted", { size = 11, color = Text.HINT })
DefineFont("ON_ACCENT", "OnAccent", { size = 12, color = Text.ON_ACCENT })
DefineFont("LINK", "Link", { size = 12, color = Accent.MENU })
-- Same size as LINK; bright red for destructive text actions.
DefineFont("LINK_DANGER", "LinkDanger", { size = 12, color = Status.ERROR })
DefineFont("GLYPH", "Glyph", { size = 18, color = Text.MUTED })

-- World Overlays & HUD
-- Slightly larger with an outline; for short emphasized spans (e.g. marker names).
DefineFont("EMPHASIS", "Emphasis", { size = 14, color = Text.OVERLAY, flags = "OUTLINE" })
-- Large outlined readout for floating overlays (e.g. timers).
DefineFont("DISPLAY", "Display", { size = 32, color = Text.GOLD, flags = "OUTLINE" })
-- Very large outlined callout text over the game world (e.g. Sszorak raid markers).
-- Amber + thick outline, ARHei for CJK raid-warning style callouts.
DefineFont("CALLOUT", "Callout", {
    path = "Fonts\\ARHei.ttf",
    size = 56,
    color = Status.WARNING,
    flags = "THICKOUTLINE",
})
-- Interrupt rotation tracker header: same ARHei face as CALLOUT, smaller size.
DefineFont("STATUS_HUD_TITLE", "StatusHudTitle", {
    path = "Fonts\\ARHei.ttf",
    size = 14,
    color = Text.HEADING,
    flags = "OUTLINE",
})
-- One step below SMALL_MUTED; for quiet footnotes on overlays.
DefineFont("TINY_MUTED", "TinyMuted", { size = 10, color = Text.MUTED })
-- Larger on-accent face for the layout-edit Done control.
DefineFont("LAYOUT_EDIT_DONE", "LayoutEditDone", { size = 16, color = Text.ON_ACCENT })
-- Outlined damage-number face (伤害数字 / DAMAGE_TEXT_FONT). Default for numeric overlays.
DefineFont("OVERLAY_DIGIT", "OverlayDigit", {
    path = DAMAGE_TEXT_FONT,
    size = 22,
    color = Text.GOLD,
    flags = "OUTLINE",
})

Theme.Spacing = {
    TINY = 2,
    SMALL = 4,
    MEDIUM = 8,
    LARGE = 12,
    XLARGE = 16,
}

-- Shared cross-component layout contracts; single-widget geometry stays local to its file.
Theme.Sizes = {
    BORDER = 1,
    HEADER_HEIGHT = 48,
    -- Single-row 3-segment header bar (title | underline tabs | toggle).
    TABBED_HEADER_HEIGHT = 40,
    CLOSE_BUTTON = 22,
    -- Inset around title and close control on FloatingWindow headers.
    FLOATING_HEADER_PAD = 12,
    -- Compact title bar when a settings panel is collapsed (outer frame height).
    COLLAPSED_PANEL_HEIGHT = 40,
    -- Selectable navigation / master-detail list item row (e.g. sidebar, Aura Tracker list).
    NAV_ROW_HEIGHT = 26,
    SCROLL_BAR_WIDTH = 8,
    CONTROL_HEIGHT = 22,
    -- Rows holding buttons or inputs: a control fills its own height, so the row adds the
    -- vertical room that text gets for free, keeping gaps around controls as open as around text.
    CONTROL_ROW_HEIGHT = 30,
    -- Subsection title + bottom divider inside a feature body (e.g. Widgets.LayoutSectionHeader).
    CONTENT_SECTION_HEADER = 22,
    INPUT_HEIGHT = 24,
    CHECKBOX = 12,
    BUTTON_MIN_WIDTH = 64,
    BUTTON_TEXT_PADDING = 20,
    DROPDOWN_MIN_WIDTH = 96,
}

-- Close control plus vertical padding on FloatingWindow headers.
Theme.Sizes.FLOATING_HEADER_HEIGHT = Theme.Sizes.CLOSE_BUTTON + 2 * Theme.Sizes.FLOATING_HEADER_PAD
