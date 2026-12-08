local M = {}
local SOUND = "dontstarve_DLC001/creatures/moose/"
local M1, M4, RECOVER = "asc_moose_wind", "asc_moose_step", "asc_moose_recover"
local M2, M3, M5, M6 = "asc_moose_rain", "asc_moose_wire", "asc_moose_guard", "asc_moose_scatter"
local M7 = "asc_moose_storm"
local FRONT_WIDTH, BOLT_RADIUS = 0.95, 1.7
local STORM_BRANCHES = { { 0.15, -2.1, 1.85, 2.1 }, { -4.2, -10, -2.1, 3.2 }, { 6.75, 4.65, 10, 3.2 } }
local GATE_TINT, STORM_TINT = { 0.15, 0.8, 0.46, 0.92 }, { 0.28, 0.42, 0.95, 0.88 }
local STEP = 2.45
local WIND_DAMAGE, STEP_DAMAGE = TUNING.MOOSE_DAMAGE * 0.30, TUNING.MOOSE_DAMAGE * 0.36
local EXCLUDE = { "_inventoryitem", "FX", "INLIMBO", "player", "flying", "DECOR", "NOCLICK" }
local WIND_TINT, PREVIEW_TINT = { 0.42, 0.62, 0.71, 0.95 }, { 0.24, 0.48, 0.55, 0.83 }
local LANDING_TINT, DUST_TINT = { 0.58, 0.40, 0.12, 0.95 }, { 0.16, 0.29, 0.38, 0.98 }
local WIND_HALF_LENGTH, WIND_HALF_WIDTH = 0.67, 1.05
local STEP_HALF_LENGTH, STEP_HALF_WIDTH = 1.42, 1.22
local BODY_ALPHA = 0.43

local function event(inst, r, name, data)
    data = data or {}
    data.event, data.round, data.chain = name, r.id, r.chain
    inst:PushEvent("asc_moose_event", data)
end

local function alive(target)
    return target
        and target:IsValid()
        and not target:HasTag("playerghost")
        and target.components.health
        and not target.components.health:IsDead()
end

local function nativePriority(inst)
    return inst.shouldGoAway or (inst.WantsToLayEgg and not inst.components.entitytracker:GetEntity("egg"))
end

local function canContinue(inst, r)
    return alive(inst)
        and alive(r.target)
        and inst.components.combat.target == r.target
        and inst.components.combat:CanTarget(r.target)
        and not nativePriority(inst)
end

local function ground(x, z)
    local map = TheWorld.Map
    return map:IsAboveGroundAtPoint(x, 0, z)
        and map:IsPassableAtPoint(x, 0, z)
        and not map:IsPointNearHole(Vector3(x, 0, z))
end

local function clearPath(inst, x, z, u, v, distance)
    local count = math.max(1, math.ceil(distance / 0.5))
    for i = 0, count do
        local p = i * distance / count
        if
            not ground(x + p * u, z + p * v)
            or not ground(x + p * u - v, z + p * v + u)
            or not ground(x + p * u + v, z + p * v - u)
        then
            return false
        end
    end
    local ex, ez = x + u * distance, z + v * distance
    for _, ent in ipairs(TheSim:FindEntities((x + ex) / 2, 0, (z + ez) / 2, distance / 2 + 3, nil, EXCLUDE)) do
        if
            ent ~= inst
            and ent.Physics
            and ent.Physics:IsActive()
            and (
                ent:HasTag("structure")
                or ent:HasTag("tree")
                or ent:HasTag("blocker")
                or ent:HasTag("character")
                or ent:HasTag("largecreature")
            )
        then
            local tx, _, tz = ent.Transform:GetWorldPosition()
            local p = math.max(0, math.min(distance, (tx - x) * u + (tz - z) * v))
            local dx, dz = tx - x - p * u, tz - z - p * v
            local radius = 1 + ent:GetPhysicsRadius(0)
            if dx * dx + dz * dz < radius * radius then
                return false
            end
        end
    end
    return true
end

