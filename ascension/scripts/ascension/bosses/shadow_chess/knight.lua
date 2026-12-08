local origin = require("ascension.bosses.shadow_chess.origin")
local geo = require("ascension.bosses.shadow_chess.geometry")
local sample = require("ascension.bosses.shadow_chess.combat_fx")
local M, h = {}, nil
local K1, K2, REST = "asc_chess_knight_solo_k1", "asc_chess_knight_solo_k2", "asc_chess_knight_solo_rest"
local K3, K4 = "asc_chess_knight_solo_k3", "asc_chess_knight_solo_k4"
local K5, K6 = "asc_chess_knight_solo_k5", "asc_chess_knight_solo_k6"
local TRACE = origin.Trace
local AMBER, CLAY = { 1, 0.57, 0.24, 0.94 }, { 0.94, 0.42, 0.22, 0.81 }
local BITE, TURN = 40 * math.pi / 180, math.pi / 4
local BACK = 50 * math.pi / 180

local function current(inst, round)
    return h.current(round) and round.knight == inst and round.group.phase == "knight-solo" and h.eligible(inst, 3)
end

local function targetable(inst, round)
    return current(inst, round)
        and inst.components.combat.target == round.target
        and h.player(round.target, inst)
        and geo.DistSq(geo.Point(round.target), round.plan.a) <= 17 ^ 2
end

local function axis(a, dx, dz, length)
    return { a = a, b = geo.Offset(a, dx, dz, length), dx = dx, dz = dz, nx = -dz, nz = dx, length = length }
end

local function paint(round, list, tag, point, scale, colour, glow)
    local fx = h.effect(round, list, tag, point)
    if fx then
        fx.Transform:SetScale(scale, scale, scale)
        fx.AnimState:SetMultColour(unpack(colour))
        fx.AnimState:SetAddColour(glow * colour[1], glow * colour[2], glow * colour[3], 0)
    end
    return fx
end

local function danger_end(inst, round)
    if not round.danger then
        return
    end
    TRACE(inst, "danger-end", round, { beat = round.danger })
    round.danger, round.sweep, round.tip = nil, nil, nil
    h.clear(round.edgefx)
    sample.EndFront(round, "claw")
end

function M.Remove(inst, round, reason)
    if not h.attached(round) then
        return
    end
    h.stop(inst)
    inst.Transform:SetFourFaced()
    inst.SoundEmitter:KillSound("asc_chess_beat")
    danger_end(inst, round)
    for _, list in ipairs({ round.footfx, round.edgefx, round.overlays }) do
        h.clear(list)
    end
    sample.Clear(h, round)
    local group = round.group
    group.round = nil
    if reason == "idle" and round.rest_until and GetTime() >= round.rest_until then
        group.knight_native_due = true
    end
    TRACE(inst, "released", round, { beat = round.beat, reason = reason })
end

function M.Recover(inst, round, reason)
    if not h.attached(round) or round.rest_until then
        return
    end
    h.stop(inst)
    danger_end(inst, round)
    for _, list in ipairs({ round.footfx, round.edgefx, round.overlays }) do
        h.clear(list)
    end
    round.rest_until = GetTime() + 2
    TRACE(inst, "quiet", round, { beat = round.beat, seconds = 2, until_time = round.rest_until, reason = reason })
    if origin.Alive(inst) then
        inst.sg:GoToState(REST, round)
    end
end

local function plant_move(inst, path, max_speed)
    local p = geo.Point(inst)
    local along, side = geo.Project(path, p)
    local remaining = path.length - along
    if math.abs(p.y) > 0.2 or math.abs(side) > 0.16 or remaining < -0.13 then
        h.stop(inst)
        return false
    end
    if remaining <= 0.024 then
        h.stop(inst)
        return true
    end
    h.face(inst, path.dx, path.dz)
    local scale = inst.Transform:GetScale()
    inst.Physics:SetMotorVelOverride(math.min(max_speed, remaining / (2.4 * FRAMES)) / scale, 0, 0)
    return true
end

local function face_arc(inst, beat, dx, dz)
    if beat == "K6" then
        h.face(inst, -dx, -dz)
    else
        h.face(inst, dx, dz)
    end
end

local function open_arc(inst, round, pivot, dx, dz, radius, inner, half_angle, frames, paint_tag, outside_x, outside_z)
    local arc = {
        pivot = pivot,
        dx = dx,
        dz = dz,
        radius = radius,
        inner = inner,
        half_angle = half_angle,
        angle = -half_angle,
        start = GetTime(),
        duration = frames * FRAMES,
        glow = paint_tag,
        outside_x = outside_x,
        outside_z = outside_z,
    }
    round.sweep, round.danger = arc, round.beat
    face_arc(inst, round.beat, geo.Ray(arc, -half_angle))
    TRACE(inst, "solo-go", round, {
        beat = round.beat,
        x = pivot.x,
        z = pivot.z,
        dx = dx,
        dz = dz,
        radius = radius,
        inner = inner,
        half_angle = half_angle,
    })
