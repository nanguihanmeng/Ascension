local M = {}
local POUNCE, PLANT = "asc_dw_pounce", "asc_dw_plant"
local DRAG, RECOVER = "asc_dw_drag", "asc_dw_recover"
local PALM, COVER, LEAP, STOMP = "asc_dw_palm", "asc_dw_cover", "asc_dw_leap", "asc_dw_stomp"
local CHAINS = { { "C1", POUNCE }, { "C2", PALM }, { "C3", COVER } }
local RECOVERY_FRAMES, LOCK_FRAME, LAUNCH_FRAME, LAND_FRAME = 34, 15, 21, 34
local FIST, DRAG_LENGTH, LAST_RADIUS = 1.75, 1.8, 1.26
local STRIKE_FRAMES, CONTACT_FRAME = 17, 12
local STRIKES = { "A", "B", "C", "A", "D", "B", "E" }
local MODULES = {
    A = { clip = "asc_dw_drag_a", lateral = -0.32, swipe = "swipe_a" },
    B = { clip = "asc_dw_drag_b", lateral = 0.37, swipe = "swipe_b" },
    C = { clip = "asc_dw_drag_c", lateral = 0.45, swipe = "swipe_b" },
    D = { clip = "asc_dw_drag_d", lateral = 0, swipe = "swipe_a" },
    E = { clip = "asc_dw_drag_e", lateral = 0, swipe = "swipe_b" },
}
local VICTIMS = { "_combat", "_health" }
local EXCLUDE = { "INLIMBO", "FX", "playerghost", "flight", "invisible", "notarget", "noattack" }
local PATH_CAPS = { ignorecreep = true, ignorewalls = false }

local function alive(ent)
    return ent
        and ent:IsValid()
        and not ent:IsInLimbo()
        and ent.components.health
        and not ent.components.health:IsDead()
end

local function emit(inst, cast, stage, data)
    data = data or {}
    data.cast, data.chain, data.stage = cast.id, cast.chain, stage
    data.target = data.target or cast.target.GUID
    data.x, data.y, data.z = inst.Transform:GetWorldPosition()
    data.rotation, data.fatigue = inst.Transform:GetRotation(), inst.fatigue
    inst:PushEvent("asc_daywalker_event", data)
end

local function effect(cast, name, x, z, yaw, scale)
    local fx = SpawnPrefab("asc_dw_" .. name)
    if fx then
        fx.Transform:SetPosition(x, 0, z)
        fx.Transform:SetRotation(yaw)
        fx.Transform:SetScale(scale, scale, scale)
        table.insert(cast.effects, fx)
    end
    return fx
end

local function ground(x, z)
    local map = TheWorld.Map
    local point = Vector3(x, 0, z)
    return map:IsAboveGroundAtPoint(x, 0, z)
        and map:IsPassableAtPoint(x, 0, z)
        and not map:IsPointNearHole(point)
        and not map:IsGroundTargetBlocked(point, 0.12)
end

local function clearPath(x, z, tx, tz)
    return ground((x + tx) * 0.5, (z + tz) * 0.5)
        and ground(tx, tz)
        and TheWorld.Pathfinder:IsClear(x, 0, z, tx, 0, tz, PATH_CAPS)
end

local function distanceSq(x, z, tx, tz)
    return (tx - x) ^ 2 + (tz - z) ^ 2
end

local function stop(inst)
    inst.components.locomotor:StopMoving()
    inst.Physics:ClearMotorVelOverride()
    inst.Physics:Stop()
end

local function collisionOff(inst, cast)
    if checkbit(inst.Physics:GetCollisionMask(), COLLISION.CHARACTERS) then
        inst.Physics:ClearCollidesWith(COLLISION.CHARACTERS)
        cast.character_collision = true
    end
end

local function restoreCollision(inst, cast)
    if cast.character_collision then
        inst.Physics:CollidesWith(COLLISION.CHARACTERS)
        cast.character_collision = nil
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

local function clearGuard(inst, cast)
    if cast.guard then
        inst.components.combat:RemoveConditionExternalDamageTakenMultiplier(cast.guard)
        cast.guard = nil
    end
    local leech = cast.leech
    cast.leech = nil
    if cast.leech_mark and cast.leech_mark:IsValid() then
        cast.leech_mark:Remove()
    end
    cast.leech_mark = nil
    if leech and leech:IsValid() then
        leech:Remove()
    end
end

local function release(inst, cast, reason)
    if cast ~= inst._asc_daywalker then
        return
    end
    inst._asc_daywalker = nil
    inst._asc_dw_native_due = true
    stop(inst)
    restoreCollision(inst, cast)
    inst.components.locomotor:EnableGroundSpeedMultiplier(cast.ground_speed)
    clearGuard(inst, cast)
    clearFX(cast)
    emit(inst, cast, "release", {
        reason = reason,
        resources = 0,
        recovery = cast.recovery and GetTime() - cast.recovery or 0,
        collision_mask = inst.Physics:GetCollisionMask(),
    })
end

function M.Clear(inst)
    if inst._asc_daywalker then
        release(inst, inst._asc_daywalker, "entity_exit")
    end
end

