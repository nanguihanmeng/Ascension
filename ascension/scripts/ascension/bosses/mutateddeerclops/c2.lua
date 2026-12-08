-- Main-agent authored body contact, finite push and one committed icefire side.
local G = rawget(_G, "GLOBAL") or _G
local ColumnHealth = require("ascension.bosses.mutateddeerclops.column_health")
local M = {}
local PUSH_SPEED = 1.65 -- Native contact impulse needs headroom below the strict 1.8m/s position cap.
local FIRE_RADIUS = 0.65 * 1.5
local function valid(v)
    return v and v:IsValid()
end
local function point(v)
    local x, _, z = v.Transform:GetWorldPosition()
    return x, z
end
local function unit(x, z)
    local d = math.sqrt(x * x + z * z)
    if d < 0.001 then
        return nil
    end
    return x / d, z / d, d
end
local function frame(c, limit)
    return math.max(0, math.min(limit, math.floor(c.inst.AnimState:GetCurrentAnimationTime() / G.FRAMES + 0.001)))
end
local function finite(v)
    return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end
local function current_result(c)
    local p = c.c2
    local r = p and p.result
    if
        not r
        or r.cast ~= c.cast
        or r.column ~= p.column.GUID
        or not p.contacted
        or not finite(r.x)
        or not finite(r.z)
        or not finite(r.displacement)
        or not finite(p.pushx)
        or not finite(p.pushz)
        or r.displacement < 0.35
        or r.displacement > 2.2
        or r.side ~= p.side
    then
        return false
    end
    local x, z = point(p.column)
    return (x - r.x) ^ 2 + (z - r.z) ^ 2 <= 0.15 ^ 2
        and math.abs((r.x - p.pushx) * p.dx + (r.z - p.pushz) * p.dz - r.displacement) <= 0.05
end

function M.Plan(c, target)
    local column = c.column
    if not c:ColumnValid(column, false) then
        return nil, "C2-no-source"
    end
    if not column._asc_md_born_at or G.GetTime() - column._asc_md_born_at > 14 then
        return nil, "C2-source-near-expiry"
    end
    local scale = c.inst.Transform:GetScale()
    if not finite(scale) or scale <= 0 then
        return nil, "C2-invalid-body-scale"
    end
    local x, z = point(c.inst)
    local cx, cz = point(column)
    local dx, dz, d = unit(cx - x, cz - z)
    if not dx or d < 1.0 or d > 5.8 then
        return nil, "C2-contact-route-distance"
    end
    local tx, tz = point(target)
    local targetd = (tx - x) ^ 2 + (tz - z) ^ 2
    if targetd < 2 ^ 2 or targetd > 10 ^ 2 then
        return nil, "C2-target-distance"
    end
    local nx, nz = -dz, dx
    local side = (tx - cx) * nx + (tz - cz) * nz >= 0 and 1 or -1
    local ex, ez = cx + dx * 2.2, cz + dz * 2.2
    if
        (d > 1.17 and not c:Path(x, z, cx - dx * 1.1, cz - dz * 1.1, 0.5))
        or not c:Path(cx, cz, ex, ez, 0.55)
        or not c:Path(cx + nx * 1.7, cz + nz * 1.7, ex + nx * 1.7, ez + nz * 1.7, 0.5)
        or not c:Path(cx - nx * 1.7, cz - nz * 1.7, ex - nx * 1.7, ez - nz * 1.7, 0.5)
    then
        return nil, "C2-blocked-or-no-open-corridor"
    end
    return {
        x = x,
        z = z,
        cx = cx,
        cz = cz,
        dx = dx,
        dz = dz,
        nx = nx,
        nz = nz,
        side = side,
        ex = ex,
        ez = ez,
        column = column,
        body_scale = scale,
    }
end

function M.Stop(c)
    if valid(c.inst) and c.inst.Physics then
        c.inst.Physics:ClearMotorVelOverride()
        c.inst.Physics:Stop()
    end
    local v = c.c2 and c.c2.column
    if valid(v) and v.Physics then
        v.Physics:ClearMotorVelOverride()
        v.Physics:Stop()
        v.Physics:SetMass(0)
    end
end

function M.RecoverBody(c)
    if c.c2 and c.c2.body_lowered then
        return
    end
    local name = c.body_name or ""
    local limits = {
        asc_md_push_pre = 20,
        asc_md_push_walk_bridge = 11,
        asc_md_push_walk = 47,
        asc_md_push_loop = 47,
        asc_md_push_contact = 17,
        asc_md_edge_windup = 35,
        asc_md_edge_cast = 47,
    }
    if limits[name] then
        c.c2.body_lowered = true
        c:Body(name .. "_cancel_" .. frame(c, limits[name]))
        c.inst.AnimState:PushAnimation("idle_loop", true)
    elseif name:match("^asc_md_push_stop_%d+$") then
        c.c2.body_lowered = true
        -- Continue the remaining <=0.5s lowering; its final pose is exactly
        -- contact[0], so a mid-stop break never jumps to another leg stance.
        c.inst.AnimState:PushAnimation("asc_md_push_contact_cancel_0", false)
        c.inst.AnimState:PushAnimation("idle_loop", true)
    end
