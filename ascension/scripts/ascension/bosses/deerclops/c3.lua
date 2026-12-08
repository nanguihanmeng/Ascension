local G = rawget(_G, "GLOBAL") or _G
local Logic = require("ascension.bosses.deerclops.logic")
local P = require("ascension.bosses.deerclops.presentation")
local M = {}
local Balance = require("ascension.bosses.deerclops.balance")
local function pos(e)
    local x, _, z = e.Transform:GetWorldPosition()
    return { x = x, z = z }
end
local function live(e)
    return e
        and e:IsValid()
        and e.components.health
        and not e.components.health:IsDead()
        and not e:HasTag("playerghost")
end
local function direction(a, side, degrees)
    local r = side * degrees * math.pi / 180
    return { dx = a.dx * math.cos(r) - a.dz * math.sin(r), dz = a.dx * math.sin(r) + a.dz * math.cos(r) }
end
function M.geometry(o, a, side, m5)
    local d = direction(a, side, 40)
    return {
        kind = "sector",
        x = o.x,
        z = o.z,
        dx = d.dx,
        dz = d.dz,
        inner = 0.5,
        outer = 3.6,
        halfangle = m5 and 36 or 48,
        c3 = m5 and "elbow" or "step",
    }
end
function M.eligible(c, o, t)
    if c.last_chain == "C3" then
        return false
    end
    local angle = -c.inst.Transform:GetRotation() * math.pi / 180
    local a = { dx = math.cos(angle), dz = math.sin(angle) }
    local dx, dz = t.x - o.x, t.z - o.z
    local d = math.sqrt(dx * dx + dz * dz)
    local forward, lateral = dx * a.dx + dz * a.dz, -dx * a.dz + dz * a.dx
    if d < 2.5 or d > 6.5 or forward < d * 0.45 then
        return false
    end
    -- Native taunt/FaceEntity faces the target before returning idle. A
    -- frontal target is still a legal intercept: choose one visible shoulder
    -- once, then commit the body35deg away from the sampled target ray.
    local side = math.abs(lateral) >= d * 0.15 and (lateral >= 0 and 1 or -1) or 1
    return direction({ dx = dx / d, dz = dz / d }, -side, 35), side
end
local function route(inst, o, d)
    for i = 0, 12 do
        local x, z = o.x + d.dx * 2.4 * i / 12, o.z + d.dz * 2.4 * i / 12
        if not G.TheWorld.Map:IsPassableAtPoint(x, 0, z) or G.TheWorld.Map:IsPointNearHole(G.Vector3(x, 0, z)) then
            return false
        end
        for _, v in
            ipairs(G.TheSim:FindEntities(x, 0, z, 4, nil, { "INLIMBO", "FX", "player", "_inventoryitem", "DECOR" }))
        do
            if v ~= inst and v.Physics and v.Physics:IsActive() and v.Physics:GetRadius() > 0.05 then
                local q = pos(v)
                local radius = inst.Physics:GetRadius() + v.Physics:GetRadius() + 0.1
                if (q.x - x) ^ 2 + (q.z - z) ^ 2 < radius * radius then
                    local reason = {
                        reason = "blocked-solid",
                        prefab = v.prefab,
                        guid = v.GUID,
                        x = q.x,
                        z = q.z,
                        radius = radius,
                    }
                    return false, reason
                end
            end
        end
    end
    return true
end
function M.start(c, o, a, side)
    local d = direction(a, side, 45)
    c.c3 = {
        seq = c.logic.seq,
        origin = o,
        aim = a,
        side = side,
        travel = d,
        endpoint = { x = o.x + d.dx * 2.4, z = o.z + d.dz * 2.4 },
        hit = {},
        resources = {},
    }
    c.logic.state = "c3"
    c.last_chain = "C3"
    c.logic.aim = a
    c:Face(a)
    c:Trace(
        "c3-commit",
        { chain = "C3", side = side, origin = o, endpoint = c.c3.endpoint, aim = a, seq = c.logic.seq }
    )
    M.warn(c, false)
    P.go(c, "step")
end
function M.clear(c)
    if c.c3 then
        P.clear(c.c3.resources)
        c.c3.resources = {}
        P.stop(c.inst)
        c:Trace("c3-production-clean", { seq = c.c3.seq, remaining = 0 })
        c.c3 = nil
    end
