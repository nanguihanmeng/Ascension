-- Main-owned near-full-screen catastrophe and its explicitly bounded core actor.
local G = rawget(_G, "GLOBAL") or _G
local Field = require("ascension.bosses.mutateddeerclops.m7_field")
local M = {}
local function valid(v)
    return v and v:IsValid()
end
local function live(v)
    return valid(v) and v.components.health and not v.components.health:IsDead()
end
local function point(v)
    local x, _, z = v.Transform:GetWorldPosition()
    return x, z
end
local function owned(c, v)
    return c:ColumnValid(v, true) and v._asc_md_m7 and v._asc_md_cast == c.m7.cast
end
local function mask(c, armed)
    return Field.Mask(c.m7.sources, function(v)
        return owned(c, v) and (not armed or v._asc_md_terminal_armed == true)
    end)
end
local function finite(c, p)
    return c.m7 == p and live(c.inst)
end
local function flying(p)
    local n = 0
    for _, s in ipairs(p.shots) do
        if not s.done then
            n = n + 1
        end
    end
    n = n + require("ascension.bosses.mutateddeerclops.m7_process").Flying(p)
    return n
end
local function detached_end(c, p)
    if p.detached and p.pending == 0 and flying(p) == 0 then
        require("ascension.bosses.mutateddeerclops.m7").End(c, "terminal-committed-settled", true)
        c:ClearCamera()
        c:PruneObjects()
        c:Trace("M7-detached-settled", { kind = "terminal" })
    end
end
local function recover(c, reason)
    local p = c.m7
    if not p or p.detached or not c.active or p.recovery_at or p.pending > 0 or flying(p) > 0 then
        return
    end
    if valid(p.floor) then
        p.floor:Remove()
    end
    p.recovery_at = G.GetTime()
    c:Phase("M7-terminal-recover")
    c:Trace(
        "M7-recovery-begin",
        { reason = reason, seconds = 5.5, all_projectiles_finished = true, all_area_pulses_finished = true }
    )
end

function M.Try(c, target)
    local b = c.inst
    if
        c.active
        or c.shot
        or c.m7
        or c.edge_hazards and #c.edge_hazards > 0
        or c.c3_shots and #c.c3_shots > 0
        or not live(b)
        or b:IsAsleep()
        or not live(target)
        or not target:HasTag("player")
        or target:HasTag("playerghost")
        or c.walk_settling
        or b.sg:HasStateTag("busy")
        or G.GetTime() < c.ready
        or require("ascension.bosses.mutateddeerclops.normal").PhaseBlocked(c)
        or b.components.combat:InCooldown()
        or b._asc_md_m7_enabled == false
        or b.sg.currentstate.name ~= "idle"
    then
        return false
    end
    local x, z = point(b)
    local tx, tz = point(target)
    local angle = math.atan2(tz - z, tx - x)
    local positions = {}
    for index = 0, 3 do
        local a = angle + math.pi / 4 + index * math.pi / 2
        local cx, cz = tx + math.cos(a) * 6, tz + math.sin(a) * 6
        if not c:Path(x, z, cx, cz, 0.65) then
            return false
        end
        positions[index + 1] = { x = cx, z = cz, index = index }
    end
    c.cast = c.cast + 1
    c.chain = "M7"
    c.active = true
    c.target = target
    c.hits = {}
    local p = {
        kind = "terminal",
        cast = c.cast,
        started = G.GetTime(),
        cx = tx,
        cz = tz,
        angle = angle,
        sources = {},
        positions = positions,
        shots = {},
        pending = 0,
        tasks = {},
        pulse = 0,
    }
    c.m7 = p
    c.damage_source = c:Own(G.SpawnPrefab("asc_md_damage_source"), "source")
    if not c.damage_source then
        c.m7 = nil
        c.active = false
        return false
    end
    c.brain_owned = b.brain ~= nil and not b.brain.stopped
    if c.brain_owned then
        b.brain:Stop("asc_md")
    end
    b.components.locomotor:Stop()
    b:ClearBufferedAction()
    b.Physics:Stop()
    if target.AddCameraExtraDistance then
        target:AddCameraExtraDistance(b, 18, "asc_md_cast")
        c.camera_target = target
    end
    b:ForceFacePoint(tx, 0, tz)
    b:SwitchToEightFaced()
    b.sg:GoToState("asc_md_cast")
    c:Phase("M7-terminal-root", "asc_md_grow")
    p.floor = c:Own(G.SpawnPrefab("asc_md_catastrophe"), "m7-field")
    if not p.floor then
        c:End("M7-opening-field-spawn-failed", false)
        return false
    end
    p.floor.Transform:SetPosition(p.cx, 0, p.cz)
    p.floor:SetField(Field.RADIUS, p.angle, 15)
    p.public_warning = true
    c:Trace("M7-P1-warning", {
        center = { p.cx, p.cz },
        radius = Field.RADIUS,
        lead_to_sources = 0.9,
        actual_damage = false,
        public_start = true,
        tracking = false,
    })
    c:Trace("M7-terminal-begin", {
        center = { tx, tz },
        radius = Field.RADIUS,
        angle = angle,
        source_positions = positions,
        ordinary_cursor_advanced = false,
        normal_source = c.column and c.column.GUID or false,
    })
    return true
