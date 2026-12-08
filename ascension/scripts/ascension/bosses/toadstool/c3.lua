-- One genuine side wall and one committed, collision-checked body step.
local G = rawget(_G, "GLOBAL") or _G
local geometry = require("ascension.bosses.toadstool.geometry")
local redirect = require("ascension.bosses.toadstool.c3_redirect")
local counter = require("ascension.bosses.toadstool.dark_counter")
local M = {}
local function valid(v)
    return v and v:IsValid()
end
local function living(v)
    return valid(v) and v.components.health and not v.components.health:IsDead()
end
local function point(v)
    local x, _, z = v.Transform:GetWorldPosition()
    return x, z
end
local function clip(c, name)
    return "asc_ts_" .. name .. (c.c3.side == 1 and "_l" or "_r")
end
local function owned(c)
    local q = c.c3
    local r = q and q.wall
    return r
        and r.owner == c.inst
        and r.cast == c.cast
        and living(r.entity)
        and r.entity._asc_ts_owner == c.inst
        and r.entity._asc_ts_cast == c.cast
        and r.entity._asc_ts_controller == c
end
local function retire(c, reason)
    counter.clear(c)
    redirect.clear(c)
    local q = c.c3
    local r = q and q.wall
    if not r or q.retiring then
        return
    end
    q.retiring = true
    r.active = false
    if living(r.entity) and r.entity._asc_ts_owner == c.inst and r.entity._asc_ts_cast == c.cast then
        r.entity:Remove()
    end
    c:Trace("M6-wall-ended", { resource = r.entity.GUID, reason = reason })
end
function M.path(c, ax, az, bx, bz)
    -- Native collision callbacks destroy workables, including native sprouts.
    -- Check the actual giant footprint before motor motion; never disable it.
    local radius = c.inst:GetPhysicsRadius(0)
    local d = geometry.distance(ax, az, bx, bz)
    for k = 0, math.max(1, math.ceil(d / 0.25)) do
        local u = k / math.max(1, math.ceil(d / 0.25))
        local x, z = ax + (bx - ax) * u, az + (bz - az) * u
        for j = 0, 8 do
            local a = j * math.pi / 4
            local r = j == 8 and 0 or radius
            local px, pz = x + math.cos(a) * r, z + math.sin(a) * r
            if
                not G.TheWorld.Map:IsPassableAtPoint(px, 0, pz) or G.TheWorld.Map:IsPointNearHole(G.Vector3(px, 0, pz))
            then
                return false, "map-footprint"
            end
        end
        for _, v in ipairs(G.TheSim:FindEntities(x, 0, z, radius + 4, nil, { "INLIMBO", "FX", "playerghost" })) do
            if
                v ~= c.inst
                and valid(v)
                and not v:HasTag("player")
                and not v:HasTag("asc_ts_resource")
                and v.Physics
                and v.Physics:IsActive()
            then
                local mask = v.Physics:GetCollisionMask()
                local vx, vz = point(v)
                if
                    (G.checkbit(mask, G.COLLISION.CHARACTERS) or G.checkbit(mask, G.COLLISION.GIANTS))
                    and geometry.distance(x, z, vx, vz) < radius + v:GetPhysicsRadius(0) + 0.15
                then
                    return false, "entity-footprint", v
                end
            end
        end
    end
    return true
end
local function hit(c, x, z, radius, raw, token)
    for _, v in
        ipairs(
            G.TheSim:FindEntities(
                x,
                0,
                z,
                radius + 3,
                { "_combat" },
                { "INLIMBO", "FX", "playerghost", "asc_ts_resource", "mushroomsprout" }
            )
        )
    do
        if living(v) then
            local vx, vz = point(v)
            if geometry.distance(x, z, vx, vz) <= radius + v:GetPhysicsRadius(0) then
                c:Damage(v, raw, token, radius)
            end
        end
    end
