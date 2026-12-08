local slice = require("ascension.bosses.dragonfly.flight")
local sources = require("ascension.bosses.dragonfly.ember_sources")

local M = {}
local STAGE = "NORMAL"
local M1, M2, M3, M6, RECOVER = "asc_df_m1", "asc_df_m2", "asc_df_m3", "asc_df_m6", "asc_df_normal_recover"
local SPACING = "asc_df_spacing"
local TAGS = { "busy", "attack", "longattack" }
local SOUND = "dontstarve_DLC001/creatures/dragonfly/"
local SEED_R, SEED_DAMAGE = 1.25, 32
local THROW, AIRTIME = 27 * FRAMES, 15 * FRAMES
local BACK_SPEED, FLOW_WINDUP = 2.65, 18 * FRAMES
local CUT_DISTANCES = { 1.6, 2.95, 4.3, 5.65 }
local CUT_ANGLES, CUT_LIFE = { -12, 23 }, { 0.7, 1 }
local TONGUE_TIME, TONGUE_STEP, TONGUE_REACH = 3, 0.25, 3
local hit

local function valid(entity)
    return entity ~= nil and entity:IsValid()
end

local function report(inst, cast, event, row)
    row = row or {}
    row.event, row.round, row.chain = event, cast.round, cast.chain
    row.form = cast.enraged and "fire" or "normal"
    inst:PushEvent("asc_df_slice_event", row)
end

local function spawn(name, x, y, z)
    local entity = SpawnPrefab("asc_df_" .. name)
    entity.Transform:SetPosition(x, y, z)
    return entity
end

local function remove(entity)
    if valid(entity) then
        entity:Remove()
    end
end

local function clearTongue(source)
    for _, flame in ipairs(source.tongue or {}) do
        remove(flame)
    end
    source.tongue = nil
end

local function targetValid(inst, target)
    return valid(target)
        and target:HasTag("player")
        and not target:HasTag("playerghost")
        and not target.components.health:IsDead()
        and inst.components.combat.target == target
        and inst:IsNear(target, 24)
end

local function nativePending(inst)
    return inst.reset
        or inst.sg.mem.flyover
        or inst.sg.mem.flyoverphysics
        or inst.sg.mem.wantstospawn
        or inst.components.rampingspawner:GetCurrentWave() > 0
end

local function active(inst, cast)
    return cast ~= nil
        and inst._asc_df_normal == cast
        and not inst.components.health:IsDead()
        and not nativePending(inst)
        and targetValid(inst, cast.target)
        and (inst.enraged == true) == cast.enraged
end

local function clearResources(cast)
    remove(cast.impact)
    for _, cut in ipairs(cast.cuts or {}) do
        for _, patch in ipairs(cut.patches) do
            remove(patch.flame)
        end
    end
    for _, flight in ipairs(cast.flights or {}) do
        remove(flight.shadow)
        remove(flight.entity)
    end
    for _, source in pairs(cast.sources or {}) do
        remove(source.flame)
        clearTongue(source)
        remove(source.entity)
    end
end

local function beginWave(inst, cast, source, now, direction)
    source.wave = now
    source.direction = direction
    source.step = 0
    source.hits = {}
    source.yaw = source.yaw or inst.Transform:GetRotation()
    local x, _, z = source.entity.Transform:GetWorldPosition()
    source.wx, source.wz = x, z
end

-- Three connected flames per live source, sharing that wave's player hit ledger.
local function wave(inst, cast, source, now)
    local elapsed = now - source.wave
    if elapsed >= TONGUE_TIME then
        clearTongue(source)
        if source.step == 12 then
            return true
        end
        return false
    end
    local step = math.floor(elapsed / TONGUE_STEP) + 1
    if step ~= source.step then
        clearTongue(source)
        local yaw = sources.TongueAngle(source.yaw, step, source.direction)
        source.tux, source.tuz = math.cos(yaw * DEGREES), -math.sin(yaw * DEGREES)
        source.step = step
        source.tongue = {}
        for i = 1, 3 do
            source.tongue[i] = spawn("tongue", source.wx, 0, source.wz)
        end
        report(inst, cast, "fire-tongue", {
            slot = source.slot,
            guid = source.entity.GUID,
            step = step,
            direction = source.direction,
            yaw = yaw,
            x = source.wx,
            z = source.wz,
        })
    end
    if source.tongue then
        local radius = 0.48 + (TONGUE_REACH - 0.48) * (elapsed / TONGUE_STEP - step + 1)
        for i, flame in ipairs(source.tongue) do
            local reach = radius * i / 3
            local x, z = source.wx + source.tux * reach, source.wz + source.tuz * reach
            if not slice.Ground(x, z) then
                clearTongue(source)
                return
            end
            flame.Transform:SetPosition(x, 0, z)
            hit(inst, cast, "seed", x, z, 0.66, SEED_DAMAGE, source.hits, nil, source.entity.GUID, source.direction)
            if not active(inst, cast) or not sources.Live(inst, cast, source, now) then
                return
            end
        end
    end