end

local function birth(c, p)
    p.born = true
    for index, position in ipairs(p.positions) do
        local v = G.SpawnPrefab("asc_md_column")
        if not v then
            return c:End("M7-terminal-source-spawn-failed", false)
        end
        local raw = v
        v = c:Own(raw, "column")
        if not v then
            raw:Remove()
            return c:End("M7-terminal-source-identity-failed", false)
        end
        p.sources[index] = v
        v._asc_md_terminal_sector = position.index
        v.Transform:SetPosition(position.x, 0, position.z)
        v._asc_md_cat_source = true
        v.AnimState:SetBank("lunar_rift_crystals")
        v.AnimState:SetBuild("lunar_rift_crystals")
        v.AnimState:PlayAnimation("full", true)
        v.AnimState:SetScale(0.85, 0.85)
        local actualx, actualz = point(v)
        c:Trace("M7-terminal-source", {
            column = v.GUID,
            owner = c.inst.GUID,
            origin_cast = p.cast,
            encounter = c.encounter,
            sector = position.index,
            x = actualx,
            z = actualz,
            hp = v.components.health.currenthealth,
            ttl = 24,
        })
    end
    if not p.floor then
        p.floor = c:Own(G.SpawnPrefab("asc_md_catastrophe"), "m7-field")
    end
    if not p.floor then
        return c:End("M7-terminal-field-spawn-failed", false)
    end
    p.floor.Transform:SetPosition(p.cx, 0, p.cz)
    p.floor:SetField(Field.RADIUS, p.angle, mask(c, false))
    c:Trace("M7-terminal-footprint", {
        center = { p.cx, p.cz },
        radius = Field.RADIUS,
        mask = mask(c, false),
        simultaneous_area = math.pi * Field.RADIUS ^ 2,
        actual_predicate = "shared-Field.Contains-not-historical-union",
    })
    require("ascension.bosses.mutateddeerclops.m7_process").Birth(c, p)
end

local function launch(c, p)
    p.routes_launched = true
    local x, z = p.cx, p.cz
    for index, v in ipairs(p.sources) do
        if owned(c, v) then
            local tx, tz = point(v)
            local dx, dz = tx - x, tz - z
            local d = math.sqrt(dx * dx + dz * dz)
            if d < 0.1 then
                return c:End("M7-terminal-route-degenerate", false)
            end
            local e = c:Own(G.SpawnPrefab("asc_md_lance"), "m7-projectile")
            if not e then
                return c:End("M7-terminal-route-spawn-failed", false)
            end
            e.Transform:SetPosition(x, 0, z)
            e.Transform:SetRotation(math.atan2(-dz, dx) / G.DEGREES)
            e.AnimState:SetScale(1.8, 1.8)
            e.AnimState:SetFinalOffset(3)
            p.shots[#p.shots + 1] = {
                entity = e,
                column = v,
                sector = index - 1,
                x = x,
                z = z,
                lastx = x,
                lastz = z,
                dx = dx / d,
                dz = dz / d,
                length = d,
                tx = tx,
                tz = tz,
                born = G.GetTime(),
            }
            c:Trace("M7-terminal-route-release", {
                projectile = e.GUID,
                column = v.GUID,
                sector = index - 1,
                from = { x, z },
                to = { tx, tz },
                speed = 6,
                retarget = false,
            })
        end
    end
end