end

local function stop_pose(c, nextphase)
    local f = frame(c, 47)
    M.Stop(c)
    c:Phase(nextphase, "asc_md_push_stop_" .. f)
end

local function hint(c)
    local p = c.c2
    c:ClearHints()
    local v = c:Own(G.SpawnPrefab("asc_md_face"), "hint")
    if v then
        v.Transform:SetPosition(p.ex, 0, p.ez)
        v.Transform:SetRotation(math.atan2(-p.dz, p.dx) / G.DEGREES)
    end
end

function M.Try(c, target)
    local p, reason = M.Plan(c, target)
    if not p then
        c:Trace("root-rejected", { reason = reason })
        return false
    end
    local inst = c.inst
    c.cast = c.cast + 1
    c.chain = "C2"
    c.active = true
    c.target = target
    c.c2 = p
    c.hits = {}
    c.edge_hazards = {}
    c.damage_source = c:Own(G.SpawnPrefab("asc_md_damage_source"), "source")
    if not c.damage_source then
        c.active = false
        return false
    end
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
    inst:ForceFacePoint(p.cx, 0, p.cz)
    inst.sg:GoToState("asc_md_cast")
    inst:SwitchToEightFaced()
    if not p.column._asc_md_tall then
        p.column._asc_md_tall = true
        p.column._asc_md_tall_until = G.GetTime() + 0.7
        local damaged = ColumnHealth.IsDamaged(p.column)
        p.column.AnimState:SetFinalOffset(1)
        p.column.AnimState:PlayAnimation(damaged and "asc_md_push_column_damaged_grow" or "asc_md_push_column_grow")
        p.column.AnimState:PushAnimation(damaged and "asc_md_push_column_damaged" or "asc_md_push_column", true)
    end
    c:Phase("M4-pre", "asc_md_push_pre")
    hint(c)
    c:Trace("C2-commit", {
        column = p.column.GUID,
        origin_cast = p.column._asc_md_cast,
        start = { p.cx, p.cz },
        axis = { p.dx, p.dz },
        push_hint = { p.ex, p.ez },
        entry_side = p.side,
        maximum = 2.2,
        speed = PUSH_SPEED,
        speed_cap = 1.8,
        body_motor = PUSH_SPEED / p.body_scale,
        body_scale = p.body_scale,
        minimum_for_E02 = 0.35,
        ordinary_corridors = 2,
    })
    return true
end

function M.Cancel(c, reason, seconds)
    if c.phase == "recover" then
        return
    end
    M.Stop(c)
    M.RecoverBody(c)
    c:ClearHints()
    c.c2.cancelled = true
    c.c2.pending_reason = reason
    c.c2.pending_seconds = seconds
    if #c.edge_hazards > 0 then
        c:Phase("M5-drain")
    else
        c:Recover(reason, seconds)
    end
end

function M.SourceBroken(c)
    return M.Cancel(c, "C2-source-broken", 3.8)
end

local function target_point(c)
    local p = c.c2
    local target = p.fire_target
    if
        not valid(target)
        or not target:HasTag("player")
        or target:HasTag("playerghost")
        or not target.components.health
        or target.components.health:IsDead()
    then
        return nil, "M5-target-lost"
    end
    if not current_result(c) then
        return nil, "E02-no-current-push-result"
    end
    local x, z = point(target)
    if not finite(x) or not finite(z) then
        return nil, "M5-invalid-target-position"
    end
    if (x - p.result.x) ^ 2 + (z - p.result.z) ^ 2 > 8 ^ 2 then
        return nil, "M5-target-outside-source-range"
    end
    return { x = x, z = z }
end

local function track_warning(c)
    local p = c.c2
    local pos, reason = target_point(c)
    if not pos or not valid(p.warning) then
        M.Cancel(c, reason or "M5-warning-lost", 3.8)
        return false
    end
    p.warning.Transform:SetPosition(pos.x, 0, pos.z)
    if not p.follow_at or G.GetTime() - p.follow_at >= 0.2 then
        p.follow_at = G.GetTime()
        c:Trace("M5-foot-follow", {
            target = p.fire_target.GUID,
            x = pos.x,
            z = pos.z,
            radius = FIRE_RADIUS,
            source = { p.result.x, p.result.z },
            source_range = 8,
        })
    end
    return true
end

