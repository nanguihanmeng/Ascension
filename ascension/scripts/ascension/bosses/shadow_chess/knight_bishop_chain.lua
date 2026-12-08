local origin = require("ascension.bosses.shadow_chess.origin")
local geo = require("ascension.bosses.shadow_chess.geometry")
local front = require("ascension.bosses.shadow_chess.front")
local sample = require("ascension.bosses.shadow_chess.combat_fx")

local M, h = {}, nil
local K1, KREST = "asc_chess_k1", "asc_chess_k1_recover"
local WAIT, B2, TURN, OUT, BREST =
    "asc_chess_return_wait", "asc_chess_b2", "asc_chess_b2_turn", "asc_chess_b2_out", "asc_chess_b2_recover"
local STEP, TOE, TOE_SIDE, BITE, RETREAT = 0.72, 1.0, 0.47, 2.6, 1.02
local TRACE = origin.Trace

local function ready(group)
    return origin.Complete(group)
        and group.phase == "return"
        and h.eligible(group.members.knight, 2)
        and h.eligible(group.members.bishop, 2)
end

local function valid(round, actor)
    return h.current(round)
        and ready(round.group)
        and h.player(round.target, actor)
        and actor.components.combat.target == round.target
end

local function plan(a, dx, dz, length)
    return {
        a = a,
        b = geo.Offset(a, dx, dz, length),
        dx = dx,
        dz = dz,
        nx = -dz,
        nz = dx,
        length = length,
        exact_stop = true,
    }
end

local function paint(here, list, name, p, scale, colour, glow)
    local fx = h.effect(here, list, name, p)
    if fx then
        fx.Transform:SetScale(scale, scale, scale)
        fx.AnimState:SetMultColour(unpack(colour))
        fx.AnimState:SetAddColour(glow * colour[1], glow * colour[2], glow * colour[3], 0)
    end
    return fx
end

local AMBER, BLUE, WHITE = { 0.95, 0.56, 0.29, 0.98 }, { 0.38, 0.79, 0.98, 0.95 }, { 0.84, 0.95, 1, 0.98 }

local function move(fx, p)
    if fx and fx:IsValid() then
        fx.Transform:SetPosition(p.x, 0, p.z)
    end
end

local function end_danger(inst, round, beat)
    if round.danger == beat then
        round.danger = nil
        TRACE(inst, "danger-end", round, { beat = beat })
    end
end

local function clear_front(round)
    if round.front then
        round.front:Finish(round.token, "settled")
        round.front = nil
    end
    h.clear(round.bfx)
    sample.EndFront(round, "wing")
    round.flying, round.head = nil, nil
end

local function release(inst, round, role, reason)
    if not h.attached(round) or not round.owned[role] then
        return
    end
    round.owned[role] = nil
    local beat = role == "knight" and "K1" or "B2"
    if role == "knight" then
        h.clear(round.kfx)
        inst.Transform:SetFourFaced()
    else
        clear_front(round)
        h.clear(round.footfx)
        sample.Clear(h, round)
    end
    h.stop(inst)
    inst.SoundEmitter:KillSound("asc_chess_beat")
    end_danger(inst, round, beat)
    if next(round.owned) == nil then
        for _, list in ipairs({ round.footfx, round.turnfx, round.overlays }) do
            h.clear(list)
        end
        sample.Clear(h, round)
        round.group.round = nil
        round.group.return_yield = nil
        origin.MaybePair(round.group)
    end
    TRACE(inst, "released", round, { beat = beat, reason = reason })
end

local function finish(inst, round, reason)
    if not h.attached(round) or round.rest_until then
        return
    end
    clear_front(round)
    h.clear(round.footfx)
    h.clear(round.kfx)
    h.clear(round.turnfx)
    end_danger(inst, round, "K1")
    end_danger(inst, round, "B2")
    round.rest_until = GetTime() + 1.6
    local bishop, knight = round.bishop, round.knight
    if round.claimed then
        local p = round.front_last
        TRACE(bishop, "b2-end", round, { reason = reason, part = round.part, x = p and p.x, z = p and p.z })
    else
        TRACE(inst, "return-skip", round, { reason = reason })
    end
    TRACE(inst, "quiet", round, { seconds = 1.6, until_time = round.rest_until })
    if
        round.owned.knight
        and origin.Alive(knight)
        and h.active(knight) == round
        and knight.sg.currentstate.name ~= KREST
    then
        knight.sg:GoToState(KREST, round)
    end
    if
        round.owned.bishop
        and origin.Alive(bishop)
        and h.active(bishop) == round
        and bishop.sg.currentstate.name ~= BREST
    then
        bishop.sg:GoToState(BREST, round)
    end
