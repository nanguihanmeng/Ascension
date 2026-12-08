local origin = require("ascension.bosses.shadow_chess.origin")
local geo = require("ascension.bosses.shadow_chess.geometry")
local front = require("ascension.bosses.shadow_chess.front")
local visual = require("ascension.bosses.shadow_chess.shore_fx")
local M, h = {}, nil
local B1, R2, WAIT = "asc_chess_b1", "asc_chess_r2", "asc_chess_shore_wait"
local BREST, RREST = "asc_chess_b1_recover", "asc_chess_r2_recover"
local BWIDTH, RWIDTH, RLENGTH = 0.8, 0.75, 3
local trace = origin.Trace

local function ready(group)
    return origin.Complete(group)
        and group.phase == "shore"
        and h.eligible(group.members.bishop, 2)
        and h.eligible(group.members.rook, 2)
end

local function projected(a, dx, dz, length)
    return { a = a, b = geo.Offset(a, dx, dz, length), dx = dx, dz = dz, nx = -dz, nz = dx, length = length }
end

local function source_plan(bishop, target)
    local p, t = geo.Point(bishop), geo.Point(target)
    local dx, dz, distance = geo.Axis(p, t)
    if distance < 3.25 or distance > 7 or math.abs(p.y) > 0.2 or math.abs(t.y) > 0.2 then
        return
    end
    local plan = projected(p, dx, dz, math.min(8, distance + 1))
    local blockers = geo.Blockers(geo.Offset(p, dx, dz, 4), 11, bishop)
    if not geo.Clear(p, plan.b, BWIDTH, blockers) then
        return
    end
    local safe = geo.Offset(p, dx, dz, math.min(distance, plan.length))
    if
        not geo.Clear(safe, geo.Offset(safe, plan.nx, plan.nz, 2.3), 0.45, blockers)
        and not geo.Clear(safe, geo.Offset(safe, plan.nx, plan.nz, -2.3), 0.45, blockers)
    then
        return
    end
    return plan
end

local function allowed(inst, round)
    return h.current(round)
        and ready(round.group)
        and h.player(round.target, inst)
        and round.bishop.components.combat.target == round.target
        and (not round.rook.sg:HasStateTag("attack") or h.active(round.rook) == round)
end

local function status(inst, round, beat)
    trace(inst, "recovery", round, {
        beat = beat,
        can_attack = inst.components.combat:CanBeAttacked(),
        invincible = inst.components.health:IsInvincible(),
    })
end

local function end_danger(inst, round, beat)
    if round.danger ~= beat then
        return
    end
    round.danger = nil
    trace(inst, "danger-end", round, { beat = beat })
end

local function close(round)
    if round.bowned or round.rowned then
        return
    end
    for _, list in ipairs({ round.bfx, round.shorefx, round.overlays }) do
        h.clear(list)
    end
    visual.Clear(h, round)
    if h.attached(round) then
        round.group.round = nil
        round.group.shore_yield = nil
        origin.MaybePair(round.group)
    end
end

local function remove_front(round)
    if round.feathers then
        round.feathers:Finish(round.token, "cancelled")
        round.feathers = nil
    end
    h.clear(round.bfx)
    visual.EndFront(h, round)
end

local function release(inst, round, role, reason)
    local key, beat = role == "bishop" and "bowned" or "rowned", role == "bishop" and "B1" or "R2"
    if not round[key] then
        return
    end
    round[key] = false
    if role == "bishop" then
        remove_front(round)
    else
        visual.EndRook(h, round)
    end
    end_danger(inst, round, beat)
    h.stop(inst)
    inst.SoundEmitter:KillSound("asc_chess_beat")
    close(round)
    trace(inst, "released", round, { beat = beat, reason = reason })
end

local function busy_round(inst, round)
    return inst ~= nil and inst.sg ~= nil and h.active(inst) == round
end

local function quiet(inst, round)
    if round.rest_until ~= nil then
        return
    end
    round.rest_until = GetTime() + 1.6
    trace(inst, "quiet", round, { seconds = 1.6, until_time = round.rest_until })
    local rook, bishop = round.rook, round.bishop
    if round.rowned and origin.Alive(rook) and busy_round(rook, round) and rook.sg.currentstate.name ~= RREST then
        rook.sg:GoToState(RREST, round)
    end
    if round.bowned and origin.Alive(bishop) and busy_round(bishop, round) and bishop.sg.currentstate.name ~= BREST then
        bishop.sg:GoToState(BREST, round)
    end
