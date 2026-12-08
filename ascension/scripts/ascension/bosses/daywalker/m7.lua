local M = {}
local protection = require("ascension.engine.health_protection")
local PLOW, TURN, FALL, REST = "asc_dw_m7_plow", "asc_dw_m7_turn", "asc_dw_m7_fall", "asc_dw_m7_rest"
local CD = "asc_dw_m7_cooldown"
local CAPS = { ignorecreep = true, ignorewalls = false }
local VICTIMS = { "_combat", "_health" }
local EXCLUDE = { "INLIMBO", "FX", "playerghost", "flight", "invisible", "notarget", "noattack" }
local RADIUS, SAFE_COS = 32, math.cos(math.pi / 6)
local EXIT_HALF_WIDTH = 1.9
local MAX_FX = 256

local function alive(ent)
    return ent
        and ent:IsValid()
        and not ent:IsInLimbo()
        and ent.components.health
        and not ent.components.health:IsDead()
end

local function emit(inst, cast, stage, data)
    data = data or {}
    data.cast, data.stage, data.target = cast.id, stage, cast.target.GUID
    data.x, data.y, data.z = inst.Transform:GetWorldPosition()
    data.rotation, data.fatigue = inst.Transform:GetRotation(), inst.fatigue
    inst:PushEvent("asc_daywalker_m7_event", data)
end

local function ground(x, z)
    local map, point = TheWorld.Map, Vector3(x, 0, z)
    return map:IsAboveGroundAtPoint(x, 0, z)
        and map:IsPassableAtPoint(x, 0, z)
        and not map:IsPointNearHole(point)
        and not map:IsGroundTargetBlocked(point, 0.12)
end

local function clearPath(x, z, tx, tz)
    return ground((x + tx) * 0.5, (z + tz) * 0.5)
        and ground(tx, tz)
        and TheWorld.Pathfinder:IsClear(x, 0, z, tx, 0, tz, CAPS)
end

local function stop(inst)
    inst.components.locomotor:StopMoving()
    inst.Physics:ClearMotorVelOverride()
    inst.Physics:Stop()
end

local function restoreCollision(inst, cast)
    if cast.collision_changed then
        if cast.characters then
            inst.Physics:CollidesWith(COLLISION.CHARACTERS)
        else
            inst.Physics:ClearCollidesWith(COLLISION.CHARACTERS)
        end
        cast.collision_changed = nil
    end
end

local function clearFX(cast)
    for _, fx in ipairs(cast.effects) do
        if fx:IsValid() then
            fx:Remove()
        end
    end
    cast.effects = {}
end

