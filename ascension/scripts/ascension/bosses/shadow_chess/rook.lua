local origin = require("ascension.bosses.shadow_chess.origin")
local geo = require("ascension.bosses.shadow_chess.geometry")
local sample = require("ascension.bosses.shadow_chess.combat_fx")
local M, h = { REST = "asc_chess_solo_rest", R2 = "asc_chess_solo_r2" }, nil
local trace = origin.Trace
local LEADS = {
    R3 = {
        state = "asc_chess_solo_r3",
        next = "R4",
        lock = 10,
        contact = 22,
        radius = 1.9,
        prep = "asc_rook_lift",
        drive = "asc_rook_kick",
        burst = "solo_old_seat",
    },
    R5 = {
        state = "asc_chess_solo_r5",
        next = "R6",
        lock = 14,
        contact = 30,
        radius = 2.2,
        prep = "asc_rook_step",
        drive = "asc_rook_setdown",
        burst = "solo_side_seat",
    },
}
local SWEEPS = {
    R2 = { state = M.R2, lock = 10, fire = 22, width = 1.8, speed = 5.2, fx = "solo_shear" },
    R4 = {
        state = "asc_chess_solo_r4",
        lock = 12,
        fire = 26,
        width = 1.8,
        speed = 8.2,
        prep = "asc_rook_gate",
        drive = "asc_rook_crush",
        fx = "solo_gate",
    },
    R6 = {
        state = "asc_chess_solo_r6",
        lock = 12,
        fire = 26,
        width = 1.8,
        speed = 8.0,
        prep = "asc_rook_twist",
        drive = "asc_rook_reverse",
        fx = "solo_reverse",
    },
}

local function keeps(rook, round)
    return h.current(round) and round.phase == "rook-solo" and round.rook == rook and h.eligible(rook, 3)
end

local function target_ok(rook, round)
    return keeps(rook, round)
        and h.player(round.target, rook)
        and rook.components.combat.target == round.target
        and geo.DistSq(geo.Point(round.target), round.plan.a) <= 17 ^ 2
end

local function axis(a, dx, dz, length)
    return { a = a, b = geo.Offset(a, dx, dz, length), dx = dx, dz = dz, nx = -dz, nz = dx, length = length }
end

local function sprout(round, tag, point, scale, tone)
    local recent = round.solo_fx
    while #recent >= 6 do
        local old = table.remove(recent, 1)
        if old:IsValid() then
            old:Remove()
        end
    end
    local fx = h.effect(round, round.solo_fx, tag, point)
    if fx then
        fx.Transform:SetScale(scale, scale, scale)
        fx.AnimState:SetMultColour(unpack(tone))
        fx.AnimState:SetAddColour(0.44 * tone[1], 0.32 * tone[2], 0.46 * tone[3], 0)
    end
    return fx
end

local LILAC = { 0.87, 0.58, 0.97, 0.93 }
local EMBER = { 0.81, 0.29, 0.62, 0.82 }

function M.Shake(rook, strength, full)
    if ShakeAllCameras then
        ShakeAllCameras(
            full and CAMERASHAKE.FULL or CAMERASHAKE.VERTICAL,
            full and 0.40 or 0.23,
            0.026,
            strength,
            rook,
            24
        )
    end
end

local function spray(round, tag, point, dx, dz, scale, tone)
    local fx = sprout(round, tag, point, scale, tone)
    if fx then
        h.face(fx, dx, dz)
    end
end

function M.ChargeWindup(round)
    local route = round.plan
    for side = -1, 1, 2 do
        local p = geo.Offset(geo.Offset(route.a, route.dx, route.dz, 0.52), route.nx, route.nz, side * 0.92)
        sample.Emit(h, round, "rook_wake", p, route.dx, route.dz)
        spray(round, "blackflame", p, route.dx, route.dz, 0.71, EMBER)
    end
end