end
function M.warn(c, m5)
    local s = c.c3
    if not s then
        return
    end
    P.clear(s.resources)
    s.resources = {}
    local g = M.geometry(m5 and pos(c.inst) or s.endpoint, s.aim, s.side, m5)
    local e = G.SpawnPrefab("asc_deer_c3_warning")
    e.Transform:SetPosition(g.x, 0, g.z)
    e.Transform:SetRotation(-math.atan2(g.dz, g.dx) * 180 / math.pi)
    e.AnimState:PlayAnimation("asc_deer_c3_ground_" .. g.c3, true)
    s.resources[1] = e
    c:Trace("c3-warning", { skill = m5 and "M5" or "M4", geometry = g })
end
function M.valid(c)
    if not c.c3 or c.c3.seq ~= c.logic.seq then
        return false
    end
    if not live(c.target) then
        c:Trace("c3-edge-reject", { reason = "original-target-invalid" })
        M.recover(c)
        return false
    end
    return true
end
function M.move(c)
    if not M.valid(c) then
        return
    end
    local s = c.c3
    local ok, reason = route(c.inst, s.origin, s.travel)
    if not ok then
        c:Trace("c3-edge-reject", reason or { reason = "blocked-ground" })
        M.recover(c)
        return
    end
    s.moving = true
    s.started = G.GetTime()
    local scale = c.inst.Transform:GetScale()
    s.motor = 4 / (math.sqrt(2) * scale)
    c.inst.Physics:SetMotorVelOverride(s.motor, 0, s.side * s.motor)
    c:Trace("c3-step-move", { speed = 4, body_scale = scale, motor = s.motor })
end
function M.update(c)
    if not M.valid(c) then
        return
    end
    local s = c.c3
    if s.moving then
        -- Locomotor's ordinary idle update can zero a one-shot motor request.
        -- Keep only this bounded owned step's velocity alive every SG frame.
        c.inst.Physics:SetMotorVelOverride(s.motor, 0, s.side * s.motor)
        local q = pos(c.inst)
        local elapsed = G.GetTime() - s.started
        if elapsed > 0.15 then
            local along = (q.x - s.origin.x) * s.travel.dx + (q.z - s.origin.z) * s.travel.dz
            local lateral = -(q.x - s.origin.x) * s.travel.dz + (q.z - s.origin.z) * s.travel.dx
            if math.abs(lateral) > 0.3 or along < elapsed * 4 - 0.65 then
                c:Trace("c3-edge-reject", {
                    reason = math.abs(lateral) > 0.3 and "off-route-motion" or "physical-obstruction",
                    along = along,
                    lateral = lateral,
                })
                M.recover(c)
            end
        end
    end
end
function M.strike(c, m5)
    if not M.valid(c) then
        return
    end
    local s = c.c3
    local key = m5 and "M5" or "M4"
    if s.hit[key] then
        return
    end
    s.hit[key] = true
    local g = M.geometry(pos(c.inst), s.aim, s.side, m5)
    local e = G.SpawnPrefab("asc_deer_c3_release")
    e.Transform:SetPosition(g.x, 0, g.z)
    e.Transform:SetRotation(-math.atan2(g.dz, g.dx) * 180 / math.pi)
    e.AnimState:PlayAnimation("asc_deer_c3_ground_" .. g.c3, true)
    -- Dedicated FX objects inherit only the vanilla bank/build, no gameplay.
    for i = 0, 6 do
        local r = (i / 6 * 2 - 1) * g.halfangle * math.pi / 180
        local d = { dx = g.dx * math.cos(r) - g.dz * math.sin(r), dz = g.dx * math.sin(r) + g.dz * math.cos(r) }
        local fx = G.SpawnPrefab("asc_deer_c3_ice")
        fx.Transform:SetPosition(g.x + d.dx * 2.8, 0, g.z + d.dz * 2.8)
        fx.Transform:SetScale(m5 and 0.65 or 0.8, m5 and 0.65 or 0.8, m5 and 0.65 or 0.8)
    end
    P.clear(s.resources)
    s.resources = {}
    c:Trace("c3-release", { skill = key, seq = s.seq, geometry = g })
    for _, t in ipairs(G.TheSim:FindEntities(g.x, 0, g.z, 4, { "player" }, { "INLIMBO", "playerghost" })) do
        local q = pos(t)
        if live(t) and Logic.contains(g, q.x, q.z) and t.components.combat:CanBeAttacked(c.inst) then
            local before = t.components.health.currenthealth
            local damage = c.inst.components.combat:CalcDamage(t) * (m5 and 1.1 or 0.8) * Balance.ordinary_damage_scale
            t.components.combat:GetAttacked(c.inst, damage)
            c:Trace("c3-damage", {
                skill = key,
                target = t.GUID,
                raw_damage = damage,
                amount = before - t.components.health.currenthealth,
            })
        end
    end
    if c.inst.sounds.swipe then
        c.inst.SoundEmitter:PlaySound(c.inst.sounds.swipe)
    end