end

-- One angular segment per SG tick, at most six player candidates, with one moving visual tip.
local function sweep_tick(inst, round)
    local arc = round.sweep
    local now = math.min(1, (GetTime() - arc.start) / arc.duration)
    local angle = -arc.half_angle + 2 * arc.half_angle * now
    local dx, dz = geo.Ray(arc, angle)
    face_arc(inst, round.beat, dx, dz)
    local tip = geo.Offset(arc.pivot, dx, dz, arc.radius * 0.81)
    local fx = round.edgefx[1]
    if fx and fx:IsValid() then
        fx.Transform:SetPosition(tip.x, 0, tip.z)
    else
        h.clear(round.edgefx)
        fx = paint(round, round.edgefx, arc.glow, tip, round.beat == "K1" and 0.74 or 0.68, AMBER, 0.51)
    end
    if fx then
        h.face(fx, dx, dz)
    end
    if (round.beat == "K1" or round.beat == "K2") and angle > arc.angle and GetTime() >= (arc.sample_at or 0) then
        arc.sample_at = GetTime() + 0.086
        sample.Emit(h, round, "claw", tip, -dz, dx)
    end
    for _, victim in ipairs(h.participants(round, inst)) do
        local p = geo.Point(victim)
        local x, z = p.x - arc.pivot.x, p.z - arc.pivot.z
        local local_angle = math.atan2(arc.dx * z - arc.dz * x, arc.dx * x + arc.dz * z)
        local range = x * x + z * z
        if
            math.abs(p.y) <= 0.35
            and range >= arc.inner ^ 2
            and range <= arc.radius ^ 2
            and local_angle >= arc.angle - 0.001
            and local_angle <= angle + 0.001
            and (not round.kick_old or geo.DistSq(p, round.kick_old) > 1.18 ^ 2)
            and (not arc.outside_x or x * arc.outside_x + z * arc.outside_z >= 0)
        then
            h.impact(inst, round, round.beat, victim, p)
        end
        if not h.attached(round) or not origin.Alive(inst) then
            return
        end
    end
    arc.angle = angle
    if now < 1 then
        return
    end
    TRACE(inst, "solo-stop", round, { beat = round.beat, x = arc.pivot.x, z = arc.pivot.z, reason = "sweep-end" })
    danger_end(inst, round)
    if round.beat ~= "K1" then
        M.Recover(inst, round, "outer-lip-done")
    end
end

local function outside_clear(inst, route)
    local p = route.pivot
    local blockers = geo.Blockers(p, 6, inst)
    if not geo.Clear(route.safe.a, route.safe.b, 0.36, blockers) then
        return false
    end
    for i = -1, 1 do
        local dx, dz = geo.Ray(route, i * (route.half_angle or TURN))
        if not geo.Clear(p, geo.Offset(p, dx, dz, 3), 0.15, blockers) then
            return false
        end
    end
    return true
end

