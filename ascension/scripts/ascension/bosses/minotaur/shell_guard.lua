-- C3 only. Per-Boss native combat condition; no global GetAttacked replacement.
local G = rawget(_G, "GLOBAL") or _G
local Geo = require("ascension.bosses.minotaur.geometry")
local M = {}
local PI = math.pi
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
        and not e:HasTag("notarget")
end
local function melee(i, a, w)
    return alive(a)
        and a:HasTag("player")
        and a.components.combat
        and a.sg
        and a.sg:HasStateTag("attack")
        and not (a.components.projectile or a.components.complexprojectile)
        and (not w or (w.components.weapon and not w.components.projectile and not w.components.complexprojectile and not w.components.weapon.projectile))
        and Geo.distance(pos(i), pos(a)) <= 4.5
end
local function front(c, a)
    return math.abs(Geo.wrap(Geo.angle(pos(c.inst), pos(a)) - c.guard.axis)) <= PI / 3
end
function M.clear(c, reason)
    if c.guard and c.guard.lease then
        c.guard.lease = false
        c:Trace("m5-unprotect", { reason = reason or "clear", token_cast = c.guard.cast })
    end
    c.e31_token = nil
end
function M.live(c)
    local g = c.guard
    return c.active
        and g
        and g.cast == c.seq
        and g.lease
        and not g.broken
        and G.GetTime() >= g.protect_at
        and G.GetTime() < g.expires
        and alive(c.inst)
        and (
            c.inst.sg.currentstate.name == "asc_mino_g2_m5_pre"
            or c.inst.sg.currentstate.name == "asc_mino_g2_m5_hold"
            or (c.sweep_entry == "E31" and c.inst.sg.currentstate.name == "asc_mino_g2_m2_pre")
        )
end
function M.eligible(c)
    local i = c.inst
    local t = i.components.combat.target
    if not alive(t) or not t:HasTag("player") then
        return false
    end
    local d = Geo.distance(pos(i), pos(t))
    local axis = -i.Transform:GetRotation() * PI / 180
    if d < 2.3 or d > 4.5 or math.abs(Geo.wrap(Geo.angle(pos(i), pos(t)) - axis)) > PI / 3 then
        return false
    end
    local n = 0
    for _, r in ipairs(c.melee_history or {}) do
        if r.target == t.GUID and G.GetTime() - r.at <= 3 then
            n = n + 1
        end
    end
    return n >= 2
end
function M.start(c)
    local i = c.inst
    c.seq = c.seq + 1
    c.active = true
    c.target = i.components.combat.target
    c.origin = pos(i)
    c.axis = Geo.angle(c.origin, pos(c.target))
    c.cues = {}
    c.hits = { sweep = {} }
    c.committed = true
    c.ready_at = G.GetTime() + 18
    c.last_root = "C3"
    c.e22_contact = nil
    c.e22_claim = nil
    c.e31_token = nil
    c.sweep_entry = nil
    c.m5_pending = nil
    c.guard = {
        cast = c.seq,
        target = c.target.GUID,
        axis = c.axis,
        started = G.GetTime(),
        protect_at = G.GetTime() + 0.9,
        expires = G.GetTime() + 2.8,
        lease = true,
        broken = false,
        pressure = 0,
    }
    i.Transform:SetRotation(-c.axis * 180 / PI)
    c:Trace("begin", {
        root = "C3",
        source = "native-brain-idle",
        target = c.target.GUID,
        x = c.origin.x,
        z = c.origin.z,
        axis = c.axis,
    })
    c:Trace("m5-lease", {
        axis = c.axis,
        protect_at = c.guard.protect_at,
        expires = c.guard.expires,
        target = c.target.GUID,
        multiplier = 0.25,
    })
    c:Go("m5_pre")
    return true
end
function M.tick(c)
    if not c.active or not c.guard or c.guard.cast ~= c.seq then
        return
    end
    if not alive(c.target) or c.inst.components.combat.target ~= c.target then
        M.clear(c, "target-invalid")
        c:Recover(0.8, "M5-target-invalid")
        return
    end
    c.inst.Transform:SetRotation(-c.guard.axis * 180 / PI)
    if G.GetTime() >= c.guard.expires then
        M.clear(c, "expiry")
    end