function M.ChargeWake(rook, round, point)
    local route = round.plan
    spray(round, "blackflame", geo.Offset(point, route.dx, route.dz, -0.70), route.dx, route.dz, 0.74, EMBER)
    for side = -1, 1, 2 do
        local p = geo.Offset(geo.Offset(point, route.dx, route.dz, -0.24), route.nx, route.nz, side * 1.47)
        spray(round, "solo_charge", p, route.dx, route.dz, side == -1 and 1.46 or 1.60, side == -1 and EMBER or LILAC)
        sample.Emit(h, round, "rook_wake", p, route.dx, route.dz)
    end
    if GetTime() >= (round.rumble or 0) then
        round.rumble = GetTime() + 0.27
        M.Shake(rook, 0.62)
    end
end

function M.BrakeWake(round, p, route)
    sample.EndFront(round, "rook_wake")
    for side = -1, 1, 2 do
        local x, z = route.nx * side, route.nz * side
        sample.Emit(h, round, "rook_break", geo.Offset(p, x, z, 1.72), x, z)
    end
end

local function done_danger(rook, round)
    if round.danger then
        trace(rook, "danger-end", round, { beat = round.danger })
        round.danger = nil
    end
end

function M.Remove(rook, round, reason)
    if not h.attached(round) then
        return
    end
    h.stop(rook)
    rook.SoundEmitter:KillSound("asc_chess_beat")
    done_danger(rook, round)
    for _, list in ipairs({ round.solo_fx, round.front, round.rfx, round.overlays }) do
        h.clear(list)
    end
    sample.Clear(h, round)
    local group = round.group
    group.round = nil
    if reason == "idle" and round.rest_until and GetTime() >= round.rest_until and group.phase == "rook-solo" then
        group.solo_native_due = true
    end
    trace(rook, "released", round, { beat = round.beat or "R1", reason = reason })
    origin.MaybePair(group)
end

function M.Recover(rook, round, reason)
    if not h.attached(round) or round.rest_until then
        return
    end
    h.stop(rook)
    done_danger(rook, round)
    h.clear(round.solo_fx)
    round.rest_until = GetTime() + 2
    trace(rook, "quiet", round, { seconds = 2, until_time = round.rest_until, reason = reason })
    if origin.Alive(rook) then
        rook.sg:GoToState(M.REST, round)
    end
end

function M.StartRound(rook, round, chain)
    round.edge, round.chain = "rook-solo", chain
    round.solo_fx, round.hits = {}, { R1 = {}, R2 = {}, R3 = {}, R4 = {}, R5 = {}, R6 = {} }
    trace(rook, "solo-start", round, { chain = chain, x = round.plan.a.x, z = round.plan.a.z })
end

function M.SelectStart(rook, target, go)
    local group = rook._asc_chess_group
    if group.solo_native_due then
        group.solo_native_due = nil
        return false, false
    end
    local a, p = geo.Point(rook), geo.Point(target)
    local dx, dz, distance = geo.Axis(a, p)
    if math.abs(a.y) > 0.2 or math.abs(p.y) > 0.2 then
        return false, false
    end
    local beat = distance >= 0.5 and distance <= 3.2 and "R3" or distance >= 4.05 and distance <= 5 and "R5"
    if not beat then
        return false, true
    end
    local blockers = geo.Blockers(a, 7, rook)
    local route
    if beat == "R3" then
        local retreat = axis(a, -dx, -dz, 3)
        if geo.Clear(a, retreat.b, rook:GetPhysicsRadius(1.2), blockers) then
            route = retreat
        end
    else
        for side = 1, -1, -2 do
            local step = axis(a, -dz * side, dx * side, 3)
            if
                geo.Clear(a, step.b, rook:GetPhysicsRadius(1.2), blockers)
                and geo.Clear(a, geo.Offset(a, dx, dz, 3.5), 0.5, blockers)
            then
                route = step
                break
            end
        end
    end
    if not route then
        return false, beat == "R5"
    end
    group.sequence = group.sequence + 1
    local lead = LEADS[beat]
    local round = {
        group = group,
        id = group.sequence,
        generation = group.generation,
        rook = rook,
        phase = group.phase,
        level = 3,
        target = target,
        plan = route,
        route = route,
        beat = beat,
        forward_x = dx,
        forward_z = dz,
        rfx = {},
        front = {},
        overlays = {},
    }
    group.round = round
    M.StartRound(rook, round, beat .. "-" .. lead.next)
    go(rook.sg, lead.state, round)
    return true, false