function M.Sleep(inst)
    if inst._asc_daywalker then
        release(inst, inst._asc_daywalker, "sleep")
        if alive(inst) and not inst.defeated then
            inst.sg:GoToState("idle")
        end
    end
end

function M.OnState(inst)
    local cast = inst._asc_daywalker
    if cast and inst.sg.statemem.cast ~= cast then
        release(inst, cast, "native_interrupt")
    elseif not cast and inst.sg:HasStateTag("attack") then
        inst._asc_dw_native_due = nil
    end
end

local function nextState(inst, cast, state)
    cast.next = state
    inst.sg:GoToState(state, cast)
end

local function enter(inst, cast, state)
    if not cast or cast ~= inst._asc_daywalker or cast.next ~= state then
        return false
    end
    inst.sg.statemem.cast = cast
    cast.next = nil
    return true
end

local function exit(inst, state)
    local cast = inst.sg.statemem.cast
    if cast and cast.next ~= state then
        release(inst, cast, "native_interrupt")
    end
end

local function recover(inst, cast, reason)
    if inst.sg.currentstate.name ~= RECOVER then
        cast.reason = reason
        nextState(inst, cast, RECOVER)
    end
end

local function active(inst, state, needs_target)
    local cast = inst.sg.statemem.cast
    if not cast or cast ~= inst._asc_daywalker or inst.sg.currentstate.name ~= state then
        return
    end
    if inst:IsFatigued() then
        emit(inst, cast, "fatigue", { reason = "native_threshold" })
        release(inst, cast, "fatigue")
        inst.sg:GoToState("tired_pre")
        return
    end
    if not (inst.hostile and not inst.chained and not inst.defeated and alive(inst)) then
        release(inst, cast, "native_unavailable")
        inst.sg:GoToState(inst.defeated and "defeat" or "idle")
        return
    end
    if
        needs_target
        and not (
            alive(cast.target)
            and inst.components.combat.target == cast.target
            and inst.components.combat:CanTarget(cast.target)
        )
    then
        recover(inst, cast, "target_lost")
        return
    end
    return cast
end

local function hitSweep(inst, cast, skill, seen, damage, x, z, tx, tz, radius, shape)
    local combat = inst.components.combat
    local vx, vz = tx - x, tz - z
    local span = vx * vx + vz * vz
    local candidates =
        TheSim:FindEntities((x + tx) * 0.5, 0, (z + tz) * 0.5, radius + math.sqrt(span) * 0.5 + 1.3, VICTIMS, EXCLUDE)
    local hit = false
    for _, target in ipairs(candidates) do
        if cast ~= inst._asc_daywalker or inst:IsFatigued() then
            break
        end
        if target ~= inst and not seen[target.GUID] and alive(target) and combat:CanTarget(target) then
            local px, py, pz = target.Transform:GetWorldPosition()
            local f = span > 0 and math.clamp(((px - x) * vx + (pz - z) * vz) / span, 0, 1) or 0
            local cx, cz = x + f * vx, z + f * vz
            local range = radius + target:GetPhysicsRadius(0)
            if
                math.abs(py) < 1
                and (not shape or shape(px, pz))
                and target.components.combat
                and target.components.combat:CanBeAttacked(inst)
                and distanceSq(cx, cz, px, pz) <= range ^ 2
                and TheWorld.Pathfinder:IsClear(cx, 0, cz, px, 0, pz, PATH_CAPS)
            then
                seen[target.GUID] = true
                hit = hit or not target:HasTag("smallcreature")
                local health = target.components.health
                local previous = health.currenthealth
                combat:DoAttack(target, nil, nil, nil, damage / combat.defaultdamage, radius + 0.06, Vector3(cx, 0, cz))
                if cast ~= inst._asc_daywalker then
                    break
                end
                if target:IsValid() and health.currenthealth < previous then
                    local drag = skill == "M2"
                    emit(inst, cast, "hit", {
                        skill = skill,
                        target = target.GUID,
                        hit_x = cx,
                        hit_z = cz,
                        strike = drag and cast.strike or nil,
                        module = drag and cast.module or nil,
                    })
                    if drag and alive(target) then
                        local strength = cast.strike == #STRIKES and 0.64 or 0.21
                        target:PushEvent("knockback", { knocker = inst, radius = 3, strengthmult = strength })
                        emit(inst, cast, "knockback", {
                            skill = skill,
                            target = target.GUID,
                            strike = cast.strike,
                            module = cast.module,
                            strength = strength,
                        })
                    end
                end
            end
        end
    end
    return hit
end

local function targetInLane(cast, x, z, length)
    local tx, _, tz = cast.target.Transform:GetWorldPosition()
    local dx, dz = tx - x, tz - z
    local front, side = dx * cast.ux + dz * cast.uz, dx * cast.uz - dz * cast.ux
    return front >= 0.52
        and front <= FIST + length + LAST_RADIUS + cast.target:GetPhysicsRadius(0)
        and math.abs(side) <= 1.16
end

