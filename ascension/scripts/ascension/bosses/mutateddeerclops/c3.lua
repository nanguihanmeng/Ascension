-- Main-owned committed straight lance and real damaged-source fan.
local G = rawget(_G, "GLOBAL") or _G
local ColumnHealth = require("ascension.bosses.mutateddeerclops.column_health")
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
local function finite(v)
    return type(v) == "number" and v == v and math.abs(v) < math.huge
end
local function unit(x, z)
    local d = math.sqrt(x * x + z * z)
    if d < 0.001 then
        return nil
    end
    return x / d, z / d, d
end
local function source_valid(c, p)
    local v = p.column
    return c:ColumnValid(v, false)
        and not v._asc_md_broken
        and v._asc_md_cast == p.origin_cast
        and v._asc_md_born_at == p.born
        and finite(p.born)
        and G.GetTime() - p.born < 24
end
local function identity(c, p)
    return p and c.active and c.chain == "C3" and c.c3 == p and c.cast == p.cast and living(c.inst)
end

function M.Plan(c, target)
    local x, z = point(c.inst)
    local tx, tz = point(target)
    local dx, dz, d = unit(tx - x, tz - z)
    if not dx or d < 5 or d > 12 then
        return nil, "C3-target-distance"
    end
    local p = { x = x, z = z, tx = tx, tz = tz, dx = dx, dz = dz, length = 12 }
    local v = c.column
    if
        c:ColumnValid(v, false)
        and not v._asc_md_broken
        and finite(v._asc_md_born_at)
        and G.GetTime() - v._asc_md_born_at <= 14
    then
        local cx, cz = point(v)
        local ix, iz, length = unit(cx - x, cz - z)
        if ix and length >= 2.2 and length <= 12 and c:Path(x, z, cx, cz, 0.4) then
            p.column = v
            p.origin_cast = v._asc_md_cast
            p.born = v._asc_md_born_at
            p.cx, p.cz, p.dx, p.dz, p.length = cx, cz, ix, iz, length
            -- The outward fan is frozen relative to the initial player side,
            -- never sampled from a player approaching to break the source.
            p.fanx, p.fanz = unit(cx - tx, cz - tz)
            if not p.fanx then
                p.fanx, p.fanz = ix, iz
            end
        end
    end
    p.ex, p.ez = x + p.dx * p.length, z + p.dz * p.length
    if not c:Path(x, z, p.ex, p.ez, 0.4) then
        return nil, "C3-world-route-blocked"
    end
    return p
end

function M.RecoverBody(c)
    local p = c.c3
    if not p or p.lowered then
        return
    end
    local limits =
        { asc_md_m1_pre = 12, asc_md_m1_throw = 65, asc_md_m1_post = 28, asc_md_m6_draw = 28, asc_md_m6_cast = 50 }
    local maximum = limits[c.body_name]
    if maximum then
        p.lowered = true
        local f =
            math.max(0, math.min(maximum, math.floor(c.inst.AnimState:GetCurrentAnimationTime() / G.FRAMES + 0.001)))
        c:Body(c.body_name .. "_cancel_" .. f)
        c.inst.AnimState:PushAnimation("idle_loop", true)
    end
end

local function hint(c, x, z, dx, dz)
    local v = c:Own(G.SpawnPrefab("asc_md_face"), "hint")
    if v then
        v.Transform:SetPosition(x, 0, z)
        v.Transform:SetRotation(math.atan2(-dz, dx) / G.DEGREES)
    end
end

function M.Try(c, target)
    local p, reason = M.Plan(c, target)
    if not p then
        c:Trace("root-rejected", { reason = reason })
        return false
    end
    c.cast = c.cast + 1
    c.chain = "C3"
    c.active = true
    c.target = target
    c.c3 = p
    p.cast = c.cast
    p.m1_issued = false
    p.m6_issued = false
    c.c3_shots = {}
    c.hits = {}
    c.damage_source = c:Own(G.SpawnPrefab("asc_md_damage_source"), "source")
    if not c.damage_source then
        c.active = false
        c.c3 = nil
        return false
    end
    local inst = c.inst
    c.brain_owned = inst.brain ~= nil and not inst.brain.stopped
    if c.brain_owned then
        inst.brain:Stop("asc_md")
    end
    inst.components.locomotor:Stop()
    inst:ClearBufferedAction()
    inst.Physics:Stop()
    if target.AddCameraExtraDistance then
        target:AddCameraExtraDistance(inst, 18, "asc_md_cast")
        c.camera_target = target
    end
    inst:ForceFacePoint(p.ex, 0, p.ez)
    inst.sg:GoToState("asc_md_cast")
    inst:SwitchToEightFaced()
    c:Phase("M1-pre", "asc_md_m1_pre")
    hint(c, p.x + p.dx * 2.2, p.z + p.dz * 2.2, p.dx, p.dz)
    c:Trace("C3-commit", {
        axis = { p.dx, p.dz },
        origin = { p.x, p.z },
        endpoint = { p.ex, p.ez },
        range = p.length,
        column = p.column and p.column.GUID or false,
        origin_cast = p.origin_cast or false,
        target_locked = { p.tx, p.tz },
        fan = p.column and { p.fanx, p.fanz } or false,
        physical = 120,
        speed = 16,
        source_damage = 34,
        fan_group_physical = 100,
    })
    return true