end

local function return_lane(rook, round, token, blockers)
    local p, d = token.b, math.min(token.distance, 3)
    for side = 1, -1, -2 do
        local shift_x, shift_z = -token.dz * side, token.dx * side
        if token.kind == "R5" then
            shift_x, shift_z = -round.forward_x, -round.forward_z
        end
        local offset = token.kind == "R3" and 0.98 or 1.38
        local a = geo.Offset(p, shift_x, shift_z, offset)
        local route = axis(a, -token.dx, -token.dz, d)
        local safe
        if token.kind == "R3" then
            safe = geo.Offset(p, shift_x, shift_z, -0.9)
        else
            safe = geo.Offset(p, shift_x, shift_z, -0.38)
        end
        if
            geo.Clear(safe, geo.Offset(safe, route.dx, route.dz, d + 0.4), 0.43, blockers)
            and geo.Clear(p, a, rook:GetPhysicsRadius(1.2), blockers)
            and geo.Clear(a, route.b, rook:GetPhysicsRadius(1.2), blockers)
        then
            route.shift, route.side = axis(p, shift_x, shift_z, offset), side
            route.safe = axis(safe, route.dx, route.dz, d + 0.4)
            token.used = true
            return route
        end
        if token.kind == "R5" then
            break
        end
    end
    return nil, "return-lane-blocked"
end

function M.Claim(rook, round, token)
    if
        not keeps(rook, round)
        or token == nil
        or token ~= round.track
        or token.round ~= round
        or token.owner ~= rook
        or token.generation ~= round.generation
    then
        return nil, "foreign-track"
    end
    if token.used or GetTime() > token.expires or not target_ok(rook, round) then
        return nil, "spent-track"
    end
    local lead = LEADS[token.kind]
    if
        (token.kind ~= "R1" and not lead)
        or token.distance < (lead and 2 or 3)
        or geo.DistSq(geo.Point(rook), token.b) > 0.13 ^ 2
    then
        return nil, "short-track"
    end
    local p = token.b
    local blockers = geo.Blockers(p, 9, rook)
    if lead then
        return return_lane(rook, round, token, blockers)
    end
    local safe = geo.Offset(p, token.dx, token.dz, -1.3)
    local tail = axis(safe, -token.dx, -token.dz, 2.8)
    if not geo.Clear(tail.a, tail.b, 1.2, blockers) then
        return nil, "tail-blocked"
    end
    for side = 1, -1, -2 do
        local dx, dz =
            token.dx * 0.52 - token.dz * 0.8541662602 * side, token.dz * 0.52 + token.dx * 0.8541662602 * side
        local route = axis(p, dx, dz, 3)
        if geo.Clear(p, route.b, rook:GetPhysicsRadius(1.2), blockers) then
            token.used, route.side, route.safe = true, side, tail
            return route
        end
    end
    return nil, "shoulder-blocked"
end

local function advance(rook, round, kind, from, to, distance)
    local dx, dz = geo.Axis(from, to)
    local token = {
        kind = kind,
        owner = rook,
        round = round,
        generation = round.generation,
        a = from,
        b = to,
        dx = dx,
        dz = dz,
        distance = distance,
        expires = GetTime() + 0.8,
    }
    round.track = token
    trace(rook, "solo-track", round, {
        kind = kind,
        x = to.x,
        z = to.z,
        from_x = from.x,
        from_z = from.z,
        end_x = to.x,
        end_z = to.z,
        dx = dx,
        dz = dz,
        distance = distance,
    })
    local route, why = M.Claim(rook, round, token)
    if not route then
        M.Recover(rook, round, why)
        return
    end
    round.route, round.beat = route, LEADS[kind] and LEADS[kind].next or "R2"
    round.still, round.settling, round.locked, round.moving = 0, nil, nil, nil
    rook.sg:GoToState(SWEEPS[round.beat].state, round)
end

function M.BrakedR1(rook, round, reason)
    if
        not keeps(rook, round)
        or not round.launched
        or not round.braked
        or (reason ~= "endpoint" and reason ~= "planned-edge" and reason ~= "obstacle")
        or round.distance < 3
    then
        M.Recover(rook, round, reason)
        return
    end
    h.clear(round.solo_fx)
    advance(rook, round, "R1", round.plan.a, round.stop, round.distance)