end

function M.Remove(inst, round, role)
    if not h.attached(round) then
        return
    end
    release(inst, round, role, "owner-left")
    if h.attached(round) and not round.flying then
        finish(inst, round, "owner-left")
    end
end

function M.Transition(round)
    if not origin.Alive(round.knight) then
        M.Remove(round.knight, round, "knight")
    end
    if not origin.Alive(round.bishop) then
        M.Remove(round.bishop, round, "bishop")
    end
    if h.attached(round) and not round.flying then
        finish(origin.Alive(round.knight) and round.knight or round.bishop, round, "phase-transition")
    end
end

function M.ClaimFoot(round, bishop, foot)
    if
        not h.current(round)
        or not origin.Member(round.group, "bishop", bishop)
        or foot == nil
        or foot ~= round.foot
        or foot.round ~= round
        or foot.group ~= round.group
        or foot.generation ~= round.generation
        or foot.owner ~= round.knight
        or not origin.Member(round.group, "knight", foot.owner)
    then
        return nil, "foreign-foot"
    end
    if round.claimed then
        return nil, "already-consumed"
    end
    if GetTime() > foot.until_time or not foot.marker:IsValid() then
        return nil, "foot-expired"
    end
    if
        not valid(round, bishop)
        or bishop.components.combat:InCooldown()
        or (bishop.sg.currentstate.name ~= WAIT and not h.neutral(bishop))
    then
        return nil, "native-priority"
    end
    local p = geo.Point(bishop)
    local dx, dz, length = geo.Axis(p, foot.point)
    if length < 1.5 or length > 7.5 or math.abs(p.y) > 0.2 then
        return nil, "foot-out-of-reach"
    end
    round.claimed = true
    local route = plan(p, dx, dz, length)
    route.b = foot.point
    return route
end

local function leave_foot(inst, round, p, dx, dz, distance)
    h.stop(inst)
    local at = round.footpoint
    local mark = paint(round, round.footfx, "lifted_hoof", at, 1.15, AMBER, 0.61)
    if mark == nil then
        finish(inst, round, "foot-fx")
        return
    end
    at = geo.Point(mark)
    h.face(mark, dx, dz)
    round.foot = {
        owner = inst,
        group = round.group,
        generation = round.generation,
        round = round,
        point = at,
        dx = dx,
        dz = dz,
        marker = mark,
        until_time = GetTime() + 0.8,
    }
    TRACE(inst, "k1-foot", round, {
        x = at.x,
        z = at.z,
        dx = dx,
        dz = dz,
        foot = mark.GUID,
        distance = distance,
        from_x = round.retreat_from.x,
        from_z = round.retreat_from.z,
        end_x = p.x,
        end_z = p.z,
    })
    local bishop = round.bishop
    local incoming, reason = M.ClaimFoot(round, bishop, round.foot)
    if not incoming then
        finish(inst, round, reason)
        return
    end
    round.owned.bishop, round.incoming = true, incoming
    inst.sg:GoToState(KREST, round)
    bishop.sg:GoToState(B2, round)
end

