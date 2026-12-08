local ground = require("ascension.bosses.stalker_atrium.ground")
local selection = require("ascension.bosses.stalker_atrium.selection")
local normal = require("ascension.bosses.stalker_atrium.normal")
local extra = require("ascension.bosses.stalker_atrium.extra")
local echoes = require("ascension.bosses.stalker_atrium.echo_lifecycle")
local M = {}
local protection = require("ascension.engine.health_protection")
local DIALOGUE_LINE_SECONDS = 3
local kinds = { "forest", "cave" }
local PLANT, PLUCK, RECOVER = "asc_stalker_plant", "asc_stalker_pluck", "asc_stalker_recover"
local openings = { idle = true, walk = true, walk_start = true, walk_stop = true }
local actions = {
    attack = true,
    snare = true,
    spikes = true,
    taunt = true,
    summon_channelers_pre = true,
    summon_minions_pre = true,
    eat_pre = true,
    mindcontrol_pre = true,
}
local function live(ent)
    return ent ~= nil and ent:IsValid() and ent.components.health ~= nil and not ent.components.health:IsDead()
end

local function trace(inst, cast, stage, data)
    if not M.trace then
        return
    end
    data = data or {}
    data.cast, data.stage, data.chain, data.at = cast.id, stage, cast.chain, GetTime()
    data.rate = cast.rate
    inst:PushEvent("asc_stalker_atrium_trace", data)
end

local function ritual(inst)
    return inst._asc_stalker_echo_owner or inst
end

local function available(inst, target)
    local owner = ritual(inst)
    return live(inst)
        and live(target)
        and target:HasTag("player")
        and not target:HasTag("playerghost")
        and inst.components.combat.target == target
        and inst.components.combat:CanTarget(target)
        and live(owner)
        and owner:IsNearAtrium(inst)
        and owner:IsNearAtrium(target)
end