end

local function lock(rook, round)
    if not target_ok(rook, round) then
        M.Recover(rook, round, "lost-before-lock")
        return
    end
    local p, route = geo.Point(rook), round.route
    h.stop(rook)
    if geo.DistSq(p, route.a) > (route.shift and 0.079 or 0.16) ^ 2 then
        M.Recover(rook, round, "shoulder-shifted")
        return
    end
    round.locked = true
    h.face(rook, route.dx, route.dz)
    h.sound(rook, "attack_grunt")
    if round.beat == "R2" then
        local shoulder = geo.Offset(p, route.nx, route.nz, -0.87 * route.side)
        sample.Emit(h, round, "rook_wake", shoulder, route.dx, route.dz)
    end
    trace(rook, "solo-lock", round, { beat = round.beat, x = p.x, z = p.z, dx = route.dx, dz = route.dz })
end

local function launch(rook, round)
    local p, route = geo.Point(rook), round.route
    local blockers = geo.Blockers(p, 7, rook)
    local safe = route.safe
    if
        not round.locked
        or not target_ok(rook, round)
        or geo.DistSq(p, route.a) > 0.16 ^ 2
        or not geo.Clear(p, route.b, rook:GetPhysicsRadius(1.2), blockers)
        or not geo.Clear(safe.a, safe.b, round.beat == "R2" and 1.2 or 0.43, blockers)
    then
        M.Recover(rook, round, "blocked-before-shoulder")
        return
    end
    local spec = SWEEPS[round.beat]
    round.route = axis(p, route.dx, route.dz, route.length)
    round.progress, round.still, round.scan, round.danger = 0, 0, 0, round.beat
    h.face(rook, route.dx, route.dz)
    rook.AnimState:PlayAnimation(spec.drive or (route.side == 1 and "asc_chess_rook_lip_a" or "asc_chess_rook_lip_b"))
    rook.components.combat:StartAttack()
    h.sound(rook, "teleport")
    M.Shake(rook, 0.70, true)
    trace(
        rook,
        "solo-go",
        round,
        { beat = round.beat, x = p.x, z = p.z, dx = route.dx, dz = route.dz, width = spec.width }
    )
end

local function brake(rook, round, p, reason)
    h.stop(rook)
    done_danger(rook, round)
    if round.beat == "R2" then
        h.clear(round.solo_fx)
        M.BrakeWake(round, p, round.route)
    end
    round.settling = { p = p, reason = reason, ticks = 0, expires = GetTime() + 0.21 }
    rook.AnimState:PlayAnimation("asc_chess_rook_brake")
    M.Shake(rook, 0.78, true)
end

local function settle(rook, round, p)
    local rest = round.settling
    rest.ticks = geo.DistSq(rest.p, p) <= 0.025 ^ 2 and rest.ticks + 1 or 0
    rest.p = p
    if rest.ticks < 2 and GetTime() < rest.expires then
        h.stop(rook)
        return
    end
    local length = geo.Project(round.route, p)
    trace(rook, "solo-stop", round, {
        beat = round.beat,
        x = p.x,
        z = p.z,
        distance = length,
        reason = rest.ticks < 2 and "unstable" or rest.reason,
    })
    M.Recover(rook, round, rest.reason)
end

