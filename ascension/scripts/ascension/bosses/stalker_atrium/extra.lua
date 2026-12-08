local ground = require("ascension.bosses.stalker_atrium.ground")
local X = {}
local ARC_RADIUS, ARC_ANGLE, ARC_WIDTH = 9.5, 0.92, 0.68
local PILLAR_ROWS, PILLARS = 5, 8
local WILSON_DIAMETER = 1 -- The installed player_common character physics radius is .5.

local function point(entity)
    local x, _, z = entity.Transform:GetWorldPosition()
    return { x = x, z = z }
end

local function offset(origin, angle, radius)
    return { x = origin.x + radius * math.cos(angle), z = origin.z + radius * math.sin(angle) }
end

local function valid(e)
    return e ~= nil and e:IsValid()
end

local function open(p)
    local map = TheWorld.Map
    return map:IsPassableAtPoint(p.x, 0, p.z) and not map:IsPointNearHole(Vector3(p.x, 0, p.z))
end

local function relocate(e, p)
    e.Transform:SetPosition(p.x, 0, p.z)
end

local function look(inst, target)
    local origin, target_pos = point(inst), point(target)
    return origin, math.atan2(target_pos.z - origin.z, target_pos.x - origin.x)
end

local function fossils(center)
    return TheSim:FindEntities(center.x, 0, center.z, 3, { "fossilspike" })
end