local function visual(r, prefab, x, z, size, colour, height)
    local ent = SpawnPrefab(prefab)
    if not ent then
        return
    end
    ent.Transform:SetPosition(x, height or 0, z)
    ent.Transform:SetRotation(r.yaw)
    ent.Transform:SetScale(size, size, size)
    ent.AnimState:SetAddColour(colour[1], colour[2], colour[3], 0)
    ent.AnimState:SetMultColour(1, 1, 1, colour[4] or 1)
    r.resources[#r.resources + 1] = ent
    return ent
end

local function edgeMarks(r, x, z, halfLength, halfWidth, colour, duration)
    for side = -1, 1, 2 do
        local fx = visual(
            r,
            "asc_moose_edge",
            x + halfLength * r.u - side * halfWidth * r.v,
            z + halfLength * r.v + side * halfWidth * r.u,
            1.28,
            colour
        )
        if fx then
            fx:DoTaskInTime(duration, fx.Remove)
        end
    end
end

local function revealFeet(inst, r)
    local red, green, blue, alpha = inst.AnimState:GetMultColour()
    r.bodyAlpha = alpha
    inst.AnimState:SetMultColour(red, green, blue, alpha * BODY_ALPHA)
end

local function restoreBody(inst, r)
    if r.bodyAlpha then
        local red, green, blue, alpha = inst.AnimState:GetMultColour()
        if math.abs(alpha - r.bodyAlpha * BODY_ALPHA) < 0.01 then
            inst.AnimState:SetMultColour(red, green, blue, r.bodyAlpha)
        end
        r.bodyAlpha = nil
    end
end

local function clean(r)
    for _, ent in ipairs(r.resources) do
        if ent:IsValid() then
            ent:Remove()
        end
    end
    r.resources, r.feather = {}, nil
end

function M.Clear(inst, reason)
    local r = inst._asc_moose_round
    if not r then
        return
    end
    inst._asc_moose_round = nil
    restoreBody(inst, r)
    if r.moving then
        inst.Physics:ClearMotorVelOverride()
        inst.Physics:Stop()
        r.moving = false
    end
    clean(r)
    inst._asc_moose_next = GetTime() + 5
    if reason == "idle" and r.state == RECOVER and r.reason == "completed" and r.chain ~= "M7" then
        inst._asc_moose_storm_ready = true
    end
    event(inst, r, "native", { reason = type(reason) == "string" and reason or "lifecycle" })
end

function M.Sleep(inst)
    local r = inst._asc_moose_round
    if r and alive(inst) and inst.sg.currentstate.name == r.state then
        inst.sg:GoToState("idle")
    end
    M.Clear(inst, "entitysleep")
end

local function transfer(inst, r, state)
    r.next = state
    inst.sg:GoToState(state, r)
end

local function recover(inst, r, reason)
    if not r or inst._asc_moose_round ~= r then
        return
    end
    r.reason = reason
    transfer(inst, r, RECOVER)
end

local function stateTimeout(inst, reason)
    local r = inst.sg.statemem.round
    if r and inst._asc_moose_round == r then
        recover(inst, r, reason)
    else
        inst.sg:GoToState("idle")
    end
end

local function owns(inst, r, state)
    return r and inst._asc_moose_round == r and r.state == state and inst.sg.currentstate.name == state
end

local function enter(inst, r, state)
    if r and inst._asc_moose_round == r and r.next == state then
        r.next, r.state = nil, state
        inst.sg.statemem.round = r
        return true
    end
    inst.sg:SetTimeout(FRAMES)
end

local function exit(inst, destination)
    local r = inst.sg.statemem.round
    if not r or inst._asc_moose_round ~= r then
        return
    end
    if r.moving then
        inst.Physics:ClearMotorVelOverride()
        inst.Physics:Stop()
        r.moving = false
    end
    if r.next ~= destination then
        M.Clear(inst, destination)
    end
end

local function readyFeather(r)
    local feather = r.feather
    return feather
        and feather:IsValid()
        and feather._asc_moose_round == r
        and GetTime() >= r.stable
        and GetTime() < r.expires
end

local function plant(inst, r, x, z, prefab)
    local feather = visual(r, prefab or "asc_moose_feather", x, z, 2.15, { 0.30, 0.53, 0.64 }, 0.35)
    if not feather then
        return
    end
    feather._asc_moose_round = r
    feather.OnBroken = function(worker)
        if inst._asc_moose_round ~= r or feather._asc_moose_round ~= r then
            return
        end
        feather._asc_moose_round = nil
        if r.feather == feather then
            r.feather = nil
        end
        event(inst, r, "feather-broken", { guid = feather.GUID, worker = worker and worker.GUID })
    end
    event(inst, r, "feather-land", { guid = feather.GUID, x = x, z = z })
    return feather
end

-- Four wind beats and one footfall per cast, each querying its local lane section.
-- Each skill shares one hit per player across all of its beats.
local function hit(inst, r, skill, x, z, halfLength, halfWidth, damage, u, v, radius)
    u, v = u or r.u, v or r.v
    local seen = r.hits[skill]
    for _, target in ipairs(TheSim:FindEntities(x, 0, z, radius or halfLength + halfWidth + 0.4, { "player" })) do
        if not seen[target] and alive(target) and inst.components.combat:CanTarget(target) then
            local tx, _, tz = target.Transform:GetWorldPosition()
            local dx, dz = tx - x, tz - z
            if
                (radius and dx * dx + dz * dz <= radius * radius)
                or (not radius and math.abs(dx * u + dz * v) <= halfLength and math.abs(dx * -v + dz * u) <= halfWidth)
            then
                seen[target] = true
                target.components.combat:GetAttacked(inst, damage)
                event(inst, r, "hit", { skill = skill, target = target.GUID, damage = damage })
            end
        end
    end
end

local function windBeat(inst, r, beat)
    if not owns(inst, r, M1) or r.beat ~= beat - 1 then
        return
    end
    if not canContinue(inst, r) then
        recover(inst, r, "target-or-native")
        return
    end
    local a = 0.85 + 0.95 * beat
    local x, z = r.x + r.u * a, r.z + r.v * a
    if not ground(x, z) then
        recover(inst, r, "wind-ground")
        return
    end
    r.beat = beat
    for i = -1, 1 do
        local fx = visual(
            r,
            "asc_moose_wind_feather",
            x - i * r.v * 0.74,
            z + i * r.u * 0.74,
            1.05 + 0.14 * (i + 1),
            WIND_TINT,
            0.24 + 0.20 * (i + 1)
        )
        if fx then
            fx:DoTaskInTime(0.32, fx.Remove)
        end
    end
    hit(inst, r, "M1", x, z, WIND_HALF_LENGTH, WIND_HALF_WIDTH, WIND_DAMAGE)
    event(inst, r, "wind", { beat = beat, x = x, z = z })
    if beat ~= 4 then
        return
    end
    if not ground(r.fx, r.fz) then
        recover(inst, r, "feather-ground")
        return
    end
    local feather = plant(inst, r, r.fx, r.fz)
    if not feather then
        recover(inst, r, "feather-spawn")
        return
    end
    r.feather, r.stable, r.expires = feather, GetTime() + 0.95, GetTime() + 3
end

local function connect(inst, r)
    if not owns(inst, r, M1) then
        return
    end
    if not canContinue(inst, r) then
        recover(inst, r, "target-or-native")
        return
    end
    if r.beat ~= 4 or not readyFeather(r) then
        recover(inst, r, "feather-unavailable")
        return
    end
    local x, _, z = inst.Transform:GetWorldPosition()
    local dx, dz = r.fx - x, r.fz - z
    if dx * dx + dz * dz > (STEP + 0.18) ^ 2 or not clearPath(inst, x, z, r.u, r.v, STEP) then
        recover(inst, r, "step-ground")
        return
    end
    event(inst, r, "connect", { edge = "E01", guid = r.feather.GUID })
    transfer(inst, r, M4)
end

local function stepReady(inst, r)
    if not canContinue(inst, r) then
        recover(inst, r, "target-or-native")
        return false
    end
    if not readyFeather(r) then
        recover(inst, r, "feather-unavailable")
        return false
    end
    return true
end

local function hopTo(inst, xGoal, zGoal)
    local x, _, z = inst.Transform:GetWorldPosition()
    local dx, dz = xGoal - x, zGoal - z
    local length = math.sqrt(dx * dx + dz * dz)
    if length < 0.2 or length > STEP + 0.18 or not clearPath(inst, x, z, dx / length, dz / length, length) then
        return
    end
    -- Motor velocities use the scaled body's cardinal basis. Keep the locked
    -- diagonal through its local lateral component instead of changing facing mode.
    local yaw = math.atan2(-dz, dx)
    local facing = math.floor(yaw / DEGREES / 90 + 0.5) * 90
    local angle = yaw - facing * DEGREES
    local speed = length / (9 * FRAMES * inst.Transform:GetScale())
    inst.Transform:SetRotation(facing)
    inst.AnimState:PlayAnimation("hop")
    inst.Physics:SetMotorVelOverride(speed * math.cos(angle), 0, -speed * math.sin(angle))
    PlayFootstep(inst)
    inst.SoundEmitter:PlaySound(SOUND .. "attack")
    return x, z
end

local function startStep(inst, r)
    if not owns(inst, r, M4) or r.moving or r.impacted or not stepReady(inst, r) then
        return
    end
    local x, z = hopTo(inst, r.fx, r.fz)
    if not x then
        recover(inst, r, "step-ground")
        return
    end
    r.moving = true
    event(inst, r, "step-launch", { x = x, z = z })
end

local function land(inst, r)
    if not owns(inst, r, M4) or not r.moving or not stepReady(inst, r) then
        return
    end
    inst.Physics:ClearMotorVelOverride()
    inst.Physics:Stop()
    r.moving = false
    local x, _, z = inst.Transform:GetWorldPosition()
    if (r.fx - x) ^ 2 + (r.fz - z) ^ 2 > 0.4 ^ 2 then
        event(inst, r, "step-blocked", { x = x, z = z, fx = r.fx, fz = r.fz })
        recover(inst, r, "short-step")
        return
    end
    r.feather:Remove()
    r.feather, r.impacted = nil, true
    local impactX, impactZ = x + r.u * 0.95, z + r.v * 0.95
    for side = -1, 1, 2 do
        visual(r, "asc_moose_dust", impactX - side * 0.58 * r.v, impactZ + side * 0.58 * r.u, 1.1, DUST_TINT)
    end
    edgeMarks(r, impactX, impactZ, STEP_HALF_LENGTH, STEP_HALF_WIDTH, DUST_TINT, 0.32)
    inst.SoundEmitter:PlaySound("dontstarve_DLC001/creatures/dragonfly/land")
    hit(inst, r, "M4", impactX, impactZ, STEP_HALF_LENGTH, STEP_HALF_WIDTH, STEP_DAMAGE)
    event(inst, r, "step-impact", { x = x, z = z, fx = r.fx, fz = r.fz })
end

local function at(frame, callback, arg)
    return TimeEvent(frame * FRAMES, function(inst)
        callback(inst, inst.sg.statemem.round, arg)
    end)
end

local function sameFeather(r, feather)
    return feather and feather:IsValid() and feather._asc_moose_round == r
end

local function firstFeather(r)
    for _, point in ipairs(r.points) do
        if sameFeather(r, point.feather) then
            return point
        end
    end
end

local function checkStage(inst, r, state)
    if not owns(inst, r, state) then
        return false
    end
    if not canContinue(inst, r) then
        recover(inst, r, "target-or-native")
        return false
    end
    return true
end

local function rainPoint(inst, r, index)
    if not checkStage(inst, r, M2) then
        return
    end
    local point = r.points[index]
    if point.feather then
        return
    end
    if not ground(point.x, point.z) then
        recover(inst, r, "rain-ground")
        return
    end
    point.feather = plant(inst, r, point.x, point.z)
    if not point.feather then
        recover(inst, r, "feather-spawn")
        return
    end
    visual(r, "asc_moose_dust", point.x, point.z, 0.72, WIND_TINT)
    hit(inst, r, "M2", point.x, point.z, 0.62, 0.62, TUNING.MOOSE_DAMAGE * 0.24)
    event(inst, r, "rain-impact", { index = index, guid = point.feather.GUID })
end

local function afterRain(inst, r)
    if not checkStage(inst, r, M2) then
        return
    end
    if r.chain ~= "C2" then
        recover(inst, r, "completed")
        return
    end
    local node = firstFeather(r)
    if not node then
        recover(inst, r, "feather-unavailable")
        return
    end
    local x, _, z = inst.Transform:GetWorldPosition()
    local dx, dz = node.x - x, node.z - z
    local length = math.sqrt(dx * dx + dz * dz)
    if length < 0.2 or length > 7 then
        recover(inst, r, "wire-range")
        return
    end
    r.wire = { node = node, x = x, z = z, length = length, u = dx / length, v = dz / length, marks = {} }
    event(inst, r, "connect", { edge = "E02", guid = node.feather.GUID })
    transfer(inst, r, M3)
end

local function wireReady(inst, r)
    if not checkStage(inst, r, M3) then
        return false
    end
    if not sameFeather(r, r.wire.node.feather) then
        recover(inst, r, "wire-cut")
        return false
    end
    return true
end

local function discharge(inst, r)
    if not wireReady(inst, r) or r.discharged then
        return
    end
    r.discharged = true
    local wire = r.wire
    for _, fx in ipairs(wire.marks) do
        if fx:IsValid() then
            fx.AnimState:SetAddColour(0.72, 0.87, 1, 0)
        end
    end
    inst.SoundEmitter:PlaySound("dontstarve/rain/thunder_close")
    hit(
        inst,
        r,
        "M3",
        wire.x + wire.u * wire.length / 2,
        wire.z + wire.v * wire.length / 2,
        wire.length / 2,
        0.56,
        TUNING.MOOSE_DAMAGE * 0.32,
        wire.u,
        wire.v
    )
    event(inst, r, "discharge", { guid = wire.node.feather.GUID, length = wire.length })
end

local function afterWire(inst, r)
    if not checkStage(inst, r, M3) then
        return
    end
    if not r.discharged or not firstFeather(r) then
        recover(inst, r, "feather-unavailable")
        return
    end
    event(inst, r, "connect", { edge = "E03" })
    transfer(inst, r, M6)
end

local function scatter(inst, r)
    if not checkStage(inst, r, M6) or r.scattered then
        return
    end
    r.scattered = true
    local released = 0
    for _, point in ipairs(r.points) do
        if sameFeather(r, point.feather) then
            point.feather:Remove()
            released = released + 1
            for beat = 0, 2 do
                local x, z = point.x + r.u * beat * 0.65, point.z + r.v * beat * 0.65
                local fx = visual(r, "asc_moose_wind_feather", x, z, 1.25, WIND_TINT, 0.35 + 0.18 * beat)
                if fx then
                    fx:DoTaskInTime(0.34, fx.Remove)
                end
            end
            hit(inst, r, "M6", point.x + r.u * 0.65, point.z + r.v * 0.65, 1.05, 0.54, TUNING.MOOSE_DAMAGE * 0.27)
        end
    end
    if released == 0 then
        recover(inst, r, "feather-unavailable")
        return
    end
    inst.SoundEmitter:PlaySound(SOUND .. "swhoosh")
    event(inst, r, "scatter", { consumed = released })
end

local function ownChick(inst, chick)
    local egg = inst.components.entitytracker:GetEntity("egg")
    return egg
        and egg:IsValid()
        and egg.components.herd
        and alive(chick)
        and chick.prefab == "mossling"
        and egg.components.herd.members[chick]
        and chick.components.herdmember
        and chick.components.herdmember.herd == egg
end

local function guardReady(inst, r)
    if not checkStage(inst, r, M5) then
        return false
    end
    if not ownChick(inst, r.chick) then
        recover(inst, r, "chick-lost")
        return false
    end
    local x, _, z = r.chick.Transform:GetWorldPosition()
    if (x - r.cx) ^ 2 + (z - r.cz) ^ 2 > 2.5 ^ 2 then
        recover(inst, r, "chick-left-arc")
        return false
    end
    return true
end

local function guardHop(inst, r, index)
    if not guardReady(inst, r) or r.moving or index ~= r.guardProgress + 1 then
        return
    end
    local point = r.arc[index]
    if not hopTo(inst, point.x, point.z) then
        recover(inst, r, "guard-ground")
        return
    end
    r.moving = true
end

local function guardLand(inst, r, index)
    if not guardReady(inst, r) or not r.moving or index ~= r.guardProgress + 1 then
        return
    end
    inst.Physics:ClearMotorVelOverride()
    inst.Physics:Stop()
    r.moving = false
    local point = r.arc[index]
    local x, _, z = inst.Transform:GetWorldPosition()
    if (x - point.x) ^ 2 + (z - point.z) ^ 2 > 0.4 ^ 2 then
        recover(inst, r, "guard-short-step")
        return
    end
    r.guardProgress = index
    event(inst, r, "guard-footfall", { index = index, x = x, z = z, fx = point.x, fz = point.z })
    if index ~= 2 then
        return
    end
    local outX, outZ = point.outX, point.outZ
    local impactX, impactZ = x + outX * 0.9, z + outZ * 0.9
    inst.Transform:SetRotation(math.atan2(-outZ, outX) / DEGREES)
    inst.AnimState:PlayAnimation("honk")
    inst.SoundEmitter:PlaySound(SOUND .. "flap")
    visual(r, "asc_moose_dust", impactX, impactZ, 1.3, DUST_TINT)
    hit(inst, r, "M5", impactX, impactZ, 1.02, 1.2, TUNING.MOOSE_DAMAGE * 0.30, outX, outZ)
    r.guarded = true
end

local function afterGuard(inst, r)
    if not guardReady(inst, r) then
        return
    end
    if not r.guarded then
        recover(inst, r, "guard-unfinished")
        return
    end
    event(inst, r, "connect", { edge = "E04", guid = r.chick.GUID })
    transfer(inst, r, M2)
end

local function stormReady(inst, r)
    if not owns(inst, r, M7) then
        return false
    end
    -- The native freeze event is dispatched by the StateGraph after the component freezes.
    if inst.components.freezable and inst.components.freezable:IsFrozen() then
        return false
    end
    if not alive(inst) or nativePriority(inst) or (not r.released and not canContinue(inst, r)) then
        recover(inst, r, "target-or-native")
        return false
    end
    return true
end

local function stormStep(inst, r)
    if not stormReady(inst, r) or r.moving then
        return
    end
    if not hopTo(inst, r.sx, r.sz) then
        recover(inst, r, "storm-step-ground")
        return
    end
    r.moving = true
end

local function stormFootfall(inst, r)
    if not stormReady(inst, r) or not r.moving then
        return
    end
    inst.Physics:ClearMotorVelOverride()
    inst.Physics:Stop()
    r.moving = false
    local x, _, z = inst.Transform:GetWorldPosition()
    if (r.sx - x) ^ 2 + (r.sz - z) ^ 2 > 0.4 ^ 2 then
        recover(inst, r, "storm-step-short")
        return
    end
    inst.Transform:SetRotation(r.yaw)
    inst.AnimState:PlayAnimation("honk")
    event(inst, r, "storm-footfall", { x = x, z = z, sx = r.sx, sz = r.sz })
end

local function stormPoint(r, s, q)
    return r.x + r.u * s - r.v * q, r.z + r.v * s + r.u * q
end

local function stormFx(r, prefab, s, q, size, colour, duration)
    local x, z = stormPoint(r, s, q)
    local fx = visual(r, prefab, x, z, size, colour)
    if fx and duration then
        fx:DoTaskInTime(duration, fx.Remove)
    end
    return fx
end

local function sourceReady(r, branch)
    return branch.feather and branch.feather:IsValid() and branch.feather._asc_moose_round == r
end

local function clearMarks(marks)
    for _, fx in ipairs(marks or {}) do
        if fx:IsValid() then
            fx:Remove()
        end
    end
end

local function dropStormFeather(inst, r, branch)
    if not branch.falling then
        branch.falling = visual(r, "asc_moose_wind_feather", branch.x, branch.z, 2, WIND_TINT, 2.4)
    end
end

local function landStormFeather(inst, r, branch)
    if not branch.falling or not branch.falling:IsValid() or not ground(branch.x, branch.z) then
        return
    end
    branch.falling:Remove()
    branch.feather = plant(inst, r, branch.x, branch.z, "asc_moose_storm_feather")
    if not branch.feather then
        return
    end
    stormFx(r, "asc_moose_dust", 0.9, branch.q, 1.35, DUST_TINT)
    hit(inst, r, "M7-drop", branch.x, branch.z, 1.7, 1.7, 60, nil, nil, 1.7)
end

local function launchFront(inst, r, branch)
    if branch.front or not sourceReady(r, branch) then
        return
    end
    branch.front = visual(r, "asc_moose_front", branch.x, branch.z, 0.78, STORM_TINT)
    if not branch.front then
        return
    end
    branch.plume = visual(r, "asc_moose_wind_feather", branch.x, branch.z, 1.4, WIND_TINT, 0.45)
    branch.progress, branch.guid = 0, branch.feather.GUID
    inst.SoundEmitter:PlaySound(SOUND .. "swhoosh")
    event(inst, r, "front-launch", { guid = branch.guid, front = branch.front.GUID, x = branch.x, z = branch.z })
end

local function advanceFront(inst, r, branch, index)
    if not branch.front or not branch.front:IsValid() or branch.progress ~= index - 1 then
        return
    end
    local distance = branch.length * index / 5
    local x, z = stormPoint(r, 0.9 + distance, branch.q)
    local ox, _, oz = branch.front.Transform:GetWorldPosition()
    if not clearPath(inst, ox, oz, r.u, r.v, branch.length / 5) then
        branch.front:Remove()
        if branch.plume and branch.plume:IsValid() then
            branch.plume:Remove()
        end
        event(inst, r, "front-blocked", { guid = branch.guid, index = index })
        return
    end
    branch.front.Transform:SetPosition(x, 0, z)
    local ax, _, az = branch.front.Transform:GetWorldPosition()
    if (ax - x) ^ 2 + (az - z) ^ 2 > 0.05 ^ 2 then
        branch.front:Remove()
        if branch.plume and branch.plume:IsValid() then
            branch.plume:Remove()
        end
        event(inst, r, "front-blocked", { guid = branch.guid, index = index })
        return
    end
    branch.progress = index
    if branch.plume and branch.plume:IsValid() then
        branch.plume.Transform:SetPosition(ax, 0.45, az)
    end
    visual(r, "asc_moose_dust", ax, az, 0.68, DUST_TINT)
    hit(inst, r, "M7-front", (ox + ax) / 2, (oz + az) / 2, branch.length / 10, FRONT_WIDTH, 100)
    event(inst, r, "front-step", { guid = branch.guid, index = index, front = branch.front.GUID, x = ax, z = az })
    if index ~= 5 then
        return
    end
    branch.front:Remove()
    if branch.plume and branch.plume:IsValid() then
        branch.plume:Remove()
    end
    if not sourceReady(r, branch) then
        return
    end
    branch.boltX, branch.boltZ = ax, az
    branch.warning = {}
    for i = 1, 8 do
        local angle = i * math.pi / 4
        local mark = visual(
            r,
            "asc_moose_edge",
            ax + BOLT_RADIUS * math.cos(angle),
            az + BOLT_RADIUS * math.sin(angle),
            1.45,
            STORM_TINT
        )
        if not mark then
            clearMarks(branch.warning)
            branch.warning = nil
            return
        end
        mark.Transform:SetRotation(-angle / DEGREES + 90)
        branch.warning[i] = mark
    end
    branch.boltAt = GetTime() + 23 * FRAMES
    event(inst, r, "bolt-warning", { guid = branch.guid, x = ax, z = az, radius = BOLT_RADIUS })
end

local function stormStrike(inst, r, branch)
    if not branch.warning or not branch.boltAt or GetTime() < branch.boltAt or branch.struck then
        return
    end
    clearMarks(branch.warning)
    branch.warning = nil
    if not sourceReady(r, branch) or not ground(branch.boltX, branch.boltZ) then
        return
    end
    local bolt = visual(r, "asc_moose_bolt", branch.boltX, branch.boltZ, 1.5, STORM_TINT)
    if not bolt then
        return
    end
    bolt:DoTaskInTime(0.5, bolt.Remove)
    branch.struck = true
    branch.feather.AnimState:SetAddColour(0.45, 0.69, 1, 0)
    inst.SoundEmitter:PlaySound("dontstarve/rain/thunder_close", nil, 0.65)
    hit(inst, r, "M7-bolt", branch.boltX, branch.boltZ, BOLT_RADIUS, BOLT_RADIUS, 180, nil, nil, BOLT_RADIUS)
    event(inst, r, "bolt-strike", { guid = branch.guid, x = branch.boltX, z = branch.boltZ, radius = BOLT_RADIUS })
end

local function finalWarning(inst, r)
    local pending = false
    for _, branch in ipairs(r.branches) do
        if branch.struck and sourceReady(r, branch) then
            branch.final = {}
            for _, q in ipairs({ branch.lo, branch.hi }) do
                local inner = q == 1.85 and q - 0.42 or (q == 4.65 and q + 0.42 or q)
                for s = -9, 10.5, 1.5 do
                    s = math.max(-8, s)
                    local mark = stormFx(r, "asc_moose_gate", s, inner, 1.22, STORM_TINT)
                    if mark then
                        branch.final[#branch.final + 1] = mark
                    end
                end
            end
            if #branch.final == 28 then
                pending = true
            else
                clearMarks(branch.final)
                branch.final = nil
            end
        end
    end
    if not pending then
        recover(inst, r, "all-sources-lost")
        return
    end
    r.released = true
    inst.AnimState:PlayAnimation("taunt_pre")
    inst.AnimState:PushAnimation("taunt", true)
    inst.SoundEmitter:PlaySound(SOUND .. "flap")
    event(inst, r, "final-warning", { gate_lo = 1.85, gate_hi = 4.65 })
end

local function finalStrike(inst, r, beat)
    if r.finalBeat >= beat then
        return
    end
    r.finalBeat = beat
    local active = 0
    for _, branch in ipairs(r.branches) do
        if branch.final and sourceReady(r, branch) then
            active = active + 1
            for s = -7.5, 9, 3.3 do
                for q = branch.lo + 0.9, branch.hi - 0.55, 2.15 do
                    stormFx(r, "asc_moose_dust", s, q, 1.36, STORM_TINT)
                end
            end
            for s = -7, 9, 5.3 do
                stormFx(r, "asc_moose_bolt", s, (branch.lo + branch.hi) / 2, 1.85, STORM_TINT, 0.5)
            end
            local x, z = stormPoint(r, 1.25, (branch.lo + branch.hi) / 2)
            hit(inst, r, "M7-final-" .. beat, x, z, 9.25, (branch.hi - branch.lo) / 2, beat == 1 and 850 or 3200)
            event(inst, r, "final-zone", {
                beat = beat,
                guid = branch.guid,
                lo = branch.lo,
                hi = branch.hi,
                s_min = -8,
                s_max = 10.5,
                x = x,
                z = z,
            })
        end
    end
    if active == 0 then
        recover(inst, r, "all-sources-lost")
        return
    end
    r.finalLanded = beat
    inst.AnimState:PlayAnimation("honk")
    inst.SoundEmitter:PlaySound(beat == 1 and SOUND .. "honk" or "dontstarve/rain/thunder_close")
    event(inst, r, "final-strike", { beat = beat, active = active })
end

local stormTimeline = { at(1, stormStep), at(10, stormFootfall) }
local function stormAt(frame, callback, arg)
    stormTimeline[#stormTimeline + 1] = at(frame, function(inst, r)
        if stormReady(inst, r) then
            callback(inst, r, arg)
        end
    end)
end

for index = 1, #STORM_BRANCHES do
    local shift = (index - 1) * 6
    stormAt(12 + shift, function(inst, r)
        dropStormFeather(inst, r, r.branches[index])
    end)
    stormAt(24 + shift, function(inst, r)
        landStormFeather(inst, r, r.branches[index])
    end)
    local launch = 80 + (index - 1) * 9
    stormAt(launch, function(inst, r)
        launchFront(inst, r, r.branches[index])
    end)
    for step = 1, 5 do
        stormAt(launch + step * 6, function(inst, r)
            advanceFront(inst, r, r.branches[index], step)
        end)
    end
    stormAt(launch + 55, function(inst, r)
        stormStrike(inst, r, r.branches[index])
    end)
end
stormAt(65, function(inst)
    inst.AnimState:PlayAnimation("taunt_pre")
    inst.AnimState:PushAnimation("taunt", false)
end)
stormAt(171, finalWarning)
stormAt(207, finalStrike, 1)
stormAt(335, finalStrike, 2)
table.sort(stormTimeline, function(a, b)
    return a.time < b.time
end)

M.states = {
    State({
        name = M7,
        tags = { "busy", "attack", "longattack" },
        onenter = function(inst, r)
            if not enter(inst, r, M7) then
                return
            end
            inst.components.locomotor:Stop()
            inst.Physics:Stop()
            inst.Transform:SetRotation(r.yaw)
            inst.AnimState:PlayAnimation("taunt_pre")
            inst.SoundEmitter:PlaySound(SOUND .. "flap")
            for _, q in ipairs({ 1.85, 4.65 }) do
                for s = -1.5, 10.5, 1.5 do
                    local mark = stormFx(r, "asc_moose_gate", s, q, 1.6, GATE_TINT)
                    if not mark then
                        inst.sg:SetTimeout(FRAMES)
                        return
                    end
                    mark.AnimState:SetAddColour(0.04, 0.14, 0.04, 0)
                    mark.AnimState:SetMultColour(0.25, 0.95, 0.45, 0.94)
                end
            end
            for i, branch in ipairs(r.branches) do
                local mark = stormFx(r, "asc_moose_edge", 0.9, branch.q, 1.35, PREVIEW_TINT)
                if mark then
                    mark:DoTaskInTime((24 + (i - 1) * 6) * FRAMES, mark.Remove)
                end
            end
            inst.sg:SetTimeout(351 * FRAMES)
            event(inst, r, "storm-start", { x = r.x, z = r.z, u = r.u, v = r.v, gate_lo = 1.85, gate_hi = 4.65 })
        end,
        onupdate = function(inst)
            local r = inst.sg.statemem.round
            if not stormReady(inst, r) then
                return
            end
            for i, branch in ipairs(r.branches) do
                if branch.falling and branch.falling:IsValid() then
                    local time = inst.sg:GetTimeInState() / FRAMES
                    branch.falling.Transform:SetPosition(branch.x, math.max(0, (18 + i * 6 - time) * 0.2), branch.z)
                end
                if (branch.warning or branch.final) and not sourceReady(r, branch) then
                    clearMarks(branch.warning)
                    clearMarks(branch.final)
                    branch.warning, branch.final = nil, nil
                end
            end
        end,
        timeline = stormTimeline,
        ontimeout = function(inst)
            local r = inst.sg.statemem.round
            stateTimeout(inst, r and r.finalLanded == 2 and "completed" or "storm-incomplete")
        end,
        onexit = exit,
    }),
    State({
        name = M1,
        tags = { "busy", "attack" },
        onenter = function(inst, r)
            if not enter(inst, r, M1) then
                return
            end
            inst.components.locomotor:Stop()
            inst.Physics:Stop()
            inst.Transform:SetRotation(r.yaw)
            revealFeet(inst, r)
            inst.AnimState:PlayAnimation("honk")
            inst.AnimState:PushAnimation("idle", true)
            for i = 1, 4 do
                local a = 0.85 + 0.95 * i
                edgeMarks(
                    r,
                    r.x + r.u * a,
                    r.z + r.v * a,
                    WIND_HALF_LENGTH,
                    WIND_HALF_WIDTH,
                    PREVIEW_TINT,
                    (12 + (i - 1) * 4) * FRAMES
                )
            end
            inst.sg:SetTimeout(57 * FRAMES)
            event(inst, r, "wind-start", { x = r.x, z = r.z, u = r.u, v = r.v, fx = r.fx, fz = r.fz })
        end,
        timeline = {
            at(2, function(inst)
                inst.SoundEmitter:PlaySound(SOUND .. "flap")
            end),
            at(10, function(inst)
                inst.SoundEmitter:PlaySound(SOUND .. "flap")
            end),
            at(12, function(inst)
                inst.SoundEmitter:PlaySound(SOUND .. "swhoosh")
            end),
            at(12, windBeat, 1),
            at(16, windBeat, 2),
            at(20, windBeat, 3),
            at(24, windBeat, 4),
            at(54, connect),
        },
        ontimeout = function(inst)
            stateTimeout(inst, "wind-timeout")
        end,
        onexit = exit,
    }),
    State({
        -- ChaseAndAttack otherwise stops the locomotor while the target is in reach.
        name = M4,
        tags = { "busy", "attack", "longattack" },
        onenter = function(inst, r)
            if not enter(inst, r, M4) then
                return
            end
            inst.components.locomotor:Stop()
            inst.Physics:Stop()
            inst.AnimState:PlayAnimation("taunt_pre")
            r.feather.AnimState:SetAddColour(0.64, 0.46, 0.14, 0)
            local x, z = r.fx + r.u * 0.95, r.fz + r.v * 0.95
            edgeMarks(r, x, z, STEP_HALF_LENGTH, STEP_HALF_WIDTH, LANDING_TINT, 21 * FRAMES)
            edgeMarks(r, x, z, -STEP_HALF_LENGTH, STEP_HALF_WIDTH, LANDING_TINT, 21 * FRAMES)
            inst.sg:SetTimeout(33 * FRAMES)
            event(inst, r, "step-lock", { x = r.fx, z = r.fz, yaw = r.yaw, guid = r.feather.GUID })
        end,
        -- Only state/identity/time checks each tick, with no spatial query.
        onupdate = function(inst)
            local r = inst.sg.statemem.round
            if owns(inst, r, M4) and not r.impacted then
                stepReady(inst, r)
            end
        end,
        timeline = { at(12, startStep), at(21, land) },
        ontimeout = function(inst)
            stateTimeout(inst, "completed")
        end,
        onexit = exit,
    }),
    State({
        name = M2,
        tags = { "busy", "attack" },
        onenter = function(inst, r)
            if not enter(inst, r, M2) then
                return
            end
            inst.components.locomotor:Stop()
            inst.Physics:Stop()
            if not r.bodyAlpha then
                revealFeet(inst, r)
            end
            inst.Transform:SetRotation(r.yaw)
            inst.AnimState:PlayAnimation("honk")
            for index, point in ipairs(r.points) do
                local fx = visual(r, "asc_moose_edge", point.x, point.z, 2.0, PREVIEW_TINT)
                if fx then
                    fx:DoTaskInTime((12 + (index - 1) * 5) * FRAMES, fx.Remove)
                end
            end
            event(inst, r, "rain-start")
            inst.sg:SetTimeout(47 * FRAMES)
        end,
        timeline = {
            at(10, function(inst)
                inst.SoundEmitter:PlaySound(SOUND .. "flap")
            end),
            at(12, rainPoint, 1),
            at(17, rainPoint, 2),
            at(22, rainPoint, 3),
            at(44, afterRain),
        },
        ontimeout = function(inst)
            stateTimeout(inst, "rain-timeout")
        end,
        onexit = exit,
    }),
    State({
        name = M3,
        tags = { "busy", "attack" },
        onenter = function(inst, r)
            if not enter(inst, r, M3) then
                return
            end
            local wire = r.wire
            inst.Transform:SetRotation(math.atan2(-wire.v, wire.u) / DEGREES)
            inst.AnimState:PlayAnimation("honk")
            wire.node.feather.AnimState:SetAddColour(0.45, 0.69, 1, 0)
            local count = math.ceil(wire.length / 0.58)
            for i = 1, count do
                local distance = i * wire.length / count
                local fx = visual(
                    r,
                    "asc_moose_edge",
                    wire.x + wire.u * distance,
                    wire.z + wire.v * distance,
                    1.36,
                    PREVIEW_TINT
                )
                if fx then
                    fx.Transform:SetRotation(math.atan2(-wire.v, wire.u) / DEGREES)
                    wire.marks[#wire.marks + 1] = fx
                    fx:DoTaskInTime(39 * FRAMES, fx.Remove)
                end
            end
            event(inst, r, "wire-lock", { guid = wire.node.feather.GUID, length = wire.length })
            inst.sg:SetTimeout(43 * FRAMES)
        end,
        -- Identity only. Clearing the linked node removes future damage immediately.
        onupdate = function(inst)
            local r = inst.sg.statemem.round
            if owns(inst, r, M3) and not r.discharged then
                wireReady(inst, r)
            end
        end,
        timeline = {
            at(13, function(inst)
                inst.SoundEmitter:PlaySound(SOUND .. "swhoosh")
            end),
            at(32, discharge),
            at(40, afterWire),
        },
        ontimeout = function(inst)
            stateTimeout(inst, "wire-timeout")
        end,
        onexit = exit,
    }),
    State({
        name = M5,
        tags = { "busy", "attack", "longattack" },
        onenter = function(inst, r)
            if not enter(inst, r, M5) then
                return
            end
            inst.components.locomotor:Stop()
            inst.Physics:Stop()
            revealFeet(inst, r)
            inst.AnimState:PlayAnimation("taunt_pre")
            for _, point in ipairs(r.arc) do
                local fx =
                    visual(r, "asc_moose_edge", point.x + point.outX * 0.8, point.z + point.outZ * 0.8, 2, LANDING_TINT)
                if fx then
                    fx:DoTaskInTime(43 * FRAMES, fx.Remove)
                end
            end
            event(inst, r, "guard-start", { guid = r.chick.GUID })
            inst.sg:SetTimeout(58 * FRAMES)
        end,
        timeline = {
            at(14, guardHop, 1),
            at(23, guardLand, 1),
            at(34, guardHop, 2),
            at(43, guardLand, 2),
            at(55, afterGuard),
        },
        ontimeout = function(inst)
            stateTimeout(inst, "guard-timeout")
        end,
        onexit = exit,
    }),
    State({
        name = M6,
        tags = { "busy", "attack" },
        onenter = function(inst, r)
            if not enter(inst, r, M6) then
                return
            end
            inst.Transform:SetRotation(r.yaw)
            inst.AnimState:PlayAnimation("honk")
            for _, point in ipairs(r.points) do
                if sameFeather(r, point.feather) then
                    point.feather.AnimState:SetAddColour(0.35, 0.67, 0.8, 0)
                end
            end
            event(inst, r, "scatter-start")
            inst.sg:SetTimeout(32 * FRAMES)
        end,
        timeline = { at(15, scatter) },
        ontimeout = function(inst)
            stateTimeout(inst, "completed")
        end,
        onexit = exit,
    }),
    State({
        name = RECOVER,
        tags = { "busy" },
        onenter = function(inst, r)
            if not enter(inst, r, RECOVER) then
                return
            end
            clean(r)
            restoreBody(inst, r)
            inst.Physics:Stop()
            inst.AnimState:PlayAnimation("taunt_pst")
            inst.AnimState:PushAnimation("idle", true)
            inst.sg:SetTimeout(r.chain == "M7" and 5 or 1.2)
            event(inst, r, "recovery", {
                reason = r.reason,
                attackable = inst.components.combat:CanBeAttacked(r.target)
                    and not inst.components.health:IsInvincible()
                    and not inst:HasTag("noattack")
                    and not inst.sg:HasStateTag("noattack"),
            })
        end,
        ontimeout = function(inst)
            inst.sg:GoToState("idle")
        end,
        onexit = exit,
    }),
}

local function rainPoints(x, z, u, v, distance)
    local points = {}
    for i = 1, 3 do
        local along = distance + (i - 2) * 0.7
        local side = (i - 2) * 1.05
        local px, pz = x + along * u - side * v, z + along * v + side * u
        if not ground(px, pz) then
            return
        end
        points[i] = { x = px, z = pz }
    end
    return points
end

local function guardRoute(inst, target, x, z)
    local egg = inst.components.entitytracker:GetEntity("egg")
    if not egg or not egg:IsValid() or not egg.components.herd then
        return
    end
    local chosen, nearest
    -- The local query visits only nearby mosslings when the scheduler considers C3.
    for _, chick in ipairs(TheSim:FindEntities(x, 0, z, 3.8, { "mossling" })) do
        if ownChick(inst, chick) then
            local cx, _, cz = chick.Transform:GetWorldPosition()
            local distance = (x - cx) ^ 2 + (z - cz) ^ 2
            if
                distance >= 2 ^ 2
                and (not nearest or distance < nearest or distance == nearest and chick.GUID < chosen.GUID)
            then
                chosen, nearest = chick, distance
            end
        end
    end
    if not chosen then
        return
    end
    local cx, _, cz = chosen.Transform:GetWorldPosition()
    local tx, _, tz = target.Transform:GetWorldPosition()
    local radius = math.sqrt(nearest)
    local start = math.atan2(z - cz, x - cx)
    local turn = ((x - cx) * (tz - cz) - (z - cz) * (tx - cx)) >= 0 and 1 or -1
    local arc = {}
    local ax, az = x, z
    for i = 1, 2 do
        local angle = start + turn * 0.54 * i
        local ux, uz = math.cos(angle), math.sin(angle)
        local nx, nz = cx + radius * ux, cz + radius * uz
        local dx, dz = nx - ax, nz - az
        local length = math.sqrt(dx * dx + dz * dz)
        if not clearPath(inst, ax, az, dx / length, dz / length, length) then
            return
        end
        arc[i] = { x = nx, z = nz, outX = ux, outZ = uz }
        ax, az = nx, nz
    end
    local last = arc[2]
    local u, v = -last.outZ * turn, last.outX * turn
    local points = rainPoints(ax, az, u, v, 2.65)
    if points then
        return { chick = chosen, cx = cx, cz = cz, arc = arc, points = points, u = u, v = v }
    end
end

local ROOTS = { M1, M2, M5 }

local function stormField(r)
    for step = 0, 19 do
        local s = -8 + step * 18.5 / 19
        for q = -10, 10 do
            local x, z = stormPoint(r, s, q)
            if not ground(x, z) then
                return false
            end
        end
    end
    return true
end

function M.TryStart(inst, target)
    target = target or inst.components.combat.target
    if
        inst._asc_moose_round
        or GetTime() < (inst._asc_moose_next or 0)
        or not alive(inst)
        or not alive(target)
        or not target:HasTag("player")
        or inst.components.combat.target ~= target
        or inst.CanDisarm
        or nativePriority(inst)
        or inst.sg:HasStateTag("busy")
        or not (inst.sg:HasStateTag("idle") or inst.sg:HasStateTag("moving"))
    then
        return false
    end
    local x, _, z = inst.Transform:GetWorldPosition()
    local tx, _, tz = target.Transform:GetWorldPosition()
    local dx, dz = tx - x, tz - z
    local distance = math.sqrt(dx * dx + dz * dz)
    if distance < 1.45 or distance > 5.85 then
        return false
    end
    local home = inst.components.knownlocations:GetLocation("landpoint")
    if home and (x - home.x) ^ 2 + (z - home.z) ^ 2 > 21 ^ 2 then
        return false
    end
    local u, v, root, r = dx / distance, dz / distance
    if inst._asc_moose_storm_ready then
        local sideStep = 2.24
        local gateX, gateZ = x - u * 1.5 - v * 3.25, z - v * 1.5 + u * 3.25
        if clearPath(inst, x, z, v, -u, sideStep) and clearPath(inst, gateX, gateZ, u, v, 12.5) then
            local storm = {
                chain = "M7",
                x = x,
                z = z,
                u = u,
                v = v,
                finalBeat = 0,
                sx = x + v * sideStep,
                sz = z - u * sideStep,
                branches = {},
            }
            for _, bounds in ipairs(STORM_BRANCHES) do
                local q, lo, hi, length = unpack(bounds)
                local fx, fz = stormPoint(storm, 0.9, q)
                if clearPath(inst, fx, fz, u, v, length) then
                    storm.branches[#storm.branches + 1] = { q = q, lo = lo, hi = hi, x = fx, z = fz, length = length }
                end
            end
            if #storm.branches == #STORM_BRANCHES and stormField(storm) then
                root, r = M7, storm
                inst._asc_moose_storm_ready = nil
            end
        end
    end
    for offset = 0, #ROOTS - 1 do
        if r then
            break
        end
        local slot = ((inst._asc_moose_last_root or 0) + offset) % #ROOTS + 1
        if slot == 1 and distance >= 2.8 then
            local angle = 0.17 * (inst._asc_moose_wind_side or 1)
            local wu = u * math.cos(angle) - v * math.sin(angle)
            local wv = v * math.cos(angle) + u * math.sin(angle)
            if clearPath(inst, x, z, wu, wv, STEP) then
                r = { u = wu, v = wv, fx = x + wu * STEP, fz = z + wv * STEP }
                inst._asc_moose_wind_side = -(inst._asc_moose_wind_side or 1)
            end
        elseif slot == 2 then
            local points = rainPoints(x, z, u, v, math.max(1.8, math.min(5.3, distance)))
            if points then
                r = { u = u, v = v, points = points }
            end
        elseif slot == 3 then
            r = guardRoute(inst, target, x, z)
        end
        if r then
            inst._asc_moose_last_root = slot
            root, r.chain = ROOTS[slot], "C" .. slot
            break
        end
    end
    if not r then
        return false
    end
    inst._asc_moose_serial = (inst._asc_moose_serial or 0) + 1
    r.id, r.target, r.x, r.z = inst._asc_moose_serial, target, x, z
    r.yaw, r.beat = math.atan2(-r.v, r.u) / DEGREES, 0
    r.guardProgress = 0
    r.hits, r.resources =
        {
            M1 = {},
            M2 = {},
            M3 = {},
            M4 = {},
            M5 = {},
            M6 = {},
            ["M7-drop"] = {},
            ["M7-front"] = {},
            ["M7-bolt"] = {},
            ["M7-final-1"] = {},
            ["M7-final-2"] = {},
        }, {}
    inst._asc_moose_round = r
    inst.components.combat:StartAttack()
    transfer(inst, r, root)
    return true
end

return M