function M.Claim(inst, round, token)
    if
        not current(inst, round)
        or not token
        or token ~= round.track
        or token.round ~= round
        or token.owner ~= inst
        or token.generation ~= round.generation
    then
        return nil, "foreign-foot"
    end
    if token.used or GetTime() > token.expires or not token.marker:IsValid() or not targetable(inst, round) then
        return nil, "spent-foot"
    end
    if token.kind ~= round.beat then
        return nil, "foreign-foot"
    end
    local p, k, q = geo.Point(inst), round.plan, token.point
    if token.kind == "K3" then
        if token.distance < 4.98 or next(round.hits.K3) ~= nil or geo.DistSq(p, k.a) > 0.14 ^ 2 then
            return nil, "probe-end-unproven"
        end
        local shoulder = geo.Offset(geo.Offset(k.a, k.dx, k.dz, 0.35), k.nx, k.nz, 1.24 * round.side)
        local safe = geo.Offset(k.a, k.nx, k.nz, -1.05 * round.side)
        local sx, sz, span = geo.Axis(q, shoulder)
        local blockers = geo.Blockers(k.a, 7, inst)
        if
            not geo.Clear(q, shoulder, 0.65, blockers)
            or not geo.Clear(safe, geo.Offset(safe, k.dx, k.dz, 2.5), 0.36, blockers)
        then
            return nil, "other-shoulder-blocked"
        end
        token.used = true
        return axis(q, sx, sz, span)
    elseif token.kind == "K5" then
        if token.distance < 2.25 or geo.DistSq(p, token.finish) > 0.10 ^ 2 then
            return nil, "changed-footing"
        end
        local safe = axis(k.a, round.forward_x, round.forward_z, 2.1)
        local route = {
            pivot = q,
            dx = -round.forward_x,
            dz = -round.forward_z,
            safe = safe,
            half_angle = BACK,
            stand = p,
        }
        if not outside_clear(inst, route) then
            return nil, "old-shoulder-blocked"
        end
        token.used = true
        round.kick_old = k.a
        return route
    elseif token.kind ~= "K1" then
        return nil, "foreign-foot"
    end
    if token.distance < 1 or geo.DistSq(p, token.finish) > 0.15 ^ 2 then
        return nil, "foot-not-departed"
    end
    local side = token.dx * k.nx + token.dz * k.nz >= 0 and 1 or -1
    local ox, oz = k.nx * side, k.nz * side
    local stand = geo.Offset(geo.Offset(q, k.dx, k.dz, -0.88), ox, oz, 0.42)
    local pivot = geo.Offset(stand, ox, oz, 0.48)
    local dx, dz = ox * 0.985 + k.dx * 0.1725543393, oz * 0.985 + k.dz * 0.1725543393
    local safe = axis(geo.Offset(q, ox, oz, -0.35), -k.dx, -k.dz, 2.25)
    local route = { stand = stand, pivot = pivot, dx = dx, dz = dz, ox = ox, oz = oz, safe = safe }
    local ix, iz, length = geo.Axis(p, stand)
    if length > 1.13 or not geo.Clear(p, stand, 0.55, geo.Blockers(p, 4, inst)) or not outside_clear(inst, route) then
        return nil, "outer-foot-blocked"
    end
    route.approach = axis(p, ix, iz, length)
    token.used = true
    return route
end

local function departure(inst, round, p, distance)
    h.stop(inst)
    local at = round.footpoint
    local mark = paint(round, round.footfx, "lifted_hoof", at, 1.23, AMBER, 0.69)
    if not mark then
        M.Recover(inst, round, "foot-resource")
        return
    end
    local dx, dz = geo.Axis(round.retreat.a, p)
    h.face(mark, dx, dz)
    local token = {
        kind = "K1",
        owner = inst,
        round = round,
        generation = round.generation,
        point = at,
        dx = dx,
        dz = dz,
        distance = distance,
        finish = p,
        marker = mark,
        expires = GetTime() + 0.8,
    }
    round.track = token
    TRACE(inst, "solo-track", round, {
        kind = "K1",
        x = at.x,
        z = at.z,
        from_x = round.retreat.a.x,
        from_z = round.retreat.a.z,
        end_x = p.x,
        end_z = p.z,
        dx = dx,
        dz = dz,
        distance = distance,
        foot = mark.GUID,
    })
    local route, why = M.Claim(inst, round, token)
    if not route then
        M.Recover(inst, round, why)
        return
    end
    round.route, round.beat = route, "K2"
    inst.sg:GoToState(K2, round)
end

local function retreat(inst, round)
    if not targetable(inst, round) or round.sweep then
        M.Recover(inst, round, "retreat-invalid")
        return
    end
    local p, k = geo.Point(inst), round.plan
    local blockers = geo.Blockers(p, 4, inst)
    for side = 1, -1, -2 do
        local dx, dz = -0.64 * k.dx + side * 0.7683749085 * k.nx, -0.64 * k.dz + side * 0.7683749085 * k.nz
        local path = axis(p, dx, dz, 1.17)
        if geo.Clear(p, path.b, 0.52, blockers) then
            round.retreat, round.still = path, 0
            inst.AnimState:PlayAnimation("asc_chess_knight_unweight")
            h.face(inst, dx, dz)
            return
        end
    end
    M.Recover(inst, round, "retreat-blocked")
end

