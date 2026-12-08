-- Server-only contact gate. The caller owns animation, front movement and scheduling.
local M = {}
local MAX_RESOURCES, MAX_TASKS, MAX_PLAYERS, MAX_OBJECTS = 96, 32, 64, 128
local CONTACT, ENDPOINT, TRACK, GROUND_HEIGHT, MAX_STEP = 0.20, 0.20, 0.15, 0.15, 2
local CANT_TAGS = { "INLIMBO", "FX", "DECOR" }
local PATH = { ignorewalls = false, ignorecreep = true }

local function finite(n)
    return type(n) == "number" and n == n and n > -math.huge and n < math.huge
end

local function point(p)
    return type(p) == "table" and finite(p.x) and finite(p.z)
end

local function copy(p)
    return { x = p.x, z = p.z }
end
local function distance(a, b)
    return (a.x - b.x) ^ 2 + (a.z - b.z) ^ 2
end
local function valid(e)
    return e ~= nil and e:IsValid() and not e:IsInLimbo()
end

local function position(e)
    local x, y, z = e.Transform:GetWorldPosition()
    return { x = x, y = y, z = z }
end

local function grounded(e)
    local p = position(e)
    return point(p) and finite(p.y) and math.abs(p.y) <= GROUND_HEIGHT
end

local function living(e)
    return valid(e) and e.components.health ~= nil and not e.components.health:IsDead()
end

local function current(cast)
    return type(cast) == "table"
        and valid(cast.owner)
        and not cast.closed
        and cast.owner._asc_stalker_m7_slice == cast
        and TheWorld.ismastersim
end

local function owned(cast, e)
    return valid(e)
        and e._asc_stalker_m7_slice == cast
        and (e.components.health == nil or not e.components.health:IsDead())
end

local function endpoints(cast)
    return owned(cast, cast.near)
        and owned(cast, cast.far)
        and grounded(cast.near)
        and grounded(cast.far)
        and distance(position(cast.near), cast.from) <= ENDPOINT ^ 2
        and distance(position(cast.far), cast.to) <= ENDPOINT ^ 2
end

local function segment_distance(p, a, b)
    local dx, dz = b.x - a.x, b.z - a.z
    local length = dx * dx + dz * dz
    local t = length > 0 and math.max(0, math.min(1, ((p.x - a.x) * dx + (p.z - a.z) * dz) / length)) or 0
    return distance(p, { x = a.x + dx * t, z = a.z + dz * t })
end

-- Called only for real front samples, at most once per simulation frame (30 Hz).
-- One local radius <=12 query, <=128 objects, <=64 players; no global entity scan.
local function clear(cast, a, b, radius, contact)
    local width = radius + TRACK
    local length = math.sqrt(distance(a, b))
    local steps = math.max(1, math.ceil(length / 0.5))
    for i = 0, steps do
        local t = i / steps
        for j = 0, 8 do
            local angle = j * math.pi / 4
            local x = a.x + (b.x - a.x) * t + (j == 8 and 0 or math.cos(angle) * width)
            local z = a.z + (b.z - a.z) * t + (j == 8 and 0 or math.sin(angle) * width)
            if not TheWorld.Map:IsPassableAtPoint(x, 0, z) then
                return false, "floor"
            end
            if TheWorld.Map:IsPointNearHole(Vector3(x, 0, z)) then
                return false, "hole"
            end
        end
    end
    local dx, dz = length > 0 and (b.x - a.x) / length or 1, length > 0 and (b.z - a.z) / length or 0
    for side = -1, 1 do
        local ox, oz = -dz * width * side, dx * width * side
        if not TheWorld.Pathfinder:IsClear(a.x + ox, 0, a.z + oz, b.x + ox, 0, b.z + oz, PATH) then
            return false, "path"
        end
    end
    local objects = TheSim:FindEntities((a.x + b.x) / 2, 0, (a.z + b.z) / 2, 12, nil, CANT_TAGS)
    if #objects > MAX_OBJECTS then
        return false, "object_limit"
    end
    for _, e in ipairs(objects) do
        if
            valid(e)
            and e ~= cast.owner
            and e ~= cast.palm
            and e ~= cast.near
            and e ~= cast.far
            and e ~= cast.front
            and e ~= contact
            and not e:HasTag("player")
        then
            local solid = e:HasTag("fossilspike")
                or e:HasTag("groundspike")
                or e.prefab == "fossilspike"
                or e.prefab == "fossilspike2"
                or (
                    e.Physics ~= nil
                    and e.Physics:IsActive()
                    and checkbit(e.Physics:GetCollisionMask(), COLLISION.CHARACTERS)
                )
            if solid and segment_distance(position(e), a, b) <= (width + math.max(0, e:GetPhysicsRadius(0))) ^ 2 then
                return false, "obstacle"
            end
        end
    end
    return true
