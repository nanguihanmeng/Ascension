local origin = require("ascension.bosses.shadow_chess.origin")
local geo = require("ascension.bosses.shadow_chess.geometry")
local front = require("ascension.bosses.shadow_chess.front")
local sample = require("ascension.bosses.shadow_chess.combat_fx")

local M, h = {}, nil
local B1, B2, REST = "asc_chess_bishop_solo_b1", "asc_chess_bishop_solo_b2", "asc_chess_bishop_solo_rest"
local B3, B4 = "asc_chess_bishop_solo_b3", "asc_chess_bishop_solo_b4"
local B5, B6 = "asc_chess_bishop_solo_b5", "asc_chess_bishop_solo_b6"
local STATES = { B1 = B1, B3 = B3, B5 = B5 }
local FOLLOW = { B1 = "B2", B3 = "B4", B5 = "B6" }
local CLEAR_EDGE = { B4 = true, B6 = true }
local CLIP = "asc_bishop_solo_"
local TRACE, WIDTH, SPEED = origin.Trace, front.HALF_WIDTH, 7.5

local function route(a, dx, dz, length, width)
    return {
        a = a,
        b = geo.Offset(a, dx, dz, length),
        dx = dx,
        dz = dz,
        nx = -dz,
        nz = dx,
        length = length,
        exact_stop = true,
        half_width = width or WIDTH,
    }
end

local function current(inst, round)
    return h.current(round) and round.bishop == inst and round.group.phase == "bishop-solo" and h.eligible(inst, 3)
end

local function targetable(inst, round)
    return current(inst, round)
        and inst.components.combat.target == round.target
        and h.player(round.target, inst)
        and geo.DistSq(geo.Point(round.target), round.plan.a) <= 17 ^ 2
end

local function end_front(inst, round, keep_head)
    if round.front then
        round.front:Finish(round.token, "settled")
        round.front = nil
    end
    if round.danger then
        TRACE(inst, "danger-end", round, { beat = round.danger })
        round.danger = nil
    end
    sample.EndFront(round, CLEAR_EDGE[round.beat] and "wing_edge" or "wing")
    if not keep_head then
        h.clear(round.front_fx)
        round.head = nil
    end
end

local function clear(inst, round)
    h.stop(inst)
    inst.SoundEmitter:KillSound("asc_chess_beat")
    end_front(inst, round)
    local knot = round.knot
    round.knot = nil
    if knot and knot:IsValid() then
        knot:Remove()
    end
    round.shore, round.perch = nil, nil
    h.clear(round.marks)
    h.clear(round.overlays)
    sample.Clear(h, round)
end

function M.Remove(inst, round, reason)
    if not h.attached(round) then
        return
    end
    clear(inst, round)
    round.group.round = nil
    if reason == "idle" and round.rest_until and GetTime() >= round.rest_until then
        round.group.bishop_native_due = true
    end
    TRACE(inst, "released", round, { beat = round.beat, reason = reason })
end

local function recover(inst, round, reason)
    if not h.attached(round) or round.rest_until then
        return
    end
    clear(inst, round)
    round.rest_until = GetTime() + 2
    TRACE(inst, "quiet", round, { beat = round.beat, seconds = 2, until_time = round.rest_until, reason = reason })
    if origin.Alive(inst) then
        inst.sg:GoToState(REST, round)
    end
end

local function enter(inst, round, animation)
    inst.sg.statemem.asc_chess_round = round
    h.stop(inst)
    inst.AnimState:PlayAnimation(CLIP .. animation)
end

local function local_trace(inst, stage, round, path)
    TRACE(inst, stage, round, {
        beat = round.beat,
        head = round.head and round.head.GUID,
        x = path.a.x,
        z = path.a.z,
        dx = path.dx,
        dz = path.dz,
        end_x = path.b.x,
        end_z = path.b.z,
    })
end