end
local function target_ok(c)
    if not living(c.target) or c.target:HasTag("notarget") or not c.inst.components.combat:CanTarget(c.target) then
        return false, "original-target-invalid"
    end
    local x, z = point(c.inst)
    local tx, tz = point(c.target)
    if geometry.distance(x, z, tx, tz) > 12 then
        return false, "original-target-withdrew"
    end
    return true
end
function M.start(c)
    local x, z = point(c.inst)
    local tx, tz = point(c.target)
    local d = geometry.distance(x, z, tx, tz)
    local side = c.cast % 2 == 1 and 1 or -1
    local fx, fz = (tx - x) / d, (tz - z) / d
    local sx, sz = fz * side, -fx * side
    local a = 55 * math.pi / 180
    c.c3 = {
        side = side,
        fx = fx,
        fz = fz,
        sx = sx,
        sz = sz,
        nx = fx * math.cos(a) + sx * math.sin(a),
        nz = fz * math.cos(a) + sz * math.sin(a),
        origin_x = x,
        origin_z = z,
        guard_rotation = (c.rotation + side * 55) % 360,
        body_rotation = c.rotation,
        released = false,
        edge_used = false,
    }
    c.inst.Transform:SetRotation(c.c3.body_rotation)
    c:Phase("M6-pre", clip(c, "guard_pre"))
    c.inst.SoundEmitter:PlaySound("dontstarve/creatures/together/toad_stool/infection_attack_pre")
    c:Trace("M6-side-locked", {
        side = side,
        guard_x = c.c3.nx,
        guard_z = c.c3.nz,
        origin_x = x,
        origin_z = z,
        body_rotation = c.c3.body_rotation,
        guard_rotation = c.c3.guard_rotation,
        forward_x = fx,
        forward_z = fz,
        lateral_x = sx,
        lateral_z = sz,
        thin_side = "opposite-open-half-plane",
    })
end
local function qualifies(c, r, attacker, damage, weapon, stimuli, spdamage)
    local q = c.c3
    if
        not q
        or not q.released
        or not owned(c)
        or c.phase == "recover"
        or not living(attacker)
        or type(damage) ~= "number"
        or damage <= 0
        or attacker == c.inst
        or attacker._asc_ts_owner == c.inst
    then
        return false
    end
    -- Attacker position is a public melee source, not a projectile's owner.
    if
        attacker.components.projectile
        or attacker.components.complexprojectile
        or (
            weapon
            and (
                weapon.components.projectile
                or weapon.components.complexprojectile
                or (weapon.components.weapon and weapon.components.weapon.projectile)
                or (weapon.HasTag and (weapon:HasTag("projectile") or weapon:HasTag("rangedweapon")))
            )
        )
    then
        return false
    end
    local x, z = point(c.inst)
    local ax, az = point(attacker)
    local d = geometry.distance(x, z, ax, az)
    local dot = d > 0.01 and ((ax - x) * q.nx + (az - z) * q.nz) / d or -1
    local accepted = d > 0.01 and d <= 7 and dot >= 0.5
    c:Trace("M6-side-check", {
        attacker = attacker.GUID,
        resource = r.entity.GUID,
        attacker_x = ax,
        attacker_z = az,
        body_x = x,
        body_z = z,
        distance = d,
        dot = dot,
        accepted = accepted,
        guard_x = q.nx,
        guard_z = q.nz,
    })
    return accepted