local function first_tick(inst)
    local round = h.active(inst)
    if not current(inst, round) then
        return
    end
    if round.sweep then
        sweep_tick(inst, round)
        return
    end
    if not targetable(inst, round) then
        M.Recover(inst, round, "near-target-lost")
        return
    end
    local path = round.retreat
    if not path then
        if not round.body and not plant_move(inst, round.plan, 4.8) then
            M.Recover(inst, round, "plant-shifted")
        end
        return
    end
    if not plant_move(inst, path, 4.7) then
        M.Recover(inst, round, "retreat-off-axis")
        return
    end
    local p = geo.Point(inst)
    local along = geo.Project(path, p)
    if along >= 1.075 then
        h.stop(inst)
        round.still = round.last and geo.DistSq(p, round.last) <= 0.025 ^ 2 and round.still + 1 or 0
        if round.still >= 2 and geo.DistSq(p, round.footpoint) > 1 then
            departure(inst, round, p, math.sqrt(geo.DistSq(path.a, p)))
            return
        end
    elseif GetTime() >= (round.scan_at or 0) then
        round.scan_at = GetTime() + 0.1
        if not geo.Clear(p, path.b, 0.52, geo.Blockers(p, 4, inst)) then
            M.Recover(inst, round, "retreat-blocked")
            return
        end
    end
    round.last = p
end

local function plant_first(inst, round)
    h.stop(inst)
    local p, k = geo.Point(inst), round.plan
    local toe = geo.Offset(geo.Offset(p, k.dx, k.dz, 0.76), k.nx, k.nz, 0.32)
    if
        not targetable(inst, round)
        or geo.DistSq(p, k.b) > 0.15 ^ 2
        or not geo.Clear(p, toe, 0.22, geo.Blockers(p, 4, inst))
    then
        M.Recover(inst, round, "foot-unplanted")
        return
    end
    round.body, round.footpoint = p, toe
    h.face(inst, geo.Ray(k, -0.16))
    h.sound(inst, "attack_grunt")
    paint(round, round.footfx, "dust", toe, 0.52, CLAY, 0.32)
    sample.Emit(h, round, "hoof", toe, k.dx, k.dz)
    TRACE(inst, "solo-plant", round, { beat = "K1", x = toe.x, z = toe.z, body_x = p.x, body_z = p.z })
    TRACE(inst, "solo-lock", round, { beat = "K1", x = p.x, z = p.z, dx = k.dx, dz = k.dz })
end

local function bite(inst, round)
    local k = round.plan
    if not targetable(inst, round) or not round.body or geo.DistSq(geo.Point(inst), round.body) > 0.14 ^ 2 then
        M.Recover(inst, round, "bite-unplanted")
        return
    end
    inst.AnimState:PlayAnimation("asc_chess_knight_snap")
    h.sound(inst, "attack")
    open_arc(inst, round, round.body, k.dx, k.dz, 2.6, 0.14, BITE, 5, "rookless_claw")
end

local function lock_outer(inst, round)
    h.stop(inst)
    local route, p = round.route, geo.Point(inst)
    if not targetable(inst, round) or geo.DistSq(p, route.stand) > 0.14 ^ 2 then
        M.Recover(inst, round, "outer-unplanted")
        return
    end
    route.stand, route.pivot = p, geo.Offset(p, route.ox, route.oz, 0.48)
    if not outside_clear(inst, route) then
        M.Recover(inst, round, "outer-foot-blocked")
        return
    end
    round.locked = true
    h.face(inst, geo.Ray(route, -TURN))
    h.sound(inst, "attack_grunt")
    paint(round, round.footfx, "dust", route.pivot, 0.52, CLAY, 0.36)
    sample.Emit(h, round, "hoof", route.pivot, route.dx, route.dz)
    TRACE(
        inst,
        "solo-lock",
        round,
        { beat = "K2", x = route.pivot.x, z = route.pivot.z, body_x = p.x, body_z = p.z, dx = route.dx, dz = route.dz }
    )
end

local function turn(inst, round)
    local route = round.route
    if
        not round.locked
        or not targetable(inst, round)
        or geo.DistSq(geo.Point(inst), route.stand) > 0.14 ^ 2
        or not outside_clear(inst, route)
    then
        M.Recover(inst, round, "outer-release-blocked")
        return
    end
    inst.AnimState:PlayAnimation("asc_chess_knight_sweep")
    inst.components.combat:StartAttack()
    h.sound(inst, "attack")
    open_arc(inst, round, route.pivot, route.dx, route.dz, 3, 0.65, TURN, 8, "knight_outer_edge", route.ox, route.oz)
end

local function trace_stop(inst, round, p, reason, distance)
    TRACE(inst, "solo-stop", round, { beat = round.beat, x = p.x, z = p.z, reason = reason, distance = distance })
end