end

local function strike(cast, a, b, radius, damage, seen)
    local hits = 0
    for _, victim in ipairs(AllPlayers) do
        if not current(cast) then
            break
        end
        if
            living(victim)
            and victim:HasTag("player")
            and not victim:HasTag("playerghost")
            and not victim:HasTag("ghost")
            and victim.components.combat ~= nil
            and not seen[victim]
            and cast.owner.components.combat:CanTarget(victim)
            and segment_distance(position(victim), a, b)
                <= (radius + math.max(0, victim:GetPhysicsRadius(0))) ^ 2 + 1e-8
        then
            seen[victim], hits = true, hits + 1
            victim.components.combat:GetAttacked(cast.owner, damage)
        end
    end
    return hits
end

function M.Cancel(cast, reason)
    if type(cast) ~= "table" or cast.closed then
        return false, "closed"
    end
    cast.closed, cast.stage, cast.reason = true, "closed", reason or "cancelled"
    local owner = cast.owner
    if owner._asc_stalker_m7_slice == cast then
        owner._asc_stalker_m7_slice = nil
    end
    owner:RemoveEventCallback("onremove", cast.onremove)
    for _, task in ipairs(cast.tasks) do
        task:Cancel()
    end
    for _, e in ipairs(cast.resources) do
        if e._asc_stalker_m7_slice == cast then
            e._asc_stalker_m7_slice = nil
            if e:IsValid() then
                e:Remove()
            end
        end
    end
    if cast.hooks.cancelled then
        cast.hooks.cancelled(cast, cast.reason)
    end
    return true, cast.reason
end

function M.New(owner, spec, hooks)
    if
        not TheWorld.ismastersim
        or not living(owner)
        or owner.prefab ~= "stalker_atrium"
        or owner.components.combat == nil
    then
        return nil, "owner"
    end
    if owner._asc_stalker_m7_slice then
        return nil, "occupied"
    end
    if
        type(spec) ~= "table"
        or not point(spec.palm)
        or not point(spec.from)
        or not point(spec.to)
        or not finite(spec.radius)
        or spec.radius <= 0
        or spec.radius > 2
        or not finite(spec.damage)
        or spec.damage <= 0
    then
        return nil, "spec"
    end
    local length = math.sqrt(distance(spec.from, spec.to))
    if length < 1 or length > 32 then
        return nil, "route_length"
    end
    local cast = {
        owner = owner,
        palm_point = copy(spec.palm),
        from = copy(spec.from),
        to = copy(spec.to),
        radius = spec.radius,
        damage = spec.damage,
        length = length,
        stage = "waiting_palm",
        resources = {},
        tasks = {},
        seen = {},
        hooks = hooks or {},
        progress = 0,
    }
    cast.onremove = function()
        M.Cancel(cast, "owner_removed")
    end
    owner._asc_stalker_m7_slice = cast
    owner:ListenForEvent("onremove", cast.onremove)
    return cast, "created"
end

