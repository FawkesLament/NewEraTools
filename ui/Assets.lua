local _, ns = ...

local Assets = {}
ns.Assets = Assets

local MEDIA_PATH = "Interface\\AddOns\\" .. ns.ADDON_NAME .. "\\media\\"

Assets.LOGO = MEDIA_PATH .. "icons\\logo"
Assets.MINI_LOGO = MEDIA_PATH .. "icons\\mini_logo"

-- Shipped voice lines under media/audio/{locale}_{id}.ogg.
local AUDIO_LOCALES = {
    on_you = { zhCN = true },
    spread_defensive = { zhCN = true },
    collect_your_souls = { zhCN = true },
    soul_collected = { zhCN = true },
    watch_your_ghost = { zhCN = true },
    five = { zhCN = true },
    four = { zhCN = true },
    three = { zhCN = true },
    two = { zhCN = true },
    one = { zhCN = true },
    go = { zhCN = true },
}

---Path for a bundled locale voice line, or nil when that locale is not shipped.
---@param id string
---@return string|nil
function Assets.LocaleAudioPath(id)
    local locales = AUDIO_LOCALES[id]
    if not locales then
        return nil
    end
    local client = ns.Api and ns.Api.Client
    local locale = client and client.GetLocale and client.GetLocale()
    if not locales[locale] then
        return nil
    end
    return MEDIA_PATH .. "audio\\" .. locale .. "_" .. id .. ".ogg"
end

-- Bundled typefaces for SetFont; include the file extension.
Assets.FontFiles = {
    EXPRESSWAY = MEDIA_PATH .. "fonts\\Expressway.ttf",
}

-- Custom font files load on first SetFont; text painted before that finishes stays blank
-- until the string changes again. STANDARD_TEXT_FONT is already loaded.
local fontFilesWarmed = false

---Loads every bundled font file so later FontStrings can paint immediately.
function Assets.PrewarmFontFiles()
    if fontFilesWarmed then
        return
    end
    if type(UIParent) ~= "table" and type(UIParent) ~= "userdata" then
        return
    end
    if not UIParent.CreateFontString then
        return
    end
    local warm = UIParent:CreateFontString(nil, "BACKGROUND")
    if not warm or not warm.SetFont then
        return
    end
    fontFilesWarmed = true
    if warm.SetPoint then
        warm:SetPoint("TOPLEFT", UIParent, "BOTTOMRIGHT", 100, -100)
    end
    if warm.SetAlpha then
        warm:SetAlpha(0)
    end
    for _, path in pairs(Assets.FontFiles) do
        warm:SetFont(path, 12, "")
        if warm.SetText then
            warm:SetText("0123456789")
        end
    end
end

Assets.PrewarmFontFiles()

Assets.Textures = {
    -- A plain white square; tinted with SetVertexColor or used as a backdrop for flat fills.
    WHITE = "Interface\\Buttons\\WHITE8x8",
    -- Built-in full-screen edge vignette; tinted with SetVertexColor and ADD blend.
    LOW_HEALTH = "Interface\\FullScreenTextures\\LowHealth",
    -- Soft vertical flare used as a progress-bar playhead glow (tinted, ADD blend).
    CASTING_SPARK = "Interface\\CastingBar\\UI-CastingBar-Spark",
    -- Horizontally and vertically feathered vertical beam (media/textures/soft_beam.tga).
    SOFT_BEAM = MEDIA_PATH .. "textures\\soft_beam",
    -- Dual-opposed 128x128 conical sheen arc for rotating frame highlights (media/textures/raid_frame_sheen.tga).
    FRAME_SHEEN = MEDIA_PATH .. "textures\\raid_frame_sheen",
    -- Backward-compatible alias for FRAME_SHEEN.
    RAID_FRAME_SHEEN = MEDIA_PATH .. "textures\\raid_frame_sheen",
    -- Built-in status-bar fills (also listed in STATUS_BAR_TEXTURES for pickers).
    STATUS_BAR = "Interface\\TargetingFrame\\UI-StatusBar",
    RAID_BAR = "Interface\\RaidFrame\\Raid-Bar-Hp-Fill",
    -- Mask texture that clips a texture to a circle.
    CIRCLE_MASK = "Interface\\CHARACTERFRAME\\TempPortraitAlphaMask",
    -- Rounded-square HUD chip (media/icons/interrupt_badge_ice_blue.tga).
    ROUNDED_SQUARE = MEDIA_PATH .. "icons\\interrupt_badge_ice_blue",
    -- White 64x64 rounded squares; tinted with SetVertexColor (border black, fill scheme).
    NAMEPLATE_ASSIGNMENT_BADGE_BORDER = MEDIA_PATH .. "icons\\nameplate_assignment_badge_border",
    NAMEPLATE_ASSIGNMENT_BADGE_FILL = MEDIA_PATH .. "icons\\nameplate_assignment_badge_fill",
    -- White-on-alpha handwritten checkmark (128x128); tint with SetVertexColor.
    CHECKMARK = MEDIA_PATH .. "icons\\checkmark",
    -- Faceted 64x32 downward dart for interrupt-chain playheads; tint with SetVertexColor.
    ARROW_DOWN = MEDIA_PATH .. "icons\\arrow_down",
    -- Yellow circular arrows for Ulatek P2.5 soak travel callouts (128x128 TGA).
    CLOCKWISE = MEDIA_PATH .. "icons\\clockwise",
    COUNTER_CLOCKWISE = MEDIA_PATH .. "icons\\counter_clockwise",
    -- White-on-alpha double chevrons for the Ulatek wave-order pad; tint with SetVertexColor.
    ARROW_DOUBLE_CHEVRON_LEFT = MEDIA_PATH .. "icons\\arrow_double_chevron_left",
    ARROW_DOUBLE_CHEVRON_RIGHT = MEDIA_PATH .. "icons\\arrow_double_chevron_right",
    -- White-on-alpha 8-dot dashed circle for the Ulatek boss-rise pad; tint with SetVertexColor.
    DASHED_CIRCLE_8_DOT = MEDIA_PATH .. "icons\\dashed_circle_8_dot",
    MINIMAP_HIGHLIGHT = "Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight",
    MINIMAP_BACKGROUND = "Interface\\Minimap\\UI-Minimap-Background",
    MINIMAP_BORDER = "Interface\\Minimap\\MiniMap-TrackingBorder",
}