end

local function finish(inst, round, reason)
    remove_front(round)
    h.clear(round.shorefx)
    visual.EndRook(h, round)
    end_danger(inst, round, "B1")
    end_danger(inst, round, "R2")
    if reason ~= "endpoint" then
        trace(inst, "shore-skip", round, { reason = reason })
    end
    quiet(inst, round)
end

local function lip_clear(rook, arrival, incoming, from, lip)
    local blockers = geo.Blockers(arrival, 9, rook)
    local radius = rook:GetPhysicsRadius(0)
    return geo.Clear(from, lip.a, radius, blockers)
        and geo.Clear(lip.a, lip.b, radius, blockers)
        and geo.Clear(lip.b, geo.Offset(lip.b, lip.dx, lip.dz, radius * 0.75), radius, blockers)
        and geo.Clear(
            geo.Offset(arrival, incoming.dx, incoming.dz, -2),
            geo.Offset(arrival, incoming.dx, incoming.dz, 2.8),
            1.25,
            blockers
        )
end

function M.SelectRook(round, rook)
    if not h.current(round) or not origin.Member(round.group, "rook", rook) then
        return nil, "foreign-round"
    end
    if round.lip ~= nil then
        return nil, "already-consumed"
    end
    local shore = round.arrival
    if not shore or GetTime() > round.handoff_until then
        return nil, "no-live-shore"
    end
    if
        not allowed(rook, round)
        or rook.components.combat:InCooldown()
        or (not h.neutral(rook) and not (busy_round(rook, round) and rook.sg.currentstate.name == WAIT))
    then
        return nil, "native-priority"
    end
    local p, plan = geo.Point(rook), round.plan
    local _, offset = geo.Project(plan, p)
    if math.abs(offset) < 1.98 or math.abs(p.y) > 0.2 then
        return nil, "rook-inside"
    end
    local side = offset > 0 and 1 or -1
    local shoulder = geo.Offset(geo.Offset(shore, plan.dx, plan.dz, -0.25), plan.nx, plan.nz, side * 2.45)
    if geo.DistSq(p, shoulder) > 1.5 ^ 2 then
        return nil, "rook-too-far"
    end
    local lip = projected(shoulder, plan.dx, plan.dz, RLENGTH)
    if not lip_clear(rook, shore, plan, p, lip) then
        return nil, "outside-route-blocked"
    end
    lip.side = side
    round.lip = lip
    return lip
end

local function landed(inst, round, arrival)
    local rook = round.rook
    remove_front(round)
    end_danger(inst, round, "B1")
    round.arrival, round.handoff_until = arrival, GetTime() + 0.8
    local marker = h.effect(round, round.shorefx, "shore", arrival)
    if marker == nil then
        finish(inst, round, "no-shore-marker")
        return
    end
    visual.Shore(h, round, marker, arrival)
    trace(inst, "b1-arrive", round, { x = arrival.x, z = arrival.z, distance = round.plan.length })
    local lip, why = M.SelectRook(round, rook)
    if not lip then
        finish(inst, round, why)
        return
    end
    inst.sg:GoToState(BREST, round)
    rook.sg:GoToState(R2, round)
end

