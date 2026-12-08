local M = {}
local M4, M5, RECOVER = "asc_df_m4", "asc_df_m5", "asc_df_recover"
local LENGTH, SPACING, MAX_HEAT = 7, 1.05, 6
local HEAT_SIDE, COLD_SIDE, HEAT_R, POUNCE_R = 2.55, 3.1, 1.22, 1.85
local BODY_R, HEAT_TIME = 1.4, 2.2
local FAN_TIME, FAN_STEP, M4_DAMAGE = 2, 0.1, 50
local STRUCTURES = { "structure" }
local SOUND = "dontstarve_DLC001/creatures/dragonfly/"
local EXCLUDE = { "INLIMBO", "FX", "player", "playerghost" }
local TAGS = { "busy", "attack", "longattack" }

local function valid(e)
    return e ~= nil and e:IsValid()
end

local function report(inst, cast, event, row)
    row = row or {}
    row.event = event
    row.round = cast.round
    inst:PushEvent("asc_df_slice_event", row)
end

local function spawn(name, x, y, z)
    local fx = SpawnPrefab("asc_df_" .. name)
    fx.Transform:SetPosition(x, y, z)
    return fx
end

local function remove(fx)
    if valid(fx) then
        fx:Remove()
    end
end

local function ground(x, z)
    local map = TheWorld.Map
    return map:IsAboveGroundAtPoint(x, 0, z)
        and map:IsPassableAtPoint(x, 0, z)
        and not map:IsPointNearHole(Vector3(x, 0, z))
end

local function corridor(inst, x, z, ex, ez, radius)
    local dx, dz = ex - x, ez - z
    local len = math.sqrt(dx * dx + dz * dz)
    local nx, nz = len > 0 and -dz / len or 0, len > 0 and dx / len or 1
    local steps = math.max(1, math.ceil(len / 0.6))
    for i = 0, steps do
        local px, pz = x + dx * i / steps, z + dz * i / steps
        if
            not ground(px, pz)
            or not ground(px + nx * radius, pz + nz * radius)
            or not ground(px - nx * radius, pz - nz * radius)
        then
            return false
        end
    end
    for _, e in ipairs(TheSim:FindEntities((x + ex) / 2, 0, (z + ez) / 2, len / 2 + radius + 2.5, nil, EXCLUDE)) do
        if e ~= inst and e.Physics ~= nil and e.Physics:IsActive() then
            local r = e:GetPhysicsRadius(0)
            local mask = e.Physics:GetCollisionMask()
            if r > 0.1 and (checkbit(mask, COLLISION.CHARACTERS) or checkbit(mask, COLLISION.GIANTS)) then
                local px, _, pz = e.Transform:GetWorldPosition()
                local t = len > 0 and math.clamp(((px - x) * dx + (pz - z) * dz) / (len * len), 0, 1) or 0
                if distsq(px, pz, x + dx * t, z + dz * t) < (radius + r) ^ 2 then
                    return false
                end
            end
        end
    end
    return true
end

local function onLine(cast, along, side)
    return cast.x + cast.ux * along + cast.nx * side, cast.z + cast.uz * along + cast.nz * side
end

local function targetValid(inst, target)
    return valid(target)
        and target:HasTag("player")
        and not target:HasTag("playerghost")
        and not target.components.health:IsDead()
        and inst.components.combat.target == target
        and inst:IsNear(target, 24)
end

local function needsNative(inst)
    return inst.enraged
        or inst.reset
        or inst.sg.mem.flyover
        or inst.sg.mem.wantstospawn
        or inst.components.rampingspawner:GetCurrentWave() > 0
end

local function ready(inst, cast)
    return cast ~= nil
        and inst._asc_df_cast == cast
        and not inst.components.health:IsDead()
        and targetValid(inst, cast.target)
        and not needsNative(inst)
end

local function stopMotion(inst, cast)
    inst.Physics:ClearMotorVelOverride()
    inst.Physics:Stop()
    if cast.overplayers then
        inst.Physics:CollidesWith(COLLISION.CHARACTERS)
        cast.overplayers = nil
    end
end

local function clearCues(cast)
    remove(cast.tail)
    remove(cast.shadow)
    cast.tail, cast.shadow = nil, nil
end

