local M = {}
function M.distance(x, z, a, b)
    return math.sqrt((x - a) ^ 2 + (z - b) ^ 2)
end
function M.ray(x, z, angle, d)
    local r = angle * math.pi / 180
    return x + math.cos(r) * d, z - math.sin(r) * d
end
function M.turn(current, wanted, maximum)
    local delta = (wanted - current + 180) % 360 - 180
    return (current + math.max(-maximum, math.min(maximum, delta))) % 360
end
function M.arc_point(cx, cz, radius, start, progress)
    local angle = start + progress
    return cx + radius * math.cos(angle), cz + radius * math.sin(angle)
end
function M.arc(cx, cz, sx, sz)
    local radius = M.distance(cx, cz, sx, sz)
    if radius < 0.1 then
        return nil
    end
    return {
        x = cx,
        z = cz,
        radius = radius,
        start = math.atan2(sz - cz, sx - cx),
        progress = 0,
        signed_progress = 0,
        direction = 1,
        angular_speed = math.min(4 / radius, math.pi / 2),
        actual_length = 0,
    }
end
function M.angle_delta(a, b)
    return (a - b + math.pi) % (2 * math.pi) - math.pi
end
function M.segment(px, pz, ax, az, bx, bz, r)
    local dx, dz = bx - ax, bz - az
    local n = dx * dx + dz * dz
    local u = n > 0 and math.max(0, math.min(1, ((px - ax) * dx + (pz - az) * dz) / n)) or 0
    return (px - ax - u * dx) ^ 2 + (pz - az - u * dz) ^ 2 <= r * r
end
function M.edge(chain, from, to, resource, owner, cast)
    return chain == "C1"
        and from == "M1"
        and to == "M4"
        and resource ~= nil
        and resource.owner == owner
        and resource.cast == cast
        and resource.state == "ground"
        and not resource.edge_used
        and resource.entity ~= nil
        and resource.entity:IsValid()
        and resource.entity._asc_ts_owner == owner
        and resource.entity._asc_ts_cast == cast
        and resource.entity.components.health ~= nil
        and not resource.entity.components.health:IsDead()
end
return M