-- One bounded motor update per SG tick. Retreat provenance comes from the world transform.
local function footwork(inst, dt)
    local round = h.active(inst)
    if not h.attached(round) or not origin.Alive(inst) then
        return
    end
    if not valid(round, inst) then
        finish(inst, round, "knight-priority")
        return
    end
    local p, k = geo.Point(inst), round.plan
    if math.abs(p.y) > 0.2 then
        finish(inst, round, "foot-airborne")
        return
    end
    if round.retreat_from then
        local dx, dz, distance = geo.Axis(round.retreat_from, p)
        if distance >= RETREAT then
            if dx * k.dx + dz * k.dz > -0.35 or geo.DistSq(round.footpoint, p) <= 1 then
                finish(inst, round, "foot-not-departed")
            else
                leave_foot(inst, round, p, dx, dz, distance)
            end
            return
        end
        local nextpoint = geo.Offset(p, round.retreat_dx, round.retreat_dz, 0.4)
        if not geo.Clear(p, nextpoint, 0.53, round.retreat_blockers) then
            finish(inst, round, "foot-not-departed")
            return
        end
        inst.Physics:SetMotorVelOverride(4.5, 0, 0)
    elseif not round.body then
        -- A scaled native motor can step through the set point. Signed progress
        -- brakes there instead of treating the overshoot as more forward travel.
        local remaining = STEP - geo.Project(k, p)
        if remaining <= 0.024 then
            h.stop(inst)
        else
            inst.Physics:SetMotorVelOverride(math.min(4.8, remaining / (2.4 * FRAMES)), 0, 0)
        end
    end
end

local function start_leg(round, route, part)
    round.route, round.part, round.flying, round.scan_at = route, part, true, 0
    round.token = { owner = round.bishop, group = round.group, generation = round.generation, round = round }
    round.front = front.New(route, round.token, function()
        return h.attached(round)
    end)
end

-- One position and sweep per SG tick, at most six players, one local blocker scan per 0.1 s.
local function advance(inst, dt)
    local round = h.active(inst)
    if not h.attached(round) or not origin.Alive(inst) then
        return
    end
    if not round.flying then
        if not valid(round, inst) then
            finish(inst, round, "bishop-priority")
        end
        return
    end
    local head, route, part = round.head, round.route, round.part
    local people = h.participants(round, inst)
    if not head:IsValid() or #people == 0 then
        finish(inst, round, "head-lost")
        return
    end
    local p = geo.Point(head)
    if GetTime() >= round.scan_at then
        round.blockers = geo.Blockers(p, 4, inst)
        round.scan_at = GetTime() + 0.1
    end
    local along = geo.Project(route, p)
    local nextpoint = along + 7.5 * dt
    local want = nextpoint >= route.length and route.b or geo.Offset(route.a, route.dx, route.dz, nextpoint)
    if not geo.Clear(p, want, front.HALF_WIDTH, round.blockers) then
        finish(inst, round, part == "in" and "inbound-blocked" or "outbound-blocked")
        return
    end
    move(head, want)
    local actual = geo.Point(head)
    local sweep = round.front:Update(round.token, p, actual)
    if not sweep then
        finish(inst, round, "front-incoherent")
        return
    end
    round.front_last = actual
    TRACE(
        inst,
        "b2-front",
        round,
        { head = head.GUID, part = part, x = actual.x, z = actual.z, first = sweep.first, last = sweep.last }
    )
    if part == "out" then
        if sweep.last > sweep.first and GetTime() >= (round.sample_at or 0) then
            round.sample_at = GetTime() + 0.12
            sample.Emit(h, round, "wing", actual, route.dx, route.dz)
        end
        for _, victim in ipairs(people) do
            local contact = geo.Point(victim)
            if round.front:Claim(round.token, victim, contact) then
                h.impact(inst, round, "B2", victim, contact)
            end
            if not h.attached(round) or not origin.Alive(inst) then
                return
            end
        end
    end
    if not sweep.arrived then
        return
    end
    if part == "out" then
        finish(inst, round, "endpoint")
        return
    end
    local foot = round.foot
    if not h.current(round) or not foot.marker:IsValid() or not round.front:TakeArrival(round.token) then
        finish(inst, round, "no-live-foot")
        return
    end
    round.front:Finish(round.token, "turned")
    round.front, round.flying = nil, nil
    round.outgoing = plan(actual, foot.dx, foot.dz, 4)
    TRACE(
        inst,
        "b2-turn",
        round,
        { head = head.GUID, foot = foot.marker.GUID, x = actual.x, z = actual.z, dx = foot.dx, dz = foot.dz }
    )
    inst.sg:GoToState(TURN, round)
end

local function enter(inst, round, clip)
    inst.sg.statemem.asc_chess_round = round
    h.stop(inst)
    inst.AnimState:PlayAnimation(clip)
