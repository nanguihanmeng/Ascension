local M = {}
local PREFIX = "asc_mbearger_m7_"
local CAST, REST = PREFIX .. "cast", PREFIX .. "recover"
local TRAVEL, RECOVERY = 2.25, 5.10
local RADIUS, CORRIDOR, WIDTH = 25, 4.60, 1.22
local PULSES = { { 8.15, 5.6, 470 }, { 9.25, 10.0, 550 }, { 10.35, 14.4, 660 } }
local COLLAPSE_RADIUS = 2.85
local EXCLUDE = { "INLIMBO", "FX", "playerghost", "lunar_aligned" }

local function trace(inst, r, event, data)
    if not M.trace then
        return
    end
    data = data or {}
    data.event, data.boss, data.round = event, inst.GUID, r.id
    data.t, data.phase = GetTime(), r.phase
    print("[ASC_MBEARGER_M7] " .. json.encode(data))
    inst:PushEvent("asc_mbearger_m7_event", data)
end

local function alive(ent)
    return ent
        and ent:IsValid()
        and not ent:HasTag("playerghost")
        and ent.components.health
        and not ent.components.health:IsDead()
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

local function clearResources(r)
    for _, obj in ipairs(r.fx) do
        remove(obj)
    end
    r.fx = {}
end

local function point(r, forward, side)
    return r.x + r.u * forward - r.v * side, r.z + r.v * forward + r.u * side
end

local function ground(x, z)
    local map = TheWorld.Map
    local p = Vector3(x, 0, z)
    return map:IsAboveGroundAtPoint(x, 0, z)
        and map:IsPassableAtPoint(x, 0, z)
        and not map:IsPointNearHole(p)
        and not map:IsGroundTargetBlocked(p, 0.14)
end

local function clearSegment(x, z, nx, nz)
    return ground(nx, nz)
        and TheWorld.Pathfinder:IsClear(x, 0, z, nx, 0, nz, { ignorecreep = true, ignorewalls = false })
end

