-- Boss-local frozen fan geometry. No scheduler, renderer, target or input access.
local C = require("ascension.bosses.minotaur.config")
local M = {}
function M.make(origin, aim, real_slot)
    assert(real_slot >= 1 and real_slot <= 3 and real_slot == math.floor(real_slot))
    local out = {}
    for i, angle in ipairs(C.stone_angles) do
        local r = angle * math.pi / 180
        local f = C.stone_distance * math.cos(r)
        local side = C.stone_distance * math.sin(r)
        local x, z = origin.x + aim.dx * f + aim.dz * side, origin.z + aim.dz * f - aim.dx * side
        local mx, mz = x + aim.dx * 2.5, z + aim.dz * 2.5
        if i == 1 then
            mx = mx - aim.dz * 1.5
            mz = mz + aim.dx * 1.5
        end
        out[i] = { slot = i, real = i == real_slot, x = x, z = z, angle = angle, marker_x = mx, marker_z = mz }
    end
    return out
end
function M.segment_distance_sq(p, a, b)
    local dx, dz = b.x - a.x, b.z - a.z
    local n = dx * dx + dz * dz
    local u = n > 0 and math.max(0, math.min(1, ((p.x - a.x) * dx + (p.z - a.z) * dz) / n)) or 0
    return (p.x - a.x - u * dx) ^ 2 + (p.z - a.z - u * dz) ^ 2
end
return M