end
function M.land(c)
    if not M.valid(c) then
        return
    end
    local s = c.c3
    s.moving = false
    P.stop(c.inst)
    local q = pos(c.inst)
    local error = math.sqrt((q.x - s.endpoint.x) ^ 2 + (q.z - s.endpoint.z) ^ 2)
    c:Trace("c3-foot-down", { actual = q, endpoint = s.endpoint, error = error })
    if error > 0.55 then
        c:Trace("c3-edge-reject", { reason = "landing-not-reached" })
        M.recover(c)
        return
    end
    s.landed = true
    M.strike(c, false)
end
function M.edge(c)
    if not M.valid(c) then
        return
    end
    local s = c.c3
    local q = pos(c.target)
    local g = M.geometry(pos(c.inst), s.aim, s.side, true)
    s.accepted = s.landed and Logic.contains(g, q.x, q.z)
    c:Trace(s.accepted and "c3-edge-E03" or "c3-edge-reject", {
        reason = s.accepted and "landed-and-same-side-near" or "left-selected-claw",
        target_position = q,
        geometry = g,
    })
    if s.accepted then
        M.warn(c, true)
        P.go(c, "elbow")
    else
        M.recover(c)
    end
end
function M.recover(c)
    if not c.c3 then
        return
    end
    M.clear(c)
    c.logic.state = "recovery"
    P.go(c, "c3_recovery")
end
function M.install(e)
    local function controller(inst)
        return inst.components.ascension_deer_prototype
    end
    local function at(f, fn)
        return e.TimeEvent(f / 30, function(inst)
            fn(controller(inst))
        end)
    end
    local function state(name, clip, events, finish, mobile)
        e.AddStategraphState(
            "deerclops",
            e.State({
                name = "asc_deer_" .. name,
                tags = { "busy", "attack", "longattack" },
                onenter = function(inst)
                    P.stop(inst)
                    local c = controller(inst)
                    local side = c.c3 and c.c3.side or c.c3_side or 1
                    c.c3_side = side
                    local selected = clip .. (side == 1 and "_left" or "_right")
                    inst.AnimState:PlayAnimation(selected)
                    local len = inst.AnimState:GetCurrentAnimationLength()
                    c:Trace("animation", { clip = selected, length = len })
                    if len <= 0 then
                        c:Abort("missing-c3-animation", false, true)
                    else
                        inst.sg:SetTimeout(len + 0.4)
                    end
                end,
                timeline = events,
                events = {
                    e.EventHandler("animover", function(inst)
                        if inst.AnimState:AnimDone() then
                            finish(controller(inst))
                        end
                    end),
                },
                onupdate = function(inst)
                    if mobile then
                        M.update(controller(inst))
                    else
                        P.stop(inst)
                    end
                end,
                ontimeout = function(inst)
                    controller(inst):Abort("c3-animation-timeout", false, true)
                end,
                onexit = function(inst)
                    P.stop(inst)
                    local c = controller(inst)
                    if not c.internal then
                        c:StateTakenOver()
                    end
                end,
            })
        )
    end
    state("step", "asc_deer_step", { at(18, M.move), at(36, M.land) }, M.edge, true)
    state("elbow", "asc_deer_elbow", { at(21, function(c)
        M.strike(c, true)
    end) }, M.recover)
    state("c3_recovery", "asc_deer_c3_recover", nil, function(c)
        c:Finish()
    end)
end
return M