end

local function new_shot(c, x, z, dx, dz, length, speed, kind)
    local v = c:Own(G.SpawnPrefab("asc_md_lance"), "c3shot")
    if not v then
        return nil
    end
    v.Transform:SetPosition(x, 0.65, z)
    v.Transform:SetRotation(math.atan2(-dz, dx) / G.DEGREES)
    v.Physics:SetMotorVelOverride(speed, 0, 0)
    if kind == "M6" then
        v.AnimState:SetScale(1.05, 1.05)
    end
    local s = {
        entity = v,
        x = x,
        z = z,
        lastx = x,
        lastz = z,
        dx = dx,
        dz = dz,
        length = length,
        speed = speed,
        kind = kind,
        cast = c.cast,
        born = G.GetTime(),
        done = false,
    }
    c.c3_shots[#c.c3_shots + 1] = s
    return s
end

local function stop_shot(c, s, reason)
    if s.done then
        return
    end
    s.done = true
    if valid(s.entity) then
        s.entity.Physics:ClearMotorVelOverride()
        s.entity.Physics:Stop()
        s.entity:Remove()
    end
    c:Trace(
        "C3-projectile-end",
        { kind = s.kind, projectile = s.entity.GUID, reason = reason, actual_travel = s.travel or 0, range = s.length }
    )
end

function M.Launch(c)
    local p = c.c3
    if not identity(c, p) or p.m1_issued then
        return
    end
    p.m1_issued = true
    c:ClearHints()
    if p.column and not source_valid(c, p) then
        p.cancelled = true
        p.reason = "C3-source-lost-before-launch"
        p.recover_seconds = 4
        return c:Recover(p.reason, 4)
    end
    p.shot = new_shot(c, p.x + p.dx * 1.65, p.z + p.dz * 1.65, p.dx, p.dz, p.length - 1.65, 16, "M1")
    if not p.shot then
        p.cancelled = true
        return c:Recover("M1-projectile-spawn-failure", 3.2)
    end
    c.inst.SoundEmitter:PlaySound("rifts3/mutated_deerclops/ice_throw_f47")
    c:Trace("M1-release", {
        projectile = p.shot.entity.GUID,
        column = p.column and p.column.GUID or false,
        origin_cast = p.origin_cast or false,
        endpoint = { p.ex, p.ez },
        speed = 16,
        physical = 120,
    })
end

-- Narrow native resource damage, separate from Damage's own-resource filter.
function M.HitColumn(c, s, x, z)
    local p = c.c3
    if not p or not identity(c, p) or p.e03 or s ~= p.shot or s.cast ~= c.cast or not source_valid(c, p) then
        return false
    end
    local v = p.column
    local source = c.damage_source
    if
        not valid(source)
        or source._asc_md_owner ~= c.inst
        or source._asc_md_encounter ~= c.encounter
        or source._asc_md_cast ~= c.cast
    then
        return false
    end
    local health = v.components.health
    local before = health.currenthealth
    local landed = false
    local health_events = 0
    source.Transform:SetPosition(c.inst.Transform:GetWorldPosition())
    local function attacked(_, data)
        if
            data
            and data.attacker == source
            and not data.redirected
            and (data.damageresolved or data.damage or 0) > 0
        then
            landed = true
        end
    end
    local function changed()
        health_events = health_events + 1
    end
    v:ListenForEvent("attacked", attacked)
    v:ListenForEvent("healthdelta", changed)
    local ok, err = pcall(function()
        v.components.combat:GetAttacked(source, 34)
    end)
    v:RemoveEventCallback("attacked", attacked)
    v:RemoveEventCallback("healthdelta", changed)
    if not ok then
        error(err)
    end
    local after = valid(v) and v.components.health == health and health.currenthealth or false
    local qualified = identity(c, p)
        and source_valid(c, p)
        and landed
        and finite(before)
        and finite(after)
        and before > after
        and after > 0
        and health_events == 1
        and math.abs(before - after - 34) < 0.0001
    c:Trace("M1-column-hit", {
        projectile = s.entity.GUID,
        column = v.GUID,
        origin_cast = p.origin_cast,
        x = x,
        z = z,
        before_hp = before,
        after_hp = after,
        physical = 34,
        direct_hit = landed,
        health_events = health_events,
        qualified = qualified or false,
    })
    if qualified then
        local cx, cz = point(v)
        p.e03 = {
            cast = c.cast,
            column = v.GUID,
            projectile = s.entity.GUID,
            before = before,
            after = after,
            origin_cast = p.origin_cast,
            born = p.born,
            x = x,
            z = z,
            source_x = cx,
            source_z = cz,
        }
        c:Trace("E03", p.e03)
    else
        p.cancelled = true
        p.reason = "E03-no-living-current-hit"
        p.recover_seconds = 4
    end
    return qualified
end

function M.SourceBroken(c, v, reason)
    local p = c.c3
    if not p or v ~= p.column or p.cast ~= c.cast then
        return
    end
    if p.consuming and p.consuming.column == v and p.consuming.cast == c.cast and p.consuming.once then
        p.consuming.once = false
        p.consume_notified = true
        c:Trace("M6-source-consumed", { column = v.GUID, origin_cast = p.origin_cast })
        return
    end
    p.cancelled = true
    p.e03 = nil
    p.reason = "C3-source-broken"
    p.recover_seconds = 4
    c:ClearHints()
    if not p.m1_issued then
        c:Recover(p.reason, 4)
    elseif c.phase == "M6-draw" then
        c:Recover(p.reason, 4)
    end
end

local function release_fan(c)
    local p = c.c3
    local e = p.e03
    if p.m6_issued then
        return
    end
    if
        p.cancelled
        or not e
        or e.cast ~= c.cast
        or e.column ~= (p.column and p.column.GUID)
        or e.origin_cast ~= p.origin_cast
        or e.born ~= p.born
        or not source_valid(c, p)
        or not ColumnHealth.IsDamaged(p.column)
    then
        p.cancelled = true
        return c:Recover("M6-no-current-source", 4)
    end
    local x, z = point(p.column)
    if (x - e.source_x) ^ 2 + (z - e.source_z) ^ 2 > 0.15 ^ 2 then
        p.cancelled = true
        return c:Recover("M6-source-moved-after-hit", 4)
    end
    p.m6_issued = true
    p.e03 = nil
    p.consuming = { cast = c.cast, column = p.column, once = true }
    p.column._asc_md_consume_fx_scale = 0.4
    p.column:Break("M6-consume")
    if valid(p.column) then
        p.column._asc_md_consume_fx_scale = nil
    end
    p.consuming = nil
    if not identity(c, p) or not p.consume_notified then
        return c:Recover("M6-consume-failure", 4)
    end
    c:ClearHints()
    local issued = 0
    for _, angle in ipairs({ -25, 0, 25 }) do
        local rad = angle * G.DEGREES
        local co, si = math.cos(rad), math.sin(rad)
        local dx, dz = p.fanx * co - p.fanz * si, p.fanx * si + p.fanz * co
        if new_shot(c, x, z, dx, dz, 10, 14, "M6") then
            issued = issued + 1
        end
    end
    c:Trace("M6-release", {
        column = p.column.GUID,
        source_position = { x, z },
        issued = issued,
        fan = { p.fanx, p.fanz },
        angles = { -25, 0, 25 },
        range = 10,
        speed = 14,
        group_physical_cap = 100,
    })
    c.inst.SoundEmitter:PlaySound(c.inst.sounds and c.inst.sounds.swipe or "dontstarve/creatures/deerclops/swipe")
    c.inst.SoundEmitter:PlaySound("dontstarve_DLC001/common/iceboulder_smash", nil, 0.6)
    c:Phase("M6-cast", "asc_md_m6_cast")
end

function M.Hazards(c, dt)
    local active = {}
    for _, s in ipairs(c.c3_shots or {}) do
        if not s.done then
            if not valid(s.entity) then
                stop_shot(c, s, "expired")
            elseif
                s.cast ~= c.cast
                or s.entity._asc_md_owner ~= c.inst
                or s.entity._asc_md_cast ~= s.cast
                or s.entity._asc_md_encounter ~= c.encounter
            then
                stop_shot(c, s, "identity-lost")
            elseif G.GetTime() - s.born >= 1.2 then
                stop_shot(c, s, "lifetime")
            else
                local x, z = point(s.entity)
                s.travel = (x - s.x) * s.dx + (z - s.z) * s.dz
                local p = c.c3
                local column_hit = false
                if s.kind == "M1" and p and p.column and source_valid(c, p) then
                    local cx, cz = point(p.column)
                    column_hit = c.Segment(cx, cz, s.lastx, s.lastz, x, z, 0.55 + 0.1)
                end
                if s.travel > s.length + 0.08 then
                    stop_shot(c, s, "range-overshoot")
                elseif (x - s.lastx) ^ 2 + (z - s.lastz) ^ 2 > 1e-8 and not c:Path(s.lastx, s.lastz, x, z, 0.15) then
                    stop_shot(c, s, "world-obstacle")
                else
                    c:Sweep(
                        s.lastx,
                        s.lastz,
                        x,
                        z,
                        s.kind == "M1" and 0.38 or 0.32,
                        s.kind == "M1" and 120 or 100,
                        s.kind .. "-" .. s.cast
                    )
                    if c.c3_shots == nil or not living(c.inst) then
                        return
                    end
                    if column_hit then
                        if identity(c, p) then
                            M.HitColumn(c, s, x, z)
                        end
                        stop_shot(c, s, "selected-column-contact")
                    elseif s.length - s.travel <= s.speed * dt + 0.04 then
                        stop_shot(c, s, "committed-end")
                    else
                        local speed = math.min(s.speed, math.max(0, s.length - s.travel) / dt)
                        local nx, nz = x + s.dx * speed * dt, z + s.dz * speed * dt
                        if not c:Path(x, z, nx, nz, 0.15) then
                            stop_shot(c, s, "world-obstacle")
                        else
                            s.entity.Physics:SetMotorVelOverride(speed, 0, 0)
                        end
                    end
                    if not s.done then
                        c:Trace("C3-projectile-position", {
                            kind = s.kind,
                            projectile = s.entity.GUID,
                            x = x,
                            z = z,
                            travel = s.travel,
                            maximum = s.length,
                            speed = s.speed,
                        })
                    end
                    s.lastx, s.lastz = x, z
                end
            end
        end
        if not s.done then
            active[#active + 1] = s
        end
    end
    c.c3_shots = active
    if not c.active and #active == 0 then
        c:ClearCamera()
    end
end

function M.Update(c, dt)
    local p = c.c3
    local t = G.GetTime() - c.phase_at
    if c.phase == "recover" then
        if t >= c.recovery_seconds and #c.c3_shots == 0 then
            c:End("complete")
        end
        return
    end
    if not p then
        return c:Recover("C3-state-lost", 4)
    end
    if p.column and not p.m6_issued and not source_valid(c, p) and not p.cancelled then
        M.SourceBroken(c, p.column, "invalid-source")
        if c.phase == "recover" then
            return
        end
    end
    if c.phase == "M1-pre" and t >= 0.4 then
        c:Phase("M1-throw", "asc_md_m1_throw")
    elseif c.phase == "M1-throw" then
        if t >= 60 * G.FRAMES and not p.m1_issued then
            M.Launch(c)
        end
        if c.phase == "M1-throw" and t >= 65 * G.FRAMES then
            c:Phase("M1-post", "asc_md_m1_post")
        end
    elseif c.phase == "M1-post" and t >= 29 * G.FRAMES and #c.c3_shots == 0 then
        if p.cancelled then
            c:Recover(p.reason or "C3-cancelled", p.recover_seconds or 4)
        elseif p.e03 and source_valid(c, p) then
            local x, z = point(p.column)
            c:ClearHints()
            for _, angle in ipairs({ -25, 0, 25 }) do
                local rad = angle * G.DEGREES
                local co, si = math.cos(rad), math.sin(rad)
                local dx, dz = p.fanx * co - p.fanz * si, p.fanx * si + p.fanz * co
                hint(c, x + dx * 0.65, z + dz * 0.65, dx, dz)
            end
            c:Phase("M6-draw", "asc_md_m6_draw")
        else
            c:Recover("M1-single-finished", 3.2)
        end
    elseif c.phase == "M6-draw" and t >= 0.95 then
        release_fan(c)
    elseif c.phase == "M6-cast" and t >= 51 * G.FRAMES and #c.c3_shots == 0 then
        c:Recover("M6-finished", 3.6)
    end
end

return M
