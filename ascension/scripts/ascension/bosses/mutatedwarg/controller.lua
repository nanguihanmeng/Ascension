local G = rawget(_G, "GLOBAL") or _G
local geo = require("ascension.bosses.mutatedwarg.geometry")
local M = {}
local C = {}
C.__index = C
require("ascension.bosses.mutatedwarg.c2").install(C, G, geo)
require("ascension.bosses.mutatedwarg.m7").install(C, G, geo)
local function valid(v)
    return v and v:IsValid()
end
local function alive(v)
    return valid(v) and v.components.health and not v.components.health:IsDead() and not v:HasTag("playerghost")
end
local function pos(v)
    local x, _, z = v.Transform:GetWorldPosition()
    return x, z
end
function C:Trace(e, d)
    d = d or {}
    d.event = e
    d.at = G.GetTime()
    d.cast = self.cast
    d.chain = self.chain or "C1"
    d.phase = self.phase
    d.boss = self.inst.GUID
    self.history[#self.history + 1] = d
    if #self.history > 160 then
        table.remove(self.history, 1)
    end
    print("[ASC_MW] " .. G.json.encode(d))
end
function C:FX(kind, x, z, scale)
    local live = {}
    for _, v in ipairs(self.owned_fx) do
        if valid(v) then
            live[#live + 1] = v
        end
    end
    self.owned_fx = live
    if #live >= (self.chain == "M7" and 240 or 180) then
        return nil
    end
    local v = G.SpawnPrefab("asc_mw_" .. kind)
    if not v then
        return nil
    end
    v.Transform:SetPosition(x, 0, z)
    v.AnimState:SetScale(scale or 1, scale or 1)
    v._asc_mw_owner = self.inst
    v._asc_mw_cast = self.cast
    v._asc_mw_phase = self.phase
    live[#live + 1] = v
    return v
end
function C:ClearHeat()
    for _, h in ipairs(self.heat) do
        if valid(h.entity) then
            h.entity:Remove()
        end
    end
    self.heat = {}
end
function C:ClearFX()
    self:ClearHeat()
    for _, v in ipairs(self.owned_fx) do
        if valid(v) then
            v:Remove()
        end
    end
    self.owned_fx = {}
end
function C:HeatCount()
    local n = 0
    for _, h in ipairs(self.heat) do
        if valid(h.entity) and h.cast == self.cast then
            n = n + 1
        end
    end
    return n
end
function C:Damage(v, physical, planar, token)
    if not alive(v) or v == self.inst or not v.components.combat or v:HasTag("lunar_aligned") then
        return false
    end
    local follower = v.components.follower
    if follower and follower:GetLeader() == self.inst then
        return false
    end
    local hits = self.hits[token] or {}
    self.hits[token] = hits
    if hits[v.GUID] or not self.inst.components.combat:CanTarget(v) then
        return false
    end
    hits[v.GUID] = true
    local c, p = self.inst.components.combat, self.inst.components.planardamage
    local old, oldp, oldrange, oldreflect = c.defaultdamage, p:GetBaseDamage(), c.ignorehitrange, c.ignoredamagereflect
    local before = v.components.health.currenthealth
    c:SetDefaultDamage(physical)
    p:SetBaseDamage(planar)
    c.ignorehitrange = true
    c.ignoredamagereflect = true
    local ok, err = pcall(c.DoAttack, c, v)
    c:SetDefaultDamage(old)
    p:SetBaseDamage(oldp)
    c.ignorehitrange = oldrange
    c.ignoredamagereflect = oldreflect
    self:Trace("damage", {
        token = token,
        target = v.GUID,
        physical = physical,
        planar = planar,
        before = before,
        after = valid(v) and v.components.health.currenthealth or false,
        ok = ok,
    })
    if not ok then
        error(err)
    end
    return true
end
function C:Line(angle, length, width, physical, planar, token, start)
    local x, z = pos(self.inst)
    local ax, az = geo.ray(x, z, angle, start or 1.2)
    local bx, bz = geo.ray(x, z, angle, length)
    for _, v in
        ipairs(
            G.TheSim:FindEntities(
                x,
                0,
                z,
                length + 2,
                { "_combat" },
                { "FX", "INLIMBO", "playerghost", "lunar_aligned" }
            )
        )
    do
        if alive(v) then
            local px, pz = pos(v)
            if geo.capsule(px, pz, ax, az, bx, bz, width + v:GetPhysicsRadius(0)) then
                self:Damage(v, physical, planar, token)
            end
        end
    end
end
function C:Play(name, loop)
    self.inst.AnimState:PlayAnimation(name, loop or false)
    self:Trace("body", { animation = name, rotation = self.inst.Transform:GetRotation() })
end
function C:Phase(name, animation)
    self.phase = name
    self.phase_at = G.GetTime()
    self.next_fx = 0
    self:Play(animation)
    self:Trace(name, { rotation = self.rot })
end
function C:Try(target)
    local i = self.inst
    target = target or i.components.combat.target
    if
        self.active
        or G.GetTime() < self.ready
        or not alive(i)
        or i:IsAsleep()
        or not alive(target)
        or target:HasTag("notarget")
        or not target:HasTag("player")
        or i.sg:HasStateTag("busy")
    then
        return false
    end
    if self:WantM7() then
        return self:TryM7(target)
    end
    local x, z = pos(i)
    local tx, tz = pos(target)
    local d = (tx - x) ^ 2 + (tz - z) ^ 2
    if d > 64 then
        return false
    end
    local chain = ({ "C1", "C2", "C3" })[(self.next_root or 0) % 3 + 1]
    self.chain = chain
    self.next_root = (self.next_root or 0) % 3 + 1
    self.cast = self.cast + 1
    self.active = true
    self.target = target
    self.hits = {}
    self.heat = {}
    self.pressure = 0
    self.emitted = false
    self.brain_owned = i.brain ~= nil and not i.brain.stopped
    if self.brain_owned then
        i.brain:Stop("asc_mw")
    end
    i.components.locomotor:Stop()
    i:ClearBufferedAction()
    i.Physics:Stop()
    if chain == "C2" then
        i:SwitchToSixFaced()
    else
        i:SwitchToEightFaced()
    end
    i:ForceFacePoint(tx, 0, tz)
    self.rot = i.Transform:GetRotation()
    self.origin = { x = x, z = z }
    self.phase = chain == "C2" and "M3-pre" or (chain == "C3" and "M2-pre" or "M1-pre")
    self.phase_at = G.GetTime()
    i.sg:GoToState("asc_mw_cast")
    self:Play(chain == "C2" and "asc_mw_m3_pre" or (chain == "C3" and "asc_mw_m2_pre" or "asc_mw_m1_pre"))
    i.SoundEmitter:PlaySound("rifts3/mutated_varg/blast_pre_f0")
    self:Trace(
        "begin",
        { target = target.GUID, rotation = self.rot, initial_distance = math.sqrt(d), natural = "native-doattack" }
    )
    self:Trace(chain == "C2" and "M3-lock" or (chain == "C3" and "M2-lock" or "M1-lock"), { rotation = self.rot })
    return true
end
function C:BeginInhale()
    local chain = self.chain or "C1"
    local edge = chain == "C3" and "E05" or "E01"
    if not geo.allowed(chain, chain == "C3" and "M2" or "M1", "M4", self:HeatCount(), 0, false) then
        return self:Recover(edge .. "-no-real-heat", 3)
    end
    self:Trace(edge, { sources = self:HeatCount() })
    self:Phase("M4-inhale", "asc_mw_inhale")
    self.inst.SoundEmitter:KillSound("asc_mw_breath")
    self.inst.SoundEmitter:PlaySound("rifts3/mutated_varg/blast_pst")
    for _, h in ipairs(self.heat) do
        if valid(h.entity) then
            h.x, h.z = pos(h.entity)
        end
    end
end
function C:Stomp()
    self.emitted = true
    local x, z = pos(self.inst)
    for _, v in
        ipairs(G.TheSim:FindEntities(x, 0, z, 5, { "_combat" }, { "FX", "INLIMBO", "playerghost", "lunar_aligned" }))
    do
        if alive(v) then
            local vx, vz = pos(v)
            if (vx - x) ^ 2 + (vz - z) ^ 2 <= (3.5 + v:GetPhysicsRadius(0)) ^ 2 then
                self:Damage(v, 60, 15, "M4-stomp")
            end
        end
    end
    for a = 0, 315, 45 do
        local xx, zz = geo.ray(x, z, a, 2.6)
        self:FX("flame", xx, zz, 0.9)
    end
    self:Trace("M4-release", { radius = 3.5, pressure = self.pressure })
    self:Phase("M4-post", "asc_mw_stomp_post")
end
function C:BeginM6()
    if not geo.allowed(self.chain or "C1", "M4", "M6", 0, self.pressure, self.emitted) then
        return self:Recover("E02-pressure-or-stomp-rejected", 3)
    end
    local tx, tz = pos(self.target)
    self.rot = self.inst:GetAngleToPoint(tx, 0, tz)
    self:Trace("E02", { pressure = self.pressure, rotation = self.rot, target = self.target.GUID })
    self:Phase("M6-pre", "asc_mw_turn_pre")
    self.inst.SoundEmitter:PlaySound("rifts3/mutated_varg/blast_pre_f0")
end
function C:Recover(reason, seconds)
    if not self.active or self.phase == "recover" then
        return
    end
    self:ClearHeat()
    self.pressure = 0
    self.inst.Physics:Stop()
    self.inst.Physics:ClearMotorVelOverride()
    self.inst.SoundEmitter:KillSound("asc_mw_breath")
    self.recovery_reason = reason
    self.phase = "recover"
    self.phase_at = G.GetTime()
    self.recover_until = self.phase_at + seconds
    self.quiet_until = self.recover_until + 0.7
    self.inst.sg:GoToState("asc_mw_recover")
    self:Play("asc_mw_recover", true)
    self:Trace(
        "recovery",
        { reason = reason, seconds = seconds, untiltime = self.recover_until, quiet_until = self.quiet_until }
    )
end
function C:Release(reason, normal)
    if not self.active then
        return
    end
    self.active = false
    self.phase = nil
    self.ready = G.GetTime() + 0.5
    self.inst.Physics:ClearMotorVelOverride()
    self.inst.Physics:Stop()
    self.inst.SoundEmitter:KillSound("asc_mw_breath")
    if self.inst.SwitchToSixFaced then
        self.inst:SwitchToSixFaced()
    end
    if not normal then
        self:ClearFX()
    else
        self:ClearHeat()
    end
    if self.brain_owned and alive(self.inst) and self.inst.brain then
        self.inst.brain:Start("asc_mw")
    end
    self.brain_owned = false
    self:Trace(normal and "finish" or "abort", { reason = reason, remaining_fx = self:FXCount() })
end
function C:FXCount()
    local n = 0
    for _, v in ipairs(self.owned_fx) do
        if valid(v) then
            n = n + 1
        end
    end
    return n
end
function C:Abort(reason)
    self:Release(reason, false)
end
function C:Counter(data)
    if
        self.active
        and self.phase == "M4-inhale"
        and data
        and alive(data.attacker)
        and data.attacker:HasTag("player")
        and (data.damage or data.original_damage or 0) > 0
    then
        self:Trace("counter", { attacker = data.attacker.GUID, source = "actual-attacked-event" })
        self:Recover("ordinary-hit-interrupted-inhale", 4.8)
    end
end
function C:Update(dt)
    if not self.active then
        return
    end
    if not alive(self.inst) then
        return self:Abort("owner-death")
    end
    local now = G.GetTime()
    local t = now - self.phase_at
    if self.phase == "recover" then
        if now >= self.quiet_until then
            self:Release(self.recovery_reason, true)
            if alive(self.inst) then
                self.inst.sg:GoToState("idle")
            end
        end
        return
    end
    if self.chain == "M7" then
        return self:UpdateM7(dt, t, now)
    end
    if
        not alive(self.target)
        or self.target:HasTag("notarget")
        or self.inst.components.combat.target ~= self.target
    then
        return self:Recover("original-target-invalid", 3)
    end
    if self.chain == "C2" then
        return self:UpdateC2(dt, t, now)
    end
    if self.phase == "M2-pre" then
        self.inst.Transform:SetRotation(self.rot)
        if t >= 1.2 then
            self:Phase("M2-fire", "asc_mw_m2_fire")
            self.heat_positions = {}
            self.inst.SoundEmitter:PlaySound("rifts3/mutated_varg/blast_lp", "asc_mw_breath")
            self:Trace(
                "M2-release",
                { rotation = self.rot, start_angle = -45, end_angle = 45, length = 9, near_start = 3, halfwidth = 1.2 }
            )
        end
    elseif self.phase == "M2-fire" then
        local angle = self.rot - 45 + 90 * math.min(1, t / 0.9)
        local front = math.min(9, 1.5 + t * 25)
        local x, z = pos(self.inst)
        self.inst.Transform:SetRotation(self.rot)
        if front >= 3 then
            self:Line(angle, front, 1.2, 32, 15, "M2-sweep", 3)
        end
        if now >= self.next_fx then
            self.next_fx = now + 0.12
            for d = 4, front, 2 do
                local xx, zz = geo.ray(x, z, angle, d)
                self:FX("sweep", xx, zz, d < 6 and 1.7 or 2.0)
            end
        end
        for n, at in ipairs({ 0.25, 0.45, 0.65, 0.85 }) do
            if t >= at and not self.heat_positions[n] then
                self.heat_positions[n] = true
                local xx, zz = geo.ray(x, z, angle, 6)
                local v = self:FX("heat", xx, zz, 0.8)
                if v then
                    self.heat[#self.heat + 1] = { entity = v, cast = self.cast }
                    self:Trace("heat-created", { guid = v.GUID, x = xx, z = zz, actual_angle = angle })
                end
            end
        end
        if t >= 0.9 then
            self:Phase("M2-post", "asc_mw_m2_post")
            self.inst.SoundEmitter:KillSound("asc_mw_breath")
        end
    elseif self.phase == "M2-post" then
        if t >= 0.2 then
            self:BeginInhale()
        end
    elseif self.phase == "M1-pre" then
        self.inst.Transform:SetRotation(self.rot)
        if t >= 1.1 then
            self:Phase("M1-fire", "asc_mw_m1_fire")
            self.inst.SoundEmitter:PlaySound("rifts3/mutated_varg/blast_lp", "asc_mw_breath")
            self.heat_positions = {}
            self:Trace("M1-release", { rotation = self.rot, length = 9, halfwidth = 1.25 })
        end
    elseif self.phase == "M1-fire" or self.phase == "M6-fire" then
        local is6 = self.phase == "M6-fire"
        local front = math.min(9, 1.5 + t * 22)
        local x, z = pos(self.inst)
        self.inst.Transform:SetRotation(self.rot)
        if not is6 then
            for _, d in ipairs({ 4, 6, 8 }) do
                if front >= d and not self.heat_positions[d] then
                    self.heat_positions[d] = true
                    local xx, zz = geo.ray(self.origin.x, self.origin.z, self.rot, d)
                    local v = self:FX("heat", xx, zz, 0.8)
                    if v then
                        self.heat[#self.heat + 1] = { entity = v, cast = self.cast }
                        self:Trace("heat-created", { guid = v.GUID, x = xx, z = zz })
                    end
                end
            end
        end
        local pulse = math.min(3, math.floor(t / (0.8 / 3)) + 1)
        if not is6 and self.last_pulse ~= pulse then
            self.last_pulse = pulse
            self:Trace("M1-pressure-pulse", { pulse = pulse, token = "M1-breath-" .. pulse })
        end
        for _, a in ipairs(is6 and { -24, 0, 24 } or { 0 }) do
            self:Line(
                self.rot + a,
                front,
                is6 and 1.55 or 1.25,
                is6 and 80 or 35,
                is6 and 20 or 15,
                is6 and "M6-vent" or ("M1-breath-" .. pulse)
            )
        end
        if now >= self.next_fx then
            self.next_fx = now + (is6 and 0.18 or 0.12)
            for _, a in ipairs(is6 and { -24, 0, 24 } or { 0 }) do
                for d = 2, front, (is6 and 2.8 or 1.8) do
                    local xx, zz = geo.ray(x, z, self.rot + a, d)
                    self:FX(is6 and "vent" or "flame", xx, zz, is6 and 1.4 or 1.2)
                end
            end
        end
        if t >= (is6 and 0.7 or 0.8) then
            if is6 then
                self:Recover("C1-complete", 3)
            else
                self:BeginInhale()
            end
        end
    elseif self.phase == "M4-inhale" then
        local x, z = geo.ray(self.origin.x, self.origin.z, self.rot, 1.5)
        for _, h in ipairs(self.heat) do
            if valid(h.entity) then
                local u = math.min(1, t / 0.85)
                h.entity.Transform:SetPosition(h.x + (x - h.x) * u, 0, h.z + (z - h.z) * u)
                if u >= 1 then
                    h.entity:Remove()
                    self.pressure = self.pressure + 1
                    self:Trace("heat-consumed", { guid = h.entity.GUID, pressure = self.pressure })
                end
            end
        end
        if t >= 0.95 then
            self:Stomp()
        end
    elseif self.phase == "M4-post" then
        if t >= 0.35 then
            if self.chain == "C3" then
                self:Recover("C3-complete", 3)
            else
                self:BeginM6()
            end
        end
    elseif self.phase == "M6-pre" then
        self.inst.Transform:SetRotation(geo.turn(self.inst.Transform:GetRotation(), self.rot, 150 * dt))
        if t >= 1.2 then
            self.inst.Transform:SetRotation(self.rot)
            self:Phase("M6-fire", "asc_mw_m6_fire")
            self.inst.SoundEmitter:PlaySound("rifts3/mutated_varg/blast_lp", "asc_mw_breath")
            self:Trace("M6-release", { rotation = self.rot, length = 9, ray_angles = { -24, 0, 24 }, halfwidth = 1.55 })
        end
    end
end
function M.attach(inst)
    if inst._asc_mw then
        return inst._asc_mw
    end
    local c = setmetatable(
        { inst = inst, active = false, cast = 0, ready = 0, history = {}, owned_fx = {}, heat = {}, hits = {} },
        C
    )
    inst._asc_mw = c
    if inst.DoPeriodicTask then
        inst:DoPeriodicTask(0.15, function()
            if c:WantM7() then
                c:TryM7()
            end
        end)
    end
    inst:ListenForEvent("attacked", function(_, data)
        c:Counter(data)
    end)
    inst:ListenForEvent("death", function()
        c:Abort("owner-death")
    end)
    inst:ListenForEvent("onremove", function()
        c:Abort("owner-remove")
        c:ClearFX()
    end)
    return c
end
function M.install(api)
    api.AddStategraphPostInit("warg", function(sg)
        local e = assert(sg.events.doattack)
        local old = e.fn
        e.fn = function(inst, data, ...)
            local c = inst._asc_mw
            if c then
                if not c.active then
                    c:Try(data and data.target)
                end
                return
            end
            return old(inst, data, ...)
        end
        local hit = sg.states and sg.states.hit
        local handler = hit and hit.events and hit.events.doattack
        if handler then
            local prior = handler.fn
            handler.fn = function(inst, data, ...)
                if inst._asc_mw then
                    if not inst.sg:HasStateTag("busy") then
                        inst._asc_mw:Try(data and data.target)
                    end
                    return true
                end
                return prior(inst, data, ...)
            end
        end
    end)
    for _, name in ipairs({ "asc_mw_cast", "asc_mw_recover" }) do
        local events = {}
        for _, e in ipairs({ "doattack", "dohowl", "locomote", "animover" }) do
            events[#events + 1] = api.EventHandler(e, function()
                return true
            end)
        end
        events[#events + 1] = api.EventHandler("attacked", function(inst, data)
            if alive(inst) and G.CommonHandlers and G.CommonHandlers.TryElectrocuteOnAttacked(inst, data) then
                return true
            end
            if inst._asc_mw then
                inst._asc_mw:Counter(data)
            end
            return true
        end)
        api.AddStategraphState(
            "warg",
            api.State({
                name = name,
                tags = { "busy", "attack", "asc_mw_owned" },
                onenter = function(inst)
                    inst.components.locomotor:Stop()
                    inst.Physics:Stop()
                end,
                onupdate = function(inst, dt)
                    if inst._asc_mw then
                        inst._asc_mw:Update(dt)
                    end
                end,
                onexit = function(inst, nextstate)
                    if
                        nextstate ~= "asc_mw_cast"
                        and nextstate ~= "asc_mw_recover"
                        and inst._asc_mw
                        and inst._asc_mw.active
                    then
                        inst._asc_mw:Abort("native-state-" .. tostring(nextstate))
                    end
                end,
                events = events,
            })
        )
    end
end
M.Controller = C
return M