local function clearFan(cast)
    if cast.fan_task then
        cast.fan_task:Cancel()
        cast.fan_task = nil
    end
    for _, flame in pairs(cast.fan_fx or {}) do
        remove(flame)
    end
    cast.fan_fx = nil
end

local function clearHeat(cast)
    if cast.heat_task then
        cast.heat_task:Cancel()
        cast.heat_task = nil
    end
    for _, patch in ipairs(cast.heat) do
        remove(patch.flame)
    end
    cast.heat = {}
end

function M.Clear(inst)
    local cast = inst._asc_df_cast
    if cast then
        inst._asc_df_cast = nil
        clearCues(cast)
        clearHeat(cast)
        clearFan(cast)
        remove(cast.impact)
        if cast.phase ~= "native" then
            stopMotion(inst, cast)
            inst.AnimState:SetScale(1, 1)
        end
    end
end

local function fanWidth(along)
    return 0.4 + 0.18 * along
end

local function inFan(cast, x, z, reach, radius)
    local dx, dz = x - cast.x, z - cast.z
    for _, lane in ipairs(cast.fan_lanes) do
        local along = dx * lane.ux + dz * lane.uz
        local side = math.abs(dz * lane.ux - dx * lane.uz)
        if along >= -radius and along <= reach + radius and side <= fanWidth(math.max(0, along)) + radius then
            return true
        end
    end
    return false
end

local function destroyBuilding(inst, cast, building)
    cast.fan_built[building] = true
    local guid, prefab = building.GUID, building.prefab
    local workable = building.components.workable
    local health = building.components.health
    local was_alive = health and not health:IsDead()
    local method = "none"
    if workable and workable:CanBeWorked() and workable:GetWorkAction() == ACTIONS.HAMMER then
        method = "hammer"
        workable:Destroy(inst)
    elseif was_alive then
        method = "kill"
        health:Kill()
    end
    local present = valid(building)
    local destroyed = not present or (was_alive and health:IsDead())
    report(
        inst,
        cast,
        destroyed and "m4-building" or "m4-building-retained",
        { guid = guid, prefab = prefab, method = method, entity_present = present }
    )
end

-- Twenty-one bounded updates per sweep: one local structure query, at most
-- 45 flames and one pass over the current player list on each update.
local function updateFan(inst, cast, age)
    if inst._asc_df_cast ~= cast then
        return
    end
    if inst.reset or not targetValid(inst, cast.target) then
        clearFan(cast)
        return
    end
    local reach = math.min(age / FAN_TIME, 1) * LENGTH
    for index, lane in ipairs(cast.fan_lanes) do
        for row = 1, 5 do
            local along = reach * row / 5
            for edge = -1, 1 do
                local offset = fanWidth(along) * edge * 0.72
                local x = cast.x + lane.ux * along - lane.uz * offset
                local z = cast.z + lane.uz * along + lane.ux * offset
                local i = (index - 1) * 15 + (row - 1) * 3 + edge + 2
                if reach >= 0.4 and ground(x, z) then
                    local flame = cast.fan_fx[i]
                    if not valid(flame) then
                        cast.fan_fx[i] = spawn("fan_ember", x, 0, z)
                    else
                        flame.Transform:SetPosition(x, 0, z)
                    end
                else
                    remove(cast.fan_fx[i])
                end
            end
        end
    end
    for _, building in ipairs(TheSim:FindEntities(cast.x, 0, cast.z, reach + 2.75, STRUCTURES, EXCLUDE)) do
        if valid(building) and building ~= inst and not cast.fan_built[building] then
            local x, _, z = building.Transform:GetWorldPosition()
            local radius = building:GetPhysicsRadius(0)
            local dx, dz = x - cast.x, z - cast.z
            local along = dx * cast.ux + dz * cast.uz
            local side = math.abs(dz * cast.ux - dx * cast.uz)
            local inBody = along >= 0
                and along <= math.min(cast.progress + BODY_R, LENGTH) + radius
                and side <= BODY_R + radius
            if inBody or inFan(cast, x, z, reach, radius) then
                destroyBuilding(inst, cast, building)
                if inst._asc_df_cast ~= cast then
                    return
                end
            end
        end
    end
    for _, player in ipairs(AllPlayers) do
        if
            not cast.hit4[player]
            and valid(player)
            and not player:HasTag("playerghost")
            and player.components.combat:CanBeAttacked(inst)
        then
            local x, _, z = player.Transform:GetWorldPosition()
            if ground(x, z) and inFan(cast, x, z, reach, 0) then
                cast.hit4[player] = true
                player.components.combat:GetAttacked(inst, M4_DAMAGE)
                report(inst, cast, "m4-hit", { player = player.GUID, x = x, z = z, raw = M4_DAMAGE })
                if inst._asc_df_cast ~= cast then
                    return
                end
            end
        end
    end
    if age >= FAN_TIME then
        report(inst, cast, "m4-fan-full", { reach = reach, width = 2 * fanWidth(reach), age = age })
        cast.fan_full = true
    end
