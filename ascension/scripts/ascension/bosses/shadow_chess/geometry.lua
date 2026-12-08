local M = { HALF_WIDTH = 1.2, REACH = 3, MIN_TRACK = 3 }
local PATH = { ignorewalls = false, ignorecreep = true }
local EXCLUDED = { "INLIMBO", "FX", "DECOR", "player", "shadowchesspiece" }
local QUARTER = math.pi / 4

function M.Point(inst)
    local x, y, z = inst.Transform:GetWorldPosition()
    return { x = x, y = y, z = z }
end

function M.Offset(p, dx, dz, amount)
    return { x = p.x + dx * amount, z = p.z + dz * amount }
end

function M.DistSq(a, b)
    return (a.x - b.x) ^ 2 + (a.z - b.z) ^ 2
end

function M.Axis(a, b)
    local length = math.sqrt(M.DistSq(a, b))
    if length < 0.001 then
        return 1, 0, 0
    end
    return (b.x - a.x) / length, (b.z - a.z) / length, length
end

function M.Project(plan, p)
    local x, z = p.x - plan.a.x, p.z - plan.a.z
    return x * plan.dx + z * plan.dz, x * plan.nx + z * plan.nz
end

local function land(x, z)
    local map = TheWorld.Map
    return map:IsPassableAtPoint(x, 0, z)
        and not map:IsPointNearHole(Vector3(x, 0, z))
        and map:GetPlatformAtPoint(x, z) == nil
end

function M.Blockers(p, radius, ignore)
    local entities = TheSim:FindEntities(p.x, 0, p.z, radius, nil, EXCLUDED)
    if #entities > 96 then
        return nil
    end
    local blockers = {}
    for _, entity in ipairs(entities) do
        if
            entity ~= ignore
            and entity.Physics ~= nil
            and entity.Physics:IsActive()
            and checkbit(entity.Physics:GetCollisionMask(), COLLISION.CHARACTERS)
        then
            local r = entity:GetPhysicsRadius(0)
            if r > 0 then
                local point = M.Point(entity)
                point.radius = r
                blockers[#blockers + 1] = point
            end
        end
    end
    return blockers
end

function M.Clear(a, b, clearance, blockers)
    if blockers == nil then
        return false
    end
    local dx, dz, length = M.Axis(a, b)
    local samples = math.max(1, math.ceil(length / 0.55))
    for side = -1, 1 do
        local ax, az = a.x - dz * clearance * side, a.z + dx * clearance * side
        local bx, bz = b.x - dz * clearance * side, b.z + dx * clearance * side
        for step = 0, samples do
            local t = step / samples
            if not land(ax + (bx - ax) * t, az + (bz - az) * t) then
                return false
            end
        end
        if length > 0.05 and not TheWorld.Pathfinder:IsClear(ax, 0, az, bx, 0, bz, PATH) then
            return false
        end
    end
    for _, p in ipairs(blockers) do
        local along = math.max(0, math.min(length, (p.x - a.x) * dx + (p.z - a.z) * dz))
        if M.DistSq(p, M.Offset(a, dx, dz, along)) < (p.radius + clearance) ^ 2 then
            return false
        end
    end
    return true
end

function M.RookPlan(inst, target, half_width)
    local a, p = M.Point(inst), M.Point(target)
    local dx, dz, distance = M.Axis(a, p)
    if distance < 3.5 or distance > 8.5 or math.abs(a.y) > 0.2 or math.abs(p.y) > 0.2 then
        return
    end
    local blockers = M.Blockers(M.Offset(a, dx, dz, 3), 12, inst)
    local radius = math.max(half_width or M.HALF_WIDTH, inst:GetPhysicsRadius(0))
    local endpoint, length = a, 0
    for step = 1, 16 do
        local nextpoint = M.Offset(a, dx, dz, step * 0.5)
        if not M.Clear(endpoint, nextpoint, radius, blockers) then
            break
        end
        endpoint, length = nextpoint, step * 0.5
    end
    if length < 0.5 then
        return
    end
    -- Keep a genuine walkable side at the target-side section of the charge.
    local cross = M.Offset(a, dx, dz, math.min(distance, length))
    for _, side in ipairs({ -1, 1 }) do
        local exit = M.Offset(cross, -dz, dx, side * 3.5)
        if M.Clear(cross, exit, 0.45, blockers) then
            return {
                a = a,
                b = endpoint,
                dx = dx,
                dz = dz,
                nx = -dz,
                nz = dx,
                length = length,
                radius = radius,
                half_width = half_width,
            }
        end
    end
end

function M.FootPlan(rook, knight)
    local p = M.Point(knight)
    local _, offset = M.Project(rook, p)
    if math.abs(offset) < M.HALF_WIDTH + 0.25 then
        return nil, "knight-inner-side"
    end
    local side = offset > 0 and 1 or -1
    local toe = M.Offset(M.Offset(rook.a, rook.dx, rook.dz, 0.8), rook.nx, rook.nz, side * 2.05)
    if M.DistSq(p, toe) > 2.25 ^ 2 or math.abs(p.y) > 0.2 then
        return nil, "knight-too-far"
    end
    return { foot = toe, side = side, dx = rook.nx * side, dz = rook.nz * side }
end

function M.KnightClear(rook, plan, current, knight)
    local blockers = M.Blockers(plan.foot, 8, knight)
    local near = M.Offset(rook.a, rook.dx, rook.dz, -0.75)
    local far = M.Offset(rook.a, rook.dx, rook.dz, 3.5)
    if
        not M.Clear(current, plan.foot, math.max(0.35, knight:GetPhysicsRadius(0)), blockers)
        or not M.Clear(near, far, 1.25, blockers)
    then
        return false
    end
    -- The bisector and the two outside edges stay on land. Players retain the
    -- independent 2.5-unit corridor along the old axis.
    local angle = math.atan2(plan.dz, plan.dx)
    for step = -1, 1 do
        local ray = angle + QUARTER * step
        if not M.Clear(plan.foot, M.Offset(plan.foot, math.cos(ray), math.sin(ray), M.REACH), 0.15, blockers) then
            return false
        end
    end
    return true
end

function M.RookContact(rook, first, last, p)
    local along, offset = M.Project(rook, p)
    return math.abs(p.y) <= 0.35
        and along >= first
        and along <= last
        and math.abs(offset) <= (rook.half_width or M.HALF_WIDTH)
end

function M.KnightContact(rook, plan, first, last, p)
    if math.abs(p.y) > 0.35 or M.DistSq(p, plan.foot) > M.REACH ^ 2 then
        return false
    end
    local _, offset = M.Project(rook, p)
    if offset * plan.side < M.HALF_WIDTH then
        return false
    end
    local x, z = p.x - plan.foot.x, p.z - plan.foot.z
    local angle = math.atan2(plan.dx * z - plan.dz * x, plan.dx * x + plan.dz * z)
    return angle >= first and angle <= last
end

function M.Ray(plan, angle)
    local axis = math.atan2(plan.dz, plan.dx) + angle
    return math.cos(axis), math.sin(axis)
end

return M