local function lock(inst)
    local cast = active(inst, POUNCE, true)
    if not cast then
        return
    end
    local x, _, z = inst.Transform:GetWorldPosition()
    local tx, ty, tz = cast.target.Transform:GetWorldPosition()
    local length = math.sqrt(distanceSq(x, z, tx, tz))
    if length < 2.85 or length > 7 or ty > 0.9 then
        recover(inst, cast, "lock_range")
        return
    end
    cast.ux, cast.uz = (tx - x) / length, (tz - z) / length
    cast.length = length - 2.35
    cast.end_x, cast.end_z = x + cast.length * cast.ux, z + cast.length * cast.uz
    if not clearPath(x, z, cast.end_x, cast.end_z) then
        recover(inst, cast, "pounce_blocked")
        return
    end
    inst:ForceFacePoint(tx, ty, tz)
    cast.yaw = inst.Transform:GetRotation()
    cast.locked = true
    effect(cast, "shadow", tx, tz, cast.yaw, 1.23)
    emit(inst, cast, "pounce_lock", { end_x = cast.end_x, end_z = cast.end_z, aim_x = tx, aim_z = tz })
end

local function land(inst)
    local cast = active(inst, POUNCE, true)
    if not cast then
        return
    end
    stop(inst)
    restoreCollision(inst, cast)
    local x, y, z = inst.Transform:GetWorldPosition()
    if
        not cast.launched
        or math.abs(y) > 0.24
        or not ground(x, z)
        or distanceSq(x, z, cast.end_x, cast.end_z) > 0.36 ^ 2
    then
        recover(inst, cast, "pounce_undershoot")
        return
    end
    cast.land_x, cast.land_z = x, z
    local fx, fz = x + FIST * cast.ux, z + FIST * cast.uz
    effect(cast, "impact", fx, fz, cast.yaw, 0.69)
    effect(cast, "blood_impact", fx, fz, cast.yaw, 1.38)
    effect(cast, "dust", fx, fz, cast.yaw, 0.49)
    effect(cast, "dirt", fx + 0.47 * cast.uz, fz - 0.47 * cast.ux, cast.yaw + 24, 0.94)
    effect(cast, "dirt", fx - 0.47 * cast.uz, fz + 0.47 * cast.ux, cast.yaw - 24, 0.89)
    inst.SoundEmitter:PlaySound("daywalker/action/attack_slam_down")
    inst.SoundEmitter:PlaySound("ancientguardian_rework/minotaur2/blood_splurt_large", nil, 0.46)
    ShakeAllCameras(CAMERASHAKE.FULL, 0.36, 0.026, 0.18, inst, 19)
    emit(inst, cast, "pounce_land", { end_x = cast.end_x, end_z = cast.end_z, fist_x = fx, fist_z = fz })
    if not active(inst, POUNCE, true) then
        return
    end
    local hit = hitSweep(inst, cast, "M1", {}, TUNING.DAYWALKER_POUNCE_DAMAGE, fx, fz, fx, fz, 1.2)
    if cast ~= inst._asc_daywalker then
        return
    end
    local fatigue = TUNING.DAYWALKER_FATIGUE
    inst:DeltaFatigue(hit and fatigue.POUNCE_HIT or fatigue.POUNCE_MISS)
    cast.whiff = not hit
    inst._asc_dw_whiffs = math.clamp((inst._asc_dw_whiffs or 0) + (hit and -1 or 1), 0, 2)
    if active(inst, POUNCE, true) then
        nextState(inst, cast, PLANT)
    end
end

local function beginDrag(inst)
    local cast = active(inst, PLANT, true)
    if not cast then
        return
    end
    local x, _, z = inst.Transform:GetWorldPosition()
    local tx, tz = x + DRAG_LENGTH * cast.ux, z + DRAG_LENGTH * cast.uz
    if cast.plant ~= cast.id or distanceSq(x, z, cast.land_x, cast.land_z) > 0.21 ^ 2 then
        recover(inst, cast, "plant_lost")
    elseif not targetInLane(cast, x, z, DRAG_LENGTH) then
        recover(inst, cast, "target_off_line")
    elseif not clearPath(x, z, tx, tz) then
        recover(inst, cast, "drag_blocked")
    else
        cast.plant = nil
        cast.strike = 1
        cast.drag_x, cast.drag_z, cast.drag_end_x, cast.drag_end_z = x, z, tx, tz
        nextState(inst, cast, DRAG)
    end
end

local function activeDrag(inst)
    local cast = active(inst, DRAG, true)
    if not (cast and cast.drag_end_x) then
        return
    end
    if not targetInLane(cast, cast.drag_x, cast.drag_z, DRAG_LENGTH) then
        recover(inst, cast, "target_off_line")
        return
    end
    return cast
end

