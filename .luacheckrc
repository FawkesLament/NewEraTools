std = "lua51"
max_line_length = 120
exclude_files = { "Libs" }

globals = { "NewEraToolsDB", "NewEraToolsAPI" }

-- Frame and widget API: allowed in ui/, modules/**/ui/, and modules/**/*UI.lua.
local WIDGET_API = {
    "ColorPickerFrame",
    "CreateColor",
    "CreateFont",
    "CreateFrame",
    "GameTooltip",
    "GetCursorPosition",
    "GetPhysicalScreenSize",
    "IsMouseButtonDown",
    "IsShiftKeyDown",
    "Minimap",
    "ScrollUtil",
    "STANDARD_TEXT_FONT",
    "DAMAGE_TEXT_FONT",
    "UIParent",
    "UISpecialFrames",
}

-- Game state and actions: allowed only in api/.
local GAME_API = {
    "AnchorUtil",
    "AuraContainerSortDirection",
    "AuraContainerSortMethod",
    "C_AddOns",
    "C_ChallengeMode",
    "C_ChatInfo",
    "C_ClassColor",
    "C_CVar",
    "C_DateAndTime",
    "C_Container",
    "C_Item",
    "C_MythicPlus",
    "C_EncounterTimeline",
    "C_InstanceEncounter",
    "C_NamePlate",
    "C_PartyInfo",
    "C_PetBattles",
    "C_PetJournal",
    "C_PlayerInfo",
    "C_RestrictedActions",
    "C_SpecializationInfo",
    "C_Spell",
    "C_TTSSettings",
    "C_VoiceChat",
    "C_SpellBook",
    "C_Secrets",
    "C_StringUtil",
    "C_Timer",
    "C_TradeSkillUI",
    "C_UnitAuras",
    "debugstack",
    "InCinematic",
    "IsInCinematicScene",
    "GetClassInfo",
    "GetNumClasses",
    "GetNumSpecializations",
    "GetNumSpecializationsForClassID",
    "GetSpecialization",
    "GetSpecializationInfo",
    "GetSpecializationInfoByID",
    "GetSpecializationInfoForClassID",
    "GetSpellInfo",
    "LOCALIZED_CLASS_NAMES_MALE",
    "EJ_GetCurrentTier",
    "EJ_GetEncounterInfoByIndex",
    "EJ_GetInstanceByIndex",
    "EJ_GetNumTiers",
    "EJ_SelectInstance",
    "EJ_SelectTier",
    "Enum",
    "ERR_TRADE_COMPLETE",
    "GetInstanceInfo",
    "GetAverageItemLevel",
    "GetDetailedItemLevelInfo",
    "GetInventoryItemID",
    "GetInventoryItemLink",
    "GetInventorySlotInfo",
    "ItemLocation",
    "GetItemInfo",
    "ITEM_QUALITY_COLORS",
    "GetSubZoneText",
    "GetLocale",
    "GetNormalizedRealmName",
    "NUM_BAG_SLOTS",
    "GetContainerNumSlots",
    "GetContainerItemLink",
    "GetContainerItemID",
    "GetCVar",
    "GetNumGroupMembers",
    "GetRaidRosterInfo",
    "GetTime",
    "InCombatLockdown",
    "SetOverrideBindingClick",
    "ClearOverrideBindings",
    "hooksecurefunc",
    "IsInGroup",
    "IsInInstance",
    "IsInRaid",
    "IsFlying",
    "IsStealthed",
    "LE_GAME_ERR_TRADE_COMPLETE",
    "LE_PARTY_CATEGORY_HOME",
    "LE_PARTY_CATEGORY_INSTANCE",
    "LoggingCombat",
    "PlaySoundFile",
    "RAID_CLASS_COLORS",
    "RepopMe",
    "CreateMacro",
    "EditMacro",
    "GetFileIDFromPath",
    "GetMacroIndexByName",
    "GetMacroInfo",
    "GetNumMacros",
    "UPDATE_MACROS",
    "MAX_ACCOUNT_MACROS",
    "MAX_CHARACTER_MACROS",
    "GetRaidTargetIndex",
    "SendChatMessage",
    "SetCVar",
    "UnitAffectingCombat",
    "UnitCastingInfo",
    "UnitChannelInfo",
    "UnitCanAssist",
    "UnitCanAttack",
    "UnitIsEnemy",
    "UnitClass",
    "UnitClassBase",
    "UnitExists",
    "UnitGroupRolesAssigned",
    "UnitGUID",
    "UnitIsBossMob",
    "UnitIsDeadOrGhost",
    "UnitLevel",
    "UnitIsGroupAssistant",
    "UnitIsGroupLeader",
    "UnitName",
    "UnitOnTaxi",
    "UnitPowerType",
    "issecret",
    "issecretvalue",
    "issecure",
}

local function Concat(...)
    local result = {}
    for _, list in ipairs({ ... }) do
        for _, name in ipairs(list) do
            table.insert(result, name)
        end
    end
    return result
end

files["api"] = { read_globals = Concat(GAME_API, WIDGET_API), globals = { "_G", "SlashCmdList" } }
files["ui"] = { read_globals = WIDGET_API }
files["ui/RaidFrameHighlight.lua"] = { read_globals = Concat(WIDGET_API, { "LibStub" }) }
files["modules/**/*UI.lua"] = { read_globals = Concat(WIDGET_API, { "LibStub" }) }
files["modules/**/ui/**/*.lua"] = { read_globals = Concat(WIDGET_API, { "LibStub" }) }
files["services/SharedMedia.lua"] = { read_globals = { "LibStub" } }
files["modules/combat/aura_tracker/Media.lua"] = { read_globals = { "LibStub" } }
files["modules/combat/aura_tracker/Profile.lua"] = { read_globals = { "debugprofilestop" } }
files["tests"] = { std = "+busted" }
files["tests/ui"] = { std = "+busted", globals = { "CreateFrame", "DAMAGE_TEXT_FONT" } }
files["tests/run.lua"] = { globals = { "assert", "describe", "it", "before_each", "after_each" } }