local function advance(inst, dt)
    local round = h.active(inst)
    if not h.attached(round) or not origin.Alive(inst) then
        return
    end
    if not round.feathers then
        if not allowed(inst, round) then
            finish(inst, round, "forecast-invalidated")
        end
        return
    end
    local people = h.participants(round, inst)
    local head = round.head
    if #people == 0 or not head:IsValid() then
        finish(inst, round, "front-absent")
        return
    end
    local plan, p = round.plan, geo.Point(head)
    local at = geo.Project(plan, p)
    local nextpoint = geo.Offset(plan.a, plan.dx, plan.dz, math.min(plan.length + 0.001, at + 7.5 * dt))
    if GetTime() >= round.scan_at then
        round.blockers = geo.Blockers(p, 4, inst)
        round.scan_at = GetTime() + 0.1
    end
    if not geo.Clear(p, nextpoint, BWIDTH, round.blockers) then
        round.feathers:Finish(round.token, "blocked")
        finish(inst, round, "front-blocked")
        return
    end
    head.Transform:SetPosition(nextpoint.x, 0, nextpoint.z)
    local actual = geo.Point(head)
    local sweep = round.feathers:Update(round.token, p, actual)
    if not sweep then
        finish(inst, round, "front-incoherent")
        return
    end
    visual.Front(h, round, actual)
    trace(
        inst,
        "b1-front",
        round,
        { x = actual.x, z = actual.z, first = sweep.first, last = sweep.last, width = 2 * BWIDTH, head = head.GUID }
    )
    for _, victim in ipairs(people) do
        local point = geo.Point(victim)
        if round.feathers:Claim(round.token, victim, point) then
            h.impact(inst, round, "B1", victim, point)
        end
        if not h.attached(round) or not origin.Alive(inst) then
            return
        end
    end
    if sweep.arrived then
        local actual_shore = h.current(round) and round.feathers:TakeArrival(round.token)
        if actual_shore then
            landed(inst, round, actual_shore)
        else
            finish(inst, round, "old-generation")
        end
    end
end

local function drive(inst, dt)
    local round = h.active(inst)
    if not h.attached(round) or not origin.Alive(inst) then
        return
    end
    local lip, p = round.lip, geo.Point(inst)
    if not round.r2_fired then
        if not allowed(inst, round) then
            finish(inst, round, "shore-invalidated")
            return
        end
        if lip.locked then
            return
        end
        local dx, dz, distance = geo.Axis(p, lip.a)
        if distance <= 0.035 then
            h.stop(inst)
        else
            h.face(inst, dx, dz)
            inst.Physics:SetMotorVelOverride(math.min(6.3, distance / (1.2 * FRAMES)), 0, 0)
        end
        return
    end
    local people = h.participants(round, inst)
    local along, lateral = geo.Project(lip, p)
    if #people == 0 or math.abs(lateral) > 0.24 or math.abs(p.y) > 0.22 or along < round.r2_last - 0.05 then
        finish(inst, round, "r2-interrupted")
        return
    end
    for _, victim in ipairs(people) do
        local vp = geo.Point(victim)
        local depth, across = geo.Project(lip, vp)
        if
            depth >= round.r2_last
            and depth <= math.min(along, RLENGTH)
            and along > round.r2_last
            and math.abs(across) <= RWIDTH
            and math.abs(vp.y) <= 0.35
        then
            h.impact(inst, round, "R2", victim, vp)
        end
        if not h.attached(round) or not origin.Alive(inst) then
            return
        end
    end
    round.stalled = along <= round.r2_last + 0.012 and round.stalled + dt or 0
    round.r2_last = math.max(along, round.r2_last)
    if along >= RLENGTH - 0.18 or round.stalled >= 0.18 then
        h.stop(inst)
        trace(
            inst,
            "r2-stop",
            round,
            { x = p.x, z = p.z, distance = along, reason = along >= RLENGTH - 0.18 and "endpoint" or "blocked" }
        )
        if along >= RLENGTH - 0.18 then
            visual.Brake(h, round, p)
        end
        finish(inst, round, along >= RLENGTH - 0.18 and "endpoint" or "r2-blocked")
        return
    end
    if GetTime() >= round.r2_scan then
        round.r2_scan = GetTime() + 0.1
        local ahead = geo.Offset(p, lip.dx, lip.dz, math.min(0.9, RLENGTH - along))
        if not geo.Clear(p, ahead, inst:GetPhysicsRadius(0), geo.Blockers(p, 4, inst)) then
            finish(inst, round, "r2-blocked")
            return
        end
    end
    visual.Lip(h, round, p)
    h.face(inst, lip.dx, lip.dz)
    inst.Physics:SetMotorVelOverride(math.min(5.1, (RLENGTH - 0.16 - along) / (1.2 * FRAMES)), 0, 0)
end

local function remember(inst, round, clip)
    inst.sg.statemem.asc_chess_round = round
    h.stop(inst)
    inst.AnimState:PlayAnimation(clip)
end