end

local function stopBacking(inst, cast)
    if cast and cast.backing then
        inst.Physics:ClearMotorVelOverride()
        inst.Physics:Stop()
        cast.backing = nil
    end
end

function M.Clear(inst)
    local cast = inst._asc_df_normal
    if cast then
        inst._asc_df_normal = nil
        stopBacking(inst, cast)
        clearResources(cast)
    end
end

local function leave(inst, nextstate)
    local cast = inst.sg.statemem.cast
    if not cast or inst._asc_df_normal ~= cast then
        return
    end
    if cast.next ~= nextstate then
        M.Clear(inst)
        inst._asc_df_group_next = math.max(inst._asc_df_group_next or 0, GetTime() + 4.25)
        report(inst, cast, "native", { state = nextstate, reason = cast.reason or "native-takeover" })
    end
    cast.next = nil
end

local function enter(inst, cast, state)
    cast.next = state
    inst.sg:GoToState(state, cast)
end

local function recover(inst, cast, reason)
    if not active(inst, cast) then
        inst.sg:GoToState("idle")
        return
    end
    cast.reason = reason
    enter(inst, cast, RECOVER)
end

hit = function(inst, cast, skill, x, z, radius, damage, hits, wing, guid, direction)
    for _, player in ipairs(AllPlayers) do
        if not hits[player] and valid(player) and player.components.combat:CanBeAttacked(inst) then
            local px, _, pz = player.Transform:GetWorldPosition()
            if distsq(x, z, px, pz) <= radius * radius then
                hits[player] = true
                player.components.combat:GetAttacked(inst, damage)
                report(inst, cast, skill .. "-hit", {
                    player = player.GUID,
                    raw = damage,
                    x = px,
                    z = pz,
                    wing = wing,
                    guid = guid,
                    direction = direction,
                })
                if not active(inst, cast) then
                    return
                end
            end
        end
    end
end

-- Every four frames, at most two real planted sources and two four-patch cuts.
local function heat(inst, cast, now)
    if now < (cast.next_heat or 0) then
        return
    end
    cast.next_heat = now + 4 * FRAMES
    for wing, cut in ipairs(cast.cuts or {}) do
        if not cut.finished then
            for _, patch in ipairs(cut.patches) do
                if now >= cut.expires then
                    remove(patch.flame)
                elseif valid(patch.flame) then
                    hit(inst, cast, "m1", patch.x, patch.z, 1.25, 36, cut.hits, wing)
                    if not active(inst, cast) then
                        return
                    end
                end
            end
            cut.finished = now >= cut.expires
        end
    end
    for _, source in pairs(cast.sources or {}) do
        if sources.Mature(inst, cast, source, now) then
            local x, _, z = source.entity.Transform:GetWorldPosition()
            if not source.flame then
                source.flame = spawn("ember", x, 0, z)
                beginWave(inst, cast, source, now, 1)
                report(inst, cast, "seed-mature", { slot = source.slot, guid = source.entity.GUID, x = x, z = z })
            end
            hit(inst, cast, "seed", x, z, SEED_R, SEED_DAMAGE, source.hits, nil, source.entity.GUID, source.direction)
            if not active(inst, cast) then
                return
            end
        elseif now >= source.expires then
            remove(source.flame)
            clearTongue(source)
            remove(source.entity)
        end
    end
end

local function planter(inst, cast, flight, slot, now)
    local source = sources.Plant(inst, cast, slot, flight.entity, now)
    if not source then
        return false
    end
    flight.entity = nil
    remove(flight.shadow)
    flight.shadow = nil
    local seed = source.entity
    seed:RemoveTag("NOCLICK")
    seed.components.workable:SetWorkable(true)
    seed.OnBroken = function(entity, worker)
        if sources.Invalidate(inst, cast, source) then
            remove(source.flame)
            clearTongue(source)
            report(inst, cast, "seed-broken", { slot = slot, guid = entity.GUID, worker = worker and worker.GUID })
        end
    end
    report(inst, cast, "seed-plant", { slot = slot, guid = seed.GUID, x = flight.x, z = flight.z })
    return true