local function fx(cast, name, x, z, yaw, scale)
    if #cast.effects >= MAX_FX then
        local live = {}
        for _, ent in ipairs(cast.effects) do
            if ent:IsValid() then
                live[#live + 1] = ent
            end
        end
        cast.effects = live
    end
    if #cast.effects >= MAX_FX then
        return
    end
    local ent = SpawnPrefab("asc_dw_m7_" .. name)
    if ent then
        ent.Transform:SetPosition(x, 0, z)
        ent.Transform:SetRotation(yaw or 0)
        ent.Transform:SetScale(scale or 1, scale or 1, scale or 1)
        cast.effects[#cast.effects + 1] = ent
    end
    return ent
end

local function release(inst, cast, reason)
    if inst._asc_dw_m7_active ~= cast then
        return
    end
    cast.wave = nil
    clearFX(cast)
    stop(inst)
    restoreCollision(inst, cast)
    inst.components.locomotor:EnableGroundSpeedMultiplier(cast.ground_speed)
    cast.release_protection()
    inst._asc_dw_m7_active = nil
    emit(inst, cast, "release", {
        reason = reason,
        resources = 0,
        native_tired = cast.yield_tired == true,
        collision_mask = inst.Physics:GetCollisionMask(),
        recovery = cast.recovery and GetTime() - cast.recovery or 0,
    })
end

local function active(inst, state)
    local cast = inst._asc_dw_m7_active
    if not cast or inst.sg.statemem.cast ~= cast or inst.sg.currentstate.name ~= state then
        return
    end
    if not alive(inst) or inst.defeated or inst.chained or not inst.hostile then
        release(inst, cast, "native-authority")
        if alive(inst) and inst.sg.currentstate.name == state then
            inst.sg:GoToState(inst.defeated and "tired_pre" or "idle")
        end
        return
    end
    if not cast.fatigue_pending and inst:IsFatigued() then
        cast.fatigue_pending = true
        emit(inst, cast, "fatigue_pending")
    end
    return cast
end

local function nextState(inst, cast, state)
    if inst._asc_dw_m7_active ~= cast then
        return
    end
    cast.next_state = state
    inst.sg:GoToState(state, cast)
end

local function enter(inst, cast, state)
    if not cast or inst._asc_dw_m7_active ~= cast or cast.next_state ~= state then
        inst.sg:SetTimeout(FRAMES)
        return
    end
    cast.next_state = nil
    inst.sg.statemem.cast = cast
    return active(inst, state)
end

local function exit(inst)
    local cast = inst.sg.statemem.cast
    if cast and not cast.next_state then
        release(inst, cast, "interrupted")
    end
end

local function aim(inst, cast)
    local x, _, z = inst.Transform:GetWorldPosition()
    if not alive(cast.target) then
        return
    end
    local tx, _, tz = cast.target.Transform:GetWorldPosition()
    local dx, dz = tx - x, tz - z
    local length = math.sqrt(dx * dx + dz * dz)
    if length < 0.1 then
        return
    end
    cast.ux, cast.uz = dx / length, dz / length
    inst:ForceFacePoint(tx, 0, tz)
    cast.yaw = inst.Transform:GetRotation()
    return x, z, tx, tz, length
end

local function recover(inst, cast, reason)
    cast.reason, cast.wave = reason, nil
    nextState(inst, cast, REST)
end

local function hit(inst, cast, phase, ordinal, seen, damage, x, z, tx, tz, radius, shape)
    local vx, vz = tx - x, tz - z
    local span = vx * vx + vz * vz
    local candidates =
        TheSim:FindEntities((x + tx) * 0.5, 0, (z + tz) * 0.5, radius + math.sqrt(span) * 0.5 + 1.3, VICTIMS, EXCLUDE)
    local combat = inst.components.combat
    for _, target in ipairs(candidates) do
        if inst._asc_dw_m7_active ~= cast then
            break
        end
        if
            target ~= inst
            and not seen[target.GUID]
            and alive(target)
            and combat:CanTarget(target)
            and target.components.combat
            and target.components.combat:CanBeAttacked(inst)
        then
            local px, py, pz = target.Transform:GetWorldPosition()
            local f = span > 0 and math.clamp(((px - x) * vx + (pz - z) * vz) / span, 0, 1) or 0
            local cx, cz = x + f * vx, z + f * vz
            local reach = radius + target:GetPhysicsRadius(0)
            if
                math.abs(py) < 1
                and (not shape or shape(px, pz))
                and (px - cx) ^ 2 + (pz - cz) ^ 2 <= reach ^ 2
                and TheWorld.Pathfinder:IsClear(cx, 0, cz, px, 0, pz, CAPS)
            then
                seen[target.GUID] = true
                local health = target.components.health
                local before = health.currenthealth
                combat:DoAttack(target, nil, nil, nil, damage / combat.defaultdamage, radius + 0.06, Vector3(cx, 0, cz))
                if inst._asc_dw_m7_active ~= cast then
                    return
                end
                emit(inst, cast, "hit", {
                    phase = phase,
                    ordinal = ordinal,
                    victim = target.GUID,
                    before = before,
                    after = health.currenthealth,
                    resolved = before - health.currenthealth,
                    fist_x = cx,
                    fist_z = cz,
                })
            end
        end
    end
end

local function beginWave(inst, cast, phase)
    local x, _, z = inst.Transform:GetWorldPosition()
    cast.wave = {
        phase = phase,
        x = x + 1.7 * cast.ux,
        z = z + 1.7 * cast.uz,
        ux = cast.ux,
        uz = cast.uz,
        start = GetTime(),
        last = 0,
        next_tick = 0,
        duration = phase == 1 and 0.7 or 0.8,
        width = phase == 1 and 2.3 or 2.7,
        damage = phase == 1 and 600 or 700,
        seen = {},
    }
    local wave = cast.wave
    fx(cast, phase == 1 and "shear" or "elbow_shear", wave.x, wave.z, cast.yaw, 2.4)
    fx(cast, "buckling", wave.x, wave.z, cast.yaw, 0.63)
    fx(cast, "scar", wave.x, wave.z, cast.yaw, 0.74)
    fx(cast, phase == 1 and "blood" or "blood_drop", wave.x, wave.z, cast.yaw, 1.4)
    inst.SoundEmitter:PlaySound("daywalker/action/attack_slam_down")
    inst.SoundEmitter:PlaySound("ancientguardian_rework/minotaur2/blood_splurt_large", nil, 0.73)
    emit(inst, cast, phase == 1 and "phase1_impact" or "phase2_impact")
end

-- At most 10 local sweeps per second for .8 s; one hit per victim in the entire phase.
local function updateWave(inst, cast, finish)
    local wave = cast.wave
    if not wave then
        return
    end
    local elapsed = GetTime() - wave.start
    if not finish and elapsed < wave.next_tick then
        return
    end
    wave.next_tick = elapsed + 0.1
    local front = finish and 20 or math.min(20, 20 * elapsed / wave.duration)
    local x, z = wave.x + wave.last * wave.ux, wave.z + wave.last * wave.uz
    local tx, tz = wave.x + front * wave.ux, wave.z + front * wave.uz
    if not clearPath(x, z, tx, tz) then
        cast.wave = nil
        return
    end
    hit(inst, cast, wave.phase, 1, wave.seen, wave.damage, x, z, tx, tz, wave.width)
    if not active(inst, inst.sg.currentstate.name) then
        return
    end
    for _, side in ipairs({ -1, 0, 1 }) do
        local px, pz = tx + side * wave.width * 0.72 * wave.uz, tz - side * wave.width * 0.72 * wave.ux
        fx(cast, "dirt", px, pz, cast.yaw, 1.55)
        fx(cast, "blood", px, pz, cast.yaw, 1.45)
    end
    fx(cast, "dust", tx, tz, cast.yaw, 1.2)
    if math.floor(front / 5) > math.floor(wave.last / 5) then
        fx(cast, "chunks", tx, tz, cast.yaw, 1.13)
        fx(cast, "grit", tx, tz, cast.yaw, 1.18)
    end
    if wave.phase == 2 and not wave.crossed and front >= cast.cross_distance then
        wave.crossed = true
        local cx, cz = wave.x + cast.cross_distance * wave.ux, wave.z + cast.cross_distance * wave.uz
        hit(
            inst,
            cast,
            2,
            1,
            wave.seen,
            wave.damage,
            cx - 3.5 * wave.uz,
            cz + 3.5 * wave.ux,
            cx + 3.5 * wave.uz,
            cz - 3.5 * wave.ux,
            1.5
        )
        for side = -3, 3 do
            fx(cast, "dirt", cx + side * wave.uz, cz - side * wave.ux, cast.yaw, 1.7)
        end
        for _, side in ipairs({ -2.7, 2.7 }) do
            local px, pz = cx + side * wave.uz, cz - side * wave.ux
            fx(cast, "fissure", px, pz, cast.yaw - 90, 0.89)
            fx(cast, "fissure_glow", px, pz, cast.yaw - 90, 0.43)
        end
    end
    wave.last = front
    if front >= 20 then
        cast.wave = nil
    end
end

local function lockTurn(inst)
    local cast = active(inst, TURN)
    if not cast then
        return
    end
    local x, z, tx, tz, length = aim(inst, cast)
    if not x then
        recover(inst, cast, "target-lost")
        return
    end
    clearFX(cast)
    cast.cross_distance = math.clamp(length - 1.7, 2, 17)
    fx(cast, "elbow_dust", x + 1.7 * cast.ux, z + 1.7 * cast.uz, cast.yaw, 1.45)
    local cx, cz = x + (cast.cross_distance + 1.7) * cast.ux, z + (cast.cross_distance + 1.7) * cast.uz
    emit(inst, cast, "phase2_lock", { aim_x = tx, aim_z = tz, cross_x = cx, cross_z = cz })
end

local function safe(cast, px, pz)
    local dx, dz = px - cast.end_x, pz - cast.end_z
    local length = math.sqrt(dx * dx + dz * dz)
    return length > 0.65
        and dx * cast.safe_x + dz * cast.safe_z >= length * SAFE_COS
        and math.abs(dx * cast.safe_z - dz * cast.safe_x) <= EXIT_HALF_WIDTH
end

local function lockFinal(inst)
    local cast = active(inst, FALL)
    if not cast then
        return
    end
    local x, z, tx, tz, length = aim(inst, cast)
    if not x then
        recover(inst, cast, "target-lost")
        return
    end
    local travel = math.clamp(length - 1.2, 2.3, 6.8)
    cast.end_x, cast.end_z = x + travel * cast.ux, z + travel * cast.uz
    if not clearPath(x, z, cast.end_x, cast.end_z) then
        recover(inst, cast, "jump-blocked")
        return
    end
    clearFX(cast)
    cast.safe_x, cast.safe_z, cast.travel = -cast.ux, -cast.uz, travel
    fx(cast, "landing_shadow", cast.end_x, cast.end_z, cast.yaw, 1.45)
    emit(inst, cast, "final_lock", {
        end_x = cast.end_x,
        end_z = cast.end_z,
        safe_x = cast.safe_x,
        safe_z = cast.safe_z,
        radius = RADIUS,
        safe_degrees = 60,
        safe_half_width = EXIT_HALF_WIDTH,
        aim_x = tx,
        aim_z = tz,
    })
end

local function launch(inst)
    local cast = active(inst, FALL)
    if not cast or not cast.travel then
        return
    end
    local x, _, z = inst.Transform:GetWorldPosition()
    if not clearPath(x, z, cast.end_x, cast.end_z) then
        recover(inst, cast, "jump-blocked")
        return
    end
    cast.characters = checkbit(inst.Physics:GetCollisionMask(), COLLISION.CHARACTERS)
    inst.Physics:ClearCollidesWith(COLLISION.CHARACTERS)
    cast.collision_changed, cast.launched = true, true
    inst.components.locomotor:EnableGroundSpeedMultiplier(false)
    inst.Physics:SetMotorVelOverride(cast.travel / 0.6, 6.0, 0)
    fx(cast, "shadow_ripples", x, z, cast.yaw, 0.79)
    fx(cast, "dust", x, z, cast.yaw, 0.72)
    inst.SoundEmitter:PlaySound("daywalker/action/attack_slam_whoosh")
    emit(inst, cast, "jump_launch")
end

-- Seven accents per pulse inside the dangerous ground, away from the exit.
local function quakeAccents(cast, ordinal, x, z)
    local extent = ({ 9, 16, 22, 28 })[ordinal]
    for degree = -135, 135, 45 do
        local angle = math.rad(degree)
        local ux, uz =
            cast.ux * math.cos(angle) - cast.uz * math.sin(angle), cast.uz * math.cos(angle) + cast.ux * math.sin(angle)
        local px, pz, yaw = x + extent * ux, z + extent * uz, cast.yaw - degree
        if ground(px, pz) then
            fx(cast, "chunks", px, pz, yaw, ordinal == 4 and 1.60 or 1.14)
            fx(cast, "fissure", px, pz, yaw, 0.95)
            if ordinal == 1 or ordinal == 4 then
                fx(cast, "debris", px, pz, yaw, ordinal == 4 and 0.71 or 0.57)
                fx(cast, "fissure_glow", px, pz, yaw, 0.48)
            elseif ordinal == 2 then
                fx(cast, "grit", px, pz, yaw, 1.58)
            else
                fx(cast, "shadow_flare", px, pz, yaw, 0.56)
                fx(cast, "shadow_ripples", px, pz, yaw, 1.16)
            end
        end
    end
end

local function pulse(inst, ordinal)
    local cast = active(inst, FALL)
    if not cast or not cast.landed or cast.pulses[ordinal] then
        return
    end
    cast.pulses[ordinal] = true
    local x, z = cast.end_x, cast.end_z
    hit(inst, cast, 3, ordinal, {}, 2400, x, z, x, z, RADIUS, function(px, pz)
        return not safe(cast, px, pz)
    end)
    if not active(inst, FALL) then
        return
    end
    for _, degree in ipairs({ -170, -125, -85, -45, 0, 45, 85, 125, 170 }) do
        local angle = math.rad(degree)
        local ux, uz =
            cast.ux * math.cos(angle) - cast.uz * math.sin(angle), cast.uz * math.cos(angle) + cast.ux * math.sin(angle)
        for d = 5, 29, 11 do
            local mx, mz = x + d * ux, z + d * uz
            if not safe(cast, mx, mz) and ground(mx, mz) then
                fx(cast, "impact", mx, mz, cast.yaw, 1.65)
                fx(cast, "dirt", mx, mz, cast.yaw, 2.25)
            end
        end
    end
    quakeAccents(cast, ordinal, x, z)
    local fist_x, fist_z = cast.contact_x + 1.5 * cast.ux, cast.contact_z + 1.5 * cast.uz
    fx(cast, "blood", fist_x, fist_z, cast.yaw, 2.8)
    fx(cast, "dust", fist_x, fist_z, cast.yaw, 1.35)
    fx(cast, "buckling", fist_x, fist_z, cast.yaw, 0.84)
    if ordinal == 1 or ordinal == 4 then
        fx(cast, "scar", fist_x, fist_z, cast.yaw, 1.29)
        fx(cast, "blood_drop", fist_x, fist_z, cast.yaw, 1.66)
        fx(cast, "dust_high", fist_x, fist_z, cast.yaw, 0.65)
    end
    inst.SoundEmitter:PlaySound("daywalker/action/attack_slam_down", nil, ordinal == 1 and 1 or 0.78)
    inst.SoundEmitter:PlaySound("ancientguardian_rework/minotaur2/blood_splurt_large", nil, 0.9)
    ShakeAllCameras(CAMERASHAKE.FULL, 0.48, 0.042, 0.34, inst, 30)
    emit(inst, cast, "pulse", {
        ordinal = ordinal,
        radius = RADIUS,
        end_x = x,
        end_z = z,
        safe_x = cast.safe_x,
        safe_z = cast.safe_z,
        safe_half_width = EXIT_HALF_WIDTH,
    })
end

local function raiseRebound(inst)
    local cast = active(inst, FALL)
    if cast and cast.landed then
        inst.AnimState:PlayAnimation("asc_dw_m7_rebound")
        inst.SoundEmitter:PlaySound("daywalker/action/attack_slam_whoosh", nil, 0.63)
    end
end

local function land(inst)
    local cast = active(inst, FALL)
    if not cast then
        return
    end
    stop(inst)
    restoreCollision(inst, cast)
    inst.components.locomotor:EnableGroundSpeedMultiplier(cast.ground_speed)
    local x, y, z = inst.Transform:GetWorldPosition()
    if
        not cast.launched
        or math.abs(y) > 0.24
        or not ground(x, z)
        or (x - cast.end_x) ^ 2 + (z - cast.end_z) ^ 2 > 0.36 ^ 2
    then
        recover(inst, cast, "jump-undershoot")
        return
    end
    cast.landed = true
    cast.contact_x, cast.contact_z = x, z
    -- Keep the public footprint fixed after the physical landing has validated it.
    emit(inst, cast, "final_land", { end_x = cast.end_x, end_z = cast.end_z, contact_x = x, contact_z = z })
    pulse(inst, 1)
end

local function update(inst, state)
    local cast = active(inst, state)
    if cast then
        updateWave(inst, cast)
    end
end

local tags = { "busy", "jumping", "attack", "nointerrupt" }
M.states = {
    State({
        name = PLOW,
        tags = tags,
        onenter = function(inst, cast)
            inst.sg:SetTimeout(48 * FRAMES)
            if not enter(inst, cast, PLOW) then
                return
            end
            stop(inst)
            local x, z = aim(inst, cast)
            if not x then
                recover(inst, cast, "target-lost")
                return
            end
            inst.AnimState:PlayAnimation("asc_dw_m7_plow")
            inst.SoundEmitter:PlaySound("daywalker/voice/attack_big")
            fx(cast, "plow_dust", x + 1.7 * cast.ux, z + 1.7 * cast.uz, cast.yaw, 1.40)
            emit(inst, cast, "phase1_lock")
        end,
        onupdate = function(inst)
            update(inst, PLOW)
        end,
        timeline = {
            FrameEvent(27, function(inst)
                local cast = active(inst, PLOW)
                if cast then
                    beginWave(inst, cast, 1)
                end
            end),
        },
        ontimeout = function(inst)
            local cast = active(inst, PLOW)
            if cast then
                updateWave(inst, cast, true)
                nextState(inst, cast, TURN)
            elseif not inst.sg.statemem.cast then
                inst.sg:GoToState("idle")
            end
        end,
        onexit = exit,
    }),
    State({
        name = TURN,
        tags = tags,
        onenter = function(inst, cast)
            inst.sg:SetTimeout(48 * FRAMES)
            if not enter(inst, cast, TURN) then
                return
            end
            cast.wave = nil
            inst.AnimState:PlayAnimation("asc_dw_m7_turn")
            inst.SoundEmitter:PlaySound("daywalker/action/attack_slam_whoosh", nil, 0.66)
        end,
        onupdate = function(inst)
            update(inst, TURN)
        end,
        timeline = {
            FrameEvent(6, lockTurn),
            FrameEvent(24, function(inst)
                local cast = active(inst, TURN)
                if cast then
                    beginWave(inst, cast, 2)
                end
            end),
        },
        ontimeout = function(inst)
            local cast = active(inst, TURN)
            if cast then
                updateWave(inst, cast, true)
                nextState(inst, cast, FALL)
            elseif not inst.sg.statemem.cast then
                inst.sg:GoToState("idle")
            end
        end,
        onexit = exit,
    }),
    State({
        name = FALL,
        tags = tags,
        onenter = function(inst, cast)
            inst.sg:SetTimeout(202 * FRAMES)
            if not enter(inst, cast, FALL) then
                return
            end
            cast.wave, cast.pulses = nil, {}
            stop(inst)
            inst.AnimState:PlayAnimation("asc_dw_m7_collapse")
            inst.SoundEmitter:PlaySound("daywalker/voice/attack_big")
            lockFinal(inst)
        end,
        onupdate = function(inst)
            active(inst, FALL)
        end,
        timeline = {
            FrameEvent(36, launch),
            FrameEvent(45, function(inst)
                local cast = active(inst, FALL)
                if cast and cast.launched then
                    inst.Physics:SetMotorVelOverride(cast.travel / 0.6, -6.0, 0)
                end
            end),
            FrameEvent(54, land),
            FrameEvent(72, raiseRebound),
            FrameEvent(81, function(inst)
                pulse(inst, 2)
            end),
            FrameEvent(108, raiseRebound),
            FrameEvent(117, function(inst)
                pulse(inst, 3)
            end),
            FrameEvent(177, raiseRebound),
            FrameEvent(186, function(inst)
                pulse(inst, 4)
            end),
        },
        ontimeout = function(inst)
            local cast = active(inst, FALL)
            if cast then
                recover(inst, cast, cast.pulses[4] and "complete" or "incomplete")
            elseif not inst.sg.statemem.cast then
                inst.sg:GoToState("idle")
            end
        end,
        onexit = exit,
    }),
    State({
        name = REST,
        tags = { "busy", "jumping", "nointerrupt" },
        onenter = function(inst, cast)
            inst.sg:SetTimeout(120 * FRAMES)
            if not enter(inst, cast, REST) then
                return
            end
            stop(inst)
            restoreCollision(inst, cast)
            inst.components.locomotor:EnableGroundSpeedMultiplier(cast.ground_speed)
            clearFX(cast)
            cast.release_protection()
            inst.AnimState:PlayAnimation("asc_dw_m7_exhaust", true)
            inst.SoundEmitter:PlaySound("daywalker/voice/speak_short", nil, 0.66)
            cast.recovery = GetTime()
            emit(inst, cast, "recover", { reason = cast.reason, duration = 4 })
        end,
        onupdate = function(inst)
            active(inst, REST)
        end,
        ontimeout = function(inst)
            local cast = active(inst, REST)
            if cast then
                inst._asc_dw_native_due = true
                cast.yield_tired = cast.fatigue_pending or inst:IsFatigued()
                release(inst, cast, cast.reason)
                inst.sg:GoToState(cast.yield_tired and "tired_pre" or "idle")
            elseif not inst.sg.statemem.cast then
                inst.sg:GoToState("idle")
            end
        end,
        onexit = exit,
    }),
}

function M.TryStart(inst, target)
    if
        inst._asc_dw_m7_active
        or inst._asc_daywalker
        or inst._asc_dw_native_due
        or not inst._asc_dw_serial
        or inst.chained
        or not inst.hostile
        or inst.defeated
        or not alive(inst)
        or inst:IsFatigued()
        or inst.sg:HasStateTag("busy")
        or inst.components.health:GetPercent() > 0.5
        or not alive(target)
        or not target:HasTag("player")
        or inst.components.combat.target ~= target
        or not inst.components.combat:CanAttack(target)
        or inst.components.timer:TimerExists(CD)
    then
        return false
    end
    local x, y, z = inst.Transform:GetWorldPosition()
    local tx, _, tz = target.Transform:GetWorldPosition()
    local range = (tx - x) ^ 2 + (tz - z) ^ 2
    if math.abs(y) > 0.1 or range < 3.45 ^ 2 or range > 7 ^ 2 or not ground(x, z) then
        return false
    end
    inst._asc_dw_m7_serial = (inst._asc_dw_m7_serial or 0) + 1
    local cast = {
        id = inst._asc_dw_m7_serial,
        target = target,
        effects = {},
        ground_speed = inst.components.locomotor.enablegroundspeedmultiplier ~= false,
    }
    inst._asc_dw_m7_active = cast
    inst:SetStalking(nil)
    inst:SetHeadTracking(false)
    inst.components.locomotor:Stop()
    inst:StartAttackCooldown()
    inst.components.combat:StartAttack()
    inst.components.timer:StartTimer(CD, 90)
    cast.release_protection = protection.Begin(inst)
    emit(inst, cast, "start")
    nextState(inst, cast, PLOW)
    return true
end

function M.OnState(inst)
    local cast = inst._asc_dw_m7_active
    if cast then
        local state = inst.sg.currentstate.name
        if state ~= PLOW and state ~= TURN and state ~= FALL and state ~= REST then
            release(inst, cast, "native-state")
        end
    end
end

function M.Clear(inst)
    local cast = inst._asc_dw_m7_active
    if cast then
        release(inst, cast, "removed")
    end
end

function M.Sleep(inst)
    local cast = inst._asc_dw_m7_active
    if cast then
        release(inst, cast, "sleep")
        if alive(inst) and not inst.defeated then
            inst.sg:GoToState("idle")
        end
    end
end

return M
