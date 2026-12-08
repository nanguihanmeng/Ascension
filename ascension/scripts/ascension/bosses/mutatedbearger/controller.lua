local M = {}
local PREFIX = "asc_mbearger_"
local CLAW, PULL, RECOVER = PREFIX .. "claw", PREFIX .. "pull", PREFIX .. "recover"
local PULL_BACK = PREFIX .. "pull_back"
local LEAP, SHIELD, CHARGE, SHATTER = PREFIX .. "leap", PREFIX .. "shield", PREFIX .. "charge", PREFIX .. "shatter"
local FOLLOWUPS =
    { [PULL] = true, [PULL_BACK] = true, [RECOVER] = true, [SHIELD] = true, [CHARGE] = true, [SHATTER] = true }
local CHAINS = { "C1", "C2", "C3" }
local REST, COOLDOWN = 36 * FRAMES, 7
local ARC_RATE, ARC_FRAMES, ARC_RADIUS = 1.18, 18, 0.75
local RADII = { { 2.10, 4.35, 6.60 }, { 3.225, 5.475 } }
local TRACK_SEGMENTS = 12
local LEAP_INNER, LEAP_OUTER, RIDGE_DISTANCE = 3.15, 5.5, 4.03
local CHARGE_DISTANCE, FACE_HALF = 4.75, 53
local FACE_DOT = math.cos(FACE_HALF * DEGREES)
local EXCLUDE = { "INLIMBO", "FX", "playerghost", "lunar_aligned" }

local function trace(inst, r, name, data)
    if not M.trace then
        return
    end
    data = data or {}
    data.event, data.boss, data.round = name, inst.GUID, r.id
    data.chain, data.phase, data.t = r.chain, r.phase, GetTime()
    print("[ASC_MBEARGER] " .. json.encode(data))
end

local function alive(ent)
    return ent
        and ent:IsValid()
        and not ent:HasTag("playerghost")
        and ent.components.health
        and not ent.components.health:IsDead()
end

local function canContinue(inst, r)
    local combat = inst.components.combat
    return alive(inst)
        and alive(r.target)
        and combat.target == r.target
        and combat:CanTarget(r.target)
        and not inst.sg.mem.dostagger
end

local function stop(inst)
    inst.components.locomotor:StopMoving()
    inst.Physics:ClearMotorVelOverride()
    inst.Physics:Stop()
end

local function remove(ent)
    if ent and ent:IsValid() then
        ent:Remove()
    end
end

local function clearFX(list)
    for _, ent in ipairs(list) do
        remove(ent)
    end
end

local function clearGuard(inst, r)
    if r.guardfn then
        local combat = inst.components.combat
        combat:RemoveConditionExternalDamageTakenMultiplier(r.guardfn)
        if
            r.new_guard_list
            and combat.conditionexternaldamagetakenmultipliers
            and #combat.conditionexternaldamagetakenmultipliers == 0
        then
            combat.conditionexternaldamagetakenmultipliers = nil
        end
        r.guardfn = nil
    end
end

local function restoreCollision(inst, r)
    if r and r.character_collision then
        inst.Physics:CollidesWith(COLLISION.CHARACTERS)
        r.character_collision = nil
    end
end

function M.Clear(inst)
    local r = inst._asc_mbearger
    if not r then
        return
    end
    inst._asc_mbearger = nil
    inst._asc_mbearger_native_due = true
    if r.finish_reason == "complete" and r.rest_at then
        inst._asc_mbearger_normal_completed = true
    end
    clearGuard(inst, r)
    restoreCollision(inst, r)
    clearFX(r.marks)
    clearFX(r.effects)
    trace(inst, r, "finish", {
        reason = r.finish_reason or "native_interrupt",
        resources = 0,
        recovery = r.rest_at and GetTime() - r.rest_at or 0,
    })
end

function M.NativeState(inst)
    if inst._asc_mbearger_native_due and not inst._asc_mbearger and inst.sg:HasStateTag("attack") then
        inst._asc_mbearger_native_due = nil
    end
end

function M.Sleep(inst)
    if inst._asc_mbearger then
        inst._asc_mbearger.finish_reason = "sleep"
        M.Clear(inst)
        if alive(inst) then
            inst.sg:GoToState("idle")
        end
    end
end

local function recover(inst, r, reason)
    if r ~= inst._asc_mbearger then
        return
    end
    clearFX(r.marks)
    if r.wave then
        clearFX(r.wave.heads)
    end
    clearGuard(inst, r)
    if reason ~= "complete" then
        remove(r.guard)
        trace(inst, r, "abort", { reason = reason })
    end
    r.finish_reason = reason
    inst.sg:GoToState(RECOVER)
end

local function ground(x, z)
    local map = TheWorld.Map
    local p = Vector3(x, 0, z)
    return map:IsAboveGroundAtPoint(x, 0, z)
        and map:IsPassableAtPoint(x, 0, z)
        and not map:IsPointNearHole(p)
        and not map:IsGroundTargetBlocked(p, 0.1)
end

local function clearSegment(x, z, nx, nz)
    return ground(nx, nz)
        and TheWorld.Pathfinder:IsClear(x, 0, z, nx, 0, nz, { ignorecreep = true, ignorewalls = false })
end

local function sidePoint(r, x, z, forward, lateral)
    return x + r.u * forward - r.v * lateral, z + r.v * forward + r.u * lateral
end

local function worldPoint(inst, r, forward, lateral)
    local x, _, z = inst.Transform:GetWorldPosition()
    return sidePoint(r, x, z, forward, lateral)
end

