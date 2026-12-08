-- One committed fungal catastrophe. Native combat and defenses settle damage.
local G = rawget(_G, "GLOBAL") or _G
local geo = require("ascension.bosses.toadstool.geometry")
local M = {}
local PI = math.pi
local TURN = PI / 8
local HALF = PI / 8
local function valid(v)
    return v and v:IsValid()
end
local function living(v)
    return valid(v) and v.components.health and not v.components.health:IsDead() and not v:HasTag("playerghost")
end
local function point(v)
    local x, _, z = v.Transform:GetWorldPosition()
    return x, z
end
local function signed(a)
    return (a + PI) % (2 * PI) - PI
end
local function xy(q, r, a)
    return q.x + math.cos(a) * r, q.z + math.sin(a) * r
end
local function owned(c, r)
    return r
        and r.owner == c.inst
        and r.cast == c.cast
        and valid(r.entity)
        and r.entity._asc_ts_owner == c.inst
        and r.entity._asc_ts_cast == c.cast
end
local function live(c, r)
    return owned(c, r) and not r.broken and living(r.entity)
end
local function wave_owned(c, w)
    return w
        and w.owner == c.inst
        and w.cast == c.cast
        and valid(w.entity)
        and w.entity._asc_ts_owner == c.inst
        and w.entity._asc_ts_cast == c.cast
end
local function remove(c, v)
    if valid(v) and v._asc_ts_owner == c.inst and v._asc_ts_cast == c.cast then
        v:Remove()
    end
end
local function terrain(x, z)
    return G.TheWorld.Map:IsPassableAtPoint(x, 0, z) and not G.TheWorld.Map:IsPointNearHole(G.Vector3(x, 0, z))