end

local function recovery(name, role, clip)
    return State({
        name = name,
        tags = { "busy" },
        onenter = function(inst, round)
            enter(inst, round, clip)
            inst.AnimState:PushAnimation("idle_loop", true)
            TRACE(inst, "recovery", round, {
                beat = role == "knight" and "K1" or "B2",
                can_attack = inst.components.combat:CanBeAttacked(),
                invincible = inst.components.health:IsInvincible(),
            })
        end,
        onupdate = function(inst)
            local round = h.active(inst)
            if inst:WantsToLevelUp() then
                inst.sg:GoToState("levelup")
            elseif not h.attached(round) or round.rest_until and GetTime() >= round.rest_until then
                inst.sg:GoToState("idle")
            end
        end,
        onexit = function(inst, state)
            release(inst, h.active(inst), role, state)
        end,
    })
end

local function bite(inst, round)
    if not valid(round, inst) or not round.body or geo.DistSq(geo.Point(inst), round.body) > 0.14 ^ 2 then
        finish(inst, round, "bite-unplanted")
        return
    end
    local k = round.plan
    inst.AnimState:PlayAnimation("asc_chess_knight_snap")
    h.sound(inst, "attack_grunt")
    local slash = paint(round, round.kfx, "rookless_claw", round.body, 0.67, AMBER, 0.34)
    if slash then
        h.face(slash, k.dx, k.dz)
    end
    round.danger = "K1"
    TRACE(inst, "k1-bite", round, { x = round.body.x, z = round.body.z, dx = k.dx, dz = k.dz, radius = BITE })
    for _, victim in ipairs(h.participants(round, inst)) do
        local p = geo.Point(victim)
        local dx, dz, length = geo.Axis(round.body, p)
        if length <= BITE and math.abs(p.y) <= 0.22 and dx * k.dx + dz * k.dz >= math.cos(40 / RADIANS) then
            h.impact(inst, round, "K1", victim, p)
        end
        if not h.attached(round) or not origin.Alive(inst) or round.rest_until then
            return
        end
    end
    end_danger(inst, round, "K1")
end

