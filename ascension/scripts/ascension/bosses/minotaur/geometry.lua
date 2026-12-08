local M = {}
local PI = math.pi
M.INNER_RADIUS = 6.4
M.OUTER_RADIUS = 14
function M.wrap(a)
    return (a + PI) % (2 * PI) - PI
end
function M.xy(o, a, d)
    return { x = o.x + math.cos(a) * d, z = o.z + math.sin(a) * d }
end
function M.distance(a, b)
    return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2)
end
function M.angle(o, p)
    return math.atan2(p.z - o.z, p.x - o.x)
end
function M.inner(o, p, r)
    return M.distance(o, p) <= M.INNER_RADIUS + r
end
function M.gap(o, p, r, gap)
    local d = M.distance(o, p)
    return d > r and math.abs(M.wrap(M.angle(o, p) - gap)) + math.asin(math.min(1, r / d)) <= PI / 6
end
function M.outer(o, p, r, gap)
    local d = M.distance(o, p)
    local angle = math.abs(M.wrap(M.angle(o, p) - gap))
    if angle >= PI / 6 then
        return d + r >= M.INNER_RADIUS and d - r <= M.OUTER_RADIUS
    end
    -- Exact closest point to the two annular radial edges. A circle crossing
    -- the angular ray below the inner radius is not a hit on the outer ring.
    local delta = PI / 6 - angle
    local projection = math.max(M.INNER_RADIUS, math.min(M.OUTER_RADIUS, d * math.cos(delta)))
    return d * d + projection * projection - 2 * d * projection * math.cos(delta) <= r * r
end
function M.segment(a, b, p)
    local dx, dz = b.x - a.x, b.z - a.z
    local d = dx * dx + dz * dz
    local u = d > 0 and math.max(0, math.min(1, ((p.x - a.x) * dx + (p.z - a.z) * dz) / d)) or 0
    return M.distance({ x = a.x + dx * u, z = a.z + dz * u }, p)
end
function M.shoulder(o, axis, p, bossradius, playerradius)
    local dx, dz = p.x - o.x, p.z - o.z
    return dx * math.cos(axis) + dz * math.sin(axis) > 0
        and M.segment(o, M.xy(o, axis, 2.2), p) <= bossradius + playerradius
end
function M.edge(o, p, r, gap, sigma, bossradius)
    local d = M.distance(o, p)
    local side = M.wrap(M.angle(o, p) - gap) * sigma
    return d >= 2.5
        and d <= 4.5
        and side > 0
        and M.gap(o, p, r, gap)
        and M.shoulder(o, gap + sigma * 42 * PI / 180, p, bossradius, r)
end
function M.step_speed(t)
    local u = math.max(0, math.min(1, t / 0.8))
    return 2.2 * 6 * u * (1 - u) / 0.8
end
return M
