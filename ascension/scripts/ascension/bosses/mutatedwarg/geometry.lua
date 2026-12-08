local M = {}
function M.capsule(px, pz, ax, az, bx, bz, r)
    local dx, dz = bx - ax, bz - az
    local n = dx * dx + dz * dz
    local u = n > 0 and math.max(0, math.min(1, ((px - ax) * dx + (pz - az) * dz) / n)) or 0
    return (px - ax - u * dx) ^ 2 + (pz - az - u * dz) ^ 2 <= r * r
end
function M.ray(x, z, angle, d)
    angle = angle * math.pi / 180
    return x + math.cos(angle) * d, z - math.sin(angle) * d
end
function M.turn(a, b, max)
    local d = (b - a + 180) % 360 - 180
    return a + math.max(-max, math.min(max, d))
end
function M.allowed(chain, from, to, source, pressure, emitted)
    if chain == "C1" and from == "M1" and to == "M4" then
        return source >= 2
    end
    if chain == "C1" and from == "M4" and to == "M6" then
        return pressure >= 2 and emitted == true
    end
    if chain == "C2" and from == "M3" and to == "M5" then
        return source >= 2
    end
    if chain == "C3" and from == "M2" and to == "M4" then
        return source >= 2
    end
    return false
end
return M
