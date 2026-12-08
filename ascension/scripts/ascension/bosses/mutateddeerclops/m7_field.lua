-- One fixed catastrophe footprint, shared by native damage and client art.
local M = { RADIUS = 50, SECTORS = 4 }
function M.Bit(mask, index)
    return math.floor(mask / 2 ^ index) % 2 == 1
end
function M.Sector(x, z, cx, cz, angle)
    local a = (math.atan2(z - cz, x - cx) - angle) % (2 * math.pi)
    return math.min(3, math.floor(a / (math.pi / 2)))
end
function M.Contains(x, z, cx, cz, radius, angle, mask)
    return (x - cx) ^ 2 + (z - cz) ^ 2 <= radius * radius and M.Bit(mask, M.Sector(x, z, cx, cz, angle))
end
function M.Mask(sources, accept)
    local mask = 0
    for index = 0, 3 do
        if accept(sources[index + 1], index) then
            mask = mask + 2 ^ index
        end
    end
    return mask
end
return M