local function connect(inst, round, from, p, tag, state, beat, tip)
    local point = p
    local dx, dz, distance = geo.Axis(from, p)
    local mark = paint(round, round.footfx, tag, point, beat == "K6" and 1.04 or 0.61, AMBER, 0.58)
    if not mark then
        M.Recover(inst, round, "resource-missing")
        return
    end
    h.face(mark, dx, dz)
    local token = {
        kind = round.beat,
        owner = inst,
        round = round,
        generation = round.generation,
        point = point,
        dx = dx,
        dz = dz,
        distance = distance,
        finish = p,
        marker = mark,
        expires = GetTime() + 0.8,
    }
    round.track = token
    TRACE(inst, "solo-track", round, {
        kind = token.kind,
        x = point.x,
        z = point.z,
        from_x = from.x,
        from_z = from.z,
        end_x = p.x,
        end_z = p.z,
        dx = dx,
        dz = dz,
        distance = distance,
        foot = mark.GUID,
        tip = tip,
    })
    local route, why = M.Claim(inst, round, token)
    if not route then
        M.Recover(inst, round, why)
        return
    end
    round.beat, round.route, round.locked = beat, route, nil
    inst.sg:GoToState(state, round)
end

local function lock_line(inst, round)
    local p, route = geo.Point(inst), round.beat == "K3" and round.plan or round.route
    if not targetable(inst, round) or geo.DistSq(p, round.plan.a) > 0.14 ^ 2 then
        M.Recover(inst, round, "neck-base-shifted")
        return
    end
    round.locked = true
    h.face(inst, round.plan.dx, round.plan.dz)
    h.sound(inst, "attack_grunt")
    TRACE(inst, "solo-lock", round, { beat = round.beat, x = route.a.x, z = route.a.z, dx = route.dx, dz = route.dz })
end

local function line_release(inst, round)
    local first = round.beat == "K3"
    local route = first and round.plan or round.route
    local half = first and 0.60 or 0.65
    if not round.locked or not targetable(inst, round) or geo.DistSq(geo.Point(inst), round.plan.a) > 0.14 ^ 2 then
        M.Recover(inst, round, "neutral-neck-lost")
        return
    end
    local blockers = geo.Blockers(round.plan.a, 7, inst)
    if
        first and not geo.Clear(route.a, geo.Offset(route.a, route.dx, route.dz, 0.55), half, blockers)
        or not first and not geo.Clear(route.a, route.b, half, blockers)
    then
        M.Recover(inst, round, "neck-lane-blocked")
        return
    end
    local tip = paint(
        round,
        round.edgefx,
        first and "spark" or "outer_spray",
        route.a,
        first and 0.72 or 0.92,
        first and CLAY or AMBER,
        0.57
    )
    if not tip then
        M.Recover(inst, round, "neck-tip-missing")
        return
    end
    round.tip, round.danger, round.line, round.line_half = tip, round.beat, route, half
    round.line_blockers, round.scan_at = blockers, GetTime() + 0.12
    h.face(tip, route.dx, route.dz)
    h.face(inst, geo.Axis(round.plan.a, route.a == round.plan.a and route.b or route.a))
    inst.AnimState:PlayAnimation(first and "atk_plus" or "asc_chess_knight_unweight")
    if not first then
        inst.components.combat:StartAttack()
    end
    h.sound(inst, "attack")
    TRACE(inst, "solo-go", round, {
        beat = round.beat,
        x = route.a.x,
        z = route.a.z,
        dx = route.dx,
        dz = route.dz,
        width = 2 * half,
        length = route.length,
        tip = tip.GUID,
    })
end

-- Actual server tip transform, one segment per tick, six victims maximum; obstacle list at most 9 Hz.
local function line_tick(inst, round, dt)
    local tip, route, beat = round.tip, round.line, round.beat
    if not tip:IsValid() then
        M.Recover(inst, round, "tip-gone")
        return
    end
    local old = geo.Point(tip)
    local first = geo.Project(route, old)
    local nextpoint = geo.Offset(route.a, route.dx, route.dz, math.min(route.length, first + 27 * dt))
    if GetTime() >= round.scan_at then
        round.scan_at = GetTime() + 0.12
        round.line_blockers = geo.Blockers(old, 5, inst)
    end
    if not geo.Clear(old, nextpoint, round.line_half, round.line_blockers) then
        trace_stop(inst, round, old, "tip-obstacle")
        M.Recover(inst, round, "tip-obstacle")
        return
    end
    tip.Transform:SetPosition(nextpoint.x, 0, nextpoint.z)
    local p = geo.Point(tip)
    local last = geo.Project(route, p)
    TRACE(inst, "solo-front", round, {
        beat = beat,
        x = p.x,
        z = p.z,
        first = first,
        last = last,
        length = route.length,
        dx = route.dx,
        dz = route.dz,
        tip = tip.GUID,
    })
    for _, victim in ipairs(h.participants(round, inst)) do
        local hit = geo.Point(victim)
        local along, side = geo.Project(route, hit)
        if
            math.abs(hit.y) <= 0.35
            and math.abs(side) <= round.line_half
            and along >= first - 0.002
            and along <= last + 0.002
        then
            h.impact(inst, round, beat, victim, hit)
        end
        if not h.attached(round) or not origin.Alive(inst) then
            return
        end
    end
    if last < route.length - 0.01 then
        return
    end
    local guid = tip.GUID
    trace_stop(inst, round, p, "tip-end")
    danger_end(inst, round)
    if beat == "K3" and next(round.hits.K3) == nil and targetable(inst, round) then
        connect(inst, round, route.a, p, "dust", K4, "K4", guid)
    else
        M.Recover(inst, round, "neck-released")
    end