local function routes(c, p, dt)
    for _, s in ipairs(p.shots) do
        if not s.done then
            local function stop(reason)
                s.done = true
                if valid(s.entity) then
                    s.entity.Physics:Stop()
                    s.entity:Remove()
                end
                c:Trace(
                    "M7-terminal-route-end",
                    { projectile = s.entity.GUID, column = s.column.GUID, reason = reason }
                )
            end
            if not valid(s.entity) or G.GetTime() - s.born > 3 then
                stop("bounded-lifetime")
            else
                local x, z = point(s.entity)
                local d = (x - s.x) * s.dx + (z - s.z) * s.dz
                c:Sweep(s.lastx, s.lastz, x, z, 0.8, 120, "M7-P3-routes")
                if not finite(c, p) or s.done or not valid(s.entity) then
                    return
                end
                if d >= s.length - 0.04 then
                    local error = math.sqrt((x - s.tx) ^ 2 + (z - s.tz) ^ 2)
                    if
                        owned(c, s.column)
                        and error <= 0.55
                        and not s.column._asc_md_terminal_armed
                        and not p.detached
                    then
                        s.column._asc_md_terminal_armed = true
                        c:Trace("M7-terminal-route-arrive", {
                            projectile = s.entity.GUID,
                            column = s.column.GUID,
                            sector = s.sector,
                            contact_error = error,
                            qualification_count = 1,
                        })
                    end
                    stop("committed-arrival")
                else
                    local speed = math.min(6, math.max(0, s.length - d) / math.max(dt, G.FRAMES))
                    if not c:Path(x, z, x + s.dx * speed * dt, z + s.dz * speed * dt, 0.15, s.column) then
                        stop("world-obstacle")
                    else
                        s.entity.Physics:SetMotorVelOverride(speed, 0, 0)
                    end
                end
                s.lastx = x
                s.lastz = z
            end
        end
    end
end

local function commit(c, p)
    local selected = mask(c, true)
    if selected == 0 then
        return recover(c, "M7-terminal-clean-field")
    end
    p.pulse = p.pulse + 1
    local index = p.pulse
    p.pending = p.pending + 1
    for sector = 0, 3 do
        if Field.Bit(selected, sector) then
            local v = p.sources[sector + 1]
            v._asc_md_terminal_consumptions = v._asc_md_terminal_consumptions or {}
            assert(not v._asc_md_terminal_consumptions[index], "duplicate terminal source consumption")
            v._asc_md_terminal_consumptions[index] = true
            c:Trace("M7-terminal-source-consume", { column = v.GUID, sector = sector, pulse = index, count = 1 })
        end
    end
    p.floor:Pulse(index, selected)
    c:Trace("M7-terminal-commit", {
        pulse = index,
        mask = selected,
        center = { p.cx, p.cz },
        radius = Field.RADIUS,
        damage = 1400,
        lead = 0.65,
        each_target_once = true,
        simultaneous = true,
    })
    p.tasks[#p.tasks + 1] = c.inst:DoTaskInTime(0.65, function()
        if not finite(c, p) then
            return
        end
        c:Trace(
            "M7-terminal-resolve",
            { pulse = index, mask = selected, center = { p.cx, p.cz }, radius = Field.RADIUS }
        )
        c:Sound("swipe", 0.85)
        if G.ShakeAllCameras then
            G.ShakeAllCameras(G.CAMERASHAKE.FULL, 0.5, 0.025, 1.25, c.inst, 70)
        end
        c:Trace("M7-terminal-body-impact", {
            pulse = index,
            frame = math.floor(c.inst.AnimState:GetCurrentAnimationTime() / G.FRAMES + 0.001),
            attack_cadence = "native",
            danger_not_delayed_for_art = true,
        })
        for _, v in ipairs(G.AllPlayers) do
            if live(v) and not v:HasTag("playerghost") then
                local x, z = point(v)
                if Field.Contains(x, z, p.cx, p.cz, Field.RADIUS, p.angle, selected) then
                    c:Damage(v, 1400, "M7-terminal-" .. index)
                    if not finite(c, p) then
                        return
                    end
                end
            end
        end
        p.pending = p.pending - 1
        if p.detached then
            detached_end(c, p)
        elseif p.pulse >= 3 then
            recover(c, "M7-terminal-last-area-ended")
        elseif valid(p.floor) then
            p.floor:SetField(Field.RADIUS, p.angle, mask(c, true))
        end
    end)
    p.next_pulse = G.GetTime() + 2.2
end

function M.SourceBroken(c, v)
    local p = c.m7
    if not p or v._asc_md_owner ~= c.inst or v._asc_md_encounter ~= c.encounter or v._asc_md_cast ~= p.cast then
        return
    end
    for _, source in ipairs(p.sources) do
        if v == source then
            c:Trace("M7-terminal-source-broken", {
                column = v.GUID,
                sector = v._asc_md_terminal_sector,
                replacement = false,
                pending_committed_pulses = p.pending,
                future_mask = mask(c, p.routes_launched),
            })
            if valid(p.floor) and p.pending == 0 then
                p.floor:SetField(Field.RADIUS, p.angle, mask(c, p.routes_launched))
            end
            return
        end
    end
end

