-- Shared M2 attack. E22 real shoulder and E31 guard admission stay separate.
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
local function mobile(p)
    return p.sg
        and not p.sg:HasStateTag("busy")
        and not p.sg:HasStateTag("hit")
        and not p.sg:HasStateTag("frozen")
        and not p.sg:HasStateTag("sleeping")
        and not p.sg:HasStateTag("knockout")
end
function M.clear(c)
    c.e22_contact = nil
    c.e22_claim = nil
    for _, key in ipairs({ "sweep", "sweep_arc" }) do
        c:ClearCue(key)
    end
end
function M.contact(c, v, accepted)
    if accepted and v == c.target and not c.e22_contact then
        c.e22_contact = { cast = c.seq, target = v.GUID, at = G.GetTime(), spent = false }
        c:Trace("e22-contact", { target = v.GUID, token_cast = c.seq })
    end
end
function M.eligible(c)
    local t = c.target
    local token = c.e22_contact
    if
        not token
        or token.spent
        or token.cast ~= c.seq
        or not alive(t)
        or token.target ~= t.GUID
        or c.inst.components.combat.target ~= t
    then
        return false, "identity-or-contact"
    end
    local o, q = pos(c.inst), pos(t)
    local d = Geo.distance(o, q)
    if d > 4 or math.abs(Geo.wrap(Geo.angle(o, q) - c.step_axis)) > PI / 3 then
        return false, "not-near-front"
    end
    -- The ordinary radial retreat is measured now,
    -- never manufactured by moving the player or deleting an obstruction.
    local axis = Geo.angle(o, q)
    local escape = Geo.xy(o, axis, 7.2)
    local clear = c:ClearLeg(q, escape, 0.65)
    if not clear then
        return false, "no-normal-retreat"
    end
    return true
end
function M.endstep(c)
    local ok, why = M.eligible(c)
    if not ok then
        c:Trace("e22-decision", { allowed = false, reason = why })
        c:Recover(1.5, "E22-refused:" .. why)
        return
    end
    -- Claim once, preserve the real identity while waiting for native hit end.
    c.e22_claim = c.e22_contact
    c.e22_contact = nil
    c.e22_wait_at = G.GetTime()
    c:ClearCue("shoulder")
    c:Go("m2_wait")
end
function M.wait(c, t)
    local token = c.e22_claim
    local p = c.target
    if
        not token
        or token.cast ~= c.seq
        or token.spent
        or not alive(p)
        or p.GUID ~= token.target
        or c.inst.components.combat.target ~= p
    then
        c:Recover(1.5, "E22-target-invalid")
        return
    end
    if t >= 0.8 then
        c:Trace("e22-decision", { allowed = false, reason = "native-control-timeout" })
        c:Recover(1.5, "E22-control-timeout")
        return
    end
    if not mobile(p) then
        return
    end
    -- Re-evaluate identity/position/route at actual admission after native hit.
    c.e22_contact = token
    local ok, why = M.eligible(c)
    c.e22_contact = nil
    if not ok then
        c:Trace("e22-decision", { allowed = false, reason = why })
        c:Recover(1.5, "E22-refused:" .. why)
        return
    end
    token.spent = true
    c.sweep_entry = "E22"
    c.sweep_origin = pos(c.inst)
    c.sweep_axis = Geo.angle(c.sweep_origin, pos(p))
    c.sweep_start_axis = c.sweep_axis
    c.sweep_locked = false
    c.sweep_previous = 0
    c.hits.sweep = {}
    c:Trace("e22-decision", {
        allowed = true,
        token_cast = token.cast,
        target = p.GUID,
        waited = G.GetTime() - c.e22_wait_at,
        player_state = p.sg.currentstate.name,
        axis = c.sweep_axis,
    })
    c:Go("m2_pre")
end
function M.cue(c, key, clip)
    if clip == "warning" then
        return true
    end -- body-only preparation, no outline
    local v = G.SpawnPrefab("asc_mino_g2_sweep_fx")
    if not v then
        return false
    end
    c.cues[key] = v
    v.Transform:SetPosition(c.sweep_origin.x, 0.025, c.sweep_origin.z)
    v.Transform:SetRotation(-c.sweep_axis * 180 / PI)
    return true
