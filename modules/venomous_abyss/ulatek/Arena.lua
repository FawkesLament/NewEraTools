-- Regular octagon arena for Ulatek: vertical sides, entrance on the bottom edge, markers on corners.
local _, ns = ...

local Ulatek = ns.Modules.Get("Ulatek")

---@class ArenaPoint
---@field x number
---@field y number  Up is positive.

local ARENA_SIDES = 8
-- Bottom horizontal edge of the octagon (vertices 7–8).
local ENTRANCE_EDGE = 7
-- Vertical edges: 1 is +X (right of the entrance), 5 is -X.
local RIGHT_EDGE = 1
local LEFT_EDGE = 5
-- Clock hours moving clockwise around the 8 corners starting just clockwise of the 12-o'clock boss edge.
local CLOCK_HOURS = { 1, 2, 4, 5, 7, 8, 10, 11 }
local BOSS_SIDE_EDGE = {
    [Ulatek.P2_GROUP_LEFT] = LEFT_EDGE,
    [Ulatek.P2_GROUP_RIGHT] = RIGHT_EDGE,
}

Ulatek.ARENA_SIDES = ARENA_SIDES
Ulatek.ENTRANCE_EDGE = ENTRANCE_EDGE
Ulatek.RIGHT_EDGE = RIGHT_EDGE
Ulatek.LEFT_EDGE = LEFT_EDGE

---@param corner integer
---@return boolean
function Ulatek.IsArenaCorner(corner)
    return type(corner) == "number" and corner >= 1 and corner <= ARENA_SIDES and corner % 1 == 0
end

---Corners of the arena, a regular octagon with vertical edges on the left and right. Centered on the
---origin with an apothem of 1, so every edge lies 1 from the center. Listed counterclockwise from the
---bottom corner of the right edge, which makes edge 7 the bottom (entrance).
---@return ArenaPoint[]
function Ulatek:GetArenaVertices()
    local halfAngle = math.pi / ARENA_SIDES
    local radius = 1 / math.cos(halfAngle)
    local vertices = {}
    for index = 1, ARENA_SIDES do
        local angle = (2 * index - 3) * halfAngle
        vertices[index] = { x = radius * math.cos(angle), y = radius * math.sin(angle) }
    end
    return vertices
end

---Vertex `corner` (1–ARENA_SIDES) of the octagon.
---@param corner integer
---@return ArenaPoint
function Ulatek:GetCornerPoint(corner)
    assert(Ulatek.IsArenaCorner(corner), "Invalid corner: " .. tostring(corner))
    return self:GetArenaVertices()[corner]
end

---@alias UlatekCornerWalk "clockwise"|"counterClockwise"|"diagonal"

---Shorter walk around the octagon from `from` to `to`, returning direction and edge count.
---Vertex indices increase counter-clockwise.
---@param from integer
---@param to integer
---@return UlatekCornerWalk, integer
function Ulatek.CornerWalk(from, to)
    assert(Ulatek.IsArenaCorner(from), "Invalid corner: " .. tostring(from))
    assert(Ulatek.IsArenaCorner(to), "Invalid corner: " .. tostring(to))
    local ccw = (to - from) % ARENA_SIDES
    if ccw == 0 or ccw == ARENA_SIDES / 2 then
        return "diagonal", ccw
    end
    local cw = ARENA_SIDES - ccw
    if ccw < cw then
        return "counterClockwise", ccw
    end
    return "clockwise", cw
end

---Clock hour (1, 2, 4, 5, 7, 8, 10, 11) of `corner` when facing the boss on `bossSide` as 12 o'clock.
---@param corner integer
---@param bossSide "left"|"right"
---@return integer
function Ulatek.CornerClockHour(corner, bossSide)
    assert(Ulatek.IsArenaCorner(corner), "Invalid corner: " .. tostring(corner))
    local edge = BOSS_SIDE_EDGE[bossSide]
    assert(edge, "Invalid boss side: " .. tostring(bossSide))
    return CLOCK_HOURS[(edge - corner) % ARENA_SIDES + 1]
end

---Midpoint of arena edge `edge` (1–ARENA_SIDES). For an apothem of 1 this lies on the outward bisector.
---@param edge integer
---@return ArenaPoint
function Ulatek:GetEdgeMidpoint(edge)
    assert(Ulatek.IsArenaCorner(edge), "Invalid edge: " .. tostring(edge))
    local vertices = self:GetArenaVertices()
    local from, to = vertices[edge], vertices[edge % ARENA_SIDES + 1]
    return { x = (from.x + to.x) / 2, y = (from.y + to.y) / 2 }
end