end

local function plan(inst, target, chain)
    local x, _, z = inst.Transform:GetWorldPosition()
    local tx, _, tz = target.Transform:GetWorldPosition()
    local distance = math.sqrt(distsq(x, z, tx, tz))
    if distance < 2.2 or distance > 5.2 then
        return
    end
    local ux, uz = (tx - x) / distance, (tz - z) / distance
    local nx, nz = uz, -ux
    if chain == "C3" then
        local ax, az = tx + ux * 0.85 + nx * 1.6, tz + uz * 0.85 + nz * 1.6
        local bx, bz = tx + ux * 0.85 - nx * 1.6, tz + uz * 0.85 - nz * 1.6
        if
            slice.Corridor(inst, ax, az, bx, bz, SEED_R)
            and slice.Corridor(inst, tx, tz, tx - ux * 5, tz - uz * 5, 0.65)
        then
            return { { x = ax, z = az }, { x = bx, z = bz } }, bx, bz
        end
        return
    end
    local sx, sz = tx + ux * 0.85 + nx * 0.9, tz + uz * 0.85 + nz * 0.9
    local ex, ez = sx + nx * 3.5, sz + nz * 3.5
    if
        slice.Ground(sx, sz)
        and slice.Corridor(inst, sx, sz, ex, ez, SEED_R)
        and slice.Corridor(inst, tx, tz, tx - nx * 4, tz - nz * 4, 0.65)
    then
        return { { x = sx, z = sz } }, ex, ez
    end
end

local function wingStart(inst, cast, index, now)
    cast.wing, cast.wing_start, cast.swipe_sound = index, now, nil
    inst.Transform:SetRotation(cast.attack_yaw + CUT_ANGLES[index])
    inst.AnimState:PlayAnimation("atk")
end