-- One segment and at most six candidates per stategraph tick, local obstacle query at 10 Hz.
local function move(rook, dt)
    local round = h.active(rook)
    if not h.attached(round) or not origin.Alive(rook) then
        return
    end
    local p, route = geo.Point(rook), round.route
    if round.settling then
        settle(rook, round, p)
        return
    end
    if not round.danger then
        if not target_ok(rook, round) then
            M.Recover(rook, round, "invalid-preview")
            return
        end
        if route.shift and not round.locked then
            local shift = route.shift
            local remaining = shift.length - geo.Project(shift, p)
            if remaining <= 0.075 then
                h.stop(rook)
                return
            end
            h.face(rook, shift.dx, shift.dz)
            rook.Physics:SetMotorVelOverride(math.min(5.8, remaining / (2 * FRAMES)), 0, 0)
        end
        return
    end
    local spec = SWEEPS[round.beat]
    local along, side = geo.Project(route, p)
    local people = h.participants(round, rook)
    if #people == 0 or math.abs(p.y) > 0.22 or math.abs(side) > 0.27 or along < round.progress - 0.04 then
        brake(rook, round, p, "off-axis")
        return
    end
    if along > round.progress then
        for _, victim in ipairs(people) do
            local point = geo.Point(victim)
            local depth, width = geo.Project(route, point)
            if
                depth >= round.progress
                and depth <= math.min(route.length, along)
                and math.abs(width) <= spec.width * 0.5
                and math.abs(point.y) <= 0.35
            then
                h.impact(rook, round, round.beat, victim, point)
            end
            if not h.attached(round) or not origin.Alive(rook) then
                return
            end
        end
    end
    round.still = along <= round.progress + 0.012 and round.still + dt or 0
    round.progress = math.max(along, round.progress)
    if along >= route.length - 0.17 or round.still >= 0.18 then
        brake(rook, round, p, along >= route.length - 0.17 and "endpoint" or "obstacle")
        return
    end
    if GetTime() >= round.scan then
        round.scan = GetTime() + 0.13
        local tip = geo.Offset(p, route.dx, route.dz, math.min(0.85, route.length - along))
        if not geo.Clear(p, tip, rook:GetPhysicsRadius(1.2), geo.Blockers(p, 4, rook)) then
            brake(rook, round, p, "obstacle")
            return
        end
        for side = -1, 1, 2 do
            local front = round.beat == "R2" and p or geo.Offset(p, route.dx, route.dz, 0.34)
            local shoulder = geo.Offset(front, route.nx, route.nz, spec.width * 0.48 * side)
            if round.beat ~= "R2" or side * (route.nx * round.plan.dx + route.nz * round.plan.dz) > 0 then
                local scale = round.beat == "R2" and 0.89 or round.beat == "R6" and 1.04 or 1.58
                spray(round, spec.fx, shoulder, route.dx, route.dz, scale, side == -1 and EMBER or LILAC)
                if round.beat == "R2" then
                    sample.Emit(h, round, "rook_wake", shoulder, route.dx, route.dz)
                end
            end
        end
        if GetTime() >= (round.rumble or 0) then
            round.rumble = GetTime() + 0.27
            M.Shake(rook, 0.39)
        end
    end
    h.face(rook, route.dx, route.dz)
    rook.Physics:SetMotorVelOverride(math.min(spec.speed, (route.length - 0.1 - along) / (2.4 * FRAMES)), 0, 0)
end

local function contact(rook, round, point)
    local beat, spec = round.beat, LEADS[round.beat]
    round.danger = beat
    rook.components.combat:StartAttack()
    M.Shake(rook, 1.02, true)
    for i = 1, 3 do
        local angle = (i - 1) * (2 * math.pi / 3)
        local dx, dz = geo.Ray(round.route, angle)
        local p = geo.Offset(point, dx, dz, spec.radius * 0.77)
        spray(round, spec.burst, p, dx, dz, i == 2 and 1.22 or 1.49, i == 2 and EMBER or LILAC)
    end
    trace(rook, "solo-impact", round, { beat = beat, x = point.x, z = point.z, radius = spec.radius })
    for _, victim in ipairs(h.participants(round, rook)) do
        local p = geo.Point(victim)
        if math.abs(p.y) <= 0.35 and geo.DistSq(point, p) <= spec.radius ^ 2 then
            h.impact(rook, round, beat, victim, p)
        end
        if not h.attached(round) or not origin.Alive(rook) then
            return
        end
    end
    done_danger(rook, round)
end

local function lead_motion(rook, round)
    if
        not target_ok(rook, round)
        or geo.DistSq(geo.Point(rook), round.route.a) > 0.14 ^ 2
        or not geo.Clear(round.route.a, round.route.b, rook:GetPhysicsRadius(1.2), geo.Blockers(round.route.a, 6, rook))
    then
        M.Recover(rook, round, "departure-blocked")
        return
    end
    round.moving, round.scan, round.progress = true, 0, 0
    local route, beat = round.route, round.beat
    h.sound(rook, "teleport")
    if beat == "R3" then
        rook.AnimState:PlayAnimation(LEADS.R3.drive)
    end
    trace(rook, "solo-go", round, { beat = beat, x = route.a.x, z = route.a.z, dx = route.dx, dz = route.dz })
