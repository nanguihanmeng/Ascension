local G = rawget(_G, "GLOBAL") or _G
local P = require("ascension.bosses.deerclops.presentation")
local FinalVisual = require("ascension.bosses.deerclops.m7_final_visual")
local M = { R = 36, eye = 4.8, cooldown = 90, threshold = 0.70 }
local function live(e)
    return e
        and e:IsValid()
        and e.components.health
        and not e.components.health:IsDead()
        and not e:HasTag("playerghost")
end
local function pos(e)
    local x, _, z = e.Transform:GetWorldPosition()
    return { x = x, z = z }
end
local function dist(a, b)
    return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2)
end
local function localpoint(s, f, l)
    return { x = s.o.x + s.a.dx * f - s.a.dz * l, z = s.o.z + s.a.dz * f + s.a.dx * l }
end
function M.contains(g, p)
    if g.kind == "disk" then
        return dist(g, p) <= g.r
    end
    if g.kind == "annulus" then
        local r = dist(g, p)
        return r > g.inner and r <= g.r
    end
    local dx, dz = p.x - g.x, p.z - g.z
    return math.abs(dx * g.dx + dz * g.dz) <= 12 and math.abs(-dx * g.dz + dz * g.dx) <= 1.2
end
local function fx(c, key, p, scale)
    local s = c.m7
    if not s then
        return
    end
    local e = G.SpawnPrefab("asc_deer_m7_" .. key)
    if e then
        e.Transform:SetPosition(p.x, 0, p.z)
        e.Transform:SetScale(scale or 1, scale or 1, scale or 1)
        e._asc_deer_m7_owner = c.inst.GUID
        e._asc_deer_m7_cast = s.seq
        e._asc_deer_m7_phase = s.phase
        s.fx[#s.fx + 1] = e
    end
end
local function clearfx(s)
    for _, e in ipairs(s.fx) do
        if e:IsValid() then
            e:Remove()
        end
    end
    s.fx = {}
end
function M.clear(c, reason)
    local s = c.m7
    if not s then
        return
    end
    clearfx(s)
    c.m7 = nil
    P.stop(c.inst)
    c:Trace("m7-clear", { reason = reason or "abort", cast = s.seq, phase = s.phase, resources = 0 })
end
local function line(c, g, released)
    for i = -12, 12, 1.2 do
        local p = { x = g.x + g.dx * i, z = g.z + g.dz * i }
        fx(c, released and "spike" or "crack", p, released and 1.1 or 0.65)
    end
end
local function circle(c, p, r, key, scale, n)
    for i = 0, n - 1 do
        local a = i / n * 2 * math.pi
        fx(c, key, { x = p.x + math.cos(a) * r, z = p.z + math.sin(a) * r }, scale)
    end
end
local function sound(c, key)
    local s = c.inst.sounds and c.inst.sounds[key]
    if s and c.inst.SoundEmitter then
        c.inst.SoundEmitter:PlaySound(s)
    end
end
function M.damage(c, t, id, raw)
    local s = c.m7
    if not s or not live(t) or not live(c.inst) then
        return false
    end
    local k = id .. ":" .. t.GUID
    if s.hits[k] then
        return false
    end
    s.hits[k] = true
    local inv = t.components.inventory
    local function gear(slot)
        local e = inv and inv:GetEquippedItem(slot)
        return e
                and {
                    prefab = e.prefab,
                    condition = e.components.armor and e.components.armor.condition,
                    shield = e:HasTag("forcefield"),
                }
            or nil
    end
    local before = t.components.health.currenthealth
    local b, h = gear(G.EQUIPSLOTS.BODY), gear(G.EQUIPSLOTS.HEAD)
    t.components.combat:GetAttacked(c.inst, raw)
    c:Trace("m7-damage", {
        pulse = id,
        raw = raw,
        target = t.GUID,
        hp_before = before,
        hp_after = t.components.health.currenthealth,
        amount = before - t.components.health.currenthealth,
        body_before = b,
        head_before = h,
        body_after = gear(G.EQUIPSLOTS.BODY),
        head_after = gear(G.EQUIPSLOTS.HEAD),
        dead = t.components.health:IsDead(),
        cast = s.seq,
    })
    return true
end
local function hit(c, id, g, raw)
    local s = c.m7
    if not s then
        return
    end
    c:Trace("m7-release", { pulse = id, geometry = g, raw = raw, phase = s.phase, cast = s.seq })
    local targets = G.TheSim:FindEntities(s.o.x, 0, s.o.z, 50, { "player" }, { "INLIMBO", "playerghost" })
    for _, t in ipairs(targets) do
        if live(t) and M.contains(g, pos(t)) and t.components.combat and t.components.combat:CanBeAttacked(c.inst) then
            M.damage(c, t, id, raw)
        end
    end
    sound(c, "swipe")
end
local function stage(c, phase, name)
    local s = c.m7
    clearfx(s)
    s.phase = phase
    c.internal = true
    c.inst.sg:GoToState("asc_deer_m7_" .. name)
    c.internal = false
    c:Trace("m7-phase", { phase = phase, cast = s.seq, origin = s.o, axis = s.a, elapsed = G.GetTime() - s.started })
end
function M.eligible(c)
    if c.m7_enabled == false or c.disabled or c.m7 or not live(c.inst) or c.inst:IsAsleep() then
        return false
    end
    if c.logic.state ~= "idle" or G.GetTime() < c.logic.next_at or G.GetTime() < (c.m7_next or 0) then
        return false
    end
    local sg = c.inst.sg
    if not sg:HasStateTag("idle") or sg:HasStateTag("busy") then
        return false
    end
    local t = c:Target()
    return t and c.inst.components.health:GetPercent() <= M.threshold and dist(pos(c.inst), pos(t)) <= 18
end
function M.start(c)
    if not M.eligible(c) then
        return false
    end
    if c.m7_enabled == false or c.m7 or not live(c.inst) then
        return false
    end
    local t = c:Target()
    if not t then
        return false
    end
    local o, q = pos(c.inst), pos(t)
    local d = math.max(0.01, dist(o, q))
    c.m7_seq = (c.m7_seq or 0) + 1
    c.target = t
    c:Reserve()
    c.logic.state = "m7"
    c.logic.pending = {}
    c.m7 = {
        seq = c.m7_seq,
        started = G.GetTime(),
        o = o,
        a = { dx = (q.x - o.x) / d, dz = (q.z - o.z) / d },
        target = t,
        fx = {},
        hits = {},
        done = {},
        phase = 1,
    }
    c.m7_next = G.GetTime() + M.cooldown
    c:Trace("m7-begin", {
        reason = "natural",
        cast = c.m7_seq,
        origin = o,
        target = t.GUID,
        hp_percent = c.inst.components.health:GetPercent(),
        ordinary_next_at = c.logic.next_at,
    })
    stage(c, 1, "load")
    sound(c, "taunt")
    return true
end
function M.tick(c)
    local s = c.m7
    if not s then
        return false
    end
    if not live(s.target) then
        c:Abort("m7-original-target-invalid", false, true)
        return true
    end
    local dt = G.GetTime() - s.started
    local function once(key, at, fn)
        if dt >= at and not s.done[key] then
            s.done[key] = true
            fn()
        end
    end
    local function cross(which)
        return {
            kind = "line",
            x = s.o.x,
            z = s.o.z,
            dx = which == 1 and s.a.dx or -s.a.dz,
            dz = which == 1 and s.a.dz or s.a.dx,
        }
    end
    once("linewarn1", 0, function()
        line(c, cross(1), false)
        fx(c, "charge", s.o, 1.4)
    end)
    once("linewarn2", 1.4, function()
        line(c, cross(2), false)
    end)
    once("line1", 2.2, function()
        line(c, cross(1), true)
        hit(c, "p1-a", cross(1), 320)
    end)
    once("line2", 3.2, function()
        line(c, cross(2), true)
        hit(c, "p1-b", cross(2), 320)
    end)
    once("phase2", 4, function()
        stage(c, 2, "hail")
    end)
    for i, at in ipairs({ 4, 5.8, 7.6 }) do
        once("lock" .. i, at, function()
            local q = pos(s.target)
            s["landing" .. i] = { kind = "disk", x = q.x, z = q.z, r = 3.2 }
            circle(c, q, 2.7, "ring", 0.6, 8)
            fx(c, "charge", q, 1.7)
            c:Trace(
                "m7-landing-lock",
                { index = i, position = q, radius = 3.2, release_at = s.started + at + 1.2, cast = s.seq }
            )
        end)
        once("fall" .. i, at + 1.2, function()
            local g = s["landing" .. i]
            circle(c, g, 2, "spike", 1.4, 9)
            fx(c, "burst", g, 2.2)
            fx(c, "debris", g, 2)
            hit(c, "p2-" .. i, g, 400)
        end)
    end
    once("phase3", 10, function()
        stage(c, 3, "collapse")
        circle(c, s.o, M.eye, "frost", 0.65, 20)
        fx(c, "charge", s.o, 2)
        FinalVisual.warn(c)
        c:Trace("m7-eye-open", { origin = s.o, inner = M.eye, outer = M.R })
    end)
    for i, at in ipairs({ 12, 17.5 }) do
        once("final" .. i, at, function()
            FinalVisual.strike(c, i)
            circle(c, s.o, 5.2, "frost", 0.65, 18)
            hit(c, "p3-" .. i, { kind = "annulus", x = s.o.x, z = s.o.z, inner = M.eye, r = M.R }, 14000)
        end)
    end
    once("recover", 18, function()
        stage(c, 4, "recover")
        c:Trace("m7-recovery-open", { duration = 8, cast = s.seq })
        s.recovery_at = G.GetTime()
    end)
    once("finish", 26, function()
        local elapsed = G.GetTime() - s.recovery_at
        M.clear(c, "normal-complete")
        c.logic.state = "idle"
        c.logic.next_at = G.GetTime() + 8
        c:Release()
        c.internal = true
        c.inst.sg:GoToState("idle")
        c.internal = false
        c:Trace("m7-finish", { recovery_duration = elapsed, next_at = c.logic.next_at })
    end)
    return true
end
function M.install(e)
    for _, name in ipairs({ "load", "hail", "collapse", "recover" }) do
        local selected = name
        e.AddStategraphState(
            "deerclops",
            e.State({
                name = "asc_deer_m7_" .. selected,
                tags = { "busy", selected == "recover" and "stunned" or "attack" },
                onenter = function(inst)
                    P.stop(inst)
                    inst.AnimState:PlayAnimation("asc_deer_m7_" .. selected, true)
                    local c = inst.components.ascension_deer_prototype
                    if inst.AnimState:GetCurrentAnimationLength() <= 0 then
                        c:Abort("m7-missing-animation", false, true)
                    end
                end,
                onupdate = function(inst)
                    P.stop(inst)
                end,
                onexit = function(inst)
                    local c = inst.components.ascension_deer_prototype
                    if c and not c.internal then
                        c:StateTakenOver()
                    end
                end,
            })
        )
    end
end
return M