end
local function emit(c, r, mode)
    local q = c.m7
    local v = G.SpawnPrefab("asc_ts_m7_flow")
    if not v then
        return false
    end
    v._asc_ts_owner = c.inst
    v._asc_ts_cast = c.cast
    local radius = mode == "out" and 6 or r.outer_radius
    local x, z = xy(q, radius, r.angle)
    v.Transform:SetPosition(x, 0.8, z)
    local wave = {
        entity = v,
        radius = radius,
        angle = r.angle,
        x = x,
        z = z,
        travel = 0,
        mode = mode,
        owner = c.inst,
        cast = c.cast,
    }
    r.wave = wave
    c.resources[#c.resources + 1] = { entity = v, kind = "echo", active = true, owner = c.inst, cast = c.cast }
    c:FX("m7_bloom", x, z, 0.65, 0.2)
    c:Trace(
        mode == "out" and "M7-out-release" or "M7-in-release",
        { index = r.index, resource = r.entity.GUID, wave = v.GUID, x = x, z = z, angle = r.angle, radius = radius }
    )
    return true
end
local function hit_segment(c, ax, az, bx, bz, radius, raw, token)
    local d = geo.distance(ax, az, bx, bz)
    for _, v in
        ipairs(
            G.TheSim:FindEntities(
                (ax + bx) / 2,
                0,
                (az + bz) / 2,
                d / 2 + radius + 3,
                { "_combat" },
                { "INLIMBO", "FX", "playerghost", "asc_ts_resource", "mushroomsprout" }
            )
        )
    do
        if living(v) then
            local x, z = point(v)
            if geo.segment(x, z, ax, az, bx, bz, radius + v:GetPhysicsRadius(0)) then
                c:Damage(v, raw, token, radius)
            end
        end
    end
end
local function stage(c, name, clip)
    c:Phase(name, "asc_ts_m7_" .. clip)
end
function M.eligible(c, target)
    if c.sac or c.c2 or c.c3 or c.m7 or c.c3_redirect or c:ResourceCount() > 0 then
        return false
    end
    local i = c.inst
    local timer = i.components.timer
    if
        i.sg.mem.sleeping
        or timer:TimerExists("channel")
        or i.sg:HasStateTag("channeling")
        or (i.engaged and i.level < 3 and not timer:TimerExists("mushroomsprout_cd"))
    then
        return false
    end
    return i.components.health:GetPercent() <= 0.5
        and (c.ordinary_finishes or 0) > 0
        and G.GetTime() >= (c.m7_ready or 0)
end
function M.start(c)
    local x, z = point(c.inst)
    local tx, tz = point(c.target)
    c.m7 = { x = x, z = z, angle = math.atan2(tz - z, tx - x), started = G.GetTime(), branches = {}, next_fx = 0 }
    c.m7_ready = G.GetTime() + 90
    stage(c, "M7-seed-pre", "swell")
    c.inst.SoundEmitter:PlaySound("dontstarve/creatures/together/toad_stool/infection_attack_pre")
    c:Trace("M7-lock", {
        x = x,
        z = z,
        angle = c.m7.angle,
        branches = 8,
        source_radius = 6,
        final_radius = 56,
        follow_target = false,
        ordinary_finishes = c.ordinary_finishes or 0,
        cooldown_until = c.m7_ready,
    })
end
local function spawn(c)
    local q = c.m7
    q.spawned = true
    local mx, mz = geo.ray(q.x, q.z, c.rotation, 2.8)
    for index = 1, 8 do
        local a = q.angle + (index - 1) * PI / 4
        local x, z = xy(q, 6, a)
        if terrain(x, z) then
            local v = G.SpawnPrefab("asc_ts_m7_sac")
            if v then
                v._asc_ts_owner = c.inst
                v._asc_ts_cast = c.cast
                v._asc_ts_controller = c
                v.Transform:SetPosition(mx, 0.5, mz)
                local r = {
                    entity = v,
                    owner = c.inst,
                    cast = c.cast,
                    index = index,
                    angle = a,
                    x = mx,
                    z = mz,
                    destination = { x = x, z = z },
                    state = "flight",
                    next_hit = math.huge,
                    kind = "m7-source",
                }
                q.branches[index] = r
                c.resources[#c.resources + 1] = r
                c:Trace("M7-source-created", {
                    resource = v.GUID,
                    index = index,
                    health = 34,
                    x = mx,
                    z = mz,
                    destination_x = x,
                    destination_z = z,
                    angle = a,
                })
            end
        end
    end
    c:Body("asc_ts_m7_seed", true)
    c:FX("m7_plume", q.x, q.z, 1, 1.6)
end
function M.broken(c, entity, attacker, removed)
    local q = c.m7
    if not c.active or c.chain ~= "M7" or not q then
        return
    end
    for _, r in pairs(q.branches) do
        if r.entity == entity and owned(c, r) and not r.broken then
            r.broken = true
            r.state = "broken"
            r.merged = false
            r.outer = false
            if r.wave then
                remove(c, r.wave.entity)
                r.wave = nil
            end
            c:Trace("M7-source-broken", {
                index = r.index,
                resource = entity.GUID,
                removed = removed or false,
                attacker = valid(attacker) and attacker.GUID or false,
                ordinary_player_attack = valid(attacker) and attacker:HasTag("player") or false,
                pressure_reduced = true,
                replacement = false,
            })
            return
        end
    end
end
local function service(c, dt, now)
    local q = c.m7
    for _, r in pairs(q.branches) do
        if live(c, r) then
            if r.state == "flight" then
                local ax, az = point(r.entity)
                local dx, dz = r.destination.x - ax, r.destination.z - az
                local remaining = math.sqrt(dx * dx + dz * dz)
                local move = math.min(remaining, 10 * math.min(dt, 0.1))
                if remaining > 0.0001 then
                    r.entity.Transform:SetPosition(ax + dx * move / remaining, 0.25, az + dz * move / remaining)
                end
                r.x, r.z = point(r.entity)
                if geo.distance(r.x, r.z, r.destination.x, r.destination.z) < 0.075 then
                    r.state = "ground"
                    r.entity.Transform:SetPosition(r.x, 0, r.z)
                    r.next_hit = now + 0.4
                    c:FX("m7_sprout", r.x, r.z, 1, 0)
                    c:FX("m7_bloom", r.x, r.z, 0.6, 0.2)
                    c:Trace("M7-source-landed", { resource = r.entity.GUID, index = r.index, x = r.x, z = r.z })
                end
            elseif now >= r.next_hit and c.phase ~= "M7-final" then
                r.next_hit = now + 0.6
                r.pulses = (r.pulses or 0) + 1
                hit_segment(c, r.x, r.z, r.x, r.z, 1.6, 160, "M7-root-" .. r.index .. "-" .. r.pulses)
                c:FX("m7_floor", r.x, r.z, 0.65)
            end
        elseif not r.broken then
            -- Missing/foreign resources have no right to continue a branch.
            r.broken = true
            r.merged = false
            r.outer = false
            if r.wave then
                remove(c, r.wave.entity)
                r.wave = nil
            end
        end
    end
end
local function waves(c, dt, mode)
    local q = c.m7
    local unresolved = 0
    for _, r in pairs(q.branches) do
        local w = r.wave
        if w and not wave_owned(c, w) then
            c:Trace("M7-wave-identity-rejected", { index = r.index, mode = mode })
            -- Foreign entities are neither moved, consumed nor deleted.
            r.wave = nil
        elseif live(c, r) and w and w.mode == mode then
            local radius = mode == "out" and math.min(48, w.radius + 24 * math.min(dt, 0.1))
                or math.max(3.2, w.radius - 32 * math.min(dt, 0.1))
            local a = r.angle + (mode == "in" and TURN * (1 - (radius - 3.2) / (r.outer_radius - 3.2)) or 0)
            local x, z = xy(q, radius, a)
            local ax, az = point(w.entity)
            if geo.distance(ax, az, w.x, w.z) > 0.075 then
                c:Trace("M7-wave-displaced", { index = r.index, mode = mode, x = ax, z = az })
                remove(c, w.entity)
                r.wave = nil
            elseif not c:Path(ax, az, x, z) then
                c:Trace("M7-wave-blocked", { index = r.index, mode = mode, x = ax, z = az })
                remove(c, w.entity)
                r.wave = nil
            else
                w.entity.Transform:SetPosition(x, 0.8, z)
                local bx, bz = point(w.entity)
                local planned = geo.distance(ax, az, x, z)
                local actual = geo.distance(ax, az, bx, bz)
                if geo.distance(bx, bz, x, z) > 0.075 or actual > planned + 0.02 then
                    c:Trace("M7-unconfirmed-wave", { index = r.index, mode = mode })
                    remove(c, w.entity)
                    r.wave = nil
                else
                    w.radius = radius
                    w.travel = w.travel + actual
                    w.x, w.z = bx, bz
                    hit_segment(c, ax, az, bx, bz, 2.4, mode == "out" and 200 or 240, "M7-" .. mode .. "-" .. r.index)
                    if G.GetTime() >= (w.next_fx or 0) then
                        w.next_fx = G.GetTime() + 0.14
                        c:FX("m7_dust", bx, bz, 1.2, 0.15)
                        local side = r.index % 2 == 0 and 1 or -1
                        c:FX("m7_dust", bx + math.sin(a) * side * 0.55, bz - math.cos(a) * side * 0.55, 0.8, 0.5)
                        c:FX("m7_bloom", bx, bz, 1.25, 0.15)
                    end
                    if (mode == "out" and radius >= 48) or (mode == "in" and radius <= 3.2) then
                        if mode == "out" then
                            r.outer = true
                            r.outer_radius = radius
                        else
                            r.merged = true
                            r.final_angle = a
                        end
                        c:Trace(mode == "out" and "M7-out-arrive" or "M7-merge", {
                            index = r.index,
                            resource = r.entity.GUID,
                            wave = w.entity.GUID,
                            x = bx,
                            z = bz,
                            radius = radius,
                            actual_travel = w.travel,
                            angle = a,
                        })
                        remove(c, w.entity)
                        r.wave = nil
                    else
                        unresolved = unresolved + 1
                    end
                end
            end
        end
    end
    return unresolved
end
function M.surface(q, x, z, radius, body_radius)
    local dx, dz = x - q.x, z - q.z
    local d = math.sqrt(dx * dx + dz * dz)
    if d > radius + (body_radius or 0) then
        return false
    end
    local a = math.atan2(dz, dx)
    for _, r in pairs(q.branches) do
        if r.consumed and not r.broken and math.abs(signed(a - r.final_angle)) <= HALF + 1e-7 then
            return true, r.index
        end
    end
    return false
end
local function membrane(c, radius, damage)
    local q = c.m7
    if damage then
        for _, v in
            ipairs(
                G.TheSim:FindEntities(
                    q.x,
                    0,
                    q.z,
                    radius + 3,
                    { "_combat" },
                    { "INLIMBO", "FX", "playerghost", "asc_ts_resource", "mushroomsprout" }
                )
            )
        do
            if living(v) then
                local x, z = point(v)
                local hit, index = M.surface(q, x, z, radius, v:GetPhysicsRadius(0))
                if hit then
                    c:Damage(v, 6400, "M7-final", radius)
                end
            end
        end
    end
    if G.GetTime() < q.next_fx then
        return
    end
    q.next_fx = G.GetTime() + 0.4
    for _, r in pairs(q.branches) do
        if r.consumed and not r.broken then
            -- Low native ground art marks current surface, not a damaging ring.
            for _, fraction in ipairs({ 0.15, 0.4, 0.65, 0.9 }) do
                local x, z = xy(q, math.max(4, radius * fraction), r.final_angle)
                c:FX(damage and "m7_floor" or "m7_warn", x, z, math.min(3.5, 1 + radius * 0.06))
            end
            if damage then
                -- Interior layers remain inside the actual currently expanded
                -- sector. They never predict a future radius or fill a gap.
                for _, d in ipairs({ 5, 12, 24, 42 }) do
                    if d <= radius then
                        local mx, mz = xy(q, d, r.final_angle)
                        c:FX("m7_dust", mx, mz, d <= 12 and 1.8 or 2.2, 0.15)
                    end
                end
                local x, z = xy(q, radius * 0.92, r.final_angle)
                c:FX("m7_bloom", x, z, 1, 0.15)
                local bx, bz = xy(q, radius * 0.55, r.final_angle + HALF * 0.6)
                c:FX("m7_dust", bx, bz, 1.2, 0.25)
            end
        end
    end
end
function M.update(c, dt, now, elapsed)
    local q = c.m7
    if not q then
        return c:Recover("M7-context-missing", 8)
    end
    if now - q.started > 16 then
        return c:Recover("M7-responsibility-timeout", 8)
    end
    if
        c.phase == "M7-seed-pre"
        and not q.spawned
        and (not living(c.target) or c.target:HasTag("notarget") or not c.inst.components.combat:CanTarget(c.target))
    then
        return c:Recover("M7-target-invalid-before-release", 8)
    end
    c.inst.Transform:SetRotation(c.rotation)
    service(c, dt, now)
    if (c.phase == "M7-seed-pre" or c.phase == "M7-out" or c.phase == "M7-in") and now >= (q.next_body_art or 0) then
        q.next_body_art = now + 0.75
        c:FX("m7_plume", q.x, q.z, c.phase == "M7-in" and 3.2 or 2.6, 1.6)
    end
    if c.phase == "M7-seed-pre" then
        if not q.spawned and elapsed >= 0.65 then
            spawn(c)
        end
        if elapsed >= 1.6 then
            stage(c, "M7-out", "out")
            q.out_started = now
            c:FX("m7_plume", q.x, q.z, 1.2, 1)
            for _, r in pairs(q.branches) do
                if live(c, r) and r.state == "ground" then
                    emit(c, r, "out")
                end
            end
            c.inst.SoundEmitter:PlaySound("dontstarve/creatures/together/toad_stool/spore_shoot")
        end
    elseif c.phase == "M7-out" then
        local pending = waves(c, dt, "out")
        if elapsed >= 2 and pending == 0 then
            stage(c, "M7-in", "in")
            c:FX("m7_plume", q.x, q.z, 0.8, 0.5)
            for _, r in pairs(q.branches) do
                if live(c, r) and r.outer then
                    emit(c, r, "in")
                end
            end
        elseif elapsed > 3 then
            return c:Recover("M7-out-unresolved", 8)
        end
    elseif c.phase == "M7-in" then
        local pending = waves(c, dt, "in")
        if elapsed >= 1.4 and pending == 0 then
            if q.final_committed then
                return c:Recover("M7-duplicate-final-dispatch", 8)
            end
            local count = 0
            for _, r in pairs(q.branches) do
                if live(c, r) and r.merged then
                    r.consumed = true
                    count = count + 1
                end
            end
            if count == 0 then
                return c:Recover("M7-no-actual-merge", 8)
            end
            q.final_committed = true
            q.sectors = count
            stage(c, "M7-final-pre", "lift")
            q.next_fx = 0
            c:Trace("M7-final-commit", {
                sectors = count,
                max_radius = 56,
                sector_degrees = 45,
                gap_rotation_degrees = 22.5,
                raw_physical = 6400,
                center_x = q.x,
                center_z = q.z,
                target_reacquired = false,
            })
        elseif elapsed > 2 then
            return c:Recover("M7-in-unresolved", 8)
        end
    elseif c.phase == "M7-final-pre" then
        membrane(c, 56, false)
        if elapsed >= 0.9 then
            stage(c, "M7-final", "collapse")
            q.next_fx = 0
            c.inst.SoundEmitter:PlaySound("dontstarve_DLC001/creatures/bearger/groundpound")
        end
    elseif c.phase == "M7-final" then
        -- The raised cap first completes its visible physical downstroke.
        -- Only then does its expanding membrane become a real disk hazard.
        if elapsed < 0.27 then
            return
        end
        if not q.contact_art then
            q.contact_art = true
            c:FX("m7_plume", q.x, q.z, 1.5, 0.4)
            for _, r in pairs(q.branches) do
                if r.consumed and not r.broken then
                    local x, z = xy(q, 4, r.final_angle)
                    c:FX("m7_bloom", x, z, 1.2, 0.15)
                end
            end
        end
        local radius = 8 + 48 * math.min(1, (elapsed - 0.27) / 1.1)
        q.radius = radius
        membrane(c, radius, true)
        if now >= (q.next_surface_trace or 0) then
            q.next_surface_trace = now + 0.2
            c:Trace("M7-surface", { radius = radius, sectors = q.sectors, x = q.x, z = q.z, simultaneous_disk = true })
        end
        if elapsed >= 1.77 then
            return c:Recover("M7-complete", 8)
        end
    end
end
function M.cleanup(c)
    local q = c.m7
    if not q then
        return
    end
    for _, r in pairs(q.branches) do
        if r.wave then
            remove(c, r.wave.entity)
            r.wave = nil
        end
    end
    c.m7 = nil
end
function M.recover(c)
    if not c.m7 then
        return
    end
    for _, r in pairs(c.m7.branches) do
        r.broken = true
        if r.wave then
            remove(c, r.wave.entity)
            r.wave = nil
        end
        remove(c, r.entity)
    end
    c:Body("asc_ts_m7_recover", true)
end
return M