local function fx(list, kind, x, z, yaw, scale, height, strength)
    local ent = SpawnPrefab(PREFIX .. kind)
    ent.Transform:SetPosition(x, height or 0, z)
    ent.Transform:SetRotation(yaw)
    ent.Transform:SetScale(scale, scale, scale)
    ent.AnimState:SetMultColour(0.61, 0.96, 1, kind == "dust" and 0.62 or 0.92)
    ent.AnimState:SetAddColour(0.10 * strength, 0.30 * strength, 0.40 * strength, 0)
    list[#list + 1] = ent
    return ent
end

local function swipe(inst, r, reverse)
    local ent = SpawnPrefab(inst.swipefx)
    ent.entity:SetParent(inst.entity)
    ent.Transform:SetPosition(0.54, 0, 0)
    if reverse then
        ent:Reverse()
        ent.AnimState:SetDeltaTimeMultiplier(0.80)
    end
    ent.AnimState:SetAddColour(0.11, 0.24, 0.30, 0)
    r.effects[#r.effects + 1] = ent
    inst.SoundEmitter:PlaySound("dontstarve_DLC001/creatures/bearger/swhoosh")
end

local function damage(inst, r, skill, pointx, pointz, radius, amount, inside, pass)
    local alreadyHit = pass and r.wave.hits or r.hits[skill]
    if alreadyHit.count >= 12 then
        return
    end
    for _, ent in ipairs(TheSim:FindEntities(pointx, 0, pointz, radius, { "_combat" }, EXCLUDE)) do
        if inst._asc_mbearger ~= r then
            return
        end
        if
            ent ~= inst
            and not alreadyHit[ent.GUID]
            and alive(ent)
            and inst.components.combat:CanTarget(ent)
            and inside(ent)
        then
            alreadyHit[ent.GUID] = true
            alreadyHit.count = alreadyHit.count + 1
            local health = ent.components.health
            local hp = health.currenthealth
            ent.components.combat:GetAttacked(inst, amount)
            trace(inst, r, "hit", {
                skill = skill,
                pass = pass,
                target = ent.GUID,
                damage = amount,
                health_loss = hp - health.currenthealth,
            })
            if alreadyHit.count == 12 then
                break
            end
        end
    end
end

local function clawImpact(inst, r)
    if r.impact then
        return
    end
    if not canContinue(inst, r) then
        recover(inst, r, "target_or_native")
        return
    end
    stop(inst)
    clearFX(r.marks)
    r.marks = {}
    local ix, _, iz = inst.Transform:GetWorldPosition()
    local sx, sz = sidePoint(r, ix, iz, 4.35, 2.13)
    local hasGround = ground(sx, sz)
    r.impact = { round = r.id, x = ix, z = iz, sx = sx, sz = sz, valid = hasGround }
    trace(inst, r, "impact", { skill = "M1", x = ix, z = iz, sx = sx, sz = sz, ground = hasGround })
    local hx, hz = sidePoint(r, ix, iz, 0.55, 0.64)
    damage(inst, r, "M1", hx, hz, 6.5, 65, function(ent)
        local tx, _, tz = ent.Transform:GetWorldPosition()
        local dx, dz = tx - hx, tz - hz
        local forward, side = dx * r.u + dz * r.v, -dx * r.v + dz * r.u
        local range = 5.2 + ent:GetPhysicsRadius(0)
        return forward > 0 and side > -0.50 * forward and side < 1.23 * forward and dx * dx + dz * dz <= range * range
    end)
    if inst._asc_mbearger ~= r then
        return
    end
    local fx1, fz1 = sidePoint(r, ix, iz, 2.15, 1.05)
    if ground(fx1, fz1) then
        fx(r.effects, "dust", fx1, fz1, r.yaw, 0.72, 0, 0.55)
    end
    for i = 1, 4 do
        local gx, gz = sidePoint(r, ix, iz, 1.1 + 0.81 * i, 0.48 + 0.41 * i)
        if ground(gx, gz) then
            fx(r.effects, "burst", gx, gz, r.yaw, 0.48 + 0.10 * i, 0, 0.92)
        end
    end
    inst.SoundEmitter:PlaySound("dontstarve_DLC001/creatures/bearger/groundpound")
    ShakeAllCameras(CAMERASHAKE.VERTICAL, 0.28, 0.022, 0.39, inst, 21)
end

local function angleAt(pass, t)
    return math.pi * (0.5 - t) * (pass == 1 and 1 or -1)
end

local function arcPoint(r, radius, angle)
    return sidePoint(r, r.impact.x, r.impact.z, radius * math.cos(angle), radius * math.sin(angle))
end

local function lockArc(inst, r)
    local impact = r.impact
    if not (impact and impact.valid and impact.round == r.id) then
        return false
    end
    r.arcs_locked = true
    trace(inst, r, "arc", {
        edge = r.chain == "C3" and "E04" or "E01",
        x = impact.x,
        z = impact.z,
        yaw = r.yaw,
        half_width = ARC_RADIUS,
        passes = #RADII,
    })
    return true
end

local function arcClear(r, radius, pass)
    local x, z = arcPoint(r, radius, angleAt(pass, 0))
    if not ground(x, z) then
        return false
    end
    for j = 1, TRACK_SEGMENTS do
        local nx, nz = arcPoint(r, radius, angleAt(pass, j / TRACK_SEGMENTS))
        if not clearSegment(x, z, nx, nz) then
            return false
        end
        x, z = nx, nz
    end
    return true
end

local function startPull(inst, r, pass)
    if r.wave and r.wave.pass == pass then
        return
    end
    if not (canContinue(inst, r) and r.arcs_locked) or pass == 2 and not (r.wave and r.wave.finished) then
        recover(inst, r, "source_or_target")
        return
    end
    local radii = RADII[pass]
    for _, radius in ipairs(radii) do
        if not arcClear(r, radius, pass) then
            recover(inst, r, "arc_blocked")
            return
        end
    end
    if r.wave then
        clearFX(r.wave.tracks)
    end
    local wave = { pass = pass, launched = GetTime(), progress = 0, heads = {}, tracks = {}, hits = { count = 0 } }
    r.wave = wave
    for j, radius in ipairs(radii) do
        local x, z = arcPoint(r, radius, angleAt(pass, 0))
        wave.heads[j] = fx(r.effects, "glass", x, z, r.yaw, 1.13, 0.17, 1.6)
    end
    trace(inst, r, "pull", { pass = pass, radii = radii, count = #radii })
    inst.SoundEmitter:PlaySound("rifts3/mutated_bearger/mutate_pre_tone_f0")
end

local function drawTrack(r, wave, radius, step)
    local x, z = arcPoint(r, radius, angleAt(wave.pass, (step - 1) / TRACK_SEGMENTS))
    local nx, nz = arcPoint(r, radius, angleAt(wave.pass, step / TRACK_SEGMENTS))
    local dx, dz = nx - x, nz - z
    local yaw = math.atan2(-dz, dx) / DEGREES
    local mark = fx(r.effects, "track", x - 0.1 * dx, z - 0.1 * dz, yaw, 1, 0, 1.45)
    mark.Transform:SetScale(0.25 * math.sqrt(dx * dx + dz * dz), 0.84, 0.84)
    if wave.pass == 2 then
        mark.AnimState:SetAddColour(0.24, 0.56, 0.35, 0)
    end
    wave.tracks[#wave.tracks + 1] = mark
    if step % 3 == 0 then
        fx(r.effects, "burst", nx, nz, yaw, 0.52, 0.02, 1.22)
    end
end

local function sweep(inst, r, wave, first, last)
    local radii = RADII[wave.pass]
    local a, b = math.min(first, last), math.max(first, last)
    damage(inst, r, "M2", r.impact.x, r.impact.z, radii[#radii] + ARC_RADIUS, 60, function(ent)
        local x, _, z = ent.Transform:GetWorldPosition()
        local dx, dz = x - r.impact.x, z - r.impact.z
        local forward, side = dx * r.u + dz * r.v, -dx * r.v + dz * r.u
        local angle = math.atan2(side, forward)
        if angle < a or angle > b then
            return false
        end
        local radius = math.sqrt(dx * dx + dz * dz)
        for _, lane in ipairs(radii) do
            if math.abs(radius - lane) <= ARC_RADIUS then
                return true
            end
        end
        return false
    end, wave.pass)
end

local function settle(inst, r, wave)
    local head = wave.heads[1]
    if not head:IsValid() then
        recover(inst, r, "not_arrived")
        return
    end
    local ex, ez = worldPoint(inst, r, 0.25, 1.90)
    local t = math.min(1, (GetTime() - wave.finished) / (6 * FRAMES))
    if t <= 0 then
        return
    end
    local x, z = wave.x + (ex - wave.x) * t, wave.z + (ez - wave.z) * t
    local px, _, pz = head.Transform:GetWorldPosition()
    if not clearSegment(px, pz, x, z) then
        recover(inst, r, "arc_blocked")
        return
    end
    head.Transform:SetPosition(x, 0.20 + t * 0.72, z)
    if t < 1 then
        return
    end
    local hx, _, hz = head.Transform:GetWorldPosition()
    if (hx - ex) ^ 2 + (hz - ez) ^ 2 > 0.10 ^ 2 then
        recover(inst, r, "not_arrived")
        return
    end
    r.guard = fx(r.effects, "guard", hx, hz, r.yaw, 0.66, 0.98, 0.87)
    trace(inst, r, "guard", { guard = r.guard.GUID, x = hx, z = hz })
    remove(head)
end

local function pullUpdate(inst)
    local r = inst._asc_mbearger
    if not r or r.phase ~= "m2" or r.guard then
        return
    end
    if not canContinue(inst, r) then
        recover(inst, r, "target_or_native")
        return
    end
    local wave = r.wave
    if not wave then
        return
    end
    if wave.finished then
        if wave.pass == 2 then
            settle(inst, r, wave)
        end
        return
    end
    local t = math.min(1, (GetTime() - wave.launched) / (ARC_FRAMES * FRAMES))
    if t <= wave.progress then
        return
    end
    local first, last = angleAt(wave.pass, wave.progress), angleAt(wave.pass, t)
    local radii = RADII[wave.pass]
    for lane, radius in ipairs(radii) do
        local head = wave.heads[lane]
        if not head:IsValid() then
            recover(inst, r, "not_arrived")
            return
        end
        local x, _, z = head.Transform:GetWorldPosition()
        local nx, nz = arcPoint(r, radius, last)
        if not clearSegment(x, z, nx, nz) then
            recover(inst, r, "arc_blocked")
            return
        end
        head.Transform:SetPosition(nx, 0.17, nz)
        local hx, _, hz = head.Transform:GetWorldPosition()
        if (hx - nx) ^ 2 + (hz - nz) ^ 2 > 0.10 ^ 2 then
            recover(inst, r, "not_arrived")
            return
        end
        head.Transform:SetRotation(math.atan2(z - nz, nx - x) / DEGREES)
    end
    local from, to = math.floor(wave.progress * TRACK_SEGMENTS) + 1, math.floor(t * TRACK_SEGMENTS)
    for step = from, to do
        for _, radius in ipairs(radii) do
            drawTrack(r, wave, radius, step)
        end
    end
    sweep(inst, r, wave, first, last)
    if inst._asc_mbearger ~= r then
        return
    end
    wave.progress = t
    if t < 1 then
        return
    end
    wave.finished = GetTime()
    trace(inst, r, "arrive", { pass = wave.pass, count = #radii })
    if wave.pass == 1 then
        clearFX(wave.heads)
    else
        local x, _, z = wave.heads[1].Transform:GetWorldPosition()
        wave.x, wave.z = x, z
        remove(wave.heads[2])
    end
end

local function groundLine(list, x, z, nx, nz, strength)
    local dx, dz = nx - x, nz - z
    local yaw = math.atan2(-dz, dx) / DEGREES
    local line = fx(list, "track", x, z, yaw, 1, 0, strength)
    line.Transform:SetScale(0.25 * math.sqrt(dx * dx + dz * dz), 0.85, 0.85)
end

local function ring(r, x, z, radius, count, strength)
    for i = 1, count do
        local a = i * 2 * math.pi / count
        local bx, bz = x + radius * math.cos(a), z + radius * math.sin(a)
        if ground(bx, bz) then
            fx(r.effects, "burst", bx, bz, -a / DEGREES, 0.59 + strength * 0.16, 0, strength)
        end
    end
    fx(r.effects, "dust", x, z, r.yaw, radius * 0.29, 0, strength)
end

local function groundImpact(inst, intensity)
    inst.SoundEmitter:PlaySound("dontstarve_DLC001/creatures/bearger/groundpound")
    ShakeAllCameras(CAMERASHAKE.VERTICAL, 0.26, 0.027, intensity, inst, 21)
end

local function pulse(inst, r, layer)
    local j = r.jump
    if not canContinue(inst, r) then
        recover(inst, r, "target_or_native")
        return
    end
    local x, y, z = inst.Transform:GetWorldPosition()
    if layer == 1 then
        stop(inst)
        clearFX(r.marks)
        r.marks = {}
        local err = math.sqrt((x - j.ex) ^ 2 + (z - j.ez) ^ 2)
        trace(inst, r, "land", { x = x, z = z, error = err, height = j.height })
        if err > 0.43 or y > 0.40 or not ground(x, z) then
            recover(inst, r, "landing_blocked")
            return
        end
        j.lx, j.lz = x, z
        inst:SetStandState("quad")
    elseif not j.lx then
        recover(inst, r, "landing_blocked")
        return
    end
    x, z = j.lx, j.lz
    local radius = layer == 1 and LEAP_INNER or LEAP_OUTER
    ring(r, x, z, radius, layer == 1 and 9 or 14, layer == 1 and 1.05 or 1.56)
    trace(inst, r, "pulse", { layer = layer, x = x, z = z })
    damage(inst, r, "M3", x, z, radius, layer == 1 and 62 or 74, function(ent)
        local tx, _, tz = ent.Transform:GetWorldPosition()
        local d2 = (tx - x) ^ 2 + (tz - z) ^ 2
        return d2 <= radius ^ 2 and (layer == 1 or d2 >= 3.65 ^ 2)
    end)
    if inst._asc_mbearger ~= r then
        return
    end
    groundImpact(inst, layer == 1 and 0.54 or 0.65)
    if layer == 2 then
        local sx, sz = sidePoint(r, x, z, RIDGE_DISTANCE, 0)
        if not ground(sx, sz) then
            recover(inst, r, "ridge_blocked")
            return
        end
        if r.chain == "C2" then
            r.ridge = fx(r.effects, "ridge", sx, sz, r.yaw + 82, 1.48, 0.12, 1.48)
            trace(inst, r, "ridge", { x = sx, z = sz, ridge = r.ridge.GUID })
        else
            fx(r.effects, "burst", sx, sz, r.yaw, 1.15, 0, 1.7)
            r.impact = { round = r.id, x = x, z = z, sx = sx, sz = sz, valid = true }
        end
        inst.AnimState:PushAnimation("to_bi", false)
    end
end

local function faceContains(ent, face, radius)
    local x, _, z = ent.Transform:GetWorldPosition()
    local dx, dz = x - face.x, z - face.z
    local d2 = dx * dx + dz * dz
    return d2 > 0.001 and d2 <= radius * radius and dx * face.u + dz * face.v >= FACE_DOT * math.sqrt(d2)
end

local function validGuard(r)
    return r.guard and r.guard:IsValid()
end

local function beginFace(inst, r, shield)
    local x, _, z = inst.Transform:GetWorldPosition()
    local gx, _, gz = r.guard.Transform:GetWorldPosition()
    local yaw = inst:GetAngleToPoint(gx, 0, gz)
    local u, v = math.cos(yaw * DEGREES), -math.sin(yaw * DEGREES)
    r.face = { yaw = yaw, u = u, v = v, x = x, z = z, began = GetTime(), released = false }
    if shield then
        inst:SwitchToFourFaced()
    else
        inst:SwitchToEightFaced()
    end
    inst.AnimState:PlayAnimation(shield and "butt_pre_R" or "atk2")
    inst.AnimState:SetDeltaTimeMultiplier(shield and 1.15 or 1.06)
    local radius = shield and 3.35 or 5.15
    for i = -1, 1, 2 do
        local a = (yaw + i * FACE_HALF) * DEGREES
        local dx, dz = math.cos(a), -math.sin(a)
        for _, d in ipairs({ 1.4, radius - 0.5 }) do
            local px, pz = x + dx * d, z + dz * d
            if ground(px, pz) then
                fx(r.marks, "mark", px, pz, yaw, 0.44, 0, 1.35)
            end
        end
    end
    r.guard.AnimState:SetAddColour(0.17, 0.52, 0.58, 0)
    inst.SoundEmitter:PlaySound("rifts3/mutated_bearger/mutate_pre_tone_f0")
    if not shield then
        trace(inst, r, "flank_lock", { edge = "E05", yaw = yaw, half_angle = FACE_HALF, x = x, z = z })
    end
end

local function faceUpdate(inst)
    local r = inst._asc_mbearger
    if not r then
        return
    end
    local f = r.face
    if not canContinue(inst, r) then
        recover(inst, r, "target_or_native")
        return
    end
    if not f.released and not validGuard(r) then
        recover(inst, r, "no_guard")
        return
    end
    local ratio = math.min(1, (GetTime() - f.began) / (18 * FRAMES))
    local turn = (f.yaw - r.yaw + 180) % 360 - 180
    inst.Transform:SetRotation(r.yaw + ratio * turn * (r.phase == "m4" and 1 or 0.73))
    if validGuard(r) then
        local yaw = (r.yaw + turn) * DEGREES
        r.guard.Transform:SetPosition(f.x + math.cos(yaw) * 1.68, 0.98 + 0.40 * ratio, f.z - math.sin(yaw) * 1.68)
        r.guard.Transform:SetRotation(f.yaw)
    end
end

local function releaseFace(inst, r, shield)
    local f = r.face
    if not (canContinue(inst, r) and validGuard(r)) then
        recover(inst, r, "no_guard")
        return
    end
    f.released = true
    clearFX(r.marks)
    if shield then
        local combat = inst.components.combat
        r.new_guard_list = combat.conditionexternaldamagetakenmultipliers == nil
        r.guardfn = function(_, attacker)
            return validGuard(r) and attacker and attacker:IsValid() and faceContains(attacker, f, math.huge) and 0.45
                or 1
        end
        combat:AddConditionExternalDamageTakenMultiplier(r.guardfn)
        trace(inst, r, "guard_lock", { edge = "E02", yaw = f.yaw, half_angle = FACE_HALF, guard = r.guard.GUID })
    else
        trace(inst, r, "shatter", { guard = r.guard.GUID, x = f.x, z = f.z })
        remove(r.guard)
        swipe(inst, r, true)
    end
    local radius = shield and 3.35 or 5.15
    for i = -3, 3 do
        local a = (f.yaw + i * FACE_HALF / 3) * DEGREES
        local bx, bz = f.x + radius * math.cos(a), f.z - radius * math.sin(a)
        if ground(bx, bz) then
            fx(r.effects, "burst", bx, bz, -a / DEGREES, shield and 0.66 or 0.96, 0, 1.5)
        end
    end
    fx(r.effects, "dust", f.x + f.u * 2, f.z + f.v * 2, f.yaw, 0.85, 0, 1.25)
    damage(inst, r, shield and "M4" or "M6", f.x, f.z, radius, shield and 50 or 78, function(ent)
        return faceContains(ent, f, radius)
    end)
    if inst._asc_mbearger == r then
        groundImpact(inst, shield and 0.40 or 0.65)
    end
end

local function brake(inst, r, reason)
    stop(inst)
    restoreCollision(inst, r)
    r.dash.moving, r.dash.finish = false, reason
    clearFX(r.marks)
    inst.AnimState:SetDeltaTimeMultiplier(1)
    inst.AnimState:PlayAnimation("butt_pst")
    inst.sg:SetTimeout(21 * FRAMES)
    trace(inst, r, "brake", { reason = reason })
end

local function chargeUpdate(inst)
    local r = inst._asc_mbearger
    if not r then
        return
    end
    local d = r.dash
    if not d.moving then
        return
    end
    if not canContinue(inst, r) then
        brake(inst, r, "target_or_native")
        return
    end
    local x, _, z = inst.Transform:GetWorldPosition()
    local along = (x - d.x) * r.u + (z - d.z) * r.v
    local cross = (z - d.z) * r.u - (x - d.x) * r.v
    if not d.crushed and r.ridge:IsValid() then
        local rx, _, rz = r.ridge.Transform:GetWorldPosition()
        if
            math.abs(cross) <= 0.38
            and along > d.previous
            and along >= (rx - d.x) * r.u + (rz - d.z) * r.v - 0.24
            and (x - rx) ^ 2 + (z - rz) ^ 2 < 0.62 ^ 2
        then
            d.crushed = true
            trace(inst, r, "crush", { x = x, z = z, ridge_x = rx, ridge_z = rz, ridge = r.ridge.GUID })
            remove(r.ridge)
            ring(r, rx, rz, 2.65, 9, 1.55)
            groundImpact(inst, 0.65)
            damage(inst, r, "M5", rx, rz, 2.65, 70, function(ent)
                local tx, _, tz = ent.Transform:GetWorldPosition()
                return (tx - rx) ^ 2 + (tz - rz) ^ 2 <= 2.65 ^ 2
            end)
            if inst._asc_mbearger ~= r then
                return
            end
        end
    end
    damage(inst, r, "M5", x, z, 1.7, 70, function(ent)
        local tx, _, tz = ent.Transform:GetWorldPosition()
        return (tx - x) ^ 2 + (tz - z) ^ 2 <= 1.7 ^ 2
    end)
    if inst._asc_mbearger ~= r then
        return
    end
    if along >= CHARGE_DISTANCE - 0.16 or GetTime() - d.launched >= 16 * FRAMES then
        brake(inst, r, d.crushed and "complete" or "ridge_not_crossed")
    elseif not clearSegment(x, z, x + r.u * 0.48, z + r.v * 0.48) then
        brake(inst, r, "charge_blocked")
    end
    d.previous = along
end

local function exit(inst, nextstate)
    stop(inst)
    restoreCollision(inst, inst._asc_mbearger)
    inst.AnimState:SetDeltaTimeMultiplier(1)
    if not FOLLOWUPS[nextstate] then
        M.Clear(inst)
        inst:SwitchToFourFaced()
    end
end

function M.TryStart(inst, target)
    if
        inst.prefab ~= "mutatedbearger"
        or inst._asc_mbearger
        or not alive(inst)
        or not inst:IsStandState("bi")
        or inst.sg:HasAnyStateTag("busy", "running", "staggered")
        or not inst.sg:HasStateTag("idle") and not inst.sg:HasStateTag("moving") and inst.sg.currentstate.name ~= "bi"
        or inst._asc_mbearger_native_due
        or inst.sg.mem.dostagger
        or inst.components.timer:TimerExists("stagger")
        or GetTime() < (inst._asc_mbearger_next or 0)
        or not alive(target)
        or target:HasTag("beehive")
        or not target:IsOnValidGround()
        or inst.components.combat.target ~= target
        or not inst.components.combat:CanTarget(target)
    then
        return false
    end
    local x, _, z = inst.Transform:GetWorldPosition()
    local tx, _, tz = target.Transform:GetWorldPosition()
    local distance = math.sqrt((tx - x) ^ 2 + (tz - z) ^ 2)
    if distance < 2 or distance > 6 then
        return false
    end
    local yaw = inst:GetAngleToPoint(tx, 0, tz)
    local id = (inst._asc_mbearger_id or 0) + 1
    local r = {
        id = id,
        target = target,
        yaw = yaw,
        u = math.cos(yaw * DEGREES),
        v = -math.sin(yaw * DEGREES),
        marks = {},
        effects = {},
        hits = {
            M1 = { count = 0 },
            M3 = { count = 0 },
            M4 = { count = 0 },
            M5 = { count = 0 },
            M6 = { count = 0 },
        },
    }
    local first = inst._asc_mbearger_chain_index and inst._asc_mbearger_chain_index % 3 + 1
        or (distance <= 4.8 and 1 or distance < 5.45 and 3 or 2)
    for offset = 0, 2 do
        local index = (first + offset - 1) % 3 + 1
        if index == 1 and distance <= 5.45 then
            r.chain, r.phase = "C1", "m1"
        elseif index ~= 1 and distance >= 4.2 then
            local travel = math.min(2.35, distance - 2.3)
            local ex, ez = sidePoint(r, x, z, travel, 0)
            if clearSegment(x, z, ex, ez) and ground(ex - r.v, ez + r.u) and ground(ex + r.v, ez - r.u) then
                r.chain, r.phase = CHAINS[index], "m3"
                r.jump = { x = x, z = z, ex = ex, ez = ez, distance = travel, height = 0 }
            end
        end
        if r.chain then
            inst._asc_mbearger_chain_index = index
            break
        end
    end
    if not r.chain then
        return false
    end
    inst._asc_mbearger, inst._asc_mbearger_id = r, id
    inst._asc_mbearger_next = GetTime() + COOLDOWN
    trace(inst, r, "begin", { target = target.GUID, source = "native_doattack", distance = distance })
    inst.sg:GoToState(r.phase == "m1" and CLAW or LEAP)
    return true
end

M.states = {
    State({
        name = CLAW,
        tags = { "busy", "attack", "jumping" },
        onenter = function(inst)
            local r = inst._asc_mbearger
            if not r or r.phase ~= "m1" then
                inst.sg:GoToState("idle")
                return
            end
            stop(inst)
            inst.components.combat:StartAttack()
            inst:SwitchToEightFaced()
            inst.Transform:SetRotation(r.yaw)
            inst.AnimState:PlayAnimation("atk1")
            inst.sg:SetTimeout(41 * FRAMES)
            for i = 1, 4 do
                local x, z = worldPoint(inst, r, 1.95 + 0.72 * i, 0.45 + 0.36 * i)
                if ground(x, z) then
                    fx(r.marks, "mark", x, z, r.yaw, 0.43, 0, 0.77)
                end
            end
        end,
        timeline = {
            TimeEvent(4 * FRAMES, function(inst)
                inst.SoundEmitter:PlaySound(inst.sounds.attack)
            end),
            TimeEvent(27 * FRAMES, function(inst)
                local r = inst._asc_mbearger
                if not (r and canContinue(inst, r)) then
                    return
                end
                local x, _, z = inst.Transform:GetWorldPosition()
                if clearSegment(x, z, x + r.u * 1.05, z + r.v * 1.05) then
                    inst.Physics:SetMotorVelOverride(5.8, 0, 0)
                end
            end),
            TimeEvent(29 * FRAMES, function(inst)
                local r = inst._asc_mbearger
                if r and canContinue(inst, r) then
                    swipe(inst, r, false)
                end
            end),
            TimeEvent(33 * FRAMES, function(inst)
                local r = inst._asc_mbearger
                if r then
                    clawImpact(inst, r)
                end
            end),
        },
        ontimeout = function(inst)
            local r = inst._asc_mbearger
            if not r then
                inst.sg:GoToState("idle")
            elseif canContinue(inst, r) and lockArc(inst, r) then
                r.phase = "m2"
                inst.sg:GoToState(PULL)
            else
                recover(inst, r, "source_or_path")
            end
        end,
        onexit = exit,
    }),
    State({
        name = PULL,
        tags = { "busy", "attack", "jumping" },
        onenter = function(inst)
            local r = inst._asc_mbearger
            if not r or r.phase ~= "m2" or not r.arcs_locked then
                inst.sg:GoToState("idle")
                return
            end
            inst:SwitchToEightFaced()
            inst.AnimState:PlayAnimation("atk2")
            inst.AnimState:SetDeltaTimeMultiplier(ARC_RATE)
            inst.sg:SetTimeout(32 * FRAMES)
        end,
        timeline = {
            TimeEvent(21 * FRAMES, function(inst)
                local r = inst._asc_mbearger
                if r and canContinue(inst, r) then
                    swipe(inst, r, true)
                end
            end),
            TimeEvent(24 * FRAMES, function(inst)
                local r = inst._asc_mbearger
                if r then
                    startPull(inst, r, 1)
                end
            end),
        },
        onupdate = pullUpdate,
        ontimeout = function(inst)
            local r = inst._asc_mbearger
            if not r then
                inst.sg:GoToState("idle")
            elseif r.wave and r.wave.pass == 1 and canContinue(inst, r) then
                inst.sg:GoToState(PULL_BACK)
            else
                recover(inst, r, "source_or_target")
            end
        end,
        onexit = exit,
    }),
    State({
        name = PULL_BACK,
        tags = { "busy", "attack", "jumping" },
        onenter = function(inst)
            local r = inst._asc_mbearger
            if not r or r.phase ~= "m2" or not r.wave then
                inst.sg:GoToState("idle")
                return
            end
            inst:SwitchToEightFaced()
            inst.AnimState:PlayAnimation("atk1a")
            inst.AnimState:SetDeltaTimeMultiplier(ARC_RATE)
            inst.AnimState:PushAnimation("atk1_pst", false)
            inst.sg:SetTimeout(53 * FRAMES)
        end,
        timeline = {
            TimeEvent(21 * FRAMES, function(inst)
                local r = inst._asc_mbearger
                if r and canContinue(inst, r) then
                    swipe(inst, r, false)
                end
            end),
            TimeEvent(25 * FRAMES, function(inst)
                local r = inst._asc_mbearger
                if r then
                    startPull(inst, r, 2)
                end
            end),
        },
        onupdate = pullUpdate,
        ontimeout = function(inst)
            local r = inst._asc_mbearger
            if not r then
                inst.sg:GoToState("idle")
            elseif not (canContinue(inst, r) and validGuard(r)) then
                recover(inst, r, "not_arrived")
            else
                r.phase = r.chain == "C1" and "m4" or "m6"
                inst.sg:GoToState(r.chain == "C1" and SHIELD or SHATTER)
            end
        end,
        onexit = exit,
    }),
    State({
        name = LEAP,
        tags = { "busy", "attack", "jumping" },
        onenter = function(inst)
            local r = inst._asc_mbearger
            if not (r and r.jump) then
                inst.sg:GoToState("idle")
                return
            end
            stop(inst)
            inst:SwitchToFourFaced()
            inst.Transform:SetRotation(r.yaw)
            inst.components.combat:StartAttack()
            inst.AnimState:PlayAnimation("ground_pound")
            inst.sg:SetTimeout(47 * FRAMES)
            local j = r.jump
            fx(r.marks, "mark", j.ex, j.ez, r.yaw, 0.78, 0, 1.3)
            for side = -1, 1, 2 do
                local px, pz = sidePoint(r, j.ex, j.ez, 0, 1.6 * side)
                if ground(px, pz) then
                    fx(r.marks, "mark", px, pz, r.yaw, 0.46, 0, 0.88)
                end
            end
            trace(inst, r, "land_lock", { x = j.ex, z = j.ez })
        end,
        onupdate = function(inst)
            local r = inst._asc_mbearger
            if not r or r.jump.lx then
                return
            end
            if not canContinue(inst, r) then
                recover(inst, r, "target_or_native")
                return
            end
            local _, y = inst.Transform:GetWorldPosition()
            r.jump.height = math.max(r.jump.height, y)
        end,
        timeline = {
            TimeEvent(7 * FRAMES, function(inst)
                local r = inst._asc_mbearger
                inst.SoundEmitter:PlaySound("dontstarve_DLC001/creatures/bearger/swhoosh")
                inst.Physics:SetMotorVelOverride(r.jump.distance / (15 * FRAMES), 5, 0)
            end),
            TimeEvent(14 * FRAMES, function(inst)
                local r = inst._asc_mbearger
                inst.Physics:SetMotorVelOverride(r.jump.distance / (15 * FRAMES), -6.5, 0)
            end),
            TimeEvent(22 * FRAMES, function(inst)
                pulse(inst, inst._asc_mbearger, 1)
            end),
            TimeEvent(33 * FRAMES, function(inst)
                pulse(inst, inst._asc_mbearger, 2)
            end),
        },
        ontimeout = function(inst)
            local r = inst._asc_mbearger
            if not r then
                inst.sg:GoToState("idle")
                return
            end
            if not canContinue(inst, r) then
                recover(inst, r, "target_or_native")
                return
            end
            inst:SetStandState("bi")
            if r.chain == "C2" and r.ridge and r.ridge:IsValid() then
                r.phase = "m5"
                inst.sg:GoToState(CHARGE)
            elseif r.chain == "C3" and lockArc(inst, r) then
                r.phase = "m2"
                inst.sg:GoToState(PULL)
            else
                recover(inst, r, "landing_source_lost")
            end
        end,
        onexit = exit,
    }),
    State({
        name = CHARGE,
        tags = { "busy", "attack", "jumping" },
        onenter = function(inst)
            local r = inst._asc_mbearger
            if not r then
                inst.sg:GoToState("idle")
                return
            end
            local x, _, z = inst.Transform:GetWorldPosition()
            local ex, ez = sidePoint(r, x, z, CHARGE_DISTANCE, 0)
            r.dash = { x = x, z = z, began = GetTime(), previous = 0 }
            inst:SwitchToFourFaced()
            if not clearSegment(x, z, ex, ez) then
                brake(inst, r, "charge_blocked")
                return
            end
            inst.AnimState:PlayAnimation("butt_pre_L")
            inst.AnimState:SetDeltaTimeMultiplier(1.36)
            inst.SoundEmitter:PlaySound(inst.sounds.attack)
            r.dash.preview = true
            for side = -1, 1, 2 do
                local sx, sz = sidePoint(r, x, z, 1, 1.2 * side)
                local tx, tz = sidePoint(r, x, z, CHARGE_DISTANCE + 1, 1.2 * side)
                if ground(sx, sz) and ground(tx, tz) then
                    groundLine(r.marks, sx, sz, tx, tz, 1.43)
                end
            end
            trace(inst, r, "charge_lock", { edge = "E03", x = x, z = z, ex = ex, ez = ez, ridge = r.ridge.GUID })
        end,
        onupdate = function(inst)
            local r = inst._asc_mbearger
            if not r then
                return
            end
            if r.dash.preview and not r.dash.launched and not r.dash.finish then
                local t = math.min(1, (GetTime() - r.dash.began) / (14 * FRAMES))
                inst.Transform:SetRotation(r.yaw + t * 180)
            end
            chargeUpdate(inst)
        end,
        timeline = {
            TimeEvent(19 * FRAMES, function(inst)
                local r = inst._asc_mbearger
                local d = r.dash
                if d.finish then
                    return
                end
                if not (canContinue(inst, r) and r.ridge:IsValid()) then
                    brake(inst, r, "ridge_lost")
                    return
                end
                inst.Transform:SetRotation(r.yaw + 180)
                inst.AnimState:SetDeltaTimeMultiplier(1)
                inst.AnimState:PlayAnimation("butt")
                if checkbit(inst.Physics:GetCollisionMask(), COLLISION.CHARACTERS) then
                    inst.Physics:ClearCollidesWith(COLLISION.CHARACTERS)
                    r.character_collision = true
                end
                inst.Physics:SetMotorVelOverride(-13.6, 0, 0)
                inst.SoundEmitter:PlaySound("dontstarve_DLC001/creatures/bearger/swhoosh")
                d.launched, d.moving = GetTime(), true
                inst.sg:SetTimeout(20 * FRAMES)
            end),
        },
        ontimeout = function(inst)
            local r = inst._asc_mbearger
            if not r then
                inst.sg:GoToState("idle")
            elseif r.dash.moving then
                brake(inst, r, "ridge_not_crossed")
            else
                recover(inst, r, r.dash.finish or "ridge_not_crossed")
            end
        end,
        onexit = exit,
    }),
    State({
        name = SHIELD,
        tags = { "busy", "attack", "jumping" },
        onenter = function(inst)
            local r = inst._asc_mbearger
            if not r then
                inst.sg:GoToState("idle")
                return
            end
            if not validGuard(r) then
                recover(inst, r, "no_guard")
                return
            end
            beginFace(inst, r, true)
            inst.sg:SetTimeout(42 * FRAMES)
        end,
        onupdate = faceUpdate,
        timeline = {
            TimeEvent(21 * FRAMES, function(inst)
                releaseFace(inst, inst._asc_mbearger, true)
            end),
        },
        ontimeout = function(inst)
            recover(inst, inst._asc_mbearger, "complete")
        end,
        onexit = exit,
    }),
    State({
        name = SHATTER,
        tags = { "busy", "attack", "jumping" },
        onenter = function(inst)
            local r = inst._asc_mbearger
            if not r then
                inst.sg:GoToState("idle")
                return
            end
            if not validGuard(r) then
                recover(inst, r, "no_guard")
                return
            end
            beginFace(inst, r, false)
            inst.sg:SetTimeout(39 * FRAMES)
        end,
        onupdate = faceUpdate,
        timeline = {
            TimeEvent(25 * FRAMES, function(inst)
                releaseFace(inst, inst._asc_mbearger, false)
            end),
        },
        ontimeout = function(inst)
            recover(inst, inst._asc_mbearger, "complete")
        end,
        onexit = exit,
    }),
    State({
        name = RECOVER,
        tags = { "busy", "jumping", "caninterrupt" },
        onenter = function(inst)
            local r = inst._asc_mbearger
            if not r then
                inst.sg:GoToState("idle")
                return
            end
            stop(inst)
            r.phase, r.rest_at = "recover", GetTime()
            inst:SwitchToFourFaced()
            inst:SetStandState("bi")
            inst.AnimState:PlayAnimation("standing_idle", true)
            inst.sg:SetTimeout(REST)
            trace(
                inst,
                r,
                "recover",
                { reason = r.finish_reason, attackable = inst.components.combat:CanBeAttacked(r.target) }
            )
        end,
        ontimeout = function(inst)
            inst.sg:GoToState("idle")
        end,
        onexit = function(inst, nextstate)
            local r = inst._asc_mbearger
            if r and nextstate ~= "idle" then
                r.finish_reason = "native_interrupt"
            end
            exit(inst, nextstate)
        end,
    }),
}

return M