end

local function side_lock(inst, round)
    local p, k = geo.Point(inst), round.plan
    if
        not targetable(inst, round)
        or geo.DistSq(p, k.a) > 0.14 ^ 2
        or not geo.Clear(p, k.b, 0.57, geo.Blockers(p, 5, inst))
    then
        M.Recover(inst, round, "cross-shoulder-blocked")
        return
    end
    TRACE(inst, "solo-lock", round, { beat = "K5", x = p.x, z = p.z, dx = k.dx, dz = k.dz })
    round.crossing = true
    h.face(inst, k.dx, k.dz)
    inst.AnimState:PlayAnimation("walk_loop", true)
    h.sound(inst, "idle")
    TRACE(inst, "solo-go", round, { beat = "K5", x = p.x, z = p.z, dx = k.dx, dz = k.dz, length = k.length })
end

local function side_tick(inst, round)
    local p, route = geo.Point(inst), round.plan
    local along = geo.Project(route, p)
    if round.crossing and along >= 2.36 then
        h.stop(inst)
        if round.last and geo.DistSq(round.last, p) <= 0.025 ^ 2 then
            round.still = (round.still or 0) + 1
        else
            round.still = 0
        end
    elseif round.crossing and not plant_move(inst, route, 10.4) then
        M.Recover(inst, round, "cross-off-axis")
        return
    end
    round.last = p
end

local function side_contact(inst, round)
    h.stop(inst)
    local p, k = geo.Point(inst), round.plan
    local along, offset = geo.Project(k, p)
    if
        not round.crossing
        or not targetable(inst, round)
        or along < 2.25
        or along > 2.5
        or math.abs(offset) > 0.15
        or math.abs(p.y) > 0.2
        or (round.still or 0) < 2
        or not geo.Clear(p, p, 0.57, geo.Blockers(p, 4, inst))
    then
        M.Recover(inst, round, "side-foot-unplanted")
        return
    end
    inst.AnimState:PlayAnimation("asc_chess_knight_bite_settle")
    round.danger = "K5"
    trace_stop(inst, round, p, "side-foot-planted", math.sqrt(geo.DistSq(k.a, p)))
    paint(round, round.footfx, "knight_focus", p, 0.79, CLAY, 0.45)
    TRACE(inst, "solo-impact", round, { beat = "K5", x = p.x, z = p.z, radius = 1.3 })
    for _, victim in ipairs(h.participants(round, inst)) do
        local hit = geo.Point(victim)
        if math.abs(hit.y) <= 0.35 and geo.DistSq(hit, p) <= 1.3 ^ 2 then
            h.impact(inst, round, "K5", victim, hit)
        end
        if not h.attached(round) or not origin.Alive(inst) then
            return
        end
    end
    danger_end(inst, round)
    round.landed = p
end

local function back_lock(inst, round)
    local route = round.route
    if
        not targetable(inst, round)
        or geo.DistSq(geo.Point(inst), route.stand) > 0.10 ^ 2
        or not outside_clear(inst, route)
    then
        M.Recover(inst, round, "back-foot-lost")
        return
    end
    round.locked = true
    face_arc(inst, "K6", geo.Ray(route, -BACK))
    h.sound(inst, "attack_grunt")
    TRACE(inst, "solo-lock", round, { beat = "K6", x = route.pivot.x, z = route.pivot.z, dx = route.dx, dz = route.dz })
end

local function kick(inst, round)
    local route = round.route
    if
        not round.locked
        or not targetable(inst, round)
        or geo.DistSq(geo.Point(inst), route.stand) > 0.10 ^ 2
        or not outside_clear(inst, route)
    then
        M.Recover(inst, round, "back-release-blocked")
        return
    end
    inst.AnimState:PlayAnimation("asc_chess_knight_backkick")
    inst.components.combat:StartAttack()
    open_arc(inst, round, route.pivot, route.dx, route.dz, 3, 1, BACK, 9, "knight_kick_edge")
end