end
local function release_wall(c)
    local q = c.c3
    local x, z = q.origin_x + q.nx * 4.8, q.origin_z + q.nz * 4.8
    if not G.TheWorld.Map:IsPassableAtPoint(x, 0, z) or G.TheWorld.Map:IsPointNearHole(G.Vector3(x, 0, z)) then
        return c:Recover("C3-wall-point-blocked", 4.5)
    end
    local entity = G.SpawnPrefab("asc_ts_wall")
    if not entity then
        return c:Recover("C3-wall-generation-failed", 4.5)
    end
    entity.Transform:SetPosition(x, 0.45, z)
    entity._asc_ts_owner = c.inst
    entity._asc_ts_cast = c.cast
    entity._asc_ts_controller = c
    local r = {
        kind = "wall",
        entity = entity,
        owner = c.inst,
        cast = c.cast,
        active = true,
        expires = G.GetTime() + 14,
        x = x,
        z = z,
    }
    q.wall = r
    c.resources[#c.resources + 1] = r
    c:Trace("M6-wall-created", {
        resource = entity.GUID,
        owner = c.inst.GUID,
        x = x,
        z = z,
        health = entity.components.health.currenthealth,
        guard_x = q.nx,
        guard_z = q.nz,
        side = q.side,
    })
    local braced = counter.eligible(c)
    if not c:Profile().counter then
        local lease, reason = redirect.install(c, r, qualifies)
        if not lease then
            return c:Recover("C3-redirect-" .. tostring(reason), 4.5)
        end
    end
    q.released = true
    q.released_at = G.GetTime()
    q.next_fx = 0
    if braced then
        c:Phase("M6-guard")
        local ok, reason = counter.arm(c, qualifies, M.path)
        if not ok then
            return c:Recover("C3-redirect-" .. tostring(reason), 4.5)
        end
    else
        c:Phase("M6-guard", clip(c, "guard_hold"))
        c:Body(clip(c, "guard_hold"), true)
    end
    local bx, bz = point(c.inst)
    local px, pz = bx + q.fx * 2.6 + q.sx * 0.9, bz + q.fz * 2.6 + q.sz * 0.9
    c:Trace("M6-released", {
        wall = entity.GUID,
        side = q.side,
        guard_x = q.nx,
        guard_z = q.nz,
        push_x = px,
        push_z = pz,
        radius = 1.7,
        raw_physical = braced and 0 or c:ScaledDamage(100),
    })
    if braced then
        return
    end
    c.inst.SoundEmitter:PlaySound("dontstarve/creatures/together/toad_stool/infection_attack")
    hit(c, px, pz, 1.7, 100, "M6-short-push")
    for j = -1, 1 do
        c:FX("puff", px - q.nz * j * 0.65, pz + q.nx * j * 0.65, 0.3)
    end
end
function M.resource_broken(c, entity, attacker)
    local q = c.c3
    local r = q and q.wall
    if
        not c.active
        or c.chain ~= "C3"
        or not r
        or entity ~= r.entity
        or r.owner ~= c.inst
        or r.cast ~= c.cast
        or entity._asc_ts_owner ~= c.inst
        or entity._asc_ts_cast ~= c.cast
        or q.retiring
    then
        return
    end
    c:Trace("M6-wall-broken", {
        resource = entity.GUID,
        actual_health = entity.components.health.currenthealth,
        attacker = valid(attacker) and attacker.GUID or false,
        attacker_prefab = valid(attacker) and attacker.prefab or false,
        ordinary_player_attack = valid(attacker) and attacker:HasTag("player") or false,
    })
    c:Recover("C3-wall-broken", 4.5)
end
function M.resource_removed(c, entity)
    local q = c.c3
    if
        c.active
        and c.chain == "C3"
        and q
        and q.wall
        and q.wall.entity == entity
        and not q.retiring
        and c.phase ~= "recover"
    then
        c:Recover("C3-wall-removed", 4.5)
    end
end
local function begin_step(c, now)
    local q = c.c3
    if not q.released or not owned(c) or not q.released_at or now - q.released_at < 2.6 then
        return c:Recover("C3-E03-no-released-live-wall", 4.5)
    end
    if q.edge_used then
        return c:Recover("C3-E03-already-consumed", 4.5)
    end
    q.edge_used = true
    c:Trace("E03-consumed", {
        resource = q.wall.entity.GUID,
        owner = c.inst.GUID,
        consumed_once = true,
        side = q.side,
        guard_x = q.nx,
        guard_z = q.nz,
    })
    q.turn_from = c.inst.Transform:GetRotation()
    q.turn_to = (q.body_rotation + q.side * 20) % 360
    c:Phase("M5-pre", clip(c, "step_pre"))
end
local function start_motor(c, now)
    local q = c.c3
    local x, z = point(c.inst)
    local dx, dz = x + q.nx * 1.6, z + q.nz * 1.6
    local ok, reason, obstacle = M.path(c, x, z, dx, dz)
    if not ok then
        c:Trace("M5-step-blocked", {
            reason = reason,
            obstacle = obstacle and obstacle.GUID or false,
            prefab = obstacle and obstacle.prefab or false,
        })
        return c:Recover("C3-step-" .. reason, 4.5)
    end
    q.step = {
        x = x,
        z = z,
        start_x = x,
        start_z = z,
        destination_x = dx,
        destination_z = dz,
        started = now,
        progress = 0,
        travelled = 0,
        last_progress = now,
    }
    c:Phase("M5-step", clip(c, "step_drive"))
    c:Trace("M5-step-start", {
        start_x = x,
        start_z = z,
        destination_x = dx,
        destination_z = dz,
        speed = 3,
        distance = 1.6,
        guard_x = q.nx,
        guard_z = q.nz,
    })
end
local function update_motor(c, dt, now)
    local q = c.c3
    local s = q.step
    local x, z = point(c.inst)
    local delta = geometry.distance(x, z, s.x, s.z)
    local progress = (x - s.start_x) * q.nx + (z - s.start_z) * q.nz
    local cross = math.abs((x - s.start_x) * q.nz - (z - s.start_z) * q.nx)
    if delta > 3 * math.min(dt, 0.1) + 0.12 or progress < s.progress - 0.08 or progress > 1.72 or cross > 0.12 then
        return c:Recover("C3-external-step-displacement", 4.5)
    end
    local ok, reason = M.path(c, s.x, s.z, x, z)
    if not ok then
        return c:Recover("C3-step-" .. reason, 4.5)
    end
    if delta > 0.001 then
        s.last_progress = now
    end
    s.travelled = s.travelled + delta
    c:Trace(
        "M5-step-motion",
        { x = x, z = z, previous_x = s.x, previous_z = s.z, progress = progress, travelled = s.travelled, dt = dt }
    )
    s.x, s.z, s.progress = x, z, progress
    local remaining = geometry.distance(x, z, s.destination_x, s.destination_z)
    if remaining <= 0.1 and progress >= 1.5 then
        c.inst.Physics:Stop()
        c:Trace("M5-step-arrive", {
            x = x,
            z = z,
            actual_travel = s.travelled,
            progress = progress,
            destination_x = s.destination_x,
            destination_z = s.destination_z,
        })
        q.foot = { x = x + q.fx * 2.8 + q.sx * 0.8, z = z + q.fz * 2.8 + q.sz * 0.8, body_x = x, body_z = z }
        c:Phase("M5-land", clip(c, "step_land"))
        c:Trace("M5-foot-commit", {
            x = q.foot.x,
            z = q.foot.z,
            body_x = x,
            body_z = z,
            radius = 2.1,
            raw_physical = c:ScaledDamage(180),
            guard_x = q.nx,
            guard_z = q.nz,
        })
        return
    end
    if now - s.started > 1.2 or now - s.last_progress > 0.3 then
        return c:Recover("C3-step-stalled-or-timeout", 4.5)
    end
    local nx, nz =
        x + q.nx * math.min(remaining, 3 * math.min(dt, 0.1)), z + q.nz * math.min(remaining, 3 * math.min(dt, 0.1))
    local open, why = M.path(c, x, z, nx, nz)
    if not open then
        return c:Recover("C3-step-" .. why, 4.5)
    end
    local rotation = c.inst.Transform:GetRotation() * math.pi / 180
    local speed = math.min(3, remaining / math.max(dt, 0.001))
    c.inst.Physics:SetMotorVel(
        (q.nx * math.cos(rotation) - q.nz * math.sin(rotation)) * speed,
        0,
        (q.nx * math.sin(rotation) + q.nz * math.cos(rotation)) * speed
    )
end
function M.update(c, dt, now, elapsed)
    local q = c.c3
    if not q then
        return c:Recover("C3-state-missing", 4.5)
    end
    local okay, reason = target_ok(c)
    if not okay and c.phase ~= "M5-tail" then
        return c:Recover("C3-" .. reason, 4.5)
    end
    if q.released and not owned(c) and c.phase ~= "M5-tail" then
        return c:Recover("C3-wall-invalid", 4.5)
    end
    if counter.update(c, now, elapsed, dt) then
        return
    end
    if c.phase == "M6-pre" then
        c.inst.Transform:SetRotation(q.body_rotation)
        if elapsed >= 1 then
            release_wall(c)
        end
    elseif c.phase == "M6-guard" then
        if now >= q.wall.expires then
            return c:Recover("C3-wall-expired", 4.5)
        end
        if now >= q.next_fx then
            q.next_fx = now + 0.7
            c:FX("base", q.wall.x, q.wall.z, 0.65)
        end
        if elapsed >= 2.6 then
            begin_step(c, now)
        end
    elseif c.phase == "M5-pre" then
        c.inst.Transform:SetRotation(geometry.turn(c.inst.Transform:GetRotation(), q.turn_to, 40 * math.min(dt, 0.1)))
        if elapsed >= 1 then
            start_motor(c, now)
        end
    elseif c.phase == "M5-step" then
        update_motor(c, dt, now)
    elseif c.phase == "M5-land" then
        local x, z = point(c.inst)
        if geometry.distance(x, z, q.foot.body_x, q.foot.body_z) > 0.1 then
            return c:Recover("C3-body-displaced-before-foot", 4.5)
        end
        if elapsed >= 0.2 then
            c:Phase("M5-tail", clip(c, "step_impact"))
            c:Trace("M5-foot-impact", {
                x = q.foot.x,
                z = q.foot.z,
                body_x = x,
                body_z = z,
                radius = 2.1,
                raw_physical = c:ScaledDamage(180),
                guard_x = q.nx,
                guard_z = q.nz,
            })
            hit(c, q.foot.x, q.foot.z, 2.1, 180, "M5-side-foot")
            for j = 1, 8 do
                local a = j * math.pi / 4
                c:FX("puff", q.foot.x + math.cos(a) * 1.4, q.foot.z + math.sin(a) * 1.4, 0.4)
            end
            c:FX("base", q.foot.x, q.foot.z, 1)
            c.inst.SoundEmitter:PlaySound("dontstarve_DLC001/creatures/bearger/groundpound")
            retire(c, "actual-foot-impact")
        end
    elseif c.phase == "M5-tail" and elapsed >= 0.7 then
        c:Recover("C3-complete", 3.5)
    end
end
function M.revoke(c)
    counter.clear(c)
    redirect.clear(c)
end
function M.recover(c)
    if not c.c3 then
        return
    end
    local d = c.c3.dark_counter
    retire(c, "recovery-start")
    c:Body(
        d
                and counter.clip(
                    c,
                    d.read_landed and "read_land" or d.emitted and "pull" or d.read_pose and "read_lower" or "unbrace"
                )
            or clip(c, "c3_post")
    )
    c.c3.recovery_post_until = G.GetTime() + 0.8
end
function M.recovery_update(c, now)
    local q = c.c3
    if q and q.recovery_post_until and now >= q.recovery_post_until then
        q.recovery_post_until = nil
        c:Body(clip(c, "c3_recover"), true)
    end
end
function M.cleanup(c)
    retire(c, "cast-release")
    c.c3 = nil
end
return M
