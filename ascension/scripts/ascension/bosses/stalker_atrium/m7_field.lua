local M = {}
local MAX_PLAYERS, MAX_BLOCKERS = 64, 192
local WIDTH, FRONT, BACK, HALF = 1.8, 17, 27, 26
local CANT = { "INLIMBO", "FX", "DECOR" }
local PATH = { ignorewalls = false, ignorecreep = true }
local BANDS = {
    knee = { radius = 7, gap = 0, damage = 490 },
    shoulder = { radius = 12, gap = 2.7, damage = 380 },
    peak = { gap = 5.9, damage = 620 },
    tail1 = { gap = 8.5, damage = 620 },
    tail2 = { gap = 11.2, damage = 620 },
}

local function position(e)
    local x, _, z = e.Transform:GetWorldPosition()
    return { x = x, z = z }
end

local function length(x, z)
    return math.sqrt(x * x + z * z)
end

function M.Mix(a, b, t)
    return { x = a.x + (b.x - a.x) * t, z = a.z + (b.z - a.z) * t }
end

function M.Point(r, d, s)
    return { x = r.origin.x + r.fx * d + r.sx * s, z = r.origin.z + r.fz * d + r.sz * s }
end

local function ground(x, z)
    return TheWorld.Map:IsPassableAtPoint(x, 0, z) and not TheWorld.Map:IsPointNearHole(Vector3(x, 0, z))
end

local function live(e)
    return e and e:IsValid() and not e:IsInLimbo() and e.components.health and not e.components.health:IsDead()
end

local function distance_to(p, a, b)
    local x, z = b.x - a.x, b.z - a.z
    local offsetx, offsetz = p.x - a.x, p.z - a.z
    local len = x * x + z * z
    local t = len > 0 and math.max(0, math.min(1, (offsetx * x + offsetz * z) / len)) or 0
    return length(offsetx - x * t, offsetz - z * t)
end

local function blocked(inst, e)
    if e == inst or not e:IsValid() or e:IsInLimbo() or e:HasTag("player") then
        return false
    end
    return e.prefab == "fossilspike"
        or e.prefab == "fossilspike2"
        or e:HasTag("groundspike")
        or (
            e.Physics
            and e.Physics:IsActive()
            and e:GetPhysicsRadius(0) > 0
            and checkbit(e.Physics:GetCollisionMask(), COLLISION.CHARACTERS)
        )
end

-- At commitment and phase boundaries only, one bounded local blocker scan per leg.
local function leg(inst, a, b, half)
    local dx, dz = b.x - a.x, b.z - a.z
    local len = length(dx, dz)
    if len > 24 then
        return false
    end
    local nx, nz = len > 0.01 and -dz / len or 0, len > 0.01 and dx / len or 1
    local mid = M.Mix(a, b, 0.5)
    local entities = TheSim:FindEntities(mid.x, 0, mid.z, math.min(16, len * 0.5 + half + 2), nil, CANT)
    if #entities > MAX_BLOCKERS then
        return false
    end
    for _, e in ipairs(entities) do
        if blocked(inst, e) and distance_to(position(e), a, b) < half + e:GetPhysicsRadius(0) then
            return false
        end
    end
    local n = math.max(1, math.ceil(len / 0.6))
    for i = 0, n do
        local p = M.Mix(a, b, i / n)
        for j = -1, 1 do
            if not ground(p.x + nx * j * half, p.z + nz * j * half) then
                return false
            end
        end
    end
    for j = -1, 1 do
        local ox, oz = nx * j * half, nz * j * half
        if not TheWorld.Pathfinder:IsClear(a.x + ox, 0, a.z + oz, b.x + ox, 0, b.z + oz, PATH) then
            return false
        end
    end
    return true
end

function M.OutboundClear(inst, r)
    return leg(inst, r.seam, r.seam_mid, WIDTH) and leg(inst, r.seam_mid, r.out, WIDTH)
end

function M.Contact(inst, marker, point)
    if not marker or not marker:IsValid() then
        return false
    end
    local x, y, z = marker.Transform:GetWorldPosition()
    return math.abs(y) <= 0.15 and length(x - point.x, z - point.z) <= 0.20 and ground(x, z)
end