function M.Install(states, host)
    h = host
    states.knight[#states.knight + 1] = State({
        name = K1,
        tags = { "busy", "attack" },
        onenter = function(inst, round)
            inst.Transform:SetEightFaced()
            enter(inst, round, "asc_chess_knight_bite_load")
            h.face(inst, round.plan.dx, round.plan.dz)
            inst.components.combat:StartAttack()
            h.sound(inst, "attack_grunt")
            inst.sg:SetTimeout(1.52)
            TRACE(inst, "k1-start", round, { x = round.plan.a.x, z = round.plan.a.z })
        end,
        timeline = {
            TimeEvent(9 * FRAMES, function(inst)
                local round, p = h.active(inst), geo.Point(inst)
                local k = round.plan
                h.stop(inst)
                local toe = geo.Offset(geo.Offset(p, k.dx, k.dz, TOE), k.nx, k.nz, -TOE_SIDE)
                if
                    not valid(round, inst)
                    or geo.DistSq(p, round.plantpoint) > 0.13 ^ 2
                    or not geo.Clear(p, toe, 0.23, geo.Blockers(p, 4, inst))
                then
                    TRACE(
                        inst,
                        "k1-plant-reject",
                        round,
                        { x = p.x, z = p.z, aim_x = round.plantpoint.x, aim_z = round.plantpoint.z }
                    )
                    finish(inst, round, "foot-not-planted")
                    return
                end
                round.body, round.footpoint = p, toe
                h.sound(inst, "attack")
                TRACE(inst, "k1-plant", round, { x = toe.x, z = toe.z, body_x = p.x, body_z = p.z })
            end),
            TimeEvent(20 * FRAMES, function(inst)
                bite(inst, h.active(inst))
            end),
            TimeEvent(26 * FRAMES, function(inst)
                local round, p = h.active(inst), geo.Point(inst)
                local k = round.plan
                if not valid(round, inst) then
                    finish(inst, round, "foot-not-departed")
                    return
                end
                local blockers = geo.Blockers(p, 4, inst)
                for side = 1, -1, -2 do
                    local dx, dz = -0.64 * k.dx + side * 0.7683749085 * k.nx, -0.64 * k.dz + side * 0.7683749085 * k.nz
                    if geo.Clear(p, geo.Offset(p, dx, dz, 1.27), 0.53, blockers) then
                        round.retreat_from, round.retreat_dx, round.retreat_dz, round.retreat_blockers =
                            p, dx, dz, blockers
                        inst.AnimState:PlayAnimation("asc_chess_knight_unweight")
                        h.face(inst, dx, dz)
                        return
                    end
                end
                finish(inst, round, "foot-not-departed")
            end),
        },
        onupdate = footwork,
        ontimeout = function(inst)
            finish(inst, h.active(inst), "foot-not-departed")
        end,
        onexit = function(inst, state)
            local round = h.active(inst)
            h.clear(round.kfx)
            if state ~= KREST then
                M.Remove(inst, round, "knight")
            end
        end,
    })
    states.knight[#states.knight + 1] = recovery(KREST, "knight", "asc_chess_knight_bite_settle")
    states.bishop[#states.bishop + 1] = State({
        name = WAIT,
        tags = { "busy" },
        onenter = function(inst, round)
            enter(inst, round, "idle_loop")
        end,
        onexit = function(inst, state)
            if state ~= B2 and state ~= BREST then
                M.Remove(inst, h.active(inst), "bishop")
            end
        end,
    })
    states.bishop[#states.bishop + 1] = State({
        name = B2,
        tags = { "busy", "attack" },
        onenter = function(inst, round)
            enter(inst, round, "asc_chess_bishop_fold_pre")
            h.face(inst, round.incoming.dx, round.incoming.dz)
            h.sound(inst, "idle")
            paint(round, round.turnfx, "return_gather", round.incoming.a, 0.64, BLUE, 0.28)
            inst.sg:SetTimeout(2)
            TRACE(
                inst,
                "b2-start",
                round,
                { x = round.incoming.a.x, z = round.incoming.a.z, foot = round.foot.marker.GUID }
            )
        end,
        timeline = {
            TimeEvent(20 * FRAMES, function(inst)
                local round, p = h.active(inst), geo.Point(inst)
                if
                    not valid(round, inst)
                    or not round.foot.marker:IsValid()
                    or geo.DistSq(p, round.incoming.a) > 0.1 ^ 2
                then
                    finish(inst, round, "inbound-invalid")
                    return
                end
                h.clear(round.turnfx)
                local head = paint(round, round.bfx, "feather", p, 0.77, BLUE, 0.48)
                if head == nil then
                    finish(inst, round, "head-fx")
                    return
                end
                round.head = head
                h.face(head, round.incoming.dx, round.incoming.dz)
                inst.AnimState:PlayAnimation("asc_chess_bishop_fold_cast")
                inst.components.combat:StartAttack()
                start_leg(round, round.incoming, "in")
                TRACE(inst, "b2-go", round, { head = head.GUID, x = p.x, z = p.z, part = "in" })
            end),
        },
        onupdate = advance,
        ontimeout = function(inst)
            finish(inst, h.active(inst), "inbound-deadline")
        end,
        onexit = function(inst, state)
            if state ~= TURN and state ~= BREST then
                M.Remove(inst, h.active(inst), "bishop")
            end
        end,
    })
    states.bishop[#states.bishop + 1] = State({
        name = TURN,
        tags = { "busy", "attack" },
        onenter = function(inst, round)
            enter(inst, round, "asc_chess_bishop_fold_turn")
            h.sound(inst, "disappear")
            local curve = paint(round, round.turnfx, "return_fold", round.outgoing.a, 0.97, BLUE, 0.47)
            if curve then
                h.face(curve, round.outgoing.dx, round.outgoing.dz)
            end
        end,
        timeline = {
            TimeEvent(12 * FRAMES, function(inst)
                local round = h.active(inst)
                local route = round.outgoing
                h.face(inst, route.dx, route.dz)
                h.face(round.head, route.dx, route.dz)
                sample.Emit(h, round, "wing", route.a, route.dx, route.dz)
                h.sound(inst, "taunt")
            end),
            TimeEvent(24 * FRAMES, function(inst)
                local round = h.active(inst)
                if not valid(round, inst) or not round.head:IsValid() or not round.foot.marker:IsValid() then
                    finish(inst, round, "turn-invalid")
                    return
                end
                inst.sg:GoToState(OUT, round)
            end),
        },
        onupdate = advance,
        onexit = function(inst, state)
            if state ~= OUT and state ~= BREST then
                M.Remove(inst, h.active(inst), "bishop")
            end
        end,
    })
    states.bishop[#states.bishop + 1] = State({
        name = OUT,
        tags = { "busy", "attack" },
        onenter = function(inst, round)
            enter(inst, round, "asc_chess_bishop_fold_cast")
            h.clear(round.turnfx)
            h.clear(round.footfx)
            h.sound(inst, "attack")
            local route = round.outgoing
            round.head.Transform:SetScale(1.06, 1.06, 1.06)
            round.head.AnimState:SetMultColour(unpack(WHITE))
            round.head.AnimState:SetAddColour(0.54, 0.69, 0.85, 0)
            start_leg(round, route, "out")
            round.danger = "B2"
            sample.Emit(h, round, "fold", route.a, route.dx, route.dz)
            TRACE(
                inst,
                "b2-out",
                round,
                { head = round.head.GUID, x = route.a.x, z = route.a.z, dx = route.dx, dz = route.dz }
            )
            inst.sg:SetTimeout(1.1)
        end,
        onupdate = advance,
        ontimeout = function(inst)
            finish(inst, h.active(inst), "outbound-deadline")
        end,
        onexit = function(inst, state)
            if state ~= BREST then
                M.Remove(inst, h.active(inst), "bishop")
            end
        end,
    })
    states.bishop[#states.bishop + 1] = recovery(BREST, "bishop", "asc_chess_bishop_settle")
end

function M.Yield(bishop, target)
    local group = bishop._asc_chess_group
    if not ready(group) or group.round ~= nil or not h.player(target, bishop) then
        return false
    end
    local knight = group.members.knight
    local combat = knight.components.combat
    if group.return_yield == nil then
        group.return_yield = GetTime() + 0.32
    end
    return GetTime() < group.return_yield
        and h.neutral(knight)
        and not combat:InCooldown()
        and geo.DistSq(geo.Point(knight), geo.Point(target)) <= BITE ^ 2
end

function M.Launch(knight, target, go)
    local group = knight._asc_chess_group
    if
        not ready(group)
        or group.round ~= nil
        or #AllPlayers > 6
        or not h.player(target, knight)
        or knight.components.combat.target ~= target
        or knight.components.combat:InCooldown()
    then
        return false
    end
    if not h.neutral(knight) and knight.sg.currentstate.name ~= "hit" then
        return false
    end
    local bishop = group.members.bishop
    if bishop.sg:HasStateTag("attack") or bishop.components.combat:InCooldown() then
        return false
    end
    local p, t = geo.Point(knight), geo.Point(target)
    local dx, dz, distance = geo.Axis(p, t)
    if distance < 1.25 or distance > BITE or math.abs(p.y) > 0.2 or math.abs(t.y) > 0.2 then
        return false
    end
    local plant = geo.Offset(p, dx, dz, STEP)
    if not geo.Clear(p, plant, 0.53, geo.Blockers(p, 4, knight)) then
        return false
    end
    group.sequence = group.sequence + 1
    local round = {
        group = group,
        id = group.sequence,
        generation = group.generation,
        phase = "return",
        edge = "return",
        knight = knight,
        bishop = bishop,
        target = target,
        plan = plan(p, dx, dz, STEP),
        plantpoint = plant,
        owned = { knight = true },
        hits = { K1 = {}, B2 = {} },
        footfx = {},
        kfx = {},
        bfx = {},
        turnfx = {},
        overlays = {},
    }
    group.round = round
    if
        h.neutral(bishop)
        and not bishop.components.combat:InCooldown()
        and bishop.components.combat.target == target
    then
        round.owned.bishop = true
        bishop.sg:GoToState(WAIT, round)
    end
    go(knight.sg, K1, round)
    return true
end

return M