local function drivePunch(inst)
    local cast = activeDrag(inst)
    if not cast then
        return
    end
    local x, _, z = inst.Transform:GetWorldPosition()
    local px, _, pz = cast.target.Transform:GetWorldPosition()
    local forward = (px - x) * cast.ux + (pz - z) * cast.uz
    local progressed = (x - cast.drag_x) * cast.ux + (z - cast.drag_z) * cast.uz
    local clearance = inst:GetPhysicsRadius(0) + cast.target:GetPhysicsRadius(0) + 0.18
    local step = math.max(0, math.min(0.34, DRAG_LENGTH * cast.strike / #STRIKES - progressed, forward - clearance))
    if step > 0.02 then
        if not clearPath(x, z, x + step * cast.ux, z + step * cast.uz) then
            recover(inst, cast, "drag_blocked")
            return
        end
        inst.Physics:SetMotorVelOverride(step / ((CONTACT_FRAME - 2) * FRAMES), 0, 0)
    end
end

local function punch(inst)
    local cast = activeDrag(inst)
    if not (cast and not cast.released_strike) then
        return
    end
    stop(inst)
    local x, _, z = inst.Transform:GetWorldPosition()
    local lateral = cast.punch.lateral
    local fx = x + FIST * cast.ux + lateral * cast.uz
    local fz = z + FIST * cast.uz - lateral * cast.ux
    if not clearPath(x, z, fx, fz) then
        recover(inst, cast, "fist_blocked")
        return
    end
    cast.released_strike = true
    local last = cast.strike == #STRIKES
    local double = cast.module == "D"
    local sweep_yaw = cast.module == "C" and cast.yaw + 24 or cast.yaw
    effect(cast, cast.punch.swipe, fx, fz, sweep_yaw, last and 1.32 or 0.99)
    effect(cast, last and "blood_impact" or "blood_drag", fx, fz, cast.yaw, last and 1.42 or 1.14)
    effect(cast, "dirt", fx, fz, cast.yaw, last and 1.2 or 0.87)
    if last or double then
        effect(cast, "impact", fx, fz, cast.yaw, last and 0.94 or 0.57)
        effect(cast, "dust", fx, fz, cast.yaw, last and 0.62 or 0.39)
    end
    if last or cast.module == "B" then
        effect(cast, "spark", fx, fz, cast.yaw, last and 1.1 or 0.66)
    end
    inst.SoundEmitter:PlaySound("daywalker/action/attack_slam_down", nil, last and 1 or 0.59)
    inst.SoundEmitter:PlaySound(
        last and "ancientguardian_rework/minotaur2/blood_splurt_large"
            or "ancientguardian_rework/minotaur2/blood_splurt_small",
        nil,
        last and 0.64 or 0.37
    )
    ShakeAllCameras(CAMERASHAKE.FULL, last and 0.29 or 0.14, 0.027, last and 0.21 or 0.075, inst, 17)
    emit(inst, cast, "strike", {
        skill = "M2",
        strike = cast.strike,
        module = cast.module,
        clip = cast.punch.clip,
        contact_frame = CONTACT_FRAME,
        fist_x = fx,
        fist_z = fz,
    })
    if not active(inst, DRAG, true) then
        return
    end
    hitSweep(
        inst,
        cast,
        "M2",
        {},
        TUNING.DAYWALKER_DAMAGE * (last and 0.52 or 0.29),
        fx,
        fz,
        fx,
        fz,
        last and LAST_RADIUS or 1.02
    )
end

local function expiredRecovery(inst)
    local cast = active(inst, RECOVER, false)
    if cast then
        release(inst, cast, cast.reason)
        inst.sg:GoToState("idle")
    end
end

local function prepareCast(inst, cast, skill)
    inst:SetStalking(nil)
    inst:SetHeadTracking(false)
    inst.components.locomotor:Stop()
    stop(inst)
    inst.components.locomotor:EnableGroundSpeedMultiplier(false)
    inst:ForceFacePoint(cast.target.Transform:GetWorldPosition())
    inst:StartAttackCooldown()
    inst.components.combat:StartAttack()
    emit(inst, cast, "start", { skill = skill })
end

local function lockFacing(inst, cast)
    local x, _, z = inst.Transform:GetWorldPosition()
    local tx, ty, tz = cast.target.Transform:GetWorldPosition()
    inst:ForceFacePoint(tx, ty, tz)
    cast.yaw = inst.Transform:GetRotation()
    local angle = cast.yaw * math.pi / 180
    cast.ux, cast.uz = math.cos(angle), -math.sin(angle)
    return x, z, math.sqrt(distanceSq(x, z, tx, tz))
end

local function impact(inst, cast, skill, fx, fz, scale, damage, radius, shape)
    effect(cast, "impact", fx, fz, cast.yaw, scale)
    effect(cast, "dirt", fx, fz, cast.yaw, scale + 0.37)
    effect(cast, "dust", fx, fz, cast.yaw, scale * 0.61)
    effect(cast, "blood_impact", fx, fz, cast.yaw, scale + 0.45)
    inst.SoundEmitter:PlaySound("daywalker/action/attack_slam_down")
    inst.SoundEmitter:PlaySound("ancientguardian_rework/minotaur2/blood_splurt_large", nil, 0.41)
    ShakeAllCameras(CAMERASHAKE.FULL, 0.27, 0.026, scale * 0.22, inst, 19)
    return hitSweep(inst, cast, skill, {}, damage, fx, fz, fx, fz, radius, shape)
end

local function createLeech(inst)
    local cast = active(inst, COVER, true)
    if not cast then
        return
    end
    local x, _, z = inst.Transform:GetWorldPosition()
    local lx, lz = x - 1.68 * cast.ux - 1.72 * cast.uz, z - 1.68 * cast.uz + 1.72 * cast.ux
    if not ground(lx, lz) then
        recover(inst, cast, "leech_blocked")
        return
    end
    local leech = SpawnPrefab("asc_dw_leech")
    if not leech then
        recover(inst, cast, "leech_missing")
        return
    end
    cast.leech = leech
    leech.Transform:SetPosition(lx, 0, lz)
    leech.Transform:SetRotation(cast.yaw)
    cast.leech_mark = effect(cast, "leech_mark", lx, lz, cast.yaw, 0.72)
    cast.guard = function(_, attacker)
        if attacker and attacker:IsValid() and inst._asc_daywalker == cast and alive(leech) then
            local ax, _, az = attacker.Transform:GetWorldPosition()
            local bx, _, bz = inst.Transform:GetWorldPosition()
            local dx, dz = ax - bx, az - bz
            if dx * cast.ux + dz * cast.uz < -0.63 * math.sqrt(dx ^ 2 + dz ^ 2) then
                return 0.65
            end
        end
        return 1
    end
    inst.components.combat:AddConditionExternalDamageTakenMultiplier(cast.guard)
    inst:ListenForEvent("death", function()
        if inst._asc_daywalker == cast and cast.leech == leech then
            inst.components.combat:RemoveConditionExternalDamageTakenMultiplier(cast.guard)
            cast.guard = nil
            if cast.leech_mark and cast.leech_mark:IsValid() then
                cast.leech_mark:Remove()
            end
            cast.leech_mark = nil
            emit(inst, cast, "leech_clear", { resource = leech.GUID, reason = "killed" })
        end
    end, leech)
    emit(inst, cast, "leech", { skill = "M4", resource = leech.GUID, leech_x = lx, leech_z = lz })
end

local function preparePalm(inst)
    local cast = active(inst, PALM, true)
    if not cast then
        return
    end
    local x, z, dist = lockFacing(inst, cast)
    local move = math.clamp(dist - 2.3, 0, 1.52)
    local ex, ez = x + move * cast.ux, z + move * cast.uz
    if not clearPath(x, z, ex, ez) then
        recover(inst, cast, "palm_blocked")
        return
    end
    cast.palm_end_x, cast.palm_end_z = ex, ez
    cast.palm_locked = true
    inst.Physics:SetMotorVelOverride(move / (11 * FRAMES), 0, 0)
    effect(cast, "shadow", ex + FIST * cast.ux, ez + FIST * cast.uz, cast.yaw, 0.83)
    inst.SoundEmitter:PlaySound("daywalker/action/attack_slam_whoosh")
    emit(inst, cast, "palm_lock", { skill = "M3", end_x = ex, end_z = ez })
end

local function landPalm(inst)
    local cast = active(inst, PALM, true)
    if not (cast and cast.palm_locked) then
        return
    end
    stop(inst)
    local x, y, z = inst.Transform:GetWorldPosition()
    local fx, fz = x + FIST * cast.ux, z + FIST * cast.uz
    if
        math.abs(y) > 0.22
        or distanceSq(x, z, cast.palm_end_x, cast.palm_end_z) > 0.36 ^ 2
        or not clearPath(x, z, fx, fz)
    then
        recover(inst, cast, "palm_lost")
        return
    end
    cast.palm_source, cast.palm_x, cast.palm_z = cast.id, x, z
    impact(inst, cast, "M3", fx, fz, 0.72, 54, 1.3)
    if cast == inst._asc_daywalker then
        emit(inst, cast, "palm", { skill = "M3", fist_x = fx, fist_z = fz })
    end
end

local function lockLeap(inst)
    local cast = active(inst, LEAP, true)
    if not cast then
        return
    end
    local x, _, z = inst.Transform:GetWorldPosition()
    local side = cast.id % 2 == 0 and 1 or -1
    local ex = x + 0.77 * cast.ux + 1.78 * side * cast.uz
    local ez = z + 0.77 * cast.uz - 1.78 * side * cast.ux
    if
        cast.palm_source ~= cast.id
        or distanceSq(x, z, cast.palm_x, cast.palm_z) > 0.24 ^ 2
        or not clearPath(x, z, ex, ez)
    then
        recover(inst, cast, "leap_support_lost")
        return
    end
    cast.leap_x, cast.leap_z = ex, ez
    cast.leap_speed = math.sqrt(distanceSq(x, z, ex, ez)) / (14 * FRAMES)
    effect(cast, "shadow", ex, ez, cast.yaw, 1.19)
    emit(inst, cast, "leap_lock", { skill = "M5", end_x = ex, end_z = ez })
end

local function launchLeap(inst)
    local cast = active(inst, LEAP, true)
    if not (cast and cast.leap_x) then
        return
    end
    local x, _, z = inst.Transform:GetWorldPosition()
    if distanceSq(x, z, cast.palm_x, cast.palm_z) > 0.24 ^ 2 or not clearPath(x, z, cast.leap_x, cast.leap_z) then
        recover(inst, cast, "leap_support_lost")
        return
    end
    cast.palm_source = nil
    collisionOff(inst, cast)
    inst.sg:RemoveStateTag("caninterrupt")
    inst:ForceFacePoint(cast.leap_x, 0, cast.leap_z)
    cast.yaw = inst.Transform:GetRotation()
    inst.Physics:SetMotorVelOverride(cast.leap_speed, 4.8, 0)
    inst.SoundEmitter:PlaySound("daywalker/action/attack3")
end

local function landLeap(inst)
    local cast = active(inst, LEAP, true)
    if not (cast and cast.leap_x) then
        return
    end
    local x, y, z = inst.Transform:GetWorldPosition()
    stop(inst)
    restoreCollision(inst, cast)
    if math.abs(y) > 0.33 or distanceSq(x, z, cast.leap_x, cast.leap_z) > 0.4 ^ 2 or not ground(x, z) then
        recover(inst, cast, "leap_undershoot")
        return
    end
    cast.leap_landed = true
    impact(inst, cast, "M5", x, z, 0.97, 83, 1.8)
    if cast == inst._asc_daywalker then
        emit(inst, cast, "leap_land", { skill = "M5", end_x = cast.leap_x, end_z = cast.leap_z, y = y })
    end
end

M.states = {
    State({
        name = POUNCE,
        tags = { "busy", "jumping", "attack", "nointerrupt", "notalksound" },
        onenter = function(inst, cast)
            inst.sg:SetTimeout(45 * FRAMES)
            if not enter(inst, cast, POUNCE) then
                inst.sg:SetTimeout(FRAMES)
                return
            end
            prepareCast(inst, cast, "M1")
            inst.AnimState:PlayAnimation("asc_dw_pounce")
            inst.SoundEmitter:PlaySound("daywalker/voice/speak_short")
        end,
        onupdate = function(inst)
            local cast = active(inst, POUNCE, true)
            if cast and not cast.locked then
                inst:ForceFacePoint(cast.target.Transform:GetWorldPosition())
            end
        end,
        timeline = {
            FrameEvent(LOCK_FRAME, lock),
            FrameEvent(LAUNCH_FRAME, function(inst)
                local cast = active(inst, POUNCE, true)
                if not (cast and cast.locked) then
                    return
                end
                local x, _, z = inst.Transform:GetWorldPosition()
                if not clearPath(x, z, cast.end_x, cast.end_z) then
                    recover(inst, cast, "pounce_blocked")
                    return
                end
                cast.launched = true
                collisionOff(inst, cast)
                inst.Transform:SetRotation(cast.yaw)
                inst.Physics:SetMotorVelOverride(cast.length / ((LAND_FRAME - LAUNCH_FRAME) * FRAMES), 0, 0)
                inst.SoundEmitter:PlaySound("daywalker/action/attack3")
            end),
            FrameEvent(LAND_FRAME, land),
        },
        ontimeout = function(inst)
            inst.sg:GoToState("idle")
        end,
        onexit = exit,
    }),
    State({
        name = PLANT,
        tags = { "busy", "jumping", "pounce_recovery", "nointerrupt", "canelectrocute" },
        onenter = function(inst, cast)
            inst.sg:SetTimeout(6 * FRAMES)
            if not enter(inst, cast, PLANT) or not cast.land_x then
                return
            end
            inst.AnimState:PlayAnimation("asc_dw_plant")
            cast.plant = cast.id
            emit(inst, cast, "plant", { fist_x = cast.land_x + FIST * cast.ux, fist_z = cast.land_z + FIST * cast.uz })
        end,
        onupdate = function(inst)
            active(inst, PLANT, true)
        end,
        ontimeout = function(inst)
            if inst.sg.statemem.cast then
                beginDrag(inst)
            else
                inst.sg:GoToState("idle")
            end
        end,
        onexit = exit,
    }),
    State({
        name = DRAG,
        tags = { "busy", "jumping", "attack", "nointerrupt", "canelectrocute" },
        onenter = function(inst, cast)
            inst.sg:SetTimeout(FRAMES)
            if not enter(inst, cast, DRAG) or not cast.drag_end_x then
                return
            end
            cast.released_strike = false
            cast.module = STRIKES[cast.strike]
            cast.punch = MODULES[cast.module]
            inst.sg:SetTimeout(STRIKE_FRAMES * FRAMES)
            inst.AnimState:PlayAnimation(cast.punch.clip)
            inst.SoundEmitter:PlaySound("daywalker/action/attack_slam_whoosh", nil, cast.module == "A" and 0.45 or 0.65)
            if cast.module == "E" then
                inst.SoundEmitter:PlaySound("daywalker/voice/attack_big", nil, 0.74)
            end
            if cast.strike == 1 then
                local x, _, z = inst.Transform:GetWorldPosition()
                local fx, fz = x + FIST * cast.ux, z + FIST * cast.uz
                effect(cast, "track", fx + 0.55 * cast.ux, fz + 0.55 * cast.uz, cast.yaw, 0.96)
                emit(
                    inst,
                    cast,
                    "drag",
                    { skill = "M2", end_x = cast.drag_end_x, end_z = cast.drag_end_z, fist_x = fx, fist_z = fz }
                )
            end
        end,
        onupdate = function(inst)
            active(inst, DRAG, true)
        end,
        timeline = {
            FrameEvent(2, drivePunch),
            FrameEvent(CONTACT_FRAME, punch),
        },
        ontimeout = function(inst)
            local cast = active(inst, DRAG, true)
            if cast then
                if not cast.released_strike or cast.strike == #STRIKES then
                    if cast.released_strike and (cast.whiff or inst._asc_dw_whiffs >= 2) then
                        inst._asc_dw_whiffs = 0
                        nextState(inst, cast, STOMP)
                    else
                        recover(inst, cast, cast.released_strike and "complete" or "missing_strike")
                    end
                else
                    cast.strike = cast.strike + 1
                    nextState(inst, cast, DRAG)
                end
            elseif not inst.sg.statemem.cast and inst.sg.currentstate.name == DRAG then
                inst.sg:GoToState("idle")
            end
        end,
        onexit = exit,
    }),
    State({
        name = COVER,
        tags = { "busy", "jumping", "attack", "nointerrupt", "canelectrocute" },
        onenter = function(inst, cast)
            inst.sg:SetTimeout(50 * FRAMES)
            if not enter(inst, cast, COVER) then
                return
            end
            prepareCast(inst, cast, "M4")
            lockFacing(inst, cast)
            inst.AnimState:PlayAnimation("asc_dw_cover")
            inst.SoundEmitter:PlaySound("daywalker/leech/suck", nil, 0.8)
        end,
        onupdate = function(inst)
            active(inst, COVER, true)
        end,
        timeline = {
            FrameEvent(6, createLeech),
            FrameEvent(12, function(inst)
                local cast = active(inst, COVER, true)
                if not (cast and alive(cast.leech)) then
                    return
                end
                local x, _, z = inst.Transform:GetWorldPosition()
                if clearPath(x, z, x + 1.2 * cast.ux, z + 1.2 * cast.uz) then
                    inst.Physics:SetMotorVelOverride(3, 0, 0)
                end
            end),
            FrameEvent(24, function(inst)
                local cast = active(inst, COVER, true)
                if not cast then
                    return
                end
                stop(inst)
                if not alive(cast.leech) then
                    recover(inst, cast, "leech_lost")
                    return
                end
                local x, _, z = inst.Transform:GetWorldPosition()
                local fx, fz = x + 2 * cast.ux, z + 2 * cast.uz
                if not clearPath(x, z, fx, fz) then
                    recover(inst, cast, "cover_blocked")
                    return
                end
                cast.cover_contact = true
                impact(inst, cast, "M4", fx, fz, 0.67, 42, 1.45)
                if cast == inst._asc_daywalker and cast.leech then
                    emit(inst, cast, "cover", { skill = "M4", resource = cast.leech.GUID, fist_x = fx, fist_z = fz })
                end
            end),
        },
        ontimeout = function(inst)
            local cast = active(inst, COVER, true)
            if cast then
                if cast.cover_contact and alive(cast.leech) then
                    nextState(inst, cast, PALM)
                else
                    recover(inst, cast, "leech_lost")
                end
            elseif not inst.sg.statemem.cast and inst.sg.currentstate.name == COVER then
                inst.sg:GoToState("idle")
            end
        end,
        onexit = exit,
    }),
    State({
        name = PALM,
        tags = { "busy", "jumping", "attack", "nointerrupt", "canelectrocute" },
        onenter = function(inst, cast)
            inst.sg:SetTimeout(36 * FRAMES)
            if not enter(inst, cast, PALM) then
                return
            end
            if cast.chain == "C2" then
                prepareCast(inst, cast, "M3")
            end
            lockFacing(inst, cast)
            inst.Transform:SetRotation(cast.yaw + (cast.id % 2 == 0 and 19 or -19))
            inst.AnimState:PlayAnimation("asc_dw_palm")
            inst.SoundEmitter:PlaySound("daywalker/action/step", nil, 0.55)
        end,
        onupdate = function(inst)
            active(inst, PALM, true)
        end,
        timeline = {
            FrameEvent(14, preparePalm),
            FrameEvent(25, landPalm),
        },
        ontimeout = function(inst)
            local cast = active(inst, PALM, true)
            if cast then
                if cast.chain == "C2" and cast.palm_source == cast.id then
                    nextState(inst, cast, LEAP)
                else
                    recover(inst, cast, cast.palm_source and "complete" or "palm_lost")
                end
            elseif not inst.sg.statemem.cast and inst.sg.currentstate.name == PALM then
                inst.sg:GoToState("idle")
            end
        end,
        onexit = exit,
    }),
    State({
        name = LEAP,
        tags = { "busy", "jumping", "attack", "caninterrupt", "canelectrocute" },
        onenter = function(inst, cast)
            inst.sg:SetTimeout(32 * FRAMES)
            if not enter(inst, cast, LEAP) then
                return
            end
            inst.AnimState:PlayAnimation("asc_dw_leap")
            inst.SoundEmitter:PlaySound("daywalker/voice/speak_short", nil, 0.63)
        end,
        onupdate = function(inst)
            active(inst, LEAP, true)
        end,
        timeline = {
            FrameEvent(4, lockLeap),
            FrameEvent(10, launchLeap),
            FrameEvent(16, function(inst)
                local cast = active(inst, LEAP, true)
                if cast and cast.leap_speed then
                    inst.Physics:SetMotorVelOverride(cast.leap_speed, -5.8, 0)
                end
            end),
            FrameEvent(24, landLeap),
        },
        ontimeout = function(inst)
            local cast = active(inst, LEAP, true)
            if cast then
                recover(inst, cast, cast.leap_landed and "complete" or "leap_undershoot")
            elseif not inst.sg.statemem.cast and inst.sg.currentstate.name == LEAP then
                inst.sg:GoToState("idle")
            end
        end,
        onexit = exit,
    }),
    State({
        name = STOMP,
        tags = { "busy", "jumping", "attack", "nointerrupt", "canelectrocute" },
        onenter = function(inst, cast)
            inst.sg:SetTimeout(41 * FRAMES)
            if not enter(inst, cast, STOMP) then
                return
            end
            local x, z = lockFacing(inst, cast)
            local fx, fz = x + 1.7 * cast.ux, z + 1.7 * cast.uz
            inst.AnimState:PlayAnimation("asc_dw_stomp")
            inst.SoundEmitter:PlaySound("daywalker/voice/attack_big", nil, 0.74)
            effect(cast, "stomp_fan", fx, fz, cast.yaw, 0.95)
            emit(inst, cast, "stomp_wind", { skill = "M6", end_x = fx, end_z = fz })
        end,
        onupdate = function(inst)
            active(inst, STOMP, true)
        end,
        timeline = {
            FrameEvent(23, function(inst)
                local cast = active(inst, STOMP, true)
                if not cast then
                    return
                end
                local x, _, z = inst.Transform:GetWorldPosition()
                local fx, fz = x + 1.7 * cast.ux, z + 1.7 * cast.uz
                if not clearPath(x, z, fx, fz) then
                    recover(inst, cast, "stomp_blocked")
                    return
                end
                impact(inst, cast, "M6", fx, fz, 1.05, 74, 1.61, function(px, pz)
                    local dx, dz = px - x, pz - z
                    return dx * cast.ux + dz * cast.uz >= 0.55 * math.sqrt(dx ^ 2 + dz ^ 2)
                end)
                if cast == inst._asc_daywalker then
                    cast.stomp_landed = true
                    emit(inst, cast, "stomp", { skill = "M6", fist_x = fx, fist_z = fz })
                end
            end),
        },
        ontimeout = function(inst)
            local cast = active(inst, STOMP, true)
            if cast then
                recover(inst, cast, cast.stomp_landed and "complete" or "stomp_blocked")
            elseif not inst.sg.statemem.cast and inst.sg.currentstate.name == STOMP then
                inst.sg:GoToState("idle")
            end
        end,
        onexit = exit,
    }),
    State({
        name = RECOVER,
        tags = { "busy", "jumping", "nointerrupt", "canelectrocute" },
        onenter = function(inst, cast)
            inst.sg:SetTimeout(RECOVERY_FRAMES * FRAMES)
            if not enter(inst, cast, RECOVER) then
                return
            end
            stop(inst)
            restoreCollision(inst, cast)
            clearGuard(inst, cast)
            if cast.reason ~= "complete" then
                clearFX(cast)
            end
            inst.AnimState:PlayAnimation("asc_dw_recover")
            inst.SoundEmitter:PlaySound("daywalker/voice/speak_short", nil, 0.38)
            cast.recovery = GetTime()
            emit(
                inst,
                cast,
                "recover",
                { reason = cast.reason, targetable = inst.components.combat:CanBeAttacked(cast.target) }
            )
        end,
        onupdate = function(inst)
            active(inst, RECOVER, false)
        end,
        ontimeout = function(inst)
            if inst.sg.statemem.cast then
                expiredRecovery(inst)
            else
                inst.sg:GoToState("idle")
            end
        end,
        onexit = exit,
    }),
}

function M.TryStart(inst, target)
    if
        inst._asc_daywalker
        or inst._asc_dw_native_due
        or inst.chained
        or not inst.hostile
        or inst.defeated
        or inst:IsFatigued()
        or inst.sg:HasStateTag("busy")
        or not alive(inst)
        or not alive(target)
        or not target:HasTag("player")
        or inst.components.combat.target ~= target
        or not inst.components.combat:CanAttack(target)
    then
        return false
    end
    local x, _, z = inst.Transform:GetWorldPosition()
    local tx, _, tz = target.Transform:GetWorldPosition()
    local dist = distanceSq(x, z, tx, tz)
    -- Late native chase stops at the target-radius-adjusted attack range.
    local reach = inst.canslam and math.min(7 ^ 2, inst.components.combat:CalcAttackRangeSq(target)) or 6.45 ^ 2
    if dist < 3.45 ^ 2 or dist > reach then
        return false
    end
    inst._asc_dw_serial = (inst._asc_dw_serial or 0) + 1
    local index = inst._asc_dw_next_chain or 1
    local chain = CHAINS[index]
    inst._asc_dw_next_chain = index % #CHAINS + 1
    local cast = {
        id = inst._asc_dw_serial,
        target = target,
        effects = {},
        chain = chain[1],
        ground_speed = inst.components.locomotor.enablegroundspeedmultiplier ~= false,
    }
    inst._asc_daywalker = cast
    nextState(inst, cast, chain[2])
    return true
end

return M
