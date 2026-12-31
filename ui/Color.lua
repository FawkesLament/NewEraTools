local _, ns = ...

local Color = {}
ns.Color = Color

---@class RgbColor
---@field r number
---@field g number
---@field b number

---Clamps r/g/b to 0–1. Returns nil when the value is not a usable color table.
---@param color any
---@return RgbColor|nil
function Color.Normalize(color)
    if type(color) ~= "table" then
        return nil
    end
    local r, g, b = color.r, color.g, color.b
    if type(r) ~= "number" or type(g) ~= "number" or type(b) ~= "number" then
        return nil
    end
    return {
        r = math.min(math.max(r, 0), 1),
        g = math.min(math.max(g, 0), 1),
        b = math.min(math.max(b, 0), 1),
    }
end

---@param a RgbColor
---@param b RgbColor
---@return boolean
function Color.Equal(a, b)
    return a.r == b.r and a.g == b.g and a.b == b.b
end

---Copies r/g/b from `color` into `saved` in place.
---@param saved RgbColor
---@param color RgbColor
function Color.Copy(saved, color)
    saved.r, saved.g, saved.b = color.r, color.g, color.b
end

---Formats a 0–1 RGB color table as a lowercase 6-char hex string (RRGGBB).
---@param color table
---@return string
function Color.ToHex(color)
    local rgb = Color.Normalize(color)
    assert(rgb, "Bad hex color")
    return string.format(
        "%02x%02x%02x",
        math.floor(rgb.r * 255 + 0.5),
        math.floor(rgb.g * 255 + 0.5),
        math.floor(rgb.b * 255 + 0.5)
    )
end

---Wraps `text` in a WoW color escape using 0–1 `color` channels.
---@param color table
---@param text string
---@return string
function Color.Wrap(color, text)
    assert(type(text) == "string", "Bad wrap text")
    return string.format("|cff%s%s|r", Color.ToHex(color), text)
end