end

local function finish_lead(rook, round, p)
    local beat, stop = round.beat, round.settling
    local _, _, distance = geo.Axis(round.route.a, p)
    trace(
        rook,
        "solo-stop",
        round,
        { beat = beat, x = p.x, z = p.z, distance = distance, reason = stop and stop.reason or "not-settled" }
    )
    if not stop or stop.ticks < 2 or stop.reason == "off-axis" then
        M.Recover(rook, round, "not-settled")
        return
    end
    if beat == "R5" then
        rook.AnimState:PlayAnimation(LEADS.R5.drive)
        contact(rook, round, p)
        if stop.reason ~= "endpoint" then
            M.Recover(rook, round, "side-cut-short")
            return
        end
        round.landed = { p = p, distance = distance }
        return
    end
    if not target_ok(rook, round) or distance < 2 or (stop.reason ~= "endpoint" and stop.reason ~= "obstacle") then
        M.Recover(rook, round, "no-fresh-footing")
        return
    end
    advance(rook, round, beat, round.route.a, p, distance)
end

-- One local route query per .13 s and no victim scan while shifting.
local function lead_tick(rook)
    local round = h.active(rook)
    if not h.attached(round) or not origin.Alive(rook) then
        return
    end
    if not round.moving then
        if not target_ok(rook, round) then
            M.Recover(rook, round, "invalid-departure")
        end
        return
    end
    local p, route, rest = geo.Point(rook), round.route, round.settling
    if rest then
        rest.ticks = geo.DistSq(rest.p, p) <= 0.027 ^ 2 and rest.ticks + 1 or 0
        rest.p = p
        if round.beat == "R3" and (rest.ticks >= 2 or GetTime() >= rest.expires) then
            finish_lead(rook, round, p)
        end
        return
    end
    local along, side = geo.Project(route, p)
    local reason = (math.abs(side) > 0.24 or math.abs(p.y) > 0.2 or along < round.progress - 0.08) and "off-axis"
        or along >= 2.82 and "endpoint"
    if GetTime() >= round.scan and not reason then
        round.scan = GetTime() + 0.13
        local tip = geo.Offset(p, route.dx, route.dz, math.min(0.90, route.length - along))
        if not geo.Clear(p, tip, rook:GetPhysicsRadius(1.2), geo.Blockers(p, 4, rook)) then
            reason = "obstacle"
        else
            for rail = -1, 1, 2 do
                local shoulder = geo.Offset(p, route.nx, route.nz, 0.88 * rail)
                spray(round, LEADS[round.beat].burst, shoulder, route.dx, route.dz, 0.91, EMBER)
            end
            if GetTime() >= (round.rumble or 0) then
                round.rumble = GetTime() + 0.26
                M.Shake(rook, 0.42)
            end
        end
    end
    if reason then
        h.stop(rook)
        round.settling = { p = p, reason = reason, ticks = 0, expires = GetTime() + 0.22 }
        return
    end
    round.progress = along
    local sign = round.beat == "R3" and -1 or 1
    h.face(rook, route.dx * sign, route.dz * sign)
    rook.Physics:SetMotorVelOverride(
        sign * math.min(round.beat == "R5" and 9.8 or 8.6, (2.91 - along) / (1.66 * FRAMES)),
        0,
        0
    )
end

