local _, ns = ...

local Position = {}
ns.Position = Position

---Whether `position` is a saved floating-window / bar anchor table.
---@param position any
---@return boolean
function Position.IsValid(position)
    return type(position) == "table"
        and type(position.point) == "string"
        and type(position.relativePoint) == "string"
        and type(position.x) == "number"
        and type(position.y) == "number"
end

---Factory anchor shared by HitTimeline instances. Returns a fresh table on every call.
---@return FloatingWindowPosition
function Position.DefaultHitTimeline()
    return { point = "CENTER", relativePoint = "CENTER", x = 0, y = 150 }
end