end
function M.pre(c, t, dt)
    if not alive(c.target) or c.inst.components.combat.target ~= c.target then
        c:Recover(1.8, "M2-target-invalid-before")
        return
    end
    if t < 0.9 and c.sweep_entry ~= "E31" then
        local desired = Geo.angle(c.sweep_origin, pos(c.target))
        desired = c.sweep_start_axis + math.max(-PI / 3, math.min(PI / 3, Geo.wrap(desired - c.sweep_start_axis)))
        c.sweep_axis = c.sweep_axis + math.max(-PI / 2 * dt, math.min(PI / 2 * dt, Geo.wrap(desired - c.sweep_axis)))
    elseif t >= 0.9 and not c.sweep_locked then
        c.sweep_locked = true
        c:Trace("m2-lock", { axis = c.sweep_axis, elapsed = t })
        if c.sweep_entry == "E31" then
            require("ascension.bosses.minotaur.shell_guard").clear(c, "M2-axis-locked")
        end
    end
    c.inst.Transform:SetRotation(-c.sweep_axis * 180 / PI)
    local cue = c.cues.sweep
    if cue and cue:IsValid() then
        cue.Transform:SetRotation(-c.sweep_axis * 180 / PI)
    end
end
function M.begin(c)
    if not c.sweep_locked or not alive(c.target) then
        c:Recover(1.8, "M2-uncommitted")
        return
    end
    c:ClearCue("sweep")
    c.sweep_previous = 0
    if not M.cue(c, "sweep_arc", "arc") then
        c:Recover(1.8, "M2-arc-missing")
        return
    end
    local wave = c.cues.sweep_arc
    if not wave:StartWave(c.inst, c.seq, c.sweep_origin, c.sweep_axis - PI / 3) then
        c:Recover(1.8, "M2-wave-missing")
        return
    end
    local ids = {}
    for _, part in ipairs(wave._parts) do
        ids[#ids + 1] = { guid = part.GUID, prefab = part.prefab, cast = part._m2_cast, radius = part._radius }
    end
    c:Trace("m2-visual", { parts = ids, art = "grey-low-stone+loose-debris", damage_owner = "controller-only" })
    c:Trace("m2-release", { axis = c.sweep_axis, duration = 14 / 30, radius = 6, raw_scale = 1.8 })
    c:Go("m2_sweep")
end
function M.intersects(o, p, r, axis, lo, hi)
    local d = Geo.distance(o, p)
    if d - r > 6 or d + r < 1.4 then
        return false
    end
    local a = Geo.wrap(Geo.angle(o, p) - axis)
    local margin = d > r and math.asin(r / d) or PI
    return a + margin >= lo and a - margin <= hi
end
function M.tick(c, t)
    if not alive(c.target) or c.inst.components.combat.target ~= c.target then
        c:Recover(1.8, "M2-target-invalid-after")
        return
    end
    local u = math.min(1, t / (14 / 30))
    local previous = c.sweep_previous
    c.sweep_previous = u
    local lo = -PI / 3 + 2 * PI / 3 * previous
    local hi = -PI / 3 + 2 * PI / 3 * u
    c.inst.Transform:SetRotation(-(c.sweep_axis + (u - 0.5) * PI / 6) * 180 / PI)
    local visual_count = 0
    local cue = c.cues.sweep_arc
    if cue and cue:IsValid() then
        cue.Transform:SetRotation(-(c.sweep_axis - PI / 3 + 2 * PI / 3 * u) * 180 / PI)
        visual_count = cue:AdvanceWave(c.sweep_origin, c.sweep_axis + hi, c.sweep_axis + lo)
    end
    for _, v in
        ipairs(
            G.TheSim:FindEntities(c.sweep_origin.x, 0, c.sweep_origin.z, 7, { "player" }, { "playerghost", "INLIMBO" })
        )
    do
        if M.intersects(c.sweep_origin, pos(v), v.Physics:GetRadius(), c.sweep_axis, lo, hi) then
            c:Damage(v, "sweep", 1.8)
        end
    end
    c:Trace("m2-slice", {
        progress = u,
        lo = lo,
        hi = hi,
        axis = c.sweep_axis,
        visual_count = visual_count,
        visual_axis = c.sweep_axis + (lo + hi) * 0.5,
    })
end
function M.finish(c)
    M.tick(c, 14 / 30)
    if not c.active or c.inst.sg.currentstate.name ~= "asc_mino_g2_m2_sweep" then
        return
    end
    c:ClearCue("sweep_arc")
    c:Trace("m2-sweep-end", { hit = c.hits.sweep[c.target.GUID] == true })
    c:Recover(1.8, "M2-complete")
end
return M
