-- Ascension engine module: pure 2D geometry for ability footprints.
-- Lua 5.1 compatible (no math.atan2 dependency), no engine dependency.
--
-- Every footprint predicate here uses the SAME parameters the warning prefab
-- renders, so "what is drawn" and "what is hit" cannot drift apart. All angles
-- are radians, all distances are world units.

local M = {}

local TWOPI = math.pi * 2
M.TWOPI = TWOPI

--- math.atan2 for Lua 5.1 (DST provides it, lupa 5.1 does not).
function M.atan2(y, x)
    if x > 0 then
        return math.atan(y / x)
    elseif x < 0 then
        return math.atan(y / x) + (y >= 0 and math.pi or -math.pi)
    elseif y > 0 then
        return math.pi / 2
    elseif y < 0 then
        return -math.pi / 2
    end
    return 0
end

function M.dist2(ax, az, bx, bz)
    local dx, dz = bx - ax, bz - az
    return dx * dx + dz * dz
end

function M.dist(ax, az, bx, bz)
    return math.sqrt(M.dist2(ax, az, bx, bz))
end

--- Wrap an angle into (-pi, pi].
function M.wrap(a)
    a = a % TWOPI
    if a > math.pi then
        a = a - TWOPI
    end
    return a
end

--- Smallest signed difference a-b, wrapped.
function M.angle_diff(a, b)
    return M.wrap(a - b)
end

function M.angle_to(ax, az, bx, bz)
    return M.atan2(bz - az, bx - ax)
end

--- Circle of radius r centred (cx,cz).
function M.circle_hit(px, pz, cx, cz, r)
    return M.dist2(px, pz, cx, cz) <= r * r
end

--- Expanding ring: |dist - radius| <= thickness/2.
function M.ring_hit(px, pz, cx, cz, radius, thickness)
    local d = M.dist(px, pz, cx, cz)
    return math.abs(d - radius) <= (thickness * 0.5)
end

--- Annulus: inner <= dist <= outer.
function M.donut_hit(px, pz, cx, cz, inner, outer)
    local d = M.dist(px, pz, cx, cz)
    return d >= inner and d <= outer
end

--- Sector/wedge: within [angle0, angle0+arc] and dist <= range.
function M.sector_hit(px, pz, cx, cz, angle0, arc, range)
    local dx, dz = px - cx, pz - cz
    local d = math.sqrt(dx * dx + dz * dz)
    if d > range then
        return false
    end
    local a = M.atan2(dz, dx)
    -- distance from a to sector start, wrapped to [0, 2pi)
    local rel = (a - angle0) % TWOPI
    return rel <= arc
end

--- Rectangle lane: from origin (ox,oz) along unit dir (dx,dz),
-- forward length `length`, full width `width`.
function M.rect_hit(px, pz, ox, oz, dx, dz, length, width)
    local rx, rz = px - ox, pz - oz
    local fwd = rx * dx + rz * dz -- along direction
    local lat = -rx * dz + rz * dx -- perpendicular
    return fwd >= 0 and fwd <= length and math.abs(lat) <= width * 0.5
end

--- Parallel lane stripes running along (dx,dz) from origin.
-- `period` = lane_width + gap_width. Lanes occupy lateral offsets
-- [k*period, k*period+lane_width) for k in [0, lanes).
function M.lanes_hit(px, pz, ox, oz, dx, dz, length, lanes, lane_width, gap_width)
    local rx, rz = px - ox, pz - oz
    local fwd = rx * dx + rz * dz
    if fwd < 0 or fwd > length then
        return false
    end
    local lat = -rx * dz + rz * dx
    if lat < 0 then
        return false
    end
    local period = lane_width + gap_width
    if period <= 0 then
        return false
    end
    local k = math.floor(lat / period)
    if k >= lanes then
        return false
    end
    local within = lat - k * period
    return within <= lane_width
end

function M.in_band(v, lo, hi)
    return v >= lo and v <= hi
end

--- Deterministic uniform in [-0.5, 0.5) from an injected rng.
function M.jitter(rng)
    local r = rng or function()
        return 0.5
    end
    return r() - 0.5
end

return M