function M.Build(inst, target)
    if not live(inst) or not live(target) or #AllPlayers > MAX_PLAYERS then
        return
    end
    local origin, center = position(inst), position(target)
    local dx, dz = center.x - origin.x, center.z - origin.z
    local d = length(dx, dz)
    if d < 4.5 or d > 8.5 then
        return
    end
    for _, mirror in ipairs({ false, true }) do
        local sign = mirror and -1 or 1
        local r = {
            origin = origin,
            center = center,
            fx = dx / d,
            fz = dz / d,
            sx = -dz / d * sign,
            sz = dx / d * sign,
            mirror = mirror,
            depth = d,
            radius = 0.74,
            damage = 220,
        }
        local function pt(a, b)
            return M.Point(r, a, b)
        end
        r.palm, r.palm2 = pt(1.25, 1.24), pt(1.15, -1.28)
        r.from, r.to = pt(2.10, 1.40), pt(d + 2.10, -2.45)
        r.curtain, r.rip = pt(d + 0.70, 0.22), pt(d - 0.75, 1.50)
        r.shade, r.seam = pt(d - 0.8, -5.1), pt(d + 2.1, -4.45)
        r.cross, r.diagonal = pt(d, -3.25), pt(d - 2.2, -2.65)
        r.lane1, r.lane2 = pt(d + 1.55, 0.62), pt(d + 1.08, -0.80)
        r.ex, r.ez = 0.8 * r.fx - 0.6 * r.sx, 0.8 * r.fz - 0.6 * r.sz
        r.exit = pt(d + 7.8, -8.73)
        local outer = (FRONT - 2.1) / 0.8 + 2.3
        r.out = { x = r.seam.x + r.ex * outer, z = r.seam.z + r.ez * outer }
        r.seam_mid = M.Mix(r.seam, r.out, 0.54)
        if
            leg(inst, r.palm, r.from, 0.58)
            and leg(inst, r.from, r.to, 0.95)
            and leg(inst, r.palm, r.lane1, 0.94)
            and leg(inst, r.palm2, r.lane2, 0.94)
            and leg(inst, r.to, r.curtain, 0.85)
            and leg(inst, r.to, r.rip, 1.05)
            and leg(inst, r.cross, r.diagonal, 0.86)
            and leg(inst, r.diagonal, r.seam, 0.85)
            and M.OutboundClear(inst, r)
            and leg(inst, r.seam, center, 0.82)
        then
            local group = true
            for _, p in ipairs(AllPlayers) do
                if
                    live(p)
                    and p:HasTag("player")
                    and not p:HasTag("playerghost")
                    and inst:IsNearAtrium(p)
                    and not leg(inst, position(p), r.cross, 0.84)
                then
                    group = false
                    break
                end
            end
            if group then
                return r
            end
        end
    end
end

function M.Band(r, phase, p)
    local band = BANDS[phase]
    if not band then
        return false
    end
    local cx, cz = p.x - r.center.x, p.z - r.center.z
    local d, s = cx * r.fx + cz * r.fz, cx * r.sx + cz * r.sz
    if d > FRONT or d < -BACK or math.abs(s) > HALF or (band.radius and d * d + s * s > band.radius ^ 2) then
        return false
    end
    local dx, dz = p.x - r.seam.x, p.z - r.seam.z
    local along, across = dx * r.ex + dz * r.ez, dx * r.ez - dz * r.ex
    return not (along >= band.gap and math.abs(across) <= WIDTH)
end

function M.Strike(inst, r, phase, seen)
    if not live(inst) or #AllPlayers > MAX_PLAYERS then
        return 0
    end
    seen = seen or {}
    local count = 0
    for _, p in ipairs(AllPlayers) do
        if
            live(p)
            and not seen[p]
            and p:HasTag("player")
            and not p:HasTag("playerghost")
            and p.components.combat
            and inst.components.combat:CanTarget(p)
        then
            local foot = position(p)
            if M.Band(r, phase, foot) and ground(foot.x, foot.z) then
                seen[p] = true
                count = count + 1
                p.components.combat:GetAttacked(inst, BANDS[phase].damage)
            end
        end
    end
    return count
end

function M.Mask(r, phase)
    return {
        x = r.center.x,
        z = r.center.z,
        fx = r.fx,
        fz = r.fz,
        sx = r.sx,
        sz = r.sz,
        half = HALF,
        front = FRONT,
        back = BACK,
        openx = r.seam.x,
        openz = r.seam.z,
        ex = r.ex,
        ez = r.ez,
        width = WIDTH,
        gap = BANDS[phase].gap,
        radius = BANDS[phase].radius,
    }
end

return M