function M.Install(states, host)
    h = host
    for beat, spec in pairs(SWEEPS) do
        local sweep, timing = beat, spec
        states.rook[#states.rook + 1] = State({
            name = timing.state,
            tags = { "busy", "attack" },
            onenter = function(rook, round)
                rook.sg.statemem.asc_chess_round = round
                h.stop(rook)
                rook.AnimState:PlayAnimation(
                    timing.prep
                        or (round.route.side == 1 and "asc_chess_rook_shoulder_a" or "asc_chess_rook_shoulder_b")
                )
                h.sound(rook, sweep == "R4" and "taunt" or "idle")
                rook.sg:SetTimeout(2.5)
            end,
            timeline = {
                TimeEvent(timing.lock * FRAMES, function(rook)
                    local round = h.active(rook)
                    if keeps(rook, round) and round.beat == sweep then
                        lock(rook, round)
                    end
                end),
                TimeEvent(timing.fire * FRAMES, function(rook)
                    local round = h.active(rook)
                    if keeps(rook, round) and round.beat == sweep then
                        launch(rook, round)
                    end
                end),
            },
            onupdate = move,
            ontimeout = function(rook)
                M.Recover(rook, h.active(rook), "shoulder-watchdog")
            end,
            onexit = function(rook, name)
                if name ~= M.REST then
                    M.Remove(rook, h.active(rook), name)
                end
            end,
        })
    end
    for beat, spec in pairs(LEADS) do
        local first, timing = beat, spec
        states.rook[#states.rook + 1] = State({
            name = timing.state,
            tags = { "busy", "attack" },
            onenter = function(rook, round)
                rook.sg.statemem.asc_chess_round = round
                h.stop(rook)
                h.face(rook, round.forward_x, round.forward_z)
                rook.AnimState:PlayAnimation(timing.prep)
                h.sound(rook, "attack_grunt")
                rook.sg:SetTimeout(2.5)
            end,
            timeline = {
                TimeEvent(timing.lock * FRAMES, function(rook)
                    local round = h.active(rook)
                    if not keeps(rook, round) or round.beat ~= first then
                        return
                    end
                    if not target_ok(rook, round) then
                        M.Recover(rook, round, "lost-before-lock")
                        return
                    end
                    local route = round.route
                    if first == "R5" then
                        h.face(rook, route.dx, route.dz)
                    end
                    trace(
                        rook,
                        "solo-lock",
                        round,
                        { beat = first, x = route.a.x, z = route.a.z, dx = route.dx, dz = route.dz }
                    )
                    if first == "R5" then
                        lead_motion(rook, round)
                    end
                end),
                TimeEvent(timing.contact * FRAMES, function(rook)
                    local round = h.active(rook)
                    if not keeps(rook, round) or round.beat ~= first then
                        return
                    end
                    if first == "R3" then
                        lead_motion(rook, round)
                        if round.moving then
                            contact(rook, round, round.route.a)
                        end
                    else
                        finish_lead(rook, round, geo.Point(rook))
                    end
                end),
                TimeEvent(36 * FRAMES, function(rook)
                    local round = h.active(rook)
                    if first ~= "R5" or not keeps(rook, round) or not round.landed then
                        return
                    end
                    local landed = round.landed
                    if not target_ok(rook, round) or landed.distance < 2 then
                        M.Recover(rook, round, "no-fresh-footing")
                        return
                    end
                    advance(rook, round, first, round.route.a, landed.p, landed.distance)
                end),
            },
            onupdate = lead_tick,
            ontimeout = function(rook)
                M.Recover(rook, h.active(rook), "departure-watchdog")
            end,
            onexit = function(rook, name)
                if name ~= M.REST and name ~= SWEEPS[timing.next].state then
                    M.Remove(rook, h.active(rook), name)
                end
            end,
        })
    end
    states.rook[#states.rook + 1] = State({
        name = M.REST,
        tags = { "busy" },
        onenter = function(rook, round)
            rook.sg.statemem.asc_chess_round = round
            h.stop(rook)
            rook.AnimState:PlayAnimation("asc_chess_rook_brake")
            rook.AnimState:PushAnimation("idle_loop", true)
            trace(rook, "recovery", round, {
                beat = round.beat or "R1",
                can_attack = rook.components.combat:CanBeAttacked(),
                invincible = rook.components.health:IsInvincible(),
            })
        end,
        onupdate = function(rook)
            local round = h.active(rook)
            if not h.current(round) or GetTime() >= round.rest_until then
                rook.sg:GoToState("idle")
            end
        end,
        onexit = function(rook, name)
            M.Remove(rook, h.active(rook), name)
        end,
    })
end

return M