local function begin_warning(c)
    local p = c.c2
    -- The natural doattack target identity is locked for this cast. Follow its
    -- feet only until eruption; death/disconnection never selects another one.
    p.fire_target = c.target
    p.emitted = 0
    local pos, reason = target_point(c)
    if not pos then
        M.Cancel(c, reason, 3.8)
        return false
    end
    c:ClearHints()
    p.warning = c:Own(G.SpawnPrefab("asc_md_firewarning"), "hint")
    if not p.warning then
        M.Cancel(c, "M5-warning-spawn-failure", 3.8)
        return false
    end
    p.warning.Transform:SetPosition(pos.x, 0, pos.z)
    return track_warning(c)
end

local function flame(c)
    local p = c.c2
    if not c:ColumnValid(p.column, false) or p.column._asc_md_owner ~= c.inst then
        return M.SourceBroken(c)
    end
    local pos, reason = target_point(c)
    if not pos then
        return M.Cancel(c, reason, 3.8)
    end
    local x, z = pos.x, pos.z
    local entity = c:Own(G.SpawnPrefab("asc_md_edgefire"), "edgefire")
    if not entity then
        return M.Cancel(c, "M5-spawn-failure", 3.8)
    end
    entity.Transform:SetPosition(x, 0, z)
    p.emitted = 1
    p.warning.Transform:SetPosition(x, 0, z)
    p.warning.AnimState:SetMultColour(1, 1, 1, 0.8)
    for _, entry in ipairs(c.objects) do
        if entry.entity == p.warning then
            entry.kind = "firemark"
        end
    end
    c.edge_hazards[#c.edge_hazards + 1] = {
        entity = entity,
        marker = p.warning,
        cast = c.cast,
        born = G.GetTime(),
        damage_at = G.GetTime() + 0.4,
        expire = G.GetTime() + 0.65,
        x = x,
        z = z,
        radius = FIRE_RADIUS,
    }
    c:Trace("M5-segment", {
        index = 1,
        x = x,
        z = z,
        column = p.column.GUID,
        lifetime = 0.65,
        damage_delay = 0.4,
        source_cast = p.result.cast,
        source_position = { p.result.x, p.result.z },
        target = p.fire_target.GUID,
        radius = FIRE_RADIUS,
        position_locked = true,
        physical_cap = 90,
    })
end