local function enter(inst, round, clip)
    inst.sg.statemem.asc_chess_round = round
    inst.Transform:SetEightFaced()
    h.stop(inst)
    inst.AnimState:PlayAnimation(clip)
    inst.sg:SetTimeout(2.05)
end

local function timed(beat, frame, action)
    return TimeEvent(frame * FRAMES, function(inst)
        local round = h.active(inst)
        if current(inst, round) and round.beat == beat then
            action(inst, round)
        end
    end)
end

function M.Install(states, host)
    h = host
    local list = states.knight
    list[#list + 1] = State({
        name = K1,
        tags = { "busy", "attack" },
        onenter = function(inst, round)
            enter(inst, round, "asc_chess_knight_bite_load")
            h.face(inst, round.plan.dx, round.plan.dz)
            h.sound(inst, "attack_grunt")
            inst.components.combat:StartAttack()
        end,
        timeline = { timed("K1", 9, plant_first), timed("K1", 20, bite), timed("K1", 27, retreat) },
        onupdate = first_tick,
        ontimeout = function(inst)
            M.Recover(inst, h.active(inst), "retreat-watchdog")
        end,
        onexit = function(inst, next_state)
            if next_state ~= K2 and next_state ~= REST then
                M.Remove(inst, h.active(inst), next_state)
            end
        end,
    })
    list[#list + 1] = State({
        name = K2,
        tags = { "busy", "attack" },
        onenter = function(inst, round)
            enter(inst, round, "asc_chess_knight_plant")
            h.sound(inst, "idle")
        end,
        timeline = { timed("K2", 12, lock_outer), timed("K2", 25, turn) },
        onupdate = function(inst)
            local round = h.active(inst)
            if not current(inst, round) then
                return
            end
            if round.sweep then
                sweep_tick(inst, round)
                return
            end
            if
                not targetable(inst, round) or (not round.locked and not plant_move(inst, round.route.approach, 4.8))
            then
                M.Recover(inst, round, "outer-approach-lost")
            end
        end,
        ontimeout = function(inst)
            M.Recover(inst, h.active(inst), "outer-watchdog")
        end,
        onexit = function(inst, next_state)
            if next_state ~= REST then
                M.Remove(inst, h.active(inst), next_state)
            end
        end,
    })
    for _, spec in ipairs({
        { beat = "K3", state = K3, next_state = K4, prep = "atk_pre", lock = 12, fire = 25 },
        { beat = "K4", state = K4, prep = "asc_chess_knight_bite_load", lock = 10, fire = 23 },
    }) do
        local def = spec
        list[#list + 1] = State({
            name = def.state,
            tags = { "busy", "attack" },
            onenter = function(inst, round)
                enter(inst, round, def.prep)
                round.locked = nil
                h.face(inst, round.plan.dx, round.plan.dz)
                h.sound(inst, def.beat == "K3" and "attack_grunt" or "idle")
                if def.beat == "K3" then
                    inst.components.combat:StartAttack()
                end
            end,
            timeline = { timed(def.beat, def.lock, lock_line), timed(def.beat, def.fire, line_release) },
            onupdate = function(inst, dt)
                local round = h.active(inst)
                if not current(inst, round) then
                    return
                end
                if round.tip then
                    line_tick(inst, round, dt)
                    return
                end
                if not targetable(inst, round) then
                    M.Recover(inst, round, "neck-target-lost")
                end
            end,
            ontimeout = function(inst)
                M.Recover(inst, h.active(inst), "neck-watchdog")
            end,
            onexit = function(inst, next_state)
                if next_state ~= REST and next_state ~= def.next_state then
                    M.Remove(inst, h.active(inst), next_state)
                end
            end,
        })
    end
    list[#list + 1] = State({
        name = K5,
        tags = { "busy", "attack" },
        onenter = function(inst, round)
            enter(inst, round, "asc_chess_knight_cross")
            h.face(inst, round.forward_x, round.forward_z)
            inst.components.combat:StartAttack()
            h.sound(inst, "attack_grunt")
        end,
        timeline = {
            timed("K5", 12, side_lock),
            timed("K5", 24, side_contact),
            timed("K5", 29, function(inst, round)
                if round.landed and targetable(inst, round) then
                    connect(inst, round, round.plan.a, round.landed, "lifted_hoof", K6, "K6")
                else
                    M.Recover(inst, round, "side-foot-lost")
                end
            end),
        },
        onupdate = function(inst)
            local round = h.active(inst)
            if not current(inst, round) then
                return
            end
            if not targetable(inst, round) then
                M.Recover(inst, round, "shoulder-target-lost")
                return
            end
            if not round.landed then
                side_tick(inst, round)
            end
        end,
        ontimeout = function(inst)
            M.Recover(inst, h.active(inst), "cross-watchdog")
        end,
        onexit = function(inst, next_state)
            if next_state ~= REST and next_state ~= K6 then
                M.Remove(inst, h.active(inst), next_state)
            end
        end,
    })
    list[#list + 1] = State({
        name = K6,
        tags = { "busy", "attack" },
        onenter = function(inst, round)
            enter(inst, round, "asc_chess_knight_plant")
            face_arc(inst, "K6", geo.Ray(round.route, -BACK))
            h.sound(inst, "taunt")
        end,
        timeline = { timed("K6", 12, back_lock), timed("K6", 24, kick) },
        onupdate = function(inst)
            local round = h.active(inst)
            if not current(inst, round) then
                return
            end
            if round.sweep then
                sweep_tick(inst, round)
                return
            end
            if not targetable(inst, round) then
                M.Recover(inst, round, "kick-target-lost")
            end
        end,
        ontimeout = function(inst)
            M.Recover(inst, h.active(inst), "kick-watchdog")
        end,
        onexit = function(inst, next_state)
            if next_state ~= REST then
                M.Remove(inst, h.active(inst), next_state)
            end
        end,
    })
    list[#list + 1] = State({
        name = REST,
        tags = { "busy" },
        onenter = function(inst, round)
            enter(inst, round, "asc_chess_knight_bite_settle")
            inst.AnimState:PushAnimation("idle_loop", true)
            TRACE(inst, "recovery", round, {
                beat = round.beat,
                can_attack = inst.components.combat:CanBeAttacked(),
                invincible = inst.components.health:IsInvincible(),
            })
        end,
        onupdate = function(inst)
            local round = h.active(inst)
            if not h.current(round) or GetTime() >= round.rest_until then
                inst.sg:GoToState("idle")
            end
        end,
        onexit = function(inst, next_state)
            M.Remove(inst, h.active(inst), next_state)
        end,
    })