local function fx(r, kind, x, z, yaw, scale, height, bright)
    local obj = SpawnPrefab(PREFIX .. kind)
    obj.Transform:SetPosition(x, height or 0, z)
    obj.Transform:SetRotation(yaw)
    obj.Transform:SetScale(scale, scale, scale)
    obj.AnimState:SetMultColour(kind == "terminal" and 0.80 or 0.66, 0.96, 1, kind == "dust" and 0.66 or 1)
    obj.AnimState:SetAddColour(0.08 * bright, 0.26 * bright, 0.44 * bright, 0)
    r.fx[#r.fx + 1] = obj
    return obj
end

local function line(r, kind, x, z, nx, nz, bright)
    local dx, dz = nx - x, nz - z
    local yaw = math.atan2(-dz, dx) / DEGREES
    local obj = fx(r, kind, x, z, yaw, 1, 0.02, bright)
    obj.Transform:SetScale(0.28 * math.sqrt(dx * dx + dz * dz), 0.95, 0.84)
    return obj
end

local function particles(r, x, z, yaw, scale)
    fx(r, "burst", x, z, yaw, scale, 0, 1.4)
    fx(r, "rubble", x, z, yaw, scale * 0.9, 0.08, 1.15)
end

local function hit(inst, r, key, x, z, radius, raw, predicate)
    local seen = r.hits[key]
    if not seen then
        seen = { count = 0 }
        r.hits[key] = seen
    end
    if seen.count >= 12 then
        return
    end
    for _, ent in ipairs(TheSim:FindEntities(x, 0, z, radius, { "_combat", "player" }, EXCLUDE)) do
        if inst._asc_mbearger_m7 ~= r then
            return
        end
        if ent ~= inst and not seen[ent.GUID] and alive(ent) and inst.components.combat:CanTarget(ent) then
            local tx, _, tz = ent.Transform:GetWorldPosition()
            if TheWorld.Map:IsAboveGroundAtPoint(tx, 0, tz) and predicate(tx, tz) then
                seen[ent.GUID], seen.count = true, seen.count + 1
                local hp = ent.components.health.currenthealth
                ent.components.combat:GetAttacked(inst, raw)
                trace(inst, r, "hit", {
                    kind = key,
                    target = ent.GUID,
                    damage = raw,
                    health_loss = hp - ent.components.health.currenthealth,
                    x = tx,
                    z = tz,
                    hp_before = hp,
                    hp_after = ent.components.health.currenthealth,
                })
                if seen.count >= 12 then
                    break
                end
            end
        end
    end
end

local function projection(r, x, z)
    local dx, dz = x - r.x, z - r.z
    return dx * r.u + dz * r.v, -dx * r.v + dz * r.u
end

local function clearList(list)
    for _, obj in ipairs(list) do
        remove(obj)
    end
end

local function blockSleep() end

local function releaseProtection(inst, r)
    local health, sleeper = inst.components.health, inst.components.sleeper
    if r.protected then
        if health and health.minhealth == 1 then
            health:SetMinHealth(r.floor)
        end
        if sleeper and rawget(sleeper, "GoToSleep") == blockSleep then
            sleeper.GoToSleep = r.sleep
        end
        inst:RemoveEventCallback("pre_health_setval", r.prehealth)
        inst:RemoveEventCallback("minhealth", r.minhealth)
        r.protected = false
    end
end

function M.Clear(inst, reason)
    local r = inst._asc_mbearger_m7
    if not r then
        return
    end
    inst._asc_mbearger_m7 = nil
    inst._asc_mbearger_native_due = reason ~= "removed" and reason ~= "dead" and true or nil
    clearResources(r)
    releaseProtection(inst, r)
    if reason ~= "removed" then
        stop(inst)
        inst.AnimState:SetDeltaTimeMultiplier(1)
    end
    trace(inst, r, "finish", { reason = reason, resources = 0, recovery = r.rest_at and GetTime() - r.rest_at or 0 })
end

function M.Sleep(inst)
    if inst._asc_mbearger_m7 then
        M.Clear(inst, "entity_inactive")
        if alive(inst) then
            inst.sg:GoToState("idle")
        end
    end
end

local function protect(inst, r)
    local health, sleeper = inst.components.health, inst.components.sleeper
    r.floor, r.sleep = health.minhealth, sleeper and rawget(sleeper, "GoToSleep")
    r.prehealth = function(_, data)
        r.lethal_pending = data.old_health > 0 and data.val <= 0
    end
    r.minhealth = function(_, data)
        if not r.death and r.lethal_pending then
            r.death = { cause = data.cause, afflicter = data.afflicter }
            trace(
                inst,
                r,
                "deferred_death",
                { hp = health.currenthealth, source = data.afflicter and data.afflicter.GUID }
            )
        end
    end
    inst:ListenForEvent("pre_health_setval", r.prehealth)
    inst:ListenForEvent("minhealth", r.minhealth)
    health:SetMinHealth(1)
    if sleeper then
        sleeper.GoToSleep = blockSleep
    end
    r.protected = true
end

local function dangerEnd(inst, r)
    stop(inst)
    clearResources(r)
    releaseProtection(inst, r)
    trace(inst, r, "danger_end", { resources = 0, deferred = r.death ~= nil })
    if r.death then
        local health, loss = inst.components.health, r.death
        M.Clear(inst, "deferred_death")
        health:SetVal(0, loss.cause, loss.afflicter and loss.afflicter:IsValid() and loss.afflicter or nil)
    else
        inst.sg:GoToState(REST)
    end
end

local phaseCue = {
    { 4.3, 2.4, 1, 0.56, 0.03 },
    { 7.2, 2.45, 0.15, 1, 0.09 },
    { 8.4, CORRIDOR, 0.90, 0.19, 1 },
    { 12.0, CORRIDOR, 0.11, 0.95, 1 },
}
local function cue(inst, r, n)
    clearList(r.cues)
    r.cues = {}
    local data = phaseCue[n]
    for i = 0, 1 do
        local x, z = point(r, data[1] + i * 2.0, data[2])
        local ring = fx(r, "sign", x, z, r.yaw, 1.37, 0.04, 0)
        ring.AnimState:SetMultColour(data[3], data[4], data[5], 1)
        ring.AnimState:SetAddColour(data[3] * 0.32, data[4] * 0.32, data[5] * 0.32, 0)
        r.cues[#r.cues + 1] = ring
    end
    trace(inst, r, "phase", { n = n })
end

local function breakBranch(inst, r, b, reason)
    if b.loss then
        return
    end
    b.loss = reason
    remove(b.front)
    remove(b.crest)
    remove(b.warning)
    if b.boundaries then
        clearList(b.boundaries)
    end
    remove(b.shell)
    trace(inst, r, "loss", { branch = b.id, reason = reason, expected_final_extra = b.id })
end

local function launch(inst, r, b, x, z)
    if b.loss then
        return
    end
    b.sx, b.sz = x, z
    b.start, b.progress, b.segment = GetTime(), 0, 1
    b.front = fx(r, "front", x, z, r.yaw, 1.55, 0.03, 1.8)
    b.crest = fx(r, "crest", x, z, r.yaw, 1.22, 0.09, 1.45)
    inst.SoundEmitter:PlaySound("turnoftides/common/together/moon_fissure/crack_open")
    trace(inst, r, "launch", { branch = b.id, x = x, z = z, tx = b.tx, tz = b.tz })
end

local function advance(inst, r, b, now)
    if not b.start or b.loss or b.reached then
        return
    end
    local t = math.min(1, (now - b.start) / TRAVEL)
    if t <= b.progress then
        return
    end
    if not b.front:IsValid() or not b.shell:IsValid() then
        breakBranch(inst, r, b, "cast_resource_lost")
        return
    end
    local px, _, pz = b.front.Transform:GetWorldPosition()
    local dx, dz = b.tx - b.sx, b.tz - b.sz
    local x, z = b.sx + t * dx, b.sz + t * dz
    if not clearSegment(px, pz, x, z) then
        breakBranch(inst, r, b, "blocked")
        return
    end
    b.front.Transform:SetPosition(x, 0.03, z)
    b.crest.Transform:SetPosition(x, 0.09, z)
    local hx, _, hz = b.front.Transform:GetWorldPosition()
    if (hx - x) ^ 2 + (hz - z) ^ 2 > 0.07 ^ 2 then
        breakBranch(inst, r, b, "not_arrived")
        return
    end
    local mx, mz = hx - px, hz - pz
    local length = mx * mx + mz * mz
    if length > 0.0001 then
        hit(inst, r, "ray" .. b.id, hx, hz, math.sqrt(length) + 0.90, b.id == 1 and 130 or 115, function(tx, tz)
            local a = math.max(0, math.min(1, ((tx - px) * mx + (tz - pz) * mz) / length))
            return (tx - px - a * mx) ^ 2 + (tz - pz - a * mz) ^ 2 <= 0.86 ^ 2
        end)
    end
    if inst._asc_mbearger_m7 ~= r then
        return
    end
    if b.segment <= 7 and t >= b.segment / 7 then
        line(r, "scar", px, pz, hx + dx * 0.09, hz + dz * 0.09, 1.38)
        if b.segment % 2 == 1 then
            particles(r, hx, hz, r.yaw, 0.61)
        end
        b.segment = b.segment + 1
    end
    b.progress = t
    if b.fracture and t >= b.fracture then
        fx(r, "shellbreak", hx, hz, r.yaw, 1.22, 0.14, 1.25)
        particles(r, hx, hz, r.yaw, 1.10)
        breakBranch(inst, r, b, "support_fracture")
    elseif t == 1 then
        b.reached = true
        remove(b.front)
        remove(b.crest)
        trace(inst, r, "arrive", { branch = b.id, x = hx, z = hz, terminal = b.shell.GUID })
    end
end

local function moveFoot(inst, r, which)
    local foot = r.feet[which]
    local x, _, z = inst.Transform:GetWorldPosition()
    if not clearSegment(x, z, foot.x, foot.z) then
        return
    end
    local dx, dz = foot.x - x, foot.z - z
    local distance = math.sqrt(dx * dx + dz * dz)
    if distance > 0.04 then
        inst.Transform:SetRotation(math.atan2(-dz, dx) / DEGREES)
        inst.Physics:SetMotorVelOverride(distance / (11 * FRAMES), 0, 0)
    end
end

local function stomp(inst, r, which)
    local x, y, z = inst.Transform:GetWorldPosition()
    local foot = r.feet[which]
    stop(inst)
    inst:SetStandState("quad")
    if y > 0.28 or not foot.entity:IsValid() or not ground(x, z) or (foot.x - x) ^ 2 + (foot.z - z) ^ 2 > 0.48 ^ 2 then
        for _, b in ipairs(r.branches) do
            if b.foot == which then
                breakBranch(inst, r, b, "foot_missed")
            end
        end
        return
    end
    foot.sx, foot.sz = x, z
    trace(inst, r, "step", { ridge = foot.entity.GUID, x = x, z = z, foot = which })
    remove(foot.entity)
    inst.SoundEmitter:PlaySound("dontstarve_DLC001/creatures/bearger/groundpound")
    ShakeAllCameras(CAMERASHAKE.VERTICAL, 0.36, 0.025, 0.55, inst, 24)
    fx(r, "dust", x, z, r.yaw, 1.32, 0, 1.1)
    particles(r, x, z, r.yaw, 0.86)
    hit(inst, r, "step" .. which, x, z, 3.12, which == 1 and 160 or 125, function(tx, tz)
        return (tx - x) ^ 2 + (tz - z) ^ 2 <= 3.10 ^ 2
    end)
end

local function launchFoot(inst, r, which)
    if inst._asc_mbearger_m7 ~= r then
        return
    end
    local foot = r.feet[which]
    if foot.sx then
        for _, b in ipairs(r.branches) do
            if b.foot == which then
                launch(inst, r, b, foot.sx, foot.sz)
            end
        end
    end
end

local function warning(inst, r, b)
    if not b.reached or b.loss or not b.shell:IsValid() then
        return
    end
    local ax, az = point(r, 2.35, b.side)
    local bx, bz = point(r, b.limit, b.side)
    b.warning = line(r, "hint", ax, az, bx, bz, 1.65)
    b.boundaries = {}
    for _, s in ipairs({ b.side - COLLAPSE_RADIUS, math.min(b.side + COLLAPSE_RADIUS, CORRIDOR - WIDTH) }) do
        local x, z = point(r, 2.35, s)
        local nx, nz = point(r, b.limit, s)
        b.boundaries[#b.boundaries + 1] = line(r, "hint", x, z, nx, nz, 1.1)
    end
    b.shell.AnimState:SetAddColour(0.25, 0.60, 0.63, 0)
    trace(inst, r, "warn", { branch = b.id, x = b.tx, z = b.tz })
end

local function collapse(inst, r, b)
    if not b.warning or b.loss then
        return
    end
    if not b.shell:IsValid() or not ground(b.tx, b.tz) then
        breakBranch(inst, r, b, "shell_support_lost")
        return
    end
    b.collapsed = true
    remove(b.warning)
    clearList(b.boundaries)
    remove(b.shell)
    trace(inst, r, "collapse", { branch = b.id, x = b.tx, z = b.tz })
    inst.SoundEmitter:PlaySound("dontstarve_DLC001/common/iceboulder_smash")
    for f = 2.7, b.limit, 0.9 do
        local x, z = point(r, f, b.side)
        if ground(x, z) then
            fx(r, "groundbreak", x, z, r.yaw, 0.93, 0, 1.16)
            particles(r, x, z, r.yaw, 0.89)
        end
    end
    hit(inst, r, "collapse" .. b.id, r.x, r.z, b.limit + 4, 190, function(x, z)
        local f, s = projection(r, x, z)
        return f >= 2.35 and f <= b.limit and math.abs(s - b.side) <= COLLAPSE_RADIUS and math.abs(s - CORRIDOR) > WIDTH
    end)
end

local function safe(f, s, rear)
    return f >= rear and math.abs(s - CORRIDOR) <= WIDTH
end

local function inside(r, x, z, rear)
    local f, s = projection(r, x, z)
    return f * f + s * s <= RADIUS * RADIUS and not safe(f, s, rear)
end

local STRATA = { -21.5, -16.4, -11.9, -7.4, -3.3, 0.7, 7.8, 11.9, 16.1, 21.1 }

local function seam(r, f, s, nf, ns, width, red, green, blue)
    local x, z = point(r, f, s)
    local nx, nz = point(r, nf, ns)
    local strip = line(r, "hint", x, z, nx, nz, 0)
    local length = math.sqrt((nx - x) ^ 2 + (nz - z) ^ 2)
    strip.Transform:SetScale(length * 0.28, 1, width)
    strip.AnimState:SetMultColour(red, green, blue, 1)
    strip.AnimState:SetAddColour(red * 0.55, green * 0.55, blue * 0.55, 0)
    return strip
end

local function finalPreview(inst, r, rear, first)
    remove(r.rear_line)
    r.rear_line = seam(r, rear, CORRIDOR - WIDTH, rear, CORRIDOR + WIDTH, 1.27, 1, 0.63, 0.18)
    if not first then
        return
    end
    for _, s in ipairs({ CORRIDOR - WIDTH, CORRIDOR + WIDTH }) do
        for f = 4.2, RADIUS - 0.1, 2.8 do
            seam(r, f, s, f + 2.8, s, 0.76, 0.34, 1, 1)
        end
    end
    for i = 0, 23 do
        local a, b = i * math.pi / 12, (i + 1) * math.pi / 12
        local f, s = RADIUS * math.cos(a), RADIUS * math.sin(a)
        local nf, ns = RADIUS * math.cos(b), RADIUS * math.sin(b)
        local x, z = point(r, f, s)
        local nx, nz = point(r, nf, ns)
        if
            (f < 5.6 or nf < 5.6 or math.max(s, ns) < CORRIDOR - WIDTH or math.min(s, ns) > CORRIDOR + WIDTH)
            and ground(x, z)
            and ground(nx, nz)
        then
            local rim = seam(r, f, s, nf, ns, 1.03, 0.31, 0.63, 0.87)
            rim.AnimState:SetMultColour(0.33, 0.58, 0.82, 0.74)
        end
    end
    for i, s in ipairs(STRATA) do
        local limit = math.sqrt(RADIUS * RADIUS - s * s) - 0.7
        for f = -limit, limit - 2, 4.6 do
            local x, z = point(r, f, s)
            local nextSide = s + 0.58 * math.sin(f * 0.47 + i)
            local nx, nz = point(r, math.min(f + 4.6, limit), nextSide)
            if ground(x, z) and ground(nx, nz) then
                local scar = line(r, "hint", x, z, nx, nz, 0.35)
                scar.AnimState:SetMultColour(0.21, 0.44, 0.60, 0.84)
            end
        end
        if i % 2 == 0 then
            local x, z = point(r, limit * 0.5, s)
            if ground(x, z) then
                local plate = fx(r, "frost", x, z, r.yaw, 2.10, 0, 0.15)
                plate.AnimState:SetMultColour(0.35, 0.62, 0.82, 0.61)
            end
        end
    end
end

local discharge = {
    { 0.40, 0.79, 1, 0.48, 1.11, 0.17 },
    { 0.77, 0.52, 1, 0.57, 1.65, 0.58 },
    { 0.72, 0.97, 1, 0.76, 2.48, 0.94 },
}

local function releaseLayers(r, index, rear)
    local light = discharge[index]
    for i, s in ipairs(STRATA) do
        local limit = math.sqrt(RADIUS * RADIUS - s * s) - 0.85
        local slope = index == 2 and (i % 2 == 0 and 0.97 or -0.97) or 0.37
        local offset = (index - 1) * 1.27
        for f = -limit + offset, limit - 0.85, 4.15 do
            local x, z = point(r, f, s)
            local nextSide = s + slope * math.sin(f * 0.51 + i)
            local nx, nz = point(r, math.min(f + 4.15, limit), nextSide)
            if ground(x, z) and ground(nx, nz) and inside(r, x, z, rear) then
                local fault = line(r, "fault", x, z, nx, nz, 2.3)
                fault.AnimState:SetMultColour(light[1], light[2], light[3], 1)
                fault.AnimState:SetAddColour(light[1] * 0.54, light[2] * 0.60, 0.8, 0)
            end
        end
        -- Give each beat one rupture per ground stratum. Keep upright effects away from the seam.
        local f = limit * light[6]
        local x, z = point(r, f, s)
        if ground(x, z) then
            fx(r, "sink", x, z, r.yaw, light[5], 0, 1.4)
            fx(r, "groundbreak", x, z, r.yaw + 19 * (i % 2), light[5], 0, 1.9)
            local farFromLane = math.abs(s - CORRIDOR) > WIDTH + 3.35
            if index == 1 or not farFromLane then
                fx(r, "surge", x, z, r.yaw, light[5] * 0.88, 0.04, 2.4)
            elseif index == 2 then
                fx(r, "calving", x, z, r.yaw + 26 * (i % 3), light[5], 0, 1.35)
                fx(r, "shellbreak", x, z, r.yaw, light[5] * 0.81, 0.28, 2.5)
            else
                fx(r, "avalanche", x, z, r.yaw, light[5], 0, 1.65)
                fx(r, "plume", x, z, r.yaw, light[5] * 0.83, 0, 1.2)
                if i % 2 == 1 then
                    fx(r, "snow", x, z, r.yaw, light[5] * 0.79, 0.46, 1.05)
                end
            end
        end
    end
end

local function finalPulse(inst, r, index)
    local pulse = PULSES[index]
    local rear, damage = pulse[2], pulse[3]
    local extras = {}
    for _, b in ipairs(r.branches) do
        if b.collapsed and not b.loss then
            extras[#extras + 1] = b.id
        end
    end
    trace(inst, r, "final", {
        pulse = index,
        radius = RADIUS,
        rear = rear,
        gap = CORRIDOR,
        half_width = WIDTH,
        x = r.x,
        z = r.z,
        yaw = r.yaw,
        extras = extras,
    })
    inst.SoundEmitter:PlaySound(
        index == 1 and "turnoftides/common/together/moon_fissure/crack_open"
            or index == 2 and "dontstarve_DLC001/common/iceboulder_smash"
            or "rifts3/mutated_bearger/buttslam"
    )
    if index ~= 2 then
        inst.SoundEmitter:PlaySound("dontstarve_DLC001/creatures/bearger/groundpound")
    end
    ShakeAllCameras(CAMERASHAKE.VERTICAL, discharge[index][4], 0.024, discharge[index][5], inst, 34)
    releaseLayers(r, index, rear)
    hit(inst, r, "final" .. index, r.x, r.z, RADIUS, damage, function(x, z)
        return inside(r, x, z, rear)
    end)
    if inst._asc_mbearger_m7 ~= r or index ~= 2 then
        return
    end
    for _, b in ipairs(r.branches) do
        if b.collapsed and not b.loss then
            trace(inst, r, "extra", { branch = b.id, far = 22.4, side = b.side })
            for f = 17.6, 22.4, 1.55 do
                local x, z = point(r, f, b.side)
                if ground(x, z) then
                    fx(r, "groundbreak", x, z, r.yaw, 1.05, 0, 1.4)
                    particles(r, x, z, r.yaw, 1.12)
                end
            end
            hit(inst, r, "extra" .. b.id, r.x, r.z, 23, 155, function(x, z)
                local f, s = projection(r, x, z)
                return f >= 17.5 and f <= 22.4 and math.abs(s - b.side) <= 1.04 and not safe(f, s, rear)
            end)
        end
    end
end

local function farRoute(r)
    for _, s in ipairs({ CORRIDOR - 0.92, CORRIDOR, CORRIDOR + 0.92 }) do
        local x, z = point(r, 4, s)
        if not ground(x, z) then
            return false
        end
        for f = 5.3, RADIUS + 1.3, 1.3 do
            local nx, nz = point(r, f, s)
            if not clearSegment(x, z, nx, nz) then
                return false
            end
            x, z = nx, nz
        end
    end
    return true
end

function M.TryStart(inst, target)
    if
        inst.prefab ~= "mutatedbearger"
        or inst._asc_mbearger_m7_used
        or inst._asc_mbearger
        or inst._asc_mbearger_native_due
        or not inst._asc_mbearger_normal_completed
        or not alive(inst)
        or inst.components.health.minhealth ~= 0
        or inst.components.health:GetPercent() > 0.65
        or not inst:IsStandState("bi")
        or inst.sg.mem.dostagger
        or inst.components.timer:TimerExists("stagger")
        or inst.sg:HasAnyStateTag("busy", "running", "staggered")
        or not inst.sg:HasStateTag("idle") and not inst.sg:HasStateTag("moving") and inst.sg.currentstate.name ~= "bi"
        or not alive(target)
        or not target:HasTag("player")
        or not target:IsOnValidGround()
        or inst.components.combat.target ~= target
        or not inst.components.combat:CanTarget(target)
    then
        return false
    end
    local x, _, z = inst.Transform:GetWorldPosition()
    local tx, _, tz = target.Transform:GetWorldPosition()
    local distance = math.sqrt((tx - x) ^ 2 + (tz - z) ^ 2)
    if distance < 3 or distance > 6 then
        return false
    end
    local yaw = inst:GetAngleToPoint(tx, 0, tz)
    local r = {
        id = (inst._asc_mbearger_id or 0) + 1,
        x = x,
        z = z,
        target = target,
        yaw = yaw,
        u = math.cos(yaw * DEGREES),
        v = -math.sin(yaw * DEGREES),
        fx = {},
        hits = {},
        cues = {},
        phase = 1,
    }
    local foot = math.min(1.82, distance - 2.12)
    local fx1, fz1 = point(r, foot, 0)
    local fx2, fz2 = point(r, foot, -0.86)
    if
        not ground(x, z)
        or not clearSegment(x, z, fx1, fz1)
        or not clearSegment(fx1, fz1, fx2, fz2)
        or not farRoute(r)
    then
        return false
    end
    r.feet = { { x = fx1, z = fz1 }, { x = fx2, z = fz2 } }
    r.branches = {
        { id = 1, foot = 1, forward = 7.20, side = 0.95, limit = 9.7 },
        { id = 2, foot = 1, forward = 10.7, side = 3.2, fracture = 0.62 },
        { id = 3, foot = 2, forward = 8.75, side = -1.9, limit = 9.4 },
    }
    for _, b in ipairs(r.branches) do
        b.tx, b.tz = point(r, b.forward, b.side)
    end
    inst._asc_mbearger_m7, inst._asc_mbearger_id, inst._asc_mbearger_m7_used = r, r.id, true
    trace(inst, r, "begin", { source = "native_doattack", target = target.GUID, x = x, z = z, yaw = yaw })
    inst.sg:GoToState(CAST)
    return true
end

local function at(frames, fn)
    return TimeEvent(frames * FRAMES, function(inst)
        local r = inst._asc_mbearger_m7
        if r then
            fn(inst, r)
        end
    end)
end

M.states = {
    State({
        name = CAST,
        tags = { "busy", "attack", "jumping", "nointerrupt", "nofreeze", "nosleep", "noelectrocute" },
        onenter = function(inst)
            local r = inst._asc_mbearger_m7
            stop(inst)
            protect(inst, r)
            inst:SwitchToFourFaced()
            inst.Transform:SetRotation(r.yaw)
            inst.AnimState:PlayAnimation("ground_pound")
            inst.AnimState:PushAnimation("idle_loop", true)
            inst.components.combat:StartAttack()
            for _, f in ipairs(r.feet) do
                f.entity = fx(r, "ridge", f.x, f.z, r.yaw + 90, 0.78, 0, 1.08)
            end
            for _, b in ipairs(r.branches) do
                if ground(b.tx, b.tz) then
                    b.shell = fx(r, "terminal", b.tx, b.tz, r.yaw, 0.89, 0, 0.65)
                else
                    breakBranch(inst, r, b, "terminal_ground")
                end
            end
            cue(inst, r, 1)
            inst.sg:SetTimeout(12.1)
        end,
        timeline = {
            at(9, function(i, r)
                moveFoot(i, r, 1)
            end),
            at(20, function(i, r)
                stomp(i, r, 1)
            end),
            at(42, function(i, r)
                r.phase = 2
                cue(i, r, 2)
                i.AnimState:PlayAnimation("to_bi")
                i:SetStandState("bi")
            end),
            at(58, function(i)
                i.AnimState:PlayAnimation("ground_pound")
                i.AnimState:PushAnimation("idle_loop", true)
            end),
            at(61, function(i, r)
                launchFoot(i, r, 1)
            end),
            at(67, function(i, r)
                moveFoot(i, r, 2)
            end),
            at(78, function(i, r)
                stomp(i, r, 2)
                launchFoot(i, r, 2)
            end),
            at(149, function(i, r)
                r.phase = 3
                cue(i, r, 3)
                i.Transform:SetRotation(r.yaw + 32)
                i.AnimState:PlayAnimation("standing_idle", true)
                warning(i, r, r.branches[1])
            end),
            at(166, function(i, r)
                warning(i, r, r.branches[3])
            end),
            at(182, function(i, r)
                collapse(i, r, r.branches[1])
            end),
            at(199, function(i, r)
                collapse(i, r, r.branches[3])
            end),
            at(209, function(i, r)
                r.phase = 4
                cue(i, r, 4)
                i.Transform:SetRotation(r.yaw)
                i.AnimState:PlayAnimation("to_bi")
                finalPreview(i, r, PULSES[1][2], true)
            end),
            at(224, function(i)
                i.AnimState:PlayAnimation("ground_pound")
                i.AnimState:PushAnimation("idle_loop", true)
            end),
            at(245, function(i, r)
                finalPulse(i, r, 1)
                i:SetStandState("quad")
            end),
            at(260, function(i, r)
                finalPreview(i, r, PULSES[2][2], false)
                i:SetStandState("bi")
                i.Transform:SetRotation(r.yaw + 33)
                i.AnimState:SetDeltaTimeMultiplier(1.12)
                i.AnimState:PlayAnimation("ground_pound")
            end),
            at(278, function(i, r)
                finalPulse(i, r, 2)
                i:SetStandState("quad")
            end),
            at(284, function(i, r)
                i:SetStandState("bi")
                i.Transform:SetRotation(r.yaw + 180)
                i.AnimState:SetDeltaTimeMultiplier(1.68)
                i.AnimState:PlayAnimation("butt_pre_L")
            end),
            at(293, function(i, r)
                finalPreview(i, r, PULSES[3][2], false)
            end),
            at(303, function(i)
                i.AnimState:SetDeltaTimeMultiplier(1)
                i.AnimState:PlayAnimation("butt")
                i.AnimState:PushAnimation("butt_pst", false)
            end),
            at(311, function(i, r)
                finalPulse(i, r, 3)
            end),
            at(343, dangerEnd),
        },
        onupdate = function(inst)
            local r = inst._asc_mbearger_m7
            if not r or r.phase ~= 2 then
                return
            end
            local now = GetTime()
            if now < (r.next_update or 0) then
                return
            end
            r.next_update = now + 2 * FRAMES - 0.00001
            for _, b in ipairs(r.branches) do
                if inst._asc_mbearger_m7 ~= r then
                    return
                end
                advance(inst, r, b, now)
            end
        end,
        ontimeout = function(inst)
            local r = inst._asc_mbearger_m7
            if r then
                dangerEnd(inst, r)
            end
        end,
        onexit = function(inst, nextstate)
            if nextstate ~= REST and inst._asc_mbearger_m7 then
                M.Clear(inst, "native_interrupt")
            end
        end,
    }),
    State({
        name = REST,
        tags = { "busy", "jumping", "caninterrupt" },
        onenter = function(inst)
            local r = inst._asc_mbearger_m7
            r.phase, r.rest_at = "recover", GetTime()
            inst:SetStandState("quad")
            inst.AnimState:PlayAnimation("idle_loop", true)
            trace(
                inst,
                r,
                "recover",
                { reason = "complete", attackable = inst.components.combat:CanBeAttacked(r.target) }
            )
            inst.sg:SetTimeout(RECOVERY)
        end,
        ontimeout = function(inst)
            inst.sg:GoToState("idle")
        end,
        onexit = function(inst, nextstate)
            M.Clear(inst, nextstate == "idle" and "complete" or "native_interrupt")
        end,
    }),
}

return M