local doublecut = State({
    name = M1,
    tags = TAGS,
    onenter = function(inst, cast)
        inst.sg.statemem.cast = cast
        inst.components.locomotor:Stop()
        inst.Physics:Stop()
        cast.cuts = {}
        cast.attack_yaw = inst:GetAngleToPoint(cast.target.Transform:GetWorldPosition())
        wingStart(inst, cast, 1, GetTime())
        report(inst, cast, "m1-start", { yaw = cast.attack_yaw })
    end,
    onupdate = function(inst)
        local cast = inst.sg.statemem.cast
        if not active(inst, cast) then
            return recover(inst, cast, "native")
        end
        local now, wing = GetTime(), cast.wing
        local elapsed = now - cast.wing_start
        if elapsed >= 7 * FRAMES and not cast.swipe_sound then
            cast.swipe_sound = true
            inst.SoundEmitter:PlaySound(SOUND .. "swipe")
        end
        if elapsed >= 15 * FRAMES and not cast.cuts[wing] then
            local yaw = cast.attack_yaw + CUT_ANGLES[wing]
            local ux, uz = math.cos(yaw * DEGREES), -math.sin(yaw * DEGREES)
            local x, _, z = inst.Transform:GetWorldPosition()
            local patches = {}
            for _, distance in ipairs(CUT_DISTANCES) do
                local px, pz = x + ux * distance, z + uz * distance
                if not slice.Ground(px, pz) then
                    break
                end
                patches[#patches + 1] = { x = px, z = pz, flame = spawn("cut_ember", px, 0, pz) }
            end
            if #patches == 0 then
                return recover(inst, cast, "cut-ground-invalid")
            end
            inst.SoundEmitter:PlaySound(SOUND .. "punchimpact")
            cast.cuts[wing] = { patches = patches, expires = now + CUT_LIFE[wing], hits = {} }
            report(inst, cast, "m1-cut", { wing = wing, yaw = yaw, x = x, z = z, patches = #patches })
        end
        heat(inst, cast, now)
        if not active(inst, cast) or elapsed < 27 * FRAMES then
            return
        end
        if wing == 1 then
            wingStart(inst, cast, 2, now)
        else
            cast.points, cast.ex, cast.ez = plan(inst, cast.target, cast.chain)
            if cast.points then
                enter(inst, cast, M2)
            else
                recover(inst, cast, "cold-route-unavailable")
            end
        end
    end,
    onexit = leave,
})

local spit = State({
    name = M2,
    tags = TAGS,
    onenter = function(inst, cast)
        inst.sg.statemem.cast = cast
        inst.components.locomotor:Stop()
        local x, _, z = inst.Transform:GetWorldPosition()
        local point = cast.points[1]
        inst.Transform:SetRotation(inst:GetAngleToPoint(point.x, 0, point.z))
        inst.Transform:SetTwoFaced()
        inst.AnimState:PlayAnimation("vomit")
        inst.AnimState:SetFrame(28)
        inst.SoundEmitter:PlaySound(SOUND .. "vomitrumble", "asc_df_vomit")
        local dx, dz = point.x - x, point.z - z
        local len = math.sqrt(dx * dx + dz * dz)
        cast.mouthx, cast.mouthz = x + dx / len * 1.2, z + dz / len * 1.2
        cast.start = GetTime()
        cast.flights = {}
        for i, p in ipairs(cast.points) do
            cast.flights[i] = { x = p.x, z = p.z, shadow = spawn("pounce_shadow", p.x, 0, p.z) }
        end
        report(inst, cast, "m2-start", { count = #cast.points })
    end,
    -- Every SG update, move only the one or two actual airborne seeds.
    onupdate = function(inst)
        local cast = inst.sg.statemem.cast
        if not active(inst, cast) then
            return recover(inst, cast, "native")
        end
        local now = GetTime()
        local elapsed = now - cast.start
        if elapsed >= THROW and not cast.thrown then
            cast.thrown = true
            inst.SoundEmitter:KillSound("asc_df_vomit")
            inst.SoundEmitter:PlaySound(SOUND .. "vomit")
            for _, flight in ipairs(cast.flights) do
                flight.entity = spawn("seed", cast.mouthx, 2.2, cast.mouthz)
            end
        end
        for slot, flight in ipairs(cast.flights) do
            if valid(flight.entity) then
                local t = math.clamp((elapsed - THROW) / AIRTIME, 0, 1)
                local x = cast.mouthx + (flight.x - cast.mouthx) * t
                local z = cast.mouthz + (flight.z - cast.mouthz) * t
                flight.entity.Transform:SetPosition(x, (1 - t) * (2.2 + 3.2 * t), z)
                if t >= 1 then
                    if not slice.Ground(flight.x, flight.z) or not planter(inst, cast, flight, slot, now) then
                        return recover(inst, cast, "landing-invalid")
                    end
                    cast.planted = now
                end
            end
        end
        if cast.planted and not cast.spit_retreat then
            cast.spit_retreat = true
            local bx, _, bz = inst.Transform:GetWorldPosition()
            local yaw = inst.Transform:GetRotation() * DEGREES
            if slice.Corridor(inst, bx, bz, bx - 2.2 * math.cos(yaw), bz + 2.2 * math.sin(yaw), 1.4) then
                cast.backing = true
                inst.Physics:SetMotorVelOverride(-3, 0, 0)
            end
        elseif cast.planted and now - cast.planted >= 0.65 then
            stopBacking(inst, cast)
        end
        heat(inst, cast, now)
        if not active(inst, cast) then
            return
        end
        if cast.planted then
            local completed = 0
            for _, source in ipairs(cast.sources) do
                if not sources.Live(inst, cast, source, now) then
                    return recover(inst, cast, "source-unavailable")
                end
                if source.wave and wave(inst, cast, source, now) then
                    completed = completed + 1
                end
                if not active(inst, cast) then
                    return
                end
            end
            if completed ~= #cast.points then
                if now - cast.planted > 4.2 then
                    return recover(inst, cast, "wave-incomplete")
                end
                return
            end
            local transfer = cast.chain == "C3"
            local claimed = sources.Claim(inst, cast, transfer and "M6" or "M3", now)
            if claimed then
                cast.moving = claimed[1]
                cast.receiving = claimed[2]
                enter(inst, cast, transfer and M6 or M3)
            else
                recover(inst, cast, "source-unavailable")
            end
        elseif elapsed > 3.2 then
            recover(inst, cast, "seed-timeout")
        end
    end,
    onexit = function(inst, nextstate)
        stopBacking(inst, inst.sg.statemem.cast)
        inst.Transform:SetSixFaced()
        inst.SoundEmitter:KillSound("asc_df_vomit")
        leave(inst, nextstate)
    end,
})

local function flowState(name, skill)
    return State({
        name = name,
        tags = TAGS,
        onenter = function(inst, cast)
            inst.sg.statemem.cast = cast
            local source = cast.moving
            if not active(inst, cast) or not sources.Mature(inst, cast, source, GetTime()) then
                return recover(inst, cast, "source-unavailable")
            end
            local x, _, z = source.entity.Transform:GetWorldPosition()
            cast.fromx, cast.fromz = x, z
            if not slice.Corridor(inst, cast.fromx, cast.fromz, cast.ex, cast.ez, SEED_R) then
                return recover(inst, cast, "flow-obstructed")
            end
            cast.flow_start = GetTime()
            local bx, _, bz = inst.Transform:GetWorldPosition()
            local yaw = inst:GetAngleToPoint(cast.ex, 0, cast.ez)
            inst.Transform:SetRotation(yaw)
            local dist = BACK_SPEED * FLOW_WINDUP
            local xback, zback = bx - math.cos(yaw * DEGREES) * dist, bz + math.sin(yaw * DEGREES) * dist
            if slice.Corridor(inst, bx, bz, xback, zback, 1.4) then
                cast.backing = true
                inst.Physics:SetMotorVelOverride(-BACK_SPEED, 0, 0)
            end
            inst.AnimState:PlayAnimation("taunt_pre")
            inst.SoundEmitter:PlaySound(SOUND .. "angry")
            report(inst, cast, skill .. "-start", {
                guid = source.entity.GUID,
                x = cast.fromx,
                z = cast.fromz,
                ex = cast.ex,
                ez = cast.ez,
                other = cast.receiving and cast.receiving.entity.GUID,
            })
        end,
        onupdate = function(inst)
            local cast = inst.sg.statemem.cast
            if not active(inst, cast) then
                return recover(inst, cast, "native")
            end
            local now = GetTime()
            local source = cast.moving
            if not sources.Live(inst, cast, source, now) then
                return recover(inst, cast, "source-unavailable")
            end
            if cast.receiving and not sources.Live(inst, cast, cast.receiving, now) then
                return recover(inst, cast, "source-unavailable")
            end
            local t = math.clamp((now - cast.flow_start - FLOW_WINDUP) / 0.66, 0, 1)
            if t > 0 and not cast.flow_done then
                if not cast.flowing then
                    stopBacking(inst, cast)
                    cast.flowing = true
                    inst.AnimState:PlayAnimation("walk_angry", true)
                    inst.SoundEmitter:PlaySound(SOUND .. "swipe")
                end
                local x = cast.fromx + (cast.ex - cast.fromx) * t
                local z = cast.fromz + (cast.ez - cast.fromz) * t
                if not slice.Ground(x, z) then
                    return recover(inst, cast, "flow-obstructed")
                end
                source.entity.Transform:SetPosition(x, 0, z)
                if valid(source.flame) then
                    source.flame.Transform:SetPosition(x, 0, z)
                end
                if t == 1 then
                    cast.flow_done = now
                    if cast.receiving then
                        local receiver = cast.receiving
                        local other = receiver.entity.GUID
                        sources.Invalidate(inst, cast, receiver)
                        remove(receiver.flame)
                        remove(receiver.entity)
                        cast.receiving = nil
                        cast.impact = spawn("impact", x, 0, z)
                        inst.SoundEmitter:PlaySound(SOUND .. "buttstomp")
                        report(inst, cast, "m6-burst", { guid = source.entity.GUID, other = other, x = x, z = z })
                        hit(inst, cast, "m6", x, z, 2.55, 66, {})
                        if not active(inst, cast) then
                            return
                        end
                    else
                        report(inst, cast, "m3-end", { guid = source.entity.GUID, x = x, z = z })
                    end
                    beginWave(inst, cast, source, now, -1)
                end
            end
            heat(inst, cast, now)
            if active(inst, cast) and cast.flow_done then
                if wave(inst, cast, source, now) then
                    recover(inst, cast, "complete")
                elseif now - cast.flow_done > 3.2 then
                    recover(inst, cast, "wave-incomplete")
                end
            end
        end,
        onexit = function(inst, nextstate)
            stopBacking(inst, inst.sg.statemem.cast)
            leave(inst, nextstate)
        end,
    })
end

local recovery = State({
    name = RECOVER,
    tags = TAGS,
    onenter = function(inst, cast)
        inst.sg.statemem.cast = cast
        clearResources(cast)
        inst.Physics:Stop()
        inst.AnimState:PlayAnimation("walk_angry_pst")
        inst.AnimState:PushAnimation("idle", true)
        inst.sg:SetTimeout(34 * FRAMES)
        report(inst, cast, "recovery", {
            reason = cast.reason,
            attackable = inst.components.combat:CanBeAttacked() and not inst.components.health:IsInvincible(),
        })
    end,
    onupdate = function(inst)
        if not active(inst, inst.sg.statemem.cast) then
            inst.sg:GoToState("idle")
        end
    end,
    ontimeout = function(inst)
        inst.sg:GoToState("idle")
    end,
    onexit = leave,
})

local spacing = State({
    name = SPACING,
    tags = TAGS,
    onenter = function(inst, target)
        inst.sg.statemem.target = target
        inst.sg.statemem.enraged = inst.enraged
        inst.components.locomotor:Stop()
        inst.Transform:SetRotation(inst:GetAngleToPoint(target.Transform:GetWorldPosition()))
        inst.AnimState:PlayAnimation("walk_angry_pst")
        inst.Physics:SetMotorVelOverride(-5.2, 0, 0)
        inst.sg:SetTimeout(0.8)
    end,
    onupdate = function(inst)
        local mem = inst.sg.statemem
        if
            nativePending(inst)
            or inst.enraged ~= mem.enraged
            or not targetValid(inst, mem.target)
            or not inst:IsNear(mem.target, 3.86)
        then
            inst.sg:GoToState("idle")
        end
    end,
    ontimeout = function(inst)
        inst.sg:GoToState("idle")
    end,
    onexit = function(inst)
        inst.Physics:ClearMotorVelOverride()
        inst.Physics:Stop()
    end,
})

function M.TryStart(inst, target)
    if
        inst.prefab ~= "dragonfly"
        or inst._asc_df_normal
        or inst.sg:HasAnyStateTag("busy", "grounded", "flight")
        or GetTime() < (inst._asc_df_group_next or 0)
        or inst.components.health:IsDead()
        or nativePending(inst)
        or not targetValid(inst, target)
        or (inst.enraged and inst.can_ground_pound)
    then
        return false
    end
    local chain = STAGE == "NORMAL" and (inst._asc_df_next_chain or "C1") or STAGE
    local prior = inst._asc_df_cast
    if prior and (prior.phase ~= "native" or prior.fan_task or prior.heat_task or valid(prior.impact)) then
        return false
    end
    if STAGE == "NORMAL" and inst:IsNear(target, 3.3) and GetTime() >= (inst._asc_df_spacing_retry or 0) then
        local x, _, z = inst.Transform:GetWorldPosition()
        local tx, _, tz = target.Transform:GetWorldPosition()
        local d = math.sqrt(distsq(x, z, tx, tz))
        if d > 0.1 and slice.Corridor(inst, x, z, tx + (x - tx) * 4.12 / d, tz + (z - tz) * 4.12 / d, 1.4) then
            inst._asc_df_spacing_retry = GetTime() + 2
            inst.sg:GoToState(SPACING, target)
            return true
        end
    end
    if chain == "C2" then
        if inst.enraged then
            chain = "C3"
        elseif slice.TryStart(inst, target) then
            inst._asc_df_next_chain, inst._asc_df_group_next = "C3", GetTime() + 8.5
            return true
        else
            return false
        end
    end
    local points, ex, ez = plan(inst, target, chain)
    if not points then
        return false
    end
    local round = (inst._asc_df_round or 0) + 1
    local cast = {
        round = round,
        chain = chain,
        target = target,
        enraged = inst.enraged == true,
        points = points,
        ex = ex,
        ez = ez,
    }
    inst._asc_df_round, inst._asc_df_normal, inst._asc_df_group_next = round, cast, GetTime() + 8.5
    inst._asc_df_next_chain = chain == "C1" and "C2" or "C1"
    inst.components.combat:StartAttack()
    inst.sg:GoToState(chain == "C1" and M1 or M2, cast)
    return true
end

M.states = { doublecut, spit, flowState(M3, "m3"), flowState(M6, "m6"), recovery, spacing }
return M
