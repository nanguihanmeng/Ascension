local M = {}

local MIN_RANGE, MAX_RANGE = 4.5, 11
local SHOULDER, DEPTH, ESCAPE = 3, 1.2, 2
local SCAN_RADIUS, MAX_ENTITIES, MAX_PLAYERS = 18, 128, 64
local STEP, MARGIN = 0.5, 0.15
local CANT_TAGS = { "INLIMBO", "FX", "DECOR" }
local PATH = { ignorewalls = false, ignorecreep = true }

local function finite(n)
    return type(n) == "number" and n == n and n > -math.huge and n < math.huge
end

local function point(p)
    return type(p) == "table" and finite(p.x) and finite(p.z)
end

local function alive(inst)
    return inst ~= nil
        and inst:IsValid()
        and not inst:IsInLimbo()
        and inst.components.health ~= nil
        and not inst.components.health:IsDead()
end

local function player(inst)
    return alive(inst)
        and inst:HasTag("player")
        and not inst:HasTag("playerghost")
        and not inst:HasTag("ghost")
        and inst.components.combat ~= nil
end

local function position(inst)
    local x, _, z = inst.Transform:GetWorldPosition()
    return { x = x, z = z }
end

local function radius(inst)
    return math.max(0, inst:GetPhysicsRadius(0))
end

local function offset(p, dx, dz, distance)
    return { x = p.x + dx * distance, z = p.z + dz * distance }
end

local function distance_sq(p, a, b)
    local dx, dz = b.x - a.x, b.z - a.z
    local length_sq = dx * dx + dz * dz
    local t = length_sq > 0 and math.max(0, math.min(1, ((p.x - a.x) * dx + (p.z - a.z) * dz) / length_sq)) or 0
    local q = { x = a.x + dx * t, z = a.z + dz * t }
    return (p.x - q.x) ^ 2 + (p.z - q.z) ^ 2, q
end

local function on_ground(p, clearance)
    local map = TheWorld.Map
    for i = 0, 8 do
        local angle = i * math.pi / 4
        local x = p.x + (i == 8 and 0 or math.cos(angle) * clearance)
        local z = p.z + (i == 8 and 0 or math.sin(angle) * clearance)
        if not map:IsPassableAtPoint(x, 0, z) or map:IsPointNearHole(Vector3(x, 0, z)) then
            return false
        end
    end
    return true
end

local function ignored(inst, e, ignore)
    if e._asc_stalker_owner ~= inst then
        return false
    end
    if ignore == e or ignore[e] then
        return true
    end
    for _, value in ipairs(ignore) do
        if value == e then
            return true
        end
    end
    return false
end

local function blocked(inst, e, ignore)
    if
        e == inst
        or (ignore == nil and e._asc_stalker_owner == inst)
        or e == inst._asc_stalker_echo_owner
        or (ignore ~= nil and ignored(inst, e, ignore))
        or not e:IsValid()
        or e:IsInLimbo()
        or e:HasTag("player")
    then
        return false
    end
    if
        e:HasTag("fossilspike")
        or e:HasTag("groundspike")
        or e.prefab == "fossilspike"
        or e.prefab == "fossilspike2"
    then
        return true
    end
    return e.Physics ~= nil
        and e.Physics:IsActive()
        and checkbit(e.Physics:GetCollisionMask(), COLLISION.CHARACTERS)
        and radius(e) > 0
end

local function segment(a, b, clearance, blockers)
    local length = math.sqrt((b.x - a.x) ^ 2 + (b.z - a.z) ^ 2)
    local count = math.max(1, math.ceil(length / STEP))
    for i = 0, count do
        local t = i / count
        if not on_ground({ x = a.x + (b.x - a.x) * t, z = a.z + (b.z - a.z) * t }, clearance) then
            return false
        end
    end
    local dx, dz = length > 0 and (b.x - a.x) / length or 1, length > 0 and (b.z - a.z) / length or 0
    for side = -1, 1 do
        local aa, bb = offset(a, -dz, dx, clearance * side), offset(b, -dz, dx, clearance * side)
        if not TheWorld.Pathfinder:IsClear(aa.x, 0, aa.z, bb.x, 0, bb.z, PATH) then
            return false
        end
    end
    for _, e in ipairs(blockers) do
        if e:IsValid() and distance_sq(position(e), a, b) < (clearance + radius(e)) ^ 2 then
            return false
        end
    end
    return true
end