local function recover(name, role, clip)
    return State({
        name = name,
        tags = { "busy" },
        onenter = function(inst, round)
            remember(inst, round, clip)
            inst.AnimState:PushAnimation("idle_loop", true)
            status(inst, round, role == "bishop" and "B1" or "R2")
        end,
        onupdate = function(inst)
            local round = h.active(inst)
            if inst:WantsToLevelUp() then
                inst.sg:GoToState("levelup")
            elseif not h.current(round) or round.rest_until and GetTime() >= round.rest_until then
                inst.sg:GoToState("idle")
            end
        end,
        onexit = function(inst, nextstate)
            release(inst, h.active(inst), role, nextstate)
        end,
    })
end

function M.Install(states, host)
    h = host
    states.bishop = {
        State({
            name = B1,
            tags = { "busy", "attack" },
            onenter = function(inst, round)
                remember(inst, round, "asc_chess_bishop_gather")
                local p = round.plan
                inst.components.combat:StartAttack()
                h.face(inst, p.dx, p.dz)
                h.sound(inst, "idle")
                inst.sg:SetTimeout(3)
                if not visual.Forecast(h, round) then
                    round.preview_failed = true
                end
                trace(
                    inst,
                    "b1-start",
                    round,
                    { x = p.a.x, z = p.a.z, end_x = p.b.x, end_z = p.b.z, length = p.length }
                )
            end,
            timeline = {
                TimeEvent(15 * FRAMES, function(inst)
                    local round = h.active(inst)
                    if not allowed(inst, round) or round.preview_failed then
                        finish(inst, round, "no-forecast")
                        return
                    end
                    visual.Lock(h, round)
                    h.sound(inst, "taunt")
                    trace(inst, "b1-lock", round, { x = round.plan.b.x, z = round.plan.b.z })
                end),
                TimeEvent(28 * FRAMES, function(inst)
                    local round = h.active(inst)
                    if not allowed(inst, round) then
                        finish(inst, round, "forecast-invalidated")
                        return
                    end
                    local p = round.plan
                    if geo.DistSq(p.a, geo.Point(inst)) > 0.15 ^ 2 then
                        finish(inst, round, "bishop-shifted")
                        return
                    end
                    h.clear(round.bfx)
                    local head = h.effect(round, round.bfx, "feather", p.a)
                    if head == nil then
                        finish(inst, round, "no-visible-front")
                        return
                    end
                    h.face(head, p.dx, p.dz)
                    visual.Release(h, round, head)
                    round.head, round.danger, round.scan_at = head, "B1", 0
                    round.token = { owner = inst, group = round.group, generation = round.generation, round = round }
                    round.feathers = front.New(p, round.token, function()
                        return h.attached(round)
                    end)
                    inst.AnimState:PlayAnimation("asc_chess_bishop_release")
                    h.sound(inst, "attack")
                    trace(inst, "b1-go", round, { x = p.a.x, z = p.a.z, head = head.GUID })
                end),
            },
            onupdate = advance,
            ontimeout = function(inst)
                finish(inst, h.active(inst), "front-deadline")
            end,
            onexit = function(inst, nextstate)
                if nextstate ~= BREST then
                    M.Remove(inst, h.active(inst), "bishop")
                end
            end,
        }),
        recover(BREST, "bishop", "asc_chess_bishop_settle"),
    }
    states.rook[#states.rook + 1] = State({
        name = WAIT,
        tags = { "busy" },
        onenter = function(inst, round)
            remember(inst, round, "idle_loop")
        end,
        onexit = function(inst, state)
            if state ~= R2 and state ~= RREST then
                release(inst, h.active(inst), "rook", state)
            end
        end,
    })
    states.rook[#states.rook + 1] = State({
        name = R2,
        tags = { "busy", "attack" },
        onenter = function(inst, round)
            round.rowned = true
            local lip = round.lip
            remember(inst, round, lip.side == 1 and "asc_chess_rook_shoulder_a" or "asc_chess_rook_shoulder_b")
            h.face(inst, lip.dx, lip.dz)
            h.sound(inst, "idle")
            inst.sg:SetTimeout(1.8)
            trace(inst, "r2-start", round, { x = lip.a.x, z = lip.a.z, side = lip.side })
        end,
        timeline = {
            TimeEvent(10 * FRAMES, function(inst)
                local round, p = h.active(inst), geo.Point(inst)
                local lip = round.lip
                h.stop(inst)
                if not allowed(inst, round) or geo.DistSq(p, lip.a) > 0.18 ^ 2 or round.preview_failed then
                    finish(inst, round, "shoulder-unplanted")
                    return
                end
                local locked = projected(p, lip.dx, lip.dz, RLENGTH)
                locked.side, locked.locked = lip.side, true
                round.lip = locked
                h.face(inst, locked.dx, locked.dz)
                if not visual.Shoulder(h, round) then
                    finish(inst, round, "no-lip-effect")
                    return
                end
                trace(inst, "r2-lock", round, { x = p.x, z = p.z, side = lip.side })
            end),
            TimeEvent(12 * FRAMES, function(inst)
                h.sound(inst, "attack_grunt")
            end),
            TimeEvent(22 * FRAMES, function(inst)
                local round, p = h.active(inst), geo.Point(inst)
                local lip = round.lip
                if
                    not allowed(inst, round)
                    or not lip.locked
                    or geo.DistSq(p, lip.a) > 0.15 ^ 2
                    or not lip_clear(inst, round.arrival, round.plan, p, lip)
                then
                    finish(inst, round, "lip-lost-before-release")
                    return
                end
                round.r2_fired, round.r2_last, round.stalled, round.r2_scan = true, 0, 0, 0
                round.danger = "R2"
                visual.Rush(h, round)
                inst.AnimState:PlayAnimation(lip.side == 1 and "asc_chess_rook_lip_a" or "asc_chess_rook_lip_b")
                inst.components.combat:StartAttack()
                h.sound(inst, "attack")
                trace(inst, "r2-go", round, { x = p.x, z = p.z, dx = lip.dx, dz = lip.dz, width = 2 * RWIDTH })
            end),
        },
        onupdate = drive,
        ontimeout = function(inst)
            finish(inst, h.active(inst), "r2-deadline")
        end,
        onexit = function(inst, state)
            if state ~= RREST then
                M.Remove(inst, h.active(inst), "rook")
            end
        end,
    })
    states.rook[#states.rook + 1] = recover(RREST, "rook", "asc_chess_rook_brake")
end

function M.Remove(inst, round, role)
    if not h.attached(round) then
        return
    end
    if role == "bishop" and round.danger == "B1" then
        remove_front(round)
    end
    release(inst, round, role, "owner-left")
    if h.attached(round) and round.danger == nil then
        finish(inst, round, "owner-left")
    end
end

function M.Transition(round)
    local b, r = round.bishop, round.rook
    if not origin.Alive(b) then
        M.Remove(b, round, "bishop")
    end
    if not origin.Alive(r) then
        M.Remove(r, round, "rook")
    end
    if h.attached(round) and not round.danger then
        finish(origin.Alive(b) and b or r, round, "phase-transition")
    end
end

function M.Yield(rook, target)
    local group = rook._asc_chess_group
    if not ready(group) or group.round ~= nil or not h.player(target, rook) then
        return false
    end
    if group.shore_yield == nil then
        group.shore_yield = GetTime() + 0.28
    end
    local bishop = group.members.bishop
    return GetTime() < group.shore_yield and h.neutral(bishop) and bishop.components.combat:CanAttack(target)
end

function M.Launch(bishop, target, go)
    local group = bishop._asc_chess_group
    if
        not ready(group)
        or group.round ~= nil
        or not h.player(target, bishop)
        or bishop.components.combat.target ~= target
        or bishop.components.combat:InCooldown()
        or #AllPlayers > 6
    then
        return false
    end
    if not h.neutral(bishop) and bishop.sg.currentstate.name ~= "hit" then
        return false
    end
    local rook = group.members.rook
    if rook.sg:HasStateTag("attack") then
        return false
    end
    local plan = source_plan(bishop, target)
    if plan == nil then
        return false
    end
    group.sequence = group.sequence + 1
    local round = {
        id = group.sequence,
        generation = group.generation,
        group = group,
        phase = "shore",
        edge = "shore",
        bishop = bishop,
        rook = rook,
        target = target,
        plan = plan,
        bowned = true,
        bfx = {},
        shorefx = {},
        overlays = {},
        hits = { B1 = {}, R2 = {} },
    }
    visual.New(round)
    group.round = round
    if h.neutral(rook) and not rook.components.combat:InCooldown() then
        round.rowned = true
        rook.sg:GoToState(WAIT, round)
    end
    go(bishop.sg, B1, round)
    return true
end

return M