local function add(inst, cast, prefab, p)
    local ent = SpawnPrefab(prefab)
    if ent then
        ent._asc_stalker_owner = inst
        ent.Transform:SetPosition(p.x, p.y or 0, p.z)
        cast.entities[#cast.entities + 1] = ent
    end
    return ent
end

-- World-space layers share the cast's lifetime; moving layers are parented
-- to the physical leading edge. Each recipe runs only at a named action beat.
local recipes = {
    wrist = { "shadow_fire_fx", "asc_weave_shroud", 1.5, 1.35, 0.59, 0.66 },
    wake = { "shadow_bishop_fx", "feather_loop", 1.23, 1.18, 0.85, 0.72 },
    loom = { "shadow_fire_fx", "asc_weave_loom", 1.35, 1.18, 0.57 },
    hem = { "shadow_fire_fx", "asc_weave_hem", 0.66, 0.65, 0.73, 0.52 },
    tear = { "shadow_fire_fx", "asc_weave_sunder", 1.35, 1.25, 0.91, 0.73 },
    chips = { "shadow_thrall_projectile_fx", "projectile_impact", 1.25, 0.86, 0.46, 0.59 },
    ground = { "fossil_spike", "base_pst3", 1.45, 0.77, 0.78, 1.55, 0.15, true },
    flight = { "shadow_thrall_projectile_fx", "projectile_loop", 1.5, 1.45, 0.94 },
    curtain = { "shadow_fire_fx", "asc_weave_curtain", 1.65, 1.28, 0.54 },
    shardfan = { "fossil_piece", "asc_weave_shardfan", 1.45, 1.25, 1, 0.79, 0.67 },
    coil = { "shadow_pillar_fx", "pre", 2.1, 1.12, 0.48, 0.78, 0.34 },
    grasp = { "shadowhand_fx", "idle", 1.45, 1.26, 0.52, nil, 0.52 },
    unravel = { "statue_ruins_fx", "transform_nightmare", 1.38, 0.94, 0.87, 0.88, 0.35 },
    dust = { "cavein_dust_fx", "dust_low", 1.26, 0.61, 0.56, 1.35, 0.27, true },
    crack = { "nightmare_crack_ruins_fx", "open_2", 0.55, 0.21, 0.77, 0.62, 0.48, true },
    crescent = { "lavaarena_shadow_lunge_fx", "asc_weave_moonblade", 1.27, 1.08, 0.9 },
    column = { "shadow_pillar_fx", "asc_weave_column", 1.34, 1.25, 0.91, 0.56, 0.45, false, "shadow_fire_fx" },
}
local function layer(inst, cast, key, p, parent)
    local recipe = recipes[key]
    local fx = add(inst, cast, "asc_stalker_veil", p)
    if not fx then
        return
    end
    if parent then
        fx.entity:SetParent(parent.entity)
        fx.Transform:SetPosition(p.x, p.y or 0, p.z)
    end
    fx.AnimState:SetBank(recipe[1])
    fx.AnimState:SetBuild(recipe[1])
    if recipe[9] then
        fx.AnimState:AddOverrideBuild(recipe[9])
    end
    fx.AnimState:PlayAnimation(recipe[2], recipe[6] == nil)
    fx.AnimState:SetScale(recipe[3], recipe[4])
    fx.AnimState:SetMultColour(0.93, 0.75, 1, recipe[5])
    if recipe[7] then
        fx.AnimState:SetLightOverride(recipe[7])
    end
    if recipe[8] then
        fx.AnimState:SetLayer(LAYER_BACKGROUND)
        fx.AnimState:SetSortOrder(3)
    end
    if recipe[6] then
        fx:DoTaskInTime(recipe[6], fx.Remove)
    end
    return fx
end

local function impact(inst, cast, p)
    layer(inst, cast, "ground", p)
    layer(inst, cast, "crack", p)
    layer(inst, cast, "dust", p)
    layer(inst, cast, "shardfan", p)
    layer(inst, cast, "coil", p)
end

local function end_dialogue(cast, interrupted)
    local dialogue = cast.dialogue
    if not dialogue then
        return
    end
    cast.dialogue = nil
    local owner = dialogue.actors[1].actor
    if owner._asc_stalker_dialogue == cast then
        owner._asc_stalker_dialogue = nil
    end
    for _, entry in ipairs(dialogue.actors) do
        local actor = entry.actor
        entry.release_protection()
        if actor:IsValid() then
            if interrupted and actor.components.talker then
                actor.components.talker:ShutUp()
            end
        end
    end
end

local function clear(cast)
    end_dialogue(cast, true)
    for _, e in ipairs(cast.entities) do
        if e:IsValid() then
            e.OnWeaveBreak = nil
            e:Remove()
        end
    end
    cast.entities = {}
end

local function release(inst, reason)
    local cast = inst._asc_weave
    if not cast then
        return
    end
    inst._asc_weave = nil
    clear(cast)
    inst.AnimState:SetDeltaTimeMultiplier(1)
    if ritual(inst) == inst then
        inst._asc_weave_handoff = cast
    end
    trace(inst, cast, "release", { reason = reason })
end

local function recover(inst, cast, reason)
    if inst._asc_weave ~= cast or cast.reason then
        return
    end
    cast.reason = reason
    clear(cast)
    inst.sg:GoToState(RECOVER, cast)
end

local function active(inst, state)
    local cast = inst._asc_weave
    if not cast or cast.reason or inst.sg.currentstate.name ~= state then
        return
    end
    local owner = ritual(inst)
    if cast.dialogue then
        return cast
    end
    if
        not available(inst, cast.target)
        or (cast.chain ~= "C2" and (owner.hasshield or owner.components.timer:TimerExists("channelers_cd")))
    then
        recover(inst, cast, "target_or_ritual")
        return
    end
    if cast.chain == "C2" then
        local guide = cast.plan.guide
        if
            not live(guide)
            or guide.prefab ~= "shadowchanneler"
            or not owner.hasshield
            or not owner.components.commander:IsSoldier(guide)
        then
            recover(inst, cast, "guide_lost")
            return
        end
    end
    return cast
end

local function animation(inst, clip, duration, cast)
    inst.components.locomotor:StopMoving()
    inst.Physics:Stop()
    local rate = cast and echoes.Scale(inst) or 1
    if cast then
        cast.rate = rate
    end
    inst.AnimState:SetDeltaTimeMultiplier(rate)
    inst.AnimState:PlayAnimation("asc_weave_" .. clip)
    inst.sg:SetTimeout(duration * FRAMES / rate)
end

local function launch(inst, index)
    local cast = active(inst, PLANT)
    if not cast then
        return
    end
    local endpt = index == 1 and cast.plan.near or cast.plan.far
    local ox, _, oz = inst.Transform:GetWorldPosition()
    local dx, dz = endpt.x - ox, endpt.z - oz
    local length = math.sqrt(dx * dx + dz * dz)
    local start = { x = ox + dx / length, y = 2.1, z = oz + dz / length }
    local ent = add(inst, cast, "asc_stalker_flying_needle", start)
    if not ent then
        recover(inst, cast, "needle_missing")
        return
    end
    cast.flight = { ent = ent, start = start, finish = endpt, index = index, at = GetTime() }
    layer(inst, cast, "wrist", start)
    layer(inst, cast, "coil", start)
    layer(inst, cast, "flight", { x = 0, z = 0 }, ent)
    layer(inst, cast, "grasp", { x = 0, y = 0.4, z = 0 }, ent)
    inst.SoundEmitter:PlaySound("dontstarve/creatures/together/stalker/arm")
end

local function plant_update(inst)
    local cast = active(inst, PLANT)
    if not cast then
        return
    end
    local frame = inst.sg:GetTimeInState() * cast.rate / FRAMES
    if not cast.flight then
        if not cast.launched and frame >= 10 then
            cast.launched = 1
            launch(inst, 1)
        elseif cast.launched == 1 and frame >= 29 then
            cast.launched = 2
            launch(inst, 2)
        end
    end
    local flight = cast and cast.flight
    if not flight then
        return
    end
    local p = math.min(1, (GetTime() - flight.at) * cast.rate / (9 * FRAMES))
    local a, b = flight.start, flight.finish
    flight.ent.Transform:SetPosition(
        a.x + (b.x - a.x) * p,
        a.y * (1 - p) + 0.7 * math.sin(math.pi * p),
        a.z + (b.z - a.z) * p
    )
    if p < 1 then
        return
    end
    cast.flight = nil
    flight.ent:Remove()
    if not ground.Clear(inst, cast.plan) then
        recover(inst, cast, "blocked")
        return
    end
    local pin = add(inst, cast, "asc_stalker_needle", b)
    if not pin then
        recover(inst, cast, "needle_missing")
        return
    end
    cast.pins[flight.index] = pin
    impact(inst, cast, b)
    layer(inst, cast, "chips", b)
    layer(inst, cast, "wake", b)
    pin.OnWeaveBreak = function(piece, attacker)
        if inst._asc_weave ~= cast or cast.reason then
            return
        end
        trace(
            inst,
            cast,
            "pin_broken",
            { pin = piece, index = flight.index, attacker = attacker and attacker.GUID, reason = "broken" }
        )
        recover(inst, cast, "pin_broken")
    end
    inst.SoundEmitter:PlaySound("dontstarve/creatures/together/stalker/bone_drop")
    trace(inst, cast, "pin_landed", { pin = pin, index = flight.index, x = b.x, z = b.z })
    if inst._asc_weave == cast and not cast.reason then
        ground.Strike(inst, b, b, 0.56, echoes.PlayerDamage(inst, 24), {})
    end
end

local function between(a, b, p)
    return { x = a.x + (b.x - a.x) * p, z = a.z + (b.z - a.z) * p }
end

local function pins(cast)
    return live(cast.pins[1]) and live(cast.pins[2])
end

local function pluck_update(inst)
    local cast = active(inst, PLUCK)
    if not cast then
        return
    end
    if not pins(cast) then
        recover(inst, cast, "missing_endpoint")
        return
    end
    if not cast.front and inst.sg:GetTimeInState() * cast.rate / FRAMES >= 8 then
        if not ground.Clear(inst, cast.plan) then
            recover(inst, cast, "blocked_front")
            return
        end
        cast.last, cast.started = cast.plan.near, GetTime()
        cast.front = add(inst, cast, "asc_stalker_crest", cast.last)
        if not cast.front then
            recover(inst, cast, "front_missing")
            return
        end
        layer(inst, cast, "loom", { x = 0, z = 0 }, cast.front)
        layer(inst, cast, "grasp", { x = 0, y = 0.45, z = 0 }, cast.front)
        layer(inst, cast, "wake", cast.last)
        inst.SoundEmitter:PlaySound("dontstarve/creatures/together/stalker/attack_swipe")
    end
    if cast.arrived or not cast.front then
        return
    end
    local progress = math.min(1, (GetTime() - cast.started) * cast.rate / (32 * FRAMES))
    local pos = between(cast.plan.near, cast.plan.far, progress)
    cast.front.Transform:SetPosition(pos.x, 0, pos.z)
    local station = math.floor(progress * 7)
    if station > (cast.station or 0) then
        cast.station = station
        layer(inst, cast, "hem", pos)
        if station % 2 == 1 then
            layer(inst, cast, "shardfan", pos)
        end
    end
    local hits = ground.Strike(inst, cast.last, pos, 0.7, echoes.PlayerDamage(inst, 60), cast.seen)
    if inst._asc_weave ~= cast or cast.reason then
        return
    end
    cast.last = pos
    trace(inst, cast, "front", { x = pos.x, z = pos.z, progress = progress, hits = hits })
    if progress == 1 then
        cast.arrived = true
        layer(inst, cast, "tear", pos)
        impact(inst, cast, pos)
        trace(inst, cast, "arrived", { pin = cast.pins[2], index = 2, x = pos.x, z = pos.z })
    end
end

M.states = {
    State({
        name = PLANT,
        tags = { "busy", "attack" },
        onenter = function(inst, cast)
            animation(inst, "plant", 63, cast)
            trace(inst, cast, "M1")
        end,
        onupdate = plant_update,
        ontimeout = function(inst)
            local cast = active(inst, PLANT)
            if not cast then
                return
            end
            if pins(cast) and ground.Clear(inst, cast.plan) then
                inst.sg:GoToState(PLUCK, cast)
            else
                recover(inst, cast, "missing_endpoint_or_route")
            end
        end,
    }),
    State({
        name = PLUCK,
        tags = { "busy", "attack" },
        onenter = function(inst, cast)
            animation(inst, "pluck", 50, cast)
            for i = 1, 7 do
                if not add(inst, cast, "asc_stalker_thread", between(cast.plan.near, cast.plan.far, i / 8)) then
                    recover(inst, cast, "thread_missing")
                    return
                end
            end
            trace(inst, cast, "M2")
        end,
        onupdate = pluck_update,
        ontimeout = function(inst)
            local cast = active(inst, PLUCK)
            if cast then
                if cast.arrived and pins(cast) and ground.Clear(inst, cast.plan) then
                    inst.sg:GoToState("asc_stalker_m3", cast)
                else
                    recover(inst, cast, "incomplete")
                end
            end
        end,
    }),
    State({
        name = RECOVER,
        tags = { "busy" },
        onenter = function(inst, cast)
            cast.rate = 1
            animation(inst, cast.reason == "arrived" and "settle" or "lower", 66)
            trace(
                inst,
                cast,
                "recover",
                { reason = cast.reason, vulnerable = not inst.hasshield and not inst.components.health:IsInvincible() }
            )
        end,
        ontimeout = function(inst)
            release(inst, "recovered")
            inst.sg:GoToState("idle")
        end,
    }),
}

local owned = { [PLANT] = true, [PLUCK] = true, [RECOVER] = true }
local entries = { C1 = PLANT, C2 = "asc_stalker_m4", C3 = "asc_stalker_m8", C4 = "asc_stalker_m10" }

local function start(inst, target, chain, plan)
    inst._asc_weave_serial = (inst._asc_weave_serial or 0) + 1
    local cast = {
        id = inst._asc_weave_serial,
        chain = chain,
        plan = plan,
        target = target,
        pins = {},
        entities = {},
        seen = {},
    }
    inst._asc_weave = cast
    inst:ForceFacePoint(target.Transform:GetWorldPosition())
    trace(inst, cast, "begin", { echo = inst._asc_stalker_echo_kind })
    local state = entries[chain]
    if ritual(inst) == inst then
        if chain ~= "C3" and inst.components.talker then
            inst.components.talker:Chatter(
                "ASC_STALKER_CHAIN_" .. chain,
                1,
                DIALOGUE_LINE_SECONDS,
                true,
                CHATPRIORITIES.LOW
            )
        elseif chain == "C3" and echoes.Count(inst) == 2 then
            state, cast.echoes = "asc_stalker_m9", echoes.Pair(inst)
        end
    end
    inst.sg:GoToState(state, cast)
    return cast
end

local function echo_attack(owner, parent, echo, chain)
    if
        owner._asc_stalker_dialogue
        or not live(echo)
        or ritual(echo) ~= owner
        or echo:IsInLimbo()
        or echo._asc_weave
        or echo.sg:HasStateTag("busy")
        or chain == "C3"
        or not live(parent.target)
        or not owner:IsNearAtrium(echo)
    then
        return
    end
    local target = parent.target
    echo.components.combat:SetTarget(target)
    if not available(echo, target) then
        trace(owner, parent, "echo_rejected", { echo = echo.GUID, reason = "availability" })
        return
    end
    local plan = selection.EchoPlan(echo, owner, target, chain)
    if not plan then
        trace(owner, parent, "echo_rejected", { echo = echo.GUID, reason = "terrain" })
        return
    end
    trace(owner, parent, "echo_action", { echo = echo.GUID, kind = echo._asc_stalker_echo_kind, move = chain })
    start(echo, target, chain, plan)
end

local function speak(inst, cast, kind)
    if not live(inst) or not inst.components.talker then
        return
    end
    inst.components.talker:Chatter(
        "ASC_STALKER_SUMMON_" .. kind,
        cast.plan.echo_stage,
        DIALOGUE_LINE_SECONDS,
        true,
        CHATPRIORITIES.LOW
    )
    local invulnerable = 0
    for _, entry in ipairs(cast.dialogue.actors) do
        if live(entry.actor) and entry.actor.components.health:IsInvincible() then
            invulnerable = invulnerable + 1
        end
    end
    trace(
        ritual(inst),
        cast,
        "summon_dialogue",
        { speaker = inst.GUID, line = kind, invulnerable = invulnerable, threshold = cast.plan.echo_stage }
    )
end

local function start_dialogue(inst, cast)
    local dialogue = { next_at = GetTime() + DIALOGUE_LINE_SECONDS, next = 2, actors = {} }
    for _, entry in ipairs({ { inst, "BODY" }, { cast.echoes.forest, "FOREST" }, { cast.echoes.cave, "CAVE" } }) do
        local actor = entry[1]
        if not live(actor) then
            return false
        end
        dialogue.actors[#dialogue.actors + 1] = { actor = actor, kind = entry[2] }
    end
    if echoes.Pending(inst) ~= cast.plan.echo_stage or echoes.Count(inst) ~= 2 then
        return false
    end
    cast.dialogue = dialogue
    inst._asc_stalker_dialogue = cast
    for _, entry in ipairs(dialogue.actors) do
        entry.release_protection = protection.Begin(entry.actor)
    end
    for index = 2, #dialogue.actors do
        local actor = dialogue.actors[index].actor
        release(actor, "dialogue")
        if actor.AscCancelNative then
            actor:AscCancelNative()
        end
        actor.components.locomotor:StopMoving()
        actor.Physics:Stop()
        actor.sg:GoToState("idle")
    end
    speak(inst, cast, "BODY")
    return #dialogue.actors * DIALOGUE_LINE_SECONDS
end

local function update_dialogue(inst, cast)
    local dialogue = cast.dialogue
    if not dialogue then
        return true
    end
    local now = GetTime()
    local entry = dialogue.actors[dialogue.next]
    if entry and now + 1e-7 >= dialogue.next_at then
        speak(entry.actor, cast, entry.kind)
        dialogue.next = dialogue.next + 1
        dialogue.next_at = now + DIALOGUE_LINE_SECONDS
    end
    if dialogue.next <= #dialogue.actors or now + 1e-7 < dialogue.next_at then
        return false
    end
    if not echoes.MarkStage(inst, cast.plan.echo_stage) then
        recover(inst, cast, "echo_dialogue_lost")
        return false
    end
    end_dialogue(cast, false)
    cast.dialogue_ended = now
    trace(inst, cast, "dialogue_end")
    return true
end

local function spawn_echo(inst, kind, foot)
    local echo = SpawnPrefab("asc_stalker_echo_" .. kind)
    if not echo then
        return
    end
    echo.Transform:SetPosition(foot.x, 0, foot.z)
    if foot.health then
        echo.components.health:SetPercent(foot.health)
    end
    echo:ListenForEvent("onremove", function()
        release(echo, "onremove")
    end)
    return echo
end

local function summon(inst, cast)
    return echoes.SpawnPair(inst, function(kind, index)
        local foot = cast.plan.echoes[index]
        if foot then
            return spawn_echo(inst, kind, foot)
        end
    end)
end

local api = {
    active = active,
    add = add,
    layer = layer,
    impact = impact,
    between = between,
    recover = recover,
    trace = trace,
    animation = animation,
    live = live,
    ritual = ritual,
    summon = summon,
    echo_attack = echo_attack,
    damage = echoes.PlayerDamage,
    start_dialogue = start_dialogue,
    update_dialogue = update_dialogue,
}
for _, group in ipairs({ normal.States(api), extra.States(api) }) do
    for _, state in ipairs(group) do
        M.states[#M.states + 1] = state
        owned[state.name] = true
    end
end

local function attempt(inst)
    inst._asc_weave_offer = nil
    if
        inst._asc_weave
        or inst._asc_weave_handoff
        or not inst.sg
        or not openings[inst.sg.currentstate.name]
        or inst.sg:HasStateTag("busy")
        or (inst._asc_weave_next or 0) > GetTime()
    then
        return
    end
    local target = inst.components.combat.target
    if not available(inst, target) then
        return
    end
    if M.offer_m7 and M.offer_m7(inst, target) then
        return
    end
    local chain, plan = selection.Choose(inst, target)
    if not chain or not selection.Commit(inst, chain, plan) then
        return
    end
    local cast = start(inst, target, chain, plan)
    if chain ~= "C3" and echoes.Count(inst) > 0 then
        for index, kind in ipairs(kinds) do
            local actor = inst._asc_stalker_echo_state.clones[kind]
            if live(actor) then
                actor:DoTaskInTime(index * 0.42, function()
                    if inst._asc_weave == cast and not cast.reason then
                        echo_attack(inst, cast, actor, chain)
                    end
                end)
            end
        end
    end
end

function M.Attach(inst)
    local function offer()
        if not inst._asc_weave_offer and not inst._asc_weave and not inst._asc_weave_handoff then
            inst._asc_weave_offer = inst:DoTaskInTime(0, attempt)
        end
    end
    echoes.Install(inst, {
        offer = offer,
        restore = function(saved)
            return echoes.SpawnPair(inst, function(kind)
                return spawn_echo(inst, kind, saved[kind])
            end, saved)
        end,
    })
    inst:ListenForEvent("newcombattarget", offer)
    selection.Attach(inst, offer)
    inst:ListenForEvent("newstate", function(_, data)
        local state = inst.sg.currentstate.name
        if data.statename ~= state then
            return
        end
        if inst._asc_weave and not owned[state] then
            release(inst, "native_" .. state)
        end
        if actions[state] and M.observe_m7_native then
            M.observe_m7_native(inst, inst._asc_weave_handoff, state)
        end
        if actions[state] and inst._asc_weave_handoff then
            trace(inst, inst._asc_weave_handoff, "native", { reason = state })
            inst._asc_weave_handoff = nil
            inst._asc_weave_next = GetTime() + 4
        end
        if
            (state == "attack" or state == "snare" or state == "spikes")
            and not inst._asc_stalker_dialogue
            and echoes.Count(inst) > 0
        then
            local target = inst.components.combat.target
            for index, kind in ipairs(kinds) do
                local actor = echoes.Pair(inst)[kind]
                if live(actor) and actor.AscNativeAttack then
                    actor:DoTaskInTime(index * 0.42, function()
                        actor:AscNativeAttack(state, target)
                    end)
                end
            end
        end
        if openings[state] then
            offer()
        end
    end)
    for _, event in ipairs({ "death", "onremove", "entitysleep" }) do
        inst:ListenForEvent(event, function()
            if inst._asc_weave_offer then
                inst._asc_weave_offer:Cancel()
                inst._asc_weave_offer = nil
            end
            release(inst, event)
        end)
    end
end

return M