end

local function startFan(inst, cast)
    cast.fan_started = GetTime()
    cast.fan_fx, cast.fan_lanes, cast.fan_built = {}, {}, {}
    for i, turn in ipairs({ -22, 0, 22 }) do
        local radians = (cast.yaw + turn) * DEGREES
        cast.fan_lanes[i] = { ux = math.cos(radians), uz = -math.sin(radians) }
    end
    report(inst, cast, "m4-fan-start", { x = cast.x, z = cast.z, yaw = cast.yaw, lanes = 3, duration = FAN_TIME })
    cast.fan_task = inst:DoPeriodicTask(FAN_STEP, function()
        if inst._asc_df_cast ~= cast then
            return
        end
        if cast.fan_full then
            clearFan(cast)
            report(inst, cast, "m4-fan-clear")
        else
            updateFan(inst, cast, GetTime() - cast.fan_started)
        end
    end)
end

local function hit(inst, cast, skill, x, z, radius, damage, hits)
    for _, p in ipairs(AllPlayers) do
        if not hits[p] and valid(p) and not p:HasTag("playerghost") and p.components.combat:CanBeAttacked(inst) then
            local px, _, pz = p.Transform:GetWorldPosition()
            if distsq(x, z, px, pz) <= radius * radius then
                hits[p] = true
                p.components.combat:GetAttacked(inst, damage)
                report(inst, cast, skill .. "-hit", { player = p.GUID, x = px, z = pz, raw = damage })
                if inst._asc_df_cast ~= cast then
                    return
                end
            end
        end
    end
end

-- Every four frames, at most six patches against the current player list.
local function tickHeat(inst, cast)
    if inst._asc_df_cast ~= cast then
        return
    end
    if inst.reset or not targetValid(inst, cast.target) then
        clearHeat(cast)
        return
    end
    local now = GetTime()
    local live = 0
    for _, patch in ipairs(cast.heat) do
        if patch.expires <= now then
            remove(patch.flame)
        elseif valid(patch.flame) then
            live = live + 1
            hit(inst, cast, "m4", patch.x, patch.z, HEAT_R, M4_DAMAGE, cast.hit4)
            if inst._asc_df_cast ~= cast then
                return
            end
        end
    end
    if live == 0 and cast.phase ~= "sweep" then
        clearHeat(cast)
        report(inst, cast, "heat-clear")
    end
end

