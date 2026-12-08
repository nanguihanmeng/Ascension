local G = rawget(_G, "GLOBAL") or _G
local P = require("ascension.bosses.deerclops.presentation")
local Logic = require("ascension.bosses.deerclops.logic")
local M = {}
local Balance = require("ascension.bosses.deerclops.balance")
local function pos(e)
    local x, _, z = e.Transform:GetWorldPosition()
    return { x = x, z = z }
end
local function alive(e)
    return e
        and e:IsValid()
        and e.components.health
        and not e.components.health:IsDead()
        and not e:HasTag("playerghost")
end
function M.geometry(o, a, side, segment)
    local r = side * 22 * math.pi / 180
    local dx, dz = a.dx * math.cos(r) - a.dz * math.sin(r), a.dx * math.sin(r) + a.dz * math.cos(r)
    local start = (segment - 1) * 2
    return {
        kind = "corridor",
        x = o.x + a.dx * 4 - a.dz * side * 1.3 + dx * start,
        z = o.z + a.dz * 4 + a.dx * side * 1.3 + dz * start,
        dx = dx,
        dz = dz,
        length = 2,
        halfwidth = 0.48,
    }
end
function M.eligible(c, o, t)
    local dx, dz = t.x - o.x, t.z - o.z
    local d = math.sqrt(dx * dx + dz * dz)
    return not c.m6 and c.last_chain ~= "C4" and d >= 6.7 and d <= 10.5