local function launch_front(inst, round, path, clip)
    if not targetable(inst, round) then
        recover(inst, round, "release-invalidated")
        return
    end
    local head = round.head
    if head == nil then
        head =
            h.effect(round, round.front_fx, CLEAR_EDGE[round.beat] and "bishop_clear_front" or "bishop_front", path.a)
        round.head = head
    end
    if not head or not head:IsValid() or geo.DistSq(geo.Point(head), path.a) > 0.001 ^ 2 then
        recover(inst, round, "head-not-at-source")
        return
    end
    h.face(head, path.dx, path.dz)
    head.AnimState:PlayAnimation(CLIP .. "front", true)
    local scale = path.half_width / WIDTH
    head.Transform:SetScale(scale, scale, scale)
    round.path, round.danger, round.scan_at, round.sample_at = path, round.beat, 0, 0
    local token = { owner = inst, group = round.group, generation = round.generation, round = round }
    round.token = token
    round.front = front.New(path, token, function()
        return current(inst, round)
    end)
    inst.AnimState:PlayAnimation(CLIP .. clip)
    h.sound(inst, "attack")
    local_trace(inst, "solo-go", round, path)
end

local function shore(inst, round, actual)
    local path = round.path
    end_front(inst, round, true)
    round.shore = {
        point = actual,
        dx = path.dx,
        dz = path.dz,
        head = round.head,
        owner = inst,
        group = round.group,
        generation = round.generation,
    }
    local crest = h.effect(round, round.marks, "bishop_crest", actual)
    if crest then
        h.face(crest, path.dx, path.dz)
    end
    round.head.AnimState:PlayAnimation(CLIP .. "arrive")
    TRACE(
        inst,
        "solo-shore",
        round,
        { beat = "B1", head = round.head.GUID, x = actual.x, z = actual.z, dx = path.dx, dz = path.dz }
    )
    round.beat = "B2"
    inst.sg:GoToState(B2, round)
end

-- One physical head and sweep per SG update, at most six players and one local blocker scan per .1 s.
local function advance(inst, dt)
    local round = h.active(inst)
    if not current(inst, round) then
        recover(inst, round, "owner-invalidated")
        return
    end
    if not round.front then
        if not targetable(inst, round) then
            recover(inst, round, "target-lost")
        end
        return
    end
    local head, path = round.head, round.path
    if not head:IsValid() then
        recover(inst, round, "head-lost")
        return
    end
    local p = geo.Point(head)
    if GetTime() >= round.scan_at then
        round.blockers, round.scan_at = geo.Blockers(p, 4, inst), GetTime() + 0.1
    end
    local along = geo.Project(path, p) + SPEED * dt
    local nextpoint = along >= path.length and path.b or geo.Offset(path.a, path.dx, path.dz, along)
    if not geo.Clear(p, nextpoint, path.half_width, round.blockers) then
        recover(inst, round, "front-blocked")
        return
    end
    head.Transform:SetPosition(nextpoint.x, 0, nextpoint.z)
    local actual = geo.Point(head)
    local sweep = round.front:Update(round.token, p, actual)
    if not sweep then
        recover(inst, round, "front-incoherent")
        return
    end
    TRACE(inst, "solo-front", round, {
        beat = round.beat,
        head = head.GUID,
        x = actual.x,
        z = actual.z,
        first = sweep.first,
        last = sweep.last,
        width = 2 * path.half_width,
    })
    if sweep.last > sweep.first and GetTime() >= round.sample_at then
        round.sample_at = GetTime() + 0.12
        sample.Emit(h, round, CLEAR_EDGE[round.beat] and "wing_edge" or "wing", actual, path.dx, path.dz)
    end
    for _, victim in ipairs(h.participants(round, inst)) do
        local point = geo.Point(victim)
        if round.front:Claim(round.token, victim, point) then
            h.impact(inst, round, round.beat, victim, point)
        end
        if not current(inst, round) or not round.front then
            return
        end
    end
    if sweep.arrived then
        if round.beat == "B1" and round.front:TakeArrival(round.token) then
            shore(inst, round, actual)
        else
            recover(inst, round, "endpoint")
        end
    end
end

local function live_shore(inst, round)
    local mark = round.shore
    return targetable(inst, round)
        and mark
        and mark.owner == inst
        and mark.group == round.group
        and mark.generation == round.generation
        and mark.head == round.head
        and mark.head:IsValid()
        and geo.DistSq(geo.Point(mark.head), mark.point) <= 0.001 ^ 2
        and mark
end

