-- Thin adapter around Blizzard's C_TradeSkillUI API and profession enums.
local _, ns = ...

local Profession = {}
ns.Api.Profession = Profession

local ProfessionEnum = Enum and Enum.Profession or {}

-- Resolved from Enum.Profession at load time so feature modules do not read WoW enums directly.
Profession.COOKING = ProfessionEnum.Cooking or 5
Profession.BLACKSMITHING = ProfessionEnum.Blacksmithing or 2

---Base profession enum value (`Enum.Profession.*`) for the currently open trade skill window, or nil.
---@return integer|nil
function Profession.GetCurrentBaseProfession()
    if not C_TradeSkillUI or type(C_TradeSkillUI.GetBaseProfessionInfo) ~= "function" then
        return nil
    end
    local info = C_TradeSkillUI.GetBaseProfessionInfo()
    if type(info) == "table" and type(info.profession) == "number" then
        return info.profession
    end
    return nil
end

---Calls `callback` when a trade skill / profession crafting window opens.
---@param callback fun()
---@return fun()  Unsubscribe; safe to call more than once.
function Profession.OnTradeSkillShow(callback)
    return ns.Api.GameEvents.Listen("TRADE_SKILL_SHOW", callback)
end