function X.States(api)
    local states = {}
    local trace, add, layer = api.trace, api.add, api.layer
    local function state(id, clip, duration, enter, update)
        local name = "asc_stalker_m" .. id
        states[#states + 1] = State({
            name = name,
            tags = { "busy", "attack" },
            onenter = function(inst, cast)
                if not api.active(inst, name) then
                    return
                end
                api.animation(inst, clip, duration, cast)
                cast.extra = { tick = 0 }
                trace(inst, cast, "M" .. id, { rate = cast.rate })
                enter(inst, cast, cast.extra)
            end,
            onupdate = function(inst)
                local cast = api.active(inst, name)
                if cast then
                    update(inst, cast, cast.extra, inst.sg:GetTimeInState() * cast.rate / FRAMES)
                end
            end,
            ontimeout = function(inst)
                local cast = api.active(inst, name)
                if cast then
                    api.recover(inst, cast, "arrived")
                end
            end,
        })
    end

    state(11, "crescent", 48, function(inst, c, e)
        if not c.arrived or not api.live(c.pins[1]) or not api.live(c.pins[2]) then
            api.recover(inst, c, "crescent_slack")
            return
        end
        e.origin, e.axis = look(inst, c.target)
        e.rays, e.seen, e.last = {}, {}, 1.8
        local reachable = {}
        for k = 0, 10 do
            local angle = e.axis + ARC_ANGLE * (k / 5 - 1)
            reachable[k] =
                ground.Corridor(inst, offset(e.origin, angle, 1.8), offset(e.origin, angle, ARC_RADIUS), 1.42)
        end
        if not reachable[5] then
            api.recover(inst, c, "crescent_blocked")
            return
        end
        local first, last = 5, 5
        while first > 0 and reachable[first - 1] do
            first = first - 1
        end
        while last < 10 and reachable[last + 1] do
            last = last + 1
        end
        if last - first < 4 then
            api.recover(inst, c, "crescent_sides_blocked")
            return
        end
        for k = first, last do
            e.rays[#e.rays + 1] = e.axis + ARC_ANGLE * (k / 5 - 1)
        end
        e.axis = (e.rays[1] + e.rays[#e.rays]) * 0.5
        e.half_angle = (e.rays[#e.rays] - e.rays[1]) * 0.5
        layer(inst, c, "wrist", { x = e.origin.x, y = 1.5, z = e.origin.z })
        layer(inst, c, "coil", e.origin)
        inst.SoundEmitter:PlaySound("dontstarve/creatures/together/stalker/arm")
    end, function(inst, c, e, frame)
        if not api.live(c.pins[1]) or not api.live(c.pins[2]) then
            api.recover(inst, c, "crescent_slack")
            return
        end
        if frame < 14 or e.done then
            return
        end
        if not e.edges then
            e.edges = {}
            for i, angle in ipairs(e.rays) do
                local p = offset(e.origin, angle, e.last)
                local fx = layer(inst, c, "crescent", p)
                if not fx then
                    api.recover(inst, c, "crescent_visual_missing")
                    return
                end
                fx.Transform:SetRotation(-angle * 180 / math.pi)
                e.edges[i] = fx
            end
            inst.SoundEmitter:PlaySound("dontstarve/creatures/together/stalker/attack_swipe")
        end
        local t = math.min(1, (frame - 14) / 21)
        local radius = 1.8 + (ARC_RADIUS - 1.8) * t
        if radius <= e.last then
            return
        end
        local hits = ground.ArcStrike(
            inst,
            e.origin,
            e.axis,
            e.half_angle,
            e.last,
            radius,
            ARC_WIDTH,
            api.damage(inst, 48),
            e.seen,
            function(victim)
                victim:PushEvent(
                    "knockback",
                    { knocker = inst, radius = ARC_RADIUS + 1, strengthmult = 1.2, starthigh = true }
                )
            end
        )
        if c.reason then
            return
        end
        for i, angle in ipairs(e.rays) do
            if valid(e.edges[i]) then
                relocate(e.edges[i], offset(e.origin, angle, radius))
            end
        end
        if math.floor(t * 4) > e.tick then
            e.tick = math.floor(t * 4)
            local count = #e.rays
            for _, i in ipairs({ 1, math.ceil(count / 2), count }) do
                layer(inst, c, "shardfan", offset(e.origin, e.rays[i], radius))
            end
        end
        trace(inst, c, "crescent_front", { previous = e.last, radius = radius, hits = hits, progress = t })
        e.last, e.done = radius, t == 1
    end)

    state(12, "kneel", 66, function(inst, c, e)
        if c.support_kind ~= "brace" or not c.sleeve_completed then
            api.recover(inst, c, "no_brace_exit")
            return
        end
        local origin, axis = look(inst, c.target)
        e.rows = {}
        local exit
        for _, turn in ipairs({ 0, 1, -1, 2, -2, 3, -3, 4 }) do
            local a = axis + math.pi * (turn * 2 + 1) / PILLARS
            if ground.Corridor(inst, offset(origin, a, 2.5), offset(origin, a, 11.4), 1.12) then
                exit = a
                break
            end
        end
        if not exit then
            api.recover(inst, c, "column_exit_blocked")
            return
        end
        axis = exit - math.pi / PILLARS
        for i = 1, PILLAR_ROWS do
            local row = {}
            for k = 1, PILLARS do
                local p = offset(origin, axis + (k - 1) * 2 * math.pi / PILLARS, 4.5 + (i - 1) * 1.57)
                if not open(p) then
                    api.recover(inst, c, "column_foot_blocked")
                    return
                end
                row[k] = p
            end
            e.rows[i] = row
        end
        layer(inst, c, "unravel", origin)
        layer(inst, c, "wrist", { x = origin.x, y = 1.65, z = origin.z })
        inst.SoundEmitter:PlaySound("dontstarve/creatures/together/stalker/attack1_pbaoe_pre")
    end, function(inst, c, e, frame)
        if frame < 17 then
            return
        end
        if e.pending and frame >= e.pending.hit_at then
            local row = e.pending
            e.pending = nil
            local seen, hits = {}, 0
            for i, p in ipairs(row.points) do
                hits = hits + ground.Strike(inst, p, p, WILSON_DIAMETER, api.damage(inst, 24), seen)
                if c.reason then
                    return
                end
                trace(inst, c, "column", { row = row.index, index = i, radius = WILSON_DIAMETER, x = p.x, z = p.z })
            end
            trace(inst, c, "column_row", { row = row.index, count = #row.points, hits = hits })
            inst.SoundEmitter:PlaySound("dontstarve/creatures/together/stalker/bone_drop")
        end
        local wanted = math.min(PILLAR_ROWS, 1 + math.floor((frame - 17) / 7))
        if e.pending or e.tick >= wanted then
            return
        end
        e.tick = e.tick + 1
        local row = e.rows[e.tick]
        for _, p in ipairs(row) do
            if not open(p) then
                api.recover(inst, c, "column_foot_blocked")
                return
            end
        end
        for i, p in ipairs(row) do
            if not layer(inst, c, "column", p) then
                api.recover(inst, c, "column_visual_missing")
                return
            end
            if (i + e.tick) % 3 == 0 then
                layer(inst, c, "shardfan", p)
            end
        end
        e.pending = { index = e.tick, points = row, hit_at = frame + 3 }
    end)

    state(13, "cage", 70, function(inst, c, e)
        if c.support_kind ~= "screen" or not c.sleeve_completed then
            api.recover(inst, c, "no_screen_exit")
            return
        end
        if not inst.SpawnSnares or not c.target:IsNear(inst, 5.4) then
            api.recover(inst, c, "native_cage_pending")
            return
        end
        e.origin, e.axis = look(inst, c.target)
        e.center = point(c.target)
        layer(inst, c, "wrist", { x = e.origin.x, y = 1.9, z = e.origin.z })
        inst.SoundEmitter:PlaySound("dontstarve/creatures/together/stalker/attack1_pbaoe_pre")
    end, function(inst, c, e, frame)
        if frame < 15 then
            return
        end
        if not e.cage then
            local target_pos = point(c.target)
            if (target_pos.x - e.center.x) ^ 2 + (target_pos.z - e.center.z) ^ 2 > 0.52 or #fossils(e.center) > 0 then
                api.recover(inst, c, "native_cage_route_changed")
                return
            end
            inst:SpawnSnares({ c.target })
            e.cage = fossils(target_pos)
            if #e.cage < 6 then
                api.recover(inst, c, "native_cage_missing")
                return
            end
            local ids, x, z = {}, 0, 0
            for _, part in ipairs(e.cage) do
                local p = point(part)
                x, z = x + p.x, z + p.z
                ids[#ids + 1] = part.GUID
            end
            table.sort(ids)
            e.cage_ids = table.concat(ids, ",")
            e.center = { x = x / #e.cage, z = z / #e.cage }
            trace(inst, c, "native_cage", { count = #e.cage, cage = e.cage_ids, x = e.center.x, z = e.center.z })
        end
        if frame < 28 then
            return
        end
        local standing = 0
        for _, part in ipairs(e.cage) do
            if valid(part) then
                standing = standing + 1
            end
        end
        if standing < 4 then
            api.recover(inst, c, "native_cage_open")
            return
        end
        if e.pending and frame >= e.pending.hit_at then
            local p = e.pending
            e.pending = nil
            if not valid(p.spike) then
                api.recover(inst, c, "cage_spike_missing")
                return
            end
            local hits = ground.Strike(inst, p.a, p.b, 0.36, api.damage(inst, 20), {})
            trace(
                inst,
                c,
                "cage_spike",
                { index = e.tick, cage = e.cage_ids, x = p.a.x, z = p.a.z, x1 = p.b.x, z1 = p.b.z, hits = hits }
            )
            inst.SoundEmitter:PlaySound("dontstarve/creatures/together/stalker/bone_drop")
        end
        local wanted = math.min(5, 1 + math.floor((frame - 28) / 7))
        if e.pending or e.tick >= wanted then
            return
        end
        e.tick = e.tick + 1
        local angle = e.axis + (e.tick - 1) * 2 * math.pi / 5
        local a, b = offset(e.center, angle, 1.6), offset(e.center, angle + math.pi, 0.8)
        if not open(a) or not open(b) then
            api.recover(inst, c, "cage_spike_ground")
            return
        end
        local spike = add(inst, c, "asc_stalker_diagonal", a)
        if not spike then
            api.recover(inst, c, "cage_spike_missing")
            return
        end
        spike.Transform:SetRotation(-angle * 180 / math.pi)
        layer(inst, c, "crack", a)
        layer(inst, c, "shardfan", a)
        layer(inst, c, "hem", b)
        e.pending = { a = a, b = b, spike = spike, hit_at = frame + 3 }
    end)
    return states
end

return X