local function lock_bend(inst, round)
    local mark = live_shore(inst, round)
    if not mark then
        recover(inst, round, "shore-invalidated")
        return
    end
    local blockers = geo.Blockers(mark.point, 6, inst)
    for side = round.side, -round.side, -2 * round.side do
        local path = route(mark.point, -mark.dz * side, mark.dx * side, 4)
        if geo.Clear(path.a, path.b, WIDTH, blockers) then
            round.outgoing = path
            h.face(inst, path.dx, path.dz)
            h.face(mark.head, path.dx, path.dz)
            h.sound(inst, "taunt")
            local_trace(inst, "solo-lock", round, path)
            return
        end
    end
    recover(inst, round, "shore-edge-blocked")
end

local function timed(frames, fn)
    return TimeEvent(frames * FRAMES, function(inst)
        local round = h.active(inst)
        if h.attached(round) and not round.rest_until then
            fn(inst, round)
        end
    end)
end

local function area_once(inst, round, point, radius, eligible)
    round.danger = round.beat
    for _, victim in ipairs(h.participants(round, inst)) do
        local at = geo.Point(victim)
        if math.abs(at.y) <= 0.22 and geo.DistSq(at, point) <= radius ^ 2 and (not eligible or eligible(at)) then
            h.impact(inst, round, round.beat, victim, at)
        end
        if not current(inst, round) or round.rest_until then
            return false
        end
    end
    end_front(inst, round)
    return true
end

local function lock_knot_landing(inst, round)
    if not targetable(inst, round) then
        recover(inst, round, "knot-lock-invalidated")
        return
    end
    local a, target = round.plan.a, geo.Point(round.target)
    local dx, dz, distance = geo.Axis(a, target)
    if distance < 2 or math.abs(target.y) > 0.2 then
        recover(inst, round, "knot-target-close")
        return
    end
    local blockers = geo.Blockers(a, 9, inst)
    for side = round.side, -round.side, -2 * round.side do
        local at = geo.Offset(geo.Offset(a, dx, dz, math.min(5.8, distance + 0.38)), -dz, dx, 1.16 * side)
        local kx, kz, length = geo.Axis(a, at)
        local path = route(a, kx, kz, length)
        if geo.Clear(a, at, 0.78, blockers) then
            round.knot_path = path
            h.face(inst, path.dx, path.dz)
            h.sound(inst, "taunt")
            local_trace(inst, "solo-lock", round, path)
            return
        end
    end
    recover(inst, round, "knot-site-blocked")
end

local function live_knot(inst, round)
    local knot = round.knot
    return targetable(inst, round)
        and origin.Alive(knot)
        and knot._asc_bishop_round == round
        and GetTime() <= round.knot_until
        and geo.DistSq(geo.Point(knot), round.knot_point) <= 0.001 ^ 2
        and knot
end

local function drop_knot(inst, round)
    local path = round.knot_path
    if
        not targetable(inst, round)
        or not path
        or geo.DistSq(geo.Point(inst), path.a) > 0.15 ^ 2
        or not geo.Clear(path.a, path.b, 0.78, geo.Blockers(path.a, 9, inst))
    then
        recover(inst, round, "knot-drop-invalidated")
        return
    end
    local knot = SpawnPrefab("asc_shadow_chess_bishop_knot")
    if not knot then
        recover(inst, round, "knot-missing")
        return
    end
    local point = path.b
    knot.Transform:SetPosition(point.x, 0, point.z)
    knot._asc_chess_fx_group, knot._asc_bishop_round = round.group.id, round
    round.knot, round.knot_point, round.knot_until = knot, geo.Point(knot), GetTime() + 2
    knot:ListenForEvent("death", function(dead, data)
        if not current(inst, round) or round.knot ~= dead then
            return
        end
        local attacker = data and data.afflicter
        round.knot = nil
        -- Native combat still reads the victim's health after the death event.
        dead:DoTaskInTime(0, dead.Remove)
        TRACE(inst, "solo-knot-broken", round, {
            beat = "B4",
            knot = dead.GUID,
            attacker = attacker and attacker.GUID,
        })
        recover(inst, round, "knot-broken")
    end)
    knot:ListenForEvent("onremove", function(removed)
        if current(inst, round) and round.knot == removed then
            round.knot = nil
            recover(inst, round, "knot-removed")
        end
    end)
    sample.Emit(h, round, "fold", round.knot_point, path.dx, path.dz)
    h.sound(inst, "attack")
    TRACE(
        inst,
        "solo-go",
        round,
        { beat = "B3", x = round.knot_point.x, z = round.knot_point.z, dx = path.dx, dz = path.dz, radius = 1.6 }
    )
    TRACE(inst, "solo-knot", round, { beat = "B3", knot = knot.GUID, x = round.knot_point.x, z = round.knot_point.z })
    if not area_once(inst, round, round.knot_point, 1.6) then
        return
    end
    round.beat = "B4"
    inst.sg:GoToState(B4, round)