function M.Update(c, dt)
    local p = c.m7
    if not live(c.inst) then
        return c:End("M7-terminal-owner-dead", true)
    end
    if require("ascension.bosses.mutateddeerclops.normal").PhaseBlocked(c) then
        return c:End("M7-terminal-native-control", false)
    end
    if (p.born or p.public_warning) and not valid(p.floor) and not p.recovery_at then
        return c:End("M7-field-removed", false)
    end
    require("ascension.bosses.mutateddeerclops.m7_process").Tick(c, p, dt)
    if not finite(c, p) or not c.active then
        return
    end
    routes(c, p, dt)
    if not finite(c, p) or not c.active then
        return
    end
    local age = G.GetTime() - p.started
    local t = G.GetTime() - c.phase_at
    if age > 22 then
        return c:End("M7-terminal-bounded-timeout", false)
    end
    if c.phase == "M7-terminal-root" then
        if t >= 0.9 and not p.born then
            birth(c, p)
        end
        if not finite(c, p) then
            return
        end
        if t >= 1.2 then
            c:Phase("M7-terminal-set", "asc_md_grow_pst")
        end
    elseif c.phase == "M7-terminal-set" and t >= 23 * G.FRAMES then
        c:Phase("M7-terminal-load", "asc_md_grow_to_throw")
    elseif c.phase == "M7-terminal-load" and t >= 15 * G.FRAMES then
        c:Phase("M7-terminal-throw", "asc_md_throw")
    elseif c.phase == "M7-terminal-throw" then
        if t >= 60 * G.FRAMES and not p.launched then
            if not require("ascension.bosses.mutateddeerclops.m7_process").LaunchCentral(c, p) then
                return recover(c, "M7-central-release-failed")
            end
        end
        if finite(c, p) and c.active and t >= 65 * G.FRAMES then
            c:Phase("M7-terminal-follow", "asc_md_recover")
        end
    elseif c.phase == "M7-terminal-follow" and flying(p) == 0 then
        if not p.routes_launched then
            if p.central_arrived and valid(p.core) then
                c:Trace("M7-P3-routing-begin", { core = p.core.GUID, from = { p.cx, p.cz }, retarget = false })
                launch(c, p)
                return
            end
            return recover(c, "M7-central-no-actual-arrival")
        end
        if mask(c, true) == 0 then
            return recover(c, "M7-terminal-all-sources-clean")
        end
        if valid(p.floor) then
            p.floor:SetField(Field.RADIUS, p.angle, mask(c, true))
        end
        local frame =
            math.max(0, math.min(95, math.floor(c.inst.AnimState:GetCurrentAnimationTime() / G.FRAMES + 0.001)))
        c:Phase("M7-terminal-warning")
        p.next_pulse = G.GetTime() + 0.9
        c:Body("asc_md_m7_crush_in_" .. frame)
        c.inst.AnimState:PushAnimation("asc_md_m7_crush_cycle")
        c.inst.AnimState:PushAnimation("asc_md_m7_crush_cycle")
        c.inst.AnimState:PushAnimation("asc_md_m7_crush_last")
        c.inst.AnimState:PushAnimation("idle_loop", true)
        c:Sound("attack", 0.8)
    elseif c.phase == "M7-terminal-warning" then
        if p.pulse < 3 and G.GetTime() >= p.next_pulse then
            commit(c, p)
        end
    elseif c.phase == "M7-terminal-recover" and G.GetTime() - p.recovery_at >= 5.5 then
        c:Trace("M7-complete", { recovery_actual = G.GetTime() - p.recovery_at, pulses = p.pulse })
        require("ascension.bosses.mutateddeerclops.m7_schedule").Complete(c)
        c:End("complete")
    end
end

function M.Detached(c, dt)
    local p = c.m7
    require("ascension.bosses.mutateddeerclops.m7_process").Tick(c, p, dt)
    if c.m7 == p then
        routes(c, p, dt)
    end
    if c.m7 == p then
        detached_end(c, p)
    end
end
function M.Stop(c, reason, clear)
    local p = c.m7
    if not clear and (p.pending > 0 or flying(p) > 0) then
        p.detached = true
        c:Trace(
            "M7-terminal-native-yield",
            { reason = reason, pending = p.pending, routes = flying(p), unissued_cancelled = true }
        )
        return true
    end
    for _, task in ipairs(p.tasks) do
        task:Cancel()
    end
    require("ascension.bosses.mutateddeerclops.m7_process").Stop(p)
    for _, s in ipairs(p.shots) do
        if valid(s.entity) then
            s.entity.Physics:Stop()
            s.entity:Remove()
        end
    end
    return false
end
return M
