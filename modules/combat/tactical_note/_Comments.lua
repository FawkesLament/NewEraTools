-- Tactical Note comment utilities: splits `--` full-line and end-of-line comments from raw lines.
local _, ns = ...
local Internals = ns.Modules.Internals("TacticalNote")

local Comments = {}
Internals.Comments = Comments

---Splits `rawLine` at the first `--` marker into `(codePart, commentPart, commentStart)`.
---When no `--` is present, returns `(rawLine, nil, nil)`.
---`commentStart` is the 1-based byte offset of `--` in `rawLine`.
---@param rawLine string
---@return string codePart, string|nil commentPart, integer|nil commentStart
function Comments.SplitLine(rawLine)
    local commentStart = rawLine:find("--", 1, true)
    if not commentStart then
        return rawLine, nil, nil
    end
    return rawLine:sub(1, commentStart - 1), rawLine:sub(commentStart), commentStart
end

---Returns `rawLine` with any `--` comment suffix removed.
---@param rawLine string
---@return string
function Comments.StripLine(rawLine)
    local commentStart = rawLine:find("--", 1, true)
    if not commentStart then
        return rawLine
    end
    return rawLine:sub(1, commentStart - 1)
end