end

local function lock_return(inst, round)
    local knot = live_knot(inst, round)
    if not knot then
        recover(inst, round, "knot-invalidated")
        return
    end
    local path = round.knot_path
    local shoulder = geo.Offset(path.a, path.dx, path.dz, 0.68)
    local dx, dz, length = geo.Axis(round.knot_point, shoulder)
    local out = route(round.knot_point, dx, dz, length, 0.7)
    if not geo.Clear(out.a, out.b, out.half_width, geo.Blockers(out.a, 9, inst)) then
        recover(inst, round, "return-edge-blocked")
        return
    end
    round.outgoing = out
    h.face(inst, -dx, -dz)
    h.sound(inst, "taunt")
    local_trace(inst, "solo-lock", round, out)
end

local function release_return(inst, round)
    local knot, path = live_knot(inst, round), round.outgoing
    if not knot or not path or not geo.Clear(path.a, path.b, path.half_width, geo.Blockers(path.a, 9, inst)) then
        recover(inst, round, "return-release-invalidated")
        return
    end
    round.knot = nil
    knot:Remove()
    launch_front(inst, round, path, "draw")
end

local function perch_safe(inst, a, b)
    local blockers = geo.Blockers(a, 7, inst)
    return geo.Clear(a, b, 0.72, blockers) and geo.Clear(b, b, inst:GetPhysicsRadius(0) + 0.16, blockers)
end

local function lock_perch(inst, round)
    if not targetable(inst, round) then
        recover(inst, round, "perch-lock-invalidated")
        return
    end
    local a = round.plan.a
    local dx, dz = geo.Axis(a, geo.Point(round.target))
    for side = round.side, -round.side, -2 * round.side do
        local path = route(a, -dz * side, dx * side, 3.4)
        if perch_safe(inst, a, path.b) then
            round.perch_goal, round.perch_path = path.b, path
            h.face(inst, path.dx, path.dz)
            h.sound(inst, "taunt")
            local_trace(inst, "solo-lock", round, path)
            return
        end
    end
    recover(inst, round, "perch-site-blocked")
end

local function move_perch(inst, round)
    local path = round.perch_path
    if
        not targetable(inst, round)
        or not path
        or geo.DistSq(geo.Point(inst), path.a) > 0.15 ^ 2
        or not perch_safe(inst, path.a, path.b)
    then
        recover(inst, round, "perch-release-invalidated")
        return
    end
    h.effect(round, round.marks, "bishop_crest", path.a)
    inst.Physics:Teleport(path.b.x, 0, path.b.z)
    inst.AnimState:PlayAnimation(CLIP .. "land")
    round.perch_moved_at = GetTime()
end

local function visible_and_solid(inst)
    return inst.entity:IsVisible()
        and not inst:HasTag("invisible")
        and not inst.components.health:IsInvincible()
        and inst.components.combat:CanBeAttacked()
end