local function releaseHeat(inst, cast, along)
    local x, z = onLine(cast, along, HEAT_SIDE)
    if not ground(x, z) then
        return false
    end
    local patch = {
        x = x,
        z = z,
        along = along,
        expires = GetTime() + HEAT_TIME,
        flame = spawn("ember", x, 0, z),
    }
    cast.heat[#cast.heat + 1] = patch
    if not cast.heat_task then
        cast.heat_task = inst:DoPeriodicTask(4 * FRAMES, function()
            tickHeat(inst, cast)
        end)
    end
    report(inst, cast, "heat", { x = x, z = z, along = along, actual = cast.progress })
    return true
end

local function edgeOpen(inst, cast, x, z, mx, mz)
    local ex, ez = mx - cast.nx * 3.8, mz - cast.nz * 3.8
    return corridor(inst, x, z, mx, mz, BODY_R)
        and ground(mx + cast.nx * POUNCE_R, mz + cast.nz * POUNCE_R)
        and corridor(inst, mx, mz, ex, ez, POUNCE_R)
end

function M.CanPounce(inst, cast)
    if
        cast == nil
        or not ready(inst, cast)
        or cast.phase ~= "brake"
        or cast.progress < 6.75
        or #cast.heat ~= MAX_HEAT
        or cast.fan_task
    then
        return
    end
    local last = cast.heat[MAX_HEAT]
    if last.expires <= GetTime() or not valid(last.flame) then
        return
    end
    local x, _, z = inst.Transform:GetWorldPosition()
    local mx, mz = onLine(cast, last.along, -COLD_SIDE)
    if edgeOpen(inst, cast, x, z, mx, mz) then
        return { x = mx, z = mz, heat = last }
    end
end

local function leave(inst, nextstate)
    local cast = inst.sg.statemem.cast
    if not cast or inst._asc_df_cast ~= cast then
        return
    end
    stopMotion(inst, cast)
    inst.AnimState:SetScale(1, 1)
    clearCues(cast)
    if cast.next ~= nextstate then
        cast.phase = "native"
        cast.landing = nil
        if inst.reset or inst.components.health:IsDead() or not targetValid(inst, cast.target) then
            clearHeat(cast)
            clearFan(cast)
            remove(cast.impact)
        end
        report(inst, cast, "native", { state = nextstate, reason = cast.reason or "native-takeover" })
    end
    cast.next = nil
end

local function transition(inst, cast, state)
    cast.next = state
    inst.sg:GoToState(state, cast)
end

local function recover(inst, cast, reason)
    if cast then
        cast.reason = reason
    end
    if not ready(inst, cast) then
        inst.sg:GoToState("idle")
    else
        transition(inst, cast, RECOVER)
    end
end

local function move(inst, yaw, speed)
    inst.Transform:SetRotation(yaw)
    inst.Physics:SetMotorVelOverride(speed, 0, 0)
end

local function tailPosition(inst, cast)
    local x, _, z = inst.Transform:GetWorldPosition()
    cast.tail.Transform:SetPosition(
        x - cast.ux * 0.8 + cast.nx * HEAT_SIDE,
        0.70,
        z - cast.uz * 0.8 + cast.nz * HEAT_SIDE
    )
end

local sweep = State({
    name = M4,
    tags = TAGS,
    onenter = function(inst, cast)
        if not cast or not ready(inst, cast) or cast.phase ~= "start" then
            inst.sg:GoToState("idle")
            return
        end
        inst.sg.statemem.cast = cast
        cast.phase = "windup"
        inst.components.combat:StartAttack()
        inst.components.locomotor:Stop()
        inst.Transform:SetRotation(cast.yaw)
        inst.AnimState:SetScale(1, 0.77)
        inst.AnimState:PlayAnimation("walk_angry_pre")
        inst.SoundEmitter:PlaySound(SOUND .. "angry")
        cast.tail = spawn("tail", cast.x, 0.55, cast.z)
        tailPosition(inst, cast)
        inst.sg:SetTimeout(16 * FRAMES)
        report(inst, cast, "m4-start", {
            x = cast.x,
            z = cast.z,
            ux = cast.ux,
            uz = cast.uz,
            nx = cast.nx,
            nz = cast.nz,
            target = cast.target.GUID,
        })
    end,
    ontimeout = function(inst)
        local cast = inst.sg.statemem.cast
        if not ready(inst, cast) then
            recover(inst, cast, "m4-native")
        elseif cast.phase == "windup" then
            startFan(inst, cast)
            cast.phase = "sweep"
            cast.stalled = GetTime()
            inst.AnimState:PlayAnimation("walk_angry", true)
            move(inst, cast.yaw, 8.5)
            inst.sg:SetTimeout(1.7)
            report(inst, cast, "m4-move")
        elseif cast.phase == "brake" then
            if cast.fan_task then
                inst.sg:SetTimeout(3 * FRAMES)
                return
            end
            cast.landing = M.CanPounce(inst, cast)
            if cast.landing then
                transition(inst, cast, M5)
            else
                recover(inst, cast, "cold-edge-unavailable")
            end
        else
            recover(inst, cast, "sweep-timeout")
        end
    end,
    -- Every SG frame: movement projection, one terrain sample and a bounded
    -- catch-up over the six already-traversed heat sample positions.
    onupdate = function(inst)
        local cast = inst.sg.statemem.cast
        if not ready(inst, cast) then
            recover(inst, cast, "m4-native")
            return
        end
        if cast.phase == "brake" then
            local scale = 0.77 + 0.23 * math.clamp((GetTime() - cast.braking) / (14 * FRAMES), 0, 1)
            inst.AnimState:SetScale(1, scale)
            return
        end
        if cast.phase ~= "sweep" then
            return
        end
        local x, _, z = inst.Transform:GetWorldPosition()
        local dx, dz = x - cast.x, z - cast.z
        local along, side = dx * cast.ux + dz * cast.uz, dx * cast.nx + dz * cast.nz
        if
            math.abs(side) > 0.65
            or not ground(x, z)
            or not ground(x + cast.ux * 0.3, z + cast.uz * 0.3)
            or GetTime() - cast.stalled > 7 * FRAMES
        then
            recover(inst, cast, "sweep-blocked")
            return
        end
        if along > cast.progress + 0.025 then
            cast.progress = along
            cast.stalled = GetTime()
        end
        while #cast.heat < MAX_HEAT and cast.progress >= (#cast.heat + 1) * SPACING + 0.5 do
            if not releaseHeat(inst, cast, (#cast.heat + 1) * SPACING) then
                recover(inst, cast, "heat-ground-invalid")
                return
            end
        end
        if along >= 6.9 then
            stopMotion(inst, cast)
            remove(cast.tail)
            cast.tail = nil
            cast.phase, cast.braking = "brake", GetTime()
            inst.AnimState:PlayAnimation("walk_angry_pst")
            inst.sg:SetTimeout(14 * FRAMES)
            report(inst, cast, "m4-brake", { x = x, z = z, actual = along, patches = #cast.heat })
        else
            tailPosition(inst, cast)
            local speed = 3 + 5.5 * math.clamp((LENGTH - along) / 1.5, 0, 1)
            move(inst, cast.yaw, math.min(speed, (LENGTH - along) / FRAMES))
        end
    end,
    onexit = leave,
})

local pounce = State({
    name = M5,
    tags = TAGS,
    onenter = function(inst, cast)
        local landing = M.CanPounce(inst, cast)
        if not landing or not cast.landing or landing.heat ~= cast.landing.heat then
            inst.sg:GoToState("idle")
            return
        end
        inst.sg.statemem.cast = cast
        cast.phase = "aim"
        local x, _, z = inst.Transform:GetWorldPosition()
        cast.px, cast.pz = x, z
        local dx, dz = landing.x - x, landing.z - z
        cast.pdist = math.sqrt(dx * dx + dz * dz)
        cast.pux, cast.puz = dx / cast.pdist, dz / cast.pdist
        cast.pyaw = inst:GetAngleToPoint(landing.x, 0, landing.z)
        inst.Transform:SetRotation(cast.pyaw)
        inst.AnimState:PlayAnimation("taunt_pre")
        cast.shadow = spawn("pounce_shadow", landing.x, 0, landing.z)
        inst.sg:SetTimeout(24 * FRAMES)
        report(inst, cast, "m5-lock", { x = landing.x, z = landing.z, fromx = x, fromz = z, yaw = cast.pyaw })
    end,
    ontimeout = function(inst)
        local cast = inst.sg.statemem.cast
        if not ready(inst, cast) then
            recover(inst, cast, "m5-native")
            return
        end
        local p = cast.landing
        if cast.phase ~= "aim" then
            recover(inst, cast, "pounce-timeout")
        elseif not valid(cast.shadow) or not edgeOpen(inst, cast, cast.px, cast.pz, p.x, p.z) then
            recover(inst, cast, "landing-invalid")
        else
            cast.phase = "dive"
            cast.overplayers = checkbit(inst.Physics:GetCollisionMask(), COLLISION.CHARACTERS)
            if cast.overplayers then
                inst.Physics:ClearCollidesWith(COLLISION.CHARACTERS)
            end
            inst.AnimState:PlayAnimation("land")
            move(inst, cast.pyaw, cast.pdist / (16 * FRAMES))
            cast.dive = GetTime()
            inst.sg:SetTimeout(23 * FRAMES)
            report(inst, cast, "m5-dive")
        end
    end,
    -- Every SG frame: track actual movement and one ground sample. No retargeting.
    onupdate = function(inst)
        local cast = inst.sg.statemem.cast
        if not ready(inst, cast) then
            recover(inst, cast, "m5-native")
            return
        end
        if cast.phase ~= "dive" then
            return
        end
        local x, _, z = inst.Transform:GetWorldPosition()
        local p = cast.landing
        local along = (x - cast.px) * cast.pux + (z - cast.pz) * cast.puz
        local side = (z - cast.pz) * cast.pux - (x - cast.px) * cast.puz
        if math.abs(side) > 0.55 or not ground(x, z) then
            recover(inst, cast, "pounce-blocked")
        elseif distsq(x, z, p.x, p.z) <= 0.32 ^ 2 then
            stopMotion(inst, cast)
            if GetTime() - cast.dive >= 16 * FRAMES then
                if not edgeOpen(inst, cast, x, z, p.x, p.z) then
                    recover(inst, cast, "landing-invalid")
                    return
                end
                remove(cast.shadow)
                cast.shadow = nil
                cast.impact = spawn("impact", p.x, 0, p.z)
                inst.SoundEmitter:PlaySound(SOUND .. "land")
                cast.committed = true
                report(inst, cast, "m5-impact", { x = p.x, z = p.z, bodyx = x, bodyz = z, yaw = cast.pyaw })
                hit(inst, cast, "m5", p.x, p.z, POUNCE_R, 55, {})
                if inst._asc_df_cast == cast and inst.sg.statemem.cast == cast then
                    recover(inst, cast, "complete")
                end
            end
        else
            move(inst, cast.pyaw, math.clamp((cast.pdist - along) / FRAMES, 0, cast.pdist / (16 * FRAMES)))
        end
    end,
    onexit = leave,
})

local recovery = State({
    name = RECOVER,
    tags = TAGS,
    onenter = function(inst, cast)
        inst.sg.statemem.cast = cast
        cast.phase = "recovery"
        if cast.committed then
            inst.AnimState:PushAnimation("land_idle", true)
        else
            inst.AnimState:PlayAnimation("walk_angry_pst")
        end
        inst.sg:SetTimeout(cast.committed and (56 * FRAMES) or (18 * FRAMES))
        report(inst, cast, "recovery", {
            reason = cast.reason,
            attackable = inst.components.combat:CanBeAttacked() and not inst.components.health:IsInvincible(),
        })
    end,
    onupdate = function(inst)
        local cast = inst.sg.statemem.cast
        if not ready(inst, cast) then
            inst.sg:GoToState("idle")
        end
    end,
    timeline = {
        TimeEvent(33 * FRAMES, function(inst)
            local cast = inst.sg.statemem.cast
            if ready(inst, cast) and cast.committed then
                inst.AnimState:PlayAnimation("takeoff")
                report(inst, cast, "takeoff")
            end
        end),
    },
    ontimeout = function(inst)
        inst.sg:GoToState("idle")
    end,
    onexit = leave,
})

function M.TryStart(inst, target)
    local now = GetTime()
    if
        inst.prefab ~= "dragonfly"
        or inst.sg:HasAnyStateTag("busy", "grounded", "flight")
        or inst.sg.mem.flyoverphysics
        or now < (inst._asc_df_next or 0)
        or inst.components.health:IsDead()
        or needsNative(inst)
        or not targetValid(inst, target)
    then
        return false
    end
    local x, y, z = inst.Transform:GetWorldPosition()
    local tx, _, tz = target.Transform:GetWorldPosition()
    local d = distsq(x, z, tx, tz)
    if math.abs(y) > 0.2 or d < 3.3 ^ 2 or d > 4.8 ^ 2 then
        return false
    end
    local angle = inst:GetAngleToPoint(tx, 0, tz)
    local yaw = angle + 55
    local a = yaw * DEGREES
    local ux, uz = math.cos(a), -math.sin(a)
    M.Clear(inst)
    local cast = {
        round = (inst._asc_df_round or 0) + 1,
        target = target,
        phase = "start",
        x = x,
        z = z,
        ux = ux,
        uz = uz,
        nx = -uz,
        nz = ux,
        yaw = yaw,
        progress = 0,
        heat = {},
        hit4 = {},
    }
    inst._asc_df_round, inst._asc_df_next, inst._asc_df_cast = cast.round, now + 12, cast
    inst.sg:GoToState(M4, cast)
    return true
end

M.states = { sweep, pounce, recovery }
M.Ground = ground
M.Corridor = corridor
return M
