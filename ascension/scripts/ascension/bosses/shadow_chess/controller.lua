local origin = require("ascension.bosses.shadow_chess.origin")
local geo = require("ascension.bosses.shadow_chess.geometry")
local shore = require("ascension.bosses.shadow_chess.bishop_rook_chain")
local back = require("ascension.bosses.shadow_chess.knight_bishop_chain")
local solo = require("ascension.bosses.shadow_chess.rook")
local knight_solo = require("ascension.bosses.shadow_chess.knight")
local bishop_solo = require("ascension.bosses.shadow_chess.bishop")
local sample = require("ascension.bosses.shadow_chess.combat_fx")
local M = { states = {} }
local ROOK, ROOK_REST = "asc_chess_rook", "asc_chess_rook_recover"
local WAIT, KNIGHT, KNIGHT_REST = "asc_chess_knight_wait", "asc_chess_knight", "asc_chess_knight_recover"
local QUARTER, SWEEP_TIME = math.pi / 4, 8 * FRAMES
local REST, ROOK_SPEED, KNIGHT_SPEED = 2, 9.6, 6.4
local ROAR_GRACE, BISHOP_PREP = 1.74, 29 * FRAMES
local PAIR_HANDOFF, PAIR_REST = 0.8, 1.6
local TRANSFORM_WAIT = 7
local DAMAGE_EXCLUDE = { "playerghost", "flight", "notarget", "noattack", "invisible", "shadowchesspiece" }
local trace = origin.Trace

local function native_eligible(inst, level)
    return origin.Alive(inst)
        and not inst:IsAsleep()
        and inst.level == level
        and not inst:WantsToLevelUp()
        and inst.components.ascension_boss == nil
        and inst.components.combat.areahitrange == nil
end

local function full_team(group)
    if not origin.Complete(group) then
        return false
    end
    if group.phase == "rook-solo" then
        return native_eligible(group.members.rook, 3)
    end
    if group.phase == "pair" then
        return native_eligible(group.members.rook, 2) and native_eligible(group.members.knight, 2)
    end
    return group.phase == "trio"
        and native_eligible(group.members.rook, 1)
        and native_eligible(group.members.knight, 1)
        and native_eligible(group.members.bishop, 1)
end

local function attached(round)
    return round ~= nil and round.group.round == round
end

local function current(round)
    return attached(round) and round.group.generation == round.generation
end

local function player(p, inst)
    return origin.Alive(p)
        and p:HasTag("player")
        and not p:HasAnyTag(unpack(DAMAGE_EXCLUDE))
        and p.components.combat ~= nil
        and inst.components.combat:CanTarget(p)
end