local function settle_perch(inst, dt)
    local round = h.active(inst)
    if not round.perch_moved_at or GetTime() <= round.perch_moved_at then
        advance(inst, dt)
        return
    end
    local path, actual = round.perch_path, geo.Point(inst)
    if
        not targetable(inst, round)
        or not visible_and_solid(inst)
        or geo.DistSq(actual, path.b) > 0.13 ^ 2
        or geo.DistSq(actual, path.a) < 2 ^ 2
        or math.abs(actual.y) > 0.2
    then
        recover(inst, round, "perch-not-settled")
        return
    end
    if not round.perch then
        actual.y = 0
        round.perch = {
            from = path.a,
            point = actual,
            front_x = round.plan.dx,
            front_z = round.plan.dz,
            owner = inst,
            group = round.group,
            generation = round.generation,
        }
        local dx, dz = geo.Axis(path.a, actual)
        local side = round.plan.dx * -dz + round.plan.dz * dx >= 0 and -1 or 1
        local px, pz = -dz * side, dx * side
        local landing = geo.Offset(actual, px, pz, 0.50)
        h.effect(round, round.marks, "bishop_crest", landing)
        sample.Emit(h, round, "fold", landing, px, pz)
        h.sound(inst, "attack")
        TRACE(
            inst,
            "solo-go",
            round,
            { beat = "B5", x = landing.x, z = landing.z, dx = px, dz = pz, radius = 1.5, outward_only = true }
        )
        TRACE(inst, "solo-perch", round, {
            beat = "B5",
            x = actual.x,
            z = actual.z,
            from_x = path.a.x,
            from_z = path.a.z,
            can_attack = inst.components.combat:CanBeAttacked(),
            invincible = inst.components.health:IsInvincible(),
        })
        if
            not area_once(inst, round, landing, 1.5, function(at)
                return (at.x - landing.x) * px + (at.z - landing.z) * pz >= -0.08
            end)
        then
            return
        end
    end
    if GetTime() >= round.perch_moved_at + 9 * FRAMES then
        round.beat = "B6"
        inst.sg:GoToState(B6, round)
    end
end

local function valid_perch(inst, round)
    local mark = round.perch
    return targetable(inst, round)
        and mark
        and mark.owner == inst
        and mark.group == round.group
        and mark.generation == round.generation
        and visible_and_solid(inst)
        and geo.DistSq(geo.Point(inst), mark.point) <= 0.13 ^ 2
        and mark
end

local function perch_lip_clear(inst, mark, path)
    local blockers = geo.Blockers(mark.point, 8, inst)
    return geo.Clear(mark.from, mark.point, 0.56, blockers) and geo.Clear(path.a, path.b, path.half_width, blockers)
end

local function lock_lip(inst, round)
    local mark = valid_perch(inst, round)
    if not mark then
        recover(inst, round, "perch-invalidated")
        return
    end
    local dx, dz, length = geo.Axis(mark.from, mark.point)
    local side = mark.front_x * -dz + mark.front_z * dx >= 0 and -1 or 1
    local ax, az = -dz * side, dx * side
    local path = route(geo.Offset(mark.point, ax, az, 2), -dx, -dz, length, 0.75)
    if not perch_lip_clear(inst, mark, path) then
        recover(inst, round, "perch-lip-blocked")
        return
    end
    round.outgoing = path
    h.face(inst, path.dx, path.dz)
    h.sound(inst, "taunt")
    local_trace(inst, "solo-lock", round, path)
end

local function release_lip(inst, round)
    local mark, path = valid_perch(inst, round), round.outgoing
    if not mark or not path or not perch_lip_clear(inst, mark, path) then
        recover(inst, round, "lip-release-invalidated")
        return
    end
    launch_front(inst, round, path, "send")
end

local function attack_state(name, clip, length, timeline, next_state, update)
    return State({
        name = name,
        tags = { "busy", "attack" },
        onenter = function(inst, round)
            enter(inst, round, clip)
            inst.sg:SetTimeout(length)
        end,
        timeline = timeline,
        onupdate = update or advance,
        ontimeout = function(inst)
            recover(inst, h.active(inst), "front-deadline")
        end,
        onexit = function(inst, state)
            if state ~= REST and (not next_state or state ~= next_state) then
                M.Remove(inst, h.active(inst), state)
            end
        end,
    })
end