---@class StatusBarTextureDef
---@field id string  Stable SavedVariables key; keep stable when renaming display labels.
---@field path string

---Built-in progress-bar fills. Append entries here to extend pickers; LSM statusbars are merged at runtime.
Assets.STATUS_BAR_TEXTURES = {
    { id = "flat", path = Assets.Textures.WHITE },
    { id = "default", path = Assets.Textures.STATUS_BAR },
    { id = "raid", path = Assets.Textures.RAID_BAR },
}

---SavedVariables default; matches the flat WHITE8x8 bar shipped with Aura Tracker.
Assets.STATUS_BAR_TEXTURE_DEFAULT = "flat"

Assets.Templates = {
    BACKDROP = "BackdropTemplate",
    SCROLL_BAR = "MinimalScrollBar",
    -- SecureActionButton runs the edge-marker callout macro.
    SECURE_ACTION_BUTTON = "SecureActionButtonTemplate,SecureHandlerBaseTemplate",
}

Assets.Glyphs = {
    CLOSE = "×",
    -- Em dash, so the stepper's minus reads at the same weight as +.
    DECREASE = "–",
    INCREASE = "+",
    -- Panel title-bar collapse / expand (same ASCII glyphs as the steppers).
    COLLAPSE = "―",
    EXPAND = "＋",
    -- Table header sort direction (AddonCheck results and similar).
    SORT_ASC = "▲",
    SORT_DESC = "▼",
}

-- Shared game textures used by floating overlays.
Assets.Icons = {
    WARNING = "Interface\\DialogFrame\\UI-Dialog-Icon-AlertNew",
    -- Blue information mark for neutral status lines.
    INFO = "Interface\\FriendsFrame\\InformationIcon",
    -- Standard placeholder when a spell ID has no resolvable icon.
    QUESTION_MARK = "Interface\\Icons\\INV_Misc_QuestionMark",
    -- Neutral clock (auction-house atlas). Not a warning mark.
    CLOCK = "auctionhouse-icon-clock",
    -- Native disclosure chevrons for collapsible sidebar groups.
    CHEVRON_DOWN = "uitools-icon-chevron-down",
    CHEVRON_RIGHT = "uitools-icon-chevron-right",
    -- Raid ready-check marks (AddonCheck status column).
    READY_CHECK_READY = "Interface\\RaidFrame\\ReadyCheck-Ready",
    READY_CHECK_NOT_READY = "Interface\\RaidFrame\\ReadyCheck-NotReady",
    READY_CHECK_WAITING = "Interface\\RaidFrame\\ReadyCheck-Waiting",
}

-- World markers share their icons with raid target icons.
Assets.WORLD_MARKER_ICONS = {
    STAR = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_1",
    CIRCLE = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_2",
    DIAMOND = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_3",
    TRIANGLE = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_4",
    MOON = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_5",
    SQUARE = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_6",
    CROSS = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_7",
    SKULL = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_8",
}

Assets.ROLE_ATLASES = {
    TANK = "groupfinder-icon-role-large-tank",
    HEALER = "groupfinder-icon-role-large-heal",
    DAMAGER = "groupfinder-icon-role-large-dps",
}