end

function M.Launch(inst, target, go)
    local group = inst._asc_chess_group
    local combat = inst.components.combat
    if
        not origin.Complete(group)
        or group.phase ~= "knight-solo"
        or group.round
        or not h.eligible(inst, 3)
        or not h.player(target, inst)
        or combat.target ~= target
        or combat:InCooldown()
        or #AllPlayers > 6
        or (not h.neutral(inst) and inst.sg.currentstate.name ~= "hit")
    then
        return false
    end
    if group.knight_native_due then
        group.knight_native_due = nil
        return false
    end
    local a, p = geo.Point(inst), geo.Point(target)
    local dx, dz, distance = geo.Axis(a, p)
    if distance < 0.65 or distance > 5.75 or math.abs(a.y) > 0.2 or math.abs(p.y) > 0.2 then
        return false
    end
    local start, follow, state, path
    local blockers = geo.Blockers(a, 7, inst)
    local side = group.sequence % 2 == 0 and 1 or -1
    if distance <= 2.17 then
        start, follow, state = "K1", "K2", K1
        path = axis(a, dx, dz, math.min(0.62, distance - 0.46))
        if not geo.Clear(a, path.b, 0.53, blockers) then
            return false
        end
    elseif distance <= 2.58 then
        start, follow, state = "K5", "K6", K5
        for rail = side, -side, -2 * side do
            local cross = axis(a, -dz * rail, dx * rail, 2.5)
            if geo.Clear(a, cross.b, 0.57, blockers) and geo.Clear(a, geo.Offset(a, dx, dz, 2.1), 0.36, blockers) then
                path = cross
                break
            end
        end
        if not path then
            return false
        end
    else
        start, follow, state = "K3", "K4", K3
        local sx, sz = geo.Ray({ dx = dx, dz = dz }, (distance < 3.35 and 0.30 or 0.065) * side)
        path = axis(a, sx, sz, 5)
        if not geo.Clear(a, path.b, 0.60, blockers) then
            return false
        end
    end
    group.sequence = group.sequence + 1
    local round = {
        group = group,
        id = group.sequence,
        generation = group.generation,
        phase = group.phase,
        knight = inst,
        target = target,
        plan = path,
        beat = start,
        chain = start .. "-" .. follow,
        side = side,
        forward_x = dx,
        forward_z = dz,
        hits = { [start] = {}, [follow] = {} },
        footfx = {},
        edgefx = {},
        overlays = {},
    }
    group.round = round
    TRACE(inst, "solo-start", round, { chain = round.chain, x = a.x, z = a.z })
    go(inst.sg, state, round)
    return true
end

return M