end
local function ground(c, g, release)
    local v = G.SpawnPrefab(release and "asc_deer_m6_release" or "asc_deer_m6_warning")
    v.Transform:SetPosition(g.x, 0, g.z)
    v.Transform:SetRotation(-math.atan2(g.dz, g.dx) * 180 / math.pi)
    if not release then
        c.m6.visuals[#c.m6.visuals + 1] = v
    end
    return v
end
function M.clear(c)
    local s = c.m6
    if not s then
        return
    end
    s.clearing = true
    for _, v in pairs(s.nodes) do
        if v:IsValid() then
            v:Remove()
        end
    end
    P.clear(s.visuals)
    c.m6 = nil
    c:Trace("m6-production-clean", { seq = s.seq, remaining = 0 })
end
function M.recover(c, reason)
    if not c.m6 then
        return
    end
    c:Trace("m6-edge-reject", { reason = reason })
    M.clear(c)
    c.logic.state = "recovery"
    P.go(c, "recovery")
end
function M.valid(c)
    local s = c.m6
    if not s or s.seq ~= c.logic.seq or s.clearing then
        return false
    end
    if not alive(c.target) or c.target ~= s.target then
        M.recover(c, "original-target-invalid")
        return false
    end
    return true
end
function M.start(c)
    c.m6 = {
        seq = c.logic.seq,
        target = c.target,
        origin = c.origin,
        aim = { dx = c.logic.aim.dx, dz = c.logic.aim.dz },
        nodes = {},
        visuals = {},
        broken = {},
        hit = {},
        released = {},
        planted = false,
        consumed = false,
    }
    c.logic.state = "m6"
    c.last_chain = "C4"
    c.locked = true
    c:Face(c.m6.aim)
    c:Trace("m6-commit", { chain = "C4", origin = c.origin, aim = c.m6.aim, target = c.target.GUID, seq = c.logic.seq })
    P.go(c, "m6")
end
function M.preview(c)
    for _, side in ipairs({ -1, 1 }) do
        for i = 1, 2 do
            local g = M.geometry(c.m6.origin, c.m6.aim, side, i)
            for j = 0, 4 do
                local x, z = g.x + g.dx * g.length * j / 4, g.z + g.dz * g.length * j / 4
                if
                    not G.TheWorld.Map:IsPassableAtPoint(x, 0, z) or G.TheWorld.Map:IsPointNearHole(G.Vector3(x, 0, z))
                then
                    M.recover(c, "illegal-seam-ground")
                    return
                end
            end
            ground(c, g, false)
        end
    end
    c:Trace("m6-preview", { length = 4, halfwidth = 0.48, pulses = { 1.5, 1.9 }, weakpoint_at = 0.6, edge_at = 2.6 })
end
function M.broken(c, side, node)
    local s = c.m6
    if not s or s.clearing or s.seq ~= c.logic.seq or s.nodes[side] ~= node or s.broken[side] then
        return
    end
    s.broken[side] = true
    c:Trace("m6-seam-broken", { side = side, node = node.GUID, seq = s.seq, original_target = s.target.GUID })
end
function M.plant(c)
    if not M.valid(c) then
        return
    end
    local s = c.m6
    if s.planted then
        return
    end
    s.planted = true
    for _, side in ipairs({ -1, 1 }) do
        local g = M.geometry(s.origin, s.aim, side, 1)
        local v = G.SpawnPrefab("asc_deer_m6_weakpoint")
        v.Transform:SetPosition(g.x, 0, g.z)
        s.nodes[side] = v
        v._m6_owner = c
        v._m6_seq = s.seq
        v._m6_side = side
        v.OnM6Broken = function()
            M.broken(c, side, v)
        end
        c:Trace(
            "m6-resource",
            { side = side, node = v.GUID, x = g.x, z = g.z, hp = v.components.health.currenthealth, seq = s.seq }
        )
    end
    if c.inst.sounds.swipe then
        c.inst.SoundEmitter:PlaySound(c.inst.sounds.swipe)
    end
end
function M.pulse(c, segment)
    if not M.valid(c) then
        return
    end
    local s = c.m6
    if not s.planted or s.released[segment] then
        return
    end
    s.released[segment] = true
    for _, side in ipairs({ -1, 1 }) do
        if not s.broken[side] and alive(s.nodes[side]) then
            local g = M.geometry(s.origin, s.aim, side, segment)
            ground(c, g, true)
            -- Passive authored ice objects are the actual developing blast.
            for i = 0, 4 do
                local v = G.SpawnPrefab("asc_deer_m6_ice")
                v.Transform:SetPosition(g.x + g.dx * i * 0.5, 0, g.z + g.dz * i * 0.5)
            end
            c:Trace("m6-release", { side = side, segment = segment, geometry = g, seq = s.seq })
            for _, t in ipairs(G.TheSim:FindEntities(g.x, 0, g.z, 4, { "player" }, { "INLIMBO", "playerghost" })) do
                local p = pos(t)
                if
                    alive(t)
                    and not s.hit[t.GUID]
                    and Logic.contains(g, p.x, p.z)
                    and t.components.combat:CanBeAttacked(c.inst)
                then
                    s.hit[t.GUID] = true
                    local before = t.components.health.currenthealth
                    local raw = c.inst.components.combat:CalcDamage(t) * 0.8 * Balance.ordinary_damage_scale
                    t.components.combat:GetAttacked(c.inst, raw)
                    c:Trace("m6-damage", {
                        target = t.GUID,
                        raw = raw,
                        amount = before - t.components.health.currenthealth,
                        segment = segment,
                        side = side,
                    })
                end
            end
        else
            c:Trace("m6-segment-cancelled", { side = side, segment = segment, reason = "seam-broken" })
        end
    end
end
function M.edge(c)
    if not M.valid(c) then
        return
    end
    local s = c.m6
    if s.consumed then
        return
    end
    s.consumed = true
    local p = pos(s.target)
    local dx, dz = p.x - s.origin.x, p.z - s.origin.z
    local f, l = dx * s.aim.dx + dz * s.aim.dz, -dx * s.aim.dz + dz * s.aim.dx
    local intact = s.planted and not s.broken[-1] and not s.broken[1] and alive(s.nodes[-1]) and alive(s.nodes[1])
    if not intact then
        M.recover(c, "broken-clamp-resource")
        return
    end
    if f < 2 or f > 10.5 or math.abs(l) > 2 then
        M.recover(c, "original-target-left-front")
        return
    end
    c:Trace("m6-edge-E05", {
        seq = s.seq,
        forward = f,
        lateral = l,
        target = s.target.GUID,
        resources = { s.nodes[-1].GUID, s.nodes[1].GUID },
        consumed_once = true,
    })
    M.clear(c)
    c.logic.state = "chase"
    c.logic.branch = "chase"
    c:Face(c.logic.aim)
    P.go(c, "chase")
end
function M.install(e)
    local function c(inst)
        return inst.components.ascension_deer_prototype
    end
    e.AddStategraphState(
        "deerclops",
        e.State({
            name = "asc_deer_m6",
            tags = { "busy", "attack", "longattack" },
            onenter = function(inst)
                P.stop(inst)
                inst.AnimState:PlayAnimation("asc_deer_m6")
                inst.sg:SetTimeout(3.1)
                c(inst):Trace(
                    "animation",
                    { clip = "asc_deer_m6", length = inst.AnimState:GetCurrentAnimationLength() }
                )
                M.preview(c(inst))
            end,
            timeline = {
                e.TimeEvent(0.6, function(inst)
                    M.plant(c(inst))
                end),
                e.TimeEvent(1.5, function(inst)
                    M.pulse(c(inst), 1)
                end),
                e.TimeEvent(1.9, function(inst)
                    M.pulse(c(inst), 2)
                end),
            },
            events = {
                e.EventHandler("animover", function(inst)
                    if inst.AnimState:AnimDone() then
                        M.edge(c(inst))
                    end
                end),
            },
            onupdate = function(inst)
                P.stop(inst)
                M.valid(c(inst))
            end,
            ontimeout = function(inst)
                M.recover(c(inst), "animation-timeout")
            end,
            onexit = function(inst)
                P.stop(inst)
                if not c(inst).internal then
                    c(inst):StateTakenOver()
                end
            end,
        })
    )
end
return M