local function participants(round, actor)
    local list = {}
    if #AllPlayers > 6 then
        return list
    end
    for _, p in ipairs(AllPlayers) do
        if player(p, actor) and geo.DistSq(geo.Point(p), round.plan.a) <= 17 ^ 2 then
            list[#list + 1] = p
        end
    end
    return list
end

local function target_valid(inst, round)
    return inst.components.combat.target == round.target
        and player(round.target, inst)
        and geo.DistSq(geo.Point(round.target), round.plan.a) <= 17 ^ 2
end

local function face(inst, dx, dz)
    inst.Transform:SetRotation(-math.atan2(dz, dx) * RADIANS)
end

local function stop(inst)
    inst.Physics:ClearMotorVelOverride()
    inst.components.locomotor:Stop()
end

local function sound(inst, name)
    local path = inst.sounds[name]
    if path ~= nil then
        inst.SoundEmitter:KillSound("asc_chess_beat")
        inst.SoundEmitter:PlaySound(path, "asc_chess_beat")
    end
end

local function clear(list)
    for _, fx in ipairs(list) do
        if fx:IsValid() then
            fx:Remove()
        end
    end
    for index = #list, 1, -1 do
        list[index] = nil
    end
end

local function effect(round, list, kind, p)
    local fx = SpawnPrefab("asc_shadow_chess_" .. kind)
    if fx == nil then
        return
    end
    fx._asc_chess_fx_group = round.group.id
    fx.Transform:SetPosition(p.x, 0, p.z)
    list[#list + 1] = fx
    return fx
end

local sample_host = { effect = effect, face = face, clear = clear }

local function sample_hit(round, beat)
    return (round.phase == "rook-solo" and round.chain == "R1-R2" and (beat == "R1" or beat == "R2"))
        or (round.phase == "knight-solo" and (beat == "K1" or beat == "K2"))
        or (round.phase == "return" and beat == "B2")
        or round.phase == "bishop-solo"
end

local function cue(round, list, name, point, dx, dz, scale, reuse)
    local fx = reuse and list[1] or nil
    if fx ~= nil and fx:IsValid() then
        fx.Transform:SetPosition(point.x, 0, point.z)
    else
        if fx ~= nil then
            table.remove(list, 1)
        end
        fx = effect(round, list, name, point)
    end
    if fx == nil then
        return false
    end
    face(fx, dx, dz)
    fx.Transform:SetScale(scale, scale, scale)
    fx.AnimState:SetMultColour(0.69, 0.51, 0.88, 0.88)
    return true
end

local function rook_preview(round)
    local p = round.plan
    return cue(round, round.rfx, "rook_load", geo.Offset(p.a, p.dx, p.dz, 1.1), p.dx, p.dz, 1.15)
end

local function show_brake_mark(round)
    local p = round.plan
    return cue(round, round.rfx, "rook_grit", geo.Offset(round.stop, p.dx, p.dz, -0.65), p.dx, p.dz, 0.93, true)
end

local function knight_preview(round)
    local plan, list = round.knife, round.kfx
    clear(list)
    return cue(round, list, "knight_focus", plan.foot, plan.dx, plan.dz, 0.7)
end

local function impact(inst, round, beat, victim, p)
    local hits = round.hits and round.hits[beat] or (beat == "R1" and round.rhit or round.khit)
    local combat = inst.components.combat
    if hits[victim.GUID] or not player(victim, inst) or not victim.components.combat:CanBeAttacked(inst) then
        return
    end
    hits[victim.GUID] = true
    -- Geometry already accepted this contact. The origin override is local to
    -- this DoAttack call, retaining native armor, reflect, aggro and events.
    local mult = round.phase == "rook-solo" and 1.26 or nil
    local point = Vector3(p.x, 0, p.z)
    local contact
    if sample_hit(round, beat) then
        contact = { target = victim }
        local previous = inst._asc_chess_sample_contact
        inst._asc_chess_sample_contact = contact
        local ok, err = pcall(combat.DoAttack, combat, victim, nil, nil, nil, mult, 4, point)
        inst._asc_chess_sample_contact = previous
        if not ok then
            error(err, 0)
        end
    else
        combat:DoAttack(victim, nil, nil, nil, mult, 4, point)
    end
    if attached(round) and origin.Alive(inst) then
        if contact then
            if contact.damage then
                sample.Emit(sample_host, round, "hit", p)
                trace(inst, "sample-contact", round, { beat = beat, target = victim.GUID, damage = contact.damage })
            end
        elseif #round.overlays < 8 then
            effect(round, round.overlays, beat == "B2" and "fold_hit" or beat == "K1" and "bite_hit" or "impact", p)
        end
        if not hits.sound then
            hits.sound = true
            sound(inst, "attack")
        end
        trace(inst, "hit", round, { beat = beat, target = victim.GUID, x = p.x, z = p.z })
    end
end

local function danger_end(inst, round, beat)
    if round.danger ~= beat then
        return
    end
    round.danger = nil
    round.last_danger = GetTime()
    trace(inst, "danger-end", round, { beat = beat })
end

local function quiet(round, inst)
    if
        round.phase ~= "pair"
        or not current(round)
        or round.quiet_until ~= nil
        or round.danger ~= nil
        or round.awaiting_knight
        or round.knight_pending
    then
        return
    end
    round.quiet_until = GetTime() + PAIR_REST
    trace(inst, "quiet", round, { until_time = round.quiet_until, seconds = PAIR_REST })
end

local function close_round(round)
    if not round.rook_owned and not round.knight_owned then
        clear(round.rfx)
        clear(round.kfx)
        clear(round.overlays)
        if attached(round) then
            round.group.round = nil
            origin.MaybePair(round.group)
        end
    end
end

local function release(inst, round, beat, reason)
    if not attached(round) then
        return
    end
    if beat == "R1" then
        if not round.rook_owned then
            return
        end
        round.rook_owned = false
        clear(round.rfx)
    else
        if not round.knight_owned then
            return
        end
        round.knight_owned = false
        clear(round.kfx)
        clear(round.rfx)
        inst.Transform:SetFourFaced()
    end
    stop(inst)
    inst.SoundEmitter:KillSound("asc_chess_beat")
    danger_end(inst, round, beat)
    quiet(round, inst)
    close_round(round)
    trace(inst, "released", round, { beat = beat, reason = reason })
end

local function active_round(inst)
    return inst.sg.statemem.asc_chess_round
end

local function waiting(inst, round)
    return active_round(inst) == round and inst.sg.currentstate.name == WAIT
end

local function leave_wait(round)
    local knight = round.group.members.knight
    if knight ~= nil and knight.sg ~= nil and waiting(knight, round) then
        knight.sg:GoToState("idle")
    end
end

local function neutral(inst)
    local sg = inst.sg
    return not sg:HasStateTag("busy")
        and not sg:HasStateTag("attack")
        and not sg:HasStateTag("taunt")
        and (sg:HasStateTag("idle") or sg:HasStateTag("moving"))
end

local function bishop_pressure(round, horizon)
    local bishop = round.group.members.bishop
    if bishop == nil or not bishop.sg:HasStateTag("attack") then
        return false
    end
    if bishop.sg.currentstate.name ~= "attack" then
        return true
    end
    -- Native feathers can threaten the inside corridor from the first swarm
    -- tick. A later native windup may overlap the pose, but not the danger.
    local remaining = math.max(0, BISHOP_PREP - bishop.sg.timeinstate)
    return remaining + TUNING.SHADOW_BISHOP.ATTACK_START_TICK <= horizon + 0.07
end

function M.SelectKnight(round, knight)
    if not current(round) or not origin.Member(round.group, "knight", knight) then
        return nil, "foreign-round"
    end
    if round.knife ~= nil then
        return nil, "already-consumed"
    end
    if round.phase == "pair" and (round.handoff_until == nil or GetTime() > round.handoff_until) then
        return nil, "track-expired"
    end
    if round.distance == nil or round.distance < geo.MIN_TRACK or not round.braked then
        return nil, "track-short"
    end
    if not full_team(round.group) or not target_valid(round.rook, round) then
        return nil, "lost-eligibility"
    end
    if bishop_pressure(round, 25 * FRAMES + SWEEP_TIME) then
        return nil, "bishop-pressure"
    end
    local plan, reason = geo.FootPlan(round.plan, knight)
    if plan == nil then
        return nil, reason
    end
    local target = knight.components.combat.target
    if
        (target ~= nil and target ~= round.target)
        or not player(round.target, knight)
        or knight.components.combat:InCooldown()
        or (not waiting(knight, round) and not neutral(knight))
    then
        return nil, "native-priority"
    end
    if not geo.KnightClear(round.plan, plan, geo.Point(knight), knight) then
        return nil, "route-blocked"
    end
    plan.target = target
    round.knife = plan
    return plan
end

local function precommit(inst, round)
    return current(round)
        and native_eligible(inst, round.level)
        and full_team(round.group)
        and target_valid(round.rook, round)
        and #participants(round, inst) > 0
end

local function begin_knight(round, allow_wait)
    local knight = round.group.members.knight
    local plan, reason = M.SelectKnight(round, knight)
    local held_trail = round.awaiting_knight
    round.awaiting_knight = nil
    if plan == nil then
        if
            allow_wait
            and current(round)
            and reason == "native-priority"
            and knight.sg.currentstate.name == "taunt"
            and show_brake_mark(round)
        then
            round.awaiting_knight = true
            trace(round.rook, "k2-await-taunt", round)
            return
        end
        trace(round.rook, "k2-skip", round, { reason = reason })
        leave_wait(round)
        clear(round.rfx)
        quiet(round, round.rook)
        return
    end
    if not held_trail and not show_brake_mark(round) then
        trace(round.rook, "k2-skip", round, { reason = "no-track-fx" })
        leave_wait(round)
        clear(round.rfx)
        quiet(round, round.rook)
        return
    end
    round.knight_pending = true
    knight.sg:GoToState(KNIGHT, round)
end

local function brake(inst, round, reason)
    stop(inst)
    clear(round.rfx)
    round.braked = reason ~= "unstable-brake"
    local p = geo.Point(inst)
    round.distance = math.max(0, geo.Project(round.plan, p))
    round.stop = p
    if round.phase == "pair" then
        round.handoff_until = GetTime() + PAIR_HANDOFF
    end
    round.trajectory[#round.trajectory + 1] = p
    trace(inst, "r1-stop", round, {
        x = p.x,
        z = p.z,
        distance = round.distance,
        reason = reason,
        origin = round.plan.a,
        trajectory = round.trajectory,
    })
    if round.launched then
        effect(round, round.overlays, "dust", geo.Offset(p, round.plan.dx, round.plan.dz, -0.65))
        if round.phase == "rook-solo" then
            solo.BrakeWake(round, p, round.plan)
            solo.Shake(inst, 0.88, true)
        end
    end
    danger_end(inst, round, "R1")
    if round.edge == "rook-solo" then
        solo.BrakedR1(inst, round, reason)
        return
    end
    if current(round) and (reason == "endpoint" or reason == "obstacle" or reason == "planned-edge") then
        begin_knight(round, true)
    else
        leave_wait(round)
        trace(inst, "k2-skip", round, { reason = reason })
        quiet(round, inst)
    end
    inst.sg:GoToState(ROOK_REST, round)
end

local function begin_brake(inst, round, reason, p)
    if round.phase ~= "pair" and round.phase ~= "rook-solo" then
        brake(inst, round, reason)
        return
    end
    stop(inst)
    clear(round.front)
    clear(round.rfx)
    danger_end(inst, round, "R1")
    inst.AnimState:PlayAnimation("asc_chess_rook_brake")
    round.braking = { reason = reason, last = p, until_time = GetTime() + 0.2 }
end

local function rook_tick(inst, dt)
    local round = active_round(inst)
    if not attached(round) or not origin.Alive(inst) then
        return
    end
    local braking = round.braking
    if braking ~= nil then
        local p = geo.Point(inst)
        local along, lateral = geo.Project(round.plan, p)
        local steady = geo.DistSq(braking.last, p) <= 0.025 ^ 2
        braking.steady_frames = steady and (braking.steady_frames or 0) + 1 or 0
        if braking.steady_frames >= 2 or GetTime() >= braking.until_time then
            local legal = braking.steady_frames >= 2
                and math.abs(p.y) <= 0.22
                and math.abs(lateral) <= 0.26
                and along <= round.plan.length
            brake(inst, round, legal and braking.reason or "unstable-brake")
        else
            stop(inst)
            braking.last = p
        end
        return
    end
    if not round.launched then
        if not precommit(inst, round) then
            brake(inst, round, "lost-before-release")
        end
        return
    end
    local people = participants(round, inst)
    if
        not attached(round)
        or #people == 0
        or not origin.Alive(inst)
        or inst:IsAsleep()
        or inst.level ~= round.level
    then
        brake(inst, round, "rook-interrupted")
        return
    end
    local p, plan = geo.Point(inst), round.plan
    local along, lateral = geo.Project(plan, p)
    local previous = round.distance
    if math.abs(lateral) > 0.26 or along < previous - 0.04 or math.abs(p.y) > 0.22 then
        brake(inst, round, "off-axis")
        return
    end
    if along > previous + 0.015 then
        round.stationary = 0
        for _, victim in ipairs(people) do
            local pos = geo.Point(victim)
            if geo.RookContact(plan, previous, math.min(along, plan.length), pos) then
                impact(inst, round, "R1", victim, pos)
            end
            if not origin.Alive(inst) or active_round(inst) ~= round then
                return
            end
        end
    else
        round.stationary = round.stationary + dt
    end
    round.distance = math.max(previous, along)
    -- The engine carries a small residual step into Stop on the last motor tick.
    local settled_handoff = round.phase == "rook-solo" or round.phase == "pair"
    local stop_at = plan.length - (settled_handoff and 0.23 or 0.065)
    if along >= stop_at - 0.025 then
        begin_brake(inst, round, plan.length < 8 and "planned-edge" or "endpoint", p)
        return
    end
    if round.stationary >= 0.17 then
        begin_brake(inst, round, "obstacle", p)
        return
    end
    round.elapsed_scan = round.elapsed_scan + dt
    if round.elapsed_scan >= 0.1 then
        round.elapsed_scan = 0
        round.trajectory[#round.trajectory + 1] = p
        local ahead = geo.Offset(p, plan.dx, plan.dz, math.min(1.1, plan.length - along))
        local blockers = geo.Blockers(ahead, 4, inst)
        if not geo.Clear(p, ahead, plan.radius, blockers) then
            begin_brake(inst, round, "obstacle", p)
            return
        end
        if round.phase == "rook-solo" then
            solo.ChargeWake(inst, round, p)
        else
            cue(round, round.front, "rook_spray", geo.Offset(p, plan.dx, plan.dz, 1.05), plan.dx, plan.dz, 0.92, true)
        end
    end
    face(inst, plan.dx, plan.dz)
    local motor_step = settled_handoff and 2.4 * FRAMES or FRAMES
    inst.Physics:SetMotorVelOverride(math.min(ROOK_SPEED, (stop_at - along) / motor_step), 0, 0)
end

local function knight_cancel(inst, round, reason)
    clear(round.kfx)
    clear(round.rfx)
    stop(inst)
    trace(inst, "k2-skip", round, { reason = reason })
    round.knight_pending = nil
    danger_end(inst, round, "K2")
    quiet(round, inst)
    inst.sg:GoToState(KNIGHT_REST, round)
end

local function knight_rejection(inst, round)
    if
        not precommit(inst, round)
        or not origin.Member(round.group, "knight", inst)
        or inst.components.combat.target ~= round.knife.target
    then
        return "lost-eligibility"
    end
    local horizon = math.max(0, 25 * FRAMES - inst.sg.timeinstate) + SWEEP_TIME
    if bishop_pressure(round, horizon) then
        return "bishop-pressure"
    end
end

local function knight_tick(inst)
    local round = active_round(inst)
    if not attached(round) or not origin.Alive(inst) then
        return
    end
    local plan = round.knife
    if not round.sweep then
        local rejection = knight_rejection(inst, round)
        if rejection then
            knight_cancel(inst, round, rejection)
        elseif not plan.locked then
            local dx, dz, distance = geo.Axis(geo.Point(inst), plan.foot)
            if distance <= 0.035 then
                stop(inst)
            else
                face(inst, dx, dz)
                inst.Physics:SetMotorVelOverride(math.min(KNIGHT_SPEED, distance / FRAMES), 0, 0)
            end
        end
        return
    end
    local people = participants(round, inst)
    if not attached(round) or #people == 0 then
        knight_cancel(inst, round, "participants-left")
        return
    end
    local elapsed = math.max(0, inst.sg.timeinstate - 25 * FRAMES)
    local angle = -QUARTER + 2 * QUARTER * math.min(1, elapsed / SWEEP_TIME)
    local dx, dz = geo.Ray(plan, angle)
    face(inst, dx, dz)
    for _, victim in ipairs(people) do
        local p = geo.Point(victim)
        if geo.KnightContact(round.plan, plan, plan.last_angle, angle, p) then
            impact(inst, round, "K2", victim, p)
        end
        if not origin.Alive(inst) or active_round(inst) ~= round then
            return
        end
    end
    plan.last_angle = angle
    cue(round, round.kfront, "knight_shear", geo.Offset(plan.foot, dx, dz, 2), dx, dz, 0.68, true)
    if elapsed >= SWEEP_TIME - 0.0001 then
        clear(round.kfx)
        clear(round.kfront)
        clear(round.rfx)
        round.knight_pending = nil
        danger_end(inst, round, "K2")
        quiet(round, inst)
        inst.sg:GoToState(KNIGHT_REST, round)
    end
end

local function recover(name, beat, clip)
    return State({
        name = name,
        tags = { "busy" },
        onenter = function(inst, round)
            inst.sg.statemem.asc_chess_round = round
            stop(inst)
            if beat ~= "R1" or round.braking == nil then
                inst.AnimState:PlayAnimation(clip)
            end
            inst.AnimState:PushAnimation("idle_loop", true)
            if inst:WantsToLevelUp() then
                inst.sg:SetTimeout(FRAMES)
            elseif round.phase ~= "pair" then
                inst.sg:SetTimeout(REST)
            end
            trace(inst, "recovery", round, {
                beat = beat,
                can_attack = inst.components.combat:CanBeAttacked(),
                invincible = inst.components.health:IsInvincible(),
            })
        end,
        onupdate = function(inst)
            if inst:WantsToLevelUp() then
                inst.sg:GoToState("levelup")
                return
            end
            local round = active_round(inst)
            if beat == "R1" and round.awaiting_knight then
                local knight = round.group.members.knight
                local expired = round.phase == "pair" and GetTime() >= round.handoff_until
                    or round.phase == "trio" and inst.sg.timeinstate >= ROAR_GRACE
                if
                    expired
                    or not full_team(round.group)
                    or not target_valid(inst, round)
                    or knight.sg.currentstate.name ~= "taunt"
                then
                    begin_knight(round, false)
                end
            end
            if
                round.phase == "pair"
                and (not current(round) or round.quiet_until ~= nil and GetTime() >= round.quiet_until)
            then
                inst.sg:GoToState("idle")
            end
        end,
        ontimeout = function(inst)
            inst.sg:GoToState("idle")
        end,
        onexit = function(inst, nextstate)
            release(inst, active_round(inst), beat, nextstate)
        end,
    })
end

M.states.rook = {
    State({
        name = ROOK,
        tags = { "busy", "attack" },
        onenter = function(inst, round)
            inst.sg.statemem.asc_chess_round = round
            stop(inst)
            face(inst, round.plan.dx, round.plan.dz)
            inst.components.combat:StartAttack()
            inst.AnimState:PlayAnimation("asc_chess_rook_press")
            sound(inst, "attack_grunt")
            inst.sg:SetTimeout(2.15)
            local p = round.plan
            trace(inst, "r1-start", round, { x = p.a.x, z = p.a.z, dx = p.dx, dz = p.dz, length = p.length })
            if not rook_preview(round) then
                round.invalid_preview = true
            end
        end,
        timeline = {
            TimeEvent(12 * FRAMES, function(inst)
                local round = active_round(inst)
                if not attached(round) or not origin.Alive(inst) then
                    return
                end
                if round.invalid_preview then
                    brake(inst, round, "no-preview")
                    return
                end
                if round.phase == "rook-solo" then
                    solo.ChargeWindup(round)
                end
            end),
            TimeEvent(24 * FRAMES, function(inst)
                local round = active_round(inst)
                if not attached(round) or not origin.Alive(inst) then
                    return
                end
                if not precommit(inst, round) or round.invalid_preview then
                    brake(inst, round, "lost-before-release")
                    return
                end
                round.launched = true
                round.danger = "R1"
                inst.AnimState:PlayAnimation("asc_chess_rook_drive", true)
                sound(inst, "teleport")
                clear(round.rfx)
                if round.phase == "rook-solo" then
                    solo.Shake(inst, 0.82, true)
                end
                inst.Physics:SetMotorVelOverride(ROOK_SPEED, 0, 0)
                trace(inst, "r1-go", round, { length = round.plan.length })
            end),
        },
        onupdate = rook_tick,
        ontimeout = function(inst)
            local round = active_round(inst)
            if attached(round) and origin.Alive(inst) then
                brake(inst, round, "watchdog")
            end
        end,
        onexit = function(inst, nextstate)
            local round = active_round(inst)
            clear(round.front)
            if round.edge == "rook-solo" then
                if nextstate ~= solo.R2 and nextstate ~= solo.REST then
                    solo.Remove(inst, round, nextstate)
                end
                return
            end
            if nextstate ~= ROOK_REST then
                leave_wait(round)
                release(inst, round, "R1", nextstate)
            end
        end,
    }),
    recover(ROOK_REST, "R1", "asc_chess_rook_brake"),
}

M.states.knight = {
    State({
        name = WAIT,
        tags = { "busy" },
        onenter = function(inst, round)
            inst.sg.statemem.asc_chess_round = round
            stop(inst)
            inst.AnimState:PlayAnimation("idle_loop", true)
            inst.sg:SetTimeout(2.2)
        end,
        onupdate = function(inst)
            if not precommit(inst, active_round(inst)) then
                inst.sg:GoToState("idle")
            end
        end,
        ontimeout = function(inst)
            inst.sg:GoToState("idle")
        end,
    }),
    State({
        name = KNIGHT,
        tags = { "busy", "attack" },
        onenter = function(inst, round)
            inst.sg.statemem.asc_chess_round = round
            round.knight_owned = true
            stop(inst)
            inst.Transform:SetEightFaced()
            inst.AnimState:PlayAnimation("asc_chess_knight_plant")
            sound(inst, "idle")
            inst.sg:SetTimeout(1.35)
            if not knight_preview(round) then
                round.invalid_preview = true
            end
            local plan = round.knife
            trace(inst, "k2-start", round, { x = plan.foot.x, z = plan.foot.z, side = plan.side })
        end,
        timeline = {
            TimeEvent(12 * FRAMES, function(inst)
                local round = active_round(inst)
                if not attached(round) or not origin.Alive(inst) then
                    return
                end
                local plan, p = round.knife, geo.Point(inst)
                stop(inst)
                if geo.DistSq(p, plan.foot) > 0.23 ^ 2 or round.invalid_preview then
                    knight_cancel(inst, round, "foot-not-planted")
                    return
                end
                plan.foot, plan.locked = p, true
                if not knight_preview(round) then
                    knight_cancel(inst, round, "no-preview")
                    return
                end
                face(inst, geo.Ray(plan, -QUARTER))
                sound(inst, "attack_grunt")
            end),
            TimeEvent(25 * FRAMES, function(inst)
                local round = active_round(inst)
                if not attached(round) or not origin.Alive(inst) then
                    return
                end
                local plan, p = round.knife, geo.Point(inst)
                local rejection = knight_rejection(inst, round)
                if
                    rejection
                    or not plan.locked
                    or geo.DistSq(p, plan.foot) > 0.1 ^ 2
                    or not geo.KnightClear(round.plan, plan, p, inst)
                then
                    knight_cancel(inst, round, rejection or "route-lost-before-release")
                    return
                end
                round.sweep, plan.last_angle = true, -QUARTER
                round.danger = "K2"
                inst.components.combat:StartAttack()
                inst.AnimState:PlayAnimation("asc_chess_knight_sweep")
                sound(inst, "attack")
                trace(inst, "k2-go", round, {
                    x = plan.foot.x,
                    z = plan.foot.z,
                    side = plan.side,
                    dx = plan.dx,
                    dz = plan.dz,
                    radius = geo.REACH,
                })
            end),
        },
        onupdate = knight_tick,
        ontimeout = function(inst)
            local round = active_round(inst)
            if attached(round) and origin.Alive(inst) then
                knight_cancel(inst, round, "watchdog")
            end
        end,
        onexit = function(inst, nextstate)
            local round = active_round(inst)
            clear(round.kfront)
            if nextstate ~= KNIGHT_REST then
                round.knight_pending = nil
                release(inst, round, "K2", nextstate)
            end
        end,
    }),
    recover(KNIGHT_REST, "K2", "asc_chess_knight_release"),
}

local function launch(rook, target, go)
    local sg, group = rook.sg, rook._asc_chess_group
    if
        not full_team(group)
        or group.round ~= nil
        or not player(target, rook)
        or rook.components.combat.target ~= target
        or #AllPlayers > 6
        or rook.components.combat:InCooldown()
    then
        return false
    end
    -- Native hit can replay its buffered doattack directly via GoToState.
    if not neutral(rook) and sg.currentstate.name ~= "hit" then
        return false
    end
    local alone = group.phase == "rook-solo"
    if alone then
        local selected, allow_open = solo.SelectStart(rook, target, go)
        if selected then
            return true
        end
        if not allow_open then
            return false
        end
    end
    local knight = group.members.knight
    if group.phase == "pair" and knight.sg:HasStateTag("attack") then
        return false
    end
    local plan = geo.RookPlan(rook, target, alone and 1.5 or nil)
    if plan == nil then
        return false
    end
    group.sequence = group.sequence + 1
    local round = {
        group = group,
        id = group.sequence,
        generation = group.generation,
        rook = rook,
        phase = group.phase,
        level = rook.level,
        target = target,
        plan = plan,
        rook_owned = true,
        distance = 0,
        stationary = 0,
        elapsed_scan = 0.1,
        trajectory = { plan.a },
        rhit = {},
        khit = {},
        rfx = {},
        kfx = {},
        front = {},
        kfront = {},
        overlays = {},
    }
    group.round = round
    if alone then
        solo.StartRound(rook, round, "R1-R2")
    elseif neutral(knight) and not knight.components.combat:InCooldown() and geo.FootPlan(plan, knight) ~= nil then
        knight.sg:GoToState(WAIT, round)
    end
    go(sg, ROOK, round)
    return true
end

function M.Attach(inst, role)
    local sg, go = inst.sg, inst.sg.GoToState
    inst:ListenForEvent("onhitother", function(self, data)
        local contact = self._asc_chess_sample_contact
        if
            contact
            and data
            and data.target == contact.target
            and not data.redirected
            and (data.damageresolved or 0) > 0
        then
            contact.damage = data.damageresolved
        end
    end)
    sg.GoToState = function(self, name, target)
        if M.Reign and M.Reign.Owns(inst) then
            if M.ReignAllows(inst, name, M.Reign) then
                return go(self, name, target)
            end
            return
        end
        local group = inst._asc_chess_group
        local duo = origin.Duo(group)
        local peer = origin.Peer(duo, role)
        if name == "attack" then
            if inst:WantsToLevelUp() and group ~= nil and origin.Alive(inst) and (role ~= "bishop" or peer ~= nil) then
                return go(self, "levelup")
            end
        end
        local replaying_hit = name == "attack" and self.currentstate.name == "hit"
        local bishop_stopping = role == "bishop" and self.currentstate.name == "walk_stop"
        local bishop_starting_walk = role == "bishop" and name == "walk_start"
        local entry_request = name == "attack" or name == "taunt" or bishop_starting_walk
        if
            entry_request
            and (neutral(inst) or replaying_hit or bishop_stopping)
            and origin.SoloPending(group, role)
        then
            if replaying_hit then
                return go(self, "idle")
            end
            if bishop_starting_walk then
                stop(inst)
            end
            return
        end
        if
            entry_request
            and group ~= nil
            and group.phase == "transition"
            and (neutral(inst) or replaying_hit or bishop_stopping)
        then
            if peer ~= nil then
                local since_death = GetTime() - group.deaths[group.lost_role].time
                if
                    since_death < (duo.broadcast + 4) * FRAMES
                    or (
                        since_death < TRANSFORM_WAIT
                        and group.transformed[role]
                        and group.credits[peer] ~= nil
                        and not group.transformed[peer]
                    )
                then
                    if replaying_hit then
                        return go(self, "idle")
                    end
                    if bishop_starting_walk then
                        stop(inst)
                    end
                    return
                end
            end
        end
        if name == "attack" and group and group.phase == "shore" then
            if role == "bishop" and shore.Launch(inst, target, go) then
                return
            end
            if role == "rook" and shore.Yield(inst, target) then
                if replaying_hit then
                    return go(self, "idle")
                end
                return
            end
        end
        if name == "attack" and group and group.phase == "return" then
            if role == "knight" and back.Launch(inst, target, go) then
                return
            end
            if role == "bishop" and back.Yield(inst, target) then
                if replaying_hit then
                    return go(self, "idle")
                end
                return
            end
        end
        if name == "attack" and role == "rook" and launch(inst, target, go) then
            return
        end
        if name == "attack" and role == "knight" and knight_solo.Launch(inst, target, go) then
            return
        end
        if name == "attack" and role == "bishop" and bishop_solo.Launch(inst, target, go) then
            return
        end
        return go(self, name, target)
    end
    local sleep = inst.OnEntitySleep
    inst.OnEntitySleep = function(self)
        local round = active_round(self)
        if round ~= nil then
            self.sg:GoToState("idle")
        end
        if sleep ~= nil then
            sleep(self)
        end
    end
    inst:ListenForEvent("onremove", function(self)
        local round = active_round(self)
        if round ~= nil then
            if round.edge == "shore" then
                shore.Remove(self, round, role)
            elseif round.edge == "return" then
                back.Remove(self, round, role)
            elseif round.edge == "rook-solo" then
                solo.Remove(self, round, "removed")
            elseif round.phase == "knight-solo" then
                knight_solo.Remove(self, round, "removed")
            elseif round.phase == "bishop-solo" then
                bishop_solo.Remove(self, round, "removed")
            elseif role == "rook" then
                leave_wait(round)
                clear(round.front)
                release(self, round, "R1", "removed")
            elseif round.knight_owned then
                clear(round.kfront)
                round.knight_pending = nil
                release(self, round, "K2", "removed")
            end
        end
    end)
end

function origin.OnTransition(group)
    local round = group.round
    if round == nil then
        return
    end
    if round.edge == "shore" then
        shore.Transition(round)
        return
    end
    if round.edge == "return" then
        back.Transition(round)
        return
    end
    if round.edge == "rook-solo" then
        solo.Remove(round.rook, round, "phase-transition")
        return
    end
    if round.phase == "knight-solo" then
        knight_solo.Remove(round.knight, round, "phase-transition")
        return
    end
    if round.phase == "bishop-solo" then
        bishop_solo.Remove(round.bishop, round, "phase-transition")
        return
    end
    round.awaiting_knight = nil
    if round.danger ~= "R1" then
        clear(round.rfx)
    end
    leave_wait(round)
    local rook, knight = group.members.rook, group.members.knight
    if round.knight_owned and not origin.Alive(knight) then
        clear(round.kfront)
        round.knight_pending = nil
        release(knight, round, "K2", "owner-death")
    elseif origin.Alive(knight) and active_round(knight) == round and knight.sg.currentstate.name == KNIGHT then
        if not round.sweep then
            knight_cancel(knight, round, "phase-transition")
        end
    end
    if round.rook_owned and not origin.Alive(rook) then
        clear(round.front)
        release(rook, round, "R1", "owner-death")
    elseif origin.Alive(rook) and active_round(rook) == round and rook.sg.currentstate.name == ROOK then
        if not round.launched then
            brake(rook, round, "phase-transition")
        end
    end
end

local host = {
    attached = attached,
    current = current,
    eligible = native_eligible,
    neutral = neutral,
    participants = participants,
    player = player,
    face = face,
    stop = stop,
    sound = sound,
    effect = effect,
    clear = clear,
    impact = impact,
    active = active_round,
}
shore.Install(M.states, host)
back.Install(M.states, host)
solo.Install(M.states, host)
knight_solo.Install(M.states, host)
bishop_solo.Install(M.states, host)

return M
