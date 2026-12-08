local ground = require("ascension.bosses.stalker_atrium.ground")
local N = {}
local function position(e)
    local x, _, z = e.Transform:GetWorldPosition()
    return { x = x, z = z }
end
local function offset(p, axis, n)
    return { x = p.x + axis.x * n, z = p.z + axis.z * n }
end
local function set(ent, p, height)
    ent.Transform:SetPosition(p.x, height or 0, p.z)
end
local function progress(inst, first, last)
    return math.max(0, math.min(1, (inst.sg:GetTimeInState() * inst._asc_weave.rate / FRAMES - first) / (last - first)))
end
local function corridor(inst, a, b, width)
    return ground.Corridor(inst, a, b, width or 1)
end

function N.States(api)
    local add, layer, trace, recover = api.add, api.layer, api.trace, api.recover
    local between = api.between
    local states = {}
    local function state(number, clip, frames, enter, update, finish)
        local id, name = "M" .. number, "asc_stalker_m" .. number
        local function check(inst)
            return api.active(inst, name)
        end
        states[#states + 1] = State({
            name = name,
            tags = { "busy", "attack" },
            onenter = function(inst, c)
                if not check(inst) then
                    return
                end
                local p = c.plan
                local kind = type(clip) == "string" and clip or clip(c)
                api.animation(inst, kind .. (p.side == 1 and "_r" or "_l"), frames, c)
                c.phase_seen, c.count, c.done = {}, 0, false
                trace(inst, c, id, { source_kind = c.support_kind, side = p.side, source = c.support_id })
                enter(inst, c, p)
            end,
            onupdate = function(inst)
                local c = check(inst)
                if c and not c.done then
                    update(inst, c, c.plan)
                end
            end,
            ontimeout = function(inst)
                local c = check(inst)
                if not c then
                    return
                end
                if c.dialogue then
                    inst.sg:SetTimeout(FRAMES)
                elseif c.done then
                    finish(inst, c, c.plan)
                else
                    recover(inst, c, "incomplete_" .. id)
                end
            end,
        })
    end
    local function phase(c, inst, origin, destination, prefab)
        c.a, c.b, c.last = origin, destination, origin
        c.edge = add(inst, c, prefab, origin)
        if not c.edge then
            recover(inst, c, "missing_edge")
            return
        end
        layer(inst, c, "loom", { x = 0, z = 0 }, c.edge)
        layer(inst, c, "grasp", { x = 0, y = 0.43, z = 0 }, c.edge)
        layer(inst, c, "coil", origin)
        layer(inst, c, "crack", origin)
    end
    local function cut(inst, c, t, width, damage, stage)
        local pos = between(c.a, c.b, t)
        set(c.edge, pos)
        local hits = ground.Strike(inst, c.last, pos, width, api.damage(inst, damage), c.phase_seen)
        if c.reason or inst._asc_weave ~= c then
            return
        end
        trace(
            inst,
            c,
            stage,
            { progress = t, hits = hits, x = pos.x, z = pos.z, x0 = c.a.x, z0 = c.a.z, x1 = c.b.x, z1 = c.b.z }
        )
        c.last = pos
        if math.floor(t * 4) > c.count then
            c.count = math.floor(t * 4)
            layer(inst, c, "hem", pos)
        end
        return pos
    end
    local function burst(inst, c, p)
        api.impact(inst, c, p)
        layer(inst, c, "tear", p)
        layer(inst, c, "chips", p)
        layer(inst, c, "unravel", p)
        inst.SoundEmitter:PlaySound("dontstarve/creatures/together/stalker/bone_drop")
    end
    local function screen_log(inst, c, stage, pos, hits, t)
        trace(inst, c, stage, {
            screen = c.screen.GUID,
            source = c.plan.guide.GUID,
            side = c.plan.side,
            x = pos.x,
            z = pos.z,
            hits = hits,
            progress = t,
        })
    end
    state(3, "foldback", 39, function(inst, c, p)
        if not c.arrived or not api.live(c.pins[2]) then
            recover(inst, c, "slack")
            return
        end
        local dx, dz = p.far.x - p.near.x, p.far.z - p.near.z
        local len = math.sqrt(dx * dx + dz * dz)
        c.fold_axis = { x = -dz / len * p.side, z = dx / len * p.side }
        c.fold_end = offset(p.far, c.fold_axis, 3.5)
        if not corridor(inst, p.far, c.fold_end) then
            recover(inst, c, "fold_blocked")
            return
        end
        c.pins[2].AnimState:PlayAnimation(p.side == 1 and "asc_weave_lean_r" or "asc_weave_lean_l")
        layer(inst, c, "wrist", p.far)
        layer(inst, c, "coil", p.far)
        inst:ForceFacePoint(p.far.x, 0, p.far.z)
    end, function(inst, c, p)
        if not api.live(c.pins[1]) or not api.live(c.pins[2]) then
            recover(inst, c, "slack")
            return
        end
        local t = progress(inst, 12, 27)
        local wanted = math.min(5, math.floor(t * 5))
        while c.count < wanted do
            c.count = c.count + 1
            local a = between(p.far, c.fold_end, (c.count - 1) / 5)
            local b = between(p.far, c.fold_end, c.count / 5)
            if not corridor(inst, a, b) then
                recover(inst, c, "fold_blocked")
                return
            end
            add(inst, c, "asc_stalker_fold", b)
            layer(inst, c, "hem", b)
            layer(inst, c, "crack", b)
            layer(inst, c, "shardfan", b)
            local hits = ground.Strike(inst, a, b, 0.64, api.damage(inst, 48), c.phase_seen)
            trace(inst, c, "fold_contact", { x = b.x, z = b.z, side = p.side, index = c.count, hits = hits })
            if c.reason or inst._asc_weave ~= c then
                return
            end
        end
        if t == 1 then
            c.done = true
            burst(inst, c, c.fold_end)
        end
    end, function(inst, c)
        inst.sg:GoToState("asc_stalker_m11", c)
    end)

    state(4, "grant", 42, function(inst, c, p)
        local shoulder = offset(p.origin, p.perpendicular, p.side * 0.9)
        inst:ForceFacePoint(p.guide.Transform:GetWorldPosition())
        layer(inst, c, "wrist", { x = shoulder.x, y = 1.9, z = shoulder.z })
        phase(c, inst, shoulder, p.foot, "asc_stalker_palm")
    end, function(inst, c, p)
        local t = progress(inst, 14, 32)
        if t <= 0 then
            return
        end
        local pos = cut(inst, c, t, 0.62, 35, "grant_front")
        if t < 1 or not pos then
            return
        end
        c.screen = add(inst, c, "asc_stalker_screen", pos)
        if not c.screen then
            recover(inst, c, "screen_missing")
            return
        end
        c.edge:Remove()
        c.screen.OnWeaveBreak = function()
            if inst._asc_weave ~= c or c.reason then
                return
            end
            screen_log(inst, c, "screen_broken", position(c.screen))
            recover(inst, c, "screen_broken")
        end
        layer(inst, c, "curtain", { x = 0, y = 0.4, z = 0 }, c.screen)
        layer(inst, c, "grasp", { x = 0, y = 0.85, z = 0 }, c.screen)
        burst(inst, c, pos)
        c.done = true
        screen_log(inst, c, "screen_created", pos)
    end, function(inst, c)
        if api.live(c.screen) then
            inst.sg:GoToState("asc_stalker_m5", c)
        else
            recover(inst, c, "screen_lost")
        end
    end)

    state(5, "peel", 44, function(inst, c, p)
        if not api.live(c.screen) then
            recover(inst, c, "screen_lost")
            return
        end
        c.a = position(c.screen)
        c.b = offset(p.origin, p.perpendicular, p.side * 0.98)
        c.last = c.a
        c.arc = offset(between(c.a, c.b, 0.5), p.forward, 1.85)
        for _, leg in ipairs({ { c.a, c.arc }, { c.arc, c.b } }) do
            if not corridor(inst, leg[1], leg[2]) then
                recover(inst, c, "arc_blocked")
                return
            end
        end
        layer(inst, c, "wake", c.a)
        layer(inst, c, "unravel", c.a)
        inst.SoundEmitter:PlaySound("dontstarve/creatures/together/stalker/arm")
    end, function(inst, c, p)
        if not api.live(c.screen) then
            recover(inst, c, "screen_lost")
            return
        end
        local t = progress(inst, 8, 34)
        local pos = between(between(c.a, c.arc, t), between(c.arc, c.b, t), t)
        set(c.screen, pos, 1.65 * t + 0.61 * math.sin(t * math.pi))
        if t <= 0 then
            return
        end
        if not c.peeling then
            c.peeling = true
            c.screen.AnimState:PlayAnimation(p.side == 1 and "asc_weave_screen_turn_r" or "asc_weave_screen_turn_l")
        end
        local hits = ground.Strike(inst, c.last, pos, 0.7, api.damage(inst, 48), c.phase_seen)
        if c.reason or inst._asc_weave ~= c then
            return
        end
        screen_log(inst, c, "screen_moved", pos, hits, t)
        c.last = pos
        if t == 1 then
            c.done, c.support_kind, c.support_id = true, "screen", c.screen.GUID
            screen_log(inst, c, "screen_attached", pos)
            layer(inst, c, "wrist", { x = pos.x, y = 1.5, z = pos.z })
        end
    end, function(inst, c)
        if api.live(c.screen) and inst:IsNear(c.target, 4.5) then
            inst.sg:GoToState("asc_stalker_m6", c)
        else
            recover(inst, c, "no_close_shoulder")
        end
    end)

    state(8, "summon", 44, function(inst, c, p)
        layer(inst, c, "wrist", { x = p.origin.x, y = 1.55, z = p.origin.z })
        layer(inst, c, "unravel", p.origin)
        for _, foot in pairs(p.echoes) do
            layer(inst, c, "coil", foot)
            layer(inst, c, "crack", foot)
        end
    end, function(inst, c, p)
        if progress(inst, 10, 29) < 1 then
            return
        end
        for _, foot in pairs(p.echoes) do
            if not corridor(inst, p.origin, foot, 1.4) then
                recover(inst, c, "echo_foot_blocked")
                return
            end
        end
        c.echoes = api.summon(inst, c)
        if not c.echoes then
            recover(inst, c, "echo_missing")
            return
        end
        c.done = true
        trace(inst, c, "echo_pair", { forest = c.echoes.forest.GUID, cave = c.echoes.cave.GUID })
        for _, foot in pairs(p.echoes) do
            burst(inst, c, foot)
        end
    end, function(inst, c)
        inst.sg:GoToState("asc_stalker_m9", c)
    end)

    state(9, "conduct", 38, function(inst, c, p)
        c.dialogue_seconds = api.start_dialogue(inst, c)
        if not c.dialogue_seconds then
            recover(inst, c, "echo_dialogue_missing")
            return
        end
        inst.AnimState:SetDeltaTimeMultiplier(1)
        inst.AnimState:PlayAnimation("idle", true)
        inst.sg:SetTimeout(c.dialogue_seconds + 38 * FRAMES / c.rate)
        layer(inst, c, "wrist", { x = p.origin.x, y = 1.7, z = p.origin.z })
    end, function(inst, c, p)
        if not api.update_dialogue(inst, c) then
            return
        end
        local t = math.min(1, math.max(0, (GetTime() - c.dialogue_ended) * c.rate / (27 * FRAMES)))
        if t == 0 then
            inst.sg:SetTimeout(38 * FRAMES / c.rate)
        end
        if t > 0 and c.count == 0 then
            c.count = 1
            inst.AnimState:SetDeltaTimeMultiplier(c.rate)
            inst.AnimState:PlayAnimation(p.side == 1 and "asc_weave_conduct_r" or "asc_weave_conduct_l")
            api.echo_attack(inst, c, c.echoes.forest, "C1")
        end
        if t >= 0.7 and c.count == 1 then
            c.count = 2
            api.echo_attack(inst, c, c.echoes.cave, "C1")
        end
        c.done = t == 1
    end, function(inst, c)
        recover(inst, c, "arrived")
    end)

    state(10, "brace", 42, function(inst, c, p)
        local elbow = offset(p.origin, p.perpendicular, p.side * 0.86)
        phase(c, inst, elbow, p.wrist, "asc_stalker_palm")
        layer(inst, c, "wrist", { x = elbow.x, y = 1.2, z = elbow.z })
        layer(inst, c, "wake", elbow)
    end, function(inst, c, p)
        local t = progress(inst, 12, 31)
        if t <= 0 then
            return
        end
        local pos = cut(inst, c, t, 0.68, 43, "furrow_front")
        if t == 1 and pos then
            c.brace = c.edge
            c.done, c.support_kind, c.support_id = true, "brace", c.id
            burst(inst, c, pos)
            trace(inst, c, "brace_planted", { x = pos.x, z = pos.z, side = p.side, source = c.id })
        end
    end, function(inst, c)
        if c.brace:IsValid() and inst:IsNear(c.target, 4.5) then
            inst.sg:GoToState("asc_stalker_m6", c)
        else
            recover(inst, c, "no_close_support")
        end
    end)

    state(
        6,
        function(c)
            return c.chain == "C2" and "sleeve" or "pivot"
        end,
        39,
        function(inst, c, p)
            c.support = c.chain == "C2" and c.screen or c.brace
            if not c.support or not c.support:IsValid() or not c.support_id then
                recover(inst, c, "no_support")
                return
            end
            c.pivot = position(c.support)
            c.last_angle = 0
            c.sweep = add(inst, c, "asc_stalker_palm", c.pivot)
            if not c.sweep then
                recover(inst, c, "no_sleeve")
                return
            end
            layer(inst, c, "loom", { x = 0, z = 0 }, c.sweep)
            layer(inst, c, "grasp", { x = 0, y = 0.25, z = 0 }, c.sweep)
            layer(inst, c, "coil", c.pivot)
        end,
        function(inst, c, p)
            if not c.support:IsValid() then
                recover(inst, c, "lost_support")
                return
            end
            local t = progress(inst, 12, 25)
            if t <= 0 then
                return
            end
            local angle = t * math.pi * 0.48
            local reach = 2.6
            local pos = offset(
                offset(c.pivot, p.forward, reach * math.cos(angle)),
                p.perpendicular,
                p.side * reach * math.sin(angle)
            )
            if c.last_angle == 0 then
                if not corridor(inst, c.pivot, pos) then
                    recover(inst, c, "sweep_blocked")
                    return
                end
                inst.SoundEmitter:PlaySound("dontstarve/creatures/together/stalker/attack_swipe")
            end
            set(c.sweep, pos, 0.35)
            local hits = ground.FanStrike(
                inst,
                c.pivot,
                p.forward,
                p.side,
                reach,
                c.last_angle,
                angle,
                api.damage(inst, 56),
                c.phase_seen
            )
            if c.reason or inst._asc_weave ~= c then
                return
            end
            c.last_angle = angle
            if math.floor(t * 5) > c.count then
                c.count = math.floor(t * 5)
                layer(inst, c, "hem", pos)
                layer(inst, c, "shardfan", pos)
                layer(inst, c, "dust", pos)
            end
            trace(inst, c, "sleeve_sweep", {
                x = pos.x,
                z = pos.z,
                side = p.side,
                source = c.support_id,
                source_kind = c.support_kind,
                progress = t,
                hits = hits,
            })
            if t == 1 then
                c.done, c.sleeve_completed = true, true
                c.support.OnWeaveBreak = nil
                c.support:Remove()
                burst(inst, c, pos)
            end
        end,
        function(inst, c)
            inst.sg:GoToState(c.support_kind == "screen" and "asc_stalker_m13" or "asc_stalker_m12", c)
        end
    )
    return states
end
return N
