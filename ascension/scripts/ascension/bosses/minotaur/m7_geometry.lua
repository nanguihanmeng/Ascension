-- Cast-local metres; independent of camera, target motion and rendering.
local M = { RADIUS = 34, END = 22.5, RECOVERY = 8 }
function M.localpoint(c, p)
    local x, z = p.x - c.origin.x, p.z - c.origin.z
    return x * math.cos(c.axis) + z * math.sin(c.axis), (-x * math.sin(c.axis) + z * math.cos(c.axis)) * c.sigma
end
function M.world(c, x, z)
    z = z * c.sigma
    return {
        x = c.origin.x + x * math.cos(c.axis) - z * math.sin(c.axis),
        z = c.origin.z + x * math.sin(c.axis) + z * math.cos(c.axis),
    }
end
local function rect(x, z, r, a, b, d, e)
    return x >= a + r and x <= b - r and z >= d + r and z <= e - r
end
function M.left(x, z, r)
    return rect(x, z, r, 0.5, 3.5, 3.5, 7)
end
function M.right(x, z, r)
    return rect(x, z, r, 0.5, 3.5, -7, -3.5)
end
function M.danger(c, p, r, pulse)
    local x, z = M.localpoint(c, p)
    local d = math.sqrt(x * x + z * z)
    if pulse == "p1a" or pulse == "p1b" then
        return d <= 18 + r and not M.left(x, z, r)
    end
    if pulse == "p2a" then
        return d <= 18 + r and not (M.left(x, z, r) or M.right(x, z, r) or (c.gate and rect(x, z, r, 0.5, 3.5, -7, 7)))
    end
    if pulse == "p2b" then
        return d <= 18 + r and not M.right(x, z, r)
    end
    local n = tonumber(pulse:match("^p3(%d)$"))
    if n then
        return (x - 6) ^ 2 + z * z <= (({ 4, 9, 11 })[n] + r) ^ 2
    end
    if pulse == "p4a" or pulse == "p4b" then
        return d <= 34 + r and (r >= 1.5 or (x - 6) ^ 2 + (z + 12) ^ 2 > (1.5 - r) ^ 2)
    end
    return false
end
return M