function M.Hazards(c)
    local active = {}
    for _, h in ipairs(c.edge_hazards or {}) do
        if valid(h.entity) and h.cast == c.cast and G.GetTime() < h.expire then
            active[#active + 1] = h
            for _, v in
                ipairs(
                    G.GetTime() >= h.damage_at
                            and G.TheSim:FindEntities(
                                h.x,
                                0,
                                h.z,
                                3,
                                { "_combat" },
                                { "INLIMBO", "FX", "playerghost", "asc_md_owned" }
                            )
                        or {}
                )
            do
                if valid(v) then
                    local x, z = point(v)
                    if (x - h.x) ^ 2 + (z - h.z) ^ 2 <= (h.radius + v:GetPhysicsRadius(0)) ^ 2 then
                        c:Damage(v, 90, "M5-edge-" .. c.cast)
                    end
                end
            end
        else
            if valid(h.entity) then
                h.entity:Remove()
            end
            if valid(h.marker) then
                h.marker:Remove()
            end
        end
    end
    c.edge_hazards = active
    if not c.active and #active == 0 then
        c:ClearCamera()
    end
end

function M.Update(c, dt)
    local p = c.c2
    local t = G.GetTime() - c.phase_at
    if c.phase == "recover" then
        if t >= c.recovery_seconds and #c.edge_hazards == 0 then
            c:End("complete")
        end
        return
    end
    if c.phase == "M5-drain" then
        if #c.edge_hazards == 0 then
            c:Recover(p.pending_reason or "M5-finished", p.pending_seconds or 3.5)
        end
        return
    end
    if not c:ColumnValid(p.column, false) then
        return M.SourceBroken(c)
    end
    if (c.phase == "M5-windup" or c.phase == "M5-cast") and p.emitted == 0 and not track_warning(c) then
        return
    end
    local cx, cz = point(p.column)
    if c.phase == "M4-pre" and t >= 0.7 then
        c:Phase("M4-walk-bridge", "asc_md_push_walk_bridge")
    elseif c.phase == "M4-walk-bridge" and t >= 0.4 then
        c:Phase("M4-approach", "asc_md_push_walk")
        c.inst.AnimState:PushAnimation("asc_md_push_walk", true)
    elseif c.phase == "M4-approach" then
        local bx, bz = point(c.inst)
        local along = (cx - bx) * p.dx + (cz - bz) * p.dz
        local lateral = math.abs((cx - bx) * p.nx + (cz - bz) * p.nz)
        if along <= 1.17 and along >= 0.85 and lateral <= 0.25 then
            p.contacted = true
            stop_pose(c, "M4-contact-stop")
            c:Trace("M4-contact", {
                column = p.column.GUID,
                distance = math.sqrt((cx - bx) ^ 2 + (cz - bz) ^ 2),
                boss = { bx, bz },
                source = {
                    cx,
                    cz,
                },
            })
        elseif t > 2.5 or lateral > 0.35 or not c:Path(bx, bz, bx + p.dx * 0.15, bz + p.dz * 0.15, 0.5) then
            M.Stop(c)
            return c:Recover("M4-contact-obstacle-or-timeout", 3.8)
        else
            c.inst.Physics:SetMotorVelOverride(math.min(3, math.max(0, along - 1.1) / dt) / p.body_scale, 0, 0)
        end
    elseif c.phase == "M4-contact-stop" and t >= 0.5 then
        c:Phase("M4-brace", "asc_md_push_contact")
    elseif c.phase == "M4-brace" and t >= 0.6 then
        c:Phase("M4-push-bridge", "asc_md_push_walk_bridge")
    elseif c.phase == "M4-push-bridge" and t >= 0.4 then
        if not p.contacted then
            return c:Recover("M4-no-body-contact", 3.8)
        end
        p.pushx, p.pushz = cx, cz
        p.lastx, p.lastz = cx, cz
        p.push_at = G.GetTime()
        p.column.Physics:SetMass(40)
        p.column.Physics:SetFriction(1)
        p.column.Physics:SetDamping(5)
        p.column.Transform:SetRotation(math.atan2(-p.dz, p.dx) / G.DEGREES)
        c:Phase("M4-push", "asc_md_push_loop")
        c.inst.AnimState:PushAnimation("asc_md_push_loop", true)
    elseif c.phase == "M4-push" then
        local bx, bz = point(c.inst)
        local distance = (cx - p.pushx) * p.dx + (cz - p.pushz) * p.dz
        local gap = math.sqrt((cx - bx) ^ 2 + (cz - bz) ^ 2)
        local lateral = math.abs((cx - p.pushx) * p.nx + (cz - p.pushz) * p.nz)
        c:Sweep(p.lastx, p.lastz, cx, cz, 0.65, 90, "M4-push-" .. c.cast)
        p.lastx, p.lastz = cx, cz
        c:Trace("M4-position", {
            x = cx,
            z = cz,
            boss_x = bx,
            boss_z = bz,
            travel = distance,
            contact_gap = gap,
            lateral = lateral,
            requested_speed = PUSH_SPEED,
            speed_cap = 1.8,
            body_motor = PUSH_SPEED / p.body_scale,
            body_scale = p.body_scale,
        })
        local reason = (gap > 1.45 or gap < 0.65 or lateral > 0.25) and "contact-lost"
            or distance >= 2.2 - 1.8 * dt - 0.1 and "maximum"
            or t >= 1.8 and "bounded-timeout"
            or not c:Path(cx, cz, cx + p.dx * 0.15, cz + p.dz * 0.15, 0.55) and "obstacle"
        if reason then
            p.stop_reason = reason
            p.displacement = distance
            stop_pose(c, "M4-stop")
        else
            p.column.Physics:SetMotorVelOverride(PUSH_SPEED, 0, 0)
            c.inst.Physics:SetMotorVelOverride(PUSH_SPEED / p.body_scale, 0, 0)
        end
    elseif c.phase == "M4-stop" and t >= 0.5 then
        local distance = (cx - p.pushx) * p.dx + (cz - p.pushz) * p.dz
        if
            not p.contacted
            or not p.displacement
            or p.displacement < 0.35
            or distance < 0.35
            or distance > 2.2
            or p.stop_reason == "contact-lost"
        then
            return c:Recover("E02-no-legal-push-result", 3.8)
        end
        p.result = { cast = c.cast, column = p.column.GUID, x = cx, z = cz, displacement = distance, side = p.side }
        c:Trace("E02", {
            column = p.column.GUID,
            x = cx,
            z = cz,
            displacement = distance,
            stop_reason = p.stop_reason,
            axis = { p.dx, p.dz },
            side = p.side,
            physical_result = true,
        })
        if not begin_warning(c) then
            return
        end
        c:Phase("M5-windup", "asc_md_edge_windup")
    elseif c.phase == "M5-windup" and t >= 1.2 then
        c:Phase("M5-cast", "asc_md_edge_cast")
    elseif c.phase == "M5-cast" then
        if p.emitted == 0 and t >= 0.4 then
            flame(c)
        end
        if c.phase == "M5-cast" and p.emitted == 1 and #c.edge_hazards == 0 and t >= 1.95 then
            c:Recover("M5-finished", 3.5)
        end
    end
end

return M