end
function M.endhold(c)
    if
        not c.active
        or not c.guard
        or c.guard.cast ~= c.seq
        or c.e31_token
        or c.inst.sg.currentstate.name ~= "asc_mino_g2_m5_hold"
    then
        return
    end
    local g = c.guard
    local t = c.target
    local reason
    if g.broken then
        reason = "broken"
    elseif not alive(t) or c.inst.components.combat.target ~= t or t.GUID ~= g.target then
        reason = "target-invalid"
    elseif g.pressure < 1 then
        reason = "no-current-pressure"
    elseif G.GetTime() >= g.expires then
        reason = "expired"
    elseif Geo.distance(pos(c.inst), pos(t)) > 4 or not front(c, t) then
        reason = "left-front"
    elseif not c:ClearLeg(pos(t), Geo.xy(pos(c.inst), g.axis, 7.2), 0.65) then
        reason = "retreat-blocked"
    end
    if reason then
        c:Trace("e31-decision", { allowed = false, reason = reason, pressure = g.pressure })
        M.clear(c, reason)
        c:Recover(0.8, "E31-refused:" .. reason)
        return
    end
    local token = { cast = c.seq, target = t.GUID, axis = g.axis, pressure = g.pressure, spent = true }
    c.e31_token = token
    c.sweep_entry = "E31"
    c.sweep_origin = pos(c.inst)
    c.sweep_axis = token.axis
    c.sweep_start_axis = token.axis
    c.sweep_locked = false
    c.sweep_previous = 0
    c.hits.sweep = {}
    c:Trace("e31-decision", {
        allowed = true,
        token_cast = token.cast,
        target = token.target,
        pressure = token.pressure,
        axis = token.axis,
        consumed = true,
    })
    c:Go("m2_pre")
end
function M.state(c, name)
    local pending = c.m5_pending
    if not pending then
        return
    end
    if pending.cast ~= c.seq or not alive(c.inst) or G.GetTime() > pending.expires then
        c.m5_pending = nil
        return
    end
    if name == "hit" then
        pending.saw_hit = true
    elseif name == "idle" then
        -- Original hit animover has returned naturally. No native state is cut.
        c.m5_pending = nil
        if
            not pending.saw_hit
            or c.inst.sg.currentstate.name ~= "idle"
            or c.inst.components.timer:TimerExists("stunned")
            or c.inst.components.timer:TimerExists("endstun")
        then
            return
        end
        c.active = true
        c:Trace("m5-break-reward", { seconds = 2, native_hit_observed = true })
        c:Recover(2, "M5-side-break")
    elseif name ~= "asc_mino_g2_m5_pre" and name ~= "asc_mino_g2_m5_hold" then
        c.m5_pending = nil
    end
end
function M.attach(c)
    local combat = c.inst.components.combat
    assert(combat.AddConditionExternalDamageTakenMultiplier, "native conditional damage API absent")
    combat:AddConditionExternalDamageTakenMultiplier(function(i, a, w)
        if M.live(c) and melee(i, a, w) and front(c, a) then
            return 0.25
        end
        return 1
    end)
    c.inst:ListenForEvent("attacked", function(_, d)
        if not d or (d.damageresolved or 0) <= 0 or not melee(c.inst, d.attacker, d.weapon) then
            return
        end
        local recent = {}
        for _, r in ipairs(c.melee_history or {}) do
            if G.GetTime() - r.at <= 3 then
                recent[#recent + 1] = r
            end
        end
        recent[#recent + 1] = { at = G.GetTime(), target = d.attacker.GUID }
        c.melee_history = recent
        if not M.live(c) then
            return
        end
        local g = c.guard
        local protected = front(c, d.attacker)
        if protected then
            if d.attacker == c.target and d.attacker.GUID == g.target then
                g.pressure = g.pressure + 1
            end
            c:Trace("m5-block", {
                attacker = d.attacker.GUID,
                pressure = g.pressure,
                raw = d.original_damage,
                resolved = d.damageresolved,
                axis = g.axis,
            })
            if
                c.inst.sg.currentstate.name == "asc_mino_g2_m5_pre"
                or c.inst.sg.currentstate.name == "asc_mino_g2_m5_hold"
            then
                c.inst.AnimState:PlayAnimation("asc_mino_g2_m5_block")
                c.inst.AnimState:PushAnimation("asc_mino_g2_m5_hold", true)
                c.inst.SoundEmitter:PlaySound("ancientguardian_rework/minotaur2/scuff")
            end
        elseif
            d.attacker == c.target
            and d.attacker.GUID == g.target
            and c.inst.sg.currentstate.name ~= "asc_mino_g2_m2_pre"
        then
            g.broken = true
            M.clear(c, "side-break")
            c.m5_pending = { cast = c.seq, expires = G.GetTime() + 4, saw_hit = false }
            c.inst.sg:AddStateTag("caninterrupt")
            c:Trace(
                "m5-break",
                { attacker = d.attacker.GUID, raw = d.original_damage, resolved = d.damageresolved, axis = g.axis }
            )
        end
    end)
end
return M