function M.Install(states, host)
    h = host
    local list = states.bishop
    list[#list + 1] = attack_state(B1, "gather", 2.6, {
        timed(15, function(inst, round)
            if not targetable(inst, round) then
                recover(inst, round, "lock-invalidated")
                return
            end
            local at = geo.Point(round.target)
            local dx, dz, distance = geo.Axis(round.plan.a, at)
            if distance < 0.65 or math.abs(at.y) > 0.2 then
                recover(inst, round, "lock-invalidated")
                return
            end
            round.plan = route(round.plan.a, dx, dz, 8)
            h.face(inst, dx, dz)
            h.sound(inst, "taunt")
            local_trace(inst, "solo-lock", round, round.plan)
        end),
        timed(28, function(inst, round)
            if geo.DistSq(geo.Point(inst), round.plan.a) > 0.15 ^ 2 then
                recover(inst, round, "owner-shifted")
                return
            end
            launch_front(inst, round, round.plan, "cast")
        end),
    }, B2)
    list[#list + 1] = attack_state(B2, "lean", 2, {
        timed(12, lock_bend),
        timed(24, function(inst, round)
            local path = round.outgoing
            if
                not live_shore(inst, round)
                or not path
                or not geo.Clear(path.a, path.b, WIDTH, geo.Blockers(path.a, 6, inst))
            then
                recover(inst, round, "shore-release-invalidated")
                return
            end
            h.clear(round.marks)
            sample.Emit(h, round, "fold", path.a, path.dx, path.dz)
            launch_front(inst, round, path, "fold")
        end),
    })
    list[#list + 1] = attack_state(B3, "load", 1.4, { timed(15, lock_knot_landing), timed(28, drop_knot) }, B4)
    list[#list + 1] = attack_state(B4, "reel", 2, { timed(12, lock_return), timed(25, release_return) })
    list[#list + 1] = attack_state(B5, "perch", 1.4, { timed(15, lock_perch), timed(30, move_perch) }, B6, settle_perch)
    list[#list + 1] = attack_state(B6, "lip", 2, { timed(14, lock_lip), timed(27, release_lip) })
    list[#list + 1] = State({
        name = REST,
        tags = { "busy" },
        onenter = function(inst, round)
            enter(inst, round, "settle")
            inst.AnimState:PushAnimation("idle_loop", true)
            TRACE(inst, "recovery", round, {
                beat = round.beat,
                can_attack = inst.components.combat:CanBeAttacked(),
                invincible = inst.components.health:IsInvincible(),
            })
        end,
        onupdate = function(inst)
            local round = h.active(inst)
            if inst:WantsToLevelUp() then
                inst.sg:GoToState("levelup")
            elseif not h.current(round) or GetTime() >= round.rest_until then
                inst.sg:GoToState("idle")
            end
        end,
        onexit = function(inst, state)
            M.Remove(inst, h.active(inst), state)
        end,
    })
end

function M.Launch(inst, target, go)
    local group, combat = inst._asc_chess_group, inst.components.combat
    local state = inst.sg.currentstate.name
    if
        not origin.Complete(group)
        or group.phase ~= "bishop-solo"
        or group.round
        or not h.eligible(inst, 3)
        or not h.player(target, inst)
        or combat.target ~= target
        or combat:InCooldown()
        or #AllPlayers > front.MAX_TARGETS
        or inst.components.health:IsInvincible()
        or (not h.neutral(inst) and state ~= "hit" and state ~= "walk_stop")
    then
        return false
    end
    if group.bishop_native_due then
        group.bishop_native_due = nil
        return false
    end
    local a, p = geo.Point(inst), geo.Point(target)
    local dx, dz, distance = geo.Axis(a, p)
    if distance < 0.8 or distance > 8.4 or math.abs(a.y) > 0.2 or math.abs(p.y) > 0.2 then
        return false
    end
    a.y = 0
    local beat = distance > 5.35 and "B1" or distance > 3.6 and "B3" or "B5"
    if beat == "B1" and not geo.Clear(a, geo.Offset(a, dx, dz, 0.4), WIDTH, geo.Blockers(a, 4, inst)) then
        return false
    end
    group.sequence = group.sequence + 1
    local round = {
        group = group,
        id = group.sequence,
        generation = group.generation,
        phase = group.phase,
        bishop = inst,
        target = target,
        plan = route(a, dx, dz, 8),
        side = group.sequence % 2 == 0 and 1 or -1,
        beat = beat,
        chain = beat .. "-" .. FOLLOW[beat],
        hits = { [beat] = {}, [FOLLOW[beat]] = {} },
        front_fx = {},
        marks = {},
        overlays = {},
    }
    group.round = round
    combat:StartAttack()
    h.face(inst, dx, dz)
    TRACE(inst, "solo-start", round, { chain = round.chain, x = a.x, z = a.z })
    go(inst.sg, STATES[beat], round)
    return true
end

return M