-- Only call at commitment points. One radius-18 query; over 128 entities fails closed.
function M.Clear(inst, plan)
    if
        not alive(inst)
        or not point(plan and plan.near)
        or not point(plan.far)
        or not point(plan.origin)
        or #AllPlayers > MAX_PLAYERS
    then
        return false
    end
    local a, b = plan.near, plan.far
    local center = { x = (a.x + b.x) / 2, z = (a.z + b.z) / 2 }
    local dx, dz = b.x - a.x, b.z - a.z
    local length = math.sqrt(dx * dx + dz * dz)
    if length < 1 or length > 7 then
        return false
    end
    dx, dz = dx / length, dz / length
    local nx, nz = -dz, dx
    local fx, fz = center.x - plan.origin.x, center.z - plan.origin.z
    local distance = math.sqrt(fx * fx + fz * fz)
    if distance < 1 or distance > MAX_RANGE then
        return false
    end
    fx, fz = fx / distance, fz / distance

    local clearance = 0.5 + MARGIN
    for _, p in ipairs(AllPlayers) do
        if player(p) and distance_sq(position(p), a, b) <= (ESCAPE + radius(p)) ^ 2 then
            clearance = math.max(clearance, radius(p) + MARGIN)
        end
    end
    if clearance > 2 then
        return false
    end
    local entities = TheSim:FindEntities(center.x, 0, center.z, SCAN_RADIUS, nil, CANT_TAGS)
    if #entities > MAX_ENTITIES then
        return false
    end
    local blockers = {}
    for _, e in ipairs(entities) do
        if blocked(inst, e) then
            blockers[#blockers + 1] = e
        end
    end
    if not segment(a, b, clearance, blockers) then
        return false
    end

    local past_a, past_b = offset(a, dx, dz, -1.5), offset(b, dx, dz, 1.5)
    for _, p in ipairs({ past_a, center, past_b }) do
        if not segment(offset(p, nx, nz, -ESCAPE), offset(p, nx, nz, ESCAPE), clearance, blockers) then
            return false
        end
    end
    for _, side in ipairs({ -1, 1 }) do
        if
            not segment(
                offset(past_a, nx, nz, ESCAPE * side),
                offset(past_b, nx, nz, ESCAPE * side),
                clearance,
                blockers
            )
        then
            return false
        end
    end
    local approach = offset(plan.origin, fx, fz, radius(inst) + clearance + 0.35)
    if not segment(center, approach, clearance, blockers) then
        return false
    end

    -- Each endangered player needs a real exit; the original target may already have left.
    for _, p in ipairs(AllPlayers) do
        if player(p) then
            local current, r = position(p), radius(p) + MARGIN
            local dsq, closest = distance_sq(current, a, b)
            if dsq <= (ESCAPE + r) ^ 2 then
                local exit_a = offset(closest, nx, nz, ESCAPE + r)
                local exit_b = offset(closest, nx, nz, -ESCAPE - r)
                if not segment(current, exit_a, r, blockers) and not segment(current, exit_b, r, blockers) then
                    return false
                end
            end
        end
    end
    return true
end

function M.Plan(inst, target)
    if not alive(inst) or not player(target) then
        return nil
    end
    local origin, center = position(inst), position(target)
    local fx, fz = center.x - origin.x, center.z - origin.z
    local distance = math.sqrt(fx * fx + fz * fz)
    if distance < MIN_RANGE or distance > MAX_RANGE then
        return nil
    end
    fx, fz = fx / distance, fz / distance
    local sx, sz = -fz, fx
    local plan = {
        near = { x = center.x - fx * DEPTH + sx * SHOULDER, z = center.z - fz * DEPTH + sz * SHOULDER },
        far = { x = center.x + fx * DEPTH - sx * SHOULDER, z = center.z + fz * DEPTH - sz * SHOULDER },
        origin = origin,
        forward = { x = fx, z = fz },
        perpendicular = { x = sx, z = sz },
        side = 1,
    }
    if M.Clear(inst, plan) then
        return plan
    end
end

-- Commitment-point only: one radius-18 query, at most 128 entities and 64 players.
-- Unlike C1's fixed needles, later chains must name each owned obstruction they ignore.
function M.Corridor(inst, a, b, width, ignore)
    if
        not alive(inst)
        or not point(a)
        or not point(b)
        or not finite(width)
        or width < 0
        or width > 4
        or #AllPlayers > MAX_PLAYERS
    then
        return false
    end
    local center = { x = (a.x + b.x) / 2, z = (a.z + b.z) / 2 }
    local origin = position(inst)
    local dx, dz = b.x - a.x, b.z - a.z
    local length = math.sqrt(dx * dx + dz * dz)
    if length > 12 or (center.x - origin.x) ^ 2 + (center.z - origin.z) ^ 2 > 12 ^ 2 then
        return false
    end
    dx, dz = length > 0 and dx / length or 1, length > 0 and dz / length or 0
    local nx, nz = -dz, dx
    local clearance = math.max(0.5, width / 2) + MARGIN
    local entities = TheSim:FindEntities(center.x, 0, center.z, SCAN_RADIUS, nil, CANT_TAGS)
    if #entities > MAX_ENTITIES then
        return false
    end
    ignore = type(ignore) == "table" and ignore or {}
    local blockers = {}
    for _, e in ipairs(entities) do
        if blocked(inst, e, ignore) then
            blockers[#blockers + 1] = e
        end
    end
    if not segment(a, b, clearance, blockers) then
        return false
    end
    local escape, open = ESCAPE + clearance, {}
    for _, side in ipairs({ -1, 1 }) do
        local aa, bb = offset(a, nx, nz, side * escape), offset(b, nx, nz, side * escape)
        open[side] = segment(aa, bb, clearance, blockers)
            and segment(a, aa, clearance, blockers)
            and segment(b, bb, clearance, blockers)
    end
    if not open[-1] and not open[1] then
        return false
    end
    for _, p in ipairs(AllPlayers) do
        if player(p) then
            local current, r = position(p), radius(p) + MARGIN
            local dsq, closest = distance_sq(current, a, b)
            if dsq <= (width / 2 + ESCAPE + r) ^ 2 then
                local can_exit = false
                for _, side in ipairs({ -1, 1 }) do
                    if open[side] and segment(current, offset(closest, nx, nz, side * (escape + r)), r, blockers) then
                        can_exit = true
                        break
                    end
                end
                if not can_exit then
                    return false
                end
            end
        end
    end
    return true
end

-- The native player roster is bounded; actual capsule contact includes each body's radius.
function M.Strike(inst, a, b, sweep_radius, damage, seen)
    if
        not alive(inst)
        or not point(a)
        or not point(b)
        or not finite(sweep_radius)
        or sweep_radius < 0
        or not finite(damage)
        or damage <= 0
        or type(seen) ~= "table"
        or #AllPlayers > MAX_PLAYERS
        or inst.components.combat == nil
    then
        return 0
    end
    local hits, combat = 0, inst.components.combat
    for _, victim in ipairs(AllPlayers) do
        if not alive(inst) then
            break
        end
        if
            player(victim)
            and not seen[victim]
            and combat:CanTarget(victim)
            and distance_sq(position(victim), a, b) <= (sweep_radius + radius(victim)) ^ 2 + 1e-8
        then
            seen[victim] = true
            hits = hits + 1
            victim.components.combat:GetAttacked(inst, damage)
        end
    end
    return hits
end

-- Angles are radians toward the committed support side; the other half stays empty.
function M.FanStrike(inst, origin, forward, side, reach, from_angle, to_angle, damage, seen)
    if
        not alive(inst)
        or not point(origin)
        or not point(forward)
        or (side ~= 1 and side ~= -1)
        or not finite(reach)
        or reach <= 0
        or not finite(from_angle)
        or not finite(to_angle)
        or from_angle < 0
        or to_angle < from_angle
        or to_angle > math.pi / 2
        or not finite(damage)
        or damage <= 0
        or type(seen) ~= "table"
        or #AllPlayers > MAX_PLAYERS
        or inst.components.combat == nil
    then
        return 0
    end
    local length = math.sqrt(forward.x ^ 2 + forward.z ^ 2)
    if length < 0.999 or length > 1.001 then
        return 0
    end
    local fx, fz = forward.x / length, forward.z / length
    local function tip(angle)
        return {
            x = origin.x + reach * (fx * math.cos(angle) - fz * side * math.sin(angle)),
            z = origin.z + reach * (fz * math.cos(angle) + fx * side * math.sin(angle)),
        }
    end
    local a, b = tip(from_angle), tip(to_angle)
    local hits, combat = 0, inst.components.combat
    for _, victim in ipairs(AllPlayers) do
        if not alive(inst) then
            break
        end
        if player(victim) and not seen[victim] and combat:CanTarget(victim) then
            local p, r = position(victim), radius(victim)
            local dx, dz = p.x - origin.x, p.z - origin.z
            local angle = math.atan2(side * (-fz * dx + fx * dz), fx * dx + fz * dz)
            local inside = angle >= from_angle and angle <= to_angle and dx * dx + dz * dz <= (reach + r) ^ 2
            if inside or distance_sq(p, origin, a) <= r * r or distance_sq(p, origin, b) <= r * r then
                seen[victim], hits = true, hits + 1
                victim.components.combat:GetAttacked(inst, damage)
            end
        end
    end
    return hits
end

function M.ArcStrike(inst, origin, axis, half_angle, from_radius, to_radius, edge, damage, seen, onhit)
    if not alive(inst) or #AllPlayers > MAX_PLAYERS or not point(origin) then
        return 0
    end
    local hits, combat = 0, inst.components.combat
    for _, victim in ipairs(AllPlayers) do
        if not alive(inst) then
            break
        end
        if player(victim) and not seen[victim] and combat:CanTarget(victim) then
            local p, r = position(victim), radius(victim)
            local dx, dz = p.x - origin.x, p.z - origin.z
            local distance = math.sqrt(dx * dx + dz * dz)
            local angle = math.abs((math.atan2(dz, dx) - axis + math.pi) % (2 * math.pi) - math.pi)
            if
                distance >= from_radius - edge - r
                and distance <= to_radius + edge + r
                and angle <= half_angle + math.atan2(r, math.max(0.05, distance))
            then
                seen[victim], hits = true, hits + 1
                local applied = victim.components.combat:GetAttacked(inst, damage)
                if onhit and applied ~= false and alive(victim) then
                    onhit(victim)
                end
            end
        end
    end
    return hits
end

return M