function M.Register(cast, e)
    if not current(cast) then
        return false, "inactive"
    end
    if not valid(e) or e == cast.owner or e:HasTag("player") then
        return false, "resource"
    end
    if e._asc_stalker_m7_slice == cast then
        return true, "registered"
    end
    if e._asc_stalker_m7_slice ~= nil then
        return false, "foreign_round"
    end
    if #cast.resources >= MAX_RESOURCES then
        local alive = {}
        for _, old in ipairs(cast.resources) do
            if old:IsValid() then
                alive[#alive + 1] = old
            end
        end
        cast.resources = alive
        if #alive >= MAX_RESOURCES then
            return false, "resource_limit"
        end
    end
    e._asc_stalker_m7_slice = cast
    cast.resources[#cast.resources + 1] = e
    return true, "registered"
end

-- Tasks must still call this API with their original cast; cancellation also removes late hazards.
function M.RegisterTask(cast, task)
    if not current(cast) then
        return false, "inactive"
    end
    if type(task) ~= "table" or type(task.Cancel) ~= "function" then
        return false, "task"
    end
    for _, old in ipairs(cast.tasks) do
        if old == task then
            return true, "registered"
        end
    end
    if #cast.tasks >= MAX_TASKS then
        return false, "task_limit"
    end
    cast.tasks[#cast.tasks + 1] = task
    return true, "registered"
end

function M.PalmContact(cast, palm, near, far)
    if not current(cast) then
        return false, "inactive"
    end
    if cast.stage ~= "waiting_palm" then
        return false, "not_waiting_palm"
    end
    if not owned(cast, palm) or not grounded(palm) or distance(position(palm), cast.palm_point) > CONTACT ^ 2 then
        return false, "palm_not_at_contact"
    end
    if near == far or near == palm or far == palm then
        return false, "endpoint_identity"
    end
    cast.palm, cast.near, cast.far = palm, near, far
    if not endpoints(cast) then
        return false, "endpoint_invalid"
    end
    cast.stage = "planted"
    return true, "planted"
end

function M.StartShuttle(cast, front)
    if not current(cast) then
        return false, "inactive"
    end
    if cast.stage ~= "planted" then
        return false, "not_planted"
    end
    if not endpoints(cast) then
        M.Cancel(cast, "endpoint_invalid")
        return false, "endpoint_invalid"
    end
    if
        not owned(cast, front)
        or not grounded(front)
        or front == cast.palm
        or front == cast.near
        or front == cast.far
        or distance(position(front), cast.from) > ENDPOINT ^ 2
    then
        return false, "front_not_at_start"
    end
    cast.front, cast.last, cast.stage = front, position(front), "moving"
    return true, "moving"
end

function M.Advance(cast)
    if not current(cast) then
        return false, "inactive"
    end
    if cast.stage ~= "moving" then
        return false, "not_moving"
    end
    if cast.advancing then
        return false, "advancing"
    end
    if not endpoints(cast) then
        M.Cancel(cast, "endpoint_invalid")
        return false, "endpoint_invalid"
    end
    if not owned(cast, cast.front) or not grounded(cast.front) then
        M.Cancel(cast, "front_lost")
        return false, "front_lost"
    end
    if #AllPlayers > MAX_PLAYERS then
        M.Cancel(cast, "player_limit")
        return false, "player_limit"
    end
    local p = position(cast.front)
    local dx, dz = cast.to.x - cast.from.x, cast.to.z - cast.from.z
    local progress = ((p.x - cast.from.x) * dx + (p.z - cast.from.z) * dz) / cast.length ^ 2
    if
        segment_distance(p, cast.from, cast.to) > TRACK ^ 2
        or progress < cast.progress - 1e-8
        or progress > 1 + 1e-8
        or distance(cast.last, p) > MAX_STEP ^ 2
    then
        M.Cancel(cast, "front_off_route")
        return false, "front_off_route"
    end
    if distance(cast.last, p) <= 1e-12 then
        return true, "moving", 0
    end
    local open, reason = clear(cast, cast.last, p, cast.radius)
    if not open then
        M.Cancel(cast, reason)
        return false, reason
    end
    local previous = cast.last
    cast.last, cast.progress, cast.advancing = p, progress, true
    local hits = strike(cast, previous, p, cast.radius, cast.damage, cast.seen)
    cast.advancing = nil
    if not current(cast) then
        return false, "inactive", hits
    end
    -- <=0.20 world units is contact tolerance, never a timer or an endpoint GUID match.
    if distance(p, position(cast.far)) <= ENDPOINT ^ 2 and progress >= 1 - ENDPOINT / cast.length then
        cast.stage = "arrived"
        if cast.hooks.arrived then
            cast.hooks.arrived(cast)
        end
        return true, "arrived", hits
    end
    return true, "moving", hits
end

function M.OpenRift(cast)
    if not current(cast) then
        return false, "inactive"
    end
    if cast.stage ~= "arrived" then
        return false, "not_arrived"
    end
    if
        not endpoints(cast)
        or not owned(cast, cast.front)
        or not grounded(cast.front)
        or distance(position(cast.front), position(cast.far)) > ENDPOINT ^ 2
    then
        M.Cancel(cast, "contact_lost")
        return false, "contact_lost"
    end
    cast.stage = "rift_open"
    if cast.hooks.rift then
        cast.hooks.rift(cast)
    end
    return true, "rift_open"
end

-- Called once at the actual shuttle arrival. The caller uses these same world
-- deadlines for its local face and real curtain motion; clients never authorize damage.
function M.ArmCurtain(cast, spec)
    if not current(cast) then
        return false, "inactive"
    end
    if cast.stage ~= "arrived" then
        return false, "not_arrived"
    end
    if
        not endpoints(cast)
        or not owned(cast, cast.front)
        or not grounded(cast.front)
        or distance(position(cast.front), position(cast.far)) > ENDPOINT ^ 2
    then
        M.Cancel(cast, "contact_lost")
        return false, "contact_lost"
    end
    if
        type(spec) ~= "table"
        or not point(spec.to)
        or not finite(spec.radius)
        or spec.radius <= 0
        or spec.radius > 2
        or not finite(spec.damage)
        or spec.damage <= 0
        or not finite(spec.face_clear_after)
        or spec.face_clear_after < 0
        or not finite(spec.hit_after)
        or spec.hit_after < spec.face_clear_after + 0.75
    then
        return false, "curtain_spec"
    end
    local from = position(cast.far)
    local length = math.sqrt(distance(from, spec.to))
    if length < 0.5 or length > 12 then
        return false, "curtain_length"
    end
    local now = GetTime()
    if not finite(now) then
        return false, "clock"
    end
    local face_clear_at = now + spec.face_clear_after
    cast.curtain = {
        source = cast.far,
        from = copy(from),
        to = copy(spec.to),
        radius = spec.radius,
        damage = spec.damage,
        seen = {},
        armed_at = now,
        face_clear_at = face_clear_at,
        damage_at = math.max(now + spec.hit_after, face_clear_at + 0.75),
    }
    cast.stage = "curtain_armed"
    return true, "curtain_armed"
end

-- One real edge contact, one local corridor check (<=225 map probes/3 paths/
-- radius-12 object query), and <=64 native player attacks. Never a per-frame scan.
function M.CurtainContact(cast, edge)
    if not current(cast) then
        return false, "inactive"
    end
    if cast.stage ~= "curtain_armed" then
        return false, "curtain_not_armed"
    end
    local curtain = cast.curtain
    if
        not endpoints(cast)
        or cast.far ~= curtain.source
        or distance(position(curtain.source), curtain.from) > ENDPOINT ^ 2
    then
        M.Cancel(cast, "endpoint_invalid")
        return false, "endpoint_invalid"
    end
    local now = GetTime()
    if not finite(now) then
        return false, "clock"
    end
    if now < curtain.damage_at then
        return false, "curtain_early"
    end
    if
        not owned(cast, edge)
        or not grounded(edge)
        or edge == cast.palm
        or edge == cast.near
        or edge == cast.far
        or distance(position(edge), curtain.to) > CONTACT ^ 2
    then
        return false, "curtain_not_at_contact"
    end
    if #AllPlayers > MAX_PLAYERS then
        M.Cancel(cast, "player_limit")
        return false, "player_limit"
    end
    local open, reason = clear(cast, curtain.from, curtain.to, curtain.radius, edge)
    if not open then
        M.Cancel(cast, reason)
        return false, reason
    end
    curtain.edge, curtain.contacted_at, cast.stage = edge, now, "curtain_spent"
    local hits = strike(cast, curtain.from, curtain.to, curtain.radius, curtain.damage, curtain.seen)
    if not current(cast) then
        return false, "inactive", hits
    end
    return true, "curtain_spent", hits
end

return M
